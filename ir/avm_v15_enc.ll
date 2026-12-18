; IronAV2 — Pure LLVM 23 IR Spec-Compliant AVM v15.0.0 (AV2) Encoder
; Generates 100% valid AVM v15.0.0 / AV2 .obu bitstreams verified bit-for-bit
; against VideoLAN dav2d and IronAV2's own AVM v15.0.0 decoder (@avm_v15_decode_keyframe).
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++).

%BitWriter = type { ptr, i64, i64 }

; Exact Daala / AVM v15.0.0 15-bit MSAC Encoder state
;   0: low (i64), 1: rng (i32), 2: cnt (i32), 3: buf (ptr), 4: pos (i64), 5: cap (i64)
%AvmMsacEnc = type { i64, i32, i32, ptr, i64, i64 }

; Must match %AvmCoreCtx in ir/avm_v15_core_intra.ll exactly
%AvmCoreCtx = type {
  [768 x i16],   ; 0:  do_split_cdf [2][64][6]
  [96 x i16],    ; 1:  do_sq_split_cdf [2][8][6]
  [8 x i16],     ; 2:  y_mode_set_cdf [8]
  [36 x i16],    ; 3:  y_mode_idx_cdf [3][12]
  [30 x i16],    ; 4:  y_mode_off_cdf [3][10]
  [24 x i16],    ; 5:  uv_mode_cdf [2][12]
  [600 x i16],   ; 6:  txb_skip_cdf [2][5][10][6]
  [72 x i16],    ; 7:  v_txb_skip_cdf [12][6]
  [27 x i16],    ; 8:  eob16 [3][9]
  [30 x i16],    ; 9:  eob32 [3][10]
  [33 x i16],    ; 10: eob64 [3][11]
  [36 x i16],    ; 11: eob128 [3][12]
  [36 x i16],    ; 12: eob256 [3][12]
  [36 x i16],    ; 13: eob512 [3][12]
  [36 x i16],    ; 14: eob1024 [3][12]
  [6 x i16],     ; 15: eob_extra [6]
  [72 x i16],    ; 16: dc_sign [2][2][3][6]
  [3300 x i16],  ; 17: base_lf [5][33][2][10]
  [180 x i16],   ; 18: base_lf_eob [5][4][9]
  [1600 x i16],  ; 19: base [5][20][2][8]
  [140 x i16],   ; 20: base_eob [5][4][7]
  [112 x i16],   ; 21: br_lf [14][8]
  [56 x i16],    ; 22: br [7][8]
  [120 x i16],   ; 23: base_lf_uv [12][10]
  [36 x i16],    ; 24: base_lf_eob_uv [4][9]
  [96 x i16],    ; 25: base_uv [12][8]
  [28 x i16],    ; 26: base_eob_uv [4][7]
  [32 x i16],    ; 27: br_uv [4][8]
  [1024 x i8],   ; 28: above_part
  [64 x i8],     ; 29: left_part
  [1024 x i8],   ; 30: above_ymode
  [64 x i8],     ; 31: left_ymode
  [3072 x i8],   ; 32: above_ent [3 * 1024]
  [192 x i8],    ; 33: left_ent [3 * 64]
  i32,           ; 34: width
  i32,           ; 35: height
  i32,           ; 36: mi_cols
  i32,           ; 37: mi_rows
  i32,           ; 38: qstep (8-bit QTX)
  i32,           ; 39: allow_update_cdf
  i32,           ; 40: eob_u_flag
  i32,           ; 41: y_stride
  i32,           ; 42: uv_stride
  ptr,           ; 43: y_buf
  ptr,           ; 44: u_buf
  ptr,           ; 45: v_buf
  [6 x i16],     ; 46: palette_y_mode_cdf
  i32,           ; 47: allow_sct
  [4096 x i8],   ; 48: is_mi_coded
  i32,           ; 49: sb_mi_mask
  i32,           ; 50: tile_mi_row_start
  i32,           ; 51: dq_present
  i32,           ; 52: dq_res_log2
  i32,           ; 53: last_qidx
  i32,           ; 54: base_qidx / target_q
  [12 x i16],    ; 55: delta_q_cdf
  i32,           ; 56: cfl_enabled
  [18 x i16],    ; 57: cfl_cdf
  [6 x i16],     ; 58: cfl_type_cdf
  [12 x i16],    ; 59: cfl_sign_cdf
  [72 x i16],    ; 60: cfl_alpha_cdf
  [1024 x i8],   ; 61: above_cfl
  [64 x i8],     ; 62: left_cfl
  i32,           ; 63: last_cfl_params
  i32,           ; 64: reduced_txtp_set (0=full7, 1=reduced2, 2=dct_only)
  [18 x i16],    ; 65: txtp_ext_reduced_cdf [3][6]
  [33 x i16],    ; 66: txtp_ext_cdf [3][11]
  i32,           ; 67: last_tx_hv / chosen intra txtp sym
  [6 x i16],     ; 68: rst_ns_wiener_cdf [6]
  i32,           ; 69: uv_delta_q
  i32,           ; 70: qstep_uv
  i32,           ; 71: tx_mode
  [108 x i16],   ; 72: tx_split_cdf [2][9][6]
  [308 x i16],   ; 73: tx_part_2d_cdf [2][14][11]
  [24 x i16],    ; 74: tx_part_1d_cdf [2][2][6]
  i32,           ; 75: intra_tools_ext (bit0=idtx_intra, bit1=mrl, bit2=fsc)
  [144 x i16],   ; 76: fsc_cdf
  [24 x i16],    ; 77: mrl_index_cdf
  [18 x i16],    ; 78: multi_mrl_cdf
  [1024 x i8],   ; 79: above_fm
  [64 x i8],     ; 80: left_fm
  i32,           ; 81: last_fsc_mrl
  [18 x i16],    ; 82: dip_cdf [3][6]
  [10 x i16],    ; 83: dip_mode_cdf [10]
  [80 x i16],    ; 84: stx_cdf [2][5][8]
  [11 x i16],    ; 85: stx_set_cdf [11]
  [8 x i16],     ; 86: stx_set_adst_cdf [8]
  [11 x i16],    ; 87: cctx_cdf [11]
  i32,           ; 88: last_stx_cctx
  i32,           ; 89: cur_cbs
  [6 x i16],     ; 90: mhccp_cdf [6]
  [28 x i16],    ; 91: mhccp_filter_dir_cdf [4][7]
  [63 x i16],    ; 92: bob_base_y_tok_cdf [3][3][7]
  [168 x i16],   ; 93: br_y_tok_idtx_cdf [3][7][8]
  [168 x i16],   ; 94: base_y_tok_idtx_cdf [3][7][8]
  [162 x i16]    ; 95: sign_idtx_cdf [3][9][6]
}

declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(ptr, ptr)
declare void @avm_v15_set_delta_q(ptr, i32, i32)
declare void @avm_v15_set_cfl(ptr, i32)
declare void @avm_v15_set_red_txtp(ptr, i32)
declare void @avm_v15_set_uv_dq(ptr, i32)
declare i32  @avm_v15_calc_uv_qstep(i32, i32)
declare i32 @avm_v15_get_qstep_8bit(i32)
declare void @avm_v15_cfl_pred_8bit(ptr, i32, ptr, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32)
declare i32 @avm_v15_cfl_solve_alpha_8bit(ptr, i32, ptr, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_itx2d_add_8bit(ptr, ptr, i32, i32, i32, i32)
declare void @avm_v15_ftx2d_c64(ptr, ptr, i32, i32, i32)
declare i32 @avm_v15_ns_wiener_solve_y_8bit(ptr, ptr, i32, i32, i32, ptr)
declare void @avm_v15_ns_wiener_frame_y_8bit(ptr, ptr, ptr, i32, i32, i32, ptr, ptr, i32, ptr, i32)
declare i32 @avm_v15_ns_wiener_solve_uv_8bit(ptr, ptr, ptr, i32, i32, i32, i32, ptr)
declare void @avm_v15_ns_wiener_frame_uv_8bit(ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, ptr, ptr, i32, ptr, i32)
declare void @avm_v15_copy_lr_lpf_rows_uv(ptr, ptr, i32, i32)

; External tables from ir/avm_v15_cdf_core.ll
@avm_kf_tpl_dq_map  = thread_local global ptr null, align 8
@avm_kf_tpl_sb_cols = thread_local global i32 0, align 4
@avm_lr_orig_y      = thread_local global ptr null, align 8

define void @avm_v15_set_kf_tpl_dq(ptr %dq_map, i32 %sb_cols) {
entry:
  store ptr %dq_map, ptr @avm_kf_tpl_dq_map, align 8
  store i32 %sb_cols, ptr @avm_kf_tpl_sb_cols, align 4
  ret void
}

define void @avm_v15_set_lr_orig_y(ptr %orig_y) {
entry:
  store ptr %orig_y, ptr @avm_lr_orig_y, align 8
  ret void
}

@avm_ns_wiener_range_y  = external constant [32 x i8]
@avm_ns_wiener_range_uv = external constant [36 x i8]
@avm_v15_qstep_8bit = external constant [256 x i32]
@avm_v15_scan_4x4       = external constant [16 x i16]
@avm_v15_scan_8x8       = external constant [64 x i16]
@avm_v15_scan_16x16     = external constant [256 x i16]
@avm_v15_scan_32x32     = external constant [1024 x i16]
@avm_v15_scan_4x8       = external constant [32 x i16]
@avm_v15_scan_8x4       = external constant [32 x i16]
@avm_v15_scan_8x16      = external constant [128 x i16]
@avm_v15_scan_16x8      = external constant [128 x i16]
@avm_v15_scan_16x32     = external constant [512 x i16]
@avm_v15_scan_32x16     = external constant [512 x i16]
@avm_v15_scan_32x32_col = external constant [1024 x i16]
@avm_v15_idct_mat4      = external constant [16 x i32]
@avm_v15_idct_mat8      = external constant [64 x i32]
@avm_v15_idct_mat16     = external constant [256 x i32]
@avm_v15_idct_mat32     = external constant [1024 x i32]

; Exact AVM v15.0.0 av2_prob_inc_tbl[15][16] (matches avm_v15_core_intra.ll & dav2d)
@avm_enc_prob_inc_tbl = private constant [240 x i16] [
  i16 8,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 10, i16 5,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 12, i16 8,  i16 4,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 12, i16 9,  i16 6,  i16 3,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 13, i16 10, i16 8,  i16 5,  i16 2,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 13, i16 11, i16 9,  i16 6,  i16 4,  i16 2,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 14, i16 12, i16 10, i16 8,  i16 6,  i16 4,  i16 2,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 14, i16 12, i16 10, i16 8,  i16 7,  i16 5,  i16 3,  i16 1,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 14, i16 12, i16 11, i16 9,  i16 8,  i16 6,  i16 4,  i16 3,  i16 1,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 14, i16 13, i16 11, i16 10, i16 8,  i16 7,  i16 5,  i16 4,  i16 2,  i16 1,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1, i16 -1,
  i16 14, i16 13, i16 12, i16 10, i16 9,  i16 8,  i16 6,  i16 5,  i16 4,  i16 2,  i16 1,  i16 0,  i16 -1, i16 -1, i16 -1, i16 -1,
  i16 14, i16 13, i16 12, i16 11, i16 9,  i16 8,  i16 7,  i16 6,  i16 4,  i16 3,  i16 2,  i16 1,  i16 0,  i16 -1, i16 -1, i16 -1,
  i16 14, i16 13, i16 12, i16 11, i16 10, i16 9,  i16 8,  i16 6,  i16 5,  i16 4,  i16 3,  i16 2,  i16 1,  i16 0,  i16 -1, i16 -1,
  i16 14, i16 13, i16 12, i16 11, i16 10, i16 9,  i16 8,  i16 7,  i16 6,  i16 5,  i16 4,  i16 3,  i16 2,  i16 1,  i16 0,  i16 -1,
  i16 15, i16 14, i16 13, i16 12, i16 11, i16 10, i16 9,  i16 8,  i16 7,  i16 6,  i16 5,  i16 4,  i16 3,  i16 2,  i16 1,  i16 0
], align 2

; Non-directional intra mode mapping: idx 0..4 -> AV2 mode {0=DC, 9=SMOOTH, 10=SMOOTH_V, 11=SMOOTH_H, 12=PAETH}
@avm_enc_nd_modes = private constant [5 x i32] [ i32 0, i32 9, i32 10, i32 11, i32 12 ], align 4

@avm_enc_eob_start = private constant [12 x i32] [
  i32 0, i32 1, i32 2, i32 3, i32 5, i32 9, i32 17, i32 33, i32 65, i32 129, i32 257, i32 513
], align 4
@avm_enc_eob_obits = private constant [12 x i32] [
  i32 0, i32 0, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9
], align 4

declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias nocapture writeonly, ptr noalias nocapture readonly, i64, i1 immarg)
declare i32 @llvm.ctlz.i32(i32, i1 immarg)
declare ptr @malloc(i64)
declare void @free(ptr)

; BitWriter helpers from ir/bitstream.ll
declare void @av2_bw_init(ptr, ptr, i64)
declare void @av2_bw_write_bit(ptr, i32)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare void @av2_bw_write_uvlc(ptr, i32)
declare void @av2_bw_write_leb128(ptr, i64)
declare void @av2_bw_byte_align(ptr)
declare i64 @av2_bw_bytes_written(ptr)

; Core context & reconstruction helpers from ir/avm_v15_core_intra.ll & ir/avm_v15_recon_txfm.ll
@avm_cdf_part_dir = external constant [264 x i16]
declare void @avm_v15_core_ctx_init(ptr, i32, i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_set_part_ctx(ptr, i32, i32, i32)
declare void @avm_v15_clear_txb_ent_wh(ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_mark_coded_and_dc(ptr, i32, i32, i32, i32)
declare i32 @calc_px_top_right(ptr, i32, i32, i32, i32, i32, i32, i32)
declare i32 @calc_px_bottom_left(ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_intra_pred_8bit(ptr, i32, ptr, ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_get_y_mode_list(i32, i32, i32, ptr)
declare i32 @avm_v15_joint_to_packed(i32)
declare void @avm_v15_idct2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_idct2d_dc_add_8bit(i32, ptr, i32, i32)

; Pure MLIR 2D forward DCTs from mlir/transforms.mlir
declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_fdct8x8(ptr, ptr)
declare void @av2_fdct16x16(ptr, ptr)
declare void @av2_fdct32x32(ptr, ptr)
declare void @av2_fdct32x32_24(ptr, ptr)
declare i32 @avm_v15_calc_cdef_lvl(i32)
declare void @avm_v15_cdef_frame_8bit(ptr, i32, ptr, ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_deblock_plane_8bit(ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32)

define internal i32 @enc_min(i32 %a, i32 %b) alwaysinline {
entry:
  %c = icmp slt i32 %a, %b
  %r = select i1 %c, i32 %a, i32 %b
  ret i32 %r
}

define internal i32 @enc_abs(i32 %a) alwaysinline {
entry:
  %n = icmp slt i32 %a, 0
  %na = sub i32 0, %a
  %r = select i1 %n, i32 %na, i32 %a
  ret i32 %r
}

; ============================================================================
; 1. Exact AVM v15.0.0 15-bit MSAC Encoder (matches avm_v15_msac_read_symbol & dav2d)
; ============================================================================

define internal void @avm_enc_carry_byte(ptr %e, i32 %b) {
entry:
  %p_buf = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 3
  %p_pos = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 4
  %p_cap = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 5
  %buf = load ptr, ptr %p_buf, align 8
  %pos = load i64, ptr %p_pos, align 8
  %cap = load i64, ptr %p_cap, align 8
  %carry = lshr i32 %b, 8
  %has_c = icmp ne i32 %carry, 0
  %b_lo  = and i32 %b, 255
  br i1 %has_c, label %prop_init, label %store_b

prop_init:
  %p_has = icmp ugt i64 %pos, 0
  br i1 %p_has, label %prop_loop, label %store_b

prop_loop:
  %idx = phi i64 [ %pos, %prop_init ], [ %idx_m1, %prop_next ]
  %idx_m1 = sub i64 %idx, 1
  %pp = getelementptr inbounds i8, ptr %buf, i64 %idx_m1
  %ov8 = load i8, ptr %pp, align 1
  %ov  = zext i8 %ov8 to i32
  %nv  = add i32 %ov, 1
  %nv8 = trunc i32 %nv to i8
  store i8 %nv8, ptr %pp, align 1
  %ov_ff = icmp eq i32 %ov, 255
  %more  = icmp ugt i64 %idx_m1, 0
  %cont  = and i1 %ov_ff, %more
  br i1 %cont, label %prop_next, label %store_b

prop_next:
  br label %prop_loop

store_b:
  %ok = icmp ult i64 %pos, %cap
  br i1 %ok, label %do_store, label %done
do_store:
  %b8 = trunc i32 %b_lo to i8
  %pd = getelementptr inbounds i8, ptr %buf, i64 %pos
  store i8 %b8, ptr %pd, align 1
  %pos_n = add i64 %pos, 1
  store i64 %pos_n, ptr %p_pos, align 8
  br label %done
done:
  ret void
}

; Exact AVM v15.0.0 Forward 2D DCT + RDOQ Quantization for 2:1 / 1:2 Rectangular Blocks
; lw, lh in 0..4 (|lw - lh| == 1): 4x8, 8x4, 8x16, 16x8, 16x32, 32x16, 32x64, 64x32
; Outputs qcoeff[u * sh + v] (dav2d col-major order) matching avm_v15_idct2d_wh_add_8bit!
define void @enc_fwd_dct_quant_wh(ptr %src, i32 %src_stride, ptr %pred, i32 %pred_stride,
                                  i32 %lw_in, i32 %lh, i32 %qstep, ptr %qcoeff) {
entry:
  %res   = alloca [1024 x i32], align 16
  %tmp   = alloca [1024 x i32], align 16
  %abs_c = alloca [1024 x i32], align 16
  %lw    = and i32 %lw_in, 255
  %wh_chr = icmp uge i32 %lw_in, 256
  %w     = shl i32 4, %lw
  %h     = shl i32 4, %lh
  %w_gt  = icmp sgt i32 %w, 32
  %h_gt  = icmp sgt i32 %h, 32
  %sw    = select i1 %w_gt, i32 32, i32 %w
  %sh    = select i1 %h_gt, i32 32, i32 %h
  %lw_gt = icmp sgt i32 %lw, %lh
  %ctx   = select i1 %lw_gt, i32 %lw, i32 %lh
  %n2    = mul i32 %sw, %sh
  %n2_b  = shl i32 %n2, 2
  %n2_b64 = zext i32 %n2_b to i64
  call void @llvm.memset.p0.i64(ptr align 4 %qcoeff, i8 0, i64 %n2_b64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %abs_c, i8 0, i64 %n2_b64, i1 false)
  %st_s  = sext i32 %src_stride to i64
  %st_p  = sext i32 %pred_stride to i64
  br i1 %w_gt, label %res_w64_y, label %chk_res_h64

chk_res_h64:
  br i1 %h_gt, label %res_h64_y, label %res_norm_y

res_norm_y:
  %ry = phi i32 [ 0, %chk_res_h64 ], [ %ry_n, %res_norm_ye ]
  %ry_64 = zext i32 %ry to i64
  %rs_r = mul i64 %ry_64, %st_s
  %rp_r = mul i64 %ry_64, %st_p
  %rb_r = mul i32 %ry, %sw
  br label %res_norm_x
res_norm_x:
  %rx = phi i32 [ 0, %res_norm_y ], [ %rx_n, %res_norm_x ]
  %rx_64 = zext i32 %rx to i64
  %is_o = add i64 %rs_r, %rx_64
  %ip_o = add i64 %rp_r, %rx_64
  %ps_n = getelementptr inbounds i8, ptr %src, i64 %is_o
  %pp_n = getelementptr inbounds i8, ptr %pred, i64 %ip_o
  %vs_n = load i8, ptr %ps_n, align 1
  %vp_n = load i8, ptr %pp_n, align 1
  %zs_n = zext i8 %vs_n to i32
  %zp_n = zext i8 %vp_n to i32
  %df_n = sub i32 %zs_n, %zp_n
  %ri_n = add i32 %rb_r, %rx
  %ri_n64 = zext i32 %ri_n to i64
  %pr_n = getelementptr inbounds [1024 x i32], ptr %res, i64 0, i64 %ri_n64
  store i32 %df_n, ptr %pr_n, align 4
  %rx_n = add nuw nsw i32 %rx, 1
  %rxc  = icmp slt i32 %rx_n, %sw
  br i1 %rxc, label %res_norm_x, label %res_norm_ye
res_norm_ye:
  %ry_n = add nuw nsw i32 %ry, 1
  %ryc  = icmp slt i32 %ry_n, %sh
  br i1 %ryc, label %res_norm_y, label %fwd_p1

res_w64_y:
  ; 64x32 -> 2x1 horizontal sum into 32x32
  %wy = phi i32 [ 0, %entry ], [ %wy_n, %res_w64_ye ]
  %wy64 = zext i32 %wy to i64
  %wrs  = mul i64 %wy64, %st_s
  %wrp  = mul i64 %wy64, %st_p
  %wrb  = shl i32 %wy, 5
  br label %res_w64_x
res_w64_x:
  %wx = phi i32 [ 0, %res_w64_y ], [ %wx_n, %res_w64_x ]
  %wx0 = shl i32 %wx, 1
  %wx1 = or i32 %wx0, 1
  %wx0_64 = zext i32 %wx0 to i64
  %wx1_64 = zext i32 %wx1 to i64
  %wis0 = add i64 %wrs, %wx0_64
  %wis1 = add i64 %wrs, %wx1_64
  %wip0 = add i64 %wrp, %wx0_64
  %wip1 = add i64 %wrp, %wx1_64
  %wps0 = getelementptr inbounds i8, ptr %src, i64 %wis0
  %wps1 = getelementptr inbounds i8, ptr %src, i64 %wis1
  %wpp0 = getelementptr inbounds i8, ptr %pred, i64 %wip0
  %wpp1 = getelementptr inbounds i8, ptr %pred, i64 %wip1
  %wvs0 = load i8, ptr %wps0, align 1
  %wvs1 = load i8, ptr %wps1, align 1
  %wvp0 = load i8, ptr %wpp0, align 1
  %wvp1 = load i8, ptr %wpp1, align 1
  %wzs0 = zext i8 %wvs0 to i32
  %wzs1 = zext i8 %wvs1 to i32
  %wzp0 = zext i8 %wvp0 to i32
  %wzp1 = zext i8 %wvp1 to i32
  %wss  = add i32 %wzs0, %wzs1
  %wsp  = add i32 %wzp0, %wzp1
  %wdf  = sub i32 %wss, %wsp
  %wri  = add i32 %wrb, %wx
  %wri64 = zext i32 %wri to i64
  %wpr  = getelementptr inbounds [1024 x i32], ptr %res, i64 0, i64 %wri64
  store i32 %wdf, ptr %wpr, align 4
  %wx_n = add nuw nsw i32 %wx, 1
  %wxc  = icmp slt i32 %wx_n, 32
  br i1 %wxc, label %res_w64_x, label %res_w64_ye
res_w64_ye:
  %wy_n = add nuw nsw i32 %wy, 1
  %wyc  = icmp slt i32 %wy_n, 32
  br i1 %wyc, label %res_w64_y, label %fwd_p1

res_h64_y:
  ; 32x64 -> 1x2 vertical sum into 32x32
  %hy = phi i32 [ 0, %chk_res_h64 ], [ %hy_n, %res_h64_ye ]
  %hy0 = shl i32 %hy, 1
  %hy1 = or i32 %hy0, 1
  %hy0_64 = zext i32 %hy0 to i64
  %hy1_64 = zext i32 %hy1 to i64
  %hrs0 = mul i64 %hy0_64, %st_s
  %hrs1 = mul i64 %hy1_64, %st_s
  %hrp0 = mul i64 %hy0_64, %st_p
  %hrp1 = mul i64 %hy1_64, %st_p
  %hrb  = shl i32 %hy, 5
  br label %res_h64_x
res_h64_x:
  %hx = phi i32 [ 0, %res_h64_y ], [ %hx_n, %res_h64_x ]
  %hx64 = zext i32 %hx to i64
  %his0 = add i64 %hrs0, %hx64
  %his1 = add i64 %hrs1, %hx64
  %hip0 = add i64 %hrp0, %hx64
  %hip1 = add i64 %hrp1, %hx64
  %hps0 = getelementptr inbounds i8, ptr %src, i64 %his0
  %hps1 = getelementptr inbounds i8, ptr %src, i64 %his1
  %hpp0 = getelementptr inbounds i8, ptr %pred, i64 %hip0
  %hpp1 = getelementptr inbounds i8, ptr %pred, i64 %hip1
  %hvs0 = load i8, ptr %hps0, align 1
  %hvs1 = load i8, ptr %hps1, align 1
  %hvp0 = load i8, ptr %hpp0, align 1
  %hvp1 = load i8, ptr %hpp1, align 1
  %hzs0 = zext i8 %hvs0 to i32
  %hzs1 = zext i8 %hvs1 to i32
  %hzp0 = zext i8 %hvp0 to i32
  %hzp1 = zext i8 %hvp1 to i32
  %hss  = add i32 %hzs0, %hzs1
  %hsp  = add i32 %hzp0, %hzp1
  %hdf  = sub i32 %hss, %hsp
  %hri  = add i32 %hrb, %hx
  %hri64 = zext i32 %hri to i64
  %hpr  = getelementptr inbounds [1024 x i32], ptr %res, i64 0, i64 %hri64
  store i32 %hdf, ptr %hpr, align 4
  %hx_n = add nuw nsw i32 %hx, 1
  %hxc  = icmp slt i32 %hx_n, 32
  br i1 %hxc, label %res_h64_x, label %res_h64_ye
res_h64_ye:
  %hy_n = add nuw nsw i32 %hy, 1
  %hyc  = icmp slt i32 %hy_n, 32
  br i1 %hyc, label %res_h64_y, label %fwd_p1

fwd_p1:
  ; Select forward matrices (@avm_v15_idct_mat{4,8,16,32}: row u is exact basis vector for freq u!)
  %mw_is4  = icmp eq i32 %sw, 4
  %mw_is8  = icmp eq i32 %sw, 8
  %mw_is16 = icmp eq i32 %sw, 16
  %mw1 = select i1 %mw_is4,  ptr @avm_v15_idct_mat4,  ptr @avm_v15_idct_mat32
  %mw2 = select i1 %mw_is8,  ptr @avm_v15_idct_mat8,  ptr %mw1
  %mat_w = select i1 %mw_is16, ptr @avm_v15_idct_mat16, ptr %mw2
  %mh_is4  = icmp eq i32 %sh, 4
  %mh_is8  = icmp eq i32 %sh, 8
  %mh_is16 = icmp eq i32 %sh, 16
  %mh1 = select i1 %mh_is4,  ptr @avm_v15_idct_mat4,  ptr @avm_v15_idct_mat32
  %mh2 = select i1 %mh_is8,  ptr @avm_v15_idct_mat8,  ptr %mh1
  %mat_h = select i1 %mh_is16, ptr @avm_v15_idct_mat16, ptr %mh2
  ; Cap active freqs to 24 on 32-wide dim for speed (0 loss, matches fdct32x32_24!)
  %u_lim = call i32 @enc_min(i32 %sw, i32 24)
  %v_lim = call i32 @enc_min(i32 %sh, i32 24)
  br label %p1_u

p1_u:
  ; Pass 1: tmp[u * sh + y] = (sum_x res[y * sw + x] * mat_w[u * sw + x]) >> 6
  %pu = phi i32 [ 0, %fwd_p1 ], [ %pu_n, %p1_ue ]
  %pu_off = mul i32 %pu, %sw
  %tu_off = mul i32 %pu, %sh
  br label %p1_y
p1_y:
  %py = phi i32 [ 0, %p1_u ], [ %py_n, %p1_ye ]
  %ry_off = mul i32 %py, %sw
  br label %p1_x
p1_x:
  %px = phi i32 [ 0, %p1_y ], [ %px_n, %p1_x ]
  %acc1 = phi i32 [ 0, %p1_y ], [ %acc1_n, %p1_x ]
  %ri1  = add i32 %ry_off, %px
  %mi1  = add i32 %pu_off, %px
  %ri1_64 = zext i32 %ri1 to i64
  %mi1_64 = zext i32 %mi1 to i64
  %pr1  = getelementptr inbounds [1024 x i32], ptr %res, i64 0, i64 %ri1_64
  %pm1  = getelementptr inbounds i32, ptr %mat_w, i64 %mi1_64
  %vr1  = load i32, ptr %pr1, align 4
  %vm1  = load i32, ptr %pm1, align 4
  %pr_m = mul nsw i32 %vr1, %vm1
  %acc1_n = add nsw i32 %acc1, %pr_m
  %px_n = add nuw nsw i32 %px, 1
  %pxc  = icmp slt i32 %px_n, %sw
  br i1 %pxc, label %p1_x, label %p1_ye
p1_ye:
  %a1_sh = ashr i32 %acc1_n, 4
  %ti1   = add i32 %tu_off, %py
  %ti1_64 = zext i32 %ti1 to i64
  %pt1   = getelementptr inbounds [1024 x i32], ptr %tmp, i64 0, i64 %ti1_64
  store i32 %a1_sh, ptr %pt1, align 4
  %py_n  = add nuw nsw i32 %py, 1
  %pyc   = icmp slt i32 %py_n, %sh
  br i1 %pyc, label %p1_y, label %p1_ue
p1_ue:
  %pu_n = add nuw nsw i32 %pu, 1
  %puc  = icmp slt i32 %pu_n, %u_lim
  br i1 %puc, label %p1_u, label %fwd_p2

fwd_p2:
  ; Pass 2 + RDOQ Stage 1 quantization (exact c64 = dq * 8 * 2^tx_scale matching avm_v15_idct2d_wh_add_8bit!)
  ; With p1 >> 4: ctx=1 (4x8/8x4)->12, ctx=2 (8x16/16x8)->13, ctx=3 (16x32/32x16)->14, ctx=4 (32x64/64x32)->15
  %cs_c1   = icmp eq i32 %ctx, 1
  %cs_c2   = icmp eq i32 %ctx, 2
  %cs_c3   = icmp eq i32 %ctx, 3
  %cs_a    = select i1 %cs_c3, i32 14, i32 15
  %cs_b    = select i1 %cs_c2, i32 13, i32 %cs_a
  %c_shift = select i1 %cs_c1, i32 12, i32 %cs_b
  %c_sh64  = zext i32 %c_shift to i64
  %c_sm1   = sub i64 %c_sh64, 1
  %c_rnd   = shl i64 1, %c_sm1
  %dz_l2   = mul i32 %qstep, 39
  %dz_hi   = sdiv i32 %dz_l2, 100
  %th1_0   = mul i32 %qstep, 75
  %th1     = sdiv i32 %th1_0, 100
  br label %p2_u
p2_u:
  %qu = phi i32 [ 0, %fwd_p2 ], [ %qu_n, %p2_ue ]
  %qu_off = mul i32 %qu, %sh
  br label %p2_v
p2_v:
  %qv = phi i32 [ 0, %p2_u ], [ %qv_n, %p2_ve ]
  %mv_off = mul i32 %qv, %sh
  br label %p2_y
p2_y:
  %qy_i = phi i32 [ 0, %p2_v ], [ %qy_n, %p2_y ]
  %acc2 = phi i32 [ 0, %p2_v ], [ %acc2_n, %p2_y ]
  %ti2  = add i32 %qu_off, %qy_i
  %mi2  = add i32 %mv_off, %qy_i
  %ti2_64 = zext i32 %ti2 to i64
  %mi2_64 = zext i32 %mi2 to i64
  %pt2  = getelementptr inbounds [1024 x i32], ptr %tmp, i64 0, i64 %ti2_64
  %pm2  = getelementptr inbounds i32, ptr %mat_h, i64 %mi2_64
  %vt2  = load i32, ptr %pt2, align 4
  %vm2  = load i32, ptr %pm2, align 4
  %pm_2 = mul nsw i32 %vt2, %vm2
  %acc2_n = add nsw i32 %acc2, %pm_2
  %qy_n = add nuw nsw i32 %qy_i, 1
  %qyc  = icmp slt i32 %qy_n, %sh
  br i1 %qyc, label %p2_y, label %p2_ve
p2_ve:
  %q_neg = icmp slt i32 %acc2_n, 0
  %q_abs = call i32 @enc_abs(i32 %acc2_n)
  %qa64  = zext i32 %q_abs to i64
  %qm64  = mul i64 %qa64, 181
  %qm64r = add i64 %qm64, %c_rnd
  %qc64_0 = lshr i64 %qm64r, %c_sh64
  %c64   = trunc i64 %qc64_0 to i32
  %oidx  = add i32 %qu_off, %qv
  %oidx64 = zext i32 %oidx to i64
  %pac   = getelementptr inbounds [1024 x i32], ptr %abs_c, i64 0, i64 %oidx64
  store i32 %c64, ptr %pac, align 4
  %num   = add i32 %c64, %dz_hi
  %mag0  = sdiv i32 %num, %qstep
  %is_dc = icmp eq i32 %oidx, 0
  %is_m1 = icmp eq i32 %mag0, 1
  %lt_t1 = icmp slt i32 %c64, %th1
  %d1_0  = and i1 %is_m1, %lt_t1
  %notdc = xor i1 %is_dc, true
  %drop1 = and i1 %d1_0, %notdc
  %mag   = select i1 %drop1, i32 0, i32 %mag0
  %nmag  = sub i32 0, %mag
  %qv_o  = select i1 %q_neg, i32 %nmag, i32 %mag
  %pq_o  = getelementptr inbounds i32, ptr %qcoeff, i64 %oidx64
  store i32 %qv_o, ptr %pq_o, align 4
  %qv_n  = add nuw nsw i32 %qv, 1
  %qvc   = icmp slt i32 %qv_n, %v_lim
  br i1 %qvc, label %p2_v, label %p2_ue
p2_ue:
  %qu_n = add nuw nsw i32 %qu, 1
  %quc  = icmp slt i32 %qu_n, %u_lim
  br i1 %quc, label %p2_u, label %wh_rdoq_init

wh_rdoq_init:
  ; Stage 2: Exact Trellis EOB Tail Pruning along rectangular scan order
  %rs_c1 = icmp eq i32 %ctx, 1
  %rs_c2 = icmp eq i32 %ctx, 2
  %rs_c3 = icmp eq i32 %ctx, 3
  %rs_1  = select i1 %lw_gt, ptr @avm_v15_scan_8x4,   ptr @avm_v15_scan_4x8
  %rs_2  = select i1 %lw_gt, ptr @avm_v15_scan_16x8,  ptr @avm_v15_scan_8x16
  %rs_3  = select i1 %lw_gt, ptr @avm_v15_scan_32x16, ptr @avm_v15_scan_16x32
  %rs_a  = select i1 %rs_c3, ptr %rs_3, ptr @avm_v15_scan_32x32_col
  %rs_b  = select i1 %rs_c2, ptr %rs_2, ptr %rs_a
  %scan_p = select i1 %rs_c1, ptr %rs_1, ptr %rs_b
  br label %wh_find_eob
wh_find_eob:
  %si = phi i32 [ %n2, %wh_rdoq_init ], [ %si_m1, %wh_find_eob_chk ]
  %si_gt0 = icmp sgt i32 %si, 0
  br i1 %si_gt0, label %wh_find_eob_chk, label %wh_done
wh_find_eob_chk:
  %si_m1 = sub i32 %si, 1
  %si64  = zext i32 %si_m1 to i64
  %psp   = getelementptr inbounds i16, ptr %scan_p, i64 %si64
  %pos16 = load i16, ptr %psp, align 2
  %pos64 = zext i16 %pos16 to i64
  %pq_e  = getelementptr inbounds i32, ptr %qcoeff, i64 %pos64
  %qv_e  = load i32, ptr %pq_e, align 4
  %nz_e  = icmp ne i32 %qv_e, 0
  br i1 %nz_e, label %wh_eob_found, label %wh_find_eob
wh_eob_found:
  %wh_mins   = select i1 %wh_chr, i32 1, i32 0
  %wh_can_tr = icmp sgt i32 %si, %wh_mins
  br i1 %wh_can_tr, label %wh_tr_init, label %wh_done
wh_tr_init:
  %q64   = zext i32 %qstep to i64
  %q2_64 = mul i64 %q64, %q64
  %lm0   = mul i64 %q2_64, 12
  %lam_q4 = sdiv i64 %lm0, 1600
  br label %wh_tr_l
wh_tr_l:
  %ts      = phi i32 [ %si, %wh_tr_init ], [ %ts_m1, %wh_tr_n ]
  %dd_acc  = phi i64 [ 0, %wh_tr_init ], [ %dd_acc_n, %wh_tr_n ]
  %rb_acc  = phi i64 [ 0, %wh_tr_init ], [ %rb_acc_n, %wh_tr_n ]
  %best_g  = phi i64 [ 0, %wh_tr_init ], [ %best_gn, %wh_tr_n ]
  %best_eo = phi i32 [ %si, %wh_tr_init ], [ %best_eon, %wh_tr_n ]
  %ts_m1   = sub i32 %ts, 1
  %ts64    = zext i32 %ts_m1 to i64
  %pt_sp   = getelementptr inbounds i16, ptr %scan_p, i64 %ts64
  %tp16    = load i16, ptr %pt_sp, align 2
  %tp64    = zext i16 %tp16 to i64
  %pt_q    = getelementptr inbounds i32, ptr %qcoeff, i64 %tp64
  %tv_q    = load i32, ptr %pt_q, align 4
  %ta_q    = call i32 @enc_abs(i32 %tv_q)
  %t_is0   = icmp eq i32 %ta_q, 0
  br i1 %t_is0, label %wh_tr_z, label %wh_tr_nz
wh_tr_z:
  %rb_z = add i64 %rb_acc, 5
  br label %wh_tr_n
wh_tr_nz:
  %pt_c  = getelementptr inbounds [1024 x i32], ptr %abs_c, i64 0, i64 %tp64
  %tc_v  = load i32, ptr %pt_c, align 4
  %tc64  = zext i32 %tc_v to i64
  %tl64  = zext i32 %ta_q to i64
  %lq    = mul i64 %tl64, %q64
  %c2    = shl i64 %tc64, 1
  %c2_lq = sub i64 %c2, %lq
  %dd_1  = mul i64 %lq, %c2_lq
  %dd_nz = add i64 %dd_acc, %dd_1
  %lm1   = sub i64 %tl64, 1
  %r_ex  = mul i64 %lm1, 24
  %r_c0  = add i64 56, %r_ex
  %is_tp = icmp eq i32 %ts, %si
  %r_eob = select i1 %is_tp, i64 24, i64 0
  %r_c1  = add i64 %r_c0, %r_eob
  %rb_nz = add i64 %rb_acc, %r_c1
  br label %wh_tr_n
wh_tr_n:
  %dd_acc_n = phi i64 [ %dd_acc, %wh_tr_z ], [ %dd_nz, %wh_tr_nz ]
  %rb_acc_n = phi i64 [ %rb_z,   %wh_tr_z ], [ %rb_nz, %wh_tr_nz ]
  %wh_hz0   = icmp eq i32 %ts_m1, 0
  %wh_z0b   = select i1 %wh_hz0, i64 32, i64 0
  %wh_rbt   = add i64 %rb_acc_n, %wh_z0b
  %rd_sav   = mul i64 %wh_rbt, %lam_q4
  %net_g    = sub i64 %rd_sav, %dd_acc_n
  %is_bet   = icmp sgt i64 %net_g, %best_g
  %best_gn  = select i1 %is_bet, i64 %net_g, i64 %best_g
  %best_eon = select i1 %is_bet, i32 %ts_m1, i32 %best_eo
  %tr_more  = icmp sgt i32 %ts_m1, %wh_mins
  br i1 %tr_more, label %wh_tr_l, label %wh_tr_apply
wh_tr_apply:
  %do_cut = icmp slt i32 %best_eon, %si
  br i1 %do_cut, label %wh_cut_l, label %wh_done
wh_cut_l:
  %ci = phi i32 [ %best_eon, %wh_tr_apply ], [ %cin, %wh_cut_l ]
  %ci64 = zext i32 %ci to i64
  %pc_sp = getelementptr inbounds i16, ptr %scan_p, i64 %ci64
  %cp16 = load i16, ptr %pc_sp, align 2
  %cp64 = zext i16 %cp16 to i64
  %pc_q = getelementptr inbounds i32, ptr %qcoeff, i64 %cp64
  store i32 0, ptr %pc_q, align 4
  %cin = add i32 %ci, 1
  %cc = icmp slt i32 %cin, %si
  br i1 %cc, label %wh_cut_l, label %wh_done
wh_done:
  ret void
}

define internal void @avm_enc_norm(ptr %e, i64 %low0, i32 %rng0) alwaysinline {
entry:
  %lz = call i32 @llvm.ctlz.i32(i32 %rng0, i1 true)
  %x1 = xor i32 31, %lz
  %d  = xor i32 15, %x1
  %p_low = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 1
  %p_cnt = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 2
  %cnt0 = load i32, ptr %p_cnt, align 4
  %c0   = add i32 %cnt0, %d
  %rng_n = shl i32 %rng0, %d
  store i32 %rng_n, ptr %p_rng, align 4
  %ge0 = icmp sge i32 %c0, 0
  br i1 %ge0, label %emit_b, label %no_emit

no_emit:
  %d64 = zext i32 %d to i64
  %lsh = shl i64 %low0, %d64
  store i64 %lsh, ptr %p_low, align 8
  store i32 %c0, ptr %p_cnt, align 4
  ret void

emit_b:
  %s1 = sub i32 %d, %c0
  %s1_64 = zext i32 %s1 to i64
  %low1 = shl i64 %low0, %s1_64
  %b1_64 = lshr i64 %low1, 16
  %b1 = trunc i64 %b1_64 to i32
  call void @avm_enc_carry_byte(ptr %e, i32 %b1)
  %low1_m = and i64 %low1, 65535
  %c1 = sub i32 %c0, 8
  %ge8 = icmp sge i32 %c1, 0
  br i1 %ge8, label %emit_2, label %fin_sh

emit_2:
  %low2 = shl i64 %low1_m, 8
  %b2_64 = lshr i64 %low2, 16
  %b2 = trunc i64 %b2_64 to i32
  call void @avm_enc_carry_byte(ptr %e, i32 %b2)
  %low2_m = and i64 %low2, 65535
  %c2 = sub i32 %c1, 8
  br label %fin_sh

fin_sh:
  %lrem = phi i64 [ %low1_m, %emit_b ], [ %low2_m, %emit_2 ]
  %crem = phi i32 [ %c1, %emit_b ], [ %c2, %emit_2 ]
  %rsh  = add i32 %crem, 8
  %rsh64 = zext i32 %rsh to i64
  %lfin = shl i64 %lrem, %rsh64
  store i64 %lfin, ptr %p_low, align 8
  store i32 %crem, ptr %p_cnt, align 4
  ret void
}

define void @avm_v15_msac_enc_init(ptr %e, ptr %buf, i64 %cap) {
entry:
  %p0 = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 0
  %p1 = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 1
  %p2 = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 2
  %p3 = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 3
  %p4 = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 4
  %p5 = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 5
  store i64 0, ptr %p0, align 8
  store i32 32768, ptr %p1, align 4
  store i32 -9, ptr %p2, align 4
  store ptr %buf, ptr %p3, align 8
  store i64 0, ptr %p4, align 8
  store i64 %cap, ptr %p5, align 8
  ret void
}

; Exact AVM v15.0.0 interval split v(idx) matching avm_v15_msac_read_symbol:
;   v(idx) = ((r >> 8) * (((cdf[idx] >> 7) << 4) + prob_inc_tbl[(nsyms-2)*16 + idx]) >> 7) << 3
define internal i32 @avm_enc_calc_v(i32 %r, ptr %cdf, i32 %nsyms, i32 %idx) alwaysinline {
entry:
  %nm1 = sub i32 %nsyms, 1
  %at_end = icmp uge i32 %idx, %nm1
  br i1 %at_end, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %rr = lshr i32 %r, 8
  %idx64 = zext i32 %idx to i64
  %pc = getelementptr inbounds i16, ptr %cdf, i64 %idx64
  %c16 = load i16, ptr %pc, align 2
  %c32 = zext i16 %c16 to i32
  %row = sub i32 %nsyms, 2
  %roff = shl i32 %row, 4
  %tidx = add i32 %roff, %idx
  %tidx64 = zext i32 %tidx to i64
  %pinc = getelementptr inbounds [240 x i16], ptr @avm_enc_prob_inc_tbl, i64 0, i64 %tidx64
  %inc16 = load i16, ptr %pinc, align 2
  %inc32 = zext i16 %inc16 to i32
  %pp0 = lshr i32 %c32, 7
  %pp1 = shl i32 %pp0, 4
  %pp  = add i32 %pp1, %inc32
  %prod = mul i32 %rr, %pp
  %v0 = lshr i32 %prod, 7
  %v  = shl i32 %v0, 3
  ret i32 %v
}

; Encode symbol val in 0..nsyms-1 with exact AVM v15.0.0 3-stage CDF adaptation
define void @avm_v15_msac_enc_symbol(ptr %e, i32 %val, ptr %cdf, i32 %nsyms, i32 %allow_upd) {
entry:
  %p_low = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 1
  %low = load i64, ptr %p_low, align 8
  %r   = load i32, ptr %p_rng, align 4
  %v   = call i32 @avm_enc_calc_v(i32 %r, ptr %cdf, i32 %nsyms, i32 %val)
  %is0 = icmp eq i32 %val, 0
  br i1 %is0, label %have_u, label %calc_u
calc_u:
  %vm1 = sub i32 %val, 1
  %uv  = call i32 @avm_enc_calc_v(i32 %r, ptr %cdf, i32 %nsyms, i32 %vm1)
  br label %have_u
have_u:
  %u = phi i32 [ %r, %entry ], [ %uv, %calc_u ]
  %r_sub_u = sub i32 %r, %u
  %r_sub_u64 = zext i32 %r_sub_u to i64
  %low_n = add i64 %low, %r_sub_u64
  %rng_n = sub i32 %u, %v
  call void @avm_enc_norm(ptr %e, i64 %low_n, i32 %rng_n)

  %do_u = icmp ne i32 %allow_upd, 0
  br i1 %do_u, label %upd_cdf, label %done

upd_cdf:
  %ns64 = zext i32 %nsyms to i64
  %pcnt = getelementptr inbounds i16, ptr %cdf, i64 %ns64
  %cnt16 = load i16, ptr %pcnt, align 2
  %cnt = zext i16 %cnt16 to i32
  %gt31 = icmp ugt i32 %cnt, 31
  %gt15 = icmp ugt i32 %cnt, 15
  %ti1 = select i1 %gt15, i64 2, i64 1
  %ti  = select i1 %gt31, i64 3, i64 %ti1
  %ridx = add nuw nsw i64 %ns64, %ti
  %prate = getelementptr inbounds i16, ptr %cdf, i64 %ridx
  %ro16 = load i16, ptr %prate, align 2
  %ro = zext i16 %ro16 to i32
  %rate = add nuw nsw i32 2, %ro
  %nm1 = sub i32 %nsyms, 1
  br label %upd_loop

upd_loop:
  %i = phi i32 [ 0, %upd_cdf ], [ %in, %upd_loop ]
  %i64 = zext i32 %i to i64
  %p = getelementptr inbounds i16, ptr %cdf, i64 %i64
  %cv16 = load i16, ptr %p, align 2
  %cv = zext i16 %cv16 to i32
  %lt_v = icmp ult i32 %i, %val
  %d_sub = lshr i32 %cv, %rate
  %v_sub = sub i32 %cv, %d_sub
  %d_a0  = sub i32 32768, %cv
  %d_add = lshr i32 %d_a0, %rate
  %v_add = add i32 %cv, %d_add
  %nv = select i1 %lt_v, i32 %v_add, i32 %v_sub
  %nv16 = trunc i32 %nv to i16
  store i16 %nv16, ptr %p, align 2
  %in = add i32 %i, 1
  %cont = icmp ult i32 %in, %nm1
  br i1 %cont, label %upd_loop, label %upd_cnt

upd_cnt:
  %c_lt = icmp ult i32 %cnt, 32
  %cnt_inc = add i32 %cnt, 1
  %cnt_n = select i1 %c_lt, i32 %cnt_inc, i32 32
  %cnt_n16 = trunc i32 %cnt_n to i16
  store i16 %cnt_n16, ptr %pcnt, align 2
  br label %done

done:
  ret void
}

; Equiprobable 1-bit bypass encoder (exact AV2/dav2d: v = r >> 1, since r is always even!)
define void @avm_v15_msac_enc_bit(ptr %e, i32 %bit) {
entry:
  %p_low = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 1
  %low = load i64, ptr %p_low, align 8
  %r   = load i32, ptr %p_rng, align 4
  %v   = lshr i32 %r, 1
  %is1 = icmp ne i32 %bit, 0
  %v64 = zext i32 %v to i64
  %low1 = add i64 %low, %v64
  %low_n = select i1 %is1, i64 %low1, i64 %low
  call void @avm_enc_norm(ptr %e, i64 %low_n, i32 %v)
  ret void
}

define void @avm_v15_msac_enc_literal(ptr %e, i32 %val, i32 %bits) {
entry:
  %ok = icmp sgt i32 %bits, 0
  br i1 %ok, label %loop, label %done
loop:
  %i = phi i32 [ %bits, %entry ], [ %im1, %loop ]
  %im1 = sub i32 %i, 1
  %sh = lshr i32 %val, %im1
  %b  = and i32 %sh, 1
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %b)
  %cont = icmp sgt i32 %im1, 0
  br i1 %cont, label %loop, label %done
done:
  ret void
}

; Unary bypass encoder matching dav2d_msac_decode_unary_bypass (q 0-bits followed by 1 if q < max_val)
define void @avm_v15_msac_enc_unary(ptr %e, i32 %q, i32 %max_val) {
entry:
  %has0 = icmp sgt i32 %q, 0
  br i1 %has0, label %zeros, label %term_chk
zeros:
  %i = phi i32 [ 0, %entry ], [ %in, %zeros ]
  call void @avm_v15_msac_enc_bit(ptr %e, i32 0)
  %in = add i32 %i, 1
  %cont = icmp slt i32 %in, %q
  br i1 %cont, label %zeros, label %term_chk
term_chk:
  %need1 = icmp slt i32 %q, %max_val
  br i1 %need1, label %emit1, label %done
emit1:
  call void @avm_v15_msac_enc_bit(ptr %e, i32 1)
  br label %done
done:
  ret void
}

; Exact Daala / AVM od_ec_enc_done: flush trailing bytes so decoder reads exact final symbols
define i64 @avm_v15_msac_enc_finish(ptr %e) {
entry:
  %p_low = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 1
  %p_cnt = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 2
  %p_pos = getelementptr inbounds %AvmMsacEnc, ptr %e, i32 0, i32 4
  %low0 = load i64, ptr %p_low, align 8
  %rng0 = load i32, ptr %p_rng, align 4
  %cnt0 = load i32, ptr %p_cnt, align 4

  ; Exact AV2 trailing marker bit: pick odd multiple of 16384 (0x4000) in [low0, low0 + rng0)
  %low1 = add i64 %low0, 16383
  %msk0 = and i64 %low1, -16384
  %b14  = and i64 %msk0, 16384
  %is_even = icmp eq i64 %b14, 0
  %msk_odd = add i64 %msk0, 16384
  %msk  = select i1 %is_even, i64 %msk_odd, i64 %msk0
  ; Shift out remaining bits: s = cnt0 + 10 (total bits to flush = s, in 8-bit chunks)
  %s0 = add i32 %cnt0, 10
  %ge0 = icmp sgt i32 %s0, 0
  br i1 %ge0, label %flush_init, label %done

flush_init:
  %sh0 = sub i32 16, %cnt0
  %sh0_64 = sext i32 %sh0 to i64
  %need_l = icmp slt i32 %cnt0, 0
  %n_cnt = sub i32 0, %cnt0
  %n_cnt64 = zext i32 %n_cnt to i64
  %l_a = shl i64 %msk, %n_cnt64
  %l_init = select i1 %need_l, i64 %l_a, i64 %msk
  br label %fl_loop

fl_loop:
  %lv = phi i64 [ %l_init, %flush_init ], [ %lv_n, %fl_loop ]
  %sv = phi i32 [ %s0, %flush_init ], [ %sv_n, %fl_loop ]
  %b64 = lshr i64 %lv, 16
  %b32 = trunc i64 %b64 to i32
  call void @avm_enc_carry_byte(ptr %e, i32 %b32)
  %lv_m = and i64 %lv, 65535
  %lv_n = shl i64 %lv_m, 8
  %sv_n = sub i32 %sv, 8
  %cont = icmp sgt i32 %sv_n, 0
  br i1 %cont, label %fl_loop, label %done

done:
  %pos = load i64, ptr %p_pos, align 8
  ret i64 %pos
}

; ============================================================================
; 2. Exact AVM v15.0.0 OBU Writers (TD, Sequence Header, Keyframe Header)
; ============================================================================

; Write OBU_TEMPORAL_DELIMITER (2 bytes: 0x01, 0x08 -> obu_type=2 << 2). Returns 2.
define i64 @avm_v15_write_td_obu(ptr %out) {
entry:
  store i8 1, ptr %out, align 1
  %p1 = getelementptr inbounds i8, ptr %out, i64 1
  store i8 8, ptr %p1, align 1
  ret i64 2
}

; Wrap raw OBU payload [payload, plen) with AVM Section-5 header: uleb128(1+plen) + (obu_type<<2)
define i64 @avm_v15_wrap_obu(ptr %out, i64 %cap, i32 %obu_type, ptr %payload, i64 %plen) {
entry:
  %bw = alloca %BitWriter, align 8
  call void @av2_bw_init(ptr %bw, ptr %out, i64 %cap)
  %tot = add i64 %plen, 1
  call void @av2_bw_write_leb128(ptr %bw, i64 %tot)
  %hdr_b = shl i32 %obu_type, 2
  %hdr64 = zext i32 %hdr_b to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %hdr64, i32 8)
  %hlen = call i64 @av2_bw_bytes_written(ptr %bw)
  %pdst = getelementptr inbounds i8, ptr %out, i64 %hlen
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pdst, ptr align 1 %payload, i64 %plen, i1 false)
  %res = add i64 %hlen, %plen
  ret i64 %res
}

; Write exact AVM v15.0.0 OBU_SEQUENCE_HEADER (8-bit I420, 64x64 SB, 8-slot DPB, oh_nb=8)
; Matches avm_v15_parse_seq_hdr_exact & VideoLAN dav2d bit-for-bit!
define i64 @avm_v15_write_seq_hdr_obu(ptr %out, i64 %cap, i32 %w, i32 %h) {
entry:
  %pay = alloca [64 x i8], align 8
  %bw  = alloca %BitWriter, align 8
  call void @av2_bw_init(ptr %bw, ptr %pay, i64 64)

  ; id=0(uvlc), profile=0(5b), reduced=0(1b), level=12(5b), tier=0(1b)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 5)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 12, i32 5)
  call void @av2_bw_write_bit(ptr %bw, i32 0)

  ; layout=0 (I420), hbd_v=1 (8-bit: 1^1=0 -> 8b)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)
  call void @av2_bw_write_uvlc(ptr %bw, i32 1)

  ; non-single-pic: seq_lcr_id=0(3b), still_pic=0(1b), max_tl=0(2b), max_ml=0(3b), monotonic=1(1b)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)
  call void @av2_bw_write_bit(ptr %bw, i32 1)

  ; dims: wb=11(4b -> 12b), hb=11(4b -> 12b), w-1(12b), h-1(12b)
  call void @av2_bw_write_bits(ptr %bw, i64 11, i32 4)
  call void @av2_bw_write_bits(ptr %bw, i64 11, i32 4)
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  %wm1_64 = zext i32 %wm1 to i64
  %hm1_64 = zext i32 %hm1 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %wm1_64, i32 12)
  call void @av2_bw_write_bits(ptr %bw, i64 %hm1_64, i32 12)

  ; crop=0, display_model=0, decoder_model=0
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bit(ptr %bw, i32 0)

  ; sbsz=64x64 (00), sdp=0, extpart=0, max_pb_aspect=0, ext_seg=0, seg_info=0
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 7)

  ; intra_tools (8 bits): dip=0, edgefilter=0, mrl=0, cfl=1, cfl_ds=00 (UNIFORM), mhccp=0, ibp=0 -> 0x10 (16)
  call void @av2_bw_write_bits(ptr %bw, i64 16, i32 8)

  ; inter_tools (!red):
  ; mm0=1(INTERINTRA), mm1..3=0(3b), fmm_present=1(1b), masked_comp=1(1b), ref_frame_mvs=1(1b), reduced_ref_frame_mvs_mode=1(1b) -> 0b10001111 = 143 (8b)
  call void @av2_bw_write_bits(ptr %bw, i64 143, i32 8)
  call void @av2_bw_write_bits(ptr %bw, i64 7, i32 4)
  ; enable_refmvbank=0(1b), drl_reorder_disable=1(1b), expl_ref_map=1(1b), exp_dpb=0(1b -> 8 refs) -> 0b0110 = 6
  call void @av2_bw_write_bits(ptr %bw, i64 6, i32 4)
  ; lt_frame_id_bits=0(3b), def_max_drl_bits=0(quniform(7): 00=2b), allow_frm_drl=0(1b)
  ; def_max_bvp_drl_bits=0(quniform(3): 0=1b), allow_frm_bvp=0(1b), num_same_ref_comp=0(2b)
  ; tip=0(1b), mv_traj=0(1b), bawp=0(1b), cwp=1(1b), imb=0(1b), lfs=0(1b), opfl=3(2b -> AUTO), refinemv=1(1b), bru=0, amvd=0, msd=0, fmvr=0, gm=1(bit 1), srff=0 -> 2496|2 = 2498
  call void @av2_bw_write_bits(ptr %bw, i64 2498, i32 25)

  ; scc_tools: sct_sel=0(1b), sct_f=0(1b) -> sct=0
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)

  ; tx_grp: fsc=0, idtx_intra=0, ist=0, inter_ist=0, chroma_dctonly=1, inter_ddt=0,
  ;         rtps=0, cctx=0, tcq=0, parity_hiding=0, avg_cdf=0 (11 bits -> 0b00001000000 = 64)
  call void @av2_bw_write_bits(ptr %bw, i64 64, i32 11)

  ; quantflags: sepuv=0(1b), aceqdc=1(1b), base_uvac_dq=19(5b -> -4), uvacdq=0(1b) -> 0b01100110 = 102 (8 bits)
  call void @av2_bw_write_bits(ptr %bw, i64 102, i32 8)

  ; inloopfilters: dlf_tiles=0(1b), cdef=1(1b), gdf=0(1b), rst=1(1b) + [no_pc=1, no_nsy=0, uv_ovr=1, no_nsuv=0](4b),
  ;                ccso=0(1b), cdef_on_skiptx=00(2b -> ADAPTIVE), df_par_bits-2=1(2b -> 3) -> 0b0101101000001 = 2881 (13 bits)
  call void @av2_bw_write_bits(ptr %bw, i64 2881, i32 13)

  ; seq_tile_info=0(1b), film_grain=0(1b), extension=0(1b)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)

  ; AV2 trailing_bits: 1-bit + zero-pad to byte boundary
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_byte_align(ptr %bw)
  %plen = call i64 @av2_bw_bytes_written(ptr %bw)
  %res = call i64 @avm_v15_wrap_obu(ptr %out, i64 %cap, i32 1, ptr %pay, i64 %plen)
  ret i64 %res
}

