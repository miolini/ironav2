; IronAV2 — Pure LLVM IR Real AVM v15.0.0 Trained Static Q15 Default CDF Tables
; Exact inverse Q15 CDF constants (32768 - p) ported from AVM v15.0.0 / dav2d cdf.c:
;   - skip_txfm[6] (6 neighbor skip contexts)
;   - intra_y_set (4-symbol intra mode set)
;   - intra_y_idx0[3] (8-symbol primary intra mode across 3 contexts)
;   - intra_y_idx1[3] (6-symbol secondary intra mode across 3 contexts)
;   - dc_sign[3] (3 causal DC-sign neighbor contexts: neutral, neg, pos)
;   - br_y_tok_hf[7] & br_y_tok_lf[7] (7-context base-range coeff_br CDFs)
; 100% pure LLVM 23 IR.

; skip_txfm: 32768 - {25865, 14316, 4598, 25612, 12366, 3320}
@avm_v15_skip_txfm_cdf = constant [6 x [3 x i16]] [
  [3 x i16] [i16 6903,  i16 18688, i16 0],
  [3 x i16] [i16 18452, i16 18688, i16 0],
  [3 x i16] [i16 28170, i16 18688, i16 0],
  [3 x i16] [i16 7156,  i16 18688, i16 0],
  [3 x i16] [i16 20402, i16 18688, i16 0],
  [3 x i16] [i16 29448, i16 18688, i16 0]
]

; intra_y_set: 32768 - {28863, 31022, 31724}
@avm_v15_intra_y_set_cdf = constant [5 x i16] [
  i16 3905, i16 1746, i16 1044, i16 18688, i16 0
]

; intra_y_idx0[3]: 8-symbol trained Q15 inverse CDFs (32768 - p)
@avm_v15_intra_y_idx0_cdf = constant [3 x [9 x i16]] [
  [9 x i16] [i16 17593, i16 12693, i16 11040, i16 8670,  i16 6363,  i16 5113,  i16 3908, i16 18688, i16 0],
  [9 x i16] [i16 22654, i16 17811, i16 15953, i16 13641, i16 12621, i16 7185,  i16 5599, i16 18688, i16 0],
  [9 x i16] [i16 27132, i16 23764, i16 22312, i16 20646, i16 20024, i16 12443, i16 7161, i16 18688, i16 0]
]

; intra_y_idx1[3]: 6-symbol trained Q15 inverse CDFs (32768 - p)
@avm_v15_intra_y_idx1_cdf = constant [3 x [7 x i16]] [
  [7 x i16] [i16 20025, i16 14596, i16 12574, i16 9120, i16 6349, i16 18688, i16 0],
  [7 x i16] [i16 23792, i16 16684, i16 11941, i16 8173, i16 4272, i16 18688, i16 0],
  [7 x i16] [i16 23984, i16 18212, i16 13058, i16 7865, i16 4044, i16 18688, i16 0]
]

; dc_sign[3]: 32768 - {15831, 13632, 19041}
@avm_v15_dc_sign_cdf = constant [3 x [3 x i16]] [
  [3 x i16] [i16 16937, i16 18688, i16 0],
  [3 x i16] [i16 19136, i16 18688, i16 0],
  [3 x i16] [i16 13727, i16 18688, i16 0]
]

; br_y_tok_hf[7]: 7-context high-frequency coeff_br trained Q15 inverse CDFs
@avm_v15_br_y_tok_hf_cdf = constant [7 x [5 x i16]] [
  [5 x i16] [i16 10463, i16 4025,  i16 2423,  i16 18688, i16 0],
  [5 x i16] [i16 10105, i16 2820,  i16 1448,  i16 18688, i16 0],
  [5 x i16] [i16 12992, i16 4110,  i16 2333,  i16 18688, i16 0],
  [5 x i16] [i16 17332, i16 7455,  i16 4587,  i16 18688, i16 0],
  [5 x i16] [i16 21554, i16 12097, i16 7914,  i16 18688, i16 0],
  [5 x i16] [i16 24220, i16 15786, i16 11002, i16 18688, i16 0],
  [5 x i16] [i16 27039, i16 20775, i16 15592, i16 18688, i16 0]
]

; br_y_tok_lf[7]: 7-context low-frequency coeff_br trained Q15 inverse CDFs
@avm_v15_br_y_tok_lf_cdf = constant [7 x [5 x i16]] [
  [5 x i16] [i16 24825, i16 18575, i16 11993, i16 18688, i16 0],
  [5 x i16] [i16 18471, i16 10368, i16 6530,  i16 18688, i16 0],
  [5 x i16] [i16 22211, i16 14085, i16 10218, i16 18688, i16 0],
  [5 x i16] [i16 24479, i16 16700, i16 14314, i16 18688, i16 0],
  [5 x i16] [i16 27510, i16 22038, i16 19059, i16 18688, i16 0],
  [5 x i16] [i16 28835, i16 24602, i16 22088, i16 18688, i16 0],
  [5 x i16] [i16 30303, i16 27443, i16 26143, i16 18688, i16 0]
]

declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

define void @avm_v15_copy_skip_cdf(i32 %ctx, ptr %dst) {
entry:
  %c = and i32 %ctx, 3
  %src = getelementptr inbounds [6 x [3 x i16]], ptr @avm_v15_skip_txfm_cdf, i32 0, i32 %c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 6, i1 false)
  ret void
}

