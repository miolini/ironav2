; ============================================================================
; IronAV2 — Pure LLVM 23 IR Spec-Compliant AVM v15.0.0 Inter P-Frame Encoder
;   100% pure LLVM 23 IR (opaque pointers, zero C/C++).
;   Produces real AVM v15.0.0 OBU_REGULAR_FRAME (obu_type=7) bitstreams
;   verified bit-exact against official VideoLAN dav2d (--strict 1) and
;   IronAV2's own AVM v15.0.0 Inter decoder (@avm_v15_dec_frame).
; ============================================================================

%BitWriter  = type { ptr, i64, i64 }
%AvmMsacEnc = type { i64, i32, i32, ptr, i64, i64 }

%AvmCoreCtx = type {
  [768 x i16], [96 x i16], [8 x i16], [36 x i16], [30 x i16], [24 x i16],
  [600 x i16], [72 x i16], [27 x i16], [30 x i16], [33 x i16], [36 x i16],
  [36 x i16], [36 x i16], [36 x i16], [6 x i16], [72 x i16], [3300 x i16],
  [180 x i16], [1600 x i16], [140 x i16], [112 x i16], [56 x i16], [120 x i16],
  [36 x i16], [96 x i16], [28 x i16], [32 x i16],
  [1024 x i8], [64 x i8], [1024 x i8], [64 x i8], [3072 x i8], [192 x i8],
  i32, i32, i32, i32, i32, i32, i32, i32, i32,
  ptr, ptr, ptr,
  [6 x i16], i32, [4096 x i8], i32
}

%AvmInterCtx = type {
  [24 x i16], [36 x i16], [108 x i16], [35 x i16],
  [90 x i16], [112 x i16], [362 x i16],
  [8 x ptr], [8 x ptr], [8 x ptr],
  [8 x i32], [8 x i32], [8 x i32],
  [7 x i32], [7 x i32],
  i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32,
  ptr, ptr, ptr, ptr, ptr,
  [40 x i32], i32, i32,
  [8 x i32], [8 x [15292 x i8]], [8 x [1534 x i8]],
  [72 x i16], [8 x [144 x i8]], [8 x [12 x i8]],
  ptr,
  [13 x ptr], [13 x ptr], [13 x ptr],
  [4 x ptr], i32
}

@avm_cdf_part_dir = external constant [264 x i16]

declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias nocapture writeonly, ptr noalias nocapture readonly, i64, i1 immarg)
declare i32 @llvm.ctlz.i32(i32, i1 immarg)
declare i32 @llvm.smin.i32(i32, i32)
declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.abs.i32(i32, i1)
declare ptr @malloc(i64)
declare void @free(ptr)

; BitWriter & OBU helpers
declare void @av2_bw_init(ptr, ptr, i64)
declare void @av2_bw_write_bit(ptr, i32)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare void @av2_bw_write_uvlc(ptr, i32)
declare void @av2_bw_byte_align(ptr)
declare i64 @av2_bw_bytes_written(ptr)

; MSAC encoder & keyframe helpers (ir/avm_v15_enc.ll)
declare void @avm_v15_msac_enc_init(ptr, ptr, i64)
declare void @avm_v15_msac_enc_symbol(ptr, i32, ptr, i32, i32)
declare void @avm_v15_msac_enc_bit(ptr, i32)
declare void @avm_v15_msac_enc_literal(ptr, i32, i32)
declare i64 @avm_v15_msac_enc_finish(ptr)
declare i64 @avm_v15_write_td_obu(ptr)
declare i64 @avm_v15_wrap_obu(ptr, i64, i32, ptr, i64)
declare i32 @avm_v15_encode_txb_ex(ptr, ptr, i32, i32, i32, i32, ptr, ptr, i32, ptr)
declare void @enc_fwd_dct_quant(ptr, i32, ptr, i32, i32, i32, ptr)
declare void @enc_intra_leaf(ptr, ptr, ptr, ptr, ptr, i32, i32, i32)
declare void @enc_write_bt_split(ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32)

; Core & Inter decoder helpers (exact shared logic!)
declare void @avm_v15_core_ctx_init(ptr, i32, i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_set_part_ctx(ptr, i32, i32, i32)
declare void @avm_v15_mark_coded_and_dc(ptr, i32, i32, i32, i32)
declare void @avm_v15_clear_txb_ent(ptr, i32, i32, i32, i32)
declare void @avm_v15_idct2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_idct2d_dc_add_8bit(i32, ptr, i32, i32)
declare void @avm_v15_mc_8bit(ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_inter_reset_cdfs(ptr)
declare ptr @avm_mi_ptr(ptr, i32, i32)
declare void @avm_mi_fill_rect(ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_setup_ref_mv_list(ptr, i32, i32, i32, i32, i32, ptr, ptr)

; ============================================================================
; 1. Exact AVM v15.0.0 OBU_REGULAR_FRAME (INTER P-Frame) Header Writer
; ============================================================================

define i64 @avm_v15_write_inter_hdr(ptr %out, i64 %cap, i32 %w, i32 %h,
                                    i32 %base_q, i32 %order_hint, i32 %rff) {
entry:
  %bw = alloca %BitWriter, align 8
  call void @av2_bw_init(ptr %bw, ptr %out, i64 %cap)

  ; first_tile=1(1b), mfh_id=0(uvlc), sh_id=0(uvlc)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)

  ; OBU_REGULAR_FRAME: is_inter=1(1b), immediate_output=1(1b), frame_size_override=0(1b), order_hint(8b)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  %oh8 = and i32 %order_hint, 255
  %oh64 = zext i32 %oh8 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %oh64, i32 8)

  ; signal_primary_ref_frame=1(1b), cross_frame_context=0(1b), primary_ref_frame=7(3b -> PRIMARY_REF_NONE)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 7, i32 3)

  ; refresh_frame_flags(8b)
  %rff8 = and i32 %rff, 255
  %rff64 = zext i32 %rff8 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %rff64, i32 8)

  ; allow_ibc=0(1b)
  call void @av2_bw_write_bit(ptr %bw, i32 0)

  ; fr_mv_precision: 1 (1b -> QPEL, mvp=2, prec=5)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  ; interp_filter: switchable=0(1b) + EIGHTTAP_REGULAR=00(2b)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)

  ; disable_cdf_update=0(1b)
  call void @av2_bw_write_bit(ptr %bw, i32 0)

  ; tile_info: uniform=1(1b), if sb_cols>1 write 0, if sb_rows>1 write 0 (1x1 tile)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  %w63 = add i32 %w, 63
  %sbc = lshr i32 %w63, 6
  %h63 = add i32 %h, 63
  %sbr = lshr i32 %h63, 6
  %mc  = icmp sgt i32 %sbc, 1
  br i1 %mc, label %w_tc0, label %chk_tr
w_tc0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %chk_tr
chk_tr:
  %mr  = icmp sgt i32 %sbr, 1
  br i1 %mr, label %w_tr0, label %w_quant
w_tr0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_quant

w_quant:
  %q64 = zext i32 %base_q to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %q64, i32 8)
  ; seg_en=0(1b), qm_en=0(1b), delta_q_present=0(1b if base_q != 0)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  %qnz = icmp ne i32 %base_q, 0
  br i1 %qnz, label %w_dq0, label %w_dbf
w_dq0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_dbf