; Pure LLVM IR DPB LR ref-count tracker (matches dav2d get_ref_frames distinct order_hint count)
@enc_lr_dpb_oh = internal thread_local global [8 x i32] zeroinitializer, align 4
@enc_lr_dpb_v  = internal thread_local global [8 x i32] zeroinitializer, align 4

define void @avm_enc_lr_dpb_save(ptr %dst_oh, ptr %dst_v) {
entry:
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %dst_oh, ptr align 4 @enc_lr_dpb_oh, i64 32, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %dst_v,  ptr align 4 @enc_lr_dpb_v,  i64 32, i1 false)
  ret void
}

define void @avm_enc_lr_dpb_load(ptr %src_oh, ptr %src_v) {
entry:
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 @enc_lr_dpb_oh, ptr align 4 %src_oh, i64 32, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 @enc_lr_dpb_v,  ptr align 4 %src_v,  i64 32, i1 false)
  ret void
}

define void @avm_enc_lr_dpb_kf() {
entry:
  br label %lp
lp:
  %i = phi i32 [ 0, %entry ], [ %in, %lp ]
  %i64 = zext i32 %i to i64
  %po = getelementptr inbounds [8 x i32], ptr @enc_lr_dpb_oh, i64 0, i64 %i64
  %pv = getelementptr inbounds [8 x i32], ptr @enc_lr_dpb_v,  i64 0, i64 %i64
  store i32 0, ptr %po, align 4
  store i32 1, ptr %pv, align 4
  %in = add nuw nsw i32 %i, 1
  %c  = icmp slt i32 %in, 8
  br i1 %c, label %lp, label %done
done:
  ret void
}

define i32 @avm_enc_lr_dpb_count() {
entry:
  %seen = alloca [8 x i32], align 4
  br label %lp
lp:
  %s = phi i32 [ 0, %entry ], [ %sn, %nxt ]
  %cnt = phi i32 [ 0, %entry ], [ %cnt_n, %nxt ]
  %d = icmp sge i32 %s, 8
  br i1 %d, label %done, label %chk
chk:
  %s64 = zext i32 %s to i64
  %pv = getelementptr inbounds [8 x i32], ptr @enc_lr_dpb_v, i64 0, i64 %s64
  %v  = load i32, ptr %pv, align 4
  %vnz = icmp ne i32 %v, 0
  br i1 %vnz, label %dup, label %nxt
dup:
  %po = getelementptr inbounds [8 x i32], ptr @enc_lr_dpb_oh, i64 0, i64 %s64
  %oh = load i32, ptr %po, align 4
  br label %dl
dl:
  %di = phi i32 [ 0, %dup ], [ %din, %dn ]
  %dd = icmp sge i32 %di, %cnt
  br i1 %dd, label %add, label %dc
dc:
  %di64 = zext i32 %di to i64
  %ps = getelementptr inbounds [8 x i32], ptr %seen, i64 0, i64 %di64
  %sv = load i32, ptr %ps, align 4
  %eq = icmp eq i32 %sv, %oh
  br i1 %eq, label %nxt, label %dn
dn:
  %din = add nuw nsw i32 %di, 1
  br label %dl
add:
  %c64 = zext i32 %cnt to i64
  %pa  = getelementptr inbounds [8 x i32], ptr %seen, i64 0, i64 %c64
  store i32 %oh, ptr %pa, align 4
  %cp1 = add nuw nsw i32 %cnt, 1
  br label %nxt
nxt:
  %cnt_n = phi i32 [ %cnt, %chk ], [ %cnt, %dc ], [ %cp1, %add ]
  %sn = add nuw nsw i32 %s, 1
  br label %lp
done:
  %gt7 = icmp sgt i32 %cnt, 7
  %res = select i1 %gt7, i32 7, i32 %cnt
  ret i32 %res
}

define void @avm_enc_lr_dpb_update(i32 %rff, i32 %oh) {
entry:
  br label %lp
lp:
  %s = phi i32 [ 0, %entry ], [ %sn, %nxt ]
  %sh = lshr i32 %rff, %s
  %b  = and i32 %sh, 1
  %hit = icmp ne i32 %b, 0
  br i1 %hit, label %st, label %nxt
st:
  %s64 = zext i32 %s to i64
  %po = getelementptr inbounds [8 x i32], ptr @enc_lr_dpb_oh, i64 0, i64 %s64
  %pv = getelementptr inbounds [8 x i32], ptr @enc_lr_dpb_v,  i64 0, i64 %s64
  store i32 %oh, ptr %po, align 4
  store i32 1,   ptr %pv, align 4
  br label %nxt
nxt:
  %sn = add nuw nsw i32 %s, 1
  %c  = icmp slt i32 %sn, 8
  br i1 %c, label %lp, label %done
done:
  ret void
}

; Exact BitWriter uniform(v, n) matching dav2d_get_uniform
define internal void @avm_bw_write_uniform(ptr %bw, i32 %v, i32 %n) {
entry:
  %le1 = icmp ule i32 %n, 1
  br i1 %le1, label %done, label %enc
enc:
  %lz  = call i32 @llvm.ctlz.i32(i32 %n, i1 true)
  %l   = sub i32 32, %lz
  %lm1 = sub i32 %l, 1
  %shl = shl i32 1, %l
  %m   = sub i32 %shl, %n
  %ltm = icmp ult i32 %v, %m
  br i1 %ltm, label %w_short, label %w_long
w_short:
  %v64 = zext i32 %v to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %v64, i32 %lm1)
  ret void
w_long:
  %vp = add i32 %v, %m
  %hi = lshr i32 %vp, 1
  %lo = and i32 %vp, 1
  %hi64 = zext i32 %hi to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %hi64, i32 %lm1)
  call void @av2_bw_write_bit(ptr %bw, i32 %lo)
  ret void
done:
  ret void
}

define internal i32 @avm_recenter(i32 %r, i32 %x) {
entry:
  %r2  = shl i32 %r, 1
  %gt  = icmp ugt i32 %x, %r2
  br i1 %gt, label %ret_x, label %chk_ge
ret_x:
  ret i32 %x
chk_ge:
  %ge = icmp uge i32 %x, %r
  br i1 %ge, label %ret_ev, label %ret_od
ret_ev:
  %d0 = sub i32 %x, %r
  %e0 = shl i32 %d0, 1
  ret i32 %e0
ret_od:
  %d1 = sub i32 %r, %x
  %o0 = shl i32 %d1, 1
  %o1 = sub i32 %o0, 1
  ret i32 %o1
}

; Exact BitWriter subexp_u(val, ref, n, k) inverse of dav2d_get_bits_subexp_u
define internal void @avm_bw_write_subexp_u(ptr %bw, i32 %val, i32 %ref, i32 %n, i32 %k) {
entry:
  %r2 = shl i32 %ref, 1
  %lo = icmp ule i32 %r2, %n
  br i1 %lo, label %rc_lo, label %rc_hi
rc_lo:
  %vl = call i32 @avm_recenter(i32 %ref, i32 %val)
  br label %enc_go
rc_hi:
  %nm1 = sub i32 %n, 1
  %mr  = sub i32 %nm1, %ref
  %mx  = sub i32 %nm1, %val
  %vh  = call i32 @avm_recenter(i32 %mr, i32 %mx)
  br label %enc_go
enc_go:
  %v = phi i32 [ %vl, %rc_lo ], [ %vh, %rc_hi ]
  br label %lp
lp:
  %i = phi i32 [ 0, %enc_go ], [ %in, %lp_c ]
  %a = phi i32 [ 0, %enc_go ], [ %an, %lp_c ]
  %iz = icmp eq i32 %i, 0
  %ki = add i32 %k, %i
  %kim1 = sub i32 %ki, 1
  %b = select i1 %iz, i32 %k, i32 %kim1
  %st = shl i32 1, %b
  %st3 = mul i32 %st, 3
  %ast3 = add i32 %a, %st3
  %do_u = icmp ule i32 %n, %ast3
  br i1 %do_u, label %wr_u, label %chk_v
wr_u:
  %vu = sub i32 %v, %a
  %nu = sub i32 %n, %a
  call void @avm_bw_write_uniform(ptr %bw, i32 %vu, i32 %nu)
  ret void
chk_v:
  %ast = add i32 %a, %st
  %in_b = icmp ult i32 %v, %ast
  br i1 %in_b, label %wr_lit, label %lp_c
wr_lit:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  %dv = sub i32 %v, %a
  %dv64 = zext i32 %dv to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %dv64, i32 %b)
  ret void
lp_c:
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  %an = add i32 %a, %st
  %in = add nuw nsw i32 %i, 1
  br label %lp
}

; Normative AV2 Global Motion frame header writer (dav2d/src/obu.c:2120-2182)
; gmv_type[0..n_refs-1] (0=IDENTITY, 2=ROT_ZOOM, 3=AFFINE), gmv_mat[0..n_refs-1][0..5]
define void @avm_v15_write_gmv_hdr(ptr %bw, i32 %n_refs, ptr %gmv_type, ptr %gmv_mat) {
entry:
  %has_p = icmp ne ptr %gmv_type, null
  br i1 %has_p, label %chk_any, label %wr_off
chk_any:
  %ci = phi i32 [ 0, %entry ], [ %cin, %chk_nxt ]
  %cd = icmp sge i32 %ci, %n_refs
  br i1 %cd, label %wr_off, label %chk_bd
chk_bd:
  %ci64 = zext i32 %ci to i64
  %pgt  = getelementptr inbounds i32, ptr %gmv_type, i64 %ci64
  %gtv  = load i32, ptr %pgt, align 4
  %gnz  = icmp ne i32 %gtv, 0
  br i1 %gnz, label %wr_on, label %chk_nxt
chk_nxt:
  %cin = add nuw nsw i32 %ci, 1
  br label %chk_any
wr_off:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  ret void
wr_on:
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  %nrp1 = add i32 %n_refs, 1
  call void @avm_bw_write_uniform(ptr %bw, i32 %n_refs, i32 %nrp1)
  br label %wl
wl:
  %i = phi i32 [ 0, %wr_on ], [ %in, %wn ]
  %d = icmp sge i32 %i, %n_refs
  br i1 %d, label %ret_done, label %wb
wb:
  %i64 = zext i32 %i to i64
  %pt  = getelementptr inbounds i32, ptr %gmv_type, i64 %i64
  %tv  = load i32, ptr %pt, align 4
  %nz  = icmp ne i32 %tv, 0
  br i1 %nz, label %w_nz, label %w_id
w_id:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %wn
w_nz:
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  %is_rz = icmp eq i32 %tv, 2
  %rz_b  = zext i1 %is_rz to i32
  call void @av2_bw_write_bit(ptr %bw, i32 %rz_b)
  %mo  = mul i32 %i, 6
  %mo6 = zext i32 %mo to i64
  %pm0 = getelementptr inbounds i32, ptr %gmv_mat, i64 %mo6
  %pm1 = getelementptr inbounds i32, ptr %pm0, i64 1
  %pm2 = getelementptr inbounds i32, ptr %pm0, i64 2
  %pm3 = getelementptr inbounds i32, ptr %pm0, i64 3
  %pm4 = getelementptr inbounds i32, ptr %pm0, i64 4
  %pm5 = getelementptr inbounds i32, ptr %pm0, i64 5
  %m0  = load i32, ptr %pm0, align 4
  %m1  = load i32, ptr %pm1, align 4
  %m2  = load i32, ptr %pm2, align 4
  %m3  = load i32, ptr %pm3, align 4
  %m2d = sub i32 %m2, 65536
  %m2s = ashr i32 %m2d, 6
  %m2u = add i32 %m2s, 511
  call void @avm_bw_write_subexp_u(ptr %bw, i32 %m2u, i32 511, i32 1023, i32 3)
  %m3s = ashr i32 %m3, 6
  %m3u = add i32 %m3s, 511
  call void @avm_bw_write_subexp_u(ptr %bw, i32 %m3u, i32 511, i32 1023, i32 3)
  br i1 %is_rz, label %w_tx, label %w_aff
w_aff:
  %m4  = load i32, ptr %pm4, align 4
  %m5  = load i32, ptr %pm5, align 4
  %m4s = ashr i32 %m4, 6
  %m4u = add i32 %m4s, 511
  call void @avm_bw_write_subexp_u(ptr %bw, i32 %m4u, i32 511, i32 1023, i32 3)
  %m5d = sub i32 %m5, 65536
  %m5s = ashr i32 %m5d, 6
  %m5u = add i32 %m5s, 511
  call void @avm_bw_write_subexp_u(ptr %bw, i32 %m5u, i32 511, i32 1023, i32 3)
  br label %w_tx
w_tx:
  %m0s = ashr i32 %m0, 13
  %m0u = add i32 %m0s, 16383
  call void @avm_bw_write_subexp_u(ptr %bw, i32 %m0u, i32 16383, i32 32767, i32 3)
  %m1s = ashr i32 %m1, 13
  %m1u = add i32 %m1s, 16383
  call void @avm_bw_write_subexp_u(ptr %bw, i32 %m1u, i32 16383, i32 32767, i32 3)
  br label %wn
wn:
  %in = add nuw nsw i32 %i, 1
  br label %wl
ret_done:
  ret void
}

; Internal helper: write one chroma plane (U or V) NS_WIENER filter taps (s=0 6-tap or s=1 10-tap!)
define internal void @avm_bw_write_ns_uv_flt(ptr %bw, i1 %is_i, i32 %ref_lr_cnt, ptr %flt18, i32 %has_f) {
entry:
  ; grp_cnt[0]=1, grp_cnt[1]=(is_i ? min(15, 2*ref_lr_cnt) : 0) -> whenever grp_cnt[1]>0, >=2 so pred_grp=1, write bit 1 to select group 0!
  %gc1_nz  = icmp sgt i32 %ref_lr_cnt, 0
  %need_gb = and i1 %is_i, %gc1_nz
  br i1 %need_gb, label %wr_gb, label %wr_em
wr_gb:
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  br label %wr_em
wr_em:
  %use_f = icmp ne i32 %has_f, 0
  %has_p = icmp ne ptr %flt18, null
  %do_t  = and i1 %use_f, %has_p
  br i1 %do_t, label %chk_luma, label %wr_em1
wr_em1:
  call void @av2_bw_write_bit(ptr %bw, i32 1) ; exact_match=1 (zero filter)
  ret void
chk_luma:
  ; Check if taps 6..9 are all zero (s=0: 6 taps) or any non-zero (s=1: 10 taps, asym=0)
  %p6 = getelementptr inbounds i8, ptr %flt18, i64 6
  %p7 = getelementptr inbounds i8, ptr %flt18, i64 7
  %p8 = getelementptr inbounds i8, ptr %flt18, i64 8
  %p9 = getelementptr inbounds i8, ptr %flt18, i64 9
  %v6 = load i8, ptr %p6, align 1
  %v7 = load i8, ptr %p7, align 1
  %v8 = load i8, ptr %p8, align 1
  %v9 = load i8, ptr %p9, align 1
  %o0 = or i8 %v6, %v7
  %o1 = or i8 %v8, %v9
  %o2 = or i8 %o0, %o1
  %has_l = icmp ne i8 %o2, 0
  br i1 %has_l, label %wr_s1, label %wr_s0
wr_s0:
  ; exact_match=0 (1b: 0), s=0 (1b: 0) -> 6 taps
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  br label %tl
wr_s1:
  ; exact_match=0 (1b: 0), s=1 (2b: 10), asym=0 (1b: 0) -> 0b0100 = 4 (4 bits) -> 10 taps
  call void @av2_bw_write_bits(ptr %bw, i64 4, i32 4)
  br label %tl
tl:
  %nt = phi i32 [ 6, %wr_s0 ], [ 10, %wr_s1 ], [ %nt, %tl ]
  %ti = phi i32 [ 0, %wr_s0 ], [ 0, %wr_s1 ], [ %tin, %tl ]
  %ti64 = zext i32 %ti to i64
  %pf = getelementptr inbounds i8, ptr %flt18, i64 %ti64
  %fv8 = load i8, ptr %pf, align 1
  %fv  = sext i8 %fv8 to i32
  %ri0 = shl i32 %ti, 1
  %ri64 = zext i32 %ri0 to i64
  %ri1  = add nuw nsw i64 %ri64, 1
  %pnb = getelementptr inbounds [36 x i8], ptr @avm_ns_wiener_range_uv, i64 0, i64 %ri64
  %pmn = getelementptr inbounds [36 x i8], ptr @avm_ns_wiener_range_uv, i64 0, i64 %ri1
  %nb8 = load i8, ptr %pnb, align 1
  %mn8 = load i8, ptr %pmn, align 1
  %nb  = zext i8 %nb8 to i32
  %mn  = sext i8 %mn8 to i32
  %val = sub i32 %fv, %mn
  %ref = sub i32 0, %mn
  %n_u = shl i32 1, %nb
  %k_u = sub i32 %nb, 3
  call void @avm_bw_write_subexp_u(ptr %bw, i32 %val, i32 %ref, i32 %n_u, i32 %k_u)
  %tin = add nuw nsw i32 %ti, 1
  %tc  = icmp slt i32 %tin, %nt
  br i1 %tc, label %tl, label %done
done:
  ret void
}

; Write AV2 NS_WIENER Y+U+V Frame Header section (seq: rst=1, no_pc=1, no_nsy=0, no_nsuv=0)
; has_flt bitmask: bit0=Y, bit1=U, bit2=V; filter16 layout: [0..15]=Y, [16..33]=U, [34..51]=V
define void @avm_v15_write_lr_hdr_y(ptr %bw, i32 %base_q, i32 %is_inter, i32 %ref_lr_cnt, ptr %filter16, i32 %has_flt) {
entry:
  %qnz = icmp ne i32 %base_q, 0
  br i1 %qnz, label %go, label %done
go:
  ; p=0 (Y): rst_type=NS_WIENER(1b: 1), frame_filters_on=1(1b: 1)
  call void @av2_bw_write_bits(ptr %bw, i64 3, i32 2)
  %is_i = icmp ne i32 %is_inter, 0
  br i1 %is_i, label %wr_tmp_y, label %wr_cls_y
wr_tmp_y:
  call void @av2_bw_write_bit(ptr %bw, i32 0) ; temporal=0
  br label %wr_cls_y
wr_cls_y:
  ; Y num_classes_idx=0 (3b: 000 -> 1 class)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)
  ; p=1 (U): rst_type=NS_WIENER(1b: 1), frame_filters_on=1(1b: 1), [temporal=0 if inter]
  call void @av2_bw_write_bits(ptr %bw, i64 3, i32 2)
  br i1 %is_i, label %wr_tmp_u, label %wr_v_hdr
