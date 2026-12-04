; IronAV2 — Pure LLVM IR End-to-End AV2 Frame Encoder & Decoder Pipeline
; Integrates pure LLVM IR bitstream/OBU/entropy layers with pure MLIR
; intra prediction, 2D DCT-II transform, quantization/dequantization, SAD,
; and in-loop deblocking kernels via bare-pointer ABI.
; 100% pure LLVM 23 IR.

%BitWriter = type { ptr, i64, i64 }
%BitReader = type { ptr, i64, i64 }
%Av2SeqHeader = type { i32, i32, i32, i32, i32, i32 }
%Av2FrameHeader = type { i32, i32, i32, i32, i32, i32 }
%Av2EcEnc = type { i64, i32, ptr, i64, i64, i32, i64, i32 }
%Av2EcDec = type { i32, i32, ptr, i64, i64 }

; Bitstream & OBU (ir/bitstream.ll, ir/obu.ll)
declare void @av2_bw_init(ptr, ptr, i64)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare i64 @av2_bw_bytes_written(ptr)
declare void @av2_br_init(ptr, ptr, i64)
declare i64 @av2_br_read_bits(ptr, i32)
declare void @av2_write_temporal_delimiter(ptr)
declare void @av2_write_seq_header_obu(ptr, ptr)
declare void @av2_obu_write_header(ptr, i32, i64)
declare i32 @av2_obu_read_header(ptr, ptr, ptr)
declare i32 @av2_read_seq_header_payload(ptr, ptr)
declare void @av2_write_frame_header(ptr, ptr)
declare i32 @av2_read_frame_header(ptr, ptr)

; Entropy coder (ir/entropy.ll)
declare void @av2_cdf_init_uniform(ptr, i32)
declare void @av2_ec_enc_init(ptr, ptr, i64)
declare void @av2_ec_encode_symbol(ptr, i32, ptr, i32, i32)
declare void @av2_ec_encode_bool(ptr, i32, i32)
declare void @av2_ec_encode_literal(ptr, i32, i32)
declare i64 @av2_ec_enc_finish(ptr)
declare void @av2_ec_dec_init(ptr, ptr, i64)
declare i32 @av2_ec_decode_symbol(ptr, ptr, i32, i32)
declare i32 @av2_ec_decode_bool(ptr, i32)
declare i32 @av2_ec_decode_literal(ptr, i32)
declare void @av2_ec_encode_txb4x4(ptr, ptr, ptr, ptr)
declare void @av2_ec_decode_txb4x4(ptr, ptr, ptr, ptr)

; MLIR Kernels (bare-ptr ABI)
declare void @av2_intra_predict_4x4(i32, ptr, ptr, i32, ptr)
declare i32 @av2_sad_4x4(ptr, ptr)
declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_idct4x4(ptr, ptr)
declare i32 @av2_qindex_to_step(i32)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)
declare void @av2_deblock_4x4(ptr, i32, i32)
declare void @av2_inter_opfl_refine_4x4(ptr, ptr, ptr)

; Helper: clamp i32 to [0, 255]
define internal i32 @clamp255(i32 %x) {
entry:
  %lt0 = icmp slt i32 %x, 0
  %a = select i1 %lt0, i32 0, i32 %x
  %gt255 = icmp sgt i32 %a, 255
  %b = select i1 %gt255, i32 255, i32 %a
  ret i32 %b
}

; Helper: extract 4x4 block from 16x16 i32 frame at (bx*4, by*4)
define internal void @load_block4x4(ptr %frame, i32 %bx, i32 %by, ptr %blk) {
entry:
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  br label %r_loop

r_loop:
  %r = phi i32 [ 0, %entry ], [ %r_next, %r_end ]
  br label %c_loop

c_loop:
  %c = phi i32 [ 0, %r_loop ], [ %c_next, %c_loop ]
  %y = add i32 %y0, %r
  %x = add i32 %x0, %c
  %y16 = shl i32 %y, 4
  %fidx = add i32 %y16, %x
  %fp = getelementptr inbounds i32, ptr %frame, i32 %fidx
  %val = load i32, ptr %fp, align 4
  %r4 = shl i32 %r, 2
  %bidx = add i32 %r4, %c
  %bp = getelementptr inbounds i32, ptr %blk, i32 %bidx
  store i32 %val, ptr %bp, align 4
  %c_next = add i32 %c, 1
  %cc = icmp slt i32 %c_next, 4
  br i1 %cc, label %c_loop, label %r_end

r_end:
  %r_next = add i32 %r, 1
  %rc = icmp slt i32 %r_next, 4
  br i1 %rc, label %r_loop, label %done

done:
  ret void
}

; Helper: store 4x4 block into 16x16 i32 frame at (bx*4, by*4)
define internal void @store_block4x4(ptr %frame, i32 %bx, i32 %by, ptr %blk) {
entry:
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  br label %r_loop

r_loop:
  %r = phi i32 [ 0, %entry ], [ %r_next, %r_end ]
  br label %c_loop

c_loop:
  %c = phi i32 [ 0, %r_loop ], [ %c_next, %c_loop ]
  %r4 = shl i32 %r, 2
  %bidx = add i32 %r4, %c
  %bp = getelementptr inbounds i32, ptr %blk, i32 %bidx
  %val = load i32, ptr %bp, align 4
  %y = add i32 %y0, %r
  %x = add i32 %x0, %c
  %y16 = shl i32 %y, 4
  %fidx = add i32 %y16, %x
  %fp = getelementptr inbounds i32, ptr %frame, i32 %fidx
  store i32 %val, ptr %fp, align 4
  %c_next = add i32 %c, 1
  %cc = icmp slt i32 %c_next, 4
  br i1 %cc, label %c_loop, label %r_end

r_end:
  %r_next = add i32 %r, 1
  %rc = icmp slt i32 %r_next, 4
  br i1 %rc, label %r_loop, label %done

done:
  ret void
}

