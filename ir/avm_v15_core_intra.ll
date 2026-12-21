; IronAV2 — Pure LLVM 23 IR Bit-Exact AVM v15.0.0 Core Intra Keyframe Decoder
; Decodes real official AVM research-v15.0.0 bitstreams (OBU -> FrameHdr ->
; MSAC -> Partition -> Intra Y/UV Modes -> Level-Map TXB -> Dequant -> 2D IDCT -> Recon).
; 100% pure LLVM 23 IR (opaque pointers, zero libc malloc, native + wasm32).

%BitReader = type { ptr, i64, i64 }
%Av2ObuInfo = type { i32, i32, i32, i32, i64, i64 }
%AvmV15SeqExact = type {
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32
}
%AvmV15FrameHdrExact = type {
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32
}

; Exact AVM v15.0.0 od_ec_dec state (align 4 for wasm32 + native)
%AvmMsac = type {
  ptr, ; 0: buf (current byte ptr)
  ptr, ; 1: end (end byte ptr)
  i64, ; 2: dif (64-bit window, top 16 bits hold c)
  i32, ; 3: rng (15-bit range, [32768..65535])
  i32  ; 4: cnt (bits buffered - 15)
}

; Mutable per-tile AVM v15.0.0 Core Decoder Context (~32 KB, zero malloc)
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
  ; Neighbor contexts (up to 4096px wide = 1024 MI cols, up to 256px SB = 64 MI rows)
  [1024 x i8],   ; 28: above_part
  [64 x i8],     ; 29: left_part
  [1024 x i8],   ; 30: above_ymode (joint_y_mode_delta_angle)
  [64 x i8],     ; 31: left_ymode
  [3072 x i8],   ; 32: above_ent [3 * 1024]
  [192 x i8],    ; 33: left_ent [3 * 64]
  ; Frame state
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
  [4096 x i8],   ; 48: is_mi_coded (64x64 per SB for exact has_top_right/has_bottom_left)
  i32,           ; 49: sb_mi_mask (15 for 64x64, 31 for 128x128, 63 for 256x256)
  i32,           ; 50: tile_mi_row_start (0 for single tile, tr_start_sb*16 for horizontal tile)
  i32,           ; 51: dq_present (0/1)
  i32,           ; 52: dq_res_log2 (0..3)
  i32,           ; 53: last_qidx (1..255)
  i32,           ; 54: base_qidx (frame-level quant.yac; encoder also uses as per-SB target_q)
  [12 x i16],    ; 55: delta_q_cdf (8-ary)
  i32,           ; 56: cfl_enabled (from seq_hdr)
  [18 x i16],    ; 57: cfl_cdf (3 x 6)
  [6 x i16],     ; 58: cfl_type_cdf (2-ary)
  [12 x i16],    ; 59: cfl_sign_cdf (8-ary)
  [72 x i16],    ; 60: cfl_alpha_cdf (6 x 12)
  [1024 x i8],   ; 61: above_cfl (1=CFL_PRED, 0=other)
  [64 x i8],     ; 62: left_cfl
  i32,           ; 63: last_cfl_params ((type<<16)|((av+8)<<8)|(au+8))
  i32,           ; 64: reduced_txtp_set (0=full7, 1=reduced2, 2=dct_only)
  [18 x i16],    ; 65: txtp_ext_reduced_cdf (3 x 6)
  [33 x i16],    ; 66: txtp_ext_cdf (3 x 11)
  i32,           ; 67: last_tx_hv ((tx_ver<<4)|tx_hor) / encoder tx_sym
  [6 x i16],     ; 68: rst_ns_wiener_cdf (2-ary)
  i32,           ; 69: uv_delta_q (seq base_uvac_dq, e.g. -16)
  i32,           ; 70: qstep_uv (cached UV qstep matching cur_q + uv_delta_q)
  i32,           ; 71: tx_mode (1=LARGEST, 2=SWITCHABLE)
  [108 x i16],   ; 72: tx_split_cdf [2][9][6]
  [308 x i16],   ; 73: tx_part_2d_cdf [2][14][11]
  [24 x i16],    ; 74: tx_part_1d_cdf [2][2][6]
  i32,           ; 75: intra_tools_ext (bit0=idtx_intra, bit1=mrl, bit2=fsc, bit3=dip, bit4=ist, bit5=inter_ist, bit6=cctx, bit7=tcq)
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
  i32,           ; 89: cur_cbs (0=normal cbs==lbs, -1=BS_INVALID no chroma, >0=1|cbx<<1|cby<<11|lbw_l<<21|lbh_l<<25)
  [6 x i16],     ; 90: mhccp_cdf [6]
  [28 x i16],    ; 91: mhccp_filter_dir_cdf [4][7]
  [63 x i16],    ; 92: bob_base_y_tok_cdf [3][3][7]
  [168 x i16],   ; 93: br_y_tok_idtx_cdf [3][7][8]
  [168 x i16],   ; 94: base_y_tok_idtx_cdf [3][7][8]
  [162 x i16],   ; 95: sign_idtx_cdf [3][9][6]
  [1024 x i8],   ; 96: above_part_uv
  [64 x i8],     ; 97: left_part_uv
  [256 x i8],    ; 98: luma_dir_map [16][16]
  [256 x i8],    ; 99: luma_fsc_map [16][16]
  i32,           ; 100: sdp_cfl_disallowed
  i32,           ; 101: sdp_plane_mode (0=yuv, 1=y_only, 2=uv_only)
  i32,           ; 102: sdp_dir_ptr
  [6 x i16],     ; 103: txtp_long32_dct0_cdf
  [24 x i16],    ; 104: txtp_intra_short1d_cdf (3 x 8)
  [36 x i16],    ; 105: ccso_cdf [3][2][6]
  i32,           ; 106: ccso_cfg (en_mask[0..2] | sru_mask[3..5] | b64_l2[6..7] | enabled[8])
  i32,           ; 107: tile_mi_col_start
  [192 x i8],    ; 108: ccso_left [3][64]
  [6 x i16],     ; 109: gdf_cdf [6]
  i32,           ; 110: gdf_cfg (en[0..1] | sh[2..3] | qp_off[4..5] | sc[6..7])
  ptr,           ; 111: ccso_map ([3 x [4096 x i8]])
  ptr,           ; 112: gdf_map ([4096 x i8])
  i32,           ; 113: sb64_stride
  [54 x i16],    ; 114: tx_split_fsc_cdf [9][6]
  [154 x i16],   ; 115: tx_part_2d_fsc_cdf [14][11]
  [12 x i16],    ; 116: tx_part_1d_fsc_cdf [2][6]
  ptr,           ; 117: lr_noskip_grid (1 bit per 4x4 MI block)
  [24 x i16],    ; 118: cdef_idx0_cdf [4][2]
  [72 x i16],    ; 119: cdef_idx_cdf [6][8] stride 12
  i32,           ; 120: cdef_cfg (en[0] | n_str[1..4] | on_skiptx[5])
  ptr,           ; 121: cdef_map (1 byte per 16x16 unit)
  [18 x i16],    ; 122: intrabc_cdf (3 x 6 i16 = 36 bytes)
  i32            ; 123: qm_packed (bit0=en, bits4..7=qm_y, bits8..11=qm_u, bits12..15=qm_v)
}

; External constant tables from ir/avm_v15_cdf_core.ll
@avm_cdf_tx_split         = external constant [108 x i16]
@avm_cdf_tx_part_2d       = external constant [308 x i16]
@avm_cdf_tx_part_1d       = external constant [24 x i16]
@avm_cdf_tx_split_fsc     = external constant [54 x i16]
@avm_cdf_tx_part_2d_fsc   = external constant [154 x i16]
@avm_cdf_tx_part_1d_fsc   = external constant [12 x i16]
@avm_cdf_fsc              = external constant [144 x i16]
@avm_cdf_ccso             = external constant [36 x i16]
@avm_cdf_gdf              = external constant [6 x i16]
@avm_cdf_cdef_idx0        = external constant [24 x i16]
@avm_cdf_cdef_idx         = external constant [72 x i16]
@avm_cdf_intrabc          = external constant [18 x i16]
@avm_cdf_mrl_index        = external constant [24 x i16]
@avm_cdf_multi_mrl        = external constant [18 x i16]
@avm_cdf_dip              = external constant [18 x i16]
@avm_cdf_dip_mode         = external constant [10 x i16]
@avm_cdf_stx              = external constant [80 x i16]
@avm_cdf_stx_set          = external constant [11 x i16]
@avm_cdf_stx_set_adst     = external constant [8 x i16]
@avm_cdf_cctx             = external constant [11 x i16]
@avm_intra_md_txtp        = external constant [273 x i8]
@avm_cdf_rst_ns_wiener    = external constant [6 x i16]
@avm_cdf_delta_q          = external constant [12 x i16]
@avm_cdf_cfl              = external constant [18 x i16]
@avm_cdf_mhccp            = external constant [6 x i16]
@avm_cdf_mhccp_filter_dir = external constant [28 x i16]
@avm_cdf_cfl_type         = external constant [6 x i16]
@avm_cdf_bob_base_y_tok   = external constant [252 x i16]
@avm_cdf_br_y_tok_idtx    = external constant [672 x i16]
@avm_cdf_base_y_tok_idtx  = external constant [672 x i16]
@avm_cdf_sign_idtx        = external constant [648 x i16]
@avm_cdf_cfl_sign         = external constant [12 x i16]
@avm_cdf_cfl_alpha        = external constant [72 x i16]
@avm_cdf_txtp_ext_reduced = external constant [18 x i16]
@avm_cdf_txtp_ext         = external constant [33 x i16]
@avm_cdf_txtp_long32_dct0   = external constant [6 x i16]
@avm_cdf_txtp_intra_short1d = external constant [24 x i16]
@avm_cdf_do_split       = external constant [768 x i16]
@avm_cdf_do_sq_split    = external constant [96 x i16]
@avm_cdf_part_dir       = external constant [264 x i16]
@avm_cdf_y_mode_set     = external constant [8 x i16]
@avm_cdf_y_mode_idx     = external constant [36 x i16]
@avm_cdf_y_mode_off     = external constant [30 x i16]
@avm_cdf_uv_mode        = external constant [24 x i16]
@avm_cdf_palette_y_mode = external constant [6 x i16]
@avm_cdf_txb_skip       = external constant [2400 x i16]
@avm_cdf_v_txb_skip     = external constant [288 x i16]
@avm_cdf_eob16          = external constant [108 x i16]
@avm_cdf_eob32          = external constant [120 x i16]
@avm_cdf_eob64          = external constant [132 x i16]
@avm_cdf_eob128         = external constant [144 x i16]
@avm_cdf_eob256         = external constant [144 x i16]
@avm_cdf_eob512         = external constant [144 x i16]
@avm_cdf_eob1024        = external constant [144 x i16]
@avm_cdf_eob_extra      = external constant [24 x i16]
@avm_cdf_dc_sign        = external constant [288 x i16]
@avm_cdf_base_lf        = external constant [13200 x i16]
@avm_cdf_base_lf_eob    = external constant [720 x i16]
@avm_cdf_base           = external constant [6400 x i16]
@avm_cdf_base_eob       = external constant [560 x i16]
@avm_cdf_br_lf          = external constant [448 x i16]
@avm_cdf_br             = external constant [224 x i16]
@avm_cdf_base_lf_uv     = external constant [480 x i16]
@avm_cdf_base_lf_eob_uv = external constant [144 x i16]
@avm_cdf_base_uv        = external constant [384 x i16]
@avm_cdf_base_eob_uv    = external constant [112 x i16]
@avm_cdf_br_uv          = external constant [128 x i16]
@avm_v15_qstep_8bit     = external constant [256 x i32]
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
@avm_v15_scan_4x16      = external constant [64 x i16]
@avm_v15_scan_16x4      = external constant [64 x i16]
@avm_v15_scan_8x32      = external constant [256 x i16]
@avm_v15_scan_32x8      = external constant [256 x i16]
@avm_v15_scan_4x32      = external constant [128 x i16]
@avm_v15_scan_32x4      = external constant [128 x i16]

; Exact AVM v15.0.0 av2_prob_inc_tbl[15][16] (from avm_dsp/entcode.c)
@avm_prob_inc_tbl = private constant [240 x i16] [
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

@avm_reordered_y_mode = private constant [13 x i8] [
  i8 0, i8 9, i8 10, i8 11, i8 12, i8 3, i8 8, i8 1, i8 5, i8 4, i8 6, i8 2, i8 7
], align 1

; Exact AVM v15.0.0 default_mode_list_y[56] (from av2/common/reconintra.h:46)
@avm_default_mode_list_y = private constant [56 x i8] [
  i8 17, i8 45, i8 3,  i8 10, i8 24, i8 31, i8 38, i8 52,
  i8 15, i8 19, i8 43, i8 47, i8 1,  i8 5,  i8 8,  i8 12,
  i8 22, i8 26, i8 29, i8 33, i8 36, i8 40, i8 50, i8 54,
  i8 16, i8 18, i8 44, i8 46, i8 2,  i8 4,  i8 9,  i8 11,
  i8 23, i8 25, i8 30, i8 32, i8 37, i8 39, i8 51, i8 53,
  i8 14, i8 20, i8 42, i8 48, i8 0,  i8 6,  i8 7,  i8 13,
  i8 21, i8 27, i8 28, i8 34, i8 35, i8 41, i8 49, i8 55
], align 1

; Exact AVM v15.0.0 default_mode_list_uv[8] (V, H, D45, D135, D67, D113, D157, D203)
@avm_default_mode_list_uv = private constant [8 x i8] [
  i8 1, i8 2, i8 3, i8 4, i8 8, i8 5, i8 6, i8 7
], align 1

@avm_eob_group_start = private constant [12 x i32] [
  i32 0, i32 1, i32 2, i32 3, i32 5, i32 9, i32 17, i32 33, i32 65, i32 129, i32 257, i32 513
], align 4
@avm_eob_offset_bits = private constant [12 x i32] [
  i32 0, i32 0, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9
], align 4

declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias nocapture writeonly, ptr noalias nocapture readonly, i64, i1 immarg)
declare i32 @llvm.ctlz.i32(i32, i1 immarg)
declare i32 @llvm.bswap.i32(i32)
declare i32 @llvm.vector.reduce.add.v8i32(<8 x i32>)
declare i32 @llvm.vector.reduce.umin.v8i32(<8 x i32>)
declare i32 @llvm.vector.reduce.umax.v8i32(<8 x i32>)
declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_parse_seq_hdr_exact(ptr, ptr)
declare i32 @avm_v15_parse_frame_hdr_exact(ptr, ptr, i32, ptr)
declare void @avm_v15_intra_pred_8bit(ptr, i32, ptr, ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_cfl_pred_8bit(ptr, i32, ptr, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_cfl_mh_pred_8bit(ptr, i32, ptr, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_intra_pred_rect_8bit(ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_dip_pred_wh_8bit(ptr, i32, ptr, ptr, i32, i32, i32, i32)
declare void @avm_v15_idct2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_idct2d_wh_add_8bit(ptr, ptr, i32, i32, i32)
declare void @avm_v15_itx2d_wh_add_8bit(ptr, ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_itx2d_add_8bit(ptr, ptr, i32, i32, i32, i32)
declare void @avm_v15_stxfm_8bit(ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_cctx_8bit(ptr, ptr, i32, i32)
declare i32 @avm_v15_qm_weight(i32, i32, i32, i32, i32, i32)
declare void @avm_v15_idct2d_dc_add_8bit(i32, ptr, i32, i32)
declare void @avm_v15_idct2d_rect_add_8bit(ptr, ptr, i32, i32)

@avm_uv_mode_txtp = private constant [14 x i8] [
  i8 0, i8 16, i8 1, i8 0, i8 17, i8 16, i8 1, i8 1, i8 16, i8 17, i8 16, i8 1, i8 17, i8 0
], align 1
@avm_y_mode_to_dir_idx = private constant [8 x i8] [
  i8 2, i8 6, i8 0, i8 4, i8 3, i8 5, i8 7, i8 1
], align 1

@avm_inv_stx_map_adst = private constant [48 x i8] [
  i8 3, i8 1, i8 0, i8 2,
  i8 1, i8 3, i8 0, i8 2,
  i8 1, i8 3, i8 0, i8 2,
  i8 1, i8 3, i8 0, i8 2,
  i8 0, i8 2, i8 3, i8 1,
  i8 2, i8 1, i8 0, i8 3,
  i8 2, i8 1, i8 0, i8 3,
  i8 1, i8 0, i8 3, i8 2,
  i8 1, i8 0, i8 3, i8 2,
  i8 3, i8 1, i8 0, i8 2,
  i8 1, i8 3, i8 0, i8 2,
  i8 1, i8 3, i8 0, i8 2
], align 1

@avm_inv_stx_map = private constant [84 x i8] [
  i8 6, i8 1, i8 0, i8 5, i8 4, i8 3, i8 2,
  i8 1, i8 6, i8 0, i8 4, i8 2, i8 5, i8 3,
  i8 1, i8 6, i8 0, i8 4, i8 2, i8 5, i8 3,
  i8 2, i8 6, i8 0, i8 5, i8 1, i8 4, i8 3,
  i8 3, i8 4, i8 6, i8 1, i8 0, i8 2, i8 5,
  i8 4, i8 1, i8 3, i8 6, i8 0, i8 5, i8 2,
  i8 4, i8 1, i8 3, i8 6, i8 0, i8 5, i8 2,
  i8 5, i8 0, i8 6, i8 2, i8 1, i8 4, i8 3,
  i8 5, i8 0, i8 6, i8 2, i8 1, i8 4, i8 3,
  i8 6, i8 1, i8 0, i8 5, i8 4, i8 3, i8 2,
  i8 1, i8 6, i8 0, i8 4, i8 2, i8 5, i8 3,
  i8 1, i8 6, i8 0, i8 4, i8 2, i8 5, i8 3
], align 1

; ============================================================================
; 1. Exact AVM v15.0.0 MSAC Decoder (od_ec_dec_init / refill / normalize / symbol)
; ============================================================================

define private void @avm_msac_refill(ptr %m) {
entry:
  %p_buf = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 0
  %p_end = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 1
  %p_dif = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 2
  %p_cnt = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 4
  %buf0 = load ptr, ptr %p_buf, align 4
  %end  = load ptr, ptr %p_end, align 4
  %dif0 = load i64, ptr %p_dif, align 4
  %cnt0 = load i32, ptr %p_cnt, align 4
  %s0 = sub i32 40, %cnt0 ; OD_EC_WINDOW_SIZE(64) - 9 - (cnt + 15) = 40 - cnt
  %buf_p4 = getelementptr inbounds i8, ptr %buf0, i64 4
  %has_4 = icmp ule ptr %buf_p4, %end
  %s_ge24 = icmp sge i32 %s0, 24
  %do_4 = and i1 %has_4, %s_ge24
  br i1 %do_4, label %fast4, label %loop

fast4:
  %w32_le = load i32, ptr %buf0, align 1
  %w32_be = call i32 @llvm.bswap.i32(i32 %w32_le)
  %w64 = zext i32 %w32_be to i64
  %sh4_i = sub i32 %s0, 24
  %sh4_64 = zext i32 %sh4_i to i64
  %w_sh = shl i64 %w64, %sh4_64
  %dif4 = xor i64 %dif0, %w_sh
  %cnt4 = add i32 %cnt0, 32
  %s4   = sub i32 %s0, 32
  br label %loop

loop:
  %buf = phi ptr [ %buf0, %entry ], [ %buf_p4, %fast4 ], [ %buf_n, %body ]
  %dif = phi i64 [ %dif0, %entry ], [ %dif4, %fast4 ], [ %dif_n, %body ]
  %cnt = phi i32 [ %cnt0, %entry ], [ %cnt4, %fast4 ], [ %cnt_n, %body ]
  %s   = phi i32 [ %s0,   %entry ], [ %s4,   %fast4 ], [ %s_n,   %body ]
  %s_ge0 = icmp sge i32 %s, 0
  %has_b = icmp ult ptr %buf, %end
  %go = and i1 %s_ge0, %has_b
  br i1 %go, label %body, label %done

body:
  %b8 = load i8, ptr %buf, align 1
  %b64 = zext i8 %b8 to i64
  %s64 = zext i32 %s to i64
  %sh = shl i64 %b64, %s64
  %dif_n = xor i64 %dif, %sh
  %buf_n = getelementptr inbounds i8, ptr %buf, i64 1
  %cnt_n = add i32 %cnt, 8
  %s_n   = sub i32 %s, 8
  br label %loop

done:
  store ptr %buf, ptr %p_buf, align 4
  store i64 %dif, ptr %p_dif, align 4
  store i32 %cnt, ptr %p_cnt, align 4
  ret void
}

define void @avm_v15_msac_init(ptr %m, ptr %buf, i64 %sz) {
entry:
  %p_buf = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 0
  %p_end = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 1
  %p_dif = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 2
  %p_rng = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 3
  %p_cnt = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 4
  %end = getelementptr inbounds i8, ptr %buf, i64 %sz
  store ptr %buf, ptr %p_buf, align 4
  store ptr %end, ptr %p_end, align 4
  ; dif = ((1 << 48) - 1) -> in 64-bit window: (1ULL << 64) - 1 = -1?
  ; Exact od_ec_dec_init: dif = ((od_ec_window)1 << (OD_EC_WINDOW_SIZE - 1)) - 1; (wait: 0x7FFF_FFFF_FFFF_FFFF? No: ((1<<48)-1)<<16? Let's check: top 16 bits inverted!)
  ; In od_ec_dec_init: dec->dif = ((od_ec_window)1 << (OD_EC_WINDOW_SIZE - 1)) - 1 -> NO:
  ; dec->dif = (1ULL << (64 - 16)) - 1 ? No: dec->dif = (1 << 63) - 1? Wait:
  ; In AVM entdec.c: dec->dif = ((od_ec_window)1 << (OD_EC_WINDOW_SIZE - 1)) - 1? Let's use exact:
  ; dif starts at ((1ULL << 48) - 1)? No, refill does dif ^= (b ^ 0xFF) << s where s = 40 - cnt, cnt starts at -15 -> s = 55!
  ; Wait: byte 0 at bit 56..63 -> s = 56! s = 64 - 9 - (cnt + 15) = 40 - cnt -> when cnt=-15, s=55!
  ; Wait: OD_EC_WINDOW_SIZE = 64 -> bit 63 is sign/top, 16-bit c = dif >> 48!
  ; When cnt = -15: s = 40 - (-15) = 55, so byte 0 lands in bits 55..62 (bit 63 is 0, since rng = 32768 = 0x8000, c < 32768!).
  ; Initial dif = ((1ULL << 63) - 1) so bits 0..62 are all 1s, and xor with (b ^ 0xFF) << 55 sets bits 55..62 to b!
  store i64 9223372036854775807, ptr %p_dif, align 4 ; (1 << 63) - 1
  store i32 32768, ptr %p_rng, align 4
  store i32 -15, ptr %p_cnt, align 4
  call void @avm_msac_refill(ptr %m)
  ret void
}

define private void @avm_msac_normalize(ptr %m, i64 %dif, i32 %rng) {
entry:
  %lz = call i32 @llvm.ctlz.i32(i32 %rng, i1 true)
  %d = sub i32 %lz, 16
  %d64 = zext i32 %d to i64
  %rng_n = shl i32 %rng, %d
  %dif_sh = shl i64 %dif, %d64
  %mask = shl i64 1, %d64
  %ones = sub i64 %mask, 1
  %dif_n = or i64 %dif_sh, %ones
  %p_dif = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 2
  %p_rng = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 3
  %p_cnt = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 4
  %cnt0 = load i32, ptr %p_cnt, align 4
  %cnt_n = sub i32 %cnt0, %d
  store i64 %dif_n, ptr %p_dif, align 4
  store i32 %rng_n, ptr %p_rng, align 4
  store i32 %cnt_n, ptr %p_cnt, align 4
  %need = icmp slt i32 %cnt_n, 8
  br i1 %need, label %refill, label %done
refill:
  call void @avm_msac_refill(ptr %m)
  br label %done
done:
  ret void
}

; Exact AVM v15.0.0 avm_read_symbol (od_ec_decode_cdf_q15 + update_cdf)
; Ultra-fast alwaysinline MSAC readers for the TXB reverse-scan coefficient loop (ret==0 fast path + i16 SIMD CDF update!)
define internal i32 @avm_msac_read_q4_inline(ptr %m, ptr %cdf, i32 %allow_upd) alwaysinline {
entry:
  %p_dif = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 2
  %p_rng = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 3
  %dif = load i64, ptr %p_dif, align 4
  %r   = load i32, ptr %p_rng, align 4
  %c64 = lshr i64 %dif, 48
  %c   = trunc i64 %c64 to i32
  %rr  = lshr i32 %r, 8
  ; Scalar ldrh on critical path (avoids NEON->GPR umov.h bubble on every symbol!)
  %p0_16 = load i16, ptr %cdf, align 2
  %p0_32 = zext i16 %p0_16 to i32
  %pp0_a = lshr i32 %p0_32, 7
  %pp0_b = shl i32 %pp0_a, 4
  %pp0_c = add nuw nsw i32 %pp0_b, 12
  %pr0   = mul nuw i32 %rr, %pp0_c
  %v0_a  = lshr i32 %pr0, 7
  %v0_s  = shl i32 %v0_a, 3
  %is_nz = icmp ult i32 %c, %v0_s
  br i1 %is_nz, label %nz_path, label %ret0_path

ret0_path:
  %r0_new = sub i32 %r, %v0_s
  %v0_64 = zext i32 %v0_s to i64
  %v0_sh = shl i64 %v0_64, 48
  %dif0_new = sub i64 %dif, %v0_sh
  call void @avm_msac_normalize(ptr %m, i64 %dif0_new, i32 %r0_new)
  %u0 = icmp ne i32 %allow_upd, 0
  br i1 %u0, label %upd0, label %exit0
upd0:
  %qp16_0 = load <4 x i16>, ptr %cdf, align 2
  %p_cnt0 = getelementptr inbounds i16, ptr %cdf, i64 4
  %cnt0_16 = load i16, ptr %p_cnt0, align 2
  %cnt0 = zext i16 %cnt0_16 to i32
  %gt31_0 = icmp ugt i32 %cnt0, 31
  %gt15_0 = icmp ugt i32 %cnt0, 15
  %ti1_0 = select i1 %gt15_0, i64 6, i64 5
  %ti_0  = select i1 %gt31_0, i64 7, i64 %ti1_0
  %pr_0 = getelementptr inbounds i16, ptr %cdf, i64 %ti_0
  %ro_0 = load i16, ptr %pr_0, align 2
  %rate_0 = add nuw nsw i16 2, %ro_0
  %rv0_i = insertelement <4 x i16> poison, i16 %rate_0, i64 0
  %rv0 = shufflevector <4 x i16> %rv0_i, <4 x i16> poison, <4 x i32> zeroinitializer
  %dsub0 = lshr <4 x i16> %qp16_0, %rv0
  %out0 = sub <4 x i16> %qp16_0, %dsub0
  store <4 x i16> %out0, ptr %cdf, align 2
  %inc0 = icmp ult i32 %cnt0, 32
  %add0 = zext i1 %inc0 to i16
  %cnt0_n = add nuw nsw i16 %cnt0_16, %add0
  store i16 %cnt0_n, ptr %p_cnt0, align 2
  ret i32 0
exit0:
  ret i32 0

nz_path:
  ; Branchless pure scalar GPR check for ret = 1, 2, 3 (zero branch mispredicts, zero NEON->GPR umov!)
  %pc1 = getelementptr inbounds i16, ptr %cdf, i64 1
  %pc2 = getelementptr inbounds i16, ptr %cdf, i64 2
  %p1_16 = load i16, ptr %pc1, align 2
  %p2_16 = load i16, ptr %pc2, align 2
  %p1_32 = zext i16 %p1_16 to i32
  %p2_32 = zext i16 %p2_16 to i32
  %pp1_a = lshr i32 %p1_32, 7
  %pp1_b = shl i32 %pp1_a, 4
  %pp1_c = add nuw nsw i32 %pp1_b, 8
  %pr1   = mul nuw i32 %rr, %pp1_c
  %v1_a  = lshr i32 %pr1, 7
  %v1_s  = shl i32 %v1_a, 3
  %pp2_a = lshr i32 %p2_32, 7
  %pp2_b = shl i32 %pp2_a, 4
  %pp2_c = add nuw nsw i32 %pp2_b, 4
  %pr2   = mul nuw i32 %rr, %pp2_c
  %v2_a  = lshr i32 %pr2, 7
  %v2_s  = shl i32 %v2_a, 3
  %qlt1  = icmp ult i32 %c, %v1_s
  %qlt2  = icmp ult i32 %c, %v2_s
  %qret1 = select i1 %qlt1, i32 2, i32 1
  %qret  = select i1 %qlt2, i32 3, i32 %qret1
  %qu1   = select i1 %qlt1, i32 %v1_s, i32 %v0_s
  %qu_f  = select i1 %qlt2, i32 %v2_s, i32 %qu1
  %qv1   = select i1 %qlt1, i32 %v2_s, i32 %v1_s
  %qv_f  = select i1 %qlt2, i32 0, i32 %qv1
  %qr_new = sub i32 %qu_f, %qv_f
  %qv_f64 = zext i32 %qv_f to i64
  %qv_fsh = shl i64 %qv_f64, 48
  %qdif_new = sub i64 %dif, %qv_fsh
  call void @avm_msac_normalize(ptr %m, i64 %qdif_new, i32 %qr_new)
  %q_upd = icmp ne i32 %allow_upd, 0
  br i1 %q_upd, label %upd, label %exit
upd:
  %qp16 = load <4 x i16>, ptr %cdf, align 2
  %qlt_a = insertelement <4 x i1> <i1 true, i1 false, i1 false, i1 false>, i1 %qlt1, i64 1
  %qlt   = insertelement <4 x i1> %qlt_a, i1 %qlt2, i64 2
  %qp_cnt = getelementptr inbounds i16, ptr %cdf, i64 4
  %qcnt16 = load i16, ptr %qp_cnt, align 2
  %qcnt = zext i16 %qcnt16 to i32
  %qgt31 = icmp ugt i32 %qcnt, 31
  %qgt15 = icmp ugt i32 %qcnt, 15
  %qti1 = select i1 %qgt15, i64 6, i64 5
  %qti  = select i1 %qgt31, i64 7, i64 %qti1
  %qprate = getelementptr inbounds i16, ptr %cdf, i64 %qti
  %qro16 = load i16, ptr %qprate, align 2
  %qrate16 = add nuw nsw i16 2, %qro16
  %qrate_i = insertelement <4 x i16> poison, i16 %qrate16, i64 0
  %qrate_v = shufflevector <4 x i16> %qrate_i, <4 x i16> poison, <4 x i32> zeroinitializer
  %qd_sub = lshr <4 x i16> %qp16, %qrate_v
  %qv_sub = sub <4 x i16> %qp16, %qd_sub
  %qd_add0 = sub <4 x i16> <i16 -32768, i16 -32768, i16 -32768, i16 -32768>, %qp16
  %qd_add = lshr <4 x i16> %qd_add0, %qrate_v
  %qv_add = add <4 x i16> %qp16, %qd_add
  %qcv_n16 = select <4 x i1> %qlt, <4 x i16> %qv_add, <4 x i16> %qv_sub
  store <4 x i16> %qcv_n16, ptr %cdf, align 2
  %qinc_c = icmp ult i32 %qcnt, 32
  %qadd_c = zext i1 %qinc_c to i16
  %qcnt_n16 = add nuw nsw i16 %qcnt16, %qadd_c
  store i16 %qcnt_n16, ptr %qp_cnt, align 2
  ret i32 %qret
exit:
  ret i32 %qret
}

define internal i32 @avm_msac_read_q6_inline(ptr %m, ptr %cdf, i32 %allow_upd) alwaysinline {
entry:
  %p_dif = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 2
  %p_rng = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 3
  %dif = load i64, ptr %p_dif, align 4
  %r   = load i32, ptr %p_rng, align 4
  %c64 = lshr i64 %dif, 48
  %c   = trunc i64 %c64 to i32
  %rr  = lshr i32 %r, 8
  ; Scalar ldrh on critical path (avoids NEON->GPR umov.h bubble on every LF symbol!)
  %p0_16 = load i16, ptr %cdf, align 2
  %p0_32 = zext i16 %p0_16 to i32
  %pp0_a = lshr i32 %p0_32, 7
  %pp0_b = shl i32 %pp0_a, 4
  %pp0_c = add nuw nsw i32 %pp0_b, 13
  %pr0   = mul nuw i32 %rr, %pp0_c
  %v0_a  = lshr i32 %pr0, 7
  %v0_s  = shl i32 %v0_a, 3
  %is_nz = icmp ult i32 %c, %v0_s
  br i1 %is_nz, label %nz_path, label %ret0_path

ret0_path:
  %r0_new = sub i32 %r, %v0_s
  %v0_64 = zext i32 %v0_s to i64
  %v0_sh = shl i64 %v0_64, 48
  %dif0_new = sub i64 %dif, %v0_sh
  call void @avm_msac_normalize(ptr %m, i64 %dif0_new, i32 %r0_new)
  %u0 = icmp ne i32 %allow_upd, 0
  br i1 %u0, label %upd0, label %exit0
upd0:
  %q8p16_0 = load <8 x i16>, ptr %cdf, align 2
  %p_cnt0 = getelementptr inbounds i16, ptr %cdf, i64 6
  %cnt0_16 = load i16, ptr %p_cnt0, align 2
  %cnt0 = zext i16 %cnt0_16 to i32
  %gt31_0 = icmp ugt i32 %cnt0, 31
  %gt15_0 = icmp ugt i32 %cnt0, 15
  %ti1_0 = select i1 %gt15_0, i64 8, i64 7
  %ti_0  = select i1 %gt31_0, i64 9, i64 %ti1_0
  %pr_0 = getelementptr inbounds i16, ptr %cdf, i64 %ti_0
  %ro_0 = load i16, ptr %pr_0, align 2
  %rate_0 = add nuw nsw i16 2, %ro_0
  %rv0_i = insertelement <8 x i16> poison, i16 %rate_0, i64 0
  %rv0 = shufflevector <8 x i16> %rv0_i, <8 x i16> poison, <8 x i32> zeroinitializer
  %dsub0 = lshr <8 x i16> %q8p16_0, %rv0
  %sub0 = sub <8 x i16> %q8p16_0, %dsub0
  %out0 = select <8 x i1> <i1 true, i1 true, i1 true, i1 true, i1 true, i1 false, i1 false, i1 false>, <8 x i16> %sub0, <8 x i16> %q8p16_0
  store <8 x i16> %out0, ptr %cdf, align 2
  %inc0 = icmp ult i32 %cnt0, 32
  %add0 = zext i1 %inc0 to i16
  %cnt0_n = add nuw nsw i16 %cnt0_16, %add0
  store i16 %cnt0_n, ptr %p_cnt0, align 2
  ret i32 0
exit0:
  ret i32 0

nz_path:
  %q8p16 = load <8 x i16>, ptr %cdf, align 2
  %q8p32 = zext <8 x i16> %q8p16 to <8 x i32>
  %q8pp0 = lshr <8 x i32> %q8p32, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %q8pp1 = shl <8 x i32> %q8pp0, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %q8pp = add nuw nsw <8 x i32> %q8pp1, <i32 13, i32 10, i32 8, i32 5, i32 2, i32 0, i32 0, i32 0>
  %q8rr_i = insertelement <8 x i32> poison, i32 %rr, i64 0
  %q8rr = shufflevector <8 x i32> %q8rr_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %q8prod = mul <8 x i32> %q8rr, %q8pp
  %q8v0 = lshr <8 x i32> %q8prod, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %q8v_raw = shl <8 x i32> %q8v0, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %q8v = select <8 x i1> <i1 true, i1 true, i1 true, i1 true, i1 true, i1 false, i1 false, i1 false>, <8 x i32> %q8v_raw, <8 x i32> zeroinitializer
  %q8c_i = insertelement <8 x i32> poison, i32 %c, i64 0
  %q8c = shufflevector <8 x i32> %q8c_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %q8lt = icmp ult <8 x i32> %q8c, %q8v
  %q8ones = zext <8 x i1> %q8lt to <8 x i32>
  %q8ret = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %q8ones)
  %q8r_i = insertelement <8 x i32> poison, i32 %r, i64 0
  %q8r_v = shufflevector <8 x i32> %q8r_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %q8u_cand = select <8 x i1> %q8lt, <8 x i32> %q8v, <8 x i32> %q8r_v
  %q8v_cand = select <8 x i1> %q8lt, <8 x i32> zeroinitializer, <8 x i32> %q8v
  %q8uf = call i32 @llvm.vector.reduce.umin.v8i32(<8 x i32> %q8u_cand)
  %q8vf = call i32 @llvm.vector.reduce.umax.v8i32(<8 x i32> %q8v_cand)
  %q8r_new = sub i32 %q8uf, %q8vf
  %q8vf64 = zext i32 %q8vf to i64
  %q8vfsh = shl i64 %q8vf64, 48
  %q8dif_new = sub i64 %dif, %q8vfsh
  call void @avm_msac_normalize(ptr %m, i64 %q8dif_new, i32 %q8r_new)
  %q8_upd = icmp ne i32 %allow_upd, 0
  br i1 %q8_upd, label %upd, label %exit
upd:
  %q8p_cnt = getelementptr inbounds i16, ptr %cdf, i64 6
  %q8cnt16 = load i16, ptr %q8p_cnt, align 2
  %q8cnt = zext i16 %q8cnt16 to i32
  %q8gt31 = icmp ugt i32 %q8cnt, 31
  %q8gt15 = icmp ugt i32 %q8cnt, 15
  %q8ti1 = select i1 %q8gt15, i64 8, i64 7
  %q8ti  = select i1 %q8gt31, i64 9, i64 %q8ti1
  %q8prate = getelementptr inbounds i16, ptr %cdf, i64 %q8ti
  %q8ro16 = load i16, ptr %q8prate, align 2
  %q8rate16 = add nuw nsw i16 2, %q8ro16
  %q8rate_i = insertelement <8 x i16> poison, i16 %q8rate16, i64 0
  %q8rate_v = shufflevector <8 x i16> %q8rate_i, <8 x i16> poison, <8 x i32> zeroinitializer
  %q8d_sub = lshr <8 x i16> %q8p16, %q8rate_v
  %q8v_sub = sub <8 x i16> %q8p16, %q8d_sub
  %q8d_add0 = sub <8 x i16> <i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32768>, %q8p16
  %q8d_add = lshr <8 x i16> %q8d_add0, %q8rate_v
  %q8v_add = add <8 x i16> %q8p16, %q8d_add
  %q8cv_16 = select <8 x i1> %q8lt, <8 x i16> %q8v_add, <8 x i16> %q8v_sub
  %q8cv_out = select <8 x i1> <i1 true, i1 true, i1 true, i1 true, i1 true, i1 false, i1 false, i1 false>, <8 x i16> %q8cv_16, <8 x i16> %q8p16
  store <8 x i16> %q8cv_out, ptr %cdf, align 2
  %q8inc_c = icmp ult i32 %q8cnt, 32
  %q8add_c = zext i1 %q8inc_c to i16
  %q8cnt_n16 = add nuw nsw i16 %q8cnt16, %q8add_c
  store i16 %q8cnt_n16, ptr %q8p_cnt, align 2
  ret i32 %q8ret
exit:
  ret i32 %q8ret
}

define i32 @avm_v15_msac_read_symbol(ptr %m, ptr %cdf, i32 %nsyms, i32 %allow_upd) {
entry:
  %p_dif = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 2
  %p_rng = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 3
  %dif = load i64, ptr %p_dif, align 4
  %r   = load i32, ptr %p_rng, align 4
  %c64 = lshr i64 %dif, 48
  %c   = trunc i64 %c64 to i32
  %rr  = lshr i32 %r, 8
  %is_bin = icmp eq i32 %nsyms, 2
  br i1 %is_bin, label %bin_fast, label %chk_q4

chk_q4:
  %is_q4 = icmp eq i32 %nsyms, 4
  br i1 %is_q4, label %q4_fast, label %chk_q8

chk_q8:
  %ge5 = icmp sge i32 %nsyms, 5
  %le8 = icmp sle i32 %nsyms, 8
  %is_q8 = and i1 %ge5, %le8
  br i1 %is_q8, label %q8_fast, label %gen_init

; Fast branchless <8 x i32> SIMD path for nsyms in {5, 6, 7, 8} (coeff_base_lf, eob_pt_16/64/256/1024!)
q8_fast:
  %nm1_8 = sub i32 %nsyms, 1
  %vnm1_i = insertelement <8 x i32> poison, i32 %nm1_8, i64 0
  %vnm1 = shufflevector <8 x i32> %vnm1_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vvalid = icmp ult <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>, %vnm1
  %row_idx8 = sub i32 %nsyms, 2
  %row_off8 = shl i32 %row_idx8, 4
  %row_off8_64 = zext i32 %row_off8 to i64
  %pinc8 = getelementptr inbounds [240 x i16], ptr @avm_prob_inc_tbl, i64 0, i64 %row_off8_64
  %inc8_16 = load <8 x i16>, ptr %pinc8, align 2
  %vmin_p = zext <8 x i16> %inc8_16 to <8 x i32>
  %q8p16 = load <8 x i16>, ptr %cdf, align 2
  %q8p32 = zext <8 x i16> %q8p16 to <8 x i32>
  %q8pp0 = lshr <8 x i32> %q8p32, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %q8pp1 = shl <8 x i32> %q8pp0, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %q8pp = add <8 x i32> %q8pp1, %vmin_p
  %q8rr_i = insertelement <8 x i32> poison, i32 %rr, i64 0
  %q8rr = shufflevector <8 x i32> %q8rr_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %q8prod = mul <8 x i32> %q8rr, %q8pp
  %q8v0 = lshr <8 x i32> %q8prod, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %q8v_raw = shl <8 x i32> %q8v0, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %q8v = select <8 x i1> %vvalid, <8 x i32> %q8v_raw, <8 x i32> zeroinitializer
  %q8c_i = insertelement <8 x i32> poison, i32 %c, i64 0
  %q8c = shufflevector <8 x i32> %q8c_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %q8lt = icmp ult <8 x i32> %q8c, %q8v
  %q8ones = zext <8 x i1> %q8lt to <8 x i32>
  %q8ret = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %q8ones)
  %q8r_i = insertelement <8 x i32> poison, i32 %r, i64 0
  %q8r_v = shufflevector <8 x i32> %q8r_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %q8u_cand = select <8 x i1> %q8lt, <8 x i32> %q8v, <8 x i32> %q8r_v
  %q8v_cand = select <8 x i1> %q8lt, <8 x i32> zeroinitializer, <8 x i32> %q8v
  %q8uf = call i32 @llvm.vector.reduce.umin.v8i32(<8 x i32> %q8u_cand)
  %q8vf = call i32 @llvm.vector.reduce.umax.v8i32(<8 x i32> %q8v_cand)
  %q8r_new = sub i32 %q8uf, %q8vf
  %q8vf64 = zext i32 %q8vf to i64
  %q8vfsh = shl i64 %q8vf64, 48
  %q8dif_new = sub i64 %dif, %q8vfsh
  call void @avm_msac_normalize(ptr %m, i64 %q8dif_new, i32 %q8r_new)
  %q8_upd = icmp ne i32 %allow_upd, 0
  br i1 %q8_upd, label %q8_upd_bb, label %q8_exit

q8_upd_bb:
  %q8ns64 = zext i32 %nsyms to i64
  %q8p_cnt = getelementptr inbounds i16, ptr %cdf, i64 %q8ns64
  %q8cnt16 = load i16, ptr %q8p_cnt, align 2
  %q8cnt = zext i16 %q8cnt16 to i32
  %q8gt31 = icmp ugt i32 %q8cnt, 31
  %q8gt15 = icmp ugt i32 %q8cnt, 15
  %q8ti1 = select i1 %q8gt15, i64 2, i64 1
  %q8ti  = select i1 %q8gt31, i64 3, i64 %q8ti1
  %q8ridx = add nuw nsw i64 %q8ns64, %q8ti
  %q8prate = getelementptr inbounds i16, ptr %cdf, i64 %q8ridx
  %q8ro16 = load i16, ptr %q8prate, align 2
  %q8ro = zext i16 %q8ro16 to i32
  %q8rate = add nuw nsw i32 2, %q8ro
  %q8rate_i = insertelement <8 x i32> poison, i32 %q8rate, i64 0
  %q8rate_v = shufflevector <8 x i32> %q8rate_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %q8d_sub = lshr <8 x i32> %q8p32, %q8rate_v
  %q8v_sub = sub <8 x i32> %q8p32, %q8d_sub
  %q8d_add0 = sub <8 x i32> <i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768>, %q8p32
  %q8d_add = lshr <8 x i32> %q8d_add0, %q8rate_v
  %q8v_add = add <8 x i32> %q8p32, %q8d_add
  %q8cv_c = select <8 x i1> %q8lt, <8 x i32> %q8v_add, <8 x i32> %q8v_sub
  %q8cv_16 = trunc <8 x i32> %q8cv_c to <8 x i16>
  %q8cv_out = select <8 x i1> %vvalid, <8 x i16> %q8cv_16, <8 x i16> %q8p16
  store <8 x i16> %q8cv_out, ptr %cdf, align 2
  %q8inc_c = icmp ult i32 %q8cnt, 32
  %q8add_c = zext i1 %q8inc_c to i32
  %q8cnt_n = add nuw nsw i32 %q8cnt, %q8add_c
  %q8cnt_n16 = trunc i32 %q8cnt_n to i16
  store i16 %q8cnt_n16, ptr %q8p_cnt, align 2
  ret i32 %q8ret

q8_exit:
  ret i32 %q8ret

; Fast branchless <4 x i32> SIMD path for nsyms == 4 (coeff_base, coeff_br, partition, mv_joint)
q4_fast:
  %qp16 = load <4 x i16>, ptr %cdf, align 2
  %qp32 = zext <4 x i16> %qp16 to <4 x i32>
  %qpp0 = lshr <4 x i32> %qp32, <i32 7, i32 7, i32 7, i32 7>
  %qpp1 = shl <4 x i32> %qpp0, <i32 4, i32 4, i32 4, i32 4>
  %qpp = add nuw nsw <4 x i32> %qpp1, <i32 12, i32 8, i32 4, i32 0>
  %qrr_i = insertelement <4 x i32> poison, i32 %rr, i64 0
  %qrr = shufflevector <4 x i32> %qrr_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qprod = mul nuw <4 x i32> %qrr, %qpp
  %qv0 = lshr <4 x i32> %qprod, <i32 7, i32 7, i32 7, i32 7>
  %qv = shl <4 x i32> %qv0, <i32 3, i32 3, i32 3, i32 3>
  %qc_i = insertelement <4 x i32> poison, i32 %c, i64 0
  %qc = shufflevector <4 x i32> %qc_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qlt = icmp ult <4 x i32> %qc, %qv
  %qlt0 = extractelement <4 x i1> %qlt, i64 0
  %qlt1 = extractelement <4 x i1> %qlt, i64 1
  %qlt2 = extractelement <4 x i1> %qlt, i64 2
  %qret0 = zext i1 %qlt0 to i32
  %qret1 = zext i1 %qlt1 to i32
  %qret2 = zext i1 %qlt2 to i32
  %qret01 = add nuw nsw i32 %qret0, %qret1
  %qret = add nuw nsw i32 %qret01, %qret2
  %qv_0 = extractelement <4 x i32> %qv, i64 0
  %qv_1 = extractelement <4 x i32> %qv, i64 1
  %qv_2 = extractelement <4 x i32> %qv, i64 2
  %qu_a = select i1 %qlt0, i32 %qv_0, i32 %r
  %qu_b = select i1 %qlt1, i32 %qv_1, i32 %qu_a
  %qu_f = select i1 %qlt2, i32 %qv_2, i32 %qu_b
  %qv_a = select i1 %qlt0, i32 %qv_1, i32 %qv_0
  %qv_b = select i1 %qlt1, i32 %qv_2, i32 %qv_a
  %qv_f = select i1 %qlt2, i32 0, i32 %qv_b
  %qr_new = sub i32 %qu_f, %qv_f
  %qv_f64 = zext i32 %qv_f to i64
  %qv_fsh = shl i64 %qv_f64, 48
  %qdif_new = sub i64 %dif, %qv_fsh
  call void @avm_msac_normalize(ptr %m, i64 %qdif_new, i32 %qr_new)
  %q_upd = icmp ne i32 %allow_upd, 0
  br i1 %q_upd, label %q4_upd, label %q4_exit

q4_upd:
  %qp_cnt = getelementptr inbounds i16, ptr %cdf, i64 4
  %qcnt16 = load i16, ptr %qp_cnt, align 2
  %qcnt = zext i16 %qcnt16 to i32
  %qgt31 = icmp ugt i32 %qcnt, 31
  %qgt15 = icmp ugt i32 %qcnt, 15
  %qti1 = select i1 %qgt15, i64 6, i64 5
  %qti  = select i1 %qgt31, i64 7, i64 %qti1
  %qprate = getelementptr inbounds i16, ptr %cdf, i64 %qti
  %qro16 = load i16, ptr %qprate, align 2
  %qro = zext i16 %qro16 to i32
  %qrate = add nuw nsw i32 2, %qro
  %qrate_i = insertelement <4 x i32> poison, i32 %qrate, i64 0
  %qrate_v = shufflevector <4 x i32> %qrate_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qd_sub = lshr <4 x i32> %qp32, %qrate_v
  %qv_sub = sub <4 x i32> %qp32, %qd_sub
  %qd_add0 = sub <4 x i32> <i32 32768, i32 32768, i32 32768, i32 32768>, %qp32
  %qd_add = lshr <4 x i32> %qd_add0, %qrate_v
  %qv_add = add <4 x i32> %qp32, %qd_add
  %qcv_n = select <4 x i1> %qlt, <4 x i32> %qv_add, <4 x i32> %qv_sub
  %qcv_n16 = trunc <4 x i32> %qcv_n to <4 x i16>
  store <4 x i16> %qcv_n16, ptr %cdf, align 2
  %qinc_c = icmp ult i32 %qcnt, 32
  %qadd_c = zext i1 %qinc_c to i32
  %qcnt_n = add nuw nsw i32 %qcnt, %qadd_c
  %qcnt_n16 = trunc i32 %qcnt_n to i16
  store i16 %qcnt_n16, ptr %qp_cnt, align 2
  ret i32 %qret

q4_exit:
  ret i32 %qret

; Fast branchless path for nsyms == 2 (binary symbol, ~60% of all MSAC calls)
bin_fast:
  %bp16 = load i16, ptr %cdf, align 2
  %bp32 = zext i16 %bp16 to i32
  %bpp0 = lshr i32 %bp32, 7
  %bpp1 = shl i32 %bpp0, 4
  %bpp = add nuw nsw i32 %bpp1, 8
  %bprod = mul nuw i32 %rr, %bpp
  %bv0 = lshr i32 %bprod, 7
  %bv  = shl i32 %bv0, 3
  %bbit = icmp ult i32 %c, %bv
  %bret = zext i1 %bbit to i32
  %br0 = sub i32 %r, %bv
  %br_new = select i1 %bbit, i32 %bv, i32 %br0
  %bv64 = zext i32 %bv to i64
  %bvsh = shl i64 %bv64, 48
  %bdif0 = sub i64 %dif, %bvsh
  %bdif_new = select i1 %bbit, i64 %dif, i64 %bdif0
  call void @avm_msac_normalize(ptr %m, i64 %bdif_new, i32 %br_new)
  %b_upd = icmp ne i32 %allow_upd, 0
  br i1 %b_upd, label %bin_upd, label %bin_exit

bin_upd:
  %bp_cnt = getelementptr inbounds i16, ptr %cdf, i64 2
  %bcnt16 = load i16, ptr %bp_cnt, align 2
  %bcnt = zext i16 %bcnt16 to i32
  %bgt31 = icmp ugt i32 %bcnt, 31
  %bgt15 = icmp ugt i32 %bcnt, 15
  %bti1 = select i1 %bgt15, i64 4, i64 3
  %bti  = select i1 %bgt31, i64 5, i64 %bti1
  %bprate = getelementptr inbounds i16, ptr %cdf, i64 %bti
  %bro16 = load i16, ptr %bprate, align 2
  %bro = zext i16 %bro16 to i32
  %brate = add nuw nsw i32 2, %bro
  %bd_sub = lshr i32 %bp32, %brate
  %bv_sub = sub i32 %bp32, %bd_sub
  %bd_add0 = sub i32 32768, %bp32
  %bd_add = lshr i32 %bd_add0, %brate
  %bv_add = add i32 %bp32, %bd_add
  %bcv_n = select i1 %bbit, i32 %bv_add, i32 %bv_sub
  %bcv_n16 = trunc i32 %bcv_n to i16
  store i16 %bcv_n16, ptr %cdf, align 2
  %binc_c = icmp ult i32 %bcnt, 32
  %badd_c = zext i1 %binc_c to i32
  %bcnt_n = add nuw nsw i32 %bcnt, %badd_c
  %bcnt_n16 = trunc i32 %bcnt_n to i16
  store i16 %bcnt_n16, ptr %bp_cnt, align 2
  ret i32 %bret

bin_exit:
  ret i32 %bret

gen_init:
  %row_idx = sub i32 %nsyms, 2
  %row_off = shl i32 %row_idx, 4
  br label %loop

loop:
  %ret = phi i32 [ 0, %gen_init ], [ %ret_n, %loop_cont ]
  %u   = phi i32 [ %r, %gen_init ], [ %v, %loop_cont ]
  %ret64 = zext i32 %ret to i64
  %pc = getelementptr inbounds i16, ptr %cdf, i64 %ret64
  %p16 = load i16, ptr %pc, align 2
  %p32 = zext i16 %p16 to i32
  %pp0 = lshr i32 %p32, 7
  %pp1 = shl i32 %pp0, 4
  %inc_idx = add i32 %row_off, %ret
  %inc_idx64 = zext i32 %inc_idx to i64
  %pinc = getelementptr inbounds [240 x i16], ptr @avm_prob_inc_tbl, i64 0, i64 %inc_idx64
  %inc16 = load i16, ptr %pinc, align 2
  %inc32 = zext i16 %inc16 to i32
  %pp = add i32 %pp1, %inc32
  %prod = mul i32 %rr, %pp
  %v0 = lshr i32 %prod, 7
  %v  = shl i32 %v0, 3
  %more = icmp ult i32 %c, %v
  br i1 %more, label %loop_cont, label %found

loop_cont:
  %ret_n = add i32 %ret, 1
  br label %loop

found:
  %r_new = sub i32 %u, %v
  %v64 = zext i32 %v to i64
  %vsh = shl i64 %v64, 48
  %dif_new = sub i64 %dif, %vsh
  call void @avm_msac_normalize(ptr %m, i64 %dif_new, i32 %r_new)

  %do_upd = icmp ne i32 %allow_upd, 0
  br i1 %do_upd, label %upd_init, label %exit

upd_init:
  ; Exact AVM v15.0.0 update_cdf(cdf, ret, nsyms) — split into [0..ret-1] (+add) and [ret..nm1-1] (-sub)
  %ns64 = sext i32 %nsyms to i64
  %p_cnt = getelementptr inbounds i16, ptr %cdf, i64 %ns64
  %cnt16 = load i16, ptr %p_cnt, align 2
  %cnt = zext i16 %cnt16 to i32
  %gt31 = icmp ugt i32 %cnt, 31
  %gt15 = icmp ugt i32 %cnt, 15
  %ti1 = select i1 %gt15, i32 1, i32 0
  %ti  = select i1 %gt31, i32 2, i32 %ti1
  %ridx0 = add i32 %nsyms, 1
  %ridx = add i32 %ridx0, %ti
  %ridx64 = sext i32 %ridx to i64
  %prate = getelementptr inbounds i16, ptr %cdf, i64 %ridx64
  %ro16 = load i16, ptr %prate, align 2
  %ro = zext i16 %ro16 to i32
  %rate = add nuw nsw i32 2, %ro
  %nm1 = sub i32 %nsyms, 1
  %has_lo = icmp sgt i32 %ret, 0
  br i1 %has_lo, label %upd_lo, label %upd_hi_chk

upd_lo:
  %ul = phi i32 [ 0, %upd_init ], [ %ul_n, %upd_lo ]
  %ul64 = zext i32 %ul to i64
  %pul = getelementptr inbounds i16, ptr %cdf, i64 %ul64
  %cvl16 = load i16, ptr %pul, align 2
  %cvl = zext i16 %cvl16 to i32
  %dl = sub i32 32768, %cvl
  %sl = lshr i32 %dl, %rate
  %cvl_n = add i32 %cvl, %sl
  %cvl_n16 = trunc i32 %cvl_n to i16
  store i16 %cvl_n16, ptr %pul, align 2
  %ul_n = add nuw nsw i32 %ul, 1
  %ul_d = icmp sge i32 %ul_n, %ret
  br i1 %ul_d, label %upd_hi_chk, label %upd_lo

upd_hi_chk:
  %has_hi = icmp slt i32 %ret, %nm1
  br i1 %has_hi, label %upd_hi, label %upd_cnt

upd_hi:
  %uh = phi i32 [ %ret, %upd_hi_chk ], [ %uh_n, %upd_hi ]
  %uh64 = zext i32 %uh to i64
  %puh = getelementptr inbounds i16, ptr %cdf, i64 %uh64
  %cvh16 = load i16, ptr %puh, align 2
  %cvh = zext i16 %cvh16 to i32
  %sh = lshr i32 %cvh, %rate
  %cvh_n = sub i32 %cvh, %sh
  %cvh_n16 = trunc i32 %cvh_n to i16
  store i16 %cvh_n16, ptr %puh, align 2
  %uh_n = add nuw nsw i32 %uh, 1
  %uh_d = icmp sge i32 %uh_n, %nm1
  br i1 %uh_d, label %upd_cnt, label %upd_hi

upd_cnt:
  %inc_c = icmp ult i32 %cnt, 32
  %add_c = zext i1 %inc_c to i32
  %cnt_n = add i32 %cnt, %add_c
  %cnt_n16 = trunc i32 %cnt_n to i16
  store i16 %cnt_n16, ptr %p_cnt, align 2
  br label %exit

exit:
  ret i32 %ret
}

; Exact AVM v15.0.0 bypass bit (od_ec_decode_bool_bypass: rng unchanged!)
define internal i32 @avm_msac_read_bit_inline(ptr %m) alwaysinline {
entry:
  %p_dif = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 2
  %p_rng = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 3
  %p_cnt = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 4
  %dif = load i64, ptr %p_dif, align 4
  %r   = load i32, ptr %p_rng, align 4
  %cnt = load i32, ptr %p_cnt, align 4
  %r64 = zext i32 %r to i64
  %vw  = shl i64 %r64, 47
  %ge  = icmp uge i64 %dif, %vw
  %dif_sub = sub i64 %dif, %vw
  %dif1 = select i1 %ge, i64 %dif_sub, i64 %dif
  %ret  = select i1 %ge, i32 0, i32 1
  %dp1 = add i64 %dif1, 1
  %dsh = shl i64 %dp1, 1
  %dif_n = sub i64 %dsh, 1
  %cnt_n = sub i32 %cnt, 1
  store i64 %dif_n, ptr %p_dif, align 4
  store i32 %cnt_n, ptr %p_cnt, align 4
  %need = icmp slt i32 %cnt_n, 8
  br i1 %need, label %refill, label %done
refill:
  call void @avm_msac_refill(ptr %m)
  br label %done
done:
  ret i32 %ret
}

define i32 @avm_v15_msac_read_bit(ptr %m) {
entry:
  %p_dif = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 2
  %p_rng = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 3
  %p_cnt = getelementptr inbounds %AvmMsac, ptr %m, i32 0, i32 4
  %dif = load i64, ptr %p_dif, align 4
  %r   = load i32, ptr %p_rng, align 4
  %cnt = load i32, ptr %p_cnt, align 4
  %r64 = zext i32 %r to i64
  %vw  = shl i64 %r64, 47
  %ge  = icmp uge i64 %dif, %vw
  %dif_sub = sub i64 %dif, %vw
  %dif1 = select i1 %ge, i64 %dif_sub, i64 %dif
  %ret  = select i1 %ge, i32 0, i32 1
  ; od_ec_dec_bypass_normalize(dec, dif1, 1): dif = ((dif1 + 1) << 1) - 1; cnt -= 1;
  %dp1 = add i64 %dif1, 1
  %dsh = shl i64 %dp1, 1
  %dif_n = sub i64 %dsh, 1
  %cnt_n = sub i32 %cnt, 1
  store i64 %dif_n, ptr %p_dif, align 4
  store i32 %cnt_n, ptr %p_cnt, align 4
  %need = icmp slt i32 %cnt_n, 8
  br i1 %need, label %refill, label %done
refill:
  call void @avm_msac_refill(ptr %m)
  br label %done
done:
  ret i32 %ret
}

define i32 @avm_v15_msac_read_literal(ptr %m, i32 %bits) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i_n, %body ]
  %acc = phi i32 [ 0, %entry ], [ %acc_n, %body ]
  %done = icmp sge i32 %i, %bits
  br i1 %done, label %exit, label %body
body:
  %b = call i32 @avm_v15_msac_read_bit(ptr %m)
  %sh = shl i32 %acc, 1
  %acc_n = or i32 %sh, %b
  %i_n = add i32 %i, 1
  br label %loop
exit:
  ret i32 %acc
}

define i32 @avm_v15_msac_read_unary(ptr %m, i32 %max_val) {
entry:
  br label %loop
loop:
  %v = phi i32 [ 0, %entry ], [ %v_n, %body ]
  %done = icmp sge i32 %v, %max_val
  br i1 %done, label %exit, label %body
body:
  %b = call i32 @avm_v15_msac_read_bit(ptr %m)
  %is1 = icmp ne i32 %b, 0
  %v_n = add i32 %v, 1
  br i1 %is1, label %exit, label %loop
exit:
  ret i32 %v
}

; ============================================================================
; 2. Core Tile Context Initialization
; ============================================================================

define void @avm_v15_core_ctx_init(ptr %ctx, i32 %base_qindex, i32 %allow_upd,
                                    i32 %w, i32 %h, ptr %y, ptr %u, ptr %v) {
entry:
  ; q_ctx: q<=90 -> 0, q<=140 -> 1, q<=190 -> 2, else 3
  %le90  = icmp sle i32 %base_qindex, 90
  %le140 = icmp sle i32 %base_qindex, 140
  %le190 = icmp sle i32 %base_qindex, 190
  %q2 = select i1 %le190, i32 2, i32 3
  %q1 = select i1 %le140, i32 1, i32 %q2
  %qc = select i1 %le90,  i32 0, i32 %q1
  %qc64 = sext i32 %qc to i64

  ; Copy mode CDFs
  %p0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p0, ptr align 2 @avm_cdf_do_split, i64 1536, i1 false)
  %p1 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 1
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p1, ptr align 2 @avm_cdf_do_sq_split, i64 192, i1 false)
  %p2 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 2
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p2, ptr align 2 @avm_cdf_y_mode_set, i64 16, i1 false)
  %p3 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 3
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p3, ptr align 2 @avm_cdf_y_mode_idx, i64 72, i1 false)
  %p4 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p4, ptr align 2 @avm_cdf_y_mode_off, i64 60, i1 false)
  %p5 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 5
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p5, ptr align 2 @avm_cdf_uv_mode, i64 48, i1 false)

  ; Copy Q-bucketed coefficient CDFs
  %p6 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 6
  %o6 = mul i64 %qc64, 600
  %s6 = getelementptr inbounds i16, ptr @avm_cdf_txb_skip, i64 %o6
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p6, ptr align 2 %s6, i64 1200, i1 false)

  %p7 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 7
  %o7 = mul i64 %qc64, 72
  %s7 = getelementptr inbounds i16, ptr @avm_cdf_v_txb_skip, i64 %o7
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p7, ptr align 2 %s7, i64 144, i1 false)

  %p8 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 8
  %o8 = mul i64 %qc64, 27
  %s8 = getelementptr inbounds i16, ptr @avm_cdf_eob16, i64 %o8
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p8, ptr align 2 %s8, i64 54, i1 false)

  %p9 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 9
  %o9 = mul i64 %qc64, 30
  %s9 = getelementptr inbounds i16, ptr @avm_cdf_eob32, i64 %o9
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p9, ptr align 2 %s9, i64 60, i1 false)

  %p10 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 10
  %o10 = mul i64 %qc64, 33
  %s10 = getelementptr inbounds i16, ptr @avm_cdf_eob64, i64 %o10
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p10, ptr align 2 %s10, i64 66, i1 false)

  %p11 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 11
  %o11 = mul i64 %qc64, 36
  %s11 = getelementptr inbounds i16, ptr @avm_cdf_eob128, i64 %o11
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p11, ptr align 2 %s11, i64 72, i1 false)

  %p12 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 12
  %s12 = getelementptr inbounds i16, ptr @avm_cdf_eob256, i64 %o11
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p12, ptr align 2 %s12, i64 72, i1 false)

  %p13 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 13
  %s13 = getelementptr inbounds i16, ptr @avm_cdf_eob512, i64 %o11
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p13, ptr align 2 %s13, i64 72, i1 false)

  %p14 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 14
  %s14 = getelementptr inbounds i16, ptr @avm_cdf_eob1024, i64 %o11
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p14, ptr align 2 %s14, i64 72, i1 false)

  %p15 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 15
  %o15 = mul i64 %qc64, 6
  %s15 = getelementptr inbounds i16, ptr @avm_cdf_eob_extra, i64 %o15
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p15, ptr align 2 %s15, i64 12, i1 false)

  %p16 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 16
  %s16 = getelementptr inbounds i16, ptr @avm_cdf_dc_sign, i64 %o7
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p16, ptr align 2 %s16, i64 144, i1 false)

  %p17 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 17
  %o17 = mul i64 %qc64, 3300
  %s17 = getelementptr inbounds i16, ptr @avm_cdf_base_lf, i64 %o17
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p17, ptr align 2 %s17, i64 6600, i1 false)

  %p18 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 18
  %o18 = mul i64 %qc64, 180
  %s18 = getelementptr inbounds i16, ptr @avm_cdf_base_lf_eob, i64 %o18
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p18, ptr align 2 %s18, i64 360, i1 false)

  %p19 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 19
  %o19 = mul i64 %qc64, 1600
  %s19 = getelementptr inbounds i16, ptr @avm_cdf_base, i64 %o19
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p19, ptr align 2 %s19, i64 3200, i1 false)

  %p20 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 20
  %o20 = mul i64 %qc64, 140
  %s20 = getelementptr inbounds i16, ptr @avm_cdf_base_eob, i64 %o20
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p20, ptr align 2 %s20, i64 280, i1 false)

  %p21 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 21
  %o21 = mul i64 %qc64, 112
  %s21 = getelementptr inbounds i16, ptr @avm_cdf_br_lf, i64 %o21
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p21, ptr align 2 %s21, i64 224, i1 false)

  %p22 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 22
  %o22 = mul i64 %qc64, 56
  %s22 = getelementptr inbounds i16, ptr @avm_cdf_br, i64 %o22
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p22, ptr align 2 %s22, i64 112, i1 false)

  %p23 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 23
  %o23 = mul i64 %qc64, 120
  %s23 = getelementptr inbounds i16, ptr @avm_cdf_base_lf_uv, i64 %o23
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p23, ptr align 2 %s23, i64 240, i1 false)

  %p24 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 24
  %s24 = getelementptr inbounds i16, ptr @avm_cdf_base_lf_eob_uv, i64 %o11
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p24, ptr align 2 %s24, i64 72, i1 false)

  %p25 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 25
  %o25 = mul i64 %qc64, 96
  %s25 = getelementptr inbounds i16, ptr @avm_cdf_base_uv, i64 %o25
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p25, ptr align 2 %s25, i64 192, i1 false)

  %p26 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 26
  %o26 = mul i64 %qc64, 28
  %s26 = getelementptr inbounds i16, ptr @avm_cdf_base_eob_uv, i64 %o26
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p26, ptr align 2 %s26, i64 56, i1 false)

  %p27 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 27
  %o27 = mul i64 %qc64, 32
  %s27 = getelementptr inbounds i16, ptr @avm_cdf_br_uv, i64 %o27
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p27, ptr align 2 %s27, i64 64, i1 false)

  ; Zero neighbor contexts (1024+64+1024+64+3072+192 = 5440) + SDP UV contexts
  %p28 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 28
  call void @llvm.memset.p0.i64(ptr align 1 %p28, i8 0, i64 5440, i1 false)
  %p96 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 96
  call void @llvm.memset.p0.i64(ptr align 1 %p96, i8 0, i64 1088, i1 false)
  %p100 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 100
  store i32 0, ptr %p100, align 4
  %p101 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  store i32 0, ptr %p101, align 4
  %p102 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 102
  store i32 0, ptr %p102, align 4

  ; Store frame parameters
  %q64 = sext i32 %base_qindex to i64
  %pq = getelementptr inbounds [256 x i32], ptr @avm_v15_qstep_8bit, i64 0, i64 %q64
  %qstep = load i32, ptr %pq, align 4
  %wp7 = add i32 %w, 7
  %mic0 = lshr i32 %wp7, 3
  %mic = shl i32 %mic0, 1
  %hp7 = add i32 %h, 7
  %mir0 = lshr i32 %hp7, 3
  %mir = shl i32 %mir0, 1
  %uvs = lshr i32 %w, 1

  %f34 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %f38 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %f40 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 40
  %f41 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 41
  %f42 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 42
  %f43 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 43
  %f44 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 44
  %f45 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 45

  store i32 %w, ptr %f34, align 4
  store i32 %h, ptr %f35, align 4
  store i32 %mic, ptr %f36, align 4
  store i32 %mir, ptr %f37, align 4
  store i32 %qstep, ptr %f38, align 4
  store i32 %allow_upd, ptr %f39, align 4
  store i32 0, ptr %f40, align 4
  store i32 %w, ptr %f41, align 4
  store i32 %uvs, ptr %f42, align 4
  store ptr %y, ptr %f43, align 4
  store ptr %u, ptr %f44, align 4
  store ptr %v, ptr %f45, align 4
  %f46 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 46
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f46, ptr align 2 @avm_cdf_palette_y_mode, i64 12, i1 false)
  %f47 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 47
  store i32 1, ptr %f47, align 4
  %f49 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  store i32 15, ptr %f49, align 4
  %f50 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  store i32 0, ptr %f50, align 4
  %f51 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 51
  %f52 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 52
  %f53 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %f54 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 54
  %f55 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 55
  store i32 0,           ptr %f51, align 4
  store i32 0,           ptr %f52, align 4
  store i32 %base_qindex, ptr %f53, align 4
  store i32 %base_qindex, ptr %f54, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f55, ptr align 2 @avm_cdf_delta_q, i64 24, i1 false)
  %f56 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 56
  %f57 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 57
  %f58 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 58
  %f59 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 59
  %f60 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 60
  %f61 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 61
  %f62 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62
  %f63 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 63
  store i32 0, ptr %f56, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f57, ptr align 2 @avm_cdf_cfl,       i64 36,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f58, ptr align 2 @avm_cdf_cfl_type,  i64 12,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f59, ptr align 2 @avm_cdf_cfl_sign,  i64 24,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f60, ptr align 2 @avm_cdf_cfl_alpha, i64 144, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %f61, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %f62, i8 0, i64 64,   i1 false)
  store i32 0, ptr %f63, align 4
  %f64 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 64
  %f65 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 65
  %f66 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 66
  %f67 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  store i32 2, ptr %f64, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f65, ptr align 2 @avm_cdf_txtp_ext_reduced, i64 36, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f66, ptr align 2 @avm_cdf_txtp_ext,         i64 66, i1 false)
  %f103 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 103
  %f104 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 104
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f103, ptr align 2 @avm_cdf_txtp_long32_dct0,   i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f104, ptr align 2 @avm_cdf_txtp_intra_short1d, i64 48, i1 false)
  store i32 0, ptr %f67, align 4
  %f68 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 68
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f68, ptr align 2 @avm_cdf_rst_ns_wiener, i64 12, i1 false)
  %f69 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 69
  %f70 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 70
  store i32 0,      ptr %f69, align 4
  store i32 %qstep, ptr %f70, align 4
  %f71 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 71
  %f72 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 72
  %f73 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 73
  %f74 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 74
  store i32 1, ptr %f71, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f72, ptr align 2 @avm_cdf_tx_split,   i64 216, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f73, ptr align 2 @avm_cdf_tx_part_2d, i64 616, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f74, ptr align 2 @avm_cdf_tx_part_1d, i64 48,  i1 false)
  %f114 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 114
  %f115 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 115
  %f116 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 116
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f114, ptr align 2 @avm_cdf_tx_split_fsc,   i64 108, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f115, ptr align 2 @avm_cdf_tx_part_2d_fsc, i64 308, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f116, ptr align 2 @avm_cdf_tx_part_1d_fsc, i64 24,  i1 false)
  %f75 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %f76 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 76
  %f77 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 77
  %f78 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 78
  %f79 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 79
  %f80 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 80
  %f81 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  store i32 0, ptr %f75, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f76, ptr align 2 @avm_cdf_fsc,       i64 288, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f77, ptr align 2 @avm_cdf_mrl_index, i64 48,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f78, ptr align 2 @avm_cdf_multi_mrl, i64 36,  i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %f79, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %f80, i8 0, i64 64,   i1 false)
  store i32 0, ptr %f81, align 4
  %f82 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 82
  %f83 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 83
  %f84 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 84
  %f85 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 85
  %f86 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 86
  %f87 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 87
  %f88 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 88
  %f89 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 89
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f82, ptr align 2 @avm_cdf_dip,          i64 36,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f83, ptr align 2 @avm_cdf_dip_mode,     i64 20,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f84, ptr align 2 @avm_cdf_stx,          i64 160, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f85, ptr align 2 @avm_cdf_stx_set,      i64 22,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f86, ptr align 2 @avm_cdf_stx_set_adst, i64 16,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f87, ptr align 2 @avm_cdf_cctx,         i64 22,  i1 false)
  store i32 0, ptr %f88, align 4
  store i32 0, ptr %f89, align 4
  %f90 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 90
  %f91 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 91
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f90, ptr align 2 @avm_cdf_mhccp,            i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f91, ptr align 2 @avm_cdf_mhccp_filter_dir, i64 56, i1 false)
  %f92 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 92
  %o92 = mul i64 %qc64, 63
  %s92 = getelementptr inbounds i16, ptr @avm_cdf_bob_base_y_tok, i64 %o92
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f92, ptr align 2 %s92, i64 126, i1 false)
  %f93 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 93
  %o93 = mul i64 %qc64, 168
  %s93 = getelementptr inbounds i16, ptr @avm_cdf_br_y_tok_idtx, i64 %o93
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f93, ptr align 2 %s93, i64 336, i1 false)
  %f94 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 94
  %o94 = mul i64 %qc64, 168
  %s94 = getelementptr inbounds i16, ptr @avm_cdf_base_y_tok_idtx, i64 %o94
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f94, ptr align 2 %s94, i64 336, i1 false)
  %f95 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 95
  %o95 = mul i64 %qc64, 162
  %s95 = getelementptr inbounds i16, ptr @avm_cdf_sign_idtx, i64 %o95
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f95, ptr align 2 %s95, i64 324, i1 false)
  %f105 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 105
  %f106 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 106
  %f107 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 107
  %f108 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 108
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f105, ptr align 2 @avm_cdf_ccso, i64 72, i1 false)
  store i32 0, ptr %f106, align 4
  store i32 0, ptr %f107, align 4
  call void @llvm.memset.p0.i64(ptr align 1 %f108, i8 0, i64 192, i1 false)
  %f109 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 109
  %f110 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 110
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f109, ptr align 2 @avm_cdf_gdf, i64 12, i1 false)
  store i32 0, ptr %f110, align 4
  %f111 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 111
  %f112 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 112
  %f113 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 113
  store ptr null, ptr %f111, align 8
  store ptr null, ptr %f112, align 8
  store i32 0, ptr %f113, align 4
  %f117 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 117
  store ptr null, ptr %f117, align 8
  %f118 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 118
  %f119 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 119
  %f120 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 120
  %f121 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 121
  %f122 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 122
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f118, ptr align 2 @avm_cdf_cdef_idx0, i64 48, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f119, ptr align 2 @avm_cdf_cdef_idx, i64 144, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f122, ptr align 2 @avm_cdf_intrabc, i64 36, i1 false)
  store i32 0, ptr %f120, align 4
  store ptr null, ptr %f121, align 8
  %f123 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 123
  store i32 0, ptr %f123, align 4
  ret void
}

; size_to_tx_type_group_vh_lookup[bw_sh * 5 + bh_sh] (for bw_sh, bh_sh in 1..4)
@avm_tx_part_vh_ctx = private constant [25 x i8] [
  i8 0, i8 0,  i8 0,  i8 0,  i8 0,
  i8 0, i8 0,  i8 1,  i8 10, i8 10,
  i8 0, i8 2,  i8 3,  i8 4,  i8 12,
  i8 0, i8 11, i8 5,  i8 6,  i8 7,
  i8 0, i8 11, i8 13, i8 8,  i8 9
], align 1

define void @avm_v15_set_tx_mode(ptr %ctx, i32 %tx_mode) {
entry:
  %f71 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 71
  store i32 %tx_mode, ptr %f71, align 4
  ret void
}

; Normative AV2 read_tx_part (dav2d/src/decode.c:1542-1641, reduced_tx_part_set=0, lossless=0, fsc=0)
define i32 @avm_v15_read_tx_part(ptr %ctx, ptr %m, i32 %bw_sh, i32 %bh_sh, i32 %is_inter) {
entry:
  %f71 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 71
  %txm = load i32, ptr %f71, align 4
  %is_sw = icmp eq i32 %txm, 2
  br i1 %is_sw, label %chk_sz, label %ret0
chk_sz:
  %max_gt = icmp sgt i32 %bw_sh, %bh_sh
  %max_s  = select i1 %max_gt, i32 %bw_sh, i32 %bh_sh
  %min_s  = select i1 %max_gt, i32 %bh_sh, i32 %bw_sh
  %ok_min = icmp sgt i32 %max_s, 0
  %ok_max = icmp sle i32 %max_s, 4
  %ok_sz  = and i1 %ok_min, %ok_max
  br i1 %ok_sz, label %do_split, label %ret0
do_split:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %diff = sub i32 %max_s, %min_s
  %is_wide = icmp sge i32 %diff, 2
  %sum_m1_0 = add i32 %bw_sh, %bh_sh
  %sum_m1 = sub i32 %sum_m1_0, 1
  %szctx = select i1 %is_wide, i32 8, i32 %sum_m1
  %is_fsc = icmp eq i32 %is_inter, 2
  %sp_b0 = mul i32 %is_inter, 9
  %sp_b1 = add i32 %sp_b0, %szctx
  %sp_o  = mul i32 %sp_b1, 6
  %sp_64 = zext i32 %sp_o to i64
  %p_spc_norm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 72, i64 %sp_64
  %sp_fsc_o = mul i32 %szctx, 6
  %sp_fsc_64 = zext i32 %sp_fsc_o to i64
  %p_spc_fsc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 114, i64 %sp_fsc_64
  %p_spc = select i1 %is_fsc, ptr %p_spc_fsc, ptr %p_spc_norm
  %is_sp = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_spc, i32 2, i32 %upd)
  %sp_nz = icmp ne i32 %is_sp, 0
  br i1 %sp_nz, label %chk_2d, label %ret0
chk_2d:
  %ge_8x8 = icmp sge i32 %min_s, 1
  br i1 %ge_8x8, label %rd_2d, label %chk_1d
rd_2d:
  %vh_i0 = mul i32 %bw_sh, 5
  %vh_i  = add i32 %vh_i0, %bh_sh
  %vh_64 = zext i32 %vh_i to i64
  %p_vhl = getelementptr inbounds [25 x i8], ptr @avm_tx_part_vh_ctx, i64 0, i64 %vh_64
  %vh_c8 = load i8, ptr %p_vhl, align 1
  %vh_c  = zext i8 %vh_c8 to i32
  %t2_b0 = mul i32 %is_inter, 14
  %t2_b1 = add i32 %t2_b0, %vh_c
  %t2_o  = mul i32 %t2_b1, 11
  %t2_64 = zext i32 %t2_o to i64
  %p_t2c_norm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 73, i64 %t2_64
  %t2_fsc_o = mul i32 %vh_c, 11
  %t2_fsc_64 = zext i32 %t2_fsc_o to i64
  %p_t2c_fsc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 115, i64 %t2_fsc_64
  %p_t2c = select i1 %is_fsc, ptr %p_t2c_fsc, ptr %p_t2c_norm
  %sym2d = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_t2c, i32 7, i32 %upd)
  %tp2d  = add i32 %sym2d, 1
  ret i32 %tp2d
chk_1d:
  %ge_16 = icmp sge i32 %max_s, 2
  br i1 %ge_16, label %rd_1d, label %ret_4x8
rd_1d:
  %c1d_b = icmp sge i32 %bw_sh, 2
  %c1d   = zext i1 %c1d_b to i32
  %t1_b0 = shl i32 %is_inter, 1
  %t1_b1 = add i32 %t1_b0, %c1d
  %t1_o  = mul i32 %t1_b1, 6
  %t1_64 = zext i32 %t1_o to i64
  %p_t1c_norm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 74, i64 %t1_64
  %t1_fsc_o = mul i32 %c1d, 6
  %t1_fsc_64 = zext i32 %t1_fsc_o to i64
  %p_t1c_fsc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 116, i64 %t1_fsc_64
  %p_t1c = select i1 %is_fsc, ptr %p_t1c_fsc, ptr %p_t1c_norm
  %p4w   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_t1c, i32 2, i32 %upd)
  %p4w2  = shl i32 %p4w, 1
  %tp1a  = add i32 2, %c1d
  %tp1d  = add i32 %tp1a, %p4w2
  ret i32 %tp1d
ret_4x8:
  ; 4x8 -> TX_PARTITION_H (2), 8x4 -> TX_PARTITION_V (3)
  %is_8x4 = icmp sgt i32 %bw_sh, %bh_sh
  %tp48 = select i1 %is_8x4, i32 3, i32 2
  ret i32 %tp48
ret0:
  ret i32 0
}

define void @avm_v15_set_red_txtp(ptr %ctx, i32 %rtx) {
entry:
  %f64 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 64
  store i32 %rtx, ptr %f64, align 4
  ret void
}

define void @avm_v15_set_cfl(ptr %ctx, i32 %en) {
entry:
  %f56 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 56
  store i32 %en, ptr %f56, align 4
  ret void
}

define void @avm_v15_clear_cfl_blk(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi) {
entry:
  %c_ok = icmp sgt i32 %bw_mi, 0
  br i1 %c_ok, label %ac_l, label %lc_chk
ac_l:
  %ci = phi i32 [ 0, %entry ], [ %ci_n, %ac_l ]
  %cc = add i32 %mi_col, %ci
  %cc64 = sext i32 %cc to i64
  %pac = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 61, i64 %cc64
  store i8 0, ptr %pac, align 1
  %ci_n = add nuw nsw i32 %ci, 1
  %cic = icmp slt i32 %ci_n, %bw_mi
  br i1 %cic, label %ac_l, label %lc_chk
lc_chk:
  %r_ok = icmp sgt i32 %bh_mi, 0
  br i1 %r_ok, label %lc_l, label %ret_now
lc_l:
  %ri = phi i32 [ 0, %lc_chk ], [ %ri_n, %lc_l ]
  %rr0 = add i32 %mi_row, %ri
  %rr = and i32 %rr0, 63
  %rr64 = sext i32 %rr to i64
  %plr = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62, i64 %rr64
  store i8 0, ptr %plr, align 1
  %ri_n = add nuw nsw i32 %ri, 1
  %ric = icmp slt i32 %ri_n, %bh_mi
  br i1 %ric, label %lc_l, label %ret_now
ret_now:
  ret void
}

define void @avm_v15_clear_ym_blk(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi) {
entry:
  %c_ok = icmp sgt i32 %bw_mi, 0
  br i1 %c_ok, label %ac_l, label %lc_chk
ac_l:
  %ci = phi i32 [ 0, %entry ], [ %ci_n, %ac_l ]
  %cc = add i32 %mi_col, %ci
  %cc64 = sext i32 %cc to i64
  %pac = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 30, i64 %cc64
  store i8 0, ptr %pac, align 1
  %ci_n = add nuw nsw i32 %ci, 1
  %cic = icmp slt i32 %ci_n, %bw_mi
  br i1 %cic, label %ac_l, label %lc_chk
lc_chk:
  %r_ok = icmp sgt i32 %bh_mi, 0
  br i1 %r_ok, label %lc_l, label %ret_now
lc_l:
  %ri = phi i32 [ 0, %lc_chk ], [ %ri_n, %lc_l ]
  %rr0 = add i32 %mi_row, %ri
  %rr = and i32 %rr0, 63
  %rr64 = sext i32 %rr to i64
  %plr = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31, i64 %rr64
  store i8 0, ptr %plr, align 1
  %ri_n = add nuw nsw i32 %ri, 1
  %ric = icmp slt i32 %ri_n, %bh_mi
  br i1 %ric, label %lc_l, label %ret_now
ret_now:
  ret void
}

define i32 @avm_v15_get_qstep_8bit(i32 %q) {
entry:
  %q0 = call i32 @llvm.smax.i32(i32 %q, i32 0)
  %q1 = call i32 @llvm.smin.i32(i32 %q0, i32 255)
  %q64 = zext i32 %q1 to i64
  %pq = getelementptr inbounds [256 x i32], ptr @avm_v15_qstep_8bit, i64 0, i64 %q64
  %qs = load i32, ptr %pq, align 4
  ret i32 %qs
}

; Spec-exact AV2 clip_qidx(qidx, delta, 255) -> qstep lookup (dav2d/src/quantizer.h:38)
define i32 @avm_v15_calc_uv_qstep(i32 %cur_q, i32 %uv_dq) {
entry:
  %is_q0  = icmp eq i32 %cur_q, 0
  %dq_le0 = icmp sle i32 %uv_dq, 0
  %is_ll  = and i1 %is_q0, %dq_le0
  %q_sum  = add i32 %cur_q, %uv_dq
  %q_cl0  = call i32 @llvm.smax.i32(i32 %q_sum, i32 1)
  %q_cl1  = call i32 @llvm.smin.i32(i32 %q_cl0, i32 255)
  %q_fin  = select i1 %is_ll, i32 0, i32 %q_cl1
  %qs     = call i32 @avm_v15_get_qstep_8bit(i32 %q_fin)
  ret i32 %qs
}

define void @avm_v15_set_uv_dq(ptr %ctx, i32 %uv_dq) {
entry:
  %f53 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %f69 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 69
  %f70 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 70
  store i32 %uv_dq, ptr %f69, align 4
  %cq  = load i32, ptr %f53, align 4
  %qsu = call i32 @avm_v15_calc_uv_qstep(i32 %cq, i32 %uv_dq)
  store i32 %qsu, ptr %f70, align 4
  ret void
}

define void @avm_v15_set_delta_q(ptr %ctx, i32 %dq_packed, i32 %base_q) {
entry:
  %pres = and i32 %dq_packed, 1
  %res  = lshr i32 %dq_packed, 1
  %f51  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 51
  %f52  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 52
  %f53  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %f54  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 54
  store i32 %pres,   ptr %f51, align 4
  store i32 %res,    ptr %f52, align 4
  store i32 %base_q, ptr %f53, align 4
  store i32 %base_q, ptr %f54, align 4
  ret void
}

define void @avm_v15_reset_tile_q(ptr %ctx) {
entry:
  %f53 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %f54 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 54
  %f38 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  %f69 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 69
  %f70 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 70
  %bq  = load i32, ptr %f54, align 4
  store i32 %bq, ptr %f53, align 4
  %qs  = call i32 @avm_v15_get_qstep_8bit(i32 %bq)
  store i32 %qs, ptr %f38, align 4
  %udq = load i32, ptr %f69, align 4
  %qsu = call i32 @avm_v15_calc_uv_qstep(i32 %bq, i32 %udq)
  store i32 %qsu, ptr %f70, align 4
  ret void
}

define void @avm_v15_set_gdf(ptr %ctx, i32 %fh36) {
entry:
  %f110 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 110
  store i32 %fh36, ptr %f110, align 4
  ret void
}

define void @avm_v15_decode_gdf(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col) {
entry:
  %f101 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  %pm   = load i32, ptr %f101, align 4
  %has_luma = icmp ne i32 %pm, 2
  %f110 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 110
  %cfg  = load i32, ptr %f110, align 4
  %en   = and i32 %cfg, 3
  %is_ad0 = icmp eq i32 %en, 2
  %is_ad  = and i1 %has_luma, %is_ad0
  br i1 %is_ad, label %chk_al, label %ret_gd
ret_gd:
  ret void
chk_al:
  %sh0   = lshr i32 %cfg, 2
  %sh    = and i32 %sh0, 3
  %sh_al = add i32 4, %sh
  %step  = shl i32 1, %sh_al
  %msk   = sub i32 %step, 1
  %rc_or = or i32 %mi_row, %mi_col
  %rc_m  = and i32 %rc_or, %msk
  %at_al = icmp eq i32 %rc_m, 0
  br i1 %at_al, label %rd_gd, label %ret_gd
rd_gd:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %f109 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 109, i64 0
  %flg = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %f109, i32 2, i32 %upd)
  %f112 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 112
  %gmap = load ptr, ptr %f112, align 8
  %has_gm = icmp ne ptr %gmap, null
  br i1 %has_gm, label %gm_wr, label %ret_gd
gm_wr:
  %f113 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 113
  %sbs = load i32, ptr %f113, align 4
  %nu = shl i32 1, %sh
  %by0 = lshr i32 %mi_row, 4
  %bx0 = lshr i32 %mi_col, 4
  %flg8 = trunc i32 %flg to i8
  br label %gm_y
gm_y:
  %gy = phi i32 [ 0, %gm_wr ], [ %gyn, %gm_yn ]
  %gyd = icmp sge i32 %gy, %nu
  br i1 %gyd, label %ret_gd, label %gm_x_init
gm_x_init:
  %uy = add i32 %by0, %gy
  %uy_s = mul i32 %uy, %sbs
  br label %gm_x
gm_x:
  %gx = phi i32 [ 0, %gm_x_init ], [ %gxn, %gm_x_nx ]
  %gxd = icmp sge i32 %gx, %nu
  br i1 %gxd, label %gm_yn, label %gm_x_bd
gm_x_bd:
  %ux = add i32 %bx0, %gx
  %ux_ok = icmp slt i32 %ux, %sbs
  %uidx = add i32 %uy_s, %ux
  %ui_ok = icmp slt i32 %uidx, 4096
  %gm_ok = and i1 %ux_ok, %ui_ok
  br i1 %gm_ok, label %gm_x_st, label %gm_x_nx
gm_x_st:
  %u64 = zext i32 %uidx to i64
  %pg = getelementptr inbounds i8, ptr %gmap, i64 %u64
  store i8 %flg8, ptr %pg, align 1
  br label %gm_x_nx
gm_x_nx:
  %gxn = add nuw nsw i32 %gx, 1
  br label %gm_x
gm_yn:
  %gyn = add nuw nsw i32 %gy, 1
  br label %gm_y
}

define void @avm_v15_set_filter_maps(ptr %ctx, ptr %ccso_map, ptr %gdf_map, i32 %sb64_stride) {
entry:
  %f111 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 111
  %f112 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 112
  %f113 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 113
  store ptr %ccso_map, ptr %f111, align 8
  store ptr %gdf_map, ptr %f112, align 8
  store i32 %sb64_stride, ptr %f113, align 4
  ret void
}

define void @avm_v15_set_lr_noskip(ptr %ctx, ptr %grid) {
entry:
  %f117 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 117
  store ptr %grid, ptr %f117, align 8
  ret void
}

define void @avm_v15_set_ccso(ptr %ctx, i32 %fh35) {
entry:
  %f106 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 106
  store i32 %fh35, ptr %f106, align 4
  ret void
}

define void @avm_v15_set_tile_col_start(ptr %ctx, i32 %mi_col_start) {
entry:
  %f107 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 107
  store i32 %mi_col_start, ptr %f107, align 4
  ret void
}

define void @avm_v15_set_cdef(ptr %ctx, i32 %cfg, ptr %cdef_map) {
entry:
  %f120 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 120
  %f121 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 121
  store i32 %cfg, ptr %f120, align 4
  store ptr %cdef_map, ptr %f121, align 8
  ret void
}

define void @avm_v15_decode_cdef_idx(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %skip_txfm) {
entry:
  %f101 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  %pm   = load i32, ptr %f101, align 4
  %has_luma = icmp ne i32 %pm, 2
  %eff_skip = select i1 %has_luma, i32 %skip_txfm, i32 0
  %f120 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 120
  %cfg  = load i32, ptr %f120, align 4
  %en0  = and i32 %cfg, 1
  %is_en = icmp ne i32 %en0, 0
  %osk0 = lshr i32 %cfg, 5
  %osk  = and i32 %osk0, 1
  %sk_z = icmp eq i32 %eff_skip, 0
  %os_ok = icmp ne i32 %osk, 0
  %sk_ok = or i1 %sk_z, %os_ok
  %f121 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 121
  %cmap = load ptr, ptr %f121, align 8
  %has_map = icmp ne ptr %cmap, null
  %ok0  = and i1 %is_en, %sk_ok
  %ok   = and i1 %ok0, %has_map
  br i1 %ok, label %chk_unit, label %ret_now
ret_now:
  ret void
chk_unit:
  %f113 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 113
  %ust = load i32, ptr %f113, align 4
  %ur  = lshr i32 %mi_row, 4
  %uc  = lshr i32 %mi_col, 4
  %uo0 = mul i32 %ur, %ust
  %uo  = add i32 %uo0, %uc
  %uo64 = zext i32 %uo to i64
  %cptr = getelementptr inbounds i8, ptr %cmap, i64 %uo64
  %cur8 = load i8, ptr %cptr, align 1
  %cur  = sext i8 %cur8 to i32
  %uninit = icmp eq i32 %cur, -1
  br i1 %uninit, label %do_dec, label %ret_now
do_dec:
  %nstr0 = lshr i32 %cfg, 1
  %nstr  = and i32 %nstr0, 15
  %is_n1 = icmp sle i32 %nstr, 1
  br i1 %is_n1, label %splat_val, label %rd_ctx
rd_ctx:
  %f107 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 107
  %tc_st = load i32, ptr %f107, align 4
  %mc_m16 = sub i32 %mi_col, 16
  %have_l = icmp sge i32 %mc_m16, %tc_st
  %f49  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sbm  = load i32, ptr %f49, align 4
  %mr_al = and i32 %mi_row, -16
  %mr_sb = and i32 %mr_al, %sbm
  %have_t = icmp ne i32 %mr_sb, 0
  br i1 %have_l, label %ld_l, label %no_l
ld_l:
  %pl = getelementptr inbounds i8, ptr %cptr, i64 -1
  %lv8 = load i8, ptr %pl, align 1
  %lv = sext i8 %lv8 to i32
  br label %chk_t
no_l:
  br label %chk_t
chk_t:
  %lidx = phi i32 [ %lv, %ld_l ], [ -1, %no_l ]
  br i1 %have_t, label %ld_t, label %no_t
ld_t:
  %ust64 = zext i32 %ust to i64
  %neg_ust = sub i64 0, %ust64
  %pt = getelementptr inbounds i8, ptr %cptr, i64 %neg_ust
  %tv8 = load i8, ptr %pt, align 1
  %tv = sext i8 %tv8 to i32
  br label %calc_ctx
no_t:
  br label %calc_ctx
calc_ctx:
  %tidx = phi i32 [ %tv, %ld_t ], [ -1, %no_t ]
  %l_is0 = icmp eq i32 %lidx, 0
  %t_is0 = icmp eq i32 %tidx, 0
  %li0   = zext i1 %l_is0 to i32
  %ti0   = zext i1 %t_is0 to i32
  %both_lt = and i1 %have_l, %have_t
  br i1 %both_lt, label %ctx_both, label %ctx_edge
ctx_both:
  %c_sum = add i32 %li0, %ti0
  %c_eq2 = icmp eq i32 %c_sum, 2
  %c_e2i = zext i1 %c_eq2 to i32
  %c_b   = add i32 %c_sum, %c_e2i
  br label %rd_sym0
ctx_edge:
  %hl_0 = and i1 %have_l, %l_is0
  %ht_0 = and i1 %have_t, %t_is0
  %e_or = or i1 %hl_0, %ht_0
  %c_e  = select i1 %e_or, i32 2, i32 0
  br label %rd_sym0
rd_sym0:
  %c_fin = phi i32 [ %c_b, %ctx_both ], [ %c_e, %ctx_edge ]
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %co0 = mul i32 %c_fin, 6
  %co0_64 = zext i32 %co0 to i64
  %pc0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 118, i64 %co0_64
  %s0  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pc0, i32 2, i32 %upd)
  %is_z = icmp ne i32 %s0, 0
  br i1 %is_z, label %splat_val, label %chk_n2
chk_n2:
  %is_n2 = icmp eq i32 %nstr, 2
  br i1 %is_n2, label %splat_val, label %rd_rem
rd_rem:
  %rem  = sub i32 %nstr, 3
  %nsym = add i32 %rem, 2
  %co1  = mul i32 %rem, 12
  %co1_64 = zext i32 %co1 to i64
  %pc1  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 119, i64 %co1_64
  %s1   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pc1, i32 %nsym, i32 %upd)
  %v_rem = add i32 %s1, 1
  br label %splat_val
splat_val:
  %v_fin = phi i32 [ 0, %do_dec ], [ 0, %rd_sym0 ], [ 1, %chk_n2 ], [ %v_rem, %rd_rem ]
  %v8 = trunc i32 %v_fin to i8
  %bw_u0 = lshr i32 %bw_mi, 4
  %bh_u0 = lshr i32 %bh_mi, 4
  %bw_u  = call i32 @llvm.smax.i32(i32 %bw_u0, i32 1)
  %bh_u  = call i32 @llvm.smax.i32(i32 %bh_u0, i32 1)
  br label %sp_y
sp_y:
  %sy = phi i32 [ 0, %splat_val ], [ %syn, %sp_ye ]
  %syd = icmp sge i32 %sy, %bh_u
  br i1 %syd, label %ret_now, label %sp_x
sp_x:
  %sx = phi i32 [ 0, %sp_y ], [ %sxn, %sp_x ]
  %so0 = mul i32 %sy, %ust
  %so1 = add i32 %so0, %sx
  %so64 = zext i32 %so1 to i64
  %ps  = getelementptr inbounds i8, ptr %cptr, i64 %so64
  store i8 %v8, ptr %ps, align 1
  %sxn = add nuw nsw i32 %sx, 1
  %sxc = icmp slt i32 %sxn, %bw_u
  br i1 %sxc, label %sp_x, label %sp_ye
sp_ye:
  %syn = add nuw nsw i32 %sy, 1
  br label %sp_y
}

define void @avm_v15_decode_ccso(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col) {
entry:
  %f101 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  %pm   = load i32, ptr %f101, align 4
  %has_luma = icmp ne i32 %pm, 2
  %f106 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 106
  %cfg  = load i32, ptr %f106, align 4
  %en_b = and i32 %cfg, 256
  %en_nz = icmp ne i32 %en_b, 0
  %is_en = and i1 %has_luma, %en_nz
  br i1 %is_en, label %chk_al, label %ret_cc
ret_cc:
  ret void
chk_al:
  %b64_0 = lshr i32 %cfg, 6
  %b64   = and i32 %b64_0, 3
  %sh_al = add i32 4, %b64
  %step  = shl i32 1, %sh_al
  %msk   = sub i32 %step, 1
  %rc_or = or i32 %mi_row, %mi_col
  %rc_m  = and i32 %rc_or, %msk
  %at_al = icmp eq i32 %rc_m, 0
  br i1 %at_al, label %prep_lp, label %ret_cc
prep_lp:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %f107 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 107
  %tc_s = load i32, ptr %f107, align 4
  %at_tl = icmp eq i32 %mi_col, %tc_s
  %ry0 = lshr i32 %mi_row, %sh_al
  %ry  = and i32 %ry0, 63
  br label %pl_lp
pl_lp:
  %p = phi i32 [ 0, %prep_lp ], [ %pn, %pl_nx ]
  %done = icmp sge i32 %p, 3
  br i1 %done, label %ret_cc, label %pl_bd
pl_bd:
  %bit = shl i32 1, %p
  %pe  = and i32 %cfg, %bit
  %pon = icmp ne i32 %pe, 0
  br i1 %pon, label %pl_sru, label %pl_nx
pl_sru:
  %sbit = shl i32 8, %p
  %sr   = and i32 %cfg, %sbit
  %nsr  = icmp eq i32 %sr, 0
  br i1 %nsr, label %pl_dec, label %pl_nx
pl_dec:
  %poff = shl i32 %p, 6
  %loff = add i32 %poff, %ry
  %l64  = zext i32 %loff to i64
  %plft = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 108, i64 %l64
  %lv8  = load i8, ptr %plft, align 1
  %lv32 = zext i8 %lv8 to i32
  %cctx = select i1 %at_tl, i32 0, i32 %lv32
  %p_m12 = mul i32 %p, 12
  %c_m6  = mul i32 %cctx, 6
  %coff  = add i32 %p_m12, %c_m6
  %co64  = zext i32 %coff to i64
  %pcdf  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 105, i64 %co64
  %flg   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pcdf, i32 2, i32 %upd)
  %flg8  = trunc i32 %flg to i8
  store i8 %flg8, ptr %plft, align 1
  %f111 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 111
  %cmap = load ptr, ptr %f111, align 8
  %has_cm = icmp ne ptr %cmap, null
  br i1 %has_cm, label %cm_wr, label %pl_nx
cm_wr:
  %f113c = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 113
  %sbsc = load i32, ptr %f113c, align 4
  %c_nu = shl i32 1, %b64
  %c_by0 = lshr i32 %mi_row, 4
  %c_bx0 = lshr i32 %mi_col, 4
  %p_64 = zext i32 %p to i64
  %cm_poff = mul i64 %p_64, 4096
  %cmap_p = getelementptr inbounds i8, ptr %cmap, i64 %cm_poff
  br label %cm_y
cm_y:
  %cy = phi i32 [ 0, %cm_wr ], [ %cyn, %cm_yn ]
  %cyd = icmp sge i32 %cy, %c_nu
  br i1 %cyd, label %pl_nx, label %cm_x_init
cm_x_init:
  %c_uy = add i32 %c_by0, %cy
  %c_uys = mul i32 %c_uy, %sbsc
  br label %cm_x
cm_x:
  %cx = phi i32 [ 0, %cm_x_init ], [ %cxn, %cm_x_nx ]
  %cxd = icmp sge i32 %cx, %c_nu
  br i1 %cxd, label %cm_yn, label %cm_x_bd
cm_x_bd:
  %c_ux = add i32 %c_bx0, %cx
  %c_ux_ok = icmp slt i32 %c_ux, %sbsc
  %c_uidx = add i32 %c_uys, %c_ux
  %c_ui_ok = icmp slt i32 %c_uidx, 4096
  %cm_ok = and i1 %c_ux_ok, %c_ui_ok
  br i1 %cm_ok, label %cm_x_st, label %cm_x_nx
cm_x_st:
  %c_u64 = zext i32 %c_uidx to i64
  %pc_m = getelementptr inbounds i8, ptr %cmap_p, i64 %c_u64
  store i8 %flg8, ptr %pc_m, align 1
  br label %cm_x_nx
cm_x_nx:
  %cxn = add nuw nsw i32 %cx, 1
  br label %cm_x
cm_yn:
  %cyn = add nuw nsw i32 %cy, 1
  br label %cm_y
pl_nx:
  %pn = add i32 %p, 1
  br label %pl_lp
}

; Spec-exact AV2 per-SB control decoder: GDF -> CDEF -> CCSO -> delta_q (dav2d/src/decode.c:1983-2117)
define void @avm_v15_decode_sb_ctrl(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %skip_txfm, i32 %is_root_skip) {
entry:
  call void @avm_v15_decode_gdf(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col)
  call void @avm_v15_decode_cdef_idx(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %skip_txfm)
  call void @avm_v15_decode_ccso(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col)
  %f101_dq = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  %pm_dq   = load i32, ptr %f101_dq, align 4
  %has_lu_dq = icmp ne i32 %pm_dq, 2
  %f51 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 51
  %pres = load i32, ptr %f51, align 4
  %has_p0 = icmp ne i32 %pres, 0
  %has_p  = and i1 %has_lu_dq, %has_p0
  br i1 %has_p, label %chk_sb, label %ret_now
chk_sb:
  %f49 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %msk = load i32, ptr %f49, align 4
  %rc_or = or i32 %mi_row, %mi_col
  %rc_m  = and i32 %rc_or, %msk
  %at_sb = icmp eq i32 %rc_m, 0
  %not_rs = icmp eq i32 %is_root_skip, 0
  %do_dq = and i1 %at_sb, %not_rs
  br i1 %do_dq, label %rd_sym, label %ret_now
rd_sym:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %f55 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 55, i64 0
  %sym = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %f55, i32 8, i32 %upd)
  %is_esc = icmp eq i32 %sym, 7
  br i1 %is_esc, label %rd_esc, label %chk_nz
rd_esc:
  %nb0 = call i32 @avm_v15_msac_read_literal(ptr %m, i32 3)
  %nb  = add i32 %nb0, 1
  %rem = call i32 @avm_v15_msac_read_literal(ptr %m, i32 %nb)
  %sh1 = shl i32 1, %nb
  %e0  = add i32 %rem, 5
  %ev  = add i32 %e0, %sh1
  br label %chk_nz
chk_nz:
  %abs_dq = phi i32 [ %sym, %rd_sym ], [ %ev, %rd_esc ]
  %is_nz = icmp ne i32 %abs_dq, 0
  br i1 %is_nz, label %rd_sign, label %ret_now
rd_sign:
  %sgn = call i32 @avm_v15_msac_read_bit(ptr %m)
  %neg_v = sub i32 0, %abs_dq
  %is_neg = icmp ne i32 %sgn, 0
  %sdq = select i1 %is_neg, i32 %neg_v, i32 %abs_dq
  %f52 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 52
  %res = load i32, ptr %f52, align 4
  %dq  = shl i32 %sdq, %res
  %f53 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 53
  %lq0 = load i32, ptr %f53, align 4
  %lq1 = add i32 %lq0, %dq
  %lq2 = call i32 @llvm.smax.i32(i32 %lq1, i32 1)
  %lq3 = call i32 @llvm.smin.i32(i32 %lq2, i32 255)
  store i32 %lq3, ptr %f53, align 4
  %qs_n = call i32 @avm_v15_get_qstep_8bit(i32 %lq3)
  %f38  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  store i32 %qs_n, ptr %f38, align 4
  %f69d = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 69
  %f70d = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 70
  %udqd = load i32, ptr %f69d, align 4
  %qsud = call i32 @avm_v15_calc_uv_qstep(i32 %lq3, i32 %udqd)
  store i32 %qsud, ptr %f70d, align 4
  ret void
ret_now:
  ret void
}

define void @avm_v15_decode_delta_q(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %is_root_skip) {
entry:
  tail call void @avm_v15_decode_sb_ctrl(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 1, i32 1, i32 0, i32 %is_root_skip)
  ret void
}

; ============================================================================
; 3. Exact AVM v15.0.0 Intra Luma & Chroma Mode Decoders
; ============================================================================

define private i32 @avm_is_dir_mode(i32 %m) {
  %ge = icmp sge i32 %m, 1
  %le = icmp sle i32 %m, 8
  %ok = and i1 %ge, %le
  %r  = zext i1 %ok to i32
  ret i32 %r
}

; Read Y and UV intra modes for a square block of width (4 << bsl) at (mi_row, mi_col)
; Returns packed (uv_mode << 8) | y_mode
; Exported helper for encoder: build exact AV2 61-entry y_intra_mode_list (first 13 = mode_set 0)
define void @avm_v15_get_y_mode_list(i32 %bsl, i32 %aj, i32 %lj, ptr %ylist) {
entry:
  %ysel = alloca [61 x i8], align 1
  call void @llvm.memset.p0.i64(ptr align 1 %ysel, i8 0, i64 61, i1 false)
  %a_dir = icmp sge i32 %aj, 5
  %l_dir = icmp sge i32 %lj, 5
  %a_di = zext i1 %a_dir to i32
  %l_di = zext i1 %l_dir to i32
  br label %init_nd

init_nd:
  %ni = phi i32 [ 0, %entry ], [ %ni_n, %init_nd ]
  %ni64 = sext i32 %ni to i64
  %ni8 = trunc i32 %ni to i8
  %pyl = getelementptr inbounds i8, ptr %ylist, i64 %ni64
  %pys = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %ni64
  store i8 %ni8, ptr %pyl, align 1
  store i8 1, ptr %pys, align 1
  %ni_n = add i32 %ni, 1
  %nd_done = icmp eq i32 %ni_n, 5
  br i1 %nd_done, label %chk_small, label %init_nd

chk_small:
  %is_small = icmp eq i32 %bsl, 0
  br i1 %is_small, label %fill_def_init, label %add_nb

add_nb:
  %nb0 = select i1 %l_dir, i32 %lj, i32 %aj
  %both_dir = and i1 %a_dir, %l_dir
  %same_nb  = icmp eq i32 %lj, %aj
  %cnt2 = and i1 %both_dir, %same_nb
  %raw_cnt = add i32 %a_di, %l_di
  %dcnt = select i1 %cnt2, i32 1, i32 %raw_cnt
  %has_d1 = icmp sge i32 %dcnt, 1
  br i1 %has_d1, label %ins_nb0, label %fill_def_init

ins_nb0:
  %nb0_64 = sext i32 %nb0 to i64
  %nb0_8  = trunc i32 %nb0 to i8
  %pyl5 = getelementptr inbounds i8, ptr %ylist, i64 5
  %pys0 = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %nb0_64
  store i8 %nb0_8, ptr %pyl5, align 1
  store i8 1, ptr %pys0, align 1
  %has_d2 = icmp eq i32 %dcnt, 2
  br i1 %has_d2, label %ins_nb1, label %chk_large

ins_nb1:
  %aj_64 = sext i32 %aj to i64
  %aj_8  = trunc i32 %aj to i8
  %pyl6 = getelementptr inbounds i8, ptr %ylist, i64 6
  %pys1 = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %aj_64
  store i8 %aj_8, ptr %pyl6, align 1
  store i8 1, ptr %pys1, align 1
  br label %chk_large

chk_large:
  %cnt_nb = phi i32 [ 6, %ins_nb0 ], [ 7, %ins_nb1 ]
  %is_large = icmp sge i32 %bsl, 2
  br i1 %is_large, label %drv_loop, label %fill_def_init

drv_loop:
  %di = phi i32 [ 0, %chk_large ], [ %di_n, %drv_il ]
  %mc_d = phi i32 [ %cnt_nb, %chk_large ], [ %mc_d2, %drv_il ]
  %di_done = icmp sge i32 %di, 4
  br i1 %di_done, label %fill_def_init, label %drv_j

drv_j:
  %dj = phi i32 [ 0, %drv_loop ], [ %dj_n, %drv_jl ]
  %mc_j = phi i32 [ %mc_d, %drv_loop ], [ %mc_r, %drv_jl ]
  %dj_done = icmp sge i32 %dj, %dcnt
  br i1 %dj_done, label %drv_il, label %drv_jb

drv_jb:
  %d_is0 = icmp eq i32 %dj, 0
  %cur_m = select i1 %d_is0, i32 %nb0, i32 %aj
  %cm5   = sub i32 %cur_m, 5
  %step  = add i32 %di, 1
  %lm0   = sub i32 %cm5, %step
  %lm1   = add i32 %lm0, 56
  %lm2   = srem i32 %lm1, 56
  %lm    = add i32 %lm2, 5
  %lm64  = sext i32 %lm to i64
  %plms  = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %lm64
  %lms   = load i8, ptr %plms, align 1
  %lm_new = icmp eq i8 %lms, 0
  br i1 %lm_new, label %add_lm, label %chk_rm

add_lm:
  %mc_j64 = sext i32 %mc_j to i64
  %plml = getelementptr inbounds i8, ptr %ylist, i64 %mc_j64
  %lm8 = trunc i32 %lm to i8
  store i8 %lm8, ptr %plml, align 1
  store i8 1, ptr %plms, align 1
  %mc_l1 = add i32 %mc_j, 1
  br label %chk_rm

chk_rm:
  %mc_l = phi i32 [ %mc_j, %drv_jb ], [ %mc_l1, %add_lm ]
  %rm0 = add i32 %cm5, %step
  %rm2 = srem i32 %rm0, 56
  %rm  = add i32 %rm2, 5
  %rm64 = sext i32 %rm to i64
  %prms = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %rm64
  %rms = load i8, ptr %prms, align 1
  %rm_new = icmp eq i8 %rms, 0
  br i1 %rm_new, label %add_rm, label %drv_jl

add_rm:
  %mc_l64 = sext i32 %mc_l to i64
  %prml = getelementptr inbounds i8, ptr %ylist, i64 %mc_l64
  %rm8 = trunc i32 %rm to i8
  store i8 %rm8, ptr %prml, align 1
  store i8 1, ptr %prms, align 1
  %mc_r1 = add i32 %mc_l, 1
  br label %drv_jl

drv_jl:
  %mc_r = phi i32 [ %mc_l, %chk_rm ], [ %mc_r1, %add_rm ]
  %dj_n = add i32 %dj, 1
  br label %drv_j

drv_il:
  %mc_d2 = phi i32 [ %mc_j, %drv_j ]
  %di_n = add i32 %di, 1
  br label %drv_loop

fill_def_init:
  %mc0 = phi i32 [ 5, %chk_small ], [ 5, %add_nb ], [ %cnt_nb, %chk_large ], [ %mc_d, %drv_loop ]
  br label %fill_def

fill_def:
  %fi = phi i32 [ 0, %fill_def_init ], [ %fi_n, %fill_fl ]
  %mc_f = phi i32 [ %mc0, %fill_def_init ], [ %mc_f2, %fill_fl ]
  %fdone = icmp sge i32 %fi, 56
  br i1 %fdone, label %done, label %fill_fb

fill_fb:
  %fi64 = sext i32 %fi to i64
  %pdf = getelementptr inbounds [56 x i8], ptr @avm_default_mode_list_y, i64 0, i64 %fi64
  %df8 = load i8, ptr %pdf, align 1
  %df32 = zext i8 %df8 to i32
  %dm = add i32 %df32, 5
  %dm64 = sext i32 %dm to i64
  %pdms = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %dm64
  %dms = load i8, ptr %pdms, align 1
  %dm_new = icmp eq i8 %dms, 0
  br i1 %dm_new, label %add_dm, label %fill_fl

add_dm:
  %mc_f64 = sext i32 %mc_f to i64
  %pdml = getelementptr inbounds i8, ptr %ylist, i64 %mc_f64
  %dm8 = trunc i32 %dm to i8
  store i8 %dm8, ptr %pdml, align 1
  store i8 1, ptr %pdms, align 1
  %mc_f1 = add i32 %mc_f, 1
  br label %fill_fl

fill_fl:
  %mc_f2 = phi i32 [ %mc_f, %fill_fb ], [ %mc_f1, %add_dm ]
  %fi_n = add i32 %fi, 1
  br label %fill_def

done:
  ret void
}

; Convert joint_y_mode (0..60) -> packed luma mode: y_mode | ((y_ad + 4) << 8) | 65536
define i32 @avm_v15_joint_to_packed(i32 %jy) {
entry:
  %is_nd = icmp slt i32 %jy, 5
  %jm5 = sub i32 %jy, 5
  %jm_div = sdiv i32 %jm5, 7
  %jm_rem = srem i32 %jm5, 7
  %ad_d   = sub i32 %jm_rem, 3
  %y_ad   = select i1 %is_nd, i32 0, i32 %ad_d
  %jm_idx = add i32 %jm_div, 5
  %raw_ym = select i1 %is_nd, i32 %jy, i32 %jm_idx
  %raw_ym64 = sext i32 %raw_ym to i64
  %prym = getelementptr inbounds [13 x i8], ptr @avm_reordered_y_mode, i64 0, i64 %raw_ym64
  %ym8 = load i8, ptr %prym, align 1
  %y_mode = zext i8 %ym8 to i32
  %ad4 = add i32 %y_ad, 4
  %ad_sh = shl i32 %ad4, 8
  %p0 = or i32 %y_mode, %ad_sh
  %p1 = or i32 %p0, 65536
  ret i32 %p1
}

@avm_fsc_bsz_grp = private constant [16 x i8] [
  i8 0, i8 1, i8 3, i8 4,
  i8 1, i8 2, i8 3, i8 4,
  i8 3, i8 3, i8 4, i8 5,
  i8 4, i8 4, i8 5, i8 5
], align 1

define i32 @avm_v15_read_intra_modes(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %bsl_u = and i32 %bsl, 255
  %rect_m = lshr i32 %bsl, 8
  %bsl_m1_0 = sub i32 %bsl_u, 1
  %bsl_m1_n = icmp slt i32 %bsl_m1_0, 0
  %bsl_m1 = select i1 %bsl_m1_n, i32 0, i32 %bsl_m1_0
  %bsl_m2_0 = sub i32 %bsl_u, 2
  %bsl_m2_n = icmp slt i32 %bsl_m2_0, 0
  %bsl_m2 = select i1 %bsl_m2_n, i32 0, i32 %bsl_m2_0
  %bsl_m3_0 = sub i32 %bsl_u, 3
  %bsl_m3_n = icmp slt i32 %bsl_m3_0, 0
  %bsl_m3 = select i1 %bsl_m3_n, i32 0, i32 %bsl_m3_0
  %is_rm1 = icmp eq i32 %rect_m, 1
  %is_rm2 = icmp eq i32 %rect_m, 2
  %is_rm3 = icmp eq i32 %rect_m, 3
  %is_rm4 = icmp eq i32 %rect_m, 4
  %is_rm5 = icmp eq i32 %rect_m, 5
  %is_rm6 = icmp eq i32 %rect_m, 6
  %bw_sh0 = select i1 %is_rm2, i32 %bsl_m1, i32 %bsl_u
  %bw_sh1 = select i1 %is_rm4, i32 %bsl_m2, i32 %bw_sh0
  %bw_sh  = select i1 %is_rm6, i32 %bsl_m3, i32 %bw_sh1
  %bh_sh0 = select i1 %is_rm1, i32 %bsl_m1, i32 %bsl_u
  %bh_sh1 = select i1 %is_rm3, i32 %bsl_m2, i32 %bh_sh0
  %bh_sh  = select i1 %is_rm5, i32 %bsl_m3, i32 %bh_sh1
  %bw_mi = shl i32 1, %bw_sh
  %bh_mi = shl i32 1, %bh_sh
  %f101_rim = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  %pm_rim   = load i32, ptr %f101_rim, align 4
  %is_uv_sdp_rim = icmp eq i32 %pm_rim, 2
  br i1 %is_uv_sdp_rim, label %sdp_uv_modes, label %rim_y_start

sdp_uv_modes:
  %f81_su_clr = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  store i32 0, ptr %f81_su_clr, align 4
  %su_r0  = and i32 %mi_row, 15
  %su_c0  = and i32 %mi_col, 15
  %su_r16 = shl i32 %su_r0, 4
  %su_o_i = or i32 %su_r16, %su_c0
  %su_o64 = zext i32 %su_o_i to i64
  %p_ldm_s = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 98, i64 %su_o64
  %midx_s8 = load i8, ptr %p_ldm_s, align 1
  %midx_s  = zext i8 %midx_s8 to i32
  %su_nd   = icmp eq i32 %midx_s, 255
  %su_d0   = udiv i32 %midx_s, 7
  %su_d1   = urem i32 %midx_s, 7
  %su_ad0  = sub i32 %su_d1, 3
  %su_ym_i = add i32 %su_d0, 5
  %su_ym_c = select i1 %su_nd, i32 0, i32 %su_ym_i
  %su_ym64 = zext i32 %su_ym_c to i64
  %p_su_ym = getelementptr inbounds [13 x i8], ptr @avm_reordered_y_mode, i64 0, i64 %su_ym64
  %su_ym8  = load i8, ptr %p_su_ym, align 1
  %su_ym32 = zext i8 %su_ym8 to i32
  %y_mode_s = select i1 %su_nd, i32 0, i32 %su_ym32
  %ad_s     = select i1 %su_nd, i32 0, i32 %su_ad0
  br label %do_uv

rim_y_start:
  ; Neighbor joint modes: above_right (mi_col + bw_mi - 1), bottom_left ((mi_row + bw_mi - 1) & 15)
  ; Exact AVM v15: if mi_col + bw_mi - 1 >= mic -> above_right_mbmi is NULL (0);
  ;                if mi_row + bw_mi - 1 >= mir -> bottom_left_mbmi is NULL (0)!
  %f36_m = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37_m = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %mic_m = load i32, ptr %f36_m, align 4
  %mir_m = load i32, ptr %f37_m, align 4
  %ar_c0 = add i32 %mi_col, %bw_mi
  %ar_c  = sub i32 %ar_c0, 1
  %f50_m = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  %r0_m  = load i32, ptr %f50_m, align 4
  %has_a0 = icmp sgt i32 %mi_row, %r0_m
  %ar_in  = icmp slt i32 %ar_c, %mic_m
  %has_a  = and i1 %has_a0, %ar_in
  %ar_c_cl = select i1 %ar_in, i32 %ar_c, i32 0
  %ar_c64 = sext i32 %ar_c_cl to i64
  %pa_ym = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 30, i64 %ar_c64
  %aj_l = load i8, ptr %pa_ym, align 1
  %aj_z = zext i8 %aj_l to i32
  %aj = select i1 %has_a, i32 %aj_z, i32 0

  %bl_r0 = add i32 %mi_row, %bh_mi
  %bl_r1 = sub i32 %bl_r0, 1
  %has_l0 = icmp sgt i32 %mi_col, 0
  %bl_in  = icmp slt i32 %bl_r1, %mir_m
  %has_l  = and i1 %has_l0, %bl_in
  %bl_r  = and i32 %bl_r1, 63
  %bl_r64 = sext i32 %bl_r to i64
  %pl_ym = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31, i64 %bl_r64
  %lj_l = load i8, ptr %pl_ym, align 1
  %lj_z = zext i8 %lj_l to i32
  %lj = select i1 %has_l, i32 %lj_z, i32 0

  ; Check top/left SMOOTH neighbor flags (1<=v<=3 in above_ymode[mi_col]/left_ymode[mi_row&63]) before upd_ym overwrites them
  %smt_in = icmp slt i32 %mi_col, %mic_m
  %has_smt = and i1 %has_a0, %smt_in
  %smt_c = select i1 %smt_in, i32 %mi_col, i32 0
  %smt_c64 = sext i32 %smt_c to i64
  %pa_smt = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 30, i64 %smt_c64
  %smt_l8 = load i8, ptr %pa_smt, align 1
  %smt_lz = zext i8 %smt_l8 to i32
  %smt_v  = select i1 %has_smt, i32 %smt_lz, i32 0
  %smt_ge = icmp sge i32 %smt_v, 1
  %smt_le = icmp sle i32 %smt_v, 3
  %smt_b  = and i1 %smt_ge, %smt_le
  %sm_top_i = zext i1 %smt_b to i32
  %sml_r  = and i32 %mi_row, 63
  %sml_r64 = sext i32 %sml_r to i64
  %pl_sml = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31, i64 %sml_r64
  %sml_l8 = load i8, ptr %pl_sml, align 1
  %sml_lz = zext i8 %sml_l8 to i32
  %sml_v  = select i1 %has_l0, i32 %sml_lz, i32 0
  %sml_ge = icmp sge i32 %sml_v, 1
  %sml_le = icmp sle i32 %sml_v, 3
  %sml_b  = and i1 %sml_ge, %sml_le
  %sm_left_i = zext i1 %sml_b to i32

  %a_dir = icmp sge i32 %aj, 5
  %l_dir = icmp sge i32 %lj, 5
  %a_di = zext i1 %a_dir to i32
  %l_di = zext i1 %l_dir to i32
  %y_ctx = add i32 %a_di, %l_di

  ; Read mode_set_index (4 outcomes)
  %p_set = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 2, i64 0
  %mset = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_set, i32 4, i32 %upd)
  %is_s0 = icmp eq i32 %mset, 0
  br i1 %is_s0, label %s0_read, label %s_lit

s0_read:
  %yc_off = mul i32 %y_ctx, 12
  %yc_off64 = sext i32 %yc_off to i64
  %p_yidx = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 3, i64 %yc_off64
  %mi0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_yidx, i32 8, i32 %upd)
  %is_esc = icmp eq i32 %mi0, 7
  br i1 %is_esc, label %s0_off, label %have_mi

s0_off:
  %yo_off = mul i32 %y_ctx, 10
  %yo_off64 = sext i32 %yo_off to i64
  %p_yoff = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 4, i64 %yo_off64
  %mo = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_yoff, i32 6, i32 %upd)
  %mi1 = add i32 %mi0, %mo
  br label %have_mi

s_lit:
  ; FIRST_MODE_COUNT(13) + (mset - 1) * SECOND_MODE_COUNT(16) + read_literal(4)
  %lit4 = call i32 @avm_v15_msac_read_literal(ptr %m, i32 4)
  %msm1 = sub i32 %mset, 1
  %ms16 = shl i32 %msm1, 4
  %mi2a = add i32 13, %ms16
  %mi2  = add i32 %mi2a, %lit4
  br label %have_mi

have_mi:
  %mode_idx = phi i32 [ %mi0, %s0_read ], [ %mi1, %s0_off ], [ %mi2, %s_lit ]

  ; Build y_intra_mode_list[61] (exact get_y_intra_mode_set)
  %ylist = alloca [61 x i8], align 1
  %ysel  = alloca [61 x i8], align 1
  call void @llvm.memset.p0.i64(ptr align 1 %ysel, i8 0, i64 61, i1 false)
  ; First 5 positions = non-directional 0..4
  br label %init_nd

init_nd:
  %ni = phi i32 [ 0, %have_mi ], [ %ni_n, %init_nd ]
  %ni64 = sext i32 %ni to i64
  %ni8 = trunc i32 %ni to i8
  %pyl = getelementptr inbounds [61 x i8], ptr %ylist, i64 0, i64 %ni64
  %pys = getelementptr inbounds [61 x i8], ptr %ysel,  i64 0, i64 %ni64
  store i8 %ni8, ptr %pyl, align 1
  store i8 1, ptr %pys, align 1
  %ni_n = add i32 %ni, 1
  %nd_done = icmp eq i32 %ni_n, 5
  br i1 %nd_done, label %chk_small, label %init_nd

chk_small:
  ; is_small_block = (bw4 * bh4 <= 2) i.e. 4x4, 4x8, 8x4 (dav2d/src/decode.c:2198)
  %area_mi = mul i32 %bw_mi, %bh_mi
  %is_small = icmp sle i32 %area_mi, 2
  br i1 %is_small, label %fill_def_init, label %add_nb

add_nb:
  %nb0 = select i1 %l_dir, i32 %lj, i32 %aj
  %both_dir = and i1 %a_dir, %l_dir
  %same_nb  = icmp eq i32 %lj, %aj
  %cnt2 = and i1 %both_dir, %same_nb
  %raw_cnt = add i32 %a_di, %l_di
  %dcnt = select i1 %cnt2, i32 1, i32 %raw_cnt
  %has_d1 = icmp sge i32 %dcnt, 1
  br i1 %has_d1, label %ins_nb0, label %fill_def_init

ins_nb0:
  %nb0_64 = sext i32 %nb0 to i64
  %nb0_8  = trunc i32 %nb0 to i8
  %pyl5 = getelementptr inbounds [61 x i8], ptr %ylist, i64 0, i64 5
  %pys0 = getelementptr inbounds [61 x i8], ptr %ysel,  i64 0, i64 %nb0_64
  store i8 %nb0_8, ptr %pyl5, align 1
  store i8 1, ptr %pys0, align 1
  %has_d2 = icmp eq i32 %dcnt, 2
  br i1 %has_d2, label %ins_nb1, label %chk_large

ins_nb1:
  %aj_64 = sext i32 %aj to i64
  %aj_8  = trunc i32 %aj to i8
  %pyl6 = getelementptr inbounds [61 x i8], ptr %ylist, i64 0, i64 6
  %pys1 = getelementptr inbounds [61 x i8], ptr %ysel,  i64 0, i64 %aj_64
  store i8 %aj_8, ptr %pyl6, align 1
  store i8 1, ptr %pys1, align 1
  br label %chk_large

chk_large:
  %cnt_nb = phi i32 [ 6, %ins_nb0 ], [ 7, %ins_nb1 ]
  ; is_large_block = (bw4 * bh4 > 4) i.e. w*h > 64 (dav2d/src/decode.c:2221)
  %is_large = icmp sgt i32 %area_mi, 4
  br i1 %is_large, label %drv_loop, label %fill_def_init

drv_loop:
  %di = phi i32 [ 0, %chk_large ], [ %di_n, %drv_il ]
  %mc_d = phi i32 [ %cnt_nb, %chk_large ], [ %mc_d2, %drv_il ]
  %di_done = icmp sge i32 %di, 4
  br i1 %di_done, label %fill_def_init, label %drv_j

drv_j:
  %dj = phi i32 [ 0, %drv_loop ], [ %dj_n, %drv_jl ]
  %mc_j = phi i32 [ %mc_d, %drv_loop ], [ %mc_r, %drv_jl ]
  %dj_done = icmp sge i32 %dj, %dcnt
  br i1 %dj_done, label %drv_il, label %drv_jb

drv_jb:
  %is_j0 = icmp eq i32 %dj, 0
  %base_m = select i1 %is_j0, i32 %nb0, i32 %aj
  ; left_derived = (base_m - di + 50) % 56 + 5
  %lm0 = sub i32 %base_m, %di
  %lm1 = add i32 %lm0, 50
  %lm2 = srem i32 %lm1, 56
  %lm  = add i32 %lm2, 5
  %lm64 = sext i32 %lm to i64
  %plms = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %lm64
  %lms = load i8, ptr %plms, align 1
  %lm_new = icmp eq i8 %lms, 0
  br i1 %lm_new, label %add_lm, label %chk_rm

add_lm:
  %mc_j64 = sext i32 %mc_j to i64
  %plml = getelementptr inbounds [61 x i8], ptr %ylist, i64 0, i64 %mc_j64
  %lm8 = trunc i32 %lm to i8
  store i8 %lm8, ptr %plml, align 1
  store i8 1, ptr %plms, align 1
  %mc_l1 = add i32 %mc_j, 1
  br label %chk_rm

chk_rm:
  %mc_l = phi i32 [ %mc_j, %drv_jb ], [ %mc_l1, %add_lm ]
  ; right_derived = (base_m + di - 4) % 56 + 5
  %rm0 = add i32 %base_m, %di
  %rm1 = sub i32 %rm0, 4
  %rm2 = srem i32 %rm1, 56
  %rm  = add i32 %rm2, 5
  %rm64 = sext i32 %rm to i64
  %prms = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %rm64
  %rms = load i8, ptr %prms, align 1
  %rm_new = icmp eq i8 %rms, 0
  br i1 %rm_new, label %add_rm, label %drv_jl

add_rm:
  %mc_l64 = sext i32 %mc_l to i64
  %prml = getelementptr inbounds [61 x i8], ptr %ylist, i64 0, i64 %mc_l64
  %rm8 = trunc i32 %rm to i8
  store i8 %rm8, ptr %prml, align 1
  store i8 1, ptr %prms, align 1
  %mc_r1 = add i32 %mc_l, 1
  br label %drv_jl

drv_jl:
  %mc_r = phi i32 [ %mc_l, %chk_rm ], [ %mc_r1, %add_rm ]
  %dj_n = add i32 %dj, 1
  br label %drv_j

drv_il:
  %mc_d2 = phi i32 [ %mc_j, %drv_j ]
  %di_n = add i32 %di, 1
  br label %drv_loop

fill_def_init:
  %mc0 = phi i32 [ 5, %chk_small ], [ 5, %add_nb ], [ %cnt_nb, %chk_large ], [ %mc_d, %drv_loop ]
  br label %fill_def

fill_def:
  %fi = phi i32 [ 0, %fill_def_init ], [ %fi_n, %fill_fl ]
  %mc_f = phi i32 [ %mc0, %fill_def_init ], [ %mc_f2, %fill_fl ]
  %fdone = icmp sge i32 %fi, 56
  br i1 %fdone, label %lookup_y, label %fill_fb

fill_fb:
  %fi64 = sext i32 %fi to i64
  %pdf = getelementptr inbounds [56 x i8], ptr @avm_default_mode_list_y, i64 0, i64 %fi64
  %df8 = load i8, ptr %pdf, align 1
  %df32 = zext i8 %df8 to i32
  %dm = add i32 %df32, 5
  %dm64 = sext i32 %dm to i64
  %pdms = getelementptr inbounds [61 x i8], ptr %ysel, i64 0, i64 %dm64
  %dms = load i8, ptr %pdms, align 1
  %dm_new = icmp eq i8 %dms, 0
  br i1 %dm_new, label %add_dm, label %fill_fl

add_dm:
  %mc_f64 = sext i32 %mc_f to i64
  %pdml = getelementptr inbounds [61 x i8], ptr %ylist, i64 0, i64 %mc_f64
  %dm8 = trunc i32 %dm to i8
  store i8 %dm8, ptr %pdml, align 1
  store i8 1, ptr %pdms, align 1
  %mc_f1 = add i32 %mc_f, 1
  br label %fill_fl

fill_fl:
  %mc_f2 = phi i32 [ %mc_f, %fill_fb ], [ %mc_f1, %add_dm ]
  %fi_n = add i32 %fi, 1
  br label %fill_def

lookup_y:
  %midx64 = sext i32 %mode_idx to i64
  %pjy = getelementptr inbounds [61 x i8], ptr %ylist, i64 0, i64 %midx64
  %jy8 = load i8, ptr %pjy, align 1
  %jy  = zext i8 %jy8 to i32

  ; Map joint_y_mode_delta_angle -> reordered_y_mode -> y_mode (0..12) + angle_delta (-3..+3)
  %is_nd = icmp slt i32 %jy, 5
  %jm5 = sub i32 %jy, 5
  %jm_div = sdiv i32 %jm5, 7
  %jm_rem = srem i32 %jm5, 7
  %ad_d   = sub i32 %jm_rem, 3
  %y_ad   = select i1 %is_nd, i32 0, i32 %ad_d
  %jm_idx = add i32 %jm_div, 5
  %raw_ym = select i1 %is_nd, i32 %jy, i32 %jm_idx
  %raw_ym64 = sext i32 %raw_ym to i64
  %prym = getelementptr inbounds [13 x i8], ptr @avm_reordered_y_mode, i64 0, i64 %raw_ym64
  %ym8 = load i8, ptr %prym, align 1
  %y_mode = zext i8 %ym8 to i32

  ; Store joint_y_mode into above_ymode[mi_col..+bw_mi] and left_ymode[(mi_row..+bw_mi)&15]
  br label %upd_ym

upd_ym:
  %ui = phi i32 [ 0, %lookup_y ], [ %ui_n, %upd_ym ]
  %ac = add i32 %mi_col, %ui
  %ac64 = sext i32 %ac to i64
  %pac = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 30, i64 %ac64
  store i8 %jy8, ptr %pac, align 1
  %ui_n = add i32 %ui, 1
  %ud = icmp sge i32 %ui_n, %bw_mi
  br i1 %ud, label %upd_ym_l, label %upd_ym

upd_ym_l:
  %uil = phi i32 [ 0, %upd_ym ], [ %uil_n, %upd_ym_l ]
  %lr0 = add i32 %mi_row, %uil
  %lr = and i32 %lr0, 63
  %lr64 = sext i32 %lr to i64
  %plr = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31, i64 %lr64
  store i8 %jy8, ptr %plr, align 1
  %uil_n = add i32 %uil, 1
  %udl = icmp sge i32 %uil_n, %bh_mi
  br i1 %udl, label %read_fsc_mrl, label %upd_ym_l

read_fsc_mrl:
  %f49_nb   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sb_m_nb  = load i32, ptr %f49_nb, align 4
  %f37_nb   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %mir_nb   = load i32, ptr %f37_nb, align 4
  %nb_sbt0  = and i32 %mi_row, %sb_m_nb
  %nb_sbt1  = icmp ne i32 %nb_sbt0, 0
  %nb_top   = and i1 %has_a0, %nb_sbt1
  %nb_rend  = add i32 %mi_row, %bh_mi
  %nb_cend  = add i32 %mi_col, %bw_mi
  %nb_bh_eq = icmp sle i32 %nb_rend, %mir_nb
  %nb_bw_eq = icmp sle i32 %nb_cend, %mic_m
  %nb_blr0  = add i32 %mi_row, %bh_mi
  %nb_blr1  = sub i32 %nb_blr0, 1
  %nb_blr   = and i32 %nb_blr1, 63
  %nb_blr64 = zext i32 %nb_blr to i64
  %nb_p_bl  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 80, i64 %nb_blr64
  %nb_bl8   = load i8, ptr %nb_p_bl, align 1
  %v_bl     = zext i8 %nb_bl8 to i32
  %nb_trc0  = sub i32 %nb_cend, 1
  %nb_trc   = call i32 @min_i32(i32 %nb_trc0, i32 1023)
  %nb_trc64 = sext i32 %nb_trc to i64
  %nb_p_tr  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 79, i64 %nb_trc64
  %nb_tr8   = load i8, ptr %nb_p_tr, align 1
  %v_tr     = zext i8 %nb_tr8 to i32
  %nb_l0r   = and i32 %mi_row, 63
  %nb_l0r64 = zext i32 %nb_l0r to i64
  %nb_p_l0  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 80, i64 %nb_l0r64
  %nb_l08   = load i8, ptr %nb_p_l0, align 1
  %v_l0     = zext i8 %nb_l08 to i32
  %nb_a0c   = call i32 @min_i32(i32 %mi_col, i32 1023)
  %nb_a0c64 = sext i32 %nb_a0c to i64
  %nb_p_a0  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 79, i64 %nb_a0c64
  %nb_a08   = load i8, ptr %nb_p_a0, align 1
  %v_a0     = zext i8 %nb_a08 to i32
  %nb_c1    = and i1 %has_l0, %nb_bh_eq
  %nb0_1    = select i1 %nb_c1, i32 %v_bl, i32 0
  %idx_1    = zext i1 %nb_c1 to i32
  %nb_c2    = and i1 %nb_top, %nb_bw_eq
  %nb_i0_1  = icmp eq i32 %idx_1, 0
  %nb_ni0_1 = xor i1 %nb_i0_1, true
  %nb_c2_0  = and i1 %nb_c2, %nb_i0_1
  %nb_c2_1  = and i1 %nb_c2, %nb_ni0_1
  %nb0_2    = select i1 %nb_c2_0, i32 %v_tr, i32 %nb0_1
  %nb1_2    = select i1 %nb_c2_1, i32 %v_tr, i32 0
  %nb_c2i   = zext i1 %nb_c2 to i32
  %idx_2    = add i32 %idx_1, %nb_c2i
  %nb_lt2_2 = icmp slt i32 %idx_2, 2
  %nb_c3    = and i1 %has_l0, %nb_lt2_2
  %nb_i0_2  = icmp eq i32 %idx_2, 0
  %nb_ni0_2 = xor i1 %nb_i0_2, true
  %nb_c3_0  = and i1 %nb_c3, %nb_i0_2
  %nb_c3_1  = and i1 %nb_c3, %nb_ni0_2
  %nb0_3    = select i1 %nb_c3_0, i32 %v_l0, i32 %nb0_2
  %nb1_3    = select i1 %nb_c3_1, i32 %v_l0, i32 %nb1_2
  %nb_c3i   = zext i1 %nb_c3 to i32
  %idx_3    = add i32 %idx_2, %nb_c3i
  %nb_lt2_3 = icmp slt i32 %idx_3, 2
  %nb_c4    = and i1 %nb_top, %nb_lt2_3
  %nb_i0_3  = icmp eq i32 %idx_3, 0
  %nb_ni0_3 = xor i1 %nb_i0_3, true
  %nb_c4_0  = and i1 %nb_c4, %nb_i0_3
  %nb_c4_1  = and i1 %nb_c4, %nb_ni0_3
  %nb0_fm   = select i1 %nb_c4_0, i32 %v_a0, i32 %nb0_3
  %nb1_fm   = select i1 %nb_c4_1, i32 %v_a0, i32 %nb1_3

  %f75_ite = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %ite = load i32, ptr %f75_ite, align 4
  %bw_ge_bh = icmp sge i32 %bw_sh, %bh_sh
  %max_wh_sh = select i1 %bw_ge_bh, i32 %bw_sh, i32 %bh_sh
  %fsc_sz_ok = icmp sle i32 %max_wh_sh, 3
  %idtx_on_i = and i32 %ite, 1
  %idtx_on   = icmp ne i32 %idtx_on_i, 0
  %do_fsc    = and i1 %fsc_sz_ok, %idtx_on
  br i1 %do_fsc, label %dec_fsc, label %after_fsc

dec_fsc:
  %fsc_av   = and i32 %nb0_fm, 1
  %fsc_lv   = and i32 %nb1_fm, 1
  %fsc_ctx0 = add i32 %fsc_av, %fsc_lv
  %fsc_ir_i = and i32 %ite, 65536
  %fsc_ir_b = icmp ne i32 %fsc_ir_i, 0
  %fsc_ctx  = select i1 %fsc_ir_b, i32 3, i32 %fsc_ctx0
  %fsc_b4  = shl i32 %bw_sh, 2
  %fsc_bi  = add i32 %fsc_b4, %bh_sh
  %fsc_bi6 = zext i32 %fsc_bi to i64
  %p_fsg   = getelementptr inbounds [16 x i8], ptr @avm_fsc_bsz_grp, i64 0, i64 %fsc_bi6
  %fsg8    = load i8, ptr %p_fsg, align 1
  %fsg     = zext i8 %fsg8 to i32
  %fsc_c6  = mul i32 %fsc_ctx, 6
  %fsc_si  = add i32 %fsc_c6, %fsg
  %fsc_off = mul i32 %fsc_si, 6
  %fsc_o64 = sext i32 %fsc_off to i64
  %p_fcdf  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 76, i64 %fsc_o64
  %fsc_d   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_fcdf, i32 2, i32 %upd)
  br label %after_fsc

after_fsc:
  %fsc_v = phi i32 [ 0, %read_fsc_mrl ], [ %fsc_d, %dec_fsc ]
  %mrl_on_i = and i32 %ite, 2
  %mrl_on   = icmp ne i32 %mrl_on_i, 0
  %ym_dir0  = icmp sge i32 %y_mode, 1
  %ym_dir1  = icmp sle i32 %y_mode, 8
  %ym_dir   = and i1 %ym_dir0, %ym_dir1
  %do_mrl   = and i1 %mrl_on, %ym_dir
  br i1 %do_mrl, label %dec_mrl, label %after_mrl

dec_mrl:
  %mrl_a1  = lshr i32 %nb0_fm, 1
  %mrl_l1  = lshr i32 %nb1_fm, 1
  %mrl_av  = and i32 %mrl_a1, 1
  %mrl_lv  = and i32 %mrl_l1, 1
  %mrl_ctx = add i32 %mrl_av, %mrl_lv
  %mrl_off = shl i32 %mrl_ctx, 3
  %mrl_o64 = sext i32 %mrl_off to i64
  %p_mcdf  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 77, i64 %mrl_o64
  %mrl_d   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mcdf, i32 4, i32 %upd)
  %mrl_gt0 = icmp sgt i32 %mrl_d, 0
  br i1 %mrl_gt0, label %dec_mmrl, label %after_mrl

dec_mmrl:
  %mm_a1  = lshr i32 %nb0_fm, 2
  %mm_l1  = lshr i32 %nb1_fm, 2
  %mm_av  = and i32 %mm_a1, 1
  %mm_lv  = and i32 %mm_l1, 1
  %mm_ctx = add i32 %mm_av, %mm_lv
  %mm_off = mul i32 %mm_ctx, 6
  %mm_o64 = sext i32 %mm_off to i64
  %p_mmcdf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 78, i64 %mm_o64
  %mm_d   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mmcdf, i32 2, i32 %upd)
  br label %after_mrl

after_mrl:
  %mrl_v  = phi i32 [ 0, %after_fsc ], [ %mrl_d, %dec_mrl ], [ %mrl_d, %dec_mmrl ]
  %mmrl_v = phi i32 [ 0, %after_fsc ], [ 0, %dec_mrl ], [ %mm_d, %dec_mmrl ]
  %mrl_nz_b = icmp sgt i32 %mrl_v, 0
  %mrl_nz_i = zext i1 %mrl_nz_b to i32
  %mrl_sh1  = shl i32 %mrl_nz_i, 1
  %mm_sh2   = shl i32 %mmrl_v, 2
  %fm_pk0   = or i32 %fsc_v, %mrl_sh1
  %fm_pk    = or i32 %fm_pk0, %mm_sh2
  %fm_pk8   = trunc i32 %fm_pk to i8
  %f81_lfm  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %mrl_st1  = shl i32 %mrl_v, 1
  %smt_sh3  = shl i32 %sm_top_i, 3
  %sml_sh4  = shl i32 %sm_left_i, 4
  %mm_st8   = shl i32 %mmrl_v, 8
  %st_fm0   = or i32 %fsc_v, %mrl_st1
  %st_fm1   = or i32 %st_fm0, %smt_sh3
  %st_fm2   = or i32 %st_fm1, %sml_sh4
  %st_fm    = or i32 %st_fm2, %mm_st8
  store i32 %st_fm, ptr %f81_lfm, align 4
  br label %upd_fm_a

upd_fm_a:
  %fmi_a = phi i32 [ 0, %after_mrl ], [ %fmi_an, %upd_fm_a ]
  %fm_ac = add i32 %mi_col, %fmi_a
  %fm_ac_in = icmp slt i32 %fm_ac, %mic_m
  %fm_ac_cl = select i1 %fm_ac_in, i32 %fm_ac, i32 0
  %fm_ac64 = sext i32 %fm_ac_cl to i64
  %p_fma = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 79, i64 %fm_ac64
  store i8 %fm_pk8, ptr %p_fma, align 1
  %fmi_an = add i32 %fmi_a, 1
  %fm_ad = icmp sge i32 %fmi_an, %bw_mi
  br i1 %fm_ad, label %upd_fm_l, label %upd_fm_a

upd_fm_l:
  %fmi_l = phi i32 [ 0, %upd_fm_a ], [ %fmi_ln, %upd_fm_l ]
  %fm_lr0 = add i32 %mi_row, %fmi_l
  %fm_lr = and i32 %fm_lr0, 63
  %fm_lr64 = zext i32 %fm_lr to i64
  %p_fml = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 80, i64 %fm_lr64
  store i8 %fm_pk8, ptr %p_fml, align 1
  %fmi_ln = add i32 %fmi_l, 1
  %fm_ld = icmp sge i32 %fmi_ln, %bh_mi
  br i1 %fm_ld, label %read_uv, label %upd_fm_l

read_uv:
  ; Check deferred sub-8x8 chroma cur_cbs (field 89): 0=normal, -1=BS_INVALID, >0=1|cbx<<1|cby<<11|lbw_l<<21|lbh_l<<25
  %f89_m     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 89
  %cbs_m     = load i32, ptr %f89_m, align 4
  %cbs_m_eq0 = icmp eq i32 %cbs_m, 0
  %cbs_m_gt0 = icmp sgt i32 %cbs_m, 0
  %r_odd = and i32 %mi_row, 1
  %c_odd = and i32 %mi_col, 1
  %hc_r0  = add i32 %r_odd, %bh_mi
  %hc_c0  = add i32 %c_odd, %bw_mi
  %hc_rb  = icmp sge i32 %hc_r0, 2
  %hc_cb  = icmp sge i32 %hc_c0, 2
  %need_uv_d = and i1 %hc_rb, %hc_cb
  %need_uv   = select i1 %cbs_m_eq0, i1 %need_uv_d, i1 %cbs_m_gt0
  br i1 %need_uv, label %do_uv, label %chk_pal_y

do_uv:
  %ym_duv    = phi i32 [ %y_mode, %read_uv ], [ %y_mode_s, %sdp_uv_modes ]
  %yad_duv   = phi i32 [ %y_ad, %read_uv ], [ %ad_s, %sdp_uv_modes ]
  %cbs_m_s   = phi i32 [ %cbs_m, %read_uv ], [ 0, %sdp_uv_modes ]
  %nb0_duv   = phi i32 [ %nb0_fm, %read_uv ], [ 0, %sdp_uv_modes ]
  %nb1_duv   = phi i32 [ %nb1_fm, %read_uv ], [ 0, %sdp_uv_modes ]
  %mic_duv   = phi i32 [ %mic_m, %read_uv ], [ 0, %sdp_uv_modes ]
  %c_uv_c_d = and i32 %mi_col, -2
  %c_uv_r_d = and i32 %mi_row, -2
  %cbw4_u_d = call i32 @llvm.smax.i32(i32 %bw_mi, i32 2)
  %cbh4_u_d = call i32 @llvm.smax.i32(i32 %bh_mi, i32 2)
  %cbs_meq0_s = icmp eq i32 %cbs_m_s, 0
  %cbs_mc0  = lshr i32 %cbs_m_s, 1
  %cbs_mc   = and i32 %cbs_mc0, 1023
  %cbs_mr0  = lshr i32 %cbs_m_s, 11
  %cbs_mr   = and i32 %cbs_mr0, 1023
  %cbs_mw0  = lshr i32 %cbs_m_s, 21
  %cbs_mwl  = and i32 %cbs_mw0, 7
  %cbs_mh0  = lshr i32 %cbs_m_s, 25
  %cbs_mhl  = and i32 %cbs_mh0, 7
  %cbs_mw4  = shl i32 1, %cbs_mwl
  %cbs_mh4  = shl i32 1, %cbs_mhl
  %c_uv_c   = select i1 %cbs_meq0_s, i32 %c_uv_c_d, i32 %cbs_mc
  %c_uv_r   = select i1 %cbs_meq0_s, i32 %c_uv_r_d, i32 %cbs_mr
  %cbw4_u   = select i1 %cbs_meq0_s, i32 %cbw4_u_d, i32 %cbs_mw4
  %cbh4_u   = select i1 %cbs_meq0_s, i32 %cbh4_u_d, i32 %cbs_mh4
  %cbw4_c   = lshr i32 %cbw4_u, 1
  %cbh4_c   = lshr i32 %cbh4_u, 1
  %f56_u   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 56
  %cfl_en  = load i32, ptr %f56_u, align 4
  %f75_mh  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %ite_mh  = load i32, ptr %f75_mh, align 4
  %mh_sh0  = lshr i32 %ite_mh, 8
  %mh_en   = and i32 %mh_sh0, 1
  %f38_u   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 38
  %qs_u    = load i32, ptr %f38_u, align 4
  %cfl_ok0 = icmp ne i32 %cfl_en, 0
  %cfl_ok1 = icmp ne i32 %qs_u, 0
  %cfl_mx  = call i32 @llvm.smax.i32(i32 %cbw4_c, i32 %cbh4_c)
  %cb_area = mul i32 %cbw4_c, %cbh4_c
  %mh_ok0  = icmp ne i32 %mh_en, 0
  %mh_ok1  = icmp sle i32 %cfl_mx, 8
  %mh_ok2  = icmp sge i32 %cb_area, 2
  %mh_alw0 = and i1 %mh_ok0, %mh_ok1
  %mh_alw1 = and i1 %mh_alw0, %mh_ok2
  %mh_alw  = and i1 %mh_alw1, %cfl_ok1
  %cfl_any = or i1 %cfl_ok0, %mh_alw
  %cfl_ok2 = icmp sle i32 %cfl_mx, 16
  %f100_cfl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 100
  %sdp_cfl_dis = load i32, ptr %f100_cfl, align 4
  %mx_bwh_c = call i32 @llvm.smax.i32(i32 %bw_mi, i32 %bh_mi)
  %sdp_le16 = icmp sle i32 %mx_bwh_c, 16
  %sdp_dis0 = icmp ne i32 %sdp_cfl_dis, 0
  %sdp_dis1 = and i1 %is_uv_sdp_rim, %sdp_dis0
  %sdp_dis  = and i1 %sdp_dis1, %sdp_le16
  %sdp_cfl_ok = xor i1 %sdp_dis, true
  %cfl_ok3 = and i1 %cfl_any, %cfl_ok1
  %cfl_ok4 = and i1 %cfl_ok3, %cfl_ok2
  %cfl_alw = and i1 %cfl_ok4, %sdp_cfl_ok
  br i1 %cfl_alw, label %rd_cfl_flag, label %do_uv_std

rd_cfl_flag:
  %cu_c64 = sext i32 %c_uv_c to i64
  %cu_rm  = and i32 %c_uv_r, 63
  %cu_r64 = sext i32 %cu_rm to i64
  %pacf   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 61, i64 %cu_c64
  %plcf   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62, i64 %cu_r64
  %acf8   = load i8, ptr %pacf, align 1
  %lcf8   = load i8, ptr %plcf, align 1
  %acf0   = zext i8 %acf8 to i32
  %lcf0   = zext i8 %lcf8 to i32
  %acf    = and i32 %acf0, 1
  %lcf    = and i32 %lcf0, 1
  %cfl_ct = add i32 %acf, %lcf
  %cfl_co = mul i32 %cfl_ct, 6
  %cfl_c6 = sext i32 %cfl_co to i64
  %p_cflc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 57, i64 %cfl_c6
  %is_cfl = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cflc, i32 2, i32 %upd)
  %cfl_on = icmp ne i32 %is_cfl, 0
  br i1 %cfl_on, label %rd_cfl_params, label %do_uv_std

rd_cfl_params:
  br i1 %mh_alw, label %chk_mhccp, label %rd_cfl_type

chk_mhccp:
  br i1 %cfl_ok0, label %rd_mhccp_flag, label %rd_mhccp_dir

rd_mhccp_flag:
  %p_mhc  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 90, i64 0
  %is_mh  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mhc, i32 2, i32 %upd)
  %mh_on  = icmp ne i32 %is_mh, 0
  br i1 %mh_on, label %rd_mhccp_dir, label %rd_cfl_type

rd_mhccp_dir:
  %sg_mn  = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %sg_mx  = call i32 @llvm.smax.i32(i32 %bw_mi, i32 %bh_mi)
  %sg_is1 = icmp eq i32 %sg_mn, 1
  %sg_is2 = icmp eq i32 %sg_mn, 2
  %sg_is4 = icmp eq i32 %sg_mn, 4
  %sg_m8  = icmp sge i32 %sg_mx, 8
  %sg_m16 = icmp sge i32 %sg_mx, 16
  %sg_v1  = select i1 %sg_m8, i32 1, i32 0
  %sg_v2  = select i1 %sg_m16, i32 2, i32 1
  %sg_12  = select i1 %sg_is1, i32 %sg_v1, i32 3
  %sg_23  = select i1 %sg_is2, i32 %sg_v2, i32 %sg_12
  %sz_ctx = select i1 %sg_is4, i32 2, i32 %sg_23
  %mhd_o  = mul i32 %sz_ctx, 7
  %mhd_64 = zext i32 %mhd_o to i64
  %p_mhdc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 91, i64 %mhd_64
  %mh_dir = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mhdc, i32 3, i32 %upd)
  br label %cfl_store_p

rd_cfl_type:
  %p_ctyp  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 58, i64 0
  %cfl_tp0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ctyp, i32 2, i32 %upd)
  %is_exp  = icmp eq i32 %cfl_tp0, 0
  br i1 %is_exp, label %rd_cfl_exp, label %cfl_store_p

rd_cfl_exp:
  %p_csgn = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 59, i64 0
  %cs0    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_csgn, i32 8, i32 %upd)
  %cs     = add i32 %cs0, 1
  %su_m   = mul i32 %cs, 86
  %su     = lshr i32 %su_m, 8
  %su3    = mul i32 %su, 3
  %sv     = sub i32 %cs, %su3
  %su_nz  = icmp ne i32 %su, 0
  br i1 %su_nz, label %rd_cfl_au, label %chk_cfl_av

rd_cfl_au:
  %su_is2 = icmp eq i32 %su, 2
  %au_b   = select i1 %su_is2, i32 3, i32 0
  %au_ctx = add i32 %au_b, %sv
  %au_co  = mul i32 %au_ctx, 12
  %au_c64 = zext i32 %au_co to i64
  %p_auc  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 60, i64 %au_c64
  %au0    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_auc, i32 8, i32 %upd)
  %au1    = add i32 %au0, 1
  %su_o   = and i32 %su, 1
  %au_neg = icmp ne i32 %su_o, 0
  %au_n   = sub i32 0, %au1
  %au_v   = select i1 %au_neg, i32 %au_n, i32 %au1
  br label %chk_cfl_av

chk_cfl_av:
  %au_fin = phi i32 [ 0, %rd_cfl_exp ], [ %au_v, %rd_cfl_au ]
  %sv_nz  = icmp ne i32 %sv, 0
  br i1 %sv_nz, label %rd_cfl_av, label %cfl_store_p

rd_cfl_av:
  %sv_is2 = icmp eq i32 %sv, 2
  %av_b   = select i1 %sv_is2, i32 3, i32 0
  %av_ctx = add i32 %av_b, %su
  %av_co  = mul i32 %av_ctx, 12
  %av_c64 = zext i32 %av_co to i64
  %p_avc  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 60, i64 %av_c64
  %av0    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_avc, i32 8, i32 %upd)
  %av1    = add i32 %av0, 1
  %sv_o   = and i32 %sv, 1
  %av_neg = icmp ne i32 %sv_o, 0
  %av_n   = sub i32 0, %av1
  %av_v   = select i1 %av_neg, i32 %av_n, i32 %av1
  br label %cfl_store_p

cfl_store_p:
  %au_s     = phi i32 [ 0, %rd_mhccp_dir ], [ 0, %rd_cfl_type ], [ %au_fin, %chk_cfl_av ], [ %au_fin, %rd_cfl_av ]
  %av_s     = phi i32 [ 0, %rd_mhccp_dir ], [ 0, %rd_cfl_type ], [ 0, %chk_cfl_av ], [ %av_v, %rd_cfl_av ]
  %cfl_tp   = phi i32 [ 2, %rd_mhccp_dir ], [ %cfl_tp0, %rd_cfl_type ], [ %cfl_tp0, %chk_cfl_av ], [ %cfl_tp0, %rd_cfl_av ]
  %mh_dir_s = phi i32 [ %mh_dir, %rd_mhccp_dir ], [ 0, %rd_cfl_type ], [ 0, %chk_cfl_av ], [ 0, %rd_cfl_av ]
  %au_e     = add i32 %au_s, 8
  %av_e     = add i32 %av_s, 8
  %av_sh    = shl i32 %av_e, 8
  %tp_sh    = shl i32 %cfl_tp, 16
  %mh_sh    = shl i32 %mh_dir_s, 24
  %cp0      = or i32 %au_e, %av_sh
  %cp1      = or i32 %cp0, %tp_sh
  %cp2      = or i32 %cp1, %mh_sh
  %f63_u    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 63
  store i32 %cp2, ptr %f63_u, align 4
  br label %upd_cfl_ctx

do_uv_std:
  %y_is_dir = call i32 @avm_is_dir_mode(i32 %ym_duv)
  %uv_off = mul i32 %y_is_dir, 12
  %uv_off64 = sext i32 %uv_off to i64
  %p_uvc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 5, i64 %uv_off64
  %uv_i0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_uvc, i32 8, i32 %upd)
  %uv_esc = icmp eq i32 %uv_i0, 7
  br i1 %uv_esc, label %uv_lit, label %uv_map

uv_lit:
  %uv_l3 = call i32 @avm_v15_msac_read_literal(ptr %m, i32 3)
  %uv_i1 = add i32 %uv_i0, %uv_l3
  br label %uv_map

uv_map:
  %uv_idx = phi i32 [ %uv_i0, %do_uv_std ], [ %uv_i1, %uv_lit ]
  ; Build uv_intra_mode_list[13]
  %uvlist = alloca [16 x i8], align 1
  %uvsel  = alloca [16 x i8], align 1
  call void @llvm.memset.p0.i64(ptr align 1 %uvsel, i8 0, i64 16, i1 false)
  %ydir_b = icmp ne i32 %y_is_dir, 0
  br i1 %ydir_b, label %uv_put_y, label %uv_put_nd

uv_put_y:
  %ym8_u = trunc i32 %ym_duv to i8
  store i8 %ym8_u, ptr %uvlist, align 1
  %ym64_u = sext i32 %ym_duv to i64
  %pus_y = getelementptr inbounds [16 x i8], ptr %uvsel, i64 0, i64 %ym64_u
  store i8 1, ptr %pus_y, align 1
  br label %uv_put_nd

uv_put_nd:
  %uc0 = phi i32 [ 0, %uv_map ], [ 1, %uv_put_y ]
  %uc0_64 = sext i32 %uc0 to i64
  %u0 = getelementptr inbounds [16 x i8], ptr %uvlist, i64 0, i64 %uc0_64
  store i8 0, ptr %u0, align 1
  %uc1_64 = add i64 %uc0_64, 1
  %u1 = getelementptr inbounds [16 x i8], ptr %uvlist, i64 0, i64 %uc1_64
  store i8 9, ptr %u1, align 1
  %uc2_64 = add i64 %uc0_64, 2
  %u2 = getelementptr inbounds [16 x i8], ptr %uvlist, i64 0, i64 %uc2_64
  store i8 10, ptr %u2, align 1
  %uc3_64 = add i64 %uc0_64, 3
  %u3 = getelementptr inbounds [16 x i8], ptr %uvlist, i64 0, i64 %uc3_64
  store i8 11, ptr %u3, align 1
  %uc4_64 = add i64 %uc0_64, 4
  %u4 = getelementptr inbounds [16 x i8], ptr %uvlist, i64 0, i64 %uc4_64
  store i8 12, ptr %u4, align 1
  %uc5 = add i32 %uc0, 5
  br label %uv_fill

uv_fill:
  %uvi = phi i32 [ 0, %uv_put_nd ], [ %uvi_n, %uv_fl ]
  %ucc = phi i32 [ %uc5, %uv_put_nd ], [ %ucc2, %uv_fl ]
  %uvd = icmp sge i32 %uvi, 8
  br i1 %uvd, label %uv_done, label %uv_fb

uv_fb:
  %uvi64 = sext i32 %uvi to i64
  %puvd = getelementptr inbounds [8 x i8], ptr @avm_default_mode_list_uv, i64 0, i64 %uvi64
  %dm_uv8 = load i8, ptr %puvd, align 1
  %dm_uv64 = zext i8 %dm_uv8 to i64
  %puvs = getelementptr inbounds [16 x i8], ptr %uvsel, i64 0, i64 %dm_uv64
  %uvsv = load i8, ptr %puvs, align 1
  %uv_new = icmp eq i8 %uvsv, 0
  br i1 %uv_new, label %uv_add, label %uv_fl

uv_add:
  %ucc64 = sext i32 %ucc to i64
  %puvl = getelementptr inbounds [16 x i8], ptr %uvlist, i64 0, i64 %ucc64
  store i8 %dm_uv8, ptr %puvl, align 1
  %ucc1 = add i32 %ucc, 1
  br label %uv_fl

uv_fl:
  %ucc2 = phi i32 [ %ucc, %uv_fb ], [ %ucc1, %uv_add ]
  %uvi_n = add i32 %uvi, 1
  br label %uv_fill

uv_done:
  %uvidx64 = sext i32 %uv_idx to i64
  %puv_out = getelementptr inbounds [16 x i8], ptr %uvlist, i64 0, i64 %uvidx64
  %uvm8 = load i8, ptr %puv_out, align 1
  %uvm_std = zext i8 %uvm8 to i32
  br label %upd_cfl_ctx

upd_cfl_ctx:
  %uvm = phi i32 [ 13, %cfl_store_p ], [ %uvm_std, %uv_done ]
  ; Read top/left chroma SMOOTH neighbor flags (bit 1 of above_cfl/left_cfl) before overwriting
  %f50_smu = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  %r0_smu  = load i32, ptr %f50_smu, align 4
  %f107_smu = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 107
  %c0_smu  = load i32, ptr %f107_smu, align 4
  %has_au  = icmp sgt i32 %c_uv_r, %r0_smu
  %has_lu  = icmp sgt i32 %c_uv_c, %c0_smu
  %smu_c64 = sext i32 %c_uv_c to i64
  %smu_rm  = and i32 %c_uv_r, 63
  %smu_r64 = sext i32 %smu_rm to i64
  %p_smua  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 61, i64 %smu_c64
  %p_smul  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62, i64 %smu_r64
  %smua_8  = load i8, ptr %p_smua, align 1
  %smul_8  = load i8, ptr %p_smul, align 1
  %smua_b0 = and i8 %smua_8, 2
  %smul_b0 = and i8 %smul_8, 2
  %smua_i  = select i1 %has_au, i8 %smua_b0, i8 0
  %smul_i  = select i1 %has_lu, i8 %smul_b0, i8 0
  %smua_z  = zext i8 %smua_i to i32
  %smul_z  = zext i8 %smul_i to i32
  %smua_s5 = shl i32 %smua_z, 4
  %smul_s6 = shl i32 %smul_z, 5
  %f81_smu = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_suv = load i32, ptr %f81_smu, align 4
  %f81_scl = and i32 %f81_suv, -97
  %f81_sn0 = or i32 %f81_scl, %smua_s5
  %f81_sn  = or i32 %f81_sn0, %smul_s6
  store i32 %f81_sn, ptr %f81_smu, align 4
  %is_u_cfl = icmp eq i32 %uvm, 13
  %uvm_ge9  = icmp uge i32 %uvm, 9
  %uvm_le11 = icmp ule i32 %uvm, 11
  %is_u_sm  = and i1 %uvm_ge9, %uvm_le11
  %cfl_b0   = zext i1 %is_u_cfl to i8
  %sm_b1    = select i1 %is_u_sm, i8 2, i8 0
  %cfl_st8  = or i8 %cfl_b0, %sm_b1
  br label %ucfl_a
ucfl_a:
  %uci = phi i32 [ 0, %upd_cfl_ctx ], [ %uci_n, %ucfl_a ]
  %ucc_x = add i32 %c_uv_c, %uci
  %ucc_x64 = sext i32 %ucc_x to i64
  %p_uca = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 61, i64 %ucc_x64
  store i8 %cfl_st8, ptr %p_uca, align 1
  %uci_n = add nuw nsw i32 %uci, 1
  %ucic = icmp slt i32 %uci_n, %cbw4_u
  br i1 %ucic, label %ucfl_a, label %ucfl_l
ucfl_l:
  %uri = phi i32 [ 0, %ucfl_a ], [ %uri_n, %ucfl_l ]
  %urr0 = add i32 %c_uv_r, %uri
  %urr = and i32 %urr0, 63
  %urr64 = sext i32 %urr to i64
  %p_ucl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62, i64 %urr64
  store i8 %cfl_st8, ptr %p_ucl, align 1
  %uri_n = add nuw nsw i32 %uri, 1
  %uric = icmp slt i32 %uri_n, %cbh4_u
  br i1 %uric, label %ucfl_l, label %ucfl_done

ucfl_done:
  br i1 %is_uv_sdp_rim, label %ret_modes_sdp, label %chk_pal_y

ret_modes_sdp:
  %uvm_sh_s = shl i32 %uvm, 8
  %yad_es   = add i32 %yad_duv, 4
  %yad_shs  = shl i32 %yad_es, 16
  %pk1_s    = or i32 %uvm_sh_s, %ym_duv
  %pk_s     = or i32 %pk1_s, %yad_shs
  ret i32 %pk_s

chk_pal_y:
  %uvm_fin = phi i32 [ 0, %read_uv ], [ %uvm, %ucfl_done ]
  %ym_cp   = phi i32 [ %y_mode, %read_uv ], [ %ym_duv, %ucfl_done ]
  %yad_cp  = phi i32 [ %y_ad, %read_uv ], [ %yad_duv, %ucfl_done ]
  %nb0_cp  = phi i32 [ %nb0_fm, %read_uv ], [ %nb0_duv, %ucfl_done ]
  %nb1_cp  = phi i32 [ %nb1_fm, %read_uv ], [ %nb1_duv, %ucfl_done ]
  %mic_cp  = phi i32 [ %mic_m, %read_uv ], [ %mic_duv, %ucfl_done ]
  ; Read palette_y_mode_cdf when allow_sct && 1 <= bsl <= 4 && y_mode == DC_PRED (0)
  %f47_p = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 47
  %asct = load i32, ptr %f47_p, align 4
  %c_sct = icmp ne i32 %asct, 0
  %c_bsl0 = icmp sge i32 %bsl_u, 1
  %c_bsl1 = icmp sle i32 %bsl_u, 4
  %c_bsl = and i1 %c_bsl0, %c_bsl1
  %c_dc  = icmp eq i32 %ym_cp, 0
  %c_p1  = and i1 %c_sct, %c_bsl
  %do_pal = and i1 %c_p1, %c_dc
  br i1 %do_pal, label %rd_pal_y, label %chk_dip
rd_pal_y:
  %p_paly = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 46, i64 0
  %_paly = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_paly, i32 2, i32 %upd)
  br label %chk_dip
chk_dip:
  %pal_sz_y = phi i32 [ 0, %chk_pal_y ], [ %_paly, %rd_pal_y ]
  %f75_dip  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %ite_dipv = load i32, ptr %f75_dip, align 4
  %dip_en0  = and i32 %ite_dipv, 8
  %dip_en   = icmp ne i32 %dip_en0, 0
  %dip_npal = icmp eq i32 %pal_sz_y, 0
  %dip_bw   = icmp sge i32 %bw_mi, 2
  %dip_bh   = icmp sge i32 %bh_mi, 2
  %dip_area = mul i32 %bw_mi, %bh_mi
  %dip_ar   = icmp sge i32 %dip_area, 8
  %dip_c0   = and i1 %c_dc, %dip_en
  %dip_c1   = and i1 %dip_npal, %dip_bw
  %dip_c2   = and i1 %dip_bh, %dip_ar
  %dip_c3   = and i1 %dip_c0, %dip_c1
  %do_dip   = and i1 %dip_c3, %dip_c2
  br i1 %do_dip, label %rd_dip, label %ret_modes
rd_dip:
  %dip_a1   = lshr i32 %nb0_cp, 3
  %dip_l1   = lshr i32 %nb1_cp, 3
  %dip_av   = and i32 %dip_a1, 1
  %dip_lv   = and i32 %dip_l1, 1
  %dip_ctx  = add i32 %dip_av, %dip_lv
  %dip_off  = mul i32 %dip_ctx, 6
  %dip_o64  = zext i32 %dip_off to i64
  %p_dipc   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 82, i64 %dip_o64
  %dip_on   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_dipc, i32 2, i32 %upd)
  %dip_is1  = icmp ne i32 %dip_on, 0
  br i1 %dip_is1, label %rd_dip_mode, label %ret_modes
rd_dip_mode:
  %dip_tp   = call i32 @avm_v15_msac_read_bit(ptr %m)
  %p_dipm   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 83, i64 0
  %dip_m    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_dipm, i32 6, i32 %upd)
  %dip_tp4  = shl i32 %dip_tp, 4
  %dip_mp1  = add i32 %dip_m, 1
  %dip_v1   = or i32 %dip_tp4, %dip_mp1
  br label %dip_fm_a
dip_fm_a:
  %dfi_a    = phi i32 [ 0, %rd_dip_mode ], [ %dfi_an, %dip_fm_a ]
  %df_ac    = add i32 %mi_col, %dfi_a
  %df_acin  = icmp slt i32 %df_ac, %mic_cp
  %df_accl  = select i1 %df_acin, i32 %df_ac, i32 0
  %df_ac64  = sext i32 %df_accl to i64
  %p_dfma   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 79, i64 %df_ac64
  %dfma_old = load i8, ptr %p_dfma, align 1
  %dfma_new = or i8 %dfma_old, 8
  store i8 %dfma_new, ptr %p_dfma, align 1
  %dfi_an   = add i32 %dfi_a, 1
  %df_ad    = icmp sge i32 %dfi_an, %bw_mi
  br i1 %df_ad, label %dip_fm_l, label %dip_fm_a
dip_fm_l:
  %dfi_l    = phi i32 [ 0, %dip_fm_a ], [ %dfi_ln, %dip_fm_l ]
  %df_lr0   = add i32 %mi_row, %dfi_l
  %df_lr    = and i32 %df_lr0, 63
  %df_lr64  = zext i32 %df_lr to i64
  %p_dfml   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 80, i64 %df_lr64
  %dfml_old = load i8, ptr %p_dfml, align 1
  %dfml_new = or i8 %dfml_old, 8
  store i8 %dfml_new, ptr %p_dfml, align 1
  %dfi_ln   = add i32 %dfi_l, 1
  %df_ld    = icmp sge i32 %dfi_ln, %bh_mi
  br i1 %df_ld, label %ret_modes, label %dip_fm_l
ret_modes:
  %dip_val  = phi i32 [ 0, %chk_dip ], [ 0, %rd_dip ], [ %dip_v1, %dip_fm_l ]
  %f81_ret  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_old  = load i32, ptr %f81_ret, align 4
  %f81_lo   = and i32 %f81_old, 4095
  %yad_enc  = add i32 %yad_cp, 4
  %yad_m7   = and i32 %yad_enc, 7
  %yad_sh12 = shl i32 %yad_m7, 12
  %ym_sh16  = shl i32 %ym_cp, 16
  %dip_sh24 = shl i32 %dip_val, 24
  %f81_n0a  = or i32 %f81_lo, %yad_sh12
  %f81_n0   = or i32 %f81_n0a, %ym_sh16
  %f81_n1   = or i32 %f81_n0, %dip_sh24
  store i32 %f81_n1, ptr %f81_ret, align 4
  %uvm_sh = shl i32 %uvm_fin, 8
  %yad_sh  = shl i32 %yad_enc, 16
  %pk1     = or i32 %uvm_sh, %ym_cp
  %packed  = or i32 %pk1, %yad_sh
  ret i32 %packed
}

; ============================================================================
; 4. Exact AVM v15.0.0 Level-Map TXB Coefficient Decoder
; ============================================================================

define private i32 @read_exp_golomb(ptr %m, i32 %k) {
entry:
  %len0 = call i32 @avm_v15_msac_read_unary(ptr %m, i32 21)
  %len  = add i32 %len0, %k
  %x0   = shl i32 1, %len
  %lit  = call i32 @avm_v15_msac_read_literal(ptr %m, i32 %len)
  %x1   = add i32 %x0, %lit
  %off  = shl i32 1, %k
  %res  = sub i32 %x1, %off
  ret i32 %res
}

define private i32 @read_adaptive_hr(ptr %m, i32 %ctx) {
entry:
  ; adaptive_table = { 4, 8, 16, 32, 64 } -> m = 1..6
  %g4  = icmp sge i32 %ctx, 4
  %g8  = icmp sge i32 %ctx, 8
  %g16 = icmp sge i32 %ctx, 16
  %g32 = icmp sge i32 %ctx, 32
  %g64 = icmp sge i32 %ctx, 64
  %m0 = add i32 1, 0
  %m1 = select i1 %g4,  i32 2, i32 %m0
  %m2 = select i1 %g8,  i32 3, i32 %m1
  %m3 = select i1 %g16, i32 4, i32 %m2
  %m4 = select i1 %g32, i32 5, i32 %m3
  %mm = select i1 %g64, i32 6, i32 %m4
  %cmax0 = add i32 %mm, 4
  %cm_gt = icmp sgt i32 %cmax0, 6
  %cmax  = select i1 %cm_gt, i32 6, i32 %cmax0
  %q = call i32 @avm_v15_msac_read_unary(ptr %m, i32 %cmax)
  %is_eg = icmp eq i32 %q, %cmax
  br i1 %is_eg, label %do_eg, label %do_gr
do_eg:
  %kp = add i32 %mm, 1
  %rem_eg = call i32 @read_exp_golomb(ptr %m, i32 %kp)
  br label %done
do_gr:
  %rem_gr = call i32 @avm_v15_msac_read_literal(ptr %m, i32 %mm)
  br label %done
done:
  %rem = phi i32 [ %rem_eg, %do_eg ], [ %rem_gr, %do_gr ]
  %qsh = shl i32 %q, %mm
  %res = add i32 %rem, %qsh
  ret i32 %res
}

; Decode one TXB into dqcoeff[min(n,32)*min(n,32)], returns eob (0 if skipped)
; plane: 0=Y, 1=U, 2=V; tx_idx: 0=4x4, 1=8x8, 2=16x16, 3=32x32, 4=64x64
define void @avm_v15_clear_txb_ent_wh(ptr %ctx, i32 %plane, i32 %tx_row, i32 %tx_col, i32 %lw, i32 %lh) {
entry:
  %unit_w = shl i32 1, %lw
  %unit_h = shl i32 1, %lh
  %p_off_a = mul i32 %plane, 1024
  %p_off_l = mul i32 %plane, 64
  br label %loop_a
loop_a:
  %cia = phi i32 [ 0, %entry ], [ %cia_n, %loop_a ]
  %cai = add i32 %p_off_a, %tx_col
  %cai2 = add i32 %cai, %cia
  %cai64 = sext i32 %cai2 to i64
  %pcae = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 32, i64 %cai64
  store i8 0, ptr %pcae, align 1
  %cia_n = add i32 %cia, 1
  %cda = icmp sge i32 %cia_n, %unit_w
  br i1 %cda, label %loop_l, label %loop_a
loop_l:
  %cil = phi i32 [ 0, %loop_a ], [ %cil_n, %loop_l ]
  %clr0 = add i32 %tx_row, %cil
  %clr1 = and i32 %clr0, 63
  %cli2 = add i32 %p_off_l, %clr1
  %cli64 = sext i32 %cli2 to i64
  %pcle = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 33, i64 %cli64
  store i8 0, ptr %pcle, align 1
  %cil_n = add i32 %cil, 1
  %cdl = icmp sge i32 %cil_n, %unit_h
  br i1 %cdl, label %exit, label %loop_l
exit:
  ret void
}

define void @avm_v15_clear_txb_ent(ptr %ctx, i32 %plane, i32 %tx_row, i32 %tx_col, i32 %tx_idx) {
entry:
  call void @avm_v15_clear_txb_ent_wh(ptr %ctx, i32 %plane, i32 %tx_row, i32 %tx_col, i32 %tx_idx, i32 %tx_idx)
  ret void
}

define internal i32 @avm_tcq_next_state(i32 %state, i32 %abs_level) alwaysinline {
entry:
  %a0 = and i32 %abs_level, 1
  %s0 = and i32 %state, 1
  %x0 = xor i32 %a0, %s0
  %x2 = shl i32 %x0, 2
  %s2 = and i32 %state, 4
  %b2 = xor i32 %s2, %x2
  %s12 = and i32 %state, 6
  %b01 = lshr i32 %s12, 1
  %o0 = or i32 %b2, %b01
  %o1 = or i32 %o0, -2147483648
  %msk = ashr i32 %state, 31
  %res = and i32 %o1, %msk
  ret i32 %res
}

@avm_dir_nom_ang = private constant [8 x i16] [
  i16 90, i16 180, i16 45, i16 135, i16 113, i16 157, i16 203, i16 67
], align 2
@avm_dir_wa_th = private constant [4 x i8] [
  i8 61, i8 73, i8 82, i8 86
], align 1

define internal i32 @avm_wa_mode_remap(i32 %mode, i32 %f81, i32 %lw, i32 %lh) {
entry:
  %ge1 = icmp sge i32 %mode, 1
  %le8 = icmp sle i32 %mode, 8
  %is_dir = and i1 %ge1, %le8
  %not_sq = icmp ne i32 %lw, %lh
  %do_chk = and i1 %is_dir, %not_sq
  br i1 %do_chk, label %calc, label %ret_orig
calc:
  %mrl0 = lshr i32 %f81, 1
  %mrl_idx = and i32 %mrl0, 3
  %mrl_is1 = icmp eq i32 %mrl_idx, 1
  %mrl_is2 = icmp eq i32 %mrl_idx, 2
  %mrl_a1  = select i1 %mrl_is1, i32 1, i32 0
  %mrl_adj = select i1 %mrl_is2, i32 -1, i32 %mrl_a1
  %yad0 = lshr i32 %f81, 12
  %yad_raw = and i32 %yad0, 7
  %yad_nz = icmp ne i32 %yad_raw, 0
  %yad_s  = sub i32 %yad_raw, 4
  %y_ang  = select i1 %yad_nz, i32 %yad_s, i32 0
  %mm1 = sub i32 %mode, 1
  %mm1_64 = zext i32 %mm1 to i64
  %p_nom = getelementptr inbounds [8 x i16], ptr @avm_dir_nom_ang, i64 0, i64 %mm1_64
  %nom16 = load i16, ptr %p_nom, align 2
  %nom   = zext i16 %nom16 to i32
  %ya3   = mul i32 %y_ang, 3
  %ang0  = add i32 %nom, %ya3
  %angle = add i32 %ang0, %mrl_adj
  %rect  = sub i32 %lw, %lh
  %r_gt0 = icmp sgt i32 %rect, 0
  br i1 %r_gt0, label %wa_gt, label %wa_lt
wa_gt:
  %ti_g0 = sub i32 %rect, 1
  %ti_g  = call i32 @min_i32(i32 %ti_g0, i32 3)
  %ti_g64 = zext i32 %ti_g to i64
  %p_thg = getelementptr inbounds [4 x i8], ptr @avm_dir_wa_th, i64 0, i64 %ti_g64
  %thg8  = load i8, ptr %p_thg, align 1
  %thg   = zext i8 %thg8 to i32
  %lim_g = sub i32 270, %thg
  %rem_g = icmp sgt i32 %angle, %lim_g
  %res_g = select i1 %rem_g, i32 3, i32 %mode
  ret i32 %res_g
wa_lt:
  %ti_l0 = sub i32 -1, %rect
  %ti_l  = call i32 @min_i32(i32 %ti_l0, i32 3)
  %ti_l64 = zext i32 %ti_l to i64
  %p_thl = getelementptr inbounds [4 x i8], ptr @avm_dir_wa_th, i64 0, i64 %ti_l64
  %thl8  = load i8, ptr %p_thl, align 1
  %thl   = zext i8 %thl8 to i32
  %rem_l = icmp slt i32 %angle, %thl
  %res_l = select i1 %rem_l, i32 7, i32 %mode
  ret i32 %res_l
ret_orig:
  ret i32 %mode
}

define i32 @avm_v15_decode_txb(ptr %ctx, ptr %m, i32 %plane, i32 %tx_row, i32 %tx_col,
                                i32 %tx_idx, ptr %dqcoeff) {
entry:
  %r = call i32 @avm_v15_decode_txb_ex(ptr %ctx, ptr %m, i32 %plane, i32 %tx_row, i32 %tx_col, i32 %tx_idx, ptr %dqcoeff, i32 0, ptr null)
  ret i32 %r
}

; AV2 inter reduced_txtp_set=0 (setidx, idx) -> (tx_ver << 4) | tx_hor (0=DCT,1=ADST,2=FLIPADST,3=IDTX)
@avm_inter_txtp_hv = private constant [32 x i8] [
  i8 51, i8 131, i8 112, i8 147, i8 113, i8 163, i8 114, i8 0, i8 16, i8 1, i8 32, i8 2, i8 17, i8 34, i8 18, i8 33,
  i8 51, i8 131, i8 112, i8 0, i8 16, i8 1, i8 32, i8 2, i8 17, i8 34, i8 18, i8 33, i8 0, i8 0, i8 0, i8 0
], align 1

; txtp_long_tbl[long_dct][w_lt_h][short_idx] -> (tx_class<<6)|(ver_tx<<4)|hor_tx
@avm_txtp_long_tbl = private constant [16 x i8] [
  i8 131, i8 147, i8 163, i8 51,
  i8 112, i8 113, i8 114, i8 51,
  i8 0,   i8 16,  i8 32,  i8 112,
  i8 0,   i8 1,   i8 2,   i8 131
], align 1

define i32 @avm_v15_decode_txb_ex(ptr %ctx, ptr %m, i32 %plane, i32 %tx_row, i32 %tx_col,
                                   i32 %tx_idx, ptr %dqcoeff, i32 %is_inter, ptr %inter_tx_cdf) {
entry:
  %levels = alloca [1600 x i8], align 16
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
  %td_s0 = add i32 %lw, %lh
  %td_s1 = add i32 %td_s0, 1
  %td_ctx = lshr i32 %td_s1, 1
  %slw   = call i32 @min_i32(i32 %lw, i32 3)
  %slh   = call i32 @min_i32(i32 %lh, i32 3)
  %sw    = shl i32 4, %slw
  %sh    = shl i32 4, %slh
  %bwl   = add i32 %slh, 2
  %bwl_x = add i32 %slw, 2
  %unit_w = shl i32 1, %lw
  %unit_h = shl i32 1, %lh
  %tx2dsz = add i32 %slw, %slh
  %w2 = mul i32 %sw, %sh
  %w2_b = shl i32 %w2, 2
  %w2_b64 = sext i32 %w2_b to i64

  ; Compute dc_sign_ctx and entropy_ctx from above_ent[plane] and left_ent[plane]
  ; Clamp above count to (mic >> ss) - tx_col and left count to (mir >> ss) - tx_row (exact AVM v15!)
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
  %unit_a = call i32 @min_i32(i32 %unit_w, i32 %rem_c)
  %unit_l = call i32 @min_i32(i32 %unit_h, i32 %rem_r)

  %p_off_a = mul i32 %plane, 1024
  %p_off_l = mul i32 %plane, 64
  %is_int_f = and i32 %is_inter, 1
  %is_sub_tx = lshr i32 %is_inter, 1
  %f75_ib   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %ite_ib   = load i32, ptr %f75_ib, align 4
  %fsc_ib0  = and i32 %ite_ib, 4
  %fsc_en_b = icmp ne i32 %fsc_ib0, 0
  %f81_ib   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_v_ib = load i32, ptr %f81_ib, align 4
  %fsc_b0   = and i32 %f81_v_ib, 1
  %fsc_b1   = icmp ne i32 %fsc_b0, 0
  %is_intra_ib = icmp eq i32 %is_int_f, 0
  %fsc_blk_b = and i1 %is_intra_ib, %fsc_b1
  %fsc_blk_i = zext i1 %fsc_blk_b to i32
  %is_pl0_ib = icmp eq i32 %plane, 0
  %fsc_y_0   = and i1 %fsc_blk_b, %is_pl0_ib
  %fsc_y_b   = and i1 %fsc_y_0, %fsc_en_b
  br label %ent_loop_a

ent_loop_a:
  %eia = phi i32 [ 0, %entry ], [ %eia_n, %ent_body_a ]
  %dcs_a = phi i32 [ 0, %entry ], [ %dcs_an, %ent_body_a ]
  %ae  = phi i32 [ 0, %entry ], [ %ae_n, %ent_body_a ]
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
  %as  = lshr i32 %av, 3 ; COEFF_CONTEXT_BITS = 3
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

  ; Read txb_skip (all_zero)
  %is_v = icmp eq i32 %plane, 2
  br i1 %is_v, label %skip_v, label %skip_yu

skip_v:
  %eob_u = load i32, ptr %f40, align 4
  %has_eu = icmp ne i32 %eob_u, 0
  %v_ctx = select i1 %has_eu, i32 6, i32 0
  %v_sub_b = icmp ne i32 %is_sub_tx, 0
  %v_sub_o = select i1 %v_sub_b, i32 3, i32 0
  %vc_t0 = add i32 %ctx_base, %v_ctx
  %vc_tot = add i32 %vc_t0, %v_sub_o
  %vc_i = mul i32 %vc_tot, 6
  %vc_i64 = sext i32 %vc_i to i64
  %pvsk = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 7, i64 %vc_i64
  %az_v = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pvsk, i32 2, i32 %upd)
  br label %skip_done

skip_yu:
  ; txb_skip_cdf[is_int_f][tx_idx][skip_ctx] (stride: [2][5][10][6], plane stride = 300)
  %is_u = icmp eq i32 %plane, 1
  %u_ctx = add i32 %ctx_base, 6
  %y_sub_b = icmp ne i32 %is_sub_tx, 0
  %ae_c4 = call i32 @min_i32(i32 %ae, i32 4)
  %le_c4 = call i32 @min_i32(i32 %le, i32 4)
  %diag0 = add i32 %ae_c4, %le_c4
  %diag3 = add i32 %diag0, 3
  %y_sub_ctx = lshr i32 %diag3, 1
  %y_sk_ctx = select i1 %y_sub_b, i32 %y_sub_ctx, i32 0
  %y_sk_f = select i1 %fsc_y_b, i32 9, i32 %y_sk_ctx
  %sk_ctx = select i1 %is_u, i32 %u_ctx, i32 %y_sk_f
  %sk_pl_i = or i32 %is_int_f, %fsc_blk_i
  %sk_pm = mul i32 %sk_pl_i, 300
  %sk_t = mul i32 %td_ctx, 60
  %sk_c = mul i32 %sk_ctx, 6
  %sk_o0 = add i32 %sk_pm, %sk_t
  %sk_off = add i32 %sk_o0, %sk_c
  %sk_off64 = sext i32 %sk_off to i64
  %psk = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 6, i64 %sk_off64
  %az_yu = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %psk, i32 2, i32 %upd)
  br i1 %is_u, label %save_eu, label %skip_done

save_eu:
  %eu_nz = icmp eq i32 %az_yu, 0
  %eu_v = zext i1 %eu_nz to i32
  store i32 %eu_v, ptr %f40, align 4
  br label %skip_done

skip_done:
  %all_zero = phi i32 [ %az_v, %skip_v ], [ %az_yu, %skip_yu ], [ %az_yu, %save_eu ]
  %is_zero = icmp ne i32 %all_zero, 0
  br i1 %is_zero, label %ret_zero, label %dec_eob

ret_zero:
  ; Clear above/left entropy context for this TXB
  call void @avm_v15_clear_txb_ent_wh(ptr %ctx, i32 %plane, i32 %tx_row, i32 %tx_col, i32 %lw, i32 %lh)
  %is_pl0_rz = icmp eq i32 %plane, 0
  br i1 %is_pl0_rz, label %ret_zero_y, label %ret_zero_0

ret_zero_y:
  %f67_rz = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  %rz_tx  = select i1 %fsc_y_b, i32 51, i32 0
  store i32 %rz_tx, ptr %f67_rz, align 4
  ret i32 0

ret_zero_0:
  ret i32 0

dec_eob:
  call void @llvm.memset.p0.i64(ptr align 4 %dqcoeff, i8 0, i64 %w2_b64, i1 false)
  ; pl_ctx = (plane > 0) ? 2 : is_int_f (get_eob_plane_ctx: intra Y=0, inter Y=1, UV=2)
  %pl_ctx = select i1 %is_uv, i32 2, i32 %is_int_f

  ; Select eob_flag_cdf based on tx2dsz = slw + slh (0..6 -> eob16..eob1024)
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
  %ep0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pe16, i32 5, i32 %upd)
  %ept0 = add i32 %ep0, 1
  br label %eob_extra_chk
eob_32:
  %eo32 = mul i32 %pl_ctx, 10
  %eo32_64 = sext i32 %eo32 to i64
  %pe32 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 9, i64 %eo32_64
  %ep_32 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pe32, i32 6, i32 %upd)
  %ept_32 = add i32 %ep_32, 1
  br label %eob_extra_chk
eob_64:
  %eo64 = mul i32 %pl_ctx, 11
  %eo64_64 = sext i32 %eo64 to i64
  %pe64 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 10, i64 %eo64_64
  %ep1 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pe64, i32 7, i32 %upd)
  %ept1 = add i32 %ep1, 1
  br label %eob_extra_chk
eob_128:
  %eo128 = mul i32 %pl_ctx, 12
  %eo128_64 = sext i32 %eo128 to i64
  %pe128 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 11, i64 %eo128_64
  %ep_128 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pe128, i32 8, i32 %upd)
  %ept_128 = add i32 %ep_128, 1
  br label %eob_extra_chk
eob_256:
  %eo256 = mul i32 %pl_ctx, 12
  %eo256_64 = sext i32 %eo256 to i64
  %pe256 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 12, i64 %eo256_64
  %ep2_0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pe256, i32 8, i32 %upd)
  %ep2_esc = icmp eq i32 %ep2_0, 7
  br i1 %ep2_esc, label %eob_256_lit, label %eob_256_done
eob_256_lit:
  %ep2_l = call i32 @avm_v15_msac_read_literal(ptr %m, i32 1)
  %ep2_1 = add i32 %ep2_0, %ep2_l
  br label %eob_256_done
eob_256_done:
  %ep2 = phi i32 [ %ep2_0, %eob_256 ], [ %ep2_1, %eob_256_lit ]
  %ept2 = add i32 %ep2, 1
  br label %eob_extra_chk
eob_512:
  %eo512 = mul i32 %pl_ctx, 12
  %eo512_64 = sext i32 %eo512 to i64
  %pe512 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 13, i64 %eo512_64
  %ep5_0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pe512, i32 8, i32 %upd)
  %ep5_esc = icmp eq i32 %ep5_0, 7
  br i1 %ep5_esc, label %eob_512_lit, label %eob_512_done
eob_512_lit:
  %ep5_l = call i32 @avm_v15_msac_read_literal(ptr %m, i32 2)
  %ep5_1 = add i32 %ep5_0, %ep5_l
  br label %eob_512_done
eob_512_done:
  %ep5 = phi i32 [ %ep5_0, %eob_512 ], [ %ep5_1, %eob_512_lit ]
  %ept5 = add i32 %ep5, 1
  br label %eob_extra_chk
eob_1024:
  %eo1024 = mul i32 %pl_ctx, 12
  %eo1024_64 = sext i32 %eo1024 to i64
  %pe1024 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 14, i64 %eo1024_64
  %ep3_0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pe1024, i32 8, i32 %upd)
  %ep3_esc = icmp eq i32 %ep3_0, 7
  br i1 %ep3_esc, label %eob_1024_lit, label %eob_1024_done
eob_1024_lit:
  %ep3_l = call i32 @avm_v15_msac_read_literal(ptr %m, i32 2)
  %ep3_1 = add i32 %ep3_0, %ep3_l
  br label %eob_1024_done
eob_1024_done:
  %ep3 = phi i32 [ %ep3_0, %eob_1024 ], [ %ep3_1, %eob_1024_lit ]
  %ept3 = add i32 %ep3, 1
  br label %eob_extra_chk

eob_extra_chk:
  %eob_pt = phi i32 [ %ept0, %eob_16 ], [ %ept_32, %eob_32 ], [ %ept1, %eob_64 ], [ %ept_128, %eob_128 ], [ %ept2, %eob_256_done ], [ %ept5, %eob_512_done ], [ %ept3, %eob_1024_done ]
  ; Note: for eob_pt >= 8 (when tx >= 256): eob_pt can go up to 11? Wait: eob256 has 8 syms (eob_pt 1..8),
  ; if eob_pt == 8 on 256/1024, AVM reads eob_extra_cdf! Let's handle eob_offset_bits[eob_pt]:
  %ept64 = sext i32 %eob_pt to i64
  %p_ob = getelementptr inbounds [12 x i32], ptr @avm_eob_offset_bits, i64 0, i64 %ept64
  %obits = load i32, ptr %p_ob, align 4
  %has_ex = icmp sgt i32 %obits, 0
  br i1 %has_ex, label %read_eob_ex, label %eob_calc

read_eob_ex:
  %p_eex = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 15, i64 0
  %eb0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_eex, i32 2, i32 %upd)
  %obm1 = sub i32 %obits, 1
  %ex0 = shl i32 %eb0, %obm1
  %has_more_ex = icmp sgt i32 %obm1, 0
  br i1 %has_more_ex, label %read_eob_lit, label %eob_calc

read_eob_lit:
  %ex_lit = call i32 @avm_v15_msac_read_literal(ptr %m, i32 %obm1)
  %ex1 = or i32 %ex0, %ex_lit
  br label %eob_calc

eob_calc:
  %eob_ex = phi i32 [ 0, %eob_extra_chk ], [ %ex0, %read_eob_ex ], [ %ex1, %read_eob_lit ]
  %p_gs = getelementptr inbounds [12 x i32], ptr @avm_eob_group_start, i64 0, i64 %ept64
  %gstart = load i32, ptr %p_gs, align 4
  %eob = add i32 %gstart, %eob_ex

  ; For inter Y blocks: exclude only 64x64, 64x32, 32x64 (t_dim->sub == TX_32X32 <=> tctx == 4 && tmin >= 3)
  %is_iy0 = icmp ne i32 %is_int_f, 0
  %is_iy1 = icmp eq i32 %plane, 0
  %is_iy_le3 = icmp sle i32 %tctx, 3
  %is_iy_64s = icmp sle i32 %tmin, 2
  %is_iy2 = or i1 %is_iy_le3, %is_iy_64s
  %is_iy3 = icmp ne ptr %inter_tx_cdf, null
  %iy_a = and i1 %is_iy0, %is_iy1
  %iy_b = and i1 %is_iy2, %is_iy3
  %do_txtp = and i1 %iy_a, %iy_b
  br i1 %do_txtp, label %rd_inter_txtp, label %chk_intra_txtp

chk_intra_txtp:
  %f67_t = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  %cnd_bit_t = and i32 %ite_ib, 2048
  %inh_uv_0  = icmp ne i32 %plane, 0
  %inh_uv_1  = icmp ne i32 %is_int_f, 0
  %inh_uv_2  = icmp ne i32 %cnd_bit_t, 0
  %inh_uv_a  = and i1 %inh_uv_0, %inh_uv_1
  %inh_uv    = and i1 %inh_uv_a, %inh_uv_2
  br i1 %inh_uv, label %chk_inter_uv_txtp, label %clr_txtp_t

clr_txtp_t:
  store i32 0, ptr %f67_t, align 4
  br i1 %fsc_y_b, label %set_fsc_idtx, label %chk_intra_txtp_2

chk_inter_uv_txtp:
  %inh_v0   = load i32, ptr %f67_t, align 4
  %inh_lo   = and i32 %inh_v0, 63
  %inh_th   = and i32 %inh_lo, 15
  %inh_tv   = lshr i32 %inh_lo, 4
  %inh_w64  = icmp eq i32 %lw, 4
  %inh_w32  = icmp sge i32 %lw, 3
  %inh_h64  = icmp eq i32 %lh, 4
  %inh_h32  = icmp sge i32 %lh, 3
  %inh_th0  = icmp ne i32 %inh_th, 0
  %inh_th12a = icmp sge i32 %inh_th, 1
  %inh_th12b = icmp sle i32 %inh_th, 2
  %inh_th12  = and i1 %inh_th12a, %inh_th12b
  %inh_tv0  = icmp ne i32 %inh_tv, 0
  %inh_tv12a = icmp sge i32 %inh_tv, 1
  %inh_tv12b = icmp sle i32 %inh_tv, 2
  %inh_tv12  = and i1 %inh_tv12a, %inh_tv12b
  %bad_w64  = and i1 %inh_w64, %inh_th0
  %bad_w32  = and i1 %inh_w32, %inh_th12
  %bad_h64  = and i1 %inh_h64, %inh_tv0
  %bad_h32  = and i1 %inh_h32, %inh_tv12
  %inh_16w  = icmp eq i32 %lw, 2
  %inh_16h  = icmp eq i32 %lh, 2
  %inh_16sq = and i1 %inh_16w, %inh_16h
  %inh_tv3  = icmp eq i32 %inh_tv, 3
  %inh_th3  = icmp eq i32 %inh_th, 3
  %bad_16a  = and i1 %inh_tv3, %inh_th12
  %bad_16b  = and i1 %inh_th3, %inh_tv12
  %bad_16c  = or i1 %bad_16a, %bad_16b
  %bad_16   = and i1 %inh_16sq, %bad_16c
  %inh_32sq = and i1 %inh_w32, %inh_h32
  %inh_1d0  = icmp eq i32 %inh_lo, 3
  %inh_1d1  = icmp eq i32 %inh_lo, 48
  %inh_1d   = or i1 %inh_1d0, %inh_1d1
  %bad_32   = and i1 %inh_32sq, %inh_1d
  %inh_sum  = add i32 %lw, %lh
  %bad_big  = icmp sge i32 %inh_sum, 7
  %b0 = or i1 %bad_w64, %bad_w32
  %b1 = or i1 %bad_h64, %bad_h32
  %b2 = or i1 %b0, %b1
  %b3 = or i1 %bad_16, %bad_32
  %b4 = or i1 %b2, %b3
  %bad_inh = or i1 %b4, %bad_big
  %inh_f   = select i1 %bad_inh, i32 0, i32 %inh_v0
  store i32 %inh_f, ptr %f67_t, align 4
  %inh_idtx_b = icmp eq i32 %inh_f, 51
  %inh_idtx_i = zext i1 %inh_idtx_b to i32
  br label %after_txtp

set_fsc_idtx:
  store i32 51, ptr %f67_t, align 4
  br label %after_txtp

chk_intra_txtp_2:
  %it_0 = icmp eq i32 %is_int_f, 0
  %it_1 = icmp eq i32 %plane, 0
  %it_2 = icmp sle i32 %tmin, 2
  %it_3 = icmp sgt i32 %eob, 1
  %it_a = and i1 %it_0, %it_1
  %it_b = and i1 %it_2, %it_3
  %it_c = and i1 %it_a, %it_b
  br i1 %it_c, label %rd_intra_txtp, label %after_txtp

rd_intra_txtp:
  %f64_t = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 64
  %rtx_v = load i32, ptr %f64_t, align 4
  %is_r2 = icmp eq i32 %rtx_v, 2
  br i1 %is_r2, label %after_txtp, label %rd_intra_tx_sym

rd_intra_tx_sym:
  %is_ilong = icmp sge i32 %tctx, 3
  br i1 %is_ilong, label %rd_intra_l32, label %rd_intra_tx_norm

rd_intra_l32:
  %is_il64 = icmp eq i32 %tctx, 4
  br i1 %is_il64, label %rd_intra_l32_s1d, label %rd_intra_l32_dct

rd_intra_l32_dct:
  %p_il32 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 103, i64 0
  %il_dct_r = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_il32, i32 2, i32 %upd)
  br label %rd_intra_l32_s1d

rd_intra_l32_s1d:
  %il_dct = phi i32 [ 1, %rd_intra_l32 ], [ %il_dct_r, %rd_intra_l32_dct ]
  %il_s_o = mul i32 %tmin, 8
  %il_s64 = zext i32 %il_s_o to i64
  %p_is1d = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 104, i64 %il_s64
  %il_s1d = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_is1d, i32 4, i32 %upd)
  %w_lt_h_b = icmp slt i32 %lw, %lh
  %w_lt_h = zext i1 %w_lt_h_b to i32
  %lt_i0  = shl i32 %il_dct, 3
  %lt_i1  = shl i32 %w_lt_h, 2
  %lt_i2  = or i32 %lt_i0, %lt_i1
  %lt_i   = or i32 %lt_i2, %il_s1d
  %lt_i64 = zext i32 %lt_i to i64
  %p_ltt  = getelementptr inbounds [16 x i8], ptr @avm_txtp_long_tbl, i64 0, i64 %lt_i64
  %lt_v8  = load i8, ptr %p_ltt, align 1
  %lt_v   = zext i8 %lt_v8 to i32
  store i32 %lt_v, ptr %f67_t, align 4
  %il_idtx_b  = icmp eq i32 %lt_v, 51
  %il_is_idtx = zext i1 %il_idtx_b to i32
  br label %after_txtp

rd_intra_tx_norm:
  %is_r1 = icmp eq i32 %rtx_v, 1
  br i1 %is_r1, label %rd_tx_red1, label %rd_tx_full7

rd_tx_red1:
  %tr_o = mul i32 %tmin, 6
  %tr_o64 = zext i32 %tr_o to i64
  %p_trc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 65, i64 %tr_o64
  %ts1 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_trc, i32 2, i32 %upd)
  %ts1_nz = icmp ne i32 %ts1, 0
  %thv1 = select i1 %ts1_nz, i32 17, i32 0
  store i32 %thv1, ptr %f67_t, align 4
  br label %after_txtp

rd_tx_full7:
  %tf_o = mul i32 %tmin, 11
  %tf_o64 = zext i32 %tf_o to i64
  %p_tfc = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 66, i64 %tf_o64
  %ts7 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_tfc, i32 7, i32 %upd)
  %sz_c0 = add i32 %lw, %lh
  %sz_c1 = lshr i32 %sz_c0, 1
  %sz_c  = call i32 @min_i32(i32 %sz_c1, i32 2)
  %f81_tp = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_tpv = load i32, ptr %f81_tp, align 4
  %ym_tp0 = lshr i32 %f81_tpv, 16
  %ym_tp1 = and i32 %ym_tp0, 255
  %ym_ok  = icmp slt i32 %ym_tp1, 13
  %ym_tp  = select i1 %ym_ok, i32 %ym_tp1, i32 0
  %md_i0  = mul i32 %sz_c, 91
  %ym_wa  = call i32 @avm_wa_mode_remap(i32 %ym_tp, i32 %f81_tpv, i32 %lw, i32 %lh)
  %md_i1  = mul i32 %ym_wa, 7
  %md_i2  = add i32 %md_i0, %md_i1
  %md_i   = add i32 %md_i2, %ts7
  %md_i64 = zext i32 %md_i to i64
  %p_mdt  = getelementptr inbounds [273 x i8], ptr @avm_intra_md_txtp, i64 0, i64 %md_i64
  %mdt8   = load i8, ptr %p_mdt, align 1
  %mdt32  = zext i8 %mdt8 to i32
  store i32 %mdt32, ptr %f67_t, align 4
  br label %after_txtp

rd_inter_txtp:
  %f67_it = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  store i32 0, ptr %f67_it, align 4
  %em1 = sub i32 %eob, 1
  %eoby = ashr i32 %em1, %bwl_x
  %eoby_sh = shl i32 %eoby, %bwl_x
  %eobx = sub i32 %em1, %eoby_sh
  %diag = add i32 %eobx, %eoby
  %swh  = add i32 %sw, %sh
  %md_m2 = sub i32 %swh, 4
  %d_lt2 = icmp slt i32 %diag, 2
  %d_gt = icmp sgt i32 %diag, %md_m2
  %ec0 = select i1 %d_gt, i32 2, i32 0
  %eob_tx_ctx = select i1 %d_lt2, i32 1, i32 %ec0
  %is_long32 = icmp sge i32 %tctx, 3
  %use_l32_tx = and i1 %is_rect_tx, %is_long32
  br i1 %use_l32_tx, label %rd_inter_l32, label %rd_inter_chk_full

rd_inter_chk_full:
  %f64_it = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 64
  %rtx_it = load i32, ptr %f64_it, align 4
  %it_is0 = icmp eq i32 %rtx_it, 0
  %it_lt3 = icmp slt i32 %tctx, 3
  %use_full16 = and i1 %it_is0, %it_lt3
  br i1 %use_full16, label %rd_inter_full16, label %rd_inter_dct_idtx

rd_inter_full16:
  %f_setidx_b = icmp eq i32 %tmin, 2
  %f_setidx   = zext i1 %f_setidx_b to i32
  %ts_i0 = mul i32 %eob_tx_ctx, 3
  %ts_i1 = add i32 %ts_i0, %tmin
  %ts_o0 = mul i32 %ts_i1, 6
  %ts_o  = add i32 %ts_o0, 150
  %ts_64 = zext i32 %ts_o to i64
  %p_ts  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %ts_64
  %f_set = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ts, i32 2, i32 %upd)
  %f_s0  = icmp eq i32 %f_set, 0
  br i1 %f_s0, label %rd_if_set0, label %rd_if_set12
rd_if_set0:
  %s0_i0 = mul i32 %f_setidx, 3
  %s0_i1 = add i32 %s0_i0, %eob_tx_ctx
  %s0_o0 = mul i32 %s0_i1, 12
  %s0_o  = add i32 %s0_o0, 204
  %s0_64 = zext i32 %s0_o to i64
  %p_s0  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %s0_64
  %f_v0  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_s0, i32 8, i32 %upd)
  br label %rd_if_map
rd_if_set12:
  br i1 %f_setidx_b, label %rd_if_set2, label %rd_if_set1
rd_if_set1:
  %s1_o0 = mul i32 %eob_tx_ctx, 12
  %s1_o  = add i32 %s1_o0, 276
  %s1_64 = zext i32 %s1_o to i64
  %p_s1  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %s1_64
  %f_v10 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_s1, i32 8, i32 %upd)
  %f_v1  = add i32 %f_v10, 8
  br label %rd_if_map
rd_if_set2:
  %s2_o0 = mul i32 %eob_tx_ctx, 8
  %s2_o  = add i32 %s2_o0, 312
  %s2_64 = zext i32 %s2_o to i64
  %p_s2  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %s2_64
  %f_v20 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_s2, i32 4, i32 %upd)
  %f_v2  = add i32 %f_v20, 8
  br label %rd_if_map
rd_if_map:
  %f_idx = phi i32 [ %f_v0, %rd_if_set0 ], [ %f_v1, %rd_if_set1 ], [ %f_v2, %rd_if_set2 ]
  %fm_b0 = shl i32 %f_setidx, 4
  %fm_i  = add i32 %fm_b0, %f_idx
  %fm_64 = zext i32 %fm_i to i64
  %p_fhv = getelementptr inbounds [32 x i8], ptr @avm_inter_txtp_hv, i64 0, i64 %fm_64
  %fhv8  = load i8, ptr %p_fhv, align 1
  %fhv32 = zext i8 %fhv8 to i32
  store i32 %fhv32, ptr %f67_it, align 4
  %f_is_idtx_b = icmp eq i32 %fhv32, 51
  %f_is_idtx   = zext i1 %f_is_idtx_b to i32
  br label %after_txtp

rd_inter_l32:
  ; 32x{16,8,4}: read txtp_long32_dct[1] (offset 72) + txtp_inter_short_1d[ctx][tmin] (offset 78)
  ; 64x{16,8,4}: long_dct=1 (skip txtp_long32_dct[1]), read only txtp_inter_short_1d[ctx][tmin]
  %is_l64_t = icmp eq i32 %tctx, 4
  br i1 %is_l64_t, label %rd_inter_l32_s1d, label %rd_inter_l32_dct
rd_inter_l32_dct:
  %p_l32 = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 72
  %_l32_dct = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_l32, i32 2, i32 %upd)
  br label %rd_inter_l32_s1d
rd_inter_l32_s1d:
  %l32_dct = phi i32 [ 1, %rd_inter_l32 ], [ %_l32_dct, %rd_inter_l32_dct ]
  %s1d_c0 = mul i32 %eob_tx_ctx, 24
  %s1d_c1 = mul i32 %tmin, 8
  %s1d_c2 = add i32 %s1d_c0, %s1d_c1
  %s1d_o  = add i32 %s1d_c2, 78
  %s1d_64 = zext i32 %s1d_o to i64
  %p_s1d  = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %s1d_64
  %_s1d_v = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_s1d, i32 4, i32 %upd)
  %l32_wlh_b = icmp slt i32 %lw, %lh
  %l32_wlh   = zext i1 %l32_wlh_b to i32
  %l32_i0    = shl i32 %l32_dct, 3
  %l32_i1    = shl i32 %l32_wlh, 2
  %l32_i2    = or i32 %l32_i0, %l32_i1
  %l32_idx   = or i32 %l32_i2, %_s1d_v
  %l32_idx64 = zext i32 %l32_idx to i64
  %p_l32_hv  = getelementptr inbounds [16 x i8], ptr @avm_txtp_long_tbl, i64 0, i64 %l32_idx64
  %l32_hv8   = load i8, ptr %p_l32_hv, align 1
  %l32_hv    = zext i8 %l32_hv8 to i32
  store i32 %l32_hv, ptr %f67_it, align 4
  %l32_is_idtx_b = icmp eq i32 %l32_hv, 51
  %l32_is_idtx   = zext i1 %l32_is_idtx_b to i32
  br label %after_txtp

rd_inter_dct_idtx:
  %tc_o0 = mul i32 %eob_tx_ctx, 24
  %tc_o1 = mul i32 %tmin, 6
  %tc_off = add i32 %tc_o0, %tc_o1
  %tc_off64 = zext i32 %tc_off to i64
  %p_tc = getelementptr inbounds i16, ptr %inter_tx_cdf, i64 %tc_off64
  %tx_sym = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_tc, i32 2, i32 %upd)
  ; inv = [9(IDTX), 0(DCT_DCT)]: tx_sym == 0 -> IDTX!
  %is_idtx_b = icmp eq i32 %tx_sym, 0
  %is_idtx_v = zext i1 %is_idtx_b to i32
  br label %after_txtp

after_txtp:
  %is_idtx = phi i32 [ 0, %chk_intra_txtp_2 ], [ 0, %rd_intra_txtp ], [ 0, %rd_tx_red1 ], [ 0, %rd_tx_full7 ], [ %l32_is_idtx, %rd_inter_l32_s1d ], [ %f_is_idtx, %rd_if_map ], [ %is_idtx_v, %rd_inter_dct_idtx ], [ 1, %set_fsc_idtx ], [ %il_is_idtx, %rd_intra_l32_s1d ], [ %inh_idtx_i, %chk_inter_uv_txtp ]

  ; Normative AV2 STX (secondary transform) and CCTX syntax decoding
  %f88_s     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 88
  store i32 0, ptr %f88_s, align 4
  %f75_s     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %ite_s     = load i32, ptr %f75_s, align 4
  %f67_s     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  %f67_v     = load i32, ptr %f67_s, align 4
  %tx_cls    = lshr i32 %f67_v, 6
  %f67_lo    = and i32 %f67_v, 63
  %not_idtx  = icmp eq i32 %is_idtx, 0
  %is_dct0   = icmp eq i32 %f67_lo, 0
  %is_dct    = and i1 %is_dct0, %not_idtx
  %is_adst0  = icmp eq i32 %f67_lo, 17
  %is_adst   = and i1 %is_adst0, %not_idtx
  %is_intra_s = icmp eq i32 %is_int_f, 0
  %eob_0     = sub i32 %eob, 1
  %is_pl0_s  = icmp eq i32 %plane, 0
  %ist_bit   = select i1 %is_intra_s, i32 16, i32 32
  %ist_m     = and i32 %ite_s, %ist_bit
  %ist_en    = icmp ne i32 %ist_m, 0
  %chk_stx_e = and i1 %is_pl0_s, %ist_en
  br i1 %chk_stx_e, label %chk_stx_kind, label %chk_cctx
chk_stx_kind:
  br i1 %is_intra_s, label %chk_stx_intra, label %chk_stx_inter
chk_stx_intra:
  %f81_s     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_sv    = load i32, ptr %f81_s, align 4
  %ym_s0     = lshr i32 %f81_sv, 16
  %ym_s      = and i32 %ym_s0, 255
  %si_c0     = icmp sge i32 %eob_0, 1
  %si_c1     = icmp ne i32 %ym_s, 12
  %si_c2     = or i1 %is_dct, %is_adst
  %si_8x8    = icmp eq i32 %tx_idx, 1
  %si_8dct   = and i1 %si_8x8, %is_dct
  %si_ge8    = icmp sge i32 %tmin, 1
  %si_l1     = select i1 %is_dct, i32 32, i32 20
  %si_l2     = select i1 %si_ge8, i32 %si_l1, i32 8
  %si_lim    = select i1 %si_8dct, i32 20, i32 %si_l2
  %si_c3     = icmp slt i32 %eob_0, %si_lim
  %si_a0     = and i1 %si_c0, %si_c1
  %si_a1     = and i1 %si_c2, %si_c3
  %si_go     = and i1 %si_a0, %si_a1
  br i1 %si_go, label %rd_stx, label %after_stx_cctx
chk_stx_inter:
  %sn_c0     = icmp sge i32 %tmin, 2
  %sn_c1     = icmp sge i32 %eob_0, 3
  %sn_c2     = icmp slt i32 %eob_0, 32
  %sn_a0     = and i1 %sn_c0, %is_dct
  %sn_a1     = and i1 %sn_c1, %sn_c2
  %sn_go     = and i1 %sn_a0, %sn_a1
  br i1 %sn_go, label %rd_stx, label %after_stx_cctx
rd_stx:
  %stx_r0    = mul i32 %is_int_f, 5
  %stx_r1    = add i32 %stx_r0, %tmin
  %stx_o     = shl i32 %stx_r1, 3
  %stx_o64   = zext i32 %stx_o to i64
  %p_stx     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 84, i64 %stx_o64
  %stx_t     = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_stx, i32 4, i32 %upd)
  %stx_nz    = icmp ne i32 %stx_t, 0
  %stx_gs    = and i1 %stx_nz, %is_intra_s
  br i1 %stx_gs, label %rd_stx_set, label %st_stx_only
st_stx_only:
  store i32 %stx_t, ptr %f88_s, align 4
  br label %after_stx_cctx
rd_stx_set:
  %f81_ss    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_ssv   = load i32, ptr %f81_ss, align 4
  %ym_ss0    = lshr i32 %f81_ssv, 16
  %ym_ss1    = and i32 %ym_ss0, 255
  %ym_ss_wa = call i32 @avm_wa_mode_remap(i32 %ym_ss1, i32 %f81_ssv, i32 %lw, i32 %lh)
  %ym_ss     = call i32 @min_i32(i32 %ym_ss_wa, i32 11)
  %ss_ge8    = icmp sge i32 %tmin, 1
  %ss_adst   = and i1 %ss_ge8, %is_adst
  br i1 %ss_adst, label %rd_stx_sadst, label %rd_stx_sgen
rd_stx_sadst:
  %p_ssa     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 86, i64 0
  %stx_sa    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ssa, i32 4, i32 %upd)
  %ssa_m0    = shl i32 %ym_ss, 2
  %ssa_mi    = add i32 %ssa_m0, %stx_sa
  %ssa_mi64  = zext i32 %ssa_mi to i64
  %p_msaa    = getelementptr inbounds [48 x i8], ptr @avm_inv_stx_map_adst, i64 0, i64 %ssa_mi64
  %stx_sa8   = load i8, ptr %p_msaa, align 1
  %stx_sam   = zext i8 %stx_sa8 to i32
  br label %st_stx_set
rd_stx_sgen:
  %p_ssg     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 85, i64 0
  %stx_sg    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ssg, i32 7, i32 %upd)
  %ssg_m0    = mul i32 %ym_ss, 7
  %ssg_mi    = add i32 %ssg_m0, %stx_sg
  %ssg_mi64  = zext i32 %ssg_mi to i64
  %p_msag    = getelementptr inbounds [84 x i8], ptr @avm_inv_stx_map, i64 0, i64 %ssg_mi64
  %stx_sg8   = load i8, ptr %p_msag, align 1
  %stx_sgm   = zext i8 %stx_sg8 to i32
  br label %st_stx_set
st_stx_set:
  %stx_set0  = phi i32 [ %stx_sam, %rd_stx_sadst ], [ %stx_sgm, %rd_stx_sgen ]
  %stx_add7  = select i1 %is_adst, i32 7, i32 0
  %stx_setv  = add i32 %stx_set0, %stx_add7
  %stx_sh    = shl i32 %stx_setv, 2
  %stx_pk    = or i32 %stx_t, %stx_sh
  store i32 %stx_pk, ptr %f88_s, align 4
  br label %after_stx_cctx
chk_cctx:
  %cc_pl1    = icmp eq i32 %plane, 1
  %cc_bit    = and i32 %ite_s, 64
  %cc_en     = icmp ne i32 %cc_bit, 0
  %cc_nll    = icmp sgt i32 %qstep_y, 4
  %cc_ieob   = icmp sge i32 %eob, 2
  %cc_eob    = select i1 %is_intra_s, i1 %cc_ieob, i1 true
  %cc_a0     = and i1 %cc_pl1, %cc_en
  %cc_a1     = and i1 %cc_nll, %cc_eob
  %do_cctx   = and i1 %cc_a0, %cc_a1
  br i1 %do_cctx, label %rd_cctx, label %after_stx_cctx
rd_cctx:
  %p_cctx    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 87, i64 0
  %cctx_v    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cctx, i32 7, i32 %upd)
  store i32 %cctx_v, ptr %f88_s, align 4
  br label %after_stx_cctx
after_stx_cctx:
  %stx_chk_v = load i32, ptr %f88_s, align 4
  %stx_v_nz  = icmp ne i32 %stx_chk_v, 0
  %has_stx   = and i1 %chk_stx_e, %stx_v_nz
  %is_2d    = icmp eq i32 %tx_cls, 0
  %tcq_bit  = and i32 %ite_s, 128
  %tcq_b_nz = icmp ne i32 %tcq_bit, 0
  %tcq_nll  = icmp sgt i32 %qstep_y, 4
  %tcq_e0   = and i1 %is_pl0_s, %not_idtx
  %tcq_e1   = and i1 %tcq_b_nz, %tcq_nll
  %tcq_e2   = and i1 %tcq_e0, %tcq_e1
  %tcq_en_b = and i1 %tcq_e2, %is_2d
  %tcq_en   = zext i1 %tcq_en_b to i32
  %tcq_init = shl i32 %tcq_en, 31

  %not_2d   = icmp ne i32 %tx_cls, 0
  %do_hv    = and i1 %not_2d, true
  br i1 %do_hv, label %hv_init, label %chk_2d_scan

chk_2d_scan:
  ; Select scan table pointer (square vs 2:1/1:2 rect)
  br i1 %is_rect_tx, label %sel_rect_scan, label %sel_sq_scan

sel_sq_scan:
  %s_is4  = icmp eq i32 %tctx, 0
  %s_is8  = icmp eq i32 %tctx, 1
  %s_is16 = icmp eq i32 %tctx, 2
  %sc1 = select i1 %s_is4,  ptr @avm_v15_scan_4x4,   ptr @avm_v15_scan_32x32
  %sc2 = select i1 %s_is8,  ptr @avm_v15_scan_8x8,   ptr %sc1
  %scan_sq = select i1 %s_is16, ptr @avm_v15_scan_16x16, ptr %sc2
  br label %scan_ready

sel_rect_scan:
  %sl_gt   = icmp sgt i32 %slw, %slh
  %sl_max  = select i1 %sl_gt, i32 %slw, i32 %slh
  %sl_min  = select i1 %sl_gt, i32 %slh, i32 %slw
  %rs_diff = sub i32 %sl_max, %sl_min
  %rs_is0  = icmp eq i32 %rs_diff, 0
  %rs_is14 = icmp eq i32 %rs_diff, 2
  %rs_is18 = icmp eq i32 %rs_diff, 3
  %rs_c1 = icmp eq i32 %sl_max, 1
  %rs_c2 = icmp eq i32 %sl_max, 2
  %rs_1  = select i1 %sl_gt, ptr @avm_v15_scan_8x4,   ptr @avm_v15_scan_4x8
  %rs_2  = select i1 %sl_gt, ptr @avm_v15_scan_16x8,  ptr @avm_v15_scan_8x16
  %rs_3  = select i1 %sl_gt, ptr @avm_v15_scan_32x16, ptr @avm_v15_scan_16x32
  %rs_b  = select i1 %rs_c2, ptr %rs_2, ptr %rs_3
  %rs_12 = select i1 %rs_c1, ptr %rs_1, ptr %rs_b
  %r4_2  = select i1 %sl_gt, ptr @avm_v15_scan_16x4, ptr @avm_v15_scan_4x16
  %r4_3  = select i1 %sl_gt, ptr @avm_v15_scan_32x8, ptr @avm_v15_scan_8x32
  %r4_14 = select i1 %rs_c2, ptr %r4_2, ptr %r4_3
  %r8_18 = select i1 %sl_gt, ptr @avm_v15_scan_32x4, ptr @avm_v15_scan_4x32
  %sc_r0 = select i1 %rs_is14, ptr %r4_14, ptr %rs_12
  %sc_r1 = select i1 %rs_is18, ptr %r8_18, ptr %sc_r0
  %scan_rc = select i1 %rs_is0, ptr @avm_v15_scan_32x32_col, ptr %sc_r1
  br label %scan_ready

scan_ready:
  %scan = phi ptr [ %scan_sq, %sel_sq_scan ], [ %scan_rc, %sel_rect_scan ]
  %is_pl0_sr = icmp eq i32 %plane, 0
  %is_idtx_sr = icmp ne i32 %is_idtx, 0
  %ib_int_b = icmp ne i32 %is_int_f, 0
  %ib_fsc_or = or i1 %ib_int_b, %fsc_blk_b
  %ib_0 = and i1 %is_pl0_sr, %is_idtx_sr
  %ib_1 = and i1 %ib_0, %fsc_en_b
  %do_idtx_bob = and i1 %ib_1, %ib_fsc_or
  br i1 %do_idtx_bob, label %idtx_bob_init, label %norm_2d_lvl

idtx_bob_init:
  %ib_stride = add i32 %sh, 1
  %ib_rows   = add i32 %sw, 1
  %ib_lsz    = mul nuw nsw i32 %ib_rows, %ib_stride
  %ib_lsz64  = zext i32 %ib_lsz to i64
  call void @llvm.memset.p0.i64(ptr align 16 %levels, i8 0, i64 %ib_lsz64, i1 false)
  %ib_szctx  = call i32 @min_i32(i32 %td_ctx, i32 2)
  %ib_sz     = sub i32 %w2, 1
  %ib_bob    = sub i32 %ib_sz, %eob_0
  %ib_mask   = sub i32 %sh, 1
  %ib_t2     = shl i32 2, %tx2dsz
  %ib_t4     = shl i32 4, %tx2dsz
  %ib_bc0    = icmp sgt i32 %ib_bob, %ib_t2
  %ib_bc1    = icmp sgt i32 %ib_bob, %ib_t4
  %ib_bi0    = zext i1 %ib_bc0 to i32
  %ib_bi1    = zext i1 %ib_bc1 to i32
  %ib_bctx   = add i32 %ib_bi0, %ib_bi1
  %ib_bb0    = mul i32 %ib_szctx, 21
  %ib_bb1    = mul i32 %ib_bctx, 7
  %ib_bbo    = add i32 %ib_bb0, %ib_bb1
  %ib_bbo64  = zext i32 %ib_bbo to i64
  %p_ib_bob  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 92, i64 %ib_bbo64
  %ib_bt0    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ib_bob, i32 3, i32 %upd)
  %ib_bt1    = add i32 %ib_bt0, 1
  %ib_br_b   = icmp eq i32 %ib_bt1, 3
  %ib_hro0   = mul i32 %ib_szctx, 56
  %ib_hro064 = zext i32 %ib_hro0 to i64
  br i1 %ib_br_b, label %idtx_bob_br, label %idtx_bob_st

idtx_bob_br:
  %p_ib_bbr  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 93, i64 %ib_hro064
  %ib_bbr    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ib_bbr, i32 4, i32 %upd)
  %ib_bt2    = add i32 3, %ib_bbr
  br label %idtx_bob_st

idtx_bob_st:
  %ib_bt_f   = phi i32 [ %ib_bt1, %idtx_bob_init ], [ %ib_bt2, %idtx_bob_br ]
  %ib_bob64  = sext i32 %ib_bob to i64
  %p_ib_brc  = getelementptr inbounds i16, ptr %scan, i64 %ib_bob64
  %ib_brc16  = load i16, ptr %p_ib_brc, align 2
  %ib_brc    = zext i16 %ib_brc16 to i32
  %ib_bx     = lshr i32 %ib_brc, %bwl
  %ib_by     = and i32 %ib_brc, %ib_mask
  %ib_bx1    = add i32 %ib_bx, 1
  %ib_by1    = add i32 %ib_by, 1
  %ib_bidx0  = mul i32 %ib_bx1, %ib_stride
  %ib_bidx   = add i32 %ib_bidx0, %ib_by1
  %ib_bidx64 = zext i32 %ib_bidx to i64
  %p_ib_blvl = getelementptr inbounds i8, ptr %levels, i64 %ib_bidx64
  %ib_bt8    = trunc i32 %ib_bt_f to i8
  store i8 %ib_bt8, ptr %p_ib_blvl, align 1
  %ib_i0     = add i32 %ib_bob, 1
  br label %idtx_tok_loop

idtx_tok_loop:
  %ib_ti     = phi i32 [ %ib_i0, %idtx_bob_st ], [ %ib_ti_n, %idtx_tok_st ]
  %ib_tdone  = icmp sgt i32 %ib_ti, %ib_sz
  br i1 %ib_tdone, label %idtx_sign_init, label %idtx_tok_body

idtx_tok_body:
  %ib_ti64   = sext i32 %ib_ti to i64
  %p_ib_trc  = getelementptr inbounds i16, ptr %scan, i64 %ib_ti64
  %ib_trc16  = load i16, ptr %p_ib_trc, align 2
  %ib_trc    = zext i16 %ib_trc16 to i32
  %ib_tx     = lshr i32 %ib_trc, %bwl
  %ib_ty     = and i32 %ib_trc, %ib_mask
  %ib_tx1    = add i32 %ib_tx, 1
  %ib_ty1    = add i32 %ib_ty, 1
  %ib_tidx0  = mul i32 %ib_tx1, %ib_stride
  %ib_tidx   = add i32 %ib_tidx0, %ib_ty1
  %ib_u_idx  = sub i32 %ib_tidx, 1
  %ib_l_idx  = sub i32 %ib_tidx, %ib_stride
  %ib_u_64   = zext i32 %ib_u_idx to i64
  %ib_l_64   = zext i32 %ib_l_idx to i64
  %p_ib_u    = getelementptr inbounds i8, ptr %levels, i64 %ib_u_64
  %p_ib_l    = getelementptr inbounds i8, ptr %levels, i64 %ib_l_64
  %ib_u8     = load i8, ptr %p_ib_u, align 1
  %ib_l8     = load i8, ptr %p_ib_l, align 1
  %ib_u32    = zext i8 %ib_u8 to i32
  %ib_l32    = zext i8 %ib_l8 to i32
  %ib_ulo    = call i32 @min_i32(i32 %ib_u32, i32 3)
  %ib_llo    = call i32 @min_i32(i32 %ib_l32, i32 3)
  %ib_loctx  = add i32 %ib_ulo, %ib_llo
  %ib_uhi    = call i32 @min_i32(i32 %ib_u32, i32 5)
  %ib_lhi    = call i32 @min_i32(i32 %ib_l32, i32 5)
  %ib_hisum  = add i32 %ib_uhi, %ib_lhi
  %ib_hrctx  = call i32 @min_i32(i32 %ib_hisum, i32 6)
  %ib_loo    = mul i32 %ib_loctx, 8
  %ib_lo_tot = add i32 %ib_hro0, %ib_loo
  %ib_lo64   = zext i32 %ib_lo_tot to i64
  %p_ib_lo   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 94, i64 %ib_lo64
  %ib_tok0   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ib_lo, i32 4, i32 %upd)
  %ib_tbr_b  = icmp eq i32 %ib_tok0, 3
  br i1 %ib_tbr_b, label %idtx_tok_br, label %idtx_tok_st

idtx_tok_br:
  %ib_hro    = mul i32 %ib_hrctx, 8
  %ib_hr_tot = add i32 %ib_hro0, %ib_hro
  %ib_hr64   = zext i32 %ib_hr_tot to i64
  %p_ib_hr   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 93, i64 %ib_hr64
  %ib_tbr    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ib_hr, i32 4, i32 %upd)
  %ib_tok1   = add i32 3, %ib_tbr
  br label %idtx_tok_st

idtx_tok_st:
  %ib_tok_f  = phi i32 [ %ib_tok0, %idtx_tok_body ], [ %ib_tok1, %idtx_tok_br ]
  %ib_tidx64 = zext i32 %ib_tidx to i64
  %p_ib_tlvl = getelementptr inbounds i8, ptr %levels, i64 %ib_tidx64
  %ib_tok8   = trunc i32 %ib_tok_f to i8
  store i8 %ib_tok8, ptr %p_ib_tlvl, align 1
  %ib_ti_n   = add nuw nsw i32 %ib_ti, 1
  br label %idtx_tok_loop

idtx_sign_init:
  %ib_sg_b0  = mul i32 %ib_szctx, 54
  %ib_dq_sh0 = sub i32 %td_ctx, 2
  %ib_dq_sh1 = call i32 @llvm.smax.i32(i32 %ib_dq_sh0, i32 0)
  %ib_dq_sh  = add i32 %ib_dq_sh1, 3
  br label %idtx_sign_loop

idtx_sign_loop:
  %ib_si     = phi i32 [ %ib_bob, %idtx_sign_init ], [ %ib_si_n, %idtx_sign_latch ]
  %ib_hr_avg = phi i32 [ 0, %idtx_sign_init ], [ %ib_hr_avg_n, %idtx_sign_latch ]
  %ib_cul    = phi i32 [ 0, %idtx_sign_init ], [ %ib_cul_n, %idtx_sign_latch ]
  %ib_dc     = phi i32 [ 0, %idtx_sign_init ], [ %ib_dc_n, %idtx_sign_latch ]
  %ib_sdone  = icmp sgt i32 %ib_si, %ib_sz
  br i1 %ib_sdone, label %upd_ent_init, label %idtx_sign_body

idtx_sign_body:
  %ib_si64   = sext i32 %ib_si to i64
  %p_ib_src  = getelementptr inbounds i16, ptr %scan, i64 %ib_si64
  %ib_src16  = load i16, ptr %p_ib_src, align 2
  %ib_src    = zext i16 %ib_src16 to i32
  %ib_sx     = lshr i32 %ib_src, %bwl
  %ib_sy     = and i32 %ib_src, %ib_mask
  %ib_sx1    = add i32 %ib_sx, 1
  %ib_sy1    = add i32 %ib_sy, 1
  %ib_sidx0  = mul i32 %ib_sx1, %ib_stride
  %ib_sidx   = add i32 %ib_sidx0, %ib_sy1
  %ib_sidx64 = zext i32 %ib_sidx to i64
  %p_ib_slvl = getelementptr inbounds i8, ptr %levels, i64 %ib_sidx64
  %ib_stok8  = load i8, ptr %p_ib_slvl, align 1
  %ib_stok   = zext i8 %ib_stok8 to i32
  %ib_snz    = icmp ne i32 %ib_stok, 0
  br i1 %ib_snz, label %idtx_sign_nz, label %idtx_sign_latch

idtx_sign_nz:
  %ib_su_i   = sub i32 %ib_sidx, 1
  %ib_sl_i   = sub i32 %ib_sidx, %ib_stride
  %ib_sd_i   = sub i32 %ib_sl_i, 1
  %ib_su_64  = zext i32 %ib_su_i to i64
  %ib_sl_64  = zext i32 %ib_sl_i to i64
  %ib_sd_64  = zext i32 %ib_sd_i to i64
  %p_ib_su   = getelementptr inbounds i8, ptr %levels, i64 %ib_su_64
  %p_ib_sl   = getelementptr inbounds i8, ptr %levels, i64 %ib_sl_64
  %p_ib_sd   = getelementptr inbounds i8, ptr %levels, i64 %ib_sd_64
  %ib_su8    = load i8, ptr %p_ib_su, align 1
  %ib_sl8    = load i8, ptr %p_ib_sl, align 1
  %ib_sd8    = load i8, ptr %p_ib_sd, align 1
  %ib_su32   = sext i8 %ib_su8 to i32
  %ib_sl32   = sext i8 %ib_sl8 to i32
  %ib_sd32   = sext i8 %ib_sd8 to i32
  %ib_sum0   = add i32 %ib_su32, %ib_sl32
  %ib_sum    = add i32 %ib_sum0, %ib_sd32
  %ib_gt3    = icmp sgt i32 %ib_stok, 3
  %ib_soff   = select i1 %ib_gt3, i32 2, i32 0
  %ib_sm3    = icmp eq i32 %ib_sum, -3
  %ib_sneg   = icmp slt i32 %ib_sum, 0
  %ib_szero  = icmp eq i32 %ib_sum, 0
  %ib_slt3   = icmp slt i32 %ib_sum, 3
  %ib_sc_p5  = add i32 %ib_soff, 5
  %ib_sc_p1  = add i32 %ib_soff, 1
  %ib_sc_p2  = add i32 %ib_soff, 2
  %ib_sc_p6  = add i32 %ib_soff, 6
  %ib_sc_a   = select i1 %ib_slt3, i32 %ib_sc_p1, i32 %ib_sc_p5
  %ib_sc_b   = select i1 %ib_szero, i32 0, i32 %ib_sc_a
  %ib_sc_c   = select i1 %ib_sneg, i32 %ib_sc_p2, i32 %ib_sc_b
  %ib_sctx   = select i1 %ib_sm3, i32 %ib_sc_p6, i32 %ib_sc_c
  %ib_sgo0   = mul i32 %ib_sctx, 6
  %ib_sgo    = add i32 %ib_sg_b0, %ib_sgo0
  %ib_sgo64  = zext i32 %ib_sgo to i64
  %p_ib_sg   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 95, i64 %ib_sgo64
  %ib_sgn    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ib_sg, i32 2, i32 %upd)
  %ib_sgn2   = shl i32 %ib_sgn, 1
  %ib_sl_sv  = sub i32 1, %ib_sgn2
  %ib_sl_sv8 = trunc i32 %ib_sl_sv to i8
  store i8 %ib_sl_sv8, ptr %p_ib_slvl, align 1
  %ib_is_i0  = icmp eq i32 %ib_si, 0
  %ib_sgn_nz = icmp ne i32 %ib_sgn, 0
  %ib_dc_v0  = select i1 %ib_sgn_nz, i32 -1, i32 1
  %ib_dc_up  = select i1 %ib_is_i0, i32 %ib_dc_v0, i32 %ib_dc
  %ib_ge6    = icmp sge i32 %ib_stok, 6
  br i1 %ib_ge6, label %idtx_sign_hr, label %idtx_sign_deq

idtx_sign_hr:
  %ib_hr     = call i32 @read_adaptive_hr(ptr %m, i32 %ib_hr_avg)
  %ib_tf0    = add i32 %ib_stok, %ib_hr
  %ib_tf1    = and i32 %ib_tf0, 1048575
  %ib_ha0    = add i32 %ib_hr_avg, %ib_hr
  %ib_ha1    = ashr i32 %ib_ha0, 1
  br label %idtx_sign_deq

idtx_sign_deq:
  %ib_tok_fin = phi i32 [ %ib_stok, %idtx_sign_nz ], [ %ib_tf1, %idtx_sign_hr ]
  %ib_ha_fin  = phi i32 [ %ib_hr_avg, %idtx_sign_nz ], [ %ib_ha1, %idtx_sign_hr ]
  %ib_dq0    = mul i32 %ib_tok_fin, %qstep_y
  %ib_dq1    = and i32 %ib_dq0, 16777215
  %ib_dq2    = add i32 %ib_dq1, 4
  %ib_dq3    = lshr i32 %ib_dq2, %ib_dq_sh
  %ib_cmax   = add i32 2047, %ib_sgn
  %ib_dq4    = call i32 @min_i32(i32 %ib_dq3, i32 %ib_cmax)
  %ib_dqn    = sub i32 0, %ib_dq4
  %ib_dqf    = select i1 %ib_sgn_nz, i32 %ib_dqn, i32 %ib_dq4
  %ib_src64  = zext i32 %ib_src to i64
  %p_ib_dq   = getelementptr inbounds i32, ptr %dqcoeff, i64 %ib_src64
  store i32 %ib_dqf, ptr %p_ib_dq, align 4
  %ib_cul_up = add i32 %ib_cul, %ib_tok_fin
  br label %idtx_sign_latch

idtx_sign_latch:
  %ib_hr_avg_n = phi i32 [ %ib_hr_avg, %idtx_sign_body ], [ %ib_ha_fin, %idtx_sign_deq ]
  %ib_cul_n    = phi i32 [ %ib_cul, %idtx_sign_body ], [ %ib_cul_up, %idtx_sign_deq ]
  %ib_dc_n     = phi i32 [ %ib_dc, %idtx_sign_body ], [ %ib_dc_up, %idtx_sign_deq ]
  %ib_si_n     = add nuw nsw i32 %ib_si, 1
  br label %idtx_sign_loop

norm_2d_lvl:

  ; Padded levels array: stride = sh + 4, height = sw + 4 (<= 36*36 = 1296 <= 1600), skip when eob == 1!
  %lstride = add i32 %sh, 4
  %lrows   = add i32 %sw, 4
  %eob_gt1 = icmp sgt i32 %eob, 1
  br i1 %eob_gt1, label %clr_lvl, label %after_clr_lvl
clr_lvl:
  %lvl_sz = mul nuw nsw i32 %lrows, %lstride
  %lvl_sz64 = zext i32 %lvl_sz to i64
  call void @llvm.memset.p0.i64(ptr align 16 %levels, i8 0, i64 %lvl_sz64, i1 false)
  br label %after_clr_lvl
after_clr_lvl:

  ; Decode EOB coefficient (c = eob - 1)
  %cm1 = sub i32 %eob, 1
  %cm1_64 = sext i32 %cm1 to i64
  %p_epos = getelementptr inbounds i16, ptr %scan, i64 %cm1_64
  %epos16 = load i16, ptr %p_epos, align 2
  %epos = zext i16 %epos16 to i32
  %erow = lshr i32 %epos, %bwl
  %emk = shl i32 %erow, %bwl
  %ecol = sub i32 %epos, %emk
  %erc = add i32 %erow, %ecol
  %elim_th = select i1 %is_uv, i32 1, i32 10
  %e_is_lf = icmp slt i32 %cm1, %elim_th

  ; coeff_ctx = get_lower_levels_ctx_eob(bwl, w_eff, cm1)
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
  %eul_o = mul i32 %eob_ctx, 9
  %eul_o64 = sext i32 %eul_o to i64
  %peul = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 24, i64 %eul_o64
  %el_uv0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %peul, i32 5, i32 %upd)
  %el_uv1 = add i32 %el_uv0, 1
  br label %eob_store
eob_uv_hf:
  %euh_o = mul i32 %eob_ctx, 7
  %euh_o64 = sext i32 %euh_o to i64
  %peuh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 26, i64 %euh_o64
  %eh_uv0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %peuh, i32 3, i32 %upd)
  %eh_uv1 = add i32 %eh_uv0, 1
  %eh_br = icmp sgt i32 %eh_uv1, 2
  br i1 %eh_br, label %eob_uv_br, label %eob_store
eob_uv_br:
  %pbr_u0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 27, i64 0
  %k_eu = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pbr_u0, i32 4, i32 %upd)
  %eh_uv2 = add i32 %eh_uv1, %k_eu
  br label %eob_store

eob_y:
  br i1 %e_is_lf, label %eob_y_lf, label %eob_y_hf
eob_y_lf:
  ; base_lf_eob[td_ctx][eob_ctx] (stride [4][9] = 36)
  %eyl_t = mul i32 %td_ctx, 36
  %eyl_c = mul i32 %eob_ctx, 9
  %eyl_o = add i32 %eyl_t, %eyl_c
  %eyl_o64 = sext i32 %eyl_o to i64
  %peyl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 18, i64 %eyl_o64
  %el_y0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %peyl, i32 5, i32 %upd)
  %el_y1 = add i32 %el_y0, 1
  %ey_lbr = icmp sgt i32 %el_y1, 4
  br i1 %ey_lbr, label %eob_y_lf_br, label %eob_store
eob_y_lf_br:
  ; br_lf[0] (eob lf br_ctx = (epos == 0) ? 0 : 7? Wait: get_lf_br_ctx_eob: epos==0 ? 0 : 7)
  %ebr_c = select i1 %e_c0, i32 0, i32 7
  %ebr_o = mul i32 %ebr_c, 8
  %ebr_o64 = sext i32 %ebr_o to i64
  %pbr_yl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 21, i64 %ebr_o64
  %k_eyl = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pbr_yl, i32 4, i32 %upd)
  %el_y2 = add i32 %el_y1, %k_eyl
  br label %eob_store
eob_y_hf:
  ; base_eob[td_ctx][eob_ctx] (stride [4][7] = 28)
  %eyh_t = mul i32 %td_ctx, 28
  %eyh_c = mul i32 %eob_ctx, 7
  %eyh_o = add i32 %eyh_t, %eyh_c
  %eyh_o64 = sext i32 %eyh_o to i64
  %peyh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 20, i64 %eyh_o64
  %eh_y0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %peyh, i32 3, i32 %upd)
  %eh_y1 = add i32 %eh_y0, 1
  %ey_hbr = icmp sgt i32 %eh_y1, 2
  br i1 %ey_hbr, label %eob_y_hf_br, label %eob_store
eob_y_hf_br:
  %pbr_yh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 22, i64 0
  %k_eyh = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pbr_yh, i32 4, i32 %upd)
  %eh_y2 = add i32 %eh_y1, %k_eyh
  br label %eob_store

eob_store:
  %eob_lvl = phi i32 [ %el_uv1, %eob_uv_lf ], [ %eh_uv1, %eob_uv_hf ], [ %eh_uv2, %eob_uv_br ],
                     [ %el_y1,  %eob_y_lf  ], [ %el_y2,  %eob_y_lf_br ],
                     [ %eh_y1,  %eob_y_hf  ], [ %eh_y2,  %eob_y_hf_br ]
  %el_p0 = mul i32 %erow, %lstride
  %el_p  = add i32 %el_p0, %ecol
  %el_p64 = sext i32 %el_p to i64
  %pel_ptr = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %el_p64
  %eob_lvl8 = trunc i32 %eob_lvl to i8
  store i8 %eob_lvl8, ptr %pel_ptr, align 1
  ; Record EOB coefficient in compact nz_list[0]: pos | (lvl<<16) | (is_lf<<24) | (is_dc<<25)
  %e_lvl_s = shl i32 %eob_lvl, 16
  %e_lf_i = zext i1 %e_is_lf to i32
  %e_lf_s = shl i32 %e_lf_i, 24
  %e_dc_i = zext i1 %e_c0 to i32
  %e_dc_s = shl i32 %e_dc_i, 25
  %e_dq_pos = select i1 %has_stx, i32 %cm1, i32 %epos
  %e_pk0 = or i32 %e_dq_pos, %e_lvl_s
  %e_pk1 = or i32 %e_pk0, %e_lf_s
  %e_pk  = or i32 %e_pk1, %e_dc_s
  store i32 %e_pk, ptr %nz_list, align 4

  ; Reverse scan loop for c = eob - 2 down to 0 (specialized for Y vs UV, deferred bm3, zero-skip!)
  %c_start = sub i32 %cm1, 1
  %has_rev = icmp sge i32 %c_start, 0
  br i1 %has_rev, label %rev_dispatch, label %sign_init

rev_dispatch:
  br i1 %is_uv, label %rev_uv_init, label %rev_y_init

; === Specialized Luma Reverse Scan Loop (hoisted CDF base ptrs, deferred bm3, zero-skip) ===
rev_y_init:
  %tcq_st0 = call i32 @avm_tcq_next_state(i32 %tcq_init, i32 %eob_lvl)
  %ylt_h = mul i32 %td_ctx, 660
  %ylt_h64 = sext i32 %ylt_h to i64
  %pylf_base = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 17, i64 %ylt_h64
  %yht_h = mul i32 %td_ctx, 320
  %yht_h64 = sext i32 %yht_h to i64
  %pyhf_base = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 19, i64 %yht_h64
  br label %rev_y_loop

rev_y_loop:
  %ryc = phi i32 [ %c_start, %rev_y_init ], [ %ryc_n, %rev_y_next ]
  %nz_y = phi i32 [ 1, %rev_y_init ], [ %nz_y_n, %rev_y_next ]
  %tcq_st = phi i32 [ %tcq_st0, %rev_y_init ], [ %tcq_st_n, %rev_y_next ]
  %ry_done = icmp slt i32 %ryc, 0
  br i1 %ry_done, label %sign_init, label %rev_y_body

rev_y_body:
  %tcq_bm = and i32 %tcq_st, 2
  %tcq_b  = lshr i32 %tcq_bm, 1
  %ryc64 = zext i32 %ryc to i64
  %prypos = getelementptr inbounds i16, ptr %scan, i64 %ryc64
  %rypos16 = load i16, ptr %prypos, align 2
  %rypos = zext i16 %rypos16 to i32
  %ryrow = lshr i32 %rypos, %bwl
  %rymk  = shl i32 %ryrow, %bwl
  %rycol = sub i32 %rypos, %rymk
  %ryrc  = add i32 %ryrow, %rycol
  %ry_is_lf = icmp slt i32 %ryc, 10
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
  ; Luma HF (85%+ of coeffs): branchless 3-load neighbor sum, NO bm3 unless lvl > 2!
  %h01 = call i32 @min_i32(i32 %yv01, i32 3)
  %h10 = call i32 @min_i32(i32 %yv10, i32 3)
  %h11 = call i32 @min_i32(i32 %yv11, i32 3)
  %h02 = call i32 @min_i32(i32 %yv02, i32 3)
  %h20 = call i32 @min_i32(i32 %yv20, i32 3)
  %hm0 = add i32 %h01, %h10
  %hm1 = add i32 %hm0, %h11
  %hm2 = add i32 %hm1, %h02
  %hm3 = add i32 %hm2, %h20
  %hm4 = add i32 %hm3, 1
  %hm5 = lshr i32 %hm4, 1
  %yh_b = call i32 @min_i32(i32 %hm5, i32 4)
  %rc_lt6 = icmp slt i32 %ryrc, 6
  %rc_lt8 = icmp slt i32 %ryrc, 8
  %yh_o1 = select i1 %rc_lt8, i32 5, i32 10
  %yh_o  = select i1 %rc_lt6, i32 0, i32 %yh_o1
  %yctx_hf = add i32 %yh_b, %yh_o
  %yhc = shl i32 %yctx_hf, 4
  %yhc_tb = shl i32 %tcq_b, 3
  %yhc_t  = or i32 %yhc, %yhc_tb
  %yhc64 = zext i32 %yhc_t to i64
  %pyhf = getelementptr inbounds i16, ptr %pyhf_base, i64 %yhc64
  %lvl_yhf0 = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %pyhf, i32 %upd)
  %yhf_z = icmp eq i32 %lvl_yhf0, 0
  br i1 %yhf_z, label %rev_y_next, label %rev_y_hf_nz

rev_y_hf_nz:
  %yhf_br = icmp sgt i32 %lvl_yhf0, 2
  br i1 %yhf_br, label %rev_y_hf_br, label %rev_y_store_nz

rev_y_hf_br:
  %hb01 = call i32 @min_i32(i32 %yv01, i32 5)
  %hb10 = call i32 @min_i32(i32 %yv10, i32 5)
  %hb11 = call i32 @min_i32(i32 %yv11, i32 5)
  %hbm0 = add i32 %hb01, %hb10
  %hbm1 = add i32 %hbm0, %hb11
  %hbm2 = add i32 %hbm1, 1
  %hbm3 = lshr i32 %hbm2, 1
  %ybr_hc = call i32 @min_i32(i32 %hbm3, i32 6)
  %ybr_hi = shl i32 %ybr_hc, 3
  %ybr_hi64 = zext i32 %ybr_hi to i64
  %pybrh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 22, i64 %ybr_hi64
  %k_yhb = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %pybrh, i32 %upd)
  %lvl_yhf1 = add i32 %lvl_yhf0, %k_yhb
  br label %rev_y_store_nz

rev_y_lf:
  %lb01 = call i32 @min_i32(i32 %yv01, i32 5)
  %lb10 = call i32 @min_i32(i32 %yv10, i32 5)
  %lb11 = call i32 @min_i32(i32 %yv11, i32 5)
  %lbm0 = add i32 %lb01, %lb10
  %lbm1 = add i32 %lbm0, %lb11
  %y02 = call i32 @min_i32(i32 %yv02, i32 5)
  %y20 = call i32 @min_i32(i32 %yv20, i32 5)
  %ym0 = add i32 %lbm1, %y02
  %ym1 = add i32 %ym0, %y20
  %ym2 = add i32 %ym1, 1
  %ym3 = lshr i32 %ym2, 1
  %is_dc = icmp eq i32 %rypos, 0
  %is_lt2 = icmp slt i32 %ryrc, 2
  %c_dc = call i32 @min_i32(i32 %ym3, i32 8)
  %c_l2a = call i32 @min_i32(i32 %ym3, i32 6)
  %c_l2  = add i32 %c_l2a, 9
  %c_l3a = call i32 @min_i32(i32 %ym3, i32 4)
  %c_l3  = add i32 %c_l3a, 16
  %yctx2 = select i1 %is_lt2, i32 %c_l2, i32 %c_l3
  %yctx_lf = select i1 %is_dc, i32 %c_dc, i32 %yctx2
  %ylc = mul i32 %yctx_lf, 20
  %ylc_tb = mul i32 %tcq_b, 10
  %ylc_t  = add i32 %ylc, %ylc_tb
  %ylc64 = zext i32 %ylc_t to i64
  %pylf = getelementptr inbounds i16, ptr %pylf_base, i64 %ylc64
  %lvl_ylf0 = call i32 @avm_msac_read_q6_inline(ptr %m, ptr %pylf, i32 %upd)
  %ylf_z = icmp eq i32 %lvl_ylf0, 0
  br i1 %ylf_z, label %rev_y_next, label %rev_y_lf_nz

rev_y_lf_nz:
  %ylf_br = icmp sgt i32 %lvl_ylf0, 4
  br i1 %ylf_br, label %rev_y_lf_br, label %rev_y_store_nz

rev_y_lf_br:
  %lbm2 = add i32 %lbm1, 1
  %lbm3 = lshr i32 %lbm2, 1
  %ybr_l0 = call i32 @min_i32(i32 %lbm3, i32 6)
  %ybr_lo = select i1 %is_dc, i32 0, i32 7
  %ybr_lc = add i32 %ybr_l0, %ybr_lo
  %ybr_l_i = shl i32 %ybr_lc, 3
  %ybr_l_i64 = zext i32 %ybr_l_i to i64
  %pybrl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 21, i64 %ybr_l_i64
  %k_ylb = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %pybrl, i32 %upd)
  %lvl_ylf1 = add i32 %lvl_ylf0, %k_ylb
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
  %ry_tcq_s = shl i32 %tcq_b, 26
  %ry_dq_pos = select i1 %has_stx, i32 %ryc, i32 %rypos
  %ry_pk0 = or i32 %ry_dq_pos, %ry_lvl_s
  %ry_pk1 = or i32 %ry_pk0, %ry_lf_s
  %ry_pk2 = or i32 %ry_pk1, %ry_dc_s
  %ry_pk  = or i32 %ry_pk2, %ry_tcq_s
  %nzy64 = zext i32 %nz_y to i64
  %pnzy = getelementptr inbounds [1024 x i32], ptr %nz_list, i64 0, i64 %nzy64
  store i32 %ry_pk, ptr %pnzy, align 4
  %nz_y_inc = add nuw nsw i32 %nz_y, 1
  br label %rev_y_next

rev_y_next:
  %nz_y_n = phi i32 [ %nz_y, %rev_y_hf ], [ %nz_y, %rev_y_lf ], [ %nz_y_inc, %rev_y_store_nz ]
  %ry_lvl_a = phi i32 [ 0, %rev_y_hf ], [ 0, %rev_y_lf ], [ %rylvl, %rev_y_store_nz ]
  %tcq_st_n = call i32 @avm_tcq_next_state(i32 %tcq_st, i32 %ry_lvl_a)
  %ryc_n = sub i32 %ryc, 1
  br label %rev_y_loop

; === Specialized Chroma Reverse Scan Loop (no n02/n20 loads, hoisted uv_pl_off, deferred bm3, zero-skip) ===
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
  %rurow = lshr i32 %rupos, %bwl
  %rumk  = shl i32 %rurow, %bwl
  %rucol = sub i32 %rupos, %rumk
  %rurc  = add i32 %rurow, %rucol
  %ru_is_lf = icmp eq i32 %rurc, 0
  %ulp0 = mul i32 %rurow, %lstride
  %ulp  = add i32 %ulp0, %rucol

  ; Chroma only needs 3 neighbors: (0,1), (1,0), (1,1)!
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
  %ub01 = call i32 @min_i32(i32 %uv01, i32 5)
  %ub10 = call i32 @min_i32(i32 %uv10, i32 5)
  %ub11 = call i32 @min_i32(i32 %uv11, i32 5)
  %ubm0 = add i32 %ub01, %ub10
  %ubm1 = add i32 %ubm0, %ub11
  %ubm2 = add i32 %ubm1, 1
  %ubm3 = lshr i32 %ubm2, 1
  %uc_lf0 = call i32 @min_i32(i32 %ubm3, i32 3)
  %uctx_lf = add i32 %uc_lf0, %uv_pl_h
  %ulo = mul i32 %uctx_lf, 10
  %ulo64 = zext i32 %ulo to i64
  %pulf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 23, i64 %ulo64
  %lvl_ulf = call i32 @avm_msac_read_q6_inline(ptr %m, ptr %pulf, i32 %upd)
  %ulf_z = icmp eq i32 %lvl_ulf, 0
  br i1 %ulf_z, label %rev_uv_next, label %rev_uv_store_nz

rev_uv_hf:
  %c01 = call i32 @min_i32(i32 %uv01, i32 3)
  %c10 = call i32 @min_i32(i32 %uv10, i32 3)
  %c11 = call i32 @min_i32(i32 %uv11, i32 3)
  %cm0 = add i32 %c01, %c10
  %cm1_c = add i32 %cm0, %c11
  %cm4_c = add i32 %cm1_c, 1
  %cm5_c = lshr i32 %cm4_c, 1
  %uc_b = call i32 @min_i32(i32 %cm5_c, i32 3)
  %uctx_hf = add i32 %uc_b, %uv_pl_h
  %uho = shl i32 %uctx_hf, 3
  %uho64 = zext i32 %uho to i64
  %puhf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 25, i64 %uho64
  %lvl_uhf0 = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %puhf, i32 %upd)
  %uhf_z = icmp eq i32 %lvl_uhf0, 0
  br i1 %uhf_z, label %rev_uv_next, label %rev_uv_hf_nz

rev_uv_hf_nz:
  %uhf_br = icmp sgt i32 %lvl_uhf0, 2
  br i1 %uhf_br, label %rev_uv_br, label %rev_uv_store_nz

rev_uv_br:
  %ubb01 = call i32 @min_i32(i32 %uv01, i32 5)
  %ubb10 = call i32 @min_i32(i32 %uv10, i32 5)
  %ubb11 = call i32 @min_i32(i32 %uv11, i32 5)
  %ubbm0 = add i32 %ubb01, %ubb10
  %ubbm1 = add i32 %ubbm0, %ubb11
  %ubbm2 = add i32 %ubbm1, 1
  %ubbm3 = lshr i32 %ubbm2, 1
  %ubr_c = call i32 @min_i32(i32 %ubbm3, i32 3)
  %ubr_o = shl i32 %ubr_c, 3
  %ubr_o64 = zext i32 %ubr_o to i64
  %pubr = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 27, i64 %ubr_o64
  %k_ub = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %pubr, i32 %upd)
  %lvl_uhf1 = add i32 %lvl_uhf0, %k_ub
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

; === Specialized 1D TX_CLASS_H / TX_CLASS_V Luma TXB Path ===
hv_init:
  %is_hv_v  = icmp eq i32 %tx_cls, 2
  %hv_sh    = select i1 %is_hv_v, i32 %bwl_x, i32 %bwl
  %hv_w     = select i1 %is_hv_v, i32 %sw, i32 %sh
  %hv_msk   = sub i32 %hv_w, 1
  %hv_gt1   = icmp sgt i32 %eob, 1
  br i1 %hv_gt1, label %hv_clr, label %hv_eob

hv_clr:
  call void @llvm.memset.p0.i64(ptr align 16 %levels, i8 0, i64 1296, i1 false)
  br label %hv_eob

hv_eob:
  %hv_cm1   = sub i32 %eob, 1
  %hv_ex    = and i32 %hv_cm1, %hv_msk
  %hv_ey    = lshr i32 %hv_cm1, %hv_sh
  %hv_erc_v0 = shl i32 %hv_ex, %bwl
  %hv_erc_v = or i32 %hv_erc_v0, %hv_ey
  %hv_erc   = select i1 %is_hv_v, i32 %hv_erc_v, i32 %hv_cm1
  %hv_lf_lim = select i1 %is_uv, i32 1, i32 2
  %hv_e_lf  = icmp slt i32 %hv_ey, %hv_lf_lim
  %hv_ec0   = icmp eq i32 %hv_cm1, 0
  %hv_wd8   = lshr i32 %w2, 3
  %hv_wd4   = lshr i32 %w2, 2
  %hv_ec1   = icmp sle i32 %hv_cm1, %hv_wd8
  %hv_ec2   = icmp sle i32 %hv_cm1, %hv_wd4
  %hv_eca   = select i1 %hv_ec2, i32 2, i32 3
  %hv_ecb   = select i1 %hv_ec1, i32 1, i32 %hv_eca
  %hv_ectx  = select i1 %hv_ec0, i32 0, i32 %hv_ecb
  br i1 %is_uv, label %hv_eob_uv, label %hv_eob_y

hv_eob_uv:
  br i1 %hv_e_lf, label %hv_eob_uv_lf, label %hv_eob_uv_hf

hv_eob_uv_lf:
  %heul_o   = mul i32 %hv_ectx, 9
  %heul_o64 = zext i32 %heul_o to i64
  %pheul    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 24, i64 %heul_o64
  %heul_0   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pheul, i32 5, i32 %upd)
  %heul_1   = add i32 %heul_0, 1
  br label %hv_eob_st

hv_eob_uv_hf:
  %heuh_o   = mul i32 %hv_ectx, 7
  %heuh_o64 = zext i32 %heuh_o to i64
  %pheuh    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 26, i64 %heuh_o64
  %heuh_0   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pheuh, i32 3, i32 %upd)
  %heuh_1   = add i32 %heuh_0, 1
  %heuh_br  = icmp sgt i32 %heuh_1, 2
  br i1 %heuh_br, label %hv_eob_uv_hf_br, label %hv_eob_st

hv_eob_uv_hf_br:
  %phbr_uh  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 27, i64 0
  %hk_euh   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %phbr_uh, i32 4, i32 %upd)
  %heuh_2   = add i32 %heuh_1, %hk_euh
  br label %hv_eob_st

hv_eob_y:
  br i1 %hv_e_lf, label %hv_eob_lf, label %hv_eob_hf

hv_eob_lf:
  %heyl_t   = mul i32 %td_ctx, 36
  %heyl_c   = mul i32 %hv_ectx, 9
  %heyl_o   = add i32 %heyl_t, %heyl_c
  %heyl_o64 = zext i32 %heyl_o to i64
  %pheyl    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 18, i64 %heyl_o64
  %hel_0    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pheyl, i32 5, i32 %upd)
  %hel_1    = add i32 %hel_0, 1
  %hey_lbr  = icmp sgt i32 %hel_1, 4
  br i1 %hey_lbr, label %hv_eob_lf_br, label %hv_eob_st

hv_eob_lf_br:
  %hebr_c   = select i1 %hv_ec0, i32 0, i32 7
  %hebr_o   = mul i32 %hebr_c, 8
  %hebr_o64 = zext i32 %hebr_o to i64
  %phbr_l   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 21, i64 %hebr_o64
  %hk_eyl   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %phbr_l, i32 4, i32 %upd)
  %hel_2    = add i32 %hel_1, %hk_eyl
  br label %hv_eob_st

hv_eob_hf:
  %heyh_t   = mul i32 %td_ctx, 28
  %heyh_c   = mul i32 %hv_ectx, 7
  %heyh_o   = add i32 %heyh_t, %heyh_c
  %heyh_o64 = zext i32 %heyh_o to i64
  %pheyh    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 20, i64 %heyh_o64
  %heh_0    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pheyh, i32 3, i32 %upd)
  %heh_1    = add i32 %heh_0, 1
  %hey_hbr  = icmp sgt i32 %heh_1, 2
  br i1 %hey_hbr, label %hv_eob_hf_br, label %hv_eob_st

hv_eob_hf_br:
  %phbr_h   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 22, i64 0
  %hk_eyh   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %phbr_h, i32 4, i32 %upd)
  %heh_2    = add i32 %heh_1, %hk_eyh
  br label %hv_eob_st

hv_eob_st:
  %hv_elvl  = phi i32 [ %hel_1, %hv_eob_lf ], [ %hel_2, %hv_eob_lf_br ], [ %heh_1, %hv_eob_hf ], [ %heh_2, %hv_eob_hf_br ], [ %heul_1, %hv_eob_uv_lf ], [ %heuh_1, %hv_eob_uv_hf ], [ %heuh_2, %hv_eob_uv_hf_br ]
  %hvel_p0  = mul i32 %hv_ex, 36
  %hvel_p   = add i32 %hvel_p0, %hv_ey
  %hvel_p64 = zext i32 %hvel_p to i64
  %phvel    = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %hvel_p64
  %hv_elvl8 = trunc i32 %hv_elvl to i8
  store i8 %hv_elvl8, ptr %phvel, align 1
  %he_lvl_s = shl i32 %hv_elvl, 16
  %he_lf_i  = zext i1 %hv_e_lf to i32
  %he_lf_s  = shl i32 %he_lf_i, 24
  %he_dc_i  = zext i1 %hv_ec0 to i32
  %he_dc_s  = shl i32 %he_dc_i, 25
  %he_ny0   = icmp sgt i32 %hv_cm1, 0
  %he_ey0   = icmp eq i32 %hv_ey, 0
  %he_hv0_b = and i1 %he_ny0, %he_ey0
  %he_hv0_i = zext i1 %he_hv0_b to i32
  %he_hv0_s = shl i32 %he_hv0_i, 27
  %he_pk0   = or i32 %hv_erc, %he_lvl_s
  %he_pk1   = or i32 %he_pk0, %he_lf_s
  %he_pk2   = or i32 %he_pk1, %he_dc_s
  %he_pk    = or i32 %he_pk2, %he_hv0_s
  store i32 %he_pk, ptr %nz_list, align 4
  %hv_c_st  = sub i32 %hv_cm1, 1
  %hv_has_r = icmp sge i32 %hv_c_st, 0
  br i1 %hv_has_r, label %hv_rev_init, label %sign_init

hv_rev_init:
  %hv_lt_h   = mul i32 %td_ctx, 660
  %hv_lt_h64 = sext i32 %hv_lt_h to i64
  %hvlf_base = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 17, i64 %hv_lt_h64
  %hv_ht_h   = mul i32 %td_ctx, 320
  %hv_ht_h64 = sext i32 %hv_ht_h to i64
  %hvhf_base = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 19, i64 %hv_ht_h64
  br label %hv_loop

hv_loop:
  %hvc   = phi i32 [ %hv_c_st, %hv_rev_init ], [ %hvc_n, %hv_next ]
  %nz_hv = phi i32 [ 1, %hv_rev_init ], [ %nz_hv_n, %hv_next ]
  %hv_done = icmp slt i32 %hvc, 0
  br i1 %hv_done, label %sign_init, label %hv_body

hv_body:
  %hvx     = and i32 %hvc, %hv_msk
  %hvy     = lshr i32 %hvc, %hv_sh
  %hvrc_v0 = shl i32 %hvx, %bwl
  %hvrc_v  = or i32 %hvrc_v0, %hvy
  %hvrc    = select i1 %is_hv_v, i32 %hvrc_v, i32 %hvc
  %hvp0    = mul i32 %hvx, 36
  %hvp     = add i32 %hvp0, %hvy
  %hvp01_i = add i32 %hvp, 1
  %hvp10_i = add i32 %hvp, 36
  %hvp02_i = add i32 %hvp, 2
  %hvp03_i = add i32 %hvp, 3
  %hvp04_i = add i32 %hvp, 4
  %hvp01_64 = zext i32 %hvp01_i to i64
  %hvp10_64 = zext i32 %hvp10_i to i64
  %hvp02_64 = zext i32 %hvp02_i to i64
  %hvp03_64 = zext i32 %hvp03_i to i64
  %hvp04_64 = zext i32 %hvp04_i to i64
  %phv01 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %hvp01_64
  %phv10 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %hvp10_64
  %phv02 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %hvp02_64
  %phv03 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %hvp03_64
  %phv04 = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %hvp04_64
  %hv01_8 = load i8, ptr %phv01, align 1
  %hv10_8 = load i8, ptr %phv10, align 1
  %hv02_8 = load i8, ptr %phv02, align 1
  %hv03_8 = load i8, ptr %phv03, align 1
  %hv04_8 = load i8, ptr %phv04, align 1
  %hv01 = zext i8 %hv01_8 to i32
  %hv10 = zext i8 %hv10_8 to i32
  %hv02 = zext i8 %hv02_8 to i32
  %hv03 = zext i8 %hv03_8 to i32
  %hv04 = zext i8 %hv04_8 to i32
  %hv_is_lf = icmp slt i32 %hvy, %hv_lf_lim
  br i1 %is_uv, label %hv_uv_branch, label %hv_y_branch

hv_uv_branch:
  br i1 %hv_is_lf, label %hv_uv_lf, label %hv_uv_hf

hv_uv_lf:
  %huvl01 = call i32 @min_i32(i32 %hv01, i32 5)
  %huvl10 = call i32 @min_i32(i32 %hv10, i32 5)
  %huvlm0 = add i32 %huvl01, %huvl10
  %huvlm1 = add i32 %huvlm0, 1
  %huvlm2 = lshr i32 %huvlm1, 1
  %huvl_c0 = call i32 @min_i32(i32 %huvlm2, i32 3)
  %huvl_c  = add i32 %huvl_c0, 8
  %huvl_o  = mul i32 %huvl_c, 10
  %huvl_o64 = zext i32 %huvl_o to i64
  %phuvlf  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 23, i64 %huvl_o64
  %lvl_huvlf = call i32 @avm_msac_read_q6_inline(ptr %m, ptr %phuvlf, i32 %upd)
  %huvlf_z = icmp eq i32 %lvl_huvlf, 0
  br i1 %huvlf_z, label %hv_next, label %hv_store_nz

hv_uv_hf:
  %huvh01 = call i32 @min_i32(i32 %hv01, i32 3)
  %huvh10 = call i32 @min_i32(i32 %hv10, i32 3)
  %huvhm0 = add i32 %huvh01, %huvh10
  %huvhm1 = add i32 %huvhm0, 1
  %huvhm2 = lshr i32 %huvhm1, 1
  %huvh_c0 = call i32 @min_i32(i32 %huvhm2, i32 3)
  %huvh_c  = add i32 %huvh_c0, 8
  %huvh_o  = shl i32 %huvh_c, 3
  %huvh_o64 = zext i32 %huvh_o to i64
  %phuvhf  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 25, i64 %huvh_o64
  %lvl_huvhf0 = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %phuvhf, i32 %upd)
  %huvhf_z = icmp eq i32 %lvl_huvhf0, 0
  br i1 %huvhf_z, label %hv_next, label %hv_uv_hf_nz

hv_uv_hf_nz:
  %huvhf_br = icmp sgt i32 %lvl_huvhf0, 2
  br i1 %huvhf_br, label %hv_uv_hf_br, label %hv_store_nz

hv_uv_hf_br:
  %huvb01 = call i32 @min_i32(i32 %hv01, i32 5)
  %huvb10 = call i32 @min_i32(i32 %hv10, i32 5)
  %huvbm0 = add i32 %huvb01, %huvb10
  %huvbm1 = add i32 %huvbm0, 1
  %huvbm2 = lshr i32 %huvbm1, 1
  %huvbr_c = call i32 @min_i32(i32 %huvbm2, i32 3)
  %huvbr_o = shl i32 %huvbr_c, 3
  %huvbr_o64 = zext i32 %huvbr_o to i64
  %phuvbr  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 27, i64 %huvbr_o64
  %k_huvhb = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %phuvbr, i32 %upd)
  %lvl_huvhf1 = add i32 %lvl_huvhf0, %k_huvhb
  br label %hv_store_nz

hv_y_branch:
  br i1 %hv_is_lf, label %hv_lf, label %hv_hf

hv_hf:
  %hh01 = call i32 @min_i32(i32 %hv01, i32 3)
  %hh10 = call i32 @min_i32(i32 %hv10, i32 3)
  %hh02 = call i32 @min_i32(i32 %hv02, i32 3)
  %hh03 = call i32 @min_i32(i32 %hv03, i32 3)
  %hh04 = call i32 @min_i32(i32 %hv04, i32 3)
  %hhm0 = add i32 %hh01, %hh10
  %hhm1 = add i32 %hhm0, %hh02
  %hhm2 = add i32 %hhm1, %hh03
  %hhm3 = add i32 %hhm2, %hh04
  %hhm4 = add i32 %hhm3, 1
  %hhm5 = lshr i32 %hhm4, 1
  %hh_b = call i32 @min_i32(i32 %hhm5, i32 4)
  %hctx_hf = add i32 %hh_b, 15
  %hhc = shl i32 %hctx_hf, 4
  %hhc64 = zext i32 %hhc to i64
  %phvhf = getelementptr inbounds i16, ptr %hvhf_base, i64 %hhc64
  %lvl_hhf0 = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %phvhf, i32 %upd)
  %hhf_z = icmp eq i32 %lvl_hhf0, 0
  br i1 %hhf_z, label %hv_next, label %hv_hf_nz

hv_hf_nz:
  %hhf_br = icmp sgt i32 %lvl_hhf0, 2
  br i1 %hhf_br, label %hv_hf_br, label %hv_store_nz

hv_hf_br:
  %hhb01 = call i32 @min_i32(i32 %hv01, i32 5)
  %hhb10 = call i32 @min_i32(i32 %hv10, i32 5)
  %hhb02 = call i32 @min_i32(i32 %hv02, i32 5)
  %hhbm0 = add i32 %hhb01, %hhb10
  %hhbm1 = add i32 %hhbm0, %hhb02
  %hhbm2 = add i32 %hhbm1, 1
  %hhbm3 = lshr i32 %hhbm2, 1
  %hbr_hc = call i32 @min_i32(i32 %hhbm3, i32 6)
  %hbr_hi = shl i32 %hbr_hc, 3
  %hbr_hi64 = zext i32 %hbr_hi to i64
  %phbrh = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 22, i64 %hbr_hi64
  %k_hhb = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %phbrh, i32 %upd)
  %lvl_hhf1 = add i32 %lvl_hhf0, %k_hhb
  br label %hv_store_nz

hv_lf:
  %hl01 = call i32 @min_i32(i32 %hv01, i32 5)
  %hl10 = call i32 @min_i32(i32 %hv10, i32 5)
  %hl02 = call i32 @min_i32(i32 %hv02, i32 3)
  %hl03 = call i32 @min_i32(i32 %hv03, i32 3)
  %hl04 = call i32 @min_i32(i32 %hv04, i32 3)
  %hlm0 = add i32 %hl01, %hl10
  %hlm1 = add i32 %hlm0, %hl02
  %hlm2 = add i32 %hlm1, %hl03
  %hlm3 = add i32 %hlm2, %hl04
  %hlm4 = add i32 %hlm3, 1
  %hlm5 = lshr i32 %hlm4, 1
  %hv_y0 = icmp eq i32 %hvy, 0
  %h_l0  = call i32 @min_i32(i32 %hlm5, i32 6)
  %h_l0o = add i32 %h_l0, 21
  %h_l1  = call i32 @min_i32(i32 %hlm5, i32 4)
  %h_l1o = add i32 %h_l1, 28
  %hctx_lf = select i1 %hv_y0, i32 %h_l0o, i32 %h_l1o
  %hlc = mul i32 %hctx_lf, 20
  %hlc64 = zext i32 %hlc to i64
  %phvlf = getelementptr inbounds i16, ptr %hvlf_base, i64 %hlc64
  %lvl_hlf0 = call i32 @avm_msac_read_q6_inline(ptr %m, ptr %phvlf, i32 %upd)
  %hlf_z = icmp eq i32 %lvl_hlf0, 0
  br i1 %hlf_z, label %hv_next, label %hv_lf_nz

hv_lf_nz:
  %hlf_br = icmp sgt i32 %lvl_hlf0, 4
  br i1 %hlf_br, label %hv_lf_br, label %hv_store_nz

hv_lf_br:
  %hlb02 = call i32 @min_i32(i32 %hv02, i32 5)
  %hlbm0 = add i32 %hl01, %hl10
  %hlbm1 = add i32 %hlbm0, %hlb02
  %hlbm2 = add i32 %hlbm1, 1
  %hlbm3 = lshr i32 %hlbm2, 1
  %hbr_l0 = call i32 @min_i32(i32 %hlbm3, i32 6)
  %hbr_lc = add i32 %hbr_l0, 7
  %hbr_li = shl i32 %hbr_lc, 3
  %hbr_li64 = zext i32 %hbr_li to i64
  %phbrl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 21, i64 %hbr_li64
  %k_hlb = call i32 @avm_msac_read_q4_inline(ptr %m, ptr %phbrl, i32 %upd)
  %lvl_hlf1 = add i32 %lvl_hlf0, %k_hlb
  br label %hv_store_nz

hv_store_nz:
  %hvlvl = phi i32 [ %lvl_hlf0, %hv_lf_nz ], [ %lvl_hlf1, %hv_lf_br ],
                   [ %lvl_hhf0, %hv_hf_nz ], [ %lvl_hhf1, %hv_hf_br ],
                   [ %lvl_huvlf, %hv_uv_lf ], [ %lvl_huvhf0, %hv_uv_hf_nz ], [ %lvl_huvhf1, %hv_uv_hf_br ]
  %hvp64 = zext i32 %hvp to i64
  %phvp = getelementptr inbounds [1600 x i8], ptr %levels, i64 0, i64 %hvp64
  %hvlvl8 = trunc i32 %hvlvl to i8
  store i8 %hvlvl8, ptr %phvp, align 1
  %hv_lvl_s = shl i32 %hvlvl, 16
  %hv_lf_i  = zext i1 %hv_is_lf to i32
  %hv_lf_s  = shl i32 %hv_lf_i, 24
  %hv_is_dc = icmp eq i32 %hvc, 0
  %hv_dc_i  = zext i1 %hv_is_dc to i32
  %hv_dc_s  = shl i32 %hv_dc_i, 25
  %hv_ny0   = icmp sgt i32 %hvc, 0
  %hv_ey_z  = icmp eq i32 %hvy, 0
  %hv_hv0_b = and i1 %hv_ny0, %hv_ey_z
  %hv_hv0_i = zext i1 %hv_hv0_b to i32
  %hv_hv0_s = shl i32 %hv_hv0_i, 27
  %hv_pk0   = or i32 %hvrc, %hv_lvl_s
  %hv_pk1   = or i32 %hv_pk0, %hv_lf_s
  %hv_pk2   = or i32 %hv_pk1, %hv_dc_s
  %hv_pk    = or i32 %hv_pk2, %hv_hv0_s
  %nzhv64 = zext i32 %nz_hv to i64
  %pnzhv = getelementptr inbounds [1024 x i32], ptr %nz_list, i64 0, i64 %nzhv64
  store i32 %hv_pk, ptr %pnzhv, align 4
  %nz_hv_inc = add nuw nsw i32 %nz_hv, 1
  br label %hv_next

hv_next:
  %nz_hv_n = phi i32 [ %nz_hv, %hv_hf ], [ %nz_hv, %hv_lf ], [ %nz_hv, %hv_uv_lf ], [ %nz_hv, %hv_uv_hf ], [ %nz_hv_inc, %hv_store_nz ]
  %hvc_n = sub i32 %hvc, 1
  br label %hv_loop

; --- Signs, High-Range Golomb/Rice, and Dequantization (compact nz_list 0..nz_cnt-1!) ---
sign_init:
  %nz_cnt = phi i32 [ 1, %eob_store ], [ %nz_y, %rev_y_loop ], [ %nz_u, %rev_uv_loop ], [ 1, %hv_eob_st ], [ %nz_hv, %hv_loop ]
  %scan_s = phi ptr [ %scan, %eob_store ], [ %scan, %rev_y_loop ], [ %scan, %rev_uv_loop ], [ null, %hv_eob_st ], [ null, %hv_loop ]
  ; tx_scale = max(0, td_ctx - 2): 0 for <=16, 1 for 32x16/16x32/32x32, 2 for 64x32/32x64/64x64
  %sc_gt2 = icmp sge i32 %td_ctx, 3
  %sc_gt3 = icmp eq i32 %td_ctx, 4
  %tx_sc1 = zext i1 %sc_gt2 to i32
  %tx_sc2 = zext i1 %sc_gt3 to i32
  %tx_scale = add i32 %tx_sc1, %tx_sc2
  %dq_sh_0 = add i32 %tx_scale, 3
  %dq_sh   = add i32 %dq_sh_0, %tcq_en
  %is_y0 = icmp eq i32 %plane, 0
  %max_br_lf = select i1 %is_uv, i32 5, i32 8
  %f123_qm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 123
  %qm_pk_v = load i32, ptr %f123_qm, align 4
  %qm_en_0 = and i32 %qm_pk_v, 1
  %qm_en_b = icmp ne i32 %qm_en_0, 0
  %qm_pl1  = icmp eq i32 %plane, 1
  %qm_sh0  = select i1 %qm_pl1, i32 8, i32 12
  %qm_sh   = select i1 %is_y0, i32 4, i32 %qm_sh0
  %qm_l0   = lshr i32 %qm_pk_v, %qm_sh
  %qm_lvl  = and i32 %qm_l0, 15
  %qm_l_ok = icmp ult i32 %qm_lvl, 15
  %qm_nid  = icmp eq i32 %is_idtx, 0
  %qm_2d   = icmp eq i32 %tx_cls, 0
  %qm_nll  = icmp sgt i32 %qstep_y, 4
  %qm_a0   = and i1 %qm_en_b, %qm_l_ok
  %qm_a1   = and i1 %qm_nid, %qm_2d
  %qm_a2   = and i1 %qm_a0, %qm_a1
  %qm_active = and i1 %qm_a2, %qm_nll
  %sh_m1   = sub i32 %sh, 1
  br label %sign_loop

sign_loop:
  %si = phi i32 [ 0, %sign_init ], [ %si_n, %sign_latch ]
  %hr_avg = phi i32 [ 0, %sign_init ], [ %ha_f, %sign_latch ]
  %cul = phi i32 [ 0, %sign_init ], [ %cul1, %sign_latch ]
  %dc_val = phi i32 [ 0, %sign_init ], [ %dcv2, %sign_latch ]
  %sdone = icmp sge i32 %si, %nz_cnt
  br i1 %sdone, label %sign_done, label %sign_body

sign_body:
  %si64 = zext i32 %si to i64
  %psnz = getelementptr inbounds [1024 x i32], ptr %nz_list, i64 0, i64 %si64
  %spk = load i32, ptr %psnz, align 4
  %spos = and i32 %spk, 65535
  %sl0_0 = lshr i32 %spk, 16
  %sl0 = and i32 %sl0_0, 255
  %s_lf_b = and i32 %spk, 16777216
  %s_is_lf = icmp ne i32 %s_lf_b, 0
  %s_dc_b = and i32 %spk, 33554432
  %is_dc_s = icmp ne i32 %s_dc_b, 0
  %s_tcq_m = and i32 %spk, 67108864
  %s_tcq   = lshr i32 %s_tcq_m, 26
  %s_hv0_b = and i32 %spk, 134217728
  %is_hv0  = icmp ne i32 %s_hv0_b, 0
  %any_dc_s = or i1 %is_dc_s, %is_hv0
  %use_dc_cdf = and i1 %any_dc_s, %is_y0
  br i1 %use_dc_cdf, label %rd_dc_sign, label %rd_ac_sign

rd_dc_sign:
  %dcs_c = select i1 %is_hv0, i32 0, i32 %dc_sign_ctx
  %dcs_o = mul i32 %dcs_c, 6
  %dcs_o64 = sext i32 %dcs_o to i64
  %pdcs = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 16, i64 %dcs_o64
  %sgn_dc = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pdcs, i32 2, i32 %upd)
  br label %chk_hr

rd_ac_sign:
  %sgn_ac = call i32 @avm_msac_read_bit_inline(ptr %m)
  br label %chk_hr

chk_hr:
  %sgn = phi i32 [ %sgn_dc, %rd_dc_sign ], [ %sgn_ac, %rd_ac_sign ]
  %max_br = select i1 %s_is_lf, i32 %max_br_lf, i32 6
  %max_br_t = sub i32 %max_br, %tcq_en
  %need_hr = icmp sge i32 %sl0, %max_br_t
  br i1 %need_hr, label %do_hr, label %do_deq

do_hr:
  %hr = call i32 @read_adaptive_hr(ptr %m, i32 %hr_avg)
  %hr_sh = shl i32 %hr, %tcq_en
  %sl1_0 = add i32 %sl0, %hr_sh
  %sl1   = and i32 %sl1_0, 1048575
  %ha0 = add i32 %hr_avg, %hr
  %ha1 = ashr i32 %ha0, 1
  br label %do_deq

do_deq:
  %lvl_f = phi i32 [ %sl0, %chk_hr ], [ %sl1, %do_hr ]
  %ha_f  = phi i32 [ %hr_avg, %chk_hr ], [ %ha1, %do_hr ]
  br i1 %qm_active, label %do_deq_qm, label %do_deq_apply

do_deq_qm:
  br i1 %is_dc_s, label %do_deq_qm_w, label %do_deq_qm_ac

do_deq_qm_ac:
  br i1 %has_stx, label %do_deq_qm_stx, label %do_deq_qm_rc

do_deq_qm_stx:
  %spos64_q = sext i32 %spos to i64
  %pscan_q  = getelementptr inbounds i16, ptr %scan_s, i64 %spos64_q
  %qrc16    = load i16, ptr %pscan_q, align 2
  %qrc_stx  = zext i16 %qrc16 to i32
  br label %do_deq_qm_rc

do_deq_qm_rc:
  %qm_rc  = phi i32 [ %spos, %do_deq_qm_ac ], [ %qrc_stx, %do_deq_qm_stx ]
  %qm_x_ac = lshr i32 %qm_rc, %bwl
  %qm_y_ac = and i32 %qm_rc, %sh_m1
  br label %do_deq_qm_w

do_deq_qm_w:
  %qm_x = phi i32 [ 0, %do_deq_qm ], [ %qm_x_ac, %do_deq_qm_rc ]
  %qm_y = phi i32 [ 0, %do_deq_qm ], [ %qm_y_ac, %do_deq_qm_rc ]
  %qm_w = call i32 @avm_v15_qm_weight(i32 %qm_lvl, i32 %ss, i32 %sw, i32 %sh, i32 %qm_x, i32 %qm_y)
  %qs_qm0 = mul i32 %qstep, %qm_w
  %qs_qm1 = add i32 %qs_qm0, 16
  %qs_qm  = lshr i32 %qs_qm1, 5
  br label %do_deq_apply

do_deq_apply:
  %qstep_eff = phi i32 [ %qstep, %do_deq ], [ %qs_qm, %do_deq_qm_w ]
  ; Dequantize: dq = ((((lvl_f << tcq_en) - s_tcq) * qstep_eff & 0xffffff) + 4) >> dq_sh; if (sgn) dq = -dq;
  %lvl_sh = shl i32 %lvl_f, %tcq_en
  %lvl_q  = sub i32 %lvl_sh, %s_tcq
  %dq0 = mul i32 %lvl_q, %qstep_eff
  %dqm = and i32 %dq0, 16777215
  %dqr = add i32 %dqm, 4
  %dq1 = lshr i32 %dqr, %dq_sh
  %dq_neg = sub i32 0, %dq1
  %is_neg = icmp ne i32 %sgn, 0
  %dq = select i1 %is_neg, i32 %dq_neg, i32 %dq1
  %spos64 = sext i32 %spos to i64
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

sign_done:
  br i1 %has_stx, label %apply_stx, label %upd_ent_init

apply_stx:
  %f81_stx  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_stxv = load i32, ptr %f81_stx, align 4
  %ym_stx0  = lshr i32 %f81_stxv, 16
  %ym_stx   = and i32 %ym_stx0, 255
  %ym_stx_r = call i32 @avm_wa_mode_remap(i32 %ym_stx, i32 %f81_stxv, i32 %lw, i32 %lh)
  %ym_stx_f = select i1 %is_intra_s, i32 %ym_stx_r, i32 %ym_stx
  %is_int_stx = zext i1 %is_intra_s to i32
  %is_cm_stx  = zext i1 %is_rect_tx to i32
  call void @avm_v15_stxfm_8bit(ptr %dqcoeff, i32 %sw, i32 %sh, i32 %stx_chk_v, i32 %ym_stx_f, i32 %is_int_stx, i32 %eob_0, i32 %is_cm_stx)
  br label %upd_ent_init

upd_ent_init:
  %cul_fin = phi i32 [ %cul, %sign_done ], [ %cul, %apply_stx ], [ %ib_cul, %idtx_sign_loop ]
  %dc_fin  = phi i32 [ %dc_val, %sign_done ], [ %dc_val, %apply_stx ], [ %ib_dc, %idtx_sign_loop ]
  ; Pack entropy context: (dc_sign_code << 3) | min(cul, 7)
  %cul_c = call i32 @min_i32(i32 %cul_fin, i32 7)
  %dc_neg = icmp slt i32 %dc_fin, 0
  %dc_pos = icmp sgt i32 %dc_fin, 0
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
  %ns_p0 = icmp eq i32 %plane, 0
  %ns_nz = icmp sgt i32 %eob, 0
  %ns_ok0 = and i1 %ns_p0, %ns_nz
  br i1 %ns_ok0, label %ns_chk_grid, label %done_ret
ns_chk_grid:
  %p_nsg = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 117
  %nsg   = load ptr, ptr %p_nsg, align 8
  %has_nsg = icmp ne ptr %nsg, null
  br i1 %has_nsg, label %ns_mark_init, label %done_ret
ns_mark_init:
  %p_ns_mic = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %p_ns_mir = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %ns_mic   = load i32, ptr %p_ns_mic, align 4
  %ns_mir   = load i32, ptr %p_ns_mir, align 4
  %ns_m7    = add i32 %ns_mic, 7
  %ns_rb    = lshr i32 %ns_m7, 3
  %ns_rb64  = zext i32 %ns_rb to i64
  br label %ns_ry_lp
ns_ry_lp:
  %ns_ry = phi i32 [ 0, %ns_mark_init ], [ %ns_ryn, %ns_ry_nx ]
  %ns_ryd = icmp sge i32 %ns_ry, %unit_h
  br i1 %ns_ryd, label %done_ret, label %ns_ry_bd
ns_ry_bd:
  %ns_r = add i32 %tx_row, %ns_ry
  %ns_r0 = icmp sge i32 %ns_r, 0
  %ns_r1 = icmp slt i32 %ns_r, %ns_mir
  %ns_rok = and i1 %ns_r0, %ns_r1
  br i1 %ns_rok, label %ns_rx_lp, label %ns_ry_nx
ns_rx_lp:
  %ns_rx = phi i32 [ 0, %ns_ry_bd ], [ %ns_rxn, %ns_rx_nx ]
  %ns_rxd = icmp sge i32 %ns_rx, %unit_w
  br i1 %ns_rxd, label %ns_ry_nx, label %ns_rx_bd
ns_rx_bd:
  %ns_c = add i32 %tx_col, %ns_rx
  %ns_c0 = icmp sge i32 %ns_c, 0
  %ns_c1 = icmp slt i32 %ns_c, %ns_mic
  %ns_cok = and i1 %ns_c0, %ns_c1
  br i1 %ns_cok, label %ns_set, label %ns_rx_nx
ns_set:
  %ns_r64 = zext i32 %ns_r to i64
  %ns_c3  = lshr i32 %ns_c, 3
  %ns_c64 = zext i32 %ns_c3 to i64
  %ns_bo0 = mul i64 %ns_r64, %ns_rb64
  %ns_bo  = add i64 %ns_bo0, %ns_c64
  %ns_okb = icmp ult i64 %ns_bo, 131072
  br i1 %ns_okb, label %ns_set_do, label %ns_rx_nx
ns_set_do:
  %ns_bit = and i32 %ns_c, 7
  %ns_msk = shl i32 1, %ns_bit
  %ns_m8  = trunc i32 %ns_msk to i8
  %p_nsb  = getelementptr inbounds i8, ptr %nsg, i64 %ns_bo
  %ns_b0  = load i8, ptr %p_nsb, align 1
  %ns_b1  = or i8 %ns_b0, %ns_m8
  store i8 %ns_b1, ptr %p_nsb, align 1
  br label %ns_rx_nx
ns_rx_nx:
  %ns_rxn = add nuw nsw i32 %ns_rx, 1
  br label %ns_rx_lp
ns_ry_nx:
  %ns_ryn = add nuw nsw i32 %ns_ry, 1
  br label %ns_ry_lp
done_ret:
  %idtx_hi = shl i32 %is_idtx, 16
  %ret_v = or i32 %eob, %idtx_hi
  ret i32 %ret_v
}

define private i32 @min_i32(i32 %a, i32 %b) {
  %lt = icmp slt i32 %a, %b
  %r = select i1 %lt, i32 %a, i32 %b
  ret i32 %r
}

; ============================================================================
; 5. Intra Block Reconstruction + Recursive 64x64..4x4 Partition Tree
; ============================================================================

; Exact AVM v15.0.0 px_top_right calculation (reconintra.c:125-159)
; Returns number of valid top-right pixels in [0..n]
define i32 @calc_px_top_right(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi,
                                      i32 %ss_x, i32 %px, i32 %bw, i32 %n) {
entry:
  %tr_sh = sub i32 2, %ss_x
  %tr_wpx = shl i32 %bw_mi, %tr_sh
  %px_end = add i32 %px, %tr_wpx
  %rem_r = sub i32 %bw, %px_end
  %no_rem = icmp sle i32 %rem_r, 0
  br i1 %no_rem, label %ret0, label %chk_tr

chk_tr:
  %f49_tr = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sb_mask_tr = load i32, ptr %f49_tr, align 4
  %sb_mi_tr = add i32 %sb_mask_tr, 1
  %n_tr_cap  = call i32 @min_i32(i32 %n, i32 %tr_wpx)
  %px_tr_max = call i32 @min_i32(i32 %n_tr_cap, i32 %rem_r)
  %tr_row0 = and i32 %mi_row, %sb_mask_tr
  %tr_row = sub i32 %tr_row0, 1
  %above_sb = icmp slt i32 %tr_row, 0
  br i1 %above_sb, label %chk_tr_tile, label %chk_col

chk_tr_tile:
  %f50_tr = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  %r0_tr  = load i32, ptr %f50_tr, align 4
  %at_t0  = icmp sle i32 %mi_row, %r0_tr
  br i1 %at_t0, label %ret0, label %ret_max

chk_col:
  %tr_col0 = and i32 %mi_col, %sb_mask_tr
  %tr_col = add i32 %tr_col0, %bw_mi
  %oob_sb = icmp sge i32 %tr_col, %sb_mi_tr
  br i1 %oob_sb, label %ret0, label %scan_init

scan_init:
  %row_off = shl i32 %tr_row, 6
  br label %scan_loop

scan_loop:
  %i = phi i32 [ 0, %scan_init ], [ %i_n, %scan_next ]
  %done = icmp sge i32 %i, %bw_mi
  br i1 %done, label %scan_done, label %scan_body

scan_body:
  %c = add i32 %tr_col, %i
  %c_oob = icmp sge i32 %c, %sb_mi_tr
  br i1 %c_oob, label %scan_done, label %scan_load

scan_load:
  %idx = add i32 %row_off, %c
  %idx64 = sext i32 %idx to i64
  %pm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 48, i64 %idx64
  %v = load i8, ptr %pm, align 1
  %is1 = icmp eq i8 %v, 1
  br i1 %is1, label %scan_next, label %scan_done

scan_next:
  %i_n = add i32 %i, 1
  br label %scan_loop

scan_done:
  %mi_tr = phi i32 [ %i, %scan_loop ], [ %i, %scan_body ], [ %i, %scan_load ]
  %px_tr0 = shl i32 %mi_tr, 2
  %px_tr1 = lshr i32 %px_tr0, %ss_x
  %res = call i32 @min_i32(i32 %px_tr1, i32 %px_tr_max)
  ret i32 %res

ret_max:
  ret i32 %px_tr_max

ret0:
  ret i32 0
}

; Exact AVM v15.0.0 px_bottom_left calculation (reconintra.c:244-285)
; Returns number of valid bottom-left pixels in [0..n]
define i32 @calc_px_bottom_left(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi,
                                        i32 %ss_y, i32 %py, i32 %bh, i32 %n) {
entry:
  %bl_sh = sub i32 2, %ss_y
  %bl_hpx = shl i32 %bw_mi, %bl_sh
  %py_end = add i32 %py, %bl_hpx
  %rem_b = sub i32 %bh, %py_end
  %no_rem = icmp sle i32 %rem_b, 0
  br i1 %no_rem, label %ret0, label %chk_bl

chk_bl:
  %f49_bl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sb_mask_bl = load i32, ptr %f49_bl, align 4
  %sb_mi_bl = add i32 %sb_mask_bl, 1
  %sb_px_bl = shl i32 %sb_mi_bl, 2
  %n_bl_cap  = call i32 @min_i32(i32 %n, i32 %bl_hpx)
  %px_bl_max = call i32 @min_i32(i32 %n_bl_cap, i32 %rem_b)
  %bl_col0 = and i32 %mi_col, %sb_mask_bl
  %bl_col = sub i32 %bl_col0, 1
  %left_sb = icmp slt i32 %bl_col, 0
  br i1 %left_sb, label %in_left_sb, label %chk_row

in_left_sb:
  %f107_bl  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 107
  %tc0_bl   = load i32, ptr %f107_bl, align 4
  %at_tc0   = icmp sle i32 %mi_col, %tc0_bl
  br i1 %at_tc0, label %ret0, label %in_left_sb_ok

in_left_sb_ok:
  %sb_h = lshr i32 %sb_px_bl, %ss_y
  %r_in_sb = and i32 %mi_row, %sb_mask_bl
  %r_bot_mi = add i32 %r_in_sb, %bw_mi
  %r_bot_px0 = shl i32 %r_bot_mi, 2
  %r_bot_px = lshr i32 %r_bot_px0, %ss_y
  %rem_sb = sub i32 %sb_h, %r_bot_px
  %neg_sb = icmp sle i32 %rem_sb, 0
  br i1 %neg_sb, label %ret0, label %ret_sb

ret_sb:
  %res_sb = call i32 @min_i32(i32 %rem_sb, i32 %px_bl_max)
  ret i32 %res_sb

chk_row:
  %bl_row0 = and i32 %mi_row, %sb_mask_bl
  %bl_row = add i32 %bl_row0, %bw_mi
  %oob_sb = icmp sge i32 %bl_row, %sb_mi_bl
  br i1 %oob_sb, label %ret0, label %scan_init

scan_init:
  br label %scan_loop

scan_loop:
  %i = phi i32 [ 0, %scan_init ], [ %i_n, %scan_next ]
  %done = icmp sge i32 %i, %bw_mi
  br i1 %done, label %scan_done, label %scan_body

scan_body:
  %r = add i32 %bl_row, %i
  %r_oob = icmp sge i32 %r, %sb_mi_bl
  br i1 %r_oob, label %scan_done, label %scan_load

scan_load:
  %roff = shl i32 %r, 6
  %idx = add i32 %roff, %bl_col
  %idx64 = sext i32 %idx to i64
  %pm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 48, i64 %idx64
  %v = load i8, ptr %pm, align 1
  %is1 = icmp eq i8 %v, 1
  br i1 %is1, label %scan_next, label %scan_done

scan_next:
  %i_n = add i32 %i, 1
  br label %scan_loop

scan_done:
  %mi_bl = phi i32 [ %i, %scan_loop ], [ %i, %scan_body ], [ %i, %scan_load ]
  %px_bl0 = shl i32 %mi_bl, 2
  %px_bl1 = lshr i32 %px_bl0, %ss_y
  %res = call i32 @min_i32(i32 %px_bl1, i32 %px_bl_max)
  ret i32 %res

ret0:
  ret i32 0
}

; Build above[0..2*n-1], left[0..2*n-1], top_left for plane buffer at (px, py)
; Exact AV2 boundary extension + has_top_right (px_tr) + has_bottom_left (px_bl):
;   !top && !left -> above=127, left=129, tl=127
;   !top &&  left -> load left, above=left[0], tl=left[0]
;    top && !left -> load above, left=above[0], tl=above[0]
;    top &&  left -> load both + tl=buf[(py-1)*stride + px-1]
define private i32 @build_intra_refs(ptr %buf, i32 %stride, i32 %bw, i32 %bh,
                                      i32 %px, i32 %py, i32 %n, i32 %px_tr, i32 %px_bl,
                                      ptr %above, ptr %left) {
entry:
  %tl_w = tail call i32 @build_intra_refs_wh(ptr %buf, i32 %stride, i32 %bw, i32 %bh, i32 %px, i32 %py, i32 %n, i32 %n, i32 %px_tr, i32 %px_bl, ptr %above, ptr %left)
  ret i32 %tl_w
}

define private i32 @build_intra_refs_wh(ptr %buf, i32 %stride, i32 %bw, i32 %bh,
                                         i32 %px, i32 %py, i32 %tw, i32 %th, i32 %px_tr, i32 %px_bl,
                                         ptr %above, ptr %left) {
entry:
  %n = call i32 @llvm.smax.i32(i32 %tw, i32 %th)
  %has_top  = icmp sgt i32 %py, 0
  %has_left = icmp sgt i32 %px, 0
  %n2 = shl i32 %n, 1
  %n2_64 = sext i32 %n2 to i64

  ; 1. Load left if has_left
  br i1 %has_left, label %load_left, label %after_left

load_left:
  %pxm1 = sub i32 %px, 1
  %n_plus_bl = add i32 %th, %px_bl
  %ly_cl0 = sub i32 %n_plus_bl, 1
  %bhm1 = sub i32 %bh, 1
  br label %left_loop

left_loop:
  %ly = phi i32 [ 0, %load_left ], [ %ly_n, %left_body ]
  %ld = icmp sge i32 %ly, %n2
  br i1 %ld, label %after_left, label %left_body

left_body:
  %ly_c = call i32 @min_i32(i32 %ly, i32 %ly_cl0)
  %cy0 = add i32 %py, %ly_c
  %cy = call i32 @min_i32(i32 %cy0, i32 %bhm1)
  %lrow = mul i32 %cy, %stride
  %loff = add i32 %lrow, %pxm1
  %loff64 = sext i32 %loff to i64
  %pl = getelementptr inbounds i8, ptr %buf, i64 %loff64
  %lv = load i8, ptr %pl, align 1
  %ly64 = sext i32 %ly to i64
  %pla = getelementptr inbounds i8, ptr %left, i64 %ly64
  store i8 %lv, ptr %pla, align 1
  %ly_n = add i32 %ly, 1
  br label %left_loop

after_left:
  ; 2. Load top if has_top, else fill above with (has_left ? left[0] : 127)
  br i1 %has_top, label %load_top, label %fill_top

fill_top:
  %l0_8 = load i8, ptr %left, align 1
  %top_fill = select i1 %has_left, i8 %l0_8, i8 127
  call void @llvm.memset.p0.i64(ptr align 1 %above, i8 %top_fill, i64 %n2_64, i1 false)
  br i1 %has_left, label %ret_l0, label %fill_left_129

ret_l0:
  %l0_32 = zext i8 %l0_8 to i32
  ret i32 %l0_32

fill_left_129:
  call void @llvm.memset.p0.i64(ptr align 1 %left, i8 -127, i64 %n2_64, i1 false) ; 129
  ret i32 128

load_top:
  %pym1 = sub i32 %py, 1
  %trow_off = mul i32 %pym1, %stride
  %bwm1 = sub i32 %bw, 1
  %n_plus_tr = add i32 %tw, %px_tr
  %max_tx = sub i32 %n_plus_tr, 1
  br label %top_loop

top_loop:
  %tx = phi i32 [ 0, %load_top ], [ %tx_n, %top_body ]
  %td = icmp sge i32 %tx, %n2
  br i1 %td, label %after_top, label %top_body

top_body:
  %tx_cl = call i32 @min_i32(i32 %tx, i32 %max_tx)
  %cx0 = add i32 %px, %tx_cl
  %cx = call i32 @min_i32(i32 %cx0, i32 %bwm1)
  %toff = add i32 %trow_off, %cx
  %toff64 = sext i32 %toff to i64
  %pt = getelementptr inbounds i8, ptr %buf, i64 %toff64
  %tv = load i8, ptr %pt, align 1
  %tx64 = sext i32 %tx to i64
  %pa = getelementptr inbounds i8, ptr %above, i64 %tx64
  store i8 %tv, ptr %pa, align 1
  %tx_n = add i32 %tx, 1
  br label %top_loop

after_top:
  br i1 %has_left, label %load_tl, label %fill_left_a0

fill_left_a0:
  %a0_8 = load i8, ptr %above, align 1
  call void @llvm.memset.p0.i64(ptr align 1 %left, i8 %a0_8, i64 %n2_64, i1 false)
  %a0_32 = zext i8 %a0_8 to i32
  ret i32 %a0_32

load_tl:
  %pxm1_tl = sub i32 %px, 1
  %tl_o = add i32 %trow_off, %pxm1_tl
  %tl_o64 = sext i32 %tl_o to i64
  %ptl = getelementptr inbounds i8, ptr %buf, i64 %tl_o64
  %tl8 = load i8, ptr %ptl, align 1
  %tl_v = zext i8 %tl8 to i32
  ret i32 %tl_v
}

define private i32 @build_intra_refs_wh_mrl(ptr %buf, i32 %stride, i32 %bw, i32 %bh,
                                             i32 %px, i32 %py, i32 %tw, i32 %th, i32 %px_tr, i32 %px_bl,
                                             ptr %above, ptr %left, i32 %mrl_idx, i32 %at_sb_top) {
entry:
  %n0 = add i32 %tw, %th
  %mrl2 = shl i32 %mrl_idx, 1
  %n2 = add i32 %n0, %mrl2
  %n2_64 = sext i32 %n2 to i64
  %has_top  = icmp sgt i32 %py, 0
  %has_left = icmp sgt i32 %px, 0
  %bwm1 = sub i32 %bw, 1
  %bhm1 = sub i32 %bh, 1
  %px_l0 = sub i32 %px, 1
  %px_l1 = sub i32 %px_l0, %mrl_idx
  %px_l  = call i32 @llvm.smax.i32(i32 %px_l1, i32 0)
  %at_sbt_b = icmp ne i32 %at_sb_top, 0
  %py_t0 = sub i32 %py, 1
  %py_t1 = sub i32 %py_t0, %mrl_idx
  %py_t2 = select i1 %at_sbt_b, i32 %py_t0, i32 %py_t1
  %py_t  = call i32 @llvm.smax.i32(i32 %py_t2, i32 0)
  %trow_off = mul i32 %py_t, %stride
  br i1 %has_left, label %load_left, label %after_left

load_left:
  %n_plus_bl  = add i32 %th, %px_bl
  %ly_cl0     = sub i32 %n_plus_bl, 1
  br label %left_loop

left_loop:
  %ly = phi i32 [ 0, %load_left ], [ %ly_n, %left_body ]
  %ld = icmp sge i32 %ly, %n2
  br i1 %ld, label %after_left, label %left_body

left_body:
  %ly_c = call i32 @min_i32(i32 %ly, i32 %ly_cl0)
  %cy0 = add i32 %py, %ly_c
  %cy = call i32 @min_i32(i32 %cy0, i32 %bhm1)
  %lrow = mul i32 %cy, %stride
  %loff = add i32 %lrow, %px_l
  %loff64 = sext i32 %loff to i64
  %pl = getelementptr inbounds i8, ptr %buf, i64 %loff64
  %lv = load i8, ptr %pl, align 1
  %ly64 = sext i32 %ly to i64
  %pla = getelementptr inbounds i8, ptr %left, i64 %ly64
  store i8 %lv, ptr %pla, align 1
  %ly_n = add i32 %ly, 1
  br label %left_loop

after_left:
  br i1 %has_top, label %load_top, label %fill_top

fill_top:
  %l0_8 = load i8, ptr %left, align 1
  %top_fill = select i1 %has_left, i8 %l0_8, i8 127
  call void @llvm.memset.p0.i64(ptr align 1 %above, i8 %top_fill, i64 %n2_64, i1 false)
  br i1 %has_left, label %fill_diag_l0, label %fill_left_129

fill_diag_l0:
  %l0_32 = zext i8 %l0_8 to i32
  br label %fill_neg

fill_left_129:
  call void @llvm.memset.p0.i64(ptr align 1 %left, i8 -127, i64 %n2_64, i1 false)
  br label %fill_neg

load_top:
  %n_plus_tr  = add i32 %tw, %px_tr
  %max_tx     = sub i32 %n_plus_tr, 1
  br label %top_loop

top_loop:
  %tx = phi i32 [ 0, %load_top ], [ %tx_n, %top_body ]
  %td = icmp sge i32 %tx, %n2
  br i1 %td, label %after_top, label %top_body

top_body:
  %tx_cl = call i32 @min_i32(i32 %tx, i32 %max_tx)
  %cx0 = add i32 %px, %tx_cl
  %cx = call i32 @min_i32(i32 %cx0, i32 %bwm1)
  %toff = add i32 %trow_off, %cx
  %toff64 = sext i32 %toff to i64
  %pt = getelementptr inbounds i8, ptr %buf, i64 %toff64
  %tv = load i8, ptr %pt, align 1
  %tx64 = sext i32 %tx to i64
  %pa = getelementptr inbounds i8, ptr %above, i64 %tx64
  store i8 %tv, ptr %pa, align 1
  %tx_n = add i32 %tx, 1
  br label %top_loop

after_top:
  br i1 %has_left, label %load_tl, label %fill_left_a0

fill_left_a0:
  %a0_8 = load i8, ptr %above, align 1
  call void @llvm.memset.p0.i64(ptr align 1 %left, i8 %a0_8, i64 %n2_64, i1 false)
  %a0_32 = zext i8 %a0_8 to i32
  br label %fill_neg

load_tl:
  %tl_o = add i32 %trow_off, %px_l
  %tl_o64 = sext i32 %tl_o to i64
  %ptl = getelementptr inbounds i8, ptr %buf, i64 %tl_o64
  %tl8 = load i8, ptr %ptl, align 1
  %tl_v = zext i8 %tl8 to i32
  br label %load_neg_loop

load_neg_loop:
  %ni = phi i32 [ 1, %load_tl ], [ %ni_n, %load_neg_b ]
  %nd = icmp sgt i32 %ni, %mrl_idx
  br i1 %nd, label %ret_tl, label %load_neg_b

load_neg_b:
  %ax0 = sub i32 %px, %ni
  %ax  = call i32 @llvm.smax.i32(i32 %ax0, i32 0)
  %ao  = add i32 %trow_off, %ax
  %ao64 = sext i32 %ao to i64
  %pa_n = getelementptr inbounds i8, ptr %buf, i64 %ao64
  %av_n = load i8, ptr %pa_n, align 1
  %nidx = sub i32 0, %ni
  %nidx64 = sext i32 %nidx to i64
  %pan = getelementptr inbounds i8, ptr %above, i64 %nidx64
  store i8 %av_n, ptr %pan, align 1
  %ly0 = sub i32 %py, %ni
  %ly1 = select i1 %at_sbt_b, i32 %py_t, i32 %ly0
  %ly_m = call i32 @llvm.smax.i32(i32 %ly1, i32 0)
  %lro = mul i32 %ly_m, %stride
  %lo  = add i32 %lro, %px_l
  %lo64 = sext i32 %lo to i64
  %pl_n = getelementptr inbounds i8, ptr %buf, i64 %lo64
  %lv_n = load i8, ptr %pl_n, align 1
  %pln = getelementptr inbounds i8, ptr %left, i64 %nidx64
  store i8 %lv_n, ptr %pln, align 1
  %ni_n = add nuw nsw i32 %ni, 1
  br label %load_neg_loop

fill_neg:
  %fn_tl = phi i32 [ %l0_32, %fill_diag_l0 ], [ 128, %fill_left_129 ], [ %a0_32, %fill_left_a0 ]
  %fn_8  = trunc i32 %fn_tl to i8
  br label %fn_loop

fn_loop:
  %fi = phi i32 [ 1, %fill_neg ], [ %fi_n, %fn_body ]
  %fd = icmp sgt i32 %fi, %mrl_idx
  br i1 %fd, label %ret_tl, label %fn_body

fn_body:
  %fidx = sub i32 0, %fi
  %fidx64 = sext i32 %fidx to i64
  %paf = getelementptr inbounds i8, ptr %above, i64 %fidx64
  %plf = getelementptr inbounds i8, ptr %left, i64 %fidx64
  store i8 %fn_8, ptr %paf, align 1
  store i8 %fn_8, ptr %plf, align 1
  %fi_n = add nuw nsw i32 %fi, 1
  br label %fn_loop

ret_tl:
  %tl_fin = phi i32 [ %tl_v, %load_neg_loop ], [ %fn_tl, %fn_loop ]
  ret i32 %tl_fin
}

define private void @avm_v15_intra_pred_luma_mrl(ptr %buf, i32 %stride, i32 %bw, i32 %bh,
                                                 i32 %px, i32 %py, i32 %tw, i32 %th,
                                                 i32 %px_tr, i32 %px_bl,
                                                 ptr %dst, i32 %dst_str, i32 %mode_p,
                                                 i32 %ht, i32 %hl, ptr %above, ptr %left, i32 %at_sb_top) {
entry:
  %mrl0 = lshr i32 %mode_p, 22
  %mrl_idx = and i32 %mrl0, 3
  %mm0 = lshr i32 %mode_p, 24
  %mmrl = and i32 %mm0, 1
  %has_mrl = icmp sgt i32 %mrl_idx, 0
  %is_sq = icmp eq i32 %tw, %th
  br i1 %has_mrl, label %mrl_path, label %std_path

std_path:
  %tl_s = call i32 @build_intra_refs_wh(ptr %buf, i32 %stride, i32 %bw, i32 %bh, i32 %px, i32 %py, i32 %tw, i32 %th, i32 %px_tr, i32 %px_bl, ptr %above, ptr %left)
  %dip0 = lshr i32 %mode_p, 26
  %dip_f = and i32 %dip0, 63
  %is_dip = icmp ne i32 %dip_f, 0
  br i1 %is_dip, label %std_dip, label %chk_std_sq
std_dip:
  %dip_m = sub i32 %dip_f, 1
  call void @avm_v15_dip_pred_wh_8bit(ptr %dst, i32 %dst_str, ptr %above, ptr %left, i32 %tl_s, i32 %tw, i32 %th, i32 %dip_m)
  ret void
chk_std_sq:
  br i1 %is_sq, label %std_sq, label %std_rc
std_sq:
  call void @avm_v15_intra_pred_8bit(ptr %dst, i32 %dst_str, ptr %above, ptr %left, i32 %tl_s, i32 %tw, i32 %mode_p, i32 %ht, i32 %hl)
  ret void
std_rc:
  call void @avm_v15_intra_pred_rect_8bit(ptr %dst, i32 %dst_str, ptr %above, ptr %left, i32 %tl_s, i32 %tw, i32 %th, i32 %mode_p, i32 %ht, i32 %hl)
  ret void

mrl_path:
  %above_m = getelementptr inbounds i8, ptr %above, i64 4
  %left_m  = getelementptr inbounds i8, ptr %left, i64 4
  %tl_m = call i32 @build_intra_refs_wh_mrl(ptr %buf, i32 %stride, i32 %bw, i32 %bh, i32 %px, i32 %py, i32 %tw, i32 %th, i32 %px_tr, i32 %px_bl, ptr %above_m, ptr %left_m, i32 %mrl_idx, i32 %at_sb_top)
  br i1 %is_sq, label %mrl_sq, label %mrl_rc
mrl_sq:
  call void @avm_v15_intra_pred_8bit(ptr %dst, i32 %dst_str, ptr %above_m, ptr %left_m, i32 %tl_m, i32 %tw, i32 %mode_p, i32 %ht, i32 %hl)
  br label %chk_mmrl
mrl_rc:
  call void @avm_v15_intra_pred_rect_8bit(ptr %dst, i32 %dst_str, ptr %above_m, ptr %left_m, i32 %tl_m, i32 %tw, i32 %th, i32 %mode_p, i32 %ht, i32 %hl)
  br label %chk_mmrl

chk_mmrl:
  %mm_nz = icmp ne i32 %mmrl, 0
  %w_gt4 = icmp sgt i32 %tw, 4
  %h_gt4 = icmp sgt i32 %th, 4
  %not_4x4 = or i1 %w_gt4, %h_gt4
  %do_mmrl = and i1 %mm_nz, %not_4x4
  br i1 %do_mmrl, label %run_mmrl, label %done

run_mmrl:
  %tmp64 = alloca [4096 x i8], align 16
  %tl_0 = call i32 @build_intra_refs_wh(ptr %buf, i32 %stride, i32 %bw, i32 %bh, i32 %px, i32 %py, i32 %tw, i32 %th, i32 %px_tr, i32 %px_bl, ptr %above, ptr %left)
  %mp_00 = and i32 %mode_p, 12713983
  %mp_0  = or i32 %mp_00, 33554432
  br i1 %is_sq, label %mm_sq, label %mm_rc
mm_sq:
  call void @avm_v15_intra_pred_8bit(ptr %tmp64, i32 %tw, ptr %above, ptr %left, i32 %tl_0, i32 %tw, i32 %mp_0, i32 %ht, i32 %hl)
  br label %avg_y
mm_rc:
  call void @avm_v15_intra_pred_rect_8bit(ptr %tmp64, i32 %tw, ptr %above, ptr %left, i32 %tl_0, i32 %tw, i32 %th, i32 %mp_0, i32 %ht, i32 %hl)
  br label %avg_y

avg_y:
  %ay = phi i32 [ 0, %mm_sq ], [ 0, %mm_rc ], [ %ay_n, %avg_yl ]
  %ayd = icmp sge i32 %ay, %th
  br i1 %ayd, label %done, label %avg_x

avg_x:
  %ax = phi i32 [ 0, %avg_y ], [ %ax_n, %avg_xb ]
  %axd = icmp sge i32 %ax, %tw
  br i1 %axd, label %avg_yl, label %avg_xb

avg_xb:
  %doff0 = mul i32 %ay, %dst_str
  %doff  = add i32 %doff0, %ax
  %doff64 = sext i32 %doff to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %doff64
  %toff0 = mul i32 %ay, %tw
  %toff  = add i32 %toff0, %ax
  %toff64 = sext i32 %toff to i64
  %pt = getelementptr inbounds i8, ptr %tmp64, i64 %toff64
  %dv8 = load i8, ptr %pd, align 1
  %tv8 = load i8, ptr %pt, align 1
  %dv = zext i8 %dv8 to i32
  %tv = zext i8 %tv8 to i32
  %av0 = add i32 %dv, %tv
  %av1 = add i32 %av0, 1
  %av  = lshr i32 %av1, 1
  %av8 = trunc i32 %av to i8
  store i8 %av8, ptr %pd, align 1
  %ax_n = add nuw nsw i32 %ax, 1
  br label %avg_x

avg_yl:
  %ay_n = add nuw nsw i32 %ay, 1
  br label %avg_y

done:
  ret void
}

; Copy in-bounds sub-rectangle [0..cw, 0..ch] from temp (stride n) to dst (stride dst_stride)
define private void @copy_clipped_blk(ptr %dst, i32 %dst_stride, ptr %src, i32 %n, i32 %cw, i32 %ch) {
entry:
  %cw64 = sext i32 %cw to i64
  br label %loop
loop:
  %y = phi i32 [ 0, %entry ], [ %y_n, %body ]
  %done = icmp sge i32 %y, %ch
  br i1 %done, label %exit, label %body
body:
  %doff = mul i32 %y, %dst_stride
  %doff64 = sext i32 %doff to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %doff64
  %soff = mul i32 %y, %n
  %soff64 = sext i32 %soff to i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %soff64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %cw64, i1 false)
  %y_n = add i32 %y, 1
  br label %loop
exit:
  ret void
}

; Helper: decode one 64x64 intra unit inside a 128x128/128x64/64x128/256x256/256x128/128x256 coding block
; uv_rect: 0=64x64 chroma, 1=64x32 chroma (128x64 luma), 2=32x64 chroma (64x128 luma)
; uv_flags: bit0=read U/V MSAC coeffs into dq_u/dq_v, bit1=reconstruct U/V (CfL or intra) + IDCT
define private void @avm_v15_intra_recon_64(ptr %ctx, ptr %m, i32 %u_row, i32 %u_col,
                                           i32 %y_mode_p, i32 %uv_mode_p, i32 %uv_flags, i32 %v_sub_tx, i32 %uv_rect,
                                           ptr %dq_u_save, ptr %dq_v_save, ptr %eob_uv_pair) {
entry:
  %dq    = alloca [4096 x i32], align 16
  %above = alloca [144 x i8], align 16
  %left  = alloca [144 x i8], align 16
  %tmpb  = alloca [8192 x i8], align 16

  %f34 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %f41 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 41
  %f42 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 42
  %f43 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 43
  %f44 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 44
  %f45 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 45
  %w = load i32, ptr %f34, align 4
  %h = load i32, ptr %f35, align 4
  %ys = load i32, ptr %f41, align 4
  %uvs = load i32, ptr %f42, align 4
  %ybuf = load ptr, ptr %f43, align 4
  %ubuf = load ptr, ptr %f44, align 4
  %vbuf = load ptr, ptr %f45, align 4

  ; Luma 64x64 unit (tx_idx=4, is_inter=2 -> intra + is_sub_tx=1)
  %px = shl i32 %u_col, 2
  %py = shl i32 %u_row, 2
  %ht = icmp sgt i32 %py, 0
  %hl = icmp sgt i32 %px, 0
  %hti = zext i1 %ht to i32
  %hli = zext i1 %hl to i32
  %px_tr_y = call i32 @calc_px_top_right(ptr %ctx, i32 %u_row, i32 %u_col, i32 16, i32 0, i32 %px, i32 %w, i32 64)
  %px_bl_y = call i32 @calc_px_bottom_left(ptr %ctx, i32 %u_row, i32 %u_col, i32 16, i32 0, i32 %py, i32 %h, i32 64)
  %tl_y = call i32 @build_intra_refs(ptr %ybuf, i32 %ys, i32 %w, i32 %h, i32 %px, i32 %py, i32 64, i32 %px_tr_y, i32 %px_bl_y, ptr %above, ptr %left)
  %yoff0 = mul i32 %py, %ys
  %yoff  = add i32 %yoff0, %px
  %yoff64 = sext i32 %yoff to i64
  %ydst0 = getelementptr inbounds i8, ptr %ybuf, i64 %yoff64
  %y_px_end = add i32 %px, 64
  %y_py_end = add i32 %py, 64
  %y_oob_x = icmp sgt i32 %y_px_end, %w
  %y_oob_y = icmp sgt i32 %y_py_end, %h
  %y_clip  = or i1 %y_oob_x, %y_oob_y
  %ydst    = select i1 %y_clip, ptr %tmpb, ptr %ydst0
  %ystr    = select i1 %y_clip, i32 64, i32 %ys
  call void @avm_v15_intra_pred_8bit(ptr %ydst, i32 %ystr, ptr %above, ptr %left, i32 %tl_y, i32 64, i32 %y_mode_p, i32 %hti, i32 %hli)
  %eob_y = call i32 @avm_v15_decode_txb_ex(ptr %ctx, ptr %m, i32 0, i32 %u_row, i32 %u_col, i32 4, ptr %dq, i32 2, ptr null)
  %ynz = icmp sgt i32 %eob_y, 0
  br i1 %ynz, label %idct_y, label %after_idct_y

idct_y:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %ydst, i32 %ystr, i32 4)
  br label %after_idct_y

after_idct_y:
  br i1 %y_clip, label %copy_y_clip, label %mark_u64

copy_y_clip:
  %ycw0 = sub i32 %w, %px
  %ych0 = sub i32 %h, %py
  %ycw = call i32 @min_i32(i32 64, i32 %ycw0)
  %ych = call i32 @min_i32(i32 64, i32 %ych0)
  call void @copy_clipped_blk(ptr %ydst0, i32 %ys, ptr %tmpb, i32 64, i32 %ycw, i32 %ych)
  br label %mark_u64

mark_u64:
  call void @avm_v15_mark_coded_and_dc(ptr %ctx, i32 %u_row, i32 %u_col, i32 4, i32 0)
  %uv_rd_bit = and i32 %uv_flags, 1
  %uv_rd_b   = icmp ne i32 %uv_rd_bit, 0
  br i1 %uv_rd_b, label %rd_uv_coeffs, label %chk_recon_uv

rd_uv_coeffs:
  %uv_row_r = lshr i32 %u_row, 1
  %uv_col_r = lshr i32 %u_col, 1
  %eob_u_r = call i32 @avm_v15_decode_txb_ex(ptr %ctx, ptr %m, i32 1, i32 %uv_row_r, i32 %uv_col_r, i32 4, ptr %dq_u_save, i32 0, ptr null)
  %eob_v_r = call i32 @avm_v15_decode_txb_ex(ptr %ctx, ptr %m, i32 2, i32 %uv_row_r, i32 %uv_col_r, i32 4, ptr %dq_v_save, i32 %v_sub_tx, ptr null)
  %p_eu_s = getelementptr inbounds i32, ptr %eob_uv_pair, i64 0
  %p_ev_s = getelementptr inbounds i32, ptr %eob_uv_pair, i64 1
  store i32 %eob_u_r, ptr %p_eu_s, align 4
  store i32 %eob_v_r, ptr %p_ev_s, align 4
  br label %chk_recon_uv

chk_recon_uv:
  %uv_rc_bit = and i32 %uv_flags, 2
  %uv_rc_b   = icmp ne i32 %uv_rc_bit, 0
  br i1 %uv_rc_b, label %dec_uv, label %exit

dec_uv:
  %u_row_top = and i32 %u_row, -32
  %u_col_top = and i32 %u_col, -32
  %uv_row = lshr i32 %u_row_top, 1
  %uv_col = lshr i32 %u_col_top, 1
  %upx = shl i32 %uv_col, 2
  %upy = shl i32 %uv_row, 2
  %uw  = lshr i32 %w, 1
  %uh  = lshr i32 %h, 1
  %uht = icmp sgt i32 %upy, 0
  %uhl = icmp sgt i32 %upx, 0
  %uhti = zext i1 %uht to i32
  %uhli = zext i1 %uhl to i32
  %is_ur1 = icmp eq i32 %uv_rect, 1
  %is_ur2 = icmp eq i32 %uv_rect, 2
  %is_ur_nz = icmp ne i32 %uv_rect, 0
  %ubw_px = select i1 %is_ur2, i32 32, i32 64
  %ubh_px = select i1 %is_ur1, i32 32, i32 64
  %ubw_mi = select i1 %is_ur2, i32 16, i32 32
  %ubh_mi = select i1 %is_ur1, i32 16, i32 32
  %px_tr_uv = call i32 @calc_px_top_right(ptr %ctx, i32 %u_row_top, i32 %u_col_top, i32 %ubw_mi, i32 1, i32 %upx, i32 %uw, i32 %ubw_px)
  %px_bl_uv = call i32 @calc_px_bottom_left(ptr %ctx, i32 %u_row_top, i32 %u_col_top, i32 %ubh_mi, i32 1, i32 %upy, i32 %uh, i32 %ubh_px)
  %u_px_end = add i32 %upx, %ubw_px
  %u_py_end = add i32 %upy, %ubh_px
  %u_oob_x = icmp sgt i32 %u_px_end, %uw
  %u_oob_y = icmp sgt i32 %u_py_end, %uh
  %u_clip  = or i1 %u_oob_x, %u_oob_y
  %ucw0 = sub i32 %uw, %upx
  %uch0 = sub i32 %uh, %upy
  %ucw = call i32 @min_i32(i32 %ubw_px, i32 %ucw0)
  %uch = call i32 @min_i32(i32 %ubh_px, i32 %uch0)
  %is_64x32 = zext i1 %is_ur1 to i32

  %uoff0 = mul i32 %upy, %uvs
  %uoff  = add i32 %uoff0, %upx
  %uoff64 = sext i32 %uoff to i64
  %udst0 = getelementptr inbounds i8, ptr %ubuf, i64 %uoff64
  %vdst0 = getelementptr inbounds i8, ptr %vbuf, i64 %uoff64
  %tmp_v64 = getelementptr inbounds [8192 x i8], ptr %tmpb, i64 0, i64 4096
  %udst  = select i1 %u_clip, ptr %tmpb, ptr %udst0
  %vdst  = select i1 %u_clip, ptr %tmp_v64, ptr %vdst0
  %ustr  = select i1 %u_clip, i32 %ubw_px, i32 %uvs

  %uvm64 = and i32 %uv_mode_p, 255
  %is_cfl_64 = icmp eq i32 %uvm64, 13
  br i1 %is_cfl_64, label %cfl_uv_64, label %std_u_64

cfl_uv_64:
  %f49_c64 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sbm_c64 = load i32, ptr %f49_c64, align 4
  %f63_c64 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 63
  %cfl_pk64 = load i32, ptr %f63_c64, align 4
  %cfl_tp64r = lshr i32 %cfl_pk64, 16
  %cfl_tp64  = and i32 %cfl_tp64r, 255
  %mh_dir64  = lshr i32 %cfl_pk64, 24
  %cfl_au640 = and i32 %cfl_pk64, 255
  %cfl_au64  = sub i32 %cfl_au640, 8
  %cfl_av640 = lshr i32 %cfl_pk64, 8
  %cfl_av641 = and i32 %cfl_av640, 255
  %cfl_av64  = sub i32 %cfl_av641, 8
  %cfl_ypx64 = shl i32 %u_col_top, 2
  %cfl_ypy64 = shl i32 %u_row_top, 2
  %cfl_yo640 = mul i32 %cfl_ypy64, %ys
  %cfl_yo64  = add i32 %cfl_yo640, %cfl_ypx64
  %cfl_yo64s = sext i32 %cfl_yo64 to i64
  %cfl_yb64  = getelementptr inbounds i8, ptr %ybuf, i64 %cfl_yo64s
  %cfl_ts640 = and i32 %u_row_top, %sbm_c64
  %cfl_ts64b = icmp eq i32 %cfl_ts640, 0
  %cfl_tsi64 = zext i1 %cfl_ts64b to i32
  %is_mh64   = icmp eq i32 %cfl_tp64, 2
  br i1 %is_mh64, label %cfl_mh_64, label %cfl_std_64

cfl_mh_64:
  %p_f75_mh64 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %f75_mh64   = load i32, ptr %p_f75_mh64, align 4
  %cflds_mh64_0 = lshr i32 %f75_mh64, 12
  %cflds_mh64_1 = and i32 %cflds_mh64_0, 3
  %cflds_mh64_s = shl i32 %cflds_mh64_1, 2
  %mh_arg64     = or i32 %mh_dir64, %cflds_mh64_s
  call void @avm_v15_cfl_mh_pred_8bit(ptr %cfl_yb64, i32 %ys, ptr %udst, ptr %vdst, i32 %ustr, ptr %udst0, ptr %vdst0, i32 %uvs, i32 %ubw_px, i32 %ubh_px, i32 %ucw, i32 %uch, i32 %uhti, i32 %uhli, i32 %cfl_tsi64, i32 %px_tr_uv, i32 %px_bl_uv, i32 %mh_arg64)
  br label %txb_u_64

cfl_std_64:
  %p_f75_c64 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %f75_c64   = load i32, ptr %p_f75_c64, align 4
  %cflds64_0 = lshr i32 %f75_c64, 12
  %cflds64_1 = and i32 %cflds64_0, 3
  %cflds64_s = shl i32 %cflds64_1, 1
  %cfl_pk64d = or i32 %cfl_tp64, %cflds64_s
  call void @avm_v15_cfl_pred_8bit(ptr %cfl_yb64, i32 %ys, ptr %udst0, ptr %vdst0, i32 %uvs, ptr %udst, ptr %vdst, i32 %ustr, i32 %ubw_px, i32 %ubh_px, i32 %ucw, i32 %uch, i32 %uhti, i32 %uhli, i32 %cfl_tsi64, i32 %cfl_pk64d, i32 %cfl_au64, i32 %cfl_av64)
  br label %txb_u_64

std_u_64:
  ; U plane (64x64, 64x32, or 32x64)
  %tl_u = call i32 @build_intra_refs(ptr %ubuf, i32 %uvs, i32 %uw, i32 %uh, i32 %upx, i32 %upy, i32 64, i32 %px_tr_uv, i32 %px_bl_uv, ptr %above, ptr %left)
  br i1 %is_ur_nz, label %pred_u_rect, label %pred_u_sq
pred_u_rect:
  call void @avm_v15_intra_pred_rect_8bit(ptr %udst, i32 %ustr, ptr %above, ptr %left, i32 %tl_u, i32 %ubw_px, i32 %ubh_px, i32 %uv_mode_p, i32 %uhti, i32 %uhli)
  br label %std_v_64
pred_u_sq:
  call void @avm_v15_intra_pred_8bit(ptr %udst, i32 %ustr, ptr %above, ptr %left, i32 %tl_u, i32 64, i32 %uv_mode_p, i32 %uhti, i32 %uhli)
  br label %std_v_64

std_v_64:
  %tl_v = call i32 @build_intra_refs(ptr %vbuf, i32 %uvs, i32 %uw, i32 %uh, i32 %upx, i32 %upy, i32 64, i32 %px_tr_uv, i32 %px_bl_uv, ptr %above, ptr %left)
  br i1 %is_ur_nz, label %pred_v_rect, label %pred_v_sq
pred_v_rect:
  call void @avm_v15_intra_pred_rect_8bit(ptr %vdst, i32 %ustr, ptr %above, ptr %left, i32 %tl_v, i32 %ubw_px, i32 %ubh_px, i32 %uv_mode_p, i32 %uhti, i32 %uhli)
  br label %txb_u_64
pred_v_sq:
  call void @avm_v15_intra_pred_8bit(ptr %vdst, i32 %ustr, ptr %above, ptr %left, i32 %tl_v, i32 64, i32 %uv_mode_p, i32 %uhti, i32 %uhli)
  br label %txb_u_64

txb_u_64:
  %p_eu_l = getelementptr inbounds i32, ptr %eob_uv_pair, i64 0
  %p_ev_l = getelementptr inbounds i32, ptr %eob_uv_pair, i64 1
  %eob_u_raw = load i32, ptr %p_eu_l, align 4
  %eob_v_raw = load i32, ptr %p_ev_l, align 4
  %eob_u = and i32 %eob_u_raw, 65535
  %eob_v = and i32 %eob_v_raw, 65535
  %unz = icmp sgt i32 %eob_u, 0
  br i1 %unz, label %idct_u, label %after_idct_u

idct_u:
  br i1 %is_ur_nz, label %idct_u_rect, label %idct_u_sq
idct_u_rect:
  call void @avm_v15_idct2d_rect_add_8bit(ptr %dq_u_save, ptr %udst, i32 %ustr, i32 %is_64x32)
  br label %after_idct_u
idct_u_sq:
  call void @avm_v15_idct2d_add_8bit(ptr %dq_u_save, ptr %udst, i32 %ustr, i32 4)
  br label %after_idct_u

after_idct_u:
  br i1 %u_clip, label %copy_u_clip, label %txb_v_64

copy_u_clip:
  call void @copy_clipped_blk(ptr %udst0, i32 %uvs, ptr %tmpb, i32 %ubw_px, i32 %ucw, i32 %uch)
  br label %txb_v_64

txb_v_64:
  %vnz = icmp sgt i32 %eob_v, 0
  br i1 %vnz, label %idct_v, label %after_idct_v

idct_v:
  br i1 %is_ur_nz, label %idct_v_rect, label %idct_v_sq
idct_v_rect:
  call void @avm_v15_idct2d_rect_add_8bit(ptr %dq_v_save, ptr %vdst, i32 %ustr, i32 %is_64x32)
  br label %after_idct_v
idct_v_sq:
  call void @avm_v15_idct2d_add_8bit(ptr %dq_v_save, ptr %vdst, i32 %ustr, i32 4)
  br label %after_idct_v

after_idct_v:
  br i1 %u_clip, label %copy_v_clip, label %exit

copy_v_clip:
  call void @copy_clipped_blk(ptr %vdst0, i32 %uvs, ptr %tmp_v64, i32 %ubw_px, i32 %ucw, i32 %uch)
  br label %exit

exit:
  ret void
}

define void @avm_v15_decode_block_intra(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %dq    = alloca [4096 x i32], align 16
  %dq_v  = alloca [4096 x i32], align 16
  %above = alloca [144 x i8], align 16
  %left  = alloca [144 x i8], align 16
  %tmpb  = alloca [8192 x i8], align 16
  %eob_uv_pair = alloca [2 x i32], align 4

  %f101_db = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  %pm_db   = load i32, ptr %f101_db, align 4
  %is_uv_sdp_db = icmp eq i32 %pm_db, 2
  br i1 %is_uv_sdp_db, label %db_modes, label %db_dq

db_dq:
  %cd_bsl = and i32 %bsl, 255
  %cd_rct = lshr i32 %bsl, 8
  %cd_bm1 = sub i32 %cd_bsl, 1
  %cd_bm1c = call i32 @llvm.smax.i32(i32 %cd_bm1, i32 0)
  %cd_bm2 = sub i32 %cd_bsl, 2
  %cd_bm2c = call i32 @llvm.smax.i32(i32 %cd_bm2, i32 0)
  %cd_bm3 = sub i32 %cd_bsl, 3
  %cd_bm3c = call i32 @llvm.smax.i32(i32 %cd_bm3, i32 0)
  %cd_r1 = icmp eq i32 %cd_rct, 1
  %cd_r2 = icmp eq i32 %cd_rct, 2
  %cd_r3 = icmp eq i32 %cd_rct, 3
  %cd_r4 = icmp eq i32 %cd_rct, 4
  %cd_r5 = icmp eq i32 %cd_rct, 5
  %cd_r6 = icmp eq i32 %cd_rct, 6
  %cd_w0 = select i1 %cd_r2, i32 %cd_bm1c, i32 %cd_bsl
  %cd_w1 = select i1 %cd_r4, i32 %cd_bm2c, i32 %cd_w0
  %cd_wl = select i1 %cd_r6, i32 %cd_bm3c, i32 %cd_w1
  %cd_h0 = select i1 %cd_r1, i32 %cd_bm1c, i32 %cd_bsl
  %cd_h1 = select i1 %cd_r3, i32 %cd_bm2c, i32 %cd_h0
  %cd_hl = select i1 %cd_r5, i32 %cd_bm3c, i32 %cd_h1
  %cd_bw = shl i32 1, %cd_wl
  %cd_bh = shl i32 1, %cd_hl
  call void @avm_v15_decode_sb_ctrl(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %cd_bw, i32 %cd_bh, i32 0, i32 0)
  br label %db_modes

db_modes:
  %modes = call i32 @avm_v15_read_intra_modes(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl)
  %y_mode  = and i32 %modes, 255
  %uvm0    = lshr i32 %modes, 8
  %uv_mode = and i32 %uvm0, 255
  %yad_enc = lshr i32 %modes, 16
  %yad_sh8 = shl i32 %yad_enc, 8
  %y_mode_p0 = or i32 %y_mode, %yad_sh8
  %y_mode_p1 = or i32 %y_mode_p0, 65536 ; bit 16 = luma 4-tap IDIF
  %f75_ibp   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %ite_ibp   = load i32, ptr %f75_ibp, align 4
  %ibp_seq0  = and i32 %ite_ibp, 512
  %ibp_seq_b = icmp ne i32 %ibp_seq0, 0
  %ief_seq0  = and i32 %ite_ibp, 1024
  %ief_seq_b = icmp ne i32 %ief_seq0, 0
  %f81_ibp   = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_vibp  = load i32, ptr %f81_ibp, align 4
  %mrl_ibp0  = lshr i32 %f81_vibp, 1
  %mrl_ibp1  = and i32 %mrl_ibp0, 3
  %mrl_z_b   = icmp eq i32 %mrl_ibp1, 0
  %yad_odd   = and i32 %yad_enc, 1
  %yad_ev_b  = icmp eq i32 %yad_odd, 0
  %y_ibp_0   = and i1 %ibp_seq_b, %mrl_z_b
  %y_ibp_b   = and i1 %y_ibp_0, %yad_ev_b
  %y_ibp_bit = select i1 %y_ibp_b, i32 131072, i32 0
  %y_ief_b   = and i1 %ief_seq_b, %mrl_z_b
  %y_ief_bit = select i1 %y_ief_b, i32 262144, i32 0
  %seq_ibp_b = select i1 %ibp_seq_b, i32 524288, i32 0
  %smt_f81_0 = and i32 %f81_vibp, 8
  %smt_f81_b = icmp ne i32 %smt_f81_0, 0
  %smt_bit   = select i1 %smt_f81_b, i32 1048576, i32 0
  %sml_f81_0 = and i32 %f81_vibp, 16
  %sml_f81_b = icmp ne i32 %sml_f81_0, 0
  %sml_bit   = select i1 %sml_f81_b, i32 2097152, i32 0
  %mrl_sh22  = shl i32 %mrl_ibp1, 22
  %mmrl_f0   = lshr i32 %f81_vibp, 8
  %mmrl_f1   = and i32 %mmrl_f0, 1
  %mmrl_sh24 = shl i32 %mmrl_f1, 24
  %dip_v0    = lshr i32 %f81_vibp, 24
  %dip_v     = and i32 %dip_v0, 255
  %dip_nz    = icmp ne i32 %dip_v, 0
  %dip_m_0   = and i32 %dip_v, 7
  %dip_m_1   = sub i32 %dip_m_0, 1
  %dip_tp_0  = and i32 %dip_v, 16
  %dip_pk_0  = or i32 %dip_tp_0, %dip_m_1
  %dip_pk_1  = add i32 %dip_pk_0, 1
  %dip_f_v   = select i1 %dip_nz, i32 %dip_pk_1, i32 0
  %dip_sh26  = shl i32 %dip_f_v, 26
  %y_mode_p2 = or i32 %y_mode_p1, %y_ibp_bit
  %y_mode_p3 = or i32 %y_mode_p2, %y_ief_bit
  %y_mode_p4 = or i32 %y_mode_p3, %seq_ibp_b
  %y_mode_p5 = or i32 %y_mode_p4, %smt_bit
  %y_mode_p6 = or i32 %y_mode_p5, %sml_bit
  %y_mode_p7 = or i32 %y_mode_p6, %mrl_sh22
  %y_mode_p8 = or i32 %y_mode_p7, %mmrl_sh24
  %y_mode_p  = or i32 %y_mode_p8, %dip_sh26
  %same_uv = icmp eq i32 %uv_mode, %y_mode
  %uv_ad_sh = select i1 %same_uv, i32 %yad_sh8, i32 0
  %uv_mode_p0 = or i32 %uv_mode, %uv_ad_sh
  %uv_dc_b    = icmp eq i32 %uv_mode, 0
  %uv_ibp_b   = and i1 %ibp_seq_b, %uv_dc_b
  %uv_ibp_bit = select i1 %uv_ibp_b, i32 131072, i32 0
  %uv_ief_bit = select i1 %ief_seq_b, i32 262144, i32 0
  %uv_mode_p1 = or i32 %uv_mode_p0, %uv_ibp_bit
  %uv_mode_p2 = or i32 %uv_mode_p1, %uv_ief_bit
  %uv_mode_p3 = or i32 %uv_mode_p2, %seq_ibp_b
  %smtu_f81_0 = and i32 %f81_vibp, 32
  %smtu_f81_b = icmp ne i32 %smtu_f81_0, 0
  %smtu_bit   = select i1 %smtu_f81_b, i32 1048576, i32 0
  %smlu_f81_0 = and i32 %f81_vibp, 64
  %smlu_f81_b = icmp ne i32 %smlu_f81_0, 0
  %smlu_bit   = select i1 %smlu_f81_b, i32 2097152, i32 0
  %uv_mode_p4 = or i32 %uv_mode_p3, %smtu_bit
  %uv_mode_p  = or i32 %uv_mode_p4, %smlu_bit

  ; For 128x128/128x64/64x128 (bsl=5) and 256x256/256x128/128x256 (bsl=6), tile into 64x64 units
  %bsl_d = and i32 %bsl, 255
  %rect_d = lshr i32 %bsl, 8
  %is_big = icmp sge i32 %bsl_d, 5
  br i1 %is_uv_sdp_db, label %sdp_uv_prep, label %chk_big_y

sdp_uv_prep:
  %f34_su = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35_su = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %f41_su = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 41
  %f42_su = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 42
  %f43_su = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 43
  %f44_su = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 44
  %f45_su = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 45
  %f50_su = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  %w_su   = load i32, ptr %f34_su, align 4
  %h_su   = load i32, ptr %f35_su, align 4
  %ys_su  = load i32, ptr %f41_su, align 4
  %uvs_su = load i32, ptr %f42_su, align 4
  %ybuf_su = load ptr, ptr %f43_su, align 4
  %ubuf_su = load ptr, ptr %f44_su, align 4
  %vbuf_su = load ptr, ptr %f45_su, align 4
  %r0_su  = load i32, ptr %f50_su, align 4
  %hp7_su = add i32 %h_su, 7
  %hmpx_su = and i32 %hp7_su, -8
  %bsl_m1_su0 = sub i32 %bsl_d, 1
  %bsl_m1_sun = icmp slt i32 %bsl_m1_su0, 0
  %bsl_m1_su = select i1 %bsl_m1_sun, i32 0, i32 %bsl_m1_su0
  %bsl_m2_su0 = sub i32 %bsl_d, 2
  %bsl_m2_sun = icmp slt i32 %bsl_m2_su0, 0
  %bsl_m2_su = select i1 %bsl_m2_sun, i32 0, i32 %bsl_m2_su0
  %bsl_m3_su0 = sub i32 %bsl_d, 3
  %bsl_m3_sun = icmp slt i32 %bsl_m3_su0, 0
  %bsl_m3_su = select i1 %bsl_m3_sun, i32 0, i32 %bsl_m3_su0
  %su_r1 = icmp eq i32 %rect_d, 1
  %su_r2 = icmp eq i32 %rect_d, 2
  %su_r3 = icmp eq i32 %rect_d, 3
  %su_r4 = icmp eq i32 %rect_d, 4
  %su_r5 = icmp eq i32 %rect_d, 5
  %su_r6 = icmp eq i32 %rect_d, 6
  %bwsh_su0 = select i1 %su_r2, i32 %bsl_m1_su, i32 %bsl_d
  %bwsh_su1 = select i1 %su_r4, i32 %bsl_m2_su, i32 %bwsh_su0
  %bwsh_su  = select i1 %su_r6, i32 %bsl_m3_su, i32 %bwsh_su1
  %bhsh_su0 = select i1 %su_r1, i32 %bsl_m1_su, i32 %bsl_d
  %bhsh_su1 = select i1 %su_r3, i32 %bsl_m2_su, i32 %bhsh_su0
  %bhsh_su  = select i1 %su_r5, i32 %bsl_m3_su, i32 %bhsh_su1
  %bwmi_su  = shl i32 1, %bwsh_su
  %bhmi_su  = shl i32 1, %bhsh_su
  br label %chk_uv

chk_big_y:
  br i1 %is_big, label %big_init, label %small_blk

big_init:
  %f36_b = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37_b = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %mic_b = load i32, ptr %f36_b, align 4
  %mir_b = load i32, ptr %f37_b, align 4
  %bsl_dm1 = sub i32 %bsl_d, 1
  %is_rd1 = icmp eq i32 %rect_d, 1
  %is_rd2 = icmp eq i32 %rect_d, 2
  %bw_shd = select i1 %is_rd2, i32 %bsl_dm1, i32 %bsl_d
  %bh_shd = select i1 %is_rd1, i32 %bsl_dm1, i32 %bsl_d
  %bw_b  = shl i32 1, %bw_shd
  %bh_b  = shl i32 1, %bh_shd
  %rem_hb = sub i32 %mir_b, %mi_row
  %rem_wb = sub i32 %mic_b, %mi_col
  %max_hb = call i32 @min_i32(i32 %bh_b, i32 %rem_hb)
  %max_wb = call i32 @min_i32(i32 %bw_b, i32 %rem_wb)
  %is_256 = icmp eq i32 %bsl_d, 6
  %v_sub_b = select i1 %is_256, i32 2, i32 0
  %uv_rect_b = select i1 %is_256, i32 0, i32 %rect_d
  br label %r128_loop

r128_loop:
  %r128 = phi i32 [ 0, %big_init ], [ %r128_n, %r128_latch ]
  %r128_d = icmp sge i32 %r128, %max_hb
  br i1 %r128_d, label %exit, label %c128_init

c128_init:
  %r128_p32 = add i32 %r128, 32
  %r64_end = call i32 @min_i32(i32 %r128_p32, i32 %max_hb)
  br label %c128_loop

c128_loop:
  %c128 = phi i32 [ 0, %c128_init ], [ %c128_n, %c128_latch ]
  %c128_d = icmp sge i32 %c128, %max_wb
  br i1 %c128_d, label %r128_latch, label %r64_init

r64_init:
  %c128_p32 = add i32 %c128, 32
  %c64_end = call i32 @min_i32(i32 %c128_p32, i32 %max_wb)
  br label %r64_loop

r64_loop:
  %r64 = phi i32 [ %r128, %r64_init ], [ %r64_n, %r64_latch ]
  %r64_d = icmp sge i32 %r64, %r64_end
  br i1 %r64_d, label %c128_latch, label %c64_loop

c64_loop:
  %c64 = phi i32 [ %c128, %r64_loop ], [ %c64_n, %c64_body ]
  %c64_d = icmp sge i32 %c64, %c64_end
  br i1 %c64_d, label %r64_latch, label %c64_body

c64_body:
  %ur = add i32 %mi_row, %r64
  %uc = add i32 %mi_col, %c64
  %rc_or = or i32 %r64, %c64
  %rc_16 = and i32 %rc_or, 16
  %uv_rd = icmp eq i32 %rc_16, 0
  %r64_next = add i32 %r64, 16
  %c64_next = add i32 %c64, 16
  %uv_rc_r = icmp sge i32 %r64_next, %r64_end
  %uv_rc_c = icmp sge i32 %c64_next, %c64_end
  %uv_rc   = and i1 %uv_rc_r, %uv_rc_c
  %uv_rdi  = zext i1 %uv_rd to i32
  %uv_rci  = select i1 %uv_rc, i32 2, i32 0
  %uv_flg  = or i32 %uv_rdi, %uv_rci
  call void @avm_v15_intra_recon_64(ptr %ctx, ptr %m, i32 %ur, i32 %uc, i32 %y_mode_p, i32 %uv_mode_p, i32 %uv_flg, i32 %v_sub_b, i32 %uv_rect_b, ptr %dq, ptr %dq_v, ptr %eob_uv_pair)
  %c64_n = add i32 %c64, 16
  br label %c64_loop

r64_latch:
  %r64_n = add i32 %r64, 16
  br label %r64_loop

c128_latch:
  %c128_n = add i32 %c128, 32
  br label %c128_loop

r128_latch:
  %r128_n = add i32 %r128, 32
  br label %r128_loop

small_blk:
  %f34 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %f41 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 41
  %f42 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 42
  %f43 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 43
  %f44 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 44
  %f45 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 45
  %w = load i32, ptr %f34, align 4
  %h = load i32, ptr %f35, align 4
  %ys = load i32, ptr %f41, align 4
  %uvs = load i32, ptr %f42, align 4
  %ybuf = load ptr, ptr %f43, align 4
  %ubuf = load ptr, ptr %f44, align 4
  %vbuf = load ptr, ptr %f45, align 4

  %bsl_dm1_0 = sub i32 %bsl_d, 1
  %bsl_dm1_n = icmp slt i32 %bsl_dm1_0, 0
  %bsl_dm1_s = select i1 %bsl_dm1_n, i32 0, i32 %bsl_dm1_0
  %bsl_dm2_0 = sub i32 %bsl_d, 2
  %bsl_dm2_n = icmp slt i32 %bsl_dm2_0, 0
  %bsl_dm2_s = select i1 %bsl_dm2_n, i32 0, i32 %bsl_dm2_0
  %bsl_dm3_0 = sub i32 %bsl_d, 3
  %bsl_dm3_n = icmp slt i32 %bsl_dm3_0, 0
  %bsl_dm3_s = select i1 %bsl_dm3_n, i32 0, i32 %bsl_dm3_0
  %is_sd1 = icmp eq i32 %rect_d, 1
  %is_sd2 = icmp eq i32 %rect_d, 2
  %is_sd3 = icmp eq i32 %rect_d, 3
  %is_sd4 = icmp eq i32 %rect_d, 4
  %is_sd5 = icmp eq i32 %rect_d, 5
  %is_sd6 = icmp eq i32 %rect_d, 6
  %bw_sh0 = select i1 %is_sd2, i32 %bsl_dm1_s, i32 %bsl_d
  %bw_sh1 = select i1 %is_sd4, i32 %bsl_dm2_s, i32 %bw_sh0
  %bw_sh  = select i1 %is_sd6, i32 %bsl_dm3_s, i32 %bw_sh1
  %bh_sh0 = select i1 %is_sd1, i32 %bsl_dm1_s, i32 %bsl_d
  %bh_sh1 = select i1 %is_sd3, i32 %bsl_dm2_s, i32 %bh_sh0
  %bh_sh  = select i1 %is_sd5, i32 %bsl_dm3_s, i32 %bh_sh1
  %bw_mi  = shl i32 1, %bw_sh
  %bh_mi  = shl i32 1, %bh_sh
  %f101_m = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  %pm_v   = load i32, ptr %f101_m, align 4
  %is_y_sdp = icmp eq i32 %pm_v, 1
  br i1 %is_y_sdp, label %fill_luma_sdp, label %after_luma_sdp

fill_luma_sdp:
  %ym_ge1 = icmp sge i32 %y_mode, 1
  %ym_le8 = icmp sle i32 %y_mode, 8
  %ym_is_d = and i1 %ym_ge1, %ym_le8
  %ym_m1  = sub i32 %y_mode, 1
  %ym_m1c = select i1 %ym_is_d, i32 %ym_m1, i32 0
  %ym_m1_64 = zext i32 %ym_m1c to i64
  %p_ydi  = getelementptr inbounds [8 x i8], ptr @avm_y_mode_to_dir_idx, i64 0, i64 %ym_m1_64
  %ydi8   = load i8, ptr %p_ydi, align 1
  %ydi    = zext i8 %ydi8 to i32
  %ydi7   = mul i32 %ydi, 7
  %yad_0  = sub i32 %yad_enc, 1
  %midx_d = add i32 %ydi7, %yad_0
  %midx_v = select i1 %ym_is_d, i32 %midx_d, i32 255
  %midx8  = trunc i32 %midx_v to i8
  %fsc_sdp8 = trunc i32 %f81_vibp to i8
  %fsc_sdp1 = and i8 %fsc_sdp8, 1
  %lm_w   = call i32 @min_i32(i32 %bw_mi, i32 16)
  %lm_h   = call i32 @min_i32(i32 %bh_mi, i32 16)
  br label %lm_y_loop

lm_y_loop:
  %lmy = phi i32 [ 0, %fill_luma_sdp ], [ %lmy_n, %lm_y_next ]
  %lmy_d = icmp sge i32 %lmy, %lm_h
  br i1 %lmy_d, label %after_luma_sdp, label %lm_x_init

lm_x_init:
  %lm_r0 = add i32 %mi_row, %lmy
  %lm_r  = and i32 %lm_r0, 15
  %lm_r16 = shl i32 %lm_r, 4
  br label %lm_x_loop

lm_x_loop:
  %lmx = phi i32 [ 0, %lm_x_init ], [ %lmx_n, %lm_x_body ]
  %lmx_d = icmp sge i32 %lmx, %lm_w
  br i1 %lmx_d, label %lm_y_next, label %lm_x_body

lm_x_body:
  %lm_c0 = add i32 %mi_col, %lmx
  %lm_c  = and i32 %lm_c0, 15
  %lm_o  = or i32 %lm_r16, %lm_c
  %lm_o64 = zext i32 %lm_o to i64
  %p_ldm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 98, i64 %lm_o64
  %p_lfm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 99, i64 %lm_o64
  store i8 %midx8, ptr %p_ldm, align 1
  store i8 %fsc_sdp1, ptr %p_lfm, align 1
  %lmx_n = add nuw nsw i32 %lmx, 1
  br label %lm_x_loop

lm_y_next:
  %lmy_n = add nuw nsw i32 %lmy, 1
  br label %lm_y_loop

after_luma_sdp:
  %px = shl i32 %mi_col, 2
  %py = shl i32 %mi_row, 2
  %f50_b = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 50
  %r0_b  = load i32, ptr %f50_b, align 4
  %py0_b = shl i32 %r0_b, 2
  %hp7_ir = add i32 %h, 7
  %h_mi_px = and i32 %hp7_ir, -8

  %f81_tp_s = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %f81_tp_0 = load i32, ptr %f81_tp_s, align 4
  %fsc_tp   = and i32 %f81_tp_0, 1
  %tp_mode  = shl i32 %fsc_tp, 1
  %ia_tp = call i32 @avm_v15_read_tx_part(ptr %ctx, ptr %m, i32 %bw_sh, i32 %bh_sh, i32 %tp_mode)
  %f81_tp_m = and i32 %f81_tp_0, 268435455
  %tp_sh28  = shl i32 %ia_tp, 28
  %f81_tp_n = or i32 %f81_tp_m, %tp_sh28
  store i32 %f81_tp_n, ptr %f81_tp_s, align 4
  %is_rect0 = icmp eq i32 %rect_d, 0
  %is_tp0   = icmp eq i32 %ia_tp, 0
  %is_sq_fast = and i1 %is_rect0, %is_tp0
  br i1 %is_sq_fast, label %sq_fast, label %y_sub_init

sq_fast:
  ; Luma prediction + TXB + IDCT (with boundary clipping if px+n > w || py+n > h)
  %n  = shl i32 4, %bsl_d
  %py_rel = sub i32 %py, %py0_b
  %h_rel  = sub i32 %h, %py0_b
  %y0_off0 = mul i32 %py0_b, %ys
  %y0_off64 = sext i32 %y0_off0 to i64
  %ybuf_t = getelementptr inbounds i8, ptr %ybuf, i64 %y0_off64
  %ht = icmp sgt i32 %py_rel, 0
  %hl = icmp sgt i32 %px, 0
  %hti = zext i1 %ht to i32
  %hli = zext i1 %hl to i32
  %px_tr_y = call i32 @calc_px_top_right(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 0, i32 %px, i32 %w, i32 %n)
  %h_rel_ir = sub i32 %h_mi_px, %py0_b
  %px_bl_y = call i32 @calc_px_bottom_left(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 0, i32 %py, i32 %h_mi_px, i32 %n)
  %yoff0 = mul i32 %py, %ys
  %yoff  = add i32 %yoff0, %px
  %yoff64 = sext i32 %yoff to i64
  %ydst0 = getelementptr inbounds i8, ptr %ybuf, i64 %yoff64
  %y_px_end = add i32 %px, %n
  %y_py_end = add i32 %py, %n
  %y_oob_x = icmp sgt i32 %y_px_end, %w
  %y_oob_y = icmp sgt i32 %y_py_end, %h_mi_px
  %y_clip  = or i1 %y_oob_x, %y_oob_y
  %ydst    = select i1 %y_clip, ptr %tmpb, ptr %ydst0
  %ystr    = select i1 %y_clip, i32 %n, i32 %ys
  %p_sb_m_sq = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sb_msk_sq = load i32, ptr %p_sb_m_sq, align 4
  %at_sbt_sq0 = and i32 %mi_row, %sb_msk_sq
  %at_sbt_sqb = icmp eq i32 %at_sbt_sq0, 0
  %at_sbt_sq  = zext i1 %at_sbt_sqb to i32
  call void @avm_v15_intra_pred_luma_mrl(ptr %ybuf_t, i32 %ys, i32 %w, i32 %h_rel_ir, i32 %px, i32 %py_rel, i32 %n, i32 %n, i32 %px_tr_y, i32 %px_bl_y, ptr %ydst, i32 %ystr, i32 %y_mode_p, i32 %hti, i32 %hli, ptr %above, ptr %left, i32 %at_sbt_sq)
  %eob_y_raw = call i32 @avm_v15_decode_txb(ptr %ctx, ptr %m, i32 0, i32 %mi_row, i32 %mi_col, i32 %bsl_d, ptr %dq)
  %eob_y = and i32 %eob_y_raw, 65535
  %ynz = icmp sgt i32 %eob_y, 0
  br i1 %ynz, label %idct_y, label %after_idct_y

idct_y:
  %f67_y = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  %tx_hv_y0 = load i32, ptr %f67_y, align 4
  %tx_hv_y  = and i32 %tx_hv_y0, 63
  %tx_hy = and i32 %tx_hv_y, 15
  %tx_vy = lshr i32 %tx_hv_y, 4
  call void @avm_v15_itx2d_add_8bit(ptr %dq, ptr %ydst, i32 %ystr, i32 %bsl_d, i32 %tx_hy, i32 %tx_vy)
  br label %after_idct_y

after_idct_y:
  br i1 %y_clip, label %copy_y_clip, label %chk_uv

copy_y_clip:
  %ycw0 = sub i32 %w, %px
  %ych0 = sub i32 %h, %py
  %ycw = call i32 @min_i32(i32 %n, i32 %ycw0)
  %ych = call i32 @min_i32(i32 %n, i32 %ych0)
  call void @copy_clipped_blk(ptr %ydst0, i32 %ys, ptr %tmpb, i32 %n, i32 %ycw, i32 %ych)
  br label %chk_uv

y_sub_init:
  ; Sub-TX dimensions for rectangular (2:1/1:2/4:1/1:4) and/or split tx_part (1..7: H5=6, V5=7)
  %stp_1 = icmp eq i32 %ia_tp, 1
  %stp_2 = icmp eq i32 %ia_tp, 2
  %stp_3 = icmp eq i32 %ia_tp, 3
  %stp_4 = icmp eq i32 %ia_tp, 4
  %stp_5 = icmp eq i32 %ia_tp, 5
  %stp_6 = icmp eq i32 %ia_tp, 6
  %stp_7 = icmp eq i32 %ia_tp, 7
  %is_hv5_tp = or i1 %stp_6, %stp_7
  %tv_1a = or i1 %stp_1, %stp_3
  %tv_1b = or i1 %tv_1a, %stp_6
  %tv_2b = or i1 %stp_5, %stp_7
  %tv_s0 = select i1 %tv_1b, i32 1, i32 0
  %tp_v_sh = select i1 %tv_2b, i32 2, i32 %tv_s0
  %th_1a = or i1 %stp_1, %stp_2
  %th_1b = or i1 %th_1a, %stp_7
  %th_2b = or i1 %stp_4, %stp_6
  %th_s0 = select i1 %th_1b, i32 1, i32 0
  %tp_h_sh = select i1 %th_2b, i32 2, i32 %th_s0
  %tw_sh0 = sub i32 %bw_sh, %tp_v_sh
  %tw_shn = icmp slt i32 %tw_sh0, 0
  %tw_sh  = select i1 %tw_shn, i32 0, i32 %tw_sh0
  %th_sh0 = sub i32 %bh_sh, %tp_h_sh
  %th_shn = icmp slt i32 %th_sh0, 0
  %th_sh  = select i1 %th_shn, i32 0, i32 %th_sh0
  %tw_mi  = shl i32 1, %tw_sh
  %th_mi  = shl i32 1, %th_sh
  %tw_px  = shl i32 4, %tw_sh
  %th_px  = shl i32 4, %th_sh
  %is_sq_st = icmp eq i32 %tw_sh, %th_sh
  %tw_sh4   = shl i32 %tw_sh, 4
  %st_r0    = or i32 %tw_sh4, %th_sh
  %st_r1    = or i32 %st_r0, 256
  %st_tx_idx = select i1 %is_sq_st, i32 %tw_sh, i32 %st_r1
  %st_is_sub = select i1 %is_tp0, i32 0, i32 2
  %st_wgth  = icmp sgt i32 %tw_px, %th_px
  %st_nmax  = select i1 %st_wgth, i32 %tw_px, i32 %th_px
  %f36_s    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37_s    = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %mic_s    = load i32, ptr %f36_s, align 4
  %mir_s    = load i32, ptr %f37_s, align 4
  %y0_so0   = mul i32 %py0_b, %ys
  %y0_so64  = sext i32 %y0_so0 to i64
  %ybuf_ts  = getelementptr inbounds i8, ptr %ybuf, i64 %y0_so64
  %h_rel_is = sub i32 %h_mi_px, %py0_b
  br label %y_sr_loop

y_sr_loop:
  %sr = phi i32 [ 0, %y_sub_init ], [ %sr_n, %y_sr_latch ]
  %sr_done = icmp sge i32 %sr, %bh_mi
  br i1 %sr_done, label %chk_uv, label %y_sc_loop

y_sc_loop:
  %sc = phi i32 [ 0, %y_sr_loop ], [ %sc_n, %y_sc_next ]
  %sc_done = icmp sge i32 %sc, %bw_mi
  br i1 %sc_done, label %y_sr_latch, label %y_sub_chk

y_sub_chk:
  %cur_r = add i32 %mi_row, %sr
  %cur_c = add i32 %mi_col, %sc
  %sr_in = icmp slt i32 %cur_r, %mir_s
  %sc_in = icmp slt i32 %cur_c, %mic_s
  %s_in  = and i1 %sr_in, %sc_in
  br i1 %s_in, label %y_sub_body, label %y_sc_next

y_sub_body:
  %spx     = shl i32 %cur_c, 2
  %spy     = shl i32 %cur_r, 2
  %spy_rel = sub i32 %spy, %py0_b
  %sht     = icmp sgt i32 %spy_rel, 0
  %shl_b   = icmp sgt i32 %spx, 0
  %shti    = zext i1 %sht to i32
  %shli    = zext i1 %shl_b to i32
  %px_tr_s0 = call i32 @calc_px_top_right(ptr %ctx, i32 %cur_r, i32 %cur_c, i32 %tw_mi, i32 0, i32 %spx, i32 %w, i32 %tw_px)
  %px_bl_s0 = call i32 @calc_px_bottom_left(ptr %ctx, i32 %cur_r, i32 %cur_c, i32 %th_mi, i32 0, i32 %spy, i32 %h_mi_px, i32 %th_px)
  %hv5_pos  = or i32 %sr, %sc
  %hv5_nz   = icmp ne i32 %hv5_pos, 0
  %is_hv5   = and i1 %is_hv5_tp, %hv5_nz
  %px_tr_s  = select i1 %is_hv5, i32 0, i32 %px_tr_s0
  %px_bl_s  = select i1 %is_hv5, i32 0, i32 %px_bl_s0
  %soff0   = mul i32 %spy, %ys
  %soff    = add i32 %soff0, %spx
  %soff64  = sext i32 %soff to i64
  %sdst0   = getelementptr inbounds i8, ptr %ybuf, i64 %soff64
  %s_px_e  = add i32 %spx, %tw_px
  %s_py_e  = add i32 %spy, %th_px
  %s_oob_x = icmp sgt i32 %s_px_e, %w
  %s_oob_y = icmp sgt i32 %s_py_e, %h_mi_px
  %s_clip  = or i1 %s_oob_x, %s_oob_y
  %sdst    = select i1 %s_clip, ptr %tmpb, ptr %sdst0
  %sstr    = select i1 %s_clip, i32 %tw_px, i32 %ys
  %p_sb_m_s  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sb_msk_s  = load i32, ptr %p_sb_m_s, align 4
  %at_sbt_s0 = and i32 %cur_r, %sb_msk_s
  %at_sbt_sb = icmp eq i32 %at_sbt_s0, 0
  %at_sbt_s  = zext i1 %at_sbt_sb to i32
  call void @avm_v15_intra_pred_luma_mrl(ptr %ybuf_ts, i32 %ys, i32 %w, i32 %h_rel_is, i32 %spx, i32 %spy_rel, i32 %tw_px, i32 %th_px, i32 %px_tr_s, i32 %px_bl_s, ptr %sdst, i32 %sstr, i32 %y_mode_p, i32 %shti, i32 %shli, ptr %above, ptr %left, i32 %at_sbt_s)
  br label %y_sub_txb

y_sub_txb:
  %seob_raw = call i32 @avm_v15_decode_txb_ex(ptr %ctx, ptr %m, i32 0, i32 %cur_r, i32 %cur_c, i32 %st_tx_idx, ptr %dq, i32 %st_is_sub, ptr null)
  %seob = and i32 %seob_raw, 65535
  %snz  = icmp sgt i32 %seob, 0
  br i1 %snz, label %y_sub_idct, label %y_sub_after_idct

y_sub_idct:
  %f67_sy  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 67
  %tx_hv_s0 = load i32, ptr %f67_sy, align 4
  %tx_hv_s  = and i32 %tx_hv_s0, 63
  %tx_hy_s = and i32 %tx_hv_s, 15
  %tx_vy_s = lshr i32 %tx_hv_s, 4
  call void @avm_v15_itx2d_wh_add_8bit(ptr %dq, ptr %sdst, i32 %sstr, i32 %tw_sh, i32 %th_sh, i32 %tx_hy_s, i32 %tx_vy_s)
  br label %y_sub_after_idct

y_sub_after_idct:
  br i1 %s_clip, label %y_sub_copy, label %y_sc_next

y_sub_copy:
  %scw0 = sub i32 %w, %spx
  %sch0 = sub i32 %h, %spy
  %scwn = icmp slt i32 %scw0, 0
  %schn = icmp slt i32 %sch0, 0
  %scw1 = select i1 %scwn, i32 0, i32 %scw0
  %sch1 = select i1 %schn, i32 0, i32 %sch0
  %scw  = call i32 @min_i32(i32 %tw_px, i32 %scw1)
  %sch  = call i32 @min_i32(i32 %th_px, i32 %sch1)
  call void @copy_clipped_blk(ptr %sdst0, i32 %ys, ptr %tmpb, i32 %tw_px, i32 %scw, i32 %sch)
  br label %y_sc_next

y_sc_next:
  call void @avm_v15_mark_coded_rect(ptr %ctx, i32 %cur_r, i32 %cur_c, i32 %tw_mi, i32 %th_mi, i32 0)
  %sc_n = add i32 %sc, %tw_mi
  br label %y_sc_loop

y_sr_latch:
  %sr_n = add i32 %sr, %th_mi
  br label %y_sr_loop

chk_uv:
  %bw_sh_f  = phi i32 [ %bw_sh, %after_idct_y ], [ %bw_sh, %copy_y_clip ], [ %bw_sh, %y_sr_loop ], [ %bwsh_su, %sdp_uv_prep ]
  %bh_sh_f  = phi i32 [ %bh_sh, %after_idct_y ], [ %bh_sh, %copy_y_clip ], [ %bh_sh, %y_sr_loop ], [ %bhsh_su, %sdp_uv_prep ]
  %bw_mi_f  = phi i32 [ %bw_mi, %after_idct_y ], [ %bw_mi, %copy_y_clip ], [ %bw_mi, %y_sr_loop ], [ %bwmi_su, %sdp_uv_prep ]
  %bh_mi_f  = phi i32 [ %bh_mi, %after_idct_y ], [ %bh_mi, %copy_y_clip ], [ %bh_mi, %y_sr_loop ], [ %bhmi_su, %sdp_uv_prep ]
  %w_f      = phi i32 [ %w, %after_idct_y ], [ %w, %copy_y_clip ], [ %w, %y_sr_loop ], [ %w_su, %sdp_uv_prep ]
  %h_f      = phi i32 [ %h, %after_idct_y ], [ %h, %copy_y_clip ], [ %h, %y_sr_loop ], [ %h_su, %sdp_uv_prep ]
  %ys_f     = phi i32 [ %ys, %after_idct_y ], [ %ys, %copy_y_clip ], [ %ys, %y_sr_loop ], [ %ys_su, %sdp_uv_prep ]
  %uvs_f    = phi i32 [ %uvs, %after_idct_y ], [ %uvs, %copy_y_clip ], [ %uvs, %y_sr_loop ], [ %uvs_su, %sdp_uv_prep ]
  %ybuf_f   = phi ptr [ %ybuf, %after_idct_y ], [ %ybuf, %copy_y_clip ], [ %ybuf, %y_sr_loop ], [ %ybuf_su, %sdp_uv_prep ]
  %ubuf_f   = phi ptr [ %ubuf, %after_idct_y ], [ %ubuf, %copy_y_clip ], [ %ubuf, %y_sr_loop ], [ %ubuf_su, %sdp_uv_prep ]
  %vbuf_f   = phi ptr [ %vbuf, %after_idct_y ], [ %vbuf, %copy_y_clip ], [ %vbuf, %y_sr_loop ], [ %vbuf_su, %sdp_uv_prep ]
  %r0_b_f   = phi i32 [ %r0_b, %after_idct_y ], [ %r0_b, %copy_y_clip ], [ %r0_b, %y_sr_loop ], [ %r0_su, %sdp_uv_prep ]
  %hmpx_f   = phi i32 [ %h_mi_px, %after_idct_y ], [ %h_mi_px, %copy_y_clip ], [ %h_mi_px, %y_sr_loop ], [ %hmpx_su, %sdp_uv_prep ]
  ; Check deferred sub-8x8 chroma cur_cbs (field 89): 0=normal, -1=BS_INVALID, >0=1|cbx<<1|cby<<11|lbw_l<<21|lbh_l<<25
  %f89_b     = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 89
  %cbs_b     = load i32, ptr %f89_b, align 4
  %cbs_b_eq0 = icmp eq i32 %cbs_b, 0
  %cbs_b_gt0 = icmp sgt i32 %cbs_b, 0
  %ro = and i32 %mi_row, 1
  %co = and i32 %mi_col, 1
  %hc_ry = add i32 %ro, %bh_mi_f
  %hc_cx = add i32 %co, %bw_mi_f
  %hc_ryb = icmp sge i32 %hc_ry, 2
  %hc_cxb = icmp sge i32 %hc_cx, 2
  %do_uv_d = and i1 %hc_ryb, %hc_cxb
  %do_uv   = select i1 %cbs_b_eq0, i1 %do_uv_d, i1 %cbs_b_gt0
  br i1 %do_uv, label %dec_uv, label %exit

dec_uv:
  %cbs_bc0  = lshr i32 %cbs_b, 1
  %cbs_bc   = and i32 %cbs_bc0, 1023
  %cbs_br0  = lshr i32 %cbs_b, 11
  %cbs_br   = and i32 %cbs_br0, 1023
  %cbs_bw0  = lshr i32 %cbs_b, 21
  %cbs_bwl  = and i32 %cbs_bw0, 7
  %cbs_bh0  = lshr i32 %cbs_b, 25
  %cbs_bhl  = and i32 %cbs_bh0, 7
  %lbw_eff  = select i1 %cbs_b_eq0, i32 %bw_sh_f, i32 %cbs_bwl
  %lbh_eff  = select i1 %cbs_b_eq0, i32 %bh_sh_f, i32 %cbs_bhl
  %cbw_sh0  = sub i32 %lbw_eff, 1
  %cbw_shn  = icmp slt i32 %cbw_sh0, 0
  %cbw_sh   = select i1 %cbw_shn, i32 0, i32 %cbw_sh0
  %cbh_sh0  = sub i32 %lbh_eff, 1
  %cbh_shn  = icmp slt i32 %cbh_sh0, 0
  %cbh_sh   = select i1 %cbh_shn, i32 0, i32 %cbh_sh0
  %ubw_px   = shl i32 4, %cbw_sh
  %ubh_px   = shl i32 4, %cbh_sh
  %u_wgth   = icmp sgt i32 %ubw_px, %ubh_px
  %un_max   = select i1 %u_wgth, i32 %ubw_px, i32 %ubh_px
  %is_sq_uv = icmp eq i32 %cbw_sh, %cbh_sh
  %cbw_sh4  = shl i32 %cbw_sh, 4
  %utx_r0   = or i32 %cbw_sh4, %cbh_sh
  %utx_r1   = or i32 %utx_r0, 256
  %uv_tx_idx = select i1 %is_sq_uv, i32 %cbw_sh, i32 %utx_r1
  %uv_mi_r_d = and i32 %mi_row, -2
  %uv_mi_c_d = and i32 %mi_col, -2
  %uv_mi_r   = select i1 %cbs_b_eq0, i32 %uv_mi_r_d, i32 %cbs_br
  %uv_mi_c   = select i1 %cbs_b_eq0, i32 %uv_mi_c_d, i32 %cbs_bc
  %uv_row    = lshr i32 %uv_mi_r, 1
  %uv_col    = lshr i32 %uv_mi_c, 1
  %uv_bw_lt2 = icmp slt i32 %bw_mi_f, 2
  %uv_bh_lt2 = icmp slt i32 %bh_mi_f, 2
  %uv_bw_d   = select i1 %uv_bw_lt2, i32 2, i32 %bw_mi_f
  %uv_bh_d   = select i1 %uv_bh_lt2, i32 2, i32 %bh_mi_f
  %uv_bw_c   = shl i32 1, %cbs_bwl
  %uv_bh_c   = shl i32 1, %cbs_bhl
  %uv_bw_mi  = select i1 %cbs_b_eq0, i32 %uv_bw_d, i32 %uv_bw_c
  %uv_bh_mi  = select i1 %cbs_b_eq0, i32 %uv_bh_d, i32 %uv_bh_c
  %upx = shl i32 %uv_col, 2
  %upy = shl i32 %uv_row, 2
  %uw  = lshr i32 %w_f, 1
  %uh  = lshr i32 %h_f, 1
  %upy0 = shl i32 %r0_b_f, 1
  %upy_rel = sub i32 %upy, %upy0
  %uh_rel  = sub i32 %uh, %upy0
  %uh_mi_px = lshr i32 %hmpx_f, 1
  %uh_rel_ir = sub i32 %uh_mi_px, %upy0
  %u0_off0 = mul i32 %upy0, %uvs_f
  %u0_off64 = sext i32 %u0_off0 to i64
  %ubuf_t = getelementptr inbounds i8, ptr %ubuf_f, i64 %u0_off64
  %vbuf_t = getelementptr inbounds i8, ptr %vbuf_f, i64 %u0_off64
  %uht = icmp sgt i32 %upy_rel, 0
  %uhl = icmp sgt i32 %upx, 0
  %uhti = zext i1 %uht to i32
  %uhli = zext i1 %uhl to i32
  %px_tr_uv = call i32 @calc_px_top_right(ptr %ctx, i32 %uv_mi_r, i32 %uv_mi_c, i32 %uv_bw_mi, i32 1, i32 %upx, i32 %uw, i32 %ubw_px)
  %px_bl_uv = call i32 @calc_px_bottom_left(ptr %ctx, i32 %uv_mi_r, i32 %uv_mi_c, i32 %uv_bh_mi, i32 1, i32 %upy, i32 %uh_mi_px, i32 %ubh_px)
  %u_px_end = add i32 %upx, %ubw_px
  %u_py_end = add i32 %upy, %ubh_px
  %u_oob_x = icmp sgt i32 %u_px_end, %uw
  %u_oob_y = icmp sgt i32 %u_py_end, %uh_mi_px
  %u_clip  = or i1 %u_oob_x, %u_oob_y
  %ucw0 = sub i32 %uw, %upx
  %uch0 = sub i32 %uh_mi_px, %upy
  %ucw = call i32 @min_i32(i32 %ubw_px, i32 %ucw0)
  %uch = call i32 @min_i32(i32 %ubh_px, i32 %uch0)

  ; U & V prediction (CfL or standard intra)
  %uoff0 = mul i32 %upy, %uvs_f
  %uoff  = add i32 %uoff0, %upx
  %uoff64 = sext i32 %uoff to i64
  %udst0 = getelementptr inbounds i8, ptr %ubuf_f, i64 %uoff64
  %vdst0 = getelementptr inbounds i8, ptr %vbuf_f, i64 %uoff64
  %tmp_v = getelementptr inbounds [8192 x i8], ptr %tmpb, i64 0, i64 4096
  %udst  = select i1 %u_clip, ptr %tmpb, ptr %udst0
  %vdst  = select i1 %u_clip, ptr %tmp_v, ptr %vdst0
  %ustr  = select i1 %u_clip, i32 %ubw_px, i32 %uvs_f
  %is_cfl_m = icmp eq i32 %uv_mode, 13
  br i1 %is_cfl_m, label %do_cfl_pred, label %do_std_u

do_cfl_pred:
  %f49_c  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sbm_c  = load i32, ptr %f49_c, align 4
  %f63_c  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 63
  %cfl_pk = load i32, ptr %f63_c, align 4
  %cfl_tp_r = lshr i32 %cfl_pk, 16
  %cfl_tp_d = and i32 %cfl_tp_r, 255
  %mh_dir_d = lshr i32 %cfl_pk, 24
  %cfl_au0 = and i32 %cfl_pk, 255
  %cfl_au  = sub i32 %cfl_au0, 8
  %cfl_av0 = lshr i32 %cfl_pk, 8
  %cfl_av1 = and i32 %cfl_av0, 255
  %cfl_av  = sub i32 %cfl_av1, 8
  %cfl_ypx = shl i32 %uv_mi_c, 2
  %cfl_ypy = shl i32 %uv_mi_r, 2
  %cfl_yo0 = mul i32 %cfl_ypy, %ys_f
  %cfl_yo  = add i32 %cfl_yo0, %cfl_ypx
  %cfl_yo64 = sext i32 %cfl_yo to i64
  %cfl_yb  = getelementptr inbounds i8, ptr %ybuf_f, i64 %cfl_yo64
  %cfl_ts0 = and i32 %uv_mi_r, %sbm_c
  %cfl_tsb = icmp eq i32 %cfl_ts0, 0
  %cfl_tsi = zext i1 %cfl_tsb to i32
  %is_mhccp = icmp eq i32 %cfl_tp_d, 2
  br i1 %is_mhccp, label %do_cfl_mh, label %do_cfl_std

do_cfl_mh:
  %p_f75_mhd = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %f75_mhd   = load i32, ptr %p_f75_mhd, align 4
  %cflds_mhd_0 = lshr i32 %f75_mhd, 12
  %cflds_mhd_1 = and i32 %cflds_mhd_0, 3
  %cflds_mhd_s = shl i32 %cflds_mhd_1, 2
  %mh_arg_d    = or i32 %mh_dir_d, %cflds_mhd_s
  call void @avm_v15_cfl_mh_pred_8bit(ptr %cfl_yb, i32 %ys_f, ptr %udst, ptr %vdst, i32 %ustr, ptr %udst0, ptr %vdst0, i32 %uvs_f, i32 %ubw_px, i32 %ubh_px, i32 %ucw, i32 %uch, i32 %uhti, i32 %uhli, i32 %cfl_tsi, i32 %px_tr_uv, i32 %px_bl_uv, i32 %mh_arg_d)
  br label %dec_txb_u

do_cfl_std:
  %p_f75_cf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %f75_cf   = load i32, ptr %p_f75_cf, align 4
  %cflds_0  = lshr i32 %f75_cf, 12
  %cflds_1  = and i32 %cflds_0, 3
  %cflds_sh = shl i32 %cflds_1, 1
  %cfl_pk_d = or i32 %cfl_tp_d, %cflds_sh
  call void @avm_v15_cfl_pred_8bit(ptr %cfl_yb, i32 %ys_f, ptr %udst0, ptr %vdst0, i32 %uvs_f, ptr %udst, ptr %vdst, i32 %ustr, i32 %ubw_px, i32 %ubh_px, i32 %ucw, i32 %uch, i32 %uhti, i32 %uhli, i32 %cfl_tsi, i32 %cfl_pk_d, i32 %cfl_au, i32 %cfl_av)
  br label %dec_txb_u

do_std_u:
  %tl_u = call i32 @build_intra_refs_wh(ptr %ubuf_t, i32 %uvs_f, i32 %uw, i32 %uh_rel_ir, i32 %upx, i32 %upy_rel, i32 %ubw_px, i32 %ubh_px, i32 %px_tr_uv, i32 %px_bl_uv, ptr %above, ptr %left)
  br i1 %is_sq_uv, label %do_std_u_sq, label %do_std_u_rc

do_std_u_sq:
  call void @avm_v15_intra_pred_8bit(ptr %udst, i32 %ustr, ptr %above, ptr %left, i32 %tl_u, i32 %ubw_px, i32 %uv_mode_p, i32 %uhti, i32 %uhli)
  br label %dec_txb_u

do_std_u_rc:
  call void @avm_v15_intra_pred_rect_8bit(ptr %udst, i32 %ustr, ptr %above, ptr %left, i32 %tl_u, i32 %ubw_px, i32 %ubh_px, i32 %uv_mode_p, i32 %uhti, i32 %uhli)
  br label %dec_txb_u

dec_txb_u:
  %eob_u_raw = call i32 @avm_v15_decode_txb(ptr %ctx, ptr %m, i32 1, i32 %uv_row, i32 %uv_col, i32 %uv_tx_idx, ptr %dq)
  %eob_u = and i32 %eob_u_raw, 65535
  %f88_u = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 88
  %cctx_u_raw = load i32, ptr %f88_u, align 4
  %u_ge2 = icmp sge i32 %eob_u, 2
  %cctx_type = select i1 %u_ge2, i32 %cctx_u_raw, i32 0
  br label %do_v

do_v:
  br i1 %is_cfl_m, label %dec_txb_v, label %do_std_v

do_std_v:
  %tl_v = call i32 @build_intra_refs_wh(ptr %vbuf_t, i32 %uvs_f, i32 %uw, i32 %uh_rel_ir, i32 %upx, i32 %upy_rel, i32 %ubw_px, i32 %ubh_px, i32 %px_tr_uv, i32 %px_bl_uv, ptr %above, ptr %left)
  br i1 %is_sq_uv, label %do_std_v_sq, label %do_std_v_rc

do_std_v_sq:
  call void @avm_v15_intra_pred_8bit(ptr %vdst, i32 %ustr, ptr %above, ptr %left, i32 %tl_v, i32 %ubw_px, i32 %uv_mode_p, i32 %uhti, i32 %uhli)
  br label %dec_txb_v

do_std_v_rc:
  call void @avm_v15_intra_pred_rect_8bit(ptr %vdst, i32 %ustr, ptr %above, ptr %left, i32 %tl_v, i32 %ubw_px, i32 %ubh_px, i32 %uv_mode_p, i32 %uhti, i32 %uhli)
  br label %dec_txb_v

dec_txb_v:
  %eob_v_raw = call i32 @avm_v15_decode_txb(ptr %ctx, ptr %m, i32 2, i32 %uv_row, i32 %uv_col, i32 %uv_tx_idx, ptr %dq_v)
  %eob_v = and i32 %eob_v_raw, 65535
  %has_cctx = icmp ne i32 %cctx_type, 0
  br i1 %has_cctx, label %do_cctx, label %after_cctx

do_cctx:
  %cc_sw  = call i32 @min_i32(i32 %ubw_px, i32 32)
  %cc_sh  = call i32 @min_i32(i32 %ubh_px, i32 32)
  %cc_sz  = mul i32 %cc_sw, %cc_sh
  %v_ez   = icmp eq i32 %eob_v, 0
  br i1 %v_ez, label %zero_dq_v, label %call_cctx

zero_dq_v:
  %cc_sz_b = shl i32 %cc_sz, 2
  %cc_sz_b64 = zext i32 %cc_sz_b to i64
  call void @llvm.memset.p0.i64(ptr align 4 %dq_v, i8 0, i64 %cc_sz_b64, i1 false)
  br label %call_cctx

call_cctx:
  call void @avm_v15_cctx_8bit(ptr %dq, ptr %dq_v, i32 %cctx_type, i32 %cc_sz)
  br label %after_cctx

after_cctx:
  ; Derive chroma intra txtp from uv_mode when !chroma_dctonly (intra_tools_ext bit 11)
  %f75_uv  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  %ite_uv  = load i32, ptr %f75_uv, align 4
  %cnd_bit = and i32 %ite_uv, 2048
  %cnd_en  = icmp ne i32 %cnd_bit, 0
  %uvm_a0  = lshr i32 %uv_mode_p, 8
  %uvm_a1  = and i32 %uvm_a0, 7
  %uvm_f81 = shl i32 %uvm_a1, 12
  %uvm_wa  = call i32 @avm_wa_mode_remap(i32 %uv_mode, i32 %uvm_f81, i32 %cbw_sh, i32 %cbh_sh)
  %uvm_ok  = icmp ult i32 %uvm_wa, 14
  %use_uvt = and i1 %cnd_en, %uvm_ok
  %uvm_idx = select i1 %use_uvt, i32 %uvm_wa, i32 0
  %uvm_i64 = zext i32 %uvm_idx to i64
  %p_uvtp  = getelementptr inbounds [14 x i8], ptr @avm_uv_mode_txtp, i64 0, i64 %uvm_i64
  %uvtp8   = load i8, ptr %p_uvtp, align 1
  %uvtp32  = zext i8 %uvtp8 to i32
  %uvtp_e  = select i1 %use_uvt, i32 %uvtp32, i32 0
  %txh_uv0 = and i32 %uvtp_e, 15
  %txv_uv0 = lshr i32 %uvtp_e, 4
  %w_ge32  = icmp sge i32 %cbw_sh, 3
  %h_ge32  = icmp sge i32 %cbh_sh, 3
  %th_nz   = icmp ne i32 %txh_uv0, 0
  %tv_nz   = icmp ne i32 %txv_uv0, 0
  %bad_h   = and i1 %w_ge32, %th_nz
  %bad_v   = and i1 %h_ge32, %tv_nz
  %fb_dct  = or i1 %bad_h, %bad_v
  %tx_h_uv = select i1 %fb_dct, i32 0, i32 %txh_uv0
  %tx_v_uv = select i1 %fb_dct, i32 0, i32 %txv_uv0

  %unz0 = icmp sgt i32 %eob_u, 0
  %unz  = or i1 %unz0, %has_cctx
  br i1 %unz, label %itx_u, label %after_itx_u

itx_u:
  call void @avm_v15_itx2d_wh_add_8bit(ptr %dq, ptr %udst, i32 %ustr, i32 %cbw_sh, i32 %cbh_sh, i32 %tx_h_uv, i32 %tx_v_uv)
  br label %after_itx_u

after_itx_u:
  br i1 %u_clip, label %copy_u_clip, label %chk_itx_v

copy_u_clip:
  call void @copy_clipped_blk(ptr %udst0, i32 %uvs_f, ptr %tmpb, i32 %ubw_px, i32 %ucw, i32 %uch)
  br label %chk_itx_v

chk_itx_v:
  %vnz0 = icmp sgt i32 %eob_v, 0
  %vnz  = or i1 %vnz0, %has_cctx
  br i1 %vnz, label %itx_v, label %after_itx_v

itx_v:
  call void @avm_v15_itx2d_wh_add_8bit(ptr %dq_v, ptr %vdst, i32 %ustr, i32 %cbw_sh, i32 %cbh_sh, i32 %tx_h_uv, i32 %tx_v_uv)
  br label %after_itx_v

after_itx_v:
  br i1 %u_clip, label %copy_v_clip, label %exit

copy_v_clip:
  call void @copy_clipped_blk(ptr %vdst0, i32 %uvs_f, ptr %tmp_v, i32 %ubw_px, i32 %ucw, i32 %uch)
  br label %exit

exit:
  ret void
}

define i32 @avm_v15_get_last_tx_fl(ptr %ctx) {
entry:
  %f81 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 81
  %v   = load i32, ptr %f81, align 4
  %tp0 = lshr i32 %v, 28
  %tp  = and i32 %tp0, 7
  %tp1 = icmp eq i32 %tp, 1
  %tp2 = icmp eq i32 %tp, 2
  %tp3 = icmp eq i32 %tp, 3
  %tp4 = icmp eq i32 %tp, 4
  %tp5 = icmp eq i32 %tp, 5
  %tp6 = icmp eq i32 %tp, 6
  %tp7 = icmp eq i32 %tp, 7
  %tv1a = or i1 %tp1, %tp3
  %tv1 = or i1 %tv1a, %tp6
  %tv2 = or i1 %tp5, %tp7
  %tv0 = select i1 %tv1, i32 1, i32 0
  %tv  = select i1 %tv2, i32 2, i32 %tv0
  %th1a = or i1 %tp1, %tp2
  %th1 = or i1 %th1a, %tp7
  %th2 = or i1 %tp4, %tp6
  %th0 = select i1 %th1, i32 1, i32 0
  %th  = select i1 %th2, i32 2, i32 %th0
  %tvp = shl i32 %tv, 22
  %thp = shl i32 %th, 30
  %res = or i32 %tvp, %thp
  ret i32 %res
}

; Worker-side intra block reconstruction (called by MT pool kind=3 without stalling entropy!)
define void @avm_v15_intra_recon_blk(ptr %buf, i32 %stride, i32 %w, i32 %h,
                                     i32 %px, i32 %py, i32 %n,
                                     i32 %px_tr, i32 %px_bl, i32 %mode_p,
                                     i32 %hti_hli, i32 %tk, i32 %bsl, ptr %dq, i32 %dc_val) {
entry:
  %above = alloca [144 x i8], align 16
  %left  = alloca [144 x i8], align 16
  %tmpb  = alloca [4096 x i8], align 16
  %hti = and i32 %hti_hli, 1
  %hli = lshr i32 %hti_hli, 1
  %tl = call i32 @build_intra_refs(ptr %buf, i32 %stride, i32 %w, i32 %h, i32 %px, i32 %py, i32 %n, i32 %px_tr, i32 %px_bl, ptr %above, ptr %left)
  %off0 = mul i32 %py, %stride
  %off  = add i32 %off0, %px
  %off64 = sext i32 %off to i64
  %dst0 = getelementptr inbounds i8, ptr %buf, i64 %off64
  %px_e = add i32 %px, %n
  %py_e = add i32 %py, %n
  %oob_x = icmp sgt i32 %px_e, %w
  %oob_y = icmp sgt i32 %py_e, %h
  %clip  = or i1 %oob_x, %oob_y
  %dst   = select i1 %clip, ptr %tmpb, ptr %dst0
  %str   = select i1 %clip, i32 %n, i32 %stride
  call void @avm_v15_intra_pred_8bit(ptr %dst, i32 %str, ptr %above, ptr %left, i32 %tl, i32 %n, i32 %mode_p, i32 %hti, i32 %hli)
  %is_dc = icmp eq i32 %tk, 5
  br i1 %is_dc, label %do_dc, label %chk_full
do_dc:
  call void @avm_v15_idct2d_dc_add_8bit(i32 %dc_val, ptr %dst, i32 %str, i32 %bsl)
  br label %after_tx
chk_full:
  %is_f = icmp eq i32 %tk, 1
  br i1 %is_f, label %do_full, label %after_tx
do_full:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %dst, i32 %str, i32 %bsl)
  br label %after_tx
after_tx:
  br i1 %clip, label %do_clip, label %done
do_clip:
  %cw0 = sub i32 %w, %px
  %ch0 = sub i32 %h, %py
  %cw = call i32 @min_i32(i32 %n, i32 %cw0)
  %ch = call i32 @min_i32(i32 %n, i32 %ch0)
  call void @copy_clipped_blk(ptr %dst0, i32 %stride, ptr %tmpb, i32 %n, i32 %cw, i32 %ch)
  br label %done
done:
  ret void
}

; Async MT intra block decoder for intra blocks inside inter frames (zero pipeline flush!)
define void @avm_v15_decode_block_intra_mt(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl, ptr %pool) {
entry:
  %dq = alloca [4096 x i32], align 16
  call void @avm_v15_decode_sb_ctrl(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 1, i32 1, i32 0, i32 0)
  %modes = call i32 @avm_v15_read_intra_modes(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl)
  %y_mode  = and i32 %modes, 255
  %uvm0    = lshr i32 %modes, 8
  %uv_mode = and i32 %uvm0, 255
  %yad_enc = lshr i32 %modes, 16
  %yad_sh8 = shl i32 %yad_enc, 8
  %y_mode_p0 = or i32 %y_mode, %yad_sh8
  %y_mode_p  = or i32 %y_mode_p0, 65536
  %same_uv = icmp eq i32 %uv_mode, %y_mode
  %uv_ad_sh = select i1 %same_uv, i32 %yad_sh8, i32 0
  %uv_mode_p = or i32 %uv_mode, %uv_ad_sh

  %p_ei = getelementptr inbounds ptr, ptr %pool, i64 5
  %ei_fn = load ptr, ptr %p_ei, align 8

  %f34 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 34
  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 35
  %f41 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 41
  %f42 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 42
  %f43 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 43
  %f44 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 44
  %f45 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 45
  %w = load i32, ptr %f34, align 4
  %h = load i32, ptr %f35, align 4
  %ys = load i32, ptr %f41, align 4
  %uvs = load i32, ptr %f42, align 4
  %ybuf = load ptr, ptr %f43, align 4
  %ubuf = load ptr, ptr %f44, align 4
  %vbuf = load ptr, ptr %f45, align 4

  %bw_mi = shl i32 1, %bsl
  %px = shl i32 %mi_col, 2
  %py = shl i32 %mi_row, 2
  %n  = shl i32 4, %bsl
  %ht = icmp sgt i32 %py, 0
  %hl = icmp sgt i32 %px, 0
  %hti = zext i1 %ht to i32
  %hli = zext i1 %hl to i32
  %hli_s = shl i32 %hli, 1
  %y_hh = or i32 %hti, %hli_s
  %px_tr_y = call i32 @calc_px_top_right(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 0, i32 %px, i32 %w, i32 %n)
  %hp7_mt = add i32 %h, 7
  %h_mi_mt = and i32 %hp7_mt, -8
  %px_bl_y = call i32 @calc_px_bottom_left(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 0, i32 %py, i32 %h_mi_mt, i32 %n)

  %is_4 = icmp eq i32 %bsl, 0
  %ro = and i32 %mi_row, 1
  %co = and i32 %mi_col, 1
  %rco = and i32 %ro, %co
  %uv_ok4 = icmp ne i32 %rco, 0
  %do_uv = select i1 %is_4, i1 %uv_ok4, i1 true

  ; Y TXB + enqueue
  %eob_y = call i32 @avm_v15_decode_txb(ptr %ctx, ptr %m, i32 0, i32 %mi_row, i32 %mi_col, i32 %bsl, ptr %dq)
  %hy = icmp sgt i32 %eob_y, 0
  %ydc = icmp eq i32 %eob_y, 1
  %ytk0 = select i1 %ydc, i32 5, i32 1
  %ytk = select i1 %hy, i32 %ytk0, i32 0
  call void %ei_fn(ptr %pool, ptr %ybuf, i32 %ys, i32 %w, i32 %h_mi_mt, i32 %px, i32 %py, i32 %n, i32 %px_tr_y, i32 %px_bl_y, i32 %y_mode_p, i32 %y_hh, i32 %ytk, i32 %bsl, ptr %dq, i32 1)
  br i1 %do_uv, label %dec_uv, label %exit

dec_uv:
  %uv_tx_m1 = sub i32 %bsl, 1
  %uv_tx_idx = select i1 %is_4, i32 0, i32 %uv_tx_m1
  %uv_n = shl i32 4, %uv_tx_idx
  %uv_row = lshr i32 %mi_row, 1
  %uv_col = lshr i32 %mi_col, 1
  %uv_mi_r = shl i32 %uv_row, 1
  %uv_mi_c = shl i32 %uv_col, 1
  %uv_bw_mi = select i1 %is_4, i32 2, i32 %bw_mi
  %upx = shl i32 %uv_col, 2
  %upy = shl i32 %uv_row, 2
  %uw  = lshr i32 %w, 1
  %uh  = lshr i32 %h, 1
  %uht = icmp sgt i32 %upy, 0
  %uhl = icmp sgt i32 %upx, 0
  %uhti = zext i1 %uht to i32
  %uhli = zext i1 %uhl to i32
  %uhli_s = shl i32 %uhli, 1
  %uv_hh = or i32 %uhti, %uhli_s
  %px_tr_uv = call i32 @calc_px_top_right(ptr %ctx, i32 %uv_mi_r, i32 %uv_mi_c, i32 %uv_bw_mi, i32 1, i32 %upx, i32 %uw, i32 %uv_n)
  %uh_mi_mt = lshr i32 %h_mi_mt, 1
  %px_bl_uv = call i32 @calc_px_bottom_left(ptr %ctx, i32 %uv_mi_r, i32 %uv_mi_c, i32 %uv_bw_mi, i32 1, i32 %upy, i32 %uh_mi_mt, i32 %uv_n)

  %eob_u = call i32 @avm_v15_decode_txb(ptr %ctx, ptr %m, i32 1, i32 %uv_row, i32 %uv_col, i32 %uv_tx_idx, ptr %dq)
  %hu = icmp sgt i32 %eob_u, 0
  %udc = icmp eq i32 %eob_u, 1
  %utk0 = select i1 %udc, i32 5, i32 1
  %utk = select i1 %hu, i32 %utk0, i32 0
  call void %ei_fn(ptr %pool, ptr %ubuf, i32 %uvs, i32 %uw, i32 %uh_mi_mt, i32 %upx, i32 %upy, i32 %uv_n, i32 %px_tr_uv, i32 %px_bl_uv, i32 %uv_mode_p, i32 %uv_hh, i32 %utk, i32 %uv_tx_idx, ptr %dq, i32 0)

  %eob_v = call i32 @avm_v15_decode_txb(ptr %ctx, ptr %m, i32 2, i32 %uv_row, i32 %uv_col, i32 %uv_tx_idx, ptr %dq)
  %hv = icmp sgt i32 %eob_v, 0
  %vdc = icmp eq i32 %eob_v, 1
  %vtk0 = select i1 %vdc, i32 5, i32 1
  %vtk = select i1 %hv, i32 %vtk0, i32 0
  call void %ei_fn(ptr %pool, ptr %vbuf, i32 %uvs, i32 %uw, i32 %uh_mi_mt, i32 %upx, i32 %upy, i32 %uv_n, i32 %px_tr_uv, i32 %px_bl_uv, i32 %uv_mode_p, i32 %uv_hh, i32 %vtk, i32 %uv_tx_idx, ptr %dq, i32 0)
  br label %exit

exit:
  ret void
}

; Recursive 64x64 -> 32x32 -> 16x16 -> 8x8 -> 4x4 Core Partition Decoder
; bsl: 4=64x64, 3=32x32, 2=16x16, 1=8x8, 0=4x4
define void @avm_v15_decode_partition(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %mic = load i32, ptr %f36, align 4
  %mir = load i32, ptr %f37, align 4
  %upd = load i32, ptr %f39, align 4

  %oob_r = icmp sge i32 %mi_row, %mir
  %oob_c = icmp sge i32 %mi_col, %mic
  %oob = or i1 %oob_r, %oob_c
  br i1 %oob, label %exit, label %chk_leaf

chk_leaf:
  %is_leaf = icmp eq i32 %bsl, 0
  br i1 %is_leaf, label %do_none, label %chk_bounds

chk_bounds:
  %sp_f = call i32 @avm_v15_read_split_flag(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl)
  %is_sp = icmp eq i32 %sp_f, 1
  br i1 %is_sp, label %do_split, label %do_none

do_none:
  %rect_p = phi i32 [ 0, %chk_leaf ], [ %sp_f, %chk_bounds ]
  %is_rw = icmp eq i32 %rect_p, 2
  %is_rt = icmp eq i32 %rect_p, 3
  %rect_c0 = select i1 %is_rw, i32 1, i32 0
  %rect_c  = select i1 %is_rt, i32 2, i32 %rect_c0
  %bsl_pm1 = sub i32 %bsl, 1
  %bw_sp = select i1 %is_rt, i32 %bsl_pm1, i32 %bsl
  %bh_sp = select i1 %is_rw, i32 %bsl_pm1, i32 %bsl
  %bw_n = shl i32 1, %bw_sp
  %bh_n = shl i32 1, %bh_sp
  call void @avm_v15_set_part_ctx_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n)
  %rc_sh = shl i32 %rect_c, 8
  %bsl_pk = or i32 %bsl, %rc_sh
  call void @avm_v15_decode_block_intra(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_pk)
  call void @avm_v15_mark_coded_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n, i32 0)
  br label %exit

do_split:
  %bsl_sub = sub i32 %bsl, 1
  %step = shl i32 1, %bsl_sub
  %r1 = add i32 %mi_row, %step
  %c1 = add i32 %mi_col, %step
  call void @avm_v15_decode_partition(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_sub)
  call void @avm_v15_decode_partition(ptr %ctx, ptr %m, i32 %mi_row, i32 %c1,     i32 %bsl_sub)
  call void @avm_v15_decode_partition(ptr %ctx, ptr %m, i32 %r1,     i32 %mi_col, i32 %bsl_sub)
  call void @avm_v15_decode_partition(ptr %ctx, ptr %m, i32 %r1,     i32 %c1,     i32 %bsl_sub)
  br label %exit

exit:
  ret void
}

; ============================================================================
; 6. Top-Level AVM v15.0.0 Core Keyframe Decoder (TU OBU stream -> YUV 4:2:0)
; ============================================================================

define i32 @avm_v15_decode_keyframe(ptr %ctx, ptr %tu, i64 %tu_len,
                                     ptr %y_out, ptr %u_out, ptr %v_out,
                                     ptr %w_out, ptr %h_out) {
entry:
  %br_o = alloca %BitReader, align 8
  %br   = alloca %BitReader, align 8
  %ot_p = alloca i32, align 4
  %pl_p = alloca i64, align 8
  %tl_p = alloca i32, align 4
  %seq  = alloca %AvmV15SeqExact, align 4
  %fh   = alloca %AvmV15FrameHdrExact, align 4
  %msac = alloca %AvmMsac, align 8
  call void @llvm.memset.p0.i64(ptr align 4 %seq, i8 0, i64 140, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %fh,  i8 0, i64 132, i1 false)
  call void @av2_br_init(ptr %br_o, ptr %tu, i64 %tu_len)
  %p_pos_o = getelementptr inbounds %BitReader, ptr %br_o, i32 0, i32 2
  %tot_bits = shl i64 %tu_len, 3
  br label %obu_loop

obu_loop:
  %bpos = load i64, ptr %p_pos_o, align 8
  %done = icmp uge i64 %bpos, %tot_bits
  br i1 %done, label %fail, label %obu_read

obu_read:
  %rc = call i32 @av2_spec_read_obu_hdr(ptr %br_o, ptr %ot_p, ptr %pl_p, ptr %tl_p)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %obu_disp, label %fail

obu_disp:
  %ot = load i32, ptr %ot_p, align 4
  %pl = load i64, ptr %pl_p, align 8
  %bpos_h = load i64, ptr %p_pos_o, align 8
  %byte_off = lshr i64 %bpos_h, 3
  %pbody = getelementptr inbounds i8, ptr %tu, i64 %byte_off
  %pl_bits = shl i64 %pl, 3
  %next_bpos = add i64 %bpos_h, %pl_bits
  store i64 %next_bpos, ptr %p_pos_o, align 8
  %is_sh = icmp eq i32 %ot, 1
  br i1 %is_sh, label %parse_sh, label %chk_kf

parse_sh:
  call void @av2_br_init(ptr %br, ptr %pbody, i64 %pl)
  %_sh = call i32 @avm_v15_parse_seq_hdr_exact(ptr %br, ptr %seq)
  br label %obu_loop

chk_kf:
  %is_kf = icmp eq i32 %ot, 4
  br i1 %is_kf, label %parse_kf, label %obu_loop

parse_kf:
  call void @av2_br_init(ptr %br, ptr %pbody, i64 %pl)
  %_fh = call i32 @avm_v15_parse_frame_hdr_exact(ptr %br, ptr %seq, i32 %ot, ptr %fh)
  %p_w   = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 4
  %p_h   = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 5
  %p_sct = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 6
  %p_dc  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 8
  %p_q   = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 12
  %p_off = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 32
  %w = load i32, ptr %p_w, align 4
  %h = load i32, ptr %p_h, align 4
  %fh_sct = load i32, ptr %p_sct, align 4
  %dis_cdf = load i32, ptr %p_dc, align 4
  %q = load i32, ptr %p_q, align 4
  %toff = load i32, ptr %p_off, align 4
  store i32 %w, ptr %w_out, align 4
  store i32 %h, ptr %h_out, align 4

  %allow_upd = xor i32 %dis_cdf, 1
  call void @avm_v15_core_ctx_init(ptr %ctx, i32 %q, i32 %allow_upd, i32 %w, i32 %h, ptr %y_out, ptr %u_out, ptr %v_out)
  %f47_kf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 47
  store i32 %fh_sct, ptr %f47_kf, align 4
  %p_f15_kf = getelementptr inbounds i32, ptr %fh, i64 15
  %f15_kf_v = load i32, ptr %p_f15_kf, align 4
  call void @avm_v15_set_delta_q(ptr %ctx, i32 %f15_kf_v, i32 %q)
  %p_f14_kf = getelementptr inbounds i32, ptr %fh, i64 14
  %f14_kf_v = load i32, ptr %p_f14_kf, align 4
  call void @avm_v15_set_qm(ptr %ctx, i32 %f14_kf_v)
  %p_s16_kf = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 16
  %s16_kf_v = load i32, ptr %p_s16_kf, align 4
  %cfl_kf0  = lshr i32 %s16_kf_v, 20
  %cfl_kf   = and i32 %cfl_kf0, 1
  call void @avm_v15_set_cfl(ptr %ctx, i32 %cfl_kf)
  %p_f30_kf = getelementptr inbounds i32, ptr %fh, i64 30
  %f30_kf_v = load i32, ptr %p_f30_kf, align 4
  call void @avm_v15_set_red_txtp(ptr %ctx, i32 %f30_kf_v)
  %p_sbidx = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 9
  %sb_idx0 = load i32, ptr %p_sbidx, align 4
  ; AV2 spec: 256x256 superblocks are disabled on intra (key) frames -> clamp to 128x128
  %sb_idx = call i32 @min_i32(i32 %sb_idx0, i32 1)
  %sb_bsl = add i32 %sb_idx, 4
  %sb_mi = shl i32 16, %sb_idx
  %sb_msk = sub i32 %sb_mi, 1
  %f49_kf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  store i32 %sb_msk, ptr %f49_kf, align 4

  %toff64 = sext i32 %toff to i64
  %ptile = getelementptr inbounds i8, ptr %pbody, i64 %toff64
  %tlen  = sub i64 %pl, %toff64
  call void @avm_v15_msac_init(ptr %msac, ptr %ptile, i64 %tlen)

  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %mic = load i32, ptr %f36, align 4
  %mir = load i32, ptr %f37, align 4
  br label %sb_row_loop

sb_row_loop:
  %sbr = phi i32 [ 0, %parse_kf ], [ %sbr_n, %sb_row_latch ]
  %sbr_done = icmp sge i32 %sbr, %mir
  br i1 %sbr_done, label %ok_exit, label %sb_row_init

sb_row_init:
  ; Clear left_part, left_ymode, left_ent at start of each SB row
  %plp = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29
  call void @llvm.memset.p0.i64(ptr align 1 %plp, i8 0, i64 64, i1 false)
  %plp_uv_k = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 97
  call void @llvm.memset.p0.i64(ptr align 1 %plp_uv_k, i8 0, i64 64, i1 false)
  %ply = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31
  call void @llvm.memset.p0.i64(ptr align 1 %ply, i8 0, i64 64, i1 false)
  %ple = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 33
  call void @llvm.memset.p0.i64(ptr align 1 %ple, i8 0, i64 192, i1 false)
  %plcf_kf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62
  call void @llvm.memset.p0.i64(ptr align 1 %plcf_kf, i8 0, i64 64, i1 false)
  br label %sb_col_loop

sb_col_loop:
  %sbc = phi i32 [ 0, %sb_row_init ], [ %sbc_n, %sb_col_body ]
  %sbc_done = icmp sge i32 %sbc, %mic
  br i1 %sbc_done, label %sb_row_latch, label %sb_col_body

sb_col_body:
  %pmic0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 48
  call void @llvm.memset.p0.i64(ptr align 1 %pmic0, i8 0, i64 4096, i1 false)
  call void @avm_v15_decode_partition(ptr %ctx, ptr %msac, i32 %sbr, i32 %sbc, i32 %sb_bsl)
  %sbc_n = add i32 %sbc, %sb_mi
  br label %sb_col_loop

sb_row_latch:
  %sbr_n = add i32 %sbr, %sb_mi
  br label %sb_row_loop

ok_exit:
  ret i32 0

fail:
  ret i32 -1
}

; Exported helpers for ir/avm_v15_core_inter.ll (shared partition CDFs, SB row/col reset, MI coded mask)
define void @avm_v15_reset_cdf_arr(ptr %base, i32 %n_cdfs, i32 %nsyms) {
entry:
  %stride = add i32 %nsyms, 4
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i_n, %loop ]
  %o0 = mul i32 %i, %stride
  %o1 = add i32 %o0, %nsyms
  %o64 = zext i32 %o1 to i64
  %p = getelementptr inbounds i16, ptr %base, i64 %o64
  %v16 = load i16, ptr %p, align 2
  %v = zext i16 %v16 to i32
  %v3 = mul i32 %v, 3
  %vn = lshr i32 %v3, 2
  %vn16 = trunc i32 %vn to i16
  store i16 %vn16, ptr %p, align 2
  %i_n = add i32 %i, 1
  %done = icmp sge i32 %i_n, %n_cdfs
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @avm_v15_reset_core_cdf_counts(ptr %ctx) {
entry:
  %f0  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 0, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f0, i32 128, i32 2)
  %f1  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 1, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f1, i32 16, i32 2)
  %f2  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 2, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f2, i32 1, i32 4)
  %f3  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 3, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f3, i32 3, i32 8)
  %f4  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 4, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f4, i32 3, i32 6)
  %f5  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 5, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f5, i32 2, i32 8)
  %f6  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 6, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f6, i32 100, i32 2)
  %f7  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 7, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f7, i32 12, i32 2)
  %f8  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 8, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f8, i32 3, i32 5)
  %f9  = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 9, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f9, i32 3, i32 6)
  %f10 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 10, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f10, i32 3, i32 7)
  %f11 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 11, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f11, i32 3, i32 8)
  %f12 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 12, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f12, i32 3, i32 8)
  %f13 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 13, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f13, i32 3, i32 8)
  %f14 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 14, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f14, i32 3, i32 8)
  %f15 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 15, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f15, i32 1, i32 2)
  %f16 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 16, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f16, i32 12, i32 2)
  %f17 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 17, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f17, i32 330, i32 6)
  %f18 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 18, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f18, i32 20, i32 5)
  %f19 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 19, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f19, i32 200, i32 4)
  %f20 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 20, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f20, i32 20, i32 3)
  %f21 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 21, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f21, i32 14, i32 4)
  %f22 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 22, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f22, i32 7, i32 4)
  %f23 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 23, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f23, i32 12, i32 6)
  %f24 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 24, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f24, i32 4, i32 5)
  %f25 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 25, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f25, i32 12, i32 4)
  %f26 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 26, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f26, i32 4, i32 3)
  %f27 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 27, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f27, i32 4, i32 4)
  %f46 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 46, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f46, i32 1, i32 2)
  %f55 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 55, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f55, i32 1, i32 8)
  %f57 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 57, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f57, i32 3, i32 2)
  %f58 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 58, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f58, i32 1, i32 2)
  %f59 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 59, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f59, i32 1, i32 8)
  %f60 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 60, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f60, i32 6, i32 8)
  %f65 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 65, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f65, i32 3, i32 2)
  %f66 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 66, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f66, i32 3, i32 7)
  %f103 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 103, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f103, i32 1, i32 2)
  %f104 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 104, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f104, i32 3, i32 4)
  %f68 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 68, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f68, i32 1, i32 2)
  %f72 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 72, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f72, i32 18, i32 2)
  %f73 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 73, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f73, i32 28, i32 7)
  %f74 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 74, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f74, i32 4, i32 2)
  %f114 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 114, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f114, i32 9, i32 2)
  %f115 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 115, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f115, i32 14, i32 7)
  %f116 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 116, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f116, i32 2, i32 2)
  %f76 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 76, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f76, i32 24, i32 2)
  %f77 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 77, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f77, i32 3, i32 4)
  %f78 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 78, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f78, i32 3, i32 2)
  %f82 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 82, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f82, i32 3, i32 2)
  %f83 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 83, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f83, i32 1, i32 6)
  %f84 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 84, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f84, i32 10, i32 4)
  %f85 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 85, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f85, i32 1, i32 7)
  %f86 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 86, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f86, i32 1, i32 4)
  %f87 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 87, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f87, i32 1, i32 7)
  %f90 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 90, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f90, i32 1, i32 2)
  %f91 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 91, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f91, i32 4, i32 3)
  %f92 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 92, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f92, i32 9, i32 3)
  %f93 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 93, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f93, i32 21, i32 4)
  %f94 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 94, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f94, i32 21, i32 4)
  %f95 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 95, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f95, i32 27, i32 2)
  %f105_r = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 105, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f105_r, i32 6, i32 2)
  %f109_r = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 109, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f109_r, i32 1, i32 2)
  %f118_r = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 118, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f118_r, i32 4, i32 2)
  %f119_0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 119, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f119_0, i32 1, i32 2)
  %f119_1 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 119, i64 12
  call void @avm_v15_reset_cdf_arr(ptr %f119_1, i32 1, i32 3)
  %f119_2 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 119, i64 24
  call void @avm_v15_reset_cdf_arr(ptr %f119_2, i32 1, i32 4)
  %f119_3 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 119, i64 36
  call void @avm_v15_reset_cdf_arr(ptr %f119_3, i32 1, i32 5)
  %f119_4 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 119, i64 48
  call void @avm_v15_reset_cdf_arr(ptr %f119_4, i32 1, i32 6)
  %f119_5 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 119, i64 60
  call void @avm_v15_reset_cdf_arr(ptr %f119_5, i32 1, i32 7)
  %f122_r = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 122, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f122_r, i32 3, i32 2)
  ret void
}

define ptr @avm_v15_get_pal_cdf(ptr %ctx) {
entry:
  %f46 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 46, i64 0
  ret ptr %f46
}

define void @avm_v15_set_sct(ptr %ctx, i32 %sct) {
entry:
  %f47 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 47
  store i32 %sct, ptr %f47, align 4
  ret void
}

define void @avm_v15_set_sb_mask(ptr %ctx, i32 %sb_mask) {
entry:
  %f49 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  store i32 %sb_mask, ptr %f49, align 4
  ret void
}

define void @avm_v15_set_intra_tools_ext(ptr %ctx, i32 %flags) {
entry:
  %f75 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 75
  store i32 %flags, ptr %f75, align 4
  ret void
}

define void @avm_v15_set_qm(ptr %ctx, i32 %qm_pk) {
entry:
  %f123 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 123
  store i32 %qm_pk, ptr %f123, align 4
  ret void
}

define void @avm_v15_reset_sb_row(ptr %ctx) {
entry:
  %plp = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29
  call void @llvm.memset.p0.i64(ptr align 1 %plp, i8 0, i64 64, i1 false)
  %plp_uv = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 97
  call void @llvm.memset.p0.i64(ptr align 1 %plp_uv, i8 0, i64 64, i1 false)
  %ply = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31
  call void @llvm.memset.p0.i64(ptr align 1 %ply, i8 0, i64 64, i1 false)
  %ple = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 33
  call void @llvm.memset.p0.i64(ptr align 1 %ple, i8 0, i64 192, i1 false)
  %plcf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 62
  call void @llvm.memset.p0.i64(ptr align 1 %plcf, i8 0, i64 64, i1 false)
  %plfm = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 80
  call void @llvm.memset.p0.i64(ptr align 1 %plfm, i8 0, i64 64, i1 false)
  ret void
}

define void @avm_v15_reset_sb_coded(ptr %ctx) {
entry:
  %pmic0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 48
  call void @llvm.memset.p0.i64(ptr align 1 %pmic0, i8 0, i64 4096, i1 false)
  ret void
}

define i32 @avm_v15_read_split_flag(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %mic = load i32, ptr %f36, align 4
  %mir = load i32, ptr %f37, align 4
  %upd = load i32, ptr %f39, align 4
  %bw_mi = shl i32 1, %bsl
  %half = lshr i32 %bw_mi, 1
  %end_r = add i32 %mi_row, %half
  %end_c = add i32 %mi_col, %half
  %past_r = icmp sge i32 %end_r, %mir
  %past_c = icmp sge i32 %end_c, %mic
  %forced = or i1 %past_r, %past_c
  br i1 %forced, label %bnd_chk, label %rd
bnd_chk:
  ; Exact AVM v15.0.0 boundary partition signaling (when rect partitions disabled):
  ; !has_rows && !has_cols -> forced HORZ -> forced VERT (0 bits)
  ; !has_rows &&  has_cols -> forced HORZ (2N x N); if bsl>=2 && mi_row + half/2 < mir, reads do_split(2N x N)
  ;  has_rows && !has_cols -> forced VERT (N x 2N); if bsl>=2 && mi_col + half/2 < mic, reads do_split(N x 2N)
  %both_past = and i1 %past_r, %past_c
  %bsl_lt2 = icmp slt i32 %bsl, 2
  %skip_rect = or i1 %both_past, %bsl_lt2
  br i1 %skip_rect, label %ret1, label %bnd_rect
bnd_rect:
  %qtr = lshr i32 %half, 1
  %sub_end_r = add i32 %mi_row, %qtr
  %sub_end_c = add i32 %mi_col, %qtr
  %sub_has_r = icmp slt i32 %sub_end_r, %mir
  %sub_has_c = icmp slt i32 %sub_end_c, %mic
  %need_rect = select i1 %past_r, i1 %sub_has_r, i1 %sub_has_c
  br i1 %need_rect, label %bnd_read_rect, label %ret1
bnd_read_rect:
  ; Wide (2N x N) when past_r: bsl_w = bsl, bsl_h = bsl-1; Tall (N x 2N) when past_c: bsl_w = bsl-1, bsl_h = bsl
  %r_sh_hi = sub i32 %bsl, 1
  %r_sh_lo = sub i32 %bsl, 2
  %sh_a = select i1 %past_r, i32 %r_sh_hi, i32 %r_sh_lo
  %sh_l = select i1 %past_r, i32 %r_sh_lo, i32 %r_sh_hi
  %rmc64 = sext i32 %mi_col to i64
  %rpa = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 28, i64 %rmc64
  %rav8 = load i8, ptr %rpa, align 1
  %rav = zext i8 %rav8 to i32
  %rab = lshr i32 %rav, %sh_a
  %ra1 = and i32 %rab, 1
  %rlr = and i32 %mi_row, 63
  %rlr64 = sext i32 %rlr to i64
  %rpl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29, i64 %rlr64
  %rlv8 = load i8, ptr %rpl, align 1
  %rlv = zext i8 %rlv8 to i32
  %rlb = lshr i32 %rlv, %sh_l
  %rl1 = and i32 %rlb, 1
  %rl2 = shl i32 %rl1, 1
  %rctx2 = or i32 %rl2, %ra1
  ; bsize_map for rect: bsl=2->1, bsl=3->2, bsl=4->3, bsl=5->(wide?5:4), bsl=6->(wide?8:7)
  %rb_5 = select i1 %past_r, i32 5, i32 4
  %rb_6 = select i1 %past_r, i32 8, i32 7
  %ris_5 = icmp eq i32 %bsl, 5
  %ris_6 = icmp eq i32 %bsl, 6
  %rbm0 = select i1 %ris_5, i32 %rb_5, i32 %r_sh_hi
  %rbm1 = select i1 %ris_6, i32 %rb_6, i32 %rbm0
  %rbase = shl i32 %rbm1, 2
  %rpctx = add i32 %rbase, %rctx2
  %rpoff = mul i32 %rpctx, 6
  %rpoff64 = sext i32 %rpoff to i64
  %rpcdf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 0, i64 %rpoff64
  %rsplit = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %rpcdf, i32 2, i32 %upd)
  %ris_sp = icmp ne i32 %rsplit, 0
  %r_leaf = select i1 %past_r, i32 2, i32 3
  %r_ret  = select i1 %ris_sp, i32 1, i32 %r_leaf
  ret i32 %r_ret
ret1:
  ret i32 1
rd:
  %sh = sub i32 %bsl, 1
  %mc64 = sext i32 %mi_col to i64
  %pa = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 28, i64 %mc64
  %av8 = load i8, ptr %pa, align 1
  %av = zext i8 %av8 to i32
  %ab = lshr i32 %av, %sh
  %a1 = and i32 %ab, 1
  %lr = and i32 %mi_row, 63
  %lr64 = sext i32 %lr to i64
  %pl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29, i64 %lr64
  %lv8 = load i8, ptr %pl, align 1
  %lv = zext i8 %lv8 to i32
  %lb = lshr i32 %lv, %sh
  %l1 = and i32 %lb, 1
  %l2 = shl i32 %l1, 1
  %ctx2 = or i32 %l2, %a1
  %is_b5 = icmp eq i32 %bsl, 5
  %is_b6 = icmp eq i32 %bsl, 6
  %bm0 = select i1 %is_b5, i32 6, i32 %sh
  %bm1 = select i1 %is_b6, i32 9, i32 %bm0
  %base = shl i32 %bm1, 2
  %pctx = add i32 %base, %ctx2
  %poff = mul i32 %pctx, 6
  %poff64 = sext i32 %poff to i64
  %pcdf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 0, i64 %poff64
  %split = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pcdf, i32 2, i32 %upd)
  %is_sp = icmp ne i32 %split, 0
  br i1 %is_sp, label %rd_sq, label %ret0
rd_sq:
  %sq_add = select i1 %is_b6, i32 4, i32 0
  %sq_ctx = add i32 %ctx2, %sq_add
  %sq_off = mul i32 %sq_ctx, 6
  %sq_off64 = sext i32 %sq_off to i64
  %psqcdf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 1, i64 %sq_off64
  %_sqsp = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %psqcdf, i32 2, i32 %upd)
  ret i32 1
ret0:
  ret i32 0
}

define void @avm_v15_set_part_ctx_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n) {
entry:
  %bwm1 = sub i32 %bw_n, 1
  %inv_w = xor i32 %bwm1, 63
  %invw8 = trunc i32 %inv_w to i8
  %bhm1 = sub i32 %bh_n, 1
  %inv_h = xor i32 %bhm1, 63
  %invh8 = trunc i32 %inv_h to i8
  %f101_p = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 101
  %pm_p   = load i32, ptr %f101_p, align 4
  %wr_y   = icmp ne i32 %pm_p, 2
  %wr_uv  = icmp ne i32 %pm_p, 1
  br label %upd_a
upd_a:
  %pi = phi i32 [ 0, %entry ], [ %pi_n, %upd_a_n ]
  %pac = add i32 %mi_col, %pi
  %pac64 = sext i32 %pac to i64
  br i1 %wr_y, label %upd_ay, label %upd_auv_chk
upd_ay:
  %ppa = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 28, i64 %pac64
  store i8 %invw8, ptr %ppa, align 1
  br label %upd_auv_chk
upd_auv_chk:
  br i1 %wr_uv, label %upd_auv, label %upd_a_n
upd_auv:
  %ppau = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 96, i64 %pac64
  store i8 %invw8, ptr %ppau, align 1
  br label %upd_a_n
upd_a_n:
  %pi_n = add i32 %pi, 1
  %pda = icmp sge i32 %pi_n, %bw_n
  br i1 %pda, label %upd_l, label %upd_a
upd_l:
  %pl = phi i32 [ 0, %upd_a_n ], [ %pl_n, %upd_l_n ]
  %plr0 = add i32 %mi_row, %pl
  %plr = and i32 %plr0, 63
  %plr64 = sext i32 %plr to i64
  br i1 %wr_y, label %upd_ly, label %upd_luv_chk
upd_ly:
  %ppl = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29, i64 %plr64
  store i8 %invh8, ptr %ppl, align 1
  br label %upd_luv_chk
upd_luv_chk:
  br i1 %wr_uv, label %upd_luv, label %upd_l_n
upd_luv:
  %pplu = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 97, i64 %plr64
  store i8 %invh8, ptr %pplu, align 1
  br label %upd_l_n
upd_l_n:
  %pl_n = add i32 %pl, 1
  %pdl = icmp sge i32 %pl_n, %bh_n
  br i1 %pdl, label %exit, label %upd_l
exit:
  ret void
}

define void @avm_v15_set_part_ctx(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %bw_n = shl i32 1, %bsl
  call void @avm_v15_set_part_ctx_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bw_n)
  ret void
}

define void @avm_v15_mark_coded_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n, i32 %set_dc) {
entry:
  %bw64 = zext i32 %bw_n to i64
  %do_dc = icmp ne i32 %set_dc, 0
  br i1 %do_dc, label %dc_a, label %mc_start
dc_a:
  %ac0_64 = sext i32 %mi_col to i64
  %pay0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 30, i64 %ac0_64
  call void @llvm.memset.p0.i64(ptr align 1 %pay0, i8 0, i64 %bw64, i1 false)
  br label %dc_l
dc_l:
  %dl = phi i32 [ 0, %dc_a ], [ %dl_n, %dc_l ]
  %lr0 = add i32 %mi_row, %dl
  %lr = and i32 %lr0, 63
  %lr64 = sext i32 %lr to i64
  %ply = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31, i64 %lr64
  store i8 0, ptr %ply, align 1
  %dl_n = add nuw nsw i32 %dl, 1
  %ddl = icmp sge i32 %dl_n, %bh_n
  br i1 %ddl, label %mc_start, label %dc_l
mc_start:
  %f49_m = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sbm_m = load i32, ptr %f49_m, align 4
  %sb_r0 = and i32 %mi_row, %sbm_m
  %sb_c0 = and i32 %mi_col, %sbm_m
  %roff0 = shl i32 %sb_r0, 6
  %idx0 = add i32 %roff0, %sb_c0
  %idx0_64 = zext i32 %idx0 to i64
  %pm0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 48, i64 %idx0_64
  %is64 = icmp eq i32 %bw_n, 64
  br i1 %is64, label %mc64, label %chk32
mc64:
  %bh64 = zext i32 %bh_n to i64
  %sz64 = shl i64 %bh64, 6
  call void @llvm.memset.p0.i64(ptr align 1 %pm0, i8 1, i64 %sz64, i1 false)
  ret void
chk32:
  %is32 = icmp eq i32 %bw_n, 32
  br i1 %is32, label %mc32, label %chk16
mc32:
  %r32 = phi i32 [ 0, %chk32 ], [ %r32_n, %mc32 ]
  %p32 = phi ptr [ %pm0, %chk32 ], [ %p32_n, %mc32 ]
  %p32_1 = getelementptr inbounds i8, ptr %p32, i64 16
  store <16 x i8> <i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1>, ptr %p32, align 1
  store <16 x i8> <i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1>, ptr %p32_1, align 1
  %p32_n = getelementptr inbounds i8, ptr %p32, i64 64
  %r32_n = add nuw nsw i32 %r32, 1
  %d32 = icmp slt i32 %r32_n, %bh_n
  br i1 %d32, label %mc32, label %exit
chk16:
  %is16 = icmp eq i32 %bw_n, 16
  br i1 %is16, label %mc16, label %chk8
mc16:
  %r16 = phi i32 [ 0, %chk16 ], [ %r16_n, %mc16 ]
  %p16 = phi ptr [ %pm0, %chk16 ], [ %p16_n, %mc16 ]
  store <16 x i8> <i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1>, ptr %p16, align 1
  %p16_n = getelementptr inbounds i8, ptr %p16, i64 64
  %r16_n = add nuw nsw i32 %r16, 1
  %d16 = icmp slt i32 %r16_n, %bh_n
  br i1 %d16, label %mc16, label %exit
chk8:
  %is8 = icmp eq i32 %bw_n, 8
  br i1 %is8, label %mc8, label %chk4
mc8:
  %r8 = phi i32 [ 0, %chk8 ], [ %r8_n, %mc8 ]
  %p8 = phi ptr [ %pm0, %chk8 ], [ %p8_n, %mc8 ]
  store i64 72340172838076673, ptr %p8, align 1
  %p8_n = getelementptr inbounds i8, ptr %p8, i64 64
  %r8_n = add nuw nsw i32 %r8, 1
  %d8 = icmp slt i32 %r8_n, %bh_n
  br i1 %d8, label %mc8, label %exit
chk4:
  %is4 = icmp eq i32 %bw_n, 4
  br i1 %is4, label %mc4, label %ry
mc4:
  %r4 = phi i32 [ 0, %chk4 ], [ %r4_n, %mc4 ]
  %p4 = phi ptr [ %pm0, %chk4 ], [ %p4_n, %mc4 ]
  store i32 16843009, ptr %p4, align 1
  %p4_n = getelementptr inbounds i8, ptr %p4, i64 64
  %r4_n = add nuw nsw i32 %r4, 1
  %d4 = icmp slt i32 %r4_n, %bh_n
  br i1 %d4, label %mc4, label %exit
ry:
  %mry = phi i32 [ 0, %chk4 ], [ %mry_n, %ry_b ]
  %pm = phi ptr [ %pm0, %chk4 ], [ %pm_n, %ry_b ]
  %ry_d = icmp sge i32 %mry, %bh_n
  br i1 %ry_d, label %exit, label %ry_b
ry_b:
  call void @llvm.memset.p0.i64(ptr align 1 %pm, i8 1, i64 %bw64, i1 false)
  %pm_n = getelementptr inbounds i8, ptr %pm, i64 64
  %mry_n = add nuw nsw i32 %mry, 1
  br label %ry
exit:
  ret void
}

define void @avm_v15_clear_coded_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n) {
entry:
  %bw64 = zext i32 %bw_n to i64
  %f49_m = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  %sbm_m = load i32, ptr %f49_m, align 4
  %sb_r0 = and i32 %mi_row, %sbm_m
  %sb_c0 = and i32 %mi_col, %sbm_m
  %roff0 = shl i32 %sb_r0, 6
  %idx0 = add i32 %roff0, %sb_c0
  %idx0_64 = zext i32 %idx0 to i64
  %pm0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 48, i64 %idx0_64
  br label %ry
ry:
  %mry = phi i32 [ 0, %entry ], [ %mry_n, %ry_b ]
  %pm = phi ptr [ %pm0, %entry ], [ %pm_n, %ry_b ]
  %ry_d = icmp sge i32 %mry, %bh_n
  br i1 %ry_d, label %exit, label %ry_b
ry_b:
  call void @llvm.memset.p0.i64(ptr align 1 %pm, i8 0, i64 %bw64, i1 false)
  %pm_n = getelementptr inbounds i8, ptr %pm, i64 64
  %mry_n = add nuw nsw i32 %mry, 1
  br label %ry
exit:
  ret void
}

define void @avm_v15_mark_coded_and_dc(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bsl, i32 %set_dc) {
entry:
  %bw_n = shl i32 1, %bsl
  call void @avm_v15_mark_coded_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bw_n, i32 %set_dc)
  %is_dc = icmp ne i32 %set_dc, 0
  br i1 %is_dc, label %clr_cfl, label %ret_now
clr_cfl:
  call void @avm_v15_clear_cfl_blk(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bw_n)
  br label %ret_now
ret_now:
  ret void
}

; Lookup tables for exact AVM v15.0.0 binary-tree partition contexts (indexed by bw_l*5 + bh_l, 0..4)
; Matches dav2d/src/decode.c subb[].ctx[0] (split_grp) and ctx[1] (dir_grp)
@avm_bt_split_grp = private constant [25 x i8] [
  i8 0,  i8 0,  i8 10, i8 0,  i8 0,
  i8 0,  i8 0,  i8 1,  i8 12, i8 0,
  i8 11, i8 1,  i8 1,  i8 2,  i8 0,
  i8 0,  i8 14, i8 2,  i8 2,  i8 3,
  i8 0,  i8 0,  i8 15, i8 3,  i8 3
], align 1

@avm_bt_dir_grp = private constant [25 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 0, i8 1, i8 9, i8 0,
  i8 0, i8 2, i8 0, i8 1, i8 0,
  i8 0, i8 9, i8 2, i8 3, i8 4,
  i8 0, i8 0, i8 10, i8 5, i8 6
], align 1

; Exact AVM v15.0.0 Binary-Tree Partition Decoder (64x64..4x4, matches dav2d bit-for-bit!)
define void @avm_v15_decode_bt_partition(ptr %ctx, ptr %pdir_cdf, ptr %m,
                                         i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %bh_l) {
entry:
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 39
  %mic = load i32, ptr %f36, align 4
  %mir = load i32, ptr %f37, align 4
  %upd = load i32, ptr %f39, align 4
  %oob_r = icmp sge i32 %mi_row, %mir
  %oob_c = icmp sge i32 %mi_col, %mic
  %oob_bw0 = icmp slt i32 %bw_l, 0
  %oob_bw1 = icmp sgt i32 %bw_l, 4
  %oob_bh0 = icmp slt i32 %bh_l, 0
  %oob_bh1 = icmp sgt i32 %bh_l, 4
  %oob0 = or i1 %oob_r, %oob_c
  %oob1 = or i1 %oob_bw0, %oob_bw1
  %oob2 = or i1 %oob_bh0, %oob_bh1
  %oob3 = or i1 %oob0, %oob1
  %oob = or i1 %oob3, %oob2
  br i1 %oob, label %exit, label %chk_4x4

exit:
  ret void

chk_4x4:
  %is_w0 = icmp eq i32 %bw_l, 0
  %is_h0 = icmp eq i32 %bh_l, 0
  %is_4x4 = and i1 %is_w0, %is_h0
  br i1 %is_4x4, label %do_leaf, label %rd_split

rd_split:
  %bw_mi = shl i32 1, %bw_l
  %bh_mi = shl i32 1, %bh_l
  %hw_mi = lshr i32 %bw_mi, 1
  %hh_mi = lshr i32 %bh_mi, 1
  %end_c = add i32 %mi_col, %hw_mi
  %end_r = add i32 %mi_row, %hh_mi
  %have_h = icmp slt i32 %end_c, %mic
  %have_v = icmp slt i32 %end_r, %mir

  %sha0 = sub i32 %bw_l, 1
  %sha_n = icmp slt i32 %sha0, 0
  %sha = select i1 %sha_n, i32 0, i32 %sha0
  %shl0 = sub i32 %bh_l, 1
  %shl_n = icmp slt i32 %shl0, 0
  %shl = select i1 %shl_n, i32 0, i32 %shl0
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

  %both_in = and i1 %have_h, %have_v
  br i1 %both_in, label %msac_split, label %forced_split

msac_split:
  %psg = getelementptr inbounds [25 x i8], ptr @avm_bt_split_grp, i64 0, i64 %tidx64
  %sg8 = load i8, ptr %psg, align 1
  %sg  = zext i8 %sg8 to i32
  %sbase = shl i32 %sg, 2
  %sctx  = add i32 %sbase, %ctx1
  %soff  = mul i32 %sctx, 6
  %soff64 = sext i32 %soff to i64
  %scdf = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 0, i64 %soff64
  %is_sp = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %scdf, i32 2, i32 %upd)
  %sp_b = icmp ne i32 %is_sp, 0
  br i1 %sp_b, label %rd_dir, label %do_leaf

forced_split:
  br label %rd_dir

rd_dir:
  %no_v = xor i1 %have_v, true
  %no_h = xor i1 %have_h, true
  %le_wh = icmp sle i32 %bw_l, %bh_l
  %ge_wh = icmp sge i32 %bw_l, %bh_l
  %lt_wh = icmp slt i32 %bw_l, %bh_l
  %gt_wh = icmp sgt i32 %bw_l, %bh_l
  %qw_ed = lshr i32 %hw_mi, 1
  %qh_ed = lshr i32 %hh_mi, 1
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
  %pdg = getelementptr inbounds [25 x i8], ptr @avm_bt_dir_grp, i64 0, i64 %tidx64
  %dg8 = load i8, ptr %pdg, align 1
  %dg  = zext i8 %dg8 to i32
  %dbase = shl i32 %dg, 2
  %dctx  = add i32 %dbase, %ctx1
  %doff  = mul i32 %dctx, 6
  %doff64 = sext i32 %doff to i64
  %dcdf = getelementptr inbounds i16, ptr %pdir_cdf, i64 %doff64
  %dir = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %dcdf, i32 2, i32 %upd)
  %is_v = icmp ne i32 %dir, 0
  br i1 %is_v, label %do_vert, label %do_horz

do_horz:
  %bh_sub = sub i32 %bh_l, 1
  %r_next = add i32 %mi_row, %hh_mi
  call void @avm_v15_decode_bt_partition(ptr %ctx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %bh_sub)
  call void @avm_v15_decode_bt_partition(ptr %ctx, ptr %pdir_cdf, ptr %m, i32 %r_next, i32 %mi_col, i32 %bw_l, i32 %bh_sub)
  ret void

do_vert:
  %bw_sub = sub i32 %bw_l, 1
  %c_next = add i32 %mi_col, %hw_mi
  call void @avm_v15_decode_bt_partition(ptr %ctx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_sub, i32 %bh_l)
  call void @avm_v15_decode_bt_partition(ptr %ctx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %c_next, i32 %bw_sub, i32 %bh_l)
  ret void

do_leaf:
  %bw_n = shl i32 1, %bw_l
  %bh_n = shl i32 1, %bh_l
  call void @avm_v15_set_part_ctx_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n)
  %is_wide = icmp sgt i32 %bw_l, %bh_l
  %is_tall = icmp slt i32 %bw_l, %bh_l
  %rc0 = select i1 %is_wide, i32 1, i32 0
  %rc  = select i1 %is_tall, i32 2, i32 %rc0
  %bsl_max = select i1 %is_tall, i32 %bh_l, i32 %bw_l
  %rc_sh = shl i32 %rc, 8
  %bsl_pk = or i32 %bsl_max, %rc_sh
  call void @avm_v15_decode_block_intra(ptr %ctx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_pk)
  call void @avm_v15_mark_coded_rect(ptr %ctx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n, i32 0)
  ret void
}

; Top-level AVM v15.0.0 Keyframe Decoder with exact Binary-Tree partitioning (dav2d bit-exact!)
define i32 @avm_v15_decode_keyframe_bt(ptr %ctx, ptr %tu, i64 %tu_len,
                                        ptr %y_out, ptr %u_out, ptr %v_out,
                                        ptr %w_out, ptr %h_out) {
entry:
  %br_o = alloca %BitReader, align 8
  %br   = alloca %BitReader, align 8
  %ot_p = alloca i32, align 4
  %pl_p = alloca i64, align 8
  %tl_p = alloca i32, align 4
  %seq  = alloca %AvmV15SeqExact, align 4
  %fh   = alloca %AvmV15FrameHdrExact, align 4
  %msac = alloca %AvmMsac, align 8
  %pdir_cdf = alloca [264 x i16], align 4
  call void @llvm.memset.p0.i64(ptr align 4 %seq, i8 0, i64 140, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %fh,  i8 0, i64 132, i1 false)
  call void @av2_br_init(ptr %br_o, ptr %tu, i64 %tu_len)
  %p_pos_o = getelementptr inbounds %BitReader, ptr %br_o, i32 0, i32 2
  %tot_bits = shl i64 %tu_len, 3
  br label %obu_loop

obu_loop:
  %bpos = load i64, ptr %p_pos_o, align 8
  %eof = icmp uge i64 %bpos, %tot_bits
  br i1 %eof, label %fail, label %read_obu

read_obu:
  %rc_h = call i32 @av2_spec_read_obu_hdr(ptr %br_o, ptr %ot_p, ptr %pl_p, ptr %tl_p)
  %bad_h = icmp ne i32 %rc_h, 0
  br i1 %bad_h, label %fail, label %got_obu

got_obu:
  %ot = load i32, ptr %ot_p, align 4
  %pl = load i64, ptr %pl_p, align 8
  %p_cur_b = load i64, ptr %p_pos_o, align 8
  %byte_off = lshr i64 %p_cur_b, 3
  %ppay = getelementptr inbounds i8, ptr %tu, i64 %byte_off
  %pl_bits = shl i64 %pl, 3
  %next_b = add i64 %p_cur_b, %pl_bits
  store i64 %next_b, ptr %p_pos_o, align 8
  %is_sh = icmp eq i32 %ot, 1
  br i1 %is_sh, label %parse_sh, label %chk_kf

parse_sh:
  call void @av2_br_init(ptr %br, ptr %ppay, i64 %pl)
  %rc_sh = call i32 @avm_v15_parse_seq_hdr_exact(ptr %br, ptr %seq)
  %bad_sh = icmp ne i32 %rc_sh, 0
  br i1 %bad_sh, label %fail, label %obu_loop

chk_kf:
  %is_kf = icmp eq i32 %ot, 4
  br i1 %is_kf, label %parse_kf, label %obu_loop

parse_kf:
  call void @av2_br_init(ptr %br, ptr %ppay, i64 %pl)
  %rc_fh = call i32 @avm_v15_parse_frame_hdr_exact(ptr %br, ptr %seq, i32 4, ptr %fh)
  %bad_fh = icmp ne i32 %rc_fh, 0
  br i1 %bad_fh, label %fail, label %init_tile

init_tile:
  %p_w = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 4
  %p_h = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 5
  %p_q = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 12
  %p_u = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 8
  %p_ho = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 32
  %w = load i32, ptr %p_w, align 4
  %h = load i32, ptr %p_h, align 4
  %q = load i32, ptr %p_q, align 4
  %du = load i32, ptr %p_u, align 4
  %hoff = load i32, ptr %p_ho, align 4
  store i32 %w, ptr %w_out, align 4
  store i32 %h, ptr %h_out, align 4
  %allow_upd = xor i32 %du, 1

  call void @avm_v15_core_ctx_init(ptr %ctx, i32 %q, i32 %allow_upd, i32 %w, i32 %h, ptr %y_out, ptr %u_out, ptr %v_out)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pdir_cdf, ptr align 2 @avm_cdf_part_dir, i64 528, i1 false)
  %f47 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 47
  store i32 0, ptr %f47, align 4
  %f49 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 49
  store i32 15, ptr %f49, align 4

  %hoff64 = zext i32 %hoff to i64
  %ptile = getelementptr inbounds i8, ptr %ppay, i64 %hoff64
  %tlen  = sub i64 %pl, %hoff64
  call void @avm_v15_msac_init(ptr %msac, ptr %ptile, i64 %tlen)

  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 37
  %mic = load i32, ptr %f36, align 4
  %mir = load i32, ptr %f37, align 4
  br label %sbr_l

sbr_l:
  %sbr = phi i32 [ 0, %init_tile ], [ %sbr_n, %sbr_e ]
  %sbr_d = icmp sge i32 %sbr, %mir
  br i1 %sbr_d, label %ok_exit, label %sbr_init

sbr_init:
  %plp = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 29
  %ply = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 31
  %ple = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 33
  call void @llvm.memset.p0.i64(ptr align 1 %plp, i8 0, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %ply, i8 0, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %ple, i8 0, i64 192, i1 false)
  br label %sbc_l

sbc_l:
  %sbc = phi i32 [ 0, %sbr_init ], [ %sbc_n, %sbc_b ]
  %sbc_d = icmp sge i32 %sbc, %mic
  br i1 %sbc_d, label %sbr_e, label %sbc_b

sbc_b:
  %pmic0 = getelementptr inbounds %AvmCoreCtx, ptr %ctx, i32 0, i32 48
  call void @llvm.memset.p0.i64(ptr align 1 %pmic0, i8 0, i64 4096, i1 false)
  call void @avm_v15_decode_bt_partition(ptr %ctx, ptr %pdir_cdf, ptr %msac, i32 %sbr, i32 %sbc, i32 4, i32 4)
  %sbc_n = add i32 %sbc, 16
  br label %sbc_l

sbr_e:
  %sbr_n = add i32 %sbr, 16
  br label %sbr_l

ok_exit:
  ret i32 0

fail:
  ret i32 -1
}