w_dbf:
  ; deblock: dby0=0, dby1=0 (2 bits)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  ; tx_mode=0 (LARGEST, 1b), reference_mode=0 (SINGLE_REF, 1b), skip_mode=0 (1b), reduced_txtp_set=2 (2b -> 10)
  ; Total 5 bits: 00010 = 2
  call void @av2_bw_write_bits(ptr %bw, i64 2, i32 5)

  call void @av2_bw_byte_align(ptr %bw)
  %hlen = call i64 @av2_bw_bytes_written(ptr %bw)
  ret i64 %hlen
}

; ============================================================================
; 2. Exact AVM v15.0.0 Shell MVD Encoder (Inverse of @avm_read_shell_mvd)
; ============================================================================

define internal void @avm_msac_enc_quniform(ptr %e, i32 %v, i32 %n) {
entry:
  %le1 = icmp sle i32 %n, 1
  br i1 %le1, label %done, label %enc
enc:
  %lz = call i32 @llvm.ctlz.i32(i32 %n, i1 true)
  %l  = sub i32 32, %lz
  %lm1 = sub i32 %l, 1
  %shl = shl i32 1, %l
  %m   = sub i32 %shl, %n
  %ltm = icmp slt i32 %v, %m
  br i1 %ltm, label %short_v, label %long_v
short_v:
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %v, i32 %lm1)
  ret void
long_v:
  %vm = add i32 %v, %m
  %hi = lshr i32 %vm, 1
  %lo = and i32 %vm, 1
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %hi, i32 %lm1)
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %lo)
  ret void
done:
  ret void
}

; Encode (dr, dc) in 1/8-pel units (for prec=5/qpel, dr/dc are multiples of 2 -> lsb=1)
define void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 %prec, i32 %upd, i32 %dr, i32 %dc) {
entry:
  %nmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 6, i64 0
  %nmc  = add i32 %prec, 11
  %nmc0 = ashr i32 %nmc, 1
  %nmc1 = sub i32 %nmc, %nmc0
  %lsb  = sub i32 6, %prec

  %adr = call i32 @llvm.abs.i32(i32 %dr, i1 false)
  %adc = call i32 @llvm.abs.i32(i32 %dc, i1 false)
  %srow = lshr i32 %adr, %lsb
  %scol = lshr i32 %adc, %lsb
  %sidx = add i32 %srow, %scol

  ; Compute shell class sc and cls_off
  %lt2 = icmp slt i32 %sidx, 2
  br i1 %lt2, label %sc_small, label %sc_big
sc_small:
  br label %sc_ready
sc_big:
  %slz = call i32 @llvm.ctlz.i32(i32 %sidx, i1 true)
  %sc_b = sub i32 31, %slz
  %b_sh = shl i32 1, %sc_b
  %off_b = sub i32 %sidx, %b_sh
  br label %sc_ready
sc_ready:
  %sc      = phi i32 [ 0, %sc_small ], [ %sc_b, %sc_big ]
  %cls_off = phi i32 [ %sidx, %sc_small ], [ %off_b, %sc_big ]

  ; Encode shell_set
  %is_s1 = icmp sge i32 %sc, %nmc0
  %sset = zext i1 %is_s1 to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sset, ptr %nmvc, i32 2, i32 %upd)
  br i1 %is_s1, label %enc_s1, label %enc_s0

enc_s0:
  %c0_m = mul i32 %prec, 12
  %c0_o = add i32 %c0_m, 6
  %c0_64 = zext i32 %c0_o to i64
  %pc0 = getelementptr inbounds i16, ptr %nmvc, i64 %c0_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sc, ptr %pc0, i32 %nmc0, i32 %upd)
  br label %enc_off

enc_s1:
  %c1_m = mul i32 %prec, 12
  %c1_o = add i32 %c1_m, 90
  %c1_64 = zext i32 %c1_o to i64
  %pc1 = getelementptr inbounds i16, ptr %nmvc, i64 %c1_64
  %sc_rem = sub i32 %sc, %nmc0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sc_rem, ptr %pc1, i32 %nmc1, i32 %upd)
  br label %enc_off

enc_off:
  %o_lt2 = icmp slt i32 %sc, 2
  br i1 %o_lt2, label %off_low, label %chk_c2

off_low:
  %ol_m = mul i32 %sc, 6
  %ol_o = add i32 %ol_m, 180
  %ol_64 = zext i32 %ol_o to i64
  %pol = getelementptr inbounds i16, ptr %nmvc, i64 %ol_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cls_off, ptr %pol, i32 2, i32 %upd)
  br label %chk_sidx

chk_c2:
  %o_eq2 = icmp eq i32 %sc, 2
  br i1 %o_eq2, label %off_c2, label %off_other

off_c2:
  %pc2 = getelementptr inbounds i16, ptr %nmvc, i64 192
  %c2_gt0 = icmp sgt i32 %cls_off, 0
  %c2_b0 = zext i1 %c2_gt0 to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %c2_b0, ptr %pc2, i32 2, i32 %upd)
  br i1 %c2_gt0, label %c2_1, label %chk_sidx
c2_1:
  %c2_gt1 = icmp sgt i32 %cls_off, 1
  %c2_b1 = zext i1 %c2_gt1 to i32
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %c2_b1)
  br i1 %c2_gt1, label %c2_2, label %chk_sidx
c2_2:
  %c2_b2 = sub i32 %cls_off, 2
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %c2_b2)
  br label %chk_sidx

off_other:
  br label %oo_loop
oo_loop:
  %oi = phi i32 [ 0, %off_other ], [ %oi_n, %oo_body ]
  %ood = icmp sge i32 %oi, %sc
  br i1 %ood, label %chk_sidx, label %oo_body
oo_body:
  %oo_m = mul i32 %oi, 6
  %oo_o = add i32 %oo_m, 198
  %oo_64 = zext i32 %oo_o to i64
  %poo = getelementptr inbounds i16, ptr %nmvc, i64 %oo_64
  %ob0 = lshr i32 %cls_off, %oi
  %ob  = and i32 %ob0, 1
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ob, ptr %poo, i32 2, i32 %upd)
  %oi_n = add i32 %oi, 1
  br label %oo_loop

chk_sidx:
  %sidx_z = icmp sle i32 %sidx, 0
  br i1 %sidx_z, label %done, label %enc_col

enc_col:
  %max_pair = ashr i32 %sidx, 1
  %c_is_hi = icmp sgt i32 %scol, %max_pair
  %cbit = zext i1 %c_is_hi to i32
  %s_sub_c = sub i32 %sidx, %scol
  %pidx = select i1 %c_is_hi, i32 %s_sub_c, i32 %scol

  %has_pair = icmp sgt i32 %max_pair, 0
  br i1 %has_pair, label %tu_start, label %chk_cb

tu_start:
  %max_ib = call i32 @llvm.smin.i32(i32 %max_pair, i32 2)
  br label %tu_loop
tu_loop:
  %ti = phi i32 [ 0, %tu_start ], [ %ti_n, %tu_cont ]
  %tdone = icmp sge i32 %ti, %max_ib
  br i1 %tdone, label %tu_rem_chk, label %tu_body
tu_body:
  %tctx = call i32 @llvm.smin.i32(i32 %ti, i32 1)
  %tc_m = mul i32 %tctx, 6
  %tc_o = add i32 %tc_m, 294
  %tc_64 = zext i32 %tc_o to i64
  %ptc = getelementptr inbounds i16, ptr %nmvc, i64 %tc_64
  %gt_ti = icmp sgt i32 %pidx, %ti
  %tb = zext i1 %gt_ti to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %tb, ptr %ptc, i32 2, i32 %upd)
  br i1 %gt_ti, label %tu_cont, label %chk_cb