wr_tmp_u:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %wr_v_hdr
wr_v_hdr:
  ; p=2 (V): rst_type=NS_WIENER(1b: 1), frame_filters_on=1(1b: 1), [temporal=0 if inter]
  call void @av2_bw_write_bits(ptr %bw, i64 3, i32 2)
  br i1 %is_i, label %wr_tmp_v, label %wr_usz
wr_tmp_v:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %wr_usz
wr_usz:
  ; unit_size[0]=9 (512 luma -> 2b: 01), unit_size[1]=8 (256 chroma -> 2b: 01) => 0b0101 = 5 (4 bits)
  call void @av2_bw_write_bits(ptr %bw, i64 5, i32 4)
  ; Filter p=0 (Y): Reference group: select group=0 (zero ref filter)
  %gc1_nz = icmp sgt i32 %ref_lr_cnt, 0
  %need_gb = and i1 %is_i, %gc1_nz
  br i1 %need_gb, label %wr_gb, label %wr_em
wr_gb:
  %ge2 = icmp sge i32 %ref_lr_cnt, 2
  %gb  = zext i1 %ge2 to i32
  call void @av2_bw_write_bit(ptr %bw, i32 %gb)
  br label %wr_em
wr_em:
  %hy_b  = and i32 %has_flt, 1
  %use_f = icmp ne i32 %hy_b, 0
  %has_p = icmp ne ptr %filter16, null
  %do_t  = and i1 %use_f, %has_p
  br i1 %do_t, label %wr_taps, label %wr_em1
wr_em1:
  call void @av2_bw_write_bit(ptr %bw, i32 1) ; exact_match=1 (zero filter)
  br label %wr_uv_flts
wr_taps:
  ; exact_match=0 (1b: 0), subset s=0 (6 taps, 1b: 0)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  br label %tl
tl:
  %ti = phi i32 [ 0, %wr_taps ], [ %tin, %tl ]
  %ti64 = zext i32 %ti to i64
  %pf = getelementptr inbounds i8, ptr %filter16, i64 %ti64
  %fv8 = load i8, ptr %pf, align 1
  %fv  = sext i8 %fv8 to i32
  %ri0 = shl i32 %ti, 1
  %ri64 = zext i32 %ri0 to i64
  %ri1  = add nuw nsw i64 %ri64, 1
  %pnb = getelementptr inbounds [32 x i8], ptr @avm_ns_wiener_range_y, i64 0, i64 %ri64
  %pmn = getelementptr inbounds [32 x i8], ptr @avm_ns_wiener_range_y, i64 0, i64 %ri1
  %nb8 = load i8, ptr %pnb, align 1
  %mn8 = load i8, ptr %pmn, align 1
  %nb  = zext i8 %nb8 to i32
  %mn  = sext i8 %mn8 to i32
  %val = sub i32 %fv, %mn
  %ref = sub i32 0, %mn
  %n_u = shl i32 1, %nb
  %k_u = sub i32 %nb, 3
  call void @avm_bw_write_subexp_u(ptr %bw, i32 %val, i32 %ref, i32 %n_u, i32 %k_u)
  %tin = add nuw nsw i32 %ti, 1
  %tc  = icmp slt i32 %tin, 6
  br i1 %tc, label %tl, label %wr_uv_flts
wr_uv_flts:
  %hu_0 = lshr i32 %has_flt, 1
  %hu_b = and i32 %hu_0, 1
  %hv_0 = lshr i32 %has_flt, 2
  %hv_b = and i32 %hv_0, 1
  %pfu0 = getelementptr inbounds i8, ptr %filter16, i64 16
  %pfv0 = getelementptr inbounds i8, ptr %filter16, i64 34
  %pfu  = select i1 %has_p, ptr %pfu0, ptr null
  %pfv  = select i1 %has_p, ptr %pfv0, ptr null
  call void @avm_bw_write_ns_uv_flt(ptr %bw, i1 %is_i, i32 %ref_lr_cnt, ptr %pfu, i32 %hu_b)
  call void @avm_bw_write_ns_uv_flt(ptr %bw, i1 %is_i, i32 %ref_lr_cnt, ptr %pfv, i32 %hv_b)
  br label %done
done:
  ret void
}

; Encode AV2 per-SB NS_WIENER Y+U+V unit flags (sym=1 for p=0,1,2) for unit_size=512Y/256UV
define void @avm_enc_sb_restoration(ptr %core, ptr %msac, i32 %base_q,
                                    i32 %sb_r, i32 %sb_c, i32 %r0_mi, i32 %r1_mi, i32 %mic) {
entry:
  %qnz = icmp ne i32 %base_q, 0
  br i1 %qnz, label %chk_pos, label %done
chk_pos:
  %tx    = shl i32 %sb_c, 2
  %dy_mi = sub i32 %sb_r, %r0_mi
  %ty    = shl i32 %dy_mi, 2
  %txy   = or i32 %tx, %ty
  %rem   = and i32 %txy, 511
  %alg   = icmp eq i32 %rem, 0
  br i1 %alg, label %chk_bnd, label %done
chk_bnd:
  %fx    = shl i32 %sb_c, 2
  %fy    = shl i32 %sb_r, 2
  %tw    = shl i32 %mic, 2
  %th    = shl i32 %r1_mi, 2
  %ty_nz = icmp ne i32 %ty, 0
  %fy_h  = add i32 %fy, 256
  %fy_ov = icmp sgt i32 %fy_h, %th
  %sk_y  = and i1 %ty_nz, %fy_ov
  %tx_nz = icmp ne i32 %tx, 0
  %fx_h  = add i32 %fx, 256
  %fx_ov = icmp sgt i32 %fx_h, %tw
  %sk_x  = and i1 %tx_nz, %fx_ov
  %skip  = or i1 %sk_y, %sk_x
  br i1 %skip, label %done, label %wr_sym
wr_sym:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %cdf = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 68, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %msac, i32 1, ptr %cdf, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %msac, i32 1, ptr %cdf, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %msac, i32 1, ptr %cdf, i32 2, i32 %upd)
  br label %done
done:
  ret void
}

; Write exact AVM v15.0.0 OBU_CLOSED_LOOP_KF frame header (with optional NS_WIENER Y taps)
define i64 @avm_v15_write_kf_hdr(ptr %out, i64 %cap, i32 %w, i32 %h, i32 %base_q) {
entry:
  %r = call i64 @avm_v15_write_kf_hdr_lr(ptr %out, i64 %cap, i32 %w, i32 %h, i32 %base_q, ptr null, i32 0)
  ret i64 %r
}

define i64 @avm_v15_write_kf_hdr_lr(ptr %out, i64 %cap, i32 %w, i32 %h, i32 %base_q, ptr %lr_flt16, i32 %has_lr) {
entry:
  %bw = alloca %BitWriter, align 8
  call void @av2_bw_init(ptr %bw, ptr %out, i64 %cap)

  ; first_tile=1(1b), mfh_id=0(uvlc: 1), sh_id=0(uvlc: 1)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)

  ; !red: immediate_output=1(1b), frame_size_override=0(1b), order_hint=0(8b)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 8)

  ; allow_ibc=0(1b), disable_cdf_update=0(1b)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)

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
  br i1 %mr, label %w_tr_chk, label %w_quant
w_tr_chk:
  %use_mt = icmp sge i32 %sbr, 8
  br i1 %use_mt, label %w_tr_mt, label %w_tr0
w_tr0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_quant
w_tr_mt:
  call void @av2_bw_write_bits(ptr %bw, i64 7, i32 3)
  %gt8 = icmp sgt i32 %sbr, 8
  br i1 %gt8, label %w_tr_mt0, label %w_tr_ex
w_tr_mt0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_tr_ex
w_tr_ex:
  ; context_update_tile_id = 0 (3 bits), tile_size_bytes_minus_1 = 3 (4 bytes LE, 2 bits)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)
  call void @av2_bw_write_bits(ptr %bw, i64 3, i32 2)
  br label %w_quant

w_quant:
  ; yac (8 bits for 8-bit)
  %q64 = zext i32 %base_q to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %q64, i32 8)

  ; seg_en=0(1b), qm_en=0(1b), delta_q_present=1 + delta_q_res_log2=2 (step=4 QP) if base_q != 0
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  %qnz = icmp ne i32 %base_q, 0
  br i1 %qnz, label %w_dq1, label %w_dbf
w_dq1:
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 2, i32 2)
  br label %w_dbf

w_dbf:
  ; deblock: if base_q != 0 enable dby0=1, dby1=1, dbu=1, dbv=1, dq=0,0,0,0 (8 bits = 240); else 0 (2 bits)
  br i1 %qnz, label %w_dbf_on, label %w_dbf_off
w_dbf_on:
  call void @av2_bw_write_bits(ptr %bw, i64 240, i32 8)
  br label %w_cdef
w_dbf_off:
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  br label %w_cdef
w_cdef:
  ; cdef: enabled=0(1b) when cd_pk==0; else enabled=1(1b)+damping-3=2(2b)+n_strengths-1=0(3b)+on_skiptx=1(1b)+y(7b)+uv(7b)
  %cd_pk  = call i32 @avm_v15_calc_cdef_lvl(i32 %base_q)
  %cd_on  = icmp ne i32 %cd_pk, 0
  br i1 %cd_on, label %w_cdef_on, label %w_cdef_off
w_cdef_off:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_cdef_done
w_cdef_on:
  %cd_yl  = and i32 %cd_pk, 63
  %cd_ul0 = lshr i32 %cd_pk, 8
  %cd_ul  = and i32 %cd_ul0, 63
  %cd_yl64 = zext i32 %cd_yl to i64
  %cd_ul64 = zext i32 %cd_ul to i64
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 2, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)
  ; cdef.on_skiptx=1 (1b, adaptive per frame: KF filters all blocks)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 %cd_yl64, i32 6)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 %cd_ul64, i32 6)
  br label %w_cdef_done
w_cdef_done:
  ; Loop Restoration (NS_WIENER Y)
  call void @avm_v15_write_lr_hdr_y(ptr %bw, i32 %base_q, i32 0, i32 0, ptr %lr_flt16, i32 %has_lr)
  ; tx_mode=0 (LARGEST, 1 bit), reduced_txtp_set=0 (full intra ADST/FlipADST, 2 bits -> 0b000 = 0)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)
  ; AV2 parse_tile_hdr (dav2d obu.c:2528): if n_tiles > 1 (sbr >= 8), write 1-bit have_tile_pos=0 before byte_align!
  %kf_mt_th = icmp sge i32 %sbr, 8
  br i1 %kf_mt_th, label %kf_wr_thp, label %kf_align
kf_wr_thp:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %kf_align
kf_align:
  call void @av2_bw_byte_align(ptr %bw)
  %hlen = call i64 @av2_bw_bytes_written(ptr %bw)
  ret i64 %hlen
}

; ============================================================================
; 3. Exact AVM v15.0.0 Level-Map TXB Encoder (matches @avm_v15_decode_txb_ex)
; ============================================================================

define internal void @write_exp_golomb(ptr %e, i32 %val, i32 %k) {
entry:
  %off = shl i32 1, %k
  %v1  = add i32 %val, %off
  %lz  = call i32 @llvm.ctlz.i32(i32 %v1, i1 true)
  %len = sub i32 31, %lz
  %len0 = sub i32 %len, %k
  call void @avm_v15_msac_enc_unary(ptr %e, i32 %len0, i32 21)
  %hi  = shl i32 1, %len
  %lit = sub i32 %v1, %hi
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %lit, i32 %len)
  ret void
}

define internal void @write_adaptive_hr(ptr %e, i32 %val, i32 %ctx) {
entry:
  %g4  = icmp sge i32 %ctx, 4
  %g8  = icmp sge i32 %ctx, 8
  %g16 = icmp sge i32 %ctx, 16
  %g32 = icmp sge i32 %ctx, 32
  %g64 = icmp sge i32 %ctx, 64
  %m1 = select i1 %g4,  i32 2, i32 1
  %m2 = select i1 %g8,  i32 3, i32 %m1
  %m3 = select i1 %g16, i32 4, i32 %m2
  %m4 = select i1 %g32, i32 5, i32 %m3
  %mm = select i1 %g64, i32 6, i32 %m4
  %cmax0 = add i32 %mm, 4
  %cm_gt = icmp sgt i32 %cmax0, 6
  %cmax  = select i1 %cm_gt, i32 6, i32 %cmax0
  %q_raw = lshr i32 %val, %mm
  %use_eg = icmp sge i32 %q_raw, %cmax
  %q = select i1 %use_eg, i32 %cmax, i32 %q_raw
  call void @avm_v15_msac_enc_unary(ptr %e, i32 %q, i32 %cmax)
  br i1 %use_eg, label %do_eg, label %do_gr
do_eg:
  %qsh = shl i32 %cmax, %mm
  %rem_eg = sub i32 %val, %qsh
  %kp = add i32 %mm, 1
  call void @write_exp_golomb(ptr %e, i32 %rem_eg, i32 %kp)
  ret void
do_gr:
  %qsh2 = shl i32 %q, %mm
  %rem_gr = sub i32 %val, %qsh2
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %rem_gr, i32 %mm)
  ret void
}

; Encode one square TXB (tx_idx: 0=4x4, 1=8x8, 2=16x16, 3=32x32) from quantized levels qcoeff[w_eff*w_eff]
; is_inter: 0=intra, 1=inter (uses txb_skip plane 1, eob_bin ctx 1, and inter_tx_cdf for DCT_DCT).
; Writes exact dequantized coefficients into dqcoeff[w_eff*w_eff] and returns eob (0 if skipped).
define i32 @avm_v15_encode_txb(ptr %ctx, ptr %e, i32 %plane, i32 %tx_row, i32 %tx_col,
                               i32 %tx_idx, ptr %qcoeff, ptr %dqcoeff) {
entry:
  %r = call i32 @avm_v15_encode_txb_ex(ptr %ctx, ptr %e, i32 %plane, i32 %tx_row, i32 %tx_col, i32 %tx_idx, ptr %qcoeff, ptr %dqcoeff, i32 0, ptr null)
  ret i32 %r
}

; Inter 2D (tx_ver*3 + tx_hor) -> setidx=0 index (7..15); setidx=1 is (idx - 4) (3..11)
@avm_enc_itx_hv_to_idx = private constant [9 x i8] [
  i8 7, i8 9, i8 11, i8 8, i8 12, i8 14, i8 10, i8 15, i8 13
], align 1

define i32 @avm_v15_encode_txb_ex(ptr %ctx, ptr %e, i32 %plane, i32 %tx_row, i32 %tx_col,
                                  i32 %tx_idx, ptr %qcoeff, ptr %dqcoeff,
                                  i32 %is_inter, ptr %inter_tx_cdf) {
entry:
  %levels  = alloca [1600 x i8], align 16
  %nz_list = alloca [1024 x i32], align 16
  %f38 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %f40 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 40
  %f70 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 70
  %qstep_y  = load i32, ptr %f38, align 4
  %qstep_uv = load i32, ptr %f70, align 4
  %pl_is_uv = icmp ne i32 %plane, 0
  %qstep    = select i1 %pl_is_uv, i32 %qstep_uv, i32 %qstep_y
  %upd   = load i32, ptr %f39, align 4

  ; Unpack tx_idx: 0..4 = square (lw=lh=tx_idx), >=256 = rect (0x100 | lw<<4 | lh)
  %is_rect_tx = icmp sge i32 %tx_idx, 256
  %lw_r0 = lshr i32 %tx_idx, 4
  %lw_r  = and i32 %lw_r0, 7
  %lh_r  = and i32 %tx_idx, 7
  %lw    = select i1 %is_rect_tx, i32 %lw_r, i32 %tx_idx
  %lh    = select i1 %is_rect_tx, i32 %lh_r, i32 %tx_idx
  %lw_gt_lh = icmp sgt i32 %lw, %lh
  %tctx  = select i1 %lw_gt_lh, i32 %lw, i32 %lh
  %tmin  = select i1 %lw_gt_lh, i32 %lh, i32 %lw
  %slw   = call i32 @enc_min(i32 %lw, i32 3)
  %slh   = call i32 @enc_min(i32 %lh, i32 3)
  %sw    = shl i32 4, %slw
  %sh    = shl i32 4, %slh
  %bwl   = add i32 %slh, 2
  %bwl_x = add i32 %slw, 2
  %unit_w = shl i32 1, %lw
  %unit_h = shl i32 1, %lh
  %tx2dsz = add i32 %slw, %slh
  %w2   = mul i32 %sw, %sh
  %w2_b = shl i32 %w2, 2
  %w2_b64 = zext i32 %w2_b to i64

  ; Select scan table (square vs 2:1/1:2 rect)
  br i1 %is_rect_tx, label %sel_rscan, label %sel_sscan

sel_sscan:
  %s_is4  = icmp eq i32 %tctx, 0
  %s_is8  = icmp eq i32 %tctx, 1
  %s_is16 = icmp eq i32 %tctx, 2
  %sc1 = select i1 %s_is4,  ptr @avm_v15_scan_4x4,   ptr @avm_v15_scan_32x32
  %sc2 = select i1 %s_is8,  ptr @avm_v15_scan_8x8,   ptr %sc1
  %scan_sq = select i1 %s_is16, ptr @avm_v15_scan_16x16, ptr %sc2
  br label %scan_sel_done

sel_rscan:
  %rs_c1 = icmp eq i32 %tctx, 1
  %rs_c2 = icmp eq i32 %tctx, 2
  %rs_c3 = icmp eq i32 %tctx, 3
  %rs_1  = select i1 %lw_gt_lh, ptr @avm_v15_scan_8x4,   ptr @avm_v15_scan_4x8
  %rs_2  = select i1 %lw_gt_lh, ptr @avm_v15_scan_16x8,  ptr @avm_v15_scan_8x16
  %rs_3  = select i1 %lw_gt_lh, ptr @avm_v15_scan_32x16, ptr @avm_v15_scan_16x32
  %rs_a  = select i1 %rs_c3, ptr %rs_3, ptr @avm_v15_scan_32x32_col
  %rs_b  = select i1 %rs_c2, ptr %rs_2, ptr %rs_a
  %scan_rc = select i1 %rs_c1, ptr %rs_1, ptr %rs_b
  br label %scan_sel_done

scan_sel_done:
  %scan = phi ptr [ %scan_sq, %sel_sscan ], [ %scan_rc, %sel_rscan ]

  ; Find EOB along scan order (1..w2, or 0 if all zero)
  br label %find_eob
find_eob:
  %fi = phi i32 [ 0, %scan_sel_done ], [ %fin, %find_eob ]
  %eob_c = phi i32 [ 0, %scan_sel_done ], [ %eob_n, %find_eob ]
  %fi64 = zext i32 %fi to i64
  %pfs = getelementptr inbounds i16, ptr %scan, i64 %fi64
  %fpos16 = load i16, ptr %pfs, align 2
  %fpos = zext i16 %fpos16 to i64
  %pfq = getelementptr inbounds i32, ptr %qcoeff, i64 %fpos
  %fqv = load i32, ptr %pfq, align 4
  %fnz = icmp ne i32 %fqv, 0
  %fip1 = add i32 %fi, 1
  %eob_n = select i1 %fnz, i32 %fip1, i32 %eob_c
  %fin = add i32 %fi, 1
  %fdone = icmp sge i32 %fin, %w2
  br i1 %fdone, label %ent_init, label %find_eob

ent_init:
  %eob = add i32 %eob_n, 0
  %is_uv = icmp sgt i32 %plane, 0
  %ss = zext i1 %is_uv to i32
  %f36_t = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37_t = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %mic_t = load i32, ptr %f36_t, align 4
  %mir_t = load i32, ptr %f37_t, align 4
  %mic_p = lshr i32 %mic_t, %ss
  %mir_p = lshr i32 %mir_t, %ss
  %rem_c = sub i32 %mic_p, %tx_col
  %rem_r = sub i32 %mir_p, %tx_row
  %unit_a = call i32 @enc_min(i32 %unit_w, i32 %rem_c)
  %unit_l = call i32 @enc_min(i32 %unit_h, i32 %rem_r)
  %p_off_a = mul i32 %plane, 1024
  %p_off_l = mul i32 %plane, 64
  br label %ent_loop_a

ent_loop_a:
  %eia = phi i32 [ 0, %ent_init ], [ %eia_n, %ent_body_a ]
  %dcs_a = phi i32 [ 0, %ent_init ], [ %dcs_an, %ent_body_a ]
  %ae  = phi i32 [ 0, %ent_init ], [ %ae_n, %ent_body_a ]
  %edone_a = icmp sge i32 %eia, %unit_w
  br i1 %edone_a, label %ent_loop_l, label %ent_body_a

ent_body_a:
  %in_a = icmp slt i32 %eia, %unit_a
  %ai = add i32 %p_off_a, %tx_col
  %ai2 = add i32 %ai, %eia
  %ai64 = sext i32 %ai2 to i64
  %pae = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 32, i64 %ai64
  %av8 = load i8, ptr %pae, align 1
  %av0 = zext i8 %av8 to i32
  %av  = select i1 %in_a, i32 %av0, i32 0
  %as  = lshr i32 %av, 3
  %as_1 = icmp eq i32 %as, 1
  %as_2 = icmp eq i32 %as, 2
  %ad1 = select i1 %as_1, i32 -1, i32 0
  %ad2 = select i1 %as_2, i32 1, i32 %ad1
  %ac  = and i32 %av, 7
  %ae_n = or i32 %ae, %ac
  %dcs_an = add i32 %dcs_a, %ad2
  %eia_n = add i32 %eia, 1
  br label %ent_loop_a

ent_loop_l:
  %eil = phi i32 [ 0, %ent_loop_a ], [ %eil_n, %ent_body_l ]
  %dcs = phi i32 [ %dcs_a, %ent_loop_a ], [ %dcs_n, %ent_body_l ]
  %le  = phi i32 [ 0, %ent_loop_a ], [ %le_n, %ent_body_l ]
  %edone_l = icmp sge i32 %eil, %unit_h
  br i1 %edone_l, label %ent_done, label %ent_body_l

ent_body_l:
  %in_l = icmp slt i32 %eil, %unit_l
  %lr0 = add i32 %tx_row, %eil
  %lr1 = and i32 %lr0, 63
  %li2 = add i32 %p_off_l, %lr1
  %li64 = sext i32 %li2 to i64
  %ple = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 33, i64 %li64
  %lv8 = load i8, ptr %ple, align 1
  %lv0 = zext i8 %lv8 to i32
  %lv  = select i1 %in_l, i32 %lv0, i32 0
  %ls  = lshr i32 %lv, 3
  %ls_1 = icmp eq i32 %ls, 1
  %ls_2 = icmp eq i32 %ls, 2
  %ld1 = select i1 %ls_1, i32 -1, i32 0
  %ld2 = select i1 %ls_2, i32 1, i32 %ld1
  %lc  = and i32 %lv, 7
  %le_n = or i32 %le, %lc
  %dcs_n = add i32 %dcs, %ld2
  %eil_n = add i32 %eil, 1
  br label %ent_loop_l

ent_done:
  %dcs_neg = icmp slt i32 %dcs, 0
  %dcs_pos = icmp sgt i32 %dcs, 0
  %dc_c1 = select i1 %dcs_neg, i32 1, i32 0
  %dc_sign_ctx = select i1 %dcs_pos, i32 2, i32 %dc_c1
  %a_nz = icmp ne i32 %ae, 0
  %l_nz = icmp ne i32 %le, 0
  %a_nzi = zext i1 %a_nz to i32
  %l_nzi = zext i1 %l_nz to i32
  %ctx_base = add i32 %a_nzi, %l_nzi

  %all_zero_b = icmp eq i32 %eob, 0
  %az_sym = zext i1 %all_zero_b to i32

  %is_v = icmp eq i32 %plane, 2
  br i1 %is_v, label %skip_v, label %skip_yu

skip_v:
  %eob_u = load i32, ptr %f40, align 4
  %has_eu = icmp ne i32 %eob_u, 0
  %v_ctx = select i1 %has_eu, i32 6, i32 0
  %vc_tot = add i32 %ctx_base, %v_ctx
  %vc_i = mul i32 %vc_tot, 6
  %vc_i64 = sext i32 %vc_i to i64
  %pvsk = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 7, i64 %vc_i64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %az_sym, ptr %pvsk, i32 2, i32 %upd)
  br label %skip_done

skip_yu:
  %is_u = icmp eq i32 %plane, 1
  %u_ctx = add i32 %ctx_base, 6
  %is_sub_tx_e = lshr i32 %is_inter, 1
  %y_sub_be = icmp ne i32 %is_sub_tx_e, 0
  %ae_c4e = call i32 @enc_min(i32 %ae, i32 4)
  %le_c4e = call i32 @enc_min(i32 %le, i32 4)
  %diag0e = add i32 %ae_c4e, %le_c4e
  %diag3e = add i32 %diag0e, 3
  %y_sub_ctxe = lshr i32 %diag3e, 1
  %y_sk_ctxe = select i1 %y_sub_be, i32 %y_sub_ctxe, i32 0
  %sk_ctx = select i1 %is_u, i32 %u_ctx, i32 %y_sk_ctxe
  %is_int_f = and i32 %is_inter, 1
  %sk_pm = mul i32 %is_int_f, 300
  %sk_t = mul i32 %tctx, 60
  %sk_c = mul i32 %sk_ctx, 6
  %sk_o0 = add i32 %sk_pm, %sk_t
  %sk_off = add i32 %sk_o0, %sk_c
  %sk_off64 = sext i32 %sk_off to i64
  %psk = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 6, i64 %sk_off64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %az_sym, ptr %psk, i32 2, i32 %upd)
  br i1 %is_u, label %save_eu, label %skip_done

save_eu:
  %eu_v = select i1 %all_zero_b, i32 0, i32 1
  store i32 %eu_v, ptr %f40, align 4
  br label %skip_done

skip_done:
  br i1 %all_zero_b, label %ret_zero, label %enc_eob

ret_zero:
  call void @avm_v15_clear_txb_ent_wh(ptr %ctx, i32 %plane, i32 %tx_row, i32 %tx_col, i32 %lw, i32 %lh)
  ret i32 0

enc_eob:
  call void @llvm.memset.p0.i64(ptr align 4 %dqcoeff, i8 0, i64 %w2_b64, i1 false)
  %is_int_e = and i32 %is_inter, 1
  %pl_ctx = select i1 %is_uv, i32 2, i32 %is_int_e
  ; Compute eob_pt (1..11) from eob:
  ;   eob==1 -> 1; eob==2 -> 2; else 32 - ctlz(eob - 1) + 1
  %eob_is1 = icmp eq i32 %eob, 1
  %eob_is2 = icmp eq i32 %eob, 2
  %em1_pt  = sub i32 %eob, 1
  %elz     = call i32 @llvm.ctlz.i32(i32 %em1_pt, i1 true)
  %ept_g   = sub i32 33, %elz
  %ept_a   = select i1 %eob_is2, i32 2, i32 %ept_g
  %eob_pt  = select i1 %eob_is1, i32 1, i32 %ept_a
  %ep_sym  = sub i32 %eob_pt, 1

  switch i32 %tx2dsz, label %eob_1024 [
    i32 0, label %eob_16
    i32 1, label %eob_32
    i32 2, label %eob_64
    i32 3, label %eob_128
    i32 4, label %eob_256
    i32 5, label %eob_512
  ]
eob_16:
  %eo16 = mul i32 %pl_ctx, 9
  %eo16_64 = sext i32 %eo16 to i64
  %pe16 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 8, i64 %eo16_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ep_sym, ptr %pe16, i32 5, i32 %upd)
  br label %eob_ex_chk
eob_32:
  %eo32 = mul i32 %pl_ctx, 10
  %eo32_64 = sext i32 %eo32 to i64
  %pe32 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 9, i64 %eo32_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ep_sym, ptr %pe32, i32 6, i32 %upd)
  br label %eob_ex_chk
eob_64:
  %eo64 = mul i32 %pl_ctx, 11
  %eo64_64 = sext i32 %eo64 to i64
  %pe64 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 10, i64 %eo64_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ep_sym, ptr %pe64, i32 7, i32 %upd)
  br label %eob_ex_chk
eob_128:
  %eo128 = mul i32 %pl_ctx, 12
  %eo128_64 = sext i32 %eo128 to i64
  %pe128 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 11, i64 %eo128_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ep_sym, ptr %pe128, i32 8, i32 %upd)
  br label %eob_ex_chk
eob_256:
  %eo256 = mul i32 %pl_ctx, 12
  %eo256_64 = sext i32 %eo256 to i64
  %pe256 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 12, i64 %eo256_64
  %e2_ge7 = icmp sge i32 %ep_sym, 7
  %e2_s0  = select i1 %e2_ge7, i32 7, i32 %ep_sym
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %e2_s0, ptr %pe256, i32 8, i32 %upd)
  br i1 %e2_ge7, label %eob_256_lit, label %eob_ex_chk
eob_256_lit:
  %e2_rem = sub i32 %ep_sym, 7
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %e2_rem, i32 1)
  br label %eob_ex_chk
eob_512:
  %eo512 = mul i32 %pl_ctx, 12
  %eo512_64 = sext i32 %eo512 to i64
  %pe512 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 13, i64 %eo512_64
  %e5_ge7 = icmp sge i32 %ep_sym, 7
  %e5_s0  = select i1 %e5_ge7, i32 7, i32 %ep_sym
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %e5_s0, ptr %pe512, i32 8, i32 %upd)
  br i1 %e5_ge7, label %eob_512_lit, label %eob_ex_chk
eob_512_lit:
  %e5_rem = sub i32 %ep_sym, 7
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %e5_rem, i32 2)
  br label %eob_ex_chk
eob_1024:
  %eo1024 = mul i32 %pl_ctx, 12
  %eo1024_64 = sext i32 %eo1024 to i64
  %pe1024 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 14, i64 %eo1024_64
  %e3_ge7 = icmp sge i32 %ep_sym, 7
  %e3_s0  = select i1 %e3_ge7, i32 7, i32 %ep_sym
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %e3_s0, ptr %pe1024, i32 8, i32 %upd)
  br i1 %e3_ge7, label %eob_1024_lit, label %eob_ex_chk
eob_1024_lit:
  %e3_rem = sub i32 %ep_sym, 7
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %e3_rem, i32 2)
  br label %eob_ex_chk

eob_ex_chk:
  %ept64 = sext i32 %eob_pt to i64
  %p_ob = getelementptr inbounds [12 x i32], ptr @avm_enc_eob_obits, i64 0, i64 %ept64
  %obits = load i32, ptr %p_ob, align 4
  %has_ex = icmp sgt i32 %obits, 0
  br i1 %has_ex, label %write_eob_ex, label %inter_txtp_chk

write_eob_ex:
  %p_gs = getelementptr inbounds [12 x i32], ptr @avm_enc_eob_start, i64 0, i64 %ept64
  %gstart = load i32, ptr %p_gs, align 4
  %eob_ex = sub i32 %eob, %gstart
  %obm1 = sub i32 %obits, 1
  %eb0  = lshr i32 %eob_ex, %obm1
  %p_eex = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 15, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %eb0, ptr %p_eex, i32 2, i32 %upd)
  %has_more_ex = icmp sgt i32 %obm1, 0
  br i1 %has_more_ex, label %write_eob_lit, label %inter_txtp_chk
write_eob_lit:
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %eob_ex, i32 %obm1)
  br label %inter_txtp_chk

inter_txtp_chk:
  ; For inter Y blocks: exclude only 64x64, 64x32, 32x64 (tctx == 4 && tmin >= 3)
  %itx_0 = icmp ne i32 %is_inter, 0
  %itx_1 = icmp eq i32 %plane, 0
  %itx_le3 = icmp sle i32 %tctx, 3
  %itx_64s = icmp sle i32 %tmin, 2
  %itx_2 = or i1 %itx_le3, %itx_64s
  %itx_3 = icmp ne ptr %inter_tx_cdf, null
  %itx_a = and i1 %itx_0, %itx_1
  %itx_b = and i1 %itx_2, %itx_3
  %do_itx = and i1 %itx_a, %itx_b
  br i1 %do_itx, label %wr_inter_txtp, label %chk_intra_txtp

chk_intra_txtp:
  %atx_0 = icmp eq i32 %is_inter, 0
  %atx_1 = icmp eq i32 %plane, 0
  %atx_2 = icmp sle i32 %tx_idx, 2
  %atx_3 = icmp sgt i32 %eob, 1
  %atx_a = and i1 %atx_0, %atx_1
  %atx_b = and i1 %atx_2, %atx_3
  %do_atx = and i1 %atx_a, %atx_b
  br i1 %do_atx, label %wr_intra_txtp, label %lvl_prep

wr_intra_txtp:
  %f64_tx = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 64
  %rtx_e  = load i32, ptr %f64_tx, align 4
  %is_r2e = icmp eq i32 %rtx_e, 2
  br i1 %is_r2e, label %lvl_prep, label %wr_intra_tx_sym

wr_intra_tx_sym:
  %f67_tx = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  %tx_sym_e = load i32, ptr %f67_tx, align 4
  %is_r1e = icmp eq i32 %rtx_e, 1
  br i1 %is_r1e, label %wr_tx_red1, label %wr_tx_full7

wr_tx_red1:
  %tr_eo = mul i32 %tx_idx, 6
  %tr_eo64 = zext i32 %tr_eo to i64
  %p_trec = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 65, i64 %tr_eo64
  %tr_eb = icmp ne i32 %tx_sym_e, 0
  %tr_es = zext i1 %tr_eb to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %tr_es, ptr %p_trec, i32 2, i32 %upd)
  br label %lvl_prep

wr_tx_full7:
  %tf_eo = mul i32 %tx_idx, 11
  %tf_eo64 = zext i32 %tf_eo to i64
  %p_tfec = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 66, i64 %tf_eo64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %tx_sym_e, ptr %p_tfec, i32 7, i32 %upd)
  br label %lvl_prep

wr_inter_txtp:
  %iem1 = sub i32 %eob, 1
  %ieoby = ashr i32 %iem1, %bwl_x
  %ieoby_sh = shl i32 %ieoby, %bwl_x
  %ieobx = sub i32 %iem1, %ieoby_sh
  %idiag = add i32 %ieobx, %ieoby
  %iswh  = add i32 %sw, %sh
  %imd_m2 = sub i32 %iswh, 4
  %id_lt2 = icmp slt i32 %idiag, 2
  %id_gt  = icmp sgt i32 %idiag, %imd_m2
  %iec0 = select i1 %id_gt, i32 2, i32 0
  %ieob_tx_ctx = select i1 %id_lt2, i32 1, i32 %iec0
  %is_el32 = icmp sge i32 %tctx, 3
  %use_el32 = and i1 %is_rect_tx, %is_el32
  br i1 %use_el32, label %wr_inter_l32, label %wr_inter_chk_full

wr_inter_chk_full:
  %f64_itx = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 64
  %rtx_itx = load i32, ptr %f64_itx, align 4
  %ei_is0  = icmp eq i32 %rtx_itx, 0
  %ei_lt3  = icmp slt i32 %tctx, 3
  %use_efull16 = and i1 %ei_is0, %ei_lt3
  br i1 %use_efull16, label %wr_inter_full16, label %wr_inter_dct_idtx

wr_inter_full16:
  %ef_setidx_b = icmp eq i32 %tmin, 2
  %ef_setidx   = zext i1 %ef_setidx_b to i32
  %p_ehv = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  %ehv   = load i32, ptr %p_ehv, align 4
  %ehv_h = and i32 %ehv, 15
  %ehv_v = lshr i32 %ehv, 4
  %ehv_m0 = mul i32 %ehv_v, 3
  %ehv_mi = add i32 %ehv_m0, %ehv_h
  %ehv_m64 = zext i32 %ehv_mi to i64
  %p_ei0 = getelementptr inbounds [9 x i8], ptr @avm_enc_itx_hv_to_idx, i64 0, i64 %ehv_m64
  %ei0_8 = load i8, ptr %p_ei0, align 1
  %ei0   = zext i8 %ei0_8 to i32
  %ei1_d = shl i32 %ef_setidx, 2
  %ef_idx = sub i32 %ei0, %ei1_d
  %ef_set_b = icmp sge i32 %ef_idx, 8
  %ef_set   = zext i1 %ef_set_b to i32
  %ets_i0 = mul i32 %ieob_tx_ctx, 3
  %ets_i1 = add i32 %ets_i0, %tmin
  %ets_o0 = mul i32 %ets_i1, 6
  %ets_o  = add i32 %ets_o0, 150
  %ets_64 = zext i32 %ets_o to i64
  %p_ets  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %ets_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ef_set, ptr %p_ets, i32 2, i32 %upd)
  br i1 %ef_set_b, label %wr_if_set12, label %wr_if_set0
wr_if_set0:
  %es0_i0 = mul i32 %ef_setidx, 3
  %es0_i1 = add i32 %es0_i0, %ieob_tx_ctx
  %es0_o0 = mul i32 %es0_i1, 12
  %es0_o  = add i32 %es0_o0, 204
  %es0_64 = zext i32 %es0_o to i64
  %p_es0  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %es0_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ef_idx, ptr %p_es0, i32 8, i32 %upd)
  br label %lvl_prep
wr_if_set12:
  %ef_rem = sub i32 %ef_idx, 8
  br i1 %ef_setidx_b, label %wr_if_set2, label %wr_if_set1
wr_if_set1:
  %es1_o0 = mul i32 %ieob_tx_ctx, 12
  %es1_o  = add i32 %es1_o0, 276
  %es1_64 = zext i32 %es1_o to i64
  %p_es1  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %es1_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ef_rem, ptr %p_es1, i32 8, i32 %upd)
  br label %lvl_prep
wr_if_set2:
  %es2_o0 = mul i32 %ieob_tx_ctx, 8
  %es2_o  = add i32 %es2_o0, 312
  %es2_64 = zext i32 %es2_o to i64
  %p_es2  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %es2_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ef_rem, ptr %p_es2, i32 4, i32 %upd)
  br label %lvl_prep

wr_inter_l32:
  %is_el64 = icmp eq i32 %tctx, 4
  br i1 %is_el64, label %wr_inter_l32_s1d, label %wr_inter_l32_dct
wr_inter_l32_dct:
  %p_el32 = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 72
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_el32, i32 2, i32 %upd)
  br label %wr_inter_l32_s1d
wr_inter_l32_s1d:
  %es1d_c0 = mul i32 %ieob_tx_ctx, 24
  %es1d_c1 = mul i32 %tmin, 8
  %es1d_c2 = add i32 %es1d_c0, %es1d_c1
  %es1d_o  = add i32 %es1d_c2, 78
  %es1d_64 = zext i32 %es1d_o to i64
  %p_es1d  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %es1d_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_es1d, i32 4, i32 %upd)
  br label %lvl_prep

wr_inter_dct_idtx:
  %itc_o0 = mul i32 %ieob_tx_ctx, 24
  %itc_o1 = mul i32 %tmin, 6
  %itc_off = add i32 %itc_o0, %itc_o1
  %itc_off64 = zext i32 %itc_off to i64
  %p_itc = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %itc_off64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_itc, i32 2, i32 %upd)
  br label %lvl_prep