; Helper: fetch top[4], left[4], and top_left from reconstructed 16x16 frame
define internal i32 @get_neighbors(ptr %recon, i32 %bx, i32 %by, ptr %top, ptr %left) {
entry:
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  %has_top = icmp sgt i32 %by, 0
  %has_left = icmp sgt i32 %bx, 0
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %loop ]
  %pt = getelementptr inbounds i32, ptr %top, i32 %i
  %pl = getelementptr inbounds i32, ptr %left, i32 %i

  ; Top pixel at (y0 - 1, x0 + i) or 128
  %ym1 = sub i32 %y0, 1
  %ty16 = shl i32 %ym1, 4
  %tx = add i32 %x0, %i
  %tidx = add i32 %ty16, %tx
  %tidx_safe = select i1 %has_top, i32 %tidx, i32 0
  %tp_src = getelementptr inbounds i32, ptr %recon, i32 %tidx_safe
  %t_loaded = load i32, ptr %tp_src, align 4
  %t_val = select i1 %has_top, i32 %t_loaded, i32 128
  store i32 %t_val, ptr %pt, align 4

  ; Left pixel at (y0 + i, x0 - 1) or 128
  %ly = add i32 %y0, %i
  %ly16 = shl i32 %ly, 4
  %xm1 = sub i32 %x0, 1
  %lidx = add i32 %ly16, %xm1
  %lidx_safe = select i1 %has_left, i32 %lidx, i32 0
  %lp_src = getelementptr inbounds i32, ptr %recon, i32 %lidx_safe
  %l_loaded = load i32, ptr %lp_src, align 4
  %l_val = select i1 %has_left, i32 %l_loaded, i32 128
  store i32 %l_val, ptr %pl, align 4

  %i_next = add i32 %i, 1
  %cont = icmp slt i32 %i_next, 4
  br i1 %cont, label %loop, label %tl_calc

tl_calc:
  %has_both = and i1 %has_top, %has_left
  %ym1_b = sub i32 %y0, 1
  %xm1_b = sub i32 %x0, 1
  %tly16 = shl i32 %ym1_b, 4
  %tlidx = add i32 %tly16, %xm1_b
  %tl_safe = select i1 %has_both, i32 %tlidx, i32 0
  %tl_ptr = getelementptr inbounds i32, ptr %recon, i32 %tl_safe
  %tl_loaded = load i32, ptr %tl_ptr, align 4
  %tl_val = select i1 %has_both, i32 %tl_loaded, i32 128
  ret i32 %tl_val
}

; Encode a single signed quantized coefficient via adaptive 4-ary magnitude token + escape
; Token 0 = zero, 1 = +/-1, 2 = +/-2, 3 = escape (10-bit literal magnitude)
define internal void @encode_qcoeff(ptr %enc, i32 %val, ptr %tok_cdf) {
entry:
  %is_zero = icmp eq i32 %val, 0
  br i1 %is_zero, label %emit_zero, label %nonzero

emit_zero:
  call void @av2_ec_encode_symbol(ptr %enc, i32 0, ptr %tok_cdf, i32 4, i32 1)
  ret void

nonzero:
  %is_neg = icmp slt i32 %val, 0
  %neg_v = sub i32 0, %val
  %mag = select i1 %is_neg, i32 %neg_v, i32 %val
  %sign = select i1 %is_neg, i32 1, i32 0

  %is_1 = icmp eq i32 %mag, 1
  %is_2 = icmp eq i32 %mag, 2
  %tok0 = select i1 %is_2, i32 2, i32 3
  %tok = select i1 %is_1, i32 1, i32 %tok0
  call void @av2_ec_encode_symbol(ptr %enc, i32 %tok, ptr %tok_cdf, i32 4, i32 1)
  call void @av2_ec_encode_bool(ptr %enc, i32 %sign, i32 16384)

  %is_esc = icmp eq i32 %tok, 3
  br i1 %is_esc, label %emit_esc, label %done

emit_esc:
  %mag_m3 = sub i32 %mag, 3
  call void @av2_ec_encode_literal(ptr %enc, i32 %mag_m3, i32 11)
  br label %done

done:
  ret void
}

define internal i32 @decode_qcoeff(ptr %dec, ptr %tok_cdf) {
entry:
  %tok = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %tok_cdf, i32 4, i32 1)
  %is_zero = icmp eq i32 %tok, 0
  br i1 %is_zero, label %ret_zero, label %nonzero

ret_zero:
  ret i32 0

nonzero:
  %sign = call i32 @av2_ec_decode_bool(ptr %dec, i32 16384)
  %is_esc = icmp eq i32 %tok, 3
  br i1 %is_esc, label %read_esc, label %apply_sign

read_esc:
  %rem = call i32 @av2_ec_decode_literal(ptr %dec, i32 11)
  %esc_mag = add i32 %rem, 3
  br label %apply_sign

apply_sign:
  %mag = phi i32 [ %tok, %nonzero ], [ %esc_mag, %read_esc ]
  %is_neg = icmp ne i32 %sign, 0
  %neg_m = sub i32 0, %mag
  %res = select i1 %is_neg, i32 %neg_m, i32 %mag
  ret i32 %res
}