define void @avm_v15_copy_intra_idx0_cdf(i32 %ctx, ptr %dst) {
entry:
  %gt2 = icmp sgt i32 %ctx, 2
  %c = select i1 %gt2, i32 2, i32 %ctx
  %src = getelementptr inbounds [3 x [9 x i16]], ptr @avm_v15_intra_y_idx0_cdf, i32 0, i32 %c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 18, i1 false)
  ret void
}

define void @avm_v15_copy_dc_sign_cdf(i32 %ctx, ptr %dst) {
entry:
  %gt2 = icmp sgt i32 %ctx, 2
  %c = select i1 %gt2, i32 2, i32 %ctx
  %src = getelementptr inbounds [3 x [3 x i16]], ptr @avm_v15_dc_sign_cdf, i32 0, i32 %c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 6, i1 false)
  ret void
}

define void @avm_v15_copy_br_lf_cdf(i32 %ctx, ptr %dst) {
entry:
  %gt6 = icmp sgt i32 %ctx, 6
  %c = select i1 %gt6, i32 6, i32 %ctx
  %src = getelementptr inbounds [7 x [5 x i16]], ptr @avm_v15_br_y_tok_lf_cdf, i32 0, i32 %c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 10, i1 false)
  ret void
}

define void @avm_v15_copy_br_hf_cdf(i32 %ctx, ptr %dst) {
entry:
  %gt6 = icmp sgt i32 %ctx, 6
  %c = select i1 %gt6, i32 6, i32 %ctx
  %src = getelementptr inbounds [7 x [5 x i16]], ptr @avm_v15_br_y_tok_hf_cdf, i32 0, i32 %c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 10, i1 false)
  ret void
}

; Real AVM v15.0.0 part_split[8] (32768 - {28084, 23755, 23634, 19368, 24961, 14941, 16154, 5905})
@avm_v15_part_split_cdf = constant [8 x [3 x i16]] [
  [3 x i16] [i16 4684,  i16 18688, i16 0],
  [3 x i16] [i16 9013,  i16 18688, i16 0],
  [3 x i16] [i16 9134,  i16 18688, i16 0],
  [3 x i16] [i16 13400, i16 18688, i16 0],
  [3 x i16] [i16 7807,  i16 18688, i16 0],
  [3 x i16] [i16 17827, i16 18688, i16 0],
  [3 x i16] [i16 16614, i16 18688, i16 0],
  [3 x i16] [i16 26863, i16 18688, i16 0]
]

; Real AVM v15.0.0 rst_switchable[2] & rst_pc_wiener (32768 - {25542, 25550, 12799})
@avm_v15_rst_switchable_cdf = constant [2 x [3 x i16]] [
  [3 x i16] [i16 7226,  i16 18688, i16 0],
  [3 x i16] [i16 7218,  i16 18688, i16 0]
]
@avm_v15_rst_pc_wiener_cdf = constant [3 x i16] [i16 19969, i16 18688, i16 0]

; Real AVM v15.0.0 eob_bin_16[3] (32768 - p)
@avm_v15_eob_bin_16_cdf = constant [3 x [6 x i16]] [
  [6 x i16] [i16 30822, i16 29709, i16 25934, i16 17645, i16 18688, i16 0],
  [6 x i16] [i16 32210, i16 31933, i16 30029, i16 26234, i16 18688, i16 0],
  [6 x i16] [i16 24768, i16 22402, i16 18302, i16 13199, i16 18688, i16 0]
]

; Real AVM v15.0.0 eob_bin_64[3] (32768 - p)
@avm_v15_eob_bin_64_cdf = constant [3 x [8 x i16]] [
  [8 x i16] [i16 30920, i16 30411, i16 28376, i16 25139, i16 19440, i16 11238, i16 18688, i16 0],
  [8 x i16] [i16 31292, i16 31065, i16 30333, i16 28523, i16 25248, i16 17950, i16 18688, i16 0],
  [8 x i16] [i16 19643, i16 16632, i16 11286, i16 6427,  i16 3087,  i16 1734,  i16 18688, i16 0]
]

define void @avm_v15_copy_part_split_cdf(i32 %ctx, ptr %dst) {
entry:
  %c = and i32 %ctx, 7
  %src = getelementptr inbounds [8 x [3 x i16]], ptr @avm_v15_part_split_cdf, i32 0, i32 %c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 6, i1 false)
  ret void
}

define void @avm_v15_copy_eob_bin_16_cdf(i32 %ctx, ptr %dst) {
entry:
  %gt2 = icmp sgt i32 %ctx, 2
  %c = select i1 %gt2, i32 2, i32 %ctx
  %src = getelementptr inbounds [3 x [6 x i16]], ptr @avm_v15_eob_bin_16_cdf, i32 0, i32 %c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 12, i1 false)
  ret void
}

define void @avm_v15_copy_eob_bin_64_cdf(i32 %ctx, ptr %dst) {
entry:
  %gt2 = icmp sgt i32 %ctx, 2
  %c = select i1 %gt2, i32 2, i32 %ctx
  %src = getelementptr inbounds [3 x [8 x i16]], ptr @avm_v15_eob_bin_64_cdf, i32 0, i32 %c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 16, i1 false)
  ret void
}
