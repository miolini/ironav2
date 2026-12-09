; IronAV2 — Pure LLVM 23 IR AV2 Superblock Quadtree (256x256..4x4) I+P Codec v2
; Supports arbitrary native resolutions (1920x1080, 1080x1920, 3840x2160 4K+)
; across 5 kbit/s .. 5000 kbit/s with ZERO resolution downscaling.
;
; Upgraded AV2-style coding tools (100% pure LLVM 23 IR, native + wasm32):
;   - Smooth Bilinear Planar Intra Prediction (top + left edge interpolation)
;   - Coarse-Grid 4x4 2D DCT + Bilinear Upsample on ALL leaves (8x8..64x64) + exact 4x4 DCT
;   - 3-Step Diamond Integer-Pel Motion Estimation & Motion Compensation (ME/MC) on P-frames
;   - In-Loop 4-Tap Edge-Adaptive Deblocking Filter (bit-exact in encoder & decoder, 0 drift)
;   - 15-bit Adaptive MSAC Entropy Coding for quadtree, MVs, and TXB coefficients

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%Av2MsacEnc = type { i64, i32, i32, ptr, i64, i64, i32 }
%Av2TxbCdfs = type { [3 x i16], [6 x i16], [4 x i16], [5 x i16], [5 x i16], [3 x i16] }
%Av2Txb8Cdfs = type { [3 x i16], [8 x i16], [8 x [4 x i16]], [41 x [5 x i16]], [11 x [5 x i16]], [3 x i16], [6 x [3 x i16]] }
%Av2FrameContext = type {
  [4 x [9 x i16]], [7 x i16], [5 x i16], [3 x i16],
  [5 x i16], [5 x i16], [3 x i16], [9 x i16], [3 x i16], %Av2TxbCdfs
}

; Adaptive CDF bank for quadtree + MV coding:
;   0: [7 x [3 x i16]] split_cdf (binary per depth 0..6)
;   1: [7 x [5 x i16]] pmode_cdf (4-ary SKIP/INTER/SPLIT/INTRA per depth 0..6)
;   2: [3 x i16] nz_cdf (is sint non-zero)
;   3: [3 x i16] sign_cdf (sign bit)
;   4: [3 x i16] mag_cdf (Exp-Golomb prefix bit)
;   5: [3 x i16] has_res_cdf (1-bit pure-MC skip vs residual)
;   6: [3 x i16] has_hf_cdf (1-bit high-freq TR/BL skip for 8x8/16x16 DCT)
;   7: [6 x i16] imode_cdf (5-ary intra prediction mode: 0=Planar, 1=V, 2=H, 3=Paeth, 4=Diag45)
;   8: [3 x i16] has_hf2_cdf (1-bit extended high-freq BR/HR/VB skip for 32x32 DCT)
;   9: %Av2TxbCdfs hf_txb_cdf (dedicated adaptive TXB CDFs for sparse HF sub-bands TR/BL/BR/HR/VB)
;  10: [4 x i16] ref_mode_cdf (3-ary inter ref mode: 0=LAST, 1=GOLDEN, 2=COMPOUND (LAST+GOLDEN+1)>>1)
;  11: [5 x i16] mv_joint_cdf (4-ary AV2 MV_JOINT for ref0: 0=ZERO, 1=H_ONLY, 2=V_ONLY, 3=BOTH)
;  12: [5 x i16] mv_joint_r1_cdf (4-ary AV2 MV_JOINT for ref1 delta: 0=ZERO, 1=H_ONLY, 2=V_ONLY, 3=BOTH)
;  13: %Av2Txb8Cdfs txb16_cdf (AV2 unified 8x8 context-adaptive Level-Map TXB for dct16/32)
;  14: %Av2Txb8Cdfs txb4_cdf  (AV2 4x4 context-adaptive Level-Map TXB for fast4/coarse/dct32-HR/VB)
;  15: %Av2Txb8Cdfs txb8_cdf  (AV2 dedicated 8x8 context-adaptive Level-Map TXB for dct8)
;  16: [9 x i16] mv_class_cdf (8-ary AV2 MV_CLASS 0..7 for non-zero MV magnitudes)
;  17: %Av2Txb8Cdfs txb_hf_cdf (dedicated 8x8 context-adaptive Level-Map TXB for sparse HR band)
;  18: [9 x i16] mv_class_r1_cdf (dedicated 8-ary AV2 MV_CLASS for ref1 delta MVs)
;  19: %Av2Txb8Cdfs txb_vb_cdf (dedicated 8x8 context-adaptive Level-Map TXB for VB band)
%QtCdfBank = type { [7 x [3 x i16]], [7 x [7 x i16]], [3 x i16], [3 x i16], [3 x i16], [5 x [3 x i16]], [3 x i16], [16 x i16], [2 x [3 x i16]], %Av2TxbCdfs, [3 x [4 x i16]], [5 x i16], [5 x i16], %Av2Txb8Cdfs, %Av2Txb8Cdfs, %Av2Txb8Cdfs, [9 x i16], %Av2Txb8Cdfs, [9 x i16], %Av2Txb8Cdfs, [2 x [9 x i16]], [4 x [3 x i16]], %Av2Txb8Cdfs, %Av2Txb8Cdfs, %Av2Txb8Cdfs, [3 x i16], [3 x i16], [3 x i16], [9 x i16], [3 x i16], %Av2Txb8Cdfs, %Av2Txb8Cdfs, %Av2Txb8Cdfs, [5 x i16], [10 x i16], [10 x i16], [3 x i16], [3 x [6 x i16]], i32 }

; AV2 3rd-Reference (LAST2 = P[t-4]) per-plane pointers for P2 frames (dt == 3)
@qt_enc_last2_y = internal global ptr null, align 8
@qt_enc_last2_u = internal global ptr null, align 8
@qt_enc_last2_v = internal global ptr null, align 8
@qt_dec_last2_y = internal global ptr null, align 8
@qt_dec_last2_u = internal global ptr null, align 8
@qt_dec_last2_v = internal global ptr null, align 8
@qt_enc_lowbr  = internal global i32 0, align 4

define void @av2_qt_set_enc_last2(ptr %ly, ptr %lu, ptr %lv) {
entry:
  store ptr %ly, ptr @qt_enc_last2_y, align 8
  store ptr %lu, ptr @qt_enc_last2_u, align 8
  store ptr %lv, ptr @qt_enc_last2_v, align 8
  ret void
}

define void @av2_qt_set_dec_last2(ptr %ly, ptr %lu, ptr %lv) {
entry:
  store ptr %ly, ptr @qt_dec_last2_y, align 8
  store ptr %lu, ptr @qt_dec_last2_u, align 8
  store ptr %lv, ptr @qt_dec_last2_v, align 8
  ret void
}

define internal ptr @qt_get_enc_last2(i32 %plane) alwaysinline {
entry:
  %is0 = icmp eq i32 %plane, 0
  %is1 = icmp eq i32 %plane, 1
  %py = load ptr, ptr @qt_enc_last2_y, align 8
  %pu = load ptr, ptr @qt_enc_last2_u, align 8
  %pv = load ptr, ptr @qt_enc_last2_v, align 8
  %p1 = select i1 %is1, ptr %pu, ptr %pv
  %p0 = select i1 %is0, ptr %py, ptr %p1
  ret ptr %p0
}

define internal ptr @qt_get_dec_last2(i32 %plane) alwaysinline {
entry:
  %is0 = icmp eq i32 %plane, 0
  %is1 = icmp eq i32 %plane, 1
  %py = load ptr, ptr @qt_dec_last2_y, align 8
  %pu = load ptr, ptr @qt_dec_last2_u, align 8
  %pv = load ptr, ptr @qt_dec_last2_v, align 8
  %p1 = select i1 %is1, ptr %pu, ptr %pv
  %p0 = select i1 %is0, ptr %py, ptr %p1
  ret ptr %p0
}

; AV2 Section 7.21 primary_ref_frame per-tile temporal CDF persistence caches
; Separate encoder/decoder & Luma/Chroma banks: [2 (P2=0, B1=1) x 32 (tile_idx=(y0>>6)&31)]
@qt_enc_y_cdf_cache = internal global [2 x [32 x %QtCdfBank]] zeroinitializer, align 16
@qt_enc_y_cdf_valid = internal global [2 x [32 x i32]] zeroinitializer, align 16
@qt_enc_c_cdf_cache = internal global [2 x [32 x %QtCdfBank]] zeroinitializer, align 16
@qt_enc_c_cdf_valid = internal global [2 x [32 x i32]] zeroinitializer, align 16
@qt_dec_y_cdf_cache = internal global [2 x [32 x %QtCdfBank]] zeroinitializer, align 16
@qt_dec_y_cdf_valid = internal global [2 x [32 x i32]] zeroinitializer, align 16
@qt_dec_c_cdf_cache = internal global [2 x [32 x %QtCdfBank]] zeroinitializer, align 16
@qt_dec_c_cdf_valid = internal global [2 x [32 x i32]] zeroinitializer, align 16

declare ptr @malloc(i64)
declare void @free(ptr)
declare void @llvm.memset.p0.i64(ptr writeonly, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

declare void @av2_msac_enc_init(ptr, ptr, i64, i32)
declare i32 @ironav2_metal_me_lookup(ptr, i32, i32, ptr, ptr)
declare i32 @ironav2_metal_me_lookup_sr(ptr, ptr, i32, i32, ptr, ptr)
declare i32 @ironav2_metal_cdef_plane(ptr, i32, i32, i32)
declare i32 @ironav2_metal_cdef_2planes(ptr, ptr, i32, i32, i32, i32)
declare void @av2_msac_encode_symbol_adapt(ptr, i32, ptr, i32)
declare void @av2_msac_encode_bool_equi(ptr, i32)
declare i64 @av2_msac_enc_finish(ptr)

declare void @av2_msac_init(ptr, ptr, i64, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)
declare i32 @av2_msac_decode_bool_equi(ptr)

declare void @av2_cdf_ctx_init_default(ptr, i32)
declare void @av2_txb_cdfs_init(ptr)
declare void @av2_txb_msac_encode_4x4(ptr, ptr, ptr)
declare void @av2_txb_msac_decode_4x4(ptr, ptr, ptr)
declare void @av2_txb8_cdfs_init(ptr, i32)
declare void @av2_txb_msac_encode_8x8_ctx(ptr, ptr, ptr, i32)
declare void @av2_txb_msac_decode_8x8_ctx(ptr, ptr, ptr, i32)
declare void @av2_txb_msac_encode_8x8_col(ptr, ptr, ptr, i32)
declare void @av2_txb_msac_decode_8x8_col(ptr, ptr, ptr, i32)
declare void @av2_txb_msac_encode_8x8_row(ptr, ptr, ptr, i32)
declare void @av2_txb_msac_decode_8x8_row(ptr, ptr, ptr, i32)
declare void @av2_txb_msac_encode_8x8_sc(ptr, ptr, ptr, i32, i32)
declare void @av2_txb_msac_decode_8x8_sc(ptr, ptr, ptr, i32, i32)
declare void @av2_txb_msac_encode_4x4_ctx(ptr, ptr, ptr, i32)
declare void @av2_txb_msac_decode_4x4_ctx(ptr, ptr, ptr, i32)

declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_idct4x4(ptr, ptr)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)
declare void @av2_fdct8x8(ptr, ptr)
declare void @av2_idct8x8(ptr, ptr)
declare void @av2_quantize8x8(ptr, ptr, i32, i32)
declare void @av2_dequantize8x8(ptr, ptr, i32, i32)
declare void @av2_fdct16x16(ptr, ptr)
declare void @av2_idct16x16(ptr, ptr)
declare void @av2_ftx16x16(ptr, ptr, i32)
declare void @av2_itx16x16(ptr, ptr, i32, i32)
declare void @av2_quantize16x16(ptr, ptr, i32, i32)
declare void @av2_dequantize16x16(ptr, ptr, i32, i32)
declare void @av2_fdct32x32(ptr, ptr)
declare void @av2_idct32x32(ptr, ptr)
declare void @av2_idct32x32_8x8(ptr, ptr)
declare void @av2_fdct32x32_24(ptr, ptr)
declare void @av2_idct32x32_24(ptr, ptr)
declare void @av2_qt_pool_dispatch(ptr, ptr, i64, i32)
declare void @av2_ftx32x32_24(ptr, ptr, i32)
declare void @av2_ftx32_row24(ptr, ptr, i32)
declare void @av2_ftx32_col24(ptr, ptr, i32)
declare void @av2_itx32x32_24(ptr, ptr, i32, i32)
declare void @av2_fdct64x64_16(ptr, ptr)
declare void @av2_idct64x64_16(ptr, ptr)
declare void @av2_idct64x64_8(ptr, ptr)
declare i32 @av2_qindex_to_step(i32)
declare void @av2_inter_opfl_block_u8(ptr, ptr, i32, i32, i32, i32, i32)

define internal i32 @qt_clamp(i32 %v, i32 %lo, i32 %hi) alwaysinline {
entry:
  %lt = icmp slt i32 %v, %lo
  %v1 = select i1 %lt, i32 %lo, i32 %v
  %gt = icmp sgt i32 %v1, %hi
  %v2 = select i1 %gt, i32 %hi, i32 %v1
  ret i32 %v2
}

define internal i32 @qt_clamp255(i32 %v) alwaysinline {
entry:
  %r = call i32 @qt_clamp(i32 %v, i32 0, i32 255)
  ret i32 %r
}

define internal i32 @qt_min(i32 %a, i32 %b) alwaysinline {
entry:
  %lt = icmp slt i32 %a, %b
  %r = select i1 %lt, i32 %a, i32 %b
  ret i32 %r
}

define internal i32 @qt_dc_qstep(i32 %qstep) alwaysinline {
entry:
  %d = lshr i32 %qstep, 3
  %lt1 = icmp slt i32 %d, 1
  %r = select i1 %lt1, i32 1, i32 %d
  ret i32 %r
}

define internal i32 @qt_abs(i32 %v) alwaysinline {
entry:
  %neg = icmp slt i32 %v, 0
  %nv = sub i32 0, %v
  %r = select i1 %neg, i32 %nv, i32 %v
  ret i32 %r
}

define internal ptr @qt_hr_cdf(ptr %bank, i32 %bw, i32 %bh) alwaysinline {
entry:
  %gt = icmp sgt i32 %bw, %bh
  %mx = select i1 %gt, i32 %bw, i32 %bh
  %is64 = icmp sge i32 %mx, 64
  %is32 = icmp sge i32 %mx, 32
  %is16 = icmp sge i32 %mx, 16
  %is8  = icmp sge i32 %mx, 8
  %c3 = select i1 %is8,  i32 3, i32 4
  %c2 = select i1 %is16, i32 2, i32 %c3
  %c1 = select i1 %is32, i32 1, i32 %c2
  %c0 = select i1 %is64, i32 0, i32 %c1
  %p = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 5, i32 %c0, i32 0
  ret ptr %p
}

define internal ptr @qt_rm_cdf(ptr %bank, i32 %bw, i32 %bh, i32 %dt) alwaysinline {
entry:
  %gt = icmp sgt i32 %bw, %bh
  %mx = select i1 %gt, i32 %bw, i32 %bh
  %is64 = icmp sge i32 %mx, 64
  %is32 = icmp sge i32 %mx, 32
  %c1 = select i1 %is32, i32 1, i32 2
  %c0 = select i1 %is64, i32 0, i32 %c1
  %is5 = icmp eq i32 %dt, 3
  %p3 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 10, i32 %c0, i32 0
  %p5 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 37, i32 %c0, i32 0
  %p = select i1 %is5, ptr %p5, ptr %p3
  ret ptr %p
}

define internal void @qt_cdf_init(ptr %bank) {
entry:
  br label %dl
dl:
  %d = phi i32 [ 0, %entry ], [ %dn, %dl ]
  %ps0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %d, i32 0
  %ps1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %d, i32 1
  %ps2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %d, i32 2
  store i16 16384, ptr %ps0, align 2
  store i16 0, ptr %ps1, align 2
  store i16 0, ptr %ps2, align 2

  %pm0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 0
  %pm1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 1
  %pm2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 2
  %pm3 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 3
  %pm4 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 4
  %pm5 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 5
  %pm6 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 6
  %is_leaf_d = icmp eq i32 %d, 6
  %pm1_v = select i1 %is_leaf_d, i16 0, i16 8192
  %pm2_v = select i1 %is_leaf_d, i16 0, i16 2048
  %pm3_v = select i1 %is_leaf_d, i16 0, i16 512
  %pm4_v = select i1 %is_leaf_d, i16 0, i16 128
  store i16 24576, ptr %pm0, align 2
  store i16 %pm1_v, ptr %pm1, align 2
  store i16 %pm2_v, ptr %pm2, align 2
  store i16 %pm3_v, ptr %pm3, align 2
  store i16 %pm4_v, ptr %pm4, align 2
  store i16 0, ptr %pm5, align 2
  store i16 0, ptr %pm6, align 2

  %dn = add i32 %d, 1
  %dc = icmp slt i32 %dn, 7
  br i1 %dc, label %dl, label %rest
rest:
  %nz0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2, i32 0
  %nz1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2, i32 1
  %nz2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2, i32 2
  store i16 16384, ptr %nz0, align 2
  store i16 0, ptr %nz1, align 2
  store i16 0, ptr %nz2, align 2

  %sg0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3, i32 0
  %sg1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3, i32 1
  %sg2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3, i32 2
  store i16 16384, ptr %sg0, align 2
  store i16 0, ptr %sg1, align 2
  store i16 0, ptr %sg2, align 2

  %mg0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4, i32 0
  %mg1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4, i32 1
  %mg2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4, i32 2
  store i16 16384, ptr %mg0, align 2
  store i16 0, ptr %mg1, align 2
  store i16 0, ptr %mg2, align 2

  br label %hri_l
hri_l:
  %hri = phi i32 [ 0, %rest ], [ %hrin, %hri_l ]
  %phr_i = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 5, i32 %hri
  store [3 x i16] [i16 16384, i16 0, i16 0], ptr %phr_i, align 2
  %hrin = add i32 %hri, 1
  %hric = icmp slt i32 %hrin, 5
  br i1 %hric, label %hri_l, label %hri_done
hri_done:

  %hf0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 6, i32 0
  %hf1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 6, i32 1
  %hf2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 6, i32 2
  store i16 24576, ptr %hf0, align 2
  store i16 0, ptr %hf1, align 2
  store i16 0, ptr %hf2, align 2

  %p_im_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 7
  store [16 x i16] [i16 28672, i16 25600, i16 22528, i16 20480, i16 18432, i16 16384, i16 14336, i16 12288, i16 10240, i16 8192, i16 6144, i16 4096, i16 2560, i16 1280, i16 0, i16 0], ptr %p_im_init, align 2

  %hf2_a = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 8, i32 0
  %hf2_b = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 8, i32 1
  store [3 x i16] [i16 28672, i16 0, i16 0], ptr %hf2_a, align 2
  store [3 x i16] [i16 28672, i16 0, i16 0], ptr %hf2_b, align 2
  %p_hftxb_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 9
  call void @av2_txb_cdfs_init(ptr %p_hftxb_init)
  %rm_a = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 10, i32 0
  %rm_b = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 10, i32 1
  %rm_c = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 10, i32 2
  store [4 x i16] [i16 20480, i16 10240, i16 0, i16 0], ptr %rm_a, align 2
  store [4 x i16] [i16 20480, i16 10240, i16 0, i16 0], ptr %rm_b, align 2
  store [4 x i16] [i16 20480, i16 10240, i16 0, i16 0], ptr %rm_c, align 2
  %mj0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11, i32 0
  %mj1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11, i32 1
  %mj2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11, i32 2
  %mj3 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11, i32 3
  %mj4 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11, i32 4
  store i16 16384, ptr %mj0, align 2
  store i16 10922, ptr %mj1, align 2
  store i16 5461,  ptr %mj2, align 2
  store i16 0,     ptr %mj3, align 2
  store i16 0,     ptr %mj4, align 2
  %mjr0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12, i32 0
  %mjr1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12, i32 1
  %mjr2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12, i32 2
  %mjr3 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12, i32 3
  %mjr4 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12, i32 4
  store i16 24576, ptr %mjr0, align 2
  store i16 16384, ptr %mjr1, align 2
  store i16 8192,  ptr %mjr2, align 2
  store i16 0,     ptr %mjr3, align 2
  store i16 0,     ptr %mjr4, align 2
  %p_txb8_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 13
  call void @av2_txb8_cdfs_init(ptr %p_txb8_init, i32 1)
  %p_txb4_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 14
  call void @av2_txb8_cdfs_init(ptr %p_txb4_init, i32 0)
  %p_txb8s_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 15
  call void @av2_txb8_cdfs_init(ptr %p_txb8s_init, i32 1)
  %p_mvc_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 16
  store [9 x i16] [i16 20480, i16 13312, i16 8192, i16 4096, i16 2048, i16 1024, i16 512, i16 0, i16 0], ptr %p_mvc_init, align 2
  %p_txbhf_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 17
  call void @av2_txb8_cdfs_init(ptr %p_txbhf_init, i32 1)
  %p_mvc1_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 18
  store [9 x i16] [i16 24576, i16 16384, i16 8192, i16 4096, i16 2048, i16 1024, i16 512, i16 0, i16 0], ptr %p_mvc1_init, align 2
  %p_txbvb_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 19
  call void @av2_txb8_cdfs_init(ptr %p_txbvb_init, i32 1)
  %p_mcy0_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 20, i32 0
  %p_mcy1_init = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 20, i32 1
  store [9 x i16] [i16 20480, i16 13312, i16 8192, i16 4096, i16 2048, i16 1024, i16 512, i16 0, i16 0], ptr %p_mcy0_init, align 2
  store [9 x i16] [i16 24576, i16 16384, i16 8192, i16 4096, i16 2048, i16 1024, i16 512, i16 0, i16 0], ptr %p_mcy1_init, align 2
  %p_ms0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 0
  %p_ms1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 1
  %p_ms2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 2
  %p_ms3 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 3
  store [3 x i16] [i16 16384, i16 0, i16 0], ptr %p_ms0, align 2
  store [3 x i16] [i16 16384, i16 0, i16 0], ptr %p_ms1, align 2
  store [3 x i16] [i16 16384, i16 0, i16 0], ptr %p_ms2, align 2
  store [3 x i16] [i16 16384, i16 0, i16 0], ptr %p_ms3, align 2
  %p_t16_tl = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 22
  call void @av2_txb8_cdfs_init(ptr %p_t16_tl, i32 1)
  %p_t16_hr = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 23
  call void @av2_txb8_cdfs_init(ptr %p_t16_hr, i32 1)
  %p_t16_vb = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 24
  call void @av2_txb8_cdfs_init(ptr %p_t16_vb, i32 1)
  %p_wcdf = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 25
  store [3 x i16] [i16 8192, i16 0, i16 0], ptr %p_wcdf, align 2
  %p_tx64 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 26
  store [3 x i16] [i16 16384, i16 0, i16 0], ptr %p_tx64, align 2
  %p_hf3 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 27
  store [3 x i16] [i16 8192, i16 0, i16 0], ptr %p_hf3, align 2
  %p_smc = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 28
  store [9 x i16] [i16 14336, i16 11264, i16 8192, i16 6144, i16 4096, i16 2560, i16 1280, i16 0, i16 0], ptr %p_smc, align 2
  %p_hf3d = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 29
  store [3 x i16] [i16 8192, i16 0, i16 0], ptr %p_hf3d, align 2
  %p_t32_br  = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 30
  call void @av2_txb8_cdfs_init(ptr %p_t32_br, i32 1)
  %p_t32_h3h = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 31
  call void @av2_txb8_cdfs_init(ptr %p_t32_h3h, i32 1)
  %p_t32_h3v = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 32
  call void @av2_txb8_cdfs_init(ptr %p_t32_h3v, i32 1)
  %p_dq = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 33
  store [5 x i16] [i16 24576, i16 16384, i16 8192, i16 0, i16 0], ptr %p_dq, align 2
  %p_tx32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 34
  store [10 x i16] [i16 20480, i16 17920, i16 15360, i16 12800, i16 10240, i16 7680, i16 5120, i16 2560, i16 0, i16 0], ptr %p_tx32, align 2
  %p_tx16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 35
  store [10 x i16] [i16 20480, i16 17920, i16 15360, i16 12800, i16 10240, i16 7680, i16 5120, i16 2560, i16 0, i16 0], ptr %p_tx16, align 2
  %p_tx32sp = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 36
  store [3 x i16] [i16 24576, i16 0, i16 0], ptr %p_tx32sp, align 2
  %p_rm5_0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 37, i32 0
  %p_rm5_1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 37, i32 1
  %p_rm5_2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 37, i32 2
  store [6 x i16] [i16 18000, i16 14000, i16 9000, i16 4500, i16 0, i16 0], ptr %p_rm5_0, align 2
  store [6 x i16] [i16 18000, i16 14000, i16 9000, i16 4500, i16 0, i16 0], ptr %p_rm5_1, align 2
  store [6 x i16] [i16 18000, i16 14000, i16 9000, i16 4500, i16 0, i16 0], ptr %p_rm5_2, align 2
  ret void
}

; M155: Exact Parseval pixel-domain R-D decision for AV2 VAR_TX (1x TX_32X32 vs 4x TX_16X16)
define internal i1 @qt_var_tx32_should_split(ptr %r32, ptr %c32, ptr %dq32, i32 %qstep) {
entry:
  %qs64 = sext i32 %qstep to i64
  %qs2 = mul i64 %qs64, %qs64
  %lam0 = mul i64 %qs2, 12
  %lam_px = ashr i64 %lam0, 12
  br label %g32_y
g32_y:
  %r = phi i32 [ 0, %entry ], [ %rn, %g32_ye ]
  %g32_y_acc = phi i64 [ 0, %entry ], [ %g32_x_acc, %g32_ye ]
  %nz32_y = phi i32 [ 0, %entry ], [ %nz32_x, %g32_ye ]
  %rs = shl i32 %r, 5
  br label %g32_x
g32_x:
  %c = phi i32 [ 0, %g32_y ], [ %cn, %g32_x ]
  %g32_c_acc = phi i64 [ %g32_y_acc, %g32_y ], [ %g32_x_acc, %g32_x ]
  %nz32_c = phi i32 [ %nz32_y, %g32_y ], [ %nz32_x, %g32_x ]
  %idx = add i32 %rs, %c
  %pdq = getelementptr inbounds i32, ptr %dq32, i32 %idx
  %dq = load i32, ptr %pdq, align 4
  %is_nz = icmp ne i32 %dq, 0
  %pc = getelementptr inbounds i32, ptr %c32, i32 %idx
  %cv = load i32, ptr %pc, align 4
  %c2 = shl i32 %cv, 1
  %dif = sub i32 %c2, %dq
  %dq64 = sext i32 %dq to i64
  %dif64 = sext i32 %dif to i64
  %term0 = mul i64 %dq64, %dif64
  %term = select i1 %is_nz, i64 %term0, i64 0
  %g32_x_acc = add i64 %g32_c_acc, %term
  %nzi = zext i1 %is_nz to i32
  %nz32_x = add i32 %nz32_c, %nzi
  %cn = add i32 %c, 1
  %xc = icmp slt i32 %cn, 24
  br i1 %xc, label %g32_x, label %g32_ye
g32_ye:
  %rn = add i32 %r, 1
  %yc = icmp slt i32 %rn, 24
  br i1 %yc, label %g32_y, label %g32_done
g32_done:
  %enough = icmp sge i32 %nz32_x, 6
  br i1 %enough, label %eval16_init, label %ret_no
ret_no:
  ret i1 false
eval16_init:
  %g32_px = ashr i64 %g32_x_acc, 10
  %nz32_64 = zext i32 %nz32_x to i64
  %rc32 = mul i64 %nz32_64, %lam_px
  %gain32 = sub i64 %g32_px, %rc32
  %q16_ac = shl i32 %qstep, 3
  %q16_h = lshr i32 %q16_ac, 2
  %q16_hf2 = add i32 %q16_ac, %q16_h
  %dc16_0 = shl i32 %qstep, 2
  %dc16_lt = icmp slt i32 %dc16_0, 16
  %dc16 = select i1 %dc16_lt, i32 16, i32 %dc16_0
  %dc16_r = lshr i32 %dc16, 1
  %ac16_r = lshr i32 %q16_ac, 1
  %hf16_r = lshr i32 %q16_hf2, 1
  %r16 = alloca [256 x i32], align 16
  %c16 = alloca [256 x i32], align 16
  br label %q_loop
q_loop:
  %qi = phi i32 [ 0, %eval16_init ], [ %qin, %q_next ]
  %g16_q = phi i64 [ 0, %eval16_init ], [ %g16_qn, %q_next ]
  %nz16_q = phi i32 [ 0, %eval16_init ], [ %nz16_qn, %q_next ]
  %qx_b = and i32 %qi, 1
  %qx = shl i32 %qx_b, 4
  %qy_b = lshr i32 %qi, 1
  %qy = shl i32 %qy_b, 4
  br label %cp_y
cp_y:
  %cy = phi i32 [ 0, %q_loop ], [ %cyn, %cp_ye ]
  %sy = add i32 %qy, %cy
  %s32 = shl i32 %sy, 5
  %sb = add i32 %s32, %qx
  %d16 = shl i32 %cy, 4
  br label %cp_x
cp_x:
  %cx = phi i32 [ 0, %cp_y ], [ %cxn, %cp_x ]
  %si = add i32 %sb, %cx
  %di = add i32 %d16, %cx
  %ps = getelementptr inbounds i32, ptr %r32, i32 %si
  %pd = getelementptr inbounds [256 x i32], ptr %r16, i32 0, i32 %di
  %sv = load i32, ptr %ps, align 4
  store i32 %sv, ptr %pd, align 4
  %cxn = add i32 %cx, 1
  %cxc = icmp slt i32 %cxn, 16
  br i1 %cxc, label %cp_x, label %cp_ye
cp_ye:
  %cyn = add i32 %cy, 1
  %cyc = icmp slt i32 %cyn, 16
  br i1 %cyc, label %cp_y, label %tx16_go
tx16_go:
  call void @av2_ftx16x16(ptr %r16, ptr %c16, i32 0)
  br label %sc_y
sc_y:
  %sr = phi i32 [ 0, %tx16_go ], [ %srn, %sc_ye ]
  %g16_sy = phi i64 [ %g16_q, %tx16_go ], [ %g16_sx, %sc_ye ]
  %nz16_sy = phi i32 [ %nz16_q, %tx16_go ], [ %nz16_sx, %sc_ye ]
  %srs = shl i32 %sr, 4
  %sr_lt8 = icmp slt i32 %sr, 8
  %sr_lt4 = icmp slt i32 %sr, 4
  br label %sc_x
sc_x:
  %sc = phi i32 [ 0, %sc_y ], [ %scn, %sc_x ]
  %g16_sc = phi i64 [ %g16_sy, %sc_y ], [ %g16_sx, %sc_x ]
  %nz16_sc = phi i32 [ %nz16_sy, %sc_y ], [ %nz16_sx, %sc_x ]
  %sc_lt8 = icmp slt i32 %sc, 8
  %sc_lt4 = icmp slt i32 %sc, 4
  %in88 = and i1 %sr_lt8, %sc_lt8
  %ink0 = or i1 %in88, %sr_lt4
  %ink  = or i1 %ink0, %sc_lt4
  %sidx = add i32 %srs, %sc
  %psc = getelementptr inbounds [256 x i32], ptr %c16, i32 0, i32 %sidx
  %v16 = load i32, ptr %psc, align 4
  %av16 = call i32 @qt_abs(i32 %v16)
  %is_dc = icmp eq i32 %sidx, 0
  %qa = select i1 %in88, i32 %q16_ac, i32 %q16_hf2
  %ra = select i1 %in88, i32 %ac16_r, i32 %hf16_r
  %qv = select i1 %is_dc, i32 %dc16, i32 %qa
  %rv = select i1 %is_dc, i32 %dc16_r, i32 %ra
  %num16 = add i32 %av16, %rv
  %mag16_0 = sdiv i32 %num16, %qv
  %mag16 = select i1 %ink, i32 %mag16_0, i32 0
  %dq16_v = mul i32 %mag16, %qv
  %av2 = shl i32 %av16, 1
  %dif16 = sub i32 %av2, %dq16_v
  %dq16_64 = sext i32 %dq16_v to i64
  %dif16_64 = sext i32 %dif16 to i64
  %t16 = mul i64 %dq16_64, %dif16_64
  %g16_sx = add i64 %g16_sc, %t16
  %isnz16 = icmp ne i32 %mag16, 0
  %nzi16 = zext i1 %isnz16 to i32
  %nz16_sx = add i32 %nz16_sc, %nzi16
  %scn = add i32 %sc, 1
  %sxc = icmp slt i32 %scn, 12
  br i1 %sxc, label %sc_x, label %sc_ye
sc_ye:
  %srn = add i32 %sr, 1
  %syc = icmp slt i32 %srn, 12
  br i1 %syc, label %sc_y, label %q_next
q_next:
  %g16_qn = add i64 %g16_sx, 0
  %nz16_qn = add i32 %nz16_sx, 0
  %qin = add i32 %qi, 1
  %qc = icmp slt i32 %qin, 4
  br i1 %qc, label %q_loop, label %eval_done
eval_done:
  %g16_px = ashr i64 %g16_qn, 14
  %nz16_64 = zext i32 %nz16_qn to i64
  %nz16_p = add i64 %nz16_64, 5
  %rc16 = mul i64 %nz16_p, %lam_px
  %gain16 = sub i64 %g16_px, %rc16
  %win = icmp sgt i64 %gain16, %gain32
  ret i1 %win
}

; Fast 12x12 Parseval R-D score for TX_16X16 8-ary switchable TX_TYPE selection
define internal i64 @qt_tx16_rd_score(ptr %c16, i32 %dc16, i32 %q16_ac, i32 %q16_hf2, ptr %out_nz) {
entry:
  %q64 = sext i32 %q16_ac to i64
  %q2 = mul i64 %q64, %q64
  %lam0 = mul i64 %q2, 48
  %lam = lshr i64 %lam0, 8
  %dc_r = lshr i32 %dc16, 1
  %ac_r = lshr i32 %q16_ac, 1
  %hf_r = lshr i32 %q16_hf2, 1
  br label %ry
ry:
  %r = phi i32 [ 0, %entry ], [ %rn, %rye ]
  %sse_y = phi i64 [ 0, %entry ], [ %sse_x, %rye ]
  %nz_y  = phi i32 [ 0, %entry ], [ %nz_x, %rye ]
  %rs = shl i32 %r, 4
  %r_lt8 = icmp slt i32 %r, 8
  %r_lt4 = icmp slt i32 %r, 4
  br label %rx
rx:
  %c = phi i32 [ 0, %ry ], [ %cn, %rx ]
  %sse_c = phi i64 [ %sse_y, %ry ], [ %sse_x, %rx ]
  %nz_c  = phi i32 [ %nz_y, %ry ], [ %nz_x, %rx ]
  %idx = add i32 %rs, %c
  %pc = getelementptr inbounds i32, ptr %c16, i32 %idx
  %v = load i32, ptr %pc, align 4
  %av = call i32 @qt_abs(i32 %v)
  %c_lt8 = icmp slt i32 %c, 8
  %c_lt4 = icmp slt i32 %c, 4
  %in88 = and i1 %r_lt8, %c_lt8
  %in_k0 = or i1 %in88, %r_lt4
  %in_keep = or i1 %in_k0, %c_lt4
  %is_dc = icmp eq i32 %idx, 0
  %q_a = select i1 %in88, i32 %q16_ac, i32 %q16_hf2
  %r_a = select i1 %in88, i32 %ac_r, i32 %hf_r
  %q = select i1 %is_dc, i32 %dc16, i32 %q_a
  %rnd = select i1 %is_dc, i32 %dc_r, i32 %r_a
  %num = add i32 %av, %rnd
  %mag0 = sdiv i32 %num, %q
  %mag = select i1 %in_keep, i32 %mag0, i32 0
  %dq = mul i32 %mag, %q
  %err = sub i32 %av, %dq
  %e64 = sext i32 %err to i64
  %e2 = mul i64 %e64, %e64
  %sse_x = add i64 %sse_c, %e2
  %is_nz = icmp ne i32 %mag, 0
  %nzi = zext i1 %is_nz to i32
  %nz_x = add i32 %nz_c, %nzi
  %cn = add i32 %c, 1
  %xc = icmp slt i32 %cn, 12
  br i1 %xc, label %rx, label %rye
rye:
  %rn = add i32 %r, 1
  %yc = icmp slt i32 %rn, 12
  br i1 %yc, label %ry, label %done
done:
  store i32 %nz_x, ptr %out_nz, align 4
  %nz64 = zext i32 %nz_x to i64
  %rcost = mul i64 %nz64, %lam
  %tot = add i64 %sse_x, %rcost
  ret i64 %tot
}

; Fast 24x24 Parseval R-D score for TX_32X32 switchable TX_TYPE selection (bit-exact reciprocal mul, zero sdiv)
define internal i64 @qt_tx32_rd_score(ptr %c32, i32 %dc32, i32 %q32_ac, i32 %q32_hf2, ptr %out_nz) {
entry:
  %q64 = sext i32 %q32_ac to i64
  %q2 = mul i64 %q64, %q64
  %lam0 = mul i64 %q2, 48
  %lam = lshr i64 %lam0, 8
  %dc_r = lshr i32 %dc32, 1
  %ac_r = lshr i32 %q32_ac, 1
  %hf_r = lshr i32 %q32_hf2, 1
  ; Precompute exact 64-bit unsigned reciprocals: inv_q = ceil(2^32 / q) = (2^32 + q - 1) / q
  ; For all 0 <= num < 2^20 and 1 <= q < 2^12, (num * inv_q) >> 32 == num / q bit-exact!
  %q_ac64 = zext i32 %q32_ac to i64
  %q_hf64 = zext i32 %q32_hf2 to i64
  %n_ac = add i64 4294967295, %q_ac64
  %inv_ac = udiv i64 %n_ac, %q_ac64
  %n_hf = add i64 4294967295, %q_hf64
  %inv_hf = udiv i64 %n_hf, %q_hf64
  ; Handle (0,0) DC coefficient separately
  %v0 = load i32, ptr %c32, align 4
  %av0 = call i32 @qt_abs(i32 %v0)
  %num0 = add i32 %av0, %dc_r
  %mag0 = udiv i32 %num0, %dc32
  %dq0 = mul i32 %mag0, %dc32
  %err0 = sub i32 %av0, %dq0
  %e0_64 = sext i32 %err0 to i64
  %sse_init = mul i64 %e0_64, %e0_64
  %nz0_b = icmp ne i32 %mag0, 0
  %nz_init = zext i1 %nz0_b to i32
  br label %ry
ry:
  %r = phi i32 [ 0, %entry ], [ %rn, %rye ]
  %sse_y = phi i64 [ %sse_init, %entry ], [ %sse_row_e, %rye ]
  %nz_y  = phi i32 [ %nz_init, %entry ], [ %nz_row_e, %rye ]
  %rs = shl i32 %r, 5
  %r_lt8 = icmp slt i32 %r, 8
  br i1 %r_lt8, label %rx_ac_init, label %rx_hf_init

rx_ac_init:
  %c_ac0 = select i1 %r_lt8, i32 0, i32 0
  %is_r0 = icmp eq i32 %r, 0
  %c_start = select i1 %is_r0, i32 1, i32 0
  br label %rx_ac
rx_ac:
  %ca = phi i32 [ %c_start, %rx_ac_init ], [ %can, %rx_ac ]
  %sse_ac = phi i64 [ %sse_y, %rx_ac_init ], [ %sse_ac_n, %rx_ac ]
  %nz_ac  = phi i32 [ %nz_y, %rx_ac_init ], [ %nz_ac_n, %rx_ac ]
  %idx_a = add i32 %rs, %ca
  %pa = getelementptr inbounds i32, ptr %c32, i32 %idx_a
  %va = load i32, ptr %pa, align 4
  %ava = call i32 @qt_abs(i32 %va)
  %numa = add i32 %ava, %ac_r
  %numa64 = zext i32 %numa to i64
  %pa64 = mul i64 %numa64, %inv_ac
  %maga64 = lshr i64 %pa64, 32
  %maga = trunc i64 %maga64 to i32
  %dqa = mul i32 %maga, %q32_ac
  %erra = sub i32 %ava, %dqa
  %ea64 = sext i32 %erra to i64
  %ea2 = mul i64 %ea64, %ea64
  %sse_ac_n = add i64 %sse_ac, %ea2
  %nza_b = icmp ne i32 %maga, 0
  %nza = zext i1 %nza_b to i32
  %nz_ac_n = add i32 %nz_ac, %nza
  %can = add i32 %ca, 1
  %xca = icmp slt i32 %can, 8
  br i1 %xca, label %rx_ac, label %rx_hf_init

rx_hf_init:
  %c_hf0 = phi i32 [ 8, %rx_ac ], [ 0, %ry ]
  %sse_h0 = phi i64 [ %sse_ac_n, %rx_ac ], [ %sse_y, %ry ]
  %nz_h0  = phi i32 [ %nz_ac_n, %rx_ac ], [ %nz_y, %ry ]
  br label %rx_hf
rx_hf:
  %ch = phi i32 [ %c_hf0, %rx_hf_init ], [ %chn, %rx_hf ]
  %sse_h = phi i64 [ %sse_h0, %rx_hf_init ], [ %sse_row_e, %rx_hf ]
  %nz_h  = phi i32 [ %nz_h0, %rx_hf_init ], [ %nz_row_e, %rx_hf ]
  %idx_h = add i32 %rs, %ch
  %ph = getelementptr inbounds i32, ptr %c32, i32 %idx_h
  %vh = load <4 x i32>, ptr %ph, align 4
  %avh = call <4 x i32> @llvm.abs.v4i32(<4 x i32> %vh, i1 false)
  %hf_r_v = insertelement <4 x i32> poison, i32 %hf_r, i32 0
  %hf_r_s = shufflevector <4 x i32> %hf_r_v, <4 x i32> poison, <4 x i32> zeroinitializer
  %numh = add <4 x i32> %avh, %hf_r_s
  %numh64 = zext <4 x i32> %numh to <4 x i64>
  %invh_v = insertelement <4 x i64> poison, i64 %inv_hf, i32 0
  %invh_s = shufflevector <4 x i64> %invh_v, <4 x i64> poison, <4 x i32> zeroinitializer
  %ph64 = mul <4 x i64> %numh64, %invh_s
  %magh64 = lshr <4 x i64> %ph64, splat (i64 32)
  %magh = trunc <4 x i64> %magh64 to <4 x i32>
  %qhf_v = insertelement <4 x i32> poison, i32 %q32_hf2, i32 0
  %qhf_s = shufflevector <4 x i32> %qhf_v, <4 x i32> poison, <4 x i32> zeroinitializer
  %dqh = mul <4 x i32> %magh, %qhf_s
  %errh = sub <4 x i32> %avh, %dqh
  %eh64 = sext <4 x i32> %errh to <4 x i64>
  %eh2 = mul <4 x i64> %eh64, %eh64
  %eh2_sum = call i64 @llvm.vector.reduce.add.v4i64(<4 x i64> %eh2)
  %sse_row_e = add i64 %sse_h, %eh2_sum
  %nzh_b = icmp ne <4 x i32> %magh, zeroinitializer
  %nzh_v = zext <4 x i1> %nzh_b to <4 x i32>
  %nzh_sum = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %nzh_v)
  %nz_row_e = add i32 %nz_h, %nzh_sum
  %chn = add i32 %ch, 4
  %xch = icmp slt i32 %chn, 24
  br i1 %xch, label %rx_hf, label %rye
rye:
  %rn = add i32 %r, 1
  %yc = icmp slt i32 %rn, 24
  br i1 %yc, label %ry, label %done
done:
  store i32 %nz_row_e, ptr %out_nz, align 4
  %nz64 = zext i32 %nz_row_e to i64
  %rcost = mul i64 %nz64, %lam
  %tot = add i64 %sse_row_e, %rcost
  ret i64 %tot
}

declare i32 @llvm.ctlz.i32(i32, i1)
declare <4 x i32> @llvm.abs.v4i32(<4 x i32>, i1 immarg)
declare i64 @llvm.vector.reduce.add.v4i64(<4 x i64>)
declare i32 @llvm.vector.reduce.add.v4i32(<4 x i32>)

; Encode signed integer via MSAC: zero flag + sign + Exp-Golomb order-0 over (|val|-1)
define internal void @qt_enc_sint(ptr %enc, ptr %bank, i32 %val) {
entry:
  %p_nz = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2
  %is_z = icmp eq i32 %val, 0
  br i1 %is_z, label %emit_z, label %emit_nz
emit_z:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_nz, i32 1)
  ret void
emit_nz:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_nz, i32 1)
  %p_sg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3
  %is_neg = icmp slt i32 %val, 0
  %sg = zext i1 %is_neg to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %sg, ptr %p_sg, i32 1)
  %av = call i32 @qt_abs(i32 %val)
  ; x = av (>= 1); len = floor(log2(x))
  %lz = call i32 @llvm.ctlz.i32(i32 %av, i1 true)
  %len = sub i32 31, %lz
  %p_mg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4
  %has_p = icmp sgt i32 %len, 0
  br i1 %has_p, label %pl, label %p_stop
pl:
  %pi = phi i32 [ 0, %emit_nz ], [ %pin, %pl ]
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_mg, i32 1)
  %pin = add i32 %pi, 1
  %pc = icmp slt i32 %pin, %len
  br i1 %pc, label %pl, label %p_stop
p_stop:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_mg, i32 1)
  br i1 %has_p, label %bl, label %done
bl:
  %bi = phi i32 [ %len, %p_stop ], [ %bim1, %bl ]
  %bim1 = sub i32 %bi, 1
  %sh = lshr i32 %av, %bim1
  %bit = and i32 %sh, 1
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %bit)
  %bc = icmp sgt i32 %bim1, 0
  br i1 %bc, label %bl, label %done
done:
  ret void
}

define internal i32 @qt_dec_sint(ptr %dec, ptr %bank) {
entry:
  %p_nz = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2
  %nz = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_nz, i32 1)
  %is_z = icmp eq i32 %nz, 0
  br i1 %is_z, label %ret_z, label %dec_nz
ret_z:
  ret i32 0
dec_nz:
  %p_sg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3
  %sg = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_sg, i32 1)
  %p_mg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4
  br label %pl
pl:
  %len = phi i32 [ 0, %dec_nz ], [ %len_n, %p_more ]
  %sym = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_mg, i32 1)
  %is_stop = icmp eq i32 %sym, 0
  br i1 %is_stop, label %got_len, label %p_more
p_more:
  %len_n = add i32 %len, 1
  br label %pl
got_len:
  %has_b = icmp sgt i32 %len, 0
  br i1 %has_b, label %bl, label %finish
bl:
  %bi = phi i32 [ 0, %got_len ], [ %bin, %bl ]
  %acc = phi i32 [ 1, %got_len ], [ %acc_n, %bl ]
  %bit = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  %acc_s = shl i32 %acc, 1
  %acc_n = or i32 %acc_s, %bit
  %bin = add i32 %bi, 1
  %bc = icmp slt i32 %bin, %len
  br i1 %bc, label %bl, label %finish
finish:
  %av = phi i32 [ 1, %got_len ], [ %acc_n, %bl ]
  %is_neg = icmp ne i32 %sg, 0
  %nv = sub i32 0, %av
  %res = select i1 %is_neg, i32 %nv, i32 %av
  ret i32 %res
}

; Encode/Decode non-zero signed integer using AV2 8-ary MV_CLASS (Spec 6.10.24)
define internal void @qt_enc_nz_sint(ptr %enc, ptr %bank, ptr %p_sg, ptr %p_mvc, i32 %val) {
entry:
  %is_neg = icmp slt i32 %val, 0
  %sg = zext i1 %is_neg to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %sg, ptr %p_sg, i32 1)
  %av = call i32 @qt_abs(i32 %val)
  %lz = call i32 @llvm.ctlz.i32(i32 %av, i1 true)
  %len = sub i32 31, %lz
  %ge7 = icmp sge i32 %len, 7
  %cls = select i1 %ge7, i32 7, i32 %len
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %cls, ptr %p_mvc, i32 7)
  br i1 %ge7, label %esc_init, label %chk_bits
esc_init:
  %p_mg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4
  %rem = sub i32 %len, 7
  %has_r = icmp sgt i32 %rem, 0
  br i1 %has_r, label %pl, label %p_stop
pl:
  %pi = phi i32 [ 0, %esc_init ], [ %pin, %pl ]
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_mg, i32 1)
  %pin = add i32 %pi, 1
  %pc = icmp slt i32 %pin, %rem
  br i1 %pc, label %pl, label %p_stop
p_stop:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_mg, i32 1)
  br label %chk_bits
chk_bits:
  %has_p = icmp sgt i32 %len, 0
  br i1 %has_p, label %bl, label %done
bl:
  %bi = phi i32 [ %len, %chk_bits ], [ %bim1, %bl ]
  %bim1 = sub i32 %bi, 1
  %sh = lshr i32 %av, %bim1
  %bit = and i32 %sh, 1
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %bit)
  %bc = icmp sgt i32 %bim1, 0
  br i1 %bc, label %bl, label %done
done:
  ret void
}

define internal i32 @qt_dec_nz_sint(ptr %dec, ptr %bank, ptr %p_sg, ptr %p_mvc) {
entry:
  %sg = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_sg, i32 1)
  %cls = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_mvc, i32 7)
  %is7 = icmp eq i32 %cls, 7
  br i1 %is7, label %esc_start, label %got_len
esc_start:
  %p_mg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4
  br label %pl
pl:
  %esc = phi i32 [ 0, %esc_start ], [ %esc_n, %p_more ]
  %sym = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_mg, i32 1)
  %is_stop = icmp eq i32 %sym, 0
  br i1 %is_stop, label %esc_done, label %p_more
p_more:
  %esc_n = add i32 %esc, 1
  br label %pl
esc_done:
  %len_e = add i32 %esc, 7
  br label %got_len
got_len:
  %len = phi i32 [ %cls, %entry ], [ %len_e, %esc_done ]
  %has_b = icmp sgt i32 %len, 0
  br i1 %has_b, label %bl, label %finish
bl:
  %bi = phi i32 [ 0, %got_len ], [ %bin, %bl ]
  %acc = phi i32 [ 1, %got_len ], [ %acc_n, %bl ]
  %bit = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  %acc_s = shl i32 %acc, 1
  %acc_n = or i32 %acc_s, %bit
  %bin = add i32 %bi, 1
  %bc = icmp slt i32 %bin, %len
  br i1 %bc, label %bl, label %finish
finish:
  %av = phi i32 [ 1, %got_len ], [ %acc_n, %bl ]
  %is_neg = icmp ne i32 %sg, 0
  %nv = sub i32 0, %av
  %res = select i1 %is_neg, i32 %nv, i32 %av
  ret i32 %res
}

; AV2 Section 6.10.24 4-ary MV_JOINT pair encoder/decoder (0=ZERO, 1=H_ONLY, 2=V_ONLY, 3=BOTH)
define internal void @qt_enc_mv_pair(ptr %enc, ptr %bank, ptr %j_cdf, i32 %dx, i32 %dy) {
entry:
  %nzx = icmp ne i32 %dx, 0
  %nzy = icmp ne i32 %dy, 0
  %bx = zext i1 %nzx to i32
  %by0 = zext i1 %nzy to i32
  %by = shl i32 %by0, 1
  %jt = or i32 %bx, %by
  %p_j12 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12
  %is_r1 = icmp eq ptr %j_cdf, %p_j12
  %p_mcx0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 16, i32 0
  %p_mcx1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 18, i32 0
  %p_mcx  = select i1 %is_r1, ptr %p_mcx1, ptr %p_mcx0
  %p_mcy0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 20, i32 0, i32 0
  %p_mcy1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 20, i32 1, i32 0
  %p_mcy  = select i1 %is_r1, ptr %p_mcy1, ptr %p_mcy0
  %p_sgx0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 0, i32 0
  %p_sgx1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 2, i32 0
  %p_sgx  = select i1 %is_r1, ptr %p_sgx1, ptr %p_sgx0
  %p_sgy0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 1, i32 0
  %p_sgy1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 3, i32 0
  %p_sgy  = select i1 %is_r1, ptr %p_sgy1, ptr %p_sgy0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %jt, ptr %j_cdf, i32 3)
  br i1 %nzx, label %ex, label %chk_y
ex:
  call void @qt_enc_nz_sint(ptr %enc, ptr %bank, ptr %p_sgx, ptr %p_mcx, i32 %dx)
  br label %chk_y
chk_y:
  br i1 %nzy, label %ey, label %done
ey:
  call void @qt_enc_nz_sint(ptr %enc, ptr %bank, ptr %p_sgy, ptr %p_mcy, i32 %dy)
  br label %done
done:
  ret void
}

define internal void @qt_dec_mv_pair(ptr %dec, ptr %bank, ptr %j_cdf, ptr %out_dx, ptr %out_dy) {
entry:
  %p_dj12 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12
  %dis_r1 = icmp eq ptr %j_cdf, %p_dj12
  %p_dmcx0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 16, i32 0
  %p_dmcx1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 18, i32 0
  %p_dmcx  = select i1 %dis_r1, ptr %p_dmcx1, ptr %p_dmcx0
  %p_dmcy0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 20, i32 0, i32 0
  %p_dmcy1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 20, i32 1, i32 0
  %p_dmcy  = select i1 %dis_r1, ptr %p_dmcy1, ptr %p_dmcy0
  %p_dsgx0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 0, i32 0
  %p_dsgx1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 2, i32 0
  %p_dsgx  = select i1 %dis_r1, ptr %p_dsgx1, ptr %p_dsgx0
  %p_dsgy0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 1, i32 0
  %p_dsgy1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 21, i32 3, i32 0
  %p_dsgy  = select i1 %dis_r1, ptr %p_dsgy1, ptr %p_dsgy0
  %jt = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %j_cdf, i32 3)
  %bx = and i32 %jt, 1
  %by = and i32 %jt, 2
  %nzx = icmp ne i32 %bx, 0
  br i1 %nzx, label %dx_go, label %dx_z
dx_go:
  %vx = call i32 @qt_dec_nz_sint(ptr %dec, ptr %bank, ptr %p_dsgx, ptr %p_dmcx)
  br label %chk_y
dx_z:
  br label %chk_y
chk_y:
  %dx = phi i32 [ %vx, %dx_go ], [ 0, %dx_z ]
  %nzy = icmp ne i32 %by, 0
  br i1 %nzy, label %dy_go, label %dy_z
dy_go:
  %vy = call i32 @qt_dec_nz_sint(ptr %dec, ptr %bank, ptr %p_dsgy, ptr %p_dmcy)
  br label %done
dy_z:
  br label %done
done:
  %dy = phi i32 [ %vy, %dy_go ], [ 0, %dy_z ]
  store i32 %dx, ptr %out_dx, align 4
  store i32 %dy, ptr %out_dy, align 4
  ret void
}

; Streak-free DC-average Intra Predictor: averages top row & left col (zero edge smearing!)
define internal void @qt_pred_planar_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  %has_l = icmp sgt i32 %x, 0
  %has_t = icmp sgt i32 %y, 0
  br i1 %has_t, label %sum_t, label %no_t
sum_t:
  %yt = sub i32 %y, 1
  %ytr = mul i32 %yt, %w
  %tbase = add i32 %ytr, %x
  br label %tl
tl:
  %ti = phi i32 [ 0, %sum_t ], [ %tin, %tl ]
  %ts = phi i32 [ 0, %sum_t ], [ %tsn, %tl ]
  %tidx = add i32 %tbase, %ti
  %tp = getelementptr inbounds i8, ptr %rec, i32 %tidx
  %tb = load i8, ptr %tp, align 1
  %tv = zext i8 %tb to i32
  %tsn = add i32 %ts, %tv
  %tin = add i32 %ti, 1
  %tc = icmp slt i32 %tin, %bw
  br i1 %tc, label %tl, label %chk_l
no_t:
  br label %chk_l
chk_l:
  %t_sum = phi i32 [ %tsn, %tl ], [ 0, %no_t ]
  %t_cnt = phi i32 [ %bw, %tl ], [ 0, %no_t ]
  br i1 %has_l, label %sum_l, label %no_l
sum_l:
  %xm1 = sub i32 %x, 1
  br label %ll
ll:
  %lj = phi i32 [ 0, %sum_l ], [ %ljn, %ll ]
  %ls = phi i32 [ 0, %sum_l ], [ %lsn, %ll ]
  %ly = add i32 %y, %lj
  %lrow = mul i32 %ly, %w
  %lidx = add i32 %lrow, %xm1
  %lp = getelementptr inbounds i8, ptr %rec, i32 %lidx
  %lb = load i8, ptr %lp, align 1
  %lv = zext i8 %lb to i32
  %lsn = add i32 %ls, %lv
  %ljn = add i32 %lj, 1
  %lc = icmp slt i32 %ljn, %bh
  br i1 %lc, label %ll, label %calc_dc
no_l:
  br label %calc_dc
calc_dc:
  %l_sum = phi i32 [ %lsn, %ll ], [ 0, %no_l ]
  %l_cnt = phi i32 [ %bh, %ll ], [ 0, %no_l ]
  %tot_s = add i32 %t_sum, %l_sum
  %tot_c = add i32 %t_cnt, %l_cnt
  %has_c = icmp sgt i32 %tot_c, 0
  br i1 %has_c, label %do_div, label %use128
do_div:
  %hc = lshr i32 %tot_c, 1
  %num = add i32 %tot_s, %hc
  %dc_v = sdiv i32 %num, %tot_c
  br label %do_fill
use128:
  br label %do_fill
do_fill:
  %dc = phi i32 [ %dc_v, %do_div ], [ 128, %use128 ]
  call void @qt_fill_rect(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dc)
  ret void
}

; Vertical Intra Predictor (copies top row rec[y-1][x+i] downward)
define internal void @qt_pred_v_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  %has_t = icmp sgt i32 %y, 0
  br i1 %has_t, label %go, label %fallback
fallback:
  call void @qt_fill_rect(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 128)
  ret void
go:
  %yt = sub i32 %y, 1
  %trow = mul i32 %yt, %w
  %tbase = add i32 %trow, %x
  br label %yl
yl:
  %j = phi i32 [ 0, %go ], [ %jn, %ye ]
  %yy = add i32 %y, %j
  %drow = mul i32 %yy, %w
  %dbase = add i32 %drow, %x
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl ]
  %ti = add i32 %tbase, %i
  %di = add i32 %dbase, %i
  %pt = getelementptr inbounds i8, ptr %rec, i32 %ti
  %pd = getelementptr inbounds i8, ptr %rec, i32 %di
  %b = load i8, ptr %pt, align 1
  store i8 %b, ptr %pd, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

; Horizontal Intra Predictor (copies left col rec[y+j][x-1] rightward)
define internal void @qt_pred_h_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  %has_l = icmp sgt i32 %x, 0
  br i1 %has_l, label %go, label %fallback
fallback:
  call void @qt_fill_rect(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 128)
  ret void
go:
  %xm1 = sub i32 %x, 1
  br label %yl
yl:
  %j = phi i32 [ 0, %go ], [ %jn, %ye ]
  %yy = add i32 %y, %j
  %drow = mul i32 %yy, %w
  %li = add i32 %drow, %xm1
  %pl = getelementptr inbounds i8, ptr %rec, i32 %li
  %b = load i8, ptr %pl, align 1
  %dbase = add i32 %drow, %x
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl ]
  %di = add i32 %dbase, %i
  %pd = getelementptr inbounds i8, ptr %rec, i32 %di
  store i8 %b, ptr %pd, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

; AV2 Paeth Intra Predictor (Section 7.11.2.9): pick nearest of {L, T, TL} to (L + T - TL)
define internal void @qt_pred_paeth_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  %ym1 = sub i32 %y, 1
  %xm1 = sub i32 %x, 1
  %trow = mul i32 %ym1, %w
  %tli = add i32 %trow, %xm1
  %ptl = getelementptr inbounds i8, ptr %rec, i32 %tli
  %btl = load i8, ptr %ptl, align 1
  %tl = zext i8 %btl to i32
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %ye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %li = add i32 %row, %xm1
  %pl = getelementptr inbounds i8, ptr %rec, i32 %li
  %bl = load i8, ptr %pl, align 1
  %lv = zext i8 %bl to i32
  %base = add i32 %row, %x
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl ]
  %tx = add i32 %x, %i
  %ti = add i32 %trow, %tx
  %pt = getelementptr inbounds i8, ptr %rec, i32 %ti
  %bt = load i8, ptr %pt, align 1
  %tv = zext i8 %bt to i32
  %s = add i32 %lv, %tv
  %p = sub i32 %s, %tl
  %pl_d = sub i32 %p, %lv
  %pt_d = sub i32 %p, %tv
  %ptl_d = sub i32 %p, %tl
  %al = call i32 @qt_abs(i32 %pl_d)
  %at = call i32 @qt_abs(i32 %pt_d)
  %atl = call i32 @qt_abs(i32 %ptl_d)
  %le_lt = icmp sle i32 %al, %at
  %le_ltl = icmp sle i32 %al, %atl
  %pick_l = and i1 %le_lt, %le_ltl
  %pick_t = icmp sle i32 %at, %atl
  %v_t_tl = select i1 %pick_t, i8 %bt, i8 %btl
  %v_out = select i1 %pick_l, i8 %bl, i8 %v_t_tl
  %di = add i32 %base, %i
  %pd = getelementptr inbounds i8, ptr %rec, i32 %di
  store i8 %v_out, ptr %pd, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

; AV2 45-degree Diagonal Down-Right Intra Predictor
define internal void @qt_pred_diag_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  %ym1 = sub i32 %y, 1
  %xm1 = sub i32 %x, 1
  %trow = mul i32 %ym1, %w
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %ye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl_st ]
  %ge = icmp sge i32 %i, %j
  br i1 %ge, label %from_t, label %from_l
from_t:
  %dt = sub i32 %i, %j
  %tx = add i32 %x, %dt
  %ti = add i32 %trow, %tx
  %pt = getelementptr inbounds i8, ptr %rec, i32 %ti
  %vt = load i8, ptr %pt, align 1
  br label %xl_st
from_l:
  %dl = sub i32 %j, %i
  %ly = add i32 %y, %dl
  %lrow = mul i32 %ly, %w
  %li = add i32 %lrow, %xm1
  %pl = getelementptr inbounds i8, ptr %rec, i32 %li
  %vl = load i8, ptr %pl, align 1
  br label %xl_st
xl_st:
  %vo = phi i8 [ %vt, %from_t ], [ %vl, %from_l ]
  %di = add i32 %base, %i
  %pd = getelementptr inbounds i8, ptr %rec, i32 %di
  store i8 %vo, ptr %pd, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

; M157: AV2 DC + Directional Intra Predictors (5=DC, 6=D45, 7=D157, 8=D203, 9=D67, 10=D113)
define internal void @qt_pred_dc_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  %ym1 = sub i32 %y, 1
  %xm1 = sub i32 %x, 1
  %trow = mul i32 %ym1, %w
  br label %tl
tl:
  %ti = phi i32 [ 0, %entry ], [ %tin, %tl ]
  %ts = phi i32 [ 0, %entry ], [ %tsn, %tl ]
  %tx = add i32 %x, %ti
  %tid = add i32 %trow, %tx
  %pt = getelementptr inbounds i8, ptr %rec, i32 %tid
  %vb = load i8, ptr %pt, align 1
  %vv = zext i8 %vb to i32
  %tsn = add i32 %ts, %vv
  %tin = add i32 %ti, 1
  %tc = icmp slt i32 %tin, %bw
  br i1 %tc, label %tl, label %ll
ll:
  %li = phi i32 [ 0, %tl ], [ %lin, %ll ]
  %ls = phi i32 [ %tsn, %tl ], [ %lsn, %ll ]
  %ly = add i32 %y, %li
  %lrow = mul i32 %ly, %w
  %lid = add i32 %lrow, %xm1
  %pl = getelementptr inbounds i8, ptr %rec, i32 %lid
  %lb = load i8, ptr %pl, align 1
  %lv = zext i8 %lb to i32
  %lsn = add i32 %ls, %lv
  %lin = add i32 %li, 1
  %lc = icmp slt i32 %lin, %bh
  br i1 %lc, label %ll, label %fill
fill:
  %cnt = add i32 %bw, %bh
  %half = lshr i32 %cnt, 1
  %num = add i32 %lsn, %half
  %dc = sdiv i32 %num, %cnt
  call void @qt_fill_rect(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dc)
  ret void
}

define internal void @qt_pred_dir_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mode) {
entry:
  %ym1 = sub i32 %y, 1
  %xm1 = sub i32 %x, 1
  %trow = mul i32 %ym1, %w
  %bwm1 = sub i32 %bw, 1
  %bhm1 = sub i32 %bh, 1
  %is6 = icmp eq i32 %mode, 6
  %is7 = icmp eq i32 %mode, 7
  %is8 = icmp eq i32 %mode, 8
  %is9 = icmp eq i32 %mode, 9
  %is10 = icmp eq i32 %mode, 10
  %is11 = icmp eq i32 %mode, 11
  %is12 = icmp eq i32 %mode, 12
  %is13 = icmp eq i32 %mode, 13
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %ye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  %j2 = shl i32 %j, 1
  %j8 = shl i32 %j, 3
  %j4 = shl i32 %j, 2
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl_st ]
  %i2 = shl i32 %i, 1
  br i1 %is6, label %m6, label %chk7
m6: ; D45 (BL-TR): top[min(bw-1, i+j)]
  %ij = add i32 %i, %j
  %t6 = call i32 @qt_min(i32 %ij, i32 %bwm1)
  br label %load_top
chk7:
  br i1 %is7, label %m7, label %chk8
m7: ; D157 (H-22.5): y2 = 2*j - i
  %y2_7 = sub i32 %j2, %i
  %ge7 = icmp sge i32 %y2_7, 0
  br i1 %ge7, label %m7_l, label %m7_t
m7_l:
  %l7_0 = ashr i32 %y2_7, 1
  %l7 = call i32 @qt_min(i32 %l7_0, i32 %bhm1)
  br label %load_left
m7_t:
  %t7_0 = sub i32 0, %y2_7
  %t7 = call i32 @qt_min(i32 %t7_0, i32 %bwm1)
  br label %load_top
chk8:
  br i1 %is8, label %m8, label %chk9
m8: ; D203 (H+22.5): left[min(bh-1, (2*j+i)>>1)]
  %y2_8 = add i32 %j2, %i
  %l8_0 = ashr i32 %y2_8, 1
  %l8 = call i32 @qt_min(i32 %l8_0, i32 %bhm1)
  br label %load_left
chk9:
  br i1 %is9, label %m9, label %chk10
m9: ; D67 (V+22.5): top[min(bw-1, (2*i+j)>>1)]
  %x2_9 = add i32 %i2, %j
  %t9_0 = ashr i32 %x2_9, 1
  %t9 = call i32 @qt_min(i32 %t9_0, i32 %bwm1)
  br label %load_top
chk10:
  br i1 %is10, label %m10, label %chk11
m10: ; D113 (V-22.5): x2 = 2*i - j
  %x2_10 = sub i32 %i2, %j
  %ge10 = icmp sge i32 %x2_10, 0
  br i1 %ge10, label %m10_t, label %m10_l
m10_t:
  %t10_0 = ashr i32 %x2_10, 1
  %t10 = call i32 @qt_min(i32 %t10_0, i32 %bwm1)
  br label %load_top
m10_l:
  %l10_0 = sub i32 0, %x2_10
  %l10 = call i32 @qt_min(i32 %l10_0, i32 %bhm1)
  br label %load_left
chk11:
  ; Modes 11..14: AV2 near-horizontal sub-angles (1/8-pel linear interp on left edge)
  ;   11: H+7  (+1/8), 12: H-7  (-1/8), 13: H+14 (+1/4), 14: H-14 (-1/4)
  %ip1 = add i32 %i, 1
  %ip1_2 = shl i32 %ip1, 1
  %p11 = add i32 %j8, %ip1
  %p12 = sub i32 %j8, %ip1
  %p13 = add i32 %j8, %ip1_2
  %p14 = sub i32 %j8, %ip1_2
  %pa0 = select i1 %is13, i32 %p13, i32 %p14
  %pa1 = select i1 %is12, i32 %p12, i32 %pa0
  %pos8 = select i1 %is11, i32 %p11, i32 %pa1
  %ge_nh = icmp sge i32 %pos8, 0
  br i1 %ge_nh, label %load_left_interp, label %nh_top
nh_top:
  %t12_0 = sub i32 %i, %j8
  %t14_0 = sub i32 %i, %j4
  %tnh_0 = select i1 %is12, i32 %t12_0, i32 %t14_0
  %tnh_c = call i32 @qt_clamp(i32 %tnh_0, i32 0, i32 %bwm1)
  br label %load_top
load_left_interp:
  %yi0 = lshr i32 %pos8, 3
  %fr  = and i32 %pos8, 7
  %ifr = sub i32 8, %fr
  %yi1_0 = add i32 %yi0, 1
  %yi_a = call i32 @qt_min(i32 %yi0, i32 %bhm1)
  %yi_b = call i32 @qt_min(i32 %yi1_0, i32 %bhm1)
  %lya = add i32 %y, %yi_a
  %lyb = add i32 %y, %yi_b
  %lra = mul i32 %lya, %w
  %lrb = mul i32 %lyb, %w
  %lia = add i32 %lra, %xm1
  %lib = add i32 %lrb, %xm1
  %pla = getelementptr inbounds i8, ptr %rec, i32 %lia
  %plb = getelementptr inbounds i8, ptr %rec, i32 %lib
  %vla8 = load i8, ptr %pla, align 1
  %vlb8 = load i8, ptr %plb, align 1
  %vla = zext i8 %vla8 to i32
  %vlb = zext i8 %vlb8 to i32
  %wa = mul i32 %vla, %ifr
  %wb = mul i32 %vlb, %fr
  %ws0 = add i32 %wa, %wb
  %ws1 = add i32 %ws0, 4
  %vli32 = lshr i32 %ws1, 3
  %vli = trunc i32 %vli32 to i8
  br label %xl_st
load_top:
  %t_off = phi i32 [ %t6, %m6 ], [ %t7, %m7_t ], [ %t9, %m9 ], [ %t10, %m10_t ], [ %tnh_c, %nh_top ]
  %tx = add i32 %x, %t_off
  %tid = add i32 %trow, %tx
  %pt = getelementptr inbounds i8, ptr %rec, i32 %tid
  %vt = load i8, ptr %pt, align 1
  br label %xl_st
load_left:
  %l_off = phi i32 [ %l7, %m7_l ], [ %l8, %m8 ], [ %l10, %m10_l ]
  %ly = add i32 %y, %l_off
  %lrow = mul i32 %ly, %w
  %lid = add i32 %lrow, %xm1
  %pl = getelementptr inbounds i8, ptr %rec, i32 %lid
  %vl = load i8, ptr %pl, align 1
  br label %xl_st
xl_st:
  %vo = phi i8 [ %vt, %load_top ], [ %vl, %load_left ], [ %vli, %load_left_interp ]
  %di = add i32 %base, %i
  %pd = getelementptr inbounds i8, ptr %rec, i32 %di
  store i8 %vo, ptr %pd, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @qt_pred_intra_apply(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mode) {
entry:
  %is_v = icmp eq i32 %mode, 1
  br i1 %is_v, label %do_v, label %chk_h
do_v:
  call void @qt_pred_v_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  ret void
chk_h:
  %is_h = icmp eq i32 %mode, 2
  br i1 %is_h, label %do_h, label %chk_paeth
do_h:
  call void @qt_pred_h_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  ret void
chk_paeth:
  %is_p = icmp eq i32 %mode, 3
  br i1 %is_p, label %do_p, label %chk_diag
do_p:
  call void @qt_pred_paeth_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  ret void
chk_diag:
  %is_d = icmp eq i32 %mode, 4
  br i1 %is_d, label %do_d, label %chk_dc5
do_d:
  call void @qt_pred_diag_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  ret void
chk_dc5:
  %is_dc5 = icmp eq i32 %mode, 5
  br i1 %is_dc5, label %do_dc5, label %chk_dir
do_dc5:
  call void @qt_pred_dc_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  ret void
chk_dir:
  %is_dir = icmp sge i32 %mode, 6
  br i1 %is_dir, label %do_dir, label %do_dc
do_dir:
  call void @qt_pred_dir_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mode)
  ret void
do_dc:
  call void @qt_pred_planar_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  ret void
}

define internal i32 @qt_rect_sad(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  %big = icmp sge i32 %bw, 16
  %st = select i1 %big, i32 2, i32 1
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %ye ]
  %sy = phi i32 [ 0, %entry ], [ %sx, %ye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl ]
  %sc = phi i32 [ %sy, %yl ], [ %sx, %xl ]
  %idx = add i32 %base, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %idx
  %pr = getelementptr inbounds i8, ptr %rec, i32 %idx
  %sb = load i8, ptr %ps, align 1
  %rb = load i8, ptr %pr, align 1
  %sv = zext i8 %sb to i32
  %rv = zext i8 %rb to i32
  %df = sub i32 %sv, %rv
  %ad = call i32 @qt_abs(i32 %df)
  %sx = add i32 %sc, %ad
  %in = add i32 %i, %st
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  %sx_h = lshr i32 %sx, 1
  %sx_r = select i1 %big, i32 %sx_h, i32 %sx
  ret i32 %sx_r
}

define internal i32 @qt_pick_intra_mode(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  call void @qt_pred_planar_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %s_dc = call i32 @qt_rect_sad(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %has_t = icmp sgt i32 %y, 0
  br i1 %has_t, label %try_v, label %chk_h
try_v:
  call void @qt_pred_v_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %s_v = call i32 @qt_rect_sad(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %v_win = icmp slt i32 %s_v, %s_dc
  %m1 = select i1 %v_win, i32 1, i32 0
  %b1 = select i1 %v_win, i32 %s_v, i32 %s_dc
  br label %chk_h
chk_h:
  %best_m1 = phi i32 [ 0, %entry ], [ %m1, %try_v ]
  %best_s1 = phi i32 [ %s_dc, %entry ], [ %b1, %try_v ]
  %has_l = icmp sgt i32 %x, 0
  br i1 %has_l, label %try_h, label %chk_pd
try_h:
  call void @qt_pred_h_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %s_h = call i32 @qt_rect_sad(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %h_win = icmp slt i32 %s_h, %best_s1
  %m2 = select i1 %h_win, i32 2, i32 %best_m1
  %b2 = select i1 %h_win, i32 %s_h, i32 %best_s1
  br label %chk_pd
chk_pd:
  %best_m2 = phi i32 [ %best_m1, %chk_h ], [ %m2, %try_h ]
  %best_s2 = phi i32 [ %best_s1, %chk_h ], [ %b2, %try_h ]
  %both_tl = and i1 %has_t, %has_l
  br i1 %both_tl, label %try_pd, label %apply
try_pd:
  call void @qt_pred_paeth_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %s_p = call i32 @qt_rect_sad(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %p_win = icmp slt i32 %s_p, %best_s2
  %m3 = select i1 %p_win, i32 3, i32 %best_m2
  %b3 = select i1 %p_win, i32 %s_p, i32 %best_s2
  call void @qt_pred_diag_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %s_d = call i32 @qt_rect_sad(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %d_win = icmp slt i32 %s_d, %b3
  %m4 = select i1 %d_win, i32 4, i32 %m3
  %b4 = select i1 %d_win, i32 %s_d, i32 %b3
  call void @qt_pred_dc_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %s_5 = call i32 @qt_rect_sad(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %w5 = icmp slt i32 %s_5, %b4
  %m5 = select i1 %w5, i32 5, i32 %m4
  %b5 = select i1 %w5, i32 %s_5, i32 %b4
  br label %dir_l
dir_l:
  %dm = phi i32 [ 6, %try_pd ], [ %dmn, %dir_l ]
  %bm = phi i32 [ %m5, %try_pd ], [ %bmn, %dir_l ]
  %bs = phi i32 [ %b5, %try_pd ], [ %bsn, %dir_l ]
  call void @qt_pred_dir_fill(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dm)
  %sd = call i32 @qt_rect_sad(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %dw = icmp slt i32 %sd, %bs
  %bmn = select i1 %dw, i32 %dm, i32 %bm
  %bsn = select i1 %dw, i32 %sd, i32 %bs
  %dmn = add i32 %dm, 1
  %dc_l = icmp sle i32 %dmn, 14
  br i1 %dc_l, label %dir_l, label %apply
apply:
  %best_m = phi i32 [ %best_m2, %chk_pd ], [ %bmn, %dir_l ]
  call void @qt_pred_intra_apply(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %best_m)
  ret i32 %best_m
}

; Neighbor DC predictor (used only for tiny <4px edge slivers)
define internal i32 @qt_pred_dc(ptr %rec, i32 %w, i32 %x, i32 %y) alwaysinline {
entry:
  %has_l = icmp sgt i32 %x, 0
  %has_t = icmp sgt i32 %y, 0
  %both = and i1 %has_l, %has_t
  br i1 %both, label %do_both, label %chk_l
do_both:
  %yl = mul i32 %y, %w
  %xl = sub i32 %x, 1
  %il = add i32 %yl, %xl
  %pl = getelementptr inbounds i8, ptr %rec, i32 %il
  %bl = load i8, ptr %pl, align 1
  %vl = zext i8 %bl to i32
  %yt = sub i32 %y, 1
  %ytr = mul i32 %yt, %w
  %it = add i32 %ytr, %x
  %pt = getelementptr inbounds i8, ptr %rec, i32 %it
  %bt = load i8, ptr %pt, align 1
  %vt = zext i8 %bt to i32
  %s = add i32 %vl, %vt
  %s1 = add i32 %s, 1
  %avg = lshr i32 %s1, 1
  ret i32 %avg
chk_l:
  br i1 %has_l, label %do_l, label %chk_t
do_l:
  %yl2 = mul i32 %y, %w
  %xl2 = sub i32 %x, 1
  %il2 = add i32 %yl2, %xl2
  %pl2 = getelementptr inbounds i8, ptr %rec, i32 %il2
  %bl2 = load i8, ptr %pl2, align 1
  %vl2 = zext i8 %bl2 to i32
  ret i32 %vl2
chk_t:
  br i1 %has_t, label %do_t, label %ret128
do_t:
  %yt2 = sub i32 %y, 1
  %ytr2 = mul i32 %yt2, %w
  %it2 = add i32 %ytr2, %x
  %pt2 = getelementptr inbounds i8, ptr %rec, i32 %it2
  %bt2 = load i8, ptr %pt2, align 1
  %vt2 = zext i8 %bt2 to i32
  ret i32 %vt2
ret128:
  ret i32 128
}

define internal void @qt_fill_rect(ptr %dst, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %val) {
entry:
  %b = trunc i32 %val to i8
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %ye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl ]
  %idx = add i32 %base, %i
  %p = getelementptr inbounds i8, ptr %dst, i32 %idx
  store i8 %b, ptr %p, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @qt_add_rect(ptr %dst, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %delta) {
entry:
  %is0 = icmp eq i32 %delta, 0
  br i1 %is0, label %done, label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %ye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl ]
  %idx = add i32 %base, %i
  %p = getelementptr inbounds i8, ptr %dst, i32 %idx
  %old8 = load i8, ptr %p, align 1
  %old = zext i8 %old8 to i32
  %nv = add i32 %old, %delta
  %cv = call i32 @qt_clamp255(i32 %nv)
  %nb = trunc i32 %cv to i8
  store i8 %nb, ptr %p, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

; ============================================================================
; Unified 4x4 Coarse-Grid DCT + Bilinear Residual Reconstruction (4x4 .. 64x64)
; Assumes `rec` ALREADY holds the prediction (planar intra or MC inter)!
; ============================================================================
define internal void @qt_add_bilinear_4x4(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, ptr %inv_res) {
entry:
  %is4w = icmp eq i32 %bw, 4
  %is4h = icmp eq i32 %bh, 4
  %is44 = and i1 %is4w, %is4h
  br i1 %is44, label %fast4, label %bili

fast4:
  br label %f4y
f4y:
  %fj = phi i32 [ 0, %fast4 ], [ %fjn, %f4ye ]
  %fyy = add i32 %y, %fj
  %frow = mul i32 %fyy, %w
  %fbase = add i32 %frow, %x
  %fb4 = shl i32 %fj, 2
  br label %f4x
f4x:
  %fi = phi i32 [ 0, %f4y ], [ %fin, %f4x ]
  %fbi = add i32 %fb4, %fi
  %fpi = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %fbi
  %fvr = load i32, ptr %fpi, align 4
  %fidx = add i32 %fbase, %fi
  %fpo = getelementptr inbounds i8, ptr %rec, i32 %fidx
  %fold8 = load i8, ptr %fpo, align 1
  %fold = zext i8 %fold8 to i32
  %fsv0 = add i32 %fold, %fvr
  %fsv = call i32 @qt_clamp255(i32 %fsv0)
  %fsb = trunc i32 %fsv to i8
  store i8 %fsb, ptr %fpo, align 1
  %fin = add i32 %fi, 1
  %fxc = icmp slt i32 %fin, 4
  br i1 %fxc, label %f4x, label %f4ye
f4ye:
  %fjn = add i32 %fj, 1
  %fyc = icmp slt i32 %fjn, 4
  br i1 %fyc, label %f4y, label %done

bili:
  ; Bilinear upsample of 4x4 grid inv_res onto bw x bh block (Q8 fixed-point)
  %bw_m1 = sub i32 %bw, 1
  %bh_m1 = sub i32 %bh, 1
  %den_x = select i1 %is4w, i32 3, i32 %bw_m1
  %den_y = select i1 %is4h, i32 3, i32 %bh_m1
  br label %by
by:
  %j = phi i32 [ 0, %bili ], [ %jn, %bye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  ; v_q8 = j * 768 / den_y  (range 0 .. 768 = 3.0 in Q8)
  %j768 = mul i32 %j, 768
  %vq8 = sdiv i32 %j768, %den_y
  %cy0_a = lshr i32 %vq8, 8
  %cy0_gt = icmp sgt i32 %cy0_a, 2
  %cy0 = select i1 %cy0_gt, i32 2, i32 %cy0_a
  %cy1 = add i32 %cy0, 1
  %cy0_q8 = shl i32 %cy0, 8
  %fy = sub i32 %vq8, %cy0_q8
  %ify = sub i32 256, %fy
  %r0_4 = shl i32 %cy0, 2
  %r1_4 = shl i32 %cy1, 2
  br label %bx
bx:
  %i = phi i32 [ 0, %by ], [ %in, %bx ]
  %i768 = mul i32 %i, 768
  %uq8 = sdiv i32 %i768, %den_x
  %cx0_a = lshr i32 %uq8, 8
  %cx0_gt = icmp sgt i32 %cx0_a, 2
  %cx0 = select i1 %cx0_gt, i32 2, i32 %cx0_a
  %cx1 = add i32 %cx0, 1
  %cx0_q8 = shl i32 %cx0, 8
  %fx = sub i32 %uq8, %cx0_q8
  %ifx = sub i32 256, %fx

  %i00 = add i32 %r0_4, %cx0
  %i01 = add i32 %r0_4, %cx1
  %i10 = add i32 %r1_4, %cx0
  %i11 = add i32 %r1_4, %cx1
  %p00 = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %i00
  %p01 = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %i01
  %p10 = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %i10
  %p11 = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %i11
  %v00 = load i32, ptr %p00, align 4
  %v01 = load i32, ptr %p01, align 4
  %v10 = load i32, ptr %p10, align 4
  %v11 = load i32, ptr %p11, align 4

  %t0a = mul i32 %v00, %ifx
  %t0b = mul i32 %v01, %fx
  %t0  = add i32 %t0a, %t0b
  %t1a = mul i32 %v10, %ifx
  %t1b = mul i32 %v11, %fx
  %t1  = add i32 %t1a, %t1b
  %ba  = mul i32 %t0, %ify
  %bb  = mul i32 %t1, %fy
  %bs  = add i32 %ba, %bb
  %bsr = add i32 %bs, 32768
  %res = ashr i32 %bsr, 16

  %idx = add i32 %base, %i
  %po = getelementptr inbounds i8, ptr %rec, i32 %idx
  %old8 = load i8, ptr %po, align 1
  %old = zext i8 %old8 to i32
  %sv0 = add i32 %old, %res
  %sv = call i32 @qt_clamp255(i32 %sv0)
  %sb = trunc i32 %sv to i8
  store i8 %sb, ptr %po, align 1

  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %bx, label %bye
bye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %by, label %done
done:
  ret void
}

; Encode residual (src - rec) using 4x4 DCT (4x4), true MLIR 8x8 DCT (8x8), or coarse 4x4 DCT (>=16)
; ============================================================================
; AV2 Encoder-Only RDOQ EOB Pruning (Trellis Tail Optimization for 8x8/16x16)
;   Exact Parseval distortion vs Lagrangian rate in 1/16-bit units (alpha=14/256)
; ============================================================================
@qt_scan_8x8 = private unnamed_addr constant [64 x i32] [
  i32 0,
  i32 1,  i32 8,
  i32 16, i32 9,  i32 2,
  i32 3,  i32 10, i32 17, i32 24,
  i32 32, i32 25, i32 18, i32 11, i32 4,
  i32 5,  i32 12, i32 19, i32 26, i32 33, i32 40,
  i32 48, i32 41, i32 34, i32 27, i32 20, i32 13, i32 6,
  i32 7,  i32 14, i32 21, i32 28, i32 35, i32 42, i32 49, i32 56,
  i32 57, i32 50, i32 43, i32 36, i32 29, i32 22, i32 15,
  i32 23, i32 30, i32 37, i32 44, i32 51, i32 58,
  i32 59, i32 52, i32 45, i32 38, i32 31,
  i32 39, i32 46, i32 53, i32 60,
  i32 61, i32 54, i32 47,
  i32 55, i32 62,
  i32 63
]

@qt_col_scan_8x8 = private unnamed_addr constant [64 x i32] [
  i32 0,  i32 8,  i32 16, i32 24, i32 32, i32 40, i32 48, i32 56,
  i32 1,  i32 9,  i32 17, i32 25, i32 33, i32 41, i32 49, i32 57,
  i32 2,  i32 10, i32 18, i32 26, i32 34, i32 42, i32 50, i32 58,
  i32 3,  i32 11, i32 19, i32 27, i32 35, i32 43, i32 51, i32 59,
  i32 4,  i32 12, i32 20, i32 28, i32 36, i32 44, i32 52, i32 60,
  i32 5,  i32 13, i32 21, i32 29, i32 37, i32 45, i32 53, i32 61,
  i32 6,  i32 14, i32 22, i32 30, i32 38, i32 46, i32 54, i32 62,
  i32 7,  i32 15, i32 23, i32 31, i32 39, i32 47, i32 55, i32 63
]

@qt_row_scan_8x8 = private unnamed_addr constant [64 x i32] [
  i32 0,  i32 1,  i32 2,  i32 3,  i32 4,  i32 5,  i32 6,  i32 7,
  i32 8,  i32 9,  i32 10, i32 11, i32 12, i32 13, i32 14, i32 15,
  i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23,
  i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31,
  i32 32, i32 33, i32 34, i32 35, i32 36, i32 37, i32 38, i32 39,
  i32 40, i32 41, i32 42, i32 43, i32 44, i32 45, i32 46, i32 47,
  i32 48, i32 49, i32 50, i32 51, i32 52, i32 53, i32 54, i32 55,
  i32 56, i32 57, i32 58, i32 59, i32 60, i32 61, i32 62, i32 63
]

define internal i32 @qt_pick_scan_8x8(ptr %q_buf) {
entry:
  br label %l
l:
  %i = phi i32 [ 0, %entry ], [ %in, %l ]
  %ed = phi i32 [ 0, %entry ], [ %edn, %l ]
  %ec = phi i32 [ 0, %entry ], [ %ecn, %l ]
  %er = phi i32 [ 0, %entry ], [ %ern, %l ]
  %pd = getelementptr inbounds [64 x i32], ptr @qt_scan_8x8, i32 0, i32 %i
  %pc = getelementptr inbounds [64 x i32], ptr @qt_col_scan_8x8, i32 0, i32 %i
  %pr = getelementptr inbounds [64 x i32], ptr @qt_row_scan_8x8, i32 0, i32 %i
  %id = load i32, ptr %pd, align 4
  %ic = load i32, ptr %pc, align 4
  %ir = load i32, ptr %pr, align 4
  %qd_p = getelementptr inbounds i32, ptr %q_buf, i32 %id
  %qc_p = getelementptr inbounds i32, ptr %q_buf, i32 %ic
  %qr_p = getelementptr inbounds i32, ptr %q_buf, i32 %ir
  %vd = load i32, ptr %qd_p, align 4
  %vc = load i32, ptr %qc_p, align 4
  %vr = load i32, ptr %qr_p, align 4
  %ip1 = add i32 %i, 1
  %nzd = icmp ne i32 %vd, 0
  %nzc = icmp ne i32 %vc, 0
  %nzr = icmp ne i32 %vr, 0
  %edn = select i1 %nzd, i32 %ip1, i32 %ed
  %ecn = select i1 %nzc, i32 %ip1, i32 %ec
  %ern = select i1 %nzr, i32 %ip1, i32 %er
  %in = add i32 %i, 1
  %cnd = icmp slt i32 %in, 64
  br i1 %cnd, label %l, label %done
done:
  %c_lt_d = icmp slt i32 %ecn, %edn
  %m1 = select i1 %c_lt_d, i32 1, i32 0
  %b1 = select i1 %c_lt_d, i32 %ecn, i32 %edn
  %r_lt_b = icmp slt i32 %ern, %b1
  %m2 = select i1 %r_lt_b, i32 2, i32 %m1
  ret i32 %m2
}

define internal ptr @qt_scan_ptr(i32 %sc_mode) alwaysinline {
entry:
  %is_c = icmp eq i32 %sc_mode, 1
  %is_r = icmp eq i32 %sc_mode, 2
  %p0 = select i1 %is_c, ptr @qt_col_scan_8x8, ptr @qt_scan_8x8
  %p1 = select i1 %is_r, ptr @qt_row_scan_8x8, ptr %p0
  ret ptr %p1
}

define internal void @qt_rdoq_opt_eob_8x8(
    ptr %c_raw, ptr %q_buf, i32 %c_stride, i32 %q_stride, i32 %dc_q, i32 %ac_q, i32 %rdoq_mul) {
entry:
  call void @qt_rdoq_opt_eob_8x8_scan(ptr %c_raw, ptr %q_buf, i32 %c_stride, i32 %q_stride, i32 %dc_q, i32 %ac_q, ptr @qt_scan_8x8, i32 %rdoq_mul)
  ret void
}

define internal void @qt_rdoq_opt_eob_8x8_scan(
    ptr %c_raw, ptr %q_buf, i32 %c_stride, i32 %q_stride, i32 %dc_q, i32 %ac_q, ptr %scan, i32 %rdoq_mul) {
entry:
  %lbr_on = icmp sgt i32 %rdoq_mul, 22
  %lam_mul = sext i32 %rdoq_mul to i64
  %ac64 = sext i32 %ac_q to i64
  %ac2 = mul i64 %ac64, %ac64
  %ac2_14 = mul i64 %ac2, %lam_mul
  %lam16 = ashr i64 %ac2_14, 12
  %lam_ok = icmp sgt i64 %lam16, 0
  br i1 %lam_ok, label %find_eob, label %done

find_eob:
  br label %fe_l
fe_l:
  %fi = phi i32 [ 0, %find_eob ], [ %fin, %fe_l ]
  %eob = phi i32 [ 0, %find_eob ], [ %eob_n, %fe_l ]
  %pfs = getelementptr inbounds i32, ptr %scan, i32 %fi
  %fpos = load i32, ptr %pfs, align 4
  %fr = lshr i32 %fpos, 3
  %fc = and i32 %fpos, 7
  %frow = mul i32 %fr, %q_stride
  %fidx = add i32 %frow, %fc
  %pfq = getelementptr inbounds i32, ptr %q_buf, i32 %fidx
  %fqv = load i32, ptr %pfq, align 4
  %fnz = icmp ne i32 %fqv, 0
  %fip1 = add i32 %fi, 1
  %eob_n = select i1 %fnz, i32 %fip1, i32 %eob
  %fin = add i32 %fi, 1
  %fcnd = icmp slt i32 %fin, 64
  br i1 %fcnd, label %fe_l, label %chk_eob

chk_eob:
  %has_nz = icmp sgt i32 %eob_n, 0
  br i1 %has_nz, label %back_init, label %done

back_init:
  %si0 = sub i32 %eob_n, 1
  br label %bk_l

bk_l:
  %si = phi i32 [ %si0, %back_init ], [ %sin, %bk_next ]
  %acc_d = phi i64 [ 0, %back_init ], [ %acc_dn, %bk_next ]
  %acc_r = phi i64 [ 0, %back_init ], [ %acc_rn, %bk_next ]
  %best_g = phi i64 [ 0, %back_init ], [ %best_gn, %bk_next ]
  %best_eob = phi i32 [ %eob_n, %back_init ], [ %best_eobn, %bk_next ]
  %pbs = getelementptr inbounds i32, ptr %scan, i32 %si
  %bpos = load i32, ptr %pbs, align 4
  %br = lshr i32 %bpos, 3
  %bc = and i32 %bpos, 7
  %bqrow = mul i32 %br, %q_stride
  %bqidx = add i32 %bqrow, %bc
  %pbq = getelementptr inbounds i32, ptr %q_buf, i32 %bqidx
  %qv = load i32, ptr %pbq, align 4
  %q_nz = icmp ne i32 %qv, 0
  br i1 %q_nz, label %bk_nz, label %bk_z

bk_nz:
  %bcrow = mul i32 %br, %c_stride
  %bcidx = add i32 %bcrow, %bc
  %pbc = getelementptr inbounds i32, ptr %c_raw, i32 %bcidx
  %cv = load i32, ptr %pbc, align 4
  %is_dc = icmp eq i32 %bpos, 0
  %stp = select i1 %is_dc, i32 %dc_q, i32 %ac_q
  %cv64 = sext i32 %cv to i64
  %qv64 = sext i32 %qv to i64
  %stp64 = sext i32 %stp to i64
  %dq64 = mul i64 %qv64, %stp64
  %c2 = shl i64 %cv64, 1
  %c2m = sub i64 %c2, %dq64
  %dd_nz = mul i64 %dq64, %c2m
  %aq = call i32 @qt_abs(i32 %qv)
  %is1 = icmp eq i32 %aq, 1
  %is_hf = icmp eq i32 %dc_q, %ac_q
  %is_ac_nz = xor i1 %is_dc, true
  %lbr_ac = and i1 %lbr_on, %is_ac_nz
  %allow_z1 = or i1 %is_hf, %lbr_ac
  %try_z1 = and i1 %is1, %allow_z1
  %thr1 = mul i64 %lam16, 48
  %prune1 = icmp slt i64 %dd_nz, %thr1
  %do_z1 = and i1 %try_z1, %prune1
  br i1 %do_z1, label %bk_z1, label %bk_chk_step

bk_z1:
  store i32 0, ptr %pbq, align 4
  br label %bk_next

bk_chk_step:
  %ge2 = icmp sge i32 %aq, 2
  %try_st = and i1 %ge2, %is_hf
  br i1 %try_st, label %bk_eval_step, label %bk_keep

bk_eval_step:
  %acv0 = call i32 @qt_abs(i32 %cv)
  %acv64 = zext i32 %acv0 to i64
  %aq64 = zext i32 %aq to i64
  %aq2m1 = sub i64 %aq64, 0
  %aq2 = shl i64 %aq2m1, 1
  %aq2_1 = sub i64 %aq2, 1
  %mid_s = mul i64 %aq2_1, %stp64
  %acv2 = shl i64 %acv64, 1
  %st_diff = sub i64 %acv2, %mid_s
  %dd_step = mul i64 %stp64, %st_diff
  %is2_s = icmp eq i32 %aq, 2
  %st_w = select i1 %is2_s, i64 24, i64 32
  %thr_st = mul i64 %lam16, %st_w
  %do_st = icmp slt i64 %dd_step, %thr_st
  br i1 %do_st, label %bk_do_step, label %bk_keep

bk_do_step:
  %qv_pos = icmp sgt i32 %qv, 0
  %qv_dec = sub i32 %qv, 1
  %qv_inc = add i32 %qv, 1
  %qv_sh = select i1 %qv_pos, i32 %qv_dec, i32 %qv_inc
  store i32 %qv_sh, ptr %pbq, align 4
  %dd_sh = sub i64 %dd_nz, %dd_step
  %dr_sh = select i1 %is2_s, i64 48, i64 72
  br label %bk_next

bk_keep:
  %is2 = icmp eq i32 %aq, 2
  %rb0 = select i1 %is2, i64 72, i64 104
  %dr_nz = select i1 %is1, i64 48, i64 %rb0
  br label %bk_next

bk_z:
  br label %bk_next

bk_next:
  %dd = phi i64 [ %dd_nz, %bk_keep ], [ %dd_sh, %bk_do_step ], [ 0, %bk_z ], [ 0, %bk_z1 ]
  %dr0 = phi i64 [ %dr_nz, %bk_keep ], [ %dr_sh, %bk_do_step ], [ 6, %bk_z ], [ 6, %bk_z1 ]
  %sim1 = sub i32 %si, 1
  %p2_and = and i32 %si, %sim1
  %is_p2 = icmp eq i32 %p2_and, 0
  %gt0 = icmp sgt i32 %si, 0
  %bkt = and i1 %is_p2, %gt0
  %dr_bkt = select i1 %bkt, i64 24, i64 0
  %is0 = icmp eq i32 %si, 0
  %dr_z0 = select i1 %is0, i64 48, i64 0
  %dr1 = add i64 %dr0, %dr_bkt
  %dr = add i64 %dr1, %dr_z0
  %acc_dn = add i64 %acc_d, %dd
  %acc_rn = add i64 %acc_r, %dr
  %rcost = mul i64 %acc_rn, %lam16
  %gain = sub i64 %rcost, %acc_dn
  %better = icmp sgt i64 %gain, %best_g
  %best_gn = select i1 %better, i64 %gain, i64 %best_g
  %best_eobn = select i1 %better, i32 %si, i32 %best_eob
  %sin = sub i32 %si, 1
  %cont = icmp sge i32 %sin, 0
  br i1 %cont, label %bk_l, label %apply_chk

apply_chk:
  %do_prune = icmp slt i32 %best_eobn, %eob_n
  br i1 %do_prune, label %prune_l, label %done

prune_l:
  %pi = phi i32 [ %best_eobn, %apply_chk ], [ %pin, %prune_l ]
  %pps = getelementptr inbounds i32, ptr %scan, i32 %pi
  %ppos = load i32, ptr %pps, align 4
  %pr = lshr i32 %ppos, 3
  %pc = and i32 %ppos, 7
  %prow = mul i32 %pr, %q_stride
  %pidx = add i32 %prow, %pc
  %ppq = getelementptr inbounds i32, ptr %q_buf, i32 %pidx
  store i32 0, ptr %ppq, align 4
  %pin = add i32 %pi, 1
  %pcnd = icmp slt i32 %pin, %eob_n
  br i1 %pcnd, label %prune_l, label %done

done:
  ret void
}

define internal void @qt_enc_leaf_dct(
    ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr_cdf, ptr %src, ptr %rec,
    i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep) {
entry:
  %res_blk = alloca [16 x i32], align 16
  %coeff   = alloca [16 x i32], align 16
  %qcoeff  = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %p_rmul  = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 38
  %rmul_0  = load i32, ptr %p_rmul, align 4
  %rmul_ok = icmp sge i32 %rmul_0, 22
  %rmul    = select i1 %rmul_ok, i32 %rmul_0, i32 22
  %is4w = icmp eq i32 %bw, 4
  %is4h = icmp eq i32 %bh, 4
  %is44 = and i1 %is4w, %is4h
  br i1 %is44, label %fast4, label %chk8

chk8:
  %is8w = icmp eq i32 %bw, 8
  %is8h = icmp eq i32 %bh, 8
  %is88 = and i1 %is8w, %is8h
  br i1 %is88, label %dct8, label %chk16

chk16:
  %is16w = icmp eq i32 %bw, 16
  %is16h = icmp eq i32 %bh, 16
  %is1616 = and i1 %is16w, %is16h
  br i1 %is1616, label %dct16, label %chk32

chk32:
  %is32w = icmp eq i32 %bw, 32
  %is32h = icmp eq i32 %bh, 32
  %is3232 = and i1 %is32w, %is32h
  br i1 %is3232, label %dct32, label %chk64

chk64:
  %is64w = icmp eq i32 %bw, 64
  %is64h = icmp eq i32 %bh, 64
  %is6464 = and i1 %is64w, %is64h
  br i1 %is6464, label %dct64_4x32, label %chk64x32

chk64x32:
  %is64x32 = and i1 %is64w, %is32h
  br i1 %is64x32, label %dct64x32_2x32, label %chk32x16

chk32x16:
  %is32x16 = and i1 %is32w, %is16h
  br i1 %is32x16, label %dct32x16_2x16, label %chk32x64

chk32x64:
  %is32x64 = and i1 %is32w, %is64h
  br i1 %is32x64, label %dct32x64_2x32, label %chk16x32

chk16x32:
  %is16x32 = and i1 %is16w, %is32h
  br i1 %is16x32, label %dct16x32_2x16, label %coarse

dct32x64_2x32:
  %hr32x64_en = icmp ne ptr %p_hr_cdf, null
  br i1 %hr32x64_en, label %dct32x64_emit, label %dct32x64_run
dct32x64_emit:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %dct32x64_run
dct32x64_run:
  %p_hr32x64 = call ptr @qt_hr_cdf(ptr %bank, i32 32, i32 32)
  %y32x64_b = add i32 %y, 32
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr32x64, ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y,        i32 32, i32 32, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr32x64, ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y32x64_b, i32 32, i32 32, i32 %qstep)
  ret void

dct16x32_2x16:
  %hr16x32_en = icmp ne ptr %p_hr_cdf, null
  br i1 %hr16x32_en, label %dct16x32_emit, label %dct16x32_run
dct16x32_emit:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %dct16x32_run
dct16x32_run:
  %p_hr16x32 = call ptr @qt_hr_cdf(ptr %bank, i32 16, i32 16)
  %y16x32_b = add i32 %y, 16
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr16x32, ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y,        i32 16, i32 16, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr16x32, ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y16x32_b, i32 16, i32 16, i32 %qstep)
  ret void

dct64x32_2x32:
  %hr64x32_en = icmp ne ptr %p_hr_cdf, null
  br i1 %hr64x32_en, label %dct64x32_emit, label %dct64x32_run
dct64x32_emit:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %dct64x32_run
dct64x32_run:
  %p_hr64x32 = call ptr @qt_hr_cdf(ptr %bank, i32 32, i32 32)
  %x64x32_r = add i32 %x, 32
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr64x32, ptr %src, ptr %rec, i32 %w, i32 %x,        i32 %y, i32 32, i32 32, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr64x32, ptr %src, ptr %rec, i32 %w, i32 %x64x32_r, i32 %y, i32 32, i32 32, i32 %qstep)
  ret void

dct32x16_2x16:
  %hr32x16_en = icmp ne ptr %p_hr_cdf, null
  br i1 %hr32x16_en, label %dct32x16_emit, label %dct32x16_run
dct32x16_emit:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %dct32x16_run
dct32x16_run:
  %p_hr32x16 = call ptr @qt_hr_cdf(ptr %bank, i32 16, i32 16)
  %x32x16_r = add i32 %x, 16
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr32x16, ptr %src, ptr %rec, i32 %w, i32 %x,        i32 %y, i32 16, i32 16, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr32x16, ptr %src, ptr %rec, i32 %w, i32 %x32x16_r, i32 %y, i32 16, i32 16, i32 %qstep)
  ret void

dct64_4x32:
  ; Adaptive AV2 TX_64X64 (16x16 low-freq) vs 4x TX_32X32!
  %r64  = alloca [4096 x i32], align 16
  %c64  = alloca [256 x i32], align 16
  %dq64 = alloca [256 x i32], align 16
  %ir64 = alloca [4096 x i32], align 16
  %q64_8  = alloca [64 x i32], align 16
  %q64_hr = alloca [64 x i32], align 16
  %q64_vb = alloca [64 x i32], align 16
  %q64_br = alloca [64 x i32], align 16
  br label %e64y
e64y:
  %e64j = phi i32 [ 0, %dct64_4x32 ], [ %e64jn, %e64ye ]
  %e64_sad_y = phi i32 [ 0, %dct64_4x32 ], [ %e64_sad_x, %e64ye ]
  %e64yy = add i32 %y, %e64j
  %e64row = mul i32 %e64yy, %w
  %e64base = add i32 %e64row, %x
  %e64b = shl i32 %e64j, 6
  br label %e64x
e64x:
  %e64i = phi i32 [ 0, %e64y ], [ %e64in, %e64x ]
  %e64_sad_c = phi i32 [ %e64_sad_y, %e64y ], [ %e64_sad_x, %e64x ]
  %e64idx = add i32 %e64base, %e64i
  %e64ps = getelementptr inbounds i8, ptr %src, i32 %e64idx
  %e64pr = getelementptr inbounds i8, ptr %rec, i32 %e64idx
  %e64sb = load i8, ptr %e64ps, align 1
  %e64rb = load i8, ptr %e64pr, align 1
  %e64sv = zext i8 %e64sb to i32
  %e64rv = zext i8 %e64rb to i32
  %e64df = sub i32 %e64sv, %e64rv
  %e64adf = call i32 @qt_abs(i32 %e64df)
  %e64_sad_x = add i32 %e64_sad_c, %e64adf
  %e64bi = add i32 %e64b, %e64i
  %e64po = getelementptr inbounds [4096 x i32], ptr %r64, i32 0, i32 %e64bi
  store i32 %e64df, ptr %e64po, align 4
  %e64in = add i32 %e64i, 1
  %e64xc = icmp slt i32 %e64in, 64
  br i1 %e64xc, label %e64x, label %e64ye
e64ye:
  %e64jn = add i32 %e64j, 1
  %e64yc = icmp slt i32 %e64jn, 64
  br i1 %e64yc, label %e64y, label %e64_tx
e64_tx:
  %q64_ac0 = shl i32 %qstep, 2
  %q64_ac_lt = icmp slt i32 %q64_ac0, 8
  %q64_ac = select i1 %q64_ac_lt, i32 8, i32 %q64_ac0
  %dc64_0 = shl i32 %qstep, 1
  %dc64_lt = icmp slt i32 %dc64_0, 8
  %dc64 = select i1 %dc64_lt, i32 8, i32 %dc64_0
  %dc64_r = lshr i32 %dc64, 1
  %ac64_r = lshr i32 %q64_ac, 1
  %q64_half = lshr i32 %q64_ac, 2
  %q64_hf2 = add i32 %q64_ac, %q64_half
  %ac64_r2 = lshr i32 %q64_hf2, 1
  call void @av2_fdct64x64_16(ptr %r64, ptr %c64)
  call void @llvm.memset.p0.i64(ptr align 16 %dq64, i8 0, i64 1024, i1 false)
  br label %p64y
p64y:
  %p64j = phi i32 [ 0, %e64_tx ], [ %p64jn, %p64ye ]
  %p64s16 = shl i32 %p64j, 4
  %p64s16_vb = add i32 %p64s16, 128
  %p64s8 = shl i32 %p64j, 3
  br label %p64x
p64x:
  %p64i = phi i32 [ 0, %p64y ], [ %p64in, %p64x ]
  %i64_tl = add i32 %p64s16, %p64i
  %i64_hr = add i32 %i64_tl, 8
  %i64_vb = add i32 %p64s16_vb, %p64i
  %i64_br = add i32 %i64_vb, 8
  %i64_8  = add i32 %p64s8, %p64i
  ; TL 8x8
  %pc64_tl = getelementptr inbounds [256 x i32], ptr %c64, i32 0, i32 %i64_tl
  %vc64_tl = load i32, ptr %pc64_tl, align 4
  %is_dc64 = icmp eq i32 %i64_tl, 0
  %is_br4_r = icmp sge i32 %p64j, 4
  %is_br4_c = icmp sge i32 %p64i, 4
  %is_br4_64 = and i1 %is_br4_r, %is_br4_c
  %q64_t0 = select i1 %is_br4_64, i32 %q64_hf2, i32 %q64_ac
  %r64_t0 = select i1 %is_br4_64, i32 %ac64_r2, i32 %ac64_r
  %q64_tl = select i1 %is_dc64, i32 %dc64, i32 %q64_t0
  %r64_tl = select i1 %is_dc64, i32 %dc64_r, i32 %r64_t0
  %neg64_tl = icmp slt i32 %vc64_tl, 0
  %abs64_tl = call i32 @qt_abs(i32 %vc64_tl)
  %num64_tl = add i32 %abs64_tl, %r64_tl
  %mag64_tl = sdiv i32 %num64_tl, %q64_tl
  %nmag64_tl = sub i32 0, %mag64_tl
  %qv64_tl = select i1 %neg64_tl, i32 %nmag64_tl, i32 %mag64_tl
  %pq64_tl = getelementptr inbounds [64 x i32], ptr %q64_8, i32 0, i32 %i64_8
  store i32 %qv64_tl, ptr %pq64_tl, align 4
  ; HR 8x8
  %pc64_hr = getelementptr inbounds [256 x i32], ptr %c64, i32 0, i32 %i64_hr
  %vc64_hr = load i32, ptr %pc64_hr, align 4
  %neg64_hr = icmp slt i32 %vc64_hr, 0
  %abs64_hr = call i32 @qt_abs(i32 %vc64_hr)
  %num64_hr = add i32 %abs64_hr, %ac64_r2
  %mag64_hr = sdiv i32 %num64_hr, %q64_hf2
  %nmag64_hr = sub i32 0, %mag64_hr
  %qv64_hr = select i1 %neg64_hr, i32 %nmag64_hr, i32 %mag64_hr
  %pq64_hr = getelementptr inbounds [64 x i32], ptr %q64_hr, i32 0, i32 %i64_8
  store i32 %qv64_hr, ptr %pq64_hr, align 4
  ; VB 8x8
  %pc64_vb = getelementptr inbounds [256 x i32], ptr %c64, i32 0, i32 %i64_vb
  %vc64_vb = load i32, ptr %pc64_vb, align 4
  %neg64_vb = icmp slt i32 %vc64_vb, 0
  %abs64_vb = call i32 @qt_abs(i32 %vc64_vb)
  %num64_vb = add i32 %abs64_vb, %ac64_r2
  %mag64_vb = sdiv i32 %num64_vb, %q64_hf2
  %nmag64_vb = sub i32 0, %mag64_vb
  %qv64_vb = select i1 %neg64_vb, i32 %nmag64_vb, i32 %mag64_vb
  %pq64_vb = getelementptr inbounds [64 x i32], ptr %q64_vb, i32 0, i32 %i64_8
  store i32 %qv64_vb, ptr %pq64_vb, align 4
  ; BR 8x8
  %pc64_br = getelementptr inbounds [256 x i32], ptr %c64, i32 0, i32 %i64_br
  %vc64_br = load i32, ptr %pc64_br, align 4
  %neg64_br = icmp slt i32 %vc64_br, 0
  %abs64_br = call i32 @qt_abs(i32 %vc64_br)
  %num64_br = add i32 %abs64_br, %ac64_r2
  %mag64_br = sdiv i32 %num64_br, %q64_hf2
  %nmag64_br = sub i32 0, %mag64_br
  %qv64_br = select i1 %neg64_br, i32 %nmag64_br, i32 %mag64_br
  %pq64_br = getelementptr inbounds [64 x i32], ptr %q64_br, i32 0, i32 %i64_8
  store i32 %qv64_br, ptr %pq64_br, align 4
  %p64in = add i32 %p64i, 1
  %p64xc = icmp slt i32 %p64in, 8
  br i1 %p64xc, label %p64x, label %p64ye
p64ye:
  %p64jn = add i32 %p64j, 1
  %p64yc = icmp slt i32 %p64jn, 8
  br i1 %p64yc, label %p64y, label %rdoq64_go
rdoq64_go:
  call void @qt_rdoq_opt_eob_8x8(ptr %c64, ptr %q64_8, i32 16, i32 8, i32 %dc64, i32 %q64_ac, i32 %rmul)
  %c64_hr_p = getelementptr inbounds [256 x i32], ptr %c64, i32 0, i32 8
  %c64_vb_p = getelementptr inbounds [256 x i32], ptr %c64, i32 0, i32 128
  %c64_br_p = getelementptr inbounds [256 x i32], ptr %c64, i32 0, i32 136
  call void @qt_rdoq_opt_eob_8x8(ptr %c64_hr_p, ptr %q64_hr, i32 16, i32 8, i32 %q64_hf2, i32 %q64_hf2, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8(ptr %c64_vb_p, ptr %q64_vb, i32 16, i32 8, i32 %q64_hf2, i32 %q64_hf2, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8(ptr %c64_br_p, ptr %q64_br, i32 16, i32 8, i32 %q64_hf2, i32 %q64_hf2, i32 %rmul)
  br label %s64_y
s64_y:
  %s64j = phi i32 [ 0, %rdoq64_go ], [ %s64jn, %s64_ye ]
  %nz64_tl_y = phi i32 [ 0, %rdoq64_go ], [ %nz64_tl_x, %s64_ye ]
  %nz64_hf_y = phi i32 [ 0, %rdoq64_go ], [ %nz64_hf_x, %s64_ye ]
  %nz64_br_y = phi i32 [ 0, %rdoq64_go ], [ %nz64_br_x, %s64_ye ]
  %s64s16 = shl i32 %s64j, 4
  %s64s16_vb = add i32 %s64s16, 128
  %s64s8 = shl i32 %s64j, 3
  br label %s64_x
s64_x:
  %s64i = phi i32 [ 0, %s64_y ], [ %s64in, %s64_x ]
  %nz64_tl_c = phi i32 [ %nz64_tl_y, %s64_y ], [ %nz64_tl_x, %s64_x ]
  %nz64_hf_c = phi i32 [ %nz64_hf_y, %s64_y ], [ %nz64_hf_x, %s64_x ]
  %nz64_br_c = phi i32 [ %nz64_br_y, %s64_y ], [ %nz64_br_x, %s64_x ]
  %si64_tl = add i32 %s64s16, %s64i
  %si64_hr = add i32 %si64_tl, 8
  %si64_vb = add i32 %s64s16_vb, %s64i
  %si64_br = add i32 %si64_vb, 8
  %si64_8  = add i32 %s64s8, %s64i
  %psq64_tl = getelementptr inbounds [64 x i32], ptr %q64_8,  i32 0, i32 %si64_8
  %psq64_hr = getelementptr inbounds [64 x i32], ptr %q64_hr, i32 0, i32 %si64_8
  %psq64_vb = getelementptr inbounds [64 x i32], ptr %q64_vb, i32 0, i32 %si64_8
  %psq64_br = getelementptr inbounds [64 x i32], ptr %q64_br, i32 0, i32 %si64_8
  %vq64_tl = load i32, ptr %psq64_tl, align 4
  %vq64_hr = load i32, ptr %psq64_hr, align 4
  %vq64_vb = load i32, ptr %psq64_vb, align 4
  %vq64_br = load i32, ptr %psq64_br, align 4
  %sis_dc64 = icmp eq i32 %si64_tl, 0
  %sis_br4_r = icmp sge i32 %s64j, 4
  %sis_br4_c = icmp sge i32 %s64i, 4
  %sis_br4 = and i1 %sis_br4_r, %sis_br4_c
  %sq64_t0 = select i1 %sis_br4, i32 %q64_hf2, i32 %q64_ac
  %sq64_tl = select i1 %sis_dc64, i32 %dc64, i32 %sq64_t0
  %dv64_tl = mul i32 %vq64_tl, %sq64_tl
  %dv64_hr = mul i32 %vq64_hr, %q64_hf2
  %dv64_vb = mul i32 %vq64_vb, %q64_hf2
  %dv64_br = mul i32 %vq64_br, %q64_hf2
  %pdq64_tl = getelementptr inbounds [256 x i32], ptr %dq64, i32 0, i32 %si64_tl
  %pdq64_hr = getelementptr inbounds [256 x i32], ptr %dq64, i32 0, i32 %si64_hr
  %pdq64_vb = getelementptr inbounds [256 x i32], ptr %dq64, i32 0, i32 %si64_vb
  %pdq64_br = getelementptr inbounds [256 x i32], ptr %dq64, i32 0, i32 %si64_br
  store i32 %dv64_tl, ptr %pdq64_tl, align 4
  store i32 %dv64_hr, ptr %pdq64_hr, align 4
  store i32 %dv64_vb, ptr %pdq64_vb, align 4
  store i32 %dv64_br, ptr %pdq64_br, align 4
  %nz64_tl_x = or i32 %nz64_tl_c, %vq64_tl
  %nz64_h1 = or i32 %vq64_hr, %vq64_vb
  %nz64_h2 = or i32 %nz64_h1, %vq64_br
  %nz64_hf_x = or i32 %nz64_hf_c, %nz64_h2
  %nz64_br_x = or i32 %nz64_br_c, %vq64_br
  %s64in = add i32 %s64i, 1
  %s64xc = icmp slt i32 %s64in, 8
  br i1 %s64xc, label %s64_x, label %s64_ye
s64_ye:
  %s64jn = add i32 %s64j, 1
  %s64yc = icmp slt i32 %s64jn, 8
  br i1 %s64yc, label %s64_y, label %decide_tx64
decide_tx64:
  ; Pick 1x TX_64X64 when residual is low-frequency (sad_avg <= 8 and has_hf2_64 == 0, or all-zero)
  %nz64_all = or i32 %nz64_tl_x, %nz64_hf_x
  %tx64_sad_avg = lshr i32 %e64_sad_x, 12
  %tx64_is0 = icmp eq i32 %nz64_all, 0
  %tx64_low_e = icmp sle i32 %tx64_sad_avg, 6
  %tx64_skip = and i1 %tx64_is0, %tx64_low_e
  %hr64_en = icmp ne ptr %p_hr_cdf, null
  %do_skip64 = and i1 %hr64_en, %tx64_skip
  br i1 %do_skip64, label %dct64_emit_skip, label %dct64_chk_split
dct64_emit_skip:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_hr_cdf, i32 1)
  ret void
dct64_chk_split:
  br i1 %hr64_en, label %dct64_emit_outer, label %dct64_choose
dct64_emit_outer:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %dct64_choose
dct64_choose:
  ; Use 1x TX_64X64 (8x8 low-freq) when non-zero & purely low-freq (hf==0 && sad_avg <= 8); else 4x TX_32X32
  %tx64_nz = icmp ne i32 %nz64_all, 0
  %tx64_nohf = icmp eq i32 %nz64_hf_x, 0
  %tx64_sm = icmp sle i32 %tx64_sad_avg, 9
  %use_tx64_0 = and i1 %tx64_nz, %tx64_nohf
  %use_tx64 = and i1 %use_tx64_0, %tx64_sm
  %p_tx64_c = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 26, i32 0
  br i1 %use_tx64, label %dct64_single, label %dct64_split4
dct64_single:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_tx64_c, i32 1)
  %p_txb8_e64 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 13
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q64_8, ptr %p_txb8_e64, i32 1)
  call void @av2_idct64x64_8(ptr %dq64, ptr %ir64)
  br label %add64_y
add64_y:
  %a64j = phi i32 [ 0, %dct64_single ], [ %a64jn, %add64_ye ]
  %a64yy = add i32 %y, %a64j
  %a64row = mul i32 %a64yy, %w
  %a64base = add i32 %a64row, %x
  %a64b = shl i32 %a64j, 6
  br label %add64_x
add64_x:
  %a64i = phi i32 [ 0, %add64_y ], [ %a64in, %add64_x ]
  %a64bi = add i32 %a64b, %a64i
  %a64pi = getelementptr inbounds [4096 x i32], ptr %ir64, i32 0, i32 %a64bi
  %a64vr = load i32, ptr %a64pi, align 4
  %a64idx = add i32 %a64base, %a64i
  %a64po = getelementptr inbounds i8, ptr %rec, i32 %a64idx
  %a64old8 = load i8, ptr %a64po, align 1
  %a64old = zext i8 %a64old8 to i32
  %a64sv0 = add i32 %a64old, %a64vr
  %a64sv = call i32 @qt_clamp255(i32 %a64sv0)
  %a64sb = trunc i32 %a64sv to i8
  store i8 %a64sb, ptr %a64po, align 1
  %a64in = add i32 %a64i, 1
  %a64xc = icmp slt i32 %a64in, 64
  br i1 %a64xc, label %add64_x, label %add64_ye
add64_ye:
  %a64jn = add i32 %a64j, 1
  %a64yc = icmp slt i32 %a64jn, 64
  br i1 %a64yc, label %add64_y, label %add64_done
add64_done:
  ret void
dct64_split4:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_tx64_c, i32 1)
  br label %dct64_run4
dct64_run4:
  %p_hr64q = call ptr @qt_hr_cdf(ptr %bank, i32 32, i32 32)
  %x64_32 = add i32 %x, 32
  %y64_32 = add i32 %y, 32
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr64q, ptr %src, ptr %rec, i32 %w, i32 %x,      i32 %y,      i32 32, i32 32, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr64q, ptr %src, ptr %rec, i32 %w, i32 %x64_32, i32 %y,      i32 32, i32 32, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr64q, ptr %src, ptr %rec, i32 %w, i32 %x,      i32 %y64_32, i32 32, i32 32, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr64q, ptr %src, ptr %rec, i32 %w, i32 %x64_32, i32 %y64_32, i32 32, i32 32, i32 %qstep)
  ret void

dct32:
  %r32  = alloca [1024 x i32], align 16
  %c32  = alloca [1024 x i32], align 16
  %dq32 = alloca [1024 x i32], align 16
  %ir32 = alloca [1024 x i32], align 16
  %q32_8   = alloca [64 x i32], align 16
  %q32_hr  = alloca [64 x i32], align 16
  %q32_vb  = alloca [64 x i32], align 16
  %q32_br  = alloca [64 x i32], align 16
  %q32_hr2 = alloca [64 x i32], align 16
  %q32_vb2 = alloca [64 x i32], align 16
  %q32_mr2 = alloca [64 x i32], align 16
  %q32_mb2 = alloca [64 x i32], align 16
  br label %e32y
e32y:
  %e32j = phi i32 [ 0, %dct32 ], [ %e32jn, %e32ye ]
  %e32yy = add i32 %y, %e32j
  %e32row = mul i32 %e32yy, %w
  %e32base = add i32 %e32row, %x
  %e32b = shl i32 %e32j, 5
  br label %e32x
e32x:
  %e32i = phi i32 [ 0, %e32y ], [ %e32in, %e32x ]
  %e32idx = add i32 %e32base, %e32i
  %e32ps = getelementptr inbounds i8, ptr %src, i32 %e32idx
  %e32pr = getelementptr inbounds i8, ptr %rec, i32 %e32idx
  %e32sb = load i8, ptr %e32ps, align 1
  %e32rb = load i8, ptr %e32pr, align 1
  %e32sv = zext i8 %e32sb to i32
  %e32rv = zext i8 %e32rb to i32
  %e32df = sub i32 %e32sv, %e32rv
  %e32bi = add i32 %e32b, %e32i
  %e32po = getelementptr inbounds [1024 x i32], ptr %r32, i32 0, i32 %e32bi
  store i32 %e32df, ptr %e32po, align 4
  %e32in = add i32 %e32i, 1
  %e32xc = icmp slt i32 %e32in, 32
  br i1 %e32xc, label %e32x, label %e32ye
e32ye:
  %e32jn = add i32 %e32j, 1
  %e32yc = icmp slt i32 %e32jn, 32
  br i1 %e32yc, label %e32y, label %e32_tx
e32_tx:
  %q32_ac0 = shl i32 %qstep, 1
  %q32_ac_lt = icmp slt i32 %q32_ac0, 4
  %q32_ac = select i1 %q32_ac_lt, i32 4, i32 %q32_ac0
  %dc32_lt = icmp slt i32 %qstep, 4
  %dc32 = select i1 %dc32_lt, i32 4, i32 %qstep
  %dc32_r = lshr i32 %dc32, 1
  %ac32_r = lshr i32 %q32_ac, 1
  %q32_h8 = lshr i32 %q32_ac, 3
  %q32_h16 = lshr i32 %q32_ac, 4
  %q32_half = add i32 %q32_h8, %q32_h16
  %q32_hf2 = add i32 %q32_ac, %q32_half
  %ac32_r2 = lshr i32 %q32_hf2, 1
  %q32_hf3 = add i32 %q32_hf2, 0
  %ac32_r3 = lshr i32 %q32_hf3, 1
  call void @av2_fdct32x32_24(ptr %r32, ptr %c32)
  %tx32_nz_p = alloca i32, align 4
  %rd32_0 = call i64 @qt_tx32_rd_score(ptr %c32, i32 %dc32, i32 %q32_ac, i32 %q32_hf2, ptr %tx32_nz_p)
  %tx32_nz0 = load i32, ptr %tx32_nz_p, align 4
  %try_adst32 = icmp sge i32 %tx32_nz0, 2
  br i1 %try_adst32, label %tx32_rdo_init, label %tx32_rdo_done
tx32_rdo_init:
  %c32_try = alloca [1024 x i32], align 16
  %tmp_dct  = alloca [768 x i32], align 16
  %tmp_adst = alloca [768 x i32], align 16
  %tmp_flip = alloca [768 x i32], align 16
  call void @av2_ftx32_row24(ptr %r32, ptr %tmp_dct,  i32 0)
  call void @av2_ftx32_row24(ptr %r32, ptr %tmp_adst, i32 1)
  call void @av2_ftx32_row24(ptr %r32, ptr %tmp_flip, i32 2)
  %q32_64 = sext i32 %q32_ac to i64
  %q32_sq = mul i64 %q32_64, %q32_64
  %tx32_pen0 = mul i64 %q32_sq, 36
  %tx32_pen = lshr i64 %tx32_pen0, 8
  br label %tx32_rdo_l
tx32_rdo_l:
  %t32_i = phi i32 [ 1, %tx32_rdo_init ], [ %t32_in, %tx32_rdo_next ]
  %t32_best = phi i32 [ 0, %tx32_rdo_init ], [ %t32_bn, %tx32_rdo_next ]
  %t32_brd  = phi i64 [ %rd32_0, %tx32_rdo_init ], [ %t32_brdn, %tx32_rdo_next ]
  ; Pick shared precomputed row transform (DCT: 2,5 | ADST: 1,3,7 | Flip: 4,6,8)
  %tr_e1 = icmp eq i32 %t32_i, 1
  %tr_e3 = icmp eq i32 %t32_i, 3
  %tr_e7 = icmp eq i32 %t32_i, 7
  %tr_a0 = or i1 %tr_e1, %tr_e3
  %tr_adst = or i1 %tr_a0, %tr_e7
  %tr_e4 = icmp eq i32 %t32_i, 4
  %tr_e6 = icmp eq i32 %t32_i, 6
  %tr_e8 = icmp eq i32 %t32_i, 8
  %tr_f0 = or i1 %tr_e4, %tr_e6
  %tr_flip = or i1 %tr_f0, %tr_e8
  %tmp_sel0 = select i1 %tr_adst, ptr %tmp_adst, ptr %tmp_dct
  %tmp_sel  = select i1 %tr_flip, ptr %tmp_flip, ptr %tmp_sel0
  ; Pick column transform (DCT: 1,4 | ADST: 2,3,6 | Flip: 5,7,8)
  %tc_e2 = icmp eq i32 %t32_i, 2
  %tc_a0 = or i1 %tc_e2, %tr_e3
  %tc_adst = or i1 %tc_a0, %tr_e6
  %tc_e5 = icmp eq i32 %t32_i, 5
  %tc_f0 = or i1 %tc_e5, %tr_e7
  %tc_flip = or i1 %tc_f0, %tr_e8
  %ck_0 = select i1 %tc_adst, i32 1, i32 0
  %ck_s = select i1 %tc_flip, i32 2, i32 %ck_0
  call void @av2_ftx32_col24(ptr %tmp_sel, ptr %c32_try, i32 %ck_s)
  %rd_t0 = call i64 @qt_tx32_rd_score(ptr %c32_try, i32 %dc32, i32 %q32_ac, i32 %q32_hf2, ptr %tx32_nz_p)
  %rd_t = add i64 %rd_t0, %tx32_pen
  %t_win = icmp slt i64 %rd_t, %t32_brd
  br i1 %t_win, label %tx32_rdo_copy, label %tx32_rdo_next
tx32_rdo_copy:
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %c32, ptr align 16 %c32_try, i64 4096, i1 false)
  br label %tx32_rdo_next
tx32_rdo_next:
  %t32_bn   = phi i32 [ %t32_i, %tx32_rdo_copy ], [ %t32_best, %tx32_rdo_l ]
  %t32_brdn = phi i64 [ %rd_t,  %tx32_rdo_copy ], [ %t32_brd,  %tx32_rdo_l ]
  %t32_in = add i32 %t32_i, 1
  %t32_c = icmp sle i32 %t32_in, 8
  br i1 %t32_c, label %tx32_rdo_l, label %tx32_rdo_done
tx32_rdo_done:
  %best_tx32 = phi i32 [ 0, %e32_tx ], [ %t32_bn, %tx32_rdo_next ]
  call void @llvm.memset.p0.i64(ptr align 16 %dq32, i8 0, i64 4096, i1 false)
  br label %p32y
p32y:
  %p32j = phi i32 [ 0, %tx32_rdo_done ], [ %p32jn, %p32ye ]
  %nz32_y = phi i32 [ 0, %tx32_rdo_done ], [ %nz32_x, %p32ye ]
  %hf2_32_y = phi i32 [ 0, %tx32_rdo_done ], [ %hf2_32_x, %p32ye ]
  %p32s32 = shl i32 %p32j, 5
  %p32s32_bl = add i32 %p32s32, 128
  %p32s32_vb = add i32 %p32s32, 256
  %p32s8 = shl i32 %p32j, 3
  %p32s8_bl = add i32 %p32s8, 32
  %p32s4 = shl i32 %p32j, 2
  br label %p32x
p32x:
  %p32i = phi i32 [ 0, %p32y ], [ %p32in, %p32x ]
  %nz32_c = phi i32 [ %nz32_y, %p32y ], [ %nz32_x, %p32x ]
  %hf2_32_c = phi i32 [ %hf2_32_y, %p32y ], [ %hf2_32_x, %p32x ]
  %i32_tl = add i32 %p32s32, %p32i
  %i32_tr = add i32 %i32_tl, 4
  %i32_bl = add i32 %p32s32_bl, %p32i
  %i32_br = add i32 %i32_bl, 4
  %i32_hr = add i32 %i32_tl, 8
  %i32_vb = add i32 %p32s32_vb, %p32i
  %i8_tl  = add i32 %p32s8, %p32i
  %i8_tr  = add i32 %i8_tl, 4
  %i8_bl  = add i32 %p32s8_bl, %p32i
  %i8_br  = add i32 %i8_bl, 4
  %i32_4  = add i32 %p32s4, %p32i
  ; Quantize TL -> q32_8[0..3,0..3]
  %pc32_tl = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %i32_tl
  %vc32_tl = load i32, ptr %pc32_tl, align 4
  %is_dc32 = icmp eq i32 %i32_tl, 0
  %q_tl = select i1 %is_dc32, i32 %dc32, i32 %q32_ac
  %r_tl = select i1 %is_dc32, i32 %dc32_r, i32 %ac32_r
  %neg_tl = icmp slt i32 %vc32_tl, 0
  %abs_tl = call i32 @qt_abs(i32 %vc32_tl)
  %num_tl = add i32 %abs_tl, %r_tl
  %mag_tl = sdiv i32 %num_tl, %q_tl
  %nmag_tl = sub i32 0, %mag_tl
  %qv_tl = select i1 %neg_tl, i32 %nmag_tl, i32 %mag_tl
  %dqv_tl = mul i32 %qv_tl, %q_tl
  %pq32_tl = getelementptr inbounds [64 x i32], ptr %q32_8, i32 0, i32 %i8_tl
  %pdq32_tl = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %i32_tl
  store i32 %qv_tl, ptr %pq32_tl, align 4
  store i32 %dqv_tl, ptr %pdq32_tl, align 4
  ; Quantize TR -> q32_8[0..3,4..7]
  %pc32_tr = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %i32_tr
  %vc32_tr = load i32, ptr %pc32_tr, align 4
  %neg_tr = icmp slt i32 %vc32_tr, 0
  %abs_tr = call i32 @qt_abs(i32 %vc32_tr)
  %num_tr = add i32 %abs_tr, %ac32_r
  %mag_tr = sdiv i32 %num_tr, %q32_ac
  %nmag_tr = sub i32 0, %mag_tr
  %qv_tr = select i1 %neg_tr, i32 %nmag_tr, i32 %mag_tr
  %dqv_tr = mul i32 %qv_tr, %q32_ac
  %pq32_tr = getelementptr inbounds [64 x i32], ptr %q32_8, i32 0, i32 %i8_tr
  %pdq32_tr = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %i32_tr
  store i32 %qv_tr, ptr %pq32_tr, align 4
  store i32 %dqv_tr, ptr %pdq32_tr, align 4
  ; Quantize BL -> q32_8[4..7,0..3]
  %pc32_bl = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %i32_bl
  %vc32_bl = load i32, ptr %pc32_bl, align 4
  %neg_bl = icmp slt i32 %vc32_bl, 0
  %abs_bl = call i32 @qt_abs(i32 %vc32_bl)
  %num_bl = add i32 %abs_bl, %ac32_r
  %mag_bl = sdiv i32 %num_bl, %q32_ac
  %nmag_bl = sub i32 0, %mag_bl
  %qv_bl = select i1 %neg_bl, i32 %nmag_bl, i32 %mag_bl
  %dqv_bl = mul i32 %qv_bl, %q32_ac
  %pq32_bl = getelementptr inbounds [64 x i32], ptr %q32_8, i32 0, i32 %i8_bl
  %pdq32_bl = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %i32_bl
  store i32 %qv_bl, ptr %pq32_bl, align 4
  store i32 %dqv_bl, ptr %pdq32_bl, align 4
  ; Quantize BR -> q32_8[4..7,4..7]
  %pc32_br = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %i32_br
  %vc32_br = load i32, ptr %pc32_br, align 4
  %neg_br = icmp slt i32 %vc32_br, 0
  %abs_br = call i32 @qt_abs(i32 %vc32_br)
  %num_br = add i32 %abs_br, %ac32_r2
  %mag_br = sdiv i32 %num_br, %q32_hf2
  %nmag_br = sub i32 0, %mag_br
  %qv_br = select i1 %neg_br, i32 %nmag_br, i32 %mag_br
  %dqv_br = mul i32 %qv_br, %q32_hf2
  %pq32_br = getelementptr inbounds [64 x i32], ptr %q32_8, i32 0, i32 %i8_br
  %pdq32_br = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %i32_br
  store i32 %qv_br, ptr %pq32_br, align 4
  store i32 %dqv_br, ptr %pdq32_br, align 4
  %nz32_0 = or i32 %qv_tl, %qv_tr
  %nz32_1 = or i32 %qv_bl, %qv_br
  %nz32_2 = or i32 %nz32_0, %nz32_1
  %nz32_x = or i32 %nz32_c, %nz32_2
  %hf2_32_x = add i32 %hf2_32_c, 0
  %p32in = add i32 %p32i, 1
  %p32xc = icmp slt i32 %p32in, 4
  br i1 %p32xc, label %p32x, label %p32ye
p32ye:
  %p32jn = add i32 %p32j, 1
  %p32yc = icmp slt i32 %p32jn, 4
  br i1 %p32yc, label %p32y, label %h32y
h32y:
  %h32j = phi i32 [ 0, %p32ye ], [ %h32jn, %h32ye ]
  %hf8_y = phi i32 [ 0, %p32ye ], [ %hf8_x, %h32ye ]
  %h32s32 = shl i32 %h32j, 5
  %h32s32_vb = add i32 %h32s32, 256
  %h32s8 = shl i32 %h32j, 3
  br label %h32x
h32x:
  %h32i = phi i32 [ 0, %h32y ], [ %h32in, %h32x ]
  %hf8_c = phi i32 [ %hf8_y, %h32y ], [ %hf8_x, %h32x ]
  %hi32_hr0 = add i32 %h32s32, %h32i
  %hi32_hr = add i32 %hi32_hr0, 8
  %hi32_vb = add i32 %h32s32_vb, %h32i
  %hi32_br = add i32 %hi32_vb, 8
  %hi8 = add i32 %h32s8, %h32i
  %pc32_hr = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %hi32_hr
  %vc32_hr = load i32, ptr %pc32_hr, align 4
  %neg_hr = icmp slt i32 %vc32_hr, 0
  %abs_hr = call i32 @qt_abs(i32 %vc32_hr)
  %num_hr = add i32 %abs_hr, %ac32_r2
  %mag_hr = sdiv i32 %num_hr, %q32_hf2
  %nmag_hr = sub i32 0, %mag_hr
  %qv_hr = select i1 %neg_hr, i32 %nmag_hr, i32 %mag_hr
  %dqv_hr = mul i32 %qv_hr, %q32_hf2
  %pq32_hr = getelementptr inbounds [64 x i32], ptr %q32_hr, i32 0, i32 %hi8
  %pdq32_hr = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %hi32_hr
  store i32 %qv_hr, ptr %pq32_hr, align 4
  store i32 %dqv_hr, ptr %pdq32_hr, align 4
  %pc32_vb = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %hi32_vb
  %vc32_vb = load i32, ptr %pc32_vb, align 4
  %neg_vb = icmp slt i32 %vc32_vb, 0
  %abs_vb = call i32 @qt_abs(i32 %vc32_vb)
  %num_vb = add i32 %abs_vb, %ac32_r2
  %mag_vb = sdiv i32 %num_vb, %q32_hf2
  %nmag_vb = sub i32 0, %mag_vb
  %qv_vb = select i1 %neg_vb, i32 %nmag_vb, i32 %mag_vb
  %dqv_vb = mul i32 %qv_vb, %q32_hf2
  %pq32_vb = getelementptr inbounds [64 x i32], ptr %q32_vb, i32 0, i32 %hi8
  %pdq32_vb = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %hi32_vb
  store i32 %qv_vb, ptr %pq32_vb, align 4
  store i32 %dqv_vb, ptr %pdq32_vb, align 4
  %pc32_br8 = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %hi32_br
  %vc32_br8 = load i32, ptr %pc32_br8, align 4
  %neg_br8 = icmp slt i32 %vc32_br8, 0
  %abs_br8 = call i32 @qt_abs(i32 %vc32_br8)
  %num_br8 = add i32 %abs_br8, %ac32_r2
  %mag_br8 = sdiv i32 %num_br8, %q32_hf2
  %nmag_br8 = sub i32 0, %mag_br8
  %qv_br8 = select i1 %neg_br8, i32 %nmag_br8, i32 %mag_br8
  %dqv_br8 = mul i32 %qv_br8, %q32_hf2
  %pq32_br8 = getelementptr inbounds [64 x i32], ptr %q32_br, i32 0, i32 %hi8
  %pdq32_br8 = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %hi32_br
  store i32 %qv_br8, ptr %pq32_br8, align 4
  store i32 %dqv_br8, ptr %pdq32_br8, align 4
  ; Extended k=16..23 sub-bands: HR2 (0..7, 16..23) and VB2 (16..23, 0..7)
  %hi32_hr2 = add i32 %hi32_hr, 8
  %hi32_vb2 = add i32 %hi32_vb, 256
  %pc32_hr2 = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %hi32_hr2
  %vc32_hr2 = load i32, ptr %pc32_hr2, align 4
  %neg_hr2 = icmp slt i32 %vc32_hr2, 0
  %abs_hr2 = call i32 @qt_abs(i32 %vc32_hr2)
  %num_hr2 = add i32 %abs_hr2, %ac32_r3
  %mag_hr2 = sdiv i32 %num_hr2, %q32_hf3
  %nmag_hr2 = sub i32 0, %mag_hr2
  %qv_hr2 = select i1 %neg_hr2, i32 %nmag_hr2, i32 %mag_hr2
  %dqv_hr2 = mul i32 %qv_hr2, %q32_hf3
  %pq32_hr2 = getelementptr inbounds [64 x i32], ptr %q32_hr2, i32 0, i32 %hi8
  %pdq32_hr2 = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %hi32_hr2
  store i32 %qv_hr2, ptr %pq32_hr2, align 4
  store i32 %dqv_hr2, ptr %pdq32_hr2, align 4
  %pc32_vb2 = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %hi32_vb2
  %vc32_vb2 = load i32, ptr %pc32_vb2, align 4
  %neg_vb2 = icmp slt i32 %vc32_vb2, 0
  %abs_vb2 = call i32 @qt_abs(i32 %vc32_vb2)
  %num_vb2 = add i32 %abs_vb2, %ac32_r3
  %mag_vb2 = sdiv i32 %num_vb2, %q32_hf3
  %nmag_vb2 = sub i32 0, %mag_vb2
  %qv_vb2 = select i1 %neg_vb2, i32 %nmag_vb2, i32 %mag_vb2
  %dqv_vb2 = mul i32 %qv_vb2, %q32_hf3
  %pq32_vb2 = getelementptr inbounds [64 x i32], ptr %q32_vb2, i32 0, i32 %hi8
  %pdq32_vb2 = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %hi32_vb2
  store i32 %qv_vb2, ptr %pq32_vb2, align 4
  store i32 %dqv_vb2, ptr %pdq32_vb2, align 4
  ; Diagonal k=16..23 sub-bands: MR2 (8..15, 16..23) and MB2 (16..23, 8..15)
  %hi32_mr2 = add i32 %hi32_br, 8
  %hi32_mb2 = add i32 %hi32_vb2, 8
  %pc32_mr2 = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %hi32_mr2
  %vc32_mr2 = load i32, ptr %pc32_mr2, align 4
  %neg_mr2 = icmp slt i32 %vc32_mr2, 0
  %abs_mr2 = call i32 @qt_abs(i32 %vc32_mr2)
  %num_mr2 = add i32 %abs_mr2, %ac32_r3
  %mag_mr2 = sdiv i32 %num_mr2, %q32_hf3
  %nmag_mr2 = sub i32 0, %mag_mr2
  %qv_mr2 = select i1 %neg_mr2, i32 %nmag_mr2, i32 %mag_mr2
  %dqv_mr2 = mul i32 %qv_mr2, %q32_hf3
  %pq32_mr2 = getelementptr inbounds [64 x i32], ptr %q32_mr2, i32 0, i32 %hi8
  %pdq32_mr2 = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %hi32_mr2
  store i32 %qv_mr2, ptr %pq32_mr2, align 4
  store i32 %dqv_mr2, ptr %pdq32_mr2, align 4
  %pc32_mb2 = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 %hi32_mb2
  %vc32_mb2 = load i32, ptr %pc32_mb2, align 4
  %neg_mb2 = icmp slt i32 %vc32_mb2, 0
  %abs_mb2 = call i32 @qt_abs(i32 %vc32_mb2)
  %num_mb2 = add i32 %abs_mb2, %ac32_r3
  %mag_mb2 = sdiv i32 %num_mb2, %q32_hf3
  %nmag_mb2 = sub i32 0, %mag_mb2
  %qv_mb2 = select i1 %neg_mb2, i32 %nmag_mb2, i32 %mag_mb2
  %dqv_mb2 = mul i32 %qv_mb2, %q32_hf3
  %pq32_mb2 = getelementptr inbounds [64 x i32], ptr %q32_mb2, i32 0, i32 %hi8
  %pdq32_mb2 = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %hi32_mb2
  store i32 %qv_mb2, ptr %pq32_mb2, align 4
  store i32 %dqv_mb2, ptr %pdq32_mb2, align 4
  %hf8_1 = or i32 %qv_hr, %qv_vb
  %hf8_2 = or i32 %hf8_1, %qv_br8
  %hf8_3a = or i32 %qv_hr2, %qv_vb2
  %hf8_3b = or i32 %qv_mr2, %qv_mb2
  %hf8_3 = or i32 %hf8_3a, %hf8_3b
  %hf8_4 = or i32 %hf8_2, %hf8_3
  %hf8_x = or i32 %hf8_c, %hf8_4
  %h32in = add i32 %h32i, 1
  %h32xc = icmp slt i32 %h32in, 8
  br i1 %h32xc, label %h32x, label %h32ye
h32ye:
  %h32jn = add i32 %h32j, 1
  %h32yc = icmp slt i32 %h32jn, 8
  br i1 %h32yc, label %h32y, label %rdoq32_go
rdoq32_go:
  call void @qt_rdoq_opt_eob_8x8_scan(ptr %c32, ptr %q32_8, i32 32, i32 8, i32 %dc32, i32 %q32_ac, ptr @qt_col_scan_8x8, i32 %rmul)
  %c32_hr_p  = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 8
  %c32_vb_p  = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 256
  %c32_br_p  = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 264
  %c32_hr2_p = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 16
  %c32_vb2_p = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 512
  %c32_mr2_p = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 272
  %c32_mb2_p = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 520
  call void @qt_rdoq_opt_eob_8x8(ptr %c32_hr_p,  ptr %q32_hr,  i32 32, i32 8, i32 %q32_hf2, i32 %q32_hf2, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8_scan(ptr %c32_vb_p,  ptr %q32_vb,  i32 32, i32 8, i32 %q32_hf2, i32 %q32_hf2, ptr @qt_col_scan_8x8, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8(ptr %c32_br_p,  ptr %q32_br,  i32 32, i32 8, i32 %q32_hf2, i32 %q32_hf2, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8(ptr %c32_hr2_p, ptr %q32_hr2, i32 32, i32 8, i32 %q32_hf3, i32 %q32_hf3, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8(ptr %c32_vb2_p, ptr %q32_vb2, i32 32, i32 8, i32 %q32_hf3, i32 %q32_hf3, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8(ptr %c32_mr2_p, ptr %q32_mr2, i32 32, i32 8, i32 %q32_hf3, i32 %q32_hf3, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8(ptr %c32_mb2_p, ptr %q32_mb2, i32 32, i32 8, i32 %q32_hf3, i32 %q32_hf3, i32 %rmul)
  br label %r32_hsync_y
r32_hsync_y:
  %rh32j = phi i32 [ 0, %rdoq32_go ], [ %rh32jn, %r32_hsync_ye ]
  %hf8_sy = phi i32 [ 0, %rdoq32_go ], [ %hf8_sx, %r32_hsync_ye ]
  %br8_sy = phi i32 [ 0, %rdoq32_go ], [ %br8_sx, %r32_hsync_ye ]
  %hf3_sy = phi i32 [ 0, %rdoq32_go ], [ %hf3_sx, %r32_hsync_ye ]
  %hr2_sy = phi i32 [ 0, %rdoq32_go ], [ %hr2_sx, %r32_hsync_ye ]
  %hf3d_sy = phi i32 [ 0, %rdoq32_go ], [ %hf3d_sx, %r32_hsync_ye ]
  %mr2_sy  = phi i32 [ 0, %rdoq32_go ], [ %mr2_sx, %r32_hsync_ye ]
  %rh32s32 = shl i32 %rh32j, 5
  %rh32s32_vb = add i32 %rh32s32, 256
  %rh32s8 = shl i32 %rh32j, 3
  br label %r32_hsync_x
r32_hsync_x:
  %rh32i = phi i32 [ 0, %r32_hsync_y ], [ %rh32in, %r32_hsync_x ]
  %hf8_sc = phi i32 [ %hf8_sy, %r32_hsync_y ], [ %hf8_sx, %r32_hsync_x ]
  %br8_sc = phi i32 [ %br8_sy, %r32_hsync_y ], [ %br8_sx, %r32_hsync_x ]
  %hf3_sc = phi i32 [ %hf3_sy, %r32_hsync_y ], [ %hf3_sx, %r32_hsync_x ]
  %hr2_sc = phi i32 [ %hr2_sy, %r32_hsync_y ], [ %hr2_sx, %r32_hsync_x ]
  %hf3d_sc = phi i32 [ %hf3d_sy, %r32_hsync_y ], [ %hf3d_sx, %r32_hsync_x ]
  %mr2_sc  = phi i32 [ %mr2_sy, %r32_hsync_y ], [ %mr2_sx, %r32_hsync_x ]
  %rh32i8 = add i32 %rh32s8, %rh32i
  %rh32hr0 = add i32 %rh32s32, %rh32i
  %rh32hr = add i32 %rh32hr0, 8
  %rh32vb = add i32 %rh32s32_vb, %rh32i
  %rh32br = add i32 %rh32vb, 8
  %rh32hr2 = add i32 %rh32hr, 8
  %rh32vb2 = add i32 %rh32vb, 256
  %rh32mr2 = add i32 %rh32br, 8
  %rh32mb2 = add i32 %rh32vb2, 8
  %prh_q = getelementptr inbounds [64 x i32], ptr %q32_hr, i32 0, i32 %rh32i8
  %prv_q = getelementptr inbounds [64 x i32], ptr %q32_vb, i32 0, i32 %rh32i8
  %prb_q = getelementptr inbounds [64 x i32], ptr %q32_br, i32 0, i32 %rh32i8
  %prh2_q = getelementptr inbounds [64 x i32], ptr %q32_hr2, i32 0, i32 %rh32i8
  %prv2_q = getelementptr inbounds [64 x i32], ptr %q32_vb2, i32 0, i32 %rh32i8
  %prm2_q = getelementptr inbounds [64 x i32], ptr %q32_mr2, i32 0, i32 %rh32i8
  %prmb_q = getelementptr inbounds [64 x i32], ptr %q32_mb2, i32 0, i32 %rh32i8
  %vrh_q = load i32, ptr %prh_q, align 4
  %vrv_q = load i32, ptr %prv_q, align 4
  %vrb_q = load i32, ptr %prb_q, align 4
  %vrh2_q = load i32, ptr %prh2_q, align 4
  %vrv2_q = load i32, ptr %prv2_q, align 4
  %vrm2_q = load i32, ptr %prm2_q, align 4
  %vrmb_q = load i32, ptr %prmb_q, align 4
  %drh_q = mul i32 %vrh_q, %q32_hf2
  %drv_q = mul i32 %vrv_q, %q32_hf2
  %drb_q = mul i32 %vrb_q, %q32_hf2
  %drh2_q = mul i32 %vrh2_q, %q32_hf3
  %drv2_q = mul i32 %vrv2_q, %q32_hf3
  %drm2_q = mul i32 %vrm2_q, %q32_hf3
  %drmb_q = mul i32 %vrmb_q, %q32_hf3
  %prh_dq = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %rh32hr
  %prv_dq = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %rh32vb
  %prb_dq = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %rh32br
  %prh2_dq = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %rh32hr2
  %prv2_dq = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %rh32vb2
  %prm2_dq = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %rh32mr2
  %prmb_dq = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %rh32mb2
  store i32 %drh_q, ptr %prh_dq, align 4
  store i32 %drv_q, ptr %prv_dq, align 4
  store i32 %drb_q, ptr %prb_dq, align 4
  store i32 %drh2_q, ptr %prh2_dq, align 4
  store i32 %drv2_q, ptr %prv2_dq, align 4
  store i32 %drm2_q, ptr %prm2_dq, align 4
  store i32 %drmb_q, ptr %prmb_dq, align 4
  %hf8_s1 = or i32 %vrh_q, %vrv_q
  %hf8_s2 = or i32 %hf8_s1, %vrb_q
  %hf3_s1a = or i32 %vrh2_q, %vrv2_q
  %hf3_s1b = or i32 %vrm2_q, %vrmb_q
  %hf3_s1 = or i32 %hf3_s1a, %hf3_s1b
  %hf8_s3 = or i32 %hf8_s2, %hf3_s1
  %hf8_sx = or i32 %hf8_sc, %hf8_s3
  %br8_sx = or i32 %br8_sc, %vrb_q
  %hf3_sx = or i32 %hf3_sc, %hf3_s1
  %hr2_sx = or i32 %hr2_sc, %vrh2_q
  %hf3d_sx = or i32 %hf3d_sc, %hf3_s1b
  %mr2_sx = or i32 %mr2_sc, %vrm2_q
  %rh32in = add i32 %rh32i, 1
  %rh32xc = icmp slt i32 %rh32in, 8
  br i1 %rh32xc, label %r32_hsync_x, label %r32_hsync_ye
r32_hsync_ye:
  %rh32jn = add i32 %rh32j, 1
  %rh32yc = icmp slt i32 %rh32jn, 8
  br i1 %rh32yc, label %r32_hsync_y, label %r32_sync_y
r32_sync_y:
  %r32j = phi i32 [ 0, %r32_hsync_ye ], [ %r32jn, %r32_sync_ye ]
  %r32_nz_y = phi i32 [ %hf8_sx, %r32_hsync_ye ], [ %r32_nz_x, %r32_sync_ye ]
  %r32s32 = shl i32 %r32j, 5
  %r32s8  = shl i32 %r32j, 3
  br label %r32_sync_x
r32_sync_x:
  %r32i = phi i32 [ 0, %r32_sync_y ], [ %r32in, %r32_sync_x ]
  %r32_nz_c = phi i32 [ %r32_nz_y, %r32_sync_y ], [ %r32_nz_x, %r32_sync_x ]
  %r32i8 = add i32 %r32s8, %r32i
  %r32i32 = add i32 %r32s32, %r32i
  %pr32q = getelementptr inbounds [64 x i32], ptr %q32_8, i32 0, i32 %r32i8
  %rv32q = load i32, ptr %pr32q, align 4
  %r32_isdc = icmp eq i32 %r32i32, 0
  %r32_ge4j = icmp sge i32 %r32j, 4
  %r32_ge4i = icmp sge i32 %r32i, 4
  %r32_isbr = and i1 %r32_ge4j, %r32_ge4i
  %r32_q0 = select i1 %r32_isbr, i32 %q32_hf2, i32 %q32_ac
  %r32_qf = select i1 %r32_isdc, i32 %dc32, i32 %r32_q0
  %rv32dq_f = mul i32 %rv32q, %r32_qf
  %pr32dq = getelementptr inbounds [1024 x i32], ptr %dq32, i32 0, i32 %r32i32
  store i32 %rv32dq_f, ptr %pr32dq, align 4
  %r32_nz_x = or i32 %r32_nz_c, %rv32q
  %r32in = add i32 %r32i, 1
  %r32xc = icmp slt i32 %r32in, 8
  br i1 %r32xc, label %r32_sync_x, label %r32_sync_ye
r32_sync_ye:
  %r32jn = add i32 %r32j, 1
  %r32yc = icmp slt i32 %r32jn, 8
  br i1 %r32yc, label %r32_sync_y, label %z32_chk
z32_chk:
  %hr32_en = icmp ne ptr %p_hr_cdf, null
  br i1 %hr32_en, label %z32_hr, label %e32_ent
z32_hr:
  %z32_is0 = icmp eq i32 %r32_nz_x, 0
  br i1 %z32_is0, label %z32_skip, label %z32_emit1
z32_skip:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_hr_cdf, i32 1)
  ret void
z32_emit1:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %e32_ent
e32_ent:
  %p_tx32sp_e = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 36, i32 0
  %vtx32_sp = call i1 @qt_var_tx32_should_split(ptr %r32, ptr %c32, ptr %dq32, i32 %qstep)
  br i1 %vtx32_sp, label %e32_split16, label %e32_keep32
e32_split16:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_tx32sp_e, i32 1)
  %p_hr32q = call ptr @qt_hr_cdf(ptr %bank, i32 16, i32 16)
  %x32_16 = add i32 %x, 16
  %y32_16 = add i32 %y, 16
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr32q, ptr %src, ptr %rec, i32 %w, i32 %x,      i32 %y,      i32 16, i32 16, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr32q, ptr %src, ptr %rec, i32 %w, i32 %x32_16, i32 %y,      i32 16, i32 16, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr32q, ptr %src, ptr %rec, i32 %w, i32 %x,      i32 %y32_16, i32 16, i32 16, i32 %qstep)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr32q, ptr %src, ptr %rec, i32 %w, i32 %x32_16, i32 %y32_16, i32 16, i32 16, i32 %qstep)
  ret void
e32_keep32:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_tx32sp_e, i32 1)
  %p_txt32_e = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 34, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %best_tx32, ptr %p_txt32_e, i32 8)
  %p_txb8_e32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 13
  %p_hf2_32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 8, i32 0, i32 0
  %has_hf2_32 = icmp ne i32 %hf8_sx, 0
  %hf2_32_s = zext i1 %has_hf2_32 to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %hf2_32_s, ptr %p_hf2_32, i32 1)
  %tl32_nhf = xor i1 %has_hf2_32, true
  %tl32_k1  = and i1 %hr32_en, %tl32_nhf
  %tl32_knz = zext i1 %tl32_k1 to i32
  call void @av2_txb_msac_encode_8x8_col(ptr %enc, ptr %q32_8, ptr %p_txb8_e32, i32 %tl32_knz)
  br i1 %has_hf2_32, label %e32_hf2, label %e32_inv
e32_hf2:
  %p_txbhf_e32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 17
  %p_txbvb_e32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 19
  %p_br32_e = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 6, i32 0
  %has_br32_e = icmp ne i32 %br8_sx, 0
  %br32_s_e = zext i1 %has_br32_e to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %br32_s_e, ptr %p_br32_e, i32 1)
  %p_hf3_e = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 27, i32 0
  %has_hf3_e = icmp ne i32 %hf3_sx, 0
  %hf3_s_e = zext i1 %has_hf3_e to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %hf3_s_e, ptr %p_hf3_e, i32 1)
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q32_hr, ptr %p_txbhf_e32, i32 0)
  br label %chk_hrz_e
chk_hrz_e:
  %hze_i = phi i32 [ 0, %e32_hf2 ], [ %hze_in, %chk_hrz_e ]
  %hze_a = phi i32 [ 0, %e32_hf2 ], [ %hze_an, %chk_hrz_e ]
  %hze_p = getelementptr inbounds [64 x i32], ptr %q32_hr, i32 0, i32 %hze_i
  %hze_v = load i32, ptr %hze_p, align 4
  %hze_an = or i32 %hze_a, %hze_v
  %hze_in = add i32 %hze_i, 1
  %hze_c = icmp slt i32 %hze_in, 64
  br i1 %hze_c, label %chk_hrz_e, label %e32_vb_go
e32_vb_go:
  %hr_is0_e = icmp eq i32 %hze_an, 0
  %no_br32_e = xor i1 %has_br32_e, true
  %no_hf3_e = xor i1 %has_hf3_e, true
  %vb_k_e0 = and i1 %hr_is0_e, %no_br32_e
  %vb_k_e = and i1 %vb_k_e0, %no_hf3_e
  %vb_knz_e = zext i1 %vb_k_e to i32
  call void @av2_txb_msac_encode_8x8_col(ptr %enc, ptr %q32_vb, ptr %p_txbvb_e32, i32 %vb_knz_e)
  br i1 %has_br32_e, label %e32_br_go, label %e32_hf3_chk
e32_br_go:
  %p_txbbr_e32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 30
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q32_br, ptr %p_txbbr_e32, i32 1)
  br label %e32_hf3_chk
e32_hf3_chk:
  br i1 %has_hf3_e, label %e32_hf3_go, label %e32_inv
e32_hf3_go:
  %p_txbh3h_e = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 31
  %p_txbh3v_e = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 32
  %p_hf3d_e = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 29, i32 0
  %has_hf3d_e = icmp ne i32 %hf3d_sx, 0
  %hf3d_s_e = zext i1 %has_hf3d_e to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %hf3d_s_e, ptr %p_hf3d_e, i32 1)
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q32_hr2, ptr %p_txbh3h_e, i32 0)
  %hr2_is0_e = icmp eq i32 %hr2_sx, 0
  %no_hf3d_e = xor i1 %has_hf3d_e, true
  %vb2_k_e = and i1 %hr2_is0_e, %no_hf3d_e
  %vb2_knz_e = zext i1 %vb2_k_e to i32
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q32_vb2, ptr %p_txbh3v_e, i32 %vb2_knz_e)
  br i1 %has_hf3d_e, label %e32_hf3d_go, label %e32_inv
e32_hf3d_go:
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q32_mr2, ptr %p_txbh3h_e, i32 0)
  %mr2_is0_e = icmp eq i32 %mr2_sx, 0
  %mb2_knz_e = zext i1 %mr2_is0_e to i32
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q32_mb2, ptr %p_txbh3v_e, i32 %mb2_knz_e)
  br label %e32_inv
e32_inv:
  %e32_use24 = icmp ne i32 %hf3_sx, 0
  %e32_k1 = select i1 %e32_use24, i32 24, i32 16
  %e32_kl = select i1 %has_hf2_32, i32 %e32_k1, i32 8
  call void @av2_itx32x32_24(ptr %dq32, ptr %ir32, i32 %best_tx32, i32 %e32_kl)
  br label %s32y
s32y:
  %s32j = phi i32 [ 0, %e32_inv ], [ %s32jn, %s32ye ]
  %s32yy = add i32 %y, %s32j
  %s32row = mul i32 %s32yy, %w
  %s32base = add i32 %s32row, %x
  %s32b = shl i32 %s32j, 5
  br label %s32x
s32x:
  %s32i = phi i32 [ 0, %s32y ], [ %s32in, %s32x ]
  %s32bi = add i32 %s32b, %s32i
  %s32pi = getelementptr inbounds [1024 x i32], ptr %ir32, i32 0, i32 %s32bi
  %s32vr = load i32, ptr %s32pi, align 4
  %s32idx = add i32 %s32base, %s32i
  %s32po = getelementptr inbounds i8, ptr %rec, i32 %s32idx
  %s32old8 = load i8, ptr %s32po, align 1
  %s32old = zext i8 %s32old8 to i32
  %s32sv0 = add i32 %s32old, %s32vr
  %s32sv = call i32 @qt_clamp255(i32 %s32sv0)
  %s32sb = trunc i32 %s32sv to i8
  store i8 %s32sb, ptr %s32po, align 1
  %s32in = add i32 %s32i, 1
  %s32xc = icmp slt i32 %s32in, 32
  br i1 %s32xc, label %s32x, label %s32ye
s32ye:
  %s32jn = add i32 %s32j, 1
  %s32yc = icmp slt i32 %s32jn, 32
  br i1 %s32yc, label %s32y, label %e32_done
e32_done:
  ret void

dct16:
  %r16  = alloca [256 x i32], align 16
  %c16  = alloca [256 x i32], align 16
  %q16  = alloca [256 x i32], align 16
  %dq16 = alloca [256 x i32], align 16
  %ir16 = alloca [256 x i32], align 16
  br label %e16y
e16y:
  %e16j = phi i32 [ 0, %dct16 ], [ %e16jn, %e16ye ]
  %e16yy = add i32 %y, %e16j
  %e16row = mul i32 %e16yy, %w
  %e16base = add i32 %e16row, %x
  %e16b = shl i32 %e16j, 4
  br label %e16x
e16x:
  %e16i = phi i32 [ 0, %e16y ], [ %e16in, %e16x ]
  %e16idx = add i32 %e16base, %e16i
  %e16ps = getelementptr inbounds i8, ptr %src, i32 %e16idx
  %e16pr = getelementptr inbounds i8, ptr %rec, i32 %e16idx
  %e16sb = load i8, ptr %e16ps, align 1
  %e16rb = load i8, ptr %e16pr, align 1
  %e16sv = zext i8 %e16sb to i32
  %e16rv = zext i8 %e16rb to i32
  %e16df = sub i32 %e16sv, %e16rv
  %e16bi = add i32 %e16b, %e16i
  %e16po = getelementptr inbounds [256 x i32], ptr %r16, i32 0, i32 %e16bi
  store i32 %e16df, ptr %e16po, align 4
  %e16in = add i32 %e16i, 1
  %e16xc = icmp slt i32 %e16in, 16
  br i1 %e16xc, label %e16x, label %e16ye
e16ye:
  %e16jn = add i32 %e16j, 1
  %e16yc = icmp slt i32 %e16jn, 16
  br i1 %e16yc, label %e16y, label %e16_tx
e16_tx:
  %q16_ac = shl i32 %qstep, 3
  %q16_hf2_r = lshr i32 %q16_ac, 2
  %q16_hf2_0 = add i32 %q16_ac, %q16_hf2_r
  %dc16_0 = shl i32 %qstep, 2
  %dc16_lt = icmp slt i32 %dc16_0, 16
  %dc16 = select i1 %dc16_lt, i32 16, i32 %dc16_0
  call void @av2_ftx16x16(ptr %r16, ptr %c16, i32 0)
  %tx16_nz_p = alloca i32, align 4
  %rd16_0 = call i64 @qt_tx16_rd_score(ptr %c16, i32 %dc16, i32 %q16_ac, i32 %q16_hf2_0, ptr %tx16_nz_p)
  %tx16_nz0 = load i32, ptr %tx16_nz_p, align 4
  %try_adst16 = icmp sge i32 %tx16_nz0, 3
  br i1 %try_adst16, label %tx16_rdo_init, label %tx16_rdo_done
tx16_rdo_init:
  %c16_try = alloca [256 x i32], align 16
  %q16_64 = sext i32 %q16_ac to i64
  %q16_sq = mul i64 %q16_64, %q16_64
  %tx16_pen0 = mul i64 %q16_sq, 36
  %tx16_pen = lshr i64 %tx16_pen0, 8
  br label %tx16_rdo_l
tx16_rdo_l:
  %t16_i = phi i32 [ 1, %tx16_rdo_init ], [ %t16_in, %tx16_rdo_next ]
  %t16_best = phi i32 [ 0, %tx16_rdo_init ], [ %t16_bn, %tx16_rdo_next ]
  %t16_brd  = phi i64 [ %rd16_0, %tx16_rdo_init ], [ %t16_brdn, %tx16_rdo_next ]
  call void @av2_ftx16x16(ptr %r16, ptr %c16_try, i32 %t16_i)
  %rd16_t0 = call i64 @qt_tx16_rd_score(ptr %c16_try, i32 %dc16, i32 %q16_ac, i32 %q16_hf2_0, ptr %tx16_nz_p)
  %rd16_t = add i64 %rd16_t0, %tx16_pen
  %t16_win = icmp slt i64 %rd16_t, %t16_brd
  br i1 %t16_win, label %tx16_rdo_copy, label %tx16_rdo_next
tx16_rdo_copy:
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %c16, ptr align 16 %c16_try, i64 1024, i1 false)
  br label %tx16_rdo_next
tx16_rdo_next:
  %t16_bn   = phi i32 [ %t16_i, %tx16_rdo_copy ], [ %t16_best, %tx16_rdo_l ]
  %t16_brdn = phi i64 [ %rd16_t, %tx16_rdo_copy ], [ %t16_brd,  %tx16_rdo_l ]
  %t16_in = add i32 %t16_i, 1
  %t16_c = icmp sle i32 %t16_in, 8
  br i1 %t16_c, label %tx16_rdo_l, label %tx16_rdo_done
tx16_rdo_done:
  %best_tx16 = phi i32 [ 0, %e16_tx ], [ %t16_bn, %tx16_rdo_next ]
  call void @av2_quantize16x16(ptr %c16, ptr %q16, i32 %dc16, i32 %q16_ac)
  call void @qt_rdoq_opt_eob_8x8(ptr %c16, ptr %q16, i32 16, i32 16, i32 %dc16, i32 %q16_ac, i32 %rmul)
  ; Keep 8x8 top-left + HR(0..3,8..11) + VB(8..11,0..3) = 96 coeffs of 16x16 TX!
  br label %z16_l
z16_l:
  %z16i = phi i32 [ 0, %tx16_rdo_done ], [ %z16in, %z16_l ]
  %z16nz = phi i32 [ 0, %tx16_rdo_done ], [ %z16nz_n, %z16_l ]
  %z16r = lshr i32 %z16i, 4
  %z16c = and i32 %z16i, 15
  %in16_8r = icmp slt i32 %z16r, 8
  %in16_8c = icmp slt i32 %z16c, 8
  %in16_88 = and i1 %in16_8r, %in16_8c
  %in16_4r = icmp slt i32 %z16r, 4
  %in16_12c = icmp slt i32 %z16c, 12
  %in16_hr = and i1 %in16_4r, %in16_12c
  %in16_12r = icmp slt i32 %z16r, 12
  %in16_4c = icmp slt i32 %z16c, 4
  %in16_vb = and i1 %in16_12r, %in16_4c
  %in16_a = or i1 %in16_88, %in16_hr
  %in16k = or i1 %in16_a, %in16_vb
  %pq16 = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %z16i
  %qv16 = load i32, ptr %pq16, align 4
  %qk16 = select i1 %in16k, i32 %qv16, i32 0
  store i32 %qk16, ptr %pq16, align 4
  %z16nz_n = or i32 %z16nz, %qk16
  %z16in = add i32 %z16i, 1
  %z16d = icmp sge i32 %z16in, 256
  br i1 %z16d, label %z16_chk, label %z16_l
z16_chk:
  %hr16_en = icmp ne ptr %p_hr_cdf, null
  br i1 %hr16_en, label %z16_hr, label %p16_init
z16_hr:
  %z16_is0 = icmp eq i32 %z16nz_n, 0
  br i1 %z16_is0, label %z16_skip, label %z16_emit1
z16_skip:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_hr_cdf, i32 1)
  ret void
z16_emit1:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %p16_init
p16_init:
  %q16_8  = alloca [64 x i32], align 16
  %q16_hr = alloca [64 x i32], align 16
  %q16_vb = alloca [64 x i32], align 16
  br label %p16y
p16y:
  %p16j = phi i32 [ 0, %p16_init ], [ %p16jn, %p16ye ]
  %p16s16 = shl i32 %p16j, 4
  %p16s8  = shl i32 %p16j, 3
  br label %p16x
p16x:
  %p16i = phi i32 [ 0, %p16y ], [ %p16in, %p16x ]
  %i16 = add i32 %p16s16, %p16i
  %i16_8 = add i32 %p16s8, %p16i
  %ps16 = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %i16
  %pd16 = getelementptr inbounds [64 x i32], ptr %q16_8, i32 0, i32 %i16_8
  %vv16 = load i32, ptr %ps16, align 4
  store i32 %vv16, ptr %pd16, align 4
  %p16in = add i32 %p16i, 1
  %p16xc = icmp slt i32 %p16in, 8
  br i1 %p16xc, label %p16x, label %p16ye
p16ye:
  %p16jn = add i32 %p16j, 1
  %p16yc = icmp slt i32 %p16jn, 8
  br i1 %p16yc, label %p16y, label %p16_hf2_init
p16_hf2_init:
  ; Quantize HR(0..3,8..11) and VB(8..11,0..3) at 1.25x perceptual QM step
  %q16_half = lshr i32 %q16_ac, 2
  %q16_hf2 = add i32 %q16_ac, %q16_half
  %ac16_m7 = mul i32 %q16_hf2, 7
  %ac16_r2 = lshr i32 %ac16_m7, 4
  br label %p16_hf2_y
p16_hf2_y:
  %h16j = phi i32 [ 0, %p16_hf2_init ], [ %h16jn, %p16_hf2_ye ]
  %hf2_16_y = phi i32 [ 0, %p16_hf2_init ], [ %hf2_16_x, %p16_hf2_ye ]
  %h16s16 = shl i32 %h16j, 4
  %h16s16_vb = add i32 %h16s16, 128
  %h16s8  = shl i32 %h16j, 3
  br label %p16_hf2_x
p16_hf2_x:
  %h16i = phi i32 [ 0, %p16_hf2_y ], [ %h16in, %p16_hf2_x ]
  %hf2_16_c = phi i32 [ %hf2_16_y, %p16_hf2_y ], [ %hf2_16_x, %p16_hf2_x ]
  %i16_hr = add i32 %h16s16, %h16i
  %i16_hr8 = add i32 %i16_hr, 8
  %i16_vb = add i32 %h16s16_vb, %h16i
  %i16_8h = add i32 %h16s8, %h16i
  %pc16_hr = getelementptr inbounds [256 x i32], ptr %c16, i32 0, i32 %i16_hr8
  %pc16_vb = getelementptr inbounds [256 x i32], ptr %c16, i32 0, i32 %i16_vb
  %vc16_hr = load i32, ptr %pc16_hr, align 4
  %vc16_vb = load i32, ptr %pc16_vb, align 4
  %neg16_hr = icmp slt i32 %vc16_hr, 0
  %abs16_hr = call i32 @qt_abs(i32 %vc16_hr)
  %num16_hr = add i32 %abs16_hr, %ac16_r2
  %mag16_hr = sdiv i32 %num16_hr, %q16_hf2
  %nmag16_hr = sub i32 0, %mag16_hr
  %v16_hr = select i1 %neg16_hr, i32 %nmag16_hr, i32 %mag16_hr
  %neg16_vb = icmp slt i32 %vc16_vb, 0
  %abs16_vb = call i32 @qt_abs(i32 %vc16_vb)
  %num16_vb = add i32 %abs16_vb, %ac16_r2
  %mag16_vb = sdiv i32 %num16_vb, %q16_hf2
  %nmag16_vb = sub i32 0, %mag16_vb
  %v16_vb = select i1 %neg16_vb, i32 %nmag16_vb, i32 %mag16_vb
  %pd16_hr = getelementptr inbounds [64 x i32], ptr %q16_hr, i32 0, i32 %i16_8h
  %pd16_vb = getelementptr inbounds [64 x i32], ptr %q16_vb, i32 0, i32 %i16_8h
  store i32 %v16_hr, ptr %pd16_hr, align 4
  store i32 %v16_vb, ptr %pd16_vb, align 4
  %hf2_16_0 = or i32 %v16_hr, %v16_vb
  %hf2_16_x = or i32 %hf2_16_c, %hf2_16_0
  %h16in = add i32 %h16i, 1
  %h16xc = icmp slt i32 %h16in, 8
  br i1 %h16xc, label %p16_hf2_x, label %p16_hf2_ye
p16_hf2_ye:
  %h16jn = add i32 %h16j, 1
  %h16yc = icmp slt i32 %h16jn, 8
  br i1 %h16yc, label %p16_hf2_y, label %p16_rdoq_hf
p16_rdoq_hf:
  %c16_hr_p = getelementptr inbounds [256 x i32], ptr %c16, i32 0, i32 8
  %c16_vb_p = getelementptr inbounds [256 x i32], ptr %c16, i32 0, i32 128
  call void @qt_rdoq_opt_eob_8x8(ptr %c16_hr_p, ptr %q16_hr, i32 16, i32 8, i32 %q16_hf2, i32 %q16_hf2, i32 %rmul)
  call void @qt_rdoq_opt_eob_8x8_scan(ptr %c16_vb_p, ptr %q16_vb, i32 16, i32 8, i32 %q16_hf2, i32 %q16_hf2, ptr @qt_col_scan_8x8, i32 %rmul)
  br label %p16_hs_y
p16_hs_y:
  %hs16j = phi i32 [ 0, %p16_rdoq_hf ], [ %hs16jn, %p16_hs_ye ]
  %hf16_sy = phi i32 [ 0, %p16_rdoq_hf ], [ %hf16_sx, %p16_hs_ye ]
  %hs16s16 = shl i32 %hs16j, 4
  %hs16s16_vb = add i32 %hs16s16, 128
  %hs16s8 = shl i32 %hs16j, 3
  br label %p16_hs_x
p16_hs_x:
  %hs16i = phi i32 [ 0, %p16_hs_y ], [ %hs16in, %p16_hs_x ]
  %hf16_sc = phi i32 [ %hf16_sy, %p16_hs_y ], [ %hf16_sx, %p16_hs_x ]
  %hs16i8 = add i32 %hs16s8, %hs16i
  %hs16hr0 = add i32 %hs16s16, %hs16i
  %hs16hr = add i32 %hs16hr0, 8
  %hs16vb = add i32 %hs16s16_vb, %hs16i
  %phs_hr = getelementptr inbounds [64 x i32], ptr %q16_hr, i32 0, i32 %hs16i8
  %phs_vb = getelementptr inbounds [64 x i32], ptr %q16_vb, i32 0, i32 %hs16i8
  %vhs_hr = load i32, ptr %phs_hr, align 4
  %vhs_vb = load i32, ptr %phs_vb, align 4
  %pqs_hr = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %hs16hr
  %pqs_vb = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %hs16vb
  store i32 %vhs_hr, ptr %pqs_hr, align 4
  store i32 %vhs_vb, ptr %pqs_vb, align 4
  %hf16_s1 = or i32 %vhs_hr, %vhs_vb
  %hf16_sx = or i32 %hf16_sc, %hf16_s1
  %hs16in = add i32 %hs16i, 1
  %hs16xc = icmp slt i32 %hs16in, 8
  br i1 %hs16xc, label %p16_hs_x, label %p16_hs_ye
p16_hs_ye:
  %hs16jn = add i32 %hs16j, 1
  %hs16yc = icmp slt i32 %hs16jn, 8
  br i1 %hs16yc, label %p16_hs_y, label %e16_inv
e16_inv:
  %p_tx16_e = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 35, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %best_tx16, ptr %p_tx16_e, i32 8)
  %p_txb8_e16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 22
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q16_8, ptr %p_txb8_e16, i32 0)
  %p_hf2_16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 8, i32 1, i32 0
  %has_hf2_16 = icmp ne i32 %hf16_sx, 0
  %hf2_16_s = zext i1 %has_hf2_16 to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %hf2_16_s, ptr %p_hf2_16, i32 1)
  br i1 %has_hf2_16, label %e16_hf2, label %e16_dq
e16_hf2:
  %p_txbhf_e16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 23
  %p_txbvb_e16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 24
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q16_hr, ptr %p_txbhf_e16, i32 0)
  call void @av2_txb_msac_encode_8x8_col(ptr %enc, ptr %q16_vb, ptr %p_txbvb_e16, i32 0)
  br label %e16_dq
e16_dq:
  call void @av2_dequantize16x16(ptr %q16, ptr %dq16, i32 %dc16, i32 %q16_ac)
  br label %eq16_hf_y
eq16_hf_y:
  %eqj = phi i32 [ 0, %e16_dq ], [ %eqjn, %eq16_hf_ye ]
  %eqs16 = shl i32 %eqj, 4
  %eqs16_vb = add i32 %eqs16, 128
  br label %eq16_hf_x
eq16_hf_x:
  %eqi = phi i32 [ 0, %eq16_hf_y ], [ %eqin, %eq16_hf_x ]
  %eq_hr = add i32 %eqs16, %eqi
  %eq_hr8 = add i32 %eq_hr, 8
  %eq_vb = add i32 %eqs16_vb, %eqi
  %pq_ehr = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %eq_hr8
  %pq_evb = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %eq_vb
  %pd_ehr = getelementptr inbounds [256 x i32], ptr %dq16, i32 0, i32 %eq_hr8
  %pd_evb = getelementptr inbounds [256 x i32], ptr %dq16, i32 0, i32 %eq_vb
  %q_ehr = load i32, ptr %pq_ehr, align 4
  %q_evb = load i32, ptr %pq_evb, align 4
  %d_ehr = mul i32 %q_ehr, %q16_hf2
  %d_evb = mul i32 %q_evb, %q16_hf2
  store i32 %d_ehr, ptr %pd_ehr, align 4
  store i32 %d_evb, ptr %pd_evb, align 4
  %eqin = add i32 %eqi, 1
  %eqxc = icmp slt i32 %eqin, 8
  br i1 %eqxc, label %eq16_hf_x, label %eq16_hf_ye
eq16_hf_ye:
  %eqjn = add i32 %eqj, 1
  %eqyc = icmp slt i32 %eqjn, 8
  br i1 %eqyc, label %eq16_hf_y, label %e16_idct
e16_idct:
  %e16_kl = select i1 %has_hf2_16, i32 12, i32 8
  call void @av2_itx16x16(ptr %dq16, ptr %ir16, i32 %best_tx16, i32 %e16_kl)
  br label %s16y
s16y:
  %s16j = phi i32 [ 0, %e16_idct ], [ %s16jn, %s16ye ]
  %s16yy = add i32 %y, %s16j
  %s16row = mul i32 %s16yy, %w
  %s16base = add i32 %s16row, %x
  %s16b = shl i32 %s16j, 4
  br label %s16x
s16x:
  %s16i = phi i32 [ 0, %s16y ], [ %s16in, %s16x ]
  %s16bi = add i32 %s16b, %s16i
  %s16pi = getelementptr inbounds [256 x i32], ptr %ir16, i32 0, i32 %s16bi
  %s16vr = load i32, ptr %s16pi, align 4
  %s16idx = add i32 %s16base, %s16i
  %s16po = getelementptr inbounds i8, ptr %rec, i32 %s16idx
  %s16old8 = load i8, ptr %s16po, align 1
  %s16old = zext i8 %s16old8 to i32
  %s16sv0 = add i32 %s16old, %s16vr
  %s16sv = call i32 @qt_clamp255(i32 %s16sv0)
  %s16sb = trunc i32 %s16sv to i8
  store i8 %s16sb, ptr %s16po, align 1
  %s16in = add i32 %s16i, 1
  %s16xc = icmp slt i32 %s16in, 16
  br i1 %s16xc, label %s16x, label %s16ye
s16ye:
  %s16jn = add i32 %s16j, 1
  %s16yc = icmp slt i32 %s16jn, 16
  br i1 %s16yc, label %s16y, label %e16_done
e16_done:
  ret void

dct8:
  %r8   = alloca [64 x i32], align 16
  %c8   = alloca [64 x i32], align 16
  %q8   = alloca [64 x i32], align 16
  %dq8  = alloca [64 x i32], align 16
  %ir8  = alloca [64 x i32], align 16
  br label %e8y
e8y:
  %e8j = phi i32 [ 0, %dct8 ], [ %e8jn, %e8ye ]
  %e8yy = add i32 %y, %e8j
  %e8row = mul i32 %e8yy, %w
  %e8base = add i32 %e8row, %x
  %e8b8 = shl i32 %e8j, 3
  br label %e8x
e8x:
  %e8i = phi i32 [ 0, %e8y ], [ %e8in, %e8x ]
  %e8idx = add i32 %e8base, %e8i
  %e8ps = getelementptr inbounds i8, ptr %src, i32 %e8idx
  %e8pr = getelementptr inbounds i8, ptr %rec, i32 %e8idx
  %e8sb = load i8, ptr %e8ps, align 1
  %e8rb = load i8, ptr %e8pr, align 1
  %e8sv = zext i8 %e8sb to i32
  %e8rv = zext i8 %e8rb to i32
  %e8df = sub i32 %e8sv, %e8rv
  %e8bi = add i32 %e8b8, %e8i
  %e8po = getelementptr inbounds [64 x i32], ptr %r8, i32 0, i32 %e8bi
  store i32 %e8df, ptr %e8po, align 4
  %e8in = add i32 %e8i, 1
  %e8xc = icmp slt i32 %e8in, 8
  br i1 %e8xc, label %e8x, label %e8ye
e8ye:
  %e8jn = add i32 %e8j, 1
  %e8yc = icmp slt i32 %e8jn, 8
  br i1 %e8yc, label %e8y, label %e8_tx
e8_tx:
  %q8_ac = shl i32 %qstep, 2
  %dc_qs_0 = shl i32 %qstep, 1
  %dc_qs_lt = icmp slt i32 %dc_qs_0, 8
  %dc_qs = select i1 %dc_qs_lt, i32 8, i32 %dc_qs_0
  call void @av2_fdct8x8(ptr %r8, ptr %c8)
  call void @av2_quantize8x8(ptr %c8, ptr %q8, i32 %dc_qs, i32 %q8_ac)
  call void @qt_rdoq_opt_eob_8x8(ptr %c8, ptr %q8, i32 8, i32 8, i32 %dc_qs, i32 %q8_ac, i32 %rmul)
  ; Keep all 64 coeffs of 8x8 DCT via unified context-adaptive 8x8 TXB!
  br label %z8_l
z8_l:
  %zi = phi i32 [ 0, %e8_tx ], [ %zin, %z8_l ]
  %z8nz = phi i32 [ 0, %e8_tx ], [ %z8nz_n, %z8_l ]
  %pq8 = getelementptr inbounds [64 x i32], ptr %q8, i32 0, i32 %zi
  %qv8 = load i32, ptr %pq8, align 4
  %z8nz_n = or i32 %z8nz, %qv8
  %zin = add i32 %zi, 1
  %zdone = icmp sge i32 %zin, 64
  br i1 %zdone, label %z8_chk, label %z8_l
z8_chk:
  %hr8_en = icmp ne ptr %p_hr_cdf, null
  br i1 %hr8_en, label %z8_hr, label %e8_inv
z8_hr:
  %z8_is0 = icmp eq i32 %z8nz_n, 0
  br i1 %z8_is0, label %z8_skip, label %z8_emit1
z8_skip:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_hr_cdf, i32 1)
  ret void
z8_emit1:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %e8_inv
e8_inv:
  %p_txb8_e8 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 15
  %sk8 = zext i1 %hr8_en to i32
  call void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %q8, ptr %p_txb8_e8, i32 %sk8)
  br label %e8_dq
e8_dq:
  call void @av2_dequantize8x8(ptr %q8, ptr %dq8, i32 %dc_qs, i32 %q8_ac)
  call void @av2_idct8x8(ptr %dq8, ptr %ir8)
  br label %s8y
s8y:
  %s8j = phi i32 [ 0, %e8_dq ], [ %s8jn, %s8ye ]
  %s8yy = add i32 %y, %s8j
  %s8row = mul i32 %s8yy, %w
  %s8base = add i32 %s8row, %x
  %s8b8 = shl i32 %s8j, 3
  br label %s8x
s8x:
  %s8i = phi i32 [ 0, %s8y ], [ %s8in, %s8x ]
  %s8bi = add i32 %s8b8, %s8i
  %s8pi = getelementptr inbounds [64 x i32], ptr %ir8, i32 0, i32 %s8bi
  %s8vr = load i32, ptr %s8pi, align 4
  %s8idx = add i32 %s8base, %s8i
  %s8po = getelementptr inbounds i8, ptr %rec, i32 %s8idx
  %s8old8 = load i8, ptr %s8po, align 1
  %s8old = zext i8 %s8old8 to i32
  %s8sv0 = add i32 %s8old, %s8vr
  %s8sv = call i32 @qt_clamp255(i32 %s8sv0)
  %s8sb = trunc i32 %s8sv to i8
  store i8 %s8sb, ptr %s8po, align 1
  %s8in = add i32 %s8i, 1
  %s8xc = icmp slt i32 %s8in, 8
  br i1 %s8xc, label %s8x, label %s8ye
s8ye:
  %s8jn = add i32 %s8j, 1
  %s8yc = icmp slt i32 %s8jn, 8
  br i1 %s8yc, label %s8y, label %e8_done
e8_done:
  ret void

fast4:
  br label %l4y
l4y:
  %lj = phi i32 [ 0, %fast4 ], [ %ljn, %l4ye ]
  %lyy = add i32 %y, %lj
  %lrow = mul i32 %lyy, %w
  %lbase = add i32 %lrow, %x
  %lb4 = shl i32 %lj, 2
  br label %l4x
l4x:
  %li = phi i32 [ 0, %l4y ], [ %lin, %l4x ]
  %lidx = add i32 %lbase, %li
  %lps = getelementptr inbounds i8, ptr %src, i32 %lidx
  %lpr = getelementptr inbounds i8, ptr %rec, i32 %lidx
  %sb = load i8, ptr %lps, align 1
  %rb = load i8, ptr %lpr, align 1
  %sv = zext i8 %sb to i32
  %rv = zext i8 %rb to i32
  %df = sub i32 %sv, %rv
  %lbi = add i32 %lb4, %li
  %po = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %lbi
  store i32 %df, ptr %po, align 4
  %lin = add i32 %li, 1
  %lxc = icmp slt i32 %lin, 4
  br i1 %lxc, label %l4x, label %l4ye
l4ye:
  %ljn = add i32 %lj, 1
  %lyc = icmp slt i32 %ljn, 4
  br i1 %lyc, label %l4y, label %do_tx

coarse:
  ; Downsample (src - rec) into 4x4 sub-block averages
  %cw = lshr i32 %bw, 2
  %ch = lshr i32 %bh, 2
  %step_x = select i1 %is4w, i32 1, i32 %cw
  %step_y = select i1 %is4h, i32 1, i32 %ch
  %big = icmp sge i32 %bw, 32
  %sub_s = select i1 %big, i32 2, i32 1
  br label %cy_l
cy_l:
  %cy = phi i32 [ 0, %coarse ], [ %cyn, %cy_e ]
  %y0 = mul i32 %cy, %step_y
  %cy_is3 = icmp eq i32 %cy, 3
  %y1_0 = add i32 %y0, %step_y
  %y1 = select i1 %cy_is3, i32 %bh, i32 %y1_0
  %cy4 = shl i32 %cy, 2
  br label %cx_l
cx_l:
  %cx = phi i32 [ 0, %cy_l ], [ %cxn, %cx_e ]
  %x0 = mul i32 %cx, %step_x
  %cx_is3 = icmp eq i32 %cx, 3
  %x1_0 = add i32 %x0, %step_x
  %x1 = select i1 %cx_is3, i32 %bw, i32 %x1_0
  br label %sy_l
sy_l:
  %sj = phi i32 [ %y0, %cx_l ], [ %sjn, %sy_e ]
  %sum_y = phi i32 [ 0, %cx_l ], [ %sum_x, %sy_e ]
  %cnt_y = phi i32 [ 0, %cx_l ], [ %cnt_x, %sy_e ]
  %syy = add i32 %y, %sj
  %srow = mul i32 %syy, %w
  %sbase = add i32 %srow, %x
  br label %sx_l
sx_l:
  %si = phi i32 [ %x0, %sy_l ], [ %sin, %sx_l ]
  %sum_c = phi i32 [ %sum_y, %sy_l ], [ %sum_x, %sx_l ]
  %cnt_c = phi i32 [ %cnt_y, %sy_l ], [ %cnt_x, %sx_l ]
  %sidx = add i32 %sbase, %si
  %sps = getelementptr inbounds i8, ptr %src, i32 %sidx
  %spr = getelementptr inbounds i8, ptr %rec, i32 %sidx
  %ssb = load i8, ptr %sps, align 1
  %srb = load i8, ptr %spr, align 1
  %ssv = zext i8 %ssb to i32
  %srv = zext i8 %srb to i32
  %sdf = sub i32 %ssv, %srv
  %sum_x = add i32 %sum_c, %sdf
  %cnt_x = add i32 %cnt_c, 1
  %sin = add i32 %si, %sub_s
  %sxc = icmp slt i32 %sin, %x1
  br i1 %sxc, label %sx_l, label %sy_e
sy_e:
  %sjn = add i32 %sj, %sub_s
  %syc = icmp slt i32 %sjn, %y1
  br i1 %syc, label %sy_l, label %cx_e
cx_e:
  %avg = sdiv i32 %sum_x, %cnt_x
  %cbi = add i32 %cy4, %cx
  %cpo = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %cbi
  store i32 %avg, ptr %cpo, align 4
  %cxn = add i32 %cx, 1
  %cxc = icmp slt i32 %cxn, 4
  br i1 %cxc, label %cx_l, label %cy_e
cy_e:
  %cyn = add i32 %cy, 1
  %cyc = icmp slt i32 %cyn, 4
  br i1 %cyc, label %cy_l, label %do_tx

do_tx:
  %q4_ac = shl i32 %qstep, 1
  %dc_qs4_lt = icmp slt i32 %qstep, 4
  %dc_qs4 = select i1 %dc_qs4_lt, i32 4, i32 %qstep
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %dc_qs4, i32 %q4_ac)
  %dz4_en = icmp sgt i32 %rmul, 22
  br i1 %dz4_en, label %dz4_init, label %dz4_done
dz4_init:
  %dz4_thr0 = mul i32 %q4_ac, 3
  %dz4_thr = lshr i32 %dz4_thr0, 2
  br label %dz4_l
dz4_l:
  %dz4i = phi i32 [ 1, %dz4_init ], [ %dz4in, %dz4_l ]
  %pdz4q = getelementptr inbounds [16 x i32], ptr %qcoeff, i32 0, i32 %dz4i
  %vdz4q = load i32, ptr %pdz4q, align 4
  %adz4q = call i32 @qt_abs(i32 %vdz4q)
  %dz4_is1 = icmp eq i32 %adz4q, 1
  %pdz4c = getelementptr inbounds [16 x i32], ptr %coeff, i32 0, i32 %dz4i
  %vdz4c = load i32, ptr %pdz4c, align 4
  %adz4c = call i32 @qt_abs(i32 %vdz4c)
  %dz4_sm = icmp slt i32 %adz4c, %dz4_thr
  %dz4_z = and i1 %dz4_is1, %dz4_sm
  %vdz4_out = select i1 %dz4_z, i32 0, i32 %vdz4q
  store i32 %vdz4_out, ptr %pdz4q, align 4
  %dz4in = add i32 %dz4i, 1
  %dz4c = icmp slt i32 %dz4in, 16
  br i1 %dz4c, label %dz4_l, label %dz4_done
dz4_done:
  %hr4_en = icmp ne ptr %p_hr_cdf, null
  br i1 %hr4_en, label %z4_l, label %do_tx_enc
z4_l:
  %z4i = phi i32 [ 0, %dz4_done ], [ %z4in, %z4_l ]
  %z4nz = phi i32 [ 0, %dz4_done ], [ %z4nz_n, %z4_l ]
  %pq4 = getelementptr inbounds [16 x i32], ptr %qcoeff, i32 0, i32 %z4i
  %qv4 = load i32, ptr %pq4, align 4
  %z4nz_n = or i32 %z4nz, %qv4
  %z4in = add i32 %z4i, 1
  %z4d = icmp sge i32 %z4in, 16
  br i1 %z4d, label %z4_hr, label %z4_l
z4_hr:
  %z4_is0 = icmp eq i32 %z4nz_n, 0
  br i1 %z4_is0, label %z4_skip, label %z4_emit1
z4_skip:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_hr_cdf, i32 1)
  ret void
z4_emit1:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_hr_cdf, i32 1)
  br label %do_tx_enc
do_tx_enc:
  %p_txb4_e4 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 14
  %sk4 = zext i1 %hr4_en to i32
  call void @av2_txb_msac_encode_4x4_ctx(ptr %enc, ptr %qcoeff, ptr %p_txb4_e4, i32 %sk4)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %dc_qs4, i32 %q4_ac)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  call void @qt_add_bilinear_4x4(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, ptr %inv_res)
  ret void
}

define internal void @qt_dec_leaf_dct(
    ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec,
    i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep, i32 %known_nz) {
entry:
  %is8w = icmp eq i32 %bw, 8
  %is8h = icmp eq i32 %bh, 8
  %is88 = and i1 %is8w, %is8h
  br i1 %is88, label %dec8, label %dchk16

dchk16:
  %is16w = icmp eq i32 %bw, 16
  %is16h = icmp eq i32 %bh, 16
  %is1616 = and i1 %is16w, %is16h
  br i1 %is1616, label %dec16, label %dchk32

dchk32:
  %is32w = icmp eq i32 %bw, 32
  %is32h = icmp eq i32 %bh, 32
  %is3232 = and i1 %is32w, %is32h
  br i1 %is3232, label %dec32, label %dchk64

dchk64:
  %is64w = icmp eq i32 %bw, 64
  %is64h = icmp eq i32 %bh, 64
  %is6464 = and i1 %is64w, %is64h
  br i1 %is6464, label %dec64_4x32, label %dchk64x32

dchk64x32:
  %is64x32_d = and i1 %is64w, %is32h
  br i1 %is64x32_d, label %dec64x32_2x32, label %dchk32x16

dchk32x16:
  %is32x16_d = and i1 %is32w, %is16h
  br i1 %is32x16_d, label %dec32x16_2x16, label %dchk32x64

dchk32x64:
  %is32x64_d = and i1 %is32w, %is64h
  br i1 %is32x64_d, label %dec32x64_2x32, label %dchk16x32

dchk16x32:
  %is16x32_d = and i1 %is16w, %is32h
  br i1 %is16x32_d, label %dec16x32_2x16, label %dec4

dec32x64_2x32:
  %p_dhr32x64 = call ptr @qt_hr_cdf(ptr %bank, i32 32, i32 32)
  %dy32x64_b = add i32 %y, 32
  %d32x64_hr0 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr32x64, i32 1)
  %d32x64_nz0 = icmp ne i32 %d32x64_hr0, 0
  br i1 %d32x64_nz0, label %d32x64_q0, label %d32x64_q1_chk
d32x64_q0:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %y, i32 32, i32 32, i32 %qstep, i32 1)
  br label %d32x64_q1_chk
d32x64_q1_chk:
  %d32x64_hr1 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr32x64, i32 1)
  %d32x64_nz1 = icmp ne i32 %d32x64_hr1, 0
  br i1 %d32x64_nz1, label %d32x64_q1, label %d32x64_done
d32x64_q1:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %dy32x64_b, i32 32, i32 32, i32 %qstep, i32 1)
  br label %d32x64_done
d32x64_done:
  ret void

dec16x32_2x16:
  %p_dhr16x32 = call ptr @qt_hr_cdf(ptr %bank, i32 16, i32 16)
  %dy16x32_b = add i32 %y, 16
  %d16x32_hr0 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr16x32, i32 1)
  %d16x32_nz0 = icmp ne i32 %d16x32_hr0, 0
  br i1 %d16x32_nz0, label %d16x32_q0, label %d16x32_q1_chk
d16x32_q0:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %y, i32 16, i32 16, i32 %qstep, i32 1)
  br label %d16x32_q1_chk
d16x32_q1_chk:
  %d16x32_hr1 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr16x32, i32 1)
  %d16x32_nz1 = icmp ne i32 %d16x32_hr1, 0
  br i1 %d16x32_nz1, label %d16x32_q1, label %d16x32_done
d16x32_q1:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %dy16x32_b, i32 16, i32 16, i32 %qstep, i32 1)
  br label %d16x32_done
d16x32_done:
  ret void

dec64x32_2x32:
  %p_dhr64x32 = call ptr @qt_hr_cdf(ptr %bank, i32 32, i32 32)
  %dx64x32_r = add i32 %x, 32
  %d64x32_hr0 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr64x32, i32 1)
  %d64x32_nz0 = icmp ne i32 %d64x32_hr0, 0
  br i1 %d64x32_nz0, label %d64x32_q0, label %d64x32_q1_chk
d64x32_q0:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %y, i32 32, i32 32, i32 %qstep, i32 1)
  br label %d64x32_q1_chk
d64x32_q1_chk:
  %d64x32_hr1 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr64x32, i32 1)
  %d64x32_nz1 = icmp ne i32 %d64x32_hr1, 0
  br i1 %d64x32_nz1, label %d64x32_q1, label %d64x32_done
d64x32_q1:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %dx64x32_r, i32 %y, i32 32, i32 32, i32 %qstep, i32 1)
  br label %d64x32_done
d64x32_done:
  ret void

dec32x16_2x16:
  %p_dhr32x16 = call ptr @qt_hr_cdf(ptr %bank, i32 16, i32 16)
  %dx32x16_r = add i32 %x, 16
  %d32x16_hr0 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr32x16, i32 1)
  %d32x16_nz0 = icmp ne i32 %d32x16_hr0, 0
  br i1 %d32x16_nz0, label %d32x16_q0, label %d32x16_q1_chk
d32x16_q0:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %y, i32 16, i32 16, i32 %qstep, i32 1)
  br label %d32x16_q1_chk
d32x16_q1_chk:
  %d32x16_hr1 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr32x16, i32 1)
  %d32x16_nz1 = icmp ne i32 %d32x16_hr1, 0
  br i1 %d32x16_nz1, label %d32x16_q1, label %d32x16_done
d32x16_q1:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %dx32x16_r, i32 %y, i32 16, i32 16, i32 %qstep, i32 1)
  br label %d32x16_done
d32x16_done:
  ret void

dec64_4x32:
  %p_dtx64 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 26, i32 0
  %dtx64_sp = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dtx64, i32 1)
  %dtx64_is4 = icmp ne i32 %dtx64_sp, 0
  br i1 %dtx64_is4, label %dec64_run4, label %dec64_single
dec64_single:
  %q64_8_d = alloca [64 x i32], align 16
  %dq64_d  = alloca [256 x i32], align 16
  %ir64_d  = alloca [4096 x i32], align 16
  %p_txb8_d64 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 13
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q64_8_d, ptr %p_txb8_d64, i32 1)
  call void @llvm.memset.p0.i64(ptr align 16 %dq64_d, i8 0, i64 1024, i1 false)
  %dq64_ac0 = shl i32 %qstep, 2
  %dq64_ac_lt = icmp slt i32 %dq64_ac0, 8
  %dq64_ac = select i1 %dq64_ac_lt, i32 8, i32 %dq64_ac0
  %ddc64_0 = shl i32 %qstep, 1
  %ddc64_lt = icmp slt i32 %ddc64_0, 8
  %ddc64 = select i1 %ddc64_lt, i32 8, i32 %ddc64_0
  %dq64_half = lshr i32 %dq64_ac, 2
  %dq64_hf2 = add i32 %dq64_ac, %dq64_half
  br label %du64y
du64y:
  %du64j = phi i32 [ 0, %dec64_single ], [ %du64jn, %du64ye ]
  %du64s16 = shl i32 %du64j, 4
  %du64s8 = shl i32 %du64j, 3
  br label %du64x
du64x:
  %du64i = phi i32 [ 0, %du64y ], [ %du64in, %du64x ]
  %di64_16 = add i32 %du64s16, %du64i
  %di64_8  = add i32 %du64s8, %du64i
  %pq64_d = getelementptr inbounds [64 x i32], ptr %q64_8_d, i32 0, i32 %di64_8
  %vq64_d = load i32, ptr %pq64_d, align 4
  %dis_dc64 = icmp eq i32 %di64_16, 0
  %dis_br4_r = icmp sge i32 %du64j, 4
  %dis_br4_c = icmp sge i32 %du64i, 4
  %dis_br4 = and i1 %dis_br4_r, %dis_br4_c
  %dq64_t0 = select i1 %dis_br4, i32 %dq64_hf2, i32 %dq64_ac
  %dq64_q  = select i1 %dis_dc64, i32 %ddc64, i32 %dq64_t0
  %dv64_d = mul i32 %vq64_d, %dq64_q
  %pdq64_d = getelementptr inbounds [256 x i32], ptr %dq64_d, i32 0, i32 %di64_16
  store i32 %dv64_d, ptr %pdq64_d, align 4
  %du64in = add i32 %du64i, 1
  %du64xc = icmp slt i32 %du64in, 8
  br i1 %du64xc, label %du64x, label %du64ye
du64ye:
  %du64jn = add i32 %du64j, 1
  %du64yc = icmp slt i32 %du64jn, 8
  br i1 %du64yc, label %du64y, label %d64_inv
d64_inv:
  call void @av2_idct64x64_8(ptr %dq64_d, ptr %ir64_d)
  br label %da64_y
da64_y:
  %da64j = phi i32 [ 0, %d64_inv ], [ %da64jn, %da64_ye ]
  %da64yy = add i32 %y, %da64j
  %da64row = mul i32 %da64yy, %w
  %da64base = add i32 %da64row, %x
  %da64b = shl i32 %da64j, 6
  br label %da64_x
da64_x:
  %da64i = phi i32 [ 0, %da64_y ], [ %da64in, %da64_x ]
  %da64bi = add i32 %da64b, %da64i
  %da64pi = getelementptr inbounds [4096 x i32], ptr %ir64_d, i32 0, i32 %da64bi
  %da64vr = load i32, ptr %da64pi, align 4
  %da64idx = add i32 %da64base, %da64i
  %da64po = getelementptr inbounds i8, ptr %rec, i32 %da64idx
  %da64old8 = load i8, ptr %da64po, align 1
  %da64old = zext i8 %da64old8 to i32
  %da64sv0 = add i32 %da64old, %da64vr
  %da64sv = call i32 @qt_clamp255(i32 %da64sv0)
  %da64sb = trunc i32 %da64sv to i8
  store i8 %da64sb, ptr %da64po, align 1
  %da64in = add i32 %da64i, 1
  %da64xc = icmp slt i32 %da64in, 64
  br i1 %da64xc, label %da64_x, label %da64_ye
da64_ye:
  %da64jn = add i32 %da64j, 1
  %da64yc = icmp slt i32 %da64jn, 64
  br i1 %da64yc, label %da64_y, label %da64_done
da64_done:
  ret void
dec64_run4:
  %p_dhr64q = call ptr @qt_hr_cdf(ptr %bank, i32 32, i32 32)
  %dx64_32 = add i32 %x, 32
  %dy64_32 = add i32 %y, 32
  %d64_hr0 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr64q, i32 1)
  %d64_nz0 = icmp ne i32 %d64_hr0, 0
  br i1 %d64_nz0, label %d64q0, label %d64q1_chk
d64q0:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %y, i32 32, i32 32, i32 %qstep, i32 1)
  br label %d64q1_chk
d64q1_chk:
  %d64_hr1 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr64q, i32 1)
  %d64_nz1 = icmp ne i32 %d64_hr1, 0
  br i1 %d64_nz1, label %d64q1, label %d64q2_chk
d64q1:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %dx64_32, i32 %y, i32 32, i32 32, i32 %qstep, i32 1)
  br label %d64q2_chk
d64q2_chk:
  %d64_hr2 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr64q, i32 1)
  %d64_nz2 = icmp ne i32 %d64_hr2, 0
  br i1 %d64_nz2, label %d64q2, label %d64q3_chk
d64q2:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %dy64_32, i32 32, i32 32, i32 %qstep, i32 1)
  br label %d64q3_chk
d64q3_chk:
  %d64_hr3 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhr64q, i32 1)
  %d64_nz3 = icmp ne i32 %d64_hr3, 0
  br i1 %d64_nz3, label %d64q3, label %d64q_done
d64q3:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %dx64_32, i32 %dy64_32, i32 32, i32 32, i32 %qstep, i32 1)
  br label %d64q_done
d64q_done:
  ret void

dec32:
  %q32_8_d   = alloca [64 x i32], align 16
  %q32_hr_d  = alloca [64 x i32], align 16
  %q32_vb_d  = alloca [64 x i32], align 16
  %q32_br_d  = alloca [64 x i32], align 16
  %q32_hr2_d = alloca [64 x i32], align 16
  %q32_vb2_d = alloca [64 x i32], align 16
  %q32_mr2_d = alloca [64 x i32], align 16
  %q32_mb2_d = alloca [64 x i32], align 16
  %dq32_d   = alloca [1024 x i32], align 16
  %ir32_d   = alloca [1024 x i32], align 16
  %p_tx32sp_d = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 36, i32 0
  %dtx32_sp = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_tx32sp_d, i32 1)
  %dis_sp16 = icmp ne i32 %dtx32_sp, 0
  br i1 %dis_sp16, label %d32_split16, label %d32_keep32
d32_split16:
  %dp_hr32q = call ptr @qt_hr_cdf(ptr %bank, i32 16, i32 16)
  %dx32_16 = add i32 %x, 16
  %dy32_16 = add i32 %y, 16
  %d32q0 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %dp_hr32q, i32 1)
  %d32q0_nz = icmp ne i32 %d32q0, 0
  br i1 %d32q0_nz, label %d32_q0, label %d32_q1c
d32_q0:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x,      i32 %y,      i32 16, i32 16, i32 %qstep, i32 1)
  br label %d32_q1c
d32_q1c:
  %d32q1 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %dp_hr32q, i32 1)
  %d32q1_nz = icmp ne i32 %d32q1, 0
  br i1 %d32q1_nz, label %d32_q1, label %d32_q2c
d32_q1:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %dx32_16, i32 %y,      i32 16, i32 16, i32 %qstep, i32 1)
  br label %d32_q2c
d32_q2c:
  %d32q2 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %dp_hr32q, i32 1)
  %d32q2_nz = icmp ne i32 %d32q2, 0
  br i1 %d32q2_nz, label %d32_q2, label %d32_q3c
d32_q2:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x,      i32 %dy32_16, i32 16, i32 16, i32 %qstep, i32 1)
  br label %d32_q3c
d32_q3c:
  %d32q3 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %dp_hr32q, i32 1)
  %d32q3_nz = icmp ne i32 %d32q3, 0
  br i1 %d32q3_nz, label %d32_q3, label %d32_sp_done
d32_q3:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %dx32_16, i32 %dy32_16, i32 16, i32 16, i32 %qstep, i32 1)
  br label %d32_sp_done
d32_sp_done:
  ret void
d32_keep32:
  %p_txb8_d32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 13
  %p_dtxt32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 34, i32 0
  %dtx32 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dtxt32, i32 8)
  %p_dhf2_32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 8, i32 0, i32 0
  %dhf2_32 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhf2_32, i32 1)
  %dhas_hf2_32 = icmp ne i32 %dhf2_32, 0
  %dtl32_nhf = xor i1 %dhas_hf2_32, true
  %dtl32_hsk = icmp ne i32 %known_nz, 0
  %dtl32_k1  = and i1 %dtl32_hsk, %dtl32_nhf
  %dtl32_knz = zext i1 %dtl32_k1 to i32
  call void @av2_txb_msac_decode_8x8_col(ptr %dec, ptr %q32_8_d, ptr %p_txb8_d32, i32 %dtl32_knz)
  br i1 %dhas_hf2_32, label %dec32_hf2, label %dec32_z2
dec32_hf2:
  %p_txbhf_d32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 17
  %p_txbvb_d32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 19
  %p_br32_d = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 6, i32 0
  %dbr32_s = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_br32_d, i32 1)
  %dhas_br32 = icmp ne i32 %dbr32_s, 0
  %p_hf3_d = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 27, i32 0
  %dhf3_s = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_hf3_d, i32 1)
  %dhas_hf3 = icmp ne i32 %dhf3_s, 0
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q32_hr_d, ptr %p_txbhf_d32, i32 0)
  br label %chk_hrz_d
chk_hrz_d:
  %hzd_i = phi i32 [ 0, %dec32_hf2 ], [ %hzd_in, %chk_hrz_d ]
  %hzd_a = phi i32 [ 0, %dec32_hf2 ], [ %hzd_an, %chk_hrz_d ]
  %hzd_p = getelementptr inbounds [64 x i32], ptr %q32_hr_d, i32 0, i32 %hzd_i
  %hzd_v = load i32, ptr %hzd_p, align 4
  %hzd_an = or i32 %hzd_a, %hzd_v
  %hzd_in = add i32 %hzd_i, 1
  %hzd_c = icmp slt i32 %hzd_in, 64
  br i1 %hzd_c, label %chk_hrz_d, label %d32_vb_go
d32_vb_go:
  %hr_is0_d = icmp eq i32 %hzd_an, 0
  %no_br32_d = xor i1 %dhas_br32, true
  %no_hf3_d = xor i1 %dhas_hf3, true
  %vb_k_d0 = and i1 %hr_is0_d, %no_br32_d
  %vb_k_d = and i1 %vb_k_d0, %no_hf3_d
  %vb_knz_d = zext i1 %vb_k_d to i32
  call void @av2_txb_msac_decode_8x8_col(ptr %dec, ptr %q32_vb_d, ptr %p_txbvb_d32, i32 %vb_knz_d)
  br i1 %dhas_br32, label %d32_br_go, label %d32_br_z
d32_br_go:
  %p_txbbr_d32 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 30
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q32_br_d, ptr %p_txbbr_d32, i32 1)
  br label %d32_hf3_chk
d32_br_z:
  call void @llvm.memset.p0.i64(ptr align 16 %q32_br_d, i8 0, i64 256, i1 false)
  br label %d32_hf3_chk
d32_hf3_chk:
  br i1 %dhas_hf3, label %d32_hf3_go, label %d32_hf3_z
d32_hf3_go:
  %p_txbh3h_d = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 31
  %p_txbh3v_d = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 32
  %p_hf3d_d = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 29, i32 0
  %dhf3d_s = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_hf3d_d, i32 1)
  %dhas_hf3d = icmp ne i32 %dhf3d_s, 0
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q32_hr2_d, ptr %p_txbh3h_d, i32 0)
  br label %chk_hr2z_d
chk_hr2z_d:
  %hz2d_i = phi i32 [ 0, %d32_hf3_go ], [ %hz2d_in, %chk_hr2z_d ]
  %hz2d_a = phi i32 [ 0, %d32_hf3_go ], [ %hz2d_an, %chk_hr2z_d ]
  %hz2d_p = getelementptr inbounds [64 x i32], ptr %q32_hr2_d, i32 0, i32 %hz2d_i
  %hz2d_v = load i32, ptr %hz2d_p, align 4
  %hz2d_an = or i32 %hz2d_a, %hz2d_v
  %hz2d_in = add i32 %hz2d_i, 1
  %hz2d_c = icmp slt i32 %hz2d_in, 64
  br i1 %hz2d_c, label %chk_hr2z_d, label %d32_vb2_go
d32_vb2_go:
  %hr2_is0_d = icmp eq i32 %hz2d_an, 0
  %no_hf3d_d = xor i1 %dhas_hf3d, true
  %vb2_k_d = and i1 %hr2_is0_d, %no_hf3d_d
  %vb2_knz_d = zext i1 %vb2_k_d to i32
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q32_vb2_d, ptr %p_txbh3v_d, i32 %vb2_knz_d)
  br i1 %dhas_hf3d, label %d32_hf3d_go, label %d32_hf3d_z
d32_hf3d_go:
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q32_mr2_d, ptr %p_txbh3h_d, i32 0)
  br label %chk_mr2z_d
chk_mr2z_d:
  %mz2d_i = phi i32 [ 0, %d32_hf3d_go ], [ %mz2d_in, %chk_mr2z_d ]
  %mz2d_a = phi i32 [ 0, %d32_hf3d_go ], [ %mz2d_an, %chk_mr2z_d ]
  %mz2d_p = getelementptr inbounds [64 x i32], ptr %q32_mr2_d, i32 0, i32 %mz2d_i
  %mz2d_v = load i32, ptr %mz2d_p, align 4
  %mz2d_an = or i32 %mz2d_a, %mz2d_v
  %mz2d_in = add i32 %mz2d_i, 1
  %mz2d_c = icmp slt i32 %mz2d_in, 64
  br i1 %mz2d_c, label %chk_mr2z_d, label %d32_mb2_go
d32_mb2_go:
  %mr2_is0_d = icmp eq i32 %mz2d_an, 0
  %mb2_knz_d = zext i1 %mr2_is0_d to i32
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q32_mb2_d, ptr %p_txbh3v_d, i32 %mb2_knz_d)
  br label %dec32_body
d32_hf3d_z:
  call void @llvm.memset.p0.i64(ptr align 16 %q32_mr2_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_mb2_d, i8 0, i64 256, i1 false)
  br label %dec32_body
d32_hf3_z:
  call void @llvm.memset.p0.i64(ptr align 16 %q32_hr2_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_vb2_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_mr2_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_mb2_d, i8 0, i64 256, i1 false)
  br label %dec32_body
dec32_z2:
  call void @llvm.memset.p0.i64(ptr align 16 %q32_hr_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_vb_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_br_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_hr2_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_vb2_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_mr2_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q32_mb2_d, i8 0, i64 256, i1 false)
  br label %dec32_body
dec32_body:
  %dhas_hf3_f = phi i1 [ %dhas_hf3, %d32_mb2_go ], [ %dhas_hf3, %d32_hf3d_z ], [ false, %d32_hf3_z ], [ false, %dec32_z2 ]
  call void @llvm.memset.p0.i64(ptr align 16 %dq32_d, i8 0, i64 4096, i1 false)
  %dq32_ac0 = shl i32 %qstep, 1
  %dq32_ac_lt = icmp slt i32 %dq32_ac0, 4
  %dq32_ac = select i1 %dq32_ac_lt, i32 4, i32 %dq32_ac0
  %ddc32_lt = icmp slt i32 %qstep, 4
  %ddc32 = select i1 %ddc32_lt, i32 4, i32 %qstep
  %dq32_h8 = lshr i32 %dq32_ac, 3
  %dq32_h16 = lshr i32 %dq32_ac, 4
  %dq32_half = add i32 %dq32_h8, %dq32_h16
  %dq32_hf2 = add i32 %dq32_ac, %dq32_half
  %dq32_hf3 = add i32 %dq32_hf2, 0
  br label %du32y
du32y:
  %du32j = phi i32 [ 0, %dec32_body ], [ %du32jn, %du32ye ]
  %du32s32 = shl i32 %du32j, 5
  %du32s32_bl = add i32 %du32s32, 128
  %du32s32_vb = add i32 %du32s32, 256
  %du32s8  = shl i32 %du32j, 3
  %du32s8_bl = add i32 %du32s8, 32
  %du32s4  = shl i32 %du32j, 2
  br label %du32x
du32x:
  %du32i = phi i32 [ 0, %du32y ], [ %du32in, %du32x ]
  %di32_tl = add i32 %du32s32, %du32i
  %di32_tr = add i32 %di32_tl, 4
  %di32_bl = add i32 %du32s32_bl, %du32i
  %di32_br = add i32 %di32_bl, 4
  %di32_hr = add i32 %di32_tl, 8
  %di32_vb = add i32 %du32s32_vb, %du32i
  %di8_tl  = add i32 %du32s8, %du32i
  %di8_tr  = add i32 %di8_tl, 4
  %di8_bl  = add i32 %du32s8_bl, %du32i
  %di8_br  = add i32 %di8_bl, 4
  %di32_4  = add i32 %du32s4, %du32i
  %ps32_tl = getelementptr inbounds [64 x i32], ptr %q32_8_d, i32 0, i32 %di8_tl
  %ps32_tr = getelementptr inbounds [64 x i32], ptr %q32_8_d, i32 0, i32 %di8_tr
  %ps32_bl = getelementptr inbounds [64 x i32], ptr %q32_8_d, i32 0, i32 %di8_bl
  %ps32_br = getelementptr inbounds [64 x i32], ptr %q32_8_d, i32 0, i32 %di8_br
  %vv32_tl = load i32, ptr %ps32_tl, align 4
  %vv32_tr = load i32, ptr %ps32_tr, align 4
  %vv32_bl = load i32, ptr %ps32_bl, align 4
  %vv32_br = load i32, ptr %ps32_br, align 4
  %dis_dc32 = icmp eq i32 %di32_tl, 0
  %dq_tl_q = select i1 %dis_dc32, i32 %ddc32, i32 %dq32_ac
  %dv32_tl = mul i32 %vv32_tl, %dq_tl_q
  %dv32_tr = mul i32 %vv32_tr, %dq32_ac
  %dv32_bl = mul i32 %vv32_bl, %dq32_ac
  %dv32_br = mul i32 %vv32_br, %dq32_hf2
  %pd32_tl = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %di32_tl
  %pd32_tr = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %di32_tr
  %pd32_bl = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %di32_bl
  %pd32_br = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %di32_br
  store i32 %dv32_tl, ptr %pd32_tl, align 4
  store i32 %dv32_tr, ptr %pd32_tr, align 4
  store i32 %dv32_bl, ptr %pd32_bl, align 4
  store i32 %dv32_br, ptr %pd32_br, align 4
  %du32in = add i32 %du32i, 1
  %du32xc = icmp slt i32 %du32in, 4
  br i1 %du32xc, label %du32x, label %du32ye
du32ye:
  %du32jn = add i32 %du32j, 1
  %du32yc = icmp slt i32 %du32jn, 4
  br i1 %du32yc, label %du32y, label %dh32_chk
dh32_chk:
  br i1 %dhas_hf2_32, label %dh32y, label %d32_inv
dh32y:
  %dh32j = phi i32 [ 0, %dh32_chk ], [ %dh32jn, %dh32ye ]
  %dh32s32 = shl i32 %dh32j, 5
  %dh32s32_vb = add i32 %dh32s32, 256
  %dh32s8 = shl i32 %dh32j, 3
  br label %dh32x
dh32x:
  %dh32i = phi i32 [ 0, %dh32y ], [ %dh32in, %dh32x ]
  %dhi32_hr0 = add i32 %dh32s32, %dh32i
  %dhi32_hr = add i32 %dhi32_hr0, 8
  %dhi32_vb = add i32 %dh32s32_vb, %dh32i
  %dhi32_br = add i32 %dhi32_vb, 8
  %dhi8 = add i32 %dh32s8, %dh32i
  %ps32_hr = getelementptr inbounds [64 x i32], ptr %q32_hr_d, i32 0, i32 %dhi8
  %ps32_vb = getelementptr inbounds [64 x i32], ptr %q32_vb_d, i32 0, i32 %dhi8
  %ps32_br8 = getelementptr inbounds [64 x i32], ptr %q32_br_d, i32 0, i32 %dhi8
  %vv32_hr = load i32, ptr %ps32_hr, align 4
  %vv32_vb = load i32, ptr %ps32_vb, align 4
  %vv32_br8 = load i32, ptr %ps32_br8, align 4
  %dv32_hr = mul i32 %vv32_hr, %dq32_hf2
  %dv32_vb = mul i32 %vv32_vb, %dq32_hf2
  %dv32_br8 = mul i32 %vv32_br8, %dq32_hf2
  %pd32_hr = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %dhi32_hr
  %pd32_vb = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %dhi32_vb
  %pd32_br8 = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %dhi32_br
  store i32 %dv32_hr, ptr %pd32_hr, align 4
  store i32 %dv32_vb, ptr %pd32_vb, align 4
  store i32 %dv32_br8, ptr %pd32_br8, align 4
  %dhi32_hr2 = add i32 %dhi32_hr, 8
  %dhi32_vb2 = add i32 %dhi32_vb, 256
  %ps32_hr2 = getelementptr inbounds [64 x i32], ptr %q32_hr2_d, i32 0, i32 %dhi8
  %ps32_vb2 = getelementptr inbounds [64 x i32], ptr %q32_vb2_d, i32 0, i32 %dhi8
  %vv32_hr2 = load i32, ptr %ps32_hr2, align 4
  %vv32_vb2 = load i32, ptr %ps32_vb2, align 4
  %dv32_hr2 = mul i32 %vv32_hr2, %dq32_hf3
  %dv32_vb2 = mul i32 %vv32_vb2, %dq32_hf3
  %pd32_hr2 = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %dhi32_hr2
  %pd32_vb2 = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %dhi32_vb2
  store i32 %dv32_hr2, ptr %pd32_hr2, align 4
  store i32 %dv32_vb2, ptr %pd32_vb2, align 4
  %dhi32_mr2 = add i32 %dhi32_br, 8
  %dhi32_mb2 = add i32 %dhi32_vb2, 8
  %ps32_mr2 = getelementptr inbounds [64 x i32], ptr %q32_mr2_d, i32 0, i32 %dhi8
  %ps32_mb2 = getelementptr inbounds [64 x i32], ptr %q32_mb2_d, i32 0, i32 %dhi8
  %vv32_mr2 = load i32, ptr %ps32_mr2, align 4
  %vv32_mb2 = load i32, ptr %ps32_mb2, align 4
  %dv32_mr2 = mul i32 %vv32_mr2, %dq32_hf3
  %dv32_mb2 = mul i32 %vv32_mb2, %dq32_hf3
  %pd32_mr2 = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %dhi32_mr2
  %pd32_mb2 = getelementptr inbounds [1024 x i32], ptr %dq32_d, i32 0, i32 %dhi32_mb2
  store i32 %dv32_mr2, ptr %pd32_mr2, align 4
  store i32 %dv32_mb2, ptr %pd32_mb2, align 4
  %dh32in = add i32 %dh32i, 1
  %dh32xc = icmp slt i32 %dh32in, 8
  br i1 %dh32xc, label %dh32x, label %dh32ye
dh32ye:
  %dh32jn = add i32 %dh32j, 1
  %dh32yc = icmp slt i32 %dh32jn, 8
  br i1 %dh32yc, label %dh32y, label %d32_inv
d32_inv:
  %d32_k1 = select i1 %dhas_hf3_f, i32 24, i32 16
  %d32_kl = select i1 %dhas_hf2_32, i32 %d32_k1, i32 8
  call void @av2_itx32x32_24(ptr %dq32_d, ptr %ir32_d, i32 %dtx32, i32 %d32_kl)
  br label %d32y
d32y:
  %d32j = phi i32 [ 0, %d32_inv ], [ %d32jn, %d32ye ]
  %d32yy = add i32 %y, %d32j
  %d32row = mul i32 %d32yy, %w
  %d32base = add i32 %d32row, %x
  %d32b = shl i32 %d32j, 5
  br label %d32x
d32x:
  %d32i = phi i32 [ 0, %d32y ], [ %d32in, %d32x ]
  %d32bi = add i32 %d32b, %d32i
  %d32pi = getelementptr inbounds [1024 x i32], ptr %ir32_d, i32 0, i32 %d32bi
  %d32vr = load i32, ptr %d32pi, align 4
  %d32idx = add i32 %d32base, %d32i
  %d32po = getelementptr inbounds i8, ptr %rec, i32 %d32idx
  %d32old8 = load i8, ptr %d32po, align 1
  %d32old = zext i8 %d32old8 to i32
  %d32sv0 = add i32 %d32old, %d32vr
  %d32sv = call i32 @qt_clamp255(i32 %d32sv0)
  %d32sb = trunc i32 %d32sv to i8
  store i8 %d32sb, ptr %d32po, align 1
  %d32in = add i32 %d32i, 1
  %d32xc = icmp slt i32 %d32in, 32
  br i1 %d32xc, label %d32x, label %d32ye
d32ye:
  %d32jn = add i32 %d32j, 1
  %d32yc = icmp slt i32 %d32jn, 32
  br i1 %d32yc, label %d32y, label %d32_done
d32_done:
  ret void

dec16:
  %q16_8_d  = alloca [64 x i32], align 16
  %q16_hr_d = alloca [64 x i32], align 16
  %q16_vb_d = alloca [64 x i32], align 16
  %q16      = alloca [256 x i32], align 16
  %dq16     = alloca [256 x i32], align 16
  %ir16     = alloca [256 x i32], align 16
  %p_tx16_d = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 35, i32 0
  %dtx16 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_tx16_d, i32 8)
  %p_txb8_d16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 22
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q16_8_d, ptr %p_txb8_d16, i32 0)
  %p_dhf2_16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 8, i32 1, i32 0
  %dhf2_16 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dhf2_16, i32 1)
  %dhas_hf2_16 = icmp ne i32 %dhf2_16, 0
  br i1 %dhas_hf2_16, label %dec16_hf2, label %dec16_z2
dec16_hf2:
  %p_txbhf_d16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 23
  %p_txbvb_d16 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 24
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q16_hr_d, ptr %p_txbhf_d16, i32 0)
  call void @av2_txb_msac_decode_8x8_col(ptr %dec, ptr %q16_vb_d, ptr %p_txbvb_d16, i32 0)
  br label %dec16_unpack
dec16_z2:
  call void @llvm.memset.p0.i64(ptr align 16 %q16_hr_d, i8 0, i64 256, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %q16_vb_d, i8 0, i64 256, i1 false)
  br label %dec16_unpack
dec16_unpack:
  call void @llvm.memset.p0.i64(ptr align 16 %q16, i8 0, i64 1024, i1 false)
  br label %du16y
du16y:
  %du16j = phi i32 [ 0, %dec16_unpack ], [ %du16jn, %du16ye ]
  %du16s16 = shl i32 %du16j, 4
  %du16s8  = shl i32 %du16j, 3
  br label %du16x
du16x:
  %du16i = phi i32 [ 0, %du16y ], [ %du16in, %du16x ]
  %di16 = add i32 %du16s16, %du16i
  %di16_8 = add i32 %du16s8, %du16i
  %ps16_8 = getelementptr inbounds [64 x i32], ptr %q16_8_d, i32 0, i32 %di16_8
  %pd16_8 = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %di16
  %vv16_8 = load i32, ptr %ps16_8, align 4
  store i32 %vv16_8, ptr %pd16_8, align 4
  %du16in = add i32 %du16i, 1
  %du16xc = icmp slt i32 %du16in, 8
  br i1 %du16xc, label %du16x, label %du16ye
du16ye:
  %du16jn = add i32 %du16j, 1
  %du16yc = icmp slt i32 %du16jn, 8
  br i1 %du16yc, label %du16y, label %du16_hf2_y
du16_hf2_y:
  %dh16j = phi i32 [ 0, %du16ye ], [ %dh16jn, %du16_hf2_ye ]
  %dh16s16 = shl i32 %dh16j, 4
  %dh16s16_vb = add i32 %dh16s16, 128
  %dh16s8  = shl i32 %dh16j, 3
  br label %du16_hf2_x
du16_hf2_x:
  %dh16i = phi i32 [ 0, %du16_hf2_y ], [ %dh16in, %du16_hf2_x ]
  %di16_hr = add i32 %dh16s16, %dh16i
  %di16_hr8 = add i32 %di16_hr, 8
  %di16_vb = add i32 %dh16s16_vb, %dh16i
  %di16_8h = add i32 %dh16s8, %dh16i
  %ps16_hrd = getelementptr inbounds [64 x i32], ptr %q16_hr_d, i32 0, i32 %di16_8h
  %ps16_vbd = getelementptr inbounds [64 x i32], ptr %q16_vb_d, i32 0, i32 %di16_8h
  %pd16_hrd = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %di16_hr8
  %pd16_vbd = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %di16_vb
  %dv16_hr = load i32, ptr %ps16_hrd, align 4
  %dv16_vb = load i32, ptr %ps16_vbd, align 4
  store i32 %dv16_hr, ptr %pd16_hrd, align 4
  store i32 %dv16_vb, ptr %pd16_vbd, align 4
  %dh16in = add i32 %dh16i, 1
  %dh16xc = icmp slt i32 %dh16in, 8
  br i1 %dh16xc, label %du16_hf2_x, label %du16_hf2_ye
du16_hf2_ye:
  %dh16jn = add i32 %dh16j, 1
  %dh16yc = icmp slt i32 %dh16jn, 8
  br i1 %dh16yc, label %du16_hf2_y, label %d16_inv
d16_inv:
  %dq16_ac = shl i32 %qstep, 3
  %dq16_half = lshr i32 %dq16_ac, 2
  %dq16_hf2 = add i32 %dq16_ac, %dq16_half
  %ddc16_0 = shl i32 %qstep, 2
  %ddc16_lt = icmp slt i32 %ddc16_0, 16
  %ddc16 = select i1 %ddc16_lt, i32 16, i32 %ddc16_0
  call void @av2_dequantize16x16(ptr %q16, ptr %dq16, i32 %ddc16, i32 %dq16_ac)
  br label %dq16_hf_y
dq16_hf_y:
  %dqj = phi i32 [ 0, %d16_inv ], [ %dqjn, %dq16_hf_ye ]
  %dqs16 = shl i32 %dqj, 4
  %dqs16_vb = add i32 %dqs16, 128
  br label %dq16_hf_x
dq16_hf_x:
  %dqi = phi i32 [ 0, %dq16_hf_y ], [ %dqin, %dq16_hf_x ]
  %dq_hr = add i32 %dqs16, %dqi
  %dq_hr8 = add i32 %dq_hr, 8
  %dq_vb = add i32 %dqs16_vb, %dqi
  %pq_dhr = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %dq_hr8
  %pq_dvb = getelementptr inbounds [256 x i32], ptr %q16, i32 0, i32 %dq_vb
  %pd_dhr = getelementptr inbounds [256 x i32], ptr %dq16, i32 0, i32 %dq_hr8
  %pd_dvb = getelementptr inbounds [256 x i32], ptr %dq16, i32 0, i32 %dq_vb
  %q_dhr = load i32, ptr %pq_dhr, align 4
  %q_dvb = load i32, ptr %pq_dvb, align 4
  %d_dhr = mul i32 %q_dhr, %dq16_hf2
  %d_dvb = mul i32 %q_dvb, %dq16_hf2
  store i32 %d_dhr, ptr %pd_dhr, align 4
  store i32 %d_dvb, ptr %pd_dvb, align 4
  %dqin = add i32 %dqi, 1
  %dqxc = icmp slt i32 %dqin, 8
  br i1 %dqxc, label %dq16_hf_x, label %dq16_hf_ye
dq16_hf_ye:
  %dqjn = add i32 %dqj, 1
  %dqyc = icmp slt i32 %dqjn, 8
  br i1 %dqyc, label %dq16_hf_y, label %d16_idct
d16_idct:
  %d16_kl = select i1 %dhas_hf2_16, i32 12, i32 8
  call void @av2_itx16x16(ptr %dq16, ptr %ir16, i32 %dtx16, i32 %d16_kl)
  br label %d16y
d16y:
  %d16j = phi i32 [ 0, %d16_idct ], [ %d16jn, %d16ye ]
  %d16yy = add i32 %y, %d16j
  %d16row = mul i32 %d16yy, %w
  %d16base = add i32 %d16row, %x
  %d16b = shl i32 %d16j, 4
  br label %d16x
d16x:
  %d16i = phi i32 [ 0, %d16y ], [ %d16in, %d16x ]
  %d16bi = add i32 %d16b, %d16i
  %d16pi = getelementptr inbounds [256 x i32], ptr %ir16, i32 0, i32 %d16bi
  %d16vr = load i32, ptr %d16pi, align 4
  %d16idx = add i32 %d16base, %d16i
  %d16po = getelementptr inbounds i8, ptr %rec, i32 %d16idx
  %d16old8 = load i8, ptr %d16po, align 1
  %d16old = zext i8 %d16old8 to i32
  %d16sv0 = add i32 %d16old, %d16vr
  %d16sv = call i32 @qt_clamp255(i32 %d16sv0)
  %d16sb = trunc i32 %d16sv to i8
  store i8 %d16sb, ptr %d16po, align 1
  %d16in = add i32 %d16i, 1
  %d16xc = icmp slt i32 %d16in, 16
  br i1 %d16xc, label %d16x, label %d16ye
d16ye:
  %d16jn = add i32 %d16j, 1
  %d16yc = icmp slt i32 %d16jn, 16
  br i1 %d16yc, label %d16y, label %d16_done
d16_done:
  ret void

dec8:
  %q8  = alloca [64 x i32], align 16
  %dq8 = alloca [64 x i32], align 16
  %ir8 = alloca [64 x i32], align 16
  %p_txb8_d8 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 15
  call void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %q8, ptr %p_txb8_d8, i32 %known_nz)
  %dq8_ac = shl i32 %qstep, 2
  %ddc_qs_0 = shl i32 %qstep, 1
  %ddc_qs_lt = icmp slt i32 %ddc_qs_0, 8
  %ddc_qs = select i1 %ddc_qs_lt, i32 8, i32 %ddc_qs_0
  call void @av2_dequantize8x8(ptr %q8, ptr %dq8, i32 %ddc_qs, i32 %dq8_ac)
  call void @av2_idct8x8(ptr %dq8, ptr %ir8)
  br label %d8y
d8y:
  %d8j = phi i32 [ 0, %dec8 ], [ %d8jn, %d8ye ]
  %d8yy = add i32 %y, %d8j
  %d8row = mul i32 %d8yy, %w
  %d8base = add i32 %d8row, %x
  %d8b8 = shl i32 %d8j, 3
  br label %d8x
d8x:
  %d8i = phi i32 [ 0, %d8y ], [ %d8in, %d8x ]
  %d8bi = add i32 %d8b8, %d8i
  %d8pi = getelementptr inbounds [64 x i32], ptr %ir8, i32 0, i32 %d8bi
  %d8vr = load i32, ptr %d8pi, align 4
  %d8idx = add i32 %d8base, %d8i
  %d8po = getelementptr inbounds i8, ptr %rec, i32 %d8idx
  %d8old8 = load i8, ptr %d8po, align 1
  %d8old = zext i8 %d8old8 to i32
  %d8sv0 = add i32 %d8old, %d8vr
  %d8sv = call i32 @qt_clamp255(i32 %d8sv0)
  %d8sb = trunc i32 %d8sv to i8
  store i8 %d8sb, ptr %d8po, align 1
  %d8in = add i32 %d8i, 1
  %d8xc = icmp slt i32 %d8in, 8
  br i1 %d8xc, label %d8x, label %d8ye
d8ye:
  %d8jn = add i32 %d8j, 1
  %d8yc = icmp slt i32 %d8jn, 8
  br i1 %d8yc, label %d8y, label %d8_done
d8_done:
  ret void

dec4:
  %qcoeff  = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  %p_txb4_d4 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 14
  call void @av2_txb_msac_decode_4x4_ctx(ptr %dec, ptr %qcoeff, ptr %p_txb4_d4, i32 %known_nz)
  %dq4_ac = shl i32 %qstep, 1
  %ddc4_lt = icmp slt i32 %qstep, 4
  %ddc4 = select i1 %ddc4_lt, i32 4, i32 %qstep
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %ddc4, i32 %dq4_ac)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  call void @qt_add_bilinear_4x4(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, ptr %inv_res)
  ret void
}

; ============================================================================
; Matched 6-Tap Sharp AV2 Quarter-Pel Wiener Motion Estimation & Compensation
; Phases 0..3 (0, 1/4, 2/4, 3/4 px) with sum=32 taps preserve HF wave texture!
; ============================================================================
; Exact 7-bit (>>7) AV2 REGULAR 6-tap subpel filter (unclamped for 2D intermediate pass!)
define internal i32 @qt_w6_p(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e, i32 %f, i32 %ph) alwaysinline {
entry:
  %is2 = icmp eq i32 %ph, 2
  br i1 %is2, label %p2, label %chk1
p2:
  ; Exact AV2 0.50-pel: (4a - 22b + 82c + 82d - 22e + 4f + 64) >> 7 (sum=128)
  %cd = add i32 %c, %d
  %cd82 = mul i32 %cd, 82
  %be = add i32 %b, %e
  %be22 = mul i32 %be, 22
  %af = add i32 %a, %f
  %af4 = shl i32 %af, 2
  %t1 = sub i32 %cd82, %be22
  %t2 = add i32 %t1, %af4
  %num = add i32 %t2, 64
  %s = ashr i32 %num, 7
  ret i32 %s
chk1:
  %is1 = icmp eq i32 %ph, 1
  br i1 %is1, label %p1, label %p3
p1:
  ; Exact AV2 0.25-pel: (2a - 14b + 108c + 44d - 14e + 2f + 64) >> 7 (sum=128, moment=32=0.25*128)
  %af1 = add i32 %a, %f
  %af1_2 = shl i32 %af1, 1
  %be1 = add i32 %b, %e
  %be1_14 = mul i32 %be1, 14
  %c108 = mul i32 %c, 108
  %d44 = mul i32 %d, 44
  %u1 = sub i32 %af1_2, %be1_14
  %u2 = add i32 %u1, %c108
  %u3 = add i32 %u2, %d44
  %u4 = add i32 %u3, 64
  %s1 = ashr i32 %u4, 7
  ret i32 %s1
p3:
  ; Exact AV2 0.75-pel: (2a - 14b + 44c + 108d - 14e + 2f + 64) >> 7 (sum=128, moment=96=0.75*128)
  %af3 = add i32 %a, %f
  %af3_2 = shl i32 %af3, 1
  %be3 = add i32 %b, %e
  %be3_14 = mul i32 %be3, 14
  %c44 = mul i32 %c, 44
  %d108 = mul i32 %d, 108
  %v1 = sub i32 %af3_2, %be3_14
  %v2 = add i32 %v1, %c44
  %v3 = add i32 %v2, %d108
  %v4 = add i32 %v3, 64
  %s3 = ashr i32 %v4, 7
  ret i32 %s3
}

declare <16 x i16> @llvm.smax.v16i16(<16 x i16>, <16 x i16>)
declare <16 x i16> @llvm.smin.v16i16(<16 x i16>, <16 x i16>)

; Bit-exact 16-wide SIMD version of @qt_w6_p using /2 taps (>>6) — zero i16 overflow even in 2D vertical pass!
define internal <16 x i16> @qt_w6_v16(<16 x i16> %a, <16 x i16> %b, <16 x i16> %c, <16 x i16> %d, <16 x i16> %e, <16 x i16> %f, i32 %ph) alwaysinline {
entry:
  %is2 = icmp eq i32 %ph, 2
  br i1 %is2, label %p2, label %chk1
p2:
  ; (2a - 11b + 41c + 41d - 11e + 2f + 32) >> 6 == (4a - 22b + 82c + 82d - 22e + 4f + 64) >> 7
  %cd = add <16 x i16> %c, %d
  %cd41 = mul <16 x i16> %cd, splat (i16 41)
  %be = add <16 x i16> %b, %e
  %be11 = mul <16 x i16> %be, splat (i16 11)
  %af = add <16 x i16> %a, %f
  %af2 = shl <16 x i16> %af, splat (i16 1)
  %t1 = sub <16 x i16> %cd41, %be11
  %t2 = add <16 x i16> %t1, %af2
  %num = add <16 x i16> %t2, splat (i16 32)
  %s = ashr <16 x i16> %num, splat (i16 6)
  ret <16 x i16> %s
chk1:
  %is1 = icmp eq i32 %ph, 1
  br i1 %is1, label %p1, label %p3
p1:
  ; (a - 7b + 54c + 22d - 7e + f + 32) >> 6 == (2a - 14b + 108c + 44d - 14e + 2f + 64) >> 7
  %af1 = add <16 x i16> %a, %f
  %be1 = add <16 x i16> %b, %e
  %be1_7 = mul <16 x i16> %be1, splat (i16 7)
  %c54 = mul <16 x i16> %c, splat (i16 54)
  %d22 = mul <16 x i16> %d, splat (i16 22)
  %u1 = sub <16 x i16> %af1, %be1_7
  %u2 = add <16 x i16> %u1, %c54
  %u3 = add <16 x i16> %u2, %d22
  %u4 = add <16 x i16> %u3, splat (i16 32)
  %s1 = ashr <16 x i16> %u4, splat (i16 6)
  ret <16 x i16> %s1
p3:
  ; (a - 7b + 22c + 54d - 7e + f + 32) >> 6 == (2a - 14b + 44c + 108d - 14e + 2f + 64) >> 7
  %af3 = add <16 x i16> %a, %f
  %be3 = add <16 x i16> %b, %e
  %be3_7 = mul <16 x i16> %be3, splat (i16 7)
  %c22 = mul <16 x i16> %c, splat (i16 22)
  %d54 = mul <16 x i16> %d, splat (i16 54)
  %v1 = sub <16 x i16> %af3, %be3_7
  %v2 = add <16 x i16> %v1, %c22
  %v3 = add <16 x i16> %v2, %d54
  %v4 = add <16 x i16> %v3, splat (i16 32)
  %s3 = ashr <16 x i16> %v4, splat (i16 6)
  ret <16 x i16> %s3
}

define internal <16 x i8> @qt_clamp255_v16(<16 x i16> %v) alwaysinline {
entry:
  %v0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %v, <16 x i16> zeroinitializer)
  %v1 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %v0, <16 x i16> splat (i16 255))
  %v8 = trunc <16 x i16> %v1 to <16 x i8>
  ret <16 x i8> %v8
}

define internal i32 @qt_ld_px(ptr %buf, i32 %w, i32 %wm1, i32 %hm1, i32 %x, i32 %y) alwaysinline {
entry:
  %cx = call i32 @qt_clamp(i32 %x, i32 0, i32 %wm1)
  %cy = call i32 @qt_clamp(i32 %y, i32 0, i32 %hm1)
  %row = mul i32 %cy, %w
  %idx = add i32 %row, %cx
  %p = getelementptr inbounds i8, ptr %buf, i32 %idx
  %b = load i8, ptr %p, align 1
  %v = zext i8 %b to i32
  ret i32 %v
}

define internal i32 @qt_h6_row(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %y, i32 %fx) alwaysinline {
entry:
  %xm2 = sub i32 %rx0, 2
  %xm1 = sub i32 %rx0, 1
  %xp1 = add i32 %rx0, 1
  %xp2 = add i32 %rx0, 2
  %xp3 = add i32 %rx0, 3
  %a = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %xm2, i32 %y)
  %b = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %xm1, i32 %y)
  %c = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %y)
  %d = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %xp1, i32 %y)
  %e = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %xp2, i32 %y)
  %f = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %xp3, i32 %y)
  %r = call i32 @qt_w6_p(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e, i32 %f, i32 %fx)
  ret i32 %r
}

define internal i32 @qt_sample_hp(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0, i32 %fx, i32 %fy) alwaysinline {
entry:
  %is_hx = icmp ne i32 %fx, 0
  %is_hy = icmp ne i32 %fy, 0
  %both = and i1 %is_hx, %is_hy
  br i1 %both, label %xy, label %d1
d1:
  br i1 %is_hx, label %hx, label %hy
hx:
  %vx0 = call i32 @qt_h6_row(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0, i32 %fx)
  %vx = call i32 @qt_clamp255(i32 %vx0)
  ret i32 %vx
hy:
  %ym2 = sub i32 %ry0, 2
  %ym1 = sub i32 %ry0, 1
  %yp1 = add i32 %ry0, 1
  %yp2 = add i32 %ry0, 2
  %yp3 = add i32 %ry0, 3
  %ya = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ym2)
  %yb = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ym1)
  %yc = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0)
  %yd = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %yp1)
  %ye = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %yp2)
  %yf = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %yp3)
  %vy0 = call i32 @qt_w6_p(i32 %ya, i32 %yb, i32 %yc, i32 %yd, i32 %ye, i32 %yf, i32 %fy)
  %vy = call i32 @qt_clamp255(i32 %vy0)
  ret i32 %vy
xy:
  %yym2 = sub i32 %ry0, 2
  %yym1 = sub i32 %ry0, 1
  %yyp1 = add i32 %ry0, 1
  %yyp2 = add i32 %ry0, 2
  %yyp3 = add i32 %ry0, 3
  %h0 = call i32 @qt_h6_row(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %yym2, i32 %fx)
  %h1 = call i32 @qt_h6_row(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %yym1, i32 %fx)
  %h2 = call i32 @qt_h6_row(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0,  i32 %fx)
  %h3 = call i32 @qt_h6_row(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %yyp1, i32 %fx)
  %h4 = call i32 @qt_h6_row(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %yyp2, i32 %fx)
  %h5 = call i32 @qt_h6_row(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %yyp3, i32 %fx)
  %vxy0 = call i32 @qt_w6_p(i32 %h0, i32 %h1, i32 %h2, i32 %h3, i32 %h4, i32 %h5, i32 %fy)
  %vxy = call i32 @qt_clamp255(i32 %vxy0)
  ret i32 %vxy
}

; Branchless hoisted-weight 16-wide 6-tap filter (100% bit-exact with @qt_w6_v16, zero branches in inner loop)
define internal <16 x i16> @qt_w6_splat_af(i32 %ph) alwaysinline {
  %is2 = icmp eq i32 %ph, 2
  %w = select i1 %is2, i16 2, i16 1
  %v0 = insertelement <16 x i16> poison, i16 %w, i32 0
  %vs = shufflevector <16 x i16> %v0, <16 x i16> poison, <16 x i32> zeroinitializer
  ret <16 x i16> %vs
}
define internal <16 x i16> @qt_w6_splat_be(i32 %ph) alwaysinline {
  %is2 = icmp eq i32 %ph, 2
  %w = select i1 %is2, i16 -11, i16 -7
  %v0 = insertelement <16 x i16> poison, i16 %w, i32 0
  %vs = shufflevector <16 x i16> %v0, <16 x i16> poison, <16 x i32> zeroinitializer
  ret <16 x i16> %vs
}
define internal <16 x i16> @qt_w6_splat_c(i32 %ph) alwaysinline {
  %is2 = icmp eq i32 %ph, 2
  %is1 = icmp eq i32 %ph, 1
  %w13 = select i1 %is1, i16 54, i16 22
  %w = select i1 %is2, i16 41, i16 %w13
  %v0 = insertelement <16 x i16> poison, i16 %w, i32 0
  %vs = shufflevector <16 x i16> %v0, <16 x i16> poison, <16 x i32> zeroinitializer
  ret <16 x i16> %vs
}
define internal <16 x i16> @qt_w6_splat_d(i32 %ph) alwaysinline {
  %is2 = icmp eq i32 %ph, 2
  %is1 = icmp eq i32 %ph, 1
  %w13 = select i1 %is1, i16 22, i16 54
  %w = select i1 %is2, i16 41, i16 %w13
  %v0 = insertelement <16 x i16> poison, i16 %w, i32 0
  %vs = shufflevector <16 x i16> %v0, <16 x i16> poison, <16 x i32> zeroinitializer
  ret <16 x i16> %vs
}
define internal <16 x i16> @qt_w6_v16_w(
    <16 x i16> %a, <16 x i16> %b, <16 x i16> %c, <16 x i16> %d, <16 x i16> %e, <16 x i16> %f,
    <16 x i16> %w_af, <16 x i16> %w_be, <16 x i16> %w_c, <16 x i16> %w_d) alwaysinline {
  %af = add <16 x i16> %a, %f
  %be = add <16 x i16> %b, %e
  %t0 = mul <16 x i16> %af, %w_af
  %t1 = mul <16 x i16> %be, %w_be
  %t2 = mul <16 x i16> %c, %w_c
  %t3 = mul <16 x i16> %d, %w_d
  %s0 = add <16 x i16> %t0, %t1
  %s1 = add <16 x i16> %t2, %t3
  %s2 = add <16 x i16> %s0, %s1
  %s3 = add <16 x i16> %s2, splat (i16 32)
  %r = ashr <16 x i16> %s3, splat (i16 6)
  ret <16 x i16> %r
}

; Reusable 16-wide horizontal 6-tap strip into %tmp[0..nrows*bw-1] (i16)
define internal void @qt_mc_h6_strip(
    ptr noalias readonly %prev, ptr noalias writeonly %tmp,
    i32 %w, i32 %x_s0, i32 %y_start, i32 %bw, i32 %nrows, i32 %fx) {
entry:
  %w_af = call <16 x i16> @qt_w6_splat_af(i32 %fx)
  %w_be = call <16 x i16> @qt_w6_splat_be(i32 %fx)
  %w_c  = call <16 x i16> @qt_w6_splat_c(i32 %fx)
  %w_d  = call <16 x i16> @qt_w6_splat_d(i32 %fx)
  br label %hy
hy:
  %j = phi i32 [ 0, %entry ], [ %jn, %hye ]
  %ry = add i32 %y_start, %j
  %rrow = mul i32 %ry, %w
  %sbase = add i32 %rrow, %x_s0
  %tbase = mul i32 %j, %bw
  br label %hx
hx:
  %i = phi i32 [ 0, %hy ], [ %in, %hx ]
  %si = add i32 %sbase, %i
  %m2 = sub i32 %si, 2
  %m1 = sub i32 %si, 1
  %p1 = add i32 %si, 1
  %p2 = add i32 %si, 2
  %p3 = add i32 %si, 3
  %q0 = getelementptr inbounds i8, ptr %prev, i32 %m2
  %q1 = getelementptr inbounds i8, ptr %prev, i32 %m1
  %q2 = getelementptr inbounds i8, ptr %prev, i32 %si
  %q3 = getelementptr inbounds i8, ptr %prev, i32 %p1
  %q4 = getelementptr inbounds i8, ptr %prev, i32 %p2
  %q5 = getelementptr inbounds i8, ptr %prev, i32 %p3
  %b0 = load <16 x i8>, ptr %q0, align 1
  %b1 = load <16 x i8>, ptr %q1, align 1
  %b2 = load <16 x i8>, ptr %q2, align 1
  %b3 = load <16 x i8>, ptr %q3, align 1
  %b4 = load <16 x i8>, ptr %q4, align 1
  %b5 = load <16 x i8>, ptr %q5, align 1
  %v0 = zext <16 x i8> %b0 to <16 x i16>
  %v1 = zext <16 x i8> %b1 to <16 x i16>
  %v2 = zext <16 x i8> %b2 to <16 x i16>
  %v3 = zext <16 x i8> %b3 to <16 x i16>
  %v4 = zext <16 x i8> %b4 to <16 x i16>
  %v5 = zext <16 x i8> %b5 to <16 x i16>
  %ho = call <16 x i16> @qt_w6_v16_w(<16 x i16> %v0, <16 x i16> %v1, <16 x i16> %v2, <16 x i16> %v3, <16 x i16> %v4, <16 x i16> %v5, <16 x i16> %w_af, <16 x i16> %w_be, <16 x i16> %w_c, <16 x i16> %w_d)
  %ti = add i32 %tbase, %i
  %tp = getelementptr inbounds i16, ptr %tmp, i32 %ti
  store <16 x i16> %ho, ptr %tp, align 2
  %in = add i32 %i, 16
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %hx, label %hye
hye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %nrows
  br i1 %yc, label %hy, label %done
done:
  ret void
}

; Fused vertical 6-tap (or fy==0 clamp) from %tmp + unsigned <16 x i16> SAD (returns raw 1x1 sum)
define internal i32 @qt_mc_v6_sad_from_tmp(
    ptr noalias readonly %src, ptr noalias readonly %tmp,
    i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %y_off, i32 %fy) {
entry:
  %is_v = icmp ne i32 %fy, 0
  br i1 %is_v, label %v_init, label %c_yl

c_yl:
  %cj = phi i32 [ 0, %entry ], [ %cjn, %c_ye ]
  %c_acc_y = phi <16 x i16> [ zeroinitializer, %entry ], [ %c_acc_x, %c_ye ]
  %csy = add i32 %y, %cj
  %csrow = mul i32 %csy, %w
  %csb = add i32 %csrow, %x
  %ctr0 = add i32 %y_off, %cj
  %ctr2 = add i32 %ctr0, 2
  %ctb = mul i32 %ctr2, %bw
  br label %c_xl
c_xl:
  %ci = phi i32 [ 0, %c_yl ], [ %cin, %c_xl ]
  %c_acc = phi <16 x i16> [ %c_acc_y, %c_yl ], [ %c_acc_x, %c_xl ]
  %csi = add i32 %csb, %ci
  %cti = add i32 %ctb, %ci
  %cps = getelementptr inbounds i8, ptr %src, i32 %csi
  %cpt = getelementptr inbounds i16, ptr %tmp, i32 %cti
  %cs8 = load <16 x i8>, ptr %cps, align 1
  %ct16 = load <16 x i16>, ptr %cpt, align 2
  %cp0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %ct16, <16 x i16> zeroinitializer)
  %cp16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %cp0, <16 x i16> splat (i16 255))
  %cs16 = zext <16 x i8> %cs8 to <16 x i16>
  %cd16 = sub <16 x i16> %cs16, %cp16
  %ca16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %cd16, i1 false)
  %c_acc_x = add <16 x i16> %c_acc, %ca16
  %cin = add i32 %ci, 16
  %cxc = icmp slt i32 %cin, %bw
  br i1 %cxc, label %c_xl, label %c_ye
c_ye:
  %cjn = add i32 %cj, 1
  %cyc = icmp slt i32 %cjn, %bh
  br i1 %cyc, label %c_yl, label %c_done
c_done:
  %c_acc32 = zext <16 x i16> %c_acc_x to <16 x i32>
  %csum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %c_acc32)
  ret i32 %csum

v_init:
  %w_af = call <16 x i16> @qt_w6_splat_af(i32 %fy)
  %w_be = call <16 x i16> @qt_w6_splat_be(i32 %fy)
  %w_c  = call <16 x i16> @qt_w6_splat_c(i32 %fy)
  %w_d  = call <16 x i16> @qt_w6_splat_d(i32 %fy)
  br label %v_yl
v_yl:
  %vj = phi i32 [ 0, %v_init ], [ %vjn, %v_ye ]
  %v_acc_y = phi <16 x i16> [ zeroinitializer, %v_init ], [ %v_acc_x, %v_ye ]
  %vsy = add i32 %y, %vj
  %vsrow = mul i32 %vsy, %w
  %vsb = add i32 %vsrow, %x
  %vtr = add i32 %y_off, %vj
  %tb0 = mul i32 %vtr, %bw
  %tb1 = add i32 %tb0, %bw
  %tb2 = add i32 %tb1, %bw
  %tb3 = add i32 %tb2, %bw
  %tb4 = add i32 %tb3, %bw
  %tb5 = add i32 %tb4, %bw
  br label %v_xl
v_xl:
  %vi = phi i32 [ 0, %v_yl ], [ %vin, %v_xl ]
  %v_acc = phi <16 x i16> [ %v_acc_y, %v_yl ], [ %v_acc_x, %v_xl ]
  %ti0 = add i32 %tb0, %vi
  %ti1 = add i32 %tb1, %vi
  %ti2 = add i32 %tb2, %vi
  %ti3 = add i32 %tb3, %vi
  %ti4 = add i32 %tb4, %vi
  %ti5 = add i32 %tb5, %vi
  %tp0 = getelementptr inbounds i16, ptr %tmp, i32 %ti0
  %tp1 = getelementptr inbounds i16, ptr %tmp, i32 %ti1
  %tp2 = getelementptr inbounds i16, ptr %tmp, i32 %ti2
  %tp3 = getelementptr inbounds i16, ptr %tmp, i32 %ti3
  %tp4 = getelementptr inbounds i16, ptr %tmp, i32 %ti4
  %tp5 = getelementptr inbounds i16, ptr %tmp, i32 %ti5
  %tv0 = load <16 x i16>, ptr %tp0, align 2
  %tv1 = load <16 x i16>, ptr %tp1, align 2
  %tv2 = load <16 x i16>, ptr %tp2, align 2
  %tv3 = load <16 x i16>, ptr %tp3, align 2
  %tv4 = load <16 x i16>, ptr %tp4, align 2
  %tv5 = load <16 x i16>, ptr %tp5, align 2
  %vo16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %tv0, <16 x i16> %tv1, <16 x i16> %tv2, <16 x i16> %tv3, <16 x i16> %tv4, <16 x i16> %tv5, <16 x i16> %w_af, <16 x i16> %w_be, <16 x i16> %w_c, <16 x i16> %w_d)
  %vp0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vo16, <16 x i16> zeroinitializer)
  %vp16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %vp0, <16 x i16> splat (i16 255))
  %vsi = add i32 %vsb, %vi
  %vps = getelementptr inbounds i8, ptr %src, i32 %vsi
  %vs8 = load <16 x i8>, ptr %vps, align 1
  %vs16 = zext <16 x i8> %vs8 to <16 x i16>
  %vd16 = sub <16 x i16> %vs16, %vp16
  %va16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd16, i1 false)
  %v_acc_x = add <16 x i16> %v_acc, %va16
  %vin = add i32 %vi, 16
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %v_xl, label %v_ye
v_ye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %v_yl, label %v_done
v_done:
  %v_acc32 = zext <16 x i16> %v_acc_x to <16 x i32>
  %vsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %v_acc32)
  ret i32 %vsum
}

; Fused vertical 6-tap (or fy==0 clamp) from %tmp + u16-square SSE (returns exact 1x1 SSE)
define internal i32 @qt_mc_v6_sse_from_tmp(
    ptr noalias readonly %src, ptr noalias readonly %tmp,
    i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %y_off, i32 %fy) {
entry:
  %is_v = icmp ne i32 %fy, 0
  br i1 %is_v, label %v_init, label %c_yl

c_yl:
  %cj = phi i32 [ 0, %entry ], [ %cjn, %c_ye ]
  %c_acc_y = phi <16 x i32> [ zeroinitializer, %entry ], [ %c_acc_x, %c_ye ]
  %csy = add i32 %y, %cj
  %csrow = mul i32 %csy, %w
  %csb = add i32 %csrow, %x
  %ctr0 = add i32 %y_off, %cj
  %ctr2 = add i32 %ctr0, 2
  %ctb = mul i32 %ctr2, %bw
  br label %c_xl
c_xl:
  %ci = phi i32 [ 0, %c_yl ], [ %cin, %c_xl ]
  %c_acc = phi <16 x i32> [ %c_acc_y, %c_yl ], [ %c_acc_x, %c_xl ]
  %csi = add i32 %csb, %ci
  %cti = add i32 %ctb, %ci
  %cps = getelementptr inbounds i8, ptr %src, i32 %csi
  %cpt = getelementptr inbounds i16, ptr %tmp, i32 %cti
  %cs8 = load <16 x i8>, ptr %cps, align 1
  %ct16 = load <16 x i16>, ptr %cpt, align 2
  %cp0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %ct16, <16 x i16> zeroinitializer)
  %cp16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %cp0, <16 x i16> splat (i16 255))
  %cs16 = zext <16 x i8> %cs8 to <16 x i16>
  %cd16 = sub <16 x i16> %cs16, %cp16
  %ca16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %cd16, i1 false)
  %csq16 = mul <16 x i16> %ca16, %ca16
  %csq32 = zext <16 x i16> %csq16 to <16 x i32>
  %c_acc_x = add <16 x i32> %c_acc, %csq32
  %cin = add i32 %ci, 16
  %cxc = icmp slt i32 %cin, %bw
  br i1 %cxc, label %c_xl, label %c_ye
c_ye:
  %cjn = add i32 %cj, 1
  %cyc = icmp slt i32 %cjn, %bh
  br i1 %cyc, label %c_yl, label %c_done
c_done:
  %csum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %c_acc_x)
  ret i32 %csum

v_init:
  %w_af = call <16 x i16> @qt_w6_splat_af(i32 %fy)
  %w_be = call <16 x i16> @qt_w6_splat_be(i32 %fy)
  %w_c  = call <16 x i16> @qt_w6_splat_c(i32 %fy)
  %w_d  = call <16 x i16> @qt_w6_splat_d(i32 %fy)
  br label %v_yl
v_yl:
  %vj = phi i32 [ 0, %v_init ], [ %vjn, %v_ye ]
  %v_acc_y = phi <16 x i32> [ zeroinitializer, %v_init ], [ %v_acc_x, %v_ye ]
  %vsy = add i32 %y, %vj
  %vsrow = mul i32 %vsy, %w
  %vsb = add i32 %vsrow, %x
  %vtr = add i32 %y_off, %vj
  %tb0 = mul i32 %vtr, %bw
  %tb1 = add i32 %tb0, %bw
  %tb2 = add i32 %tb1, %bw
  %tb3 = add i32 %tb2, %bw
  %tb4 = add i32 %tb3, %bw
  %tb5 = add i32 %tb4, %bw
  br label %v_xl
v_xl:
  %vi = phi i32 [ 0, %v_yl ], [ %vin, %v_xl ]
  %v_acc = phi <16 x i32> [ %v_acc_y, %v_yl ], [ %v_acc_x, %v_xl ]
  %ti0 = add i32 %tb0, %vi
  %ti1 = add i32 %tb1, %vi
  %ti2 = add i32 %tb2, %vi
  %ti3 = add i32 %tb3, %vi
  %ti4 = add i32 %tb4, %vi
  %ti5 = add i32 %tb5, %vi
  %tp0 = getelementptr inbounds i16, ptr %tmp, i32 %ti0
  %tp1 = getelementptr inbounds i16, ptr %tmp, i32 %ti1
  %tp2 = getelementptr inbounds i16, ptr %tmp, i32 %ti2
  %tp3 = getelementptr inbounds i16, ptr %tmp, i32 %ti3
  %tp4 = getelementptr inbounds i16, ptr %tmp, i32 %ti4
  %tp5 = getelementptr inbounds i16, ptr %tmp, i32 %ti5
  %tv0 = load <16 x i16>, ptr %tp0, align 2
  %tv1 = load <16 x i16>, ptr %tp1, align 2
  %tv2 = load <16 x i16>, ptr %tp2, align 2
  %tv3 = load <16 x i16>, ptr %tp3, align 2
  %tv4 = load <16 x i16>, ptr %tp4, align 2
  %tv5 = load <16 x i16>, ptr %tp5, align 2
  %vo16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %tv0, <16 x i16> %tv1, <16 x i16> %tv2, <16 x i16> %tv3, <16 x i16> %tv4, <16 x i16> %tv5, <16 x i16> %w_af, <16 x i16> %w_be, <16 x i16> %w_c, <16 x i16> %w_d)
  %vp0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vo16, <16 x i16> zeroinitializer)
  %vp16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %vp0, <16 x i16> splat (i16 255))
  %vsi = add i32 %vsb, %vi
  %vps = getelementptr inbounds i8, ptr %src, i32 %vsi
  %vs8 = load <16 x i8>, ptr %vps, align 1
  %vs16 = zext <16 x i8> %vs8 to <16 x i16>
  %vd16 = sub <16 x i16> %vs16, %vp16
  %va16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd16, i1 false)
  %vsq16 = mul <16 x i16> %va16, %va16
  %vsq32 = zext <16 x i16> %vsq16 to <16 x i32>
  %v_acc_x = add <16 x i32> %v_acc, %vsq32
  %vin = add i32 %vi, 16
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %v_xl, label %v_ye
v_ye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %v_yl, label %v_done
v_done:
  %vsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %v_acc_x)
  ret i32 %vsum
}

; Zero-copy fused NEON <16 x i16> SAD (bit-exact with original @qt_mc_sad, zero pbuf)
define internal i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy) {
entry:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %rh, 1
  %ix = ashr i32 %mvx, 2
  %iy = ashr i32 %mvy, 2
  %fx = and i32 %mvx, 3
  %fy = and i32 %mvy, 3
  %is_hx = icmp ne i32 %fx, 0
  %is_hy = icmp ne i32 %fy, 0
  %any_h = or i1 %is_hx, %is_hy
  %big = icmp sge i32 %bw, 16
  %bw_le64 = icmp sle i32 %bw, 64
  %bh_le64 = icmp sle i32 %bh, 64
  %bw_a16 = and i32 %bw, 15
  %is_m16 = icmp eq i32 %bw_a16, 0
  %sz0 = and i1 %big, %bw_le64
  %sz1 = and i1 %sz0, %bh_le64
  %sz_ok = and i1 %sz1, %is_m16
  %no_h = xor i1 %any_h, true
  %rx_min = add i32 %x, %ix
  %rx_end = add i32 %rx_min, %bw
  %x_ge0 = icmp sge i32 %rx_min, 0
  %x_lew = icmp sle i32 %rx_end, %w
  %ok_s1 = and i1 %sz_ok, %no_h
  %ok_s2 = and i1 %x_ge0, %x_lew
  %use_simd = and i1 %ok_s1, %ok_s2
  br i1 %use_simd, label %syl, label %chk_sub_simd

chk_sub_simd:
  br i1 %sz_ok, label %chk_sub_b, label %sc_init
chk_sub_b:
  %y_s0 = add i32 %y, %y0
  %y_s1 = add i32 %y_s0, %iy
  %y_e0 = add i32 %y_s1, %bh
  %x_lo_req = select i1 %is_hx, i32 2, i32 0
  %x_hi_pad = select i1 %is_hx, i32 3, i32 0
  %y_lo_req = select i1 %is_hy, i32 2, i32 0
  %y_hi_pad = select i1 %is_hy, i32 3, i32 0
  %x_e_pad = add i32 %rx_end, %x_hi_pad
  %y_e_pad = add i32 %y_e0, %y_hi_pad
  %x_lo_ok = icmp sge i32 %rx_min, %x_lo_req
  %x_hi_ok = icmp sle i32 %x_e_pad, %w
  %y_lo_ok = icmp sge i32 %y_s1, %y_lo_req
  %y_hi_ok = icmp sle i32 %y_e_pad, %rh
  %x_ok = and i1 %x_lo_ok, %x_hi_ok
  %y_ok = and i1 %y_lo_ok, %y_hi_ok
  %in_ok = and i1 %x_ok, %y_ok
  br i1 %in_ok, label %sub_disp, label %sc_init

sub_disp:
  %both_h = and i1 %is_hx, %is_hy
  br i1 %both_h, label %f2d, label %sub_d1
sub_d1:
  br i1 %is_hx, label %f1h_init, label %f1v_init

; Fused 1D-H + <16 x i16> SAD (zero pbuf, zero tmp)
f1h_init:
  %h_waf = call <16 x i16> @qt_w6_splat_af(i32 %fx)
  %h_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fx)
  %h_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fx)
  %h_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fx)
  br label %f1h_y
f1h_y:
  %hj = phi i32 [ 0, %f1h_init ], [ %hjn, %f1h_ye ]
  %h_acc_y = phi <16 x i16> [ zeroinitializer, %f1h_init ], [ %h_acc_x, %f1h_ye ]
  %h_ry = add i32 %y_s1, %hj
  %h_rrow = mul i32 %h_ry, %w
  %h_pbase = add i32 %h_rrow, %rx_min
  %h_sy = add i32 %y, %hj
  %h_srow = mul i32 %h_sy, %w
  %h_sbase = add i32 %h_srow, %x
  br label %f1h_x
f1h_x:
  %hi = phi i32 [ 0, %f1h_y ], [ %hin, %f1h_x ]
  %h_acc = phi <16 x i16> [ %h_acc_y, %f1h_y ], [ %h_acc_x, %f1h_x ]
  %h_pi = add i32 %h_pbase, %hi
  %h_m2 = sub i32 %h_pi, 2
  %h_m1 = sub i32 %h_pi, 1
  %hp1 = add i32 %h_pi, 1
  %hp2 = add i32 %h_pi, 2
  %hp3 = add i32 %h_pi, 3
  %hp_0 = getelementptr inbounds i8, ptr %prev, i32 %h_m2
  %hp_1 = getelementptr inbounds i8, ptr %prev, i32 %h_m1
  %hp_2 = getelementptr inbounds i8, ptr %prev, i32 %h_pi
  %hp_3 = getelementptr inbounds i8, ptr %prev, i32 %hp1
  %hp_4 = getelementptr inbounds i8, ptr %prev, i32 %hp2
  %hp_5 = getelementptr inbounds i8, ptr %prev, i32 %hp3
  %hb0 = load <16 x i8>, ptr %hp_0, align 1
  %hb1 = load <16 x i8>, ptr %hp_1, align 1
  %hb2 = load <16 x i8>, ptr %hp_2, align 1
  %hb3 = load <16 x i8>, ptr %hp_3, align 1
  %hb4 = load <16 x i8>, ptr %hp_4, align 1
  %hb5 = load <16 x i8>, ptr %hp_5, align 1
  %hv0 = zext <16 x i8> %hb0 to <16 x i16>
  %hv1 = zext <16 x i8> %hb1 to <16 x i16>
  %hv2 = zext <16 x i8> %hb2 to <16 x i16>
  %hv3 = zext <16 x i8> %hb3 to <16 x i16>
  %hv4 = zext <16 x i8> %hb4 to <16 x i16>
  %hv5 = zext <16 x i8> %hb5 to <16 x i16>
  %ho16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %hv0, <16 x i16> %hv1, <16 x i16> %hv2, <16 x i16> %hv3, <16 x i16> %hv4, <16 x i16> %hv5, <16 x i16> %h_waf, <16 x i16> %h_wbe, <16 x i16> %h_wc, <16 x i16> %h_wd)
  %hp0c = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %ho16, <16 x i16> zeroinitializer)
  %hp16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %hp0c, <16 x i16> splat (i16 255))
  %h_si = add i32 %h_sbase, %hi
  %h_sp = getelementptr inbounds i8, ptr %src, i32 %h_si
  %hs8 = load <16 x i8>, ptr %h_sp, align 1
  %hs16 = zext <16 x i8> %hs8 to <16 x i16>
  %hd16 = sub <16 x i16> %hs16, %hp16
  %ha16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %hd16, i1 false)
  %h_acc_x = add <16 x i16> %h_acc, %ha16
  %hin = add i32 %hi, 16
  %hxc = icmp slt i32 %hin, %bw
  br i1 %hxc, label %f1h_x, label %f1h_ye
f1h_ye:
  %hjn = add i32 %hj, 1
  %hyc = icmp slt i32 %hjn, %bh
  br i1 %hyc, label %f1h_y, label %f1h_done
f1h_done:
  %h_acc32 = zext <16 x i16> %h_acc_x to <16 x i32>
  %hsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %h_acc32)
  %hsum_r = add i32 %hsum, 2
  %hsum_q = lshr i32 %hsum_r, 2
  ret i32 %hsum_q

; Fused 1D-V + <16 x i16> SAD (zero pbuf, zero tmp)
f1v_init:
  %v_waf = call <16 x i16> @qt_w6_splat_af(i32 %fy)
  %v_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fy)
  %v_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fy)
  %v_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fy)
  br label %f1v_y
f1v_y:
  %vj = phi i32 [ 0, %f1v_init ], [ %vjn, %f1v_ye ]
  %v_acc_y = phi <16 x i16> [ zeroinitializer, %f1v_init ], [ %v_acc_x, %f1v_ye ]
  %v_ry = add i32 %y_s1, %vj
  %v_ym2 = sub i32 %v_ry, 2
  %v_ym1 = sub i32 %v_ry, 1
  %v_yp1 = add i32 %v_ry, 1
  %v_yp2 = add i32 %v_ry, 2
  %v_yp3 = add i32 %v_ry, 3
  %vr0 = mul i32 %v_ym2, %w
  %vr1 = mul i32 %v_ym1, %w
  %vr2 = mul i32 %v_ry,  %w
  %vr3 = mul i32 %v_yp1, %w
  %vr4 = mul i32 %v_yp2, %w
  %vr5 = mul i32 %v_yp3, %w
  %vb0 = add i32 %vr0, %rx_min
  %vb1 = add i32 %vr1, %rx_min
  %vb2 = add i32 %vr2, %rx_min
  %vb3 = add i32 %vr3, %rx_min
  %vb4 = add i32 %vr4, %rx_min
  %vb5 = add i32 %vr5, %rx_min
  %v_sy = add i32 %y, %vj
  %v_srow = mul i32 %v_sy, %w
  %v_sbase = add i32 %v_srow, %x
  br label %f1v_x
f1v_x:
  %vi = phi i32 [ 0, %f1v_y ], [ %vin, %f1v_x ]
  %v_acc = phi <16 x i16> [ %v_acc_y, %f1v_y ], [ %v_acc_x, %f1v_x ]
  %vi0 = add i32 %vb0, %vi
  %vi1 = add i32 %vb1, %vi
  %vi2 = add i32 %vb2, %vi
  %vi3 = add i32 %vb3, %vi
  %vi4 = add i32 %vb4, %vi
  %vi5 = add i32 %vb5, %vi
  %vp0 = getelementptr inbounds i8, ptr %prev, i32 %vi0
  %vp1 = getelementptr inbounds i8, ptr %prev, i32 %vi1
  %vp2 = getelementptr inbounds i8, ptr %prev, i32 %vi2
  %vp3 = getelementptr inbounds i8, ptr %prev, i32 %vi3
  %vp4 = getelementptr inbounds i8, ptr %prev, i32 %vi4
  %vp5 = getelementptr inbounds i8, ptr %prev, i32 %vi5
  %vld0 = load <16 x i8>, ptr %vp0, align 1
  %vld1 = load <16 x i8>, ptr %vp1, align 1
  %vld2 = load <16 x i8>, ptr %vp2, align 1
  %vld3 = load <16 x i8>, ptr %vp3, align 1
  %vld4 = load <16 x i8>, ptr %vp4, align 1
  %vld5 = load <16 x i8>, ptr %vp5, align 1
  %vv0 = zext <16 x i8> %vld0 to <16 x i16>
  %vv1 = zext <16 x i8> %vld1 to <16 x i16>
  %vv2 = zext <16 x i8> %vld2 to <16 x i16>
  %vv3 = zext <16 x i8> %vld3 to <16 x i16>
  %vv4 = zext <16 x i8> %vld4 to <16 x i16>
  %vv5 = zext <16 x i8> %vld5 to <16 x i16>
  %vo16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %vv0, <16 x i16> %vv1, <16 x i16> %vv2, <16 x i16> %vv3, <16 x i16> %vv4, <16 x i16> %vv5, <16 x i16> %v_waf, <16 x i16> %v_wbe, <16 x i16> %v_wc, <16 x i16> %v_wd)
  %vp0c = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vo16, <16 x i16> zeroinitializer)
  %vp16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %vp0c, <16 x i16> splat (i16 255))
  %v_si = add i32 %v_sbase, %vi
  %v_sp = getelementptr inbounds i8, ptr %src, i32 %v_si
  %vs8 = load <16 x i8>, ptr %v_sp, align 1
  %vs16 = zext <16 x i8> %vs8 to <16 x i16>
  %vd16 = sub <16 x i16> %vs16, %vp16
  %va16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd16, i1 false)
  %v_acc_x = add <16 x i16> %v_acc, %va16
  %vin = add i32 %vi, 16
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %f1v_x, label %f1v_ye
f1v_ye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %f1v_y, label %f1v_done
f1v_done:
  %v_acc32 = zext <16 x i16> %v_acc_x to <16 x i32>
  %vsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %v_acc32)
  %vsum_r = add i32 %vsum, 2
  %vsum_q = lshr i32 %vsum_r, 2
  ret i32 %vsum_q

; Fused 2D: H-strip -> V+SAD (zero pbuf)
f2d:
  %tmp = alloca [4416 x i16], align 16
  %nh = add i32 %bh, 5
  %y_h0 = sub i32 %y_s1, 2
  call void @qt_mc_h6_strip(ptr %prev, ptr %tmp, i32 %w, i32 %rx_min, i32 %y_h0, i32 %bw, i32 %nh, i32 %fx)
  %s2d = call i32 @qt_mc_v6_sad_from_tmp(ptr %src, ptr %tmp, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 %fy)
  %s2d_r = add i32 %s2d, 2
  %s2d_q = lshr i32 %s2d_r, 2
  ret i32 %s2d_q

; Integer MV fast path: hoisted interior bounds + 32B/iter dual-acc NEON <16 x i16> SAD
syl:
  %sy_base = add i32 %y, %y0
  %sy_r0 = add i32 %sy_base, %iy
  %sy_re = add i32 %sy_r0, %bh
  %sy_in0 = icmp sge i32 %sy_r0, 0
  %sy_in1 = icmp sle i32 %sy_re, %rh
  %sy_in = and i1 %sy_in0, %sy_in1
  %bw_rem32 = and i32 %bw, 31
  %is_m32 = icmp eq i32 %bw_rem32, 0
  %fast32 = and i1 %sy_in, %is_m32
  br i1 %fast32, label %syl32_init, label %syl_c

syl32_init:
  %f32_sb0_r = mul i32 %y, %w
  %f32_sb0 = add i32 %f32_sb0_r, %x
  %f32_rb0_r = mul i32 %sy_r0, %w
  %f32_rb0 = add i32 %f32_rb0_r, %rx_min
  br label %syl32
syl32:
  %f32_j = phi i32 [ 0, %syl32_init ], [ %f32_jn, %syl32_ye ]
  %f32_sb = phi i32 [ %f32_sb0, %syl32_init ], [ %f32_sbn, %syl32_ye ]
  %f32_rb = phi i32 [ %f32_rb0, %syl32_init ], [ %f32_rbn, %syl32_ye ]
  %f32_a0y = phi <16 x i16> [ zeroinitializer, %syl32_init ], [ %f32_a0x, %syl32_ye ]
  %f32_a1y = phi <16 x i16> [ zeroinitializer, %syl32_init ], [ %f32_a1x, %syl32_ye ]
  br label %sxl32
sxl32:
  %f32_i = phi i32 [ 0, %syl32 ], [ %f32_in, %sxl32 ]
  %f32_a0 = phi <16 x i16> [ %f32_a0y, %syl32 ], [ %f32_a0x, %sxl32 ]
  %f32_a1 = phi <16 x i16> [ %f32_a1y, %syl32 ], [ %f32_a1x, %sxl32 ]
  %f32_si0 = add i32 %f32_sb, %f32_i
  %f32_ri0 = add i32 %f32_rb, %f32_i
  %f32_si1 = add i32 %f32_si0, 16
  %f32_ri1 = add i32 %f32_ri0, 16
  %f32_ps0 = getelementptr inbounds i8, ptr %src, i32 %f32_si0
  %f32_pr0 = getelementptr inbounds i8, ptr %prev, i32 %f32_ri0
  %f32_ps1 = getelementptr inbounds i8, ptr %src, i32 %f32_si1
  %f32_pr1 = getelementptr inbounds i8, ptr %prev, i32 %f32_ri1
  %f32_s8_0 = load <16 x i8>, ptr %f32_ps0, align 1
  %f32_r8_0 = load <16 x i8>, ptr %f32_pr0, align 1
  %f32_s8_1 = load <16 x i8>, ptr %f32_ps1, align 1
  %f32_r8_1 = load <16 x i8>, ptr %f32_pr1, align 1
  %f32_s16_0 = zext <16 x i8> %f32_s8_0 to <16 x i16>
  %f32_r16_0 = zext <16 x i8> %f32_r8_0 to <16 x i16>
  %f32_s16_1 = zext <16 x i8> %f32_s8_1 to <16 x i16>
  %f32_r16_1 = zext <16 x i8> %f32_r8_1 to <16 x i16>
  %f32_d0 = sub <16 x i16> %f32_s16_0, %f32_r16_0
  %f32_d1 = sub <16 x i16> %f32_s16_1, %f32_r16_1
  %f32_ab0 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %f32_d0, i1 false)
  %f32_ab1 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %f32_d1, i1 false)
  %f32_a0x = add <16 x i16> %f32_a0, %f32_ab0
  %f32_a1x = add <16 x i16> %f32_a1, %f32_ab1
  %f32_in = add i32 %f32_i, 32
  %f32_xc = icmp slt i32 %f32_in, %bw
  br i1 %f32_xc, label %sxl32, label %syl32_ye
syl32_ye:
  %f32_sbn = add i32 %f32_sb, %w
  %f32_rbn = add i32 %f32_rb, %w
  %f32_jn = add i32 %f32_j, 1
  %f32_yc = icmp slt i32 %f32_jn, %bh
  br i1 %f32_yc, label %syl32, label %syl32_done
syl32_done:
  %f32_z0 = zext <16 x i16> %f32_a0x to <16 x i32>
  %f32_z1 = zext <16 x i16> %f32_a1x to <16 x i32>
  %f32_zt = add <16 x i32> %f32_z0, %f32_z1
  %f32_sum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %f32_zt)
  %f32_sum_r = add i32 %f32_sum, 2
  %f32_sum_q = lshr i32 %f32_sum_r, 2
  ret i32 %f32_sum_q

syl_c:
  %sj = phi i32 [ 0, %syl ], [ %sjn, %sye ]
  %sv_acc_y = phi <16 x i16> [ zeroinitializer, %syl ], [ %sv_acc_x, %sye ]
  %ssy = add i32 %y, %sj
  %sry_g = add i32 %ssy, %y0
  %sry0 = add i32 %sry_g, %iy
  %sry = call i32 @qt_clamp(i32 %sry0, i32 0, i32 %hm1)
  %ssrow = mul i32 %ssy, %w
  %srrow = mul i32 %sry, %w
  %ssb = add i32 %ssrow, %x
  %srb = add i32 %srrow, %rx_min
  br label %sxl
sxl:
  %si_x = phi i32 [ 0, %syl_c ], [ %si_xn, %sxl ]
  %sv_acc = phi <16 x i16> [ %sv_acc_y, %syl_c ], [ %sv_acc_x, %sxl ]
  %ssi = add i32 %ssb, %si_x
  %sri = add i32 %srb, %si_x
  %sps = getelementptr inbounds i8, ptr %src, i32 %ssi
  %spr = getelementptr inbounds i8, ptr %prev, i32 %sri
  %sv_s8 = load <16 x i8>, ptr %sps, align 1
  %vr8 = load <16 x i8>, ptr %spr, align 1
  %sv_s16 = zext <16 x i8> %sv_s8 to <16 x i16>
  %vr16 = zext <16 x i8> %vr8 to <16 x i16>
  %sv_d16 = sub <16 x i16> %sv_s16, %vr16
  %sv_a16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %sv_d16, i1 false)
  %sv_acc_x = add <16 x i16> %sv_acc, %sv_a16
  %si_xn = add i32 %si_x, 16
  %sxc = icmp slt i32 %si_xn, %bw
  br i1 %sxc, label %sxl, label %sye
sye:
  %sjn = add i32 %sj, 1
  %syc = icmp slt i32 %sjn, %bh
  br i1 %syc, label %syl_c, label %sdone
sdone:
  %sv_acc32 = zext <16 x i16> %sv_acc_x to <16 x i32>
  %ssum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %sv_acc32)
  %ssum_r = add i32 %ssum, 2
  %ssum_q = lshr i32 %ssum_r, 2
  ret i32 %ssum_q

sc_init:
  %st = select i1 %big, i32 2, i32 1
  br label %yl
yl:
  %j = phi i32 [ 0, %sc_init ], [ %jn, %ye ]
  %sad_y = phi i32 [ 0, %sc_init ], [ %sad_x, %ye ]
  %sy = add i32 %y, %j
  %ry_g = add i32 %sy, %y0
  %ry0 = add i32 %ry_g, %iy
  %ry = call i32 @qt_clamp(i32 %ry0, i32 0, i32 %hm1)
  %srow = mul i32 %sy, %w
  %rrow = mul i32 %ry, %w
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl_e ]
  %sad_c = phi i32 [ %sad_y, %yl ], [ %sad_x, %xl_e ]
  %sx = add i32 %x, %i
  %rx0 = add i32 %sx, %ix
  %si = add i32 %srow, %sx
  %ps = getelementptr inbounds i8, ptr %src, i32 %si
  %sb = load i8, ptr %ps, align 1
  %sv = zext i8 %sb to i32
  br i1 %any_h, label %half_p, label %int_p
int_p:
  %rx = call i32 @qt_clamp(i32 %rx0, i32 0, i32 %wm1)
  %ri = add i32 %rrow, %rx
  %pr = getelementptr inbounds i8, ptr %prev, i32 %ri
  %rb = load i8, ptr %pr, align 1
  %rv0 = zext i8 %rb to i32
  br label %xl_e
half_p:
  %rv_h = call i32 @qt_sample_hp(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0, i32 %fx, i32 %fy)
  br label %xl_e
xl_e:
  %rv = phi i32 [ %rv0, %int_p ], [ %rv_h, %half_p ]
  %df = sub i32 %sv, %rv
  %adf = call i32 @qt_abs(i32 %df)
  %sad_x = add i32 %sad_c, %adf
  %in = add i32 %i, %st
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  %sad_h = lshr i32 %sad_x, 1
  %sad_out = select i1 %big, i32 %sad_h, i32 %sad_x
  ret i32 %sad_out
}

; Zero-copy fused NEON u16-square SSE for final quarter-pel ME polish (zero pbuf)
define internal i32 @qt_mc_sse_1x1(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy) {
entry:
  %ix = ashr i32 %mvx, 2
  %iy = ashr i32 %mvy, 2
  %fx = and i32 %mvx, 3
  %fy = and i32 %mvy, 3
  %is_hx = icmp ne i32 %fx, 0
  %is_hy = icmp ne i32 %fy, 0
  %bw_ge16 = icmp sge i32 %bw, 16
  %bw_le64 = icmp sle i32 %bw, 64
  %bh_le64 = icmp sle i32 %bh, 64
  %bw_rem = and i32 %bw, 15
  %bw_m16 = icmp eq i32 %bw_rem, 0
  %sz0 = and i1 %bw_ge16, %bw_le64
  %sz1 = and i1 %sz0, %bh_le64
  %sz_ok = and i1 %sz1, %bw_m16
  br i1 %sz_ok, label %chk_b, label %sc_entry

chk_b:
  %x_s0 = add i32 %x, %ix
  %x_e0 = add i32 %x_s0, %bw
  %y_s0 = add i32 %y, %y0
  %y_s1 = add i32 %y_s0, %iy
  %y_e0 = add i32 %y_s1, %bh
  %x_lo_req = select i1 %is_hx, i32 2, i32 0
  %x_hi_pad = select i1 %is_hx, i32 3, i32 0
  %y_lo_req = select i1 %is_hy, i32 2, i32 0
  %y_hi_pad = select i1 %is_hy, i32 3, i32 0
  %x_e_pad = add i32 %x_e0, %x_hi_pad
  %y_e_pad = add i32 %y_e0, %y_hi_pad
  %x_lo_ok = icmp sge i32 %x_s0, %x_lo_req
  %x_hi_ok = icmp sle i32 %x_e_pad, %w
  %y_lo_ok = icmp sge i32 %y_s1, %y_lo_req
  %y_hi_ok = icmp sle i32 %y_e_pad, %rh
  %x_ok = and i1 %x_lo_ok, %x_hi_ok
  %y_ok = and i1 %y_lo_ok, %y_hi_ok
  %in_ok = and i1 %x_ok, %y_ok
  br i1 %in_ok, label %disp, label %sc_entry

disp:
  %both = and i1 %is_hx, %is_hy
  br i1 %both, label %f2d, label %d1
d1:
  br i1 %is_hx, label %f1h_init, label %d2
d2:
  br i1 %is_hy, label %f1v_init, label %fint_y

; Direct Integer MV SSE (zero memcpy, zero pbuf)
fint_y:
  %ij = phi i32 [ 0, %d2 ], [ %ijn, %fint_ye ]
  %i_acc_y = phi <16 x i32> [ zeroinitializer, %d2 ], [ %i_acc_x, %fint_ye ]
  %isy = add i32 %y, %ij
  %isrow = mul i32 %isy, %w
  %isb = add i32 %isrow, %x
  %iry = add i32 %y_s1, %ij
  %irrow = mul i32 %iry, %w
  %irb = add i32 %irrow, %x_s0
  br label %fint_x
fint_x:
  %ii = phi i32 [ 0, %fint_y ], [ %iin, %fint_x ]
  %i_acc = phi <16 x i32> [ %i_acc_y, %fint_y ], [ %i_acc_x, %fint_x ]
  %isi = add i32 %isb, %ii
  %iri = add i32 %irb, %ii
  %ips = getelementptr inbounds i8, ptr %src, i32 %isi
  %ipr = getelementptr inbounds i8, ptr %prev, i32 %iri
  %is8 = load <16 x i8>, ptr %ips, align 1
  %ir8 = load <16 x i8>, ptr %ipr, align 1
  %is16 = zext <16 x i8> %is8 to <16 x i16>
  %ir16 = zext <16 x i8> %ir8 to <16 x i16>
  %id16 = sub <16 x i16> %is16, %ir16
  %ia16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %id16, i1 false)
  %isq16 = mul <16 x i16> %ia16, %ia16
  %isq32 = zext <16 x i16> %isq16 to <16 x i32>
  %i_acc_x = add <16 x i32> %i_acc, %isq32
  %iin = add i32 %ii, 16
  %ixc = icmp slt i32 %iin, %bw
  br i1 %ixc, label %fint_x, label %fint_ye
fint_ye:
  %ijn = add i32 %ij, 1
  %iyc = icmp slt i32 %ijn, %bh
  br i1 %iyc, label %fint_y, label %fint_done
fint_done:
  %isum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %i_acc_x)
  ret i32 %isum

; Fused 1D-H SSE
f1h_init:
  %h_waf = call <16 x i16> @qt_w6_splat_af(i32 %fx)
  %h_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fx)
  %h_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fx)
  %h_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fx)
  br label %f1h_y
f1h_y:
  %hj = phi i32 [ 0, %f1h_init ], [ %hjn, %f1h_ye ]
  %h_acc_y = phi <16 x i32> [ zeroinitializer, %f1h_init ], [ %h_acc_x, %f1h_ye ]
  %h_ry = add i32 %y_s1, %hj
  %h_rrow = mul i32 %h_ry, %w
  %h_pbase = add i32 %h_rrow, %x_s0
  %h_sy = add i32 %y, %hj
  %h_srow = mul i32 %h_sy, %w
  %h_sbase = add i32 %h_srow, %x
  br label %f1h_x
f1h_x:
  %hi = phi i32 [ 0, %f1h_y ], [ %hin, %f1h_x ]
  %h_acc = phi <16 x i32> [ %h_acc_y, %f1h_y ], [ %h_acc_x, %f1h_x ]
  %h_pi = add i32 %h_pbase, %hi
  %h_m2 = sub i32 %h_pi, 2
  %h_m1 = sub i32 %h_pi, 1
  %hp1 = add i32 %h_pi, 1
  %hp2 = add i32 %h_pi, 2
  %hp3 = add i32 %h_pi, 3
  %hp_0 = getelementptr inbounds i8, ptr %prev, i32 %h_m2
  %hp_1 = getelementptr inbounds i8, ptr %prev, i32 %h_m1
  %hp_2 = getelementptr inbounds i8, ptr %prev, i32 %h_pi
  %hp_3 = getelementptr inbounds i8, ptr %prev, i32 %hp1
  %hp_4 = getelementptr inbounds i8, ptr %prev, i32 %hp2
  %hp_5 = getelementptr inbounds i8, ptr %prev, i32 %hp3
  %hb0 = load <16 x i8>, ptr %hp_0, align 1
  %hb1 = load <16 x i8>, ptr %hp_1, align 1
  %hb2 = load <16 x i8>, ptr %hp_2, align 1
  %hb3 = load <16 x i8>, ptr %hp_3, align 1
  %hb4 = load <16 x i8>, ptr %hp_4, align 1
  %hb5 = load <16 x i8>, ptr %hp_5, align 1
  %hv0 = zext <16 x i8> %hb0 to <16 x i16>
  %hv1 = zext <16 x i8> %hb1 to <16 x i16>
  %hv2 = zext <16 x i8> %hb2 to <16 x i16>
  %hv3 = zext <16 x i8> %hb3 to <16 x i16>
  %hv4 = zext <16 x i8> %hb4 to <16 x i16>
  %hv5 = zext <16 x i8> %hb5 to <16 x i16>
  %ho16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %hv0, <16 x i16> %hv1, <16 x i16> %hv2, <16 x i16> %hv3, <16 x i16> %hv4, <16 x i16> %hv5, <16 x i16> %h_waf, <16 x i16> %h_wbe, <16 x i16> %h_wc, <16 x i16> %h_wd)
  %hp0c = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %ho16, <16 x i16> zeroinitializer)
  %hp16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %hp0c, <16 x i16> splat (i16 255))
  %h_si = add i32 %h_sbase, %hi
  %h_sp = getelementptr inbounds i8, ptr %src, i32 %h_si
  %hs8 = load <16 x i8>, ptr %h_sp, align 1
  %hs16 = zext <16 x i8> %hs8 to <16 x i16>
  %hd16 = sub <16 x i16> %hs16, %hp16
  %ha16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %hd16, i1 false)
  %hsq16 = mul <16 x i16> %ha16, %ha16
  %hsq32 = zext <16 x i16> %hsq16 to <16 x i32>
  %h_acc_x = add <16 x i32> %h_acc, %hsq32
  %hin = add i32 %hi, 16
  %hxc = icmp slt i32 %hin, %bw
  br i1 %hxc, label %f1h_x, label %f1h_ye
f1h_ye:
  %hjn = add i32 %hj, 1
  %hyc = icmp slt i32 %hjn, %bh
  br i1 %hyc, label %f1h_y, label %f1h_done
f1h_done:
  %hsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %h_acc_x)
  ret i32 %hsum

; Fused 1D-V SSE
f1v_init:
  %v_waf = call <16 x i16> @qt_w6_splat_af(i32 %fy)
  %v_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fy)
  %v_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fy)
  %v_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fy)
  br label %f1v_y
f1v_y:
  %vj = phi i32 [ 0, %f1v_init ], [ %vjn, %f1v_ye ]
  %v_acc_y = phi <16 x i32> [ zeroinitializer, %f1v_init ], [ %v_acc_x, %f1v_ye ]
  %v_ry = add i32 %y_s1, %vj
  %v_ym2 = sub i32 %v_ry, 2
  %v_ym1 = sub i32 %v_ry, 1
  %v_yp1 = add i32 %v_ry, 1
  %v_yp2 = add i32 %v_ry, 2
  %v_yp3 = add i32 %v_ry, 3
  %vr0 = mul i32 %v_ym2, %w
  %vr1 = mul i32 %v_ym1, %w
  %vr2 = mul i32 %v_ry,  %w
  %vr3 = mul i32 %v_yp1, %w
  %vr4 = mul i32 %v_yp2, %w
  %vr5 = mul i32 %v_yp3, %w
  %vb0 = add i32 %vr0, %x_s0
  %vb1 = add i32 %vr1, %x_s0
  %vb2 = add i32 %vr2, %x_s0
  %vb3 = add i32 %vr3, %x_s0
  %vb4 = add i32 %vr4, %x_s0
  %vb5 = add i32 %vr5, %x_s0
  %v_sy = add i32 %y, %vj
  %v_srow = mul i32 %v_sy, %w
  %v_sbase = add i32 %v_srow, %x
  br label %f1v_x
f1v_x:
  %vi = phi i32 [ 0, %f1v_y ], [ %vin, %f1v_x ]
  %v_acc = phi <16 x i32> [ %v_acc_y, %f1v_y ], [ %v_acc_x, %f1v_x ]
  %vi0 = add i32 %vb0, %vi
  %vi1 = add i32 %vb1, %vi
  %vi2 = add i32 %vb2, %vi
  %vi3 = add i32 %vb3, %vi
  %vi4 = add i32 %vb4, %vi
  %vi5 = add i32 %vb5, %vi
  %vp0 = getelementptr inbounds i8, ptr %prev, i32 %vi0
  %vp1 = getelementptr inbounds i8, ptr %prev, i32 %vi1
  %vp2 = getelementptr inbounds i8, ptr %prev, i32 %vi2
  %vp3 = getelementptr inbounds i8, ptr %prev, i32 %vi3
  %vp4 = getelementptr inbounds i8, ptr %prev, i32 %vi4
  %vp5 = getelementptr inbounds i8, ptr %prev, i32 %vi5
  %vld0 = load <16 x i8>, ptr %vp0, align 1
  %vld1 = load <16 x i8>, ptr %vp1, align 1
  %vld2 = load <16 x i8>, ptr %vp2, align 1
  %vld3 = load <16 x i8>, ptr %vp3, align 1
  %vld4 = load <16 x i8>, ptr %vp4, align 1
  %vld5 = load <16 x i8>, ptr %vp5, align 1
  %vv0 = zext <16 x i8> %vld0 to <16 x i16>
  %vv1 = zext <16 x i8> %vld1 to <16 x i16>
  %vv2 = zext <16 x i8> %vld2 to <16 x i16>
  %vv3 = zext <16 x i8> %vld3 to <16 x i16>
  %vv4 = zext <16 x i8> %vld4 to <16 x i16>
  %vv5 = zext <16 x i8> %vld5 to <16 x i16>
  %vo16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %vv0, <16 x i16> %vv1, <16 x i16> %vv2, <16 x i16> %vv3, <16 x i16> %vv4, <16 x i16> %vv5, <16 x i16> %v_waf, <16 x i16> %v_wbe, <16 x i16> %v_wc, <16 x i16> %v_wd)
  %vp0c = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vo16, <16 x i16> zeroinitializer)
  %vp16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %vp0c, <16 x i16> splat (i16 255))
  %v_si = add i32 %v_sbase, %vi
  %v_sp = getelementptr inbounds i8, ptr %src, i32 %v_si
  %vs8 = load <16 x i8>, ptr %v_sp, align 1
  %vs16 = zext <16 x i8> %vs8 to <16 x i16>
  %vd16 = sub <16 x i16> %vs16, %vp16
  %va16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd16, i1 false)
  %vsq16 = mul <16 x i16> %va16, %va16
  %vsq32 = zext <16 x i16> %vsq16 to <16 x i32>
  %v_acc_x = add <16 x i32> %v_acc, %vsq32
  %vin = add i32 %vi, 16
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %f1v_x, label %f1v_ye
f1v_ye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %f1v_y, label %f1v_done
f1v_done:
  %vsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %v_acc_x)
  ret i32 %vsum

; Fused 2D SSE
f2d:
  %tmp = alloca [4416 x i16], align 16
  %nh = add i32 %bh, 5
  %y_h0 = sub i32 %y_s1, 2
  call void @qt_mc_h6_strip(ptr %prev, ptr %tmp, i32 %w, i32 %x_s0, i32 %y_h0, i32 %bw, i32 %nh, i32 %fx)
  %s2d = call i32 @qt_mc_v6_sse_from_tmp(ptr %src, ptr %tmp, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 %fy)
  ret i32 %s2d

sc_entry:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %rh, 1
  %any_h = or i1 %is_hx, %is_hy
  br label %yl
yl:
  %j = phi i32 [ 0, %sc_entry ], [ %jn, %ye ]
  %sse_y = phi i32 [ 0, %sc_entry ], [ %sse_x, %ye ]
  %sy = add i32 %y, %j
  %ry_g = add i32 %sy, %y0
  %ry0 = add i32 %ry_g, %iy
  %ry = call i32 @qt_clamp(i32 %ry0, i32 0, i32 %hm1)
  %srow = mul i32 %sy, %w
  %rrow = mul i32 %ry, %w
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl_e ]
  %sse_c = phi i32 [ %sse_y, %yl ], [ %sse_x, %xl_e ]
  %sx = add i32 %x, %i
  %rx0 = add i32 %sx, %ix
  %si = add i32 %srow, %sx
  %ps = getelementptr inbounds i8, ptr %src, i32 %si
  %sb = load i8, ptr %ps, align 1
  %sv = zext i8 %sb to i32
  br i1 %any_h, label %half_p, label %int_p
int_p:
  %rx = call i32 @qt_clamp(i32 %rx0, i32 0, i32 %wm1)
  %ri = add i32 %rrow, %rx
  %pr = getelementptr inbounds i8, ptr %prev, i32 %ri
  %rb = load i8, ptr %pr, align 1
  %rv0 = zext i8 %rb to i32
  br label %xl_e
half_p:
  %rv_h = call i32 @qt_sample_hp(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0, i32 %fx, i32 %fy)
  br label %xl_e
xl_e:
  %rv = phi i32 [ %rv0, %int_p ], [ %rv_h, %half_p ]
  %df = sub i32 %sv, %rv
  %sq = mul i32 %df, %df
  %sse_x = add i32 %sse_c, %sq
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret i32 %sse_x
}

; Shared-Horizontal 3-row SAD evaluator: evaluates (mvx, mvy0), (mvx, mvy1), (mvx, mvy2) with 1 H-strip instead of 3!
define internal void @qt_mc_sad_3y(
    ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %mvx, i32 %mvy0, i32 %mvy1, i32 %mvy2,
    ptr %out0, ptr %out1, ptr %out2) {
entry:
  %fx = and i32 %mvx, 3
  %is_hx = icmp ne i32 %fx, 0
  %bw_ge16 = icmp sge i32 %bw, 16
  %bw_le64 = icmp sle i32 %bw, 64
  %bh_le64 = icmp sle i32 %bh, 64
  %bw_rem = and i32 %bw, 15
  %bw_m16 = icmp eq i32 %bw_rem, 0
  %c0 = and i1 %is_hx, %bw_ge16
  %c1 = and i1 %bw_le64, %bh_le64
  %c2 = and i1 %c0, %c1
  %c3 = and i1 %c2, %bw_m16
  br i1 %c3, label %chk_b, label %fallback

chk_b:
  %ix = ashr i32 %mvx, 2
  %x_s0 = add i32 %x, %ix
  %x_e = add i32 %x_s0, %bw
  %x_ep = add i32 %x_e, 3
  %x_lo = icmp sge i32 %x_s0, 2
  %x_hi = icmp sle i32 %x_ep, %w
  %iy0 = ashr i32 %mvy0, 2
  %iy1 = ashr i32 %mvy1, 2
  %iy2 = ashr i32 %mvy2, 2
  %m01_lt = icmp slt i32 %iy0, %iy1
  %mn01 = select i1 %m01_lt, i32 %iy0, i32 %iy1
  %mx01 = select i1 %m01_lt, i32 %iy1, i32 %iy0
  %mn_lt = icmp slt i32 %iy2, %mn01
  %iy_min = select i1 %mn_lt, i32 %iy2, i32 %mn01
  %mx_gt = icmp sgt i32 %iy2, %mx01
  %iy_max = select i1 %mx_gt, i32 %iy2, i32 %mx01
  %span = sub i32 %iy_max, %iy_min
  %sp_ok = icmp sle i32 %span, 2
  %yy0 = add i32 %y, %y0
  %y_min = add i32 %yy0, %iy_min
  %y_max = add i32 %yy0, %iy_max
  %y_ep0 = add i32 %y_max, %bh
  %y_ep = add i32 %y_ep0, 3
  %y_lo = icmp sge i32 %y_min, 2
  %y_hi = icmp sle i32 %y_ep, %rh
  %b0 = and i1 %x_lo, %x_hi
  %b1 = and i1 %y_lo, %y_hi
  %b2 = and i1 %b0, %b1
  %b_ok = and i1 %b2, %sp_ok
  br i1 %b_ok, label %shared, label %fallback

shared:
  %tmp = alloca [4608 x i16], align 16
  %nh0 = add i32 %bh, 5
  %nrows = add i32 %nh0, %span
  %y_start = sub i32 %y_min, 2
  call void @qt_mc_h6_strip(ptr %prev, ptr %tmp, i32 %w, i32 %x_s0, i32 %y_start, i32 %bw, i32 %nrows, i32 %fx)
  %off0 = sub i32 %iy0, %iy_min
  %off1 = sub i32 %iy1, %iy_min
  %off2 = sub i32 %iy2, %iy_min
  %fy0 = and i32 %mvy0, 3
  %fy1 = and i32 %mvy1, 3
  %fy2 = and i32 %mvy2, 3
  %r0 = call i32 @qt_mc_v6_sad_from_tmp(ptr %src, ptr %tmp, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %off0, i32 %fy0)
  %r1 = call i32 @qt_mc_v6_sad_from_tmp(ptr %src, ptr %tmp, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %off1, i32 %fy1)
  %r2 = call i32 @qt_mc_v6_sad_from_tmp(ptr %src, ptr %tmp, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %off2, i32 %fy2)
  %q0a = add i32 %r0, 2
  %q0 = lshr i32 %q0a, 2
  %q1a = add i32 %r1, 2
  %q1 = lshr i32 %q1a, 2
  %q2a = add i32 %r2, 2
  %q2 = lshr i32 %q2a, 2
  store i32 %q0, ptr %out0, align 4
  store i32 %q1, ptr %out1, align 4
  store i32 %q2, ptr %out2, align 4
  ret void

fallback:
  %f0 = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy0)
  %f1 = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy1)
  %f2 = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy2)
  store i32 %f0, ptr %out0, align 4
  store i32 %f1, ptr %out1, align 4
  store i32 %f2, ptr %out2, align 4
  ret void
}

; Shared-Horizontal 3-row SSE evaluator: evaluates (mvx, mvy0), (mvx, mvy1), (mvx, mvy2) with 1 H-strip instead of 3!
define internal void @qt_mc_sse_3y(
    ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %mvx, i32 %mvy0, i32 %mvy1, i32 %mvy2,
    ptr %out0, ptr %out1, ptr %out2) {
entry:
  %fx = and i32 %mvx, 3
  %is_hx = icmp ne i32 %fx, 0
  %bw_ge16 = icmp sge i32 %bw, 16
  %bw_le64 = icmp sle i32 %bw, 64
  %bh_le64 = icmp sle i32 %bh, 64
  %bw_rem = and i32 %bw, 15
  %bw_m16 = icmp eq i32 %bw_rem, 0
  %c0 = and i1 %is_hx, %bw_ge16
  %c1 = and i1 %bw_le64, %bh_le64
  %c2 = and i1 %c0, %c1
  %c3 = and i1 %c2, %bw_m16
  br i1 %c3, label %chk_b, label %fallback

chk_b:
  %ix = ashr i32 %mvx, 2
  %x_s0 = add i32 %x, %ix
  %x_e = add i32 %x_s0, %bw
  %x_ep = add i32 %x_e, 3
  %x_lo = icmp sge i32 %x_s0, 2
  %x_hi = icmp sle i32 %x_ep, %w
  %iy0 = ashr i32 %mvy0, 2
  %iy1 = ashr i32 %mvy1, 2
  %iy2 = ashr i32 %mvy2, 2
  %m01_lt = icmp slt i32 %iy0, %iy1
  %mn01 = select i1 %m01_lt, i32 %iy0, i32 %iy1
  %mx01 = select i1 %m01_lt, i32 %iy1, i32 %iy0
  %mn_lt = icmp slt i32 %iy2, %mn01
  %iy_min = select i1 %mn_lt, i32 %iy2, i32 %mn01
  %mx_gt = icmp sgt i32 %iy2, %mx01
  %iy_max = select i1 %mx_gt, i32 %iy2, i32 %mx01
  %span = sub i32 %iy_max, %iy_min
  %sp_ok = icmp sle i32 %span, 2
  %yy0 = add i32 %y, %y0
  %y_min = add i32 %yy0, %iy_min
  %y_max = add i32 %yy0, %iy_max
  %y_ep0 = add i32 %y_max, %bh
  %y_ep = add i32 %y_ep0, 3
  %y_lo = icmp sge i32 %y_min, 2
  %y_hi = icmp sle i32 %y_ep, %rh
  %b0 = and i1 %x_lo, %x_hi
  %b1 = and i1 %y_lo, %y_hi
  %b2 = and i1 %b0, %b1
  %b_ok = and i1 %b2, %sp_ok
  br i1 %b_ok, label %shared, label %fallback

shared:
  %tmp = alloca [4608 x i16], align 16
  %nh0 = add i32 %bh, 5
  %nrows = add i32 %nh0, %span
  %y_start = sub i32 %y_min, 2
  call void @qt_mc_h6_strip(ptr %prev, ptr %tmp, i32 %w, i32 %x_s0, i32 %y_start, i32 %bw, i32 %nrows, i32 %fx)
  %off0 = sub i32 %iy0, %iy_min
  %off1 = sub i32 %iy1, %iy_min
  %off2 = sub i32 %iy2, %iy_min
  %fy0 = and i32 %mvy0, 3
  %fy1 = and i32 %mvy1, 3
  %fy2 = and i32 %mvy2, 3
  %r0 = call i32 @qt_mc_v6_sse_from_tmp(ptr %src, ptr %tmp, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %off0, i32 %fy0)
  %r1 = call i32 @qt_mc_v6_sse_from_tmp(ptr %src, ptr %tmp, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %off1, i32 %fy1)
  %r2 = call i32 @qt_mc_v6_sse_from_tmp(ptr %src, ptr %tmp, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %off2, i32 %fy2)
  store i32 %r0, ptr %out0, align 4
  store i32 %r1, ptr %out1, align 4
  store i32 %r2, ptr %out2, align 4
  ret void

fallback:
  %f0 = call i32 @qt_mc_sse_1x1(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy0)
  %f1 = call i32 @qt_mc_sse_1x1(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy1)
  %f2 = call i32 @qt_mc_sse_1x1(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy2)
  store i32 %f0, ptr %out0, align 4
  store i32 %f1, ptr %out1, align 4
  store i32 %f2, ptr %out2, align 4
  ret void
}

define internal i32 @qt_mv_cost(i32 %mx, i32 %my, i32 %sx, i32 %sy, i32 %lam) alwaysinline {
entry:
  %dx = sub i32 %mx, %sx
  %dy = sub i32 %my, %sy
  %adx = call i32 @qt_abs(i32 %dx)
  %ady = call i32 @qt_abs(i32 %dy)
  %d = add i32 %adx, %ady
  %c = mul i32 %d, %lam
  ret i32 %c
}

define internal i32 @qt_me_search(
    ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %seed_x, i32 %seed_y, i32 %lam,
    ptr %out_mvx, ptr %out_mvy) {
entry:
  %s0_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 0)
  %c0 = call i32 @qt_mv_cost(i32 0, i32 0, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s0 = add i32 %s0_r, %c0
  %sd_or = or i32 %seed_x, %seed_y
  %sd_nz = icmp ne i32 %sd_or, 0
  br i1 %sd_nz, label %eval_seed, label %got_seed
eval_seed:
  %ss_e = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %seed_x, i32 %seed_y)
  br label %got_seed
got_seed:
  %ss = phi i32 [ %s0_r, %entry ], [ %ss_e, %eval_seed ]
  %use_s = icmp sle i32 %ss, %s0
  %ix0 = select i1 %use_s, i32 %seed_x, i32 0
  %iy0 = select i1 %use_s, i32 %seed_y, i32 0
  %is0 = select i1 %use_s, i32 %ss, i32 %s0

  ; Check Apple Metal GPU MLIR ME pre-pass map for center of (x, y0+y, bw, bh)
  %gmx_p = alloca i32, align 4
  %gmy_p = alloca i32, align 4
  %y_abs = add i32 %y0, %y
  %ge32_g = icmp sge i32 %bw, 32
  %gx_off = lshr i32 %bw, 2
  %gy_off = lshr i32 %bh, 2
  %gx_c = add i32 %x, %gx_off
  %gy_c = add i32 %y_abs, %gy_off
  %gx_q = select i1 %ge32_g, i32 %gx_c, i32 %x
  %gy_q = select i1 %ge32_g, i32 %gy_c, i32 %y_abs
  %y0_64g = zext i32 %y0 to i64
  %w_64g  = zext i32 %w to i64
  %y0w_g  = mul i64 %y0_64g, %w_64g
  %ny0w_g = sub i64 0, %y0w_g
  %fsrc_g = getelementptr i8, ptr %src, i64 %ny0w_g
  %g_hit = call i32 @ironav2_metal_me_lookup_sr(ptr %fsrc_g, ptr %prev, i32 %gx_q, i32 %gy_q, ptr %gmx_p, ptr %gmy_p)
  %has_gpu = icmp ne i32 %g_hit, 0
  br i1 %has_gpu, label %gpu_cand, label %step_l
gpu_cand:
  %gmx0 = load i32, ptr %gmx_p, align 4
  %gmy0 = load i32, ptr %gmy_p, align 4
  %gmx = call i32 @qt_clamp(i32 %gmx0, i32 -512, i32 512)
  %gmy = call i32 @qt_clamp(i32 %gmy0, i32 -512, i32 512)
  %g1_dx0 = xor i32 %gmx, %ix0
  %g1_dy0 = xor i32 %gmy, %iy0
  %g1_d0 = or i32 %g1_dx0, %g1_dy0
  %g1_new = icmp ne i32 %g1_d0, 0
  br i1 %g1_new, label %gpu_c1_ev, label %gpu_c1_done
gpu_c1_ev:
  %sg_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmx, i32 %gmy)
  %cg = call i32 @qt_mv_cost(i32 %gmx, i32 %gmy, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sg = add i32 %sg_r, %cg
  %use_g = icmp slt i32 %sg, %is0
  %ix_g0e = select i1 %use_g, i32 %gmx, i32 %ix0
  %iy_g0e = select i1 %use_g, i32 %gmy, i32 %iy0
  %is_g0e = select i1 %use_g, i32 %sg, i32 %is0
  br label %gpu_c1_done
gpu_c1_done:
  %ix_g0 = phi i32 [ %ix0, %gpu_cand ], [ %ix_g0e, %gpu_c1_ev ]
  %iy_g0 = phi i32 [ %iy0, %gpu_cand ], [ %iy_g0e, %gpu_c1_ev ]
  %is_g0 = phi i32 [ %is0, %gpu_cand ], [ %is_g0e, %gpu_c1_ev ]
  br i1 %ge32_g, label %gpu_cand2, label %step_l
gpu_cand2:
  %gx_3q = mul i32 %gx_off, 3
  %gy_3q = mul i32 %gy_off, 3
  %gx_c2 = add i32 %x, %gx_3q
  %gy_c2 = add i32 %y_abs, %gy_3q
  %gh2 = call i32 @ironav2_metal_me_lookup_sr(ptr %fsrc_g, ptr %prev, i32 %gx_c2, i32 %gy_c2, ptr %gmx_p, ptr %gmy_p)
  %hg2 = icmp ne i32 %gh2, 0
  br i1 %hg2, label %gpu_c2_chk, label %step_l
gpu_c2_chk:
  %gmx2_0 = load i32, ptr %gmx_p, align 4
  %gmy2_0 = load i32, ptr %gmy_p, align 4
  %gmx2 = call i32 @qt_clamp(i32 %gmx2_0, i32 -512, i32 512)
  %gmy2 = call i32 @qt_clamp(i32 %gmy2_0, i32 -512, i32 512)
  %g2_xa = xor i32 %gmx2, %gmx
  %g2_ya = xor i32 %gmy2, %gmy
  %g2_da = or i32 %g2_xa, %g2_ya
  %g2_xb = xor i32 %gmx2, %ix_g0
  %g2_yb = xor i32 %gmy2, %iy_g0
  %g2_db = or i32 %g2_xb, %g2_yb
  %g2_na = icmp ne i32 %g2_da, 0
  %g2_nb = icmp ne i32 %g2_db, 0
  %g2_new = and i1 %g2_na, %g2_nb
  br i1 %g2_new, label %gpu_c2_eval, label %gpu_c2_done
gpu_c2_eval:
  %sg2_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmx2, i32 %gmy2)
  %cg2 = call i32 @qt_mv_cost(i32 %gmx2, i32 %gmy2, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sg2 = add i32 %sg2_r, %cg2
  %use_g2 = icmp slt i32 %sg2, %is_g0
  %ix_g2e = select i1 %use_g2, i32 %gmx2, i32 %ix_g0
  %iy_g2e = select i1 %use_g2, i32 %gmy2, i32 %iy_g0
  %is_g2e = select i1 %use_g2, i32 %sg2, i32 %is_g0
  br label %gpu_c2_done
gpu_c2_done:
  %ix_g2 = phi i32 [ %ix_g0, %gpu_c2_chk ], [ %ix_g2e, %gpu_c2_eval ]
  %iy_g2 = phi i32 [ %iy_g0, %gpu_c2_chk ], [ %iy_g2e, %gpu_c2_eval ]
  %is_g2 = phi i32 [ %is_g0, %gpu_c2_chk ], [ %is_g2e, %gpu_c2_eval ]
  ; Also check TR (gx_c2, gy_c) and BL (gx_c, gy_c2) quadrants
  %gh3 = call i32 @ironav2_metal_me_lookup_sr(ptr %fsrc_g, ptr %prev, i32 %gx_c2, i32 %gy_c, ptr %gmx_p, ptr %gmy_p)
  %hg3 = icmp ne i32 %gh3, 0
  br i1 %hg3, label %gpu_c3_chk, label %gpu_c4_chk
gpu_c3_chk:
  %gmx3_0 = load i32, ptr %gmx_p, align 4
  %gmy3_0 = load i32, ptr %gmy_p, align 4
  %gmx3 = call i32 @qt_clamp(i32 %gmx3_0, i32 -512, i32 512)
  %gmy3 = call i32 @qt_clamp(i32 %gmy3_0, i32 -512, i32 512)
  %g3_xa = xor i32 %gmx3, %gmx
  %g3_ya = xor i32 %gmy3, %gmy
  %g3_da = or i32 %g3_xa, %g3_ya
  %g3_xb = xor i32 %gmx3, %gmx2
  %g3_yb = xor i32 %gmy3, %gmy2
  %g3_db = or i32 %g3_xb, %g3_yb
  %g3_xc = xor i32 %gmx3, %ix_g2
  %g3_yc = xor i32 %gmy3, %iy_g2
  %g3_dc = or i32 %g3_xc, %g3_yc
  %g3_na = icmp ne i32 %g3_da, 0
  %g3_nb = icmp ne i32 %g3_db, 0
  %g3_nc = icmp ne i32 %g3_dc, 0
  %g3_n0 = and i1 %g3_na, %g3_nb
  %g3_new = and i1 %g3_n0, %g3_nc
  br i1 %g3_new, label %gpu_c3_eval, label %gpu_c4_chk
gpu_c3_eval:
  %sg3_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmx3, i32 %gmy3)
  %cg3 = call i32 @qt_mv_cost(i32 %gmx3, i32 %gmy3, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sg3 = add i32 %sg3_r, %cg3
  %use_g3 = icmp slt i32 %sg3, %is_g2
  %ix_g3 = select i1 %use_g3, i32 %gmx3, i32 %ix_g2
  %iy_g3 = select i1 %use_g3, i32 %gmy3, i32 %iy_g2
  %is_g3 = select i1 %use_g3, i32 %sg3, i32 %is_g2
  br label %gpu_c4_chk
gpu_c4_chk:
  %ix_g3p = phi i32 [ %ix_g2, %gpu_c2_done ], [ %ix_g2, %gpu_c3_chk ], [ %ix_g3, %gpu_c3_eval ]
  %iy_g3p = phi i32 [ %iy_g2, %gpu_c2_done ], [ %iy_g2, %gpu_c3_chk ], [ %iy_g3, %gpu_c3_eval ]
  %is_g3p = phi i32 [ %is_g2, %gpu_c2_done ], [ %is_g2, %gpu_c3_chk ], [ %is_g3, %gpu_c3_eval ]
  %gh4 = call i32 @ironav2_metal_me_lookup_sr(ptr %fsrc_g, ptr %prev, i32 %gx_c, i32 %gy_c2, ptr %gmx_p, ptr %gmy_p)
  %hg4 = icmp ne i32 %gh4, 0
  br i1 %hg4, label %gpu_c4_chk2, label %step_l
gpu_c4_chk2:
  %gmx4_0 = load i32, ptr %gmx_p, align 4
  %gmy4_0 = load i32, ptr %gmy_p, align 4
  %gmx4 = call i32 @qt_clamp(i32 %gmx4_0, i32 -512, i32 512)
  %gmy4 = call i32 @qt_clamp(i32 %gmy4_0, i32 -512, i32 512)
  %g4_xa = xor i32 %gmx4, %gmx
  %g4_ya = xor i32 %gmy4, %gmy
  %g4_da = or i32 %g4_xa, %g4_ya
  %g4_xb = xor i32 %gmx4, %gmx2
  %g4_yb = xor i32 %gmy4, %gmy2
  %g4_db = or i32 %g4_xb, %g4_yb
  %g4_xc = xor i32 %gmx4, %ix_g3p
  %g4_yc = xor i32 %gmy4, %iy_g3p
  %g4_dc = or i32 %g4_xc, %g4_yc
  %g4_na = icmp ne i32 %g4_da, 0
  %g4_nb = icmp ne i32 %g4_db, 0
  %g4_nc = icmp ne i32 %g4_dc, 0
  %g4_n0 = and i1 %g4_na, %g4_nb
  %g4_new = and i1 %g4_n0, %g4_nc
  br i1 %g4_new, label %gpu_c4_eval, label %step_l
gpu_c4_eval:
  %sg4_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmx4, i32 %gmy4)
  %cg4 = call i32 @qt_mv_cost(i32 %gmx4, i32 %gmy4, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sg4 = add i32 %sg4_r, %cg4
  %use_g4 = icmp slt i32 %sg4, %is_g3p
  %ix_g4 = select i1 %use_g4, i32 %gmx4, i32 %ix_g3p
  %iy_g4 = select i1 %use_g4, i32 %gmy4, i32 %iy_g3p
  %is_g4 = select i1 %use_g4, i32 %sg4, i32 %is_g3p
  br label %step_l
step_l:
  ; Steps in quarter-pel units: 128..1 on CPU-only, or 64..1 when seeded by Metal GPU 2D search!
  %step = phi i32 [ 128, %got_seed ], [ 64, %gpu_c1_done ], [ 64, %gpu_cand2 ], [ 64, %gpu_c4_chk ], [ 64, %gpu_c4_chk2 ], [ 64, %gpu_c4_eval ], [ %step_n, %step_e ]
  %bx = phi i32 [ %ix0, %got_seed ], [ %ix_g0, %gpu_c1_done ], [ %ix_g0, %gpu_cand2 ], [ %ix_g3p, %gpu_c4_chk ], [ %ix_g3p, %gpu_c4_chk2 ], [ %ix_g4, %gpu_c4_eval ], [ %bx_e, %step_e ]
  %by = phi i32 [ %iy0, %got_seed ], [ %iy_g0, %gpu_c1_done ], [ %iy_g0, %gpu_cand2 ], [ %iy_g3p, %gpu_c4_chk ], [ %iy_g3p, %gpu_c4_chk2 ], [ %iy_g4, %gpu_c4_eval ], [ %by_e, %step_e ]
  %bs = phi i32 [ %is0, %got_seed ], [ %is_g0, %gpu_c1_done ], [ %is_g0, %gpu_cand2 ], [ %is_g3p, %gpu_c4_chk ], [ %is_g3p, %gpu_c4_chk2 ], [ %is_g4, %gpu_c4_eval ], [ %bs_e, %step_e ]
  %x_l0 = sub i32 %bx, %step
  %x_l = call i32 @qt_clamp(i32 %x_l0, i32 -512, i32 512)
  %x_r0 = add i32 %bx, %step
  %x_r = call i32 @qt_clamp(i32 %x_r0, i32 -512, i32 512)
  %y_u0 = sub i32 %by, %step
  %y_u = call i32 @qt_clamp(i32 %y_u0, i32 -512, i32 512)
  %y_d0 = add i32 %by, %step
  %y_d = call i32 @qt_clamp(i32 %y_d0, i32 -512, i32 512)
  %is_sub = icmp sle i32 %step, 2
  br i1 %is_sub, label %sub_3x3, label %int_step

sub_3x3:
  %sl_p = alloca i32, align 4
  %sul_p = alloca i32, align 4
  %sdl_p = alloca i32, align 4
  %sr_p = alloca i32, align 4
  %sur_p = alloca i32, align 4
  %sdr_p = alloca i32, align 4
  call void @qt_mc_sad_3y(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_l, i32 %by, i32 %y_u, i32 %y_d, ptr %sl_p, ptr %sul_p, ptr %sdl_p)
  call void @qt_mc_sad_3y(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_r, i32 %by, i32 %y_u, i32 %y_d, ptr %sr_p, ptr %sur_p, ptr %sdr_p)
  %s3_l_r = load i32, ptr %sl_p, align 4
  %s3_ul_r = load i32, ptr %sul_p, align 4
  %s3_dl_r = load i32, ptr %sdl_p, align 4
  %s3_r_r = load i32, ptr %sr_p, align 4
  %s3_ur_r = load i32, ptr %sur_p, align 4
  %s3_dr_r = load i32, ptr %sdr_p, align 4
  %s3_u_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx, i32 %y_u)
  %s3_d_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx, i32 %y_d)
  ; Exact same comparison order as int_step + diag_l: L, R, U, D, UL, UR, DL, DR
  %s3_cl = call i32 @qt_mv_cost(i32 %x_l, i32 %by, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s3_sl = add i32 %s3_l_r, %s3_cl
  %s3_bl = icmp slt i32 %s3_sl, %bs
  %s3_bx1 = select i1 %s3_bl, i32 %x_l, i32 %bx
  %s3_by1 = select i1 %s3_bl, i32 %by, i32 %by
  %s3_bs1 = select i1 %s3_bl, i32 %s3_sl, i32 %bs

  %s3_cr = call i32 @qt_mv_cost(i32 %x_r, i32 %by, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s3_sr = add i32 %s3_r_r, %s3_cr
  %s3_br = icmp slt i32 %s3_sr, %s3_bs1
  %s3_bx2 = select i1 %s3_br, i32 %x_r, i32 %s3_bx1
  %s3_by2 = select i1 %s3_br, i32 %by, i32 %s3_by1
  %s3_bs2 = select i1 %s3_br, i32 %s3_sr, i32 %s3_bs1

  %s3_cu = call i32 @qt_mv_cost(i32 %bx, i32 %y_u, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s3_su = add i32 %s3_u_r, %s3_cu
  %s3_bu = icmp slt i32 %s3_su, %s3_bs2
  %s3_bx3 = select i1 %s3_bu, i32 %bx, i32 %s3_bx2
  %s3_by3 = select i1 %s3_bu, i32 %y_u, i32 %s3_by2
  %s3_bs3 = select i1 %s3_bu, i32 %s3_su, i32 %s3_bs2

  %s3_cd = call i32 @qt_mv_cost(i32 %bx, i32 %y_d, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s3_sd = add i32 %s3_d_r, %s3_cd
  %s3_bd = icmp slt i32 %s3_sd, %s3_bs3
  %s3_bx4 = select i1 %s3_bd, i32 %bx, i32 %s3_bx3
  %s3_by4 = select i1 %s3_bd, i32 %y_d, i32 %s3_by3
  %s3_bs4 = select i1 %s3_bd, i32 %s3_sd, i32 %s3_bs3

  %s3_cul = call i32 @qt_mv_cost(i32 %x_l, i32 %y_u, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s3_sul = add i32 %s3_ul_r, %s3_cul
  %s3_bul = icmp slt i32 %s3_sul, %s3_bs4
  %s3_bx5 = select i1 %s3_bul, i32 %x_l, i32 %s3_bx4
  %s3_by5 = select i1 %s3_bul, i32 %y_u, i32 %s3_by4
  %s3_bs5 = select i1 %s3_bul, i32 %s3_sul, i32 %s3_bs4

  %s3_cur = call i32 @qt_mv_cost(i32 %x_r, i32 %y_u, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s3_sur = add i32 %s3_ur_r, %s3_cur
  %s3_bur = icmp slt i32 %s3_sur, %s3_bs5
  %s3_bx6 = select i1 %s3_bur, i32 %x_r, i32 %s3_bx5
  %s3_by6 = select i1 %s3_bur, i32 %y_u, i32 %s3_by5
  %s3_bs6 = select i1 %s3_bur, i32 %s3_sur, i32 %s3_bs5

  %s3_cdl = call i32 @qt_mv_cost(i32 %x_l, i32 %y_d, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s3_sdl = add i32 %s3_dl_r, %s3_cdl
  %s3_bdl = icmp slt i32 %s3_sdl, %s3_bs6
  %s3_bx7 = select i1 %s3_bdl, i32 %x_l, i32 %s3_bx6
  %s3_by7 = select i1 %s3_bdl, i32 %y_d, i32 %s3_by6
  %s3_bs7 = select i1 %s3_bdl, i32 %s3_sdl, i32 %s3_bs6

  %s3_cdr = call i32 @qt_mv_cost(i32 %x_r, i32 %y_d, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s3_sdr = add i32 %s3_dr_r, %s3_cdr
  %s3_bdr = icmp slt i32 %s3_sdr, %s3_bs7
  %s3_bx8 = select i1 %s3_bdr, i32 %x_r, i32 %s3_bx7
  %s3_by8 = select i1 %s3_bdr, i32 %y_d, i32 %s3_by7
  %s3_bs8 = select i1 %s3_bdr, i32 %s3_sdr, i32 %s3_bs7
  br label %step_e

int_step:
  %sl_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_l, i32 %by)
  %cl = call i32 @qt_mv_cost(i32 %x_l, i32 %by, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sl = add i32 %sl_r, %cl
  %bl = icmp slt i32 %sl, %bs
  %bx1 = select i1 %bl, i32 %x_l, i32 %bx
  %by1 = select i1 %bl, i32 %by, i32 %by
  %bs1 = select i1 %bl, i32 %sl, i32 %bs

  %sr_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_r, i32 %by)
  %cr = call i32 @qt_mv_cost(i32 %x_r, i32 %by, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sr = add i32 %sr_r, %cr
  %br_c = icmp slt i32 %sr, %bs1
  %bx2 = select i1 %br_c, i32 %x_r, i32 %bx1
  %by2 = select i1 %br_c, i32 %by, i32 %by1
  %bs2 = select i1 %br_c, i32 %sr, i32 %bs1

  %su_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx, i32 %y_u)
  %cu = call i32 @qt_mv_cost(i32 %bx, i32 %y_u, i32 %seed_x, i32 %seed_y, i32 %lam)
  %su = add i32 %su_r, %cu
  %bu = icmp slt i32 %su, %bs2
  %bx3 = select i1 %bu, i32 %bx, i32 %bx2
  %by3 = select i1 %bu, i32 %y_u, i32 %by2
  %bs3 = select i1 %bu, i32 %su, i32 %bs2

  %sd_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx, i32 %y_d)
  %cd = call i32 @qt_mv_cost(i32 %bx, i32 %y_d, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sd = add i32 %sd_r, %cd
  %bd = icmp slt i32 %sd, %bs3
  %bx4 = select i1 %bd, i32 %bx, i32 %bx3
  %by4 = select i1 %bd, i32 %y_d, i32 %by3
  %bs4 = select i1 %bd, i32 %sd, i32 %bs3
  ; Test 4 diagonal neighbors (UL, UR, DL, DR) for fine steps <= 8 (2px, 1px)
  %do_diag = icmp sle i32 %step, 8
  br i1 %do_diag, label %diag_l, label %step_e
diag_l:
  %sul_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_l, i32 %y_u)
  %cul = call i32 @qt_mv_cost(i32 %x_l, i32 %y_u, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sul = add i32 %sul_r, %cul
  %bul = icmp slt i32 %sul, %bs4
  %bx5 = select i1 %bul, i32 %x_l, i32 %bx4
  %by5 = select i1 %bul, i32 %y_u, i32 %by4
  %bs5 = select i1 %bul, i32 %sul, i32 %bs4

  %sur_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_r, i32 %y_u)
  %cur = call i32 @qt_mv_cost(i32 %x_r, i32 %y_u, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sur = add i32 %sur_r, %cur
  %bur = icmp slt i32 %sur, %bs5
  %bx6 = select i1 %bur, i32 %x_r, i32 %bx5
  %by6 = select i1 %bur, i32 %y_u, i32 %by5
  %bs6 = select i1 %bur, i32 %sur, i32 %bs5

  %sdl_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_l, i32 %y_d)
  %cdl = call i32 @qt_mv_cost(i32 %x_l, i32 %y_d, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sdl = add i32 %sdl_r, %cdl
  %bdl = icmp slt i32 %sdl, %bs6
  %bx7 = select i1 %bdl, i32 %x_l, i32 %bx6
  %by7 = select i1 %bdl, i32 %y_d, i32 %by6
  %bs7 = select i1 %bdl, i32 %sdl, i32 %bs6

  %sdr_r = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_r, i32 %y_d)
  %cdr = call i32 @qt_mv_cost(i32 %x_r, i32 %y_d, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sdr = add i32 %sdr_r, %cdr
  %bdr = icmp slt i32 %sdr, %bs7
  %bx8 = select i1 %bdr, i32 %x_r, i32 %bx7
  %by8 = select i1 %bdr, i32 %y_d, i32 %by7
  %bs8 = select i1 %bdr, i32 %sdr, i32 %bs7
  br label %step_e
step_e:
  %bx_e = phi i32 [ %bx4, %int_step ], [ %bx8, %diag_l ], [ %s3_bx8, %sub_3x3 ]
  %by_e = phi i32 [ %by4, %int_step ], [ %by8, %diag_l ], [ %s3_by8, %sub_3x3 ]
  %bs_e = phi i32 [ %bs4, %int_step ], [ %bs8, %diag_l ], [ %s3_bs8, %sub_3x3 ]
  %step_n = lshr i32 %step, 1
  %cont = icmp sgt i32 %step_n, 0
  br i1 %cont, label %step_l, label %done
done:
  ; Final 1x1 unsubsampled quarter-pel SSE polish (3x3 shared-H pass: 3 H-strips instead of 9!)
  %do_p1x1 = icmp sge i32 %bw, 16
  br i1 %do_p1x1, label %p1x1_go, label %ret_me
p1x1_go:
  %lam_f = shl i32 %lam, 6
  %px_l0 = sub i32 %bx_e, 1
  %px_l  = call i32 @qt_clamp(i32 %px_l0, i32 -512, i32 512)
  %px_r0 = add i32 %bx_e, 1
  %px_r  = call i32 @qt_clamp(i32 %px_r0, i32 -512, i32 512)
  %py_u0 = sub i32 %by_e, 1
  %py_u  = call i32 @qt_clamp(i32 %py_u0, i32 -512, i32 512)
  %py_d0 = add i32 %by_e, 1
  %py_d  = call i32 @qt_clamp(i32 %py_d0, i32 -512, i32 512)
  %pc0_p = alloca i32, align 4
  %pcu_p = alloca i32, align 4
  %pcd_p = alloca i32, align 4
  %pl0_p = alloca i32, align 4
  %plu_p = alloca i32, align 4
  %pld_p = alloca i32, align 4
  %pr0_p = alloca i32, align 4
  %pru_p = alloca i32, align 4
  %prd_p = alloca i32, align 4
  call void @qt_mc_sse_3y(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx_e, i32 %by_e, i32 %py_u, i32 %py_d, ptr %pc0_p, ptr %pcu_p, ptr %pcd_p)
  call void @qt_mc_sse_3y(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %px_l, i32 %by_e, i32 %py_u, i32 %py_d, ptr %pl0_p, ptr %plu_p, ptr %pld_p)
  call void @qt_mc_sse_3y(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %px_r, i32 %by_e, i32 %py_u, i32 %py_d, ptr %pr0_p, ptr %pru_p, ptr %prd_p)
  %pf_0r = load i32, ptr %pc0_p, align 4
  %pf_cu = load i32, ptr %pcu_p, align 4
  %pf_cd = load i32, ptr %pcd_p, align 4
  %pf_lr = load i32, ptr %pl0_p, align 4
  %pf_ulr = load i32, ptr %plu_p, align 4
  %pf_dlr = load i32, ptr %pld_p, align 4
  %pf_rr = load i32, ptr %pr0_p, align 4
  %pf_urr = load i32, ptr %pru_p, align 4
  %pf_drr = load i32, ptr %prd_p, align 4

  %pf_0c = call i32 @qt_mv_cost(i32 %bx_e, i32 %by_e, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_0  = add i32 %pf_0r, %pf_0c
  %pf_lc = call i32 @qt_mv_cost(i32 %px_l, i32 %by_e, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_l  = add i32 %pf_lr, %pf_lc
  %pb_l  = icmp slt i32 %pf_l, %pf_0
  %px1 = select i1 %pb_l, i32 %px_l, i32 %bx_e
  %py1 = select i1 %pb_l, i32 %by_e, i32 %by_e
  %ps1 = select i1 %pb_l, i32 %pf_l, i32 %pf_0
  %pu1 = select i1 %pb_l, i32 %pf_ulr, i32 %pf_cu
  %pd1 = select i1 %pb_l, i32 %pf_dlr, i32 %pf_cd

  %pf_rc = call i32 @qt_mv_cost(i32 %px_r, i32 %by_e, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_r  = add i32 %pf_rr, %pf_rc
  %pb_r  = icmp slt i32 %pf_r, %ps1
  %px2 = select i1 %pb_r, i32 %px_r, i32 %px1
  %py2 = select i1 %pb_r, i32 %by_e, i32 %py1
  %ps2 = select i1 %pb_r, i32 %pf_r, i32 %ps1
  %pf_ur = select i1 %pb_r, i32 %pf_urr, i32 %pu1
  %pf_dr = select i1 %pb_r, i32 %pf_drr, i32 %pd1

  %pf_uc = call i32 @qt_mv_cost(i32 %px2, i32 %py_u, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_u  = add i32 %pf_ur, %pf_uc
  %pb_u  = icmp slt i32 %pf_u, %ps2
  %px3 = select i1 %pb_u, i32 %px2, i32 %px2
  %py3 = select i1 %pb_u, i32 %py_u, i32 %py2
  %ps3 = select i1 %pb_u, i32 %pf_u, i32 %ps2

  %pf_dc = call i32 @qt_mv_cost(i32 %px2, i32 %py_d, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_d  = add i32 %pf_dr, %pf_dc
  %pb_d  = icmp slt i32 %pf_d, %ps3
  %px4 = select i1 %pb_d, i32 %px2, i32 %px3
  %py4 = select i1 %pb_d, i32 %py_d, i32 %py3
  %ps4 = select i1 %pb_d, i32 %pf_d, i32 %ps3

  ; Diagonal quarter-pel SSE polish (UL, UR, DL, DR) — already computed above!
  %pf_ulc = call i32 @qt_mv_cost(i32 %px_l, i32 %py_u, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_ul  = add i32 %pf_ulr, %pf_ulc
  %pb_ul  = icmp slt i32 %pf_ul, %ps4
  %px5 = select i1 %pb_ul, i32 %px_l, i32 %px4
  %py5 = select i1 %pb_ul, i32 %py_u, i32 %py4
  %ps5 = select i1 %pb_ul, i32 %pf_ul, i32 %ps4

  %pf_urc = call i32 @qt_mv_cost(i32 %px_r, i32 %py_u, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_ur2  = add i32 %pf_urr, %pf_urc
  %pb_ur  = icmp slt i32 %pf_ur2, %ps5
  %px6 = select i1 %pb_ur, i32 %px_r, i32 %px5
  %py6 = select i1 %pb_ur, i32 %py_u, i32 %py5
  %ps6 = select i1 %pb_ur, i32 %pf_ur2, i32 %ps5

  %pf_dlc = call i32 @qt_mv_cost(i32 %px_l, i32 %py_d, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_dl  = add i32 %pf_dlr, %pf_dlc
  %pb_dl  = icmp slt i32 %pf_dl, %ps6
  %px7 = select i1 %pb_dl, i32 %px_l, i32 %px6
  %py7 = select i1 %pb_dl, i32 %py_d, i32 %py6
  %ps7 = select i1 %pb_dl, i32 %pf_dl, i32 %ps6

  %pf_drc = call i32 @qt_mv_cost(i32 %px_r, i32 %py_d, i32 %seed_x, i32 %seed_y, i32 %lam_f)
  %pf_dr2 = add i32 %pf_drr, %pf_drc
  %pb_dr  = icmp slt i32 %pf_dr2, %ps7
  %px8 = select i1 %pb_dr, i32 %px_r, i32 %px7
  %py8 = select i1 %pb_dr, i32 %py_d, i32 %py7
  br label %ret_me
ret_me:
  %fx_out = phi i32 [ %bx_e, %done ], [ %px8, %p1x1_go ]
  %fy_out = phi i32 [ %by_e, %done ], [ %py8, %p1x1_go ]
  store i32 %fx_out, ptr %out_mvx, align 4
  store i32 %fy_out, ptr %out_mvy, align 4
  %cf = call i32 @qt_mv_cost(i32 %bx_e, i32 %by_e, i32 %seed_x, i32 %seed_y, i32 %lam)
  %pure_sad = sub i32 %bs_e, %cf
  ret i32 %pure_sad
}

define internal void @qt_me_refine(
    ptr %src, ptr %ref1, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %seed_x, i32 %seed_y, i32 %lam,
    ptr %out_mvx, ptr %out_mvy) {
entry:
  %ss = call i32 @qt_mc_sad(ptr %src, ptr %ref1, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %seed_x, i32 %seed_y)
  %s0_r = call i32 @qt_mc_sad(ptr %src, ptr %ref1, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 0)
  %c0 = call i32 @qt_mv_cost(i32 0, i32 0, i32 %seed_x, i32 %seed_y, i32 %lam)
  %s0 = add i32 %s0_r, %c0
  %use_s = icmp sle i32 %ss, %s0
  %ix = select i1 %use_s, i32 %seed_x, i32 0
  %iy = select i1 %use_s, i32 %seed_y, i32 0
  %is = select i1 %use_s, i32 %ss, i32 %s0
  br label %step_l
step_l:
  %step = phi i32 [ 32, %entry ], [ %step_n, %step_l ]
  %bx = phi i32 [ %ix, %entry ], [ %bx4, %step_l ]
  %by = phi i32 [ %iy, %entry ], [ %by4, %step_l ]
  %bs = phi i32 [ %is, %entry ], [ %bs4, %step_l ]
  %x_l0 = sub i32 %bx, %step
  %x_l = call i32 @qt_clamp(i32 %x_l0, i32 -512, i32 512)
  %sl_r = call i32 @qt_mc_sad(ptr %src, ptr %ref1, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_l, i32 %by)
  %cl = call i32 @qt_mv_cost(i32 %x_l, i32 %by, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sl = add i32 %sl_r, %cl
  %bl = icmp slt i32 %sl, %bs
  %bx1 = select i1 %bl, i32 %x_l, i32 %bx
  %by1 = select i1 %bl, i32 %by, i32 %by
  %bs1 = select i1 %bl, i32 %sl, i32 %bs

  %x_r0 = add i32 %bx, %step
  %x_r = call i32 @qt_clamp(i32 %x_r0, i32 -512, i32 512)
  %sr_r = call i32 @qt_mc_sad(ptr %src, ptr %ref1, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_r, i32 %by)
  %cr = call i32 @qt_mv_cost(i32 %x_r, i32 %by, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sr = add i32 %sr_r, %cr
  %br_c = icmp slt i32 %sr, %bs1
  %bx2 = select i1 %br_c, i32 %x_r, i32 %bx1
  %by2 = select i1 %br_c, i32 %by, i32 %by1
  %bs2 = select i1 %br_c, i32 %sr, i32 %bs1

  %y_u0 = sub i32 %by, %step
  %y_u = call i32 @qt_clamp(i32 %y_u0, i32 -512, i32 512)
  %su_r = call i32 @qt_mc_sad(ptr %src, ptr %ref1, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx2, i32 %y_u)
  %cu = call i32 @qt_mv_cost(i32 %bx2, i32 %y_u, i32 %seed_x, i32 %seed_y, i32 %lam)
  %su = add i32 %su_r, %cu
  %bu = icmp slt i32 %su, %bs2
  %bx3 = select i1 %bu, i32 %bx2, i32 %bx2
  %by3 = select i1 %bu, i32 %y_u, i32 %by2
  %bs3 = select i1 %bu, i32 %su, i32 %bs2

  %y_d0 = add i32 %by, %step
  %y_d = call i32 @qt_clamp(i32 %y_d0, i32 -512, i32 512)
  %sd_r = call i32 @qt_mc_sad(ptr %src, ptr %ref1, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx2, i32 %y_d)
  %cd = call i32 @qt_mv_cost(i32 %bx2, i32 %y_d, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sd = add i32 %sd_r, %cd
  %bd = icmp slt i32 %sd, %bs3
  %bx4 = select i1 %bd, i32 %bx2, i32 %bx3
  %by4 = select i1 %bd, i32 %y_d, i32 %by3
  %bs4 = select i1 %bd, i32 %sd, i32 %bs3

  %step_n = lshr i32 %step, 1
  %cont = icmp sgt i32 %step_n, 0
  br i1 %cont, label %step_l, label %done
done:
  store i32 %bx4, ptr %out_mvx, align 4
  store i32 %by4, ptr %out_mvy, align 4
  ret void
}

; Zero-copy fused Joint Compound SAD: sum |src - ((lbuf + gold(mv1) + 1) >> 1)| (zero gbuf, <16 x i16> acc)
define internal i32 @qt_mc_sad_comp(
    ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy) {
entry:
  %ix = ashr i32 %mvx, 2
  %iy = ashr i32 %mvy, 2
  %fx = and i32 %mvx, 3
  %fy = and i32 %mvy, 3
  %is_hx = icmp ne i32 %fx, 0
  %is_hy = icmp ne i32 %fy, 0
  %bw_ge16 = icmp sge i32 %bw, 16
  %bw_le64 = icmp sle i32 %bw, 64
  %bh_le64 = icmp sle i32 %bh, 64
  %bw_rem = and i32 %bw, 15
  %bw_m16 = icmp eq i32 %bw_rem, 0
  %sz0 = and i1 %bw_ge16, %bw_le64
  %sz1 = and i1 %sz0, %bh_le64
  %sz_ok = and i1 %sz1, %bw_m16
  br i1 %sz_ok, label %chk_b, label %sc_entry

chk_b:
  %x_s0 = add i32 %x, %ix
  %x_e0 = add i32 %x_s0, %bw
  %y_s0 = add i32 %y, %y0
  %y_s1 = add i32 %y_s0, %iy
  %y_e0 = add i32 %y_s1, %bh
  %x_lo_req = select i1 %is_hx, i32 2, i32 0
  %x_hi_pad = select i1 %is_hx, i32 3, i32 0
  %y_lo_req = select i1 %is_hy, i32 2, i32 0
  %y_hi_pad = select i1 %is_hy, i32 3, i32 0
  %x_e_pad = add i32 %x_e0, %x_hi_pad
  %y_e_pad = add i32 %y_e0, %y_hi_pad
  %x_lo_ok = icmp sge i32 %x_s0, %x_lo_req
  %x_hi_ok = icmp sle i32 %x_e_pad, %w
  %y_lo_ok = icmp sge i32 %y_s1, %y_lo_req
  %y_hi_ok = icmp sle i32 %y_e_pad, %rh
  %x_ok = and i1 %x_lo_ok, %x_hi_ok
  %y_ok = and i1 %y_lo_ok, %y_hi_ok
  %in_ok = and i1 %x_ok, %y_ok
  br i1 %in_ok, label %disp, label %sc_entry

disp:
  %both = and i1 %is_hx, %is_hy
  br i1 %both, label %f2d, label %d1
d1:
  br i1 %is_hx, label %f1h_init, label %d2
d2:
  br i1 %is_hy, label %f1v_init, label %fint_y

fint_y:
  %ij = phi i32 [ 0, %d2 ], [ %ijn, %fint_ye ]
  %i_acc_y = phi <16 x i16> [ zeroinitializer, %d2 ], [ %i_acc_x, %fint_ye ]
  %isy = add i32 %y, %ij
  %isrow = mul i32 %isy, %w
  %isb = add i32 %isrow, %x
  %iry = add i32 %y_s1, %ij
  %irrow = mul i32 %iry, %w
  %irb = add i32 %irrow, %x_s0
  %ilb = mul i32 %ij, %bw
  br label %fint_x
fint_x:
  %ii = phi i32 [ 0, %fint_y ], [ %iin, %fint_x ]
  %i_acc = phi <16 x i16> [ %i_acc_y, %fint_y ], [ %i_acc_x, %fint_x ]
  %isi = add i32 %isb, %ii
  %iri = add i32 %irb, %ii
  %ili = add i32 %ilb, %ii
  %ips = getelementptr inbounds i8, ptr %src, i32 %isi
  %ipl = getelementptr inbounds i8, ptr %lbuf, i32 %ili
  %ipg = getelementptr inbounds i8, ptr %gold, i32 %iri
  %is8 = load <16 x i8>, ptr %ips, align 1
  %il8 = load <16 x i8>, ptr %ipl, align 1
  %ig8 = load <16 x i8>, ptr %ipg, align 1
  %is16 = zext <16 x i8> %is8 to <16 x i16>
  %il16 = zext <16 x i8> %il8 to <16 x i16>
  %ig16 = zext <16 x i8> %ig8 to <16 x i16>
  %ilg = add <16 x i16> %il16, %ig16
  %ilgr = add <16 x i16> %ilg, splat (i16 1)
  %ic16 = lshr <16 x i16> %ilgr, splat (i16 1)
  %id16 = sub <16 x i16> %is16, %ic16
  %ia16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %id16, i1 false)
  %i_acc_x = add <16 x i16> %i_acc, %ia16
  %iin = add i32 %ii, 16
  %ixc = icmp slt i32 %iin, %bw
  br i1 %ixc, label %fint_x, label %fint_ye
fint_ye:
  %ijn = add i32 %ij, 1
  %iyc = icmp slt i32 %ijn, %bh
  br i1 %iyc, label %fint_y, label %fint_done
fint_done:
  %i_acc32 = zext <16 x i16> %i_acc_x to <16 x i32>
  %isum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %i_acc32)
  %isum_r = add i32 %isum, 2
  %isum_q = lshr i32 %isum_r, 2
  ret i32 %isum_q

f1h_init:
  %h_waf = call <16 x i16> @qt_w6_splat_af(i32 %fx)
  %h_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fx)
  %h_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fx)
  %h_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fx)
  br label %f1h_y
f1h_y:
  %hj = phi i32 [ 0, %f1h_init ], [ %hjn, %f1h_ye ]
  %h_acc_y = phi <16 x i16> [ zeroinitializer, %f1h_init ], [ %h_acc_x, %f1h_ye ]
  %h_ry = add i32 %y_s1, %hj
  %h_rrow = mul i32 %h_ry, %w
  %h_pbase = add i32 %h_rrow, %x_s0
  %h_sy = add i32 %y, %hj
  %h_srow = mul i32 %h_sy, %w
  %h_sbase = add i32 %h_srow, %x
  %h_lbase = mul i32 %hj, %bw
  br label %f1h_x
f1h_x:
  %hi = phi i32 [ 0, %f1h_y ], [ %hin, %f1h_x ]
  %h_acc = phi <16 x i16> [ %h_acc_y, %f1h_y ], [ %h_acc_x, %f1h_x ]
  %h_pi = add i32 %h_pbase, %hi
  %h_m2 = sub i32 %h_pi, 2
  %h_m1 = sub i32 %h_pi, 1
  %hp1 = add i32 %h_pi, 1
  %hp2 = add i32 %h_pi, 2
  %hp3 = add i32 %h_pi, 3
  %hp_0 = getelementptr inbounds i8, ptr %gold, i32 %h_m2
  %hp_1 = getelementptr inbounds i8, ptr %gold, i32 %h_m1
  %hp_2 = getelementptr inbounds i8, ptr %gold, i32 %h_pi
  %hp_3 = getelementptr inbounds i8, ptr %gold, i32 %hp1
  %hp_4 = getelementptr inbounds i8, ptr %gold, i32 %hp2
  %hp_5 = getelementptr inbounds i8, ptr %gold, i32 %hp3
  %hb0 = load <16 x i8>, ptr %hp_0, align 1
  %hb1 = load <16 x i8>, ptr %hp_1, align 1
  %hb2 = load <16 x i8>, ptr %hp_2, align 1
  %hb3 = load <16 x i8>, ptr %hp_3, align 1
  %hb4 = load <16 x i8>, ptr %hp_4, align 1
  %hb5 = load <16 x i8>, ptr %hp_5, align 1
  %hv0 = zext <16 x i8> %hb0 to <16 x i16>
  %hv1 = zext <16 x i8> %hb1 to <16 x i16>
  %hv2 = zext <16 x i8> %hb2 to <16 x i16>
  %hv3 = zext <16 x i8> %hb3 to <16 x i16>
  %hv4 = zext <16 x i8> %hb4 to <16 x i16>
  %hv5 = zext <16 x i8> %hb5 to <16 x i16>
  %ho16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %hv0, <16 x i16> %hv1, <16 x i16> %hv2, <16 x i16> %hv3, <16 x i16> %hv4, <16 x i16> %hv5, <16 x i16> %h_waf, <16 x i16> %h_wbe, <16 x i16> %h_wc, <16 x i16> %h_wd)
  %hp0c = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %ho16, <16 x i16> zeroinitializer)
  %hg16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %hp0c, <16 x i16> splat (i16 255))
  %h_si = add i32 %h_sbase, %hi
  %h_li = add i32 %h_lbase, %hi
  %h_sp = getelementptr inbounds i8, ptr %src, i32 %h_si
  %h_lp = getelementptr inbounds i8, ptr %lbuf, i32 %h_li
  %hs8 = load <16 x i8>, ptr %h_sp, align 1
  %hl8 = load <16 x i8>, ptr %h_lp, align 1
  %hs16 = zext <16 x i8> %hs8 to <16 x i16>
  %hl16 = zext <16 x i8> %hl8 to <16 x i16>
  %hlg = add <16 x i16> %hl16, %hg16
  %hlgr = add <16 x i16> %hlg, splat (i16 1)
  %hc16 = lshr <16 x i16> %hlgr, splat (i16 1)
  %hd16 = sub <16 x i16> %hs16, %hc16
  %ha16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %hd16, i1 false)
  %h_acc_x = add <16 x i16> %h_acc, %ha16
  %hin = add i32 %hi, 16
  %hxc = icmp slt i32 %hin, %bw
  br i1 %hxc, label %f1h_x, label %f1h_ye
f1h_ye:
  %hjn = add i32 %hj, 1
  %hyc = icmp slt i32 %hjn, %bh
  br i1 %hyc, label %f1h_y, label %f1h_done
f1h_done:
  %h_acc32 = zext <16 x i16> %h_acc_x to <16 x i32>
  %hsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %h_acc32)
  %hsum_r = add i32 %hsum, 2
  %hsum_q = lshr i32 %hsum_r, 2
  ret i32 %hsum_q

f1v_init:
  %v_waf = call <16 x i16> @qt_w6_splat_af(i32 %fy)
  %v_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fy)
  %v_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fy)
  %v_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fy)
  br label %f1v_y
f1v_y:
  %vj = phi i32 [ 0, %f1v_init ], [ %vjn, %f1v_ye ]
  %v_acc_y = phi <16 x i16> [ zeroinitializer, %f1v_init ], [ %v_acc_x, %f1v_ye ]
  %v_ry = add i32 %y_s1, %vj
  %v_ym2 = sub i32 %v_ry, 2
  %v_ym1 = sub i32 %v_ry, 1
  %v_yp1 = add i32 %v_ry, 1
  %v_yp2 = add i32 %v_ry, 2
  %v_yp3 = add i32 %v_ry, 3
  %vr0 = mul i32 %v_ym2, %w
  %vr1 = mul i32 %v_ym1, %w
  %vr2 = mul i32 %v_ry,  %w
  %vr3 = mul i32 %v_yp1, %w
  %vr4 = mul i32 %v_yp2, %w
  %vr5 = mul i32 %v_yp3, %w
  %vb0 = add i32 %vr0, %x_s0
  %vb1 = add i32 %vr1, %x_s0
  %vb2 = add i32 %vr2, %x_s0
  %vb3 = add i32 %vr3, %x_s0
  %vb4 = add i32 %vr4, %x_s0
  %vb5 = add i32 %vr5, %x_s0
  %v_sy = add i32 %y, %vj
  %v_srow = mul i32 %v_sy, %w
  %v_sbase = add i32 %v_srow, %x
  %v_lbase = mul i32 %vj, %bw
  br label %f1v_x
f1v_x:
  %vi = phi i32 [ 0, %f1v_y ], [ %vin, %f1v_x ]
  %v_acc = phi <16 x i16> [ %v_acc_y, %f1v_y ], [ %v_acc_x, %f1v_x ]
  %vi0 = add i32 %vb0, %vi
  %vi1 = add i32 %vb1, %vi
  %vi2 = add i32 %vb2, %vi
  %vi3 = add i32 %vb3, %vi
  %vi4 = add i32 %vb4, %vi
  %vi5 = add i32 %vb5, %vi
  %vp0 = getelementptr inbounds i8, ptr %gold, i32 %vi0
  %vp1 = getelementptr inbounds i8, ptr %gold, i32 %vi1
  %vp2 = getelementptr inbounds i8, ptr %gold, i32 %vi2
  %vp3 = getelementptr inbounds i8, ptr %gold, i32 %vi3
  %vp4 = getelementptr inbounds i8, ptr %gold, i32 %vi4
  %vp5 = getelementptr inbounds i8, ptr %gold, i32 %vi5
  %vld0 = load <16 x i8>, ptr %vp0, align 1
  %vld1 = load <16 x i8>, ptr %vp1, align 1
  %vld2 = load <16 x i8>, ptr %vp2, align 1
  %vld3 = load <16 x i8>, ptr %vp3, align 1
  %vld4 = load <16 x i8>, ptr %vp4, align 1
  %vld5 = load <16 x i8>, ptr %vp5, align 1
  %vv0 = zext <16 x i8> %vld0 to <16 x i16>
  %vv1 = zext <16 x i8> %vld1 to <16 x i16>
  %vv2 = zext <16 x i8> %vld2 to <16 x i16>
  %vv3 = zext <16 x i8> %vld3 to <16 x i16>
  %vv4 = zext <16 x i8> %vld4 to <16 x i16>
  %vv5 = zext <16 x i8> %vld5 to <16 x i16>
  %vo16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %vv0, <16 x i16> %vv1, <16 x i16> %vv2, <16 x i16> %vv3, <16 x i16> %vv4, <16 x i16> %vv5, <16 x i16> %v_waf, <16 x i16> %v_wbe, <16 x i16> %v_wc, <16 x i16> %v_wd)
  %vp0c = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vo16, <16 x i16> zeroinitializer)
  %vg16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %vp0c, <16 x i16> splat (i16 255))
  %v_si = add i32 %v_sbase, %vi
  %v_li = add i32 %v_lbase, %vi
  %v_sp = getelementptr inbounds i8, ptr %src, i32 %v_si
  %v_lp = getelementptr inbounds i8, ptr %lbuf, i32 %v_li
  %vs8 = load <16 x i8>, ptr %v_sp, align 1
  %vl8 = load <16 x i8>, ptr %v_lp, align 1
  %vs16 = zext <16 x i8> %vs8 to <16 x i16>
  %vl16 = zext <16 x i8> %vl8 to <16 x i16>
  %vlg = add <16 x i16> %vl16, %vg16
  %vlgr = add <16 x i16> %vlg, splat (i16 1)
  %vc16 = lshr <16 x i16> %vlgr, splat (i16 1)
  %vd16 = sub <16 x i16> %vs16, %vc16
  %va16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd16, i1 false)
  %v_acc_x = add <16 x i16> %v_acc, %va16
  %vin = add i32 %vi, 16
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %f1v_x, label %f1v_ye
f1v_ye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %f1v_y, label %f1v_done
f1v_done:
  %v_acc32 = zext <16 x i16> %v_acc_x to <16 x i32>
  %vsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %v_acc32)
  %vsum_r = add i32 %vsum, 2
  %vsum_q = lshr i32 %vsum_r, 2
  ret i32 %vsum_q

f2d:
  %tmp = alloca [4416 x i16], align 16
  %nh = add i32 %bh, 5
  %y_h0 = sub i32 %y_s1, 2
  call void @qt_mc_h6_strip(ptr %gold, ptr %tmp, i32 %w, i32 %x_s0, i32 %y_h0, i32 %bw, i32 %nh, i32 %fx)
  %c2_waf = call <16 x i16> @qt_w6_splat_af(i32 %fy)
  %c2_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fy)
  %c2_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fy)
  %c2_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fy)
  br label %f2_yl
f2_yl:
  %c2j = phi i32 [ 0, %f2d ], [ %c2jn, %f2_ye ]
  %c2_acc_y = phi <16 x i16> [ zeroinitializer, %f2d ], [ %c2_acc_x, %f2_ye ]
  %c2sy = add i32 %y, %c2j
  %c2srow = mul i32 %c2sy, %w
  %c2sb = add i32 %c2srow, %x
  %c2tb0 = mul i32 %c2j, %bw
  %c2tb1 = add i32 %c2tb0, %bw
  %c2tb2 = add i32 %c2tb1, %bw
  %c2tb3 = add i32 %c2tb2, %bw
  %c2tb4 = add i32 %c2tb3, %bw
  %c2tb5 = add i32 %c2tb4, %bw
  br label %f2_xl
f2_xl:
  %c2i = phi i32 [ 0, %f2_yl ], [ %c2in, %f2_xl ]
  %c2_acc = phi <16 x i16> [ %c2_acc_y, %f2_yl ], [ %c2_acc_x, %f2_xl ]
  %c2i0 = add i32 %c2tb0, %c2i
  %c2i1 = add i32 %c2tb1, %c2i
  %c2i2 = add i32 %c2tb2, %c2i
  %c2i3 = add i32 %c2tb3, %c2i
  %c2i4 = add i32 %c2tb4, %c2i
  %c2i5 = add i32 %c2tb5, %c2i
  %c2tp0 = getelementptr inbounds i16, ptr %tmp, i32 %c2i0
  %c2tp1 = getelementptr inbounds i16, ptr %tmp, i32 %c2i1
  %c2tp2 = getelementptr inbounds i16, ptr %tmp, i32 %c2i2
  %c2tp3 = getelementptr inbounds i16, ptr %tmp, i32 %c2i3
  %c2tp4 = getelementptr inbounds i16, ptr %tmp, i32 %c2i4
  %c2tp5 = getelementptr inbounds i16, ptr %tmp, i32 %c2i5
  %c2tv0 = load <16 x i16>, ptr %c2tp0, align 2
  %c2tv1 = load <16 x i16>, ptr %c2tp1, align 2
  %c2tv2 = load <16 x i16>, ptr %c2tp2, align 2
  %c2tv3 = load <16 x i16>, ptr %c2tp3, align 2
  %c2tv4 = load <16 x i16>, ptr %c2tp4, align 2
  %c2tv5 = load <16 x i16>, ptr %c2tp5, align 2
  %c2vo = call <16 x i16> @qt_w6_v16_w(<16 x i16> %c2tv0, <16 x i16> %c2tv1, <16 x i16> %c2tv2, <16 x i16> %c2tv3, <16 x i16> %c2tv4, <16 x i16> %c2tv5, <16 x i16> %c2_waf, <16 x i16> %c2_wbe, <16 x i16> %c2_wc, <16 x i16> %c2_wd)
  %c2g0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %c2vo, <16 x i16> zeroinitializer)
  %c2g16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %c2g0, <16 x i16> splat (i16 255))
  %c2si = add i32 %c2sb, %c2i
  %c2ps = getelementptr inbounds i8, ptr %src, i32 %c2si
  %c2pl = getelementptr inbounds i8, ptr %lbuf, i32 %c2i0
  %c2s8 = load <16 x i8>, ptr %c2ps, align 1
  %c2l8 = load <16 x i8>, ptr %c2pl, align 1
  %c2s16 = zext <16 x i8> %c2s8 to <16 x i16>
  %c2l16 = zext <16 x i8> %c2l8 to <16 x i16>
  %c2lg = add <16 x i16> %c2l16, %c2g16
  %c2lgr = add <16 x i16> %c2lg, splat (i16 1)
  %c2c16 = lshr <16 x i16> %c2lgr, splat (i16 1)
  %c2d16 = sub <16 x i16> %c2s16, %c2c16
  %c2a16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %c2d16, i1 false)
  %c2_acc_x = add <16 x i16> %c2_acc, %c2a16
  %c2in = add i32 %c2i, 16
  %c2xc = icmp slt i32 %c2in, %bw
  br i1 %c2xc, label %f2_xl, label %f2_ye
f2_ye:
  %c2jn = add i32 %c2j, 1
  %c2yc = icmp slt i32 %c2jn, %bh
  br i1 %c2yc, label %f2_yl, label %f2_done
f2_done:
  %c2_acc32 = zext <16 x i16> %c2_acc_x to <16 x i32>
  %c2sum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %c2_acc32)
  %c2sum_r = add i32 %c2sum, 2
  %c2sum_q = lshr i32 %c2sum_r, 2
  ret i32 %c2sum_q

sc_entry:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %rh, 1
  %any_h = or i1 %is_hx, %is_hy
  %big = icmp sge i32 %bw, 16
  %st = select i1 %big, i32 2, i32 1
  br label %yl
yl:
  %j = phi i32 [ 0, %sc_entry ], [ %jn, %ye ]
  %sad_y = phi i32 [ 0, %sc_entry ], [ %sad_x, %ye ]
  %sy = add i32 %y, %j
  %ry_g = add i32 %sy, %y0
  %ry0 = add i32 %ry_g, %iy
  %ry = call i32 @qt_clamp(i32 %ry0, i32 0, i32 %hm1)
  %srow = mul i32 %sy, %w
  %rrow = mul i32 %ry, %w
  %lrow = mul i32 %j, %bw
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl_e ]
  %sad_c = phi i32 [ %sad_y, %yl ], [ %sad_x, %xl_e ]
  %sx = add i32 %x, %i
  %rx0 = add i32 %sx, %ix
  %si = add i32 %srow, %sx
  %li = add i32 %lrow, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %si
  %pl = getelementptr inbounds i8, ptr %lbuf, i32 %li
  %sb = load i8, ptr %ps, align 1
  %lb = load i8, ptr %pl, align 1
  %sv = zext i8 %sb to i32
  %lv = zext i8 %lb to i32
  br i1 %any_h, label %half_p, label %int_p
int_p:
  %rx = call i32 @qt_clamp(i32 %rx0, i32 0, i32 %wm1)
  %ri = add i32 %rrow, %rx
  %pr = getelementptr inbounds i8, ptr %gold, i32 %ri
  %rb = load i8, ptr %pr, align 1
  %rv0 = zext i8 %rb to i32
  br label %xl_e
half_p:
  %rv_h = call i32 @qt_sample_hp(ptr %gold, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0, i32 %fx, i32 %fy)
  br label %xl_e
xl_e:
  %gv = phi i32 [ %rv0, %int_p ], [ %rv_h, %half_p ]
  %sum_lg = add i32 %lv, %gv
  %sum_r = add i32 %sum_lg, 1
  %comp = lshr i32 %sum_r, 1
  %df = sub i32 %sv, %comp
  %adf = call i32 @qt_abs(i32 %df)
  %sad_x = add i32 %sad_c, %adf
  %in = add i32 %i, %st
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  %sad_h = lshr i32 %sad_x, 1
  %sad_out = select i1 %big, i32 %sad_h, i32 %sad_x
  ret i32 %sad_out
}

; Zero-copy fused Joint Compound SSE: sum (src - ((lbuf + gold(mv1) + 1) >> 1))^2 (zero gbuf, u16-square SSE)
define internal i32 @qt_mc_sse_comp(
    ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy) {
entry:
  %ix = ashr i32 %mvx, 2
  %iy = ashr i32 %mvy, 2
  %fx = and i32 %mvx, 3
  %fy = and i32 %mvy, 3
  %is_hx = icmp ne i32 %fx, 0
  %is_hy = icmp ne i32 %fy, 0
  %bw_ge16 = icmp sge i32 %bw, 16
  %bw_le64 = icmp sle i32 %bw, 64
  %bh_le64 = icmp sle i32 %bh, 64
  %bw_rem = and i32 %bw, 15
  %bw_m16 = icmp eq i32 %bw_rem, 0
  %sz0 = and i1 %bw_ge16, %bw_le64
  %sz1 = and i1 %sz0, %bh_le64
  %sz_ok = and i1 %sz1, %bw_m16
  br i1 %sz_ok, label %chk_b, label %sc_entry

chk_b:
  %x_s0 = add i32 %x, %ix
  %x_e0 = add i32 %x_s0, %bw
  %y_s0 = add i32 %y, %y0
  %y_s1 = add i32 %y_s0, %iy
  %y_e0 = add i32 %y_s1, %bh
  %x_lo_req = select i1 %is_hx, i32 2, i32 0
  %x_hi_pad = select i1 %is_hx, i32 3, i32 0
  %y_lo_req = select i1 %is_hy, i32 2, i32 0
  %y_hi_pad = select i1 %is_hy, i32 3, i32 0
  %x_e_pad = add i32 %x_e0, %x_hi_pad
  %y_e_pad = add i32 %y_e0, %y_hi_pad
  %x_lo_ok = icmp sge i32 %x_s0, %x_lo_req
  %x_hi_ok = icmp sle i32 %x_e_pad, %w
  %y_lo_ok = icmp sge i32 %y_s1, %y_lo_req
  %y_hi_ok = icmp sle i32 %y_e_pad, %rh
  %x_ok = and i1 %x_lo_ok, %x_hi_ok
  %y_ok = and i1 %y_lo_ok, %y_hi_ok
  %in_ok = and i1 %x_ok, %y_ok
  br i1 %in_ok, label %disp, label %sc_entry

disp:
  %both = and i1 %is_hx, %is_hy
  br i1 %both, label %f2d, label %d1
d1:
  br i1 %is_hx, label %f1h_init, label %d2
d2:
  br i1 %is_hy, label %f1v_init, label %fint_y

fint_y:
  %ij = phi i32 [ 0, %d2 ], [ %ijn, %fint_ye ]
  %i_acc_y = phi <16 x i32> [ zeroinitializer, %d2 ], [ %i_acc_x, %fint_ye ]
  %isy = add i32 %y, %ij
  %isrow = mul i32 %isy, %w
  %isb = add i32 %isrow, %x
  %iry = add i32 %y_s1, %ij
  %irrow = mul i32 %iry, %w
  %irb = add i32 %irrow, %x_s0
  %ilb = mul i32 %ij, %bw
  br label %fint_x
fint_x:
  %ii = phi i32 [ 0, %fint_y ], [ %iin, %fint_x ]
  %i_acc = phi <16 x i32> [ %i_acc_y, %fint_y ], [ %i_acc_x, %fint_x ]
  %isi = add i32 %isb, %ii
  %iri = add i32 %irb, %ii
  %ili = add i32 %ilb, %ii
  %ips = getelementptr inbounds i8, ptr %src, i32 %isi
  %ipl = getelementptr inbounds i8, ptr %lbuf, i32 %ili
  %ipg = getelementptr inbounds i8, ptr %gold, i32 %iri
  %is8 = load <16 x i8>, ptr %ips, align 1
  %il8 = load <16 x i8>, ptr %ipl, align 1
  %ig8 = load <16 x i8>, ptr %ipg, align 1
  %is16 = zext <16 x i8> %is8 to <16 x i16>
  %il16 = zext <16 x i8> %il8 to <16 x i16>
  %ig16 = zext <16 x i8> %ig8 to <16 x i16>
  %ilg = add <16 x i16> %il16, %ig16
  %ilgr = add <16 x i16> %ilg, splat (i16 1)
  %ic16 = lshr <16 x i16> %ilgr, splat (i16 1)
  %id16 = sub <16 x i16> %is16, %ic16
  %ia16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %id16, i1 false)
  %isq16 = mul <16 x i16> %ia16, %ia16
  %isq32 = zext <16 x i16> %isq16 to <16 x i32>
  %i_acc_x = add <16 x i32> %i_acc, %isq32
  %iin = add i32 %ii, 16
  %ixc = icmp slt i32 %iin, %bw
  br i1 %ixc, label %fint_x, label %fint_ye
fint_ye:
  %ijn = add i32 %ij, 1
  %iyc = icmp slt i32 %ijn, %bh
  br i1 %iyc, label %fint_y, label %fint_done
fint_done:
  %isum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %i_acc_x)
  ret i32 %isum

f1h_init:
  %h_waf = call <16 x i16> @qt_w6_splat_af(i32 %fx)
  %h_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fx)
  %h_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fx)
  %h_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fx)
  br label %f1h_y
f1h_y:
  %hj = phi i32 [ 0, %f1h_init ], [ %hjn, %f1h_ye ]
  %h_acc_y = phi <16 x i32> [ zeroinitializer, %f1h_init ], [ %h_acc_x, %f1h_ye ]
  %h_ry = add i32 %y_s1, %hj
  %h_rrow = mul i32 %h_ry, %w
  %h_pbase = add i32 %h_rrow, %x_s0
  %h_sy = add i32 %y, %hj
  %h_srow = mul i32 %h_sy, %w
  %h_sbase = add i32 %h_srow, %x
  %h_lbase = mul i32 %hj, %bw
  br label %f1h_x
f1h_x:
  %hi = phi i32 [ 0, %f1h_y ], [ %hin, %f1h_x ]
  %h_acc = phi <16 x i32> [ %h_acc_y, %f1h_y ], [ %h_acc_x, %f1h_x ]
  %h_pi = add i32 %h_pbase, %hi
  %h_m2 = sub i32 %h_pi, 2
  %h_m1 = sub i32 %h_pi, 1
  %hp1 = add i32 %h_pi, 1
  %hp2 = add i32 %h_pi, 2
  %hp3 = add i32 %h_pi, 3
  %hp_0 = getelementptr inbounds i8, ptr %gold, i32 %h_m2
  %hp_1 = getelementptr inbounds i8, ptr %gold, i32 %h_m1
  %hp_2 = getelementptr inbounds i8, ptr %gold, i32 %h_pi
  %hp_3 = getelementptr inbounds i8, ptr %gold, i32 %hp1
  %hp_4 = getelementptr inbounds i8, ptr %gold, i32 %hp2
  %hp_5 = getelementptr inbounds i8, ptr %gold, i32 %hp3
  %hb0 = load <16 x i8>, ptr %hp_0, align 1
  %hb1 = load <16 x i8>, ptr %hp_1, align 1
  %hb2 = load <16 x i8>, ptr %hp_2, align 1
  %hb3 = load <16 x i8>, ptr %hp_3, align 1
  %hb4 = load <16 x i8>, ptr %hp_4, align 1
  %hb5 = load <16 x i8>, ptr %hp_5, align 1
  %hv0 = zext <16 x i8> %hb0 to <16 x i16>
  %hv1 = zext <16 x i8> %hb1 to <16 x i16>
  %hv2 = zext <16 x i8> %hb2 to <16 x i16>
  %hv3 = zext <16 x i8> %hb3 to <16 x i16>
  %hv4 = zext <16 x i8> %hb4 to <16 x i16>
  %hv5 = zext <16 x i8> %hb5 to <16 x i16>
  %ho16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %hv0, <16 x i16> %hv1, <16 x i16> %hv2, <16 x i16> %hv3, <16 x i16> %hv4, <16 x i16> %hv5, <16 x i16> %h_waf, <16 x i16> %h_wbe, <16 x i16> %h_wc, <16 x i16> %h_wd)
  %hp0c = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %ho16, <16 x i16> zeroinitializer)
  %hg16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %hp0c, <16 x i16> splat (i16 255))
  %h_si = add i32 %h_sbase, %hi
  %h_li = add i32 %h_lbase, %hi
  %h_sp = getelementptr inbounds i8, ptr %src, i32 %h_si
  %h_lp = getelementptr inbounds i8, ptr %lbuf, i32 %h_li
  %hs8 = load <16 x i8>, ptr %h_sp, align 1
  %hl8 = load <16 x i8>, ptr %h_lp, align 1
  %hs16 = zext <16 x i8> %hs8 to <16 x i16>
  %hl16 = zext <16 x i8> %hl8 to <16 x i16>
  %hlg = add <16 x i16> %hl16, %hg16
  %hlgr = add <16 x i16> %hlg, splat (i16 1)
  %hc16 = lshr <16 x i16> %hlgr, splat (i16 1)
  %hd16 = sub <16 x i16> %hs16, %hc16
  %ha16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %hd16, i1 false)
  %hsq16 = mul <16 x i16> %ha16, %ha16
  %hsq32 = zext <16 x i16> %hsq16 to <16 x i32>
  %h_acc_x = add <16 x i32> %h_acc, %hsq32
  %hin = add i32 %hi, 16
  %hxc = icmp slt i32 %hin, %bw
  br i1 %hxc, label %f1h_x, label %f1h_ye
f1h_ye:
  %hjn = add i32 %hj, 1
  %hyc = icmp slt i32 %hjn, %bh
  br i1 %hyc, label %f1h_y, label %f1h_done
f1h_done:
  %hsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %h_acc_x)
  ret i32 %hsum

f1v_init:
  %v_waf = call <16 x i16> @qt_w6_splat_af(i32 %fy)
  %v_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fy)
  %v_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fy)
  %v_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fy)
  br label %f1v_y
f1v_y:
  %vj = phi i32 [ 0, %f1v_init ], [ %vjn, %f1v_ye ]
  %v_acc_y = phi <16 x i32> [ zeroinitializer, %f1v_init ], [ %v_acc_x, %f1v_ye ]
  %v_ry = add i32 %y_s1, %vj
  %v_ym2 = sub i32 %v_ry, 2
  %v_ym1 = sub i32 %v_ry, 1
  %v_yp1 = add i32 %v_ry, 1
  %v_yp2 = add i32 %v_ry, 2
  %v_yp3 = add i32 %v_ry, 3
  %vr0 = mul i32 %v_ym2, %w
  %vr1 = mul i32 %v_ym1, %w
  %vr2 = mul i32 %v_ry,  %w
  %vr3 = mul i32 %v_yp1, %w
  %vr4 = mul i32 %v_yp2, %w
  %vr5 = mul i32 %v_yp3, %w
  %vb0 = add i32 %vr0, %x_s0
  %vb1 = add i32 %vr1, %x_s0
  %vb2 = add i32 %vr2, %x_s0
  %vb3 = add i32 %vr3, %x_s0
  %vb4 = add i32 %vr4, %x_s0
  %vb5 = add i32 %vr5, %x_s0
  %v_sy = add i32 %y, %vj
  %v_srow = mul i32 %v_sy, %w
  %v_sbase = add i32 %v_srow, %x
  %v_lbase = mul i32 %vj, %bw
  br label %f1v_x
f1v_x:
  %vi = phi i32 [ 0, %f1v_y ], [ %vin, %f1v_x ]
  %v_acc = phi <16 x i32> [ %v_acc_y, %f1v_y ], [ %v_acc_x, %f1v_x ]
  %vi0 = add i32 %vb0, %vi
  %vi1 = add i32 %vb1, %vi
  %vi2 = add i32 %vb2, %vi
  %vi3 = add i32 %vb3, %vi
  %vi4 = add i32 %vb4, %vi
  %vi5 = add i32 %vb5, %vi
  %vp0 = getelementptr inbounds i8, ptr %gold, i32 %vi0
  %vp1 = getelementptr inbounds i8, ptr %gold, i32 %vi1
  %vp2 = getelementptr inbounds i8, ptr %gold, i32 %vi2
  %vp3 = getelementptr inbounds i8, ptr %gold, i32 %vi3
  %vp4 = getelementptr inbounds i8, ptr %gold, i32 %vi4
  %vp5 = getelementptr inbounds i8, ptr %gold, i32 %vi5
  %vld0 = load <16 x i8>, ptr %vp0, align 1
  %vld1 = load <16 x i8>, ptr %vp1, align 1
  %vld2 = load <16 x i8>, ptr %vp2, align 1
  %vld3 = load <16 x i8>, ptr %vp3, align 1
  %vld4 = load <16 x i8>, ptr %vp4, align 1
  %vld5 = load <16 x i8>, ptr %vp5, align 1
  %vv0 = zext <16 x i8> %vld0 to <16 x i16>
  %vv1 = zext <16 x i8> %vld1 to <16 x i16>
  %vv2 = zext <16 x i8> %vld2 to <16 x i16>
  %vv3 = zext <16 x i8> %vld3 to <16 x i16>
  %vv4 = zext <16 x i8> %vld4 to <16 x i16>
  %vv5 = zext <16 x i8> %vld5 to <16 x i16>
  %vo16 = call <16 x i16> @qt_w6_v16_w(<16 x i16> %vv0, <16 x i16> %vv1, <16 x i16> %vv2, <16 x i16> %vv3, <16 x i16> %vv4, <16 x i16> %vv5, <16 x i16> %v_waf, <16 x i16> %v_wbe, <16 x i16> %v_wc, <16 x i16> %v_wd)
  %vp0c = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vo16, <16 x i16> zeroinitializer)
  %vg16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %vp0c, <16 x i16> splat (i16 255))
  %v_si = add i32 %v_sbase, %vi
  %v_li = add i32 %v_lbase, %vi
  %v_sp = getelementptr inbounds i8, ptr %src, i32 %v_si
  %v_lp = getelementptr inbounds i8, ptr %lbuf, i32 %v_li
  %vs8 = load <16 x i8>, ptr %v_sp, align 1
  %vl8 = load <16 x i8>, ptr %v_lp, align 1
  %vs16 = zext <16 x i8> %vs8 to <16 x i16>
  %vl16 = zext <16 x i8> %vl8 to <16 x i16>
  %vlg = add <16 x i16> %vl16, %vg16
  %vlgr = add <16 x i16> %vlg, splat (i16 1)
  %vc16 = lshr <16 x i16> %vlgr, splat (i16 1)
  %vd16 = sub <16 x i16> %vs16, %vc16
  %va16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd16, i1 false)
  %vsq16 = mul <16 x i16> %va16, %va16
  %vsq32 = zext <16 x i16> %vsq16 to <16 x i32>
  %v_acc_x = add <16 x i32> %v_acc, %vsq32
  %vin = add i32 %vi, 16
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %f1v_x, label %f1v_ye
f1v_ye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %f1v_y, label %f1v_done
f1v_done:
  %vsum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %v_acc_x)
  ret i32 %vsum

f2d:
  %tmp = alloca [4416 x i16], align 16
  %nh = add i32 %bh, 5
  %y_h0 = sub i32 %y_s1, 2
  call void @qt_mc_h6_strip(ptr %gold, ptr %tmp, i32 %w, i32 %x_s0, i32 %y_h0, i32 %bw, i32 %nh, i32 %fx)
  %c2_waf = call <16 x i16> @qt_w6_splat_af(i32 %fy)
  %c2_wbe = call <16 x i16> @qt_w6_splat_be(i32 %fy)
  %c2_wc  = call <16 x i16> @qt_w6_splat_c(i32 %fy)
  %c2_wd  = call <16 x i16> @qt_w6_splat_d(i32 %fy)
  br label %f2_yl
f2_yl:
  %c2j = phi i32 [ 0, %f2d ], [ %c2jn, %f2_ye ]
  %c2_acc_y = phi <16 x i32> [ zeroinitializer, %f2d ], [ %c2_acc_x, %f2_ye ]
  %c2sy = add i32 %y, %c2j
  %c2srow = mul i32 %c2sy, %w
  %c2sb = add i32 %c2srow, %x
  %c2tb0 = mul i32 %c2j, %bw
  %c2tb1 = add i32 %c2tb0, %bw
  %c2tb2 = add i32 %c2tb1, %bw
  %c2tb3 = add i32 %c2tb2, %bw
  %c2tb4 = add i32 %c2tb3, %bw
  %c2tb5 = add i32 %c2tb4, %bw
  br label %f2_xl
f2_xl:
  %c2i = phi i32 [ 0, %f2_yl ], [ %c2in, %f2_xl ]
  %c2_acc = phi <16 x i32> [ %c2_acc_y, %f2_yl ], [ %c2_acc_x, %f2_xl ]
  %c2i0 = add i32 %c2tb0, %c2i
  %c2i1 = add i32 %c2tb1, %c2i
  %c2i2 = add i32 %c2tb2, %c2i
  %c2i3 = add i32 %c2tb3, %c2i
  %c2i4 = add i32 %c2tb4, %c2i
  %c2i5 = add i32 %c2tb5, %c2i
  %c2tp0 = getelementptr inbounds i16, ptr %tmp, i32 %c2i0
  %c2tp1 = getelementptr inbounds i16, ptr %tmp, i32 %c2i1
  %c2tp2 = getelementptr inbounds i16, ptr %tmp, i32 %c2i2
  %c2tp3 = getelementptr inbounds i16, ptr %tmp, i32 %c2i3
  %c2tp4 = getelementptr inbounds i16, ptr %tmp, i32 %c2i4
  %c2tp5 = getelementptr inbounds i16, ptr %tmp, i32 %c2i5
  %c2tv0 = load <16 x i16>, ptr %c2tp0, align 2
  %c2tv1 = load <16 x i16>, ptr %c2tp1, align 2
  %c2tv2 = load <16 x i16>, ptr %c2tp2, align 2
  %c2tv3 = load <16 x i16>, ptr %c2tp3, align 2
  %c2tv4 = load <16 x i16>, ptr %c2tp4, align 2
  %c2tv5 = load <16 x i16>, ptr %c2tp5, align 2
  %c2vo = call <16 x i16> @qt_w6_v16_w(<16 x i16> %c2tv0, <16 x i16> %c2tv1, <16 x i16> %c2tv2, <16 x i16> %c2tv3, <16 x i16> %c2tv4, <16 x i16> %c2tv5, <16 x i16> %c2_waf, <16 x i16> %c2_wbe, <16 x i16> %c2_wc, <16 x i16> %c2_wd)
  %c2g0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %c2vo, <16 x i16> zeroinitializer)
  %c2g16 = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %c2g0, <16 x i16> splat (i16 255))
  %c2si = add i32 %c2sb, %c2i
  %c2ps = getelementptr inbounds i8, ptr %src, i32 %c2si
  %c2pl = getelementptr inbounds i8, ptr %lbuf, i32 %c2i0
  %c2s8 = load <16 x i8>, ptr %c2ps, align 1
  %c2l8 = load <16 x i8>, ptr %c2pl, align 1
  %c2s16 = zext <16 x i8> %c2s8 to <16 x i16>
  %c2l16 = zext <16 x i8> %c2l8 to <16 x i16>
  %c2lg = add <16 x i16> %c2l16, %c2g16
  %c2lgr = add <16 x i16> %c2lg, splat (i16 1)
  %c2c16 = lshr <16 x i16> %c2lgr, splat (i16 1)
  %c2d16 = sub <16 x i16> %c2s16, %c2c16
  %c2a16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %c2d16, i1 false)
  %c2sq16 = mul <16 x i16> %c2a16, %c2a16
  %c2sq32 = zext <16 x i16> %c2sq16 to <16 x i32>
  %c2_acc_x = add <16 x i32> %c2_acc, %c2sq32
  %c2in = add i32 %c2i, 16
  %c2xc = icmp slt i32 %c2in, %bw
  br i1 %c2xc, label %f2_xl, label %f2_ye
f2_ye:
  %c2jn = add i32 %c2j, 1
  %c2yc = icmp slt i32 %c2jn, %bh
  br i1 %c2yc, label %f2_yl, label %f2_done
f2_done:
  %c2sum = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %c2_acc_x)
  ret i32 %c2sum

sc_entry:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %rh, 1
  %any_h = or i1 %is_hx, %is_hy
  br label %yl
yl:
  %j = phi i32 [ 0, %sc_entry ], [ %jn, %ye ]
  %sse_y = phi i32 [ 0, %sc_entry ], [ %sse_x, %ye ]
  %sy = add i32 %y, %j
  %ry_g = add i32 %sy, %y0
  %ry0 = add i32 %ry_g, %iy
  %ry = call i32 @qt_clamp(i32 %ry0, i32 0, i32 %hm1)
  %srow = mul i32 %sy, %w
  %rrow = mul i32 %ry, %w
  %lrow = mul i32 %j, %bw
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl_e ]
  %sse_c = phi i32 [ %sse_y, %yl ], [ %sse_x, %xl_e ]
  %sx = add i32 %x, %i
  %rx0 = add i32 %sx, %ix
  %si = add i32 %srow, %sx
  %li = add i32 %lrow, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %si
  %pl = getelementptr inbounds i8, ptr %lbuf, i32 %li
  %sb = load i8, ptr %ps, align 1
  %lb = load i8, ptr %pl, align 1
  %sv = zext i8 %sb to i32
  %lv = zext i8 %lb to i32
  br i1 %any_h, label %half_p, label %int_p
int_p:
  %rx = call i32 @qt_clamp(i32 %rx0, i32 0, i32 %wm1)
  %ri = add i32 %rrow, %rx
  %pr = getelementptr inbounds i8, ptr %gold, i32 %ri
  %rb = load i8, ptr %pr, align 1
  %rv0 = zext i8 %rb to i32
  br label %xl_e
half_p:
  %rv_h = call i32 @qt_sample_hp(ptr %gold, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0, i32 %fx, i32 %fy)
  br label %xl_e
xl_e:
  %gv = phi i32 [ %rv0, %int_p ], [ %rv_h, %half_p ]
  %sum_lg = add i32 %lv, %gv
  %sum_r = add i32 %sum_lg, 1
  %comp = lshr i32 %sum_r, 1
  %df = sub i32 %sv, %comp
  %sq = mul i32 %df, %df
  %sse_x = add i32 %sse_c, %sq
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret i32 %sse_x
}

; Joint Compound MV Refinement (step = 8, 4, 2, 1 qpel) minimizing |src - (lbuf + gold(mv1))/2| + mv_cost
define internal void @qt_me_refine_comp(
    ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %init_x, i32 %init_y, i32 %seed_x, i32 %seed_y, i32 %lam,
    ptr %out_mvx, ptr %out_mvy) {
entry:
  %si_r = call i32 @qt_mc_sad_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %init_x, i32 %init_y)
  %ci = call i32 @qt_mv_cost(i32 %init_x, i32 %init_y, i32 %seed_x, i32 %seed_y, i32 %lam)
  %is = add i32 %si_r, %ci
  br label %step_l
step_l:
  %step = phi i32 [ 32, %entry ], [ %step_n, %step_l ]
  %bx = phi i32 [ %init_x, %entry ], [ %bx4, %step_l ]
  %by = phi i32 [ %init_y, %entry ], [ %by4, %step_l ]
  %bs = phi i32 [ %is, %entry ], [ %bs4, %step_l ]
  %x_l0 = sub i32 %bx, %step
  %x_l = call i32 @qt_clamp(i32 %x_l0, i32 -512, i32 512)
  %sl_r = call i32 @qt_mc_sad_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_l, i32 %by)
  %cl = call i32 @qt_mv_cost(i32 %x_l, i32 %by, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sl = add i32 %sl_r, %cl
  %bl = icmp slt i32 %sl, %bs
  %bx1 = select i1 %bl, i32 %x_l, i32 %bx
  %by1 = select i1 %bl, i32 %by, i32 %by
  %bs1 = select i1 %bl, i32 %sl, i32 %bs

  %x_r0 = add i32 %bx, %step
  %x_r = call i32 @qt_clamp(i32 %x_r0, i32 -512, i32 512)
  %sr_r = call i32 @qt_mc_sad_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x_r, i32 %by)
  %cr = call i32 @qt_mv_cost(i32 %x_r, i32 %by, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sr = add i32 %sr_r, %cr
  %br_c = icmp slt i32 %sr, %bs1
  %bx2 = select i1 %br_c, i32 %x_r, i32 %bx1
  %by2 = select i1 %br_c, i32 %by, i32 %by1
  %bs2 = select i1 %br_c, i32 %sr, i32 %bs1

  %y_u0 = sub i32 %by, %step
  %y_u = call i32 @qt_clamp(i32 %y_u0, i32 -512, i32 512)
  %su_r = call i32 @qt_mc_sad_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx2, i32 %y_u)
  %cu = call i32 @qt_mv_cost(i32 %bx2, i32 %y_u, i32 %seed_x, i32 %seed_y, i32 %lam)
  %su = add i32 %su_r, %cu
  %bu = icmp slt i32 %su, %bs2
  %bx3 = select i1 %bu, i32 %bx2, i32 %bx2
  %by3 = select i1 %bu, i32 %y_u, i32 %by2
  %bs3 = select i1 %bu, i32 %su, i32 %bs2

  %y_d0 = add i32 %by, %step
  %y_d = call i32 @qt_clamp(i32 %y_d0, i32 -512, i32 512)
  %sd_r = call i32 @qt_mc_sad_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx2, i32 %y_d)
  %cd = call i32 @qt_mv_cost(i32 %bx2, i32 %y_d, i32 %seed_x, i32 %seed_y, i32 %lam)
  %sd = add i32 %sd_r, %cd
  %bd = icmp slt i32 %sd, %bs3
  %bx4 = select i1 %bd, i32 %bx2, i32 %bx3
  %by4 = select i1 %bd, i32 %y_d, i32 %by3
  %bs4 = select i1 %bd, i32 %sd, i32 %bs3

  %step_n = lshr i32 %step, 1
  %cont = icmp sgt i32 %step_n, 0
  br i1 %cont, label %step_l, label %done
done:
  %do_csse = icmp sge i32 %bw, 16
  br i1 %do_csse, label %csse_go, label %csse_ret
csse_go:
  %clam = shl i32 %lam, 6
  %c0_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %bx4, i32 %by4)
  %c0_c = call i32 @qt_mv_cost(i32 %bx4, i32 %by4, i32 %seed_x, i32 %seed_y, i32 %clam)
  %c0 = add i32 %c0_r, %c0_c
  %cxl0 = sub i32 %bx4, 1
  %cxl = call i32 @qt_clamp(i32 %cxl0, i32 -512, i32 512)
  %cl_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %cxl, i32 %by4)
  %cl_c = call i32 @qt_mv_cost(i32 %cxl, i32 %by4, i32 %seed_x, i32 %seed_y, i32 %clam)
  %cl_v = add i32 %cl_r, %cl_c
  %cbl = icmp slt i32 %cl_v, %c0
  %cx1 = select i1 %cbl, i32 %cxl, i32 %bx4
  %cy1 = select i1 %cbl, i32 %by4, i32 %by4
  %cs1 = select i1 %cbl, i32 %cl_v, i32 %c0
  %cxr0 = add i32 %bx4, 1
  %cxr = call i32 @qt_clamp(i32 %cxr0, i32 -512, i32 512)
  %cr_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %cxr, i32 %by4)
  %cr_c = call i32 @qt_mv_cost(i32 %cxr, i32 %by4, i32 %seed_x, i32 %seed_y, i32 %clam)
  %cr_v = add i32 %cr_r, %cr_c
  %cbr = icmp slt i32 %cr_v, %cs1
  %cx2 = select i1 %cbr, i32 %cxr, i32 %cx1
  %cy2 = select i1 %cbr, i32 %by4, i32 %cy1
  %cs2 = select i1 %cbr, i32 %cr_v, i32 %cs1
  %cyu0 = sub i32 %by4, 1
  %cyu = call i32 @qt_clamp(i32 %cyu0, i32 -512, i32 512)
  %cu_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %cx2, i32 %cyu)
  %cu_c = call i32 @qt_mv_cost(i32 %cx2, i32 %cyu, i32 %seed_x, i32 %seed_y, i32 %clam)
  %cu_v = add i32 %cu_r, %cu_c
  %cbu = icmp slt i32 %cu_v, %cs2
  %cx3 = select i1 %cbu, i32 %cx2, i32 %cx2
  %cy3 = select i1 %cbu, i32 %cyu, i32 %cy2
  %cs3 = select i1 %cbu, i32 %cu_v, i32 %cs2
  %cyd0 = add i32 %by4, 1
  %cyd = call i32 @qt_clamp(i32 %cyd0, i32 -512, i32 512)
  %cd_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %cx2, i32 %cyd)
  %cd_c = call i32 @qt_mv_cost(i32 %cx2, i32 %cyd, i32 %seed_x, i32 %seed_y, i32 %clam)
  %cd_v = add i32 %cd_r, %cd_c
  %cbd = icmp slt i32 %cd_v, %cs3
  %cx4 = select i1 %cbd, i32 %cx2, i32 %cx3
  %cy4 = select i1 %cbd, i32 %cyd, i32 %cy3
  %cs4 = select i1 %cbd, i32 %cd_v, i32 %cs3
  ; Diagonal compound SSE polish
  %cul_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %cxl, i32 %cyu)
  %cul_c = call i32 @qt_mv_cost(i32 %cxl, i32 %cyu, i32 %seed_x, i32 %seed_y, i32 %clam)
  %cul_v = add i32 %cul_r, %cul_c
  %cbul = icmp slt i32 %cul_v, %cs4
  %cx5 = select i1 %cbul, i32 %cxl, i32 %cx4
  %cy5 = select i1 %cbul, i32 %cyu, i32 %cy4
  %cs5 = select i1 %cbul, i32 %cul_v, i32 %cs4
  %cur_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %cxr, i32 %cyu)
  %cur_c = call i32 @qt_mv_cost(i32 %cxr, i32 %cyu, i32 %seed_x, i32 %seed_y, i32 %clam)
  %cur_v = add i32 %cur_r, %cur_c
  %cbur = icmp slt i32 %cur_v, %cs5
  %cx6 = select i1 %cbur, i32 %cxr, i32 %cx5
  %cy6 = select i1 %cbur, i32 %cyu, i32 %cy5
  %cs6 = select i1 %cbur, i32 %cur_v, i32 %cs5
  %cdl_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %cxl, i32 %cyd)
  %cdl_c = call i32 @qt_mv_cost(i32 %cxl, i32 %cyd, i32 %seed_x, i32 %seed_y, i32 %clam)
  %cdl_v = add i32 %cdl_r, %cdl_c
  %cbdl = icmp slt i32 %cdl_v, %cs6
  %cx7 = select i1 %cbdl, i32 %cxl, i32 %cx6
  %cy7 = select i1 %cbdl, i32 %cyd, i32 %cy6
  %cs7 = select i1 %cbdl, i32 %cdl_v, i32 %cs6
  %cdr_r = call i32 @qt_mc_sse_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %cxr, i32 %cyd)
  %cdr_c = call i32 @qt_mv_cost(i32 %cxr, i32 %cyd, i32 %seed_x, i32 %seed_y, i32 %clam)
  %cdr_v = add i32 %cdr_r, %cdr_c
  %cbdr = icmp slt i32 %cdr_v, %cs7
  %cx8 = select i1 %cbdr, i32 %cxr, i32 %cx7
  %cy8 = select i1 %cbdr, i32 %cyd, i32 %cy7
  br label %csse_ret
csse_ret:
  %fx_c = phi i32 [ %bx4, %done ], [ %cx8, %csse_go ]
  %fy_c = phi i32 [ %by4, %done ], [ %cy8, %csse_go ]
  store i32 %fx_c, ptr %out_mvx, align 4
  store i32 %fy_c, ptr %out_mvy, align 4
  ret void
}

define internal void @qt_mc_copy(ptr %prev, ptr %dst, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy) {
entry:
  %z1 = icmp eq i32 %mvx, 0
  %z2 = icmp eq i32 %mvy, 0
  %is0 = and i1 %z1, %z2
  br i1 %is0, label %copy0_init, label %go
copy0_init:
  %same_p = icmp eq ptr %prev, %dst
  %y0_z = icmp eq i32 %y0, 0
  %skip0 = and i1 %same_p, %y0_z
  br i1 %skip0, label %done, label %copy0_y
copy0_y:
  %cj = phi i32 [ 0, %copy0_init ], [ %cjn, %copy0_y ]
  %cy = add i32 %y, %cj
  %cpy = add i32 %cy, %y0
  %crow_d = mul i32 %cy, %w
  %crow_s = mul i32 %cpy, %w
  %ci_d = add i32 %crow_d, %x
  %ci_s = add i32 %crow_s, %x
  %csp = getelementptr inbounds i8, ptr %prev, i32 %ci_s
  %cdp = getelementptr inbounds i8, ptr %dst, i32 %ci_d
  %bw64 = zext i32 %bw to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cdp, ptr align 1 %csp, i64 %bw64, i1 false)
  %cjn = add i32 %cj, 1
  %cyc = icmp slt i32 %cjn, %bh
  br i1 %cyc, label %copy0_y, label %done
go:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %rh, 1
  %ix = ashr i32 %mvx, 2
  %iy = ashr i32 %mvy, 2
  %fx = and i32 %mvx, 3
  %fy = and i32 %mvy, 3
  %is_hx = icmp ne i32 %fx, 0
  %is_hy = icmp ne i32 %fy, 0
  %any_h = or i1 %is_hx, %is_hy
  ; Fast path: interior integer-pel MV -> single row memcpy per scanline (zero per-pixel clamp!)
  %x_s0 = add i32 %x, %ix
  %x_e0 = add i32 %x_s0, %bw
  %xin_lo = icmp sge i32 %x_s0, 0
  %xin_hi = icmp sle i32 %x_e0, %w
  %xin_ok = and i1 %xin_lo, %xin_hi
  %not_h = xor i1 %any_h, true
  %fast_int = and i1 %not_h, %xin_ok
  br i1 %fast_int, label %fint_y, label %chk_sep2d
chk_sep2d:
  ; Fast path: interior 2D separable sub-pel MC (bw,bh <= 64) -> 3x fewer 6-tap filters & zero clamps!
  %both_h = and i1 %is_hx, %is_hy
  %bw_ok = icmp sle i32 %bw, 64
  %bh_ok = icmp sle i32 %bh, 64
  %sz_ok = and i1 %bw_ok, %bh_ok
  %x_m2 = icmp sge i32 %x_s0, 2
  %x_p3 = add i32 %x_e0, 3
  %x_hi3 = icmp sle i32 %x_p3, %w
  %y_s0 = add i32 %y, %y0
  %y_s1 = add i32 %y_s0, %iy
  %y_m2 = icmp sge i32 %y_s1, 2
  %y_e0 = add i32 %y_s1, %bh
  %y_p3 = add i32 %y_e0, 3
  %y_hi3 = icmp sle i32 %y_p3, %rh
  %in_x = and i1 %x_m2, %x_hi3
  %in_y = and i1 %y_m2, %y_hi3
  %in_xy = and i1 %in_x, %in_y
  %s2d_0 = and i1 %both_h, %sz_ok
  %s2d_ok = and i1 %s2d_0, %in_xy
  br i1 %s2d_ok, label %sep2d_init, label %chk_sep1d_h
chk_sep1d_h:
  %not_hy = xor i1 %is_hy, true
  %only_hx = and i1 %is_hx, %not_hy
  %y_in0 = icmp sge i32 %y_s1, 0
  %y_in1 = icmp sle i32 %y_e0, %rh
  %yin_ok = and i1 %y_in0, %y_in1
  %s1h_0 = and i1 %only_hx, %in_x
  %s1h_ok = and i1 %s1h_0, %yin_ok
  br i1 %s1h_ok, label %s1h_y, label %chk_sep1d_v
s1h_y:
  %shj = phi i32 [ 0, %chk_sep1d_h ], [ %shjn, %s1h_ye ]
  %sh_ry = add i32 %y_s1, %shj
  %sh_dy = add i32 %y, %shj
  %sh_rrow = mul i32 %sh_ry, %w
  %sh_drow = mul i32 %sh_dy, %w
  %sh_sbase = add i32 %sh_rrow, %x_s0
  %sh_dbase = add i32 %sh_drow, %x
  %sh_rem = and i32 %bw, 15
  %sh_v16 = icmp eq i32 %sh_rem, 0
  br i1 %sh_v16, label %s1h_xv, label %s1h_x
s1h_xv:
  %shvi = phi i32 [ 0, %s1h_y ], [ %shvin, %s1h_xv ]
  %shv_si = add i32 %sh_sbase, %shvi
  %shv_m2 = sub i32 %shv_si, 2
  %shv_m1 = sub i32 %shv_si, 1
  %shv_p1 = add i32 %shv_si, 1
  %shv_p2 = add i32 %shv_si, 2
  %shv_p3 = add i32 %shv_si, 3
  %shvp0 = getelementptr inbounds i8, ptr %prev, i32 %shv_m2
  %shvp1 = getelementptr inbounds i8, ptr %prev, i32 %shv_m1
  %shvp2 = getelementptr inbounds i8, ptr %prev, i32 %shv_si
  %shvp3 = getelementptr inbounds i8, ptr %prev, i32 %shv_p1
  %shvp4 = getelementptr inbounds i8, ptr %prev, i32 %shv_p2
  %shvp5 = getelementptr inbounds i8, ptr %prev, i32 %shv_p3
  %shvb0 = load <16 x i8>, ptr %shvp0, align 1
  %shvb1 = load <16 x i8>, ptr %shvp1, align 1
  %shvb2 = load <16 x i8>, ptr %shvp2, align 1
  %shvb3 = load <16 x i8>, ptr %shvp3, align 1
  %shvb4 = load <16 x i8>, ptr %shvp4, align 1
  %shvb5 = load <16 x i8>, ptr %shvp5, align 1
  %shvv0 = zext <16 x i8> %shvb0 to <16 x i16>
  %shvv1 = zext <16 x i8> %shvb1 to <16 x i16>
  %shvv2 = zext <16 x i8> %shvb2 to <16 x i16>
  %shvv3 = zext <16 x i8> %shvb3 to <16 x i16>
  %shvv4 = zext <16 x i8> %shvb4 to <16 x i16>
  %shvv5 = zext <16 x i8> %shvb5 to <16 x i16>
  %shv_o16 = call <16 x i16> @qt_w6_v16(<16 x i16> %shvv0, <16 x i16> %shvv1, <16 x i16> %shvv2, <16 x i16> %shvv3, <16 x i16> %shvv4, <16 x i16> %shvv5, i32 %fx)
  %shv_o8 = call <16 x i8> @qt_clamp255_v16(<16 x i16> %shv_o16)
  %shv_di = add i32 %sh_dbase, %shvi
  %shv_dp = getelementptr inbounds i8, ptr %dst, i32 %shv_di
  store <16 x i8> %shv_o8, ptr %shv_dp, align 1
  %shvin = add i32 %shvi, 16
  %shvxc = icmp slt i32 %shvin, %bw
  br i1 %shvxc, label %s1h_xv, label %s1h_ye
s1h_x:
  %shi = phi i32 [ 0, %s1h_y ], [ %shin, %s1h_x ]
  %sh_si = add i32 %sh_sbase, %shi
  %sh_m2 = sub i32 %sh_si, 2
  %sh_m1 = sub i32 %sh_si, 1
  %sh_p1 = add i32 %sh_si, 1
  %sh_p2 = add i32 %sh_si, 2
  %sh_p3 = add i32 %sh_si, 3
  %shp0 = getelementptr inbounds i8, ptr %prev, i32 %sh_m2
  %shp1 = getelementptr inbounds i8, ptr %prev, i32 %sh_m1
  %shp2 = getelementptr inbounds i8, ptr %prev, i32 %sh_si
  %shp3 = getelementptr inbounds i8, ptr %prev, i32 %sh_p1
  %shp4 = getelementptr inbounds i8, ptr %prev, i32 %sh_p2
  %shp5 = getelementptr inbounds i8, ptr %prev, i32 %sh_p3
  %shb0 = load i8, ptr %shp0, align 1
  %shb1 = load i8, ptr %shp1, align 1
  %shb2 = load i8, ptr %shp2, align 1
  %shb3 = load i8, ptr %shp3, align 1
  %shb4 = load i8, ptr %shp4, align 1
  %shb5 = load i8, ptr %shp5, align 1
  %shv0 = zext i8 %shb0 to i32
  %shv1 = zext i8 %shb1 to i32
  %shv2 = zext i8 %shb2 to i32
  %shv3 = zext i8 %shb3 to i32
  %shv4 = zext i8 %shb4 to i32
  %shv5 = zext i8 %shb5 to i32
  %sh_o32_0 = call i32 @qt_w6_p(i32 %shv0, i32 %shv1, i32 %shv2, i32 %shv3, i32 %shv4, i32 %shv5, i32 %fx)
  %sh_o32 = call i32 @qt_clamp255(i32 %sh_o32_0)
  %sh_o8 = trunc i32 %sh_o32 to i8
  %sh_di = add i32 %sh_dbase, %shi
  %sh_dp = getelementptr inbounds i8, ptr %dst, i32 %sh_di
  store i8 %sh_o8, ptr %sh_dp, align 1
  %shin = add i32 %shi, 1
  %shxc = icmp slt i32 %shin, %bw
  br i1 %shxc, label %s1h_x, label %s1h_ye
s1h_ye:
  %shjn = add i32 %shj, 1
  %shyc = icmp slt i32 %shjn, %bh
  br i1 %shyc, label %s1h_y, label %done
chk_sep1d_v:
  %not_hx = xor i1 %is_hx, true
  %only_hy = and i1 %is_hy, %not_hx
  %s1v_0 = and i1 %only_hy, %in_y
  %s1v_ok = and i1 %s1v_0, %xin_ok
  br i1 %s1v_ok, label %s1v_y, label %yl
s1v_y:
  %svj = phi i32 [ 0, %chk_sep1d_v ], [ %svjn, %s1v_ye ]
  %sv_ry = add i32 %y_s1, %svj
  %sv_dy = add i32 %y, %svj
  %sv_rrow = mul i32 %sv_ry, %w
  %sv_drow = mul i32 %sv_dy, %w
  %sv_sbase = add i32 %sv_rrow, %x_s0
  %sv_dbase = add i32 %sv_drow, %x
  %w2 = shl i32 %w, 1
  %w3 = add i32 %w2, %w
  %sv_rem = and i32 %bw, 15
  %sv_v16 = icmp eq i32 %sv_rem, 0
  br i1 %sv_v16, label %s1v_xv, label %s1v_x
s1v_xv:
  %svvi = phi i32 [ 0, %s1v_y ], [ %svvin, %s1v_xv ]
  %svv_si = add i32 %sv_sbase, %svvi
  %svv_m2 = sub i32 %svv_si, %w2
  %svv_m1 = sub i32 %svv_si, %w
  %svv_p1 = add i32 %svv_si, %w
  %svv_p2 = add i32 %svv_si, %w2
  %svv_p3 = add i32 %svv_si, %w3
  %svvp0 = getelementptr inbounds i8, ptr %prev, i32 %svv_m2
  %svvp1 = getelementptr inbounds i8, ptr %prev, i32 %svv_m1
  %svvp2 = getelementptr inbounds i8, ptr %prev, i32 %svv_si
  %svvp3 = getelementptr inbounds i8, ptr %prev, i32 %svv_p1
  %svvp4 = getelementptr inbounds i8, ptr %prev, i32 %svv_p2
  %svvp5 = getelementptr inbounds i8, ptr %prev, i32 %svv_p3
  %svvb0 = load <16 x i8>, ptr %svvp0, align 1
  %svvb1 = load <16 x i8>, ptr %svvp1, align 1
  %svvb2 = load <16 x i8>, ptr %svvp2, align 1
  %svvb3 = load <16 x i8>, ptr %svvp3, align 1
  %svvb4 = load <16 x i8>, ptr %svvp4, align 1
  %svvb5 = load <16 x i8>, ptr %svvp5, align 1
  %svvv0 = zext <16 x i8> %svvb0 to <16 x i16>
  %svvv1 = zext <16 x i8> %svvb1 to <16 x i16>
  %svvv2 = zext <16 x i8> %svvb2 to <16 x i16>
  %svvv3 = zext <16 x i8> %svvb3 to <16 x i16>
  %svvv4 = zext <16 x i8> %svvb4 to <16 x i16>
  %svvv5 = zext <16 x i8> %svvb5 to <16 x i16>
  %svv_o16 = call <16 x i16> @qt_w6_v16(<16 x i16> %svvv0, <16 x i16> %svvv1, <16 x i16> %svvv2, <16 x i16> %svvv3, <16 x i16> %svvv4, <16 x i16> %svvv5, i32 %fy)
  %svv_o8 = call <16 x i8> @qt_clamp255_v16(<16 x i16> %svv_o16)
  %svv_di = add i32 %sv_dbase, %svvi
  %svv_dp = getelementptr inbounds i8, ptr %dst, i32 %svv_di
  store <16 x i8> %svv_o8, ptr %svv_dp, align 1
  %svvin = add i32 %svvi, 16
  %svvxc = icmp slt i32 %svvin, %bw
  br i1 %svvxc, label %s1v_xv, label %s1v_ye
s1v_x:
  %svi = phi i32 [ 0, %s1v_y ], [ %svin, %s1v_x ]
  %sv_si = add i32 %sv_sbase, %svi
  %sv_m2 = sub i32 %sv_si, %w2
  %sv_m1 = sub i32 %sv_si, %w
  %sv_p1 = add i32 %sv_si, %w
  %sv_p2 = add i32 %sv_si, %w2
  %sv_p3 = add i32 %sv_si, %w3
  %svp0 = getelementptr inbounds i8, ptr %prev, i32 %sv_m2
  %svp1 = getelementptr inbounds i8, ptr %prev, i32 %sv_m1
  %svp2 = getelementptr inbounds i8, ptr %prev, i32 %sv_si
  %svp3 = getelementptr inbounds i8, ptr %prev, i32 %sv_p1
  %svp4 = getelementptr inbounds i8, ptr %prev, i32 %sv_p2
  %svp5 = getelementptr inbounds i8, ptr %prev, i32 %sv_p3
  %svb0 = load i8, ptr %svp0, align 1
  %svb1 = load i8, ptr %svp1, align 1
  %svb2 = load i8, ptr %svp2, align 1
  %svb3 = load i8, ptr %svp3, align 1
  %svb4 = load i8, ptr %svp4, align 1
  %svb5 = load i8, ptr %svp5, align 1
  %svv0 = zext i8 %svb0 to i32
  %svv1 = zext i8 %svb1 to i32
  %svv2 = zext i8 %svb2 to i32
  %svv3 = zext i8 %svb3 to i32
  %svv4 = zext i8 %svb4 to i32
  %svv5 = zext i8 %svb5 to i32
  %sv_o32_0 = call i32 @qt_w6_p(i32 %svv0, i32 %svv1, i32 %svv2, i32 %svv3, i32 %svv4, i32 %svv5, i32 %fy)
  %sv_o32 = call i32 @qt_clamp255(i32 %sv_o32_0)
  %sv_o8 = trunc i32 %sv_o32 to i8
  %sv_di = add i32 %sv_dbase, %svi
  %sv_dp = getelementptr inbounds i8, ptr %dst, i32 %sv_di
  store i8 %sv_o8, ptr %sv_dp, align 1
  %svin = add i32 %svi, 1
  %svxc = icmp slt i32 %svin, %bw
  br i1 %svxc, label %s1v_x, label %s1v_ye
s1v_ye:
  %svjn = add i32 %svj, 1
  %svyc = icmp slt i32 %svjn, %bh
  br i1 %svyc, label %s1v_y, label %done
sep2d_init:
  %htmp = alloca [4416 x i32], align 16
  %htmp16 = alloca [4416 x i16], align 16
  %bh_p5 = add i32 %bh, 5
  %ry_top = sub i32 %y_s1, 2
  %s2d_rem = and i32 %bw, 15
  %s2d_v16 = icmp eq i32 %s2d_rem, 0
  br i1 %s2d_v16, label %s2dv_hy, label %s2d_hy
s2dv_hy:
  %hvj = phi i32 [ 0, %sep2d_init ], [ %hvjn, %s2dv_hye ]
  %hvry = add i32 %ry_top, %hvj
  %hvrow_s = mul i32 %hvry, %w
  %hvrow_t = mul i32 %hvj, %bw
  br label %s2dv_hx
s2dv_hx:
  %hvi = phi i32 [ 0, %s2dv_hy ], [ %hvin, %s2dv_hx ]
  %hvrx = add i32 %x_s0, %hvi
  %hvidx = add i32 %hvrow_s, %hvrx
  %hvp2 = getelementptr inbounds i8, ptr %prev, i32 %hvidx
  %hvp0 = getelementptr inbounds i8, ptr %hvp2, i32 -2
  %hvp1 = getelementptr inbounds i8, ptr %hvp2, i32 -1
  %hvp3 = getelementptr inbounds i8, ptr %hvp2, i32 1
  %hvp4 = getelementptr inbounds i8, ptr %hvp2, i32 2
  %hvp5 = getelementptr inbounds i8, ptr %hvp2, i32 3
  %hvb0 = load <16 x i8>, ptr %hvp0, align 1
  %hvb1 = load <16 x i8>, ptr %hvp1, align 1
  %hvb2 = load <16 x i8>, ptr %hvp2, align 1
  %hvb3 = load <16 x i8>, ptr %hvp3, align 1
  %hvb4 = load <16 x i8>, ptr %hvp4, align 1
  %hvb5 = load <16 x i8>, ptr %hvp5, align 1
  %hva0 = zext <16 x i8> %hvb0 to <16 x i16>
  %hva1 = zext <16 x i8> %hvb1 to <16 x i16>
  %hva2 = zext <16 x i8> %hvb2 to <16 x i16>
  %hva3 = zext <16 x i8> %hvb3 to <16 x i16>
  %hva4 = zext <16 x i8> %hvb4 to <16 x i16>
  %hva5 = zext <16 x i8> %hvb5 to <16 x i16>
  %hvv = call <16 x i16> @qt_w6_v16(<16 x i16> %hva0, <16 x i16> %hva1, <16 x i16> %hva2, <16 x i16> %hva3, <16 x i16> %hva4, <16 x i16> %hva5, i32 %fx)
  %hvt_i = add i32 %hvrow_t, %hvi
  %hvt_p = getelementptr inbounds [4416 x i16], ptr %htmp16, i32 0, i32 %hvt_i
  store <16 x i16> %hvv, ptr %hvt_p, align 2
  %hvin = add i32 %hvi, 16
  %hvxc = icmp slt i32 %hvin, %bw
  br i1 %hvxc, label %s2dv_hx, label %s2dv_hye
s2dv_hye:
  %hvjn = add i32 %hvj, 1
  %hvyc = icmp slt i32 %hvjn, %bh_p5
  br i1 %hvyc, label %s2dv_hy, label %s2dv_vy
s2dv_vy:
  %vvj = phi i32 [ 0, %s2dv_hye ], [ %vvjn, %s2dv_vye ]
  %vvdy = add i32 %y, %vvj
  %vvdrow = mul i32 %vvdy, %w
  %vvd_base = add i32 %vvdrow, %x
  %vvt0 = mul i32 %vvj, %bw
  %vvt1 = add i32 %vvt0, %bw
  %vvt2 = add i32 %vvt1, %bw
  %vvt3 = add i32 %vvt2, %bw
  %vvt4 = add i32 %vvt3, %bw
  %vvt5 = add i32 %vvt4, %bw
  br label %s2dv_vx
s2dv_vx:
  %vvi = phi i32 [ 0, %s2dv_vy ], [ %vvin, %s2dv_vx ]
  %vvi0 = add i32 %vvt0, %vvi
  %vvi1 = add i32 %vvt1, %vvi
  %vvi2 = add i32 %vvt2, %vvi
  %vvi3 = add i32 %vvt3, %vvi
  %vvi4 = add i32 %vvt4, %vvi
  %vvi5 = add i32 %vvt5, %vvi
  %vvp0 = getelementptr inbounds [4416 x i16], ptr %htmp16, i32 0, i32 %vvi0
  %vvp1 = getelementptr inbounds [4416 x i16], ptr %htmp16, i32 0, i32 %vvi1
  %vvp2 = getelementptr inbounds [4416 x i16], ptr %htmp16, i32 0, i32 %vvi2
  %vvp3 = getelementptr inbounds [4416 x i16], ptr %htmp16, i32 0, i32 %vvi3
  %vvp4 = getelementptr inbounds [4416 x i16], ptr %htmp16, i32 0, i32 %vvi4
  %vvp5 = getelementptr inbounds [4416 x i16], ptr %htmp16, i32 0, i32 %vvi5
  %vva0 = load <16 x i16>, ptr %vvp0, align 2
  %vva1 = load <16 x i16>, ptr %vvp1, align 2
  %vva2 = load <16 x i16>, ptr %vvp2, align 2
  %vva3 = load <16 x i16>, ptr %vvp3, align 2
  %vva4 = load <16 x i16>, ptr %vvp4, align 2
  %vva5 = load <16 x i16>, ptr %vvp5, align 2
  %vvout16 = call <16 x i16> @qt_w6_v16(<16 x i16> %vva0, <16 x i16> %vva1, <16 x i16> %vva2, <16 x i16> %vva3, <16 x i16> %vva4, <16 x i16> %vva5, i32 %fy)
  %vvout8 = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vvout16)
  %vvdi = add i32 %vvd_base, %vvi
  %vvdp = getelementptr inbounds i8, ptr %dst, i32 %vvdi
  store <16 x i8> %vvout8, ptr %vvdp, align 1
  %vvin = add i32 %vvi, 16
  %vvxc = icmp slt i32 %vvin, %bw
  br i1 %vvxc, label %s2dv_vx, label %s2dv_vye
s2dv_vye:
  %vvjn = add i32 %vvj, 1
  %vvyc = icmp slt i32 %vvjn, %bh
  br i1 %vvyc, label %s2dv_vy, label %done
s2d_hy:
  %hj = phi i32 [ 0, %sep2d_init ], [ %hjn, %s2d_hye ]
  %hry = add i32 %ry_top, %hj
  %hrow_s = mul i32 %hry, %w
  %hrow_t = mul i32 %hj, %bw
  br label %s2d_hx
s2d_hx:
  %hi = phi i32 [ 0, %s2d_hy ], [ %hin, %s2d_hx ]
  %hrx = add i32 %x_s0, %hi
  %hidx = add i32 %hrow_s, %hrx
  %hp_m2 = getelementptr inbounds i8, ptr %prev, i32 %hidx
  %hm2_p = getelementptr inbounds i8, ptr %hp_m2, i32 -2
  %hm1_p = getelementptr inbounds i8, ptr %hp_m2, i32 -1
  %hp1_p = getelementptr inbounds i8, ptr %hp_m2, i32 1
  %hp2_p = getelementptr inbounds i8, ptr %hp_m2, i32 2
  %hp3_p = getelementptr inbounds i8, ptr %hp_m2, i32 3
  %hb0 = load i8, ptr %hm2_p, align 1
  %hb1 = load i8, ptr %hm1_p, align 1
  %hb2 = load i8, ptr %hp_m2, align 1
  %hb3 = load i8, ptr %hp1_p, align 1
  %hb4 = load i8, ptr %hp2_p, align 1
  %hb5 = load i8, ptr %hp3_p, align 1
  %ha0 = zext i8 %hb0 to i32
  %ha1 = zext i8 %hb1 to i32
  %ha2 = zext i8 %hb2 to i32
  %ha3 = zext i8 %hb3 to i32
  %ha4 = zext i8 %hb4 to i32
  %ha5 = zext i8 %hb5 to i32
  %hv = call i32 @qt_w6_p(i32 %ha0, i32 %ha1, i32 %ha2, i32 %ha3, i32 %ha4, i32 %ha5, i32 %fx)
  %ht_i = add i32 %hrow_t, %hi
  %ht_p = getelementptr inbounds [4416 x i32], ptr %htmp, i32 0, i32 %ht_i
  store i32 %hv, ptr %ht_p, align 4
  %hin = add i32 %hi, 1
  %hxc = icmp slt i32 %hin, %bw
  br i1 %hxc, label %s2d_hx, label %s2d_hye
s2d_hye:
  %hjn = add i32 %hj, 1
  %hyc = icmp slt i32 %hjn, %bh_p5
  br i1 %hyc, label %s2d_hy, label %s2d_vy
s2d_vy:
  %vj = phi i32 [ 0, %s2d_hye ], [ %vjn, %s2d_vye ]
  %vdy = add i32 %y, %vj
  %vdrow = mul i32 %vdy, %w
  %vd_base = add i32 %vdrow, %x
  %vt0 = mul i32 %vj, %bw
  %vt1 = add i32 %vt0, %bw
  %vt2 = add i32 %vt1, %bw
  %vt3 = add i32 %vt2, %bw
  %vt4 = add i32 %vt3, %bw
  %vt5 = add i32 %vt4, %bw
  br label %s2d_vx
s2d_vx:
  %vi = phi i32 [ 0, %s2d_vy ], [ %vin, %s2d_vx ]
  %vi0 = add i32 %vt0, %vi
  %vi1 = add i32 %vt1, %vi
  %vi2 = add i32 %vt2, %vi
  %vi3 = add i32 %vt3, %vi
  %vi4 = add i32 %vt4, %vi
  %vi5 = add i32 %vt5, %vi
  %vp0 = getelementptr inbounds [4416 x i32], ptr %htmp, i32 0, i32 %vi0
  %vp1 = getelementptr inbounds [4416 x i32], ptr %htmp, i32 0, i32 %vi1
  %vp2 = getelementptr inbounds [4416 x i32], ptr %htmp, i32 0, i32 %vi2
  %vp3 = getelementptr inbounds [4416 x i32], ptr %htmp, i32 0, i32 %vi3
  %vp4 = getelementptr inbounds [4416 x i32], ptr %htmp, i32 0, i32 %vi4
  %vp5 = getelementptr inbounds [4416 x i32], ptr %htmp, i32 0, i32 %vi5
  %vv0 = load i32, ptr %vp0, align 4
  %vv1 = load i32, ptr %vp1, align 4
  %vv2 = load i32, ptr %vp2, align 4
  %vv3 = load i32, ptr %vp3, align 4
  %vv4 = load i32, ptr %vp4, align 4
  %vv5 = load i32, ptr %vp5, align 4
  %vout32_0 = call i32 @qt_w6_p(i32 %vv0, i32 %vv1, i32 %vv2, i32 %vv3, i32 %vv4, i32 %vv5, i32 %fy)
  %vout32 = call i32 @qt_clamp255(i32 %vout32_0)
  %vout8 = trunc i32 %vout32 to i8
  %vdi = add i32 %vd_base, %vi
  %vdp = getelementptr inbounds i8, ptr %dst, i32 %vdi
  store i8 %vout8, ptr %vdp, align 1
  %vin = add i32 %vi, 1
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %s2d_vx, label %s2d_vye
s2d_vye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %s2d_vy, label %done
fint_y:
  %fj = phi i32 [ 0, %go ], [ %fjn, %fint_y ]
  %fdy = add i32 %y, %fj
  %fry_g = add i32 %fdy, %y0
  %fry0 = add i32 %fry_g, %iy
  %fry = call i32 @qt_clamp(i32 %fry0, i32 0, i32 %hm1)
  %fdrow = mul i32 %fdy, %w
  %frrow = mul i32 %fry, %w
  %fdi = add i32 %fdrow, %x
  %fri = add i32 %frrow, %x_s0
  %fsp = getelementptr inbounds i8, ptr %prev, i32 %fri
  %fdp = getelementptr inbounds i8, ptr %dst, i32 %fdi
  %fbw64 = zext i32 %bw to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %fdp, ptr align 1 %fsp, i64 %fbw64, i1 false)
  %fjn = add i32 %fj, 1
  %fyc = icmp slt i32 %fjn, %bh
  br i1 %fyc, label %fint_y, label %done
yl:
  %j = phi i32 [ 0, %chk_sep1d_v ], [ %jn, %ye ]
  %dy = add i32 %y, %j
  %ry_g = add i32 %dy, %y0
  %ry0 = add i32 %ry_g, %iy
  %ry = call i32 @qt_clamp(i32 %ry0, i32 0, i32 %hm1)
  %drow = mul i32 %dy, %w
  %rrow = mul i32 %ry, %w
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl_st ]
  %dx = add i32 %x, %i
  %rx0 = add i32 %dx, %ix
  %di = add i32 %drow, %dx
  br i1 %any_h, label %hp_c, label %int_c
int_c:
  %rx = call i32 @qt_clamp(i32 %rx0, i32 0, i32 %wm1)
  %ri = add i32 %rrow, %rx
  %pr = getelementptr inbounds i8, ptr %prev, i32 %ri
  %b00 = load i8, ptr %pr, align 1
  br label %xl_st
hp_c:
  %vh = call i32 @qt_sample_hp(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0, i32 %fx, i32 %fy)
  %bh_out = trunc i32 %vh to i8
  br label %xl_st
xl_st:
  %bout = phi i8 [ %b00, %int_c ], [ %bh_out, %hp_c ]
  %pd = getelementptr inbounds i8, ptr %dst, i32 %di
  store i8 %bout, ptr %pd, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

; ============================================================================
; AV2 Causal Overlapped Block Motion Compensation (OBMC, top-4 + left-4)
; Bit-exact in encoder & decoder, 0 extra bits!
; ============================================================================
define internal void @qt_obmc_blend(
    ptr %prev, ptr %dst, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %mvx, i32 %mvy, i32 %lmx, i32 %lmy, i32 %tmx, i32 %tmy) {
entry:
  %ge16w = icmp sge i32 %bw, 16
  %ge16h = icmp sge i32 %bh, 16
  %ge32w = icmp sge i32 %bw, 32
  %ge32h = icmp sge i32 %bh, 32
  %ok_sz = and i1 %ge16w, %ge16h
  br i1 %ok_sz, label %chk_top, label %obmc_done

chk_top:
  %has_y = icmp sgt i32 %y, 0
  %tdx = icmp ne i32 %tmx, %mvx
  %tdy = icmp ne i32 %tmy, %mvy
  %tdiff = or i1 %tdx, %tdy
  %do_top = and i1 %has_y, %tdiff
  br i1 %do_top, label %top_init, label %chk_left

top_init:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %rh, 1
  %tix = ashr i32 %tmx, 2
  %tiy = ashr i32 %tmy, 2
  %tfx = and i32 %tmx, 3
  %tfy = and i32 %tmy, 3
  %tfx_c = sub i32 4, %tfx
  %tfy_c = sub i32 4, %tfy
  %trx_s = add i32 %x, %tix
  %trx_e = add i32 %trx_s, %bw
  %top_in0 = icmp sge i32 %trx_s, 0
  %top_in1 = icmp slt i32 %trx_e, %w
  %bw_m16 = and i32 %bw, 15
  %bw_a16 = icmp eq i32 %bw_m16, 0
  %top_v0 = and i1 %top_in0, %top_in1
  %top_simd = and i1 %top_v0, %bw_a16
  %tfx16 = trunc i32 %tfx to i16
  %tfxc16 = trunc i32 %tfx_c to i16
  %tfy16 = trunc i32 %tfy to i16
  %tfyc16 = trunc i32 %tfy_c to i16
  %v_tfx0 = insertelement <16 x i16> poison, i16 %tfx16, i32 0
  %v_tfx  = shufflevector <16 x i16> %v_tfx0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_tfxc0 = insertelement <16 x i16> poison, i16 %tfxc16, i32 0
  %v_tfxc  = shufflevector <16 x i16> %v_tfxc0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_tfy0 = insertelement <16 x i16> poison, i16 %tfy16, i32 0
  %v_tfy  = shufflevector <16 x i16> %v_tfy0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_tfyc0 = insertelement <16 x i16> poison, i16 %tfyc16, i32 0
  %v_tfyc  = shufflevector <16 x i16> %v_tfyc0, <16 x i16> poison, <16 x i32> zeroinitializer
  br label %top_y
top_y:
  %tj = phi i32 [ 0, %top_init ], [ %tjn, %top_ye ]
  %t_lim = select i1 %ge32h, i32 8, i32 4
  %tw_s0 = mul i32 %tj, 5
  %tw_s1 = add i32 45, %tw_s0
  %tw_s2 = call i32 @qt_min(i32 %tw_s1, i32 63)
  %tw_l0 = mul i32 %tj, 3
  %tw_l1 = add i32 45, %tw_l0
  %tw_l2 = call i32 @qt_min(i32 %tw_l1, i32 63)
  %tw   = select i1 %ge32h, i32 %tw_l2, i32 %tw_s2
  %tw_c = sub i32 64, %tw
  %tdy_r = add i32 %y, %tj
  %try0 = add i32 %tdy_r, %y0
  %try1 = add i32 %try0, %tiy
  %try = call i32 @qt_clamp(i32 %try1, i32 0, i32 %hm1)
  %try_p1_0 = add i32 %try1, 1
  %try_p1 = call i32 @qt_clamp(i32 %try_p1_0, i32 0, i32 %hm1)
  %tdrow = mul i32 %tdy_r, %w
  %trrow = mul i32 %try, %w
  %trrow1 = mul i32 %try_p1, %w
  br i1 %top_simd, label %top_v_prep, label %top_x
top_v_prep:
  %tw16 = trunc i32 %tw to i16
  %twc16 = trunc i32 %tw_c to i16
  %v_tw0 = insertelement <16 x i16> poison, i16 %tw16, i32 0
  %v_tw  = shufflevector <16 x i16> %v_tw0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_twc0 = insertelement <16 x i16> poison, i16 %twc16, i32 0
  %v_twc  = shufflevector <16 x i16> %v_twc0, <16 x i16> poison, <16 x i32> zeroinitializer
  br label %top_vx
top_vx:
  %vti = phi i32 [ 0, %top_v_prep ], [ %vtin, %top_vx ]
  %vtdx = add i32 %x, %vti
  %vtrx = add i32 %trx_s, %vti
  %vtrx1 = add i32 %vtrx, 1
  %vtdi = add i32 %tdrow, %vtdx
  %vtri00 = add i32 %trrow, %vtrx
  %vtri01 = add i32 %trrow, %vtrx1
  %vtri10 = add i32 %trrow1, %vtrx
  %vtri11 = add i32 %trrow1, %vtrx1
  %vtdp = getelementptr inbounds i8, ptr %dst, i32 %vtdi
  %vtrp00 = getelementptr inbounds i8, ptr %prev, i32 %vtri00
  %vtrp01 = getelementptr inbounds i8, ptr %prev, i32 %vtri01
  %vtrp10 = getelementptr inbounds i8, ptr %prev, i32 %vtri10
  %vtrp11 = getelementptr inbounds i8, ptr %prev, i32 %vtri11
  %vtdb = load <16 x i8>, ptr %vtdp, align 1
  %vtb00 = load <16 x i8>, ptr %vtrp00, align 1
  %vtb01 = load <16 x i8>, ptr %vtrp01, align 1
  %vtb10 = load <16 x i8>, ptr %vtrp10, align 1
  %vtb11 = load <16 x i8>, ptr %vtrp11, align 1
  %vtdv = zext <16 x i8> %vtdb to <16 x i16>
  %vtv00 = zext <16 x i8> %vtb00 to <16 x i16>
  %vtv01 = zext <16 x i8> %vtb01 to <16 x i16>
  %vtv10 = zext <16 x i8> %vtb10 to <16 x i16>
  %vtv11 = zext <16 x i8> %vtb11 to <16 x i16>
  %vth0a = mul <16 x i16> %vtv00, %v_tfxc
  %vth0b = mul <16 x i16> %vtv01, %v_tfx
  %vth0  = add <16 x i16> %vth0a, %vth0b
  %vth1a = mul <16 x i16> %vtv10, %v_tfxc
  %vth1b = mul <16 x i16> %vtv11, %v_tfx
  %vth1  = add <16 x i16> %vth1a, %vth1b
  %vtva  = mul <16 x i16> %vth0, %v_tfyc
  %vtvb  = mul <16 x i16> %vth1, %v_tfy
  %vtvs  = add <16 x i16> %vtva, %vtvb
  %vtvr  = add <16 x i16> %vtvs, splat (i16 8)
  %vtrv  = lshr <16 x i16> %vtvr, splat (i16 4)
  %vtp0  = mul <16 x i16> %vtdv, %v_tw
  %vtp1  = mul <16 x i16> %vtrv, %v_twc
  %vtsum = add <16 x i16> %vtp0, %vtp1
  %vts32 = add <16 x i16> %vtsum, splat (i16 32)
  %vtout = lshr <16 x i16> %vts32, splat (i16 6)
  %vtout8 = trunc <16 x i16> %vtout to <16 x i8>
  store <16 x i8> %vtout8, ptr %vtdp, align 1
  %vtin = add i32 %vti, 16
  %vtxc = icmp slt i32 %vtin, %bw
  br i1 %vtxc, label %top_vx, label %top_ye
top_x:
  %ti = phi i32 [ 0, %top_y ], [ %tin, %top_x ]
  %tdx_r = add i32 %x, %ti
  %trx0 = add i32 %tdx_r, %tix
  %trx = call i32 @qt_clamp(i32 %trx0, i32 0, i32 %wm1)
  %trx_p1_0 = add i32 %trx0, 1
  %trx_p1 = call i32 @qt_clamp(i32 %trx_p1_0, i32 0, i32 %wm1)
  %tdi = add i32 %tdrow, %tdx_r
  %tri00 = add i32 %trrow, %trx
  %tri01 = add i32 %trrow, %trx_p1
  %tri10 = add i32 %trrow1, %trx
  %tri11 = add i32 %trrow1, %trx_p1
  %tdp = getelementptr inbounds i8, ptr %dst, i32 %tdi
  %trp00 = getelementptr inbounds i8, ptr %prev, i32 %tri00
  %trp01 = getelementptr inbounds i8, ptr %prev, i32 %tri01
  %trp10 = getelementptr inbounds i8, ptr %prev, i32 %tri10
  %trp11 = getelementptr inbounds i8, ptr %prev, i32 %tri11
  %tdb = load i8, ptr %tdp, align 1
  %tb00 = load i8, ptr %trp00, align 1
  %tb01 = load i8, ptr %trp01, align 1
  %tb10 = load i8, ptr %trp10, align 1
  %tb11 = load i8, ptr %trp11, align 1
  %tdv = zext i8 %tdb to i32
  %tv00 = zext i8 %tb00 to i32
  %tv01 = zext i8 %tb01 to i32
  %tv10 = zext i8 %tb10 to i32
  %tv11 = zext i8 %tb11 to i32
  %th0_a = mul i32 %tv00, %tfx_c
  %th0_b = mul i32 %tv01, %tfx
  %th0 = add i32 %th0_a, %th0_b
  %th1_a = mul i32 %tv10, %tfx_c
  %th1_b = mul i32 %tv11, %tfx
  %th1 = add i32 %th1_a, %th1_b
  %tv_a = mul i32 %th0, %tfy_c
  %tv_b = mul i32 %th1, %tfy
  %tv_s = add i32 %tv_a, %tv_b
  %tv_r = add i32 %tv_s, 8
  %trv = lshr i32 %tv_r, 4
  %tp0 = mul i32 %tdv, %tw
  %tp1 = mul i32 %trv, %tw_c
  %tsum = add i32 %tp0, %tp1
  %tsum32 = add i32 %tsum, 32
  %tout = lshr i32 %tsum32, 6
  %tout8 = trunc i32 %tout to i8
  store i8 %tout8, ptr %tdp, align 1
  %tin = add i32 %ti, 1
  %txc = icmp slt i32 %tin, %bw
  br i1 %txc, label %top_x, label %top_ye
top_ye:
  %tjn = add i32 %tj, 1
  %tyc = icmp slt i32 %tjn, %t_lim
  br i1 %tyc, label %top_y, label %chk_left

chk_left:
  %has_x = icmp sgt i32 %x, 0
  %ldx = icmp ne i32 %lmx, %mvx
  %ldy = icmp ne i32 %lmy, %mvy
  %ldiff = or i1 %ldx, %ldy
  %do_left = and i1 %has_x, %ldiff
  br i1 %do_left, label %left_init, label %obmc_done

left_init:
  %lwm1 = sub i32 %w, 1
  %lhm1 = sub i32 %rh, 1
  %lix = ashr i32 %lmx, 2
  %liy = ashr i32 %lmy, 2
  %lfx = and i32 %lmx, 3
  %lfy = and i32 %lmy, 3
  %lfx_c = sub i32 4, %lfx
  %lfy_c = sub i32 4, %lfy
  %lrx_s = add i32 %x, %lix
  %lrx_e = add i32 %lrx_s, 8
  %lft_in0 = icmp sge i32 %lrx_s, 0
  %lft_in1 = icmp slt i32 %lrx_e, %w
  %lft_v0 = and i1 %lft_in0, %lft_in1
  %lft_simd = and i1 %lft_v0, %ge32w
  %lfx16 = trunc i32 %lfx to i16
  %lfxc16 = trunc i32 %lfx_c to i16
  %lfy16 = trunc i32 %lfy to i16
  %lfyc16 = trunc i32 %lfy_c to i16
  %v_lfx0 = insertelement <8 x i16> poison, i16 %lfx16, i32 0
  %v_lfx  = shufflevector <8 x i16> %v_lfx0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_lfxc0 = insertelement <8 x i16> poison, i16 %lfxc16, i32 0
  %v_lfxc  = shufflevector <8 x i16> %v_lfxc0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_lfy0 = insertelement <8 x i16> poison, i16 %lfy16, i32 0
  %v_lfy  = shufflevector <8 x i16> %v_lfy0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_lfyc0 = insertelement <8 x i16> poison, i16 %lfyc16, i32 0
  %v_lfyc  = shufflevector <8 x i16> %v_lfyc0, <8 x i16> poison, <8 x i32> zeroinitializer
  br label %left_y
left_y:
  %lj = phi i32 [ 0, %left_init ], [ %ljn, %left_ye ]
  %ldy_r = add i32 %y, %lj
  %lry0 = add i32 %ldy_r, %y0
  %lry1 = add i32 %lry0, %liy
  %lry = call i32 @qt_clamp(i32 %lry1, i32 0, i32 %lhm1)
  %lry_p1_0 = add i32 %lry1, 1
  %lry_p1 = call i32 @qt_clamp(i32 %lry_p1_0, i32 0, i32 %lhm1)
  %ldrow = mul i32 %ldy_r, %w
  %lrrow = mul i32 %lry, %w
  %lrrow1 = mul i32 %lry_p1, %w
  br i1 %lft_simd, label %left_vx, label %left_x
left_vx:
  %vldi = add i32 %ldrow, %x
  %vlrx1 = add i32 %lrx_s, 1
  %vlri00 = add i32 %lrrow, %lrx_s
  %vlri01 = add i32 %lrrow, %vlrx1
  %vlri10 = add i32 %lrrow1, %lrx_s
  %vlri11 = add i32 %lrrow1, %vlrx1
  %vldp = getelementptr inbounds i8, ptr %dst, i32 %vldi
  %vlrp00 = getelementptr inbounds i8, ptr %prev, i32 %vlri00
  %vlrp01 = getelementptr inbounds i8, ptr %prev, i32 %vlri01
  %vlrp10 = getelementptr inbounds i8, ptr %prev, i32 %vlri10
  %vlrp11 = getelementptr inbounds i8, ptr %prev, i32 %vlri11
  %vldb = load <8 x i8>, ptr %vldp, align 1
  %vlb00 = load <8 x i8>, ptr %vlrp00, align 1
  %vlb01 = load <8 x i8>, ptr %vlrp01, align 1
  %vlb10 = load <8 x i8>, ptr %vlrp10, align 1
  %vlb11 = load <8 x i8>, ptr %vlrp11, align 1
  %vldv = zext <8 x i8> %vldb to <8 x i16>
  %vlv00 = zext <8 x i8> %vlb00 to <8 x i16>
  %vlv01 = zext <8 x i8> %vlb01 to <8 x i16>
  %vlv10 = zext <8 x i8> %vlb10 to <8 x i16>
  %vlv11 = zext <8 x i8> %vlb11 to <8 x i16>
  %vlh0a = mul <8 x i16> %vlv00, %v_lfxc
  %vlh0b = mul <8 x i16> %vlv01, %v_lfx
  %vlh0  = add <8 x i16> %vlh0a, %vlh0b
  %vlh1a = mul <8 x i16> %vlv10, %v_lfxc
  %vlh1b = mul <8 x i16> %vlv11, %v_lfx
  %vlh1  = add <8 x i16> %vlh1a, %vlh1b
  %vlva  = mul <8 x i16> %vlh0, %v_lfyc
  %vlvb  = mul <8 x i16> %vlh1, %v_lfy
  %vlvs  = add <8 x i16> %vlva, %vlvb
  %vlvr  = add <8 x i16> %vlvs, splat (i16 8)
  %vlrv  = lshr <8 x i16> %vlvr, splat (i16 4)
  %vlp0  = mul <8 x i16> %vldv, <i16 45, i16 48, i16 51, i16 54, i16 57, i16 60, i16 63, i16 63>
  %vlp1  = mul <8 x i16> %vlrv, <i16 19, i16 16, i16 13, i16 10, i16 7, i16 4, i16 1, i16 1>
  %vlsum = add <8 x i16> %vlp0, %vlp1
  %vls32 = add <8 x i16> %vlsum, splat (i16 32)
  %vlout = lshr <8 x i16> %vls32, splat (i16 6)
  %vlout8 = trunc <8 x i16> %vlout to <8 x i8>
  store <8 x i8> %vlout8, ptr %vldp, align 1
  br label %left_ye
left_x:
  %li = phi i32 [ 0, %left_y ], [ %lin, %left_x ]
  %l_lim = select i1 %ge32w, i32 8, i32 4
  %lw_s0 = mul i32 %li, 5
  %lw_s1 = add i32 45, %lw_s0
  %lw_s2 = call i32 @qt_min(i32 %lw_s1, i32 63)
  %lw_l0 = mul i32 %li, 3
  %lw_l1 = add i32 45, %lw_l0
  %lw_l2 = call i32 @qt_min(i32 %lw_l1, i32 63)
  %lw   = select i1 %ge32w, i32 %lw_l2, i32 %lw_s2
  %lw_c = sub i32 64, %lw
  %ldx_r = add i32 %x, %li
  %lrx0 = add i32 %ldx_r, %lix
  %lrx = call i32 @qt_clamp(i32 %lrx0, i32 0, i32 %lwm1)
  %lrx_p1_0 = add i32 %lrx0, 1
  %lrx_p1 = call i32 @qt_clamp(i32 %lrx_p1_0, i32 0, i32 %lwm1)
  %ldi = add i32 %ldrow, %ldx_r
  %lri00 = add i32 %lrrow, %lrx
  %lri01 = add i32 %lrrow, %lrx_p1
  %lri10 = add i32 %lrrow1, %lrx
  %lri11 = add i32 %lrrow1, %lrx_p1
  %ldp = getelementptr inbounds i8, ptr %dst, i32 %ldi
  %lrp00 = getelementptr inbounds i8, ptr %prev, i32 %lri00
  %lrp01 = getelementptr inbounds i8, ptr %prev, i32 %lri01
  %lrp10 = getelementptr inbounds i8, ptr %prev, i32 %lri10
  %lrp11 = getelementptr inbounds i8, ptr %prev, i32 %lri11
  %ldb = load i8, ptr %ldp, align 1
  %lb00 = load i8, ptr %lrp00, align 1
  %lb01 = load i8, ptr %lrp01, align 1
  %lb10 = load i8, ptr %lrp10, align 1
  %lb11 = load i8, ptr %lrp11, align 1
  %ldv = zext i8 %ldb to i32
  %lv00 = zext i8 %lb00 to i32
  %lv01 = zext i8 %lb01 to i32
  %lv10 = zext i8 %lb10 to i32
  %lv11 = zext i8 %lb11 to i32
  %lh0_a = mul i32 %lv00, %lfx_c
  %lh0_b = mul i32 %lv01, %lfx
  %lh0 = add i32 %lh0_a, %lh0_b
  %lh1_a = mul i32 %lv10, %lfx_c
  %lh1_b = mul i32 %lv11, %lfx
  %lh1 = add i32 %lh1_a, %lh1_b
  %lv_a = mul i32 %lh0, %lfy_c
  %lv_b = mul i32 %lh1, %lfy
  %lv_s = add i32 %lv_a, %lv_b
  %lv_r = add i32 %lv_s, 8
  %lrv = lshr i32 %lv_r, 4
  %lp0 = mul i32 %ldv, %lw
  %lp1 = mul i32 %lrv, %lw_c
  %lsum = add i32 %lp0, %lp1
  %lsum32 = add i32 %lsum, 32
  %lout = lshr i32 %lsum32, 6
  %lout8 = trunc i32 %lout to i8
  store i8 %lout8, ptr %ldp, align 1
  %lin = add i32 %li, 1
  %lxc = icmp slt i32 %lin, %l_lim
  br i1 %lxc, label %left_x, label %left_ye
left_ye:
  %ljn = add i32 %lj, 1
  %lyc = icmp slt i32 %ljn, %bh
  br i1 %lyc, label %left_y, label %obmc_done

obmc_done:
  ret void
}

; AV2 Local Affine Warped Motion Compensation (causal neighbor MV gradient, 0 extra MV bits)
define internal i1 @qt_can_warp(i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %lx, i32 %ly, i32 %tx, i32 %ty) alwaysinline {
entry:
  %ok_bw = icmp sge i32 %bw, 32
  %ok_bh = icmp sge i32 %bh, 32
  %ok_x  = icmp sgt i32 %x, 0
  %ok_y  = icmp sgt i32 %y, 0
  %ok1 = and i1 %ok_bw, %ok_bh
  %ok2 = and i1 %ok_x, %ok_y
  %ok_pos = and i1 %ok1, %ok2
  %d1 = sub i32 %mvx, %lx
  %d2 = sub i32 %mvy, %ly
  %d3 = sub i32 %mvx, %tx
  %d4 = sub i32 %mvy, %ty
  %a1 = call i32 @qt_abs(i32 %d1)
  %a2 = call i32 @qt_abs(i32 %d2)
  %a3 = call i32 @qt_abs(i32 %d3)
  %a4 = call i32 @qt_abs(i32 %d4)
  %s12 = add i32 %a1, %a2
  %s34 = add i32 %a3, %a4
  %gm  = add i32 %s12, %s34
  %ok_g = icmp sge i32 %gm, 4
  %res = and i1 %ok_pos, %ok_g
  ret i1 %res
}

define internal void @qt_mc_warp_copy(
    ptr %prev, ptr %dst, i32 %dst_stride, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dx_off, i32 %dy_off,
    i32 %mvx, i32 %mvy, i32 %lx, i32 %ly, i32 %tx, i32 %ty) {
entry:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %rh, 1
  %d1_0 = sub i32 %mvx, %lx
  %d2_0 = sub i32 %mvy, %ly
  %d3_0 = sub i32 %mvx, %tx
  %d4_0 = sub i32 %mvy, %ty
  %dvx_x = call i32 @qt_clamp(i32 %d1_0, i32 -16, i32 16)
  %dvy_x = call i32 @qt_clamp(i32 %d2_0, i32 -16, i32 16)
  %dvx_y = call i32 @qt_clamp(i32 %d3_0, i32 -16, i32 16)
  %dvy_y = call i32 @qt_clamp(i32 %d4_0, i32 -16, i32 16)
  %is64 = icmp eq i32 %bw, 64
  %sh = select i1 %is64, i32 6, i32 5
  %hbw = lshr i32 %bw, 1
  %hbh = lshr i32 %bh, 1
  br label %wy
wy:
  %py = phi i32 [ 0, %entry ], [ %pyn, %wye ]
  %cy = sub i32 %py, %hbh
  %vx_cy = mul i32 %dvx_y, %cy
  %vy_cy = mul i32 %dvy_y, %cy
  %dyy = add i32 %dy_off, %py
  %drow = mul i32 %dyy, %dst_stride
  %dbase = add i32 %drow, %dx_off
  %sy_g = add i32 %y0, %y
  %sy_p = add i32 %sy_g, %py
  br label %wx
wx:
  %px = phi i32 [ 0, %wy ], [ %pxn, %wx_st ]
  %cx = sub i32 %px, %hbw
  %vx_cx = mul i32 %dvx_x, %cx
  %vy_cx = mul i32 %dvy_x, %cx
  %vx_s = add i32 %vx_cx, %vx_cy
  %vy_s = add i32 %vy_cx, %vy_cy
  %vx_d = ashr i32 %vx_s, %sh
  %vy_d = ashr i32 %vy_s, %sh
  %lmx = add i32 %mvx, %vx_d
  %lmy = add i32 %mvy, %vy_d
  %ix = ashr i32 %lmx, 2
  %iy = ashr i32 %lmy, 2
  %fx = and i32 %lmx, 3
  %fy = and i32 %lmy, 3
  %sx_p = add i32 %x, %px
  %rx0 = add i32 %sx_p, %ix
  %ry0 = add i32 %sy_p, %iy
  %is_hx = icmp ne i32 %fx, 0
  %is_hy = icmp ne i32 %fy, 0
  %any_h = or i1 %is_hx, %is_hy
  br i1 %any_h, label %wx_hp, label %wx_int
wx_int:
  %vs_i = call i32 @qt_ld_px(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0)
  br label %wx_st
wx_hp:
  %vs_h = call i32 @qt_sample_hp(ptr %prev, i32 %w, i32 %wm1, i32 %hm1, i32 %rx0, i32 %ry0, i32 %fx, i32 %fy)
  br label %wx_st
wx_st:
  %vs = phi i32 [ %vs_i, %wx_int ], [ %vs_h, %wx_hp ]
  %vb8 = trunc i32 %vs to i8
  %di = add i32 %dbase, %px
  %dp = getelementptr inbounds i8, ptr %dst, i32 %di
  store i8 %vb8, ptr %dp, align 1
  %pxn = add i32 %px, 1
  %pxc = icmp slt i32 %pxn, %bw
  br i1 %pxc, label %wx, label %wye
wye:
  %pyn = add i32 %py, 1
  %pyc = icmp slt i32 %pyn, %bh
  br i1 %pyc, label %wy, label %wdone
wdone:
  ret void
}

define internal void @qt_enc_try_warp(
    ptr %enc, ptr %bank, ptr %src, ptr %prev, ptr %ref_io,
    i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %mvx, i32 %mvy, i32 %lx, i32 %ly, i32 %tx, i32 %ty, i32 %force_zero) {
entry:
  %cw = call i1 @qt_can_warp(i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %lx, i32 %ly, i32 %tx, i32 %ty)
  br i1 %cw, label %chk_fz, label %ret_now
ret_now:
  ret void
chk_fz:
  %p_wcdf = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 25, i32 0
  %is_fz = icmp ne i32 %force_zero, 0
  br i1 %is_fz, label %emit0, label %eval_w
eval_w:
  %wbuf = alloca [4096 x i8], align 16
  call void @qt_mc_warp_copy(ptr %prev, ptr %wbuf, i32 %bw, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 0, i32 %mvx, i32 %mvy, i32 %lx, i32 %ly, i32 %tx, i32 %ty)
  br label %sy
sy:
  %j = phi i32 [ 0, %eval_w ], [ %jn, %sye ]
  %sr_y = phi i32 [ 0, %eval_w ], [ %sr_x, %sye ]
  %sw_y = phi i32 [ 0, %eval_w ], [ %sw_x, %sye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  %wrow = mul i32 %j, %bw
  br label %sx
sx:
  %i = phi i32 [ 0, %sy ], [ %in, %sx ]
  %sr_c = phi i32 [ %sr_y, %sy ], [ %sr_x, %sx ]
  %sw_c = phi i32 [ %sw_y, %sy ], [ %sw_x, %sx ]
  %idx = add i32 %base, %i
  %widx = add i32 %wrow, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %idx
  %pr = getelementptr inbounds i8, ptr %ref_io, i32 %idx
  %pw = getelementptr inbounds [4096 x i8], ptr %wbuf, i32 0, i32 %widx
  %vs8 = load i8, ptr %ps, align 1
  %vr8 = load i8, ptr %pr, align 1
  %vw8 = load i8, ptr %pw, align 1
  %vs = zext i8 %vs8 to i32
  %vr = zext i8 %vr8 to i32
  %vw = zext i8 %vw8 to i32
  %dr = sub i32 %vs, %vr
  %dw = sub i32 %vs, %vw
  %adr = call i32 @qt_abs(i32 %dr)
  %adw = call i32 @qt_abs(i32 %dw)
  %sr_x = add i32 %sr_c, %adr
  %sw_x = add i32 %sw_c, %adw
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %sx, label %sye
sye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %sy, label %cmp_w
cmp_w:
  %sw_p = add i32 %sw_x, 64
  %use_w = icmp slt i32 %sw_p, %sr_x
  br i1 %use_w, label %emit1, label %emit0
emit0:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_wcdf, i32 1)
  ret void
emit1:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_wcdf, i32 1)
  br label %cy
cy:
  %cj = phi i32 [ 0, %emit1 ], [ %cjn, %cy ]
  %cyy = add i32 %y, %cj
  %crow = mul i32 %cyy, %w
  %cbase = add i32 %crow, %x
  %cwrow = mul i32 %cj, %bw
  %cdst = getelementptr inbounds i8, ptr %ref_io, i32 %cbase
  %csrc = getelementptr inbounds [4096 x i8], ptr %wbuf, i32 0, i32 %cwrow
  %bw64 = zext i32 %bw to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cdst, ptr align 1 %csrc, i64 %bw64, i1 false)
  %cjn = add i32 %cj, 1
  %cyc = icmp slt i32 %cjn, %bh
  br i1 %cyc, label %cy, label %ret_now
}

define internal void @qt_dec_maybe_warp(
    ptr %dec, ptr %bank, ptr %prev, ptr %ref_io,
    i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %mvx, i32 %mvy, i32 %lx, i32 %ly, i32 %tx, i32 %ty) {
entry:
  %cw = call i1 @qt_can_warp(i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %lx, i32 %ly, i32 %tx, i32 %ty)
  br i1 %cw, label %dec_f, label %ret_now
ret_now:
  ret void
dec_f:
  %p_wcdf = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 25, i32 0
  %uw = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_wcdf, i32 1)
  %do_w = icmp ne i32 %uw, 0
  br i1 %do_w, label %apply_w, label %ret_now
apply_w:
  call void @qt_mc_warp_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %x, i32 %y, i32 %mvx, i32 %mvy, i32 %lx, i32 %ly, i32 %tx, i32 %ty)
  ret void
}

; ============================================================================
; AV2 Switchable Smooth-MC Filter ([1,2,1]/4 separable 2D denoising predictor)
;   Kills uncorrelated high-freq prediction noise on decorrelated water/foam.
; ============================================================================
; Vectorized 16-wide SIMD separable 3x3 smoothing pass (safe when src_buf == dst_buf)
; is_light == 0: [1, 2, 1]/4 ; is_light != 0: [1, 6, 1]/8. Requires bw % 16 == 0, bw <= 64, bh <= 64.
define internal void @qt_mc_smooth_pass(
    ptr %src_buf, i32 %src_stride, ptr %dst_buf, i32 %dst_stride,
    i32 %bw, i32 %bh, i32 %is_light) {
entry:
  %htmp = alloca [4096 x i8], align 16
  %rpad = alloca [66 x i8], align 16
  %bwm1 = sub i32 %bw, 1
  %bhm1 = sub i32 %bh, 1
  %bw64 = zext i32 %bw to i64
  %light_b = icmp ne i32 %is_light, 0
  %p_rpad1 = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 1
  %bwp1 = add i32 %bw, 1
  %p_rpad_e = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 %bwp1
  br label %hy
hy:
  %j = phi i32 [ 0, %entry ], [ %jn, %hye ]
  %srow = mul i32 %j, %src_stride
  %p_srow = getelementptr inbounds i8, ptr %src_buf, i32 %srow
  %b_first = load i8, ptr %p_srow, align 1
  store i8 %b_first, ptr %rpad, align 16
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_rpad1, ptr align 1 %p_srow, i64 %bw64, i1 false)
  %p_slast = getelementptr inbounds i8, ptr %p_srow, i32 %bwm1
  %b_last = load i8, ptr %p_slast, align 1
  store i8 %b_last, ptr %p_rpad_e, align 1
  %drow = mul i32 %j, %bw
  br label %hx
hx:
  %i = phi i32 [ 0, %hy ], [ %in, %hx_end ]
  %ip1 = add i32 %i, 1
  %ip2 = add i32 %i, 2
  %pl = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 %i
  %pc = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 %ip1
  %pr = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 %ip2
  %vl8 = load <16 x i8>, ptr %pl, align 1
  %vc8 = load <16 x i8>, ptr %pc, align 1
  %vr8 = load <16 x i8>, ptr %pr, align 1
  %vl = zext <16 x i8> %vl8 to <16 x i16>
  %vc = zext <16 x i8> %vc8 to <16 x i16>
  %vr = zext <16 x i8> %vr8 to <16 x i16>
  %slr = add <16 x i16> %vl, %vr
  %vc2 = shl <16 x i16> %vc, splat (i16 1)
  %sum2 = add <16 x i16> %slr, %vc2
  br i1 %light_b, label %hx_light, label %hx_med
hx_light:
  %vc4 = shl <16 x i16> %vc, splat (i16 2)
  %sum6 = add <16 x i16> %sum2, %vc4
  %s6r = add <16 x i16> %sum6, splat (i16 4)
  %vhl = lshr <16 x i16> %s6r, splat (i16 3)
  br label %hx_end
hx_med:
  %s2r = add <16 x i16> %sum2, splat (i16 2)
  %vhm = lshr <16 x i16> %s2r, splat (i16 2)
  br label %hx_end
hx_end:
  %vh16 = phi <16 x i16> [ %vhl, %hx_light ], [ %vhm, %hx_med ]
  %vh8 = trunc <16 x i16> %vh16 to <16 x i8>
  %di = add i32 %drow, %i
  %pd = getelementptr inbounds [4096 x i8], ptr %htmp, i32 0, i32 %di
  store <16 x i8> %vh8, ptr %pd, align 16
  %in = add i32 %i, 16
  %hc = icmp slt i32 %in, %bw
  br i1 %hc, label %hx, label %hye
hye:
  %jn = add i32 %j, 1
  %hyc = icmp slt i32 %jn, %bh
  br i1 %hyc, label %hy, label %vy
vy:
  %vj = phi i32 [ 0, %hye ], [ %vjn, %vye ]
  %jm1_0 = sub i32 %vj, 1
  %jp1_0 = add i32 %vj, 1
  %jm1 = call i32 @qt_clamp(i32 %jm1_0, i32 0, i32 %bhm1)
  %jp1 = call i32 @qt_clamp(i32 %jp1_0, i32 0, i32 %bhm1)
  %vr0 = mul i32 %vj, %bw
  %vru = mul i32 %jm1, %bw
  %vrd = mul i32 %jp1, %bw
  %vdrow = mul i32 %vj, %dst_stride
  br label %vx
vx:
  %vi = phi i32 [ 0, %vy ], [ %vin, %vx_end ]
  %vi0 = add i32 %vr0, %vi
  %viu = add i32 %vru, %vi
  %vid = add i32 %vrd, %vi
  %vp0 = getelementptr inbounds [4096 x i8], ptr %htmp, i32 0, i32 %vi0
  %vpu = getelementptr inbounds [4096 x i8], ptr %htmp, i32 0, i32 %viu
  %vpd = getelementptr inbounds [4096 x i8], ptr %htmp, i32 0, i32 %vid
  %vb0 = load <16 x i8>, ptr %vp0, align 16
  %vbu = load <16 x i8>, ptr %vpu, align 16
  %vbd = load <16 x i8>, ptr %vpd, align 16
  %vv0 = zext <16 x i8> %vb0 to <16 x i16>
  %vvu = zext <16 x i8> %vbu to <16 x i16>
  %vvd = zext <16 x i8> %vbd to <16 x i16>
  %vsud = add <16 x i16> %vvu, %vvd
  %vv02 = shl <16 x i16> %vv0, splat (i16 1)
  %vsum2 = add <16 x i16> %vsud, %vv02
  br i1 %light_b, label %vx_light, label %vx_med
vx_light:
  %vv04 = shl <16 x i16> %vv0, splat (i16 2)
  %vsum6 = add <16 x i16> %vsum2, %vv04
  %vs6r = add <16 x i16> %vsum6, splat (i16 4)
  %vvl = lshr <16 x i16> %vs6r, splat (i16 3)
  br label %vx_end
vx_med:
  %vs2r = add <16 x i16> %vsum2, splat (i16 2)
  %vvm = lshr <16 x i16> %vs2r, splat (i16 2)
  br label %vx_end
vx_end:
  %vv16 = phi <16 x i16> [ %vvl, %vx_light ], [ %vvm, %vx_med ]
  %vs8 = trunc <16 x i16> %vv16 to <16 x i8>
  %vdo = add i32 %vdrow, %vi
  %vpo = getelementptr inbounds i8, ptr %dst_buf, i32 %vdo
  store <16 x i8> %vs8, ptr %vpo, align 1
  %vin = add i32 %vi, 16
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %vx, label %vye
vye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %vy, label %done
done:
  ret void
}

define internal i64 @qt_blk_sse_u8(ptr %src, i32 %sstr, ptr %pred, i32 %pstr, i32 %bw, i32 %bh) {
entry:
  br label %sy
sy:
  %j = phi i32 [ 0, %entry ], [ %jn, %sye ]
  %acc_y = phi <16 x i32> [ zeroinitializer, %entry ], [ %acc_x, %sye ]
  %srow = mul i32 %j, %sstr
  %prow = mul i32 %j, %pstr
  br label %sx
sx:
  %i = phi i32 [ 0, %sy ], [ %in, %sx ]
  %acc_c = phi <16 x i32> [ %acc_y, %sy ], [ %acc_x, %sx ]
  %si = add i32 %srow, %i
  %pi = add i32 %prow, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %si
  %pp = getelementptr inbounds i8, ptr %pred, i32 %pi
  %vs8 = load <16 x i8>, ptr %ps, align 1
  %vp8 = load <16 x i8>, ptr %pp, align 1
  %vs = zext <16 x i8> %vs8 to <16 x i32>
  %vp = zext <16 x i8> %vp8 to <16 x i32>
  %d = sub <16 x i32> %vs, %vp
  %d2 = mul <16 x i32> %d, %d
  %acc_x = add <16 x i32> %acc_c, %d2
  %in = add i32 %i, 16
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %sx, label %sye
sye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %sy, label %red
red:
  %sum32 = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %acc_x)
  %sum64 = zext i32 %sum32 to i64
  ret i64 %sum64
}

declare i32 @llvm.vector.reduce.add.v16i32(<16 x i32>)

; 16-wide SIMD Horizontal-only [1,2,1]/4 pass (safe in-place src_buf == dst_buf)
define internal void @qt_mc_smooth_h(
    ptr %src_buf, i32 %src_stride, ptr %dst_buf, i32 %dst_stride, i32 %bw, i32 %bh) {
entry:
  %rpad = alloca [66 x i8], align 16
  %bwm1 = sub i32 %bw, 1
  %bw64 = zext i32 %bw to i64
  %p_rpad1 = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 1
  %bwp1 = add i32 %bw, 1
  %p_rpad_e = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 %bwp1
  br label %hy
hy:
  %j = phi i32 [ 0, %entry ], [ %jn, %hye ]
  %srow = mul i32 %j, %src_stride
  %p_srow = getelementptr inbounds i8, ptr %src_buf, i32 %srow
  %b_first = load i8, ptr %p_srow, align 1
  store i8 %b_first, ptr %rpad, align 16
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_rpad1, ptr align 1 %p_srow, i64 %bw64, i1 false)
  %p_slast = getelementptr inbounds i8, ptr %p_srow, i32 %bwm1
  %b_last = load i8, ptr %p_slast, align 1
  store i8 %b_last, ptr %p_rpad_e, align 1
  %drow = mul i32 %j, %dst_stride
  br label %hx
hx:
  %i = phi i32 [ 0, %hy ], [ %in, %hx ]
  %ip1 = add i32 %i, 1
  %ip2 = add i32 %i, 2
  %pl = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 %i
  %pc = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 %ip1
  %pr = getelementptr inbounds [66 x i8], ptr %rpad, i32 0, i32 %ip2
  %vl8 = load <16 x i8>, ptr %pl, align 1
  %vc8 = load <16 x i8>, ptr %pc, align 1
  %vr8 = load <16 x i8>, ptr %pr, align 1
  %vl = zext <16 x i8> %vl8 to <16 x i16>
  %vc = zext <16 x i8> %vc8 to <16 x i16>
  %vr = zext <16 x i8> %vr8 to <16 x i16>
  %slr = add <16 x i16> %vl, %vr
  %vc2 = shl <16 x i16> %vc, splat (i16 1)
  %sum2 = add <16 x i16> %slr, %vc2
  %s2r = add <16 x i16> %sum2, splat (i16 2)
  %vh16 = lshr <16 x i16> %s2r, splat (i16 2)
  %vh8 = trunc <16 x i16> %vh16 to <16 x i8>
  %di = add i32 %drow, %i
  %pd = getelementptr inbounds i8, ptr %dst_buf, i32 %di
  store <16 x i8> %vh8, ptr %pd, align 1
  %in = add i32 %i, 16
  %hc = icmp slt i32 %in, %bw
  br i1 %hc, label %hx, label %hye
hye:
  %jn = add i32 %j, 1
  %hyc = icmp slt i32 %jn, %bh
  br i1 %hyc, label %hy, label %done
done:
  ret void
}

; 16-wide SIMD Vertical-only [1,2,1]/4 pass (safe in-place src_buf == dst_buf)
define internal void @qt_mc_smooth_v(
    ptr %src_buf, i32 %src_stride, ptr %dst_buf, i32 %dst_stride, i32 %bw, i32 %bh) {
entry:
  %htmp = alloca [4096 x i8], align 16
  %bhm1 = sub i32 %bh, 1
  %bw64 = zext i32 %bw to i64
  br label %cp
cp:
  %cj = phi i32 [ 0, %entry ], [ %cjn, %cp ]
  %srow = mul i32 %cj, %src_stride
  %drow = mul i32 %cj, %bw
  %ps = getelementptr inbounds i8, ptr %src_buf, i32 %srow
  %pd = getelementptr inbounds [4096 x i8], ptr %htmp, i32 0, i32 %drow
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %pd, ptr align 1 %ps, i64 %bw64, i1 false)
  %cjn = add i32 %cj, 1
  %cpc = icmp slt i32 %cjn, %bh
  br i1 %cpc, label %cp, label %vy
vy:
  %vj = phi i32 [ 0, %cp ], [ %vjn, %vye ]
  %jm1_0 = sub i32 %vj, 1
  %jp1_0 = add i32 %vj, 1
  %jm1 = call i32 @qt_clamp(i32 %jm1_0, i32 0, i32 %bhm1)
  %jp1 = call i32 @qt_clamp(i32 %jp1_0, i32 0, i32 %bhm1)
  %vr0 = mul i32 %vj, %bw
  %vru = mul i32 %jm1, %bw
  %vrd = mul i32 %jp1, %bw
  %vdrow = mul i32 %vj, %dst_stride
  br label %vx
vx:
  %vi = phi i32 [ 0, %vy ], [ %vin, %vx ]
  %vi0 = add i32 %vr0, %vi
  %viu = add i32 %vru, %vi
  %vid = add i32 %vrd, %vi
  %vp0 = getelementptr inbounds [4096 x i8], ptr %htmp, i32 0, i32 %vi0
  %vpu = getelementptr inbounds [4096 x i8], ptr %htmp, i32 0, i32 %viu
  %vpd = getelementptr inbounds [4096 x i8], ptr %htmp, i32 0, i32 %vid
  %vb0 = load <16 x i8>, ptr %vp0, align 16
  %vbu = load <16 x i8>, ptr %vpu, align 16
  %vbd = load <16 x i8>, ptr %vpd, align 16
  %vv0 = zext <16 x i8> %vb0 to <16 x i16>
  %vvu = zext <16 x i8> %vbu to <16 x i16>
  %vvd = zext <16 x i8> %vbd to <16 x i16>
  %vsud = add <16 x i16> %vvu, %vvd
  %vv02 = shl <16 x i16> %vv0, splat (i16 1)
  %vsum2 = add <16 x i16> %vsud, %vv02
  %vs2r = add <16 x i16> %vsum2, splat (i16 2)
  %vv16 = lshr <16 x i16> %vs2r, splat (i16 2)
  %vs8 = trunc <16 x i16> %vv16 to <16 x i8>
  %vdo = add i32 %vdrow, %vi
  %vpo = getelementptr inbounds i8, ptr %dst_buf, i32 %vdo
  store <16 x i8> %vs8, ptr %vpo, align 1
  %vin = add i32 %vi, 16
  %vxc = icmp slt i32 %vin, %bw
  br i1 %vxc, label %vx, label %vye
vye:
  %vjn = add i32 %vj, 1
  %vyc = icmp slt i32 %vjn, %bh
  br i1 %vyc, label %vy, label %done
done:
  ret void
}

; AV2 InterIntra <16 x i16> SIMD Blend: mode=0 -> (3*MC + Planar + 2)>>2, mode=1 -> (MC + Planar + 1)>>1
define internal void @qt_interintra_blend(
    ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh,
    ptr %dst, i32 %dst_str, i32 %is_50) {
entry:
  %has_t = icmp sgt i32 %y, 0
  %has_l = icmp sgt i32 %x, 0
  %both  = and i1 %has_t, %has_l
  %ym1 = sub i32 %y, 1
  %trow = mul i32 %ym1, %w
  %tbase = add i32 %trow, %x
  %xm1 = sub i32 %x, 1
  %mode50 = icmp ne i32 %is_50, 0
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %ye ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %rbase = add i32 %row, %x
  %dbase = mul i32 %j, %dst_str
  br i1 %has_l, label %ld_l, label %no_l
ld_l:
  %li = add i32 %row, %xm1
  %pl = getelementptr inbounds i8, ptr %ref_io, i32 %li
  %bl = load i8, ptr %pl, align 1
  %vl16 = zext i8 %bl to i16
  br label %got_l
no_l:
  br label %got_l
got_l:
  %lv = phi i16 [ %vl16, %ld_l ], [ 128, %no_l ]
  %v_l0 = insertelement <16 x i16> poison, i16 %lv, i32 0
  %v_left = shufflevector <16 x i16> %v_l0, <16 x i16> poison, <16 x i32> zeroinitializer
  br label %xl
xl:
  %i = phi i32 [ 0, %got_l ], [ %in, %xl_e ]
  br i1 %has_t, label %ld_t, label %no_t
ld_t:
  %ti = add i32 %tbase, %i
  %pt = getelementptr inbounds i8, ptr %ref_io, i32 %ti
  %vt8 = load <16 x i8>, ptr %pt, align 1
  %vt16 = zext <16 x i8> %vt8 to <16 x i16>
  br label %got_t
no_t:
  br label %got_t
got_t:
  %v_top = phi <16 x i16> [ %vt16, %ld_t ], [ <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>, %no_t ]
  %v_tl = add <16 x i16> %v_top, %v_left
  %v_tl1 = add <16 x i16> %v_tl, <i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1>
  %v_avg = lshr <16 x i16> %v_tl1, <i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1>
  %v_in0 = select i1 %has_t, <16 x i16> %v_top, <16 x i16> %v_left
  %v_in = select i1 %both, <16 x i16> %v_avg, <16 x i16> %v_in0
  %ri = add i32 %rbase, %i
  %pr = getelementptr inbounds i8, ptr %ref_io, i32 %ri
  %vmc8 = load <16 x i8>, ptr %pr, align 1
  %vmc = zext <16 x i8> %vmc8 to <16 x i16>
  ; Mode 1 (AV2 Smooth Distance-Weighted InterIntra): w_in = clamp(40 - (i + j + lane), 0, 40) / 64
  %ij = add i32 %i, %j
  %ij16 = trunc i32 %ij to i16
  %vij0 = insertelement <16 x i16> poison, i16 %ij16, i32 0
  %vij  = shufflevector <16 x i16> %vij0, <16 x i16> poison, <16 x i32> zeroinitializer
  %vdist = add <16 x i16> %vij, <i16 0, i16 1, i16 2, i16 3, i16 4, i16 5, i16 6, i16 7, i16 8, i16 9, i16 10, i16 11, i16 12, i16 13, i16 14, i16 15>
  %vwin0 = sub <16 x i16> splat (i16 40), %vdist
  %vwin  = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vwin0, <16 x i16> zeroinitializer)
  %vwmc  = sub <16 x i16> splat (i16 64), %vwin
  %vp_mc = mul <16 x i16> %vwmc, %vmc
  %vp_in = mul <16 x i16> %vwin, %v_in
  %vdw_s = add <16 x i16> %vp_mc, %vp_in
  %vdw_r = add <16 x i16> %vdw_s, splat (i16 32)
  %v50   = lshr <16 x i16> %vdw_r, splat (i16 6)
  %vmc3 = mul <16 x i16> %vmc, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %v75_s = add <16 x i16> %vmc3, %v_in
  %v75_2 = add <16 x i16> %v75_s, <i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2>
  %v75 = lshr <16 x i16> %v75_2, <i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2, i16 2>
  %vout16 = select i1 %mode50, <16 x i16> %v50, <16 x i16> %v75
  %vout8 = trunc <16 x i16> %vout16 to <16 x i8>
  %di = add i32 %dbase, %i
  %pd = getelementptr inbounds i8, ptr %dst, i32 %di
  store <16 x i8> %vout8, ptr %pd, align 1
  br label %xl_e
xl_e:
  %in = add i32 %i, 16
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @qt_enc_try_smooth_mc(
    ptr %enc, ptr %bank, ptr %src, ptr %ref_io,
    i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %force_zero) {
entry:
  %ok_w = icmp sge i32 %bw, 32
  %ok_h = icmp sge i32 %bh, 32
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %chk_fz, label %ret_now
ret_now:
  ret void
chk_fz:
  %p_cdf = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 28, i32 0
  %is_fz = icmp ne i32 %force_zero, 0
  br i1 %is_fz, label %emit0, label %eval_s
eval_s:
  %sbuf1 = alloca [4096 x i8], align 16
  %sbuf2 = alloca [4096 x i8], align 16
  %sbuf3 = alloca [4096 x i8], align 16
  %sbuf4 = alloca [4096 x i8], align 16
  %sbuf5 = alloca [4096 x i8], align 16
  %sbuf6 = alloca [4096 x i8], align 16
  %sbuf7 = alloca [4096 x i8], align 16
  %yrow = mul i32 %y, %w
  %off0 = add i32 %yrow, %x
  %p_src0 = getelementptr inbounds i8, ptr %src, i32 %off0
  %p_ref0 = getelementptr inbounds i8, ptr %ref_io, i32 %off0
  call void @qt_mc_smooth_pass(ptr %p_ref0, i32 %w, ptr %sbuf1, i32 %bw, i32 %bw, i32 %bh, i32 1)
  call void @qt_mc_smooth_pass(ptr %p_ref0, i32 %w, ptr %sbuf2, i32 %bw, i32 %bw, i32 %bh, i32 0)
  call void @qt_mc_smooth_pass(ptr %sbuf2, i32 %bw, ptr %sbuf3, i32 %bw, i32 %bw, i32 %bh, i32 0)
  call void @qt_mc_smooth_h(ptr %p_ref0, i32 %w, ptr %sbuf4, i32 %bw, i32 %bw, i32 %bh)
  call void @qt_mc_smooth_v(ptr %p_ref0, i32 %w, ptr %sbuf5, i32 %bw, i32 %bw, i32 %bh)
  call void @qt_interintra_blend(ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, ptr %sbuf6, i32 %bw, i32 0)
  call void @qt_interintra_blend(ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, ptr %sbuf7, i32 %bw, i32 1)
  %e0 = call i64 @qt_blk_sse_u8(ptr %p_src0, i32 %w, ptr %p_ref0, i32 %w, i32 %bw, i32 %bh)
  %e1 = call i64 @qt_blk_sse_u8(ptr %p_src0, i32 %w, ptr %sbuf1, i32 %bw, i32 %bw, i32 %bh)
  %e2 = call i64 @qt_blk_sse_u8(ptr %p_src0, i32 %w, ptr %sbuf2, i32 %bw, i32 %bw, i32 %bh)
  %e3 = call i64 @qt_blk_sse_u8(ptr %p_src0, i32 %w, ptr %sbuf3, i32 %bw, i32 %bw, i32 %bh)
  %e4 = call i64 @qt_blk_sse_u8(ptr %p_src0, i32 %w, ptr %sbuf4, i32 %bw, i32 %bw, i32 %bh)
  %e5 = call i64 @qt_blk_sse_u8(ptr %p_src0, i32 %w, ptr %sbuf5, i32 %bw, i32 %bw, i32 %bh)
  %e6 = call i64 @qt_blk_sse_u8(ptr %p_src0, i32 %w, ptr %sbuf6, i32 %bw, i32 %bw, i32 %bh)
  %e7 = call i64 @qt_blk_sse_u8(ptr %p_src0, i32 %w, ptr %sbuf7, i32 %bw, i32 %bw, i32 %bh)
  %area32 = mul i32 %bw, %bh
  %area64 = zext i32 %area32 to i64
  %pen1 = shl i64 %area64, 1
  %pen2 = shl i64 %area64, 2
  %pen3 = shl i64 %area64, 3
  %c1 = add i64 %e1, %pen1
  %c2 = add i64 %e2, %pen2
  %c3 = add i64 %e3, %pen3
  %c4 = add i64 %e4, %pen1
  %c5 = add i64 %e5, %pen1
  %c6 = add i64 %e6, %pen1
  %c7 = add i64 %e7, %pen2
  %b1 = icmp slt i64 %c1, %e0
  %bc1 = select i1 %b1, i64 %c1, i64 %e0
  %bm1 = select i1 %b1, i32 1, i32 0
  %b2 = icmp slt i64 %c2, %bc1
  %bc2 = select i1 %b2, i64 %c2, i64 %bc1
  %bm2 = select i1 %b2, i32 2, i32 %bm1
  %b3 = icmp slt i64 %c3, %bc2
  %bc3 = select i1 %b3, i64 %c3, i64 %bc2
  %bm3 = select i1 %b3, i32 3, i32 %bm2
  %b4 = icmp slt i64 %c4, %bc3
  %bc4 = select i1 %b4, i64 %c4, i64 %bc3
  %bm4 = select i1 %b4, i32 4, i32 %bm3
  %b5 = icmp slt i64 %c5, %bc4
  %bc5 = select i1 %b5, i64 %c5, i64 %bc4
  %bm5 = select i1 %b5, i32 5, i32 %bm4
  %b6 = icmp slt i64 %c6, %bc5
  %bc6 = select i1 %b6, i64 %c6, i64 %bc5
  %bm6 = select i1 %b6, i32 6, i32 %bm5
  %b7 = icmp slt i64 %c7, %bc6
  %bm7 = select i1 %b7, i32 7, i32 %bm6
  %is0 = icmp eq i32 %bm7, 0
  br i1 %is0, label %emit0, label %emit_nz
emit0:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_cdf, i32 7)
  ret void
emit_nz:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %bm7, ptr %p_cdf, i32 7)
  %is1 = icmp eq i32 %bm7, 1
  %is2 = icmp eq i32 %bm7, 2
  %is3 = icmp eq i32 %bm7, 3
  %is4 = icmp eq i32 %bm7, 4
  %is5 = icmp eq i32 %bm7, 5
  %is6 = icmp eq i32 %bm7, 6
  %p67 = select i1 %is6, ptr %sbuf6, ptr %sbuf7
  %p567 = select i1 %is5, ptr %sbuf5, ptr %p67
  %p4567 = select i1 %is4, ptr %sbuf4, ptr %p567
  %p34567 = select i1 %is3, ptr %sbuf3, ptr %p4567
  %p234567 = select i1 %is2, ptr %sbuf2, ptr %p34567
  %psel = select i1 %is1, ptr %sbuf1, ptr %p234567
  %bw64 = zext i32 %bw to i64
  br label %cy
cy:
  %cj = phi i32 [ 0, %emit_nz ], [ %cjn, %cy ]
  %crow = mul i32 %cj, %w
  %csrow = mul i32 %cj, %bw
  %cdst = getelementptr inbounds i8, ptr %p_ref0, i32 %crow
  %csrc = getelementptr inbounds i8, ptr %psel, i32 %csrow
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cdst, ptr align 1 %csrc, i64 %bw64, i1 false)
  %cjn = add i32 %cj, 1
  %cyc = icmp slt i32 %cjn, %bh
  br i1 %cyc, label %cy, label %ret_now
}

define internal void @qt_dec_maybe_smooth_mc(
    ptr %dec, ptr %bank, ptr %ref_io,
    i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh) {
entry:
  %ok_w = icmp sge i32 %bw, 32
  %ok_h = icmp sge i32 %bh, 32
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %dec_f, label %ret_now
ret_now:
  ret void
dec_f:
  %p_cdf = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 28, i32 0
  %us = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_cdf, i32 7)
  %do_s = icmp ne i32 %us, 0
  br i1 %do_s, label %apply_s, label %ret_now
apply_s:
  %yrow = mul i32 %y, %w
  %off0 = add i32 %yrow, %x
  %p_ref0 = getelementptr inbounds i8, ptr %ref_io, i32 %off0
  %is1 = icmp eq i32 %us, 1
  br i1 %is1, label %do_1, label %chk_2
do_1:
  call void @qt_mc_smooth_pass(ptr %p_ref0, i32 %w, ptr %p_ref0, i32 %w, i32 %bw, i32 %bh, i32 1)
  ret void
chk_2:
  %is2 = icmp eq i32 %us, 2
  br i1 %is2, label %do_2, label %chk_3
do_2:
  call void @qt_mc_smooth_pass(ptr %p_ref0, i32 %w, ptr %p_ref0, i32 %w, i32 %bw, i32 %bh, i32 0)
  ret void
chk_3:
  %is3 = icmp eq i32 %us, 3
  br i1 %is3, label %do_3, label %chk_4
do_3:
  %sbuf = alloca [4096 x i8], align 16
  call void @qt_mc_smooth_pass(ptr %p_ref0, i32 %w, ptr %sbuf, i32 %bw, i32 %bw, i32 %bh, i32 0)
  call void @qt_mc_smooth_pass(ptr %sbuf, i32 %bw, ptr %p_ref0, i32 %w, i32 %bw, i32 %bh, i32 0)
  ret void
chk_4:
  %is4 = icmp eq i32 %us, 4
  br i1 %is4, label %do_4, label %chk_5
do_4:
  call void @qt_mc_smooth_h(ptr %p_ref0, i32 %w, ptr %p_ref0, i32 %w, i32 %bw, i32 %bh)
  ret void
chk_5:
  %is5 = icmp eq i32 %us, 5
  br i1 %is5, label %do_5, label %chk_6
do_5:
  call void @qt_mc_smooth_v(ptr %p_ref0, i32 %w, ptr %p_ref0, i32 %w, i32 %bw, i32 %bh)
  ret void
chk_6:
  %is6 = icmp eq i32 %us, 6
  %m50 = select i1 %is6, i32 0, i32 1
  call void @qt_interintra_blend(ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, ptr %p_ref0, i32 %w, i32 %m50)
  ret void
}

; ============================================================================
; In-Loop 4-Tap Edge-Adaptive Deblocking Filter (bit-exact in enc & dec)
; ============================================================================
define internal void @qt_deblock_plane(ptr %buf, i32 %w, i32 %h, i32 %qstep, i32 %lbr_flt) {
entry:
  %db_lbr = icmp ne i32 %lbr_flt, 0
  %db_step = select i1 %db_lbr, i32 16, i32 32
  %db_thmax = select i1 %db_lbr, i32 52, i32 36
  %db_lmmax = select i1 %db_lbr, i32 22, i32 16
  %t0 = sdiv i32 %qstep, 3
  %thresh = call i32 @qt_clamp(i32 %t0, i32 6, i32 %db_thmax)
  %th2 = lshr i32 %thresh, 1
  %l0 = lshr i32 %qstep, 3
  %lim = call i32 @qt_clamp(i32 %l0, i32 2, i32 %db_lmmax)
  %nlim = sub i32 0, %lim
  %w_m2 = sub i32 %w, 2
  %h_m2 = sub i32 %h, 2
  %ok_v = icmp sgt i32 %w_m2, %db_step
  br i1 %ok_v, label %v_y, label %h_chk

; Vertical edges at x = step, 2*step, ... (32 standard, 16 low-bitrate)
v_y:
  %vy = phi i32 [ 0, %entry ], [ %vyn, %v_ye ]
  %vrow = mul i32 %vy, %w
  br label %v_x
v_x:
  %vx = phi i32 [ %db_step, %v_y ], [ %vxn, %v_xe ]
  %vi = add i32 %vrow, %vx
  %vm2 = sub i32 %vi, 2
  %vm1 = sub i32 %vi, 1
  %vp1 = add i32 %vi, 1
  %pp1 = getelementptr inbounds i8, ptr %buf, i32 %vm2
  %pp0 = getelementptr inbounds i8, ptr %buf, i32 %vm1
  %pq0 = getelementptr inbounds i8, ptr %buf, i32 %vi
  %pq1 = getelementptr inbounds i8, ptr %buf, i32 %vp1
  %b_p1 = load i8, ptr %pp1, align 1
  %b_p0 = load i8, ptr %pp0, align 1
  %b_q0 = load i8, ptr %pq0, align 1
  %b_q1 = load i8, ptr %pq1, align 1
  %p1 = zext i8 %b_p1 to i32
  %p0 = zext i8 %b_p0 to i32
  %q0 = zext i8 %b_q0 to i32
  %q1 = zext i8 %b_q1 to i32
  %d0 = sub i32 %q0, %p0
  %ad0 = call i32 @qt_abs(i32 %d0)
  %c0 = icmp slt i32 %ad0, %thresh
  br i1 %c0, label %v_c1, label %v_xe
v_c1:
  %dp = sub i32 %p1, %p0
  %dq = sub i32 %q1, %q0
  %adp = call i32 @qt_abs(i32 %dp)
  %adq = call i32 @qt_abs(i32 %dq)
  %c1 = icmp slt i32 %adp, %th2
  %c2 = icmp slt i32 %adq, %th2
  %c12 = and i1 %c1, %c2
  br i1 %c12, label %v_f, label %v_xe
v_f:
  %t3 = mul i32 %d0, 3
  %dq1 = sub i32 %q1, %p1
  %num = sub i32 %t3, %dq1
  %num4 = add i32 %num, 4
  %sh = ashr i32 %num4, 3
  %dl = call i32 @qt_clamp(i32 %sh, i32 %nlim, i32 %lim)
  %dl2 = ashr i32 %dl, 1
  %p0a = add i32 %p0, %dl
  %q0a = sub i32 %q0, %dl
  %p1a = add i32 %p1, %dl2
  %q1a = sub i32 %q1, %dl2
  %p0c = call i32 @qt_clamp255(i32 %p0a)
  %q0c = call i32 @qt_clamp255(i32 %q0a)
  %p1c = call i32 @qt_clamp255(i32 %p1a)
  %q1c = call i32 @qt_clamp255(i32 %q1a)
  %p0b = trunc i32 %p0c to i8
  %q0b = trunc i32 %q0c to i8
  %p1b = trunc i32 %p1c to i8
  %q1b = trunc i32 %q1c to i8
  store i8 %p0b, ptr %pp0, align 1
  store i8 %q0b, ptr %pq0, align 1
  store i8 %p1b, ptr %pp1, align 1
  store i8 %q1b, ptr %pq1, align 1
  br label %v_xe
v_xe:
  %vxn = add i32 %vx, %db_step
  %vxc = icmp slt i32 %vxn, %w_m2
  br i1 %vxc, label %v_x, label %v_ye
v_ye:
  %vyn = add i32 %vy, 1
  %vyc = icmp slt i32 %vyn, %h
  br i1 %vyc, label %v_y, label %h_chk

; Horizontal edges at y = step, 2*step, ... (<16 x i16> bit-exact SIMD + scalar tail)
h_chk:
  %ok_h = icmp sgt i32 %h_m2, %db_step
  br i1 %ok_h, label %h_prep, label %done
h_prep:
  %th16 = trunc i32 %thresh to i16
  %th2_16 = trunc i32 %th2 to i16
  %lim16 = trunc i32 %lim to i16
  %nlim16 = trunc i32 %nlim to i16
  %v_th0 = insertelement <16 x i16> poison, i16 %th16, i32 0
  %v_th = shufflevector <16 x i16> %v_th0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_th20 = insertelement <16 x i16> poison, i16 %th2_16, i32 0
  %v_th2 = shufflevector <16 x i16> %v_th20, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_lim0 = insertelement <16 x i16> poison, i16 %lim16, i32 0
  %v_lim = shufflevector <16 x i16> %v_lim0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_nlim0 = insertelement <16 x i16> poison, i16 %nlim16, i32 0
  %v_nlim = shufflevector <16 x i16> %v_nlim0, <16 x i16> poison, <16 x i32> zeroinitializer
  %w_v = and i32 %w, -16
  %has_hv = icmp sgt i32 %w_v, 0
  br label %h_y
h_y:
  %hy = phi i32 [ %db_step, %h_prep ], [ %hyn, %h_ye ]
  %hym2 = sub i32 %hy, 2
  %hym1 = sub i32 %hy, 1
  %hyp1 = add i32 %hy, 1
  %rm2 = mul i32 %hym2, %w
  %rm1 = mul i32 %hym1, %w
  %r0  = mul i32 %hy, %w
  %rp1 = mul i32 %hyp1, %w
  br i1 %has_hv, label %h_xv, label %h_xt_chk
h_xv:
  %hxv = phi i32 [ 0, %h_y ], [ %hxvn, %h_xv ]
  %hm2v = add i32 %rm2, %hxv
  %hm1v = add i32 %rm1, %hxv
  %h0v  = add i32 %r0,  %hxv
  %vhp1 = add i32 %rp1, %hxv
  %vpp1 = getelementptr inbounds i8, ptr %buf, i32 %hm2v
  %vpp0 = getelementptr inbounds i8, ptr %buf, i32 %hm1v
  %vpq0 = getelementptr inbounds i8, ptr %buf, i32 %h0v
  %vpq1 = getelementptr inbounds i8, ptr %buf, i32 %vhp1
  %vp1_8 = load <16 x i8>, ptr %vpp1, align 1
  %vp0_8 = load <16 x i8>, ptr %vpp0, align 1
  %vq0_8 = load <16 x i8>, ptr %vpq0, align 1
  %vq1_8 = load <16 x i8>, ptr %vpq1, align 1
  %hvp1 = zext <16 x i8> %vp1_8 to <16 x i16>
  %vp0 = zext <16 x i8> %vp0_8 to <16 x i16>
  %vq0 = zext <16 x i8> %vq0_8 to <16 x i16>
  %vq1 = zext <16 x i8> %vq1_8 to <16 x i16>
  %vd0 = sub <16 x i16> %vq0, %vp0
  %vad0 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd0, i1 false)
  %hvm0 = icmp slt <16 x i16> %vad0, %v_th
  %vdp = sub <16 x i16> %hvp1, %vp0
  %vdq = sub <16 x i16> %vq1, %vq0
  %vadp = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vdp, i1 false)
  %vadq = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vdq, i1 false)
  %hvm1 = icmp slt <16 x i16> %vadp, %v_th2
  %hvm2 = icmp slt <16 x i16> %vadq, %v_th2
  %hvm12 = and <16 x i1> %hvm1, %hvm2
  %hvm = and <16 x i1> %hvm0, %hvm12
  %vt3 = mul <16 x i16> %vd0, splat (i16 3)
  %vdq1 = sub <16 x i16> %vq1, %hvp1
  %vnum = sub <16 x i16> %vt3, %vdq1
  %vnum4 = add <16 x i16> %vnum, splat (i16 4)
  %vsh = ashr <16 x i16> %vnum4, splat (i16 3)
  %vcl0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vsh, <16 x i16> %v_nlim)
  %vcl = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %vcl0, <16 x i16> %v_lim)
  %vdl = select <16 x i1> %hvm, <16 x i16> %vcl, <16 x i16> zeroinitializer
  %vdl2 = ashr <16 x i16> %vdl, splat (i16 1)
  %vp0a = add <16 x i16> %vp0, %vdl
  %vq0a = sub <16 x i16> %vq0, %vdl
  %vp1a = add <16 x i16> %hvp1, %vdl2
  %vq1a = sub <16 x i16> %vq1, %vdl2
  %vp0b = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vp0a)
  %vq0b = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vq0a)
  %vp1b = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vp1a)
  %vq1b = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vq1a)
  store <16 x i8> %vp0b, ptr %vpp0, align 1
  store <16 x i8> %vq0b, ptr %vpq0, align 1
  store <16 x i8> %vp1b, ptr %vpp1, align 1
  store <16 x i8> %vq1b, ptr %vpq1, align 1
  %hxvn = add i32 %hxv, 16
  %hxvc = icmp slt i32 %hxvn, %w_v
  br i1 %hxvc, label %h_xv, label %h_xt_chk
h_xt_chk:
  %hx_rem = icmp slt i32 %w_v, %w
  br i1 %hx_rem, label %h_x, label %h_ye
h_x:
  %hx = phi i32 [ %w_v, %h_xt_chk ], [ %hxn, %h_xe ]
  %hm2 = add i32 %rm2, %hx
  %hm1 = add i32 %rm1, %hx
  %h0  = add i32 %r0,  %hx
  %hp1 = add i32 %rp1, %hx
  %hpp1 = getelementptr inbounds i8, ptr %buf, i32 %hm2
  %hpp0 = getelementptr inbounds i8, ptr %buf, i32 %hm1
  %hpq0 = getelementptr inbounds i8, ptr %buf, i32 %h0
  %hpq1 = getelementptr inbounds i8, ptr %buf, i32 %hp1
  %hb_p1 = load i8, ptr %hpp1, align 1
  %hb_p0 = load i8, ptr %hpp0, align 1
  %hb_q0 = load i8, ptr %hpq0, align 1
  %hb_q1 = load i8, ptr %hpq1, align 1
  %hp1v = zext i8 %hb_p1 to i32
  %hp0v = zext i8 %hb_p0 to i32
  %hq0v = zext i8 %hb_q0 to i32
  %hq1v = zext i8 %hb_q1 to i32
  %hd0 = sub i32 %hq0v, %hp0v
  %had0 = call i32 @qt_abs(i32 %hd0)
  %hc0 = icmp slt i32 %had0, %thresh
  br i1 %hc0, label %h_c1, label %h_xe
h_c1:
  %hdp = sub i32 %hp1v, %hp0v
  %hdq = sub i32 %hq1v, %hq0v
  %hadp = call i32 @qt_abs(i32 %hdp)
  %hadq = call i32 @qt_abs(i32 %hdq)
  %hc1 = icmp slt i32 %hadp, %th2
  %hc2 = icmp slt i32 %hadq, %th2
  %hc12 = and i1 %hc1, %hc2
  br i1 %hc12, label %h_f, label %h_xe
h_f:
  %ht3 = mul i32 %hd0, 3
  %hdq1 = sub i32 %hq1v, %hp1v
  %hnum = sub i32 %ht3, %hdq1
  %hnum4 = add i32 %hnum, 4
  %hsh = ashr i32 %hnum4, 3
  %hdl = call i32 @qt_clamp(i32 %hsh, i32 %nlim, i32 %lim)
  %hdl2 = ashr i32 %hdl, 1
  %hp0a = add i32 %hp0v, %hdl
  %hq0a = sub i32 %hq0v, %hdl
  %hp1a = add i32 %hp1v, %hdl2
  %hq1a = sub i32 %hq1v, %hdl2
  %hp0c = call i32 @qt_clamp255(i32 %hp0a)
  %hq0c = call i32 @qt_clamp255(i32 %hq0a)
  %hp1c = call i32 @qt_clamp255(i32 %hp1a)
  %hq1c = call i32 @qt_clamp255(i32 %hq1a)
  %hp0b = trunc i32 %hp0c to i8
  %hq0b = trunc i32 %hq0c to i8
  %hp1b = trunc i32 %hp1c to i8
  %hq1b = trunc i32 %hq1c to i8
  store i8 %hp0b, ptr %hpp0, align 1
  store i8 %hq0b, ptr %hpq0, align 1
  store i8 %hp1b, ptr %hpp1, align 1
  store i8 %hq1b, ptr %hpq1, align 1
  br label %h_xe
h_xe:
  %hxn = add i32 %hx, 1
  %hxc = icmp slt i32 %hxn, %w
  br i1 %hxc, label %h_x, label %h_ye
h_ye:
  %hyn = add i32 %hy, %db_step
  %hyc = icmp slt i32 %hyn, %h_m2
  br i1 %hyc, label %h_y, label %done
done:
  ret void
}

; Cross-Tile Horizontal Seam Deblocking (<16 x i16> SIMD on y = step_h, 2*step_h, ...)
define internal void @qt_deblock_seams_plane(ptr %buf, i32 %w, i32 %h, i32 %step_h, i32 %qstep) {
entry:
  %ok_sh = icmp sge i32 %step_h, 4
  %h_m2 = sub i32 %h, 2
  %ok_h = icmp slt i32 %step_h, %h_m2
  %ok = and i1 %ok_sh, %ok_h
  br i1 %ok, label %prep, label %done
prep:
  %t0 = sdiv i32 %qstep, 3
  %thresh = call i32 @qt_clamp(i32 %t0, i32 6, i32 36)
  %th2 = lshr i32 %thresh, 1
  %l0 = lshr i32 %qstep, 3
  %lim = call i32 @qt_clamp(i32 %l0, i32 2, i32 16)
  %nlim = sub i32 0, %lim
  %th16 = trunc i32 %thresh to i16
  %th2_16 = trunc i32 %th2 to i16
  %lim16 = trunc i32 %lim to i16
  %nlim16 = trunc i32 %nlim to i16
  %v_th0 = insertelement <16 x i16> poison, i16 %th16, i32 0
  %v_th = shufflevector <16 x i16> %v_th0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_th20 = insertelement <16 x i16> poison, i16 %th2_16, i32 0
  %v_th2 = shufflevector <16 x i16> %v_th20, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_lim0 = insertelement <16 x i16> poison, i16 %lim16, i32 0
  %v_lim = shufflevector <16 x i16> %v_lim0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v_nlim0 = insertelement <16 x i16> poison, i16 %nlim16, i32 0
  %v_nlim = shufflevector <16 x i16> %v_nlim0, <16 x i16> poison, <16 x i32> zeroinitializer
  %w_v = and i32 %w, -16
  %has_hv = icmp sgt i32 %w_v, 0
  br label %h_y
h_y:
  %hy = phi i32 [ %step_h, %prep ], [ %hyn, %h_ye ]
  %hym2 = sub i32 %hy, 2
  %hym1 = sub i32 %hy, 1
  %hyp1 = add i32 %hy, 1
  %rm2 = mul i32 %hym2, %w
  %rm1 = mul i32 %hym1, %w
  %r0  = mul i32 %hy, %w
  %rp1 = mul i32 %hyp1, %w
  br i1 %has_hv, label %h_xv, label %h_ye
h_xv:
  %hxv = phi i32 [ 0, %h_y ], [ %hxvn, %h_xv ]
  %hm2v = add i32 %rm2, %hxv
  %hm1v = add i32 %rm1, %hxv
  %h0v  = add i32 %r0,  %hxv
  %vhp1 = add i32 %rp1, %hxv
  %vpp1 = getelementptr inbounds i8, ptr %buf, i32 %hm2v
  %vpp0 = getelementptr inbounds i8, ptr %buf, i32 %hm1v
  %vpq0 = getelementptr inbounds i8, ptr %buf, i32 %h0v
  %vpq1 = getelementptr inbounds i8, ptr %buf, i32 %vhp1
  %vp1_8 = load <16 x i8>, ptr %vpp1, align 1
  %vp0_8 = load <16 x i8>, ptr %vpp0, align 1
  %vq0_8 = load <16 x i8>, ptr %vpq0, align 1
  %vq1_8 = load <16 x i8>, ptr %vpq1, align 1
  %hvp1 = zext <16 x i8> %vp1_8 to <16 x i16>
  %vp0 = zext <16 x i8> %vp0_8 to <16 x i16>
  %vq0 = zext <16 x i8> %vq0_8 to <16 x i16>
  %vq1 = zext <16 x i8> %vq1_8 to <16 x i16>
  %vd0 = sub <16 x i16> %vq0, %vp0
  %vad0 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd0, i1 false)
  %hvm0 = icmp slt <16 x i16> %vad0, %v_th
  %vdp = sub <16 x i16> %hvp1, %vp0
  %vdq = sub <16 x i16> %vq1, %vq0
  %vadp = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vdp, i1 false)
  %vadq = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vdq, i1 false)
  %hvm1 = icmp slt <16 x i16> %vadp, %v_th2
  %hvm2 = icmp slt <16 x i16> %vadq, %v_th2
  %hvm12 = and <16 x i1> %hvm1, %hvm2
  %hvm = and <16 x i1> %hvm0, %hvm12
  %vt3 = mul <16 x i16> %vd0, splat (i16 3)
  %vdq1 = sub <16 x i16> %vq1, %hvp1
  %vnum = sub <16 x i16> %vt3, %vdq1
  %vnum4 = add <16 x i16> %vnum, splat (i16 4)
  %vsh = ashr <16 x i16> %vnum4, splat (i16 3)
  %vcl0 = call <16 x i16> @llvm.smax.v16i16(<16 x i16> %vsh, <16 x i16> %v_nlim)
  %vcl = call <16 x i16> @llvm.smin.v16i16(<16 x i16> %vcl0, <16 x i16> %v_lim)
  %vdl = select <16 x i1> %hvm, <16 x i16> %vcl, <16 x i16> zeroinitializer
  %vdl2 = ashr <16 x i16> %vdl, splat (i16 1)
  %vp0a = add <16 x i16> %vp0, %vdl
  %vq0a = sub <16 x i16> %vq0, %vdl
  %vp1a = add <16 x i16> %hvp1, %vdl2
  %vq1a = sub <16 x i16> %vq1, %vdl2
  %vp0b = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vp0a)
  %vq0b = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vq0a)
  %vp1b = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vp1a)
  %vq1b = call <16 x i8> @qt_clamp255_v16(<16 x i16> %vq1a)
  store <16 x i8> %vp0b, ptr %vpp0, align 1
  store <16 x i8> %vq0b, ptr %vpq0, align 1
  store <16 x i8> %vp1b, ptr %vpp1, align 1
  store <16 x i8> %vq1b, ptr %vpq1, align 1
  %hxvn = add i32 %hxv, 16
  %hxvc = icmp slt i32 %hxvn, %w_v
  br i1 %hxvc, label %h_xv, label %h_ye
h_ye:
  %hyn = add i32 %hy, %step_h
  %hyc = icmp slt i32 %hyn, %h_m2
  br i1 %hyc, label %h_y, label %done
done:
  ret void
}

define void @av2_qt_deblock_tile_seams(
    ptr %ry, ptr %ru, ptr %rv,
    i32 %w, i32 %h, i32 %step_h, i32 %base_q) {
entry:
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)
  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  %c_sh = lshr i32 %step_h, 1
  call void @qt_deblock_seams_plane(ptr %ry, i32 %w, i32 %h, i32 %step_h, i32 %qstep)
  call void @qt_deblock_seams_plane(ptr %ru, i32 %cw, i32 %ch, i32 %c_sh, i32 %qstep)
  call void @qt_deblock_seams_plane(ptr %rv, i32 %cw, i32 %ch, i32 %c_sh, i32 %qstep)
  ret void
}

; ============================================================================
; Intra Keyframe Quadtree Encoder & Decoder (Planar Pred + Coarse 4x4 DCT)
; ============================================================================
define internal void @qt_enc_i_node(
    ptr %enc, ptr %bank, ptr %txb_cdf,
    ptr %src, ptr %rec, i32 %w, i32 %h,
    i32 %x, i32 %y, i32 %sz, i32 %depth,
    i32 %qstep, i32 %split_th) {
entry:
  %rx_rem = sub i32 %w, %x
  %ry_rem = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rx_rem)
  %bh = call i32 @qt_min(i32 %sz, i32 %ry_rem)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %calc_mean, label %ret_now
ret_now:
  ret void

calc_mean:
  %big = icmp sge i32 %sz, 32
  %step = select i1 %big, i32 2, i32 1
  br label %my
my:
  %j = phi i32 [ 0, %calc_mean ], [ %jn, %my_e ]
  %sum_y = phi i32 [ 0, %calc_mean ], [ %sum_x, %my_e ]
  %cnt_y = phi i32 [ 0, %calc_mean ], [ %cnt_x, %my_e ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  br label %mx
mx:
  %i = phi i32 [ 0, %my ], [ %in, %mx ]
  %sum_c = phi i32 [ %sum_y, %my ], [ %sum_x, %mx ]
  %cnt_c = phi i32 [ %cnt_y, %my ], [ %cnt_x, %mx ]
  %idx = add i32 %base, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %idx
  %bv = load i8, ptr %ps, align 1
  %vv = zext i8 %bv to i32
  %sum_x = add i32 %sum_c, %vv
  %cnt_x = add i32 %cnt_c, 1
  %in = add i32 %i, %step
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %mx, label %my_e
my_e:
  %jn = add i32 %j, %step
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %my, label %got_mean

got_mean:
  %mean = sdiv i32 %sum_x, %cnt_x
  %can_split = icmp sgt i32 %sz, 4
  br i1 %can_split, label %calc_mad, label %do_leaf

calc_mad:
  br label %dy
dy:
  %dj = phi i32 [ 0, %calc_mad ], [ %djn, %dy_e ]
  %mad_y = phi i32 [ 0, %calc_mad ], [ %mad_x, %dy_e ]
  %dyy = add i32 %y, %dj
  %drow = mul i32 %dyy, %w
  %dbase = add i32 %drow, %x
  br label %dx
dx:
  %di = phi i32 [ 0, %dy ], [ %din, %dx ]
  %mad_c = phi i32 [ %mad_y, %dy ], [ %mad_x, %dx ]
  %didx = add i32 %dbase, %di
  %dps = getelementptr inbounds i8, ptr %src, i32 %didx
  %dbv = load i8, ptr %dps, align 1
  %dvv = zext i8 %dbv to i32
  %df = sub i32 %dvv, %mean
  %adf = call i32 @qt_abs(i32 %df)
  %mad_x = add i32 %mad_c, %adf
  %din = add i32 %di, %step
  %dxc = icmp slt i32 %din, %bw
  br i1 %dxc, label %dx, label %dy_e
dy_e:
  %djn = add i32 %dj, %step
  %dyc = icmp slt i32 %djn, %bh
  br i1 %dyc, label %dy, label %decide_split

decide_split:
  %mad = sdiv i32 %mad_x, %cnt_x
  ; Keep 32x32 TX_32X32 on smooth/mid intra, allow 16x16 on sharp edges, avoid 8x8 shattering
  %i_is32 = icmp eq i32 %sz, 32
  %i_is16 = icmp eq i32 %sz, 16
  %i_is8  = icmp eq i32 %sz, 8
  %i_sph  = lshr i32 %split_th, 1
  %i_sp2  = shl i32 %split_th, 1
  %i_th32 = add i32 %i_sp2, %i_sph
  %i_th16 = add i32 %i_sp2, %split_th
  %i_th8  = add i32 %i_sp2, 20
  %i_th_0 = select i1 %i_is32, i32 %i_th32, i32 %split_th
  %i_th_a = select i1 %i_is16, i32 %i_th16, i32 %i_th_0
  %i_eff_th0 = select i1 %i_is8, i32 %i_th8, i32 %i_th_a
  %i_lbr_v = load i32, ptr @qt_enc_lowbr, align 4
  %i_lbr_on = icmp ne i32 %i_lbr_v, 0
  %i_eff_hi = add i32 %i_eff_th0, 12
  %i_eff_th = select i1 %i_lbr_on, i32 %i_eff_hi, i32 %i_eff_th0
  %do_sp_mad = icmp sgt i32 %mad, %i_eff_th
  ; Force-split partial-edge blocks (e.g. 64x56 at 1080p, 64x48 at 4K) so they never fall into 4x4 %coarse
  %ie_gt8 = icmp sgt i32 %sz, 8
  %ie_ge32 = icmp sge i32 %sz, 32
  %ie_hsz = lshr i32 %sz, 1
  %ie_w_eq = icmp eq i32 %bw, %sz
  %ie_h_eq = icmp eq i32 %bh, %sz
  %ie_w_hf = icmp eq i32 %bw, %ie_hsz
  %ie_h_hf = icmp eq i32 %bh, %ie_hsz
  %ie_sq = and i1 %ie_w_eq, %ie_h_eq
  %ie_rh = and i1 %ie_w_eq, %ie_h_hf
  %ie_rv = and i1 %ie_w_hf, %ie_h_eq
  %ie_rc0 = or i1 %ie_rh, %ie_rv
  %ie_rc = and i1 %ie_ge32, %ie_rc0
  %ie_ok = or i1 %ie_sq, %ie_rc
  %ie_bad = xor i1 %ie_ok, true
  %ie_force = and i1 %ie_gt8, %ie_bad
  %do_sp = or i1 %do_sp_mad, %ie_force
  %p_sp = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %depth
  br i1 %do_sp, label %emit_split, label %emit_nosplit

emit_split:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_sp, i32 1)
  %hsz = lshr i32 %sz, 1
  %nd = add i32 %depth, 1
  %xh = add i32 %x, %hsz
  %yh = add i32 %y, %hsz
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %rec, i32 %w, i32 %h, i32 %x,  i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th)
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %rec, i32 %w, i32 %h, i32 %xh, i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th)
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %rec, i32 %w, i32 %h, i32 %x,  i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th)
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %rec, i32 %w, i32 %h, i32 %xh, i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th)
  ret void

emit_nosplit:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_sp, i32 1)
  br label %do_leaf

do_leaf:
  %ge4w = icmp sge i32 %bw, 4
  %ge4h = icmp sge i32 %bh, 4
  %use_tx = and i1 %ge4w, %ge4h
  br i1 %use_tx, label %leaf_dct, label %leaf_dc

leaf_dc:
  %dc_q = call i32 @qt_dc_qstep(i32 %qstep)
  %pred = call i32 @qt_pred_dc(ptr %rec, i32 %w, i32 %x, i32 %y)
  %diff = sub i32 %mean, %pred
  %hq = lshr i32 %dc_q, 1
  %neg = icmp slt i32 %diff, 0
  %d_p = add i32 %diff, %hq
  %d_n = sub i32 %diff, %hq
  %d_r = select i1 %neg, i32 %d_n, i32 %d_p
  %qval = sdiv i32 %d_r, %dc_q
  call void @qt_enc_sint(ptr %enc, ptr %bank, i32 %qval)
  %dq = mul i32 %qval, %dc_q
  %rv0 = add i32 %pred, %dq
  %rv = call i32 @qt_clamp255(i32 %rv0)
  call void @qt_fill_rect(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %rv)
  ret void

leaf_dct:
  %imode = call i32 @qt_pick_intra_mode(ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %p_im = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 7
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %imode, ptr %p_im, i32 14)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr null, ptr %src, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep)
  ret void
}

define internal void @qt_dec_i_node(
    ptr %dec, ptr %bank, ptr %txb_cdf,
    ptr %rec, i32 %w, i32 %h,
    i32 %x, i32 %y, i32 %sz, i32 %depth, i32 %qstep) {
entry:
  %rx_rem = sub i32 %w, %x
  %ry_rem = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rx_rem)
  %bh = call i32 @qt_min(i32 %sz, i32 %ry_rem)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %chk_sp, label %ret_now
ret_now:
  ret void

chk_sp:
  %can_split = icmp sgt i32 %sz, 4
  br i1 %can_split, label %dec_sp, label %do_leaf

dec_sp:
  %p_sp = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %depth
  %sp = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_sp, i32 1)
  %is_sp = icmp ne i32 %sp, 0
  br i1 %is_sp, label %recurse, label %do_leaf

recurse:
  %hsz = lshr i32 %sz, 1
  %nd = add i32 %depth, 1
  %xh = add i32 %x, %hsz
  %yh = add i32 %y, %hsz
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %h, i32 %x,  i32 %y,  i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %h, i32 %xh, i32 %y,  i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %h, i32 %x,  i32 %yh, i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %h, i32 %xh, i32 %yh, i32 %hsz, i32 %nd, i32 %qstep)
  ret void

do_leaf:
  %ge4w = icmp sge i32 %bw, 4
  %ge4h = icmp sge i32 %bh, 4
  %use_tx = and i1 %ge4w, %ge4h
  br i1 %use_tx, label %leaf_dct, label %leaf_dc

leaf_dc:
  %dc_q = call i32 @qt_dc_qstep(i32 %qstep)
  %pred = call i32 @qt_pred_dc(ptr %rec, i32 %w, i32 %x, i32 %y)
  %qval = call i32 @qt_dec_sint(ptr %dec, ptr %bank)
  %dq = mul i32 %qval, %dc_q
  %rv0 = add i32 %pred, %dq
  %rv = call i32 @qt_clamp255(i32 %rv0)
  call void @qt_fill_rect(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %rv)
  ret void

leaf_dct:
  %p_imd = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 7
  %imode_d = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_imd, i32 14)
  call void @qt_pred_intra_apply(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %imode_d)
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep, i32 0)
  ret void
}

; Spatial Top + Left MV predictor (exact same in enc & dec)
define internal void @qt_get_pmv(ptr %last_mv, ptr %top_mv, i32 %x, i32 %y, ptr %out_px, ptr %out_py) alwaysinline {
entry:
  %col = lshr i32 %x, 3
  %c2 = shl i32 %col, 1
  %c2p = add i32 %c2, 1
  %ptx = getelementptr inbounds i32, ptr %top_mv, i32 %c2
  %pty = getelementptr inbounds i32, ptr %top_mv, i32 %c2p
  %tx = load i32, ptr %ptx, align 4
  %ty = load i32, ptr %pty, align 4
  %plx = getelementptr inbounds [2 x i32], ptr %last_mv, i32 0, i32 0
  %ply = getelementptr inbounds [2 x i32], ptr %last_mv, i32 0, i32 1
  %lx0 = load i32, ptr %plx, align 4
  %ly0 = load i32, ptr %ply, align 4
  %has_l = icmp sgt i32 %x, 0
  %has_t = icmp sgt i32 %y, 0
  %lx = select i1 %has_l, i32 %lx0, i32 %tx
  %ly = select i1 %has_l, i32 %ly0, i32 %ty
  ; Median-3(left, top, top_left) when both left & top exist (eliminates motion-boundary averaging!)
  %col_m1_0 = sub i32 %col, 1
  %col_m1_lt = icmp slt i32 %col_m1_0, 0
  %col_m1 = select i1 %col_m1_lt, i32 0, i32 %col_m1_0
  %cm2 = shl i32 %col_m1, 1
  %cm2p = or i32 %cm2, 1
  %ptlx = getelementptr inbounds i32, ptr %top_mv, i32 %cm2
  %ptly = getelementptr inbounds i32, ptr %top_mv, i32 %cm2p
  %tlx = load i32, ptr %ptlx, align 4
  %tly = load i32, ptr %ptly, align 4
  ; med3(lx, tx, tlx)
  %lt_x = icmp slt i32 %lx, %tx
  %mn_x = select i1 %lt_x, i32 %lx, i32 %tx
  %mx_x = select i1 %lt_x, i32 %tx, i32 %lx
  %m1_x_c = icmp slt i32 %mx_x, %tlx
  %m1_x = select i1 %m1_x_c, i32 %mx_x, i32 %tlx
  %m2_x_c = icmp sgt i32 %mn_x, %m1_x
  %med_x = select i1 %m2_x_c, i32 %mn_x, i32 %m1_x
  ; med3(ly, ty, tly)
  %lt_y = icmp slt i32 %ly, %ty
  %mn_y = select i1 %lt_y, i32 %ly, i32 %ty
  %mx_y = select i1 %lt_y, i32 %ty, i32 %ly
  %m1_y_c = icmp slt i32 %mx_y, %tly
  %m1_y = select i1 %m1_y_c, i32 %mx_y, i32 %tly
  %m2_y_c = icmp sgt i32 %mn_y, %m1_y
  %med_y = select i1 %m2_y_c, i32 %mn_y, i32 %m1_y
  %px = select i1 %has_t, i32 %med_x, i32 %lx
  %py = select i1 %has_t, i32 %med_y, i32 %ly
  store i32 %px, ptr %out_px, align 4
  store i32 %py, ptr %out_py, align 4
  ret void
}

define internal void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %mvx, i32 %mvy) alwaysinline {
entry:
  %plx = getelementptr inbounds [2 x i32], ptr %last_mv, i32 0, i32 0
  %ply = getelementptr inbounds [2 x i32], ptr %last_mv, i32 0, i32 1
  store i32 %mvx, ptr %plx, align 4
  store i32 %mvy, ptr %ply, align 4
  %c0 = lshr i32 %x, 3
  %x1 = add i32 %x, %bw
  %x1r = add i32 %x1, 7
  %c1_0 = lshr i32 %x1r, 3
  %wr = add i32 %w, 7
  %cmax = lshr i32 %wr, 3
  %c1 = call i32 @qt_min(i32 %c1_0, i32 %cmax)
  %ok = icmp slt i32 %c0, %c1
  br i1 %ok, label %loop, label %done
loop:
  %c = phi i32 [ %c0, %entry ], [ %cn, %loop ]
  %c2 = shl i32 %c, 1
  %c2p = add i32 %c2, 1
  %ptx = getelementptr inbounds i32, ptr %top_mv, i32 %c2
  %pty = getelementptr inbounds i32, ptr %top_mv, i32 %c2p
  store i32 %mvx, ptr %ptx, align 4
  store i32 %mvy, ptr %pty, align 4
  %cn = add i32 %c, 1
  %cont = icmp slt i32 %cn, %c1
  br i1 %cont, label %loop, label %done
done:
  ret void
}

; ============================================================================
; Inter P-Frame Quadtree Encoder & Decoder (ME/MC + Coarse 4x4 DCT Residual)
; ============================================================================
; AV2 Dual-Reference (LAST + GOLDEN) & Compound Weighted Prediction (CWP)
;   ref_mode: 0 = LAST, 1 = GOLDEN, 2 = COMPOUND ((LAST + GOLDEN + 1) >> 1)
; ============================================================================
define internal void @qt_mc_apply_ref(
    ptr %prev, ptr %gold, ptr %last2, ptr %ref_io, i32 %w, i32 %rh, i32 %y0,
    i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %gmvx, i32 %gmvy, i32 %ref_mode, i32 %dt) {
entry:
  %is0 = icmp eq i32 %ref_mode, 0
  br i1 %is0, label %do_last, label %chk1
do_last:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy)
  ret void
chk1:
  %is1 = icmp eq i32 %ref_mode, 1
  br i1 %is1, label %do_gold, label %chk3
do_gold:
  call void @qt_mc_copy(ptr %gold, ptr %ref_io, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmvx, i32 %gmvy)
  ret void
chk3:
  %is3 = icmp eq i32 %ref_mode, 3
  br i1 %is3, label %do_last2, label %do_comp
do_last2:
  call void @qt_mc_copy(ptr %last2, ptr %ref_io, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmvx, i32 %gmvy)
  ret void
do_comp:
  %is4 = icmp eq i32 %ref_mode, 4
  %sec_ref = select i1 %is4, ptr %last2, ptr %gold
  %lbuf = alloca [4096 x i8], align 16
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy)
  %bw64_s = zext i32 %bw to i64
  br label %sv_y
sv_y:
  %sy = phi i32 [ 0, %do_comp ], [ %syn, %sv_y ]
  %syy = add i32 %y, %sy
  %srow = mul i32 %syy, %w
  %sbase = add i32 %srow, %x
  %lrow = mul i32 %sy, %bw
  %sp = getelementptr inbounds i8, ptr %ref_io, i32 %sbase
  %lp = getelementptr inbounds [4096 x i8], ptr %lbuf, i32 0, i32 %lrow
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %lp, ptr align 1 %sp, i64 %bw64_s, i1 false)
  %syn = add i32 %sy, 1
  %syc = icmp slt i32 %syn, %bh
  br i1 %syc, label %sv_y, label %do_g2
do_g2:
  call void @qt_mc_copy(ptr %sec_ref, ptr %ref_io, i32 %w, i32 %rh, i32 %y0, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmvx, i32 %gmvy)
  %opfl_dt = icmp eq i32 %dt, -1
  %opfl_bw = icmp sge i32 %bw, 8
  %opfl_bh = icmp sge i32 %bh, 8
  %opfl_sz = and i1 %opfl_bw, %opfl_bh
  %do_opfl = and i1 %opfl_dt, %opfl_sz
  br i1 %do_opfl, label %run_opfl_d, label %bl_chk_v
run_opfl_d:
  call void @av2_inter_opfl_block_u8(ptr %lbuf, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  ret void
bl_chk_v:
  %dw_ge2 = icmp sge i32 %dt, 2
  %bw_ge16_b = icmp sge i32 %bw, 16
  %bw_m16_b  = and i32 %bw, 15
  %bw_a16_b  = icmp eq i32 %bw_m16_b, 0
  %use_bl_v  = and i1 %bw_ge16_b, %bw_a16_b
  br i1 %use_bl_v, label %blv_y, label %bl_y
blv_y:
  %vy = phi i32 [ 0, %bl_chk_v ], [ %vyn, %blv_ye ]
  %vyy = add i32 %y, %vy
  %vrow = mul i32 %vyy, %w
  %vbase = add i32 %vrow, %x
  %vlrow = mul i32 %vy, %bw
  br label %blv_x
blv_x:
  %vx = phi i32 [ 0, %blv_y ], [ %vxn, %blv_x ]
  %vi = add i32 %vbase, %vx
  %vli = add i32 %vlrow, %vx
  %vp = getelementptr inbounds i8, ptr %ref_io, i32 %vi
  %vlp = getelementptr inbounds [4096 x i8], ptr %lbuf, i32 0, i32 %vli
  %vg8 = load <16 x i8>, ptr %vp, align 1
  %vl8 = load <16 x i8>, ptr %vlp, align 1
  %vg = zext <16 x i8> %vg8 to <16 x i16>
  %vl = zext <16 x i8> %vl8 to <16 x i16>
  %vd = sub <16 x i16> %vl, %vg
  %vad = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd, i1 false)
  %vgt12 = icmp sgt <16 x i16> %vad, splat (i16 12)
  %vl3 = mul <16 x i16> %vl, splat (i16 3)
  %vs_dw0 = add <16 x i16> %vl3, %vg
  %vs_dw1 = add <16 x i16> %vs_dw0, splat (i16 2)
  %vavg_dw = lshr <16 x i16> %vs_dw1, splat (i16 2)
  %vl5 = mul <16 x i16> %vl, splat (i16 5)
  %vg3 = mul <16 x i16> %vg, splat (i16 3)
  %vs_53 = add <16 x i16> %vl5, %vg3
  %vs_53r = add <16 x i16> %vs_53, splat (i16 4)
  %vavg_53 = lshr <16 x i16> %vs_53r, splat (i16 3)
  %vsm = add <16 x i16> %vl, %vg
  %vsm1 = add <16 x i16> %vsm, splat (i16 1)
  %vavg_eq = lshr <16 x i16> %vsm1, splat (i16 1)
  %vavg_p2 = select <16 x i1> %vgt12, <16 x i16> %vavg_dw, <16 x i16> %vavg_53
  %vavg = select i1 %dw_ge2, <16 x i16> %vavg_p2, <16 x i16> %vavg_eq
  %vavg8 = trunc <16 x i16> %vavg to <16 x i8>
  store <16 x i8> %vavg8, ptr %vp, align 1
  %vxn = add i32 %vx, 16
  %vxc = icmp slt i32 %vxn, %bw
  br i1 %vxc, label %blv_x, label %blv_ye
blv_ye:
  %vyn = add i32 %vy, 1
  %vyc = icmp slt i32 %vyn, %bh
  br i1 %vyc, label %blv_y, label %done
bl_y:
  %by = phi i32 [ 0, %bl_chk_v ], [ %byn, %bl_ye ]
  %byy = add i32 %y, %by
  %brow = mul i32 %byy, %w
  %bbase = add i32 %brow, %x
  %blrow = mul i32 %by, %bw
  br label %bl_x
bl_x:
  %bx = phi i32 [ 0, %bl_y ], [ %bxn, %bl_x ]
  %bi = add i32 %bbase, %bx
  %bli = add i32 %blrow, %bx
  %bp = getelementptr inbounds i8, ptr %ref_io, i32 %bi
  %blp = getelementptr inbounds [4096 x i8], ptr %lbuf, i32 0, i32 %bli
  %gv8 = load i8, ptr %bp, align 1
  %lv8 = load i8, ptr %blp, align 1
  %gv = zext i8 %gv8 to i32
  %lv = zext i8 %lv8 to i32
  %d_lg = sub i32 %lv, %gv
  %ad_lg = call i32 @qt_abs(i32 %d_lg)
  %use_75 = icmp sgt i32 %ad_lg, 12
  %dw_75 = and i1 %dw_ge2, %use_75
  %lv3 = mul i32 %lv, 3
  %s_dw0 = add i32 %lv3, %gv
  %s_dw1 = add i32 %s_dw0, 2
  %avg_dw = lshr i32 %s_dw1, 2
  %lv5 = mul i32 %lv, 5
  %gv3 = mul i32 %gv, 3
  %s_53 = add i32 %lv5, %gv3
  %s_53r = add i32 %s_53, 4
  %avg_53 = lshr i32 %s_53r, 3
  %sm = add i32 %lv, %gv
  %sm1 = add i32 %sm, 1
  %avg_eq0 = lshr i32 %sm1, 1
  %avg_eq = select i1 %dw_ge2, i32 %avg_53, i32 %avg_eq0
  %avg = select i1 %dw_75, i32 %avg_dw, i32 %avg_eq
  %avg8 = trunc i32 %avg to i8
  store i8 %avg8, ptr %bp, align 1
  %bxn = add i32 %bx, 1
  %bxc = icmp slt i32 %bxn, %bw
  br i1 %bxc, label %bl_x, label %bl_ye
bl_ye:
  %byn = add i32 %by, 1
  %byc = icmp slt i32 %byn, %bh
  br i1 %byc, label %bl_y, label %done
done:
  ret void
}

define internal i32 @qt_scale_ref1_mv(i32 %mv, i32 %dt, i32 %rm) alwaysinline {
entry:
  %is_l2 = icmp sge i32 %rm, 3
  %mv2 = shl i32 %mv, 1
  %cl2 = call i32 @qt_clamp(i32 %mv2, i32 -512, i32 512)
  %is_p2 = icmp sge i32 %dt, 2
  %scaled = mul i32 %mv, %dt
  %clamped = call i32 @qt_clamp(i32 %scaled, i32 -512, i32 512)
  %r0 = select i1 %is_p2, i32 0, i32 %clamped
  %res = select i1 %is_l2, i32 %cl2, i32 %r0
  ret i32 %res
}

define internal i32 @qt_pick_apply_ref(
    ptr %src, ptr %prev, ptr %gold, ptr %last2, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off,
    i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dt, i32 %lam_mv,
    ptr %out_dmx1, ptr %out_dmy1) {
entry:
  %lbuf = alloca [4096 x i8], align 16
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy)
  br label %l0_y
l0_y:
  %y0 = phi i32 [ 0, %entry ], [ %y0n, %l0_ye ]
  %s0_y = phi i32 [ 0, %entry ], [ %s0_e, %l0_ye ]
  %yy0 = add i32 %y, %y0
  %row0 = mul i32 %yy0, %w
  %base0 = add i32 %row0, %x
  %lrow0 = mul i32 %y0, %bw
  br label %l0_x
l0_x:
  %x0 = phi i32 [ 0, %l0_y ], [ %x0n, %l0_x ]
  %s0 = phi i32 [ %s0_y, %l0_y ], [ %s0_n, %l0_x ]
  %i0 = add i32 %base0, %x0
  %li0 = add i32 %lrow0, %x0
  %ps0 = getelementptr inbounds i8, ptr %src, i32 %i0
  %pr0 = getelementptr inbounds i8, ptr %ref_io, i32 %i0
  %pl0 = getelementptr inbounds [4096 x i8], ptr %lbuf, i32 0, i32 %li0
  %bs0 = load i8, ptr %ps0, align 1
  %br0 = load i8, ptr %pr0, align 1
  store i8 %br0, ptr %pl0, align 1
  %vs0 = zext i8 %bs0 to i32
  %vr0 = zext i8 %br0 to i32
  %d0 = sub i32 %vs0, %vr0
  %ad0 = mul i32 %d0, %d0
  %s0_n = add i32 %s0, %ad0
  %x0n = add i32 %x0, 1
  %x0c = icmp slt i32 %x0n, %bw
  br i1 %x0c, label %l0_x, label %l0_ye
l0_ye:
  %s0_e = phi i32 [ %s0_n, %l0_x ]
  %y0n = add i32 %y0, 1
  %y0c = icmp slt i32 %y0n, %bh
  br i1 %y0c, label %l0_y, label %eval_gc
eval_gc:
  %pmvx1 = call i32 @qt_scale_ref1_mv(i32 %mvx, i32 %dt, i32 1)
  %pmvy1 = call i32 @qt_scale_ref1_mv(i32 %mvy, i32 %dt, i32 1)
  %gmvx_p = alloca i32, align 4
  %gmvy_p = alloca i32, align 4
  %lam_r1 = shl i32 %lam_mv, 1
  call void @qt_me_refine(ptr %src, ptr %gold, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %pmvx1, i32 %pmvy1, i32 %lam_r1, ptr %gmvx_p, ptr %gmvy_p)
  %gmvx0 = load i32, ptr %gmvx_p, align 4
  %gmvy0 = load i32, ptr %gmvy_p, align 4
  %gpu_gx_p = alloca i32, align 4
  %gpu_gy_p = alloca i32, align 4
  %gpu_y_abs = add i32 %y, %y0_off
  %gy0_64 = zext i32 %y0_off to i64
  %gw_64  = zext i32 %w to i64
  %gy0w   = mul i64 %gy0_64, %gw_64
  %ngy0w  = sub i64 0, %gy0w
  %gfsrc  = getelementptr i8, ptr %src, i64 %ngy0w
  %gpu_g_hit = call i32 @ironav2_metal_me_lookup_sr(ptr %gfsrc, ptr %gold, i32 %x, i32 %gpu_y_abs, ptr %gpu_gx_p, ptr %gpu_gy_p)
  %has_gpu_g = icmp ne i32 %gpu_g_hit, 0
  br i1 %has_gpu_g, label %try_gpu_g, label %run_comp_ref
try_gpu_g:
  %ggx = load i32, ptr %gpu_gx_p, align 4
  %ggy = load i32, ptr %gpu_gy_p, align 4
  %sc_0 = call i32 @qt_mc_sad_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmvx0, i32 %gmvy0)
  %mc_0 = call i32 @qt_mv_cost(i32 %gmvx0, i32 %gmvy0, i32 %pmvx1, i32 %pmvy1, i32 %lam_r1)
  %tc_0 = add i32 %sc_0, %mc_0
  %sc_g = call i32 @qt_mc_sad_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %ggx, i32 %ggy)
  %mc_g = call i32 @qt_mv_cost(i32 %ggx, i32 %ggy, i32 %pmvx1, i32 %pmvy1, i32 %lam_r1)
  %tc_g = add i32 %sc_g, %mc_g
  %gpu_g_win = icmp slt i32 %tc_g, %tc_0
  %sx_g = select i1 %gpu_g_win, i32 %ggx, i32 %gmvx0
  %sy_g = select i1 %gpu_g_win, i32 %ggy, i32 %gmvy0
  br label %run_comp_ref
run_comp_ref:
  %seed_gx = phi i32 [ %gmvx0, %eval_gc ], [ %sx_g, %try_gpu_g ]
  %seed_gy = phi i32 [ %gmvy0, %eval_gc ], [ %sy_g, %try_gpu_g ]
  call void @qt_me_refine_comp(ptr %src, ptr %lbuf, ptr %gold, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %seed_gx, i32 %seed_gy, i32 %pmvx1, i32 %pmvy1, i32 %lam_r1, ptr %gmvx_p, ptr %gmvy_p)
  %gmvx = load i32, ptr %gmvx_p, align 4
  %gmvy = load i32, ptr %gmvy_p, align 4
  %dmx1 = sub i32 %gmvx, %pmvx1
  %dmy1 = sub i32 %gmvy, %pmvy1
  store i32 %dmx1, ptr %out_dmx1, align 4
  store i32 %dmy1, ptr %out_dmy1, align 4
  call void @qt_mc_copy(ptr %gold, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %gmvx, i32 %gmvy)
  br label %l1_y
l1_y:
  %y1 = phi i32 [ 0, %run_comp_ref ], [ %y1n, %l1_ye ]
  %s1_y = phi i32 [ 0, %run_comp_ref ], [ %s1_e, %l1_ye ]
  %s2_y = phi i32 [ 0, %run_comp_ref ], [ %s2_e, %l1_ye ]
  %yy1 = add i32 %y, %y1
  %row1 = mul i32 %yy1, %w
  %base1 = add i32 %row1, %x
  %lrow1 = mul i32 %y1, %bw
  br label %l1_x
l1_x:
  %x1 = phi i32 [ 0, %l1_y ], [ %x1n, %l1_x ]
  %s1 = phi i32 [ %s1_y, %l1_y ], [ %s1_n, %l1_x ]
  %s2 = phi i32 [ %s2_y, %l1_y ], [ %s2_n, %l1_x ]
  %i1 = add i32 %base1, %x1
  %li1 = add i32 %lrow1, %x1
  %ps1 = getelementptr inbounds i8, ptr %src, i32 %i1
  %pg1 = getelementptr inbounds i8, ptr %ref_io, i32 %i1
  %pl1 = getelementptr inbounds [4096 x i8], ptr %lbuf, i32 0, i32 %li1
  %bs1 = load i8, ptr %ps1, align 1
  %bg1 = load i8, ptr %pg1, align 1
  %bl1 = load i8, ptr %pl1, align 1
  %vs1 = zext i8 %bs1 to i32
  %vg1 = zext i8 %bg1 to i32
  %vl1 = zext i8 %bl1 to i32
  %dg = sub i32 %vs1, %vg1
  %adg = mul i32 %dg, %dg
  %s1_n = add i32 %s1, %adg
  %dw_ge2_p = icmp sge i32 %dt, 2
  %d_lg_p = sub i32 %vl1, %vg1
  %ad_lg_p = call i32 @qt_abs(i32 %d_lg_p)
  %use_75_p = icmp sgt i32 %ad_lg_p, 12
  %dw_75_p = and i1 %dw_ge2_p, %use_75_p
  %vl1_3 = mul i32 %vl1, 3
  %lg_dw0 = add i32 %vl1_3, %vg1
  %lg_dw1 = add i32 %lg_dw0, 2
  %vc_dw = lshr i32 %lg_dw1, 2
  %vl1_5 = mul i32 %vl1, 5
  %vg1_3 = mul i32 %vg1, 3
  %lg_53_0 = add i32 %vl1_5, %vg1_3
  %lg_53_1 = add i32 %lg_53_0, 4
  %vc_53 = lshr i32 %lg_53_1, 3
  %lg = add i32 %vl1, %vg1
  %lg1 = add i32 %lg, 1
  %vc_eq0 = lshr i32 %lg1, 1
  %vc_eq = select i1 %dw_ge2_p, i32 %vc_53, i32 %vc_eq0
  %vc = select i1 %dw_75_p, i32 %vc_dw, i32 %vc_eq
  %dc = sub i32 %vs1, %vc
  %adc = mul i32 %dc, %dc
  %s2_n = add i32 %s2, %adc
  %x1n = add i32 %x1, 1
  %x1c = icmp slt i32 %x1n, %bw
  br i1 %x1c, label %l1_x, label %l1_ye
l1_ye:
  %s1_e = phi i32 [ %s1_n, %l1_x ]
  %s2_e = phi i32 [ %s2_n, %l1_x ]
  %y1n = add i32 %y1, 1
  %y1c = icmp slt i32 %y1n, %bh
  br i1 %y1c, label %l1_y, label %choose
choose:
  %mvc1_0 = call i32 @qt_mv_cost(i32 %gmvx, i32 %gmvy, i32 %pmvx1, i32 %pmvy1, i32 %lam_mv)
  %mvc1 = shl i32 %mvc1_0, 4
  %area_r = mul i32 %bw, %bh
  %bias0 = shl i32 %area_r, 1
  %bias = add i32 %bias0, %mvc1
  %s1_b = add i32 %s1_e, %bias
  %s2_b = add i32 %s2_e, %bias
  %g_win = icmp slt i32 %s1_b, %s0_e
  %m_01 = select i1 %g_win, i32 1, i32 0
  %b_01 = select i1 %g_win, i32 %s1_b, i32 %s0_e
  %c_win = icmp slt i32 %s2_b, %b_01
  %best_m0 = select i1 %c_win, i32 2, i32 %m_01
  %best_c0 = select i1 %c_win, i32 %s2_b, i32 %b_01
  %has_l2_dt = icmp eq i32 %dt, 3
  %has_l2_p = icmp ne ptr %last2, null
  %try_l2 = and i1 %has_l2_dt, %has_l2_p
  br i1 %try_l2, label %eval_l2, label %apply_win
eval_l2:
  %pmvx2 = call i32 @qt_scale_ref1_mv(i32 %mvx, i32 %dt, i32 3)
  %pmvy2 = call i32 @qt_scale_ref1_mv(i32 %mvy, i32 %dt, i32 3)
  %l2x_p = alloca i32, align 4
  %l2y_p = alloca i32, align 4
  call void @qt_me_refine(ptr %src, ptr %last2, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %pmvx2, i32 %pmvy2, i32 %lam_r1, ptr %l2x_p, ptr %l2y_p)
  %l2x0 = load i32, ptr %l2x_p, align 4
  %l2y0 = load i32, ptr %l2y_p, align 4
  call void @qt_me_refine_comp(ptr %src, ptr %lbuf, ptr %last2, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %l2x0, i32 %l2y0, i32 %pmvx2, i32 %pmvy2, i32 %lam_r1, ptr %l2x_p, ptr %l2y_p)
  %l2x = load i32, ptr %l2x_p, align 4
  %l2y = load i32, ptr %l2y_p, align 4
  call void @qt_mc_copy(ptr %last2, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %l2x, i32 %l2y)
  br label %l2_y
l2_y:
  %y2 = phi i32 [ 0, %eval_l2 ], [ %y2n, %l2_ye ]
  %s3_y = phi i32 [ 0, %eval_l2 ], [ %s3_e, %l2_ye ]
  %s4_y = phi i32 [ 0, %eval_l2 ], [ %s4_e, %l2_ye ]
  %yy2 = add i32 %y, %y2
  %row2 = mul i32 %yy2, %w
  %base2 = add i32 %row2, %x
  %lrow2 = mul i32 %y2, %bw
  br label %l2_x
l2_x:
  %x2 = phi i32 [ 0, %l2_y ], [ %x2n, %l2_x ]
  %s3 = phi i32 [ %s3_y, %l2_y ], [ %s3_n, %l2_x ]
  %s4 = phi i32 [ %s4_y, %l2_y ], [ %s4_n, %l2_x ]
  %i2 = add i32 %base2, %x2
  %li2 = add i32 %lrow2, %x2
  %ps2 = getelementptr inbounds i8, ptr %src, i32 %i2
  %pg2 = getelementptr inbounds i8, ptr %ref_io, i32 %i2
  %pl2 = getelementptr inbounds [4096 x i8], ptr %lbuf, i32 0, i32 %li2
  %bs2 = load i8, ptr %ps2, align 1
  %bg2 = load i8, ptr %pg2, align 1
  %bl2 = load i8, ptr %pl2, align 1
  %vs2 = zext i8 %bs2 to i32
  %vg2 = zext i8 %bg2 to i32
  %vl2 = zext i8 %bl2 to i32
  %dg2 = sub i32 %vs2, %vg2
  %adg2 = mul i32 %dg2, %dg2
  %s3_n = add i32 %s3, %adg2
  %d_ll2 = sub i32 %vl2, %vg2
  %ad_ll2 = call i32 @qt_abs(i32 %d_ll2)
  %use_75_2 = icmp sgt i32 %ad_ll2, 12
  %vl2_3 = mul i32 %vl2, 3
  %ll2_dw0 = add i32 %vl2_3, %vg2
  %ll2_dw1 = add i32 %ll2_dw0, 2
  %vc2_dw = lshr i32 %ll2_dw1, 2
  %vl2_5 = mul i32 %vl2, 5
  %vg2_3 = mul i32 %vg2, 3
  %ll2_53_0 = add i32 %vl2_5, %vg2_3
  %ll2_53_1 = add i32 %ll2_53_0, 4
  %vc2_53 = lshr i32 %ll2_53_1, 3
  %vc2 = select i1 %use_75_2, i32 %vc2_dw, i32 %vc2_53
  %dc2 = sub i32 %vs2, %vc2
  %adc2 = mul i32 %dc2, %dc2
  %s4_n = add i32 %s4, %adc2
  %x2n = add i32 %x2, 1
  %x2c = icmp slt i32 %x2n, %bw
  br i1 %x2c, label %l2_x, label %l2_ye
l2_ye:
  %s3_e = phi i32 [ %s3_n, %l2_x ]
  %s4_e = phi i32 [ %s4_n, %l2_x ]
  %y2n = add i32 %y2, 1
  %y2c = icmp slt i32 %y2n, %bh
  br i1 %y2c, label %l2_y, label %choose_l2
choose_l2:
  %mvc2_0 = call i32 @qt_mv_cost(i32 %l2x, i32 %l2y, i32 %pmvx2, i32 %pmvy2, i32 %lam_mv)
  %mvc2 = shl i32 %mvc2_0, 4
  %bias2 = add i32 %bias0, %mvc2
  %s3_b = add i32 %s3_e, %bias2
  %s4_b = add i32 %s4_e, %bias2
  %l2_34 = icmp slt i32 %s4_b, %s3_b
  %l2_m = select i1 %l2_34, i32 4, i32 3
  %l2_c = select i1 %l2_34, i32 %s4_b, i32 %s3_b
  %l2_win = icmp slt i32 %l2_c, %best_c0
  br i1 %l2_win, label %pick_l2, label %apply_win
pick_l2:
  %dmx2 = sub i32 %l2x, %pmvx2
  %dmy2 = sub i32 %l2y, %pmvy2
  store i32 %dmx2, ptr %out_dmx1, align 4
  store i32 %dmy2, ptr %out_dmy1, align 4
  br label %apply_win
apply_win:
  %best_m = phi i32 [ %best_m0, %choose ], [ %best_m0, %choose_l2 ], [ %l2_m, %pick_l2 ]
  %win_gx = phi i32 [ %gmvx, %choose ], [ %gmvx, %choose_l2 ], [ %l2x, %pick_l2 ]
  %win_gy = phi i32 [ %gmvy, %choose ], [ %gmvy, %choose_l2 ], [ %l2y, %pick_l2 ]
  call void @qt_mc_apply_ref(ptr %prev, ptr %gold, ptr %last2, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %win_gx, i32 %win_gy, i32 %best_m, i32 %dt)
  ret i32 %best_m
}

; ============================================================================
; AV2 Luma->Chroma 16x16 MV Grid (Zero-Bit Chroma MV & Ref-Mode Inheritance)
;   Each 16x16 Luma cell stores 5 x i32: [mvx, mvy, ref_mode, gmvx, gmvy]
; ============================================================================
define internal void @qt_mvgrid_store(
    ptr %grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz,
    i32 %mvx, i32 %mvy, i32 %rm, i32 %gmvx, i32 %gmvy) {
entry:
  %has_g = icmp ne ptr %grid, null
  br i1 %has_g, label %run, label %done
run:
  %cx0 = lshr i32 %x, 4
  %cy0 = lshr i32 %y, 4
  %is32 = icmp eq i32 %sz, 32
  %span = select i1 %is32, i32 2, i32 1
  br label %yl
yl:
  %dy = phi i32 [ 0, %run ], [ %dyn, %ye ]
  %cy = add i32 %cy0, %dy
  %yok = icmp slt i32 %cy, %gh
  br i1 %yok, label %xl, label %ye
xl:
  %dx = phi i32 [ 0, %yl ], [ %dxn, %xe ]
  %cx = add i32 %cx0, %dx
  %xok = icmp slt i32 %cx, %gw
  br i1 %xok, label %st, label %xe
st:
  %row = mul i32 %cy, %gw
  %cell = add i32 %row, %cx
  %base = mul i32 %cell, 5
  %b1 = add i32 %base, 1
  %b2 = add i32 %base, 2
  %b3 = add i32 %base, 3
  %b4 = add i32 %base, 4
  %p0 = getelementptr inbounds i32, ptr %grid, i32 %base
  %p1 = getelementptr inbounds i32, ptr %grid, i32 %b1
  %p2 = getelementptr inbounds i32, ptr %grid, i32 %b2
  %p3 = getelementptr inbounds i32, ptr %grid, i32 %b3
  %p4 = getelementptr inbounds i32, ptr %grid, i32 %b4
  store i32 %mvx,  ptr %p0, align 4
  store i32 %mvy,  ptr %p1, align 4
  store i32 %rm,   ptr %p2, align 4
  store i32 %gmvx, ptr %p3, align 4
  store i32 %gmvy, ptr %p4, align 4
  br label %xe
xe:
  %dxn = add i32 %dx, 1
  %xc = icmp slt i32 %dxn, %span
  br i1 %xc, label %xl, label %ye
ye:
  %dyn = add i32 %dy, 1
  %yc = icmp slt i32 %dyn, %span
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @qt_mvgrid_load(
    ptr %grid, i32 %gw, i32 %gh, i32 %x, i32 %y, ptr %out5) alwaysinline {
entry:
  %gwm1 = sub i32 %gw, 1
  %ghm1 = sub i32 %gh, 1
  %cx0 = lshr i32 %x, 3
  %cy0 = lshr i32 %y, 3
  %cx = call i32 @qt_clamp(i32 %cx0, i32 0, i32 %gwm1)
  %cy = call i32 @qt_clamp(i32 %cy0, i32 0, i32 %ghm1)
  %row = mul i32 %cy, %gw
  %cell = add i32 %row, %cx
  %base = mul i32 %cell, 5
  %b1 = add i32 %base, 1
  %b2 = add i32 %base, 2
  %b3 = add i32 %base, 3
  %b4 = add i32 %base, 4
  %p0 = getelementptr inbounds i32, ptr %grid, i32 %base
  %p1 = getelementptr inbounds i32, ptr %grid, i32 %b1
  %p2 = getelementptr inbounds i32, ptr %grid, i32 %b2
  %p3 = getelementptr inbounds i32, ptr %grid, i32 %b3
  %p4 = getelementptr inbounds i32, ptr %grid, i32 %b4
  %v0 = load i32, ptr %p0, align 4
  %v1 = load i32, ptr %p1, align 4
  %v2 = load i32, ptr %p2, align 4
  %v3 = load i32, ptr %p3, align 4
  %v4 = load i32, ptr %p4, align 4
  %s0 = ashr i32 %v0, 1
  %s1 = ashr i32 %v1, 1
  %s3 = ashr i32 %v3, 1
  %s4 = ashr i32 %v4, 1
  %o0 = getelementptr inbounds [5 x i32], ptr %out5, i32 0, i32 0
  %o1 = getelementptr inbounds [5 x i32], ptr %out5, i32 0, i32 1
  %o2 = getelementptr inbounds [5 x i32], ptr %out5, i32 0, i32 2
  %o3 = getelementptr inbounds [5 x i32], ptr %out5, i32 0, i32 3
  %o4 = getelementptr inbounds [5 x i32], ptr %out5, i32 0, i32 4
  store i32 %s0, ptr %o0, align 4
  store i32 %s1, ptr %o1, align 4
  store i32 %v2, ptr %o2, align 4
  store i32 %s3, ptr %o3, align 4
  store i32 %s4, ptr %o4, align 4
  ret void
}

; ============================================================================
; Rectangular Inter Leaf Encoder & Decoder (64x32 / 32x16 HORZ Partitions)
; ============================================================================
define internal void @qt_enc_p_rect_leaf(
    ptr %enc, ptr %bank, ptr %txb_cdf,
    ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv,
    i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %mvx, i32 %mvy, i32 %qstep, i32 %dt, i32 %lam_mv,
    ptr %mv_grid, i32 %gw, i32 %gh) {
entry:
  %rlm_x0 = load i32, ptr %last_mv, align 4
  %rlm_yp = getelementptr inbounds i32, ptr %last_mv, i64 1
  %rlm_y0 = load i32, ptr %rlm_yp, align 4
  %rtm_c0 = lshr i32 %x, 3
  %rtm_i0 = shl i32 %rtm_c0, 1
  %rtm_xp = getelementptr inbounds i32, ptr %top_mv, i32 %rtm_i0
  %rtm_x0 = load i32, ptr %rtm_xp, align 4
  %rtm_i1 = or i32 %rtm_i0, 1
  %rtm_yp = getelementptr inbounds i32, ptr %top_mv, i32 %rtm_i1
  %rtm_y0 = load i32, ptr %rtm_yp, align 4
  %pmvx_p = alloca i32, align 4
  %pmvy_p = alloca i32, align 4
  call void @qt_get_pmv(ptr %last_mv, ptr %top_mv, i32 %x, i32 %y, ptr %pmvx_p, ptr %pmvy_p)
  %pmvx = load i32, ptr %pmvx_p, align 4
  %pmvy = load i32, ptr %pmvy_p, align 4
  %dmx = sub i32 %mvx, %pmvx
  %dmy = sub i32 %mvy, %pmvy
  %p_mj = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11
  call void @qt_enc_mv_pair(ptr %enc, ptr %bank, ptr %p_mj, i32 %dmx, i32 %dmy)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %mvx, i32 %mvy)
  %has_g = icmp ne ptr %gold, null
  br i1 %has_g, label %do_gold, label %do_single
do_gold:
  %dmx1_p = alloca i32, align 4
  %dmy1_p = alloca i32, align 4
  %rl2_e = call ptr @qt_get_enc_last2(i32 0)
  %rm = call i32 @qt_pick_apply_ref(ptr %src, ptr %prev, ptr %gold, ptr %rl2_e, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dt, i32 %lam_mv, ptr %dmx1_p, ptr %dmy1_p)
  %p_rm = call ptr @qt_rm_cdf(ptr %bank, i32 %bw, i32 %bh, i32 %dt)
  %rm_is5 = icmp eq i32 %dt, 3
  %rm_ns = select i1 %rm_is5, i32 4, i32 2
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %rm, ptr %p_rm, i32 %rm_ns)
  %rm_nz = icmp ne i32 %rm, 0
  br i1 %rm_nz, label %enc_dm1, label %store_grid
enc_dm1:
  %dmx1 = load i32, ptr %dmx1_p, align 4
  %dmy1 = load i32, ptr %dmy1_p, align 4
  %p_mj1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12
  call void @qt_enc_mv_pair(ptr %enc, ptr %bank, ptr %p_mj1, i32 %dmx1, i32 %dmy1)
  %pmvx1 = call i32 @qt_scale_ref1_mv(i32 %mvx, i32 %dt, i32 %rm)
  %pmvy1 = call i32 @qt_scale_ref1_mv(i32 %mvy, i32 %dt, i32 %rm)
  %gmvx = add i32 %pmvx1, %dmx1
  %gmvy = add i32 %pmvy1, %dmy1
  br label %store_grid
do_single:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy)
  br label %store_grid
store_grid:
  %st_rm  = phi i32 [ 0, %do_single ], [ 0, %do_gold ], [ %rm, %enc_dm1 ]
  %st_gmx = phi i32 [ 0, %do_single ], [ 0, %do_gold ], [ %gmvx, %enc_dm1 ]
  %st_gmy = phi i32 [ 0, %do_single ], [ 0, %do_gold ], [ %gmvy, %enc_dm1 ]
  %is_hz_e = icmp sgt i32 %bw, %bh
  %gsz_e = select i1 %is_hz_e, i32 %bh, i32 %bw
  %x2_e = select i1 %is_hz_e, i32 %bh, i32 0
  %y2_e = select i1 %is_hz_e, i32 0, i32 %bw
  %xr_e = add i32 %x, %x2_e
  %yr_e = add i32 %y, %y2_e
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x,    i32 %y,    i32 %gsz_e, i32 %mvx, i32 %mvy, i32 %st_rm, i32 %st_gmx, i32 %st_gmy)
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %xr_e, i32 %yr_e, i32 %gsz_e, i32 %mvx, i32 %mvy, i32 %st_rm, i32 %st_gmx, i32 %st_gmy)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %rlm_x0, i32 %rlm_y0, i32 %rtm_x0, i32 %rtm_y0)
  call void @qt_enc_try_smooth_mc(ptr %enc, ptr %bank, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0)
  %p_hr = call ptr @qt_hr_cdf(ptr %bank, i32 %bw, i32 %bh)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep)
  ret void
}

define internal void @qt_dec_p_rect_leaf(
    ptr %dec, ptr %bank, ptr %txb_cdf,
    ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv,
    i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh,
    i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh) {
entry:
  %dlm_x0 = load i32, ptr %last_mv, align 4
  %dlm_yp = getelementptr inbounds i32, ptr %last_mv, i64 1
  %dlm_y0 = load i32, ptr %dlm_yp, align 4
  %dtm_c0 = lshr i32 %x, 3
  %dtm_i0 = shl i32 %dtm_c0, 1
  %dtm_xp = getelementptr inbounds i32, ptr %top_mv, i32 %dtm_i0
  %dtm_x0 = load i32, ptr %dtm_xp, align 4
  %dtm_i1 = or i32 %dtm_i0, 1
  %dtm_yp = getelementptr inbounds i32, ptr %top_mv, i32 %dtm_i1
  %dtm_y0 = load i32, ptr %dtm_yp, align 4
  %pmvx_p = alloca i32, align 4
  %pmvy_p = alloca i32, align 4
  %dmx_p  = alloca i32, align 4
  %dmy_p  = alloca i32, align 4
  call void @qt_get_pmv(ptr %last_mv, ptr %top_mv, i32 %x, i32 %y, ptr %pmvx_p, ptr %pmvy_p)
  %pmvx = load i32, ptr %pmvx_p, align 4
  %pmvy = load i32, ptr %pmvy_p, align 4
  %p_mj = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11
  call void @qt_dec_mv_pair(ptr %dec, ptr %bank, ptr %p_mj, ptr %dmx_p, ptr %dmy_p)
  %dmx = load i32, ptr %dmx_p, align 4
  %dmy = load i32, ptr %dmy_p, align 4
  %mvx = add i32 %pmvx, %dmx
  %mvy = add i32 %pmvy, %dmy
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %mvx, i32 %mvy)
  %has_g = icmp ne ptr %gold, null
  br i1 %has_g, label %do_gold, label %do_single
do_gold:
  %p_rm = call ptr @qt_rm_cdf(ptr %bank, i32 %bw, i32 %bh, i32 %dt)
  %rm_is5 = icmp eq i32 %dt, 3
  %rm_ns = select i1 %rm_is5, i32 4, i32 2
  %rm = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_rm, i32 %rm_ns)
  %rm_nz = icmp ne i32 %rm, 0
  br i1 %rm_nz, label %dec_dm1, label %apply_ref
dec_dm1:
  %dmx1_p = alloca i32, align 4
  %dmy1_p = alloca i32, align 4
  %p_mj1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12
  call void @qt_dec_mv_pair(ptr %dec, ptr %bank, ptr %p_mj1, ptr %dmx1_p, ptr %dmy1_p)
  %dmx1 = load i32, ptr %dmx1_p, align 4
  %dmy1 = load i32, ptr %dmy1_p, align 4
  %pmvx1 = call i32 @qt_scale_ref1_mv(i32 %mvx, i32 %dt, i32 %rm)
  %pmvy1 = call i32 @qt_scale_ref1_mv(i32 %mvy, i32 %dt, i32 %rm)
  %gmvx_d = add i32 %pmvx1, %dmx1
  %gmvy_d = add i32 %pmvy1, %dmy1
  br label %apply_ref
apply_ref:
  %gmvx = phi i32 [ 0, %do_gold ], [ %gmvx_d, %dec_dm1 ]
  %gmvy = phi i32 [ 0, %do_gold ], [ %gmvy_d, %dec_dm1 ]
  %rl2_d = call ptr @qt_get_dec_last2(i32 0)
  call void @qt_mc_apply_ref(ptr %prev, ptr %gold, ptr %rl2_d, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %gmvx, i32 %gmvy, i32 %rm, i32 %dt)
  br label %store_grid
do_single:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy)
  br label %store_grid
store_grid:
  %st_rm  = phi i32 [ 0, %do_single ], [ %rm, %apply_ref ]
  %st_gmx = phi i32 [ 0, %do_single ], [ %gmvx, %apply_ref ]
  %st_gmy = phi i32 [ 0, %do_single ], [ %gmvy, %apply_ref ]
  %is_hz_e = icmp sgt i32 %bw, %bh
  %gsz_e = select i1 %is_hz_e, i32 %bh, i32 %bw
  %x2_e = select i1 %is_hz_e, i32 %bh, i32 0
  %y2_e = select i1 %is_hz_e, i32 0, i32 %bw
  %xr_e = add i32 %x, %x2_e
  %yr_e = add i32 %y, %y2_e
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x,    i32 %y,    i32 %gsz_e, i32 %mvx, i32 %mvy, i32 %st_rm, i32 %st_gmx, i32 %st_gmy)
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %xr_e, i32 %yr_e, i32 %gsz_e, i32 %mvx, i32 %mvy, i32 %st_rm, i32 %st_gmx, i32 %st_gmy)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dlm_x0, i32 %dlm_y0, i32 %dtm_x0, i32 %dtm_y0)
  call void @qt_dec_maybe_smooth_mc(ptr %dec, ptr %bank, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %p_hr = call ptr @qt_hr_cdf(ptr %bank, i32 %bw, i32 %bh)
  %hr = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_hr, i32 1)
  %has_res = icmp ne i32 %hr, 0
  br i1 %has_res, label %dec_res, label %done
dec_res:
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep, i32 1)
  br label %done
done:
  ret void
}

; ============================================================================
define internal void @qt_enc_p_node(
    ptr %enc, ptr %bank, ptr %txb_cdf,
    ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off,
    i32 %x, i32 %y, i32 %sz, i32 %depth,
    i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt,
    ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma) {
entry:
  %rx_rem = sub i32 %w, %x
  %ry_rem = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rx_rem)
  %bh = call i32 @qt_min(i32 %sz, i32 %ry_rem)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %calc_diff, label %ret_now
ret_now:
  ret void

calc_diff:
  %big = icmp sge i32 %sz, 32
  %step = select i1 %big, i32 2, i32 1
  br label %dy
dy:
  %j = phi i32 [ 0, %calc_diff ], [ %jn, %dy_e ]
  %sum_y = phi i32 [ 0, %calc_diff ], [ %sum_x, %dy_e ]
  %sad_y = phi i32 [ 0, %calc_diff ], [ %sad_x, %dy_e ]
  %max_y = phi i32 [ 0, %calc_diff ], [ %max_x, %dy_e ]
  %cnt_y = phi i32 [ 0, %calc_diff ], [ %cnt_x, %dy_e ]
  %yy = add i32 %y, %j
  %pyy = add i32 %yy, %y0_off
  %row = mul i32 %yy, %w
  %prow = mul i32 %pyy, %w
  %base = add i32 %row, %x
  %pbase = add i32 %prow, %x
  br label %dx
dx:
  %i = phi i32 [ 0, %dy ], [ %in, %dx ]
  %sum_c = phi i32 [ %sum_y, %dy ], [ %sum_x, %dx ]
  %sad_c = phi i32 [ %sad_y, %dy ], [ %sad_x, %dx ]
  %max_c = phi i32 [ %max_y, %dy ], [ %max_x, %dx ]
  %cnt_c = phi i32 [ %cnt_y, %dy ], [ %cnt_x, %dx ]
  %idx = add i32 %base, %i
  %pidx = add i32 %pbase, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %idx
  %pr = getelementptr inbounds i8, ptr %prev, i32 %pidx
  %bs = load i8, ptr %ps, align 1
  %br_v = load i8, ptr %pr, align 1
  %vs = zext i8 %bs to i32
  %vr = zext i8 %br_v to i32
  %df = sub i32 %vs, %vr
  %adf = call i32 @qt_abs(i32 %df)
  %sum_x = add i32 %sum_c, %df
  %sad_x = add i32 %sad_c, %adf
  %is_gt_mx = icmp sgt i32 %adf, %max_c
  %max_x = select i1 %is_gt_mx, i32 %adf, i32 %max_c
  %cnt_x = add i32 %cnt_c, 1
  %in = add i32 %i, %step
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %dx, label %dy_e
dy_e:
  %jn = add i32 %j, %step
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %dy, label %decide_skip

decide_skip:
  %mean_d = sdiv i32 %sum_x, %cnt_x
  %sad_avg = sdiv i32 %sad_x, %cnt_x
  %p_pm = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %depth
  %can_split = icmp sgt i32 %sz, 4
  %nsyms = select i1 %can_split, i32 5, i32 1
  %sk_hi = icmp sgt i32 %skip_th, 15
  %sk_hi_not = xor i1 %sk_hi, true
  %sk_ex = sub i32 %skip_th, 15
  %sk_ex_16 = lshr i32 %sk_ex, 4
  %sk_hi_v0 = add i32 %sk_ex_16, 2
  %sk_hi_v = call i32 @qt_min(i32 %sk_hi_v0, i32 5)
  %sk_0_lo = call i32 @qt_min(i32 %skip_th, i32 2)
  %am_d = call i32 @qt_abs(i32 %mean_d)
  %sk_p2 = icmp sge i32 %dt, 0
  %sk_64 = icmp eq i32 %sz, 64
  %sk_lu = icmp eq i32 %is_chroma, 0
  %is_ch_sk = icmp ne i32 %is_chroma, 0
  %sk_dc = icmp sge i32 %am_d, 2
  %sk_d1 = and i1 %sk_p2, %sk_64
  %sk_d2 = and i1 %sk_lu, %sk_dc
  %sk_drift = and i1 %sk_d1, %sk_d2
  %sk_0_std = select i1 %sk_drift, i32 1, i32 %sk_0_lo
  ; Prevent cumulative chroma drift on P2 reference frames in low-bitrate mode
  %sk_ch_ref = and i1 %sk_p2, %is_ch_sk
  %sk_hi_eff = select i1 %sk_ch_ref, i32 1, i32 %sk_hi_v
  %sk_0 = select i1 %sk_hi, i32 %sk_hi_eff, i32 %sk_0_std
  %do_skip_sad0 = icmp sle i32 %sad_avg, %sk_0
  %ch_ref_dc_ok = icmp eq i32 %am_d, 0
  %ch_ref_guard = select i1 %sk_ch_ref, i1 %ch_ref_dc_ok, i1 true
  %do_skip_sad = and i1 %do_skip_sad0, %ch_ref_guard
  ; Prevent emit_skip from freezing moving objects / isolated chroma dots (even at low bitrates)
  %mx_lim_std = select i1 %sk_lu, i32 24, i32 16
  %mx_lim_hi  = select i1 %sk_lu, i32 32, i32 20
  %mx_lim = select i1 %sk_hi, i32 %mx_lim_hi, i32 %mx_lim_std
  %mx_ok = icmp slt i32 %max_x, %mx_lim
  %skip_guard = or i1 %sk_hi, %mx_ok
  %do_skip = and i1 %do_skip_sad, %mx_ok
  br i1 %do_skip, label %emit_skip, label %chk_split

emit_skip:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_pm, i32 %nsyms)
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 0)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 0, i32 0)
  %st_sk = icmp eq i32 %is_chroma, 0
  br i1 %st_sk, label %st_sk_go, label %ret_now
st_sk_go:
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 0, i32 0, i32 0, i32 0, i32 0)
  ret void

chk_split:
  ; Force-split partial-edge blocks (e.g. 64x56 at 1080p, 64x48 at 4K) so they never fall into 4x4 %coarse
  %pe_gt8 = icmp sgt i32 %sz, 8
  %pe_ge32 = icmp sge i32 %sz, 32
  %pe_hsz = lshr i32 %sz, 1
  %pe_w_eq = icmp eq i32 %bw, %sz
  %pe_h_eq = icmp eq i32 %bh, %sz
  %pe_w_hf = icmp eq i32 %bw, %pe_hsz
  %pe_h_hf = icmp eq i32 %bh, %pe_hsz
  %pe_sq = and i1 %pe_w_eq, %pe_h_eq
  %pe_rh = and i1 %pe_w_eq, %pe_h_hf
  %pe_rv = and i1 %pe_w_hf, %pe_h_eq
  %pe_rc0 = or i1 %pe_rh, %pe_rv
  %pe_rc = and i1 %pe_ge32, %pe_rc0
  %pe_ok = or i1 %pe_sq, %pe_rc
  %pe_bad = xor i1 %pe_ok, true
  %pe_force = and i1 %pe_gt8, %pe_bad
  br i1 %pe_force, label %emit_split, label %chk_split_go

chk_split_go:
  br i1 %can_split, label %chk_me_first, label %emit_leaf

chk_me_first:
  %ge8_m  = icmp sge i32 %sz, 8
  %le32_m = icmp sle i32 %sz, 64
  %ge8_bw = icmp sge i32 %bw, 8
  %ge8_bh = icmp sge i32 %bh, 8
  %m_sz_ok = and i1 %ge8_m, %le32_m
  %m_b_ok  = and i1 %ge8_bw, %ge8_bh
  %try_me  = and i1 %m_sz_ok, %m_b_ok
  br i1 %try_me, label %me_before_split, label %chk_huge_split

chk_huge_split:
  ; For sz >= 64 (or partial <8 edge), split whenever sad_avg > split_th/2 so ME runs at <=32!
  %th_huge = lshr i32 %split_th, 1
  %do_sp_h = icmp sgt i32 %sad_avg, %th_huge
  br i1 %do_sp_h, label %emit_split, label %emit_leaf

me_before_split:
  %mvx_p = alloca i32, align 4
  %mvy_p = alloca i32, align 4
  %pmvx_p = alloca i32, align 4
  %pmvy_p = alloca i32, align 4
  %cmv5 = alloca [5 x i32], align 4
  call void @qt_get_pmv(ptr %last_mv, ptr %top_mv, i32 %x, i32 %y, ptr %pmvx_p, ptr %pmvy_p)
  %pmvx = load i32, ptr %pmvx_p, align 4
  %pmvy = load i32, ptr %pmvy_p, align 4
  %lam_mv0 = lshr i32 %qstep, 8
  %lam_mv_std = call i32 @qt_clamp(i32 %lam_mv0, i32 1, i32 6)
  %lam_mv1 = lshr i32 %qstep, 7
  %lam_mv_hi = call i32 @qt_clamp(i32 %lam_mv1, i32 1, i32 14)
  %lam_mv = select i1 %sk_hi, i32 %lam_mv_hi, i32 %lam_mv_std
  %is_ch_me = icmp ne i32 %is_chroma, 0
  br i1 %is_ch_me, label %me_chroma, label %me_luma
me_chroma:
  call void @qt_mvgrid_load(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, ptr %cmv5)
  %p_c0 = getelementptr inbounds [5 x i32], ptr %cmv5, i32 0, i32 0
  %p_c1 = getelementptr inbounds [5 x i32], ptr %cmv5, i32 0, i32 1
  %c_mvx = load i32, ptr %p_c0, align 4
  %c_mvy = load i32, ptr %p_c1, align 4
  store i32 %c_mvx, ptr %mvx_p, align 4
  store i32 %c_mvy, ptr %mvy_p, align 4
  %sad_mc_c = call i32 @qt_mc_sad(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %c_mvx, i32 %c_mvy)
  br label %me_done
me_luma:
  %me_skip_dc = and i1 %sk_drift, true
  %me_low_s   = icmp sle i32 %sad_avg, 2
  %me_zmv     = and i1 %me_skip_dc, %me_low_s
  br i1 %me_zmv, label %me_luma_zmv, label %me_luma_go
me_luma_zmv:
  store i32 0, ptr %mvx_p, align 4
  store i32 0, ptr %mvy_p, align 4
  br label %me_done
me_luma_go:
  %sad_mc_l = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %pmvx, i32 %pmvy, i32 %lam_mv, ptr %mvx_p, ptr %mvy_p)
  br label %me_done
me_done:
  %sad_mc = phi i32 [ %sad_mc_c, %me_chroma ], [ %sad_x, %me_luma_zmv ], [ %sad_mc_l, %me_luma_go ]
  %big_m = icmp sge i32 %bw, 16
  %bw_h = add i32 %bw, 1
  %bh_h = add i32 %bh, 1
  %bw_s = lshr i32 %bw_h, 1
  %bh_s = lshr i32 %bh_h, 1
  %mc_w = select i1 %big_m, i32 %bw_s, i32 %bw
  %mc_h = select i1 %big_m, i32 %bh_s, i32 %bh
  %mc_cnt0 = mul i32 %mc_w, %mc_h
  %mc_cnt_ok = icmp sgt i32 %mc_cnt0, 0
  %mc_cnt = select i1 %mc_cnt_ok, i32 %mc_cnt0, i32 1
  %sad_mc_avg = sdiv i32 %sad_mc, %mc_cnt
  %sk_ex_mc = lshr i32 %sk_ex, 1
  %mc_sk_hi0 = add i32 %sk_ex_mc, 1
  %mc_is_b1 = icmp slt i32 %dt, 0
  %mc_ch_b1 = and i1 %is_ch_me, %mc_is_b1
  %mc_b1_add = select i1 %mc_is_b1, i32 2, i32 0
  %mc_ch_add = select i1 %mc_ch_b1, i32 3, i32 %mc_b1_add
  %mc_sk_hi_raw = add i32 %mc_sk_hi0, %mc_ch_add
  ; On P2 reference chroma, keep mc_sk_th <= 1 to prevent cumulative color drift
  %mc_ch_ref = and i1 %is_ch_me, %sk_p2
  %mc_sk_hi = select i1 %mc_ch_ref, i32 1, i32 %mc_sk_hi_raw
  %mc_sk_th = select i1 %sk_hi, i32 %mc_sk_hi, i32 1
  %mc_skip0 = icmp sle i32 %sad_mc_avg, %mc_sk_th
  %mc_skip_ch_ok = or i1 %sk_lu, %skip_guard
  %mc_skip = and i1 %mc_skip0, %mc_skip_ch_ok
  br i1 %mc_skip, label %emit_mc_pure, label %chk_mc_sp

chk_mc_sp:
  ; Rate-aware P-frame split threshold: 64->32 (0.75x), 32->16 (1.25x), 16->8 (1.75x), 8->4 (2x+12)
  %p_is64 = icmp eq i32 %sz, 64
  %p_is16 = icmp eq i32 %sz, 16
  %p_is8  = icmp eq i32 %sz, 8
  %p_sp2  = shl i32 %split_th, 1
  %p_sph  = lshr i32 %split_th, 1
  %p_spq  = lshr i32 %split_th, 2
  %p_th64 = add i32 %p_sph, %p_spq
  %p_th32 = add i32 %split_th, %p_spq
  %p_th16_0 = add i32 %split_th, %p_sph
  %p_th16 = add i32 %p_th16_0, %p_spq
  %p_th8  = add i32 %p_sp2, 12
  %p_th_0 = select i1 %p_is64, i32 %p_th32, i32 %p_th32
  %p_th_a = select i1 %p_is16, i32 %p_th16, i32 %p_th_0
  %p_eff_th0 = select i1 %p_is8, i32 %p_th8, i32 %p_th_a
  ; In low-bitrate mode (skip_th > 15), bias toward larger motion blocks to save partition/MV bits
  %p_eff_hi = add i32 %p_eff_th0, %sk_ex_mc
  %p_eff_th1 = select i1 %sk_hi, i32 %p_eff_hi, i32 %p_eff_th0
  ; Chroma has ~4x narrower dynamic range than luma: tighten chroma split threshold when skip_th <= 15
  %p_ch_th0 = lshr i32 %p_eff_th0, 2
  %p_ch_lt3 = icmp slt i32 %p_ch_th0, 3
  %p_ch_th = select i1 %p_ch_lt3, i32 3, i32 %p_ch_th0
  %use_ch_th = and i1 %is_ch_me, %sk_hi_not
  %p_eff_th = select i1 %use_ch_th, i32 %p_ch_th, i32 %p_eff_th1
  %do_sp_mc0 = icmp sgt i32 %sad_mc_avg, %p_eff_th
  ; Also split 32x32/16x16 chroma blocks that have a localized high-contrast chroma edge (max_x >= 16)
  %ch_big_mx = icmp sge i32 %max_x, 16
  %ch_gt8 = icmp sgt i32 %sz, 8
  %ch_sp1 = and i1 %use_ch_th, %ch_big_mx
  %ch_sp2 = and i1 %ch_sp1, %ch_gt8
  %do_sp_mc = or i1 %do_sp_mc0, %ch_sp2
  br i1 %do_sp_mc, label %chk_sp8_mc, label %chk_rd_rect

chk_rd_rect:
  ; RD-guided 64x32 (HORZ) / 32x64 (VERT) on full 64x64 luma blocks when sad_mc_avg >= 6
  %rr_is64 = icmp eq i32 %sz, 64
  %rr_bw   = icmp eq i32 %bw, 64
  %rr_bh   = icmp eq i32 %bh, 64
  %rr_luma = icmp eq i32 %is_chroma, 0
  %rr_sad  = icmp sge i32 %sad_mc_avg, 6
  %rr_1 = and i1 %rr_is64, %rr_bw
  %rr_2 = and i1 %rr_bh, %rr_luma
  %rr_3 = and i1 %rr_1, %rr_2
  %rr_go = and i1 %rr_3, %rr_sad
  br i1 %rr_go, label %eval_rd_rect, label %emit_mc_res

eval_rd_rect:
  %rr_htx_p = alloca i32, align 4
  %rr_hty_p = alloca i32, align 4
  %rr_hbx_p = alloca i32, align 4
  %rr_hby_p = alloca i32, align 4
  %rr_vlx_p = alloca i32, align 4
  %rr_vly_p = alloca i32, align 4
  %rr_vrx_p = alloca i32, align 4
  %rr_vry_p = alloca i32, align 4
  %rr_ybot = add i32 %y, 32
  %rr_xrt  = add i32 %x, 32
  %rr_hs_t = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y,       i32 64, i32 32, i32 %pmvx, i32 %pmvy, i32 %lam_mv, ptr %rr_htx_p, ptr %rr_hty_p)
  %rr_htx = load i32, ptr %rr_htx_p, align 4
  %rr_hty = load i32, ptr %rr_hty_p, align 4
  %rr_hs_b = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %rr_ybot, i32 64, i32 32, i32 %rr_htx, i32 %rr_hty, i32 %lam_mv, ptr %rr_hbx_p, ptr %rr_hby_p)
  %rr_hs = add i32 %rr_hs_t, %rr_hs_b
  %rr_vs_l = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x,      i32 %y, i32 32, i32 64, i32 %pmvx, i32 %pmvy, i32 %lam_mv, ptr %rr_vlx_p, ptr %rr_vly_p)
  %rr_vlx = load i32, ptr %rr_vlx_p, align 4
  %rr_vly = load i32, ptr %rr_vly_p, align 4
  %rr_vs_r = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %rr_xrt, i32 %y, i32 32, i32 64, i32 %rr_vlx, i32 %rr_vly, i32 %lam_mv, ptr %rr_vrx_p, ptr %rr_vry_p)
  %rr_vs = add i32 %rr_vs_l, %rr_vs_r
  %rr_h_better = icmp sle i32 %rr_hs, %rr_vs
  %rr_best = select i1 %rr_h_better, i32 %rr_hs, i32 %rr_vs
  ; Require >= 2.0 SAD/px gain (3.0 in low-bitrate mode) to pay for 1 extra MV
  %rr_pen = select i1 %sk_hi, i32 3072, i32 2048
  %rr_best_p = add i32 %rr_best, %rr_pen
  %rr_win = icmp slt i32 %rr_best_p, %sad_mc
  %rr_cur_best = select i1 %rr_win, i32 %rr_best_p, i32 %sad_mc
  ; Also evaluate 4x 32x32 SPLIT on high-error 64x64 blocks (sad_mc_avg >= 12)
  %rr_try4 = icmp sge i32 %sad_mc_avg, 12
  br i1 %rr_try4, label %eval_rd_sp4, label %rr_decide
eval_rd_sp4:
  %s4_pen = select i1 %sk_hi, i32 6912, i32 4608
  %q0x_p = alloca i32, align 4
  %q0y_p = alloca i32, align 4
  %q1x_p = alloca i32, align 4
  %q1y_p = alloca i32, align 4
  %q2x_p = alloca i32, align 4
  %q2y_p = alloca i32, align 4
  %q3x_p = alloca i32, align 4
  %q3y_p = alloca i32, align 4
  %s4_0 = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x,      i32 %y,       i32 32, i32 32, i32 %pmvx, i32 %pmvy, i32 %lam_mv, ptr %q0x_p, ptr %q0y_p)
  %s4_lb0 = add i32 %s4_0, %s4_pen
  %s4_ok0 = icmp slt i32 %s4_lb0, %rr_cur_best
  br i1 %s4_ok0, label %eval_rd_sp4_1, label %rr_decide
eval_rd_sp4_1:
  %q0x = load i32, ptr %q0x_p, align 4
  %q0y = load i32, ptr %q0y_p, align 4
  %s4_1 = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %rr_xrt, i32 %y,       i32 32, i32 32, i32 %q0x,  i32 %q0y,  i32 %lam_mv, ptr %q1x_p, ptr %q1y_p)
  %s4_01 = add i32 %s4_0, %s4_1
  %s4_lb1 = add i32 %s4_01, %s4_pen
  %s4_ok1 = icmp slt i32 %s4_lb1, %rr_cur_best
  br i1 %s4_ok1, label %eval_rd_sp4_2, label %rr_decide
eval_rd_sp4_2:
  %s4_2 = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x,      i32 %rr_ybot, i32 32, i32 32, i32 %q0x,  i32 %q0y,  i32 %lam_mv, ptr %q2x_p, ptr %q2y_p)
  %s4_012 = add i32 %s4_01, %s4_2
  %s4_lb2 = add i32 %s4_012, %s4_pen
  %s4_ok2 = icmp slt i32 %s4_lb2, %rr_cur_best
  br i1 %s4_ok2, label %eval_rd_sp4_3, label %rr_decide
eval_rd_sp4_3:
  %q2x = load i32, ptr %q2x_p, align 4
  %q2y = load i32, ptr %q2y_p, align 4
  %s4_3 = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %rr_xrt, i32 %rr_ybot, i32 32, i32 32, i32 %q2x,  i32 %q2y,  i32 %lam_mv, ptr %q3x_p, ptr %q3y_p)
  %s4_tot = add i32 %s4_012, %s4_3
  ; Require >= 4.5 SAD/px gain (6.75 in low-bitrate mode) to pay for 3 extra MVs
  %s4_p = add i32 %s4_tot, %s4_pen
  %sp4_win = icmp slt i32 %s4_p, %rr_cur_best
  br i1 %sp4_win, label %emit_split, label %rr_decide
rr_decide:
  br i1 %rr_win, label %rr_pick, label %emit_mc_res
rr_pick:
  br i1 %rr_h_better, label %rr_emit_h, label %rr_emit_v
rr_emit_h:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 4, ptr %p_pm, i32 %nsyms)
  %rr_hbx = load i32, ptr %rr_hbx_p, align 4
  %rr_hby = load i32, ptr %rr_hby_p, align 4
  call void @qt_enc_p_rect_leaf(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y,       i32 64, i32 32, i32 %rr_htx, i32 %rr_hty, i32 %qstep, i32 %dt, i32 %lam_mv, ptr %mv_grid, i32 %gw, i32 %gh)
  call void @qt_enc_p_rect_leaf(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %rr_ybot, i32 64, i32 32, i32 %rr_hbx, i32 %rr_hby, i32 %qstep, i32 %dt, i32 %lam_mv, ptr %mv_grid, i32 %gw, i32 %gh)
  ret void
rr_emit_v:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 5, ptr %p_pm, i32 %nsyms)
  %rr_vrx = load i32, ptr %rr_vrx_p, align 4
  %rr_vry = load i32, ptr %rr_vry_p, align 4
  call void @qt_enc_p_rect_leaf(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x,      i32 %y, i32 32, i32 64, i32 %rr_vlx, i32 %rr_vly, i32 %qstep, i32 %dt, i32 %lam_mv, ptr %mv_grid, i32 %gw, i32 %gh)
  call void @qt_enc_p_rect_leaf(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %rr_xrt, i32 %y, i32 32, i32 64, i32 %rr_vrx, i32 %rr_vry, i32 %qstep, i32 %dt, i32 %lam_mv, ptr %mv_grid, i32 %gw, i32 %gh)
  ret void

chk_sp8_mc:
  ; Try HORZ (64x32 or 32x16) before 4-way split on full luma blocks
  %h_is64 = icmp eq i32 %sz, 64
  %h_is32 = icmp eq i32 %sz, 32
  %h_sz_ok = or i1 %h_is64, %h_is32
  %h_bw_ok = icmp eq i32 %bw, %sz
  %h_bh_ok = icmp eq i32 %bh, %sz
  %h_luma  = icmp eq i32 %is_chroma, 0
  %h_ok1 = and i1 %h_sz_ok, %h_bw_ok
  %h_ok2 = and i1 %h_bh_ok, %h_luma
  %try_horz = and i1 %h_ok1, %h_ok2
  br i1 %try_horz, label %eval_horz, label %chk_sp8_only

eval_horz:
  %h_half = lshr i32 %sz, 1
  %h_ybot = add i32 %y, %h_half
  %h_tx_p = alloca i32, align 4
  %h_ty_p = alloca i32, align 4
  %h_bx_p = alloca i32, align 4
  %h_by_p = alloca i32, align 4
  %h_sad_t = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y,      i32 %bw, i32 %h_half, i32 %pmvx, i32 %pmvy, i32 %lam_mv, ptr %h_tx_p, ptr %h_ty_p)
  %h_tx = load i32, ptr %h_tx_p, align 4
  %h_ty = load i32, ptr %h_ty_p, align 4
  %h_sad_b = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %h_ybot, i32 %bw, i32 %h_half, i32 %h_tx, i32 %h_ty, i32 %lam_mv, ptr %h_bx_p, ptr %h_by_p)
  %h_sad_tot = add i32 %h_sad_t, %h_sad_b
  %h_sad_avg = sdiv i32 %h_sad_tot, %mc_cnt
  %do_horz = icmp sle i32 %h_sad_avg, %p_eff_th
  br i1 %do_horz, label %emit_horz, label %eval_vert

eval_vert:
  %v_xrt = add i32 %x, %h_half
  %v_lx_p = alloca i32, align 4
  %v_ly_p = alloca i32, align 4
  %v_rx_p = alloca i32, align 4
  %v_ry_p = alloca i32, align 4
  %v_sad_l = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x,     i32 %y, i32 %h_half, i32 %bh, i32 %pmvx, i32 %pmvy, i32 %lam_mv, ptr %v_lx_p, ptr %v_ly_p)
  %v_lx = load i32, ptr %v_lx_p, align 4
  %v_ly = load i32, ptr %v_ly_p, align 4
  %v_sad_r = call i32 @qt_me_search(ptr %src, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %v_xrt, i32 %y, i32 %h_half, i32 %bh, i32 %v_lx, i32 %v_ly, i32 %lam_mv, ptr %v_rx_p, ptr %v_ry_p)
  %v_sad_tot = add i32 %v_sad_l, %v_sad_r
  %v_sad_avg = sdiv i32 %v_sad_tot, %mc_cnt
  %do_vert = icmp sle i32 %v_sad_avg, %p_eff_th
  br i1 %do_vert, label %emit_vert, label %chk_sp8_only

emit_vert:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 5, ptr %p_pm, i32 %nsyms)
  %v_rx = load i32, ptr %v_rx_p, align 4
  %v_ry = load i32, ptr %v_ry_p, align 4
  call void @qt_enc_p_rect_leaf(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x,     i32 %y, i32 %h_half, i32 %bh, i32 %v_lx, i32 %v_ly, i32 %qstep, i32 %dt, i32 %lam_mv, ptr %mv_grid, i32 %gw, i32 %gh)
  call void @qt_enc_p_rect_leaf(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %v_xrt, i32 %y, i32 %h_half, i32 %bh, i32 %v_rx, i32 %v_ry, i32 %qstep, i32 %dt, i32 %lam_mv, ptr %mv_grid, i32 %gw, i32 %gh)
  ret void

emit_horz:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 4, ptr %p_pm, i32 %nsyms)
  %h_bx = load i32, ptr %h_bx_p, align 4
  %h_by = load i32, ptr %h_by_p, align 4
  call void @qt_enc_p_rect_leaf(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y,      i32 %bw, i32 %h_half, i32 %h_tx, i32 %h_ty, i32 %qstep, i32 %dt, i32 %lam_mv, ptr %mv_grid, i32 %gw, i32 %gh)
  call void @qt_enc_p_rect_leaf(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %h_ybot, i32 %bw, i32 %h_half, i32 %h_bx, i32 %h_by, i32 %qstep, i32 %dt, i32 %lam_mv, ptr %mv_grid, i32 %gw, i32 %gh)
  ret void

chk_sp8_only:
  ; When splitting 8x8 -> 4x4, carry the 8x8 MV down so all 4x4 children are motion-compensated!
  %is_sz8 = icmp eq i32 %sz, 8
  br i1 %is_sz8, label %emit_split8_mc, label %emit_split

emit_split8_mc:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 2, ptr %p_pm, i32 %nsyms)
  %mvx8 = load i32, ptr %mvx_p, align 4
  %mvy8 = load i32, ptr %mvy_p, align 4
  br i1 %is_ch_me, label %sp8_mc_go, label %sp8_enc_mv
sp8_enc_mv:
  %dmx8 = sub i32 %mvx8, %pmvx
  %dmy8 = sub i32 %mvy8, %pmvy
  %p_mj8 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11
  call void @qt_enc_mv_pair(ptr %enc, ptr %bank, ptr %p_mj8, i32 %dmx8, i32 %dmy8)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %mvx8, i32 %mvy8)
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %mvx8, i32 %mvy8, i32 0, i32 0, i32 0)
  br label %sp8_mc_go
sp8_mc_go:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx8, i32 %mvy8)
  %nd8 = add i32 %depth, 1
  %xh8 = add i32 %x, 4
  %yh8 = add i32 %y, 4
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, ptr null, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %h, i32 0, i32 %x,   i32 %y,   i32 4, i32 %nd8, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr null, i32 0, i32 0, i32 %is_chroma)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, ptr null, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %h, i32 0, i32 %xh8, i32 %y,   i32 4, i32 %nd8, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr null, i32 0, i32 0, i32 %is_chroma)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, ptr null, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %h, i32 0, i32 %x,   i32 %yh8, i32 4, i32 %nd8, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr null, i32 0, i32 0, i32 %is_chroma)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, ptr null, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %h, i32 0, i32 %xh8, i32 %yh8, i32 4, i32 %nd8, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr null, i32 0, i32 0, i32 %is_chroma)
  ret void

emit_mc_pure:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_pm, i32 %nsyms)
  %mvx0 = load i32, ptr %mvx_p, align 4
  %mvy0 = load i32, ptr %mvy_p, align 4
  br i1 %is_ch_me, label %pure_chroma_mc, label %pure_luma_mv
pure_chroma_mc:
  %p_crm0 = getelementptr inbounds [5 x i32], ptr %cmv5, i32 0, i32 2
  %p_cgx0 = getelementptr inbounds [5 x i32], ptr %cmv5, i32 0, i32 3
  %p_cgy0 = getelementptr inbounds [5 x i32], ptr %cmv5, i32 0, i32 4
  %crm0_r = load i32, ptr %p_crm0, align 4
  %cgx0_r = load i32, ptr %p_cgx0, align 4
  %cgy0_r = load i32, ptr %p_cgy0, align 4
  %has_g0c = icmp ne ptr %gold, null
  %crm0 = select i1 %has_g0c, i32 %crm0_r, i32 0
  %el2_c0 = call ptr @qt_get_enc_last2(i32 %is_chroma)
  call void @qt_mc_apply_ref(ptr %prev, ptr %gold, ptr %el2_c0, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx0, i32 %mvy0, i32 %cgx0_r, i32 %cgy0_r, i32 %crm0, i32 %dt)
  %p_hr0c = call ptr @qt_hr_cdf(ptr %bank, i32 %bw, i32 %bh)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_hr0c, i32 1)
  ret void
pure_luma_mv:
  %plm_x0 = load i32, ptr %last_mv, align 4
  %plm_yp = getelementptr inbounds i32, ptr %last_mv, i64 1
  %plm_y0 = load i32, ptr %plm_yp, align 4
  %ptm_c0 = lshr i32 %x, 3
  %ptm_i0 = shl i32 %ptm_c0, 1
  %ptm_xp = getelementptr inbounds i32, ptr %top_mv, i32 %ptm_i0
  %ptm_x0 = load i32, ptr %ptm_xp, align 4
  %ptm_i1 = or i32 %ptm_i0, 1
  %ptm_yp = getelementptr inbounds i32, ptr %top_mv, i32 %ptm_i1
  %ptm_y0 = load i32, ptr %ptm_yp, align 4
  %dmx0 = sub i32 %mvx0, %pmvx
  %dmy0 = sub i32 %mvy0, %pmvy
  %p_mj0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11
  call void @qt_enc_mv_pair(ptr %enc, ptr %bank, ptr %p_mj0, i32 %dmx0, i32 %dmy0)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %mvx0, i32 %mvy0)
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %mvx0, i32 %mvy0, i32 0, i32 0, i32 0)
  %has_g0 = icmp ne ptr %gold, null
  br i1 %has_g0, label %pure_rm, label %pure_mc
pure_rm:
  %p_rm0 = call ptr @qt_rm_cdf(ptr %bank, i32 %bw, i32 %bh, i32 %dt)
  %rm0_is5 = icmp eq i32 %dt, 3
  %rm0_ns = select i1 %rm0_is5, i32 4, i32 2
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_rm0, i32 %rm0_ns)
  br label %pure_mc
pure_mc:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx0, i32 %mvy0)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx0, i32 %mvy0, i32 %plm_x0, i32 %plm_y0, i32 %ptm_x0, i32 %ptm_y0)
  call void @qt_enc_try_warp(ptr %enc, ptr %bank, ptr %src, ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx0, i32 %mvy0, i32 %plm_x0, i32 %plm_y0, i32 %ptm_x0, i32 %ptm_y0, i32 1)
  call void @qt_enc_try_smooth_mc(ptr %enc, ptr %bank, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 1)
  %p_hr0 = call ptr @qt_hr_cdf(ptr %bank, i32 %bw, i32 %bh)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_hr0, i32 1)
  ret void

emit_mc_res:
  ; Check Intra fallback (pmode=3) when MC residual is >= 8 avg SAD (P2: 0 penalty; B1: +2 before compound)
  %try_ip = icmp sge i32 %sad_mc_avg, 8
  br i1 %try_ip, label %chk_intra_p, label %do_mc_res
chk_intra_p:
  %ip_mode = call i32 @qt_pick_intra_mode(ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %sad_ip = call i32 @qt_rect_sad(ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  %sad_ip_avg = sdiv i32 %sad_ip, %mc_cnt
  %ip_is_b1 = icmp slt i32 %dt, 0
  %ip_pen = select i1 %ip_is_b1, i32 2, i32 0
  %sad_ip_b = add i32 %sad_ip_avg, %ip_pen
  %use_ip = icmp slt i32 %sad_ip_b, %sad_mc_avg
  br i1 %use_ip, label %emit_intra_p, label %do_mc_res
emit_intra_p:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 3, ptr %p_pm, i32 %nsyms)
  %p_ipm = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 7
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %ip_mode, ptr %p_ipm, i32 14)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 0, i32 0)
  br i1 %is_ch_me, label %ip_dct, label %ip_st
ip_st:
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 0, i32 0, i32 0, i32 0, i32 0)
  br label %ip_dct
ip_dct:
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr null, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep)
  ret void
do_mc_res:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_pm, i32 %nsyms)
  %mvx1 = load i32, ptr %mvx_p, align 4
  %mvy1 = load i32, ptr %mvy_p, align 4
  br i1 %is_ch_me, label %res_chroma_mc, label %res_luma_mv
res_chroma_mc:
  %p_crm1 = getelementptr inbounds [5 x i32], ptr %cmv5, i32 0, i32 2
  %p_cgx1 = getelementptr inbounds [5 x i32], ptr %cmv5, i32 0, i32 3
  %p_cgy1 = getelementptr inbounds [5 x i32], ptr %cmv5, i32 0, i32 4
  %crm1_r = load i32, ptr %p_crm1, align 4
  %cgx1_r = load i32, ptr %p_cgx1, align 4
  %cgy1_r = load i32, ptr %p_cgy1, align 4
  %has_g1c = icmp ne ptr %gold, null
  %crm1 = select i1 %has_g1c, i32 %crm1_r, i32 0
  %el2_c1 = call ptr @qt_get_enc_last2(i32 %is_chroma)
  call void @qt_mc_apply_ref(ptr %prev, ptr %gold, ptr %el2_c1, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx1, i32 %mvy1, i32 %cgx1_r, i32 %cgy1_r, i32 %crm1, i32 %dt)
  br label %res_dct_go
res_luma_mv:
  %rlm_x0 = load i32, ptr %last_mv, align 4
  %rlm_yp = getelementptr inbounds i32, ptr %last_mv, i64 1
  %rlm_y0 = load i32, ptr %rlm_yp, align 4
  %rtm_c0 = lshr i32 %x, 3
  %rtm_i0 = shl i32 %rtm_c0, 1
  %rtm_xp = getelementptr inbounds i32, ptr %top_mv, i32 %rtm_i0
  %rtm_x0 = load i32, ptr %rtm_xp, align 4
  %rtm_i1 = or i32 %rtm_i0, 1
  %rtm_yp = getelementptr inbounds i32, ptr %top_mv, i32 %rtm_i1
  %rtm_y0 = load i32, ptr %rtm_yp, align 4
  %has_g1 = icmp ne ptr %gold, null
  br i1 %has_g1, label %res_dual_ref, label %res_single_ref
res_dual_ref:
  %dmx1_p = alloca i32, align 4
  %dmy1_p = alloca i32, align 4
  %el2_y = call ptr @qt_get_enc_last2(i32 0)
  %rm1 = call i32 @qt_pick_apply_ref(ptr %src, ptr %prev, ptr %gold, ptr %el2_y, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx1, i32 %mvy1, i32 %dt, i32 %lam_mv, ptr %dmx1_p, ptr %dmy1_p)
  %is_c2_a = icmp eq i32 %rm1, 2
  %is_c4_a = icmp eq i32 %rm1, 4
  %do_alt_me = or i1 %is_c2_a, %is_c4_a
  br i1 %do_alt_me, label %alt_comp_me, label %enc_dual_mvs
alt_comp_me:
  %admx1 = load i32, ptr %dmx1_p, align 4
  %admy1 = load i32, ptr %dmy1_p, align 4
  %apx1 = call i32 @qt_scale_ref1_mv(i32 %mvx1, i32 %dt, i32 %rm1)
  %apy1 = call i32 @qt_scale_ref1_mv(i32 %mvy1, i32 %dt, i32 %rm1)
  %agx1 = add i32 %apx1, %admx1
  %agy1 = add i32 %apy1, %admy1
  %alt_ref = select i1 %is_c4_a, ptr %el2_y, ptr %gold
  %gbuf_a = alloca [4096 x i8], align 16
  call void @qt_mc_copy(ptr %alt_ref, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %agx1, i32 %agy1)
  br label %ac_gy
ac_gy:
  %acy = phi i32 [ 0, %alt_comp_me ], [ %acyn, %ac_gye ]
  %acyy = add i32 %y, %acy
  %acrow = mul i32 %acyy, %w
  %acbase = add i32 %acrow, %x
  %acgrow = mul i32 %acy, %bw
  br label %ac_gx
ac_gx:
  %acx = phi i32 [ 0, %ac_gy ], [ %acxn, %ac_gx ]
  %aci = add i32 %acbase, %acx
  %acgi = add i32 %acgrow, %acx
  %acpr = getelementptr inbounds i8, ptr %ref_io, i32 %aci
  %acpg = getelementptr inbounds [4096 x i8], ptr %gbuf_a, i32 0, i32 %acgi
  %acv = load i8, ptr %acpr, align 1
  store i8 %acv, ptr %acpg, align 1
  %acxn = add i32 %acx, 1
  %acxc = icmp slt i32 %acxn, %bw
  br i1 %acxc, label %ac_gx, label %ac_gye
ac_gye:
  %acyn = add i32 %acy, 1
  %acyc = icmp slt i32 %acyn, %bh
  br i1 %acyc, label %ac_gy, label %ac_ref0
ac_ref0:
  %mvx2_p = alloca i32, align 4
  %mvy2_p = alloca i32, align 4
  call void @qt_me_refine_comp(ptr %src, ptr %gbuf_a, ptr %prev, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx1, i32 %mvy1, i32 %pmvx, i32 %pmvy, i32 %lam_mv, ptr %mvx2_p, ptr %mvy2_p)
  %mvx2 = load i32, ptr %mvx2_p, align 4
  %mvy2 = load i32, ptr %mvy2_p, align 4
  %apx2 = call i32 @qt_scale_ref1_mv(i32 %mvx2, i32 %dt, i32 %rm1)
  %apy2 = call i32 @qt_scale_ref1_mv(i32 %mvy2, i32 %dt, i32 %rm1)
  %admx2 = sub i32 %agx1, %apx2
  %admy2 = sub i32 %agy1, %apy2
  store i32 %admx2, ptr %dmx1_p, align 4
  store i32 %admy2, ptr %dmy1_p, align 4
  call void @qt_mc_apply_ref(ptr %prev, ptr %gold, ptr %el2_y, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx2, i32 %mvy2, i32 %agx1, i32 %agy1, i32 %rm1, i32 %dt)
  br label %enc_dual_mvs
enc_dual_mvs:
  %fmvx1 = phi i32 [ %mvx1, %res_dual_ref ], [ %mvx2, %ac_ref0 ]
  %fmvy1 = phi i32 [ %mvy1, %res_dual_ref ], [ %mvy2, %ac_ref0 ]
  %dmx1 = sub i32 %fmvx1, %pmvx
  %dmy1 = sub i32 %fmvy1, %pmvy
  %p_mj1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11
  call void @qt_enc_mv_pair(ptr %enc, ptr %bank, ptr %p_mj1, i32 %dmx1, i32 %dmy1)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %fmvx1, i32 %fmvy1)
  %p_rm1 = call ptr @qt_rm_cdf(ptr %bank, i32 %bw, i32 %bh, i32 %dt)
  %rm1_is5 = icmp eq i32 %dt, 3
  %rm1_ns = select i1 %rm1_is5, i32 4, i32 2
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %rm1, ptr %p_rm1, i32 %rm1_ns)
  %rm1_nz = icmp ne i32 %rm1, 0
  br i1 %rm1_nz, label %enc_ref1_mv, label %st_r0_only
st_r0_only:
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %fmvx1, i32 %fmvy1, i32 0, i32 0, i32 0)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %fmvx1, i32 %fmvy1, i32 %rlm_x0, i32 %rlm_y0, i32 %rtm_x0, i32 %rtm_y0)
  call void @qt_enc_try_warp(ptr %enc, ptr %bank, ptr %src, ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %fmvx1, i32 %fmvy1, i32 %rlm_x0, i32 %rlm_y0, i32 %rtm_x0, i32 %rtm_y0, i32 0)
  call void @qt_enc_try_smooth_mc(ptr %enc, ptr %bank, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0)
  br label %res_dct_go
enc_ref1_mv:
  %edmx1 = load i32, ptr %dmx1_p, align 4
  %edmy1 = load i32, ptr %dmy1_p, align 4
  %p_mjr1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12
  call void @qt_enc_mv_pair(ptr %enc, ptr %bank, ptr %p_mjr1, i32 %edmx1, i32 %edmy1)
  %epx1 = call i32 @qt_scale_ref1_mv(i32 %fmvx1, i32 %dt, i32 %rm1)
  %epy1 = call i32 @qt_scale_ref1_mv(i32 %fmvy1, i32 %dt, i32 %rm1)
  %egx1 = add i32 %epx1, %edmx1
  %egy1 = add i32 %epy1, %edmy1
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %fmvx1, i32 %fmvy1, i32 %rm1, i32 %egx1, i32 %egy1)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %fmvx1, i32 %fmvy1, i32 %rlm_x0, i32 %rlm_y0, i32 %rtm_x0, i32 %rtm_y0)
  call void @qt_enc_try_smooth_mc(ptr %enc, ptr %bank, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0)
  br label %res_dct_go
res_single_ref:
  %dmx1_s = sub i32 %mvx1, %pmvx
  %dmy1_s = sub i32 %mvy1, %pmvy
  %p_mj1_s = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11
  call void @qt_enc_mv_pair(ptr %enc, ptr %bank, ptr %p_mj1_s, i32 %dmx1_s, i32 %dmy1_s)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %mvx1, i32 %mvy1)
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %mvx1, i32 %mvy1, i32 0, i32 0, i32 0)
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx1, i32 %mvy1)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx1, i32 %mvy1, i32 %rlm_x0, i32 %rlm_y0, i32 %rtm_x0, i32 %rtm_y0)
  call void @qt_enc_try_warp(ptr %enc, ptr %bank, ptr %src, ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx1, i32 %mvy1, i32 %rlm_x0, i32 %rlm_y0, i32 %rtm_x0, i32 %rtm_y0, i32 0)
  call void @qt_enc_try_smooth_mc(ptr %enc, ptr %bank, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0)
  br label %res_dct_go
res_dct_go:
  %p_hr1 = call ptr @qt_hr_cdf(ptr %bank, i32 %bw, i32 %bh)
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %p_hr1, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep)
  ret void

emit_split:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 2, ptr %p_pm, i32 %nsyms)
  %hsz = lshr i32 %sz, 1
  %nd = add i32 %depth, 1
  %xh = add i32 %x, %hsz
  %yh = add i32 %y, %hsz
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %x,  i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %xh, i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %x,  i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %xh, i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  ret void

emit_leaf:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_pm, i32 %nsyms)
  %el_diff = icmp ne ptr %prev, %ref_io
  br i1 %el_diff, label %el_cp, label %el_go
el_cp:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 0)
  br label %el_go
el_go:
  %ge4w = icmp sge i32 %bw, 4
  %ge4h = icmp sge i32 %bh, 4
  %use_tx = and i1 %ge4w, %ge4h
  br i1 %use_tx, label %run_dct, label %leaf_dc

leaf_dc:
  %dc_q = call i32 @qt_dc_qstep(i32 %qstep)
  %hq = lshr i32 %dc_q, 1
  %neg = icmp slt i32 %mean_d, 0
  %d_p = add i32 %mean_d, %hq
  %d_n = sub i32 %mean_d, %hq
  %d_r = select i1 %neg, i32 %d_n, i32 %d_p
  %qval = sdiv i32 %d_r, %dc_q
  call void @qt_enc_sint(ptr %enc, ptr %bank, i32 %qval)
  %dq = mul i32 %qval, %dc_q
  call void @qt_add_rect(ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dq)
  ret void

run_dct:
  call void @qt_enc_leaf_dct(ptr %enc, ptr %bank, ptr %txb_cdf, ptr null, ptr %src, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep)
  ret void
}

define internal void @qt_dec_p_node(
    ptr %dec, ptr %bank, ptr %txb_cdf,
    ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off,
    i32 %x, i32 %y, i32 %sz, i32 %depth, i32 %qstep, i32 %dt,
    ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma) {
entry:
  %rx_rem = sub i32 %w, %x
  %ry_rem = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rx_rem)
  %bh = call i32 @qt_min(i32 %sz, i32 %ry_rem)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %dec_mode, label %ret_now
ret_now:
  ret void

dec_mode:
  %p_pm = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %depth
  %can_split = icmp sgt i32 %sz, 4
  %nsyms = select i1 %can_split, i32 5, i32 1
  %mode = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_pm, i32 %nsyms)
  %is_skip = icmp eq i32 %mode, 0
  br i1 %is_skip, label %dec_skip, label %chk_sp
dec_skip:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 0)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 0, i32 0)
  %dst_sk = icmp eq i32 %is_chroma, 0
  br i1 %dst_sk, label %dst_sk_go, label %ret_now
dst_sk_go:
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 0, i32 0, i32 0, i32 0, i32 0)
  ret void

chk_sp:
  %is_sp = icmp eq i32 %mode, 2
  br i1 %is_sp, label %recurse, label %chk_ip_dec

chk_ip_dec:
  %is_ip_d = icmp eq i32 %mode, 3
  br i1 %is_ip_d, label %dec_intra_p, label %chk_horz_dec

chk_horz_dec:
  %is_horz_d = icmp eq i32 %mode, 4
  br i1 %is_horz_d, label %dec_horz, label %chk_vert_dec

chk_vert_dec:
  %is_vert_d = icmp eq i32 %mode, 5
  br i1 %is_vert_d, label %dec_vert, label %do_leaf

dec_vert:
  %dv_half = lshr i32 %sz, 1
  %dv_xrt = add i32 %x, %dv_half
  call void @qt_dec_p_rect_leaf(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x,      i32 %y, i32 %dv_half, i32 %bh, i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh)
  call void @qt_dec_p_rect_leaf(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %dv_xrt, i32 %y, i32 %dv_half, i32 %bh, i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh)
  ret void

dec_horz:
  %dh_half = lshr i32 %sz, 1
  %dh_ybot = add i32 %y, %dh_half
  call void @qt_dec_p_rect_leaf(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y,       i32 %bw, i32 %dh_half, i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh)
  call void @qt_dec_p_rect_leaf(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %dh_ybot, i32 %bw, i32 %dh_half, i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh)
  ret void

dec_intra_p:
  %p_ipmd = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 7
  %ipmd = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_ipmd, i32 14)
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 0, i32 0)
  %dst_ip = icmp eq i32 %is_chroma, 0
  br i1 %dst_ip, label %dst_ip_go, label %dip_apply
dst_ip_go:
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 0, i32 0, i32 0, i32 0, i32 0)
  br label %dip_apply
dip_apply:
  call void @qt_pred_intra_apply(ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %ipmd)
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep, i32 0)
  ret void

recurse:
  %is_sp8 = icmp eq i32 %sz, 8
  %ge8_bw_r = icmp sge i32 %bw, 8
  %ge8_bh_r = icmp sge i32 %bh, 8
  %sp8_b = and i1 %ge8_bw_r, %ge8_bh_r
  %do_sp8_mc = and i1 %is_sp8, %sp8_b
  br i1 %do_sp8_mc, label %rec_sp8_mc, label %rec_norm

rec_sp8_mc:
  %dch8 = icmp ne i32 %is_chroma, 0
  br i1 %dch8, label %rec_sp8_chroma, label %rec_sp8_luma
rec_sp8_chroma:
  %dcmv8 = alloca [5 x i32], align 4
  call void @qt_mvgrid_load(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, ptr %dcmv8)
  %p_dc8x = getelementptr inbounds [5 x i32], ptr %dcmv8, i32 0, i32 0
  %p_dc8y = getelementptr inbounds [5 x i32], ptr %dcmv8, i32 0, i32 1
  %dcmvx8 = load i32, ptr %p_dc8x, align 4
  %dcmvy8 = load i32, ptr %p_dc8y, align 4
  br label %rec_sp8_go
rec_sp8_luma:
  %dpmx8_p = alloca i32, align 4
  %dpmy8_p = alloca i32, align 4
  call void @qt_get_pmv(ptr %last_mv, ptr %top_mv, i32 %x, i32 %y, ptr %dpmx8_p, ptr %dpmy8_p)
  %dpmx8 = load i32, ptr %dpmx8_p, align 4
  %dpmy8 = load i32, ptr %dpmy8_p, align 4
  %p_dmj8 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11
  %ddx8_p = alloca i32, align 4
  %ddy8_p = alloca i32, align 4
  call void @qt_dec_mv_pair(ptr %dec, ptr %bank, ptr %p_dmj8, ptr %ddx8_p, ptr %ddy8_p)
  %ddx8 = load i32, ptr %ddx8_p, align 4
  %ddy8 = load i32, ptr %ddy8_p, align 4
  %dmvx8_l = add i32 %dpmx8, %ddx8
  %dmvy8_l = add i32 %dpmy8, %ddy8
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %dmvx8_l, i32 %dmvy8_l)
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %dmvx8_l, i32 %dmvy8_l, i32 0, i32 0, i32 0)
  br label %rec_sp8_go
rec_sp8_go:
  %dmvx8 = phi i32 [ %dcmvx8, %rec_sp8_chroma ], [ %dmvx8_l, %rec_sp8_luma ]
  %dmvy8 = phi i32 [ %dcmvy8, %rec_sp8_chroma ], [ %dmvy8_l, %rec_sp8_luma ]
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dmvx8, i32 %dmvy8)
  %dnd8 = add i32 %depth, 1
  %dxh8 = add i32 %x, 4
  %dyh8 = add i32 %y, 4
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, ptr null, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %h, i32 0, i32 %x,    i32 %y,    i32 4, i32 %dnd8, i32 %qstep, i32 %dt, ptr null, i32 0, i32 0, i32 %is_chroma)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, ptr null, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %h, i32 0, i32 %dxh8, i32 %y,    i32 4, i32 %dnd8, i32 %qstep, i32 %dt, ptr null, i32 0, i32 0, i32 %is_chroma)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, ptr null, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %h, i32 0, i32 %x,    i32 %dyh8, i32 4, i32 %dnd8, i32 %qstep, i32 %dt, ptr null, i32 0, i32 0, i32 %is_chroma)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, ptr null, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %h, i32 0, i32 %dxh8, i32 %dyh8, i32 4, i32 %dnd8, i32 %qstep, i32 %dt, ptr null, i32 0, i32 0, i32 %is_chroma)
  ret void

rec_norm:
  %hsz = lshr i32 %sz, 1
  %nd = add i32 %depth, 1
  %xh = add i32 %x, %hsz
  %yh = add i32 %y, %hsz
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %x,  i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %xh, i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %x,  i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %xh, i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  ret void

do_leaf:
  %ge4w = icmp sge i32 %bw, 4
  %ge4h = icmp sge i32 %bh, 4
  %use_tx = and i1 %ge4w, %ge4h
  br i1 %use_tx, label %leaf_mc_dct, label %leaf_dc

leaf_dc:
  %ldc_diff = icmp ne ptr %prev, %ref_io
  br i1 %ldc_diff, label %ldc_cp, label %ldc_go
ldc_cp:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 0)
  br label %ldc_go
ldc_go:
  %dc_q = call i32 @qt_dc_qstep(i32 %qstep)
  %qval = call i32 @qt_dec_sint(ptr %dec, ptr %bank)
  %dq = mul i32 %qval, %dc_q
  call void @qt_add_rect(ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dq)
  ret void

leaf_mc_dct:
  %ge8 = icmp sge i32 %sz, 8
  %le32 = icmp sle i32 %sz, 64
  %ge8_bw = icmp sge i32 %bw, 8
  %ge8_bh = icmp sge i32 %bh, 8
  %mc_s = and i1 %ge8, %le32
  %mc_b = and i1 %ge8_bw, %ge8_bh
  %do_mc = and i1 %mc_s, %mc_b
  br i1 %do_mc, label %run_mc, label %run_dct_pre

run_dct_pre:
  %rdp_diff = icmp ne ptr %prev, %ref_io
  br i1 %rdp_diff, label %rdp_cp, label %run_dct
rdp_cp:
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 0, i32 0)
  br label %run_dct

run_mc:
  %dch_mc = icmp ne i32 %is_chroma, 0
  br i1 %dch_mc, label %dec_chroma_mc, label %dec_luma_mc
dec_chroma_mc:
  %dcmv5 = alloca [5 x i32], align 4
  call void @qt_mvgrid_load(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, ptr %dcmv5)
  %p_dc0 = getelementptr inbounds [5 x i32], ptr %dcmv5, i32 0, i32 0
  %p_dc1 = getelementptr inbounds [5 x i32], ptr %dcmv5, i32 0, i32 1
  %p_dc2 = getelementptr inbounds [5 x i32], ptr %dcmv5, i32 0, i32 2
  %p_dc3 = getelementptr inbounds [5 x i32], ptr %dcmv5, i32 0, i32 3
  %p_dc4 = getelementptr inbounds [5 x i32], ptr %dcmv5, i32 0, i32 4
  %dc_mx = load i32, ptr %p_dc0, align 4
  %dc_my = load i32, ptr %p_dc1, align 4
  %dc_rm0 = load i32, ptr %p_dc2, align 4
  %dc_gx = load i32, ptr %p_dc3, align 4
  %dc_gy = load i32, ptr %p_dc4, align 4
  %has_gdc = icmp ne ptr %gold, null
  %dc_rm = select i1 %has_gdc, i32 %dc_rm0, i32 0
  %dl2_c = call ptr @qt_get_dec_last2(i32 %is_chroma)
  call void @qt_mc_apply_ref(ptr %prev, ptr %gold, ptr %dl2_c, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dc_mx, i32 %dc_my, i32 %dc_gx, i32 %dc_gy, i32 %dc_rm, i32 %dt)
  br label %dec_hr_go
dec_luma_mc:
  %dlm_x0 = load i32, ptr %last_mv, align 4
  %dlm_yp = getelementptr inbounds i32, ptr %last_mv, i64 1
  %dlm_y0 = load i32, ptr %dlm_yp, align 4
  %dtm_c0 = lshr i32 %x, 3
  %dtm_i0 = shl i32 %dtm_c0, 1
  %dtm_xp = getelementptr inbounds i32, ptr %top_mv, i32 %dtm_i0
  %dtm_x0 = load i32, ptr %dtm_xp, align 4
  %dtm_i1 = or i32 %dtm_i0, 1
  %dtm_yp = getelementptr inbounds i32, ptr %top_mv, i32 %dtm_i1
  %dtm_y0 = load i32, ptr %dtm_yp, align 4
  %dpmx_p = alloca i32, align 4
  %dpmy_p = alloca i32, align 4
  call void @qt_get_pmv(ptr %last_mv, ptr %top_mv, i32 %x, i32 %y, ptr %dpmx_p, ptr %dpmy_p)
  %dpmx = load i32, ptr %dpmx_p, align 4
  %dpmy = load i32, ptr %dpmy_p, align 4
  %p_dmj = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 11
  %ddx_p = alloca i32, align 4
  %ddy_p = alloca i32, align 4
  call void @qt_dec_mv_pair(ptr %dec, ptr %bank, ptr %p_dmj, ptr %ddx_p, ptr %ddy_p)
  %ddx = load i32, ptr %ddx_p, align 4
  %ddy = load i32, ptr %ddy_p, align 4
  %mvx = add i32 %dpmx, %ddx
  %mvy = add i32 %dpmy, %ddy
  call void @qt_set_mv(ptr %last_mv, ptr %top_mv, i32 %w, i32 %x, i32 %bw, i32 %mvx, i32 %mvy)
  %has_gd = icmp ne ptr %gold, null
  br i1 %has_gd, label %dec_dual_ref, label %dec_single_ref
dec_dual_ref:
  %p_rmd = call ptr @qt_rm_cdf(ptr %bank, i32 %bw, i32 %bh, i32 %dt)
  %rmd_is5 = icmp eq i32 %dt, 3
  %rmd_ns = select i1 %rmd_is5, i32 4, i32 2
  %rmd = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_rmd, i32 %rmd_ns)
  %rmd_nz = icmp ne i32 %rmd, 0
  br i1 %rmd_nz, label %dec_ref1_mv, label %dec_ref0_only
dec_ref0_only:
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %mvx, i32 %mvy, i32 0, i32 0, i32 0)
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dlm_x0, i32 %dlm_y0, i32 %dtm_x0, i32 %dtm_y0)
  call void @qt_dec_maybe_warp(ptr %dec, ptr %bank, ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dlm_x0, i32 %dlm_y0, i32 %dtm_x0, i32 %dtm_y0)
  call void @qt_dec_maybe_smooth_mc(ptr %dec, ptr %bank, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  br label %dec_hr_go
dec_ref1_mv:
  %p_dmjr1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 12
  %ddmx1_p = alloca i32, align 4
  %ddmy1_p = alloca i32, align 4
  call void @qt_dec_mv_pair(ptr %dec, ptr %bank, ptr %p_dmjr1, ptr %ddmx1_p, ptr %ddmy1_p)
  %ddmx1 = load i32, ptr %ddmx1_p, align 4
  %ddmy1 = load i32, ptr %ddmy1_p, align 4
  %dpmvx1 = call i32 @qt_scale_ref1_mv(i32 %mvx, i32 %dt, i32 %rmd)
  %dpmvy1 = call i32 @qt_scale_ref1_mv(i32 %mvy, i32 %dt, i32 %rmd)
  %dgmvx = add i32 %dpmvx1, %ddmx1
  %dgmvy = add i32 %dpmvy1, %ddmy1
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %mvx, i32 %mvy, i32 %rmd, i32 %dgmvx, i32 %dgmvy)
  %dl2_y = call ptr @qt_get_dec_last2(i32 0)
  call void @qt_mc_apply_ref(ptr %prev, ptr %gold, ptr %dl2_y, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dgmvx, i32 %dgmvy, i32 %rmd, i32 %dt)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dlm_x0, i32 %dlm_y0, i32 %dtm_x0, i32 %dtm_y0)
  call void @qt_dec_maybe_smooth_mc(ptr %dec, ptr %bank, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  br label %dec_hr_go
dec_single_ref:
  call void @qt_mvgrid_store(ptr %mv_grid, i32 %gw, i32 %gh, i32 %x, i32 %y, i32 %sz, i32 %mvx, i32 %mvy, i32 0, i32 0, i32 0)
  call void @qt_mc_copy(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy)
  call void @qt_obmc_blend(ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dlm_x0, i32 %dlm_y0, i32 %dtm_x0, i32 %dtm_y0)
  call void @qt_dec_maybe_warp(ptr %dec, ptr %bank, ptr %prev, ptr %ref_io, i32 %w, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %mvx, i32 %mvy, i32 %dlm_x0, i32 %dlm_y0, i32 %dtm_x0, i32 %dtm_y0)
  call void @qt_dec_maybe_smooth_mc(ptr %dec, ptr %bank, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh)
  br label %dec_hr_go
dec_hr_go:
  %p_hr = call ptr @qt_hr_cdf(ptr %bank, i32 %bw, i32 %bh)
  %hr = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_hr, i32 1)
  %has_r = icmp ne i32 %hr, 0
  br i1 %has_r, label %run_dct, label %ret_now

run_dct:
  %known_nz = phi i32 [ 0, %run_dct_pre ], [ 0, %rdp_cp ], [ 1, %dec_hr_go ]
  call void @qt_dec_leaf_dct(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %qstep, i32 %known_nz)
  ret void
}

define internal i32 @qt_cdef_tap(i32 %d, i32 %s) alwaysinline {
entry:
  %neg = icmp slt i32 %d, 0
  %ad = call i32 @qt_abs(i32 %d)
  %ad_s = ashr i32 %ad, 2
  %rem0 = sub i32 %s, %ad_s
  %rem_ok = icmp sgt i32 %rem0, 0
  %rem = select i1 %rem_ok, i32 %rem0, i32 0
  %m = call i32 @qt_min(i32 %ad, i32 %rem)
  %nm = sub i32 0, %m
  %res = select i1 %neg, i32 %nm, i32 %m
  ret i32 %res
}

define internal void @qt_cdef_plane(ptr %buf, i32 %w, i32 %h, i32 %qstep) {
entry:
  %s0 = ashr i32 %qstep, 6
  %s = call i32 @qt_clamp(i32 %s0, i32 0, i32 6)
  %ok_s = icmp sgt i32 %s, 0
  %ok_w = icmp sge i32 %w, 4
  %ok_h = icmp sge i32 %h, 4
  %ok1 = and i1 %ok_s, %ok_w
  %ok = and i1 %ok1, %ok_h
  br i1 %ok, label %try_gpu, label %done
try_gpu:
  %g_cd = call i32 @ironav2_metal_cdef_plane(ptr %buf, i32 %w, i32 %h, i32 %s)
  %g_ok = icmp ne i32 %g_cd, 0
  br i1 %g_ok, label %done, label %run
run:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %sz = mul i64 %w64, %h64
  %tmp = call ptr @malloc(i64 %sz)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %tmp, ptr align 1 %buf, i64 %sz, i1 false)
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  br label %yl
yl:
  %y = phi i32 [ 1, %run ], [ %yn, %ye ]
  %row = mul i32 %y, %w
  %row_u = sub i32 %row, %w
  %row_d = add i32 %row, %w
  br label %xl
xl:
  %x = phi i32 [ 1, %yl ], [ %xn, %cd_apply ]
  %ic = add i32 %row, %x
  %iu = add i32 %row_u, %x
  %id = add i32 %row_d, %x
  %pc = getelementptr inbounds i8, ptr %tmp, i32 %ic
  %pl = getelementptr inbounds i8, ptr %pc, i32 -1
  %pr = getelementptr inbounds i8, ptr %pc, i32 1
  %pu = getelementptr inbounds i8, ptr %tmp, i32 %iu
  %pul = getelementptr inbounds i8, ptr %pu, i32 -1
  %pur = getelementptr inbounds i8, ptr %pu, i32 1
  %pd = getelementptr inbounds i8, ptr %tmp, i32 %id
  %pdl = getelementptr inbounds i8, ptr %pd, i32 -1
  %pdr = getelementptr inbounds i8, ptr %pd, i32 1
  %vc8 = load i8, ptr %pc, align 1
  %vl8 = load i8, ptr %pl, align 1
  %vr8 = load i8, ptr %pr, align 1
  %vu8 = load i8, ptr %pu, align 1
  %vd8 = load i8, ptr %pd, align 1
  %vul8 = load i8, ptr %pul, align 1
  %vur8 = load i8, ptr %pur, align 1
  %vdl8 = load i8, ptr %pdl, align 1
  %vdr8 = load i8, ptr %pdr, align 1
  %vc = zext i8 %vc8 to i32
  %vl = zext i8 %vl8 to i32
  %vr = zext i8 %vr8 to i32
  %vu = zext i8 %vu8 to i32
  %vd = zext i8 %vd8 to i32
  %vul = zext i8 %vul8 to i32
  %vur = zext i8 %vur8 to i32
  %vdl = zext i8 %vdl8 to i32
  %vdr = zext i8 %vdr8 to i32
  %dl = sub i32 %vl, %vc
  %dr = sub i32 %vr, %vc
  %du = sub i32 %vu, %vc
  %dd = sub i32 %vd, %vc
  %dul = sub i32 %vul, %vc
  %dur = sub i32 %vur, %vc
  %ddl = sub i32 %vdl, %vc
  %ddr = sub i32 %vdr, %vc
  ; Per-pixel 4-direction local gradient CDEF (0 cross-edge blur, 1.5x along-edge deringing)
  %adl = call i32 @qt_abs(i32 %dl)
  %adr = call i32 @qt_abs(i32 %dr)
  %adu = call i32 @qt_abs(i32 %du)
  %add = call i32 @qt_abs(i32 %dd)
  %adul = call i32 @qt_abs(i32 %dul)
  %adur = call i32 @qt_abs(i32 %dur)
  %addl = call i32 @qt_abs(i32 %ddl)
  %addr = call i32 @qt_abs(i32 %ddr)
  %gh = add i32 %adl, %adr
  %gv = add i32 %adu, %add
  %gd1 = add i32 %adul, %addr
  %gd2 = add i32 %adur, %addl
  %sh = lshr i32 %s, 1
  %sp = add i32 %s, %sh
  %c_hv = icmp sle i32 %gh, %gv
  %m_hv = select i1 %c_hv, i32 %gh, i32 %gv
  %c_d12 = icmp sle i32 %gd1, %gd2
  %m_d12 = select i1 %c_d12, i32 %gd1, i32 %gd2
  %use_hv = icmp sle i32 %m_hv, %m_d12
  br i1 %use_hv, label %cd_hv, label %cd_diag
cd_hv:
  %p0_hv = select i1 %c_hv, i32 %dl, i32 %du
  %p1_hv = select i1 %c_hv, i32 %dr, i32 %dd
  %fp0_hv = call i32 @qt_cdef_tap(i32 %p0_hv, i32 %sp)
  %fp1_hv = call i32 @qt_cdef_tap(i32 %p1_hv, i32 %sp)
  %fo0_hv = call i32 @qt_cdef_tap(i32 %dul, i32 %s)
  %fo1_hv = call i32 @qt_cdef_tap(i32 %dur, i32 %s)
  %fo2_hv = call i32 @qt_cdef_tap(i32 %ddl, i32 %s)
  %fo3_hv = call i32 @qt_cdef_tap(i32 %ddr, i32 %s)
  %sp_hv = add i32 %fp0_hv, %fp1_hv
  %sp4_hv = shl i32 %sp_hv, 2
  %so01_hv = add i32 %fo0_hv, %fo1_hv
  %so23_hv = add i32 %fo2_hv, %fo3_hv
  %so_hv = add i32 %so01_hv, %so23_hv
  %so2_hv = shl i32 %so_hv, 1
  %tot_hv = add i32 %sp4_hv, %so2_hv
  br label %cd_apply
cd_diag:
  %p0_dg = select i1 %c_d12, i32 %dul, i32 %dur
  %p1_dg = select i1 %c_d12, i32 %ddr, i32 %ddl
  %fp0_dg = call i32 @qt_cdef_tap(i32 %p0_dg, i32 %sp)
  %fp1_dg = call i32 @qt_cdef_tap(i32 %p1_dg, i32 %sp)
  %fo0_dg = call i32 @qt_cdef_tap(i32 %dl, i32 %s)
  %fo1_dg = call i32 @qt_cdef_tap(i32 %dr, i32 %s)
  %fo2_dg = call i32 @qt_cdef_tap(i32 %du, i32 %s)
  %fo3_dg = call i32 @qt_cdef_tap(i32 %dd, i32 %s)
  %sp_dg = add i32 %fp0_dg, %fp1_dg
  %sp4_dg = shl i32 %sp_dg, 2
  %so01_dg = add i32 %fo0_dg, %fo1_dg
  %so23_dg = add i32 %fo2_dg, %fo3_dg
  %so_dg = add i32 %so01_dg, %so23_dg
  %so2_dg = shl i32 %so_dg, 1
  %tot_dg = add i32 %sp4_dg, %so2_dg
  br label %cd_apply
cd_apply:
  %tot = phi i32 [ %tot_hv, %cd_hv ], [ %tot_dg, %cd_diag ]
  %tot_r = add i32 %tot, 8
  %delta = ashr i32 %tot_r, 4
  %out0 = add i32 %vc, %delta
  %out = call i32 @qt_clamp255(i32 %out0)
  %out8 = trunc i32 %out to i8
  %po = getelementptr inbounds i8, ptr %buf, i32 %ic
  store i8 %out8, ptr %po, align 1
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, %wm1
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, %hm1
  br i1 %yc, label %yl, label %fin
fin:
  call void @free(ptr %tmp)
  br label %done
done:
  ret void
}

; ============================================================================
; AV2-Style 5-Tap Separable <16 x i16> SIMD Wiener Loop Restoration (Bit-Exact)
; ============================================================================
declare <16 x i16> @llvm.abs.v16i16(<16 x i16>, i1 immarg)

define internal <16 x i8> @qt_wiener5_step_v16(
    <16 x i16> %p0, <16 x i16> %pm1, <16 x i16> %pp1,
    <16 x i16> %pm2, <16 x i16> %pp2,
    <16 x i16> %vw1, <16 x i16> %vw2) alwaysinline {
entry:
  %p0_2 = shl <16 x i16> %p0, splat (i16 1)
  %s1 = add <16 x i16> %pm1, %pp1
  %d1 = sub <16 x i16> %s1, %p0_2
  %s2 = add <16 x i16> %pm2, %pp2
  %d2 = sub <16 x i16> %s2, %p0_2
  %t1 = mul <16 x i16> %vw1, %d1
  %t2 = mul <16 x i16> %vw2, %d2
  %ts = add <16 x i16> %t1, %t2
  %tr = add <16 x i16> %ts, splat (i16 64)
  %delta = ashr <16 x i16> %tr, splat (i16 7)
  %res0 = add <16 x i16> %p0, %delta
  %res8 = call <16 x i8> @qt_clamp255_v16(<16 x i16> %res0)
  ret <16 x i8> %res8
}

define internal void @qt_wiener_apply_h(ptr %in, ptr %out, i32 %w, i32 %h, i32 %w1, i32 %w2) {
entry:
  %z1 = icmp eq i32 %w1, 0
  %z2 = icmp eq i32 %w2, 0
  %z12 = and i1 %z1, %z2
  br i1 %z12, label %copy_only, label %run
copy_only:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %sz = mul i64 %w64, %h64
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %in, i64 %sz, i1 false)
  ret void
run:
  %wm1 = sub i32 %w, 1
  %wm2 = sub i32 %w, 2
  %w1_16 = trunc i32 %w1 to i16
  %w2_16 = trunc i32 %w2 to i16
  %v1_0 = insertelement <16 x i16> poison, i16 %w1_16, i32 0
  %vw1  = shufflevector <16 x i16> %v1_0, <16 x i16> poison, <16 x i32> zeroinitializer
  %v2_0 = insertelement <16 x i16> poison, i16 %w2_16, i32 0
  %vw2  = shufflevector <16 x i16> %v2_0, <16 x i16> poison, <16 x i32> zeroinitializer
  %vlim = sub i32 %wm2, 15
  %use_fast_w = icmp sgt i32 %vlim, 2
  br label %yl
yl:
  %y = phi i32 [ 0, %run ], [ %yn, %ye ]
  %row = mul i32 %y, %w
  br i1 %use_fast_w, label %xl_left, label %xl
xl_left:
  %xl_i = phi i32 [ 0, %yl ], [ %xl_in, %xl_left ]
  %lxm2 = call i32 @qt_clamp(i32 0, i32 0, i32 %wm1)
  %lxm1_0 = sub i32 %xl_i, 1
  %lxm1 = call i32 @qt_clamp(i32 %lxm1_0, i32 0, i32 %wm1)
  %lxp1 = add i32 %xl_i, 1
  %lxp2 = add i32 %xl_i, 2
  %li0  = add i32 %row, %xl_i
  %lim2 = add i32 %row, %lxm2
  %lim1 = add i32 %row, %lxm1
  %lip1 = add i32 %row, %lxp1
  %lip2 = add i32 %row, %lxp2
  %lq0  = getelementptr inbounds i8, ptr %in, i32 %li0
  %lqm2 = getelementptr inbounds i8, ptr %in, i32 %lim2
  %lqm1 = getelementptr inbounds i8, ptr %in, i32 %lim1
  %lqp1 = getelementptr inbounds i8, ptr %in, i32 %lip1
  %lqp2 = getelementptr inbounds i8, ptr %in, i32 %lip2
  %lb0  = load i8, ptr %lq0, align 1
  %lbm2 = load i8, ptr %lqm2, align 1
  %lbm1 = load i8, ptr %lqm1, align 1
  %lbp1 = load i8, ptr %lqp1, align 1
  %lbp2 = load i8, ptr %lqp2, align 1
  %lp0  = zext i8 %lb0 to i32
  %lpm2 = zext i8 %lbm2 to i32
  %lpm1 = zext i8 %lbm1 to i32
  %lpp1 = zext i8 %lbp1 to i32
  %lpp2 = zext i8 %lbp2 to i32
  %lp0_2 = shl i32 %lp0, 1
  %ls1 = add i32 %lpm1, %lpp1
  %ld1 = sub i32 %ls1, %lp0_2
  %ls2 = add i32 %lpm2, %lpp2
  %ld2 = sub i32 %ls2, %lp0_2
  %lt1 = mul i32 %w1, %ld1
  %lt2 = mul i32 %w2, %ld2
  %lts = add i32 %lt1, %lt2
  %ltr = add i32 %lts, 64
  %ldelta0 = ashr i32 %ltr, 7
  %lad1 = call i32 @qt_abs(i32 %ld1)
  %lis_mid = icmp sge i32 %lad1, 9999
  %lis_hi  = icmp sge i32 %lad1, 9999
  %lis_edge = icmp sge i32 %lad1, 9999
  %ldelta_h = ashr i32 %ldelta0, 1
  %ldelta_q = ashr i32 %ldelta0, 2
  %ldelta_m = select i1 %lis_mid, i32 %ldelta_h, i32 %ldelta0
  %ldelta_2 = select i1 %lis_hi, i32 %ldelta_q, i32 %ldelta_m
  %ldelta = select i1 %lis_edge, i32 0, i32 %ldelta_2
  %lres0 = add i32 %lp0, %ldelta
  %lres = call i32 @qt_clamp255(i32 %lres0)
  %lres8 = trunc i32 %lres to i8
  %lqo = getelementptr inbounds i8, ptr %out, i32 %li0
  store i8 %lres8, ptr %lqo, align 1
  %xl_in = add i32 %xl_i, 1
  %xl_lc = icmp slt i32 %xl_in, 2
  br i1 %xl_lc, label %xl_left, label %xl_mid
xl_mid:
  ; 16-wide <16 x i16> SIMD interior loop (100% bit-exact!)
  %mx = phi i32 [ 2, %xl_left ], [ %mxn, %xl_mid ]
  %mi0 = add i32 %row, %mx
  %mq0  = getelementptr inbounds i8, ptr %in, i32 %mi0
  %mqm2 = getelementptr inbounds i8, ptr %mq0, i32 -2
  %mqm1 = getelementptr inbounds i8, ptr %mq0, i32 -1
  %mqp1 = getelementptr inbounds i8, ptr %mq0, i32 1
  %mqp2 = getelementptr inbounds i8, ptr %mq0, i32 2
  %vb0  = load <16 x i8>, ptr %mq0,  align 1
  %vbm2 = load <16 x i8>, ptr %mqm2, align 1
  %vbm1 = load <16 x i8>, ptr %mqm1, align 1
  %vbp1 = load <16 x i8>, ptr %mqp1, align 1
  %vbp2 = load <16 x i8>, ptr %mqp2, align 1
  %vp0  = zext <16 x i8> %vb0  to <16 x i16>
  %vpm2 = zext <16 x i8> %vbm2 to <16 x i16>
  %vpm1 = zext <16 x i8> %vbm1 to <16 x i16>
  %vpp1 = zext <16 x i8> %vbp1 to <16 x i16>
  %vpp2 = zext <16 x i8> %vbp2 to <16 x i16>
  %vr8 = call <16 x i8> @qt_wiener5_step_v16(<16 x i16> %vp0, <16 x i16> %vpm1, <16 x i16> %vpp1, <16 x i16> %vpm2, <16 x i16> %vpp2, <16 x i16> %vw1, <16 x i16> %vw2)
  %mqo = getelementptr inbounds i8, ptr %out, i32 %mi0
  store <16 x i8> %vr8, ptr %mqo, align 1
  %mxn = add i32 %mx, 16
  %mxc = icmp slt i32 %mxn, %vlim
  br i1 %mxc, label %xl_mid, label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %mxn, %xl_mid ], [ %xn, %xl ]
  %xm2_0 = sub i32 %x, 2
  %xm1_0 = sub i32 %x, 1
  %xp1_0 = add i32 %x, 1
  %xp2_0 = add i32 %x, 2
  %cxm2 = call i32 @qt_clamp(i32 %xm2_0, i32 0, i32 %wm1)
  %cxm1 = call i32 @qt_clamp(i32 %xm1_0, i32 0, i32 %wm1)
  %cxp1 = call i32 @qt_clamp(i32 %xp1_0, i32 0, i32 %wm1)
  %cxp2 = call i32 @qt_clamp(i32 %xp2_0, i32 0, i32 %wm1)
  %i0  = add i32 %row, %x
  %im2 = add i32 %row, %cxm2
  %im1 = add i32 %row, %cxm1
  %ip1 = add i32 %row, %cxp1
  %ip2 = add i32 %row, %cxp2
  %q0  = getelementptr inbounds i8, ptr %in, i32 %i0
  %qm2 = getelementptr inbounds i8, ptr %in, i32 %im2
  %qm1 = getelementptr inbounds i8, ptr %in, i32 %im1
  %qp1 = getelementptr inbounds i8, ptr %in, i32 %ip1
  %qp2 = getelementptr inbounds i8, ptr %in, i32 %ip2
  %b0  = load i8, ptr %q0, align 1
  %bm2 = load i8, ptr %qm2, align 1
  %bm1 = load i8, ptr %qm1, align 1
  %bp1 = load i8, ptr %qp1, align 1
  %bp2 = load i8, ptr %qp2, align 1
  %p0  = zext i8 %b0 to i32
  %pm2 = zext i8 %bm2 to i32
  %pm1 = zext i8 %bm1 to i32
  %pp1 = zext i8 %bp1 to i32
  %pp2 = zext i8 %bp2 to i32
  %p0_2 = shl i32 %p0, 1
  %s1 = add i32 %pm1, %pp1
  %d1 = sub i32 %s1, %p0_2
  %s2 = add i32 %pm2, %pp2
  %d2 = sub i32 %s2, %p0_2
  %t1 = mul i32 %w1, %d1
  %t2 = mul i32 %w2, %d2
  %ts = add i32 %t1, %t2
  %tr = add i32 %ts, 64
  %delta0 = ashr i32 %tr, 7
  %d1_neg = sub i32 0, %d1
  %d1_isneg = icmp slt i32 %d1, 0
  %ad1 = select i1 %d1_isneg, i32 %d1_neg, i32 %d1
  %is_mid = icmp sge i32 %ad1, 9999
  %is_hi  = icmp sge i32 %ad1, 9999
  %is_edge = icmp sge i32 %ad1, 9999
  %delta_h = ashr i32 %delta0, 1
  %delta_q = ashr i32 %delta0, 2
  %delta_m = select i1 %is_mid, i32 %delta_h, i32 %delta0
  %delta_2 = select i1 %is_hi, i32 %delta_q, i32 %delta_m
  %delta = select i1 %is_edge, i32 0, i32 %delta_2
  %res0 = add i32 %p0, %delta
  %res = call i32 @qt_clamp255(i32 %res0)
  %res8 = trunc i32 %res to i8
  %qo = getelementptr inbounds i8, ptr %out, i32 %i0
  store i8 %res8, ptr %qo, align 1
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @qt_wiener_apply_v(ptr %in, ptr %out, i32 %w, i32 %h, i32 %v1, i32 %v2) {
entry:
  %z1 = icmp eq i32 %v1, 0
  %z2 = icmp eq i32 %v2, 0
  %z12 = and i1 %z1, %z2
  br i1 %z12, label %copy_only, label %run
copy_only:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %sz = mul i64 %w64, %h64
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %in, i64 %sz, i1 false)
  ret void
run:
  %hm1 = sub i32 %h, 1
  %v1_16 = trunc i32 %v1 to i16
  %v2_16 = trunc i32 %v2 to i16
  %s1_0 = insertelement <16 x i16> poison, i16 %v1_16, i32 0
  %vv1  = shufflevector <16 x i16> %s1_0, <16 x i16> poison, <16 x i32> zeroinitializer
  %s2_0 = insertelement <16 x i16> poison, i16 %v2_16, i32 0
  %vv2  = shufflevector <16 x i16> %s2_0, <16 x i16> poison, <16 x i32> zeroinitializer
  %w_vlim = and i32 %w, -16
  %can_v = icmp sgt i32 %w_vlim, 0
  br label %yl
yl:
  %y = phi i32 [ 0, %run ], [ %yn, %ye ]
  %ym2_0 = sub i32 %y, 2
  %ym1_0 = sub i32 %y, 1
  %yp1_0 = add i32 %y, 1
  %yp2_0 = add i32 %y, 2
  %cym2 = call i32 @qt_clamp(i32 %ym2_0, i32 0, i32 %hm1)
  %cym1 = call i32 @qt_clamp(i32 %ym1_0, i32 0, i32 %hm1)
  %cyp1 = call i32 @qt_clamp(i32 %yp1_0, i32 0, i32 %hm1)
  %cyp2 = call i32 @qt_clamp(i32 %yp2_0, i32 0, i32 %hm1)
  %r0  = mul i32 %y, %w
  %rm2 = mul i32 %cym2, %w
  %rm1 = mul i32 %cym1, %w
  %rp1 = mul i32 %cyp1, %w
  %rp2 = mul i32 %cyp2, %w
  br i1 %can_v, label %xl_simd, label %xl_chk
xl_simd:
  %vx = phi i32 [ 0, %yl ], [ %vxn, %xl_simd ]
  %vi0  = add i32 %r0,  %vx
  %vim2 = add i32 %rm2, %vx
  %vim1 = add i32 %rm1, %vx
  %vip1 = add i32 %rp1, %vx
  %vip2 = add i32 %rp2, %vx
  %vq0  = getelementptr inbounds i8, ptr %in, i32 %vi0
  %vqm2 = getelementptr inbounds i8, ptr %in, i32 %vim2
  %vqm1 = getelementptr inbounds i8, ptr %in, i32 %vim1
  %vqp1 = getelementptr inbounds i8, ptr %in, i32 %vip1
  %vqp2 = getelementptr inbounds i8, ptr %in, i32 %vip2
  %vb0  = load <16 x i8>, ptr %vq0,  align 1
  %vbm2 = load <16 x i8>, ptr %vqm2, align 1
  %vbm1 = load <16 x i8>, ptr %vqm1, align 1
  %vbp1 = load <16 x i8>, ptr %vqp1, align 1
  %vbp2 = load <16 x i8>, ptr %vqp2, align 1
  %vp0  = zext <16 x i8> %vb0  to <16 x i16>
  %vpm2 = zext <16 x i8> %vbm2 to <16 x i16>
  %vpm1 = zext <16 x i8> %vbm1 to <16 x i16>
  %vpp1 = zext <16 x i8> %vbp1 to <16 x i16>
  %vpp2 = zext <16 x i8> %vbp2 to <16 x i16>
  %vr8 = call <16 x i8> @qt_wiener5_step_v16(<16 x i16> %vp0, <16 x i16> %vpm1, <16 x i16> %vpp1, <16 x i16> %vpm2, <16 x i16> %vpp2, <16 x i16> %vv1, <16 x i16> %vv2)
  %vqo = getelementptr inbounds i8, ptr %out, i32 %vi0
  store <16 x i8> %vr8, ptr %vqo, align 1
  %vxn = add i32 %vx, 16
  %vxc = icmp slt i32 %vxn, %w_vlim
  br i1 %vxc, label %xl_simd, label %xl_chk
xl_chk:
  %x0 = phi i32 [ 0, %yl ], [ %w_vlim, %xl_simd ]
  %has_tail = icmp slt i32 %x0, %w
  br i1 %has_tail, label %xl, label %ye
xl:
  %x = phi i32 [ %x0, %xl_chk ], [ %xn, %xl ]
  %i0  = add i32 %r0, %x
  %im2 = add i32 %rm2, %x
  %im1 = add i32 %rm1, %x
  %ip1 = add i32 %rp1, %x
  %ip2 = add i32 %rp2, %x
  %q0  = getelementptr inbounds i8, ptr %in, i32 %i0
  %qm2 = getelementptr inbounds i8, ptr %in, i32 %im2
  %qm1 = getelementptr inbounds i8, ptr %in, i32 %im1
  %qp1 = getelementptr inbounds i8, ptr %in, i32 %ip1
  %qp2 = getelementptr inbounds i8, ptr %in, i32 %ip2
  %b0  = load i8, ptr %q0, align 1
  %bm2 = load i8, ptr %qm2, align 1
  %bm1 = load i8, ptr %qm1, align 1
  %bp1 = load i8, ptr %qp1, align 1
  %bp2 = load i8, ptr %qp2, align 1
  %p0  = zext i8 %b0 to i32
  %pm2 = zext i8 %bm2 to i32
  %pm1 = zext i8 %bm1 to i32
  %pp1 = zext i8 %bp1 to i32
  %pp2 = zext i8 %bp2 to i32
  %p0_2 = shl i32 %p0, 1
  %s1 = add i32 %pm1, %pp1
  %d1 = sub i32 %s1, %p0_2
  %s2 = add i32 %pm2, %pp2
  %d2 = sub i32 %s2, %p0_2
  %t1 = mul i32 %v1, %d1
  %t2 = mul i32 %v2, %d2
  %ts = add i32 %t1, %t2
  %tr = add i32 %ts, 64
  %delta0 = ashr i32 %tr, 7
  %d1_neg = sub i32 0, %d1
  %d1_isneg = icmp slt i32 %d1, 0
  %ad1 = select i1 %d1_isneg, i32 %d1_neg, i32 %d1
  %is_mid = icmp sge i32 %ad1, 9999
  %is_hi  = icmp sge i32 %ad1, 9999
  %is_edge = icmp sge i32 %ad1, 9999
  %delta_h = ashr i32 %delta0, 1
  %delta_q = ashr i32 %delta0, 2
  %delta_m = select i1 %is_mid, i32 %delta_h, i32 %delta0
  %delta_2 = select i1 %is_hi, i32 %delta_q, i32 %delta_m
  %delta = select i1 %is_edge, i32 0, i32 %delta_2
  %res0 = add i32 %p0, %delta
  %res = call i32 @qt_clamp255(i32 %res0)
  %res8 = trunc i32 %res to i8
  %qo = getelementptr inbounds i8, ptr %out, i32 %i0
  store i8 %res8, ptr %qo, align 1
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @qt_wiener_solve2x2(
    i64 %a00, i64 %a01, i64 %a11, i64 %b0, i64 %b1,
    ptr %out1, ptr %out2) {
entry:
  %s00_0 = ashr i64 %a00, 8
  %s01 = ashr i64 %a01, 8
  %s11_0 = ashr i64 %a11, 8
  %sb0 = ashr i64 %b0, 8
  %sb1 = ashr i64 %b1, 8
  %s00 = add i64 %s00_0, 4
  %s11 = add i64 %s11_0, 4
  %p00 = mul i64 %s00, %s11
  %p01 = mul i64 %s01, %s01
  %det = sub i64 %p00, %p01
  %bad = icmp sle i64 %det, 0
  br i1 %bad, label %ret_zero, label %solve
ret_zero:
  store i32 0, ptr %out1, align 4
  store i32 0, ptr %out2, align 4
  ret void
solve:
  %m1a = mul i64 %sb0, %s11
  %m1b = mul i64 %sb1, %s01
  %n1_0 = sub i64 %m1a, %m1b
  %n1 = mul i64 %n1_0, 128
  %q1 = sdiv i64 %n1, %det
  %w1_0 = trunc i64 %q1 to i32
  %w1 = call i32 @qt_clamp(i32 %w1_0, i32 -48, i32 48)
  %m2a = mul i64 %s00, %sb1
  %m2b = mul i64 %s01, %sb0
  %n2_0 = sub i64 %m2a, %m2b
  %n2 = mul i64 %n2_0, 128
  %q2 = sdiv i64 %n2, %det
  %w2_0 = trunc i64 %q2 to i32
  %w2 = call i32 @qt_clamp(i32 %w2_0, i32 -48, i32 48)
  store i32 %w1, ptr %out1, align 4
  store i32 %w2, ptr %out2, align 4
  ret void
}

define internal void @qt_wiener_fit_h(
    ptr %src, ptr %in, i32 %w, i32 %h, ptr %out1, ptr %out2) {
entry:
  %wm2 = sub i32 %w, 2
  %hm2 = sub i32 %h, 2
  br label %yl
yl:
  %y = phi i32 [ 2, %entry ], [ %yn, %ye ]
  %a00_y = phi i64 [ 0, %entry ], [ %a00_e, %ye ]
  %a01_y = phi i64 [ 0, %entry ], [ %a01_e, %ye ]
  %a11_y = phi i64 [ 0, %entry ], [ %a11_e, %ye ]
  %b0_y  = phi i64 [ 0, %entry ], [ %b0_e, %ye ]
  %b1_y  = phi i64 [ 0, %entry ], [ %b1_e, %ye ]
  %row = mul i32 %y, %w
  br label %xl
xl:
  %x = phi i32 [ 2, %yl ], [ %xn, %xl ]
  %a00 = phi i64 [ %a00_y, %yl ], [ %a00_n, %xl ]
  %a01 = phi i64 [ %a01_y, %yl ], [ %a01_n, %xl ]
  %a11 = phi i64 [ %a11_y, %yl ], [ %a11_n, %xl ]
  %b0  = phi i64 [ %b0_y, %yl ], [ %b0_n, %xl ]
  %b1  = phi i64 [ %b1_y, %yl ], [ %b1_n, %xl ]
  %i0  = add i32 %row, %x
  %im2 = sub i32 %i0, 2
  %im1 = sub i32 %i0, 1
  %ip1 = add i32 %i0, 1
  %ip2 = add i32 %i0, 2
  %qs  = getelementptr inbounds i8, ptr %src, i32 %i0
  %q0  = getelementptr inbounds i8, ptr %in, i32 %i0
  %qm2 = getelementptr inbounds i8, ptr %in, i32 %im2
  %qm1 = getelementptr inbounds i8, ptr %in, i32 %im1
  %qp1 = getelementptr inbounds i8, ptr %in, i32 %ip1
  %qp2 = getelementptr inbounds i8, ptr %in, i32 %ip2
  %bs  = load i8, ptr %qs, align 1
  %b_0 = load i8, ptr %q0, align 1
  %bm2 = load i8, ptr %qm2, align 1
  %bm1 = load i8, ptr %qm1, align 1
  %bp1 = load i8, ptr %qp1, align 1
  %bp2 = load i8, ptr %qp2, align 1
  %ps  = zext i8 %bs to i32
  %p0  = zext i8 %b_0 to i32
  %pm2 = zext i8 %bm2 to i32
  %pm1 = zext i8 %bm1 to i32
  %pp1 = zext i8 %bp1 to i32
  %pp2 = zext i8 %bp2 to i32
  %p0_2 = shl i32 %p0, 1
  %s1 = add i32 %pm1, %pp1
  %d1_32 = sub i32 %s1, %p0_2
  %d1_neg = sub i32 0, %d1_32
  %d1_isneg = icmp slt i32 %d1_32, 0
  %ad1 = select i1 %d1_isneg, i32 %d1_neg, i32 %d1_32
  %is_mid = icmp sge i32 %ad1, 9999
  %is_hi  = icmp sge i32 %ad1, 9999
  %is_edge = icmp sge i32 %ad1, 9999
  %s2 = add i32 %pm2, %pp2
  %d2_32 = sub i32 %s2, %p0_2
  %e_32 = sub i32 %ps, %p0
  %d1_h = ashr i32 %d1_32, 1
  %d2_h = ashr i32 %d2_32, 1
  %d1_q = ashr i32 %d1_32, 2
  %d2_q = ashr i32 %d2_32, 2
  %d1_s = select i1 %is_mid, i32 %d1_h, i32 %d1_32
  %d2_s = select i1 %is_mid, i32 %d2_h, i32 %d2_32
  %d1_2 = select i1 %is_hi, i32 %d1_q, i32 %d1_s
  %d2_2 = select i1 %is_hi, i32 %d2_q, i32 %d2_s
  %d1_m = select i1 %is_edge, i32 0, i32 %d1_2
  %d2_m = select i1 %is_edge, i32 0, i32 %d2_2
  %d1 = sext i32 %d1_m to i64
  %d2 = sext i32 %d2_m to i64
  %ev = sext i32 %e_32 to i64
  %d11 = mul i64 %d1, %d1
  %d12 = mul i64 %d1, %d2
  %d22 = mul i64 %d2, %d2
  %d1e = mul i64 %d1, %ev
  %d2e = mul i64 %d2, %ev
  %a00_n = add i64 %a00, %d11
  %a01_n = add i64 %a01, %d12
  %a11_n = add i64 %a11, %d22
  %b0_n  = add i64 %b0, %d1e
  %b1_n  = add i64 %b1, %d2e
  %xn = add i32 %x, 2
  %xc = icmp slt i32 %xn, %wm2
  br i1 %xc, label %xl, label %ye
ye:
  %a00_e = phi i64 [ %a00_n, %xl ]
  %a01_e = phi i64 [ %a01_n, %xl ]
  %a11_e = phi i64 [ %a11_n, %xl ]
  %b0_e  = phi i64 [ %b0_n, %xl ]
  %b1_e  = phi i64 [ %b1_n, %xl ]
  %yn = add i32 %y, 2
  %yc = icmp slt i32 %yn, %hm2
  br i1 %yc, label %yl, label %done
done:
  call void @qt_wiener_solve2x2(i64 %a00_e, i64 %a01_e, i64 %a11_e, i64 %b0_e, i64 %b1_e, ptr %out1, ptr %out2)
  ret void
}

define internal void @qt_wiener_fit_v(
    ptr %src, ptr %in, i32 %w, i32 %h, ptr %out1, ptr %out2) {
entry:
  %wm2 = sub i32 %w, 2
  %hm2 = sub i32 %h, 2
  %w2x = shl i32 %w, 1
  br label %yl
yl:
  %y = phi i32 [ 2, %entry ], [ %yn, %ye ]
  %a00_y = phi i64 [ 0, %entry ], [ %a00_e, %ye ]
  %a01_y = phi i64 [ 0, %entry ], [ %a01_e, %ye ]
  %a11_y = phi i64 [ 0, %entry ], [ %a11_e, %ye ]
  %b0_y  = phi i64 [ 0, %entry ], [ %b0_e, %ye ]
  %b1_y  = phi i64 [ 0, %entry ], [ %b1_e, %ye ]
  %row = mul i32 %y, %w
  br label %xl
xl:
  %x = phi i32 [ 2, %yl ], [ %xn, %xl ]
  %a00 = phi i64 [ %a00_y, %yl ], [ %a00_n, %xl ]
  %a01 = phi i64 [ %a01_y, %yl ], [ %a01_n, %xl ]
  %a11 = phi i64 [ %a11_y, %yl ], [ %a11_n, %xl ]
  %b0  = phi i64 [ %b0_y, %yl ], [ %b0_n, %xl ]
  %b1  = phi i64 [ %b1_y, %yl ], [ %b1_n, %xl ]
  %i0  = add i32 %row, %x
  %im2 = sub i32 %i0, %w2x
  %im1 = sub i32 %i0, %w
  %ip1 = add i32 %i0, %w
  %ip2 = add i32 %i0, %w2x
  %qs  = getelementptr inbounds i8, ptr %src, i32 %i0
  %q0  = getelementptr inbounds i8, ptr %in, i32 %i0
  %qm2 = getelementptr inbounds i8, ptr %in, i32 %im2
  %qm1 = getelementptr inbounds i8, ptr %in, i32 %im1
  %qp1 = getelementptr inbounds i8, ptr %in, i32 %ip1
  %qp2 = getelementptr inbounds i8, ptr %in, i32 %ip2
  %bs  = load i8, ptr %qs, align 1
  %b_0 = load i8, ptr %q0, align 1
  %bm2 = load i8, ptr %qm2, align 1
  %bm1 = load i8, ptr %qm1, align 1
  %bp1 = load i8, ptr %qp1, align 1
  %bp2 = load i8, ptr %qp2, align 1
  %ps  = zext i8 %bs to i32
  %p0  = zext i8 %b_0 to i32
  %pm2 = zext i8 %bm2 to i32
  %pm1 = zext i8 %bm1 to i32
  %pp1 = zext i8 %bp1 to i32
  %pp2 = zext i8 %bp2 to i32
  %p0_2 = shl i32 %p0, 1
  %s1 = add i32 %pm1, %pp1
  %d1_32 = sub i32 %s1, %p0_2
  %d1_neg = sub i32 0, %d1_32
  %d1_isneg = icmp slt i32 %d1_32, 0
  %ad1 = select i1 %d1_isneg, i32 %d1_neg, i32 %d1_32
  %is_mid = icmp sge i32 %ad1, 9999
  %is_hi  = icmp sge i32 %ad1, 9999
  %is_edge = icmp sge i32 %ad1, 9999
  %s2 = add i32 %pm2, %pp2
  %d2_32 = sub i32 %s2, %p0_2
  %e_32 = sub i32 %ps, %p0
  %d1_h = ashr i32 %d1_32, 1
  %d2_h = ashr i32 %d2_32, 1
  %d1_q = ashr i32 %d1_32, 2
  %d2_q = ashr i32 %d2_32, 2
  %d1_s = select i1 %is_mid, i32 %d1_h, i32 %d1_32
  %d2_s = select i1 %is_mid, i32 %d2_h, i32 %d2_32
  %d1_2 = select i1 %is_hi, i32 %d1_q, i32 %d1_s
  %d2_2 = select i1 %is_hi, i32 %d2_q, i32 %d2_s
  %d1_m = select i1 %is_edge, i32 0, i32 %d1_2
  %d2_m = select i1 %is_edge, i32 0, i32 %d2_2
  %d1 = sext i32 %d1_m to i64
  %d2 = sext i32 %d2_m to i64
  %ev = sext i32 %e_32 to i64
  %d11 = mul i64 %d1, %d1
  %d12 = mul i64 %d1, %d2
  %d22 = mul i64 %d2, %d2
  %d1e = mul i64 %d1, %ev
  %d2e = mul i64 %d2, %ev
  %a00_n = add i64 %a00, %d11
  %a01_n = add i64 %a01, %d12
  %a11_n = add i64 %a11, %d22
  %b0_n  = add i64 %b0, %d1e
  %b1_n  = add i64 %b1, %d2e
  %xn = add i32 %x, 2
  %xc = icmp slt i32 %xn, %wm2
  br i1 %xc, label %xl, label %ye
ye:
  %a00_e = phi i64 [ %a00_n, %xl ]
  %a01_e = phi i64 [ %a01_n, %xl ]
  %a11_e = phi i64 [ %a11_n, %xl ]
  %b0_e  = phi i64 [ %b0_n, %xl ]
  %b1_e  = phi i64 [ %b1_n, %xl ]
  %yn = add i32 %y, 2
  %yc = icmp slt i32 %yn, %hm2
  br i1 %yc, label %yl, label %done
done:
  call void @qt_wiener_solve2x2(i64 %a00_e, i64 %a01_e, i64 %a11_e, i64 %b0_e, i64 %b1_e, ptr %out1, ptr %out2)
  ret void
}

define internal void @qt_ru_copy_out(ptr %plane, i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh, ptr %dst) {
entry:
  %rw64 = zext i32 %rw to i64
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %yl ]
  %yy = add i32 %ry, %j
  %srow = mul i32 %yy, %w
  %sidx = add i32 %srow, %rx
  %didx = mul i32 %j, %rw
  %ps = getelementptr inbounds i8, ptr %plane, i32 %sidx
  %pd = getelementptr inbounds i8, ptr %dst, i32 %didx
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %rw64, i1 false)
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %rh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @qt_ru_copy_in(ptr %src, ptr %plane, i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh) {
entry:
  %rw64 = zext i32 %rw to i64
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %yl ]
  %yy = add i32 %ry, %j
  %drow = mul i32 %yy, %w
  %didx = add i32 %drow, %rx
  %sidx = mul i32 %j, %rw
  %ps = getelementptr inbounds i8, ptr %src, i32 %sidx
  %pd = getelementptr inbounds i8, ptr %plane, i32 %didx
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %rw64, i1 false)
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %rh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

%QtWienerEncUnit = type { ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32 }

define internal ptr @qt_wiener_enc_unit_worker(ptr %arg) {
entry:
  %p_src = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 0
  %p_ref = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 1
  %p_w   = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 2
  %p_rx  = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 3
  %p_ry  = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 4
  %p_rw  = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 5
  %p_rh  = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 6
  %p_w1  = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 7
  %p_w2  = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 8
  %p_v1  = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 9
  %p_v2  = getelementptr inbounds %QtWienerEncUnit, ptr %arg, i32 0, i32 10
  %src    = load ptr, ptr %p_src, align 8
  %ref_io = load ptr, ptr %p_ref, align 8
  %w  = load i32, ptr %p_w,  align 4
  %rx = load i32, ptr %p_rx, align 4
  %ry = load i32, ptr %p_ry, align 4
  %rw = load i32, ptr %p_rw, align 4
  %rh = load i32, ptr %p_rh, align 4
  %s_ru = alloca [65536 x i8], align 16
  %r_ru = alloca [65536 x i8], align 16
  %t_ru = alloca [65536 x i8], align 16
  call void @qt_ru_copy_out(ptr %src,    i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh, ptr %s_ru)
  call void @qt_ru_copy_out(ptr %ref_io, i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh, ptr %r_ru)
  call void @qt_wiener_fit_h(ptr %s_ru, ptr %r_ru, i32 %rw, i32 %rh, ptr %p_w1, ptr %p_w2)
  %w1 = load i32, ptr %p_w1, align 4
  %w2 = load i32, ptr %p_w2, align 4
  call void @qt_wiener_apply_h(ptr %r_ru, ptr %t_ru, i32 %rw, i32 %rh, i32 %w1, i32 %w2)
  call void @qt_wiener_fit_v(ptr %s_ru, ptr %t_ru, i32 %rw, i32 %rh, ptr %p_v1, ptr %p_v2)
  %v1 = load i32, ptr %p_v1, align 4
  %v2 = load i32, ptr %p_v2, align 4
  %aw1 = call i32 @qt_abs(i32 %w1)
  %aw2 = call i32 @qt_abs(i32 %w2)
  %av1 = call i32 @qt_abs(i32 %v1)
  %av2 = call i32 @qt_abs(i32 %v2)
  %as0 = add i32 %aw1, %aw2
  %as1 = add i32 %av1, %av2
  %asum = add i32 %as0, %as1
  %lr_on = icmp sge i32 %asum, 1
  br i1 %lr_on, label %apply_v, label %done
apply_v:
  call void @qt_wiener_apply_v(ptr %t_ru, ptr %r_ru, i32 %rw, i32 %rh, i32 %v1, i32 %v2)
  call void @qt_ru_copy_in(ptr %r_ru, ptr %ref_io, i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh)
  br label %done
done:
  ret ptr null
}

define internal void @qt_wiener_enc_plane(
    ptr %enc, ptr %bank, ptr %src, ptr %ref_io, i32 %w, i32 %h) {
entry:
  %ok_w = icmp sge i32 %w, 16
  %ok_h = icmp sge i32 %h, 16
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %run, label %ret_now
ret_now:
  ret void
run:
  %units = alloca [256 x %QtWienerEncUnit], align 8
  br label %ru_y
ru_y:
  %ry = phi i32 [ 0, %run ], [ %ryn, %ru_ye ]
  %nu_y = phi i32 [ 0, %run ], [ %nu_x, %ru_ye ]
  %rem_h = sub i32 %h, %ry
  %rh = call i32 @qt_min(i32 256, i32 %rem_h)
  br label %ru_x
ru_x:
  %rx = phi i32 [ 0, %ru_y ], [ %rxn, %ru_xe ]
  %nu = phi i32 [ %nu_y, %ru_y ], [ %nu_x, %ru_xe ]
  %rem_w = sub i32 %w, %rx
  %rw = call i32 @qt_min(i32 256, i32 %rem_w)
  %ru_ok_w = icmp sge i32 %rw, 16
  %ru_ok_h = icmp sge i32 %rh, 16
  %ru_ok_sz = and i1 %ru_ok_w, %ru_ok_h
  %ru_ok_cap = icmp slt i32 %nu, 256
  %ru_ok = and i1 %ru_ok_sz, %ru_ok_cap
  br i1 %ru_ok, label %ru_add, label %ru_xe
ru_add:
  %nu64 = zext i32 %nu to i64
  %up = getelementptr inbounds [256 x %QtWienerEncUnit], ptr %units, i64 0, i64 %nu64
  %u0 = getelementptr inbounds %QtWienerEncUnit, ptr %up, i32 0, i32 0
  %u1 = getelementptr inbounds %QtWienerEncUnit, ptr %up, i32 0, i32 1
  %u2 = getelementptr inbounds %QtWienerEncUnit, ptr %up, i32 0, i32 2
  %u3 = getelementptr inbounds %QtWienerEncUnit, ptr %up, i32 0, i32 3
  %u4 = getelementptr inbounds %QtWienerEncUnit, ptr %up, i32 0, i32 4
  %u5 = getelementptr inbounds %QtWienerEncUnit, ptr %up, i32 0, i32 5
  %u6 = getelementptr inbounds %QtWienerEncUnit, ptr %up, i32 0, i32 6
  store ptr %src,    ptr %u0, align 8
  store ptr %ref_io, ptr %u1, align 8
  store i32 %w,      ptr %u2, align 4
  store i32 %rx,     ptr %u3, align 4
  store i32 %ry,     ptr %u4, align 4
  store i32 %rw,     ptr %u5, align 4
  store i32 %rh,     ptr %u6, align 4
  %nu_inc = add i32 %nu, 1
  br label %ru_xe
ru_xe:
  %nu_x = phi i32 [ %nu, %ru_x ], [ %nu_inc, %ru_add ]
  %rxn = add i32 %rx, 256
  %rxc = icmp slt i32 %rxn, %w
  br i1 %rxc, label %ru_x, label %ru_ye
ru_ye:
  %ryn = add i32 %ry, 256
  %ryc = icmp slt i32 %ryn, %h
  br i1 %ryc, label %ru_y, label %ru_dispatch
ru_dispatch:
  %has_u = icmp sgt i32 %nu_x, 0
  br i1 %has_u, label %do_mt, label %ru_done
do_mt:
  %ustride = ptrtoint ptr getelementptr (%QtWienerEncUnit, ptr null, i32 1) to i64
  call void @av2_qt_pool_dispatch(ptr @qt_wiener_enc_unit_worker, ptr %units, i64 %ustride, i32 %nu_x)
  br label %emit_l
emit_l:
  %ei = phi i32 [ 0, %do_mt ], [ %ein, %emit_next ]
  %pr_w1 = phi i32 [ 0, %do_mt ], [ %nw1, %emit_next ]
  %pr_w2 = phi i32 [ 0, %do_mt ], [ %nw2, %emit_next ]
  %pr_v1 = phi i32 [ 0, %do_mt ], [ %nv1, %emit_next ]
  %pr_v2 = phi i32 [ 0, %do_mt ], [ %nv2, %emit_next ]
  %ei64 = zext i32 %ei to i64
  %ep = getelementptr inbounds [256 x %QtWienerEncUnit], ptr %units, i64 0, i64 %ei64
  %ep7  = getelementptr inbounds %QtWienerEncUnit, ptr %ep, i32 0, i32 7
  %ep8  = getelementptr inbounds %QtWienerEncUnit, ptr %ep, i32 0, i32 8
  %ep9  = getelementptr inbounds %QtWienerEncUnit, ptr %ep, i32 0, i32 9
  %ep10 = getelementptr inbounds %QtWienerEncUnit, ptr %ep, i32 0, i32 10
  %w1 = load i32, ptr %ep7,  align 4
  %w2 = load i32, ptr %ep8,  align 4
  %v1 = load i32, ptr %ep9,  align 4
  %v2 = load i32, ptr %ep10, align 4
  %aw1 = call i32 @qt_abs(i32 %w1)
  %aw2 = call i32 @qt_abs(i32 %w2)
  %av1 = call i32 @qt_abs(i32 %v1)
  %av2 = call i32 @qt_abs(i32 %v2)
  %as0 = add i32 %aw1, %aw2
  %as1 = add i32 %av1, %av2
  %asum = add i32 %as0, %as1
  %lr_on = icmp sge i32 %asum, 1
  %lr_b = zext i1 %lr_on to i32
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %lr_b)
  br i1 %lr_on, label %emit_taps, label %emit_next
emit_taps:
  %dw1 = sub i32 %w1, %pr_w1
  %dw2 = sub i32 %w2, %pr_w2
  %dv1 = sub i32 %v1, %pr_v1
  %dv2 = sub i32 %v2, %pr_v2
  call void @qt_enc_sint(ptr %enc, ptr %bank, i32 %dw1)
  call void @qt_enc_sint(ptr %enc, ptr %bank, i32 %dw2)
  call void @qt_enc_sint(ptr %enc, ptr %bank, i32 %dv1)
  call void @qt_enc_sint(ptr %enc, ptr %bank, i32 %dv2)
  br label %emit_next
emit_next:
  %nw1 = phi i32 [ %pr_w1, %emit_l ], [ %w1, %emit_taps ]
  %nw2 = phi i32 [ %pr_w2, %emit_l ], [ %w2, %emit_taps ]
  %nv1 = phi i32 [ %pr_v1, %emit_l ], [ %v1, %emit_taps ]
  %nv2 = phi i32 [ %pr_v2, %emit_l ], [ %v2, %emit_taps ]
  %ein = add i32 %ei, 1
  %ec = icmp slt i32 %ein, %nu_x
  br i1 %ec, label %emit_l, label %ru_done
ru_done:
  ret void
}

%QtWienerUnit = type { ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32 }

define internal ptr @qt_wiener_dec_unit_worker(ptr %arg) {
entry:
  %p_ref = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 0
  %p_w   = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 1
  %p_rx  = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 2
  %p_ry  = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 3
  %p_rw  = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 4
  %p_rh  = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 5
  %p_w1  = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 6
  %p_w2  = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 7
  %p_v1  = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 8
  %p_v2  = getelementptr inbounds %QtWienerUnit, ptr %arg, i32 0, i32 9
  %ref_io = load ptr, ptr %p_ref, align 8
  %w  = load i32, ptr %p_w,  align 4
  %rx = load i32, ptr %p_rx, align 4
  %ry = load i32, ptr %p_ry, align 4
  %rw = load i32, ptr %p_rw, align 4
  %rh = load i32, ptr %p_rh, align 4
  %w1 = load i32, ptr %p_w1, align 4
  %w2 = load i32, ptr %p_w2, align 4
  %v1 = load i32, ptr %p_v1, align 4
  %v2 = load i32, ptr %p_v2, align 4
  %r_ru = alloca [65536 x i8], align 16
  %t_ru = alloca [65536 x i8], align 16
  call void @qt_ru_copy_out(ptr %ref_io, i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh, ptr %r_ru)
  call void @qt_wiener_apply_h(ptr %r_ru, ptr %t_ru, i32 %rw, i32 %rh, i32 %w1, i32 %w2)
  call void @qt_wiener_apply_v(ptr %t_ru, ptr %r_ru, i32 %rw, i32 %rh, i32 %v1, i32 %v2)
  call void @qt_ru_copy_in(ptr %r_ru, ptr %ref_io, i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh)
  ret ptr null
}

define internal void @qt_wiener_dec_plane(
    ptr %dec, ptr %bank, ptr %ref_io, i32 %w, i32 %h) {
entry:
  %ok_w = icmp sge i32 %w, 16
  %ok_h = icmp sge i32 %h, 16
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %run, label %ret_now
ret_now:
  ret void
run:
  %pr_w1 = alloca i32, align 4
  %pr_w2 = alloca i32, align 4
  %pr_v1 = alloca i32, align 4
  %pr_v2 = alloca i32, align 4
  store i32 0, ptr %pr_w1, align 4
  store i32 0, ptr %pr_w2, align 4
  store i32 0, ptr %pr_v1, align 4
  store i32 0, ptr %pr_v2, align 4
  %units = alloca [256 x %QtWienerUnit], align 8
  %nu_p = alloca i32, align 4
  store i32 0, ptr %nu_p, align 4
  br label %ru_y
ru_y:
  %ry = phi i32 [ 0, %run ], [ %ryn, %ru_ye ]
  %rem_h = sub i32 %h, %ry
  %rh = call i32 @qt_min(i32 256, i32 %rem_h)
  br label %ru_x
ru_x:
  %rx = phi i32 [ 0, %ru_y ], [ %rxn, %ru_xe ]
  %rem_w = sub i32 %w, %rx
  %rw = call i32 @qt_min(i32 256, i32 %rem_w)
  %ru_ok_w = icmp sge i32 %rw, 16
  %ru_ok_h = icmp sge i32 %rh, 16
  %ru_ok = and i1 %ru_ok_w, %ru_ok_h
  br i1 %ru_ok, label %ru_do, label %ru_xe
ru_do:
  %lr_b = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  %lr_on = icmp ne i32 %lr_b, 0
  br i1 %lr_on, label %ru_apply, label %ru_xe
ru_apply:
  %dw1 = call i32 @qt_dec_sint(ptr %dec, ptr %bank)
  %dw2 = call i32 @qt_dec_sint(ptr %dec, ptr %bank)
  %dv1 = call i32 @qt_dec_sint(ptr %dec, ptr %bank)
  %dv2 = call i32 @qt_dec_sint(ptr %dec, ptr %bank)
  %ow1 = load i32, ptr %pr_w1, align 4
  %ow2 = load i32, ptr %pr_w2, align 4
  %ov1 = load i32, ptr %pr_v1, align 4
  %ov2 = load i32, ptr %pr_v2, align 4
  %w1 = add i32 %ow1, %dw1
  %w2 = add i32 %ow2, %dw2
  %v1 = add i32 %ov1, %dv1
  %v2 = add i32 %ov2, %dv2
  store i32 %w1, ptr %pr_w1, align 4
  store i32 %w2, ptr %pr_w2, align 4
  store i32 %v1, ptr %pr_v1, align 4
  store i32 %v2, ptr %pr_v2, align 4
  %nu = load i32, ptr %nu_p, align 4
  %nu_ok = icmp slt i32 %nu, 256
  br i1 %nu_ok, label %ru_push, label %ru_fallback
ru_push:
  %nu64 = zext i32 %nu to i64
  %u = getelementptr inbounds [256 x %QtWienerUnit], ptr %units, i64 0, i64 %nu64
  %u0 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 0
  %u1 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 1
  %u2 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 2
  %u3 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 3
  %u4 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 4
  %u5 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 5
  %u6 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 6
  %u7 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 7
  %u8 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 8
  %u9 = getelementptr inbounds %QtWienerUnit, ptr %u, i32 0, i32 9
  store ptr %ref_io, ptr %u0, align 8
  store i32 %w,  ptr %u1, align 4
  store i32 %rx, ptr %u2, align 4
  store i32 %ry, ptr %u3, align 4
  store i32 %rw, ptr %u4, align 4
  store i32 %rh, ptr %u5, align 4
  store i32 %w1, ptr %u6, align 4
  store i32 %w2, ptr %u7, align 4
  store i32 %v1, ptr %u8, align 4
  store i32 %v2, ptr %u9, align 4
  %nu_n = add i32 %nu, 1
  store i32 %nu_n, ptr %nu_p, align 4
  br label %ru_xe
ru_fallback:
  %fb_r = alloca [65536 x i8], align 16
  %fb_t = alloca [65536 x i8], align 16
  call void @qt_ru_copy_out(ptr %ref_io, i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh, ptr %fb_r)
  call void @qt_wiener_apply_h(ptr %fb_r, ptr %fb_t, i32 %rw, i32 %rh, i32 %w1, i32 %w2)
  call void @qt_wiener_apply_v(ptr %fb_t, ptr %fb_r, i32 %rw, i32 %rh, i32 %v1, i32 %v2)
  call void @qt_ru_copy_in(ptr %fb_r, ptr %ref_io, i32 %w, i32 %rx, i32 %ry, i32 %rw, i32 %rh)
  br label %ru_xe
ru_xe:
  %rxn = add i32 %rx, 256
  %rxc = icmp slt i32 %rxn, %w
  br i1 %rxc, label %ru_x, label %ru_ye
ru_ye:
  %ryn = add i32 %ry, 256
  %ryc = icmp slt i32 %ryn, %h
  br i1 %ryc, label %ru_y, label %ru_done
ru_done:
  %nu_tot = load i32, ptr %nu_p, align 4
  %has_u = icmp sgt i32 %nu_tot, 0
  br i1 %has_u, label %ru_disp, label %ru_ret
ru_disp:
  %ustr = ptrtoint ptr getelementptr (%QtWienerUnit, ptr null, i32 1) to i64
  call void @av2_qt_pool_dispatch(ptr @qt_wiener_dec_unit_worker, ptr %units, i64 %ustr, i32 %nu_tot)
  br label %ru_ret
ru_ret:
  ret void
}
; AV2 TPL Temporal-Persistence Per-Superblock Delta-Q (Section 5.9.17 / 6.8.15)
; Computes 2x2 subsampled spatial variance and (for inter) co-located temporal SAD
define internal i32 @qt_sb_tpl_dq_idx(
    ptr %src, ptr %prev, ptr %gold, i32 %w, i32 %h, i32 %y0_off,
    i32 %x, i32 %y, i32 %sz, i32 %is_p) {
entry:
  %rw0 = sub i32 %w, %x
  %rh0 = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rw0)
  %bh = call i32 @qt_min(i32 %sz, i32 %rh0)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %yl_p, label %ret2
ret2:
  ret i32 2
yl_p:
  %is_inter0 = icmp ne i32 %is_p, 0
  %ref_tpl = select i1 %is_inter0, ptr %prev, ptr %gold
  %do_sad = icmp ne ptr %ref_tpl, null
  br label %yl
yl:
  %j = phi i32 [ 0, %yl_p ], [ %jn, %ye ]
  %sum_y = phi i64 [ 0, %yl_p ], [ %sum_x, %ye ]
  %sq_y  = phi i64 [ 0, %yl_p ], [ %sq_x, %ye ]
  %sad_y = phi i64 [ 0, %yl_p ], [ %sad_x, %ye ]
  %cnt_y = phi i64 [ 0, %yl_p ], [ %cnt_x, %ye ]
  %yy = add i32 %y, %j
  %pyy = add i32 %yy, %y0_off
  %row = mul i32 %yy, %w
  %prow = mul i32 %pyy, %w
  %base = add i32 %row, %x
  %pbase = add i32 %prow, %x
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl_e ]
  %sum_c = phi i64 [ %sum_y, %yl ], [ %sum_x, %xl_e ]
  %sq_c  = phi i64 [ %sq_y, %yl ], [ %sq_x, %xl_e ]
  %sad_c = phi i64 [ %sad_y, %yl ], [ %sad_x, %xl_e ]
  %cnt_c = phi i64 [ %cnt_y, %yl ], [ %cnt_x, %xl_e ]
  %idx = add i32 %base, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %idx
  %bs = load i8, ptr %ps, align 1
  %vs32 = zext i8 %bs to i32
  %vs = zext i32 %vs32 to i64
  %v2 = mul i64 %vs, %vs
  %sum_x = add i64 %sum_c, %vs
  %sq_x  = add i64 %sq_c, %v2
  %cnt_x = add i64 %cnt_c, 1
  br i1 %do_sad, label %xl_sad, label %xl_nosad
xl_sad:
  %pidx = add i32 %pbase, %i
  %pp = getelementptr inbounds i8, ptr %ref_tpl, i32 %pidx
  %bp = load i8, ptr %pp, align 1
  %vp32 = zext i8 %bp to i32
  %df = sub i32 %vs32, %vp32
  %adf = call i32 @qt_abs(i32 %df)
  %adf64 = zext i32 %adf to i64
  %sad_1 = add i64 %sad_c, %adf64
  br label %xl_e
xl_nosad:
  br label %xl_e
xl_e:
  %sad_x = phi i64 [ %sad_1, %xl_sad ], [ %sad_c, %xl_nosad ]
  %in = add i32 %i, 2
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add i32 %j, 2
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %decide
decide:
  %s2 = mul i64 %sum_x, %sum_x
  %ms = sdiv i64 %s2, %cnt_x
  %num = sub i64 %sq_x, %ms
  %v64 = sdiv i64 %num, %cnt_x
  %var = trunc i64 %v64 to i32
  %tsad64 = sdiv i64 %sad_x, %cnt_x
  %tsad = trunc i64 %tsad64 to i32
  br i1 %is_inter0, label %dec_p, label %dec_i
dec_i:
  ; On I0 keyframe with 1-frame lookahead (do_sad=true): boost ALL static textured SBs (tsad<=5 & var>=32 -> idx 0),
  ; static smooth SBs (tsad<=5 -> idx 1), and mildly coarsen moving SBs (tsad>5 -> idx 3) to fund 37 dB static anchors!
  br i1 %do_sad, label %dec_i_la, label %dec_i_nola
dec_i_la:
  %il_stat = icmp sle i32 %tsad, 10
  %il_tex  = icmp sge i32 %var, 32
  %il_stex = and i1 %il_stat, %il_tex
  %il_r1   = select i1 %il_stat, i32 1, i32 2
  %il_r0   = select i1 %il_stex, i32 0, i32 %il_r1
  ret i32 %il_r0
dec_i_nola:
  %i_edge = icmp sge i32 %var, 2000
  %i_sky  = icmp slt i32 %var, 48
  %i_r1   = select i1 %i_sky, i32 1, i32 2
  %i_r0   = select i1 %i_edge, i32 0, i32 %i_r1
  ret i32 %i_r0
dec_p:
  ; On P2/B1 inter frames: TPL-Protected Variance AQ:
  ;   static textured (tsad<=10 & var>=48) -> idx 0 (0.625x = 10/16)
  ;   static smooth (tsad<=10 & var<48)    -> idx 2 (1.00x = 16/16, Sky: P2 sk_0=1 updates DC cleanly)
  ;   moving low-var (tsad>10 & var<750)   -> idx 1 (0.875x = 14/16, boosts BotW SSIM)
  ;   moving high-var (tsad>10 & var>=1250)-> idx 3 (1.125x = 18/16, saves bits on chaotic sparkle)
  ;   moving mid-var                       -> idx 2 (1.00x = 16/16)
  %p_stat = icmp sle i32 %tsad, 11
  %p_tex  = icmp sge i32 %var, 48
  %p_stex = and i1 %p_stat, %p_tex
  %p_lowv = icmp slt i32 %var, 750
  %p_hiv  = icmp sge i32 %var, 1350
  %p_mv1  = select i1 %p_hiv, i32 2, i32 2
  %p_mv0  = select i1 %p_lowv, i32 1, i32 %p_mv1
  %p_st0  = select i1 %p_stex, i32 0, i32 2
  %p_r0   = select i1 %p_stat, i32 %p_st0, i32 %p_mv0
  ret i32 %p_r0
}

define internal i32 @qt_dq_scale_qstep(i32 %qstep, i32 %dq_idx, i32 %is_inter) alwaysinline {
entry:
  ; I0 (is_inter==0):    [4, 10, 16, 16] / 16 = [0.25x, 0.625x, 1.00x, 1.00x]
  ; P2/B1 (is_inter!=0): [10, 14, 16, 17] / 16 = [0.625x, 0.875x, 1.00x, 1.0625x]
  %isp = icmp ne i32 %is_inter, 0
  %w0 = select i1 %isp, i32 10, i32 4
  %w1 = select i1 %isp, i32 14, i32 10
  %w3 = select i1 %isp, i32 16, i32 16
  %is0 = icmp eq i32 %dq_idx, 0
  %is1 = icmp eq i32 %dq_idx, 1
  %is3 = icmp eq i32 %dq_idx, 3
  %m0 = select i1 %is0, i32 %w0, i32 16
  %m1 = select i1 %is1, i32 %w1, i32 %m0
  %m  = select i1 %is3, i32 %w3, i32 %m1
  %p  = mul i32 %qstep, %m
  %q0 = lshr i32 %p, 4
  %lt4 = icmp slt i32 %q0, 4
  %qf = select i1 %lt4, i32 4, i32 %q0
  ret i32 %qf
}

define internal void @qt_enc_plane(
    ptr %enc, ptr %bank, ptr %txb_cdf,
    ptr %src, ptr %ref_io, ptr %prev_ext, ptr %gold, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %root_sz,
    i32 %is_inter, i32 %qstep, i32 %split_th, i32 %skip_th, i32 %dt,
    ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma) {
entry:
  %is128 = icmp eq i32 %root_sz, 128
  %d0 = select i1 %is128, i32 1, i32 0
  %is_p = icmp ne i32 %is_inter, 0
  ; Set per-tile thread-private RDOQ lambda multiplier in %bank field 38
  %pl_lbr = icmp sgt i32 %skip_th, 15
  %pl_ch  = icmp ne i32 %is_chroma, 0
  %pl_b1  = icmp slt i32 %dt, 0
  %pl_rm_p = select i1 %pl_b1, i32 44, i32 28
  %pl_rm_l = select i1 %is_p, i32 %pl_rm_p, i32 24
  %pl_rm_c = select i1 %pl_b1, i32 56, i32 32
  %pl_rm_h = select i1 %pl_ch, i32 %pl_rm_c, i32 %pl_rm_l
  %pl_rm   = select i1 %pl_lbr, i32 %pl_rm_h, i32 22
  %p_pl_rm = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 38
  store i32 %pl_rm, ptr %p_pl_rm, align 4
  %has_ext = icmp ne ptr %prev_ext, null
  br i1 %is_p, label %alloc_mv, label %yl_init

alloc_mv:
  %w_r8 = add i32 %w, 7
  %ncols = lshr i32 %w_r8, 3
  %ncols64 = zext i32 %ncols to i64
  %tmv_bytes = shl i64 %ncols64, 3
  %top_mv_buf = call ptr @malloc(i64 %tmv_bytes)
  call void @llvm.memset.p0.i64(ptr %top_mv_buf, i8 0, i64 %tmv_bytes, i1 false)
  br i1 %has_ext, label %yl_init, label %alloc_prev

alloc_prev:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %psz = mul i64 %w64, %h64
  %prev_buf = call ptr @malloc(i64 %psz)
  call void @llvm.memcpy.p0.p0.i64(ptr %prev_buf, ptr %ref_io, i64 %psz, i1 false)
  br label %yl_init

yl_init:
  %prev = phi ptr [ null, %entry ], [ %prev_ext, %alloc_mv ], [ %prev_buf, %alloc_prev ]
  %top_mv = phi ptr [ null, %entry ], [ %top_mv_buf, %alloc_mv ], [ %top_mv_buf, %alloc_prev ]
  %own_prev = phi i1 [ false, %entry ], [ false, %alloc_mv ], [ true, %alloc_prev ]
  %last_mv = alloca [2 x i32], align 4
  %lm0 = getelementptr inbounds [2 x i32], ptr %last_mv, i32 0, i32 0
  %lm1 = getelementptr inbounds [2 x i32], ptr %last_mv, i32 0, i32 1
  store i32 0, ptr %lm0, align 4
  store i32 0, ptr %lm1, align 4
  br label %yl
yl:
  %y = phi i32 [ 0, %yl_init ], [ %yn, %ye ]
  br label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xe ]
  %dq_is_l = icmp eq i32 %is_chroma, 0
  %dq_is64 = icmp eq i32 %root_sz, 64
  %dq_qok  = icmp sge i32 %qstep, 32
  %dq_e0   = and i1 %dq_is_l, %dq_is64
  %dq_en   = and i1 %dq_e0, %dq_qok
  br i1 %dq_en, label %do_dq, label %got_q
do_dq:
  %di0 = call i32 @qt_sb_tpl_dq_idx(ptr %src, ptr %prev, ptr %gold, i32 %w, i32 %h, i32 %y0_off, i32 %x, i32 %y, i32 %root_sz, i32 %is_inter)
  ; In low-bitrate mode (skip_th > 15), cap I0 keyframe AQ at dq_idx >= 1 (0.625x instead of 0.25x)
  %dq_is_i = icmp eq i32 %is_inter, 0
  %dq_lbr  = icmp sgt i32 %skip_th, 15
  %dq_di0  = icmp eq i32 %di0, 0
  %dq_cap0 = and i1 %dq_is_i, %dq_lbr
  %dq_cap  = and i1 %dq_cap0, %dq_di0
  %di = select i1 %dq_cap, i32 1, i32 %di0
  %p_dqc = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 33, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %di, ptr %p_dqc, i32 3)
  %sb_qs0 = call i32 @qt_dq_scale_qstep(i32 %qstep, i32 %di, i32 %is_inter)
  br label %got_q
got_q:
  %sb_qstep = phi i32 [ %qstep, %xl ], [ %sb_qs0, %do_dq ]
  br i1 %is_p, label %do_p, label %do_i
do_i:
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %x, i32 %y, i32 %root_sz, i32 %d0, i32 %sb_qstep, i32 %split_th)
  br label %xe
do_p:
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %root_sz, i32 %d0, i32 %sb_qstep, i32 %split_th, i32 %skip_th, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  br label %xe
xe:
  %xn = add i32 %x, %root_sz
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add i32 %y, %root_sz
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %yl, label %post

post:
  br i1 %is_p, label %free_mv, label %do_dbf
free_mv:
  call void @free(ptr %top_mv)
  br i1 %own_prev, label %free_prev, label %do_dbf
free_prev:
  call void @free(ptr %prev)
  br label %do_dbf
do_dbf:
  %e_dbf_lbr = zext i1 %pl_lbr to i32
  call void @qt_deblock_plane(ptr %ref_io, i32 %w, i32 %h, i32 %qstep, i32 %e_dbf_lbr)
  %e_is_luma = icmp eq i32 %root_sz, 64
  %e_is_full = icmp eq i32 %h, %rh
  %e_do_cdef = and i1 %e_is_luma, %e_is_full
  br i1 %e_do_cdef, label %e_cdef_go, label %e_done
e_cdef_go:
  call void @qt_cdef_plane(ptr %ref_io, i32 %w, i32 %h, i32 %qstep)
  call void @qt_wiener_enc_plane(ptr %enc, ptr %bank, ptr %src, ptr %ref_io, i32 %w, i32 %h)
  br label %e_done
e_done:
  ret void
}

define internal void @qt_dec_plane(
    ptr %dec, ptr %bank, ptr %txb_cdf,
    ptr %ref_io, ptr %prev_ext, ptr %gold, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %root_sz,
    i32 %is_inter, i32 %qstep, i32 %dt,
    ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma) {
entry:
  %is128 = icmp eq i32 %root_sz, 128
  %d0 = select i1 %is128, i32 1, i32 0
  %is_p = icmp ne i32 %is_inter, 0
  %has_ext = icmp ne ptr %prev_ext, null
  br i1 %is_p, label %alloc_mv, label %yl_init

alloc_mv:
  %w_r8 = add i32 %w, 7
  %ncols = lshr i32 %w_r8, 3
  %ncols64 = zext i32 %ncols to i64
  %tmv_bytes = shl i64 %ncols64, 3
  %top_mv_buf = call ptr @malloc(i64 %tmv_bytes)
  call void @llvm.memset.p0.i64(ptr %top_mv_buf, i8 0, i64 %tmv_bytes, i1 false)
  br i1 %has_ext, label %yl_init, label %alloc_prev

alloc_prev:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %psz = mul i64 %w64, %h64
  %prev_buf = call ptr @malloc(i64 %psz)
  call void @llvm.memcpy.p0.p0.i64(ptr %prev_buf, ptr %ref_io, i64 %psz, i1 false)
  br label %yl_init

yl_init:
  %prev = phi ptr [ null, %entry ], [ %prev_ext, %alloc_mv ], [ %prev_buf, %alloc_prev ]
  %top_mv = phi ptr [ null, %entry ], [ %top_mv_buf, %alloc_mv ], [ %top_mv_buf, %alloc_prev ]
  %own_prev = phi i1 [ false, %entry ], [ false, %alloc_mv ], [ true, %alloc_prev ]
  %last_mv = alloca [2 x i32], align 4
  %lm0 = getelementptr inbounds [2 x i32], ptr %last_mv, i32 0, i32 0
  %lm1 = getelementptr inbounds [2 x i32], ptr %last_mv, i32 0, i32 1
  store i32 0, ptr %lm0, align 4
  store i32 0, ptr %lm1, align 4
  br label %yl
yl:
  %y = phi i32 [ 0, %yl_init ], [ %yn, %ye ]
  br label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xe ]
  %ddq_is_l = icmp eq i32 %is_chroma, 0
  %ddq_is64 = icmp eq i32 %root_sz, 64
  %ddq_qok  = icmp sge i32 %qstep, 32
  %ddq_e0   = and i1 %ddq_is_l, %ddq_is64
  %ddq_en   = and i1 %ddq_e0, %ddq_qok
  br i1 %ddq_en, label %dec_dq, label %dgot_q
dec_dq:
  %dp_dqc = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 33, i32 0
  %ddi = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %dp_dqc, i32 3)
  %dsb_qs0 = call i32 @qt_dq_scale_qstep(i32 %qstep, i32 %ddi, i32 %is_inter)
  br label %dgot_q
dgot_q:
  %dsb_qstep = phi i32 [ %qstep, %xl ], [ %dsb_qs0, %dec_dq ]
  br i1 %is_p, label %do_p, label %do_i
do_i:
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %h, i32 %x, i32 %y, i32 %root_sz, i32 %d0, i32 %dsb_qstep)
  br label %xe
do_p:
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %prev, ptr %gold, ptr %ref_io, ptr %last_mv, ptr %top_mv, i32 %w, i32 %h, i32 %rh, i32 %y0_off, i32 %x, i32 %y, i32 %root_sz, i32 %d0, i32 %dsb_qstep, i32 %dt, ptr %mv_grid, i32 %gw, i32 %gh, i32 %is_chroma)
  br label %xe
xe:
  %xn = add i32 %x, %root_sz
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add i32 %y, %root_sz
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %yl, label %post

post:
  br i1 %is_p, label %free_mv, label %do_dbf
free_mv:
  call void @free(ptr %top_mv)
  br i1 %own_prev, label %free_prev, label %do_dbf
free_prev:
  call void @free(ptr %prev)
  br label %do_dbf
do_dbf:
  %p_d_lbr = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 38
  %d_dbf_lbr = load i32, ptr %p_d_lbr, align 4
  call void @qt_deblock_plane(ptr %ref_io, i32 %w, i32 %h, i32 %qstep, i32 %d_dbf_lbr)
  %d_is_luma = icmp eq i32 %root_sz, 64
  %d_is_full = icmp eq i32 %h, %rh
  %d_do_cdef = and i1 %d_is_luma, %d_is_full
  br i1 %d_do_cdef, label %d_cdef_go, label %d_done
d_cdef_go:
  call void @qt_cdef_plane(ptr %ref_io, i32 %w, i32 %h, i32 %qstep)
  call void @qt_wiener_dec_plane(ptr %dec, ptr %bank, ptr %ref_io, i32 %w, i32 %h)
  br label %d_done
d_done:
  ret void
}

; ============================================================================
; Public API: Encode & Decode 3-plane YUV 4:2:0 Quadtree Frame / Tile (tight u8)
;   *_tile_ref accepts full-frame prev/gold references (py/pu/pv, gy/gu/gv) plus
;   full_h and tile y0 so vertical MVs cross horizontal tile boundaries freely.
; ============================================================================
define internal void @qt_cdf_load_persist(ptr %cache, ptr %valid, ptr %bank, i32 %is_inter, i32 %dt, i32 %y0) {
entry:
  %t0 = lshr i32 %y0, 6
  %t  = and i32 %t0, 31
  %is_p = icmp ne i32 %is_inter, 0
  br i1 %is_p, label %chk_v, label %reset_k
reset_k:
  %pv0 = getelementptr inbounds [2 x [32 x i32]], ptr %valid, i32 0, i32 0, i32 %t
  %pv1 = getelementptr inbounds [2 x [32 x i32]], ptr %valid, i32 0, i32 1, i32 %t
  store i32 0, ptr %pv0, align 4
  store i32 0, ptr %pv1, align 4
  call void @qt_cdf_init(ptr %bank)
  ret void
chk_v:
  %is_b = icmp eq i32 %dt, -1
  %slot = zext i1 %is_b to i32
  %pv = getelementptr inbounds [2 x [32 x i32]], ptr %valid, i32 0, i32 %slot, i32 %t
  %v  = load i32, ptr %pv, align 4
  %ok = icmp ne i32 %v, 0
  br i1 %ok, label %do_copy, label %do_init
do_copy:
  %pc = getelementptr inbounds [2 x [32 x %QtCdfBank]], ptr %cache, i32 0, i32 %slot, i32 %t
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %bank, ptr align 4 %pc, i64 ptrtoint (ptr getelementptr (%QtCdfBank, ptr null, i32 1) to i64), i1 false)
  ret void
do_init:
  call void @qt_cdf_init(ptr %bank)
  ret void
}

define internal void @qt_cdf_save_persist(ptr %cache, ptr %valid, ptr %bank, i32 %is_inter, i32 %dt, i32 %y0) {
entry:
  %is_p = icmp ne i32 %is_inter, 0
  br i1 %is_p, label %do_save, label %done
do_save:
  %t0 = lshr i32 %y0, 6
  %t  = and i32 %t0, 31
  %is_b = icmp eq i32 %dt, -1
  %slot = zext i1 %is_b to i32
  %pc = getelementptr inbounds [2 x [32 x %QtCdfBank]], ptr %cache, i32 0, i32 %slot, i32 %t
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pc, ptr align 4 %bank, i64 ptrtoint (ptr getelementptr (%QtCdfBank, ptr null, i32 1) to i64), i1 false)
  %pv = getelementptr inbounds [2 x [32 x i32]], ptr %valid, i32 0, i32 %slot, i32 %t
  store i32 1, ptr %pv, align 4
  ret void
done:
  ret void
}

define i64 @av2_qt_encode_yuv420_tile_ref(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr %py_full, ptr %pu_full, ptr %pv_full,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h, i32 %full_h, i32 %y0, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap) {
entry:
  %ctx = alloca %Av2FrameContext, align 8
  %bank = alloca %QtCdfBank, align 4
  %enc = alloca %Av2MsacEnc, align 8
  %lbr_flag_b = icmp sgt i32 %skip_th, 15
  %lbr_flag = zext i1 %lbr_flag_b to i32
  store i32 %lbr_flag, ptr @qt_enc_lowbr, align 4

  %is_p_bit = and i32 %is_inter, 1
  %is_p = icmp ne i32 %is_p_bit, 0
  %dt_sh = lshr i32 %is_inter, 2
  %dt_code = and i32 %dt_sh, 7
  %dt_is_neg = icmp eq i32 %dt_code, 7
  %dt_pos = add i32 %dt_code, 1
  %dt = select i1 %dt_is_neg, i32 -1, i32 %dt_pos
  %has_g0 = icmp ne ptr %gy_in, null
  %use_g = and i1 %is_p, %has_g0
  %b0 = select i1 %is_p, i32 1, i32 0
  %b1 = select i1 %use_g, i32 2, i32 0
  %b23 = shl i32 %dt_code, 2
  %b5  = select i1 %lbr_flag_b, i32 32, i32 0
  %fl32_0 = or i32 %b0, %b1
  %fl32_1 = or i32 %fl32_0, %b23
  %fl32 = or i32 %fl32_1, %b5
  %fl8 = trunc i32 %fl32 to i8
  %q8 = trunc i32 %base_q to i8
  %p0 = getelementptr inbounds i8, ptr %out_buf, i64 0
  %p1 = getelementptr inbounds i8, ptr %out_buf, i64 1
  store i8 %fl8, ptr %p0, align 1
  store i8 %q8, ptr %p1, align 1

  %p_msac = getelementptr inbounds i8, ptr %out_buf, i64 2
  %cap_m = sub i64 %cap, 2
  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q)
  call void @qt_cdf_load_persist(ptr @qt_enc_y_cdf_cache, ptr @qt_enc_y_cdf_valid, ptr %bank, i32 %b0, i32 %dt, i32 %y0)
  call void @av2_msac_enc_init(ptr %enc, ptr %p_msac, i64 %cap_m, i32 0)
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)

  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  %cfh = lshr i32 %full_h, 1
  %cy0 = lshr i32 %y0, 1
  %c_split = add i32 %split_th, 8
  %c_skip = add i32 %skip_th, 3

  %gy = select i1 %use_g, ptr %gy_in, ptr null
  %gu = select i1 %use_g, ptr %gu_in, ptr null
  %gv = select i1 %use_g, ptr %gv_in, ptr null
  %c_qstep = add i32 %qstep, 0
  %egw0 = add i32 %w, 15
  %egw = lshr i32 %egw0, 4
  %egh0 = add i32 %h, 15
  %egh = lshr i32 %egh0, 4
  br i1 %is_p, label %e_alloc_mg, label %e_run_planes
e_alloc_mg:
  %egw64 = zext i32 %egw to i64
  %egh64 = zext i32 %egh to i64
  %ecells = mul i64 %egw64, %egh64
  %emg_bytes = mul i64 %ecells, 20
  %emg_buf = call ptr @malloc(i64 %emg_bytes)
  call void @llvm.memset.p0.i64(ptr %emg_buf, i8 0, i64 %emg_bytes, i1 false)
  br label %e_run_planes
e_run_planes:
  %emg = phi ptr [ null, %entry ], [ %emg_buf, %e_alloc_mg ]
  %gy_tpl = select i1 %is_p, ptr %gy, ptr %gy_in
  call void @qt_enc_plane(ptr %enc, ptr %bank, ptr %p_txb, ptr %y_src, ptr %ry_io, ptr %py_full, ptr %gy_tpl, i32 %w,  i32 %h,  i32 %full_h, i32 %y0,  i32 64, i32 %b0, i32 %qstep,   i32 %split_th, i32 %skip_th, i32 %dt, ptr %emg, i32 %egw, i32 %egh, i32 0)
  call void @qt_cdf_save_persist(ptr @qt_enc_y_cdf_cache, ptr @qt_enc_y_cdf_valid, ptr %bank, i32 %b0, i32 %dt, i32 %y0)
  call void @qt_cdf_load_persist(ptr @qt_enc_c_cdf_cache, ptr @qt_enc_c_cdf_valid, ptr %bank, i32 %b0, i32 %dt, i32 %y0)
  call void @qt_enc_plane(ptr %enc, ptr %bank, ptr %p_txb, ptr %u_src, ptr %ru_io, ptr %pu_full, ptr %gu, i32 %cw, i32 %ch, i32 %cfh,    i32 %cy0, i32 32, i32 %b0, i32 %c_qstep, i32 %c_split,  i32 %c_skip, i32 %dt, ptr %emg, i32 %egw, i32 %egh, i32 %b0)
  %b0_v = shl i32 %b0, 1
  call void @qt_enc_plane(ptr %enc, ptr %bank, ptr %p_txb, ptr %v_src, ptr %rv_io, ptr %pv_full, ptr %gv, i32 %cw, i32 %ch, i32 %cfh,    i32 %cy0, i32 32, i32 %b0, i32 %c_qstep, i32 %c_split,  i32 %c_skip, i32 %dt, ptr %emg, i32 %egw, i32 %egh, i32 %b0_v)
  call void @qt_cdf_save_persist(ptr @qt_enc_c_cdf_cache, ptr @qt_enc_c_cdf_valid, ptr %bank, i32 %b0, i32 %dt, i32 %y0)
  br i1 %is_p, label %e_free_mg, label %e_fin
e_free_mg:
  call void @free(ptr %emg)
  br label %e_fin
e_fin:
  %mb = call i64 @av2_msac_enc_finish(ptr %enc)
  %tot = add i64 %mb, 2
  ret i64 %tot
}

define i64 @av2_qt_encode_yuv420_frame_ref(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap) {
entry:
  %r = call i64 @av2_qt_encode_yuv420_tile_ref(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr null, ptr null, ptr null,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h, i32 %h, i32 0, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap)
  ret i64 %r
}

define i64 @av2_qt_encode_yuv420_frame(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    i32 %w, i32 %h, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap) {
entry:
  %r = call i64 @av2_qt_encode_yuv420_frame_ref(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr null, ptr null, ptr null,
    i32 %w, i32 %h, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap)
  ret i64 %r
}

define i32 @av2_qt_decode_yuv420_tile_ref(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr %py_full, ptr %pu_full, ptr %pv_full,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h, i32 %full_h, i32 %y0) {
entry:
  %ok_len = icmp uge i64 %in_len, 2
  br i1 %ok_len, label %run, label %fail
fail:
  ret i32 -1

run:
  %ctx = alloca %Av2FrameContext, align 8
  %bank = alloca %QtCdfBank, align 4
  %dec = alloca %Av2Msac, align 8

  %p0 = getelementptr inbounds i8, ptr %in_buf, i64 0
  %p1 = getelementptr inbounds i8, ptr %in_buf, i64 1
  %fl8 = load i8, ptr %p0, align 1
  %q8 = load i8, ptr %p1, align 1
  %fl32 = zext i8 %fl8 to i32
  %is_inter = and i32 %fl32, 1
  %g_bit = and i32 %fl32, 2
  %use_g = icmp ne i32 %g_bit, 0
  %dt_sh = lshr i32 %fl32, 2
  %dt_code = and i32 %dt_sh, 7
  %dt_is_neg = icmp eq i32 %dt_code, 7
  %dt_pos = add i32 %dt_code, 1
  %dt = select i1 %dt_is_neg, i32 -1, i32 %dt_pos
  %lbr_bit_d = and i32 %fl32, 32
  %lbr_flt_d = lshr i32 %lbr_bit_d, 5
  %base_q = zext i8 %q8 to i32

  %p_msac = getelementptr inbounds i8, ptr %in_buf, i64 2
  %mlen = sub i64 %in_len, 2
  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q)
  call void @qt_cdf_load_persist(ptr @qt_dec_y_cdf_cache, ptr @qt_dec_y_cdf_valid, ptr %bank, i32 %is_inter, i32 %dt, i32 %y0)
  call void @av2_msac_init(ptr %dec, ptr %p_msac, i64 %mlen, i32 0)
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)

  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  %cfh = lshr i32 %full_h, 1
  %cy0 = lshr i32 %y0, 1

  %gy = select i1 %use_g, ptr %gy_in, ptr null
  %gu = select i1 %use_g, ptr %gu_in, ptr null
  %gv = select i1 %use_g, ptr %gv_in, ptr null
  %c_qstep = add i32 %qstep, 0
  %dgw0 = add i32 %w, 15
  %dgw = lshr i32 %dgw0, 4
  %dgh0 = add i32 %h, 15
  %dgh = lshr i32 %dgh0, 4
  %dis_p = icmp ne i32 %is_inter, 0
  br i1 %dis_p, label %d_alloc_mg, label %d_run_planes
d_alloc_mg:
  %dgw64 = zext i32 %dgw to i64
  %dgh64 = zext i32 %dgh to i64
  %dcells = mul i64 %dgw64, %dgh64
  %dmg_bytes = mul i64 %dcells, 20
  %dmg_buf = call ptr @malloc(i64 %dmg_bytes)
  call void @llvm.memset.p0.i64(ptr %dmg_buf, i8 0, i64 %dmg_bytes, i1 false)
  br label %d_run_planes
d_run_planes:
  %dmg = phi ptr [ null, %run ], [ %dmg_buf, %d_alloc_mg ]
  %p_dlbr_y = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 38
  store i32 %lbr_flt_d, ptr %p_dlbr_y, align 4
  call void @qt_dec_plane(ptr %dec, ptr %bank, ptr %p_txb, ptr %ry_io, ptr %py_full, ptr %gy, i32 %w,  i32 %h,  i32 %full_h, i32 %y0,  i32 64, i32 %is_inter, i32 %qstep,   i32 %dt, ptr %dmg, i32 %dgw, i32 %dgh, i32 0)
  call void @qt_cdf_save_persist(ptr @qt_dec_y_cdf_cache, ptr @qt_dec_y_cdf_valid, ptr %bank, i32 %is_inter, i32 %dt, i32 %y0)
  call void @qt_cdf_load_persist(ptr @qt_dec_c_cdf_cache, ptr @qt_dec_c_cdf_valid, ptr %bank, i32 %is_inter, i32 %dt, i32 %y0)
  store i32 %lbr_flt_d, ptr %p_dlbr_y, align 4
  call void @qt_dec_plane(ptr %dec, ptr %bank, ptr %p_txb, ptr %ru_io, ptr %pu_full, ptr %gu, i32 %cw, i32 %ch, i32 %cfh,    i32 %cy0, i32 32, i32 %is_inter, i32 %c_qstep, i32 %dt, ptr %dmg, i32 %dgw, i32 %dgh, i32 %is_inter)
  %di_v = shl i32 %is_inter, 1
  call void @qt_dec_plane(ptr %dec, ptr %bank, ptr %p_txb, ptr %rv_io, ptr %pv_full, ptr %gv, i32 %cw, i32 %ch, i32 %cfh,    i32 %cy0, i32 32, i32 %is_inter, i32 %c_qstep, i32 %dt, ptr %dmg, i32 %dgw, i32 %dgh, i32 %di_v)
  call void @qt_cdf_save_persist(ptr @qt_dec_c_cdf_cache, ptr @qt_dec_c_cdf_valid, ptr %bank, i32 %is_inter, i32 %dt, i32 %y0)
  br i1 %dis_p, label %d_free_mg, label %d_fin
d_free_mg:
  call void @free(ptr %dmg)
  br label %d_fin
d_fin:
  ret i32 0
}

define i32 @av2_qt_decode_yuv420_frame_ref(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h) {
entry:
  %r = call i32 @av2_qt_decode_yuv420_tile_ref(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr null, ptr null, ptr null,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h, i32 %h, i32 0)
  ret i32 %r
}

define void @av2_qt_cdef_luma_plane(ptr %ry_io, i32 %w, i32 %h, i32 %base_q) {
entry:
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)
  call void @qt_cdef_plane(ptr %ry_io, i32 %w, i32 %h, i32 %qstep)
  ret void
}

define void @av2_qt_cdef_2luma_planes(ptr %ry0, ptr %ry1, i32 %w, i32 %h, i32 %q0, i32 %q1) {
entry:
  %qs0 = call i32 @av2_qindex_to_step(i32 %q0)
  %qs1 = call i32 @av2_qindex_to_step(i32 %q1)
  %s0_0 = ashr i32 %qs0, 6
  %s0 = call i32 @qt_clamp(i32 %s0_0, i32 0, i32 6)
  %s1_0 = ashr i32 %qs1, 6
  %s1 = call i32 @qt_clamp(i32 %s1_0, i32 0, i32 6)
  %ok_w = icmp sge i32 %w, 4
  %ok_h = icmp sge i32 %h, 4
  %s_any = or i32 %s0, %s1
  %ok_s = icmp sgt i32 %s_any, 0
  %ok0 = and i1 %ok_w, %ok_h
  %ok = and i1 %ok0, %ok_s
  br i1 %ok, label %try_gpu, label %done
try_gpu:
  %g = call i32 @ironav2_metal_cdef_2planes(ptr %ry0, ptr %ry1, i32 %w, i32 %h, i32 %s0, i32 %s1)
  %g_ok = icmp ne i32 %g, 0
  br i1 %g_ok, label %done, label %fallback
fallback:
  call void @qt_cdef_plane(ptr %ry0, i32 %w, i32 %h, i32 %qs0)
  call void @qt_cdef_plane(ptr %ry1, i32 %w, i32 %h, i32 %qs1)
  br label %done
done:
  ret void
}

define i64 @av2_qt_wiener_enc_luma(
    ptr %y_src, ptr %ry_io, i32 %w, i32 %h, ptr %out_buf, i64 %cap) {
entry:
  %bank = alloca %QtCdfBank, align 4
  %enc  = alloca %Av2MsacEnc, align 8
  call void @qt_cdf_init(ptr %bank)
  call void @av2_msac_enc_init(ptr %enc, ptr %out_buf, i64 %cap, i32 0)
  call void @qt_wiener_enc_plane(ptr %enc, ptr %bank, ptr %y_src, ptr %ry_io, i32 %w, i32 %h)
  %nb = call i64 @av2_msac_enc_finish(ptr %enc)
  ret i64 %nb
}

define void @av2_qt_wiener_dec_luma(
    ptr %in_buf, i64 %in_len, ptr %ry_io, i32 %w, i32 %h) {
entry:
  %bank = alloca %QtCdfBank, align 4
  %dec  = alloca %Av2Msac, align 8
  call void @qt_cdf_init(ptr %bank)
  call void @av2_msac_init(ptr %dec, ptr %in_buf, i64 %in_len, i32 0)
  call void @qt_wiener_dec_plane(ptr %dec, ptr %bank, ptr %ry_io, i32 %w, i32 %h)
  ret void
}

define i32 @av2_qt_decode_yuv420_frame(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    i32 %w, i32 %h) {
entry:
  %r = call i32 @av2_qt_decode_yuv420_frame_ref(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr null, ptr null, ptr null,
    i32 %w, i32 %h)
  ret i32 %r
}