; ============================================================================
; Public AV2 16x16 Keyframe Encoder -> OBU Bitstream
; ============================================================================

define i64 @av2_encode_frame_16x16(ptr %src_y, i32 %base_q_idx, ptr %out_obu, i64 %cap) {
entry:
  %bw = alloca %BitWriter, align 8
  %seq = alloca %Av2SeqHeader, align 4
  %fh = alloca %Av2FrameHeader, align 4
  %enc = alloca %Av2EcEnc, align 8
  %tile_buf = alloca [2048 x i8], align 16
  %recon = alloca [256 x i32], align 16

  %mode_cdf = alloca [7 x i16], align 2
  %eob_cdf = alloca [18 x i16], align 2
  %tok_cdf = alloca [5 x i16], align 2
  %top = alloca [4 x i32], align 16
  %left = alloca [4 x i32], align 16
  %src_blk = alloca [16 x i32], align 16
  %pred_blk = alloca [16 x i32], align 16
  %best_pred = alloca [16 x i32], align 16
  %res_blk = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  call void @av2_cdf_init_uniform(ptr %mode_cdf, i32 6)
  call void @av2_cdf_init_uniform(ptr %eob_cdf, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_cdf, i32 4)
  call void @av2_ec_enc_init(ptr %enc, ptr %tile_buf, i64 2048)

  %qstep = call i32 @av2_qindex_to_step(i32 %base_q_idx)
  br label %by_loop

by_loop:
  %by = phi i32 [ 0, %entry ], [ %by_next, %by_end ]
  br label %bx_loop

bx_loop:
  %bx = phi i32 [ 0, %by_loop ], [ %bx_next, %bx_end ]
  call void @load_block4x4(ptr %src_y, i32 %bx, i32 %by, ptr %src_blk)
  %tl = call i32 @get_neighbors(ptr %recon, i32 %bx, i32 %by, ptr %top, ptr %left)

  ; Search best intra mode among 0..5 by minimum SAD
  br label %mode_loop

mode_loop:
  %m = phi i32 [ 0, %bx_loop ], [ %m_next, %mode_end ]
  %best_m = phi i32 [ 0, %bx_loop ], [ %best_m_next, %mode_end ]
  %best_sad = phi i32 [ 2147483647, %bx_loop ], [ %best_sad_next, %mode_end ]
  call void @av2_intra_predict_4x4(i32 %m, ptr %top, ptr %left, i32 %tl, ptr %pred_blk)
  %sad = call i32 @av2_sad_4x4(ptr %src_blk, ptr %pred_blk)
  %better = icmp slt i32 %sad, %best_sad
  %best_m_next = select i1 %better, i32 %m, i32 %best_m
  %best_sad_next = select i1 %better, i32 %sad, i32 %best_sad
  br label %mode_end

mode_end:
  %m_next = add i32 %m, 1
  %m_cont = icmp slt i32 %m_next, 6
  br i1 %m_cont, label %mode_loop, label %encode_blk

encode_blk:
  ; Generate winning prediction and entropy-code mode
  call void @av2_intra_predict_4x4(i32 %best_m_next, ptr %top, ptr %left, i32 %tl, ptr %best_pred)
  call void @av2_ec_encode_symbol(ptr %enc, i32 %best_m_next, ptr %mode_cdf, i32 6, i32 1)

  ; Compute residual = src_blk - best_pred
  br label %sub_loop

sub_loop:
  %si = phi i32 [ 0, %encode_blk ], [ %si_next, %sub_loop ]
  %ps = getelementptr inbounds [16 x i32], ptr %src_blk, i32 0, i32 %si
  %pp = getelementptr inbounds [16 x i32], ptr %best_pred, i32 0, i32 %si
  %pr = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %si
  %vs = load i32, ptr %ps, align 4
  %vp = load i32, ptr %pp, align 4
  %vr = sub i32 %vs, %vp
  store i32 %vr, ptr %pr, align 4
  %si_next = add i32 %si, 1
  %si_cont = icmp slt i32 %si_next, 16
  br i1 %si_cont, label %sub_loop, label %tx_quant

tx_quant:
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)

  ; AV2 EOB + diagonal zigzag transform block entropy coding
  call void @av2_ec_encode_txb4x4(ptr %enc, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf)
  br label %local_recon

local_recon:
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %add_loop

add_loop:
  %ai = phi i32 [ 0, %local_recon ], [ %ai_next, %add_loop ]
  %pap = getelementptr inbounds [16 x i32], ptr %best_pred, i32 0, i32 %ai
  %par = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %ai
  %pao = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %ai
  %vap = load i32, ptr %pap, align 4
  %var = load i32, ptr %par, align 4
  %vsum = add i32 %vap, %var
  %vclamped = call i32 @clamp255(i32 %vsum)
  store i32 %vclamped, ptr %pao, align 4
  %ai_next = add i32 %ai, 1
  %ai_cont = icmp slt i32 %ai_next, 16
  br i1 %ai_cont, label %add_loop, label %bx_end

bx_end:
  call void @store_block4x4(ptr %recon, i32 %bx, i32 %by, ptr %rec_blk)
  %bx_next = add i32 %bx, 1
  %bx_cont = icmp slt i32 %bx_next, 4
  br i1 %bx_cont, label %bx_loop, label %by_end

by_end:
  %by_next = add i32 %by, 1
  %by_cont = icmp slt i32 %by_next, 4
  br i1 %by_cont, label %by_loop, label %pack_obu

