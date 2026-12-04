; IronAV2 — Pure LLVM IR + MLIR Arbitrary-Resolution (W x H) AV2 MSAC Frame Codec
; Integrates:
;   - OBU_TEMPORAL_DELIMITER + OBU_SEQUENCE_HEADER + OBU_FRAME (23-field FrameHdr)
;   - AV2 Default Q15 CDF Context (%Av2FrameContext)
;   - AV2-Exact 15-bit MSAC Encoder/Decoder (dav2d-matching)
;   - Full AV2 Level-Map TXB Entropy Coding (skip/eob_pt/base/br/Golomb/sign)
;   - MLIR Intra Prediction (6 modes) + 4x4 DCT-II + Quant + In-Loop Deblocking
; Works at any multiple-of-4 resolution W x H (e.g., 64x64, 128x64, 352x288 CIF).
; 100% pure LLVM 23 IR.

%BitWriter = type { ptr, i64, i64, i64, i32 }
%BitReader = type { ptr, i64, i64 }
%Av2SeqHeader = type { i32, i32, i32, i32, i32, i32 }
%Av2SpecFrameHdr = type {
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32
}
%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%Av2MsacEnc = type { i64, i32, i32, ptr, i64, i64, i32 }
%Av2TxbCdfs = type { [3 x i16], [6 x i16], [4 x i16], [5 x i16], [5 x i16], [3 x i16] }
%Av2FrameContext = type {
  [4 x [9 x i16]], [7 x i16], [5 x i16], [3 x i16],
  [5 x i16], [5 x i16], [3 x i16], [9 x i16], [3 x i16], %Av2TxbCdfs
}

declare ptr @malloc(i64)
declare void @free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)
declare void @av2_bw_init(ptr, ptr, i64)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare i64 @av2_bw_bytes_written(ptr)
declare void @av2_br_init(ptr, ptr, i64)
declare i64 @av2_br_read_bits(ptr, i32)
declare void @av2_write_temporal_delimiter(ptr)
declare void @av2_write_seq_header_obu(ptr, ptr)
declare i32 @av2_read_seq_header_payload(ptr, ptr)
declare void @av2_obu_write_header(ptr, i32, i64)
declare i32 @av2_obu_read_header(ptr, ptr, ptr)
declare void @av2_spec_write_frame_hdr_full(ptr, ptr)
declare i32 @av2_spec_parse_frame_hdr_full(ptr, ptr)
declare void @av2_cdf_ctx_init_default(ptr, i32)
declare void @av2_msac_enc_init(ptr, ptr, i64, i32)
declare void @av2_msac_encode_symbol_adapt(ptr, i32, ptr, i32)
declare i64 @av2_msac_enc_finish(ptr)
declare void @av2_msac_init(ptr, ptr, i64, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)
declare void @av2_txb_msac_encode_4x4(ptr, ptr, ptr)
declare void @av2_txb_msac_decode_4x4(ptr, ptr, ptr)
declare i32 @av2_txb_msac_decode_4x4_nz(ptr, ptr, ptr)
declare void @av2_intra_predict_4x4(i32, ptr, ptr, i32, ptr)
declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_idct4x4(ptr, ptr)
declare i32 @av2_qindex_to_step(i32)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)
declare void @av2_deblock_4x4(ptr, i32, i32)
declare i32 @av2_cdef_find_dir_4x4(ptr)
declare void @av2_cdef_filter_4x4(ptr, i32, i32, ptr)
declare void @av2_lr_pc_wiener_4x4(ptr, ptr, ptr)
declare void @av2_inter_opfl_refine_4x4(ptr, ptr, ptr)
declare i32 @av2_sad_4x4(ptr, ptr)

define internal i1 @fc_qcoeff_is_zero(ptr %q) alwaysinline {
entry:
  %p0 = getelementptr inbounds i64, ptr %q, i64 0
  %p1 = getelementptr inbounds i64, ptr %q, i64 1
  %p2 = getelementptr inbounds i64, ptr %q, i64 2
  %p3 = getelementptr inbounds i64, ptr %q, i64 3
  %p4 = getelementptr inbounds i64, ptr %q, i64 4
  %p5 = getelementptr inbounds i64, ptr %q, i64 5
  %p6 = getelementptr inbounds i64, ptr %q, i64 6
  %p7 = getelementptr inbounds i64, ptr %q, i64 7
  %v0 = load i64, ptr %p0, align 8
  %v1 = load i64, ptr %p1, align 8
  %v2 = load i64, ptr %p2, align 8
  %v3 = load i64, ptr %p3, align 8
  %v4 = load i64, ptr %p4, align 8
  %v5 = load i64, ptr %p5, align 8
  %v6 = load i64, ptr %p6, align 8
  %v7 = load i64, ptr %p7, align 8
  %o01 = or i64 %v0, %v1
  %o23 = or i64 %v2, %v3
  %o45 = or i64 %v4, %v5
  %o67 = or i64 %v6, %v7
  %o03 = or i64 %o01, %o23
  %o47 = or i64 %o45, %o67
  %all = or i64 %o03, %o47
  %z = icmp eq i64 %all, 0
  ret i1 %z
}

define internal i32 @fc_clamp255(i32 %v) alwaysinline {
entry:
  %lt0 = icmp slt i32 %v, 0
  %v1 = select i1 %lt0, i32 0, i32 %v
  %gt = icmp sgt i32 %v1, 255
  %v2 = select i1 %gt, i32 255, i32 %v1
  ret i32 %v2
}

define internal void @fc_load_blk(ptr %img, i32 %stride, i32 %bx, i32 %by, ptr %blk) alwaysinline {
entry:
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  br label %rl
rl:
  %r = phi i32 [ 0, %entry ], [ %rn, %re ]
  %y = add i32 %y0, %r
  %yb = mul i32 %y, %stride
  %rb = shl i32 %r, 2
  br label %cl
cl:
  %c = phi i32 [ 0, %rl ], [ %cn, %cl ]
  %x = add i32 %x0, %c
  %si = add i32 %yb, %x
  %di = add i32 %rb, %c
  %ps = getelementptr inbounds i32, ptr %img, i32 %si
  %pd = getelementptr inbounds i32, ptr %blk, i32 %di
  %v = load i32, ptr %ps, align 4
  store i32 %v, ptr %pd, align 4
  %cn = add i32 %c, 1
  %cc = icmp slt i32 %cn, 4
  br i1 %cc, label %cl, label %re
re:
  %rn = add i32 %r, 1
  %rc = icmp slt i32 %rn, 4
  br i1 %rc, label %rl, label %done
done:
  ret void
}