tu_cont:
  %ti_n = add i32 %ti, 1
  br label %tu_loop
tu_rem_chk:
  %gt2 = icmp sgt i32 %max_pair, 2
  %ge2 = icmp sge i32 %pidx, 2
  %need_q = and i1 %gt2, %ge2
  br i1 %need_q, label %tu_quni, label %chk_cb
tu_quni:
  %rem_v = sub i32 %pidx, 2
  %rem_n = sub i32 %max_pair, 1
  call void @avm_msac_enc_quniform(ptr %e, i32 %rem_v, i32 %rem_n)
  br label %chk_cb

chk_cb:
  %at_max = icmp eq i32 %pidx, %max_pair
  %sidx_ev0 = and i32 %sidx, 1
  %is_ev = icmp eq i32 %sidx_ev0, 0
  %skip_cb = and i1 %at_max, %is_ev
  br i1 %skip_cb, label %enc_signs, label %wr_cb
wr_cb:
  %cictx = call i32 @llvm.smin.i32(i32 %sc, i32 3)
  %ci_m = mul i32 %cictx, 6
  %ci_o = add i32 %ci_m, 306
  %ci_64 = zext i32 %ci_o to i64
  %pci = getelementptr inbounds i16, ptr %nmvc, i64 %ci_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cbit, ptr %pci, i32 2, i32 %upd)
  br label %enc_signs

enc_signs:
  %dr_nz = icmp ne i32 %srow, 0
  br i1 %dr_nz, label %wr_sr, label %chk_sc
wr_sr:
  %sr_b = icmp slt i32 %dr, 0
  %sr   = zext i1 %sr_b to i32
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %sr)
  br label %chk_sc
chk_sc:
  %dc_nz = icmp ne i32 %scol, 0
  br i1 %dc_nz, label %wr_sc, label %done
wr_sc:
  %sc_neg = icmp slt i32 %dc, 0
  %sc_i = zext i1 %sc_neg to i32
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %sc_i)
  br label %done
done:
  ret void
}

; ============================================================================
; 3. Fast Multi-Scale Diamond + Qpel Motion Estimation (16x16)
; ============================================================================

define internal i32 @enc_sad_16x16_raw(ptr %src, i32 %src_st, ptr %ref, i32 %ref_st,
                                       i32 %w, i32 %h, i32 %bx, i32 %by, i32 %dx, i32 %dy) {
entry:
  %st_s = sext i32 %src_st to i64
  %st_r = sext i32 %ref_st to i64
  %wm1  = sub i32 %w, 1
  %hm1  = sub i32 %h, 1
  br label %ly
ly:
  %j = phi i32 [ 0, %entry ], [ %jn, %ly_e ]
  %sad_y = phi i32 [ 0, %entry ], [ %sad_x, %ly_e ]
  %sy = add i32 %by, %j
  %ry0 = add i32 %sy, %dy
  %ry1 = call i32 @llvm.smax.i32(i32 %ry0, i32 0)
  %ry  = call i32 @llvm.smin.i32(i32 %ry1, i32 %hm1)
  %sy64 = sext i32 %sy to i64
  %ry64 = sext i32 %ry to i64
  %rs_row = mul i64 %sy64, %st_s
  %rr_row = mul i64 %ry64, %st_r
  br label %lx
lx:
  %i = phi i32 [ 0, %ly ], [ %in, %lx ]
  %sad_c = phi i32 [ %sad_y, %ly ], [ %sad_x, %lx ]
  %sx = add i32 %bx, %i
  %rx0 = add i32 %sx, %dx
  %rx1 = call i32 @llvm.smax.i32(i32 %rx0, i32 0)
  %rx  = call i32 @llvm.smin.i32(i32 %rx1, i32 %wm1)
  %sx64 = sext i32 %sx to i64
  %rx64 = sext i32 %rx to i64
  %is = add i64 %rs_row, %sx64
  %ir = add i64 %rr_row, %rx64
  %ps = getelementptr inbounds i8, ptr %src, i64 %is
  %pr = getelementptr inbounds i8, ptr %ref, i64 %ir
  %vs8 = load i8, ptr %ps, align 1
  %vr8 = load i8, ptr %pr, align 1
  %vs = zext i8 %vs8 to i32
  %vr = zext i8 %vr8 to i32
  %df = sub i32 %vs, %vr
  %ad = call i32 @llvm.abs.i32(i32 %df, i1 false)
  %sad_x = add i32 %sad_c, %ad
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, 16
  br i1 %xc, label %lx, label %ly_e
ly_e:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, 16
  br i1 %yc, label %ly, label %done
done:
  ret i32 %sad_x
}

define internal i32 @enc_sad_16x16_buf(ptr %src, i32 %src_st, i32 %bx, i32 %by, ptr %pred) {
entry:
  %st_s = sext i32 %src_st to i64
  br label %ly
ly:
  %j = phi i32 [ 0, %entry ], [ %jn, %ly_e ]
  %sad_y = phi i32 [ 0, %entry ], [ %sad_x, %ly_e ]
  %sy = add i32 %by, %j
  %sy64 = sext i32 %sy to i64
  %rs_row = mul i64 %sy64, %st_s
  %p_row = shl i32 %j, 4
  br label %lx
lx:
  %i = phi i32 [ 0, %ly ], [ %in, %lx ]
  %sad_c = phi i32 [ %sad_y, %ly ], [ %sad_x, %lx ]
  %sx = add i32 %bx, %i
  %sx64 = sext i32 %sx to i64
  %is = add i64 %rs_row, %sx64
  %ps = getelementptr inbounds i8, ptr %src, i64 %is
  %pi = add i32 %p_row, %i
  %pi64 = zext i32 %pi to i64
  %pp = getelementptr inbounds i8, ptr %pred, i64 %pi64
  %vs8 = load i8, ptr %ps, align 1
  %vp8 = load i8, ptr %pp, align 1
  %vs = zext i8 %vs8 to i32
  %vp = zext i8 %vp8 to i32
  %df = sub i32 %vs, %vp
  %ad = call i32 @llvm.abs.i32(i32 %df, i1 false)
  %sad_x = add i32 %sad_c, %ad
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, 16
  br i1 %xc, label %lx, label %ly_e
ly_e:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, 16
  br i1 %yc, label %ly, label %done
done:
  ret i32 %sad_x
}

@me_dx_tbl = private constant [4 x i32] [ i32 0, i32 0, i32 -1, i32 1 ], align 4
@me_dy_tbl = private constant [4 x i32] [ i32 -1, i32 1, i32 0, i32 0 ], align 4

; Multi-scale diamond full-pel + half-pel + qpel ME around (pred_r, pred_c) in 1/8-pel units
; Returns best SAD and stores best (mv_r, mv_c) in 1/8-pel units (multiples of 2 for qpel)
define internal i32 @enc_me_search_16x16(ptr %src, ptr %ref, i32 %st, i32 %w, i32 %h,
                                         i32 %bx, i32 %by, i32 %pmv_r, i32 %pmv_c,
                                         ptr %out_r, ptr %out_c) {
entry:
  %tmp = alloca [256 x i8], align 16
  ; Start from (0,0) and rounded predictor
  %s0 = call i32 @enc_sad_16x16_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 0, i32 0)
  %pr_i = ashr i32 %pmv_r, 3
  %pc_i = ashr i32 %pmv_c, 3
  %sp = call i32 @enc_sad_16x16_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %pc_i, i32 %pr_i)
  %p_bet = icmp slt i32 %sp, %s0
  %ir0 = select i1 %p_bet, i32 %pr_i, i32 0
  %ic0 = select i1 %p_bet, i32 %pc_i, i32 0
  %bs0 = select i1 %p_bet, i32 %sp, i32 %s0
  br label %step_loop