pack_obu:
  %tile_bytes = call i64 @av2_ec_enc_finish(ptr %enc)
  call void @av2_bw_init(ptr %bw, ptr %out_obu, i64 %cap)

  ; Write OBU_TEMPORAL_DELIMITER + OBU_SEQUENCE_HEADER
  call void @av2_write_temporal_delimiter(ptr %bw)
  store %Av2SeqHeader { i32 0, i32 16, i32 16, i32 8, i32 1, i32 64 }, ptr %seq, align 4
  call void @av2_write_seq_header_obu(ptr %bw, ptr %seq)

  ; Write OBU_FRAME (type=6, payload = 4-byte frame header + tile_bytes)
  %frame_payload = add i64 %tile_bytes, 4
  call void @av2_obu_write_header(ptr %bw, i32 6, i64 %frame_payload)

  ; Populate frame header with base_q_idx
  store %Av2FrameHeader { i32 0, i32 0, i32 1, i32 1, i32 4, i32 0 }, ptr %fh, align 4
  %p_fhq = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  store i32 %base_q_idx, ptr %p_fhq, align 4
  call void @av2_write_frame_header(ptr %bw, ptr %fh)

  ; Append entropy-coded tile bytes
  br label %copy_tile

copy_tile:
  %ti = phi i64 [ 0, %pack_obu ], [ %ti_next, %copy_tile ]
  %ptb = getelementptr inbounds [2048 x i8], ptr %tile_buf, i64 0, i64 %ti
  %tb8 = load i8, ptr %ptb, align 1
  %tb64 = zext i8 %tb8 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %tb64, i32 8)
  %ti_next = add i64 %ti, 1
  %ti_cont = icmp ult i64 %ti_next, %tile_bytes
  br i1 %ti_cont, label %copy_tile, label %finish

finish:
  %total_bytes = call i64 @av2_bw_bytes_written(ptr %bw)
  ret i64 %total_bytes
}

; ============================================================================
; Public AV2 16x16 Keyframe Decoder <- OBU Bitstream
; ============================================================================

define i32 @av2_decode_frame_16x16(ptr %in_obu, i64 %in_len, ptr %out_y) {
entry:
  %br = alloca %BitReader, align 8
  %seq = alloca %Av2SeqHeader, align 4
  %fh = alloca %Av2FrameHeader, align 4
  %dec = alloca %Av2EcDec, align 8
  %obu_type = alloca i32, align 4
  %obu_size = alloca i64, align 8
  %tile_buf = alloca [2048 x i8], align 16

  %mode_cdf = alloca [7 x i16], align 2
  %eob_cdf = alloca [18 x i16], align 2
  %tok_cdf = alloca [5 x i16], align 2
  %top = alloca [4 x i32], align 16
  %left = alloca [4 x i32], align 16
  %pred_blk = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  call void @av2_br_init(ptr %br, ptr %in_obu, i64 %in_len)

  ; 1. Read Temporal Delimiter OBU
  %st1 = call i32 @av2_obu_read_header(ptr %br, ptr %obu_type, ptr %obu_size)
  %ok1 = icmp eq i32 %st1, 0
  br i1 %ok1, label %read_seq, label %err

read_seq:
  ; 2. Read Sequence Header OBU
  %st2 = call i32 @av2_obu_read_header(ptr %br, ptr %obu_type, ptr %obu_size)
  %ok2 = icmp eq i32 %st2, 0
  br i1 %ok2, label %parse_seq, label %err

parse_seq:
  %_s = call i32 @av2_read_seq_header_payload(ptr %br, ptr %seq)

  ; 3. Read Frame OBU header + Frame Header
  %st3 = call i32 @av2_obu_read_header(ptr %br, ptr %obu_type, ptr %obu_size)
  %ok3 = icmp eq i32 %st3, 0
  br i1 %ok3, label %parse_fh, label %err

parse_fh:
  %_f = call i32 @av2_read_frame_header(ptr %br, ptr %fh)
  %f_sz = load i64, ptr %obu_size, align 8
  %tile_len = sub i64 %f_sz, 4

  ; Read tile bytes into tile_buf
  br label %read_tile

read_tile:
  %ti = phi i64 [ 0, %parse_fh ], [ %ti_next, %read_tile ]
  %b64 = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %b8 = trunc i64 %b64 to i8
  %ptb = getelementptr inbounds [2048 x i8], ptr %tile_buf, i64 0, i64 %ti
  store i8 %b8, ptr %ptb, align 1
  %ti_next = add i64 %ti, 1
  %ti_cont = icmp ult i64 %ti_next, %tile_len
  br i1 %ti_cont, label %read_tile, label %decode_start

decode_start:
  %p_q = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  %base_q = load i32, ptr %p_q, align 4
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)

  call void @av2_cdf_init_uniform(ptr %mode_cdf, i32 6)
  call void @av2_cdf_init_uniform(ptr %eob_cdf, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_cdf, i32 4)
  call void @av2_ec_dec_init(ptr %dec, ptr %tile_buf, i64 %tile_len)
  br label %by_loop

by_loop:
  %by = phi i32 [ 0, %decode_start ], [ %by_next, %by_end ]
  br label %bx_loop