define internal void @fc_store_blk(ptr %img, i32 %stride, i32 %bx, i32 %by, ptr %blk) alwaysinline {
entry:
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  br label %rl
rl:
  %r = phi i32 [ 0, %entry ], [ %rn, %re ]
  %y = add i32 %y0, %r
  %yb = mul i32 %y, %stride
  %rb = shl i32 %r, 2
  br label %cl
cl:
  %c = phi i32 [ 0, %rl ], [ %cn, %cl ]
  %x = add i32 %x0, %c
  %di = add i32 %yb, %x
  %si = add i32 %rb, %c
  %ps = getelementptr inbounds i32, ptr %blk, i32 %si
  %pd = getelementptr inbounds i32, ptr %img, i32 %di
  %v = load i32, ptr %ps, align 4
  store i32 %v, ptr %pd, align 4
  %cn = add i32 %c, 1
  %cc = icmp slt i32 %cn, 4
  br i1 %cc, label %cl, label %re
re:
  %rn = add i32 %r, 1
  %rc = icmp slt i32 %rn, 4
  br i1 %rc, label %rl, label %done
done:
  ret void
}

define internal i32 @fc_get_neighbors(ptr %img, i32 %stride, i32 %bx, i32 %by, ptr %top, ptr %left) alwaysinline {
entry:
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  %has_t = icmp sgt i32 %by, 0
  %has_l = icmp sgt i32 %bx, 0
  br label %i_l
i_l:
  %i = phi i32 [ 0, %entry ], [ %in, %i_next ]
  %pt = getelementptr inbounds i32, ptr %top, i32 %i
  %pl = getelementptr inbounds i32, ptr %left, i32 %i
  br i1 %has_t, label %lt, label %dt
lt:
  %ym1 = sub i32 %y0, 1
  %tyb = mul i32 %ym1, %stride
  %tx = add i32 %x0, %i
  %ti = add i32 %tyb, %tx
  %pts = getelementptr inbounds i32, ptr %img, i32 %ti
  %tv = load i32, ptr %pts, align 4
  store i32 %tv, ptr %pt, align 4
  br label %chk_l
dt:
  store i32 128, ptr %pt, align 4
  br label %chk_l
chk_l:
  br i1 %has_l, label %ll, label %dl
ll:
  %ly = add i32 %y0, %i
  %lyb = mul i32 %ly, %stride
  %xm1 = sub i32 %x0, 1
  %li = add i32 %lyb, %xm1
  %pls = getelementptr inbounds i32, ptr %img, i32 %li
  %lv = load i32, ptr %pls, align 4
  store i32 %lv, ptr %pl, align 4
  br label %i_next
dl:
  store i32 128, ptr %pl, align 4
  br label %i_next
i_next:
  %in = add i32 %i, 1
  %ic = icmp slt i32 %in, 4
  br i1 %ic, label %i_l, label %tl_chk
tl_chk:
  %both = and i1 %has_t, %has_l
  br i1 %both, label %load_tl, label %def_tl
load_tl:
  %tly = sub i32 %y0, 1
  %tlx = sub i32 %x0, 1
  %tlyb = mul i32 %tly, %stride
  %tli = add i32 %tlyb, %tlx
  %ptl = getelementptr inbounds i32, ptr %img, i32 %tli
  %tlv = load i32, ptr %ptl, align 4
  ret i32 %tlv
def_tl:
  ret i32 128
}

; In-loop vertical 4x4 boundary deblocking pass (bit-exact in-place row-major, zero stack copy)
define internal void @fc_deblock_frame(ptr %img, i32 %w, i32 %h, i32 %lf_level) {
entry:
  %do_db = icmp sgt i32 %lf_level, 0
  %has_e = icmp sgt i32 %w, 4
  %go_ok = and i1 %do_db, %has_e
  br i1 %go_ok, label %go, label %done
go:
  %blimit = shl i32 %lf_level, 1
  br label %y_l
y_l:
  %y = phi i32 [ 0, %go ], [ %yn, %y_e ]
  %row_off = mul i32 %y, %w
  br label %x_l
x_l:
  %x0 = phi i32 [ 4, %y_l ], [ %x0n, %x_e ]
  %ip1 = add i32 %row_off, %x0
  %p1_idx = sub i32 %ip1, 2
  %p0_idx = sub i32 %ip1, 1
  %q1_idx = add i32 %ip1, 1
  %pp1 = getelementptr inbounds i32, ptr %img, i32 %p1_idx
  %pp0 = getelementptr inbounds i32, ptr %img, i32 %p0_idx
  %pq0 = getelementptr inbounds i32, ptr %img, i32 %ip1
  %pq1 = getelementptr inbounds i32, ptr %img, i32 %q1_idx
  %p1 = load i32, ptr %pp1, align 4
  %p0 = load i32, ptr %pp0, align 4
  %q0 = load i32, ptr %pq0, align 4
  %q1 = load i32, ptr %pq1, align 4

  %dp = sub i32 %p1, %p0
  %dq = sub i32 %q1, %q0
  %dpq0 = sub i32 %p0, %q0
  %dpq1 = sub i32 %p1, %q1

  %dp_neg = icmp slt i32 %dp, 0
  %ndp = sub i32 0, %dp
  %adp = select i1 %dp_neg, i32 %ndp, i32 %dp
  %m2 = icmp sle i32 %adp, %lf_level
  br i1 %m2, label %chk_dq, label %x_e

chk_dq:
  %dq_neg = icmp slt i32 %dq, 0
  %ndq = sub i32 0, %dq
  %adq = select i1 %dq_neg, i32 %ndq, i32 %dq
  %m3 = icmp sle i32 %adq, %lf_level
  br i1 %m3, label %chk_edge, label %x_e

chk_edge:
  %dpq0_neg = icmp slt i32 %dpq0, 0
  %ndpq0 = sub i32 0, %dpq0
  %adpq0 = select i1 %dpq0_neg, i32 %ndpq0, i32 %dpq0
  %dpq1_neg = icmp slt i32 %dpq1, 0
  %ndpq1 = sub i32 0, %dpq1
  %adpq1 = select i1 %dpq1_neg, i32 %ndpq1, i32 %dpq1
  %e1 = shl i32 %adpq0, 1
  %e2 = ashr i32 %adpq1, 1
  %em = add i32 %e1, %e2
  %m1 = icmp sle i32 %em, %blimit
  br i1 %m1, label %apply_f, label %x_e

apply_f:
  %q0_m_p0 = sub i32 %q0, %p0
  %t1 = mul i32 3, %q0_m_p0
  %t2 = sub i32 %p1, %q1
  %f_raw = add i32 %t1, %t2
  %fl = icmp slt i32 %f_raw, -128
  %f1c = select i1 %fl, i32 -128, i32 %f_raw
  %fh = icmp sgt i32 %f1c, 127
  %f = select i1 %fh, i32 127, i32 %f1c
  %fa1 = add i32 %f, 4
  %f1 = ashr i32 %fa1, 3
  %fa2 = add i32 %f, 3
  %f2 = ashr i32 %fa2, 3
  %np0_r = add i32 %p0, %f2
  %nq0_r = sub i32 %q0, %f1
  %np0 = call i32 @fc_clamp255(i32 %np0_r)
  %nq0 = call i32 @fc_clamp255(i32 %nq0_r)
  store i32 %np0, ptr %pp0, align 4
  store i32 %nq0, ptr %pq0, align 4
  br label %x_e
x_e:
  %x0n = add i32 %x0, 4
  %xc = icmp slt i32 %x0n, %w
  br i1 %xc, label %x_l, label %y_e
y_e:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %y_l, label %done
done:
  ret void
}