step_loop:
  %step = phi i32 [ 8, %entry ], [ %step_n, %step_next ]
  %br_s = phi i32 [ %ir0, %entry ], [ %br_d, %step_next ]
  %bc_s = phi i32 [ %ic0, %entry ], [ %bc_d, %step_next ]
  %bs_s = phi i32 [ %bs0, %entry ], [ %bs_d, %step_next ]
  br label %dir_loop

dir_loop:
  %di = phi i32 [ 0, %step_loop ], [ %din, %dir_loop ]
  %br_d = phi i32 [ %br_s, %step_loop ], [ %br_dn, %dir_loop ]
  %bc_d = phi i32 [ %bc_s, %step_loop ], [ %bc_dn, %dir_loop ]
  %bs_d = phi i32 [ %bs_s, %step_loop ], [ %bs_dn, %dir_loop ]
  %di64 = zext i32 %di to i64
  %pdx = getelementptr inbounds [4 x i32], ptr @me_dx_tbl, i64 0, i64 %di64
  %pdy = getelementptr inbounds [4 x i32], ptr @me_dy_tbl, i64 0, i64 %di64
  %ddx = load i32, ptr %pdx, align 4
  %ddy = load i32, ptr %pdy, align 4
  %sdx = mul i32 %ddx, %step
  %sdy = mul i32 %ddy, %step
  %cr  = add i32 %br_s, %sdy
  %cc  = add i32 %bc_s, %sdx
  %cs  = call i32 @enc_sad_16x16_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %cc, i32 %cr)
  %c_bet = icmp slt i32 %cs, %bs_d
  %br_dn = select i1 %c_bet, i32 %cr, i32 %br_d
  %bc_dn = select i1 %c_bet, i32 %cc, i32 %bc_d
  %bs_dn = select i1 %c_bet, i32 %cs, i32 %bs_d
  %din = add i32 %di, 1
  %dc_c = icmp slt i32 %din, 4
  br i1 %dc_c, label %dir_loop, label %step_next

step_next:
  %step_n = lshr i32 %step, 1
  %more_s = icmp sgt i32 %step_n, 0
  br i1 %more_s, label %step_loop, label %subpel_init

subpel_init:
  ; Convert full-pel (br_dn, bc_dn) to 1/8-pel (<< 3) and refine at half-pel (+/-4) & qpel (+/-2)
  %mr0 = shl i32 %br_dn, 3
  %mc0 = shl i32 %bc_dn, 3
  br label %sp_step

sp_step:
  %sp_st = phi i32 [ 4, %subpel_init ], [ %sp_stn, %sp_next ]
  %sr_s  = phi i32 [ %mr0, %subpel_init ], [ %sr_d, %sp_next ]
  %sc_s  = phi i32 [ %mc0, %subpel_init ], [ %sc_d, %sp_next ]
  %ss_s  = phi i32 [ %bs_dn, %subpel_init ], [ %ss_d, %sp_next ]
  br label %sp_dir

sp_dir:
  %sdi = phi i32 [ 0, %sp_step ], [ %sdin, %sp_dir ]
  %sr_d = phi i32 [ %sr_s, %sp_step ], [ %sr_dn, %sp_dir ]
  %sc_d = phi i32 [ %sc_s, %sp_step ], [ %sc_dn, %sp_dir ]
  %ss_d = phi i32 [ %ss_s, %sp_step ], [ %ss_dn, %sp_dir ]
  %sdi64 = zext i32 %sdi to i64
  %psdx = getelementptr inbounds [4 x i32], ptr @me_dx_tbl, i64 0, i64 %sdi64
  %psdy = getelementptr inbounds [4 x i32], ptr @me_dy_tbl, i64 0, i64 %sdi64
  %sddx = load i32, ptr %psdx, align 4
  %sddy = load i32, ptr %psdy, align 4
  %ssdx = mul i32 %sddx, %sp_st
  %ssdy = mul i32 %sddy, %sp_st
  %scr  = add i32 %sr_s, %ssdy
  %scc  = add i32 %sc_s, %ssdx
  %scr16 = shl i32 %scr, 1
  %scc16 = shl i32 %scc, 1
  call void @avm_v15_mc_8bit(ptr %ref, i32 %st, i32 %w, i32 %h, ptr %tmp, i32 16, i32 16, i32 16, i32 %bx, i32 %by, i32 %scr16, i32 %scc16, i32 0)
  %scs = call i32 @enc_sad_16x16_buf(ptr %src, i32 %st, i32 %bx, i32 %by, ptr %tmp)
  ; Small bias (16) so sub-pel must meaningfully beat integer pel
  %scs_b = add i32 %scs, 16
  %sc_bet = icmp slt i32 %scs_b, %ss_d
  %sr_dn = select i1 %sc_bet, i32 %scr, i32 %sr_d
  %sc_dn = select i1 %sc_bet, i32 %scc, i32 %sc_d
  %ss_dn = select i1 %sc_bet, i32 %scs, i32 %ss_d
  %sdin = add i32 %sdi, 1
  %sdc_c = icmp slt i32 %sdin, 4
  br i1 %sdc_c, label %sp_dir, label %sp_next

sp_next:
  %sp_stn = lshr i32 %sp_st, 1
  %sp_more = icmp sge i32 %sp_stn, 2
  br i1 %sp_more, label %sp_step, label %me_done

me_done:
  store i32 %sr_dn, ptr %out_r, align 4
  store i32 %sc_dn, ptr %out_c, align 4
  ret i32 %ss_dn
}

; ============================================================================
; 4. Exact AVM v15.0.0 Inter Block Encoder (16x16 leaf: SKIP / GLOBAL / NEAR / NEW)
; ============================================================================

define internal i32 @enc_is_all_zero(ptr %q, i32 %n2) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %in, %next ]
  %i64 = zext i32 %i to i64
  %p = getelementptr inbounds i32, ptr %q, i64 %i64
  %v = load i32, ptr %p, align 4
  %nz = icmp ne i32 %v, 0
  br i1 %nz, label %ret0, label %next
next:
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, %n2
  br i1 %c, label %loop, label %ret1
ret0:
  ret i32 0
ret1:
  ret i32 1
}

define internal void @enc_inter_leaf(ptr %ictx, ptr %e,
                                     ptr %y_src, ptr %u_src, ptr %v_src,
                                     ptr %ref_y, ptr %ref_u, ptr %ref_v,
                                     i32 %mi_row, i32 %mi_col) {
entry:
  %stk_r  = alloca [8 x i32], align 4
  %stk_c  = alloca [8 x i32], align 4
  %me_r_p = alloca i32, align 4
  %me_c_p = alloca i32, align 4
  %pred_y = alloca [256 x i8], align 16
  %pred_u = alloca [64 x i8], align 16
  %pred_v = alloca [64 x i8], align 16
  %qy     = alloca [256 x i32], align 16
  %qu     = alloca [64 x i32], align 16
  %qv     = alloca [64 x i32], align 16
  %dq     = alloca [256 x i32], align 16

  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %p_upd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 28
  %upd = load i32, ptr %p_upd, align 4
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_w  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_h  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_ys = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %p_uvs = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %p_cy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %p_cu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %p_cv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %fw  = load i32, ptr %p_w, align 4
  %fh  = load i32, ptr %p_h, align 4
  %ys  = load i32, ptr %p_ys, align 4
  %uvs = load i32, ptr %p_uvs, align 4
  %cy  = load ptr, ptr %p_cy, align 8
  %cu  = load ptr, ptr %p_cu, align 8
  %cv  = load ptr, ptr %p_cv, align 8
  %f38 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 38
  %qstep = load i32, ptr %f38, align 4

  ; Spatial neighbors (exact match with avm_v15_decode_block_inter!)
  %r_bot = add i32 %mi_row, 3
  %c_rgt = add i32 %mi_col, 3
  %has_a = icmp sgt i32 %mi_row, 0
  %has_l = icmp sgt i32 %mi_col, 0
  %in_bot = icmp slt i32 %r_bot, %mir
  %in_rgt = icmp slt i32 %c_rgt, %mic
  %ok_lb = and i1 %has_l, %in_bot
  %ok_ar = and i1 %has_a, %in_rgt

  br i1 %has_a, label %ld_a, label %no_a
ld_a:
  %rm1 = sub i32 %mi_row, 1
  %pa = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %mi_col)
  %a_fl = load i32, ptr %pa, align 4
  br label %chk_l