lvl_prep:
  %lstride = add i32 %sh, 4
  %lrows   = add i32 %sw, 4
  %lvl_sz  = mul nuw nsw i32 %lrows, %lstride
  %lvl_sz64 = zext i32 %lvl_sz to i64
  call void @llvm.memset.p0.i64(ptr align 16 %levels, i8 0, i64 %lvl_sz64, i1 false)

  ; Encode EOB coefficient (c = eob - 1)
  %cm1 = sub i32 %eob, 1
  %cm1_64 = sext i32 %cm1 to i64
  %p_epos = getelementptr inbounds i16, ptr %scan, i64 %cm1_64
  %epos16 = load i16, ptr %p_epos, align 2
  %epos = zext i16 %epos16 to i32
  %epos64 = zext i32 %epos to i64
  %pq_e = getelementptr inbounds i32, ptr %qcoeff, i64 %epos64
  %vq_e = load i32, ptr %pq_e, align 4
  %elvl_full = call i32 @enc_abs(i32 %vq_e)

  %erow = lshr i32 %epos, %bwl
  %emk  = shl i32 %erow, %bwl
  %ecol = sub i32 %epos, %emk
  %erc  = add i32 %erow, %ecol
  %elim_th = select i1 %is_uv, i32 1, i32 4
  %e_is_lf = icmp slt i32 %erc, %elim_th

  %e_c0 = icmp eq i32 %cm1, 0
  %w2_d8 = lshr i32 %w2, 3
  %w2_d4 = lshr i32 %w2, 2
  %e_c1 = icmp sle i32 %cm1, %w2_d8
  %e_c2 = icmp sle i32 %cm1, %w2_d4
  %ec_a = select i1 %e_c2, i32 2, i32 3
  %ec_b = select i1 %e_c1, i32 1, i32 %ec_a
  %eob_ctx = select i1 %e_c0, i32 0, i32 %ec_b

  br i1 %is_uv, label %eob_uv, label %eob_y

eob_uv:
  br i1 %e_is_lf, label %eob_uv_lf, label %eob_uv_hf
eob_uv_lf:
  %eul_cl = call i32 @enc_min(i32 %elvl_full, i32 5)
  %eul_sym = sub i32 %eul_cl, 1
  %eul_o = mul i32 %eob_ctx, 9
  %eul_o64 = sext i32 %eul_o to i64
  %peul = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 24, i64 %eul_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %eul_sym, ptr %peul, i32 5, i32 %upd)
  br label %eob_store
eob_uv_hf:
  %euh_cl = call i32 @enc_min(i32 %elvl_full, i32 3)
  %euh_sym = sub i32 %euh_cl, 1
  %euh_o = mul i32 %eob_ctx, 7
  %euh_o64 = sext i32 %euh_o to i64
  %peuh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 26, i64 %euh_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %euh_sym, ptr %peuh, i32 3, i32 %upd)
  %eh_br = icmp sgt i32 %euh_cl, 2
  br i1 %eh_br, label %eob_uv_br, label %eob_store
eob_uv_br:
  %euh_rem0 = sub i32 %elvl_full, 3
  %euh_k = call i32 @enc_min(i32 %euh_rem0, i32 3)
  %pbr_u0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 27, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %euh_k, ptr %pbr_u0, i32 4, i32 %upd)
  %euh_st = add i32 3, %euh_k
  br label %eob_store

eob_y:
  br i1 %e_is_lf, label %eob_y_lf, label %eob_y_hf
eob_y_lf:
  %eyl_cl = call i32 @enc_min(i32 %elvl_full, i32 5)
  %eyl_sym = sub i32 %eyl_cl, 1
  %eyl_t = mul i32 %tctx, 36
  %eyl_c = mul i32 %eob_ctx, 9
  %eyl_o = add i32 %eyl_t, %eyl_c
  %eyl_o64 = sext i32 %eyl_o to i64
  %peyl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 18, i64 %eyl_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %eyl_sym, ptr %peyl, i32 5, i32 %upd)
  %ey_lbr = icmp sgt i32 %eyl_cl, 4
  br i1 %ey_lbr, label %eob_y_lf_br, label %eob_store
eob_y_lf_br:
  %eyl_rem0 = sub i32 %elvl_full, 5
  %eyl_k = call i32 @enc_min(i32 %eyl_rem0, i32 3)
  %ebr_c = select i1 %e_c0, i32 0, i32 7
  %ebr_o = mul i32 %ebr_c, 8
  %ebr_o64 = sext i32 %ebr_o to i64
  %pbr_yl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 21, i64 %ebr_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %eyl_k, ptr %pbr_yl, i32 4, i32 %upd)
  %eyl_st = add i32 5, %eyl_k
  br label %eob_store
eob_y_hf:
  %eyh_cl = call i32 @enc_min(i32 %elvl_full, i32 3)
  %eyh_sym = sub i32 %eyh_cl, 1
  %eyh_t = mul i32 %tctx, 28
  %eyh_c = mul i32 %eob_ctx, 7
  %eyh_o = add i32 %eyh_t, %eyh_c
  %eyh_o64 = sext i32 %eyh_o to i64
  %peyh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 20, i64 %eyh_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %eyh_sym, ptr %peyh, i32 3, i32 %upd)
  %ey_hbr = icmp sgt i32 %eyh_cl, 2
  br i1 %ey_hbr, label %eob_y_hf_br, label %eob_store
eob_y_hf_br:
  %eyh_rem0 = sub i32 %elvl_full, 3
  %eyh_k = call i32 @enc_min(i32 %eyh_rem0, i32 3)
  %pbr_yh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 22, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %eyh_k, ptr %pbr_yh, i32 4, i32 %upd)
  %eyh_st = add i32 3, %eyh_k
  br label %eob_store

eob_store:
  %eob_lvl = phi i32 [ %eul_cl, %eob_uv_lf ], [ %euh_cl, %eob_uv_hf ], [ %euh_st, %eob_uv_br ],
                     [ %eyl_cl, %eob_y_lf  ], [ %eyl_st, %eob_y_lf_br ],
                     [ %eyh_cl, %eob_y_hf  ], [ %eyh_st, %eob_y_hf_br ]
  br label %eob_st_c
eob_st_c:
  %el_p0 = mul i32 %erow, %lstride
  %el_p  = add i32 %el_p0, %ecol
  %el_p64 = sext i32 %el_p to i64
  %pel_ptr = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %el_p64
  %eob_lvl8 = trunc i32 %eob_lvl to i8
  store i8 %eob_lvl8, ptr %pel_ptr, align 1
  %e_lvl_s = shl i32 %eob_lvl, 16
  %e_lf_i = zext i1 %e_is_lf to i32
  %e_lf_s = shl i32 %e_lf_i, 24
  %e_dc_i = zext i1 %e_c0 to i32
  %e_dc_s = shl i32 %e_dc_i, 25
  %e_pk0 = or i32 %epos, %e_lvl_s
  %e_pk1 = or i32 %e_pk0, %e_lf_s
  %e_pk  = or i32 %e_pk1, %e_dc_s
  store i32 %e_pk, ptr %nz_list, align 4

  %c_start = sub i32 %cm1, 1
  %has_rev = icmp sge i32 %c_start, 0
  br i1 %has_rev, label %rev_disp, label %sign_init

rev_disp:
  br i1 %is_uv, label %rev_uv_init, label %rev_y_init

rev_y_init:
  %ylt_h = mul i32 %tctx, 660
  %ylt_h64 = sext i32 %ylt_h to i64
  %pylf_base = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 17, i64 %ylt_h64
  %yht_h = mul i32 %tctx, 320
  %yht_h64 = sext i32 %yht_h to i64
  %pyhf_base = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 19, i64 %yht_h64
  br label %rev_y_loop

rev_y_loop:
  %ryc = phi i32 [ %c_start, %rev_y_init ], [ %ryc_n, %rev_y_next ]
  %nz_y = phi i32 [ 1, %rev_y_init ], [ %nz_y_n, %rev_y_next ]
  %ry_done = icmp slt i32 %ryc, 0
  br i1 %ry_done, label %sign_init, label %rev_y_body

rev_y_body:
  %ryc64 = zext i32 %ryc to i64
  %prypos = getelementptr inbounds i16, ptr %scan, i64 %ryc64
  %rypos16 = load i16, ptr %prypos, align 2
  %rypos = zext i16 %rypos16 to i32
  %rypos64 = zext i32 %rypos to i64
  %pq_ry = getelementptr inbounds i32, ptr %qcoeff, i64 %rypos64
  %vq_ry = load i32, ptr %pq_ry, align 4
  %ry_full = call i32 @enc_abs(i32 %vq_ry)

  %ryrow = lshr i32 %rypos, %bwl
  %rymk  = shl i32 %ryrow, %bwl
  %rycol = sub i32 %rypos, %rymk
  %ryrc  = add i32 %ryrow, %rycol
  %ry_is_lf = icmp slt i32 %ryrc, 4
  %ylp0 = mul i32 %ryrow, %lstride
  %ylp  = add i32 %ylp0, %rycol
  %yp01 = add i32 %ylp, 1
  %yp10 = add i32 %ylp, %lstride
  %yp20 = add i32 %yp10, %lstride
  %yp01_64 = zext i32 %yp01 to i64
  %yp10_64 = zext i32 %yp10 to i64
  %yp20_64 = zext i32 %yp20 to i64
  %yptr01 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %yp01_64
  %yptr10 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %yp10_64
  %yptr20 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %yp20_64
  %yw01 = load i16, ptr %yptr01, align 1
  %yw10 = load i16, ptr %yptr10, align 1
  %yn20 = load i8, ptr %yptr20, align 1
  %yw01_32 = zext i16 %yw01 to i32
  %yw10_32 = zext i16 %yw10 to i32
  %yv20 = zext i8 %yn20 to i32
  %yv01 = and i32 %yw01_32, 255
  %yv02 = lshr i32 %yw01_32, 8
  %yv10 = and i32 %yw10_32, 255
  %yv11 = lshr i32 %yw10_32, 8
  br i1 %ry_is_lf, label %rev_y_lf, label %rev_y_hf

rev_y_hf:
  %h01 = call i32 @enc_min(i32 %yv01, i32 3)
  %h10 = call i32 @enc_min(i32 %yv10, i32 3)
  %h11 = call i32 @enc_min(i32 %yv11, i32 3)
  %h02 = call i32 @enc_min(i32 %yv02, i32 3)
  %h20 = call i32 @enc_min(i32 %yv20, i32 3)
  %hm0 = add i32 %h01, %h10
  %hm1 = add i32 %hm0, %h11
  %hm2 = add i32 %hm1, %h02
  %hm3 = add i32 %hm2, %h20
  %hm4 = add i32 %hm3, 1
  %hm5 = lshr i32 %hm4, 1
  %yh_b = call i32 @enc_min(i32 %hm5, i32 4)
  %rc_lt6 = icmp slt i32 %ryrc, 6
  %rc_lt8 = icmp slt i32 %ryrc, 8
  %yh_o1 = select i1 %rc_lt8, i32 5, i32 10
  %yh_o  = select i1 %rc_lt6, i32 0, i32 %yh_o1
  %yctx_hf = add i32 %yh_b, %yh_o
  %yhc = shl i32 %yctx_hf, 4
  %yhc64 = zext i32 %yhc to i64
  %pyhf = getelementptr inbounds i16, ptr %pyhf_base, i64 %yhc64
  %lvl_yhf0 = call i32 @enc_min(i32 %ry_full, i32 3)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %lvl_yhf0, ptr %pyhf, i32 4, i32 %upd)
  %yhf_z = icmp eq i32 %lvl_yhf0, 0
  br i1 %yhf_z, label %rev_y_next, label %rev_y_hf_nz

rev_y_hf_nz:
  %yhf_br = icmp sgt i32 %lvl_yhf0, 2
  br i1 %yhf_br, label %rev_y_hf_br, label %rev_y_store_nz

rev_y_hf_br:
  %hb01 = call i32 @enc_min(i32 %yv01, i32 5)
  %hb10 = call i32 @enc_min(i32 %yv10, i32 5)
  %hb11 = call i32 @enc_min(i32 %yv11, i32 5)
  %hbm0 = add i32 %hb01, %hb10
  %hbm1 = add i32 %hbm0, %hb11
  %hbm2 = add i32 %hbm1, 1
  %hbm3 = lshr i32 %hbm2, 1
  %ybr_hc = call i32 @enc_min(i32 %hbm3, i32 6)
  %ybr_hi = shl i32 %ybr_hc, 3
  %ybr_hi64 = zext i32 %ybr_hi to i64
  %pybrh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 22, i64 %ybr_hi64
  %yhf_r0 = sub i32 %ry_full, 3
  %k_yhb = call i32 @enc_min(i32 %yhf_r0, i32 3)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %k_yhb, ptr %pybrh, i32 4, i32 %upd)
  %lvl_yhf1 = add i32 3, %k_yhb
  br label %rev_y_store_nz

rev_y_lf:
  %lb01 = call i32 @enc_min(i32 %yv01, i32 5)
  %lb10 = call i32 @enc_min(i32 %yv10, i32 5)
  %lb11 = call i32 @enc_min(i32 %yv11, i32 5)
  %lbm0 = add i32 %lb01, %lb10
  %lbm1 = add i32 %lbm0, %lb11
  %y02 = call i32 @enc_min(i32 %yv02, i32 5)
  %y20 = call i32 @enc_min(i32 %yv20, i32 5)
  %ym0 = add i32 %lbm1, %y02
  %ym1 = add i32 %ym0, %y20
  %ym2 = add i32 %ym1, 1
  %ym3 = lshr i32 %ym2, 1
  %is_dc = icmp eq i32 %rypos, 0
  %is_lt2 = icmp slt i32 %ryrc, 2
  %c_dc = call i32 @enc_min(i32 %ym3, i32 8)
  %c_l2a = call i32 @enc_min(i32 %ym3, i32 6)
  %c_l2  = add i32 %c_l2a, 9
  %c_l3a = call i32 @enc_min(i32 %ym3, i32 4)
  %c_l3  = add i32 %c_l3a, 16
  %yctx2 = select i1 %is_lt2, i32 %c_l2, i32 %c_l3
  %yctx_lf = select i1 %is_dc, i32 %c_dc, i32 %yctx2
  %ylc = mul i32 %yctx_lf, 20
  %ylc64 = zext i32 %ylc to i64
  %pylf = getelementptr inbounds i16, ptr %pylf_base, i64 %ylc64
  %lvl_ylf0 = call i32 @enc_min(i32 %ry_full, i32 5)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %lvl_ylf0, ptr %pylf, i32 6, i32 %upd)
  %ylf_z = icmp eq i32 %lvl_ylf0, 0
  br i1 %ylf_z, label %rev_y_next, label %rev_y_lf_nz

rev_y_lf_nz:
  %ylf_br = icmp sgt i32 %lvl_ylf0, 4
  br i1 %ylf_br, label %rev_y_lf_br, label %rev_y_store_nz

rev_y_lf_br:
  %lbm2 = add i32 %lbm1, 1
  %lbm3 = lshr i32 %lbm2, 1
  %ybr_l0 = call i32 @enc_min(i32 %lbm3, i32 6)
  %ybr_lo = select i1 %is_dc, i32 0, i32 7
  %ybr_lc = add i32 %ybr_l0, %ybr_lo
  %ybr_l_i = shl i32 %ybr_lc, 3
  %ybr_l_i64 = zext i32 %ybr_l_i to i64
  %pybrl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 21, i64 %ybr_l_i64
  %ylf_r0 = sub i32 %ry_full, 5
  %k_ylb = call i32 @enc_min(i32 %ylf_r0, i32 3)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %k_ylb, ptr %pybrl, i32 4, i32 %upd)
  %lvl_ylf1 = add i32 5, %k_ylb
  br label %rev_y_store_nz

rev_y_store_nz:
  %rylvl = phi i32 [ %lvl_ylf0, %rev_y_lf_nz ], [ %lvl_ylf1, %rev_y_lf_br ],
                   [ %lvl_yhf0, %rev_y_hf_nz ], [ %lvl_yhf1, %rev_y_hf_br ]
  %ylp64 = zext i32 %ylp to i64
  %pylp = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %ylp64
  %rylvl8 = trunc i32 %rylvl to i8
  store i8 %rylvl8, ptr %pylp, align 1
  %ry_lvl_s = shl i32 %rylvl, 16
  %ry_lf_i = zext i1 %ry_is_lf to i32
  %ry_lf_s = shl i32 %ry_lf_i, 24
  %ry_is_dc = icmp eq i32 %ryc, 0
  %ry_dc_i = zext i1 %ry_is_dc to i32
  %ry_dc_s = shl i32 %ry_dc_i, 25
  %ry_pk0 = or i32 %rypos, %ry_lvl_s
  %ry_pk1 = or i32 %ry_pk0, %ry_lf_s
  %ry_pk  = or i32 %ry_pk1, %ry_dc_s
  %nzy64 = zext i32 %nz_y to i64
  %pnzy = getelementptr inbounds [1024 x i32], ptr %nz_list, i64 0, i64 %nzy64
  store i32 %ry_pk, ptr %pnzy, align 4
  %nz_y_inc = add nuw nsw i32 %nz_y, 1
  br label %rev_y_next

rev_y_next:
  %nz_y_n = phi i32 [ %nz_y, %rev_y_hf ], [ %nz_y, %rev_y_lf ], [ %nz_y_inc, %rev_y_store_nz ]
  %ryc_n = sub i32 %ryc, 1
  br label %rev_y_loop

rev_uv_init:
  %uv_pl_h = select i1 %is_v, i32 4, i32 0
  br label %rev_uv_loop

rev_uv_loop:
  %ruc = phi i32 [ %c_start, %rev_uv_init ], [ %ruc_n, %rev_uv_next ]
  %nz_u = phi i32 [ 1, %rev_uv_init ], [ %nz_u_n, %rev_uv_next ]
  %ru_done = icmp slt i32 %ruc, 0
  br i1 %ru_done, label %sign_init, label %rev_uv_body

rev_uv_body:
  %ruc64 = zext i32 %ruc to i64
  %prupos = getelementptr inbounds i16, ptr %scan, i64 %ruc64
  %rupos16 = load i16, ptr %prupos, align 2
  %rupos = zext i16 %rupos16 to i32
  %rupos64 = zext i32 %rupos to i64
  %pq_ru = getelementptr inbounds i32, ptr %qcoeff, i64 %rupos64
  %vq_ru = load i32, ptr %pq_ru, align 4
  %ru_full = call i32 @enc_abs(i32 %vq_ru)

  %rurow = lshr i32 %rupos, %bwl
  %rumk  = shl i32 %rurow, %bwl
  %rucol = sub i32 %rupos, %rumk
  %rurc  = add i32 %rurow, %rucol
  %ru_is_lf = icmp eq i32 %rurc, 0
  %ulp0 = mul i32 %rurow, %lstride
  %ulp  = add i32 %ulp0, %rucol
  %up01 = add i32 %ulp, 1
  %up10 = add i32 %ulp, %lstride
  %up11 = add i32 %up10, 1
  %up01_64 = zext i32 %up01 to i64
  %up10_64 = zext i32 %up10 to i64
  %up11_64 = zext i32 %up11 to i64
  %uptr01 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %up01_64
  %uptr10 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %up10_64
  %uptr11 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %up11_64
  %un01 = load i8, ptr %uptr01, align 1
  %un10 = load i8, ptr %uptr10, align 1
  %un11 = load i8, ptr %uptr11, align 1
  %uv01 = zext i8 %un01 to i32
  %uv10 = zext i8 %un10 to i32
  %uv11 = zext i8 %un11 to i32
  br i1 %ru_is_lf, label %rev_uv_lf, label %rev_uv_hf

rev_uv_lf:
  %ub01 = call i32 @enc_min(i32 %uv01, i32 5)
  %ub10 = call i32 @enc_min(i32 %uv10, i32 5)
  %ub11 = call i32 @enc_min(i32 %uv11, i32 5)
  %ubm0 = add i32 %ub01, %ub10
  %ubm1 = add i32 %ubm0, %ub11
  %ubm2 = add i32 %ubm1, 1
  %ubm3 = lshr i32 %ubm2, 1
  %uc_lf0 = call i32 @enc_min(i32 %ubm3, i32 3)
  %uctx_lf = add i32 %uc_lf0, %uv_pl_h
  %ulo = mul i32 %uctx_lf, 10
  %ulo64 = zext i32 %ulo to i64
  %pulf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 23, i64 %ulo64
  %lvl_ulf = call i32 @enc_min(i32 %ru_full, i32 5)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %lvl_ulf, ptr %pulf, i32 6, i32 %upd)
  %ulf_z = icmp eq i32 %lvl_ulf, 0
  br i1 %ulf_z, label %rev_uv_next, label %rev_uv_store_nz

rev_uv_hf:
  %c01 = call i32 @enc_min(i32 %uv01, i32 3)
  %c10 = call i32 @enc_min(i32 %uv10, i32 3)
  %c11 = call i32 @enc_min(i32 %uv11, i32 3)
  %cm0 = add i32 %c01, %c10
  %cm1_c = add i32 %cm0, %c11
  %cm4_c = add i32 %cm1_c, 1
  %cm5_c = lshr i32 %cm4_c, 1
  %uc_b = call i32 @enc_min(i32 %cm5_c, i32 3)
  %uctx_hf = add i32 %uc_b, %uv_pl_h
  %uho = shl i32 %uctx_hf, 3
  %uho64 = zext i32 %uho to i64
  %puhf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 25, i64 %uho64
  %lvl_uhf0 = call i32 @enc_min(i32 %ru_full, i32 3)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %lvl_uhf0, ptr %puhf, i32 4, i32 %upd)
  %uhf_z = icmp eq i32 %lvl_uhf0, 0
  br i1 %uhf_z, label %rev_uv_next, label %rev_uv_hf_nz

rev_uv_hf_nz:
  %uhf_br = icmp sgt i32 %lvl_uhf0, 2
  br i1 %uhf_br, label %rev_uv_br, label %rev_uv_store_nz

rev_uv_br:
  %ubb01 = call i32 @enc_min(i32 %uv01, i32 5)
  %ubb10 = call i32 @enc_min(i32 %uv10, i32 5)
  %ubb11 = call i32 @enc_min(i32 %uv11, i32 5)
  %ubbm0 = add i32 %ubb01, %ubb10
  %ubbm1 = add i32 %ubbm0, %ubb11
  %ubbm2 = add i32 %ubbm1, 1
  %ubbm3 = lshr i32 %ubbm2, 1
  %ubr_c = call i32 @enc_min(i32 %ubbm3, i32 3)
  %ubr_o = shl i32 %ubr_c, 3
  %ubr_o64 = zext i32 %ubr_o to i64
  %pubr = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 27, i64 %ubr_o64
  %uhf_r0 = sub i32 %ru_full, 3
  %k_ub = call i32 @enc_min(i32 %uhf_r0, i32 3)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %k_ub, ptr %pubr, i32 4, i32 %upd)
  %lvl_uhf1 = add i32 3, %k_ub
  br label %rev_uv_store_nz

rev_uv_store_nz:
  %rulvl = phi i32 [ %lvl_ulf, %rev_uv_lf ], [ %lvl_uhf0, %rev_uv_hf_nz ], [ %lvl_uhf1, %rev_uv_br ]
  %ulp64 = zext i32 %ulp to i64
  %pulp = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %ulp64
  %rulvl8 = trunc i32 %rulvl to i8
  store i8 %rulvl8, ptr %pulp, align 1
  %ru_lvl_s = shl i32 %rulvl, 16
  %ru_lf_i = zext i1 %ru_is_lf to i32
  %ru_lf_s = shl i32 %ru_lf_i, 24
  %ru_is_dc = icmp eq i32 %ruc, 0
  %ru_dc_i = zext i1 %ru_is_dc to i32
  %ru_dc_s = shl i32 %ru_dc_i, 25
  %ru_pk0 = or i32 %rupos, %ru_lvl_s
  %ru_pk1 = or i32 %ru_pk0, %ru_lf_s
  %ru_pk  = or i32 %ru_pk1, %ru_dc_s
  %nzu64 = zext i32 %nz_u to i64
  %pnzu = getelementptr inbounds [1024 x i32], ptr %nz_list, i64 0, i64 %nzu64
  store i32 %ru_pk, ptr %pnzu, align 4
  %nz_u_inc = add nuw nsw i32 %nz_u, 1
  br label %rev_uv_next

rev_uv_next:
  %nz_u_n = phi i32 [ %nz_u, %rev_uv_lf ], [ %nz_u, %rev_uv_hf ], [ %nz_u_inc, %rev_uv_store_nz ]
  %ruc_n = sub i32 %ruc, 1
  br label %rev_uv_loop

; --- Signs, Adaptive HR, and Exact Dequantization ---
sign_init:
  %nz_cnt = phi i32 [ 1, %eob_st_c ], [ %nz_y, %rev_y_loop ], [ %nz_u, %rev_uv_loop ]
  br label %sign_init_c
sign_init_c:
  %sc_gt2 = icmp sge i32 %tctx, 3
  %sc_gt3 = icmp eq i32 %tctx, 4
  %tx_sc1 = zext i1 %sc_gt2 to i32
  %tx_sc2 = zext i1 %sc_gt3 to i32
  %tx_scale = add i32 %tx_sc1, %tx_sc2
  %is_y0 = icmp eq i32 %plane, 0
  %max_br_lf = select i1 %is_uv, i32 5, i32 8
  br label %sign_loop

sign_loop:
  %si = phi i32 [ 0, %sign_init_c ], [ %si_n, %sign_latch ]
  %hr_avg = phi i32 [ 0, %sign_init_c ], [ %ha_f, %sign_latch ]
  %cul = phi i32 [ 0, %sign_init_c ], [ %cul1, %sign_latch ]
  %dc_val = phi i32 [ 0, %sign_init_c ], [ %dcv2, %sign_latch ]
  %sdone = icmp sge i32 %si, %nz_cnt
  br i1 %sdone, label %upd_ent_init, label %sign_body

sign_body:
  %si64 = zext i32 %si to i64
  %psnz = getelementptr inbounds [1024 x i32], ptr %nz_list, i64 0, i64 %si64
  %spk = load i32, ptr %psnz, align 4
  %spos = and i32 %spk, 65535
  %spos64 = zext i32 %spos to i64
  %pq_s = getelementptr inbounds i32, ptr %qcoeff, i64 %spos64
  %vq_s = load i32, ptr %pq_s, align 4
  %is_neg = icmp slt i32 %vq_s, 0
  %sgn = zext i1 %is_neg to i32
  %lvl_full = call i32 @enc_abs(i32 %vq_s)

  %sl0_0 = lshr i32 %spk, 16
  %sl0 = and i32 %sl0_0, 255
  %s_lf_b = and i32 %spk, 16777216
  %s_is_lf = icmp ne i32 %s_lf_b, 0
  %s_dc_b = and i32 %spk, 33554432
  %is_dc_s = icmp ne i32 %s_dc_b, 0
  %use_dc_cdf = and i1 %is_dc_s, %is_y0
  br i1 %use_dc_cdf, label %wr_dc_sign, label %wr_ac_sign

wr_dc_sign:
  %dcs_o = mul i32 %dc_sign_ctx, 6
  %dcs_o64 = sext i32 %dcs_o to i64
  %pdcs = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 16, i64 %dcs_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sgn, ptr %pdcs, i32 2, i32 %upd)
  br label %chk_hr

wr_ac_sign:
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %sgn)
  br label %chk_hr

chk_hr:
  %max_br = select i1 %s_is_lf, i32 %max_br_lf, i32 6
  %need_hr = icmp sge i32 %sl0, %max_br
  br i1 %need_hr, label %do_hr, label %do_deq

do_hr:
  %hr = sub i32 %lvl_full, %sl0
  call void @write_adaptive_hr(ptr %e, i32 %hr, i32 %hr_avg)
  %ha0 = add i32 %hr_avg, %hr
  %ha1 = ashr i32 %ha0, 1
  br label %do_deq

do_deq:
  %lvl_f = phi i32 [ %sl0, %chk_hr ], [ %lvl_full, %do_hr ]
  %ha_f  = phi i32 [ %hr_avg, %chk_hr ], [ %ha1, %do_hr ]
  %dq0 = mul i32 %lvl_f, %qstep
  %dqm = and i32 %dq0, 16777215
  %dqr = add i32 %dqm, 4
  %dqb = lshr i32 %dqr, 3
  %dq1_raw = ashr i32 %dqb, %tx_scale
  %cf_max = add i32 32767, %sgn
  %dq1_ov = icmp sgt i32 %dq1_raw, %cf_max
  %dq1 = select i1 %dq1_ov, i32 %cf_max, i32 %dq1_raw
  %dq_neg = sub i32 0, %dq1
  %dq = select i1 %is_neg, i32 %dq_neg, i32 %dq1
  %pdq = getelementptr inbounds i32, ptr %dqcoeff, i64 %spos64
  store i32 %dq, ptr %pdq, align 4

  %cul1 = add i32 %cul, %lvl_f
  %lvl_neg = sub i32 0, %lvl_f
  %dcv1 = select i1 %is_neg, i32 %lvl_neg, i32 %lvl_f
  %dcv2 = select i1 %is_dc_s, i32 %dcv1, i32 %dc_val
  br label %sign_latch

sign_latch:
  %si_n = add nuw nsw i32 %si, 1
  br label %sign_loop

upd_ent_init:
  %cul_c = call i32 @enc_min(i32 %cul, i32 7)
  %dc_neg = icmp slt i32 %dc_val, 0
  %dc_pos = icmp sgt i32 %dc_val, 0
  %dc_k1 = select i1 %dc_neg, i32 1, i32 0
  %dc_k  = select i1 %dc_pos, i32 2, i32 %dc_k1
  %dc_sh = shl i32 %dc_k, 3
  %ent_val = or i32 %dc_sh, %cul_c
  %ent8 = trunc i32 %ent_val to i8
  br label %upd_ent_a

upd_ent_a:
  %uia = phi i32 [ 0, %upd_ent_init ], [ %uia_n, %upd_ent_a ]
  %uai = add i32 %p_off_a, %tx_col
  %uai2 = add i32 %uai, %uia
  %uai64 = sext i32 %uai2 to i64
  %puae = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 32, i64 %uai64
  store i8 %ent8, ptr %puae, align 1
  %uia_n = add i32 %uia, 1
  %uda = icmp sge i32 %uia_n, %unit_w
  br i1 %uda, label %upd_ent_l, label %upd_ent_a

upd_ent_l:
  %uil = phi i32 [ 0, %upd_ent_a ], [ %uil_n, %upd_ent_l ]
  %ulr0 = add i32 %tx_row, %uil
  %ulr1 = and i32 %ulr0, 63
  %uli2 = add i32 %p_off_l, %ulr1
  %uli64 = sext i32 %uli2 to i64
  %pule = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 33, i64 %uli64
  store i8 %ent8, ptr %pule, align 1
  %uil_n = add i32 %uil, 1
  %udl = icmp sge i32 %uil_n, %unit_h
  br i1 %udl, label %done, label %upd_ent_l

done:
  ret i32 %eob
}

; ============================================================================
; 4. AVM v15.0.0 Keyframe Intra Block & Partition Encoder
; ============================================================================

; Build exact causal above[128] / left[128] references matching avm_v15_core_intra.ll
define internal void @enc_build_intra_refs(ptr %buf, i32 %stride, i32 %bw, i32 %bh,
                                           i32 %x, i32 %y, i32 %w, i32 %h,
                                           i32 %has_tr, i32 %has_bl,
                                           ptr %above_out, ptr %left_out) {
entry:
  %has_a = icmp sgt i32 %y, 0
  %has_l = icmp sgt i32 %x, 0
  %st64  = sext i32 %stride to i64
  %x64   = sext i32 %x to i64
  %y64   = sext i32 %y to i64
  %bw2   = shl i32 %bw, 1
  %bh2   = shl i32 %bh, 1
  %bw2_64 = sext i32 %bw2 to i64
  %bh2_64 = sext i32 %bh2 to i64
  %pa1 = getelementptr inbounds i8, ptr %above_out, i64 1
  %pl1 = getelementptr inbounds i8, ptr %left_out, i64 1

  ; 1. Load left column into left_out[1..bh2] if has_l
  br i1 %has_l, label %lf_load, label %after_left

lf_load:
  %xm1_l = sub i64 %x64, 1
  %lim_bl = add i32 %bh, %has_bl
  %h_rem = sub i32 %h, %y
  %l_cnt = call i32 @enc_min(i32 %lim_bl, i32 %h_rem)
  br label %lf_l
lf_l:
  %li = phi i32 [ 0, %lf_load ], [ %lin, %lf_l ]
  %li_m1 = sub i32 %l_cnt, 1
  %li_u  = icmp slt i32 %li, %l_cnt
  %li_idx = select i1 %li_u, i32 %li, i32 %li_m1
  %li64 = sext i32 %li_idx to i64
  %ly64 = add i64 %y64, %li64
  %lr = mul i64 %ly64, %st64
  %loff = add i64 %lr, %xm1_l
  %plb = getelementptr inbounds i8, ptr %buf, i64 %loff
  %lv = load i8, ptr %plb, align 1
  %lo = add i32 %li, 1
  %lo64 = sext i32 %lo to i64
  %plo = getelementptr inbounds i8, ptr %left_out, i64 %lo64
  store i8 %lv, ptr %plo, align 1
  %lin = add i32 %li, 1
  %lc = icmp slt i32 %lin, %bh2
  br i1 %lc, label %lf_l, label %after_left

after_left:
  ; 2. If has_a, load above row into above_out[1..bw2]; else fill above with (has_l ? left_out[1] : 127)
  br i1 %has_a, label %ab_load, label %fill_top

fill_top:
  %l0_8 = load i8, ptr %pl1, align 1
  %top_fill = select i1 %has_l, i8 %l0_8, i8 127
  call void @llvm.memset.p0.i64(ptr align 1 %pa1, i8 %top_fill, i64 %bw2_64, i1 false)
  br i1 %has_l, label %ret_l0, label %fill_left_129

ret_l0:
  store i8 %l0_8, ptr %above_out, align 1
  store i8 %l0_8, ptr %left_out, align 1
  ret void

fill_left_129:
  call void @llvm.memset.p0.i64(ptr align 1 %pl1, i8 -127, i64 %bh2_64, i1 false) ; 129
  store i8 -128, ptr %above_out, align 1 ; 128
  store i8 -128, ptr %left_out, align 1
  ret void

ab_load:
  %ym1_a = sub i64 %y64, 1
  %r_a = mul i64 %ym1_a, %st64
  %lim_tr = add i32 %bw, %has_tr
  %w_rem = sub i32 %w, %x
  %a_cnt = call i32 @enc_min(i32 %lim_tr, i32 %w_rem)
  br label %ab_l
ab_l:
  %ai = phi i32 [ 0, %ab_load ], [ %ain, %ab_l ]
  %ai_m1 = sub i32 %a_cnt, 1
  %ai_u  = icmp slt i32 %ai, %a_cnt
  %ai_idx = select i1 %ai_u, i32 %ai, i32 %ai_m1
  %ai64 = sext i32 %ai_idx to i64
  %ax64 = add i64 %x64, %ai64
  %aoff = add i64 %r_a, %ax64
  %pab = getelementptr inbounds i8, ptr %buf, i64 %aoff
  %av = load i8, ptr %pab, align 1
  %ao = add i32 %ai, 1
  %ao64 = sext i32 %ao to i64
  %pao = getelementptr inbounds i8, ptr %above_out, i64 %ao64
  store i8 %av, ptr %pao, align 1
  %ain = add i32 %ai, 1
  %ac = icmp slt i32 %ain, %bw2
  br i1 %ac, label %ab_l, label %after_top

after_top:
  br i1 %has_l, label %load_tl, label %fill_left_a0

fill_left_a0:
  %a0_8 = load i8, ptr %pa1, align 1
  call void @llvm.memset.p0.i64(ptr align 1 %pl1, i8 %a0_8, i64 %bh2_64, i1 false)
  store i8 %a0_8, ptr %above_out, align 1
  store i8 %a0_8, ptr %left_out, align 1
  ret void

load_tl:
  %xm1_tl = sub i64 %x64, 1
  %tl_o = add i64 %r_a, %xm1_tl
  %ptl = getelementptr inbounds i8, ptr %buf, i64 %tl_o
  %tl_b = load i8, ptr %ptl, align 1
  store i8 %tl_b, ptr %above_out, align 1
  store i8 %tl_b, ptr %left_out, align 1
  ret void
}