; ============================================================================
; Arbitrary-Resolution (W x H) AV2 MSAC Keyframe Encoder -> OBU Bitstream
; ============================================================================
define i64 @av2_encode_frame_wx_h_msac(
    ptr %src_y, i32 %w, i32 %h, i32 %base_q_idx, i32 %lf_level,
    ptr %out_obu, i64 %cap) {
entry:
  %bw = alloca %BitWriter, align 8
  %seq = alloca %Av2SeqHeader, align 4
  %fh = alloca %Av2SpecFrameHdr, align 4
  %ctx = alloca %Av2FrameContext, align 8
  %enc = alloca %Av2MsacEnc, align 8

  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %npix = mul i64 %w64, %h64
  %rec_bytes = shl i64 %npix, 2
  %recon = call ptr @malloc(i64 %rec_bytes)
  %tile_buf = call ptr @malloc(i64 %cap)

  %top = alloca [4 x i32], align 16
  %left = alloca [4 x i32], align 16
  %src_blk = alloca [16 x i32], align 16
  %cand = alloca [16 x i32], align 16
  %best_pred = alloca [16 x i32], align 16
  %res_blk = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q_idx)
  call void @av2_msac_enc_init(ptr %enc, ptr %tile_buf, i64 %cap, i32 0)
  %p_icdf = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 1, i32 0
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q_idx)
  %nbx = lshr i32 %w, 2
  %nby = lshr i32 %h, 2
  br label %by_l

by_l:
  %by = phi i32 [ 0, %entry ], [ %byn, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bxn, %bx_next ]
  call void @fc_load_blk(ptr %src_y, i32 %w, i32 %bx, i32 %by, ptr %src_blk)
  %tl = call i32 @fc_get_neighbors(ptr %recon, i32 %w, i32 %bx, i32 %by, ptr %top, ptr %left)
  br label %m_l

m_l:
  %m = phi i32 [ 0, %bx_l ], [ %mn, %m_e ]
  %bm = phi i32 [ 0, %bx_l ], [ %bm_n, %m_e ]
  %bs = phi i32 [ 2147483647, %bx_l ], [ %bs_n, %m_e ]
  call void @av2_intra_predict_4x4(i32 %m, ptr %top, ptr %left, i32 %tl, ptr %cand)
  %sad = call i32 @av2_sad_4x4(ptr %src_blk, ptr %cand)
  %bet = icmp slt i32 %sad, %bs
  %bm_n = select i1 %bet, i32 %m, i32 %bm
  %bs_n = select i1 %bet, i32 %sad, i32 %bs
  %mn = add i32 %m, 1
  %mc = icmp slt i32 %mn, 6
  br i1 %mc, label %m_e, label %m_done

m_e:
  br label %m_l

m_done:
  call void @av2_intra_predict_4x4(i32 %bm_n, ptr %top, ptr %left, i32 %tl, ptr %best_pred)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %bm_n, ptr %p_icdf, i32 5)
  br label %sub_l

sub_l:
  %si = phi i32 [ 0, %m_done ], [ %sin, %sub_l ]
  %ps = getelementptr inbounds [16 x i32], ptr %src_blk, i32 0, i32 %si
  %pp = getelementptr inbounds [16 x i32], ptr %best_pred, i32 0, i32 %si
  %pr = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %si
  %vs = load i32, ptr %ps, align 4
  %vp = load i32, ptr %pp, align 4
  %vr = sub i32 %vs, %vp
  store i32 %vr, ptr %pr, align 4
  %sin = add i32 %si, 1
  %sc = icmp slt i32 %sin, 16
  br i1 %sc, label %sub_l, label %tx_l

tx_l:
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_txb_msac_encode_4x4(ptr %enc, ptr %qcoeff, ptr %p_txb)
  %enc_skip = call i1 @fc_qcoeff_is_zero(ptr %qcoeff)
  br i1 %enc_skip, label %bx_e_skip, label %tx_recon

tx_recon:
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %add_l

add_l:
  %ai = phi i32 [ 0, %tx_recon ], [ %ain, %add_l ]
  %pap = getelementptr inbounds [16 x i32], ptr %best_pred, i32 0, i32 %ai
  %par = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %ai
  %pao = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %ai
  %vap = load i32, ptr %pap, align 4
  %var = load i32, ptr %par, align 4
  %vsum = add i32 %vap, %var
  %vcl = call i32 @fc_clamp255(i32 %vsum)
  store i32 %vcl, ptr %pao, align 4
  %ain = add i32 %ai, 1
  %ac = icmp slt i32 %ain, 16
  br i1 %ac, label %add_l, label %bx_e

bx_e_skip:
  call void @fc_store_blk(ptr %recon, i32 %w, i32 %bx, i32 %by, ptr %best_pred)
  br label %bx_next

bx_e:
  call void @fc_store_blk(ptr %recon, i32 %w, i32 %bx, i32 %by, ptr %rec_blk)
  br label %bx_next

bx_next:
  %bxn = add i32 %bx, 1
  %bxc = icmp slt i32 %bxn, %nbx
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %byn = add i32 %by, 1
  %byc = icmp slt i32 %byn, %nby
  br i1 %byc, label %by_l, label %pack