no_a:
  br label %chk_l
chk_l:
  %afl = phi i32 [ %a_fl, %ld_a ], [ 0, %no_a ]
  br i1 %has_l, label %ld_l, label %no_l
ld_l:
  %cm1 = sub i32 %mi_col, 1
  %pl = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm1)
  %l_fl = load i32, ptr %pl, align 4
  br label %chk_lb
no_l:
  br label %chk_lb
chk_lb:
  %lfl = phi i32 [ %l_fl, %ld_l ], [ 0, %no_l ]
  br i1 %ok_lb, label %ld_lb, label %no_lb
ld_lb:
  %cm1_b = sub i32 %mi_col, 1
  %plb = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm1_b)
  %lb_fl = load i32, ptr %plb, align 4
  br label %chk_ar
no_lb:
  br label %chk_ar
chk_ar:
  %flb = phi i32 [ %lb_fl, %ld_lb ], [ 0, %no_lb ]
  br i1 %ok_ar, label %ld_ar, label %no_ar
ld_ar:
  %rm1_r = sub i32 %mi_row, 1
  %par = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1_r, i32 %c_rgt)
  %ar_fl = load i32, ptr %par, align 4
  br label %build_n2
no_ar:
  br label %build_n2

build_n2:
  %far = phi i32 [ %ar_fl, %ld_ar ], [ 0, %no_ar ]
  %n0_is_lb = and i1 %ok_lb, true
  %n0_no_lb = xor i1 %ok_lb, true
  %n0_is_ar = and i1 %n0_no_lb, %ok_ar
  %not_ar = xor i1 %ok_ar, true
  %n0_no_ar = and i1 %n0_no_lb, %not_ar
  %n0_is_l  = and i1 %n0_no_ar, %has_l
  %not_l = xor i1 %has_l, true
  %n0_no_l = and i1 %n0_no_ar, %not_l
  %n0_is_a = and i1 %n0_no_l, %has_a
  %has_n0_0 = or i1 %ok_lb, %ok_ar
  %has_n0_1 = or i1 %has_l, %has_a
  %has_n0 = or i1 %has_n0_0, %has_n0_1
  %n0_v0 = select i1 %n0_is_a, i32 %afl, i32 0
  %n0_v1 = select i1 %n0_is_l, i32 %lfl, i32 %n0_v0
  %n0_v2 = select i1 %n0_is_ar, i32 %far, i32 %n0_v1
  %n0_fl = select i1 %n0_is_lb, i32 %flb, i32 %n0_v2

  %n1_ar = and i1 %n0_is_lb, %ok_ar
  %n1_l0 = and i1 %n0_is_lb, %not_ar
  %n1_l1 = or i1 %n1_l0, %n0_is_ar
  %n1_l  = and i1 %n1_l1, %has_l
  %n1_a0 = and i1 %n1_l1, %not_l
  %n1_a1 = or i1 %n1_a0, %n0_is_l
  %n1_a  = and i1 %n1_a1, %has_a
  %has_n1_0 = or i1 %n1_ar, %n1_l
  %has_n1 = or i1 %has_n1_0, %n1_a
  %n1_v0 = select i1 %n1_a, i32 %afl, i32 0
  %n1_v1 = select i1 %n1_l, i32 %lfl, i32 %n1_v0
  %n1_fl = select i1 %n1_ar, i32 %far, i32 %n1_v1

  ; 1. Encode is_inter = 1
  %n0_is_i = and i32 %n0_fl, 1
  %n1_is_i = and i32 %n1_fl, 1
  %n0_intra = xor i32 %n0_is_i, 1
  %n1_intra = xor i32 %n1_is_i, 1
  %both_av = and i1 %has_n0, %has_n1
  %both_in = and i32 %n0_intra, %n1_intra
  %any_in = or i32 %n0_intra, %n1_intra
  %both_in_b = icmp ne i32 %both_in, 0
  %ctx_both = select i1 %both_in_b, i32 3, i32 %any_in
  %ctx_one = shl i32 %n0_intra, 1
  %ctx_e = select i1 %has_n0, i32 %ctx_one, i32 0
  %ii_ctx = select i1 %both_av, i32 %ctx_both, i32 %ctx_e
  %ii_o = mul i32 %ii_ctx, 6
  %ii_64 = zext i32 %ii_o to i64
  %p_iic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 0, i64 %ii_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_iic, i32 2, i32 %upd)

  ; 2. Build spatial MV reference stack & run ME to pick GLOBALMV(1) vs NEARMV(0) vs NEWMV(2)
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 4, i32 4, i32 0, ptr %stk_r, ptr %stk_c)
  %rmv_r = load i32, ptr %stk_r, align 4
  %rmv_c = load i32, ptr %stk_c, align 4
  %bx = shl i32 %mi_col, 2
  %by = shl i32 %mi_row, 2
  %sad_gm = call i32 @enc_sad_16x16_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 0, i32 0)
  %sad_me = call i32 @enc_me_search_16x16(ptr %y_src, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %rmv_r, i32 %rmv_c, ptr %me_r_p, ptr %me_c_p)
  %me_r = load i32, ptr %me_r_p, align 4
  %me_c = load i32, ptr %me_c_p, align 4

  ; Bias: GLOBALMV (0,0) costs 0 MV bits; NEARMV (rmv) costs 1 DRL bit; NEWMV costs DRL + MVD bits
  %dr_new = sub i32 %me_r, %rmv_r
  %dc_new = sub i32 %me_c, %rmv_c
  %me_r0 = icmp eq i32 %me_r, 0
  %me_c0 = icmp eq i32 %me_c, 0
  %is_zero_mv = and i1 %me_r0, %me_c0
  %dr_n0 = icmp eq i32 %dr_new, 0
  %dc_n0 = icmp eq i32 %dc_new, 0
  %is_near_mv = and i1 %dr_n0, %dc_n0
  %me_cost_new = add i32 %sad_me, 96
  %use_gm_0 = icmp sle i32 %sad_gm, %me_cost_new
  %use_gm   = or i1 %is_zero_mv, %use_gm_0
  %mode_0   = select i1 %is_near_mv, i32 0, i32 2
  %mode     = select i1 %use_gm, i32 1, i32 %mode_0
  %mv_r_0   = select i1 %is_near_mv, i32 %rmv_r, i32 %me_r
  %mv_c_0   = select i1 %is_near_mv, i32 %rmv_c, i32 %me_c
  %mv_r     = select i1 %use_gm, i32 0, i32 %mv_r_0
  %mv_c     = select i1 %use_gm, i32 0, i32 %mv_c_0

  ; 3. Run exact 8-tap MC for Y (16x16), U (8x8), V (8x8)
  %mv_r16 = shl i32 %mv_r, 1
  %mv_c16 = shl i32 %mv_c, 1
  %uv_w = lshr i32 %fw, 1
  %uv_h = lshr i32 %fh, 1
  %cbx  = lshr i32 %bx, 1
  %cby  = lshr i32 %by, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %pred_y, i32 16, i32 16, i32 16, i32 %bx,  i32 %by,  i32 %mv_r16, i32 %mv_c16, i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pred_u, i32 8,  i32 8,  i32 8,  i32 %cbx, i32 %cby, i32 %mv_r,   i32 %mv_c,   i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pred_v, i32 8,  i32 8,  i32 8,  i32 %cbx, i32 %cby, i32 %mv_r,   i32 %mv_c,   i32 0)

  ; 4. Forward DCT + Quantize Y, U, V to determine skip_txfm!
  %ys64 = sext i32 %ys to i64
  %uvs64 = sext i32 %uvs to i64
  %by64 = zext i32 %by to i64
  %bx64 = zext i32 %bx to i64
  %yoff0 = mul i64 %by64, %ys64
  %yoff  = add i64 %yoff0, %bx64
  %pys = getelementptr inbounds i8, ptr %y_src, i64 %yoff
  %pyd = getelementptr inbounds i8, ptr %cy, i64 %yoff
  %cby64 = zext i32 %cby to i64
  %cbx64 = zext i32 %cbx to i64
  %uvoff0 = mul i64 %cby64, %uvs64
  %uvoff  = add i64 %uvoff0, %cbx64
  %pus = getelementptr inbounds i8, ptr %u_src, i64 %uvoff
  %pud = getelementptr inbounds i8, ptr %cu, i64 %uvoff
  %pvs = getelementptr inbounds i8, ptr %v_src, i64 %uvoff
  %pvd = getelementptr inbounds i8, ptr %cv, i64 %uvoff

  call void @enc_fwd_dct_quant(ptr %pys, i32 %ys,  ptr %pred_y, i32 16, i32 2, i32 %qstep, ptr %qy)
  call void @enc_fwd_dct_quant(ptr %pus, i32 %uvs, ptr %pred_u, i32 8,  i32 1, i32 %qstep, ptr %qu)
  call void @enc_fwd_dct_quant(ptr %pvs, i32 %uvs, ptr %pred_v, i32 8,  i32 1, i32 %qstep, ptr %qv)
  %zy = call i32 @enc_is_all_zero(ptr %qy, i32 256)
  %zu = call i32 @enc_is_all_zero(ptr %qu, i32 64)
  %zv = call i32 @enc_is_all_zero(ptr %qv, i32 64)
  %zyu = and i32 %zy, %zu
  %skip_txfm = and i32 %zyu, %zv

  ; 5. Encode skip_txfm
  %n0_sk0 = lshr i32 %n0_fl, 1
  %n0_sk1 = and i32 %n0_sk0, 1
  %n0_sk = select i1 %has_n0, i32 %n0_sk1, i32 0
  %n1_sk0 = lshr i32 %n1_fl, 1
  %n1_sk1 = and i32 %n1_sk0, 1
  %n1_sk = select i1 %has_n1, i32 %n1_sk1, i32 0
  %sk_ctx = add i32 %n0_sk, %n1_sk
  %sk_o = mul i32 %sk_ctx, 6
  %sk_64 = zext i32 %sk_o to i64
  %p_skc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 1, i64 %sk_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %skip_txfm, ptr %p_skc, i32 2, i32 %upd)

  ; (single_ref = 0 bits since num_total_refs == 1 when rff = 0xFF!)

  ; 6. Compute mode_ctx (exact match with avm_v15_decode_block_inter) & encode inter_single_mode
  %a_is_i = and i32 %afl, 1
  %a_rf0 = lshr i32 %afl, 2
  %a_rf1 = and i32 %a_rf0, 15
  %a_inter_b = icmp ne i32 %a_is_i, 0
  %a_has_r = and i1 %has_a, %a_inter_b
  %l_is_i = and i32 %lfl, 1
  %l_rf0 = lshr i32 %lfl, 2
  %l_rf1 = and i32 %l_rf0, 15
  %l_inter_b = icmp ne i32 %l_is_i, 0
  %l_has_r = and i1 %has_l, %l_inter_b

  %lb_i = and i32 %flb, 1
  %lb_r0 = lshr i32 %flb, 2
  %lb_r = and i32 %lb_r0, 15
  %lb_m0 = lshr i32 %flb, 6
  %lb_m = and i32 %lb_m0, 3
  %lb_ok0 = icmp ne i32 %lb_i, 0
  %lb_ok1 = icmp eq i32 %lb_r, 0
  %lb_mt = and i1 %lb_ok0, %lb_ok1
  %lb_m2 = icmp eq i32 %lb_m, 2
  %lb_nm = and i1 %lb_mt, %lb_m2

  %ar_i = and i32 %far, 1
  %ar_r0 = lshr i32 %far, 2
  %ar_r = and i32 %ar_r0, 15
  %ar_m0 = lshr i32 %far, 6
  %ar_m = and i32 %ar_m0, 3
  %ar_ok0 = icmp ne i32 %ar_i, 0
  %ar_ok1 = icmp eq i32 %ar_r, 0
  %ar_mt = and i1 %ar_ok0, %ar_ok1
  %ar_m2 = icmp eq i32 %ar_m, 2
  %ar_nm = and i1 %ar_mt, %ar_m2

  %l0_m0 = lshr i32 %lfl, 6
  %l0_m = and i32 %l0_m0, 3
  %l0_ok1 = icmp eq i32 %l_rf1, 0
  %l0_mt = and i1 %l_has_r, %l0_ok1
  %l0_m2 = icmp eq i32 %l0_m, 2
  %l0_nm = and i1 %l0_mt, %l0_m2

  %a0_m0 = lshr i32 %afl, 6
  %a0_m = and i32 %a0_m0, 3
  %a0_ok1 = icmp eq i32 %a_rf1, 0
  %a0_mt = and i1 %a_has_r, %a0_ok1
  %a0_m2 = icmp eq i32 %a0_m, 2
  %a0_nm = and i1 %a0_mt, %a0_m2

  %col_m = or i1 %lb_mt, %l0_mt
  %row_m = or i1 %ar_mt, %a0_mt
  %any_nm0 = or i1 %lb_nm, %ar_nm
  %any_nm1 = or i1 %l0_nm, %a0_nm
  %any_nm = or i1 %any_nm0, %any_nm1
  %cm_i = zext i1 %col_m to i32
  %rm_i = zext i1 %row_m to i32
  %nm_i = select i1 %any_nm, i32 2, i32 0
  %mctx0 = add i32 %cm_i, %rm_i
  %mode_ctx = add i32 %mctx0, %nm_i

  %im_o = mul i32 %mode_ctx, 7
  %im_64 = zext i32 %im_o to i64
  %p_imc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3, i64 %im_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %mode, ptr %p_imc, i32 3, i32 %upd)

  ; 7. Encode DRL (drl_idx = 0 -> 1 symbol = 0 using drl_cdf[0][mode_ctx]) + Shell MVD if NEWMV
  %is_gm_b = icmp eq i32 %mode, 1
  br i1 %is_gm_b, label %copy_pred, label %wr_drl