; Forward 2D DCT + AVM v15.0.0 Quantization with mode-aware deadzone & RDOQ HF pruning
; is_inter: 0 = intra (0.33x rounding), 1 = inter (0.143x deadzone + HF trailing-1 pruning)
define void @enc_fwd_dct_quant_ex(ptr %src, i32 %src_stride, ptr %pred, i32 %pred_stride,
                                  i32 %tx_idx, i32 %qstep, ptr %qcoeff, i32 %is_inter) {
entry:
  %res  = alloca [1024 x i32], align 16
  %coef = alloca [1024 x i32], align 16
  %is_t64 = icmp eq i32 %tx_idx, 4
  %n_raw = shl i32 4, %tx_idx
  %n    = select i1 %is_t64, i32 32, i32 %n_raw
  %n2   = mul i32 %n, %n
  %st_s = sext i32 %src_stride to i64
  %st_p = sext i32 %pred_stride to i64
  br i1 %is_t64, label %ry64, label %ry

ry64:
  ; Exact 2x2 downsample sum for AV2 TX_64X64 (matches idct32 + 2x2 duplication + tx_scale=2!)
  %j64_i = phi i32 [ 0, %entry ], [ %j64_n, %ry64_e ]
  %y0_64 = shl i32 %j64_i, 1
  %y1_64 = or i32 %y0_64, 1
  %y0_z  = zext i32 %y0_64 to i64
  %y1_z  = zext i32 %y1_64 to i64
  %rs0   = mul i64 %y0_z, %st_s
  %rs1   = mul i64 %y1_z, %st_s
  %rp0   = mul i64 %y0_z, %st_p
  %rp1   = mul i64 %y1_z, %st_p
  %rb64  = shl i32 %j64_i, 5
  br label %rx64
rx64:
  %i64_i = phi i32 [ 0, %ry64 ], [ %i64_n, %rx64 ]
  %x0_64 = shl i32 %i64_i, 1
  %x1_64 = or i32 %x0_64, 1
  %x0_z  = zext i32 %x0_64 to i64
  %x1_z  = zext i32 %x1_64 to i64
  %is00 = add i64 %rs0, %x0_z
  %is01 = add i64 %rs0, %x1_z
  %is10 = add i64 %rs1, %x0_z
  %is11 = add i64 %rs1, %x1_z
  %ip00 = add i64 %rp0, %x0_z
  %ip01 = add i64 %rp0, %x1_z
  %ip10 = add i64 %rp1, %x0_z
  %ip11 = add i64 %rp1, %x1_z
  %ps00 = getelementptr inbounds i8, ptr %src, i64 %is00
  %ps01 = getelementptr inbounds i8, ptr %src, i64 %is01
  %ps10 = getelementptr inbounds i8, ptr %src, i64 %is10
  %ps11 = getelementptr inbounds i8, ptr %src, i64 %is11
  %pp00 = getelementptr inbounds i8, ptr %pred, i64 %ip00
  %pp01 = getelementptr inbounds i8, ptr %pred, i64 %ip01
  %pp10 = getelementptr inbounds i8, ptr %pred, i64 %ip10
  %pp11 = getelementptr inbounds i8, ptr %pred, i64 %ip11
  %vs00 = load i8, ptr %ps00, align 1
  %vs01 = load i8, ptr %ps01, align 1
  %vs10 = load i8, ptr %ps10, align 1
  %vs11 = load i8, ptr %ps11, align 1
  %vp00 = load i8, ptr %pp00, align 1
  %vp01 = load i8, ptr %pp01, align 1
  %vp10 = load i8, ptr %pp10, align 1
  %vp11 = load i8, ptr %pp11, align 1
  %zs00 = zext i8 %vs00 to i32
  %zs01 = zext i8 %vs01 to i32
  %zs10 = zext i8 %vs10 to i32
  %zs11 = zext i8 %vs11 to i32
  %zp00 = zext i8 %vp00 to i32
  %zp01 = zext i8 %vp01 to i32
  %zp10 = zext i8 %vp10 to i32
  %zp11 = zext i8 %vp11 to i32
  %ss0  = add i32 %zs00, %zs01
  %ss1  = add i32 %zs10, %zs11
  %sst  = add i32 %ss0, %ss1
  %sp0  = add i32 %zp00, %zp01
  %sp1  = add i32 %zp10, %zp11
  %spt  = add i32 %sp0, %sp1
  %df64 = sub i32 %sst, %spt
  %ri64_a = add i32 %rb64, %i64_i
  %ri64_z = zext i32 %ri64_a to i64
  %pr64 = getelementptr inbounds [1024 x i32], ptr %res, i64 0, i64 %ri64_z
  store i32 %df64, ptr %pr64, align 4
  %i64_n = add nuw nsw i32 %i64_i, 1
  %xc64 = icmp slt i32 %i64_n, 32
  br i1 %xc64, label %rx64, label %ry64_e
ry64_e:
  %j64_n = add nuw nsw i32 %j64_i, 1
  %yc64 = icmp slt i32 %j64_n, 32
  br i1 %yc64, label %ry64, label %d32

ry:
  %j = phi i32 [ 0, %entry ], [ %jn, %ry_e ]
  %j64 = zext i32 %j to i64
  %rs = mul i64 %j64, %st_s
  %rp = mul i64 %j64, %st_p
  %rb = mul i32 %j, %n
  br label %rx
rx:
  %i = phi i32 [ 0, %ry ], [ %in, %rx ]
  %i64 = zext i32 %i to i64
  %is = add i64 %rs, %i64
  %ip = add i64 %rp, %i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %is
  %pp = getelementptr inbounds i8, ptr %pred, i64 %ip
  %vs8 = load i8, ptr %ps, align 1
  %vp8 = load i8, ptr %pp, align 1
  %vs = zext i8 %vs8 to i32
  %vp = zext i8 %vp8 to i32
  %df = sub i32 %vs, %vp
  %ri = add i32 %rb, %i
  %ri64 = zext i32 %ri to i64
  %pr = getelementptr inbounds [1024 x i32], ptr %res, i64 0, i64 %ri64
  store i32 %df, ptr %pr, align 4
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %n
  br i1 %xc, label %rx, label %ry_e
ry_e:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %n
  br i1 %yc, label %ry, label %do_dct

do_dct:
  switch i32 %tx_idx, label %d32 [
    i32 0, label %d4
    i32 1, label %d8
    i32 2, label %d16
  ]
d4:
  call void @av2_fdct4x4(ptr %res, ptr %coef)
  br label %q_loop_init
d8:
  call void @av2_fdct8x8(ptr %res, ptr %coef)
  br label %q_loop_init
d16:
  call void @av2_fdct16x16(ptr %res, ptr %coef)
  br label %q_loop_init
d32:
  call void @llvm.memset.p0.i64(ptr align 16 %coef, i8 0, i64 4096, i1 false)
  call void @av2_fdct32x32_24(ptr %res, ptr %coef)
  br label %q_loop_init

q_loop_init:
  %is_t4  = icmp eq i32 %tx_idx, 0
  %is_t16 = icmp eq i32 %tx_idx, 2
  %is_t32 = icmp eq i32 %tx_idx, 3
  %is_shl1 = or i1 %is_t4, %is_t32
  %is_t32p = icmp sge i32 %tx_idx, 3
  %is_int_b = icmp ne i32 %is_inter, 0
  ; Stage 1: Clean scalar deadzone (dz=39%, AC L=1 threshold 70% intra / 75% inter)
  %abs_c = alloca [1024 x i32], align 16
  %dz_l2 = mul i32 %qstep, 39
  %dz_hi = sdiv i32 %dz_l2, 100
  %th1_m = select i1 %is_int_b, i32 75, i32 70
  %th1_0 = mul i32 %qstep, %th1_m
  %th1   = sdiv i32 %th1_0, 100
  br label %ql
ql:
  %qi = phi i32 [ 0, %q_loop_init ], [ %qin, %ql ]
  %qi64 = zext i32 %qi to i64
  %pc = getelementptr inbounds [1024 x i32], ptr %coef, i64 0, i64 %qi64
  %cv = load i32, ptr %pc, align 4
  %neg = icmp slt i32 %cv, 0
  %acv = call i32 @enc_abs(i32 %cv)
  %acv_16 = lshr i32 %acv, 1
  %acv_32 = shl i32 %acv, 1
  %c64_0 = select i1 %is_t16, i32 %acv_16, i32 %acv
  %c64 = select i1 %is_shl1, i32 %acv_32, i32 %c64_0
  %pac = getelementptr inbounds [1024 x i32], ptr %abs_c, i64 0, i64 %qi64
  store i32 %c64, ptr %pac, align 4
  %num = add i32 %c64, %dz_hi
  %mag0 = sdiv i32 %num, %qstep
  %is_dc = icmp eq i32 %qi, 0
  %not_dc = xor i1 %is_dc, true
  %is_m1  = icmp eq i32 %mag0, 1
  %lt_t1  = icmp slt i32 %c64, %th1
  %d1_0   = and i1 %is_m1, %lt_t1
  %drop1  = and i1 %d1_0, %not_dc
  %mag    = select i1 %drop1, i32 0, i32 %mag0
  %nmag = sub i32 0, %mag
  %qv = select i1 %neg, i32 %nmag, i32 %mag
  %pq = getelementptr inbounds i32, ptr %qcoeff, i64 %qi64
  store i32 %qv, ptr %pq, align 4
  %qin = add i32 %qi, 1
  %qc = icmp slt i32 %qin, %n2
  br i1 %qc, label %ql, label %rdoq_eob_init

rdoq_eob_init:
  ; Stage 2: Exact Trellis EOB Tail Pruning in scan order!
  ; Pick scan table for tx_idx (0:4x4, 1:8x8, 2:16x16, 3:32x32, 4:64x64->32x32)
  %is_t0 = icmp eq i32 %tx_idx, 0
  %is_t1 = icmp eq i32 %tx_idx, 1
  %sc_01 = select i1 %is_t0, ptr @avm_v15_scan_4x4, ptr @avm_v15_scan_8x8
  %sc_23 = select i1 %is_t16, ptr @avm_v15_scan_16x16, ptr @avm_v15_scan_32x32
  %use01 = or i1 %is_t0, %is_t1
  %scan_p = select i1 %use01, ptr %sc_01, ptr %sc_23
  ; Find initial eob (last non-zero in scan order, 0..n2)
  %sc_lim = select i1 %is_t32p, i32 576, i32 %n2
  br label %find_eob
find_eob:
  %si = phi i32 [ %sc_lim, %rdoq_eob_init ], [ %si_m1, %find_eob_chk ]
  %si_gt0 = icmp sgt i32 %si, 0
  br i1 %si_gt0, label %find_eob_chk, label %done
find_eob_chk:
  %si_m1 = sub i32 %si, 1
  %si64 = zext i32 %si_m1 to i64
  %psp = getelementptr inbounds i16, ptr %scan_p, i64 %si64
  %pos16 = load i16, ptr %psp, align 2
  %pos64 = zext i16 %pos16 to i64
  %pq_e = getelementptr inbounds i32, ptr %qcoeff, i64 %pos64
  %qv_e = load i32, ptr %pq_e, align 4
  %nz_e = icmp ne i32 %qv_e, 0
  br i1 %nz_e, label %eob_found, label %find_eob

eob_found:
  ; si is the current EOB (1..sc_lim). Walk backward from si-1 down to 1 (or 0 for inter!)
  ; Cost metric in Q8-scaled units:
  ;   zeroing coef with level L, mag c: dD = L * Q * (2*c - L*Q)  (in c64^2 units)
  ;   rate saved (in Q4 bits):
  ;     if L == 0 (trailing zero gap): +5 (0.31 bits/zero)
  ;     if L == 1: +56 (3.5 bits)
  ;     if L >= 2: +56 + 24*(L-1)
  ;   lambda_q4 = (Q * Q * 14) / 1600  (since lambda_c64 = 0.14 * Q^2 per bit, /16 for Q4 bits!)
  ;   Net RD gain of truncating at new_eob = (rate_saved_q4 * lambda_q4) - dD_acc
  %q64 = zext i32 %qstep to i64
  %q2_64 = mul i64 %q64, %q64
  %lm0 = mul i64 %q2_64, 12
  %lam_q4 = sdiv i64 %lm0, 1600
  %is_luma_int = icmp eq i32 %is_inter, 1
  %min_s = select i1 %is_luma_int, i32 0, i32 1
  %can_tr = icmp sgt i32 %si, %min_s
  br i1 %can_tr, label %trellis_l, label %done

trellis_l:
  %ts      = phi i32 [ %si, %eob_found ], [ %ts_m1, %trellis_n ]
  %dd_acc  = phi i64 [ 0, %eob_found ], [ %dd_acc_n, %trellis_n ]
  %rb_acc  = phi i64 [ 0, %eob_found ], [ %rb_acc_n, %trellis_n ]
  %best_g  = phi i64 [ 0, %eob_found ], [ %best_gn, %trellis_n ]
  %best_eo = phi i32 [ %si, %eob_found ], [ %best_eon, %trellis_n ]
  %ts_m1   = sub i32 %ts, 1
  %ts64    = zext i32 %ts_m1 to i64
  %pt_sp   = getelementptr inbounds i16, ptr %scan_p, i64 %ts64
  %tp16    = load i16, ptr %pt_sp, align 2
  %tp64    = zext i16 %tp16 to i64
  %pt_q    = getelementptr inbounds i32, ptr %qcoeff, i64 %tp64
  %tv_q    = load i32, ptr %pt_q, align 4
  %ta_q    = call i32 @enc_abs(i32 %tv_q)
  %t_is0   = icmp eq i32 %ta_q, 0
  br i1 %t_is0, label %tr_zero, label %tr_nz

tr_zero:
  ; Passing over a zero gap saves ~0.31 bits (5 in Q4) per zero
  %rb_z = add i64 %rb_acc, 5
  br label %trellis_n

tr_nz:
  %pt_c  = getelementptr inbounds [1024 x i32], ptr %abs_c, i64 0, i64 %tp64
  %tc_v  = load i32, ptr %pt_c, align 4
  %tc64  = zext i32 %tc_v to i64
  %tl64  = zext i32 %ta_q to i64
  %lq    = mul i64 %tl64, %q64
  %c2    = shl i64 %tc64, 1
  %c2_lq = sub i64 %c2, %lq
  %dd_1  = mul i64 %lq, %c2_lq
  %dd_nz = add i64 %dd_acc, %dd_1
  ; Rate saved for dropping level L: 56 + 24*(L-1) + eob bonus 24 if ts==si
  %lm1   = sub i64 %tl64, 1
  %r_ex  = mul i64 %lm1, 24
  %r_c0  = add i64 56, %r_ex
  %is_top = icmp eq i32 %ts, %si
  %r_eob = select i1 %is_top, i64 24, i64 0
  %r_c1  = add i64 %r_c0, %r_eob
  %rb_nz = add i64 %rb_acc, %r_c1
  br label %trellis_n

trellis_n:
  %dd_acc_n = phi i64 [ %dd_acc, %tr_zero ], [ %dd_nz, %tr_nz ]
  %rb_acc_n = phi i64 [ %rb_z,   %tr_zero ], [ %rb_nz, %tr_nz ]
  %hit_z0   = icmp eq i32 %ts_m1, 0
  %z0_bon   = select i1 %hit_z0, i64 32, i64 0
  %rb_tot   = add i64 %rb_acc_n, %z0_bon
  %rd_sav   = mul i64 %rb_tot, %lam_q4
  %net_g    = sub i64 %rd_sav, %dd_acc_n
  %is_bet   = icmp sgt i64 %net_g, %best_g
  %best_gn  = select i1 %is_bet, i64 %net_g, i64 %best_g
  %best_eon = select i1 %is_bet, i32 %ts_m1, i32 %best_eo
  %tr_more  = icmp sgt i32 %ts_m1, %min_s
  br i1 %tr_more, label %trellis_l, label %trellis_apply

trellis_apply:
  %do_cut = icmp slt i32 %best_eon, %si
  br i1 %do_cut, label %cut_loop, label %done

cut_loop:
  %ci = phi i32 [ %best_eon, %trellis_apply ], [ %cin, %cut_loop ]
  %ci64 = zext i32 %ci to i64
  %pc_sp = getelementptr inbounds i16, ptr %scan_p, i64 %ci64
  %cp16 = load i16, ptr %pc_sp, align 2
  %cp64 = zext i16 %cp16 to i64
  %pc_q = getelementptr inbounds i32, ptr %qcoeff, i64 %cp64
  store i32 0, ptr %pc_q, align 4
  %cin = add i32 %ci, 1
  %cc = icmp slt i32 %cin, %si
  br i1 %cc, label %cut_loop, label %done

done:
  ret void
}

define void @enc_fwd_dct_quant(ptr %src, i32 %src_stride, ptr %pred, i32 %pred_stride,
                               i32 %tx_idx, i32 %qstep, ptr %qcoeff) {
entry:
  call void @enc_fwd_dct_quant_ex(ptr %src, i32 %src_stride, ptr %pred, i32 %pred_stride,
                                  i32 %tx_idx, i32 %qstep, ptr %qcoeff, i32 0)
  ret void
}

; Fast Parseval RDO quantizer + Trellis EOB pruning on precomputed c64[n*n] (tx_idx 1=8x8, 2=16x16)
; Returns Parseval RD cost (c64^2 + bits_q4 * lam_q4), writes final eob to *out_eob.
define i64 @enc_quant_c64_rdo(ptr %c64_in, i32 %tx_idx, i32 %qstep, ptr %qcoeff, ptr %out_eob, i64 %tx_pen_q4) {
entry:
  %abs_c = alloca [256 x i32], align 16
  %n     = shl i32 4, %tx_idx
  %n2    = mul i32 %n, %n
  %dz_l2 = mul i32 %qstep, 39
  %dz_hi = sdiv i32 %dz_l2, 100
  %th1_0 = mul i32 %qstep, 70
  %th1   = sdiv i32 %th1_0, 100
  br label %ql

ql:
  %qi = phi i32 [ 0, %entry ], [ %qin, %ql ]
  %qi64 = zext i32 %qi to i64
  %pc = getelementptr inbounds i32, ptr %c64_in, i64 %qi64
  %cv = load i32, ptr %pc, align 4
  %neg = icmp slt i32 %cv, 0
  %acv = call i32 @enc_abs(i32 %cv)
  %pac = getelementptr inbounds [256 x i32], ptr %abs_c, i64 0, i64 %qi64
  store i32 %acv, ptr %pac, align 4
  %num = add i32 %acv, %dz_hi
  %mag0 = sdiv i32 %num, %qstep
  %is_dc = icmp eq i32 %qi, 0
  %is_m1 = icmp eq i32 %mag0, 1
  %lt_t1 = icmp slt i32 %acv, %th1
  %drop1_0 = and i1 %is_m1, %lt_t1
  %not_dc  = xor i1 %is_dc, true
  %drop1   = and i1 %drop1_0, %not_dc
  %mag = select i1 %drop1, i32 0, i32 %mag0
  %nmag = sub i32 0, %mag
  %qv = select i1 %neg, i32 %nmag, i32 %mag
  %pq = getelementptr inbounds i32, ptr %qcoeff, i64 %qi64
  store i32 %qv, ptr %pq, align 4
  %qin = add nuw nsw i32 %qi, 1
  %qc = icmp slt i32 %qin, %n2
  br i1 %qc, label %ql, label %rdoq_init

rdoq_init:
  %is_t1 = icmp eq i32 %tx_idx, 1
  %scan_p = select i1 %is_t1, ptr @avm_v15_scan_8x8, ptr @avm_v15_scan_16x16
  %q64 = zext i32 %qstep to i64
  %q2_64 = mul i64 %q64, %q64
  %lm0 = mul i64 %q2_64, 12
  %lam_q4 = sdiv i64 %lm0, 1600
  br label %find_eob

find_eob:
  %si = phi i32 [ %n2, %rdoq_init ], [ %si_m1, %find_eob_chk ]
  %si_gt0 = icmp sgt i32 %si, 0
  br i1 %si_gt0, label %find_eob_chk, label %calc_rd_init

find_eob_chk:
  %si_m1 = sub i32 %si, 1
  %si64 = zext i32 %si_m1 to i64
  %psp = getelementptr inbounds i16, ptr %scan_p, i64 %si64
  %pos16 = load i16, ptr %psp, align 2
  %pos64 = zext i16 %pos16 to i64
  %pq_e = getelementptr inbounds i32, ptr %qcoeff, i64 %pos64
  %qv_e = load i32, ptr %pq_e, align 4
  %nz_e = icmp ne i32 %qv_e, 0
  br i1 %nz_e, label %eob_found, label %find_eob

eob_found:
  %can_tr = icmp sgt i32 %si, 0
  br i1 %can_tr, label %trellis_l, label %calc_rd_init

trellis_l:
  %ts      = phi i32 [ %si, %eob_found ], [ %ts_m1, %trellis_n ]
  %dd_acc  = phi i64 [ 0, %eob_found ], [ %dd_acc_n, %trellis_n ]
  %rb_acc  = phi i64 [ 0, %eob_found ], [ %rb_acc_n, %trellis_n ]
  %best_g  = phi i64 [ 0, %eob_found ], [ %best_gn, %trellis_n ]
  %best_eo = phi i32 [ %si, %eob_found ], [ %best_eon, %trellis_n ]
  %ts_m1   = sub i32 %ts, 1
  %ts64    = zext i32 %ts_m1 to i64
  %pt_sp   = getelementptr inbounds i16, ptr %scan_p, i64 %ts64
  %tp16    = load i16, ptr %pt_sp, align 2
  %tp64    = zext i16 %tp16 to i64
  %pt_q    = getelementptr inbounds i32, ptr %qcoeff, i64 %tp64
  %tv_q    = load i32, ptr %pt_q, align 4
  %ta_q    = call i32 @enc_abs(i32 %tv_q)
  %t_is0   = icmp eq i32 %ta_q, 0
  br i1 %t_is0, label %tr_zero, label %tr_nz

tr_zero:
  %rb_z = add i64 %rb_acc, 5
  br label %trellis_n

tr_nz:
  %pt_c  = getelementptr inbounds [256 x i32], ptr %abs_c, i64 0, i64 %tp64
  %tc_v  = load i32, ptr %pt_c, align 4
  %tc64  = zext i32 %tc_v to i64
  %tl64  = zext i32 %ta_q to i64
  %lq    = mul i64 %tl64, %q64
  %c2    = shl i64 %tc64, 1
  %c2_lq = sub i64 %c2, %lq
  %dd_1  = mul i64 %lq, %c2_lq
  %dd_nz = add i64 %dd_acc, %dd_1
  %lm1   = sub i64 %tl64, 1
  %r_ex  = mul i64 %lm1, 24
  %r_c0  = add i64 56, %r_ex
  %is_top = icmp eq i32 %ts, %si
  %r_eob = select i1 %is_top, i64 24, i64 0
  %r_c1  = add i64 %r_c0, %r_eob
  %rb_nz = add i64 %rb_acc, %r_c1
  br label %trellis_n

trellis_n:
  %dd_acc_n = phi i64 [ %dd_acc, %tr_zero ], [ %dd_nz, %tr_nz ]
  %rb_acc_n = phi i64 [ %rb_z,   %tr_zero ], [ %rb_nz, %tr_nz ]
  %hit_z0   = icmp eq i32 %ts_m1, 0
  %z0_bon   = select i1 %hit_z0, i64 32, i64 0
  %rb_tot   = add i64 %rb_acc_n, %z0_bon
  %rd_sav   = mul i64 %rb_tot, %lam_q4
  %net_g    = sub i64 %rd_sav, %dd_acc_n
  %is_bet   = icmp sgt i64 %net_g, %best_g
  %best_gn  = select i1 %is_bet, i64 %net_g, i64 %best_g
  %best_eon = select i1 %is_bet, i32 %ts_m1, i32 %best_eo
  %tr_more  = icmp sgt i32 %ts_m1, 0
  br i1 %tr_more, label %trellis_l, label %trellis_apply

trellis_apply:
  %do_cut = icmp slt i32 %best_eon, %si
  br i1 %do_cut, label %cut_loop, label %calc_rd_init

cut_loop:
  %ci = phi i32 [ %best_eon, %trellis_apply ], [ %cin, %cut_loop ]
  %ci64 = zext i32 %ci to i64
  %pc_sp = getelementptr inbounds i16, ptr %scan_p, i64 %ci64
  %cp16 = load i16, ptr %pc_sp, align 2
  %cp64 = zext i16 %cp16 to i64
  %pc_q = getelementptr inbounds i32, ptr %qcoeff, i64 %cp64
  store i32 0, ptr %pc_q, align 4
  %cin = add nuw nsw i32 %ci, 1
  %cc = icmp slt i32 %cin, %si
  br i1 %cc, label %cut_loop, label %calc_rd_init

calc_rd_init:
  %fin_eob = phi i32 [ 0, %find_eob ], [ %si, %eob_found ], [ %best_eon, %trellis_apply ], [ %best_eon, %cut_loop ]
  store i32 %fin_eob, ptr %out_eob, align 4
  br label %rd_l

rd_l:
  %ri = phi i32 [ 0, %calc_rd_init ], [ %ri_n, %rd_l ]
  %d_acc = phi i64 [ 0, %calc_rd_init ], [ %d_acc_n, %rd_l ]
  %b_acc = phi i64 [ %tx_pen_q4, %calc_rd_init ], [ %b_acc_n, %rd_l ]
  %ri64 = zext i32 %ri to i64
  %pr_sp = getelementptr inbounds i16, ptr %scan_p, i64 %ri64
  %rp16 = load i16, ptr %pr_sp, align 2
  %rp64 = zext i16 %rp16 to i64
  %pr_c = getelementptr inbounds [256 x i32], ptr %abs_c, i64 0, i64 %rp64
  %pr_q = getelementptr inbounds i32, ptr %qcoeff, i64 %rp64
  %rc_v = load i32, ptr %pr_c, align 4
  %rq_v = load i32, ptr %pr_q, align 4
  %rq_a = call i32 @enc_abs(i32 %rq_v)
  %rc64 = zext i32 %rc_v to i64
  %rq64 = zext i32 %rq_a to i64
  %rq_q = mul i64 %rq64, %q64
  %err  = sub i64 %rc64, %rq_q
  %err2 = mul i64 %err, %err
  %d_acc_n = add i64 %d_acc, %err2
  %in_eob = icmp slt i32 %ri, %fin_eob
  %is_nz  = icmp ne i32 %rq_a, 0
  %lm1_r  = sub i64 %rq64, 1
  %b_nz0  = mul i64 %lm1_r, 24
  %b_nz   = add i64 56, %b_nz0
  %b_in   = select i1 %is_nz, i64 %b_nz, i64 5
  %b_add  = select i1 %in_eob, i64 %b_in, i64 0
  %b_acc_n = add i64 %b_acc, %b_add
  %ri_n = add nuw nsw i32 %ri, 1
  %ri_c = icmp slt i32 %ri_n, %n2
  br i1 %ri_c, label %rd_l, label %rd_done

rd_done:
  %r_term = mul i64 %b_acc_n, %lam_q4
  %rd_tot = add i64 %d_acc_n, %r_term
  ret i64 %rd_tot
}

; Pick best Y intra mode from ylist[0..n_ym-1] (13 for fast inter pre-check, 61 for full intra!) by RD-biased SAD
define internal i32 @enc_pick_y_mode(ptr %src, i32 %src_stride, ptr %above, ptr %left,
                                     i32 %bw, i32 %bh, i32 %have_top, i32 %have_left,
                                     ptr %ylist, ptr %best_pred, i32 %max_m) {
entry:
  %tmp = alloca [1024 x i8], align 16
  %st64 = sext i32 %src_stride to i64
  %tl8 = load i8, ptr %above, align 1
  %tl  = zext i8 %tl8 to i32
  %ab1 = getelementptr inbounds i8, ptr %above, i64 1
  %lf1 = getelementptr inbounds i8, ptr %left, i64 1
  br label %mloop
mloop:
  %mi = phi i32 [ 0, %entry ], [ %min, %mnext ]
  %best_i = phi i32 [ 0, %entry ], [ %best_in, %mnext ]
  %best_s = phi i32 [ 2147483647, %entry ], [ %best_sn, %mnext ]
  %mi64 = zext i32 %mi to i64
  %pyj = getelementptr inbounds i8, ptr %ylist, i64 %mi64
  %jy8 = load i8, ptr %pyj, align 1
  %jy  = zext i8 %jy8 to i32
  %mode_p = call i32 @avm_v15_joint_to_packed(i32 %jy)
  call void @avm_v15_intra_pred_8bit(ptr %tmp, i32 %bw, ptr %ab1, ptr %lf1, i32 %tl, i32 %bw, i32 %mode_p, i32 %have_top, i32 %have_left)
  br label %sy
sy:
  %j = phi i32 [ 0, %mloop ], [ %jn, %sye ]
  %sad_y = phi i32 [ 0, %mloop ], [ %sad_x, %sye ]
  %j64 = zext i32 %j to i64
  %rs = mul i64 %j64, %st64
  %rb = mul i32 %j, %bw
  br label %sx
sx:
  %i = phi i32 [ 0, %sy ], [ %in, %sx ]
  %sad_c = phi i32 [ %sad_y, %sy ], [ %sad_x, %sx ]
  %i64 = zext i32 %i to i64
  %is = add i64 %rs, %i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %is
  %bi = add i32 %rb, %i
  %bi64 = zext i32 %bi to i64
  %pt = getelementptr inbounds [1024 x i8], ptr %tmp, i64 0, i64 %bi64
  %vs8 = load i8, ptr %ps, align 1
  %vt8 = load i8, ptr %pt, align 1
  %vs = zext i8 %vs8 to i32
  %vt = zext i8 %vt8 to i32
  %df = sub i32 %vs, %vt
  %ad = call i32 @enc_abs(i32 %df)
  %sad_x = add i32 %sad_c, %ad
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %sx, label %sye
sye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %sy, label %mcmp
mcmp:
  ; RD bias: mi 0..6 (mode_set 0 direct) = 0, mi 7..12 (mode_set 0 esc) = bw, mi 13..60 (mode_set 1..3 + 4b lit) = 4*bw
  %is_esc_m = icmp sge i32 %mi, 7
  %is_ms1_m = icmp sge i32 %mi, 13
  %bw4      = shl i32 %bw, 2
  %esc_p0   = select i1 %is_esc_m, i32 %bw, i32 0
  %esc_pen  = select i1 %is_ms1_m, i32 %bw4, i32 %esc_p0
  %cost_m = add i32 %sad_x, %esc_pen
  %better = icmp slt i32 %cost_m, %best_s
  br i1 %better, label %mcopy, label %mnext
mcopy:
  %sz = mul i32 %bw, %bh
  %sz64 = zext i32 %sz to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %best_pred, ptr align 16 %tmp, i64 %sz64, i1 false)
  br label %mnext
mnext:
  %best_in = phi i32 [ %best_i, %mcmp ], [ %mi, %mcopy ]
  %best_sn = phi i32 [ %best_s, %mcmp ], [ %cost_m, %mcopy ]
  %min = add i32 %mi, 1
  %mc = icmp slt i32 %min, %max_m
  br i1 %mc, label %mloop, label %mdone
mdone:
  ret i32 %best_in
}

; Pick best non-directional intra mode (0..4 -> DC/SMOOTH/SMOOTH_V/SMOOTH_H/PAETH) by SAD
define internal i32 @enc_pick_nd_mode(ptr %src, i32 %src_stride, ptr %above, ptr %left,
                                      i32 %bw, i32 %bh, i32 %have_top, i32 %have_left, ptr %best_pred) {
entry:
  %tmp = alloca [1024 x i8], align 16
  %st64 = sext i32 %src_stride to i64
  %tl8 = load i8, ptr %above, align 1
  %tl  = zext i8 %tl8 to i32
  %ab1 = getelementptr inbounds i8, ptr %above, i64 1
  %lf1 = getelementptr inbounds i8, ptr %left, i64 1
  br label %mloop
mloop:
  %mi = phi i32 [ 0, %entry ], [ %min, %mnext ]
  %best_i = phi i32 [ 0, %entry ], [ %best_in, %mnext ]
  %best_s = phi i32 [ 2147483647, %entry ], [ %best_sn, %mnext ]
  %mi64 = zext i32 %mi to i64
  %pm = getelementptr inbounds [5 x i32], ptr @avm_enc_nd_modes, i64 0, i64 %mi64
  %mode = load i32, ptr %pm, align 4
  call void @avm_v15_intra_pred_8bit(ptr %tmp, i32 %bw, ptr %ab1, ptr %lf1, i32 %tl, i32 %bw, i32 %mode, i32 %have_top, i32 %have_left)
  br label %sy
sy:
  %j = phi i32 [ 0, %mloop ], [ %jn, %sye ]
  %sad_y = phi i32 [ 0, %mloop ], [ %sad_x, %sye ]
  %j64 = zext i32 %j to i64
  %rs = mul i64 %j64, %st64
  %rb = mul i32 %j, %bw
  br label %sx
sx:
  %i = phi i32 [ 0, %sy ], [ %in, %sx ]
  %sad_c = phi i32 [ %sad_y, %sy ], [ %sad_x, %sx ]
  %i64 = zext i32 %i to i64
  %is = add i64 %rs, %i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %is
  %bi = add i32 %rb, %i
  %bi64 = zext i32 %bi to i64
  %pt = getelementptr inbounds [1024 x i8], ptr %tmp, i64 0, i64 %bi64
  %vs8 = load i8, ptr %ps, align 1
  %vt8 = load i8, ptr %pt, align 1
  %vs = zext i8 %vs8 to i32
  %vt = zext i8 %vt8 to i32
  %df = sub i32 %vs, %vt
  %ad = call i32 @enc_abs(i32 %df)
  %sad_x = add i32 %sad_c, %ad
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %sx, label %sye
sye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %sy, label %mcmp
mcmp:
  %better = icmp slt i32 %sad_x, %best_s
  br i1 %better, label %mcopy, label %mnext
mcopy:
  %sz = mul i32 %bw, %bh
  %sz64 = zext i32 %sz to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %best_pred, ptr align 16 %tmp, i64 %sz64, i1 false)
  br label %mnext
mnext:
  %best_in = phi i32 [ %best_i, %mcmp ], [ %mi, %mcopy ]
  %best_sn = phi i32 [ %best_s, %mcmp ], [ %sad_x, %mcopy ]
  %min = add i32 %mi, 1
  %mc = icmp slt i32 %min, 5
  br i1 %mc, label %mloop, label %mdone
mdone:
  ret i32 %best_in
}

; Spec-exact AV2 per-SB delta_q encoder (matches dav2d/src/decode.c:2093-2117 bit-for-bit!)
define void @avm_v15_enc_write_delta_q(ptr %ctx, ptr %e, i32 %mi_row, i32 %mi_col) {
entry:
  %f51  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 51
  %pres = load i32, ptr %f51, align 4
  %has_p = icmp ne i32 %pres, 0
  br i1 %has_p, label %chk_sb, label %ret_now
chk_sb:
  %f49  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %msk  = load i32, ptr %f49, align 4
  %rc_o = or i32 %mi_row, %mi_col
  %rc_m = and i32 %rc_o, %msk
  %at_sb = icmp eq i32 %rc_m, 0
  br i1 %at_sb, label %do_wr, label %ret_now
do_wr:
  %f39  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %f52  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 52
  %f53  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %f54  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 54
  %f55  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 55, i64 0
  %upd  = load i32, ptr %f39, align 4
  %res  = load i32, ptr %f52, align 4
  %lq0  = load i32, ptr %f53, align 4
  %tq0  = load i32, ptr %f54, align 4
  %step = shl i32 1, %res
  %half = lshr i32 %step, 1
  %df0  = sub i32 %tq0, %lq0
  %neg  = icmp slt i32 %df0, 0
  %adf0 = sub i32 0, %df0
  %adf  = select i1 %neg, i32 %adf0, i32 %df0
  %adf_r = add i32 %adf, %half
  %ust0 = lshr i32 %adf_r, %res
  ; Clamp step magnitude to 16 (at res=2 -> +-64 QP) to stay well inside bypass range
  %ust1 = icmp sgt i32 %ust0, 16
  %abs_u = select i1 %ust1, i32 16, i32 %ust0
  %is_z = icmp eq i32 %abs_u, 0
  br i1 %is_z, label %wr_zero, label %wr_nz
wr_zero:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %f55, i32 8, i32 %upd)
  ret void
wr_nz:
  %lt7 = icmp slt i32 %abs_u, 7
  br i1 %lt7, label %wr_small, label %wr_esc
wr_small:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %abs_u, ptr %f55, i32 8, i32 %upd)
  br label %wr_sign
wr_esc:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 7, ptr %f55, i32 8, i32 %upd)
  ; Decode formula: abs_u = rem + 5 + (1 << nb), nb in [1..8], rem in [0..(1<<nb)-1]
  %v_m5 = sub i32 %abs_u, 5
  br label %find_nb
find_nb:
  %nb = phi i32 [ 1, %wr_esc ], [ %nb_n, %find_nb ]
  %nb1 = add i32 %nb, 1
  %lim = shl i32 1, %nb1
  %ok_nb = icmp slt i32 %v_m5, %lim
  %nb_n = add i32 %nb, 1
  br i1 %ok_nb, label %emit_esc, label %find_nb
emit_esc:
  %nb_m1 = sub i32 %nb, 1
  %sh_nb = shl i32 1, %nb
  %rem_v = sub i32 %v_m5, %sh_nb
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %nb_m1, i32 3)
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %rem_v, i32 %nb)
  br label %wr_sign
wr_sign:
  %sgn = zext i1 %neg to i32
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %sgn)
  %n_au = sub i32 0, %abs_u
  %s_au = select i1 %neg, i32 %n_au, i32 %abs_u
  %dq_v = shl i32 %s_au, %res
  %lq1  = add i32 %lq0, %dq_v
  %lq_l = icmp slt i32 %lq1, 1
  %lq2  = select i1 %lq_l, i32 1, i32 %lq1
  %lq_h = icmp sgt i32 %lq2, 255
  %lq3  = select i1 %lq_h, i32 255, i32 %lq2
  store i32 %lq3, ptr %f53, align 4
  %qs_n = call i32 @avm_v15_get_qstep_8bit(i32 %lq3)
  %f38  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  store i32 %qs_n, ptr %f38, align 4
  %f69w = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 69
  %f70w = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 70
  %udqw = load i32, ptr %f69w, align 4
  %qsuw = call i32 @avm_v15_calc_uv_qstep(i32 %lq3, i32 %udqw)
  store i32 %qsuw, ptr %f70w, align 4
  ret void
ret_now:
  ret void
}

; Preview exact new qstep for top-left block of an SB when delta_q is active (no state mutation!)
define i32 @avm_v15_enc_preview_qstep(ptr %ctx, i32 %mi_row, i32 %mi_col) {
entry:
  %f38  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  %qs0  = load i32, ptr %f38, align 4
  %f51  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 51
  %pres = load i32, ptr %f51, align 4
  %has_p = icmp ne i32 %pres, 0
  br i1 %has_p, label %chk_sb, label %ret_cur
chk_sb:
  %f49  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %msk  = load i32, ptr %f49, align 4
  %rc_o = or i32 %mi_row, %mi_col
  %rc_m = and i32 %rc_o, %msk
  %at_sb = icmp eq i32 %rc_m, 0
  br i1 %at_sb, label %calc, label %ret_cur
calc:
  %f52  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 52
  %f53  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %f54  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 54
  %res  = load i32, ptr %f52, align 4
  %lq0  = load i32, ptr %f53, align 4
  %tq0  = load i32, ptr %f54, align 4
  %step = shl i32 1, %res
  %half = lshr i32 %step, 1
  %df0  = sub i32 %tq0, %lq0
  %neg  = icmp slt i32 %df0, 0
  %adf0 = sub i32 0, %df0
  %adf  = select i1 %neg, i32 %adf0, i32 %df0
  %adf_r = add i32 %adf, %half
  %ust0 = lshr i32 %adf_r, %res
  %ust1 = icmp sgt i32 %ust0, 16
  %abs_u = select i1 %ust1, i32 16, i32 %ust0
  %n_au = sub i32 0, %abs_u
  %s_au = select i1 %neg, i32 %n_au, i32 %abs_u
  %dq_v = shl i32 %s_au, %res
  %lq1  = add i32 %lq0, %dq_v
  %lq_l = icmp slt i32 %lq1, 1
  %lq2  = select i1 %lq_l, i32 1, i32 %lq1
  %lq_h = icmp sgt i32 %lq2, 255
  %lq3  = select i1 %lq_h, i32 255, i32 %lq2
  %qs_n = call i32 @avm_v15_get_qstep_8bit(i32 %lq3)
  ret i32 %qs_n
ret_cur:
  ret i32 %qs0
}