pack:
  %tbytes = call i64 @av2_msac_enc_finish(ptr %enc)
  call void @av2_bw_init(ptr %bw, ptr %out_obu, i64 %cap)
  call void @av2_write_temporal_delimiter(ptr %bw)
  ; Write Sequence Header with W x H
  store %Av2SeqHeader { i32 0, i32 0, i32 0, i32 8, i32 1, i32 64 }, ptr %seq, align 4
  %psw = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 1
  %psh = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 2
  store i32 %w, ptr %psw, align 4
  store i32 %h, ptr %psh, align 4
  call void @av2_write_seq_header_obu(ptr %bw, ptr %seq)

  ; OBU_FRAME (type=6, payload = 9-byte full FrameHdr + tbytes)
  %fpay = add i64 %tbytes, 9
  call void @av2_obu_write_header(ptr %bw, i32 6, i64 %fpay)
  store %Av2SpecFrameHdr {
    i32 0, i32 1, i32 0, i32 0, i32 0,
    i32 0, i32 0, i32 0, i32 0, i32 0,
    i32 0, i32 0, i32 0, i32 0,
    i32 0, i32 0, i32 4, i32 0,
    i32 0, i32 0, i32 0, i32 0, i32 0
  }, ptr %fh, align 4
  %pfq = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 5
  %pfl = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 14
  store i32 %base_q_idx, ptr %pfq, align 4
  store i32 %lf_level, ptr %pfl, align 4
  call void @av2_spec_write_frame_hdr_full(ptr %bw, ptr %fh)
  %hdr_bytes = call i64 @av2_bw_bytes_written(ptr %bw)
  %dst_tile = getelementptr inbounds i8, ptr %out_obu, i64 %hdr_bytes
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst_tile, ptr align 1 %tile_buf, i64 %tbytes, i1 false)
  call void @free(ptr %recon)
  call void @free(ptr %tile_buf)
  %tot = add i64 %hdr_bytes, %tbytes
  ret i64 %tot
}

; ============================================================================
; Arbitrary-Resolution (W x H) AV2 MSAC Keyframe Decoder <- OBU Bitstream
; ============================================================================
define i32 @av2_decode_frame_wx_h_msac(
    ptr %in_obu, i64 %in_len, ptr %out_y, ptr %out_w, ptr %out_h) {
entry:
  %br = alloca %BitReader, align 8
  %seq = alloca %Av2SeqHeader, align 4
  %fh = alloca %Av2SpecFrameHdr, align 4
  %ctx = alloca %Av2FrameContext, align 8
  %dec = alloca %Av2Msac, align 8
  %ot = alloca i32, align 4
  %os = alloca i64, align 8

  %top = alloca [4 x i32], align 16
  %left = alloca [4 x i32], align 16
  %pred_blk = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  call void @av2_br_init(ptr %br, ptr %in_obu, i64 %in_len)
  %s1 = call i32 @av2_obu_read_header(ptr %br, ptr %ot, ptr %os)
  %ok1 = icmp eq i32 %s1, 0
  br i1 %ok1, label %r_seq, label %err

r_seq:
  %s2 = call i32 @av2_obu_read_header(ptr %br, ptr %ot, ptr %os)
  %ok2 = icmp eq i32 %s2, 0
  br i1 %ok2, label %p_seq, label %err

p_seq:
  %_rs = call i32 @av2_read_seq_header_payload(ptr %br, ptr %seq)
  %psw = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 1
  %psh = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 2
  %w = load i32, ptr %psw, align 4
  %h = load i32, ptr %psh, align 4
  store i32 %w, ptr %out_w, align 4
  store i32 %h, ptr %out_h, align 4

  %s3 = call i32 @av2_obu_read_header(ptr %br, ptr %ot, ptr %os)
  %ok3 = icmp eq i32 %s3, 0
  br i1 %ok3, label %p_fh, label %err

p_fh:
  %_rf = call i32 @av2_spec_parse_frame_hdr_full(ptr %br, ptr %fh)
  %fsz = load i64, ptr %os, align 8
  %tlen = sub i64 %fsz, 9
  %p_brpos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %br_bits = load i64, ptr %p_brpos, align 8
  %byte_off = lshr i64 %br_bits, 3
  %tile_ptr = getelementptr inbounds i8, ptr %in_obu, i64 %byte_off
  br label %d_go

d_go:
  %pfq = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 5
  %pfl = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 14
  %bq = load i32, ptr %pfq, align 4
  %lfl = load i32, ptr %pfl, align 4
  %qstep = call i32 @av2_qindex_to_step(i32 %bq)
  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %bq)
  call void @av2_msac_init(ptr %dec, ptr %tile_ptr, i64 %tlen, i32 0)
  %p_icdf = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 1, i32 0
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %nbx = lshr i32 %w, 2
  %nby = lshr i32 %h, 2
  br label %by_l

by_l:
  %by = phi i32 [ 0, %d_go ], [ %byn, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bxn, %bx_next ]
  %tl = call i32 @fc_get_neighbors(ptr %out_y, i32 %w, i32 %bx, i32 %by, ptr %top, ptr %left)
  %mode = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_icdf, i32 5)
  call void @av2_intra_predict_4x4(i32 %mode, ptr %top, ptr %left, i32 %tl, ptr %pred_blk)
  %nz = call i32 @av2_txb_msac_decode_4x4_nz(ptr %dec, ptr %qcoeff, ptr %p_txb)
  %dec_skip = icmp eq i32 %nz, 0
  br i1 %dec_skip, label %bx_e_skip, label %dec_idct

dec_idct:
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %rec_l

rec_l:
  %ai = phi i32 [ 0, %dec_idct ], [ %ain, %rec_l ]
  %pp = getelementptr inbounds [16 x i32], ptr %pred_blk, i32 0, i32 %ai
  %pr = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %ai
  %po = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %ai
  %vp = load i32, ptr %pp, align 4
  %vr = load i32, ptr %pr, align 4
  %vs = add i32 %vp, %vr
  %vc = call i32 @fc_clamp255(i32 %vs)
  store i32 %vc, ptr %po, align 4
  %ain = add i32 %ai, 1
  %ac = icmp slt i32 %ain, 16
  br i1 %ac, label %rec_l, label %bx_e

bx_e_skip:
  call void @fc_store_blk(ptr %out_y, i32 %w, i32 %bx, i32 %by, ptr %pred_blk)
  br label %bx_next

bx_e:
  call void @fc_store_blk(ptr %out_y, i32 %w, i32 %bx, i32 %by, ptr %rec_blk)
  br label %bx_next