wr_drl:
  %do1 = mul i32 %mode_ctx, 6
  %do64 = zext i32 %do1 to i64
  %p_dc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %do64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_dc, i32 2, i32 %upd)
  %is_new_b = icmp eq i32 %mode, 2
  br i1 %is_new_b, label %wr_mvd, label %copy_pred

wr_mvd:
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %dr_new, i32 %dc_new)
  br label %copy_pred

copy_pred:
  ; Copy MC prediction into cur_y/cur_u/cur_v
  br label %cpy_y
cpy_y:
  %yj = phi i32 [ 0, %copy_pred ], [ %yjn, %cpy_y ]
  %yj64 = zext i32 %yj to i64
  %yd_r = mul i64 %yj64, %ys64
  %yd_p = getelementptr inbounds i8, ptr %pyd, i64 %yd_r
  %ys_r = shl i32 %yj, 4
  %ys_r64 = zext i32 %ys_r to i64
  %ys_p = getelementptr inbounds [256 x i8], ptr %pred_y, i64 0, i64 %ys_r64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %yd_p, ptr align 1 %ys_p, i64 16, i1 false)
  %yjn = add i32 %yj, 1
  %yc_y = icmp slt i32 %yjn, 16
  br i1 %yc_y, label %cpy_y, label %cpy_uv_i