bx_loop:
  %bx = phi i32 [ 0, %by_loop ], [ %bx_next, %bx_end ]
  %tl = call i32 @get_neighbors(ptr %out_y, i32 %bx, i32 %by, ptr %top, ptr %left)
  %mode = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %mode_cdf, i32 6, i32 1)
  call void @av2_intra_predict_4x4(i32 %mode, ptr %top, ptr %left, i32 %tl, ptr %pred_blk)
  call void @av2_ec_decode_txb4x4(ptr %dec, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf)
  br label %inv_tx

inv_tx:
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %recon_loop

recon_loop:
  %ai = phi i32 [ 0, %inv_tx ], [ %ai_next, %recon_loop ]
  %pap = getelementptr inbounds [16 x i32], ptr %pred_blk, i32 0, i32 %ai
  %par = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %ai
  %pao = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %ai
  %vap = load i32, ptr %pap, align 4
  %var = load i32, ptr %par, align 4
  %vsum = add i32 %vap, %var
  %vclamped = call i32 @clamp255(i32 %vsum)
  store i32 %vclamped, ptr %pao, align 4
  %ai_next = add i32 %ai, 1
  %ai_cont = icmp slt i32 %ai_next, 16
  br i1 %ai_cont, label %recon_loop, label %bx_end

bx_end:
  call void @store_block4x4(ptr %out_y, i32 %bx, i32 %by, ptr %rec_blk)
  %bx_next = add i32 %bx, 1
  %bx_cont = icmp slt i32 %bx_next, 4
  br i1 %bx_cont, label %bx_loop, label %by_end

by_end:
  %by_next = add i32 %by, 1
  %by_cont = icmp slt i32 %by_next, 4
  br i1 %by_cont, label %by_loop, label %done

done:
  ret i32 0

err:
  ret i32 -1
}

; ============================================================================
; Helper: fetch clamped 4x4 motion-compensated block from 16x16 ref frame
; at pixel offset (bx*4 + mvx, by*4 + mvy)
; ============================================================================

define internal void @fetch_inter_blk(ptr %ref, i32 %bx, i32 %by, i32 %mvx, i32 %mvy, ptr %pred) {
entry:
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  %rx0 = add i32 %x0, %mvx
  %ry0 = add i32 %y0, %mvy
  br label %r_l

r_l:
  %r = phi i32 [ 0, %entry ], [ %r_n, %r_e ]
  br label %c_l

c_l:
  %c = phi i32 [ 0, %r_l ], [ %c_n, %c_l ]
  %yr = add i32 %ry0, %r
  %xr = add i32 %rx0, %c
  ; Clamp to [0, 15]
  %yl0 = icmp slt i32 %yr, 0
  %y1 = select i1 %yl0, i32 0, i32 %yr
  %yg15 = icmp sgt i32 %y1, 15
  %yc = select i1 %yg15, i32 15, i32 %y1
  %xl0 = icmp slt i32 %xr, 0
  %x1 = select i1 %xl0, i32 0, i32 %xr
  %xg15 = icmp sgt i32 %x1, 15
  %xc = select i1 %xg15, i32 15, i32 %x1

  %y16 = shl i32 %yc, 4
  %ridx = add i32 %y16, %xc
  %rp = getelementptr inbounds i32, ptr %ref, i32 %ridx
  %val = load i32, ptr %rp, align 4
  %r4 = shl i32 %r, 2
  %pidx = add i32 %r4, %c
  %pp = getelementptr inbounds i32, ptr %pred, i32 %pidx
  store i32 %val, ptr %pp, align 4
  %c_n = add i32 %c, 1
  %cc = icmp slt i32 %c_n, 4
  br i1 %cc, label %c_l, label %r_e

r_e:
  %r_n = add i32 %r, 1
  %rc = icmp slt i32 %r_n, 4
  br i1 %rc, label %r_l, label %done

done:
  ret void
}

; ============================================================================
; Public AV2 16x16 Inter P-Frame Encoder & Decoder (ME + MC + EOB/Zigzag)
; ============================================================================

define i64 @av2_encode_inter_frame_16x16(ptr %src_y, ptr %ref_y, i32 %base_q_idx, ptr %out_obu, i64 %cap) {
entry:
  %bw = alloca %BitWriter, align 8
  %fh = alloca %Av2FrameHeader, align 4
  %enc = alloca %Av2EcEnc, align 8
  %tile_buf = alloca [2048 x i8], align 16
  %mv_cdf = alloca [6 x i16], align 2 ; 5 values: -2, -1, 0, +1, +2
  %eob_cdf = alloca [18 x i16], align 2
  %tok_cdf = alloca [5 x i16], align 2
  %src_blk = alloca [16 x i32], align 16
  %pred_blk = alloca [16 x i32], align 16
  %res_blk = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16

  call void @av2_cdf_init_uniform(ptr %mv_cdf, i32 5)
  call void @av2_cdf_init_uniform(ptr %eob_cdf, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_cdf, i32 4)
  call void @av2_ec_enc_init(ptr %enc, ptr %tile_buf, i64 2048)
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q_idx)
  br label %by_l

by_l:
  %by = phi i32 [ 0, %entry ], [ %by_n, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bx_n, %bx_e ]
  call void @load_block4x4(ptr %src_y, i32 %bx, i32 %by, ptr %src_blk)

  ; Full-pel integer motion estimation in [-2, +2] x [-2, +2]
  br label %my_l

my_l:
  %my = phi i32 [ -2, %bx_l ], [ %my_n, %my_e ]
  %b_mvx_y = phi i32 [ 0, %bx_l ], [ %b_mvx_x, %my_e ]
  %b_mvy_y = phi i32 [ 0, %bx_l ], [ %b_mvy_x, %my_e ]
  %b_sad_y = phi i32 [ 2147483647, %bx_l ], [ %b_sad_x, %my_e ]
  br label %mx_l