bx_next:
  %bxn = add i32 %bx, 1
  %bxc = icmp slt i32 %bxn, %nbx
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %byn = add i32 %by, 1
  %byc = icmp slt i32 %byn, %nby
  br i1 %byc, label %by_l, label %post_lf

post_lf:
  call void @fc_deblock_frame(ptr %out_y, i32 %w, i32 %h, i32 %lfl)
  ret i32 0

err:
  ret i32 -1
}

; ============================================================================
; Frame-Level In-Loop CDEF (Auto-Dir) + 3x3 PC-Wiener Loop Restoration
; ============================================================================
define internal void @fc_load_win8x8(ptr %img, i32 %w, i32 %h, i32 %bx, i32 %by, ptr %win) {
entry:
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  br label %rl
rl:
  %r = phi i32 [ 0, %entry ], [ %rn, %re ]
  %ry0 = add i32 %y0, %r
  %ry1 = sub i32 %ry0, 2
  %ryl = icmp slt i32 %ry1, 0
  %ry2 = select i1 %ryl, i32 0, i32 %ry1
  %ryh = icmp sgt i32 %ry2, %hm1
  %ry = select i1 %ryh, i32 %hm1, i32 %ry2
  %ryb = mul i32 %ry, %w
  %rb = shl i32 %r, 3
  br label %cl
cl:
  %c = phi i32 [ 0, %rl ], [ %cn, %cl ]
  %rx0 = add i32 %x0, %c
  %rx1 = sub i32 %rx0, 2
  %rxl = icmp slt i32 %rx1, 0
  %rx2 = select i1 %rxl, i32 0, i32 %rx1
  %rxh = icmp sgt i32 %rx2, %wm1
  %rx = select i1 %rxh, i32 %wm1, i32 %rx2
  %si = add i32 %ryb, %rx
  %di = add i32 %rb, %c
  %ps = getelementptr inbounds i32, ptr %img, i32 %si
  %pd = getelementptr inbounds i32, ptr %win, i32 %di
  %v = load i32, ptr %ps, align 4
  store i32 %v, ptr %pd, align 4
  %cn = add i32 %c, 1
  %cc = icmp slt i32 %cn, 8
  br i1 %cc, label %cl, label %re
re:
  %rn = add i32 %r, 1
  %rc = icmp slt i32 %rn, 8
  br i1 %rc, label %rl, label %done
done:
  ret void
}

define void @av2_inloop_cdef_lr_frame(ptr %img, i32 %w, i32 %h, i32 %cdef_str) {
entry:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %npix = mul i64 %w64, %h64
  %nbytes = shl i64 %npix, 2
  %tmp_frame = call ptr @malloc(i64 %nbytes)
  %win = alloca [64 x i32], align 16
  %blk = alloca [16 x i32], align 16
  %out_blk = alloca [16 x i32], align 16
  %pcw = alloca [9 x i32], align 16
  ; Gentle AV2 PC-Wiener restoration kernel (sum = 128)
  store [9 x i32] [i32 4, i32 8, i32 4, i32 8, i32 80, i32 8, i32 4, i32 8, i32 4], ptr %pcw, align 16
  %nbx = lshr i32 %w, 2
  %nby = lshr i32 %h, 2
  br label %cby
cby:
  %by = phi i32 [ 0, %entry ], [ %byn, %cby_e ]
  br label %cbx
cbx:
  %bx = phi i32 [ 0, %cby ], [ %bxn, %cbx_e ]
  call void @fc_load_blk(ptr %img, i32 %w, i32 %bx, i32 %by, ptr %blk)
  call void @fc_load_win8x8(ptr %img, i32 %w, i32 %h, i32 %bx, i32 %by, ptr %win)
  %dir = call i32 @av2_cdef_find_dir_4x4(ptr %blk)
  call void @av2_cdef_filter_4x4(ptr %win, i32 %cdef_str, i32 %dir, ptr %out_blk)
  call void @fc_store_blk(ptr %tmp_frame, i32 %w, i32 %bx, i32 %by, ptr %out_blk)
  br label %cbx_e
cbx_e:
  %bxn = add i32 %bx, 1
  %bxc = icmp slt i32 %bxn, %nbx
  br i1 %bxc, label %cbx, label %cby_e
cby_e:
  %byn = add i32 %by, 1
  %byc = icmp slt i32 %byn, %nby
  br i1 %byc, label %cby, label %lr_start

lr_start:
  br label %lby
lby:
  %y = phi i32 [ 0, %lr_start ], [ %yn, %lby_e ]
  br label %lbx
lbx:
  %x = phi i32 [ 0, %lby ], [ %xn, %lbx_e ]
  call void @fc_load_win8x8(ptr %tmp_frame, i32 %w, i32 %h, i32 %x, i32 %y, ptr %win)
  call void @av2_lr_pc_wiener_4x4(ptr %win, ptr %pcw, ptr %out_blk)
  call void @fc_store_blk(ptr %img, i32 %w, i32 %x, i32 %y, ptr %out_blk)
  br label %lbx_e
lbx_e:
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, %nbx
  br i1 %xc, label %lbx, label %lby_e
lby_e:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, %nby
  br i1 %yc, label %lby, label %done
done:
  call void @free(ptr %tmp_frame)
  ret void
}

; ============================================================================
; Unified Arbitrary-W x H 3-Plane YUV 4:2:0 MSAC Encoder & Decoder
; Packs 3 sequential OBU frames (Y: WxH, U: W/2xH/2, V: W/2xH/2) + CDEF/LR
; ============================================================================
define i64 @av2_encode_yuv420_wx_h_msac(
    ptr %y_in, ptr %u_in, ptr %v_in,
    i32 %w, i32 %h, i32 %base_q, ptr %out_buf, i64 %cap) {
entry:
  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  ; Prefix 3x i64 byte lengths (24 bytes) followed by Y, U, V OBU streams
  %p_y = getelementptr inbounds i8, ptr %out_buf, i64 24
  %cap_y = sub i64 %cap, 24
  %ly = call i64 @av2_encode_frame_wx_h_msac(ptr %y_in, i32 %w, i32 %h, i32 %base_q, i32 8, ptr %p_y, i64 %cap_y)
  %off_u = add i64 24, %ly
  %p_u = getelementptr inbounds i8, ptr %out_buf, i64 %off_u
  %cap_u = sub i64 %cap, %off_u
  %lu = call i64 @av2_encode_frame_wx_h_msac(ptr %u_in, i32 %cw, i32 %ch, i32 %base_q, i32 4, ptr %p_u, i64 %cap_u)
  %off_v = add i64 %off_u, %lu
  %p_v = getelementptr inbounds i8, ptr %out_buf, i64 %off_v
  %cap_v = sub i64 %cap, %off_v
  %lv = call i64 @av2_encode_frame_wx_h_msac(ptr %v_in, i32 %cw, i32 %ch, i32 %base_q, i32 4, ptr %p_v, i64 %cap_v)

  %h0 = getelementptr inbounds i64, ptr %out_buf, i64 0
  %h1 = getelementptr inbounds i64, ptr %out_buf, i64 1
  %h2 = getelementptr inbounds i64, ptr %out_buf, i64 2
  store i64 %ly, ptr %h0, align 8
  store i64 %lu, ptr %h1, align 8
  store i64 %lv, ptr %h2, align 8
  %tot = add i64 %off_v, %lv
  ret i64 %tot
}