cpy_uv_i:
  br label %cpy_uv
cpy_uv:
  %uj = phi i32 [ 0, %cpy_uv_i ], [ %ujn, %cpy_uv ]
  %uj64 = zext i32 %uj to i64
  %uv_r = mul i64 %uj64, %uvs64
  %ud_p = getelementptr inbounds i8, ptr %pud, i64 %uv_r
  %vd_p = getelementptr inbounds i8, ptr %pvd, i64 %uv_r
  %us_r = shl i32 %uj, 3
  %us_r64 = zext i32 %us_r to i64
  %us_p = getelementptr inbounds [64 x i8], ptr %pred_u, i64 0, i64 %us_r64
  %vs_p = getelementptr inbounds [64 x i8], ptr %pred_v, i64 0, i64 %us_r64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ud_p, ptr align 1 %us_p, i64 8, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %vd_p, ptr align 1 %vs_p, i64 8, i1 false)
  %ujn = add i32 %uj, 1
  %uc_uv = icmp slt i32 %ujn, 8
  br i1 %uc_uv, label %cpy_uv, label %txb_chk

txb_chk:
  %cr = lshr i32 %mi_row, 1
  %cc = lshr i32 %mi_col, 1
  %is_sk = icmp ne i32 %skip_txfm, 0
  br i1 %is_sk, label %do_skip, label %do_txb

do_skip:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 0, i32 %mi_row, i32 %mi_col, i32 2)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 1, i32 %cr, i32 %cc, i32 1)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 2, i32 %cr, i32 %cc, i32 1)
  br label %fin_mi

do_txb:
  %p_itx = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %ey = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 0, i32 %mi_row, i32 %mi_col, i32 2, ptr %qy, ptr %dq, i32 1, ptr %p_itx)
  %hy = icmp sgt i32 %ey, 0
  br i1 %hy, label %idct_y, label %txb_u
idct_y:
  %ey1 = icmp eq i32 %ey, 1
  br i1 %ey1, label %idct_ydc, label %idct_yfull
idct_ydc:
  %ydc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %ydc, ptr %pyd, i32 %ys, i32 2)
  br label %txb_u
idct_yfull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pyd, i32 %ys, i32 2)
  br label %txb_u

txb_u:
  %eu = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 1, i32 %cr, i32 %cc, i32 1, ptr %qu, ptr %dq, i32 1, ptr null)
  %hu = icmp sgt i32 %eu, 0
  br i1 %hu, label %idct_u, label %txb_v
idct_u:
  %eu1 = icmp eq i32 %eu, 1
  br i1 %eu1, label %idct_udc, label %idct_ufull
idct_udc:
  %udc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %udc, ptr %pud, i32 %uvs, i32 1)
  br label %txb_v
idct_ufull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pud, i32 %uvs, i32 1)
  br label %txb_v

txb_v:
  %ev = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 2, i32 %cr, i32 %cc, i32 1, ptr %qv, ptr %dq, i32 1, ptr null)
  %hv = icmp sgt i32 %ev, 0
  br i1 %hv, label %idct_v, label %fin_mi
idct_v:
  %ev1 = icmp eq i32 %ev, 1
  br i1 %ev1, label %idct_vdc, label %idct_vfull
idct_vdc:
  %vdc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %vdc, ptr %pvd, i32 %uvs, i32 1)
  br label %fin_mi
idct_vfull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pvd, i32 %uvs, i32 1)
  br label %fin_mi

fin_mi:
  ; Update partition ctx, coded mask, and MI grid: flags = 1 | (skip<<1) | (ref<<2) | (mode<<6)
  call void @avm_v15_set_part_ctx(ptr %core, i32 %mi_row, i32 %mi_col, i32 2)
  call void @avm_v15_mark_coded_and_dc(ptr %core, i32 %mi_row, i32 %mi_col, i32 2, i32 1)
  %sk_sh = shl i32 %skip_txfm, 1
  %md_sh = shl i32 %mode, 6
  %fl0 = or i32 1, %sk_sh
  %fl  = or i32 %fl0, %md_sh
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 4, i32 4, i32 %fl, i32 %mv_r, i32 %mv_c)
  ret void
}

; ============================================================================
; 5. Binary-Tree Partition Driver & Top-Level P-Frame Encoder API
; ============================================================================

define internal void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e,
                                          ptr %y_src, ptr %u_src, ptr %v_src,
                                          ptr %ref_y, ptr %ref_u, ptr %ref_v,
                                          i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 37
  %mic = load i32, ptr %f36, align 4
  %mir = load i32, ptr %f37, align 4
  %oob_r = icmp sge i32 %mi_row, %mir
  %oob_c = icmp sge i32 %mi_col, %mic
  %oob = or i1 %oob_r, %oob_c
  br i1 %oob, label %ret_now, label %chk_sz

ret_now:
  ret void

chk_sz:
  %is64 = icmp eq i32 %bsl, 4
  br i1 %is64, label %sp64, label %chk32

sp64:
  call void @enc_write_bt_split(ptr %core, ptr %pdir_cdf, ptr %e, i32 %mi_row, i32 %mi_col, i32 4, i32 4, i32 3, i32 6, i32 1, i32 0)
  call void @enc_write_bt_split(ptr %core, ptr %pdir_cdf, ptr %e, i32 %mi_row, i32 %mi_col, i32 4, i32 3, i32 3, i32 5, i32 1, i32 1)
  %c8 = add i32 %mi_col, 8
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %mi_row, i32 %mi_col, i32 3)
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %mi_row, i32 %c8,     i32 3)
  %r8 = add i32 %mi_row, 8
  call void @enc_write_bt_split(ptr %core, ptr %pdir_cdf, ptr %e, i32 %r8, i32 %mi_col, i32 4, i32 3, i32 3, i32 5, i32 1, i32 1)
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %r8, i32 %mi_col, i32 3)
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %r8, i32 %c8,     i32 3)
  ret void

chk32:
  %is32 = icmp eq i32 %bsl, 3
  br i1 %is32, label %sp32, label %do_leaf16