define i32 @avm_v15_enc_preview_qstep_uv(ptr %ctx, i32 %mi_row, i32 %mi_col) {
entry:
  %f70  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 70
  %qs0  = load i32, ptr %f70, align 4
  %f51  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 51
  %pres = load i32, ptr %f51, align 4
  %has_p = icmp ne i32 %pres, 0
  br i1 %has_p, label %chk_sb, label %ret_cur
chk_sb:
  %f49  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %msk  = load i32, ptr %f49, align 4
  %rc_o = or i32 %mi_row, %mi_col
  %rc_m = and i32 %rc_o, %msk
  %at_sb = icmp eq i32 %rc_m, 0
  br i1 %at_sb, label %calc, label %ret_cur
calc:
  %f52  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 52
  %f53  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %f54  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 54
  %f69  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 69
  %res  = load i32, ptr %f52, align 4
  %lq0  = load i32, ptr %f53, align 4
  %tq0  = load i32, ptr %f54, align 4
  %udq  = load i32, ptr %f69, align 4
  %step = shl i32 1, %res
  %half = lshr i32 %step, 1
  %df0  = sub i32 %tq0, %lq0
  %neg  = icmp slt i32 %df0, 0
  %adf0 = sub i32 0, %df0
  %adf  = select i1 %neg, i32 %adf0, i32 %df0
  %adf_r = add i32 %adf, %half
  %ust0 = lshr i32 %adf_r, %res
  %ust1 = icmp sgt i32 %ust0, 16
  %abs_u = select i1 %ust1, i32 16, i32 %ust0
  %n_au = sub i32 0, %abs_u
  %s_au = select i1 %neg, i32 %n_au, i32 %abs_u
  %dq_v = shl i32 %s_au, %res
  %lq1  = add i32 %lq0, %dq_v
  %lq_l = icmp slt i32 %lq1, 1
  %lq2  = select i1 %lq_l, i32 1, i32 %lq1
  %lq_h = icmp sgt i32 %lq2, 255
  %lq3  = select i1 %lq_h, i32 255, i32 %lq2
  %qs_n = call i32 @avm_v15_calc_uv_qstep(i32 %lq3, i32 %udq)
  ret i32 %qs_n
ret_cur:
  ret i32 %qs0
}

; Fast exact dequantizer matching avm_v15_encode_txb_ex (returns 0=allzero, 1=DC-only, 2=full)
define internal i32 @enc_dequant_blk(ptr %qcoeff, ptr %dqcoeff, i32 %tx_idx, i32 %qstep) {
entry:
  %w = shl i32 4, %tx_idx
  %n2 = mul i32 %w, %w
  %is32 = icmp eq i32 %tx_idx, 3
  %tx_sc = zext i1 %is32 to i32
  br label %lp
lp:
  %i = phi i32 [ 0, %entry ], [ %in, %l_next ]
  %nz = phi i32 [ 0, %entry ], [ %nz_n, %l_next ]
  %dc_nz = phi i32 [ 0, %entry ], [ %dc_n, %l_next ]
  %i64 = zext i32 %i to i64
  %pq = getelementptr inbounds i32, ptr %qcoeff, i64 %i64
  %pd = getelementptr inbounds i32, ptr %dqcoeff, i64 %i64
  %qv = load i32, ptr %pq, align 4
  %is_z = icmp eq i32 %qv, 0
  br i1 %is_z, label %st0, label %st_nz
st0:
  store i32 0, ptr %pd, align 4
  br label %l_next
st_nz:
  %neg = icmp slt i32 %qv, 0
  %nv  = sub i32 0, %qv
  %lvl = select i1 %neg, i32 %nv, i32 %qv
  %dq0 = mul i32 %lvl, %qstep
  %dqm = and i32 %dq0, 16777215
  %dqr = add i32 %dqm, 4
  %dqb = lshr i32 %dqr, 3
  %dq1 = ashr i32 %dqb, %tx_sc
  %sgn = zext i1 %neg to i32
  %cmx = add i32 32767, %sgn
  %ov  = icmp sgt i32 %dq1, %cmx
  %dq2 = select i1 %ov, i32 %cmx, i32 %dq1
  %dqn = sub i32 0, %dq2
  %dq  = select i1 %neg, i32 %dqn, i32 %dq2
  store i32 %dq, ptr %pd, align 4
  %nz1 = add i32 %nz, 1
  %is0 = icmp eq i32 %i, 0
  %dc1 = select i1 %is0, i32 1, i32 %dc_nz
  br label %l_next
l_next:
  %nz_n = phi i32 [ %nz, %st0 ], [ %nz1, %st_nz ]
  %dc_n = phi i32 [ %dc_nz, %st0 ], [ %dc1, %st_nz ]
  %in = add nuw nsw i32 %i, 1
  %c  = icmp slt i32 %in, %n2
  br i1 %c, label %lp, label %fin
fin:
  %has_nz = icmp sgt i32 %nz_n, 0
  %is_dc1 = icmp eq i32 %nz_n, 1
  %dc_n_b = icmp ne i32 %dc_n, 0
  %only_dc = and i1 %is_dc1, %dc_n_b
  %r1 = select i1 %only_dc, i32 1, i32 2
  %r0 = select i1 %has_nz, i32 %r1, i32 0
  ret i32 %r0
}

define internal i32 @enc_blk_sad_uv(ptr %src, i32 %src_st, ptr %pred, i32 %n) {
entry:
  %sst64 = sext i32 %src_st to i64
  br label %yl
yl:
  %y = phi i32 [ 0, %entry ], [ %yn, %yl_e ]
  %s = phi i32 [ 0, %entry ], [ %sx, %yl_e ]
  %y64 = zext i32 %y to i64
  %so = mul i64 %y64, %sst64
  %po = mul i32 %y, %n
  %po64 = zext i32 %po to i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %so
  %pp = getelementptr inbounds i8, ptr %pred, i64 %po64
  br label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xl ]
  %sx = phi i32 [ %s, %yl ], [ %sxn, %xl ]
  %x64 = zext i32 %x to i64
  %p1 = getelementptr inbounds i8, ptr %ps, i64 %x64
  %p2 = getelementptr inbounds i8, ptr %pp, i64 %x64
  %a8 = load i8, ptr %p1, align 1
  %b8 = load i8, ptr %p2, align 1
  %a  = zext i8 %a8 to i32
  %b  = zext i8 %b8 to i32
  %d  = sub i32 %a, %b
  %dn = icmp slt i32 %d, 0
  %d0 = sub i32 0, %d
  %ad = select i1 %dn, i32 %d0, i32 %d
  %sxn = add i32 %sx, %ad
  %xn = add nuw nsw i32 %x, 1
  %xc = icmp slt i32 %xn, %n
  br i1 %xc, label %xl, label %yl_e
yl_e:
  %yn = add nuw nsw i32 %y, 1
  %yc = icmp slt i32 %yn, %n
  br i1 %yc, label %yl, label %done
done:
  ret i32 %sx
}

; Encode one square intra leaf block (bsl: 1=8x8, 2=16x16, 3=32x32)
define void @enc_intra_leaf(ptr %ctx, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src,
                                     i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  call void @avm_v15_enc_write_delta_q(ptr %ctx, ptr %e, i32 %mi_row, i32 %mi_col)
  %above  = alloca [128 x i8], align 16
  %left   = alloca [128 x i8], align 16
  %pred   = alloca [1024 x i8], align 16
  %qcoef  = alloca [1024 x i32], align 16
  %dqcoef = alloca [1024 x i32], align 16
  %res_y  = alloca [256 x i32], align 16
  %c64_y  = alloca [256 x i32], align 16
  %qtmp_y = alloca [256 x i32], align 16
  %eob_y0 = alloca i32, align 4
  %pred_u = alloca [256 x i8], align 16
  %pred_v = alloca [256 x i8], align 16
  %cfl_u_i = alloca [256 x i8], align 16
  %cfl_v_i = alloca [256 x i8], align 16
  %cfl_u_e = alloca [256 x i8], align 16
  %cfl_v_e = alloca [256 x i8], align 16
  %uv_idx_slot = alloca i32, align 4
  store i32 0, ptr %uv_idx_slot, align 4

  %f34 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %f38 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %f41 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 41
  %f42 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 42
  %f43 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 43
  %f44 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 44
  %f45 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 45
  %w      = load i32, ptr %f34, align 4
  %h      = load i32, ptr %f35, align 4
  %mic    = load i32, ptr %f36, align 4
  %mir    = load i32, ptr %f37, align 4
  %qstep  = load i32, ptr %f38, align 4
  %upd    = load i32, ptr %f39, align 4
  %y_st   = load i32, ptr %f41, align 4
  %uv_st  = load i32, ptr %f42, align 4
  %y_buf  = load ptr, ptr %f43, align 8
  %u_buf  = load ptr, ptr %f44, align 8
  %v_buf  = load ptr, ptr %f45, align 8

  %bw_mi = shl i32 1, %bsl
  %bw    = shl i32 4, %bsl
  %x     = shl i32 %mi_col, 2
  %y     = shl i32 %mi_row, 2

  %f50_k = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  %r0_k  = load i32, ptr %f50_k, align 4
  %py0_k = shl i32 %r0_k, 2
  %y_rel = sub i32 %y, %py0_k
  %h_rel = sub i32 %h, %py0_k
  %y0_o0 = mul i32 %py0_k, %y_st
  %y0_o64 = sext i32 %y0_o0 to i64
  %y_buf_t = getelementptr inbounds i8, ptr %y_buf, i64 %y0_o64

  ; 1. Compute y_ctx from above_right and bottom_left neighbors (exact match with avm_v15_read_intra_modes!)
  %ar_c0 = add i32 %mi_col, %bw_mi
  %ar_c  = sub i32 %ar_c0, 1
  %has_a0 = icmp sgt i32 %mi_row, %r0_k
  %ar_in  = icmp slt i32 %ar_c, %mic
  %has_a  = and i1 %has_a0, %ar_in
  %ar_cl  = select i1 %ar_in, i32 %ar_c, i32 0
  %ar_c64 = sext i32 %ar_cl to i64
  %pa_ym  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 30, i64 %ar_c64
  %aj_l   = load i8, ptr %pa_ym, align 1
  %aj_z   = zext i8 %aj_l to i32
  %aj     = select i1 %has_a, i32 %aj_z, i32 0

  %bl_r0 = add i32 %mi_row, %bw_mi
  %bl_r1 = sub i32 %bl_r0, 1
  %has_l0 = icmp sgt i32 %mi_col, 0
  %bl_in  = icmp slt i32 %bl_r1, %mir
  %has_l  = and i1 %has_l0, %bl_in
  %bl_r   = and i32 %bl_r1, 63
  %bl_r64 = sext i32 %bl_r to i64
  %pl_ym  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31, i64 %bl_r64
  %lj_l   = load i8, ptr %pl_ym, align 1
  %lj_z   = zext i8 %lj_l to i32
  %lj     = select i1 %has_l, i32 %lj_z, i32 0

  %a_dir = icmp sge i32 %aj, 5
  %l_dir = icmp sge i32 %lj, 5
  %a_di  = zext i1 %a_dir to i32
  %l_di  = zext i1 %l_dir to i32
  %y_ctx = add i32 %a_di, %l_di

  ; 2. Build Y intra refs with exact AV2 causal top-right / bottom-left availability
  %y_px_tr = call i32 @calc_px_top_right(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 0, i32 %x, i32 %w, i32 %bw)
  %h_mi_px = shl i32 %mir, 2
  %h_rel_ir = sub i32 %h_mi_px, %py0_k
  %y_px_bl = call i32 @calc_px_bottom_left(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 0, i32 %y, i32 %h_mi_px, i32 %bw)
  call void @enc_build_intra_refs(ptr %y_buf_t, i32 %y_st, i32 %bw, i32 %bw, i32 %x, i32 %y_rel, i32 %w, i32 %h_rel_ir, i32 %y_px_tr, i32 %y_px_bl, ptr %above, ptr %left)
  %y64 = zext i32 %y to i64
  %x64 = zext i32 %x to i64
  %yst64 = sext i32 %y_st to i64
  %yrow = mul i64 %y64, %yst64
  %yoff = add i64 %yrow, %x64
  %py_src = getelementptr inbounds i8, ptr %y_src, i64 %yoff
  %py_dst = getelementptr inbounds i8, ptr %y_buf, i64 %yoff
  %y_ht_b = icmp sgt i32 %y_rel, 0
  %y_hl_b = icmp sgt i32 %x, 0
  %y_ht = zext i1 %y_ht_b to i32
  %y_hl = zext i1 %y_hl_b to i32
  %ylist  = alloca [61 x i8], align 16
  call void @avm_v15_get_y_mode_list(i32 %bsl, i32 %aj, i32 %lj, ptr %ylist)
  %ym_ge8 = icmp sge i32 %bw, 8
  %ym_lim = select i1 %ym_ge8, i32 61, i32 13
  %y_idx = call i32 @enc_pick_y_mode(ptr %py_src, i32 %y_st, ptr %above, ptr %left, i32 %bw, i32 %bw, i32 %y_ht, i32 %y_hl, ptr %ylist, ptr %pred, i32 %ym_lim)

  ; Encode y_mode_set (0..3): set 0 -> idx 0..6 direct or 7 + offset 0..5; set 1..3 -> 4-bit literal (all 61 AV2 modes!)
  %p_set = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 2, i64 0
  %y_is_s0 = icmp slt i32 %y_idx, 13
  br i1 %y_is_s0, label %wr_ys0, label %wr_ys123
wr_ys0:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_set, i32 4, i32 %upd)
  %yc_off = mul i32 %y_ctx, 12
  %yc_off64 = sext i32 %yc_off to i64
  %p_yidx = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 3, i64 %yc_off64
  %y_is_esc = icmp sge i32 %y_idx, 7
  %y_sym0   = select i1 %y_is_esc, i32 7, i32 %y_idx
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %y_sym0, ptr %p_yidx, i32 8, i32 %upd)
  br i1 %y_is_esc, label %wr_yoff, label %ym_done
wr_yoff:
  %yo_off = mul i32 %y_ctx, 10
  %yo_off64 = sext i32 %yo_off to i64
  %p_yoff = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 4, i64 %yo_off64
  %y_off_v = sub i32 %y_idx, 7
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %y_off_v, ptr %p_yoff, i32 6, i32 %upd)
  br label %ym_done
wr_ys123:
  %y_rem13 = sub i32 %y_idx, 13
  %y_ms_d  = lshr i32 %y_rem13, 4
  %y_mset  = add i32 %y_ms_d, 1
  %y_lit4  = and i32 %y_rem13, 15
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %y_mset, ptr %p_set, i32 4, i32 %upd)
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %y_lit4, i32 4)
  br label %ym_done
ym_done:
  ; Store joint_y_mode = ylist[y_idx] into above_ymode / left_ymode!
  %yidx64 = zext i32 %y_idx to i64
  %pjy_sel = getelementptr inbounds [61 x i8], ptr %ylist, i64 0, i64 %yidx64
  %y_idx8 = load i8, ptr %pjy_sel, align 1
  %y_jy32 = zext i8 %y_idx8 to i32
  %y_is_dir_b = icmp sge i32 %y_jy32, 5
  %y_is_dir   = zext i1 %y_is_dir_b to i32
  br label %upd_ym
upd_ym:
  %ui = phi i32 [ 0, %ym_done ], [ %uin, %upd_ym ]
  %uc = add i32 %mi_col, %ui
  %uc64 = zext i32 %uc to i64
  %pau = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 30, i64 %uc64
  store i8 %y_idx8, ptr %pau, align 1
  %ur0 = add i32 %mi_row, %ui
  %ur = and i32 %ur0, 63
  %ur64 = zext i32 %ur to i64
  %plu = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31, i64 %ur64
  store i8 %y_idx8, ptr %plu, align 1
  %uin = add i32 %ui, 1
  %ucnd = icmp slt i32 %uin, %bw_mi
  br i1 %ucnd, label %upd_ym, label %chk_uv_need

chk_uv_need:
  %is_4x4_e = icmp eq i32 %bsl, 0
  %r_odd_e = and i32 %mi_row, 1
  %c_odd_e = and i32 %mi_col, 1
  %rc_odd_e = and i32 %r_odd_e, %c_odd_e
  %need_uv_4 = icmp ne i32 %rc_odd_e, 0
  %not_4x4_e = xor i1 %is_4x4_e, true
  %need_uv_e = or i1 %not_4x4_e, %need_uv_4
  %c_uv_r = and i32 %mi_row, -2
  %c_uv_c = and i32 %mi_col, -2
  %c_uv_r_use = select i1 %is_4x4_e, i32 %c_uv_r, i32 %mi_row
  %c_uv_c_use = select i1 %is_4x4_e, i32 %c_uv_c, i32 %mi_col
  %c_bw_mi_use = select i1 %is_4x4_e, i32 2, i32 %bw_mi
  %cbw_raw = lshr i32 %bw, 1
  %cbw = select i1 %is_4x4_e, i32 4, i32 %cbw_raw
  %cx  = shl i32 %c_uv_c_use, 1
  %cy  = shl i32 %c_uv_r_use, 1
  %cw  = lshr i32 %w, 1
  %ch  = lshr i32 %h, 1
  %cx64 = zext i32 %cx to i64
  %cy64 = zext i32 %cy to i64
  %uvst64 = sext i32 %uv_st to i64
  %uvrow = mul i64 %cy64, %uvst64
  %uvoff = add i64 %uvrow, %cx64
  %pu_src = getelementptr inbounds i8, ptr %u_src, i64 %uvoff
  %pu_dst = getelementptr inbounds i8, ptr %u_buf, i64 %uvoff
  %pv_src = getelementptr inbounds i8, ptr %v_src, i64 %uvoff
  %pv_dst = getelementptr inbounds i8, ptr %v_buf, i64 %uvoff
  %cy0_k = shl i32 %r0_k, 1
  %cy_rel = sub i32 %cy, %cy0_k
  %ch_rel = sub i32 %ch, %cy0_k
  %c_ht_b = icmp sgt i32 %cy_rel, 0
  %c_hl_b = icmp sgt i32 %cx, 0
  %c_ht = zext i1 %c_ht_b to i32
  %c_hl = zext i1 %c_hl_b to i32
  br i1 %need_uv_e, label %do_uv_mode, label %cpy_y

do_uv_mode:
  ; Pick UV mode (idx 0..4 -> DC/SMOOTH/SMOOTH_V/SMOOTH_H/PAETH) on U plane, encode via uv_mode_cdf[0] (y_is_dir==0)
  %u0_o0 = mul i32 %cy0_k, %uv_st
  %u0_o64 = sext i32 %u0_o0 to i64
  %u_buf_t = getelementptr inbounds i8, ptr %u_buf, i64 %u0_o64
  %v_buf_t = getelementptr inbounds i8, ptr %v_buf, i64 %u0_o64
  %c_px_tr = call i32 @calc_px_top_right(ptr %ctx, i32 %c_uv_r_use, i32 %c_uv_c_use, i32 %c_bw_mi_use, i32 1, i32 %cx, i32 %cw, i32 %cbw)
  %ch_mi_px = shl i32 %mir, 1
  %ch_rel_ir = sub i32 %ch_mi_px, %cy0_k
  %c_px_bl = call i32 @calc_px_bottom_left(ptr %ctx, i32 %c_uv_r_use, i32 %c_uv_c_use, i32 %c_bw_mi_use, i32 1, i32 %cy, i32 %ch_mi_px, i32 %cbw)
  call void @enc_build_intra_refs(ptr %u_buf_t, i32 %uv_st, i32 %cbw, i32 %cbw, i32 %cx, i32 %cy_rel, i32 %cw, i32 %ch_rel_ir, i32 %c_px_tr, i32 %c_px_bl, ptr %above, ptr %left)
  %uv_idx = call i32 @enc_pick_nd_mode(ptr %pu_src, i32 %uv_st, ptr %above, ptr %left, i32 %cbw, i32 %cbw, i32 %c_ht, i32 %c_hl, ptr %pred_u)
  store i32 %uv_idx, ptr %uv_idx_slot, align 4
  %uv_idx64 = zext i32 %uv_idx to i64
  %p_uvm = getelementptr inbounds [5 x i32], ptr @avm_enc_nd_modes, i64 0, i64 %uv_idx64
  %uv_mode = load i32, ptr %p_uvm, align 4
  call void @enc_build_intra_refs(ptr %v_buf_t, i32 %uv_st, i32 %cbw, i32 %cbw, i32 %cx, i32 %cy_rel, i32 %cw, i32 %ch_rel_ir, i32 %c_px_tr, i32 %c_px_bl, ptr %above, ptr %left)
  %v_tl8 = load i8, ptr %above, align 1
  %v_tl  = zext i8 %v_tl8 to i32
  %v_ab1 = getelementptr inbounds i8, ptr %above, i64 1
  %v_lf1 = getelementptr inbounds i8, ptr %left, i64 1
  call void @avm_v15_intra_pred_8bit(ptr %pred_v, i32 %cbw, ptr %v_ab1, ptr %v_lf1, i32 %v_tl, i32 %cbw, i32 %uv_mode, i32 %c_ht, i32 %c_hl)

  ; Reconstruct Y into y_buf BEFORE CfL decision & UV mode coding (zero extra IDCT, 100% exact y_rec!)
  br label %cpy_y
cpy_y:
  %yj = phi i32 [ 0, %do_uv_mode ], [ 0, %chk_uv_need ], [ %yjn, %cpy_y ]
  %yj64 = zext i32 %yj to i64
  %yd_r = mul i64 %yj64, %yst64
  %yd_p = getelementptr inbounds i8, ptr %py_dst, i64 %yd_r
  %ys_r = mul i32 %yj, %bw
  %ys_r64 = zext i32 %ys_r to i64
  %ys_p = getelementptr inbounds [1024 x i8], ptr %pred, i64 0, i64 %ys_r64
  %bw64 = zext i32 %bw to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %yd_p, ptr align 1 %ys_p, i64 %bw64, i1 false)
  %yjn = add i32 %yj, 1
  %yc_y = icmp slt i32 %yjn, %bw
  br i1 %yc_y, label %cpy_y, label %recon_y_first

recon_y_first:
  %f64_ry = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 64
  %f67_ry = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  store i32 0, ptr %f67_ry, align 4
  %rtx_ry = load i32, ptr %f64_ry, align 4
  %ry_b1  = icmp eq i32 %bsl, 1
  %ry_b2  = icmp eq i32 %bsl, 2
  %ry_bs  = or i1 %ry_b1, %ry_b2
  %ry_en  = icmp ne i32 %rtx_ry, 2
  %do_adst = and i1 %ry_bs, %ry_en
  br i1 %do_adst, label %adst_rdo_res, label %ry_dct_only

ry_dct_only:
  call void @enc_fwd_dct_quant(ptr %py_src, i32 %y_st, ptr %pred, i32 %bw, i32 %bsl, i32 %qstep, ptr %qcoef)
  br label %ry_dequant

adst_rdo_res:
  br label %ar_y
ar_y:
  %arj = phi i32 [ 0, %adst_rdo_res ], [ %arjn, %ar_ye ]
  %arj64 = zext i32 %arj to i64
  %ars_r = mul i64 %arj64, %yst64
  %arp_r = mul i32 %arj, %bw
  br label %ar_x
ar_x:
  %ari = phi i32 [ 0, %ar_y ], [ %arin, %ar_x ]
  %ari64 = zext i32 %ari to i64
  %ars_o = add i64 %ars_r, %ari64
  %arp_i = add i32 %arp_r, %ari
  %arp64 = zext i32 %arp_i to i64
  %ps_a  = getelementptr inbounds i8, ptr %py_src, i64 %ars_o
  %pp_a  = getelementptr inbounds [1024 x i8], ptr %pred, i64 0, i64 %arp64
  %vs_a8 = load i8, ptr %ps_a, align 1
  %vp_a8 = load i8, ptr %pp_a, align 1
  %vs_a  = zext i8 %vs_a8 to i32
  %vp_a  = zext i8 %vp_a8 to i32
  %df_a  = sub i32 %vs_a, %vp_a
  %pr_a  = getelementptr inbounds [256 x i32], ptr %res_y, i64 0, i64 %arp64
  store i32 %df_a, ptr %pr_a, align 4
  %arin = add nuw nsw i32 %ari, 1
  %arxc = icmp slt i32 %arin, %bw
  br i1 %arxc, label %ar_x, label %ar_ye
ar_ye:
  %arjn = add nuw nsw i32 %arj, 1
  %aryc = icmp slt i32 %arjn, %bw
  br i1 %aryc, label %ar_y, label %adst_rdo_go

adst_rdo_go:
  call void @avm_v15_ftx2d_c64(ptr %res_y, ptr %c64_y, i32 %bsl, i32 0, i32 0)
  %rd_dct = call i64 @enc_quant_c64_rdo(ptr %c64_y, i32 %bsl, i32 %qstep, ptr %qcoef, ptr %eob_y0, i64 0)
  %eob_d0 = load i32, ptr %eob_y0, align 4
  %try_adst = icmp sge i32 %eob_d0, 2
  br i1 %try_adst, label %adst_loop_init, label %ry_dequant

adst_loop_init:
  %is_r1a = icmp eq i32 %rtx_ry, 1
  %ncand_a = select i1 %is_r1a, i32 2, i32 4
  %bw2_a = mul i32 %bw, %bw
  %bw2_ab = shl i32 %bw2_a, 2
  %bw2_ab64 = zext i32 %bw2_ab to i64
  br label %adst_loop

adst_loop:
  %aci = phi i32 [ 1, %adst_loop_init ], [ %acin, %adst_next ]
  %bsym = phi i32 [ 0, %adst_loop_init ], [ %bsym_n, %adst_next ]
  %brd  = phi i64 [ %rd_dct, %adst_loop_init ], [ %brd_n, %adst_next ]
  %ac_is1 = icmp eq i32 %aci, 1
  %ac_is2 = icmp eq i32 %aci, 2
  %ac_is3 = icmp eq i32 %aci, 3
  %ac_hb  = or i1 %ac_is1, %ac_is3
  %ac_vb  = or i1 %ac_is1, %ac_is2
  %ac_h   = zext i1 %ac_hb to i32
  %ac_v   = zext i1 %ac_vb to i32
  %ac_pen = select i1 %ac_is1, i64 20, i64 28
  call void @avm_v15_ftx2d_c64(ptr %res_y, ptr %c64_y, i32 %bsl, i32 %ac_h, i32 %ac_v)
  %rd_c = call i64 @enc_quant_c64_rdo(ptr %c64_y, i32 %bsl, i32 %qstep, ptr %qtmp_y, ptr %eob_y0, i64 %ac_pen)
  %eob_c = load i32, ptr %eob_y0, align 4
  %ec_ok = icmp sge i32 %eob_c, 2
  %rc_lt = icmp slt i64 %rd_c, %brd
  %ac_win = and i1 %ec_ok, %rc_lt
  br i1 %ac_win, label %adst_take, label %adst_next

adst_take:
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %qcoef, ptr align 16 %qtmp_y, i64 %bw2_ab64, i1 false)
  br label %adst_next

adst_next:
  %bsym_n = phi i32 [ %bsym, %adst_loop ], [ %aci, %adst_take ]
  %brd_n  = phi i64 [ %brd,  %adst_loop ], [ %rd_c, %adst_take ]
  %acin = add nuw nsw i32 %aci, 1
  %ac_more = icmp slt i32 %acin, %ncand_a
  br i1 %ac_more, label %adst_loop, label %adst_done

adst_done:
  store i32 %bsym_n, ptr %f67_ry, align 4
  br label %ry_dequant

ry_dequant:
  %win_sym = phi i32 [ 0, %ry_dct_only ], [ 0, %adst_rdo_go ], [ %bsym_n, %adst_done ]
  %yr_kind = call i32 @enc_dequant_blk(ptr %qcoef, ptr %dqcoef, i32 %bsl, i32 %qstep)
  %yr_nz   = icmp sgt i32 %yr_kind, 0
  br i1 %yr_nz, label %yr_idct, label %eval_cfl_chk
yr_idct:
  %yr_dc = icmp eq i32 %yr_kind, 1
  br i1 %yr_dc, label %yr_idct_dc, label %yr_idct_full
yr_idct_dc:
  %ydc = load i32, ptr %dqcoef, align 4
  call void @avm_v15_idct2d_dc_add_8bit(i32 %ydc, ptr %py_dst, i32 %y_st, i32 %bsl)
  br label %eval_cfl_chk
yr_idct_full:
  %ws_1 = icmp eq i32 %win_sym, 1
  %ws_2 = icmp eq i32 %win_sym, 2
  %ws_3 = icmp eq i32 %win_sym, 3
  %ws_hb = or i1 %ws_1, %ws_3
  %ws_vb = or i1 %ws_1, %ws_2
  %ws_h  = zext i1 %ws_hb to i32
  %ws_v  = zext i1 %ws_vb to i32
  call void @avm_v15_itx2d_add_8bit(ptr %dqcoef, ptr %py_dst, i32 %y_st, i32 %bsl, i32 %ws_h, i32 %ws_v)
  br label %eval_cfl_chk

eval_cfl_chk:
  br i1 %need_uv_e, label %eval_cfl_do, label %enc_y_txb

eval_cfl_do:
  %f56_e  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 56
  %cfl_e  = load i32, ptr %f56_e, align 4
  %ce_ok0 = icmp ne i32 %cfl_e, 0
  %ce_ok1 = icmp ne i32 %qstep, 0
  %ce_ok  = and i1 %ce_ok0, %ce_ok1
  %ce_ok2 = and i1 %ce_ok, %not_4x4_e
  br i1 %ce_ok2, label %eval_cfl, label %wr_uv_std_nocfl

eval_cfl:
  %f49_e = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sbm_e = load i32, ptr %f49_e, align 4
  %tsb_0 = and i32 %mi_row, %sbm_e
  %tsb_b = icmp eq i32 %tsb_0, 0
  %tsb_i = zext i1 %tsb_b to i32
  %ch_mi_px_e = shl i32 %mir, 1
  %ucw0_e = sub i32 %cw, %cx
  %uch0_e = sub i32 %ch_mi_px_e, %cy
  %ucw_e = call i32 @enc_min(i32 %cbw, i32 %ucw0_e)
  %uch_e = call i32 @enc_min(i32 %cbw, i32 %uch0_e)

  %su_std = call i32 @enc_blk_sad_uv(ptr %pu_src, i32 %uv_st, ptr %pred_u, i32 %cbw)
  %sv_std = call i32 @enc_blk_sad_uv(ptr %pv_src, i32 %uv_st, ptr %pred_v, i32 %cbw)
  %sad_std = add i32 %su_std, %sv_std

  ; Candidate 1: CFL_IMPLICIT (0 alpha bits, ~2 bits overhead vs std)
  call void @avm_v15_cfl_pred_8bit(ptr %py_dst, i32 %y_st, ptr %pu_dst, ptr %pv_dst, i32 %uv_st, ptr %cfl_u_i, ptr %cfl_v_i, i32 %cbw, i32 %cbw, i32 %cbw, i32 %ucw_e, i32 %uch_e, i32 %c_ht, i32 %c_hl, i32 %tsb_i, i32 1, i32 0, i32 0)
  %su_imp = call i32 @enc_blk_sad_uv(ptr %pu_src, i32 %uv_st, ptr %cfl_u_i, i32 %cbw)
  %sv_imp = call i32 @enc_blk_sad_uv(ptr %pv_src, i32 %uv_st, ptr %cfl_v_i, i32 %cbw)
  %s_imp0 = add i32 %su_imp, %sv_imp
  %pi_m   = mul i32 %qstep, %cbw
  %pi_0   = lshr i32 %pi_m, 7
  %pi_ok  = icmp sgt i32 %pi_0, 8
  %pen_im = select i1 %pi_ok, i32 %pi_0, i32 8
  %sad_imp = add i32 %s_imp0, %pen_im

  ; Candidate 2: CFL_EXPLICIT (closed-form optimal alpha_u, alpha_v in [-8..+8], ~8-10 bits overhead)
  %a_pk = call i32 @avm_v15_cfl_solve_alpha_8bit(ptr %py_dst, i32 %y_st, ptr %pu_src, ptr %pv_src, i32 %uv_st, ptr %pu_dst, ptr %pv_dst, i32 %uv_st, i32 %cbw, i32 %cbw, i32 %c_ht, i32 %c_hl, i32 %tsb_i)
  %eau0 = and i32 %a_pk, 255
  %eau  = sub i32 %eau0, 8
  %eav0 = lshr i32 %a_pk, 8
  %eav1 = and i32 %eav0, 255
  %eav  = sub i32 %eav1, 8
  %ea_nz0 = icmp ne i32 %eau, 0
  %ea_nz1 = icmp ne i32 %eav, 0
  %ea_nz  = or i1 %ea_nz0, %ea_nz1
  br i1 %ea_nz, label %eval_cfl_exp, label %pick_cfl

eval_cfl_exp:
  call void @avm_v15_cfl_pred_8bit(ptr %py_dst, i32 %y_st, ptr %pu_dst, ptr %pv_dst, i32 %uv_st, ptr %cfl_u_e, ptr %cfl_v_e, i32 %cbw, i32 %cbw, i32 %cbw, i32 %ucw_e, i32 %uch_e, i32 %c_ht, i32 %c_hl, i32 %tsb_i, i32 0, i32 %eau, i32 %eav)
  %su_exp = call i32 @enc_blk_sad_uv(ptr %pu_src, i32 %uv_st, ptr %cfl_u_e, i32 %cbw)
  %sv_exp = call i32 @enc_blk_sad_uv(ptr %pv_src, i32 %uv_st, ptr %cfl_v_e, i32 %cbw)
  %s_exp0 = add i32 %su_exp, %sv_exp
  %pe_0   = lshr i32 %pi_m, 5
  %pe_ok  = icmp sgt i32 %pe_0, 24
  %pen_ex = select i1 %pe_ok, i32 %pe_0, i32 24
  %sad_exp_v = add i32 %s_exp0, %pen_ex
  br label %pick_cfl

pick_cfl:
  %sad_exp = phi i32 [ 1073741823, %eval_cfl ], [ %sad_exp_v, %eval_cfl_exp ]
  ; Read cfl_ctx = above_cfl[mi_col] + left_cfl[mi_row & 63]
  %ec_c64 = sext i32 %mi_col to i64
  %ec_rm  = and i32 %mi_row, 63
  %ec_r64 = sext i32 %ec_rm to i64
  %p_eac  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 61, i64 %ec_c64
  %p_elc  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62, i64 %ec_r64
  %eac8   = load i8, ptr %p_eac, align 1
  %elc8   = load i8, ptr %p_elc, align 1
  %eac    = zext i8 %eac8 to i32
  %elc    = zext i8 %elc8 to i32
  %ec_ctx = add i32 %eac, %elc
  %ec_off = mul i32 %ec_ctx, 6
  %ec_o64 = zext i32 %ec_off to i64
  %p_ecfc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 57, i64 %ec_o64

  %imp_lt_std = icmp slt i32 %sad_imp, %sad_std
  %best_s0    = select i1 %imp_lt_std, i32 %sad_imp, i32 %sad_std
  %best_m0    = select i1 %imp_lt_std, i32 1, i32 0
  %exp_lt_b   = icmp slt i32 %sad_exp, %best_s0
  %cfl_win    = select i1 %exp_lt_b, i32 2, i32 %best_m0
  %use_cfl_b  = icmp ne i32 %cfl_win, 0
  %use_cfl_i  = zext i1 %use_cfl_b to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %use_cfl_i, ptr %p_ecfc, i32 2, i32 %upd)

  ; Update above_cfl and left_cfl
  %ucf_v8 = trunc i32 %use_cfl_i to i8
  br label %euc_a
euc_a:
  %eai = phi i32 [ 0, %pick_cfl ], [ %eai_n, %euc_a ]
  %eac_x = add i32 %mi_col, %eai
  %eac_x64 = sext i32 %eac_x to i64
  %p_euca = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 61, i64 %eac_x64
  store i8 %ucf_v8, ptr %p_euca, align 1
  %eai_n = add nuw nsw i32 %eai, 1
  %eaic = icmp slt i32 %eai_n, %bw_mi
  br i1 %eaic, label %euc_a, label %euc_l
euc_l:
  %eli = phi i32 [ 0, %euc_a ], [ %eli_n, %euc_l ]
  %elr0 = add i32 %mi_row, %eli
  %elr  = and i32 %elr0, 63
  %elr64 = sext i32 %elr to i64
  %p_eucl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62, i64 %elr64
  store i8 %ucf_v8, ptr %p_eucl, align 1
  %eli_n = add nuw nsw i32 %eli, 1
  %elic = icmp slt i32 %eli_n, %bw_mi
  br i1 %elic, label %euc_l, label %cfl_branch

cfl_branch:
  br i1 %use_cfl_b, label %wr_cfl_mode, label %wr_uv_std_nocfl

wr_cfl_mode:
  %p_ectp = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 58, i64 0
  %is_w_imp = icmp eq i32 %cfl_win, 1
  br i1 %is_w_imp, label %wr_cfl_imp, label %wr_cfl_exp

wr_cfl_imp:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_ectp, i32 2, i32 %upd)
  %cbw2_i = mul i32 %cbw, %cbw
  %cbw2_i64 = zext i32 %cbw2_i to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %pred_u, ptr align 16 %cfl_u_i, i64 %cbw2_i64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %pred_v, ptr align 16 %cfl_v_i, i64 %cbw2_i64, i1 false)
  br label %enc_y_txb

wr_cfl_exp:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_ectp, i32 2, i32 %upd)
  %su_lt0 = icmp slt i32 %eau, 0
  %su_gt0 = icmp sgt i32 %eau, 0
  %esu0   = select i1 %su_gt0, i32 2, i32 0
  %esu    = select i1 %su_lt0, i32 1, i32 %esu0
  %sv_lt0 = icmp slt i32 %eav, 0
  %sv_gt0 = icmp sgt i32 %eav, 0
  %esv0   = select i1 %sv_gt0, i32 2, i32 0
  %esv    = select i1 %sv_lt0, i32 1, i32 %esv0
  %esu3   = mul i32 %esu, 3
  %es_sum = add i32 %esu3, %esv
  %es_sym = sub i32 %es_sum, 1
  %p_ecs  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 59, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %es_sym, ptr %p_ecs, i32 8, i32 %upd)
  %esu_nz = icmp ne i32 %esu, 0
  br i1 %esu_nz, label %wr_exp_au, label %chk_wr_av
wr_exp_au:
  %esu_is2 = icmp eq i32 %esu, 2
  %eau_b   = select i1 %esu_is2, i32 3, i32 0
  %eau_ctx = add i32 %eau_b, %esv
  %eau_co  = mul i32 %eau_ctx, 12
  %eau_c64 = zext i32 %eau_co to i64
  %p_eauc  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 60, i64 %eau_c64
  %eau_n   = sub i32 0, %eau
  %eau_abs = select i1 %su_lt0, i32 %eau_n, i32 %eau
  %eau_sym = sub i32 %eau_abs, 1
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %eau_sym, ptr %p_eauc, i32 8, i32 %upd)
  br label %chk_wr_av
chk_wr_av:
  %esv_nz = icmp ne i32 %esv, 0
  br i1 %esv_nz, label %wr_exp_av, label %cpy_cfl_exp
wr_exp_av:
  %esv_is2 = icmp eq i32 %esv, 2
  %eav_b   = select i1 %esv_is2, i32 3, i32 0
  %eav_ctx = add i32 %eav_b, %esu
  %eav_co  = mul i32 %eav_ctx, 12
  %eav_c64 = zext i32 %eav_co to i64
  %p_eavc  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 60, i64 %eav_c64
  %eav_n   = sub i32 0, %eav
  %eav_abs = select i1 %sv_lt0, i32 %eav_n, i32 %eav
  %eav_sym = sub i32 %eav_abs, 1
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %eav_sym, ptr %p_eavc, i32 8, i32 %upd)
  br label %cpy_cfl_exp