define i32 @av2_decode_yuv420_wx_h_msac(
    ptr %in_buf, ptr %y_out, ptr %u_out, ptr %v_out, ptr %out_w, ptr %out_h) {
entry:
  %h0 = getelementptr inbounds i64, ptr %in_buf, i64 0
  %h1 = getelementptr inbounds i64, ptr %in_buf, i64 1
  %h2 = getelementptr inbounds i64, ptr %in_buf, i64 2
  %ly = load i64, ptr %h0, align 8
  %lu = load i64, ptr %h1, align 8
  %lv = load i64, ptr %h2, align 8
  %cw = alloca i32, align 4
  %ch = alloca i32, align 4

  %p_y = getelementptr inbounds i8, ptr %in_buf, i64 24
  %rc_y = call i32 @av2_decode_frame_wx_h_msac(ptr %p_y, i64 %ly, ptr %y_out, ptr %out_w, ptr %out_h)
  %off_u = add i64 24, %ly
  %p_u = getelementptr inbounds i8, ptr %in_buf, i64 %off_u
  %rc_u = call i32 @av2_decode_frame_wx_h_msac(ptr %p_u, i64 %lu, ptr %u_out, ptr %cw, ptr %ch)
  %off_v = add i64 %off_u, %lu
  %p_v = getelementptr inbounds i8, ptr %in_buf, i64 %off_v
  %rc_v = call i32 @av2_decode_frame_wx_h_msac(ptr %p_v, i64 %lv, ptr %v_out, ptr %cw, ptr %ch)

  %w = load i32, ptr %out_w, align 4
  %h = load i32, ptr %out_h, align 4
  call void @av2_inloop_cdef_lr_frame(ptr %y_out, i32 %w, i32 %h, i32 8)

  %s1 = or i32 %rc_y, %rc_u
  %s2 = or i32 %s1, %rc_v
  ret i32 %s2
}

; ============================================================================
; Arbitrary-W x H Bi-Predicted OPFL B-Frame Encoder & Decoder over 15-bit MSAC
; ============================================================================
define i64 @av2_encode_b_frame_wx_h_msac(
    ptr %src_y, ptr %ref0, ptr %ref1,
    i32 %w, i32 %h, i32 %base_q, ptr %out_buf, i64 %cap) {
entry:
  %ctx = alloca %Av2FrameContext, align 8
  %enc = alloca %Av2MsacEnc, align 8
  %src_blk = alloca [16 x i32], align 16
  %p0_blk = alloca [16 x i32], align 16
  %p1_blk = alloca [16 x i32], align 16
  %pred_blk = alloca [16 x i32], align 16
  %res_blk = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16

  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q)
  call void @av2_msac_enc_init(ptr %enc, ptr %out_buf, i64 %cap, i32 0)
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)
  %nbx = lshr i32 %w, 2
  %nby = lshr i32 %h, 2
  br label %by_l
by_l:
  %by = phi i32 [ 0, %entry ], [ %byn, %by_e ]
  br label %bx_l
bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bxn, %bx_e ]
  call void @fc_load_blk(ptr %src_y, i32 %w, i32 %bx, i32 %by, ptr %src_blk)
  call void @fc_load_blk(ptr %ref0, i32 %w, i32 %bx, i32 %by, ptr %p0_blk)
  call void @fc_load_blk(ptr %ref1, i32 %w, i32 %bx, i32 %by, ptr %p1_blk)
  call void @av2_inter_opfl_refine_4x4(ptr %p0_blk, ptr %p1_blk, ptr %pred_blk)
  br label %sub_l
sub_l:
  %i = phi i32 [ 0, %bx_l ], [ %in, %sub_l ]
  %ps = getelementptr inbounds [16 x i32], ptr %src_blk, i32 0, i32 %i
  %pp = getelementptr inbounds [16 x i32], ptr %pred_blk, i32 0, i32 %i
  %pr = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %i
  %vs = load i32, ptr %ps, align 4
  %vp = load i32, ptr %pp, align 4
  %vr = sub i32 %vs, %vp
  store i32 %vr, ptr %pr, align 4
  %in = add i32 %i, 1
  %sc = icmp slt i32 %in, 16
  br i1 %sc, label %sub_l, label %tx_l
tx_l:
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_txb_msac_encode_4x4(ptr %enc, ptr %qcoeff, ptr %p_txb)
  br label %bx_e
bx_e:
  %bxn = add i32 %bx, 1
  %bxc = icmp slt i32 %bxn, %nbx
  br i1 %bxc, label %bx_l, label %by_e
by_e:
  %byn = add i32 %by, 1
  %byc = icmp slt i32 %byn, %nby
  br i1 %byc, label %by_l, label %fin
fin:
  %tot = call i64 @av2_msac_enc_finish(ptr %enc)
  ret i64 %tot
}

define i32 @av2_decode_b_frame_wx_h_msac(
    ptr %in_buf, i64 %in_len, ptr %ref0, ptr %ref1,
    i32 %w, i32 %h, i32 %base_q, ptr %out_y) {
entry:
  %ctx = alloca %Av2FrameContext, align 8
  %dec = alloca %Av2Msac, align 8
  %p0_blk = alloca [16 x i32], align 16
  %p1_blk = alloca [16 x i32], align 16
  %pred_blk = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q)
  call void @av2_msac_init(ptr %dec, ptr %in_buf, i64 %in_len, i32 0)
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)
  %nbx = lshr i32 %w, 2
  %nby = lshr i32 %h, 2
  br label %by_l
by_l:
  %by = phi i32 [ 0, %entry ], [ %byn, %by_e ]
  br label %bx_l
bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bxn, %bx_e ]
  call void @fc_load_blk(ptr %ref0, i32 %w, i32 %bx, i32 %by, ptr %p0_blk)
  call void @fc_load_blk(ptr %ref1, i32 %w, i32 %bx, i32 %by, ptr %p1_blk)
  call void @av2_inter_opfl_refine_4x4(ptr %p0_blk, ptr %p1_blk, ptr %pred_blk)
  call void @av2_txb_msac_decode_4x4(ptr %dec, ptr %qcoeff, ptr %p_txb)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %add_l
add_l:
  %i = phi i32 [ 0, %bx_l ], [ %in, %add_l ]
  %pp = getelementptr inbounds [16 x i32], ptr %pred_blk, i32 0, i32 %i
  %pr = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %i
  %po = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %i
  %vp = load i32, ptr %pp, align 4
  %vr = load i32, ptr %pr, align 4
  %vs = add i32 %vp, %vr
  %vc = call i32 @fc_clamp255(i32 %vs)
  store i32 %vc, ptr %po, align 4
  %in = add i32 %i, 1
  %ac = icmp slt i32 %in, 16
  br i1 %ac, label %add_l, label %bx_e
bx_e:
  call void @fc_store_blk(ptr %out_y, i32 %w, i32 %bx, i32 %by, ptr %rec_blk)
  %bxn = add i32 %bx, 1
  %bxc = icmp slt i32 %bxn, %nbx
  br i1 %bxc, label %bx_l, label %by_e
by_e:
  %byn = add i32 %by, 1
  %byc = icmp slt i32 %byn, %nby
  br i1 %byc, label %by_l, label %done
done:
  ret i32 0
}

; ============================================================================
; Temporal Inter P-Frame (Zero-MV Skip + Residual MSAC/TXB) — Arbitrary W x H
; Updates %ref_io in-place so encoder and decoder stay 100% drift-free.
; Wire format: [u32 w][u32 h][u32 base_q][MSAC payload]
; ============================================================================
define i64 @av2_encode_p_frame_wx_h_msac(
    ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %base_q, i32 %skip_th,
    ptr %out_buf, i64 %cap) {
entry:
  %ctx = alloca %Av2FrameContext, align 8
  %enc = alloca %Av2MsacEnc, align 8
  %src_blk = alloca [16 x i32], align 16
  %ref_blk = alloca [16 x i32], align 16
  %res_blk = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  %hw = getelementptr inbounds i32, ptr %out_buf, i64 0
  %hh = getelementptr inbounds i32, ptr %out_buf, i64 1
  %hq = getelementptr inbounds i32, ptr %out_buf, i64 2
  store i32 %w, ptr %hw, align 4
  store i32 %h, ptr %hh, align 4
  store i32 %base_q, ptr %hq, align 4

  %p_pay = getelementptr inbounds i8, ptr %out_buf, i64 12
  %pay_cap = sub i64 %cap, 12
  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q)
  call void @av2_msac_enc_init(ptr %enc, ptr %p_pay, i64 %pay_cap, i32 0)
  %p_sk = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 3, i32 0
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)
  %nbx = lshr i32 %w, 2
  %nby = lshr i32 %h, 2
  br label %by_l

by_l:
  %by = phi i32 [ 0, %entry ], [ %byn, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bxn, %bx_next ]
  call void @fc_load_blk(ptr %src, i32 %w, i32 %bx, i32 %by, ptr %src_blk)
  call void @fc_load_blk(ptr %ref_io, i32 %w, i32 %bx, i32 %by, ptr %ref_blk)
  %sad = call i32 @av2_sad_4x4(ptr %src_blk, ptr %ref_blk)
  %do_sk = icmp sle i32 %sad, %skip_th
  br i1 %do_sk, label %emit_skip, label %emit_res

emit_skip:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_sk, i32 1)
  br label %bx_next

emit_res:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_sk, i32 1)
  br label %sub_l

sub_l:
  %si = phi i32 [ 0, %emit_res ], [ %sin, %sub_l ]
  %ps = getelementptr inbounds [16 x i32], ptr %src_blk, i32 0, i32 %si
  %pr = getelementptr inbounds [16 x i32], ptr %ref_blk, i32 0, i32 %si
  %po = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %si
  %vs = load i32, ptr %ps, align 4
  %vr = load i32, ptr %pr, align 4
  %vd = sub i32 %vs, %vr
  store i32 %vd, ptr %po, align 4
  %sin = add i32 %si, 1
  %sc = icmp slt i32 %sin, 16
  br i1 %sc, label %sub_l, label %tx_l

tx_l:
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_txb_msac_encode_4x4(ptr %enc, ptr %qcoeff, ptr %p_txb)
  %is_z = call i1 @fc_qcoeff_is_zero(ptr %qcoeff)
  br i1 %is_z, label %bx_next, label %recon

recon:
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %add_l

add_l:
  %ai = phi i32 [ 0, %recon ], [ %ain, %add_l ]
  %pap = getelementptr inbounds [16 x i32], ptr %ref_blk, i32 0, i32 %ai
  %par = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %ai
  %pao = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %ai
  %vap = load i32, ptr %pap, align 4
  %var = load i32, ptr %par, align 4
  %vsum = add i32 %vap, %var
  %vcl = call i32 @fc_clamp255(i32 %vsum)
  store i32 %vcl, ptr %pao, align 4
  %ain = add i32 %ai, 1
  %ac = icmp slt i32 %ain, 16
  br i1 %ac, label %add_l, label %store_rec

store_rec:
  call void @fc_store_blk(ptr %ref_io, i32 %w, i32 %bx, i32 %by, ptr %rec_blk)
  br label %bx_next

bx_next:
  %bxn = add i32 %bx, 1
  %bxc = icmp slt i32 %bxn, %nbx
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %byn = add i32 %by, 1
  %byc = icmp slt i32 %byn, %nby
  br i1 %byc, label %by_l, label %fin

fin:
  %pbytes = call i64 @av2_msac_enc_finish(ptr %enc)
  %tot = add i64 %pbytes, 12
  ret i64 %tot
}

