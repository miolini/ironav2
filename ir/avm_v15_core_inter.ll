; IronAV2 — Pure LLVM 23 IR AVM v15.0.0 Core Inter P-Frame & Multi-Frame Stream Decoder
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++, zero malloc, native ARM64 + wasm32).
; Implements:
;   - 8-slot DPB with AV2 implicit reference ranking (av2_get_ref_frames)
;   - Inter block syntax (intra_inter, skip_txfm, single_ref, inter_single_mode, drl_idx,
;     AV2 shell MVD + signs, switchable_interp)
;   - Spatial MV reference stack (CWG-E021 adjacent + non-adjacent + derived scaled MVs)
;   - 8-tap / 4-tap 2D separable subpixel MC (@avm_v15_mc_8bit) + Inter TXB + IDCT
;   - Unified streaming frame decoder (@avm_v15_dec_frame) for KEY + INTER frames

%BitReader = type { ptr, i64, i64 }
%AvmMsac = type { ptr, ptr, i64, i32, i32 }
%AvmCoreCtx = type {
  [768 x i16], [96 x i16], [8 x i16], [36 x i16], [30 x i16], [24 x i16],
  [600 x i16], [72 x i16], [27 x i16], [30 x i16], [33 x i16], [36 x i16],
  [36 x i16], [36 x i16], [36 x i16], [6 x i16], [72 x i16], [3300 x i16],
  [180 x i16], [1600 x i16], [140 x i16], [112 x i16], [56 x i16], [120 x i16],
  [36 x i16], [96 x i16], [28 x i16], [32 x i16],
  [1024 x i8], [64 x i8], [1024 x i8], [64 x i8], [3072 x i8], [192 x i8],
  i32, i32, i32, i32, i32, i32, i32, i32, i32,
  ptr, ptr, ptr,
  [6 x i16], i32, [4096 x i8], i32, i32,
  i32, i32, i32, i32, [12 x i16],
  i32, [18 x i16], [6 x i16], [12 x i16], [72 x i16], [1024 x i8], [64 x i8], i32,
  i32, [18 x i16], [33 x i16], i32, [6 x i16], i32, i32,
  i32, [108 x i16], [308 x i16], [24 x i16],
  i32, [144 x i16], [24 x i16], [18 x i16], [1024 x i8], [64 x i8], i32,
  [18 x i16], [10 x i16], [80 x i16], [11 x i16], [8 x i16], [11 x i16], i32,
  i32, [6 x i16], [28 x i16],
  [63 x i16], [168 x i16], [168 x i16], [162 x i16],
  [1024 x i8], [64 x i8], [256 x i8], [256 x i8], i32, i32, i32,
  [6 x i16], [24 x i16], [36 x i16], i32, i32, [192 x i8], [6 x i16], i32,
  ptr, ptr, i32,
  [54 x i16], [154 x i16], [12 x i16], ptr,
  [24 x i16], [72 x i16], i32, ptr,
  [18 x i16], i32
}

; %AvmInterCtx layout (~10 KB, caller-allocated or static in WASM):
;  0: [24 x i16]  intra_inter_cdf (4 x 6)
;  1: [36 x i16]  skip_txfm_cdf (6 x 6)
;  2: [108 x i16] single_ref_cdf (3 x 6 x 6)
;  3: [35 x i16]  inter_single_mode_cdf (5 x 7)
;  4: [90 x i16]  drl_cdf (3 x 5 x 6)
;  5: [112 x i16] switchable_interp_cdf (16 x 7)
;  6: [362 x i16] nmvc_cdf
;  7: [72 x i16]  inter_ext_tx_cdf (3 x 4 x 6, EXT_TX_SET_DCT_IDTX)
;  8: [8 x ptr]   dpb_y
;  9: [8 x ptr]   dpb_u
; 10: [8 x ptr]   dpb_v
; 11: [8 x i32]   dpb_oh
; 12: [8 x i32]   dpb_qindex
; 13: [8 x i32]   dpb_valid
; 14: [7 x i32]   remapped_ref_idx
; 15: [7 x i32]   ref_dist
; 16: i32         num_total_refs
; 17: i32         is_inter_frame
; 18: i32         fr_mv_precision
; 19: i32         interp_filter
; 20: i32         order_hint
; 21: i32         oh_bits
; 22: i32         max_drl_bits
; 23: i32         w
; 24: i32         h
; 25: i32         mir
; 26: i32         mic
; 27: i32         y_stride
; 28: i32         uv_stride
; 29: i32         allow_upd
; 30: i32         ref_frames_seq
; 31: ptr         core (%AvmCoreCtx*)
; 32: ptr         mi_grid (mir * mic * 16 bytes: {flags, mv_row, mv_col, pad})
; 33: ptr         cur_y
; 34: ptr         cur_u
; 35: ptr         cur_v
; 36: [40 x i32]  seq_hdr
; 37: i32         seq_valid
; 38: i32         base_qindex
; 39: [8 x i32]   dpb_ftype (0=KEY, 1=INTER)
; 40: [8 x [15292 x i8]] dpb_cdf_core
; 41: [8 x [1678 x i8]]  dpb_cdf_inter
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
  [336 x i16], [8 x [672 x i8]], [8 x [12 x i8]],
  ptr,
  [13 x ptr], [13 x ptr], [13 x ptr],
  [4 x ptr], i32,
  [264 x i16], [8 x [528 x i8]],
  [30 x i16], [12 x i16], [45 x i16], i32,
  [18 x i16], [36 x i16], [8 x [282 x i8]],
  i32, i32, [8 x [7 x i32]], [8 x i32], [8 x ptr], ptr, i32, i32,
  i32, [18 x i16], [18 x i16], [8 x [72 x i8]],
  [8 x [360 x i8]],
  i32, i32, ptr,
  [24 x i16], [8 x [48 x i8]],
  [9 x i16], [8 x [18 x i8]],
  [42 x i16], [8 x [84 x i8]],
  [8 x [880 x i8]],
  i32, [24 x i16], [32 x i16], [6 x i16], [8 x [124 x i8]],
  [72 x i16], [6 x i16], [8 x [156 x i8]],
  [7 x i32], [42 x i32], [28 x i16], [7 x i32], [7 x i32],
  [8 x i16], [36 x i16], [8 x i16], [7 x i16], [8 x [118 x i8]],
  [168 x i16], [168 x i16], [8 x [672 x i8]],
  [264 x i16], [8 x [528 x i8]],
  [168 x i16], [168 x i16], [8 x [672 x i8]],
  i32, i32, i32,
  [26 x i16],    ; 111: wiener_ns_all_cdf (len[2], sym, cf)
  ptr,           ; 112: lr_flt_ptr (-> %lr_flt16: 0..15 Y, 16..33 U, 34..51 V)
  [240 x i8],    ; 113: wiener_bank (3 planes x 80B: filter[4][18] @ 0..71, size @ 72, idx @ 73)
  [18 x i16],    ; 114: rst_sw_pc_cdf (switchable[2], pc_wiener)
  [24 x i16],    ; 115: region_type_cdf (4x2)
  [8 x [136 x i8]], ; 116: DPB CDF snapshot for f111(52B) + f114(36B) + f115(48B)
  [162 x i16],   ; 117: warp_mvp_cdf (warp[5], warp_newmv, warp_ref_idx[3], warpmv_with_mvd, warp_extend[3], warp_causal[4], mvprec_def[3], mvprec_rem[2][3])
  [8 x [324 x i8]], ; 118: DPB CDF snapshot for f117
  [2112 x i8],   ; 119: per-MI motion_mode(0..3) | mvprec_flag(4..5): above[2048] + left[64]
  [240 x i16],   ; 120: warp_delta_bawp_cdf (warp_delta_prec[22], warp_delta_param[2][2], warp_delta_sign, warp_interintra[3], bawp[2], bawp_explicit[3], bawp_explicit_scale)
  [8 x [480 x i8]], ; 121: DPB CDF snapshot for f120
  [50 x i16],    ; 122: amvd_sngl_cdf (amvd[4][3], amvd_joint, amvd_index[2])
  [8 x [100 x i8]], ; 123: DPB CDF snapshot for f122
  [40 x i16],    ; 124: comp_mode_sameref_cdf (5x8)
  [8 x [80 x i8]], ; 125: DPB CDF snapshot for f124
  [170 x i16],   ; 126: amvd_comp_cdf (amvd[9][3] @ 0..161, jmvd_amvd_scale_mode @ 162..168, pad @ 169)
  [8 x [340 x i8]], ; 127: DPB CDF snapshot for f126
  [8 x [72 x i8]],  ; 128: DPB CDF snapshot for core->105 (ccso_cdf)
  [8 x [12 x i8]],  ; 129: DPB CDF snapshot for core->109 (gdf_cdf)
  [3 x [80 x i8]],  ; 130: cur_ccso_params
  [8 x [240 x i8]], ; 131: dpb_ccso_params
  [3 x [4096 x i8]], ; 132: cur_ccso_map
  [8 x [1536 x i8]], ; 133: dpb_ccso_map (bit-packed: 3 planes x 512 bytes)
  [4096 x i8],       ; 134: cur_gdf_map
  [8 x [440 x i8]],  ; 135: DPB CDF snapshot for core->114..116 (tx_part fsc=1)
  [624 x i8],        ; 136: refmv_bank (mv[9][4][2][2]@0, cwp[3][4]@576, ref[4]@588, size[9]@596, idx[9]@605, hits0@614, hits1@615, avail@616)
  [688 x i8],        ; 137: warp_bank (mat[7][4][6]i32@0..671, size[7]@672..678, idx[7]@679..685, hits@686, pool_next@687)
  [6144 x i8],       ; 138: warp_pool (256 x 6 x i32)
  [8192 x i8],       ; 139: warp_r (64 x 128 bytes)
  [2048 x i8],       ; 140: warp_ra (2048 bytes)
  [8 x [1898 x i8]], ; 141: DPB CDF snapshot for core->76..78,82..87,90..95,103..104 (fsc,mrl,dip,stx,cctx,mhccp,bob,idtx,txtp_short1d)
  [8192 x i32],      ; 142: mi_orig_r (64 x 128 packed (mi_col & 0xFFFF) | (mi_row << 16))
  [2 x [2048 x i32]], ; 143: mi_orig_ra (2-bank SB-row parity above-SB origin)
  [2 x [2048 x i8]], ; 144: warp_ra_2 (2-bank SB-row parity above-SB warp_slot)
  [256 x [2 x i32]], ; 145: warp_lmv (un-splatted 2D center MVs for warp_pool slots 1..255)
  [42 x i16],        ; 146: tip_cdf (18) + tip_mode_cdf (6) + tip_drl_cdf (18)
  [8 x [84 x i8]],   ; 147: DPB CDF snapshot for field 146 (84 bytes)
  [8 x i32],         ; 148: TIP frame meta [0=fm,1=hf,2=wt,3=sm,4=r0,5=r1,6=sf0,7=sf1]
  [252 x i16],       ; 149: full comp0_ref[3][2] (36) + comp1_ref[3][2][6] (216)
  [8 x [504 x i8]],  ; 150: DPB CDF snapshot for field 149 (504 bytes)
  [12 x i16],        ; 151: opfl[2] CDF (12 i16s = 24 bytes)
  [8 x [24 x i8]],   ; 152: DPB CDF snapshot for field 151 (24 bytes)
  ptr,               ; 153: rp_traj (7 * iw8 * ih8 * 4 bytes, {i16 y, i16 x})
  ptr,               ; 154: rp_map (3 * 7 * iw8 * ih8 * 2 bytes, {i8 y, i8 x})
  i32,               ; 155: mv_traj_active (1 iff seq_mv_traj && tip_fm != 2 && rp_traj != null && rp_map != null)
  ptr,               ; 156: rmv_buf (caller-owned 8 * iw8 * ih8 bytes; null -> fallback mig+14*tot)
  [4096 x i8],       ; 157: cur_cdef_map (64x64-px CDEF strength index map, -1 = uncoded/skip)
  [8 x [228 x i8]],  ; 158: dpb_cdef_cdf (48B core->118 cdef_idx0_cdf + 144B core->119 cdef_idx_cdf + 36B core->122 intrabc_cdf)
  [256 x i32],       ; 159: sub8_mv (16x16 MI ring buffer of un-splatted mv[0] for sub8x8 chroma MC)
  i32,               ; 160: ibc_cfg (fh[7]&255 | allow_sct<<8 | seq_bawp<<9)
  [30 x i16],        ; 161: intrabc_ext_cdf (mode[6] @ 0, prec[6] @ 6, morph_pred[3][6] @ 12)
  [362 x i16],       ; 162: dmv_cdf (724B independent ts->cdf.dmv for IntraBC)
  [8 x [784 x i8]],  ; 163: dpb_ibc_cdf (60B f161 + 724B f162)
  [8 x i32],         ; 164: stk_xyoff (per-block scratch packed (y_off<<16)|(x_off&0xFFFF) for MM_WARP_EXTEND)
  [212992 x i8],     ; 165: lr_unit_flts (4096*16 Y @ 0 + 4096*18 U @ 65536 + 4096*18 V @ 139264)
  [2048 x i8],       ; 166: a_sb_mm_cache (snapshot of above-SB-row motion_mode per dav2d decode.c:4937)
  [8 x [320 x i8]]   ; 167: dpb_lr_bank (per-DPB-slot frame-level NS_WIENER filters + class metadata)
}

@avm_gdf_ref_dst_tbl = private constant [12 x i8] [
  i8 4, i8 0, i8 1, i8 2, i8 2, i8 2, i8 3, i8 3, i8 3, i8 3, i8 3, i8 4
], align 1

@avm_gdf_intra_params = external constant [6 x { [60 x i16], [4096 x i8] }]
@avm_gdf_inter_params = external constant [30 x { [60 x i16], [1000 x i8] }]

@avm_cwp_wt_tbl = private constant [10 x i8] [
  i8 8, i8 12, i8 4, i8 10, i8 6,
  i8 8, i8 12, i8 4, i8 20, i8 -4
], align 1

@avm_mfmv_div_mult = private constant [32 x i32] [
  i32 0, i32 16384, i32 8192, i32 5461, i32 4096, i32 3276, i32 2730, i32 2340,
  i32 2048, i32 1820, i32 1638, i32 1489, i32 1365, i32 1260, i32 1170, i32 1092,
  i32 1024, i32 963, i32 910, i32 862, i32 819, i32 780, i32 744, i32 712,
  i32 682, i32 655, i32 630, i32 606, i32 585, i32 564, i32 546, i32 528
], align 4

; External default inter CDF tables (ir/avm_v15_cdf_core.ll)
@avm_cdf_intra_inter = external constant [24 x i16]
@avm_cdf_tip = external constant [18 x i16]
@avm_cdf_tip_mode = external constant [6 x i16]
@avm_cdf_tip_drl = external constant [18 x i16]
@avm_cdf_comp0_ref_full = external constant [36 x i16]
@avm_cdf_comp1_ref_full = external constant [216 x i16]
@avm_cdf_opfl = external constant [12 x i16]
@avm_cdf_skip_txfm = external constant [36 x i16]
@avm_cdf_comp = external constant [30 x i16]
@avm_cdf_skip_mode = external constant [18 x i16]
@avm_cdf_skip_mode_drl = external constant [18 x i16]
@avm_cdf_comp_mode_joint = external constant [12 x i16]
@avm_cdf_comp_mode = external constant [45 x i16]
@avm_cdf_comp0_ref_0 = external constant [18 x i16]
@avm_cdf_comp1_ref_1 = external constant [36 x i16]
@avm_cdf_single_ref = external constant [108 x i16]
@avm_cdf_inter_single_mode = external constant [35 x i16]
@avm_cdf_drl = external constant [90 x i16]
@avm_cdf_switchable_interp = external constant [112 x i16]
@avm_cdf_nmvc = external constant [362 x i16]
@avm_cdf_inter_ext_tx_dct_idtx = external constant [72 x i16]
@avm_cdf_txtp_long32_dct1      = external constant [6 x i16]
@avm_cdf_txtp_inter_short1d    = external constant [72 x i16]
@avm_cdf_wiener_ns_all         = external constant [26 x i16]
@avm_cdf_rst_sw_pc             = external constant [18 x i16]
@avm_cdf_region_type           = external constant [24 x i16]
@avm_cdf_warp_mvp              = external constant [162 x i16]
@avm_cdf_warp_delta_bawp       = external constant [240 x i16]
@avm_cdf_amvd_sngl             = external constant [50 x i16]
@avm_cdf_comp_mode_sameref     = external constant [40 x i16]
@avm_cdf_amvd_comp             = external constant [170 x i16]
@avm_cdf_intrabc_ext           = external constant [30 x i16]
@avm_div_recip                 = external constant [129 x i16]

; [have_both 0..1][lh4 0..2][lw4 0..2][0=above, 1=left]
@avm_bawp_edge_tbl = private constant [36 x i8] [
  i8 2, i8 2,  i8 3, i8 2,  i8 4, i8 2,
  i8 2, i8 3,  i8 3, i8 3,  i8 4, i8 3,
  i8 2, i8 4,  i8 3, i8 4,  i8 4, i8 4,
  i8 2, i8 2,  i8 2, i8 2,  i8 4, i8 0,
  i8 2, i8 2,  i8 3, i8 3,  i8 3, i8 3,
  i8 0, i8 4,  i8 3, i8 3,  i8 4, i8 4
], align 1

@avm_bs_from_sh = private constant [49 x i8] [
  i8 28, i8 27, i8 26, i8 25, i8 28, i8 28, i8 28,
  i8 24, i8 23, i8 22, i8 21, i8 20, i8 28, i8 28,
  i8 19, i8 18, i8 17, i8 16, i8 15, i8 28, i8 28,
  i8 14, i8 13, i8 12, i8 11, i8 10, i8 28, i8 28,
  i8 28, i8 9,  i8 8,  i8 7,  i8 6,  i8 5,  i8 28,
  i8 28, i8 28, i8 28, i8 28, i8 4,  i8 3,  i8 2,
  i8 28, i8 28, i8 28, i8 28, i8 28, i8 1,  i8 0
], align 1
@avm_ns_wiener_range_y         = external constant [32 x i8]
@avm_ns_wiener_masks_y         = external constant [4 x i32]
@avm_ns_wiener_range_uv        = external constant [36 x i8]
@avm_ns_wiener_masks_uv        = external constant [3 x i32]
@avm_cdf_txtp_inter_all        = external constant [186 x i16]
@avm_cdf_cwp_idx               = external constant [24 x i16]
@avm_cdf_jmvd_scale_mode       = external constant [9 x i16]
@avm_cdf_refine_mv             = external constant [42 x i16]
@avm_cdf_interintra            = external constant [24 x i16]
@avm_cdf_interintra_mode       = external constant [32 x i16]
@avm_cdf_interintra_wedge      = external constant [6 x i16]
@avm_cdf_comp_type_masked      = external constant [72 x i16]
@avm_cdf_comp_type_weighted    = external constant [6 x i16]
@avm_cdf_wedge_quad            = external constant [8 x i16]
@avm_cdf_wedge_angle           = external constant [36 x i16]
@avm_cdf_wedge_dist            = external constant [8 x i16]
@avm_cdf_wedge_dist2           = external constant [7 x i16]
@avm_wedge_ad2idx              = external constant [80 x i8]
@avm_cdf_part_dir = external constant [264 x i16]
@avm_cdf_part_dir_uv = external constant [264 x i16]
@avm_cdf_part_ext = external constant [168 x i16]
@avm_cdf_part_4way = external constant [168 x i16]
@avm_cdf_part_ext_uv = external constant [168 x i16]
@avm_cdf_part_4way_uv = external constant [168 x i16]

@avm_inter_bt_split_grp = private constant [49 x i8] [
  i8 0,  i8 0,  i8 10, i8 0,  i8 0,  i8 0,  i8 0,
  i8 0,  i8 0,  i8 1,  i8 12, i8 0,  i8 0,  i8 0,
  i8 11, i8 1,  i8 1,  i8 2,  i8 14, i8 0,  i8 0,
  i8 0,  i8 13, i8 2,  i8 2,  i8 3,  i8 0,  i8 0,
  i8 0,  i8 0,  i8 15, i8 3,  i8 3,  i8 4,  i8 0,
  i8 0,  i8 0,  i8 0,  i8 0,  i8 5,  i8 6,  i8 7,
  i8 0,  i8 0,  i8 0,  i8 0,  i8 0,  i8 8,  i8 9
], align 1

@avm_inter_bt_dir_grp = private constant [49 x i8] [
  i8 0, i8 0, i8 0,  i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 0, i8 1,  i8 9, i8 0, i8 0, i8 0,
  i8 0, i8 2, i8 0,  i8 1, i8 9, i8 0, i8 0,
  i8 0, i8 10, i8 2,  i8 3, i8 4, i8 0, i8 0,
  i8 0, i8 0, i8 10, i8 5, i8 6, i8 0, i8 0,
  i8 0, i8 0, i8 0,  i8 0, i8 0, i8 7, i8 0,
  i8 0, i8 0, i8 0,  i8 0, i8 0, i8 0, i8 8
], align 1

@avm_inter_bt_ext_grp = private constant [25 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 0, i8 0, i8 3, i8 0,
  i8 0, i8 0, i8 0, i8 1, i8 5,
  i8 0, i8 4, i8 1, i8 1, i8 2,
  i8 0, i8 0, i8 6, i8 2, i8 2
], align 1

; AV2 temporal distance score lookup (pred_common.c:132)
@avm_temp_dist_score = private constant [7 x i32] [ i32 0, i32 64, i32 96, i32 112, i32 120, i32 124, i32 126 ], align 4

; AV2 MV projection div_mult table (mvref_common.h:480)
@avm_div_mult = private constant [32 x i32] [
  i32 0, i32 16384, i32 8192, i32 5461, i32 4096, i32 3276, i32 2730, i32 2340,
  i32 2048, i32 1820, i32 1638, i32 1489, i32 1365, i32 1260, i32 1170, i32 1092,
  i32 1024, i32 963, i32 910, i32 862, i32 819, i32 780, i32 744, i32 712,
  i32 682, i32 655, i32 630, i32 606, i32 585, i32 564, i32 546, i32 528
], align 4

; External functions from avm_v15_core_intra.ll, avm_v15_recon_txfm.ll, avm_v15_frame_hdr.ll, av2_spec_obu.ll
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare i32 @llvm.ctlz.i32(i32, i1)
declare i64 @llvm.ctlz.i64(i64, i1)
declare i32 @llvm.smin.i32(i32, i32)
declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.abs.i32(i32, i1)

declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_br_read_bit(ptr)
declare i32 @av2_br_read_uvlc(ptr)
declare i64 @av2_br_read_bits(ptr, i32)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_parse_seq_hdr_exact(ptr, ptr)
declare i32 @avm_v15_parse_frame_hdr_exact(ptr, ptr, i32, ptr)
declare i32 @avm_v15_parse_frame_hdr_lr(ptr, ptr, i32, ptr, i32, ptr)
declare i32 @avm_v15_parse_frame_hdr_ex(ptr, ptr, i32, ptr, i32, ptr, ptr)
declare i32 @avm_v15_get_shear_params(ptr, ptr, ptr)
declare void @avm_v15_get_gmv_2d(i32, ptr, i32, i32, i32, i32, i32, i32, i32, ptr, ptr)
declare void @avm_v15_warp_affine_block(ptr, i32, i32, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, ptr, ptr, i32)
declare void @avm_v15_ns_wiener_frame_y_8bit(ptr, ptr, ptr, i32, i32, i32, ptr, ptr, i32, ptr, i32)
declare void @avm_v15_ns_wiener_frame_uv_8bit(ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, ptr, ptr, i32, ptr, i32)
declare void @avm_v15_copy_lr_lpf_rows(ptr, ptr, i32, i32)
declare void @avm_v15_copy_lr_lpf_rows_uv(ptr, ptr, i32, i32)

declare void @avm_v15_msac_init(ptr, ptr, i64)
declare i32 @avm_v15_msac_read_symbol(ptr, ptr, i32, i32)
declare i32 @avm_v15_msac_read_bit(ptr)
declare i32 @avm_v15_msac_read_literal(ptr, i32)

declare void @avm_v15_core_ctx_init(ptr, i32, i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_decode_block_intra(ptr, ptr, i32, i32, i32)
declare i32 @avm_v15_get_last_tx_fl(ptr)
declare void @avm_v15_decode_bt_partition(ptr, ptr, ptr, i32, i32, i32, i32)
declare i32 @avm_v15_decode_txb_ex(ptr, ptr, i32, i32, i32, i32, ptr, i32, ptr)
declare void @avm_v15_clear_txb_ent(ptr, i32, i32, i32, i32)
declare void @avm_v15_clear_txb_ent_wh(ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_idct2d_wh_add_8bit(ptr, ptr, i32, i32, i32)
declare void @avm_v15_itx2d_wh_add_8bit(ptr, ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_cctx_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_idct2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_idct2d_dc_add_8bit(i32, ptr, i32, i32)
declare void @avm_v15_idct2d_rect_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_decode_block_intra_mt(ptr, ptr, i32, i32, i32, ptr)
declare void @avm_v15_idtx2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_itx2d_add_8bit(ptr, ptr, i32, i32, i32, i32)
declare void @avm_v15_mc_8bit(ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_iiblend_8bit(ptr, i32, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr)
declare void @avm_v15_w_mask_420_8bit(ptr, i32, ptr, ptr, i32, i32, ptr, i32, i32)
declare void @avm_v15_mask_blend_8bit(ptr, i32, ptr, ptr, i32, i32, ptr)
declare void @avm_v15_wedge_gen_masks(i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_mc_prep_16bit(ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_avg_prep_8bit(ptr, i32, ptr, ptr, i32, i32)
declare void @avm_v15_wtd_avg_prep_8bit(ptr, i32, ptr, ptr, i32, i32, i32)
declare void @avm_v15_refine_mv_pred_8bit(ptr, ptr, i32, i32, i32, ptr, ptr, ptr, ptr, i32, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32, i32)
declare void @avm_v15_opfl_pred_8bit(ptr, ptr, i32, i32, i32, ptr, ptr, ptr, ptr, i32, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32, i32)
declare void @avm_v15_tip_block_pred_8bit(ptr, ptr, i32, i32, i32, ptr, ptr, ptr, ptr, i32, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32)
declare i32 @avm_v15_lpf_q_thresh(i32)
declare i32 @avm_v15_lpf_side_thresh(i32)
declare void @avm_v15_deblock_plane_8bit(ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32)
declare void @avm_v15_cdef_frame_8bit(ptr, i32, ptr, ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_cdef_frame_ex_8bit(ptr, i32, ptr, ptr, i32, i32, i32, ptr, i32, i32, i32, i32, ptr, ptr, i32, ptr, ptr, ptr)
declare void @avm_v15_reset_cdf_arr(ptr, i32, i32)
declare void @avm_v15_reset_core_cdf_counts(ptr)
declare void @avm_v15_set_sct(ptr, i32)
declare void @avm_v15_set_sb_mask(ptr, i32)
declare void @avm_v15_set_delta_q(ptr, i32, i32)
declare void @avm_v15_set_qm(ptr, i32)
declare void @avm_v15_reset_tile_q(ptr)
declare void @avm_v15_decode_delta_q(ptr, ptr, i32, i32, i32)
declare void @avm_v15_decode_sb_ctrl(ptr, ptr, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_set_cdef(ptr, i32, ptr)
declare void @avm_v15_set_cfl(ptr, i32)
declare void @avm_v15_set_red_txtp(ptr, i32)
declare void @avm_v15_set_intra_tools_ext(ptr, i32)
declare void @avm_v15_set_tx_mode(ptr, i32)
declare void @avm_v15_set_ccso(ptr, i32)
declare void @avm_v15_set_gdf(ptr, i32)
declare void @avm_v15_set_filter_maps(ptr, ptr, ptr, i32)
declare void @avm_v15_set_lr_noskip(ptr, ptr)
declare void @avm_v15_pc_wiener_frame_y_8bit(ptr, ptr, ptr, i32, i32, i32, i32, ptr, i32, ptr, i32, ptr, i32)
declare void @avm_v15_ns_wiener_multi_frame_y_8bit(ptr, ptr, ptr, i32, i32, i32, i32, i32, ptr, ptr, i32, ptr, i32, ptr, i32)
@avm_lr_noskip_buf = internal global [131072 x i8] zeroinitializer, align 16
declare i32 @avm_v15_parse_frame_hdr_v2(ptr, ptr, i32, ptr, i32, ptr, ptr, ptr)
declare i32 @avm_v15_parse_frame_hdr_v3(ptr, ptr, i32, ptr, i32, ptr, ptr, ptr, ptr)
declare i32 @avm_v15_parse_frame_hdr_v4(ptr, ptr, i32, ptr, i32, ptr, ptr, ptr, ptr, ptr)
declare void @avm_v15_ccso_frame_8bit(ptr, ptr, ptr, ptr, i32, i32, i32, i32, ptr, ptr, i32, i32)
declare void @avm_v15_gdf_frame_8bit(ptr, ptr, ptr, i32, i32, i32, ptr, ptr, i32, i32)
declare i32  @avm_v15_read_tx_part(ptr, ptr, i32, i32, i32)
declare void @avm_v15_set_uv_dq(ptr, i32)
declare void @avm_v15_clear_cfl_blk(ptr, i32, i32, i32, i32)
declare void @avm_v15_clear_ym_blk(ptr, i32, i32, i32, i32)
declare ptr @avm_v15_get_pal_cdf(ptr)
declare void @avm_v15_reset_sb_row(ptr)
declare void @avm_v15_reset_sb_coded(ptr)
declare i32 @avm_v15_read_split_flag(ptr, ptr, i32, i32, i32)
declare void @avm_v15_set_part_ctx(ptr, i32, i32, i32)
declare void @avm_v15_set_part_ctx_rect(ptr, i32, i32, i32, i32)
declare void @avm_v15_mark_coded_and_dc(ptr, i32, i32, i32, i32)
declare void @avm_v15_mark_coded_rect(ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_clear_coded_rect(ptr, i32, i32, i32, i32)

; ============================================================================
; 1. Initialization & DPB Management
; ============================================================================

; Initialize inter decoder context with caller-provided buffers:
;   %core: >= 300 KB buffer for %AvmCoreCtx
;   %mi_grid: mir * mic * 16 bytes
;   %dpb_slab: 8 * (max_y_sz + 2 * max_uv_sz) bytes (each slot = slot_stride bytes)
;   %max_y_sz: stride_y * h_aligned, %max_uv_sz: stride_uv * (h_aligned / 2)
define void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mi_grid,
                              ptr %dpb_slab, i64 %max_y_sz, i64 %max_uv_sz) {
entry:
  call void @llvm.memset.p0.i64(ptr align 8 %ictx, i8 0, i64 2048, i1 false)
  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  store ptr %core, ptr %p_core, align 8
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  store ptr %mi_grid, ptr %p_mig, align 8
  %p_mt0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  store ptr null, ptr %p_mt0, align 8
  %p_im0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 108
  %p_lo0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 109
  %p_co0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 110
  store i32 0, ptr %p_im0, align 4
  store i32 0, ptr %p_lo0, align 4
  store i32 0, ptr %p_co0, align 4
  %uv2 = shl i64 %max_uv_sz, 1
  %slot_sz = add i64 %max_y_sz, %uv2
  br label %dpb_loop
dpb_loop:
  %s = phi i32 [ 0, %entry ], [ %s_n, %dpb_loop ]
  %s64 = zext i32 %s to i64
  %off = mul i64 %s64, %slot_sz
  %py = getelementptr inbounds i8, ptr %dpb_slab, i64 %off
  %pu = getelementptr inbounds i8, ptr %py, i64 %max_y_sz
  %pv = getelementptr inbounds i8, ptr %pu, i64 %max_uv_sz
  %p_dy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %s64
  %p_du = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %s64
  %p_dv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %s64
  %p_py = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %s64
  %p_pu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 46, i64 %s64
  %p_pv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 47, i64 %s64
  %p_val = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %s64
  store ptr %py, ptr %p_dy, align 8
  store ptr %pu, ptr %p_du, align 8
  store ptr %pv, ptr %p_dv, align 8
  store ptr %py, ptr %p_py, align 8
  store ptr %pu, ptr %p_pu, align 8
  store ptr %pv, ptr %p_pv, align 8
  store i32 0, ptr %p_val, align 4
  %s_n = add i32 %s, 1
  %done = icmp sge i32 %s_n, 8
  br i1 %done, label %exit, label %dpb_loop
exit:
  br label %clr_extra
clr_extra:
  %ei = phi i32 [ 8, %exit ], [ %ei_n, %clr_extra ]
  %ei64 = zext i32 %ei to i64
  %p_pye = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %ei64
  %p_pue = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 46, i64 %ei64
  %p_pve = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 47, i64 %ei64
  store ptr null, ptr %p_pye, align 8
  store ptr null, ptr %p_pue, align 8
  store ptr null, ptr %p_pve, align 8
  %ei_n = add nuw nsw i32 %ei, 1
  %ei_d = icmp sge i32 %ei_n, 13
  br i1 %ei_d, label %clr_inf, label %clr_extra
clr_inf:
  %p_inf0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 0
  %p_inf1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 1
  %p_inf2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 2
  %p_inf3 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 3
  %p_infp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 49
  store ptr null, ptr %p_inf0, align 8
  store ptr null, ptr %p_inf1, align 8
  store ptr null, ptr %p_inf2, align 8
  store ptr null, ptr %p_inf3, align 8
  store i32 0, ptr %p_infp, align 4
  %p_lrm0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 72
  %p_lri0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 73
  %p_lru0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 74
  store i32 0, ptr %p_lrm0, align 4
  store i32 0, ptr %p_lri0, align 4
  store ptr null, ptr %p_lru0, align 8
  %p_lfp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 112
  %p_wb0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 113
  store ptr null, ptr %p_lfp0, align 8
  call void @llvm.memset.p0.i64(ptr align 1 %p_wb0, i8 0, i64 240, i1 false)
  %p_rb0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  call void @llvm.memset.p0.i64(ptr align 1 %p_rb0, i8 0, i64 624, i1 false)
  %p_wbk0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137
  call void @llvm.memset.p0.i64(ptr align 1 %p_wbk0, i8 0, i64 688, i1 false)
  %p_wr0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 139
  call void @llvm.memset.p0.i64(ptr align 1 %p_wr0, i8 0, i64 8192, i1 false)
  %p_wra0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 140
  call void @llvm.memset.p0.i64(ptr align 1 %p_wra0, i8 0, i64 2048, i1 false)
  %p_mor0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 142
  call void @llvm.memset.p0.i64(ptr align 4 %p_mor0, i8 0, i64 32768, i1 false)
  %p_mra0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143
  call void @llvm.memset.p0.i64(ptr align 4 %p_mra0, i8 0, i64 16384, i1 false)
  %p_w2a0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144
  call void @llvm.memset.p0.i64(ptr align 1 %p_w2a0, i8 0, i64 4096, i1 false)
  %p_wlm0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 145
  call void @llvm.memset.p0.i64(ptr align 4 %p_wlm0, i8 0, i64 2048, i1 false)
  %p_f148 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148
  call void @llvm.memset.p0.i64(ptr align 4 %p_f148, i8 0, i64 32, i1 false)
  %p_f153 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  store ptr null, ptr %p_f153
  %p_f154 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 154
  store ptr null, ptr %p_f154
  %p_f155 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 155
  store i32 0, ptr %p_f155
  %p_f156 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  store ptr null, ptr %p_f156
  %p_f167 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 167, i64 0, i64 0
  call void @llvm.memset.p0.i64(ptr align 1 %p_f167, i8 0, i64 2560, i1 false)
  ret void
}

; Optional extra DPB pool buffer slot (8..12) for zero-copy & async multi-frame pipelining
define void @avm_v15_dec_set_pool_slot(ptr %ictx, i32 %slot, ptr %y, ptr %u, ptr %v) {
entry:
  %s64 = zext i32 %slot to i64
  %p_py = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %s64
  %p_pu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 46, i64 %s64
  %p_pv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 47, i64 %s64
  store ptr %y, ptr %p_py, align 8
  store ptr %u, ptr %p_pu, align 8
  store ptr %v, ptr %p_pv, align 8
  ret void
}

define void @avm_v15_dec_set_extra_dpb(ptr %ictx, ptr %y8, ptr %u8, ptr %v8) {
entry:
  call void @avm_v15_dec_set_pool_slot(ptr %ictx, i32 8, ptr %y8, ptr %u8, ptr %v8)
  ret void
}

define void @avm_v15_dec_set_mi_grid(ptr %ictx, ptr %mig) {
entry:
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  store ptr %mig, ptr %p_mig, align 8
  ret void
}

; Find a DPB pool buffer index (0..7) not held by any unrefreshed valid DPB slot
define internal i32 @avm_dpb_find_free_buf(ptr %ictx, i32 %rff) {
entry:
  br label %bloop
bloop:
  %b = phi i32 [ 0, %entry ], [ %b_n, %bnext ]
  %bd = icmp sge i32 %b, 8
  br i1 %bd, label %ret0, label %bchk
bchk:
  %b64 = zext i32 %b to i64
  %p_py = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %b64
  %cand = load ptr, ptr %p_py, align 8
  br label %sloop
sloop:
  %s = phi i32 [ 0, %bchk ], [ %s_n, %snext ]
  %sd = icmp sge i32 %s, 8
  br i1 %sd, label %ret_b, label %schk
schk:
  %bit = shl i32 1, %s
  %ref = and i32 %rff, %bit
  %is_ref = icmp ne i32 %ref, 0
  br i1 %is_ref, label %snext, label %schk_v
schk_v:
  %s64 = zext i32 %s to i64
  %p_v = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %s64
  %v = load i32, ptr %p_v, align 4
  %is_v = icmp ne i32 %v, 0
  br i1 %is_v, label %schk_p, label %snext
schk_p:
  %p_dy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %s64
  %dy = load ptr, ptr %p_dy, align 8
  %eq = icmp eq ptr %dy, %cand
  br i1 %eq, label %bnext, label %snext
snext:
  %s_n = add nuw nsw i32 %s, 1
  br label %sloop
bnext:
  %b_n = add nuw nsw i32 %b, 1
  br label %bloop
ret_b:
  ret i32 %b
ret0:
  ret i32 0
}

; Find a DPB pool buffer index (0..12) not held by any valid DPB slot and != excl0, != excl1
define internal i32 @avm_dpb_find_scratch_idx(ptr %ictx, ptr %excl0, ptr %excl1) {
entry:
  %r = call i32 @avm_dpb_find_scratch_idx3(ptr %ictx, ptr %excl0, ptr %excl1, ptr null)
  ret i32 %r
}

define internal i32 @avm_dpb_find_scratch_idx3(ptr %ictx, ptr %excl0, ptr %excl1, ptr %excl2) {
entry:
  br label %bloop
bloop:
  %b = phi i32 [ 0, %entry ], [ %b_n, %bnext ]
  %bd = icmp sge i32 %b, 13
  br i1 %bd, label %ret0, label %bchk
bchk:
  %b64 = zext i32 %b to i64
  %p_py = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %b64
  %cand = load ptr, ptr %p_py, align 8
  %c_null = icmp eq ptr %cand, null
  %c_e0   = icmp eq ptr %cand, %excl0
  %c_e1   = icmp eq ptr %cand, %excl1
  %c_e2   = icmp eq ptr %cand, %excl2
  %bad0   = or i1 %c_null, %c_e0
  %bad1   = or i1 %bad0, %c_e1
  %bad2   = or i1 %bad1, %c_e2
  br i1 %bad2, label %bnext, label %sloop
sloop:
  %s = phi i32 [ 0, %bchk ], [ %s_n, %snext ]
  %sd = icmp sge i32 %s, 8
  br i1 %sd, label %ret_b, label %schk
schk:
  %s64 = zext i32 %s to i64
  %p_v = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %s64
  %v = load i32, ptr %p_v, align 4
  %is_v = icmp ne i32 %v, 0
  br i1 %is_v, label %schk_p, label %snext
schk_p:
  %p_dy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %s64
  %dy = load ptr, ptr %p_dy, align 8
  %eq = icmp eq ptr %dy, %cand
  br i1 %eq, label %bnext, label %snext
snext:
  %s_n = add nuw nsw i32 %s, 1
  br label %sloop
bnext:
  %b_n = add nuw nsw i32 %b, 1
  br label %bloop
ret_b:
  ret i32 %b
ret0:
  ret i32 0
}

define internal i32 @avm_inv_recenter_w(i32 %r, i32 %v) alwaysinline {
entry:
  %r2   = shl i32 %r, 1
  %gt   = icmp ugt i32 %v, %r2
  %odd  = and i32 %v, 1
  %is_o = icmp ne i32 %odd, 0
  %vp1  = add i32 %v, 1
  %vo   = lshr i32 %vp1, 1
  %ro   = sub i32 %r, %vo
  %ve   = lshr i32 %v, 1
  %re   = add i32 %r, %ve
  %c1   = select i1 %is_o, i32 %ro, i32 %re
  %res  = select i1 %gt, i32 %v, i32 %c1
  ret i32 %res
}

; Exact AV2 per-LR-unit NS_WIENER filter decoding (dav2d read_wiener_ref + read_wiener_filter)
define internal i32 @avm_v15_msac_read_wiener_unit(ptr %ictx, ptr %core, ptr %m, i32 %plane, ptr %out_flt) {
entry:
  %tmp_flt = alloca [18 x i8], align 1
  %is_uv_b = icmp ne i32 %plane, 0
  %n_feat  = select i1 %is_uv_b, i32 18, i32 16
  %n_f64   = zext i32 %n_feat to i64
  %bank_off = mul i32 %plane, 80
  %bank_o64 = zext i32 %bank_off to i64
  %bank    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 113, i64 %bank_o64
  %p_bsz   = getelementptr inbounds i8, ptr %bank, i64 72
  %p_bidx  = getelementptr inbounds i8, ptr %bank, i64 73
  %bsz8    = load i8, ptr %p_bsz, align 1
  %bidx8   = load i8, ptr %p_bidx, align 1
  %b_size  = zext i8 %bsz8 to i32
  %b_idx   = zext i8 %bidx8 to i32
  %wb_empty = icmp eq i32 %b_size, 0
  br i1 %wb_empty, label %wb_init_prep, label %wb_ready

wb_init_prep:
  %rng_init = select i1 %is_uv_b, ptr @avm_ns_wiener_range_uv, ptr @avm_ns_wiener_range_y
  br label %wb_init_lp
wb_init_lp:
  %mi_w    = phi i32 [ 0, %wb_init_prep ], [ %mi_wn, %wb_init_body ]
  %mi_done = icmp sge i32 %mi_w, %n_feat
  br i1 %mi_done, label %wb_ready, label %wb_init_body
wb_init_body:
  %mi_r0   = shl i32 %mi_w, 1
  %mi_r0_64 = zext i32 %mi_r0 to i64
  %mi_r1_64 = add nuw nsw i64 %mi_r0_64, 1
  %p_mnb   = getelementptr inbounds i8, ptr %rng_init, i64 %mi_r0_64
  %p_mmn   = getelementptr inbounds i8, ptr %rng_init, i64 %mi_r1_64
  %mnb8    = load i8, ptr %p_mnb, align 1
  %mmn8    = load i8, ptr %p_mmn, align 1
  %mnb     = zext i8 %mnb8 to i32
  %mmn     = sext i8 %mmn8 to i32
  %mnb_m1  = sub i32 %mnb, 1
  %m_half  = shl i32 1, %mnb_m1
  %m_mid   = add i32 %mmn, %m_half
  %m_mid8  = trunc i32 %m_mid to i8
  %mi_64   = zext i32 %mi_w to i64
  %p_bk0   = getelementptr inbounds i8, ptr %bank, i64 %mi_64
  store i8 %m_mid8, ptr %p_bk0, align 1
  %mi_wn   = add nuw nsw i32 %mi_w, 1
  br label %wb_init_lp

wb_ready:
  %exact_m = call i32 @avm_v15_msac_read_bit(ptr %m)
  %r_lim   = sub i32 %b_size, 1
  br label %ref_lp
ref_lp:
  %r_i     = phi i32 [ 0, %wb_ready ], [ %r_n, %ref_next ]
  %r_done  = icmp sge i32 %r_i, %r_lim
  br i1 %r_done, label %ref_fin, label %ref_chk
ref_chk:
  %rf_b    = call i32 @avm_v15_msac_read_bit(ptr %m)
  %rf_hit  = icmp ne i32 %rf_b, 0
  br i1 %rf_hit, label %ref_fin, label %ref_next
ref_next:
  %r_n     = add nuw nsw i32 %r_i, 1
  br label %ref_lp
ref_fin:
  %r_fin   = phi i32 [ %r_i, %ref_lp ], [ %r_i, %ref_chk ]
  %rs_0    = sub i32 %b_idx, %r_fin
  %rs_slot = and i32 %rs_0, 3
  %rs_off  = mul i32 %rs_slot, 18
  %rs_o64  = zext i32 %rs_off to i64
  %ref_flt = getelementptr inbounds i8, ptr %bank, i64 %rs_o64
  %is_em   = icmp ne i32 %exact_m, 0
  br i1 %is_em, label %em_path, label %rd_flt

em_path:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %tmp_flt, ptr align 1 %ref_flt, i64 %n_f64, i1 false)
  %bsz_z   = icmp eq i32 %b_size, 0
  br i1 %bsz_z, label %em_set1, label %flt_done
em_set1:
  store i8 1, ptr %p_bsz, align 1
  br label %flt_done

rd_flt:
  call void @llvm.memset.p0.i64(ptr align 1 %tmp_flt, i8 0, i64 18, i1 false)
  %f39_w   = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 39
  %upd     = load i32, ptr %f39_w, align 4
  %len_off = select i1 %is_uv_b, i64 6, i64 0
  %cdf_len = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111, i64 %len_off
  %max_s   = select i1 %is_uv_b, i32 2, i32 3
  br label %s_lp
s_lp:
  %s_i     = phi i32 [ 0, %rd_flt ], [ %s_n, %s_next ]
  %s_done  = icmp sge i32 %s_i, %max_s
  br i1 %s_done, label %s_fin, label %s_rd
s_rd:
  %s_fnd   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %cdf_len, i32 2, i32 %upd)
  %s_brk   = icmp eq i32 %s_fnd, 0
  br i1 %s_brk, label %s_fin, label %s_next
s_next:
  %s_n     = add nuw nsw i32 %s_i, 1
  br label %s_lp
s_fin:
  %s_val   = phi i32 [ %s_i, %s_lp ], [ %s_i, %s_rd ]
  %s_64    = zext i32 %s_val to i64
  %p_msky  = getelementptr inbounds [4 x i32], ptr @avm_ns_wiener_masks_y,  i64 0, i64 %s_64
  %p_mskuv = getelementptr inbounds [3 x i32], ptr @avm_ns_wiener_masks_uv, i64 0, i64 %s_64
  %p_msk   = select i1 %is_uv_b, ptr %p_mskuv, ptr %p_msky
  %mask    = load i32, ptr %p_msk, align 4
  %s_nz    = icmp ne i32 %s_val, 0
  %do_as   = and i1 %is_uv_b, %s_nz
  br i1 %do_as, label %rd_asym, label %taps_prep
rd_asym:
  %cdf_sym = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111, i64 12
  %asym_r  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %cdf_sym, i32 2, i32 %upd)
  br label %taps_prep
taps_prep:
  %asym    = phi i32 [ 0, %s_fin ], [ %asym_r, %rd_asym ]
  %asym_b  = icmp ne i32 %asym, 0
  %rng_ptr = select i1 %is_uv_b, ptr @avm_ns_wiener_range_uv, ptr @avm_ns_wiener_range_y
  %cdf_cf  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111, i64 18
  br label %tap_lp
tap_lp:
  %ti      = phi i32 [ 0, %taps_prep ], [ %ti_n, %tap_next ]
  %tm      = phi i32 [ %mask, %taps_prep ], [ %tm_n, %tap_next ]
  %t_done  = icmp sge i32 %ti, %n_feat
  br i1 %t_done, label %taps_end, label %tap_chk
tap_chk:
  %t_bit   = and i32 %tm, 1
  %t_on    = icmp ne i32 %t_bit, 0
  br i1 %t_on, label %tap_dec, label %tap_skip
tap_skip:
  %ti_sk   = add nuw nsw i32 %ti, 1
  %tm_sk   = lshr i32 %tm, 1
  br label %tap_next
tap_dec:
  %r_idx0  = shl i32 %ti, 1
  %r_idx0_64 = zext i32 %r_idx0 to i64
  %r_idx1_64 = add nuw nsw i64 %r_idx0_64, 1
  %p_nb    = getelementptr inbounds i8, ptr %rng_ptr, i64 %r_idx0_64
  %p_mn    = getelementptr inbounds i8, ptr %rng_ptr, i64 %r_idx1_64
  %nb8     = load i8, ptr %p_nb, align 1
  %mn8     = load i8, ptr %p_mn, align 1
  %nb      = zext i8 %nb8 to i32
  %mn      = sext i8 %mn8 to i32
  %ti64    = zext i32 %ti to i64
  %p_rf    = getelementptr inbounds i8, ptr %ref_flt, i64 %ti64
  %rf8     = load i8, ptr %p_rf, align 1
  %rf      = sext i8 %rf8 to i32
  %bin     = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %cdf_cf, i32 4, i32 %upd)
  %bin_z0  = icmp eq i32 %bin, 0
  %bin_z   = zext i1 %bin_z0 to i32
  %rb0     = add i32 %nb, %bin
  %rb1     = add i32 %rb0, %bin_z
  %rem_b   = sub i32 %rb1, 4
  %rem     = call i32 @avm_v15_msac_read_literal(ptr %m, i32 %rem_b)
  %bin_nz  = icmp ne i32 %bin, 0
  %b_sh    = sub i32 %rb0, 4
  %b_sh_c  = call i32 @llvm.smax.i32(i32 %b_sh, i32 0)
  %base1   = shl i32 1, %b_sh_c
  %base    = select i1 %bin_nz, i32 %base1, i32 0
  %v_val   = add i32 %base, %rem
  %ref_u   = sub i32 %rf, %mn
  %n_u     = shl i32 1, %nb
  %ref2    = shl i32 %ref_u, 1
  %le_half = icmp sle i32 %ref2, %n_u
  br i1 %le_half, label %rec_lo, label %rec_hi
rec_lo:
  %vu_lo   = call i32 @avm_inv_recenter_w(i32 %ref_u, i32 %v_val)
  br label %rec_done
rec_hi:
  %nm1     = sub i32 %n_u, 1
  %mr      = sub i32 %nm1, %ref_u
  %ir      = call i32 @avm_inv_recenter_w(i32 %mr, i32 %v_val)
  %vu_hi   = sub i32 %nm1, %ir
  br label %rec_done
rec_done:
  %vu      = phi i32 [ %vu_lo, %rec_lo ], [ %vu_hi, %rec_hi ]
  %fv      = add i32 %vu, %mn
  %fv8     = trunc i32 %fv to i8
  %p_tf0   = getelementptr inbounds [18 x i8], ptr %tmp_flt, i64 0, i64 %ti64
  store i8 %fv8, ptr %p_tf0, align 1
  %ge6     = icmp sge i32 %ti, 6
  %do_dup  = and i1 %asym_b, %ge6
  br i1 %do_dup, label %tap_dup, label %tap_one
tap_dup:
  %tip1_64 = add nuw nsw i64 %ti64, 1
  %p_tf1   = getelementptr inbounds [18 x i8], ptr %tmp_flt, i64 0, i64 %tip1_64
  store i8 %fv8, ptr %p_tf1, align 1
  %ti_d2   = add nuw nsw i32 %ti, 2
  %tm_d2   = lshr i32 %tm, 2
  br label %tap_next
tap_one:
  %ti_d1   = add nuw nsw i32 %ti, 1
  %tm_d1   = lshr i32 %tm, 1
  br label %tap_next
tap_next:
  %ti_n    = phi i32 [ %ti_sk, %tap_skip ], [ %ti_d2, %tap_dup ], [ %ti_d1, %tap_one ]
  %tm_n    = phi i32 [ %tm_sk, %tap_skip ], [ %tm_d2, %tap_dup ], [ %tm_d1, %tap_one ]
  br label %tap_lp

taps_end:
  %bidx_p1 = add i32 %b_idx, 1
  %bidx_n  = and i32 %bidx_p1, 3
  %bidx_n8 = trunc i32 %bidx_n to i8
  store i8 %bidx_n8, ptr %p_bidx, align 1
  %boff_n  = mul i32 %bidx_n, 18
  %boff_64 = zext i32 %boff_n to i64
  %dst_bk  = getelementptr inbounds i8, ptr %bank, i64 %boff_64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst_bk, ptr align 1 %tmp_flt, i64 %n_f64, i1 false)
  %bsz_lt4 = icmp slt i32 %b_size, 4
  br i1 %bsz_lt4, label %bsz_inc, label %flt_done
bsz_inc:
  %bsz_p1  = add i32 %b_size, 1
  %bsz_p18 = trunc i32 %bsz_p1 to i8
  store i8 %bsz_p18, ptr %p_bsz, align 1
  br label %flt_done

flt_done:
  %has_out = icmp ne ptr %out_flt, null
  br i1 %has_out, label %cp_out, label %nz_chk
cp_out:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %out_flt, ptr align 1 %tmp_flt, i64 %n_f64, i1 false)
  br label %nz_chk
nz_chk:
  %ni      = phi i32 [ 0, %flt_done ], [ 0, %cp_out ], [ %ni_n, %nz_lp ]
  %n_done  = icmp sge i32 %ni, %n_feat
  br i1 %n_done, label %ret_0, label %nz_lp
nz_lp:
  %ni64    = zext i32 %ni to i64
  %p_nzv   = getelementptr inbounds [18 x i8], ptr %tmp_flt, i64 0, i64 %ni64
  %nzv8    = load i8, ptr %p_nzv, align 1
  %nzv_is0 = icmp eq i8 %nzv8, 0
  %ni_n    = add nuw nsw i32 %ni, 1
  br i1 %nzv_is0, label %nz_chk, label %ret_1
ret_1:
  ret i32 1
ret_0:
  ret i32 0
}

; Decode AV2 per-SB NS_WIENER Y restoration unit flag (dav2d read_sb_restoration)
define internal void @avm_dec_sb_restoration(ptr %ictx, ptr %core, ptr %m,
                                             i32 %sb_r, i32 %sb_c,
                                             i32 %r0_mi, i32 %r1_mi, i32 %mic,
                                             i32 %p_mask) {
entry:
  %p_lri = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 73
  %lri   = load i32, ptr %p_lri, align 4
  %do_y_m = and i32 %p_mask, 1
  %do_y_b = icmp ne i32 %do_y_m, 0
  br i1 %do_y_b, label %chk_y, label %chk_uv
chk_y:
  %rty   = and i32 %lri, 15
  %is_ns = icmp ne i32 %rty, 0
  br i1 %is_ns, label %chk_pos, label %chk_uv
chk_pos:
  %uy0   = lshr i32 %lri, 8
  %uy    = and i32 %uy0, 15
  %usz   = shl i32 1, %uy
  %umsk  = sub i32 %usz, 1
  %husz  = lshr i32 %usz, 1
  %tx    = shl i32 %sb_c, 2
  %dy_mi = sub i32 %sb_r, %r0_mi
  %ty    = shl i32 %dy_mi, 2
  %txy   = or i32 %tx, %ty
  %rem   = and i32 %txy, %umsk
  %alg   = icmp eq i32 %rem, 0
  br i1 %alg, label %chk_bnd, label %chk_uv
chk_bnd:
  %fx    = shl i32 %sb_c, 2
  %fy    = shl i32 %sb_r, 2
  %tw    = shl i32 %mic, 2
  %th    = shl i32 %r1_mi, 2
  %ty_nz = icmp ne i32 %ty, 0
  %fy_h  = add i32 %fy, %husz
  %fy_ov = icmp sgt i32 %fy_h, %th
  %sk_y  = and i1 %ty_nz, %fy_ov
  %tx_nz = icmp ne i32 %tx, 0
  %fx_h  = add i32 %fx, %husz
  %fx_ov = icmp sgt i32 %fx_h, %tw
  %sk_x  = and i1 %tx_nz, %fx_ov
  %skip  = or i1 %sk_y, %sk_x
  br i1 %skip, label %chk_uv, label %rd_sym
rd_sym:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %is_sw = icmp eq i32 %rty, 3
  br i1 %is_sw, label %rd_sw, label %rd_chk_pc
rd_sw:
  %c_sw0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 114, i64 0
  %b_sw0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %c_sw0, i32 2, i32 %upd)
  %sw_n  = icmp ne i32 %b_sw0, 0
  br i1 %sw_n, label %rd_sym_join, label %rd_sw1
rd_sw1:
  %c_sw1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 114, i64 6
  %b_sw1 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %c_sw1, i32 2, i32 %upd)
  %sw_pc = icmp ne i32 %b_sw1, 0
  %lr_sw = select i1 %sw_pc, i32 1, i32 2
  br label %rd_sym_join
rd_chk_pc:
  %is_pc = icmp eq i32 %rty, 1
  br i1 %is_pc, label %rd_pc, label %rd_ns_y
rd_pc:
  %c_pc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 114, i64 12
  %b_pc  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %c_pc, i32 2, i32 %upd)
  %pc_on = icmp ne i32 %b_pc, 0
  %lr_pc = select i1 %pc_on, i32 1, i32 0
  br label %rd_sym_join
rd_ns_y:
  %cdf   = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 68, i64 0
  %b_ns  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %cdf, i32 2, i32 %upd)
  %ns_on = icmp ne i32 %b_ns, 0
  %lr_ns = select i1 %ns_on, i32 2, i32 0
  br label %rd_sym_join
rd_sym_join:
  %lr_type = phi i32 [ 0, %rd_sw ], [ %lr_sw, %rd_sw1 ], [ %lr_pc, %rd_pc ], [ %lr_ns, %rd_ns_y ]
  %is_ns_u = icmp eq i32 %lr_type, 2
  %is_pc_u = icmp eq i32 %lr_type, 1
  %sym     = zext i1 %is_ns_u to i32
  %u_code0 = select i1 %is_pc_u, i32 2, i32 %sym
  %p_lru = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 74
  %lru   = load ptr, ptr %p_lru, align 8
  %has_u = icmp ne ptr %lru, null
  br i1 %has_u, label %st_u, label %chk_uv
st_u:
  %sr64 = lshr i32 %sb_r, 4
  %sc64 = lshr i32 %sb_c, 4
  %ur   = shl i32 %sr64, 6
  %uidx = or i32 %ur, %sc64
  %ui64 = zext i32 %uidx to i64
  %pu   = getelementptr inbounds i8, ptr %lru, i64 %ui64
  %s8   = trunc i32 %u_code0 to i8
  store i8 %s8, ptr %pu, align 1
  br label %chk_y_unit
chk_y_unit:
  %y_on  = icmp ne i32 %sym, 0
  %y_ffm = and i32 %lri, 16
  %y_nff = icmp eq i32 %y_ffm, 0
  %do_yw = and i1 %y_on, %y_nff
  br i1 %do_yw, label %rd_y_unit, label %chk_uv
rd_y_unit:
  %p_lfpy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 112
  %lfpy   = load ptr, ptr %p_lfpy, align 8
  %has_ly = icmp ne ptr %lfpy, null
  br i1 %has_ly, label %rd_y_unit_p, label %rd_y_unit_c
rd_y_unit_p:
  %y_foff   = shl nuw nsw i64 %ui64, 4
  %lfpy_off = getelementptr inbounds i8, ptr %lfpy, i64 %y_foff
  br label %rd_y_unit_c
rd_y_unit_c:
  %out_y  = phi ptr [ null, %rd_y_unit ], [ %lfpy_off, %rd_y_unit_p ]
  %y_unz  = call i32 @avm_v15_msac_read_wiener_unit(ptr %ictx, ptr %core, ptr %m, i32 0, ptr %out_y)
  %y_unz_b = icmp ne i32 %y_unz, 0
  br i1 %y_unz_b, label %set_y_unz, label %chk_uv
set_y_unz:
  %lri_y0 = load i32, ptr %p_lri, align 4
  %lri_y1 = or i32 %lri_y0, 16777216
  store i32 %lri_y1, ptr %p_lri, align 4
  br label %chk_uv

chk_uv:
  %do_uv_m = and i32 %p_mask, 2
  %do_uv_b = icmp ne i32 %do_uv_m, 0
  %uv_bits = and i32 %lri, 196608 ; bit 16 (U) | bit 17 (V)
  %has_uv0 = icmp ne i32 %uv_bits, 0
  %has_uv  = and i1 %do_uv_b, %has_uv0
  br i1 %has_uv, label %chk_uv_pos, label %done
chk_uv_pos:
  %uuv0  = lshr i32 %lri, 20
  %uuv   = and i32 %uuv0, 15
  %usz_c = shl i32 1, %uuv
  %umskc = sub i32 %usz_c, 1
  %huszc = lshr i32 %usz_c, 1
  %tx_c  = shl i32 %sb_c, 1
  %dy_c  = sub i32 %sb_r, %r0_mi
  %ty_c  = shl i32 %dy_c, 1
  %txyc  = or i32 %tx_c, %ty_c
  %remc  = and i32 %txyc, %umskc
  %algc  = icmp eq i32 %remc, 0
  br i1 %algc, label %chk_uv_bnd, label %done
chk_uv_bnd:
  %fx_c  = shl i32 %sb_c, 1
  %fy_c  = shl i32 %sb_r, 1
  %tw_c  = shl i32 %mic, 1
  %th_c  = shl i32 %r1_mi, 1
  %tyc_nz = icmp ne i32 %ty_c, 0
  %fyc_h  = add i32 %fy_c, %huszc
  %fyc_ov = icmp sgt i32 %fyc_h, %th_c
  %sk_yc  = and i1 %tyc_nz, %fyc_ov
  %txc_nz = icmp ne i32 %tx_c, 0
  %fxc_h  = add i32 %fx_c, %huszc
  %fxc_ov = icmp sgt i32 %fxc_h, %tw_c
  %sk_xc  = and i1 %txc_nz, %fxc_ov
  %skip_c = or i1 %sk_yc, %sk_xc
  br i1 %skip_c, label %done, label %rd_uv_prep
rd_uv_prep:
  %f39c  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 39
  %updc  = load i32, ptr %f39c, align 4
  %cdfc  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 68, i64 0
  %plruc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 74
  %lruc  = load ptr, ptr %plruc, align 8
  %hasuc = icmp ne ptr %lruc, null
  %src64 = lshr i32 %sb_r, 4
  %scc64 = lshr i32 %sb_c, 4
  %urc   = shl i32 %src64, 6
  %uidxc = or i32 %urc, %scc64
  %uic64 = zext i32 %uidxc to i64
  %u_onb = and i32 %lri, 65536
  %u_is  = icmp ne i32 %u_onb, 0
  br i1 %u_is, label %rd_u_sym, label %chk_v_sym
rd_u_sym:
  %sym_u = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %cdfc, i32 2, i32 %updc)
  br i1 %hasuc, label %st_u_sym, label %chk_v_sym
st_u_sym:
  %ui_u  = add nuw nsw i64 %uic64, 4096
  %pu_u  = getelementptr inbounds i8, ptr %lruc, i64 %ui_u
  %su8   = trunc i32 %sym_u to i8
  store i8 %su8, ptr %pu_u, align 1
  br label %chk_u_unit
chk_u_unit:
  %u_on  = icmp ne i32 %sym_u, 0
  %u_ffm = and i32 %lri, 262144
  %u_nff = icmp eq i32 %u_ffm, 0
  %do_uw = and i1 %u_on, %u_nff
  br i1 %do_uw, label %rd_u_unit, label %chk_v_sym
rd_u_unit:
  %p_lfpu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 112
  %lfpu   = load ptr, ptr %p_lfpu, align 8
  %has_lu = icmp ne ptr %lfpu, null
  br i1 %has_lu, label %rd_u_unit_p, label %rd_u_unit_c
rd_u_unit_p:
  %u_foff0  = mul nuw nsw i64 %uic64, 18
  %u_foff   = add nuw nsw i64 %u_foff0, 65536
  %lfpu_off = getelementptr inbounds i8, ptr %lfpu, i64 %u_foff
  br label %rd_u_unit_c
rd_u_unit_c:
  %out_u  = phi ptr [ null, %rd_u_unit ], [ %lfpu_off, %rd_u_unit_p ]
  %u_unz  = call i32 @avm_v15_msac_read_wiener_unit(ptr %ictx, ptr %core, ptr %m, i32 1, ptr %out_u)
  %u_unz_b = icmp ne i32 %u_unz, 0
  br i1 %u_unz_b, label %set_u_unz, label %chk_v_sym
set_u_unz:
  %lri_u0 = load i32, ptr %p_lri, align 4
  %lri_u1 = or i32 %lri_u0, 33554432
  store i32 %lri_u1, ptr %p_lri, align 4
  br label %chk_v_sym
chk_v_sym:
  %v_onb = and i32 %lri, 131072
  %v_is  = icmp ne i32 %v_onb, 0
  br i1 %v_is, label %rd_v_sym, label %done
rd_v_sym:
  %sym_v = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %cdfc, i32 2, i32 %updc)
  br i1 %hasuc, label %st_v_sym, label %done
st_v_sym:
  %ui_v  = add nuw nsw i64 %uic64, 8192
  %pu_v  = getelementptr inbounds i8, ptr %lruc, i64 %ui_v
  %sv8   = trunc i32 %sym_v to i8
  store i8 %sv8, ptr %pu_v, align 1
  br label %chk_v_unit
chk_v_unit:
  %v_on  = icmp ne i32 %sym_v, 0
  %v_ffm = and i32 %lri, 524288
  %v_nff = icmp eq i32 %v_ffm, 0
  %do_vw = and i1 %v_on, %v_nff
  br i1 %do_vw, label %rd_v_unit, label %done
rd_v_unit:
  %p_lfpv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 112
  %lfpv   = load ptr, ptr %p_lfpv, align 8
  %has_lv = icmp ne ptr %lfpv, null
  br i1 %has_lv, label %rd_v_unit_p, label %rd_v_unit_c
rd_v_unit_p:
  %v_foff0  = mul nuw nsw i64 %uic64, 18
  %v_foff   = add nuw nsw i64 %v_foff0, 139264
  %lfpv_off = getelementptr inbounds i8, ptr %lfpv, i64 %v_foff
  br label %rd_v_unit_c
rd_v_unit_c:
  %out_v  = phi ptr [ null, %rd_v_unit ], [ %lfpv_off, %rd_v_unit_p ]
  %v_unz  = call i32 @avm_v15_msac_read_wiener_unit(ptr %ictx, ptr %core, ptr %m, i32 2, ptr %out_v)
  %v_unz_b = icmp ne i32 %v_unz, 0
  br i1 %v_unz_b, label %set_v_unz, label %done
set_v_unz:
  %lri_v0 = load i32, ptr %p_lri, align 4
  %lri_v1 = or i32 %lri_v0, 67108864
  store i32 %lri_v1, ptr %p_lri, align 4
  br label %done
done:
  ret void
}

; Return pointers to a completely unused DPB pool buffer (not held by any valid DPB slot).
; Returns 1 if found (zero-copy direct decode safe), 0 if all 8 distinct buffers are live.
define i32 @avm_v15_dec_get_free_dpb(ptr %ictx, ptr %out_y, ptr %out_u, ptr %out_v) {
entry:
  br label %bloop
bloop:
  %b = phi i32 [ 0, %entry ], [ %b_n, %bnext ]
  %bd = icmp sge i32 %b, 13
  br i1 %bd, label %none, label %bchk
bchk:
  %b64 = zext i32 %b to i64
  %p_py = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %b64
  %cand = load ptr, ptr %p_py, align 8
  %cand_null = icmp eq ptr %cand, null
  br i1 %cand_null, label %bnext, label %inf_chk
inf_chk:
  %p_i0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 0
  %p_i1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 1
  %p_i2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 2
  %p_i3 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 3
  %i0 = load ptr, ptr %p_i0, align 8
  %i1 = load ptr, ptr %p_i1, align 8
  %i2 = load ptr, ptr %p_i2, align 8
  %i3 = load ptr, ptr %p_i3, align 8
  %eq0 = icmp eq ptr %i0, %cand
  %eq1 = icmp eq ptr %i1, %cand
  %eq2 = icmp eq ptr %i2, %cand
  %eq3 = icmp eq ptr %i3, %cand
  %eq01 = or i1 %eq0, %eq1
  %eq23 = or i1 %eq2, %eq3
  %eq_inf = or i1 %eq01, %eq23
  br i1 %eq_inf, label %bnext, label %sloop
sloop:
  %s = phi i32 [ 0, %inf_chk ], [ %s_n, %snext ]
  %sd = icmp sge i32 %s, 8
  br i1 %sd, label %found, label %schk
schk:
  %s64 = zext i32 %s to i64
  %p_v = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %s64
  %v = load i32, ptr %p_v, align 4
  %is_v = icmp ne i32 %v, 0
  br i1 %is_v, label %schk_p, label %snext
schk_p:
  %p_dy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %s64
  %dy = load ptr, ptr %p_dy, align 8
  %eq = icmp eq ptr %dy, %cand
  br i1 %eq, label %bnext, label %snext
snext:
  %s_n = add nuw nsw i32 %s, 1
  br label %sloop
bnext:
  %b_n = add nuw nsw i32 %b, 1
  br label %bloop
found:
  %p_pu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 46, i64 %b64
  %p_pv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 47, i64 %b64
  %pu = load ptr, ptr %p_pu, align 8
  %pv = load ptr, ptr %p_pv, align 8
  store ptr %cand, ptr %out_y, align 8
  store ptr %pu, ptr %out_u, align 8
  store ptr %pv, ptr %out_v, align 8
  ret i32 1
none:
  ret i32 0
}

; Attach (or detach with null) an %AvmMtPool for parallel MC/IDCT/deblocking
define void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %pool) {
entry:
  %p_mt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  store ptr %pool, ptr %p_mt, align 8
  ret void
}

; Attach flat caller-owned MFMV temporal MV buffer (9 * slot_bytes: 8 DPB slots + 1 rp_proj; zero-malloc WASM-safe!)
define void @avm_v15_dec_set_tmv_buf(ptr %ictx, ptr %buf, i64 %slot_bytes) {
entry:
  %is_null = icmp eq ptr %buf, null
  br i1 %is_null, label %clr, label %set_l
clr:
  %p_dp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 63, i64 0
  call void @llvm.memset.p0.i64(ptr align 8 %p_dp0, i8 0, i64 64, i1 false)
  %p_rp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  store ptr null, ptr %p_rp0, align 8
  ret void
set_l:
  %i = phi i32 [ 0, %entry ], [ %in, %set_l ]
  %i64 = zext i32 %i to i64
  %off = mul i64 %i64, %slot_bytes
  %p_s = getelementptr inbounds i8, ptr %buf, i64 %off
  %p_d = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 63, i64 %i64
  store ptr %p_s, ptr %p_d, align 8
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 8
  br i1 %c, label %set_l, label %set_proj
set_proj:
  %off8 = mul i64 8, %slot_bytes
  %p_pr = getelementptr inbounds i8, ptr %buf, i64 %off8
  %p_rp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  store ptr %p_pr, ptr %p_rp, align 8
  ret void
}

; Attach flat caller-owned mv_traj + rmv_buf buffers (traj: 7*iw8*ih8*4B, map: 21*iw8*ih8*2B, rmv: 8*iw8*ih8B; zero-malloc WASM-safe!)
define void @avm_v15_dec_set_traj_buf(ptr %ictx, ptr %traj, ptr %map, ptr %rmv) {
entry:
  %p_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  %p_mp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 154
  %p_rm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  store ptr %traj, ptr %p_tr, align 8
  store ptr %map,  ptr %p_mp, align 8
  store ptr %rmv,  ptr %p_rm, align 8
  ret void
}

; Exact AV2 quantize_mv_comp (dav2d refmvs.h:287-293): returns signed i8 in [-127..127]
define internal i8 @avm_mfmv_quant_comp(i32 %v) alwaysinline {
entry:
  %av = call i32 @llvm.abs.i32(i32 %v, i1 false)
  %z  = icmp eq i32 %av, 0
  br i1 %z, label %ret0, label %calc
ret0:
  ret i8 0
calc:
  %lz  = call i32 @llvm.ctlz.i32(i32 %av, i1 true)
  %lg  = sub i32 31, %lz
  %nb0 = sub i32 %lg, 4
  %nb  = call i32 @llvm.smax.i32(i32 %nb0, i32 0)
  %sh  = lshr i32 %av, %nb
  %nb16 = shl i32 %nb, 4
  %mag = add i32 %sh, %nb16
  %neg = icmp slt i32 %v, 0
  %nmg = sub i32 0, %mag
  %res = select i1 %neg, i32 %nmg, i32 %mag
  %r8  = trunc i32 %res to i8
  ret i8 %r8
}

; Exact AV2 dequantize_mv_comp (dav2d refmvs.c:1408-1414)
define internal i32 @avm_mfmv_dequant_comp(i8 %v8) alwaysinline {
entry:
  %v   = sext i8 %v8 to i32
  %av  = call i32 @llvm.abs.i32(i32 %v, i1 false)
  %a4  = lshr i32 %av, 4
  %ge  = icmp sge i32 %av, 16
  %gei = zext i1 %ge to i32
  %nb  = sub i32 %a4, %gei
  %nb16 = shl i32 %nb, 4
  %bas = sub i32 %av, %nb16
  %res = shl i32 %bas, %nb
  %neg = icmp slt i32 %v, 0
  %nrs = sub i32 0, %res
  %out = select i1 %neg, i32 %nrs, i32 %res
  ret i32 %out
}

; Exact AV2 scale_tmv (dav2d refmvs.h:280-284): clip((v * sf + 8192 - (v*sf < 0)) >> 14, -65535, 65535)
define internal i32 @avm_mfmv_scale_comp(i32 %v, i32 %sf) alwaysinline {
entry:
  %p   = mul i32 %v, %sf
  %neg = icmp slt i32 %p, 0
  %ni  = zext i1 %neg to i32
  %a0  = add i32 %p, 8192
  %a1  = sub i32 %a0, %ni
  %sh  = ashr i32 %a1, 14
  %c0  = call i32 @llvm.smax.i32(i32 %sh, i32 -65535)
  %c1  = call i32 @llvm.smin.i32(i32 %c0, i32 65535)
  ret i32 %c1
}

; Save current frame's 8x8 temporal MV field + ref_poc[]/refcnt into every DPB slot in rff (exact dav2d splat_oneref/tworef_mv!)
define void @avm_v15_mfmv_save_frame(ptr %ictx, i32 %rff, i32 %is_inter) {
entry:
  %p_rp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %rp   = load ptr, ptr %p_rp, align 8
  %has_b = icmp ne ptr %rp, null
  %has_r = icmp ne i32 %rff, 0
  %ok    = and i1 %has_b, %has_r
  br i1 %ok, label %go, label %exit
go:
  %is_int = icmp ne i32 %is_inter, 0
  %p_nref = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nref   = load i32, ptr %p_nref, align 4
  %p_oh   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %cur_oh = load i32, ptr %p_oh, align 4
  %p_ohb  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %ohb    = load i32, ptr %p_ohb, align 4
  %p_iw8  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %iw8    = load i32, ptr %p_iw8, align 4
  %ih8    = load i32, ptr %p_ih8, align 4
  ; Find first target slot in rff
  br label %find_s0
find_s0:
  %s0 = phi i32 [ 0, %go ], [ %s0_n, %find_s0_nxt ]
  %s0_b = lshr i32 %rff, %s0
  %s0_a = and i32 %s0_b, 1
  %s0_h = icmp ne i32 %s0_a, 0
  br i1 %s0_h, label %got_s0, label %find_s0_nxt
find_s0_nxt:
  %s0_n = add i32 %s0, 1
  %s0_c = icmp slt i32 %s0_n, 8
  br i1 %s0_c, label %find_s0, label %exit

got_s0:
  %s0_64 = zext i32 %s0 to i64
  %p_dst0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 63, i64 %s0_64
  %dst0   = load ptr, ptr %p_dst0, align 8
  %tot8   = mul i32 %iw8, %ih8
  %tot8_b = mul i32 %tot8, 8
  %tot8_64 = zext i32 %tot8_b to i64
  br i1 %is_int, label %save_inter, label %save_kf

save_kf:
  ; Keyframes have no motion field (refcnt = 0)
  br label %upd_meta

save_inter:
  ; Precompute t_swap for (ref0=0, ref1=1): (ref_sign[0] == ref_sign[1]) ? (poc_diff(r0,r1) < 0) : ref_sign[1]
  %p_rm0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 0
  %p_rm1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 1
  %rm0   = load i32, ptr %p_rm0, align 4
  %rm1   = load i32, ptr %p_rm1, align 4
  %rm0_64 = zext i32 %rm0 to i64
  %rm1_64 = zext i32 %rm1 to i64
  %p_o0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %rm0_64
  %p_o1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %rm1_64
  %oh0   = load i32, ptr %p_o0, align 4
  %oh1   = load i32, ptr %p_o1, align 4
  %pd0   = call i32 @avm_rel_dist(i32 %oh0, i32 %cur_oh, i32 %ohb)
  %pd1   = call i32 @avm_rel_dist(i32 %oh1, i32 %cur_oh, i32 %ohb)
  %rs0   = icmp slt i32 %pd0, 0
  %rs1   = icmp slt i32 %pd1, 0
  %same_s = icmp eq i1 %rs0, %rs1
  %pd01  = call i32 @avm_rel_dist(i32 %oh0, i32 %oh1, i32 %ohb)
  %lt01  = icmp slt i32 %pd01, 0
  %t_swap = select i1 %same_s, i1 %lt01, i1 %rs1
  %p_mic_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_mig_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %p_fh_s  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %mic_s   = load i32, ptr %p_mic_s, align 4
  %mig_s   = load ptr, ptr %p_mig_s, align 8
  %fh_s    = load i32, ptr %p_fh_s, align 4
  %fhp7_s  = add i32 %fh_s, 7
  %fmir0_s = lshr i32 %fhp7_s, 3
  %fmir_s  = shl i32 %fmir0_s, 1
  %mic_s64 = zext i32 %mic_s to i64
  %fmir_64 = zext i32 %fmir_s to i64
  %mi_tot_s = mul i64 %mic_s64, %fmir_64
  %rmv_off_s = mul i64 %mi_tot_s, 14
  %rmv_mig_s = getelementptr inbounds i8, ptr %mig_s, i64 %rmv_off_s
  %p_rmv_e_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  %rmv_ext_s = load ptr, ptr %p_rmv_e_s, align 8
  %use_re_s  = icmp ne ptr %rmv_ext_s, null
  %rmv_base_s = select i1 %use_re_s, ptr %rmv_ext_s, ptr %rmv_mig_s
  %rmv_iw8_lim = lshr i32 %mic_s, 1
  %rmv_ih8_lim = lshr i32 %fmir_s, 1
  %iw8_64  = zext i32 %iw8 to i64
  %fmir_m1_s = sub i32 %fmir_s, 1
  %mic_m1_s  = sub i32 %mic_s, 1
  br label %sy_l

sy_l:
  %y8 = phi i32 [ 0, %save_inter ], [ %y8n, %sy_e ]
  %y8c = icmp slt i32 %y8, %ih8
  br i1 %y8c, label %sy_row, label %upd_meta
sy_row:
  %mr0     = shl i32 %y8, 1
  %mr1     = or i32 %mr0, 1
  %mr      = call i32 @llvm.smin.i32(i32 %mr1, i32 %fmir_m1_s)
  %mr64    = zext i32 %mr to i64
  %mi_ro   = mul i64 %mr64, %mic_s64
  %mi_rp   = getelementptr inbounds i64, ptr %mig_s, i64 %mi_ro
  %y8_64   = zext i32 %y8 to i64
  %ds_ro   = mul i64 %y8_64, %iw8_64
  %ds_rp   = getelementptr inbounds i64, ptr %dst0, i64 %ds_ro
  br label %sx_l
sx_l:
  %x8 = phi i32 [ 0, %sy_row ], [ %x8n, %sx_e ]
  %x8c = icmp slt i32 %x8, %iw8
  br i1 %x8c, label %sb_do, label %sy_e
sb_do:
  %mc0 = shl i32 %x8, 1
  %mc1 = or i32 %mc0, 1
  %mc  = call i32 @llvm.smin.i32(i32 %mc1, i32 %mic_m1_s)
  %mc64 = zext i32 %mc to i64
  %pmi = getelementptr inbounds i64, ptr %mi_rp, i64 %mc64
  %fl  = load i32, ptr %pmi, align 4
  %x8_64 = zext i32 %x8 to i64
  %pdst  = getelementptr inbounds i64, ptr %ds_rp, i64 %x8_64
  %is_i0  = and i32 %fl, 1
  %is_ib  = icmp ne i32 %is_i0, 0
  br i1 %is_ib, label %sb_inter, label %sb_intra

sb_intra:
  ; Packed {0x80, 0x80, 0x80, 0x80, 0xff, 0xff, 0, 0} = 0x0000ffff80808080
  store i64 281472836632704, ptr %pdst, align 8
  br label %sx_e

sb_inter:
  %pmv32 = getelementptr inbounds i32, ptr %pmi, i64 1
  %mv0pk = load i32, ptr %pmv32, align 4
  %cp0 = and i32 %fl, 1024
  %is_cp = icmp ne i32 %cp0, 0
  %gm_m0 = and i32 %fl, 192
  %gm_is = icmp eq i32 %gm_m0, 64
  %gm_bw0 = lshr i32 %fl, 16
  %gm_bw  = and i32 %gm_bw0, 63
  %gm_bh0 = lshr i32 %fl, 24
  %gm_bh  = and i32 %gm_bh0, 63
  %gm_b1  = icmp sgt i32 %gm_bw, 1
  %gm_b2  = icmp sgt i32 %gm_bh, 1
  %gm_b12 = and i1 %gm_b1, %gm_b2
  %is_gmv_cell = and i1 %gm_is, %gm_b12
  %gm_rf_chk0 = lshr i32 %fl, 2
  %gm_rf_chk1 = and i32 %gm_rf_chk0, 15
  %gm_rf_lt7  = icmp slt i32 %gm_rf_chk1, 7
  %gm_rf_chk6 = zext i32 %gm_rf_chk1 to i64
  %gm_rf_cl6  = select i1 %gm_rf_lt7, i64 %gm_rf_chk6, i64 0
  %p_gm_tchk  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 %gm_rf_cl6
  %gm_tchk_v  = load i32, ptr %p_gm_tchk, align 4
  %gm_tchk_w  = icmp sgt i32 %gm_tchk_v, 1
  %is_gmv_w0a = and i1 %is_gmv_cell, %gm_tchk_w
  %is_gmv_w0  = and i1 %is_gmv_w0a, %gm_rf_lt7
  %not_gmv_cell = xor i1 %is_gmv_w0, true
  %mv0_z = icmp eq i32 %mv0pk, 0
  %fast0 = and i1 %mv0_z, %is_ib
  %fast_s0 = xor i1 %is_cp, true
  %rf_c0 = lshr i32 %fl, 2
  %rf_c1 = and i32 %rf_c0, 15
  %is_tip_c = icmp eq i32 %rf_c1, 7
  %not_tip_c = xor i1 %is_tip_c, true
  %do_f0a = and i1 %fast0, %fast_s0
  %do_f0b = and i1 %do_f0a, %not_gmv_cell
  %do_f0  = and i1 %do_f0b, %not_tip_c
  br i1 %do_f0, label %sb_sngl_z, label %sb_inter_gen

sb_sngl_z:
  %rfz0 = lshr i32 %fl, 2
  %rfz  = and i32 %rfz0, 15
  %rfz64 = zext i32 %rfz to i64
  %rfz_hi = shl i64 %rfz64, 40
  %rfz_lo = shl i64 %rfz64, 32
  %zcell  = or i64 %rfz_hi, %rfz_lo
  store i64 %zcell, ptr %pdst, align 8
  br label %sx_e

sb_inter_gen:
  %pmr = getelementptr inbounds i16, ptr %pmi, i64 2
  %pmc = getelementptr inbounds i16, ptr %pmi, i64 3
  %mv0r16_0 = load i16, ptr %pmr, align 2
  %mv0c16_0 = load i16, ptr %pmc, align 2
  %mv0r_0 = sext i16 %mv0r16_0 to i32
  %mv0c_0 = sext i16 %mv0c16_0 to i32
  %rmv_fl0  = and i32 %fl, 16384
  %has_rmvf = icmp ne i32 %rmv_fl0, 0
  %wdg_fl0  = and i32 %fl, 49152
  %is_wdg_c = icmp eq i32 %wdg_fl0, 49152
  %rmv_in_x = icmp slt i32 %x8, %rmv_iw8_lim
  %rmv_in_y = icmp slt i32 %y8, %rmv_ih8_lim
  %rmv_in0  = and i1 %has_rmvf, %rmv_in_x
  %rmv_in   = and i1 %rmv_in0, %rmv_in_y
  br i1 %rmv_in, label %sb_chk_rmv, label %sb_mv0_ready
sb_chk_rmv:
  %rmv_ri0  = mul i64 %y8_64, %iw8_64
  %rmv_ri   = add i64 %rmv_ri0, %x8_64
  %p_rmv_s  = getelementptr inbounds i64, ptr %rmv_base_s, i64 %rmv_ri
  %rmv_v64  = load i64, ptr %p_rmv_s, align 8
  %not_wdg  = xor i1 %is_wdg_c, true
  %has_rmv0 = icmp ne i64 %rmv_v64, -9187201950435737472
  %has_rmv  = and i1 %has_rmv0, %not_wdg
  %wdg_code = trunc i64 %rmv_v64 to i32
  %wdg_d0   = lshr i32 %wdg_code, 1
  %wdg_s0   = and i32 %wdg_code, 1
  %wdg_d_v  = select i1 %is_wdg_c, i32 %wdg_d0, i32 2
  %wdg_s_v  = select i1 %is_wdg_c, i32 %wdg_s0, i32 0
  %rmv_m0r0 = trunc i64 %rmv_v64 to i16
  %rmv_m0c_s = lshr i64 %rmv_v64, 16
  %rmv_m0c0 = trunc i64 %rmv_m0c_s to i16
  %rmv_m1r_s = lshr i64 %rmv_v64, 32
  %rmv_m1r0 = trunc i64 %rmv_m1r_s to i16
  %rmv_m1c_s = lshr i64 %rmv_v64, 48
  %rmv_m1c0 = trunc i64 %rmv_m1c_s to i16
  %rmv_m0r  = sext i16 %rmv_m0r0 to i32
  %rmv_m0c  = sext i16 %rmv_m0c0 to i32
  %rmv_m1r  = sext i16 %rmv_m1r0 to i32
  %rmv_m1c  = sext i16 %rmv_m1c0 to i32
  %mv0r_r   = select i1 %has_rmv, i32 %rmv_m0r, i32 %mv0r_0
  %mv0c_r   = select i1 %has_rmv, i32 %rmv_m0c, i32 %mv0c_0
  br label %sb_mv0_ready
sb_mv0_ready:
  %use_rmv_s = phi i1  [ false, %sb_inter_gen ], [ %has_rmv, %sb_chk_rmv ]
  %mv0r_a    = phi i32 [ %mv0r_0, %sb_inter_gen ], [ %mv0r_r, %sb_chk_rmv ]
  %mv0c_a    = phi i32 [ %mv0c_0, %sb_inter_gen ], [ %mv0c_r, %sb_chk_rmv ]
  %rmv_m1r_p = phi i32 [ 0, %sb_inter_gen ], [ %rmv_m1r, %sb_chk_rmv ]
  %rmv_m1c_p = phi i32 [ 0, %sb_inter_gen ], [ %rmv_m1c, %sb_chk_rmv ]
  %wdg_d_f   = phi i32 [ 2, %sb_inter_gen ], [ %wdg_d_v, %sb_chk_rmv ]
  %wdg_s_f   = phi i32 [ 0, %sb_inter_gen ], [ %wdg_s_v, %sb_chk_rmv ]
  br i1 %is_gmv_cell, label %sb_chk_gm0, label %sb_gm0_done
sb_chk_gm0:
  %g0_rf0 = lshr i32 %fl, 2
  %g0_rf  = and i32 %g0_rf0, 15
  %g0_lt7 = icmp slt i32 %g0_rf, 7
  %g0_rf6 = zext i32 %g0_rf to i64
  %g0_cl6 = select i1 %g0_lt7, i64 %g0_rf6, i64 0
  %p_g0t  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 %g0_cl6
  %g0_t   = load i32, ptr %p_g0t, align 4
  %g0_gt1a = icmp sgt i32 %g0_t, 1
  %g0_gt1  = and i1 %g0_gt1a, %g0_lt7
  br i1 %g0_gt1, label %sb_eval_gm0, label %sb_gm0_done
sb_eval_gm0:
  %g0_mo  = mul i32 %g0_rf, 6
  %g0_mo6 = zext i32 %g0_mo to i64
  %p_g0m  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %g0_mo6
  %g0_x4p = add i32 %mc0, 1
  %g0_y4p = add i32 %mr0, 1
  %g0_m0  = load i32, ptr %p_g0m, align 4
  %p_g0m1 = getelementptr inbounds i32, ptr %p_g0m, i64 1
  %p_g0m2 = getelementptr inbounds i32, ptr %p_g0m, i64 2
  %p_g0m3 = getelementptr inbounds i32, ptr %p_g0m, i64 3
  %p_g0m4 = getelementptr inbounds i32, ptr %p_g0m, i64 4
  %p_g0m5 = getelementptr inbounds i32, ptr %p_g0m, i64 5
  %g0_m1  = load i32, ptr %p_g0m1, align 4
  %g0_m2  = load i32, ptr %p_g0m2, align 4
  %g0_m3  = load i32, ptr %p_g0m3, align 4
  %g0_m4  = load i32, ptr %p_g0m4, align 4
  %g0_m5  = load i32, ptr %p_g0m5, align 4
  %g0_m2d = sub i32 %g0_m2, 65536
  %g0_m5d = sub i32 %g0_m5, 65536
  %g0_vx0 = mul i32 %g0_m2d, %g0_x4p
  %g0_vx1 = mul i32 %g0_m3, %g0_y4p
  %g0_vx2 = ashr i32 %g0_m0, 2
  %g0_vx3 = add i32 %g0_vx0, %g0_vx1
  %g0_vxi = add i32 %g0_vx3, %g0_vx2
  %g0_vy0 = mul i32 %g0_m4, %g0_x4p
  %g0_vy1 = ashr i32 %g0_m1, 2
  %g0_vy2 = mul i32 %g0_m5d, %g0_y4p
  %g0_vy3 = add i32 %g0_vy0, %g0_vy1
  %g0_vyi = add i32 %g0_vy3, %g0_vy2
  %g0_ax  = call i32 @llvm.abs.i32(i32 %g0_vxi, i1 false)
  %g0_axr = add i32 %g0_ax, 1024
  %g0_axs = ashr i32 %g0_axr, 11
  %g0_xng = icmp slt i32 %g0_vxi, 0
  %g0_nx  = sub i32 0, %g0_axs
  %g0_sx0 = select i1 %g0_xng, i32 %g0_nx, i32 %g0_axs
  %g0_sx1 = call i32 @llvm.smax.i32(i32 %g0_sx0, i32 -65535)
  %g0_sx  = call i32 @llvm.smin.i32(i32 %g0_sx1, i32 65535)
  %g0_ay  = call i32 @llvm.abs.i32(i32 %g0_vyi, i1 false)
  %g0_ayr = add i32 %g0_ay, 1024
  %g0_ays = ashr i32 %g0_ayr, 11
  %g0_yng = icmp slt i32 %g0_vyi, 0
  %g0_ny  = sub i32 0, %g0_ays
  %g0_sy0 = select i1 %g0_yng, i32 %g0_ny, i32 %g0_ays
  %g0_sy1 = call i32 @llvm.smax.i32(i32 %g0_sy0, i32 -65535)
  %g0_sy  = call i32 @llvm.smin.i32(i32 %g0_sy1, i32 65535)
  br label %sb_gm0_done
sb_gm0_done:
  %mv0r      = phi i32 [ %mv0r_a, %sb_mv0_ready ], [ %mv0r_a, %sb_chk_gm0 ], [ %g0_sy, %sb_eval_gm0 ]
  %mv0c      = phi i32 [ %mv0c_a, %sb_mv0_ready ], [ %mv0c_a, %sb_chk_gm0 ], [ %g0_sx, %sb_eval_gm0 ]
  %a0r = call i32 @llvm.abs.i32(i32 %mv0r, i1 false)
  %a0c = call i32 @llvm.abs.i32(i32 %mv0c, i1 false)
  %m0m = call i32 @llvm.smax.i32(i32 %a0r, i32 %a0c)
  %ok0 = icmp slt i32 %m0m, 2048
  %qy0_v = call i8 @avm_mfmv_quant_comp(i32 %mv0r)
  %qx0_v = call i8 @avm_mfmv_quant_comp(i32 %mv0c)
  %qy0 = select i1 %ok0, i8 %qy0_v, i8 -128
  %qx0 = select i1 %ok0, i8 %qx0_v, i8 -128
  %p_tr5_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %tr5_sv  = load i32, ptr %p_tr5_s, align 4
  %tip_has_r1 = icmp sge i32 %tr5_sv, 0
  %tip_cp_c = and i1 %is_tip_c, %tip_has_r1
  %eff_cp_s = or i1 %is_cp, %tip_cp_c
  br i1 %eff_cp_s, label %sb_comp, label %sb_sngl

sb_sngl:
  %rf0 = lshr i32 %fl, 2
  %rf_raw = and i32 %rf0, 15
  %p_tr4_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %tr4_sv  = load i32, ptr %p_tr4_s, align 4
  %rf  = select i1 %is_tip_c, i32 %tr4_sv, i32 %rf_raw
  %rf8_v = trunc i32 %rf to i8
  %rf8 = select i1 %ok0, i8 %rf8_v, i8 -1
  %ps0 = getelementptr inbounds i8, ptr %pdst, i64 0
  %ps1 = getelementptr inbounds i8, ptr %pdst, i64 1
  %ps2 = getelementptr inbounds i8, ptr %pdst, i64 2
  %ps3 = getelementptr inbounds i8, ptr %pdst, i64 3
  %ps4 = getelementptr inbounds i8, ptr %pdst, i64 4
  %ps5 = getelementptr inbounds i8, ptr %pdst, i64 5
  store i8 %qy0, ptr %ps0, align 1
  store i8 %qx0, ptr %ps1, align 1
  store i8 %qy0, ptr %ps2, align 1
  store i8 %qx0, ptr %ps3, align 1
  store i8 %rf8, ptr %ps4, align 1
  store i8 %rf8, ptr %ps5, align 1
  br label %sx_e

sb_comp:
  %g1_rf = select i1 %is_tip_c, i32 %tr5_sv, i32 0
  br i1 %is_tip_c, label %sb_comp_g1_done, label %sb_comp_rd_r1
sb_comp_rd_r1:
  %g1_rf_mi = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %mr, i32 %mc)
  br label %sb_comp_g1_done
sb_comp_g1_done:
  %g1_rf_f = phi i32 [ %g1_rf, %sb_comp ], [ %g1_rf_mi, %sb_comp_rd_r1 ]
  %pm1 = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %mr, i32 %mc)
  %pm1c = getelementptr inbounds i16, ptr %pm1, i64 1
  %m1r16 = load i16, ptr %pm1, align 2
  %m1c16 = load i16, ptr %pm1c, align 2
  %mv1r_0 = sext i16 %m1r16 to i32
  %mv1c_0 = sext i16 %m1c16 to i32
  %mv1r_a = select i1 %use_rmv_s, i32 %rmv_m1r_p, i32 %mv1r_0
  %mv1c_a = select i1 %use_rmv_s, i32 %rmv_m1c_p, i32 %mv1c_0
  br i1 %is_gmv_cell, label %sb_chk_gm1, label %sb_gm1_done
sb_chk_gm1:
  %g1_lt7 = icmp slt i32 %g1_rf_f, 7
  %g1_rf6 = zext i32 %g1_rf_f to i64
  %g1_cl6 = select i1 %g1_lt7, i64 %g1_rf6, i64 0
  %p_g1t  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 %g1_cl6
  %g1_t   = load i32, ptr %p_g1t, align 4
  %g1_gt1a = icmp sgt i32 %g1_t, 1
  %g1_gt1  = and i1 %g1_gt1a, %g1_lt7
  br i1 %g1_gt1, label %sb_eval_gm1, label %sb_gm1_done
sb_eval_gm1:
  %g1_mo  = mul i32 %g1_rf_f, 6
  %g1_mo6 = zext i32 %g1_mo to i64
  %p_g1m  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %g1_mo6
  %g1_x4p = add i32 %mc0, 1
  %g1_y4p = add i32 %mr0, 1
  %g1_m0  = load i32, ptr %p_g1m, align 4
  %p_g1m1 = getelementptr inbounds i32, ptr %p_g1m, i64 1
  %p_g1m2 = getelementptr inbounds i32, ptr %p_g1m, i64 2
  %p_g1m3 = getelementptr inbounds i32, ptr %p_g1m, i64 3
  %p_g1m4 = getelementptr inbounds i32, ptr %p_g1m, i64 4
  %p_g1m5 = getelementptr inbounds i32, ptr %p_g1m, i64 5
  %g1_m1  = load i32, ptr %p_g1m1, align 4
  %g1_m2  = load i32, ptr %p_g1m2, align 4
  %g1_m3  = load i32, ptr %p_g1m3, align 4
  %g1_m4  = load i32, ptr %p_g1m4, align 4
  %g1_m5  = load i32, ptr %p_g1m5, align 4
  %g1_m2d = sub i32 %g1_m2, 65536
  %g1_m5d = sub i32 %g1_m5, 65536
  %g1_vx0 = mul i32 %g1_m2d, %g1_x4p
  %g1_vx1 = mul i32 %g1_m3, %g1_y4p
  %g1_vx2 = ashr i32 %g1_m0, 2
  %g1_vx3 = add i32 %g1_vx0, %g1_vx1
  %g1_vxi = add i32 %g1_vx3, %g1_vx2
  %g1_vy0 = mul i32 %g1_m4, %g1_x4p
  %g1_vy1 = ashr i32 %g1_m1, 2
  %g1_vy2 = mul i32 %g1_m5d, %g1_y4p
  %g1_vy3 = add i32 %g1_vy0, %g1_vy1
  %g1_vyi = add i32 %g1_vy3, %g1_vy2
  %g1_ax  = call i32 @llvm.abs.i32(i32 %g1_vxi, i1 false)
  %g1_axr = add i32 %g1_ax, 1024
  %g1_axs = ashr i32 %g1_axr, 11
  %g1_xng = icmp slt i32 %g1_vxi, 0
  %g1_nx  = sub i32 0, %g1_axs
  %g1_sx0 = select i1 %g1_xng, i32 %g1_nx, i32 %g1_axs
  %g1_sx1 = call i32 @llvm.smax.i32(i32 %g1_sx0, i32 -65535)
  %g1_sx  = call i32 @llvm.smin.i32(i32 %g1_sx1, i32 65535)
  %g1_ay  = call i32 @llvm.abs.i32(i32 %g1_vyi, i1 false)
  %g1_ayr = add i32 %g1_ay, 1024
  %g1_ays = ashr i32 %g1_ayr, 11
  %g1_yng = icmp slt i32 %g1_vyi, 0
  %g1_ny  = sub i32 0, %g1_ays
  %g1_sy0 = select i1 %g1_yng, i32 %g1_ny, i32 %g1_ays
  %g1_sy1 = call i32 @llvm.smax.i32(i32 %g1_sy0, i32 -65535)
  %g1_sy  = call i32 @llvm.smin.i32(i32 %g1_sy1, i32 65535)
  br label %sb_gm1_done
sb_gm1_done:
  %mv1r = phi i32 [ %mv1r_a, %sb_comp_g1_done ], [ %mv1r_a, %sb_chk_gm1 ], [ %g1_sy, %sb_eval_gm1 ]
  %mv1c = phi i32 [ %mv1c_a, %sb_comp_g1_done ], [ %mv1c_a, %sb_chk_gm1 ], [ %g1_sx, %sb_eval_gm1 ]
  %a1r = call i32 @llvm.abs.i32(i32 %mv1r, i1 false)
  %a1c = call i32 @llvm.abs.i32(i32 %mv1c, i1 false)
  %m1m = call i32 @llvm.smax.i32(i32 %a1r, i32 %a1c)
  %ok1 = icmp slt i32 %m1m, 2048
  %qy1_v = call i8 @avm_mfmv_quant_comp(i32 %mv1r)
  %qx1_v = call i8 @avm_mfmv_quant_comp(i32 %mv1c)
  %qy1 = select i1 %ok1, i8 %qy1_v, i8 -128
  %qx1 = select i1 %ok1, i8 %qx1_v, i8 -128
  %p_tr4_cs = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %tr4_csv  = load i32, ptr %p_tr4_cs, align 4
  %c_r0_rf0 = lshr i32 %fl, 2
  %c_r0_rf  = and i32 %c_r0_rf0, 15
  %cr0_eff  = select i1 %is_tip_c, i32 %tr4_csv, i32 %c_r0_rf
  %cr0_v    = trunc i32 %cr0_eff to i8
  %cr1_v    = trunc i32 %g1_rf_f to i8
  %cr0_u = select i1 %ok0, i8 %cr0_v, i8 -1
  %cr1_u = select i1 %ok1, i8 %cr1_v, i8 -1
  %cr0_not0 = icmp ne i32 %cr0_eff, 0
  %cr1_not1 = icmp ne i32 %g1_rf_f, 1
  %need_dy_ts0 = or i1 %is_tip_c, %cr0_not0
  %need_dy_ts  = or i1 %need_dy_ts0, %cr1_not1
  br i1 %need_dy_ts, label %sb_tip_tswap, label %sb_tswap_done
sb_tip_tswap:
  %tr4_t64  = zext i32 %cr0_eff to i64
  %tr5_t64  = zext i32 %g1_rf_f to i64
  %p_rmt0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tr4_t64
  %p_rmt1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tr5_t64
  %rmt0   = load i32, ptr %p_rmt0, align 4
  %rmt1   = load i32, ptr %p_rmt1, align 4
  %rmt0_64 = zext i32 %rmt0 to i64
  %rmt1_64 = zext i32 %rmt1 to i64
  %p_ot0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %rmt0_64
  %p_ot1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %rmt1_64
  %oht0   = load i32, ptr %p_ot0, align 4
  %oht1   = load i32, ptr %p_ot1, align 4
  %pdt0   = call i32 @avm_rel_dist(i32 %oht0, i32 %cur_oh, i32 %ohb)
  %pdt1   = call i32 @avm_rel_dist(i32 %oht1, i32 %cur_oh, i32 %ohb)
  %rst0   = icmp slt i32 %pdt0, 0
  %rst1   = icmp slt i32 %pdt1, 0
  %samet  = icmp eq i1 %rst0, %rst1
  %pdt01  = call i32 @avm_rel_dist(i32 %oht0, i32 %oht1, i32 %ohb)
  %ltt01  = icmp slt i32 %pdt01, 0
  %t_swap_t = select i1 %samet, i1 %ltt01, i1 %rst1
  br label %sb_tswap_done
sb_tswap_done:
  %t_swap_f = phi i1 [ %t_swap, %sb_gm1_done ], [ %t_swap_t, %sb_tip_tswap ]
  ; Apply t_swap: ref[t_swap] = r0, ref[!t_swap] = r1
  %oy0 = select i1 %t_swap_f, i8 %qy1, i8 %qy0
  %ox0 = select i1 %t_swap_f, i8 %qx1, i8 %qx0
  %oy1 = select i1 %t_swap_f, i8 %qy0, i8 %qy1
  %ox1 = select i1 %t_swap_f, i8 %qx0, i8 %qx1
  %or0 = select i1 %t_swap_f, i8 %cr1_u, i8 %cr0_u
  %or1 = select i1 %t_swap_f, i8 %cr0_u, i8 %cr1_u
  ; Normative AV2 WEDGE_TMVP (dav2d/src/refmvs.c:2660-2667): if d != 2, duplicate slot idx = !(d ^ wsign ^ t_swap)!
  %wdg_dom = icmp ne i32 %wdg_d_f, 2
  %tsw_i   = zext i1 %t_swap_f to i32
  %w_swp   = xor i32 %wdg_s_f, %tsw_i
  %w_dx    = xor i32 %wdg_d_f, %w_swp
  %w_use1  = icmp eq i32 %w_dx, 0
  %wy_sel  = select i1 %w_use1, i8 %oy1, i8 %oy0
  %wx_sel  = select i1 %w_use1, i8 %ox1, i8 %ox0
  %wr_sel  = select i1 %w_use1, i8 %or1, i8 %or0
  %fy0     = select i1 %wdg_dom, i8 %wy_sel, i8 %oy0
  %fx0     = select i1 %wdg_dom, i8 %wx_sel, i8 %ox0
  %fy1     = select i1 %wdg_dom, i8 %wy_sel, i8 %oy1
  %fx1     = select i1 %wdg_dom, i8 %wx_sel, i8 %ox1
  %fr0     = select i1 %wdg_dom, i8 %wr_sel, i8 %or0
  %fr1     = select i1 %wdg_dom, i8 %wr_sel, i8 %or1
  %pc0 = getelementptr inbounds i8, ptr %pdst, i64 0
  %pc1 = getelementptr inbounds i8, ptr %pdst, i64 1
  %pc2 = getelementptr inbounds i8, ptr %pdst, i64 2
  %pc3 = getelementptr inbounds i8, ptr %pdst, i64 3
  %pc4 = getelementptr inbounds i8, ptr %pdst, i64 4
  %pc5 = getelementptr inbounds i8, ptr %pdst, i64 5
  store i8 %fy0, ptr %pc0, align 1
  store i8 %fx0, ptr %pc1, align 1
  store i8 %fy1, ptr %pc2, align 1
  store i8 %fx1, ptr %pc3, align 1
  store i8 %fr0, ptr %pc4, align 1
  store i8 %fr1, ptr %pc5, align 1
  br label %sx_e

sx_e:
  %x8n = add i32 %x8, 1
  br label %sx_l
sy_e:
  %y8n = add i32 %y8, 1
  br label %sy_l

upd_meta:
  ; Copy dpb_ref_poc[slot][0..6], dpb_refcnt[slot], and dpb_tmv[slot] for all slots in rff
  %cur_rc = select i1 %is_int, i32 %nref, i32 0
  br label %um_l
um_l:
  %si = phi i32 [ 0, %upd_meta ], [ %sin, %um_n ]
  %sb = lshr i32 %rff, %si
  %sa = and i32 %sb, 1
  %sh = icmp ne i32 %sa, 0
  br i1 %sh, label %um_do, label %um_n
um_do:
  %si64 = zext i32 %si to i64
  %p_rc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 62, i64 %si64
  store i32 %cur_rc, ptr %p_rc, align 4
  br i1 %is_int, label %um_cp_poc, label %um_n
um_cp_poc:
  br label %um_pl
um_pl:
  %ri = phi i32 [ 0, %um_cp_poc ], [ %rin, %um_pl ]
  %ri64 = zext i32 %ri to i64
  %p_rm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %ri64
  %rmv  = load i32, ptr %p_rm, align 4
  %rmv64 = zext i32 %rmv to i64
  %p_ro = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %rmv64
  %rov  = load i32, ptr %p_ro, align 4
  %p_dp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 61, i64 %si64, i64 %ri64
  store i32 %rov, ptr %p_dp, align 4
  %rin  = add i32 %ri, 1
  %ric  = icmp slt i32 %rin, %nref
  br i1 %ric, label %um_pl, label %um_cp_buf
um_cp_buf:
  %is_s0 = icmp eq i32 %si, %s0
  br i1 %is_s0, label %um_n, label %um_memcpy
um_memcpy:
  %p_ds = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 63, i64 %si64
  %ds   = load ptr, ptr %p_ds, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ds, ptr align 1 %dst0, i64 %tot8_64, i1 false)
  br label %um_n
um_n:
  %sin = add i32 %si, 1
  %sc  = icmp slt i32 %sin, 8
  br i1 %sc, label %um_l, label %exit
exit:
  ret void
}

; Exact AV2 MFMV frame-level initialization + projection (reduced_ref_frame_mvs_mode=1, sample_step=1, sbsz=64x64)
; Matches dav2d_refmvs_init_frame + load_tmvs_refs_c bit-for-bit!
; Recursive topological sort of reference frames (dav2d refmvs.c:2111-2125)
define internal i32 @avm_topo_insert(i32 %cnt, i32 %idx, ptr %order, ptr %rev_order, ptr %cnv, ptr %refcnt) {
entry:
  %idx64 = zext i32 %idx to i64
  %pro   = getelementptr inbounds i32, ptr %rev_order, i64 %idx64
  %ro    = load i32, ptr %pro, align 4
  %done  = icmp ne i32 %ro, -1
  br i1 %done, label %ret_same, label %mark
ret_same:
  ret i32 %cnt
mark:
  store i32 0, ptr %pro, align 4
  %prc = getelementptr inbounds i32, ptr %refcnt, i64 %idx64
  %rc  = load i32, ptr %prc, align 4
  %has = icmp sgt i32 %rc, 0
  %base = mul i32 %idx, 7
  br i1 %has, label %lp, label %finish
lp:
  %n = phi i32 [ 0, %mark ], [ %nn, %lp_nxt ]
  %c = phi i32 [ %cnt, %mark ], [ %cn, %lp_nxt ]
  %off = add i32 %base, %n
  %off64 = zext i32 %off to i64
  %pcnv = getelementptr inbounds i32, ptr %cnv, i64 %off64
  %r_idx = load i32, ptr %pcnv, align 4
  %skip = icmp eq i32 %r_idx, -1
  br i1 %skip, label %lp_nxt, label %recurse
recurse:
  %cr = call i32 @avm_topo_insert(i32 %c, i32 %r_idx, ptr %order, ptr %rev_order, ptr %cnv, ptr %refcnt)
  br label %lp_nxt
lp_nxt:
  %cn = phi i32 [ %c, %lp ], [ %cr, %recurse ]
  %nn = add i32 %n, 1
  %more = icmp slt i32 %nn, %rc
  br i1 %more, label %lp, label %finish
finish:
  %cf = phi i32 [ %cnt, %mark ], [ %cn, %lp_nxt ]
  %cf64 = zext i32 %cf to i64
  %po = getelementptr inbounds i32, ptr %order, i64 %cf64
  store i32 %idx, ptr %po, align 4
  store i32 %cf, ptr %pro, align 4
  %cf1 = add i32 %cf, 1
  ret i32 %cf1
}

; Exact AV2 check_traj_intersect (dav2d refmvs.c:1739-1837)
define internal void @avm_check_traj_intersect(ptr %rp_traj, ptr %rp_map, i32 %iw8, i32 %ih8,
                                               i32 %mfmv_sbsz8, i32 %mfmv_edge, i32 %shift, i32 %mask,
                                               i32 %col_end8_sh, i32 %ref1, i32 %ref2,
                                               i32 %y, i32 %x, i32 %mv_y, i32 %mv_x) {
entry:
  %tot8 = mul i32 %iw8, %ih8
  %sb_mask = sub i32 0, %mfmv_sbsz8
  %pos0 = mul i32 %y, %iw8
  %pos  = add i32 %pos0, %x
  %xsh  = ashr i32 %x, %shift
  %neg_xsh = sub i32 0, %xsh
  %min_k0 = call i32 @llvm.smax.i32(i32 -1, i32 %neg_xsh)
  %ces_m = sub i32 %col_end8_sh, %xsh
  %max_k0 = call i32 @llvm.smin.i32(i32 1, i32 %ces_m)
  %k_lo = add i32 %min_k0, 1
  %k_hi = add i32 %max_k0, 1
  %ok_lp1 = icmp sle i32 %k_lo, %k_hi
  br i1 %ok_lp1, label %lp1, label %part2

lp1:
  %k1 = phi i32 [ %k_lo, %entry ], [ %k1n, %lp1_nxt ]
  %k1_r = mul i32 %k1, 7
  %k1_rf = add i32 %k1_r, %ref1
  %k1_off0 = mul i32 %k1_rf, %tot8
  %k1_off = add i32 %k1_off0, %pos
  %k1_64 = zext i32 %k1_off to i64
  %pmap1 = getelementptr inbounds i16, ptr %rp_map, i64 %k1_64
  %m1_16 = load i16, ptr %pmap1, align 2
  %is_inv1 = icmp eq i16 %m1_16, -32640
  br i1 %is_inv1, label %lp1_nxt, label %lp1_do

lp1_do:
  %pmap1_x = getelementptr inbounds i8, ptr %pmap1, i64 1
  %m1_y8 = load i8, ptr %pmap1, align 1
  %m1_x8 = load i8, ptr %pmap1_x, align 1
  %m1_y = sext i8 %m1_y8 to i32
  %m1_x = sext i8 %m1_x8 to i32
  %x1 = add i32 %x, %m1_x
  %y1 = add i32 %y, %m1_y
  %x_sba = and i32 %x1, %sb_mask
  %x_ps0 = sub i32 %x_sba, %mfmv_edge
  %x_ps  = call i32 @llvm.smax.i32(i32 %x_ps0, i32 0)
  %x_pe0 = add i32 %x_sba, %mfmv_sbsz8
  %x_pe1 = add i32 %x_pe0, %mfmv_edge
  %x_pe  = call i32 @llvm.smin.i32(i32 %x_pe1, i32 %iw8)
  %y_ps  = and i32 %y1, %sb_mask
  %y_pe0 = add i32 %y_ps, %mfmv_sbsz8
  %y_pe  = call i32 @llvm.smin.i32(i32 %y_pe0, i32 %ih8)
  %pos1_0 = mul i32 %y1, %iw8
  %pos1 = add i32 %pos1_0, %x1
  %dst1_0 = mul i32 %ref2, %tot8
  %dst1_i = add i32 %dst1_0, %pos1
  %dst1_64 = zext i32 %dst1_i to i64
  %pdst1 = getelementptr inbounds i32, ptr %rp_traj, i64 %dst1_64
  %dv1_32 = load i32, ptr %pdst1, align 4
  %ok_dst1 = icmp eq i32 %dv1_32, -2147483648
  br i1 %ok_dst1, label %lp1_wr, label %lp1_nxt

lp1_wr:
  %src1_0 = mul i32 %ref1, %tot8
  %src1_i = add i32 %src1_0, %pos1
  %src1_64 = zext i32 %src1_i to i64
  %psrc1 = getelementptr inbounds i32, ptr %rp_traj, i64 %src1_64
  %psrc1_y = getelementptr inbounds i16, ptr %psrc1, i64 0
  %psrc1_x = getelementptr inbounds i16, ptr %psrc1, i64 1
  %s1_y16 = load i16, ptr %psrc1_y, align 2
  %s1_x16 = load i16, ptr %psrc1_x, align 2
  %s1_y = sext i16 %s1_y16 to i32
  %s1_x = sext i16 %s1_x16 to i32
  %py_sum = add i32 %s1_y, %mv_y
  %px_sum = add i32 %s1_x, %mv_x
  %py_lo = call i32 @llvm.smax.i32(i32 %py_sum, i32 -2047)
  %py    = call i32 @llvm.smin.i32(i32 %py_lo, i32 2047)
  %px_lo = call i32 @llvm.smax.i32(i32 %px_sum, i32 -2047)
  %px    = call i32 @llvm.smin.i32(i32 %px_lo, i32 2047)
  %py16 = trunc i32 %py to i16
  %px16 = trunc i32 %px to i16
  %pdst1_y = getelementptr inbounds i16, ptr %pdst1, i64 0
  %pdst1_x = getelementptr inbounds i16, ptr %pdst1, i64 1
  store i16 %py16, ptr %pdst1_y, align 2
  store i16 %px16, ptr %pdst1_x, align 2
  %apy = call i32 @llvm.abs.i32(i32 %py, i1 false)
  %spy = lshr i32 %apy, 6
  %npy = sub i32 0, %spy
  %py_n = icmp slt i32 %py, 0
  %dpy = select i1 %py_n, i32 %npy, i32 %spy
  %y2_0 = add i32 %y1, %dpy
  %apx = call i32 @llvm.abs.i32(i32 %px, i1 false)
  %spx = lshr i32 %apx, 6
  %npx = sub i32 0, %spx
  %px_n = icmp slt i32 %px, 0
  %dpx = select i1 %px_n, i32 %npx, i32 %spx
  %x2_0 = add i32 %x1, %dpx
  %ok_x2a = icmp sge i32 %x2_0, %x_ps
  %ok_x2b = icmp slt i32 %x2_0, %x_pe
  %ok_y2a = icmp sge i32 %y2_0, %y_ps
  %ok_y2b = icmp slt i32 %y2_0, %y_pe
  %ok_xy2a = and i1 %ok_x2a, %ok_x2b
  %ok_xy2b = and i1 %ok_y2a, %ok_y2b
  %ok_xy2  = and i1 %ok_xy2a, %ok_xy2b
  br i1 %ok_xy2, label %lp1_map, label %lp1_nxt

lp1_map:
  %y2 = and i32 %y2_0, %mask
  %x2 = and i32 %x2_0, %mask
  %pos2_0 = mul i32 %y2, %iw8
  %pos2 = add i32 %pos2_0, %x2
  %x1_sh = ashr i32 %x1, %shift
  %x2_sh = ashr i32 %x2, %shift
  %k2 = sub i32 %x1_sh, %x2_sh
  %k2_p1 = add i32 %k2, 1
  %k2_r = mul i32 %k2_p1, 7
  %k2_rf = add i32 %k2_r, %ref2
  %k2_off0 = mul i32 %k2_rf, %tot8
  %k2_off = add i32 %k2_off0, %pos2
  %k2_64 = zext i32 %k2_off to i64
  %pmap2 = getelementptr inbounds i16, ptr %rp_map, i64 %k2_64
  %pmap2_x = getelementptr inbounds i8, ptr %pmap2, i64 1
  %dy12 = sub i32 %y1, %y2
  %dx12 = sub i32 %x1, %x2
  %dy12_8 = trunc i32 %dy12 to i8
  %dx12_8 = trunc i32 %dx12 to i8
  store i8 %dy12_8, ptr %pmap2, align 1
  store i8 %dx12_8, ptr %pmap2_x, align 1
  br label %lp1_nxt

lp1_nxt:
  %k1n = add i32 %k1, 1
  %k1c = icmp sle i32 %k1n, %k_hi
  br i1 %k1c, label %lp1, label %part2

part2:
  %amy = call i32 @llvm.abs.i32(i32 %mv_y, i1 false)
  %smy = lshr i32 %amy, 6
  %nmy = sub i32 0, %smy
  %my_n = icmp slt i32 %mv_y, 0
  %dmy = select i1 %my_n, i32 %nmy, i32 %smy
  %p2_y1_0 = add i32 %y, %dmy
  %amx = call i32 @llvm.abs.i32(i32 %mv_x, i1 false)
  %smx = lshr i32 %amx, 6
  %nmx = sub i32 0, %smx
  %mx_n = icmp slt i32 %mv_x, 0
  %dmx = select i1 %mx_n, i32 %nmx, i32 %smx
  %p2_x1_0 = add i32 %x, %dmx
  %p2_min = call i32 @llvm.smin.i32(i32 %p2_y1_0, i32 %p2_x1_0)
  %p2_ok0 = icmp sge i32 %p2_min, 0
  %p2_ok1 = icmp slt i32 %p2_y1_0, %ih8
  %p2_ok2 = icmp slt i32 %p2_x1_0, %iw8
  %p2_ok3 = and i1 %p2_ok0, %p2_ok1
  %p2_ok4 = and i1 %p2_ok3, %p2_ok2
  %p2_yx  = xor i32 %p2_y1_0, %y
  %p2_ysb = and i32 %p2_yx, %sb_mask
  %p2_ok5 = icmp eq i32 %p2_ysb, 0
  %p2_ok  = and i1 %p2_ok4, %p2_ok5
  br i1 %p2_ok, label %part2_go, label %exit

part2_go:
  %p2_y1 = and i32 %p2_y1_0, %mask
  %p2_x1 = and i32 %p2_x1_0, %mask
  %p2_x1sh = ashr i32 %p2_x1, %shift
  %neg_p2x = sub i32 0, %p2_x1sh
  %min_k20 = call i32 @llvm.smax.i32(i32 -1, i32 %neg_p2x)
  %ces_m2 = sub i32 %col_end8_sh, %p2_x1sh
  %max_k20 = call i32 @llvm.smin.i32(i32 1, i32 %ces_m2)
  %k2_lo = add i32 %min_k20, 1
  %k2_hi = add i32 %max_k20, 1
  %ok_lp2 = icmp sle i32 %k2_lo, %k2_hi
  br i1 %ok_lp2, label %lp2, label %exit

lp2:
  %k2i = phi i32 [ %k2_lo, %part2_go ], [ %k2in, %lp2_nxt ]
  %p2_pos1_0 = mul i32 %p2_y1, %iw8
  %p2_pos1 = add i32 %p2_pos1_0, %p2_x1
  %l2_r = mul i32 %k2i, 7
  %l2_rf = add i32 %l2_r, %ref2
  %l2_off0 = mul i32 %l2_rf, %tot8
  %l2_off = add i32 %l2_off0, %p2_pos1
  %l2_64 = zext i32 %l2_off to i64
  %pmap2_1 = getelementptr inbounds i16, ptr %rp_map, i64 %l2_64
  %m2_16 = load i16, ptr %pmap2_1, align 2
  %is_inv2 = icmp eq i16 %m2_16, -32640
  br i1 %is_inv2, label %lp2_nxt, label %lp2_do

lp2_do:
  %pmap2_1x = getelementptr inbounds i8, ptr %pmap2_1, i64 1
  %m2_y8 = load i8, ptr %pmap2_1, align 1
  %m2_x8 = load i8, ptr %pmap2_1x, align 1
  %m2_y = sext i8 %m2_y8 to i32
  %m2_x = sext i8 %m2_x8 to i32
  %p2_x2 = add i32 %p2_x1, %m2_x
  %p2_y2 = add i32 %p2_y1, %m2_y
  %p2_pos2_0 = mul i32 %p2_y2, %iw8
  %p2_pos2 = add i32 %p2_pos2_0, %p2_x2
  %dst2_0 = mul i32 %ref1, %tot8
  %dst2_i = add i32 %dst2_0, %p2_pos2
  %dst2_64 = zext i32 %dst2_i to i64
  %pdst2 = getelementptr inbounds i32, ptr %rp_traj, i64 %dst2_64
  %dv2_32 = load i32, ptr %pdst2, align 4
  %ok_dst2 = icmp eq i32 %dv2_32, -2147483648
  br i1 %ok_dst2, label %lp2_chk_sb, label %lp2_nxt

lp2_chk_sb:
  %p2_xsba = and i32 %p2_x2, %sb_mask
  %p2_xps0 = sub i32 %p2_xsba, %mfmv_edge
  %p2_xps  = call i32 @llvm.smax.i32(i32 %p2_xps0, i32 0)
  %p2_xpe0 = add i32 %p2_xsba, %mfmv_sbsz8
  %p2_xpe1 = add i32 %p2_xpe0, %mfmv_edge
  %p2_xpe  = call i32 @llvm.smin.i32(i32 %p2_xpe1, i32 %iw8)
  %ok_xb_a = icmp sge i32 %x, %p2_xps
  %ok_xb_b = icmp slt i32 %x, %p2_xpe
  %ok_xb   = and i1 %ok_xb_a, %ok_xb_b
  br i1 %ok_xb, label %lp2_wr, label %lp2_nxt

lp2_wr:
  %p2_yps  = and i32 %p2_y2, %sb_mask
  %p2_ype0 = add i32 %p2_yps, %mfmv_sbsz8
  %p2_ype  = call i32 @llvm.smin.i32(i32 %p2_ype0, i32 %ih8)
  %src2_0 = mul i32 %ref2, %tot8
  %src2_i = add i32 %src2_0, %p2_pos2
  %src2_64 = zext i32 %src2_i to i64
  %psrc2 = getelementptr inbounds i32, ptr %rp_traj, i64 %src2_64
  %psrc2_y = getelementptr inbounds i16, ptr %psrc2, i64 0
  %psrc2_x = getelementptr inbounds i16, ptr %psrc2, i64 1
  %s2_y16 = load i16, ptr %psrc2_y, align 2
  %s2_x16 = load i16, ptr %psrc2_x, align 2
  %s2_y = sext i16 %s2_y16 to i32
  %s2_x = sext i16 %s2_x16 to i32
  %py2_sum = sub i32 %s2_y, %mv_y
  %px2_sum = sub i32 %s2_x, %mv_x
  %py2_lo = call i32 @llvm.smax.i32(i32 %py2_sum, i32 -65535)
  %py2_cl = call i32 @llvm.smin.i32(i32 %py2_lo, i32 65535)
  %px2_lo = call i32 @llvm.smax.i32(i32 %px2_sum, i32 -65535)
  %px2_cl = call i32 @llvm.smin.i32(i32 %px2_lo, i32 65535)
  %py2_16 = trunc i32 %py2_cl to i16
  %px2_16 = trunc i32 %px2_cl to i16
  %pdst2_y = getelementptr inbounds i16, ptr %pdst2, i64 0
  %pdst2_x = getelementptr inbounds i16, ptr %pdst2, i64 1
  store i16 %py2_16, ptr %pdst2_y, align 2
  store i16 %px2_16, ptr %pdst2_x, align 2
  %py2 = sext i16 %py2_16 to i32
  %px2 = sext i16 %px2_16 to i32
  %apy2 = call i32 @llvm.abs.i32(i32 %py2, i1 false)
  %spy2 = lshr i32 %apy2, 6
  %npy2 = sub i32 0, %spy2
  %py2_n = icmp slt i32 %py2, 0
  %dpy2 = select i1 %py2_n, i32 %npy2, i32 %spy2
  %y3_0 = add i32 %p2_y2, %dpy2
  %apx2 = call i32 @llvm.abs.i32(i32 %px2, i1 false)
  %spx2 = lshr i32 %apx2, 6
  %npx2 = sub i32 0, %spx2
  %px2_n = icmp slt i32 %px2, 0
  %dpx2 = select i1 %px2_n, i32 %npx2, i32 %spx2
  %x3_0 = add i32 %p2_x2, %dpx2
  %ok_x3a = icmp sge i32 %x3_0, %p2_xps
  %ok_x3b = icmp slt i32 %x3_0, %p2_xpe
  %ok_y3a = icmp sge i32 %y3_0, %p2_yps
  %ok_y3b = icmp slt i32 %y3_0, %p2_ype
  %ok_xy3a = and i1 %ok_x3a, %ok_x3b
  %ok_xy3b = and i1 %ok_y3a, %ok_y3b
  %ok_xy3  = and i1 %ok_xy3a, %ok_xy3b
  br i1 %ok_xy3, label %lp2_map, label %lp2_nxt

lp2_map:
  %y3 = and i32 %y3_0, %mask
  %x3 = and i32 %x3_0, %mask
  %pos3_0 = mul i32 %y3, %iw8
  %pos3 = add i32 %pos3_0, %x3
  %p2_x2sh = ashr i32 %p2_x2, %shift
  %x3_sh   = ashr i32 %x3, %shift
  %k3 = sub i32 %p2_x2sh, %x3_sh
  %k3_p1 = add i32 %k3, 1
  %k3_r = mul i32 %k3_p1, 7
  %k3_rf = add i32 %k3_r, %ref1
  %k3_off0 = mul i32 %k3_rf, %tot8
  %k3_off = add i32 %k3_off0, %pos3
  %k3_64 = zext i32 %k3_off to i64
  %pmap3 = getelementptr inbounds i16, ptr %rp_map, i64 %k3_64
  %pmap3_x = getelementptr inbounds i8, ptr %pmap3, i64 1
  %dy23 = sub i32 %p2_y2, %y3
  %dx23 = sub i32 %p2_x2, %x3
  %dy23_8 = trunc i32 %dy23 to i8
  %dx23_8 = trunc i32 %dx23 to i8
  store i8 %dy23_8, ptr %pmap3, align 1
  store i8 %dx23_8, ptr %pmap3_x, align 1
  br label %lp2_nxt

lp2_nxt:
  %k2in = add i32 %k2i, 1
  %k2ic = icmp sle i32 %k2in, %k2_hi
  br i1 %k2ic, label %lp2, label %exit

exit:
  ret void
}

; Exact AV2 tmv2_projection (dav2d refmvs.c:463-474)
define internal i32 @avm_tmv2_proj_comp(i32 %mv_c, i32 %num, i32 %den) alwaysinline {
entry:
  %d_c = call i32 @llvm.smin.i32(i32 %den, i32 31)
  %d_64 = zext i32 %d_c to i64
  %pdv = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %d_64
  %dv = load i32, ptr %pdv, align 4
  %frac = mul i32 %num, %dv
  %p = mul i32 %mv_c, %frac
  %sgn = ashr i32 %p, 31
  %p1 = add i32 %p, 8192
  %p2 = add i32 %p1, %sgn
  %sh = ashr i32 %p2, 14
  %lo = call i32 @llvm.smax.i32(i32 %sh, i32 -2047)
  %cl = call i32 @llvm.smin.i32(i32 %lo, i32 2047)
  ret i32 %cl
}

; Exact AV2 fill_gap_traj (dav2d refmvs.c:1656-1737)
define internal void @avm_fill_gap_traj(ptr %ictx) {
entry:
  %p_act = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 155
  %act   = load i32, ptr %p_act, align 4
  %ok    = icmp ne i32 %act, 0
  br i1 %ok, label %go, label %exit
go:
  %p_tj = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  %traj = load ptr, ptr %p_tj, align 8
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %iw8   = load i32, ptr %p_iw8, align 4
  %ih8   = load i32, ptr %p_ih8, align 4
  %tot8  = mul i32 %iw8, %ih8
  %p_nr  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nref  = load i32, ptr %p_nr, align 4
  %s2    = mul i32 %iw8, 2
  br label %rf_lp
rf_lp:
  %ri = phi i32 [ 0, %go ], [ %rin, %rf_nxt ]
  %rc = icmp slt i32 %ri, %nref
  br i1 %rc, label %sx_lp, label %exit
sx_lp:
  %sx = phi i32 [ 0, %rf_lp ], [ %sxn, %sx_nxt ]
  %sxc = icmp slt i32 %sx, %iw8
  br i1 %sxc, label %sx_bd, label %rf_nxt
sx_bd:
  %sx16 = add i32 %sx, 16
  %xend = call i32 @llvm.smin.i32(i32 %iw8, i32 %sx16)
  %r_off = mul i32 %ri, %tot8
  br label %y_lp
y_lp:
  %y = phi i32 [ 0, %sx_bd ], [ %yn, %y_nxt ]
  %yc = icmp slt i32 %y, %ih8
  br i1 %yc, label %y_bd, label %sx_nxt
y_bd:
  %ystart = and i32 %y, -16
  %ys16   = add i32 %ystart, 16
  %yend   = call i32 @llvm.smin.i32(i32 %ys16, i32 %ih8)
  %pbase  = mul i32 %y, %iw8
  br label %x_lp
x_lp:
  %x = phi i32 [ %sx, %y_bd ], [ %xn, %x_nxt ]
  %xc = icmp slt i32 %x, %xend
  br i1 %xc, label %x_bd, label %y_nxt
x_bd:
  %pos  = add i32 %pbase, %x
  %g0   = add i32 %r_off, %pos
  %g0_64 = zext i32 %g0 to i64
  %pmv  = getelementptr inbounds i32, ptr %traj, i64 %g0_64
  %mv32 = load i32, ptr %pmv, align 4
  %pos_b = add i32 %pos, %iw8
  %gb_64 = zext i32 %pos_b to i64
  %gb_f  = add i64 %gb_64, 0
  %r64   = zext i32 %r_off to i64
  %g_bot = add i64 %r64, %gb_64
  %g_rgt = add i64 %g0_64, 1
  %g_br  = add i64 %g_bot, 1
  %pmv_bot = getelementptr inbounds i32, ptr %traj, i64 %g_bot
  %pmv_rgt = getelementptr inbounds i32, ptr %traj, i64 %g_rgt
  %pmv_br  = getelementptr inbounds i32, ptr %traj, i64 %g_br
  %is_inv = icmp eq i32 %mv32, -2147483648
  br i1 %is_inv, label %fill_inv, label %fill_vld
fill_inv:
  store i32 -2147483648, ptr %pmv_bot, align 4
  store i32 -2147483648, ptr %pmv_rgt, align 4
  store i32 -2147483648, ptr %pmv_br, align 4
  br label %x_nxt
fill_vld:
  %pmvy = getelementptr inbounds i16, ptr %pmv, i64 0
  %pmvx = getelementptr inbounds i16, ptr %pmv, i64 1
  %mvy16 = load i16, ptr %pmvy, align 2
  %mvx16 = load i16, ptr %pmvx, align 2
  %mvy = sext i16 %mvy16 to i32
  %mvx = sext i16 %mvx16 to i32
  %yp2 = add i32 %y, 2
  %have_bot = icmp slt i32 %yp2, %yend
  br i1 %have_bot, label %chk_bot, label %no_bot
chk_bot:
  %s2_64 = zext i32 %s2 to i64
  %g_b2 = add i64 %g0_64, %s2_64
  %pmv_b2 = getelementptr inbounds i32, ptr %traj, i64 %g_b2
  %mvb2 = load i32, ptr %pmv_b2, align 4
  %b2_ok = icmp ne i32 %mvb2, -2147483648
  br i1 %b2_ok, label %do_bot, label %no_bot
do_bot:
  %pb2y = getelementptr inbounds i16, ptr %pmv_b2, i64 0
  %pb2x = getelementptr inbounds i16, ptr %pmv_b2, i64 1
  %b2y16 = load i16, ptr %pb2y, align 2
  %b2x16 = load i16, ptr %pb2x, align 2
  %b2y = sext i16 %b2y16 to i32
  %b2x = sext i16 %b2x16 to i32
  %sy_b = add i32 %mvy, %b2y
  %sx_b = add i32 %mvx, %b2x
  %by_gt0 = icmp sgt i32 %sy_b, 0
  %by_gti = zext i1 %by_gt0 to i32
  %by_a = add i32 %sy_b, %by_gti
  %by_v = ashr i32 %by_a, 1
  %bx_gt0 = icmp sgt i32 %sx_b, 0
  %bx_gti = zext i1 %bx_gt0 to i32
  %bx_a = add i32 %sx_b, %bx_gti
  %bx_v = ashr i32 %bx_a, 1
  %by_16 = trunc i32 %by_v to i16
  %bx_16 = trunc i32 %bx_v to i16
  %pbot_y = getelementptr inbounds i16, ptr %pmv_bot, i64 0
  %pbot_x = getelementptr inbounds i16, ptr %pmv_bot, i64 1
  store i16 %by_16, ptr %pbot_y, align 2
  store i16 %bx_16, ptr %pbot_x, align 2
  br label %after_bot
no_bot:
  store i32 %mv32, ptr %pmv_bot, align 4
  br label %after_bot
after_bot:
  %sum_y1 = phi i32 [ %sy_b, %do_bot ], [ %mvy, %no_bot ]
  %sum_x1 = phi i32 [ %sx_b, %do_bot ], [ %mvx, %no_bot ]
  %sum_n1 = phi i32 [ 2, %do_bot ], [ 1, %no_bot ]
  %xp2 = add i32 %x, 2
  %have_rgt = icmp slt i32 %xp2, %xend
  br i1 %have_rgt, label %chk_rgt, label %no_rgt
chk_rgt:
  %g_r2 = add i64 %g0_64, 2
  %pmv_r2 = getelementptr inbounds i32, ptr %traj, i64 %g_r2
  %mvr2 = load i32, ptr %pmv_r2, align 4
  %r2_ok = icmp ne i32 %mvr2, -2147483648
  br i1 %r2_ok, label %do_rgt, label %no_rgt
do_rgt:
  %pr2y = getelementptr inbounds i16, ptr %pmv_r2, i64 0
  %pr2x = getelementptr inbounds i16, ptr %pmv_r2, i64 1
  %r2y16 = load i16, ptr %pr2y, align 2
  %r2x16 = load i16, ptr %pr2x, align 2
  %r2y = sext i16 %r2y16 to i32
  %r2x = sext i16 %r2x16 to i32
  %sy_r = add i32 %sum_y1, %r2y
  %sx_r = add i32 %sum_x1, %r2x
  %my_r = add i32 %mvy, %r2y
  %mx_r = add i32 %mvx, %r2x
  %ry_gt0 = icmp sgt i32 %my_r, 0
  %ry_gti = zext i1 %ry_gt0 to i32
  %ry_a = add i32 %my_r, %ry_gti
  %ry_v = ashr i32 %ry_a, 1
  %rx_gt0 = icmp sgt i32 %mx_r, 0
  %rx_gti = zext i1 %rx_gt0 to i32
  %rx_a = add i32 %mx_r, %rx_gti
  %rx_v = ashr i32 %rx_a, 1
  %ry_16 = trunc i32 %ry_v to i16
  %rx_16 = trunc i32 %rx_v to i16
  %prgt_y = getelementptr inbounds i16, ptr %pmv_rgt, i64 0
  %prgt_x = getelementptr inbounds i16, ptr %pmv_rgt, i64 1
  store i16 %ry_16, ptr %prgt_y, align 2
  store i16 %rx_16, ptr %prgt_x, align 2
  %sn_r = add i32 %sum_n1, 1
  br label %after_rgt
no_rgt:
  store i32 %mv32, ptr %pmv_rgt, align 4
  br label %after_rgt
after_rgt:
  %sum_y2 = phi i32 [ %sy_r, %do_rgt ], [ %sum_y1, %no_rgt ]
  %sum_x2 = phi i32 [ %sx_r, %do_rgt ], [ %sum_x1, %no_rgt ]
  %sum_n2 = phi i32 [ %sn_r, %do_rgt ], [ %sum_n1, %no_rgt ]
  %both_rb = and i1 %have_rgt, %have_bot
  br i1 %both_rb, label %chk_br, label %do_br_fin
chk_br:
  %s2p2 = add i32 %s2, 2
  %s2p2_64 = zext i32 %s2p2 to i64
  %g_br2 = add i64 %g0_64, %s2p2_64
  %pmv_br2 = getelementptr inbounds i32, ptr %traj, i64 %g_br2
  %mvbr2 = load i32, ptr %pmv_br2, align 4
  %br2_ok = icmp ne i32 %mvbr2, -2147483648
  br i1 %br2_ok, label %do_br_add, label %do_br_fin
do_br_add:
  %pbr2y = getelementptr inbounds i16, ptr %pmv_br2, i64 0
  %pbr2x = getelementptr inbounds i16, ptr %pmv_br2, i64 1
  %br2y16 = load i16, ptr %pbr2y, align 2
  %br2x16 = load i16, ptr %pbr2x, align 2
  %br2y = sext i16 %br2y16 to i32
  %br2x = sext i16 %br2x16 to i32
  %sy_br = add i32 %sum_y2, %br2y
  %sx_br = add i32 %sum_x2, %br2x
  %sn_br = add i32 %sum_n2, 1
  br label %do_br_fin
do_br_fin:
  %sum_y3 = phi i32 [ %sum_y2, %after_rgt ], [ %sum_y2, %chk_br ], [ %sy_br, %do_br_add ]
  %sum_x3 = phi i32 [ %sum_x2, %after_rgt ], [ %sum_x2, %chk_br ], [ %sx_br, %do_br_add ]
  %sum_n3 = phi i32 [ %sum_n2, %after_rgt ], [ %sum_n2, %chk_br ], [ %sn_br, %do_br_add ]
  %is1 = icmp eq i32 %sum_n3, 1
  br i1 %is1, label %br_c1, label %br_c234
br_c1:
  store i32 %mv32, ptr %pmv_br, align 4
  br label %x_nxt
br_c234:
  %is2 = icmp eq i32 %sum_n3, 2
  br i1 %is2, label %br_c2, label %br_c34
br_c2:
  %c2_yg = icmp sgt i32 %sum_y3, 0
  %c2_yi = zext i1 %c2_yg to i32
  %c2_ya = add i32 %sum_y3, %c2_yi
  %c2_yv = ashr i32 %c2_ya, 1
  %c2_xg = icmp sgt i32 %sum_x3, 0
  %c2_xi = zext i1 %c2_xg to i32
  %c2_xa = add i32 %sum_x3, %c2_xi
  %c2_xv = ashr i32 %c2_xa, 1
  br label %br_st
br_c34:
  %is3 = icmp eq i32 %sum_n3, 3
  br i1 %is3, label %br_c3, label %br_c4
br_c3:
  %c3_y0 = mul i32 %sum_y3, 85
  %c3_y1 = add i32 %c3_y0, 128
  %c3_yl = icmp slt i32 %sum_y3, 0
  %c3_yi = zext i1 %c3_yl to i32
  %c3_y2 = sub i32 %c3_y1, %c3_yi
  %c3_yv = ashr i32 %c3_y2, 8
  %c3_x0 = mul i32 %sum_x3, 85
  %c3_x1 = add i32 %c3_x0, 128
  %c3_xl = icmp slt i32 %sum_x3, 0
  %c3_xi = zext i1 %c3_xl to i32
  %c3_x2 = sub i32 %c3_x1, %c3_xi
  %c3_xv = ashr i32 %c3_x2, 8
  br label %br_st
br_c4:
  %c4_yg = icmp sgt i32 %sum_y3, 0
  %c4_yi = zext i1 %c4_yg to i32
  %c4_y0 = add i32 %sum_y3, 1
  %c4_y1 = add i32 %c4_y0, %c4_yi
  %c4_yv = ashr i32 %c4_y1, 2
  %c4_xg = icmp sgt i32 %sum_x3, 0
  %c4_xi = zext i1 %c4_xg to i32
  %c4_x0 = add i32 %sum_x3, 1
  %c4_x1 = add i32 %c4_x0, %c4_xi
  %c4_xv = ashr i32 %c4_x1, 2
  br label %br_st
br_st:
  %bry_v = phi i32 [ %c2_yv, %br_c2 ], [ %c3_yv, %br_c3 ], [ %c4_yv, %br_c4 ]
  %brx_v = phi i32 [ %c2_xv, %br_c2 ], [ %c3_xv, %br_c3 ], [ %c4_xv, %br_c4 ]
  %bry_16 = trunc i32 %bry_v to i16
  %brx_16 = trunc i32 %brx_v to i16
  %pbr_y = getelementptr inbounds i16, ptr %pmv_br, i64 0
  %pbr_x = getelementptr inbounds i16, ptr %pmv_br, i64 1
  store i16 %bry_16, ptr %pbr_y, align 2
  store i16 %brx_16, ptr %pbr_x, align 2
  br label %x_nxt
x_nxt:
  %xn = add i32 %x, 2
  br label %x_lp
y_nxt:
  %yn = add i32 %y, 2
  br label %y_lp
sx_nxt:
  %sxn = add i32 %sx, 16
  br label %sx_lp
rf_nxt:
  %rin = add i32 %ri, 1
  br label %rf_lp
exit:
  ret void
}

; Exact AV2 fill_gap_proj (dav2d refmvs.c:1553-1654)
define internal void @avm_fill_gap_proj(ptr %ictx) {
entry:
  %p_rp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %rp   = load ptr, ptr %p_rp, align 8
  %ok   = icmp ne ptr %rp, null
  br i1 %ok, label %go, label %exit
go:
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %iw8   = load i32, ptr %p_iw8, align 4
  %ih8   = load i32, ptr %p_ih8, align 4
  %s2    = mul i32 %iw8, 2
  br label %sx_lp
sx_lp:
  %sx = phi i32 [ 0, %go ], [ %sxn, %sx_nxt ]
  %sxc = icmp slt i32 %sx, %iw8
  br i1 %sxc, label %sx_bd, label %exit
sx_bd:
  %sx16 = add i32 %sx, 16
  %xend = call i32 @llvm.smin.i32(i32 %iw8, i32 %sx16)
  br label %y_lp
y_lp:
  %y = phi i32 [ 0, %sx_bd ], [ %yn, %y_nxt ]
  %yc = icmp slt i32 %y, %ih8
  br i1 %yc, label %y_bd, label %sx_nxt
y_bd:
  %ystart = and i32 %y, -16
  %ys16   = add i32 %ystart, 16
  %yend   = call i32 @llvm.smin.i32(i32 %ys16, i32 %ih8)
  %pbase  = mul i32 %y, %iw8
  br label %x_lp
x_lp:
  %x = phi i32 [ %sx, %y_bd ], [ %xn, %x_nxt ]
  %xc = icmp slt i32 %x, %xend
  br i1 %xc, label %x_bd, label %y_nxt
x_bd:
  %pos  = add i32 %pbase, %x
  %pos8 = mul i32 %pos, 8
  %p0_64 = zext i32 %pos8 to i64
  %p0   = getelementptr inbounds i8, ptr %rp, i64 %p0_64
  %p0_v = getelementptr inbounds i8, ptr %p0, i64 5
  %v0   = load i8, ptr %p0_v, align 1
  %pos_r = add i32 %pos, 1
  %pos_b = add i32 %pos, %iw8
  %pos_br = add i32 %pos_b, 1
  %pr8 = mul i32 %pos_r, 8
  %pb8 = mul i32 %pos_b, 8
  %pbr8 = mul i32 %pos_br, 8
  %pr_64 = zext i32 %pr8 to i64
  %pb_64 = zext i32 %pb8 to i64
  %pbr_64 = zext i32 %pbr8 to i64
  %pr = getelementptr inbounds i8, ptr %rp, i64 %pr_64
  %pb = getelementptr inbounds i8, ptr %rp, i64 %pb_64
  %pbr = getelementptr inbounds i8, ptr %rp, i64 %pbr_64
  %is_inv = icmp eq i8 %v0, 0
  br i1 %is_inv, label %fill_inv, label %fill_vld
fill_inv:
  %pr_v = getelementptr inbounds i8, ptr %pr, i64 5
  %pb_v = getelementptr inbounds i8, ptr %pb, i64 5
  %pbr_v = getelementptr inbounds i8, ptr %pbr, i64 5
  store i8 0, ptr %pr_v, align 1
  store i8 0, ptr %pb_v, align 1
  store i8 0, ptr %pbr_v, align 1
  br label %x_nxt
fill_vld:
  %p0_y = getelementptr inbounds i16, ptr %p0, i64 0
  %p0_x = getelementptr inbounds i16, ptr %p0, i64 1
  %p0_d = getelementptr inbounds i8, ptr %p0, i64 4
  %mvy16 = load i16, ptr %p0_y, align 2
  %mvx16 = load i16, ptr %p0_x, align 2
  %rd8   = load i8, ptr %p0_d, align 1
  %mv32  = load i32, ptr %p0, align 4
  %mvy   = sext i16 %mvy16 to i32
  %mvx   = sext i16 %mvx16 to i32
  %ref_off = zext i8 %rd8 to i32
  %xp2 = add i32 %x, 2
  %have_rgt = icmp slt i32 %xp2, %xend
  br i1 %have_rgt, label %chk_rgt, label %no_rgt
chk_rgt:
  %pos_r2 = add i32 %pos, 2
  %pr28 = mul i32 %pos_r2, 8
  %pr2_64 = zext i32 %pr28 to i64
  %pr2 = getelementptr inbounds i8, ptr %rp, i64 %pr2_64
  %pr2_v = getelementptr inbounds i8, ptr %pr2, i64 5
  %vr2 = load i8, ptr %pr2_v, align 1
  %r2_ok = icmp ne i8 %vr2, 0
  br i1 %r2_ok, label %do_rgt, label %no_rgt
do_rgt:
  %pr2_y = getelementptr inbounds i16, ptr %pr2, i64 0
  %pr2_x = getelementptr inbounds i16, ptr %pr2, i64 1
  %pr2_d = getelementptr inbounds i8, ptr %pr2, i64 4
  %r2y16 = load i16, ptr %pr2_y, align 2
  %r2x16 = load i16, ptr %pr2_x, align 2
  %r2d8  = load i8, ptr %pr2_d, align 1
  %r2y0 = sext i16 %r2y16 to i32
  %r2x0 = sext i16 %r2x16 to i32
  %r2d  = zext i8 %r2d8 to i32
  %r2y  = call i32 @avm_tmv2_proj_comp(i32 %r2y0, i32 %ref_off, i32 %r2d)
  %r2x  = call i32 @avm_tmv2_proj_comp(i32 %r2x0, i32 %ref_off, i32 %r2d)
  %sy_r = add i32 %mvy, %r2y
  %sx_r = add i32 %mvx, %r2x
  %ry_g = icmp sgt i32 %sy_r, 0
  %ry_gi = zext i1 %ry_g to i32
  %ry_a = add i32 %sy_r, %ry_gi
  %ry_v = ashr i32 %ry_a, 1
  %rx_g = icmp sgt i32 %sx_r, 0
  %rx_gi = zext i1 %rx_g to i32
  %rx_a = add i32 %sx_r, %rx_gi
  %rx_v = ashr i32 %rx_a, 1
  %ry_16 = trunc i32 %ry_v to i16
  %rx_16 = trunc i32 %rx_v to i16
  %pr_y = getelementptr inbounds i16, ptr %pr, i64 0
  %pr_x = getelementptr inbounds i16, ptr %pr, i64 1
  store i16 %ry_16, ptr %pr_y, align 2
  store i16 %rx_16, ptr %pr_x, align 2
  br label %after_rgt
no_rgt:
  store i32 %mv32, ptr %pr, align 4
  br label %after_rgt
after_rgt:
  %sum_y1 = phi i32 [ %sy_r, %do_rgt ], [ %mvy, %no_rgt ]
  %sum_x1 = phi i32 [ %sx_r, %do_rgt ], [ %mvx, %no_rgt ]
  %sum_n1 = phi i32 [ 2, %do_rgt ], [ 1, %no_rgt ]
  %pr_d_w = getelementptr inbounds i8, ptr %pr, i64 4
  %pr_v_w = getelementptr inbounds i8, ptr %pr, i64 5
  store i8 %rd8, ptr %pr_d_w, align 1
  store i8 1, ptr %pr_v_w, align 1
  %yp2 = add i32 %y, 2
  %have_bot = icmp slt i32 %yp2, %yend
  br i1 %have_bot, label %chk_bot, label %no_bot
chk_bot:
  %pos_b2 = add i32 %pos, %s2
  %pb28 = mul i32 %pos_b2, 8
  %pb2_64 = zext i32 %pb28 to i64
  %pb2 = getelementptr inbounds i8, ptr %rp, i64 %pb2_64
  %pb2_v = getelementptr inbounds i8, ptr %pb2, i64 5
  %vb2 = load i8, ptr %pb2_v, align 1
  %b2_ok = icmp ne i8 %vb2, 0
  br i1 %b2_ok, label %do_bot, label %no_bot
do_bot:
  %pb2_y = getelementptr inbounds i16, ptr %pb2, i64 0
  %pb2_x = getelementptr inbounds i16, ptr %pb2, i64 1
  %pb2_d = getelementptr inbounds i8, ptr %pb2, i64 4
  %b2y16 = load i16, ptr %pb2_y, align 2
  %b2x16 = load i16, ptr %pb2_x, align 2
  %b2d8  = load i8, ptr %pb2_d, align 1
  %b2y0 = sext i16 %b2y16 to i32
  %b2x0 = sext i16 %b2x16 to i32
  %b2d  = zext i8 %b2d8 to i32
  %b2y  = call i32 @avm_tmv2_proj_comp(i32 %b2y0, i32 %ref_off, i32 %b2d)
  %b2x  = call i32 @avm_tmv2_proj_comp(i32 %b2x0, i32 %ref_off, i32 %b2d)
  %sy_b = add i32 %sum_y1, %b2y
  %sx_b = add i32 %sum_x1, %b2x
  %my_b = add i32 %mvy, %b2y
  %mx_b = add i32 %mvx, %b2x
  %by_g = icmp sgt i32 %my_b, 0
  %by_gi = zext i1 %by_g to i32
  %by_a = add i32 %my_b, %by_gi
  %by_v = ashr i32 %by_a, 1
  %bx_g = icmp sgt i32 %mx_b, 0
  %bx_gi = zext i1 %bx_g to i32
  %bx_a = add i32 %mx_b, %bx_gi
  %bx_v = ashr i32 %bx_a, 1
  %by_16 = trunc i32 %by_v to i16
  %bx_16 = trunc i32 %bx_v to i16
  %pb_y = getelementptr inbounds i16, ptr %pb, i64 0
  %pb_x = getelementptr inbounds i16, ptr %pb, i64 1
  store i16 %by_16, ptr %pb_y, align 2
  store i16 %bx_16, ptr %pb_x, align 2
  %sn_b = add i32 %sum_n1, 1
  br label %after_bot
no_bot:
  store i32 %mv32, ptr %pb, align 4
  br label %after_bot
after_bot:
  %sum_y2 = phi i32 [ %sy_b, %do_bot ], [ %sum_y1, %no_bot ]
  %sum_x2 = phi i32 [ %sx_b, %do_bot ], [ %sum_x1, %no_bot ]
  %sum_n2 = phi i32 [ %sn_b, %do_bot ], [ %sum_n1, %no_bot ]
  %pb_d_w = getelementptr inbounds i8, ptr %pb, i64 4
  %pb_v_w = getelementptr inbounds i8, ptr %pb, i64 5
  store i8 %rd8, ptr %pb_d_w, align 1
  store i8 1, ptr %pb_v_w, align 1
  %both_rb = and i1 %have_rgt, %have_bot
  br i1 %both_rb, label %chk_br, label %do_br_fin
chk_br:
  %pos_b2_br = add i32 %pos, %s2
  %pos_br2 = add i32 %pos_b2_br, 2
  %pbr28 = mul i32 %pos_br2, 8
  %pbr2_64 = zext i32 %pbr28 to i64
  %pbr2 = getelementptr inbounds i8, ptr %rp, i64 %pbr2_64
  %pbr2_v = getelementptr inbounds i8, ptr %pbr2, i64 5
  %vbr2 = load i8, ptr %pbr2_v, align 1
  %br2_ok = icmp ne i8 %vbr2, 0
  br i1 %br2_ok, label %do_br_add, label %do_br_fin
do_br_add:
  %pbr2_y = getelementptr inbounds i16, ptr %pbr2, i64 0
  %pbr2_x = getelementptr inbounds i16, ptr %pbr2, i64 1
  %pbr2_d = getelementptr inbounds i8, ptr %pbr2, i64 4
  %br2y16 = load i16, ptr %pbr2_y, align 2
  %br2x16 = load i16, ptr %pbr2_x, align 2
  %br2d8  = load i8, ptr %pbr2_d, align 1
  %br2y0 = sext i16 %br2y16 to i32
  %br2x0 = sext i16 %br2x16 to i32
  %br2d  = zext i8 %br2d8 to i32
  %br2y  = call i32 @avm_tmv2_proj_comp(i32 %br2y0, i32 %ref_off, i32 %br2d)
  %br2x  = call i32 @avm_tmv2_proj_comp(i32 %br2x0, i32 %ref_off, i32 %br2d)
  %sy_br = add i32 %sum_y2, %br2y
  %sx_br = add i32 %sum_x2, %br2x
  %sn_br = add i32 %sum_n2, 1
  br label %do_br_fin
do_br_fin:
  %sum_y3 = phi i32 [ %sum_y2, %after_bot ], [ %sum_y2, %chk_br ], [ %sy_br, %do_br_add ]
  %sum_x3 = phi i32 [ %sum_x2, %after_bot ], [ %sum_x2, %chk_br ], [ %sx_br, %do_br_add ]
  %sum_n3 = phi i32 [ %sum_n2, %after_bot ], [ %sum_n2, %chk_br ], [ %sn_br, %do_br_add ]
  %is1 = icmp eq i32 %sum_n3, 1
  br i1 %is1, label %br_c1, label %br_c234
br_c1:
  store i32 %mv32, ptr %pbr, align 4
  br label %br_done
br_c234:
  %is2 = icmp eq i32 %sum_n3, 2
  br i1 %is2, label %br_c2, label %br_c34
br_c2:
  %c2_yg = icmp sgt i32 %sum_y3, 0
  %c2_yi = zext i1 %c2_yg to i32
  %c2_ya = add i32 %sum_y3, %c2_yi
  %c2_yv = ashr i32 %c2_ya, 1
  %c2_xg = icmp sgt i32 %sum_x3, 0
  %c2_xi = zext i1 %c2_xg to i32
  %c2_xa = add i32 %sum_x3, %c2_xi
  %c2_xv = ashr i32 %c2_xa, 1
  br label %br_st
br_c34:
  %is3 = icmp eq i32 %sum_n3, 3
  br i1 %is3, label %br_c3, label %br_c4
br_c3:
  %c3_y0 = mul i32 %sum_y3, 85
  %c3_y1 = add i32 %c3_y0, 128
  %c3_yl = icmp slt i32 %sum_y3, 0
  %c3_yi = zext i1 %c3_yl to i32
  %c3_y2 = sub i32 %c3_y1, %c3_yi
  %c3_yv = ashr i32 %c3_y2, 8
  %c3_x0 = mul i32 %sum_x3, 85
  %c3_x1 = add i32 %c3_x0, 128
  %c3_xl = icmp slt i32 %sum_x3, 0
  %c3_xi = zext i1 %c3_xl to i32
  %c3_x2 = sub i32 %c3_x1, %c3_xi
  %c3_xv = ashr i32 %c3_x2, 8
  br label %br_st
br_c4:
  %c4_yg = icmp sgt i32 %sum_y3, 0
  %c4_yi = zext i1 %c4_yg to i32
  %c4_y0 = add i32 %sum_y3, 1
  %c4_y1 = add i32 %c4_y0, %c4_yi
  %c4_yv = ashr i32 %c4_y1, 2
  %c4_xg = icmp sgt i32 %sum_x3, 0
  %c4_xi = zext i1 %c4_xg to i32
  %c4_x0 = add i32 %sum_x3, 1
  %c4_x1 = add i32 %c4_x0, %c4_xi
  %c4_xv = ashr i32 %c4_x1, 2
  br label %br_st
br_st:
  %bry_v = phi i32 [ %c2_yv, %br_c2 ], [ %c3_yv, %br_c3 ], [ %c4_yv, %br_c4 ]
  %brx_v = phi i32 [ %c2_xv, %br_c2 ], [ %c3_xv, %br_c3 ], [ %c4_xv, %br_c4 ]
  %bry_16 = trunc i32 %bry_v to i16
  %brx_16 = trunc i32 %brx_v to i16
  %pbr_y = getelementptr inbounds i16, ptr %pbr, i64 0
  %pbr_x = getelementptr inbounds i16, ptr %pbr, i64 1
  store i16 %bry_16, ptr %pbr_y, align 2
  store i16 %brx_16, ptr %pbr_x, align 2
  br label %br_done
br_done:
  %pbr_d_w = getelementptr inbounds i8, ptr %pbr, i64 4
  %pbr_v_w = getelementptr inbounds i8, ptr %pbr, i64 5
  store i8 %rd8, ptr %pbr_d_w, align 1
  store i8 1, ptr %pbr_v_w, align 1
  br label %x_nxt
x_nxt:
  %xn = add i32 %x, 2
  br label %x_lp
y_nxt:
  %yn = add i32 %y, 2
  br label %y_lp
sx_nxt:
  %sxn = add i32 %sx, 16
  br label %sx_lp
exit:
  ret void
}

; Project temporal MVs from up to 4 MFMV sources + mv_traj (dav2d refmvs.c:1839-1975, 2275-2469)
define void @avm_v15_mfmv_project_frame(ptr %ictx) {
entry:
  %p_hp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 60
  store i32 0, ptr %p_hp, align 4
  %p_mta = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 155
  store i32 0, ptr %p_mta, align 4
  %p_use = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  %use_m = load i32, ptr %p_use, align 4
  %p_rp  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %rp    = load ptr, ptr %p_rp, align 8
  %ok0   = icmp ne i32 %use_m, 0
  %ok1   = icmp ne ptr %rp, null
  %ok    = and i1 %ok0, %ok1
  br i1 %ok, label %init_proj, label %ret_now
ret_now:
  ret void

init_proj:
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %iw8   = load i32, ptr %p_iw8, align 4
  %ih8   = load i32, ptr %p_ih8, align 4
  %tot8  = mul i32 %iw8, %ih8
  %tot8b = mul i32 %tot8, 8
  %tot64 = zext i32 %tot8b to i64
  ; Zero rp_proj (valid=0 for all 8x8 blocks)
  call void @llvm.memset.p0.i64(ptr align 8 %rp, i8 0, i64 %tot64, i1 false)

  ; Setup mv_traj_active = seq_mv_traj && tip_fm != 2 && rp_traj != null && rp_map != null
  %p_s16 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16   = load i32, ptr %p_s16, align 4
  %mvt0  = lshr i32 %s16, 4
  %mvt   = and i32 %mvt0, 1
  %p_tfm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 0
  %tfm   = load i32, ptr %p_tfm, align 4
  %p_tj  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  %p_mp_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 154
  %rp_traj = load ptr, ptr %p_tj, align 8
  %rp_map  = load ptr, ptr %p_mp_b, align 8
  %mt_ok0 = icmp ne i32 %mvt, 0
  %mt_ok1 = icmp ne i32 %tfm, 2
  %mt_ok2 = icmp ne ptr %rp_traj, null
  %mt_ok3 = icmp ne ptr %rp_map, null
  %mt_oka = and i1 %mt_ok0, %mt_ok1
  %mt_okb = and i1 %mt_ok2, %mt_ok3
  %mt_ok  = and i1 %mt_oka, %mt_okb
  %mt_i   = zext i1 %mt_ok to i32
  store i32 %mt_i, ptr %p_mta, align 4
  br i1 %mt_ok, label %init_traj, label %chk_nref

init_traj:
  %tj_cnt = mul i32 %tot8, 7
  br label %it_lp
it_lp:
  %it_i = phi i32 [ 0, %init_traj ], [ %it_in, %it_lp ]
  %it_64 = zext i32 %it_i to i64
  %ptj = getelementptr inbounds i32, ptr %rp_traj, i64 %it_64
  store i32 -2147483648, ptr %ptj, align 4
  %it_in = add i32 %it_i, 1
  %it_c = icmp slt i32 %it_in, %tj_cnt
  br i1 %it_c, label %it_lp, label %init_map
init_map:
  %mp_bytes0 = mul i32 %tot8, 42
  %mp_bytes  = zext i32 %mp_bytes0 to i64
  call void @llvm.memset.p0.i64(ptr align 2 %rp_map, i8 -128, i64 %mp_bytes, i1 false)
  br label %chk_nref

chk_nref:
  %p_nref = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nref   = load i32, ptr %p_nref, align 4
  %p_oh   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %cur_oh = load i32, ptr %p_oh, align 4
  %p_ohb  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %ohb    = load i32, ptr %p_ohb, align 4
  %gt1r   = icmp sgt i32 %nref, 0
  br i1 %gt1r, label %calc_refs, label %ret_now

calc_refs:
  %ref_poc   = alloca [7 x i32], align 4
  %pocdiff   = alloca [7 x i32], align 4
  %ref_sign  = alloca [7 x i32], align 4
  %ref_cnt   = alloca [7 x i32], align 4
  %have_rs0  = alloca [7 x i32], align 4
  %have_rs1  = alloca [7 x i32], align 4
  %r2r       = alloca [49 x i32], align 4
  %r2c       = alloca [49 x i32], align 4
  %cnv       = alloca [49 x i32], align 4
  %is_ovl    = alloca [7 x i32], align 4
  %order     = alloca [7 x i32], align 4
  %topo_ord  = alloca [7 x i32], align 4
  %rev_topo  = alloca [7 x i32], align 4
  %ref_done0 = alloca [7 x i32], align 4
  %ref_done1 = alloca [7 x i32], align 4
  %mfmv_ref  = alloca [4 x i32], align 4
  %mfmv_tgt  = alloca [4 x i32], align 4
  %mfmv_dir  = alloca [4 x i32], align 4
  call void @llvm.memset.p0.i64(ptr align 4 %have_rs0, i8 0, i64 28, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %have_rs1, i8 0, i64 28, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %is_ovl,   i8 0, i64 28, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %ref_done0, i8 0, i64 28, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %ref_done1, i8 0, i64 28, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %rev_topo,  i8 -1, i64 28, i1 false)

  br label %rf_l
rf_l:
  %ri = phi i32 [ 0, %calc_refs ], [ %rin, %rf_e ]
  %has_p = phi i1 [ false, %calc_refs ], [ %has_pn, %rf_e ]
  %has_f = phi i1 [ false, %calc_refs ], [ %has_fn, %rf_e ]
  %ri64 = zext i32 %ri to i64
  %p_sl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %ri64
  %sl   = load i32, ptr %p_sl, align 4
  %sl64 = zext i32 %sl to i64
  %p_so = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %sl64
  %rpoc = load i32, ptr %p_so, align 4
  %p_sr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 62, i64 %sl64
  %src  = load i32, ptr %p_sr, align 4
  %prp  = getelementptr inbounds [7 x i32], ptr %ref_poc, i64 0, i64 %ri64
  %prc  = getelementptr inbounds [7 x i32], ptr %ref_cnt, i64 0, i64 %ri64
  store i32 %rpoc, ptr %prp, align 4
  store i32 %src,  ptr %prc, align 4
  %pd_rc = call i32 @avm_rel_dist(i32 %rpoc, i32 %cur_oh, i32 %ohb)
  %rs_b  = icmp slt i32 %pd_rc, 0
  %rs_i  = zext i1 %rs_b to i32
  %prs   = getelementptr inbounds [7 x i32], ptr %ref_sign, i64 0, i64 %ri64
  store i32 %rs_i, ptr %prs, align 4
  %pd_cr0 = call i32 @avm_rel_dist(i32 %cur_oh, i32 %rpoc, i32 %ohb)
  %pd_cr1 = call i32 @llvm.smax.i32(i32 %pd_cr0, i32 -31)
  %pd_cr  = call i32 @llvm.smin.i32(i32 %pd_cr1, i32 31)
  %ppd    = getelementptr inbounds [7 x i32], ptr %pocdiff, i64 0, i64 %ri64
  store i32 %pd_cr, ptr %ppd, align 4
  %is_p   = icmp sgt i32 %pd_cr0, 0
  %is_f   = icmp slt i32 %pd_cr0, 0
  %has_pn = or i1 %has_p, %is_p
  %has_fn = or i1 %has_f, %is_f
  %has_rr = icmp sgt i32 %src, 0
  br i1 %has_rr, label %rr_l, label %rf_e

rr_l:
  %rn = phi i32 [ 0, %rf_l ], [ %rnn, %rr_l ]
  %rn64 = zext i32 %rn to i64
  %p_rrp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 61, i64 %sl64, i64 %rn64
  %rrp   = load i32, ptr %p_rrp, align 4
  %is_eq_ov = icmp eq i32 %rrp, %rpoc
  %pov   = getelementptr inbounds [7 x i32], ptr %is_ovl, i64 0, i64 %ri64
  %ov_v  = load i32, ptr %pov, align 4
  %ov_vn = select i1 %is_eq_ov, i32 1, i32 %ov_v
  store i32 %ov_vn, ptr %pov, align 4
  %d_r2r = call i32 @avm_rel_dist(i32 %rpoc, i32 %rrp, i32 %ohb)
  %d_r2c = call i32 @avm_rel_dist(i32 %cur_oh, i32 %rrp, i32 %ohb)
  %idx7_0 = mul i32 %ri, 7
  %idx7   = add i32 %idx7_0, %rn
  %idx7_64 = zext i32 %idx7 to i64
  %p2r = getelementptr inbounds [49 x i32], ptr %r2r, i64 0, i64 %idx7_64
  %p2c = getelementptr inbounds [49 x i32], ptr %r2c, i64 0, i64 %idx7_64
  store i32 %d_r2r, ptr %p2r, align 4
  store i32 %d_r2c, ptr %p2c, align 4
  %gt0 = icmp sgt i32 %d_r2r, 0
  %lt0 = icmp slt i32 %d_r2r, 0
  %ph0 = getelementptr inbounds [7 x i32], ptr %have_rs0, i64 0, i64 %ri64
  %ph1 = getelementptr inbounds [7 x i32], ptr %have_rs1, i64 0, i64 %ri64
  %v0  = load i32, ptr %ph0, align 4
  %v1  = load i32, ptr %ph1, align 4
  %v0n = select i1 %gt0, i32 1, i32 %v0
  %v1n = select i1 %lt0, i32 1, i32 %v1
  store i32 %v0n, ptr %ph0, align 4
  store i32 %v1n, ptr %ph1, align 4
  %rnn = add i32 %rn, 1
  %rnc = icmp slt i32 %rnn, %src
  br i1 %rnc, label %rr_l, label %rf_e

rf_e:
  %rin = add i32 %ri, 1
  %ric = icmp slt i32 %rin, %nref
  br i1 %ric, label %rf_l, label %build_cnv

build_cnv:
  ; Build refref2curref_idx[i][n] using is_ovl[]
  br label %cnv_i
cnv_i:
  %ci = phi i32 [ 0, %build_cnv ], [ %cin, %cnv_ie ]
  %ci64 = zext i32 %ci to i64
  %p_csl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %ci64
  %csl   = load i32, ptr %p_csl, align 4
  %csl64 = zext i32 %csl to i64
  %p_cc  = getelementptr inbounds [7 x i32], ptr %ref_cnt, i64 0, i64 %ci64
  %cc    = load i32, ptr %p_cc, align 4
  %has_cn = icmp sgt i32 %cc, 0
  br i1 %has_cn, label %cnv_n, label %cnv_ie
cnv_n:
  %cn_i = phi i32 [ 0, %cnv_i ], [ %cn_in, %cnv_m_done ]
  %cn_i64 = zext i32 %cn_i to i64
  %p_crrp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 61, i64 %csl64, i64 %cn_i64
  %crrp   = load i32, ptr %p_crrp, align 4
  br label %cnv_m
cnv_m:
  %cm = phi i32 [ 0, %cnv_n ], [ %cmn, %cnv_m_nxt ]
  %cm_d = icmp sge i32 %cm, %nref
  br i1 %cm_d, label %cnv_m_done, label %cnv_m_chk
cnv_m_chk:
  %cm64 = zext i32 %cm to i64
  %pcm_p = getelementptr inbounds [7 x i32], ptr %ref_poc, i64 0, i64 %cm64
  %pcm_o = getelementptr inbounds [7 x i32], ptr %is_ovl, i64 0, i64 %cm64
  %cm_p  = load i32, ptr %pcm_p, align 4
  %cm_o  = load i32, ptr %pcm_o, align 4
  %eq_p  = icmp eq i32 %crrp, %cm_p
  %no_o  = icmp eq i32 %cm_o, 0
  %m_hit = and i1 %eq_p, %no_o
  br i1 %m_hit, label %cnv_m_done, label %cnv_m_nxt
cnv_m_nxt:
  %cmn = add i32 %cm, 1
  br label %cnv_m
cnv_m_done:
  %cn_res = phi i32 [ -1, %cnv_m ], [ %cm, %cnv_m_chk ]
  %cidx0  = mul i32 %ci, 7
  %cidx   = add i32 %cidx0, %cn_i
  %cidx64 = zext i32 %cidx to i64
  %pcnv_s = getelementptr inbounds [49 x i32], ptr %cnv, i64 0, i64 %cidx64
  store i32 %cn_res, ptr %pcnv_s, align 4
  %cn_in = add i32 %cn_i, 1
  %cn_ic = icmp slt i32 %cn_in, %cc
  br i1 %cn_ic, label %cnv_n, label %cnv_ie
cnv_ie:
  %cin = add i32 %ci, 1
  %cic = icmp slt i32 %cin, %nref
  br i1 %cic, label %cnv_i, label %calc_hp

calc_hp:
  %drlr_hp  = lshr i32 %s16, 30
  %drlr_on  = icmp eq i32 %drlr_hp, 1
  %both_s   = and i1 %has_pn, %has_fn
  %skip_hp  = or i1 %both_s, %drlr_on
  br i1 %skip_hp, label %sort_refs, label %hp_l
hp_l:
  %hi = phi i32 [ 0, %calc_hp ], [ %hin, %hp_l ]
  %hm = phi i32 [ 0, %calc_hp ], [ %hmn, %hp_l ]
  %hi64 = zext i32 %hi to i64
  %phpd = getelementptr inbounds [7 x i32], ptr %pocdiff, i64 0, i64 %hi64
  %hpd  = load i32, ptr %phpd, align 4
  %ahpd = call i32 @llvm.abs.i32(i32 %hpd, i1 false)
  %le2  = icmp sle i32 %ahpd, 2
  %bit  = shl i32 2, %hi
  %hm1  = or i32 %hm, %bit
  %hmn  = select i1 %le2, i32 %hm1, i32 %hm
  %hin  = add i32 %hi, 1
  %hic  = icmp slt i32 %hin, %nref
  br i1 %hic, label %hp_l, label %hp_st
hp_st:
  store i32 %hmn, ptr %p_hp, align 4
  br label %sort_refs

sort_refs:
  br label %sr_o
sr_o:
  %sn = phi i32 [ 0, %sort_refs ], [ %snn, %sr_oe ]
  %sn_gt0 = icmp sgt i32 %sn, 0
  br i1 %sn_gt0, label %sr_i, label %sr_oe
sr_i:
  %sm = phi i32 [ 0, %sr_o ], [ %smn, %sr_i ]
  %cur = phi i32 [ %sn, %sr_o ], [ %curn, %sr_i ]
  %sm64 = zext i32 %sm to i64
  %cur64 = zext i32 %cur to i64
  %pom = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %sm64
  %om  = load i32, ptr %pom, align 4
  %om64 = zext i32 %om to i64
  %pdc = getelementptr inbounds [7 x i32], ptr %pocdiff, i64 0, i64 %cur64
  %pdo = getelementptr inbounds [7 x i32], ptr %pocdiff, i64 0, i64 %om64
  %dc  = load i32, ptr %pdc, align 4
  %do  = load i32, ptr %pdo, align 4
  %gt  = icmp sgt i32 %dc, %do
  %st_v = select i1 %gt, i32 %cur, i32 %om
  %curn = select i1 %gt, i32 %om, i32 %cur
  store i32 %st_v, ptr %pom, align 4
  %smn = add i32 %sm, 1
  %smc = icmp slt i32 %smn, %sn
  br i1 %smc, label %sr_i, label %sr_oe
sr_oe:
  %cur_f = phi i32 [ %sn, %sr_o ], [ %curn, %sr_i ]
  %sn64  = zext i32 %sn to i64
  %posn  = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %sn64
  store i32 %cur_f, ptr %posn, align 4
  %snn = add i32 %sn, 1
  %snc = icmp slt i32 %snn, %nref
  br i1 %snc, label %sr_o, label %find_ff

find_ff:
  br label %ff_l
ff_l:
  %ff = phi i32 [ 0, %find_ff ], [ %ffn, %ff_chk ]
  %ffc = icmp slt i32 %ff, %nref
  br i1 %ffc, label %ff_chk, label %do_topo
ff_chk:
  %ff64 = zext i32 %ff to i64
  %poff = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %ff64
  %off_r = load i32, ptr %poff, align 4
  %off_r64 = zext i32 %off_r to i64
  %prs_ff = getelementptr inbounds [7 x i32], ptr %ref_sign, i64 0, i64 %off_r64
  %rs_ff = load i32, ptr %prs_ff, align 4
  %is_bwd = icmp ne i32 %rs_ff, 0
  %ffn = add i32 %ff, 1
  br i1 %is_bwd, label %ff_l, label %do_topo

do_topo:
  %ti = phi i32 [ 0, %ff_l ], [ 0, %ff_chk ], [ %tin, %do_topo ]
  %tcnt = phi i32 [ 0, %ff_l ], [ 0, %ff_chk ], [ %tcnt_n, %do_topo ]
  %tcnt_n = call i32 @avm_topo_insert(i32 %tcnt, i32 %ti, ptr %topo_ord, ptr %rev_topo, ptr %cnv, ptr %ref_cnt)
  %tin = add i32 %ti, 1
  %tic = icmp slt i32 %tin, %nref
  br i1 %tic, label %do_topo, label %chk_topo_cnt

chk_topo_cnt:
  %topo_ok = icmp sgt i32 %tcnt_n, 1
  br i1 %topo_ok, label %mark_kf_done, label %ret_now

mark_kf_done:
  %mk_i = phi i32 [ 0, %chk_topo_cnt ], [ %mk_in, %mk_nxt ]
  %mk_64 = zext i32 %mk_i to i64
  %pmk_rc = getelementptr inbounds [7 x i32], ptr %ref_cnt, i64 0, i64 %mk_64
  %mk_rc  = load i32, ptr %pmk_rc, align 4
  %p_mksl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %mk_64
  %mksl   = load i32, ptr %p_mksl, align 4
  %mksl64 = zext i32 %mksl to i64
  %p_mkt  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 63, i64 %mksl64
  %mkt    = load ptr, ptr %p_mkt, align 8
  %mk_z0  = icmp sle i32 %mk_rc, 0
  %mk_z1  = icmp eq ptr %mkt, null
  %mk_z   = or i1 %mk_z0, %mk_z1
  br i1 %mk_z, label %mk_set, label %mk_nxt
mk_set:
  %prd0 = getelementptr inbounds [7 x i32], ptr %ref_done0, i64 0, i64 %mk_64
  %prd1 = getelementptr inbounds [7 x i32], ptr %ref_done1, i64 0, i64 %mk_64
  store i32 1, ptr %prd0, align 4
  store i32 1, ptr %prd1, align 4
  br label %mk_nxt
mk_nxt:
  %mk_in = add i32 %mk_i, 1
  %mk_ic = icmp slt i32 %mk_in, %nref
  br i1 %mk_ic, label %mark_kf_done, label %prio0_tip

prio0_tip:
  %p_s18_m = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_m   = load i32, ptr %p_s18_m, align 4
  %stip0   = lshr i32 %s18_m, 24
  %stip    = and i32 %stip0, 3
  %has_stip = icmp ne i32 %stip, 0
  br i1 %has_stip, label %p0_chk_sgn, label %prio1_prep
p0_chk_sgn:
  %p_tr0_m = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_tr1_m = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %tr0_m   = load i32, ptr %p_tr0_m, align 4
  %tr1_m   = load i32, ptr %p_tr1_m, align 4
  %tr0_64  = zext i32 %tr0_m to i64
  %tr1_64  = zext i32 %tr1_m to i64
  %prs_t0  = getelementptr inbounds [7 x i32], ptr %ref_sign, i64 0, i64 %tr0_64
  %prs_t1  = getelementptr inbounds [7 x i32], ptr %ref_sign, i64 0, i64 %tr1_64
  %rs_t0   = load i32, ptr %prs_t0, align 4
  %rs_t1   = load i32, ptr %prs_t1, align 4
  %rs_t_or = or i32 %rs_t0, %rs_t1
  %ok_p0_s = icmp ne i32 %rs_t_or, 0
  br i1 %ok_p0_s, label %p0_add, label %prio1_prep
p0_add:
  %prt_t0 = getelementptr inbounds [7 x i32], ptr %rev_topo, i64 0, i64 %tr0_64
  %prt_t1 = getelementptr inbounds [7 x i32], ptr %rev_topo, i64 0, i64 %tr1_64
  %rt_t0  = load i32, ptr %prt_t0, align 4
  %rt_t1  = load i32, ptr %prt_t1, align 4
  %o_b    = icmp sgt i32 %rt_t0, %rt_t1
  ; When o=1: !o=0 -> src=tr0, tgt=tr1. When o=0: !o=1 -> src=tr1, tgt=tr0.
  %t_src  = select i1 %o_b, i32 %tr0_m, i32 %tr1_m
  %t_tgt  = select i1 %o_b, i32 %tr1_m, i32 %tr0_m
  %ts_64  = zext i32 %t_src to i64
  %tt_64  = zext i32 %t_tgt to i64
  %prc_ts = getelementptr inbounds [7 x i32], ptr %ref_cnt, i64 0, i64 %ts_64
  %rc_ts  = load i32, ptr %prc_ts, align 4
  %ok_ts  = icmp sgt i32 %rc_ts, 0
  br i1 %ok_ts, label %p0_push, label %prio1_prep
p0_push:
  %pp_ts  = getelementptr inbounds [7 x i32], ptr %ref_poc, i64 0, i64 %ts_64
  %pp_tt  = getelementptr inbounds [7 x i32], ptr %ref_poc, i64 0, i64 %tt_64
  %poc_ts = load i32, ptr %pp_ts, align 4
  %poc_tt = load i32, ptr %pp_tt, align 4
  %t_dd   = call i32 @avm_rel_dist(i32 %poc_ts, i32 %poc_tt, i32 %ohb)
  %t_dirb = icmp slt i32 %t_dd, 0
  %t_dir  = zext i1 %t_dirb to i32
  %pmr0   = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 0
  %pmt0   = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 0
  %pmd0   = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 0
  store i32 %t_src, ptr %pmr0, align 4
  store i32 %t_tgt, ptr %pmt0, align 4
  store i32 %t_dir, ptr %pmd0, align 4
  %prd_ts = select i1 %t_dirb, ptr %ref_done1, ptr %ref_done0
  %prd_te = getelementptr inbounds [7 x i32], ptr %prd_ts, i64 0, i64 %ts_64
  store i32 1, ptr %prd_te, align 4
  br label %prio1_prep

prio1_prep:
  %nm_0   = phi i32 [ 0, %prio0_tip ], [ 0, %p0_chk_sgn ], [ 0, %p0_add ], [ 1, %p0_push ]
  %rrfmv0 = lshr i32 %s16, 9
  %rrfmv  = and i32 %rrfmv0, 1
  %is_rr  = icmp ne i32 %rrfmv, 0
  %lim3   = select i1 %is_rr, i32 1, i32 3
  %lim4   = select i1 %is_rr, i32 1, i32 4
  %do_p1  = icmp slt i32 %nm_0, %lim3
  br i1 %do_p1, label %adj_l, label %prio2_chk

adj_l:
  %an   = phi i32 [ 0, %prio1_prep ], [ %ann, %adj_next ]
  %nm_a = phi i32 [ %nm_0, %prio1_prep ], [ %nm_an, %adj_next ]
  %i1 = sub i32 %ff, %an
  %ok_r1a = icmp sgt i32 %i1, 0
  br i1 %ok_r1a, label %chk_r1, label %r1_none
chk_r1:
  %i1m1 = sub i32 %i1, 1
  %i1_64 = zext i32 %i1m1 to i64
  %po1 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %i1_64
  %r1_v = load i32, ptr %po1, align 4
  %r1_64 = zext i32 %r1_v to i64
  %ph1_r = getelementptr inbounds [7 x i32], ptr %have_rs1, i64 0, i64 %r1_64
  %h1_v  = load i32, ptr %ph1_r, align 4
  %ok_h1 = icmp ne i32 %h1_v, 0
  %r1_f  = select i1 %ok_h1, i32 %r1_v, i32 -1
  br label %chk_r2_pre
r1_none:
  br label %chk_r2_pre

chk_r2_pre:
  %ref1 = phi i32 [ %r1_f, %chk_r1 ], [ -1, %r1_none ]
  %i2 = add i32 %ff, %an
  %ok_r2a = icmp slt i32 %i2, %nref
  br i1 %ok_r2a, label %chk_r2, label %r2_none
chk_r2:
  %i2_64 = zext i32 %i2 to i64
  %po2 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %i2_64
  %r2_v = load i32, ptr %po2, align 4
  %r2_64 = zext i32 %r2_v to i64
  %ph0_r = getelementptr inbounds [7 x i32], ptr %have_rs0, i64 0, i64 %r2_64
  %h0_v  = load i32, ptr %ph0_r, align 4
  %ok_h2 = icmp ne i32 %h0_v, 0
  %r2_f  = select i1 %ok_h2, i32 %r2_v, i32 -1
  br label %cmp_r1r2
r2_none:
  br label %cmp_r1r2

cmp_r1r2:
  %ref2 = phi i32 [ %r2_f, %chk_r2 ], [ -1, %r2_none ]
  %has1 = icmp sge i32 %ref1, 0
  %has2 = icmp sge i32 %ref2, 0
  %both12 = and i1 %has1, %has2
  br i1 %both12, label %cmp_acr, label %adj_ord_done

cmp_acr:
  %r1b64 = zext i32 %ref1 to i64
  %p_c1  = getelementptr inbounds [7 x i32], ptr %ref_cnt, i64 0, i64 %r1b64
  %c1_v  = load i32, ptr %p_c1, align 4
  %c1_gt = icmp sgt i32 %c1_v, 0
  br i1 %c1_gt, label %acr1_pre, label %acr2_pre
acr1_pre:
  %b1_off = mul i32 %ref1, 7
  br label %acr1_l
acr1_l:
  %k1 = phi i32 [ 0, %acr1_pre ], [ %k1n, %acr1_l ]
  %b1 = phi i32 [ 255, %acr1_pre ], [ %b1n, %acr1_l ]
  %idx1 = add i32 %b1_off, %k1
  %idx1_64 = zext i32 %idx1 to i64
  %p1r = getelementptr inbounds [49 x i32], ptr %r2r, i64 0, i64 %idx1_64
  %p1c = getelementptr inbounds [49 x i32], ptr %r2c, i64 0, i64 %idx1_64
  %v1r = load i32, ptr %p1r, align 4
  %v1c = load i32, ptr %p1c, align 4
  %a1v = call i32 @llvm.abs.i32(i32 %v1r, i1 false)
  %m1a = icmp slt i32 %v1c, 0
  %m1b = icmp slt i32 %v1r, 0
  %m1c = icmp slt i32 %a1v, %b1
  %m1_0 = and i1 %m1a, %m1b
  %m1_1 = and i1 %m1_0, %m1c
  %b1n = select i1 %m1_1, i32 %a1v, i32 %b1
  %k1n = add i32 %k1, 1
  %k1c = icmp slt i32 %k1n, %c1_v
  br i1 %k1c, label %acr1_l, label %acr2_pre

acr2_pre:
  %b1_f = phi i32 [ 255, %cmp_acr ], [ %b1n, %acr1_l ]
  %r2b64 = zext i32 %ref2 to i64
  %p_c2  = getelementptr inbounds [7 x i32], ptr %ref_cnt, i64 0, i64 %r2b64
  %c2_v  = load i32, ptr %p_c2, align 4
  %c2_gt = icmp sgt i32 %c2_v, 0
  br i1 %c2_gt, label %acr2_lpre, label %acr_dec
acr2_lpre:
  %b2_off = mul i32 %ref2, 7
  br label %acr2_l
acr2_l:
  %k2 = phi i32 [ 0, %acr2_lpre ], [ %k2n, %acr2_l ]
  %b2 = phi i32 [ 255, %acr2_lpre ], [ %b2n, %acr2_l ]
  %idx2 = add i32 %b2_off, %k2
  %idx2_64 = zext i32 %idx2 to i64
  %p2r_a = getelementptr inbounds [49 x i32], ptr %r2r, i64 0, i64 %idx2_64
  %p2c_a = getelementptr inbounds [49 x i32], ptr %r2c, i64 0, i64 %idx2_64
  %v2r = load i32, ptr %p2r_a, align 4
  %v2c = load i32, ptr %p2c_a, align 4
  %a2v = call i32 @llvm.abs.i32(i32 %v2r, i1 false)
  %m2a = icmp sgt i32 %v2c, 0
  %m2b = icmp sgt i32 %v2r, 0
  %m2c = icmp slt i32 %a2v, %b2
  %m2_0 = and i1 %m2a, %m2b
  %m2_1 = and i1 %m2_0, %m2c
  %b2n = select i1 %m2_1, i32 %a2v, i32 %b2
  %k2n = add i32 %k2, 1
  %k2c = icmp slt i32 %k2n, %c2_v
  br i1 %k2c, label %acr2_l, label %acr_dec
acr_dec:
  %b2_f  = phi i32 [ 255, %acr2_pre ], [ %b2n, %acr2_l ]
  %pick1 = icmp slt i32 %b1_f, %b2_f
  br label %adj_ord_done

adj_ord_done:
  %ord1 = phi i1 [ false, %cmp_r1r2 ], [ %pick1, %acr_dec ]
  br i1 %ord1, label %adj_p1_a, label %adj_p2

adj_p1_a:
  %r1_64a = zext i32 %ref1 to i64
  %prd_1a = getelementptr inbounds [7 x i32], ptr %ref_done1, i64 0, i64 %r1_64a
  %d1a = load i32, ptr %prd_1a, align 4
  %nd1a = icmp eq i32 %d1a, 0
  br i1 %nd1a, label %adj_push1a, label %adj_p2
adj_push1a:
  %nm_a64 = zext i32 %nm_a to i64
  %pmr_1a = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 %nm_a64
  %pmt_1a = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 %nm_a64
  %pmd_1a = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 %nm_a64
  store i32 %ref1, ptr %pmr_1a, align 4
  store i32 -1,    ptr %pmt_1a, align 4
  store i32 1,     ptr %pmd_1a, align 4
  store i32 1,     ptr %prd_1a, align 4
  %nm_1a = add i32 %nm_a, 1
  %hit_1a = icmp eq i32 %nm_1a, %lim3
  br i1 %hit_1a, label %prio2_chk, label %adj_p2

adj_p2:
  %nm_b = phi i32 [ %nm_a, %adj_ord_done ], [ %nm_a, %adj_p1_a ], [ %nm_1a, %adj_push1a ]
  br i1 %has2, label %adj_p2_chk, label %adj_p1_b
adj_p2_chk:
  %r2_64a = zext i32 %ref2 to i64
  %prd_2  = getelementptr inbounds [7 x i32], ptr %ref_done0, i64 0, i64 %r2_64a
  %d2_v   = load i32, ptr %prd_2, align 4
  %nd2    = icmp eq i32 %d2_v, 0
  br i1 %nd2, label %adj_push2, label %adj_p1_b
adj_push2:
  %nm_b64 = zext i32 %nm_b to i64
  %pmr_2  = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 %nm_b64
  %pmt_2  = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 %nm_b64
  %pmd_2  = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 %nm_b64
  store i32 %ref2, ptr %pmr_2, align 4
  store i32 -1,    ptr %pmt_2, align 4
  store i32 0,     ptr %pmd_2, align 4
  store i32 1,     ptr %prd_2, align 4
  %nm_2 = add i32 %nm_b, 1
  %hit_2 = icmp eq i32 %nm_2, %lim3
  br i1 %hit_2, label %prio2_chk, label %adj_p1_b

adj_p1_b:
  %nm_c = phi i32 [ %nm_b, %adj_p2 ], [ %nm_b, %adj_p2_chk ], [ %nm_2, %adj_push2 ]
  %not_ord = xor i1 %ord1, true
  %try_1b  = and i1 %not_ord, %has1
  br i1 %try_1b, label %adj_p1_b_chk, label %adj_next
adj_p1_b_chk:
  %r1_64b = zext i32 %ref1 to i64
  %prd_1b = getelementptr inbounds [7 x i32], ptr %ref_done1, i64 0, i64 %r1_64b
  %d1b    = load i32, ptr %prd_1b, align 4
  %nd1b   = icmp eq i32 %d1b, 0
  br i1 %nd1b, label %adj_push1b, label %adj_next
adj_push1b:
  %nm_c64 = zext i32 %nm_c to i64
  %pmr_1b = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 %nm_c64
  %pmt_1b = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 %nm_c64
  %pmd_1b = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 %nm_c64
  store i32 %ref1, ptr %pmr_1b, align 4
  store i32 -1,    ptr %pmt_1b, align 4
  store i32 1,     ptr %pmd_1b, align 4
  store i32 1,     ptr %prd_1b, align 4
  %nm_1b = add i32 %nm_c, 1
  %hit_1b = icmp eq i32 %nm_1b, %lim3
  br i1 %hit_1b, label %prio2_chk, label %adj_next

adj_next:
  %nm_an = phi i32 [ %nm_c, %adj_p1_b ], [ %nm_c, %adj_p1_b_chk ], [ %nm_1b, %adj_push1b ]
  %ann = add i32 %an, 1
  %anc = icmp slt i32 %ann, 2
  br i1 %anc, label %adj_l, label %prio2_chk

prio2_chk:
  %nm_1 = phi i32 [ %nm_0, %prio1_prep ], [ %nm_1a, %adj_push1a ], [ %nm_2, %adj_push2 ], [ %nm_1b, %adj_push1b ], [ %nm_an, %adj_next ]
  %p2_lt = icmp slt i32 %nm_1, %lim3
  %p2_ff = icmp sgt i32 %ff, 0
  %do_p2 = and i1 %p2_lt, %p2_ff
  br i1 %do_p2, label %bo_1, label %prio3_chk

bo_1:
  %ffm1 = sub i32 %ff, 1
  %ffm1_64 = zext i32 %ffm1 to i64
  %pbo1 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %ffm1_64
  %bo1_r = load i32, ptr %pbo1, align 4
  %bo1_64 = zext i32 %bo1_r to i64
  %prd_bo1 = getelementptr inbounds [7 x i32], ptr %ref_done0, i64 0, i64 %bo1_64
  %dbo1 = load i32, ptr %prd_bo1, align 4
  %ndbo1 = icmp eq i32 %dbo1, 0
  br i1 %ndbo1, label %bo1_push, label %bo_2
bo1_push:
  %nm_1_64 = zext i32 %nm_1 to i64
  %pmr_b1 = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 %nm_1_64
  %pmt_b1 = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 %nm_1_64
  %pmd_b1 = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 %nm_1_64
  store i32 %bo1_r, ptr %pmr_b1, align 4
  store i32 -1,     ptr %pmt_b1, align 4
  store i32 0,      ptr %pmd_b1, align 4
  store i32 1,      ptr %prd_bo1, align 4
  %nm_bo1 = add i32 %nm_1, 1
  br label %bo_2
bo_2:
  %nm_2b = phi i32 [ %nm_1, %bo_1 ], [ %nm_bo1, %bo1_push ]
  %bo2_lt = icmp slt i32 %nm_2b, %lim3
  %bo2_ff = icmp sgt i32 %ff, 1
  %do_bo2 = and i1 %bo2_lt, %bo2_ff
  br i1 %do_bo2, label %bo_2c, label %prio3_chk
bo_2c:
  %ffm2 = sub i32 %ff, 2
  %ffm2_64 = zext i32 %ffm2 to i64
  %pbo2 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %ffm2_64
  %bo2_r = load i32, ptr %pbo2, align 4
  %bo2_64 = zext i32 %bo2_r to i64
  %prd_bo2 = getelementptr inbounds [7 x i32], ptr %ref_done0, i64 0, i64 %bo2_64
  %dbo2 = load i32, ptr %prd_bo2, align 4
  %ndbo2 = icmp eq i32 %dbo2, 0
  br i1 %ndbo2, label %bo2_push, label %prio3_chk
bo2_push:
  %nm_2b64 = zext i32 %nm_2b to i64
  %pmr_b2 = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 %nm_2b64
  %pmt_b2 = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 %nm_2b64
  %pmd_b2 = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 %nm_2b64
  store i32 %bo2_r, ptr %pmr_b2, align 4
  store i32 -1,     ptr %pmt_b2, align 4
  store i32 0,      ptr %pmd_b2, align 4
  store i32 1,      ptr %prd_bo2, align 4
  %nm_bo2 = add i32 %nm_2b, 1
  br label %prio3_chk

prio3_chk:
  %nm_2f = phi i32 [ %nm_1, %prio2_chk ], [ %nm_2b, %bo_2 ], [ %nm_2b, %bo_2c ], [ %nm_bo2, %bo2_push ]
  %do_p3 = icmp slt i32 %nm_2f, %lim4
  br i1 %do_p3, label %p3_lp, label %run_mfmvs
p3_lp:
  %p3_n = phi i32 [ %tcnt_n, %prio3_chk ], [ %p3_nm1, %p3_nxt ]
  %nm_p3 = phi i32 [ %nm_2f, %prio3_chk ], [ %nm_p3n, %p3_nxt ]
  %p3_nm1 = sub i32 %p3_n, 1
  %p3_ok  = icmp sge i32 %p3_nm1, 0
  br i1 %p3_ok, label %p3_bd, label %run_mfmvs
p3_bd:
  %p3_64  = zext i32 %p3_nm1 to i64
  %ptp    = getelementptr inbounds [7 x i32], ptr %topo_ord, i64 0, i64 %p3_64
  %p3_ref = load i32, ptr %ptp, align 4
  %p3_r64 = zext i32 %p3_ref to i64
  %ppd_3  = getelementptr inbounds [7 x i32], ptr %pocdiff, i64 0, i64 %p3_r64
  %pd_3   = load i32, ptr %ppd_3, align 4
  %p3_dirb = icmp sgt i32 %pd_3, 0
  %p3_dir = zext i1 %p3_dirb to i32
  %prd_p3a = select i1 %p3_dirb, ptr %ref_done1, ptr %ref_done0
  %prd_p3ae = getelementptr inbounds [7 x i32], ptr %prd_p3a, i64 0, i64 %p3_r64
  %d_p3a = load i32, ptr %prd_p3ae, align 4
  %nd_p3a = icmp eq i32 %d_p3a, 0
  br i1 %nd_p3a, label %p3_pusha, label %p3_chkb
p3_pusha:
  %nm_p3a64 = zext i32 %nm_p3 to i64
  %pmr_3a = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 %nm_p3a64
  %pmt_3a = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 %nm_p3a64
  %pmd_3a = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 %nm_p3a64
  store i32 %p3_ref, ptr %pmr_3a, align 4
  store i32 -1,      ptr %pmt_3a, align 4
  store i32 %p3_dir, ptr %pmd_3a, align 4
  store i32 1,       ptr %prd_p3ae, align 4
  %nm_3a = add i32 %nm_p3, 1
  %hit_3a = icmp eq i32 %nm_3a, %lim4
  br i1 %hit_3a, label %run_mfmvs, label %p3_chkb
p3_chkb:
  %nm_p3b = phi i32 [ %nm_p3, %p3_bd ], [ %nm_3a, %p3_pusha ]
  %p3_odir = xor i32 %p3_dir, 1
  %prd_p3b = select i1 %p3_dirb, ptr %ref_done0, ptr %ref_done1
  %prd_p3be = getelementptr inbounds [7 x i32], ptr %prd_p3b, i64 0, i64 %p3_r64
  %d_p3b = load i32, ptr %prd_p3be, align 4
  %nd_p3b = icmp eq i32 %d_p3b, 0
  br i1 %nd_p3b, label %p3_pushb, label %p3_nxt
p3_pushb:
  %nm_p3b64 = zext i32 %nm_p3b to i64
  %pmr_3b = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 %nm_p3b64
  %pmt_3b = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 %nm_p3b64
  %pmd_3b = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 %nm_p3b64
  store i32 %p3_ref,  ptr %pmr_3b, align 4
  store i32 -1,       ptr %pmt_3b, align 4
  store i32 %p3_odir, ptr %pmd_3b, align 4
  store i32 1,        ptr %prd_p3be, align 4
  %nm_3b = add i32 %nm_p3b, 1
  %hit_3b = icmp eq i32 %nm_3b, %lim4
  br i1 %hit_3b, label %run_mfmvs, label %p3_nxt
p3_nxt:
  %nm_p3n = phi i32 [ %nm_p3b, %p3_chkb ], [ %nm_3b, %p3_pushb ]
  br label %p3_lp

run_mfmvs:
  %n_mfmvs = phi i32 [ %nm_2f, %prio3_chk ], [ %nm_p3, %p3_lp ], [ %nm_3a, %p3_pusha ], [ %nm_3b, %p3_pushb ]
  %has_any = icmp sgt i32 %n_mfmvs, 0
  br i1 %has_any, label %geom_prep, label %ret_now

geom_prep:
  %p_tms_g = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 3
  %tms_g   = load i32, ptr %p_tms_g, align 4
  %sstep   = add i32 %tms_g, 1
  %p_sb_g  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 10
  %sbsz_g  = load i32, ptr %p_sb_g, align 4
  %sb_gt64 = icmp sgt i32 %sbsz_g, 64
  %ss_gt1  = icmp sgt i32 %sstep, 1
  %mfmv_sb_b = and i1 %sb_gt64, %ss_gt1
  %mfmv_sb = zext i1 %mfmv_sb_b to i32
  %k_shift = add i32 3, %mfmv_sb
  %sbsz8   = shl i32 8, %mfmv_sb
  %ss_eq1  = icmp eq i32 %sstep, 1
  %edge_sh = zext i1 %ss_eq1 to i32
  %mfmv_edge = lshr i32 %sbsz8, %edge_sh
  %ss_m1   = sub i32 %sstep, 1
  %pos_msk = xor i32 %ss_m1, -1
  %iw8_m1  = sub i32 %iw8, 1
  %ces     = ashr i32 %iw8_m1, %k_shift
  %sb_negm = sub i32 0, %sbsz8

  %sf0_arr  = alloca [7 x i32], align 4
  %sf1_arr  = alloca [7 x i32], align 4
  %r2r_arr  = alloca [7 x i32], align 4
  %r2i_arr  = alloca [7 x i32], align 4
  br label %mfmv_lp

mfmv_lp:
  %mn = phi i32 [ 0, %geom_prep ], [ %mnn, %mfmv_nxt ]
  %mn64 = zext i32 %mn to i64
  %pm_r = getelementptr inbounds [4 x i32], ptr %mfmv_ref, i64 0, i64 %mn64
  %pm_t = getelementptr inbounds [4 x i32], ptr %mfmv_tgt, i64 0, i64 %mn64
  %pm_d = getelementptr inbounds [4 x i32], ptr %mfmv_dir, i64 0, i64 %mn64
  %m_ref = load i32, ptr %pm_r, align 4
  %m_tgt = load i32, ptr %pm_t, align 4
  %m_dir = load i32, ptr %pm_d, align 4
  %mr64  = zext i32 %m_ref to i64
  %p_msl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %mr64
  %msl   = load i32, ptr %p_msl, align 4
  %msl64 = zext i32 %msl to i64
  %p_src = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 63, i64 %msl64
  %src_t = load ptr, ptr %p_src, align 8
  %p_mp  = getelementptr inbounds [7 x i32], ptr %ref_poc, i64 0, i64 %mr64
  %mpoc  = load i32, ptr %p_mp, align 4
  %d1    = call i32 @avm_rel_dist(i32 %mpoc, i32 %cur_oh, i32 %ohb)
  %ad1   = call i32 @llvm.abs.i32(i32 %d1, i1 false)
  %d1_ok = icmp sle i32 %ad1, 31
  %src_ok = icmp ne ptr %src_t, null
  %can_m  = and i1 %d1_ok, %src_ok
  br i1 %can_m, label %prep_sf, label %mfmv_nxt

prep_sf:
  %p_mrc   = getelementptr inbounds [7 x i32], ptr %ref_cnt, i64 0, i64 %mr64
  %mrc     = load i32, ptr %p_mrc, align 4
  %has_mrc = icmp sgt i32 %mrc, 0
  br i1 %has_mrc, label %sf_l, label %mfmv_nxt
sf_l:
  %mi = phi i32 [ 0, %prep_sf ], [ %min, %sf_st ]
  %mi64 = zext i32 %mi to i64
  %p_rrp2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 61, i64 %msl64, i64 %mi64
  %rrp2 = load i32, ptr %p_rrp2, align 4
  %d2_raw = call i32 @avm_rel_dist(i32 %mpoc, i32 %rrp2, i32 %ohb)
  %d2_p31 = add i32 %d2_raw, 31
  %d2_vld = icmp ult i32 %d2_p31, 63
  %d2_st  = select i1 %d2_vld, i32 %d2_raw, i32 127
  %pr2r   = getelementptr inbounds [7 x i32], ptr %r2r_arr, i64 0, i64 %mi64
  store i32 %d2_st, ptr %pr2r, align 4
  %d2_nz  = icmp ne i32 %d2_raw, 0
  br i1 %d2_nz, label %find_r2i, label %r2i_done
find_r2i:
  %rl = phi i32 [ 0, %sf_l ], [ %rln, %r2i_nxt ]
  %rl_d = icmp sge i32 %rl, %nref
  br i1 %rl_d, label %r2i_done, label %r2i_chk
r2i_chk:
  %rl64 = zext i32 %rl to i64
  %prl_p = getelementptr inbounds [7 x i32], ptr %ref_poc, i64 0, i64 %rl64
  %rl_p  = load i32, ptr %prl_p, align 4
  %rl_m  = icmp eq i32 %rrp2, %rl_p
  br i1 %rl_m, label %r2i_done, label %r2i_nxt
r2i_nxt:
  %rln = add i32 %rl, 1
  br label %find_r2i
r2i_done:
  %r2i_v = phi i32 [ -1, %sf_l ], [ -1, %find_r2i ], [ %rl, %r2i_chk ]
  %pr2i  = getelementptr inbounds [7 x i32], ptr %r2i_arr, i64 0, i64 %mi64
  store i32 %r2i_v, ptr %pr2i, align 4
  %d2_c   = select i1 %d2_vld, i32 %d2_raw, i32 0
  %ad2    = call i32 @llvm.abs.i32(i32 %d2_c, i1 false)
  %ad2_c  = call i32 @llvm.smin.i32(i32 %ad2, i32 31)
  %ad2_64 = zext i32 %ad2_c to i64
  %pdv    = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %ad2_64
  %dv     = load i32, ptr %pdv, align 4
  %cd1    = call i32 @llvm.smin.i32(i32 %ad1, i32 31)
  %sf_m   = mul i32 %cd1, %dv
  %d1_lt0 = icmp slt i32 %d1, 0
  %d2_lt0 = icmp slt i32 %d2_c, 0
  %neg_sf = xor i1 %d1_lt0, %d2_lt0
  %nsf    = sub i32 0, %sf_m
  %sf_v   = select i1 %neg_sf, i32 %nsf, i32 %sf_m
  %msf_v  = sub i32 0, %sf_v
  %psf    = getelementptr inbounds [7 x i32], ptr %sf0_arr, i64 0, i64 %mi64
  store i32 %msf_v, ptr %psf, align 4
  ; sf1: d3 = d1 - d2; sf1 = min(abs(d3), 31) * dv; if ((d3 < 0) ^ (d2 > 0)) sf1 *= -1
  %d3     = sub i32 %d1, %d2_c
  %ad3    = call i32 @llvm.abs.i32(i32 %d3, i1 false)
  %cd3    = call i32 @llvm.smin.i32(i32 %ad3, i32 31)
  %sf1_m  = mul i32 %cd3, %dv
  %d3_lt0 = icmp slt i32 %d3, 0
  %d2_gt0 = icmp sgt i32 %d2_c, 0
  %neg_s1 = xor i1 %d3_lt0, %d2_gt0
  %nsf1   = sub i32 0, %sf1_m
  %sf1_v  = select i1 %neg_s1, i32 %nsf1, i32 %sf1_m
  %psf1   = getelementptr inbounds [7 x i32], ptr %sf1_arr, i64 0, i64 %mi64
  store i32 %sf1_v, ptr %psf1, align 4
  br label %sf_st
sf_st:
  %min    = add i32 %mi, 1
  %mic    = icmp slt i32 %min, %mrc
  br i1 %mic, label %sf_l, label %proj_y

proj_y:
  %dir_b = icmp ne i32 %m_dir, 0
  %mv_off = select i1 %dir_b, i64 2, i64 0
  %rf_off = select i1 %dir_b, i64 5, i64 4
  br label %py_l
py_l:
  %py = phi i32 [ 0, %proj_y ], [ %pyn, %py_e ]
  %pyc = icmp slt i32 %py, %ih8
  br i1 %pyc, label %px_l, label %mfmv_nxt
px_l:
  %px = phi i32 [ 0, %py_l ], [ %pxn, %px_e ]
  %pxc = icmp slt i32 %px, %iw8
  br i1 %pxc, label %pb_do, label %py_e
pb_do:
  %pidx0 = mul i32 %py, %iw8
  %pidx  = add i32 %pidx0, %px
  %pboff  = mul i32 %pidx, 8
  %poff64 = zext i32 %pboff to i64
  %psb   = getelementptr inbounds i8, ptr %src_t, i64 %poff64
  %p_br  = getelementptr inbounds i8, ptr %psb, i64 %rf_off
  %br8   = load i8, ptr %p_br, align 1
  %b_ref = sext i8 %br8 to i32
  %br_ok0 = icmp sge i32 %b_ref, 0
  %br_ok1 = icmp slt i32 %b_ref, %mrc
  %br_ok  = and i1 %br_ok0, %br_ok1
  br i1 %br_ok, label %pb_mv, label %px_e
pb_mv:
  %p_my = getelementptr inbounds i8, ptr %psb, i64 %mv_off
  %mx_o = add i64 %mv_off, 1
  %p_mx = getelementptr inbounds i8, ptr %psb, i64 %mx_o
  %qy8  = load i8, ptr %p_my, align 1
  %qx8  = load i8, ptr %p_mx, align 1
  %inv_y = icmp eq i8 %qy8, -128
  %inv_x = icmp eq i8 %qx8, -128
  %is_inv = and i1 %inv_y, %inv_x
  br i1 %is_inv, label %px_e, label %pb_deq

pb_deq:
  %br64 = zext i32 %b_ref to i64
  %p_r2i = getelementptr inbounds [7 x i32], ptr %r2i_arr, i64 0, i64 %br64
  %r2idx = load i32, ptr %p_r2i, align 4
  %bmy = call i32 @avm_mfmv_dequant_comp(i8 %qy8)
  %bmx = call i32 @avm_mfmv_dequant_comp(i8 %qx8)
  %has_r2i = icmp ne i32 %r2idx, -1
  %do_cti  = and i1 %mt_ok, %has_r2i
  br i1 %do_cti, label %pb_cti, label %pb_chk_r2r

pb_cti:
  call void @avm_check_traj_intersect(ptr %rp_traj, ptr %rp_map, i32 %iw8, i32 %ih8, i32 %sbsz8, i32 %mfmv_edge, i32 %k_shift, i32 %pos_msk, i32 %ces, i32 %m_ref, i32 %r2idx, i32 %py, i32 %px, i32 %bmy, i32 %bmx)
  br label %pb_chk_r2r

pb_chk_r2r:
  %p_r2 = getelementptr inbounds [7 x i32], ptr %r2r_arr, i64 0, i64 %br64
  %r2v  = load i32, ptr %p_r2, align 4
  %r2_inv = icmp eq i32 %r2v, 127
  br i1 %r2_inv, label %px_e, label %pb_chk_sign
pb_chk_sign:
  %r2_nz = icmp ne i32 %r2v, 0
  %r2_lt = icmp slt i32 %r2v, 0
  %s_mis = icmp ne i1 %r2_lt, %dir_b
  %bad_s = and i1 %r2_nz, %s_mis
  br i1 %bad_s, label %px_e, label %pb_proj

pb_proj:
  %p_sf = getelementptr inbounds [7 x i32], ptr %sf0_arr, i64 0, i64 %br64
  %msf  = load i32, ptr %p_sf, align 4
  %mv1y = call i32 @avm_mfmv_scale_comp(i32 %bmy, i32 %msf)
  %mv1x = call i32 @avm_mfmv_scale_comp(i32 %bmx, i32 %msf)
  %ay1  = call i32 @llvm.abs.i32(i32 %mv1y, i1 false)
  %sy1  = lshr i32 %ay1, 6
  %ny1  = sub i32 0, %sy1
  %my_n = icmp slt i32 %mv1y, 0
  %dy1  = select i1 %my_n, i32 %ny1, i32 %sy1
  %y1_0 = sub i32 %py, %dy1
  %y1_a = icmp sge i32 %y1_0, 0
  %y1_b = icmp slt i32 %y1_0, %ih8
  %y1_ok = and i1 %y1_a, %y1_b
  br i1 %y1_ok, label %pb_x1, label %px_e
pb_x1:
  %y1   = and i32 %y1_0, %pos_msk
  %ax1  = call i32 @llvm.abs.i32(i32 %mv1x, i1 false)
  %sx1  = lshr i32 %ax1, 6
  %nx1  = sub i32 0, %sx1
  %mx_n = icmp slt i32 %mv1x, 0
  %dx1  = select i1 %mx_n, i32 %nx1, i32 %sx1
  %x1_0 = sub i32 %px, %dx1
  %x1_a = icmp sge i32 %x1_0, 0
  %x1_b = icmp slt i32 %x1_0, %iw8
  %x1_ok = and i1 %x1_a, %x1_b
  br i1 %x1_ok, label %pb_sb, label %px_e
pb_sb:
  %x1   = and i32 %x1_0, %pos_msk
  %y_ps = and i32 %y1, %sb_negm
  %y_pe0 = add i32 %y_ps, %sbsz8
  %y_pe = call i32 @llvm.smin.i32(i32 %y_pe0, i32 %ih8)
  %py_ok0 = icmp sge i32 %py, %y_ps
  %py_ok1 = icmp slt i32 %py, %y_pe
  %x_sa = and i32 %x1, %sb_negm
  %x_ps0 = sub i32 %x_sa, %mfmv_edge
  %x_ps = call i32 @llvm.smax.i32(i32 %x_ps0, i32 0)
  %x_pe0 = add i32 %x_sa, %sbsz8
  %x_pe1 = add i32 %x_pe0, %mfmv_edge
  %x_pe = call i32 @llvm.smin.i32(i32 %x_pe1, i32 %iw8)
  %px_ok0 = icmp sge i32 %px, %x_ps
  %px_ok1 = icmp slt i32 %px, %x_pe
  %sb_ok0 = and i1 %py_ok0, %py_ok1
  %sb_ok1 = and i1 %px_ok0, %px_ok1
  %sb_ok  = and i1 %sb_ok0, %sb_ok1
  br i1 %sb_ok, label %pb_st, label %px_e
pb_st:
  %o1_0 = mul i32 %y1, %iw8
  %o1   = add i32 %o1_0, %x1
  %o1b  = mul i32 %o1, 8
  %o1_64 = zext i32 %o1b to i64
  %pd1  = getelementptr inbounds i8, ptr %rp, i64 %o1_64
  %p_old_d = getelementptr inbounds i8, ptr %pd1, i64 4
  %p_vld = getelementptr inbounds i8, ptr %pd1, i64 5
  %vld8 = load i8, ptr %p_vld, align 1
  %ar2  = call i32 @llvm.abs.i32(i32 %r2v, i1 false)
  %ar2_8 = trunc i32 %ar2 to i8
  %already = icmp ne i8 %vld8, 0
  br i1 %already, label %chk_ovw, label %pb_traj_wr
chk_ovw:
  %tgt_m1 = icmp eq i32 %m_tgt, -1
  %r2i_ne = icmp ne i32 %r2idx, %m_tgt
  %old_d8 = load i8, ptr %p_old_d, align 1
  %same_d = icmp eq i8 %old_d8, %ar2_8
  %skip0  = or i1 %tgt_m1, %r2i_ne
  %skip   = or i1 %skip0, %same_d
  br i1 %skip, label %px_e, label %pb_traj_wr

pb_traj_wr:
  br i1 %mt_ok, label %do_traj_wr, label %pb_wr
do_traj_wr:
  %x1_sh = ashr i32 %x1, %k_shift
  %px_sh = ashr i32 %px, %k_shift
  %k1_w  = sub i32 %x1_sh, %px_sh
  %k1_p1 = add i32 %k1_w, 1
  %tj_off0 = mul i32 %m_ref, %tot8
  %tj_off  = add i32 %tj_off0, %o1
  %tj_64   = zext i32 %tj_off to i64
  %ptj_w   = getelementptr inbounds i32, ptr %rp_traj, i64 %tj_64
  %ptj_wy  = getelementptr inbounds i16, ptr %ptj_w, i64 0
  %ptj_wx  = getelementptr inbounds i16, ptr %ptj_w, i64 1
  %mv1y_lo = call i32 @llvm.smax.i32(i32 %mv1y, i32 -2047)
  %mv1y_cl = call i32 @llvm.smin.i32(i32 %mv1y_lo, i32 2047)
  %mv1x_lo = call i32 @llvm.smax.i32(i32 %mv1x, i32 -2047)
  %mv1x_cl = call i32 @llvm.smin.i32(i32 %mv1x_lo, i32 2047)
  %mv1y_16 = trunc i32 %mv1y_cl to i16
  %mv1x_16 = trunc i32 %mv1x_cl to i16
  store i16 %mv1y_16, ptr %ptj_wy, align 2
  store i16 %mv1x_16, ptr %ptj_wx, align 2
  %mp_r1 = mul i32 %k1_p1, 7
  %mp_rf1 = add i32 %mp_r1, %m_ref
  %mp_o1a = mul i32 %mp_rf1, %tot8
  %mp_o1  = add i32 %mp_o1a, %pidx
  %mp_o1_64 = zext i32 %mp_o1 to i64
  %pmp_w1 = getelementptr inbounds i16, ptr %rp_map, i64 %mp_o1_64
  %pmp_w1x = getelementptr inbounds i8, ptr %pmp_w1, i64 1
  %dy_1p = sub i32 %y1, %py
  %dx_1p = sub i32 %x1, %px
  %dy_1p8 = trunc i32 %dy_1p to i8
  %dx_1p8 = trunc i32 %dx_1p to i8
  store i8 %dy_1p8, ptr %pmp_w1, align 1
  store i8 %dx_1p8, ptr %pmp_w1x, align 1
  %has_r2i_w = icmp sge i32 %r2idx, 0
  br i1 %has_r2i_w, label %do_traj_wr2, label %pb_wr

do_traj_wr2:
  %p_sf1 = getelementptr inbounds [7 x i32], ptr %sf1_arr, i64 0, i64 %br64
  %msf1  = load i32, ptr %p_sf1, align 4
  %mv2y  = call i32 @avm_mfmv_scale_comp(i32 %bmy, i32 %msf1)
  %mv2x  = call i32 @avm_mfmv_scale_comp(i32 %bmx, i32 %msf1)
  %tj2_off0 = mul i32 %r2idx, %tot8
  %tj2_off  = add i32 %tj2_off0, %o1
  %tj2_64   = zext i32 %tj2_off to i64
  %ptj2_w   = getelementptr inbounds i32, ptr %rp_traj, i64 %tj2_64
  %ptj2_wy  = getelementptr inbounds i16, ptr %ptj2_w, i64 0
  %ptj2_wx  = getelementptr inbounds i16, ptr %ptj2_w, i64 1
  %mv2y_lo = call i32 @llvm.smax.i32(i32 %mv2y, i32 -2047)
  %mv2y_cl = call i32 @llvm.smin.i32(i32 %mv2y_lo, i32 2047)
  %mv2x_lo = call i32 @llvm.smax.i32(i32 %mv2x, i32 -2047)
  %mv2x_cl = call i32 @llvm.smin.i32(i32 %mv2x_lo, i32 2047)
  %mv2y_16 = trunc i32 %mv2y_cl to i16
  %mv2x_16 = trunc i32 %mv2x_cl to i16
  store i16 %mv2y_16, ptr %ptj2_wy, align 2
  store i16 %mv2x_16, ptr %ptj2_wx, align 2
  %aby = call i32 @llvm.abs.i32(i32 %bmy, i1 false)
  %sby = lshr i32 %aby, 6
  %nby = sub i32 0, %sby
  %by_n = icmp slt i32 %bmy, 0
  %dby = select i1 %by_n, i32 %nby, i32 %sby
  %y2_w0 = add i32 %py, %dby
  %y2_ok0 = icmp sge i32 %y2_w0, %y_ps
  %y2_ok1 = icmp slt i32 %y2_w0, %y_pe
  %y2_ok  = and i1 %y2_ok0, %y2_ok1
  br i1 %y2_ok, label %do_traj_wr2x, label %pb_wr

do_traj_wr2x:
  %y2_w = and i32 %y2_w0, %pos_msk
  %abx = call i32 @llvm.abs.i32(i32 %bmx, i1 false)
  %sbx = lshr i32 %abx, 6
  %nbx = sub i32 0, %sbx
  %bx_n = icmp slt i32 %bmx, 0
  %dbx = select i1 %bx_n, i32 %nbx, i32 %sbx
  %x2_w0 = add i32 %px, %dbx
  %x2_ok0 = icmp sge i32 %x2_w0, %x_ps
  %x2_ok1 = icmp slt i32 %x2_w0, %x_pe
  %x2_ok  = and i1 %x2_ok0, %x2_ok1
  br i1 %x2_ok, label %do_traj_wr2m, label %pb_wr

do_traj_wr2m:
  %x2_w = and i32 %x2_w0, %pos_msk
  %pos2_w0 = mul i32 %y2_w, %iw8
  %pos2_w  = add i32 %pos2_w0, %x2_w
  %x2_sh = ashr i32 %x2_w, %k_shift
  %k2_w  = sub i32 %x1_sh, %x2_sh
  %k2_p1 = add i32 %k2_w, 1
  %mp_r2 = mul i32 %k2_p1, 7
  %mp_rf2 = add i32 %mp_r2, %r2idx
  %mp_o2a = mul i32 %mp_rf2, %tot8
  %mp_o2  = add i32 %mp_o2a, %pos2_w
  %mp_o2_64 = zext i32 %mp_o2 to i64
  %pmp_w2 = getelementptr inbounds i16, ptr %rp_map, i64 %mp_o2_64
  %pmp_w2x = getelementptr inbounds i8, ptr %pmp_w2, i64 1
  %dy_12 = sub i32 %y1, %y2_w
  %dx_12 = sub i32 %x1, %x2_w
  %dy_128 = trunc i32 %dy_12 to i8
  %dx_128 = trunc i32 %dx_12 to i8
  store i8 %dy_128, ptr %pmp_w2, align 1
  store i8 %dx_128, ptr %pmp_w2x, align 1
  br label %pb_wr

pb_wr:
  %r2_neg = icmp slt i32 %r2v, 0
  %nbmy  = sub i32 0, %bmy
  %nbmx  = sub i32 0, %bmx
  %smy   = select i1 %r2_neg, i32 %nbmy, i32 %bmy
  %smx   = select i1 %r2_neg, i32 %nbmx, i32 %bmx
  %bmy16 = trunc i32 %smy to i16
  %bmx16 = trunc i32 %smx to i16
  %pw_y  = getelementptr inbounds i16, ptr %pd1, i64 0
  %pw_x  = getelementptr inbounds i16, ptr %pd1, i64 1
  store i16 %bmy16, ptr %pw_y, align 2
  store i16 %bmx16, ptr %pw_x, align 2
  store i8  %ar2_8, ptr %p_old_d, align 1
  store i8  1,      ptr %p_vld, align 1
  br label %px_e

px_e:
  %pxn = add i32 %px, %sstep
  br label %px_l
py_e:
  %pyn = add i32 %py, %sstep
  br label %py_l
mfmv_nxt:
  %mnn = add i32 %mn, 1
  %mnc = icmp slt i32 %mnn, %n_mfmvs
  br i1 %mnc, label %mfmv_lp, label %ret_now
}

; Exact AV2 add_tmvp for single-ref (dav2d refmvs.c:582-609, 476-502)
define internal void @avm_add_tmvp_sngl(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                        i32 %ref_frame, ptr %stk_r, ptr %stk_c, ptr %stk_w, ptr %p_cnt, ptr %p_pr) {
entry:
  %p_use = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  %use_m = load i32, ptr %p_use, align 4
  %p_rp  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %rp    = load ptr, ptr %p_rp, align 8
  %cnt0  = load i32, ptr %p_cnt, align 4
  %ok0   = icmp ne i32 %use_m, 0
  %ok1   = icmp ne ptr %rp, null
  %ok2   = icmp slt i32 %cnt0, 6
  %ok3   = icmp slt i32 %ref_frame, 7
  %oka   = and i1 %ok0, %ok1
  %okb   = and i1 %oka, %ok2
  %ok    = and i1 %okb, %ok3
  br i1 %ok, label %do_t, label %exit
do_t:
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %iw8   = load i32, ptr %p_iw8, align 4
  %ih8   = load i32, ptr %p_ih8, align 4
  %tot8  = mul i32 %iw8, %ih8
  %p_mta = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 155
  %mta   = load i32, ptr %p_mta, align 4
  %p_tj  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  %traj  = load ptr, ptr %p_tj, align 8
  %tj_a  = icmp ne i32 %mta, 0
  %tj_b  = icmp ne ptr %traj, null
  %use_tj = and i1 %tj_a, %tj_b
  %iw4   = shl i32 %iw8, 1
  %ih4   = shl i32 %ih8, 1
  %rem_w = sub i32 %iw4, %mi_col
  %rem_h = sub i32 %ih4, %mi_row
  %w4    = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %rem_w)
  %h4    = call i32 @llvm.smin.i32(i32 %bh_mi, i32 %rem_h)
  %bw8_0 = lshr i32 %bw_mi, 1
  %bh8_0 = lshr i32 %bh_mi, 1
  %bw8   = call i32 @llvm.smin.i32(i32 %bw8_0, i32 8)
  %bh8   = call i32 @llvm.smin.i32(i32 %bh8_0, i32 8)
  %ge16w = icmp sge i32 %bw_mi, 16
  %ge16h = icmp sge i32 %bh_mi, 16
  %st_h  = select i1 %ge16w, i32 2, i32 1
  %st_v  = select i1 %ge16h, i32 2, i32 1
  %x_off0 = sub i32 %bw8, %st_h
  %x_off  = shl i32 %x_off0, 1
  %y_off0 = sub i32 %bh8, %st_v
  %y_off  = shl i32 %y_off0, 1
  %rf64  = zext i32 %ref_frame to i64
  %p_rd  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %rf64
  %rd0   = load i32, ptr %p_rd, align 4
  %tmvp_abs = call i32 @llvm.abs.i32(i32 %rd0, i1 false)
  %tmvp_le2 = icmp sle i32 %tmvp_abs, 2
  %tmvp_wt  = select i1 %tmvp_le2, i32 2, i32 1
  %rd1   = call i32 @llvm.smax.i32(i32 %rd0, i32 -31)
  %pdiff = call i32 @llvm.smin.i32(i32 %rd1, i32 31)
  %rf_tot = mul i32 %ref_frame, %tot8

  %ok_x1 = icmp ult i32 %x_off, %w4
  %ok_y1 = icmp ult i32 %y_off, %h4
  %ok_1  = and i1 %ok_x1, %ok_y1
  br i1 %ok_1, label %try1, label %chk2

try1:
  %by1_0 = add i32 %mi_row, %y_off
  %bx1_0 = add i32 %mi_col, %x_off
  %by1_8 = lshr i32 %by1_0, 1
  %bx1_8 = lshr i32 %bx1_0, 1
  %i1_0  = mul i32 %by1_8, %iw8
  %i1_v  = add i32 %i1_0, %bx1_8
  br i1 %use_tj, label %try1_tj, label %try1_rp
try1_tj:
  %tj1_i = add i32 %rf_tot, %i1_v
  %tj1_64 = zext i32 %tj1_i to i64
  %ptj1 = getelementptr inbounds i32, ptr %traj, i64 %tj1_64
  %tj1_v = load i32, ptr %ptj1, align 4
  %tj1_ok = icmp ne i32 %tj1_v, -2147483648
  br i1 %tj1_ok, label %try1_tj_ok, label %try1_rp
try1_tj_ok:
  %ptj1_y = getelementptr inbounds i16, ptr %ptj1, i64 0
  %ptj1_x = getelementptr inbounds i16, ptr %ptj1, i64 1
  %tj1_y16 = load i16, ptr %ptj1_y, align 2
  %tj1_x16 = load i16, ptr %ptj1_x, align 2
  %tj1_y = sext i16 %tj1_y16 to i32
  %tj1_x = sext i16 %tj1_x16 to i32
  br label %push1
try1_rp:
  %o1_v  = mul i32 %i1_v, 8
  %o1_64 = zext i32 %o1_v to i64
  %p1    = getelementptr inbounds i8, ptr %rp, i64 %o1_64
  %p1_vl = getelementptr inbounds i8, ptr %p1, i64 5
  %v1    = load i8, ptr %p1_vl, align 1
  %has1  = icmp ne i8 %v1, 0
  br i1 %has1, label %add1, label %chk2
add1:
  %p1_y  = getelementptr inbounds i16, ptr %p1, i64 0
  %p1_x  = getelementptr inbounds i16, ptr %p1, i64 1
  %p1_d  = getelementptr inbounds i8, ptr %p1, i64 4
  %ty1   = load i16, ptr %p1_y, align 2
  %tx1   = load i16, ptr %p1_x, align 2
  %td1   = load i8,  ptr %p1_d, align 1
  %ty1_32 = sext i16 %ty1 to i32
  %tx1_32 = sext i16 %tx1 to i32
  %td1_64 = zext i8 %td1 to i64
  %pdv1  = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %td1_64
  %dv1   = load i32, ptr %pdv1, align 4
  %fr1   = mul i32 %pdiff, %dv1
  %rp1_y = call i32 @avm_mfmv_scale_comp(i32 %ty1_32, i32 %fr1)
  %rp1_x = call i32 @avm_mfmv_scale_comp(i32 %tx1_32, i32 %fr1)
  br label %push1
push1:
  %my1   = phi i32 [ %tj1_y, %try1_tj_ok ], [ %rp1_y, %add1 ]
  %mx1   = phi i32 [ %tj1_x, %try1_tj_ok ], [ %rp1_x, %add1 ]
  %cnt1  = call i32 @avm_add_mv_cand_w(ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %cnt0, i32 6, i32 %my1, i32 %mx1, i32 %tmvp_wt, ptr %p_pr, i32 16)
  store i32 %cnt1, ptr %p_cnt, align 4
  %added1 = icmp sgt i32 %cnt1, %cnt0
  br i1 %added1, label %exit, label %chk2

chk2:
  %gt4w = icmp sgt i32 %bw_mi, 4
  %gt4h = icmp sgt i32 %bh_mi, 4
  %do2  = or i1 %gt4w, %gt4h
  br i1 %do2, label %try2, label %exit
try2:
  %by2_0 = add i32 %mi_row, %bh8
  %bx2_0 = add i32 %mi_col, %bw8
  %by2_8 = lshr i32 %by2_0, 1
  %bx2_8 = lshr i32 %bx2_0, 1
  %ok_2y = icmp slt i32 %by2_8, %ih8
  %ok_2x = icmp slt i32 %bx2_8, %iw8
  %ok_2  = and i1 %ok_2y, %ok_2x
  br i1 %ok_2, label %try2_ld, label %exit
try2_ld:
  %i2_0  = mul i32 %by2_8, %iw8
  %i2_v  = add i32 %i2_0, %bx2_8
  br i1 %use_tj, label %try2_tj, label %try2_rp
try2_tj:
  %tj2_i = add i32 %rf_tot, %i2_v
  %tj2_64 = zext i32 %tj2_i to i64
  %ptj2 = getelementptr inbounds i32, ptr %traj, i64 %tj2_64
  %tj2_v = load i32, ptr %ptj2, align 4
  %tj2_ok = icmp ne i32 %tj2_v, -2147483648
  br i1 %tj2_ok, label %try2_tj_ok, label %try2_rp
try2_tj_ok:
  %ptj2_y = getelementptr inbounds i16, ptr %ptj2, i64 0
  %ptj2_x = getelementptr inbounds i16, ptr %ptj2, i64 1
  %tj2_y16 = load i16, ptr %ptj2_y, align 2
  %tj2_x16 = load i16, ptr %ptj2_x, align 2
  %tj2_y = sext i16 %tj2_y16 to i32
  %tj2_x = sext i16 %tj2_x16 to i32
  br label %push2
try2_rp:
  %o2_v  = mul i32 %i2_v, 8
  %o2_64 = zext i32 %o2_v to i64
  %p2    = getelementptr inbounds i8, ptr %rp, i64 %o2_64
  %p2_vl = getelementptr inbounds i8, ptr %p2, i64 5
  %v2    = load i8, ptr %p2_vl, align 1
  %has2  = icmp ne i8 %v2, 0
  br i1 %has2, label %add2, label %exit
add2:
  %p2_y  = getelementptr inbounds i16, ptr %p2, i64 0
  %p2_x  = getelementptr inbounds i16, ptr %p2, i64 1
  %p2_d  = getelementptr inbounds i8, ptr %p2, i64 4
  %ty2   = load i16, ptr %p2_y, align 2
  %tx2   = load i16, ptr %p2_x, align 2
  %td2   = load i8,  ptr %p2_d, align 1
  %ty2_32 = sext i16 %ty2 to i32
  %tx2_32 = sext i16 %tx2 to i32
  %td2_64 = zext i8 %td2 to i64
  %pdv2  = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %td2_64
  %dv2   = load i32, ptr %pdv2, align 4
  %fr2   = mul i32 %pdiff, %dv2
  %rp2_y = call i32 @avm_mfmv_scale_comp(i32 %ty2_32, i32 %fr2)
  %rp2_x = call i32 @avm_mfmv_scale_comp(i32 %tx2_32, i32 %fr2)
  br label %push2
push2:
  %my2   = phi i32 [ %tj2_y, %try2_tj_ok ], [ %rp2_y, %add2 ]
  %mx2   = phi i32 [ %tj2_x, %try2_tj_ok ], [ %rp2_x, %add2 ]
  %cnt_c = load i32, ptr %p_cnt, align 4
  %cnt2  = call i32 @avm_add_mv_cand_w(ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %cnt_c, i32 6, i32 %my2, i32 %mx2, i32 %tmvp_wt, ptr %p_pr, i32 16)
  store i32 %cnt2, ptr %p_cnt, align 4
  br label %exit
exit:
  ret void
}

; Exact AV2 add_tmvp for joint compound (dav2d refmvs.c:582-609, 476-517)
define internal void @avm_add_tmvp_comp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                        i32 %ref0, i32 %ref1,
                                        ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, ptr %p_cnt, ptr %p_pr) {
entry:
  %p_use = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  %use_m = load i32, ptr %p_use, align 4
  %p_rp  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %rp    = load ptr, ptr %p_rp, align 8
  %cnt0  = load i32, ptr %p_cnt, align 4
  %ok0   = icmp ne i32 %use_m, 0
  %ok1   = icmp ne ptr %rp, null
  %ok2   = icmp slt i32 %cnt0, 6
  %ok3   = icmp ult i32 %ref0, 7
  %ok4   = icmp ult i32 %ref1, 7
  %oka   = and i1 %ok0, %ok1
  %okb   = and i1 %oka, %ok2
  %okc   = and i1 %okb, %ok3
  %ok    = and i1 %okc, %ok4
  br i1 %ok, label %do_t, label %exit
do_t:
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %iw8   = load i32, ptr %p_iw8, align 4
  %ih8   = load i32, ptr %p_ih8, align 4
  %tot8  = mul i32 %iw8, %ih8
  %p_mta = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 155
  %mta   = load i32, ptr %p_mta, align 4
  %p_tj  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  %traj  = load ptr, ptr %p_tj, align 8
  %tj_a  = icmp ne i32 %mta, 0
  %tj_b  = icmp ne ptr %traj, null
  %use_tj = and i1 %tj_a, %tj_b
  %r0_tot = mul i32 %ref0, %tot8
  %r1_tot = mul i32 %ref1, %tot8
  %iw4   = shl i32 %iw8, 1
  %ih4   = shl i32 %ih8, 1
  %rem_w = sub i32 %iw4, %mi_col
  %rem_h = sub i32 %ih4, %mi_row
  %w4    = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %rem_w)
  %h4    = call i32 @llvm.smin.i32(i32 %bh_mi, i32 %rem_h)
  %bw8_0 = lshr i32 %bw_mi, 1
  %bh8_0 = lshr i32 %bh_mi, 1
  %bw8   = call i32 @llvm.smin.i32(i32 %bw8_0, i32 8)
  %bh8   = call i32 @llvm.smin.i32(i32 %bh8_0, i32 8)
  %ge16w = icmp sge i32 %bw_mi, 16
  %ge16h = icmp sge i32 %bh_mi, 16
  %st_h  = select i1 %ge16w, i32 2, i32 1
  %st_v  = select i1 %ge16h, i32 2, i32 1
  %x_off0 = sub i32 %bw8, %st_h
  %x_off  = shl i32 %x_off0, 1
  %y_off0 = sub i32 %bh8, %st_v
  %y_off  = shl i32 %y_off0, 1
  %tm_r0_64 = zext i32 %ref0 to i64
  %tm_r1_64 = zext i32 %ref1 to i64
  %p_rd0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %tm_r0_64
  %p_rd1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %tm_r1_64
  %rd0_0 = load i32, ptr %p_rd0, align 4
  %rd1_0 = load i32, ptr %p_rd1, align 4
  %rd0_1 = call i32 @llvm.smax.i32(i32 %rd0_0, i32 -31)
  %pd0   = call i32 @llvm.smin.i32(i32 %rd0_1, i32 31)
  %rd1_1 = call i32 @llvm.smax.i32(i32 %rd1_0, i32 -31)
  %pd1   = call i32 @llvm.smin.i32(i32 %rd1_1, i32 31)

  %ok_x1 = icmp ult i32 %x_off, %w4
  %ok_y1 = icmp ult i32 %y_off, %h4
  %ok_1  = and i1 %ok_x1, %ok_y1
  br i1 %ok_1, label %try1, label %chk2

try1:
  %by1_0 = add i32 %mi_row, %y_off
  %bx1_0 = add i32 %mi_col, %x_off
  %by1_8 = lshr i32 %by1_0, 1
  %bx1_8 = lshr i32 %bx1_0, 1
  %i1_0  = mul i32 %by1_8, %iw8
  %i1_v  = add i32 %i1_0, %bx1_8
  %o1_v  = mul i32 %i1_v, 8
  %o1_64 = zext i32 %o1_v to i64
  %p1    = getelementptr inbounds i8, ptr %rp, i64 %o1_64
  %p1_vl = getelementptr inbounds i8, ptr %p1, i64 5
  br i1 %use_tj, label %t1_tj0, label %t1_rp0
t1_tj0:
  %tj1_0i = add i32 %r0_tot, %i1_v
  %tj1_064 = zext i32 %tj1_0i to i64
  %ptj1_0 = getelementptr inbounds i32, ptr %traj, i64 %tj1_064
  %tj1_0v = load i32, ptr %ptj1_0, align 4
  %tj1_0ok = icmp ne i32 %tj1_0v, -2147483648
  br i1 %tj1_0ok, label %t1_tj0_ok, label %t1_rp0
t1_tj0_ok:
  %ptj1_0y = getelementptr inbounds i16, ptr %ptj1_0, i64 0
  %ptj1_0x = getelementptr inbounds i16, ptr %ptj1_0, i64 1
  %tj1_0y16 = load i16, ptr %ptj1_0y, align 2
  %tj1_0x16 = load i16, ptr %ptj1_0x, align 2
  %tj1_0y = sext i16 %tj1_0y16 to i32
  %tj1_0x = sext i16 %tj1_0x16 to i32
  br label %t1_r1
t1_rp0:
  %v1_0 = load i8, ptr %p1_vl, align 1
  %has1_0 = icmp ne i8 %v1_0, 0
  br i1 %has1_0, label %t1_rp0_ok, label %chk2
t1_rp0_ok:
  %p1_0y = getelementptr inbounds i16, ptr %p1, i64 0
  %p1_0x = getelementptr inbounds i16, ptr %p1, i64 1
  %p1_0d = getelementptr inbounds i8, ptr %p1, i64 4
  %ty1_0 = load i16, ptr %p1_0y, align 2
  %tx1_0 = load i16, ptr %p1_0x, align 2
  %td1_0 = load i8, ptr %p1_0d, align 1
  %ty1_032 = sext i16 %ty1_0 to i32
  %tx1_032 = sext i16 %tx1_0 to i32
  %td1_064 = zext i8 %td1_0 to i64
  %pdv1_0 = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %td1_064
  %dv1_0 = load i32, ptr %pdv1_0, align 4
  %fr1_0 = mul i32 %pd0, %dv1_0
  %rp1_0y = call i32 @avm_mfmv_scale_comp(i32 %ty1_032, i32 %fr1_0)
  %rp1_0x = call i32 @avm_mfmv_scale_comp(i32 %tx1_032, i32 %fr1_0)
  br label %t1_r1

t1_r1:
  %my1_0 = phi i32 [ %tj1_0y, %t1_tj0_ok ], [ %rp1_0y, %t1_rp0_ok ]
  %mx1_0 = phi i32 [ %tj1_0x, %t1_tj0_ok ], [ %rp1_0x, %t1_rp0_ok ]
  br i1 %use_tj, label %t1_tj1, label %t1_rp1
t1_tj1:
  %tj1_1i = add i32 %r1_tot, %i1_v
  %tj1_164 = zext i32 %tj1_1i to i64
  %ptj1_1 = getelementptr inbounds i32, ptr %traj, i64 %tj1_164
  %tj1_1v = load i32, ptr %ptj1_1, align 4
  %tj1_1ok = icmp ne i32 %tj1_1v, -2147483648
  br i1 %tj1_1ok, label %t1_tj1_ok, label %t1_rp1
t1_tj1_ok:
  %ptj1_1y = getelementptr inbounds i16, ptr %ptj1_1, i64 0
  %ptj1_1x = getelementptr inbounds i16, ptr %ptj1_1, i64 1
  %tj1_1y16 = load i16, ptr %ptj1_1y, align 2
  %tj1_1x16 = load i16, ptr %ptj1_1x, align 2
  %tj1_1y = sext i16 %tj1_1y16 to i32
  %tj1_1x = sext i16 %tj1_1x16 to i32
  br label %push1
t1_rp1:
  %v1_1 = load i8, ptr %p1_vl, align 1
  %has1_1 = icmp ne i8 %v1_1, 0
  br i1 %has1_1, label %t1_rp1_ok, label %chk2
t1_rp1_ok:
  %p1_1y = getelementptr inbounds i16, ptr %p1, i64 0
  %p1_1x = getelementptr inbounds i16, ptr %p1, i64 1
  %p1_1d = getelementptr inbounds i8, ptr %p1, i64 4
  %ty1_1 = load i16, ptr %p1_1y, align 2
  %tx1_1 = load i16, ptr %p1_1x, align 2
  %td1_1 = load i8, ptr %p1_1d, align 1
  %ty1_132 = sext i16 %ty1_1 to i32
  %tx1_132 = sext i16 %tx1_1 to i32
  %td1_164 = zext i8 %td1_1 to i64
  %pdv1_1 = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %td1_164
  %dv1_1 = load i32, ptr %pdv1_1, align 4
  %fr1_1 = mul i32 %pd1, %dv1_1
  %rp1_1y = call i32 @avm_mfmv_scale_comp(i32 %ty1_132, i32 %fr1_1)
  %rp1_1x = call i32 @avm_mfmv_scale_comp(i32 %tx1_132, i32 %fr1_1)
  br label %push1
push1:
  %my1_1 = phi i32 [ %tj1_1y, %t1_tj1_ok ], [ %rp1_1y, %t1_rp1_ok ]
  %mx1_1 = phi i32 [ %tj1_1x, %t1_tj1_ok ], [ %rp1_1x, %t1_rp1_ok ]
  %cnt1  = call i32 @avm_add_comp_mv_cand_w(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 %cnt0, i32 6, i32 %my1_0, i32 %mx1_0, i32 %my1_1, i32 %mx1_1, i32 1, ptr %p_pr, i32 16, ptr null, i32 8)
  store i32 %cnt1, ptr %p_cnt, align 4
  %added1 = icmp sgt i32 %cnt1, %cnt0
  br i1 %added1, label %exit, label %chk2

chk2:
  %gt4w = icmp sgt i32 %bw_mi, 4
  %gt4h = icmp sgt i32 %bh_mi, 4
  %do2  = or i1 %gt4w, %gt4h
  br i1 %do2, label %try2, label %exit
try2:
  %by2_0 = add i32 %mi_row, %bh8
  %bx2_0 = add i32 %mi_col, %bw8
  %by2_8 = lshr i32 %by2_0, 1
  %bx2_8 = lshr i32 %bx2_0, 1
  %ok_2y = icmp slt i32 %by2_8, %ih8
  %ok_2x = icmp slt i32 %bx2_8, %iw8
  %ok_2  = and i1 %ok_2y, %ok_2x
  br i1 %ok_2, label %try2_ld, label %exit
try2_ld:
  %i2_0  = mul i32 %by2_8, %iw8
  %i2_v  = add i32 %i2_0, %bx2_8
  %o2_v  = mul i32 %i2_v, 8
  %o2_64 = zext i32 %o2_v to i64
  %p2    = getelementptr inbounds i8, ptr %rp, i64 %o2_64
  %p2_vl = getelementptr inbounds i8, ptr %p2, i64 5
  br i1 %use_tj, label %t2_tj0, label %t2_rp0
t2_tj0:
  %tj2_0i = add i32 %r0_tot, %i2_v
  %tj2_064 = zext i32 %tj2_0i to i64
  %ptj2_0 = getelementptr inbounds i32, ptr %traj, i64 %tj2_064
  %tj2_0v = load i32, ptr %ptj2_0, align 4
  %tj2_0ok = icmp ne i32 %tj2_0v, -2147483648
  br i1 %tj2_0ok, label %t2_tj0_ok, label %t2_rp0
t2_tj0_ok:
  %ptj2_0y = getelementptr inbounds i16, ptr %ptj2_0, i64 0
  %ptj2_0x = getelementptr inbounds i16, ptr %ptj2_0, i64 1
  %tj2_0y16 = load i16, ptr %ptj2_0y, align 2
  %tj2_0x16 = load i16, ptr %ptj2_0x, align 2
  %tj2_0y = sext i16 %tj2_0y16 to i32
  %tj2_0x = sext i16 %tj2_0x16 to i32
  br label %t2_r1
t2_rp0:
  %v2_0 = load i8, ptr %p2_vl, align 1
  %has2_0 = icmp ne i8 %v2_0, 0
  br i1 %has2_0, label %t2_rp0_ok, label %exit
t2_rp0_ok:
  %p2_0y = getelementptr inbounds i16, ptr %p2, i64 0
  %p2_0x = getelementptr inbounds i16, ptr %p2, i64 1
  %p2_0d = getelementptr inbounds i8, ptr %p2, i64 4
  %ty2_0 = load i16, ptr %p2_0y, align 2
  %tx2_0 = load i16, ptr %p2_0x, align 2
  %td2_0 = load i8, ptr %p2_0d, align 1
  %ty2_032 = sext i16 %ty2_0 to i32
  %tx2_032 = sext i16 %tx2_0 to i32
  %td2_064 = zext i8 %td2_0 to i64
  %pdv2_0 = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %td2_064
  %dv2_0 = load i32, ptr %pdv2_0, align 4
  %fr2_0 = mul i32 %pd0, %dv2_0
  %rp2_0y = call i32 @avm_mfmv_scale_comp(i32 %ty2_032, i32 %fr2_0)
  %rp2_0x = call i32 @avm_mfmv_scale_comp(i32 %tx2_032, i32 %fr2_0)
  br label %t2_r1

t2_r1:
  %my2_0 = phi i32 [ %tj2_0y, %t2_tj0_ok ], [ %rp2_0y, %t2_rp0_ok ]
  %mx2_0 = phi i32 [ %tj2_0x, %t2_tj0_ok ], [ %rp2_0x, %t2_rp0_ok ]
  br i1 %use_tj, label %t2_tj1, label %t2_rp1
t2_tj1:
  %tj2_1i = add i32 %r1_tot, %i2_v
  %tj2_164 = zext i32 %tj2_1i to i64
  %ptj2_1 = getelementptr inbounds i32, ptr %traj, i64 %tj2_164
  %tj2_1v = load i32, ptr %ptj2_1, align 4
  %tj2_1ok = icmp ne i32 %tj2_1v, -2147483648
  br i1 %tj2_1ok, label %t2_tj1_ok, label %t2_rp1
t2_tj1_ok:
  %ptj2_1y = getelementptr inbounds i16, ptr %ptj2_1, i64 0
  %ptj2_1x = getelementptr inbounds i16, ptr %ptj2_1, i64 1
  %tj2_1y16 = load i16, ptr %ptj2_1y, align 2
  %tj2_1x16 = load i16, ptr %ptj2_1x, align 2
  %tj2_1y = sext i16 %tj2_1y16 to i32
  %tj2_1x = sext i16 %tj2_1x16 to i32
  br label %push2
t2_rp1:
  %v2_1 = load i8, ptr %p2_vl, align 1
  %has2_1 = icmp ne i8 %v2_1, 0
  br i1 %has2_1, label %t2_rp1_ok, label %exit
t2_rp1_ok:
  %p2_1y = getelementptr inbounds i16, ptr %p2, i64 0
  %p2_1x = getelementptr inbounds i16, ptr %p2, i64 1
  %p2_1d = getelementptr inbounds i8, ptr %p2, i64 4
  %ty2_1 = load i16, ptr %p2_1y, align 2
  %tx2_1 = load i16, ptr %p2_1x, align 2
  %td2_1 = load i8, ptr %p2_1d, align 1
  %ty2_132 = sext i16 %ty2_1 to i32
  %tx2_132 = sext i16 %tx2_1 to i32
  %td2_164 = zext i8 %td2_1 to i64
  %pdv2_1 = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %td2_164
  %dv2_1 = load i32, ptr %pdv2_1, align 4
  %fr2_1 = mul i32 %pd1, %dv2_1
  %rp2_1y = call i32 @avm_mfmv_scale_comp(i32 %ty2_132, i32 %fr2_1)
  %rp2_1x = call i32 @avm_mfmv_scale_comp(i32 %tx2_132, i32 %fr2_1)
  br label %push2
push2:
  %my2_1 = phi i32 [ %tj2_1y, %t2_tj1_ok ], [ %rp2_1y, %t2_rp1_ok ]
  %mx2_1 = phi i32 [ %tj2_1x, %t2_tj1_ok ], [ %rp2_1x, %t2_rp1_ok ]
  %cnt_c = load i32, ptr %p_cnt, align 4
  %cnt2  = call i32 @avm_add_comp_mv_cand_w(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 %cnt_c, i32 6, i32 %my2_0, i32 %mx2_0, i32 %my2_1, i32 %mx2_1, i32 1, ptr %p_pr, i32 16, ptr null, i32 8)
  store i32 %cnt2, ptr %p_cnt, align 4
  br label %exit
exit:
  ret void
}

; Flush pending MT jobs if a worker pool is attached
define internal void @avm_mt_try_flush(ptr %ictx) {
entry:
  %p_mt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %pool = load ptr, ptr %p_mt, align 8
  %has = icmp ne ptr %pool, null
  br i1 %has, label %do_fl, label %done
do_fl:
  %p_fn = getelementptr inbounds ptr, ptr %pool, i64 1
  %fn = load ptr, ptr %p_fn, align 8
  call void %fn(ptr %pool)
  br label %done
done:
  ret void
}

; Reset all inter CDFs to AVM v15.0.0 defaults
define void @avm_inter_reset_cdfs(ptr %ictx) {
entry:
  %f0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f0, ptr align 2 @avm_cdf_intra_inter, i64 48, i1 false)
  %f1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 1
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f1, ptr align 2 @avm_cdf_skip_txfm, i64 72, i1 false)
  %f2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 2
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f2, ptr align 2 @avm_cdf_single_ref, i64 216, i1 false)
  %f3 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f3, ptr align 2 @avm_cdf_inter_single_mode, i64 70, i1 false)
  %f4 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f4, ptr align 2 @avm_cdf_drl, i64 180, i1 false)
  %f5 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 5
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f5, ptr align 2 @avm_cdf_switchable_interp, i64 224, i1 false)
  %f6 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 6
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f6, ptr align 2 @avm_cdf_nmvc, i64 724, i1 false)
  %f41 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f41, ptr align 2 @avm_cdf_inter_ext_tx_dct_idtx, i64 144, i1 false)
  %f41_l32 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 72
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f41_l32, ptr align 2 @avm_cdf_txtp_long32_dct1, i64 12, i1 false)
  %f41_s1d = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 78
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f41_s1d, ptr align 2 @avm_cdf_txtp_inter_short1d, i64 144, i1 false)
  %f41_all = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 150
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f41_all, ptr align 2 @avm_cdf_txtp_inter_all, i64 372, i1 false)
  %f52 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f52, ptr align 2 @avm_cdf_comp, i64 60, i1 false)
  %f53 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 53
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f53, ptr align 2 @avm_cdf_comp_mode_joint, i64 24, i1 false)
  %f54 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 54
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f54, ptr align 2 @avm_cdf_comp_mode, i64 90, i1 false)
  %f56 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 56
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f56, ptr align 2 @avm_cdf_comp0_ref_0, i64 36, i1 false)
  %f57 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 57
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f57, ptr align 2 @avm_cdf_comp1_ref_1, i64 72, i1 false)
  %f68 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 68
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f68, ptr align 2 @avm_cdf_skip_mode, i64 36, i1 false)
  %f69 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 69
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f69, ptr align 2 @avm_cdf_skip_mode_drl, i64 36, i1 false)
  %f75 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 75
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f75, ptr align 2 @avm_cdf_cwp_idx, i64 48, i1 false)
  %f77 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 77
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f77, ptr align 2 @avm_cdf_jmvd_scale_mode, i64 18, i1 false)
  %f79 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f79, ptr align 2 @avm_cdf_refine_mv, i64 84, i1 false)
  %f83 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f83, ptr align 2 @avm_cdf_interintra, i64 48, i1 false)
  %f84 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 84
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f84, ptr align 2 @avm_cdf_interintra_mode, i64 64, i1 false)
  %f85 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 85
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f85, ptr align 2 @avm_cdf_interintra_wedge, i64 12, i1 false)
  %f87 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 87
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f87, ptr align 2 @avm_cdf_comp_type_masked, i64 144, i1 false)
  %f88 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 88
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f88, ptr align 2 @avm_cdf_comp_type_weighted, i64 12, i1 false)
  %f95 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 95
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f95, ptr align 2 @avm_cdf_wedge_quad, i64 16, i1 false)
  %f96 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 96
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f96, ptr align 2 @avm_cdf_wedge_angle, i64 72, i1 false)
  %f97 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 97
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f97, ptr align 2 @avm_cdf_wedge_dist, i64 16, i1 false)
  %f98 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 98
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f98, ptr align 2 @avm_cdf_wedge_dist2, i64 14, i1 false)
  %f111 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f111, ptr align 2 @avm_cdf_wiener_ns_all, i64 52, i1 false)
  %f114 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 114
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f114, ptr align 2 @avm_cdf_rst_sw_pc, i64 36, i1 false)
  %f115 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 115
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f115, ptr align 2 @avm_cdf_region_type, i64 48, i1 false)
  %f117 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f117, ptr align 2 @avm_cdf_warp_mvp, i64 324, i1 false)
  %f120 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f120, ptr align 2 @avm_cdf_warp_delta_bawp, i64 480, i1 false)
  %f122 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f122, ptr align 2 @avm_cdf_amvd_sngl, i64 100, i1 false)
  %f124 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 124
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f124, ptr align 2 @avm_cdf_comp_mode_sameref, i64 80, i1 false)
  %f126 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 126
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f126, ptr align 2 @avm_cdf_amvd_comp, i64 340, i1 false)
  %f146_0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f146_0, ptr align 2 @avm_cdf_tip, i64 36, i1 false)
  %f146_1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 18
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f146_1, ptr align 2 @avm_cdf_tip_mode, i64 12, i1 false)
  %f146_2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 24
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f146_2, ptr align 2 @avm_cdf_tip_drl, i64 36, i1 false)
  %f149_0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f149_0, ptr align 2 @avm_cdf_comp0_ref_full, i64 72, i1 false)
  %f149_1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 36
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f149_1, ptr align 2 @avm_cdf_comp1_ref_full, i64 432, i1 false)
  %f151 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 151, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f151, ptr align 2 @avm_cdf_opfl, i64 24, i1 false)
  %f161 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 161, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f161, ptr align 2 @avm_cdf_intrabc_ext, i64 60, i1 false)
  %f162 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 162, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %f162, ptr align 2 @avm_cdf_nmvc, i64 724, i1 false)
  ret void
}

define internal void @avm_reset_nmvc_counts(ptr %nm) {
entry:
  call void @avm_v15_reset_cdf_arr(ptr %nm, i32 1, i32 2)
  %nm_l0 = getelementptr inbounds i16, ptr %nm, i64 11
  call void @avm_v15_reset_cdf_arr(ptr %nm_l0, i32 1, i32 0)
  %nm_l1 = getelementptr inbounds i16, ptr %nm, i64 24
  call void @avm_v15_reset_cdf_arr(ptr %nm_l1, i32 1, i32 0)
  %nm_l2 = getelementptr inbounds i16, ptr %nm, i64 36
  call void @avm_v15_reset_cdf_arr(ptr %nm_l2, i32 1, i32 0)
  %nm_l3 = getelementptr inbounds i16, ptr %nm, i64 49
  call void @avm_v15_reset_cdf_arr(ptr %nm_l3, i32 1, i32 0)
  %nm_l4 = getelementptr inbounds i16, ptr %nm, i64 61
  call void @avm_v15_reset_cdf_arr(ptr %nm_l4, i32 1, i32 0)
  %nm_l5 = getelementptr inbounds i16, ptr %nm, i64 74
  call void @avm_v15_reset_cdf_arr(ptr %nm_l5, i32 1, i32 0)
  %nm_l6 = getelementptr inbounds i16, ptr %nm, i64 86
  call void @avm_v15_reset_cdf_arr(ptr %nm_l6, i32 1, i32 0)
  %nm_u0 = getelementptr inbounds i16, ptr %nm, i64 96
  call void @avm_v15_reset_cdf_arr(ptr %nm_u0, i32 1, i32 0)
  %nm_u1 = getelementptr inbounds i16, ptr %nm, i64 108
  call void @avm_v15_reset_cdf_arr(ptr %nm_u1, i32 1, i32 0)
  %nm_u2 = getelementptr inbounds i16, ptr %nm, i64 121
  call void @avm_v15_reset_cdf_arr(ptr %nm_u2, i32 1, i32 0)
  %nm_u3 = getelementptr inbounds i16, ptr %nm, i64 133
  call void @avm_v15_reset_cdf_arr(ptr %nm_u3, i32 1, i32 0)
  %nm_u4 = getelementptr inbounds i16, ptr %nm, i64 146
  call void @avm_v15_reset_cdf_arr(ptr %nm_u4, i32 1, i32 0)
  %nm_u5 = getelementptr inbounds i16, ptr %nm, i64 158
  call void @avm_v15_reset_cdf_arr(ptr %nm_u5, i32 1, i32 0)
  %nm_u6 = getelementptr inbounds i16, ptr %nm, i64 170
  call void @avm_v15_reset_cdf_arr(ptr %nm_u6, i32 1, i32 0)
  %nm174 = getelementptr inbounds i16, ptr %nm, i64 174
  call void @avm_v15_reset_cdf_arr(ptr %nm174, i32 26, i32 2)
  ret void
}

; Reset all inter CDF symbol counters to 0 (av2_reset_cdf_symbol_counters)
define void @avm_inter_reset_cdf_counts(ptr %ictx) {
entry:
  %f0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 0, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f0, i32 4, i32 2)
  %f1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 1, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f1, i32 6, i32 2)
  %f2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 2, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f2, i32 18, i32 2)
  %f3 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f3, i32 5, i32 3)
  %f4 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f4, i32 15, i32 2)
  %f5 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 5, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f5, i32 16, i32 3)
  %nm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 6, i64 0
  call void @avm_reset_nmvc_counts(ptr %nm)
  %f41 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f41, i32 12, i32 2)
  %f41_r1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 72
  call void @avm_v15_reset_cdf_arr(ptr %f41_r1, i32 1, i32 2)
  %f41_r2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 78
  call void @avm_v15_reset_cdf_arr(ptr %f41_r2, i32 9, i32 4)
  %f41_r3 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 150
  call void @avm_v15_reset_cdf_arr(ptr %f41_r3, i32 9, i32 2)
  %f41_r4 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 204
  call void @avm_v15_reset_cdf_arr(ptr %f41_r4, i32 9, i32 8)
  %f41_r5 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 312
  call void @avm_v15_reset_cdf_arr(ptr %f41_r5, i32 3, i32 4)
  %f111_0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f111_0, i32 2, i32 2)
  %f111_1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111, i64 12
  call void @avm_v15_reset_cdf_arr(ptr %f111_1, i32 1, i32 2)
  %f111_2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111, i64 18
  call void @avm_v15_reset_cdf_arr(ptr %f111_2, i32 1, i32 4)
  %f114_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 114, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f114_r, i32 3, i32 2)
  %f115_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 115, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f115_r, i32 4, i32 2)
  %f117_r0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f117_r0, i32 20, i32 2)
  %f117_r1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 120
  call void @avm_v15_reset_cdf_arr(ptr %f117_r1, i32 6, i32 3)
  %f120_r0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f120_r0, i32 22, i32 2)
  %f120_r1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 132
  call void @avm_v15_reset_cdf_arr(ptr %f120_r1, i32 4, i32 8)
  %f120_r2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 180
  call void @avm_v15_reset_cdf_arr(ptr %f120_r2, i32 10, i32 2)
  %f122_r0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f122_r0, i32 3, i32 2)
  %f122_r1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122, i64 18
  call void @avm_v15_reset_cdf_arr(ptr %f122_r1, i32 1, i32 4)
  %f122_r2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122, i64 26
  call void @avm_v15_reset_cdf_arr(ptr %f122_r2, i32 2, i32 8)
  %f124_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 124, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f124_r, i32 5, i32 4)
  %f126_r0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 126, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f126_r0, i32 27, i32 2)
  %f126_r1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 126, i64 162
  call void @avm_v15_reset_cdf_arr(ptr %f126_r1, i32 1, i32 3)
  %f52 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f52, i32 5, i32 2)
  %f53 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 53, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f53, i32 2, i32 2)
  %f54 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 54, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f54, i32 5, i32 5)
  %f56 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 56, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f56, i32 3, i32 2)
  %f57 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 57, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f57, i32 6, i32 2)
  %f68 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 68, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f68, i32 3, i32 2)
  %f69 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 69, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f69, i32 3, i32 2)
  %f75 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 75, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f75, i32 4, i32 2)
  %f77 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 77, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f77, i32 1, i32 5)
  %f79 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f79, i32 7, i32 2)
  %f83 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f83, i32 4, i32 2)
  %f84 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 84, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f84, i32 4, i32 4)
  %f85 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 85, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f85, i32 1, i32 2)
  %f87 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 87, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f87, i32 12, i32 2)
  %f88 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 88, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f88, i32 1, i32 2)
  %f95 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 95, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f95, i32 1, i32 4)
  %f96 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 96, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f96, i32 4, i32 5)
  %f97 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 97, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f97, i32 1, i32 4)
  %f98 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 98, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f98, i32 1, i32 3)
  %f146_c0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f146_c0, i32 3, i32 2)
  %f146_c1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 18
  call void @avm_v15_reset_cdf_arr(ptr %f146_c1, i32 1, i32 2)
  %f146_c2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 24
  call void @avm_v15_reset_cdf_arr(ptr %f146_c2, i32 3, i32 2)
  %f149_c0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f149_c0, i32 6, i32 2)
  %f149_c1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 36
  call void @avm_v15_reset_cdf_arr(ptr %f149_c1, i32 36, i32 2)
  %f151_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 151, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f151_c, i32 2, i32 2)
  %f161_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 161, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %f161_c, i32 5, i32 2)
  %f162_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 162, i64 0
  call void @avm_reset_nmvc_counts(ptr %f162_c)
  ret void
}

; Exact AV2 comp_type_masked context (dav2d/src/decode.c:3058-3066, returns 0..11)
define i32 @avm_calc_comp_type_ctx(ptr %ictx, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %ref0, i32 %ref1) {
entry:
  %p_nr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nr   = load i32, ptr %p_nr, align 4
  br label %ffr_lp
ffr_lp:
  %i     = phi i32 [ 0, %entry ], [ %in, %ffr_nxt ]
  %ffr   = phi i32 [ -2, %entry ], [ %ffr_n, %ffr_nxt ]
  %mind  = phi i32 [ 0, %entry ], [ %mind_n, %ffr_nxt ]
  %done  = icmp sge i32 %i, %nr
  br i1 %done, label %ffr_done, label %ffr_bd
ffr_bd:
  %i64   = zext i32 %i to i64
  %p_rd  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %i64
  %d     = load i32, ptr %p_rd, align 4
  %is_f  = icmp slt i32 %d, 0
  %no_f  = icmp slt i32 %ffr, 0
  %lt_m  = icmp slt i32 %d, %mind
  %ok_m  = or i1 %no_f, %lt_m
  %take  = and i1 %is_f, %ok_m
  %ffr_n = select i1 %take, i32 %i, i32 %ffr
  %mind_n = select i1 %take, i32 %d, i32 %mind
  br label %ffr_nxt
ffr_nxt:
  %in = add nuw nsw i32 %i, 1
  br label %ffr_lp
ffr_done:
  ; cctx0
  %n0_cp  = and i32 %n0_fl, 1024
  %n0_ic  = icmp ne i32 %n0_cp, 0
  %n0_mc  = and i32 %n0_fl, 32768
  %n0_im  = icmp ne i32 %n0_mc, 0
  %n0_c1  = zext i1 %n0_im to i32
  %n0_ii  = and i32 %n0_fl, 1
  %n0_iib = icmp ne i32 %n0_ii, 0
  %n0_r0a = lshr i32 %n0_fl, 2
  %n0_r0  = and i32 %n0_r0a, 15
  %n0_mf0 = icmp eq i32 %n0_r0, %ffr
  %n0_mf  = and i1 %n0_iib, %n0_mf0
  %n0_s2  = select i1 %n0_mf, i32 2, i32 0
  %n0_v0  = select i1 %n0_ic, i32 %n0_c1, i32 %n0_s2
  %cctx0  = select i1 %has_n0, i32 %n0_v0, i32 0
  ; cctx1
  %n1_cp  = and i32 %n1_fl, 1024
  %n1_ic  = icmp ne i32 %n1_cp, 0
  %n1_mc  = and i32 %n1_fl, 32768
  %n1_im  = icmp ne i32 %n1_mc, 0
  %n1_c1  = zext i1 %n1_im to i32
  %n1_ii  = and i32 %n1_fl, 1
  %n1_iib = icmp ne i32 %n1_ii, 0
  %n1_r0a = lshr i32 %n1_fl, 2
  %n1_r0  = and i32 %n1_r0a, 15
  %n1_mf0 = icmp eq i32 %n1_r0, %ffr
  %n1_mf  = and i1 %n1_iib, %n1_mf0
  %n1_s2  = select i1 %n1_mf, i32 2, i32 0
  %n1_v0  = select i1 %n1_ic, i32 %n1_c1, i32 %n1_s2
  %cctx1  = select i1 %has_n1, i32 %n1_v0, i32 0
  %b0     = icmp ne i32 %cctx0, 0
  %b1     = icmp ne i32 %cctx1, 0
  %both   = and i1 %b0, %b1
  %both_i = zext i1 %both to i32
  %c_s0   = add i32 %cctx0, %cctx1
  %c_s1   = add i32 %c_s0, %both_i
  %ct_r0_64 = zext i32 %ref0 to i64
  %ct_r1_64 = zext i32 %ref1 to i64
  %p_rd0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %ct_r0_64
  %p_rd1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %ct_r1_64
  %rd0    = load i32, ptr %p_rd0, align 4
  %rd1    = load i32, ptr %p_rd1, align 4
  %ard0   = call i32 @llvm.abs.i32(i32 %rd0, i1 false)
  %ard1   = call i32 @llvm.abs.i32(i32 %rd1, i1 false)
  %eq_d   = icmp eq i32 %ard0, %ard1
  %d_add  = select i1 %eq_d, i32 6, i32 0
  %ctx    = add i32 %c_s1, %d_add
  ret i32 %ctx
}

; Blend two i16 CDF arrays: dst[i] = (dst[i] * 7 + sec[i] + 4) >> 3 (AV2 avg_primary_secondary_references)
define internal void @avm_blend_cdf_7_1(ptr %dst, ptr %sec, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i_n, %loop ]
  %i64 = zext i32 %i to i64
  %pd = getelementptr inbounds i16, ptr %dst, i64 %i64
  %ps = getelementptr inbounds i16, ptr %sec, i64 %i64
  %d16 = load i16, ptr %pd, align 2
  %s16 = load i16, ptr %ps, align 2
  %d = zext i16 %d16 to i32
  %s = zext i16 %s16 to i32
  %d7 = mul i32 %d, 7
  %sum = add i32 %d7, %s
  %rnd = add i32 %sum, 4
  %res = lshr i32 %rnd, 3
  %r16 = trunc i32 %res to i16
  store i16 %r16, ptr %pd, align 2
  %i_n = add i32 %i, 1
  %done = icmp sge i32 %i_n, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Derive primary & secondary ref frame (choose_primary_secondary_ref_frame, pred_common.c:482-535)
; Returns primary | (secondary << 8) (each 0..6, or 7 = PRIMARY_REF_NONE)
define internal i32 @avm_choose_primary_ref(ptr %ictx) {
entry:
  %p_nt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %ntot = load i32, ptr %p_nt, align 4
  %p_cq = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 37
  %cur_q = load i32, ptr %p_cq, align 4
  %p_ohb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %oh_bits = load i32, ptr %p_ohb, align 4
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i_n, %next ]
  %p_i = phi i32 [ 7, %entry ], [ %p_i_n, %next ]
  %p_qd = phi i32 [ 2147483647, %entry ], [ %p_qd_n, %next ]
  %p_td = phi i32 [ 2147483647, %entry ], [ %p_td_n, %next ]
  %p_oh = phi i32 [ -1, %entry ], [ %p_oh_n, %next ]
  %s_i = phi i32 [ 7, %entry ], [ %s_i_n, %next ]
  %s_qd = phi i32 [ 2147483647, %entry ], [ %s_qd_n, %next ]
  %s_td = phi i32 [ 2147483647, %entry ], [ %s_td_n, %next ]
  %s_oh = phi i32 [ -1, %entry ], [ %s_oh_n, %next ]
  %done = icmp sge i32 %i, %ntot
  br i1 %done, label %exit, label %body
body:
  %i64 = zext i32 %i to i64
  %p_sl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %i64
  %sl = load i32, ptr %p_sl, align 4
  %sl64 = zext i32 %sl to i64
  %p_ft = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 38, i64 %sl64
  %ft = load i32, ptr %p_ft, align 4
  %is_inter = icmp eq i32 %ft, 1
  br i1 %is_inter, label %chk_q, label %skip
chk_q:
  %p_rq = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %sl64
  %rq = load i32, ptr %p_rq, align 4
  %p_roh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %sl64
  %ref_oh = load i32, ptr %p_roh, align 4
  %dq0 = sub i32 %rq, %cur_q
  %qd = call i32 @llvm.abs.i32(i32 %dq0, i1 false)
  %p_rd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %i64
  %rd = load i32, ptr %p_rd, align 4
  %td = call i32 @llvm.abs.i32(i32 %rd, i1 false)
  ; Check primary
  %lt_pq = icmp slt i32 %qd, %p_qd
  %eq_pq = icmp eq i32 %qd, %p_qd
  %lt_pt = icmp slt i32 %td, %p_td
  %eq_pt = icmp eq i32 %td, %p_td
  %pd_p  = call i32 @avm_rel_dist(i32 %ref_oh, i32 %p_oh, i32 %oh_bits)
  %gt_pp = icmp sgt i32 %pd_p, 0
  %t2_p  = and i1 %eq_pt, %gt_pp
  %t_p   = or i1 %lt_pt, %t2_p
  %tie_p = and i1 %eq_pq, %t_p
  %bet_p = or i1 %lt_pq, %tie_p
  br i1 %bet_p, label %upd_p, label %chk_s
upd_p:
  br label %next
chk_s:
  %lt_sq = icmp slt i32 %qd, %s_qd
  %eq_sq = icmp eq i32 %qd, %s_qd
  %lt_st = icmp slt i32 %td, %s_td
  %eq_st = icmp eq i32 %td, %s_td
  %pd_s  = call i32 @avm_rel_dist(i32 %ref_oh, i32 %s_oh, i32 %oh_bits)
  %gt_ps = icmp sgt i32 %pd_s, 0
  %t2_s  = and i1 %eq_st, %gt_ps
  %t_s   = or i1 %lt_st, %t2_s
  %tie_s = and i1 %eq_sq, %t_s
  %bet_s = or i1 %lt_sq, %tie_s
  %si_c = select i1 %bet_s, i32 %i, i32 %s_i
  %sq_c = select i1 %bet_s, i32 %qd, i32 %s_qd
  %st_c = select i1 %bet_s, i32 %td, i32 %s_td
  %so_c = select i1 %bet_s, i32 %ref_oh, i32 %s_oh
  br label %next
skip:
  br label %next
next:
  %p_i_n = phi i32 [ %i, %upd_p ], [ %p_i, %chk_s ], [ %p_i, %skip ]
  %p_qd_n = phi i32 [ %qd, %upd_p ], [ %p_qd, %chk_s ], [ %p_qd, %skip ]
  %p_td_n = phi i32 [ %td, %upd_p ], [ %p_td, %chk_s ], [ %p_td, %skip ]
  %p_oh_n = phi i32 [ %ref_oh, %upd_p ], [ %p_oh, %chk_s ], [ %p_oh, %skip ]
  %s_i_n = phi i32 [ %p_i, %upd_p ], [ %si_c, %chk_s ], [ %s_i, %skip ]
  %s_qd_n = phi i32 [ %p_qd, %upd_p ], [ %sq_c, %chk_s ], [ %s_qd, %skip ]
  %s_td_n = phi i32 [ %p_td, %upd_p ], [ %st_c, %chk_s ], [ %s_td, %skip ]
  %s_oh_n = phi i32 [ %p_oh, %upd_p ], [ %so_c, %chk_s ], [ %s_oh, %skip ]
  %i_n = add i32 %i, 1
  br label %loop
exit:
  %s_sh = shl i32 %s_i, 8
  %ret = or i32 %p_i, %s_sh
  ret i32 %ret
}

; Modular signed relative distance (get_relative_dist)
define internal i32 @avm_rel_dist(i32 %a, i32 %b, i32 %oh_bits) {
entry:
  %z = icmp sle i32 %oh_bits, 0
  br i1 %z, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %diff = sub i32 %a, %b
  %sh = sub i32 %oh_bits, 1
  %m = shl i32 1, %sh
  %mm1 = sub i32 %m, 1
  %lo = and i32 %diff, %mm1
  %hi = and i32 %diff, %m
  %res = sub i32 %lo, %hi
  ret i32 %res
}

; Exact AVM v15.0.0 implicit reference ranking (av2_get_ref_frames, pred_common.c:271-440)
; Populate explicit reference map directly from packed fh[33] = n_ref | (s0<<4) | (s1<<7) | ...
define void @avm_set_explicit_refs(ptr %ictx, i32 %ex_pack) {
entry:
  %n_ref = and i32 %ex_pack, 15
  %p_nr  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  store i32 %n_ref, ptr %p_nr, align 4
  %p_oh  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %p_ohb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %cur_oh = load i32, ptr %p_oh, align 4
  %ohb    = load i32, ptr %p_ohb, align 4
  br label %lp
lp:
  %i = phi i32 [ 0, %entry ], [ %in, %bd ]
  %dn = icmp sge i32 %i, %n_ref
  br i1 %dn, label %done, label %bd
bd:
  %i3  = mul i32 %i, 3
  %sh  = add i32 %i3, 4
  %s0  = lshr i32 %ex_pack, %sh
  %sl  = and i32 %s0, 7
  %i64 = zext i32 %i to i64
  %sl64 = zext i32 %sl to i64
  %p_rm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %i64
  store i32 %sl, ptr %p_rm, align 4
  %p_do = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %sl64
  %roh  = load i32, ptr %p_do, align 4
  %dist = call i32 @avm_rel_dist(i32 %cur_oh, i32 %roh, i32 %ohb)
  %p_rd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %i64
  store i32 %dist, ptr %p_rd, align 4
  %in = add nuw nsw i32 %i, 1
  br label %lp
done:
  ret void
}

define void @avm_rank_ref_frames(ptr %ictx) {
entry:
  %sc_idx = alloca [8 x i32], align 4
  %sc_val = alloca [8 x i32], align 4
  %sc_dst = alloca [8 x i32], align 4
  %sc_oh  = alloca [8 x i32], align 4
  %sc_q   = alloca [8 x i32], align 4
  %p_cur_oh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %cur_oh = load i32, ptr %p_cur_oh, align 4
  %p_ohb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %ohb = load i32, ptr %p_ohb, align 4
  %p_rfs = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 29
  %rfs0 = load i32, ptr %p_rfs, align 4
  %rfs_z = icmp sle i32 %rfs0, 0
  %rfs = select i1 %rfs_z, i32 8, i32 %rfs0

  ; Pass 1: find max_disp
  br label %md_loop
md_loop:
  %mi = phi i32 [ 0, %entry ], [ %mi_n, %md_next ]
  %maxd = phi i32 [ 0, %entry ], [ %maxd_n, %md_next ]
  %md_d = icmp sge i32 %mi, %rfs
  br i1 %md_d, label %score_loop, label %md_body
md_body:
  %mi64 = zext i32 %mi to i64
  %p_v = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %mi64
  %v = load i32, ptr %p_v, align 4
  %ok = icmp ne i32 %v, 0
  %p_o = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %mi64
  %o = load i32, ptr %p_o, align 4
  %o_mx = call i32 @llvm.smax.i32(i32 %maxd, i32 %o)
  %maxd_n = select i1 %ok, i32 %o_mx, i32 %maxd
  br label %md_next
md_next:
  %mi_n = add i32 %mi, 1
  br label %md_loop

  ; Pass 2: compute scores & deduplicate by ref_disp
score_loop:
  %si = phi i32 [ 0, %md_loop ], [ %si_n, %sc_next ]
  %nr = phi i32 [ 0, %md_loop ], [ %nr_n, %sc_next ]
  %sc_d = icmp sge i32 %si, %rfs
  br i1 %sc_d, label %chk_unmap, label %sc_body
sc_body:
  %si64 = zext i32 %si to i64
  %p_sv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %si64
  %sv = load i32, ptr %p_sv, align 4
  %sv_z = icmp eq i32 %sv, 0
  br i1 %sv_z, label %sc_skip, label %sc_calc
sc_calc:
  %p_so = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %si64
  %so = load i32, ptr %p_so, align 4
  %p_sq = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %si64
  %sq = load i32, ptr %p_sq, align 4
  %dd = call i32 @avm_rel_dist(i32 %cur_oh, i32 %so, i32 %ohb)
  %td = call i32 @llvm.abs.i32(i32 %dd, i1 false)
  %has_fut = icmp sgt i32 %maxd, %cur_oh
  %td_sh = shl i32 %td, 6
  %td_cap = call i32 @llvm.smin.i32(i32 %td, i32 6)
  %td_cap64 = zext i32 %td_cap to i64
  %p_lut = getelementptr inbounds [7 x i32], ptr @avm_temp_dist_score, i64 0, i64 %td_cap64
  %lutv = load i32, ptr %p_lut, align 4
  %td_m6 = sub i32 %td, 6
  %td_ex = call i32 @llvm.smax.i32(i32 %td_m6, i32 0)
  %td_past = add i32 %lutv, %td_ex
  %td_sc = select i1 %has_fut, i32 %td_sh, i32 %td_past
  %score = add i32 %td_sc, %sq
  ; Check duplicate disp_order in sc_oh[0..nr-1]
  br label %dup_loop
dup_loop:
  %dk = phi i32 [ 0, %sc_calc ], [ %dk_n, %dup_next ]
  %dup_d = icmp sge i32 %dk, %nr
  br i1 %dup_d, label %sc_add, label %dup_chk
dup_chk:
  %dk64 = zext i32 %dk to i64
  %p_doh = getelementptr inbounds [8 x i32], ptr %sc_oh, i64 0, i64 %dk64
  %doh = load i32, ptr %p_doh, align 4
  %is_dup = icmp eq i32 %doh, %so
  br i1 %is_dup, label %sc_skip, label %dup_next
dup_next:
  %dk_n = add i32 %dk, 1
  br label %dup_loop
sc_add:
  %nr64 = zext i32 %nr to i64
  %p_ai = getelementptr inbounds [8 x i32], ptr %sc_idx, i64 0, i64 %nr64
  %p_av = getelementptr inbounds [8 x i32], ptr %sc_val, i64 0, i64 %nr64
  %p_ad = getelementptr inbounds [8 x i32], ptr %sc_dst, i64 0, i64 %nr64
  %p_ao = getelementptr inbounds [8 x i32], ptr %sc_oh, i64 0, i64 %nr64
  %p_aq = getelementptr inbounds [8 x i32], ptr %sc_q, i64 0, i64 %nr64
  store i32 %si, ptr %p_ai, align 4
  store i32 %score, ptr %p_av, align 4
  store i32 %dd, ptr %p_ad, align 4
  store i32 %so, ptr %p_ao, align 4
  store i32 %sq, ptr %p_aq, align 4
  %nr_inc = add i32 %nr, 1
  br label %sc_next
sc_skip:
  br label %sc_next
sc_next:
  %nr_n = phi i32 [ %nr_inc, %sc_add ], [ %nr, %sc_skip ]
  %si_n = add i32 %si, 1
  br label %score_loop

  ; Exact AV2 get_unmapped_ref when nr > 7 (INTER_REFS_PER_FRAME)
chk_unmap:
  %need_unmap = icmp sgt i32 %nr, 7
  br i1 %need_unmap, label %um_minmax, label %sort_outer
um_minmax:
  %ui = phi i32 [ 0, %chk_unmap ], [ %ui_n, %um_mm_b ]
  %minq = phi i32 [ 2147483647, %chk_unmap ], [ %minq_n, %um_mm_b ]
  %maxq = phi i32 [ -2147483648, %chk_unmap ], [ %maxq_n, %um_mm_b ]
  %um_d = icmp sge i32 %ui, %nr
  br i1 %um_d, label %um_scan_init, label %um_mm_b
um_mm_b:
  %ui64 = zext i32 %ui to i64
  %puq = getelementptr inbounds [8 x i32], ptr %sc_q, i64 0, i64 %ui64
  %uq = load i32, ptr %puq, align 4
  %minq_n = call i32 @llvm.smin.i32(i32 %minq, i32 %uq)
  %maxq_n = call i32 @llvm.smax.i32(i32 %maxq, i32 %uq)
  %ui_n = add i32 %ui, 1
  br label %um_minmax
um_scan_init:
  %qs0 = add i32 %maxq, %minq
  %qs1 = add i32 %qs0, 1
  %qth = ashr i32 %qs1, 1
  br label %um_scan
um_scan:
  %uj = phi i32 [ 0, %um_scan_init ], [ %uj_n, %um_sn ]
  %up_idx = phi i32 [ -1, %um_scan_init ], [ %up_idx_n, %um_sn ]
  %uf_idx = phi i32 [ -1, %um_scan_init ], [ %uf_idx_n, %um_sn ]
  %up_max = phi i32 [ 0, %um_scan_init ], [ %up_max_n, %um_sn ]
  %uf_max = phi i32 [ 0, %um_scan_init ], [ %uf_max_n, %um_sn ]
  %np = phi i32 [ 0, %um_scan_init ], [ %np_n, %um_sn ]
  %nf = phi i32 [ 0, %um_scan_init ], [ %nf_n, %um_sn ]
  %us_d = icmp sge i32 %uj, %nr
  br i1 %us_d, label %um_apply, label %um_sb
um_sb:
  %uj64 = zext i32 %uj to i64
  %pqj = getelementptr inbounds [8 x i32], ptr %sc_q, i64 0, i64 %uj64
  %pdj = getelementptr inbounds [8 x i32], ptr %sc_dst, i64 0, i64 %uj64
  %qj = load i32, ptr %pqj, align 4
  %dj = load i32, ptr %pdj, align 4
  %ge_th = icmp sge i32 %qj, %qth
  %is_p = icmp sgt i32 %dj, 0
  %is_f = icmp slt i32 %dj, 0
  %ok_p = and i1 %ge_th, %is_p
  %ok_f = and i1 %ge_th, %is_f
  %gt_pm = icmp sgt i32 %dj, %up_max
  %upd_p = and i1 %ok_p, %gt_pm
  %up_idx_n = select i1 %upd_p, i32 %uj, i32 %up_idx
  %up_max_n = select i1 %upd_p, i32 %dj, i32 %up_max
  %np_inc = zext i1 %ok_p to i32
  %np_n = add i32 %np, %np_inc
  %ndj = sub i32 0, %dj
  %gt_fm = icmp sgt i32 %ndj, %uf_max
  %upd_f = and i1 %ok_f, %gt_fm
  %uf_idx_n = select i1 %upd_f, i32 %uj, i32 %uf_idx
  %uf_max_n = select i1 %upd_f, i32 %ndj, i32 %uf_max
  %nf_inc = zext i1 %ok_f to i32
  %nf_n = add i32 %nf, %nf_inc
  br label %um_sn
um_sn:
  %uj_n = add i32 %uj, 1
  br label %um_scan
um_apply:
  %p_gt_f = icmp sgt i32 %np, %nf
  %p_lt_f = icmp slt i32 %np, %nf
  %p_pos = icmp sgt i32 %np, 0
  %pm_ge_fm = icmp sge i32 %up_max, %uf_max
  %tie_i = select i1 %pm_ge_fm, i32 %up_idx, i32 %uf_idx
  %u0 = select i1 %p_pos, i32 %tie_i, i32 -1
  %u1 = select i1 %p_lt_f, i32 %uf_idx, i32 %u0
  %u_idx = select i1 %p_gt_f, i32 %up_idx, i32 %u1
  %u_ok = icmp sge i32 %u_idx, 0
  br i1 %u_ok, label %um_set, label %sort_outer
um_set:
  %u64 = zext i32 %u_idx to i64
  %p_uv = getelementptr inbounds [8 x i32], ptr %sc_val, i64 0, i64 %u64
  store i32 2147483647, ptr %p_uv, align 4
  br label %sort_outer

  ; Bubble sort ascending by sc_val[0..nr-1]
sort_outer:
  %oi = phi i32 [ 0, %chk_unmap ], [ 0, %um_apply ], [ 0, %um_set ], [ %oi_n, %sort_on ]
  %nr_m1 = sub i32 %nr, 1
  %od = icmp sge i32 %oi, %nr_m1
  br i1 %od, label %store_refs, label %sort_inner
sort_inner:
  %oj = phi i32 [ 0, %sort_outer ], [ %oj_n, %sort_in ]
  %lim = sub i32 %nr_m1, %oi
  %id = icmp sge i32 %oj, %lim
  br i1 %id, label %sort_on, label %sort_cmp
sort_cmp:
  %oj64 = zext i32 %oj to i64
  %oj1 = add i32 %oj, 1
  %oj1_64 = zext i32 %oj1 to i64
  %pv0 = getelementptr inbounds [8 x i32], ptr %sc_val, i64 0, i64 %oj64
  %pv1 = getelementptr inbounds [8 x i32], ptr %sc_val, i64 0, i64 %oj1_64
  %v0 = load i32, ptr %pv0, align 4
  %v1 = load i32, ptr %pv1, align 4
  %sw = icmp sgt i32 %v0, %v1
  br i1 %sw, label %do_swap, label %sort_in
do_swap:
  store i32 %v1, ptr %pv0, align 4
  store i32 %v0, ptr %pv1, align 4
  %pi0 = getelementptr inbounds [8 x i32], ptr %sc_idx, i64 0, i64 %oj64
  %pi1 = getelementptr inbounds [8 x i32], ptr %sc_idx, i64 0, i64 %oj1_64
  %i0 = load i32, ptr %pi0, align 4
  %i1 = load i32, ptr %pi1, align 4
  store i32 %i1, ptr %pi0, align 4
  store i32 %i0, ptr %pi1, align 4
  %pd0 = getelementptr inbounds [8 x i32], ptr %sc_dst, i64 0, i64 %oj64
  %pd1 = getelementptr inbounds [8 x i32], ptr %sc_dst, i64 0, i64 %oj1_64
  %d0 = load i32, ptr %pd0, align 4
  %d1 = load i32, ptr %pd1, align 4
  store i32 %d1, ptr %pd0, align 4
  store i32 %d0, ptr %pd1, align 4
  br label %sort_in
sort_in:
  %oj_n = add i32 %oj, 1
  br label %sort_inner
sort_on:
  %oi_n = add i32 %oi, 1
  br label %sort_outer

store_refs:
  %max_r = call i32 @llvm.smin.i32(i32 %rfs, i32 7)
  %ntot = call i32 @llvm.smin.i32(i32 %nr, i32 %max_r)
  %p_nt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  store i32 %ntot, ptr %p_nt, align 4
  %s0_idx = load i32, ptr %sc_idx, align 4
  %s0_dst = load i32, ptr %sc_dst, align 4
  br label %st_loop
st_loop:
  %ri = phi i32 [ 0, %store_refs ], [ %ri_n, %st_loop ]
  %ri64 = zext i32 %ri to i64
  %in_r = icmp slt i32 %ri, %ntot
  %p_si = getelementptr inbounds [8 x i32], ptr %sc_idx, i64 0, i64 %ri64
  %p_sd = getelementptr inbounds [8 x i32], ptr %sc_dst, i64 0, i64 %ri64
  %ridx0 = load i32, ptr %p_si, align 4
  %rdst0 = load i32, ptr %p_sd, align 4
  %ridx = select i1 %in_r, i32 %ridx0, i32 %s0_idx
  %rdst = select i1 %in_r, i32 %rdst0, i32 %s0_dst
  %p_rm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %ri64
  %p_rd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %ri64
  store i32 %ridx, ptr %p_rm, align 4
  store i32 %rdst, ptr %p_rd, align 4
  %ri_n = add i32 %ri, 1
  %st_d = icmp sge i32 %ri_n, 7
  br i1 %st_d, label %exit, label %st_loop
exit:
  ret void
}

; ============================================================================
; 2. MI Grid Helpers & AV2 Shell MVD Decoder
; ============================================================================

; Return pointer to mi_grid[r * mic + c] (8 bytes: {i32 flags_dim, i16 mv_row, i16 mv_col})
define ptr @avm_mi_ptr(ptr %ictx, i32 %r, i32 %c) {
entry:
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mic = load i32, ptr %p_mic, align 4
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mig = load ptr, ptr %p_mig, align 8
  %rm = mul i32 %r, %mic
  %idx = add i32 %rm, %c
  %idx64 = zext i32 %idx to i64
  %p = getelementptr inbounds i64, ptr %mig, i64 %idx64
  ret ptr %p
}

; Return pointer to mv1_grid[r * mic + c] (4 bytes: {i16 mv1_row, i16 mv1_col})
; Stored in the second half of caller's mir*mic*16 mi_grid buffer at byte offset mir*mic*8.
define ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %r, i32 %c) {
entry:
  %p_h   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %fh    = load i32, ptr %p_h, align 4
  %mic   = load i32, ptr %p_mic, align 4
  %fhp7  = add i32 %fh, 7
  %fmir0 = lshr i32 %fhp7, 3
  %fmir  = shl i32 %fmir0, 1
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mig   = load ptr, ptr %p_mig, align 8
  %tot   = mul i32 %fmir, %mic
  %tot64 = zext i32 %tot to i64
  %mv1_base = getelementptr inbounds i64, ptr %mig, i64 %tot64
  %rm = mul i32 %r, %mic
  %idx = add i32 %rm, %c
  %idx64 = zext i32 %idx to i64
  %p = getelementptr inbounds i32, ptr %mv1_base, i64 %idx64
  ret ptr %p
}

; Fill 4-byte mv1_grid for compound block [mi_row..mi_row+bh_mi-1, mi_col..mi_col+bw_mi-1]
define void @avm_mi_fill_mv1(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                             i32 %mv1_r, i32 %mv1_c) {
entry:
  %p_h   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %fh    = load i32, ptr %p_h, align 4
  %mir   = load i32, ptr %p_mir, align 4
  %mic   = load i32, ptr %p_mic, align 4
  %fhp7  = add i32 %fh, 7
  %fmir0 = lshr i32 %fhp7, 3
  %fmir  = shl i32 %fmir0, 1
  %mig   = load ptr, ptr %p_mig, align 8
  %er0 = add i32 %mi_row, %bh_mi
  %ec0 = add i32 %mi_col, %bw_mi
  %er = call i32 @llvm.smin.i32(i32 %er0, i32 %mir)
  %ec = call i32 @llvm.smin.i32(i32 %ec0, i32 %mic)
  %rows = sub i32 %er, %mi_row
  %cols = sub i32 %ec, %mi_col
  %ok_r = icmp sgt i32 %rows, 0
  %ok_c = icmp sgt i32 %cols, 0
  %mig_ok = icmp ne ptr %mig, null
  %r_nn = icmp sge i32 %mi_row, 0
  %c_nn = icmp sge i32 %mi_col, 0
  %mr_pos = icmp sgt i32 %mir, 0
  %mc_pos = icmp sgt i32 %mic, 0
  %r_lt = icmp slt i32 %mi_row, %mir
  %c_lt = icmp slt i32 %mi_col, %mic
  %bw_pos = icmp sgt i32 %bw_mi, 0
  %bh_pos = icmp sgt i32 %bh_mi, 0
  %ok0 = and i1 %ok_r, %ok_c
  %ok1 = and i1 %mig_ok, %r_nn
  %ok2 = and i1 %c_nn, %mr_pos
  %ok3 = and i1 %mc_pos, %r_lt
  %ok4 = and i1 %c_lt, %bw_pos
  %ok5 = and i1 %ok0, %ok1
  %ok6 = and i1 %ok2, %ok3
  %ok7 = and i1 %ok4, %bh_pos
  %ok8 = and i1 %ok5, %ok6
  %ok = and i1 %ok8, %ok7
  br i1 %ok, label %prep, label %exit
prep:
  %tot = mul i32 %fmir, %mic
  %tot64 = zext i32 %tot to i64
  %mv1_base = getelementptr inbounds i64, ptr %mig, i64 %tot64
  %mr16 = and i32 %mv1_r, 65535
  %mc16 = shl i32 %mv1_c, 16
  %val = or i32 %mr16, %mc16
  br label %rloop
rloop:
  %r = phi i32 [ %mi_row, %prep ], [ %rn, %rnext ]
  %rd = icmp sge i32 %r, %er
  br i1 %rd, label %exit, label %cloop_init
cloop_init:
  %r_off = mul i32 %r, %mic
  br label %cloop
cloop:
  %c = phi i32 [ %mi_col, %cloop_init ], [ %cn, %cbody ]
  %cd = icmp sge i32 %c, %ec
  br i1 %cd, label %rnext, label %cbody
cbody:
  %idx = add i32 %r_off, %c
  %idx64 = zext i32 %idx to i64
  %dst = getelementptr inbounds i32, ptr %mv1_base, i64 %idx64
  store i32 %val, ptr %dst, align 4
  %cn = add i32 %c, 1
  br label %cloop
rnext:
  %rn = add i32 %r, 1
  br label %rloop
exit:
  ret void
}

; Read per-MI CWP weight from cwp_grid (byte offset 13*tot in mir*mic*16 mi_grid): bits 0..4 (0 -> 8, else val - 8), bits 5..7 = ref1
define i32 @avm_mi_cwp_read(ptr %ictx, i32 %r, i32 %c) {
entry:
  %p_h   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %fh    = load i32, ptr %p_h, align 4
  %mic   = load i32, ptr %p_mic, align 4
  %fhp7  = add i32 %fh, 7
  %fmir0 = lshr i32 %fhp7, 3
  %fmir  = shl i32 %fmir0, 1
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mig   = load ptr, ptr %p_mig, align 8
  %tot   = mul i32 %fmir, %mic
  %tot64 = zext i32 %tot to i64
  %off0  = mul i64 %tot64, 13
  %rm    = mul i32 %r, %mic
  %idx   = add i32 %rm, %c
  %idx64 = zext i32 %idx to i64
  %off   = add i64 %off0, %idx64
  %p     = getelementptr inbounds i8, ptr %mig, i64 %off
  %v8    = load i8, ptr %p, align 1
  %v32   = zext i8 %v8 to i32
  %v5    = and i32 %v32, 31
  %is0   = icmp eq i32 %v5, 0
  %dec   = sub i32 %v5, 8
  %res   = select i1 %is0, i32 8, i32 %dec
  ret i32 %res
}

; Read per-MI ref1 (bits 5..7) from cwp_grid (byte offset 13*tot in mir*mic*16 mi_grid)
define i32 @avm_mi_ref1_read(ptr %ictx, i32 %r, i32 %c) {
entry:
  %p_h   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %fh    = load i32, ptr %p_h, align 4
  %mic   = load i32, ptr %p_mic, align 4
  %fhp7  = add i32 %fh, 7
  %fmir0 = lshr i32 %fhp7, 3
  %fmir  = shl i32 %fmir0, 1
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mig   = load ptr, ptr %p_mig, align 8
  %tot   = mul i32 %fmir, %mic
  %tot64 = zext i32 %tot to i64
  %off0  = mul i64 %tot64, 13
  %rm    = mul i32 %r, %mic
  %idx   = add i32 %rm, %c
  %idx64 = zext i32 %idx to i64
  %off   = add i64 %off0, %idx64
  %p     = getelementptr inbounds i8, ptr %mig, i64 %off
  %v8    = load i8, ptr %p, align 1
  %v32   = zext i8 %v8 to i32
  %r1_0  = lshr i32 %v32, 5
  %r1    = and i32 %r1_0, 7
  ret i32 %r1
}

; Fill per-MI CWP weight ((cwp_wt + 8) & 31) | ((ref1 & 7) << 5) into cwp_grid at byte offset 13*tot
define void @avm_mi_fill_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %cwp_wt, i32 %ref1) {
entry:
  %p_h   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %fh    = load i32, ptr %p_h, align 4
  %mir   = load i32, ptr %p_mir, align 4
  %mic   = load i32, ptr %p_mic, align 4
  %fhp7  = add i32 %fh, 7
  %fmir0 = lshr i32 %fhp7, 3
  %fmir  = shl i32 %fmir0, 1
  %mig   = load ptr, ptr %p_mig, align 8
  %er0   = add i32 %mi_row, %bh_mi
  %ec0   = add i32 %mi_col, %bw_mi
  %er    = call i32 @llvm.smin.i32(i32 %er0, i32 %mir)
  %ec    = call i32 @llvm.smin.i32(i32 %ec0, i32 %mic)
  %rows  = sub i32 %er, %mi_row
  %cols  = sub i32 %ec, %mi_col
  %ok_r  = icmp sgt i32 %rows, 0
  %ok_c  = icmp sgt i32 %cols, 0
  %ok    = and i1 %ok_r, %ok_c
  br i1 %ok, label %prep, label %exit
prep:
  %tot    = mul i32 %fmir, %mic
  %tot64  = zext i32 %tot to i64
  %off0   = mul i64 %tot64, 13
  %base   = getelementptr inbounds i8, ptr %mig, i64 %off0
  %enc0   = add i32 %cwp_wt, 8
  %enc5   = and i32 %enc0, 31
  %r1_3   = and i32 %ref1, 7
  %r1_sh  = shl i32 %r1_3, 5
  %enc32  = or i32 %enc5, %r1_sh
  %enc8   = trunc i32 %enc32 to i8
  %mic64  = zext i32 %mic to i64
  %r0_64  = zext i32 %mi_row to i64
  %c0_64  = zext i32 %mi_col to i64
  %ro0    = mul i64 %r0_64, %mic64
  %ro1    = add i64 %ro0, %c0_64
  %rowp0  = getelementptr inbounds i8, ptr %base, i64 %ro1
  %cols64 = zext i32 %cols to i64
  br label %rloop
rloop:
  %ri  = phi i32 [ 0, %prep ], [ %rin, %rloop ]
  %rp  = phi ptr [ %rowp0, %prep ], [ %rpn, %rloop ]
  call void @llvm.memset.p0.i64(ptr align 1 %rp, i8 %enc8, i64 %cols64, i1 false)
  %rpn = getelementptr inbounds i8, ptr %rp, i64 %mic64
  %rin = add nuw nsw i32 %ri, 1
  %rc  = icmp slt i32 %rin, %rows
  br i1 %rc, label %rloop, label %exit
exit:
  ret void
}

; Fill 8-byte mi_grid for block [mi_row..mi_row+bh_mi-1, mi_col..mi_col+bw_mi-1]
define void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                       i32 %flags, i32 %mvr, i32 %mvc) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %mig = load ptr, ptr %p_mig, align 8
  %er0 = add i32 %mi_row, %bh_mi
  %ec0 = add i32 %mi_col, %bw_mi
  %er = call i32 @llvm.smin.i32(i32 %er0, i32 %mir)
  %ec = call i32 @llvm.smin.i32(i32 %ec0, i32 %mic)
  %rows = sub i32 %er, %mi_row
  %cols = sub i32 %ec, %mi_col
  %ok_r = icmp sgt i32 %rows, 0
  %ok_c = icmp sgt i32 %cols, 0
  %mig_ok = icmp ne ptr %mig, null
  %r_nn = icmp sge i32 %mi_row, 0
  %c_nn = icmp sge i32 %mi_col, 0
  %mr_pos = icmp sgt i32 %mir, 0
  %mc_pos = icmp sgt i32 %mic, 0
  %r_lt = icmp slt i32 %mi_row, %mir
  %c_lt = icmp slt i32 %mi_col, %mic
  %bw_pos = icmp sgt i32 %bw_mi, 0
  %bh_pos = icmp sgt i32 %bh_mi, 0
  %ok0 = and i1 %ok_r, %ok_c
  %ok1 = and i1 %mig_ok, %r_nn
  %ok2 = and i1 %c_nn, %mr_pos
  %ok3 = and i1 %mc_pos, %r_lt
  %ok4 = and i1 %c_lt, %bw_pos
  %ok5 = and i1 %ok0, %ok1
  %ok6 = and i1 %ok2, %ok3
  %ok7 = and i1 %ok4, %bh_pos
  %ok8 = and i1 %ok5, %ok6
  %ok = and i1 %ok8, %ok7
  br i1 %ok, label %prep, label %exit
prep:
  %bw_s16 = shl i32 %bw_mi, 16
  %bh_s24 = shl i32 %bh_mi, 24
  %fl_a = and i32 %flags, -1061093377
  %fl_b = or i32 %fl_a, %bw_s16
  %w0 = or i32 %fl_b, %bh_s24
  %mvr16 = and i32 %mvr, 65535
  %mvc16 = shl i32 %mvc, 16
  %w1 = or i32 %mvr16, %mvc16
  %w0_64 = zext i32 %w0 to i64
  %w1_64 = zext i32 %w1 to i64
  %w1_sh = shl i64 %w1_64, 32
  %cell64 = or i64 %w0_64, %w1_sh
  %v0 = insertelement <2 x i64> poison, i64 %cell64, i64 0
  %vcell = shufflevector <2 x i64> %v0, <2 x i64> poison, <2 x i32> zeroinitializer
  %mic64 = sext i32 %mic to i64
  %r0_64 = sext i32 %mi_row to i64
  %c0_64 = sext i32 %mi_col to i64
  %off0 = mul i64 %r0_64, %mic64
  %off1 = add i64 %off0, %c0_64
  %row0 = getelementptr inbounds i64, ptr %mig, i64 %off1
  ; Always use full NEON <2 x i64> fill so MFMV 8x8 interior reads see exact block MVs!
  br label %chk_m4

sp_prep:
  %rows_m1 = sub nsw i32 %rows, 1
  %cols_m1 = sub nsw i32 %cols, 1
  %cols_m3 = sub nsw i32 %cols, 3
  %cols_m1_64 = sext i32 %cols_m1 to i64
  %cols_m3_64 = sext i32 %cols_m3 to i64
  %sp_rgt16 = icmp sgt i32 %rows, 16
  %sp_cgt16 = icmp sgt i32 %cols, 16
  %sp_cm4 = and i32 %cols, 3
  %sp_is_m4 = icmp eq i32 %sp_cm4, 0
  br label %sp_row

sp_row:
  %sr = phi i32 [ 0, %sp_prep ], [ %sr_n, %sp_row_n ]
  %srp = phi ptr [ %row0, %sp_prep ], [ %srp_n, %sp_row_n ]
  %sr_lt2 = icmp slt i32 %sr, 2
  %sr_last = icmp eq i32 %sr, %rows_m1
  %sr_full0 = or i1 %sr_lt2, %sr_last
  %sr_eq15 = icmp eq i32 %sr, 15
  %sr_eq16 = icmp eq i32 %sr, 16
  %sr_mid = or i1 %sr_eq15, %sr_eq16
  %sr_mid_ok = and i1 %sp_rgt16, %sr_mid
  %sr_full = or i1 %sr_full0, %sr_mid_ok
  br i1 %sr_full, label %sp_full_chk, label %sp_sparse

sp_full_chk:
  br i1 %sp_is_m4, label %sp_full4, label %sp_full1

sp_full4:
  %sc4 = phi i32 [ 0, %sp_full_chk ], [ %sc4_n, %sp_full4 ]
  %scp4 = phi ptr [ %srp, %sp_full_chk ], [ %scp4_n, %sp_full4 ]
  %scp4_1 = getelementptr inbounds <2 x i64>, ptr %scp4, i64 1
  store <2 x i64> %vcell, ptr %scp4, align 4
  store <2 x i64> %vcell, ptr %scp4_1, align 4
  %scp4_n = getelementptr inbounds <2 x i64>, ptr %scp4, i64 2
  %sc4_n = add nuw nsw i32 %sc4, 4
  %sc4_d = icmp slt i32 %sc4_n, %cols
  br i1 %sc4_d, label %sp_full4, label %sp_row_n

sp_full1:
  %sc1 = phi i32 [ 0, %sp_full_chk ], [ %sc1_n, %sp_full1 ]
  %scp1 = phi ptr [ %srp, %sp_full_chk ], [ %scp1_n, %sp_full1 ]
  store i64 %cell64, ptr %scp1, align 4
  %scp1_n = getelementptr inbounds i64, ptr %scp1, i64 1
  %sc1_n = add nuw nsw i32 %sc1, 1
  %sc1_d = icmp slt i32 %sc1_n, %cols
  br i1 %sc1_d, label %sp_full1, label %sp_row_n

sp_sparse:
  ; c = 0, 1 (single 16-byte vector store!)
  store <2 x i64> %vcell, ptr %srp, align 4
  ; c = cols - 3, cols - 2, cols - 1 (covers cm1, cm3 from +1/+2/+3 blocks to the right!)
  %sp_pm3 = getelementptr inbounds i64, ptr %srp, i64 %cols_m3_64
  %sp_pm1 = getelementptr inbounds i64, ptr %srp, i64 %cols_m1_64
  store <2 x i64> %vcell, ptr %sp_pm3, align 4
  store i64 %cell64, ptr %sp_pm1, align 4
  br i1 %sp_cgt16, label %sp_mid_cols, label %sp_row_n

sp_mid_cols:
  ; c = 15, 16, 17 for 128px wide blocks
  %sp_p15 = getelementptr inbounds i64, ptr %srp, i64 15
  %sp_p17 = getelementptr inbounds i64, ptr %srp, i64 17
  store <2 x i64> %vcell, ptr %sp_p15, align 4
  store i64 %cell64, ptr %sp_p17, align 4
  br label %sp_row_n

sp_row_n:
  %srp_n = getelementptr inbounds i64, ptr %srp, i64 %mic64
  %sr_n = add nuw nsw i32 %sr, 1
  %sr_d = icmp slt i32 %sr_n, %rows
  br i1 %sr_d, label %sp_row, label %fill_q_chk

chk_m4:
  %cols_rem4 = and i32 %cols, 3
  %cols_m4 = icmp eq i32 %cols_rem4, 0
  br i1 %cols_m4, label %ry4, label %ry
; Fast 4-cell (32-byte stp q0, q0) unrolled MI fill for bw_mi in {4, 8, 16, 32}
ry4:
  %r4 = phi i32 [ 0, %chk_m4 ], [ %r4_n, %ry4_n ]
  %rp4 = phi ptr [ %row0, %chk_m4 ], [ %rp4_n, %ry4_n ]
  br label %rx4
rx4:
  %c4 = phi i32 [ 0, %ry4 ], [ %c4_n, %rx4 ]
  %cp4 = phi ptr [ %rp4, %ry4 ], [ %cp4_n, %rx4 ]
  %cp4_1 = getelementptr inbounds <2 x i64>, ptr %cp4, i64 1
  store <2 x i64> %vcell, ptr %cp4, align 4
  store <2 x i64> %vcell, ptr %cp4_1, align 4
  %cp4_n = getelementptr inbounds <2 x i64>, ptr %cp4, i64 2
  %c4_n = add nuw nsw i32 %c4, 4
  %c4d = icmp slt i32 %c4_n, %cols
  br i1 %c4d, label %rx4, label %ry4_n
ry4_n:
  %rp4_n = getelementptr inbounds i64, ptr %rp4, i64 %mic64
  %r4_n = add nuw nsw i32 %r4, 1
  %r4d = icmp slt i32 %r4_n, %rows
  br i1 %r4d, label %ry4, label %fill_q_chk
ry:
  %r = phi i32 [ 0, %chk_m4 ], [ %r_n, %ry_n ]
  %rp = phi ptr [ %row0, %chk_m4 ], [ %rp_n, %ry_n ]
  br label %rx
rx:
  %c = phi i32 [ 0, %ry ], [ %c_n, %rx ]
  %cp = phi ptr [ %rp, %ry ], [ %cp_n, %rx ]
  store i64 %cell64, ptr %cp, align 4
  %cp_n = getelementptr inbounds i64, ptr %cp, i64 1
  %c_n = add nuw nsw i32 %c, 1
  %cd = icmp slt i32 %c_n, %cols
  br i1 %cd, label %rx, label %ry_n
ry_n:
  %rp_n = getelementptr inbounds i64, ptr %rp, i64 %mic64
  %r_n = add nuw nsw i32 %r, 1
  %rd = icmp slt i32 %r_n, %rows
  br i1 %rd, label %ry, label %fill_q_chk

fill_q_chk:
  call void @avm_mi_fill_orig(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  call void @avm_warp_fill_slot(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i8 0)
  %p_cq = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %cq_c = load ptr, ptr %p_cq, align 8
  %p_dqp = getelementptr inbounds %AvmCoreCtx, ptr %cq_c, i32 0, i32 51
  %dqp_v = load i32, ptr %p_dqp, align 4
  %has_dqp = icmp ne i32 %dqp_v, 0
  br i1 %has_dqp, label %fill_q_go, label %exit

fill_q_go:
  %p_lq = getelementptr inbounds %AvmCoreCtx, ptr %cq_c, i32 0, i32 53
  %lq_v = load i32, ptr %p_lq, align 4
  %lq8  = trunc i32 %lq_v to i8
  %p_fhq = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fh_q  = load i32, ptr %p_fhq, align 4
  %fhp7q = add i32 %fh_q, 7
  %fmir0q = lshr i32 %fhp7q, 3
  %fmirq = shl i32 %fmir0q, 1
  %totq  = mul i32 %fmirq, %mic
  %totq64 = zext i32 %totq to i64
  %qoff64 = mul i64 %totq64, 12
  %qbase  = getelementptr inbounds i8, ptr %mig, i64 %qoff64
  %qrow0  = getelementptr inbounds i8, ptr %qbase, i64 %off1
  %cols64 = zext i32 %cols to i64
  br label %fq_loop

fq_loop:
  %fqr  = phi i32 [ 0, %fill_q_go ], [ %fqr_n, %fq_loop ]
  %fqp  = phi ptr [ %qrow0, %fill_q_go ], [ %fqp_n, %fq_loop ]
  call void @llvm.memset.p0.i64(ptr align 1 %fqp, i8 %lq8, i64 %cols64, i1 false)
  %fqp_n = getelementptr inbounds i8, ptr %fqp, i64 %mic64
  %fqr_n = add nuw nsw i32 %fqr, 1
  %fq_c  = icmp slt i32 %fqr_n, %rows
  br i1 %fq_c, label %fq_loop, label %exit

exit:
  ret void
}

; Fill 2-byte chroma mi_grid (at mi_grid + 14*mir*mic) for UV blocks:
; stores u16: (bw_mi & 63) | ((bh_mi & 63) << 8) | ((uv_spu_cap & 3) << 14), preserving luma spu bits 6..7
define void @avm_mi_fill_uv_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %uv_spu_cap) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %mig = load ptr, ptr %p_mig, align 8
  %er0 = add i32 %mi_row, %bh_mi
  %ec0 = add i32 %mi_col, %bw_mi
  %er = call i32 @llvm.smin.i32(i32 %er0, i32 %mir)
  %ec = call i32 @llvm.smin.i32(i32 %ec0, i32 %mic)
  %rows = sub i32 %er, %mi_row
  %cols = sub i32 %ec, %mi_col
  %ok_r = icmp sgt i32 %rows, 0
  %ok_c = icmp sgt i32 %cols, 0
  %mig_ok = icmp ne ptr %mig, null
  %ok0 = and i1 %ok_r, %ok_c
  %ok = and i1 %ok0, %mig_ok
  br i1 %ok, label %prep, label %exit
prep:
  %bw_cl = call i32 @llvm.smax.i32(i32 %bw_mi, i32 2)
  %bh_cl = call i32 @llvm.smax.i32(i32 %bh_mi, i32 2)
  %bh_s8 = shl i32 %bh_cl, 8
  %ucap_m = and i32 %uv_spu_cap, 3
  %ucap_s = shl i32 %ucap_m, 14
  %val32_0 = or i32 %bw_cl, %bh_s8
  %val32 = or i32 %val32_0, %ucap_s
  %val16 = trunc i32 %val32 to i16
  %tot = mul i32 %mir, %mic
  %tot64 = zext i32 %tot to i64
  %off14 = mul i64 %tot64, 14
  %uv_base = getelementptr inbounds i8, ptr %mig, i64 %off14
  %mic64 = sext i32 %mic to i64
  %r0_64 = sext i32 %mi_row to i64
  %c0_64 = sext i32 %mi_col to i64
  %idx0_0 = mul i64 %r0_64, %mic64
  %idx0 = add i64 %idx0_0, %c0_64
  %row0 = getelementptr inbounds i16, ptr %uv_base, i64 %idx0
  br label %ry
ry:
  %r = phi i32 [ 0, %prep ], [ %r_n, %ry_n ]
  %rp = phi ptr [ %row0, %prep ], [ %rp_n, %ry_n ]
  br label %rx
rx:
  %c = phi i32 [ 0, %ry ], [ %c_n, %rx ]
  %cp = phi ptr [ %rp, %ry ], [ %cp_n, %rx ]
  %old_uv16 = load i16, ptr %cp, align 2
  %old_spu = and i16 %old_uv16, 192
  %new_uv16 = or i16 %val16, %old_spu
  store i16 %new_uv16, ptr %cp, align 2
  %cp_n = getelementptr inbounds i16, ptr %cp, i64 1
  %c_n = add nuw nsw i32 %c, 1
  %cd = icmp slt i32 %c_n, %cols
  br i1 %cd, label %rx, label %ry_n
ry_n:
  %rp_n = getelementptr inbounds i16, ptr %rp, i64 %mic64
  %r_n = add nuw nsw i32 %r, 1
  %rd = icmp slt i32 %r_n, %rows
  br i1 %rd, label %ry, label %exit
exit:
  ret void
}

define void @avm_mi_set_uv_subpu(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %subpu_cap) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %mig = load ptr, ptr %p_mig, align 8
  %er0 = add i32 %mi_row, %bh_mi
  %ec0 = add i32 %mi_col, %bw_mi
  %er = call i32 @llvm.smin.i32(i32 %er0, i32 %mir)
  %ec = call i32 @llvm.smin.i32(i32 %ec0, i32 %mic)
  %rows = sub i32 %er, %mi_row
  %cols = sub i32 %ec, %mi_col
  %ok_r = icmp sgt i32 %rows, 0
  %ok_c = icmp sgt i32 %cols, 0
  %mig_ok = icmp ne ptr %mig, null
  %ok0 = and i1 %ok_r, %ok_c
  %ok = and i1 %ok0, %mig_ok
  br i1 %ok, label %prep, label %exit
prep:
  %cap3 = and i32 %subpu_cap, 3
  %cap_s6 = shl i32 %cap3, 6
  %cap16 = trunc i32 %cap_s6 to i16
  %tot = mul i32 %mir, %mic
  %tot64 = zext i32 %tot to i64
  %off14 = mul i64 %tot64, 14
  %uv_base = getelementptr inbounds i8, ptr %mig, i64 %off14
  %mic64 = sext i32 %mic to i64
  %r0_64 = sext i32 %mi_row to i64
  %c0_64 = sext i32 %mi_col to i64
  %idx0_0 = mul i64 %r0_64, %mic64
  %idx0 = add i64 %idx0_0, %c0_64
  %row0 = getelementptr inbounds i16, ptr %uv_base, i64 %idx0
  br label %ry
ry:
  %r = phi i32 [ 0, %prep ], [ %r_n, %ry_n ]
  %rp = phi ptr [ %row0, %prep ], [ %rp_n, %ry_n ]
  br label %rx
rx:
  %c = phi i32 [ 0, %ry ], [ %c_n, %rx ]
  %cp = phi ptr [ %rp, %ry ], [ %cp_n, %rx ]
  %old16 = load i16, ptr %cp, align 2
  %clr16 = and i16 %old16, -193
  %new16 = or i16 %clr16, %cap16
  store i16 %new16, ptr %cp, align 2
  %cp_n = getelementptr inbounds i16, ptr %cp, i64 1
  %c_n = add nuw nsw i32 %c, 1
  %cd = icmp slt i32 %c_n, %cols
  br i1 %cd, label %rx, label %ry_n
ry_n:
  %rp_n = getelementptr inbounds i16, ptr %rp, i64 %mic64
  %r_n = add nuw nsw i32 %r, 1
  %rd = icmp slt i32 %r_n, %rows
  br i1 %rd, label %ry, label %exit
exit:
  ret void
}

; Exact avm_read_primitive_quniform(m, n) using MSAC bypass bits
define internal i32 @avm_msac_read_quniform(ptr %m, i32 %n) {
entry:
  %le1 = icmp sle i32 %n, 1
  br i1 %le1, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %lz = call i32 @llvm.ctlz.i32(i32 %n, i1 true)
  %msb = sub i32 31, %lz
  %l = add i32 %msb, 1
  %l_m1 = sub i32 %l, 1
  %shl_l = shl i32 1, %l
  %mm = sub i32 %shl_l, %n
  %v = call i32 @avm_v15_msac_read_literal(ptr %m, i32 %l_m1)
  %lt = icmp slt i32 %v, %mm
  br i1 %lt, label %ret_v, label %extra
ret_v:
  ret i32 %v
extra:
  %eb = call i32 @avm_v15_msac_read_bit(ptr %m)
  %v2 = shl i32 %v, 1
  %v2m = sub i32 %v2, %mm
  %res = add i32 %v2m, %eb
  ret i32 %res
}

; Exact AVM v15.0.0 shell MVD magnitude decoder (decodemv.c:1866-1981)
; Writes unsigned |mv_diff.row| into *%out_r and |mv_diff.col| into *%out_c (in 1/8-pel)
define internal void @avm_read_shell_mvd_mag_cdf(ptr %nmvc, ptr %m, i32 %prec, i32 %upd,
                                                 ptr %out_r, ptr %out_c) {
entry:
  ; num_mv_class = 17 - (6 - prec) = 11 + prec
  %nmc = add i32 %prec, 11
  %nmc0 = ashr i32 %nmc, 1
  %nmc1 = sub i32 %nmc, %nmc0

  ; shell_set = read_symbol(nmvc[0], 2)
  %sset = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %nmvc, i32 2, i32 %upd)
  %is_s1 = icmp ne i32 %sset, 0
  br i1 %is_s1, label %s1, label %s0

s0:
  ; joint_shell_class_cdf_0[prec]: offset 6 + prec * 12
  %c0_m = mul i32 %prec, 12
  %c0_o = add i32 %c0_m, 6
  %c0_64 = zext i32 %c0_o to i64
  %pc0 = getelementptr inbounds i16, ptr %nmvc, i64 %c0_64
  %sc0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pc0, i32 %nmc0, i32 %upd)
  br label %cls_done

s1:
  ; joint_shell_class_cdf_1[prec]: offset 90 + prec * 12
  %c1_m = mul i32 %prec, 12
  %c1_o = add i32 %c1_m, 90
  %c1_64 = zext i32 %c1_o to i64
  %pc1 = getelementptr inbounds i16, ptr %nmvc, i64 %c1_64
  %is_e = icmp eq i32 %prec, 6
  %nmc1_m1 = sub i32 %nmc1, 1
  %ns1 = select i1 %is_e, i32 %nmc1_m1, i32 %nmc1
  %sc1_r = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pc1, i32 %ns1, i32 %upd)
  %sc1_a = add i32 %nmc0, %sc1_r
  %need_l2 = and i1 %is_e, true
  %ge15 = icmp sge i32 %sc1_a, 15
  %do_l2 = and i1 %need_l2, %ge15
  br i1 %do_l2, label %s1_l2, label %cls_done
s1_l2:
  %pl2 = getelementptr inbounds i16, ptr %nmvc, i64 174
  %l2b = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pl2, i32 2, i32 %upd)
  %sc1_l2 = add i32 %sc1_a, %l2b
  br label %cls_done

cls_done:
  %sc = phi i32 [ %sc0, %s0 ], [ %sc1_a, %s1 ], [ %sc1_l2, %s1_l2 ]

  ; Decode shell_cls_offset
  %lt2 = icmp slt i32 %sc, 2
  br i1 %lt2, label %off_low, label %chk_c2
off_low:
  ; shell_offset_low_class_cdf[sc]: offset 180 + sc * 6
  %ol_m = mul i32 %sc, 6
  %ol_o = add i32 %ol_m, 180
  %ol_64 = zext i32 %ol_o to i64
  %pol = getelementptr inbounds i16, ptr %nmvc, i64 %ol_64
  %off_l = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pol, i32 2, i32 %upd)
  br label %off_done

chk_c2:
  %eq2 = icmp eq i32 %sc, 2
  br i1 %eq2, label %off_c2, label %off_other

off_c2:
  ; read_truncated_unary_mvd(r, ctx, 3, 3): bit0 via nmvc[192], bit1,2 via read_bit
  %pc2 = getelementptr inbounds i16, ptr %nmvc, i64 192
  %c2_b0 = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pc2, i32 2, i32 %upd)
  %c2_z0 = icmp eq i32 %c2_b0, 0
  br i1 %c2_z0, label %off_done, label %c2_1
c2_1:
  %c2_b1 = call i32 @avm_v15_msac_read_bit(ptr %m)
  %c2_z1 = icmp eq i32 %c2_b1, 0
  br i1 %c2_z1, label %off_done, label %c2_2
c2_2:
  %c2_b2 = call i32 @avm_v15_msac_read_bit(ptr %m)
  %c2_v2 = add i32 2, %c2_b2
  br label %off_done

off_other:
  ; num_bits = sc; read bit i via nmvc[198 + i * 6]
  br label %oo_loop
oo_loop:
  %oi = phi i32 [ 0, %off_other ], [ %oi_n, %oo_body ]
  %oacc = phi i32 [ 0, %off_other ], [ %oacc_n, %oo_body ]
  %ood = icmp sge i32 %oi, %sc
  br i1 %ood, label %off_done, label %oo_body
oo_body:
  %oo_m = mul i32 %oi, 6
  %oo_o = add i32 %oo_m, 198
  %oo_64 = zext i32 %oo_o to i64
  %poo = getelementptr inbounds i16, ptr %nmvc, i64 %oo_64
  %oob = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %poo, i32 2, i32 %upd)
  %oosh = shl i32 %oob, %oi
  %oacc_n = or i32 %oacc, %oosh
  %oi_n = add i32 %oi, 1
  br label %oo_loop

off_done:
  %cls_off = phi i32 [ %off_l, %off_low ], [ 0, %off_c2 ], [ 1, %c2_1 ], [ %c2_v2, %c2_2 ], [ %oacc, %oo_loop ]
  %sc_z = icmp eq i32 %sc, 0
  %base_sh = shl i32 1, %sc
  %base_idx = select i1 %sc_z, i32 0, i32 %base_sh
  %sidx = add i32 %cls_off, %base_idx
  %sidx_z = icmp sle i32 %sidx, 0
  br i1 %sidx_z, label %ret_zero, label %dec_col

ret_zero:
  store i32 0, ptr %out_r, align 4
  store i32 0, ptr %out_c, align 4
  ret void

dec_col:
  %max_pair = ashr i32 %sidx, 1
  %has_pair = icmp sgt i32 %max_pair, 0
  br i1 %has_pair, label %tu_start, label %pair_done
tu_start:
  %max_ib = call i32 @llvm.smin.i32(i32 %max_pair, i32 2)
  br label %tu_loop
tu_loop:
  %ti = phi i32 [ 0, %tu_start ], [ %ti_n, %tu_cont ]
  %tcol = phi i32 [ 0, %tu_start ], [ %tcol_n, %tu_cont ]
  %tdone = icmp sge i32 %ti, %max_ib
  br i1 %tdone, label %tu_rem_chk, label %tu_body
tu_body:
  %tctx = call i32 @llvm.smin.i32(i32 %ti, i32 1)
  %tc_m = mul i32 %tctx, 6
  %tc_o = add i32 %tc_m, 294
  %tc_64 = zext i32 %tc_o to i64
  %ptc = getelementptr inbounds i16, ptr %nmvc, i64 %tc_64
  %tb = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %ptc, i32 2, i32 %upd)
  %tcol_n = add i32 %ti, %tb
  %tb_z = icmp eq i32 %tb, 0
  br i1 %tb_z, label %tu_rem_chk, label %tu_cont
tu_cont:
  %ti_n = add i32 %ti, 1
  br label %tu_loop
tu_rem_chk:
  %tcol_f = phi i32 [ %tcol, %tu_loop ], [ %tcol_n, %tu_body ]
  %gt2 = icmp sgt i32 %max_pair, 2
  %eq2c = icmp eq i32 %tcol_f, 2
  %need_q = and i1 %gt2, %eq2c
  br i1 %need_q, label %tu_quni, label %pair_done
tu_quni:
  %rem_max = sub i32 %max_pair, 2
  %rem_n = add i32 %rem_max, 1
  %rem_v = call i32 @avm_msac_read_quniform(ptr %m, i32 %rem_n)
  %tcol_q = add i32 %rem_v, 2
  br label %pair_done

pair_done:
  %pidx = phi i32 [ 0, %dec_col ], [ %tcol_f, %tu_rem_chk ], [ %tcol_q, %tu_quni ]
  %at_max = icmp eq i32 %pidx, %max_pair
  %sidx_even = and i32 %sidx, 1
  %is_ev = icmp eq i32 %sidx_even, 0
  %skip_cb = and i1 %at_max, %is_ev
  br i1 %skip_cb, label %col_done, label %read_cb
read_cb:
  %cictx = call i32 @llvm.smin.i32(i32 %sc, i32 3)
  %ci_m = mul i32 %cictx, 6
  %ci_o = add i32 %ci_m, 306
  %ci_64 = zext i32 %ci_o to i64
  %pci = getelementptr inbounds i16, ptr %nmvc, i64 %ci_64
  %cbit = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pci, i32 2, i32 %upd)
  %c_hi = sub i32 %sidx, %pidx
  %cbit_nz = icmp ne i32 %cbit, 0
  %c_sel = select i1 %cbit_nz, i32 %c_hi, i32 %pidx
  br label %col_done

col_done:
  %scol = phi i32 [ %max_pair, %pair_done ], [ %c_sel, %read_cb ]
  %srow = sub i32 %sidx, %scol
  %lsb = sub i32 6, %prec
  %dr0 = shl i32 %srow, %lsb
  %dc0 = shl i32 %scol, %lsb
  store i32 %dr0, ptr %out_r, align 4
  store i32 %dc0, ptr %out_c, align 4
  ret void
}

define internal void @avm_read_shell_mvd_mag(ptr %ictx, ptr %m, i32 %prec, i32 %upd,
                                             ptr %out_r, ptr %out_c) {
entry:
  %nmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 6, i64 0
  call void @avm_read_shell_mvd_mag_cdf(ptr %nmvc, ptr %m, i32 %prec, i32 %upd, ptr %out_r, ptr %out_c)
  ret void
}

define internal void @avm_read_shell_mvd_dmv(ptr %ictx, ptr %m, i32 %prec, i32 %upd,
                                             ptr %out_r, ptr %out_c) {
entry:
  %dmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 162, i64 0
  call void @avm_read_shell_mvd_mag_cdf(ptr %dmvc, ptr %m, i32 %prec, i32 %upd, ptr %out_r, ptr %out_c)
  call void @avm_read_shell_mvd_signs(ptr %m, ptr %out_r, ptr %out_c)
  ret void
}

; Read bypass sign bits for unsigned |dr|, |dc| in place (row first, then col)
define internal void @avm_read_shell_mvd_signs(ptr %m, ptr %p_r, ptr %p_c) {
entry:
  %dr0 = load i32, ptr %p_r, align 4
  %dc0 = load i32, ptr %p_c, align 4
  %dr_nz = icmp ne i32 %dr0, 0
  br i1 %dr_nz, label %sign_r, label %chk_sc
sign_r:
  %sr = call i32 @avm_v15_msac_read_bit(ptr %m)
  %sr_n = icmp ne i32 %sr, 0
  %dr_neg = sub i32 0, %dr0
  %dr_s = select i1 %sr_n, i32 %dr_neg, i32 %dr0
  store i32 %dr_s, ptr %p_r, align 4
  br label %chk_sc
chk_sc:
  %dc_nz = icmp ne i32 %dc0, 0
  br i1 %dc_nz, label %sign_c, label %fin
sign_c:
  %sc_b = call i32 @avm_v15_msac_read_bit(ptr %m)
  %sc_n = icmp ne i32 %sc_b, 0
  %dc_neg = sub i32 0, %dc0
  %dc_s = select i1 %sc_n, i32 %dc_neg, i32 %dc0
  store i32 %dc_s, ptr %p_c, align 4
  br label %fin
fin:
  ret void
}

define internal void @avm_read_amvd_mag(ptr %ictx, ptr %m, i32 %upd, ptr %out_r, ptr %out_c) {
entry:
  %p_jnt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122, i64 18
  %jnt   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_jnt, i32 4, i32 %upd)
  %jz    = icmp eq i32 %jnt, 0
  br i1 %jz, label %ret_zero, label %chk_y
ret_zero:
  store i32 0, ptr %out_r, align 4
  store i32 0, ptr %out_c, align 4
  ret void
chk_y:
  %has_y = and i32 %jnt, 2
  %yb    = icmp ne i32 %has_y, 0
  br i1 %yb, label %rd_y, label %zero_y
rd_y:
  %p_iy  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122, i64 26
  %sy    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_iy, i32 8, i32 %upd)
  %sy_lt3 = icmp slt i32 %sy, 3
  %sy2   = shl i32 %sy, 1
  %vy_a  = add i32 2, %sy2
  %vy_b  = shl i32 1, %sy
  %vy    = select i1 %sy_lt3, i32 %vy_a, i32 %vy_b
  br label %chk_x
zero_y:
  br label %chk_x
chk_x:
  %y_fin = phi i32 [ %vy, %rd_y ], [ 0, %zero_y ]
  store i32 %y_fin, ptr %out_r, align 4
  %has_x = and i32 %jnt, 1
  %xb    = icmp ne i32 %has_x, 0
  br i1 %xb, label %rd_x, label %zero_x
rd_x:
  %p_ix  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122, i64 38
  %sx    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ix, i32 8, i32 %upd)
  %sx_lt3 = icmp slt i32 %sx, 3
  %sx2   = shl i32 %sx, 1
  %vx_a  = add i32 2, %sx2
  %vx_b  = shl i32 1, %sx
  %vx    = select i1 %sx_lt3, i32 %vx_a, i32 %vx_b
  br label %done_x
zero_x:
  br label %done_x
done_x:
  %x_fin = phi i32 [ %vx, %rd_x ], [ 0, %zero_x ]
  store i32 %x_fin, ptr %out_c, align 4
  ret void
}

define internal void @avm_read_amvd(ptr %ictx, ptr %m, i32 %upd, ptr %out_r, ptr %out_c) {
entry:
  call void @avm_read_amvd_mag(ptr %ictx, ptr %m, i32 %upd, ptr %out_r, ptr %out_c)
  call void @avm_read_shell_mvd_signs(ptr %m, ptr %out_r, ptr %out_c)
  ret void
}

define internal void @avm_read_shell_mvd(ptr %ictx, ptr %m, i32 %prec, i32 %upd,
                                         ptr %out_r, ptr %out_c) {
entry:
  call void @avm_read_shell_mvd_mag(ptr %ictx, ptr %m, i32 %prec, i32 %upd, ptr %out_r, ptr %out_c)
  call void @avm_read_shell_mvd_signs(ptr %m, ptr %out_r, ptr %out_c)
  ret void
}

; ============================================================================
; 3. Spatial MV Reference Stack (CWG-E021 Single-Ref)
; ============================================================================

; Helper: add (mvr, mvc) to stack with exact AV2 MAX_PR_NUM / MAX_DR_PR_NUM pruning budget
define internal i32 @avm_add_mv_cand_w(ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %cnt, i32 %max_cnt,
                                       i32 %mvr, i32 %mvc, i32 %weight, ptr %p_pr, i32 %max_pr) {
entry:
  %pr_cur = load i32, ptr %p_pr, align 4
  %do_pr = icmp slt i32 %pr_cur, %max_pr
  br i1 %do_pr, label %loop, label %chk_full
loop:
  %i = phi i32 [ 0, %entry ], [ %i_n, %next ]
  %pr_i = phi i32 [ %pr_cur, %entry ], [ %pr_n, %next ]
  %done = icmp sge i32 %i, %cnt
  br i1 %done, label %pr_done_add, label %chk
chk:
  %pr_n = add i32 %pr_i, 1
  %i64 = zext i32 %i to i64
  %pr = getelementptr inbounds i32, ptr %stk_r, i64 %i64
  %pc = getelementptr inbounds i32, ptr %stk_c, i64 %i64
  %er = load i32, ptr %pr, align 4
  %ec = load i32, ptr %pc, align 4
  %eqr = icmp eq i32 %er, %mvr
  %eqc = icmp eq i32 %ec, %mvc
  %dup = and i1 %eqr, %eqc
  br i1 %dup, label %ret_dup, label %next
next:
  %i_n = add i32 %i, 1
  br label %loop
ret_dup:
  store i32 %pr_n, ptr %p_pr, align 4
  %pw_d = getelementptr inbounds i32, ptr %stk_w, i64 %i64
  %ow = load i32, ptr %pw_d, align 4
  %nw = add i32 %ow, %weight
  store i32 %nw, ptr %pw_d, align 4
  ret i32 %cnt
pr_done_add:
  store i32 %pr_i, ptr %p_pr, align 4
  br label %chk_full
chk_full:
  %full = icmp sge i32 %cnt, %max_cnt
  br i1 %full, label %ret_cnt, label %add
add:
  %c64 = zext i32 %cnt to i64
  %p_nr = getelementptr inbounds i32, ptr %stk_r, i64 %c64
  %p_nc = getelementptr inbounds i32, ptr %stk_c, i64 %c64
  %p_nw = getelementptr inbounds i32, ptr %stk_w, i64 %c64
  store i32 %mvr, ptr %p_nr, align 4
  store i32 %mvc, ptr %p_nc, align 4
  store i32 %weight, ptr %p_nw, align 4
  %cnt_n = add i32 %cnt, 1
  ret i32 %cnt_n
ret_cnt:
  ret i32 %cnt
}

define internal i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %cnt, i32 %max_cnt,
                                     i32 %mvr, i32 %mvc, ptr %p_pr, i32 %max_pr) {
entry:
  %pr_cur = load i32, ptr %p_pr, align 4
  %do_pr = icmp slt i32 %pr_cur, %max_pr
  br i1 %do_pr, label %loop, label %chk_full
loop:
  %i = phi i32 [ 0, %entry ], [ %i_n, %next ]
  %pr_i = phi i32 [ %pr_cur, %entry ], [ %pr_n, %next ]
  %done = icmp sge i32 %i, %cnt
  br i1 %done, label %pr_done_add, label %chk
chk:
  %pr_n = add i32 %pr_i, 1
  %i64 = zext i32 %i to i64
  %pr = getelementptr inbounds i32, ptr %stk_r, i64 %i64
  %pc = getelementptr inbounds i32, ptr %stk_c, i64 %i64
  %er = load i32, ptr %pr, align 4
  %ec = load i32, ptr %pc, align 4
  %eqr = icmp eq i32 %er, %mvr
  %eqc = icmp eq i32 %ec, %mvc
  %dup = and i1 %eqr, %eqc
  br i1 %dup, label %ret_dup, label %next
next:
  %i_n = add i32 %i, 1
  br label %loop
ret_dup:
  store i32 %pr_n, ptr %p_pr, align 4
  ret i32 %cnt
pr_done_add:
  store i32 %pr_i, ptr %p_pr, align 4
  br label %chk_full
chk_full:
  %full = icmp sge i32 %cnt, %max_cnt
  br i1 %full, label %ret_cnt, label %add
add:
  %c64 = zext i32 %cnt to i64
  %p_nr = getelementptr inbounds i32, ptr %stk_r, i64 %c64
  %p_nc = getelementptr inbounds i32, ptr %stk_c, i64 %c64
  store i32 %mvr, ptr %p_nr, align 4
  store i32 %mvc, ptr %p_nc, align 4
  %cnt_n = add i32 %cnt, 1
  ret i32 %cnt_n
ret_cnt:
  ret i32 %cnt
}

; Helper: MV projection scaling (get_mv_projection_clamp)
define internal i32 @avm_scale_mv_comp(i32 %val, i32 %num, i32 %den) {
entry:
  %den_z = icmp eq i32 %den, 0
  br i1 %den_z, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %den_neg = icmp slt i32 %den, 0
  %neg_d = sub i32 0, %den
  %neg_n = sub i32 0, %num
  %den_p = select i1 %den_neg, i32 %neg_d, i32 %den
  %num_p = select i1 %den_neg, i32 %neg_n, i32 %num
  %dc = call i32 @llvm.smin.i32(i32 %den_p, i32 31)
  %nc0 = call i32 @llvm.smin.i32(i32 %num_p, i32 31)
  %nc = call i32 @llvm.smax.i32(i32 %nc0, i32 -31)
  %dc64 = zext i32 %dc to i64
  %pdm = getelementptr inbounds [32 x i32], ptr @avm_div_mult, i64 0, i64 %dc64
  %dm = load i32, ptr %pdm, align 4
  %v64 = sext i32 %val to i64
  %n64 = sext i32 %nc to i64
  %dm64 = sext i32 %dm to i64
  %p0 = mul i64 %v64, %n64
  %p1 = mul i64 %p0, %dm64
  ; ROUND_POWER_OF_TWO_SIGNED_64(p1, 14): (p1 >= 0) ? ((p1 + 8192) >> 14) : -(((-p1) + 8192) >> 14)
  %neg = icmp slt i64 %p1, 0
  %p_pos = add i64 %p1, 8192
  %r_pos = ashr i64 %p_pos, 14
  %p_neg0 = sub i64 0, %p1
  %p_neg1 = add i64 %p_neg0, 8192
  %r_neg0 = ashr i64 %p_neg1, 14
  %r_neg = sub i64 0, %r_neg0
  %r64 = select i1 %neg, i64 %r_neg, i64 %r_pos
  %r32 = trunc i64 %r64 to i32
  %c0 = call i32 @llvm.smax.i32(i32 %r32, i32 -16383)
  %c1 = call i32 @llvm.smin.i32(i32 %c0, i32 16383)
  ret i32 %c1
}

; Compute current block's GMV (ry, rx) for ref_frame (fast-path (0,0) when IDENTITY)
define void @avm_cur_gmv_2d(ptr %ictx, i32 %ref, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                            ptr %out_r, ptr %out_c) {
entry:
  %is_tip_g = icmp uge i32 %ref, 7
  br i1 %is_tip_g, label %ret0, label %chk_gt
chk_gt:
  %rf64 = zext i32 %ref to i64
  %pgt  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 %rf64
  %gt   = load i32, ptr %pgt, align 4
  %is0  = icmp eq i32 %gt, 0
  br i1 %is0, label %ret0, label %calc
ret0:
  store i32 0, ptr %out_r, align 4
  store i32 0, ptr %out_c, align 4
  ret void
calc:
  %p_w  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_h  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_pr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 17
  %fw   = load i32, ptr %p_w, align 4
  %fh   = load i32, ptr %p_h, align 4
  %prec = load i32, ptr %p_pr, align 4
  %fwp7 = add i32 %fw, 7
  %fhp7 = add i32 %fh, 7
  %iw8  = lshr i32 %fwp7, 3
  %ih8  = lshr i32 %fhp7, 3
  %iw4  = shl i32 %iw8, 1
  %ih4  = shl i32 %ih8, 1
  %mo   = mul i32 %ref, 6
  %mo64 = zext i32 %mo to i64
  %pmat = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %mo64
  call void @avm_v15_get_gmv_2d(i32 %gt, ptr %pmat, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 %iw4, i32 %ih4, i32 %prec, ptr %out_r, ptr %out_c)
  ret void
}

; Scan one neighbor (nr, nc) for setup_ref_mv_list:
;   If same ref -> add to primary stack; else if inter -> scale and add to derived stack
define internal void @avm_tip_nb_tmv(ptr %ictx, i32 %nr, i32 %nc, i32 %nb_bw, i32 %nb_bh, ptr %out_ty, ptr %out_tx) {
entry:
  store i32 0, ptr %out_ty, align 4
  store i32 0, ptr %out_tx, align 4
  %p_rp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %rp   = load ptr, ptr %p_rp, align 8
  %has_rp = icmp ne ptr %rp, null
  br i1 %has_rp, label %go, label %exit
go:
  %nr63 = and i32 %nr, 63
  %nc127 = and i32 %nc, 127
  %nro  = shl i32 %nr63, 7
  %oidx = add i32 %nro, %nc127
  %oidx64 = zext i32 %oidx to i64
  %p_mo = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 142, i64 %oidx64
  %pk   = load i32, ptr %p_mo, align 4
  %bx4_16 = trunc i32 %pk to i16
  %bx4  = sext i16 %bx4_16 to i32
  %by4  = ashr i32 %pk, 16
  %p_s18 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18  = load i32, ptr %p_s18, align 4
  %trmv = and i32 %s18, 134217728
  %no_trmv = icmp eq i32 %trmv, 0
  %min_wh = call i32 @llvm.smin.i32(i32 %nb_bw, i32 %nb_bh)
  %ge4  = icmp sge i32 %min_wh, 4
  %is_w64 = icmp eq i32 %nb_bw, 64
  %is_h64 = icmp eq i32 %nb_bh, 64
  %is_256 = and i1 %is_w64, %is_h64
  %t16_0 = and i1 %no_trmv, %ge4
  %t16_b = or i1 %t16_0, %is_256
  %tip16 = zext i1 %t16_b to i32
  %tip16m = xor i32 %tip16, -1
  %dy0  = sub i32 %nr, %by4
  %dx0  = sub i32 %nc, %bx4
  %dy1  = ashr i32 %dy0, 1
  %dx1  = ashr i32 %dx0, 1
  %dy2  = and i32 %dy1, %tip16m
  %dx2  = and i32 %dx1, %tip16m
  %by_h = ashr i32 %by4, 1
  %bx_h = ashr i32 %bx4, 1
  %oy8  = add i32 %by_h, %dy2
  %ox8  = add i32 %bx_h, %dx2
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %iw8  = load i32, ptr %p_iw8, align 4
  %ih8  = load i32, ptr %p_ih8, align 4
  %y_ok = icmp ult i32 %oy8, %ih8
  %x_ok = icmp ult i32 %ox8, %iw8
  %inb  = and i1 %y_ok, %x_ok
  br i1 %inb, label %ld_rp, label %exit
ld_rp:
  %oy64 = zext i32 %oy8 to i64
  %ox64 = zext i32 %ox8 to i64
  %iw64 = zext i32 %iw8 to i64
  %ro   = mul i64 %oy64, %iw64
  %off  = add i64 %ro, %ox64
  %pe   = getelementptr inbounds i64, ptr %rp, i64 %off
  %pv   = getelementptr inbounds i8, ptr %pe, i64 5
  %v8   = load i8, ptr %pv, align 1
  %is_v = icmp ne i8 %v8, 0
  br i1 %is_v, label %rd_xy, label %exit
rd_xy:
  %px   = getelementptr inbounds i16, ptr %pe, i64 1
  %ty16 = load i16, ptr %pe, align 2
  %tx16 = load i16, ptr %px, align 2
  %ty32 = sext i16 %ty16 to i32
  %tx32 = sext i16 %tx16 to i32
  store i32 %ty32, ptr %out_ty, align 4
  store i32 %tx32, ptr %out_tx, align 4
  br label %exit
exit:
  ret void
}

define internal void @avm_scan_mv_pos(ptr %ictx, i32 %nr, i32 %nc, i32 %ref_frame,
                                      i32 %gmv_r, i32 %gmv_c,
                                      ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %weight, ptr %p_cnt, i32 %max_cnt,
                                      ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt,
                                      ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 %xy_pack) {
entry:
  %cnt_chk = load i32, ptr %p_cnt, align 4
  %stk_full = icmp sge i32 %cnt_chk, %max_cnt
  br i1 %stk_full, label %exit, label %chk_bounds
chk_bounds:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_core_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core_c = load ptr, ptr %p_core_c, align 8
  %p_r0_c = getelementptr inbounds %AvmCoreCtx, ptr %core_c, i32 0, i32 50
  %r0_c = load i32, ptr %p_r0_c, align 4
  %ok_r0 = icmp sge i32 %nr, %r0_c
  %ok_r1 = icmp slt i32 %nr, %mir
  %ok_c0 = icmp sge i32 %nc, 0
  %ok_c1 = icmp slt i32 %nc, %mic
  %ok0 = and i1 %ok_r0, %ok_r1
  %ok1 = and i1 %ok_c0, %ok_c1
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %load_mi, label %exit
load_mi:
  %p = call ptr @avm_mi_ptr(ptr %ictx, i32 %nr, i32 %nc)
  %fl = load i32, ptr %p, align 4
  %is_ibc_q = icmp slt i32 %ref_frame, 0
  br i1 %is_ibc_q, label %chk_ibc_mi, label %chk_inter_mi

chk_ibc_mi:
  %ibc_mask = and i32 %fl, 32769
  %is_ibc_b = icmp eq i32 %ibc_mask, 32768
  br i1 %is_ibc_b, label %add_ibc_mi, label %exit
add_ibc_mi:
  %pibc_r = getelementptr inbounds i16, ptr %p, i64 2
  %pibc_c = getelementptr inbounds i16, ptr %p, i64 3
  %ibc_r16 = load i16, ptr %pibc_r, align 2
  %ibc_c16 = load i16, ptr %pibc_c, align 2
  %ibc_r = sext i16 %ibc_r16 to i32
  %ibc_c = sext i16 %ibc_c16 to i32
  %ibc_c0 = load i32, ptr %p_cnt, align 4
  %ibc_c1 = call i32 @avm_add_mv_cand_w(ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %ibc_c0, i32 %max_cnt, i32 %ibc_r, i32 %ibc_c, i32 %weight, ptr %p_pr, i32 16)
  store i32 %ibc_c1, ptr %p_cnt, align 4
  ret void

chk_inter_mi:
  %is_i = and i32 %fl, 1
  %z = icmp eq i32 %is_i, 0
  br i1 %z, label %exit, label %chk_ref
chk_ref:
  %nref0 = lshr i32 %fl, 2
  %nref = and i32 %nref0, 15
  %p1 = getelementptr inbounds i16, ptr %p, i64 2
  %p2 = getelementptr inbounds i16, ptr %p, i64 3
  %mvr16 = load i16, ptr %p1, align 2
  %mvc16 = load i16, ptr %p2, align 2
  %mvr = sext i16 %mvr16 to i32
  %mvc = sext i16 %mvc16 to i32
  %n_cp0 = and i32 %fl, 1024
  %n_cp  = icmp ne i32 %n_cp0, 0
  %nb_m0 = and i32 %fl, 192
  %nb_gm0 = icmp eq i32 %nb_m0, 64
  %nb_bw0 = lshr i32 %fl, 16
  %nb_bw  = and i32 %nb_bw0, 63
  %nb_bh0 = lshr i32 %fl, 24
  %nb_bh  = and i32 %nb_bh0, 63
  %nb_b1  = icmp sgt i32 %nb_bw, 1
  %nb_b2  = icmp sgt i32 %nb_bh, 1
  %nb_b12 = and i1 %nb_b1, %nb_b2
  %nb_is_gmv = and i1 %nb_gm0, %nb_b12
  %n_ref1   = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %nr, i32 %nc)
  %same0    = icmp eq i32 %nref, %ref_frame
  %nb_is_tip = icmp eq i32 %nref, 7
  %cur_lt7   = icmp slt i32 %ref_frame, 7
  %do_tip_spc = and i1 %nb_is_tip, %cur_lt7
  br i1 %do_tip_spc, label %nb_tip_spc, label %chk_same0

nb_tip_spc:
  %nt_ty_p = alloca i32, align 4
  %nt_tx_p = alloca i32, align 4
  call void @avm_tip_nb_tmv(ptr %ictx, i32 %nr, i32 %nc, i32 %nb_bw, i32 %nb_bh, ptr %nt_ty_p, ptr %nt_tx_p)
  %nt_ty = load i32, ptr %nt_ty_p, align 4
  %nt_tx = load i32, ptr %nt_tx_p, align 4
  %nt_rf64 = zext i32 %ref_frame to i64
  %p_nt_cd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %nt_rf64
  %nt_cd   = load i32, ptr %p_nt_cd, align 4
  br label %nt_lp

nt_lp:
  %nti = phi i32 [ 0, %nb_tip_spc ], [ %ntin, %nt_nxt ]
  %ntd = icmp sge i32 %nti, 2
  br i1 %ntd, label %exit, label %nt_bd

nt_bd:
  %nti64 = zext i32 %nti to i64
  %nt_r_off = add i64 4, %nti64
  %nt_s_off = add i64 6, %nti64
  %p_ntr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 %nt_r_off
  %p_nts = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 %nt_s_off
  %nt_r  = load i32, ptr %p_ntr, align 4
  %nt_sf = load i32, ptr %p_nts, align 4
  %nt_vld = icmp sge i32 %nt_r, 0
  br i1 %nt_vld, label %nt_do, label %nt_nxt

nt_do:
  %nt_sy = call i32 @avm_tip_scale_tmv(i32 %nt_ty, i32 %nt_sf)
  %nt_sx = call i32 @avm_tip_scale_tmv(i32 %nt_tx, i32 %nt_sf)
  %nt_cy0 = add i32 %nt_sy, %mvr
  %nt_cx0 = add i32 %nt_sx, %mvc
  %nt_cy1 = call i32 @llvm.smax.i32(i32 %nt_cy0, i32 -65535)
  %nt_cy  = call i32 @llvm.smin.i32(i32 %nt_cy1, i32 65535)
  %nt_cx1 = call i32 @llvm.smax.i32(i32 %nt_cx0, i32 -65535)
  %nt_cx  = call i32 @llvm.smin.i32(i32 %nt_cx1, i32 65535)
  %nt_eq  = icmp eq i32 %nt_r, %ref_frame
  br i1 %nt_eq, label %nt_add_pri, label %nt_chk_der

nt_add_pri:
  %nt_cnt = load i32, ptr %p_cnt, align 4
  %nt_cnt_n = call i32 @avm_add_mv_cand_w(ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %nt_cnt, i32 %max_cnt, i32 %nt_cy, i32 %nt_cx, i32 %weight, ptr %p_pr, i32 16)
  store i32 %nt_cnt_n, ptr %p_cnt, align 4
  %nt_app = icmp sgt i32 %nt_cnt_n, %nt_cnt
  br i1 %nt_app, label %nt_st_xy, label %nt_nxt
nt_st_xy:
  %nt_cnt64 = zext i32 %nt_cnt to i64
  %p_nt_xy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 164, i64 %nt_cnt64
  store i32 %xy_pack, ptr %p_nt_xy, align 4
  br label %nt_nxt

nt_chk_der:
  ; Check mvtj-spc first (dav2d refmvs.c:268-300)
  %p_nt_use = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  %nt_use   = load i32, ptr %p_nt_use, align 4
  %p_nt_mta = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 155
  %nt_mta   = load i32, ptr %p_nt_mta, align 4
  %p_nt_tj  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  %nt_tj    = load ptr, ptr %p_nt_tj, align 8
  %nt_tj0   = icmp ne i32 %nt_use, 0
  %nt_tj1   = icmp ne i32 %nt_mta, 0
  %nt_tj2   = icmp ne ptr %nt_tj, null
  %nt_tja   = and i1 %nt_tj0, %nt_tj1
  %nt_tjb   = and i1 %nt_tja, %nt_tj2
  br i1 %nt_tjb, label %nt_chk_tj_vld, label %nt_chk_lnr
nt_chk_tj_vld:
  %p_nt_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_nt_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %nt_iw8   = load i32, ptr %p_nt_iw8, align 4
  %nt_ih8   = load i32, ptr %p_nt_ih8, align 4
  %nt_tot8  = mul i32 %nt_iw8, %nt_ih8
  %nt_co0   = mul i32 %ref_frame, %nt_tot8
  %nt_co    = add i32 %nt_co0, %b8x8
  %nt_co64  = zext i32 %nt_co to i64
  %p_nt_c   = getelementptr inbounds i32, ptr %nt_tj, i64 %nt_co64
  %nt_cv    = load i32, ptr %p_nt_c, align 4
  %nt_ao0   = mul i32 %nt_r, %nt_tot8
  %nt_ao    = add i32 %nt_ao0, %b8x8
  %nt_ao64  = zext i32 %nt_ao to i64
  %p_nt_a   = getelementptr inbounds i32, ptr %nt_tj, i64 %nt_ao64
  %nt_av    = load i32, ptr %p_nt_a, align 4
  %nt_cv_ok = icmp ne i32 %nt_cv, -2147483648
  %nt_av_ok = icmp ne i32 %nt_av, -2147483648
  %nt_ca_ok = and i1 %nt_cv_ok, %nt_av_ok
  br i1 %nt_ca_ok, label %nt_add_mvtj, label %nt_chk_lnr
nt_add_mvtj:
  %p_nt_cy = getelementptr inbounds i16, ptr %p_nt_c, i64 0
  %p_nt_cx = getelementptr inbounds i16, ptr %p_nt_c, i64 1
  %p_nt_ay = getelementptr inbounds i16, ptr %p_nt_a, i64 0
  %p_nt_ax = getelementptr inbounds i16, ptr %p_nt_a, i64 1
  %nt_cy16 = load i16, ptr %p_nt_cy, align 2
  %nt_cx16 = load i16, ptr %p_nt_cx, align 2
  %nt_ay16 = load i16, ptr %p_nt_ay, align 2
  %nt_ax16 = load i16, ptr %p_nt_ax, align 2
  %nt_tcy  = sext i16 %nt_cy16 to i32
  %nt_tcx  = sext i16 %nt_cx16 to i32
  %nt_tay  = sext i16 %nt_ay16 to i32
  %nt_tax  = sext i16 %nt_ax16 to i32
  %nt_my0  = add i32 %nt_cy, %nt_tcy
  %nt_my1  = sub i32 %nt_my0, %nt_tay
  %nt_mx0  = add i32 %nt_cx, %nt_tcx
  %nt_mx1  = sub i32 %nt_mx0, %nt_tax
  %nt_my2  = call i32 @llvm.smax.i32(i32 %nt_my1, i32 -65535)
  %nt_my   = call i32 @llvm.smin.i32(i32 %nt_my2, i32 65535)
  %nt_mx2  = call i32 @llvm.smax.i32(i32 %nt_mx1, i32 -65535)
  %nt_mx   = call i32 @llvm.smin.i32(i32 %nt_mx2, i32 65535)
  %nt_dc_t = load i32, ptr %p_dcnt, align 4
  %nt_dcn_t = call i32 @avm_add_mv_cand(ptr %dstk_r, ptr %dstk_c, i32 %nt_dc_t, i32 4, i32 %nt_my, i32 %nt_mx, ptr %p_dpr, i32 2)
  store i32 %nt_dcn_t, ptr %p_dcnt, align 4
  br label %nt_nxt
nt_chk_lnr:
  %nt_r64 = zext i32 %nt_r to i64
  %p_nt_rd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %nt_r64
  %nt_rd   = load i32, ptr %p_nt_rd, align 4
  %nt_xor  = xor i32 %nt_cd, %nt_rd
  %nt_ss   = icmp sge i32 %nt_xor, 0
  %nt_cnz  = icmp ne i32 %nt_cd, 0
  %nt_rnz  = icmp ne i32 %nt_rd, 0
  %nt_ok0  = and i1 %nt_ss, %nt_cnz
  %nt_ok   = and i1 %nt_ok0, %nt_rnz
  br i1 %nt_ok, label %nt_add_der, label %nt_nxt

nt_add_der:
  %nt_acd = call i32 @llvm.abs.i32(i32 %nt_cd, i1 false)
  %nt_ard = call i32 @llvm.abs.i32(i32 %nt_rd, i1 false)
  %nt_dy  = call i32 @avm_scale_mv_comp(i32 %nt_cy, i32 %nt_acd, i32 %nt_ard)
  %nt_dx  = call i32 @avm_scale_mv_comp(i32 %nt_cx, i32 %nt_acd, i32 %nt_ard)
  %nt_dc  = load i32, ptr %p_dcnt, align 4
  %nt_dcn = call i32 @avm_add_mv_cand(ptr %dstk_r, ptr %dstk_c, i32 %nt_dc, i32 4, i32 %nt_dy, i32 %nt_dx, ptr %p_dpr, i32 2)
  store i32 %nt_dcn, ptr %p_dcnt, align 4
  br label %nt_nxt

nt_nxt:
  %ntin = add nuw nsw i32 %nti, 1
  br label %nt_lp

chk_same0:
  %cur_is_tip = icmp eq i32 %ref_frame, 7
  %do_tip2 = and i1 %cur_is_tip, %n_cp
  br i1 %do_tip2, label %nb_tip2_spc, label %chk_same0_go

nb_tip2_spc:
  %p_t2r0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_t2r1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %t2_r0  = load i32, ptr %p_t2r0, align 4
  %t2_r1  = load i32, ptr %p_t2r1, align 4
  %t2_m0  = icmp eq i32 %t2_r0, %nref
  %t2_m1  = icmp eq i32 %t2_r1, %n_ref1
  %t2_ok  = and i1 %t2_m0, %t2_m1
  br i1 %t2_ok, label %nb_tip2_do, label %exit

nb_tip2_do:
  %t2_pm1 = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %nr, i32 %nc)
  %t2_pm1c = getelementptr inbounds i16, ptr %t2_pm1, i64 1
  %t2_m1r16 = load i16, ptr %t2_pm1, align 2
  %t2_m1c16 = load i16, ptr %t2_pm1c, align 2
  %t2_m1r = sext i16 %t2_m1r16 to i32
  %t2_m1c = sext i16 %t2_m1c16 to i32
  %t2_idy = sub i32 %mvr, %t2_m1r
  %t2_idx = sub i32 %mvc, %t2_m1c
  %p_t2sf = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 6
  %t2_sf0 = load i32, ptr %p_t2sf, align 4
  %t2_ody = call i32 @avm_tip_scale_tmv(i32 %t2_idy, i32 %t2_sf0)
  %t2_odx = call i32 @avm_tip_scale_tmv(i32 %t2_idx, i32 %t2_sf0)
  %t2_cy0 = sub i32 %mvr, %t2_ody
  %t2_cx0 = sub i32 %mvc, %t2_odx
  %t2_cy1 = call i32 @llvm.smax.i32(i32 %t2_cy0, i32 -65535)
  %t2_cy  = call i32 @llvm.smin.i32(i32 %t2_cy1, i32 65535)
  %t2_cx1 = call i32 @llvm.smax.i32(i32 %t2_cx0, i32 -65535)
  %t2_cx  = call i32 @llvm.smin.i32(i32 %t2_cx1, i32 65535)
  %t2_dc  = load i32, ptr %p_dcnt, align 4
  %t2_dcn = call i32 @avm_add_mv_cand(ptr %dstk_r, ptr %dstk_c, i32 %t2_dc, i32 4, i32 %t2_cy, i32 %t2_cx, ptr %p_dpr, i32 2)
  store i32 %t2_dcn, ptr %p_dcnt, align 4
  ret void

chk_same0_go:
  %p_s_use = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  %s_use   = load i32, ptr %p_s_use, align 4
  %p_s_mta = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 155
  %s_mta   = load i32, ptr %p_s_mta, align 4
  %p_s_tj  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  %s_tj    = load ptr, ptr %p_s_tj, align 8
  %p_s_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_s_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %s_iw8   = load i32, ptr %p_s_iw8, align 4
  %s_ih8   = load i32, ptr %p_s_ih8, align 4
  %s_tot8  = mul i32 %s_iw8, %s_ih8
  %s_tj0   = icmp ne i32 %s_use, 0
  %s_tj1   = icmp ne i32 %s_mta, 0
  %s_tj2   = icmp ne ptr %s_tj, null
  %s_tj3   = icmp ult i32 %ref_frame, 7
  %s_tja   = and i1 %s_tj0, %s_tj1
  %s_tjb   = and i1 %s_tja, %s_tj2
  %s_tj_en = and i1 %s_tjb, %s_tj3
  br label %sngl_lp

sngl_lp:
  %si = phi i32 [ 0, %chk_same0_go ], [ 1, %sngl_nxt ]
  %is_s0 = icmp eq i32 %si, 0
  br i1 %is_s0, label %sngl_bd, label %sngl_ld1

sngl_ld1:
  %pm1_l = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %nr, i32 %nc)
  %pm1_lc = getelementptr inbounds i16, ptr %pm1_l, i64 1
  %m1r16_l = load i16, ptr %pm1_l, align 2
  %m1c16_l = load i16, ptr %pm1_lc, align 2
  %m1r_l = sext i16 %m1r16_l to i32
  %m1c_l = sext i16 %m1c16_l to i32
  br label %sngl_bd

sngl_bd:
  %rn_c = phi i32 [ %nref, %sngl_lp ], [ %n_ref1, %sngl_ld1 ]
  %bm_r = phi i32 [ %mvr, %sngl_lp ], [ %m1r_l, %sngl_ld1 ]
  %bm_c = phi i32 [ %mvc, %sngl_lp ], [ %m1c_l, %sngl_ld1 ]
  %rn_lt0 = icmp slt i32 %rn_c, 0
  br i1 %rn_lt0, label %sngl_nxt, label %sngl_chk_same

sngl_chk_same:
  %same_rn = icmp eq i32 %rn_c, %ref_frame
  br i1 %same_rn, label %add_pri_s, label %chk_mvtj_s

add_pri_s:
  %pr_r = select i1 %nb_is_gmv, i32 %gmv_r, i32 %bm_r
  %pr_c = select i1 %nb_is_gmv, i32 %gmv_c, i32 %bm_c
  %cnt = load i32, ptr %p_cnt, align 4
  %cnt_n = call i32 @avm_add_mv_cand_w(ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %cnt, i32 %max_cnt, i32 %pr_r, i32 %pr_c, i32 %weight, ptr %p_pr, i32 16)
  store i32 %cnt_n, ptr %p_cnt, align 4
  %s_app = icmp sgt i32 %cnt_n, %cnt
  br i1 %s_app, label %s_st_xy, label %sngl_nxt
s_st_xy:
  %s_cnt64 = zext i32 %cnt to i64
  %p_s_xy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 164, i64 %s_cnt64
  store i32 %xy_pack, ptr %p_s_xy, align 4
  br label %sngl_nxt

chk_mvtj_s:
  %rn_lt7 = icmp ult i32 %rn_c, 7
  %do_stj = and i1 %s_tj_en, %rn_lt7
  br i1 %do_stj, label %chk_mvtj_sv, label %add_der

chk_mvtj_sv:
  %s_co0 = mul i32 %ref_frame, %s_tot8
  %s_co  = add i32 %s_co0, %b8x8
  %s_co64 = zext i32 %s_co to i64
  %p_s_c = getelementptr inbounds i32, ptr %s_tj, i64 %s_co64
  %s_cv  = load i32, ptr %p_s_c, align 4
  %s_ao0 = mul i32 %rn_c, %s_tot8
  %s_ao  = add i32 %s_ao0, %b8x8
  %s_ao64 = zext i32 %s_ao to i64
  %p_s_a = getelementptr inbounds i32, ptr %s_tj, i64 %s_ao64
  %s_av  = load i32, ptr %p_s_a, align 4
  %s_cv_ok = icmp ne i32 %s_cv, -2147483648
  %s_av_ok = icmp ne i32 %s_av, -2147483648
  %s_ca_ok = and i1 %s_cv_ok, %s_av_ok
  br i1 %s_ca_ok, label %add_mvtj_s, label %add_der

add_mvtj_s:
  %p_s_cy = getelementptr inbounds i16, ptr %p_s_c, i64 0
  %p_s_cx = getelementptr inbounds i16, ptr %p_s_c, i64 1
  %p_s_ay = getelementptr inbounds i16, ptr %p_s_a, i64 0
  %p_s_ax = getelementptr inbounds i16, ptr %p_s_a, i64 1
  %s_cy16 = load i16, ptr %p_s_cy, align 2
  %s_cx16 = load i16, ptr %p_s_cx, align 2
  %s_ay16 = load i16, ptr %p_s_ay, align 2
  %s_ax16 = load i16, ptr %p_s_ax, align 2
  %s_cy   = sext i16 %s_cy16 to i32
  %s_cx   = sext i16 %s_cx16 to i32
  %s_ay   = sext i16 %s_ay16 to i32
  %s_ax   = sext i16 %s_ax16 to i32
  %s_my0  = add i32 %bm_r, %s_cy
  %s_my1  = sub i32 %s_my0, %s_ay
  %s_mx0  = add i32 %bm_c, %s_cx
  %s_mx1  = sub i32 %s_mx0, %s_ax
  %s_my2  = call i32 @llvm.smax.i32(i32 %s_my1, i32 -65535)
  %s_my   = call i32 @llvm.smin.i32(i32 %s_my2, i32 65535)
  %s_mx2  = call i32 @llvm.smax.i32(i32 %s_mx1, i32 -65535)
  %s_mx   = call i32 @llvm.smin.i32(i32 %s_mx2, i32 65535)
  %s_dc   = load i32, ptr %p_dcnt, align 4
  %s_dcn  = call i32 @avm_add_mv_cand(ptr %dstk_r, ptr %dstk_c, i32 %s_dc, i32 4, i32 %s_my, i32 %s_mx, ptr %p_dpr, i32 2)
  store i32 %s_dcn, ptr %p_dcnt, align 4
  br label %sngl_nxt

add_der:
  %rf_lt7 = icmp slt i32 %ref_frame, 7
  %both_lt7 = and i1 %rf_lt7, %rn_lt7
  br i1 %both_lt7, label %add_der_lt7, label %sngl_nxt
add_der_lt7:
  %rf64 = zext i32 %ref_frame to i64
  %nrf64 = zext i32 %rn_c to i64
  %p_cur_d = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %rf64
  %p_ref_d = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %nrf64
  %cur_d = load i32, ptr %p_cur_d, align 4
  %ref_d = load i32, ptr %p_ref_d, align 4
  %s_xor = xor i32 %cur_d, %ref_d
  %same_sgn = icmp sge i32 %s_xor, 0
  %cur_nz = icmp ne i32 %cur_d, 0
  %ref_nz = icmp ne i32 %ref_d, 0
  %ok_d0 = and i1 %same_sgn, %cur_nz
  %ok_d  = and i1 %ok_d0, %ref_nz
  br i1 %ok_d, label %add_der_go, label %sngl_nxt
add_der_go:
  %acur_d = call i32 @llvm.abs.i32(i32 %cur_d, i1 false)
  %aref_d = call i32 @llvm.abs.i32(i32 %ref_d, i1 false)
  %sr = call i32 @avm_scale_mv_comp(i32 %bm_r, i32 %acur_d, i32 %aref_d)
  %sc = call i32 @avm_scale_mv_comp(i32 %bm_c, i32 %acur_d, i32 %aref_d)
  %dcnt = load i32, ptr %p_dcnt, align 4
  %dcnt_n = call i32 @avm_add_mv_cand(ptr %dstk_r, ptr %dstk_c, i32 %dcnt, i32 4, i32 %sr, i32 %sc, ptr %p_dpr, i32 2)
  store i32 %dcnt_n, ptr %p_dcnt, align 4
  br label %sngl_nxt

sngl_nxt:
  %do_next_s = and i1 %is_s0, %n_cp
  br i1 %do_next_s, label %sngl_lp, label %exit
exit:
  ret void
}

; =============================================================================
; Normative AV2 History-Based Reference MV Bank (dav2d/src/refmvs.c)
; =============================================================================

define internal i1 @avm_rmvb_enabled(ptr %ictx) alwaysinline {
entry:
  %p_s18 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18   = load i32, ptr %p_s18, align 4
  %b0    = lshr i32 %s18, 30
  %b1    = and i32 %b0, 1
  %res   = icmp ne i32 %b1, 0
  ret i1 %res
}

define internal i32 @avm_rmvb_class(i32 %ref0, i32 %ref1) alwaysinline {
entry:
  %is_sngl = icmp slt i32 %ref1, 0
  br i1 %is_sngl, label %sngl, label %comp
sngl:
  %le5 = icmp sle i32 %ref0, 5
  %ge0 = icmp sge i32 %ref0, 0
  %ok_s = and i1 %ge0, %le5
  %cs = select i1 %ok_s, i32 %ref0, i32 8
  ret i32 %cs
comp:
  %r0z = icmp eq i32 %ref0, 0
  %r1ok = icmp sle i32 %ref1, 1
  %r1nn = icmp sge i32 %ref1, 0
  %ok_c0 = and i1 %r0z, %r1ok
  %ok_c = and i1 %ok_c0, %r1nn
  %c_cp = add i32 6, %ref1
  %cc = select i1 %ok_c, i32 %c_cp, i32 8
  ret i32 %cc
}

define internal void @avm_refmvs_bank_update(ptr %ictx, i32 %bw_mi, i32 %bh_mi, i32 %by4, i32 %bx4) {
entry:
  %p_sb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx = load i32, ptr %p_sb, align 4
  %bsh = add i32 %sbidx, 1
  %bsz = shl i32 1, %bsh
  %bszm = sub i32 %bsz, 1
  %sbsz = shl i32 16, %sbidx
  %sbm = sub i32 %sbsz, 1
  %yx = or i32 %by4, %bx4
  %in_sb = and i32 %yx, %sbm
  %at_sb = icmp eq i32 %in_sb, 0
  br i1 %at_sb, label %do_sb, label %chk_b64
do_sb:
  %w0 = ashr i32 %bw_mi, %bsh
  %h0 = ashr i32 %bh_mi, %bsh
  %w1 = call i32 @llvm.smax.i32(i32 1, i32 %w0)
  %h1 = call i32 @llvm.smax.i32(i32 1, i32 %h0)
  %w  = mul i32 %w1, %h1
  %rb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  %p_h1 = getelementptr inbounds i8, ptr %rb, i64 615
  store i8 0, ptr %p_h1, align 1
  %p_av = getelementptr inbounds i8, ptr %rb, i64 616
  %w4   = call i32 @llvm.smax.i32(i32 %w, i32 4)
  %w4_8 = trunc i32 %w4 to i8
  store i8 %w4_8, ptr %p_av, align 1
  ret void
chk_b64:
  %in_b64 = and i32 %yx, %bszm
  %at_b64 = icmp eq i32 %in_b64, 0
  br i1 %at_b64, label %do_b64, label %exit
do_b64:
  %wb0 = ashr i32 %bw_mi, %bsh
  %hb0 = ashr i32 %bh_mi, %bsh
  %wb1 = call i32 @llvm.smax.i32(i32 1, i32 %wb0)
  %hb1 = call i32 @llvm.smax.i32(i32 1, i32 %hb0)
  %wb  = mul i32 %wb1, %hb1
  %rb2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  %p_h1b = getelementptr inbounds i8, ptr %rb2, i64 615
  store i8 0, ptr %p_h1b, align 1
  %p_avb = getelementptr inbounds i8, ptr %rb2, i64 616
  %av_old8 = load i8, ptr %p_avb, align 1
  %av_old = zext i8 %av_old8 to i32
  %av_new = add i32 %av_old, %wb
  %av_new8 = trunc i32 %av_new to i8
  store i8 %av_new8, ptr %p_avb, align 1
  ret void
exit:
  ret void
}

define internal void @avm_refmvs_bank_insert(ptr %ictx, i32 %ref0, i32 %ref1,
                                             i32 %m0r, i32 %m0c, i32 %m1r, i32 %m1c, i32 %cwp_wt) {
entry:
  %rb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  %p_h0 = getelementptr inbounds i8, ptr %rb, i64 614
  %h0_8 = load i8, ptr %p_h0, align 1
  %h0_n = add i8 %h0_8, 1
  store i8 %h0_n, ptr %p_h0, align 1
  %c = call i32 @avm_rmvb_class(i32 %ref0, i32 %ref1)
  %c64 = zext i32 %c to i64
  %p_sz = getelementptr inbounds i8, ptr %rb, i64 596
  %psz_c = getelementptr inbounds i8, ptr %p_sz, i64 %c64
  %sz8 = load i8, ptr %psz_c, align 1
  %sz = zext i8 %sz8 to i32
  %p_ix = getelementptr inbounds i8, ptr %rb, i64 605
  %pix_c = getelementptr inbounds i8, ptr %p_ix, i64 %c64
  %ix8 = load i8, ptr %pix_c, align 1
  %ix = zext i8 %ix8 to i32
  %comp_b = icmp sge i32 %ref1, 0
  %r0_m = and i32 %ref0, 255
  %r1_s = shl i32 %ref1, 8
  %rpair = or i32 %r0_m, %r1_s
  %rpair16 = trunc i32 %rpair to i16
  %is_c8 = icmp eq i32 %c, 8
  %ge_c6 = icmp sge i32 %c, 6
  br label %find_lp

find_lp:
  %n = phi i32 [ 0, %entry ], [ %n_next, %find_next ]
  %done_f = icmp sge i32 %n, %sz
  br i1 %done_f, label %not_found, label %find_chk
find_chk:
  %ix_n = add i32 %ix, %n
  %i = and i32 %ix_n, 3
  %i64 = zext i32 %i to i64
  br i1 %is_c8, label %chk_rp, label %chk_mv
chk_rp:
  %rp_off = shl i64 %i64, 1
  %p_rp = getelementptr inbounds i8, ptr %rb, i64 588
  %prp_i = getelementptr inbounds i8, ptr %p_rp, i64 %rp_off
  %rpv = load i16, ptr %prp_i, align 1
  %rp_eq = icmp eq i16 %rpv, %rpair16
  br i1 %rp_eq, label %chk_mv, label %find_next
chk_mv:
  %ci0 = shl i32 %c, 2
  %ci  = add i32 %ci0, %i
  %mv_b = shl i32 %ci, 4
  %mv_b64 = zext i32 %mv_b to i64
  %pmv = getelementptr inbounds i8, ptr %rb, i64 %mv_b64
  %pm0c = getelementptr inbounds i8, ptr %pmv, i64 4
  %em0r = load i32, ptr %pmv, align 1
  %em0c = load i32, ptr %pm0c, align 1
  %eq0r = icmp eq i32 %em0r, %m0r
  %eq0c = icmp eq i32 %em0c, %m0c
  %eq0  = and i1 %eq0r, %eq0c
  br i1 %eq0, label %chk_mv1, label %find_next
chk_mv1:
  br i1 %comp_b, label %chk_mv1_cmp, label %found
chk_mv1_cmp:
  %pm1r = getelementptr inbounds i8, ptr %pmv, i64 8
  %pm1c = getelementptr inbounds i8, ptr %pmv, i64 12
  %em1r = load i32, ptr %pm1r, align 1
  %em1c = load i32, ptr %pm1c, align 1
  %eq1r = icmp eq i32 %em1r, %m1r
  %eq1c = icmp eq i32 %em1c, %m1c
  %eq1  = and i1 %eq1r, %eq1c
  br i1 %eq1, label %found, label %find_next
find_next:
  %n_next = add nuw nsw i32 %n, 1
  br label %find_lp

found:
  %sz_is4 = icmp eq i32 %sz, 4
  %ixm1 = sub i32 %ix, 1
  %to4  = and i32 %ixm1, 3
  %szm1 = sub i32 %sz, 1
  %to   = select i1 %sz_is4, i32 %to4, i32 %szm1
  %from = and i32 %ix_n, 3
  %need_rot = icmp ne i32 %from, %to
  br i1 %need_rot, label %rot_init, label %ret_ok
rot_init:
  %f_ci0 = shl i32 %c, 2
  %f_ci  = add i32 %f_ci0, %from
  %f_mvb = shl i32 %f_ci, 4
  %f_mvb64 = zext i32 %f_mvb to i64
  %pfmv = getelementptr inbounds i8, ptr %rb, i64 %f_mvb64
  %pf_0r = load i32, ptr %pfmv, align 1
  %pf_0c_p = getelementptr inbounds i8, ptr %pfmv, i64 4
  %pf_0c = load i32, ptr %pf_0c_p, align 1
  %pf_1r_p = getelementptr inbounds i8, ptr %pfmv, i64 8
  %pf_1r = load i32, ptr %pf_1r_p, align 1
  %pf_1c_p = getelementptr inbounds i8, ptr %pfmv, i64 12
  %pf_1c = load i32, ptr %pf_1c_p, align 1
  %f_rp_o = shl i32 %from, 1
  %f_rp_o64 = zext i32 %f_rp_o to i64
  %p_rp_b = getelementptr inbounds i8, ptr %rb, i64 588
  %pf_rp_p = getelementptr inbounds i8, ptr %p_rp_b, i64 %f_rp_o64
  %pf_rp = load i16, ptr %pf_rp_p, align 1
  %cm6_r = call i32 @llvm.smax.i32(i32 0, i32 %c)
  %cm6_0 = sub i32 %cm6_r, 6
  %cm6   = call i32 @llvm.smax.i32(i32 0, i32 %cm6_0)
  %cwp_ro = shl i32 %cm6, 2
  %cwp_fo = add i32 %cwp_ro, %from
  %cwp_fo64 = zext i32 %cwp_fo to i64
  %p_cwp_b = getelementptr inbounds i8, ptr %rb, i64 576
  %pf_cwp_p = getelementptr inbounds i8, ptr %p_cwp_b, i64 %cwp_fo64
  %pf_cwp = load i8, ptr %pf_cwp_p, align 1
  br label %rot_lp
rot_lp:
  %n1 = phi i32 [ %from, %rot_init ], [ %n2, %rot_chk_cwp ], [ %n2, %rot_cwp ]
  %rot_done = icmp eq i32 %n1, %to
  br i1 %rot_done, label %rot_tail, label %rot_body
rot_body:
  %n2_raw = add i32 %n1, 1
  %n2 = and i32 %n2_raw, 3
  %n1_ci = add i32 %f_ci0, %n1
  %n2_ci = add i32 %f_ci0, %n2
  %n1_mvb64 = zext i32 %n1_ci to i64
  %n2_mvb64 = zext i32 %n2_ci to i64
  %n1_off = shl i64 %n1_mvb64, 4
  %n2_off = shl i64 %n2_mvb64, 4
  %pn1_mv = getelementptr inbounds i8, ptr %rb, i64 %n1_off
  %pn2_mv = getelementptr inbounds i8, ptr %rb, i64 %n2_off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pn1_mv, ptr align 1 %pn2_mv, i64 16, i1 false)
  br i1 %is_c8, label %rot_rp, label %rot_chk_cwp
rot_rp:
  %n1_64  = zext i32 %n1 to i64
  %n2_64  = zext i32 %n2 to i64
  %n1_rpo = shl i64 %n1_64, 1
  %n2_rpo = shl i64 %n2_64, 1
  %pn1_rp = getelementptr inbounds i8, ptr %p_rp_b, i64 %n1_rpo
  %pn2_rp = getelementptr inbounds i8, ptr %p_rp_b, i64 %n2_rpo
  %rp_n2v = load i16, ptr %pn2_rp, align 1
  store i16 %rp_n2v, ptr %pn1_rp, align 1
  br label %rot_chk_cwp
rot_chk_cwp:
  br i1 %ge_c6, label %rot_cwp, label %rot_lp
rot_cwp:
  %n1_cwpo = add i32 %cwp_ro, %n1
  %n2_cwpo = add i32 %cwp_ro, %n2
  %n1_cwpo64 = zext i32 %n1_cwpo to i64
  %n2_cwpo64 = zext i32 %n2_cwpo to i64
  %pn1_cwp = getelementptr inbounds i8, ptr %p_cwp_b, i64 %n1_cwpo64
  %pn2_cwp = getelementptr inbounds i8, ptr %p_cwp_b, i64 %n2_cwpo64
  %cwp_n2v = load i8, ptr %pn2_cwp, align 1
  store i8 %cwp_n2v, ptr %pn1_cwp, align 1
  br label %rot_lp
rot_tail:
  %t_ci = add i32 %f_ci0, %to
  %t_mvb = shl i32 %t_ci, 4
  %t_mvb64 = zext i32 %t_mvb to i64
  %ptmv = getelementptr inbounds i8, ptr %rb, i64 %t_mvb64
  store i32 %pf_0r, ptr %ptmv, align 1
  %pt_0c = getelementptr inbounds i8, ptr %ptmv, i64 4
  store i32 %pf_0c, ptr %pt_0c, align 1
  %pt_1r = getelementptr inbounds i8, ptr %ptmv, i64 8
  store i32 %pf_1r, ptr %pt_1r, align 1
  %pt_1c = getelementptr inbounds i8, ptr %ptmv, i64 12
  store i32 %pf_1c, ptr %pt_1c, align 1
  br i1 %is_c8, label %rot_tail_rp, label %rot_tail_chk_cwp
rot_tail_rp:
  %to_64   = zext i32 %to to i64
  %t_rpo64 = shl i64 %to_64, 1
  %pt_rp = getelementptr inbounds i8, ptr %p_rp_b, i64 %t_rpo64
  store i16 %pf_rp, ptr %pt_rp, align 1
  br label %rot_tail_chk_cwp
rot_tail_chk_cwp:
  br i1 %ge_c6, label %rot_tail_cwp, label %ret_ok
rot_tail_cwp:
  %t_cwpo = add i32 %cwp_ro, %to
  %t_cwpo64 = zext i32 %t_cwpo to i64
  %pt_cwp = getelementptr inbounds i8, ptr %p_cwp_b, i64 %t_cwpo64
  store i8 %pf_cwp, ptr %pt_cwp, align 1
  br label %ret_ok

not_found:
  %nf_sz4 = icmp eq i32 %sz, 4
  br i1 %nf_sz4, label %nf_ring, label %nf_grow
nf_ring:
  %tgt_r = and i32 %ix, 3
  %ix_inc = add i8 %ix8, 1
  store i8 %ix_inc, ptr %pix_c, align 1
  br label %nf_store
nf_grow:
  %sz_inc = add i8 %sz8, 1
  store i8 %sz_inc, ptr %psz_c, align 1
  br label %nf_store
nf_store:
  %tgt = phi i32 [ %tgt_r, %nf_ring ], [ %sz, %nf_grow ]
  %s_ci0 = shl i32 %c, 2
  %s_ci  = add i32 %s_ci0, %tgt
  %s_mvb = shl i32 %s_ci, 4
  %s_mvb64 = zext i32 %s_mvb to i64
  %psmv = getelementptr inbounds i8, ptr %rb, i64 %s_mvb64
  store i32 %m0r, ptr %psmv, align 1
  %ps0c = getelementptr inbounds i8, ptr %psmv, i64 4
  store i32 %m0c, ptr %ps0c, align 1
  %ps1r = getelementptr inbounds i8, ptr %psmv, i64 8
  store i32 %m1r, ptr %ps1r, align 1
  %ps1c = getelementptr inbounds i8, ptr %psmv, i64 12
  store i32 %m1c, ptr %ps1c, align 1
  br i1 %is_c8, label %nf_rp, label %nf_chk_cwp
nf_rp:
  %s_rpo = shl i32 %tgt, 1
  %s_rpo64 = zext i32 %s_rpo to i64
  %p_srpb = getelementptr inbounds i8, ptr %rb, i64 588
  %ps_rp = getelementptr inbounds i8, ptr %p_srpb, i64 %s_rpo64
  store i16 %rpair16, ptr %ps_rp, align 1
  br label %nf_chk_cwp
nf_chk_cwp:
  br i1 %comp_b, label %nf_cwp, label %ret_ok
nf_cwp:
  %s_cm6 = sub i32 %c, 6
  %s_cwpro = shl i32 %s_cm6, 2
  %s_cwpo = add i32 %s_cwpro, %tgt
  %s_cwpo64 = zext i32 %s_cwpo to i64
  %p_scwpb = getelementptr inbounds i8, ptr %rb, i64 576
  %ps_cwp = getelementptr inbounds i8, ptr %p_scwpb, i64 %s_cwpo64
  %cwp8 = trunc i32 %cwp_wt to i8
  store i8 %cwp8, ptr %ps_cwp, align 1
  br label %ret_ok

ret_ok:
  ret void
}

define internal void @avm_refmvs_bank_add(ptr %ictx, i32 %bw_mi, i32 %bh_mi, i32 %by4, i32 %bx4,
                                          i32 %ref0, i32 %ref1, i32 %m0r, i32 %m0c, i32 %m1r, i32 %m1c, i32 %cwp_wt) {
entry:
  %en = call i1 @avm_rmvb_enabled(ptr %ictx)
  br i1 %en, label %do_add, label %exit
do_add:
  call void @avm_refmvs_bank_update(ptr %ictx, i32 %bw_mi, i32 %bh_mi, i32 %by4, i32 %bx4)
  %rb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  %p_h0 = getelementptr inbounds i8, ptr %rb, i64 614
  %p_h1 = getelementptr inbounds i8, ptr %rb, i64 615
  %p_av = getelementptr inbounds i8, ptr %rb, i64 616
  %h0_8 = load i8, ptr %p_h0, align 1
  %h1_8 = load i8, ptr %p_h1, align 1
  %av_8 = load i8, ptr %p_av, align 1
  %h0 = zext i8 %h0_8 to i32
  %h1 = zext i8 %h1_8 to i32
  %av = zext i8 %av_8 to i32
  %f0 = icmp sge i32 %h0, 64
  %f1 = icmp sge i32 %h1, 16
  %f2 = icmp eq i32 %av, 0
  %f01 = or i1 %f0, %f1
  %full = or i1 %f01, %f2
  br i1 %full, label %exit, label %ins
ins:
  %h1_n = add i8 %h1_8, 1
  %av_n = sub i8 %av_8, 1
  store i8 %h1_n, ptr %p_h1, align 1
  store i8 %av_n, ptr %p_av, align 1
  call void @avm_refmvs_bank_insert(ptr %ictx, i32 %ref0, i32 %ref1, i32 %m0r, i32 %m0c, i32 %m1r, i32 %m1c, i32 %cwp_wt)
  ret void
exit:
  ret void
}

define internal void @avm_warp_fill_slot(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i8 %slot) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_sb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx = load i32, ptr %p_sb, align 4
  %sbsz = shl i32 16, %sbidx
  %sbmsk = sub i32 %sbsz, 1
  %er0 = add i32 %mi_row, %bh_mi
  %ec0 = add i32 %mi_col, %bw_mi
  %er = call i32 @llvm.smin.i32(i32 %er0, i32 %mir)
  %ec = call i32 @llvm.smin.i32(i32 %ec0, i32 %mic)
  %p_wr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 139
  %p_wra = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 140
  %p_w2a = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144
  %sb_sh = add i32 4, %sbidx
  br label %r_lp
r_lp:
  %r = phi i32 [ %mi_row, %entry ], [ %r_n, %r_next ]
  %rd = icmp slt i32 %r, %er
  br i1 %rd, label %r_body, label %exit
r_body:
  %rm63 = and i32 %r, 63
  %ro = shl i32 %rm63, 7
  %r_mod = and i32 %r, %sbmsk
  %is_bot = icmp eq i32 %r_mod, %sbmsk
  %r_par0 = lshr i32 %r, %sb_sh
  %r_par = and i32 %r_par0, 1
  %r_par64 = zext i32 %r_par to i64
  br label %c_lp
c_lp:
  %c = phi i32 [ %mi_col, %r_body ], [ %c_n, %c_next ]
  %cd = icmp slt i32 %c, %ec
  br i1 %cd, label %c_body, label %r_next
c_body:
  %cm127 = and i32 %c, 127
  %idx_r = add i32 %ro, %cm127
  %idx_r64 = zext i32 %idx_r to i64
  %pw = getelementptr inbounds i8, ptr %p_wr, i64 %idx_r64
  store i8 %slot, ptr %pw, align 1
  br i1 %is_bot, label %wr_ra, label %c_next
wr_ra:
  %c_shr1 = ashr i32 %c, 1
  %c_shr64 = zext i32 %c_shr1 to i64
  %pra = getelementptr inbounds i8, ptr %p_wra, i64 %c_shr64
  store i8 %slot, ptr %pra, align 1
  %c_even = and i32 %c, 1
  %is_ev = icmp eq i32 %c_even, 0
  br i1 %is_ev, label %wr_ra2, label %c_next
wr_ra2:
  %pw2a = getelementptr inbounds [2 x [2048 x i8]], ptr %p_w2a, i64 0, i64 %r_par64, i64 %c_shr64
  store i8 %slot, ptr %pw2a, align 1
  br label %c_next
c_next:
  %c_n = add nuw nsw i32 %c, 1
  br label %c_lp
r_next:
  %r_n = add nuw nsw i32 %r, 1
  br label %r_lp
exit:
  ret void
}

define internal void @avm_mi_fill_orig(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_sb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx = load i32, ptr %p_sb, align 4
  %sbsz = shl i32 16, %sbidx
  %sbmsk = sub i32 %sbsz, 1
  %sb_sh = add i32 4, %sbidx
  %er0 = add i32 %mi_row, %bh_mi
  %ec0 = add i32 %mi_col, %bw_mi
  %er = call i32 @llvm.smin.i32(i32 %er0, i32 %mir)
  %ec = call i32 @llvm.smin.i32(i32 %ec0, i32 %mic)
  %mc16 = and i32 %mi_col, 65535
  %mr16 = shl i32 %mi_row, 16
  %pk = or i32 %mc16, %mr16
  %p_mor = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 142
  %p_mra = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143
  br label %r_lp
r_lp:
  %r = phi i32 [ %mi_row, %entry ], [ %r_n, %r_next ]
  %rd = icmp slt i32 %r, %er
  br i1 %rd, label %r_body, label %exit
r_body:
  %rm63 = and i32 %r, 63
  %ro = shl i32 %rm63, 7
  %r_mod = and i32 %r, %sbmsk
  %is_bot = icmp eq i32 %r_mod, %sbmsk
  %r_par0 = lshr i32 %r, %sb_sh
  %r_par = and i32 %r_par0, 1
  %r_par64 = zext i32 %r_par to i64
  br label %c_lp
c_lp:
  %c = phi i32 [ %mi_col, %r_body ], [ %c_n, %c_next ]
  %cd = icmp slt i32 %c, %ec
  br i1 %cd, label %c_body, label %r_next
c_body:
  %cm127 = and i32 %c, 127
  %idx_r = add i32 %ro, %cm127
  %idx_r64 = zext i32 %idx_r to i64
  %pm = getelementptr inbounds [8192 x i32], ptr %p_mor, i64 0, i64 %idx_r64
  store i32 %pk, ptr %pm, align 4
  %c_ev0 = and i32 %c, 1
  %c_ev = icmp eq i32 %c_ev0, 0
  %do_ra = and i1 %is_bot, %c_ev
  br i1 %do_ra, label %wr_ra, label %c_next
wr_ra:
  %c_shr1 = ashr i32 %c, 1
  %c_shr64 = zext i32 %c_shr1 to i64
  %pra = getelementptr inbounds [2 x [2048 x i32]], ptr %p_mra, i64 0, i64 %r_par64, i64 %c_shr64
  store i32 %pk, ptr %pra, align 4
  br label %c_next
c_next:
  %c_n = add nuw nsw i32 %c, 1
  br label %c_lp
r_next:
  %r_n = add nuw nsw i32 %r, 1
  br label %r_lp
exit:
  ret void
}

define internal i32 @avm_refmvs_warp_add(ptr %ictx, ptr %mat6, i32 %ref) {
entry:
  %bak = alloca [6 x i32], align 4
  %r_lt0 = icmp slt i32 %ref, 0
  %r_ge7 = icmp sge i32 %ref, 7
  %r_bad = or i1 %r_lt0, %r_ge7
  br i1 %r_bad, label %exit, label %chk_hits
chk_hits:
  %wb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137
  %p_hits = getelementptr inbounds i8, ptr %wb, i64 686
  %hits8 = load i8, ptr %p_hits, align 1
  %hits = zext i8 %hits8 to i32
  %h_full = icmp sge i32 %hits, 64
  br i1 %h_full, label %exit, label %inc_hits
inc_hits:
  %hits_n = add i8 %hits8, 1
  store i8 %hits_n, ptr %p_hits, align 1
  %ref64 = zext i32 %ref to i64
  %p_sz = getelementptr inbounds i8, ptr %wb, i64 672
  %p_sz_r = getelementptr inbounds i8, ptr %p_sz, i64 %ref64
  %p_idx = getelementptr inbounds i8, ptr %wb, i64 679
  %p_idx_r = getelementptr inbounds i8, ptr %p_idx, i64 %ref64
  %sz8 = load i8, ptr %p_sz_r, align 1
  %idx8 = load i8, ptr %p_idx_r, align 1
  %sz = zext i8 %sz8 to i32
  %idx = zext i8 %idx8 to i32
  %p_m2 = getelementptr inbounds i32, ptr %mat6, i64 2
  %p_m3 = getelementptr inbounds i32, ptr %mat6, i64 3
  %p_m4 = getelementptr inbounds i32, ptr %mat6, i64 4
  %p_m5 = getelementptr inbounds i32, ptr %mat6, i64 5
  %q2 = load i32, ptr %p_m2, align 4
  %q3 = load i32, ptr %p_m3, align 4
  %q4 = load i32, ptr %p_m4, align 4
  %q5 = load i32, ptr %p_m5, align 4
  %r_base = mul i32 %ref, 96
  br label %find_lp
find_lp:
  %n = phi i32 [ 0, %inc_hits ], [ %n_next, %find_next ]
  %nd = icmp slt i32 %n, %sz
  br i1 %nd, label %find_body, label %not_found
find_body:
  %in0 = add i32 %idx, %n
  %slot = and i32 %in0, 3
  %soff = mul i32 %slot, 24
  %off = add i32 %r_base, %soff
  %off64 = zext i32 %off to i64
  %pm = getelementptr inbounds i8, ptr %wb, i64 %off64
  %pm2 = getelementptr inbounds i32, ptr %pm, i64 2
  %pm3 = getelementptr inbounds i32, ptr %pm, i64 3
  %pm4 = getelementptr inbounds i32, ptr %pm, i64 4
  %pm5 = getelementptr inbounds i32, ptr %pm, i64 5
  %v2 = load i32, ptr %pm2, align 4
  %v3 = load i32, ptr %pm3, align 4
  %v4 = load i32, ptr %pm4, align 4
  %v5 = load i32, ptr %pm5, align 4
  %e2 = icmp eq i32 %v2, %q2
  %e3 = icmp eq i32 %v3, %q3
  %e4 = icmp eq i32 %v4, %q4
  %e5 = icmp eq i32 %v5, %q5
  %e23 = and i1 %e2, %e3
  %e45 = and i1 %e4, %e5
  %eq = and i1 %e23, %e45
  br i1 %eq, label %found, label %find_next
find_next:
  %n_next = add nuw nsw i32 %n, 1
  br label %find_lp
found:
  %sz_eq4 = icmp eq i32 %sz, 4
  %idx_m1 = sub i32 %idx, 1
  %to_4 = and i32 %idx_m1, 3
  %sz_m1 = sub i32 %sz, 1
  %to = select i1 %sz_eq4, i32 %to_4, i32 %sz_m1
  %from = and i32 %in0, 3
  %need_rot = icmp ne i32 %from, %to
  br i1 %need_rot, label %rot_init, label %ret_one
ret_one:
  ret i32 1
rot_init:
  %foff = mul i32 %from, 24
  %foff_r = add i32 %r_base, %foff
  %foff64 = zext i32 %foff_r to i64
  %pf = getelementptr inbounds i8, ptr %wb, i64 %foff64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %bak, ptr align 4 %pf, i64 24, i1 false)
  br label %rot_lp
rot_lp:
  %n1 = phi i32 [ %from, %rot_init ], [ %n2, %rot_body ]
  %rdone = icmp eq i32 %n1, %to
  br i1 %rdone, label %rot_done, label %rot_body
rot_body:
  %n2_0 = add i32 %n1, 1
  %n2 = and i32 %n2_0, 3
  %o1 = mul i32 %n1, 24
  %o2 = mul i32 %n2, 24
  %or1 = add i32 %r_base, %o1
  %or2 = add i32 %r_base, %o2
  %or1_64 = zext i32 %or1 to i64
  %or2_64 = zext i32 %or2 to i64
  %p1 = getelementptr inbounds i8, ptr %wb, i64 %or1_64
  %p2 = getelementptr inbounds i8, ptr %wb, i64 %or2_64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p1, ptr align 4 %p2, i64 24, i1 false)
  br label %rot_lp
rot_done:
  %toff = mul i32 %to, 24
  %toff_r = add i32 %r_base, %toff
  %toff64 = zext i32 %toff_r to i64
  %pt = getelementptr inbounds i8, ptr %wb, i64 %toff64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pt, ptr align 4 %bak, i64 24, i1 false)
  ret i32 1
not_found:
  %nf_eq4 = icmp eq i32 %sz, 4
  br i1 %nf_eq4, label %nf_full, label %nf_grow
nf_full:
  %tgt_f = and i32 %idx, 3
  %idx_p1 = add i8 %idx8, 1
  store i8 %idx_p1, ptr %p_idx_r, align 1
  br label %nf_write
nf_grow:
  %sz_p1 = add i8 %sz8, 1
  store i8 %sz_p1, ptr %p_sz_r, align 1
  br label %nf_write
nf_write:
  %tgt = phi i32 [ %tgt_f, %nf_full ], [ %sz, %nf_grow ]
  %w_off = mul i32 %tgt, 24
  %w_off_r = add i32 %r_base, %w_off
  %w_off64 = zext i32 %w_off_r to i64
  %pw = getelementptr inbounds i8, ptr %wb, i64 %w_off64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pw, ptr align 4 %mat6, i64 24, i1 false)
  ret i32 1
exit:
  ret i32 0
}

define internal void @avm_refmvs_bank_reset_sb(ptr %ictx, i32 %sb_r, i32 %sb_c, i32 %r0_mi) {
entry:
  %wb_rst = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137
  %p_whits = getelementptr inbounds i8, ptr %wb_rst, i64 686
  store i8 0, ptr %p_whits, align 1
  %en_rst = call i1 @avm_rmvb_enabled(ptr %ictx)
  br i1 %en_rst, label %clr_rmvb, label %chk_ftype
clr_rmvb:
  %rb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  %p_h0 = getelementptr inbounds i8, ptr %rb, i64 614
  %p_h1 = getelementptr inbounds i8, ptr %rb, i64 615
  %p_av = getelementptr inbounds i8, ptr %rb, i64 616
  store i8 0, ptr %p_h0, align 1
  store i8 0, ptr %p_h1, align 1
  store i8 0, ptr %p_av, align 1
  br label %chk_ftype
chk_ftype:
  %has_above = icmp sgt i32 %sb_r, %r0_mi
  %p_ft_rst = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 16
  %ft_rst   = load i32, ptr %p_ft_rst, align 4
  %ft_inter_b = and i32 %ft_rst, 1
  %is_inter_rst = icmp ne i32 %ft_inter_b, 0
  %p_tfm_rst = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 0
  %tfm_rst = load i32, ptr %p_tfm_rst, align 4
  %not_tip_out = icmp ne i32 %tfm_rst, 2
  %ok_seed0 = and i1 %has_above, %is_inter_rst
  %ok_seed = and i1 %ok_seed0, %not_tip_out
  br i1 %ok_seed, label %seed_init, label %exit
seed_init:
  %p_sb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx = load i32, ptr %p_sb, align 4
  %sbsz = shl i32 16, %sbidx
  %sb_sh = add i32 4, %sbidx
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mic = load i32, ptr %p_mic, align 4
  %end0 = add i32 %sb_c, %sbsz
  %end_x = call i32 @llvm.smin.i32(i32 %end0, i32 %mic)
  %ra_row = sub i32 %sb_r, 1
  %ra_par0 = lshr i32 %ra_row, %sb_sh
  %ra_par = and i32 %ra_par0, 1
  %ra_par64 = zext i32 %ra_par to i64
  %p_w2a_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144
  %p_wp_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 138
  br label %seed_lp
seed_lp:
  %x = phi i32 [ %sb_c, %seed_init ], [ %x_next, %seed_step ]
  %hits = phi i32 [ 0, %seed_init ], [ %hits_n, %seed_step ]
  %s_done = icmp sge i32 %x, %end_x
  %h_done = icmp sge i32 %hits, 4
  %stop = or i1 %s_done, %h_done
  br i1 %stop, label %exit, label %seed_body
seed_body:
  %x_ev = and i32 %x, -2
  %pm = call ptr @avm_mi_ptr(ptr %ictx, i32 %ra_row, i32 %x_ev)
  %fl = load i32, ptr %pm, align 4
  %bw0 = lshr i32 %fl, 16
  %bw1 = and i32 %bw0, 63
  %bw_z = icmp eq i32 %bw1, 0
  %bw = select i1 %bw_z, i32 64, i32 %bw1
  %is_i = and i32 %fl, 1
  %inter_b = icmp ne i32 %is_i, 0
  %ibc_m = and i32 %fl, 32769
  %ibc_b = icmp eq i32 %ibc_m, 32768
  %is_valid = or i1 %inter_b, %ibc_b
  br i1 %is_valid, label %seed_valid, label %seed_step
seed_valid:
  %x_sh1 = ashr i32 %x_ev, 1
  %x_sh64 = zext i32 %x_sh1 to i64
  %p_ws = getelementptr inbounds [2 x [2048 x i8]], ptr %p_w2a_s, i64 0, i64 %ra_par64, i64 %x_sh64
  %wslot8 = load i8, ptr %p_ws, align 1
  %wslot = zext i8 %wslot8 to i32
  %ws_nz = icmp ne i32 %wslot, 0
  %has_ws = and i1 %inter_b, %ws_nz
  %r0_0 = lshr i32 %fl, 2
  %r0_inter = and i32 %r0_0, 15
  %r0 = select i1 %ibc_b, i32 -1, i32 %r0_inter
  br i1 %en_rst, label %seed_rmvb, label %seed_warp
seed_rmvb:
  br i1 %ibc_b, label %seed_ibc, label %seed_inter
seed_ibc:
  %pibc_r = getelementptr inbounds i16, ptr %pm, i64 2
  %pibc_c = getelementptr inbounds i16, ptr %pm, i64 3
  %ibc_r16 = load i16, ptr %pibc_r, align 2
  %ibc_c16 = load i16, ptr %pibc_c, align 2
  %ibc_r = sext i16 %ibc_r16 to i32
  %ibc_c = sext i16 %ibc_c16 to i32
  br label %seed_ins
seed_inter:
  %cp_0 = and i32 %fl, 1024
  %is_cp = icmp ne i32 %cp_0, 0
  br i1 %is_cp, label %seed_cp_meta, label %seed_sngl_meta
seed_cp_meta:
  %r1_cp = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %ra_row, i32 %x_ev)
  %cwp_cp = call i32 @avm_mi_cwp_read(ptr %ictx, i32 %ra_row, i32 %x_ev)
  br label %seed_mv_src
seed_sngl_meta:
  br label %seed_mv_src
seed_mv_src:
  %r1_i = phi i32 [ %r1_cp, %seed_cp_meta ], [ -1, %seed_sngl_meta ]
  %cwp_i = phi i32 [ %cwp_cp, %seed_cp_meta ], [ 0, %seed_sngl_meta ]
  br i1 %has_ws, label %seed_lmv, label %seed_grid_mv
seed_lmv:
  %wsm1 = sub i32 %wslot, 1
  %wsm1_64 = zext i32 %wsm1 to i64
  %p_lmv0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 145, i64 %wsm1_64, i64 0
  %lmv0_pk = load i32, ptr %p_lmv0, align 4
  %lmv0_r16 = trunc i32 %lmv0_pk to i16
  %lmv0_r = sext i16 %lmv0_r16 to i32
  %lmv0_c = ashr i32 %lmv0_pk, 16
  br i1 %is_cp, label %seed_lmv1, label %seed_ins
seed_lmv1:
  %p_lmv1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 145, i64 %wsm1_64, i64 1
  %lmv1_pk = load i32, ptr %p_lmv1, align 4
  %lmv1_r16 = trunc i32 %lmv1_pk to i16
  %lmv1_r = sext i16 %lmv1_r16 to i32
  %lmv1_c = ashr i32 %lmv1_pk, 16
  br label %seed_ins
seed_grid_mv:
  %pm0r = getelementptr inbounds i16, ptr %pm, i64 2
  %pm0c = getelementptr inbounds i16, ptr %pm, i64 3
  %gm0r16 = load i16, ptr %pm0r, align 2
  %gm0c16 = load i16, ptr %pm0c, align 2
  %gm0r = sext i16 %gm0r16 to i32
  %gm0c = sext i16 %gm0c16 to i32
  br i1 %is_cp, label %seed_grid_mv1, label %seed_ins
seed_grid_mv1:
  %pmv1 = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %ra_row, i32 %x_ev)
  %pm1c = getelementptr inbounds i16, ptr %pmv1, i64 1
  %gm1r16 = load i16, ptr %pmv1, align 2
  %gm1c16 = load i16, ptr %pm1c, align 2
  %gm1r = sext i16 %gm1r16 to i32
  %gm1c = sext i16 %gm1c16 to i32
  br label %seed_ins
seed_ins:
  %fr1 = phi i32 [ -1, %seed_ibc ], [ %r1_i, %seed_lmv ], [ %r1_i, %seed_lmv1 ], [ %r1_i, %seed_grid_mv ], [ %r1_i, %seed_grid_mv1 ]
  %fm0r = phi i32 [ %ibc_r, %seed_ibc ], [ %lmv0_r, %seed_lmv ], [ %lmv0_r, %seed_lmv1 ], [ %gm0r, %seed_grid_mv ], [ %gm0r, %seed_grid_mv1 ]
  %fm0c = phi i32 [ %ibc_c, %seed_ibc ], [ %lmv0_c, %seed_lmv ], [ %lmv0_c, %seed_lmv1 ], [ %gm0c, %seed_grid_mv ], [ %gm0c, %seed_grid_mv1 ]
  %fm1r = phi i32 [ 0, %seed_ibc ], [ 0, %seed_lmv ], [ %lmv1_r, %seed_lmv1 ], [ 0, %seed_grid_mv ], [ %gm1r, %seed_grid_mv1 ]
  %fm1c = phi i32 [ 0, %seed_ibc ], [ 0, %seed_lmv ], [ %lmv1_c, %seed_lmv1 ], [ 0, %seed_grid_mv ], [ %gm1c, %seed_grid_mv1 ]
  %fcwp = phi i32 [ 0, %seed_ibc ], [ %cwp_i, %seed_lmv ], [ %cwp_i, %seed_lmv1 ], [ %cwp_i, %seed_grid_mv ], [ %cwp_i, %seed_grid_mv1 ]
  call void @avm_refmvs_bank_insert(ptr %ictx, i32 %r0, i32 %fr1, i32 %fm0r, i32 %fm0c, i32 %fm1r, i32 %fm1c, i32 %fcwp)
  br label %seed_warp
seed_warp:
  %wr0_lt7 = icmp slt i32 %r0, 7
  %do_wadd = and i1 %has_ws, %wr0_lt7
  br i1 %do_wadd, label %wseed_call, label %seed_hit
wseed_call:
  %ws_m1 = sub i32 %wslot, 1
  %ws_off = mul i32 %ws_m1, 24
  %ws_off64 = zext i32 %ws_off to i64
  %p_wm = getelementptr inbounds i8, ptr %p_wp_s, i64 %ws_off64
  %_wseed_rc = call i32 @avm_refmvs_warp_add(ptr %ictx, ptr %p_wm, i32 %r0)
  br label %seed_hit
seed_hit:
  %hits_1 = add i32 %hits, 1
  br label %seed_step
seed_step:
  %hits_n = phi i32 [ %hits, %seed_body ], [ %hits_1, %seed_hit ]
  %x_next = add i32 %x, %bw
  br label %seed_lp
exit:
  ret void
}

define internal void @avm_refmvs_bank_query(ptr %ictx, i32 %by4, i32 %bx4, i32 %bw_mi, i32 %bh_mi,
                                            i32 %ref0, i32 %ref1, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c,
                                            ptr %scwp, ptr %p_cnt, i32 %lim, ptr %p_pr) {
entry:
  %en = call i1 @avm_rmvb_enabled(ptr %ictx)
  br i1 %en, label %do_q, label %exit
do_q:
  %c = call i32 @avm_rmvb_class(i32 %ref0, i32 %ref1)
  %c64 = zext i32 %c to i64
  %rb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  %p_sz = getelementptr inbounds i8, ptr %rb, i64 596
  %psz_c = getelementptr inbounds i8, ptr %p_sz, i64 %c64
  %sz8 = load i8, ptr %psz_c, align 1
  %sz = zext i8 %sz8 to i32
  %p_ix = getelementptr inbounds i8, ptr %rb, i64 605
  %pix_c = getelementptr inbounds i8, ptr %p_ix, i64 %c64
  %ix8 = load i8, ptr %pix_c, align 1
  %ix = zext i8 %ix8 to i32
  %start0 = add i32 %sz, %ix
  %start = sub i32 %start0, 1
  %comp_b = icmp sge i32 %ref1, 0
  %is_c8 = icmp eq i32 %c, 8
  %r0_m = and i32 %ref0, 255
  %r1_s = shl i32 %ref1, 8
  %rpair = or i32 %r0_m, %r1_s
  %rpair16 = trunc i32 %rpair to i16
  %p_fw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_fh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fw = load i32, ptr %p_fw, align 4
  %fh = load i32, ptr %p_fh, align 4
  %fwp7 = add i32 %fw, 7
  %fhp7 = add i32 %fh, 7
  %iw8_p = and i32 %fwp7, -8
  %ih8_p = and i32 %fhp7, -8
  %bx_px = shl i32 %bx4, 2
  %by_px = shl i32 %by4, 2
  %bw_px = shl i32 %bw_mi, 2
  %bh_px = shl i32 %bh_mi, 2
  %neg_bw = sub i32 0, %bw_px
  %neg_bh = sub i32 0, %bh_px
  %has_s1 = icmp ne ptr %s1r, null
  %has_cw = icmp ne ptr %scwp, null
  br label %q_lp

q_lp:
  %n = phi i32 [ 0, %do_q ], [ %n_next, %q_next ]
  %cnt = load i32, ptr %p_cnt, align 4
  %c_lt = icmp slt i32 %cnt, %lim
  %n_lt = icmp slt i32 %n, %sz
  %go = and i1 %c_lt, %n_lt
  br i1 %go, label %q_body, label %exit
q_body:
  %sn = sub i32 %start, %n
  %bi = and i32 %sn, 3
  %bi64 = zext i32 %bi to i64
  br i1 %is_c8, label %q_chk_rp, label %q_ld_mv
q_chk_rp:
  %rpo = shl i64 %bi64, 1
  %p_rpb = getelementptr inbounds i8, ptr %rb, i64 588
  %p_rp = getelementptr inbounds i8, ptr %p_rpb, i64 %rpo
  %rpv = load i16, ptr %p_rp, align 1
  %rp_ok = icmp eq i16 %rpv, %rpair16
  br i1 %rp_ok, label %q_ld_mv, label %q_next
q_ld_mv:
  %ci0 = shl i32 %c, 2
  %ci  = add i32 %ci0, %bi
  %mvb = shl i32 %ci, 4
  %mvb64 = zext i32 %mvb to i64
  %pmv = getelementptr inbounds i8, ptr %rb, i64 %mvb64
  %pm0c = getelementptr inbounds i8, ptr %pmv, i64 4
  %pm1r = getelementptr inbounds i8, ptr %pmv, i64 8
  %pm1c = getelementptr inbounds i8, ptr %pmv, i64 12
  %m0r = load i32, ptr %pmv, align 1
  %m0c = load i32, ptr %pm0c, align 1
  %m1r = load i32, ptr %pm1r, align 1
  %m1c = load i32, ptr %pm1c, align 1
  %pr_v = load i32, ptr %p_pr, align 4
  %chk_dup = icmp slt i32 %pr_v, 16
  br i1 %chk_dup, label %q_dup_lp, label %q_chk_oob
q_dup_lp:
  %mi = phi i32 [ 0, %q_ld_mv ], [ %mi_n, %q_dup_next ]
  %mi_lt = icmp slt i32 %mi, %cnt
  br i1 %mi_lt, label %q_dup_chk, label %q_dup_miss
q_dup_chk:
  %mi64 = zext i32 %mi to i64
  %ps0r = getelementptr inbounds i32, ptr %s0r, i64 %mi64
  %ps0c = getelementptr inbounds i32, ptr %s0c, i64 %mi64
  %e0r = load i32, ptr %ps0r, align 4
  %e0c = load i32, ptr %ps0c, align 4
  %d0r = icmp eq i32 %e0r, %m0r
  %d0c = icmp eq i32 %e0c, %m0c
  %d0  = and i1 %d0r, %d0c
  br i1 %d0, label %q_dup_chk1, label %q_dup_next
q_dup_chk1:
  br i1 %has_s1, label %q_dup_s1, label %q_dup_hit
q_dup_s1:
  %ps1r = getelementptr inbounds i32, ptr %s1r, i64 %mi64
  %ps1c = getelementptr inbounds i32, ptr %s1c, i64 %mi64
  %e1r = load i32, ptr %ps1r, align 4
  %e1c = load i32, ptr %ps1c, align 4
  %d1r = icmp eq i32 %e1r, %m1r
  %d1c = icmp eq i32 %e1c, %m1c
  %d1  = and i1 %d1r, %d1c
  br i1 %d1, label %q_dup_hit, label %q_dup_next
q_dup_hit:
  %pr_h0 = add i32 %pr_v, %mi
  %pr_h  = add i32 %pr_h0, 1
  store i32 %pr_h, ptr %p_pr, align 4
  br label %q_next
q_dup_next:
  %mi_n = add nuw nsw i32 %mi, 1
  br label %q_dup_lp
q_dup_miss:
  %pr_m = add i32 %pr_v, %cnt
  store i32 %pr_m, ptr %p_pr, align 4
  br label %q_chk_oob

q_chk_oob:
  %dx0 = sdiv i32 %m0c, 8
  %dy0 = sdiv i32 %m0r, 8
  %rx0 = add i32 %bx_px, %dx0
  %ry0 = add i32 %by_px, %dy0
  %ok_x0a = icmp sgt i32 %rx0, %neg_bw
  %ok_x0b = icmp slt i32 %rx0, %iw8_p
  %ok_y0a = icmp sgt i32 %ry0, %neg_bh
  %ok_y0b = icmp slt i32 %ry0, %ih8_p
  %ok_0a = and i1 %ok_x0a, %ok_x0b
  %ok_0b = and i1 %ok_y0a, %ok_y0b
  %ok_0  = and i1 %ok_0a, %ok_0b
  br i1 %ok_0, label %q_oob_1, label %q_next
q_oob_1:
  br i1 %comp_b, label %q_chk_oob1, label %q_append
q_chk_oob1:
  %dx1 = sdiv i32 %m1c, 8
  %dy1 = sdiv i32 %m1r, 8
  %rx1 = add i32 %bx_px, %dx1
  %ry1 = add i32 %by_px, %dy1
  %ok_x1a = icmp sgt i32 %rx1, %neg_bw
  %ok_x1b = icmp slt i32 %rx1, %iw8_p
  %ok_y1a = icmp sgt i32 %ry1, %neg_bh
  %ok_y1b = icmp slt i32 %ry1, %ih8_p
  %ok_1a = and i1 %ok_x1a, %ok_x1b
  %ok_1b = and i1 %ok_y1a, %ok_y1b
  %ok_1  = and i1 %ok_1a, %ok_1b
  br i1 %ok_1, label %q_append, label %q_next

q_append:
  %cnt64 = zext i32 %cnt to i64
  %dst0r = getelementptr inbounds i32, ptr %s0r, i64 %cnt64
  %dst0c = getelementptr inbounds i32, ptr %s0c, i64 %cnt64
  store i32 %m0r, ptr %dst0r, align 4
  store i32 %m0c, ptr %dst0c, align 4
  br i1 %has_s1, label %q_app_s1, label %q_app_chk_cwp
q_app_s1:
  %dst1r = getelementptr inbounds i32, ptr %s1r, i64 %cnt64
  %dst1c = getelementptr inbounds i32, ptr %s1c, i64 %cnt64
  store i32 %m1r, ptr %dst1r, align 4
  store i32 %m1c, ptr %dst1c, align 4
  br label %q_app_chk_cwp
q_app_chk_cwp:
  br i1 %has_cw, label %q_app_cwp, label %q_app_inc
q_app_cwp:
  %q_cm6 = sub i32 %c, 6
  %q_cwpro = shl i32 %q_cm6, 2
  %q_cwpo = add i32 %q_cwpro, %bi
  %q_cwpo64 = zext i32 %q_cwpo to i64
  %p_qcwpb = getelementptr inbounds i8, ptr %rb, i64 576
  %p_qcwp = getelementptr inbounds i8, ptr %p_qcwpb, i64 %q_cwpo64
  %qcwp8 = load i8, ptr %p_qcwp, align 1
  %qcwp32 = sext i8 %qcwp8 to i32
  %dstcw = getelementptr inbounds i32, ptr %scwp, i64 %cnt64
  store i32 %qcwp32, ptr %dstcw, align 4
  br label %q_app_inc
q_app_inc:
  %cnt_n = add i32 %cnt, 1
  store i32 %cnt_n, ptr %p_cnt, align 4
  br label %q_next

q_next:
  %n_next = add nuw nsw i32 %n, 1
  br label %q_lp
exit:
  ret void
}

; Build spatial MV reference stack for single-ref block (mi_row, mi_col, bw_mi, bh_mi)
define void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                            i32 %ref_frame, ptr %stk_r, ptr %stk_c) {
entry:
  %dstk_r = alloca [8 x i32], align 4
  %dstk_c = alloca [8 x i32], align 4
  %stk_w  = alloca [8 x i32], align 4
  call void @llvm.memset.p0.i64(ptr align 4 %stk_w, i8 0, i64 32, i1 false)
  %p_cnt = alloca i32, align 4
  %p_dcnt = alloca i32, align 4
  %p_pr = alloca i32, align 4
  %p_dpr = alloca i32, align 4
  %p_gmr = alloca i32, align 4
  %p_gmc = alloca i32, align 4
  store i32 0, ptr %p_cnt, align 4
  store i32 0, ptr %p_dcnt, align 4
  store i32 0, ptr %p_pr, align 4
  store i32 0, ptr %p_dpr, align 4
  %is_ibc_rf = icmp slt i32 %ref_frame, 0
  br i1 %is_ibc_rf, label %gmv_ibc_z, label %gmv_inter
gmv_ibc_z:
  br label %gmv_ready
gmv_inter:
  call void @avm_cur_gmv_2d(ptr %ictx, i32 %ref_frame, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %p_gmr, ptr %p_gmc)
  %gmv_r_i = load i32, ptr %p_gmr, align 4
  %gmv_c_i = load i32, ptr %p_gmc, align 4
  br label %gmv_ready
gmv_ready:
  %gmv_r = phi i32 [ 0, %gmv_ibc_z ], [ %gmv_r_i, %gmv_inter ]
  %gmv_c = phi i32 [ 0, %gmv_ibc_z ], [ %gmv_c_i, %gmv_inter ]
  call void @llvm.memset.p0.i64(ptr align 4 %stk_r, i8 0, i64 32, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %stk_c, i8 0, i64 32, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %stk_w, i8 0, i64 32, i1 false)
  %p_stk_xy0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 164, i64 0
  call void @llvm.memset.p0.i64(ptr align 4 %p_stk_xy0, i8 0, i64 32, i1 false)

  %max_cnt = add i32 0, 6
  %p_iw8_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %iw8_b   = load i32, ptr %p_iw8_b, align 4
  %b8y     = lshr i32 %mi_row, 1
  %b8x     = lshr i32 %mi_col, 1
  %b8y_m   = mul i32 %b8y, %iw8_b
  %b8x8    = add i32 %b8y_m, %b8x

  %rm1 = sub i32 %mi_row, 1
  %cm1 = sub i32 %mi_col, 1
  %bm1 = sub i32 %bw_mi, 1
  %bhm1 = sub i32 %bh_mi, 1
  %r_bot = add i32 %mi_row, %bhm1
  %c_rgt = add i32 %mi_col, %bm1
  %r_bl = add i32 %mi_row, %bh_mi
  %c_tr = add i32 %mi_col, %bw_mi

  ; Exact AV2 get_row_smvp_states: on SB row boundary (mi_row & sb_mask == 0), align above cols to 8x8 grid
  %p_sbidx_mv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx_mv = load i32, ptr %p_sbidx_mv, align 4
  %sbmi_mv = shl i32 16, %sbidx_mv
  %sbmsk_mv = sub i32 %sbmi_mv, 1
  %r_mod16 = and i32 %mi_row, %sbmsk_mv
  %is_sbb = icmp eq i32 %r_mod16, 0
  %acol = and i32 %mi_col, -2
  %bw_le2 = icmp sle i32 %bw_mi, 2
  %bm2 = sub i32 %bw_mi, 2
  %sbb_r0_gt2 = add i32 %acol, %bm2
  %sbb_r0 = select i1 %bw_le2, i32 %acol, i32 %sbb_r0_gt2
  %r0_col = select i1 %is_sbb, i32 %sbb_r0, i32 %c_rgt
  %r1_col = select i1 %is_sbb, i32 %acol, i32 %mi_col
  %gt1 = icmp sgt i32 %bw_mi, 1
  %gt2 = icmp sgt i32 %bw_mi, 2
  %r1_ok = select i1 %is_sbb, i1 %gt2, i1 %gt1
  %sbb_r2_le2 = add i32 %acol, 2
  %sbb_r2_gt2 = add i32 %acol, %bw_mi
  %sbb_r2 = select i1 %bw_le2, i32 %sbb_r2_le2, i32 %sbb_r2_gt2
  %r2_col = select i1 %is_sbb, i32 %sbb_r2, i32 %c_tr
  %sbb_r3 = sub i32 %acol, 2
  %r3_col = select i1 %is_sbb, i32 %sbb_r3, i32 %cm1

  ; 0. High-priority TMVP (before spatial scan when !has_bothside_refs && abspocdiff[ref] <= 2)
  %p_hpm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 60
  %hpm   = load i32, ptr %p_hpm, align 4
  %rf_hp_safe = select i1 %is_ibc_rf, i32 0, i32 %ref_frame
  %hp_sh = shl i32 2, %rf_hp_safe
  %hp_a  = and i32 %hpm, %hp_sh
  %is_hp0 = icmp ne i32 %hp_a, 0
  %not_ibc_rf = xor i1 %is_ibc_rf, true
  %is_hp  = and i1 %is_hp0, %not_ibc_rf
  br i1 %is_hp, label %do_hp_tmvp, label %after_hp_tmvp
do_hp_tmvp:
  call void @avm_add_tmvp_sngl(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref_frame, ptr %stk_r, ptr %stk_c, ptr %stk_w, ptr %p_cnt, ptr %p_pr)
  br label %after_hp_tmvp
after_hp_tmvp:

  ; 1. Left bottom (bw_mi - 1, -1)
  %xy_lb_y = shl i32 %bhm1, 16
  %xy_lb   = or i32 %xy_lb_y, 65535
  call void @avm_scan_mv_pos(ptr %ictx, i32 %r_bot, i32 %cm1, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 1, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 %xy_lb)
  ; 2. row_smvp_state[0]: (-1, r0_col)
  %r0_ge_c = icmp sge i32 %r0_col, %mi_col
  %r0_wt   = zext i1 %r0_ge_c to i32
  %xy_r0_dx = sub i32 %r0_col, %mi_col
  %xy_r0_xm = and i32 %xy_r0_dx, 65535
  %xy_r0    = or i32 -65536, %xy_r0_xm
  call void @avm_scan_mv_pos(ptr %ictx, i32 %rm1, i32 %r0_col, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %r0_wt, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 %xy_r0)
  ; 3. Left top (0, -1) if bh_mi > 1
  %bh_gt1_lt = icmp sgt i32 %bh_mi, 1
  br i1 %bh_gt1_lt, label %s_lt, label %chk_r1
s_lt:
  call void @avm_scan_mv_pos(ptr %ictx, i32 %mi_row, i32 %cm1, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 1, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 65535)
  br label %chk_r1
chk_r1:
  ; 4. row_smvp_state[1]: (-1, r1_col) if r1_ok
  br i1 %r1_ok, label %s_r1, label %s_bl_tr
s_r1:
  %r1_eq_c = icmp eq i32 %r1_col, %mi_col
  %r1_wt   = zext i1 %r1_eq_c to i32
  %xy_r1_dx = sub i32 %r1_col, %mi_col
  %xy_r1_xm = and i32 %xy_r1_dx, 65535
  %xy_r1    = or i32 -65536, %xy_r1_xm
  call void @avm_scan_mv_pos(ptr %ictx, i32 %rm1, i32 %r1_col, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 %r1_wt, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 %xy_r1)
  br label %s_bl_tr

s_bl_tr:
  ; 5. Bottom-left (bh_mi, -1) if available (AVM mvref_common.c:1601: disabled when bh_mi > 16!)
  %c_mod16 = and i32 %mi_col, %sbmsk_mv
  %r_bl_mod16 = and i32 %r_bl, %sbmsk_mv
  %bl_in_sb = icmp ne i32 %r_bl_mod16, 0
  %bl_le16 = icmp sle i32 %bh_mi, 16
  %tr_le16 = icmp sle i32 %bw_mi, 16
  %bl_ok = and i1 %bl_in_sb, %bl_le16
  br i1 %bl_ok, label %do_bl, label %chk_tr
do_bl:
  %xy_bl_y = shl i32 %bh_mi, 16
  %xy_bl   = or i32 %xy_bl_y, 65535
  call void @avm_scan_mv_pos(ptr %ictx, i32 %r_bl, i32 %cm1, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 1, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 %xy_bl)
  br label %chk_tr

chk_tr:
  ; 6. row_smvp_state[2]: Top-right (-1, r2_col) (exact AVM mvref_common.c:1562-1593!)
  br i1 %tr_le16, label %tr_chk_sbb, label %s_tl
tr_chk_sbb:
  br i1 %is_sbb, label %do_tr, label %tr_chk_insb
tr_chk_insb:
  %tr_mcol = add i32 %c_mod16, %bw_mi
  %tr_in_sb = icmp slt i32 %tr_mcol, %sbmi_mv
  %p_core_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core_tr = load ptr, ptr %p_core_tr, align 8
  %p_r0_tr = getelementptr inbounds %AvmCoreCtx, ptr %core_tr, i32 0, i32 50
  %r0_tr = load i32, ptr %p_r0_tr, align 4
  %tr_in_r = icmp sge i32 %rm1, %r0_tr
  %p_mic_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mic_tr = load i32, ptr %p_mic_tr, align 4
  %tr_in_c = icmp slt i32 %c_tr, %mic_tr
  %tr_in0 = and i1 %tr_in_sb, %tr_in_r
  %tr_in = and i1 %tr_in0, %tr_in_c
  br i1 %tr_in, label %tr_chk_coded, label %s_tl
tr_chk_coded:
  %p_tr_mi = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %c_tr)
  %tr_w0 = load i32, ptr %p_tr_mi, align 4
  %tr_pad = lshr i32 %tr_w0, 16
  %tr_coded = icmp ne i32 %tr_pad, 0
  br i1 %tr_coded, label %do_tr, label %s_tl
do_tr:
  %xy_r2_dx = sub i32 %r2_col, %mi_col
  %xy_r2_xm = and i32 %xy_r2_dx, 65535
  %xy_r2    = or i32 -65536, %xy_r2_xm
  call void @avm_scan_mv_pos(ptr %ictx, i32 %rm1, i32 %r2_col, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 1, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 %xy_r2)
  br label %s_tl

s_tl:
  ; 6b. Normal-priority TMVP (right after TR, before TL, when !is_hp && !is_ibc_rf)
  %skip_lp_tmvp = or i1 %is_hp, %is_ibc_rf
  br i1 %skip_lp_tmvp, label %s_tl_go, label %do_lp_tmvp
do_lp_tmvp:
  call void @avm_add_tmvp_sngl(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref_frame, ptr %stk_r, ptr %stk_c, ptr %stk_w, ptr %p_cnt, ptr %p_pr)
  br label %s_tl_go
s_tl_go:
  ; 7. row_smvp_state[3]: Top-left (-1, r3_col)
  %xy_r3_dx = sub i32 %r3_col, %mi_col
  %xy_r3_xm = and i32 %xy_r3_dx, 65535
  %xy_r3    = or i32 -65536, %xy_r3_xm
  call void @avm_scan_mv_pos(ptr %ictx, i32 %rm1, i32 %r3_col, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 0, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 %xy_r3)
  %ro_cnt = load i32, ptr %p_cnt, align 4

  ; 8. Non-adjacent left column (adj = 3 - (mi_col & (bw_mi == 1)))
  ; Spec (dav2d/src/refmvs.c:868-906): skip if ext_nb has same bs as adj_nb AND ext_nb->bw4 >= adj
  %bw_eq1_na = icmp eq i32 %bw_mi, 1
  %bw_eq1_ni = zext i1 %bw_eq1_na to i32
  %adj_b_na  = and i32 %mi_col, %bw_eq1_ni
  %adj_v_na  = sub i32 3, %adj_b_na
  %cm3       = sub i32 %mi_col, %adj_v_na
  %cm3_ok = icmp sge i32 %cm3, 0
  br i1 %cm3_ok, label %chk_na_bot, label %merge_der
chk_na_bot:
  %p_mir_n1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %mir_n1   = load i32, ptr %p_mir_n1, align 4
  %nb_in_r  = icmp slt i32 %r_bot, %mir_n1
  br i1 %nb_in_r, label %chk_na_bot_bs, label %chk_na_top
chk_na_bot_bs:
  %p_eb1  = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm3)
  %p_ab1  = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm1)
  %w_eb1  = load i32, ptr %p_eb1, align 4
  %w_ab1  = load i32, ptr %p_ab1, align 4
  %bs_eb10 = lshr i32 %w_eb1, 16
  %bs_ab10 = lshr i32 %w_ab1, 16
  %bs_eb1 = and i32 %bs_eb10, 16191
  %bs_ab1 = and i32 %bs_ab10, 16191
  %bw_eb1 = and i32 %bs_eb1, 63
  %lt3_b1 = icmp slt i32 %bw_eb1, %adj_v_na
  %neq_b1 = icmp ne i32 %bs_eb1, %bs_ab1
  %do_eb1 = or i1 %lt3_b1, %neq_b1
  br i1 %do_eb1, label %run_na_bot, label %chk_na_top
run_na_bot:
  call void @avm_scan_mv_pos(ptr %ictx, i32 %r_bot, i32 %cm3, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 0, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 0)
  br label %chk_na_top
chk_na_top:
  %bh_gt1 = icmp sgt i32 %bh_mi, 1
  br i1 %bh_gt1, label %chk_na_top_bs, label %merge_der
chk_na_top_bs:
  %p_et1  = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm3)
  %p_at1  = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm1)
  %w_et1  = load i32, ptr %p_et1, align 4
  %w_at1  = load i32, ptr %p_at1, align 4
  %bs_et10 = lshr i32 %w_et1, 16
  %bs_at10 = lshr i32 %w_at1, 16
  %bs_et1 = and i32 %bs_et10, 16191
  %bs_at1 = and i32 %bs_at10, 16191
  %bw_et1 = and i32 %bs_et1, 63
  %lt3_t1 = icmp slt i32 %bw_et1, %adj_v_na
  %neq_t1 = icmp ne i32 %bs_et1, %bs_at1
  %do_et1 = or i1 %lt3_t1, %neq_t1
  br i1 %do_et1, label %na_gt1, label %merge_der
na_gt1:
  call void @avm_scan_mv_pos(ptr %ictx, i32 %mi_row, i32 %cm3, i32 %ref_frame, i32 %gmv_r, i32 %gmv_c, ptr %stk_r, ptr %stk_c, ptr %stk_w, i32 0, ptr %p_cnt, i32 %max_cnt, ptr %dstk_r, ptr %dstk_c, ptr %p_dcnt, ptr %p_pr, ptr %p_dpr, i32 %b8x8, i32 0)
  br label %merge_der

merge_der:
  ; Spec drl_reorder (dav2d/src/refmvs.c:911-929): swap highest-weight candidate with slot 0
  %p_s16_drlr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16_drlr   = load i32, ptr %p_s16_drlr, align 4
  %drlr_0     = lshr i32 %s16_drlr, 30
  %drlr_m     = and i32 %drlr_0, 3
  %ro_on0     = icmp eq i32 %drlr_m, 1
  %ro_on1     = icmp sge i32 %ro_cnt, 2
  %ro_on      = and i1 %ro_on0, %ro_on1
  %ro_ad0     = icmp eq i32 %drlr_m, 2
  %ro_nhp     = xor i1 %is_hp, true
  %ro_ad1     = icmp sge i32 %ro_cnt, 4
  %ro_ad2     = and i1 %ro_ad0, %ro_nhp
  %ro_ad      = and i1 %ro_ad2, %ro_ad1
  %do_ro      = or i1 %ro_on, %ro_ad
  br i1 %do_ro, label %drlr_init, label %merge_der_go
drlr_init:
  %maxw_0 = load i32, ptr %stk_w, align 4
  br label %drlr_lp
drlr_lp:
  %rn = phi i32 [ 1, %drlr_init ], [ %rn_n, %drlr_nx ]
  %mi = phi i32 [ 0, %drlr_init ], [ %mi_n, %drlr_nx ]
  %mw = phi i32 [ %maxw_0, %drlr_init ], [ %mw_n, %drlr_nx ]
  %rd = icmp sge i32 %rn, %ro_cnt
  br i1 %rd, label %drlr_swap_chk, label %drlr_b
drlr_b:
  %rn64 = zext i32 %rn to i64
  %prw = getelementptr inbounds i32, ptr %stk_w, i64 %rn64
  %rw = load i32, ptr %prw, align 4
  %gt = icmp sgt i32 %rw, %mw
  %mw_n = select i1 %gt, i32 %rw, i32 %mw
  %mi_n = select i1 %gt, i32 %rn, i32 %mi
  br label %drlr_nx
drlr_nx:
  %rn_n = add i32 %rn, 1
  br label %drlr_lp
drlr_swap_chk:
  %need_sw = icmp ne i32 %mi, 0
  br i1 %need_sw, label %drlr_swap, label %merge_der_go
drlr_swap:
  %mi64 = zext i32 %mi to i64
  %r0 = load i32, ptr %stk_r, align 4
  %c0 = load i32, ptr %stk_c, align 4
  %pmr = getelementptr inbounds i32, ptr %stk_r, i64 %mi64
  %pmc = getelementptr inbounds i32, ptr %stk_c, i64 %mi64
  %rm = load i32, ptr %pmr, align 4
  %cm = load i32, ptr %pmc, align 4
  store i32 %rm, ptr %stk_r, align 4
  store i32 %cm, ptr %stk_c, align 4
  store i32 %r0, ptr %pmr, align 4
  store i32 %c0, ptr %pmc, align 4
  %pxy0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 164, i64 0
  %pxym = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 164, i64 %mi64
  %xy0  = load i32, ptr %pxy0, align 4
  %xym  = load i32, ptr %pxym, align 4
  store i32 %xym, ptr %pxy0, align 4
  store i32 %xy0, ptr %pxym, align 4
  br label %merge_der_go
merge_der_go:
  br i1 %is_ibc_rf, label %md_ibc_lim, label %md_inter_lim
md_ibc_lim:
  %p_ibc_cfg_m = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 160
  %ibc_cfg_m   = load i32, ptr %p_ibc_cfg_m, align 4
  %bvp_lim0    = lshr i32 %ibc_cfg_m, 4
  %bvp_lim1    = and i32 %bvp_lim0, 15
  %bvp_lim_ok  = icmp sgt i32 %bvp_lim1, 0
  %bvp_lim_v   = select i1 %bvp_lim_ok, i32 %bvp_lim1, i32 1
  br label %md_lim_ready
md_inter_lim:
  %p_mdrl_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 21
  %mdrl_s_i = load i32, ptr %p_mdrl_s, align 4
  br label %md_lim_ready
md_lim_ready:
  %mdrl_s = phi i32 [ %bvp_lim_v, %md_ibc_lim ], [ %mdrl_s_i, %md_inter_lim ]
  %max_der = add i32 %mdrl_s, 1
  %ref0_q  = select i1 %is_ibc_rf, i32 -1, i32 %ref_frame
  call void @avm_refmvs_bank_query(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref0_q, i32 -1, ptr %stk_r, ptr %stk_c, ptr null, ptr null, ptr null, ptr %p_cnt, i32 %max_der, ptr %p_pr)
  %dcnt = load i32, ptr %p_dcnt, align 4
  br label %md_l
md_l:
  %di = phi i32 [ 0, %md_lim_ready ], [ %di_n, %md_b ]
  %ddone = icmp sge i32 %di, %dcnt
  br i1 %ddone, label %clamp_stk, label %md_b
md_b:
  %di64 = zext i32 %di to i64
  %pdr = getelementptr inbounds [8 x i32], ptr %dstk_r, i64 0, i64 %di64
  %pdc = getelementptr inbounds [8 x i32], ptr %dstk_c, i64 0, i64 %di64
  %dr = load i32, ptr %pdr, align 4
  %dc = load i32, ptr %pdc, align 4
  %c_cur = load i32, ptr %p_cnt, align 4
  %c_new = call i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %c_cur, i32 %max_der, i32 %dr, i32 %dc, ptr %p_pr, i32 16)
  store i32 %c_new, ptr %p_cnt, align 4
  %di_n = add i32 %di, 1
  br label %md_l

clamp_stk:
  ; Spec (dav2d/src/refmvs.c:665-668, 990-998): clamp all mvstack[0..cnt-1] to [miny,maxy]/[minx,maxx] BEFORE GMV
  ; Use frame dimensions iw4=((fw+7)>>3)<<1, ih4=((fh+7)>>3)<<1 (NOT tile r1!)
  %p_fw_cl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_fh_cl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fw_cl   = load i32, ptr %p_fw_cl, align 4
  %fh_cl   = load i32, ptr %p_fh_cl, align 4
  %fwp7_cl = add i32 %fw_cl, 7
  %fhp7_cl = add i32 %fh_cl, 7
  %iw8_cl  = lshr i32 %fwp7_cl, 3
  %ih8_cl  = lshr i32 %fhp7_cl, 3
  %mic_cl  = shl i32 %iw8_cl, 1
  %mir_cl  = shl i32 %ih8_cl, 1
  %mnx0 = add i32 %mi_col, %bw_mi
  %mnx1 = add i32 %mnx0, 4
  %mnx2 = sub i32 0, %mnx1
  %minx = shl i32 %mnx2, 5
  %mny0 = add i32 %mi_row, %bh_mi
  %mny1 = add i32 %mny0, 4
  %mny2 = sub i32 0, %mny1
  %miny = shl i32 %mny2, 5
  %mxx0 = sub i32 %mic_cl, %mi_col
  %mxx1 = add i32 %mxx0, 4
  %maxx = shl i32 %mxx1, 5
  %mxy0 = sub i32 %mir_cl, %mi_row
  %mxy1 = add i32 %mxy0, 4
  %maxy = shl i32 %mxy1, 5
  %cl_cnt = load i32, ptr %p_cnt, align 4
  br label %cl_l
cl_l:
  %ci = phi i32 [ 0, %clamp_stk ], [ %ci_n, %cl_b ]
  %cd = icmp sge i32 %ci, %cl_cnt
  br i1 %cd, label %add_gm_ext, label %cl_b
cl_b:
  %ci64 = zext i32 %ci to i64
  %pcr = getelementptr inbounds i32, ptr %stk_r, i64 %ci64
  %pcc = getelementptr inbounds i32, ptr %stk_c, i64 %ci64
  %vr  = load i32, ptr %pcr, align 4
  %vc  = load i32, ptr %pcc, align 4
  %vr0 = call i32 @llvm.smax.i32(i32 %vr, i32 %miny)
  %vr1 = call i32 @llvm.smin.i32(i32 %vr0, i32 %maxy)
  %vc0 = call i32 @llvm.smax.i32(i32 %vc, i32 %minx)
  %vc1 = call i32 @llvm.smin.i32(i32 %vc0, i32 %maxx)
  store i32 %vr1, ptr %pcr, align 4
  store i32 %vc1, ptr %pcc, align 4
  %ci_n = add i32 %ci, 1
  br label %cl_l

add_gm_ext:
  br i1 %is_ibc_rf, label %ibc_defaults, label %add_gm_inter

ibc_defaults:
  %ibc_sbsz = shl i32 64, %sbidx_mv
  %ibc_cnt0 = load i32, ptr %p_cnt, align 4
  %ibc_c0_lt = icmp slt i32 %ibc_cnt0, %max_der
  br i1 %ibc_c0_lt, label %ibc_def0, label %exit
ibc_def0:
  %ibc_y0 = mul i32 %ibc_sbsz, -8
  %ibc_cnt0_64 = sext i32 %ibc_cnt0 to i64
  %p_id0r = getelementptr inbounds i32, ptr %stk_r, i64 %ibc_cnt0_64
  %p_id0c = getelementptr inbounds i32, ptr %stk_c, i64 %ibc_cnt0_64
  store i32 %ibc_y0, ptr %p_id0r, align 4
  store i32 0, ptr %p_id0c, align 4
  %ibc_cnt1 = add i32 %ibc_cnt0, 1
  %ibc_c1_lt = icmp slt i32 %ibc_cnt1, %max_der
  br i1 %ibc_c1_lt, label %ibc_def1, label %exit
ibc_def1:
  %ibc_x1_0 = add i32 %ibc_sbsz, 256
  %ibc_x1   = mul i32 %ibc_x1_0, -8
  %ibc_cnt1_64 = sext i32 %ibc_cnt1 to i64
  %p_id1r = getelementptr inbounds i32, ptr %stk_r, i64 %ibc_cnt1_64
  %p_id1c = getelementptr inbounds i32, ptr %stk_c, i64 %ibc_cnt1_64
  store i32 0, ptr %p_id1r, align 4
  store i32 %ibc_x1, ptr %p_id1c, align 4
  %ibc_cnt2 = add i32 %ibc_cnt1, 1
  %ibc_c2_lt = icmp slt i32 %ibc_cnt2, %max_der
  br i1 %ibc_c2_lt, label %ibc_def2, label %exit
ibc_def2:
  %ibc_y2 = mul i32 %bh_mi, -32
  %ibc_cnt2_64 = sext i32 %ibc_cnt2 to i64
  %p_id2r = getelementptr inbounds i32, ptr %stk_r, i64 %ibc_cnt2_64
  %p_id2c = getelementptr inbounds i32, ptr %stk_c, i64 %ibc_cnt2_64
  store i32 %ibc_y2, ptr %p_id2r, align 4
  store i32 0, ptr %p_id2c, align 4
  %ibc_cnt3 = add i32 %ibc_cnt2, 1
  %ibc_c3_lt = icmp slt i32 %ibc_cnt3, %max_der
  br i1 %ibc_c3_lt, label %ibc_def3, label %exit
ibc_def3:
  %ibc_x3 = mul i32 %bw_mi, -32
  %ibc_cnt3_64 = sext i32 %ibc_cnt3 to i64
  %p_id3r = getelementptr inbounds i32, ptr %stk_r, i64 %ibc_cnt3_64
  %p_id3c = getelementptr inbounds i32, ptr %stk_c, i64 %ibc_cnt3_64
  store i32 0, ptr %p_id3r, align 4
  store i32 %ibc_x3, ptr %p_id3c, align 4
  br label %exit

add_gm_inter:
  ; If cnt < MAX_REF_MV_STACK_SIZE (6): add GLOBALMV (0,0), then for bw_mi > 8 add composite (i_y, j_x) pairs
  %c_pre_gm = load i32, ptr %p_cnt, align 4
  %has_sp = icmp slt i32 %c_pre_gm, 6
  br i1 %has_sp, label %do_gm_ext, label %exit
do_gm_ext:
  %orig_cnt = call i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %c_pre_gm, i32 6, i32 %gmv_r, i32 %gmv_c, ptr %p_pr, i32 16)
  %ext_bw = icmp sgt i32 %bw_mi, 8
  %ext_gt1 = icmp sgt i32 %orig_cnt, 1
  %do_e1 = and i1 %ext_bw, %ext_gt1
  br i1 %do_e1, label %ext_pair1, label %exit
ext_pair1:
  %pr0 = getelementptr inbounds i32, ptr %stk_r, i64 0
  %pc0 = getelementptr inbounds i32, ptr %stk_c, i64 0
  %pr1 = getelementptr inbounds i32, ptr %stk_r, i64 1
  %pc1 = getelementptr inbounds i32, ptr %stk_c, i64 1
  %xr0 = load i32, ptr %pr0, align 4
  %xc0 = load i32, ptr %pc0, align 4
  %xr1 = load i32, ptr %pr1, align 4
  %xc1 = load i32, ptr %pc1, align 4
  %ec1 = call i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %orig_cnt, i32 6, i32 %xr0, i32 %xc1, ptr %p_pr, i32 16)
  %ec2 = call i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %ec1, i32 6, i32 %xr1, i32 %xc0, ptr %p_pr, i32 16)
  %ext_gt2 = icmp sgt i32 %orig_cnt, 2
  br i1 %ext_gt2, label %ext_pair2, label %exit
ext_pair2:
  %pr2 = getelementptr inbounds i32, ptr %stk_r, i64 2
  %pc2 = getelementptr inbounds i32, ptr %stk_c, i64 2
  %xr2 = load i32, ptr %pr2, align 4
  %xc2 = load i32, ptr %pc2, align 4
  %ec3 = call i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %ec2, i32 6, i32 %xr0, i32 %xc2, ptr %p_pr, i32 16)
  %ec4 = call i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %ec3, i32 6, i32 %xr2, i32 %xc0, ptr %p_pr, i32 16)
  %ec5 = call i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %ec4, i32 6, i32 %xr1, i32 %xc2, ptr %p_pr, i32 16)
  %ec6 = call i32 @avm_add_mv_cand(ptr %stk_r, ptr %stk_c, i32 %ec5, i32 6, i32 %xr2, i32 %xc1, ptr %p_pr, i32 16)
  br label %exit

exit:
  ret void
}

; ============================================================================
; 3b. Joint Compound Spatial MV Reference Stack (dav2d refmvs.c:351-417)
; ============================================================================

define internal i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c,
                                          i32 %cnt, i32 %max_cnt,
                                          i32 %r0, i32 %c0, i32 %r1, i32 %c1,
                                          ptr %p_pr, i32 %max_pr, ptr %scwp, i32 %cwp_v) {
entry:
  %pr_cur = load i32, ptr %p_pr, align 4
  %do_pr  = icmp slt i32 %pr_cur, %max_pr
  br i1 %do_pr, label %pr_loop_init, label %add_chk
pr_loop_init:
  %has_el = icmp sgt i32 %cnt, 0
  br i1 %has_el, label %pr_loop, label %add_chk
pr_loop:
  %i = phi i32 [ 0, %pr_loop_init ], [ %in, %pr_next ]
  %i64 = zext i32 %i to i64
  %p0r = getelementptr inbounds i32, ptr %s0r, i64 %i64
  %p0c = getelementptr inbounds i32, ptr %s0c, i64 %i64
  %p1r = getelementptr inbounds i32, ptr %s1r, i64 %i64
  %p1c = getelementptr inbounds i32, ptr %s1c, i64 %i64
  %v0r = load i32, ptr %p0r, align 4
  %v0c = load i32, ptr %p0c, align 4
  %v1r = load i32, ptr %p1r, align 4
  %v1c = load i32, ptr %p1c, align 4
  %e0 = icmp eq i32 %v0r, %r0
  %e1 = icmp eq i32 %v0c, %c0
  %e2 = icmp eq i32 %v1r, %r1
  %e3 = icmp eq i32 %v1c, %c1
  %e01 = and i1 %e0, %e1
  %e23 = and i1 %e2, %e3
  %eq  = and i1 %e01, %e23
  br i1 %eq, label %dup, label %pr_next
dup:
  %ip1 = add i32 %i, 1
  %pr_d = add i32 %pr_cur, %ip1
  store i32 %pr_d, ptr %p_pr, align 4
  ret i32 %cnt
pr_next:
  %in = add i32 %i, 1
  %done = icmp sge i32 %in, %cnt
  br i1 %done, label %pr_fin, label %pr_loop
pr_fin:
  %pr_f = add i32 %pr_cur, %cnt
  store i32 %pr_f, ptr %p_pr, align 4
  br label %add_chk
add_chk:
  %full = icmp sge i32 %cnt, %max_cnt
  br i1 %full, label %ret_full, label %do_add
ret_full:
  ret i32 %cnt
do_add:
  %c64 = zext i32 %cnt to i64
  %d0r = getelementptr inbounds i32, ptr %s0r, i64 %c64
  %d0c = getelementptr inbounds i32, ptr %s0c, i64 %c64
  %d1r = getelementptr inbounds i32, ptr %s1r, i64 %c64
  %d1c = getelementptr inbounds i32, ptr %s1c, i64 %c64
  store i32 %r0, ptr %d0r, align 4
  store i32 %c0, ptr %d0c, align 4
  store i32 %r1, ptr %d1r, align 4
  store i32 %c1, ptr %d1c, align 4
  %has_cw = icmp ne ptr %scwp, null
  br i1 %has_cw, label %st_cw, label %add_fin
st_cw:
  %dcw = getelementptr inbounds i32, ptr %scwp, i64 %c64
  store i32 %cwp_v, ptr %dcw, align 4
  br label %add_fin
add_fin:
  %cnt_n = add i32 %cnt, 1
  ret i32 %cnt_n
}

define internal i32 @avm_add_comp_mv_cand_w(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w,
                                            i32 %cnt, i32 %max_cnt,
                                            i32 %r0, i32 %c0, i32 %r1, i32 %c1, i32 %weight,
                                            ptr %p_pr, i32 %max_pr, ptr %scwp, i32 %cwp_v) {
entry:
  %pr_cur = load i32, ptr %p_pr, align 4
  %do_pr  = icmp slt i32 %pr_cur, %max_pr
  br i1 %do_pr, label %pr_loop_init, label %add_chk
pr_loop_init:
  %has_el = icmp sgt i32 %cnt, 0
  br i1 %has_el, label %pr_loop, label %add_chk
pr_loop:
  %i = phi i32 [ 0, %pr_loop_init ], [ %in, %pr_next ]
  %i64 = zext i32 %i to i64
  %p0r = getelementptr inbounds i32, ptr %s0r, i64 %i64
  %p0c = getelementptr inbounds i32, ptr %s0c, i64 %i64
  %p1r = getelementptr inbounds i32, ptr %s1r, i64 %i64
  %p1c = getelementptr inbounds i32, ptr %s1c, i64 %i64
  %v0r = load i32, ptr %p0r, align 4
  %v0c = load i32, ptr %p0c, align 4
  %v1r = load i32, ptr %p1r, align 4
  %v1c = load i32, ptr %p1c, align 4
  %e0 = icmp eq i32 %v0r, %r0
  %e1 = icmp eq i32 %v0c, %c0
  %e2 = icmp eq i32 %v1r, %r1
  %e3 = icmp eq i32 %v1c, %c1
  %e01 = and i1 %e0, %e1
  %e23 = and i1 %e2, %e3
  %eq  = and i1 %e01, %e23
  br i1 %eq, label %dup, label %pr_next
dup:
  %ip1 = add i32 %i, 1
  %pr_d = add i32 %pr_cur, %ip1
  store i32 %pr_d, ptr %p_pr, align 4
  %pw_d = getelementptr inbounds i32, ptr %stk_w, i64 %i64
  %ow = load i32, ptr %pw_d, align 4
  %nw = add i32 %ow, %weight
  store i32 %nw, ptr %pw_d, align 4
  ret i32 %cnt
pr_next:
  %in = add i32 %i, 1
  %done = icmp sge i32 %in, %cnt
  br i1 %done, label %pr_fin, label %pr_loop
pr_fin:
  %pr_f = add i32 %pr_cur, %cnt
  store i32 %pr_f, ptr %p_pr, align 4
  br label %add_chk
add_chk:
  %full = icmp sge i32 %cnt, %max_cnt
  br i1 %full, label %ret_full, label %do_add
ret_full:
  ret i32 %cnt
do_add:
  %c64 = zext i32 %cnt to i64
  %d0r = getelementptr inbounds i32, ptr %s0r, i64 %c64
  %d0c = getelementptr inbounds i32, ptr %s0c, i64 %c64
  %d1r = getelementptr inbounds i32, ptr %s1r, i64 %c64
  %d1c = getelementptr inbounds i32, ptr %s1c, i64 %c64
  %dw  = getelementptr inbounds i32, ptr %stk_w, i64 %c64
  store i32 %r0, ptr %d0r, align 4
  store i32 %c0, ptr %d0c, align 4
  store i32 %r1, ptr %d1r, align 4
  store i32 %c1, ptr %d1c, align 4
  store i32 %weight, ptr %dw, align 4
  %has_cw = icmp ne ptr %scwp, null
  br i1 %has_cw, label %st_cw, label %add_fin
st_cw:
  %dcw = getelementptr inbounds i32, ptr %scwp, i64 %c64
  store i32 %cwp_v, ptr %dcw, align 4
  br label %add_fin
add_fin:
  %cnt_n = add i32 %cnt, 1
  ret i32 %cnt_n
}

define internal i32 @avm_add_c2s_cand(ptr %s_ref, ptr %s_r, ptr %s_c,
                                      i32 %cnt, i32 %ref, i32 %mvr, i32 %mvc, ptr %p_spr) {
entry:
  %pr = load i32, ptr %p_spr, align 4
  %do_pr = icmp slt i32 %pr, 2
  br i1 %do_pr, label %chk_el, label %add_chk
chk_el:
  %has = icmp sgt i32 %cnt, 0
  br i1 %has, label %lp, label %add_chk
lp:
  %i = phi i32 [ 0, %chk_el ], [ %in, %nxt ]
  %i64 = zext i32 %i to i64
  %prf = getelementptr inbounds i32, ptr %s_ref, i64 %i64
  %pmr = getelementptr inbounds i32, ptr %s_r, i64 %i64
  %pmc = getelementptr inbounds i32, ptr %s_c, i64 %i64
  %vrf = load i32, ptr %prf, align 4
  %vmr = load i32, ptr %pmr, align 4
  %vmc = load i32, ptr %pmc, align 4
  %er = icmp eq i32 %vrf, %ref
  %e0 = icmp eq i32 %vmr, %mvr
  %e1 = icmp eq i32 %vmc, %mvc
  %e01 = and i1 %e0, %e1
  %eq = and i1 %er, %e01
  br i1 %eq, label %dup, label %nxt
dup:
  %ip1 = add i32 %i, 1
  %prd = add i32 %pr, %ip1
  store i32 %prd, ptr %p_spr, align 4
  ret i32 %cnt
nxt:
  %in = add i32 %i, 1
  %dn = icmp sge i32 %in, %cnt
  br i1 %dn, label %pfin, label %lp
pfin:
  %prf2 = add i32 %pr, %cnt
  store i32 %prf2, ptr %p_spr, align 4
  br label %add_chk
add_chk:
  %full = icmp sge i32 %cnt, 4
  br i1 %full, label %ret_f, label %do_add
ret_f:
  ret i32 %cnt
do_add:
  %c64 = zext i32 %cnt to i64
  %drf = getelementptr inbounds i32, ptr %s_ref, i64 %c64
  %dmr = getelementptr inbounds i32, ptr %s_r, i64 %c64
  %dmc = getelementptr inbounds i32, ptr %s_c, i64 %c64
  store i32 %ref, ptr %drf, align 4
  store i32 %mvr, ptr %dmr, align 4
  store i32 %mvc, ptr %dmc, align 4
  %cn = add i32 %cnt, 1
  ret i32 %cn
}

define internal void @avm_scan_comp_mv_pos(ptr %ictx, i32 %nr, i32 %nc,
                                           i32 %ref0, i32 %ref1,
                                           i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c,
                                           ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 %weight, ptr %p_cnt,
                                           ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt,
                                           ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt,
                                           ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8) {
entry:
  %cnt_chk = load i32, ptr %p_cnt, align 4
  %stk_full = icmp sge i32 %cnt_chk, 6
  br i1 %stk_full, label %exit, label %chk_bounds
chk_bounds:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_core_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core_c = load ptr, ptr %p_core_c, align 8
  %p_r0_c = getelementptr inbounds %AvmCoreCtx, ptr %core_c, i32 0, i32 50
  %r0_c = load i32, ptr %p_r0_c, align 4
  %ok_r0 = icmp sge i32 %nr, %r0_c
  %ok_r1 = icmp slt i32 %nr, %mir
  %ok_c0 = icmp sge i32 %nc, 0
  %ok_c1 = icmp slt i32 %nc, %mic
  %ok0 = and i1 %ok_r0, %ok_r1
  %ok1 = and i1 %ok_c0, %ok_c1
  %ok  = and i1 %ok0, %ok1
  br i1 %ok, label %load_mi, label %exit
load_mi:
  %p = call ptr @avm_mi_ptr(ptr %ictx, i32 %nr, i32 %nc)
  %fl = load i32, ptr %p, align 4
  %is_i = and i32 %fl, 1
  %z = icmp eq i32 %is_i, 0
  br i1 %z, label %exit, label %chk_cp
chk_cp:
  %p1 = getelementptr inbounds i16, ptr %p, i64 2
  %p2 = getelementptr inbounds i16, ptr %p, i64 3
  %m0r16 = load i16, ptr %p1, align 2
  %m0c16 = load i16, ptr %p2, align 2
  %m0r = sext i16 %m0r16 to i32
  %m0c = sext i16 %m0c16 to i32
  %nc_m0  = and i32 %fl, 192
  %nc_gm0 = icmp eq i32 %nc_m0, 64
  %nc_bw0 = lshr i32 %fl, 16
  %nc_bw  = and i32 %nc_bw0, 63
  %nc_bh0 = lshr i32 %fl, 24
  %nc_bh  = and i32 %nc_bh0, 63
  %nc_b1  = icmp sgt i32 %nc_bw, 1
  %nc_b2  = icmp sgt i32 %nc_bh, 1
  %nc_b12 = and i1 %nc_b1, %nc_b2
  %nc_is_gmv = and i1 %nc_gm0, %nc_b12
  %n_cp0 = and i32 %fl, 1024
  %n_cp  = icmp ne i32 %n_cp0, 0
  br i1 %n_cp, label %is_comp_nb, label %is_sngl_nb
is_comp_nb:
  %nb_r0a = lshr i32 %fl, 2
  %nb_r0  = and i32 %nb_r0a, 15
  %nb_r1  = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %nr, i32 %nc)
  %pm1 = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %nr, i32 %nc)
  %pm1c = getelementptr inbounds i16, ptr %pm1, i64 1
  %m1r16 = load i16, ptr %pm1, align 2
  %m1c16 = load i16, ptr %pm1c, align 2
  %m1r_0 = sext i16 %m1r16 to i32
  %m1c_0 = sext i16 %m1c16 to i32
  %cp_m0_ok = icmp eq i32 %nb_r0, %ref0
  %cp_m1_ok = icmp eq i32 %nb_r1, %ref1
  %cp_exact = and i1 %cp_m0_ok, %cp_m1_ok
  br i1 %cp_exact, label %is_comp_exact, label %comp_mvtj_chk
is_comp_exact:
  %c0r = select i1 %nc_is_gmv, i32 %gm0r, i32 %m0r
  %c0c = select i1 %nc_is_gmv, i32 %gm0c, i32 %m0c
  %c1r = select i1 %nc_is_gmv, i32 %gm1r, i32 %m1r_0
  %c1c = select i1 %nc_is_gmv, i32 %gm1c, i32 %m1c_0
  %cnt_c = load i32, ptr %p_cnt, align 4
  %nb_cw = call i32 @avm_mi_cwp_read(ptr %ictx, i32 %nr, i32 %nc)
  %cnt_n = call i32 @avm_add_comp_mv_cand_w(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 %cnt_c, i32 6, i32 %c0r, i32 %c0c, i32 %c1r, i32 %c1c, i32 %weight, ptr %p_pr, i32 16, ptr %scwp, i32 %nb_cw)
  store i32 %cnt_n, ptr %p_cnt, align 4
  ret void
comp_mvtj_chk:
  call void @avm_try_comp_mvtj(ptr %ictx, i32 %ref0, i32 %ref1, i32 %nb_r0, i32 %nb_r1, i32 %m0r, i32 %m0c, i32 %m1r_0, i32 %m1c_0, i32 %b8x8, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %p_dpr)
  br label %is_comp_cross
is_comp_cross:
  %r0_mb0 = icmp eq i32 %ref0, %nb_r0
  %r0_mb1 = icmp eq i32 %ref0, %nb_r1
  %r0_mb  = or i1 %r0_mb0, %r0_mb1
  %r1_mb0 = icmp eq i32 %ref1, %nb_r0
  %r1_mb1 = icmp eq i32 %ref1, %nb_r1
  %r1_mb  = or i1 %r1_mb0, %r1_mb1
  %any_mb = or i1 %r0_mb, %r1_mb
  br i1 %any_mb, label %cp_cross_go, label %exit
cp_cross_go:
  %ns_b   = xor i1 %r0_mb, true
  %ns_ref = select i1 %r0_mb, i32 %ref0, i32 %ref1
  %ot_ref = select i1 %r0_mb, i32 %ref1, i32 %ref0
  %nc_is1 = icmp ne i32 %ns_ref, %nb_r0
  %raw_cr = select i1 %nc_is1, i32 %m1r_0, i32 %m0r
  %raw_cc = select i1 %nc_is1, i32 %m1c_0, i32 %m0c
  %ns_gmr = select i1 %r0_mb, i32 %gm0r, i32 %gm1r
  %ns_gmc = select i1 %r0_mb, i32 %gm0c, i32 %gm1c
  %x_cr   = select i1 %nc_is_gmv, i32 %ns_gmr, i32 %raw_cr
  %x_cc   = select i1 %nc_is_gmv, i32 %ns_gmc, i32 %raw_cc
  %scnt_x = load i32, ptr %p_scnt, align 4
  br label %find_ox
find_ox:
  %ox_i = phi i32 [ 0, %cp_cross_go ], [ %ox_in, %find_ox_nxt ]
  %ox_d = icmp sge i32 %ox_i, %scnt_x
  br i1 %ox_d, label %push_xsngl, label %find_ox_chk
find_ox_chk:
  %ox_i64 = zext i32 %ox_i to i64
  %poxrf = getelementptr inbounds i32, ptr %c_ref, i64 %ox_i64
  %oxrf  = load i32, ptr %poxrf, align 4
  %oxm   = icmp eq i32 %oxrf, %ot_ref
  br i1 %oxm, label %found_ox, label %find_ox_nxt
find_ox_nxt:
  %ox_in = add i32 %ox_i, 1
  br label %find_ox
found_ox:
  %poxmr = getelementptr inbounds i32, ptr %c_r, i64 %ox_i64
  %poxmc = getelementptr inbounds i32, ptr %c_c, i64 %ox_i64
  %oxmr  = load i32, ptr %poxmr, align 4
  %oxmc  = load i32, ptr %poxmc, align 4
  %xr0   = select i1 %ns_b, i32 %oxmr, i32 %x_cr
  %xc0   = select i1 %ns_b, i32 %oxmc, i32 %x_cc
  %xr1   = select i1 %ns_b, i32 %x_cr, i32 %oxmr
  %xc1   = select i1 %ns_b, i32 %x_cc, i32 %oxmc
  %dcnt_x = load i32, ptr %p_dcnt, align 4
  %dcnt_xn = call i32 @avm_add_comp_mv_cand(ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, i32 %dcnt_x, i32 4, i32 %xr0, i32 %xc0, i32 %xr1, i32 %xc1, ptr %p_dpr, i32 2, ptr null, i32 8)
  store i32 %dcnt_xn, ptr %p_dcnt, align 4
  br label %push_xsngl
push_xsngl:
  %scnt_xn = call i32 @avm_add_c2s_cand(ptr %c_ref, ptr %c_r, ptr %c_c, i32 %scnt_x, i32 %ns_ref, i32 %x_cr, i32 %x_cc, ptr %p_spr)
  store i32 %scnt_xn, ptr %p_scnt, align 4
  ret void
is_sngl_nb:
  %nref0   = lshr i32 %fl, 2
  %nref    = and i32 %nref0, 15
  %cp_nb_tip = icmp eq i32 %nref, 7
  br i1 %cp_nb_tip, label %cp_nb_tip_chk, label %is_sngl_nb_norm

cp_nb_tip_chk:
  %p_ctr0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_ctr1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %ctr0   = load i32, ptr %p_ctr0, align 4
  %ctr1   = load i32, ptr %p_ctr1, align 4
  %ct_m0  = icmp eq i32 %ctr0, %ref0
  %ct_m1  = icmp eq i32 %ctr1, %ref1
  %ct_ok  = and i1 %ct_m0, %ct_m1
  br i1 %ct_ok, label %cp_nb_tip_do, label %exit

cp_nb_tip_do:
  %ct_typ = alloca i32, align 4
  %ct_txp = alloca i32, align 4
  call void @avm_tip_nb_tmv(ptr %ictx, i32 %nr, i32 %nc, i32 %nc_bw, i32 %nc_bh, ptr %ct_typ, ptr %ct_txp)
  %ct_ty  = load i32, ptr %ct_typ, align 4
  %ct_tx  = load i32, ptr %ct_txp, align 4
  %p_cts0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 6
  %p_cts1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 7
  %cts0   = load i32, ptr %p_cts0, align 4
  %cts1   = load i32, ptr %p_cts1, align 4
  %ct_s0y = call i32 @avm_tip_scale_tmv(i32 %ct_ty, i32 %cts0)
  %ct_s0x = call i32 @avm_tip_scale_tmv(i32 %ct_tx, i32 %cts0)
  %ct_s1y = call i32 @avm_tip_scale_tmv(i32 %ct_ty, i32 %cts1)
  %ct_s1x = call i32 @avm_tip_scale_tmv(i32 %ct_tx, i32 %cts1)
  %ct_c0y0 = add i32 %ct_s0y, %m0r
  %ct_c0x0 = add i32 %ct_s0x, %m0c
  %ct_c1y0 = add i32 %ct_s1y, %m0r
  %ct_c1x0 = add i32 %ct_s1x, %m0c
  %ct_c0y1 = call i32 @llvm.smax.i32(i32 %ct_c0y0, i32 -65535)
  %ct_c0y  = call i32 @llvm.smin.i32(i32 %ct_c0y1, i32 65535)
  %ct_c0x1 = call i32 @llvm.smax.i32(i32 %ct_c0x0, i32 -65535)
  %ct_c0x  = call i32 @llvm.smin.i32(i32 %ct_c0x1, i32 65535)
  %ct_c1y1 = call i32 @llvm.smax.i32(i32 %ct_c1y0, i32 -65535)
  %ct_c1y  = call i32 @llvm.smin.i32(i32 %ct_c1y1, i32 65535)
  %ct_c1x1 = call i32 @llvm.smax.i32(i32 %ct_c1x0, i32 -65535)
  %ct_c1x  = call i32 @llvm.smin.i32(i32 %ct_c1x1, i32 65535)
  %ct_cnt = load i32, ptr %p_cnt, align 4
  %ct_cnt_n = call i32 @avm_add_comp_mv_cand_w(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 %ct_cnt, i32 6, i32 %ct_c0y, i32 %ct_c0x, i32 %ct_c1y, i32 %ct_c1x, i32 %weight, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  store i32 %ct_cnt_n, ptr %p_cnt, align 4
  ret void

is_sngl_nb_norm:
  call void @avm_try_comp_mvtj(ptr %ictx, i32 %ref0, i32 %ref1, i32 %nref, i32 -1, i32 %m0r, i32 %m0c, i32 0, i32 0, i32 %b8x8, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %p_dpr)
  %is_r0   = icmp eq i32 %nref, %ref0
  %is_r1   = icmp eq i32 %nref, %ref1
  %m_ok    = or i1 %is_r0, %is_r1
  br i1 %m_ok, label %sngl_match, label %exit
sngl_match:
  %sg_gmr = select i1 %is_r0, i32 %gm0r, i32 %gm1r
  %sg_gmc = select i1 %is_r0, i32 %gm0c, i32 %gm1c
  %sm0r   = select i1 %nc_is_gmv, i32 %sg_gmr, i32 %m0r
  %sm0c   = select i1 %nc_is_gmv, i32 %sg_gmc, i32 %m0c
  %other_ref = select i1 %is_r0, i32 %ref1, i32 %ref0
  %scnt = load i32, ptr %p_scnt, align 4
  br label %find_o
find_o:
  %oi = phi i32 [ 0, %sngl_match ], [ %oin, %find_o_nxt ]
  %odone = icmp sge i32 %oi, %scnt
  br i1 %odone, label %push_sngl, label %find_o_chk
find_o_chk:
  %oi64 = zext i32 %oi to i64
  %porf = getelementptr inbounds i32, ptr %c_ref, i64 %oi64
  %orf  = load i32, ptr %porf, align 4
  %om   = icmp eq i32 %orf, %other_ref
  br i1 %om, label %found_o, label %find_o_nxt
find_o_nxt:
  %oin = add i32 %oi, 1
  br label %find_o
found_o:
  %pomr = getelementptr inbounds i32, ptr %c_r, i64 %oi64
  %pomc = getelementptr inbounds i32, ptr %c_c, i64 %oi64
  %omr  = load i32, ptr %pomr, align 4
  %omc  = load i32, ptr %pomc, align 4
  %cr0  = select i1 %is_r0, i32 %sm0r, i32 %omr
  %cc0  = select i1 %is_r0, i32 %sm0c, i32 %omc
  %cr1  = select i1 %is_r0, i32 %omr, i32 %sm0r
  %cc1  = select i1 %is_r0, i32 %omc, i32 %sm0c
  %dcnt = load i32, ptr %p_dcnt, align 4
  %dcnt_n = call i32 @avm_add_comp_mv_cand(ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, i32 %dcnt, i32 4, i32 %cr0, i32 %cc0, i32 %cr1, i32 %cc1, ptr %p_dpr, i32 2, ptr null, i32 8)
  store i32 %dcnt_n, ptr %p_dcnt, align 4
  br label %push_sngl
push_sngl:
  %scnt_n = call i32 @avm_add_c2s_cand(ptr %c_ref, ptr %c_r, ptr %c_c, i32 %scnt, i32 %nref, i32 %sm0r, i32 %sm0c, ptr %p_spr)
  store i32 %scnt_n, ptr %p_scnt, align 4
  ret void
exit:
  ret void
}

; Helper for compound mvtj-spc (dav2d refmvs.c:361-389)
define internal void @avm_try_comp_mvtj(ptr %ictx, i32 %ref0, i32 %ref1, i32 %nbr0, i32 %nbr1,
                                        i32 %m0r, i32 %m0c, i32 %m1r, i32 %m1c, i32 %b8x8,
                                        ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %p_dpr) {
entry:
  %p_use = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  %use_m = load i32, ptr %p_use, align 4
  %p_mta = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 155
  %mta   = load i32, ptr %p_mta, align 4
  %p_tj  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 153
  %traj  = load ptr, ptr %p_tj, align 8
  %ok0 = icmp ne i32 %use_m, 0
  %ok1 = icmp ne i32 %mta, 0
  %ok2 = icmp ne ptr %traj, null
  %ok3 = icmp ne i32 %ref0, %ref1
  %ok4 = icmp ult i32 %ref0, 7
  %ok5 = icmp ult i32 %ref1, 7
  %oka = and i1 %ok0, %ok1
  %okb = and i1 %oka, %ok2
  %okc = and i1 %okb, %ok3
  %okd = and i1 %okc, %ok4
  %ok  = and i1 %okd, %ok5
  br i1 %ok, label %chk_b12, label %exit
chk_b12:
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %iw8   = load i32, ptr %p_iw8, align 4
  %ih8   = load i32, ptr %p_ih8, align 4
  %tot8  = mul i32 %iw8, %ih8
  %b1_o0 = mul i32 %ref0, %tot8
  %b1_o  = add i32 %b1_o0, %b8x8
  %b1_64 = zext i32 %b1_o to i64
  %pb1   = getelementptr inbounds i32, ptr %traj, i64 %b1_64
  %b1_v  = load i32, ptr %pb1, align 4
  %b2_o0 = mul i32 %ref1, %tot8
  %b2_o  = add i32 %b2_o0, %b8x8
  %b2_64 = zext i32 %b2_o to i64
  %pb2   = getelementptr inbounds i32, ptr %traj, i64 %b2_64
  %b2_v  = load i32, ptr %pb2, align 4
  %b1_ok = icmp ne i32 %b1_v, -2147483648
  %b2_ok = icmp ne i32 %b2_v, -2147483648
  %b12_ok = and i1 %b1_ok, %b2_ok
  br i1 %b12_ok, label %lp_pre, label %exit
lp_pre:
  %pb1_y = getelementptr inbounds i16, ptr %pb1, i64 0
  %pb1_x = getelementptr inbounds i16, ptr %pb1, i64 1
  %pb2_y = getelementptr inbounds i16, ptr %pb2, i64 0
  %pb2_x = getelementptr inbounds i16, ptr %pb2, i64 1
  %b1_y16 = load i16, ptr %pb1_y, align 2
  %b1_x16 = load i16, ptr %pb1_x, align 2
  %b2_y16 = load i16, ptr %pb2_y, align 2
  %b2_x16 = load i16, ptr %pb2_x, align 2
  %b1_y = sext i16 %b1_y16 to i32
  %b1_x = sext i16 %b1_x16 to i32
  %b2_y = sext i16 %b2_y16 to i32
  %b2_x = sext i16 %b2_x16 to i32
  br label %lp
lp:
  %ni = phi i32 [ 0, %lp_pre ], [ 1, %lp_nxt ]
  %is0 = icmp eq i32 %ni, 0
  %nr  = select i1 %is0, i32 %nbr0, i32 %nbr1
  %my  = select i1 %is0, i32 %m0r,  i32 %m1r
  %mx  = select i1 %is0, i32 %m0c,  i32 %m1c
  %nr_ok = icmp ult i32 %nr, 7
  br i1 %nr_ok, label %chk_a, label %exit
chk_a:
  %a_o0 = mul i32 %nr, %tot8
  %a_o  = add i32 %a_o0, %b8x8
  %a_64 = zext i32 %a_o to i64
  %pa   = getelementptr inbounds i32, ptr %traj, i64 %a_64
  %a_v  = load i32, ptr %pa, align 4
  %a_ok = icmp ne i32 %a_v, -2147483648
  br i1 %a_ok, label %add_c, label %lp_nxt
add_c:
  %pa_y = getelementptr inbounds i16, ptr %pa, i64 0
  %pa_x = getelementptr inbounds i16, ptr %pa, i64 1
  %a_y16 = load i16, ptr %pa_y, align 2
  %a_x16 = load i16, ptr %pa_x, align 2
  %a_y = sext i16 %a_y16 to i32
  %a_x = sext i16 %a_x16 to i32
  %c0y0 = add i32 %my, %b1_y
  %c0y1 = sub i32 %c0y0, %a_y
  %c0x0 = add i32 %mx, %b1_x
  %c0x1 = sub i32 %c0x0, %a_x
  %c1y0 = add i32 %my, %b2_y
  %c1y1 = sub i32 %c1y0, %a_y
  %c1x0 = add i32 %mx, %b2_x
  %c1x1 = sub i32 %c1x0, %a_x
  %c0y2 = call i32 @llvm.smax.i32(i32 %c0y1, i32 -65535)
  %c0y  = call i32 @llvm.smin.i32(i32 %c0y2, i32 65535)
  %c0x2 = call i32 @llvm.smax.i32(i32 %c0x1, i32 -65535)
  %c0x  = call i32 @llvm.smin.i32(i32 %c0x2, i32 65535)
  %c1y2 = call i32 @llvm.smax.i32(i32 %c1y1, i32 -65535)
  %c1y  = call i32 @llvm.smin.i32(i32 %c1y2, i32 65535)
  %c1x2 = call i32 @llvm.smax.i32(i32 %c1x1, i32 -65535)
  %c1x  = call i32 @llvm.smin.i32(i32 %c1x2, i32 65535)
  %dc   = load i32, ptr %p_dcnt, align 4
  %dcn  = call i32 @avm_add_comp_mv_cand(ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, i32 %dc, i32 4, i32 %c0y, i32 %c0x, i32 %c1y, i32 %c1x, ptr %p_dpr, i32 2, ptr null, i32 8)
  store i32 %dcn, ptr %p_dcnt, align 4
  br label %lp_nxt
lp_nxt:
  br i1 %is0, label %lp, label %exit
exit:
  ret void
}

define void @avm_setup_comp_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                        i32 %ref0, i32 %ref1,
                                        ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c) {
entry:
  tail call void @avm_setup_comp_ref_mv_list_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref0, i32 %ref1, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr null)
  ret void
}

define void @avm_setup_comp_ref_mv_list_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                            i32 %ref0, i32 %ref1,
                                            ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %scwp) {
entry:
  %d0r = alloca [8 x i32], align 4
  %d0c = alloca [8 x i32], align 4
  %d1r = alloca [8 x i32], align 4
  %d1c = alloca [8 x i32], align 4
  %stk_w = alloca [8 x i32], align 4
  call void @llvm.memset.p0.i64(ptr align 4 %stk_w, i8 0, i64 32, i1 false)
  %c_ref = alloca [4 x i32], align 4
  %c_r   = alloca [4 x i32], align 4
  %c_c   = alloca [4 x i32], align 4
  %p_cnt  = alloca i32, align 4
  %p_dcnt = alloca i32, align 4
  %p_scnt = alloca i32, align 4
  %p_pr   = alloca i32, align 4
  %p_dpr  = alloca i32, align 4
  %p_spr  = alloca i32, align 4
  %p_gm0r = alloca i32, align 4
  %p_gm0c = alloca i32, align 4
  %p_gm1r = alloca i32, align 4
  %p_gm1c = alloca i32, align 4
  store i32 0, ptr %p_cnt, align 4
  store i32 0, ptr %p_dcnt, align 4
  store i32 0, ptr %p_scnt, align 4
  store i32 0, ptr %p_pr, align 4
  store i32 0, ptr %p_dpr, align 4
  store i32 0, ptr %p_spr, align 4
  call void @avm_cur_gmv_2d(ptr %ictx, i32 %ref0, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %p_gm0r, ptr %p_gm0c)
  call void @avm_cur_gmv_2d(ptr %ictx, i32 %ref1, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %p_gm1r, ptr %p_gm1c)
  %gm0r = load i32, ptr %p_gm0r, align 4
  %gm0c = load i32, ptr %p_gm0c, align 4
  %gm1r = load i32, ptr %p_gm1r, align 4
  %gm1c = load i32, ptr %p_gm1c, align 4
  call void @llvm.memset.p0.i64(ptr align 4 %s0r, i8 0, i64 32, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %s0c, i8 0, i64 32, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %s1r, i8 0, i64 32, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %s1c, i8 0, i64 32, i1 false)
  %init_cw = icmp ne ptr %scwp, null
  br i1 %init_cw, label %cw_init, label %cw_init_done
cw_init:
  store <8 x i32> <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>, ptr %scwp, align 4
  br label %cw_init_done
cw_init_done:

  %rm1  = sub i32 %mi_row, 1
  %cm1  = sub i32 %mi_col, 1
  %bm1  = sub i32 %bw_mi, 1
  %bhm1 = sub i32 %bh_mi, 1
  %r_bot = add i32 %mi_row, %bhm1
  %c_rgt = add i32 %mi_col, %bm1
  %r_bl  = add i32 %mi_row, %bh_mi
  %c_tr  = add i32 %mi_col, %bw_mi

  %p_sbidx_mv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx_mv = load i32, ptr %p_sbidx_mv, align 4
  %sbmi_mv  = shl i32 16, %sbidx_mv
  %sbmsk_mv = sub i32 %sbmi_mv, 1
  %r_mod16 = and i32 %mi_row, %sbmsk_mv
  %is_sbb  = icmp eq i32 %r_mod16, 0
  %acol    = and i32 %mi_col, -2
  %bw_le2  = icmp sle i32 %bw_mi, 2
  %bm2     = sub i32 %bw_mi, 2
  %sbb_r0_gt2 = add i32 %acol, %bm2
  %sbb_r0  = select i1 %bw_le2, i32 %acol, i32 %sbb_r0_gt2
  %r0_col  = select i1 %is_sbb, i32 %sbb_r0, i32 %c_rgt
  %r1_col  = select i1 %is_sbb, i32 %acol, i32 %mi_col
  %gt1     = icmp sgt i32 %bw_mi, 1
  %gt2     = icmp sgt i32 %bw_mi, 2
  %r1_ok   = select i1 %is_sbb, i1 %gt2, i1 %gt1
  %sbb_r2_le2 = add i32 %acol, 2
  %sbb_r2_gt2 = add i32 %acol, %bw_mi
  %sbb_r2  = select i1 %bw_le2, i32 %sbb_r2_le2, i32 %sbb_r2_gt2
  %r2_col  = select i1 %is_sbb, i32 %sbb_r2, i32 %c_tr
  %sbb_r3  = sub i32 %acol, 2
  %r3_col  = select i1 %is_sbb, i32 %sbb_r3, i32 %cm1
  %p_iw8_cb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %iw8_cb   = load i32, ptr %p_iw8_cb, align 4
  %cb8y     = lshr i32 %mi_row, 1
  %cb8x     = lshr i32 %mi_col, 1
  %cb8y_m   = mul i32 %cb8y, %iw8_cb
  %b8x8     = add i32 %cb8y_m, %cb8x

  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %r_bot, i32 %cm1, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 1, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  %r0_ge_c = icmp sge i32 %r0_col, %mi_col
  %r0_wt   = zext i1 %r0_ge_c to i32
  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %rm1, i32 %r0_col, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 %r0_wt, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  %bh_gt1_c = icmp sgt i32 %bh_mi, 1
  br i1 %bh_gt1_c, label %s_lt, label %chk_r1
s_lt:
  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %mi_row, i32 %cm1, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 1, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  br label %chk_r1
chk_r1:
  br i1 %r1_ok, label %s_r1, label %s_bl_tr
s_r1:
  %r1_eq_c = icmp eq i32 %r1_col, %mi_col
  %r1_wt   = zext i1 %r1_eq_c to i32
  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %rm1, i32 %r1_col, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 %r1_wt, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  br label %s_bl_tr
s_bl_tr:
  %c_mod16 = and i32 %mi_col, %sbmsk_mv
  %r_bl_mod16 = and i32 %r_bl, %sbmsk_mv
  %bl_in_sb = icmp ne i32 %r_bl_mod16, 0
  %bl_le16  = icmp sle i32 %bh_mi, 16
  %tr_le16  = icmp sle i32 %bw_mi, 16
  %bl_ok    = and i1 %bl_in_sb, %bl_le16
  br i1 %bl_ok, label %do_bl, label %chk_tr
do_bl:
  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %r_bl, i32 %cm1, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 1, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  br label %chk_tr
chk_tr:
  br i1 %tr_le16, label %tr_chk_sbb, label %s_tl
tr_chk_sbb:
  br i1 %is_sbb, label %do_tr, label %tr_chk_insb
tr_chk_insb:
  %tr_mcol = add i32 %c_mod16, %bw_mi
  %tr_in_sb = icmp slt i32 %tr_mcol, %sbmi_mv
  %p_core_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core_tr = load ptr, ptr %p_core_tr, align 8
  %p_r0_tr = getelementptr inbounds %AvmCoreCtx, ptr %core_tr, i32 0, i32 50
  %r0_tr = load i32, ptr %p_r0_tr, align 4
  %tr_in_r = icmp sge i32 %rm1, %r0_tr
  %p_mic_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mic_tr = load i32, ptr %p_mic_tr, align 4
  %tr_in_c = icmp slt i32 %c_tr, %mic_tr
  %tr_in0 = and i1 %tr_in_sb, %tr_in_r
  %tr_in  = and i1 %tr_in0, %tr_in_c
  br i1 %tr_in, label %tr_chk_coded, label %s_tl
tr_chk_coded:
  %p_tr_mi = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %c_tr)
  %tr_w0 = load i32, ptr %p_tr_mi, align 4
  %tr_pad = lshr i32 %tr_w0, 16
  %tr_coded = icmp ne i32 %tr_pad, 0
  br i1 %tr_coded, label %do_tr, label %s_tl
do_tr:
  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %rm1, i32 %r2_col, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 1, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  br label %s_tl
s_tl:
  ; Compound TMVP (right after TR, before TL; gated by ref0 != ref1 || skip_mode per dav2d refmvs.c:758-759)
  %is_skip_mc = icmp ne ptr %scwp, null
  %diff_ref_c = icmp ne i32 %ref0, %ref1
  %do_tmvp_c  = or i1 %diff_ref_c, %is_skip_mc
  br i1 %do_tmvp_c, label %do_tl_tmvp, label %do_tl_spc
do_tl_tmvp:
  call void @avm_add_tmvp_comp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref0, i32 %ref1, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, ptr %p_cnt, ptr %p_pr)
  br label %do_tl_spc
do_tl_spc:
  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %rm1, i32 %r3_col, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 0, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  %ro_cnt_c = load i32, ptr %p_cnt, align 4
  %bw_eq1_ca = icmp eq i32 %bw_mi, 1
  %bw_eq1_ci = zext i1 %bw_eq1_ca to i32
  %adj_b_ca  = and i32 %mi_col, %bw_eq1_ci
  %adj_v_ca  = sub i32 3, %adj_b_ca
  %cm3       = sub i32 %mi_col, %adj_v_ca
  %cm3_ok = icmp sge i32 %cm3, 0
  br i1 %cm3_ok, label %chk_na_bot, label %merge_der
chk_na_bot:
  %p_mir_n2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %mir_n2   = load i32, ptr %p_mir_n2, align 4
  %nb_in_r  = icmp slt i32 %r_bot, %mir_n2
  br i1 %nb_in_r, label %chk_na_bot_bs, label %chk_na_top
chk_na_bot_bs:
  %p_eb2  = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm3)
  %p_ab2  = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm1)
  %w_eb2  = load i32, ptr %p_eb2, align 4
  %w_ab2  = load i32, ptr %p_ab2, align 4
  %bs_eb20 = lshr i32 %w_eb2, 16
  %bs_ab20 = lshr i32 %w_ab2, 16
  %bs_eb2 = and i32 %bs_eb20, 16191
  %bs_ab2 = and i32 %bs_ab20, 16191
  %bw_eb2 = and i32 %bs_eb2, 63
  %lt3_b2 = icmp slt i32 %bw_eb2, 3
  %neq_b2 = icmp ne i32 %bs_eb2, %bs_ab2
  %do_eb2 = or i1 %lt3_b2, %neq_b2
  br i1 %do_eb2, label %run_na_bot, label %chk_na_top
run_na_bot:
  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %r_bot, i32 %cm3, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 0, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  br label %chk_na_top
chk_na_top:
  %bh_gt1 = icmp sgt i32 %bh_mi, 1
  br i1 %bh_gt1, label %chk_na_top_bs, label %merge_der
chk_na_top_bs:
  %p_et2  = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm3)
  %p_at2  = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm1)
  %w_et2  = load i32, ptr %p_et2, align 4
  %w_at2  = load i32, ptr %p_at2, align 4
  %bs_et20 = lshr i32 %w_et2, 16
  %bs_at20 = lshr i32 %w_at2, 16
  %bs_et2 = and i32 %bs_et20, 16191
  %bs_at2 = and i32 %bs_at20, 16191
  %bw_et2 = and i32 %bs_et2, 63
  %lt3_t2 = icmp slt i32 %bw_et2, 3
  %neq_t2 = icmp ne i32 %bs_et2, %bs_at2
  %do_et2 = or i1 %lt3_t2, %neq_t2
  br i1 %do_et2, label %na_gt1, label %merge_der
na_gt1:
  call void @avm_scan_comp_mv_pos(ptr %ictx, i32 %mi_row, i32 %cm3, i32 %ref0, i32 %ref1, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %stk_w, i32 0, ptr %p_cnt, ptr %d0r, ptr %d0c, ptr %d1r, ptr %d1c, ptr %p_dcnt, ptr %c_ref, ptr %c_r, ptr %c_c, ptr %p_scnt, ptr %p_pr, ptr %p_dpr, ptr %p_spr, ptr %scwp, i32 %b8x8)
  br label %merge_der
merge_der:
  %p_s16_drlr_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16_drlr_c   = load i32, ptr %p_s16_drlr_c, align 4
  %drlr_0_c     = lshr i32 %s16_drlr_c, 30
  %drlr_m_c     = and i32 %drlr_0_c, 3
  %ro_on0_c     = icmp eq i32 %drlr_m_c, 1
  %ro_on1_c     = icmp sge i32 %ro_cnt_c, 2
  %ro_on_c      = and i1 %ro_on0_c, %ro_on1_c
  %ro_ad0_c     = icmp eq i32 %drlr_m_c, 2
  %ro_ad1_c     = icmp sge i32 %ro_cnt_c, 4
  %ro_ad_c      = and i1 %ro_ad0_c, %ro_ad1_c
  %do_ro_c      = or i1 %ro_on_c, %ro_ad_c
  br i1 %do_ro_c, label %drlr_init_c, label %merge_der_go_c
drlr_init_c:
  %maxw_0_c = load i32, ptr %stk_w, align 4
  br label %drlr_lp_c
drlr_lp_c:
  %rn_c = phi i32 [ 1, %drlr_init_c ], [ %rn_nc, %drlr_nx_c ]
  %mi_c = phi i32 [ 0, %drlr_init_c ], [ %mi_nc, %drlr_nx_c ]
  %mw_c = phi i32 [ %maxw_0_c, %drlr_init_c ], [ %mw_nc, %drlr_nx_c ]
  %rd_c = icmp sge i32 %rn_c, %ro_cnt_c
  br i1 %rd_c, label %drlr_swap_chk_c, label %drlr_b_c
drlr_b_c:
  %rn64_c = zext i32 %rn_c to i64
  %prw_c  = getelementptr inbounds i32, ptr %stk_w, i64 %rn64_c
  %rw_c   = load i32, ptr %prw_c, align 4
  %gt_c   = icmp sgt i32 %rw_c, %mw_c
  %mw_nc  = select i1 %gt_c, i32 %rw_c, i32 %mw_c
  %mi_nc  = select i1 %gt_c, i32 %rn_c, i32 %mi_c
  br label %drlr_nx_c
drlr_nx_c:
  %rn_nc = add i32 %rn_c, 1
  br label %drlr_lp_c
drlr_swap_chk_c:
  %need_sw_c = icmp ne i32 %mi_c, 0
  br i1 %need_sw_c, label %drlr_swap_c, label %merge_der_go_c
drlr_swap_c:
  %mi64_c = zext i32 %mi_c to i64
  %pm0r = getelementptr inbounds i32, ptr %s0r, i64 %mi64_c
  %pm0c = getelementptr inbounds i32, ptr %s0c, i64 %mi64_c
  %pm1r = getelementptr inbounds i32, ptr %s1r, i64 %mi64_c
  %pm1c = getelementptr inbounds i32, ptr %s1c, i64 %mi64_c
  %v0r_0 = load i32, ptr %s0r, align 4
  %v0c_0 = load i32, ptr %s0c, align 4
  %v1r_0 = load i32, ptr %s1r, align 4
  %v1c_0 = load i32, ptr %s1c, align 4
  %v0r_m = load i32, ptr %pm0r, align 4
  %v0c_m = load i32, ptr %pm0c, align 4
  %v1r_m = load i32, ptr %pm1r, align 4
  %v1c_m = load i32, ptr %pm1c, align 4
  store i32 %v0r_m, ptr %s0r, align 4
  store i32 %v0c_m, ptr %s0c, align 4
  store i32 %v1r_m, ptr %s1r, align 4
  store i32 %v1c_m, ptr %s1c, align 4
  store i32 %v0r_0, ptr %pm0r, align 4
  store i32 %v0c_0, ptr %pm0c, align 4
  store i32 %v1r_0, ptr %pm1r, align 4
  store i32 %v1c_0, ptr %pm1c, align 4
  %has_scw_c = icmp ne ptr %scwp, null
  br i1 %has_scw_c, label %drlr_sw_cw, label %merge_der_go_c
drlr_sw_cw:
  %pmcw = getelementptr inbounds i32, ptr %scwp, i64 %mi64_c
  %vcw0 = load i32, ptr %scwp, align 4
  %vcwm = load i32, ptr %pmcw, align 4
  store i32 %vcwm, ptr %scwp, align 4
  store i32 %vcw0, ptr %pmcw, align 4
  br label %merge_der_go_c
merge_der_go_c:
  %p_mdrl_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 21
  %mdrl_s = load i32, ptr %p_mdrl_s, align 4
  %max_der = add i32 %mdrl_s, 1
  %dcnt = load i32, ptr %p_dcnt, align 4
  br label %md_l
md_l:
  %di = phi i32 [ 0, %merge_der_go_c ], [ %di_n, %md_b ]
  %ddone = icmp sge i32 %di, %dcnt
  br i1 %ddone, label %clamp_stk, label %md_b
md_b:
  %di64 = zext i32 %di to i64
  %pd0r = getelementptr inbounds [8 x i32], ptr %d0r, i64 0, i64 %di64
  %pd0c = getelementptr inbounds [8 x i32], ptr %d0c, i64 0, i64 %di64
  %pd1r = getelementptr inbounds [8 x i32], ptr %d1r, i64 0, i64 %di64
  %pd1c = getelementptr inbounds [8 x i32], ptr %d1c, i64 0, i64 %di64
  %vr0 = load i32, ptr %pd0r, align 4
  %vc0 = load i32, ptr %pd0c, align 4
  %vr1 = load i32, ptr %pd1r, align 4
  %vc1 = load i32, ptr %pd1c, align 4
  %c_cur = load i32, ptr %p_cnt, align 4
  %c_new = call i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, i32 %c_cur, i32 %max_der, i32 %vr0, i32 %vc0, i32 %vr1, i32 %vc1, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  store i32 %c_new, ptr %p_cnt, align 4
  %di_n = add i32 %di, 1
  br label %md_l
clamp_stk:
  call void @avm_refmvs_bank_query(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref0, i32 %ref1, ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, ptr %scwp, ptr %p_cnt, i32 %max_der, ptr %p_pr)
  ; Spec (dav2d/src/refmvs.c:665-668, 990-998): clamp all compound mvstack[0..cnt-1] BEFORE GMV
  ; Use frame dimensions iw4=((fw+7)>>3)<<1, ih4=((fh+7)>>3)<<1 (NOT tile r1!)
  %p_fw_cl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_fh_cl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fw_cl   = load i32, ptr %p_fw_cl, align 4
  %fh_cl   = load i32, ptr %p_fh_cl, align 4
  %fwp7_cl = add i32 %fw_cl, 7
  %fhp7_cl = add i32 %fh_cl, 7
  %iw8_cl  = lshr i32 %fwp7_cl, 3
  %ih8_cl  = lshr i32 %fhp7_cl, 3
  %mic_cl  = shl i32 %iw8_cl, 1
  %mir_cl  = shl i32 %ih8_cl, 1
  %mnx0 = add i32 %mi_col, %bw_mi
  %mnx1 = add i32 %mnx0, 4
  %mnx2 = sub i32 0, %mnx1
  %minx = shl i32 %mnx2, 5
  %mny0 = add i32 %mi_row, %bh_mi
  %mny1 = add i32 %mny0, 4
  %mny2 = sub i32 0, %mny1
  %miny = shl i32 %mny2, 5
  %mxx0 = sub i32 %mic_cl, %mi_col
  %mxx1 = add i32 %mxx0, 4
  %maxx = shl i32 %mxx1, 5
  %mxy0 = sub i32 %mir_cl, %mi_row
  %mxy1 = add i32 %mxy0, 4
  %maxy = shl i32 %mxy1, 5
  %cl_cnt = load i32, ptr %p_cnt, align 4
  br label %cl_l
cl_l:
  %ci = phi i32 [ 0, %clamp_stk ], [ %ci_n, %cl_b ]
  %cd = icmp sge i32 %ci, %cl_cnt
  br i1 %cd, label %add_gm, label %cl_b
cl_b:
  %ci64 = zext i32 %ci to i64
  %p0r = getelementptr inbounds i32, ptr %s0r, i64 %ci64
  %p0c = getelementptr inbounds i32, ptr %s0c, i64 %ci64
  %p1r = getelementptr inbounds i32, ptr %s1r, i64 %ci64
  %p1c = getelementptr inbounds i32, ptr %s1c, i64 %ci64
  %v0r = load i32, ptr %p0r, align 4
  %v0c = load i32, ptr %p0c, align 4
  %v1r = load i32, ptr %p1r, align 4
  %v1c = load i32, ptr %p1c, align 4
  %v0ra = call i32 @llvm.smax.i32(i32 %v0r, i32 %miny)
  %v0rb = call i32 @llvm.smin.i32(i32 %v0ra, i32 %maxy)
  %v0ca = call i32 @llvm.smax.i32(i32 %v0c, i32 %minx)
  %v0cb = call i32 @llvm.smin.i32(i32 %v0ca, i32 %maxx)
  %v1ra = call i32 @llvm.smax.i32(i32 %v1r, i32 %miny)
  %v1rb = call i32 @llvm.smin.i32(i32 %v1ra, i32 %maxy)
  %v1ca = call i32 @llvm.smax.i32(i32 %v1c, i32 %minx)
  %v1cb = call i32 @llvm.smin.i32(i32 %v1ca, i32 %maxx)
  store i32 %v0rb, ptr %p0r, align 4
  store i32 %v0cb, ptr %p0c, align 4
  store i32 %v1rb, ptr %p1r, align 4
  store i32 %v1cb, ptr %p1c, align 4
  %ci_n = add i32 %ci, 1
  br label %cl_l
add_gm:
  %c_pre = load i32, ptr %p_cnt, align 4
  %has_sp = icmp slt i32 %c_pre, 6
  br i1 %has_sp, label %do_gm, label %exit
do_gm:
  %c_gm = call i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, i32 %c_pre, i32 6, i32 %gm0r, i32 %gm0c, i32 %gm1r, i32 %gm1c, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  %min_wh = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %ext_gt8 = icmp sgt i32 %min_wh, 8
  %ext_ge2 = icmp sge i32 %c_gm, 2
  %ext_lt6 = icmp slt i32 %c_gm, 6
  %do_e0   = and i1 %ext_gt8, %ext_ge2
  %do_e1   = and i1 %do_e0, %ext_lt6
  br i1 %do_e1, label %ext_c1, label %exit
ext_c1:
  %qr0_0 = load i32, ptr %s0r, align 4
  %qc0_0 = load i32, ptr %s0c, align 4
  %qr1_0 = load i32, ptr %s1r, align 4
  %qc1_0 = load i32, ptr %s1c, align 4
  %p_r0_1 = getelementptr inbounds i32, ptr %s0r, i64 1
  %p_c0_1 = getelementptr inbounds i32, ptr %s0c, i64 1
  %p_r1_1 = getelementptr inbounds i32, ptr %s1r, i64 1
  %p_c1_1 = getelementptr inbounds i32, ptr %s1c, i64 1
  %qr0_1 = load i32, ptr %p_r0_1, align 4
  %qc0_1 = load i32, ptr %p_c0_1, align 4
  %qr1_1 = load i32, ptr %p_r1_1, align 4
  %qc1_1 = load i32, ptr %p_c1_1, align 4
  %ec1 = call i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, i32 %c_gm, i32 6, i32 %qr0_0, i32 %qc0_1, i32 %qr1_0, i32 %qc1_1, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  %ec2 = call i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, i32 %ec1, i32 6, i32 %qr0_1, i32 %qc0_0, i32 %qr1_1, i32 %qc1_0, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  %ext_gt2 = icmp sgt i32 %c_gm, 2
  br i1 %ext_gt2, label %ext_c2, label %exit
ext_c2:
  %p_r0_2 = getelementptr inbounds i32, ptr %s0r, i64 2
  %p_c0_2 = getelementptr inbounds i32, ptr %s0c, i64 2
  %p_r1_2 = getelementptr inbounds i32, ptr %s1r, i64 2
  %p_c1_2 = getelementptr inbounds i32, ptr %s1c, i64 2
  %qr0_2 = load i32, ptr %p_r0_2, align 4
  %qc0_2 = load i32, ptr %p_c0_2, align 4
  %qr1_2 = load i32, ptr %p_r1_2, align 4
  %qc1_2 = load i32, ptr %p_c1_2, align 4
  %ec3 = call i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, i32 %ec2, i32 6, i32 %qr0_0, i32 %qc0_2, i32 %qr1_0, i32 %qc1_2, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  %ec4 = call i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, i32 %ec3, i32 6, i32 %qr0_2, i32 %qc0_0, i32 %qr1_2, i32 %qc1_0, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  %ec5 = call i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, i32 %ec4, i32 6, i32 %qr0_1, i32 %qc0_2, i32 %qr1_1, i32 %qc1_2, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  %ec6 = call i32 @avm_add_comp_mv_cand(ptr %s0r, ptr %s0c, ptr %s1r, ptr %s1c, i32 %ec5, i32 6, i32 %qr0_2, i32 %qc0_1, i32 %qr1_2, i32 %qc1_1, ptr %p_pr, i32 16, ptr %scwp, i32 8)
  br label %exit
exit:
  ret void
}

; ============================================================================
; 4. Clipped Block Copy & Inter Block / Partition Decoder
; ============================================================================

define internal void @avm_inter_copy_clipped(ptr %dst, i32 %dst_stride, ptr %src, i32 %src_stride,
                                             i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %pw, i32 %ph) {
entry:
  %rx = sub i32 %pw, %bx
  %ry = sub i32 %ph, %by
  %cw = call i32 @llvm.smin.i32(i32 %bw, i32 %rx)
  %ch = call i32 @llvm.smin.i32(i32 %bh, i32 %ry)
  %okw = icmp sgt i32 %cw, 0
  %okh = icmp sgt i32 %ch, 0
  %ok = and i1 %okw, %okh
  br i1 %ok, label %loop, label %exit
loop:
  %y = phi i32 [ 0, %entry ], [ %y_n, %loop ]
  %dy = add i32 %by, %y
  %doff = mul i32 %dy, %dst_stride
  %didx = add i32 %doff, %bx
  %didx64 = sext i32 %didx to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %didx64
  %soff = mul i32 %y, %src_stride
  %soff64 = sext i32 %soff to i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %soff64
  %cw64 = sext i32 %cw to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %cw64, i1 false)
  %y_n = add i32 %y, 1
  %done = icmp sge i32 %y_n, %ch
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @avm_inter_load_clipped(ptr %dst, i32 %dst_stride, ptr %src, i32 %src_stride,
                                             i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %pw, i32 %ph) {
entry:
  %rx = sub i32 %pw, %bx
  %ry = sub i32 %ph, %by
  %cw = call i32 @llvm.smin.i32(i32 %bw, i32 %rx)
  %ch = call i32 @llvm.smin.i32(i32 %bh, i32 %ry)
  %okw = icmp sgt i32 %cw, 0
  %okh = icmp sgt i32 %ch, 0
  %ok = and i1 %okw, %okh
  br i1 %ok, label %loop, label %exit
loop:
  %y = phi i32 [ 0, %entry ], [ %y_n, %loop ]
  %sy = add i32 %by, %y
  %soff = mul i32 %sy, %src_stride
  %sidx = add i32 %soff, %bx
  %sidx64 = sext i32 %sidx to i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %sidx64
  %doff = mul i32 %y, %dst_stride
  %doff64 = sext i32 %doff to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %doff64
  %cw64 = sext i32 %cw to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %cw64, i1 false)
  %y_n = add i32 %y, 1
  %done = icmp sge i32 %y_n, %ch
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Decode one leaf block in an INTER frame (handles BOTH intra and inter blocks!)
; Helper: exact AV2 get_comp_ctx (dav2d/src/env.h:140)
; Returns 0..4 using neighbors_line_buffer[0..1] (has_n0/n0_fl, has_n1/n1_fl) and ref_dist[0..6]
define i32 @avm_calc_comp_ctx(ptr %ictx, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl) {
entry:
  br i1 %has_n0, label %chk_n1, label %ret1
ret1:
  ret i32 1
chk_n1:
  %n0_inter = and i32 %n0_fl, 1
  %n0_is_i  = icmp ne i32 %n0_inter, 0
  %n0_cp0   = lshr i32 %n0_fl, 10
  %n0_cp    = and i32 %n0_cp0, 1
  %n0_is_c  = icmp ne i32 %n0_cp, 0
  %n0_rf0   = lshr i32 %n0_fl, 2
  %n0_rf    = and i32 %n0_rf0, 15
  %n0_rf64  = zext i32 %n0_rf to i64
  %n0_rfcl  = call i32 @llvm.smin.i32(i32 %n0_rf, i32 6)
  %n0_rfc64 = zext i32 %n0_rfcl to i64
  %p_d0     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %n0_rfc64
  %d0_v     = load i32, ptr %p_d0, align 4
  %d0_past_r = icmp slt i32 %d0_v, 0
  %n0_is_tip = icmp eq i32 %n0_rf, 7
  %d0_past  = select i1 %n0_is_tip, i1 true, i1 %d0_past_r
  %n0_p1    = and i1 %n0_is_i, %d0_past
  br i1 %has_n1, label %two_nb, label %one_nb
one_nb:
  %r_1c = zext i1 %n0_p1 to i32
  %r_1  = select i1 %n0_is_c, i32 3, i32 %r_1c
  ret i32 %r_1
two_nb:
  %n1_inter = and i32 %n1_fl, 1
  %n1_is_i  = icmp ne i32 %n1_inter, 0
  %n1_cp0   = lshr i32 %n1_fl, 10
  %n1_cp    = and i32 %n1_cp0, 1
  %n1_is_c  = icmp ne i32 %n1_cp, 0
  %n1_rf0   = lshr i32 %n1_fl, 2
  %n1_rf    = and i32 %n1_rf0, 15
  %n1_rfcl  = call i32 @llvm.smin.i32(i32 %n1_rf, i32 6)
  %n1_rfc64 = zext i32 %n1_rfcl to i64
  %p_d1     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %n1_rfc64
  %d1_v     = load i32, ptr %p_d1, align 4
  %d1_past_r = icmp slt i32 %d1_v, 0
  %n1_is_tip = icmp eq i32 %n1_rf, 7
  %d1_past  = select i1 %n1_is_tip, i1 true, i1 %d1_past_r
  %n1_p1    = and i1 %n1_is_i, %d1_past
  %both_c   = and i1 %n0_is_c, %n1_is_c
  br i1 %both_c, label %ret4, label %chk_n0c
ret4:
  ret i32 4
chk_n0c:
  br i1 %n0_is_c, label %n0c_n1s, label %chk_n1c
n0c_n1s:
  ; refdir[refb1]: 1 if past, 0 if future, -1 (nonzero) if intra! -> !intrabc && refdir != 0 -> !is_i || d1_past
  %n1_nz = or i1 %d1_past, %n1_is_i
  %n1_dir_nz = select i1 %n1_is_i, i1 %d1_past, i1 true
  %r_2a = select i1 %n1_dir_nz, i32 3, i32 2
  ret i32 %r_2a
chk_n1c:
  br i1 %n1_is_c, label %n1c_n0s, label %both_s
n1c_n0s:
  %n0_dir_nz = select i1 %n0_is_i, i1 %d0_past, i1 true
  %r_2b = select i1 %n0_dir_nz, i32 3, i32 2
  ret i32 %r_2b
both_s:
  %x01 = xor i1 %n0_p1, %n1_p1
  %r_01 = zext i1 %x01 to i32
  ret i32 %r_01
}

; Shared AV2 get_filter_ctx (dav2d/src/env.h:120-138) for BOTH single-ref (0..3) and compound (4..7)
define i32 @avm_calc_filter_ctx(ptr %ictx, i32 %mi_row, i1 %has_a, i32 %afl, i32 %ar1, i1 %has_l, i32 %lfl, i32 %lr1,
                                i1 %ok_lb, i32 %flb, i32 %lbr1, i1 %ok_ar, i32 %far, i32 %arr1, i32 %ref0, i1 %is_comp) {
entry:
  %p_sbidx = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx   = load i32, ptr %p_sbidx, align 4
  %sbmi    = shl i32 16, %sbidx
  %sbmsk   = sub i32 %sbmi, 1
  %rm      = and i32 %mi_row, %sbmsk
  %not_sbb = icmp ne i32 %rm, 0
  %ok_ar_n = and i1 %ok_ar, %not_sbb
  %has_a_n = and i1 %has_a, %not_sbb

  %no_lb   = xor i1 %ok_lb, true
  %n0_ar   = and i1 %no_lb, %ok_ar_n
  %not_ar  = xor i1 %ok_ar_n, true
  %no_ar   = and i1 %no_lb, %not_ar
  %n0_l    = and i1 %no_ar, %has_l
  %not_l   = xor i1 %has_l, true
  %no_l    = and i1 %no_ar, %not_l
  %n0_a    = and i1 %no_l, %has_a_n
  %h0_0    = or i1 %ok_lb, %n0_ar
  %h0_1    = or i1 %h0_0, %n0_l
  %has_n0  = or i1 %h0_1, %n0_a
  %v0_0    = select i1 %n0_a, i32 %afl, i32 0
  %v0_1    = select i1 %n0_l, i32 %lfl, i32 %v0_0
  %v0_2    = select i1 %n0_ar, i32 %far, i32 %v0_1
  %nb0_fl  = select i1 %ok_lb, i32 %flb, i32 %v0_2
  %r0_0    = select i1 %n0_a, i32 %ar1, i32 0
  %r0_1    = select i1 %n0_l, i32 %lr1, i32 %r0_0
  %r0_2    = select i1 %n0_ar, i32 %arr1, i32 %r0_1
  %nb0_r1  = select i1 %ok_lb, i32 %lbr1, i32 %r0_2

  %n1_ar   = and i1 %ok_lb, %ok_ar_n
  %n1_l0   = and i1 %ok_lb, %not_ar
  %n1_l1   = or i1 %n1_l0, %n0_ar
  %n1_l    = and i1 %n1_l1, %has_l
  %n1_a0   = and i1 %n1_l1, %not_l
  %n1_a1   = or i1 %n1_a0, %n0_l
  %n1_a    = and i1 %n1_a1, %has_a_n
  %h1_0    = or i1 %n1_ar, %n1_l
  %has_n1  = or i1 %h1_0, %n1_a
  %v1_0    = select i1 %n1_a, i32 %afl, i32 0
  %v1_1    = select i1 %n1_l, i32 %lfl, i32 %v1_0
  %nb1_fl  = select i1 %n1_ar, i32 %far, i32 %v1_1
  %r1_0    = select i1 %n1_a, i32 %ar1, i32 0
  %r1_1    = select i1 %n1_l, i32 %lr1, i32 %r1_0
  %nb1_r1  = select i1 %n1_ar, i32 %arr1, i32 %r1_1

  ; Match nb0: inter && (nb0.ref0 == ref0 || (nb0.is_comp && nb0.ref1 == ref0))
  %n0_i0   = and i32 %nb0_fl, 1
  %n0_ib   = icmp ne i32 %n0_i0, 0
  %n0_r0   = lshr i32 %nb0_fl, 2
  %n0_rf   = and i32 %n0_r0, 15
  %n0_c0   = and i32 %nb0_fl, 1024
  %n0_cp   = icmp ne i32 %n0_c0, 0
  %n0_m1r  = icmp eq i32 %nb0_r1, %ref0
  %n0_m0   = icmp eq i32 %n0_rf, %ref0
  %n0_m1   = and i1 %n0_cp, %n0_m1r
  %n0_mt   = or i1 %n0_m0, %n0_m1
  %n0_ok0  = and i1 %has_n0, %n0_ib
  %n0_ok   = and i1 %n0_ok0, %n0_mt
  %n0_f0   = lshr i32 %nb0_fl, 8
  %n0_f1   = and i32 %n0_f0, 3
  %flt0    = select i1 %n0_ok, i32 %n0_f1, i32 3

  ; Match nb1: inter && (nb1.ref0 == ref0 || (nb1.is_comp && nb1.ref1 == ref0))
  %n1_i0   = and i32 %nb1_fl, 1
  %n1_ib   = icmp ne i32 %n1_i0, 0
  %n1_r0   = lshr i32 %nb1_fl, 2
  %n1_rf   = and i32 %n1_r0, 15
  %n1_c0   = and i32 %nb1_fl, 1024
  %n1_cp   = icmp ne i32 %n1_c0, 0
  %n1_m1r  = icmp eq i32 %nb1_r1, %ref0
  %n1_m0   = icmp eq i32 %n1_rf, %ref0
  %n1_m1   = and i1 %n1_cp, %n1_m1r
  %n1_mt   = or i1 %n1_m0, %n1_m1
  %n1_ok0  = and i1 %has_n1, %n1_ib
  %n1_ok   = and i1 %n1_ok0, %n1_mt
  %n1_f0   = lshr i32 %nb1_fl, 8
  %n1_f1   = and i32 %n1_f0, 3
  %flt1    = select i1 %n1_ok, i32 %n1_f1, i32 3

  %feq     = icmp eq i32 %flt0, %flt1
  %f0_3    = icmp eq i32 %flt0, 3
  %f1_3    = icmp eq i32 %flt1, 3
  %use0    = or i1 %feq, %f1_3
  %b0      = select i1 %f0_3, i32 %flt1, i32 3
  %base    = select i1 %use0, i32 %flt0, i32 %b0
  %coff    = select i1 %is_comp, i32 4, i32 0
  %ctx     = add i32 %base, %coff
  ret i32 %ctx
}

; Helper: exact AV2 get_compref_ctx (dav2d/src/env.h:256)
define i32 @avm_calc_compref_ctx(ptr %ictx, i1 %has_a, i32 %afl, i32 %ar1, i1 %has_l, i32 %lfl, i32 %lr1, i1 %ok_lb, i32 %flb, i32 %lbr1, i1 %ok_ar, i32 %far, i32 %arr1, i32 %cp_r0, i32 %cp_r1) {
entry:
  %p_tr0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_tr1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %tr0   = load i32, ptr %p_tr0, align 4
  %tr1   = load i32, ptr %p_tr1, align 4
  %t_m0  = icmp eq i32 %tr0, %cp_r0
  %t_m1  = icmp eq i32 %tr1, %cp_r1
  %tip_eq_ref = and i1 %t_m0, %t_m1

  ; Helper logic per neighbor:
  ; above
  %a_i    = and i32 %afl, 1
  %a_r0a  = lshr i32 %afl, 2
  %a_r0   = and i32 %a_r0a, 15
  %a_m0   = lshr i32 %afl, 6
  %a_m    = and i32 %a_m0, 3
  %a_c    = and i32 %afl, 1024
  %a_cb   = icmp ne i32 %a_c, 0
  %a_cr0  = icmp eq i32 %a_r0, %cp_r0
  %a_cr1  = icmp eq i32 %ar1, %cp_r1
  %a_cm   = and i1 %a_cb, %a_cr0
  %a_cm2  = and i1 %a_cm, %a_cr1
  %a_tip0 = icmp ne i32 %a_i, 0
  %a_tip1 = icmp eq i32 %a_r0, 7
  %a_tip2 = and i1 %a_tip0, %a_tip1
  %a_tipm = and i1 %a_tip2, %tip_eq_ref
  %a_hit  = or i1 %a_cm2, %a_tipm
  %a_mt   = and i1 %has_a, %a_hit
  %a_nm0  = and i32 %afl, 6144
  %a_nmb  = icmp ne i32 %a_nm0, 0
  %a_tnm  = icmp eq i32 %a_m, 2
  %a_nm_c = select i1 %a_tipm, i1 %a_tnm, i1 %a_nmb
  %nm_a   = and i1 %a_mt, %a_nm_c

  ; left
  %l_i    = and i32 %lfl, 1
  %l_r0a  = lshr i32 %lfl, 2
  %l_r0   = and i32 %l_r0a, 15
  %l_m0   = lshr i32 %lfl, 6
  %l_m    = and i32 %l_m0, 3
  %l_c    = and i32 %lfl, 1024
  %l_cb   = icmp ne i32 %l_c, 0
  %l_cr0  = icmp eq i32 %l_r0, %cp_r0
  %l_cr1  = icmp eq i32 %lr1, %cp_r1
  %l_cm   = and i1 %l_cb, %l_cr0
  %l_cm2  = and i1 %l_cm, %l_cr1
  %l_tip0 = icmp ne i32 %l_i, 0
  %l_tip1 = icmp eq i32 %l_r0, 7
  %l_tip2 = and i1 %l_tip0, %l_tip1
  %l_tipm = and i1 %l_tip2, %tip_eq_ref
  %l_hit  = or i1 %l_cm2, %l_tipm
  %l_mt   = and i1 %has_l, %l_hit
  %l_nm0  = and i32 %lfl, 6144
  %l_nmb  = icmp ne i32 %l_nm0, 0
  %l_tnm  = icmp eq i32 %l_m, 2
  %l_nm_c = select i1 %l_tipm, i1 %l_tnm, i1 %l_nmb
  %nm_l   = and i1 %l_mt, %l_nm_c

  ; bottom-left
  %lb_i    = and i32 %flb, 1
  %lb_r0a  = lshr i32 %flb, 2
  %lb_r0   = and i32 %lb_r0a, 15
  %lb_m0   = lshr i32 %flb, 6
  %lb_m    = and i32 %lb_m0, 3
  %lb_c    = and i32 %flb, 1024
  %lb_cb   = icmp ne i32 %lb_c, 0
  %lb_cr0  = icmp eq i32 %lb_r0, %cp_r0
  %lb_cr1  = icmp eq i32 %lbr1, %cp_r1
  %lb_cm   = and i1 %lb_cb, %lb_cr0
  %lb_cm2  = and i1 %lb_cm, %lb_cr1
  %lb_tip0 = icmp ne i32 %lb_i, 0
  %lb_tip1 = icmp eq i32 %lb_r0, 7
  %lb_tip2 = and i1 %lb_tip0, %lb_tip1
  %lb_tipm = and i1 %lb_tip2, %tip_eq_ref
  %lb_hit  = or i1 %lb_cm2, %lb_tipm
  %lb_mt   = and i1 %ok_lb, %lb_hit
  %lb_nm0  = and i32 %flb, 6144
  %lb_nmb  = icmp ne i32 %lb_nm0, 0
  %lb_tnm  = icmp eq i32 %lb_m, 2
  %lb_nm_c = select i1 %lb_tipm, i1 %lb_tnm, i1 %lb_nmb
  %nm_lb   = and i1 %lb_mt, %lb_nm_c

  ; above-right
  %ar_i    = and i32 %far, 1
  %ar_r0a  = lshr i32 %far, 2
  %ar_r0   = and i32 %ar_r0a, 15
  %ar_m0   = lshr i32 %far, 6
  %ar_m    = and i32 %ar_m0, 3
  %ar_c    = and i32 %far, 1024
  %ar_cb   = icmp ne i32 %ar_c, 0
  %ar_cr0  = icmp eq i32 %ar_r0, %cp_r0
  %ar_cr1  = icmp eq i32 %arr1, %cp_r1
  %ar_cm   = and i1 %ar_cb, %ar_cr0
  %ar_cm2  = and i1 %ar_cm, %ar_cr1
  %ar_tip0 = icmp ne i32 %ar_i, 0
  %ar_tip1 = icmp eq i32 %ar_r0, 7
  %ar_tip2 = and i1 %ar_tip0, %ar_tip1
  %ar_tipm = and i1 %ar_tip2, %tip_eq_ref
  %ar_hit  = or i1 %ar_cm2, %ar_tipm
  %ar_mt   = and i1 %ok_ar, %ar_hit
  %ar_nm0  = and i32 %far, 6144
  %ar_nmb  = icmp ne i32 %ar_nm0, 0
  %ar_tnm  = icmp eq i32 %ar_m, 2
  %ar_nm_c = select i1 %ar_tipm, i1 %ar_tnm, i1 %ar_nmb
  %nm_ar   = and i1 %ar_mt, %ar_nm_c

  %col_m = or i1 %a_mt, %ar_mt
  %row_m = or i1 %l_mt, %lb_mt
  %nm0 = or i1 %nm_a, %nm_l
  %nm1 = or i1 %nm_lb, %nm_ar
  %any_nm = or i1 %nm0, %nm1
  %ci = zext i1 %col_m to i32
  %ri = zext i1 %row_m to i32
  %ni = select i1 %any_nm, i32 2, i32 0
  %s0 = add i32 %ci, %ri
  %s1 = add i32 %s0, %ni
  ret i32 %s1
}

; Exact AV2 get_ref_ctx (dav2d/src/env.h:217-254) with NEWMV0_MODE_MASK (bit 11=2048) & NEWMV1_MODE_MASK (bit 12=4096)
define i32 @avm_calc_sngl_mode_ctx(i1 %has_a, i32 %afl, i32 %ar1, i1 %has_l, i32 %lfl, i32 %lr1, i32 %flb, i32 %lbr1, i32 %far, i32 %arr1, i32 %rf) {
entry:
  ; lb (col)
  %lb_i = and i32 %flb, 1
  %lb_r0 = lshr i32 %flb, 2
  %lb_r = and i32 %lb_r0, 15
  %lb_m0 = lshr i32 %flb, 6
  %lb_m = and i32 %lb_m0, 3
  %lb_c0 = and i32 %flb, 1024
  %lb_c1 = icmp ne i32 %lb_c0, 0
  %lb_ok0 = icmp ne i32 %lb_i, 0
  %lb_ok1a = icmp eq i32 %lb_r, %rf
  %lb_ok1b = icmp eq i32 %lbr1, %rf
  %lb_c2 = and i1 %lb_c1, %lb_ok1b
  %lb_ok1 = or i1 %lb_ok1a, %lb_c2
  %lb_mt = and i1 %lb_ok0, %lb_ok1
  %lb_snm0 = icmp eq i32 %lb_m, 2
  %lb_nc = xor i1 %lb_c1, true
  %lb_snm = and i1 %lb_nc, %lb_snm0
  %lb_msk = select i1 %lb_ok1a, i32 2048, i32 4096
  %lb_cm0 = and i32 %flb, %lb_msk
  %lb_cm1 = icmp ne i32 %lb_cm0, 0
  %lb_cnm = and i1 %lb_c1, %lb_cm1
  %lb_anm = or i1 %lb_snm, %lb_cnm
  %lb_nm = and i1 %lb_mt, %lb_anm

  ; ar (row)
  %ar_i = and i32 %far, 1
  %ar_r0 = lshr i32 %far, 2
  %ar_r = and i32 %ar_r0, 15
  %ar_m0 = lshr i32 %far, 6
  %ar_m = and i32 %ar_m0, 3
  %ar_c0 = and i32 %far, 1024
  %ar_c1 = icmp ne i32 %ar_c0, 0
  %ar_ok0 = icmp ne i32 %ar_i, 0
  %ar_ok1a = icmp eq i32 %ar_r, %rf
  %ar_ok1b = icmp eq i32 %arr1, %rf
  %ar_c2 = and i1 %ar_c1, %ar_ok1b
  %ar_ok1 = or i1 %ar_ok1a, %ar_c2
  %ar_mt = and i1 %ar_ok0, %ar_ok1
  %ar_snm0 = icmp eq i32 %ar_m, 2
  %ar_nc = xor i1 %ar_c1, true
  %ar_snm = and i1 %ar_nc, %ar_snm0
  %ar_msk = select i1 %ar_ok1a, i32 2048, i32 4096
  %ar_cm0 = and i32 %far, %ar_msk
  %ar_cm1 = icmp ne i32 %ar_cm0, 0
  %ar_cnm = and i1 %ar_c1, %ar_cm1
  %ar_anm = or i1 %ar_snm, %ar_cnm
  %ar_nm = and i1 %ar_mt, %ar_anm

  ; l0 (col)
  %l_i = and i32 %lfl, 1
  %l_ib = icmp ne i32 %l_i, 0
  %l_hr = and i1 %has_l, %l_ib
  %l_r0 = lshr i32 %lfl, 2
  %l_r = and i32 %l_r0, 15
  %l_m0 = lshr i32 %lfl, 6
  %l_m = and i32 %l_m0, 3
  %l_c0 = and i32 %lfl, 1024
  %l_c1 = icmp ne i32 %l_c0, 0
  %l_ok1a = icmp eq i32 %l_r, %rf
  %l_ok1b = icmp eq i32 %lr1, %rf
  %l_c2 = and i1 %l_c1, %l_ok1b
  %l_ok1 = or i1 %l_ok1a, %l_c2
  %l_mt = and i1 %l_hr, %l_ok1
  %l_snm0 = icmp eq i32 %l_m, 2
  %l_nc = xor i1 %l_c1, true
  %l_snm = and i1 %l_nc, %l_snm0
  %l_msk = select i1 %l_ok1a, i32 2048, i32 4096
  %l_cm0 = and i32 %lfl, %l_msk
  %l_cm1 = icmp ne i32 %l_cm0, 0
  %l_cnm = and i1 %l_c1, %l_cm1
  %l_anm = or i1 %l_snm, %l_cnm
  %l_nm = and i1 %l_mt, %l_anm

  ; a0 (row)
  %a_i = and i32 %afl, 1
  %a_ib = icmp ne i32 %a_i, 0
  %a_hr = and i1 %has_a, %a_ib
  %a_r0 = lshr i32 %afl, 2
  %a_r = and i32 %a_r0, 15
  %a_m0 = lshr i32 %afl, 6
  %a_m = and i32 %a_m0, 3
  %a_c0 = and i32 %afl, 1024
  %a_c1 = icmp ne i32 %a_c0, 0
  %a_ok1a = icmp eq i32 %a_r, %rf
  %a_ok1b = icmp eq i32 %ar1, %rf
  %a_c2 = and i1 %a_c1, %a_ok1b
  %a_ok1 = or i1 %a_ok1a, %a_c2
  %a_mt = and i1 %a_hr, %a_ok1
  %a_snm0 = icmp eq i32 %a_m, 2
  %a_nc = xor i1 %a_c1, true
  %a_snm = and i1 %a_nc, %a_snm0
  %a_msk = select i1 %a_ok1a, i32 2048, i32 4096
  %a_cm0 = and i32 %afl, %a_msk
  %a_cm1 = icmp ne i32 %a_cm0, 0
  %a_cnm = and i1 %a_c1, %a_cm1
  %a_anm = or i1 %a_snm, %a_cnm
  %a_nm = and i1 %a_mt, %a_anm

  %col_m = or i1 %lb_mt, %l_mt
  %row_m = or i1 %ar_mt, %a_mt
  %any_nm0 = or i1 %lb_nm, %ar_nm
  %any_nm1 = or i1 %l_nm, %a_nm
  %any_nm = or i1 %any_nm0, %any_nm1
  %cm_i = zext i1 %col_m to i32
  %rm_i = zext i1 %row_m to i32
  %nm_i = select i1 %any_nm, i32 2, i32 0
  %mctx0 = add i32 %cm_i, %rm_i
  %mode_ctx = add i32 %mctx0, %nm_i
  ret i32 %mode_ctx
}

; Helper: exact AV2 comp0_ref(i=0) & comp1_ref(i=1) contexts (dav2d/src/decode.c:2705)
; Returns ctx0 | (ctx1 << 8)
define i32 @avm_calc_comp01_ctxs(i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl) {
entry:
  %n0_i = and i32 %n0_fl, 1
  %n0_ib = icmp ne i32 %n0_i, 0
  %n0_hr = and i1 %has_n0, %n0_ib
  %n0_r0 = lshr i32 %n0_fl, 2
  %n0_r  = and i32 %n0_r0, 15
  %n0_c0 = and i32 %n0_fl, 1024
  %n0_c  = icmp ne i32 %n0_c0, 0
  %n1_i = and i32 %n1_fl, 1
  %n1_ib = icmp ne i32 %n1_i, 0
  %n1_hr = and i1 %has_n1, %n1_ib
  %n1_r0 = lshr i32 %n1_fl, 2
  %n1_r  = and i32 %n1_r0, 15
  %n1_c0 = and i32 %n1_fl, 1024
  %n1_c  = icmp ne i32 %n1_c0, 0

  ; cnt[1] (ref==0): n0(r==0) + n1(r==0)
  %a_e0 = icmp eq i32 %n0_r, 0
  %b_e0 = icmp eq i32 %n1_r, 0
  %ae0 = and i1 %n0_hr, %a_e0
  %be0 = and i1 %n1_hr, %b_e0
  %c0_0 = zext i1 %ae0 to i32
  %c0_1 = zext i1 %be0 to i32
  %cnt0 = add i32 %c0_0, %c0_1

  ; cnt[2] (ref==1): n0(r==1 || is_comp) + n1(r==1 || is_comp)
  %a_e1a = icmp eq i32 %n0_r, 1
  %a_e1b = or i1 %a_e1a, %n0_c
  %b_e1a = icmp eq i32 %n1_r, 1
  %b_e1b = or i1 %b_e1a, %n1_c
  %ae1 = and i1 %n0_hr, %a_e1b
  %be1 = and i1 %n1_hr, %b_e1b
  %c1_0 = zext i1 %ae1 to i32
  %c1_1 = zext i1 %be1 to i32
  %cnt1 = add i32 %c1_0, %c1_1

  ; cnt_ge2 (ref>=2): n0(2<=r<7) + n1(2<=r<7)
  %a_g1a = icmp sgt i32 %n0_r, 1
  %a_g1b = icmp slt i32 %n0_r, 7
  %a_g1  = and i1 %a_g1a, %a_g1b
  %b_g1a = icmp sgt i32 %n1_r, 1
  %b_g1b = icmp slt i32 %n1_r, 7
  %b_g1  = and i1 %b_g1a, %b_g1b
  %ag1 = and i1 %n0_hr, %a_g1
  %bg1 = and i1 %n1_hr, %b_g1
  %cg_0 = zext i1 %ag1 to i32
  %cg_1 = zext i1 %bg1 to i32
  %cnt_ge2 = add i32 %cg_0, %cg_1

  ; i=0: rem0 = cnt1 + cnt_ge2, ctx0 = clip(cnt0 - rem0 + 1, 0, 2)
  %rem0 = add i32 %cnt1, %cnt_ge2
  %d0_0 = sub i32 %cnt0, %rem0
  %d0_1 = add i32 %d0_0, 1
  %d0_2 = call i32 @llvm.smax.i32(i32 %d0_1, i32 0)
  %ctx0 = call i32 @llvm.smin.i32(i32 %d0_2, i32 2)

  ; i=1: rem1 = cnt_ge2, ctx1 = clip(cnt1 - rem1 + 1, 0, 2)
  %d1_0 = sub i32 %cnt1, %cnt_ge2
  %d1_1 = add i32 %d1_0, 1
  %d1_2 = call i32 @llvm.smax.i32(i32 %d1_1, i32 0)
  %ctx1 = call i32 @llvm.smin.i32(i32 %d1_2, i32 2)

  %c1_sh = shl i32 %ctx1, 8
  %pk = or i32 %ctx0, %c1_sh
  ret i32 %pk
}

; Average two 8-bit buffers: dst[r*ds + c] = (dst[r*ds + c] + src[r*ss + c] + 1) >> 1
define void @avm_v15_avg_pred_8bit(ptr %dst, i32 %ds, ptr %src, i32 %ss, i32 %bw, i32 %bh) {
entry:
  %ds64 = sext i32 %ds to i64
  %ss64 = sext i32 %ss to i64
  br label %yloop
yloop:
  %y = phi i32 [ 0, %entry ], [ %yn, %yend ]
  %y64 = zext i32 %y to i64
  %do = mul i64 %y64, %ds64
  %so = mul i64 %y64, %ss64
  br label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %xn, %xloop ]
  %x64 = zext i32 %x to i64
  %di = add i64 %do, %x64
  %si = add i64 %so, %x64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %di
  %ps = getelementptr inbounds i8, ptr %src, i64 %si
  %vd8 = load i8, ptr %pd, align 1
  %vs8 = load i8, ptr %ps, align 1
  %vd  = zext i8 %vd8 to i32
  %vs  = zext i8 %vs8 to i32
  %sum = add i32 %vd, %vs
  %rnd = add i32 %sum, 1
  %avg = lshr i32 %rnd, 1
  %r8  = trunc i32 %avg to i8
  store i8 %r8, ptr %pd, align 1
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, %bw
  br i1 %xc, label %xloop, label %yend
yend:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, %bh
  br i1 %yc, label %yloop, label %done
done:
  ret void
}

; Store WEDGE_TMVP dominance codes into rmv_grid (8 bytes per 8x8 cell, shared with OPFL/RefineMV which are mutually exclusive!)
define void @avm_v15_write_wedge_tmvp(ptr %ictx, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %wsign, ptr %wtmvp) {
entry:
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_fh  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %mig   = load ptr, ptr %p_mig, align 8
  %mic   = load i32, ptr %p_mic, align 4
  %fh    = load i32, ptr %p_fh, align 4
  %iw8_0 = load i32, ptr %p_iw8, align 4
  %iw8_1 = lshr i32 %mic, 1
  %iw8_ok = icmp sgt i32 %iw8_0, 0
  %iw8   = select i1 %iw8_ok, i32 %iw8_0, i32 %iw8_1
  %fhp7  = add i32 %fh, 7
  %fmir0 = lshr i32 %fhp7, 3
  %fmir  = shl i32 %fmir0, 1
  %ih8   = lshr i32 %fmir, 1
  %mic64 = zext i32 %mic to i64
  %fmir6 = zext i32 %fmir to i64
  %mitot = mul i64 %mic64, %fmir6
  %roff  = mul i64 %mitot, 14
  %rmig_w = getelementptr inbounds i8, ptr %mig, i64 %roff
  %p_rmv_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  %rmv_ew  = load ptr, ptr %p_rmv_w, align 8
  %use_rew = icmp ne ptr %rmv_ew, null
  %rbase = select i1 %use_rew, ptr %rmv_ew, ptr %rmig_w
  %bx8   = lshr i32 %bx, 3
  %by8   = lshr i32 %by, 3
  %w8    = lshr i32 %bw, 3
  %h8    = lshr i32 %bh, 3
  %iw8_6 = zext i32 %iw8 to i64
  br label %wy
wy:
  %yy  = phi i32 [ 0, %entry ], [ %yyn, %wye ]
  %ry  = add i32 %by8, %yy
  %ryo = icmp sge i32 %ry, %ih8
  br i1 %ryo, label %wye, label %wx_init
wx_init:
  %ry6  = zext i32 %ry to i64
  %rro  = mul i64 %ry6, %iw8_6
  %tro  = mul i32 %yy, %w8
  br label %wx
wx:
  %xx  = phi i32 [ 0, %wx_init ], [ %xxn, %wxn ]
  %rx  = add i32 %bx8, %xx
  %rxo = icmp sge i32 %rx, %iw8
  br i1 %rxo, label %wxn, label %wset
wset:
  %to  = add i32 %tro, %xx
  %to6 = zext i32 %to to i64
  %pt  = getelementptr inbounds i8, ptr %wtmvp, i64 %to6
  %d8  = load i8, ptr %pt, align 1
  %d32 = zext i8 %d8 to i32
  %dsh = shl i32 %d32, 1
  %cod = or i32 %dsh, %wsign
  %c64 = zext i32 %cod to i64
  %rx6 = zext i32 %rx to i64
  %ci  = add i64 %rro, %rx6
  %pd  = getelementptr inbounds i64, ptr %rbase, i64 %ci
  store i64 %c64, ptr %pd, align 8
  br label %wxn
wxn:
  %xxn = add nuw nsw i32 %xx, 1
  %xxc = icmp slt i32 %xxn, %w8
  br i1 %xxc, label %wx, label %wye
wye:
  %yyn = add nuw nsw i32 %yy, 1
  %yyc = icmp slt i32 %yyn, %h8
  br i1 %yyc, label %wy, label %wdone
wdone:
  ret void
}

define internal void @avm_v15_clear_fm_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi) {
entry:
  br label %a_lp
a_lp:
  %ai = phi i32 [ 0, %entry ], [ %ai_n, %a_step ]
  %a_done = icmp sge i32 %ai, %bw_mi
  br i1 %a_done, label %l_lp, label %a_body
a_body:
  %ac = add i32 %mi_col, %ai
  %ac_ok = icmp slt i32 %ac, 1024
  br i1 %ac_ok, label %a_st, label %a_step
a_st:
  %ac64 = zext i32 %ac to i64
  %pa = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 79, i64 %ac64
  store i8 0, ptr %pa, align 1
  br label %a_step
a_step:
  %ai_n = add i32 %ai, 1
  br label %a_lp
l_lp:
  %li = phi i32 [ 0, %a_lp ], [ %li_n, %l_body ]
  %l_done = icmp sge i32 %li, %bh_mi
  br i1 %l_done, label %exit, label %l_body
l_body:
  %lr0 = add i32 %mi_row, %li
  %lr  = and i32 %lr0, 63
  %lr64 = zext i32 %lr to i64
  %pl = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 80, i64 %lr64
  store i8 0, ptr %pl, align 1
  %li_n = add i32 %li, 1
  br label %l_lp
exit:
  ret void
}

define internal void @avm_v15_set_motion_ctx_119(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i8 %val) {
entry:
  br label %a_lp
a_lp:
  %ai = phi i32 [ 0, %entry ], [ %ai_n, %a_step ]
  %a_done = icmp sge i32 %ai, %bw_mi
  br i1 %a_done, label %l_lp, label %a_body
a_body:
  %ac = add i32 %mi_col, %ai
  %ac_ok = icmp slt i32 %ac, 2048
  br i1 %ac_ok, label %a_st, label %a_step
a_st:
  %ac64 = zext i32 %ac to i64
  %pa = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %ac64
  store i8 %val, ptr %pa, align 1
  br label %a_step
a_step:
  %ai_n = add i32 %ai, 1
  br label %a_lp

l_lp:
  %li = phi i32 [ 0, %a_lp ], [ %li_n, %l_body ]
  %l_done = icmp sge i32 %li, %bh_mi
  br i1 %l_done, label %exit, label %l_body
l_body:
  %lr0 = add i32 %mi_row, %li
  %lr  = and i32 %lr0, 63
  %lr_o = add i32 %lr, 2048
  %lr64 = zext i32 %lr_o to i64
  %pl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %lr64
  store i8 %val, ptr %pl, align 1
  %li_n = add i32 %li, 1
  br label %l_lp

exit:
  ret void
}

; Normative AV2 nx[0..1] amvd context (dav2d/src/decode.c:1819-1837, 2814-2818, 3214-3218)
; Neighbor priority: [BL (ok_lb), AR (ok_ar), L (has_l), A (has_a)]
define internal i32 @avm_get_amvd_ctx_nx(
    ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt,
    i1 %has_a, i1 %has_l, i1 %ok_lb, i1 %ok_ar,
    i32 %afl, i32 %lfl, i32 %flb, i32 %far, i32 %ref_frame) {
entry:
  ; Load amvd bit (bit 6 of f119) for each of the 4 neighbors if valid & ref matches
  %lb_i = and i32 %flb, 1
  %lb_r0 = lshr i32 %flb, 2
  %lb_r = and i32 %lb_r0, 15
  %lb_ib = icmp ne i32 %lb_i, 0
  %lb_rb = icmp eq i32 %lb_r, %ref_frame
  %lb_m0 = and i1 %ok_lb, %lb_ib
  %lb_m = and i1 %lb_m0, %lb_rb
  %rb0 = and i32 %r_bot, 63
  %rb1 = add i32 %rb0, 2048
  %rb64 = zext i32 %rb1 to i64
  %plb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %rb64
  %lb8 = load i8, ptr %plb, align 1
  %lb32 = zext i8 %lb8 to i32
  %lb_a0 = lshr i32 %lb32, 6
  %lb_a1 = and i32 %lb_a0, 1
  %v_lb = select i1 %lb_m, i32 %lb_a1, i32 0

  %ar_i = and i32 %far, 1
  %ar_r0 = lshr i32 %far, 2
  %ar_r = and i32 %ar_r0, 15
  %ar_ib = icmp ne i32 %ar_i, 0
  %ar_rb = icmp eq i32 %ar_r, %ref_frame
  %ar_m0 = and i1 %ok_ar, %ar_ib
  %ar_m = and i1 %ar_m0, %ar_rb
  %cr_c = call i32 @llvm.smin.i32(i32 %c_rgt, i32 2047)
  %cr_c2 = call i32 @llvm.smax.i32(i32 %cr_c, i32 0)
  %cr64 = zext i32 %cr_c2 to i64
  %par = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %cr64
  %ar8 = load i8, ptr %par, align 1
  %ar32 = zext i8 %ar8 to i32
  %ar_a0 = lshr i32 %ar32, 6
  %ar_a1 = and i32 %ar_a0, 1
  %v_ar = select i1 %ar_m, i32 %ar_a1, i32 0

  %l_i = and i32 %lfl, 1
  %l_r0 = lshr i32 %lfl, 2
  %l_r = and i32 %l_r0, 15
  %l_ib = icmp ne i32 %l_i, 0
  %l_rb = icmp eq i32 %l_r, %ref_frame
  %l_m0 = and i1 %has_l, %l_ib
  %l_m = and i1 %l_m0, %l_rb
  %mr0 = and i32 %mi_row, 63
  %mr1 = add i32 %mr0, 2048
  %mr64 = zext i32 %mr1 to i64
  %pl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %mr64
  %l8 = load i8, ptr %pl, align 1
  %l32 = zext i8 %l8 to i32
  %l_a0 = lshr i32 %l32, 6
  %l_a1 = and i32 %l_a0, 1
  %v_l = select i1 %l_m, i32 %l_a1, i32 0

  %a_i = and i32 %afl, 1
  %a_r0 = lshr i32 %afl, 2
  %a_r = and i32 %a_r0, 15
  %a_ib = icmp ne i32 %a_i, 0
  %a_rb = icmp eq i32 %a_r, %ref_frame
  %a_m0 = and i1 %has_a, %a_ib
  %a_m = and i1 %a_m0, %a_rb
  %mc_c = call i32 @llvm.smin.i32(i32 %mi_col, i32 2047)
  %mc_c2 = call i32 @llvm.smax.i32(i32 %mc_c, i32 0)
  %mc64 = zext i32 %mc_c2 to i64
  %pa = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %mc64
  %a8 = load i8, ptr %pa, align 1
  %a32 = zext i8 %a8 to i32
  %a_a0 = lshr i32 %a32, 6
  %a_a1 = and i32 %a_a0, 1
  %v_a = select i1 %a_m, i32 %a_a1, i32 0

  ; Pick first 2 available from [ok_lb, ok_ar, has_l, has_a]
  %not_lb = xor i1 %ok_lb, true
  %not_ar = xor i1 %ok_ar, true
  %not_l  = xor i1 %has_l, true

  ; Slot 0
  %n0_ar = and i1 %not_lb, %ok_ar
  %n0_na = and i1 %not_lb, %not_ar
  %n0_l  = and i1 %n0_na, %has_l
  %s0_0 = select i1 %ok_lb, i32 %v_lb, i32 %v_a
  %s0_1 = select i1 %n0_ar, i32 %v_ar, i32 %s0_0
  %s0_2 = select i1 %n0_l,  i32 %v_l,  i32 %s0_1
  %has_n0_0 = or i1 %ok_lb, %ok_ar
  %has_n0_1 = or i1 %has_n0_0, %has_l
  %has_n0   = or i1 %has_n0_1, %has_a
  %n0 = select i1 %has_n0, i32 %s0_2, i32 0

  ; Slot 1 (second available)
  %s1_lb_ar = and i1 %ok_lb, %ok_ar
  %s1_lb_l  = and i1 %ok_lb, %not_ar
  %s1_lb_l2 = and i1 %s1_lb_l, %has_l
  %s1_lb_a  = and i1 %s1_lb_l, %not_l
  %s1_ar_l  = and i1 %n0_ar, %has_l
  %s1_ar_a  = and i1 %n0_ar, %not_l
  %s1_ar_a2 = and i1 %s1_ar_a, %has_a
  %s1_l_a   = and i1 %n0_l, %has_a
  %n1_0 = select i1 %s1_lb_ar, i32 %v_ar, i32 0
  %n1_1 = select i1 %s1_lb_l2, i32 %v_l,  i32 %n1_0
  %n1_2 = select i1 %s1_lb_a,  i32 %v_a,  i32 %n1_1
  %n1_3 = select i1 %s1_ar_l,  i32 %v_l,  i32 %n1_2
  %n1_4 = select i1 %s1_ar_a2, i32 %v_a,  i32 %n1_3
  %n1   = select i1 %s1_l_a,   i32 %v_a,  i32 %n1_4

  %ctx = add i32 %n0, %n1
  ret i32 %ctx
}

; Reads flex_mvres (mvprec_def + optional mvprec_rem) per dav2d/src/decode.c:2900-2920.
; Returns (blk_prec | (mvpf << 8)).
define internal i32 @avm_read_flex_mvres(
    ptr %ictx, ptr %core, ptr %m, i32 %upd,
    i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt,
    i1 %has_l, i1 %in_bot, i1 %in_rgt, i32 %prec) {
entry:
  %p_s18_fm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_fmv  = load i32, ptr %p_s18_fm, align 4
  %fmv_bit  = and i32 %s18_fmv, 2097152
  %fmv_en   = icmp ne i32 %fmv_bit, 0
  %prec_gt3 = icmp sgt i32 %prec, 3
  %fmv_go   = and i1 %prec_gt3, %fmv_en
  br i1 %fmv_go, label %rd_def, label %ret_def
rd_def:
  %mp_pk   = call i32 @avm_get_mvprec_nb(ptr %ictx, ptr %core, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_l, i1 %in_bot, i1 %in_rgt)
  %mpl_f   = and i32 %mp_pk, 3
  %mpa_f0r = lshr i32 %mp_pk, 8
  %mpa_f   = and i32 %mpa_f0r, 3
  %mp1_b   = and i32 %mpl_f, 1
  %mp2_b   = and i32 %mpa_f, 1
  %mp_ctx1 = add i32 %mp1_b, %mp2_b
  %mp_c1_o = mul i32 %mp_ctx1, 6
  %mp_c1_a = add i32 %mp_c1_o, 102
  %mp_c1_64 = zext i32 %mp_c1_a to i64
  %p_mpc1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %mp_c1_64
  %mp_def  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mpc1, i32 2, i32 %upd)
  %mp_is_d = icmp ne i32 %mp_def, 0
  br i1 %mp_is_d, label %ret_def, label %rd_rem
rd_rem:
  %mp_or   = or i32 %mpl_f, %mpa_f
  %mp_ctx2 = lshr i32 %mp_or, 1
  %pm4     = sub i32 %prec, 4
  %rem_i0  = mul i32 %mp_ctx2, 3
  %rem_i1  = add i32 %rem_i0, %pm4
  %rem_o0  = mul i32 %rem_i1, 7
  %rem_o1  = add i32 %rem_o0, 120
  %rem_64  = zext i32 %rem_o1 to i64
  %p_remc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %rem_64
  %rem_idx = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_remc, i32 3, i32 %upd)
  %is_p6   = icmp eq i32 %prec, 6
  %ri_0    = icmp eq i32 %rem_idx, 0
  %ri_1    = icmp eq i32 %rem_idx, 1
  %t0_v    = select i1 %ri_0, i32 3, i32 1
  %t0_v2   = select i1 %ri_1, i32 1, i32 0
  %t0_res  = select i1 %ri_0, i32 %t0_v, i32 %t0_v2
  %t1_v    = select i1 %ri_0, i32 4, i32 3
  %t1_v2   = select i1 %ri_1, i32 3, i32 1
  %t1_res  = select i1 %ri_0, i32 %t1_v, i32 %t1_v2
  %blk_p_r = select i1 %is_p6, i32 %t1_res, i32 %t0_res
  %r_rem   = or i32 %blk_p_r, 512
  ret i32 %r_rem
ret_def:
  %r_def   = or i32 %prec, 256
  ret i32 %r_def
}

; Normative AV2 nb[0..1] mvprec context (dav2d/src/decode.c:1881-1907, 2902-2908)
; Same priority [BL, AR, L, A] except top cannot cross SB boundary vertically.
; Returns (mp1 | (mp2 << 8)).
define internal i32 @avm_get_mvprec_nb(
    ptr %ictx, ptr %core, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt,
    i1 %has_l, i1 %in_bot, i1 %in_rgt) {
entry:
  %p_sb_m = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %sb_m   = load i32, ptr %p_sb_m, align 4
  %top_sb = and i32 %mi_row, %sb_m
  %ht_sb  = icmp ne i32 %top_sb, 0
  %ok_lb  = and i1 %has_l, %in_bot
  %ok_ar  = and i1 %ht_sb, %in_rgt

  ; BL: left[r_bot & 63]
  %rb0  = and i32 %r_bot, 63
  %rb1  = add i32 %rb0, 2048
  %rb64 = zext i32 %rb1 to i64
  %plb  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %rb64
  %lb8  = load i8, ptr %plb, align 1
  %lb32 = zext i8 %lb8 to i32
  %lbr  = lshr i32 %lb32, 4
  %v_lb = and i32 %lbr, 3

  ; AR: above[c_rgt]
  %cr_c  = call i32 @llvm.smin.i32(i32 %c_rgt, i32 2047)
  %cr_c2 = call i32 @llvm.smax.i32(i32 %cr_c, i32 0)
  %cr64  = zext i32 %cr_c2 to i64
  %par   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %cr64
  %ar8   = load i8, ptr %par, align 1
  %ar32  = zext i8 %ar8 to i32
  %arr   = lshr i32 %ar32, 4
  %v_ar  = and i32 %arr, 3

  ; L: left[mi_row & 63]
  %mr0  = and i32 %mi_row, 63
  %mr1  = add i32 %mr0, 2048
  %mr64 = zext i32 %mr1 to i64
  %pl   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %mr64
  %l8   = load i8, ptr %pl, align 1
  %l32  = zext i8 %l8 to i32
  %lr   = lshr i32 %l32, 4
  %v_l  = and i32 %lr, 3

  ; A: above[mi_col]
  %mc_c  = call i32 @llvm.smin.i32(i32 %mi_col, i32 2047)
  %mc_c2 = call i32 @llvm.smax.i32(i32 %mc_c, i32 0)
  %mc64  = zext i32 %mc_c2 to i64
  %pa    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %mc64
  %a8    = load i8, ptr %pa, align 1
  %a32   = zext i8 %a8 to i32
  %ar_s  = lshr i32 %a32, 4
  %v_a   = and i32 %ar_s, 3

  %not_lb = xor i1 %ok_lb, true
  %not_ar = xor i1 %ok_ar, true
  %not_l  = xor i1 %has_l, true

  ; Slot 0
  %n0_ar = and i1 %not_lb, %ok_ar
  %n0_na = and i1 %not_lb, %not_ar
  %n0_l  = and i1 %n0_na, %has_l
  %s0_0  = select i1 %ok_lb, i32 %v_lb, i32 %v_a
  %s0_1  = select i1 %n0_ar, i32 %v_ar, i32 %s0_0
  %s0_2  = select i1 %n0_l,  i32 %v_l,  i32 %s0_1
  %has_n0_0 = or i1 %ok_lb, %ok_ar
  %has_n0_1 = or i1 %has_n0_0, %has_l
  %has_n0   = or i1 %has_n0_1, %ht_sb
  %mp1 = select i1 %has_n0, i32 %s0_2, i32 0

  ; Slot 1
  %s1_lb_ar = and i1 %ok_lb, %ok_ar
  %s1_lb_l  = and i1 %ok_lb, %not_ar
  %s1_lb_l2 = and i1 %s1_lb_l, %has_l
  %s1_lb_a  = and i1 %s1_lb_l, %not_l
  %s1_ar_l  = and i1 %n0_ar, %has_l
  %s1_ar_a  = and i1 %n0_ar, %not_l
  %s1_ar_a2 = and i1 %s1_ar_a, %ht_sb
  %s1_l_a   = and i1 %n0_l, %ht_sb
  %n1_0 = select i1 %s1_lb_ar, i32 %v_ar, i32 0
  %n1_1 = select i1 %s1_lb_l2, i32 %v_l,  i32 %n1_0
  %n1_2 = select i1 %s1_lb_a,  i32 %v_a,  i32 %n1_1
  %n1_3 = select i1 %s1_ar_l,  i32 %v_l,  i32 %n1_2
  %n1_4 = select i1 %s1_ar_a2, i32 %v_a,  i32 %n1_3
  %mp2  = select i1 %s1_l_a,   i32 %v_a,  i32 %n1_4

  %mp2_sh = shl i32 %mp2, 8
  %pk = or i32 %mp1, %mp2_sh
  ret i32 %pk
}

; Normative AV2 mv_reduce_prec (dav2d/src/env.h:351-359) for 1/8-pel MVs
define internal i32 @avm_mv_reduce_prec_16(i32 %v8, i32 %mv_prec) alwaysinline {
entry:
  %le3 = icmp sle i32 %mv_prec, 3
  br i1 %le3, label %do_rnd, label %ret_same
ret_same:
  ret i32 %v8
do_rnd:
  %rnd  = lshr i32 32, %mv_prec
  %gt0  = icmp sgt i32 %v8, 0
  %sub1 = zext i1 %gt0 to i32
  %va   = add i32 %v8, %rnd
  %vb   = sub i32 %va, %sub1
  %r2   = shl i32 %rnd, 1
  %r2m1 = sub i32 %r2, 1
  %mask = xor i32 %r2m1, -1
  %vm   = and i32 %vb, %mask
  ret i32 %vm
}

define internal i1 @avm_mi_has_ref(ptr %ictx, i32 %nr, i32 %nc, i32 %refidx) {
entry:
  %p = call ptr @avm_mi_ptr(ptr %ictx, i32 %nr, i32 %nc)
  %fl = load i32, ptr %p, align 4
  %is_i = and i32 %fl, 1
  %z = icmp eq i32 %is_i, 0
  br i1 %z, label %no, label %chk_r0
chk_r0:
  %r0a = lshr i32 %fl, 2
  %r0  = and i32 %r0a, 15
  %m0  = icmp eq i32 %r0, %refidx
  br i1 %m0, label %yes, label %chk_cp
chk_cp:
  %cp0 = and i32 %fl, 1024
  %is_cp = icmp ne i32 %cp0, 0
  br i1 %is_cp, label %chk_r1, label %no
chk_r1:
  %r1 = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %nr, i32 %nc)
  %m1 = icmp eq i32 %r1, %refidx
  ret i1 %m1
yes:
  ret i1 true
no:
  ret i1 false
}

define internal i1 @avm_comp_match_refs(ptr %ictx, ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                         i1 %has_a, i1 %has_l, i32 %mir, i32 %mic, i32 %refidx) {
entry:
  br i1 %has_l, label %chk_lt, label %chk_a
chk_lt:
  %cm1 = sub i32 %mi_col, 1
  %m_lt = call i1 @avm_mi_has_ref(ptr %ictx, i32 %mi_row, i32 %cm1, i32 %refidx)
  br i1 %m_lt, label %yes, label %chk_lb
chk_lb:
  %r_bot = add i32 %mi_row, %bh_mi
  %lb_ok0 = icmp sle i32 %r_bot, %mir
  %lb_ok1 = icmp sgt i32 %bh_mi, 1
  %lb_ok  = and i1 %lb_ok0, %lb_ok1
  br i1 %lb_ok, label %do_lb, label %chk_a
do_lb:
  %r_lbm1 = sub i32 %r_bot, 1
  %m_lb = call i1 @avm_mi_has_ref(ptr %ictx, i32 %r_lbm1, i32 %cm1, i32 %refidx)
  br i1 %m_lb, label %yes, label %chk_a
chk_a:
  br i1 %has_a, label %do_a, label %no
do_a:
  %rm1 = sub i32 %mi_row, 1
  %p_sbm = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %sbm = load i32, ptr %p_sbm, align 4
  %mr_m = and i32 %mi_row, %sbm
  %is_sbb = icmp eq i32 %mr_m, 0
  %c_sb0 = and i32 %mi_col, -2
  %c0 = select i1 %is_sbb, i32 %c_sb0, i32 %mi_col
  %m_a0 = call i1 @avm_mi_has_ref(ptr %ictx, i32 %rm1, i32 %c0, i32 %refidx)
  br i1 %m_a0, label %yes, label %chk_a1
chk_a1:
  %c_end = add i32 %mi_col, %bw_mi
  %c_sb1_0 = sub i32 %c_end, 2
  %c_sb1 = and i32 %c_sb1_0, -2
  %c_nsb1 = sub i32 %c_end, 1
  %c1 = select i1 %is_sbb, i32 %c_sb1, i32 %c_nsb1
  %ok_sb = icmp slt i32 %c_sb1, %mic
  %ok_nsb = icmp sle i32 %c_end, %mic
  %c1_ok0 = select i1 %is_sbb, i1 %ok_sb, i1 %ok_nsb
  %c1_ne  = icmp ne i32 %c1, %c0
  %c1_ok  = and i1 %c1_ok0, %c1_ne
  br i1 %c1_ok, label %do_a1, label %no
do_a1:
  %m_a1 = call i1 @avm_mi_has_ref(ptr %ictx, i32 %rm1, i32 %c1, i32 %refidx)
  ret i1 %m_a1
yes:
  ret i1 true
no:
  ret i1 false
}

; Returns (warp_ctx & 7) | ((has_cs_ext & 1) << 8)
define internal i32 @avm_v15_get_warp_ctx_and_ext(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                                 i1 %has_a, i32 %afl, i1 %has_l, i32 %lfl,
                                                 i1 %ok_ar, i32 %far, i1 %ok_lb, i32 %flb, i32 %ref_frame,
                                                 i1 %has_top_sb, i32 %a_r1, i32 %ar_r1, i32 %l_r1, i32 %lb_r1) {
entry:
  %a_rf0 = lshr i32 %afl, 2
  %a_rf  = and i32 %a_rf0, 15
  %a_cp0 = and i32 %afl, 1024
  %a_cp  = icmp ne i32 %a_cp0, 0
  %a_r1q = icmp eq i32 %a_r1, %ref_frame
  %a_r1m = and i1 %a_cp, %a_r1q
  %a_ok0 = and i32 %afl, 1
  %a_ok1 = icmp ne i32 %a_ok0, 0
  %a_r0q = icmp eq i32 %a_rf, %ref_frame
  %a_ok2 = or i1 %a_r0q, %a_r1m
  %a_ok3 = and i1 %has_a, %a_ok1
  %a_m   = and i1 %a_ok3, %a_ok2
  %is_sbb = xor i1 %has_top_sb, true
  %sbb_chk_a = and i1 %is_sbb, %has_a
  br i1 %sbb_chk_a, label %sbb_al_chk, label %al_norm
sbb_al_chk:
  %rm1_w    = sub i32 %mi_row, 1
  %c_al_sb  = and i32 %mi_col, -2
  %a_m_sbb  = call i1 @avm_mi_has_ref(ptr %ictx, i32 %rm1_w, i32 %c_al_sb, i32 %ref_frame)
  %cal64    = zext i32 %c_al_sb to i64
  %pa_sb    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 166, i64 %cal64
  %ams8     = load i8, ptr %pa_sb, align 1
  %ams32    = zext i8 %ams8 to i32
  %ams_mm   = and i32 %ams32, 15
  br label %al_join
al_norm:
  %mc64    = zext i32 %mi_col to i64
  %pa      = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %mc64
  %am8_n   = load i8, ptr %pa, align 1
  %am32_n  = zext i8 %am8_n to i32
  %am_mm_n = and i32 %am32_n, 15
  br label %al_join
al_join:
  %a_m_eff = phi i1 [ %a_m, %al_norm ], [ %a_m_sbb, %sbb_al_chk ]
  %am_mm   = phi i32 [ %am_mm_n, %al_norm ], [ %ams_mm, %sbb_al_chk ]
  %am_w    = icmp sge i32 %am_mm, 2
  %a_wc    = and i1 %a_m_eff, %am_w
  %a_wi    = zext i1 %a_wc to i32

  %ar_rf0 = lshr i32 %far, 2
  %ar_rf  = and i32 %ar_rf0, 15
  %ar_cp0 = and i32 %far, 1024
  %ar_cp  = icmp ne i32 %ar_cp0, 0
  %ar_r1q = icmp eq i32 %ar_r1, %ref_frame
  %ar_r1m = and i1 %ar_cp, %ar_r1q
  %ar_ok0 = and i32 %far, 1
  %ar_ok1 = icmp ne i32 %ar_ok0, 0
  %ar_r0q = icmp eq i32 %ar_rf, %ref_frame
  %ar_ok2 = or i1 %ar_r0q, %ar_r1m
  %ar_ok3 = and i1 %ok_ar, %ar_ok1
  %ar_m   = and i1 %ar_ok3, %ar_ok2
  %cr0    = add i32 %mi_col, %bw_mi
  %cr     = sub i32 %cr0, 1
  %cr64   = zext i32 %cr to i64
  %par    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %cr64
  %arm8   = load i8, ptr %par, align 1
  %arm32  = zext i8 %arm8 to i32
  %arm_mm = and i32 %arm32, 15
  %arm_w  = icmp sge i32 %arm_mm, 2
  %ar_wc  = and i1 %ar_m, %arm_w
  br i1 %sbb_chk_a, label %sbb_ar_chk, label %ar_join
sbb_ar_chk:
  %c_ar_sb0  = sub i32 %cr0, 2
  %c_ar_sb   = and i32 %c_ar_sb0, -2
  %p_mic_w   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mic_w     = load i32, ptr %p_mic_w, align 4
  %sbb_ar_in = icmp ult i32 %c_ar_sb, %mic_w
  br i1 %sbb_ar_in, label %sbb_ar_rd, label %ar_join
sbb_ar_rd:
  %rm1_w2    = sub i32 %mi_row, 1
  %ar_m_sbb  = call i1 @avm_mi_has_ref(ptr %ictx, i32 %rm1_w2, i32 %c_ar_sb, i32 %ref_frame)
  %car64     = zext i32 %c_ar_sb to i64
  %par_sb    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 166, i64 %car64
  %arms8     = load i8, ptr %par_sb, align 1
  %arms32    = zext i8 %arms8 to i32
  %arms_mm   = and i32 %arms32, 15
  %arms_w    = icmp sge i32 %arms_mm, 2
  %bw_ge4     = icmp sge i32 %bw_mi, 4
  %ar_wc_s0  = and i1 %ar_m_sbb, %bw_ge4
  %ar_wc_sbb = and i1 %ar_wc_s0, %arms_w
  br label %ar_join
ar_join:
  %ar_m_eff  = phi i1 [ %ar_m, %al_join ], [ false, %sbb_ar_chk ], [ %ar_m_sbb, %sbb_ar_rd ]
  %ar_wc_eff = phi i1 [ %ar_wc, %al_join ], [ false, %sbb_ar_chk ], [ %ar_wc_sbb, %sbb_ar_rd ]
  %ar_wi     = zext i1 %ar_wc_eff to i32

  %l_rf0 = lshr i32 %lfl, 2
  %l_rf  = and i32 %l_rf0, 15
  %l_cp0 = and i32 %lfl, 1024
  %l_cp  = icmp ne i32 %l_cp0, 0
  %l_r1q = icmp eq i32 %l_r1, %ref_frame
  %l_r1m = and i1 %l_cp, %l_r1q
  %l_ok0 = and i32 %lfl, 1
  %l_ok1 = icmp ne i32 %l_ok0, 0
  %l_r0q = icmp eq i32 %l_rf, %ref_frame
  %l_ok2 = or i1 %l_r0q, %l_r1m
  %l_ok3 = and i1 %has_l, %l_ok1
  %l_m   = and i1 %l_ok3, %l_ok2
  %mr_0  = and i32 %mi_row, 63
  %mr_o  = add i32 %mr_0, 2048
  %mr64  = zext i32 %mr_o to i64
  %pl    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %mr64
  %lm8   = load i8, ptr %pl, align 1
  %lm32  = zext i8 %lm8 to i32
  %lm_mm = and i32 %lm32, 15
  %lm_w  = icmp sge i32 %lm_mm, 2
  %l_wc  = and i1 %l_m, %lm_w
  %l_wi  = zext i1 %l_wc to i32

  %lb_rf0 = lshr i32 %flb, 2
  %lb_rf  = and i32 %lb_rf0, 15
  %lb_cp0 = and i32 %flb, 1024
  %lb_cp  = icmp ne i32 %lb_cp0, 0
  %lb_r1q = icmp eq i32 %lb_r1, %ref_frame
  %lb_r1m = and i1 %lb_cp, %lb_r1q
  %lb_ok0 = and i32 %flb, 1
  %lb_ok1 = icmp ne i32 %lb_ok0, 0
  %lb_r0q = icmp eq i32 %lb_rf, %ref_frame
  %lb_ok2 = or i1 %lb_r0q, %lb_r1m
  %lb_ok3 = and i1 %ok_lb, %lb_ok1
  %lb_m   = and i1 %lb_ok3, %lb_ok2
  %rb0    = add i32 %mi_row, %bh_mi
  %rb1    = sub i32 %rb0, 1
  %rb     = and i32 %rb1, 63
  %rb_o   = add i32 %rb, 2048
  %rb64   = zext i32 %rb_o to i64
  %plb    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 %rb64
  %lbm8   = load i8, ptr %plb, align 1
  %lbm32  = zext i8 %lbm8 to i32
  %lbm_mm = and i32 %lbm32, 15
  %lbm_w  = icmp sge i32 %lbm_mm, 2
  %lb_wc  = and i1 %lb_m, %lbm_w
  %lb_wi  = zext i1 %lb_wc to i32

  %w0 = add i32 %a_wi, %ar_wi
  %w1 = add i32 %l_wi, %lb_wi
  %wctx = add i32 %w0, %w1

  %e0 = or i1 %a_m_eff, %ar_m_eff
  %e1 = or i1 %l_m, %lb_m
  %has_ext = or i1 %e0, %e1
  %ext_i = zext i1 %has_ext to i32
  %ext_sh = shl i32 %ext_i, 8
  ; Compute ext_ctx (bits 9..10) and cs_ctx (bits 11..12) using exact AV2 nb[0..1] spatial neighbors
  ; per dav2d/src/decode.c:1881-1907 & 3301-3318 (MM_WARP_CAUSAL=2, MM_WARP_DELTA=3, MM_WARP_EXTEND=4)
  ; Priority: 1) left-bottom (ok_lb), 2) above-right (has_top_sb && ok_ar), 3) left-top (has_l), 4) above-left (has_top_sb)
  %ht_ar = and i1 %has_top_sb, %ok_ar
  %no_lb = xor i1 %ok_lb, true
  %no_ar = xor i1 %ht_ar, true
  %no_lt = xor i1 %has_l, true
  %p0_ar = and i1 %no_lb, %ht_ar
  %p0_lt0 = and i1 %no_lb, %no_ar
  %p0_lt = and i1 %p0_lt0, %has_l
  %x1_a = select i1 %has_top_sb, i32 %am_mm, i32 0
  %x1_b = select i1 %p0_lt, i32 %lm_mm, i32 %x1_a
  %x1_c = select i1 %p0_ar, i32 %arm_mm, i32 %x1_b
  %x1_mm = select i1 %ok_lb, i32 %lbm_mm, i32 %x1_c
  ; Slot 1: second available among lb, ar, lt, at
  %s1a_lt = and i1 %no_ar, %has_l
  %y_a0 = select i1 %has_top_sb, i32 %am_mm, i32 0
  %y_a1 = select i1 %s1a_lt, i32 %lm_mm, i32 %y_a0
  %y_a  = select i1 %ht_ar, i32 %arm_mm, i32 %y_a1
  %y_b0 = select i1 %has_top_sb, i32 %am_mm, i32 0
  %y_b  = select i1 %has_l, i32 %lm_mm, i32 %y_b0
  %y_c  = select i1 %has_top_sb, i32 %am_mm, i32 0
  %x2_0 = select i1 %p0_lt, i32 %y_c, i32 0
  %x2_1 = select i1 %p0_ar, i32 %y_b, i32 %x2_0
  %x2_mm = select i1 %ok_lb, i32 %y_a, i32 %x2_1
  %x1_ge2 = icmp sge i32 %x1_mm, 2
  %x2_ge2 = icmp sge i32 %x2_mm, 2
  %e1_i = zext i1 %x1_ge2 to i32
  %e2_i = zext i1 %x2_ge2 to i32
  %ext_ctx = add i32 %e1_i, %e2_i
  %ext_gt0 = icmp sgt i32 %ext_ctx, 0
  %x1_eq2 = icmp eq i32 %x1_mm, 2
  %x2_eq2 = icmp eq i32 %x2_mm, 2
  %c0_i = zext i1 %ext_gt0 to i32
  %c1_i = zext i1 %x1_eq2 to i32
  %c2_i = zext i1 %x2_eq2 to i32
  %cs_0 = add i32 %c0_i, %c1_i
  %cs_ctx = add i32 %cs_0, %c2_i
  %ectx_sh = shl i32 %ext_ctx, 9
  %cctx_sh = shl i32 %cs_ctx, 11
  %res0 = or i32 %wctx, %ext_sh
  %res1 = or i32 %res0, %ectx_sh
  %res = or i32 %res1, %cctx_sh
  ret i32 %res
}

define internal i1 @avm_bacp_get_mask(ptr %mask, i32 %bw, i32 %bh,
                                      i32 %bx, i32 %by,
                                      i32 %mv0c, i32 %mv0r, i32 %mv1c, i32 %mv1r,
                                      i32 %sp_sh, i32 %iw, i32 %ih) {
entry:
  %dx0 = ashr i32 %mv0c, %sp_sh
  %dy0 = ashr i32 %mv0r, %sp_sh
  %dx1 = ashr i32 %mv1c, %sp_sh
  %dy1 = ashr i32 %mv1r, %sp_sh
  %x0  = add i32 %bx, %dx0
  %y0  = add i32 %by, %dy0
  %x1  = add i32 %bx, %dx1
  %y1  = add i32 %by, %dy1
  %x0e = add i32 %x0, %bw
  %x1e = add i32 %x1, %bw
  %y0e = add i32 %y0, %bh
  %y1e = add i32 %y1, %bh
  %c0  = icmp slt i32 %x0, 0
  %c1  = icmp slt i32 %x1, 0
  %c2  = icmp slt i32 %y0, 0
  %c3  = icmp slt i32 %y1, 0
  %c4  = icmp sge i32 %x0e, %iw
  %c5  = icmp sge i32 %x1e, %iw
  %c6  = icmp sge i32 %y0e, %ih
  %c7  = icmp sge i32 %y1e, %ih
  %c01 = or i1 %c0, %c1
  %c23 = or i1 %c2, %c3
  %c45 = or i1 %c4, %c5
  %c67 = or i1 %c6, %c7
  %ca  = or i1 %c01, %c23
  %cb  = or i1 %c45, %c67
  %oob = or i1 %ca, %cb
  br i1 %oob, label %fill, label %ret_false
fill:
  %bw64 = zext i32 %bw to i64
  br label %yl
yl:
  %y = phi i32 [ 0, %fill ], [ %yn, %ye ]
  %y64 = zext i32 %y to i64
  %ro  = mul i64 %y64, %bw64
  %py0 = add i32 %y0, %y
  %py1 = add i32 %y1, %y
  %py0_ok = icmp ult i32 %py0, %ih
  %py1_ok = icmp ult i32 %py1, %ih
  br label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xl ]
  %x64 = zext i32 %x to i64
  %px0 = add i32 %x0, %x
  %px1 = add i32 %x1, %x
  %px0_ok = icmp ult i32 %px0, %iw
  %px1_ok = icmp ult i32 %px1, %iw
  %ok0 = and i1 %px0_ok, %py0_ok
  %ok1 = and i1 %px1_ok, %py1_ok
  %p0  = zext i1 %ok0 to i32
  %p1  = zext i1 %ok1 to i32
  %df  = sub i32 %p0, %p1
  %df1 = add i32 %df, 1
  %w   = shl i32 %df1, 5
  %w8  = trunc i32 %w to i8
  %off = add i64 %ro, %x64
  %pm  = getelementptr inbounds i8, ptr %mask, i64 %off
  store i8 %w8, ptr %pm, align 1
  %xn  = add nuw nsw i32 %x, 1
  %xc  = icmp slt i32 %xn, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add nuw nsw i32 %y, 1
  %yc = icmp slt i32 %yn, %bh
  br i1 %yc, label %yl, label %ret_true
ret_true:
  ret i1 true
ret_false:
  ret i1 false
}

define internal i32 @avm_map_ddt_1d(i32 %t, i32 %tx_sh, i32 %inter_ddt) alwaysinline {
entry:
  %ddt_on = icmp ne i32 %inter_ddt, 0
  %is_8   = icmp eq i32 %tx_sh, 1
  %is_16  = icmp eq i32 %tx_sh, 2
  %sz_ok  = or i1 %is_8, %is_16
  %is_a   = icmp eq i32 %t, 1
  %is_fa  = icmp eq i32 %t, 2
  %t_ok   = or i1 %is_a, %is_fa
  %ok0    = and i1 %ddt_on, %sz_ok
  %ok     = and i1 %ok0, %t_ok
  %t_ddt  = add i32 %t, 3
  %res    = select i1 %ok, i32 %t_ddt, i32 %t
  ret i32 %res
}

define internal void @avm_inter_itx2d_wh_add_8bit(
    ptr %ictx, ptr %core, ptr %dq, ptr %dst, i32 %stride,
    i32 %lw, i32 %lh, i32 %is_idtx, i32 %allow_ddt) {
entry:
  %id_b = icmp ne i32 %is_idtx, 0
  br i1 %id_b, label %do_idtx, label %chk_hv
do_idtx:
  call void @avm_v15_itx2d_wh_add_8bit(ptr %dq, ptr %dst, i32 %stride, i32 %lw, i32 %lh, i32 3, i32 3)
  ret void
chk_hv:
  %p_hv = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 67
  %hv0  = load i32, ptr %p_hv, align 4
  %hv   = and i32 %hv0, 63
  %hv_nz = icmp ne i32 %hv, 0
  br i1 %hv_nz, label %do_hv, label %do_dct
do_dct:
  call void @avm_v15_idct2d_wh_add_8bit(ptr %dq, ptr %dst, i32 %stride, i32 %lw, i32 %lh)
  ret void
do_hv:
  %th0 = and i32 %hv, 15
  %tv0 = lshr i32 %hv, 4
  %p_s18 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18   = load i32, ptr %p_s18, align 4
  %ddt0  = lshr i32 %s18, 29
  %ddt_s = and i32 %ddt0, 1
  %ddt   = and i32 %ddt_s, %allow_ddt
  %th    = call i32 @avm_map_ddt_1d(i32 %th0, i32 %lw, i32 %ddt)
  %tv    = call i32 @avm_map_ddt_1d(i32 %tv0, i32 %lh, i32 %ddt)
  call void @avm_v15_itx2d_wh_add_8bit(ptr %dq, ptr %dst, i32 %stride, i32 %lw, i32 %lh, i32 %th, i32 %tv)
  ret void
}

define internal i32 @avm_read_wedge_idx(ptr %ictx, ptr %m, i32 %upd) {
entry:
  %p_wq      = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 95, i64 0
  %w_quad    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wq, i32 4, i32 %upd)
  %w_ao      = mul i32 %w_quad, 9
  %w_ao64    = zext i32 %w_ao to i64
  %p_wa      = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 96, i64 %w_ao64
  %w_ar      = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wa, i32 5, i32 %upd)
  %w_q5      = mul i32 %w_quad, 5
  %w_ang     = add i32 %w_q5, %w_ar
  %w_am1     = sub i32 %w_ang, 1
  %w_d2_a    = icmp uge i32 %w_am1, 9
  %w_d2_b    = icmp eq i32 %w_ang, 5
  %w_use_d2  = or i1 %w_d2_a, %w_d2_b
  br i1 %w_use_d2, label %wd2, label %wd4
wd2:
  %p_wd2     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 98, i64 0
  %w_d2r     = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wd2, i32 3, i32 %upd)
  %w_d2v     = add i32 %w_d2r, 1
  br label %fin
wd4:
  %p_wd4     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 97, i64 0
  %w_d4v     = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wd4, i32 4, i32 %upd)
  br label %fin
fin:
  %w_dist    = phi i32 [ %w_d2v, %wd2 ], [ %w_d4v, %wd4 ]
  %w_ad0     = shl i32 %w_ang, 2
  %w_ad      = or i32 %w_ad0, %w_dist
  %w_ad64    = zext i32 %w_ad to i64
  %p_wi      = getelementptr inbounds [80 x i8], ptr @avm_wedge_ad2idx, i64 0, i64 %w_ad64
  %wi8       = load i8, ptr %p_wi, align 1
  %w_idx     = zext i8 %wi8 to i32
  ret i32 %w_idx
}

define internal void @avm_mi_splat_warpmv(ptr %ictx, i32 %bx, i32 %by, i32 %bw4, i32 %bh4, i32 %flags, ptr %mat6) {
entry:
  %p0 = getelementptr inbounds i32, ptr %mat6, i64 0
  %p1 = getelementptr inbounds i32, ptr %mat6, i64 1
  %p2 = getelementptr inbounds i32, ptr %mat6, i64 2
  %p3 = getelementptr inbounds i32, ptr %mat6, i64 3
  %p4 = getelementptr inbounds i32, ptr %mat6, i64 4
  %p5 = getelementptr inbounds i32, ptr %mat6, i64 5
  %m0 = load i32, ptr %p0, align 4
  %m1 = load i32, ptr %p1, align 4
  %m2 = load i32, ptr %p2, align 4
  %m3 = load i32, ptr %p3, align 4
  %m4 = load i32, ptr %p4, align 4
  %m5 = load i32, ptr %p5, align 4
  %dm2 = sub i32 %m2, 65536
  %dm5 = sub i32 %m5, 65536
  %bx1 = add i32 %bx, 1
  %by1 = add i32 %by, 1
  %m0s = ashr i32 %m0, 2
  %m1s = ashr i32 %m1, 2
  %t0x = mul i32 %dm2, %bx1
  %t1x = mul i32 %m3, %by1
  %t2x = add i32 %t0x, %t1x
  %mvx0 = add i32 %t2x, %m0s
  %t0y = mul i32 %m4, %bx1
  %t1y = mul i32 %dm5, %by1
  %t2y = add i32 %t0y, %m1s
  %mvy0 = add i32 %t2y, %t1y
  %dx_x = shl i32 %dm2, 1
  %dy_x = shl i32 %m4, 1
  %dx_y = shl i32 %m3, 1
  %dy_y = shl i32 %dm5, 1
  call void @avm_mi_fill_rect(ptr %ictx, i32 %by, i32 %bx, i32 %bw4, i32 %bh4, i32 %flags, i32 0, i32 0)
  %p_mir_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir_w = load i32, ptr %p_mir_w, align 4
  %mic_w = load i32, ptr %p_mic_w, align 4
  br label %y_lp

y_lp:
  %y    = phi i32 [ 0, %entry ], [ %y_n, %y_next ]
  %mvx  = phi i32 [ %mvx0, %entry ], [ %mvx_n, %y_next ]
  %mvy  = phi i32 [ %mvy0, %entry ], [ %mvy_n, %y_next ]
  %y_d  = icmp sge i32 %y, %bh4
  br i1 %y_d, label %done, label %x_lp

x_lp:
  %x    = phi i32 [ 0, %y_lp ], [ %x_n, %splat_done ]
  %mvxi = phi i32 [ %mvx, %y_lp ], [ %mvxi_n, %splat_done ]
  %mvyi = phi i32 [ %mvy, %y_lp ], [ %mvyi_n, %splat_done ]
  %x_d  = icmp sge i32 %x, %bw4
  br i1 %x_d, label %y_next, label %x_body

x_body:
  %y_neg = icmp slt i32 %mvyi, 0
  %y_abs0 = sub i32 0, %mvyi
  %y_abs = select i1 %y_neg, i32 %y_abs0, i32 %mvyi
  %y_p   = add i32 %y_abs, 1024
  %y_r   = ashr i32 %y_p, 11
  %y_rn  = sub i32 0, %y_r
  %y_s   = select i1 %y_neg, i32 %y_rn, i32 %y_r
  %wy0   = call i32 @llvm.smax.i32(i32 %y_s, i32 -65535)
  %wy    = call i32 @llvm.smin.i32(i32 %wy0, i32 65535)
  %x_neg = icmp slt i32 %mvxi, 0
  %x_abs0 = sub i32 0, %mvxi
  %x_abs = select i1 %x_neg, i32 %x_abs0, i32 %mvxi
  %x_p   = add i32 %x_abs, 1024
  %x_r   = ashr i32 %x_p, 11
  %x_rn  = sub i32 0, %x_r
  %x_s   = select i1 %x_neg, i32 %x_rn, i32 %x_r
  %wx0   = call i32 @llvm.smax.i32(i32 %x_s, i32 -65535)
  %wx    = call i32 @llvm.smin.i32(i32 %wx0, i32 65535)
  %mr_a  = add i32 %by, %y
  %mc_a  = add i32 %bx, %x
  %wy16  = and i32 %wy, 65535
  %wx16  = shl i32 %wx, 16
  %w1_v  = or i32 %wy16, %wx16
  br label %splat_r_lp
splat_r_lp:
  %sr_i = phi i32 [ 0, %x_body ], [ %sr_n, %splat_r_next ]
  %sr_d = icmp slt i32 %sr_i, 2
  br i1 %sr_d, label %splat_r_chk, label %splat_done
splat_r_chk:
  %sr_r = add i32 %mr_a, %sr_i
  %sr_ok = icmp slt i32 %sr_r, %mir_w
  br i1 %sr_ok, label %splat_c_lp, label %splat_r_next
splat_c_lp:
  %sc_i = phi i32 [ 0, %splat_r_chk ], [ %sc_n, %splat_c_next ]
  %sc_d = icmp slt i32 %sc_i, 2
  br i1 %sc_d, label %splat_c_chk, label %splat_r_next
splat_c_chk:
  %sc_c = add i32 %mc_a, %sc_i
  %sc_ok = icmp slt i32 %sc_c, %mic_w
  br i1 %sc_ok, label %splat_st, label %splat_c_next
splat_st:
  %pm_sp = call ptr @avm_mi_ptr(ptr %ictx, i32 %sr_r, i32 %sc_c)
  %pw1_sp = getelementptr inbounds i32, ptr %pm_sp, i64 1
  store i32 %w1_v, ptr %pw1_sp, align 4
  br label %splat_c_next
splat_c_next:
  %sc_n = add nuw nsw i32 %sc_i, 1
  br label %splat_c_lp
splat_r_next:
  %sr_n = add nuw nsw i32 %sr_i, 1
  br label %splat_r_lp
splat_done:
  %mvxi_n = add i32 %mvxi, %dx_x
  %mvyi_n = add i32 %mvyi, %dy_x
  %x_n    = add nuw nsw i32 %x, 2
  br label %x_lp

y_next:
  %mvx_n = add i32 %mvx, %dx_y
  %mvy_n = add i32 %mvy, %dy_y
  %y_n   = add nuw nsw i32 %y, 2
  br label %y_lp

done:
  ret void
}

define internal void @avm_v15_set_affine_mv2d(i32 %bw4, i32 %bh4, i32 %mv_r, i32 %mv_c, ptr %mat6, i32 %bx4, i32 %by4) {
entry:
  %bw2   = shl i32 %bw4, 1
  %bh2   = shl i32 %bh4, 1
  %rsux  = sub i32 %bw2, 1
  %rsuy  = sub i32 %bh2, 1
  %bx4_4 = shl i32 %bx4, 2
  %by4_4 = shl i32 %by4, 2
  %isux  = add i32 %bx4_4, %rsux
  %isuy  = add i32 %by4_4, %rsuy
  %isux64 = sext i32 %isux to i64
  %isuy64 = sext i32 %isuy to i64
  %p2 = getelementptr inbounds i32, ptr %mat6, i64 2
  %p3 = getelementptr inbounds i32, ptr %mat6, i64 3
  %p4 = getelementptr inbounds i32, ptr %mat6, i64 4
  %p5 = getelementptr inbounds i32, ptr %mat6, i64 5
  %m2 = load i32, ptr %p2, align 4
  %m3 = load i32, ptr %p3, align 4
  %m4 = load i32, ptr %p4, align 4
  %m5 = load i32, ptr %p5, align 4
  %m2_s = sub i32 %m2, 65536
  %m5_s = sub i32 %m5, 65536
  %m2_64 = sext i32 %m2_s to i64
  %m3_64 = sext i32 %m3 to i64
  %m4_64 = sext i32 %m4 to i64
  %m5_64 = sext i32 %m5_s to i64
  %mvc64 = sext i32 %mv_c to i64
  %mvr64 = sext i32 %mv_r to i64
  %tx0 = mul i64 %mvc64, 8192
  %tx1 = mul i64 %isux64, %m2_64
  %tx2 = mul i64 %isuy64, %m3_64
  %tx3 = sub i64 %tx0, %tx1
  %tx4 = sub i64 %tx3, %tx2
  %tx_lo = icmp slt i64 %tx4, -134217728
  %tx_hi = icmp sgt i64 %tx4, 134217664
  %tx5 = select i1 %tx_lo, i64 -134217728, i64 %tx4
  %tx6 = select i1 %tx_hi, i64 134217664, i64 %tx5
  %m0  = trunc i64 %tx6 to i32
  %ty0 = mul i64 %mvr64, 8192
  %ty1 = mul i64 %isux64, %m4_64
  %ty2 = mul i64 %isuy64, %m5_64
  %ty3 = sub i64 %ty0, %ty1
  %ty4 = sub i64 %ty3, %ty2
  %ty_lo = icmp slt i64 %ty4, -134217728
  %ty_hi = icmp sgt i64 %ty4, 134217664
  %ty5 = select i1 %ty_lo, i64 -134217728, i64 %ty4
  %ty6 = select i1 %ty_hi, i64 134217664, i64 %ty5
  %m1  = trunc i64 %ty6 to i32
  store i32 %m0, ptr %mat6, align 4
  %p1 = getelementptr inbounds i32, ptr %mat6, i64 1
  store i32 %m1, ptr %p1, align 4
  ret void
}

define internal i32 @avm_v15_derive_alpha(i32 %num, i32 %den, i32 %alpha_def) {
entry:
  %num_z = icmp eq i32 %num, 0
  %den_le0 = icmp sle i32 %den, 0
  %bail0 = or i1 %num_z, %den_le0
  br i1 %bail0, label %ret_def, label %calc
calc:
  %num_abs = call i32 @llvm.abs.i32(i32 %num, i1 false)
  %lz_n = call i32 @llvm.ctlz.i32(i32 %num_abs, i1 true)
  %lz_d = call i32 @llvm.ctlz.i32(i32 %den, i1 true)
  %sh_n = sub i32 31, %lz_n
  %sh_d = sub i32 31, %lz_d
  %p2_d = shl i32 1, %sh_d
  %e_d  = sub i32 %den, %p2_d
  %sd_gt7 = icmp sgt i32 %sh_d, 7
  br i1 %sd_gt7, label %fd_hi, label %fd_lo
fd_hi:
  %sd_m8 = sub i32 %sh_d, 8
  %sd_m7 = sub i32 %sh_d, 7
  %rd_d  = shl i32 1, %sd_m8
  %ed_r  = add i32 %e_d, %rd_d
  %fd_v0 = ashr i32 %ed_r, %sd_m7
  br label %fd_done
fd_lo:
  %d7_s  = sub i32 7, %sh_d
  %fd_v1 = shl i32 %e_d, %d7_s
  br label %fd_done
fd_done:
  %f_d = phi i32 [ %fd_v0, %fd_hi ], [ %fd_v1, %fd_lo ]
  %sn_gt7 = icmp sgt i32 %sh_n, 7
  br i1 %sn_gt7, label %fn_hi, label %fn_lo
fn_hi:
  %sn_m8 = sub i32 %sh_n, 8
  %sn_m7 = sub i32 %sh_n, 7
  %rd_n  = shl i32 1, %sn_m8
  %na_r  = add i32 %num_abs, %rd_n
  %fn_v0 = ashr i32 %na_r, %sn_m7
  br label %fn_done
fn_lo:
  %n7_s  = sub i32 7, %sh_n
  %fn_v1 = shl i32 %num_abs, %n7_s
  br label %fn_done
fn_done:
  %f_n = phi i32 [ %fn_v0, %fn_hi ], [ %fn_v1, %fn_lo ]
  %sa0 = sub i32 %sh_d, %sh_n
  %sh_add = sub i32 %sa0, 8
  %sa_gt1 = icmp sgt i32 %sh_add, 1
  br i1 %sa_gt1, label %ret_def, label %do_div
do_div:
  %sh0 = add i32 16, %sh_add
  %sh0_lt0 = icmp slt i32 %sh0, 0
  br i1 %sh0_lt0, label %got_ta, label %do_recip
do_recip:
  %fd64 = zext i32 %f_d to i64
  %pr = getelementptr inbounds [129 x i16], ptr @avm_div_recip, i64 0, i64 %fd64
  %rec16 = load i16, ptr %pr, align 2
  %rec = zext i16 %rec16 to i32
  %prod = mul i32 %rec, %f_n
  %quot = ashr i32 %prod, %sh0
  %ta_c = call i32 @llvm.smin.i32(i32 %quot, i32 511)
  br label %got_ta
got_ta:
  %ta = phi i32 [ 511, %do_div ], [ %ta_c, %do_recip ]
  %ta_z = icmp eq i32 %ta, 0
  br i1 %ta_z, label %ret_def, label %apply_sgn
apply_sgn:
  %is_neg = icmp slt i32 %num, 0
  %ta_neg = sub i32 0, %ta
  %res = select i1 %is_neg, i32 %ta_neg, i32 %ta
  ret i32 %res
ret_def:
  ret i32 %alpha_def
}

define internal void @avm_v15_bawp_8bit(ptr %ictx, i32 %bawp_idx, i32 %mv_r, i32 %mv_c,
                                         ptr %dst, i32 %stride, ptr %cur_base, i32 %cur_stride,
                                         ptr %ref_base, i32 %ref_stride, i32 %refidx,
                                         i32 %bx_px, i32 %by_px, i32 %bw_px, i32 %bh_px,
                                         i32 %tx0, i32 %ty0, i32 %pw, i32 %ph,
                                         i32 %plane, i32 %alpha_y_in, ptr %alpha_y_out) {
entry:
  %is_y = icmp eq i32 %plane, 0
  br i1 %is_y, label %init_ay, label %prep
init_ay:
  store i32 256, ptr %alpha_y_out, align 4
  br label %prep
prep:
  %chroma = select i1 %is_y, i32 0, i32 1
  %sh_mv = add i32 3, %chroma
  %mc_ge0 = icmp sge i32 %mv_c, 0
  %mr_ge0 = icmp sge i32 %mv_r, 0
  %mc_b = zext i1 %mc_ge0 to i32
  %mr_b = zext i1 %mr_ge0 to i32
  %mc_p3 = add i32 %mv_c, 3
  %mr_p3 = add i32 %mv_r, 3
  %mc_rnd = add i32 %mc_p3, %mc_b
  %mr_rnd = add i32 %mr_p3, %mr_b
  %mvx = ashr i32 %mc_rnd, %sh_mv
  %mvy = ashr i32 %mr_rnd, %sh_mv
  %ref_x = add i32 %bx_px, %mvx
  %ref_y = add i32 %by_px, %mvy
  %rem_w = sub i32 %pw, %bx_px
  %rem_h = sub i32 %ph, %by_px
  %w_px = call i32 @llvm.smin.i32(i32 %bw_px, i32 %rem_w)
  %h_px = call i32 @llvm.smin.i32(i32 %bh_px, i32 %rem_h)
  %w_le0 = icmp sle i32 %w_px, 0
  %h_le0 = icmp sle i32 %h_px, 0
  %rx_m1 = sub i32 %ref_x, 1
  %ry_m1 = sub i32 %ref_y, 1
  %rx_e = add i32 %ref_x, %w_px
  %ry_e = add i32 %ref_y, %h_px
  %oob0 = icmp slt i32 %rx_m1, 0
  %oob1 = icmp slt i32 %ry_m1, 0
  %oob2 = icmp sgt i32 %rx_e, %pw
  %oob3 = icmp sgt i32 %ry_e, %ph
  %b0 = or i1 %w_le0, %h_le0
  %b1 = or i1 %oob0, %oob1
  %b2 = or i1 %oob2, %oob3
  %b01 = or i1 %b0, %b1
  %bail = or i1 %b01, %b2
  br i1 %bail, label %exit, label %edges
edges:
  %hl_b = icmp sgt i32 %bx_px, %tx0
  %ha_b = icmp sgt i32 %by_px, %ty0
  %both_b = and i1 %hl_b, %ha_b
  %hl = zext i1 %hl_b to i32
  %ha = zext i1 %ha_b to i32
  %both = zext i1 %both_b to i32
  %lz_w = call i32 @llvm.ctlz.i32(i32 %w_px, i1 true)
  %lz_h = call i32 @llvm.ctlz.i32(i32 %h_px, i1 true)
  %lw_raw = sub i32 29, %lz_w
  %lh_raw = sub i32 29, %lz_h
  %max_l = sub i32 2, %chroma
  %lw0 = call i32 @llvm.smax.i32(i32 %lw_raw, i32 0)
  %lh0 = call i32 @llvm.smax.i32(i32 %lh_raw, i32 0)
  %lw4 = call i32 @llvm.smin.i32(i32 %lw0, i32 %max_l)
  %lh4 = call i32 @llvm.smin.i32(i32 %lh0, i32 %max_l)
  %t0 = mul i32 %both, 3
  %t1 = add i32 %t0, %lh4
  %t2 = mul i32 %t1, 3
  %t3 = add i32 %t2, %lw4
  %t4 = shl i32 %t3, 1
  %t4_64 = zext i32 %t4 to i64
  %t5_64 = add i64 %t4_64, 1
  %pa_e = getelementptr inbounds [36 x i8], ptr @avm_bawp_edge_tbl, i64 0, i64 %t4_64
  %pl_e = getelementptr inbounds [36 x i8], ptr @avm_bawp_edge_tbl, i64 0, i64 %t5_64
  %na_8 = load i8, ptr %pa_e, align 1
  %nl_8 = load i8, ptr %pl_e, align 1
  %na_0 = zext i8 %na_8 to i32
  %nl_0 = zext i8 %nl_8 to i32
  %n_above_l2 = mul i32 %ha, %na_0
  %n_left_l2  = mul i32 %hl, %nl_0
  %eq_al = icmp eq i32 %n_above_l2, %n_left_l2
  %na_nz = icmp ne i32 %n_above_l2, 0
  %na_b = zext i1 %na_nz to i32
  %c_add = select i1 %eq_al, i32 %na_b, i32 %n_left_l2
  %count_l2 = add i32 %n_above_l2, %c_add
  %do_abv = icmp sgt i32 %n_above_l2, 0
  br i1 %do_abv, label %abv_init, label %abv_done
abv_init:
  %bw_e = shl i32 4, %lw4
  %step_a = lshr i32 %bw_e, %n_above_l2
  %start_a = lshr i32 %step_a, 1
  %ry_m1_64 = sext i32 %ry_m1 to i64
  %rs_64 = sext i32 %ref_stride to i64
  %rx_64 = sext i32 %ref_x to i64
  %ra_off0 = mul i64 %ry_m1_64, %rs_64
  %ra_off1 = add i64 %ra_off0, %rx_64
  %by_m1 = sub i32 %by_px, 1
  %by_m1_64 = sext i32 %by_m1 to i64
  %cs_64 = sext i32 %cur_stride to i64
  %bx_64 = sext i32 %bx_px to i64
  %ca_off0 = mul i64 %by_m1_64, %cs_64
  %ca_off1 = add i64 %ca_off0, %bx_64
  br label %abv_lp
abv_lp:
  %ai = phi i32 [ %start_a, %abv_init ], [ %ai_n, %abv_body ]
  %asx = phi i32 [ 0, %abv_init ], [ %asx_n, %abv_body ]
  %asy = phi i32 [ 0, %abv_init ], [ %asy_n, %abv_body ]
  %asxy = phi i32 [ 0, %abv_init ], [ %asxy_n, %abv_body ]
  %asx2 = phi i32 [ 0, %abv_init ], [ %asx2_n, %abv_body ]
  %ad = icmp slt i32 %ai, %bw_e
  br i1 %ad, label %abv_body, label %abv_done
abv_body:
  %ai64 = zext i32 %ai to i64
  %ro_a = add i64 %ra_off1, %ai64
  %co_a = add i64 %ca_off1, %ai64
  %pr_a = getelementptr inbounds i8, ptr %ref_base, i64 %ro_a
  %pc_a = getelementptr inbounds i8, ptr %cur_base, i64 %co_a
  %rx8 = load i8, ptr %pr_a, align 1
  %cy8 = load i8, ptr %pc_a, align 1
  %axv = zext i8 %rx8 to i32
  %ayv = zext i8 %cy8 to i32
  %axy = mul i32 %axv, %ayv
  %ax2 = mul i32 %axv, %axv
  %asx_n = add i32 %asx, %axv
  %asy_n = add i32 %asy, %ayv
  %asxy_n = add i32 %asxy, %axy
  %asx2_n = add i32 %asx2, %ax2
  %ai_n = add i32 %ai, %step_a
  br label %abv_lp
abv_done:
  %sx0 = phi i32 [ 0, %edges ], [ %asx, %abv_lp ]
  %sy0 = phi i32 [ 0, %edges ], [ %asy, %abv_lp ]
  %sxy0 = phi i32 [ 0, %edges ], [ %asxy, %abv_lp ]
  %sx20 = phi i32 [ 0, %edges ], [ %asx2, %abv_lp ]
  %do_lft = icmp sgt i32 %n_left_l2, 0
  br i1 %do_lft, label %lft_init, label %lft_done
lft_init:
  %bh_e = shl i32 4, %lh4
  %step_l = lshr i32 %bh_e, %n_left_l2
  %start_l = lshr i32 %step_l, 1
  %rs_l64 = sext i32 %ref_stride to i64
  %cs_l64 = sext i32 %cur_stride to i64
  %ry_l64 = sext i32 %ref_y to i64
  %by_l64 = sext i32 %by_px to i64
  %rx_m1_64 = sext i32 %rx_m1 to i64
  %bx_m1 = sub i32 %bx_px, 1
  %bx_m1_64 = sext i32 %bx_m1 to i64
  br label %lft_lp
lft_lp:
  %li = phi i32 [ %start_l, %lft_init ], [ %li_n, %lft_body ]
  %lsx = phi i32 [ %sx0, %lft_init ], [ %lsx_n, %lft_body ]
  %lsy = phi i32 [ %sy0, %lft_init ], [ %lsy_n, %lft_body ]
  %lsxy = phi i32 [ %sxy0, %lft_init ], [ %lsxy_n, %lft_body ]
  %lsx2 = phi i32 [ %sx20, %lft_init ], [ %lsx2_n, %lft_body ]
  %ld = icmp slt i32 %li, %bh_e
  br i1 %ld, label %lft_body, label %lft_done
lft_body:
  %li64 = zext i32 %li to i64
  %ry_i = add i64 %ry_l64, %li64
  %by_i = add i64 %by_l64, %li64
  %ro_l0 = mul i64 %ry_i, %rs_l64
  %co_l0 = mul i64 %by_i, %cs_l64
  %ro_l = add i64 %ro_l0, %rx_m1_64
  %co_l = add i64 %co_l0, %bx_m1_64
  %pr_l = getelementptr inbounds i8, ptr %ref_base, i64 %ro_l
  %pc_l = getelementptr inbounds i8, ptr %cur_base, i64 %co_l
  %lx8 = load i8, ptr %pr_l, align 1
  %ly8 = load i8, ptr %pc_l, align 1
  %lxv = zext i8 %lx8 to i32
  %lyv = zext i8 %ly8 to i32
  %lxy = mul i32 %lxv, %lyv
  %lx2 = mul i32 %lxv, %lxv
  %lsx_n = add i32 %lsx, %lxv
  %lsy_n = add i32 %lsy, %lyv
  %lsxy_n = add i32 %lsxy, %lxy
  %lsx2_n = add i32 %lsx2, %lx2
  %li_n = add i32 %li, %step_l
  br label %lft_lp
lft_done:
  %sum_x = phi i32 [ %sx0, %abv_done ], [ %lsx, %lft_lp ]
  %sum_y = phi i32 [ %sy0, %abv_done ], [ %lsy, %lft_lp ]
  %sum_xy = phi i32 [ %sxy0, %abv_done ], [ %lsxy, %lft_lp ]
  %sum_x2 = phi i32 [ %sx20, %abv_done ], [ %lsx2, %lft_lp ]
  br i1 %is_y, label %alpha_y, label %alpha_uv
alpha_uv:
  %has_any_e = or i1 %hl_b, %ha_b
  %a_uv = select i1 %has_any_e, i32 %alpha_y_in, i32 256
  br label %alpha_done
alpha_y:
  %is_imp = icmp eq i32 %bawp_idx, 1
  br i1 %is_imp, label %alpha_imp, label %alpha_exp
alpha_exp:
  %rf64 = zext i32 %refidx to i64
  %p_rd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %rf64
  %rd_v = load i32, ptr %p_rd, align 4
  %ard  = call i32 @llvm.abs.i32(i32 %rd_v, i1 false)
  %ard_gt4 = icmp sgt i32 %ard, 4
  %ard_b = zext i1 %ard_gt4 to i32
  %bw_sh2 = ashr i32 %bawp_idx, 2
  %idx0 = add i32 1, %bw_sh2
  %idx1 = add i32 %idx0, %ard_b
  %bw_b0 = and i32 %bawp_idx, 1
  %bw_pos = icmp ne i32 %bw_b0, 0
  %idx_neg = sub i32 0, %idx1
  %idx_s = select i1 %bw_pos, i32 %idx1, i32 %idx_neg
  %s16 = mul i32 16, %idx_s
  %a_exp = add i32 256, %s16
  br label %alpha_done
alpha_imp:
  %cl2_nz = icmp ne i32 %count_l2, 0
  br i1 %cl2_nz, label %alpha_imp_calc, label %alpha_done
alpha_imp_calc:
  %sx64 = sext i32 %sum_x to i64
  %sy64 = sext i32 %sum_y to i64
  %cl2_64 = zext i32 %count_l2 to i64
  %pxy64 = mul i64 %sx64, %sy64
  %px264 = mul i64 %sx64, %sx64
  %pxy_s = ashr i64 %pxy64, %cl2_64
  %px2_s = ashr i64 %px264, %cl2_64
  %pxy_32 = trunc i64 %pxy_s to i32
  %px2_32 = trunc i64 %px2_s to i32
  %num = sub i32 %sum_xy, %pxy_32
  %den = sub i32 %sum_x2, %px2_32
  %a_imp = call i32 @avm_v15_derive_alpha(i32 %num, i32 %den, i32 256)
  br label %alpha_done
alpha_done:
  %alpha = phi i32 [ %a_uv, %alpha_uv ], [ %a_exp, %alpha_exp ], [ 256, %alpha_imp ], [ %a_imp, %alpha_imp_calc ]
  br i1 %is_y, label %save_ay, label %calc_beta
save_ay:
  store i32 %alpha, ptr %alpha_y_out, align 4
  br label %calc_beta
calc_beta:
  %has_cnt = icmp ne i32 %count_l2, 0
  br i1 %has_cnt, label %beta_calc, label %morph_init
beta_calc:
  %sy_sh8 = shl i32 %sum_y, 8
  %sx_a = mul i32 %sum_x, %alpha
  %diff = sub i32 %sy_sh8, %sx_a
  %adiff = call i32 @llvm.abs.i32(i32 %diff, i1 false)
  %bq = ashr i32 %adiff, %count_l2
  %d_neg = icmp slt i32 %diff, 0
  %bq_neg = sub i32 0, %bq
  %beta_v = select i1 %d_neg, i32 %bq_neg, i32 %bq
  br label %morph_init
morph_init:
  %beta = phi i32 [ -128, %calc_beta ], [ %beta_v, %beta_calc ]
  %st64 = sext i32 %stride to i64
  br label %my_lp
my_lp:
  %my = phi i32 [ 0, %morph_init ], [ %my_n, %my_next ]
  %my_d = icmp slt i32 %my, %bh_px
  br i1 %my_d, label %mx_lp, label %exit
mx_lp:
  %mx = phi i32 [ 0, %my_lp ], [ %mx_n, %mx_body ]
  %mx_d = icmp slt i32 %mx, %bw_px
  br i1 %mx_d, label %mx_body, label %my_next
mx_body:
  %my64 = zext i32 %my to i64
  %mx64 = zext i32 %mx to i64
  %do_m0 = mul i64 %my64, %st64
  %do_m = add i64 %do_m0, %mx64
  %pm = getelementptr inbounds i8, ptr %dst, i64 %do_m
  %pv8 = load i8, ptr %pm, align 1
  %pv = zext i8 %pv8 to i32
  %ap = mul i32 %alpha, %pv
  %apb = add i32 %ap, %beta
  %sh8 = ashr i32 %apb, 8
  %c0 = call i32 @llvm.smax.i32(i32 %sh8, i32 0)
  %c1 = call i32 @llvm.smin.i32(i32 %c0, i32 255)
  %c8 = trunc i32 %c1 to i8
  store i8 %c8, ptr %pm, align 1
  %mx_n = add nuw nsw i32 %mx, 1
  br label %mx_lp
my_next:
  %my_n = add nuw nsw i32 %my, 1
  br label %my_lp
exit:
  ret void
}

define internal void @avm_v15_get_warpmv_2d(ptr %mat6, i32 %bx4, i32 %by4, i32 %bw4, i32 %bh4,
                                            i32 %iw4, i32 %ih4, i32 %mv_prec, ptr %out_r, ptr %out_c) {
entry:
  %bx4_4 = shl i32 %bx4, 2
  %bw4_2 = shl i32 %bw4, 1
  %x0 = add i32 %bx4_4, %bw4_2
  %x = sub i32 %x0, 1
  %by4_4 = shl i32 %by4, 2
  %bh4_2 = shl i32 %bh4, 1
  %y0 = add i32 %by4_4, %bh4_2
  %y = sub i32 %y0, 1
  %x64 = sext i32 %x to i64
  %y64 = sext i32 %y to i64
  %p0 = getelementptr inbounds i32, ptr %mat6, i64 0
  %p1 = getelementptr inbounds i32, ptr %mat6, i64 1
  %p2 = getelementptr inbounds i32, ptr %mat6, i64 2
  %p3 = getelementptr inbounds i32, ptr %mat6, i64 3
  %p4 = getelementptr inbounds i32, ptr %mat6, i64 4
  %p5 = getelementptr inbounds i32, ptr %mat6, i64 5
  %m0 = load i32, ptr %p0, align 4
  %m1 = load i32, ptr %p1, align 4
  %m2 = load i32, ptr %p2, align 4
  %m3 = load i32, ptr %p3, align 4
  %m4 = load i32, ptr %p4, align 4
  %m5 = load i32, ptr %p5, align 4
  %dm2 = sub i32 %m2, 65536
  %dm5 = sub i32 %m5, 65536
  %m0_64 = sext i32 %m0 to i64
  %m1_64 = sext i32 %m1 to i64
  %dm2_64 = sext i32 %dm2 to i64
  %m3_64 = sext i32 %m3 to i64
  %m4_64 = sext i32 %m4 to i64
  %dm5_64 = sext i32 %dm5 to i64
  %tx0 = mul i64 %dm2_64, %x64
  %tx1 = mul i64 %m3_64, %y64
  %tx2 = add i64 %tx0, %tx1
  %xc = add i64 %tx2, %m0_64
  %ty0 = mul i64 %dm5_64, %y64
  %ty1 = mul i64 %m4_64, %x64
  %ty2 = add i64 %ty0, %ty1
  %yc = add i64 %ty2, %m1_64
  %ne_b = icmp slt i32 %mv_prec, 6
  %not_epel = zext i1 %ne_b to i32
  %shift = add i32 13, %not_epel
  %sh_m1 = sub i32 %shift, 1
  %rnd = shl i32 1, %sh_m1
  %rnd64 = zext i32 %rnd to i64
  %sh64 = zext i32 %shift to i64
  %ne64 = zext i32 %not_epel to i64
  %maxv = sub i32 65535, %not_epel
  %nmaxv = sub i32 0, %maxv
  %axc = call i64 @llvm.abs.i64(i64 %xc, i1 false)
  %axcr = add i64 %axc, %rnd64
  %axcs = lshr i64 %axcr, %sh64
  %axce = shl i64 %axcs, %ne64
  %axc32 = trunc i64 %axce to i32
  %xc_neg = icmp slt i64 %xc, 0
  %axc_n = sub i32 0, %axc32
  %rx0 = select i1 %xc_neg, i32 %axc_n, i32 %axc32
  %rx1 = call i32 @llvm.smax.i32(i32 %rx0, i32 %nmaxv)
  %rx2 = call i32 @llvm.smin.i32(i32 %rx1, i32 %maxv)
  %ayc = call i64 @llvm.abs.i64(i64 %yc, i1 false)
  %aycr = add i64 %ayc, %rnd64
  %aycs = lshr i64 %aycr, %sh64
  %ayce = shl i64 %aycs, %ne64
  %ayc32 = trunc i64 %ayce to i32
  %yc_neg = icmp slt i64 %yc, 0
  %ayc_n = sub i32 0, %ayc32
  %ry0 = select i1 %yc_neg, i32 %ayc_n, i32 %ayc32
  %ry1 = call i32 @llvm.smax.i32(i32 %ry0, i32 %nmaxv)
  %ry2 = call i32 @llvm.smin.i32(i32 %ry1, i32 %maxv)
  %bxbw = add i32 %bx4, %bw4
  %bxbw4 = add i32 %bxbw, 4
  %minx = mul i32 %bxbw4, -32
  %iwbx = sub i32 %iw4, %bx4
  %iwbx4 = add i32 %iwbx, 4
  %maxx = mul i32 %iwbx4, 32
  %rx3 = call i32 @llvm.smax.i32(i32 %rx2, i32 %minx)
  %rx4 = call i32 @llvm.smin.i32(i32 %rx3, i32 %maxx)
  %bybh = add i32 %by4, %bh4
  %bybh4 = add i32 %bybh, 4
  %miny = mul i32 %bybh4, -32
  %ihby = sub i32 %ih4, %by4
  %ihby4 = add i32 %ihby, 4
  %maxy = mul i32 %ihby4, 32
  %ry3 = call i32 @llvm.smax.i32(i32 %ry2, i32 %miny)
  %ry4 = call i32 @llvm.smin.i32(i32 %ry3, i32 %maxy)
  store i32 %ry4, ptr %out_r, align 4
  store i32 %rx4, ptr %out_c, align 4
  ret void
}

define internal void @avm_get_warpmv_proj(ptr %mat6, i32 %x, i32 %y, i32 %minx, i32 %maxx, i32 %miny, i32 %maxy, ptr %out_r, ptr %out_c) {
entry:
  %p0 = getelementptr inbounds i32, ptr %mat6, i64 0
  %p1 = getelementptr inbounds i32, ptr %mat6, i64 1
  %p2 = getelementptr inbounds i32, ptr %mat6, i64 2
  %p3 = getelementptr inbounds i32, ptr %mat6, i64 3
  %p4 = getelementptr inbounds i32, ptr %mat6, i64 4
  %p5 = getelementptr inbounds i32, ptr %mat6, i64 5
  %m0 = load i32, ptr %p0, align 4
  %m1 = load i32, ptr %p1, align 4
  %m2 = load i32, ptr %p2, align 4
  %m3 = load i32, ptr %p3, align 4
  %m4 = load i32, ptr %p4, align 4
  %m5 = load i32, ptr %p5, align 4
  %dm2 = sub i32 %m2, 65536
  %dm5 = sub i32 %m5, 65536
  %tx0 = mul i32 %dm2, %x
  %tx1 = mul i32 %m3, %y
  %tx2 = add i32 %tx0, %tx1
  %xc  = add i32 %tx2, %m0
  %ty0 = mul i32 %dm5, %y
  %ty1 = mul i32 %m4, %x
  %ty2 = add i32 %ty0, %ty1
  %yc  = add i32 %ty2, %m1
  %yc_lt0 = icmp slt i32 %yc, 0
  %yc_b = zext i1 %yc_lt0 to i32
  %yc_p = add i32 %yc, 4096
  %yc_r = sub i32 %yc_p, %yc_b
  %yc_s = ashr i32 %yc_r, 13
  %ry0  = call i32 @llvm.smax.i32(i32 %yc_s, i32 -65535)
  %ry1  = call i32 @llvm.smin.i32(i32 %ry0, i32 65535)
  %ry2  = call i32 @llvm.smax.i32(i32 %ry1, i32 %miny)
  %ry3  = call i32 @llvm.smin.i32(i32 %ry2, i32 %maxy)
  %xc_lt0 = icmp slt i32 %xc, 0
  %xc_b = zext i1 %xc_lt0 to i32
  %xc_p = add i32 %xc, 4096
  %xc_r = sub i32 %xc_p, %xc_b
  %xc_s = ashr i32 %xc_r, 13
  %rx0  = call i32 @llvm.smax.i32(i32 %xc_s, i32 -65535)
  %rx1  = call i32 @llvm.smin.i32(i32 %rx0, i32 65535)
  %rx2  = call i32 @llvm.smax.i32(i32 %rx1, i32 %minx)
  %rx3  = call i32 @llvm.smin.i32(i32 %rx2, i32 %maxx)
  store i32 %ry3, ptr %out_r, align 4
  store i32 %rx3, ptr %out_c, align 4
  ret void
}

define internal i32 @avm_model_from_corners(ptr %mat6, i32 %tl_r, i32 %tl_c, i32 %tr_r, i32 %tr_c, i32 %bl_r, i32 %bl_c,
                                            i32 %xpos, i32 %ypos, i32 %bw4, i32 %bh4) {
entry:
  %e0 = icmp eq i32 %tr_r, %tl_r
  %e1 = icmp eq i32 %tr_c, %tl_c
  %e2 = icmp eq i32 %bl_r, %tl_r
  %e3 = icmp eq i32 %bl_c, %tl_c
  %e01 = and i1 %e0, %e1
  %e23 = and i1 %e2, %e3
  %all_eq = and i1 %e01, %e23
  br i1 %all_eq, label %ret0, label %chk_x
chk_x:
  %bw32 = mul i32 %bw4, 32
  %trc_p = add i32 %tr_c, %bw32
  %mx0 = call i32 @llvm.smin.i32(i32 %tl_c, i32 %bl_c)
  %mx1 = call i32 @llvm.smin.i32(i32 %mx0, i32 %trc_p)
  %nx8 = mul i32 %xpos, -8
  %bx_bad = icmp slt i32 %mx1, %nx8
  br i1 %bx_bad, label %ret0, label %chk_y
chk_y:
  %bh32 = mul i32 %bh4, 32
  %blr_p = add i32 %bl_r, %bh32
  %my0 = call i32 @llvm.smin.i32(i32 %tl_r, i32 %tr_r)
  %my1 = call i32 @llvm.smin.i32(i32 %my0, i32 %blr_p)
  %ny8 = mul i32 %ypos, -8
  %by_bad = icmp slt i32 %my1, %ny8
  br i1 %by_bad, label %ret0, label %calc
calc:
  %lz_w = call i32 @llvm.ctlz.i32(i32 %bw4, i1 true)
  %lz_h = call i32 @llvm.ctlz.i32(i32 %bh4, i1 true)
  %bw_sh = sub i32 31, %lz_w
  %bh_sh = sub i32 31, %lz_h
  %bw_sh64 = zext i32 %bw_sh to i64
  %bh_sh64 = zext i32 %bh_sh to i64
  %d_tr_c = sub i32 %tr_c, %tl_c
  %d_tr_r = sub i32 %tr_r, %tl_r
  %d_bl_c = sub i32 %bl_c, %tl_c
  %d_bl_r = sub i32 %bl_r, %tl_r
  %d_tr_c64 = sext i32 %d_tr_c to i64
  %d_tr_r64 = sext i32 %d_tr_r to i64
  %d_bl_c64 = sext i32 %d_bl_c to i64
  %d_bl_r64 = sext i32 %d_bl_r to i64
  %m2_s0 = shl i64 %d_tr_c64, 11
  %m4_s0 = shl i64 %d_tr_r64, 11
  %m3_s0 = shl i64 %d_bl_c64, 11
  %m5_s0 = shl i64 %d_bl_r64, 11
  %m2_s1 = ashr i64 %m2_s0, %bw_sh64
  %m4_s1 = ashr i64 %m4_s0, %bw_sh64
  %m3_s1 = ashr i64 %m3_s0, %bh_sh64
  %m5_s1 = ashr i64 %m5_s0, %bh_sh64
  %m2_s2 = call i64 @llvm.smax.i64(i64 %m2_s1, i64 -2147483648)
  %m2_s3 = call i64 @llvm.smin.i64(i64 %m2_s2, i64 2147483647)
  %m4_s2 = call i64 @llvm.smax.i64(i64 %m4_s1, i64 -2147483648)
  %m4_s3 = call i64 @llvm.smin.i64(i64 %m4_s2, i64 2147483647)
  %m3_s2 = call i64 @llvm.smax.i64(i64 %m3_s1, i64 -2147483648)
  %m3_s3 = call i64 @llvm.smin.i64(i64 %m3_s2, i64 2147483647)
  %m5_s2 = call i64 @llvm.smax.i64(i64 %m5_s1, i64 -2147483648)
  %m5_s3 = call i64 @llvm.smin.i64(i64 %m5_s2, i64 2147483647)
  %m2_raw = trunc i64 %m2_s3 to i32
  %m4_raw = trunc i64 %m4_s3 to i32
  %m3_raw = trunc i64 %m3_s3 to i32
  %m5_raw = trunc i64 %m5_s3 to i32
  %xp64 = sext i32 %xpos to i64
  %yp64 = sext i32 %ypos to i64
  %tlc64 = sext i32 %tl_c to i64
  %tlr64 = sext i32 %tl_r to i64
  %m0_a = shl i64 %tlc64, 13
  %m0_b = mul i64 %xp64, %m2_s3
  %m0_c = mul i64 %yp64, %m3_s3
  %m0_d = sub i64 %m0_a, %m0_b
  %m0_e = sub i64 %m0_d, %m0_c
  %m0_f = call i64 @llvm.smax.i64(i64 %m0_e, i64 -134217728)
  %m0_g = call i64 @llvm.smin.i64(i64 %m0_f, i64 134217664)
  %m0   = trunc i64 %m0_g to i32
  %m1_a = shl i64 %tlr64, 13
  %m1_b = mul i64 %xp64, %m4_s3
  %m1_c = mul i64 %yp64, %m5_s3
  %m1_d = sub i64 %m1_a, %m1_b
  %m1_e = sub i64 %m1_d, %m1_c
  %m1_f = call i64 @llvm.smax.i64(i64 %m1_e, i64 -134217728)
  %m1_g = call i64 @llvm.smin.i64(i64 %m1_f, i64 134217664)
  %m1   = trunc i64 %m1_g to i32
  %m2_c0 = call i32 @llvm.smax.i32(i32 %m2_raw, i32 -32704)
  %m2_c1 = call i32 @llvm.smin.i32(i32 %m2_c0, i32 32704)
  %m2_n  = icmp slt i32 %m2_c1, 0
  %m2_nb = zext i1 %m2_n to i32
  %m2_r0 = add i32 %m2_c1, 32
  %m2_r1 = sub i32 %m2_r0, %m2_nb
  %m2_r2 = and i32 %m2_r1, -64
  %m2    = add i32 %m2_r2, 65536
  %m3_c0 = call i32 @llvm.smax.i32(i32 %m3_raw, i32 -32704)
  %m3_c1 = call i32 @llvm.smin.i32(i32 %m3_c0, i32 32704)
  %m3_n  = icmp slt i32 %m3_c1, 0
  %m3_nb = zext i1 %m3_n to i32
  %m3_r0 = add i32 %m3_c1, 32
  %m3_r1 = sub i32 %m3_r0, %m3_nb
  %m3    = and i32 %m3_r1, -64
  %m4_c0 = call i32 @llvm.smax.i32(i32 %m4_raw, i32 -32704)
  %m4_c1 = call i32 @llvm.smin.i32(i32 %m4_c0, i32 32704)
  %m4_n  = icmp slt i32 %m4_c1, 0
  %m4_nb = zext i1 %m4_n to i32
  %m4_r0 = add i32 %m4_c1, 32
  %m4_r1 = sub i32 %m4_r0, %m4_nb
  %m4    = and i32 %m4_r1, -64
  %m5_c0 = call i32 @llvm.smax.i32(i32 %m5_raw, i32 -32704)
  %m5_c1 = call i32 @llvm.smin.i32(i32 %m5_c0, i32 32704)
  %m5_n  = icmp slt i32 %m5_c1, 0
  %m5_nb = zext i1 %m5_n to i32
  %m5_r0 = add i32 %m5_c1, 32
  %m5_r1 = sub i32 %m5_r0, %m5_nb
  %m5_r2 = and i32 %m5_r1, -64
  %m5    = add i32 %m5_r2, 65536
  %p0 = getelementptr inbounds i32, ptr %mat6, i64 0
  %p1 = getelementptr inbounds i32, ptr %mat6, i64 1
  %p2 = getelementptr inbounds i32, ptr %mat6, i64 2
  %p3 = getelementptr inbounds i32, ptr %mat6, i64 3
  %p4 = getelementptr inbounds i32, ptr %mat6, i64 4
  %p5 = getelementptr inbounds i32, ptr %mat6, i64 5
  store i32 %m0, ptr %p0, align 4
  store i32 %m1, ptr %p1, align 4
  store i32 %m2, ptr %p2, align 4
  store i32 %m3, ptr %p3, align 4
  store i32 %m4, ptr %p4, align 4
  store i32 %m5, ptr %p5, align 4
  ret i32 1
ret0:
  ret i32 0
}

define internal i1 @avm_get_corner_mv(ptr %ictx, i32 %ny, i32 %nx, i32 %by4, i32 %sbsz, i32 %ref,
                                      i32 %px, i32 %py, i32 %minx, i32 %maxx, i32 %miny, i32 %maxy,
                                      ptr %out_r, ptr %out_c) {
entry:
  %pm = call ptr @avm_mi_ptr(ptr %ictx, i32 %ny, i32 %nx)
  %fl = load i32, ptr %pm, align 4
  %is_i = and i32 %fl, 1
  %is_ib = icmp ne i32 %is_i, 0
  br i1 %is_ib, label %chk_slot, label %ret_f
chk_slot:
  %sbmsk = sub i32 %sbsz, 1
  %by_m = and i32 %by4, %sbmsk
  %is_sbb = icmp eq i32 %by_m, 0
  %ym1 = sub i32 %by4, 1
  %ny_eq = icmp eq i32 %ny, %ym1
  %use_ra = and i1 %is_sbb, %ny_eq
  br i1 %use_ra, label %ld_ra, label %ld_r
ld_ra:
  %nx_sh1 = ashr i32 %nx, 1
  %nx_sh64 = zext i32 %nx_sh1 to i64
  %p_sbidx_ra = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx_ra = load i32, ptr %p_sbidx_ra, align 4
  %sb_sh_ra = add i32 4, %sbidx_ra
  %ny_par0 = lshr i32 %ny, %sb_sh_ra
  %ny_par = and i32 %ny_par0, 1
  %ny_par64 = zext i32 %ny_par to i64
  %p_wra = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144, i64 %ny_par64, i64 %nx_sh64
  %sl_ra = load i8, ptr %p_wra, align 1
  br label %got_sl
ld_r:
  %nym63 = and i32 %ny, 63
  %nxm127 = and i32 %nx, 127
  %ro = shl i32 %nym63, 7
  %ridx = add i32 %ro, %nxm127
  %ridx64 = zext i32 %ridx to i64
  %p_wr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 139, i64 %ridx64
  %sl_r = load i8, ptr %p_wr, align 1
  br label %got_sl
got_sl:
  %sl8 = phi i8 [ %sl_ra, %ld_ra ], [ %sl_r, %ld_r ]
  %slot = zext i8 %sl8 to i32
  %r0_0 = lshr i32 %fl, 2
  %r0 = and i32 %r0_0, 7
  %r0_eq = icmp eq i32 %r0, %ref
  br i1 %r0_eq, label %match0, label %chk_r1
match0:
  %has_w = icmp ne i32 %slot, 0
  br i1 %has_w, label %proj_w, label %unpk_w0
proj_w:
  %sm1 = sub i32 %slot, 1
  %soff = mul i32 %sm1, 24
  %soff64 = zext i32 %soff to i64
  %p_wp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 138, i64 %soff64
  call void @avm_get_warpmv_proj(ptr %p_wp, i32 %px, i32 %py, i32 %minx, i32 %maxx, i32 %miny, i32 %maxy, ptr %out_r, ptr %out_c)
  ret i1 true
unpk_w0:
  %pw1 = getelementptr inbounds i32, ptr %pm, i64 1
  %w1 = load i32, ptr %pw1, align 4
  %r16 = trunc i32 %w1 to i16
  %mv_r = sext i16 %r16 to i32
  %mv_c = ashr i32 %w1, 16
  store i32 %mv_r, ptr %out_r, align 4
  store i32 %mv_c, ptr %out_c, align 4
  ret i1 true
chk_r1:
  %no_w = icmp eq i32 %slot, 0
  %cp_b = and i32 %fl, 1024
  %is_cp = icmp ne i32 %cp_b, 0
  %try_r1 = and i1 %no_w, %is_cp
  br i1 %try_r1, label %chk_r1_eq, label %ret_f
chk_r1_eq:
  %ref1 = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %ny, i32 %nx)
  %r1_eq = icmp eq i32 %ref1, %ref
  br i1 %r1_eq, label %unpk_w1, label %ret_f
unpk_w1:
  %pmv1 = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %ny, i32 %nx)
  %w1c = load i32, ptr %pmv1, align 4
  %r16c = trunc i32 %w1c to i16
  %mv1_r = sext i16 %r16c to i32
  %mv1_c = ashr i32 %w1c, 16
  store i32 %mv1_r, ptr %out_r, align 4
  store i32 %mv1_c, ptr %out_c, align 4
  ret i1 true
ret_f:
  ret i1 false
}

define internal i32 @avm_add_warp_nb(ptr %ictx, i32 %ny, i32 %nx, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt) {
entry:
  %ge4 = icmp sge i32 %cnt, 4
  br i1 %ge4, label %ret_same, label %chk_slot
chk_slot:
  %sbmsk = sub i32 %sbsz, 1
  %by_m = and i32 %by4, %sbmsk
  %is_sbb = icmp eq i32 %by_m, 0
  %ym1 = sub i32 %by4, 1
  %ny_eq_ym1 = icmp eq i32 %ny, %ym1
  %use_ra = and i1 %is_sbb, %ny_eq_ym1
  br i1 %use_ra, label %ld_ra, label %ld_r
ld_ra:
  %nx_sh1 = ashr i32 %nx, 1
  %nx_sh64 = zext i32 %nx_sh1 to i64
  %p_sbidx_ra = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx_ra = load i32, ptr %p_sbidx_ra, align 4
  %sb_sh_ra = add i32 4, %sbidx_ra
  %ny_par0 = lshr i32 %ny, %sb_sh_ra
  %ny_par = and i32 %ny_par0, 1
  %ny_par64 = zext i32 %ny_par to i64
  %p_wra = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144, i64 %ny_par64, i64 %nx_sh64
  %sl_ra = load i8, ptr %p_wra, align 1
  br label %got_sl
ld_r:
  %nym63 = and i32 %ny, 63
  %nxm127 = and i32 %nx, 127
  %ro = shl i32 %nym63, 7
  %ridx = add i32 %ro, %nxm127
  %ridx64 = zext i32 %ridx to i64
  %p_wr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 139, i64 %ridx64
  %sl_r = load i8, ptr %p_wr, align 1
  br label %got_sl
got_sl:
  %sl8 = phi i8 [ %sl_ra, %ld_ra ], [ %sl_r, %ld_r ]
  %slot = zext i8 %sl8 to i32
  %sl_z = icmp eq i32 %slot, 0
  br i1 %sl_z, label %ret_same, label %chk_ref
chk_ref:
  %pm = call ptr @avm_mi_ptr(ptr %ictx, i32 %ny, i32 %nx)
  %fl = load i32, ptr %pm, align 4
  %is_i = and i32 %fl, 1
  %is_ib = icmp ne i32 %is_i, 0
  %r0_0 = lshr i32 %fl, 2
  %r0 = and i32 %r0_0, 7
  %r_eq = icmp eq i32 %r0, %ref
  %ok = and i1 %is_ib, %r_eq
  br i1 %ok, label %do_copy, label %ret_same
do_copy:
  %sm1 = sub i32 %slot, 1
  %soff = mul i32 %sm1, 24
  %soff64 = zext i32 %soff to i64
  %p_wp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 138, i64 %soff64
  %doff = mul i32 %cnt, 6
  %doff64 = zext i32 %doff to i64
  %p_dst = getelementptr inbounds i32, ptr %warp_out, i64 %doff64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p_dst, ptr align 4 %p_wp, i64 24, i1 false)
  %cnt_n = add i32 %cnt, 1
  ret i32 %cnt_n
ret_same:
  ret i32 %cnt
}

define internal i32 @avm_setup_warp_list(ptr %ictx, i32 %by4, i32 %bx4, i32 %bw4, i32 %bh4,
                                          i32 %ref, i32 %r0_b, i32 %c0_b, ptr %warp_out) {
entry:
  %bl_r = alloca i32, align 4
  %bl_c = alloca i32, align 4
  %tl_r = alloca i32, align 4
  %tl_c = alloca i32, align 4
  %tr_r = alloca i32, align 4
  %tr_c = alloca i32, align 4
  %p_fw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_fh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fw = load i32, ptr %p_fw, align 4
  %fh = load i32, ptr %p_fh, align 4
  %fwp7 = add i32 %fw, 7
  %fhp7 = add i32 %fh, 7
  %iw8 = lshr i32 %fwp7, 3
  %ih8 = lshr i32 %fhp7, 3
  %iw4 = shl i32 %iw8, 1
  %ih4 = shl i32 %ih8, 1
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_sb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx = load i32, ptr %p_sb, align 4
  %sbsz = shl i32 16, %sbidx
  %sbmsk = sub i32 %sbsz, 1
  %r_mod = and i32 %by4, %sbmsk
  %is_sbb = icmp eq i32 %r_mod, 0
  %has_a = icmp sgt i32 %by4, %r0_b
  %has_l = icmp sgt i32 %bx4, %c0_b
  %rm1 = sub i32 %by4, 1
  %cm1 = sub i32 %bx4, 1
  %bhm1 = sub i32 %bh4, 1
  %bm1 = sub i32 %bw4, 1
  %r_bot = add i32 %by4, %bhm1
  %c_rgt = add i32 %bx4, %bm1
  %r_bl = add i32 %by4, %bh4
  %c_tr = add i32 %bx4, %bw4
  %acol = and i32 %bx4, -2
  %bw_le2 = icmp sle i32 %bw4, 2
  %bm2 = sub i32 %bw4, 2
  %sbb_r0_gt2 = add i32 %acol, %bm2
  %sbb_r0 = select i1 %bw_le2, i32 %acol, i32 %sbb_r0_gt2
  %r0_col = select i1 %is_sbb, i32 %sbb_r0, i32 %c_rgt
  %r1_col = select i1 %is_sbb, i32 %acol, i32 %bx4
  %gt1 = icmp sgt i32 %bw4, 1
  %gt2 = icmp sgt i32 %bw4, 2
  %r1_ok0 = select i1 %is_sbb, i1 %gt2, i1 %gt1
  %r1_ok = and i1 %has_a, %r1_ok0
  %sbb_r2_le2 = add i32 %acol, 2
  %sbb_r2_gt2 = add i32 %acol, %bw4
  %sbb_r2 = select i1 %bw_le2, i32 %sbb_r2_le2, i32 %sbb_r2_gt2
  %r2_col = select i1 %is_sbb, i32 %sbb_r2, i32 %c_tr
  %sbb_r3 = sub i32 %acol, 2
  %r3_col = select i1 %is_sbb, i32 %sbb_r3, i32 %cm1
  %rmt_c_ok = icmp slt i32 %r0_col, %mic
  %rmt_ok = and i1 %has_a, %rmt_c_ok
  %tr_le16 = icmp sle i32 %bw4, 16
  %tr_c_ok = icmp slt i32 %r2_col, %mic
  %tr_0 = and i1 %has_a, %tr_le16
  %tr_1 = and i1 %tr_0, %tr_c_ok
  %tl_c_ok = icmp sge i32 %r3_col, %c0_b
  %tl_ok = and i1 %has_a, %tl_c_ok
  %bxbw = add i32 %bx4, %bw4
  %bxbw4 = add i32 %bxbw, 4
  %minx = mul i32 %bxbw4, -32
  %iwbx = sub i32 %iw4, %bx4
  %iwbx4 = add i32 %iwbx, 4
  %maxx = mul i32 %iwbx4, 32
  %bybh = add i32 %by4, %bh4
  %bybh4 = add i32 %bybh, 4
  %miny = mul i32 %bybh4, -32
  %ihby = sub i32 %ih4, %by4
  %ihby4 = add i32 %ihby, 4
  %maxy = mul i32 %ihby4, 32
  %px_l = shl i32 %bx4, 2
  %py_t = shl i32 %by4, 2
  %px_r = shl i32 %bxbw, 2
  %py_b = shl i32 %bybh, 2
  %bml_in_r = icmp slt i32 %r_bot, %mir
  %bml_in_h = icmp sle i32 %bybh, %ih4
  %bml_0 = and i1 %has_l, %bml_in_r
  %bml_ok = and i1 %bml_0, %bml_in_h
  br i1 %bml_ok, label %mfc_bml, label %do_bml_chk
mfc_bml:
  %got_bl = call i1 @avm_get_corner_mv(ptr %ictx, i32 %r_bot, i32 %cm1, i32 %by4, i32 %sbsz, i32 %ref, i32 %px_l, i32 %py_b, i32 %minx, i32 %maxx, i32 %miny, i32 %maxy, ptr %bl_r, ptr %bl_c)
  br i1 %got_bl, label %mfc_p0_chk, label %do_bml_chk
mfc_p0_chk:
  %rmt_w_ok = icmp sle i32 %bxbw, %iw4
  %rmt_w_or_sb = or i1 %is_sbb, %rmt_w_ok
  %p0_ok0 = and i1 %tl_ok, %rmt_ok
  %p0_ok = and i1 %p0_ok0, %rmt_w_or_sb
  br i1 %p0_ok, label %mfc_p0_tl, label %mfc_p1_chk
mfc_p0_tl:
  %got_tl0 = call i1 @avm_get_corner_mv(ptr %ictx, i32 %rm1, i32 %r3_col, i32 %by4, i32 %sbsz, i32 %ref, i32 %px_l, i32 %py_t, i32 %minx, i32 %maxx, i32 %miny, i32 %maxy, ptr %tl_r, ptr %tl_c)
  br i1 %got_tl0, label %mfc_p0_tr, label %mfc_p1_chk
mfc_p0_tr:
  %got_tr0 = call i1 @avm_get_corner_mv(ptr %ictx, i32 %rm1, i32 %r0_col, i32 %by4, i32 %sbsz, i32 %ref, i32 %px_r, i32 %py_t, i32 %minx, i32 %maxx, i32 %miny, i32 %maxy, ptr %tr_r, ptr %tr_c)
  br i1 %got_tr0, label %mfc_p0_run, label %mfc_p1_chk
mfc_p0_run:
  %p0_tlr = load i32, ptr %tl_r, align 4
  %p0_tlc = load i32, ptr %tl_c, align 4
  %p0_trr = load i32, ptr %tr_r, align 4
  %p0_trc = load i32, ptr %tr_c, align 4
  %p0_blr = load i32, ptr %bl_r, align 4
  %p0_blc = load i32, ptr %bl_c, align 4
  %c_mfc0 = call i32 @avm_model_from_corners(ptr %warp_out, i32 %p0_tlr, i32 %p0_tlc, i32 %p0_trr, i32 %p0_trc, i32 %p0_blr, i32 %p0_blc, i32 %px_l, i32 %py_t, i32 %bw4, i32 %bh4)
  %p0_nz = icmp ne i32 %c_mfc0, 0
  br i1 %p0_nz, label %do_bml_chk, label %mfc_p1_chk
mfc_p1_chk:
  %p1_ok = and i1 %r1_ok, %tr_1
  br i1 %p1_ok, label %mfc_p1_sbb, label %do_bml_chk
mfc_p1_sbb:
  br i1 %is_sbb, label %mfc_p1_lmt, label %mfc_p1_insb
mfc_p1_insb:
  %c_mod_p1 = and i32 %bx4, %sbmsk
  %tr_mc_p1 = add i32 %c_mod_p1, %bw4
  %tr_insb_p1 = icmp slt i32 %tr_mc_p1, %sbsz
  br i1 %tr_insb_p1, label %mfc_p1_cd, label %do_bml_chk
mfc_p1_cd:
  %p_trm_p1 = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %c_tr)
  %trw0_p1 = load i32, ptr %p_trm_p1, align 4
  %trpad_p1 = lshr i32 %trw0_p1, 16
  %trcd_p1 = icmp ne i32 %trpad_p1, 0
  br i1 %trcd_p1, label %mfc_p1_lmt, label %do_bml_chk
mfc_p1_lmt:
  %got_tl1 = call i1 @avm_get_corner_mv(ptr %ictx, i32 %rm1, i32 %r1_col, i32 %by4, i32 %sbsz, i32 %ref, i32 %px_l, i32 %py_t, i32 %minx, i32 %maxx, i32 %miny, i32 %maxy, ptr %tl_r, ptr %tl_c)
  br i1 %got_tl1, label %mfc_p1_tr, label %do_bml_chk
mfc_p1_tr:
  %got_tr1 = call i1 @avm_get_corner_mv(ptr %ictx, i32 %rm1, i32 %r2_col, i32 %by4, i32 %sbsz, i32 %ref, i32 %px_r, i32 %py_t, i32 %minx, i32 %maxx, i32 %miny, i32 %maxy, ptr %tr_r, ptr %tr_c)
  br i1 %got_tr1, label %mfc_p1_run, label %do_bml_chk
mfc_p1_run:
  %p1_tlr = load i32, ptr %tl_r, align 4
  %p1_tlc = load i32, ptr %tl_c, align 4
  %p1_trr = load i32, ptr %tr_r, align 4
  %p1_trc = load i32, ptr %tr_c, align 4
  %p1_blr = load i32, ptr %bl_r, align 4
  %p1_blc = load i32, ptr %bl_c, align 4
  %c_mfc1 = call i32 @avm_model_from_corners(ptr %warp_out, i32 %p1_tlr, i32 %p1_tlc, i32 %p1_trr, i32 %p1_trc, i32 %p1_blr, i32 %p1_blc, i32 %px_l, i32 %py_t, i32 %bw4, i32 %bh4)
  br label %do_bml_chk
do_bml_chk:
  %cnt0 = phi i32 [ 0, %entry ], [ 0, %mfc_bml ], [ %c_mfc0, %mfc_p0_run ], [ 0, %mfc_p1_chk ], [ 0, %mfc_p1_insb ], [ 0, %mfc_p1_cd ], [ 0, %mfc_p1_lmt ], [ 0, %mfc_p1_tr ], [ %c_mfc1, %mfc_p1_run ]
  ; 1. bml
  br i1 %bml_ok, label %do_bml, label %chk_rmt
do_bml:
  %c1 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %r_bot, i32 %cm1, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt0)
  br label %chk_rmt
chk_rmt:
  %cnt1 = phi i32 [ %cnt0, %do_bml_chk ], [ %c1, %do_bml ]
  br i1 %rmt_ok, label %do_rmt, label %chk_tml
do_rmt:
  %c2 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %rm1, i32 %r0_col, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt1)
  br label %chk_tml
chk_tml:
  %cnt2 = phi i32 [ %cnt1, %chk_rmt ], [ %c2, %do_rmt ]
  %bh_gt1 = icmp sgt i32 %bh4, 1
  %tml_ok = and i1 %has_l, %bh_gt1
  br i1 %tml_ok, label %do_tml, label %chk_lmt
do_tml:
  %c3 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %by4, i32 %cm1, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt2)
  br label %chk_lmt
chk_lmt:
  %cnt3 = phi i32 [ %cnt2, %chk_tml ], [ %c3, %do_tml ]
  br i1 %r1_ok, label %do_lmt, label %chk_bl
do_lmt:
  %c4 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %rm1, i32 %r1_col, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt3)
  br label %chk_bl
chk_bl:
  %cnt4 = phi i32 [ %cnt3, %chk_lmt ], [ %c4, %do_lmt ]
  %bl_in_sb = and i32 %r_bl, %sbmsk
  %bl_sb_ok = icmp ne i32 %bl_in_sb, 0
  %bl_le16 = icmp sle i32 %bh4, 16
  %bl_in_r = icmp slt i32 %r_bl, %mir
  %bl_0 = and i1 %has_l, %bl_sb_ok
  %bl_1 = and i1 %bl_le16, %bl_in_r
  %bl_ok = and i1 %bl_0, %bl_1
  br i1 %bl_ok, label %do_bl, label %chk_tr
do_bl:
  %c5 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %r_bl, i32 %cm1, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt4)
  br label %chk_tr
chk_tr:
  %cnt5 = phi i32 [ %cnt4, %chk_bl ], [ %c5, %do_bl ]
  br i1 %tr_1, label %tr_chk2, label %chk_tl
tr_chk2:
  br i1 %is_sbb, label %do_tr, label %tr_chk_insb
tr_chk_insb:
  %c_mod = and i32 %bx4, %sbmsk
  %tr_mc = add i32 %c_mod, %bw4
  %tr_insb = icmp slt i32 %tr_mc, %sbsz
  br i1 %tr_insb, label %tr_chk_coded, label %chk_tl
tr_chk_coded:
  %p_trm = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %c_tr)
  %trw0 = load i32, ptr %p_trm, align 4
  %trpad = lshr i32 %trw0, 16
  %trcd = icmp ne i32 %trpad, 0
  br i1 %trcd, label %do_tr, label %chk_tl
do_tr:
  %c6 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %rm1, i32 %r2_col, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt5)
  br label %chk_tl
chk_tl:
  %cnt6 = phi i32 [ %cnt5, %chk_tr ], [ %cnt5, %tr_chk_insb ], [ %cnt5, %tr_chk_coded ], [ %c6, %do_tr ]
  br i1 %tl_ok, label %do_tl, label %chk_ext
do_tl:
  %c7 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %rm1, i32 %r3_col, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt6)
  br label %chk_ext
chk_ext:
  %cnt7 = phi i32 [ %cnt6, %chk_tl ], [ %c7, %do_tl ]
  %bw_eq1 = icmp eq i32 %bw4, 1
  %bw_eq1_i = zext i1 %bw_eq1 to i32
  %adj_b = and i32 %bx4, %bw_eq1_i
  %adj_v = sub i32 3, %adj_b
  %cm3 = sub i32 %bx4, %adj_v
  %cm3_ok = icmp sge i32 %cm3, %c0_b
  %ext_0 = and i1 %has_l, %cm3_ok
  br i1 %ext_0, label %ext_b_chk, label %fill_bank
ext_b_chk:
  %eb_in = icmp slt i32 %r_bot, %mir
  br i1 %eb_in, label %ext_b_bs, label %ext_t_chk
ext_b_bs:
  %p_eb = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm3)
  %p_ab = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm1)
  %web = load i32, ptr %p_eb, align 4
  %wab = load i32, ptr %p_ab, align 4
  %bseb0 = lshr i32 %web, 16
  %bsab0 = lshr i32 %wab, 16
  %bseb = and i32 %bseb0, 16191
  %bsab = and i32 %bsab0, 16191
  %bweb = and i32 %bseb, 63
  %lt3eb = icmp slt i32 %bweb, %adj_v
  %neqeb = icmp ne i32 %bseb, %bsab
  %do_eb = or i1 %lt3eb, %neqeb
  br i1 %do_eb, label %do_ext_b, label %ext_t_chk
do_ext_b:
  %c8 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %r_bot, i32 %cm3, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt7)
  br label %ext_t_chk
ext_t_chk:
  %cnt8 = phi i32 [ %cnt7, %ext_b_chk ], [ %cnt7, %ext_b_bs ], [ %c8, %do_ext_b ]
  br i1 %bh_gt1, label %ext_t_bs, label %fill_bank
ext_t_bs:
  %p_et = call ptr @avm_mi_ptr(ptr %ictx, i32 %by4, i32 %cm3)
  %p_at = call ptr @avm_mi_ptr(ptr %ictx, i32 %by4, i32 %cm1)
  %wet = load i32, ptr %p_et, align 4
  %wat = load i32, ptr %p_at, align 4
  %bset0 = lshr i32 %wet, 16
  %bsat0 = lshr i32 %wat, 16
  %bset = and i32 %bset0, 16191
  %bsat = and i32 %bsat0, 16191
  %bwet = and i32 %bset, 63
  %lt3et = icmp slt i32 %bwet, %adj_v
  %neqet = icmp ne i32 %bset, %bsat
  %do_et = or i1 %lt3et, %neqet
  br i1 %do_et, label %do_ext_t, label %fill_bank
do_ext_t:
  %c9 = call i32 @avm_add_warp_nb(ptr %ictx, i32 %by4, i32 %cm3, i32 %by4, i32 %sbsz, i32 %ref, ptr %warp_out, i32 %cnt8)
  br label %fill_bank
fill_bank:
  %cnt_sp = phi i32 [ %cnt7, %chk_ext ], [ %cnt8, %ext_t_chk ], [ %cnt8, %ext_t_bs ], [ %c9, %do_ext_t ]
  %need_bk = icmp slt i32 %cnt_sp, 4
  br i1 %need_bk, label %bk_init, label %done
bk_init:
  %wb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137
  %ref64 = zext i32 %ref to i64
  %p_sz0 = getelementptr inbounds i8, ptr %wb, i64 672
  %p_sz = getelementptr inbounds i8, ptr %p_sz0, i64 %ref64
  %p_idx0 = getelementptr inbounds i8, ptr %wb, i64 679
  %p_idx = getelementptr inbounds i8, ptr %p_idx0, i64 %ref64
  %sz8 = load i8, ptr %p_sz, align 1
  %idx8 = load i8, ptr %p_idx, align 1
  %sz = zext i8 %sz8 to i32
  %idx = zext i8 %idx8 to i32
  %st0 = add i32 %sz, %idx
  %start = sub i32 %st0, 1
  %r_base = mul i32 %ref, 96
  br label %bk_lp
bk_lp:
  %bn = phi i32 [ 0, %bk_init ], [ %bn_n, %bk_body ]
  %bcnt = phi i32 [ %cnt_sp, %bk_init ], [ %bcnt_n, %bk_body ]
  %b_ok0 = icmp slt i32 %bn, %sz
  %b_ok1 = icmp slt i32 %bcnt, 4
  %b_go = and i1 %b_ok0, %b_ok1
  br i1 %b_go, label %bk_body, label %chk_gmv
bk_body:
  %bs0 = sub i32 %start, %bn
  %bslot = and i32 %bs0, 3
  %boff = mul i32 %bslot, 24
  %boff_r = add i32 %r_base, %boff
  %boff64 = zext i32 %boff_r to i64
  %p_bm = getelementptr inbounds i8, ptr %wb, i64 %boff64
  %bdoff = mul i32 %bcnt, 6
  %bdoff64 = zext i32 %bdoff to i64
  %p_bdst = getelementptr inbounds i32, ptr %warp_out, i64 %bdoff64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p_bdst, ptr align 4 %p_bm, i64 24, i1 false)
  %bn_n = add nuw nsw i32 %bn, 1
  %bcnt_n = add nuw nsw i32 %bcnt, 1
  br label %bk_lp
chk_gmv:
  %need_gmv = icmp slt i32 %bcnt, 4
  br i1 %need_gmv, label %do_gmv, label %done
do_gmv:
  %gmo = mul i32 %ref, 6
  %gmo64 = zext i32 %gmo to i64
  %p_gm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %gmo64
  %gdoff = mul i32 %bcnt, 6
  %gdoff64 = zext i32 %gdoff to i64
  %p_gdst = getelementptr inbounds i32, ptr %warp_out, i64 %gdoff64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p_gdst, ptr align 4 %p_gm, i64 24, i1 false)
  %gcnt = add i32 %bcnt, 1
  br label %def_lp
def_lp:
  %dcnt = phi i32 [ %gcnt, %do_gmv ], [ %dcnt_n, %def_body ]
  %need_def = icmp slt i32 %dcnt, 4
  br i1 %need_def, label %def_body, label %done
def_body:
  %ddoff = mul i32 %dcnt, 6
  %ddoff64 = zext i32 %ddoff to i64
  %pd0 = getelementptr inbounds i32, ptr %warp_out, i64 %ddoff64
  %pd1 = getelementptr inbounds i32, ptr %pd0, i64 1
  %pd2 = getelementptr inbounds i32, ptr %pd0, i64 2
  %pd3 = getelementptr inbounds i32, ptr %pd0, i64 3
  %pd4 = getelementptr inbounds i32, ptr %pd0, i64 4
  %pd5 = getelementptr inbounds i32, ptr %pd0, i64 5
  store i32 0, ptr %pd0, align 4
  store i32 0, ptr %pd1, align 4
  store i32 65536, ptr %pd2, align 4
  store i32 0, ptr %pd3, align 4
  store i32 0, ptr %pd4, align 4
  store i32 65536, ptr %pd5, align 4
  %dcnt_n = add nuw nsw i32 %dcnt, 1
  br label %def_lp
done:
  %cnt_fin = phi i32 [ %cnt_sp, %fill_bank ], [ %bcnt, %chk_gmv ], [ %dcnt, %def_lp ]
  ret i32 %cnt_fin
}

define internal void @avm_mi_splat_warpmv1(ptr %ictx, i32 %bx, i32 %by, i32 %bw4, i32 %bh4, ptr %mat6) {
entry:
  %p0 = getelementptr inbounds i32, ptr %mat6, i64 0
  %p1 = getelementptr inbounds i32, ptr %mat6, i64 1
  %p2 = getelementptr inbounds i32, ptr %mat6, i64 2
  %p3 = getelementptr inbounds i32, ptr %mat6, i64 3
  %p4 = getelementptr inbounds i32, ptr %mat6, i64 4
  %p5 = getelementptr inbounds i32, ptr %mat6, i64 5
  %m0 = load i32, ptr %p0, align 4
  %m1 = load i32, ptr %p1, align 4
  %m2 = load i32, ptr %p2, align 4
  %m3 = load i32, ptr %p3, align 4
  %m4 = load i32, ptr %p4, align 4
  %m5 = load i32, ptr %p5, align 4
  %dm2 = sub i32 %m2, 65536
  %dm5 = sub i32 %m5, 65536
  %bx1 = add i32 %bx, 1
  %by1 = add i32 %by, 1
  %m0s = ashr i32 %m0, 2
  %m1s = ashr i32 %m1, 2
  %t0x = mul i32 %dm2, %bx1
  %t1x = mul i32 %m3, %by1
  %t2x = add i32 %t0x, %t1x
  %mvx0 = add i32 %t2x, %m0s
  %t0y = mul i32 %m4, %bx1
  %t1y = mul i32 %dm5, %by1
  %t2y = add i32 %t0y, %m1s
  %mvy0 = add i32 %t2y, %t1y
  %dx_x = shl i32 %dm2, 1
  %dy_x = shl i32 %m4, 1
  %dx_y = shl i32 %m3, 1
  %dy_y = shl i32 %dm5, 1
  call void @avm_mi_fill_mv1(ptr %ictx, i32 %by, i32 %bx, i32 %bw4, i32 %bh4, i32 0, i32 0)
  %p_mir_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir_w = load i32, ptr %p_mir_w, align 4
  %mic_w = load i32, ptr %p_mic_w, align 4
  br label %y_lp
y_lp:
  %y = phi i32 [ 0, %entry ], [ %y_n, %y_next ]
  %mvx = phi i32 [ %mvx0, %entry ], [ %mvx_n, %y_next ]
  %mvy = phi i32 [ %mvy0, %entry ], [ %mvy_n, %y_next ]
  %y_d = icmp sge i32 %y, %bh4
  br i1 %y_d, label %done, label %x_lp
x_lp:
  %x = phi i32 [ 0, %y_lp ], [ %x_n, %splat_done ]
  %mvxi = phi i32 [ %mvx, %y_lp ], [ %mvxi_n, %splat_done ]
  %mvyi = phi i32 [ %mvy, %y_lp ], [ %mvyi_n, %splat_done ]
  %x_d = icmp sge i32 %x, %bw4
  br i1 %x_d, label %y_next, label %x_body
x_body:
  %y_neg = icmp slt i32 %mvyi, 0
  %y_abs0 = sub i32 0, %mvyi
  %y_abs = select i1 %y_neg, i32 %y_abs0, i32 %mvyi
  %y_p = add i32 %y_abs, 1024
  %y_r = ashr i32 %y_p, 11
  %y_rn = sub i32 0, %y_r
  %y_s = select i1 %y_neg, i32 %y_rn, i32 %y_r
  %wy0 = call i32 @llvm.smax.i32(i32 %y_s, i32 -65535)
  %wy = call i32 @llvm.smin.i32(i32 %wy0, i32 65535)
  %x_neg = icmp slt i32 %mvxi, 0
  %x_abs0 = sub i32 0, %mvxi
  %x_abs = select i1 %x_neg, i32 %x_abs0, i32 %mvxi
  %x_p = add i32 %x_abs, 1024
  %x_r = ashr i32 %x_p, 11
  %x_rn = sub i32 0, %x_r
  %x_s = select i1 %x_neg, i32 %x_rn, i32 %x_r
  %wx0 = call i32 @llvm.smax.i32(i32 %x_s, i32 -65535)
  %wx = call i32 @llvm.smin.i32(i32 %wx0, i32 65535)
  %mr_a = add i32 %by, %y
  %mc_a = add i32 %bx, %x
  %wy16 = and i32 %wy, 65535
  %wx16 = shl i32 %wx, 16
  %w1_v = or i32 %wy16, %wx16
  br label %splat_r_lp
splat_r_lp:
  %sr_i = phi i32 [ 0, %x_body ], [ %sr_n, %splat_r_next ]
  %sr_d = icmp slt i32 %sr_i, 2
  br i1 %sr_d, label %splat_r_chk, label %splat_done
splat_r_chk:
  %sr_r = add i32 %mr_a, %sr_i
  %sr_ok = icmp slt i32 %sr_r, %mir_w
  br i1 %sr_ok, label %splat_c_lp, label %splat_r_next
splat_c_lp:
  %sc_i = phi i32 [ 0, %splat_r_chk ], [ %sc_n, %splat_c_next ]
  %sc_d = icmp slt i32 %sc_i, 2
  br i1 %sc_d, label %splat_c_chk, label %splat_r_next
splat_c_chk:
  %sc_c = add i32 %mc_a, %sc_i
  %sc_ok = icmp slt i32 %sc_c, %mic_w
  br i1 %sc_ok, label %splat_st, label %splat_c_next
splat_st:
  %pm_sp = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %sr_r, i32 %sc_c)
  store i32 %w1_v, ptr %pm_sp, align 4
  br label %splat_c_next
splat_c_next:
  %sc_n = add nuw nsw i32 %sc_i, 1
  br label %splat_c_lp
splat_r_next:
  %sr_n = add nuw nsw i32 %sr_i, 1
  br label %splat_r_lp
splat_done:
  %mvxi_n = add i32 %mvxi, %dx_x
  %mvyi_n = add i32 %mvyi, %dy_x
  %x_n = add nuw nsw i32 %x, 2
  br label %x_lp
y_next:
  %mvx_n = add i32 %mvx, %dx_y
  %mvy_n = add i32 %mvy, %dy_y
  %y_n = add nuw nsw i32 %y, 2
  br label %y_lp
done:
  ret void
}

; Normative AV2 dav2d_find_affine_int (dav2d/src/warpmv.c:75-181)
define internal i32 @avm_ms_ndiag(i64 %px, i32 %idet, i64 %rnd, i32 %sh) alwaysinline {
  %id64 = sext i32 %idet to i64
  %v1 = mul i64 %px, %id64
  %neg1 = icmp slt i64 %v1, 0
  %sub1 = zext i1 %neg1 to i64
  %v1a = add i64 %v1, %rnd
  %v1b = sub i64 %v1a, %sub1
  %sh64 = zext i32 %sh to i64
  %v2_64 = ashr i64 %v1b, %sh64
  %v2 = trunc i64 %v2_64 to i32
  %neg2 = icmp slt i32 %v2, 0
  %sub2 = zext i1 %neg2 to i32
  %v2a = add i32 %v2, 32
  %v2b = sub i32 %v2a, %sub2
  %v3 = and i32 %v2b, -64
  %c0 = call i32 @llvm.smax.i32(i32 %v3, i32 -32704)
  %c1 = call i32 @llvm.smin.i32(i32 %c0, i32 32704)
  ret i32 %c1
}

define internal i32 @avm_ms_diag(i64 %px, i32 %idet, i64 %rnd, i32 %sh) alwaysinline {
  %id64 = sext i32 %idet to i64
  %v1 = mul i64 %px, %id64
  %neg1 = icmp slt i64 %v1, 0
  %sub1 = zext i1 %neg1 to i64
  %v1a = add i64 %v1, %rnd
  %v1b = sub i64 %v1a, %sub1
  %sh64 = zext i32 %sh to i64
  %v2_64 = ashr i64 %v1b, %sh64
  %v2 = trunc i64 %v2_64 to i32
  %lt_id = icmp slt i32 %v2, 65536
  %sub2 = zext i1 %lt_id to i32
  %v2a = add i32 %v2, 32
  %v2b = sub i32 %v2a, %sub2
  %v3 = and i32 %v2b, -64
  %c0 = call i32 @llvm.smax.i32(i32 %v3, i32 32832)
  %c1 = call i32 @llvm.smin.i32(i32 %c0, i32 98240)
  ret i32 %c1
}

define internal void @avm_find_affine_int(ptr %pts32, i32 %np, i32 %bw4, i32 %bh4,
                                           i32 %mv_r, i32 %mv_c, ptr %out_mat6,
                                           i32 %bx4, i32 %by4) {
entry:
  %bh2 = shl i32 %bh4, 1
  %bw2 = shl i32 %bw4, 1
  %rsuy = sub i32 %bh2, 1
  %rsux = sub i32 %bw2, 1
  %suy = shl i32 %rsuy, 3
  %sux = shl i32 %rsux, 3
  %duy = add i32 %suy, %mv_r
  %dux = add i32 %sux, %mv_c
  br label %lp
lp:
  %i = phi i32 [ 0, %entry ], [ %in, %next ]
  %a00 = phi i32 [ 0, %entry ], [ %a00_n, %next ]
  %a01 = phi i32 [ 0, %entry ], [ %a01_n, %next ]
  %a11 = phi i32 [ 0, %entry ], [ %a11_n, %next ]
  %bx0 = phi i32 [ 0, %entry ], [ %bx0_n, %next ]
  %bx1 = phi i32 [ 0, %entry ], [ %bx1_n, %next ]
  %by0 = phi i32 [ 0, %entry ], [ %by0_n, %next ]
  %by1 = phi i32 [ 0, %entry ], [ %by1_n, %next ]
  %done_lp = icmp sge i32 %i, %np
  br i1 %done_lp, label %solve, label %body
body:
  %i64 = zext i32 %i to i64
  %p0 = getelementptr inbounds [4 x i32], ptr %pts32, i64 %i64, i64 0
  %p1 = getelementptr inbounds [4 x i32], ptr %pts32, i64 %i64, i64 1
  %p2 = getelementptr inbounds [4 x i32], ptr %pts32, i64 %i64, i64 2
  %p3 = getelementptr inbounds [4 x i32], ptr %pts32, i64 %i64, i64 3
  %inx = load i32, ptr %p0, align 4
  %iny = load i32, ptr %p1, align 4
  %ox = load i32, ptr %p2, align 4
  %oy = load i32, ptr %p3, align 4
  %dx = sub i32 %ox, %dux
  %dy = sub i32 %oy, %duy
  %sx = sub i32 %inx, %sux
  %sy = sub i32 %iny, %suy
  %dfx = sub i32 %sx, %dx
  %dfy = sub i32 %sy, %dy
  %ax = call i32 @llvm.abs.i32(i32 %dfx, i1 false)
  %ay = call i32 @llvm.abs.i32(i32 %dfy, i1 false)
  %okx = icmp slt i32 %ax, 256
  %oky = icmp slt i32 %ay, 256
  %ok = and i1 %okx, %oky
  br i1 %ok, label %accum, label %next
accum:
  %sx2 = mul i32 %sx, %sx
  %sx2s = ashr i32 %sx2, 2
  %sx2x = shl i32 %sx, 1
  %t_a00_0 = add i32 %sx2s, %sx2x
  %t_a00 = add i32 %t_a00_0, 8
  %a00_a = add i32 %a00, %t_a00
  %sxsy = mul i32 %sx, %sy
  %sxsys = ashr i32 %sxsy, 2
  %sxpy = add i32 %sx, %sy
  %t_a01_0 = add i32 %sxsys, %sxpy
  %t_a01 = add i32 %t_a01_0, 4
  %a01_a = add i32 %a01, %t_a01
  %sy2 = mul i32 %sy, %sy
  %sy2s = ashr i32 %sy2, 2
  %sy2x = shl i32 %sy, 1
  %t_a11_0 = add i32 %sy2s, %sy2x
  %t_a11 = add i32 %t_a11_0, 8
  %a11_a = add i32 %a11, %t_a11
  %sxdx = mul i32 %sx, %dx
  %sxdxs = ashr i32 %sxdx, 2
  %sxpdx = add i32 %sx, %dx
  %t_bx0_0 = add i32 %sxdxs, %sxpdx
  %t_bx0 = add i32 %t_bx0_0, 8
  %bx0_a = add i32 %bx0, %t_bx0
  %sydx = mul i32 %sy, %dx
  %sydxs = ashr i32 %sydx, 2
  %sypdx = add i32 %sy, %dx
  %t_bx1_0 = add i32 %sydxs, %sypdx
  %t_bx1 = add i32 %t_bx1_0, 4
  %bx1_a = add i32 %bx1, %t_bx1
  %sxdy = mul i32 %sx, %dy
  %sxdys = ashr i32 %sxdy, 2
  %sxpdy = add i32 %sx, %dy
  %t_by0_0 = add i32 %sxdys, %sxpdy
  %t_by0 = add i32 %t_by0_0, 4
  %by0_a = add i32 %by0, %t_by0
  %sydy = mul i32 %sy, %dy
  %sydys = ashr i32 %sydy, 2
  %sypdy = add i32 %sy, %dy
  %t_by1_0 = add i32 %sydys, %sypdy
  %t_by1 = add i32 %t_by1_0, 8
  %by1_a = add i32 %by1, %t_by1
  br label %next
next:
  %a00_n = phi i32 [ %a00, %body ], [ %a00_a, %accum ]
  %a01_n = phi i32 [ %a01, %body ], [ %a01_a, %accum ]
  %a11_n = phi i32 [ %a11, %body ], [ %a11_a, %accum ]
  %bx0_n = phi i32 [ %bx0, %body ], [ %bx0_a, %accum ]
  %bx1_n = phi i32 [ %bx1, %body ], [ %bx1_a, %accum ]
  %by0_n = phi i32 [ %by0, %body ], [ %by0_a, %accum ]
  %by1_n = phi i32 [ %by1, %body ], [ %by1_a, %accum ]
  %in = add nuw nsw i32 %i, 1
  br label %lp
solve:
  %a00_64 = sext i32 %a00 to i64
  %a01_64 = sext i32 %a01 to i64
  %a11_64 = sext i32 %a11 to i64
  %det0 = mul i64 %a00_64, %a11_64
  %det1 = mul i64 %a01_64, %a01_64
  %det = sub i64 %det0, %det1
  %det_z = icmp eq i64 %det, 0
  br i1 %det_z, label %det_zero, label %det_nz
det_zero:
  %pm2_z = getelementptr inbounds i32, ptr %out_mat6, i64 2
  %pm3_z = getelementptr inbounds i32, ptr %out_mat6, i64 3
  %pm4_z = getelementptr inbounds i32, ptr %out_mat6, i64 4
  %pm5_z = getelementptr inbounds i32, ptr %out_mat6, i64 5
  store i32 65536, ptr %pm2_z, align 4
  store i32 0, ptr %pm3_z, align 4
  store i32 0, ptr %pm4_z, align 4
  store i32 65536, ptr %pm5_z, align 4
  call void @avm_v15_set_affine_mv2d(i32 %bw4, i32 %bh4, i32 %mv_r, i32 %mv_c, ptr %out_mat6, i32 %bx4, i32 %by4)
  ret void
det_nz:
  %det_neg = icmp slt i64 %det, 0
  %det_n = sub i64 0, %det
  %d_abs = select i1 %det_neg, i64 %det_n, i64 %det
  %lz64 = call i64 @llvm.ctlz.i64(i64 %d_abs, i1 true)
  %lz32 = trunc i64 %lz64 to i32
  %sh0 = sub i32 63, %lz32
  %sh0_64 = zext i32 %sh0 to i64
  %pow_sh = shl i64 1, %sh0_64
  %e = sub i64 %d_abs, %pow_sh
  %gt7 = icmp sgt i32 %sh0, 7
  br i1 %gt7, label %f_gt7, label %f_le7
f_gt7:
  %sm8 = sub i32 %sh0, 8
  %sm7 = sub i32 %sh0, 7
  %sm8_64 = zext i32 %sm8 to i64
  %sm7_64 = zext i32 %sm7 to i64
  %half = shl i64 1, %sm8_64
  %ep = add i64 %e, %half
  %f_a = lshr i64 %ep, %sm7_64
  br label %got_f
f_le7:
  %m7s = sub i32 7, %sh0
  %m7s_64 = zext i32 %m7s to i64
  %f_b = shl i64 %e, %m7s_64
  br label %got_f
got_f:
  %f64 = phi i64 [ %f_a, %f_gt7 ], [ %f_b, %f_le7 ]
  %p_rec = getelementptr inbounds [129 x i16], ptr @avm_div_recip, i64 0, i64 %f64
  %rec16 = load i16, ptr %p_rec, align 2
  %rec32 = zext i16 %rec16 to i32
  %rec_n = sub i32 0, %rec32
  %idet0 = select i1 %det_neg, i32 %rec_n, i32 %rec32
  %sh1 = add i32 %sh0, 9
  %sh2 = sub i32 %sh1, 16
  %sh_neg = icmp slt i32 %sh2, 0
  %n_sh2 = sub i32 0, %sh2
  %idet_sh = shl i32 %idet0, %n_sh2
  %idet = select i1 %sh_neg, i32 %idet_sh, i32 %idet0
  %sh_fin = select i1 %sh_neg, i32 0, i32 %sh2
  %sh_f64 = zext i32 %sh_fin to i64
  %p_shf = shl i64 1, %sh_f64
  %rnd = lshr i64 %p_shf, 1
  %bx0_64 = sext i32 %bx0 to i64
  %bx1_64 = sext i32 %bx1 to i64
  %by0_64 = sext i32 %by0 to i64
  %by1_64 = sext i32 %by1 to i64
  %px2_0 = mul i64 %a11_64, %bx0_64
  %px2_1 = mul i64 %a01_64, %bx1_64
  %px2 = sub i64 %px2_0, %px2_1
  %px3_0 = mul i64 %a00_64, %bx1_64
  %px3_1 = mul i64 %a01_64, %bx0_64
  %px3 = sub i64 %px3_0, %px3_1
  %px4_0 = mul i64 %a11_64, %by0_64
  %px4_1 = mul i64 %a01_64, %by1_64
  %px4 = sub i64 %px4_0, %px4_1
  %px5_0 = mul i64 %a00_64, %by1_64
  %px5_1 = mul i64 %a01_64, %by0_64
  %px5 = sub i64 %px5_0, %px5_1
  %m2 = call i32 @avm_ms_diag(i64 %px2, i32 %idet, i64 %rnd, i32 %sh_fin)
  %m3 = call i32 @avm_ms_ndiag(i64 %px3, i32 %idet, i64 %rnd, i32 %sh_fin)
  %m4 = call i32 @avm_ms_ndiag(i64 %px4, i32 %idet, i64 %rnd, i32 %sh_fin)
  %m5 = call i32 @avm_ms_diag(i64 %px5, i32 %idet, i64 %rnd, i32 %sh_fin)
  %pm2 = getelementptr inbounds i32, ptr %out_mat6, i64 2
  %pm3 = getelementptr inbounds i32, ptr %out_mat6, i64 3
  %pm4 = getelementptr inbounds i32, ptr %out_mat6, i64 4
  %pm5 = getelementptr inbounds i32, ptr %out_mat6, i64 5
  store i32 %m2, ptr %pm2, align 4
  store i32 %m3, ptr %pm3, align 4
  store i32 %m4, ptr %pm4, align 4
  store i32 %m5, ptr %pm5, align 4
  call void @avm_v15_set_affine_mv2d(i32 %bw4, i32 %bh4, i32 %mv_r, i32 %mv_c, ptr %out_mat6, i32 %bx4, i32 %by4)
  ret void
}

define internal i32 @avm_wc_add_sample(ptr %ictx, i32 %dx, i32 %dy, i32 %sx, i32 %sy,
                                       i32 %nr, i32 %nc, i1 %use_ra, i32 %prev_p,
                                       i32 %ref_frame, ptr %pts32, i32 %np) {
entry:
  %np_full = icmp sge i32 %np, 8
  br i1 %np_full, label %ret_np, label %chk_mi
chk_mi:
  %pmi = call ptr @avm_mi_ptr(ptr %ictx, i32 %nr, i32 %nc)
  %fl = load i32, ptr %pmi, align 4
  %is_i = and i32 %fl, 1
  %z = icmp eq i32 %is_i, 0
  br i1 %z, label %ret_np, label %prep
prep:
  %bw0 = lshr i32 %fl, 16
  %bw1 = and i32 %bw0, 63
  %bw_z = icmp eq i32 %bw1, 0
  %nb_bw = select i1 %bw_z, i32 64, i32 %bw1
  %bh0 = lshr i32 %fl, 24
  %bh1 = and i32 %bh0, 63
  %bh_z = icmp eq i32 %bh1, 0
  %nb_bh = select i1 %bh_z, i32 64, i32 %bh1
  %r0_0 = lshr i32 %fl, 2
  %ref0 = and i32 %r0_0, 15
  %cp0 = and i32 %fl, 1024
  %is_cp = icmp ne i32 %cp0, 0
  %ref1 = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %nr, i32 %nc)
  br i1 %use_ra, label %ld_ra, label %ld_r
ld_ra:
  %pp64 = zext i32 %prev_p to i64
  %nc1 = ashr i32 %nc, 1
  %nc1_64 = zext i32 %nc1 to i64
  %pwra = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144, i64 %pp64, i64 %nc1_64
  %sl8_a = load i8, ptr %pwra, align 1
  br label %got_ws
ld_r:
  %nr63 = and i32 %nr, 63
  %nc127 = and i32 %nc, 127
  %nro = shl i32 %nr63, 7
  %ridx = add i32 %nro, %nc127
  %ridx64 = zext i32 %ridx to i64
  %pwr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 139, i64 %ridx64
  %sl8_r = load i8, ptr %pwr, align 1
  br label %got_ws
got_ws:
  %sl8 = phi i8 [ %sl8_a, %ld_ra ], [ %sl8_r, %ld_r ]
  %wslot = zext i8 %sl8 to i32
  %has_ws = icmp ne i32 %wslot, 0
  %wsm1 = sub i32 %wslot, 1
  %wsm1_64 = zext i32 %wsm1 to i64
  %dx2 = shl i32 %dx, 1
  %dy2 = shl i32 %dy, 1
  %sx_w = mul i32 %sx, %nb_bw
  %sy_h = mul i32 %sy, %nb_bh
  %tx = add i32 %dx2, %sx_w
  %ty = add i32 %dy2, %sy_h
  %tx16 = shl i32 %tx, 4
  %ty16 = shl i32 %ty, 4
  %inx = sub i32 %tx16, 8
  %iny = sub i32 %ty16, 8
  br label %n_lp
n_lp:
  %n = phi i32 [ 0, %got_ws ], [ %n_next, %n_cont ]
  %cur_np = phi i32 [ %np, %got_ws ], [ %next_np, %n_cont ]
  %n_done0 = icmp sge i32 %n, 2
  %n_is1 = icmp eq i32 %n, 1
  %n_nocp = xor i1 %is_cp, true
  %n_skip1 = and i1 %n_is1, %n_nocp
  %n_full = icmp sge i32 %cur_np, 8
  %n_done1 = or i1 %n_done0, %n_skip1
  %n_done = or i1 %n_done1, %n_full
  br i1 %n_done, label %ret_cur, label %n_body
n_body:
  %n0_b = icmp eq i32 %n, 0
  %rn = select i1 %n0_b, i32 %ref0, i32 %ref1
  %rmatch = icmp eq i32 %rn, %ref_frame
  br i1 %rmatch, label %add_pt, label %n_cont
add_pt:
  br i1 %has_ws, label %mv_lmv, label %mv_grid
mv_lmv:
  %n64 = zext i32 %n to i64
  %p_lmv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 145, i64 %wsm1_64, i64 %n64
  %lmv_pk = load i32, ptr %p_lmv, align 4
  br label %got_mvpk
mv_grid:
  br i1 %n0_b, label %mv_g0, label %mv_g1
mv_g0:
  %p_mv0 = getelementptr inbounds i32, ptr %pmi, i64 1
  %mv0_pk = load i32, ptr %p_mv0, align 4
  br label %got_mvpk
mv_g1:
  %p_mv1 = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %nr, i32 %nc)
  %mv1_pk = load i32, ptr %p_mv1, align 4
  br label %got_mvpk
got_mvpk:
  %mv_pk = phi i32 [ %lmv_pk, %mv_lmv ], [ %mv0_pk, %mv_g0 ], [ %mv1_pk, %mv_g1 ]
  %rmv_r16 = trunc i32 %mv_pk to i16
  %rmv_r = sext i16 %rmv_r16 to i32
  %rmv_c = ashr i32 %mv_pk, 16
  %ox = add i32 %inx, %rmv_c
  %oy = add i32 %iny, %rmv_r
  %np64 = zext i32 %cur_np to i64
  %q0 = getelementptr inbounds [4 x i32], ptr %pts32, i64 %np64, i64 0
  %q1 = getelementptr inbounds [4 x i32], ptr %pts32, i64 %np64, i64 1
  %q2 = getelementptr inbounds [4 x i32], ptr %pts32, i64 %np64, i64 2
  %q3 = getelementptr inbounds [4 x i32], ptr %pts32, i64 %np64, i64 3
  store i32 %inx, ptr %q0, align 4
  store i32 %iny, ptr %q1, align 4
  store i32 %ox, ptr %q2, align 4
  store i32 %oy, ptr %q3, align 4
  %np_p1 = add nuw nsw i32 %cur_np, 1
  br label %n_cont
n_cont:
  %next_np = phi i32 [ %cur_np, %n_body ], [ %np_p1, %got_mvpk ]
  %n_next = add nuw nsw i32 %n, 1
  br label %n_lp
ret_cur:
  ret i32 %cur_np
ret_np:
  ret i32 %np
}

; Normative AV2 derive_warpmv (dav2d/src/decode.c:239-349)
define internal i1 @avm_derive_warpmv(ptr %ictx, i32 %mi_row, i32 %mi_col,
                                     i32 %bw4, i32 %bh4, i32 %ref_frame,
                                     i32 %mv_r, i32 %mv_c,
                                     ptr %out_mat6, ptr %out_alpha, ptr %out_aff) {
entry:
  %pts = alloca [8 x [4 x i32]], align 16
  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %p_r0 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  %r0_c = load i32, ptr %p_r0, align 4
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %rem_c = sub i32 %mic, %mi_col
  %rem_r = sub i32 %mir, %mi_row
  %w4 = call i32 @llvm.smin.i32(i32 %bw4, i32 %rem_c)
  %h4 = call i32 @llvm.smin.i32(i32 %bh4, i32 %rem_r)
  %have_top = icmp sgt i32 %mi_row, %r0_c
  %have_left = icmp sgt i32 %mi_col, 0
  %p_sb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx = load i32, ptr %p_sb, align 4
  %sbsz = shl i32 16, %sbidx
  %sbmsk = sub i32 %sbsz, 1
  %sb_sh = add i32 4, %sbidx
  %r_mod = and i32 %mi_row, %sbmsk
  %is_not_sbb = icmp ne i32 %r_mod, 0
  %pp0 = lshr i32 %mi_row, %sb_sh
  %pp1 = xor i32 %pp0, 1
  %prev_p = and i32 %pp1, 1
  %pp64 = zext i32 %prev_p to i64
  %rm1 = sub i32 %mi_row, 1
  %cm1 = sub i32 %mi_col, 1
  br i1 %have_top, label %top_br, label %left_chk

top_br:
  br i1 %is_not_sbb, label %top_in_sb, label %top_at_sb

top_in_sb:
  %rm1_63 = and i32 %rm1, 63
  %rm1_ro = shl i32 %rm1_63, 7
  %mc_127 = and i32 %mi_col, 127
  %top_idx = add i32 %rm1_ro, %mc_127
  %top_idx64 = zext i32 %top_idx to i64
  %p_to = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 142, i64 %top_idx64
  %to_pk = load i32, ptr %p_to, align 4
  %to_bx4_16 = trunc i32 %to_pk to i16
  %to_bx4 = sext i16 %to_bx4_16 to i32
  %t_off0 = sub i32 %to_bx4, %mi_col
  %htl_in = icmp eq i32 %t_off0, 0
  br label %top_in_lp

top_in_lp:
  %ti_off = phi i32 [ %t_off0, %top_in_sb ], [ %ti_off_n, %top_in_lp ]
  %ti_np = phi i32 [ 0, %top_in_sb ], [ %ti_np_n, %top_in_lp ]
  %ti_c = add i32 %mi_col, %ti_off
  %ti_np_n = call i32 @avm_wc_add_sample(ptr %ictx, i32 %ti_off, i32 0, i32 1, i32 -1, i32 %rm1, i32 %ti_c, i1 false, i32 %prev_p, i32 %ref_frame, ptr %pts, i32 %ti_np)
  %ti_pmi = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %ti_c)
  %ti_fl = load i32, ptr %ti_pmi, align 4
  %ti_bw0 = lshr i32 %ti_fl, 16
  %ti_bw1 = and i32 %ti_bw0, 63
  %ti_bw_z = icmp eq i32 %ti_bw1, 0
  %ti_bw = select i1 %ti_bw_z, i32 64, i32 %ti_bw1
  %ti_off_n = add i32 %ti_off, %ti_bw
  %ti_c0 = icmp slt i32 %ti_off_n, %w4
  %ti_c1 = icmp slt i32 %ti_np_n, 8
  %ti_cont = and i1 %ti_c0, %ti_c1
  br i1 %ti_cont, label %top_in_lp, label %top_in_done

top_in_done:
  %htr_in = icmp sle i32 %ti_off_n, %bw4
  br label %top_tr_chk

top_at_sb:
  %mc_sh1 = ashr i32 %mi_col, 1
  %mc_sh64 = zext i32 %mc_sh1 to i64
  %p_taso = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143, i64 %pp64, i64 %mc_sh64
  %taso_pk = load i32, ptr %p_taso, align 4
  %tas_bx4_16 = trunc i32 %taso_pk to i16
  %tas_bx4 = sext i16 %tas_bx4_16 to i32
  %tas_c8 = and i32 %mi_col, -2
  %tas_pmi = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %tas_c8)
  %tas_fl = load i32, ptr %tas_pmi, align 4
  %tas_bw0 = lshr i32 %tas_fl, 16
  %tas_bw1 = and i32 %tas_bw0, 63
  %tas_bw_z = icmp eq i32 %tas_bw1, 0
  %tas_bw = select i1 %tas_bw_z, i32 64, i32 %tas_bw1
  %tas_end = add i32 %tas_bx4, %tas_bw
  %ts_off_b = icmp sle i32 %tas_end, %mi_col
  %ts_off0 = zext i1 %ts_off_b to i32
  %tr_col = add i32 %mi_col, %bw4
  %tre_c0 = and i32 %tr_col, %sbmsk
  %tre_b0 = icmp ne i32 %tre_c0, 0
  %tre_b1 = icmp slt i32 %tr_col, %mic
  %tre_01 = and i1 %tre_b0, %tre_b1
  br i1 %tre_01, label %ts_chk_tre, label %ts_tre_done
ts_chk_tre:
  %tr_sh1 = ashr i32 %tr_col, 1
  %tr_sh64 = zext i32 %tr_sh1 to i64
  %p_tro = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143, i64 %pp64, i64 %tr_sh64
  %tro_pk = load i32, ptr %p_tro, align 4
  %tr_bx4_16 = trunc i32 %tro_pk to i16
  %tr_bx4 = sext i16 %tr_bx4_16 to i32
  %tre_b2 = icmp slt i32 %tr_bx4, %tr_col
  br label %ts_tre_done
ts_tre_done:
  %tre_b = phi i1 [ false, %top_at_sb ], [ %tre_b2, %ts_chk_tre ]
  %tre_i = zext i1 %tre_b to i32
  %ts_lim = add i32 %w4, %tre_i
  br label %top_sb_lp

top_sb_lp:
  %ts_off = phi i32 [ %ts_off0, %ts_tre_done ], [ %ts_off_n, %top_sb_lp ]
  %ts_np = phi i32 [ 0, %ts_tre_done ], [ %ts_np_n, %top_sb_lp ]
  %ts_sum = add i32 %mi_col, %ts_off
  %ts_c8 = and i32 %ts_sum, -2
  %ts_sh1 = ashr i32 %ts_sum, 1
  %ts_sh64 = zext i32 %ts_sh1 to i64
  %p_tso = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143, i64 %pp64, i64 %ts_sh64
  %tso_pk = load i32, ptr %p_tso, align 4
  %tso_bx4_16 = trunc i32 %tso_pk to i16
  %tso_bx4 = sext i16 %tso_bx4_16 to i32
  %ts_ioff = sub i32 %tso_bx4, %mi_col
  %ts_np_n = call i32 @avm_wc_add_sample(ptr %ictx, i32 %ts_ioff, i32 0, i32 1, i32 -1, i32 %rm1, i32 %ts_c8, i1 true, i32 %prev_p, i32 %ref_frame, ptr %pts, i32 %ts_np)
  %ts_pmi = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %ts_c8)
  %ts_fl = load i32, ptr %ts_pmi, align 4
  %ts_bw0 = lshr i32 %ts_fl, 16
  %ts_bw1 = and i32 %ts_bw0, 63
  %ts_bw_z = icmp eq i32 %ts_bw1, 0
  %ts_bw = select i1 %ts_bw_z, i32 64, i32 %ts_bw1
  %ts_off_0 = add i32 %ts_ioff, %ts_bw
  %ts_off_n = add i32 %ts_off_0, 1
  %ts_c0 = icmp slt i32 %ts_off_n, %ts_lim
  %ts_c1 = icmp slt i32 %ts_np_n, 8
  %ts_cont = and i1 %ts_c0, %ts_c1
  br i1 %ts_cont, label %top_sb_lp, label %top_tr_chk

top_tr_chk:
  %np_at = phi i32 [ %ti_np_n, %top_in_done ], [ %ts_np_n, %top_sb_lp ]
  %htl_t = phi i1 [ %htl_in, %top_in_done ], [ true, %top_sb_lp ]
  %htr_0 = phi i1 [ %htr_in, %top_in_done ], [ true, %top_sb_lp ]
  %htr_w = icmp sle i32 %bw4, 16
  %is_sbb_i = xor i1 %is_not_sbb, true
  %sbb_i = zext i1 %is_sbb_i to i32
  %tr_e0 = add i32 %mi_col, %bw4
  %tr_e = add i32 %tr_e0, %sbb_i
  %htr_col = icmp slt i32 %tr_e, %mic
  %htr_a = and i1 %htr_0, %htr_w
  %htr_b = and i1 %htr_a, %htr_col
  br i1 %htr_b, label %htr_chk_sb, label %left_chk

htr_chk_sb:
  br i1 %is_not_sbb, label %htr_in_sb, label %left_chk

htr_in_sb:
  %tr_sbm = and i32 %tr_e0, %sbmsk
  %tr_insb = icmp ne i32 %tr_sbm, 0
  br i1 %tr_insb, label %htr_chk_mi, label %left_chk

htr_chk_mi:
  %tr_pmi = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %tr_e0)
  %tr_fl = load i32, ptr %tr_pmi, align 4
  %tr_isi = and i32 %tr_fl, 1
  %tr_ok = icmp ne i32 %tr_isi, 0
  br label %left_chk

left_chk:
  %np_t = phi i32 [ 0, %entry ], [ %np_at, %top_tr_chk ], [ %np_at, %htr_chk_sb ], [ %np_at, %htr_in_sb ], [ %np_at, %htr_chk_mi ]
  %htl_0 = phi i1 [ false, %entry ], [ %htl_t, %top_tr_chk ], [ %htl_t, %htr_chk_sb ], [ %htl_t, %htr_in_sb ], [ %htl_t, %htr_chk_mi ]
  %htr_f = phi i1 [ false, %entry ], [ false, %top_tr_chk ], [ true, %htr_chk_sb ], [ false, %htr_in_sb ], [ %tr_ok, %htr_chk_mi ]
  %np_lt8_l = icmp slt i32 %np_t, 8
  %do_left = and i1 %np_lt8_l, %have_left
  br i1 %do_left, label %left_prep, label %corners

left_prep:
  %mr_63 = and i32 %mi_row, 63
  %mr_ro = shl i32 %mr_63, 7
  %cm1_127 = and i32 %cm1, 127
  %l_idx = add i32 %mr_ro, %cm1_127
  %l_idx64 = zext i32 %l_idx to i64
  %p_lo = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 142, i64 %l_idx64
  %lo_pk = load i32, ptr %p_lo, align 4
  %lo_by4 = ashr i32 %lo_pk, 16
  %l_off0 = sub i32 %lo_by4, %mi_row
  %l_off0_z = icmp eq i32 %l_off0, 0
  %htl_l = and i1 %htl_0, %l_off0_z
  br label %left_lp

left_lp:
  %l_off = phi i32 [ %l_off0, %left_prep ], [ %l_off_n, %left_lp ]
  %l_np = phi i32 [ %np_t, %left_prep ], [ %l_np_n, %left_lp ]
  %l_r = add i32 %mi_row, %l_off
  %l_np_n = call i32 @avm_wc_add_sample(ptr %ictx, i32 0, i32 %l_off, i32 -1, i32 1, i32 %l_r, i32 %cm1, i1 false, i32 %prev_p, i32 %ref_frame, ptr %pts, i32 %l_np)
  %l_pmi = call ptr @avm_mi_ptr(ptr %ictx, i32 %l_r, i32 %cm1)
  %l_fl = load i32, ptr %l_pmi, align 4
  %l_bh0 = lshr i32 %l_fl, 24
  %l_bh1 = and i32 %l_bh0, 63
  %l_bh_z = icmp eq i32 %l_bh1, 0
  %l_bh = select i1 %l_bh_z, i32 64, i32 %l_bh1
  %l_off_n = add i32 %l_off, %l_bh
  %l_c0 = icmp slt i32 %l_off_n, %h4
  %l_c1 = icmp slt i32 %l_np_n, 8
  %l_cont = and i1 %l_c0, %l_c1
  br i1 %l_cont, label %left_lp, label %corners

corners:
  %np_l = phi i32 [ %np_t, %left_chk ], [ %l_np_n, %left_lp ]
  %htl_f = phi i1 [ false, %left_chk ], [ %htl_l, %left_lp ]
  br i1 %is_not_sbb, label %c_in_sb, label %c_at_sb

c_in_sb:
  %c_in_tl0 = icmp slt i32 %np_l, 8
  %c_in_tl = and i1 %c_in_tl0, %htl_f
  br i1 %c_in_tl, label %c_in_add_tl, label %c_in_tr_chk
c_in_add_tl:
  %np_in_tl = call i32 @avm_wc_add_sample(ptr %ictx, i32 0, i32 0, i32 -1, i32 -1, i32 %rm1, i32 %cm1, i1 false, i32 %prev_p, i32 %ref_frame, ptr %pts, i32 %np_l)
  br label %c_in_tr_chk
c_in_tr_chk:
  %np_c0 = phi i32 [ %np_l, %c_in_sb ], [ %np_in_tl, %c_in_add_tl ]
  %c_in_tr0 = icmp slt i32 %np_c0, 8
  %c_in_tr = and i1 %c_in_tr0, %htr_f
  br i1 %c_in_tr, label %c_in_add_tr, label %done_pts
c_in_add_tr:
  %tr_c_in = add i32 %mi_col, %bw4
  %np_in_tr = call i32 @avm_wc_add_sample(ptr %ictx, i32 %bw4, i32 0, i32 1, i32 -1, i32 %rm1, i32 %tr_c_in, i1 false, i32 %prev_p, i32 %ref_frame, ptr %pts, i32 %np_c0)
  br label %done_pts

c_at_sb:
  %c_sb_tl0 = icmp slt i32 %np_l, 8
  %c_sb_tl = and i1 %c_sb_tl0, %htl_f
  br i1 %c_sb_tl, label %c_sb_chk_tl, label %c_sb_tr_chk
c_sb_chk_tl:
  %cm1_sh1 = ashr i32 %cm1, 1
  %cm1_sh64 = zext i32 %cm1_sh1 to i64
  %p_tlo = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143, i64 %pp64, i64 %cm1_sh64
  %tlo_pk = load i32, ptr %p_tlo, align 4
  %tl_bx4_16 = trunc i32 %tlo_pk to i16
  %tl_bx4 = sext i16 %tl_bx4_16 to i32
  %tl_c8 = and i32 %cm1, -2
  %tl_pmi = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %tl_c8)
  %tl_fl = load i32, ptr %tl_pmi, align 4
  %tl_bw0 = lshr i32 %tl_fl, 16
  %tl_bw1 = and i32 %tl_bw0, 63
  %tl_bw_z = icmp eq i32 %tl_bw1, 0
  %tl_bw = select i1 %tl_bw_z, i32 64, i32 %tl_bw1
  %tl_end = add i32 %tl_bx4, %tl_bw
  %tl_eq = icmp eq i32 %tl_end, %mi_col
  br i1 %tl_eq, label %c_sb_add_tl, label %c_sb_tr_chk
c_sb_add_tl:
  %np_sb_tl = call i32 @avm_wc_add_sample(ptr %ictx, i32 0, i32 0, i32 -1, i32 -1, i32 %rm1, i32 %tl_c8, i1 true, i32 %prev_p, i32 %ref_frame, ptr %pts, i32 %np_l)
  br label %c_sb_tr_chk
c_sb_tr_chk:
  %np_s0 = phi i32 [ %np_l, %c_at_sb ], [ %np_l, %c_sb_chk_tl ], [ %np_sb_tl, %c_sb_add_tl ]
  %c_sb_tr0 = icmp slt i32 %np_s0, 8
  %c_sb_tr = and i1 %c_sb_tr0, %htr_f
  br i1 %c_sb_tr, label %c_sb_chk_tr, label %done_pts
c_sb_chk_tr:
  %tr_p1 = add i32 %mi_col, %bw4
  %tr_p1_1 = add i32 %tr_p1, 1
  %tr_sb_sh1 = ashr i32 %tr_p1_1, 1
  %tr_sb_sh64 = zext i32 %tr_sb_sh1 to i64
  %p_tro2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143, i64 %pp64, i64 %tr_sb_sh64
  %tro2_pk = load i32, ptr %p_tro2, align 4
  %tr2_bx4_16 = trunc i32 %tro2_pk to i16
  %tr2_bx4 = sext i16 %tr2_bx4_16 to i32
  %tr2_eq = icmp eq i32 %tr2_bx4, %tr_p1
  br i1 %tr2_eq, label %c_sb_add_tr, label %done_pts
c_sb_add_tr:
  %tr2_c8 = and i32 %tr_p1_1, -2
  %np_sb_tr = call i32 @avm_wc_add_sample(ptr %ictx, i32 %bw4, i32 0, i32 1, i32 -1, i32 %rm1, i32 %tr2_c8, i1 true, i32 %prev_p, i32 %ref_frame, ptr %pts, i32 %np_s0)
  br label %done_pts

done_pts:
  %np_fin = phi i32 [ %np_c0, %c_in_tr_chk ], [ %np_in_tr, %c_in_add_tr ], [ %np_s0, %c_sb_tr_chk ], [ %np_s0, %c_sb_chk_tr ], [ %np_sb_tr, %c_sb_add_tr ]
  %has_pts = icmp sgt i32 %np_fin, 0
  br i1 %has_pts, label %solve_wm, label %ret_false
solve_wm:
  call void @avm_find_affine_int(ptr %pts, i32 %np_fin, i32 %bw4, i32 %bh4, i32 %mv_r, i32 %mv_c, ptr %out_mat6, i32 %mi_col, i32 %mi_row)
  %sh_rc = call i32 @avm_v15_get_shear_params(ptr %out_mat6, ptr %out_alpha, ptr %out_aff)
  %sh_ok = icmp eq i32 %sh_rc, 0
  ret i1 %sh_ok
ret_false:
  ret i1 false
}

define internal i1 @avm_wx_ref_match(ptr %ictx, i32 %r, i32 %c, i32 %fl, i32 %ref_frame) {
entry:
  %is_i = and i32 %fl, 1
  %ok_i = icmp ne i32 %is_i, 0
  br i1 %ok_i, label %chk_r0, label %ret_f
chk_r0:
  %r0_a = lshr i32 %fl, 2
  %r0   = and i32 %r0_a, 15
  %m0   = icmp eq i32 %r0, %ref_frame
  br i1 %m0, label %ret_t, label %chk_cp
chk_cp:
  %cp_b = and i32 %fl, 1024
  %is_cp = icmp ne i32 %cp_b, 0
  br i1 %is_cp, label %chk_r1, label %ret_f
chk_r1:
  %r1 = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %r, i32 %c)
  %m1 = icmp eq i32 %r1, %ref_frame
  ret i1 %m1
ret_t:
  ret i1 true
ret_f:
  ret i1 false
}

; Normative AV2 extend_warpmv (dav2d/src/decode.c:351-404, 1302-1360)
; Returns true if a valid matching neighbor was found and out_mat6 was populated.
define internal i1 @avm_extend_warpmv(ptr %ictx, i32 %mi_row, i32 %mi_col,
                                     i32 %bw_mi, i32 %bh_mi, i32 %bw_sh, i32 %bh_sh,
                                     i32 %ref_frame, i32 %mv_r, i32 %mv_c,
                                     ptr %out_mat6, i32 %drl_idx) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_sb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 9
  %sbidx = load i32, ptr %p_sb, align 4
  %sbsz = shl i32 16, %sbidx
  %sbmsk = sub i32 %sbsz, 1
  %r_mod = and i32 %mi_row, %sbmsk
  %is_sbb = icmp eq i32 %r_mod, 0
  %is_sbb_i = zext i1 %is_sbb to i32
  %have_top = icmp sgt i32 %mi_row, 0
  %have_left = icmp sgt i32 %mi_col, 0
  %r_bot0 = add i32 %mi_row, %bh_mi
  %r_bot = sub i32 %r_bot0, 1
  %c_rgt = add i32 %mi_col, %bw_mi
  %cm1 = sub i32 %mi_col, 1
  %rm1 = sub i32 %mi_row, 1
  ; 1. Primary DRL spatial origin check (dav2d/src/decode.c:1305-1321)
  %drl_ok0 = icmp sge i32 %drl_idx, 0
  %drl_ok1 = icmp slt i32 %drl_idx, 8
  %drl_ok  = and i1 %drl_ok0, %drl_ok1
  br i1 %drl_ok, label %chk_drl_xy, label %chk_bml_pre

chk_drl_xy:
  %drl64 = zext i32 %drl_idx to i64
  %p_xy  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 164, i64 %drl64
  %xy_pk = load i32, ptr %p_xy, align 4
  %dx_16 = trunc i32 %xy_pk to i16
  %dx_d  = sext i16 %dx_16 to i32
  %dy_d  = ashr i32 %xy_pk, 16
  %dx_m1 = icmp eq i32 %dx_d, -1
  %dy_m1 = icmp eq i32 %dy_d, -1
  %has_edge_d = or i1 %dx_m1, %dy_m1
  br i1 %has_edge_d, label %chk_drl_nb, label %chk_bml_pre

chk_drl_nb:
  %nr_d  = add i32 %mi_row, %dy_d
  %nc_d0 = add i32 %mi_col, %dx_d
  %d_use_ra = and i1 %is_sbb, %dy_m1
  %nc_d_a   = and i32 %nc_d0, -2
  %nc_d     = select i1 %d_use_ra, i32 %nc_d_a, i32 %nc_d0
  %dr_ok_r0 = icmp sge i32 %nr_d, 0
  %dr_ok_r1 = icmp slt i32 %nr_d, %mir
  %dr_ok_c0 = icmp sge i32 %nc_d, 0
  %dr_ok_c1 = icmp slt i32 %nc_d, %mic
  %dr_ok_r  = and i1 %dr_ok_r0, %dr_ok_r1
  %dr_ok_c  = and i1 %dr_ok_c0, %dr_ok_c1
  %dr_ok_rc = and i1 %dr_ok_r, %dr_ok_c
  br i1 %dr_ok_rc, label %ld_drl_nb, label %chk_bml_pre

ld_drl_nb:
  %p_drl  = call ptr @avm_mi_ptr(ptr %ictx, i32 %nr_d, i32 %nc_d)
  %fl_drl = load i32, ptr %p_drl, align 4
  %drl_is_i = and i32 %fl_drl, 1
  %drl_i_ok = icmp ne i32 %drl_is_i, 0
  %drl_r0_a = lshr i32 %fl_drl, 2
  %drl_r0   = and i32 %drl_r0_a, 15
  %drl_ntip = icmp ne i32 %drl_r0, 7
  %drl_use  = and i1 %drl_i_ok, %drl_ntip
  br i1 %drl_use, label %have_nb, label %chk_bml_pre

chk_bml_pre:
  %bml_ok0 = icmp sle i32 %r_bot0, %mir
  %bml_ok = and i1 %have_left, %bml_ok0
  br i1 %bml_ok, label %chk_bml, label %chk_rmt_pre

chk_bml:
  %p_bml = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm1)
  %fl_bml = load i32, ptr %p_bml, align 4
  %hit_bml = call i1 @avm_wx_ref_match(ptr %ictx, i32 %r_bot, i32 %cm1, i32 %fl_bml, i32 %ref_frame)
  br i1 %hit_bml, label %got_bml, label %chk_rmt_pre
got_bml:
  %bml_yo = sub i32 %bh_mi, 1
  br label %have_nb

chk_rmt_pre:
  %rmt_ok0 = icmp sle i32 %c_rgt, %mic
  %rmt_ok = and i1 %have_top, %rmt_ok0
  %c_and_sbb = and i32 %mi_col, %is_sbb_i
  %rmt_x0 = sub i32 %bw_mi, %c_and_sbb
  %rmt_x1 = add i32 1, %is_sbb_i
  %rmt_xo = sub i32 %rmt_x0, %rmt_x1
  %rmt_c = add i32 %mi_col, %rmt_xo
  %rmt_c_ok = icmp sge i32 %rmt_c, 0
  %rmt_go = and i1 %rmt_ok, %rmt_c_ok
  br i1 %rmt_go, label %chk_rmt, label %chk_tml_pre

chk_rmt:
  %p_rmt = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %rmt_c)
  %fl_rmt = load i32, ptr %p_rmt, align 4
  %hit_rmt = call i1 @avm_wx_ref_match(ptr %ictx, i32 %rm1, i32 %rmt_c, i32 %fl_rmt, i32 %ref_frame)
  br i1 %hit_rmt, label %have_nb, label %chk_tml_pre

chk_tml_pre:
  br i1 %have_left, label %chk_tml, label %chk_lmt_pre
chk_tml:
  %p_tml = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm1)
  %fl_tml = load i32, ptr %p_tml, align 4
  %hit_tml = call i1 @avm_wx_ref_match(ptr %ictx, i32 %mi_row, i32 %cm1, i32 %fl_tml, i32 %ref_frame)
  br i1 %hit_tml, label %have_nb, label %chk_lmt_pre

chk_lmt_pre:
  %lmt_xo = sub i32 0, %c_and_sbb
  %lmt_c = add i32 %mi_col, %lmt_xo
  %lmt_c_ok = icmp sge i32 %lmt_c, 0
  %lmt_go = and i1 %have_top, %lmt_c_ok
  br i1 %lmt_go, label %chk_lmt, label %ret_false
chk_lmt:
  %p_lmt = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %lmt_c)
  %fl_lmt = load i32, ptr %p_lmt, align 4
  %hit_lmt = call i1 @avm_wx_ref_match(ptr %ictx, i32 %rm1, i32 %lmt_c, i32 %fl_lmt, i32 %ref_frame)
  br i1 %hit_lmt, label %have_nb, label %ret_false

ret_false:
  ret i1 false

have_nb:
  %x_off = phi i32 [ %dx_d, %ld_drl_nb ], [ -1, %got_bml ], [ %rmt_xo, %chk_rmt ], [ -1, %chk_tml ], [ %lmt_xo, %chk_lmt ]
  %y_off = phi i32 [ %dy_d, %ld_drl_nb ], [ %bml_yo, %got_bml ], [ -1, %chk_rmt ], [ 0, %chk_tml ], [ -1, %chk_lmt ]
  %p_nb  = phi ptr [ %p_drl, %ld_drl_nb ], [ %p_bml, %got_bml ], [ %p_rmt, %chk_rmt ], [ %p_tml, %chk_tml ], [ %p_lmt, %chk_lmt ]
  %fl_nb = phi i32 [ %fl_drl, %ld_drl_nb ], [ %fl_bml, %got_bml ], [ %fl_rmt, %chk_rmt ], [ %fl_tml, %chk_tml ], [ %fl_lmt, %chk_lmt ]
  %nr = add i32 %mi_row, %y_off
  %nc = add i32 %mi_col, %x_off
  %yo_eq_m1 = icmp eq i32 %y_off, -1
  %use_ra = and i1 %is_sbb, %yo_eq_m1
  br i1 %use_ra, label %ld_ra, label %ld_r
ld_ra:
  %sb_sh_ex = add i32 4, %sbidx
  %rp_ex0 = lshr i32 %mi_row, %sb_sh_ex
  %rp_ex1 = xor i32 %rp_ex0, 1
  %rp_ex = and i32 %rp_ex1, 1
  %rp_ex64 = zext i32 %rp_ex to i64
  %nc_sh1 = ashr i32 %nc, 1
  %nc_sh64 = zext i32 %nc_sh1 to i64
  %p_wra = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144, i64 %rp_ex64, i64 %nc_sh64
  %sl_ra = load i8, ptr %p_wra, align 1
  br label %got_sl
ld_r:
  %nrm63 = and i32 %nr, 63
  %ncm127 = and i32 %nc, 127
  %nro = shl i32 %nrm63, 7
  %ridx = add i32 %nro, %ncm127
  %ridx64 = zext i32 %ridx to i64
  %p_wr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 139, i64 %ridx64
  %sl_r = load i8, ptr %p_wr, align 1
  br label %got_sl
got_sl:
  %sl8 = phi i8 [ %sl_ra, %ld_ra ], [ %sl_r, %ld_r ]
  %slot = zext i8 %sl8 to i32
  %has_sl = icmp ne i32 %slot, 0
  br i1 %has_sl, label %src_warp, label %src_chk_gm

src_warp:
  %sm1 = sub i32 %slot, 1
  %soff = mul i32 %sm1, 24
  %soff64 = zext i32 %soff to i64
  %p_wp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 138, i64 %soff64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %out_mat6, ptr align 4 %p_wp, i64 24, i1 false)
  br label %do_ext

src_chk_gm:
  %nb_m2b0 = lshr i32 %fl_nb, 6
  %nb_m2b = and i32 %nb_m2b0, 3
  %nb_is_gm = icmp eq i32 %nb_m2b, 1
  br i1 %nb_is_gm, label %src_gm, label %src_trans

src_gm:
  %gmo = mul i32 %ref_frame, 6
  %gmo64 = zext i32 %gmo to i64
  %p_gm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %gmo64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %out_mat6, ptr align 4 %p_gm, i64 24, i1 false)
  br label %do_ext

src_trans:
  %tr_r0_a = lshr i32 %fl_nb, 2
  %tr_r0   = and i32 %tr_r0_a, 15
  %tr_use1 = icmp ne i32 %tr_r0, %ref_frame
  br i1 %tr_use1, label %src_trans_mv1, label %src_trans_mv0
src_trans_mv0:
  %p_nbw1 = getelementptr inbounds i32, ptr %p_nb, i64 1
  %nbw1_0 = load i32, ptr %p_nbw1, align 4
  br label %src_trans_got
src_trans_mv1:
  %nc_a_tr = and i32 %nc, -2
  %nc_tr   = select i1 %use_ra, i32 %nc_a_tr, i32 %nc
  %p_nbm1  = call ptr @avm_mi_mv1_ptr(ptr %ictx, i32 %nr, i32 %nc_tr)
  %nbw1_1  = load i32, ptr %p_nbm1, align 4
  br label %src_trans_got
src_trans_got:
  %nbw1 = phi i32 [ %nbw1_0, %src_trans_mv0 ], [ %nbw1_1, %src_trans_mv1 ]
  %nb_mvr_s = shl i32 %nbw1, 16
  %nb_mvr = ashr i32 %nb_mvr_s, 16
  %nb_mvc = ashr i32 %nbw1, 16
  %nm0 = shl i32 %nb_mvc, 13
  %nm1 = shl i32 %nb_mvr, 13
  %pm0 = getelementptr inbounds i32, ptr %out_mat6, i64 0
  %pm1 = getelementptr inbounds i32, ptr %out_mat6, i64 1
  %pm2 = getelementptr inbounds i32, ptr %out_mat6, i64 2
  %pm3 = getelementptr inbounds i32, ptr %out_mat6, i64 3
  %pm4 = getelementptr inbounds i32, ptr %out_mat6, i64 4
  %pm5 = getelementptr inbounds i32, ptr %out_mat6, i64 5
  store i32 %nm0, ptr %pm0, align 4
  store i32 %nm1, ptr %pm1, align 4
  store i32 65536, ptr %pm2, align 4
  store i32 0, ptr %pm3, align 4
  store i32 0, ptr %pm4, align 4
  store i32 65536, ptr %pm5, align 4
  br label %do_ext

do_ext:
  %em0 = load i32, ptr %out_mat6, align 4
  %ep1 = getelementptr inbounds i32, ptr %out_mat6, i64 1
  %ep2 = getelementptr inbounds i32, ptr %out_mat6, i64 2
  %ep3 = getelementptr inbounds i32, ptr %out_mat6, i64 3
  %ep4 = getelementptr inbounds i32, ptr %out_mat6, i64 4
  %ep5 = getelementptr inbounds i32, ptr %out_mat6, i64 5
  %em1 = load i32, ptr %ep1, align 4
  %em2 = load i32, ptr %ep2, align 4
  %em3 = load i32, ptr %ep3, align 4
  %em4 = load i32, ptr %ep4, align 4
  %em5 = load i32, ptr %ep5, align 4
  %sx0 = shl i32 %mi_col, 2
  %sx1 = shl i32 %bw_mi, 1
  %sx2 = add i32 %sx0, %sx1
  %sx = sub i32 %sx2, 1
  %sy0 = shl i32 %mi_row, 2
  %sy1 = shl i32 %bh_mi, 1
  %sy2 = add i32 %sy0, %sy1
  %sy = sub i32 %sy2, 1
  %sx64 = sext i32 %sx to i64
  %sy64 = sext i32 %sy to i64
  %mvc64 = sext i32 %mv_c to i64
  %mvr64 = sext i32 %mv_r to i64
  %px0 = shl i64 %sx64, 16
  %px1 = shl i64 %mvc64, 13
  %px = add i64 %px0, %px1
  %py0 = shl i64 %sy64, 16
  %py1 = shl i64 %mvr64, 13
  %py = add i64 %py0, %py1
  %em0_64 = sext i32 %em0 to i64
  %em1_64 = sext i32 %em1 to i64
  %em2_64 = sext i32 %em2 to i64
  %em3_64 = sext i32 %em3 to i64
  %em4_64 = sext i32 %em4 to i64
  %em5_64 = sext i32 %em5 to i64
  %xo_ge0 = icmp sge i32 %x_off, 0
  br i1 %xo_ge0, label %ext_top, label %ext_left

ext_top:
  %ay0 = sub i32 %sy0, 1
  %ay64 = sext i32 %ay0 to i64
  %sh_t = add i32 1, %bh_sh
  %sh_t64 = zext i32 %sh_t to i64
  %bh4_64 = sext i32 %bh_mi to i64
  %apx_a = mul i64 %em2_64, %sx64
  %apx_b = mul i64 %em3_64, %ay64
  %apx_c = add i64 %apx_a, %apx_b
  %apx = add i64 %apx_c, %em0_64
  %apy_a = mul i64 %em4_64, %sx64
  %apy_b = mul i64 %em5_64, %ay64
  %apy_c = add i64 %apy_a, %apy_b
  %apy = add i64 %apy_c, %em1_64
  %dpx_t = sub i64 %px, %apx
  %lt_px_t = icmp slt i64 %px, %apx
  %sb_px_t = zext i1 %lt_px_t to i64
  %n3_0 = add i64 %dpx_t, %bh4_64
  %n3_1 = sub i64 %n3_0, %sb_px_t
  %n3_2 = ashr i64 %n3_1, %sh_t64
  %m3 = trunc i64 %n3_2 to i32
  %dpy_t = sub i64 %py, %apy
  %lt_py_t = icmp slt i64 %py, %apy
  %sb_py_t = zext i1 %lt_py_t to i64
  %n5_0 = add i64 %dpy_t, %bh4_64
  %n5_1 = sub i64 %n5_0, %sb_py_t
  %n5_2 = ashr i64 %n5_1, %sh_t64
  %m5 = trunc i64 %n5_2 to i32
  %m3_lt = icmp slt i32 %m3, 0
  %m3_s = zext i1 %m3_lt to i32
  %m3_r0 = add i32 %m3, 32
  %m3_r1 = sub i32 %m3_r0, %m3_s
  %m3_r2 = and i32 %m3_r1, -64
  %m3_c0 = call i32 @llvm.smax.i32(i32 %m3_r2, i32 -32704)
  %m3_f = call i32 @llvm.smin.i32(i32 %m3_c0, i32 32704)
  %m5_lt = icmp slt i32 %m5, 65536
  %m5_s = zext i1 %m5_lt to i32
  %m5_r0 = add i32 %m5, 32
  %m5_r1 = sub i32 %m5_r0, %m5_s
  %m5_r2 = and i32 %m5_r1, -64
  %m5_c0 = call i32 @llvm.smax.i32(i32 %m5_r2, i32 32832)
  %m5_f = call i32 @llvm.smin.i32(i32 %m5_c0, i32 98240)
  store i32 %m3_f, ptr %ep3, align 4
  store i32 %m5_f, ptr %ep5, align 4
  ret i1 true

ext_left:
  %ax0 = sub i32 %sx0, 1
  %ax64 = sext i32 %ax0 to i64
  %sh_l = add i32 1, %bw_sh
  %sh_l64 = zext i32 %sh_l to i64
  %bw4_64 = sext i32 %bw_mi to i64
  %lpx_a = mul i64 %em2_64, %ax64
  %lpx_b = mul i64 %em3_64, %sy64
  %lpx_c = add i64 %lpx_a, %lpx_b
  %lpx = add i64 %lpx_c, %em0_64
  %lpy_a = mul i64 %em4_64, %ax64
  %lpy_b = mul i64 %em5_64, %sy64
  %lpy_c = add i64 %lpy_a, %lpy_b
  %lpy = add i64 %lpy_c, %em1_64
  %dpx_l = sub i64 %px, %lpx
  %lt_px_l = icmp slt i64 %px, %lpx
  %sb_px_l = zext i1 %lt_px_l to i64
  %n2_0 = add i64 %dpx_l, %bw4_64
  %n2_1 = sub i64 %n2_0, %sb_px_l
  %n2_2 = ashr i64 %n2_1, %sh_l64
  %m2 = trunc i64 %n2_2 to i32
  %dpy_l = sub i64 %py, %lpy
  %lt_py_l = icmp slt i64 %py, %lpy
  %sb_py_l = zext i1 %lt_py_l to i64
  %n4_0 = add i64 %dpy_l, %bw4_64
  %n4_1 = sub i64 %n4_0, %sb_py_l
  %n4_2 = ashr i64 %n4_1, %sh_l64
  %m4 = trunc i64 %n4_2 to i32
  %m2_lt = icmp slt i32 %m2, 65536
  %m2_s = zext i1 %m2_lt to i32
  %m2_r0 = add i32 %m2, 32
  %m2_r1 = sub i32 %m2_r0, %m2_s
  %m2_r2 = and i32 %m2_r1, -64
  %m2_c0 = call i32 @llvm.smax.i32(i32 %m2_r2, i32 32832)
  %m2_f = call i32 @llvm.smin.i32(i32 %m2_c0, i32 98240)
  %m4_lt = icmp slt i32 %m4, 0
  %m4_s = zext i1 %m4_lt to i32
  %m4_r0 = add i32 %m4, 32
  %m4_r1 = sub i32 %m4_r0, %m4_s
  %m4_r2 = and i32 %m4_r1, -64
  %m4_c0 = call i32 @llvm.smax.i32(i32 %m4_r2, i32 -32704)
  %m4_f = call i32 @llvm.smin.i32(i32 %m4_c0, i32 32704)
  store i32 %m2_f, ptr %ep2, align 4
  store i32 %m4_f, ptr %ep4, align 4
  ret i1 true
}

define internal void @avm_v15_sub8x8_mc_uv_8bit(
    ptr %ictx, ptr %su_dst, ptr %sv_dst, i32 %suv_str,
    i32 %uvs, i32 %uv_w, i32 %uv_h,
    i32 %cbx_mi, i32 %cby_mi, i32 %cw4_in, i32 %ch4_in) {
entry:
  %mask = alloca [16 x i32], align 4
  call void @llvm.memset.p0.i64(ptr align 4 %mask, i8 0, i64 64, i1 false)
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_mig = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %mig = load ptr, ptr %p_mig, align 8
  %cw4_0 = call i32 @llvm.smax.i32(i32 %cw4_in, i32 1)
  %cw4   = call i32 @llvm.smin.i32(i32 %cw4_0, i32 16)
  %ch4_0 = call i32 @llvm.smax.i32(i32 %ch4_in, i32 1)
  %ch4   = call i32 @llvm.smin.i32(i32 %ch4_0, i32 16)
  %mir_m1 = sub i32 %mir, 1
  %mic_m1 = sub i32 %mic, 1
  %mic64  = zext i32 %mic to i64
  br label %y_lp

y_lp:
  %y = phi i32 [ 0, %entry ], [ %y_n, %y_next ]
  %y_done = icmp sge i32 %y, %ch4
  br i1 %y_done, label %exit, label %y_body

y_body:
  %y64 = zext i32 %y to i64
  %p_my = getelementptr inbounds [16 x i32], ptr %mask, i64 0, i64 %y64
  br label %x_lp

x_lp:
  %x = phi i32 [ 0, %y_body ], [ %x_n, %x_next ]
  %x_done = icmp sge i32 %x, %cw4
  br i1 %x_done, label %y_next, label %x_body

x_body:
  %mr = load i32, ptr %p_my, align 4
  %bit = shl i32 1, %x
  %masked = and i32 %mr, %bit
  %is_set = icmp ne i32 %masked, 0
  br i1 %is_set, label %x_next, label %do_sub

do_sub:
  %ry0 = add i32 %cby_mi, %y
  %ry1 = call i32 @llvm.smax.i32(i32 %ry0, i32 0)
  %ry  = call i32 @llvm.smin.i32(i32 %ry1, i32 %mir_m1)
  %rx0 = add i32 %cbx_mi, %x
  %rx1 = call i32 @llvm.smax.i32(i32 %rx0, i32 0)
  %rx  = call i32 @llvm.smin.i32(i32 %rx1, i32 %mic_m1)
  %ry64 = zext i32 %ry to i64
  %rx64 = zext i32 %rx to i64
  %moff0 = mul i64 %ry64, %mic64
  %moff  = add i64 %moff0, %rx64
  %p_cell = getelementptr inbounds i64, ptr %mig, i64 %moff
  %cell = load i64, ptr %p_cell, align 8
  %w0 = trunc i64 %cell to i32
  %cell_hi = lshr i64 %cell, 32
  %w1 = trunc i64 %cell_hi to i32
  %sw4_sh = lshr i32 %w0, 16
  %sw4_r  = and i32 %sw4_sh, 63
  %sh4_sh = lshr i32 %w0, 24
  %sh4_r  = and i32 %sh4_sh, 63
  %rem_x  = sub i32 %cw4, %x
  %rem_y  = sub i32 %ch4, %y
  %sw4_0  = call i32 @llvm.smax.i32(i32 %sw4_r, i32 1)
  %sw4    = call i32 @llvm.smin.i32(i32 %sw4_0, i32 %rem_x)
  %sh4_0  = call i32 @llvm.smax.i32(i32 %sh4_r, i32 1)
  %sh4    = call i32 @llvm.smin.i32(i32 %sh4_0, i32 %rem_y)
  %ref_sh = lshr i32 %w0, 2
  %ref    = and i32 %ref_sh, 7
  %if_sh  = lshr i32 %w0, 8
  %ifilt  = and i32 %if_sh, 3
  %s8_r0  = and i32 %ry, 15
  %s8_c0  = and i32 %rx, 15
  %s8_r4  = shl i32 %s8_r0, 4
  %s8_ix  = or i32 %s8_r4, %s8_c0
  %s8_ix6 = zext i32 %s8_ix to i64
  %p_s8mv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 159, i64 %s8_ix6
  %orig_w1 = load i32, ptr %p_s8mv, align 4
  %mvr16  = trunc i32 %orig_w1 to i16
  %mvr    = sext i16 %mvr16 to i32
  %mvc    = ashr i32 %orig_w1, 16
  %ref64  = zext i32 %ref to i64
  %p_slot = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %ref64
  %slot   = load i32, ptr %p_slot, align 4
  %slot64 = zext i32 %slot to i64
  %p_ru   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %slot64
  %p_rv   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %slot64
  %ru     = load ptr, ptr %p_ru, align 8
  %rv     = load ptr, ptr %p_rv, align 8
  %dx     = shl i32 %x, 1
  %dy     = shl i32 %y, 1
  %doff0  = mul i32 %dy, %suv_str
  %doff   = add i32 %doff0, %dx
  %doff64 = sext i32 %doff to i64
  %du     = getelementptr inbounds i8, ptr %su_dst, i64 %doff64
  %dv     = getelementptr inbounds i8, ptr %sv_dst, i64 %doff64
  %mc_x0  = add i32 %cbx_mi, %x
  %mc_y0  = add i32 %cby_mi, %y
  %mc_x   = shl i32 %mc_x0, 1
  %mc_y   = shl i32 %mc_y0, 1
  %mc_w   = shl i32 %sw4, 1
  %mc_h   = shl i32 %sh4, 1
  call void @avm_v15_mc_8bit(ptr %ru, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %du, i32 %suv_str, i32 %mc_w, i32 %mc_h, i32 %mc_x, i32 %mc_y, i32 %mvr, i32 %mvc, i32 %ifilt)
  call void @avm_v15_mc_8bit(ptr %rv, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %dv, i32 %suv_str, i32 %mc_w, i32 %mc_h, i32 %mc_x, i32 %mc_y, i32 %mvr, i32 %mvc, i32 %ifilt)
  %m_sh   = shl i32 1, %sw4
  %m_sub  = sub i32 %m_sh, 1
  %m2     = shl i32 %m_sub, %x
  %yy_end = add i32 %y, %sh4
  br label %msk_lp

msk_lp:
  %yy = phi i32 [ %y, %do_sub ], [ %yy_n, %msk_body ]
  %yy_done = icmp sge i32 %yy, %yy_end
  br i1 %yy_done, label %x_next, label %msk_body

msk_body:
  %yy64 = zext i32 %yy to i64
  %p_myy = getelementptr inbounds [16 x i32], ptr %mask, i64 0, i64 %yy64
  %myy0 = load i32, ptr %p_myy, align 4
  %myy1 = or i32 %myy0, %m2
  store i32 %myy1, ptr %p_myy, align 4
  %yy_n = add nuw nsw i32 %yy, 1
  br label %msk_lp

x_next:
  %x_n = add nuw nsw i32 %x, 1
  br label %x_lp

y_next:
  %y_n = add nuw nsw i32 %y, 1
  br label %y_lp

exit:
  ret void
}

define internal void @avm_v15_clear_ibc_edge_ctx(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %pm, i1 %has_chroma, i32 %c_uv_c, i32 %c_uv_r, i32 %cbw4_u, i32 %cbh4_u) {
entry:
  %bw64 = zext i32 %bw_mi to i64
  %ac64 = sext i32 %mi_col to i64
  %pa_ym = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 30, i64 %ac64
  %pa_fm = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 79, i64 %ac64
  call void @llvm.memset.p0.i64(ptr align 1 %pa_ym, i8 0, i64 %bw64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %pa_fm, i8 0, i64 %bw64, i1 false)
  br label %l_lp
l_lp:
  %li = phi i32 [ 0, %entry ], [ %li_n, %l_lp ]
  %lr0 = add i32 %mi_row, %li
  %lr  = and i32 %lr0, 63
  %lr64 = zext i32 %lr to i64
  %pl_ym = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 31, i64 %lr64
  %pl_fm = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 80, i64 %lr64
  store i8 0, ptr %pl_ym, align 1
  store i8 0, ptr %pl_fm, align 1
  %li_n = add nuw nsw i32 %li, 1
  %l_done = icmp sge i32 %li_n, %bh_mi
  br i1 %l_done, label %chk_chroma, label %l_lp

chk_chroma:
  br i1 %has_chroma, label %clr_cfl, label %chk_pm

clr_cfl:
  %cbw64 = zext i32 %cbw4_u to i64
  %cuvc64 = sext i32 %c_uv_c to i64
  %pa_cfl = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 61, i64 %cuvc64
  call void @llvm.memset.p0.i64(ptr align 1 %pa_cfl, i8 0, i64 %cbw64, i1 false)
  br label %cfl_l_lp

cfl_l_lp:
  %ci = phi i32 [ 0, %clr_cfl ], [ %ci_n, %cfl_l_lp ]
  %cr0 = add i32 %c_uv_r, %ci
  %cr  = and i32 %cr0, 63
  %cr64 = zext i32 %cr to i64
  %pl_cfl = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 62, i64 %cr64
  store i8 0, ptr %pl_cfl, align 1
  %ci_n = add nuw nsw i32 %ci, 1
  %cfl_done = icmp sge i32 %ci_n, %cbh4_u
  br i1 %cfl_done, label %chk_pm, label %cfl_l_lp

chk_pm:
  %is_yonly = icmp eq i32 %pm, 1
  br i1 %is_yonly, label %clr_sdp_y, label %exit

clr_sdp_y:
  %dy = phi i32 [ 0, %chk_pm ], [ %dy_n, %clr_sdp_y ]
  %ry0 = add i32 %mi_row, %dy
  %ry  = and i32 %ry0, 15
  %ry_sh = shl i32 %ry, 4
  %cx0 = and i32 %mi_col, 15
  %idx = add i32 %ry_sh, %cx0
  %idx64 = zext i32 %idx to i64
  %p_ldm = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 98, i64 %idx64
  %p_lfm = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 99, i64 %idx64
  call void @llvm.memset.p0.i64(ptr align 1 %p_ldm, i8 -1, i64 %bw64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %p_lfm, i8 0, i64 %bw64, i1 false)
  %dy_n = add nuw nsw i32 %dy, 1
  %dy_done = icmp sge i32 %dy_n, %bh_mi
  br i1 %dy_done, label %exit, label %clr_sdp_y

exit:
  ret void
}

define internal void @avm_inter_decode_txb_yuv(
    ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_u, i32 %bw_sh, i32 %bh_sh,
    i32 %skip_tx_f, i32 %tx_part, i32 %tx_v_sh, i32 %tx_h_sh,
    i1 %has_chroma, i1 %cbs_si_gt0, i32 %cr_c, i32 %cc_c, i32 %c_bwsh, i32 %c_bhsh,
    ptr %sy_dst, ptr %su_dst, ptr %sv_dst, i32 %sy_str, i32 %suv_str,
    i1 %sy_inb, i1 %suv_inb, ptr %blk_y, ptr %blk_u, ptr %blk_v, i32 %allow_ddt) {
entry:
  %dq = alloca [4096 x i32], align 16
  %dq_v = alloca [1024 x i32], align 16
  %sub_y_hv0 = alloca i32, align 4
  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_h = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_ys = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %p_uvs = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %p_cy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %p_cu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %p_cv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %fw = load i32, ptr %p_w, align 4
  %fh = load i32, ptr %p_h, align 4
  %ys = load i32, ptr %p_ys, align 4
  %uvs = load i32, ptr %p_uvs, align 4
  %cy = load ptr, ptr %p_cy, align 8
  %cu = load ptr, ptr %p_cu, align 8
  %cv = load ptr, ptr %p_cv, align 8
  %cw_f = add i32 %fw, 1
  %uv_w = ashr i32 %cw_f, 1
  %ch_f = add i32 %fh, 1
  %uv_h = ashr i32 %ch_f, 1
  %bw_mi = shl i32 1, %bw_sh
  %bh_mi = shl i32 1, %bh_sh
  %bw_s  = shl i32 4, %bw_sh
  %bh_s  = shl i32 4, %bh_sh
  %bx = shl i32 %mi_col, 2
  %by = shl i32 %mi_row, 2
  %is_rect_s = icmp ne i32 %bw_sh, %bh_sh
  %c_is_rect = icmp ne i32 %c_bwsh, %c_bhsh
  %cbw = shl i32 4, %c_bwsh
  %cbh = shl i32 4, %c_bhsh
  %cbx_d = ashr i32 %bx, 1
  %cby_d = ashr i32 %by, 1
  %cbx_c = shl i32 %cc_c, 2
  %cby_c = shl i32 %cr_c, 2
  %cbx = select i1 %cbs_si_gt0, i32 %cbx_c, i32 %cbx_d
  %cby = select i1 %cbs_si_gt0, i32 %cby_c, i32 %cby_d
  %cr_d = ashr i32 %mi_row, 1
  %cc_d = ashr i32 %mi_col, 1
  %cr   = select i1 %cbs_si_gt0, i32 %cr_c, i32 %cr_d
  %cc   = select i1 %cbs_si_gt0, i32 %cc_c, i32 %cc_d
  %is_sk = icmp ne i32 %skip_tx_f, 0
  br i1 %is_sk, label %do_skip_ent, label %do_txb

do_skip_ent:
  call void @avm_v15_clear_txb_ent_wh(ptr %core, i32 0, i32 %mi_row, i32 %mi_col, i32 %bw_sh, i32 %bh_sh)
  br i1 %has_chroma, label %do_skip_ent_uv, label %write_out
do_skip_ent_uv:
  call void @avm_v15_clear_txb_ent_wh(ptr %core, i32 1, i32 %cr, i32 %cc, i32 %c_bwsh, i32 %c_bhsh)
  call void @avm_v15_clear_txb_ent_wh(ptr %core, i32 2, i32 %cr, i32 %cc, i32 %c_bwsh, i32 %c_bhsh)
  br label %write_out

do_txb:
  %cpk_0 = shl i32 %c_bwsh, 4
  %cpk_1 = or i32 %cpk_0, %c_bhsh
  %cpk_r = or i32 %cpk_1, 256
  %ctx_i = select i1 %c_is_rect, i32 %cpk_r, i32 %c_bwsh
  %p_itx = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %has_sub_tp = icmp ne i32 %tx_part, 0
  br i1 %has_sub_tp, label %do_sub_txb, label %do_full_txb

do_sub_txb:
  %stw_sh = sub i32 %bw_sh, %tx_v_sh
  %sth_sh = sub i32 %bh_sh, %tx_h_sh
  %stw_mi = shl i32 1, %stw_sh
  %sth_mi = shl i32 1, %sth_sh
  %st_rect = icmp ne i32 %stw_sh, %sth_sh
  %st_pk0  = shl i32 %stw_sh, 4
  %st_pk1  = or i32 %st_pk0, %sth_sh
  %st_pkr  = or i32 %st_pk1, 256
  %st_ytx  = select i1 %st_rect, i32 %st_pkr, i32 %stw_sh
  %p_hv_stx = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 67
  store i32 0, ptr %sub_y_hv0, align 4
  %is_hv5 = icmp sge i32 %tx_part, 6
  br i1 %is_hv5, label %hv5_loop, label %sub_y_loop

hv5_loop:
  %hv5_i = phi i32 [ 0, %do_sub_txb ], [ %hv5_in, %hv5_next ]
  %hv5_done = icmp sge i32 %hv5_i, 5
  br i1 %hv5_done, label %sub_txb_done, label %hv5_prep
hv5_prep:
  %is_h5 = icmp eq i32 %tx_part, 6
  %hv5_i1 = icmp eq i32 %hv5_i, 1
  %hv5_i2 = icmp eq i32 %hv5_i, 2
  %hv5_i3 = icmp eq i32 %hv5_i, 3
  %hv5_i4 = icmp eq i32 %hv5_i, 4
  %sw_3 = mul i32 %stw_mi, 3
  %sh_3 = mul i32 %sth_mi, 3
  %h5_14 = or i1 %hv5_i1, %hv5_i4
  %h5_dx = select i1 %h5_14, i32 %stw_mi, i32 0
  %h5_34 = or i1 %hv5_i3, %hv5_i4
  %h5_dy0 = select i1 %hv5_i2, i32 %sth_mi, i32 0
  %h5_dy  = select i1 %h5_34, i32 %sh_3, i32 %h5_dy0
  %v5_dx0 = select i1 %hv5_i2, i32 %stw_mi, i32 0
  %v5_dx  = select i1 %h5_34, i32 %sw_3, i32 %v5_dx0
  %v5_dy  = select i1 %h5_14, i32 %sth_mi, i32 0
  %hv5_dx = select i1 %is_h5, i32 %h5_dx, i32 %v5_dx
  %hv5_dy = select i1 %is_h5, i32 %h5_dy, i32 %v5_dy
  %h5_w_big = add i32 %stw_sh, 1
  %h5_h_big = add i32 %sth_sh, 1
  %hv5_wsh = select i1 %hv5_i2, i32 %h5_w_big, i32 %stw_sh
  %hv5_hsh = select i1 %hv5_i2, i32 %h5_h_big, i32 %sth_sh
  %hv5_row = add i32 %mi_row, %hv5_dy
  %hv5_col = add i32 %mi_col, %hv5_dx
  %hv5_roob = icmp sge i32 %hv5_row, %mir
  %hv5_coob = icmp sge i32 %hv5_col, %mic
  %hv5_oob  = or i1 %hv5_roob, %hv5_coob
  br i1 %hv5_oob, label %hv5_next, label %hv5_body
hv5_body:
  %hv5_rect = icmp ne i32 %hv5_wsh, %hv5_hsh
  %hv5_pk0  = shl i32 %hv5_wsh, 4
  %hv5_pk1  = or i32 %hv5_pk0, %hv5_hsh
  %hv5_pkr  = or i32 %hv5_pk1, 256
  %hv5_ytx  = select i1 %hv5_rect, i32 %hv5_pkr, i32 %hv5_wsh
  %hv5_eyr  = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 0, i32 %hv5_row, i32 %hv5_col, i32 %hv5_ytx, ptr %dq, i32 3, ptr %p_itx)
  %hv5_is0  = icmp eq i32 %hv5_i, 0
  br i1 %hv5_is0, label %hv5_save_hv, label %hv5_after_hv
hv5_save_hv:
  %hv5_hvv = load i32, ptr %p_hv_stx, align 4
  store i32 %hv5_hvv, ptr %sub_y_hv0, align 4
  br label %hv5_after_hv
hv5_after_hv:
  %hv5_ey   = and i32 %hv5_eyr, 65535
  %hv5_eyid = lshr i32 %hv5_eyr, 16
  %hv5_hy   = icmp sgt i32 %hv5_ey, 0
  br i1 %hv5_hy, label %hv5_itx, label %hv5_next
hv5_itx:
  %hv5_py  = shl i32 %hv5_dy, 2
  %hv5_px  = shl i32 %hv5_dx, 2
  %hv5_do0 = mul i32 %hv5_py, %sy_str
  %hv5_do  = add i32 %hv5_do0, %hv5_px
  %hv5_do64 = sext i32 %hv5_do to i64
  %hv5_dst = getelementptr inbounds i8, ptr %sy_dst, i64 %hv5_do64
  br i1 %hv5_rect, label %hv5_itx_rect, label %hv5_itx_sq
hv5_itx_rect:
  call void @avm_inter_itx2d_wh_add_8bit(ptr %ictx, ptr %core, ptr %dq, ptr %hv5_dst, i32 %sy_str, i32 %hv5_wsh, i32 %hv5_hsh, i32 %hv5_eyid, i32 %allow_ddt)
  br label %hv5_next
hv5_itx_sq:
  %hv5_uid = icmp ne i32 %hv5_eyid, 0
  br i1 %hv5_uid, label %hv5_idtx, label %hv5_idct
hv5_idtx:
  call void @avm_v15_idtx2d_add_8bit(ptr %dq, ptr %hv5_dst, i32 %sy_str, i32 %hv5_wsh)
  br label %hv5_next
hv5_idct:
  %hv5_hv0 = load i32, ptr %p_hv_stx, align 4
  %hv5_hv  = and i32 %hv5_hv0, 63
  %hv5_hvnz = icmp ne i32 %hv5_hv, 0
  br i1 %hv5_hvnz, label %hv5_itx_hv, label %hv5_itx_dct
hv5_itx_hv:
  %hv5_hh0 = and i32 %hv5_hv, 15
  %hv5_ht0 = lshr i32 %hv5_hv, 4
  %p_s18_h5 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_h5   = load i32, ptr %p_s18_h5, align 4
  %iddt_h5a = lshr i32 %s18_h5, 29
  %iddt_h5s = and i32 %iddt_h5a, 1
  %iddt_h5  = and i32 %iddt_h5s, %allow_ddt
  %hv5_hh   = call i32 @avm_map_ddt_1d(i32 %hv5_hh0, i32 %hv5_wsh, i32 %iddt_h5)
  %hv5_ht   = call i32 @avm_map_ddt_1d(i32 %hv5_ht0, i32 %hv5_wsh, i32 %iddt_h5)
  call void @avm_v15_itx2d_add_8bit(ptr %dq, ptr %hv5_dst, i32 %sy_str, i32 %hv5_wsh, i32 %hv5_hh, i32 %hv5_ht)
  br label %hv5_next
hv5_itx_dct:
  %hv5_ey1 = icmp eq i32 %hv5_ey, 1
  br i1 %hv5_ey1, label %hv5_dc, label %hv5_full
hv5_dc:
  %hv5_dc0 = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %hv5_dc0, ptr %hv5_dst, i32 %sy_str, i32 %hv5_wsh)
  br label %hv5_next
hv5_full:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %hv5_dst, i32 %sy_str, i32 %hv5_wsh)
  br label %hv5_next
hv5_next:
  %hv5_in = add i32 %hv5_i, 1
  br label %hv5_loop

sub_y_loop:
  %sty_mi = phi i32 [ 0, %do_sub_txb ], [ %sty_mi_n, %sub_y_next ]
  %sty_done = icmp sge i32 %sty_mi, %bh_mi
  br i1 %sty_done, label %sub_txb_done, label %sub_y_chk
sub_y_chk:
  %s_row = add i32 %mi_row, %sty_mi
  %s_roob = icmp sge i32 %s_row, %mir
  br i1 %s_roob, label %sub_txb_done, label %sub_x_loop
sub_x_loop:
  %stx_mi = phi i32 [ 0, %sub_y_chk ], [ %stx_mi_n, %sub_x_next ]
  %stx_done = icmp sge i32 %stx_mi, %bw_mi
  br i1 %stx_done, label %sub_y_next, label %sub_x_chk
sub_x_chk:
  %s_col = add i32 %mi_col, %stx_mi
  %s_coob = icmp sge i32 %s_col, %mic
  br i1 %s_coob, label %sub_y_next, label %sub_x_body
sub_x_body:
  %sey_r = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 0, i32 %s_row, i32 %s_col, i32 %st_ytx, ptr %dq, i32 3, ptr %p_itx)
  %s_xy_or = or i32 %sty_mi, %stx_mi
  %s_is_tl = icmp eq i32 %s_xy_or, 0
  br i1 %s_is_tl, label %save_tl_hv, label %after_tl_hv
save_tl_hv:
  %tl_hv_v = load i32, ptr %p_hv_stx, align 4
  store i32 %tl_hv_v, ptr %sub_y_hv0, align 4
  br label %after_tl_hv
after_tl_hv:
  %sey   = and i32 %sey_r, 65535
  %sey_id = lshr i32 %sey_r, 16
  %s_hy  = icmp sgt i32 %sey, 0
  br i1 %s_hy, label %sub_x_itx, label %sub_x_next
sub_x_itx:
  %s_dy  = shl i32 %sty_mi, 2
  %s_dx  = shl i32 %stx_mi, 2
  %s_do0 = mul i32 %s_dy, %sy_str
  %s_do  = add i32 %s_do0, %s_dx
  %s_do64 = sext i32 %s_do to i64
  %s_dst = getelementptr inbounds i8, ptr %sy_dst, i64 %s_do64
  br i1 %st_rect, label %sub_itx_rect, label %sub_itx_sq
sub_itx_rect:
  call void @avm_inter_itx2d_wh_add_8bit(ptr %ictx, ptr %core, ptr %dq, ptr %s_dst, i32 %sy_str, i32 %stw_sh, i32 %sth_sh, i32 %sey_id, i32 %allow_ddt)
  br label %sub_x_next
sub_itx_sq:
  %s_uid = icmp ne i32 %sey_id, 0
  br i1 %s_uid, label %sub_idtx, label %sub_idct
sub_idtx:
  call void @avm_v15_idtx2d_add_8bit(ptr %dq, ptr %s_dst, i32 %sy_str, i32 %stw_sh)
  br label %sub_x_next
sub_idct:
  %shv_v0 = load i32, ptr %p_hv_stx, align 4
  %shv_v  = and i32 %shv_v0, 63
  %shv_nz = icmp ne i32 %shv_v, 0
  br i1 %shv_nz, label %sub_itx_hv, label %sub_itx_dct
sub_itx_hv:
  %shv_h0 = and i32 %shv_v, 15
  %shv_t0 = lshr i32 %shv_v, 4
  %p_s18_d0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_d0   = load i32, ptr %p_s18_d0, align 4
  %iddt_0a  = lshr i32 %s18_d0, 29
  %iddt_0s  = and i32 %iddt_0a, 1
  %iddt_0   = and i32 %iddt_0s, %allow_ddt
  %shv_h    = call i32 @avm_map_ddt_1d(i32 %shv_h0, i32 %stw_sh, i32 %iddt_0)
  %shv_t    = call i32 @avm_map_ddt_1d(i32 %shv_t0, i32 %stw_sh, i32 %iddt_0)
  call void @avm_v15_itx2d_add_8bit(ptr %dq, ptr %s_dst, i32 %sy_str, i32 %stw_sh, i32 %shv_h, i32 %shv_t)
  br label %sub_x_next
sub_itx_dct:
  %sey_1 = icmp eq i32 %sey, 1
  br i1 %sey_1, label %sub_itx_dc, label %sub_itx_full
sub_itx_dc:
  %sdc0 = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %sdc0, ptr %s_dst, i32 %sy_str, i32 %stw_sh)
  br label %sub_x_next
sub_itx_full:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %s_dst, i32 %sy_str, i32 %stw_sh)
  br label %sub_x_next
sub_x_next:
  %stx_mi_n = add i32 %stx_mi, %stw_mi
  br label %sub_x_loop
sub_y_next:
  %sty_mi_n = add i32 %sty_mi, %sth_mi
  br label %sub_y_loop
sub_txb_done:
  %rest_hv = load i32, ptr %sub_y_hv0, align 4
  store i32 %rest_hv, ptr %p_hv_stx, align 4
  br label %txb_u

do_full_txb:
  %ypk_0 = shl i32 %bw_sh, 4
  %ypk_1 = or i32 %ypk_0, %bh_sh
  %ypk_r = or i32 %ypk_1, 256
  %ytx_i = select i1 %is_rect_s, i32 %ypk_r, i32 %bsl_u
  %ey_raw = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 0, i32 %mi_row, i32 %mi_col, i32 %ytx_i, ptr %dq, i32 1, ptr %p_itx)
  %ey = and i32 %ey_raw, 65535
  %ey_idtx = lshr i32 %ey_raw, 16
  %hy = icmp sgt i32 %ey, 0
  br i1 %hy, label %chk_idtx_y, label %txb_u
chk_idtx_y:
  br i1 %is_rect_s, label %idct_y_rect, label %chk_idtx_y_sq
idct_y_rect:
  call void @avm_inter_itx2d_wh_add_8bit(ptr %ictx, ptr %core, ptr %dq, ptr %sy_dst, i32 %sy_str, i32 %bw_sh, i32 %bh_sh, i32 %ey_idtx, i32 %allow_ddt)
  br label %txb_u
chk_idtx_y_sq:
  %use_idtx = icmp ne i32 %ey_idtx, 0
  br i1 %use_idtx, label %idtx_y, label %idct_y
idtx_y:
  call void @avm_v15_idtx2d_add_8bit(ptr %dq, ptr %sy_dst, i32 %sy_str, i32 %bsl_u)
  br label %txb_u
idct_y:
  %p_hv_sy = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 67
  %hv_sy0  = load i32, ptr %p_hv_sy, align 4
  %hv_sy   = and i32 %hv_sy0, 63
  %hv_synz = icmp ne i32 %hv_sy, 0
  br i1 %hv_synz, label %idct_y_hv, label %idct_y_dct
idct_y_hv:
  %sy_th0 = and i32 %hv_sy, 15
  %sy_tv0 = lshr i32 %hv_sy, 4
  %p_s18_d1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_d1   = load i32, ptr %p_s18_d1, align 4
  %iddt_1a  = lshr i32 %s18_d1, 29
  %iddt_1s  = and i32 %iddt_1a, 1
  %iddt_1   = and i32 %iddt_1s, %allow_ddt
  %sy_th    = call i32 @avm_map_ddt_1d(i32 %sy_th0, i32 %bsl_u, i32 %iddt_1)
  %sy_tv    = call i32 @avm_map_ddt_1d(i32 %sy_tv0, i32 %bsl_u, i32 %iddt_1)
  call void @avm_v15_itx2d_add_8bit(ptr %dq, ptr %sy_dst, i32 %sy_str, i32 %bsl_u, i32 %sy_th, i32 %sy_tv)
  br label %txb_u
idct_y_dct:
  %ey_dc = icmp eq i32 %ey, 1
  br i1 %ey_dc, label %idct_y_dc, label %idct_y_full
idct_y_dc:
  %ydc0 = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %ydc0, ptr %sy_dst, i32 %sy_str, i32 %bsl_u)
  br label %txb_u
idct_y_full:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %sy_dst, i32 %sy_str, i32 %bsl_u)
  br label %txb_u

txb_u:
  br i1 %has_chroma, label %txb_u_go, label %write_out
txb_u_go:
  %eu = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 1, i32 %cr, i32 %cc, i32 %ctx_i, ptr %dq, i32 1, ptr null)
  %p_hv_su = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 67
  %hv_su0  = load i32, ptr %p_hv_su, align 4
  %f88_u = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 88
  %cctx_raw = load i32, ptr %f88_u, align 4
  %p_f75_cc = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 75
  %f75_cc   = load i32, ptr %p_f75_cc, align 4
  %cc_en_b  = and i32 %f75_cc, 64
  %cc_en    = icmp ne i32 %cc_en_b, 0
  %eu_cnt0  = and i32 %eu, 65535
  %eu_idtx  = lshr i32 %eu, 16
  %eu_pos0  = icmp sgt i32 %eu_cnt0, 0
  %cc_ok0   = and i1 %cc_en, %eu_pos0
  %cctx_type = select i1 %cc_ok0, i32 %cctx_raw, i32 0
  %ev = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 2, i32 %cr, i32 %cc, i32 %ctx_i, ptr %dq_v, i32 1, ptr null)
  %p_hv_sv = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 67
  %hv_sv0  = load i32, ptr %p_hv_sv, align 4
  %ev_cnt0  = and i32 %ev, 65535
  %ev_idtx  = lshr i32 %ev, 16
  %has_cctx_uv = icmp ne i32 %cctx_type, 0
  br i1 %has_cctx_uv, label %do_cctx_uv, label %after_cctx_uv
do_cctx_uv:
  %cc_sw = call i32 @llvm.smin.i32(i32 %cbw, i32 32)
  %cc_sh = call i32 @llvm.smin.i32(i32 %cbh, i32 32)
  %cc_sz = mul i32 %cc_sw, %cc_sh
  %ev_ez = icmp eq i32 %ev_cnt0, 0
  br i1 %ev_ez, label %zero_dqv_uv, label %call_cctx_uv
zero_dqv_uv:
  %cc_sz_b = shl i32 %cc_sz, 2
  %cc_sz_b64 = zext i32 %cc_sz_b to i64
  call void @llvm.memset.p0.i64(ptr align 4 %dq_v, i8 0, i64 %cc_sz_b64, i1 false)
  br label %call_cctx_uv
call_cctx_uv:
  call void @avm_v15_cctx_8bit(ptr %dq, ptr %dq_v, i32 %cctx_type, i32 %cc_sz)
  %uv_max_eob = call i32 @llvm.smax.i32(i32 %eu_cnt0, i32 %ev_cnt0)
  br label %after_cctx_uv
after_cctx_uv:
  %eu_nz_cnt = phi i32 [ %eu_cnt0, %txb_u_go ], [ %uv_max_eob, %call_cctx_uv ]
  %ev_nz_cnt = phi i32 [ %ev_cnt0, %txb_u_go ], [ %uv_max_eob, %call_cctx_uv ]
  %hu = icmp sgt i32 %eu_nz_cnt, 0
  br i1 %hu, label %idct_u_chk, label %txb_v
idct_u_chk:
  br i1 %c_is_rect, label %idct_u_rect, label %idct_u
idct_u_rect:
  call void @avm_inter_itx2d_wh_add_8bit(ptr %ictx, ptr %core, ptr %dq, ptr %su_dst, i32 %suv_str, i32 %c_bwsh, i32 %c_bhsh, i32 %eu_idtx, i32 %allow_ddt)
  br label %txb_v
idct_u:
  %eu_is_idtx = icmp ne i32 %eu_idtx, 0
  br i1 %eu_is_idtx, label %idtx_u, label %idct_u_chk_hv
idtx_u:
  call void @avm_v15_idtx2d_add_8bit(ptr %dq, ptr %su_dst, i32 %suv_str, i32 %c_bwsh)
  br label %txb_v
idct_u_chk_hv:
  %hv_su   = and i32 %hv_su0, 63
  %hv_sunz = icmp ne i32 %hv_su, 0
  br i1 %hv_sunz, label %idct_u_hv, label %idct_u_dct
idct_u_hv:
  %su_th0 = and i32 %hv_su, 15
  %su_tv0 = lshr i32 %hv_su, 4
  %p_s18_d2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_d2   = load i32, ptr %p_s18_d2, align 4
  %iddt_2a  = lshr i32 %s18_d2, 29
  %iddt_2s  = and i32 %iddt_2a, 1
  %iddt_2   = and i32 %iddt_2s, %allow_ddt
  %su_th    = call i32 @avm_map_ddt_1d(i32 %su_th0, i32 %c_bwsh, i32 %iddt_2)
  %su_tv    = call i32 @avm_map_ddt_1d(i32 %su_tv0, i32 %c_bwsh, i32 %iddt_2)
  call void @avm_v15_itx2d_add_8bit(ptr %dq, ptr %su_dst, i32 %suv_str, i32 %c_bwsh, i32 %su_th, i32 %su_tv)
  br label %txb_v
idct_u_dct:
  %eu_dc = icmp eq i32 %eu_nz_cnt, 1
  br i1 %eu_dc, label %idct_u_dc, label %idct_u_full
idct_u_dc:
  %udc0 = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %udc0, ptr %su_dst, i32 %suv_str, i32 %c_bwsh)
  br label %txb_v
idct_u_full:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %su_dst, i32 %suv_str, i32 %c_bwsh)
  br label %txb_v
txb_v:
  %hv = icmp sgt i32 %ev_nz_cnt, 0
  br i1 %hv, label %idct_v_chk, label %write_out
idct_v_chk:
  br i1 %c_is_rect, label %idct_v_rect, label %idct_v
idct_v_rect:
  call void @avm_inter_itx2d_wh_add_8bit(ptr %ictx, ptr %core, ptr %dq_v, ptr %sv_dst, i32 %suv_str, i32 %c_bwsh, i32 %c_bhsh, i32 %ev_idtx, i32 %allow_ddt)
  br label %write_out
idct_v:
  %ev_is_idtx = icmp ne i32 %ev_idtx, 0
  br i1 %ev_is_idtx, label %idtx_v, label %idct_v_chk_hv
idtx_v:
  call void @avm_v15_idtx2d_add_8bit(ptr %dq_v, ptr %sv_dst, i32 %suv_str, i32 %c_bwsh)
  br label %write_out
idct_v_chk_hv:
  %hv_sv   = and i32 %hv_sv0, 63
  %hv_svnz = icmp ne i32 %hv_sv, 0
  br i1 %hv_svnz, label %idct_v_hv, label %idct_v_dct
idct_v_hv:
  %sv_th0 = and i32 %hv_sv, 15
  %sv_tv0 = lshr i32 %hv_sv, 4
  %p_s18_d3 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_d3   = load i32, ptr %p_s18_d3, align 4
  %iddt_3a  = lshr i32 %s18_d3, 29
  %iddt_3s  = and i32 %iddt_3a, 1
  %iddt_3   = and i32 %iddt_3s, %allow_ddt
  %sv_th    = call i32 @avm_map_ddt_1d(i32 %sv_th0, i32 %c_bwsh, i32 %iddt_3)
  %sv_tv    = call i32 @avm_map_ddt_1d(i32 %sv_tv0, i32 %c_bwsh, i32 %iddt_3)
  call void @avm_v15_itx2d_add_8bit(ptr %dq_v, ptr %sv_dst, i32 %suv_str, i32 %c_bwsh, i32 %sv_th, i32 %sv_tv)
  br label %write_out
idct_v_dct:
  %ev_dc = icmp eq i32 %ev_nz_cnt, 1
  br i1 %ev_dc, label %idct_v_dc, label %idct_v_full
idct_v_dc:
  %vdc0 = load i32, ptr %dq_v, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %vdc0, ptr %sv_dst, i32 %suv_str, i32 %c_bwsh)
  br label %write_out
idct_v_full:
  call void @avm_v15_idct2d_add_8bit(ptr %dq_v, ptr %sv_dst, i32 %suv_str, i32 %c_bwsh)
  br label %write_out

write_out:
  call void @avm_v15_mark_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @avm_v15_clear_fm_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  br i1 %sy_inb, label %wo_uv, label %wo_y_slow
wo_y_slow:
  call void @avm_inter_copy_clipped(ptr %cy, i32 %ys, ptr %blk_y, i32 %bw_s, i32 %bw_s, i32 %bh_s, i32 %bx, i32 %by, i32 %fw, i32 %fh)
  br label %wo_uv
wo_uv:
  br i1 %has_chroma, label %wo_uv_chk, label %wo_ret
wo_uv_chk:
  br i1 %suv_inb, label %wo_ret, label %wo_uv_slow
wo_uv_slow:
  call void @avm_inter_copy_clipped(ptr %cu, i32 %uvs, ptr %blk_u, i32 %cbw, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %uv_w, i32 %uv_h)
  call void @avm_inter_copy_clipped(ptr %cv, i32 %uvs, ptr %blk_v, i32 %cbw, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %uv_w, i32 %uv_h)
  br label %wo_ret
wo_ret:
  ret void
}

define internal void @avm_v15_decode_intra_or_ibc(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl, i32 %is_intra_in_inter) {
entry:
  %blk_y = alloca [4096 x i8], align 16
  %blk_u = alloca [4096 x i8], align 16
  %blk_v = alloca [4096 x i8], align 16
  %stk_r = alloca [8 x i32], align 4
  %stk_c = alloca [8 x i32], align 4
  %mvd_r = alloca i32, align 4
  %mvd_c = alloca i32, align 4
  %bawp_ay = alloca i32, align 4

  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %bsl_u = and i32 %bsl, 255
  %rect_i = lshr i32 %bsl, 8
  %bsl_m1 = sub i32 %bsl_u, 1
  %bsl_m2 = sub i32 %bsl_u, 2
  %bsl_m3 = sub i32 %bsl_u, 3
  %is_ri1 = icmp eq i32 %rect_i, 1
  %is_ri2 = icmp eq i32 %rect_i, 2
  %is_ri3 = icmp eq i32 %rect_i, 3
  %is_ri4 = icmp eq i32 %rect_i, 4
  %is_ri5 = icmp eq i32 %rect_i, 5
  %is_ri6 = icmp eq i32 %rect_i, 6
  %bw_sh0 = select i1 %is_ri2, i32 %bsl_m1, i32 %bsl_u
  %bw_sh1 = select i1 %is_ri4, i32 %bsl_m2, i32 %bw_sh0
  %bw_sh  = select i1 %is_ri6, i32 %bsl_m3, i32 %bw_sh1
  %bh_sh0 = select i1 %is_ri1, i32 %bsl_m1, i32 %bsl_u
  %bh_sh1 = select i1 %is_ri3, i32 %bsl_m2, i32 %bh_sh0
  %bh_sh  = select i1 %is_ri5, i32 %bsl_m3, i32 %bh_sh1
  %bw_mi = shl i32 1, %bw_sh
  %bh_mi = shl i32 1, %bh_sh

  %p_ibc_cfg = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 160
  %ibc_cfg   = load i32, ptr %p_ibc_cfg, align 4
  %ibc_en0   = and i32 %ibc_cfg, 1
  %ibc_en    = icmp ne i32 %ibc_en0, 0
  %min_mi    = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %lt16_mi   = icmp slt i32 %min_mi, 16
  %p_ftype   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 16
  %ftype     = load i32, ptr %p_ftype, align 4
  %is_if     = icmp ne i32 %ftype, 0
  %p_pm      = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 101
  %pm        = load i32, ptr %p_pm, align 4
  %pm_nz     = icmp ne i32 %pm, 0
  %not_uv_only = icmp ne i32 %pm, 2
  %in_ireg   = and i1 %is_if, %pm_nz
  %not_ireg  = xor i1 %in_ireg, true
  %chk0      = and i1 %ibc_en, %lt16_mi
  %chk1      = and i1 %chk0, %not_ireg
  %eligible  = and i1 %chk1, %not_uv_only
  br i1 %eligible, label %chk_nb_ibc, label %do_normal_intra

chk_nb_ibc:
  %p_upd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 28
  %upd   = load i32, ptr %p_upd, align 4
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir   = load i32, ptr %p_mir, align 4
  %mic   = load i32, ptr %p_mic, align 4
  %p_tcs = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 107
  %tcs   = load i32, ptr %p_tcs, align 4
  %p_sbm = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %sbm   = load i32, ptr %p_sbm, align 4
  %have_l = icmp sgt i32 %mi_col, %tcs
  %r_mod_sb = and i32 %mi_row, %sbm
  %have_t_sb = icmp ne i32 %r_mod_sb, 0
  %rem_w4 = sub i32 %mic, %mi_col
  %rem_h4 = sub i32 %mir, %mi_row
  %w4 = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %rem_w4)
  %h4 = call i32 @llvm.smin.i32(i32 %bh_mi, i32 %rem_h4)
  %eq_bh = icmp eq i32 %bh_mi, %h4
  %eq_bw = icmp eq i32 %bw_mi, %w4
  %cm1 = sub i32 %mi_col, 1
  %rm1 = sub i32 %mi_row, 1
  %r_bot = add i32 %mi_row, %bh_mi
  %r_bot_m1 = sub i32 %r_bot, 1
  %c_rgt = add i32 %mi_col, %bw_mi
  %c_rgt_m1 = sub i32 %c_rgt, 1

  ; Exact dav2d/src/decode.c:1883-1907 nb[0..1]
  %take_lb = and i1 %have_l, %eq_bh
  br i1 %take_lb, label %ld_nb_lb, label %chk_nb_tr
ld_nb_lb:
  %p_nblb = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot_m1, i32 %cm1)
  %fl_lb  = load i32, ptr %p_nblb, align 4
  br label %chk_nb_tr
chk_nb_tr:
  %nb0_0 = phi i32 [ 0, %chk_nb_ibc ], [ %fl_lb, %ld_nb_lb ]
  %idx0  = phi i32 [ 0, %chk_nb_ibc ], [ 1, %ld_nb_lb ]
  %take_tr = and i1 %have_t_sb, %eq_bw
  br i1 %take_tr, label %ld_nb_tr, label %chk_nb_lt
ld_nb_tr:
  %p_nbtr = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %c_rgt_m1)
  %fl_tr  = load i32, ptr %p_nbtr, align 4
  %tr_i0  = icmp eq i32 %idx0, 0
  %nb0_1  = select i1 %tr_i0, i32 %fl_tr, i32 %nb0_0
  %nb1_1  = select i1 %tr_i0, i32 0, i32 %fl_tr
  %idx1   = add i32 %idx0, 1
  br label %chk_nb_lt
chk_nb_lt:
  %nb0_2 = phi i32 [ %nb0_0, %chk_nb_tr ], [ %nb0_1, %ld_nb_tr ]
  %nb1_2 = phi i32 [ 0, %chk_nb_tr ], [ %nb1_1, %ld_nb_tr ]
  %idx2  = phi i32 [ %idx0, %chk_nb_tr ], [ %idx1, %ld_nb_tr ]
  %lt2_2 = icmp slt i32 %idx2, 2
  %take_lt = and i1 %have_l, %lt2_2
  br i1 %take_lt, label %ld_nb_lt, label %chk_nb_tl
ld_nb_lt:
  %p_nblt = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm1)
  %fl_lt  = load i32, ptr %p_nblt, align 4
  %lt_i0  = icmp eq i32 %idx2, 0
  %nb0_3  = select i1 %lt_i0, i32 %fl_lt, i32 %nb0_2
  %nb1_3  = select i1 %lt_i0, i32 %nb1_2, i32 %fl_lt
  %idx3   = add i32 %idx2, 1
  br label %chk_nb_tl
chk_nb_tl:
  %nb0_4 = phi i32 [ %nb0_2, %chk_nb_lt ], [ %nb0_3, %ld_nb_lt ]
  %nb1_4 = phi i32 [ %nb1_2, %chk_nb_lt ], [ %nb1_3, %ld_nb_lt ]
  %idx4  = phi i32 [ %idx2, %chk_nb_lt ], [ %idx3, %ld_nb_lt ]
  %lt2_4 = icmp slt i32 %idx4, 2
  %take_tl = and i1 %have_t_sb, %lt2_4
  br i1 %take_tl, label %ld_nb_tl, label %nb_ready
ld_nb_tl:
  %p_nbtl = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %mi_col)
  %fl_tl  = load i32, ptr %p_nbtl, align 4
  %tl_i0  = icmp eq i32 %idx4, 0
  %nb0_5  = select i1 %tl_i0, i32 %fl_tl, i32 %nb0_4
  %nb1_5  = select i1 %tl_i0, i32 %nb1_4, i32 %fl_tl
  br label %nb_ready
nb_ready:
  %nb0_fl = phi i32 [ %nb0_4, %chk_nb_tl ], [ %nb0_5, %ld_nb_tl ]
  %nb1_fl = phi i32 [ %nb1_4, %chk_nb_tl ], [ %nb1_5, %ld_nb_tl ]
  %nb0_ibc0 = lshr i32 %nb0_fl, 15
  %nb1_ibc0 = lshr i32 %nb1_fl, 15
  %nb0_ibc  = and i32 %nb0_ibc0, 1
  %nb1_ibc  = and i32 %nb1_ibc0, 1
  %nb0_ni   = and i32 %nb0_fl, 1
  %nb1_ni   = and i32 %nb1_fl, 1
  %nb0_z    = icmp eq i32 %nb0_ni, 0
  %nb1_z    = icmp eq i32 %nb1_ni, 0
  %nb0_i_v  = select i1 %nb0_z, i32 %nb0_ibc, i32 0
  %nb1_i_v  = select i1 %nb1_z, i32 %nb1_ibc, i32 0
  %ibc_ctx  = add i32 %nb0_i_v, %nb1_i_v
  %ibc_co   = mul i32 %ibc_ctx, 6
  %ibc_co64 = zext i32 %ibc_co to i64
  %p_ibcc   = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 122, i64 %ibc_co64
  %use_ibc  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ibcc, i32 2, i32 %upd)
  %is_ibc   = icmp ne i32 %use_ibc, 0
  br i1 %is_ibc, label %do_intrabc, label %do_normal_intra

do_normal_intra:
  %is_iii = icmp ne i32 %is_intra_in_inter, 0
  br i1 %is_iii, label %normal_iii, label %normal_key

normal_iii:
  call void @avm_mt_try_flush(ptr %ictx)
  %p_ite_ii = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 75
  %ite_orig_ii = load i32, ptr %p_ite_ii, align 4
  %ite_inter_ii = or i32 %ite_orig_ii, 65536
  store i32 %ite_inter_ii, ptr %p_ite_ii, align 4
  call void @avm_v15_decode_block_intra(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl)
  store i32 %ite_orig_ii, ptr %p_ite_ii, align 4
  call void @avm_v15_set_motion_ctx_119(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i8 0)
  call void @avm_v15_mark_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 0)
  %txfl_ii = call i32 @avm_v15_get_last_tx_fl(ptr %core)
  %mif_ii  = or i32 252, %txfl_ii
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %mif_ii, i32 0, i32 0)
  %rmvb_intra = call i1 @avm_rmvb_enabled(ptr %ictx)
  br i1 %rmvb_intra, label %intra_rmvb_upd, label %normal_uv_chk
intra_rmvb_upd:
  call void @avm_refmvs_bank_update(ptr %ictx, i32 %bw_mi, i32 %bh_mi, i32 %mi_row, i32 %mi_col)
  br label %normal_uv_chk

normal_key:
  call void @avm_v15_decode_block_intra(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl)
  call void @avm_v15_set_motion_ctx_119(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i8 0)
  call void @avm_v15_mark_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 0)
  %txfl_k = call i32 @avm_v15_get_last_tx_fl(ptr %core)
  %mif_k  = or i32 252, %txfl_k
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %mif_k, i32 0, i32 0)
  %rmvb_k = call i1 @avm_rmvb_enabled(ptr %ictx)
  br i1 %rmvb_k, label %intra_rmvb_upd, label %normal_uv_chk

normal_uv_chk:
  %p_cbs_n = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 89
  %cbs_n   = load i32, ptr %p_cbs_n, align 4
  %cbs_n_gt0 = icmp sgt i32 %cbs_n, 0
  br i1 %cbs_n_gt0, label %normal_uv_fill, label %normal_done
normal_uv_fill:
  %cn_mc0 = lshr i32 %cbs_n, 1
  %cn_mc  = and i32 %cn_mc0, 1023
  %cn_mr0 = lshr i32 %cbs_n, 11
  %cn_mr  = and i32 %cn_mr0, 1023
  %cn_wl0 = lshr i32 %cbs_n, 21
  %cn_wl  = and i32 %cn_wl0, 7
  %cn_hl0 = lshr i32 %cbs_n, 25
  %cn_hl  = and i32 %cn_hl0, 7
  %cn_cw4 = shl i32 1, %cn_wl
  %cn_ch4 = shl i32 1, %cn_hl
  call void @avm_mi_fill_uv_rect(ptr %ictx, i32 %cn_mr, i32 %cn_mc, i32 %cn_cw4, i32 %cn_ch4, i32 0)
  br label %normal_done

normal_done:
  ret void

do_intrabc:
  call void @avm_mt_try_flush(ptr %ictx)
  ; a. skip_txfm using nx[0..1] = first 2 of [BL, AR, L, A]
  %p_r0_i = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  %r0_i   = load i32, ptr %p_r0_i, align 4
  %has_a_i = icmp sgt i32 %mi_row, %r0_i
  %in_b_i  = icmp slt i32 %r_bot_m1, %mir
  %in_r_i  = icmp slt i32 %c_rgt_m1, %mic
  %ok_lb_i = and i1 %have_l, %in_b_i
  %ok_ar_i = and i1 %has_a_i, %in_r_i
  br i1 %has_a_i, label %ibc_ld_a, label %ibc_no_a
ibc_ld_a:
  %pa_i = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %mi_col)
  %a_fl_i = load i32, ptr %pa_i, align 4
  br label %ibc_chk_l
ibc_no_a:
  br label %ibc_chk_l
ibc_chk_l:
  %afl_i = phi i32 [ %a_fl_i, %ibc_ld_a ], [ 0, %ibc_no_a ]
  br i1 %have_l, label %ibc_ld_l, label %ibc_no_l
ibc_ld_l:
  %pl_i = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm1)
  %l_fl_i = load i32, ptr %pl_i, align 4
  br label %ibc_chk_lb
ibc_no_l:
  br label %ibc_chk_lb
ibc_chk_lb:
  %lfl_i = phi i32 [ %l_fl_i, %ibc_ld_l ], [ 0, %ibc_no_l ]
  br i1 %ok_lb_i, label %ibc_ld_lb, label %ibc_chk_ar
ibc_ld_lb:
  %plb_i = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot_m1, i32 %cm1)
  %lb_fl_i = load i32, ptr %plb_i, align 4
  br label %ibc_chk_ar
ibc_chk_ar:
  %flb_i = phi i32 [ 0, %ibc_chk_lb ], [ %lb_fl_i, %ibc_ld_lb ]
  br i1 %ok_ar_i, label %ibc_ld_ar, label %ibc_build_nx
ibc_ld_ar:
  %par_i = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %c_rgt_m1)
  %ar_fl_i = load i32, ptr %par_i, align 4
  br label %ibc_build_nx
ibc_build_nx:
  %far_i = phi i32 [ 0, %ibc_chk_ar ], [ %ar_fl_i, %ibc_ld_ar ]
  %nx0_is_lb = and i1 %ok_lb_i, true
  %nx0_no_lb = xor i1 %ok_lb_i, true
  %nx0_is_ar = and i1 %nx0_no_lb, %ok_ar_i
  %not_ar_i  = xor i1 %ok_ar_i, true
  %nx0_no_ar = and i1 %nx0_no_lb, %not_ar_i
  %nx0_is_l  = and i1 %nx0_no_ar, %have_l
  %not_l_i   = xor i1 %have_l, true
  %nx0_no_l  = and i1 %nx0_no_ar, %not_l_i
  %nx0_is_a  = and i1 %nx0_no_l, %has_a_i
  %has_nx0_0 = or i1 %ok_lb_i, %ok_ar_i
  %has_nx0_1 = or i1 %have_l, %has_a_i
  %has_nx0   = or i1 %has_nx0_0, %has_nx0_1
  %nx0_v0 = select i1 %nx0_is_a, i32 %afl_i, i32 0
  %nx0_v1 = select i1 %nx0_is_l, i32 %lfl_i, i32 %nx0_v0
  %nx0_v2 = select i1 %nx0_is_ar, i32 %far_i, i32 %nx0_v1
  %nx0_fl = select i1 %nx0_is_lb, i32 %flb_i, i32 %nx0_v2
  %nx1_is_ar = and i1 %ok_lb_i, %ok_ar_i
  %nx1_c_l0  = and i1 %ok_lb_i, %not_ar_i
  %nx1_c_l1  = and i1 %nx0_is_ar, true
  %nx1_c_l   = or i1 %nx1_c_l0, %nx1_c_l1
  %nx1_is_l  = and i1 %nx1_c_l, %have_l
  %nx1_c_a0  = and i1 %nx1_c_l, %not_l_i
  %nx1_c_a1  = and i1 %nx0_is_l, true
  %nx1_c_a   = or i1 %nx1_c_a0, %nx1_c_a1
  %nx1_is_a  = and i1 %nx1_c_a, %has_a_i
  %has_nx1_0 = or i1 %nx1_is_ar, %nx1_is_l
  %has_nx1   = or i1 %has_nx1_0, %nx1_is_a
  %nx1_v0 = select i1 %nx1_is_a, i32 %afl_i, i32 0
  %nx1_v1 = select i1 %nx1_is_l, i32 %lfl_i, i32 %nx1_v0
  %nx1_fl = select i1 %nx1_is_ar, i32 %far_i, i32 %nx1_v1
  %nx0_sk0 = lshr i32 %nx0_fl, 1
  %nx0_sk1 = and i32 %nx0_sk0, 1
  %nx0_sk  = select i1 %has_nx0, i32 %nx0_sk1, i32 0
  %nx1_sk0 = lshr i32 %nx1_fl, 1
  %nx1_sk1 = and i32 %nx1_sk0, 1
  %nx1_sk  = select i1 %has_nx1, i32 %nx1_sk1, i32 0
  %sk_ctx  = add i32 %nx0_sk, %nx1_sk
  %sk_o    = mul i32 %sk_ctx, 6
  %sk_64   = zext i32 %sk_o to i64
  %p_skc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 1, i64 %sk_64
  %skip_txfm = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_skc, i32 2, i32 %upd)

  ; b. SB controls
  call void @avm_v15_decode_sb_ctrl(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %skip_txfm, i32 0)

  ; c. IntraBC mode, DRL, precision, MVD, morph_pred
  %p_imode_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 161, i64 0
  %is_refmv  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_imode_c, i32 2, i32 %upd)
  %max_bvp0  = lshr i32 %ibc_cfg, 4
  %max_bvp   = and i32 %max_bvp0, 15
  br label %ibc_drl_lp
ibc_drl_lp:
  %d_i = phi i32 [ 0, %ibc_build_nx ], [ %d_in, %ibc_drl_cont ]
  %d_done = icmp sge i32 %d_i, %max_bvp
  br i1 %d_done, label %ibc_drl_done, label %ibc_drl_rd
ibc_drl_rd:
  %d_bit = call i32 @avm_v15_msac_read_bit(ptr %m)
  %d_z   = icmp eq i32 %d_bit, 0
  br i1 %d_z, label %ibc_drl_done, label %ibc_drl_cont
ibc_drl_cont:
  %d_in = add i32 %d_i, 1
  br label %ibc_drl_lp
ibc_drl_done:
  %drl_idx = phi i32 [ %d_i, %ibc_drl_lp ], [ %d_i, %ibc_drl_rd ]
  %fimv_0  = and i32 %ibc_cfg, 8
  %fimv_b  = icmp ne i32 %fimv_0, 0
  %not_fimv = xor i1 %fimv_b, true
  %is_refmv_z = icmp eq i32 %is_refmv, 0
  %rd_prec_b  = and i1 %is_refmv_z, %not_fimv
  br i1 %rd_prec_b, label %ibc_rd_prec, label %ibc_prec_def
ibc_rd_prec:
  %p_iprec_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 161, i64 6
  %is_qpel_r = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_iprec_c, i32 2, i32 %upd)
  br label %ibc_prec_done
ibc_prec_def:
  %is_qpel_d = zext i1 %not_fimv to i32
  br label %ibc_prec_done
ibc_prec_done:
  %is_qpel = phi i32 [ %is_qpel_r, %ibc_rd_prec ], [ %is_qpel_d, %ibc_prec_def ]
  br i1 %is_refmv_z, label %ibc_rd_mvd, label %ibc_mvd_z
ibc_rd_mvd:
  %qpel_x2 = shl i32 %is_qpel, 1
  %ibc_prec = add i32 3, %qpel_x2
  call void @avm_read_shell_mvd_dmv(ptr %ictx, ptr %m, i32 %ibc_prec, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  %diff_r_v = load i32, ptr %mvd_r, align 4
  %diff_c_v = load i32, ptr %mvd_c, align 4
  br label %ibc_mvd_done
ibc_mvd_z:
  br label %ibc_mvd_done
ibc_mvd_done:
  %diff_r = phi i32 [ %diff_r_v, %ibc_rd_mvd ], [ 0, %ibc_mvd_z ]
  %diff_c = phi i32 [ %diff_c_v, %ibc_rd_mvd ], [ 0, %ibc_mvd_z ]
  %ft_even = and i32 %ftype, 1
  %ft_ev_b = icmp eq i32 %ft_even, 0
  %sbawp_0 = and i32 %ibc_cfg, 512
  %sbawp_b = icmp ne i32 %sbawp_0, 0
  %asct_0  = and i32 %ibc_cfg, 256
  %asct_b  = icmp ne i32 %asct_0, 0
  %mp_en0  = and i1 %ft_ev_b, %sbawp_b
  %mp_en   = and i1 %mp_en0, %asct_b
  br i1 %mp_en, label %ibc_rd_morph, label %ibc_morph_done
ibc_rd_morph:
  %nb0_mp0 = lshr i32 %nb0_fl, 14
  %nb1_mp0 = lshr i32 %nb1_fl, 14
  %nb0_mp1 = and i32 %nb0_mp0, 1
  %nb1_mp1 = and i32 %nb1_mp0, 1
  %nb0_mp  = select i1 %nb0_z, i32 %nb0_mp1, i32 0
  %nb1_mp  = select i1 %nb1_z, i32 %nb1_mp1, i32 0
  %mctx    = add i32 %nb0_mp, %nb1_mp
  %mp_co0  = mul i32 %mctx, 6
  %mp_co   = add i32 %mp_co0, 12
  %mp_co64 = zext i32 %mp_co to i64
  %p_mpc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 161, i64 %mp_co64
  %morph_r = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mpc, i32 2, i32 %upd)
  br label %ibc_morph_done
ibc_morph_done:
  %morph_pred = phi i32 [ 0, %ibc_mvd_done ], [ %morph_r, %ibc_rd_morph ]

  ; d. read_tx_part (inter = 1)
  %p_txm_i = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 71
  %txm_i   = load i32, ptr %p_txm_i, align 4
  %is_sw_i = icmp eq i32 %txm_i, 2
  %sk_z_i  = icmp eq i32 %skip_txfm, 0
  %max_mi_i = call i32 @llvm.smax.i32(i32 %bw_mi, i32 %bh_mi)
  %le16_i   = icmp sle i32 %max_mi_i, 16
  %is_4x4_i = icmp eq i32 %max_mi_i, 1
  %not_4x4_i = xor i1 %is_4x4_i, true
  %tp_g0   = and i1 %sk_z_i, %is_sw_i
  %tp_g1   = and i1 %tp_g0, %le16_i
  %tp_go   = and i1 %tp_g1, %not_4x4_i
  br i1 %tp_go, label %ibc_rd_tp, label %ibc_tp_done
ibc_rd_tp:
  %txp_r = call i32 @avm_v15_read_tx_part(ptr %core, ptr %m, i32 %bw_sh, i32 %bh_sh, i32 1)
  br label %ibc_tp_done
ibc_tp_done:
  %tx_part = phi i32 [ 0, %ibc_morph_done ], [ %txp_r, %ibc_rd_tp ]
  %tp_is1 = icmp eq i32 %tx_part, 1
  %tp_is2 = icmp eq i32 %tx_part, 2
  %tp_is3 = icmp eq i32 %tx_part, 3
  %tp_is4 = icmp eq i32 %tx_part, 4
  %tp_is5 = icmp eq i32 %tx_part, 5
  %tp_is6 = icmp eq i32 %tx_part, 6
  %tp_is7 = icmp eq i32 %tx_part, 7
  %tv_1a  = or i1 %tp_is1, %tp_is3
  %tv_1b  = or i1 %tv_1a, %tp_is6
  %tv_2b  = or i1 %tp_is5, %tp_is7
  %tv_sh0 = select i1 %tv_1b, i32 1, i32 0
  %tx_v_sh = select i1 %tv_2b, i32 2, i32 %tv_sh0
  %th_1a  = or i1 %tp_is1, %tp_is2
  %th_1b  = or i1 %th_1a, %tp_is7
  %th_2b  = or i1 %tp_is4, %tp_is6
  %th_sh0 = select i1 %th_1b, i32 1, i32 0
  %tx_h_sh = select i1 %th_2b, i32 2, i32 %th_sh0
  %tv_bits = shl i32 %tx_v_sh, 22
  %th_bits = shl i32 %tx_h_sh, 30
  %tx_fl_bits = or i32 %tv_bits, %th_bits

  ; e. Resolve BVP & final MV
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 -1, ptr %stk_r, ptr %stk_c)
  %drl64 = zext i32 %drl_idx to i64
  %pmvr0 = getelementptr inbounds [8 x i32], ptr %stk_r, i64 0, i64 %drl64
  %pmvc0 = getelementptr inbounds [8 x i32], ptr %stk_c, i64 0, i64 %drl64
  %bmv_r = load i32, ptr %pmvr0, align 4
  %bmv_c = load i32, ptr %pmvc0, align 4
  %bmv_or = or i32 %bmv_r, %bmv_c
  %bmv_z  = icmp eq i32 %bmv_or, 0
  br i1 %bmv_z, label %ibc_nz_bvp, label %ibc_bvp_ok
ibc_nz_bvp:
  %sb_mi_i = add i32 %sbm, 1
  %sbsz_i  = shl i32 %sb_mi_i, 2
  %prev_sr = sub i32 %mi_row, %sb_mi_i
  %no_abv_sb = icmp slt i32 %prev_sr, %r0_i
  %def_c_0 = add i32 %sbsz_i, 256
  %def_c_1 = mul i32 %def_c_0, -8
  %def_r_1 = mul i32 %sbsz_i, -8
  %fb_r    = select i1 %no_abv_sb, i32 0, i32 %def_r_1
  %fb_c    = select i1 %no_abv_sb, i32 %def_c_1, i32 0
  br label %ibc_bvp_ok
ibc_bvp_ok:
  %rmv_r = phi i32 [ %bmv_r, %ibc_tp_done ], [ %fb_r, %ibc_nz_bvp ]
  %rmv_c = phi i32 [ %bmv_c, %ibc_tp_done ], [ %fb_c, %ibc_nz_bvp ]
  %is_qpel_z = icmp eq i32 %is_qpel, 0
  %need_fimp = and i1 %is_refmv_z, %is_qpel_z
  br i1 %need_fimp, label %ibc_fimp, label %ibc_add_diff
ibc_fimp:
  %fr_neg = icmp slt i32 %rmv_r, 0
  %fc_neg = icmp slt i32 %rmv_c, 0
  %fr_add = select i1 %fr_neg, i32 4, i32 3
  %fc_add = select i1 %fc_neg, i32 4, i32 3
  %fr_0   = add i32 %rmv_r, %fr_add
  %fc_0   = add i32 %rmv_c, %fc_add
  %fr_1   = and i32 %fr_0, -8
  %fc_1   = and i32 %fc_0, -8
  br label %ibc_add_diff
ibc_add_diff:
  %pmv_r = phi i32 [ %rmv_r, %ibc_bvp_ok ], [ %fr_1, %ibc_fimp ]
  %pmv_c = phi i32 [ %rmv_c, %ibc_bvp_ok ], [ %fc_1, %ibc_fimp ]
  %mv_r_sum = add i32 %pmv_r, %diff_r
  %mv_c_sum = add i32 %pmv_c, %diff_c
  %mv_r_16t = trunc i32 %mv_r_sum to i16
  %mv_c_16t = trunc i32 %mv_c_sum to i16
  %mv_r = sext i16 %mv_r_16t to i32
  %mv_c = sext i16 %mv_c_16t to i32

  ; f. Pixel prediction (Luma MC + optional BAWP, Chroma MC if !sdp_active && has_chroma)
  %p_w_i = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_h_i = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_ys_i = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %p_uvs_i = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %p_cy_i = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %p_cu_i = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %p_cv_i = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %fw = load i32, ptr %p_w_i, align 4
  %fh = load i32, ptr %p_h_i, align 4
  %ys = load i32, ptr %p_ys_i, align 4
  %uvs = load i32, ptr %p_uvs_i, align 4
  %cy = load ptr, ptr %p_cy_i, align 8
  %cu = load ptr, ptr %p_cu_i, align 8
  %cv = load ptr, ptr %p_cv_i, align 8
  %cw_f = add i32 %fw, 1
  %uv_w = ashr i32 %cw_f, 1
  %ch_f = add i32 %fh, 1
  %uv_h = ashr i32 %ch_f, 1
  %bw_s = shl i32 4, %bw_sh
  %bh_s = shl i32 4, %bh_sh
  %bx = shl i32 %mi_col, 2
  %by = shl i32 %mi_row, 2
  %bx_e = add i32 %bx, %bw_s
  %by_e = add i32 %by, %bh_s
  %sy_xok = icmp sle i32 %bx_e, %fw
  %sy_yok = icmp sle i32 %by_e, %fh
  %sy_inb = and i1 %sy_xok, %sy_yok
  %sy_do0 = mul i32 %by, %ys
  %sy_do  = add i32 %sy_do0, %bx
  %sy_do64 = sext i32 %sy_do to i64
  %sy_fp   = getelementptr inbounds i8, ptr %cy, i64 %sy_do64
  %sy_dst  = select i1 %sy_inb, ptr %sy_fp, ptr %blk_y
  %sy_str  = select i1 %sy_inb, i32 %ys, i32 %bw_s
  %mv_r16  = shl i32 %mv_r, 1
  %mv_c16  = shl i32 %mv_c, 1
  call void @avm_v15_mc_8bit(ptr %cy, i32 %ys, i32 %fw, i32 %fh, ptr %sy_dst, i32 %sy_str, i32 %bw_s, i32 %bh_s, i32 %bx, i32 %by, i32 %mv_r16, i32 %mv_c16, i32 3)
  %do_bawp_y = icmp ne i32 %morph_pred, 0
  br i1 %do_bawp_y, label %ibc_bawp_y, label %ibc_chk_chroma
ibc_bawp_y:
  %ty0_ii = shl i32 %r0_i, 2
  call void @avm_v15_bawp_8bit(ptr %ictx, i32 1, i32 %mv_r, i32 %mv_c, ptr %sy_dst, i32 %sy_str, ptr %cy, i32 %ys, ptr %cy, i32 %ys, i32 0, i32 %bx, i32 %by, i32 %bw_s, i32 %bh_s, i32 0, i32 %ty0_ii, i32 %fw, i32 %fh, i32 0, i32 256, ptr %bawp_ay)
  br label %ibc_chk_chroma

ibc_chk_chroma:
  %p_cbs_i = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 89
  %cbs_si  = load i32, ptr %p_cbs_i, align 4
  %cbs_si_eq0 = icmp eq i32 %cbs_si, 0
  %cbs_si_gt0 = icmp sgt i32 %cbs_si, 0
  %r_odd_i = and i32 %mi_row, 1
  %c_odd_i = and i32 %mi_col, 1
  %hc_r_i  = add i32 %r_odd_i, %bh_mi
  %hc_c_i  = add i32 %c_odd_i, %bw_mi
  %hc_rb_i = icmp sge i32 %hc_r_i, 2
  %hc_cb_i = icmp sge i32 %hc_c_i, 2
  %has_c_def = and i1 %hc_rb_i, %hc_cb_i
  %has_c_raw = select i1 %cbs_si_eq0, i1 %has_c_def, i1 %cbs_si_gt0
  %pm_z = icmp eq i32 %pm, 0
  %has_chroma = and i1 %pm_z, %has_c_raw
  %cbs_si_mc0 = lshr i32 %cbs_si, 1
  %cbs_si_mc  = and i32 %cbs_si_mc0, 1023
  %cbs_si_mr0 = lshr i32 %cbs_si, 11
  %cbs_si_mr  = and i32 %cbs_si_mr0, 1023
  %cbs_si_wl0 = lshr i32 %cbs_si, 21
  %cbs_si_wl  = and i32 %cbs_si_wl0, 7
  %cbs_si_hl0 = lshr i32 %cbs_si, 25
  %cbs_si_hl  = and i32 %cbs_si_hl0, 7
  %c_uv_c_d   = and i32 %mi_col, -2
  %c_uv_r_d   = and i32 %mi_row, -2
  %cbw4_u_d   = call i32 @llvm.smax.i32(i32 %bw_mi, i32 2)
  %cbh4_u_d   = call i32 @llvm.smax.i32(i32 %bh_mi, i32 2)
  %cbw4_u_c   = shl i32 1, %cbs_si_wl
  %cbh4_u_c   = shl i32 1, %cbs_si_hl
  %c_uv_c     = select i1 %cbs_si_eq0, i32 %c_uv_c_d, i32 %cbs_si_mc
  %c_uv_r     = select i1 %cbs_si_eq0, i32 %c_uv_r_d, i32 %cbs_si_mr
  %cbw4_u     = select i1 %cbs_si_eq0, i32 %cbw4_u_d, i32 %cbw4_u_c
  %cbh4_u     = select i1 %cbs_si_eq0, i32 %cbh4_u_d, i32 %cbh4_u_c
  %c_bwsh_c0  = sub i32 %cbs_si_wl, 1
  %c_bhsh_c0  = sub i32 %cbs_si_hl, 1
  %c_bwsh_c   = call i32 @llvm.smax.i32(i32 %c_bwsh_c0, i32 0)
  %c_bhsh_c   = call i32 @llvm.smax.i32(i32 %c_bhsh_c0, i32 0)
  %c_bwsh0    = sub i32 %bw_sh, 1
  %c_bhsh0    = sub i32 %bh_sh, 1
  %c_bwsh_d   = call i32 @llvm.smax.i32(i32 %c_bwsh0, i32 0)
  %c_bhsh_d   = call i32 @llvm.smax.i32(i32 %c_bhsh0, i32 0)
  %c_bwsh     = select i1 %cbs_si_gt0, i32 %c_bwsh_c, i32 %c_bwsh_d
  %c_bhsh     = select i1 %cbs_si_gt0, i32 %c_bhsh_c, i32 %c_bhsh_d
  %cbw        = shl i32 4, %c_bwsh
  %cbh        = shl i32 4, %c_bhsh
  %cr_c       = lshr i32 %cbs_si_mr, 1
  %cc_c       = lshr i32 %cbs_si_mc, 1
  %cbx_d      = ashr i32 %bx, 1
  %cby_d      = ashr i32 %by, 1
  %cbx_c      = shl i32 %cc_c, 2
  %cby_c      = shl i32 %cr_c, 2
  %cbx        = select i1 %cbs_si_gt0, i32 %cbx_c, i32 %cbx_d
  %cby        = select i1 %cbs_si_gt0, i32 %cby_c, i32 %cby_d
  %scbx_e     = add i32 %cbx, %cbw
  %scby_e     = add i32 %cby, %cbh
  %suvx_ok    = icmp sle i32 %scbx_e, %uv_w
  %suvy_ok    = icmp sle i32 %scby_e, %uv_h
  %suv_inb_raw = and i1 %suvx_ok, %suvy_ok
  %suv_inb    = and i1 %suv_inb_raw, %has_chroma
  %suv_do0    = mul i32 %cby, %uvs
  %suv_do     = add i32 %suv_do0, %cbx
  %suv_do64   = sext i32 %suv_do to i64
  %su_fp      = getelementptr inbounds i8, ptr %cu, i64 %suv_do64
  %sv_fp      = getelementptr inbounds i8, ptr %cv, i64 %suv_do64
  %su_dst     = select i1 %suv_inb, ptr %su_fp, ptr %blk_u
  %sv_dst     = select i1 %suv_inb, ptr %sv_fp, ptr %blk_v
  %suv_str    = select i1 %suv_inb, i32 %uvs, i32 %cbw
  br i1 %has_chroma, label %ibc_mc_uv, label %ibc_txb

ibc_mc_uv:
  br i1 %cbs_si_gt0, label %ibc_uv_fill, label %ibc_mc_uv_go
ibc_uv_fill:
  call void @avm_mi_fill_uv_rect(ptr %ictx, i32 %cbs_si_mr, i32 %cbs_si_mc, i32 %cbw4_u_c, i32 %cbh4_u_c, i32 0)
  br label %ibc_mc_uv_go
ibc_mc_uv_go:
  call void @avm_v15_mc_8bit(ptr %cu, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %su_dst, i32 %suv_str, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 3)
  call void @avm_v15_mc_8bit(ptr %cv, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %sv_dst, i32 %suv_str, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 3)
  br label %ibc_txb

ibc_txb:
  call void @avm_inter_decode_txb_yuv(
      ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_u, i32 %bw_sh, i32 %bh_sh,
      i32 %skip_txfm, i32 %tx_part, i32 %tx_v_sh, i32 %tx_h_sh,
      i1 %has_chroma, i1 %cbs_si_gt0, i32 %cr_c, i32 %cc_c, i32 %c_bwsh, i32 %c_bhsh,
      ptr %sy_dst, ptr %su_dst, ptr %sv_dst, i32 %sy_str, i32 %suv_str,
      i1 %sy_inb, i1 %suv_inb, ptr %blk_y, ptr %blk_u, ptr %blk_v, i32 0)

  ; h. Update all edge/grid/bank state
  call void @avm_v15_mark_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 0)
  call void @avm_v15_clear_ibc_edge_ctx(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %pm, i1 %has_chroma, i32 %c_uv_c, i32 %c_uv_r, i32 %cbw4_u, i32 %cbh4_u)
  call void @avm_v15_set_motion_ctx_119(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i8 0)
  %fl_sk = shl i32 %skip_txfm, 1
  %fl_mp = shl i32 %morph_pred, 14
  %fl_0  = or i32 %fl_sk, 252
  %fl_1  = or i32 %fl_0, %fl_mp
  %fl_2  = or i32 %fl_1, 32768
  %fl_ibc = or i32 %fl_2, %tx_fl_bits
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %fl_ibc, i32 %mv_r, i32 %mv_c)
  call void @avm_mi_fill_orig(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  %rmvb_ibc = call i1 @avm_rmvb_enabled(ptr %ictx)
  br i1 %rmvb_ibc, label %ibc_rmvb_add, label %ibc_done_ret
ibc_rmvb_add:
  call void @avm_refmvs_bank_add(ptr %ictx, i32 %bw_mi, i32 %bh_mi, i32 %mi_row, i32 %mi_col, i32 -1, i32 -1, i32 %mv_r, i32 %mv_c, i32 0, i32 0, i32 0)
  br label %ibc_done_ret
ibc_done_ret:
  ret void
}

define void @avm_v15_decode_block_inter(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %blk_y = alloca [4096 x i8], align 16
  %blk_u = alloca [4096 x i8], align 16
  %blk_v = alloca [4096 x i8], align 16
  %seg_mask = alloca [1024 x i8], align 16
  %wmask_y  = alloca [4096 x i8], align 16
  %wtmvp    = alloca [64 x i8], align 16
  %dq = alloca [4096 x i32], align 16
  %dq_v = alloca [1024 x i32], align 16
  %sub_y_hv0 = alloca i32, align 4
  %stk_r = alloca [8 x i32], align 4
  %stk_c = alloca [8 x i32], align 4
  %stk1_r = alloca [8 x i32], align 4
  %stk1_c = alloca [8 x i32], align 4
  %stk_cw = alloca [8 x i32], align 4
  %mvd_r = alloca i32, align 4
  %mvd_c = alloca i32, align 4
  %wd_bmat  = alloca [4 x i32], align 4
  %wd_wmat  = alloca [6 x i32], align 4
  %wd_alpha = alloca [4 x i16], align 2
  %wd_aff   = alloca i32, align 4
  %wc1_wmat  = alloca [6 x i32], align 4
  %wc1_alpha = alloca [4 x i16], align 2
  %wc1_aff   = alloca i32, align 4
  %mvd1_r = alloca i32, align 4
  %mvd1_c = alloca i32, align 4
  %cp_p0 = alloca [4096 x i16], align 16
  %cp_p1 = alloca [4096 x i16], align 16
  %bawp_ay = alloca i32, align 4
  %warp_list = alloca [24 x i32], align 4
  %wmv_r = alloca i32, align 4
  %wmv_c = alloca i32, align 4

  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %p_upd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 28
  %upd = load i32, ptr %p_upd, align 4
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %bsl_u = and i32 %bsl, 255
  %rect_i = lshr i32 %bsl, 8
  %bsl_m1 = sub i32 %bsl_u, 1
  %bsl_m2 = sub i32 %bsl_u, 2
  %bsl_m3 = sub i32 %bsl_u, 3
  %is_ri1 = icmp eq i32 %rect_i, 1
  %is_ri2 = icmp eq i32 %rect_i, 2
  %is_ri3 = icmp eq i32 %rect_i, 3
  %is_ri4 = icmp eq i32 %rect_i, 4
  %is_ri5 = icmp eq i32 %rect_i, 5
  %is_ri6 = icmp eq i32 %rect_i, 6
  %bw_sh0 = select i1 %is_ri2, i32 %bsl_m1, i32 %bsl_u
  %bw_sh1 = select i1 %is_ri4, i32 %bsl_m2, i32 %bw_sh0
  %bw_sh  = select i1 %is_ri6, i32 %bsl_m3, i32 %bw_sh1
  %bh_sh0 = select i1 %is_ri1, i32 %bsl_m1, i32 %bsl_u
  %bh_sh1 = select i1 %is_ri3, i32 %bsl_m2, i32 %bh_sh0
  %bh_sh  = select i1 %is_ri5, i32 %bsl_m3, i32 %bh_sh1
  %bw_mi = shl i32 1, %bw_sh
  %bh_mi = shl i32 1, %bh_sh
  %bwm1 = sub i32 %bw_mi, 1
  %bhm1 = sub i32 %bh_mi, 1
  %r_bot = add i32 %mi_row, %bhm1
  %c_rgt = add i32 %mi_col, %bwm1

  ; Load all 4 spatial neighbors: above (-1,0), left (0,-1), bottom_left (bh-1,-1), above_right (-1,bw-1)
  %p_r0_b = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  %r0_b = load i32, ptr %p_r0_b, align 4
  %has_a = icmp sgt i32 %mi_row, %r0_b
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
  %a_r1v = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %rm1, i32 %mi_col)
  br label %chk_l
no_a:
  br label %chk_l
chk_l:
  %afl = phi i32 [ %a_fl, %ld_a ], [ 0, %no_a ]
  %a_r1 = phi i32 [ %a_r1v, %ld_a ], [ 0, %no_a ]
  br i1 %has_l, label %ld_l, label %no_l
ld_l:
  %cm1 = sub i32 %mi_col, 1
  %pl = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm1)
  %l_fl = load i32, ptr %pl, align 4
  %l_r1v = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %mi_row, i32 %cm1)
  br label %chk_lb
no_l:
  br label %chk_lb
chk_lb:
  %lfl = phi i32 [ %l_fl, %ld_l ], [ 0, %no_l ]
  %l_r1 = phi i32 [ %l_r1v, %ld_l ], [ 0, %no_l ]
  br i1 %ok_lb, label %ld_lb, label %no_lb
ld_lb:
  %cm1_b = sub i32 %mi_col, 1
  %plb = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm1_b)
  %lb_fl = load i32, ptr %plb, align 4
  %lb_r1v = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %r_bot, i32 %cm1_b)
  br label %chk_ar
no_lb:
  br label %chk_ar
chk_ar:
  %flb = phi i32 [ %lb_fl, %ld_lb ], [ 0, %no_lb ]
  %lb_r1 = phi i32 [ %lb_r1v, %ld_lb ], [ 0, %no_lb ]
  br i1 %ok_ar, label %ld_ar, label %no_ar
ld_ar:
  %rm1_r = sub i32 %mi_row, 1
  %par = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1_r, i32 %c_rgt)
  %ar_fl = load i32, ptr %par, align 4
  %ar_r1v = call i32 @avm_mi_ref1_read(ptr %ictx, i32 %rm1_r, i32 %c_rgt)
  br label %build_n2
no_ar:
  br label %build_n2

  ; Exact AV2 fetch_spatial_neighbors_with_line_buffer: first 2 non-NULL of [BL, AR, L, A]
build_n2:
  %far = phi i32 [ %ar_fl, %ld_ar ], [ 0, %no_ar ]
  %ar_r1 = phi i32 [ %ar_r1v, %ld_ar ], [ 0, %no_ar ]
  ; Pick n0 (first available) and n1 (second available)
  ; Priority: 0=BL(%ok_lb,%flb), 1=AR(%ok_ar,%far), 2=L(%has_l,%lfl), 3=A(%has_a,%afl)
  ; Slot 0:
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
  %n0_r1_0 = select i1 %n0_is_a, i32 %a_r1, i32 0
  %n0_r1_1 = select i1 %n0_is_l, i32 %l_r1, i32 %n0_r1_0
  %n0_r1_2 = select i1 %n0_is_ar, i32 %ar_r1, i32 %n0_r1_1
  %n0_r1   = select i1 %n0_is_lb, i32 %lb_r1, i32 %n0_r1_2

  ; Slot 1 (first available STRICTLY AFTER slot 0):
  ; If n0==BL: check AR, L, A
  ; If n0==AR: check L, A
  ; If n0==L:  check A
  ; Else:      none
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
  %n1_r1_0 = select i1 %n1_a, i32 %a_r1, i32 0
  %n1_r1_1 = select i1 %n1_l, i32 %l_r1, i32 %n1_r1_0
  %n1_r1   = select i1 %n1_ar, i32 %ar_r1, i32 %n1_r1_1

  ; BLOCK_4X4 (bsl == 0) is ALWAYS intra!
  %is_4x4 = icmp eq i32 %bsl, 0
  br i1 %is_4x4, label %do_intra, label %chk_skip_mode

chk_skip_mode:
  ; Exact AV2 skip_mode (dav2d decode.c:1843-1856, 2663-2693): present when skip_mode_enabled && bw4*bh4 > 2
  %p_skme = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 67
  %skme_v = load i32, ptr %p_skme, align 4
  %area_mi = mul i32 %bw_mi, %bh_mi
  %skm_ok0 = icmp ne i32 %skme_v, 0
  %skm_ok1 = icmp sgt i32 %area_mi, 2
  %skm_ok  = and i1 %skm_ok0, %skm_ok1
  br i1 %skm_ok, label %rd_skip_mode, label %rd_ii

rd_skip_mode:
  %n0_sm0 = lshr i32 %n0_fl, 13
  %n0_sm1 = and i32 %n0_sm0, 1
  %n0_sm  = select i1 %has_n0, i32 %n0_sm1, i32 0
  %n1_sm0 = lshr i32 %n1_fl, 13
  %n1_sm1 = and i32 %n1_sm0, 1
  %n1_sm  = select i1 %has_n1, i32 %n1_sm1, i32 0
  %sm_ctx = add i32 %n0_sm, %n1_sm
  %sm_o   = mul i32 %sm_ctx, 6
  %sm_o64 = zext i32 %sm_o to i64
  %p_smc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 68, i64 %sm_o64
  %is_sm  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_smc, i32 2, i32 %upd)
  %go_sm  = icmp ne i32 %is_sm, 0
  br i1 %go_sm, label %do_skip_mode, label %rd_ii

do_skip_mode:
  ; In AV2 (dav2d decode.c:1929-1934), skip_mode STILL codes skip_txfm using ctx = sk_ctx + 3!
  %sm_n0_sk0 = lshr i32 %n0_fl, 1
  %sm_n0_sk1 = and i32 %sm_n0_sk0, 1
  %sm_n0_sk  = select i1 %has_n0, i32 %sm_n0_sk1, i32 0
  %sm_n1_sk0 = lshr i32 %n1_fl, 1
  %sm_n1_sk1 = and i32 %sm_n1_sk0, 1
  %sm_n1_sk  = select i1 %has_n1, i32 %sm_n1_sk1, i32 0
  %sm_sk_c0  = add i32 %sm_n0_sk, %sm_n1_sk
  %sm_sk_ctx = add i32 %sm_sk_c0, 3
  %sm_sk_o   = mul i32 %sm_sk_ctx, 6
  %sm_sk_64  = zext i32 %sm_sk_o to i64
  %p_sm_skc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 1, i64 %sm_sk_64
  %sm_skip_tx = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_sm_skc, i32 2, i32 %upd)
  ; Spec (dav2d/src/decode.c:2093-2117): decode delta_q right after skip_txfm on SB top-left
  %p_sm_msk = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %sm_msk   = load i32, ptr %p_sm_msk, align 4
  %sm_sbmi  = add i32 %sm_msk, 1
  %sm_isrw  = icmp eq i32 %bw_mi, %sm_sbmi
  %sm_isrh  = icmp eq i32 %bh_mi, %sm_sbmi
  %sm_isr0  = and i1 %sm_isrw, %sm_isrh
  %sm_sknz  = icmp ne i32 %sm_skip_tx, 0
  %sm_rsk0  = and i1 %sm_isr0, %sm_sknz
  %sm_rsk   = zext i1 %sm_rsk0 to i32
  call void @avm_v15_decode_sb_ctrl(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %sm_skip_tx, i32 %sm_rsk)
  call void @avm_v15_clear_cfl_blk(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  call void @avm_v15_clear_ym_blk(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  ; Decode skip_mode_drl_idx (0..max_drl_bits) using skip_mode_drl_cdf[ctx]
  %p_mdrl_sm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 21
  %mdrl_sm   = load i32, ptr %p_mdrl_sm, align 4
  br label %smdrl_loop
smdrl_loop:
  %smd_i = phi i32 [ 0, %do_skip_mode ], [ %smd_in, %smdrl_cont ]
  %smd_v = phi i32 [ 0, %do_skip_mode ], [ %smd_vn, %smdrl_cont ]
  %smd_d = icmp sge i32 %smd_i, %mdrl_sm
  br i1 %smd_d, label %smdrl_done, label %smdrl_body
smdrl_body:
  %smd_t  = call i32 @llvm.smin.i32(i32 %smd_i, i32 2)
  %smd_o  = mul i32 %smd_t, 6
  %smd_64 = zext i32 %smd_o to i64
  %p_smdc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 69, i64 %smd_64
  %smd_b  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_smdc, i32 2, i32 %upd)
  %smd_vn = add i32 %smd_i, %smd_b
  %smd_z  = icmp eq i32 %smd_b, 0
  br i1 %smd_z, label %smdrl_done, label %smdrl_cont
smdrl_cont:
  %smd_in = add i32 %smd_i, 1
  br label %smdrl_loop
smdrl_done:
  %sm_drl = phi i32 [ %smd_v, %smdrl_loop ], [ %smd_vn, %smdrl_body ]
  %sm_d64 = zext i32 %sm_drl to i64
  %p_nt_sm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nt_sm    = load i32, ptr %p_nt_sm, align 4
  %sm_nt_ok = icmp sgt i32 %nt_sm, 1
  %p_sm_rd0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 0
  %p_sm_rd1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 1
  %sm_rd0   = load i32, ptr %p_sm_rd0, align 4
  %sm_rd1   = load i32, ptr %p_sm_rd1, align 4
  %sm_ard0  = call i32 @llvm.abs.i32(i32 %sm_rd0, i1 false)
  %sm_ard1  = call i32 @llvm.abs.i32(i32 %sm_rd1, i1 false)
  %sm_adiff = sub i32 %sm_ard0, %sm_ard1
  %sm_aad   = call i32 @llvm.abs.i32(i32 %sm_adiff, i1 false)
  %sm_d_ok  = icmp sle i32 %sm_aad, 1
  %sm_r1_b  = and i1 %sm_nt_ok, %sm_d_ok
  %sm_ref1  = zext i1 %sm_r1_b to i32
  br i1 %has_n0, label %sm_chk_n0, label %sm_ref_done

sm_chk_n0:
  %sm_n0_i = and i32 %n0_fl, 1
  %sm_n0_ib = icmp ne i32 %sm_n0_i, 0
  br i1 %sm_n0_ib, label %sm_use_n0, label %sm_chk_n1_g

sm_use_n0:
  %sm_n0_r0a = lshr i32 %n0_fl, 2
  %sm_n0_r0  = and i32 %sm_n0_r0a, 15
  %sm_n0_tip = icmp eq i32 %sm_n0_r0, 7
  br i1 %sm_n0_tip, label %sm_use_tip, label %sm_n0_nottip

sm_n0_nottip:
  %sm_n0_cp = and i32 %n0_fl, 1024
  %sm_n0_cb = icmp ne i32 %sm_n0_cp, 0
  %sm_n0_f0 = select i1 %sm_n0_cb, i32 %sm_n0_r0, i32 0
  %sm_n0_f1 = select i1 %sm_n0_cb, i32 %n0_r1, i32 %sm_ref1
  br label %sm_ref_done

sm_chk_n1_g:
  br i1 %has_n1, label %sm_chk_n1, label %sm_ref_done

sm_chk_n1:
  %sm_n1_i = and i32 %n1_fl, 1
  %sm_n1_ib = icmp ne i32 %sm_n1_i, 0
  br i1 %sm_n1_ib, label %sm_use_n1, label %sm_ref_done

sm_use_n1:
  %sm_n1_r0a = lshr i32 %n1_fl, 2
  %sm_n1_r0  = and i32 %sm_n1_r0a, 15
  %sm_n1_tip = icmp eq i32 %sm_n1_r0, 7
  br i1 %sm_n1_tip, label %sm_use_tip, label %sm_n1_nottip

sm_n1_nottip:
  %sm_n1_cp = and i32 %n1_fl, 1024
  %sm_n1_cb = icmp ne i32 %sm_n1_cp, 0
  %sm_n1_f0 = select i1 %sm_n1_cb, i32 %sm_n1_r0, i32 0
  %sm_n1_f1 = select i1 %sm_n1_cb, i32 %n1_r1, i32 %sm_ref1
  br label %sm_ref_done

sm_use_tip:
  %p_sm_tr0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_sm_tr1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %sm_tr0   = load i32, ptr %p_sm_tr0, align 4
  %sm_tr1_r = load i32, ptr %p_sm_tr1, align 4
  %sm_tr1_v = icmp sge i32 %sm_tr1_r, 0
  %sm_tr1   = select i1 %sm_tr1_v, i32 %sm_tr1_r, i32 %sm_tr0
  %sm_tr_mn = call i32 @llvm.smin.i32(i32 %sm_tr0, i32 %sm_tr1)
  %sm_tr_mx = call i32 @llvm.smax.i32(i32 %sm_tr0, i32 %sm_tr1)
  br label %sm_ref_done

sm_ref_done:
  %sm_r0_f = phi i32 [ 0, %smdrl_done ], [ %sm_n0_f0, %sm_n0_nottip ], [ 0, %sm_chk_n1_g ], [ 0, %sm_chk_n1 ], [ %sm_n1_f0, %sm_n1_nottip ], [ %sm_tr_mn, %sm_use_tip ]
  %sm_r1_f = phi i32 [ %sm_ref1, %smdrl_done ], [ %sm_n0_f1, %sm_n0_nottip ], [ %sm_ref1, %sm_chk_n1_g ], [ %sm_ref1, %sm_chk_n1 ], [ %sm_n1_f1, %sm_n1_nottip ], [ %sm_tr_mx, %sm_use_tip ]
  call void @avm_setup_comp_ref_mv_list_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %sm_r0_f, i32 %sm_r1_f, ptr %stk_r, ptr %stk_c, ptr %stk1_r, ptr %stk1_c, ptr %stk_cw)
  %psm0r = getelementptr inbounds [8 x i32], ptr %stk_r,  i64 0, i64 %sm_d64
  %psm0c = getelementptr inbounds [8 x i32], ptr %stk_c,  i64 0, i64 %sm_d64
  %psm1r = getelementptr inbounds [8 x i32], ptr %stk1_r, i64 0, i64 %sm_d64
  %psm1c = getelementptr inbounds [8 x i32], ptr %stk1_c, i64 0, i64 %sm_d64
  %psmcw = getelementptr inbounds [8 x i32], ptr %stk_cw, i64 0, i64 %sm_d64
  %sm_mv0r = load i32, ptr %psm0r, align 4
  %sm_mv0c = load i32, ptr %psm0c, align 4
  %sm_mv1r = load i32, ptr %psm1r, align 4
  %sm_mv1c = load i32, ptr %psm1c, align 4
  %sm_cwp  = load i32, ptr %psmcw, align 4
  br label %comp_mv_done

rd_ii:
  %n0_is_i = and i32 %n0_fl, 1
  %n1_is_i = and i32 %n1_fl, 1
  ; Normative AV2 get_intra_ctx (dav2d env.h:77-79): intra && !intrabc
  ; Normal intra has (fl & 32769) == 0; IntraBC has bit15=1 (32768); Inter has bit0=1.
  %n0_ni_m = and i32 %n0_fl, 32769
  %n1_ni_m = and i32 %n1_fl, 32769
  %p_cbs_ii = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 89
  %cbs_ii   = load i32, ptr %p_cbs_ii, align 4
  %cbs_nz   = icmp ne i32 %cbs_ii, 0
  br i1 %cbs_nz, label %do_inter, label %rd_ii_sym

rd_ii_sym:
  %n0_in_b  = icmp eq i32 %n0_ni_m, 0
  %n1_in_b  = icmp eq i32 %n1_ni_m, 0
  %n0_intra = zext i1 %n0_in_b to i32
  %n1_intra = zext i1 %n1_in_b to i32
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
  %is_inter = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_iic, i32 2, i32 %upd)
  %go_inter = icmp ne i32 %is_inter, 0
  br i1 %go_inter, label %do_inter, label %do_intra

; --- Intra block inside an Inter frame ---
do_intra:
  call void @avm_v15_decode_intra_or_ibc(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl, i32 1)
  ret void

; --- Inter block ---
do_inter:
  ; 1. read_skip_txfm (uses neighbors_line_buffer[0..1]!)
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
  %skip_txfm = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_skc, i32 2, i32 %upd)

  ; 1a. Spec (dav2d/src/decode.c:2093-2117): decode delta_q right after skip_txfm on SB top-left
  %p_di_msk = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %di_msk   = load i32, ptr %p_di_msk, align 4
  %di_sbmi  = add i32 %di_msk, 1
  %di_isrw  = icmp eq i32 %bw_mi, %di_sbmi
  %di_isrh  = icmp eq i32 %bh_mi, %di_sbmi
  %di_isr0  = and i1 %di_isrw, %di_isrh
  %di_sknz  = icmp ne i32 %skip_txfm, 0
  %di_rsk0  = and i1 %di_isr0, %di_sknz
  %di_rsk   = zext i1 %di_rsk0 to i32
  call void @avm_v15_decode_sb_ctrl(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %skip_txfm, i32 %di_rsk)
  call void @avm_v15_clear_cfl_blk(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  call void @avm_v15_clear_ym_blk(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)

  ; 1a2. Normative AV2 is_tip (dav2d decode.c:2628-2636)
  %p_tfm_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 0
  %tfm_b   = load i32, ptr %p_tfm_b, align 4
  %tfm_on  = icmp ne i32 %tfm_b, 0
  %tip_cbs = icmp eq i32 %cbs_ii, 0
  %tip_min = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %tip_ge2 = icmp sge i32 %tip_min, 2
  %can_tp0 = and i1 %tfm_on, %tip_cbs
  %can_tip = and i1 %can_tp0, %tip_ge2
  br i1 %can_tip, label %rd_is_tip, label %chk_is_comp

rd_is_tip:
  %tn0_i  = and i32 %n0_fl, 1
  %tn0_r0 = lshr i32 %n0_fl, 2
  %tn0_r  = and i32 %tn0_r0, 15
  %tn0_a0 = icmp ne i32 %tn0_i, 0
  %tn0_a1 = icmp eq i32 %tn0_r, 7
  %tn0_a2 = and i1 %has_n0, %tn0_a0
  %tn0_t  = and i1 %tn0_a2, %tn0_a1
  %tn1_i  = and i32 %n1_fl, 1
  %tn1_r0 = lshr i32 %n1_fl, 2
  %tn1_r  = and i32 %tn1_r0, 15
  %tn1_a0 = icmp ne i32 %tn1_i, 0
  %tn1_a1 = icmp eq i32 %tn1_r, 7
  %tn1_a2 = and i1 %has_n1, %tn1_a0
  %tn1_t  = and i1 %tn1_a2, %tn1_a1
  %tn0_v  = zext i1 %tn0_t to i32
  %tn1_v  = zext i1 %tn1_t to i32
  %tp_ctx = add i32 %tn0_v, %tn1_v
  %tp_o   = mul i32 %tp_ctx, 6
  %tp_64  = zext i32 %tp_o to i64
  %p_tpc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 %tp_64
  %is_tip_v = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_tpc, i32 2, i32 %upd)
  %is_tip_b = icmp ne i32 %is_tip_v, 0
  br i1 %is_tip_b, label %tip_sref_path, label %chk_is_comp

tip_sref_path:
  %p_tm_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 18
  %tm_b   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_tm_c, i32 2, i32 %upd)
  %tm_nz  = icmp ne i32 %tm_b, 0
  %tip_mode_v = select i1 %tm_nz, i32 2, i32 0
  %p_s18_ta = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_ta   = load i32, ptr %p_s18_ta, align 4
  %ta_seq   = and i32 %s18_ta, 1048576
  %ta_en    = icmp ne i32 %ta_seq, 0
  %ta_go    = and i1 %ta_en, %tm_nz
  br i1 %ta_go, label %tip_amvd_rd, label %after_interintra

tip_amvd_rd:
  %ta_ctx  = call i32 @avm_get_amvd_ctx_nx(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_a, i1 %has_l, i1 %ok_lb, i1 %ok_ar, i32 %afl, i32 %lfl, i32 %flb, i32 %far, i32 7)
  %ta_co   = mul i32 %ta_ctx, 6
  %ta_co64 = zext i32 %ta_co to i64
  %p_tac   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122, i64 %ta_co64
  %tip_amvd_v = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_tac, i32 2, i32 %upd)
  br label %after_interintra

chk_is_comp:
  ; 1b. Read is_comp when reference_mode == 1 && bw4 * bh4 >= 4
  %p_rm_i = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 55
  %rm_fi  = load i32, ptr %p_rm_i, align 4
  %rm_on  = icmp ne i32 %rm_fi, 0
  %bs_ge1 = icmp sge i32 %area_mi, 4
  %can_cp = and i1 %rm_on, %bs_ge1
  br i1 %can_cp, label %rd_is_comp, label %single_ref_path

rd_is_comp:
  %cp_ctx = call i32 @avm_calc_comp_ctx(ptr %ictx, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl)
  %cp_o   = mul i32 %cp_ctx, 6
  %cp_o64 = zext i32 %cp_o to i64
  %p_cpc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 %cp_o64
  %is_cp_v = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cpc, i32 2, i32 %upd)
  %is_cp_b = icmp ne i32 %is_cp_v, 0
  br i1 %is_cp_b, label %comp_path, label %single_ref_path

comp_path:
  ; Normative AV2 compound ref coding (dav2d/src/decode.c:2696-2746): runs when n_refs > 1
  %p_nt_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nt_c   = load i32, ptr %p_nt_c, align 4
  %has_cref = icmp sgt i32 %nt_c, 1
  br i1 %has_cref, label %comp_rd_refs, label %comp_rd_mode

comp_rd_refs:
  %cr_cnt = alloca [9 x i32], align 4
  call void @llvm.memset.p0.i64(ptr align 4 %cr_cnt, i8 0, i64 36, i1 false)
  %p_s16_ns = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16_ns   = load i32, ptr %p_s16_ns, align 4
  %nsrc_0   = lshr i32 %s16_ns, 2
  %same_refs = and i32 %nsrc_0, 3
  br i1 %has_n0, label %cr_add_n0, label %cr_chk_n1
cr_add_n0:
  %cn0_i  = and i32 %n0_fl, 1
  %cn0_ib = icmp ne i32 %cn0_i, 0
  br i1 %cn0_ib, label %cr_n0_inter, label %cr_n0_intra
cr_n0_intra:
  %c0_old0 = load i32, ptr %cr_cnt, align 4
  %c0_new0 = add i32 %c0_old0, 2
  store i32 %c0_new0, ptr %cr_cnt, align 4
  br label %cr_chk_n1
cr_n0_inter:
  %cn0_r0a = lshr i32 %n0_fl, 2
  %cn0_r0  = and i32 %cn0_r0a, 15
  %cn0_r0p = add i32 %cn0_r0, 1
  %cn0_r0p64 = zext i32 %cn0_r0p to i64
  %p_cn0_0 = getelementptr inbounds [9 x i32], ptr %cr_cnt, i64 0, i64 %cn0_r0p64
  %v_cn0_0 = load i32, ptr %p_cn0_0, align 4
  %v_cn0_0n = add i32 %v_cn0_0, 1
  store i32 %v_cn0_0n, ptr %p_cn0_0, align 4
  %cn0_cp0 = and i32 %n0_fl, 1024
  %cn0_cp  = icmp ne i32 %cn0_cp0, 0
  %cn0_r1p = add i32 %n0_r1, 1
  %cn0_r1i = select i1 %cn0_cp, i32 %cn0_r1p, i32 0
  %cn0_r1i64 = zext i32 %cn0_r1i to i64
  %p_cn0_1 = getelementptr inbounds [9 x i32], ptr %cr_cnt, i64 0, i64 %cn0_r1i64
  %v_cn0_1 = load i32, ptr %p_cn0_1, align 4
  %v_cn0_1n = add i32 %v_cn0_1, 1
  store i32 %v_cn0_1n, ptr %p_cn0_1, align 4
  br label %cr_chk_n1
cr_chk_n1:
  br i1 %has_n1, label %cr_add_n1, label %cr_loop_init
cr_add_n1:
  %cn1_i  = and i32 %n1_fl, 1
  %cn1_ib = icmp ne i32 %cn1_i, 0
  br i1 %cn1_ib, label %cr_n1_inter, label %cr_n1_intra
cr_n1_intra:
  %c1_old0 = load i32, ptr %cr_cnt, align 4
  %c1_new0 = add i32 %c1_old0, 2
  store i32 %c1_new0, ptr %cr_cnt, align 4
  br label %cr_loop_init
cr_n1_inter:
  %cn1_r0a = lshr i32 %n1_fl, 2
  %cn1_r0  = and i32 %cn1_r0a, 15
  %cn1_r0p = add i32 %cn1_r0, 1
  %cn1_r0p64 = zext i32 %cn1_r0p to i64
  %p_cn1_0 = getelementptr inbounds [9 x i32], ptr %cr_cnt, i64 0, i64 %cn1_r0p64
  %v_cn1_0 = load i32, ptr %p_cn1_0, align 4
  %v_cn1_0n = add i32 %v_cn1_0, 1
  store i32 %v_cn1_0n, ptr %p_cn1_0, align 4
  %cn1_cp0 = and i32 %n1_fl, 1024
  %cn1_cp  = icmp ne i32 %cn1_cp0, 0
  %cn1_r1p = add i32 %n1_r1, 1
  %cn1_r1i = select i1 %cn1_cp, i32 %cn1_r1p, i32 0
  %cn1_r1i64 = zext i32 %cn1_r1i to i64
  %p_cn1_1 = getelementptr inbounds [9 x i32], ptr %cr_cnt, i64 0, i64 %cn1_r1i64
  %v_cn1_1 = load i32, ptr %p_cn1_1, align 4
  %v_cn1_1n = add i32 %v_cn1_1, 1
  store i32 %v_cn1_1n, ptr %p_cn1_1, align 4
  br label %cr_loop_init
cr_loop_init:
  %cr_idx0 = zext i1 %has_n0 to i32
  %cr_idx1 = zext i1 %has_n1 to i32
  %cr_idx  = add i32 %cr_idx0, %cr_idx1
  %cr_idx2 = shl i32 %cr_idx, 1
  %cr_c0v  = load i32, ptr %cr_cnt, align 4
  %p_cr_c8 = getelementptr inbounds [9 x i32], ptr %cr_cnt, i64 0, i64 8
  %cr_c8v  = load i32, ptr %p_cr_c8, align 4
  %cr_rem0 = sub i32 %cr_idx2, %cr_c0v
  %cr_rem_init = sub i32 %cr_rem0, %cr_c8v
  %cr_msr0 = icmp ne i32 %same_refs, 0
  %cr_msr_i = zext i1 %cr_msr0 to i32
  br label %cr_lp
cr_lp:
  %cr_i   = phi i32 [ 0, %cr_loop_init ], [ %cr_i_n, %cr_lp_next ]
  %cr_n   = phi i32 [ 0, %cr_loop_init ], [ %cr_n_n, %cr_lp_next ]
  %cr_msr = phi i32 [ %cr_msr_i, %cr_loop_init ], [ %cr_msr_n, %cr_lp_next ]
  %cr_dir = phi i32 [ 0, %cr_loop_init ], [ %cr_dir_n, %cr_lp_next ]
  %cr_rem = phi i32 [ %cr_rem_init, %cr_loop_init ], [ %cr_rem_n, %cr_lp_next ]
  %cr_r0  = phi i32 [ 0, %cr_loop_init ], [ %cr_r0_n, %cr_lp_next ]
  %cr_lim0 = add i32 %nt_c, %cr_n
  %cr_lim1 = sub i32 %cr_lim0, 2
  %cr_lim  = add i32 %cr_lim1, %cr_msr
  %cr_cond = icmp slt i32 %cr_i, %cr_lim
  br i1 %cr_cond, label %cr_body, label %cr_after_lp
cr_body:
  %cr_ip1 = add i32 %cr_i, 1
  %cr_ip1_64 = zext i32 %cr_ip1 to i64
  %p_ccur = getelementptr inbounds [9 x i32], ptr %cr_cnt, i64 0, i64 %cr_ip1_64
  %cr_cur = load i32, ptr %p_ccur, align 4
  %cr_rem_a = sub i32 %cr_rem, %cr_cur
  %cr_n_z = icmp eq i32 %cr_n, 0
  %cr_i_e2 = icmp eq i32 %cr_i, 2
  %cr_ntm2 = sub i32 %nt_c, 2
  %cr_i_ge = icmp sge i32 %cr_i, %cr_ntm2
  %cr_ip1_ge = icmp sge i32 %cr_ip1, %same_refs
  %cr_f0 = and i1 %cr_i_ge, %cr_ip1_ge
  %cr_f1 = or i1 %cr_i_e2, %cr_f0
  %cr_force1 = and i1 %cr_n_z, %cr_f1
  br i1 %cr_force1, label %cr_got_bit, label %cr_read_bit
cr_read_bit:
  %cr_ctx0 = sub i32 %cr_cur, %cr_rem_a
  %cr_ctx1 = add i32 %cr_ctx0, 1
  %cr_ctx2 = call i32 @llvm.smax.i32(i32 %cr_ctx1, i32 0)
  %cr_rctx = call i32 @llvm.smin.i32(i32 %cr_ctx2, i32 2)
  br i1 %cr_n_z, label %cr_rd_c0, label %cr_rd_c1
cr_rd_c0:
  %c0_x2 = shl i32 %cr_rctx, 1
  %c0_idx = add i32 %c0_x2, %cr_i
  %c0_off = mul i32 %c0_idx, 6
  %c0_o64 = zext i32 %c0_off to i64
  %p_c0c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 %c0_o64
  %c0_sym = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_c0c, i32 2, i32 %upd)
  br label %cr_got_bit
cr_rd_c1:
  %cr_i64 = zext i32 %cr_i to i64
  %p_rdi = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cr_i64
  %rdi_v = load i32, ptr %p_rdi, align 4
  %rdi_d0 = icmp slt i32 %rdi_v, 0
  %rdi_d  = zext i1 %rdi_d0 to i32
  %c1_dd  = xor i32 %cr_dir, %rdi_d
  %c1_x2  = shl i32 %cr_rctx, 1
  %c1_d   = add i32 %c1_x2, %c1_dd
  %c1_m6  = mul i32 %c1_d, 6
  %c1_idx = add i32 %c1_m6, %cr_i
  %c1_off0 = mul i32 %c1_idx, 6
  %c1_off = add i32 %c1_off0, 36
  %c1_o64 = zext i32 %c1_off to i64
  %p_c1c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 %c1_o64
  %c1_sym = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_c1c, i32 2, i32 %upd)
  br label %cr_got_bit
cr_got_bit:
  %cr_bit = phi i32 [ 1, %cr_body ], [ %c0_sym, %cr_rd_c0 ], [ %c1_sym, %cr_rd_c1 ]
  %cr_bit_nz = icmp ne i32 %cr_bit, 0
  br i1 %cr_bit_nz, label %cr_hit, label %cr_lp_next_miss
cr_hit:
  br i1 %cr_n_z, label %cr_hit0, label %cr_done_both
cr_hit0:
  %cr_i64_h = zext i32 %cr_i to i64
  %p_rdh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cr_i64_h
  %rdh_v = load i32, ptr %p_rdh, align 4
  %rdh_b = icmp slt i32 %rdh_v, 0
  %rdh_d = zext i1 %rdh_b to i32
  br label %cr_lp_next
cr_lp_next_miss:
  br label %cr_lp_next
cr_lp_next:
  %cr_n_n   = phi i32 [ 1, %cr_hit0 ], [ %cr_n, %cr_lp_next_miss ]
  %cr_dir_n = phi i32 [ %rdh_d, %cr_hit0 ], [ %cr_dir, %cr_lp_next_miss ]
  %cr_r0_n  = phi i32 [ %cr_i, %cr_hit0 ], [ %cr_r0, %cr_lp_next_miss ]
  %cr_msr_is = icmp ne i32 %cr_msr, 0
  %cr_not_b  = xor i1 %cr_bit_nz, true
  %cr_lt_sr  = icmp slt i32 %cr_ip1, %same_refs
  %cr_msrn0  = and i1 %cr_not_b, %cr_lt_sr
  %cr_msrn1  = and i1 %cr_msr_is, %cr_msrn0
  %cr_msr_n  = zext i1 %cr_msrn1 to i32
  %cr_dec_i  = and i1 %cr_msr_is, %cr_bit_nz
  %cr_i_n    = select i1 %cr_dec_i, i32 %cr_i, i32 %cr_ip1
  %cr_rem_add = add i32 %cr_rem_a, %cr_cur
  %cr_rem_n  = select i1 %cr_dec_i, i32 %cr_rem_add, i32 %cr_rem_a
  br label %cr_lp
cr_done_both:
  br label %comp_rd_mode
cr_after_lp:
  %cr_r1_f = sub i32 %nt_c, 1
  %cr_sr_lt = icmp slt i32 %same_refs, %nt_c
  %cr_sr_sub = zext i1 %cr_sr_lt to i32
  %cr_r0_alt = sub i32 %cr_r1_f, %cr_sr_sub
  %cr_n_is0 = icmp eq i32 %cr_n, 0
  %cr_r0_f = select i1 %cr_n_is0, i32 %cr_r0_alt, i32 %cr_r0
  br label %comp_rd_mode

comp_rd_mode:
  %cp_ref0 = phi i32 [ 0, %comp_path ], [ %cr_r0, %cr_done_both ], [ %cr_r0_f, %cr_after_lp ]
  %cp_ref1 = phi i32 [ 0, %comp_path ], [ %cr_i, %cr_done_both ], [ %cr_r1_f, %cr_after_lp ]
  %cp_r0_64 = zext i32 %cp_ref0 to i64
  %cp_r1_64 = zext i32 %cp_ref1 to i64
  %p_rd0c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cp_r0_64
  %p_rd1c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cp_r1_64
  %rd0c   = load i32, ptr %p_rd0c, align 4
  %rd1c   = load i32, ptr %p_rd1c, align 4
  %cr_ctx = call i32 @avm_calc_compref_ctx(ptr %ictx, i1 %has_a, i32 %afl, i32 %a_r1, i1 %has_l, i32 %lfl, i32 %l_r1, i1 %ok_lb, i32 %flb, i32 %lb_r1, i1 %ok_ar, i32 %far, i32 %ar_r1, i32 %cp_ref0, i32 %cp_ref1)
  %is_sr_cp = icmp eq i32 %cp_ref0, %cp_ref1
  br i1 %is_sr_cp, label %comp_rd_sameref, label %comp_rd_diffref
comp_rd_sameref:
  %cmsr_o   = mul i32 %cr_ctx, 8
  %cmsr_o64 = zext i32 %cmsr_o to i64
  %p_cmsr   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 124, i64 %cmsr_o64
  %cm_sr    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cmsr, i32 4, i32 %upd)
  %sr_gt1   = icmp sgt i32 %cm_sr, 1
  %sr_add   = zext i1 %sr_gt1 to i32
  %cm_sr_m  = add i32 %cm_sr, %sr_add
  br label %comp_chk_amvd
comp_rd_diffref:
  %n_rd1c = sub i32 0, %rd1c
  %j_neq  = icmp ne i32 %rd0c, %n_rd1c
  %j_ctx  = zext i1 %j_neq to i32
  %j_o    = mul i32 %j_ctx, 6
  %j_o64  = zext i32 %j_o to i64
  %p_jc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 53, i64 %j_o64
  %j_sym  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_jc, i32 2, i32 %upd)
  %is_jnt_m = icmp ne i32 %j_sym, 0
  br i1 %is_jnt_m, label %comp_chk_amvd, label %comp_rd_cm5
comp_rd_cm5:
  %cm_o   = mul i32 %cr_ctx, 9
  %cm_o64 = zext i32 %cm_o to i64
  %p_cmc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 54, i64 %cm_o64
  %cm_s5_raw = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cmc, i32 5, i32 %upd)
  br label %comp_chk_amvd

comp_chk_amvd:
  %cm_s = phi i32 [ 5, %comp_rd_diffref ], [ %cm_s5_raw, %comp_rd_cm5 ], [ %cm_sr_m, %comp_rd_sameref ]
  %p_s16_opsw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16_opsw   = load i32, ptr %p_s16_opsw, align 4
  %opsw_0     = lshr i32 %s16_opsw, 28
  %opsw_t     = and i32 %opsw_0, 3
  %opsw_is1   = icmp eq i32 %opsw_t, 1
  %opsw_ngm   = icmp ne i32 %cm_s, 3
  %opsw_min   = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %opsw_ge2   = icmp sge i32 %opsw_min, 2
  %opsw_d0    = icmp slt i32 %rd0c, 0
  %opsw_d1    = icmp slt i32 %rd1c, 0
  %opsw_opp   = xor i1 %opsw_d0, %opsw_d1
  %opsw_g0    = and i1 %opsw_is1, %opsw_ngm
  %opsw_g1    = and i1 %opsw_ge2, %opsw_opp
  %opsw_go    = and i1 %opsw_g0, %opsw_g1
  br i1 %opsw_go, label %comp_rd_opfl_sw, label %comp_after_opfl_sw

comp_rd_opfl_sw:
  %opsw_ctx  = icmp sgt i32 %cm_s, 0
  %opsw_ci   = zext i1 %opsw_ctx to i32
  %opsw_co   = mul i32 %opsw_ci, 6
  %opsw_c64  = zext i32 %opsw_co to i64
  %p_opswc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 151, i64 %opsw_c64
  %opsw_sym  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_opswc, i32 2, i32 %upd)
  br label %comp_after_opfl_sw

comp_after_opfl_sw:
  %cm_opfl_sw = phi i32 [ 0, %comp_chk_amvd ], [ %opsw_sym, %comp_rd_opfl_sw ]
  %cm_opfl_sw_b = icmp ne i32 %cm_opfl_sw, 0
  %p_s18_ca = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_cav  = load i32, ptr %p_s18_ca, align 4
  %ca_seq   = and i32 %s18_cav, 1048576
  %ca_seq_b = icmp ne i32 %ca_seq, 0
  %ca_m1 = icmp eq i32 %cm_s, 1
  %ca_m2 = icmp eq i32 %cm_s, 2
  %ca_m4 = icmp eq i32 %cm_s, 4
  %ca_m5 = icmp eq i32 %cm_s, 5
  %ca_m12 = or i1 %ca_m1, %ca_m2
  %ca_m45 = or i1 %ca_m4, %ca_m5
  %ca_new = or i1 %ca_m12, %ca_m45
  %ca_go  = and i1 %ca_seq_b, %ca_new
  br i1 %ca_go, label %comp_rd_amvd, label %comp_after_amvd

comp_rd_amvd:
  %ca_mc0 = select i1 %ca_m2, i32 1, i32 0
  %ca_mc1 = select i1 %ca_m5, i32 5, i32 %ca_mc0
  %ca_mc2 = select i1 %ca_m4, i32 7, i32 %ca_mc1
  %ca_op_on = icmp ne i32 %cm_opfl_sw, 0
  %ca_mc_op = add i32 %ca_mc2, 1
  %ca_mc3 = select i1 %ca_m2, i32 3, i32 2
  %ca_mc4 = select i1 %ca_m4, i32 8, i32 %ca_mc3
  %ca_mc5 = select i1 %ca_m5, i32 6, i32 %ca_mc4
  %ca_mc  = select i1 %ca_op_on, i32 %ca_mc5, i32 %ca_mc2
  %ca_ctx = call i32 @avm_get_amvd_ctx_nx(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_a, i1 %has_l, i1 %ok_lb, i1 %ok_ar, i32 %afl, i32 %lfl, i32 %flb, i32 %far, i32 %cp_ref0)
  %ca_i0   = mul i32 %ca_mc, 3
  %ca_i1   = add i32 %ca_i0, %ca_ctx
  %ca_o    = mul i32 %ca_i1, 6
  %ca_o64  = zext i32 %ca_o to i64
  %p_ca    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 126, i64 %ca_o64
  %cp_amvd_v = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ca, i32 2, i32 %upd)
  br label %comp_after_amvd

comp_after_amvd:
  %cp_amvd = phi i32 [ 0, %comp_after_opfl_sw ], [ %cp_amvd_v, %comp_rd_amvd ]
  %ca_is_jnt = icmp eq i32 %cm_s, 5
  br i1 %ca_is_jnt, label %comp_rd_jnt_sm, label %comp_cm5_chk

comp_rd_jnt_sm:
  %ca_amvd_b = icmp ne i32 %cp_amvd, 0
  br i1 %ca_amvd_b, label %comp_rd_jnt_sm_amvd, label %comp_rd_jnt_sm_std
comp_rd_jnt_sm_amvd:
  %p_jmsa = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 126, i64 162
  %jnt_sm_a = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_jmsa, i32 3, i32 %upd)
  br label %comp_find_mvs
comp_rd_jnt_sm_std:
  %p_jmsc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 77, i64 0
  %jnt_sm_v = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_jmsc, i32 5, i32 %upd)
  br label %comp_find_mvs

comp_cm5_chk:
  %cm_is_gm = icmp eq i32 %cm_s, 3
  br i1 %cm_is_gm, label %comp_gm_mv, label %comp_chk_warp
comp_gm_mv:
  call void @avm_cur_gmv_2d(ptr %ictx, i32 %cp_ref0, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %mvd_r, ptr %mvd_c)
  call void @avm_cur_gmv_2d(ptr %ictx, i32 %cp_ref1, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %mvd1_r, ptr %mvd1_c)
  %cgm_0r = load i32, ptr %mvd_r, align 4
  %cgm_0c = load i32, ptr %mvd_c, align 4
  %cgm_1r = load i32, ptr %mvd1_r, align 4
  %cgm_1c = load i32, ptr %mvd1_c, align 4
  br label %comp_mv_done

comp_chk_warp:
  %cw_is_ww = icmp eq i32 %cm_s, 4
  %cw_no_op = xor i1 %cm_opfl_sw_b, true
  %cw_min   = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %cw_sz    = icmp sgt i32 %cw_min, 1
  %cw_dref  = icmp ne i32 %cp_ref0, %cp_ref1
  %p_s16_cw0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16_cw0  = load i32, ptr %p_s16_cw0, align 4
  %cw_op0   = lshr i32 %s16_cw0, 28
  %cw_op1   = and i32 %cw_op0, 3
  %cw_no_all = icmp ne i32 %cw_op1, 2
  %p_fmm_cw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 82
  %fmm_cw   = load i32, ptr %p_fmm_cw, align 4
  %fmm_cw_m = and i32 %fmm_cw, 516
  %cw_fmm   = icmp eq i32 %fmm_cw_m, 516
  %cw_g0    = and i1 %cw_is_ww, %cw_no_op
  %cw_g1    = and i1 %cw_sz, %cw_dref
  %cw_g2    = and i1 %cw_no_all, %cw_fmm
  %cw_g01   = and i1 %cw_g0, %cw_g1
  %cw_go0   = and i1 %cw_g01, %cw_g2
  br i1 %cw_go0, label %comp_chk_warp_nb, label %comp_find_mvs

comp_chk_warp_nb:
  %cw_mr0 = call i1 @avm_comp_match_refs(ptr %ictx, ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i1 %has_a, i1 %has_l, i32 %mir, i32 %mic, i32 %cp_ref0)
  %cw_mr1 = call i1 @avm_comp_match_refs(ptr %ictx, ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i1 %has_a, i1 %has_l, i32 %mir, i32 %mic, i32 %cp_ref1)
  %cw_m01 = and i1 %cw_mr0, %cw_mr1
  br i1 %cw_m01, label %comp_rd_warp, label %comp_find_mvs

comp_rd_warp:
  %p_sbm_cw = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %sbm_cw   = load i32, ptr %p_sbm_cw, align 4
  %mr_sbm_cw = and i32 %mi_row, %sbm_cw
  %ht_sb_cw = icmp ne i32 %mr_sbm_cw, 0
  %cw_pk    = call i32 @avm_v15_get_warp_ctx_and_ext(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i1 %has_a, i32 %afl, i1 %has_l, i32 %lfl, i1 %ok_ar, i32 %far, i1 %ok_lb, i32 %flb, i32 %cp_ref0, i1 %ht_sb_cw, i32 %a_r1, i32 %ar_r1, i32 %l_r1, i32 %lb_r1)
  %cw_c0    = lshr i32 %cw_pk, 11
  %cw_ctx   = and i32 %cw_c0, 3
  %cw_o0    = mul i32 %cw_ctx, 6
  %cw_off   = add i32 78, %cw_o0
  %cww_o64  = zext i32 %cw_off to i64
  %p_cwwc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %cww_o64
  %cw_sym   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cwwc, i32 2, i32 %upd)
  %cw_nz    = icmp ne i32 %cw_sym, 0
  %cw_mm_v  = select i1 %cw_nz, i32 2, i32 0
  br label %comp_find_mvs

comp_find_mvs:
  %jnt_sm = phi i32 [ %jnt_sm_a, %comp_rd_jnt_sm_amvd ], [ %jnt_sm_v, %comp_rd_jnt_sm_std ], [ 0, %comp_chk_warp ], [ 0, %comp_chk_warp_nb ], [ 0, %comp_rd_warp ]
  %cp_mm_wc = phi i32 [ 0, %comp_rd_jnt_sm_amvd ], [ 0, %comp_rd_jnt_sm_std ], [ 0, %comp_chk_warp ], [ 0, %comp_chk_warp_nb ], [ %cw_mm_v, %comp_rd_warp ]
  ; NEARMV_NEARMV (0) & NEARMV_NEWMV (1): read 2 DRLs (drl_idx[0], drl_idx[1]) using cr_ctx (dav2d decode.c:2878)
  %p_mdrl_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 21
  %mdrl_c   = load i32, ptr %p_mdrl_c, align 4
  br label %cdrl0_loop
cdrl0_loop:
  %cd0_i = phi i32 [ 0, %comp_find_mvs ], [ %cd0_in, %cdrl0_cont ]
  %cd0_v = phi i32 [ 0, %comp_find_mvs ], [ %cd0_vn, %cdrl0_cont ]
  %cd0_d = icmp sge i32 %cd0_i, %mdrl_c
  br i1 %cd0_d, label %cdrl0_done, label %cdrl0_body
cdrl0_body:
  %cd0_t  = call i32 @llvm.smin.i32(i32 %cd0_i, i32 2)
  %cd0_o0 = mul i32 %cd0_t, 30
  %cd0_o1 = mul i32 %cr_ctx, 6
  %cd0_o  = add i32 %cd0_o0, %cd0_o1
  %cd0_64 = zext i32 %cd0_o to i64
  %p_cd0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %cd0_64
  %cd0_b  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cd0, i32 2, i32 %upd)
  %cd0_vn = add i32 %cd0_i, %cd0_b
  %cd0_z  = icmp eq i32 %cd0_b, 0
  br i1 %cd0_z, label %cdrl0_done, label %cdrl0_cont
cdrl0_cont:
  %cd0_in = add i32 %cd0_i, 1
  br label %cdrl0_loop
cdrl0_done:
  %drl0_f = phi i32 [ %cd0_v, %cdrl0_loop ], [ %cd0_vn, %cdrl0_body ]
  %cm_le1 = icmp sle i32 %cm_s, 1
  %cm_not_opsw = xor i1 %cm_opfl_sw_b, true
  %cm_is_2drl = and i1 %cm_le1, %cm_not_opsw
  %cm_is_nn0 = icmp eq i32 %cm_s, 0
  %drl0_lt_m = icmp slt i32 %drl0_f, %mdrl_c
  %drl0_inc  = zext i1 %drl0_lt_m to i32
  %cd1_sr_s  = add i32 %drl0_f, %drl0_inc
  %use_cd1_sr = and i1 %cm_is_nn0, %is_sr_cp
  %cd1_start = select i1 %use_cd1_sr, i32 %cd1_sr_s, i32 0
  br i1 %cm_is_2drl, label %cdrl1_loop, label %comp_joint_mvs
comp_joint_mvs:
  ; OPFL_NEARMV_NEARMV (0+opsw), OPFL_NEARMV_NEWMV (1+opsw), NEWMV_NEARMV (2), NEWMV_NEWMV (4), JOINT_NEWMV (5): 1 DRL + joint compound refmvs_find (dav2d decode.c:1391, 2879)
  %jdrl_64 = zext i32 %drl0_f to i64
  call void @avm_setup_comp_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %cp_ref0, i32 %cp_ref1, ptr %stk_r, ptr %stk_c, ptr %stk1_r, ptr %stk1_c)
  %pj0r = getelementptr inbounds [8 x i32], ptr %stk_r, i64 0, i64 %jdrl_64
  %pj0c = getelementptr inbounds [8 x i32], ptr %stk_c, i64 0, i64 %jdrl_64
  %pj1r = getelementptr inbounds [8 x i32], ptr %stk1_r, i64 0, i64 %jdrl_64
  %pj1c = getelementptr inbounds [8 x i32], ptr %stk1_c, i64 0, i64 %jdrl_64
  %j_rm0r = load i32, ptr %pj0r, align 4
  %j_rm0c = load i32, ptr %pj0c, align 4
  %j_rm1r = load i32, ptr %pj1r, align 4
  %j_rm1c = load i32, ptr %pj1c, align 4
  %p_prec_j = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 17
  %prec_j   = load i32, ptr %p_prec_j, align 4
  %cm_is_onn = icmp eq i32 %cm_s, 0
  br i1 %cm_is_onn, label %comp_opfl_nn, label %comp_chk_onw
comp_opfl_nn:
  br label %comp_mv_done
comp_chk_onw:
  %cm_is_onw = icmp eq i32 %cm_s, 1
  br i1 %cm_is_onw, label %comp_opfl_nw, label %comp_chk_wn
comp_opfl_nw:
  %onw_amvd = icmp ne i32 %cp_amvd, 0
  br i1 %onw_amvd, label %comp_opfl_nw_a, label %comp_opfl_nw_s
comp_opfl_nw_a:
  call void @avm_read_amvd(ptr %ictx, ptr %m, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  br label %comp_opfl_nw_m
comp_opfl_nw_s:
  %onw_fm_pk = call i32 @avm_read_flex_mvres(ptr %ictx, ptr %core, ptr %m, i32 %upd, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_l, i1 %in_bot, i1 %in_rgt, i32 %prec_j)
  %onw_prec  = and i32 %onw_fm_pk, 255
  %onw_mvpf  = lshr i32 %onw_fm_pk, 8
  call void @avm_read_shell_mvd(ptr %ictx, ptr %m, i32 %onw_prec, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  br label %comp_opfl_nw_m
comp_opfl_nw_m:
  %onw_mvpf_m = phi i32 [ 1, %comp_opfl_nw_a ], [ %onw_mvpf, %comp_opfl_nw_s ]
  %onw_prec_m = phi i32 [ %prec_j, %comp_opfl_nw_a ], [ %onw_prec, %comp_opfl_nw_s ]
  %onw_dr1 = load i32, ptr %mvd_r, align 4
  %onw_dc1 = load i32, ptr %mvd_c, align 4
  %onw_p_e = select i1 %onw_amvd, i32 6, i32 %onw_prec_m
  %onw_r1r = call i32 @avm_mv_reduce_prec_16(i32 %j_rm1r, i32 %onw_p_e)
  %onw_r1c = call i32 @avm_mv_reduce_prec_16(i32 %j_rm1c, i32 %onw_p_e)
  %onw_nm1r = add i32 %onw_r1r, %onw_dr1
  %onw_nm1c = add i32 %onw_r1c, %onw_dc1
  br label %comp_mv_done
comp_chk_wn:
  %cm_is_wn = icmp eq i32 %cm_s, 2
  br i1 %cm_is_wn, label %comp_rd_wn, label %comp_chk_jnt
comp_chk_jnt:
  %cm_is_jn = icmp eq i32 %cm_s, 5
  br i1 %cm_is_jn, label %comp_rd_jnt, label %comp_rd_ww
comp_rd_jnt:
  ; JOINT_NEWMV (5): 1 MVD for larger-absrefdist ref, projected + jmvd_scaled to other ref!
  %jn_amvd = icmp ne i32 %cp_amvd, 0
  br i1 %jn_amvd, label %comp_rd_jnt_a, label %comp_rd_jnt_s
comp_rd_jnt_a:
  call void @avm_read_amvd(ptr %ictx, ptr %m, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  br label %comp_rd_jnt_m
comp_rd_jnt_s:
  %jn_fm_pk = call i32 @avm_read_flex_mvres(ptr %ictx, ptr %core, ptr %m, i32 %upd, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_l, i1 %in_bot, i1 %in_rgt, i32 %prec_j)
  %jn_prec  = and i32 %jn_fm_pk, 255
  %jn_mvpf  = lshr i32 %jn_fm_pk, 8
  call void @avm_read_shell_mvd_mag(ptr %ictx, ptr %m, i32 %jn_prec, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  %jn_dr_mag = load i32, ptr %mvd_r, align 4
  %jn_dc_mag = load i32, ptr %mvd_c, align 4
  %jn_dr_nz0 = icmp ne i32 %jn_dr_mag, 0
  %jn_dc_nz0 = icmp ne i32 %jn_dc_mag, 0
  %jn_dr_nzi = zext i1 %jn_dr_nz0 to i32
  %jn_dc_nzi = zext i1 %jn_dc_nz0 to i32
  %jn_nnzc   = add i32 %jn_dr_nzi, %jn_dc_nzi
  %jn_msd_b  = and i32 %s18_cav, 8388608
  %jn_msd_en = icmp ne i32 %jn_msd_b, 0
  %jn_msd_d0 = icmp eq i32 %drl0_f, 0
  %jn_msd_nz = icmp sge i32 %jn_nnzc, 1
  %jn_p_ibc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 160
  %jn_ibc_v  = load i32, ptr %jn_p_ibc, align 4
  %jn_sct_b  = and i32 %jn_ibc_v, 256
  %jn_nsct   = icmp eq i32 %jn_sct_b, 0
  %jn_p0_ok  = icmp slt i32 %prec_j, 6
  %jn_p1_ok  = icmp slt i32 %jn_prec, 5
  %jn_mm_ok  = icmp eq i32 %cp_mm_wc, 0
  %jn_mg0    = and i1 %jn_msd_en, %jn_msd_d0
  %jn_mg1    = and i1 %jn_msd_nz, %jn_nsct
  %jn_mg2    = and i1 %jn_p0_ok, %jn_p1_ok
  %jn_mg3    = and i1 %jn_mg0, %jn_mg1
  %jn_mg4    = and i1 %jn_mg2, %jn_mm_ok
  %jn_msd_ok = and i1 %jn_mg3, %jn_mg4
  %jn_eff_n  = select i1 %jn_msd_ok, i32 %jn_nnzc, i32 5
  %jn_sum_m0 = add i32 %jn_dr_mag, %jn_dc_mag
  %jn_sh_m0  = sub i32 6, %jn_prec
  %jn_sum_mv = ashr i32 %jn_sum_m0, %jn_sh_m0
  %jn_sum_p  = and i32 %jn_sum_mv, 1
  br i1 %jn_dr_nz0, label %jn_msd_y, label %jn_msd_chk_x
jn_msd_y:
  %jn_y_der = icmp eq i32 1, %jn_eff_n
  br i1 %jn_y_der, label %jn_msd_y_done, label %jn_msd_y_bit
jn_msd_y_bit:
  %jn_sy_b = call i32 @avm_v15_msac_read_bit(ptr %m)
  br label %jn_msd_y_done
jn_msd_y_done:
  %jn_sy_fin = phi i32 [ %jn_sum_p, %jn_msd_y ], [ %jn_sy_b, %jn_msd_y_bit ]
  %jn_sy_neg = icmp ne i32 %jn_sy_fin, 0
  %jn_dr_neg = sub i32 0, %jn_dr_mag
  %jn_dr_s   = select i1 %jn_sy_neg, i32 %jn_dr_neg, i32 %jn_dr_mag
  store i32 %jn_dr_s, ptr %mvd_r, align 4
  br label %jn_msd_chk_x
jn_msd_chk_x:
  %jn_nnzc2 = phi i32 [ 0, %comp_rd_jnt_s ], [ 1, %jn_msd_y_done ]
  br i1 %jn_dc_nz0, label %jn_msd_x, label %comp_rd_jnt_msd_done
jn_msd_x:
  %jn_nnzc2_n = add i32 %jn_nnzc2, 1
  %jn_x_der   = icmp eq i32 %jn_nnzc2_n, %jn_eff_n
  br i1 %jn_x_der, label %jn_msd_x_done, label %jn_msd_x_bit
jn_msd_x_bit:
  %jn_sx_b = call i32 @avm_v15_msac_read_bit(ptr %m)
  br label %jn_msd_x_done
jn_msd_x_done:
  %jn_sx_fin = phi i32 [ %jn_sum_p, %jn_msd_x ], [ %jn_sx_b, %jn_msd_x_bit ]
  %jn_sx_neg = icmp ne i32 %jn_sx_fin, 0
  %jn_dc_neg = sub i32 0, %jn_dc_mag
  %jn_dc_s   = select i1 %jn_sx_neg, i32 %jn_dc_neg, i32 %jn_dc_mag
  store i32 %jn_dc_s, ptr %mvd_c, align 4
  br label %comp_rd_jnt_msd_done
comp_rd_jnt_msd_done:
  br label %comp_rd_jnt_m
comp_rd_jnt_m:
  %jn_mvpf_m = phi i32 [ 1, %comp_rd_jnt_a ], [ %jn_mvpf, %comp_rd_jnt_msd_done ]
  %jn_prec_m = phi i32 [ %prec_j, %comp_rd_jnt_a ], [ %jn_prec, %comp_rd_jnt_msd_done ]
  %jn_dr = load i32, ptr %mvd_r, align 4
  %jn_dc = load i32, ptr %mvd_c, align 4
  %jn_a0 = call i32 @llvm.abs.i32(i32 %rd0c, i1 false)
  %jn_a1 = call i32 @llvm.abs.i32(i32 %rd1c, i1 false)
  %jn_st1 = icmp slt i32 %jn_a0, %jn_a1
  %jn_oth0 = select i1 %jn_st1, i32 %jn_a0, i32 %jn_a1
  %jn_cod0 = select i1 %jn_st1, i32 %jn_a1, i32 %jn_a0
  %jn_d0n = icmp slt i32 %rd0c, 0
  %jn_d1n = icmp slt i32 %rd1c, 0
  %jn_opp = xor i1 %jn_d0n, %jn_d1n
  %jn_on  = sub i32 0, %jn_oth0
  %jn_os  = select i1 %jn_opp, i32 %jn_on, i32 %jn_oth0
  %jn_na  = call i32 @llvm.smax.i32(i32 %jn_os, i32 -31)
  %jn_num = call i32 @llvm.smin.i32(i32 %jn_na, i32 31)
  %jn_den = call i32 @llvm.smin.i32(i32 %jn_cod0, i32 31)
  %jn_or0 = call i32 @avm_scale_mv_comp(i32 %jn_dr, i32 %jn_num, i32 %jn_den)
  %jn_oc0 = call i32 @avm_scale_mv_comp(i32 %jn_dc, i32 %jn_num, i32 %jn_den)
  %jn_or_x2 = shl i32 %jn_or0, 1
  %jn_oc_x2 = shl i32 %jn_oc0, 1
  %jn_or_d2 = sdiv i32 %jn_or0, 2
  %jn_oc_d2 = sdiv i32 %jn_oc0, 2
  %js_1 = icmp eq i32 %jnt_sm, 1
  %js_2 = icmp eq i32 %jnt_sm, 2
  %js_3 = icmp eq i32 %jnt_sm, 3
  %js_4 = icmp eq i32 %jnt_sm, 4
  %jn_or_s1 = select i1 %js_1, i32 %jn_or_x2, i32 %jn_or0
  %jn_or_s  = select i1 %js_3, i32 %jn_or_d2, i32 %jn_or_s1
  %jn_oc_s1 = select i1 %js_2, i32 %jn_oc_x2, i32 %jn_oc0
  %jn_oc_s  = select i1 %js_4, i32 %jn_oc_d2, i32 %jn_oc_s1
  %jn_or_a1 = select i1 %js_1, i32 %jn_or_x2, i32 %jn_or0
  %jn_or_a  = select i1 %js_2, i32 %jn_or_d2, i32 %jn_or_a1
  %jn_oc_a1 = select i1 %js_1, i32 %jn_oc_x2, i32 %jn_oc0
  %jn_oc_a  = select i1 %js_2, i32 %jn_oc_d2, i32 %jn_oc_a1
  %jn_or    = select i1 %jn_amvd, i32 %jn_or_a, i32 %jn_or_s
  %jn_oc    = select i1 %jn_amvd, i32 %jn_oc_a, i32 %jn_oc_s
  %jn_d0r = select i1 %jn_st1, i32 %jn_or, i32 %jn_dr
  %jn_d0c = select i1 %jn_st1, i32 %jn_oc, i32 %jn_dc
  %jn_d1r = select i1 %jn_st1, i32 %jn_dr, i32 %jn_or
  %jn_d1c = select i1 %jn_st1, i32 %jn_dc, i32 %jn_oc
  %jn_p_e = select i1 %jn_amvd, i32 6, i32 %jn_prec_m
  %jn_p0  = select i1 %jn_st1, i32 6, i32 %jn_p_e
  %jn_p1  = select i1 %jn_st1, i32 %jn_p_e, i32 6
  %jn_r0r = call i32 @avm_mv_reduce_prec_16(i32 %j_rm0r, i32 %jn_p0)
  %jn_r0c = call i32 @avm_mv_reduce_prec_16(i32 %j_rm0c, i32 %jn_p0)
  %jn_r1r = call i32 @avm_mv_reduce_prec_16(i32 %j_rm1r, i32 %jn_p1)
  %jn_r1c = call i32 @avm_mv_reduce_prec_16(i32 %j_rm1c, i32 %jn_p1)
  %jn_mv0r = add i32 %jn_r0r, %jn_d0r
  %jn_mv0c = add i32 %jn_r0c, %jn_d0c
  %jn_mv1r = add i32 %jn_r1r, %jn_d1r
  %jn_mv1c = add i32 %jn_r1c, %jn_d1c
  %jn_cw_ok = icmp eq i32 %jnt_sm, 0
  %cm_rmv_k_jn = select i1 %cm_opfl_sw_b, i32 99, i32 3
  br label %comp_mv_done
comp_rd_wn:
  ; NEWMV_NEARMV (2): mv0 = j_rm0 + mvd0, mv1 = j_rm1 (flags = 1024 | 2048 = 3072)
  %wn_amvd = icmp ne i32 %cp_amvd, 0
  br i1 %wn_amvd, label %comp_rd_wn_a, label %comp_rd_wn_s
comp_rd_wn_a:
  call void @avm_read_amvd(ptr %ictx, ptr %m, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  br label %comp_rd_wn_m
comp_rd_wn_s:
  %wn_fm_pk = call i32 @avm_read_flex_mvres(ptr %ictx, ptr %core, ptr %m, i32 %upd, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_l, i1 %in_bot, i1 %in_rgt, i32 %prec_j)
  %wn_prec  = and i32 %wn_fm_pk, 255
  %wn_mvpf  = lshr i32 %wn_fm_pk, 8
  call void @avm_read_shell_mvd(ptr %ictx, ptr %m, i32 %wn_prec, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  br label %comp_rd_wn_m
comp_rd_wn_m:
  %wn_mvpf_m = phi i32 [ 1, %comp_rd_wn_a ], [ %wn_mvpf, %comp_rd_wn_s ]
  %wn_prec_m = phi i32 [ %prec_j, %comp_rd_wn_a ], [ %wn_prec, %comp_rd_wn_s ]
  %wn_dr0 = load i32, ptr %mvd_r, align 4
  %wn_dc0 = load i32, ptr %mvd_c, align 4
  %wn_p_e = select i1 %wn_amvd, i32 6, i32 %wn_prec_m
  %wn_r0r = call i32 @avm_mv_reduce_prec_16(i32 %j_rm0r, i32 %wn_p_e)
  %wn_r0c = call i32 @avm_mv_reduce_prec_16(i32 %j_rm0c, i32 %wn_p_e)
  %wn_mv0r = add i32 %wn_r0r, %wn_dr0
  %wn_mv0c = add i32 %wn_r0c, %wn_dc0
  %cm_rmv_k_wn = select i1 %cm_opfl_sw_b, i32 5, i32 1
  br label %comp_mv_done
comp_rd_ww:
  ; NEWMV_NEWMV (4): mvd0, mvd1 (amvd or shell mvd_mag + signs)
  %ww_amvd = icmp ne i32 %cp_amvd, 0
  br i1 %ww_amvd, label %comp_rd_ww_a, label %comp_rd_ww_s
comp_rd_ww_a:
  call void @avm_read_amvd_mag(ptr %ictx, ptr %m, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  call void @avm_read_amvd_mag(ptr %ictx, ptr %m, i32 %upd, ptr %mvd1_r, ptr %mvd1_c)
  call void @avm_read_shell_mvd_signs(ptr %m, ptr %mvd_r, ptr %mvd_c)
  call void @avm_read_shell_mvd_signs(ptr %m, ptr %mvd1_r, ptr %mvd1_c)
  br label %comp_rd_ww_m
comp_rd_ww_s:
  %ww_fm_pk = call i32 @avm_read_flex_mvres(ptr %ictx, ptr %core, ptr %m, i32 %upd, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_l, i1 %in_bot, i1 %in_rgt, i32 %prec_j)
  %ww_prec  = and i32 %ww_fm_pk, 255
  %ww_mvpf  = lshr i32 %ww_fm_pk, 8
  call void @avm_read_shell_mvd_mag(ptr %ictx, ptr %m, i32 %ww_prec, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  call void @avm_read_shell_mvd_mag(ptr %ictx, ptr %m, i32 %ww_prec, i32 %upd, ptr %mvd1_r, ptr %mvd1_c)
  %ww_m0r_u = load i32, ptr %mvd_r, align 4
  %ww_m0c_u = load i32, ptr %mvd_c, align 4
  %ww_m1r_u = load i32, ptr %mvd1_r, align 4
  %ww_m1c_u = load i32, ptr %mvd1_c, align 4
  %ww_nz0r  = icmp ne i32 %ww_m0r_u, 0
  %ww_nz0c  = icmp ne i32 %ww_m0c_u, 0
  %ww_nz1r  = icmp ne i32 %ww_m1r_u, 0
  %ww_nz1c  = icmp ne i32 %ww_m1c_u, 0
  %ww_z0r   = zext i1 %ww_nz0r to i32
  %ww_z0c   = zext i1 %ww_nz0c to i32
  %ww_z1r   = zext i1 %ww_nz1r to i32
  %ww_z1c   = zext i1 %ww_nz1c to i32
  %ww_nnz0  = add i32 %ww_z0r, %ww_z0c
  %ww_nnz1  = add i32 %ww_z1r, %ww_z1c
  %ww_nnzc  = add i32 %ww_nnz0, %ww_nnz1
  %ww_msd_b = and i32 %s18_cav, 8388608
  %ww_msd_e = icmp ne i32 %ww_msd_b, 0
  %ww_msd_d = icmp eq i32 %drl0_f, 0
  %ww_msd_4 = icmp sge i32 %ww_nnzc, 4
  %ww_p_ibc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 160
  %ww_ibc_v = load i32, ptr %ww_p_ibc, align 4
  %ww_sct_b = and i32 %ww_ibc_v, 256
  %ww_nsct  = icmp eq i32 %ww_sct_b, 0
  %ww_p0_ok = icmp slt i32 %prec_j, 6
  %ww_p1_ok = icmp slt i32 %ww_prec, 5
  %ww_mm_ok = icmp eq i32 %cp_mm_wc, 0
  %ww_mg0   = and i1 %ww_msd_e, %ww_msd_d
  %ww_mg1   = and i1 %ww_msd_4, %ww_nsct
  %ww_mg2   = and i1 %ww_p0_ok, %ww_p1_ok
  %ww_mg3   = and i1 %ww_mg0, %ww_mg1
  %ww_mg4   = and i1 %ww_mg2, %ww_mm_ok
  %ww_msd_ok = and i1 %ww_mg3, %ww_mg4
  %ww_sum0  = add i32 %ww_m0r_u, %ww_m0c_u
  %ww_sum1  = add i32 %ww_m1r_u, %ww_m1c_u
  %ww_sum_m = add i32 %ww_sum0, %ww_sum1
  %ww_sh_m  = sub i32 6, %ww_prec
  %ww_sum_s = ashr i32 %ww_sum_m, %ww_sh_m
  %ww_sum_p = and i32 %ww_sum_s, 1
  call void @avm_read_shell_mvd_signs(ptr %m, ptr %mvd_r, ptr %mvd_c)
  br i1 %ww_nz1r, label %ww_sign_1r, label %ww_chk_1c
ww_sign_1r:
  %ww_s1r_b = call i32 @avm_v15_msac_read_bit(ptr %m)
  %ww_s1r_n = icmp ne i32 %ww_s1r_b, 0
  %ww_m1r_n = sub i32 0, %ww_m1r_u
  %ww_m1r_s = select i1 %ww_s1r_n, i32 %ww_m1r_n, i32 %ww_m1r_u
  store i32 %ww_m1r_s, ptr %mvd1_r, align 4
  br label %ww_chk_1c
ww_chk_1c:
  br i1 %ww_nz1c, label %ww_sign_1c, label %comp_rd_ww_msd_done
ww_sign_1c:
  br i1 %ww_msd_ok, label %ww_sign_1c_done, label %ww_sign_1c_bit
ww_sign_1c_bit:
  %ww_s1c_b = call i32 @avm_v15_msac_read_bit(ptr %m)
  br label %ww_sign_1c_done
ww_sign_1c_done:
  %ww_s1c_f = phi i32 [ %ww_sum_p, %ww_sign_1c ], [ %ww_s1c_b, %ww_sign_1c_bit ]
  %ww_s1c_n = icmp ne i32 %ww_s1c_f, 0
  %ww_m1c_n = sub i32 0, %ww_m1c_u
  %ww_m1c_s = select i1 %ww_s1c_n, i32 %ww_m1c_n, i32 %ww_m1c_u
  store i32 %ww_m1c_s, ptr %mvd1_c, align 4
  br label %comp_rd_ww_msd_done
comp_rd_ww_msd_done:
  br label %comp_rd_ww_m
comp_rd_ww_m:
  %ww_mvpf_m = phi i32 [ 1, %comp_rd_ww_a ], [ %ww_mvpf, %comp_rd_ww_msd_done ]
  %ww_prec_m = phi i32 [ %prec_j, %comp_rd_ww_a ], [ %ww_prec, %comp_rd_ww_msd_done ]
  %ww_dr0 = load i32, ptr %mvd_r, align 4
  %ww_dc0 = load i32, ptr %mvd_c, align 4
  %ww_dr1 = load i32, ptr %mvd1_r, align 4
  %ww_dc1 = load i32, ptr %mvd1_c, align 4
  %ww_p_e = select i1 %ww_amvd, i32 6, i32 %ww_prec_m
  %ww_r0r = call i32 @avm_mv_reduce_prec_16(i32 %j_rm0r, i32 %ww_p_e)
  %ww_r0c = call i32 @avm_mv_reduce_prec_16(i32 %j_rm0c, i32 %ww_p_e)
  %ww_r1r = call i32 @avm_mv_reduce_prec_16(i32 %j_rm1r, i32 %ww_p_e)
  %ww_r1c = call i32 @avm_mv_reduce_prec_16(i32 %j_rm1c, i32 %ww_p_e)
  %ww_mv0r = add i32 %ww_r0r, %ww_dr0
  %ww_mv0c = add i32 %ww_r0c, %ww_dc0
  %ww_mv1r = add i32 %ww_r1r, %ww_dr1
  %ww_mv1c = add i32 %ww_r1c, %ww_dc1
  %cm_rmv_k_ww = select i1 %cm_opfl_sw_b, i32 6, i32 2
  br label %comp_mv_done
cdrl1_loop:
  %cd1_i = phi i32 [ %cd1_start, %cdrl0_done ], [ %cd1_in, %cdrl1_cont ]
  %cd1_v = phi i32 [ %cd1_start, %cdrl0_done ], [ %cd1_vn, %cdrl1_cont ]
  %cd1_d = icmp sge i32 %cd1_i, %mdrl_c
  br i1 %cd1_d, label %cdrl1_done, label %cdrl1_body
cdrl1_body:
  %cd1_t  = call i32 @llvm.smin.i32(i32 %cd1_i, i32 2)
  %cd1_o0 = mul i32 %cd1_t, 30
  %cd1_o1 = mul i32 %cr_ctx, 6
  %cd1_o  = add i32 %cd1_o0, %cd1_o1
  %cd1_64 = zext i32 %cd1_o to i64
  %p_cd1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %cd1_64
  %cd1_b  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cd1, i32 2, i32 %upd)
  %cd1_vn = add i32 %cd1_i, %cd1_b
  %cd1_z  = icmp eq i32 %cd1_b, 0
  br i1 %cd1_z, label %cdrl1_done, label %cdrl1_cont
cdrl1_cont:
  %cd1_in = add i32 %cd1_i, 1
  br label %cdrl1_loop
cdrl1_done:
  %drl1_f = phi i32 [ %cd1_v, %cdrl1_loop ], [ %cd1_vn, %cdrl1_body ]
  %drl0_64 = zext i32 %drl0_f to i64
  %drl1_64 = zext i32 %drl1_f to i64
  ; Two independent single-ref refmvs_find (dav2d decode.c:1403)
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %cp_ref0, ptr %stk_r, ptr %stk_c)
  %p_cr0r = getelementptr inbounds [8 x i32], ptr %stk_r, i64 0, i64 %drl0_64
  %p_cr0c = getelementptr inbounds [8 x i32], ptr %stk_c, i64 0, i64 %drl0_64
  %c_rm0r = load i32, ptr %p_cr0r, align 4
  %c_rm0c = load i32, ptr %p_cr0c, align 4
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %cp_ref1, ptr %stk_r, ptr %stk_c)
  %p_cr1r = getelementptr inbounds [8 x i32], ptr %stk_r, i64 0, i64 %drl1_64
  %p_cr1c = getelementptr inbounds [8 x i32], ptr %stk_c, i64 0, i64 %drl1_64
  %c_rm1r = load i32, ptr %p_cr1r, align 4
  %c_rm1c = load i32, ptr %p_cr1c, align 4
  %cm_is_nn = icmp eq i32 %cm_s, 0
  br i1 %cm_is_nn, label %comp_mv_done, label %comp_rd_mvd1

comp_rd_mvd1:
  ; NEARMV_NEWMV (1): mv0 = c_rm0, mv1 = c_rm1 + mvd1
  %p_prec_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 17
  %prec_c   = load i32, ptr %p_prec_c, align 4
  %nw_amvd  = icmp ne i32 %cp_amvd, 0
  br i1 %nw_amvd, label %comp_rd_mvd1_a, label %comp_rd_mvd1_s
comp_rd_mvd1_a:
  call void @avm_read_amvd(ptr %ictx, ptr %m, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  br label %comp_rd_mvd1_m
comp_rd_mvd1_s:
  %nw_fm_pk = call i32 @avm_read_flex_mvres(ptr %ictx, ptr %core, ptr %m, i32 %upd, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_l, i1 %in_bot, i1 %in_rgt, i32 %prec_c)
  %nw_prec  = and i32 %nw_fm_pk, 255
  %nw_mvpf  = lshr i32 %nw_fm_pk, 8
  call void @avm_read_shell_mvd(ptr %ictx, ptr %m, i32 %nw_prec, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  br label %comp_rd_mvd1_m
comp_rd_mvd1_m:
  %nw_mvpf_m = phi i32 [ 1, %comp_rd_mvd1_a ], [ %nw_mvpf, %comp_rd_mvd1_s ]
  %nw_prec_m = phi i32 [ %prec_c, %comp_rd_mvd1_a ], [ %nw_prec, %comp_rd_mvd1_s ]
  %c_dr1 = load i32, ptr %mvd_r, align 4
  %c_dc1 = load i32, ptr %mvd_c, align 4
  %nw_p_e = select i1 %nw_amvd, i32 6, i32 %nw_prec_m
  %c_r1r = call i32 @avm_mv_reduce_prec_16(i32 %c_rm1r, i32 %nw_p_e)
  %c_r1c = call i32 @avm_mv_reduce_prec_16(i32 %c_rm1c, i32 %nw_p_e)
  %c_nm1r = add i32 %c_r1r, %c_dr1
  %c_nm1c = add i32 %c_r1c, %c_dc1
  br label %comp_mv_done

comp_mv_done:
  %cm_ref0   = phi i32 [ %cp_ref0, %comp_gm_mv ], [ %cp_ref0, %cdrl1_done ], [ %cp_ref0, %comp_rd_mvd1_m ], [ %cp_ref0, %comp_opfl_nn ], [ %cp_ref0, %comp_opfl_nw_m ], [ %cp_ref0, %comp_rd_wn_m ], [ %cp_ref0, %comp_rd_ww_m ], [ %cp_ref0, %comp_rd_jnt_m ], [ %sm_r0_f, %sm_ref_done ]
  %cm_ref1   = phi i32 [ %cp_ref1, %comp_gm_mv ], [ %cp_ref1, %cdrl1_done ], [ %cp_ref1, %comp_rd_mvd1_m ], [ %cp_ref1, %comp_opfl_nn ], [ %cp_ref1, %comp_opfl_nw_m ], [ %cp_ref1, %comp_rd_wn_m ], [ %cp_ref1, %comp_rd_ww_m ], [ %cp_ref1, %comp_rd_jnt_m ], [ %sm_r1_f, %sm_ref_done ]
  %cm_cp_fl  = phi i32 [ 1088, %comp_gm_mv ], [ 1024, %cdrl1_done ], [ 5120, %comp_rd_mvd1_m ], [ 1024, %comp_opfl_nn ], [ 5120, %comp_opfl_nw_m ], [ 3072, %comp_rd_wn_m ], [ 7168, %comp_rd_ww_m ], [ 3072, %comp_rd_jnt_m ], [ 9216, %sm_ref_done ]
  %cm_sk_tx  = phi i32 [ %skip_txfm, %comp_gm_mv ], [ %skip_txfm, %cdrl1_done ], [ %skip_txfm, %comp_rd_mvd1_m ], [ %skip_txfm, %comp_opfl_nn ], [ %skip_txfm, %comp_opfl_nw_m ], [ %skip_txfm, %comp_rd_wn_m ], [ %skip_txfm, %comp_rd_ww_m ], [ %skip_txfm, %comp_rd_jnt_m ], [ %sm_skip_tx, %sm_ref_done ]
  %cm_mv0r   = phi i32 [ %cgm_0r, %comp_gm_mv ], [ %c_rm0r, %cdrl1_done ], [ %c_rm0r, %comp_rd_mvd1_m ], [ %j_rm0r, %comp_opfl_nn ], [ %j_rm0r, %comp_opfl_nw_m ], [ %wn_mv0r, %comp_rd_wn_m ], [ %ww_mv0r, %comp_rd_ww_m ], [ %jn_mv0r, %comp_rd_jnt_m ], [ %sm_mv0r, %sm_ref_done ]
  %cm_mv0c   = phi i32 [ %cgm_0c, %comp_gm_mv ], [ %c_rm0c, %cdrl1_done ], [ %c_rm0c, %comp_rd_mvd1_m ], [ %j_rm0c, %comp_opfl_nn ], [ %j_rm0c, %comp_opfl_nw_m ], [ %wn_mv0c, %comp_rd_wn_m ], [ %ww_mv0c, %comp_rd_ww_m ], [ %jn_mv0c, %comp_rd_jnt_m ], [ %sm_mv0c, %sm_ref_done ]
  %cm_mv1r   = phi i32 [ %cgm_1r, %comp_gm_mv ], [ %c_rm1r, %cdrl1_done ], [ %c_nm1r, %comp_rd_mvd1_m ], [ %j_rm1r, %comp_opfl_nn ], [ %onw_nm1r, %comp_opfl_nw_m ], [ %j_rm1r, %comp_rd_wn_m ], [ %ww_mv1r, %comp_rd_ww_m ], [ %jn_mv1r, %comp_rd_jnt_m ], [ %sm_mv1r, %sm_ref_done ]
  %cm_mv1c   = phi i32 [ %cgm_1c, %comp_gm_mv ], [ %c_rm1c, %cdrl1_done ], [ %c_nm1c, %comp_rd_mvd1_m ], [ %j_rm1c, %comp_opfl_nn ], [ %onw_nm1c, %comp_opfl_nw_m ], [ %j_rm1c, %comp_rd_wn_m ], [ %ww_mv1c, %comp_rd_ww_m ], [ %jn_mv1c, %comp_rd_jnt_m ], [ %sm_mv1c, %sm_ref_done ]
  %cm_is_skm = phi i1  [ false, %comp_gm_mv ], [ false, %cdrl1_done ], [ false, %comp_rd_mvd1_m ], [ false, %comp_opfl_nn ], [ false, %comp_opfl_nw_m ], [ false, %comp_rd_wn_m ], [ false, %comp_rd_ww_m ], [ false, %comp_rd_jnt_m ], [ true, %sm_ref_done ]
  %cm_has_cw = phi i1  [ false, %comp_gm_mv ], [ true, %cdrl1_done ], [ false, %comp_rd_mvd1_m ], [ false, %comp_opfl_nn ], [ false, %comp_opfl_nw_m ], [ false, %comp_rd_wn_m ], [ false, %comp_rd_ww_m ], [ %jn_cw_ok, %comp_rd_jnt_m ], [ false, %sm_ref_done ]
  %cm_cwp0   = phi i32 [ 8, %comp_gm_mv ], [ 8, %cdrl1_done ], [ 8, %comp_rd_mvd1_m ], [ 8, %comp_opfl_nn ], [ 8, %comp_opfl_nw_m ], [ 8, %comp_rd_wn_m ], [ 8, %comp_rd_ww_m ], [ 8, %comp_rd_jnt_m ], [ %sm_cwp, %sm_ref_done ]
  %cm_amvd_f = phi i32 [ 0, %comp_gm_mv ], [ 0, %cdrl1_done ], [ %cp_amvd, %comp_rd_mvd1_m ], [ 0, %comp_opfl_nn ], [ %cp_amvd, %comp_opfl_nw_m ], [ %cp_amvd, %comp_rd_wn_m ], [ %cp_amvd, %comp_rd_ww_m ], [ %cp_amvd, %comp_rd_jnt_m ], [ 0, %sm_ref_done ]
  %cm_mvpf_f = phi i32 [ 1, %comp_gm_mv ], [ 1, %cdrl1_done ], [ %nw_mvpf_m, %comp_rd_mvd1_m ], [ 1, %comp_opfl_nn ], [ %onw_mvpf_m, %comp_opfl_nw_m ], [ %wn_mvpf_m, %comp_rd_wn_m ], [ %ww_mvpf_m, %comp_rd_ww_m ], [ %jn_mvpf_m, %comp_rd_jnt_m ], [ 1, %sm_ref_done ]
  %cm_rmv_k  = phi i32 [ -1, %comp_gm_mv ], [ 99, %cdrl1_done ], [ 0, %comp_rd_mvd1_m ], [ 99, %comp_opfl_nn ], [ 4, %comp_opfl_nw_m ], [ %cm_rmv_k_wn, %comp_rd_wn_m ], [ %cm_rmv_k_ww, %comp_rd_ww_m ], [ %cm_rmv_k_jn, %comp_rd_jnt_m ], [ -1, %sm_ref_done ]
  %cm_op_sw_b = phi i1  [ false, %comp_gm_mv ], [ false, %cdrl1_done ], [ false, %comp_rd_mvd1_m ], [ true, %comp_opfl_nn ], [ true, %comp_opfl_nw_m ], [ %cm_opfl_sw_b, %comp_rd_wn_m ], [ %cm_opfl_sw_b, %comp_rd_ww_m ], [ %cm_opfl_sw_b, %comp_rd_jnt_m ], [ false, %sm_ref_done ]
  %cm_is_jnt_f = phi i1 [ false, %comp_gm_mv ], [ false, %cdrl1_done ], [ false, %comp_rd_mvd1_m ], [ false, %comp_opfl_nn ], [ false, %comp_opfl_nw_m ], [ false, %comp_rd_wn_m ], [ false, %comp_rd_ww_m ], [ true, %comp_rd_jnt_m ], [ false, %sm_ref_done ]
  %cm_mm_f   = phi i32 [ 0, %comp_gm_mv ], [ %cp_mm_wc, %cdrl1_done ], [ %cp_mm_wc, %comp_rd_mvd1_m ], [ %cp_mm_wc, %comp_opfl_nn ], [ %cp_mm_wc, %comp_opfl_nw_m ], [ %cp_mm_wc, %comp_rd_wn_m ], [ %cp_mm_wc, %comp_rd_ww_m ], [ %cp_mm_wc, %comp_rd_jnt_m ], [ 0, %sm_ref_done ]
  %cm_mm_z   = icmp eq i32 %cm_mm_f, 0
  %p_s16_cw  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16_cw    = load i32, ptr %p_s16_cw, align 4
  ; Normative AV2 RefineMV (dav2d decode.c:3009-3048)
  %s16_rmvb  = and i32 %s16_cw, 33554432
  %seq_rmv_on = icmp ne i32 %s16_rmvb, 0
  %rmv_min_mi = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %rmv_area_mi = mul i32 %bw_mi, %bh_mi
  %rmv_sz0   = icmp sge i32 %rmv_min_mi, 2
  %rmv_sz1   = icmp sgt i32 %rmv_area_mi, 4
  %rmv_m_ok  = icmp sge i32 %cm_rmv_k, 0
  %cm_ref0_64 = zext i32 %cm_ref0 to i64
  %cm_ref1_64 = zext i32 %cm_ref1 to i64
  %p_rd0_rm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cm_ref0_64
  %p_rd1_rm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cm_ref1_64
  %rd0_rm    = load i32, ptr %p_rd0_rm, align 4
  %rd1_rm    = load i32, ptr %p_rd1_rm, align 4
  %n_rd1_rm  = sub i32 0, %rd1_rm
  %rmv_sym0  = icmp eq i32 %rd0_rm, %n_rd1_rm
  %rmv_sym1  = icmp ne i32 %rd0_rm, 0
  %op_type_rm0 = lshr i32 %s16_cw, 28
  %op_type_rm  = and i32 %op_type_rm0, 3
  %op_rm_is_sw = icmp eq i32 %op_type_rm, 1
  %not_op_sw   = xor i1 %cm_op_sw_b, true
  %rmv_not_imp = icmp ne i32 %cm_rmv_k, 99
  %rmv_sw_b0   = and i1 %op_rm_is_sw, %not_op_sw
  %rmv_sw_blk  = and i1 %rmv_sw_b0, %rmv_not_imp
  %rmv_sw_ok   = xor i1 %rmv_sw_blk, true
  %rmv_e0    = and i1 %seq_rmv_on, %rmv_sz0
  %rmv_e1    = and i1 %rmv_sz1, %rmv_m_ok
  %rmv_e2    = and i1 %rmv_sym0, %rmv_sym1
  %rmv_e3    = and i1 %rmv_e0, %rmv_e1
  %rmv_e4    = and i1 %rmv_e3, %rmv_e2
  %rmv_e5    = and i1 %rmv_e4, %rmv_sw_ok
  %rmv_elig  = and i1 %rmv_e5, %cm_mm_z
  br i1 %rmv_elig, label %rmv_chk_imp, label %rmv_rd_done
rmv_chk_imp:
  %rmv_is_nn = icmp eq i32 %cm_rmv_k, 99
  br i1 %rmv_is_nn, label %rmv_rd_done, label %rmv_rd_bit
rmv_rd_bit:
  %rmv_co    = mul i32 %cm_rmv_k, 6
  %rmv_co64  = zext i32 %rmv_co to i64
  %p_rmvc    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 %rmv_co64
  %rmv_sym   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_rmvc, i32 2, i32 %upd)
  br label %rmv_rd_done
rmv_rd_done:
  %cm_rmv_f  = phi i32 [ 0, %comp_mv_done ], [ 2, %rmv_chk_imp ], [ %rmv_sym, %rmv_rd_bit ]
  ; Normative AV2 COMP_INTER_SEG / masked_compound (dav2d/src/decode.c:3052-3082)
  %p_s34_mc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 34
  %s34_mc    = load i32, ptr %p_s34_mc, align 4
  %seq_mc_b  = and i32 %s34_mc, 4194304
  %seq_mc_on = icmp ne i32 %seq_mc_b, 0
  %mc_rmv_ok = icmp ne i32 %cm_rmv_f, 1
  %mc_nskm   = xor i1 %cm_is_skm, true
  %mc_nopfl  = xor i1 %cm_op_sw_b, true
  %mc_amvd_nz = icmp ne i32 %cm_amvd_f, 0
  %mc_jnt_am = and i1 %cm_is_jnt_f, %mc_amvd_nz
  %mc_njnt_a = xor i1 %mc_jnt_am, true
  %mc_e0     = and i1 %seq_mc_on, %mc_nskm
  %mc_e1     = and i1 %rmv_sz0, %mc_rmv_ok
  %mc_e2     = and i1 %mc_e0, %mc_e1
  %mc_e3     = and i1 %mc_e2, %mc_nopfl
  %mc_elig   = and i1 %mc_e3, %mc_njnt_a
  br i1 %mc_elig, label %mc_rd_mask, label %mc_rd_done
mc_rd_mask:
  %mc_ctx    = call i32 @avm_calc_comp_type_ctx(ptr %ictx, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %cm_ref0, i32 %cm_ref1)
  %mc_co     = mul i32 %mc_ctx, 6
  %mc_co64   = zext i32 %mc_co to i64
  %p_mcc     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 87, i64 %mc_co64
  %has_msk   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mcc, i32 2, i32 %upd)
  %has_msk_b = icmp ne i32 %has_msk, 0
  br i1 %has_msk_b, label %mc_rd_type, label %mc_rd_done
mc_rd_type:
  %mc_max_mi = call i32 @llvm.smax.i32(i32 %bw_mi, i32 %bh_mi)
  %mc_has_w  = icmp sle i32 %mc_max_mi, 16
  br i1 %mc_has_w, label %mc_rd_wtd, label %mc_rd_seg
mc_rd_wtd:
  %p_mcwc    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 88, i64 0
  %mc_wtd    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mcwc, i32 2, i32 %upd)
  %mc_is_wdg = icmp eq i32 %mc_wtd, 0
  br i1 %mc_is_wdg, label %mc_rd_wedge, label %mc_rd_seg
mc_rd_wedge:
  %w_idx     = call i32 @avm_read_wedge_idx(ptr %ictx, ptr %m, i32 %upd)
  %w_sgn     = call i32 @avm_v15_msac_read_bit(ptr %m)
  br label %mc_rd_done
mc_rd_seg:
  %mc_sgn    = call i32 @avm_v15_msac_read_bit(ptr %m)
  br label %mc_rd_done
mc_rd_done:
  %cm_ct_f   = phi i32 [ 0, %rmv_rd_done ], [ 0, %mc_rd_mask ], [ 1, %mc_rd_seg ], [ 2, %mc_rd_wedge ]
  %cm_ms_f   = phi i32 [ 0, %rmv_rd_done ], [ 0, %mc_rd_mask ], [ %mc_sgn, %mc_rd_seg ], [ %w_sgn, %mc_rd_wedge ]
  %cm_widx_f = phi i32 [ 0, %rmv_rd_done ], [ 0, %mc_rd_mask ], [ 0, %mc_rd_seg ], [ %w_idx, %mc_rd_wedge ]
  %cm_is_avg = icmp eq i32 %cm_ct_f, 0
  %cm_no_rmv = icmp eq i32 %cm_rmv_f, 0
  %s16_cwb   = and i32 %s16_cw, 16777216
  %seq_cwp_on = icmp ne i32 %s16_cwb, 0
  %rd_cwp_0  = and i1 %cm_has_cw, %seq_cwp_on
  %rd_cwp_1  = and i1 %rd_cwp_0, %cm_no_rmv
  %rd_cwp_2  = and i1 %rd_cwp_1, %cm_is_avg
  %rd_cwp_go = and i1 %rd_cwp_2, %mc_nopfl
  br i1 %rd_cwp_go, label %cwp_rd_loop, label %cwp_rd_done
cwp_rd_loop:
  %cw_i = phi i32 [ 0, %mc_rd_done ], [ %cw_in, %cwp_rd_cont ]
  %cw_o = mul i32 %cw_i, 6
  %cw_o64 = zext i32 %cw_o to i64
  %p_cwc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 75, i64 %cw_o64
  %cw_b = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cwc, i32 2, i32 %upd)
  %cw_z = icmp eq i32 %cw_b, 0
  br i1 %cw_z, label %cwp_rd_map, label %cwp_rd_cont
cwp_rd_cont:
  %cw_in = add i32 %cw_i, 1
  %cw_lt4 = icmp slt i32 %cw_in, 4
  br i1 %cw_lt4, label %cwp_rd_loop, label %cwp_rd_map
cwp_rd_map:
  %cw_n = phi i32 [ %cw_i, %cwp_rd_loop ], [ 4, %cwp_rd_cont ]
  %p_rd0_cw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cm_ref0_64
  %p_rd1_cw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cm_ref1_64
  %rd0_cw   = load i32, ptr %p_rd0_cw, align 4
  %rd1_cw   = load i32, ptr %p_rd1_cw, align 4
  %cw_p0 = icmp sgt i32 %rd0_cw, 0
  %cw_p1 = icmp sgt i32 %rd1_cw, 0
  %cw_n0 = icmp slt i32 %rd0_cw, 0
  %cw_n1 = icmp slt i32 %rd1_cw, 0
  %cw_pp = and i1 %cw_p0, %cw_p1
  %cw_nn = and i1 %cw_n0, %cw_n1
  %cw_ss = or i1 %cw_pp, %cw_nn
  %cw_ss_off = select i1 %cw_ss, i32 5, i32 0
  %cw_tidx = add i32 %cw_ss_off, %cw_n
  %cw_t64  = zext i32 %cw_tidx to i64
  %p_cwt   = getelementptr inbounds [10 x i8], ptr @avm_cwp_wt_tbl, i64 0, i64 %cw_t64
  %cwt8    = load i8, ptr %p_cwt, align 1
  %cwt32   = sext i8 %cwt8 to i32
  br label %cwp_rd_done
cwp_rd_done:
  %cm_cwp_f  = phi i32 [ %cm_cwp0, %mc_rd_done ], [ %cwt32, %cwp_rd_map ]
  ; Normative AV2 OPFL (frame opfl_refine_type in bits 28..29 of s16_cw; disabled if cwp_idx != 8 per decode.c:3114)
  %s16_op0   = lshr i32 %s16_cw, 28
  %s16_op    = and i32 %s16_op0, 3
  %op_is_all = icmp eq i32 %s16_op, 2
  %op_is_sw  = icmp eq i32 %s16_op, 1
  %op_sw_on  = and i1 %op_is_sw, %cm_op_sw_b
  %op_is_en  = or i1 %op_is_all, %op_sw_on
  %op_s0     = icmp sle i32 %rd0_rm, 0
  %op_s1     = icmp sle i32 %rd1_rm, 0
  %op_opp    = xor i1 %op_s0, %op_s1
  %op_cw8    = icmp eq i32 %cm_cwp_f, 8
  %op_e0     = and i1 %op_is_en, %rmv_sz0
  %op_e1     = and i1 %rmv_m_ok, %op_opp
  %op_e2     = and i1 %op_e0, %op_e1
  %op_e3     = and i1 %op_e2, %op_cw8
  %cm_opfl_f = and i1 %op_e3, %cm_is_avg
  %p_fif_sm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 18
  %fif_cm0   = load i32, ptr %p_fif_sm, align 4
  ; AV2 spec (dav2d decode.c:3490-3506): skip_mode OR refine_mv OR opfl forces SHARP (2)!
  ; Otherwise if subpel_filter_mode == SWITCHABLE (3): read filter if cm != GLOBALMV_GLOBALMV (or min==4), else REGULAR (0)!
  %cm_rmv_nz = icmp ne i32 %cm_rmv_f, 0
  %force_sh0 = or i1 %cm_is_skm, %cm_rmv_nz
  %force_sh  = or i1 %force_sh0, %cm_opfl_f
  br i1 %force_sh, label %cm_if_sharp, label %cm_if_chk_sw
cm_if_sharp:
  br label %ifilt_done
cm_if_chk_sw:
  %cm_is_sw  = icmp eq i32 %fif_cm0, 3
  %cm_sz1_f  = icmp eq i32 %rmv_min_mi, 1
  %cm_has_sf = or i1 %rmv_m_ok, %cm_sz1_f
  %cm_rd_sf0 = and i1 %cm_is_sw, %cm_has_sf
  %cm_rd_sf  = and i1 %cm_rd_sf0, %cm_mm_z
  br i1 %cm_rd_sf, label %cm_rd_ifilt, label %cm_if_def
cm_rd_ifilt:
  %cm_if_ctx = call i32 @avm_calc_filter_ctx(ptr %ictx, i32 %mi_row, i1 %has_a, i32 %afl, i32 %a_r1, i1 %has_l, i32 %lfl, i32 %l_r1, i1 %ok_lb, i32 %flb, i32 %lb_r1, i1 %ok_ar, i32 %far, i32 %ar_r1, i32 %cm_ref0, i1 true)
  %cm_swo    = mul i32 %cm_if_ctx, 7
  %cm_sw64   = zext i32 %cm_swo to i64
  %p_cmswc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 5, i64 %cm_sw64
  %cm_blk_if = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_cmswc, i32 3, i32 %upd)
  br label %ifilt_done
cm_if_def:
  %fif_cm_d  = select i1 %cm_is_sw, i32 0, i32 %fif_cm0
  br label %ifilt_done

single_ref_path:
  ; 2. read_single_ref (uses neighbors_line_buffer[0..1]!)
  %p_nt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %ntot = load i32, ptr %p_nt, align 4
  %nt_m1 = sub i32 %ntot, 1
  %n0_rf0 = lshr i32 %n0_fl, 2
  %n0_rf1 = and i32 %n0_rf0, 15
  %n0_inter_b = icmp ne i32 %n0_is_i, 0
  %n0_ntip = icmp ne i32 %n0_rf1, 7
  %n0_has_r0 = and i1 %has_n0, %n0_inter_b
  %n0_has_r  = and i1 %n0_has_r0, %n0_ntip
  %n1_rf0 = lshr i32 %n1_fl, 2
  %n1_rf1 = and i32 %n1_rf0, 15
  %n1_inter_b = icmp ne i32 %n1_is_i, 0
  %n1_ntip = icmp ne i32 %n1_rf1, 7
  %n1_has_r0 = and i1 %has_n1, %n1_inter_b
  %n1_has_r  = and i1 %n1_has_r0, %n1_ntip
  br label %sref_loop
sref_loop:
  %sri = phi i32 [ 0, %single_ref_path ], [ %sri_n, %sref_next ]
  %sr_d = icmp sge i32 %sri, %nt_m1
  br i1 %sr_d, label %sref_done, label %sref_body
sref_body:
  %n0_cp0 = and i32 %n0_fl, 1024
  %n0_isc = icmp ne i32 %n0_cp0, 0
  %n1_cp0 = and i32 %n1_fl, 1024
  %n1_isc = icmp ne i32 %n1_cp0, 0
  %sri_e1_n0 = icmp eq i32 %n0_r1, %sri
  %sri_l1_n0 = icmp sgt i32 %n0_r1, %sri
  %sri_e1_n1 = icmp eq i32 %n1_r1, %sri
  %sri_l1_n1 = icmp sgt i32 %n1_r1, %sri
  %aeq = icmp eq i32 %n0_rf1, %sri
  %agt = icmp sgt i32 %n0_rf1, %sri
  %leq = icmp eq i32 %n1_rf1, %sri
  %lgt = icmp sgt i32 %n1_rf1, %sri
  %ac_eq = and i1 %n0_has_r, %aeq
  %lc_eq = and i1 %n1_has_r, %leq
  %ac_gt = and i1 %n0_has_r, %agt
  %lc_gt = and i1 %n1_has_r, %lgt
  %ac_c1e0 = and i1 %n0_has_r, %n0_isc
  %ac_c1e  = and i1 %ac_c1e0, %sri_e1_n0
  %lc_c1e0 = and i1 %n1_has_r, %n1_isc
  %lc_c1e  = and i1 %lc_c1e0, %sri_e1_n1
  %ac_c1g  = and i1 %ac_c1e0, %sri_l1_n0
  %lc_c1g  = and i1 %lc_c1e0, %sri_l1_n1
  %tc0 = zext i1 %ac_eq to i32
  %tc1 = zext i1 %lc_eq to i32
  %tc2 = zext i1 %ac_c1e to i32
  %tc3 = zext i1 %lc_c1e to i32
  %this_c0 = add i32 %tc0, %tc1
  %this_c1 = add i32 %tc2, %tc3
  %this_c = add i32 %this_c0, %this_c1
  %nc0 = zext i1 %ac_gt to i32
  %nc1 = zext i1 %lc_gt to i32
  %nc2 = zext i1 %ac_c1g to i32
  %nc3 = zext i1 %lc_c1g to i32
  %next_c0 = add i32 %nc0, %nc1
  %next_c1 = add i32 %nc2, %nc3
  %next_c = add i32 %next_c0, %next_c1
  %c_eq = icmp eq i32 %this_c, %next_c
  %c_lt = icmp slt i32 %this_c, %next_c
  %rc0 = select i1 %c_lt, i32 0, i32 2
  %rctx = select i1 %c_eq, i32 1, i32 %rc0
  ; single_ref_cdf[rctx][sri]: stride = 36 * rctx + 6 * sri
  %sr_o0 = mul i32 %rctx, 36
  %sr_o1 = mul i32 %sri, 6
  %sr_o = add i32 %sr_o0, %sr_o1
  %sr_64 = zext i32 %sr_o to i64
  %p_src = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 2, i64 %sr_64
  %srb = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_src, i32 2, i32 %upd)
  %srb_1 = icmp ne i32 %srb, 0
  br i1 %srb_1, label %sref_done, label %sref_next
sref_next:
  %sri_n = add i32 %sri, 1
  br label %sref_loop
sref_done:
  %ref_frame = phi i32 [ %nt_m1, %sref_loop ], [ %sri, %sref_body ]

  ; 3. av2_find_mode_ctx (4 spatial neighbors: (bw_mi-1,-1), (-1,bw_mi-1), (0,-1), (-1,0))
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
  br label %mctx_eval
mctx_eval:
  %mode_ctx = call i32 @avm_calc_sngl_mode_ctx(i1 %has_a, i32 %afl, i32 %a_r1, i1 %has_l, i32 %lfl, i32 %l_r1, i32 %flb, i32 %lb_r1, i32 %far, i32 %ar_r1, i32 %ref_frame)
  %p_fmm_d  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 82
  %fmm_d    = load i32, ptr %p_fmm_d, align 4
  %p_sbm_w  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %sbm_w    = load i32, ptr %p_sbm_w, align 4
  %mr_sbm_w = and i32 %mi_row, %sbm_w
  %ht_sb_w  = icmp ne i32 %mr_sbm_w, 0
  %w_pk     = call i32 @avm_v15_get_warp_ctx_and_ext(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i1 %has_a, i32 %afl, i1 %has_l, i32 %lfl, i1 %ok_ar, i32 %far, i1 %ok_lb, i32 %flb, i32 %ref_frame, i1 %ht_sb_w, i32 %a_r1, i32 %ar_r1, i32 %l_r1, i32 %lb_r1)
  %w_ctx    = and i32 %w_pk, 7
  %has_cs_ext_i = and i32 %w_pk, 256
  %has_cs_ext   = icmp ne i32 %has_cs_ext_i, 0
  %w_min_mi = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %w_ok0    = icmp sge i32 %w_min_mi, 2
  %w_fmm    = and i32 %fmm_d, 512
  %w_ok1    = icmp ne i32 %w_fmm, 0
  %w_ok     = and i1 %w_ok0, %w_ok1
  br i1 %w_ok, label %rd_allow_warp, label %rd_sngl_mode

rd_allow_warp:
  %w_co     = mul i32 %w_ctx, 6
  %w_co64   = zext i32 %w_co to i64
  %p_wc     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %w_co64
  %allow_w  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wc, i32 2, i32 %upd)
  %is_aw    = icmp ne i32 %allow_w, 0
  br i1 %is_aw, label %rd_warp_newmv, label %rd_sngl_mode

rd_warp_newmv:
  %p_wnc    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 30
  %wn_sym   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wnc, i32 2, i32 %upd)
  %is_wn    = icmp eq i32 %wn_sym, 0
  %w_mode   = select i1 %is_wn, i32 4, i32 3
  br label %mode_decided

rd_sngl_mode:
  ; 4. read_inter_mode: 0=NEARMV, 1=GLOBALMV, 2=NEWMV
  %im_o = mul i32 %mode_ctx, 7
  %im_64 = zext i32 %im_o to i64
  %p_imc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3, i64 %im_64
  %sngl_mode = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_imc, i32 3, i32 %upd)
  br label %mode_decided

mode_decided:
  %mode = phi i32 [ %w_mode, %rd_warp_newmv ], [ %sngl_mode, %rd_sngl_mode ]
  %is_le_new = icmp sle i32 %mode, 2
  br i1 %is_le_new, label %chk_interintra, label %do_warp_mode

chk_interintra:
  ; 4z. Normative AV2 single-ref amvd (dav2d decode.c:3212-3222)
  %p_s18_am = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_amv  = load i32, ptr %p_s18_am, align 4
  %amvd_seq = and i32 %s18_amv, 1048576
  %amvd_s_b = icmp ne i32 %amvd_seq, 0
  %is_new_a = icmp eq i32 %mode, 2
  %amvd_go  = and i1 %amvd_s_b, %is_new_a
  br i1 %amvd_go, label %rd_amvd_s, label %chk_bawp

rd_amvd_s:
  %am_ctx  = call i32 @avm_get_amvd_ctx_nx(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_a, i1 %has_l, i1 %ok_lb, i1 %ok_ar, i32 %afl, i32 %lfl, i32 %flb, i32 %far, i32 %ref_frame)
  %am_co   = mul i32 %am_ctx, 6
  %am_co64 = zext i32 %am_co to i64
  %p_amc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122, i64 %am_co64
  %amvd_v  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_amc, i32 2, i32 %upd)
  br label %chk_bawp

chk_bawp:
  %amvd_s = phi i32 [ 0, %chk_interintra ], [ %amvd_v, %rd_amvd_s ]
  ; 4a. Normative AV2 BAWP (dav2d decode.c:3230-3252)
  %bawp_en0 = and i32 %fmm_d, 256
  %bawp_en1 = icmp ne i32 %bawp_en0, 0
  %bw_not_gm = icmp ne i32 %mode, 1
  %bawp_g0 = and i1 %bawp_en1, %bw_not_gm
  %bawp_g1 = and i1 %bawp_g0, %w_ok0
  br i1 %bawp_g1, label %rd_bawp, label %chk_ii_go

rd_bawp:
  %p_bw0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 204
  %bw_v0  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_bw0, i32 2, i32 %upd)
  %bw_nz  = icmp ne i32 %bw_v0, 0
  br i1 %bw_nz, label %rd_bawp_ex, label %chk_ii_go

rd_bawp_ex:
  %bw_is2 = icmp eq i32 %mode, 2
  %bw_c_n = sub i32 2, %amvd_s
  %bw_ctx = select i1 %bw_is2, i32 %bw_c_n, i32 0
  %bw_co0 = mul i32 %bw_ctx, 6
  %bw_co1 = add i32 %bw_co0, 216
  %bw_co64 = zext i32 %bw_co1 to i64
  %p_bwex = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 %bw_co64
  %bw_exv = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_bwex, i32 2, i32 %upd)
  %bw_ex1 = icmp ne i32 %bw_exv, 0
  br i1 %bw_ex1, label %rd_bawp_sc, label %rd_bawp_uv

rd_bawp_sc:
  %p_bwsc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 234
  %_bw_sc = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_bwsc, i32 2, i32 %upd)
  %bw_sc_v = add i32 2, %_bw_sc
  %bw_cs   = shl i32 %bw_ctx, 2
  %bw_exp_y = or i32 %bw_sc_v, %bw_cs
  br label %rd_bawp_uv

rd_bawp_uv:
  %bawp_y_uv = phi i32 [ 1, %rd_bawp_ex ], [ %bw_exp_y, %rd_bawp_sc ]
  %bw_hc = icmp ne i32 %cbs_ii, -1
  br i1 %bw_hc, label %rd_bawp_uv_sym, label %after_interintra

rd_bawp_uv_sym:
  %p_bw1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 210
  %_bw_uv = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_bw1, i32 2, i32 %upd)
  br label %after_interintra

chk_ii_go:
  ; 4b. Normative AV2 MM_INTERINTRA (dav2d decode.c:3256-3280, BEFORE drl/mvd!)
  ; Enabled when (frame_hdr->motion_modes & 2) && bw4*bh4 > 2 && max(bw4,bh4) <= 16
  %fmm_ii   = and i32 %fmm_d, 2
  %ii_en0   = icmp ne i32 %fmm_ii, 0
  %ii_max4  = call i32 @llvm.smax.i32(i32 %bw_mi, i32 %bh_mi)
  %ii_ok1   = icmp sgt i32 %area_mi, 2
  %ii_ok2   = icmp sle i32 %ii_max4, 16
  %ii_ok01  = and i1 %ii_en0, %ii_ok1
  %ii_ok    = and i1 %ii_ok01, %ii_ok2
  br i1 %ii_ok, label %rd_interintra, label %after_interintra

rd_interintra:
  ; size_group_lookup[bs]: min(3, min(bw_sh, bh_sh) + (max-min >= 3 ? 1 : 0))
  %ii_minsh = call i32 @llvm.smin.i32(i32 %bw_sh, i32 %bh_sh)
  %ii_maxsh = call i32 @llvm.smax.i32(i32 %bw_sh, i32 %bh_sh)
  %ii_dsh   = sub i32 %ii_maxsh, %ii_minsh
  %ii_r8    = icmp sge i32 %ii_dsh, 3
  %ii_add   = zext i1 %ii_r8 to i32
  %ii_sg0   = add i32 %ii_minsh, %ii_add
  %ii_sg    = call i32 @llvm.smin.i32(i32 %ii_sg0, i32 3)
  %ii_co    = mul i32 %ii_sg, 6
  %ii_co64  = zext i32 %ii_co to i64
  %p_ii_c   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 %ii_co64
  %is_ii_b  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_ii_c, i32 2, i32 %upd)
  %is_ii_on = icmp ne i32 %is_ii_b, 0
  br i1 %is_ii_on, label %rd_ii_mode, label %after_interintra

rd_ii_mode:
  %iim_co   = shl i32 %ii_sg, 3
  %iim_co64 = zext i32 %iim_co to i64
  %p_iimc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 84, i64 %iim_co64
  %ii_mv    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_iimc, i32 4, i32 %upd)
  %ii_min4  = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %ii_hw    = icmp sgt i32 %ii_min4, 1
  br i1 %ii_hw, label %rd_ii_wedge, label %after_interintra

rd_ii_wedge:
  %p_iiwc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 85, i64 0
  %_ii_w    = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_iiwc, i32 2, i32 %upd)
  %ii_w_nz  = icmp ne i32 %_ii_w, 0
  br i1 %ii_w_nz, label %rd_ii_widx, label %after_interintra

rd_ii_widx:
  %_ii_widx = call i32 @avm_read_wedge_idx(ptr %ictx, ptr %m, i32 %upd)
  br label %after_interintra

do_warp_mode:
  %is_wn_mm = icmp eq i32 %mode, 4
  %do_w_ext = and i1 %is_wn_mm, %has_cs_ext
  br i1 %do_w_ext, label %chk_w_extend, label %rd_w_ref_idx

chk_w_extend:
  %fmm_wext = and i32 %fmm_d, 16
  %has_wext = icmp ne i32 %fmm_wext, 0
  br i1 %has_wext, label %rd_w_extend, label %chk_w_causal

rd_w_extend:
  %wext_c0  = lshr i32 %w_pk, 9
  %wext_ctx = and i32 %wext_c0, 3
  %wext_o0  = mul i32 %wext_ctx, 6
  %wext_off = add i32 60, %wext_o0
  %wext_o64 = zext i32 %wext_off to i64
  %p_wexc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %wext_o64
  %wext_sym = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wexc, i32 2, i32 %upd)
  %is_wext  = icmp ne i32 %wext_sym, 0
  br i1 %is_wext, label %after_warp_mm, label %chk_w_causal

chk_w_causal:
  %fmm_wc   = and i32 %fmm_d, 12
  %has_wcd  = icmp eq i32 %fmm_wc, 12
  br i1 %has_wcd, label %rd_w_causal, label %chk_w_c_only

rd_w_causal:
  %wcs_c0   = lshr i32 %w_pk, 11
  %wcs_ctx  = and i32 %wcs_c0, 3
  %wcs_o0   = mul i32 %wcs_ctx, 6
  %wcs_off  = add i32 78, %wcs_o0
  %wcs_o64  = zext i32 %wcs_off to i64
  %p_wcsc   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %wcs_o64
  %wcs_sym  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wcsc, i32 2, i32 %upd)
  %wcs_nz   = icmp ne i32 %wcs_sym, 0
  %wcs_mm   = select i1 %wcs_nz, i32 2, i32 3
  br label %after_warp_mm

chk_w_c_only:
  %fmm_wco  = and i32 %fmm_d, 4
  %wcs_co   = icmp ne i32 %fmm_wco, 0
  %wco_mm   = select i1 %wcs_co, i32 2, i32 3
  br label %after_warp_mm

after_warp_mm:
  %w_mm_v   = phi i32 [ 4, %rd_w_extend ], [ %wcs_mm, %rd_w_causal ], [ %wco_mm, %chk_w_c_only ]
  %is_w_dl  = icmp eq i32 %w_mm_v, 3
  br i1 %is_w_dl, label %rd_w_ref_idx, label %warp_mm_done

rd_w_ref_idx:
  %w_mm_dl  = phi i32 [ 3, %do_warp_mode ], [ 3, %after_warp_mm ]
  br label %wri_lp

wri_lp:
  %wri = phi i32 [ 0, %rd_w_ref_idx ], [ %wri_n, %wri_next ]
  %wri_lt3 = icmp slt i32 %wri, 3
  br i1 %wri_lt3, label %wri_body, label %wri_done

wri_body:
  %wri_o  = mul i32 %wri, 6
  %wri_o2 = add i32 %wri_o, 36
  %wri_64 = zext i32 %wri_o2 to i64
  %p_wric = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %wri_64
  %wri_b  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wric, i32 2, i32 %upd)
  %wri_z  = icmp eq i32 %wri_b, 0
  br i1 %wri_z, label %wri_done, label %wri_next

wri_next:
  %wri_n = add i32 %wri, 1
  br label %wri_lp

wri_done:
  %warp_ref_idx = phi i32 [ %wri, %wri_lp ], [ %wri, %wri_body ]
  br label %warp_mm_done

warp_mm_done:
  %w_mm_fin   = phi i32 [ %w_mm_v, %after_warp_mm ], [ %w_mm_dl, %wri_done ]
  %w_ridx_fin = phi i32 [ 0, %after_warp_mm ], [ %warp_ref_idx, %wri_done ]
  %is_wmv     = icmp eq i32 %mode, 3
  %wri_lt2    = icmp slt i32 %w_ridx_fin, 2
  %rd_wmvd    = and i1 %is_wmv, %wri_lt2
  br i1 %rd_wmvd, label %rd_warpmv_mvd, label %after_interintra

rd_warpmv_mvd:
  %p_wmvd_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 54
  %wmvd_sym = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wmvd_c, i32 2, i32 %upd)
  br label %after_interintra

after_interintra:
  %ref_frame_af = phi i32 [ %ref_frame, %rd_bawp_uv ], [ %ref_frame, %rd_bawp_uv_sym ], [ %ref_frame, %chk_ii_go ], [ %ref_frame, %rd_interintra ], [ %ref_frame, %rd_ii_mode ], [ %ref_frame, %rd_ii_wedge ], [ %ref_frame, %rd_ii_widx ], [ %ref_frame, %warp_mm_done ], [ %ref_frame, %rd_warpmv_mvd ], [ 7, %tip_sref_path ], [ 7, %tip_amvd_rd ]
  %mode_af      = phi i32 [ %mode, %rd_bawp_uv ], [ %mode, %rd_bawp_uv_sym ], [ %mode, %chk_ii_go ], [ %mode, %rd_interintra ], [ %mode, %rd_ii_mode ], [ %mode, %rd_ii_wedge ], [ %mode, %rd_ii_widx ], [ %mode, %warp_mm_done ], [ %mode, %rd_warpmv_mvd ], [ %tip_mode_v, %tip_sref_path ], [ 2, %tip_amvd_rd ]
  %mode_ctx_af  = phi i32 [ %mode_ctx, %rd_bawp_uv ], [ %mode_ctx, %rd_bawp_uv_sym ], [ %mode_ctx, %chk_ii_go ], [ %mode_ctx, %rd_interintra ], [ %mode_ctx, %rd_ii_mode ], [ %mode_ctx, %rd_ii_wedge ], [ %mode_ctx, %rd_ii_widx ], [ %mode_ctx, %warp_mm_done ], [ %mode_ctx, %rd_warpmv_mvd ], [ 0, %tip_sref_path ], [ 0, %tip_amvd_rd ]
  %ii_mode_s = phi i32 [ -1, %rd_bawp_uv ], [ -1, %rd_bawp_uv_sym ], [ -1, %chk_ii_go ], [ -1, %rd_interintra ], [ %ii_mv, %rd_ii_mode ], [ %ii_mv, %rd_ii_wedge ], [ %ii_mv, %rd_ii_widx ], [ -1, %warp_mm_done ], [ -1, %rd_warpmv_mvd ], [ -1, %tip_sref_path ], [ -1, %tip_amvd_rd ]
  %ii_widx_s = phi i32 [ -1, %rd_bawp_uv ], [ -1, %rd_bawp_uv_sym ], [ -1, %chk_ii_go ], [ -1, %rd_interintra ], [ -1, %rd_ii_mode ], [ -1, %rd_ii_wedge ], [ %_ii_widx, %rd_ii_widx ], [ -1, %warp_mm_done ], [ -1, %rd_warpmv_mvd ], [ -1, %tip_sref_path ], [ -1, %tip_amvd_rd ]
  %mm_s      = phi i32 [ 0, %rd_bawp_uv ], [ 0, %rd_bawp_uv_sym ], [ 0, %chk_ii_go ], [ 0, %rd_interintra ], [ 1, %rd_ii_mode ], [ 1, %rd_ii_wedge ], [ 1, %rd_ii_widx ], [ %w_mm_fin, %warp_mm_done ], [ %w_mm_fin, %rd_warpmv_mvd ], [ 0, %tip_sref_path ], [ 0, %tip_amvd_rd ]
  %wmvd_s    = phi i32 [ 0, %rd_bawp_uv ], [ 0, %rd_bawp_uv_sym ], [ 0, %chk_ii_go ], [ 0, %rd_interintra ], [ 0, %rd_ii_mode ], [ 0, %rd_ii_wedge ], [ 0, %rd_ii_widx ], [ 0, %warp_mm_done ], [ %wmvd_sym, %rd_warpmv_mvd ], [ 0, %tip_sref_path ], [ 0, %tip_amvd_rd ]
  %wri_s     = phi i32 [ 0, %rd_bawp_uv ], [ 0, %rd_bawp_uv_sym ], [ 0, %chk_ii_go ], [ 0, %rd_interintra ], [ 0, %rd_ii_mode ], [ 0, %rd_ii_wedge ], [ 0, %rd_ii_widx ], [ %w_ridx_fin, %warp_mm_done ], [ %w_ridx_fin, %rd_warpmv_mvd ], [ 0, %tip_sref_path ], [ 0, %tip_amvd_rd ]
  %amvd_sr   = phi i32 [ %amvd_s, %rd_bawp_uv ], [ %amvd_s, %rd_bawp_uv_sym ], [ %amvd_s, %chk_ii_go ], [ %amvd_s, %rd_interintra ], [ %amvd_s, %rd_ii_mode ], [ %amvd_s, %rd_ii_wedge ], [ %amvd_s, %rd_ii_widx ], [ 0, %warp_mm_done ], [ 0, %rd_warpmv_mvd ], [ 0, %tip_sref_path ], [ %tip_amvd_v, %tip_amvd_rd ]
  %bawp_y_s  = phi i32 [ %bawp_y_uv, %rd_bawp_uv ], [ %bawp_y_uv, %rd_bawp_uv_sym ], [ 0, %chk_ii_go ], [ 0, %rd_interintra ], [ 0, %rd_ii_mode ], [ 0, %rd_ii_wedge ], [ 0, %rd_ii_widx ], [ 0, %warp_mm_done ], [ 0, %rd_warpmv_mvd ], [ 0, %tip_sref_path ], [ 0, %tip_amvd_rd ]
  %bawp_uv_s = phi i32 [ 0, %rd_bawp_uv ], [ %_bw_uv, %rd_bawp_uv_sym ], [ 0, %chk_ii_go ], [ 0, %rd_interintra ], [ 0, %rd_ii_mode ], [ 0, %rd_ii_wedge ], [ 0, %rd_ii_widx ], [ 0, %warp_mm_done ], [ 0, %rd_warpmv_mvd ], [ 0, %tip_sref_path ], [ 0, %tip_amvd_rd ]

  ; 5. Build spatial MV reference stack + read DRL + decode MVD
  %is_gm = icmp eq i32 %mode_af, 1
  br i1 %is_gm, label %sr_gm_mv, label %need_drl
sr_gm_mv:
  call void @avm_cur_gmv_2d(ptr %ictx, i32 %ref_frame_af, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %mvd_r, ptr %mvd_c)
  %sgm_r = load i32, ptr %mvd_r, align 4
  %sgm_c = load i32, ptr %mvd_c, align 4
  br label %mv_done

need_drl:
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref_frame_af, ptr %stk_r, ptr %stk_c)
  %wl_mm = icmp sgt i32 %mm_s, 1
  %wl_rf = icmp slt i32 %ref_frame_af, 7
  %wl_go = and i1 %wl_mm, %wl_rf
  br i1 %wl_go, label %do_warp_list, label %after_warp_list
do_warp_list:
  %_wl_cnt = call i32 @avm_setup_warp_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref_frame_af, i32 %r0_b, i32 0, ptr %warp_list)
  br label %after_warp_list
after_warp_list:
  %is_warpmv_drl = icmp eq i32 %mode_af, 3
  br i1 %is_warpmv_drl, label %drl_done_wmv, label %drl_start

drl_done_wmv:
  br label %drl_done

drl_start:
  %p_mdrl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 21
  %mdrl = load i32, ptr %p_mdrl, align 4
  br label %drl_loop
drl_loop:
  %di = phi i32 [ 0, %drl_start ], [ %di_n, %drl_cont ]
  %drl_idx = phi i32 [ 0, %drl_start ], [ %drl_n, %drl_cont ]
  %drl_d = icmp sge i32 %di, %mdrl
  br i1 %drl_d, label %drl_done, label %drl_body
drl_body:
  %dt = call i32 @llvm.smin.i32(i32 %di, i32 2)
  ; drl_cdf[dt][mode_ctx]: stride = 30 * dt + 6 * mode_ctx (or tip_drl_cdf[dt] when ref_frame_af == 7)
  %do0 = mul i32 %dt, 30
  %do1 = mul i32 %mode_ctx_af, 6
  %do = add i32 %do0, %do1
  %do64 = zext i32 %do to i64
  %p_dc_n = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %do64
  %tdo0 = mul i32 %dt, 6
  %tdo  = add i32 %tdo0, 24
  %tdo64 = zext i32 %tdo to i64
  %p_dc_t = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 %tdo64
  %drl_is_tip = icmp eq i32 %ref_frame_af, 7
  %p_dc = select i1 %drl_is_tip, ptr %p_dc_t, ptr %p_dc_n
  %db = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_dc, i32 2, i32 %upd)
  %drl_n = add i32 %di, %db
  %db_z = icmp eq i32 %db, 0
  br i1 %db_z, label %drl_done, label %drl_cont
drl_cont:
  %di_n = add i32 %di, 1
  br label %drl_loop
drl_done:
  %ridx_f = phi i32 [ 0, %drl_done_wmv ], [ %drl_idx, %drl_loop ], [ %drl_n, %drl_body ]
  %ridx64 = zext i32 %ridx_f to i64
  %p_rmr = getelementptr inbounds [8 x i32], ptr %stk_r, i64 0, i64 %ridx64
  %p_rmc = getelementptr inbounds [8 x i32], ptr %stk_c, i64 0, i64 %ridx64
  %rmv_r_st = load i32, ptr %p_rmr, align 4
  %rmv_c_st = load i32, ptr %p_rmc, align 4
  %is_wmv_dr = icmp eq i32 %mode_af, 3
  br i1 %is_wmv_dr, label %calc_warpmv_2d, label %got_rmv
calc_warpmv_2d:
  %p_fww = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_fhw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fww = load i32, ptr %p_fww, align 4
  %fhw = load i32, ptr %p_fhw, align 4
  %fwwp7 = add i32 %fww, 7
  %fhwp7 = add i32 %fhw, 7
  %iw8_w2 = lshr i32 %fwwp7, 3
  %ih8_w2 = lshr i32 %fhwp7, 3
  %iw4_w2 = shl i32 %iw8_w2, 1
  %ih4_w2 = shl i32 %ih8_w2, 1
  %p_pr_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 17
  %pr_w = load i32, ptr %p_pr_w, align 4
  %wmvd_nz = icmp ne i32 %wmvd_s, 0
  %wmv_pr = select i1 %wmvd_nz, i32 %pr_w, i32 6
  %wri_m6 = mul i32 %wri_s, 6
  %wri_m6_64 = zext i32 %wri_m6 to i64
  %p_wmat_sel = getelementptr inbounds [24 x i32], ptr %warp_list, i64 0, i64 %wri_m6_64
  call void @avm_v15_get_warpmv_2d(ptr %p_wmat_sel, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 %iw4_w2, i32 %ih4_w2, i32 %wmv_pr, ptr %wmv_r, ptr %wmv_c)
  %wmv_rv = load i32, ptr %wmv_r, align 4
  %wmv_cv = load i32, ptr %wmv_c, align 4
  br label %got_rmv
got_rmv:
  %rmv_r = phi i32 [ %rmv_r_st, %drl_done ], [ %wmv_rv, %calc_warpmv_2d ]
  %rmv_c = phi i32 [ %rmv_c_st, %drl_done ], [ %wmv_cv, %calc_warpmv_2d ]
  %is_new0 = icmp eq i32 %mode_af, 2
  %is_new1 = icmp eq i32 %mode_af, 4
  %is_wmvd = icmp ne i32 %wmvd_s, 0
  %is_new2 = or i1 %is_new0, %is_new1
  %is_new  = or i1 %is_new2, %is_wmvd
  br i1 %is_new, label %rd_mvd, label %mv_done

rd_mvd:
  %p_prec = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 17
  %prec = load i32, ptr %p_prec, align 4
  %p_s18_fm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_fmv  = load i32, ptr %p_s18_fm, align 4
  %fmv_bit  = and i32 %s18_fmv, 2097152
  %fmv_en   = icmp ne i32 %fmv_bit, 0
  %prec_gt3 = icmp sgt i32 %prec, 3
  %not_amvd = icmp eq i32 %amvd_sr, 0
  %fmv_m_ok = or i1 %is_new0, %is_new1
  %fmv_g0   = and i1 %prec_gt3, %fmv_en
  %fmv_g1   = and i1 %fmv_g0, %not_amvd
  %fmv_go   = and i1 %fmv_g1, %fmv_m_ok
  br i1 %fmv_go, label %rd_flex_mvres, label %do_shell_mvd

rd_flex_mvres:
  %mp_pk   = call i32 @avm_get_mvprec_nb(ptr %ictx, ptr %core, i32 %mi_row, i32 %mi_col, i32 %r_bot, i32 %c_rgt, i1 %has_l, i1 %in_bot, i1 %in_rgt)
  %mpl_f   = and i32 %mp_pk, 3
  %mpa_f0r = lshr i32 %mp_pk, 8
  %mpa_f   = and i32 %mpa_f0r, 3
  %mp1_b   = and i32 %mpl_f, 1
  %mp2_b   = and i32 %mpa_f, 1
  %mp_ctx1 = add i32 %mp1_b, %mp2_b
  %mp_c1_o = mul i32 %mp_ctx1, 6
  %mp_c1_a = add i32 %mp_c1_o, 102
  %mp_c1_64 = zext i32 %mp_c1_a to i64
  %p_mpc1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %mp_c1_64
  %mp_def  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_mpc1, i32 2, i32 %upd)
  %mp_is_d = icmp ne i32 %mp_def, 0
  br i1 %mp_is_d, label %do_shell_mvd, label %rd_flex_rem

rd_flex_rem:
  %mp_or   = or i32 %mpl_f, %mpa_f
  %mp_ctx2 = lshr i32 %mp_or, 1
  %pm4     = sub i32 %prec, 4
  %rem_i0  = mul i32 %mp_ctx2, 3
  %rem_i1  = add i32 %rem_i0, %pm4
  %rem_o0  = mul i32 %rem_i1, 7
  %rem_o1  = add i32 %rem_o0, 120
  %rem_64  = zext i32 %rem_o1 to i64
  %p_remc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117, i64 %rem_64
  %rem_idx = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_remc, i32 3, i32 %upd)
  %is_p6   = icmp eq i32 %prec, 6
  %ri_0    = icmp eq i32 %rem_idx, 0
  %ri_1    = icmp eq i32 %rem_idx, 1
  %t0_v    = select i1 %ri_0, i32 3, i32 1
  %t0_v2   = select i1 %ri_1, i32 1, i32 0
  %t0_res  = select i1 %ri_0, i32 %t0_v, i32 %t0_v2
  %t1_v    = select i1 %ri_0, i32 4, i32 3
  %t1_v2   = select i1 %ri_1, i32 3, i32 1
  %t1_res  = select i1 %ri_0, i32 %t1_v, i32 %t1_v2
  %blk_p_r = select i1 %is_p6, i32 %t1_res, i32 %t0_res
  br label %do_shell_mvd

do_shell_mvd:
  %blk_prec = phi i32 [ %prec, %rd_mvd ], [ %prec, %rd_flex_mvres ], [ %blk_p_r, %rd_flex_rem ]
  %mvpf_s   = phi i32 [ 1, %rd_mvd ], [ 1, %rd_flex_mvres ], [ 2, %rd_flex_rem ]
  br i1 %not_amvd, label %do_shell_mvd_go, label %do_sngl_amvd
do_sngl_amvd:
  call void @avm_read_amvd(ptr %ictx, ptr %m, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  %sa_dr = load i32, ptr %mvd_r, align 4
  %sa_dc = load i32, ptr %mvd_c, align 4
  %sa_nmv_r = add i32 %rmv_r, %sa_dr
  %sa_nmv_c = add i32 %rmv_c, %sa_dc
  br label %mv_done
do_shell_mvd_go:
  call void @avm_read_shell_mvd_mag(ptr %ictx, ptr %m, i32 %blk_prec, i32 %upd, ptr %mvd_r, ptr %mvd_c)
  %dr_mag = load i32, ptr %mvd_r, align 4
  %dc_mag = load i32, ptr %mvd_c, align 4
  %dr_nz0 = icmp ne i32 %dr_mag, 0
  %dc_nz0 = icmp ne i32 %dc_mag, 0
  %dr_nzi = zext i1 %dr_nz0 to i32
  %dc_nzi = zext i1 %dc_nz0 to i32
  %nnzc_0 = add i32 %dr_nzi, %dc_nzi
  %msd_b  = and i32 %s18_fmv, 8388608
  %msd_en = icmp ne i32 %msd_b, 0
  %msd_nw = icmp ne i32 %mode_af, 3
  %msd_nz = icmp sgt i32 %nnzc_0, 0
  %msd_mm = icmp eq i32 %mm_s, 0
  %msd_p0 = icmp slt i32 %prec, 6
  %msd_p1 = icmp slt i32 %blk_prec, 5
  %msd_p_ibc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 160
  %msd_ibc_v = load i32, ptr %msd_p_ibc, align 4
  %msd_sct   = and i32 %msd_ibc_v, 256
  %msd_nsct  = icmp eq i32 %msd_sct, 0
  %msd_g0 = and i1 %msd_en, %msd_nw
  %msd_g1 = and i1 %msd_nz, %msd_mm
  %msd_g2 = and i1 %msd_p0, %msd_p1
  %msd_g3 = and i1 %msd_g0, %msd_g1
  %msd_g4 = and i1 %msd_g2, %msd_nsct
  %msd_ok = and i1 %msd_g3, %msd_g4
  %eff_nnzc = select i1 %msd_ok, i32 %nnzc_0, i32 3
  %sum_m0 = add i32 %dr_mag, %dc_mag
  %sh_m0  = sub i32 6, %blk_prec
  %sum_mvd = ashr i32 %sum_m0, %sh_m0
  %sum_par = and i32 %sum_mvd, 1
  br i1 %dr_nz0, label %msd_y, label %msd_chk_x

msd_y:
  %y_der = icmp eq i32 1, %eff_nnzc
  br i1 %y_der, label %msd_y_done, label %msd_y_bit

msd_y_bit:
  %sy_b = call i32 @avm_v15_msac_read_bit(ptr %m)
  br label %msd_y_done

msd_y_done:
  %sy_fin = phi i32 [ %sum_par, %msd_y ], [ %sy_b, %msd_y_bit ]
  %sy_neg = icmp ne i32 %sy_fin, 0
  %dr_neg = sub i32 0, %dr_mag
  %dr_s   = select i1 %sy_neg, i32 %dr_neg, i32 %dr_mag
  br label %msd_chk_x

msd_chk_x:
  %dr_v   = phi i32 [ 0, %do_shell_mvd_go ], [ %dr_s, %msd_y_done ]
  %nnzc2  = phi i32 [ 0, %do_shell_mvd_go ], [ 1, %msd_y_done ]
  br i1 %dc_nz0, label %msd_x, label %msd_done

msd_x:
  %nnzc2_n = add i32 %nnzc2, 1
  %x_der   = icmp eq i32 %nnzc2_n, %eff_nnzc
  br i1 %x_der, label %msd_x_done, label %msd_x_bit

msd_x_bit:
  %sx_b = call i32 @avm_v15_msac_read_bit(ptr %m)
  br label %msd_x_done

msd_x_done:
  %sx_fin = phi i32 [ %sum_par, %msd_x ], [ %sx_b, %msd_x_bit ]
  %sx_neg = icmp ne i32 %sx_fin, 0
  %dc_neg = sub i32 0, %dc_mag
  %dc_s   = select i1 %sx_neg, i32 %dc_neg, i32 %dc_mag
  br label %msd_done

msd_done:
  %dc_v  = phi i32 [ 0, %msd_chk_x ], [ %dc_s, %msd_x_done ]
  %rmv_r_rd = call i32 @avm_mv_reduce_prec_16(i32 %rmv_r, i32 %blk_prec)
  %rmv_c_rd = call i32 @avm_mv_reduce_prec_16(i32 %rmv_c, i32 %blk_prec)
  %nmv_r = add i32 %rmv_r_rd, %dr_v
  %nmv_c = add i32 %rmv_c_rd, %dc_v
  br label %mv_done

mv_done:
  %mv_r_s = phi i32 [ %sgm_r, %sr_gm_mv ], [ %rmv_r, %got_rmv ], [ %nmv_r, %msd_done ], [ %sa_nmv_r, %do_sngl_amvd ]
  %mv_c_s = phi i32 [ %sgm_c, %sr_gm_mv ], [ %rmv_c, %got_rmv ], [ %nmv_c, %msd_done ], [ %sa_nmv_c, %do_sngl_amvd ]
  %mvpf_m = phi i32 [ 1, %sr_gm_mv ], [ 1, %got_rmv ], [ %mvpf_s, %msd_done ], [ 1, %do_sngl_amvd ]
  %drl_s  = phi i32 [ 0, %sr_gm_mv ], [ %ridx_f, %got_rmv ], [ %ridx_f, %msd_done ], [ %ridx_f, %do_sngl_amvd ]

  ; 5b. Normative AV2 warp_delta_prec / warp_delta_param / warp_delta_sign (dav2d decode.c:3428-3459)
  %wd_is_wn = icmp eq i32 %mode_af, 4
  %wd_is_dl = icmp eq i32 %mm_s, 3
  %p_s18_wd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_wdv  = load i32, ptr %p_s18_wd, align 4
  %s6pw_b   = and i32 %s18_wdv, 4194304
  %s6pw_en  = icmp ne i32 %s6pw_b, 0
  %wri_is0  = icmp eq i32 %wri_s, 0
  %wri_is1  = icmp eq i32 %wri_s, 1
  %wri_6p   = and i1 %s6pw_en, %wri_is1
  %wri_ok   = or i1 %wri_is0, %wri_6p
  %wd_g0    = and i1 %wd_is_wn, %wd_is_dl
  %wd_go    = and i1 %wd_g0, %wri_ok
  call void @llvm.memset.p0.i64(ptr align 4 %wd_bmat, i8 0, i64 16, i1 false)
  br i1 %wd_go, label %rd_warp_delta, label %chk_warp_ii

rd_warp_delta:
  %bs_idx0 = mul i32 %bw_sh, 7
  %bs_idx  = add i32 %bs_idx0, %bh_sh
  %bs_idx64 = zext i32 %bs_idx to i64
  %p_bs_lu = getelementptr inbounds [49 x i8], ptr @avm_bs_from_sh, i64 0, i64 %bs_idx64
  %bs_v8   = load i8, ptr %p_bs_lu, align 1
  %bs_v32  = zext i8 %bs_v8 to i32
  %sub3_0  = sub i32 3, %bw_sh
  %sub3    = call i32 @llvm.smax.i32(i32 %sub3_0, i32 0)
  %pctx_wd = sub i32 %bs_v32, %sub3
  %wdp_o   = mul i32 %pctx_wd, 6
  %wdp_64  = zext i32 %wdp_o to i64
  %p_wdpc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 %wdp_64
  %wd_prec = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wdpc, i32 2, i32 %upd)
  %wd_step_v = lshr i32 2, %wd_prec
  %wd_np   = select i1 %wri_6p, i32 4, i32 2
  br label %wd_lp

wd_lp:
  %wd_n = phi i32 [ 0, %rd_warp_delta ], [ %wd_n_next, %wd_step ]
  %wd_done = icmp sge i32 %wd_n, %wd_np
  br i1 %wd_done, label %wd_fin, label %wd_body

wd_body:
  %wd_n1  = icmp eq i32 %wd_n, 1
  %wd_n2  = icmp eq i32 %wd_n, 2
  %wd_off = or i1 %wd_n1, %wd_n2
  %wd_co  = select i1 %wd_off, i64 144, i64 132
  %p_wdp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 %wd_co
  %wd_v0  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wdp0, i32 8, i32 %upd)
  %wd_v7  = icmp eq i32 %wd_v0, 7
  %wd_pnz = icmp ne i32 %wd_prec, 0
  %wd_ext = and i1 %wd_v7, %wd_pnz
  br i1 %wd_ext, label %wd_rd1, label %wd_chk_sgn

wd_rd1:
  %wd_co1 = select i1 %wd_off, i64 168, i64 156
  %p_wdp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 %wd_co1
  %wd_v1  = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wdp1, i32 8, i32 %upd)
  %wd_sum = add i32 7, %wd_v1
  br label %wd_chk_sgn

wd_chk_sgn:
  %wd_val = phi i32 [ %wd_v0, %wd_body ], [ %wd_sum, %wd_rd1 ]
  %wd_vnz = icmp ne i32 %wd_val, 0
  br i1 %wd_vnz, label %wd_rd_sgn, label %wd_step

wd_rd_sgn:
  %p_wdsgn = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 180
  %_wd_sgn = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wdsgn, i32 2, i32 %upd)
  %wd_neg_b = icmp ne i32 %_wd_sgn, 0
  %wd_neg_v = sub i32 0, %wd_val
  %wd_s0    = select i1 %wd_neg_b, i32 %wd_neg_v, i32 %wd_val
  %wd_sc    = mul i32 %wd_s0, %wd_step_v
  %wd_n64   = zext i32 %wd_n to i64
  %p_wdbm   = getelementptr inbounds [4 x i32], ptr %wd_bmat, i64 0, i64 %wd_n64
  store i32 %wd_sc, ptr %p_wdbm, align 4
  br label %wd_step

wd_step:
  %wd_n_next = add i32 %wd_n, 1
  br label %wd_lp

wd_fin:
  %wd_np2 = icmp eq i32 %wd_np, 2
  br i1 %wd_np2, label %wd_inv2, label %chk_warp_ii

wd_inv2:
  %p_wdbm2 = getelementptr inbounds [4 x i32], ptr %wd_bmat, i64 0, i64 2
  store i32 -128, ptr %p_wdbm2, align 4
  br label %chk_warp_ii

chk_warp_ii:
  ; 5c. Normative AV2 warp_interintra (dav2d decode.c:3465-3482)
  %wii_is_w = icmp eq i32 %mode_af, 3
  %wii_max4 = call i32 @llvm.smax.i32(i32 %bw_mi, i32 %bh_mi)
  %wii_min4 = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %wii_ok1  = icmp sge i32 %wii_min4, 2
  %wii_ok2  = icmp sle i32 %wii_max4, 16
  %wii_g0   = and i1 %wii_is_w, %wii_ok1
  %wii_go   = and i1 %wii_g0, %wii_ok2
  br i1 %wii_go, label %rd_warp_ii, label %chk_ifilt_sr

rd_warp_ii:
  %wii_msh  = call i32 @llvm.smin.i32(i32 %bw_sh, i32 %bh_sh)
  %wii_xsh  = call i32 @llvm.smax.i32(i32 %bw_sh, i32 %bh_sh)
  %wii_dsh  = sub i32 %wii_xsh, %wii_msh
  %wii_r8   = icmp sge i32 %wii_dsh, 3
  %wii_add  = zext i1 %wii_r8 to i32
  %wii_sg0  = add i32 %wii_msh, %wii_add
  %wii_sg   = call i32 @llvm.smin.i32(i32 %wii_sg0, i32 3)
  %wii_sgm1 = sub i32 %wii_sg, 1
  %wii_co   = mul i32 %wii_sgm1, 6
  %wii_co2  = add i32 %wii_co, 186
  %wii_co64 = zext i32 %wii_co2 to i64
  %p_wiic   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120, i64 %wii_co64
  %wii_on   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wiic, i32 2, i32 %upd)
  %wii_nz   = icmp ne i32 %wii_on, 0
  br i1 %wii_nz, label %rd_warp_ii_m, label %chk_ifilt_sr

rd_warp_ii_m:
  %wiim_o   = shl i32 %wii_sg, 3
  %wiim_64  = zext i32 %wiim_o to i64
  %p_wiimc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 84, i64 %wiim_64
  %wii_mv   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wiimc, i32 4, i32 %upd)
  %p_wiiwc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 85, i64 0
  %_wii_w   = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_wiiwc, i32 2, i32 %upd)
  %wii_wnz  = icmp ne i32 %_wii_w, 0
  br i1 %wii_wnz, label %rd_wii_widx, label %chk_ifilt_sr

rd_wii_widx:
  %_wii_wi = call i32 @avm_read_wedge_idx(ptr %ictx, ptr %m, i32 %upd)
  br label %chk_ifilt_sr

chk_ifilt_sr:
  %ii_mode_sr = phi i32 [ %ii_mode_s, %chk_warp_ii ], [ %ii_mode_s, %rd_warp_ii ], [ %wii_mv, %rd_warp_ii_m ], [ %wii_mv, %rd_wii_widx ]
  %ii_widx_sr = phi i32 [ %ii_widx_s, %chk_warp_ii ], [ %ii_widx_s, %rd_warp_ii ], [ -1, %rd_warp_ii_m ], [ %_wii_wi, %rd_wii_widx ]
  ; 6. read_mb_interp_filter (dav2d decode.c:3485-3506)
  ; has_subpel_filter = (mode <= NEWMV(2)) && ((mode != GLOBALMV(1)) || (min(bw4, bh4) == 1))
  %p_fif = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 18
  %fif = load i32, ptr %p_fif, align 4
  %is_sw = icmp eq i32 %fif, 3
  %sr_min_mi = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %sr_is_m1  = icmp eq i32 %sr_min_mi, 1
  %sr_not_gm = icmp ne i32 %mode_af, 1
  %sr_le_new = icmp sle i32 %mode_af, 2
  %sr_not_tip = icmp ne i32 %ref_frame_af, 7
  %sr_has_sf0 = or i1 %sr_not_gm, %sr_is_m1
  %sr_has_sf1 = and i1 %sr_le_new, %sr_has_sf0
  %sr_has_sf  = and i1 %sr_has_sf1, %sr_not_tip
  %sr_rd_sf  = and i1 %is_sw, %sr_has_sf
  %fif_sr_d0 = select i1 %is_sw, i32 0, i32 %fif
  %fif_sr_def = select i1 %sr_not_tip, i32 %fif_sr_d0, i32 2
  br i1 %sr_rd_sf, label %rd_ifilt, label %ifilt_done

rd_ifilt:
  %if_ctx = call i32 @avm_calc_filter_ctx(ptr %ictx, i32 %mi_row, i1 %has_a, i32 %afl, i32 %a_r1, i1 %has_l, i32 %lfl, i32 %l_r1, i1 %ok_lb, i32 %flb, i32 %lb_r1, i1 %ok_ar, i32 %far, i32 %ar_r1, i32 %ref_frame_af, i1 false)
  %sw_o = mul i32 %if_ctx, 7
  %sw_64 = zext i32 %sw_o to i64
  %p_swc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 5, i64 %sw_64
  %blk_if = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %p_swc, i32 3, i32 %upd)
  br label %ifilt_done

ifilt_done:
  %is_comp_f = phi i1  [ false, %chk_ifilt_sr ], [ false, %rd_ifilt ], [ true, %cm_if_sharp ], [ true, %cm_rd_ifilt ], [ true, %cm_if_def ]
  %ref_f_fin = phi i32 [ %ref_frame_af, %chk_ifilt_sr ], [ %ref_frame_af, %rd_ifilt ], [ %cm_ref0, %cm_if_sharp ], [ %cm_ref0, %cm_rd_ifilt ], [ %cm_ref0, %cm_if_def ]
  %cp_ref1_f = phi i32 [ 0, %chk_ifilt_sr ], [ 0, %rd_ifilt ], [ %cm_ref1, %cm_if_sharp ], [ %cm_ref1, %cm_rd_ifilt ], [ %cm_ref1, %cm_if_def ]
  %mode_fin  = phi i32 [ %mode_af, %chk_ifilt_sr ], [ %mode_af, %rd_ifilt ], [ 0, %cm_if_sharp ], [ 0, %cm_rd_ifilt ], [ 0, %cm_if_def ]
  %cp_fl_fin = phi i32 [ 0, %chk_ifilt_sr ], [ 0, %rd_ifilt ], [ %cm_cp_fl, %cm_if_sharp ], [ %cm_cp_fl, %cm_rd_ifilt ], [ %cm_cp_fl, %cm_if_def ]
  %skip_tx_f = phi i32 [ %skip_txfm, %chk_ifilt_sr ], [ %skip_txfm, %rd_ifilt ], [ %cm_sk_tx, %cm_if_sharp ], [ %cm_sk_tx, %cm_rd_ifilt ], [ %cm_sk_tx, %cm_if_def ]
  %mv_r  = phi i32 [ %mv_r_s, %chk_ifilt_sr ], [ %mv_r_s, %rd_ifilt ], [ %cm_mv0r, %cm_if_sharp ], [ %cm_mv0r, %cm_rd_ifilt ], [ %cm_mv0r, %cm_if_def ]
  %mv_c  = phi i32 [ %mv_c_s, %chk_ifilt_sr ], [ %mv_c_s, %rd_ifilt ], [ %cm_mv0c, %cm_if_sharp ], [ %cm_mv0c, %cm_rd_ifilt ], [ %cm_mv0c, %cm_if_def ]
  %mv1_r = phi i32 [ 0, %chk_ifilt_sr ], [ 0, %rd_ifilt ], [ %cm_mv1r, %cm_if_sharp ], [ %cm_mv1r, %cm_rd_ifilt ], [ %cm_mv1r, %cm_if_def ]
  %mv1_c = phi i32 [ 0, %chk_ifilt_sr ], [ 0, %rd_ifilt ], [ %cm_mv1c, %cm_if_sharp ], [ %cm_mv1c, %cm_rd_ifilt ], [ %cm_mv1c, %cm_if_def ]
  %ifilt     = phi i32 [ %fif_sr_def, %chk_ifilt_sr ], [ %blk_if, %rd_ifilt ], [ 2, %cm_if_sharp ], [ %cm_blk_if, %cm_rd_ifilt ], [ %fif_cm_d, %cm_if_def ]
  %cwp_wt_f  = phi i32 [ 8, %chk_ifilt_sr ], [ 8, %rd_ifilt ], [ %cm_cwp_f, %cm_if_sharp ], [ %cm_cwp_f, %cm_rd_ifilt ], [ %cm_cwp_f, %cm_if_def ]
  %blk_rmv_f = phi i32 [ 0, %chk_ifilt_sr ], [ 0, %rd_ifilt ], [ %cm_rmv_f, %cm_if_sharp ], [ %cm_rmv_f, %cm_rd_ifilt ], [ %cm_rmv_f, %cm_if_def ]
  %blk_opfl  = phi i1  [ false, %chk_ifilt_sr ], [ false, %rd_ifilt ], [ %cm_opfl_f, %cm_if_sharp ], [ %cm_opfl_f, %cm_rd_ifilt ], [ %cm_opfl_f, %cm_if_def ]
  %blk_ct_f  = phi i32 [ 0, %chk_ifilt_sr ], [ 0, %rd_ifilt ], [ %cm_ct_f, %cm_if_sharp ], [ %cm_ct_f, %cm_rd_ifilt ], [ %cm_ct_f, %cm_if_def ]
  %blk_ms_f  = phi i32 [ 0, %chk_ifilt_sr ], [ 0, %rd_ifilt ], [ %cm_ms_f, %cm_if_sharp ], [ %cm_ms_f, %cm_rd_ifilt ], [ %cm_ms_f, %cm_if_def ]
  %blk_widx  = phi i32 [ 0, %chk_ifilt_sr ], [ 0, %rd_ifilt ], [ %cm_widx_f, %cm_if_sharp ], [ %cm_widx_f, %cm_rd_ifilt ], [ %cm_widx_f, %cm_if_def ]
  %ii_mode_f = phi i32 [ %ii_mode_sr, %chk_ifilt_sr ], [ %ii_mode_sr, %rd_ifilt ], [ -1, %cm_if_sharp ], [ -1, %cm_rd_ifilt ], [ -1, %cm_if_def ]
  %ii_widx_f = phi i32 [ %ii_widx_sr, %chk_ifilt_sr ], [ %ii_widx_sr, %rd_ifilt ], [ -1, %cm_if_sharp ], [ -1, %cm_rd_ifilt ], [ -1, %cm_if_def ]
  %bawp_y_f  = phi i32 [ %bawp_y_s, %chk_ifilt_sr ], [ %bawp_y_s, %rd_ifilt ], [ 0, %cm_if_sharp ], [ 0, %cm_rd_ifilt ], [ 0, %cm_if_def ]
  %bawp_uv_f = phi i32 [ %bawp_uv_s, %chk_ifilt_sr ], [ %bawp_uv_s, %rd_ifilt ], [ 0, %cm_if_sharp ], [ 0, %cm_rd_ifilt ], [ 0, %cm_if_def ]
  %mm_f      = phi i32 [ %mm_s, %chk_ifilt_sr ], [ %mm_s, %rd_ifilt ], [ %cm_mm_f, %cm_if_sharp ], [ %cm_mm_f, %cm_rd_ifilt ], [ %cm_mm_f, %cm_if_def ]
  %wri_f     = phi i32 [ %wri_s, %chk_ifilt_sr ], [ %wri_s, %rd_ifilt ], [ 0, %cm_if_sharp ], [ 0, %cm_rd_ifilt ], [ 0, %cm_if_def ]
  %mvpf_f    = phi i32 [ %mvpf_m, %chk_ifilt_sr ], [ %mvpf_m, %rd_ifilt ], [ %cm_mvpf_f, %cm_if_sharp ], [ %cm_mvpf_f, %cm_rd_ifilt ], [ %cm_mvpf_f, %cm_if_def ]
  %amvd_f    = phi i32 [ %amvd_sr, %chk_ifilt_sr ], [ %amvd_sr, %rd_ifilt ], [ %cm_amvd_f, %cm_if_sharp ], [ %cm_amvd_f, %cm_rd_ifilt ], [ %cm_amvd_f, %cm_if_def ]
  %drl_f     = phi i32 [ %drl_s, %chk_ifilt_sr ], [ %drl_s, %rd_ifilt ], [ 0, %cm_if_sharp ], [ 0, %cm_rd_ifilt ], [ 0, %cm_if_def ]

  ; 6b. Normative AV2 read_tx_part (when !skip_txfm, right after subpel_filter, dav2d decode.c:3508)
  %tp_sk0 = icmp eq i32 %skip_tx_f, 0
  br i1 %tp_sk0, label %rd_txp_do, label %rd_txp_done
rd_txp_do:
  %txp_v = call i32 @avm_v15_read_tx_part(ptr %core, ptr %m, i32 %bw_sh, i32 %bh_sh, i32 1)
  br label %rd_txp_done
rd_txp_done:
  %tx_part = phi i32 [ 0, %ifilt_done ], [ %txp_v, %rd_txp_do ]
  ; Derive tx_v_sh (0,1,2) and tx_h_sh (0,1,2) for deblocking & sub-TX loop:
  ; tx_part: 0->(0,0), 1->(1,1), 2->(0,1), 3->(1,0), 4->(0,2), 5->(2,0), 6->(1,2) [H5], 7->(2,1) [V5]
  %tp_is1 = icmp eq i32 %tx_part, 1
  %tp_is2 = icmp eq i32 %tx_part, 2
  %tp_is3 = icmp eq i32 %tx_part, 3
  %tp_is4 = icmp eq i32 %tx_part, 4
  %tp_is5 = icmp eq i32 %tx_part, 5
  %tp_is6 = icmp eq i32 %tx_part, 6
  %tp_is7 = icmp eq i32 %tx_part, 7
  %tv_1a  = or i1 %tp_is1, %tp_is3
  %tv_1b  = or i1 %tv_1a, %tp_is6
  %tv_2b  = or i1 %tp_is5, %tp_is7
  %tv_sh0 = select i1 %tv_1b, i32 1, i32 0
  %tx_v_sh = select i1 %tv_2b, i32 2, i32 %tv_sh0
  %th_1a  = or i1 %tp_is1, %tp_is2
  %th_1b  = or i1 %th_1a, %tp_is7
  %th_2b  = or i1 %tp_is4, %tp_is6
  %th_sh0 = select i1 %th_1b, i32 1, i32 0
  %tx_h_sh = select i1 %th_2b, i32 2, i32 %th_sh0
  %tv_bits = shl i32 %tx_v_sh, 22
  %th_bits = shl i32 %tx_h_sh, 30
  %tx_fl_bits = or i32 %tv_bits, %th_bits

  ; 7. Store MI grid for this block (bit 10=is_comp, bit 11=comp_newmv0, bit 12=comp_newmv1, bit 13=skip_mode, bit 14=rmv/opfl, bits 22..23=tx_v_sh, bits 30..31=tx_h_sh)
  %fl0 = shl i32 %skip_tx_f, 1
  %fl1 = or i32 %fl0, 1
  %fl2 = shl i32 %ref_f_fin, 2
  %fl3 = or i32 %fl1, %fl2
  %is_m4 = icmp eq i32 %mode_fin, 4
  %mode_2b = select i1 %is_m4, i32 3, i32 %mode_fin
  %fl4 = shl i32 %mode_2b, 6
  %fl5 = or i32 %fl3, %fl4
  %fl6 = shl i32 %ifilt, 8
  %fl7 = or i32 %fl5, %fl6
  %fl8 = or i32 %fl7, %cp_fl_fin
  %has_ro0 = icmp ne i32 %blk_rmv_f, 0
  %blk_ct0 = icmp eq i32 %blk_ct_f, 0
  %blk_ct2 = icmp eq i32 %blk_ct_f, 2
  %has_ro1 = and i1 %has_ro0, %blk_ct0
  %has_ro2 = or i1 %has_ro1, %blk_opfl
  %has_ro3 = or i1 %has_ro2, %blk_ct2
  %is_tip_ro = icmp eq i32 %ref_f_fin, 7
  %has_ro  = or i1 %has_ro3, %is_tip_ro
  %fl_ro   = select i1 %has_ro, i32 16384, i32 0
  %blk_ct1 = icmp ne i32 %blk_ct_f, 0
  %fl_mc   = select i1 %blk_ct1, i32 32768, i32 0
  %fl9a    = or i32 %fl8, %fl_ro
  %fl9     = or i32 %fl9a, %fl_mc
  %fl_amvd = shl i32 %amvd_f, 29
  %fl9b    = or i32 %fl9, %fl_amvd
  %blk_flags = or i32 %fl9b, %tx_fl_bits
  %not_cp_wd = xor i1 %is_comp_f, true
  %min_s_mi  = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %min_gt1s  = icmp sgt i32 %min_s_mi, 1
  %is_mm_wc  = icmp eq i32 %mm_f, 2
  %is_mm_wd  = icmp eq i32 %mm_f, 3
  %is_mm_wx  = icmp eq i32 %mm_f, 4
  %chk_wc    = and i1 %is_mm_wc, %min_gt1s
  %chk_wd0   = and i1 %is_mm_wd, %not_cp_wd
  %chk_wd    = and i1 %chk_wd0, %min_gt1s
  %chk_wx0   = and i1 %is_mm_wx, %not_cp_wd
  %chk_wx    = and i1 %chk_wx0, %min_gt1s
  %rf64_wd   = zext i32 %ref_f_fin to i64
  %p_wok_wd  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %rf64_wd
  %wok_wd    = load i32, ptr %p_wok_wd, align 4
  %has_w_wd  = icmp ne i32 %wok_wd, 0
  br i1 %chk_wd, label %build_wd_mat, label %chk_wx_br
chk_wx_br:
  br i1 %chk_wx, label %build_wx_mat, label %chk_wc_br
chk_wc_br:
  br i1 %chk_wc, label %build_wc_mat, label %mi_fill_chk
build_wc_mat:
  %wc0_ok = call i1 @avm_derive_warpmv(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %ref_f_fin, i32 %mv_r, i32 %mv_c, ptr %wd_wmat, ptr %wd_alpha, ptr %wd_aff)
  br i1 %is_comp_f, label %build_wc1_mat, label %mi_fill_chk
build_wc1_mat:
  %wc1_ok_r = call i1 @avm_derive_warpmv(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %cp_ref1_f, i32 %mv1_r, i32 %mv1_c, ptr %wc1_wmat, ptr %wc1_alpha, ptr %wc1_aff)
  br label %mi_fill_chk
build_wx_mat:
  %wx_ok = call i1 @avm_extend_warpmv(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %bw_sh, i32 %bh_sh, i32 %ref_f_fin, i32 %mv_r, i32 %mv_c, ptr %wd_wmat, i32 %drl_f)
  br i1 %wx_ok, label %wd_chk_shear, label %mi_fill_chk

build_wd_mat:
  %wd_wl_o  = mul i32 %wri_f, 6
  %wd_wl_o64 = zext i32 %wd_wl_o to i64
  br label %wd_m_lp

wd_m_lp:
  %wdm_i = phi i32 [ 0, %build_wd_mat ], [ %wdm_in, %wd_m_next ]
  %wdm_d = icmp sge i32 %wdm_i, 4
  br i1 %wdm_d, label %wd_m_done, label %wd_m_body

wd_m_body:
  %wdm_i64 = zext i32 %wdm_i to i64
  %p_bm_n  = getelementptr inbounds [4 x i32], ptr %wd_bmat, i64 0, i64 %wdm_i64
  %bm_nv   = load i32, ptr %p_bm_n, align 4
  %bm_inv  = icmp eq i32 %bm_nv, -128
  br i1 %bm_inv, label %wd_m_done, label %wd_m_calc

wd_m_calc:
  %wdm_m2p = add i64 %wdm_i64, 2
  %wdm_wo  = add i64 %wd_wl_o64, %wdm_m2p
  %p_wl_n  = getelementptr inbounds [24 x i32], ptr %warp_list, i64 0, i64 %wdm_wo
  %wd_bm_base = load i32, ptr %p_wl_n, align 4
  %wd_is0  = icmp eq i32 %wdm_i, 0
  %wd_is3  = icmp eq i32 %wdm_i, 3
  %wd_diag = or i1 %wd_is0, %wd_is3
  %wd_idv  = select i1 %wd_diag, i32 65536, i32 0
  %bm_nz   = icmp ne i32 %bm_nv, 0
  %bm_sh10 = shl i32 %bm_nv, 10
  %wd_sum0 = add i32 %wd_bm_base, %bm_sh10
  %wd_lo   = sub i32 %wd_idv, 32704
  %wd_hi   = add i32 %wd_idv, 32704
  %wd_c0   = call i32 @llvm.smax.i32(i32 %wd_sum0, i32 %wd_lo)
  %wd_c1   = call i32 @llvm.smin.i32(i32 %wd_c0, i32 %wd_hi)
  %wd_mval = select i1 %bm_nz, i32 %wd_c1, i32 %wd_bm_base
  %p_wm_d  = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 %wdm_m2p
  store i32 %wd_mval, ptr %p_wm_d, align 4
  br label %wd_m_next

wd_m_next:
  %wdm_in = add nuw nsw i32 %wdm_i, 1
  br label %wd_m_lp

wd_m_done:
  %p_bm2_c = getelementptr inbounds [4 x i32], ptr %wd_bmat, i64 0, i64 2
  %bm2_cv  = load i32, ptr %p_bm2_c, align 4
  %is_2p   = icmp eq i32 %bm2_cv, -128
  br i1 %is_2p, label %wd_fill_2p, label %wd_chk_shear

wd_fill_2p:
  %p_wm2 = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 2
  %p_wm3 = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 3
  %p_wm4 = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 4
  %p_wm5 = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 5
  %wm2_v = load i32, ptr %p_wm2, align 4
  %wm3_v = load i32, ptr %p_wm3, align 4
  %wm3_n = sub i32 0, %wm3_v
  store i32 %wm3_n, ptr %p_wm4, align 4
  store i32 %wm2_v, ptr %p_wm5, align 4
  br label %wd_chk_shear

wd_chk_shear:
  %p_swm2 = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 2
  %p_swm3 = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 3
  %p_swm4 = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 4
  %p_swm5 = getelementptr inbounds [6 x i32], ptr %wd_wmat, i64 0, i64 5
  %swm2 = load i32, ptr %p_swm2, align 4
  %swm3 = load i32, ptr %p_swm3, align 4
  %swm4 = load i32, ptr %p_swm4, align 4
  %swm5 = load i32, ptr %p_swm5, align 4
  %nt0  = icmp ne i32 %swm2, 65536
  %nt1  = icmp ne i32 %swm3, 0
  %nt2  = icmp ne i32 %swm4, 0
  %nt3  = icmp ne i32 %swm5, 65536
  %nt01 = or i1 %nt0, %nt1
  %nt23 = or i1 %nt2, %nt3
  %is_nt_w = or i1 %nt01, %nt23
  call void @avm_v15_set_affine_mv2d(i32 %bw_mi, i32 %bh_mi, i32 %mv_r, i32 %mv_c, ptr %wd_wmat, i32 %mi_col, i32 %mi_row)
  %wd_sh_rc = call i32 @avm_v15_get_shear_params(ptr %wd_wmat, ptr %wd_alpha, ptr %wd_aff)
  %wd_sh_ok_r = icmp eq i32 %wd_sh_rc, 0
  br label %mi_fill_chk

mi_fill_chk:
  %wd_valid = phi i1 [ false, %chk_wc_br ], [ false, %build_wx_mat ], [ %wc0_ok, %build_wc_mat ], [ %wc0_ok, %build_wc1_mat ], [ %wd_sh_ok_r, %wd_chk_shear ]
  %wd_sh_ok = phi i1 [ false, %chk_wc_br ], [ false, %build_wx_mat ], [ %wc0_ok, %build_wc_mat ], [ %wc0_ok, %build_wc1_mat ], [ %wd_sh_ok_r, %wd_chk_shear ]
  %wc1_ok   = phi i1 [ false, %chk_wc_br ], [ false, %build_wx_mat ], [ false, %build_wc_mat ], [ %wc1_ok_r, %build_wc1_mat ], [ false, %wd_chk_shear ]
  br i1 %wd_valid, label %mi_fill_warp, label %mi_fill_std

mi_fill_warp:
  call void @avm_mi_splat_warpmv(ptr %ictx, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 %blk_flags, ptr %wd_wmat)
  br label %mi_fill_done

mi_fill_std:
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %blk_flags, i32 %mv_r, i32 %mv_c)
  br label %mi_fill_done

mi_fill_done:
  %s8_do0 = icmp sle i32 %bw_mi, 16
  %s8_do1 = icmp sle i32 %bh_mi, 16
  %s8_do  = and i1 %s8_do0, %s8_do1
  br i1 %s8_do, label %s8_mv_save, label %s8_mv_done
s8_mv_save:
  %orig_mvr_m = and i32 %mv_r, 65535
  %orig_mvc_s = shl i32 %mv_c, 16
  %orig_mv_pk = or i32 %orig_mvr_m, %orig_mvc_s
  br label %s8_ry
s8_ry:
  %s8_y = phi i32 [ 0, %s8_mv_save ], [ %s8_yn, %s8_ry_n ]
  %s8_yd = icmp sge i32 %s8_y, %bh_mi
  br i1 %s8_yd, label %s8_mv_done, label %s8_rx_init
s8_rx_init:
  %s8_ry0 = add i32 %mi_row, %s8_y
  %s8_ry1 = and i32 %s8_ry0, 15
  %s8_ry4 = shl i32 %s8_ry1, 4
  br label %s8_rx
s8_rx:
  %s8_x = phi i32 [ 0, %s8_rx_init ], [ %s8_xn, %s8_rx ]
  %s8_xc0 = add i32 %mi_col, %s8_x
  %s8_xc1 = and i32 %s8_xc0, 15
  %s8_idx = or i32 %s8_ry4, %s8_xc1
  %s8_i64 = zext i32 %s8_idx to i64
  %p_s8_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 159, i64 %s8_i64
  store i32 %orig_mv_pk, ptr %p_s8_st, align 4
  %s8_xn = add nuw nsw i32 %s8_x, 1
  %s8_xd = icmp sge i32 %s8_xn, %bw_mi
  br i1 %s8_xd, label %s8_ry_n, label %s8_rx
s8_ry_n:
  %s8_yn = add nuw nsw i32 %s8_y, 1
  br label %s8_ry
s8_mv_done:
  br i1 %is_comp_f, label %store_mv1, label %store_mv1_done
store_mv1:
  br i1 %wc1_ok, label %store_mv1_warp, label %store_mv1_std
store_mv1_warp:
  call void @avm_mi_splat_warpmv1(ptr %ictx, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, ptr %wc1_wmat)
  br label %store_mv1_cwp
store_mv1_std:
  call void @avm_mi_fill_mv1(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %mv1_r, i32 %mv1_c)
  br label %store_mv1_cwp
store_mv1_cwp:
  call void @avm_mi_fill_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %cwp_wt_f, i32 %cp_ref1_f)
  br label %store_mv1_done
store_mv1_done:
  %p_fmm_sp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 82
  %fmm_sp_v = load i32, ptr %p_fmm_sp, align 4
  %spu_on_b = and i32 %fmm_sp_v, 1024
  %spu_on   = icmp ne i32 %spu_on_b, 0
  br i1 %spu_on, label %spu_calc, label %spu_done
spu_calc:
  %spu_is_tip = icmp eq i32 %ref_f_fin, 7
  br i1 %spu_is_tip, label %spu_tip, label %spu_chk_comp
spu_tip:
  %p_s18_sp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_sp_v = load i32, ptr %p_s18_sp, align 4
  %trmv_sp0 = lshr i32 %s18_sp_v, 27
  %trmv_sp  = and i32 %trmv_sp0, 1
  %spu_top  = icmp ne i32 %trmv_sp, 0
  %spu_min4 = icmp sge i32 %min_s_mi, 4
  %spu_ntop = xor i1 %spu_top, true
  %spu_t0   = and i1 %spu_ntop, %spu_min4
  %spu_bw64 = icmp eq i32 %bw_mi, 64
  %spu_bh64 = icmp eq i32 %bh_mi, 64
  %spu_256  = and i1 %spu_bw64, %spu_bh64
  %spu_tp1  = or i1 %spu_t0, %spu_256
  %spu_tl2  = select i1 %spu_tp1, i32 2, i32 1
  br label %spu_apply
spu_chk_comp:
  br i1 %is_comp_f, label %spu_comp, label %spu_done
spu_comp:
  br i1 %blk_opfl, label %spu_opfl, label %spu_chk_rmv
spu_opfl:
  %spu_bw2 = icmp eq i32 %bw_mi, 2
  %spu_bh2 = icmp eq i32 %bh_mi, 2
  %spu_8x8 = and i1 %spu_bw2, %spu_bh2
  %spu_ol2 = select i1 %spu_8x8, i32 0, i32 1
  br label %spu_apply
spu_chk_rmv:
  %spu_rmv0 = icmp ne i32 %blk_rmv_f, 0
  %spu_ct0  = icmp eq i32 %blk_ct_f, 0
  %spu_rmv  = and i1 %spu_rmv0, %spu_ct0
  %spu_rl2  = select i1 %spu_rmv, i32 2, i32 3
  br label %spu_apply
spu_apply:
  %spu_l2  = phi i32 [ %spu_tl2, %spu_tip ], [ %spu_ol2, %spu_opfl ], [ %spu_rl2, %spu_chk_rmv ]
  %spu_cap = sub i32 3, %spu_l2
  %spu_nz  = icmp ne i32 %spu_cap, 0
  br i1 %spu_nz, label %spu_call, label %spu_done
spu_call:
  call void @avm_mi_set_uv_subpu(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %spu_cap)
  br label %spu_done
spu_done:
  %spu_cap_f = phi i32 [ 0, %store_mv1_done ], [ 0, %spu_chk_comp ], [ %spu_cap, %spu_apply ], [ %spu_cap, %spu_call ]
  %ref1_bank = select i1 %is_comp_f, i32 %cp_ref1_f, i32 -1
  call void @avm_refmvs_bank_add(ptr %ictx, i32 %bw_mi, i32 %bh_mi, i32 %mi_row, i32 %mi_col, i32 %ref_f_fin, i32 %ref1_bank, i32 %mv_r, i32 %mv_c, i32 %mv1_r, i32 %mv1_c, i32 %cwp_wt_f)
  %wadd_mm  = icmp sgt i32 %mm_f, 1
  %wadd_rf  = icmp slt i32 %ref_f_fin, 7
  %wadd_any = or i1 %wd_sh_ok, %wc1_ok
  %wadd_0   = and i1 %wadd_mm, %wadd_any
  %wadd_go  = and i1 %wadd_0, %wadd_rf
  br i1 %wadd_go, label %do_warp_store, label %after_warp_store
do_warp_store:
  %p_wb_pn = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137, i64 687
  %pn8     = load i8, ptr %p_wb_pn, align 1
  %pn32    = zext i8 %pn8 to i32
  %pn_rem  = urem i32 %pn32, 255
  %pn_rem64 = zext i32 %pn_rem to i64
  %wslot_i = add i32 %pn_rem, 1
  %wslot_b = trunc i32 %wslot_i to i8
  store i8 %wslot_b, ptr %p_wb_pn, align 1
  %wp_off  = mul i32 %pn_rem, 24
  %wp_off64 = zext i32 %wp_off to i64
  %p_wpool = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 138, i64 %wp_off64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p_wpool, ptr align 4 %wd_wmat, i64 24, i1 false)
  %lmv0_r16 = and i32 %mv_r, 65535
  %lmv0_c16 = shl i32 %mv_c, 16
  %lmv0_pk  = or i32 %lmv0_r16, %lmv0_c16
  %lmv1_r16 = and i32 %mv1_r, 65535
  %lmv1_c16 = shl i32 %mv1_c, 16
  %lmv1_pk  = or i32 %lmv1_r16, %lmv1_c16
  %p_wlmv0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 145, i64 %pn_rem64, i64 0
  %p_wlmv1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 145, i64 %pn_rem64, i64 1
  store i32 %lmv0_pk, ptr %p_wlmv0, align 4
  store i32 %lmv1_pk, ptr %p_wlmv1, align 4
  call void @avm_warp_fill_slot(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i8 %wslot_b)
  br i1 %wd_sh_ok, label %do_wadd0, label %chk_wadd1_pre
do_wadd0:
  %wadd0_rc = call i32 @avm_refmvs_warp_add(ptr %ictx, ptr %wd_wmat, i32 %ref_f_fin)
  %wadd0_nz = icmp eq i32 %wadd0_rc, 0
  br label %chk_wadd1_pre
chk_wadd1_pre:
  %wadd0_done = phi i1 [ false, %do_warp_store ], [ %wadd0_nz, %do_wadd0 ]
  %wadd0_not = xor i1 %wadd0_done, true
  %wadd1_0 = and i1 %wadd0_not, %is_comp_f
  %wadd1_go = and i1 %wadd1_0, %wc1_ok
  br i1 %wadd1_go, label %do_wadd1, label %after_warp_store
do_wadd1:
  %_wadd1_rc = call i32 @avm_refmvs_warp_add(ptr %ictx, ptr %wc1_wmat, i32 %cp_ref1_f)
  br label %after_warp_store
after_warp_store:
  %mvpf_sh  = shl i32 %mvpf_f, 4
  %amvd_sh6 = shl i32 %amvd_f, 6
  %m119_pk0 = or i32 %mm_f, %mvpf_sh
  %m119_pk  = or i32 %m119_pk0, %amvd_sh6
  %m119_b   = trunc i32 %m119_pk to i8
  call void @avm_v15_set_motion_ctx_119(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i8 %m119_b)

  ; 8. Motion Compensation for Y, U, V from DPB slot remapped_ref_idx[ref_f_fin]
  %rf64 = zext i32 %ref_f_fin to i64
  %rf_lt7_mc = icmp slt i32 %ref_f_fin, 7
  %rf64_cl = select i1 %rf_lt7_mc, i64 %rf64, i64 0
  %p_slot = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %rf64_cl
  %slot = load i32, ptr %p_slot, align 4
  %slot64 = zext i32 %slot to i64
  %p_ry = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %slot64
  %p_ru = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %slot64
  %p_rv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %slot64
  %ref_y = load ptr, ptr %p_ry, align 8
  %ref_u = load ptr, ptr %p_ru, align 8
  %ref_v = load ptr, ptr %p_rv, align 8

  %p_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_h = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_ys = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %p_uvs = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %fw = load i32, ptr %p_w, align 4
  %fh = load i32, ptr %p_h, align 4
  %ys = load i32, ptr %p_ys, align 4
  %uvs = load i32, ptr %p_uvs, align 4
  %cw_f = add i32 %fw, 1
  %uv_w = ashr i32 %cw_f, 1
  %ch_f = add i32 %fh, 1
  %uv_h = ashr i32 %ch_f, 1

  %bw = shl i32 4, %bsl_u
  %bx = shl i32 %mi_col, 2
  %by = shl i32 %mi_row, 2
  %mv_r16 = shl i32 %mv_r, 1
  %mv_c16 = shl i32 %mv_c, 1

  ; For 128x128/128x64/64x128 (bsl=5) and 256x256/256x128/128x256 (bsl=6), tile MC + TXB into 64x64 units
  %is_big_i = icmp sge i32 %bsl_u, 5
  br i1 %is_big_i, label %big_inter, label %small_inter

big_inter:
  %p_cy_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %p_cu_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %p_cv_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %cy_b = load ptr, ptr %p_cy_b, align 8
  %cu_b = load ptr, ptr %p_cu_b, align 8
  %cv_b = load ptr, ptr %p_cv_b, align 8
  %p_itx_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %rem_hi = sub i32 %mir, %mi_row
  %rem_wi = sub i32 %mic, %mi_col
  %max_hi = call i32 @llvm.smin.i32(i32 %bh_mi, i32 %rem_hi)
  %max_wi = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %rem_wi)
  %is_sk_b = icmp ne i32 %skip_tx_f, 0
  %is_256_i = icmp eq i32 %bsl_u, 6
  %v_int_b = select i1 %is_256_i, i32 3, i32 1
  %p_wok_bi = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %rf64_cl
  %wok_bi0  = load i32, ptr %p_wok_bi, align 4
  %wok_bi   = select i1 %rf_lt7_mc, i32 %wok_bi0, i32 0
  %is_gm_bi = icmp eq i32 %mode_fin, 1
  %has_w_bi = icmp ne i32 %wok_bi, 0
  %gm_w_bi  = and i1 %is_gm_bi, %has_w_bi
  %not_cp_bi = xor i1 %is_comp_f, true
  %not_tip_bi = icmp ne i32 %ref_f_fin, 7
  %bi_w_ok0 = or i1 %gm_w_bi, %wd_valid
  %bi_w_ok1 = and i1 %bi_w_ok0, %not_cp_bi
  %bi_use_w = and i1 %bi_w_ok1, %not_tip_bi
  %not_bi_w = xor i1 %bi_use_w, true
  %fw_p7bw  = add i32 %fw, 7
  %fh_p7bw  = add i32 %fh, 7
  %iw8_bw   = lshr i32 %fw_p7bw, 3
  %ih8_bw   = lshr i32 %fh_p7bw, 3
  %iw4_bw   = shl i32 %iw8_bw, 1
  %ih4_bw   = shl i32 %ih8_bw, 1
  %bw_mo    = mul i32 %ref_f_fin, 6
  %bw_mo6   = zext i32 %bw_mo to i64
  %bw_ao    = shl i32 %ref_f_fin, 2
  %bw_ao6   = zext i32 %bw_ao to i64
  %p_bwm    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %bw_mo6
  %p_bwa    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 92, i64 %bw_ao6
  %p_bwf    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 93, i64 %rf64_cl
  %bw_aff   = load i32, ptr %p_bwf, align 4
  %wd_aff_b = load i32, ptr %wd_aff, align 4
  %bi_use_wm = select i1 %wd_valid, ptr %wd_wmat, ptr %p_bwm
  %bi_use_wa = select i1 %wd_valid, ptr %wd_alpha, ptr %p_bwa
  %bi_use_wf = select i1 %wd_valid, i32 %wd_aff_b, i32 %bw_aff
  %bw_bi    = shl i32 %bw_mi, 2
  %bh_bi    = shl i32 %bh_mi, 2
  %bi_is_tip = icmp eq i32 %ref_f_fin, 7
  %bi_rmv_nz = icmp ne i32 %blk_rmv_f, 0
  %bi_rmv_ok = and i1 %bi_rmv_nz, %blk_ct0
  %bi_ro0    = or i1 %blk_opfl, %bi_rmv_ok
  %bi_use_ro = and i1 %is_comp_f, %bi_ro0
  %bi_pre_pred = or i1 %bi_is_tip, %bi_use_ro
  %bi_not_ro = xor i1 %bi_use_ro, true
  %bi_is_std_cp = and i1 %is_comp_f, %bi_not_ro
  br i1 %bi_is_tip, label %bi_tip_mc, label %bi_chk_ro

bi_tip_mc:
  %p_btm_r0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_btm_r1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %p_btm_sf0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 6
  %p_btm_sf1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 7
  %p_btm_wt  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 2
  %btm_r0    = load i32, ptr %p_btm_r0, align 4
  %btm_r1    = load i32, ptr %p_btm_r1, align 4
  %btm_sf0   = load i32, ptr %p_btm_sf0, align 4
  %btm_sf1   = load i32, ptr %p_btm_sf1, align 4
  %btm_wt_i  = load i32, ptr %p_btm_wt, align 4
  %btm_both  = icmp sge i32 %btm_r1, 0
  %btm_r1_cl = select i1 %btm_both, i32 %btm_r1, i32 %btm_r0
  %btm_r0_64 = zext i32 %btm_r0 to i64
  %btm_r1_64 = zext i32 %btm_r1_cl to i64
  %p_btsl0   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %btm_r0_64
  %p_btsl1   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %btm_r1_64
  %btsl0     = load i32, ptr %p_btsl0, align 4
  %btsl1     = load i32, ptr %p_btsl1, align 4
  %btsl0_64  = zext i32 %btsl0 to i64
  %btsl1_64  = zext i32 %btsl1 to i64
  %p_btr0y   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %btsl0_64
  %p_btr0u   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %btsl0_64
  %p_btr0v   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %btsl0_64
  %p_btr1y   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %btsl1_64
  %p_btr1u   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %btsl1_64
  %p_btr1v   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %btsl1_64
  %btr0_y    = load ptr, ptr %p_btr0y, align 8
  %btr0_u    = load ptr, ptr %p_btr0u, align 8
  %btr0_v    = load ptr, ptr %p_btr0v, align 8
  %btr1_y    = load ptr, ptr %p_btr1y, align 8
  %btr1_u    = load ptr, ptr %p_btr1u, align 8
  %btr1_v    = load ptr, ptr %p_btr1v, align 8
  %btm_wt64  = zext i32 %btm_wt_i to i64
  %p_btcwp   = getelementptr inbounds [8 x i32], ptr @avm_tip_wts, i64 0, i64 %btm_wt64
  %bt_cwp    = load i32, ptr %p_btcwp, align 4
  %p_btrd0   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %btm_r0_64
  %p_btrd1   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %btm_r1_64
  %btrd0     = load i32, ptr %p_btrd0, align 4
  %btrd1_raw = load i32, ptr %p_btrd1, align 4
  %btrd1     = select i1 %btm_both, i32 %btrd1_raw, i32 0
  %p_bts16   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %p_bts18   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %bts16     = load i32, ptr %p_bts16, align 4
  %bts18     = load i32, ptr %p_bts18, align 4
  %bt_trmv0  = lshr i32 %bts18, 27
  %bt_trmv   = and i32 %bt_trmv0, 1
  %bt_opfl0  = lshr i32 %bts16, 26
  %bt_opfl1  = and i32 %bt_opfl0, 3
  %bt_opfl_b = icmp ne i32 %bt_opfl1, 0
  %bt_opfl   = select i1 %bt_opfl_b, i32 2, i32 0
  %bt_rmv0   = lshr i32 %bts16, 25
  %bt_rmv1   = and i32 %bt_rmv0, 1
  %bt_rmv    = shl i32 %bt_rmv1, 2
  %bt_both   = select i1 %btm_both, i32 8, i32 0
  %bt_imb0   = lshr i32 %bts18, 31
  %bt_imb    = shl i32 %bt_imb0, 4
  %bt_fl0    = or i32 %bt_trmv, %bt_opfl
  %bt_fl1    = or i32 %bt_fl0, %bt_rmv
  %bt_fl2    = or i32 %bt_fl1, %bt_both
  %bt_fl3    = or i32 %bt_fl2, %bt_imb
  %bt_fl4    = or i32 %bt_fl3, 32
  %bt_flt_sh = shl i32 %ifilt, 7
  %bt_flags  = or i32 %bt_fl4, %bt_flt_sh
  %p_btrp    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %bt_rp     = load ptr, ptr %p_btrp, align 8
  %p_btiw8   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %bt_iw8    = load i32, ptr %p_btiw8, align 4
  %p_btmig   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %p_btmic   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %bt_mig    = load ptr, ptr %p_btmig, align 8
  %bt_mic    = load i32, ptr %p_btmic, align 4
  %bt_fhp7   = add i32 %fh, 7
  %bt_fmir0  = lshr i32 %bt_fhp7, 3
  %bt_fmir   = shl i32 %bt_fmir0, 1
  %bt_mic64  = zext i32 %bt_mic to i64
  %bt_fmir64 = zext i32 %bt_fmir to i64
  %bt_mitot  = mul i64 %bt_mic64, %bt_fmir64
  %bt_rmvo   = mul i64 %bt_mitot, 14
  %bt_rmig   = getelementptr inbounds i8, ptr %bt_mig, i64 %bt_rmvo
  %p_brmv_et = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  %brmv_et   = load ptr, ptr %p_brmv_et, align 8
  %buse_ret  = icmp ne ptr %brmv_et, null
  %bt_rmvg   = select i1 %buse_ret, ptr %brmv_et, ptr %bt_rmig
  %bt_yo0    = mul i32 %by, %ys
  %bt_yo     = add i32 %bt_yo0, %bx
  %bt_yo64   = sext i32 %bt_yo to i64
  %bt_dy     = getelementptr inbounds i8, ptr %cy_b, i64 %bt_yo64
  %bt_cbx    = ashr i32 %bx, 1
  %bt_cby    = ashr i32 %by, 1
  %bt_uvo0   = mul i32 %bt_cby, %uvs
  %bt_uvo    = add i32 %bt_uvo0, %bt_cbx
  %bt_uvo64  = sext i32 %bt_uvo to i64
  %bt_du     = getelementptr inbounds i8, ptr %cu_b, i64 %bt_uvo64
  %bt_dv     = getelementptr inbounds i8, ptr %cv_b, i64 %bt_uvo64
  call void @avm_v15_tip_block_pred_8bit(ptr %btr0_y, ptr %btr1_y, i32 %ys, i32 %fw, i32 %fh, ptr %btr0_u, ptr %btr1_u, ptr %btr0_v, ptr %btr1_v, i32 %uvs, ptr %bt_dy, i32 %ys, ptr %bt_du, ptr %bt_dv, i32 %uvs, i32 %bx, i32 %by, i32 %bw_bi, i32 %bh_bi, i32 %mv_r, i32 %mv_c, ptr %bt_rp, ptr %bt_rmvg, i32 %bt_iw8, i32 %btm_sf0, i32 %btm_sf1, i32 %bt_cwp, i32 %bt_flags, i32 %btrd0, i32 %btrd1)
  br label %bi_r128

bi_chk_ro:
  br i1 %bi_use_ro, label %bi_ro_mc, label %bi_r128

bi_ro_mc:
  %bi_r1_64  = zext i32 %cp_ref1_f to i64
  %p_bi_sl1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %bi_r1_64
  %bi_sl1    = load i32, ptr %p_bi_sl1, align 4
  %bi_sl1_64 = zext i32 %bi_sl1 to i64
  %p_bi_r1y  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %bi_sl1_64
  %p_bi_r1u  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %bi_sl1_64
  %p_bi_r1v  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %bi_sl1_64
  %bi_r1y    = load ptr, ptr %p_bi_r1y, align 8
  %bi_r1u    = load ptr, ptr %p_bi_r1u, align 8
  %bi_r1v    = load ptr, ptr %p_bi_r1v, align 8
  %p_bmig_rm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %p_bmic_rm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %bmig_rm   = load ptr, ptr %p_bmig_rm, align 8
  %bmic_rm   = load i32, ptr %p_bmic_rm, align 4
  %bfhp7_rm  = add i32 %fh, 7
  %bfmir0_rm = lshr i32 %bfhp7_rm, 3
  %bfmir_rm  = shl i32 %bfmir0_rm, 1
  %bmic_rm64 = zext i32 %bmic_rm to i64
  %bfmir_rm64 = zext i32 %bfmir_rm to i64
  %bmi_tot_rm = mul i64 %bmic_rm64, %bfmir_rm64
  %brmv_off_d = mul i64 %bmi_tot_rm, 14
  %brmv_mig_d = getelementptr inbounds i8, ptr %bmig_rm, i64 %brmv_off_d
  %p_brmv_er = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  %brmv_er   = load ptr, ptr %p_brmv_er, align 8
  %buse_rer  = icmp ne ptr %brmv_er, null
  %brmv_grd_d = select i1 %buse_rer, ptr %brmv_er, ptr %brmv_mig_d
  %p_biw8_rm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %biw8_rm0  = load i32, ptr %p_biw8_rm, align 4
  %biw8_rm1  = lshr i32 %bmic_rm, 1
  %biw8_ok   = icmp sgt i32 %biw8_rm0, 0
  %biw8_rm   = select i1 %biw8_ok, i32 %biw8_rm0, i32 %biw8_rm1
  %p_bs18_rm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %bs18_rm   = load i32, ptr %p_bs18_rm, align 4
  %bimb_rm0  = icmp slt i32 %bs18_rm, 0
  %bimb_rm1  = select i1 %bimb_rm0, i32 256, i32 0
  %bcwp_bacp = or i32 %cwp_wt_f, %bimb_rm1
  %bro_yo0   = mul i32 %by, %ys
  %bro_yo    = add i32 %bro_yo0, %bx
  %bro_yo64  = sext i32 %bro_yo to i64
  %bro_dy    = getelementptr inbounds i8, ptr %cy_b, i64 %bro_yo64
  %bro_cbx   = ashr i32 %bx, 1
  %bro_cby   = ashr i32 %by, 1
  %bro_uvo0  = mul i32 %bro_cby, %uvs
  %bro_uvo   = add i32 %bro_uvo0, %bro_cbx
  %bro_uvo64 = sext i32 %bro_uvo to i64
  %bro_du    = getelementptr inbounds i8, ptr %cu_b, i64 %bro_uvo64
  %bro_dv    = getelementptr inbounds i8, ptr %cv_b, i64 %bro_uvo64
  br i1 %blk_opfl, label %bi_ro_opfl, label %bi_ro_rmv
bi_ro_opfl:
  %p_brd0_op = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %rf64_cl
  %p_brd1_op = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %bi_r1_64
  %brd0_op   = load i32, ptr %p_brd0_op, align 4
  %brd1_op   = load i32, ptr %p_brd1_op, align 4
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %bi_r1y, i32 %ys, i32 %fw, i32 %fh, ptr %ref_u, ptr %bi_r1u, ptr %ref_v, ptr %bi_r1v, i32 %uvs, ptr %bro_dy, i32 %ys, ptr %bro_du, ptr %bro_dv, i32 %uvs, i32 %bx, i32 %by, i32 %bw_bi, i32 %bh_bi, i32 %mv_r, i32 %mv_c, i32 %mv1_r, i32 %mv1_c, i32 %blk_rmv_f, i32 %brd0_op, i32 %brd1_op, ptr %brmv_grd_d, i32 %biw8_rm, i32 %ifilt, i32 %bcwp_bacp)
  br label %bi_r128
bi_ro_rmv:
  %brmv_imp0 = icmp eq i32 %blk_rmv_f, 2
  %brmv_imp  = zext i1 %brmv_imp0 to i32
  call void @avm_v15_refine_mv_pred_8bit(ptr %ref_y, ptr %bi_r1y, i32 %ys, i32 %fw, i32 %fh, ptr %ref_u, ptr %bi_r1u, ptr %ref_v, ptr %bi_r1v, i32 %uvs, ptr %bro_dy, i32 %ys, ptr %bro_du, ptr %bro_dv, i32 %uvs, i32 %bx, i32 %by, i32 %bw_bi, i32 %bh_bi, i32 %mv_r, i32 %mv_c, i32 %mv1_r, i32 %mv1_c, i32 %brmv_imp, ptr %brmv_grd_d, i32 %biw8_rm, i32 %ifilt, i32 %bcwp_bacp)
  br label %bi_r128

bi_r128:
  %ir128 = phi i32 [ 0, %bi_tip_mc ], [ 0, %bi_chk_ro ], [ 0, %bi_ro_opfl ], [ 0, %bi_ro_rmv ], [ %ir128_n, %bi_r128_l ]
  %ir128_d = icmp sge i32 %ir128, %max_hi
  br i1 %ir128_d, label %bi_done, label %bi_c128_i

bi_c128_i:
  %ir128_p32 = add i32 %ir128, 32
  %ir64_e = call i32 @llvm.smin.i32(i32 %ir128_p32, i32 %max_hi)
  br label %bi_c128

bi_c128:
  %ic128 = phi i32 [ 0, %bi_c128_i ], [ %ic128_n, %bi_c128_l ]
  %ic128_d = icmp sge i32 %ic128, %max_wi
  br i1 %ic128_d, label %bi_r128_l, label %bi_r64_i

bi_r64_i:
  %ic128_p32 = add i32 %ic128, 32
  %ic64_e = call i32 @llvm.smin.i32(i32 %ic128_p32, i32 %max_wi)
  br label %bi_r64

bi_r64:
  %ir64 = phi i32 [ %ir128, %bi_r64_i ], [ %ir64_n, %bi_r64_l ]
  %ir64_d = icmp sge i32 %ir64, %ir64_e
  br i1 %ir64_d, label %bi_c128_l, label %bi_c64

bi_c64:
  %ic64 = phi i32 [ %ic128, %bi_r64 ], [ %ic64_n, %bi_c64_l ]
  %ic64_d = icmp sge i32 %ic64, %ic64_e
  br i1 %ic64_d, label %bi_r64_l, label %bi_unit

bi_unit:
  %ur_i = add i32 %mi_row, %ir64
  %uc_i = add i32 %mi_col, %ic64
  %ux_i = shl i32 %uc_i, 2
  %uy_i = shl i32 %ur_i, 2
  %ux_e = add i32 %ux_i, 64
  %uy_e = add i32 %uy_i, 64
  %yx_ok = icmp sle i32 %ux_e, %fw
  %yy_ok = icmp sle i32 %uy_e, %fh
  %by_inb = and i1 %yx_ok, %yy_ok
  %by_do0 = mul i32 %uy_i, %ys
  %by_do = add i32 %by_do0, %ux_i
  %by_do64 = sext i32 %by_do to i64
  %by_fp = getelementptr inbounds i8, ptr %cy_b, i64 %by_do64
  %by_dst = select i1 %by_inb, ptr %by_fp, ptr %blk_y
  %by_str = select i1 %by_inb, i32 %ys, i32 64
  %p_mt_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %mt_b = load ptr, ptr %p_mt_b, align 8
  %mt_b_ok0 = icmp ne ptr %mt_b, null
  %not_tip_b = icmp ne i32 %ref_f_fin, 7
  %mt_b_ok1 = and i1 %mt_b_ok0, %not_tip_b
  %mt_b_ok2 = and i1 %mt_b_ok1, %not_bi_w
  %mt_b_ok  = and i1 %mt_b_ok2, %not_cp_bi
  br i1 %mt_b_ok, label %bi_y_async, label %bi_y_sync

bi_y_async:
  br i1 %is_sk_b, label %bi_ya_sk, label %bi_ya_tx
bi_ya_sk:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 0, i32 %ur_i, i32 %uc_i, i32 4)
  br label %bi_ya_enq
bi_ya_tx:
  %eya_br = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 0, i32 %ur_i, i32 %uc_i, i32 4, ptr %dq, i32 3, ptr %p_itx_b)
  %eya_b = and i32 %eya_br, 65535
  %eya_bi = lshr i32 %eya_br, 16
  %hya_b = icmp sgt i32 %eya_b, 0
  %ya_idtx = icmp ne i32 %eya_bi, 0
  %ya_isdc = icmp eq i32 %eya_b, 1
  %ya_k_idct = select i1 %ya_isdc, i32 5, i32 1
  %ya_k0 = select i1 %ya_idtx, i32 2, i32 %ya_k_idct
  %ya_k1 = select i1 %hya_b, i32 %ya_k0, i32 0
  br label %bi_ya_enq
bi_ya_enq:
  %ya_kind = phi i32 [ 0, %bi_ya_sk ], [ %ya_k1, %bi_ya_tx ]
  %ya_enq_fn = load ptr, ptr %mt_b, align 8
  call void %ya_enq_fn(ptr %mt_b, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %by_fp, i32 %ys, i32 64, i32 64, i32 %ux_i, i32 %uy_i, i32 %mv_r16, i32 %mv_c16, i32 %ifilt, i32 %ya_kind, i32 4, ptr %dq)
  br label %bi_y_cp_d

bi_y_sync:
  br i1 %bi_pre_pred, label %bi_y_pre, label %bi_y_chk_cp
bi_y_pre:
  br i1 %is_sk_b, label %bi_y_pre_sk, label %bi_y_pre_tx
bi_y_pre_sk:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 0, i32 %ur_i, i32 %uc_i, i32 4)
  br label %bi_y_cp_d
bi_y_pre_tx:
  br i1 %by_inb, label %bi_y_tx, label %bi_y_pre_ld
bi_y_pre_ld:
  call void @avm_inter_load_clipped(ptr %blk_y, i32 64, ptr %cy_b, i32 %ys, i32 64, i32 64, i32 %ux_i, i32 %uy_i, i32 %fw, i32 %fh)
  br label %bi_y_tx
bi_y_chk_cp:
  br i1 %bi_is_std_cp, label %bi_y_cp_avg, label %bi_y_chk_w
bi_y_cp_avg:
  %bi_y_r1_64 = zext i32 %cp_ref1_f to i64
  %p_bi_y_sl1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %bi_y_r1_64
  %bi_y_sl1   = load i32, ptr %p_bi_y_sl1, align 4
  %bi_y_sl1_64 = zext i32 %bi_y_sl1 to i64
  %p_bi_y_r1y = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %bi_y_sl1_64
  %bi_y_r1y   = load ptr, ptr %p_bi_y_r1y, align 8
  %biy_mv1_r16 = shl i32 %mv1_r, 1
  %biy_mv1_c16 = shl i32 %mv1_c, 1
  %biy_cp_gm_b = and i32 %cp_fl_fin, 64
  %biy_cp_is_gm = icmp ne i32 %biy_cp_gm_b, 0
  %p_biy_cwok0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %rf64_cl
  %p_biy_cwok1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %bi_y_r1_64
  %biy_cwok0   = load i32, ptr %p_biy_cwok0, align 4
  %biy_cwok1   = load i32, ptr %p_biy_cwok1, align 4
  %biy_cw0_nz  = icmp ne i32 %biy_cwok0, 0
  %biy_cw1_nz  = icmp ne i32 %biy_cwok1, 0
  %biy_cp_gmw0 = and i1 %biy_cp_is_gm, %biy_cw0_nz
  %biy_cp_gmw1 = and i1 %biy_cp_is_gm, %biy_cw1_nz
  %biy_cp_wcw0 = and i1 %is_mm_wc, %wd_sh_ok
  %biy_cp_wcw1 = and i1 %is_mm_wc, %wc1_ok
  %biy_cp_uw0  = or i1 %biy_cp_gmw0, %biy_cp_wcw0
  %biy_cp_uw1  = or i1 %biy_cp_gmw1, %biy_cp_wcw1
  %biy_cp_m0   = select i1 %is_mm_wc, ptr %wd_wmat, ptr null
  %biy_cp_a0   = select i1 %is_mm_wc, ptr %wd_alpha, ptr null
  %biy_wd_aff  = load i32, ptr %wd_aff, align 4
  %biy_cp_m1   = select i1 %is_mm_wc, ptr %wc1_wmat, ptr null
  %biy_cp_a1   = select i1 %is_mm_wc, ptr %wc1_alpha, ptr null
  %biy_wc1_aff = load i32, ptr %wc1_aff, align 4
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %biy_cp_uw0, ptr %ref_y,    i32 %ys, i32 %fw, i32 %fh, ptr %cp_p0, i32 64, i32 64, i32 %ux_i, i32 %uy_i, i32 %mv_r16,     i32 %mv_c16,     i32 %ifilt, i32 %uc_i, i32 %ur_i, i32 16, i32 16, i32 0, ptr %biy_cp_m0, ptr %biy_cp_a0, i32 %biy_wd_aff)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %bi_y_sl1,  i1 %biy_cp_uw1, ptr %bi_y_r1y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_p1, i32 64, i32 64, i32 %ux_i, i32 %uy_i, i32 %biy_mv1_r16, i32 %biy_mv1_c16, i32 %ifilt, i32 %uc_i, i32 %ur_i, i32 16, i32 16, i32 0, ptr %biy_cp_m1, ptr %biy_cp_a1, i32 %biy_wc1_aff)
  br i1 %blk_ct1, label %bi_y_cp_seg, label %bi_y_cp_wtd
bi_y_cp_seg:
  %biy_ms_b   = icmp ne i32 %blk_ms_f, 0
  %biy_seg_p0 = select i1 %biy_ms_b, ptr %cp_p1, ptr %cp_p0
  %biy_seg_p1 = select i1 %biy_ms_b, ptr %cp_p0, ptr %cp_p1
  call void @avm_v15_w_mask_420_8bit(ptr %by_dst, i32 %by_str, ptr %biy_seg_p0, ptr %biy_seg_p1, i32 64, i32 64, ptr %seg_mask, i32 32, i32 %blk_ms_f)
  br label %bi_y_after_mc
bi_y_cp_wtd:
  call void @avm_v15_wtd_avg_prep_8bit(ptr %by_dst, i32 %by_str, ptr %cp_p0, ptr %cp_p1, i32 64, i32 64, i32 %cwp_wt_f)
  br label %bi_y_after_mc
bi_y_chk_w:
  br i1 %bi_use_w, label %bi_y_warp, label %bi_y_mc
bi_y_warp:
  call void @avm_v15_warp_affine_block(ptr %ref_y, i32 %ys, i32 %iw4_bw, i32 %ih4_bw, ptr %by_dst, ptr null, i32 %by_str, i32 %uc_i, i32 %ur_i, i32 16, i32 16, i32 0, i32 0, ptr %bi_use_wm, ptr %bi_use_wa, i32 %bi_use_wf)
  br label %bi_y_after_mc
bi_y_mc:
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %by_dst, i32 %by_str, i32 64, i32 64, i32 %ux_i, i32 %uy_i, i32 %mv_r16, i32 %mv_c16, i32 %ifilt)
  br label %bi_y_after_mc
bi_y_after_mc:
  br i1 %is_sk_b, label %bi_y_sk, label %bi_y_tx

bi_y_sk:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 0, i32 %ur_i, i32 %uc_i, i32 4)
  br label %bi_y_cp

bi_y_tx:
  %ey_br = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 0, i32 %ur_i, i32 %uc_i, i32 4, ptr %dq, i32 3, ptr %p_itx_b)
  %ey_b = and i32 %ey_br, 65535
  %ey_bi = lshr i32 %ey_br, 16
  %hy_b = icmp sgt i32 %ey_b, 0
  br i1 %hy_b, label %bi_y_id, label %bi_y_cp

bi_y_id:
  %use_idtx_b = icmp ne i32 %ey_bi, 0
  br i1 %use_idtx_b, label %bi_y_idtx, label %bi_y_idct
bi_y_idtx:
  call void @avm_v15_idtx2d_add_8bit(ptr %dq, ptr %by_dst, i32 %by_str, i32 4)
  br label %bi_y_cp
bi_y_idct:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %by_dst, i32 %by_str, i32 4)
  br label %bi_y_cp

bi_y_cp:
  br i1 %by_inb, label %bi_y_cp_d, label %bi_y_cp_slow
bi_y_cp_slow:
  call void @avm_inter_copy_clipped(ptr %cy_b, i32 %ys, ptr %blk_y, i32 64, i32 64, i32 64, i32 %ux_i, i32 %uy_i, i32 %fw, i32 %fh)
  br label %bi_y_cp_d
bi_y_cp_d:
  %irc_or = or i32 %ir64, %ic64
  %irc_16 = and i32 %irc_or, 16
  %do_uv_b = icmp eq i32 %irc_16, 0
  br i1 %do_uv_b, label %bi_uv, label %bi_c64_l

bi_uv:
  %ucr_i = ashr i32 %ur_i, 1
  %ucc_i = ashr i32 %uc_i, 1
  %ucx_i = ashr i32 %ux_i, 1
  %ucy_i = ashr i32 %uy_i, 1
  %uv_rect_i = select i1 %is_256_i, i32 0, i32 %rect_i
  %is_uri1 = icmp eq i32 %uv_rect_i, 1
  %is_uri2 = icmp eq i32 %uv_rect_i, 2
  %is_uri_nz = icmp ne i32 %uv_rect_i, 0
  %ucw_b = select i1 %is_uri2, i32 32, i32 64
  %uch_b = select i1 %is_uri1, i32 32, i32 64
  %is_64x32_i = zext i1 %is_uri1 to i32
  %ucx_e = add i32 %ucx_i, %ucw_b
  %ucy_e = add i32 %ucy_i, %uch_b
  %uvx_ok = icmp sle i32 %ucx_e, %uv_w
  %uvy_ok = icmp sle i32 %ucy_e, %uv_h
  %buv_inb = and i1 %uvx_ok, %uvy_ok
  %buv_do0 = mul i32 %ucy_i, %uvs
  %buv_do = add i32 %buv_do0, %ucx_i
  %buv_do64 = sext i32 %buv_do to i64
  %bu_fp = getelementptr inbounds i8, ptr %cu_b, i64 %buv_do64
  %bv_fp = getelementptr inbounds i8, ptr %cv_b, i64 %buv_do64
  %bu_dst = select i1 %buv_inb, ptr %bu_fp, ptr %blk_u
  %bv_dst = select i1 %buv_inb, ptr %bv_fp, ptr %blk_v
  %buv_str = select i1 %buv_inb, i32 %uvs, i32 %ucw_b
  br i1 %mt_b_ok, label %bi_uv_async, label %bi_uv_sync

bi_uv_async:
  %uva_rk = select i1 %is_uri1, i32 3, i32 4
  %uva_tk = select i1 %is_uri_nz, i32 %uva_rk, i32 1
  br i1 %is_sk_b, label %bi_uva_sk, label %bi_uva_tx
bi_uva_sk:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 1, i32 %ucr_i, i32 %ucc_i, i32 4)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 2, i32 %ucr_i, i32 %ucc_i, i32 4)
  %uva_fn_s = load ptr, ptr %mt_b, align 8
  call void %uva_fn_s(ptr %mt_b, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %bu_fp, i32 %uvs, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv_r, i32 %mv_c, i32 %ifilt, i32 0, i32 4, ptr null)
  call void %uva_fn_s(ptr %mt_b, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %bv_fp, i32 %uvs, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv_r, i32 %mv_c, i32 %ifilt, i32 0, i32 4, ptr null)
  br label %bi_c64_l
bi_uva_tx:
  %eua_b = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 1, i32 %ucr_i, i32 %ucc_i, i32 4, ptr %dq, i32 1, ptr null)
  %hua_b = icmp sgt i32 %eua_b, 0
  %ua_dc = icmp eq i32 %eua_b, 1
  %ua_sq = icmp eq i32 %uva_tk, 1
  %ua_dc_ok = and i1 %ua_dc, %ua_sq
  %ua_tk = select i1 %ua_dc_ok, i32 5, i32 %uva_tk
  %ua_k = select i1 %hua_b, i32 %ua_tk, i32 0
  %uva_fn_t = load ptr, ptr %mt_b, align 8
  call void %uva_fn_t(ptr %mt_b, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %bu_fp, i32 %uvs, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv_r, i32 %mv_c, i32 %ifilt, i32 %ua_k, i32 4, ptr %dq)
  %eva_b = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 2, i32 %ucr_i, i32 %ucc_i, i32 4, ptr %dq, i32 %v_int_b, ptr null)
  %hva_b = icmp sgt i32 %eva_b, 0
  %va_dc = icmp eq i32 %eva_b, 1
  %va_dc_ok = and i1 %va_dc, %ua_sq
  %va_tk = select i1 %va_dc_ok, i32 5, i32 %uva_tk
  %va_k = select i1 %hva_b, i32 %va_tk, i32 0
  call void %uva_fn_t(ptr %mt_b, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %bv_fp, i32 %uvs, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv_r, i32 %mv_c, i32 %ifilt, i32 %va_k, i32 4, ptr %dq)
  br label %bi_c64_l

bi_uv_sync:
  br i1 %bi_pre_pred, label %bi_uv_pre, label %bi_uv_chk_cp
bi_uv_pre:
  br i1 %is_sk_b, label %bi_uv_pre_sk, label %bi_uv_pre_tx
bi_uv_pre_sk:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 1, i32 %ucr_i, i32 %ucc_i, i32 4)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 2, i32 %ucr_i, i32 %ucc_i, i32 4)
  br label %bi_c64_l
bi_uv_pre_tx:
  br i1 %buv_inb, label %bi_u_tx, label %bi_uv_pre_ld
bi_uv_pre_ld:
  call void @avm_inter_load_clipped(ptr %blk_u, i32 %buv_str, ptr %cu_b, i32 %uvs, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %uv_w, i32 %uv_h)
  call void @avm_inter_load_clipped(ptr %blk_v, i32 %buv_str, ptr %cv_b, i32 %uvs, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %uv_w, i32 %uv_h)
  br label %bi_u_tx
bi_uv_chk_cp:
  br i1 %bi_is_std_cp, label %bi_uv_cp_avg, label %bi_uv_chk_w
bi_uv_cp_avg:
  %bi_uv_r1_64  = zext i32 %cp_ref1_f to i64
  %p_bi_uv_sl1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %bi_uv_r1_64
  %bi_uv_sl1    = load i32, ptr %p_bi_uv_sl1, align 4
  %bi_uv_sl1_64 = zext i32 %bi_uv_sl1 to i64
  %p_bi_uv_r1u  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %bi_uv_sl1_64
  %p_bi_uv_r1v  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %bi_uv_sl1_64
  %bi_uv_r1u    = load ptr, ptr %p_bi_uv_r1u, align 8
  %bi_uv_r1v    = load ptr, ptr %p_bi_uv_r1v, align 8
  %biuv_cp_gm_b = and i32 %cp_fl_fin, 64
  %biuv_cp_is_gm = icmp ne i32 %biuv_cp_gm_b, 0
  %p_biuv_cwok0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %rf64_cl
  %p_biuv_cwok1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %bi_uv_r1_64
  %biuv_cwok0   = load i32, ptr %p_biuv_cwok0, align 4
  %biuv_cwok1   = load i32, ptr %p_biuv_cwok1, align 4
  %biuv_cw0_nz  = icmp ne i32 %biuv_cwok0, 0
  %biuv_cw1_nz  = icmp ne i32 %biuv_cwok1, 0
  %biuv_cp_gmw0 = and i1 %biuv_cp_is_gm, %biuv_cw0_nz
  %biuv_cp_gmw1 = and i1 %biuv_cp_is_gm, %biuv_cw1_nz
  %biuv_cp_wcw0 = and i1 %is_mm_wc, %wd_sh_ok
  %biuv_cp_wcw1 = and i1 %is_mm_wc, %wc1_ok
  %biuv_cp_uw0  = or i1 %biuv_cp_gmw0, %biuv_cp_wcw0
  %biuv_cp_uw1  = or i1 %biuv_cp_gmw1, %biuv_cp_wcw1
  %biuv_cp_m0   = select i1 %is_mm_wc, ptr %wd_wmat, ptr null
  %biuv_cp_a0   = select i1 %is_mm_wc, ptr %wd_alpha, ptr null
  %biuv_wd_aff  = load i32, ptr %wd_aff, align 4
  %biuv_cp_m1   = select i1 %is_mm_wc, ptr %wc1_wmat, ptr null
  %biuv_cp_a1   = select i1 %is_mm_wc, ptr %wc1_alpha, ptr null
  %biuv_wc1_aff = load i32, ptr %wc1_aff, align 4
  %biuv_bw_mi_w = select i1 %is_uri2, i32 16, i32 32
  %biuv_bh_mi_w = select i1 %is_uri1, i32 16, i32 32
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %biuv_cp_uw0, ptr %ref_u,     i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv_r,  i32 %mv_c,  i32 %ifilt, i32 %uc_i, i32 %ur_i, i32 %biuv_bw_mi_w, i32 %biuv_bh_mi_w, i32 1, ptr %biuv_cp_m0, ptr %biuv_cp_a0, i32 %biuv_wd_aff)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %bi_uv_sl1, i1 %biuv_cp_uw1, ptr %bi_uv_r1u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv1_r, i32 %mv1_c, i32 %ifilt, i32 %uc_i, i32 %ur_i, i32 %biuv_bw_mi_w, i32 %biuv_bh_mi_w, i32 1, ptr %biuv_cp_m1, ptr %biuv_cp_a1, i32 %biuv_wc1_aff)
  call void @avm_v15_wtd_avg_prep_8bit(ptr %bu_dst, i32 %buv_str, ptr %cp_p0, ptr %cp_p1, i32 %ucw_b, i32 %uch_b, i32 %cwp_wt_f)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %biuv_cp_uw0, ptr %ref_v,     i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv_r,  i32 %mv_c,  i32 %ifilt, i32 %uc_i, i32 %ur_i, i32 %biuv_bw_mi_w, i32 %biuv_bh_mi_w, i32 1, ptr %biuv_cp_m0, ptr %biuv_cp_a0, i32 %biuv_wd_aff)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %bi_uv_sl1, i1 %biuv_cp_uw1, ptr %bi_uv_r1v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv1_r, i32 %mv1_c, i32 %ifilt, i32 %uc_i, i32 %ur_i, i32 %biuv_bw_mi_w, i32 %biuv_bh_mi_w, i32 1, ptr %biuv_cp_m1, ptr %biuv_cp_a1, i32 %biuv_wc1_aff)
  call void @avm_v15_wtd_avg_prep_8bit(ptr %bv_dst, i32 %buv_str, ptr %cp_p0, ptr %cp_p1, i32 %ucw_b, i32 %uch_b, i32 %cwp_wt_f)
  br label %bi_uv_after_mc
bi_uv_chk_w:
  br i1 %bi_use_w, label %bi_uv_warp, label %bi_uv_mc
bi_uv_warp:
  %uv_bw_mi_w = select i1 %is_uri2, i32 16, i32 32
  %uv_bh_mi_w = select i1 %is_uri1, i32 16, i32 32
  call void @avm_v15_warp_affine_block(ptr %ref_u, i32 %uvs, i32 %iw4_bw, i32 %ih4_bw, ptr %bu_dst, ptr null, i32 %buv_str, i32 %uc_i, i32 %ur_i, i32 %uv_bw_mi_w, i32 %uv_bh_mi_w, i32 1, i32 1, ptr %bi_use_wm, ptr %bi_use_wa, i32 %bi_use_wf)
  call void @avm_v15_warp_affine_block(ptr %ref_v, i32 %uvs, i32 %iw4_bw, i32 %ih4_bw, ptr %bv_dst, ptr null, i32 %buv_str, i32 %uc_i, i32 %ur_i, i32 %uv_bw_mi_w, i32 %uv_bh_mi_w, i32 1, i32 1, ptr %bi_use_wm, ptr %bi_use_wa, i32 %bi_use_wf)
  br label %bi_uv_after_mc
bi_uv_mc:
  call void @avm_v15_mc_8bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %bu_dst, i32 %buv_str, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv_r, i32 %mv_c, i32 %ifilt)
  call void @avm_v15_mc_8bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %bv_dst, i32 %buv_str, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %mv_r, i32 %mv_c, i32 %ifilt)
  br label %bi_uv_after_mc
bi_uv_after_mc:
  br i1 %is_sk_b, label %bi_uv_sk, label %bi_u_tx

bi_uv_sk:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 1, i32 %ucr_i, i32 %ucc_i, i32 4)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 2, i32 %ucr_i, i32 %ucc_i, i32 4)
  br label %bi_uv_cp

bi_u_tx:
  %eu_b = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 1, i32 %ucr_i, i32 %ucc_i, i32 4, ptr %dq, i32 1, ptr null)
  %hu_b = icmp sgt i32 %eu_b, 0
  br i1 %hu_b, label %bi_u_idct, label %bi_v_tx
bi_u_idct:
  br i1 %is_uri_nz, label %bi_u_idr, label %bi_u_ids
bi_u_idr:
  call void @avm_v15_idct2d_rect_add_8bit(ptr %dq, ptr %bu_dst, i32 %buv_str, i32 %is_64x32_i)
  br label %bi_v_tx
bi_u_ids:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %bu_dst, i32 %buv_str, i32 4)
  br label %bi_v_tx
bi_v_tx:
  %ev_b = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 2, i32 %ucr_i, i32 %ucc_i, i32 4, ptr %dq, i32 %v_int_b, ptr null)
  %hv_b = icmp sgt i32 %ev_b, 0
  br i1 %hv_b, label %bi_v_idct, label %bi_uv_cp
bi_v_idct:
  br i1 %is_uri_nz, label %bi_v_idr, label %bi_v_ids
bi_v_idr:
  call void @avm_v15_idct2d_rect_add_8bit(ptr %dq, ptr %bv_dst, i32 %buv_str, i32 %is_64x32_i)
  br label %bi_uv_cp
bi_v_ids:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %bv_dst, i32 %buv_str, i32 4)
  br label %bi_uv_cp

bi_uv_cp:
  br i1 %buv_inb, label %bi_c64_l, label %bi_uv_cp_slow
bi_uv_cp_slow:
  call void @avm_inter_copy_clipped(ptr %cu_b, i32 %uvs, ptr %blk_u, i32 %ucw_b, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %uv_w, i32 %uv_h)
  call void @avm_inter_copy_clipped(ptr %cv_b, i32 %uvs, ptr %blk_v, i32 %ucw_b, i32 %ucw_b, i32 %uch_b, i32 %ucx_i, i32 %ucy_i, i32 %uv_w, i32 %uv_h)
  br label %bi_c64_l

bi_c64_l:
  %ic64_n = add i32 %ic64, 16
  br label %bi_c64
bi_r64_l:
  %ir64_n = add i32 %ir64, 16
  br label %bi_r64
bi_c128_l:
  %ic128_n = add i32 %ic128, 32
  br label %bi_c128
bi_r128_l:
  %ir128_n = add i32 %ir128, 32
  br label %bi_r128

bi_done:
  call void @avm_v15_mark_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 1)
  ret void

small_inter:
  %p_cy_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %p_cu_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %p_cv_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %cy = load ptr, ptr %p_cy_s, align 8
  %cu = load ptr, ptr %p_cu_s, align 8
  %cv = load ptr, ptr %p_cv_s, align 8
  %bw_s = shl i32 4, %bw_sh
  %bh_s = shl i32 4, %bh_sh
  %is_rect_s = icmp ne i32 %rect_i, 0
  %sbx_e = add i32 %bx, %bw_s
  %sby_e = add i32 %by, %bh_s
  %syx_ok = icmp sle i32 %sbx_e, %fw
  %syy_ok = icmp sle i32 %sby_e, %fh
  %sy_inb = and i1 %syx_ok, %syy_ok
  %sy_do0 = mul i32 %by, %ys
  %sy_do = add i32 %sy_do0, %bx
  %sy_do64 = sext i32 %sy_do to i64
  %sy_fp = getelementptr inbounds i8, ptr %cy, i64 %sy_do64
  %sy_dst = select i1 %sy_inb, ptr %sy_fp, ptr %blk_y
  %sy_str = select i1 %sy_inb, i32 %ys, i32 %bw_s

  %p_cbs_si   = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 89
  %cbs_si     = load i32, ptr %p_cbs_si, align 4
  %cbs_si_is0 = icmp eq i32 %cbs_si, 0
  %cbs_si_gt0 = icmp sgt i32 %cbs_si, 0
  %min_mi_s   = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %min_lt16_s = icmp slt i32 %min_mi_s, 16
  %do_sub8x8_uv = and i1 %cbs_si_gt0, %min_lt16_s
  %not_sub8x8_uv = xor i1 %do_sub8x8_uv, true
  %has_chroma = icmp ne i32 %cbs_si, -1
  %cbs_si_mc0 = lshr i32 %cbs_si, 1
  %cbs_si_mc  = and i32 %cbs_si_mc0, 1023
  %cbs_si_mr0 = lshr i32 %cbs_si, 11
  %cbs_si_mr  = and i32 %cbs_si_mr0, 1023
  %cbs_si_wl0 = lshr i32 %cbs_si, 21
  %cbs_si_wl  = and i32 %cbs_si_wl0, 7
  %cbs_si_hl0 = lshr i32 %cbs_si, 25
  %cbs_si_hl  = and i32 %cbs_si_hl0, 7
  %cbs_cw4    = shl i32 1, %cbs_si_wl
  %cbs_ch4    = shl i32 1, %cbs_si_hl
  %c_bwsh_c0  = sub i32 %cbs_si_wl, 1
  %c_bhsh_c0  = sub i32 %cbs_si_hl, 1
  %c_bwsh_c   = call i32 @llvm.smax.i32(i32 %c_bwsh_c0, i32 0)
  %c_bhsh_c   = call i32 @llvm.smax.i32(i32 %c_bhsh_c0, i32 0)
  %c_bsl = sub i32 %bsl_u, 1
  %c_bwsh0 = sub i32 %bw_sh, 1
  %c_bhsh0 = sub i32 %bh_sh, 1
  %c_bwsh_d = call i32 @llvm.smax.i32(i32 %c_bwsh0, i32 0)
  %c_bhsh_d = call i32 @llvm.smax.i32(i32 %c_bhsh0, i32 0)
  %c_bwsh  = select i1 %cbs_si_gt0, i32 %c_bwsh_c, i32 %c_bwsh_d
  %c_bhsh  = select i1 %cbs_si_gt0, i32 %c_bhsh_c, i32 %c_bhsh_d
  %c_is_rect = icmp ne i32 %c_bwsh, %c_bhsh
  %cbw = shl i32 4, %c_bwsh
  %cbh = shl i32 4, %c_bhsh
  %cbx_d = ashr i32 %bx, 1
  %cby_d = ashr i32 %by, 1
  %cr_c  = lshr i32 %cbs_si_mr, 1
  %cc_c  = lshr i32 %cbs_si_mc, 1
  %cbx_c = shl i32 %cc_c, 2
  %cby_c = shl i32 %cr_c, 2
  %cbx = select i1 %cbs_si_gt0, i32 %cbx_c, i32 %cbx_d
  %cby = select i1 %cbs_si_gt0, i32 %cby_c, i32 %cby_d
  %scbx_e = add i32 %cbx, %cbw
  %scby_e = add i32 %cby, %cbh
  %suvx_ok = icmp sle i32 %scbx_e, %uv_w
  %suvy_ok = icmp sle i32 %scby_e, %uv_h
  %suv_inb_raw = and i1 %suvx_ok, %suvy_ok
  %suv_inb = and i1 %suv_inb_raw, %has_chroma
  %suv_do0 = mul i32 %cby, %uvs
  %suv_do = add i32 %suv_do0, %cbx
  %suv_do64 = sext i32 %suv_do to i64
  %su_fp = getelementptr inbounds i8, ptr %cu, i64 %suv_do64
  %sv_fp = getelementptr inbounds i8, ptr %cv, i64 %suv_do64
  %su_dst = select i1 %suv_inb, ptr %su_fp, ptr %blk_u
  %sv_dst = select i1 %suv_inb, ptr %sv_fp, ptr %blk_v
  %suv_str = select i1 %suv_inb, i32 %uvs, i32 %cbw
  %p_mt_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %mt_s = load ptr, ptr %p_mt_s, align 8
  %mt_s_ok0 = icmp ne ptr %mt_s, null
  %not_cp_s = xor i1 %is_comp_f, true
  %not_rc_s = xor i1 %is_rect_s, true
  %p_fmm_m  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 82
  %fmm_mv   = load i32, ptr %p_fmm_m, align 4
  %fmm_ii_m = and i32 %fmm_mv, 2
  %not_ii_f = icmp eq i32 %fmm_ii_m, 0
  %not_tp_s = icmp eq i32 %tx_part, 0
  %not_ii_s = icmp slt i32 %ii_mode_f, 0
  %not_bw_s = icmp eq i32 %bawp_y_f, 0
  %p_wok_sa = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %rf64_cl
  %wok_sa0  = load i32, ptr %p_wok_sa, align 4
  %wok_sa   = select i1 %rf_lt7_mc, i32 %wok_sa0, i32 0
  %is_gm_sa = icmp eq i32 %mode_fin, 1
  %has_w_sa = icmp ne i32 %wok_sa, 0
  %gm_use_w = and i1 %is_gm_sa, %min_gt1s
  %gm_use_w2 = and i1 %gm_use_w, %has_w_sa
  %sr_use_w = or i1 %gm_use_w2, %wd_valid
  %not_gm_w = xor i1 %sr_use_w, true
  %mt_s_ok1 = and i1 %mt_s_ok0, %not_cp_s
  %mt_s_ok2 = and i1 %mt_s_ok1, %not_rc_s
  %mt_s_ok3 = and i1 %mt_s_ok2, %not_tp_s
  %mt_s_ok4 = and i1 %mt_s_ok3, %not_ii_s
  %mt_s_ok5 = and i1 %mt_s_ok4, %not_ii_f
  %mt_s_ok6 = and i1 %mt_s_ok5, %not_gm_w
  %mt_s_ok7 = and i1 %mt_s_ok6, %cbs_si_is0
  %p_f75_sa = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 75
  %f75_sa   = load i32, ptr %p_f75_sa, align 4
  %cc_sa_b  = and i32 %f75_sa, 64
  %not_cc_sa = icmp eq i32 %cc_sa_b, 0
  %mt_s_ok8 = and i1 %mt_s_ok7, %not_bw_s
  %mt_s_ok9 = and i1 %mt_s_ok8, %not_cc_sa
  %not_tip_sa = icmp ne i32 %ref_f_fin, 7
  %mt_s_ok  = and i1 %mt_s_ok9, %not_tip_sa
  br i1 %mt_s_ok, label %small_async, label %small_sync

small_async:
  %cra = ashr i32 %mi_row, 1
  %cca = ashr i32 %mi_col, 1
  %is_ska = icmp ne i32 %skip_tx_f, 0
  %sa_fn = load ptr, ptr %mt_s, align 8
  br i1 %is_ska, label %sa_skip, label %sa_txb
sa_skip:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 0, i32 %mi_row, i32 %mi_col, i32 %bsl)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 1, i32 %cra, i32 %cca, i32 %c_bsl)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 2, i32 %cra, i32 %cca, i32 %c_bsl)
  call void %sa_fn(ptr %mt_s, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %sy_fp, i32 %ys, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %mv_r16, i32 %mv_c16, i32 %ifilt, i32 0, i32 %bsl, ptr null)
  call void %sa_fn(ptr %mt_s, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %su_fp, i32 %uvs, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 %ifilt, i32 0, i32 %c_bsl, ptr null)
  call void %sa_fn(ptr %mt_s, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %sv_fp, i32 %uvs, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 %ifilt, i32 0, i32 %c_bsl, ptr null)
  br label %sa_done
sa_txb:
  %p_itxa = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %eya_r = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 0, i32 %mi_row, i32 %mi_col, i32 %bsl, ptr %dq, i32 1, ptr %p_itxa)
  %eya = and i32 %eya_r, 65535
  %eya_id = lshr i32 %eya_r, 16
  %hya = icmp sgt i32 %eya, 0
  %sa_uid = icmp ne i32 %eya_id, 0
  %p_hv_sa = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 67
  %hv_sa0  = load i32, ptr %p_hv_sa, align 4
  %hv_sa   = and i32 %hv_sa0, 63
  %hv_sanz = icmp ne i32 %hv_sa, 0
  %hv_sak  = add i32 %hv_sa, 16
  %sa_ydc = icmp eq i32 %eya, 1
  %sa_yk_idct = select i1 %sa_ydc, i32 5, i32 1
  %sa_yk_g = select i1 %hv_sanz, i32 %hv_sak, i32 %sa_yk_idct
  %sa_yk0 = select i1 %sa_uid, i32 2, i32 %sa_yk_g
  %sa_yk = select i1 %hya, i32 %sa_yk0, i32 0
  call void %sa_fn(ptr %mt_s, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %sy_fp, i32 %ys, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %mv_r16, i32 %mv_c16, i32 %ifilt, i32 %sa_yk, i32 %bsl, ptr %dq)
  %eua = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 1, i32 %cra, i32 %cca, i32 %c_bsl, ptr %dq, i32 1, ptr null)
  %hua = icmp sgt i32 %eua, 0
  %sa_udc = icmp eq i32 %eua, 1
  %sa_uk0 = select i1 %sa_udc, i32 5, i32 1
  %sa_uk = select i1 %hua, i32 %sa_uk0, i32 0
  call void %sa_fn(ptr %mt_s, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %su_fp, i32 %uvs, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 %ifilt, i32 %sa_uk, i32 %c_bsl, ptr %dq)
  %eva = call i32 @avm_v15_decode_txb_ex(ptr %core, ptr %m, i32 2, i32 %cra, i32 %cca, i32 %c_bsl, ptr %dq, i32 1, ptr null)
  %hva = icmp sgt i32 %eva, 0
  %sa_vdc = icmp eq i32 %eva, 1
  %sa_vk0 = select i1 %sa_vdc, i32 5, i32 1
  %sa_vk = select i1 %hva, i32 %sa_vk0, i32 0
  call void %sa_fn(ptr %mt_s, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %sv_fp, i32 %uvs, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 %ifilt, i32 %sa_vk, i32 %c_bsl, ptr %dq)
  br label %sa_done
sa_done:
  call void @avm_v15_mark_coded_and_dc(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bsl, i32 1)
  ret void

small_sync:
  br i1 %is_comp_f, label %small_comp_avg, label %small_single_mc

small_single_mc:
  %is_tip_mc = icmp eq i32 %ref_f_fin, 7
  br i1 %is_tip_mc, label %small_tip_mc, label %small_single_non_tip

small_tip_mc:
  %p_tm_r0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_tm_r1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %p_tm_sf0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 6
  %p_tm_sf1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 7
  %p_tm_wt  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 2
  %tm_r0    = load i32, ptr %p_tm_r0, align 4
  %tm_r1    = load i32, ptr %p_tm_r1, align 4
  %tm_sf0   = load i32, ptr %p_tm_sf0, align 4
  %tm_sf1   = load i32, ptr %p_tm_sf1, align 4
  %tm_wt_i  = load i32, ptr %p_tm_wt, align 4
  %tm_both  = icmp sge i32 %tm_r1, 0
  %tm_r1_cl = select i1 %tm_both, i32 %tm_r1, i32 %tm_r0
  %tm_r0_64 = zext i32 %tm_r0 to i64
  %tm_r1_64 = zext i32 %tm_r1_cl to i64
  %p_tsl0   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tm_r0_64
  %p_tsl1   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tm_r1_64
  %tsl0     = load i32, ptr %p_tsl0, align 4
  %tsl1     = load i32, ptr %p_tsl1, align 4
  %tsl0_64  = zext i32 %tsl0 to i64
  %tsl1_64  = zext i32 %tsl1 to i64
  %p_tr0y   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %tsl0_64
  %p_tr0u   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %tsl0_64
  %p_tr0v   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %tsl0_64
  %p_tr1y   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %tsl1_64
  %p_tr1u   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %tsl1_64
  %p_tr1v   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %tsl1_64
  %tr0_y    = load ptr, ptr %p_tr0y, align 8
  %tr0_u    = load ptr, ptr %p_tr0u, align 8
  %tr0_v    = load ptr, ptr %p_tr0v, align 8
  %tr1_y    = load ptr, ptr %p_tr1y, align 8
  %tr1_u    = load ptr, ptr %p_tr1u, align 8
  %tr1_v    = load ptr, ptr %p_tr1v, align 8
  %tm_wt64  = zext i32 %tm_wt_i to i64
  %p_tcwp   = getelementptr inbounds [8 x i32], ptr @avm_tip_wts, i64 0, i64 %tm_wt64
  %t_cwp    = load i32, ptr %p_tcwp, align 4
  %p_trd0   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %tm_r0_64
  %p_trd1   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %tm_r1_64
  %trd0     = load i32, ptr %p_trd0, align 4
  %trd1_raw = load i32, ptr %p_trd1, align 4
  %trd1     = select i1 %tm_both, i32 %trd1_raw, i32 0
  %p_ts16   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %p_ts18   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %ts16     = load i32, ptr %p_ts16, align 4
  %ts18     = load i32, ptr %p_ts18, align 4
  %t_trmv0  = lshr i32 %ts18, 27
  %t_trmv   = and i32 %t_trmv0, 1
  %t_opfl0  = lshr i32 %ts16, 26
  %t_opfl1  = and i32 %t_opfl0, 3
  %t_opfl_b = icmp ne i32 %t_opfl1, 0
  %t_opfl   = select i1 %t_opfl_b, i32 2, i32 0
  %t_rmv0   = lshr i32 %ts16, 25
  %t_rmv1   = and i32 %t_rmv0, 1
  %t_rmv    = shl i32 %t_rmv1, 2
  %t_both   = select i1 %tm_both, i32 8, i32 0
  %t_imb0   = lshr i32 %ts18, 31
  %t_imb    = shl i32 %t_imb0, 4
  %t_hc     = select i1 %has_chroma, i32 32, i32 0
  %t_fl0    = or i32 %t_trmv, %t_opfl
  %t_fl1    = or i32 %t_fl0, %t_rmv
  %t_fl2    = or i32 %t_fl1, %t_both
  %t_fl3    = or i32 %t_fl2, %t_imb
  %t_fl4    = or i32 %t_fl3, %t_hc
  %t_flt_sh = shl i32 %ifilt, 7
  %t_flags  = or i32 %t_fl4, %t_flt_sh
  %p_trp    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %t_rp     = load ptr, ptr %p_trp, align 8
  %p_tiw8   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %t_iw8    = load i32, ptr %p_tiw8, align 4
  %p_tmig   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %p_tmic   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %t_mig    = load ptr, ptr %p_tmig, align 8
  %t_mic    = load i32, ptr %p_tmic, align 4
  %t_fhp7   = add i32 %fh, 7
  %t_fmir0  = lshr i32 %t_fhp7, 3
  %t_fmir   = shl i32 %t_fmir0, 1
  %t_mic64  = zext i32 %t_mic to i64
  %t_fmir64 = zext i32 %t_fmir to i64
  %t_mitot  = mul i64 %t_mic64, %t_fmir64
  %t_rmvo   = mul i64 %t_mitot, 14
  %t_rmig   = getelementptr inbounds i8, ptr %t_mig, i64 %t_rmvo
  %p_rmv_et = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  %rmv_et   = load ptr, ptr %p_rmv_et, align 8
  %use_ret  = icmp ne ptr %rmv_et, null
  %t_rmvg   = select i1 %use_ret, ptr %rmv_et, ptr %t_rmig
  %t_du     = select i1 %has_chroma, ptr %su_dst, ptr null
  %t_dv     = select i1 %has_chroma, ptr %sv_dst, ptr null
  call void @avm_v15_tip_block_pred_8bit(ptr %tr0_y, ptr %tr1_y, i32 %ys, i32 %fw, i32 %fh, ptr %tr0_u, ptr %tr1_u, ptr %tr0_v, ptr %tr1_v, i32 %uvs, ptr %sy_dst, i32 %sy_str, ptr %t_du, ptr %t_dv, i32 %suv_str, i32 %bx, i32 %by, i32 %bw_s, i32 %bh_s, i32 %mv_r, i32 %mv_c, ptr %t_rp, ptr %t_rmvg, i32 %t_iw8, i32 %tm_sf0, i32 %tm_sf1, i32 %t_cwp, i32 %t_flags, i32 %trd0, i32 %trd1)
  br label %small_single_after

small_single_non_tip:
  br i1 %sr_use_w, label %small_single_warp, label %small_single_mc_std
small_single_warp:
  %fw_p7w = add i32 %fw, 7
  %fh_p7w = add i32 %fh, 7
  %iw8_w  = lshr i32 %fw_p7w, 3
  %ih8_w  = lshr i32 %fh_p7w, 3
  %iw4_w  = shl i32 %iw8_w, 1
  %ih4_w  = shl i32 %ih8_w, 1
  %sw_mo  = mul i32 %ref_f_fin, 6
  %sw_mo6 = zext i32 %sw_mo to i64
  %sw_ao  = shl i32 %ref_f_fin, 2
  %sw_ao6 = zext i32 %sw_ao to i64
  %p_swm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %sw_mo6
  %p_swa  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 92, i64 %sw_ao6
  %p_swf  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 93, i64 %rf64
  %sw_aff = load i32, ptr %p_swf, align 4
  %wd_aff_v = load i32, ptr %wd_aff, align 4
  %use_wm = select i1 %wd_valid, ptr %wd_wmat, ptr %p_swm
  %use_wa = select i1 %wd_valid, ptr %wd_alpha, ptr %p_swa
  %use_wf = select i1 %wd_valid, i32 %wd_aff_v, i32 %sw_aff
  call void @avm_v15_warp_affine_block(ptr %ref_y, i32 %ys,  i32 %iw4_w, i32 %ih4_w, ptr %sy_dst, ptr null, i32 %sy_str,  i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0, i32 0, ptr %use_wm, ptr %use_wa, i32 %use_wf)
  br i1 %do_sub8x8_uv, label %small_single_uv_s8, label %small_single_warp_uv
small_single_warp_uv:
  call void @avm_v15_warp_affine_block(ptr %ref_u, i32 %uvs, i32 %iw4_w, i32 %ih4_w, ptr %su_dst, ptr null, i32 %suv_str, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, i32 1, ptr %use_wm, ptr %use_wa, i32 %use_wf)
  call void @avm_v15_warp_affine_block(ptr %ref_v, i32 %uvs, i32 %iw4_w, i32 %ih4_w, ptr %sv_dst, ptr null, i32 %suv_str, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, i32 1, ptr %use_wm, ptr %use_wa, i32 %use_wf)
  br label %small_single_after
small_single_mc_std:
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %sy_dst, i32 %sy_str, i32 %bw_s, i32 %bh_s, i32 %bx, i32 %by, i32 %mv_r16, i32 %mv_c16, i32 %ifilt)
  br i1 %do_sub8x8_uv, label %small_single_uv_s8, label %small_single_uv_std
small_single_uv_s8:
  call void @avm_v15_sub8x8_mc_uv_8bit(ptr %ictx, ptr %su_dst, ptr %sv_dst, i32 %suv_str, i32 %uvs, i32 %uv_w, i32 %uv_h, i32 %cbs_si_mc, i32 %cbs_si_mr, i32 %cbs_cw4, i32 %cbs_ch4)
  br label %small_single_after
small_single_uv_std:
  call void @avm_v15_mc_8bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %su_dst, i32 %suv_str, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 %ifilt)
  call void @avm_v15_mc_8bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %sv_dst, i32 %suv_str, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 %ifilt)
  br label %small_single_after
small_single_after:
  %do_bawp_s = icmp ne i32 %bawp_y_f, 0
  br i1 %do_bawp_s, label %small_bawp, label %small_chk_ii

small_bawp:
  %ty0_bw  = shl i32 %r0_b, 2
  %ty0_bwc = shl i32 %r0_b, 1
  call void @avm_v15_bawp_8bit(ptr %ictx, i32 %bawp_y_f, i32 %mv_r, i32 %mv_c, ptr %sy_dst, i32 %sy_str, ptr %cy, i32 %ys, ptr %ref_y, i32 %ys, i32 %ref_f_fin, i32 %bx, i32 %by, i32 %bw_s, i32 %bh_s, i32 0, i32 %ty0_bw, i32 %fw, i32 %fh, i32 0, i32 256, ptr %bawp_ay)
  %do_bw_uv0 = icmp ne i32 %bawp_uv_f, 0
  %do_bw_uv1 = and i1 %do_bw_uv0, %has_chroma
  %do_bw_uv  = and i1 %do_bw_uv1, %not_sub8x8_uv
  br i1 %do_bw_uv, label %small_bawp_uv, label %small_txb_go

small_bawp_uv:
  %bw_ay = load i32, ptr %bawp_ay, align 4
  call void @avm_v15_bawp_8bit(ptr %ictx, i32 1, i32 %mv_r, i32 %mv_c, ptr %su_dst, i32 %suv_str, ptr %cu, i32 %uvs, ptr %ref_u, i32 %uvs, i32 %ref_f_fin, i32 %cbx, i32 %cby, i32 %cbw, i32 %cbh, i32 0, i32 %ty0_bwc, i32 %uv_w, i32 %uv_h, i32 1, i32 %bw_ay, ptr %bawp_ay)
  call void @avm_v15_bawp_8bit(ptr %ictx, i32 1, i32 %mv_r, i32 %mv_c, ptr %sv_dst, i32 %suv_str, ptr %cv, i32 %uvs, ptr %ref_v, i32 %uvs, i32 %ref_f_fin, i32 %cbx, i32 %cby, i32 %cbw, i32 %cbh, i32 0, i32 %ty0_bwc, i32 %uv_w, i32 %uv_h, i32 2, i32 %bw_ay, ptr %bawp_ay)
  br label %small_txb_go

small_chk_ii:
  %do_iib_s = icmp sge i32 %ii_mode_f, 0
  br i1 %do_iib_s, label %small_iiblend, label %small_txb_go

small_iiblend:
  ; Compute exact causal n_tr & n_bl for II_SMOOTH_PRED (dav2d recon_tmpl.c:3150-3185)
  %ty0_ii  = shl i32 %r0_b, 2
  %ty0_iic = shl i32 %r0_b, 1
  %bx_e_ii = add i32 %bx, %bw_s
  %by_e_ii = add i32 %by, %bh_s
  %tr_c0   = icmp sgt i32 %by, %ty0_ii
  %tr_c1   = icmp slt i32 %bx_e_ii, %fw
  %tr_c01  = and i1 %tr_c0, %tr_c1
  br i1 %tr_c01, label %ii_chk_tr, label %ii_tr_done
ii_chk_tr:
  %by_m64  = and i32 %by, 63
  %by_sb0  = icmp eq i32 %by_m64, 0
  br i1 %by_sb0, label %ii_tr_done, label %ii_chk_tr2
ii_chk_tr2:
  %bxe_m64 = and i32 %bx_e_ii, 63
  %bxe_sb0 = icmp eq i32 %bxe_m64, 0
  br i1 %bxe_sb0, label %ii_tr_done, label %ii_tr_mi
ii_tr_mi:
  %tr_mr   = sub i32 %mi_row, 1
  %tr_mc   = add i32 %mi_col, %bw_mi
  %p_tr_m  = call ptr @avm_mi_ptr(ptr %ictx, i32 %tr_mr, i32 %tr_mc)
  %tr_mv   = load i32, ptr %p_tr_m, align 4
  %tr_mb   = icmp ne i32 %tr_mv, 0
  %tr_mi_v = zext i1 %tr_mb to i32
  br label %ii_tr_done
ii_tr_done:
  %n_tr_ii = phi i32 [ 0, %small_iiblend ], [ 1, %ii_chk_tr ], [ 0, %ii_chk_tr2 ], [ %tr_mi_v, %ii_tr_mi ]
  %bl_c0   = icmp sgt i32 %bx, 0
  %bl_c1   = icmp slt i32 %by_e_ii, %fh
  %bl_c01  = and i1 %bl_c0, %bl_c1
  br i1 %bl_c01, label %ii_chk_bl, label %ii_bl_done
ii_chk_bl:
  %bye_m64 = and i32 %by_e_ii, 63
  %bye_sb0 = icmp eq i32 %bye_m64, 0
  br i1 %bye_sb0, label %ii_bl_done, label %ii_chk_bl2
ii_chk_bl2:
  %bx_m64  = and i32 %bx, 63
  %bx_sb0  = icmp eq i32 %bx_m64, 0
  br i1 %bx_sb0, label %ii_bl_done, label %ii_bl_mi
ii_bl_mi:
  %bl_mr   = add i32 %mi_row, %bh_mi
  %bl_mc   = sub i32 %mi_col, 1
  %p_bl_m  = call ptr @avm_mi_ptr(ptr %ictx, i32 %bl_mr, i32 %bl_mc)
  %bl_mv   = load i32, ptr %p_bl_m, align 4
  %bl_mb   = icmp ne i32 %bl_mv, 0
  %bl_mi_v = zext i1 %bl_mb to i32
  br label %ii_bl_done
ii_bl_done:
  %n_bl_ii = phi i32 [ 0, %ii_tr_done ], [ 0, %ii_chk_bl ], [ 1, %ii_chk_bl2 ], [ %bl_mi_v, %ii_bl_mi ]
  %ii_has_wm = icmp sge i32 %ii_widx_f, 0
  br i1 %ii_has_wm, label %ii_gen_wm, label %ii_do_blend
ii_gen_wm:
  call void @avm_v15_wedge_gen_masks(i32 %ii_widx_f, i32 %bw_s, i32 %bh_s, ptr %wmask_y, ptr %seg_mask, ptr null)
  br label %ii_do_blend
ii_do_blend:
  %ii_wm_y  = select i1 %ii_has_wm, ptr %wmask_y, ptr null
  %ii_wm_uv = select i1 %ii_has_wm, ptr %seg_mask, ptr null
  %p_s16_ii = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16_ii   = load i32, ptr %p_s16_ii, align 4
  %ii_ibp0  = lshr i32 %s16_ii, 16
  %ii_ibp   = and i32 %ii_ibp0, 1
  call void @avm_v15_iiblend_8bit(ptr %sy_dst, i32 %sy_str, ptr %cy, i32 %ys, i32 %bx, i32 %by, i32 %bw_s, i32 %bh_s, i32 0, i32 %ty0_ii, i32 %fw, i32 %fh, i32 %n_tr_ii, i32 %n_bl_ii, i32 %ii_mode_f, i32 %ii_ibp, ptr %ii_wm_y)
  %do_ii_uv = and i1 %has_chroma, %not_sub8x8_uv
  br i1 %do_ii_uv, label %ii_do_uv, label %small_txb_go
ii_do_uv:
  call void @avm_v15_iiblend_8bit(ptr %su_dst, i32 %suv_str, ptr %cu, i32 %uvs, i32 %cbx, i32 %cby, i32 %cbw, i32 %cbh, i32 0, i32 %ty0_iic, i32 %uv_w, i32 %uv_h, i32 %n_tr_ii, i32 %n_bl_ii, i32 %ii_mode_f, i32 %ii_ibp, ptr %ii_wm_uv)
  call void @avm_v15_iiblend_8bit(ptr %sv_dst, i32 %suv_str, ptr %cv, i32 %uvs, i32 %cbx, i32 %cby, i32 %cbw, i32 %cbh, i32 0, i32 %ty0_iic, i32 %uv_w, i32 %uv_h, i32 %n_tr_ii, i32 %n_bl_ii, i32 %ii_mode_f, i32 %ii_ibp, ptr %ii_wm_uv)
  br label %small_txb_go

small_comp_avg:
  %cp_r1_64s = zext i32 %cp_ref1_f to i64
  %p_sl1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %cp_r1_64s
  %sl1   = load i32, ptr %p_sl1, align 4
  %sl1_64 = zext i32 %sl1 to i64
  %p_r1y = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %sl1_64
  %p_r1u = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %sl1_64
  %p_r1v = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %sl1_64
  %r1_y  = load ptr, ptr %p_r1y, align 8
  %r1_u  = load ptr, ptr %p_r1u, align 8
  %r1_v  = load ptr, ptr %p_r1v, align 8
  %use_rmv_mc0 = icmp ne i32 %blk_rmv_f, 0
  %use_rmv_mc  = and i1 %use_rmv_mc0, %blk_ct0
  %use_ro_mc   = or i1 %blk_opfl, %use_rmv_mc
  br i1 %use_ro_mc, label %small_comp_rmv, label %small_comp_std
small_comp_rmv:
  %p_mig_rm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %p_mic_rm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mig_rm    = load ptr, ptr %p_mig_rm, align 8
  %mic_rm    = load i32, ptr %p_mic_rm, align 4
  %fhp7_rm   = add i32 %fh, 7
  %fmir0_rm  = lshr i32 %fhp7_rm, 3
  %fmir_rm   = shl i32 %fmir0_rm, 1
  %mic_rm64  = zext i32 %mic_rm to i64
  %fmir_rm64 = zext i32 %fmir_rm to i64
  %mi_tot_rm = mul i64 %mic_rm64, %fmir_rm64
  %rmv_off_d = mul i64 %mi_tot_rm, 14
  %rmv_mig_d = getelementptr inbounds i8, ptr %mig_rm, i64 %rmv_off_d
  %p_rmv_er  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  %rmv_er    = load ptr, ptr %p_rmv_er, align 8
  %use_rer   = icmp ne ptr %rmv_er, null
  %rmv_grd_d = select i1 %use_rer, ptr %rmv_er, ptr %rmv_mig_d
  %p_iw8_rm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %iw8_rm0   = load i32, ptr %p_iw8_rm, align 4
  %iw8_rm1   = lshr i32 %mic_rm, 1
  %iw8_ok    = icmp sgt i32 %iw8_rm0, 0
  %iw8_rm    = select i1 %iw8_ok, i32 %iw8_rm0, i32 %iw8_rm1
  %p_s18_rm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_rm    = load i32, ptr %p_s18_rm, align 4
  %imb_rm0   = icmp slt i32 %s18_rm, 0
  %imb_rm1   = select i1 %imb_rm0, i32 256, i32 0
  %cwp_bacp_rm = or i32 %cwp_wt_f, %imb_rm1
  br i1 %blk_opfl, label %small_comp_opfl, label %small_comp_rmv_only
small_comp_opfl:
  %p_rd0_op  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %rf64_cl
  %p_rd1_op  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %cp_r1_64s
  %rd0_op    = load i32, ptr %p_rd0_op, align 4
  %rd1_op    = load i32, ptr %p_rd1_op, align 4
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %r1_y, i32 %ys, i32 %fw, i32 %fh, ptr %ref_u, ptr %r1_u, ptr %ref_v, ptr %r1_v, i32 %uvs, ptr %sy_dst, i32 %sy_str, ptr %su_dst, ptr %sv_dst, i32 %suv_str, i32 %bx, i32 %by, i32 %bw_s, i32 %bh_s, i32 %mv_r, i32 %mv_c, i32 %mv1_r, i32 %mv1_c, i32 %blk_rmv_f, i32 %rd0_op, i32 %rd1_op, ptr %rmv_grd_d, i32 %iw8_rm, i32 %ifilt, i32 %cwp_bacp_rm)
  br label %small_txb_go
small_comp_rmv_only:
  %rmv_is_imp0 = icmp eq i32 %blk_rmv_f, 2
  %rmv_is_imp  = zext i1 %rmv_is_imp0 to i32
  call void @avm_v15_refine_mv_pred_8bit(ptr %ref_y, ptr %r1_y, i32 %ys, i32 %fw, i32 %fh, ptr %ref_u, ptr %r1_u, ptr %ref_v, ptr %r1_v, i32 %uvs, ptr %sy_dst, i32 %sy_str, ptr %su_dst, ptr %sv_dst, i32 %suv_str, i32 %bx, i32 %by, i32 %bw_s, i32 %bh_s, i32 %mv_r, i32 %mv_c, i32 %mv1_r, i32 %mv1_c, i32 %rmv_is_imp, ptr %rmv_grd_d, i32 %iw8_rm, i32 %ifilt, i32 %cwp_bacp_rm)
  br label %small_txb_go
small_comp_std:
  %mv1_r16 = shl i32 %mv1_r, 1
  %mv1_c16 = shl i32 %mv1_c, 1
  %cp_gm_b = and i32 %cp_fl_fin, 64
  %cp_is_gm = icmp ne i32 %cp_gm_b, 0
  %p_cwok0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %rf64_cl
  %p_cwok1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %cp_r1_64s
  %cwok0_v = load i32, ptr %p_cwok0, align 4
  %cwok1_v = load i32, ptr %p_cwok1, align 4
  %cw0_nz  = icmp ne i32 %cwok0_v, 0
  %cw1_nz  = icmp ne i32 %cwok1_v, 0
  %cp_gmb  = and i1 %cp_is_gm, %min_gt1s
  %cp_gmw0 = and i1 %cp_gmb, %cw0_nz
  %cp_gmw1 = and i1 %cp_gmb, %cw1_nz
  %cp_wcw0 = and i1 %is_mm_wc, %wd_sh_ok
  %cp_wcw1 = and i1 %is_mm_wc, %wc1_ok
  %cp_uw0  = or i1 %cp_gmw0, %cp_wcw0
  %cp_uw1  = or i1 %cp_gmw1, %cp_wcw1
  %cp_m0   = select i1 %is_mm_wc, ptr %wd_wmat, ptr null
  %cp_a0   = select i1 %is_mm_wc, ptr %wd_alpha, ptr null
  %wd_aff_c = load i32, ptr %wd_aff, align 4
  %cp_m1   = select i1 %is_mm_wc, ptr %wc1_wmat, ptr null
  %cp_a1   = select i1 %is_mm_wc, ptr %wc1_alpha, ptr null
  %wc1_aff_c = load i32, ptr %wc1_aff, align 4
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_p0, i32 %bw_s, i32 %bh_s, i32 %bx,  i32 %by,  i32 %mv_r16,  i32 %mv_c16,  i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_y,  i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_p1, i32 %bw_s, i32 %bh_s, i32 %bx,  i32 %by,  i32 %mv1_r16, i32 %mv1_c16, i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  br i1 %blk_ct2, label %small_comp_wedge, label %small_comp_chk_seg

small_comp_chk_seg:
  br i1 %blk_ct1, label %small_comp_seg, label %small_comp_wtd

small_comp_wedge:
  %ws_b   = icmp ne i32 %blk_ms_f, 0
  %wdg_p0 = select i1 %ws_b, ptr %cp_p1, ptr %cp_p0
  %wdg_p1 = select i1 %ws_b, ptr %cp_p0, ptr %cp_p1
  call void @avm_v15_wedge_gen_masks(i32 %blk_widx, i32 %bw_s, i32 %bh_s, ptr %wmask_y, ptr %seg_mask, ptr %wtmvp)
  call void @avm_v15_write_wedge_tmvp(ptr %ictx, i32 %bx, i32 %by, i32 %bw_s, i32 %bh_s, i32 %blk_ms_f, ptr %wtmvp)
  call void @avm_v15_mask_blend_8bit(ptr %sy_dst, i32 %sy_str, ptr %wdg_p0, ptr %wdg_p1, i32 %bw_s, i32 %bh_s, ptr %wmask_y)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv_r,    i32 %mv_c,    i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_u,  i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv1_r,   i32 %mv1_c,   i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  call void @avm_v15_mask_blend_8bit(ptr %su_dst, i32 %suv_str, ptr %wdg_p0, ptr %wdg_p1, i32 %cbw, i32 %cbh, ptr %seg_mask)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv_r,    i32 %mv_c,    i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_v,  i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv1_r,   i32 %mv1_c,   i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  call void @avm_v15_mask_blend_8bit(ptr %sv_dst, i32 %suv_str, ptr %wdg_p0, ptr %wdg_p1, i32 %cbw, i32 %cbh, ptr %seg_mask)
  br label %small_txb_go

small_comp_seg:
  %ms_b   = icmp ne i32 %blk_ms_f, 0
  %seg_p0 = select i1 %ms_b, ptr %cp_p1, ptr %cp_p0
  %seg_p1 = select i1 %ms_b, ptr %cp_p0, ptr %cp_p1
  call void @avm_v15_w_mask_420_8bit(ptr %sy_dst, i32 %sy_str, ptr %seg_p0, ptr %seg_p1, i32 %bw_s, i32 %bh_s, ptr %seg_mask, i32 %cbw, i32 %blk_ms_f)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv_r,    i32 %mv_c,    i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_u,  i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv1_r,   i32 %mv1_c,   i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  call void @avm_v15_mask_blend_8bit(ptr %su_dst, i32 %suv_str, ptr %seg_p0, ptr %seg_p1, i32 %cbw, i32 %cbh, ptr %seg_mask)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv_r,    i32 %mv_c,    i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_v,  i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv1_r,   i32 %mv1_c,   i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  call void @avm_v15_mask_blend_8bit(ptr %sv_dst, i32 %suv_str, ptr %seg_p0, ptr %seg_p1, i32 %cbw, i32 %cbh, ptr %seg_mask)
  br label %small_txb_go

small_comp_wtd:
  %p_s18_bc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_bc   = load i32, ptr %p_s18_bc, align 4
  %imb_on   = icmp slt i32 %s18_bc, 0
  %wt_eq8   = icmp eq i32 %cwp_wt_f, 8
  %not_gmbc = xor i1 %cp_is_gm, true
  %not_wcbc = icmp ne i32 %mm_f, 2
  %tb0      = and i1 %imb_on, %wt_eq8
  %tb1      = and i1 %not_gmbc, %not_wcbc
  %try_bacp = and i1 %tb0, %tb1
  %fwp7_bc  = add i32 %fw, 7
  %fhp7_bc  = add i32 %fh, 7
  %iw_y_bc  = and i32 %fwp7_bc, -8
  %ih_y_bc  = and i32 %fhp7_bc, -8
  br i1 %try_bacp, label %wtd_chk_bacp_y, label %wtd_y_std
wtd_chk_bacp_y:
  %bacp_y = call i1 @avm_bacp_get_mask(ptr %wmask_y, i32 %bw_s, i32 %bh_s, i32 %bx, i32 %by, i32 %mv_c, i32 %mv_r, i32 %mv1_c, i32 %mv1_r, i32 3, i32 %iw_y_bc, i32 %ih_y_bc)
  br i1 %bacp_y, label %wtd_y_bacp, label %wtd_y_std
wtd_y_bacp:
  call void @avm_v15_mask_blend_8bit(ptr %sy_dst, i32 %sy_str, ptr %cp_p0, ptr %cp_p1, i32 %bw_s, i32 %bh_s, ptr %wmask_y)
  br label %wtd_uv_prep
wtd_y_std:
  call void @avm_v15_wtd_avg_prep_8bit(ptr %sy_dst, i32 %sy_str, ptr %cp_p0, ptr %cp_p1, i32 %bw_s, i32 %bh_s, i32 %cwp_wt_f)
  br label %wtd_uv_prep
wtd_uv_prep:
  br i1 %do_sub8x8_uv, label %wtd_uv_s8, label %wtd_uv_chk_sr
wtd_uv_s8:
  call void @avm_v15_sub8x8_mc_uv_8bit(ptr %ictx, ptr %su_dst, ptr %sv_dst, i32 %suv_str, i32 %uvs, i32 %uv_w, i32 %uv_h, i32 %cbs_si_mc, i32 %cbs_si_mr, i32 %cbs_cw4, i32 %cbs_ch4)
  br label %small_txb_go
wtd_uv_chk_sr:
  %is_min_eq1 = icmp eq i32 %min_mi_s, 1
  br i1 %is_min_eq1, label %wtd_uv_sr, label %wtd_uv_chk_bacp
wtd_uv_sr:
  call void @avm_v15_mc_8bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %su_dst, i32 %suv_str, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 %ifilt)
  call void @avm_v15_mc_8bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %sv_dst, i32 %suv_str, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_r, i32 %mv_c, i32 %ifilt)
  br label %small_txb_go
wtd_uv_chk_bacp:
  br i1 %try_bacp, label %wtd_chk_bacp_uv, label %wtd_uv_std
wtd_chk_bacp_uv:
  %iw_uv_bc = lshr i32 %iw_y_bc, 1
  %ih_uv_bc = lshr i32 %ih_y_bc, 1
  %bacp_uv = call i1 @avm_bacp_get_mask(ptr %seg_mask, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_c, i32 %mv_r, i32 %mv1_c, i32 %mv1_r, i32 4, i32 %iw_uv_bc, i32 %ih_uv_bc)
  br i1 %bacp_uv, label %wtd_uv_bacp, label %wtd_uv_std
wtd_uv_bacp:
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv_r,    i32 %mv_c,    i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_u,  i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv1_r,   i32 %mv1_c,   i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  call void @avm_v15_mask_blend_8bit(ptr %su_dst, i32 %suv_str, ptr %cp_p0, ptr %cp_p1, i32 %cbw, i32 %cbh, ptr %seg_mask)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv_r,    i32 %mv_c,    i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_v,  i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv1_r,   i32 %mv1_c,   i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  call void @avm_v15_mask_blend_8bit(ptr %sv_dst, i32 %suv_str, ptr %cp_p0, ptr %cp_p1, i32 %cbw, i32 %cbh, ptr %seg_mask)
  br label %small_txb_go
wtd_uv_std:
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv_r,    i32 %mv_c,    i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_u,  i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv1_r,   i32 %mv1_c,   i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  call void @avm_v15_wtd_avg_prep_8bit(ptr %su_dst, i32 %suv_str, ptr %cp_p0, ptr %cp_p1, i32 %cbw, i32 %cbh, i32 %cwp_wt_f)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_f_fin, i1 %cp_uw0, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv_r,    i32 %mv_c,    i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m0, ptr %cp_a0, i32 %wd_aff_c)
  call void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %cp_ref1_f, i1 %cp_uw1, ptr %r1_v,  i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1, i32 %cbw,  i32 %cbh,  i32 %cbx, i32 %cby, i32 %mv1_r,   i32 %mv1_c,   i32 %ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, ptr %cp_m1, ptr %cp_a1, i32 %wc1_aff_c)
  call void @avm_v15_wtd_avg_prep_8bit(ptr %sv_dst, i32 %suv_str, ptr %cp_p0, ptr %cp_p1, i32 %cbw, i32 %cbh, i32 %cwp_wt_f)
  br label %small_txb_go

small_txb_go:
  br i1 %cbs_si_gt0, label %small_uv_fill, label %small_txb_call
small_uv_fill:
  call void @avm_mi_fill_uv_rect(ptr %ictx, i32 %cbs_si_mr, i32 %cbs_si_mc, i32 %cbs_cw4, i32 %cbs_ch4, i32 %spu_cap_f)
  br label %small_txb_call
small_txb_call:
  call void @avm_inter_decode_txb_yuv(
      ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_u, i32 %bw_sh, i32 %bh_sh,
      i32 %skip_tx_f, i32 %tx_part, i32 %tx_v_sh, i32 %tx_h_sh,
      i1 %has_chroma, i1 %cbs_si_gt0, i32 %cr_c, i32 %cc_c, i32 %c_bwsh, i32 %c_bhsh,
      ptr %sy_dst, ptr %su_dst, ptr %sv_dst, i32 %sy_str, i32 %suv_str,
      i1 %sy_inb, i1 %suv_inb, ptr %blk_y, ptr %blk_u, ptr %blk_v, i32 1)
  ret void
}

; Recursive partition traversal for KEY frame that also populates mi_grid for deblocking
define internal void @avm_v15_decode_partition_key_grid(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %oob_r = icmp sge i32 %mi_row, %mir
  %oob_c = icmp sge i32 %mi_col, %mic
  %oob = or i1 %oob_r, %oob_c
  br i1 %oob, label %exit, label %in_b

in_b:
  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %is_leaf = icmp eq i32 %bsl, 0
  br i1 %is_leaf, label %leaf, label %chk_split

chk_split:
  %split = call i32 @avm_v15_read_split_flag(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl)
  %do_sp = icmp eq i32 %split, 1
  br i1 %do_sp, label %recurse, label %leaf

recurse:
  %sbsl = sub i32 %bsl, 1
  %step = shl i32 1, %sbsl
  %r1 = add i32 %mi_row, %step
  %c1 = add i32 %mi_col, %step
  call void @avm_v15_decode_partition_key_grid(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %sbsl)
  call void @avm_v15_decode_partition_key_grid(ptr %ictx, ptr %m, i32 %mi_row, i32 %c1, i32 %sbsl)
  call void @avm_v15_decode_partition_key_grid(ptr %ictx, ptr %m, i32 %r1, i32 %mi_col, i32 %sbsl)
  call void @avm_v15_decode_partition_key_grid(ptr %ictx, ptr %m, i32 %r1, i32 %c1, i32 %sbsl)
  ret void

leaf:
  %rect_pk = phi i32 [ 0, %in_b ], [ %split, %chk_split ]
  %is_rwk = icmp eq i32 %rect_pk, 2
  %is_rtk = icmp eq i32 %rect_pk, 3
  %rect_ck0 = select i1 %is_rwk, i32 1, i32 0
  %rect_ck  = select i1 %is_rtk, i32 2, i32 %rect_ck0
  %bsl_pkm1 = sub i32 %bsl, 1
  %bw_spk = select i1 %is_rtk, i32 %bsl_pkm1, i32 %bsl
  %bh_spk = select i1 %is_rwk, i32 %bsl_pkm1, i32 %bsl
  %bw_nk = shl i32 1, %bw_spk
  %bh_nk = shl i32 1, %bh_spk
  call void @avm_v15_set_part_ctx_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_nk, i32 %bh_nk)
  %rck_sh = shl i32 %rect_ck, 8
  %bsl_pkk = or i32 %bsl, %rck_sh
  call void @avm_v15_decode_intra_or_ibc(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_pkk, i32 0)
  ret void

exit:
  ret void
}

; Recursive partition traversal for INTER frame using core ctx's partition CDFs + above/left seg_ctx
define void @avm_v15_decode_partition_inter(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %oob_r = icmp sge i32 %mi_row, %mir
  %oob_c = icmp sge i32 %mi_col, %mic
  %oob = or i1 %oob_r, %oob_c
  br i1 %oob, label %exit, label %in_b

in_b:
  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %is_leaf = icmp eq i32 %bsl, 0
  br i1 %is_leaf, label %leaf, label %chk_split

chk_split:
  %split = call i32 @avm_v15_read_split_flag(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl)
  %do_sp = icmp eq i32 %split, 1
  br i1 %do_sp, label %recurse, label %leaf

recurse:
  %sbsl = sub i32 %bsl, 1
  %step = shl i32 1, %sbsl
  %r1 = add i32 %mi_row, %step
  %c1 = add i32 %mi_col, %step
  call void @avm_v15_decode_partition_inter(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %sbsl)
  call void @avm_v15_decode_partition_inter(ptr %ictx, ptr %m, i32 %mi_row, i32 %c1, i32 %sbsl)
  call void @avm_v15_decode_partition_inter(ptr %ictx, ptr %m, i32 %r1, i32 %mi_col, i32 %sbsl)
  call void @avm_v15_decode_partition_inter(ptr %ictx, ptr %m, i32 %r1, i32 %c1, i32 %sbsl)
  ret void

leaf:
  %rect_pi = phi i32 [ 0, %in_b ], [ %split, %chk_split ]
  %is_rwi = icmp eq i32 %rect_pi, 2
  %is_rti = icmp eq i32 %rect_pi, 3
  %rect_ci0 = select i1 %is_rwi, i32 1, i32 0
  %rect_ci  = select i1 %is_rti, i32 2, i32 %rect_ci0
  %bsl_pim1 = sub i32 %bsl, 1
  %bw_spi = select i1 %is_rti, i32 %bsl_pim1, i32 %bsl
  %bh_spi = select i1 %is_rwi, i32 %bsl_pim1, i32 %bsl
  %bw_ni = shl i32 1, %bw_spi
  %bh_ni = shl i32 1, %bh_spi
  call void @avm_v15_set_part_ctx_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_ni, i32 %bh_ni)
  %rci_sh = shl i32 %rect_ci, 8
  %bsl_pki = or i32 %bsl, %rci_sh
  call void @avm_v15_decode_block_inter(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_pki)
  ret void

exit:
  ret void
}

define internal i32 @avm_v15_read_ext_sdp(ptr %ictx, ptr %core, ptr %m, i32 %bw_l, i32 %bh_l, i32 %is_inter_bt, i32 %sdp_pm, i32 %saved_cbs, i32 %upd) {
entry:
  %ibt_ok = icmp ne i32 %is_inter_bt, 0
  %cbs_ok = icmp ne i32 %saved_cbs, -1
  %p_s18  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_v  = load i32, ptr %p_s18, align 4
  %es_bit = and i32 %s18_v, 524288
  %es_ok  = icmp ne i32 %es_bit, 0
  %pm_ok  = icmp eq i32 %sdp_pm, 0
  %p_d102 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 102
  %d102_v = load i32, ptr %p_d102, align 4
  %b24_v  = and i32 %d102_v, 16777216
  %b24_ok = icmp eq i32 %b24_v, 0
  %bw_ge1 = icmp sge i32 %bw_l, 1
  %bh_ge1 = icmp sge i32 %bh_l, 1
  %bw_le4 = icmp sle i32 %bw_l, 4
  %bh_le4 = icmp sle i32 %bh_l, 4
  %p_sb   = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %sb_v   = load i32, ptr %p_sb, align 4
  %is_64  = icmp eq i32 %sb_v, 15
  %sb_bsl = select i1 %is_64, i32 4, i32 5
  %rw_eq  = icmp eq i32 %bw_l, %sb_bsl
  %rh_eq  = icmp eq i32 %bh_l, %sb_bsl
  %is_rt  = and i1 %rw_eq, %rh_eq
  %not_rt = xor i1 %is_rt, true
  %g0 = and i1 %ibt_ok, %es_ok
  %g1 = and i1 %pm_ok, %b24_ok
  %g2 = and i1 %bw_ge1, %bh_ge1
  %g3 = and i1 %bw_le4, %bh_le4
  %g01 = and i1 %g0, %g1
  %g23 = and i1 %g2, %g3
  %g0123 = and i1 %g01, %g23
  %g_cb  = and i1 %g0123, %cbs_ok
  %go = and i1 %g_cb, %not_rt
  br i1 %go, label %do_read, label %ret0

do_read:
  %sz = add i32 %bw_l, %bh_l
  %s4 = sub i32 %sz, 4
  %c_lo = call i32 @llvm.smax.i32(i32 %s4, i32 0)
  %c0   = call i32 @llvm.smin.i32(i32 %c_lo, i32 3)
  %is_sz4 = icmp eq i32 %sz, 4
  %add4 = zext i1 %is_sz4 to i32
  %ctx = add i32 %c0, %add4
  %off = mul i32 %ctx, 6
  %off64 = zext i32 %off to i64
  %pcdf = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 115, i64 %off64
  %sym = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %pcdf, i32 2, i32 %upd)
  %is_intra = icmp eq i32 %sym, 0
  %res = zext i1 %is_intra to i32
  ret i32 %res

ret0:
  ret i32 0
}

; Exact AVM v15.0.0 Binary-Tree Partition Decoder for INTER frames (64x64..4x4, dav2d bit-exact!)
define void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m,
                                               i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %bh_l,
                                               i32 %is_inter_bt) {
entry:
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %oob_r = icmp sge i32 %mi_row, %mir
  %oob_c = icmp sge i32 %mi_col, %mic
  %oob_bw0 = icmp slt i32 %bw_l, 0
  %oob_bw1 = icmp sgt i32 %bw_l, 6
  %oob_bh0 = icmp slt i32 %bh_l, 0
  %oob_bh1 = icmp sgt i32 %bh_l, 6
  %oob0 = or i1 %oob_r, %oob_c
  %oob1 = or i1 %oob_bw0, %oob_bw1
  %oob2 = or i1 %oob_bh0, %oob_bh1
  %oob3 = or i1 %oob0, %oob1
  %oob = or i1 %oob3, %oob2
  br i1 %oob, label %exit, label %in_b

exit:
  ret void

in_b:
  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %p_cbs = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 89
  %saved_cbs = load i32, ptr %p_cbs, align 4
  %p_pm_sdp = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 101
  %sdp_pm = load i32, ptr %p_pm_sdp, align 4
  %pm_is0 = icmp eq i32 %sdp_pm, 0
  %bt_is0 = icmp eq i32 %is_inter_bt, 0
  %is_w4_s = icmp eq i32 %bw_l, 4
  %is_h4_s = icmp eq i32 %bh_l, 4
  %is_64_s = and i1 %is_w4_s, %is_h4_s
  %p_s11_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 11
  %s11_v = load i32, ptr %p_s11_s, align 4
  %has_sdp_s = icmp ne i32 %s11_v, 0
  %sdp_g0 = and i1 %pm_is0, %bt_is0
  %sdp_g1 = and i1 %is_64_s, %has_sdp_s
  %do_sdp_64 = and i1 %sdp_g0, %sdp_g1
  br i1 %do_sdp_64, label %run_sdp_64, label %bt_normal

run_sdp_64:
  %p_dir_s = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 102
  %outer_dir_s = load i32, ptr %p_dir_s, align 4
  store i32 1, ptr %p_pm_sdp, align 4
  store i32 -1, ptr %p_cbs, align 4
  store i32 0, ptr %p_dir_s, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 4, i32 4, i32 0)
  %y_dir_64 = load i32, ptr %p_dir_s, align 4
  call void @avm_v15_clear_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 16, i32 16)
  %p_sbmsk_s = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %sbmsk_sv  = load i32, ptr %p_sbmsk_s, align 4
  %is_root64 = icmp eq i32 %sbmsk_sv, 15
  br i1 %is_root64, label %run_sdp_64_lr, label %run_sdp_64_uv

run_sdp_64_lr:
  %p_r0_sdp = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  %r0_sdp   = load i32, ptr %p_r0_sdp, align 4
  call void @avm_dec_sb_restoration(ptr %ictx, ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %r0_sdp, i32 %mir, i32 %mic, i32 2)
  br label %run_sdp_64_uv

run_sdp_64_uv:
  store i32 2, ptr %p_pm_sdp, align 4
  store i32 0, ptr %p_cbs, align 4
  store i32 %y_dir_64, ptr %p_dir_s, align 4
  %p_cpduv_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 103, i64 0
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %p_cpduv_b, ptr %m, i32 %mi_row, i32 %mi_col, i32 4, i32 4, i32 0)
  %p_cfl_dis = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 100
  store i32 0, ptr %p_cfl_dis, align 4
  store i32 0, ptr %p_pm_sdp, align 4
  store i32 %saved_cbs, ptr %p_cbs, align 4
  store i32 %outer_dir_s, ptr %p_dir_s, align 4
  ret void

bt_normal:
  %p_dir_bt = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 102
  %saved_dir_bt = load i32, ptr %p_dir_bt, align 4
  %saved_dir_b24 = and i32 %saved_dir_bt, 16777216
  %bw_mi = shl i32 1, %bw_l
  %bh_mi = shl i32 1, %bh_l
  %hw_mi = lshr i32 %bw_mi, 1
  %hh_mi = lshr i32 %bh_mi, 1
  %cbs_is_eq = icmp eq i32 %saved_cbs, 0
  %cbs_is_inv = icmp eq i32 %saved_cbs, -1
  %sc_c0 = shl i32 %mi_col, 1
  %sc_r0 = shl i32 %mi_row, 11
  %sc_w0 = shl i32 %bw_l, 21
  %sc_h0 = shl i32 %bh_l, 25
  %sc_p0 = or i32 1, %sc_c0
  %sc_p1 = or i32 %sc_p0, %sc_r0
  %sc_p2 = or i32 %sc_p1, %sc_w0
  %self_cbs = or i32 %sc_p2, %sc_h0
  %my_cbs = select i1 %cbs_is_eq, i32 %self_cbs, i32 %saved_cbs
  %is_uv_sdp = icmp eq i32 %sdp_pm, 2
  %f164_w4 = icmp eq i32 %bw_l, 4
  %f164_h4 = icmp eq i32 %bh_l, 4
  %f164_64 = and i1 %f164_w4, %f164_h4
  %f164_uv = and i1 %is_uv_sdp, %f164_64
  %f164_d8 = and i32 %saved_dir_bt, 255
  %f164_none = icmp eq i32 %f164_d8, 255
  %f164_skip = and i1 %f164_uv, %f164_none
  br i1 %f164_skip, label %do_leaf, label %f164_chk_split

f164_chk_split:
  %f164_m3   = and i32 %saved_dir_bt, 196611
  %f164_is_v = icmp eq i32 %f164_m3, 65538
  %f164_is_h = icmp eq i32 %f164_m3, 131073
  %f164_inf0 = or i1 %f164_is_v, %f164_is_h
  %f164_inf  = and i1 %f164_uv, %f164_inf0
  br i1 %f164_inf, label %f164_infer_split, label %bt_normal_go

f164_infer_split:
  %f164_bp0   = lshr i32 %saved_dir_bt, 8
  %f164_bp    = and i32 %f164_bp0, 255
  %f164_is_b0 = icmp eq i32 %f164_bp, 6
  %f164_is_b1 = icmp eq i32 %f164_bp, 8
  %f164_is_b  = or i1 %f164_is_b0, %f164_is_b1
  switch i32 %f164_bp, label %bt_normal_go [
    i32 1, label %do_horz_bin
    i32 2, label %do_vert_bin
    i32 3, label %do_h3
    i32 4, label %do_v3
    i32 5, label %do_h4
    i32 6, label %do_h4
    i32 7, label %do_v4
    i32 8, label %do_v4
  ]

bt_normal_go:
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 39
  %upd = load i32, ptr %f39, align 4
  %is_w0 = icmp eq i32 %bw_l, 0
  %is_h0 = icmp eq i32 %bh_l, 0
  %is_4x4 = and i1 %is_w0, %is_h0
  %ab_mx = call i32 @llvm.smax.i32(i32 %bw_l, i32 %bh_l)
  %ab_mn = call i32 @llvm.smin.i32(i32 %bw_l, i32 %bh_l)
  %ab_df = sub i32 %ab_mx, %ab_mn
  %p_asp_0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 14
  %asp_0   = load i32, ptr %p_asp_0, align 4
  %asp_ge3 = icmp sge i32 %asp_0, 3
  %is_18_0 = icmp sge i32 %ab_df, 3
  %is_18   = and i1 %is_18_0, %asp_ge3
  %uv_max1 = icmp sle i32 %ab_mx, 1
  %is_8x8_uv = and i1 %is_uv_sdp, %uv_max1
  %is_mix_i = icmp ne i32 %is_inter_bt, 0
  %sum_bl   = add i32 %bw_l, %bh_l
  %is_48_84 = icmp eq i32 %sum_bl, 1
  %mix_48   = and i1 %is_mix_i, %is_48_84
  %no_sp0 = or i1 %is_4x4, %is_18
  %no_sp1 = or i1 %no_sp0, %is_8x8_uv
  %no_sp  = or i1 %no_sp1, %mix_48
  br i1 %no_sp, label %do_leaf, label %rd_split

rd_split:
  %end_c = add i32 %mi_col, %hw_mi
  %end_r = add i32 %mi_row, %hh_mi
  %have_h = icmp slt i32 %end_c, %mic
  %have_v = icmp slt i32 %end_r, %mir
  %no_v = xor i1 %have_v, true
  %no_h = xor i1 %have_h, true
  %both_in = and i1 %have_h, %have_v
  br i1 %both_in, label %in_bounds_split, label %edge_part_chk

edge_part_chk:
  %ep_eq = icmp eq i32 %bw_l, %bh_l
  br i1 %ep_eq, label %ep_sq, label %ep_chk_jnt
ep_sq:
  br i1 %have_v, label %ep_force_v, label %ep_force_h
ep_chk_jnt:
  %ep_n_uv = xor i1 %is_uv_sdp, true
  %ep_n_inv = xor i1 %cbs_is_inv, true
  %ep_jnt = and i1 %ep_n_uv, %ep_n_inv
  %ep_w_gt = icmp sgt i32 %bw_l, %bh_l
  %ep_w_lt2 = icmp slt i32 %bw_l, 2
  %ep_h_lt1 = icmp slt i32 %bh_l, 1
  %ep_wh_0 = or i1 %ep_w_lt2, %ep_h_lt1
  %ep_wh_1 = and i1 %ep_wh_0, %no_h
  %ep_w_lt1 = icmp slt i32 %bw_l, 1
  %ep_h_lt2 = icmp slt i32 %bh_l, 2
  %ep_hw_0 = or i1 %ep_w_lt1, %ep_h_lt2
  %ep_hw_1 = and i1 %ep_hw_0, %no_v
  %ep_s8_0 = select i1 %ep_w_gt, i1 %ep_wh_1, i1 %ep_hw_1
  %ep_s8   = and i1 %ep_jnt, %ep_s8_0
  br i1 %ep_s8, label %do_leaf, label %ep_chk_rect
ep_chk_rect:
  %qw_ed = lshr i32 %hw_mi, 1
  %qh_ed = lshr i32 %hh_mi, 1
  %c_qtr = add i32 %mi_col, %qw_ed
  %r_qtr = add i32 %mi_row, %qh_ed
  %no_qw = icmp sge i32 %c_qtr, %mic
  %no_qh = icmp sge i32 %r_qtr, %mir
  br i1 %ep_w_gt, label %ep_w_gt_h, label %ep_h_gt_w
ep_w_gt_h:
  %ep_fv = or i1 %no_h, %no_qh
  br i1 %ep_fv, label %ep_force_v, label %in_bounds_split
ep_h_gt_w:
  %ep_fh = or i1 %no_v, %no_qw
  br i1 %ep_fh, label %ep_force_h, label %in_bounds_split
ep_force_h:
  br label %chk_ext_part
ep_force_v:
  br label %chk_ext_part

in_bounds_split:

  %sha0 = sub i32 %bw_l, 1
  %sha_n = icmp slt i32 %sha0, 0
  %sha = select i1 %sha_n, i32 0, i32 %sha0
  %shl0 = sub i32 %bh_l, 1
  %shl_n = icmp slt i32 %shl0, 0
  %shl = select i1 %shl_n, i32 0, i32 %shl0
  %mc64 = sext i32 %mi_col to i64
  %pa_y = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 28, i64 %mc64
  %pa_u = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 96, i64 %mc64
  %pa = select i1 %is_uv_sdp, ptr %pa_u, ptr %pa_y
  %av8 = load i8, ptr %pa, align 1
  %av = zext i8 %av8 to i32
  %ab = lshr i32 %av, %sha
  %a1 = and i32 %ab, 1
  %lr = and i32 %mi_row, 63
  %lr64 = sext i32 %lr to i64
  %pl_y = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 29, i64 %lr64
  %pl_u = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 97, i64 %lr64
  %pl = select i1 %is_uv_sdp, ptr %pl_u, ptr %pl_y
  %lv8 = load i8, ptr %pl, align 1
  %lv = zext i8 %lv8 to i32
  %lb = lshr i32 %lv, %shl
  %l1 = and i32 %lb, 1
  %l2 = shl i32 %l1, 1
  %ctx1 = or i32 %l2, %a1

  %tidx0 = mul i32 %bw_l, 7
  %tidx  = add i32 %tidx0, %bh_l
  %tidx64 = zext i32 %tidx to i64

  %asp_req_sp = icmp sgt i32 %ab_df, %asp_0
  %can_rd_sp  = xor i1 %asp_req_sp, true
  %do_msac_sp = and i1 %both_in, %can_rd_sp
  br i1 %do_msac_sp, label %msac_split, label %forced_split

msac_split:
  %psg = getelementptr inbounds [49 x i8], ptr @avm_inter_bt_split_grp, i64 0, i64 %tidx64
  %sg8 = load i8, ptr %psg, align 1
  %sg  = zext i8 %sg8 to i32
  %sbase = shl i32 %sg, 2
  %sctx0 = add i32 %sbase, %ctx1
  %sctx_pl = select i1 %is_uv_sdp, i32 64, i32 0
  %sctx = add i32 %sctx0, %sctx_pl
  %soff  = mul i32 %sctx, 6
  %soff64 = sext i32 %soff to i64
  %scdf = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 0, i64 %soff64
  %is_sp = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %scdf, i32 2, i32 %upd)
  %sp_b = icmp ne i32 %is_sp, 0
  br i1 %sp_b, label %rd_dir, label %do_leaf

forced_split:
  br label %rd_dir

rd_dir:
  %max_bl = call i32 @llvm.smax.i32(i32 %bw_l, i32 %bh_l)
  %is_sq_bl = icmp eq i32 %bw_l, %bh_l
  %is_big_sb = icmp sge i32 %max_bl, 5
  br i1 %is_big_sb, label %big_sb_split, label %rd_dir_64

big_sb_split:
  br i1 %is_sq_bl, label %big_sq_chk, label %big_rect_split

big_rect_split:
  %big_w_gt = icmp sgt i32 %bw_l, %bh_l
  br i1 %big_w_gt, label %do_vert_bin, label %do_horz_bin

big_sq_chk:
  br i1 %both_in, label %big_sq_msac, label %rd_dir_64

big_sq_msac:
  %is_256 = icmp eq i32 %bw_l, 6
  %sq_base = select i1 %is_256, i32 4, i32 0
  %sq_ctx = add i32 %ctx1, %sq_base
  %sq_off = mul i32 %sq_ctx, 6
  %sq_off64 = sext i32 %sq_off to i64
  %sq_cdf = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 1, i64 %sq_off64
  %is_sq = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %sq_cdf, i32 2, i32 %upd)
  %sq_nz = icmp ne i32 %is_sq, 0
  br i1 %sq_nz, label %do_quad, label %rd_dir_64

do_quad:
  store i32 0, ptr %p_dir_bt, align 4
  %bw_sub_q = sub i32 %bw_l, 1
  %bh_sub_q = sub i32 %bh_l, 1
  %r_next_q = add i32 %mi_row, %hh_mi
  %c_next_q = add i32 %mi_col, %hw_mi
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_sub_q, i32 %bh_sub_q, i32 %is_inter_bt)
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %c_next_q, i32 %bw_sub_q, i32 %bh_sub_q, i32 %is_inter_bt)
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %r_next_q, i32 %mi_col, i32 %bw_sub_q, i32 %bh_sub_q, i32 %is_inter_bt)
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %r_next_q, i32 %c_next_q, i32 %bw_sub_q, i32 %bh_sub_q, i32 %is_inter_bt)
  %q_ch_d = load i32, ptr %p_dir_bt, align 4
  %q_ch8  = and i32 %q_ch_d, 255
  %q_ch16 = shl i32 %q_ch8, 16
  %q_p0   = or i32 %saved_dir_bt, 255
  %q_p1   = or i32 %q_p0, %q_ch16
  store i32 %q_p1, ptr %p_dir_bt, align 4
  ret void

rd_dir_64:
  %d_hw = sub i32 %bh_l, %bw_l
  %asp_lim_d = select i1 %asp_ge3, i32 3, i32 2
  %tall8 = icmp sge i32 %d_hw, %asp_lim_d
  %bw_is1  = icmp eq i32 %bw_l, 1
  %uv_w1   = and i1 %is_uv_sdp, %bw_is1
  %only_h1 = or i1 %is_w0, %tall8
  %only_h  = or i1 %only_h1, %uv_w1
  br i1 %only_h, label %do_horz, label %chk_only_v

chk_only_v:
  %d_wh = sub i32 %bw_l, %bh_l
  %wide8 = icmp sge i32 %d_wh, %asp_lim_d
  %bh_is1  = icmp eq i32 %bh_l, 1
  %uv_h1   = and i1 %is_uv_sdp, %bh_is1
  %only_v1 = or i1 %is_h0, %wide8
  %only_v  = or i1 %only_v1, %uv_h1
  br i1 %only_v, label %do_vert, label %msac_dir

msac_dir:
  %pdg = getelementptr inbounds [49 x i8], ptr @avm_inter_bt_dir_grp, i64 0, i64 %tidx64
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
  br label %chk_ext_part

do_vert:
  br label %chk_ext_part

chk_ext_part:
  %dir_b = phi i1 [ false, %do_horz ], [ true, %do_vert ], [ false, %ep_force_h ], [ true, %ep_force_v ]
  %is_ep_f = phi i1 [ false, %do_horz ], [ false, %do_vert ], [ true, %ep_force_h ], [ true, %ep_force_v ]
  %dir_val = select i1 %dir_b, i32 2, i32 1
  %is_sdp_64_b  = and i1 %is_64_s, %bt_is0
  %is_sdp_u64   = and i1 %is_sdp_64_b, %is_uv_sdp
  br i1 %is_sdp_u64, label %st_sdp_cfl, label %after_sdp_dir
st_sdp_cfl:
  %yd64_d    = and i32 %saved_dir_bt, 3
  %cfl_d_b   = icmp ne i32 %dir_val, %yd64_d
  %cfl_d_i   = zext i1 %cfl_d_b to i32
  %p_sd100_u = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 100
  store i32 %cfl_d_i, ptr %p_sd100_u, align 4
  br label %after_sdp_dir
after_sdp_dir:
  %is_le4_ext = icmp sle i32 %ab_mx, 4
  %p_ext_p = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 12
  %ext_p = load i32, ptr %p_ext_p, align 4
  %ext_en = icmp ne i32 %ext_p, 0
  %not_ep_f = xor i1 %is_ep_f, true
  %try_ext0 = and i1 %is_le4_ext, %ext_en
  %try_ext = and i1 %try_ext0, %not_ep_f
  br i1 %try_ext, label %eval_ext_cond, label %fallback_bin

fallback_bin:
  %fb_unmix = call i32 @avm_v15_read_ext_sdp(ptr %ictx, ptr %core, ptr %m, i32 %bw_l, i32 %bh_l, i32 %is_inter_bt, i32 %sdp_pm, i32 %saved_cbs, i32 %upd)
  br i1 %dir_b, label %do_vert_bin, label %do_horz_bin

eval_ext_cond:
  %p_u4_p  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 13
  %p_asp_p = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 14
  %u4_p  = load i32, ptr %p_u4_p, align 4
  %asp_p = load i32, ptr %p_asp_p, align 4
  %asp_isn8_b = icmp ne i32 %asp_p, 3
  %asp_isn8 = zext i1 %asp_isn8_b to i32
  %maj_l  = select i1 %dir_b, i32 %bw_l,  i32 %bh_l
  %min_l  = select i1 %dir_b, i32 %bh_l,  i32 %bw_l
  %maj_mi = select i1 %dir_b, i32 %bw_mi, i32 %bh_mi
  %min_mi = select i1 %dir_b, i32 %bh_mi, i32 %bw_mi
  %pos_m  = select i1 %dir_b, i32 %mi_col, i32 %mi_row
  %lim_m  = select i1 %dir_b, i32 %mic,   i32 %mir

  %pm_ne0_e   = icmp ne i32 %sdp_pm, 0
  %cbs_ne0_e  = icmp ne i32 %saved_cbs, 0
  %cbs_ne_lbs = or i1 %pm_ne0_e, %cbs_ne0_e

  %uv_ss_i = zext i1 %is_uv_sdp to i32
  %h3_d0_min = add i32 2, %uv_ss_i
  %h3_d1_min = add i32 1, %uv_ss_i
  %h3_d0 = icmp sge i32 %maj_l, %h3_d0_min
  %h3_d1 = icmp sge i32 %min_l, %h3_d1_min
  %maj8  = shl i32 %maj_mi, 3
  %min4  = shl i32 %min_mi, 2
  %min4a = add i32 %min4, %asp_isn8
  %h3_a  = icmp sge i32 %maj8, %min4a
  %h3_s3a = icmp sge i32 %maj_l, 3
  %h3_s3b = icmp sge i32 %min_l, 2
  %h3_ss2 = and i1 %h3_s3a, %h3_s3b
  %q_maj = lshr i32 %maj_mi, 2
  %q3    = mul i32 %q_maj, 3
  %e3_p  = add i32 %pos_m, %q3
  %h3_ib = icmp slt i32 %e3_p, %lim_m
  %ec_bw_eq3 = icmp eq i32 %bw_l, 3
  %ec_bh_eq1 = icmp eq i32 %bh_l, 1
  %ec_is_32x8 = and i1 %ec_bw_eq3, %ec_bh_eq1
  %ec_is_32x8_v = and i1 %dir_b, %ec_is_32x8
  %ec_bw_eq1 = icmp eq i32 %bw_l, 1
  %ec_bh_eq3 = icmp eq i32 %bh_l, 3
  %ec_is_8x32 = and i1 %ec_bw_eq1, %ec_bh_eq3
  %ec_not_dir_b = xor i1 %dir_b, true
  %ec_is_8x32_h = and i1 %ec_not_dir_b, %ec_is_8x32
  %h3_ib0 = select i1 %ec_is_32x8_v, i1 %have_v, i1 %h3_ib
  %h3_ib1 = select i1 %ec_is_8x32_h, i1 %have_h, i1 %h3_ib0
  %h3_b0  = or i1 %cbs_ne_lbs, %h3_ss2
  %h3_b   = or i1 %h3_b0, %h3_ib1
  %h3_0  = and i1 %h3_d0, %h3_d1
  %h3_1  = and i1 %h3_a, %h3_b
  %has_hv3 = and i1 %h3_0, %h3_1

  %u4_en = icmp ne i32 %u4_p, 0
  %h4_d0_min = add i32 3, %uv_ss_i
  %h4_d0 = icmp sge i32 %maj_l, %h4_d0_min
  %min8  = shl i32 %min_mi, 3
  %min8a = add i32 %min8, %asp_isn8
  %h4_a  = icmp sge i32 %maj8, %min8a
  %h4_s4 = icmp sge i32 %maj_l, 4
  %e_maj = lshr i32 %maj_mi, 3
  %e7    = mul i32 %e_maj, 7
  %e4_p  = add i32 %pos_m, %e7
  %h4_ib = icmp slt i32 %e4_p, %lim_m
  %h4_b0 = or i1 %cbs_ne_lbs, %h4_s4
  %h4_b  = or i1 %h4_b0, %h4_ib
  %h4_0  = and i1 %u4_en, %h4_d0
  %h4_1  = and i1 %h4_a, %h4_b
  %has_hv4ab = and i1 %h4_0, %h4_1

  %any_e = or i1 %has_hv3, %has_hv4ab
  br i1 %any_e, label %msac_ext, label %fallback_bin

msac_ext:
  br i1 %dir_b, label %ctx5_v, label %ctx5_h

ctx5_h:
  %c5_sh_h = sub i32 %bh_l, 2
  %c5_r0 = and i32 %mi_row, 63
  %c5_r1_0 = add i32 %mi_row, %hh_mi
  %c5_r1 = and i32 %c5_r1_0, 63
  %c5_r0_64 = zext i32 %c5_r0 to i64
  %c5_r1_64 = zext i32 %c5_r1 to i64
  %c5_pl0_y = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 29, i64 %c5_r0_64
  %c5_pl1_y = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 29, i64 %c5_r1_64
  %c5_pl0_u = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 97, i64 %c5_r0_64
  %c5_pl1_u = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 97, i64 %c5_r1_64
  %c5_pl0 = select i1 %is_uv_sdp, ptr %c5_pl0_u, ptr %c5_pl0_y
  %c5_pl1 = select i1 %is_uv_sdp, ptr %c5_pl1_u, ptr %c5_pl1_y
  %c5_v0_8 = load i8, ptr %c5_pl0, align 1
  %c5_v1_8 = load i8, ptr %c5_pl1, align 1
  %c5_v0 = zext i8 %c5_v0_8 to i32
  %c5_v1 = zext i8 %c5_v1_8 to i32
  %c5_b0 = lshr i32 %c5_v0, %c5_sh_h
  %c5_b1 = lshr i32 %c5_v1, %c5_sh_h
  %c5_h0 = and i32 %c5_b0, 1
  %c5_h1 = and i32 %c5_b1, 1
  %c5_h0s = shl i32 %c5_h0, 1
  %c5_h = or i32 %c5_h1, %c5_h0s
  br label %ctx5_join

ctx5_v:
  %c5_sh_v = sub i32 %bw_l, 2
  %c5_c0_64 = sext i32 %mi_col to i64
  %c5_c1 = add i32 %mi_col, %hw_mi
  %c5_c1_64 = sext i32 %c5_c1 to i64
  %c5_pa0_y = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 28, i64 %c5_c0_64
  %c5_pa1_y = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 28, i64 %c5_c1_64
  %c5_pa0_u = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 96, i64 %c5_c0_64
  %c5_pa1_u = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 96, i64 %c5_c1_64
  %c5_pa0 = select i1 %is_uv_sdp, ptr %c5_pa0_u, ptr %c5_pa0_y
  %c5_pa1 = select i1 %is_uv_sdp, ptr %c5_pa1_u, ptr %c5_pa1_y
  %c5_u0_8 = load i8, ptr %c5_pa0, align 1
  %c5_u1_8 = load i8, ptr %c5_pa1, align 1
  %c5_u0 = zext i8 %c5_u0_8 to i32
  %c5_u1 = zext i8 %c5_u1_8 to i32
  %c5_d0 = lshr i32 %c5_u0, %c5_sh_v
  %c5_d1 = lshr i32 %c5_u1, %c5_sh_v
  %c5_v0r = and i32 %c5_d0, 1
  %c5_v1r = and i32 %c5_d1, 1
  %c5_v0s = shl i32 %c5_v0r, 1
  %c5_v = or i32 %c5_v1r, %c5_v0s
  br label %ctx5_join

ctx5_join:
  %ctx5 = phi i32 [ %c5_h, %ctx5_h ], [ %c5_v, %ctx5_v ]
  %eidx0 = mul i32 %bw_l, 5
  %eidx = add i32 %eidx0, %bh_l
  %eidx64 = zext i32 %eidx to i64
  %peg = getelementptr inbounds [25 x i8], ptr @avm_inter_bt_ext_grp, i64 0, i64 %eidx64
  %eg8 = load i8, ptr %peg, align 1
  %eg = zext i8 %eg8 to i32
  %ebase = shl i32 %eg, 2
  %ctx6 = add i32 %ebase, %ctx5
  %eoff = mul i32 %ctx6, 6
  %eoff64 = sext i32 %eoff to i64
  %ecdf_y = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 100, i64 %eoff64
  %ecdf_uv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 105, i64 %eoff64
  %ecdf = select i1 %is_uv_sdp, ptr %ecdf_uv, ptr %ecdf_y
  %is_ext = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %ecdf, i32 2, i32 %upd)
  %ext_nz = icmp ne i32 %is_ext, 0
  br i1 %ext_nz, label %chk_4way, label %fallback_bin

chk_4way:
  br i1 %has_hv4ab, label %try_4way, label %do_3way

try_4way:
  br i1 %has_hv3, label %msac_4way, label %do_4way

msac_4way:
  %wcdf_y = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 101, i64 %eoff64
  %wcdf_uv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 106, i64 %eoff64
  %wcdf = select i1 %is_uv_sdp, ptr %wcdf_uv, ptr %wcdf_y
  %is_4w = call i32 @avm_v15_msac_read_symbol(ptr %m, ptr %wcdf, i32 2, i32 %upd)
  %w4_nz = icmp ne i32 %is_4w, 0
  br i1 %w4_nz, label %do_4way, label %do_3way

do_4way:
  %is_b_i = call i32 @avm_v15_msac_read_bit(ptr %m)
  %is_b = icmp ne i32 %is_b_i, 0
  br i1 %dir_b, label %do_v4, label %do_h4

do_h4:
  %h4_is_b = phi i1 [ %is_b, %do_4way ], [ %f164_is_b, %f164_infer_split ], [ %f164_is_b, %f164_infer_split ]
  %h4_lim_w = icmp sle i32 %bw_l, 0
  %h4_lim_h = icmp sle i32 %bh_l, 3
  %h4_lim   = or i1 %h4_lim_w, %h4_lim_h
  %h4_b24   = select i1 %h4_lim, i32 16777216, i32 0
  store i32 %h4_b24, ptr %p_dir_bt, align 4
  %eh4 = lshr i32 %bh_mi, 3
  %qh4 = lshr i32 %bh_mi, 2
  %hh4 = lshr i32 %bh_mi, 1
  %bhm3 = sub i32 %bh_l, 3
  %bhm2 = sub i32 %bh_l, 2
  %bhm1 = sub i32 %bh_l, 1
  %h1_l = select i1 %h4_is_b, i32 %bhm1, i32 %bhm2
  %h2_l = select i1 %h4_is_b, i32 %bhm2, i32 %bhm1
  %h1_s = select i1 %h4_is_b, i32 %hh4, i32 %qh4
  %h2_s = select i1 %h4_is_b, i32 %qh4, i32 %hh4
  %hr1 = add i32 %mi_row, %eh4
  %hr2 = add i32 %hr1, %h1_s
  %hr3 = add i32 %hr2, %h2_s
  %h4_ge4 = icmp sge i32 %bh_l, 4
  %h4_sub4 = and i1 %cbs_is_eq, %h4_ge4
  %h4_c = select i1 %h4_sub4, i32 0, i32 -1
  %h4_c3 = select i1 %h4_sub4, i32 0, i32 %my_cbs
  store i32 %h4_c, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %bhm3, i32 %is_inter_bt)
  %h4_in1 = icmp slt i32 %hr1, %mir
  br i1 %h4_in1, label %h4_c1, label %h4_done
h4_c1:
  store i32 %h4_c, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %hr1, i32 %mi_col, i32 %bw_l, i32 %h1_l, i32 %is_inter_bt)
  %h4_in2 = icmp slt i32 %hr2, %mir
  br i1 %h4_in2, label %h4_c2, label %h4_done
h4_c2:
  store i32 %h4_c, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %hr2, i32 %mi_col, i32 %bw_l, i32 %h2_l, i32 %is_inter_bt)
  %h4_in3 = icmp slt i32 %hr3, %mir
  br i1 %h4_in3, label %h4_c3_b, label %h4_done
h4_c3_b:
  store i32 %h4_c3, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %hr3, i32 %mi_col, i32 %bw_l, i32 %bhm3, i32 %is_inter_bt)
  br label %h4_done
h4_done:
  store i32 %saved_cbs, ptr %p_cbs, align 4
  %h4_ch_d  = load i32, ptr %p_dir_bt, align 4
  %h4_ch8   = and i32 %h4_ch_d, 255
  %h4_ch16  = shl i32 %h4_ch8, 16
  %h4_dbp   = select i1 %h4_is_b, i32 1537, i32 1281
  %h4_p0    = or i32 %saved_dir_bt, %h4_dbp
  %h4_p1    = or i32 %h4_p0, %h4_ch16
  store i32 %h4_p1, ptr %p_dir_bt, align 4
  ret void

do_v4:
  %v4_is_b = phi i1 [ %is_b, %do_4way ], [ %f164_is_b, %f164_infer_split ], [ %f164_is_b, %f164_infer_split ]
  %v4_lim_w = icmp sle i32 %bw_l, 3
  %v4_lim_h = icmp sle i32 %bh_l, 0
  %v4_lim   = or i1 %v4_lim_w, %v4_lim_h
  %v4_b24   = select i1 %v4_lim, i32 16777216, i32 0
  store i32 %v4_b24, ptr %p_dir_bt, align 4
  %ew4 = lshr i32 %bw_mi, 3
  %qw4 = lshr i32 %bw_mi, 2
  %hw4 = lshr i32 %bw_mi, 1
  %bwm3 = sub i32 %bw_l, 3
  %bwm2 = sub i32 %bw_l, 2
  %bwm1 = sub i32 %bw_l, 1
  %w1_l = select i1 %v4_is_b, i32 %bwm1, i32 %bwm2
  %w2_l = select i1 %v4_is_b, i32 %bwm2, i32 %bwm1
  %w1_s = select i1 %v4_is_b, i32 %hw4, i32 %qw4
  %w2_s = select i1 %v4_is_b, i32 %qw4, i32 %hw4
  %vc1 = add i32 %mi_col, %ew4
  %vc2 = add i32 %vc1, %w1_s
  %vc3 = add i32 %vc2, %w2_s
  %v4_ge4 = icmp sge i32 %bw_l, 4
  %v4_sub4 = and i1 %cbs_is_eq, %v4_ge4
  %v4_c = select i1 %v4_sub4, i32 0, i32 -1
  %v4_c3 = select i1 %v4_sub4, i32 0, i32 %my_cbs
  store i32 %v4_c, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bwm3, i32 %bh_l, i32 %is_inter_bt)
  %v4_in1 = icmp slt i32 %vc1, %mic
  br i1 %v4_in1, label %v4_c1, label %v4_done
v4_c1:
  store i32 %v4_c, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %vc1, i32 %w1_l, i32 %bh_l, i32 %is_inter_bt)
  %v4_in2 = icmp slt i32 %vc2, %mic
  br i1 %v4_in2, label %v4_c2, label %v4_done
v4_c2:
  store i32 %v4_c, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %vc2, i32 %w2_l, i32 %bh_l, i32 %is_inter_bt)
  %v4_in3 = icmp slt i32 %vc3, %mic
  br i1 %v4_in3, label %v4_c3_b, label %v4_done
v4_c3_b:
  store i32 %v4_c3, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %vc3, i32 %bwm3, i32 %bh_l, i32 %is_inter_bt)
  br label %v4_done
v4_done:
  store i32 %saved_cbs, ptr %p_cbs, align 4
  %v4_ch_d  = load i32, ptr %p_dir_bt, align 4
  %v4_ch8   = and i32 %v4_ch_d, 255
  %v4_ch16  = shl i32 %v4_ch8, 16
  %v4_dbp   = select i1 %v4_is_b, i32 2050, i32 1794
  %v4_p0    = or i32 %saved_dir_bt, %v4_dbp
  %v4_p1    = or i32 %v4_p0, %v4_ch16
  store i32 %v4_p1, ptr %p_dir_bt, align 4
  ret void

do_3way:
  %w3_unmix = call i32 @avm_v15_read_ext_sdp(ptr %ictx, ptr %core, ptr %m, i32 %bw_l, i32 %bh_l, i32 %is_inter_bt, i32 %sdp_pm, i32 %saved_cbs, i32 %upd)
  %w3_is_unmix = icmp ne i32 %w3_unmix, 0
  %w3_ch_ibt = select i1 %w3_is_unmix, i32 0, i32 %is_inter_bt
  %w3_eff_eq = select i1 %w3_is_unmix, i1 false, i1 %cbs_is_eq
  %w3_eff_inv = or i1 %w3_is_unmix, %cbs_is_inv
  br i1 %w3_is_unmix, label %w3_set_y, label %w3_disp

w3_set_y:
  store i32 1, ptr %p_pm_sdp, align 4
  br label %w3_disp

w3_disp:
  br i1 %dir_b, label %do_v3, label %do_h3

do_h3:
  %h3_is_unmix = phi i1 [ %w3_is_unmix, %w3_disp ], [ false, %f164_infer_split ]
  %h3_ch_ibt   = phi i32 [ %w3_ch_ibt, %w3_disp ], [ 0, %f164_infer_split ]
  %h3_eff_eq   = phi i1 [ %w3_eff_eq, %w3_disp ], [ %cbs_is_eq, %f164_infer_split ]
  %h3_eff_inv  = phi i1 [ %w3_eff_inv, %w3_disp ], [ %cbs_is_inv, %f164_infer_split ]
  %h3_lim_w = icmp sle i32 %bw_l, 1
  %h3_lim_h = icmp sle i32 %bh_l, 2
  %h3_lim   = or i1 %h3_lim_w, %h3_lim_h
  %h3_b24   = select i1 %h3_lim, i32 16777216, i32 0
  store i32 %h3_b24, ptr %p_dir_bt, align 4
  %qh3 = lshr i32 %bh_mi, 2
  %hh3 = lshr i32 %bh_mi, 1
  %hw3_h = lshr i32 %bw_mi, 1
  %bh3_s = sub i32 %bh_l, 2
  %bh3_m = sub i32 %bh_l, 1
  %bw3_m_h = sub i32 %bw_l, 1
  %h3_r1 = add i32 %mi_row, %qh3
  %h3_r2 = add i32 %h3_r1, %hh3
  %h3_c2 = add i32 %mi_col, %hw3_h
  %h3_ge3 = icmp sge i32 %bh_l, 3
  %h3_ge2 = icmp sge i32 %bw_l, 2
  %h3_s0  = and i1 %h3_ge3, %h3_ge2
  %h3_sub4 = and i1 %h3_eff_eq, %h3_s0
  %is_8x32_w = icmp eq i32 %bw_l, 1
  %is_8x32_h = icmp eq i32 %bh_l, 3
  %is_8x32 = and i1 %is_8x32_w, %is_8x32_h
  %h3_ns4  = xor i1 %h3_sub4, true
  %h3_n832 = xor i1 %is_8x32, true
  %h3_i3_0 = and i1 %h3_ns4, %h3_n832
  %h3_i3   = or i1 %h3_eff_inv, %h3_i3_0
  %hmc_r   = shl i32 %h3_r1, 11
  %hmc_h   = shl i32 %bh3_m, 25
  %hmc_0   = or i32 1, %sc_c0
  %hmc_1   = or i32 %hmc_0, %hmc_r
  %hmc_2   = or i32 %hmc_1, %sc_w0
  %h3_mid_cbs = or i32 %hmc_2, %hmc_h
  %h3_cbs0 = select i1 %h3_i3, i32 -1, i32 0
  %h3_cbs1 = select i1 %h3_sub4, i32 0, i32 -1
  %h3_cbs2_0 = select i1 %h3_sub4, i32 0, i32 %h3_mid_cbs
  %h3_cbs2 = select i1 %h3_i3, i32 -1, i32 %h3_cbs2_0
  %h3_cbs3_0 = select i1 %h3_i3, i32 %my_cbs, i32 0
  %h3_cbs3   = select i1 %h3_is_unmix, i32 -1, i32 %h3_cbs3_0
  store i32 %h3_cbs0, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %bh3_s, i32 %h3_ch_ibt)
  %h3_in1 = icmp slt i32 %h3_r1, %mir
  br i1 %h3_in1, label %h3_m1, label %h3_done
h3_m1:
  store i32 %h3_cbs1, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %h3_r1, i32 %mi_col, i32 %bw3_m_h, i32 %bh3_m, i32 %h3_ch_ibt)
  %h3_in2 = icmp slt i32 %h3_c2, %mic
  br i1 %h3_in2, label %h3_m2, label %h3_chk3
h3_m2:
  store i32 %h3_cbs2, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %h3_r1, i32 %h3_c2, i32 %bw3_m_h, i32 %bh3_m, i32 %h3_ch_ibt)
  br label %h3_chk3
h3_chk3:
  %h3_in3 = icmp slt i32 %h3_r2, %mir
  br i1 %h3_in3, label %h3_m3, label %h3_done
h3_m3:
  store i32 %h3_cbs3, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %h3_r2, i32 %mi_col, i32 %bw_l, i32 %bh3_s, i32 %h3_ch_ibt)
  br label %h3_done
h3_done:
  %h3_ch_d  = load i32, ptr %p_dir_bt, align 4
  %h3_ch8   = and i32 %h3_ch_d, 255
  %h3_ch16  = shl i32 %h3_ch8, 16
  %h3_p0    = or i32 %saved_dir_bt, 769
  %h3_p1    = or i32 %h3_p0, %h3_ch16
  store i32 %h3_p1, ptr %p_dir_bt, align 4
  br i1 %h3_is_unmix, label %unmix_uv_leaf, label %h3_exit
h3_exit:
  store i32 %saved_cbs, ptr %p_cbs, align 4
  ret void

do_v3:
  %v3_is_unmix = phi i1 [ %w3_is_unmix, %w3_disp ], [ false, %f164_infer_split ]
  %v3_ch_ibt   = phi i32 [ %w3_ch_ibt, %w3_disp ], [ 0, %f164_infer_split ]
  %v3_eff_eq   = phi i1 [ %w3_eff_eq, %w3_disp ], [ %cbs_is_eq, %f164_infer_split ]
  %v3_eff_inv  = phi i1 [ %w3_eff_inv, %w3_disp ], [ %cbs_is_inv, %f164_infer_split ]
  %v3_lim_w = icmp sle i32 %bw_l, 2
  %v3_lim_h = icmp sle i32 %bh_l, 1
  %v3_lim   = or i1 %v3_lim_w, %v3_lim_h
  %v3_b24   = select i1 %v3_lim, i32 16777216, i32 0
  store i32 %v3_b24, ptr %p_dir_bt, align 4
  %qw3 = lshr i32 %bw_mi, 2
  %hw3 = lshr i32 %bw_mi, 1
  %hh3_v = lshr i32 %bh_mi, 1
  %bw3_s = sub i32 %bw_l, 2
  %bw3_m = sub i32 %bw_l, 1
  %bh3_m_v = sub i32 %bh_l, 1
  %v3_c1 = add i32 %mi_col, %qw3
  %v3_c2 = add i32 %v3_c1, %hw3
  %v3_r2 = add i32 %mi_row, %hh3_v
  %v3_ge3 = icmp sge i32 %bw_l, 3
  %v3_ge2 = icmp sge i32 %bh_l, 2
  %v3_s0  = and i1 %v3_ge3, %v3_ge2
  %v3_sub4 = and i1 %v3_eff_eq, %v3_s0
  %is_32x8_w = icmp eq i32 %bw_l, 3
  %is_32x8_h = icmp eq i32 %bh_l, 1
  %is_32x8 = and i1 %is_32x8_w, %is_32x8_h
  %v3_ns4  = xor i1 %v3_sub4, true
  %v3_n328 = xor i1 %is_32x8, true
  %v3_i3_0 = and i1 %v3_ns4, %v3_n328
  %v3_i3   = or i1 %v3_eff_inv, %v3_i3_0
  %vmc_c   = shl i32 %v3_c1, 1
  %vmc_w   = shl i32 %bw3_m, 21
  %vmc_0   = or i32 1, %vmc_c
  %vmc_1   = or i32 %vmc_0, %sc_r0
  %vmc_2   = or i32 %vmc_1, %vmc_w
  %v3_mid_cbs = or i32 %vmc_2, %sc_h0
  %v3_cbs0 = select i1 %v3_i3, i32 -1, i32 0
  %v3_cbs1 = select i1 %v3_sub4, i32 0, i32 -1
  %v3_cbs2_0 = select i1 %v3_sub4, i32 0, i32 %v3_mid_cbs
  %v3_cbs2 = select i1 %v3_i3, i32 -1, i32 %v3_cbs2_0
  %v3_cbs3_0 = select i1 %v3_i3, i32 %my_cbs, i32 0
  %v3_cbs3   = select i1 %v3_is_unmix, i32 -1, i32 %v3_cbs3_0
  store i32 %v3_cbs0, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw3_s, i32 %bh_l, i32 %v3_ch_ibt)
  %v3_in1 = icmp slt i32 %v3_c1, %mic
  br i1 %v3_in1, label %v3_m1, label %v3_done
v3_m1:
  store i32 %v3_cbs1, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %v3_c1, i32 %bw3_m, i32 %bh3_m_v, i32 %v3_ch_ibt)
  %v3_in2 = icmp slt i32 %v3_r2, %mir
  br i1 %v3_in2, label %v3_m2, label %v3_chk3
v3_m2:
  store i32 %v3_cbs2, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %v3_r2, i32 %v3_c1, i32 %bw3_m, i32 %bh3_m_v, i32 %v3_ch_ibt)
  br label %v3_chk3
v3_chk3:
  %v3_in3 = icmp slt i32 %v3_c2, %mic
  br i1 %v3_in3, label %v3_m3, label %v3_done
v3_m3:
  store i32 %v3_cbs3, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %v3_c2, i32 %bw3_s, i32 %bh_l, i32 %v3_ch_ibt)
  br label %v3_done
v3_done:
  %v3_ch_d  = load i32, ptr %p_dir_bt, align 4
  %v3_ch8   = and i32 %v3_ch_d, 255
  %v3_ch16  = shl i32 %v3_ch8, 16
  %v3_p0    = or i32 %saved_dir_bt, 1026
  %v3_p1    = or i32 %v3_p0, %v3_ch16
  store i32 %v3_p1, ptr %p_dir_bt, align 4
  br i1 %v3_is_unmix, label %unmix_uv_leaf, label %v3_exit
v3_exit:
  store i32 %saved_cbs, ptr %p_cbs, align 4
  ret void

do_horz_bin:
  %hb_unmix = phi i32 [ 0, %big_rect_split ], [ %fb_unmix, %fallback_bin ], [ 0, %f164_infer_split ]
  %hb_is_unmix = icmp ne i32 %hb_unmix, 0
  %hb_ch_ibt = select i1 %hb_is_unmix, i32 0, i32 %is_inter_bt
  %hb_eff_eq = select i1 %hb_is_unmix, i1 false, i1 %cbs_is_eq
  %hb_lim_w = icmp sle i32 %bw_l, 0
  %hb_lim_h = icmp sle i32 %bh_l, 1
  %hb_lim   = or i1 %hb_lim_w, %hb_lim_h
  %hb_b24   = select i1 %hb_lim, i32 16777216, i32 0
  store i32 %hb_b24, ptr %p_dir_bt, align 4
  br i1 %hb_is_unmix, label %hb_set_y, label %hb_body
hb_set_y:
  store i32 1, ptr %p_pm_sdp, align 4
  br label %hb_body
hb_body:
  %bh_sub = sub i32 %bh_l, 1
  %r_next = add i32 %mi_row, %hh_mi
  %hb_ge2 = icmp sge i32 %bh_l, 2
  %h_sub4 = and i1 %hb_eff_eq, %hb_ge2
  %hc0    = select i1 %h_sub4, i32 0, i32 -1
  %hc1_0  = select i1 %h_sub4, i32 0, i32 %my_cbs
  %hc1    = select i1 %hb_is_unmix, i32 -1, i32 %hc1_0
  store i32 %hc0, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %bh_sub, i32 %hb_ch_ibt)
  %hb_in1 = icmp slt i32 %r_next, %mir
  br i1 %hb_in1, label %hb_c1, label %hb_done
hb_c1:
  store i32 %hc1, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %r_next, i32 %mi_col, i32 %bw_l, i32 %bh_sub, i32 %hb_ch_ibt)
  br label %hb_done
hb_done:
  %hb_ch_d  = load i32, ptr %p_dir_bt, align 4
  %hb_ch8   = and i32 %hb_ch_d, 255
  %hb_ch16  = shl i32 %hb_ch8, 16
  %hb_p0    = or i32 %saved_dir_bt, 257
  %hb_p1    = or i32 %hb_p0, %hb_ch16
  store i32 %hb_p1, ptr %p_dir_bt, align 4
  br i1 %hb_is_unmix, label %unmix_uv_leaf, label %hb_exit
hb_exit:
  store i32 %saved_cbs, ptr %p_cbs, align 4
  ret void

do_vert_bin:
  %vb_unmix = phi i32 [ 0, %big_rect_split ], [ %fb_unmix, %fallback_bin ], [ 0, %f164_infer_split ]
  %vb_is_unmix = icmp ne i32 %vb_unmix, 0
  %vb_ch_ibt = select i1 %vb_is_unmix, i32 0, i32 %is_inter_bt
  %vb_eff_eq = select i1 %vb_is_unmix, i1 false, i1 %cbs_is_eq
  %vb_lim_w = icmp sle i32 %bw_l, 1
  %vb_lim_h = icmp sle i32 %bh_l, 0
  %vb_lim   = or i1 %vb_lim_w, %vb_lim_h
  %vb_b24   = select i1 %vb_lim, i32 16777216, i32 0
  store i32 %vb_b24, ptr %p_dir_bt, align 4
  br i1 %vb_is_unmix, label %vb_set_y, label %vb_body
vb_set_y:
  store i32 1, ptr %p_pm_sdp, align 4
  br label %vb_body
vb_body:
  %bw_sub = sub i32 %bw_l, 1
  %c_next = add i32 %mi_col, %hw_mi
  %vb_ge2 = icmp sge i32 %bw_l, 2
  %v_sub4 = and i1 %vb_eff_eq, %vb_ge2
  %vc0_c  = select i1 %v_sub4, i32 0, i32 -1
  %vc1_0  = select i1 %v_sub4, i32 0, i32 %my_cbs
  %vc1_c  = select i1 %vb_is_unmix, i32 -1, i32 %vc1_0
  store i32 %vc0_c, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bw_sub, i32 %bh_l, i32 %vb_ch_ibt)
  %vb_in1 = icmp slt i32 %c_next, %mic
  br i1 %vb_in1, label %vb_c1, label %vb_done
vb_c1:
  store i32 %vc1_c, ptr %p_cbs, align 4
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %m, i32 %mi_row, i32 %c_next, i32 %bw_sub, i32 %bh_l, i32 %vb_ch_ibt)
  br label %vb_done
vb_done:
  %vb_ch_d  = load i32, ptr %p_dir_bt, align 4
  %vb_ch8   = and i32 %vb_ch_d, 255
  %vb_ch16  = shl i32 %vb_ch8, 16
  %vb_p0    = or i32 %saved_dir_bt, 514
  %vb_p1    = or i32 %vb_p0, %vb_ch16
  store i32 %vb_p1, ptr %p_dir_bt, align 4
  br i1 %vb_is_unmix, label %unmix_uv_leaf, label %vb_exit
unmix_uv_leaf:
  call void @avm_v15_clear_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  store i32 2, ptr %p_pm_sdp, align 4
  store i32 0, ptr %p_cbs, align 4
  %umx_wide = icmp sgt i32 %bw_l, %bh_l
  %umx_tall = icmp slt i32 %bw_l, %bh_l
  %umx_rc0  = select i1 %umx_wide, i32 1, i32 0
  %umx_rc1  = select i1 %umx_tall, i32 2, i32 %umx_rc0
  %umx_dwb  = sub i32 %bw_l, %bh_l
  %umx_w4   = icmp eq i32 %umx_dwb, 2
  %umx_t4   = icmp eq i32 %umx_dwb, -2
  %umx_rc2  = select i1 %umx_w4, i32 3, i32 %umx_rc1
  %umx_rc   = select i1 %umx_t4, i32 4, i32 %umx_rc2
  %umx_bmax = select i1 %umx_tall, i32 %bh_l, i32 %bw_l
  %umx_rcsh = shl i32 %umx_rc, 8
  %umx_pk   = or i32 %umx_bmax, %umx_rcsh
  call void @avm_v15_decode_block_intra(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %umx_pk)
  call void @avm_v15_mark_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 0)
  call void @avm_mi_fill_uv_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 0)
  store i32 0, ptr %p_pm_sdp, align 4
  store i32 %saved_cbs, ptr %p_cbs, align 4
  ret void
vb_exit:
  store i32 %saved_cbs, ptr %p_cbs, align 4
  ret void

do_leaf:
  %dl_new_d = or i32 %saved_dir_bt, 255
  store i32 %dl_new_d, ptr %p_dir_bt, align 4
  br label %dl_go
dl_go:
  %bw_n = shl i32 1, %bw_l
  %bh_n = shl i32 1, %bh_l
  call void @avm_v15_set_part_ctx_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n)
  %is_wide = icmp sgt i32 %bw_l, %bh_l
  %is_tall = icmp slt i32 %bw_l, %bh_l
  %rc0 = select i1 %is_wide, i32 1, i32 0
  %rc1 = select i1 %is_tall, i32 2, i32 %rc0
  %d_wb = sub i32 %bw_l, %bh_l
  %is_w4 = icmp eq i32 %d_wb, 2
  %is_t4 = icmp eq i32 %d_wb, -2
  %is_w8 = icmp eq i32 %d_wb, 3
  %is_t8 = icmp eq i32 %d_wb, -3
  %rc2 = select i1 %is_w4, i32 3, i32 %rc1
  %rc3 = select i1 %is_t4, i32 4, i32 %rc2
  %rc4 = select i1 %is_w8, i32 5, i32 %rc3
  %rc  = select i1 %is_t8, i32 6, i32 %rc4
  %bsl_max = select i1 %is_tall, i32 %bh_l, i32 %bw_l
  %rc_sh = shl i32 %rc, 8
  %bsl_pk = or i32 %bsl_max, %rc_sh
  %bt_is_i = icmp ne i32 %is_inter_bt, 0
  br i1 %bt_is_i, label %leaf_inter, label %leaf_intra
leaf_inter:
  call void @avm_v15_decode_block_inter(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_pk)
  ret void
leaf_intra:
  br i1 %is_uv_sdp, label %leaf_uv_sdp, label %leaf_intra_go

leaf_uv_sdp:
  call void @avm_v15_decode_block_intra(ptr %core, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_pk)
  call void @avm_v15_mark_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n, i32 0)
  call void @avm_mi_fill_uv_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_n, i32 %bh_n, i32 0)
  ret void

leaf_intra_go:
  call void @avm_v15_decode_intra_or_ibc(ptr %ictx, ptr %m, i32 %mi_row, i32 %mi_col, i32 %bsl_pk, i32 0)
  ret void
}

; Decode a single horizontal tile row [r0_mi, r1_mi) using caller-provided private (ictx, core)
; Pure LLVM 23 IR (zero malloc, zero pthread — safe for both native MT workers and WASM!).
define void @avm_v15_dec_tile_range(ptr %ictx, ptr %core, ptr %tbuf, i64 %tlen,
                                    i32 %is_inter, i32 %use_bt, i32 %sb_bsl, i32 %sb_mi,
                                    i32 %r0_mi, i32 %r1_mi) {
entry:
  %msac = alloca %AvmMsac, align 8
  %pdir_cdf = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 50, i64 0
  call void @avm_v15_msac_init(ptr %msac, ptr %tbuf, i64 %tlen)

  ; Reset above_* neighbor contexts for this tile & clamp mir/h/tile_row_start
  %pa_p = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 28
  %pa_y = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 30
  %pa_e = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 32
  call void @llvm.memset.p0.i64(ptr align 1 %pa_p, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %pa_y, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %pa_e, i8 0, i64 3072, i1 false)
  %pa_cfl = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 61
  call void @llvm.memset.p0.i64(ptr align 1 %pa_cfl, i8 0, i64 1024, i1 false)
  %pa_fm = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 79
  call void @llvm.memset.p0.i64(ptr align 1 %pa_fm, i8 0, i64 1024, i1 false)

  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 35
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 37
  %f50 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  %fi23 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fi24 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %fh_v = load i32, ptr %fi23, align 4
  %mic  = load i32, ptr %f36, align 4
  %r1_px = shl i32 %r1_mi, 2
  %ht_lt = icmp slt i32 %r1_px, %fh_v
  %h_tile = select i1 %ht_lt, i32 %r1_px, i32 %fh_v
  store i32 %h_tile, ptr %f35, align 4
  store i32 %r1_mi,  ptr %f37, align 4
  store i32 %r0_mi,  ptr %f50, align 4
  store i32 %r1_mi,  ptr %fi24, align 4
  call void @avm_v15_reset_tile_q(ptr %core)
  %p_wb_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 113
  call void @llvm.memset.p0.i64(ptr align 1 %p_wb_tr, i8 0, i64 240, i1 false)
  %p_rb_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  call void @llvm.memset.p0.i64(ptr align 1 %p_rb_tr, i8 0, i64 624, i1 false)
  %p_wbk_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137
  call void @llvm.memset.p0.i64(ptr align 1 %p_wbk_tr, i8 0, i64 688, i1 false)
  %p_wr_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 139
  call void @llvm.memset.p0.i64(ptr align 1 %p_wr_tr, i8 0, i64 8192, i1 false)
  %p_wra_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 140
  call void @llvm.memset.p0.i64(ptr align 1 %p_wra_tr, i8 0, i64 2048, i1 false)
  %p_mor_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 142
  call void @llvm.memset.p0.i64(ptr align 4 %p_mor_tr, i8 0, i64 32768, i1 false)
  %p_mra_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143
  call void @llvm.memset.p0.i64(ptr align 4 %p_mra_tr, i8 0, i64 16384, i1 false)
  %p_w2a_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144
  call void @llvm.memset.p0.i64(ptr align 1 %p_w2a_tr, i8 0, i64 4096, i1 false)
  %p_wlm_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 145
  call void @llvm.memset.p0.i64(ptr align 4 %p_wlm_tr, i8 0, i64 2048, i1 false)
  %p_wm_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119
  call void @llvm.memset.p0.i64(ptr align 1 %p_wm_tr, i8 0, i64 2112, i1 false)
  %p_sbc_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 166
  call void @llvm.memset.p0.i64(ptr align 1 %p_sbc_tr, i8 0, i64 2048, i1 false)

  %is_inter_b = icmp ne i32 %is_inter, 0
  %use_bt_b   = icmp ne i32 %use_bt, 0
  br label %sbr_l

sbr_l:
  %sb_r = phi i32 [ %r0_mi, %entry ], [ %sb_r_n, %sb_rn ]
  %rdone = icmp sge i32 %sb_r, %r1_mi
  br i1 %rdone, label %done, label %sb_row_init

sb_row_init:
  call void @avm_v15_reset_sb_row(ptr %core)
  %p_rb_sbr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  call void @llvm.memset.p0.i64(ptr align 1 %p_rb_sbr, i8 0, i64 624, i1 false)
  %p_wbk_sbr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137
  call void @llvm.memset.p0.i64(ptr align 1 %p_wbk_sbr, i8 0, i64 687, i1 false)
  %p_wm_sbr  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 0
  %p_sbc_sbr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 166, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_sbc_sbr, ptr align 1 %p_wm_sbr, i64 2048, i1 false)
  br label %sb_c_loop

sb_c_loop:
  %sb_c = phi i32 [ 0, %sb_row_init ], [ %sb_c_n, %sb_cn ]
  %cdone = icmp sge i32 %sb_c, %mic
  br i1 %cdone, label %sb_rn, label %sb_body

sb_body:
  call void @avm_v15_reset_sb_coded(ptr %core)
  call void @avm_refmvs_bank_reset_sb(ptr %ictx, i32 %sb_r, i32 %sb_c, i32 %r0_mi)
  %p_s11_tr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 11
  %s11_tr   = load i32, ptr %p_s11_tr, align 4
  %not_int_tr = xor i1 %is_inter_b, true
  %is_sb64_tr = icmp eq i32 %sb_bsl, 4
  %has_sdp_tr = icmp ne i32 %s11_tr, 0
  %rs_t0 = and i1 %not_int_tr, %use_bt_b
  %rs_t1 = and i1 %is_sb64_tr, %has_sdp_tr
  %rs_tr = and i1 %rs_t0, %rs_t1
  %lr_pmask = select i1 %rs_tr, i32 1, i32 3
  call void @avm_dec_sb_restoration(ptr %ictx, ptr %core, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %r0_mi, i32 %r1_mi, i32 %mic, i32 %lr_pmask)
  br i1 %is_inter_b, label %sb_inter, label %sb_intra

sb_intra:
  br i1 %use_bt_b, label %sb_intra_bt, label %sb_intra_sq
sb_intra_bt:
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %sb_bsl, i32 %sb_bsl, i32 0)
  br label %sb_cn
sb_intra_sq:
  call void @avm_v15_decode_partition_key_grid(ptr %ictx, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %sb_bsl)
  br label %sb_cn

sb_inter:
  br i1 %use_bt_b, label %sb_inter_bt, label %sb_inter_sq
sb_inter_bt:
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %pdir_cdf, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %sb_bsl, i32 %sb_bsl, i32 1)
  br label %sb_cn
sb_inter_sq:
  call void @avm_v15_decode_partition_inter(ptr %ictx, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %sb_bsl)
  br label %sb_cn

sb_cn:
  %sb_c_n = add i32 %sb_c, %sb_mi
  br label %sb_c_loop

sb_rn:
  %sb_r_n = add i32 %sb_r, %sb_mi
  br label %sbr_l

done:
  ret void
}

; ============================================================================
; 5. Top-Level Streaming Frame Decoder (@avm_v15_dec_frame)
;    Handles BOTH KEY frames (ot=4/2/3) AND INTER frames (ot=7)!
;    Updates DPB according to refresh_frame_flags!
; ============================================================================
declare i32 @avm_v15_calc_uniform_tiles(i32, i32, i32, ptr)

; Clone frame-start decoder contexts for a parallel tile worker (skips 136KB DPB CDF history)
define void @avm_v15_dec_ctx_sizes(ptr %out_ictx_sz, ptr %out_core_sz) {
entry:
  %sz_i = ptrtoint ptr getelementptr (%AvmInterCtx, ptr null, i32 1) to i64
  %sz_c = ptrtoint ptr getelementptr (%AvmCoreCtx, ptr null, i32 1) to i64
  store i64 %sz_i, ptr %out_ictx_sz, align 8
  store i64 %sz_c, ptr %out_core_sz, align 8
  ret void
}

define internal void @avm_prep_comp_plane_16bit(ptr %ictx, i32 %ref_idx, i1 %use_warp,
                                                ptr %ref_p, i32 %ref_st, i32 %pw, i32 %ph,
                                                ptr %dst16, i32 %bw_p, i32 %bh_p, i32 %px, i32 %py,
                                                i32 %mvr, i32 %mvc, i32 %ifilt,
                                                i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 %ss,
                                                ptr %c_mat, ptr %c_alpha, i32 %c_aff) {
entry:
  br i1 %use_warp, label %do_warp, label %do_mc
do_warp:
  %p_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_h = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fw  = load i32, ptr %p_w, align 4
  %fh  = load i32, ptr %p_h, align 4
  %fw7 = add i32 %fw, 7
  %fh7 = add i32 %fh, 7
  %iw8 = lshr i32 %fw7, 3
  %ih8 = lshr i32 %fh7, 3
  %iw4 = shl i32 %iw8, 1
  %ih4 = shl i32 %ih8, 1
  %has_cm = icmp ne ptr %c_mat, null
  %mo  = mul i32 %ref_idx, 6
  %mo6 = zext i32 %mo to i64
  %ao  = shl i32 %ref_idx, 2
  %ao6 = zext i32 %ao to i64
  %ri6 = zext i32 %ref_idx to i64
  %pm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %mo6
  %pa  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 92, i64 %ao6
  %pf  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 93, i64 %ri6
  %aff_gm = load i32, ptr %pf, align 4
  %use_m  = select i1 %has_cm, ptr %c_mat, ptr %pm
  %use_a  = select i1 %has_cm, ptr %c_alpha, ptr %pa
  %use_af = select i1 %has_cm, i32 %c_aff, i32 %aff_gm
  call void @avm_v15_warp_affine_block(ptr %ref_p, i32 %ref_st, i32 %iw4, i32 %ih4, ptr null, ptr %dst16, i32 %bw_p, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 %ss, i32 %ss, ptr %use_m, ptr %use_a, i32 %use_af)
  ret void
do_mc:
  call void @avm_v15_mc_prep_16bit(ptr %ref_p, i32 %ref_st, i32 %pw, i32 %ph, ptr %dst16, i32 %bw_p, i32 %bh_p, i32 %px, i32 %py, i32 %mvr, i32 %mvc, i32 %ifilt)
  ret void
}

define void @avm_v15_clone_tile_ctx(ptr %dst_ictx, ptr %dst_core, ptr %src_ictx, ptr %src_core) {
entry:
  ; Copy full %AvmCoreCtx (~28 KB)
  %sz_c = ptrtoint ptr getelementptr (%AvmCoreCtx, ptr null, i32 1) to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %dst_core, ptr align 8 %src_core, i64 %sz_c, i1 false)
  ; Copy %AvmInterCtx prefix (fields 0..38, ~2 KB, before huge dpb_cdf_core)
  %p_end = getelementptr inbounds %AvmInterCtx, ptr null, i32 0, i32 39
  %sz_pre = ptrtoint ptr %p_end to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %dst_ictx, ptr align 8 %src_ictx, i64 %sz_pre, i1 false)
  ; Copy field 41: inter_ext_tx_cdf (144 bytes) + field 50: cur_pdir_cdf (528 bytes)
  %s41 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 41
  %d41 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 41
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d41, ptr align 2 %s41, i64 672, i1 false)
  %s50 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 50
  %d50 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 50
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d50, ptr align 2 %s50, i64 528, i1 false)
  %s52 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 52
  %d52 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 52
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d52, ptr align 2 %s52, i64 174, i1 false)
  %s55 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 55
  %d55 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 55
  %rm_cl = load i32, ptr %s55, align 4
  store i32 %rm_cl, ptr %d55, align 4
  %s56 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 56
  %d56 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 56
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d56, ptr align 2 %s56, i64 108, i1 false)
  ; Copy MFMV read-only projection fields (59, 60, 64, 65, 66)
  %s59 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 59
  %s60 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 60
  %s64 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 64
  %s65 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 65
  %s66 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 66
  %v59 = load i32, ptr %s59, align 4
  %v60 = load i32, ptr %s60, align 4
  %v64 = load ptr, ptr %s64, align 8
  %v65 = load i32, ptr %s65, align 4
  %v66 = load i32, ptr %s66, align 4
  %d59 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 59
  %d60 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 60
  %d64 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 64
  %d65 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 65
  %d66 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 66
  store i32 %v59, ptr %d59, align 4
  store i32 %v60, ptr %d60, align 4
  store ptr %v64, ptr %d64, align 8
  store i32 %v65, ptr %d65, align 4
  store i32 %v66, ptr %d66, align 4
  ; Copy skip_mode_enabled (67) + skip_mode_cdf (68) + skip_mode_drl_cdf (69)
  %s67 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 67
  %v67 = load i32, ptr %s67, align 4
  %d67 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 67
  store i32 %v67, ptr %d67, align 4
  %s68 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 68
  %d68 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 68
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d68, ptr align 2 %s68, i64 72, i1 false)
  %s146 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 146, i64 0
  %d146 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 146, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d146, ptr align 2 %s146, i64 84, i1 false)
  %s148 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 148, i64 0
  %d148 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 148, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d148, ptr align 4 %s148, i64 32, i1 false)
  %s149 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 149, i64 0
  %d149 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 149, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d149, ptr align 2 %s149, i64 504, i1 false)
  %s151 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 151, i64 0
  %d151 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 151, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d151, ptr align 2 %s151, i64 24, i1 false)
  %s75 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 75
  %d75 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 75
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d75, ptr align 2 %s75, i64 48, i1 false)
  %s77 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 77
  %d77 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 77
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d77, ptr align 2 %s77, i64 18, i1 false)
  %s79 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 79
  %d79 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 79
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d79, ptr align 2 %s79, i64 84, i1 false)
  %s82 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 82
  %v82 = load i32, ptr %s82, align 4
  %d82 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 82
  store i32 %v82, ptr %d82, align 4
  %s83 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 83
  %d83 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 83
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d83, ptr align 2 %s83, i64 124, i1 false)
  %s87 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 87
  %d87 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 87
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d87, ptr align 2 %s87, i64 156, i1 false)
  ; Copy GMV fields 90..94 (308 bytes contiguous)
  %s90 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 90
  %d90 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 90
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d90, ptr align 4 %s90, i64 308, i1 false)
  ; Copy WEDGE CDF fields 95..98 (118 bytes contiguous)
  %s95 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 95
  %d95 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 95
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d95, ptr align 2 %s95, i64 118, i1 false)
  ; Copy cur_lr_info (73) and cur_lr_units (74)
  %s73 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 73
  %s74 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 74
  %v73 = load i32, ptr %s73, align 4
  %v74 = load ptr, ptr %s74, align 8
  %d73 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 73
  %d74 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 74
  store i32 %v73, ptr %d73, align 4
  store ptr %v74, ptr %d74, align 8
  %s111 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 111
  %d111 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 111
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d111, ptr align 2 %s111, i64 52, i1 false)
  %s114 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 114
  %d114 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 114
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d114, ptr align 2 %s114, i64 36, i1 false)
  %s115 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 115
  %d115 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 115
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d115, ptr align 2 %s115, i64 48, i1 false)
  %s117 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 117
  %d117 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 117
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d117, ptr align 2 %s117, i64 324, i1 false)
  %s120 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 120
  %d120 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 120
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d120, ptr align 2 %s120, i64 480, i1 false)
  %s122 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 122
  %d122 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 122
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d122, ptr align 2 %s122, i64 100, i1 false)
  %s124 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 124
  %d124 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 124
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d124, ptr align 2 %s124, i64 80, i1 false)
  %s126 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 126
  %d126 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 126
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d126, ptr align 2 %s126, i64 340, i1 false)
  %d119 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 119
  call void @llvm.memset.p0.i64(ptr align 1 %d119, i8 0, i64 2112, i1 false)
  %s112 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 112
  %v112 = load ptr, ptr %s112, align 8
  %d112 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 112
  store ptr %v112, ptr %d112, align 8
  %s153 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 153
  %v153 = load ptr, ptr %s153, align 8
  %d153 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 153
  store ptr %v153, ptr %d153, align 8
  %s154 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 154
  %v154 = load ptr, ptr %s154, align 8
  %d154 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 154
  store ptr %v154, ptr %d154, align 8
  %s155 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 155
  %v155 = load i32, ptr %s155, align 4
  %d155 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 155
  store i32 %v155, ptr %d155, align 4
  %s156 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 156
  %v156 = load ptr, ptr %s156, align 8
  %d156 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 156
  store ptr %v156, ptr %d156, align 8
  %s160 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 160
  %v160 = load i32, ptr %s160, align 4
  %d160 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 160
  store i32 %v160, ptr %d160, align 4
  %s161 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 161, i64 0
  %d161 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 161, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d161, ptr align 2 %s161, i64 60, i1 false)
  %s162 = getelementptr inbounds %AvmInterCtx, ptr %src_ictx, i32 0, i32 162, i64 0
  %d162 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 162, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %d162, ptr align 2 %s162, i64 724, i1 false)
  %d113 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 113
  call void @llvm.memset.p0.i64(ptr align 1 %d113, i8 0, i64 240, i1 false)
  %d136 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 136
  call void @llvm.memset.p0.i64(ptr align 1 %d136, i8 0, i64 624, i1 false)
  %d137 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 137
  call void @llvm.memset.p0.i64(ptr align 1 %d137, i8 0, i64 688, i1 false)
  %d139 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 139
  call void @llvm.memset.p0.i64(ptr align 1 %d139, i8 0, i64 8192, i1 false)
  %d140 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 140
  call void @llvm.memset.p0.i64(ptr align 1 %d140, i8 0, i64 2048, i1 false)
  %d142 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 142
  call void @llvm.memset.p0.i64(ptr align 4 %d142, i8 0, i64 32768, i1 false)
  %d143 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 143
  call void @llvm.memset.p0.i64(ptr align 4 %d143, i8 0, i64 16384, i1 false)
  %d144 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 144
  call void @llvm.memset.p0.i64(ptr align 1 %d144, i8 0, i64 4096, i1 false)
  %d145 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 145
  call void @llvm.memset.p0.i64(ptr align 4 %d145, i8 0, i64 2048, i1 false)
  ; Bind private core and disable nested mt_ctx inside tile worker
  %d30 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 30
  store ptr %dst_core, ptr %d30, align 8
  %d44 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 44
  store ptr null, ptr %d44, align 8
  ret void
}

; =============================================================================
; Exact AVM v15.0.0 OBU_TIP / OBU_LEADING_TIP (TIP_FRAME_AS_OUTPUT) Support
; =============================================================================
@avm_tip_wts = private constant [8 x i32] [
  i32 8, i32 12, i32 16, i32 18, i32 20, i32 4, i32 6, i32 -4
]
@avm_tip_idiv = private constant [5 x i32] [
  i32 65536, i32 32768, i32 21845, i32 16384, i32 13107
]

define internal void @avm_find_tip_ref_frames(ptr %ictx, ptr %out_r0, ptr %out_r1, ptr %out_both) {
entry:
  %p_nref = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nref   = load i32, ptr %p_nref, align 4
  %le1    = icmp sle i32 %nref, 1
  br i1 %le1, label %one_ref, label %scan_init

one_ref:
  store i32 0, ptr %out_r0, align 4
  store i32 0, ptr %out_r1, align 4
  store i32 0, ptr %out_both, align 4
  ret void

scan_init:
  %p_oh  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %p_ohb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %cur_oh = load i32, ptr %p_oh, align 4
  %ohb    = load i32, ptr %p_ohb, align 4
  %rpoc   = alloca [7 x i32], align 4
  %order  = alloca [7 x i32], align 4
  %nr_cl  = call i32 @llvm.smin.i32(i32 %nref, i32 7)
  br label %rf_lp

rf_lp:
  %n     = phi i32 [ 0, %scan_init ], [ %nn, %ins_done ]
  %npast = phi i32 [ 0, %scan_init ], [ %npast_n, %ins_done ]
  %nfut  = phi i32 [ 0, %scan_init ], [ %nfut_n, %ins_done ]
  %done  = icmp sge i32 %n, %nr_cl
  br i1 %done, label %pick, label %rf_bd

rf_bd:
  %n64  = zext i32 %n to i64
  %psl  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %n64
  %sl   = load i32, ptr %psl, align 4
  %sl64 = zext i32 %sl to i64
  %poh  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %sl64
  %oh_v = load i32, ptr %poh, align 4
  %prp  = getelementptr inbounds [7 x i32], ptr %rpoc, i64 0, i64 %n64
  store i32 %oh_v, ptr %prp, align 4
  %dist = call i32 @avm_rel_dist(i32 %oh_v, i32 %cur_oh, i32 %ohb)
  %isp  = icmp slt i32 %dist, 0
  %isf  = icmp sgt i32 %dist, 0
  %isp_i = zext i1 %isp to i32
  %isf_i = zext i1 %isf to i32
  %npast_n = add i32 %npast, %isp_i
  %nfut_n  = add i32 %nfut, %isf_i
  br label %ins_lp

ins_lp:
  %m   = phi i32 [ 0, %rf_bd ], [ %mn, %ins_nxt ]
  %cur = phi i32 [ %n, %rf_bd ], [ %cur_n, %ins_nxt ]
  %mc  = icmp slt i32 %m, %n
  br i1 %mc, label %ins_bd, label %ins_done

ins_bd:
  %m64   = zext i32 %m to i64
  %cur64 = zext i32 %cur to i64
  %pom   = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %m64
  %om    = load i32, ptr %pom, align 4
  %om64  = zext i32 %om to i64
  %prc   = getelementptr inbounds [7 x i32], ptr %rpoc, i64 0, i64 %cur64
  %pro   = getelementptr inbounds [7 x i32], ptr %rpoc, i64 0, i64 %om64
  %pc_v  = load i32, ptr %prc, align 4
  %po_v  = load i32, ptr %pro, align 4
  %cd    = call i32 @avm_rel_dist(i32 %pc_v, i32 %po_v, i32 %ohb)
  %swap  = icmp slt i32 %cd, 0
  br i1 %swap, label %ins_swp, label %ins_nxt

ins_swp:
  store i32 %cur, ptr %pom, align 4
  br label %ins_nxt

ins_nxt:
  %cur_n = phi i32 [ %cur, %ins_bd ], [ %om, %ins_swp ]
  %mn    = add i32 %m, 1
  br label %ins_lp

ins_done:
  %pon = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %n64
  store i32 %cur, ptr %pon, align 4
  %nn  = add i32 %n, 1
  br label %rf_lp

pick:
  %hp = icmp sgt i32 %npast, 0
  %hf = icmp sgt i32 %nfut, 0
  %both_b = and i1 %hp, %hf
  br i1 %both_b, label %pick_both, label %chk_p2

pick_both:
  %npm1  = sub i32 %npast, 1
  %npm1_64 = zext i32 %npm1 to i64
  %np_64   = zext i32 %npast to i64
  %pb0 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %npm1_64
  %pb1 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %np_64
  %rb0 = load i32, ptr %pb0, align 4
  %rb1 = load i32, ptr %pb1, align 4
  store i32 %rb0, ptr %out_r0, align 4
  store i32 %rb1, ptr %out_r1, align 4
  store i32 1, ptr %out_both, align 4
  ret void

chk_p2:
  %ge2 = icmp sge i32 %npast, 2
  br i1 %ge2, label %pick_p2, label %pick_f2

pick_p2:
  %pp1 = sub i32 %npast, 1
  %pp2 = sub i32 %npast, 2
  %pp1_64 = zext i32 %pp1 to i64
  %pp2_64 = zext i32 %pp2 to i64
  %qp0 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %pp1_64
  %qp1 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 %pp2_64
  %rp0 = load i32, ptr %qp0, align 4
  %rp1 = load i32, ptr %qp1, align 4
  store i32 %rp0, ptr %out_r0, align 4
  store i32 %rp1, ptr %out_r1, align 4
  store i32 0, ptr %out_both, align 4
  ret void

pick_f2:
  %pf0 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 0
  %pf1 = getelementptr inbounds [7 x i32], ptr %order, i64 0, i64 1
  %rf0 = load i32, ptr %pf0, align 4
  %rf1 = load i32, ptr %pf1, align 4
  store i32 %rf0, ptr %out_r0, align 4
  store i32 %rf1, ptr %out_r1, align 4
  store i32 0, ptr %out_both, align 4
  ret void
}

define internal i32 @avm_tip_tmv2_proj(i32 %v, i32 %num, i32 %den) alwaysinline {
entry:
  %d0  = call i32 @llvm.smax.i32(i32 %den, i32 0)
  %d1  = call i32 @llvm.smin.i32(i32 %d0, i32 31)
  %d64 = zext i32 %d1 to i64
  %pdv = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %d64
  %dv  = load i32, ptr %pdv, align 4
  %fr  = mul i32 %num, %dv
  %pr  = mul i32 %v, %fr
  %sg  = ashr i32 %pr, 31
  %s0  = add i32 %pr, 8192
  %s1  = add i32 %s0, %sg
  %s2  = ashr i32 %s1, 14
  %c0  = call i32 @llvm.smax.i32(i32 %s2, i32 -2047)
  %c1  = call i32 @llvm.smin.i32(i32 %c0, i32 2047)
  ret i32 %c1
}

define internal i32 @avm_tip_scale_tmv(i32 %v, i32 %sf) alwaysinline {
entry:
  %pr  = mul i32 %v, %sf
  %neg = icmp slt i32 %pr, 0
  %ni  = zext i1 %neg to i32
  %s0  = add i32 %pr, 8192
  %s1  = sub i32 %s0, %ni
  %s2  = ashr i32 %s1, 14
  %c0  = call i32 @llvm.smax.i32(i32 %s2, i32 -65535)
  %c1  = call i32 @llvm.smin.i32(i32 %c0, i32 65535)
  ret i32 %c1
}

define internal void @avm_tip_postproc_proj(ptr %ictx, i32 %tip_delta, i32 %hole_fill, i32 %step) {
entry:
  %p_rp  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  %rp    = load ptr, ptr %p_rp, align 8
  %iw8   = load i32, ptr %p_iw8, align 4
  %ih8   = load i32, ptr %p_ih8, align 4
  %ok0   = icmp ne ptr %rp, null
  %ok1   = icmp sgt i32 %iw8, 0
  %ok2   = icmp sgt i32 %ih8, 0
  %ok01  = and i1 %ok0, %ok1
  %ok    = and i1 %ok01, %ok2
  br i1 %ok, label %proj_y, label %ret_pp

ret_pp:
  ret void

proj_y:
  %y = phi i32 [ 0, %entry ], [ %yn, %proj_yn ]
  %yc = icmp slt i32 %y, %ih8
  br i1 %yc, label %proj_x, label %chk_hf

proj_x:
  %x = phi i32 [ 0, %proj_y ], [ %xn, %proj_xn ]
  %xc = icmp slt i32 %x, %iw8
  br i1 %xc, label %proj_bd, label %proj_yn

proj_bd:
  %o0 = mul i32 %y, %iw8
  %o1 = add i32 %o0, %x
  %ob = shl i32 %o1, 3
  %o64 = zext i32 %ob to i64
  %pe  = getelementptr inbounds i8, ptr %rp, i64 %o64
  %prd = getelementptr inbounds i8, ptr %pe, i64 4
  %pvl = getelementptr inbounds i8, ptr %pe, i64 5
  %rd8 = load i8, ptr %prd, align 1
  %vl8 = load i8, ptr %pvl, align 1
  %td8 = trunc i32 %tip_delta to i8
  store i8 %td8, ptr %prd, align 1
  %isv = icmp ne i8 %vl8, 0
  br i1 %isv, label %proj_sc, label %proj_xn

proj_sc:
  %rd32 = zext i8 %rd8 to i32
  %px16 = getelementptr inbounds i16, ptr %pe, i64 1
  %vy16 = load i16, ptr %pe, align 2
  %vx16 = load i16, ptr %px16, align 2
  %vy32 = sext i16 %vy16 to i32
  %vx32 = sext i16 %vx16 to i32
  %ny32 = call i32 @avm_tip_tmv2_proj(i32 %vy32, i32 %tip_delta, i32 %rd32)
  %nx32 = call i32 @avm_tip_tmv2_proj(i32 %vx32, i32 %tip_delta, i32 %rd32)
  %ny16 = trunc i32 %ny32 to i16
  %nx16 = trunc i32 %nx32 to i16
  store i16 %ny16, ptr %pe, align 2
  store i16 %nx16, ptr %px16, align 2
  br label %proj_xn

proj_xn:
  %xn = add i32 %x, %step
  br label %proj_x

proj_yn:
  %yn = add i32 %y, %step
  br label %proj_y

chk_hf:
  %do_hf = icmp ne i32 %hole_fill, 0
  br i1 %do_hf, label %hf_init, label %chk_gap

hf_init:
  %sbsz8 = shl i32 8, 0
  %sb8_s = mul i32 8, %step
  %sb_m1 = sub i32 %sb8_s, 1
  %sb_nm = xor i32 %sb_m1, -1
  br label %hf_sx

hf_sx:
  %hsx = phi i32 [ 0, %hf_init ], [ %hsxn, %hf_sxn ]
  %hsx_c = icmp slt i32 %hsx, %iw8
  br i1 %hsx_c, label %hf_y, label %sm_init

hf_y:
  %hy = phi i32 [ 0, %hf_sx ], [ %hyn, %hf_yn ]
  %hy_c = icmp slt i32 %hy, %ih8
  br i1 %hy_c, label %hf_yb, label %hf_sxn

hf_yb:
  %hrem = sub i32 %iw8, %hsx
  %hxend = call i32 @llvm.smin.i32(i32 %hrem, i32 %sb8_s)
  %hyst  = and i32 %hy, %sb_nm
  %hyep  = add i32 %hyst, %sb8_s
  %hyend = call i32 @llvm.smin.i32(i32 %hyep, i32 %ih8)
  br label %hf_x

hf_x:
  %hx = phi i32 [ 0, %hf_yb ], [ %hxn, %hf_xn ]
  %hx_c = icmp slt i32 %hx, %hxend
  br i1 %hx_c, label %hf_xb, label %hf_yn

hf_xb:
  %gx = add i32 %hsx, %hx
  %ho0 = mul i32 %hy, %iw8
  %ho1 = add i32 %ho0, %gx
  %hob = shl i32 %ho1, 3
  %ho64 = zext i32 %hob to i64
  %hpe = getelementptr inbounds i8, ptr %rp, i64 %ho64
  %hpv = getelementptr inbounds i8, ptr %hpe, i64 5
  %hvl = load i8, ptr %hpv, align 1
  %h_ok = icmp ne i8 %hvl, 0
  br i1 %h_ok, label %hf_copy, label %hf_xn

hf_copy:
  %hmv32 = load i32, ptr %hpe, align 4
  %hxm = sub i32 %hx, %step
  %ok_l = icmp sge i32 %hxm, 0
  br i1 %ok_l, label %hf_l, label %hf_cr

hf_l:
  %ol0 = sub i32 %ho1, %step
  %olb = shl i32 %ol0, 3
  %ol64 = zext i32 %olb to i64
  %pel = getelementptr inbounds i8, ptr %rp, i64 %ol64
  %pvl_l = getelementptr inbounds i8, ptr %pel, i64 5
  %vl_l = load i8, ptr %pvl_l, align 1
  %zl_l = icmp eq i8 %vl_l, 0
  br i1 %zl_l, label %hf_wl, label %hf_cr
hf_wl:
  store i32 %hmv32, ptr %pel, align 4
  store i8 1, ptr %pvl_l, align 1
  br label %hf_cr

hf_cr:
  %hxp = add i32 %hx, %step
  %ok_r = icmp slt i32 %hxp, %hxend
  br i1 %ok_r, label %hf_r, label %hf_cu
hf_r:
  %or0 = add i32 %ho1, %step
  %orb = shl i32 %or0, 3
  %or64 = zext i32 %orb to i64
  %per = getelementptr inbounds i8, ptr %rp, i64 %or64
  %pvl_r = getelementptr inbounds i8, ptr %per, i64 5
  %vl_r = load i8, ptr %pvl_r, align 1
  %zl_r = icmp eq i8 %vl_r, 0
  br i1 %zl_r, label %hf_wr, label %hf_cu
hf_wr:
  store i32 %hmv32, ptr %per, align 4
  store i8 1, ptr %pvl_r, align 1
  br label %hf_cu

hf_cu:
  %hym = sub i32 %hy, %step
  %ok_u = icmp sge i32 %hym, %hyst
  br i1 %ok_u, label %hf_u, label %hf_cd
hf_u:
  %ou0 = mul i32 %hym, %iw8
  %ou1 = add i32 %ou0, %gx
  %oub = shl i32 %ou1, 3
  %ou64 = zext i32 %oub to i64
  %peu = getelementptr inbounds i8, ptr %rp, i64 %ou64
  %pvl_u = getelementptr inbounds i8, ptr %peu, i64 5
  %vl_u = load i8, ptr %pvl_u, align 1
  %zl_u = icmp eq i8 %vl_u, 0
  br i1 %zl_u, label %hf_wu, label %hf_cd
hf_wu:
  store i32 %hmv32, ptr %peu, align 4
  store i8 1, ptr %pvl_u, align 1
  br label %hf_cd

hf_cd:
  %hyp = add i32 %hy, %step
  %ok_d = icmp slt i32 %hyp, %hyend
  br i1 %ok_d, label %hf_d, label %hf_xn
hf_d:
  %od0 = mul i32 %hyp, %iw8
  %od1 = add i32 %od0, %gx
  %odb = shl i32 %od1, 3
  %od64 = zext i32 %odb to i64
  %ped = getelementptr inbounds i8, ptr %rp, i64 %od64
  %pvl_d = getelementptr inbounds i8, ptr %ped, i64 5
  %vl_d = load i8, ptr %pvl_d, align 1
  %zl_d = icmp eq i8 %vl_d, 0
  br i1 %zl_d, label %hf_wd, label %hf_xn
hf_wd:
  store i32 %hmv32, ptr %ped, align 4
  store i8 1, ptr %pvl_d, align 1
  br label %hf_xn

hf_xn:
  %hxn = add i32 %hx, %step
  br label %hf_x
hf_yn:
  %hyn = add i32 %hy, %step
  br label %hf_y
hf_sxn:
  %hsxn = add i32 %hsx, %sb8_s
  br label %hf_sx

sm_init:
  %sm_y_buf = alloca [32 x i32], align 4
  %sm_x_buf = alloca [32 x i32], align 4
  %sm_v_buf = alloca [32 x i8], align 1
  br label %sm_sx

sm_sx:
  %ssx = phi i32 [ 0, %sm_init ], [ %ssxn, %sm_last_done ]
  %ssx_c = icmp slt i32 %ssx, %iw8
  br i1 %ssx_c, label %sm_y, label %chk_gap

sm_y:
  %sy = phi i32 [ 0, %sm_sx ], [ %syn, %sm_yn ]
  %sy_prev = phi i32 [ -1, %sm_sx ], [ %sy, %sm_yn ]
  %sy_c = icmp slt i32 %sy, %ih8
  %srem = sub i32 %iw8, %ssx
  %sxend = call i32 @llvm.smin.i32(i32 %srem, i32 %sb8_s)
  br i1 %sy_c, label %sm_yb, label %sm_last

sm_yb:
  %syst  = and i32 %sy, %sb_nm
  %syep  = add i32 %syst, %sb8_s
  %syend = call i32 @llvm.smin.i32(i32 %syep, i32 %ih8)
  br label %sm_x

sm_x:
  %sx = phi i32 [ 0, %sm_yb ], [ %sxn, %sm_x_st ]
  %sx_c = icmp slt i32 %sx, %sxend
  br i1 %sx_c, label %sm_xb, label %sm_yn

sm_xb:
  %sgx = add i32 %ssx, %sx
  %so0 = mul i32 %sy, %iw8
  %so1 = add i32 %so0, %sgx
  ; Accumulate 5-tap neighborhood (0,0), (-step,0), (+step,0), (0,-step), (0,+step)
  %sob = shl i32 %so1, 3
  %so64 = zext i32 %sob to i64
  %spe = getelementptr inbounds i8, ptr %rp, i64 %so64
  %spv = getelementptr inbounds i8, ptr %spe, i64 5
  %sv0 = load i8, ptr %spv, align 1
  %sv0_b = icmp ne i8 %sv0, 0
  br i1 %sv0_b, label %sm_a0, label %sm_c1
sm_a0:
  %spx0 = getelementptr inbounds i16, ptr %spe, i64 1
  %sy0_16 = load i16, ptr %spe, align 2
  %sx0_16 = load i16, ptr %spx0, align 2
  %sy0_32 = sext i16 %sy0_16 to i32
  %sx0_32 = sext i16 %sx0_16 to i32
  br label %sm_c1
sm_c1:
  %ay0 = phi i32 [ 0, %sm_xb ], [ %sy0_32, %sm_a0 ]
  %ax0 = phi i32 [ 0, %sm_xb ], [ %sx0_32, %sm_a0 ]
  %an0 = phi i32 [ 0, %sm_xb ], [ 1, %sm_a0 ]
  %sxm = sub i32 %sx, %step
  %sm_okl = icmp sge i32 %sxm, 0
  br i1 %sm_okl, label %sm_l, label %sm_c2
sm_l:
  %sol0 = sub i32 %so1, %step
  %solb = shl i32 %sol0, 3
  %sol64 = zext i32 %solb to i64
  %spel = getelementptr inbounds i8, ptr %rp, i64 %sol64
  %spvl = getelementptr inbounds i8, ptr %spel, i64 5
  %svl = load i8, ptr %spvl, align 1
  %svl_b = icmp ne i8 %svl, 0
  br i1 %svl_b, label %sm_al, label %sm_c2
sm_al:
  %spxl = getelementptr inbounds i16, ptr %spel, i64 1
  %syl16 = load i16, ptr %spel, align 2
  %sxl16 = load i16, ptr %spxl, align 2
  %syl32 = sext i16 %syl16 to i32
  %sxl32 = sext i16 %sxl16 to i32
  %ayl = add i32 %ay0, %syl32
  %axl = add i32 %ax0, %sxl32
  %anl = add i32 %an0, 1
  br label %sm_c2
sm_c2:
  %ay1 = phi i32 [ %ay0, %sm_c1 ], [ %ay0, %sm_l ], [ %ayl, %sm_al ]
  %ax1 = phi i32 [ %ax0, %sm_c1 ], [ %ax0, %sm_l ], [ %axl, %sm_al ]
  %an1 = phi i32 [ %an0, %sm_c1 ], [ %an0, %sm_l ], [ %anl, %sm_al ]
  %sxp = add i32 %sx, %step
  %sm_okr = icmp slt i32 %sxp, %sxend
  br i1 %sm_okr, label %sm_r, label %sm_c3
sm_r:
  %sor0 = add i32 %so1, %step
  %sorb = shl i32 %sor0, 3
  %sor64 = zext i32 %sorb to i64
  %sper = getelementptr inbounds i8, ptr %rp, i64 %sor64
  %spvr = getelementptr inbounds i8, ptr %sper, i64 5
  %svr = load i8, ptr %spvr, align 1
  %svr_b = icmp ne i8 %svr, 0
  br i1 %svr_b, label %sm_ar, label %sm_c3
sm_ar:
  %spxr = getelementptr inbounds i16, ptr %sper, i64 1
  %syr16 = load i16, ptr %sper, align 2
  %sxr16 = load i16, ptr %spxr, align 2
  %syr32 = sext i16 %syr16 to i32
  %sxr32 = sext i16 %sxr16 to i32
  %ayr = add i32 %ay1, %syr32
  %axr = add i32 %ax1, %sxr32
  %anr = add i32 %an1, 1
  br label %sm_c3
sm_c3:
  %ay2 = phi i32 [ %ay1, %sm_c2 ], [ %ay1, %sm_r ], [ %ayr, %sm_ar ]
  %ax2 = phi i32 [ %ax1, %sm_c2 ], [ %ax1, %sm_r ], [ %axr, %sm_ar ]
  %an2 = phi i32 [ %an1, %sm_c2 ], [ %an1, %sm_r ], [ %anr, %sm_ar ]
  %sym = sub i32 %sy, %step
  %sm_oku = icmp sge i32 %sym, %syst
  br i1 %sm_oku, label %sm_u, label %sm_c4
sm_u:
  %sou0 = mul i32 %sym, %iw8
  %sou1 = add i32 %sou0, %sgx
  %soub = shl i32 %sou1, 3
  %sou64 = zext i32 %soub to i64
  %speu = getelementptr inbounds i8, ptr %rp, i64 %sou64
  %spvu = getelementptr inbounds i8, ptr %speu, i64 5
  %svu = load i8, ptr %spvu, align 1
  %svu_b = icmp ne i8 %svu, 0
  br i1 %svu_b, label %sm_au, label %sm_c4
sm_au:
  %spxu = getelementptr inbounds i16, ptr %speu, i64 1
  %syu16 = load i16, ptr %speu, align 2
  %sxu16 = load i16, ptr %spxu, align 2
  %syu32 = sext i16 %syu16 to i32
  %sxu32 = sext i16 %sxu16 to i32
  %ayu = add i32 %ay2, %syu32
  %axu = add i32 %ax2, %sxu32
  %anu = add i32 %an2, 1
  br label %sm_c4
sm_c4:
  %ay3 = phi i32 [ %ay2, %sm_c3 ], [ %ay2, %sm_u ], [ %ayu, %sm_au ]
  %ax3 = phi i32 [ %ax2, %sm_c3 ], [ %ax2, %sm_u ], [ %axu, %sm_au ]
  %an3 = phi i32 [ %an2, %sm_c3 ], [ %an2, %sm_u ], [ %anu, %sm_au ]
  %syp = add i32 %sy, %step
  %sm_okd = icmp slt i32 %syp, %syend
  br i1 %sm_okd, label %sm_d, label %sm_wr_prev
sm_d:
  %sod0 = mul i32 %syp, %iw8
  %sod1 = add i32 %sod0, %sgx
  %sodb = shl i32 %sod1, 3
  %sod64 = zext i32 %sodb to i64
  %sped = getelementptr inbounds i8, ptr %rp, i64 %sod64
  %spvd = getelementptr inbounds i8, ptr %sped, i64 5
  %svd = load i8, ptr %spvd, align 1
  %svd_b = icmp ne i8 %svd, 0
  br i1 %svd_b, label %sm_ad, label %sm_wr_prev
sm_ad:
  %spxd = getelementptr inbounds i16, ptr %sped, i64 1
  %syd16 = load i16, ptr %sped, align 2
  %sxd16 = load i16, ptr %spxd, align 2
  %syd32 = sext i16 %syd16 to i32
  %sxd32 = sext i16 %sxd16 to i32
  %ayd = add i32 %ay3, %syd32
  %axd = add i32 %ax3, %sxd32
  %and_ = add i32 %an3, 1
  br label %sm_wr_prev
sm_wr_prev:
  %ay_f = phi i32 [ %ay3, %sm_c4 ], [ %ay3, %sm_d ], [ %ayd, %sm_ad ]
  %ax_f = phi i32 [ %ax3, %sm_c4 ], [ %ax3, %sm_d ], [ %axd, %sm_ad ]
  %an_f = phi i32 [ %an3, %sm_c4 ], [ %an3, %sm_d ], [ %and_, %sm_ad ]
  %has_prev = icmp sge i32 %sy_prev, 0
  %sx64 = zext i32 %sx to i64
  br i1 %has_prev, label %sm_flush_p, label %sm_comp
sm_flush_p:
  %p_my_b = getelementptr inbounds [32 x i32], ptr %sm_y_buf, i64 0, i64 %sx64
  %p_mx_b = getelementptr inbounds [32 x i32], ptr %sm_x_buf, i64 0, i64 %sx64
  %p_mv_b = getelementptr inbounds [32 x i8], ptr %sm_v_buf, i64 0, i64 %sx64
  %w_my = load i32, ptr %p_my_b, align 4
  %w_mx = load i32, ptr %p_mx_b, align 4
  %w_mv = load i8, ptr %p_mv_b, align 1
  %po_p0 = mul i32 %sy_prev, %iw8
  %po_p1 = add i32 %po_p0, %sgx
  %po_pb = shl i32 %po_p1, 3
  %po_p64 = zext i32 %po_pb to i64
  %pe_p = getelementptr inbounds i8, ptr %rp, i64 %po_p64
  %pe_px = getelementptr inbounds i16, ptr %pe_p, i64 1
  %pe_pv = getelementptr inbounds i8, ptr %pe_p, i64 5
  %w_my16 = trunc i32 %w_my to i16
  %w_mx16 = trunc i32 %w_mx to i16
  store i16 %w_my16, ptr %pe_p, align 2
  store i16 %w_mx16, ptr %pe_px, align 2
  store i8 %w_mv, ptr %pe_pv, align 1
  br label %sm_comp

sm_comp:
  %has_sn = icmp sgt i32 %an_f, 0
  %p_sy_s = getelementptr inbounds [32 x i32], ptr %sm_y_buf, i64 0, i64 %sx64
  %p_sx_s = getelementptr inbounds [32 x i32], ptr %sm_x_buf, i64 0, i64 %sx64
  %p_sv_s = getelementptr inbounds [32 x i8], ptr %sm_v_buf, i64 0, i64 %sx64
  br i1 %has_sn, label %sm_div, label %sm_inv

sm_div:
  %an_m1 = sub i32 %an_f, 1
  %an64  = zext i32 %an_m1 to i64
  %pidv  = getelementptr inbounds [5 x i32], ptr @avm_tip_idiv, i64 0, i64 %an64
  %idv   = load i32, ptr %pidv, align 4
  %my_m  = mul i32 %ay_f, %idv
  %my_n  = icmp slt i32 %ay_f, 0
  %my_ni = zext i1 %my_n to i32
  %my_a0 = add i32 %my_m, 32768
  %my_a1 = sub i32 %my_a0, %my_ni
  %my_o  = ashr i32 %my_a1, 16
  %mx_m  = mul i32 %ax_f, %idv
  %mx_n  = icmp slt i32 %ax_f, 0
  %mx_ni = zext i1 %mx_n to i32
  %mx_a0 = add i32 %mx_m, 32768
  %mx_a1 = sub i32 %mx_a0, %mx_ni
  %mx_o  = ashr i32 %mx_a1, 16
  store i32 %my_o, ptr %p_sy_s, align 4
  store i32 %mx_o, ptr %p_sx_s, align 4
  store i8 1, ptr %p_sv_s, align 1
  br label %sm_x_st

sm_inv:
  store i32 0, ptr %p_sy_s, align 4
  store i32 0, ptr %p_sx_s, align 4
  store i8 0, ptr %p_sv_s, align 1
  br label %sm_x_st

sm_x_st:
  %sxn = add i32 %sx, %step
  br label %sm_x
sm_yn:
  %syn = add i32 %sy, %step
  br label %sm_y

sm_last:
  %has_lp = icmp sge i32 %sy_prev, 0
  br i1 %has_lp, label %sm_lx, label %sm_last_done
sm_lx:
  %lsx = phi i32 [ 0, %sm_last ], [ %lsxn, %sm_lxb ]
  %lsx_c = icmp slt i32 %lsx, %sxend
  br i1 %lsx_c, label %sm_lxb, label %sm_last_done
sm_lxb:
  %lsx64 = zext i32 %lsx to i64
  %lsgx = add i32 %ssx, %lsx
  %l_my_b = getelementptr inbounds [32 x i32], ptr %sm_y_buf, i64 0, i64 %lsx64
  %l_mx_b = getelementptr inbounds [32 x i32], ptr %sm_x_buf, i64 0, i64 %lsx64
  %l_mv_b = getelementptr inbounds [32 x i8], ptr %sm_v_buf, i64 0, i64 %lsx64
  %l_my = load i32, ptr %l_my_b, align 4
  %l_mx = load i32, ptr %l_mx_b, align 4
  %l_mv = load i8, ptr %l_mv_b, align 1
  %lo_p0 = mul i32 %sy_prev, %iw8
  %lo_p1 = add i32 %lo_p0, %lsgx
  %lo_pb = shl i32 %lo_p1, 3
  %lo_p64 = zext i32 %lo_pb to i64
  %le_p = getelementptr inbounds i8, ptr %rp, i64 %lo_p64
  %le_px = getelementptr inbounds i16, ptr %le_p, i64 1
  %le_pv = getelementptr inbounds i8, ptr %le_p, i64 5
  %l_my16 = trunc i32 %l_my to i16
  %l_mx16 = trunc i32 %l_mx to i16
  store i16 %l_my16, ptr %le_p, align 2
  store i16 %l_mx16, ptr %le_px, align 2
  store i8 %l_mv, ptr %le_pv, align 1
  %lsxn = add i32 %lsx, %step
  br label %sm_lx
sm_last_done:
  %ssxn = add i32 %ssx, %sb8_s
  br label %sm_sx

chk_gap:
  ret void
}

define internal i32 @avm_v15_tip_recon_frame(ptr %ictx, ptr %core, i32 %fh16, i32 %fh30, i32 %sb_mi) {
entry:
  %r0_p   = alloca i32, align 4
  %r1_p   = alloca i32, align 4
  %both_p = alloca i32, align 4
  call void @avm_find_tip_ref_frames(ptr %ictx, ptr %r0_p, ptr %r1_p, ptr %both_p)
  %r0   = load i32, ptr %r0_p, align 4
  %r1   = load i32, ptr %r1_p, align 4
  %both = load i32, ptr %both_p, align 4
  %r0_64 = zext i32 %r0 to i64
  %r1_64 = zext i32 %r1 to i64
  %psl0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %r0_64
  %psl1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %r1_64
  %sl0  = load i32, ptr %psl0, align 4
  %sl1  = load i32, ptr %psl1, align 4
  %sl0_64 = zext i32 %sl0 to i64
  %sl1_64 = zext i32 %sl1 to i64
  %ppoc0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %sl0_64
  %ppoc1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %sl1_64
  %poc0 = load i32, ptr %ppoc0, align 4
  %poc1 = load i32, ptr %ppoc1, align 4
  %p_oh  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %p_ohb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %cur_oh = load i32, ptr %p_oh, align 4
  %ohb    = load i32, ptr %p_ohb, align 4
  %is_both = icmp ne i32 %both, 0
  %d2_a = select i1 %is_both, i32 %poc1, i32 %poc0
  %d2_b = select i1 %is_both, i32 %poc0, i32 %poc1
  %d2   = call i32 @avm_rel_dist(i32 %d2_a, i32 %d2_b, i32 %ohb)
  %ad2  = call i32 @llvm.abs.i32(i32 %d2, i1 false)
  %tdel = call i32 @llvm.smin.i32(i32 %ad2, i32 31)
  %tdel64 = zext i32 %tdel to i64
  %pdv  = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %tdel64
  %dv   = load i32, ptr %pdv, align 4
  %d1   = call i32 @avm_rel_dist(i32 %cur_oh, i32 %poc0, i32 %ohb)
  %ad1  = call i32 @llvm.abs.i32(i32 %d1, i1 false)
  %cd1  = call i32 @llvm.smin.i32(i32 %ad1, i32 31)
  %sf0p = mul i32 %cd1, %dv
  %d1_n = icmp slt i32 %d1, 0
  %d2_n = icmp slt i32 %d2, 0
  %neg0 = xor i1 %d1_n, %d2_n
  %sf0m = sub i32 0, %sf0p
  %sf0  = select i1 %neg0, i32 %sf0m, i32 %sf0p
  %d3   = call i32 @avm_rel_dist(i32 %cur_oh, i32 %poc1, i32 %ohb)
  %ad3  = call i32 @llvm.abs.i32(i32 %d3, i1 false)
  %cd3  = call i32 @llvm.smin.i32(i32 %ad3, i32 31)
  %sf1p = mul i32 %cd3, %dv
  %d3_n = icmp slt i32 %d3, 0
  %neg1 = xor i1 %d3_n, %d2_n
  %sf1m = sub i32 0, %sf1p
  %sf1  = select i1 %neg1, i32 %sf1m, i32 %sf1p

  %hf0  = lshr i32 %fh16, 2
  %hf   = and i32 %hf0, 1
  %wt0  = lshr i32 %fh16, 3
  %wt_i = and i32 %wt0, 7
  %wt64 = zext i32 %wt_i to i64
  %pwt  = getelementptr inbounds [8 x i32], ptr @avm_tip_wts, i64 0, i64 %wt64
  %cwp  = load i32, ptr %pwt, align 4
  %is_bi = icmp ne i32 %cwp, 16
  %flt0 = lshr i32 %fh16, 6
  %iflt = and i32 %flt0, 3

  %gmv_y0 = shl i32 %fh30, 16
  %gmv_y  = ashr i32 %gmv_y0, 16
  %gmv_x  = ashr i32 %fh30, 16

  %p_fw  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_fh  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_ys  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %p_uvs = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %p_yo  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %p_uo  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %p_vo  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %p_rp  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %p_iw8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %fw  = load i32, ptr %p_fw, align 4
  %fh_p = load i32, ptr %p_fh, align 4
  %mic = load i32, ptr %p_mic, align 4
  %mir = load i32, ptr %p_mir, align 4
  %ys  = load i32, ptr %p_ys, align 4
  %uvs = load i32, ptr %p_uvs, align 4
  %yo  = load ptr, ptr %p_yo, align 8
  %uo  = load ptr, ptr %p_uo, align 8
  %vo  = load ptr, ptr %p_vo, align 8
  %rp  = load ptr, ptr %p_rp, align 8
  %iw8 = load i32, ptr %p_iw8, align 4
  %bw_tot = shl i32 %mic, 2
  %bh_tot = shl i32 %mir, 2

  %p_r0y = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %sl0_64
  %p_r0u = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %sl0_64
  %p_r0v = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %sl0_64
  %r0y = load ptr, ptr %p_r0y, align 8
  %r0u = load ptr, ptr %p_r0u, align 8
  %r0v = load ptr, ptr %p_r0v, align 8
  %p_r1y = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %sl1_64
  %p_r1u = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %sl1_64
  %p_r1v = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %sl1_64
  %r1y_r = load ptr, ptr %p_r1y, align 8
  %r1u_r = load ptr, ptr %p_r1u, align 8
  %r1v_r = load ptr, ptr %p_r1v, align 8
  %r0_ok = icmp ne ptr %r0y, null
  br i1 %r0_ok, label %blk_init, label %ret_tip

ret_tip:
  ret i32 0

blk_init:
  %r1_ok = icmp ne ptr %r1y_r, null
  %use_r1 = and i1 %is_bi, %r1_ok
  %r1y = select i1 %use_r1, ptr %r1y_r, ptr %r0y
  %r1u = select i1 %use_r1, ptr %r1u_r, ptr %r0u
  %r1v = select i1 %use_r1, ptr %r1v_r, ptr %r0v
  %cwp_u = select i1 %use_r1, i32 %cwp, i32 16
  %p_rd0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %r0_64
  %p_rd1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 %r1_64
  %rd0 = load i32, ptr %p_rd0, align 4
  %rd1_r = load i32, ptr %p_rd1, align 4
  %rd1 = select i1 %is_both, i32 %rd1_r, i32 0
  %p_s16 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %p_s18 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s16 = load i32, ptr %p_s16, align 4
  %s18 = load i32, ptr %p_s18, align 4
  %trmv0 = lshr i32 %s18, 27
  %trmv = and i32 %trmv0, 1
  %trmv_b = icmp ne i32 %trmv, 0
  %is_sh = icmp eq i32 %iflt, 2
  %opfl_fl_b = and i1 %trmv_b, %is_sh
  %fl_b0 = zext i1 %opfl_fl_b to i32
  %sop0 = lshr i32 %s16, 26
  %sop1 = and i32 %sop0, 3
  %sop_b = icmp ne i32 %sop1, 0
  %fl_b1 = select i1 %sop_b, i32 2, i32 0
  %fl_b3 = select i1 %is_both, i32 8, i32 0
  %imb0 = lshr i32 %s18, 31
  %fl_b4 = shl i32 %imb0, 4
  %fl_if = shl i32 %iflt, 7
  %fl0 = or i32 %fl_b0, %fl_b1
  %fl1 = or i32 %fl0, %fl_b3
  %fl2 = or i32 %fl1, %fl_b4
  %fl3 = or i32 %fl2, 96
  %flags_pk = or i32 %fl3, %fl_if
  %p_tmig      = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %tmig        = load ptr, ptr %p_tmig, align 8
  %t_fhp7      = add i32 %fh_p, 7
  %t_fmir0     = lshr i32 %t_fhp7, 3
  %t_fmir      = shl i32 %t_fmir0, 1
  %t_mic64     = zext i32 %mic to i64
  %t_fmir64    = zext i32 %t_fmir to i64
  %t_mitot     = mul i64 %t_mic64, %t_fmir64
  %t_rmvo      = mul i64 %t_mitot, 14
  %t_rmig      = getelementptr inbounds i8, ptr %tmig, i64 %t_rmvo
  %p_trmv_ext  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  %t_rmv_ext   = load ptr, ptr %p_trmv_ext, align 8
  %t_use_re    = icmp ne ptr %t_rmv_ext, null
  %tip_rmvg    = select i1 %t_use_re, ptr %t_rmv_ext, ptr %t_rmig
  call void @avm_v15_tip_block_pred_8bit(ptr %r0y, ptr %r1y, i32 %ys, i32 %fw, i32 %fh_p, ptr %r0u, ptr %r1u, ptr %r0v, ptr %r1v, i32 %uvs, ptr %yo, i32 %ys, ptr %uo, ptr %vo, i32 %uvs, i32 0, i32 0, i32 %bw_tot, i32 %bh_tot, i32 %gmv_y, i32 %gmv_x, ptr %rp, ptr %tip_rmvg, i32 %iw8, i32 %sf0, i32 %sf1, i32 %cwp_u, i32 %flags_pk, i32 %rd0, i32 %rd1)
  %tip_apf0 = lshr i32 %fh16, 8
  %tip_apf1 = and i32 %tip_apf0, 1
  %tip_apf  = icmp ne i32 %tip_apf1, 0
  br label %tip_fill_mi

tip_fill_mi:
  %tip_spu0 = lshr i32 %fh16, 10
  %tip_spu1 = and i32 %tip_spu0, 1
  %tip_spu  = icmp ne i32 %tip_spu1, 0
  %tip_spu_eff = and i1 %tip_apf, %tip_spu
  %tip_sub_spu = select i1 %opfl_fl_b, i32 2, i32 4
  %tip_sub_mi  = select i1 %tip_spu_eff, i32 %tip_sub_spu, i32 %sb_mi
  %tip_fl_base = select i1 %tip_spu_eff, i32 1, i32 3
  %tip_r0_sh   = shl i32 %r0, 2
  %tip_ref_bits = select i1 %is_bi, i32 28, i32 %tip_r0_sh
  %tip_fl_rmv  = or i32 %tip_fl_base, 16384
  %tip_fl_v    = or i32 %tip_fl_rmv, %tip_ref_bits
  %tip_bw_s    = shl i32 %tip_sub_mi, 16
  %tip_bh_s    = shl i32 %tip_sub_mi, 24
  %tip_mi_0    = or i32 %tip_fl_v, %tip_bw_s
  %tip_mi_v    = or i32 %tip_mi_0, %tip_bh_s
  %tmi_tot     = mul i32 %mir, %mic
  br label %tip_mi_lp

tip_mi_lp:
  %tmi_i = phi i32 [ 0, %tip_fill_mi ], [ %tmi_n, %tip_mi_bd ]
  %tmi_d = icmp sge i32 %tmi_i, %tmi_tot
  br i1 %tmi_d, label %tip_ret_q, label %tip_mi_bd

tip_mi_bd:
  %tmi_o = shl i32 %tmi_i, 1
  %tmi_o64 = zext i32 %tmi_o to i64
  %p_tmi = getelementptr inbounds i32, ptr %tmig, i64 %tmi_o64
  store i32 %tip_mi_v, ptr %p_tmi, align 4
  %tmi_n = add nuw nsw i32 %tmi_i, 1
  br label %tip_mi_lp

tip_ret_q:
  %tip_spu_chk0 = lshr i32 %fh16, 10
  %tip_spu_chk1 = and i32 %tip_spu_chk0, 1
  %tip_spu_chk  = icmp ne i32 %tip_spu_chk1, 0
  %tip_uv_do    = and i1 %tip_apf, %tip_spu_chk
  br i1 %tip_uv_do, label %tip_uv_cap, label %tip_ret_q2
tip_uv_cap:
  %tip_uv_c = select i1 %opfl_fl_b, i32 2, i32 1
  call void @avm_mi_set_uv_subpu(ptr %ictx, i32 0, i32 0, i32 %mic, i32 %mir, i32 %tip_uv_c)
  br label %tip_ret_q2
tip_ret_q2:
  %p_tq0_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %sl0_64
  %p_tq1_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %sl1_64
  %tq0_r = load i32, ptr %p_tq0_r, align 4
  %tq1_r = load i32, ptr %p_tq1_r, align 4
  %tq_s_r = add i32 %tq0_r, %tq1_r
  %tq_a_r = add i32 %tq_s_r, 1
  %tq_avg_r = ashr i32 %tq_a_r, 1
  ret i32 %tq_avg_r
}

define i32 @avm_v15_dec_frame(ptr %ictx, ptr %tu, i64 %tu_len,
                              ptr %y_out, ptr %u_out, ptr %v_out,
                              i32 %y_stride, i32 %uv_stride,
                              ptr %w_out, ptr %h_out) {
entry:
  %br_o = alloca %BitReader, align 8
  %br   = alloca %BitReader, align 8
  %ot_p = alloca i32, align 4
  %pl_p = alloca i64, align 8
  %tl_p = alloca i32, align 4
  %fh   = alloca [40 x i32], align 4
  %msac = alloca %AvmMsac, align 8
  %pdir_cdf = alloca [264 x i16], align 4
  %lr_flt16  = alloca [320 x i8], align 16
  %lr_units  = alloca [12288 x i8], align 16
  %starts_sb = alloca [17 x i32], align 4
  %gmv_tmp   = alloca [49 x i32], align 4
  %seen_all  = alloca [8 x i32], align 4
  %cdef_str16 = alloca [16 x i8], align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pdir_cdf, ptr align 2 @avm_cdf_part_dir, i64 528, i1 false)
  %p_seq = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 0
  %p_sv  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 36
  call void @av2_br_init(ptr %br_o, ptr %tu, i64 %tu_len)
  %p_pos_o = getelementptr inbounds %BitReader, ptr %br_o, i32 0, i32 2
  %tot_bits = shl i64 %tu_len, 3
  br label %obu_loop

obu_loop:
  %bpos = load i64, ptr %p_pos_o, align 8
  %done = icmp uge i64 %bpos, %tot_bits
  br i1 %done, label %err_no_frame, label %obu_body

obu_body:
  %rc = call i32 @av2_spec_read_obu_hdr(ptr %br_o, ptr %ot_p, ptr %pl_p, ptr %tl_p)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %obu_chk, label %err_no_frame

obu_chk:
  %ot = load i32, ptr %ot_p, align 4
  %ps = load i64, ptr %pl_p, align 8
  %bpos_h = load i64, ptr %p_pos_o, align 8
  %po = lshr i64 %bpos_h, 3
  %pay = getelementptr inbounds i8, ptr %tu, i64 %po
  %pl_bits = shl i64 %ps, 3
  %next_bpos = add i64 %bpos_h, %pl_bits
  store i64 %next_bpos, ptr %p_pos_o, align 8
  %is_seq = icmp eq i32 %ot, 1
  br i1 %is_seq, label %do_seq, label %chk_frm

do_seq:
  call void @av2_br_init(ptr %br, ptr %pay, i64 %ps)
  %_sr = call i32 @avm_v15_parse_seq_hdr_exact(ptr %br, ptr %p_seq)
  %sr_ok = icmp eq i32 %_sr, 0
  br i1 %sr_ok, label %seq_ok, label %err_no_seq
seq_ok:
  store i32 1, ptr %p_sv, align 4
  br label %obu_loop

chk_frm:
  %is_k2 = icmp eq i32 %ot, 3
  %is_k3 = icmp eq i32 %ot, 4
  %is_k5 = icmp eq i32 %ot, 5
  %is_k6 = icmp eq i32 %ot, 6
  %is_reg = icmp eq i32 %ot, 7
  %is_k10 = icmp eq i32 %ot, 10
  %is_k13 = icmp eq i32 %ot, 13
  %is_k14 = icmp eq i32 %ot, 14
  %fk1 = or i1 %is_k2, %is_k3
  %fk2 = or i1 %fk1, %is_k5
  %fk3 = or i1 %fk2, %is_k6
  %fk4 = or i1 %fk3, %is_reg
  %fk5 = or i1 %fk4, %is_k10
  %fk6 = or i1 %fk5, %is_k13
  %is_f = or i1 %fk6, %is_k14
  br i1 %is_f, label %do_frame, label %chk_sef

chk_sef:
  %is_sef11 = icmp eq i32 %ot, 11
  %is_sef12 = icmp eq i32 %ot, 12
  %is_sef = or i1 %is_sef11, %is_sef12
  br i1 %is_sef, label %do_sef, label %obu_loop

do_sef:
  call void @av2_br_init(ptr %br, ptr %pay, i64 %ps)
  %_s_mf = call i32 @av2_br_read_uvlc(ptr %br)
  %_s_sh = call i32 @av2_br_read_uvlc(ptr %br)
  %p_s33_rf = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 33
  %s_rf_cnt = load i32, ptr %p_s33_rf, align 4
  %s_rf_gt1 = icmp sgt i32 %s_rf_cnt, 1
  br i1 %s_rf_gt1, label %sef_rd_idx, label %sef_idx_0
sef_rd_idx:
  %s_rf_m1  = sub i32 %s_rf_cnt, 1
  %s_rf_lz  = call i32 @llvm.ctlz.i32(i32 %s_rf_m1, i1 true)
  %s_rf_l2  = sub i32 32, %s_rf_lz
  %s_idx_r  = call i64 @av2_br_read_bits(ptr %br, i32 %s_rf_l2)
  br label %sef_have_idx
sef_idx_0:
  br label %sef_have_idx
sef_have_idx:
  %s_idx64_0 = phi i64 [ %s_idx_r, %sef_rd_idx ], [ 0, %sef_idx_0 ]
  %s_idx64 = and i64 %s_idx64_0, 7
  %p_sdoh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %s_idx64
  %sdoh = load i32, ptr %p_sdoh, align 4
  %p_scoh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 110
  store i32 %sdoh, ptr %p_scoh, align 4
  %p_sw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_sh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %sw = load i32, ptr %p_sw, align 4
  %sh_v = load i32, ptr %p_sh, align 4
  %sy_b32 = mul i32 %y_stride, %sh_v
  %sy_b64 = sext i32 %sy_b32 to i64
  %sh_p1 = add i32 %sh_v, 1
  %suvh = ashr i32 %sh_p1, 1
  %suv_b32 = mul i32 %uv_stride, %suvh
  %suv_b64 = sext i32 %suv_b32 to i64
  %p_sdvld = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %s_idx64
  %sdvld   = load i32, ptr %p_sdvld, align 4
  %sd_inv  = icmp eq i32 %sdvld, 0
  br i1 %sd_inv, label %err_no_frame, label %sef_chk_ptrs
sef_chk_ptrs:
  %p_sdy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %s_idx64
  %p_sdu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %s_idx64
  %p_sdv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %s_idx64
  %sdy = load ptr, ptr %p_sdy, align 8
  %sdu = load ptr, ptr %p_sdu, align 8
  %sdv = load ptr, ptr %p_sdv, align 8
  %sdy_n = icmp eq ptr %sdy, null
  %sdu_n = icmp eq ptr %sdu, null
  %sdv_n = icmp eq ptr %sdv, null
  %sd_n0 = or i1 %sdy_n, %sdu_n
  %sd_n1 = or i1 %sd_n0, %sdv_n
  br i1 %sd_n1, label %err_no_frame, label %sef_do_cp
sef_do_cp:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_out, ptr align 1 %sdy, i64 %sy_b64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %u_out, ptr align 1 %sdu, i64 %suv_b64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %v_out, ptr align 1 %sdv, i64 %suv_b64, i1 false)
  %shas_ow = icmp ne ptr %w_out, null
  br i1 %shas_ow, label %sef_ow, label %sef_oh_chk
sef_ow:
  store i32 %sw, ptr %w_out, align 4
  br label %sef_oh_chk
sef_oh_chk:
  %shas_oh = icmp ne ptr %h_out, null
  br i1 %shas_oh, label %sef_oh, label %sef_ret
sef_oh:
  store i32 %sh_v, ptr %h_out, align 4
  br label %sef_ret
sef_ret:
  ret i32 0

do_frame:
  %sv = load i32, ptr %p_sv, align 4
  %sv_z = icmp eq i32 %sv, 0
  br i1 %sv_z, label %err_no_seq, label %parse_fh

parse_fh:
  ; Count distinct order_hint valid DPB slots with NS_WIENER Y frame_filters_on (matches dav2d n_ref_frames LR count)
  %p_lrm_rd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 72
  %lrm_rd   = load i32, ptr %p_lrm_rd, align 4
  %seen_oh  = alloca [8 x i32], align 4
  br label %lrc_l
lrc_l:
  %lrs = phi i32 [ 0, %parse_fh ], [ %lrs_n, %lrc_next ]
  %lrc = phi i32 [ 0, %parse_fh ], [ %lrc_n, %lrc_next ]
  %lrd = icmp sge i32 %lrs, 8
  br i1 %lrd, label %lrc_done, label %lrc_b
lrc_b:
  %lrs64 = zext i32 %lrs to i64
  %p_lv  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %lrs64
  %lv_v  = load i32, ptr %p_lv, align 4
  %lm_sh = lshr i32 %lrm_rd, %lrs
  %lm_b  = and i32 %lm_sh, 1
  %l_ok0 = icmp ne i32 %lv_v, 0
  %l_ok1 = icmp ne i32 %lm_b, 0
  %l_ok  = and i1 %l_ok0, %l_ok1
  br i1 %l_ok, label %lrc_dup, label %lrc_next
lrc_dup:
  %p_loh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %lrs64
  %loh   = load i32, ptr %p_loh, align 4
  br label %lrc_dl
lrc_dl:
  %di = phi i32 [ 0, %lrc_dup ], [ %di_n, %lrc_dn ]
  %dd = icmp sge i32 %di, %lrc
  br i1 %dd, label %lrc_add, label %lrc_dc
lrc_dc:
  %di64 = zext i32 %di to i64
  %p_soh = getelementptr inbounds [8 x i32], ptr %seen_oh, i64 0, i64 %di64
  %soh_v = load i32, ptr %p_soh, align 4
  %is_dp = icmp eq i32 %soh_v, %loh
  br i1 %is_dp, label %lrc_next, label %lrc_dn
lrc_dn:
  %di_n = add nuw nsw i32 %di, 1
  br label %lrc_dl
lrc_add:
  %lrc64 = zext i32 %lrc to i64
  %p_aoh = getelementptr inbounds [8 x i32], ptr %seen_oh, i64 0, i64 %lrc64
  store i32 %loh, ptr %p_aoh, align 4
  %lrc_p1 = add nuw nsw i32 %lrc, 1
  br label %lrc_next
lrc_next:
  %lrc_n = phi i32 [ %lrc, %lrc_b ], [ %lrc, %lrc_dc ], [ %lrc_p1, %lrc_add ]
  %lrs_n = add nuw nsw i32 %lrs, 1
  br label %lrc_l
lrc_done:
  %ref_lr_cnt = call i32 @llvm.smin.i32(i32 %lrc, i32 7)
  ; Also count ALL distinct order_hint valid DPB slots for implicit global_motion n_ref_frames
  br label %nrc_l
nrc_l:
  %nrs = phi i32 [ 0, %lrc_done ], [ %nrs_n, %nrc_next ]
  %nrc = phi i32 [ 0, %lrc_done ], [ %nrc_n, %nrc_next ]
  %nrd = icmp sge i32 %nrs, 8
  br i1 %nrd, label %nrc_done, label %nrc_b
nrc_b:
  %nrs64 = zext i32 %nrs to i64
  %p_nv  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %nrs64
  %nv_v  = load i32, ptr %p_nv, align 4
  %nv_ok = icmp ne i32 %nv_v, 0
  br i1 %nv_ok, label %nrc_dup, label %nrc_next
nrc_dup:
  %p_noh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %nrs64
  %noh   = load i32, ptr %p_noh, align 4
  br label %nrc_dl
nrc_dl:
  %ndi = phi i32 [ 0, %nrc_dup ], [ %ndi_n, %nrc_dn ]
  %ndd = icmp sge i32 %ndi, %nrc
  br i1 %ndd, label %nrc_add, label %nrc_dc
nrc_dc:
  %ndi64 = zext i32 %ndi to i64
  %p_na  = getelementptr inbounds [8 x i32], ptr %seen_all, i64 0, i64 %ndi64
  %na_v  = load i32, ptr %p_na, align 4
  %na_dp = icmp eq i32 %na_v, %noh
  br i1 %na_dp, label %nrc_next, label %nrc_dn
nrc_dn:
  %ndi_n = add nuw nsw i32 %ndi, 1
  br label %nrc_dl
nrc_add:
  %nrc64 = zext i32 %nrc to i64
  %p_an  = getelementptr inbounds [8 x i32], ptr %seen_all, i64 0, i64 %nrc64
  store i32 %noh, ptr %p_an, align 4
  %nrc_p1 = add nuw nsw i32 %nrc, 1
  br label %nrc_next
nrc_next:
  %nrc_n = phi i32 [ %nrc, %nrc_b ], [ %nrc, %nrc_dc ], [ %nrc_p1, %nrc_add ]
  %nrs_n = add nuw nsw i32 %nrs, 1
  br label %nrc_l
nrc_done:
  %imp_nr_c = call i32 @llvm.smin.i32(i32 %nrc, i32 7)
  %imp_nr_s = shl i32 %imp_nr_c, 16
  %ref_cnt_pk = or i32 %ref_lr_cnt, %imp_nr_s
  %is_tip_o0 = icmp eq i32 %ot, 13
  %is_tip_o1 = icmp eq i32 %ot, 14
  %is_tip_ot = or i1 %is_tip_o0, %is_tip_o1
  br label %tip_pack_dpb

tip_pack_dpb:
  br label %tip_pk_lp
tip_pk_lp:
  %tpi  = phi i32 [ 0, %tip_pack_dpb ], [ %tpin, %tip_pk_lp ]
  %tpms = phi i32 [ 0, %tip_pack_dpb ], [ %tpms_n, %tip_pk_lp ]
  %tpi64 = zext i32 %tpi to i64
  %ptpv  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %tpi64
  %ptpo  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %tpi64
  %tpv   = load i32, ptr %ptpv, align 4
  %tpo   = load i32, ptr %ptpo, align 4
  %p_qoh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %tpi64
  %tpq   = load i32, ptr %p_qoh, align 4
  %tp_ok = icmp ne i32 %tpv, 0
  %tp_b  = shl i32 1, %tpi
  %tp_m  = select i1 %tp_ok, i32 %tp_b, i32 0
  %tpms_n = or i32 %tpms, %tp_m
  %tpip1 = add i32 %tpi, 1
  %tpip64 = zext i32 %tpip1 to i64
  %pg_oh = getelementptr inbounds [49 x i32], ptr %gmv_tmp, i64 0, i64 %tpip64
  store i32 %tpo, ptr %pg_oh, align 4
  %tpiq1 = add i32 %tpi, 9
  %tpiq64 = zext i32 %tpiq1 to i64
  %pg_q  = getelementptr inbounds [49 x i32], ptr %gmv_tmp, i64 0, i64 %tpiq64
  store i32 %tpq, ptr %pg_q, align 4
  %tpin  = add i32 %tpi, 1
  %tp_c  = icmp slt i32 %tpin, 8
  br i1 %tp_c, label %tip_pk_lp, label %tip_pk_done
tip_pk_done:
  %tp_tag = or i32 1414090752, %tpms_n
  store i32 %tp_tag, ptr %gmv_tmp, align 4
  br label %call_pfh

call_pfh:
  call void @av2_br_init(ptr %br, ptr %pay, i64 %ps)
  %p_ccso_hdr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 130, i64 0, i64 0
  %p_dpb_lrb  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 167, i64 0, i64 0
  %fr = call i32 @avm_v15_parse_frame_hdr_v4(ptr %br, ptr %p_seq, i32 %ot, ptr %fh, i32 %ref_cnt_pk, ptr %lr_flt16, ptr %gmv_tmp, ptr %p_ccso_hdr, ptr %cdef_str16, ptr %p_dpb_lrb)
  %f_ok = icmp eq i32 %fr, 0
  br i1 %f_ok, label %gmv_init_ctx, label %err_fh

gmv_init_ctx:
  %p_gty_d = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 0
  %p_gma_d = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 0
  br i1 %is_tip_ot, label %gmv_zero_tip, label %gmv_copy_norm
gmv_zero_tip:
  call void @llvm.memset.p0.i64(ptr align 4 %p_gty_d, i8 0, i64 28, i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 %p_gma_d, i8 0, i64 168, i1 false)
  br label %gmv_sh_lp
gmv_copy_norm:
  %p_gma_s = getelementptr inbounds [49 x i32], ptr %gmv_tmp, i64 0, i64 7
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p_gty_d, ptr align 4 %gmv_tmp, i64 28, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p_gma_d, ptr align 4 %p_gma_s, i64 168, i1 false)
  br label %gmv_sh_lp
gmv_sh_lp:
  %gsi = phi i32 [ 0, %gmv_zero_tip ], [ 0, %gmv_copy_norm ], [ %gsin, %gmv_sh_nxt ]
  %gsd = icmp sge i32 %gsi, 7
  br i1 %gsd, label %setup_frame, label %gmv_sh_bd
gmv_sh_bd:
  %gsi6 = zext i32 %gsi to i64
  %pgst = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 %gsi6
  %gstv = load i32, ptr %pgst, align 4
  %pgaf = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 93, i64 %gsi6
  %pgok = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %gsi6
  %gs_gt1 = icmp sgt i32 %gstv, 1
  br i1 %gs_gt1, label %gmv_sh_calc, label %gmv_sh_zero
gmv_sh_zero:
  store i32 0, ptr %pgaf, align 4
  store i32 0, ptr %pgok, align 4
  br label %gmv_sh_nxt
gmv_sh_calc:
  %gsmo = mul i32 %gsi, 6
  %gsmo6 = zext i32 %gsmo to i64
  %gsao = shl i32 %gsi, 2
  %gsao6 = zext i32 %gsao to i64
  %pgsm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %gsmo6
  %pgsa = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 92, i64 %gsao6
  %sh_rc = call i32 @avm_v15_get_shear_params(ptr %pgsm, ptr %pgsa, ptr %pgaf)
  %sh_ok0 = icmp eq i32 %sh_rc, 0
  %sh_ok  = zext i1 %sh_ok0 to i32
  store i32 %sh_ok, ptr %pgok, align 4
  br label %gmv_sh_nxt
gmv_sh_nxt:
  %gsin = add nuw nsw i32 %gsi, 1
  br label %gmv_sh_lp

setup_frame:
  %p_ft = getelementptr inbounds i32, ptr %fh, i64 3
  %p_fw = getelementptr inbounds i32, ptr %fh, i64 4
  %p_fh = getelementptr inbounds i32, ptr %fh, i64 5
  %p_sct = getelementptr inbounds i32, ptr %fh, i64 6
  %p_dc = getelementptr inbounds i32, ptr %fh, i64 8
  %p_pk = getelementptr inbounds i32, ptr %fh, i64 11
  %p_bq = getelementptr inbounds i32, ptr %fh, i64 12
  %p_toff = getelementptr inbounds i32, ptr %fh, i64 32
  %fw = load i32, ptr %p_fw, align 4
  %fh_v = load i32, ptr %p_fh, align 4
  %fh_sct = load i32, ptr %p_sct, align 4
  %ftype = load i32, ptr %p_ft, align 4
  %dis_cdf = load i32, ptr %p_dc, align 4
  %allow_upd = xor i32 %dis_cdf, 1
  %base_q = load i32, ptr %p_bq, align 4
  %toff = load i32, ptr %p_toff, align 4
  %packed = load i32, ptr %p_pk, align 4

  store i32 %fw, ptr %w_out, align 4
  store i32 %fh_v, ptr %h_out, align 4

  %p_slay = getelementptr inbounds i32, ptr %p_seq, i64 4
  %p_sbd  = getelementptr inbounds i32, ptr %p_seq, i64 6
  %slay   = load i32, ptr %p_slay, align 4
  %sbd    = load i32, ptr %p_sbd, align 4
  %u_lay  = icmp eq i32 %slay, 0
  %u_bd   = icmp eq i32 %sbd, 8
  %u_w0   = icmp sgt i32 %fw, 0
  %u_w1   = icmp sle i32 %fw, 4096
  %u_h0   = icmp sgt i32 %fh_v, 0
  %u_h1   = icmp sle i32 %fh_v, 4096
  %u_st   = icmp sge i32 %y_stride, %fw
  %fw64_u = sext i32 %fw to i64
  %fh64_u = sext i32 %fh_v to i64
  %area_u = mul i64 %fw64_u, %fh64_u
  %u_ar   = icmp sle i64 %area_u, 8912896
  %uc0 = and i1 %u_lay, %u_bd
  %uc1 = and i1 %u_w0, %u_w1
  %uc2 = and i1 %u_h0, %u_h1
  %uc3 = and i1 %u_st, %u_ar
  %uc4 = and i1 %uc0, %uc1
  %uc5 = and i1 %uc2, %uc3
  %uc_ok = and i1 %uc4, %uc5
  br i1 %uc_ok, label %dims_ok, label %err_unsup
dims_ok:

  ; Unpack fh[11]: rff(0..7) | prf(8..10) | cfc(11) | mvp(12..14) | sig_prf(15) | ifilt(16..18) | oh(20..31)
  %rff = and i32 %packed, 255
  %prf0 = lshr i32 %packed, 8
  %prf_hdr = and i32 %prf0, 7
  %cfc0 = lshr i32 %packed, 11
  %cfc = and i32 %cfc0, 1
  %mvp0 = lshr i32 %packed, 12
  %mvp = and i32 %mvp0, 7
  %prec = add i32 %mvp, 3
  %sp0 = lshr i32 %packed, 15
  %sig_prf = and i32 %sp0, 1
  %if0 = lshr i32 %packed, 16
  %ifilt = and i32 %if0, 7
  %imm0 = lshr i32 %packed, 19
  %show_imm = and i32 %imm0, 1
  %oh = lshr i32 %packed, 20
  %p_f33_si = getelementptr inbounds i32, ptr %fh, i64 34
  %show_imp = load i32, ptr %p_f33_si, align 4
  %p_coh_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 110
  store i32 %oh, ptr %p_coh_s, align 4

  ; Seq fields: oh_bits = seq[32], ref_frames = seq[33], def_max_drl_bits = (seq[16] >> 12) & 7
  ; Also stash frame opfl_refine_type (fh[25] bits 25..26) into seq[16] bits 28..29!
  %p_s16 = getelementptr inbounds i32, ptr %p_seq, i64 16
  %p_s32 = getelementptr inbounds i32, ptr %p_seq, i64 32
  %p_s33 = getelementptr inbounds i32, ptr %p_seq, i64 33
  %s16_v0 = load i32, ptr %p_s16, align 4
  %p_f25_op = getelementptr inbounds i32, ptr %fh, i64 25
  %f25_opv  = load i32, ptr %p_f25_op, align 4
  %fh_op0   = lshr i32 %f25_opv, 25
  %fh_op    = and i32 %fh_op0, 3
  %fh_op_sh = shl i32 %fh_op, 28
  %s16_clr  = and i32 %s16_v0, -805306369
  %s16_v    = or i32 %s16_clr, %fh_op_sh
  store i32 %s16_v, ptr %p_s16, align 4
  %ohb = load i32, ptr %p_s32, align 4
  %rfs = load i32, ptr %p_s33, align 4
  %mdrl0 = lshr i32 %s16_v, 12
  %mdrl_s = and i32 %mdrl0, 7
  %p_f37_md = getelementptr inbounds i32, ptr %fh, i64 37
  %f37_md_v = load i32, ptr %p_f37_md, align 4
  %f37_md_ok = icmp sgt i32 %f37_md_v, 0
  %mdrl  = select i1 %f37_md_ok, i32 %f37_md_v, i32 %mdrl_s

  %fw7_m = add i32 %fw, 7
  %mic0_m = lshr i32 %fw7_m, 3
  %mic = shl i32 %mic0_m, 1
  %fh7_m = add i32 %fh_v, 7
  %mir0_m = lshr i32 %fh7_m, 3
  %mir = shl i32 %mir0_m, 1
  %fh_pad_d = shl i32 %mir, 2
  %uvh_pad_d = shl i32 %mir, 1

  ; Store frame params into %ictx
  %f16 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 16
  %f17 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 17
  %f18 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 18
  %f19 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %f20 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %f21 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 21
  %f22 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %f23 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %f24 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %f25 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %f26 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %f27 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %f28 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 28
  %f29 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 29
  %f32 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %f33 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %f34 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %f37 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 37
  store i32 %ftype, ptr %f16, align 4
  store i32 %prec, ptr %f17, align 4
  store i32 %ifilt, ptr %f18, align 4
  store i32 %oh, ptr %f19, align 4
  store i32 %ohb, ptr %f20, align 4
  store i32 %mdrl, ptr %f21, align 4
  store i32 %fw, ptr %f22, align 4
  store i32 %fh_pad_d, ptr %f23, align 4
  store i32 %mir, ptr %f24, align 4
  store i32 %mic, ptr %f25, align 4
  store i32 %y_stride, ptr %f26, align 4
  store i32 %uv_stride, ptr %f27, align 4
  store i32 %allow_upd, ptr %f28, align 4
  store i32 %rfs, ptr %f29, align 4
  store ptr %y_out, ptr %f32, align 8
  store ptr %u_out, ptr %f33, align 8
  store ptr %v_out, ptr %f34, align 8
  %p_f29 = getelementptr inbounds i32, ptr %fh, i64 29
  %f29_v = load i32, ptr %p_f29, align 4
  %fh_rm0 = lshr i32 %f29_v, 8
  %fh_rm  = and i32 %fh_rm0, 1
  %fh_skm0 = lshr i32 %f29_v, 9
  %fh_skm  = and i32 %fh_skm0, 1
  %p_irm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 55
  %p_isk = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 67
  store i32 %fh_rm,  ptr %p_irm, align 4
  store i32 %fh_skm, ptr %p_isk, align 4
  store i32 %base_q, ptr %f37, align 4
  %p_f26_lr = getelementptr inbounds i32, ptr %fh, i64 26
  %p_f27_lr = getelementptr inbounds i32, ptr %fh, i64 27
  %p_f28_lr = getelementptr inbounds i32, ptr %fh, i64 28
  %lr_info  = load i32, ptr %p_f26_lr, align 4
  %lr_inf_u = load i32, ptr %p_f27_lr, align 4
  %lr_inf_v = load i32, ptr %p_f28_lr, align 4
  %lr_tu_t  = and i32 %lr_inf_u, 15
  %lr_tv_t  = and i32 %lr_inf_v, 15
  %lr_u_is2 = icmp eq i32 %lr_tu_t, 2
  %lr_v_is2 = icmp eq i32 %lr_tv_t, 2
  %lr_u_bit = select i1 %lr_u_is2, i32 65536, i32 0
  %lr_v_bit = select i1 %lr_v_is2, i32 131072, i32 0
  %lr_uuv0  = lshr i32 %lr_inf_u, 8
  %lr_uuv_v = and i32 %lr_uuv0, 15
  %lr_uuv_s = shl i32 %lr_uuv_v, 20
  %lr_uff0  = lshr i32 %lr_inf_u, 4
  %lr_uff1  = and i32 %lr_uff0, 1
  %lr_uff_s = shl i32 %lr_uff1, 18
  %lr_vff0  = lshr i32 %lr_inf_v, 4
  %lr_vff1  = and i32 %lr_vff0, 1
  %lr_vff_s = shl i32 %lr_vff1, 19
  %lr_pk0   = or i32 %lr_info, %lr_u_bit
  %lr_pk1   = or i32 %lr_pk0, %lr_v_bit
  %lr_pk2   = or i32 %lr_pk1, %lr_uuv_s
  %lr_pk3   = or i32 %lr_pk2, %lr_uff_s
  %lr_pk    = or i32 %lr_pk3, %lr_vff_s
  %p_lri_f  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 73
  %p_lru_f  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 74
  %p_lfp_f  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 112
  %p_lr_ftbl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 165, i64 0
  store i32 %lr_pk, ptr %p_lri_f, align 4
  store ptr %lr_units, ptr %p_lru_f, align 8
  store ptr %p_lr_ftbl, ptr %p_lfp_f, align 8

  ; Init core ctx (resets intra+txb CDFs & entropy/part ctx) + inter CDFs
  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  call void @avm_v15_core_ctx_init(ptr %core, i32 %base_q, i32 %allow_upd,
                                   i32 %fw, i32 %fh_pad_d, ptr %y_out, ptr %u_out, ptr %v_out)
  call void @avm_v15_set_sct(ptr %core, i32 %fh_sct)
  %p_s9 = getelementptr inbounds i32, ptr %p_seq, i64 9
  %sb_idx_raw = load i32, ptr %p_s9, align 4
  ; AV2 spec: 256x256 superblocks are disabled on intra (key) frames -> clamp to 128x128
  %sb_idx_cl = call i32 @llvm.smin.i32(i32 %sb_idx_raw, i32 1)
  %is_k_sb = icmp eq i32 %ftype, 0
  %sb_idx_f = select i1 %is_k_sb, i32 %sb_idx_cl, i32 %sb_idx_raw
  %sb_bsl_f = add i32 %sb_idx_f, 4
  %sb_mi_f = shl i32 16, %sb_idx_f
  %sb_msk_f = sub i32 %sb_mi_f, 1
  call void @avm_v15_set_sb_mask(ptr %core, i32 %sb_msk_f)
  %p_f15_dq = getelementptr inbounds i32, ptr %fh, i64 15
  %f15_dq_v = load i32, ptr %p_f15_dq, align 4
  call void @avm_v15_set_delta_q(ptr %core, i32 %f15_dq_v, i32 %base_q)
  %p_f14_qm = getelementptr inbounds i32, ptr %fh, i64 14
  %f14_qm_v = load i32, ptr %p_f14_qm, align 4
  call void @avm_v15_set_qm(ptr %core, i32 %f14_qm_v)
  %p_s16_cfl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  %s16_cfl_v = load i32, ptr %p_s16_cfl, align 4
  %seq_cfl0  = lshr i32 %s16_cfl_v, 20
  %seq_cfl_f = and i32 %seq_cfl0, 1
  call void @avm_v15_set_cfl(ptr %core, i32 %seq_cfl_f)
  %p_f30_tx = getelementptr inbounds i32, ptr %fh, i64 30
  %f30_tx_v = load i32, ptr %p_f30_tx, align 4
  %f30_tx_r = and i32 %f30_tx_v, 1
  call void @avm_v15_set_red_txtp(ptr %core, i32 %f30_tx_r)
  %fh_txm_v = and i32 %f29_v, 255
  call void @avm_v15_set_tx_mode(ptr %core, i32 %fh_txm_v)
  %p_f25_fw = getelementptr inbounds i32, ptr %fh, i64 25
  %f25_fwv  = load i32, ptr %p_f25_fw, align 4
  %fh_bw0   = lshr i32 %f25_fwv, 27
  %fh_bw1   = and i32 %fh_bw0, 1
  %fh_bw_s  = shl i32 %fh_bw1, 8
  %fh_wp0   = lshr i32 %f25_fwv, 28
  %fh_wp1   = and i32 %fh_wp0, 1
  %fh_wp_s  = shl i32 %fh_wp1, 9
  %fh_fmm_0 = lshr i32 %f29_v, 16
  %fh_fmm_1 = and i32 %fh_fmm_0, 31
  %fh_fmm_2 = or i32 %fh_fmm_1, %fh_bw_s
  %fh_fmm_3 = or i32 %fh_fmm_2, %fh_wp_s
  %p_fh39_sp = getelementptr inbounds i32, ptr %fh, i32 39
  %fh_sp_v = load i32, ptr %p_fh39_sp, align 4
  %fh_sp_nz = icmp ne i32 %fh_sp_v, 0
  %fh_sp_s = select i1 %fh_sp_nz, i32 1024, i32 0
  %fh_fmm_v = or i32 %fh_fmm_3, %fh_sp_s
  %p_fmm_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 82
  store i32 %fh_fmm_v, ptr %p_fmm_st, align 4
  %p_s23_uv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 23
  %s23_uv_v = load i32, ptr %p_s23_uv, align 4
  %uv_dq_s0 = shl i32 %s23_uv_v, 16
  %seq_uvdq = ashr i32 %uv_dq_s0, 24
  call void @avm_v15_set_uv_dq(ptr %core, i32 %seq_uvdq)
  %p_s18_ite = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_ite = load i32, ptr %p_s18_ite, align 4
  %ite_idtx0 = lshr i32 %s18_ite, 8
  %ite_idtx  = and i32 %ite_idtx0, 1
  %ite_fsc0  = lshr i32 %s18_ite, 9
  %ite_fsc1  = and i32 %ite_fsc0, 1
  %ite_fsc   = shl i32 %ite_fsc1, 2
  %ite_mrl0  = lshr i32 %s16_cfl_v, 21
  %ite_mrl1  = and i32 %ite_mrl0, 1
  %ite_mrl   = shl i32 %ite_mrl1, 1
  %ite_dip0  = lshr i32 %s16_cfl_v, 23
  %ite_dip1  = and i32 %ite_dip0, 1
  %ite_dip   = shl i32 %ite_dip1, 3
  %ite_ist0  = lshr i32 %s18_ite, 10
  %ite_ist1  = and i32 %ite_ist0, 7
  %ite_ist   = shl i32 %ite_ist1, 4
  %p_f16_tcq = getelementptr inbounds i32, ptr %fh, i64 16
  %f16_tcq   = load i32, ptr %p_f16_tcq, align 4
  %ite_tcq0  = and i32 %f16_tcq, 1
  %ite_tcq   = shl i32 %ite_tcq0, 7
  %ite_mh0   = lshr i32 %s16_cfl_v, 17
  %ite_mh1   = and i32 %ite_mh0, 1
  %ite_mh    = shl i32 %ite_mh1, 8
  %ite_ibp0  = lshr i32 %s16_cfl_v, 16
  %ite_ibp1  = and i32 %ite_ibp0, 1
  %ite_ibp   = shl i32 %ite_ibp1, 9
  %ite_ief0  = lshr i32 %s16_cfl_v, 22
  %ite_ief1  = and i32 %ite_ief0, 1
  %ite_ief   = shl i32 %ite_ief1, 10
  %ite_cnd0  = lshr i32 %s18_ite, 14
  %ite_cnd1  = and i32 %ite_cnd0, 1
  %ite_cnd   = shl i32 %ite_cnd1, 11
  %ite_cfd0  = lshr i32 %s16_cfl_v, 18
  %ite_cfd1  = and i32 %ite_cfd0, 3
  %ite_cfd3  = icmp eq i32 %ite_cfd1, 3
  %ite_cfd2  = select i1 %ite_cfd3, i32 0, i32 %ite_cfd1
  %ite_cfd   = shl i32 %ite_cfd2, 12
  %ite_pk0   = or i32 %ite_idtx, %ite_mrl
  %ite_pk1   = or i32 %ite_pk0, %ite_fsc
  %ite_pk2   = or i32 %ite_pk1, %ite_dip
  %ite_pk3   = or i32 %ite_pk2, %ite_ist
  %ite_pk4   = or i32 %ite_pk3, %ite_tcq
  %ite_pk5   = or i32 %ite_pk4, %ite_mh
  %ite_pk6   = or i32 %ite_pk5, %ite_ibp
  %ite_pk7   = or i32 %ite_pk6, %ite_ief
  %ite_pk8   = or i32 %ite_pk7, %ite_cnd
  %ite_pk9   = or i32 %ite_pk8, %ite_cfd
  %is_if_ite = icmp ne i32 %ftype, 0
  %ite_if_s  = select i1 %is_if_ite, i32 131072, i32 0
  %p_fh7_ibc = getelementptr inbounds i32, ptr %fh, i64 7
  %fh7_ibc_v = load i32, ptr %p_fh7_ibc, align 4
  %p_fh6_sct = getelementptr inbounds i32, ptr %fh, i64 6
  %fh6_sct_v = load i32, ptr %p_fh6_sct, align 4
  %ibc_lo8   = and i32 %fh7_ibc_v, 255
  %ibc_sct_b = icmp ne i32 %fh6_sct_v, 0
  %ibc_sct_s = select i1 %ibc_sct_b, i32 256, i32 0
  %ibc_bawp0 = lshr i32 %s18_ite, 18
  %ibc_bawp1 = and i32 %ibc_bawp0, 1
  %ibc_bawp_s = shl i32 %ibc_bawp1, 9
  %ibc_cfg0  = or i32 %ibc_lo8, %ibc_sct_s
  %ibc_cfg   = or i32 %ibc_cfg0, %ibc_bawp_s
  %p_ibc_cfg = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 160
  store i32 %ibc_cfg, ptr %p_ibc_cfg, align 4
  %ite_pk     = or i32 %ite_pk9, %ite_if_s
  call void @avm_v15_set_intra_tools_ext(ptr %core, i32 %ite_pk)
  %p_f35_cc = getelementptr inbounds i32, ptr %fh, i64 35
  %f35_cc   = load i32, ptr %p_f35_cc, align 4
  call void @avm_v15_set_ccso(ptr %core, i32 %f35_cc)
  %p_f36_gd = getelementptr inbounds i32, ptr %fh, i64 36
  %f36_gd   = load i32, ptr %p_f36_gd, align 4
  call void @avm_v15_set_gdf(ptr %core, i32 %f36_gd)
  ; Resolve CCSO reuse/sb_reuse and initialize CCSO/GDF unit maps
  %p_cmap_base = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 132, i64 0, i64 0
  %p_gmap_base = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 134, i64 0
  %gdf_en_i = and i32 %f36_gd, 3
  %gdf_all1 = icmp eq i32 %gdf_en_i, 1
  %gdf_fill = select i1 %gdf_all1, i8 1, i8 0
  call void @llvm.memset.p0.i64(ptr align 1 %p_gmap_base, i8 %gdf_fill, i64 4096, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %p_cmap_base, i8 0, i64 12288, i1 false)
  %fw63 = add i32 %fw, 63
  %sb64_st_m = lshr i32 %fw63, 6
  call void @avm_v15_set_filter_maps(ptr %core, ptr %p_cmap_base, ptr %p_gmap_base, i32 %sb64_st_m)
  %p_f23_cd = getelementptr inbounds i32, ptr %fh, i64 23
  %p_f25_cd = getelementptr inbounds i32, ptr %fh, i64 25
  %f23_cd = load i32, ptr %p_f23_cd, align 4
  %f25_cd = load i32, ptr %p_f25_cd, align 4
  %cd_en1 = and i32 %f23_cd, 1
  %cd_ns0 = and i32 %f25_cd, 15
  %cd_ns1 = shl i32 %cd_ns0, 1
  %cd_os0 = lshr i32 %f25_cd, 23
  %cd_os1 = and i32 %cd_os0, 1
  %cd_os2 = shl i32 %cd_os1, 5
  %cd_cfg0 = or i32 %cd_en1, %cd_ns1
  %cd_cfg  = or i32 %cd_cfg0, %cd_os2
  %p_cdef_map = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 157, i64 0
  %fh63_cd = add i32 %fh_pad_d, 63
  %sbh_cd = lshr i32 %fh63_cd, 6
  %utot_cd0 = mul i32 %sb64_st_m, %sbh_cd
  %utot_cd = call i32 @llvm.smin.i32(i32 %utot_cd0, i32 4096)
  %utot_cd64 = zext i32 %utot_cd to i64
  call void @llvm.memset.p0.i64(ptr align 1 %p_cdef_map, i8 -1, i64 %utot_cd64, i1 false)
  call void @avm_v15_set_cdef(ptr %core, i32 %cd_cfg, ptr %p_cdef_map)
  %lr_ty_ns  = and i32 %lr_info, 15
  %lr_yff_n0 = lshr i32 %lr_info, 4
  %lr_yff_n  = and i32 %lr_yff_n0, 1
  %lr_yci_n0 = lshr i32 %lr_info, 16
  %lr_yci_n  = and i32 %lr_yci_n0, 7
  %lr_ns_pc  = icmp eq i32 %lr_ty_ns, 1
  %lr_ns_sw  = icmp eq i32 %lr_ty_ns, 3
  %lr_ns_is2 = icmp eq i32 %lr_ty_ns, 2
  %lr_ns_ff  = icmp ne i32 %lr_yff_n, 0
  %lr_ns_ci  = icmp sgt i32 %lr_yci_n, 0
  %lr_ns_mc0 = and i1 %lr_ns_is2, %lr_ns_ff
  %lr_ns_mc  = and i1 %lr_ns_mc0, %lr_ns_ci
  %need_lr_ns0 = or i1 %lr_ns_pc, %lr_ns_sw
  %need_lr_ns  = or i1 %need_lr_ns0, %lr_ns_mc
  br i1 %need_lr_ns, label %init_lr_ns, label %clr_lr_ns
init_lr_ns:
  %ns_m7_i  = add i32 %mic, 7
  %ns_rb_i  = lshr i32 %ns_m7_i, 3
  %ns_tot_i = mul i32 %mir, %ns_rb_i
  %ns_cl_i  = call i32 @llvm.smin.i32(i32 %ns_tot_i, i32 131072)
  %ns_cl64  = zext i32 %ns_cl_i to i64
  call void @llvm.memset.p0.i64(ptr align 16 @avm_lr_noskip_buf, i8 0, i64 %ns_cl64, i1 false)
  br label %set_lr_ns_done
clr_lr_ns:
  br label %set_lr_ns_done
set_lr_ns_done:
  %lr_ns_ptr = phi ptr [ @avm_lr_noskip_buf, %init_lr_ns ], [ null, %clr_lr_ns ]
  call void @avm_v15_set_lr_noskip(ptr %core, ptr %lr_ns_ptr)
  call void @avm_inter_reset_cdfs(ptr %ictx)
  %p_cpd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 50, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpd, ptr align 2 @avm_cdf_part_dir, i64 528, i1 false)
  %p_cpduv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 103, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpduv, ptr align 2 @avm_cdf_part_dir_uv, i64 528, i1 false)
  %p_cpe = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 100, i64 0
  %p_cp4 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 101, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpe, ptr align 2 @avm_cdf_part_ext,  i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cp4, ptr align 2 @avm_cdf_part_4way, i64 336, i1 false)
  %p_cpeuv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 105, i64 0
  %p_cp4uv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 106, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpeuv, ptr align 2 @avm_cdf_part_ext_uv,  i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cp4uv, ptr align 2 @avm_cdf_part_4way_uv, i64 336, i1 false)

  ; Init MSAC on tile payload
  %toff64 = sext i32 %toff to i64
  %tbuf = getelementptr inbounds i8, ptr %pay, i64 %toff64
  %tlen = sub i64 %ps, %toff64
  call void @avm_v15_msac_init(ptr %msac, ptr %tbuf, i64 %tlen)

  %is_inter_f = icmp ne i32 %ftype, 0
  br i1 %is_inter_f, label %prep_inter, label %chk_mt_tiles

prep_inter:
  ; Clear mi_grid so stale inter MVs/coded bits from previous frame never leak into top-right MV checks!
  %p_mig_clr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mig_clr = load ptr, ptr %p_mig_clr, align 8
  %mic_c64 = zext i32 %mic to i64
  %mir_c64 = zext i32 %mir to i64
  %mi_n64  = mul i64 %mic_c64, %mir_c64
  %mi_b64  = shl i64 %mi_n64, 4
  call void @llvm.memset.p0.i64(ptr align 8 %mig_clr, i8 0, i64 %mi_b64, i1 false)
  %rmv_co_d = mul i64 %mi_n64, 14
  %rmv_cb_d = shl i64 %mi_n64, 1
  %rmv_cm_d = getelementptr inbounds i8, ptr %mig_clr, i64 %rmv_co_d
  %p_rmv_ec = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 156
  %rmv_ec   = load ptr, ptr %p_rmv_ec, align 8
  %use_rec  = icmp ne ptr %rmv_ec, null
  %rmv_cp_d = select i1 %use_rec, ptr %rmv_ec, ptr %rmv_cm_d
  call void @llvm.memset.p0.i64(ptr align 2 %rmv_cp_d, i8 -128, i64 %rmv_cb_d, i1 false)
  %p_f33_ex = getelementptr inbounds i32, ptr %fh, i64 33
  %ex_pk_d  = load i32, ptr %p_f33_ex, align 4
  %ex_nr_d  = and i32 %ex_pk_d, 15
  %use_ex_d = icmp sgt i32 %ex_nr_d, 0
  br i1 %use_ex_d, label %prep_ex_refs, label %prep_imp_refs
prep_ex_refs:
  call void @avm_set_explicit_refs(ptr %ictx, i32 %ex_pk_d)
  br label %prep_refs_done
prep_imp_refs:
  call void @avm_rank_ref_frames(ptr %ictx)
  br label %prep_refs_done
prep_refs_done:
  br label %ccso_ru_lp
ccso_ru_lp:
  %crp = phi i32 [ 0, %prep_refs_done ], [ %crpn, %ccso_ru_nx ]
  %cr_done = icmp sge i32 %crp, 3
  br i1 %cr_done, label %ccso_ru_done, label %ccso_ru_bd
ccso_ru_bd:
  %crp64 = zext i32 %crp to i64
  %p_cp  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 130, i64 %crp64, i64 0
  %p_cm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 132, i64 %crp64, i64 0
  %c_en8 = load i8, ptr %p_cp, align 1
  %c_en_nz = icmp ne i8 %c_en8, 0
  br i1 %c_en_nz, label %ccso_ru_chk, label %ccso_cm_clr
ccso_ru_chk:
  %p_cru  = getelementptr inbounds i8, ptr %p_cp, i64 1
  %p_csru = getelementptr inbounds i8, ptr %p_cp, i64 2
  %p_cref = getelementptr inbounds i8, ptr %p_cp, i64 3
  %cru8   = load i8, ptr %p_cru, align 1
  %csru8  = load i8, ptr %p_csru, align 1
  %cref8  = load i8, ptr %p_cref, align 1
  %cref   = zext i8 %cref8 to i32
  %cref64 = zext i32 %cref to i64
  %p_rmap_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %cref64
  %rslot_c  = load i32, ptr %p_rmap_c, align 4
  %rslot_c64 = zext i32 %rslot_c to i64
  %cru_nz  = icmp ne i8 %cru8, 0
  br i1 %cru_nz, label %ccso_cp_par, label %ccso_sru_chk
ccso_cp_par:
  %cr_poff = mul i64 %crp64, 80
  %cr_src_p0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 131, i64 %rslot_c64, i64 %cr_poff
  %cr_src_p  = getelementptr inbounds i8, ptr %cr_src_p0, i64 4
  %cr_dst_p  = getelementptr inbounds i8, ptr %p_cp, i64 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cr_dst_p, ptr align 1 %cr_src_p, i64 76, i1 false)
  br label %ccso_sru_chk
ccso_sru_chk:
  %csru_nz = icmp ne i8 %csru8, 0
  br i1 %csru_nz, label %ccso_cp_map, label %ccso_cm_clr
ccso_cp_map:
  %cm_moff = mul i64 %crp64, 512
  %cm_src = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 133, i64 %rslot_c64, i64 %cm_moff
  br label %cm_upk_lp
cm_upk_lp:
  %cui = phi i32 [ 0, %ccso_cp_map ], [ %cuin, %cm_upk_bd ]
  %cui_d = icmp sge i32 %cui, 4096
  br i1 %cui_d, label %ccso_ru_nx, label %cm_upk_bd
cm_upk_bd:
  %cui_b = lshr i32 %cui, 3
  %cui_bit = and i32 %cui, 7
  %cui_b64 = zext i32 %cui_b to i64
  %p_cub = getelementptr inbounds i8, ptr %cm_src, i64 %cui_b64
  %cub8  = load i8, ptr %p_cub, align 1
  %cub32 = zext i8 %cub8 to i32
  %cub_s = lshr i32 %cub32, %cui_bit
  %cub_v = and i32 %cub_s, 1
  %cub_v8 = trunc i32 %cub_v to i8
  %cui64 = zext i32 %cui to i64
  %p_cmd = getelementptr inbounds i8, ptr %p_cm, i64 %cui64
  store i8 %cub_v8, ptr %p_cmd, align 1
  %cuin = add nuw nsw i32 %cui, 1
  br label %cm_upk_lp
ccso_cm_clr:
  call void @llvm.memset.p0.i64(ptr align 1 %p_cm, i8 0, i64 4096, i1 false)
  br label %ccso_ru_nx
ccso_ru_nx:
  %crpn = add nuw nsw i32 %crp, 1
  br label %ccso_ru_lp
ccso_ru_done:
  br i1 %is_tip_ot, label %tip_pre_q, label %choose_pri_ref
tip_pre_q:
  %tpq_r0p = alloca i32, align 4
  %tpq_r1p = alloca i32, align 4
  %tpq_bp  = alloca i32, align 4
  call void @avm_find_tip_ref_frames(ptr %ictx, ptr %tpq_r0p, ptr %tpq_r1p, ptr %tpq_bp)
  %tpq_r0  = load i32, ptr %tpq_r0p, align 4
  %tpq_r1  = load i32, ptr %tpq_r1p, align 4
  %tpq_r0c = call i32 @llvm.umin.i32(i32 %tpq_r0, i32 6)
  %tpq_r1c = call i32 @llvm.umin.i32(i32 %tpq_r1, i32 6)
  %tpq_r0_64 = zext i32 %tpq_r0c to i64
  %tpq_r1_64 = zext i32 %tpq_r1c to i64
  %p_tpqs0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tpq_r0_64
  %p_tpqs1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tpq_r1_64
  %tpq_s0  = load i32, ptr %p_tpqs0, align 4
  %tpq_s1  = load i32, ptr %p_tpqs1, align 4
  %tpq_s0c = call i32 @llvm.umin.i32(i32 %tpq_s0, i32 7)
  %tpq_s1c = call i32 @llvm.umin.i32(i32 %tpq_s1, i32 7)
  %tpq_s0_64 = zext i32 %tpq_s0c to i64
  %tpq_s1_64 = zext i32 %tpq_s1c to i64
  %p_tpqq0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %tpq_s0_64
  %p_tpqq1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %tpq_s1_64
  %tpq_q0  = load i32, ptr %p_tpqq0, align 4
  %tpq_q1  = load i32, ptr %p_tpqq1, align 4
  %tpq_sum = add i32 %tpq_q0, %tpq_q1
  %tpq_add = add i32 %tpq_sum, 1
  %tpq_avg = ashr i32 %tpq_add, 1
  %p_tpq_dst = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 37
  store i32 %tpq_avg, ptr %p_tpq_dst, align 4
  br label %choose_pri_ref
choose_pri_ref:
  %ps_pair = call i32 @avm_choose_primary_ref(ptr %ictx)
  %der_prf = and i32 %ps_pair, 255
  %der_srf = lshr i32 %ps_pair, 8
  %has_sp  = icmp ne i32 %sig_prf, 0
  %der_ok  = icmp ne i32 %der_prf, 7
  %use_sp  = and i1 %has_sp, %der_ok
  %prf_use = select i1 %use_sp, i32 %prf_hdr, i32 %der_prf
  %srf_eq = icmp eq i32 %der_srf, %prf_use
  %srf_use = select i1 %srf_eq, i32 %der_prf, i32 %der_srf
  %prf_ok = icmp ne i32 %prf_use, 7
  %cfc_en = icmp eq i32 %cfc, 0
  %do_rest = and i1 %prf_ok, %cfc_en
  br i1 %do_rest, label %restore_cdfs, label %chk_mt_tiles

restore_cdfs:
  %prf64 = zext i32 %prf_use to i64
  %p_psl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %prf64
  %psl = load i32, ptr %p_psl, align 4
  %psl64 = zext i32 %psl to i64
  %p_sc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 39, i64 %psl64, i64 0
  %p_si = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 40, i64 %psl64, i64 0
  %p_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 42, i64 %psl64, i64 0
  %p_dt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %p_spal = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 43, i64 %psl64, i64 0
  %p_dpal = call ptr @avm_v15_get_pal_cdf(ptr %core)
  %p_spdr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 51, i64 %psl64, i64 0
  %p_spduv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 104, i64 %psl64, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %core, ptr align 2 %p_sc, i64 15292, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %ictx, ptr align 2 %p_si, i64 1534, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dt, ptr align 2 %p_st, i64 672, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dpal, ptr align 2 %p_spal, i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpd, ptr align 2 %p_spdr, i64 528, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %pdir_cdf, ptr align 2 %p_spdr, i64 528, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpduv, ptr align 2 %p_spduv, i64 528, i1 false)
  %p_spex = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 102, i64 %psl64, i64 0
  %p_sp4w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 102, i64 %psl64, i64 336
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpe, ptr align 2 %p_spex, i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cp4, ptr align 2 %p_sp4w, i64 336, i1 false)
  %p_spexuv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 107, i64 %psl64, i64 0
  %p_sp4wuv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 107, i64 %psl64, i64 336
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpeuv, ptr align 2 %p_spexuv, i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cp4uv, ptr align 2 %p_sp4wuv, i64 336, i1 false)
  %p_sr111 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %psl64, i64 0
  %p_sr114 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %psl64, i64 52
  %p_sr115 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %psl64, i64 88
  %p_dr111 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111
  %p_dr114 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 114
  %p_dr115 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 115
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr111, ptr align 2 %p_sr111, i64 52, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr114, ptr align 2 %p_sr114, i64 36, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr115, ptr align 2 %p_sr115, i64 48, i1 false)
  %p_sr117 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 118, i64 %psl64, i64 0
  %p_dr117 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr117, ptr align 2 %p_sr117, i64 324, i1 false)
  %p_sr120 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 121, i64 %psl64, i64 0
  %p_dr120 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr120, ptr align 2 %p_sr120, i64 480, i1 false)
  %p_sr122 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 123, i64 %psl64, i64 0
  %p_dr122 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr122, ptr align 2 %p_sr122, i64 100, i1 false)
  %p_sr124 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 125, i64 %psl64, i64 0
  %p_dr124 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 124
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr124, ptr align 2 %p_sr124, i64 80, i1 false)
  %p_sr126 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 127, i64 %psl64, i64 0
  %p_dr126 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 126
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr126, ptr align 2 %p_sr126, i64 340, i1 false)
  %p_sr_cc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 128, i64 %psl64, i64 0
  %p_dr_cc = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 105, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr_cc, ptr align 2 %p_sr_cc, i64 72, i1 false)
  %p_sr_gd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 129, i64 %psl64, i64 0
  %p_dr_gd = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 109, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr_gd, ptr align 2 %p_sr_gd, i64 12, i1 false)
  %p_sr_cd0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %psl64, i64 0
  %p_sr_cd1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %psl64, i64 48
  %p_sr_ibc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %psl64, i64 192
  %p_dr_cd0 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 118, i64 0
  %p_dr_cd1 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 119, i64 0
  %p_dr_ibc = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 122, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr_cd0, ptr align 2 %p_sr_cd0, i64 48, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr_cd1, ptr align 2 %p_sr_cd1, i64 144, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr_ibc, ptr align 2 %p_sr_ibc, i64 36, i1 false)
  %p_sr_161 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 163, i64 %psl64, i64 0
  %p_sr_162 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 163, i64 %psl64, i64 60
  %p_dr_161 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 161, i64 0
  %p_dr_162 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 162, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr_161, ptr align 2 %p_sr_161, i64 60, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dr_162, ptr align 2 %p_sr_162, i64 724, i1 false)
  %p_scp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 58, i64 %psl64, i64 0
  %p_scp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 58, i64 %psl64, i64 174
  %p_dcp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 0
  %p_dcp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 56, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcp0, ptr align 2 %p_scp0, i64 174, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcp1, ptr align 2 %p_scp1, i64 108, i1 false)
  %p_sskm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 70, i64 %psl64, i64 0
  %p_dskm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 68, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dskm, ptr align 2 %p_sskm, i64 72, i1 false)
  %p_scfl0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %psl64, i64 0
  %p_scfl1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %psl64, i64 24
  %p_ddqc  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 55, i64 0
  %p_dcflc = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 57, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_ddqc,  ptr align 2 %p_scfl0, i64 24,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcflc, ptr align 2 %p_scfl1, i64 216, i1 false)
  %p_scfl2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %psl64, i64 240
  %p_dtxc  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 65, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dtxc,  ptr align 2 %p_scfl2, i64 102, i1 false)
  %p_slrc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %psl64, i64 342
  %p_dlrc  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 68, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dlrc,  ptr align 2 %p_slrc,  i64 12,  i1 false)
  %p_scwpc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 76, i64 %psl64, i64 0
  %p_dcwpc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 75, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcwpc, ptr align 2 %p_scwpc, i64 48,  i1 false)
  %p_sjmsc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 78, i64 %psl64, i64 0
  %p_djmsc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 77, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_djmsc, ptr align 2 %p_sjmsc, i64 18,  i1 false)
  %p_srmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 80, i64 %psl64, i64 0
  %p_drmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_drmvc, ptr align 2 %p_srmvc, i64 84,  i1 false)
  %p_stxp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %psl64, i64 0
  %p_stxp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %psl64, i64 216
  %p_stxp2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %psl64, i64 832
  %p_dtxp0 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 72, i64 0
  %p_dtxp1 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 73, i64 0
  %p_dtxp2 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 74, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dtxp0, ptr align 2 %p_stxp0, i64 216, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dtxp1, ptr align 2 %p_stxp1, i64 616, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dtxp2, ptr align 2 %p_stxp2, i64 48,  i1 false)
  %p_stxf0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %psl64, i64 0
  %p_stxf1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %psl64, i64 108
  %p_stxf2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %psl64, i64 416
  %p_dtxf0 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 114, i64 0
  %p_dtxf1 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 115, i64 0
  %p_dtxf2 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 116, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dtxf0, ptr align 2 %p_stxf0, i64 108, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dtxf1, ptr align 2 %p_stxf1, i64 308, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dtxf2, ptr align 2 %p_stxf2, i64 24,  i1 false)
  %p_sf76 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 0
  %p_sf77 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 288
  %p_sf78 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 336
  %p_sf82 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 372
  %p_sf83 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 408
  %p_sf84 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 428
  %p_sf85 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 588
  %p_sf86 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 610
  %p_sf87 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 626
  %p_df76 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 76, i64 0
  %p_df77 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 77, i64 0
  %p_df78 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 78, i64 0
  %p_df82 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 82, i64 0
  %p_df83 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 83, i64 0
  %p_df84 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 84, i64 0
  %p_df85 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 85, i64 0
  %p_df86 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 86, i64 0
  %p_df87 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 87, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df76, ptr align 2 %p_sf76, i64 288, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df77, ptr align 2 %p_sf77, i64 48,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df78, ptr align 2 %p_sf78, i64 36,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df82, ptr align 2 %p_sf82, i64 36,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df83, ptr align 2 %p_sf83, i64 20,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df84, ptr align 2 %p_sf84, i64 160, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df85, ptr align 2 %p_sf85, i64 22,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df86, ptr align 2 %p_sf86, i64 16,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df87, ptr align 2 %p_sf87, i64 22,  i1 false)
  %p_sf90  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 648
  %p_sf91  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 660
  %p_sf103 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 716
  %p_sf104 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 728
  %p_df90  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 90,  i64 0
  %p_df91  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 91,  i64 0
  %p_df103 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 103, i64 0
  %p_df104 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 104, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df90,  ptr align 2 %p_sf90,  i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df91,  ptr align 2 %p_sf91,  i64 56, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df103, ptr align 2 %p_sf103, i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df104, ptr align 2 %p_sf104, i64 48, i1 false)
  %p_sf92 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 776
  %p_sf93 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 902
  %p_sf94 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 1238
  %p_sf95 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %psl64, i64 1574
  %p_df92 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 92, i64 0
  %p_df93 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 93, i64 0
  %p_df94 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 94, i64 0
  %p_df95 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 95, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df92, ptr align 2 %p_sf92, i64 126, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df93, ptr align 2 %p_sf93, i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df94, ptr align 2 %p_sf94, i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_df95, ptr align 2 %p_sf95, i64 324, i1 false)
  %p_siic  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 86, i64 %psl64, i64 0
  %p_diic  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_diic, ptr align 2 %p_siic, i64 124, i1 false)
  %p_smcc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 89, i64 %psl64, i64 0
  %p_dmcc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 87, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dmcc, ptr align 2 %p_smcc, i64 156, i1 false)
  %p_swdc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 99, i64 %psl64, i64 0
  %p_dwdc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 95, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dwdc, ptr align 2 %p_swdc, i64 118, i1 false)
  %p_s147  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 147, i64 %psl64, i64 0
  %p_d146  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_d146, ptr align 2 %p_s147, i64 84, i1 false)
  %p_s150  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 150, i64 %psl64, i64 0
  %p_d149  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_d149, ptr align 2 %p_s150, i64 504, i1 false)
  %p_s152  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 152, i64 %psl64, i64 0
  %p_d151  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 151, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_d151, ptr align 2 %p_s152, i64 24, i1 false)
  %p_s34_bl   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 34
  %s34_bl     = load i32, ptr %p_s34_bl, align 4
  %acdf_b0    = and i32 %s34_bl, 16777216
  %acdf_on    = icmp ne i32 %acdf_b0, 0
  %acdft_b0   = and i32 %s34_bl, 33554432
  %acdft_0    = icmp eq i32 %acdft_b0, 0
  %srf_ok_bl  = icmp ne i32 %srf_use, 7
  %srf_ne_bl  = icmp ne i32 %srf_use, %prf_use
  %is_int_bl  = icmp eq i32 %ftype, 1
  %not_tip_bl = xor i1 %is_tip_ot, true
  %bl_c0      = and i1 %acdf_on, %acdft_0
  %bl_c1      = and i1 %srf_ok_bl, %srf_ne_bl
  %bl_c2      = and i1 %is_int_bl, %not_tip_bl
  %bl_c01     = and i1 %bl_c0, %bl_c1
  %do_blend   = and i1 %bl_c01, %bl_c2
  br i1 %do_blend, label %blend_cdfs, label %chk_mt_tiles

blend_cdfs:
  %srf64 = zext i32 %srf_use to i64
  %p_ssl = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %srf64
  %ssl = load i32, ptr %p_ssl, align 4
  %ssl64 = zext i32 %ssl to i64
  %p_bc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 39, i64 %ssl64, i64 0
  %p_bi = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 40, i64 %ssl64, i64 0
  %p_bt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 42, i64 %ssl64, i64 0
  %p_bpal = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 43, i64 %ssl64, i64 0
  %p_bpdr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 51, i64 %ssl64, i64 0
  %p_bpduv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 104, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %core, ptr %p_bc, i32 7646)
  call void @avm_blend_cdf_7_1(ptr %ictx, ptr %p_bi, i32 767)
  call void @avm_blend_cdf_7_1(ptr %p_dt, ptr %p_bt, i32 336)
  call void @avm_blend_cdf_7_1(ptr %p_dpal, ptr %p_bpal, i32 6)
  call void @avm_blend_cdf_7_1(ptr %p_cpd, ptr %p_bpdr, i32 264)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %pdir_cdf, ptr align 2 %p_cpd, i64 528, i1 false)
  call void @avm_blend_cdf_7_1(ptr %p_cpduv, ptr %p_bpduv, i32 264)
  %p_bpex = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 102, i64 %ssl64, i64 0
  %p_bp4w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 102, i64 %ssl64, i64 336
  call void @avm_blend_cdf_7_1(ptr %p_cpe, ptr %p_bpex, i32 168)
  call void @avm_blend_cdf_7_1(ptr %p_cp4, ptr %p_bp4w, i32 168)
  %p_bpexuv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 107, i64 %ssl64, i64 0
  %p_bp4wuv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 107, i64 %ssl64, i64 336
  call void @avm_blend_cdf_7_1(ptr %p_cpeuv, ptr %p_bpexuv, i32 168)
  call void @avm_blend_cdf_7_1(ptr %p_cp4uv, ptr %p_bp4wuv, i32 168)
  %p_br111 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %ssl64, i64 0
  %p_br114 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %ssl64, i64 52
  %p_br115 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %ssl64, i64 88
  call void @avm_blend_cdf_7_1(ptr %p_dr111, ptr %p_br111, i32 26)
  call void @avm_blend_cdf_7_1(ptr %p_dr114, ptr %p_br114, i32 18)
  call void @avm_blend_cdf_7_1(ptr %p_dr115, ptr %p_br115, i32 24)
  %p_br117 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 118, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dr117, ptr %p_br117, i32 162)
  %p_br120 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 121, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dr120, ptr %p_br120, i32 240)
  %p_br122 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 123, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dr122, ptr %p_br122, i32 50)
  %p_br124 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 125, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dr124, ptr %p_br124, i32 40)
  %p_br126 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 127, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dr126, ptr %p_br126, i32 170)
  %p_br_cc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 128, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dr_cc, ptr %p_br_cc, i32 36)
  %p_br_gd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 129, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dr_gd, ptr %p_br_gd, i32 6)
  %p_br_cd0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %ssl64, i64 0
  %p_br_cd1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %ssl64, i64 48
  %p_br_ibc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %ssl64, i64 192
  call void @avm_blend_cdf_7_1(ptr %p_dr_cd0, ptr %p_br_cd0, i32 24)
  call void @avm_blend_cdf_7_1(ptr %p_dr_cd1, ptr %p_br_cd1, i32 72)
  call void @avm_blend_cdf_7_1(ptr %p_dr_ibc, ptr %p_br_ibc, i32 18)
  %p_br_161 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 163, i64 %ssl64, i64 0
  %p_br_162 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 163, i64 %ssl64, i64 60
  call void @avm_blend_cdf_7_1(ptr %p_dr_161, ptr %p_br_161, i32 30)
  call void @avm_blend_cdf_7_1(ptr %p_dr_162, ptr %p_br_162, i32 362)
  %p_bcp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 58, i64 %ssl64, i64 0
  %p_bcp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 58, i64 %ssl64, i64 174
  call void @avm_blend_cdf_7_1(ptr %p_dcp0, ptr %p_bcp0, i32 87)
  call void @avm_blend_cdf_7_1(ptr %p_dcp1, ptr %p_bcp1, i32 54)
  %p_bskm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 70, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dskm, ptr %p_bskm, i32 36)
  %p_bcfl0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %ssl64, i64 0
  %p_bcfl1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %ssl64, i64 24
  %p_bcfl2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %ssl64, i64 240
  %p_blrc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %ssl64, i64 342
  call void @avm_blend_cdf_7_1(ptr %p_ddqc,  ptr %p_bcfl0, i32 12)
  call void @avm_blend_cdf_7_1(ptr %p_dcflc, ptr %p_bcfl1, i32 108)
  call void @avm_blend_cdf_7_1(ptr %p_dtxc,  ptr %p_bcfl2, i32 51)
  call void @avm_blend_cdf_7_1(ptr %p_dlrc,  ptr %p_blrc,  i32 6)
  %p_bcwpc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 76, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dcwpc, ptr %p_bcwpc, i32 24)
  %p_bjmsc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 78, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_djmsc, ptr %p_bjmsc, i32 9)
  %p_brmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 80, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_drmvc, ptr %p_brmvc, i32 42)
  %p_btxp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %ssl64, i64 0
  %p_btxp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %ssl64, i64 216
  %p_btxp2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %ssl64, i64 832
  call void @avm_blend_cdf_7_1(ptr %p_dtxp0, ptr %p_btxp0, i32 108)
  call void @avm_blend_cdf_7_1(ptr %p_dtxp1, ptr %p_btxp1, i32 308)
  call void @avm_blend_cdf_7_1(ptr %p_dtxp2, ptr %p_btxp2, i32 24)
  %p_btxf0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %ssl64, i64 0
  %p_btxf1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %ssl64, i64 108
  %p_btxf2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %ssl64, i64 416
  call void @avm_blend_cdf_7_1(ptr %p_dtxf0, ptr %p_btxf0, i32 54)
  call void @avm_blend_cdf_7_1(ptr %p_dtxf1, ptr %p_btxf1, i32 154)
  call void @avm_blend_cdf_7_1(ptr %p_dtxf2, ptr %p_btxf2, i32 12)
  %p_bf76  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 0
  %p_bf77  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 288
  %p_bf78  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 336
  %p_bf82  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 372
  %p_bf83  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 408
  %p_bf84  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 428
  %p_bf85  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 588
  %p_bf86  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 610
  %p_bf87  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 626
  %p_bf90  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 648
  %p_bf91  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 660
  %p_bf103 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 716
  %p_bf104 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 728
  %p_bf92  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 776
  %p_bf93  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 902
  %p_bf94  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 1238
  %p_bf95  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ssl64, i64 1574
  call void @avm_blend_cdf_7_1(ptr %p_df76,  ptr %p_bf76,  i32 144)
  call void @avm_blend_cdf_7_1(ptr %p_df77,  ptr %p_bf77,  i32 24)
  call void @avm_blend_cdf_7_1(ptr %p_df78,  ptr %p_bf78,  i32 18)
  call void @avm_blend_cdf_7_1(ptr %p_df82,  ptr %p_bf82,  i32 18)
  call void @avm_blend_cdf_7_1(ptr %p_df83,  ptr %p_bf83,  i32 10)
  call void @avm_blend_cdf_7_1(ptr %p_df84,  ptr %p_bf84,  i32 80)
  call void @avm_blend_cdf_7_1(ptr %p_df85,  ptr %p_bf85,  i32 11)
  call void @avm_blend_cdf_7_1(ptr %p_df86,  ptr %p_bf86,  i32 8)
  call void @avm_blend_cdf_7_1(ptr %p_df87,  ptr %p_bf87,  i32 11)
  call void @avm_blend_cdf_7_1(ptr %p_df90,  ptr %p_bf90,  i32 6)
  call void @avm_blend_cdf_7_1(ptr %p_df91,  ptr %p_bf91,  i32 28)
  call void @avm_blend_cdf_7_1(ptr %p_df103, ptr %p_bf103, i32 6)
  call void @avm_blend_cdf_7_1(ptr %p_df104, ptr %p_bf104, i32 24)
  call void @avm_blend_cdf_7_1(ptr %p_df92,  ptr %p_bf92,  i32 63)
  call void @avm_blend_cdf_7_1(ptr %p_df93,  ptr %p_bf93,  i32 168)
  call void @avm_blend_cdf_7_1(ptr %p_df94,  ptr %p_bf94,  i32 168)
  call void @avm_blend_cdf_7_1(ptr %p_df95,  ptr %p_bf95,  i32 162)
  %p_biic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 86, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_diic, ptr %p_biic, i32 62)
  %p_bmcc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 89, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dmcc, ptr %p_bmcc, i32 78)
  %p_bwdc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 99, i64 %ssl64, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_dwdc, ptr %p_bwdc, i32 59)
  %p_b147 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 147, i64 %ssl64, i64 0
  %p_b146 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_b146, ptr %p_b147, i32 42)
  %p_b150 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 150, i64 %ssl64, i64 0
  %p_b149 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_b149, ptr %p_b150, i32 252)
  %p_b152 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 152, i64 %ssl64, i64 0
  %p_b151 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 151, i64 0
  call void @avm_blend_cdf_7_1(ptr %p_b151, ptr %p_b152, i32 12)
  br label %chk_mt_tiles

chk_mt_tiles:
  ; Setup MFMV temporal MV projection (if use_ref_frame_mvs == 1 on INTER frame)
  %p_f25_m = getelementptr inbounds i32, ptr %fh, i64 25
  %f25_m   = load i32, ptr %p_f25_m, align 4
  %urfmv0  = lshr i32 %f25_m, 24
  %urfmv_f = and i32 %urfmv0, 1
  %p_umf   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  store i32 %urfmv_f, ptr %p_umf, align 4
  %fw_p7   = add i32 %fw, 7
  %iw8_v   = lshr i32 %fw_p7, 3
  %fh_p7   = add i32 %fh_v, 7
  %ih8_v   = lshr i32 %fh_p7, 3
  %p_iw8_f = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %p_ih8_f = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  store i32 %iw8_v, ptr %p_iw8_f, align 4
  store i32 %ih8_v, ptr %p_ih8_f, align 4
  %p_tipm0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 0
  call void @llvm.memset.p0.i64(ptr align 4 %p_tipm0, i8 0, i64 32, i1 false)
  %tf30_fm0 = lshr i32 %f30_tx_v, 8
  %tf30_fm  = and i32 %tf30_fm0, 1
  %tf30_hf0 = lshr i32 %f30_tx_v, 9
  %tf30_hf  = and i32 %tf30_hf0, 1
  %tf30_wt0 = lshr i32 %f30_tx_v, 10
  %tf30_wt  = and i32 %tf30_wt0, 7
  %tf30_sm0 = lshr i32 %f30_tx_v, 14
  %tf30_sm  = and i32 %tf30_sm0, 1
  %p_f16_pre = getelementptr inbounds i32, ptr %fh, i64 16
  %f16_pre   = load i32, ptr %p_f16_pre, align 4
  %tipot_hf0 = lshr i32 %f16_pre, 2
  %tipot_hf  = and i32 %tipot_hf0, 1
  %tipot_wt0 = lshr i32 %f16_pre, 3
  %tipot_wt  = and i32 %tipot_wt0, 7
  %tipot_sm0 = lshr i32 %f16_pre, 9
  %tipot_sm  = and i32 %tipot_sm0, 1
  %not_t_ot = xor i1 %is_tip_ot, true
  %is_t_ref0 = icmp eq i32 %ftype, 1
  %is_t_ref1 = icmp ne i32 %tf30_fm, 0
  %is_t_ref2 = and i1 %is_t_ref0, %is_t_ref1
  %is_t_ref  = and i1 %is_t_ref2, %not_t_ot
  %tip_fm_i0 = zext i1 %is_t_ref to i32
  %tip_fm_i  = select i1 %is_tip_ot, i32 2, i32 %tip_fm_i0
  %tms_pre   = select i1 %is_tip_ot, i32 %tipot_sm, i32 %tf30_sm
  %need_tip_pp = or i1 %is_t_ref, %is_tip_ot
  store i32 %tip_fm_i, ptr %p_tipm0, align 4
  %p_tm3_pre = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 3
  store i32 %tms_pre, ptr %p_tm3_pre, align 4
  %p_s18_t = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_t   = load i32, ptr %p_s18_t, align 4
  %st_v0   = lshr i32 %s18_t, 24
  %st_v    = and i32 %st_v0, 3
  %p_nr_t  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nr_t    = load i32, ptr %p_nr_t, align 4
  %ok_tr_a = icmp ne i32 %st_v, 0
  %ok_tr_b = icmp sgt i32 %nr_t, 1
  %ok_tr_c = icmp ne i32 %urfmv_f, 0
  %ok_tr_0 = and i1 %ok_tr_a, %ok_tr_b
  %ok_tr_1 = and i1 %ok_tr_0, %ok_tr_c
  br i1 %ok_tr_1, label %pre_find_tip, label %chk_do_mfmv
pre_find_tip:
  %pt_r0p = alloca i32, align 4
  %pt_r1p = alloca i32, align 4
  %pt_bp  = alloca i32, align 4
  call void @avm_find_tip_ref_frames(ptr %ictx, ptr %pt_r0p, ptr %pt_r1p, ptr %pt_bp)
  %pt_r0  = load i32, ptr %pt_r0p, align 4
  %pt_r1  = load i32, ptr %pt_r1p, align 4
  %p_tm4_pre = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_tm5_pre = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  store i32 %pt_r0, ptr %p_tm4_pre, align 4
  store i32 %pt_r1, ptr %p_tm5_pre, align 4
  br label %chk_do_mfmv
chk_do_mfmv:
  %do_mfmv0 = icmp eq i32 %ftype, 1
  %do_mfmv1a = icmp ne i32 %urfmv_f, 0
  %do_mfmv1 = or i1 %do_mfmv1a, %need_tip_pp
  %do_mfmv  = and i1 %do_mfmv0, %do_mfmv1
  br i1 %do_mfmv, label %run_mfmv_proj, label %after_mfmv_proj
run_mfmv_proj:
  call void @avm_v15_mfmv_project_frame(ptr %ictx)
  br i1 %need_tip_pp, label %run_tip_ref_proj, label %chk_fill_gap
run_tip_ref_proj:
  %tr_r0p = alloca i32, align 4
  %tr_r1p = alloca i32, align 4
  %tr_bp  = alloca i32, align 4
  call void @avm_find_tip_ref_frames(ptr %ictx, ptr %tr_r0p, ptr %tr_r1p, ptr %tr_bp)
  %tr_r0  = load i32, ptr %tr_r0p, align 4
  %tr_r1  = load i32, ptr %tr_r1p, align 4
  %tr_b   = load i32, ptr %tr_bp, align 4
  %tr_r0_64 = zext i32 %tr_r0 to i64
  %tr_r1_64 = zext i32 %tr_r1 to i64
  %p_trs0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tr_r0_64
  %p_trs1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tr_r1_64
  %tr_sl0 = load i32, ptr %p_trs0, align 4
  %tr_sl1 = load i32, ptr %p_trs1, align 4
  %tr_sl0_64 = zext i32 %tr_sl0 to i64
  %tr_sl1_64 = zext i32 %tr_sl1 to i64
  %p_trp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %tr_sl0_64
  %p_trp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %tr_sl1_64
  %tr_poc0 = load i32, ptr %p_trp0, align 4
  %tr_poc1 = load i32, ptr %p_trp1, align 4
  %p_troh  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %p_trohb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %tr_oh   = load i32, ptr %p_troh, align 4
  %tr_ohb  = load i32, ptr %p_trohb, align 4
  %tr_is_b = icmp ne i32 %tr_b, 0
  %tr_d2a  = select i1 %tr_is_b, i32 %tr_poc1, i32 %tr_poc0
  %tr_d2b  = select i1 %tr_is_b, i32 %tr_poc0, i32 %tr_poc1
  %tr_d2   = call i32 @avm_rel_dist(i32 %tr_d2a, i32 %tr_d2b, i32 %tr_ohb)
  %tr_ad2  = call i32 @llvm.abs.i32(i32 %tr_d2, i1 false)
  %tr_tdel = call i32 @llvm.smin.i32(i32 %tr_ad2, i32 31)
  %tr_td64 = zext i32 %tr_tdel to i64
  %p_trdv  = getelementptr inbounds [32 x i32], ptr @avm_mfmv_div_mult, i64 0, i64 %tr_td64
  %tr_dv   = load i32, ptr %p_trdv, align 4
  %tr_d1   = call i32 @avm_rel_dist(i32 %tr_oh, i32 %tr_poc0, i32 %tr_ohb)
  %tr_ad1  = call i32 @llvm.abs.i32(i32 %tr_d1, i1 false)
  %tr_cd1  = call i32 @llvm.smin.i32(i32 %tr_ad1, i32 31)
  %tr_sf0p = mul i32 %tr_cd1, %tr_dv
  %tr_d1n  = icmp slt i32 %tr_d1, 0
  %tr_d2n  = icmp slt i32 %tr_d2, 0
  %tr_neg0 = xor i1 %tr_d1n, %tr_d2n
  %tr_sf0m = sub i32 0, %tr_sf0p
  %tr_sf0  = select i1 %tr_neg0, i32 %tr_sf0m, i32 %tr_sf0p
  %tr_d3   = call i32 @avm_rel_dist(i32 %tr_oh, i32 %tr_poc1, i32 %tr_ohb)
  %tr_ad3  = call i32 @llvm.abs.i32(i32 %tr_d3, i1 false)
  %tr_cd3  = call i32 @llvm.smin.i32(i32 %tr_ad3, i32 31)
  %tr_sf1p = mul i32 %tr_cd3, %tr_dv
  %tr_d3n  = icmp slt i32 %tr_d3, 0
  %tr_neg1 = xor i1 %tr_d3n, %tr_d2n
  %tr_sf1m = sub i32 0, %tr_sf1p
  %tr_sf1  = select i1 %tr_neg1, i32 %tr_sf1m, i32 %tr_sf1p
  %tip_hf_u = select i1 %is_tip_ot, i32 %tipot_hf, i32 %tf30_hf
  %tip_wt_u = select i1 %is_tip_ot, i32 %tipot_wt, i32 %tf30_wt
  %tr_step = add i32 %tms_pre, 1
  call void @avm_tip_postproc_proj(ptr %ictx, i32 %tr_tdel, i32 %tip_hf_u, i32 %tr_step)
  %p_tm1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 1
  %p_tm2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 2
  %p_tm3 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 3
  %p_tm4 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_tm5 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %p_tm6 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 6
  %p_tm7 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 7
  store i32 %tip_fm_i, ptr %p_tipm0, align 4
  store i32 %tip_hf_u, ptr %p_tm1, align 4
  store i32 %tip_wt_u, ptr %p_tm2, align 4
  store i32 %tms_pre, ptr %p_tm3, align 4
  store i32 %tr_r0, ptr %p_tm4, align 4
  store i32 %tr_r1, ptr %p_tm5, align 4
  store i32 %tr_sf0, ptr %p_tm6, align 4
  store i32 %tr_sf1, ptr %p_tm7, align 4
  br label %chk_fill_gap
chk_fill_gap:
  %do_fgap = icmp ne i32 %tms_pre, 0
  br i1 %do_fgap, label %run_fill_gap, label %after_mfmv_proj
run_fill_gap:
  call void @avm_fill_gap_traj(ptr %ictx)
  call void @avm_fill_gap_proj(ptr %ictx)
  br label %after_mfmv_proj
after_mfmv_proj:
  br i1 %is_tip_ot, label %run_tip_recon, label %norm_tiles

run_tip_recon:
  %p_tf16 = getelementptr inbounds i32, ptr %fh, i64 16
  %p_tf30 = getelementptr inbounds i32, ptr %fh, i64 30
  %tf16_v = load i32, ptr %p_tf16, align 4
  %tf30_v = load i32, ptr %p_tf30, align 4
  %tip_bq = call i32 @avm_v15_tip_recon_frame(ptr %ictx, ptr %core, i32 %tf16_v, i32 %tf30_v, i32 %sb_mi_f)
  br label %do_deblock

norm_tiles:
  %p_f10 = getelementptr inbounds i32, ptr %fh, i64 10
  %f10_v = load i32, ptr %p_f10, align 4
  %l2r_0 = lshr i32 %f10_v, 16
  %l2r_v = and i32 %l2r_0, 255
  %tsb_v = lshr i32 %f10_v, 24
  %has_mt_r = icmp sgt i32 %l2r_v, 0
  br i1 %has_mt_r, label %dec_mt_tiles, label %dec_sb_loop

dec_mt_tiles:
  %t_ptrs = alloca [16 x ptr], align 8
  %t_lens = alloca [16 x i64], align 8
  %t_r0s  = alloca [16 x i32], align 4
  %t_r1s  = alloca [16 x i32], align 4
  %sbr_0  = add i32 %mir, %sb_mi_f
  %sbr_1  = sub i32 %sbr_0, 1
  %sb_rows_mt = sdiv i32 %sbr_1, %sb_mi_f
  %tr_cnt_mt = shl i32 1, %l2r_v
  %sb_log2_mt = add i32 %sb_bsl_f, 2
  %n_tiles = call i32 @avm_v15_calc_uniform_tiles(i32 %fh_v, i32 %sb_log2_mt, i32 %l2r_v, ptr %starts_sb)
  %nt_m1  = sub i32 %n_tiles, 1
  %tsb64  = zext i32 %tsb_v to i64
  br label %parse_t_l

parse_t_l:
  %pti = phi i32 [ 0, %dec_mt_tiles ], [ %ptin, %parse_t_next ]
  %poff = phi i64 [ 0, %dec_mt_tiles ], [ %poff_n, %parse_t_next ]
  %pti64 = zext i32 %pti to i64
  %p_psb0 = getelementptr inbounds [17 x i32], ptr %starts_sb, i64 0, i64 %pti64
  %pti1_64 = add nuw nsw i64 %pti64, 1
  %p_psb1 = getelementptr inbounds [17 x i32], ptr %starts_sb, i64 0, i64 %pti1_64
  %psb0 = load i32, ptr %p_psb0, align 4
  %psb1 = load i32, ptr %p_psb1, align 4
  %pr0  = mul i32 %psb0, %sb_mi_f
  %pr1_0 = mul i32 %psb1, %sb_mi_f
  %pr1  = call i32 @llvm.smin.i32(i32 %pr1_0, i32 %mir)
  %p_r0a = getelementptr inbounds [16 x i32], ptr %t_r0s, i64 0, i64 %pti64
  %p_r1a = getelementptr inbounds [16 x i32], ptr %t_r1s, i64 0, i64 %pti64
  store i32 %pr0, ptr %p_r0a, align 4
  store i32 %pr1, ptr %p_r1a, align 4
  %is_last_t = icmp eq i32 %pti, %nt_m1
  br i1 %is_last_t, label %parse_t_last, label %parse_t_sz

parse_t_sz:
  br label %rd_le_l
rd_le_l:
  %bi = phi i32 [ 0, %parse_t_sz ], [ %bin, %rd_le_l ]
  %acc = phi i64 [ 0, %parse_t_sz ], [ %acc_n, %rd_le_l ]
  %bi64 = zext i32 %bi to i64
  %boff = add i64 %poff, %bi64
  %pb_p = getelementptr inbounds i8, ptr %tbuf, i64 %boff
  %bv8  = load i8, ptr %pb_p, align 1
  %bv64 = zext i8 %bv8 to i64
  %sh_b = shl i64 %bi64, 3
  %bv_s = shl i64 %bv64, %sh_b
  %acc_n = or i64 %acc, %bv_s
  %bin = add i32 %bi, 1
  %bc_l = icmp slt i32 %bin, %tsb_v
  br i1 %bc_l, label %rd_le_l, label %rd_le_done
rd_le_done:
  %tsz_v = add i64 %acc_n, 1
  %tstart = add i64 %poff, %tsb64
  %tptr_s = getelementptr inbounds i8, ptr %tbuf, i64 %tstart
  %poff_s = add i64 %tstart, %tsz_v
  br label %parse_t_next

parse_t_last:
  %tptr_l = getelementptr inbounds i8, ptr %tbuf, i64 %poff
  %tsz_l  = sub i64 %tlen, %poff
  br label %parse_t_next

parse_t_next:
  %tptr_u = phi ptr [ %tptr_s, %rd_le_done ], [ %tptr_l, %parse_t_last ]
  %tsz_u  = phi i64 [ %tsz_v, %rd_le_done ], [ %tsz_l, %parse_t_last ]
  %poff_n = phi i64 [ %poff_s, %rd_le_done ], [ %tlen, %parse_t_last ]
  %p_pa = getelementptr inbounds [16 x ptr], ptr %t_ptrs, i64 0, i64 %pti64
  %p_la = getelementptr inbounds [16 x i64], ptr %t_lens, i64 0, i64 %pti64
  store ptr %tptr_u, ptr %p_pa, align 8
  store i64 %tsz_u,  ptr %p_la, align 8
  %ptin = add i32 %pti, 1
  %more_pt = icmp slt i32 %ptin, %n_tiles
  br i1 %more_pt, label %parse_t_l, label %dispatch_mt_tiles

dispatch_mt_tiles:
  %p_s_asp_m = getelementptr inbounds i32, ptr %p_seq, i64 14
  %s_asp_m = load i32, ptr %p_s_asp_m, align 4
  %use_bt_mb = icmp sge i32 %s_asp_m, 1
  %use_bt_mi = zext i1 %use_bt_mb to i32
  %is_int_mi = zext i1 %is_inter_f to i32
  ; Check if native MT tile dispatcher is attached at mt_ctx[3]
  %p_mt_t = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %mt_t = load ptr, ptr %p_mt_t, align 8
  %has_mt_t = icmp ne ptr %mt_t, null
  br i1 %has_mt_t, label %chk_mt_tfn, label %seq_mt_tiles

chk_mt_tfn:
  %p_tfn = getelementptr inbounds ptr, ptr %mt_t, i64 8
  %tfn = load ptr, ptr %p_tfn, align 8
  %has_tfn0 = icmp ne ptr %tfn, null
  %not_lr_ns = xor i1 %need_lr_ns, true
  %cd_n1_mt = icmp sle i32 %cd_ns0, 1
  %has_tfn1 = and i1 %has_tfn0, %not_lr_ns
  %has_tfn = and i1 %has_tfn1, %cd_n1_mt
  br i1 %has_tfn, label %run_par_tiles, label %seq_mt_tiles

run_par_tiles:
  call void %tfn(ptr %mt_t, ptr %ictx, ptr %core, i32 %n_tiles, ptr %t_ptrs, ptr %t_lens, ptr %t_r0s, ptr %t_r1s, i32 %is_int_mi, i32 %use_bt_mi, i32 %sb_bsl_f, i32 %sb_mi_f, i32 %base_q, i32 %allow_upd)
  br label %restore_frame_dims

seq_mt_tiles:
  br label %seq_t_l

seq_t_l:
  %sti = phi i32 [ 0, %seq_mt_tiles ], [ %stin, %seq_t_go ]
  %sti64 = zext i32 %sti to i64
  ; Reset CDFs to frame-start for each tile (when sti > 0; tile 0 already initialized!)
  %st_gt0 = icmp sgt i32 %sti, 0
  br i1 %st_gt0, label %seq_t_rst, label %seq_t_go

seq_t_rst:
  call void @avm_v15_core_ctx_init(ptr %core, i32 %base_q, i32 %allow_upd, i32 %fw, i32 %fh_pad_d, ptr %y_out, ptr %u_out, ptr %v_out)
  call void @avm_v15_set_lr_noskip(ptr %core, ptr %lr_ns_ptr)
  call void @avm_v15_set_sct(ptr %core, i32 %fh_sct)
  call void @avm_v15_set_sb_mask(ptr %core, i32 %sb_msk_f)
  %p_f15_dq2 = getelementptr inbounds i32, ptr %fh, i64 15
  %f15_dq_v2 = load i32, ptr %p_f15_dq2, align 4
  call void @avm_v15_set_delta_q(ptr %core, i32 %f15_dq_v2, i32 %base_q)
  %p_f14_qm2 = getelementptr inbounds i32, ptr %fh, i64 14
  %f14_qm_v2 = load i32, ptr %p_f14_qm2, align 4
  call void @avm_v15_set_qm(ptr %core, i32 %f14_qm_v2)
  call void @avm_v15_set_cfl(ptr %core, i32 %seq_cfl_f)
  call void @avm_v15_set_red_txtp(ptr %core, i32 %f30_tx_r)
  call void @avm_v15_set_uv_dq(ptr %core, i32 %seq_uvdq)
  %p_s18_ite2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 18
  %s18_ite2 = load i32, ptr %p_s18_ite2, align 4
  %ite_idtx0_2 = lshr i32 %s18_ite2, 8
  %ite_idtx_2  = and i32 %ite_idtx0_2, 1
  %ite_fsc0_2  = lshr i32 %s18_ite2, 9
  %ite_fsc1_2  = and i32 %ite_fsc0_2, 1
  %ite_fsc_2   = shl i32 %ite_fsc1_2, 2
  %ite_mrl0_2  = lshr i32 %s16_cfl_v, 21
  %ite_mrl1_2  = and i32 %ite_mrl0_2, 1
  %ite_mrl_2   = shl i32 %ite_mrl1_2, 1
  %ite_dip0_2  = lshr i32 %s16_cfl_v, 23
  %ite_dip1_2  = and i32 %ite_dip0_2, 1
  %ite_dip_2   = shl i32 %ite_dip1_2, 3
  %ite_ist0_2  = lshr i32 %s18_ite2, 10
  %ite_ist1_2  = and i32 %ite_ist0_2, 7
  %ite_ist_2   = shl i32 %ite_ist1_2, 4
  %p_f16_tcq_2 = getelementptr inbounds i32, ptr %fh, i64 16
  %f16_tcq_2   = load i32, ptr %p_f16_tcq_2, align 4
  %ite_tcq0_2  = and i32 %f16_tcq_2, 1
  %ite_tcq_2   = shl i32 %ite_tcq0_2, 7
  %ite_mh0_2   = lshr i32 %s16_cfl_v, 17
  %ite_mh1_2   = and i32 %ite_mh0_2, 1
  %ite_mh_2    = shl i32 %ite_mh1_2, 8
  %ite_ibp0_2  = lshr i32 %s16_cfl_v, 16
  %ite_ibp1_2  = and i32 %ite_ibp0_2, 1
  %ite_ibp_2   = shl i32 %ite_ibp1_2, 9
  %ite_ief0_2  = lshr i32 %s16_cfl_v, 22
  %ite_ief1_2  = and i32 %ite_ief0_2, 1
  %ite_ief_2   = shl i32 %ite_ief1_2, 10
  %ite_cnd0_2  = lshr i32 %s18_ite2, 14
  %ite_cnd1_2  = and i32 %ite_cnd0_2, 1
  %ite_cnd_2   = shl i32 %ite_cnd1_2, 11
  %ite_cfd0_2  = lshr i32 %s16_cfl_v, 18
  %ite_cfd1_2  = and i32 %ite_cfd0_2, 3
  %ite_cfd3_2  = icmp eq i32 %ite_cfd1_2, 3
  %ite_cfd2_2  = select i1 %ite_cfd3_2, i32 0, i32 %ite_cfd1_2
  %ite_cfd_2   = shl i32 %ite_cfd2_2, 12
  %ite_pk0_2   = or i32 %ite_idtx_2, %ite_mrl_2
  %ite_pk1_2   = or i32 %ite_pk0_2, %ite_fsc_2
  %ite_pk2_2   = or i32 %ite_pk1_2, %ite_dip_2
  %ite_pk3_2   = or i32 %ite_pk2_2, %ite_ist_2
  %ite_pk4_2   = or i32 %ite_pk3_2, %ite_tcq_2
  %ite_pk5_2   = or i32 %ite_pk4_2, %ite_mh_2
  %ite_pk6_2   = or i32 %ite_pk5_2, %ite_ibp_2
  %ite_pk7_2   = or i32 %ite_pk6_2, %ite_ief_2
  %ite_pk8_2   = or i32 %ite_pk7_2, %ite_cnd_2
  %ite_pk_2    = or i32 %ite_pk8_2, %ite_cfd_2
  call void @avm_v15_set_intra_tools_ext(ptr %core, i32 %ite_pk_2)
  call void @avm_v15_set_cdef(ptr %core, i32 %cd_cfg, ptr %p_cdef_map)
  call void @avm_inter_reset_cdfs(ptr %ictx)
  %p_cpd2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 50, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpd2, ptr align 2 @avm_cdf_part_dir, i64 528, i1 false)
  %p_cpduv2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 103, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpduv2, ptr align 2 @avm_cdf_part_dir_uv, i64 528, i1 false)
  %p_cpe2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 100, i64 0
  %p_cp42 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 101, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpe2, ptr align 2 @avm_cdf_part_ext,  i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cp42, ptr align 2 @avm_cdf_part_4way, i64 336, i1 false)
  %p_cpeuv2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 105, i64 0
  %p_cp4uv2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 106, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cpeuv2, ptr align 2 @avm_cdf_part_ext_uv,  i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_cp4uv2, ptr align 2 @avm_cdf_part_4way_uv, i64 336, i1 false)
  br label %seq_t_go

seq_t_go:
  %sp_p = getelementptr inbounds [16 x ptr], ptr %t_ptrs, i64 0, i64 %sti64
  %sp_l = getelementptr inbounds [16 x i64], ptr %t_lens, i64 0, i64 %sti64
  %sp_0 = getelementptr inbounds [16 x i32], ptr %t_r0s, i64 0, i64 %sti64
  %sp_1 = getelementptr inbounds [16 x i32], ptr %t_r1s, i64 0, i64 %sti64
  %st_p = load ptr, ptr %sp_p, align 8
  %st_l = load i64, ptr %sp_l, align 8
  %st_0 = load i32, ptr %sp_0, align 4
  %st_1 = load i32, ptr %sp_1, align 4
  call void @avm_v15_dec_tile_range(ptr %ictx, ptr %core, ptr %st_p, i64 %st_l, i32 %is_int_mi, i32 %use_bt_mi, i32 %sb_bsl_f, i32 %sb_mi_f, i32 %st_0, i32 %st_1)
  %stin = add i32 %sti, 1
  %more_st = icmp slt i32 %stin, %n_tiles
  br i1 %more_st, label %seq_t_l, label %restore_frame_dims

restore_frame_dims:
  %f35_r = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 35
  %f37_r = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 37
  %f50_r = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  store i32 %fh_pad_d, ptr %f35_r, align 4
  store i32 %mir,  ptr %f37_r, align 4
  store i32 0,     ptr %f50_r, align 4
  store i32 %mir,  ptr %f24,  align 4
  br label %do_deblock

dec_sb_loop:
  %p_wb_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 113
  call void @llvm.memset.p0.i64(ptr align 1 %p_wb_st, i8 0, i64 240, i1 false)
  %p_rb_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  call void @llvm.memset.p0.i64(ptr align 1 %p_rb_st, i8 0, i64 624, i1 false)
  %p_wbk_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137
  call void @llvm.memset.p0.i64(ptr align 1 %p_wbk_st, i8 0, i64 688, i1 false)
  %p_wr_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 139
  call void @llvm.memset.p0.i64(ptr align 1 %p_wr_st, i8 0, i64 8192, i1 false)
  %p_wra_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 140
  call void @llvm.memset.p0.i64(ptr align 1 %p_wra_st, i8 0, i64 2048, i1 false)
  %p_mor_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 142
  call void @llvm.memset.p0.i64(ptr align 4 %p_mor_st, i8 0, i64 32768, i1 false)
  %p_mra_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 143
  call void @llvm.memset.p0.i64(ptr align 4 %p_mra_st, i8 0, i64 16384, i1 false)
  %p_w2a_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 144
  call void @llvm.memset.p0.i64(ptr align 1 %p_w2a_st, i8 0, i64 4096, i1 false)
  %p_wlm_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 145
  call void @llvm.memset.p0.i64(ptr align 4 %p_wlm_st, i8 0, i64 2048, i1 false)
  %p_wm_st = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119
  call void @llvm.memset.p0.i64(ptr align 1 %p_wm_st, i8 0, i64 2112, i1 false)
  br label %dec_sb_row_lp
dec_sb_row_lp:
  %sb_r = phi i32 [ 0, %dec_sb_loop ], [ %sb_r_n, %sb_rn ]
  %rdone = icmp sge i32 %sb_r, %mir
  br i1 %rdone, label %do_deblock, label %sb_row_init

sb_row_init:
  call void @avm_v15_reset_sb_row(ptr %core)
  %p_rb_sbr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 136
  call void @llvm.memset.p0.i64(ptr align 1 %p_rb_sbr, i8 0, i64 624, i1 false)
  %p_wbk_sbr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 137
  call void @llvm.memset.p0.i64(ptr align 1 %p_wbk_sbr, i8 0, i64 687, i1 false)
  %p_wm_sbr  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 119, i64 0
  %p_sbc_sbr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 166, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_sbc_sbr, ptr align 1 %p_wm_sbr, i64 2048, i1 false)
  br label %sb_c_loop

sb_c_loop:
  %sb_c = phi i32 [ 0, %sb_row_init ], [ %sb_c_n, %sb_cn ]
  %cdone = icmp sge i32 %sb_c, %mic
  br i1 %cdone, label %sb_rn, label %sb_body

sb_body:
  call void @avm_v15_reset_sb_coded(ptr %core)
  call void @avm_refmvs_bank_reset_sb(ptr %ictx, i32 %sb_r, i32 %sb_c, i32 0)
  %p_s_asp = getelementptr inbounds i32, ptr %p_seq, i64 14
  %s_asp = load i32, ptr %p_s_asp, align 4
  %use_bt = icmp sge i32 %s_asp, 1
  %p_s11_f = getelementptr inbounds i32, ptr %p_seq, i64 11
  %s11_f   = load i32, ptr %p_s11_f, align 4
  %not_int_f = xor i1 %is_inter_f, true
  %is_sb64_f = icmp eq i32 %sb_bsl_f, 4
  %has_sdp_f = icmp ne i32 %s11_f, 0
  %rs_f0 = and i1 %not_int_f, %use_bt
  %rs_f1 = and i1 %is_sb64_f, %has_sdp_f
  %rs_f  = and i1 %rs_f0, %rs_f1
  %lr_pmask_f = select i1 %rs_f, i32 1, i32 3
  call void @avm_dec_sb_restoration(ptr %ictx, ptr %core, ptr %msac, i32 %sb_r, i32 %sb_c, i32 0, i32 %mir, i32 %mic, i32 %lr_pmask_f)
  br i1 %is_inter_f, label %sb_inter, label %sb_intra

sb_intra:
  br i1 %use_bt, label %sb_intra_bt, label %sb_intra_sq
sb_intra_bt:
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %p_cpd, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %sb_bsl_f, i32 %sb_bsl_f, i32 0)
  br label %sb_cn
sb_intra_sq:
  call void @avm_v15_decode_partition_key_grid(ptr %ictx, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %sb_bsl_f)
  br label %sb_cn

sb_inter:
  br i1 %use_bt, label %sb_inter_bt, label %sb_inter_sq
sb_inter_bt:
  call void @avm_v15_decode_bt_partition_inter(ptr %ictx, ptr %p_cpd, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %sb_bsl_f, i32 %sb_bsl_f, i32 1)
  br label %sb_cn
sb_inter_sq:
  call void @avm_v15_decode_partition_inter(ptr %ictx, ptr %msac, i32 %sb_r, i32 %sb_c, i32 %sb_bsl_f)
  br label %sb_cn

sb_cn:
  %sb_c_n = add i32 %sb_c, %sb_mi_f
  br label %sb_c_loop

sb_rn:
  %sb_r_n = add i32 %sb_r, %sb_mi_f
  br label %dec_sb_row_lp

  ; AV2 In-Loop Deblocking Filter (runs before DPB copy when enabled in frame header)
do_deblock:
  %lr_n_tiles = phi i32 [ %n_tiles, %restore_frame_dims ], [ 0, %dec_sb_row_lp ], [ 0, %run_tip_recon ]
  %db_base_q  = phi i32 [ %base_q, %restore_frame_dims ], [ %base_q, %dec_sb_row_lp ], [ %tip_bq, %run_tip_recon ]
  %is_tip_out_db = phi i1 [ false, %restore_frame_dims ], [ false, %dec_sb_row_lp ], [ true, %run_tip_recon ]
  %p_db0 = getelementptr inbounds i32, ptr %fh, i64 17
  %p_db1 = getelementptr inbounds i32, ptr %fh, i64 18
  %p_dbu = getelementptr inbounds i32, ptr %fh, i64 19
  %p_dbv = getelementptr inbounds i32, ptr %fh, i64 20
  %p_dq0 = getelementptr inbounds i32, ptr %fh, i64 21
  %p_dq1 = getelementptr inbounds i32, ptr %fh, i64 22
  %dby0 = load i32, ptr %p_db0, align 4
  %dby1 = load i32, ptr %p_db1, align 4
  %dbu_pk = load i32, ptr %p_dbu, align 4
  %dbv_pk = load i32, ptr %p_dbv, align 4
  %dbu = and i32 %dbu_pk, 1
  %dbv = and i32 %dbv_pk, 1
  %db_any0 = or i32 %dby0, %dby1
  %db_any1 = or i32 %dbu, %dbv
  %db_any = or i32 %db_any0, %db_any1
  %do_db = icmp ne i32 %db_any, 0
  %p_mt_db0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %mt_db0 = load ptr, ptr %p_mt_db0, align 8
  %has_mt0 = icmp ne ptr %mt_db0, null
  %enter_db = or i1 %do_db, %has_mt0
  br i1 %enter_db, label %run_deblock, label %chk_cdef

run_deblock:
  %dqy0 = load i32, ptr %p_dq0, align 4
  %dqy1 = load i32, ptr %p_dq1, align 4
  %dqu = ashr i32 %dbu_pk, 16
  %dqv = ashr i32 %dbv_pk, 16
  ; DF_DELTA_SCALE = 8
  %dy0_s = shl i32 %dqy0, 3
  %dy1_s = shl i32 %dqy1, 3
  %du_s  = shl i32 %dqu, 3
  %dv_s  = shl i32 %dqv, 3
  %uv_bq0 = add i32 %db_base_q, %seq_uvdq
  %uv_bq1 = call i32 @llvm.smax.i32(i32 %uv_bq0, i32 1)
  %uv_bq2 = call i32 @llvm.smin.i32(i32 %uv_bq1, i32 255)
  %uv_bq_z0 = icmp eq i32 %db_base_q, 0
  %uv_bq_z1 = icmp sle i32 %seq_uvdq, 0
  %uv_bq_ll = and i1 %uv_bq_z0, %uv_bq_z1
  %uv_bq = select i1 %uv_bq_ll, i32 0, i32 %uv_bq2
  %qy0_i = add i32 %db_base_q, %dy0_s
  %qy1_i = add i32 %db_base_q, %dy1_s
  %qu_i  = add i32 %uv_bq,  %du_s
  %qv_i  = add i32 %uv_bq,  %dv_s
  %qy0_t0 = call i32 @avm_v15_lpf_q_thresh(i32 %qy0_i)
  %sy0_t0 = call i32 @avm_v15_lpf_side_thresh(i32 %qy0_i)
  %qy1_t0 = call i32 @avm_v15_lpf_q_thresh(i32 %qy1_i)
  %sy1_t0 = call i32 @avm_v15_lpf_side_thresh(i32 %qy1_i)
  %qu_t0  = call i32 @avm_v15_lpf_q_thresh(i32 %qu_i)
  %su_t0  = call i32 @avm_v15_lpf_side_thresh(i32 %qu_i)
  %qv_t0  = call i32 @avm_v15_lpf_q_thresh(i32 %qv_i)
  %sv_t0  = call i32 @avm_v15_lpf_side_thresh(i32 %qv_i)
  ; If per-SB delta_q is active, encode negative q_thr (-1000 - delta_off) so deblock reads per-MI q_grid!
  %p_f15_db = getelementptr inbounds i32, ptr %fh, i64 15
  %f15_db_v = load i32, ptr %p_f15_db, align 4
  %db_dq_b  = and i32 %f15_db_v, 1
  %use_dqdb = icmp ne i32 %db_dq_b, 0
  %du_tot   = add i32 %du_s, %seq_uvdq
  %dv_tot   = add i32 %dv_s, %seq_uvdq
  %dqy0_enc = sub i32 -1000, %dy0_s
  %dqy1_enc = sub i32 -1000, %dy1_s
  %dqu_enc  = sub i32 -1000, %du_tot
  %dqv_enc  = sub i32 -1000, %dv_tot
  %qy0_t = select i1 %use_dqdb, i32 %dqy0_enc, i32 %qy0_t0
  %sy0_t = select i1 %use_dqdb, i32 1,         i32 %sy0_t0
  %qy1_t = select i1 %use_dqdb, i32 %dqy1_enc, i32 %qy1_t0
  %sy1_t = select i1 %use_dqdb, i32 1,         i32 %sy1_t0
  %qu_t  = select i1 %use_dqdb, i32 %dqu_enc,  i32 %qu_t0
  %su_t  = select i1 %use_dqdb, i32 1,         i32 %su_t0
  %qv_t  = select i1 %use_dqdb, i32 %dqv_enc,  i32 %qv_t0
  %sv_t  = select i1 %use_dqdb, i32 1,         i32 %sv_t0
  %p_mig_db = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mig_db = load ptr, ptr %p_mig_db, align 8
  %fw1_db = add i32 %fw, 1
  %uvw_db = ashr i32 %fw1_db, 1
  %p_mt_db = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %mt_db = load ptr, ptr %p_mt_db, align 8
  %p_s11_db = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 11
  %s11_db = load i32, ptr %p_s11_db, align 4
  %sdp_db0 = icmp ne i32 %s11_db, 0
  %sdp_db1 = icmp eq i32 %ftype, 0
  %sdp_db = and i1 %sdp_db0, %sdp_db1
  %p_fh39_db = getelementptr inbounds i32, ptr %fh, i64 39
  %fh39_db = load i32, ptr %p_fh39_db, align 4
  %spu_db = icmp ne i32 %fh39_db, 0
  %not_spu_db = xor i1 %spu_db, true
  %mt_db_ok0 = icmp ne ptr %mt_db, null
  %not_sdp_db = xor i1 %sdp_db0, true
  %mt_db_ok1 = and i1 %mt_db_ok0, %not_sdp_db
  %mt_db_ok = and i1 %mt_db_ok1, %not_spu_db
  br i1 %mt_db_ok, label %run_db_mt, label %run_db_st
run_db_mt:
  %p_dbfn = getelementptr inbounds ptr, ptr %mt_db, i64 2
  %dbfn = load ptr, ptr %p_dbfn, align 8
  call void %dbfn(ptr %mt_db, ptr %y_out, ptr %u_out, ptr %v_out, i32 %y_stride, i32 %uv_stride, i32 %fw, i32 %fh_pad_d, i32 %uvw_db, i32 %uvh_pad_d, i32 %dby0, i32 %dby1, i32 %dbu, i32 %dbv, i32 %qy0_t, i32 %sy0_t, i32 %qy1_t, i32 %sy1_t, i32 %qu_t, i32 %su_t, i32 %qv_t, i32 %sv_t, ptr %mig_db, i32 %mic, i32 %mir)
  br label %chk_cdef
run_db_st:
  %pl_u_db0 = select i1 %sdp_db0, i32 5, i32 1
  %pl_v_db0 = select i1 %sdp_db0, i32 6, i32 2
  %pl_u_db1 = select i1 %sdp_db, i32 17, i32 %pl_u_db0
  %pl_v_db1 = select i1 %sdp_db, i32 18, i32 %pl_v_db0
  %spu_bit  = select i1 %spu_db, i32 32, i32 0
  %tip_out_bit = select i1 %is_tip_out_db, i32 64, i32 0
  %pl_y_db  = or i32 %spu_bit, %tip_out_bit
  %pl_u_db2 = or i32 %pl_u_db1, %pl_y_db
  %pl_v_db2 = or i32 %pl_v_db1, %pl_y_db
  %pl_u_db  = or i32 %pl_u_db2, 128
  %pl_v_db  = or i32 %pl_v_db2, 128
  call void @avm_v15_deblock_plane_8bit(ptr %y_out, i32 %y_stride, i32 %fw, i32 %fh_pad_d, i32 %pl_y_db, i32 %dby0, i32 %dby1, i32 %qy0_t, i32 %sy0_t, i32 %qy1_t, i32 %sy1_t, ptr %mig_db, i32 %mic, i32 %mir)
  call void @avm_v15_deblock_plane_8bit(ptr %u_out, i32 %uv_stride, i32 %uvw_db, i32 %uvh_pad_d, i32 %pl_u_db, i32 %dbu, i32 %dbu, i32 %qu_t, i32 %su_t, i32 %qu_t, i32 %su_t, ptr %mig_db, i32 %mic, i32 %mir)
  call void @avm_v15_deblock_plane_8bit(ptr %v_out, i32 %uv_stride, i32 %uvw_db, i32 %uvh_pad_d, i32 %pl_v_db, i32 %dbv, i32 %dbv, i32 %qv_t, i32 %sv_t, i32 %qv_t, i32 %sv_t, ptr %mig_db, i32 %mic, i32 %mir)
  br label %chk_cdef

chk_cdef:
  %p_cdef_en = getelementptr inbounds i32, ptr %fh, i64 23
  %cdef_en   = load i32, ptr %p_cdef_en, align 4
  %do_cdef   = icmp ne i32 %cdef_en, 0
  %p_f35_pf  = getelementptr inbounds i32, ptr %fh, i64 35
  %f35_pf    = load i32, ptr %p_f35_pf, align 4
  %cc_pf_en  = and i32 %f35_pf, 256
  %cc_pf_m   = and i32 %f35_pf, 7
  %cc_pf_b0  = icmp ne i32 %cc_pf_en, 0
  %cc_pf_b1  = icmp ne i32 %cc_pf_m, 0
  %do_ccso   = and i1 %cc_pf_b0, %cc_pf_b1
  %p_f36_pf  = getelementptr inbounds i32, ptr %fh, i64 36
  %f36_pf    = load i32, ptr %p_f36_pf, align 4
  %gd_pf_en  = and i32 %f36_pf, 3
  %do_gdf    = icmp ne i32 %gd_pf_en, 0
  %fw63_pf   = add i32 %fw, 63
  %sb64_st_pf = lshr i32 %fw63_pf, 6
  ; Decode NS_WIENER Y/U/V metadata from fh[26..28]
  %lr_ty     = and i32 %lr_info, 15
  %lr_yff0   = lshr i32 %lr_info, 4
  %lr_yff    = and i32 %lr_yff0, 1
  %lr_uy0    = lshr i32 %lr_info, 8
  %lr_uy     = and i32 %lr_uy0, 15
  %lr_ynz0   = lshr i32 %lr_info, 12
  %lr_ynz    = and i32 %lr_ynz0, 1
  %lr_is_ns  = icmp eq i32 %lr_ty, 2
  %lr_is_pc  = icmp eq i32 %lr_ty, 1
  %lr_is_sw  = icmp eq i32 %lr_ty, 3
  %p_lri_po  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 73
  %lri_post  = load i32, ptr %p_lri_po, align 4
  %lr_ynz_u0 = lshr i32 %lri_post, 24
  %lr_ynz_u  = and i32 %lr_ynz_u0, 1
  %lr_ynz_or = or i32 %lr_ynz, %lr_ynz_u
  %lr_has_f  = icmp ne i32 %lr_ynz_or, 0
  %do_lr_ns  = and i1 %lr_is_ns, %lr_has_f
  %do_lr_pc  = or i1 %lr_is_pc, %lr_is_sw
  %do_lr     = or i1 %do_lr_ns, %do_lr_pc
  %lr_unz0   = lshr i32 %lr_inf_u, 12
  %lr_unz    = and i32 %lr_unz0, 1
  %lr_unz_u0 = lshr i32 %lri_post, 25
  %lr_unz_u  = and i32 %lr_unz_u0, 1
  %lr_unz_or = or i32 %lr_unz, %lr_unz_u
  %lr_vnz0   = lshr i32 %lr_inf_v, 12
  %lr_vnz    = and i32 %lr_vnz0, 1
  %lr_vnz_u0 = lshr i32 %lri_post, 26
  %lr_vnz_u  = and i32 %lr_vnz_u0, 1
  %lr_vnz_or = or i32 %lr_vnz, %lr_vnz_u
  %lr_uhas   = icmp ne i32 %lr_unz_or, 0
  %lr_vhas   = icmp ne i32 %lr_vnz_or, 0
  %do_lr_u   = and i1 %lr_u_is2, %lr_uhas
  %do_lr_v   = and i1 %lr_v_is2, %lr_vhas
  %do_lr_uv  = or i1 %do_lr_u, %do_lr_v
  %do_lr_any = or i1 %do_lr, %do_lr_uv
  %any_cdef_ccso = or i1 %do_cdef, %do_ccso
  %any_lr_gdf    = or i1 %do_lr_any, %do_gdf
  %need_lpf  = and i1 %any_lr_gdf, %any_cdef_ccso
  br i1 %need_lpf, label %save_lpf_y, label %after_save_lpf

save_lpf_y:
  call void @avm_mt_try_flush(ptr %ictx)
  %lpf_idx = call i32 @avm_dpb_find_scratch_idx(ptr %ictx, ptr %y_out, ptr null)
  %lpf_i64 = zext i32 %lpf_idx to i64
  %p_lpf_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %lpf_i64
  %p_lpf_u = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 46, i64 %lpf_i64
  %p_lpf_v = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 47, i64 %lpf_i64
  %lpf_buf = load ptr, ptr %p_lpf_b, align 8
  %lpf_ub  = load ptr, ptr %p_lpf_u, align 8
  %lpf_vb  = load ptr, ptr %p_lpf_v, align 8
  call void @avm_v15_copy_lr_lpf_rows(ptr %lpf_buf, ptr %y_out, i32 %y_stride, i32 %fh_pad_d)
  br i1 %do_lr_uv, label %save_lpf_uv, label %after_save_lpf
save_lpf_uv:
  call void @avm_v15_copy_lr_lpf_rows_uv(ptr %lpf_ub, ptr %u_out, i32 %uv_stride, i32 %uvh_pad_d)
  call void @avm_v15_copy_lr_lpf_rows_uv(ptr %lpf_vb, ptr %v_out, i32 %uv_stride, i32 %uvh_pad_d)
  br label %after_save_lpf

after_save_lpf:
  %lpf_y_use = phi ptr [ %y_out, %chk_cdef ], [ %lpf_buf, %save_lpf_y ], [ %lpf_buf, %save_lpf_uv ]
  %lpf_u_use = phi ptr [ %u_out, %chk_cdef ], [ %lpf_ub, %save_lpf_y ], [ %lpf_ub, %save_lpf_uv ]
  %lpf_v_use = phi ptr [ %v_out, %chk_cdef ], [ %lpf_vb, %save_lpf_y ], [ %lpf_vb, %save_lpf_uv ]
  %lpf_excl  = select i1 %need_lpf, ptr %lpf_y_use, ptr null
  br i1 %do_ccso, label %save_pre_ccso, label %chk_cdef_run

save_pre_ccso:
  call void @avm_mt_try_flush(ptr %ictx)
  %pcc_idx = call i32 @avm_dpb_find_scratch_idx3(ptr %ictx, ptr %y_out, ptr %lpf_excl, ptr null)
  %pcc_i64 = zext i32 %pcc_idx to i64
  %p_pcc_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %pcc_i64
  %pcc_buf = load ptr, ptr %p_pcc_b, align 8
  %pcc_b32 = mul i32 %y_stride, %fh_pad_d
  %pcc_b64 = sext i32 %pcc_b32 to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pcc_buf, ptr align 1 %y_out, i64 %pcc_b64, i1 false)
  br label %chk_cdef_run

chk_cdef_run:
  %pre_ccso_y = phi ptr [ null, %after_save_lpf ], [ %pcc_buf, %save_pre_ccso ]
  br i1 %do_cdef, label %run_cdef, label %chk_ccso

run_cdef:
  call void @avm_mt_try_flush(ptr %ictx)
  %p_cdef_dp = getelementptr inbounds i32, ptr %fh, i64 24
  %p_cdef_pk = getelementptr inbounds i32, ptr %fh, i64 25
  %cdef_dp   = load i32, ptr %p_cdef_dp, align 4
  %cdef_pk   = load i32, ptr %p_cdef_pk, align 4
  %cdef_yl0  = lshr i32 %cdef_pk, 8
  %cdef_yl   = and i32 %cdef_yl0, 63
  %cdef_ul0  = lshr i32 %cdef_pk, 16
  %cdef_ul   = and i32 %cdef_ul0, 63
  %cdef_os0  = lshr i32 %cdef_pk, 23
  %cdef_os   = and i32 %cdef_os0, 1
  %cfb       = call i32 @avm_dpb_find_scratch_idx3(ptr %ictx, ptr %y_out, ptr %lpf_excl, ptr %pre_ccso_y)
  %cfb64     = zext i32 %cfb to i64
  %p_csy     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %cfb64
  %p_csu     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 46, i64 %cfb64
  %p_csv     = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 47, i64 %cfb64
  %csy       = load ptr, ptr %p_csy, align 8
  %csu       = load ptr, ptr %p_csu, align 8
  %csv       = load ptr, ptr %p_csv, align 8
  %p_mig_cd  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %mig_cd    = load ptr, ptr %p_mig_cd, align 8
  %os_nz     = icmp ne i32 %cdef_os, 0
  %cd_mig_u  = select i1 %os_nz, ptr null, ptr %mig_cd
  %p_mt_cd   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %mt_cd     = load ptr, ptr %p_mt_cd, align 8
  %has_mt_cd = icmp ne ptr %mt_cd, null
  %cdef_nstr = and i32 %cdef_pk, 255
  %cdef_multi = icmp sgt i32 %cdef_nstr, 1
  br i1 %cdef_multi, label %run_cdef_ex, label %run_cdef_s1
run_cdef_s1:
  br i1 %has_mt_cd, label %run_cdef_mt, label %run_cdef_st
run_cdef_mt:
  %p_cfn = getelementptr inbounds ptr, ptr %mt_cd, i64 10
  %cfn   = load ptr, ptr %p_cfn, align 8
  call void %cfn(ptr %mt_cd, ptr %y_out, i32 %y_stride, ptr %u_out, ptr %v_out, i32 %uv_stride, i32 %fw, i32 %fh_pad_d, i32 %cdef_dp, i32 %cdef_yl, i32 %cdef_ul, ptr %csy, ptr %csu, ptr %csv, ptr %cd_mig_u, i32 %mic)
  br label %chk_ccso
run_cdef_st:
  call void @avm_v15_cdef_frame_8bit(ptr %y_out, i32 %y_stride, ptr %u_out, ptr %v_out, i32 %uv_stride, i32 %fw, i32 %fh_pad_d, ptr %mig_cd, i32 %mic, i32 %cdef_os, i32 %cdef_dp, i32 %cdef_yl, i32 %cdef_ul, ptr %csy, ptr %csu, ptr %csv)
  br label %chk_ccso
run_cdef_ex:
  %p_cdef_map_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 157, i64 0
  call void @avm_v15_cdef_frame_ex_8bit(ptr %y_out, i32 %y_stride, ptr %u_out, ptr %v_out, i32 %uv_stride, i32 %fw, i32 %fh_pad_d, ptr %mig_cd, i32 %mic, i32 %cdef_os, i32 %cdef_dp, i32 %cdef_nstr, ptr %cdef_str16, ptr %p_cdef_map_r, i32 %sb64_st_pf, ptr %csy, ptr %csu, ptr %csv)
  br label %chk_ccso

chk_ccso:
  br i1 %do_ccso, label %run_ccso, label %chk_lr
run_ccso:
  call void @avm_mt_try_flush(ptr %ictx)
  %p_cc_par_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 130, i64 0, i64 0
  %p_cc_map_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 132, i64 0, i64 0
  call void @avm_v15_ccso_frame_8bit(ptr %pre_ccso_y, ptr %y_out, ptr %u_out, ptr %v_out, i32 %y_stride, i32 %uv_stride, i32 %fw, i32 %fh_pad_d, ptr %p_cc_par_r, ptr %p_cc_map_r, i32 %sb64_st_pf, i32 %cc_pf_m)
  br label %chk_lr

chk_lr:
  %do_lr_or_gdf = or i1 %do_lr_any, %do_gdf
  br i1 %do_lr_or_gdf, label %chk_gdf_save, label %update_dpb
chk_gdf_save:
  br i1 %do_gdf, label %save_pre_lr, label %chk_lr_only
save_pre_lr:
  call void @avm_mt_try_flush(ptr %ictx)
  %plr_idx = call i32 @avm_dpb_find_scratch_idx3(ptr %ictx, ptr %y_out, ptr %lpf_excl, ptr null)
  %plr_i64 = zext i32 %plr_idx to i64
  %p_plr_b = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %plr_i64
  %plr_buf = load ptr, ptr %p_plr_b, align 8
  %plr_b32 = mul i32 %y_stride, %fh_pad_d
  %plr_b64 = sext i32 %plr_b32 to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %plr_buf, ptr align 1 %y_out, i64 %plr_b64, i1 false)
  br label %chk_lr_only
chk_lr_only:
  %pre_lr_y = phi ptr [ null, %chk_gdf_save ], [ %plr_buf, %save_pre_lr ]
  br i1 %do_lr_any, label %run_lr_prep, label %chk_gdf_run
run_lr_prep:
  call void @avm_mt_try_flush(ptr %ictx)
  %lr_didx = call i32 @avm_dpb_find_scratch_idx3(ptr %ictx, ptr %y_out, ptr %lpf_excl, ptr %pre_lr_y)
  %lr_di64 = zext i32 %lr_didx to i64
  %p_lrdst = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %lr_di64
  %p_lrdsu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 46, i64 %lr_di64
  %p_lrdsv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 47, i64 %lr_di64
  %lr_dst  = load ptr, ptr %p_lrdst, align 8
  %lr_dstu = load ptr, ptr %p_lrdsu, align 8
  %lr_dstv = load ptr, ptr %p_lrdsv, align 8
  %lr_has_t = icmp sgt i32 %lr_n_tiles, 1
  %lr_tptr  = select i1 %lr_has_t, ptr %starts_sb, ptr null
  ; Run Chroma NS_WIENER BEFORE Luma NS_WIENER (reads post-CDEF / pre-LR luma per dav2d lr_apply_tmpl.c:232-260!)
  %lr_uvw  = lshr i32 %fw, 1
  %lr_uvb32 = mul i32 %uv_stride, %uvh_pad_d
  %lr_uvb64 = sext i32 %lr_uvb32 to i64
  %p_mt_lu  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %mt_lu    = load ptr, ptr %p_mt_lu, align 8
  %has_mt_lu = icmp ne ptr %mt_lu, null
  %p_f75_lr = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 75
  %f75_lr   = load i32, ptr %p_f75_lr, align 4
  %cflds_l0 = lshr i32 %f75_lr, 12
  %cflds_lr = and i32 %cflds_l0, 3
  %cflds_s8 = shl i32 %cflds_lr, 8
  %lr_uuv_ds = or i32 %lr_uuv_v, %cflds_s8
  br i1 %do_lr_u, label %run_lr_u, label %chk_lr_v
run_lr_u:
  %u_is_pu  = icmp eq i32 %lr_uff1, 0
  %lr_fltu_f = getelementptr inbounds [320 x i8], ptr %lr_flt16, i64 0, i64 256
  %lr_fltu_u = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 165, i64 65536
  %lr_fltu   = select i1 %u_is_pu, ptr %lr_fltu_u, ptr %lr_fltu_f
  %lr_uuv_pu_u  = or i32 %lr_uuv_ds, 1024
  %lr_uuv_arg_u = select i1 %u_is_pu, i32 %lr_uuv_pu_u, i32 %lr_uuv_ds
  %lr_unu  = getelementptr inbounds [12288 x i8], ptr %lr_units, i64 0, i64 4096
  br i1 %has_mt_lu, label %run_lr_u_mt, label %run_lr_u_st
run_lr_u_mt:
  %p_lufn = getelementptr inbounds ptr, ptr %mt_lu, i64 14
  %lufn   = load ptr, ptr %p_lufn, align 8
  call void %lufn(ptr %mt_lu, ptr %u_out, ptr %lpf_u_use, ptr %lr_dstu, ptr %y_out, ptr %lpf_y_use, i32 %uv_stride, i32 %y_stride, i32 %lr_uvw, i32 %uvh_pad_d, ptr %lr_fltu, ptr %lr_unu, i32 %lr_uuv_arg_u, ptr %lr_tptr, i32 %lr_n_tiles)
  br label %chk_lr_v
run_lr_u_st:
  call void @avm_v15_ns_wiener_frame_uv_8bit(ptr %u_out, ptr %lpf_u_use, ptr %lr_dstu, ptr %y_out, ptr %lpf_y_use, i32 %uv_stride, i32 %y_stride, i32 %lr_uvw, i32 %uvh_pad_d, ptr %lr_fltu, ptr %lr_unu, i32 %lr_uuv_arg_u, ptr %lr_tptr, i32 %lr_n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %u_out, ptr align 1 %lr_dstu, i64 %lr_uvb64, i1 false)
  br label %chk_lr_v
chk_lr_v:
  br i1 %do_lr_v, label %run_lr_v, label %chk_lr_y
run_lr_v:
  %v_is_pu  = icmp eq i32 %lr_vff1, 0
  %lr_fltv_f = getelementptr inbounds [320 x i8], ptr %lr_flt16, i64 0, i64 274
  %lr_fltv_u = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 165, i64 139264
  %lr_fltv   = select i1 %v_is_pu, ptr %lr_fltv_u, ptr %lr_fltv_f
  %lr_uuv_pu_v  = or i32 %lr_uuv_ds, 1024
  %lr_uuv_arg_v = select i1 %v_is_pu, i32 %lr_uuv_pu_v, i32 %lr_uuv_ds
  %lr_unv  = getelementptr inbounds [12288 x i8], ptr %lr_units, i64 0, i64 8192
  br i1 %has_mt_lu, label %run_lr_v_mt, label %run_lr_v_st
run_lr_v_mt:
  %p_lvfn = getelementptr inbounds ptr, ptr %mt_lu, i64 14
  %lvfn   = load ptr, ptr %p_lvfn, align 8
  call void %lvfn(ptr %mt_lu, ptr %v_out, ptr %lpf_v_use, ptr %lr_dstv, ptr %y_out, ptr %lpf_y_use, i32 %uv_stride, i32 %y_stride, i32 %lr_uvw, i32 %uvh_pad_d, ptr %lr_fltv, ptr %lr_unv, i32 %lr_uuv_arg_v, ptr %lr_tptr, i32 %lr_n_tiles)
  br label %chk_lr_y
run_lr_v_st:
  call void @avm_v15_ns_wiener_frame_uv_8bit(ptr %v_out, ptr %lpf_v_use, ptr %lr_dstv, ptr %y_out, ptr %lpf_y_use, i32 %uv_stride, i32 %y_stride, i32 %lr_uvw, i32 %uvh_pad_d, ptr %lr_fltv, ptr %lr_unv, i32 %lr_uuv_arg_v, ptr %lr_tptr, i32 %lr_n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %v_out, ptr align 1 %lr_dstv, i64 %lr_uvb64, i1 false)
  br label %chk_lr_y
chk_lr_y:
  br i1 %do_lr, label %run_lr, label %chk_gdf_run
run_lr:
  %y_is_pu  = icmp eq i32 %lr_yff, 0
  %lr_flty_u = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 165, i64 0
  %lr_flty   = select i1 %y_is_pu, ptr %lr_flty_u, ptr %lr_flt16
  %lr_uy_pu  = or i32 %lr_uy, 1024
  %lr_uy_arg = select i1 %y_is_pu, i32 %lr_uy_pu, i32 %lr_uy
  %lr_yci0   = lshr i32 %lr_info, 16
  %lr_yci    = and i32 %lr_yci0, 7
  %y_has_ff  = icmp ne i32 %lr_yff, 0
  %y_has_mc  = icmp sgt i32 %lr_yci, 0
  %y_is_multi = and i1 %y_has_ff, %y_has_mc
  br i1 %do_lr_ns, label %run_lr_ns_path, label %run_lr_pc_path
run_lr_ns_path:
  br i1 %y_is_multi, label %run_lr_ns_multi, label %run_lr_ns_single
run_lr_ns_multi:
  %lrm_b32 = mul i32 %y_stride, %fh_pad_d
  %lrm_b64 = sext i32 %lrm_b32 to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %lr_dst, ptr align 1 %y_out, i64 %lrm_b64, i1 false)
  call void @avm_v15_ns_wiener_multi_frame_y_8bit(ptr %y_out, ptr %lpf_y_use, ptr %lr_dst, i32 %y_stride, i32 %fw, i32 %fh_pad_d, i32 %base_q, i32 %lr_yci, ptr %lr_flt16, ptr %lr_units, i32 %lr_uy, ptr @avm_lr_noskip_buf, i32 %mic, ptr %lr_tptr, i32 %lr_n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_out, ptr align 1 %lr_dst, i64 %lrm_b64, i1 false)
  br label %chk_gdf_run
run_lr_ns_single:
  %p_mt_lr  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 44
  %mt_lr    = load ptr, ptr %p_mt_lr, align 8
  %has_mt_lr = icmp ne ptr %mt_lr, null
  br i1 %has_mt_lr, label %run_lr_mt, label %run_lr_st
run_lr_mt:
  %p_lfn = getelementptr inbounds ptr, ptr %mt_lr, i64 13
  %lfn   = load ptr, ptr %p_lfn, align 8
  call void %lfn(ptr %mt_lr, ptr %y_out, ptr %lpf_y_use, ptr %lr_dst, i32 %y_stride, i32 %fw, i32 %fh_pad_d, ptr %lr_flty, ptr %lr_units, i32 %lr_uy_arg, ptr %lr_tptr, i32 %lr_n_tiles)
  br label %chk_gdf_run
run_lr_st:
  call void @avm_v15_ns_wiener_frame_y_8bit(ptr %y_out, ptr %lpf_y_use, ptr %lr_dst, i32 %y_stride, i32 %fw, i32 %fh_pad_d, ptr %lr_flty, ptr %lr_units, i32 %lr_uy_arg, ptr %lr_tptr, i32 %lr_n_tiles)
  %lrc_b32 = mul i32 %y_stride, %fh_pad_d
  %lrc_b64 = sext i32 %lrc_b32 to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_out, ptr align 1 %lr_dst, i64 %lrc_b64, i1 false)
  br label %chk_gdf_run
run_lr_pc_path:
  %lrc_pb32 = mul i32 %y_stride, %fh_pad_d
  %lrc_pb64 = sext i32 %lrc_pb32 to i64
  %do_sw_ns = and i1 %lr_is_sw, %lr_has_f
  br i1 %do_sw_ns, label %run_lr_sw_ns, label %run_lr_pc_cp
run_lr_sw_ns:
  br i1 %y_is_multi, label %run_lr_sw_multi, label %run_lr_sw_single
run_lr_sw_multi:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %lr_dst, ptr align 1 %y_out, i64 %lrc_pb64, i1 false)
  call void @avm_v15_ns_wiener_multi_frame_y_8bit(ptr %y_out, ptr %lpf_y_use, ptr %lr_dst, i32 %y_stride, i32 %fw, i32 %fh_pad_d, i32 %base_q, i32 %lr_yci, ptr %lr_flt16, ptr %lr_units, i32 %lr_uy, ptr @avm_lr_noskip_buf, i32 %mic, ptr %lr_tptr, i32 %lr_n_tiles)
  br label %run_lr_pc_go
run_lr_sw_single:
  call void @avm_v15_ns_wiener_frame_y_8bit(ptr %y_out, ptr %lpf_y_use, ptr %lr_dst, i32 %y_stride, i32 %fw, i32 %fh_pad_d, ptr %lr_flty, ptr %lr_units, i32 %lr_uy_arg, ptr %lr_tptr, i32 %lr_n_tiles)
  br label %run_lr_pc_go
run_lr_pc_cp:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %lr_dst, ptr align 1 %y_out, i64 %lrc_pb64, i1 false)
  br label %run_lr_pc_go
run_lr_pc_go:
  call void @avm_v15_pc_wiener_frame_y_8bit(ptr %y_out, ptr %lpf_y_use, ptr %lr_dst, i32 %y_stride, i32 %fw, i32 %fh_pad_d, i32 %base_q, ptr %lr_units, i32 %lr_uy, ptr @avm_lr_noskip_buf, i32 %mic, ptr %lr_tptr, i32 %lr_n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_out, ptr align 1 %lr_dst, i64 %lrc_pb64, i1 false)
  br label %chk_gdf_run

chk_gdf_run:
  br i1 %do_gdf, label %run_gdf, label %update_dpb
run_gdf:
  %gd_is_inter0 = icmp eq i32 %ftype, 1
  %gd_is_inter1 = icmp eq i32 %ftype, 3
  %gd_is_inter  = or i1 %gd_is_inter0, %gd_is_inter1
  %gd_sub0 = select i1 %gd_is_inter, i32 147, i32 122
  %gd_num  = sub i32 %base_q, %gd_sub0
  %gd_div  = sdiv i32 %gd_num, 25
  %gd_cl0  = call i32 @llvm.smax.i32(i32 %gd_div, i32 0)
  %gd_cl1  = call i32 @llvm.smin.i32(i32 %gd_cl0, i32 2)
  %gd_qpo0 = lshr i32 %f36_pf, 4
  %gd_qpo  = and i32 %gd_qpo0, 3
  %gd_qpi  = add i32 %gd_cl1, %gd_qpo
  %gd_qpi64 = zext i32 %gd_qpi to i64
  %gd_sc0  = lshr i32 %f36_pf, 6
  %gd_sc1  = and i32 %gd_sc0, 3
  %gd_sc   = add i32 %gd_sc1, 1
  br i1 %gd_is_inter, label %gdf_p_inter, label %gdf_p_intra
gdf_p_intra:
  %p_gd_intra = getelementptr inbounds [6 x { [60 x i16], [4096 x i8] }], ptr @avm_gdf_intra_params, i64 0, i64 %gd_qpi64
  br label %gdf_p_call
gdf_p_inter:
  %p_ex33 = getelementptr inbounds i32, ptr %fh, i64 33
  %ex33   = load i32, ptr %p_ex33, align 4
  %nrf0   = and i32 %ex33, 7
  %nrf_nz = icmp ne i32 %nrf0, 0
  %nrf_gd = select i1 %nrf_nz, i32 %nrf0, i32 %imp_nr_c
  %p_rd0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 0
  %p_rd1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 1
  %rd0_g  = load i32, ptr %p_rd0, align 4
  %rd1_g  = load i32, ptr %p_rd1, align 4
  %ard0   = call i32 @llvm.abs.i32(i32 %rd0_g, i1 false)
  %ard1   = call i32 @llvm.abs.i32(i32 %rd1_g, i1 false)
  %gt1_r  = icmp sgt i32 %nrf_gd, 1
  %md_mx  = call i32 @llvm.smax.i32(i32 %ard0, i32 %ard1)
  %md_gd  = select i1 %gt1_r, i32 %md_mx, i32 %ard0
  %md_lt12 = icmp slt i32 %md_gd, 12
  br i1 %md_lt12, label %gdf_rd_tbl, label %gdf_rd_done
gdf_rd_tbl:
  %md64 = zext i32 %md_gd to i64
  %p_rdt = getelementptr inbounds [12 x i8], ptr @avm_gdf_ref_dst_tbl, i64 0, i64 %md64
  %rdt8  = load i8, ptr %p_rdt, align 1
  %rdt32 = zext i8 %rdt8 to i32
  br label %gdf_rd_done
gdf_rd_done:
  %rd_idx = phi i32 [ 4, %gdf_p_inter ], [ %rdt32, %gdf_rd_tbl ]
  %rd_i6  = mul i32 %rd_idx, 6
  %ir_idx = add i32 %rd_i6, %gd_qpi
  %ir_i64 = zext i32 %ir_idx to i64
  %p_gd_inter = getelementptr inbounds [30 x { [60 x i16], [1000 x i8] }], ptr @avm_gdf_inter_params, i64 0, i64 %ir_i64
  br label %gdf_p_call
gdf_p_call:
  %gd_par = phi ptr [ %p_gd_intra, %gdf_p_intra ], [ %p_gd_inter, %gdf_rd_done ]
  %p_gm_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 134, i64 0
  %lpf_eq_dst = icmp eq ptr %lpf_y_use, %y_out
  %lpf_gdf_y = select i1 %lpf_eq_dst, ptr %pre_lr_y, ptr %lpf_y_use
  call void @avm_v15_gdf_frame_8bit(ptr %pre_lr_y, ptr %lpf_gdf_y, ptr %y_out, i32 %y_stride, i32 %fw, i32 %fh_pad_d, ptr %gd_par, ptr %p_gm_r, i32 %sb64_st_pf, i32 %gd_sc)
  br label %update_dpb

  ; Reset CDF symbol counters & copy decoded frame ONCE into a free DPB pool buffer, sharing pointers across all rff slots
update_dpb:
  br i1 %is_tip_ot, label %update_dpb_rff, label %update_dpb_rst_cdf
update_dpb_rst_cdf:
  call void @avm_v15_reset_core_cdf_counts(ptr %core)
  call void @avm_inter_reset_cdf_counts(ptr %ictx)
  call void @avm_v15_reset_cdf_arr(ptr %p_cpd, i32 44, i32 2)
  call void @avm_v15_reset_cdf_arr(ptr %p_cpduv, i32 44, i32 2)
  call void @avm_v15_reset_cdf_arr(ptr %p_cpe, i32 28, i32 2)
  call void @avm_v15_reset_cdf_arr(ptr %p_cp4, i32 28, i32 2)
  %p_cpeuv_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 105, i64 0
  %p_cp4uv_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 106, i64 0
  call void @avm_v15_reset_cdf_arr(ptr %p_cpeuv_r, i32 28, i32 2)
  call void @avm_v15_reset_cdf_arr(ptr %p_cp4uv_r, i32 28, i32 2)
  br label %update_dpb_rff
update_dpb_rff:
  %has_rff = icmp ne i32 %rff, 0
  br i1 %has_rff, label %dpb_prep, label %ret_ok

dpb_prep:
  ; If caller already decoded directly into a free DPB pool buffer (via avm_v15_dec_get_free_dpb),
  ; reuse (y_out, u_out, v_out) directly with ZERO memcpy!
  br label %dpb_zc_chk
dpb_zc_chk:
  %zi = phi i32 [ 0, %dpb_prep ], [ %zi_n, %dpb_zc_next ]
  %zd = icmp sge i32 %zi, 13
  br i1 %zd, label %dpb_need_cp, label %dpb_zc_b
dpb_zc_b:
  %zi64 = zext i32 %zi to i64
  %p_zy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %zi64
  %zy = load ptr, ptr %p_zy, align 8
  %is_z = icmp eq ptr %zy, %y_out
  br i1 %is_z, label %dpb_rec_inf, label %dpb_zc_next
dpb_zc_next:
  %zi_n = add nuw nsw i32 %zi, 1
  br label %dpb_zc_chk

dpb_need_cp:
  call void @avm_mt_try_flush(ptr %ictx)
  %fb = call i32 @avm_dpb_find_free_buf(ptr %ictx, i32 %rff)
  %fb64 = zext i32 %fb to i64
  %p_fby = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 45, i64 %fb64
  %p_fbu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 46, i64 %fb64
  %p_fbv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 47, i64 %fb64
  %c_fby = load ptr, ptr %p_fby, align 8
  %c_fbu = load ptr, ptr %p_fbu, align 8
  %c_fbv = load ptr, ptr %p_fbv, align 8
  %y_bytes = mul i32 %y_stride, %fh_pad_d
  %y_b64 = sext i32 %y_bytes to i64
  %uv_bytes = mul i32 %uv_stride, %uvh_pad_d
  %uv_b64 = sext i32 %uv_bytes to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %c_fby, ptr align 1 %y_out, i64 %y_b64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %c_fbu, ptr align 1 %u_out, i64 %uv_b64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %c_fbv, ptr align 1 %v_out, i64 %uv_b64, i1 false)
  br label %dpb_rec_inf

dpb_rec_inf:
  %rfby = phi ptr [ %y_out, %dpb_zc_b ], [ %c_fby, %dpb_need_cp ]
  %rfbu = phi ptr [ %u_out, %dpb_zc_b ], [ %c_fbu, %dpb_need_cp ]
  %rfbv = phi ptr [ %v_out, %dpb_zc_b ], [ %c_fbv, %dpb_need_cp ]
  %p_ip = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 49
  %ip_v = load i32, ptr %p_ip, align 4
  %ip_s = and i32 %ip_v, 3
  %ip_s64 = zext i32 %ip_s to i64
  %p_inf_s = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 48, i64 %ip_s64
  store ptr %rfby, ptr %p_inf_s, align 8
  %ip_n = add nuw nsw i32 %ip_v, 1
  store i32 %ip_n, ptr %p_ip, align 4
  %neg_rff   = sub i32 0, %rff
  %rff_lsb   = and i32 %rff, %neg_rff
  %is_kf_sw0 = icmp eq i32 %ftype, 0
  %is_kf_sw3 = icmp eq i32 %ftype, 3
  %is_kf_sw  = or i1 %is_kf_sw0, %is_kf_sw3
  %rff_mfmv  = select i1 %is_kf_sw, i32 %rff_lsb, i32 %rff
  call void @avm_v15_mfmv_save_frame(ptr %ictx, i32 %rff_mfmv, i32 %ftype)
  %p_tm4_q = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 4
  %p_tm5_q = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 148, i64 5
  %tq_r0 = load i32, ptr %p_tm4_q, align 4
  %tq_r1 = load i32, ptr %p_tm5_q, align 4
  %tq_r0c = call i32 @llvm.umin.i32(i32 %tq_r0, i32 6)
  %tq_r1c = call i32 @llvm.umin.i32(i32 %tq_r1, i32 6)
  %tq_r0_64 = zext i32 %tq_r0c to i64
  %tq_r1_64 = zext i32 %tq_r1c to i64
  %p_tqs0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tq_r0_64
  %p_tqs1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 13, i64 %tq_r1_64
  %tq_s0 = load i32, ptr %p_tqs0, align 4
  %tq_s1 = load i32, ptr %p_tqs1, align 4
  %tq_s0c = call i32 @llvm.umin.i32(i32 %tq_s0, i32 7)
  %tq_s1c = call i32 @llvm.umin.i32(i32 %tq_s1, i32 7)
  %tq_s0_64 = zext i32 %tq_s0c to i64
  %tq_s1_64 = zext i32 %tq_s1c to i64
  %p_tqq0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %tq_s0_64
  %p_tqq1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %tq_s1_64
  %tq_q0 = load i32, ptr %p_tqq0, align 4
  %tq_q1 = load i32, ptr %p_tqq1, align 4
  %tq_sum = add i32 %tq_q0, %tq_q1
  %tq_add = add i32 %tq_sum, 1
  %tq_avg = ashr i32 %tq_add, 1
  %dpb_q_use = select i1 %is_tip_ot, i32 %tq_avg, i32 %base_q
  br label %dpb_upd

dpb_upd:
  %fby = phi ptr [ %rfby, %dpb_rec_inf ], [ %fby, %dpb_next ]
  %fbu = phi ptr [ %rfbu, %dpb_rec_inf ], [ %fbu, %dpb_next ]
  %fbv = phi ptr [ %rfbv, %dpb_rec_inf ], [ %fbv, %dpb_next ]
  %ds = phi i32 [ 0, %dpb_rec_inf ], [ %ds_n, %dpb_next ]
  %dpb_first = phi i1 [ true, %dpb_rec_inf ], [ %dpb_first_n, %dpb_next ]
  %ds_d = icmp sge i32 %ds, 8
  br i1 %ds_d, label %ret_ok, label %dpb_chk

dpb_chk:
  %bit = shl i32 1, %ds
  %hit = and i32 %rff, %bit
  %do_cp = icmp ne i32 %hit, 0
  br i1 %do_cp, label %dpb_cp_or_clr, label %dpb_next

dpb_cp_or_clr:
  %not_first = xor i1 %dpb_first, true
  %do_clr_kf = and i1 %is_kf_sw, %not_first
  br i1 %do_clr_kf, label %dpb_clr, label %dpb_cp

dpb_clr:
  %ds64_c = zext i32 %ds to i64
  %p_dy_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %ds64_c
  %p_du_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %ds64_c
  %p_dv_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %ds64_c
  %p_dvld_c = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %ds64_c
  store ptr null, ptr %p_dy_c, align 8
  store ptr null, ptr %p_du_c, align 8
  store ptr null, ptr %p_dv_c, align 8
  store i32 0, ptr %p_dvld_c, align 4
  %not_bit_c = xor i32 %bit, -1
  %p_lrm_c   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 72
  %lrm_old_c = load i32, ptr %p_lrm_c, align 4
  %lrm_new_c = and i32 %lrm_old_c, %not_bit_c
  store i32 %lrm_new_c, ptr %p_lrm_c, align 4
  %p_im_c    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 108
  %im_old_c  = load i32, ptr %p_im_c, align 4
  %im_new_c  = and i32 %im_old_c, %not_bit_c
  store i32 %im_new_c, ptr %p_im_c, align 4
  %p_dlrb_c  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 167, i64 %ds64_c, i64 0
  call void @llvm.memset.p0.i64(ptr align 1 %p_dlrb_c, i8 0, i64 320, i1 false)
  br label %dpb_next

dpb_cp:
  %ds64 = zext i32 %ds to i64
  %p_dy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %ds64
  %p_du = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %ds64
  %p_dv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %ds64
  store ptr %fby, ptr %p_dy, align 8
  store ptr %fbu, ptr %p_du, align 8
  store ptr %fbv, ptr %p_dv, align 8
  %p_do = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %ds64
  %p_dq = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 11, i64 %ds64
  %p_dvld = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %ds64
  %p_dft = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 38, i64 %ds64
  %p_dcc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 39, i64 %ds64, i64 0
  %p_dci = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 40, i64 %ds64, i64 0
  %p_dct = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 42, i64 %ds64, i64 0
  %p_sctx = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %p_dcpal = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 43, i64 %ds64, i64 0
  %p_scpal = call ptr @avm_v15_get_pal_cdf(ptr %core)
  %p_dcpdr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 51, i64 %ds64, i64 0
  %p_dcpduv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 104, i64 %ds64, i64 0
  store i32 %oh, ptr %p_do, align 4
  store i32 %dpb_q_use, ptr %p_dq, align 4
  store i32 1, ptr %p_dvld, align 4
  store i32 %ftype, ptr %p_dft, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcc, ptr align 2 %core, i64 15292, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dci, ptr align 2 %ictx, i64 1534, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dct, ptr align 2 %p_sctx, i64 672, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcpal, ptr align 2 %p_scpal, i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcpdr, ptr align 2 %p_cpd, i64 528, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcpduv, ptr align 2 %p_cpduv, i64 528, i1 false)
  %p_dcpex = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 102, i64 %ds64, i64 0
  %p_dcp4w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 102, i64 %ds64, i64 336
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcpex, ptr align 2 %p_cpe, i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcp4w, ptr align 2 %p_cp4, i64 336, i1 false)
  %p_dcpexuv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 107, i64 %ds64, i64 0
  %p_dcp4wuv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 107, i64 %ds64, i64 336
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcpexuv, ptr align 2 %p_cpeuv, i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcp4wuv, ptr align 2 %p_cp4uv, i64 336, i1 false)
  %p_dc111 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %ds64, i64 0
  %p_dc114 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %ds64, i64 52
  %p_dc115 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 116, i64 %ds64, i64 88
  %p_sc111 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 111
  %p_sc114 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 114
  %p_sc115 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 115
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc111, ptr align 2 %p_sc111, i64 52, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc114, ptr align 2 %p_sc114, i64 36, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc115, ptr align 2 %p_sc115, i64 48, i1 false)
  %p_dc117 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 118, i64 %ds64, i64 0
  %p_sc117 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 117
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc117, ptr align 2 %p_sc117, i64 324, i1 false)
  %p_dc120 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 121, i64 %ds64, i64 0
  %p_sc120 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 120
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc120, ptr align 2 %p_sc120, i64 480, i1 false)
  %p_dc122 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 123, i64 %ds64, i64 0
  %p_sc122 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 122
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc122, ptr align 2 %p_sc122, i64 100, i1 false)
  %p_dc124 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 125, i64 %ds64, i64 0
  %p_sc124 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 124
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc124, ptr align 2 %p_sc124, i64 80, i1 false)
  %p_dc126 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 127, i64 %ds64, i64 0
  %p_sc126 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 126
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc126, ptr align 2 %p_sc126, i64 340, i1 false)
  %p_dc147 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 147, i64 %ds64, i64 0
  %p_sc146 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 146, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc147, ptr align 2 %p_sc146, i64 84, i1 false)
  %p_dc150 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 150, i64 %ds64, i64 0
  %p_sc149 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 149, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc150, ptr align 2 %p_sc149, i64 504, i1 false)
  %p_dc152 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 152, i64 %ds64, i64 0
  %p_sc151 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 151, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc152, ptr align 2 %p_sc151, i64 24, i1 false)
  %p_dc_cc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 128, i64 %ds64, i64 0
  %p_sc_cc = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 105, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc_cc, ptr align 2 %p_sc_cc, i64 72, i1 false)
  %p_dc_gd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 129, i64 %ds64, i64 0
  %p_sc_gd = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 109, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc_gd, ptr align 2 %p_sc_gd, i64 12, i1 false)
  %p_dc_cd0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %ds64, i64 0
  %p_dc_cd1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %ds64, i64 48
  %p_dc_ibc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 158, i64 %ds64, i64 192
  %p_sc_cd0 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 118, i64 0
  %p_sc_cd1 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 119, i64 0
  %p_sc_ibc = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 122, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc_cd0, ptr align 2 %p_sc_cd0, i64 48, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc_cd1, ptr align 2 %p_sc_cd1, i64 144, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc_ibc, ptr align 2 %p_sc_ibc, i64 36, i1 false)
  %p_dc_161 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 163, i64 %ds64, i64 0
  %p_dc_162 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 163, i64 %ds64, i64 60
  %p_sc_161 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 161, i64 0
  %p_sc_162 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 162, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc_161, ptr align 2 %p_sc_161, i64 60, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dc_162, ptr align 2 %p_sc_162, i64 724, i1 false)
  %p_dc_cp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 131, i64 %ds64, i64 0
  %p_sc_cp = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 130, i64 0, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_dc_cp, ptr align 1 %p_sc_cp, i64 240, i1 false)
  %p_dc_lrb = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 167, i64 %ds64, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_dc_lrb, ptr align 1 %lr_flt16, i64 320, i1 false)
  %p_dc_cm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 133, i64 %ds64, i64 0
  %p_sc_cm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 132, i64 0, i64 0
  call void @llvm.memset.p0.i64(ptr align 1 %p_dc_cm, i8 0, i64 1536, i1 false)
  br label %cm_pk_lp
cm_pk_lp:
  %cpi = phi i32 [ 0, %dpb_cp ], [ %cpin, %cm_pk_nx ]
  %cpi_d = icmp sge i32 %cpi, 12288
  br i1 %cpi_d, label %cm_pk_done, label %cm_pk_bd
cm_pk_bd:
  %cpi64 = zext i32 %cpi to i64
  %p_cps = getelementptr inbounds i8, ptr %p_sc_cm, i64 %cpi64
  %cpv8  = load i8, ptr %p_cps, align 1
  %cpv_nz = icmp ne i8 %cpv8, 0
  br i1 %cpv_nz, label %cm_pk_set, label %cm_pk_nx
cm_pk_set:
  %cpi_b = lshr i32 %cpi, 3
  %cpi_bit = and i32 %cpi, 7
  %cpi_b64 = zext i32 %cpi_b to i64
  %p_cpd_b = getelementptr inbounds i8, ptr %p_dc_cm, i64 %cpi_b64
  %cpd_o8 = load i8, ptr %p_cpd_b, align 1
  %cpd_o  = zext i8 %cpd_o8 to i32
  %cpd_sh = shl i32 1, %cpi_bit
  %cpd_n  = or i32 %cpd_o, %cpd_sh
  %cpd_n8 = trunc i32 %cpd_n to i8
  store i8 %cpd_n8, ptr %p_cpd_b, align 1
  br label %cm_pk_nx
cm_pk_nx:
  %cpin = add nuw nsw i32 %cpi, 1
  br label %cm_pk_lp
cm_pk_done:
  %p_dccp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 58, i64 %ds64, i64 0
  %p_dccp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 58, i64 %ds64, i64 174
  %p_sccp0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 0
  %p_sccp1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 56, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dccp0, ptr align 2 %p_sccp0, i64 174, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dccp1, ptr align 2 %p_sccp1, i64 108, i1 false)
  %p_dcskm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 70, i64 %ds64, i64 0
  %p_scskm = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 68, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcskm, ptr align 2 %p_scskm, i64 72, i1 false)
  %p_dccfl0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %ds64, i64 0
  %p_dccfl1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %ds64, i64 24
  %p_sdqc   = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 55, i64 0
  %p_scflc  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 57, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dccfl0, ptr align 2 %p_sdqc,  i64 24,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dccfl1, ptr align 2 %p_scflc, i64 216, i1 false)
  %p_dccfl2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %ds64, i64 240
  %p_stxc   = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 65, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dccfl2, ptr align 2 %p_stxc,  i64 102, i1 false)
  %p_dclrc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 71, i64 %ds64, i64 342
  %p_slrc_s = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 68, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dclrc,  ptr align 2 %p_slrc_s, i64 12, i1 false)
  %p_dccwpc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 76, i64 %ds64, i64 0
  %p_sccwpc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 75, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dccwpc, ptr align 2 %p_sccwpc, i64 48, i1 false)
  %p_dcjmsc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 78, i64 %ds64, i64 0
  %p_scjmsc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 77, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcjmsc, ptr align 2 %p_scjmsc, i64 18, i1 false)
  %p_dcrmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 80, i64 %ds64, i64 0
  %p_scrmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcrmvc, ptr align 2 %p_scrmvc, i64 84, i1 false)
  %p_dctp0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %ds64, i64 0
  %p_dctp1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %ds64, i64 216
  %p_dctp2  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 81, i64 %ds64, i64 832
  %p_sctp0  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 72, i64 0
  %p_sctp1  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 73, i64 0
  %p_sctp2  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 74, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dctp0, ptr align 2 %p_sctp0, i64 216, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dctp1, ptr align 2 %p_sctp1, i64 616, i1 false)
  %p_dctf0  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %ds64, i64 0
  %p_dctf1  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %ds64, i64 108
  %p_dctf2  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 135, i64 %ds64, i64 416
  %p_sctf0  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 114, i64 0
  %p_sctf1  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 115, i64 0
  %p_sctf2  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 116, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dctf0, ptr align 2 %p_sctf0, i64 108, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dctf1, ptr align 2 %p_sctf1, i64 308, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dctf2, ptr align 2 %p_sctf2, i64 24,  i1 false)
  %p_dcf76 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 0
  %p_dcf77 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 288
  %p_dcf78 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 336
  %p_dcf82 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 372
  %p_dcf83 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 408
  %p_dcf84 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 428
  %p_dcf85 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 588
  %p_dcf86 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 610
  %p_dcf87 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 626
  %p_scf76 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 76, i64 0
  %p_scf77 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 77, i64 0
  %p_scf78 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 78, i64 0
  %p_scf82 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 82, i64 0
  %p_scf83 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 83, i64 0
  %p_scf84 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 84, i64 0
  %p_scf85 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 85, i64 0
  %p_scf86 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 86, i64 0
  %p_scf87 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 87, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf76, ptr align 2 %p_scf76, i64 288, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf77, ptr align 2 %p_scf77, i64 48,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf78, ptr align 2 %p_scf78, i64 36,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf82, ptr align 2 %p_scf82, i64 36,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf83, ptr align 2 %p_scf83, i64 20,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf84, ptr align 2 %p_scf84, i64 160, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf85, ptr align 2 %p_scf85, i64 22,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf86, ptr align 2 %p_scf86, i64 16,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf87, ptr align 2 %p_scf87, i64 22,  i1 false)
  %p_dcf90  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 648
  %p_dcf91  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 660
  %p_dcf103 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 716
  %p_dcf104 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 728
  %p_scf90  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 90,  i64 0
  %p_scf91  = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 91,  i64 0
  %p_scf103 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 103, i64 0
  %p_scf104 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 104, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf90,  ptr align 2 %p_scf90,  i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf91,  ptr align 2 %p_scf91,  i64 56, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf103, ptr align 2 %p_scf103, i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf104, ptr align 2 %p_scf104, i64 48, i1 false)
  %p_dcf92 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 776
  %p_dcf93 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 902
  %p_dcf94 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 1238
  %p_dcf95 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 141, i64 %ds64, i64 1574
  %p_scf92 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 92, i64 0
  %p_scf93 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 93, i64 0
  %p_scf94 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 94, i64 0
  %p_scf95 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 95, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf92, ptr align 2 %p_scf92, i64 126, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf93, ptr align 2 %p_scf93, i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf94, ptr align 2 %p_scf94, i64 336, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcf95, ptr align 2 %p_scf95, i64 324, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dctp2, ptr align 2 %p_sctp2, i64 48,  i1 false)
  %p_dciic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 86, i64 %ds64, i64 0
  %p_sciic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dciic, ptr align 2 %p_sciic, i64 124, i1 false)
  %p_dcmcc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 89, i64 %ds64, i64 0
  %p_scmcc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 87, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcmcc, ptr align 2 %p_scmcc, i64 156, i1 false)
  %p_dcwdc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 99, i64 %ds64, i64 0
  %p_scwdc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 95, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_dcwdc, ptr align 2 %p_scwdc, i64 118, i1 false)
  ; Update dpb_lr_mask bit for slot ds (1 iff rst_ty == 2 && rst_yff != 0)
  %p_lrm_u  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 72
  %lrm_old  = load i32, ptr %p_lrm_u, align 4
  %not_bit  = xor i32 %bit, -1
  %lrm_clr  = and i32 %lrm_old, %not_bit
  %lr_ff_on = icmp ne i32 %lr_yff, 0
  %lr_sv_on = and i1 %lr_is_ns, %lr_ff_on
  %lrm_set  = or i32 %lrm_clr, %bit
  %lrm_new  = select i1 %lr_sv_on, i32 %lrm_set, i32 %lrm_clr
  store i32 %lrm_new, ptr %p_lrm_u, align 4
  ; Update dpb_implicit_mask bit ds (1 iff show_imm == 0 && show_imp != 0)
  %p_im_u   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 108
  %im_old   = load i32, ptr %p_im_u, align 4
  %im_clr   = and i32 %im_old, %not_bit
  %im_set   = or i32 %im_clr, %bit
  %is_nimm  = icmp eq i32 %show_imm, 0
  %is_simp  = icmp ne i32 %show_imp, 0
  %is_imp_b = and i1 %is_nimm, %is_simp
  %im_new   = select i1 %is_imp_b, i32 %im_set, i32 %im_clr
  store i32 %im_new, ptr %p_im_u, align 4
  br label %dpb_next

dpb_next:
  %dpb_first_n = phi i1 [ %dpb_first, %dpb_chk ], [ false, %cm_pk_done ], [ false, %dpb_clr ]
  %ds_n = add i32 %ds, 1
  br label %dpb_upd

ret_ok:
  %p_ft_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 16
  %ft_r0  = load i32, ptr %p_ft_r, align 4
  %ft_r1  = and i32 %ft_r0, 255
  %si_sh  = shl i32 %show_imp, 8
  %ft_r2  = or i32 %ft_r1, %si_sh
  store i32 %ft_r2, ptr %p_ft_r, align 4
  %is_shown = icmp ne i32 %show_imm, 0
  %rc_ok = select i1 %is_shown, i32 0, i32 1
  ret i32 %rc_ok
err_no_frame:
  ret i32 -1
err_no_seq:
  ret i32 -2
err_unsup:
  ret i32 -2
err_fh:
  ret i32 -3
}

define i32 @avm_v15_dec_get_oh(ptr %ictx, ptr %ohnb_out) {
entry:
  %p_co = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 110
  %co   = load i32, ptr %p_co, align 4
  %p_s32 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 32
  %ohnb0 = load i32, ptr %p_s32, align 4
  %ohnb  = and i32 %ohnb0, 255
  %p_ft  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 16
  %ft_v  = load i32, ptr %p_ft, align 4
  %si_m  = and i32 %ft_v, 256
  %pk    = or i32 %ohnb, %si_m
  store i32 %pk, ptr %ohnb_out, align 4
  ret i32 %co
}

; Pop next buffered show_implicit DPB frame in POC order.
; Returns 0 if a frame was popped into (*y_out_p, *u_out_p, *v_out_p, *w_out, *h_out),
; or 1 if none remain (and when has_max != 0, updates dpb_last_shown_oh = cur_frame_oh).
define i32 @avm_v15_dec_pop_implicit(ptr %ictx, i32 %has_max,
                                      ptr %y_out_p, ptr %u_out_p, ptr %v_out_p,
                                      ptr %w_out, ptr %h_out) {
entry:
  %p_im  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 108
  %p_lo  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 109
  %p_co  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 110
  %im    = load i32, ptr %p_im, align 4
  %last_o = load i32, ptr %p_lo, align 4
  %cur_o  = load i32, ptr %p_co, align 4
  %im_z = icmp eq i32 %im, 0
  br i1 %im_z, label %none, label %scan_prep

scan_prep:
  %p_s32 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 32
  %ohnb  = load i32, ptr %p_s32, align 4
  %oh_ok = icmp sgt i32 %ohnb, 0
  %oh_cl = select i1 %oh_ok, i32 %ohnb, i32 8
  %sh_amt = sub i32 32, %oh_cl
  %hm_b  = icmp ne i32 %has_max, 0
  br label %scan_loop

scan_loop:
  %n       = phi i32 [ 0, %scan_prep ], [ %n_nxt, %scan_next ]
  %cand_n  = phi i32 [ -1, %scan_prep ], [ %cand_n_nxt, %scan_next ]
  %cand_oh = phi i32 [ %cur_o, %scan_prep ], [ %cand_oh_nxt, %scan_next ]
  %done    = icmp sge i32 %n, 8
  br i1 %done, label %scan_done, label %scan_chk

scan_chk:
  %bit  = shl i32 1, %n
  %hbit = and i32 %im, %bit
  %on   = icmp ne i32 %hbit, 0
  br i1 %on, label %scan_vld, label %scan_skip

scan_vld:
  %n64  = zext i32 %n to i64
  %p_nv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 12, i64 %n64
  %nv   = load i32, ptr %p_nv, align 4
  %nv_ok = icmp ne i32 %nv, 0
  br i1 %nv_ok, label %scan_oh, label %scan_skip

scan_oh:
  %p_no = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %n64
  %noh  = load i32, ptr %p_no, align 4
  br i1 %hm_b, label %chk_gt_last, label %chk_cand

chk_gt_last:
  %d0_0 = sub i32 %noh, %last_o
  %d0_1 = shl i32 %d0_0, %sh_amt
  %d0   = ashr i32 %d0_1, %sh_amt
  %gt_l = icmp sgt i32 %d0, 0
  br i1 %gt_l, label %chk_cand, label %scan_skip

chk_cand:
  %no_c = icmp eq i32 %cand_n, -1
  %lt_max_chk = or i1 %hm_b, true
  br i1 %no_c, label %chk_vs_cur, label %chk_vs_cand

chk_vs_cur:
  br i1 %hm_b, label %cmp_cur, label %take_cand

cmp_cur:
  %dc_0 = sub i32 %noh, %cur_o
  %dc_1 = shl i32 %dc_0, %sh_amt
  %dc   = ashr i32 %dc_1, %sh_amt
  %lt_c = icmp slt i32 %dc, 0
  br i1 %lt_c, label %take_cand, label %scan_skip

chk_vs_cand:
  %da_0 = sub i32 %noh, %cand_oh
  %da_1 = shl i32 %da_0, %sh_amt
  %da   = ashr i32 %da_1, %sh_amt
  %lt_a = icmp slt i32 %da, 0
  br i1 %lt_a, label %take_cand, label %scan_skip

take_cand:
  br label %scan_next

scan_skip:
  br label %scan_next

scan_next:
  %cand_n_nxt  = phi i32 [ %n, %take_cand ], [ %cand_n, %scan_skip ]
  %cand_oh_nxt = phi i32 [ %noh, %take_cand ], [ %cand_oh, %scan_skip ]
  %n_nxt       = add nuw nsw i32 %n, 1
  br label %scan_loop

scan_done:
  %found = icmp sge i32 %cand_n, 0
  br i1 %found, label %emit, label %none

emit:
  %c64 = zext i32 %cand_n to i64
  %p_cy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 7, i64 %c64
  %p_cu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 8, i64 %c64
  %p_cv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 9, i64 %c64
  %cy = load ptr, ptr %p_cy, align 8
  %cu = load ptr, ptr %p_cu, align 8
  %cv = load ptr, ptr %p_cv, align 8
  store ptr %cy, ptr %y_out_p, align 8
  store ptr %cu, ptr %u_out_p, align 8
  store ptr %cv, ptr %v_out_p, align 8
  %p_sw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_sh = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %sw_v = load i32, ptr %p_sw, align 4
  %sh_v = load i32, ptr %p_sh, align 4
  store i32 %sw_v, ptr %w_out, align 4
  store i32 %sh_v, ptr %h_out, align 4
  store i32 %cand_oh, ptr %p_lo, align 4
  br label %clr_loop

clr_loop:
  %m     = phi i32 [ 0, %emit ], [ %m_nxt, %clr_next ]
  %im_cl = phi i32 [ %im, %emit ], [ %im_cl_nxt, %clr_next ]
  %cdone = icmp sge i32 %m, 8
  br i1 %cdone, label %clr_done, label %clr_chk

clr_chk:
  %mbit = shl i32 1, %m
  %m64  = zext i32 %m to i64
  %p_mo = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 10, i64 %m64
  %moh  = load i32, ptr %p_mo, align 4
  %same = icmp eq i32 %moh, %cand_oh
  %mnot = xor i32 %mbit, -1
  %imc  = and i32 %im_cl, %mnot
  %im_cl_nxt = select i1 %same, i32 %imc, i32 %im_cl
  br label %clr_next

clr_next:
  %m_nxt = add nuw nsw i32 %m, 1
  br label %clr_loop

clr_done:
  store i32 %im_cl, ptr %p_im, align 4
  ret i32 0

none:
  %upd_lo = icmp ne i32 %has_max, 0
  br i1 %upd_lo, label %set_lo, label %ret1
set_lo:
  store i32 %cur_o, ptr %p_lo, align 4
  br label %ret1
ret1:
  ret i32 1
}

declare void @avm_v15_decode_partition(ptr, ptr, i32, i32, i32)