mx_l:
  %mx = phi i32 [ -2, %my_l ], [ %mx_n, %mx_l ]
  %cur_bx = phi i32 [ %b_mvx_y, %my_l ], [ %b_mvx_x, %mx_l ]
  %cur_by = phi i32 [ %b_mvy_y, %my_l ], [ %b_mvy_x, %mx_l ]
  %cur_sad = phi i32 [ %b_sad_y, %my_l ], [ %b_sad_x, %mx_l ]
  call void @fetch_inter_blk(ptr %ref_y, i32 %bx, i32 %by, i32 %mx, i32 %my, ptr %pred_blk)
  %sad = call i32 @av2_sad_4x4(ptr %src_blk, ptr %pred_blk)
  %better = icmp slt i32 %sad, %cur_sad
  %b_mvx_x = select i1 %better, i32 %mx, i32 %cur_bx
  %b_mvy_x = select i1 %better, i32 %my, i32 %cur_by
  %b_sad_x = select i1 %better, i32 %sad, i32 %cur_sad
  %mx_n = add i32 %mx, 1
  %mxc = icmp sle i32 %mx_n, 2
  br i1 %mxc, label %mx_l, label %my_e

my_e:
  %my_n = add i32 %my, 1
  %myc = icmp sle i32 %my_n, 2
  br i1 %myc, label %my_l, label %code_blk

code_blk:
  %sym_x = add i32 %b_mvx_x, 2
  %sym_y = add i32 %b_mvy_x, 2
  call void @av2_ec_encode_symbol(ptr %enc, i32 %sym_x, ptr %mv_cdf, i32 5, i32 1)
  call void @av2_ec_encode_symbol(ptr %enc, i32 %sym_y, ptr %mv_cdf, i32 5, i32 1)
  call void @fetch_inter_blk(ptr %ref_y, i32 %bx, i32 %by, i32 %b_mvx_x, i32 %b_mvy_x, ptr %pred_blk)

  br label %sub_l

sub_l:
  %si = phi i32 [ 0, %code_blk ], [ %si_n, %sub_l ]
  %ps = getelementptr inbounds [16 x i32], ptr %src_blk, i32 0, i32 %si
  %pp = getelementptr inbounds [16 x i32], ptr %pred_blk, i32 0, i32 %si
  %pr = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %si
  %vs = load i32, ptr %ps, align 4
  %vp = load i32, ptr %pp, align 4
  %vr = sub i32 %vs, %vp
  store i32 %vr, ptr %pr, align 4
  %si_n = add i32 %si, 1
  %sc = icmp slt i32 %si_n, 16
  br i1 %sc, label %sub_l, label %tx_l

tx_l:
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_ec_encode_txb4x4(ptr %enc, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf)
  br label %bx_e

bx_e:
  %bx_n = add i32 %bx, 1
  %bxc = icmp slt i32 %bx_n, 4
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %by_n = add i32 %by, 1
  %byc = icmp slt i32 %by_n, 4
  br i1 %byc, label %by_l, label %pack_p

pack_p:
  %tile_bytes = call i64 @av2_ec_enc_finish(ptr %enc)
  call void @av2_bw_init(ptr %bw, ptr %out_obu, i64 %cap)
  %frame_payload = add i64 %tile_bytes, 4
  call void @av2_obu_write_header(ptr %bw, i32 6, i64 %frame_payload)
  ; frame_type = 1 (INTER_FRAME)
  store %Av2FrameHeader { i32 1, i32 0, i32 1, i32 1, i32 4, i32 0 }, ptr %fh, align 4
  %pfq = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  store i32 %base_q_idx, ptr %pfq, align 4
  call void @av2_write_frame_header(ptr %bw, ptr %fh)
  br label %cp_l

cp_l:
  %ti = phi i64 [ 0, %pack_p ], [ %ti_n, %cp_l ]
  %ptb = getelementptr inbounds [2048 x i8], ptr %tile_buf, i64 0, i64 %ti
  %b8 = load i8, ptr %ptb, align 1
  %b64 = zext i8 %b8 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %b64, i32 8)
  %ti_n = add i64 %ti, 1
  %tc = icmp ult i64 %ti_n, %tile_bytes
  br i1 %tc, label %cp_l, label %fin

fin:
  %tot = call i64 @av2_bw_bytes_written(ptr %bw)
  ret i64 %tot
}