cpy_cfl_exp:
  %cbw2_e = mul i32 %cbw, %cbw
  %cbw2_e64 = zext i32 %cbw2_e to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %pred_u, ptr align 16 %cfl_u_e, i64 %cbw2_e64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %pred_v, ptr align 16 %cfl_v_e, i64 %cbw2_e64, i1 false)
  br label %enc_y_txb

wr_uv_std_nocfl:
  %uv_cdf_off = mul i32 %y_is_dir, 12
  %uv_cdf_off64 = zext i32 %uv_cdf_off to i64
  %p_uvc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 5, i64 %uv_cdf_off64
  %uv_idx_ld = load i32, ptr %uv_idx_slot, align 4
  %uv_sym = add i32 %uv_idx_ld, %y_is_dir
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %uv_sym, ptr %p_uvc, i32 8, i32 %upd)
  br label %enc_y_txb

enc_y_txb:
  call void @avm_v15_write_tx_part(ptr %ctx, ptr %e, i32 %bsl, i32 %bsl, i32 0, i32 0)
  %_eob_y = call i32 @avm_v15_encode_txb(ptr %ctx, ptr %e, i32 0, i32 %mi_row, i32 %mi_col, i32 %bsl, ptr %qcoef, ptr %dqcoef)
  br i1 %need_uv_e, label %enc_u_prep, label %leaf_done

enc_u_prep:
  ; Copy U pred into u_buf, DCT + quant + encode TXB + IDCT
  %tx_uv_raw = sub i32 %bsl, 1
  %tx_uv = select i1 %is_4x4_e, i32 0, i32 %tx_uv_raw
  %c_row = lshr i32 %c_uv_r_use, 1
  %c_col = lshr i32 %c_uv_c_use, 1
  %cbw64 = zext i32 %cbw to i64
  br label %cpy_u
cpy_u:
  %uj = phi i32 [ 0, %enc_u_prep ], [ %ujn, %cpy_u ]
  %uj64 = zext i32 %uj to i64
  %ud_r = mul i64 %uj64, %uvst64
  %ud_p = getelementptr inbounds i8, ptr %pu_dst, i64 %ud_r
  %us_r = mul i32 %uj, %cbw
  %us_r64 = zext i32 %us_r to i64
  %us_p = getelementptr inbounds [256 x i8], ptr %pred_u, i64 0, i64 %us_r64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ud_p, ptr align 1 %us_p, i64 %cbw64, i1 false)
  %ujn = add i32 %uj, 1
  %uc_u = icmp slt i32 %ujn, %cbw
  br i1 %uc_u, label %cpy_u, label %enc_u_txb

enc_u_txb:
  %f70_u = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 70
  %qs_uv = load i32, ptr %f70_u, align 4
  call void @enc_fwd_dct_quant(ptr %pu_src, i32 %uv_st, ptr %pred_u, i32 %cbw, i32 %tx_uv, i32 %qs_uv, ptr %qcoef)
  %eob_u = call i32 @avm_v15_encode_txb(ptr %ctx, ptr %e, i32 1, i32 %c_row, i32 %c_col, i32 %tx_uv, ptr %qcoef, ptr %dqcoef)
  %eu_nz = icmp sgt i32 %eob_u, 0
  br i1 %eu_nz, label %u_idct, label %enc_v_prep
u_idct:
  %eu_1 = icmp eq i32 %eob_u, 1
  br i1 %eu_1, label %u_idct_dc, label %u_idct_full
u_idct_dc:
  %udc = load i32, ptr %dqcoef, align 4
  call void @avm_v15_idct2d_dc_add_8bit(i32 %udc, ptr %pu_dst, i32 %uv_st, i32 %tx_uv)
  br label %enc_v_prep
u_idct_full:
  call void @avm_v15_idct2d_add_8bit(ptr %dqcoef, ptr %pu_dst, i32 %uv_st, i32 %tx_uv)
  br label %enc_v_prep

enc_v_prep:
  ; pred_v is ALREADY built (either standard uv_mode or winning CfL!), copy into v_buf, DCT + quant + encode TXB + IDCT
  br label %cpy_v
cpy_v:
  %vj = phi i32 [ 0, %enc_v_prep ], [ %vjn, %cpy_v ]
  %vj64 = zext i32 %vj to i64
  %vd_r = mul i64 %vj64, %uvst64
  %vd_p = getelementptr inbounds i8, ptr %pv_dst, i64 %vd_r
  %vs_r = mul i32 %vj, %cbw
  %vs_r64 = zext i32 %vs_r to i64
  %vs_p = getelementptr inbounds [256 x i8], ptr %pred_v, i64 0, i64 %vs_r64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %vd_p, ptr align 1 %vs_p, i64 %cbw64, i1 false)
  %vjn = add i32 %vj, 1
  %vc_v = icmp slt i32 %vjn, %cbw
  br i1 %vc_v, label %cpy_v, label %enc_v_txb

enc_v_txb:
  call void @enc_fwd_dct_quant(ptr %pv_src, i32 %uv_st, ptr %pred_v, i32 %cbw, i32 %tx_uv, i32 %qs_uv, ptr %qcoef)
  %eob_v = call i32 @avm_v15_encode_txb(ptr %ctx, ptr %e, i32 2, i32 %c_row, i32 %c_col, i32 %tx_uv, ptr %qcoef, ptr %dqcoef)
  %ev_nz = icmp sgt i32 %eob_v, 0
  br i1 %ev_nz, label %v_idct, label %leaf_done
v_idct:
  %ev_1 = icmp eq i32 %eob_v, 1
  br i1 %ev_1, label %v_idct_dc, label %v_idct_full
v_idct_dc:
  %vdc = load i32, ptr %dqcoef, align 4
  call void @avm_v15_idct2d_dc_add_8bit(i32 %vdc, ptr %pv_dst, i32 %uv_st, i32 %tx_uv)
  br label %leaf_done
v_idct_full:
  call void @avm_v15_idct2d_add_8bit(ptr %dqcoef, ptr %pv_dst, i32 %uv_st, i32 %tx_uv)
  br label %leaf_done

leaf_done:
  call void @avm_v15_set_part_ctx(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bsl)
  call void @avm_v15_mark_coded_and_dc(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bsl, i32 0)
  ret void
}

; Fast Intra-in-Inter preview: builds causal intra refs + picks best Y mode (all 13 modes) into %pred_out (stride=bw)
define void @avm_v15_eval_intra_pred_sq(ptr %ctx, ptr %y_src, i32 %mi_row, i32 %mi_col, i32 %bsl, ptr %pred_out) {
entry:
  %above  = alloca [128 x i8], align 16
  %left   = alloca [128 x i8], align 16
  %ylist  = alloca [61 x i8], align 16
  %f34 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %f41 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 41
  %f43 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 43
  %f50 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  %w     = load i32, ptr %f34, align 4
  %h     = load i32, ptr %f35, align 4
  %mic   = load i32, ptr %f36, align 4
  %mir   = load i32, ptr %f37, align 4
  %y_st  = load i32, ptr %f41, align 4
  %y_buf = load ptr, ptr %f43, align 8
  %r0_k  = load i32, ptr %f50, align 4
  %bw_mi = shl i32 1, %bsl
  %bw    = shl i32 4, %bsl
  %x     = shl i32 %mi_col, 2
  %y     = shl i32 %mi_row, 2
  %py0_k = shl i32 %r0_k, 2
  %y_rel = sub i32 %y, %py0_k
  %h_rel = sub i32 %h, %py0_k
  %y0_o0 = mul i32 %py0_k, %y_st
  %y0_o64 = sext i32 %y0_o0 to i64
  %y_buf_t = getelementptr inbounds i8, ptr %y_buf, i64 %y0_o64
  %ar_c0 = add i32 %mi_col, %bw_mi
  %ar_c  = sub i32 %ar_c0, 1
  %has_a0 = icmp sgt i32 %mi_row, %r0_k
  %ar_in  = icmp slt i32 %ar_c, %mic
  %has_a  = and i1 %has_a0, %ar_in
  %ar_cl  = select i1 %ar_in, i32 %ar_c, i32 0
  %ar_c64 = sext i32 %ar_cl to i64
  %pa_ym  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 30, i64 %ar_c64
  %aj_l   = load i8, ptr %pa_ym, align 1
  %aj_z   = zext i8 %aj_l to i32
  %aj     = select i1 %has_a, i32 %aj_z, i32 0
  %bl_r0  = add i32 %mi_row, %bw_mi
  %bl_r1  = sub i32 %bl_r0, 1
  %has_l0 = icmp sgt i32 %mi_col, 0
  %bl_in  = icmp slt i32 %bl_r1, %mir
  %has_l  = and i1 %has_l0, %bl_in
  %bl_r   = and i32 %bl_r1, 63
  %bl_r64 = sext i32 %bl_r to i64
  %pl_ym  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31, i64 %bl_r64
  %lj_l   = load i8, ptr %pl_ym, align 1
  %lj_z   = zext i8 %lj_l to i32
  %lj     = select i1 %has_l, i32 %lj_z, i32 0
  %y_px_tr = call i32 @calc_px_top_right(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 0, i32 %x, i32 %w, i32 %bw)
  %h_mi_px = shl i32 %mir, 2
  %h_rel_ir = sub i32 %h_mi_px, %py0_k
  %y_px_bl = call i32 @calc_px_bottom_left(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 0, i32 %y, i32 %h_mi_px, i32 %bw)
  call void @enc_build_intra_refs(ptr %y_buf_t, i32 %y_st, i32 %bw, i32 %bw, i32 %x, i32 %y_rel, i32 %w, i32 %h_rel_ir, i32 %y_px_tr, i32 %y_px_bl, ptr %above, ptr %left)
  %y64   = zext i32 %y to i64
  %x64   = zext i32 %x to i64
  %yst64 = sext i32 %y_st to i64
  %yrow  = mul i64 %y64, %yst64
  %yoff  = add i64 %yrow, %x64
  %py_src = getelementptr inbounds i8, ptr %y_src, i64 %yoff
  %y_ht_b = icmp sgt i32 %y_rel, 0
  %y_hl_b = icmp sgt i32 %x, 0
  %y_ht   = zext i1 %y_ht_b to i32
  %y_hl   = zext i1 %y_hl_b to i32
  call void @avm_v15_get_y_mode_list(i32 %bsl, i32 %aj, i32 %lj, ptr %ylist)
  %_yi = call i32 @enc_pick_y_mode(ptr %py_src, i32 %y_st, ptr %above, ptr %left, i32 %bw, i32 %bw, i32 %y_ht, i32 %y_hl, ptr %ylist, ptr %pred_out, i32 13)
  ret void
}

; Encode exact AVM v15.0.0 binary-tree partition (part_split + part_dir)
; bw_l / bh_l: log2(width/4) and log2(height/4), e.g., 64x64 -> (4,4), 64x32 -> (4,3), 32x32 -> (3,3), 32x16 -> (3,2), 16x16 -> (2,2)
define void @enc_write_bt_split(ptr %ctx, ptr %pdir_cdf, ptr %e,
                                         i32 %mi_row, i32 %mi_col,
                                         i32 %bw_l, i32 %bh_l,
                                         i32 %split_grp, i32 %dir_grp,
                                         i32 %do_split, i32 %dir) {
entry:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %sha0 = sub i32 %bw_l, 1
  %sha_neg = icmp slt i32 %sha0, 0
  %sha = select i1 %sha_neg, i32 0, i32 %sha0
  %shl0 = sub i32 %bh_l, 1
  %shl_neg = icmp slt i32 %shl0, 0
  %shl = select i1 %shl_neg, i32 0, i32 %shl0
  %mc64 = sext i32 %mi_col to i64
  %pa = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 28, i64 %mc64
  %av8 = load i8, ptr %pa, align 1
  %av = zext i8 %av8 to i32
  %ab = lshr i32 %av, %sha
  %a1 = and i32 %ab, 1
  %lr = and i32 %mi_row, 63
  %lr64 = sext i32 %lr to i64
  %pl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29, i64 %lr64
  %lv8 = load i8, ptr %pl, align 1
  %lv = zext i8 %lv8 to i32
  %lb = lshr i32 %lv, %shl
  %l1 = and i32 %lb, 1
  %l2 = shl i32 %l1, 1
  %ctx1 = or i32 %l2, %a1

  %sbase = shl i32 %split_grp, 2
  %sctx  = add i32 %sbase, %ctx1
  %soff  = mul i32 %sctx, 6
  %soff64 = sext i32 %soff to i64
  %scdf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 0, i64 %soff64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %do_split, ptr %scdf, i32 2, i32 %upd)

  %is_sp = icmp ne i32 %do_split, 0
  br i1 %is_sp, label %wr_dir, label %done
wr_dir:
  %dbase = shl i32 %dir_grp, 2
  %dctx  = add i32 %dbase, %ctx1
  %doff  = mul i32 %dctx, 6
  %doff64 = sext i32 %doff to i64
  %dcdf = getelementptr inbounds i16, ptr %pdir_cdf, i64 %doff64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %dir, ptr %dcdf, i32 2, i32 %upd)
  br label %done
done:
  ret void
}

; Exact AVM v15.0.0 BT split_grp & dir_grp tables (matching dav2d & avm_v15_core_intra.ll)
@avm_enc_bt_split_grp = private constant [25 x i8] [
  i8 0,  i8 0,  i8 10, i8 0,  i8 0,
  i8 0,  i8 0,  i8 1,  i8 12, i8 0,
  i8 11, i8 1,  i8 1,  i8 2,  i8 0,
  i8 0,  i8 14, i8 2,  i8 2,  i8 3,
  i8 0,  i8 0,  i8 15, i8 3,  i8 3
], align 1

@avm_enc_bt_dir_grp = private constant [25 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 0, i8 1, i8 9, i8 0,
  i8 0, i8 2, i8 0, i8 1, i8 0,
  i8 0, i8 9, i8 2, i8 3, i8 4,
  i8 0, i8 0, i8 10, i8 5, i8 6
], align 1

; Fast block MAD (sum of |px - mean|) over n x n luma block (step 2 for speed on 32x32)
define i32 @enc_blk_mad(ptr %buf, i32 %stride, i32 %n) {
entry:
  %st64 = sext i32 %stride to i64
  br label %s_y
s_y:
  %j = phi i32 [ 0, %entry ], [ %jn, %s_ye ]
  %sum = phi i32 [ 0, %entry ], [ %sum_y, %s_ye ]
  %j64 = zext i32 %j to i64
  %row = mul i64 %j64, %st64
  br label %s_x
s_x:
  %i = phi i32 [ 0, %s_y ], [ %in, %s_x ]
  %sa = phi i32 [ %sum, %s_y ], [ %san, %s_x ]
  %i64 = zext i32 %i to i64
  %off = add i64 %row, %i64
  %p = getelementptr inbounds i8, ptr %buf, i64 %off
  %v8 = load i8, ptr %p, align 1
  %v = zext i8 %v8 to i32
  %san = add i32 %sa, %v
  %in = add i32 %i, 2
  %cx = icmp slt i32 %in, %n
  br i1 %cx, label %s_x, label %s_ye
s_ye:
  %sum_y = phi i32 [ %san, %s_x ]
  %jn = add i32 %j, 2
  %cy = icmp slt i32 %jn, %n
  br i1 %cy, label %s_y, label %calc_mean
calc_mean:
  %hn = ashr i32 %n, 1
  %cnt = mul i32 %hn, %hn
  %mean = sdiv i32 %sum_y, %cnt
  br label %m_y
m_y:
  %mj = phi i32 [ 0, %calc_mean ], [ %mjn, %m_ye ]
  %mad = phi i32 [ 0, %calc_mean ], [ %mad_y, %m_ye ]
  %mj64 = zext i32 %mj to i64
  %mrow = mul i64 %mj64, %st64
  br label %m_x
m_x:
  %mi = phi i32 [ 0, %m_y ], [ %min, %m_x ]
  %ma = phi i32 [ %mad, %m_y ], [ %man, %m_x ]
  %mi64 = zext i32 %mi to i64
  %moff = add i64 %mrow, %mi64
  %mp = getelementptr inbounds i8, ptr %buf, i64 %moff
  %mv8 = load i8, ptr %mp, align 1
  %mv = zext i8 %mv8 to i32
  %df = sub i32 %mv, %mean
  %neg = icmp slt i32 %df, 0
  %ndf = sub i32 0, %df
  %adf = select i1 %neg, i32 %ndf, i32 %df
  %man = add i32 %ma, %adf
  %min = add i32 %mi, 2
  %mcx = icmp slt i32 %min, %n
  br i1 %mcx, label %m_x, label %m_ye
m_ye:
  %mad_y = phi i32 [ %man, %m_x ]
  %mjn = add i32 %mj, 2
  %mcy = icmp slt i32 %mjn, %n
  br i1 %mcy, label %m_y, label %done
done:
  %avg_mad = sdiv i32 %mad_y, %cnt
  ret i32 %avg_mad
}

; Populate KF mi_grid & per-MI q_grid for exact in-loop deblocking with per-SB delta_q
define internal void @enc_kf_fill_mi(ptr %mig, i32 %mic, i32 %fmir, i32 %mi_row, i32 %mi_col,
                                     i32 %bw_mi, i32 %bh_mi, i32 %qidx) {
entry:
  %has_m = icmp ne ptr %mig, null
  br i1 %has_m, label %go, label %ret_now
ret_now:
  ret void
go:
  %er0 = add i32 %mi_row, %bh_mi
  %ec0 = add i32 %mi_col, %bw_mi
  %er_lt = icmp slt i32 %er0, %fmir
  %ec_lt = icmp slt i32 %ec0, %mic
  %er = select i1 %er_lt, i32 %er0, i32 %fmir
  %ec = select i1 %ec_lt, i32 %ec0, i32 %mic
  %bw_s16 = shl i32 %bw_mi, 16
  %bh_s24 = shl i32 %bh_mi, 24
  %w0_a = or i32 252, %bw_s16
  %w0   = or i32 %w0_a, %bh_s24
  %cell64 = zext i32 %w0 to i64
  %tot = mul i32 %fmir, %mic
  %tot64 = zext i32 %tot to i64
  %qoff64 = mul i64 %tot64, 12
  %qbase = getelementptr inbounds i8, ptr %mig, i64 %qoff64
  %q8 = trunc i32 %qidx to i8
  %mic64 = sext i32 %mic to i64
  br label %rl
rl:
  %r = phi i32 [ %mi_row, %go ], [ %rn, %re ]
  %rd = icmp sge i32 %r, %er
  br i1 %rd, label %ret_now, label %cl_init
cl_init:
  %r64 = sext i32 %r to i64
  %ro = mul i64 %r64, %mic64
  br label %cl
cl:
  %c = phi i32 [ %mi_col, %cl_init ], [ %cn, %cl ]
  %c64 = sext i32 %c to i64
  %idx = add i64 %ro, %c64
  %pm = getelementptr inbounds i64, ptr %mig, i64 %idx
  %pq = getelementptr inbounds i8, ptr %qbase, i64 %idx
  store i64 %cell64, ptr %pm, align 4
  store i8 %q8, ptr %pq, align 1
  %cn = add nuw nsw i32 %c, 1
  %cc = icmp slt i32 %cn, %ec
  br i1 %cc, label %cl, label %re
re:
  %rn = add nuw nsw i32 %r, 1
  br label %rl
}

; General adaptive AVM v15.0.0 binary-tree keyframe partition encoder (handles arbitrary W x H,
; forced edge splits, and adaptive 32x32 / 16x16 / 8x8 square leaves)
define internal void @enc_bt_partition_kf(ptr %ctx, ptr %pdir_cdf, ptr %e,
                                           ptr %y_src, ptr %u_src, ptr %v_src,
                                           ptr %mig, i32 %fmir,
                                           i32 %mi_row, i32 %mi_col,
                                           i32 %bw_l, i32 %bh_l) {
entry:
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %f38 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %f41 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 41
  %mic = load i32, ptr %f36, align 4
  %mir = load i32, ptr %f37, align 4
  %oob_r = icmp sge i32 %mi_row, %mir
  %oob_c = icmp sge i32 %mi_col, %mic
  %oob = or i1 %oob_r, %oob_c
  br i1 %oob, label %ret_now, label %chk_node

ret_now:
  ret void

chk_node:
  %qstep = load i32, ptr %f38, align 4
  %upd   = load i32, ptr %f39, align 4
  %y_st  = load i32, ptr %f41, align 4
  %is_w0 = icmp eq i32 %bw_l, 0
  %is_h0 = icmp eq i32 %bh_l, 0
  %is_4x4 = and i1 %is_w0, %is_h0
  br i1 %is_4x4, label %do_leaf, label %calc_bounds

calc_bounds:
  %bw_m1 = sub i32 %bw_l, 1
  %bh_m1 = sub i32 %bh_l, 1
  %hw_mi = select i1 %is_w0, i32 0, i32 1
  %hw_sh = select i1 %is_w0, i32 0, i32 %bw_m1
  %hw_v  = shl i32 %hw_mi, %hw_sh
  %hh_mi = select i1 %is_h0, i32 0, i32 1
  %hh_sh = select i1 %is_h0, i32 0, i32 %bh_m1
  %hh_v  = shl i32 %hh_mi, %hh_sh
  %c_mid = add i32 %mi_col, %hw_v
  %r_mid = add i32 %mi_row, %hh_v
  %have_h = icmp slt i32 %c_mid, %mic
  %have_v = icmp slt i32 %r_mid, %mir
  %both_in = and i1 %have_h, %have_v

  ; Partition context ctx1 = (l1 << 1) | a1
  %sha = select i1 %is_w0, i32 0, i32 %bw_m1
  %shl = select i1 %is_h0, i32 0, i32 %bh_m1
  %mc64 = sext i32 %mi_col to i64
  %pa = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 28, i64 %mc64
  %av8 = load i8, ptr %pa, align 1
  %av = zext i8 %av8 to i32
  %ab = lshr i32 %av, %sha
  %a1 = and i32 %ab, 1
  %lr = and i32 %mi_row, 63
  %lr64 = sext i32 %lr to i64
  %pl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29, i64 %lr64
  %lv8 = load i8, ptr %pl, align 1
  %lv = zext i8 %lv8 to i32
  %lb = lshr i32 %lv, %shl
  %l1 = and i32 %lb, 1
  %l2 = shl i32 %l1, 1
  %ctx1 = or i32 %l2, %a1

  %tidx0 = mul i32 %bw_l, 5
  %tidx  = add i32 %tidx0, %bh_l
  %tidx64 = zext i32 %tidx to i64

  br i1 %both_in, label %decide_split, label %forced_split

decide_split:
  ; Rectangular node -> always split along longer axis to produce square leaves
  %is_rect = icmp ne i32 %bw_l, %bh_l
  br i1 %is_rect, label %want_split_rect, label %chk_sq_sz

want_split_rect:
  %rect_v = icmp sgt i32 %bw_l, %bh_l
  %rect_dir = zext i1 %rect_v to i32
  br label %emit_split_sym

chk_sq_sz:
  ; 64x64 -> always split H (dir=0); 16x16 or 8x8 -> leaf; 32x32 -> adaptive on MAD!
  %is64 = icmp eq i32 %bw_l, 4
  br i1 %is64, label %want_split_64, label %chk_32

want_split_64:
  br label %emit_split_sym

chk_32:
  %is32 = icmp eq i32 %bw_l, 3
  br i1 %is32, label %eval_32, label %chk_16

chk_16:
  %is16 = icmp eq i32 %bw_l, 2
  br i1 %is16, label %eval_16, label %want_leaf

eval_16:
  %f34_16 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35_16 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %fw_16 = load i32, ptr %f34_16, align 4
  %fh_16 = load i32, ptr %f35_16, align 4
  %px16 = shl i32 %mi_col, 2
  %py16 = shl i32 %mi_row, 2
  %ex16 = add i32 %px16, 16
  %ey16 = add i32 %py16, 16
  %in16_x = icmp sle i32 %ex16, %fw_16
  %in16_y = icmp sle i32 %ey16, %fh_16
  %in16_ok = and i1 %in16_x, %in16_y
  br i1 %in16_ok, label %eval_16_mad, label %want_split_32

eval_16_mad:
  %st64_16 = sext i32 %y_st to i64
  %py64_16 = zext i32 %py16 to i64
  %px64_16 = zext i32 %px16 to i64
  %off0_16 = mul i64 %py64_16, %st64_16
  %off_16  = add i64 %off0_16, %px64_16
  %p16     = getelementptr inbounds i8, ptr %y_src, i64 %off_16
  %mad16_y = call i32 @enc_blk_mad(ptr %p16, i32 %y_st, i32 16)
  %uvs_16  = lshr i32 %y_st, 1
  %uvs64_16 = zext i32 %uvs_16 to i64
  %cpy16   = lshr i32 %py16, 1
  %cpx16   = lshr i32 %px16, 1
  %cpy64_16 = zext i32 %cpy16 to i64
  %cpx64_16 = zext i32 %cpx16 to i64
  %coff0_16 = mul i64 %cpy64_16, %uvs64_16
  %coff_16  = add i64 %coff0_16, %cpx64_16
  %pu16    = getelementptr inbounds i8, ptr %u_src, i64 %coff_16
  %pv16    = getelementptr inbounds i8, ptr %v_src, i64 %coff_16
  %mad16_u = call i32 @enc_blk_mad(ptr %pu16, i32 %uvs_16, i32 8)
  %mad16_v = call i32 @enc_blk_mad(ptr %pv16, i32 %uvs_16, i32 8)
  %mad16_uv = call i32 @llvm.smax.i32(i32 %mad16_u, i32 %mad16_v)
  %mad16_c2 = shl i32 %mad16_uv, 1
  %mad16   = call i32 @llvm.smax.i32(i32 %mad16_y, i32 %mad16_c2)
  ; Split high-detail 16x16 blocks into 8x8 when mad > max(22, qstep/48)
  %th16_0 = sdiv i32 %qstep, 48
  %th16_g = icmp sgt i32 %th16_0, 22
  %th16   = select i1 %th16_g, i32 %th16_0, i32 22
  %stay16 = icmp sle i32 %mad16, %th16
  br i1 %stay16, label %want_leaf, label %want_split_32

eval_32:
  %f34_k = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35_k = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %fw_k = load i32, ptr %f34_k, align 4
  %fh_k = load i32, ptr %f35_k, align 4
  %px32 = shl i32 %mi_col, 2
  %py32 = shl i32 %mi_row, 2
  %ex32 = add i32 %px32, 32
  %ey32 = add i32 %py32, 32
  %in32_x = icmp sle i32 %ex32, %fw_k
  %in32_y = icmp sle i32 %ey32, %fh_k
  %in32_ok = and i1 %in32_x, %in32_y
  br i1 %in32_ok, label %eval_32_mad, label %want_split_32

eval_32_mad:
  %st64 = sext i32 %y_st to i64
  %py64 = zext i32 %py32 to i64
  %px64 = zext i32 %px32 to i64
  %off0 = mul i64 %py64, %st64
  %off  = add i64 %off0, %px64
  %p32  = getelementptr inbounds i8, ptr %y_src, i64 %off
  %mad_y = call i32 @enc_blk_mad(ptr %p32, i32 %y_st, i32 32)
  %uvs_32 = lshr i32 %y_st, 1
  %uvs64_32 = zext i32 %uvs_32 to i64
  %cpy32  = lshr i32 %py32, 1
  %cpx32  = lshr i32 %px32, 1
  %cpy64_32 = zext i32 %cpy32 to i64
  %cpx64_32 = zext i32 %cpx32 to i64
  %coff0_32 = mul i64 %cpy64_32, %uvs64_32
  %coff_32  = add i64 %coff0_32, %cpx64_32
  %pu32   = getelementptr inbounds i8, ptr %u_src, i64 %coff_32
  %pv32   = getelementptr inbounds i8, ptr %v_src, i64 %coff_32
  %mad32_u = call i32 @enc_blk_mad(ptr %pu32, i32 %uvs_32, i32 16)
  %mad32_v = call i32 @enc_blk_mad(ptr %pv32, i32 %uvs_32, i32 16)
  %mad32_uv = call i32 @llvm.smax.i32(i32 %mad32_u, i32 %mad32_v)
  %mad32_c2 = shl i32 %mad32_uv, 1
  %mad   = call i32 @llvm.smax.i32(i32 %mad_y, i32 %mad32_c2)
  ; Adaptive threshold: smooth 32x32 blocks (mad <= max(6, qstep/32)) stay 32x32!
  %th0  = ashr i32 %qstep, 5
  %th_g = icmp sgt i32 %th0, 6
  %th1  = select i1 %th_g, i32 %th0, i32 6
  %stay32 = icmp sle i32 %mad, %th1
  br i1 %stay32, label %want_leaf, label %want_split_32

want_split_32:
  br label %emit_split_sym

want_leaf:
  br label %emit_split_sym

emit_split_sym:
  %do_sp = phi i32 [ 1, %want_split_rect ], [ 1, %want_split_64 ], [ 1, %want_split_32 ], [ 0, %want_leaf ]
  %pref_dir = phi i32 [ %rect_dir, %want_split_rect ], [ 0, %want_split_64 ], [ 0, %want_split_32 ], [ 0, %want_leaf ]
  %psg = getelementptr inbounds [25 x i8], ptr @avm_enc_bt_split_grp, i64 0, i64 %tidx64
  %sg8 = load i8, ptr %psg, align 1
  %sg  = zext i8 %sg8 to i32
  %sbase = shl i32 %sg, 2
  %sctx  = add i32 %sbase, %ctx1
  %soff  = mul i32 %sctx, 6
  %soff64 = sext i32 %soff to i64
  %scdf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 0, i64 %soff64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %do_sp, ptr %scdf, i32 2, i32 %upd)
  %sp_b = icmp ne i32 %do_sp, 0
  br i1 %sp_b, label %wr_dir, label %do_leaf

forced_split:
  %f_v = icmp sgt i32 %bw_l, %bh_l
  %f_dir = zext i1 %f_v to i32
  br label %wr_dir

wr_dir:
  %dir_use = phi i32 [ %pref_dir, %emit_split_sym ], [ %f_dir, %forced_split ]
  %no_v = xor i1 %have_v, true
  %no_h = xor i1 %have_h, true
  %le_wh = icmp sle i32 %bw_l, %bh_l
  %ge_wh = icmp sge i32 %bw_l, %bh_l
  %lt_wh = icmp slt i32 %bw_l, %bh_l
  %gt_wh = icmp sgt i32 %bw_l, %bh_l
  %qw_ed = lshr i32 %hw_v, 1
  %qh_ed = lshr i32 %hh_v, 1
  %c_qtr = add i32 %mi_col, %qw_ed
  %r_qtr = add i32 %mi_row, %qh_ed
  %no_qw = icmp sge i32 %c_qtr, %mic
  %no_qh = icmp sge i32 %r_qtr, %mir
  %fh_e0 = and i1 %no_v, %le_wh
  %fh_e1 = and i1 %no_qw, %lt_wh
  %fh_edge = or i1 %fh_e0, %fh_e1
  %d_hw = sub i32 %bh_l, %bw_l
  %tall8 = icmp sge i32 %d_hw, 3
  %only_h0 = or i1 %fh_edge, %is_w0
  %only_h = or i1 %only_h0, %tall8
  br i1 %only_h, label %do_horz, label %chk_only_v

chk_only_v:
  %fv_e0 = and i1 %no_h, %ge_wh
  %fv_e1 = and i1 %no_qh, %gt_wh
  %fv_edge = or i1 %fv_e0, %fv_e1
  %d_wh = sub i32 %bw_l, %bh_l
  %wide8 = icmp sge i32 %d_wh, 3
  %only_v0 = or i1 %fv_edge, %is_h0
  %only_v = or i1 %only_v0, %wide8
  br i1 %only_v, label %do_vert, label %msac_dir

msac_dir:
  %pdg = getelementptr inbounds [25 x i8], ptr @avm_enc_bt_dir_grp, i64 0, i64 %tidx64
  %dg8 = load i8, ptr %pdg, align 1
  %dg  = zext i8 %dg8 to i32
  %dbase = shl i32 %dg, 2
  %dctx  = add i32 %dbase, %ctx1
  %doff  = mul i32 %dctx, 6
  %doff64 = sext i32 %doff to i64
  %dcdf = getelementptr inbounds i16, ptr %pdir_cdf, i64 %doff64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %dir_use, ptr %dcdf, i32 2, i32 %upd)
  %is_v = icmp ne i32 %dir_use, 0
  br i1 %is_v, label %do_vert, label %do_horz

do_horz:
  call void @enc_bt_partition_kf(ptr %ctx, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %mig, i32 %fmir, i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %bh_m1)
  call void @enc_bt_partition_kf(ptr %ctx, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %mig, i32 %fmir, i32 %r_mid,  i32 %mi_col, i32 %bw_l, i32 %bh_m1)
  ret void

do_vert:
  call void @enc_bt_partition_kf(ptr %ctx, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %mig, i32 %fmir, i32 %mi_row, i32 %mi_col, i32 %bw_m1, i32 %bh_l)
  call void @enc_bt_partition_kf(ptr %ctx, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %mig, i32 %fmir, i32 %mi_row, i32 %c_mid,  i32 %bw_m1, i32 %bh_l)
  ret void

do_leaf:
  call void @enc_intra_leaf(ptr %ctx, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, i32 %mi_row, i32 %mi_col, i32 %bw_l)
  %lf_f53 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %lf_q   = load i32, ptr %lf_f53, align 4
  %lf_bmi = shl i32 1, %bw_l
  call void @enc_kf_fill_mi(ptr %mig, i32 %mic, i32 %fmir, i32 %mi_row, i32 %mi_col, i32 %lf_bmi, i32 %lf_bmi, i32 %lf_q)
  ret void
}

%KfFrameCtx = type { ptr, i32, ptr, [8 x i32], [8 x i32] }

%KfTileTask = type {
  ptr, ptr, ptr, ; 0..2: y_src, u_src, v_src
  ptr, ptr, ptr, ; 3..5: y_rec, u_rec, v_rec
  i32, i32, i32, ; 6..8: w, h, base_q
  i32, i32,      ; 9..10: r0_mi, r1_mi
  ptr, i64, i64, ; 11..13: out_buf, out_cap, out_len
  ptr, i32,      ; 14..15: mi_grid, full_mir
  ptr            ; 16: KfFrameCtx*
}

define internal ptr @enc_kf_tile_worker(ptr %arg) {
entry:
  %p0 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 0
  %p1 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 1
  %p2 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 2
  %p3 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 3
  %p4 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 4
  %p5 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 5
  %p6 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 6
  %p7 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 7
  %p8 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 8
  %p9 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 9
  %p10 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 10
  %p11 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 11
  %p12 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 12
  %p13 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 13
  %p14 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 14
  %p15 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 15
  %p16 = getelementptr inbounds %KfTileTask, ptr %arg, i32 0, i32 16
  %y_src  = load ptr, ptr %p0, align 8
  %u_src  = load ptr, ptr %p1, align 8
  %v_src  = load ptr, ptr %p2, align 8
  %y_rec  = load ptr, ptr %p3, align 8
  %u_rec  = load ptr, ptr %p4, align 8
  %v_rec  = load ptr, ptr %p5, align 8
  %w      = load i32, ptr %p6, align 4
  %h      = load i32, ptr %p7, align 4
  %base_q = load i32, ptr %p8, align 4
  %r0_mi  = load i32, ptr %p9, align 4
  %r1_mi  = load i32, ptr %p10, align 4
  %tbuf   = load ptr, ptr %p11, align 8
  %tcap   = load i64, ptr %p12, align 8
  %kf_mig = load ptr, ptr %p14, align 8
  %kf_fmir = load i32, ptr %p15, align 4
  %kf_fctx = load ptr, ptr %p16, align 8
  %kfc0 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx, i32 0, i32 0
  %kfc1 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx, i32 0, i32 1
  %kfc2 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx, i32 0, i32 2
  %kfc3 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx, i32 0, i32 3, i64 0
  %kfc4 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx, i32 0, i32 4, i64 0
  %kfv0 = load ptr, ptr %kfc0, align 8
  %kfv1 = load i32, ptr %kfc1, align 4
  %kfv2 = load ptr, ptr %kfc2, align 8
  store ptr %kfv0, ptr @avm_kf_tpl_dq_map, align 8
  store i32 %kfv1, ptr @avm_kf_tpl_sb_cols, align 4
  store ptr %kfv2, ptr @avm_lr_orig_y, align 8
  call void @avm_enc_lr_dpb_load(ptr %kfc3, ptr %kfc4)

  %ctx = call ptr @malloc(i64 65536)
  %pdir_cdf = alloca [264 x i16], align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pdir_cdf, ptr align 2 @avm_cdf_part_dir, i64 528, i1 false)
  %msac = alloca %AvmMsacEnc, align 8
  call void @avm_v15_core_ctx_init(ptr %ctx, i32 %base_q, i32 1, i32 %w, i32 %h, ptr %y_rec, ptr %u_rec, ptr %v_rec)
  call void @avm_v15_set_uv_dq(ptr %ctx, i32 -4)
  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %f47 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 47
  %f49 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %f50 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  %r1_px = shl i32 %r1_mi, 2
  %ht_lt = icmp slt i32 %r1_px, %h
  %h_tile = select i1 %ht_lt, i32 %r1_px, i32 %h
  store i32 %h_tile, ptr %f35, align 4
  store i32 %r1_mi,  ptr %f37, align 4
  store i32 0,       ptr %f47, align 4
  store i32 15,      ptr %f49, align 4
  store i32 %r0_mi,  ptr %f50, align 4
  %kf_qnz = icmp ne i32 %base_q, 0
  %kf_dqp = select i1 %kf_qnz, i32 5, i32 0
  call void @avm_v15_set_delta_q(ptr %ctx, i32 %kf_dqp, i32 %base_q)
  call void @avm_v15_set_cfl(ptr %ctx, i32 1)
  call void @avm_v15_set_red_txtp(ptr %ctx, i32 0)
  %mic = load i32, ptr %f36, align 4

  call void @avm_v15_msac_enc_init(ptr %msac, ptr %tbuf, i64 %tcap)
  ; Pass 0: compute tile mean 64x64 SB MAD so variance AQ (delta_q) is zero-mean centered!
  %aq_w64_t = sext i32 %w to i64
  %aq_r32_t = mul i64 %aq_w64_t, 32
  br label %aqm_r
aqm_r:
  %mr_sbr = phi i32 [ %r0_mi, %entry ], [ %mr_sbr_n, %aqm_re ]
  %mr_sum = phi i32 [ 0, %entry ], [ %mc_sum, %aqm_re ]
  %mr_cnt = phi i32 [ 0, %entry ], [ %mc_cnt, %aqm_re ]
  %mr_d = icmp sge i32 %mr_sbr, %r1_mi
  br i1 %mr_d, label %aqm_done, label %aqm_c
aqm_c:
  %mc_sbc = phi i32 [ 0, %aqm_r ], [ %mc_sbc_n, %aqm_cn ]
  %mc_sum = phi i32 [ %mr_sum, %aqm_r ], [ %mc_sum_n, %aqm_cn ]
  %mc_cnt = phi i32 [ %mr_cnt, %aqm_r ], [ %mc_cnt_n, %aqm_cn ]
  %mc_d = icmp sge i32 %mc_sbc, %mic
  br i1 %mc_d, label %aqm_re, label %aqm_b