define i32 @av2_decode_p_frame_wx_h_msac(
    ptr %in_buf, i64 %in_len, ptr %ref_io, ptr %out_w, ptr %out_h) {
entry:
  %ok_len = icmp uge i64 %in_len, 12
  br i1 %ok_len, label %go, label %err

go:
  %ctx = alloca %Av2FrameContext, align 8
  %dec = alloca %Av2Msac, align 8
  %ref_blk = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  %hw = getelementptr inbounds i32, ptr %in_buf, i64 0
  %hh = getelementptr inbounds i32, ptr %in_buf, i64 1
  %hq = getelementptr inbounds i32, ptr %in_buf, i64 2
  %w = load i32, ptr %hw, align 4
  %h = load i32, ptr %hh, align 4
  %bq = load i32, ptr %hq, align 4
  store i32 %w, ptr %out_w, align 4
  store i32 %h, ptr %out_h, align 4

  %p_pay = getelementptr inbounds i8, ptr %in_buf, i64 12
  %pay_len = sub i64 %in_len, 12
  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %bq)
  call void @av2_msac_init(ptr %dec, ptr %p_pay, i64 %pay_len, i32 0)
  %p_sk = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 3, i32 0
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %bq)
  %nbx = lshr i32 %w, 2
  %nby = lshr i32 %h, 2
  br label %by_l

by_l:
  %by = phi i32 [ 0, %go ], [ %byn, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bxn, %bx_next ]
  %sk = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_sk, i32 1)
  %is_sk = icmp ne i32 %sk, 0
  br i1 %is_sk, label %bx_next, label %dec_res

dec_res:
  %nz = call i32 @av2_txb_msac_decode_4x4_nz(ptr %dec, ptr %qcoeff, ptr %p_txb)
  %is_z = icmp eq i32 %nz, 0
  br i1 %is_z, label %bx_next, label %apply_res

apply_res:
  call void @fc_load_blk(ptr %ref_io, i32 %w, i32 %bx, i32 %by, ptr %ref_blk)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %add_l

add_l:
  %ai = phi i32 [ 0, %apply_res ], [ %ain, %add_l ]
  %pap = getelementptr inbounds [16 x i32], ptr %ref_blk, i32 0, i32 %ai
  %par = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %ai
  %pao = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %ai
  %vap = load i32, ptr %pap, align 4
  %var = load i32, ptr %par, align 4
  %vsum = add i32 %vap, %var
  %vcl = call i32 @fc_clamp255(i32 %vsum)
  store i32 %vcl, ptr %pao, align 4
  %ain = add i32 %ai, 1
  %ac = icmp slt i32 %ain, 16
  br i1 %ac, label %add_l, label %store_rec

store_rec:
  call void @fc_store_blk(ptr %ref_io, i32 %w, i32 %bx, i32 %by, ptr %rec_blk)
  br label %bx_next

bx_next:
  %bxn = add i32 %bx, 1
  %bxc = icmp slt i32 %bxn, %nbx
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %byn = add i32 %by, 1
  %byc = icmp slt i32 %byn, %nby
  br i1 %byc, label %by_l, label %done

done:
  ret i32 0

err:
  ret i32 -1
}

; 3-Plane YUV 4:2:0 Inter P-Frame Encoder & Decoder ([u64 ly][u64 lu][u64 lv][Y][U][V])
define i64 @av2_encode_yuv420_p_frame(
    ptr %y_in, ptr %u_in, ptr %v_in,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    i32 %w, i32 %h, i32 %base_q, i32 %skip_th, ptr %out_buf, i64 %cap) {
entry:
  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  %p_y = getelementptr inbounds i8, ptr %out_buf, i64 24
  %cap_y = sub i64 %cap, 24
  %ly = call i64 @av2_encode_p_frame_wx_h_msac(ptr %y_in, ptr %ry_io, i32 %w, i32 %h, i32 %base_q, i32 %skip_th, ptr %p_y, i64 %cap_y)
  %off_u = add i64 24, %ly
  %p_u = getelementptr inbounds i8, ptr %out_buf, i64 %off_u
  %cap_u = sub i64 %cap, %off_u
  %lu = call i64 @av2_encode_p_frame_wx_h_msac(ptr %u_in, ptr %ru_io, i32 %cw, i32 %ch, i32 %base_q, i32 %skip_th, ptr %p_u, i64 %cap_u)
  %off_v = add i64 %off_u, %lu
  %p_v = getelementptr inbounds i8, ptr %out_buf, i64 %off_v
  %cap_v = sub i64 %cap, %off_v
  %lv = call i64 @av2_encode_p_frame_wx_h_msac(ptr %v_in, ptr %rv_io, i32 %cw, i32 %ch, i32 %base_q, i32 %skip_th, ptr %p_v, i64 %cap_v)

  %h0 = getelementptr inbounds i64, ptr %out_buf, i64 0
  %h1 = getelementptr inbounds i64, ptr %out_buf, i64 1
  %h2 = getelementptr inbounds i64, ptr %out_buf, i64 2
  store i64 %ly, ptr %h0, align 8
  store i64 %lu, ptr %h1, align 8
  store i64 %lv, ptr %h2, align 8
  %tot = add i64 %off_v, %lv
  ret i64 %tot
}

define i32 @av2_decode_yuv420_p_frame(
    ptr %in_buf, ptr %ry_io, ptr %ru_io, ptr %rv_io, ptr %out_w, ptr %out_h) {
entry:
  %h0 = getelementptr inbounds i64, ptr %in_buf, i64 0
  %h1 = getelementptr inbounds i64, ptr %in_buf, i64 1
  %h2 = getelementptr inbounds i64, ptr %in_buf, i64 2
  %ly = load i64, ptr %h0, align 8
  %lu = load i64, ptr %h1, align 8
  %lv = load i64, ptr %h2, align 8
  %cw = alloca i32, align 4
  %ch = alloca i32, align 4

  %p_y = getelementptr inbounds i8, ptr %in_buf, i64 24
  %rc_y = call i32 @av2_decode_p_frame_wx_h_msac(ptr %p_y, i64 %ly, ptr %ry_io, ptr %out_w, ptr %out_h)
  %off_u = add i64 24, %ly
  %p_u = getelementptr inbounds i8, ptr %in_buf, i64 %off_u
  %rc_u = call i32 @av2_decode_p_frame_wx_h_msac(ptr %p_u, i64 %lu, ptr %ru_io, ptr %cw, ptr %ch)
  %off_v = add i64 %off_u, %lu
  %p_v = getelementptr inbounds i8, ptr %in_buf, i64 %off_v
  %rc_v = call i32 @av2_decode_p_frame_wx_h_msac(ptr %p_v, i64 %lv, ptr %rv_io, ptr %cw, ptr %ch)

  %s1 = or i32 %rc_y, %rc_u
  %s2 = or i32 %s1, %rc_v
  ret i32 %s2
}