sp32:
  call void @enc_write_bt_split(ptr %core, ptr %pdir_cdf, ptr %e, i32 %mi_row, i32 %mi_col, i32 3, i32 3, i32 2, i32 3, i32 1, i32 0)
  call void @enc_write_bt_split(ptr %core, ptr %pdir_cdf, ptr %e, i32 %mi_row, i32 %mi_col, i32 3, i32 2, i32 2, i32 2, i32 1, i32 1)
  %c4 = add i32 %mi_col, 4
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %mi_row, i32 %mi_col, i32 2)
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %mi_row, i32 %c4,     i32 2)
  %r4 = add i32 %mi_row, 4
  call void @enc_write_bt_split(ptr %core, ptr %pdir_cdf, ptr %e, i32 %r4, i32 %mi_col, i32 3, i32 2, i32 2, i32 2, i32 1, i32 1)
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %r4, i32 %mi_col, i32 2)
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %r4, i32 %c4,     i32 2)
  ret void

do_leaf16:
  call void @enc_write_bt_split(ptr %core, ptr %pdir_cdf, ptr %e, i32 %mi_row, i32 %mi_col, i32 2, i32 2, i32 1, i32 0, i32 0, i32 0)
  call void @enc_inter_leaf(ptr %ictx, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %mi_row, i32 %mi_col)
  ret void
}

; Top-level public API: Encode one spec-compliant AVM v15.0.0 Inter P-frame (TD + OBU_REGULAR_FRAME)
; Uses ref_y/ref_u/ref_v as previous frame (LAST_FRAME), writes exact recon into y_rec/u_rec/v_rec.
; Returns total OBU bytes written into out_buf.
define i64 @avm_v15_encode_pframe_obu(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ref_y, ptr %ref_u, ptr %ref_v,
    ptr %y_rec, ptr %u_rec, ptr %v_rec,
    i32 %w, i32 %h, i32 %base_q, i32 %order_hint,
    ptr %out_buf, i64 %out_cap) {
entry:
  %core = call ptr @malloc(i64 36864)
  %ictx = call ptr @malloc(i64 163840)
  call void @llvm.memset.p0.i64(ptr align 8 %ictx, i8 0, i64 163840, i1 false)
  %wp3 = add i32 %w, 3
  %mic = ashr i32 %wp3, 2
  %hp3 = add i32 %h, 3
  %mir = ashr i32 %hp3, 2
  %mi_cnt = mul i32 %mir, %mic
  %mi_sz0 = zext i32 %mi_cnt to i64
  %mi_sz  = shl i64 %mi_sz0, 4
  %mig    = call ptr @malloc(i64 %mi_sz)
  call void @llvm.memset.p0.i64(ptr align 8 %mig, i8 0, i64 %mi_sz, i1 false)

  %pdir_cdf = alloca [264 x i16], align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pdir_cdf, ptr align 2 @avm_cdf_part_dir, i64 528, i1 false)
  %msac = alloca %AvmMsacEnc, align 8

  call void @avm_v15_core_ctx_init(ptr %core, i32 %base_q, i32 1, i32 %w, i32 %h, ptr %y_rec, ptr %u_rec, ptr %v_rec)
  %f47 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 47
  store i32 0, ptr %f47, align 4
  %f49 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  store i32 15, ptr %f49, align 4

  call void @avm_inter_reset_cdfs(ptr %ictx)
  %uvs = lshr i32 %w, 1
  %fi15 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %fi16 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 16
  %fi17 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 17
  %fi18 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 18
  %fi19 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %fi20 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %fi21 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 21
  %fi22 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %fi23 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fi24 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %fi25 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %fi26 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %fi27 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %fi28 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 28
  %fi29 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 29
  %fi30 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %fi31 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %fi32 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %fi33 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %fi34 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  store i32 1, ptr %fi15, align 4          ; num_total_refs = 1
  store i32 1, ptr %fi16, align 4          ; is_inter_frame = 1
  store i32 5, ptr %fi17, align 4          ; prec = 5 (qpel)
  store i32 0, ptr %fi18, align 4          ; interp_filter = EIGHTTAP_REGULAR
  store i32 %order_hint, ptr %fi19, align 4
  store i32 8, ptr %fi20, align 4          ; oh_bits = 8
  store i32 1, ptr %fi21, align 4          ; max_drl_bits = 1
  store i32 %w, ptr %fi22, align 4
  store i32 %h, ptr %fi23, align 4
  store i32 %mir, ptr %fi24, align 4
  store i32 %mic, ptr %fi25, align 4
  store i32 %w, ptr %fi26, align 4
  store i32 %uvs, ptr %fi27, align 4
  store i32 1, ptr %fi28, align 4          ; allow_upd = 1
  store i32 8, ptr %fi29, align 4          ; ref_frames_seq = 8
  store ptr %core, ptr %fi30, align 8
  store ptr %mig, ptr %fi31, align 8
  store ptr %y_rec, ptr %fi32, align 8
  store ptr %u_rec, ptr %fi33, align 8
  store ptr %v_rec, ptr %fi34, align 8

  ; 1. Write OBU_TEMPORAL_DELIMITER
  %n_td = call i64 @avm_v15_write_td_obu(ptr %out_buf)
  %pf_cap = sub i64 %out_cap, %n_td
  %pf_tmp = call ptr @malloc(i64 %pf_cap)
  %hdr_len = call i64 @avm_v15_write_inter_hdr(ptr %pf_tmp, i64 %pf_cap, i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 255)
  %p_tile = getelementptr inbounds i8, ptr %pf_tmp, i64 %hdr_len
  %t_cap  = sub i64 %pf_cap, %hdr_len
  call void @avm_v15_msac_enc_init(ptr %msac, ptr %p_tile, i64 %t_cap)

  ; 2. Encode all 64x64 superblocks in raster order
  br label %sbr_l

sbr_l:
  %sbr = phi i32 [ 0, %entry ], [ %sbr_n, %sbr_e ]
  %sbr_d = icmp sge i32 %sbr, %mir
  br i1 %sbr_d, label %fin, label %sbr_init

sbr_init:
  %plp = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 29
  %ply = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 31
  %ple = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 33
  call void @llvm.memset.p0.i64(ptr align 1 %plp, i8 0, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %ply, i8 0, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %ple, i8 0, i64 192, i1 false)
  br label %sbc_l

sbc_l:
  %sbc = phi i32 [ 0, %sbr_init ], [ %sbc_n, %sbc_b ]
  %sbc_d = icmp sge i32 %sbc, %mic
  br i1 %sbc_d, label %sbr_e, label %sbc_b

sbc_b:
  %pic = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 48
  call void @llvm.memset.p0.i64(ptr align 1 %pic, i8 0, i64 4096, i1 false)
  call void @enc_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %msac,
                                 ptr %y_src, ptr %u_src, ptr %v_src,
                                 ptr %ref_y, ptr %ref_u, ptr %ref_v,
                                 i32 %sbr, i32 %sbc, i32 4)
  %sbc_n = add i32 %sbc, 16
  br label %sbc_l

sbr_e:
  %sbr_n = add i32 %sbr, 16
  br label %sbr_l

fin:
  %t_len = call i64 @avm_v15_msac_enc_finish(ptr %msac)
  %pf_plen = add i64 %hdr_len, %t_len
  %p_pf = getelementptr inbounds i8, ptr %out_buf, i64 %n_td
  %n_pf = call i64 @avm_v15_wrap_obu(ptr %p_pf, i64 %pf_cap, i32 7, ptr %pf_tmp, i64 %pf_plen)
  call void @free(ptr %pf_tmp)
  call void @free(ptr %mig)
  call void @free(ptr %ictx)
  call void @free(ptr %core)
  %total = add i64 %n_td, %n_pf
  ret i64 %total
}