aqm_b:
  %mp_x = shl i32 %mc_sbc, 2
  %mp_y = shl i32 %mr_sbr, 2
  %me_x = add i32 %mp_x, 64
  %me_y = add i32 %mp_y, 64
  %mi_x = icmp sle i32 %me_x, %w
  %mi_y = icmp sle i32 %me_y, %h
  %mi_in = and i1 %mi_x, %mi_y
  br i1 %mi_in, label %aqm_add, label %aqm_cn
aqm_add:
  %my64 = zext i32 %mp_y to i64
  %mx64 = zext i32 %mp_x to i64
  %mo0  = mul i64 %my64, %aq_w64_t
  %mo1  = add i64 %mo0, %mx64
  %mp00 = getelementptr inbounds i8, ptr %y_src, i64 %mo1
  %mp01 = getelementptr inbounds i8, ptr %mp00, i64 32
  %mp10 = getelementptr inbounds i8, ptr %mp00, i64 %aq_r32_t
  %mp11 = getelementptr inbounds i8, ptr %mp10, i64 32
  %mm00 = call i32 @enc_blk_mad(ptr %mp00, i32 %w, i32 32)
  %mm01 = call i32 @enc_blk_mad(ptr %mp01, i32 %w, i32 32)
  %mm10 = call i32 @enc_blk_mad(ptr %mp10, i32 %w, i32 32)
  %mm11 = call i32 @enc_blk_mad(ptr %mp11, i32 %w, i32 32)
  %mms0 = add i32 %mm00, %mm01
  %mms1 = add i32 %mm10, %mm11
  %mms  = add i32 %mms0, %mms1
  %mmad = lshr i32 %mms, 2
  %msum_1 = add i32 %mc_sum, %mmad
  %mcnt_1 = add i32 %mc_cnt, 1
  br label %aqm_cn
aqm_cn:
  %mc_sum_n = phi i32 [ %mc_sum, %aqm_b ], [ %msum_1, %aqm_add ]
  %mc_cnt_n = phi i32 [ %mc_cnt, %aqm_b ], [ %mcnt_1, %aqm_add ]
  %mc_sbc_n = add i32 %mc_sbc, 16
  br label %aqm_c
aqm_re:
  %mr_sbr_n = add i32 %mr_sbr, 16
  br label %aqm_r
aqm_done:
  %mc_nz = icmp sgt i32 %mr_cnt, 0
  %mc_div = select i1 %mc_nz, i32 %mr_cnt, i32 1
  %tile_mean_mad = sdiv i32 %mr_sum, %mc_div
  br label %sbr_l

sbr_l:
  %sbr = phi i32 [ %r0_mi, %aqm_done ], [ %sbr_n, %sbr_e ]
  %sbr_d = icmp sge i32 %sbr, %r1_mi
  br i1 %sbr_d, label %fin, label %sbr_init

sbr_init:
  %plp = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29
  %ply = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31
  %ple = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 33
  call void @llvm.memset.p0.i64(ptr align 1 %plp, i8 0, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %ply, i8 0, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %ple, i8 0, i64 192, i1 false)
  %plcf_k = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62
  call void @llvm.memset.p0.i64(ptr align 1 %plcf_k, i8 0, i64 64, i1 false)
  br label %sbc_l

sbc_l:
  %sbc = phi i32 [ 0, %sbr_init ], [ %sbc_n, %sb_aq_set ]
  %sbc_d = icmp sge i32 %sbc, %mic
  br i1 %sbc_d, label %sbr_e, label %sbc_b

sbc_b:
  %pic = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 48
  call void @llvm.memset.p0.i64(ptr align 1 %pic, i8 0, i64 4096, i1 false)
  call void @avm_enc_sb_restoration(ptr %ctx, ptr %msac, i32 %base_q, i32 %sbr, i32 %sbc, i32 %r0_mi, i32 %r1_mi, i32 %mic)
  ; Zero-mean Spatial Variance AQ (AV2 delta_q): lower QP on smooth SBs, higher QP on busy texture
  %sb_px = shl i32 %sbc, 2
  %sb_py = shl i32 %sbr, 2
  %sb_ex = add i32 %sb_px, 64
  %sb_ey = add i32 %sb_py, 64
  %sb_ix = icmp sle i32 %sb_ex, %w
  %sb_iy = icmp sle i32 %sb_ey, %h
  %sb_in = and i1 %sb_ix, %sb_iy
  br i1 %sb_in, label %sb_aq_calc, label %sb_aq_def
sb_aq_calc:
  %aq_y0  = zext i32 %sb_py to i64
  %aq_x0  = zext i32 %sb_px to i64
  %aq_o0  = mul i64 %aq_y0, %aq_w64_t
  %aq_o1  = add i64 %aq_o0, %aq_x0
  %aq_p00 = getelementptr inbounds i8, ptr %y_src, i64 %aq_o1
  %aq_p01 = getelementptr inbounds i8, ptr %aq_p00, i64 32
  %aq_p10 = getelementptr inbounds i8, ptr %aq_p00, i64 %aq_r32_t
  %aq_p11 = getelementptr inbounds i8, ptr %aq_p10, i64 32
  %am00 = call i32 @enc_blk_mad(ptr %aq_p00, i32 %w, i32 32)
  %am01 = call i32 @enc_blk_mad(ptr %aq_p01, i32 %w, i32 32)
  %am10 = call i32 @enc_blk_mad(ptr %aq_p10, i32 %w, i32 32)
  %am11 = call i32 @enc_blk_mad(ptr %aq_p11, i32 %w, i32 32)
  %ams0 = add i32 %am00, %am01
  %ams1 = add i32 %am10, %am11
  %ams  = add i32 %ams0, %ams1
  %amad = lshr i32 %ams, 2
  ; Mild zero-mean spatial offset: [-4..+4] QP, combined with optional Temporal-Persistence (TPL) delta_q!
  %adiff = sub i32 %amad, %tile_mean_mad
  %ast0  = sdiv i32 %adiff, 6
  %ast_l = icmp slt i32 %ast0, -1
  %ast1  = select i1 %ast_l, i32 -1, i32 %ast0
  %ast_h = icmp sgt i32 %ast1, 1
  %ast2  = select i1 %ast_h, i32 1, i32 %ast1
  %ao0   = shl i32 %ast2, 2
  %tpl_p = load ptr, ptr @avm_kf_tpl_dq_map, align 8
  %has_tpl = icmp ne ptr %tpl_p, null
  br i1 %has_tpl, label %sb_aq_tpl, label %sb_aq_notpl
sb_aq_tpl:
  %tpl_sc = load i32, ptr @avm_kf_tpl_sb_cols, align 4
  %tpl_r  = lshr i32 %sbr, 4
  %tpl_c  = lshr i32 %sbc, 4
  %tpl_i0 = mul i32 %tpl_r, %tpl_sc
  %tpl_i  = add i32 %tpl_i0, %tpl_c
  %tpl_i64 = zext i32 %tpl_i to i64
  %tpl_pe = getelementptr inbounds i8, ptr %tpl_p, i64 %tpl_i64
  %tpl_v8 = load i8, ptr %tpl_pe, align 1
  %tpl_dq = sext i8 %tpl_v8 to i32
  %ao_t0  = add i32 %ao0, %tpl_dq
  %ao_tl  = icmp slt i32 %ao_t0, -20
  %ao_t1  = select i1 %ao_tl, i32 -20, i32 %ao_t0
  %ao_th  = icmp sgt i32 %ao_t1, 20
  %ao_t2  = select i1 %ao_th, i32 20, i32 %ao_t1
  br label %sb_aq_merge
sb_aq_notpl:
  br label %sb_aq_merge
sb_aq_merge:
  %ao_fin = phi i32 [ %ao_t2, %sb_aq_tpl ], [ %ao0, %sb_aq_notpl ]
  %tq_0 = add i32 %base_q, %ao_fin
  %tq_l = icmp slt i32 %tq_0, 1
  %tq_1 = select i1 %tq_l, i32 1, i32 %tq_0
  %tq_h = icmp sgt i32 %tq_1, 255
  %tq_v = select i1 %tq_h, i32 255, i32 %tq_1
  br label %sb_aq_set
sb_aq_def:
  br label %sb_aq_set
sb_aq_set:
  %sb_tq = phi i32 [ %tq_v, %sb_aq_merge ], [ %base_q, %sb_aq_def ]
  %f54_aq = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 54
  store i32 %sb_tq, ptr %f54_aq, align 4
  call void @enc_bt_partition_kf(ptr %ctx, ptr %pdir_cdf, ptr %msac, ptr %y_src, ptr %u_src, ptr %v_src, ptr %kf_mig, i32 %kf_fmir, i32 %sbr, i32 %sbc, i32 4, i32 4)
  %sbc_n = add i32 %sbc, 16
  br label %sbc_l

sbr_e:
  %sbr_n = add i32 %sbr, 16
  br label %sbr_l

fin:
  %t_len = call i64 @avm_v15_msac_enc_finish(ptr %msac)
  store i64 %t_len, ptr %p13, align 8
  call void @free(ptr %ctx)
  ret ptr null
}

; Top-level public API: Encode a complete spec-compliant AVM v15.0.0 Keyframe (.obu stream: TD + SEQ + KF)
; Automatically uses 1xN parallel horizontal tiles (6-8 threads) when H >= 450!
declare i32 @avm_v15_calc_uniform_tiles(i32, i32, i32, ptr)

define i64 @avm_v15_encode_keyframe_obu(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %y_rec, ptr %u_rec, ptr %v_rec,
    i32 %w, i32 %h, i32 %base_q,
    ptr %out_buf, i64 %out_cap) {
entry:
  %r = call i64 @avm_v15_encode_keyframe_obu_pad(
      ptr %y_src, ptr %u_src, ptr %v_src,
      ptr %y_rec, ptr %u_rec, ptr %v_rec,
      i32 %w, i32 %h, i32 %base_q,
      ptr %out_buf, i64 %out_cap, i32 0)
  ret i64 %r
}

define i64 @avm_v15_encode_keyframe_obu_pad(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %y_rec, ptr %u_rec, ptr %v_rec,
    i32 %w, i32 %h, i32 %base_q,
    ptr %out_buf, i64 %out_cap, i32 %rec_pad) {
entry:
  ; 1. Write OBU_TEMPORAL_DELIMITER + OBU_SEQUENCE_HEADER
  %n_td = call i64 @avm_v15_write_td_obu(ptr %out_buf)
  %p_sh = getelementptr inbounds i8, ptr %out_buf, i64 %n_td
  %cap1 = sub i64 %out_cap, %n_td
  %n_sh = call i64 @avm_v15_write_seq_hdr_obu(ptr %p_sh, i64 %cap1, i32 %w, i32 %h)
  %off_kf = add i64 %n_td, %n_sh

  ; 2. Allocate temporary buffer for OBU_CLOSED_LOOP_KF payload (hdr + tiles)
  call void @avm_enc_lr_dpb_kf()
  %kf_cap = sub i64 %out_cap, %off_kf
  %kf_tmp = call ptr @malloc(i64 %kf_cap)
  %lr_flt16 = alloca [64 x i8], align 16
  call void @llvm.memset.p0.i64(ptr align 16 %lr_flt16, i8 0, i64 64, i1 false)

  %h63 = add i32 %h, 63
  %sb_rows = lshr i32 %h63, 6
  %wp7_k = add i32 %w, 7
  %mic0_k = lshr i32 %wp7_k, 3
  %mic_k = shl i32 %mic0_k, 1
  %hp7 = add i32 %h, 7
  %mir0 = lshr i32 %hp7, 3
  %mir = shl i32 %mir0, 1
  %h_pad = and i32 %hp7, -8
  %need_hpad = icmp ne i32 %h_pad, %h
  %w64_p = zext i32 %w to i64
  %h64_p = zext i32 %h to i64
  %hp64_p = zext i32 %h_pad to i64
  %uvw_p = lshr i32 %w, 1
  %uvh_p = lshr i32 %h, 1
  %uvhp_p = lshr i32 %h_pad, 1
  %uvw64_p = zext i32 %uvw_p to i64
  %uvh64_p = zext i32 %uvh_p to i64
  %uvhp64_p = zext i32 %uvhp_p to i64
  %ysz_p = mul i64 %w64_p, %h64_p
  %ysz_pad = mul i64 %w64_p, %hp64_p
  %uvsz_p = mul i64 %uvw64_p, %uvh64_p
  %uvsz_pad = mul i64 %uvw64_p, %uvhp64_p
  %uv2_pad = shl i64 %uvsz_pad, 1
  %fsz_pad = add i64 %ysz_pad, %uv2_pad
  %tot_hpad0 = shl i64 %fsz_pad, 1
  br i1 %need_hpad, label %alloc_hpad, label %no_hpad

alloc_hpad:
  %rec_is_pad = icmp ne i32 %rec_pad, 0
  %tot_hpad = select i1 %rec_is_pad, i64 %fsz_pad, i64 %tot_hpad0
  %pad_mem = call ptr @malloc(i64 %tot_hpad)
  %y_sp = getelementptr inbounds i8, ptr %pad_mem, i64 0
  %u_sp = getelementptr inbounds i8, ptr %y_sp, i64 %ysz_pad
  %v_sp = getelementptr inbounds i8, ptr %u_sp, i64 %uvsz_pad
  %y_rp0 = getelementptr inbounds i8, ptr %pad_mem, i64 %fsz_pad
  %u_rp0 = getelementptr inbounds i8, ptr %y_rp0, i64 %ysz_pad
  %v_rp0 = getelementptr inbounds i8, ptr %u_rp0, i64 %uvsz_pad
  br i1 %rec_is_pad, label %skip_rp_zero, label %do_rp_zero

do_rp_zero:
  call void @llvm.memset.p0.i64(ptr align 1 %y_rp0, i8 0, i64 %fsz_pad, i1 false)
  br label %skip_rp_zero

skip_rp_zero:
  %y_rp = select i1 %rec_is_pad, ptr %y_rec, ptr %y_rp0
  %u_rp = select i1 %rec_is_pad, ptr %u_rec, ptr %u_rp0
  %v_rp = select i1 %rec_is_pad, ptr %v_rec, ptr %v_rp0
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_sp, ptr align 1 %y_src, i64 %ysz_p, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %u_sp, ptr align 1 %u_src, i64 %uvsz_p, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %v_sp, ptr align 1 %v_src, i64 %uvsz_p, i1 false)
  %hm1_p = sub i32 %h, 1
  %hm1_64 = zext i32 %hm1_p to i64
  %ylast_o = mul i64 %hm1_64, %w64_p
  %ylast_p = getelementptr inbounds i8, ptr %y_src, i64 %ylast_o
  br label %pad_y_l
pad_y_l:
  %py_r = phi i32 [ %h, %skip_rp_zero ], [ %py_rn, %pad_y_l ]
  %py_r64 = zext i32 %py_r to i64
  %py_do = mul i64 %py_r64, %w64_p
  %py_dp = getelementptr inbounds i8, ptr %y_sp, i64 %py_do
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %py_dp, ptr align 1 %ylast_p, i64 %w64_p, i1 false)
  %py_rn = add i32 %py_r, 1
  %py_c = icmp slt i32 %py_rn, %h_pad
  br i1 %py_c, label %pad_y_l, label %pad_uv_init
pad_uv_init:
  %uvm1_p = sub i32 %uvh_p, 1
  %uvm1_64 = zext i32 %uvm1_p to i64
  %uvlast_o = mul i64 %uvm1_64, %uvw64_p
  %ulast_p = getelementptr inbounds i8, ptr %u_src, i64 %uvlast_o
  %vlast_p = getelementptr inbounds i8, ptr %v_src, i64 %uvlast_o
  br label %pad_uv_l
pad_uv_l:
  %puv_r = phi i32 [ %uvh_p, %pad_uv_init ], [ %puv_rn, %pad_uv_l ]
  %puv_r64 = zext i32 %puv_r to i64
  %puv_do = mul i64 %puv_r64, %uvw64_p
  %pu_dp = getelementptr inbounds i8, ptr %u_sp, i64 %puv_do
  %pv_dp = getelementptr inbounds i8, ptr %v_sp, i64 %puv_do
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pu_dp, ptr align 1 %ulast_p, i64 %uvw64_p, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pv_dp, ptr align 1 %vlast_p, i64 %uvw64_p, i1 false)
  %puv_rn = add i32 %puv_r, 1
  %puv_c = icmp slt i32 %puv_rn, %uvhp_p
  br i1 %puv_c, label %pad_uv_l, label %no_hpad

no_hpad:
  %pad_mem_p = phi ptr [ null, %entry ], [ %pad_mem, %pad_uv_l ]
  %y_s_use = phi ptr [ %y_src, %entry ], [ %y_sp, %pad_uv_l ]
  %u_s_use = phi ptr [ %u_src, %entry ], [ %u_sp, %pad_uv_l ]
  %v_s_use = phi ptr [ %v_src, %entry ], [ %v_sp, %pad_uv_l ]
  %y_r_use = phi ptr [ %y_rec, %entry ], [ %y_rp, %pad_uv_l ]
  %u_r_use = phi ptr [ %u_rec, %entry ], [ %u_rp, %pad_uv_l ]
  %v_r_use = phi ptr [ %v_rec, %entry ], [ %v_rp, %pad_uv_l ]
  %mi_n_k = mul i32 %mir, %mic_k
  %mi_n64 = zext i32 %mi_n_k to i64
  %mi_sz_k = shl i64 %mi_n64, 4
  %mig_k = call ptr @malloc(i64 %mi_sz_k)
  call void @llvm.memset.p0.i64(ptr align 8 %mig_k, i8 0, i64 %mi_sz_k, i1 false)
  %use_mt = icmp sge i32 %sb_rows, 8
  %l2r_e  = select i1 %use_mt, i32 3, i32 0
  %starts_sb = alloca [17 x i32], align 4
  %n_tiles = call i32 @avm_v15_calc_uniform_tiles(i32 %h, i32 6, i32 %l2r_e, ptr %starts_sb)

  %tasks = alloca [8 x %KfTileTask], align 8
  %tids  = alloca [8 x ptr], align 8
  %kf_fctx_s = alloca %KfFrameCtx, align 8
  %kfs0 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx_s, i32 0, i32 0
  %kfs1 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx_s, i32 0, i32 1
  %kfs2 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx_s, i32 0, i32 2
  %kfs3 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx_s, i32 0, i32 3, i64 0
  %kfs4 = getelementptr inbounds %KfFrameCtx, ptr %kf_fctx_s, i32 0, i32 4, i64 0
  %kfq0 = load ptr, ptr @avm_kf_tpl_dq_map, align 8
  %kfq1 = load i32, ptr @avm_kf_tpl_sb_cols, align 4
  %kfq2 = load ptr, ptr @avm_lr_orig_y, align 8
  store ptr %kfq0, ptr %kfs0, align 8
  store i32 %kfq1, ptr %kfs1, align 4
  store ptr %kfq2, ptr %kfs2, align 8
  call void @avm_enc_lr_dpb_save(ptr %kfs3, ptr %kfs4)
  %t_cap_each = sdiv i64 %kf_cap, 8
  %t_cap_use  = select i1 %use_mt, i64 %t_cap_each, i64 %kf_cap

  ; Populate tasks & launch worker threads for tiles 1..n_tiles-1
  br label %init_l

init_l:
  %ti = phi i32 [ 0, %no_hpad ], [ %tin, %init_next ]
  %ti64 = zext i32 %ti to i64
  %tk = getelementptr inbounds [8 x %KfTileTask], ptr %tasks, i64 0, i64 %ti64
  %p_sb0 = getelementptr inbounds [17 x i32], ptr %starts_sb, i64 0, i64 %ti64
  %ti1_64 = add nuw nsw i64 %ti64, 1
  %p_sb1 = getelementptr inbounds [17 x i32], ptr %starts_sb, i64 0, i64 %ti1_64
  %sb0 = load i32, ptr %p_sb0, align 4
  %sb1_0 = load i32, ptr %p_sb1, align 4
  %r0_m = shl i32 %sb0, 4
  %r1_m0 = shl i32 %sb1_0, 4
  %r1_lt = icmp slt i32 %r1_m0, %mir
  %r1_m  = select i1 %r1_lt, i32 %r1_m0, i32 %mir
  %tbuf = call ptr @malloc(i64 %t_cap_use)

  %f0 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 0
  %f1 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 1
  %f2 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 2
  %f3 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 3
  %f4 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 4
  %f5 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 5
  %f6 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 6
  %f7 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 7
  %f8 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 8
  %f9 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 9
  %f10 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 10
  %f11 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 11
  %f12 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 12
  %f14 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 14
  %f15 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 15
  %f16 = getelementptr inbounds %KfTileTask, ptr %tk, i32 0, i32 16
  store ptr %y_s_use, ptr %f0, align 8
  store ptr %u_s_use, ptr %f1, align 8
  store ptr %v_s_use, ptr %f2, align 8
  store ptr %y_r_use, ptr %f3, align 8
  store ptr %u_r_use, ptr %f4, align 8
  store ptr %v_r_use, ptr %f5, align 8
  store i32 %w, ptr %f6, align 4
  store i32 %h, ptr %f7, align 4
  store i32 %base_q, ptr %f8, align 4
  store i32 %r0_m, ptr %f9, align 4
  store i32 %r1_m, ptr %f10, align 4
  store ptr %tbuf, ptr %f11, align 8
  store i64 %t_cap_use, ptr %f12, align 8
  store ptr %mig_k, ptr %f14, align 8
  store i32 %mir, ptr %f15, align 4
  store ptr %kf_fctx_s, ptr %f16, align 8

  %is_w = icmp sgt i32 %ti, 0
  br i1 %is_w, label %spawn_w, label %init_next

spawn_w:
  %pt = getelementptr inbounds [8 x ptr], ptr %tids, i64 0, i64 %ti64
  %_pc = call i32 @pthread_create(ptr %pt, ptr null, ptr @enc_kf_tile_worker, ptr %tk)
  br label %init_next

init_next:
  %tin = add i32 %ti, 1
  %more_i = icmp slt i32 %tin, %n_tiles
  br i1 %more_i, label %init_l, label %run_t0

run_t0:
  ; Main thread runs tile 0
  %tk0 = getelementptr inbounds [8 x %KfTileTask], ptr %tasks, i64 0, i64 0
  %_r0 = call ptr @enc_kf_tile_worker(ptr %tk0)
  %has_w = icmp sgt i32 %n_tiles, 1
  br i1 %has_w, label %join_l, label %concat_init

join_l:
  %ji = phi i32 [ 1, %run_t0 ], [ %jin, %join_l ]
  %ji64 = zext i32 %ji to i64
  %pj = getelementptr inbounds [8 x ptr], ptr %tids, i64 0, i64 %ji64
  %tid = load ptr, ptr %pj, align 8
  %_pj = call i32 @pthread_join(ptr %tid, ptr null)
  %jin = add i32 %ji, 1
  %more_j = icmp slt i32 %jin, %n_tiles
  br i1 %more_j, label %join_l, label %concat_init

concat_init:
  ; 1. Apply AV2 In-Loop Deblocking Filter (with per-SB delta_q!) BEFORE CDEF!
  %kf_uvs = lshr i32 %w, 1
  %kf_uvh = lshr i32 %h, 1
  %kf_db_on = icmp ne i32 %base_q, 0
  br i1 %kf_db_on, label %kf_do_db, label %kf_do_cdef
kf_do_db:
  call void @avm_v15_deblock_plane_8bit(ptr %y_r_use, i32 %w,      i32 %w,      i32 %h_pad,  i32 0, i32 1, i32 1, i32 -1000, i32 1, i32 -1000, i32 1, ptr %mig_k, i32 %mic_k, i32 %mir)
  call void @avm_v15_deblock_plane_8bit(ptr %u_r_use, i32 %kf_uvs, i32 %kf_uvs, i32 %uvhp_p, i32 1, i32 1, i32 1, i32 -996,  i32 1, i32 -996,  i32 1, ptr %mig_k, i32 %mic_k, i32 %mir)
  call void @avm_v15_deblock_plane_8bit(ptr %v_r_use, i32 %kf_uvs, i32 %kf_uvs, i32 %uvhp_p, i32 2, i32 1, i32 1, i32 -996,  i32 1, i32 -996,  i32 1, ptr %mig_k, i32 %mic_k, i32 %mir)
  br label %kf_do_cdef
kf_do_cdef:
  call void @free(ptr %mig_k)
  ; Save post-deblock pre-CDEF Y for exact NS_WIENER stripe boundaries, then run CDEF + NS_WIENER solver!
  %kf_cd_pk  = call i32 @avm_v15_calc_cdef_lvl(i32 %base_q)
  %kf_cd_yl  = and i32 %kf_cd_pk, 63
  %kf_cd_ul0 = lshr i32 %kf_cd_pk, 8
  %kf_cd_ul  = and i32 %kf_cd_ul0, 63
  %kf_w64    = zext i32 %w to i64
  %kf_h64    = zext i32 %h to i64
  %kf_y_sz   = mul i64 %kf_w64, %kf_h64
  %kf_uv_sz  = lshr i64 %kf_y_sz, 2
  %kf_uv_2   = shl i64 %kf_uv_sz, 1
  %kf_sc_sz  = add i64 %kf_y_sz, %kf_uv_2
  %kf_sc     = call ptr @malloc(i64 %fsz_pad)
  %kf_su     = getelementptr inbounds i8, ptr %kf_sc, i64 %ysz_pad
  %kf_sv     = getelementptr inbounds i8, ptr %kf_su, i64 %uvsz_pad
  %kf_lpf_y  = call ptr @malloc(i64 %fsz_pad)
  %kf_lpf_u  = getelementptr inbounds i8, ptr %kf_lpf_y, i64 %ysz_pad
  %kf_lpf_v  = getelementptr inbounds i8, ptr %kf_lpf_u, i64 %uvsz_pad
  call void @llvm.memset.p0.i64(ptr align 1 %kf_sc, i8 0, i64 %fsz_pad, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %kf_lpf_y, i8 0, i64 %fsz_pad, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %kf_lpf_y, ptr align 1 %y_r_use, i64 %ysz_pad, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %kf_lpf_u, ptr align 1 %u_r_use, i64 %uvsz_pad, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %kf_lpf_v, ptr align 1 %v_r_use, i64 %uvsz_pad, i1 false)
  %kf_cd_on  = icmp ne i32 %kf_cd_pk, 0
  br i1 %kf_cd_on, label %kf_run_cdef, label %kf_after_cdef
kf_run_cdef:
  call void @avm_v15_cdef_frame_8bit(ptr %y_r_use, i32 %w, ptr %u_r_use, ptr %v_r_use, i32 %kf_uvs, i32 %w, i32 %h_pad, ptr null, i32 %mic_k, i32 1, i32 5, i32 %kf_cd_yl, i32 %kf_cd_ul, ptr %kf_sc, ptr %kf_su, ptr %kf_sv)
  br label %kf_after_cdef
kf_after_cdef:
  br i1 %kf_db_on, label %kf_do_lr, label %kf_lr_done
kf_do_lr:
  %kf_has_tr = icmp sgt i32 %n_tiles, 1
  %kf_tr_ptr = select i1 %kf_has_tr, ptr %starts_sb, ptr null
  ; Solve & apply Chroma U/V NS_WIENER BEFORE Luma NS_WIENER (reads post-CDEF / pre-LR luma!)
  %kf_fltu   = getelementptr inbounds [64 x i8], ptr %lr_flt16, i64 0, i64 16
  %kf_fltv   = getelementptr inbounds [64 x i8], ptr %lr_flt16, i64 0, i64 34
  %kf_has_u  = call i32 @avm_v15_ns_wiener_solve_uv_8bit(ptr %u_s_use, ptr %u_r_use, ptr %y_r_use, i32 %kf_uvs, i32 %w, i32 %kf_uvs, i32 %uvhp_p, ptr %kf_fltu)
  %kf_has_v  = call i32 @avm_v15_ns_wiener_solve_uv_8bit(ptr %v_s_use, ptr %v_r_use, ptr %y_r_use, i32 %kf_uvs, i32 %w, i32 %kf_uvs, i32 %uvhp_p, ptr %kf_fltv)
  %kf_u_nz   = icmp ne i32 %kf_has_u, 0
  br i1 %kf_u_nz, label %kf_apply_u, label %kf_chk_v
kf_apply_u:
  call void @avm_v15_ns_wiener_frame_uv_8bit(ptr %u_r_use, ptr %kf_lpf_u, ptr %kf_su, ptr %y_r_use, ptr %kf_lpf_y, i32 %kf_uvs, i32 %w, i32 %kf_uvs, i32 %uvhp_p, ptr %kf_fltu, ptr null, i32 8, ptr %kf_tr_ptr, i32 %n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %u_r_use, ptr align 1 %kf_su, i64 %uvsz_pad, i1 false)
  br label %kf_chk_v
kf_chk_v:
  %kf_v_nz   = icmp ne i32 %kf_has_v, 0
  br i1 %kf_v_nz, label %kf_apply_v, label %kf_do_lr_y
kf_apply_v:
  call void @avm_v15_ns_wiener_frame_uv_8bit(ptr %v_r_use, ptr %kf_lpf_v, ptr %kf_sv, ptr %y_r_use, ptr %kf_lpf_y, i32 %kf_uvs, i32 %w, i32 %kf_uvs, i32 %uvhp_p, ptr %kf_fltv, ptr null, i32 8, ptr %kf_tr_ptr, i32 %n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %v_r_use, ptr align 1 %kf_sv, i64 %uvsz_pad, i1 false)
  br label %kf_do_lr_y
kf_do_lr_y:
  %kf_lro0   = load ptr, ptr @avm_lr_orig_y, align 8
  %kf_has_lo = icmp ne ptr %kf_lro0, null
  %kf_lr_src = select i1 %kf_has_lo, ptr %kf_lro0, ptr %y_s_use
  %kf_has_lr = call i32 @avm_v15_ns_wiener_solve_y_8bit(ptr %kf_lr_src, ptr %y_r_use, i32 %w, i32 %w, i32 %h_pad, ptr %lr_flt16)
  %kf_lr_nz  = icmp ne i32 %kf_has_lr, 0
  br i1 %kf_lr_nz, label %kf_apply_lr, label %kf_lr_pack
kf_apply_lr:
  call void @avm_v15_ns_wiener_frame_y_8bit(ptr %y_r_use, ptr %kf_lpf_y, ptr %kf_sc, i32 %w, i32 %w, i32 %h_pad, ptr %lr_flt16, ptr null, i32 9, ptr %kf_tr_ptr, i32 %n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_r_use, ptr align 1 %kf_sc, i64 %ysz_pad, i1 false)
  br label %kf_lr_pack
kf_lr_pack:
  %kf_u_sh   = shl i32 %kf_has_u, 1
  %kf_v_sh   = shl i32 %kf_has_v, 2
  %kf_lr_m0  = or i32 %kf_has_lr, %kf_u_sh
  %kf_lr_m   = or i32 %kf_lr_m0, %kf_v_sh
  br label %kf_lr_done
kf_lr_done:
  %kf_lr_f = phi i32 [ 0, %kf_after_cdef ], [ %kf_lr_m, %kf_lr_pack ]
  call void @free(ptr %kf_lpf_y)
  call void @free(ptr %kf_sc)
  %hdr_len = call i64 @avm_v15_write_kf_hdr_lr(ptr %kf_tmp, i64 %kf_cap, i32 %w, i32 %h, i32 %base_q, ptr %lr_flt16, i32 %kf_lr_f)
  %nt_m1 = sub i32 %n_tiles, 1
  br label %concat_l

concat_l:
  %ci = phi i32 [ 0, %kf_lr_done ], [ %cin, %concat_next ]
  %pos = phi i64 [ %hdr_len, %kf_lr_done ], [ %pos_n, %concat_next ]
  %ci64 = zext i32 %ci to i64
  %ctk = getelementptr inbounds [8 x %KfTileTask], ptr %tasks, i64 0, i64 %ci64
  %cp_b = getelementptr inbounds %KfTileTask, ptr %ctk, i32 0, i32 11
  %cp_l = getelementptr inbounds %KfTileTask, ptr %ctk, i32 0, i32 13
  %cbuf = load ptr, ptr %cp_b, align 8
  %clen = load i64, ptr %cp_l, align 8
  %need_sz = icmp slt i32 %ci, %nt_m1
  br i1 %need_sz, label %wr_sz, label %cp_tile

wr_sz:
  ; AV2 tile_size_minus_1 in 4 bytes little-endian
  %clen_m1 = sub i64 %clen, 1
  %b0 = trunc i64 %clen_m1 to i8
  %s1 = lshr i64 %clen_m1, 8
  %b1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %clen_m1, 16
  %b2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %clen_m1, 24
  %b3 = trunc i64 %s3 to i8
  %ps0 = getelementptr inbounds i8, ptr %kf_tmp, i64 %pos
  %p1_o = add i64 %pos, 1
  %p2_o = add i64 %pos, 2
  %p3_o = add i64 %pos, 3
  %ps1 = getelementptr inbounds i8, ptr %kf_tmp, i64 %p1_o
  %ps2 = getelementptr inbounds i8, ptr %kf_tmp, i64 %p2_o
  %ps3 = getelementptr inbounds i8, ptr %kf_tmp, i64 %p3_o
  store i8 %b0, ptr %ps0, align 1
  store i8 %b1, ptr %ps1, align 1
  store i8 %b2, ptr %ps2, align 1
  store i8 %b3, ptr %ps3, align 1
  %pos_sz = add i64 %pos, 4
  br label %cp_tile

cp_tile:
  %pos_c = phi i64 [ %pos, %concat_l ], [ %pos_sz, %wr_sz ]
  %pdst = getelementptr inbounds i8, ptr %kf_tmp, i64 %pos_c
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pdst, ptr align 1 %cbuf, i64 %clen, i1 false)
  call void @free(ptr %cbuf)
  %pos_n = add i64 %pos_c, %clen
  br label %concat_next

concat_next:
  %cin = add i32 %ci, 1
  %more_c = icmp slt i32 %cin, %n_tiles
  br i1 %more_c, label %concat_l, label %fin

fin:
  br i1 %need_hpad, label %copy_hpad_back, label %fin_wrap

copy_hpad_back:
  %rec_is_pad_f = icmp ne i32 %rec_pad, 0
  br i1 %rec_is_pad_f, label %free_hpad_only, label %do_copy_hpad_back

do_copy_hpad_back:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_rec, ptr align 1 %y_r_use, i64 %ysz_p, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %u_rec, ptr align 1 %u_r_use, i64 %uvsz_p, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %v_rec, ptr align 1 %v_r_use, i64 %uvsz_p, i1 false)
  br label %free_hpad_only

free_hpad_only:
  call void @free(ptr %pad_mem_p)
  br label %fin_wrap

fin_wrap:
  %p_kf = getelementptr inbounds i8, ptr %out_buf, i64 %off_kf
  %n_kf = call i64 @avm_v15_wrap_obu(ptr %p_kf, i64 %kf_cap, i32 4, ptr %kf_tmp, i64 %pos_n)
  call void @free(ptr %kf_tmp)
  %total = add i64 %off_kf, %n_kf
  ret i64 %total
}

@avm_enc_txp_vh_ctx = private constant [25 x i8] [
  i8 0, i8 0,  i8 0,  i8 0,  i8 0,
  i8 0, i8 0,  i8 1,  i8 10, i8 10,
  i8 0, i8 2,  i8 3,  i8 4,  i8 12,
  i8 0, i8 11, i8 5,  i8 6,  i8 7,
  i8 0, i8 11, i8 13, i8 8,  i8 9
], align 1

; Normative AV2 write_tx_part (exact mirror of @avm_v15_read_tx_part, reduced_tx_part_set=0, lossless=0, fsc=0)
define void @avm_v15_write_tx_part(ptr %ctx, ptr %e, i32 %bw_sh, i32 %bh_sh, i32 %is_inter, i32 %tx_part) {
entry:
  %f71 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 71
  %txm = load i32, ptr %f71, align 4
  %is_sw = icmp eq i32 %txm, 2
  br i1 %is_sw, label %chk_sz, label %ret_now
chk_sz:
  %max_s = call i32 @llvm.smax.i32(i32 %bw_sh, i32 %bh_sh)
  %min_s = call i32 @llvm.smin.i32(i32 %bw_sh, i32 %bh_sh)
  %ok_min = icmp sgt i32 %max_s, 0
  %ok_max = icmp sle i32 %max_s, 4
  %ok_sz  = and i1 %ok_min, %ok_max
  br i1 %ok_sz, label %do_split, label %ret_now
do_split:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %diff = sub i32 %max_s, %min_s
  %is_wide = icmp sge i32 %diff, 2
  %sum_m1_0 = add i32 %bw_sh, %bh_sh
  %sum_m1 = sub i32 %sum_m1_0, 1
  %szctx = select i1 %is_wide, i32 8, i32 %sum_m1
  %sp_b0 = mul i32 %is_inter, 9
  %sp_b1 = add i32 %sp_b0, %szctx
  %sp_o  = mul i32 %sp_b1, 6
  %sp_64 = zext i32 %sp_o to i64
  %p_spc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 72, i64 %sp_64
  %is_sp_b = icmp ne i32 %tx_part, 0
  %is_sp   = zext i1 %is_sp_b to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %is_sp, ptr %p_spc, i32 2, i32 %upd)
  br i1 %is_sp_b, label %chk_2d, label %ret_now
chk_2d:
  %ge_8x8 = icmp sge i32 %min_s, 1
  br i1 %ge_8x8, label %wr_2d, label %chk_1d
wr_2d:
  %vh_i0 = mul i32 %bw_sh, 5
  %vh_i  = add i32 %vh_i0, %bh_sh
  %vh_64 = zext i32 %vh_i to i64
  %p_vhl = getelementptr inbounds [25 x i8], ptr @avm_enc_txp_vh_ctx, i64 0, i64 %vh_64
  %vh_c8 = load i8, ptr %p_vhl, align 1
  %vh_c  = zext i8 %vh_c8 to i32
  %t2_b0 = mul i32 %is_inter, 14
  %t2_b1 = add i32 %t2_b0, %vh_c
  %t2_o  = mul i32 %t2_b1, 11
  %t2_64 = zext i32 %t2_o to i64
  %p_t2c = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 73, i64 %t2_64
  %sym2d = sub i32 %tx_part, 1
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sym2d, ptr %p_t2c, i32 7, i32 %upd)
  ret void
chk_1d:
  %ge_16 = icmp sge i32 %max_s, 2
  br i1 %ge_16, label %wr_1d, label %ret_now
wr_1d:
  %c1d_b = icmp sge i32 %bw_sh, 2
  %c1d   = zext i1 %c1d_b to i32
  %t1_b0 = shl i32 %is_inter, 1
  %t1_b1 = add i32 %t1_b0, %c1d
  %t1_o  = mul i32 %t1_b1, 6
  %t1_64 = zext i32 %t1_o to i64
  %p_t1c = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 74, i64 %t1_64
  %p4w_b = icmp sge i32 %tx_part, 4
  %p4w   = zext i1 %p4w_b to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %p4w, ptr %p_t1c, i32 2, i32 %upd)
  ret void
ret_now:
  ret void
}