define i32 @av2_decode_inter_frame_16x16(ptr %in_obu, i64 %in_len, ptr %ref_y, ptr %out_y) {
entry:
  %br = alloca %BitReader, align 8
  %fh = alloca %Av2FrameHeader, align 4
  %dec = alloca %Av2EcDec, align 8
  %obu_type = alloca i32, align 4
  %obu_size = alloca i64, align 8
  %tile_buf = alloca [2048 x i8], align 16
  %mv_cdf = alloca [6 x i16], align 2
  %eob_cdf = alloca [18 x i16], align 2
  %tok_cdf = alloca [5 x i16], align 2
  %pred_blk = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  call void @av2_br_init(ptr %br, ptr %in_obu, i64 %in_len)
  %st = call i32 @av2_obu_read_header(ptr %br, ptr %obu_type, ptr %obu_size)
  %ok = icmp eq i32 %st, 0
  br i1 %ok, label %pfh, label %err

pfh:
  %_f = call i32 @av2_read_frame_header(ptr %br, ptr %fh)
  %fsz = load i64, ptr %obu_size, align 8
  %tlen = sub i64 %fsz, 4
  br label %rt_l

rt_l:
  %ti = phi i64 [ 0, %pfh ], [ %ti_n, %rt_l ]
  %b64 = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %b8 = trunc i64 %b64 to i8
  %ptb = getelementptr inbounds [2048 x i8], ptr %tile_buf, i64 0, i64 %ti
  store i8 %b8, ptr %ptb, align 1
  %ti_n = add i64 %ti, 1
  %tc = icmp ult i64 %ti_n, %tlen
  br i1 %tc, label %rt_l, label %d_go

d_go:
  %pq = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  %bq = load i32, ptr %pq, align 4
  %qstep = call i32 @av2_qindex_to_step(i32 %bq)
  call void @av2_cdf_init_uniform(ptr %mv_cdf, i32 5)
  call void @av2_cdf_init_uniform(ptr %eob_cdf, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_cdf, i32 4)
  call void @av2_ec_dec_init(ptr %dec, ptr %tile_buf, i64 %tlen)
  br label %by_l

by_l:
  %by = phi i32 [ 0, %d_go ], [ %by_n, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bx_n, %bx_e ]
  %sx = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %mv_cdf, i32 5, i32 1)
  %sy = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %mv_cdf, i32 5, i32 1)
  %mvx = sub i32 %sx, 2
  %mvy = sub i32 %sy, 2
  call void @fetch_inter_blk(ptr %ref_y, i32 %bx, i32 %by, i32 %mvx, i32 %mvy, ptr %pred_blk)
  call void @av2_ec_decode_txb4x4(ptr %dec, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %rec_l

rec_l:
  %ai = phi i32 [ 0, %bx_l ], [ %ai_n, %rec_l ]
  %pp = getelementptr inbounds [16 x i32], ptr %pred_blk, i32 0, i32 %ai
  %pr = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %ai
  %po = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %ai
  %vp = load i32, ptr %pp, align 4
  %vr = load i32, ptr %pr, align 4
  %vs = add i32 %vp, %vr
  %vc = call i32 @clamp255(i32 %vs)
  store i32 %vc, ptr %po, align 4
  %ai_n = add i32 %ai, 1
  %ac = icmp slt i32 %ai_n, 16
  br i1 %ac, label %rec_l, label %bx_e

bx_e:
  call void @store_block4x4(ptr %out_y, i32 %bx, i32 %by, ptr %rec_blk)
  %bx_n = add i32 %bx, 1
  %bxc = icmp slt i32 %bx_n, 4
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %by_n = add i32 %by, 1
  %byc = icmp slt i32 %by_n, 4
  br i1 %byc, label %by_l, label %done

done:
  ret i32 0

err:
  ret i32 -1
}

; ============================================================================
; Public AV2 16x16 Bi-Predicted Hierarchical B-Frame Encoder & Decoder
; Uses past (LAST) + future (ALTREF) references + MLIR AV2 OPFL Optical Flow
; Refinement + 4x4 DCT-II + EOB/Zigzag TXB4x4 (OBU_FRAME frame_type=2).
; ============================================================================

define i64 @av2_encode_b_frame_16x16(
    ptr %src_y, ptr %ref0_past, ptr %ref1_future,
    i32 %base_q_idx, ptr %out_obu, i64 %cap) {
entry:
  %bw = alloca %BitWriter, align 8
  %fh = alloca %Av2FrameHeader, align 4
  %enc = alloca %Av2EcEnc, align 8
  %tile_buf = alloca [2048 x i8], align 16
  %eob_cdf = alloca [18 x i16], align 2
  %tok_cdf = alloca [5 x i16], align 2
  %src_blk = alloca [16 x i32], align 16
  %p0_blk = alloca [16 x i32], align 16
  %p1_blk = alloca [16 x i32], align 16
  %pred_blk = alloca [16 x i32], align 16
  %res_blk = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16

  call void @av2_cdf_init_uniform(ptr %eob_cdf, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_cdf, i32 4)
  call void @av2_ec_enc_init(ptr %enc, ptr %tile_buf, i64 2048)
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q_idx)
  br label %by_l

by_l:
  %by = phi i32 [ 0, %entry ], [ %by_n, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bx_n, %bx_e ]
  call void @load_block4x4(ptr %src_y, i32 %bx, i32 %by, ptr %src_blk)
  call void @load_block4x4(ptr %ref0_past, i32 %bx, i32 %by, ptr %p0_blk)
  call void @load_block4x4(ptr %ref1_future, i32 %bx, i32 %by, ptr %p1_blk)
  call void @av2_inter_opfl_refine_4x4(ptr %p0_blk, ptr %p1_blk, ptr %pred_blk)
  br label %sub_l

sub_l:
  %si = phi i32 [ 0, %bx_l ], [ %si_n, %sub_l ]
  %ps = getelementptr inbounds [16 x i32], ptr %src_blk, i32 0, i32 %si
  %pp = getelementptr inbounds [16 x i32], ptr %pred_blk, i32 0, i32 %si
  %pr = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %si
  %vs = load i32, ptr %ps, align 4
  %vp = load i32, ptr %pp, align 4
  %vr = sub i32 %vs, %vp
  store i32 %vr, ptr %pr, align 4
  %si_n = add i32 %si, 1
  %sc = icmp slt i32 %si_n, 16
  br i1 %sc, label %sub_l, label %tx_l

tx_l:
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_ec_encode_txb4x4(ptr %enc, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf)
  br label %bx_e

bx_e:
  %bx_n = add i32 %bx, 1
  %bxc = icmp slt i32 %bx_n, 4
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %by_n = add i32 %by, 1
  %byc = icmp slt i32 %by_n, 4
  br i1 %byc, label %by_l, label %pack_b

pack_b:
  %tbytes = call i64 @av2_ec_enc_finish(ptr %enc)
  call void @av2_bw_init(ptr %bw, ptr %out_obu, i64 %cap)
  %fpay = add i64 %tbytes, 4
  call void @av2_obu_write_header(ptr %bw, i32 6, i64 %fpay)
  store %Av2FrameHeader { i32 2, i32 0, i32 1, i32 1, i32 4, i32 0 }, ptr %fh, align 4
  %pfq = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  store i32 %base_q_idx, ptr %pfq, align 4
  call void @av2_write_frame_header(ptr %bw, ptr %fh)
  br label %cp_l

cp_l:
  %ti = phi i64 [ 0, %pack_b ], [ %ti_n, %cp_l ]
  %ptb = getelementptr inbounds [2048 x i8], ptr %tile_buf, i64 0, i64 %ti
  %b8 = load i8, ptr %ptb, align 1
  %b64 = zext i8 %b8 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %b64, i32 8)
  %ti_n = add i64 %ti, 1
  %tc = icmp ult i64 %ti_n, %tbytes
  br i1 %tc, label %cp_l, label %fin

fin:
  %tot = call i64 @av2_bw_bytes_written(ptr %bw)
  ret i64 %tot
}

define i32 @av2_decode_b_frame_16x16(
    ptr %in_obu, i64 %in_len, ptr %ref0_past, ptr %ref1_future, ptr %out_y) {
entry:
  %br = alloca %BitReader, align 8
  %fh = alloca %Av2FrameHeader, align 4
  %dec = alloca %Av2EcDec, align 8
  %obu_t = alloca i32, align 4
  %obu_s = alloca i64, align 8
  %tile_buf = alloca [2048 x i8], align 16
  %eob_cdf = alloca [18 x i16], align 2
  %tok_cdf = alloca [5 x i16], align 2
  %p0_blk = alloca [16 x i32], align 16
  %p1_blk = alloca [16 x i32], align 16
  %pred_blk = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %rec_blk = alloca [16 x i32], align 16

  call void @av2_br_init(ptr %br, ptr %in_obu, i64 %in_len)
  %st = call i32 @av2_obu_read_header(ptr %br, ptr %obu_t, ptr %obu_s)
  %ok = icmp eq i32 %st, 0
  br i1 %ok, label %pfh, label %err

pfh:
  %_f = call i32 @av2_read_frame_header(ptr %br, ptr %fh)
  %fsz = load i64, ptr %obu_s, align 8
  %tlen = sub i64 %fsz, 4
  br label %rt_l

rt_l:
  %ti = phi i64 [ 0, %pfh ], [ %ti_n, %rt_l ]
  %b64 = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %b8 = trunc i64 %b64 to i8
  %ptb = getelementptr inbounds [2048 x i8], ptr %tile_buf, i64 0, i64 %ti
  store i8 %b8, ptr %ptb, align 1
  %ti_n = add i64 %ti, 1
  %tc = icmp ult i64 %ti_n, %tlen
  br i1 %tc, label %rt_l, label %d_go

d_go:
  %pq = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  %bq = load i32, ptr %pq, align 4
  %qstep = call i32 @av2_qindex_to_step(i32 %bq)
  call void @av2_cdf_init_uniform(ptr %eob_cdf, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_cdf, i32 4)
  call void @av2_ec_dec_init(ptr %dec, ptr %tile_buf, i64 %tlen)
  br label %by_l

by_l:
  %by = phi i32 [ 0, %d_go ], [ %by_n, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bx_n, %bx_e ]
  call void @load_block4x4(ptr %ref0_past, i32 %bx, i32 %by, ptr %p0_blk)
  call void @load_block4x4(ptr %ref1_future, i32 %bx, i32 %by, ptr %p1_blk)
  call void @av2_inter_opfl_refine_4x4(ptr %p0_blk, ptr %p1_blk, ptr %pred_blk)
  call void @av2_ec_decode_txb4x4(ptr %dec, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %rec_l

rec_l:
  %ai = phi i32 [ 0, %bx_l ], [ %ai_n, %rec_l ]
  %pp = getelementptr inbounds [16 x i32], ptr %pred_blk, i32 0, i32 %ai
  %pr = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %ai
  %po = getelementptr inbounds [16 x i32], ptr %rec_blk, i32 0, i32 %ai
  %vp = load i32, ptr %pp, align 4
  %vr = load i32, ptr %pr, align 4
  %vs = add i32 %vp, %vr
  %vc = call i32 @clamp255(i32 %vs)
  store i32 %vc, ptr %po, align 4
  %ai_n = add i32 %ai, 1
  %ac = icmp slt i32 %ai_n, 16
  br i1 %ac, label %rec_l, label %bx_e

bx_e:
  call void @store_block4x4(ptr %out_y, i32 %bx, i32 %by, ptr %rec_blk)
  %bx_n = add i32 %bx, 1
  %bxc = icmp slt i32 %bx_n, 4
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %by_n = add i32 %by, 1
  %byc = icmp slt i32 %by_n, 4
  br i1 %byc, label %by_l, label %done

done:
  ret i32 0

err:
  ret i32 -1
}
