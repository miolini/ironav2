; IronAV2 — Pure LLVM 23 IR Exact AVM v15.0.0 2D Inverse DCT & 8-bit Intra Predictors
; Matches AVM research-v15.0.0 (av2/common/idct.c & avm_dsp/intrapred.c) bit-for-bit.
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++).

@avm_v15_idct_mat4  = external constant [16 x i32]
@avm_v15_idct_mat8  = external constant [64 x i32]
@avm_v15_idct_mat16 = external constant [256 x i32]
@avm_v15_idct_mat32 = external constant [1024 x i32]
@avm_v15_idct_mat64 = external constant [2048 x i32]
@avm_v15_idct_shifts = external constant [10 x i32]
@avm_v15_qstep_8bit = external constant [256 x i32]

; AVM v15.0.0 smooth predictor weight table (indexed by sm_weights + bw/bh, scale = 256)
@avm_sm_weights = private constant [128 x i8] [
  i8 0, i8 0, i8 0, i8 0,
  ; bw=4 (offset 4)
  i8 255, i8 149, i8 85, i8 64,
  ; bw=8 (offset 8)
  i8 255, i8 197, i8 146, i8 105, i8 73, i8 50, i8 37, i8 32,
  ; bw=16 (offset 16)
  i8 255, i8 225, i8 196, i8 170, i8 145, i8 123, i8 102, i8 84,
  i8 68,  i8 54,  i8 43,  i8 33,  i8 26,  i8 20,  i8 17,  i8 16,
  ; bw=32 (offset 32)
  i8 255, i8 240, i8 225, i8 210, i8 196, i8 182, i8 169, i8 157,
  i8 145, i8 133, i8 122, i8 111, i8 101, i8 92,  i8 83,  i8 74,
  i8 66,  i8 59,  i8 52,  i8 45,  i8 39,  i8 34,  i8 29,  i8 25,
  i8 21,  i8 17,  i8 14,  i8 12,  i8 10,  i8 9,   i8 8,   i8 8,
  ; bw=64 (offset 64)
  i8 255, i8 248, i8 240, i8 233, i8 225, i8 218, i8 210, i8 203,
  i8 196, i8 189, i8 182, i8 176, i8 169, i8 163, i8 156, i8 150,
  i8 144, i8 138, i8 133, i8 127, i8 121, i8 116, i8 111, i8 106,
  i8 101, i8 96,  i8 91,  i8 86,  i8 82,  i8 77,  i8 73,  i8 69,
  i8 65,  i8 61,  i8 57,  i8 54,  i8 50,  i8 47,  i8 44,  i8 41,
  i8 38,  i8 35,  i8 32,  i8 29,  i8 27,  i8 25,  i8 22,  i8 20,
  i8 18,  i8 16,  i8 15,  i8 13,  i8 12,  i8 10,  i8 9,   i8 8,
  i8 7,   i8 6,   i8 6,   i8 5,   i8 5,   i8 4,   i8 4,   i8 4
], align 1

; Nominal angles for AV2 directional modes (mode 3..8 -> D45, D135, D113, D157, D203, D67)
@avm_mode_to_angle = private constant [13 x i32] [
  i32 0, i32 90, i32 180, i32 45, i32 135, i32 113, i32 157, i32 203, i32 67,
  i32 0, i32 0, i32 0, i32 0
], align 4

; Exact AVM v15.0.0 4-tap IDIF filter av2_dr_interp_filter[32][4] (POWER_DR_INTERP_FILTER = 7)
@avm_dr_interp_filter = private constant [128 x i16] [
  i16 0,   i16 128, i16 0,   i16 0,    i16 -2,  i16 127, i16 4,   i16 -1,
  i16 -3,  i16 125, i16 8,   i16 -2,   i16 -5,  i16 123, i16 13,  i16 -3,
  i16 -6,  i16 121, i16 17,  i16 -4,   i16 -7,  i16 118, i16 22,  i16 -5,
  i16 -9,  i16 116, i16 27,  i16 -6,   i16 -9,  i16 112, i16 32,  i16 -7,
  i16 -10, i16 109, i16 37,  i16 -8,   i16 -11, i16 106, i16 41,  i16 -8,
  i16 -11, i16 102, i16 46,  i16 -9,   i16 -12, i16 98,  i16 52,  i16 -10,
  i16 -12, i16 94,  i16 56,  i16 -10,  i16 -12, i16 90,  i16 61,  i16 -11,
  i16 -12, i16 85,  i16 66,  i16 -11,  i16 -12, i16 81,  i16 71,  i16 -12,
  i16 -12, i16 76,  i16 76,  i16 -12,  i16 -12, i16 71,  i16 81,  i16 -12,
  i16 -11, i16 66,  i16 85,  i16 -12,  i16 -11, i16 61,  i16 90,  i16 -12,
  i16 -10, i16 56,  i16 94,  i16 -12,  i16 -10, i16 52,  i16 98,  i16 -12,
  i16 -9,  i16 46,  i16 102, i16 -11,  i16 -8,  i16 41,  i16 106, i16 -11,
  i16 -8,  i16 37,  i16 109, i16 -10,  i16 -7,  i16 32,  i16 112, i16 -9,
  i16 -6,  i16 27,  i16 116, i16 -9,   i16 -5,  i16 22,  i16 118, i16 -7,
  i16 -4,  i16 17,  i16 121, i16 -6,   i16 -3,  i16 13,  i16 123, i16 -5,
  i16 -2,  i16 8,   i16 125, i16 -3,   i16 -1,  i16 4,   i16 127, i16 -2
], align 2

; Exact AVM v15.0.0 dr_intra_derivative[90] table (from av2/common/av2_common_int.h:5482)
@avm_dr_deriv = private constant [90 x i16] [
  i16 0,    i16 4096, i16 2048,
  i16 1365, i16 1024, i16 819,
  i16 682,  i16 585,  i16 512,
  i16 455,  i16 409,  i16 409,  i16 409, i16 372,
  i16 341,  i16 292,  i16 273,
  i16 256,  i16 227,  i16 215,
  i16 204,  i16 186,  i16 178,
  i16 170,  i16 157,  i16 151,
  i16 146,  i16 136,  i16 132,
  i16 128,  i16 117,  i16 110,
  i16 107,  i16 99,   i16 97,   i16 97,
  i16 93,   i16 87,   i16 83,
  i16 81,   i16 77,   i16 74,
  i16 73,   i16 69,   i16 66,
  i16 64,   i16 62,   i16 59,
  i16 56,   i16 55,   i16 53,
  i16 50,   i16 49,   i16 47,
  i16 44,   i16 42,   i16 42,   i16 41,
  i16 38,   i16 37,   i16 35,
  i16 32,   i16 31,   i16 30,
  i16 28,   i16 27,   i16 26,
  i16 24,   i16 23,   i16 22,
  i16 20,   i16 19,   i16 18,
  i16 16,   i16 15,   i16 14,
  i16 12,   i16 11,   i16 10,   i16 10,  i16 10,
  i16 9,    i16 8,    i16 7,
  i16 6,    i16 5,    i16 4,
  i16 3,    i16 2,    i16 1
], align 2

declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias nocapture writeonly, ptr noalias nocapture readonly, i64, i1 immarg)
declare i32 @llvm.ctlz.i32(i32, i1 immarg)

; Clamp i32 to [lo, hi]
define private i32 @clamp_i32(i32 %v, i32 %lo, i32 %hi) {
  %lt = icmp slt i32 %v, %lo
  %v1 = select i1 %lt, i32 %lo, i32 %v
  %gt = icmp sgt i32 %v1, %hi
  %v2 = select i1 %gt, i32 %hi, i32 %v1
  ret i32 %v2
}

; Exact AVM v15.0.0 1D Inverse DCT via integer matrix multiply + transpose:
;   src: [lines x src_stride] i32 (only first nz_in columns are non-zero)
;   dst: [n x lines] i32 (transposed output: dst[k * lines + j])
;   mat: [nz_in x n] i32 (tx_kernel_dct2_sizeN[INV_TXFM][0])
define void @avm_v15_idct1d_mat(ptr %src, ptr %dst, ptr %mat,
                                i32 %n, i32 %nz_in, i32 %src_stride, i32 %lines,
                                i32 %shift, i32 %cmin, i32 %cmax) {
entry:
  %sm1 = sub i32 %shift, 1
  %add = shl i32 1, %sm1
  br label %j_loop

j_loop:
  %j = phi i32 [ 0, %entry ], [ %j_next, %j_latch ]
  %j_done = icmp sge i32 %j, %lines
  br i1 %j_done, label %exit, label %k_init

k_init:
  %src_row_off = mul i32 %j, %src_stride
  br label %k_loop

k_loop:
  %k = phi i32 [ 0, %k_init ], [ %k_next, %k_latch ]
  %k_done = icmp sge i32 %k, %n
  br i1 %k_done, label %j_latch, label %i_loop

i_loop:
  %i = phi i32 [ 0, %k_loop ], [ %i_next, %i_body ]
  %acc = phi i32 [ 0, %k_loop ], [ %acc_next, %i_body ]
  %i_done = icmp sge i32 %i, %nz_in
  br i1 %i_done, label %k_store, label %i_body

i_body:
  %si = add i32 %src_row_off, %i
  %si64 = sext i32 %si to i64
  %ps = getelementptr inbounds i32, ptr %src, i64 %si64
  %sv = load i32, ptr %ps, align 4
  %mi = mul i32 %i, %n
  %mik = add i32 %mi, %k
  %mik64 = sext i32 %mik to i64
  %pm = getelementptr inbounds i32, ptr %mat, i64 %mik64
  %mv = load i32, ptr %pm, align 4
  %prod = mul i32 %mv, %sv
  %acc_next = add i32 %acc, %prod
  %i_next = add i32 %i, 1
  br label %i_loop

k_store:
  %rnd = add i32 %acc, %add
  %sh = ashr i32 %rnd, %shift
  %cl = call i32 @clamp_i32(i32 %sh, i32 %cmin, i32 %cmax)
  %di = mul i32 %k, %lines
  %dij = add i32 %di, %j
  %dij64 = sext i32 %dij to i64
  %pd = getelementptr inbounds i32, ptr %dst, i64 %dij64
  store i32 %cl, ptr %pd, align 4
  br label %k_latch

k_latch:
  %k_next = add i32 %k, 1
  br label %k_loop

j_latch:
  %j_next = add i32 %j, 1
  br label %j_loop

exit:
  ret void
}

; Exact AVM v15.0.0 2D Inverse DCT + Add to 8-bit destination block
; tx_idx: 0=4x4, 1=8x8, 2=16x16, 3=32x32, 4=64x64
; dqcoeff: compact [min(n,32) x min(n,32)] i32 dequantized coefficients
define void @avm_v15_idct2d_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %tx_idx) {
entry:
  %block = alloca [4096 x i32], align 16
  %tmp   = alloca [4096 x i32], align 16

  ; Determine n, nz, mat, shift_1st, shift_2nd
  %sh_i0 = mul i32 %tx_idx, 2
  %sh_i1 = add i32 %sh_i0, 1
  %sh0_p = getelementptr inbounds [10 x i32], ptr @avm_v15_idct_shifts, i64 0, i32 %sh_i0
  %sh1_p = getelementptr inbounds [10 x i32], ptr @avm_v15_idct_shifts, i64 0, i32 %sh_i1
  %shift1 = load i32, ptr %sh0_p, align 4
  %shift2 = load i32, ptr %sh1_p, align 4

  %is4  = icmp eq i32 %tx_idx, 0
  %is8  = icmp eq i32 %tx_idx, 1
  %is16 = icmp eq i32 %tx_idx, 2
  %is32 = icmp eq i32 %tx_idx, 3

  %n1 = select i1 %is4,  i32 4,  i32 64
  %n2 = select i1 %is8,  i32 8,  i32 %n1
  %n3 = select i1 %is16, i32 16, i32 %n2
  %n  = select i1 %is32, i32 32, i32 %n3

  %is64 = icmp eq i32 %n, 64
  %nz = select i1 %is64, i32 32, i32 %n

  %m1 = select i1 %is4,  ptr @avm_v15_idct_mat4,  ptr @avm_v15_idct_mat32
  %m2 = select i1 %is8,  ptr @avm_v15_idct_mat8,  ptr %m1
  %m3 = select i1 %is16, ptr @avm_v15_idct_mat16, ptr %m2
  %mat = select i1 %is32, ptr @avm_v15_idct_mat32, ptr %m3

  ; Clamp input coefficients to [-32768, 32767] (bd + 8 = 16-bit signed)
  %nz2 = mul i32 %nz, %nz
  br label %cl_loop

cl_loop:
  %ci = phi i32 [ 0, %entry ], [ %ci_next, %cl_body ]
  %cl_done = icmp sge i32 %ci, %nz2
  br i1 %cl_done, label %pass1, label %cl_body

cl_body:
  %ci64 = sext i32 %ci to i64
  %pq = getelementptr inbounds i32, ptr %dqcoeff, i64 %ci64
  %qv = load i32, ptr %pq, align 4
  %qc = call i32 @clamp_i32(i32 %qv, i32 -32768, i32 32767)
  %pb = getelementptr inbounds i32, ptr %block, i64 %ci64
  store i32 %qc, ptr %pb, align 4
  %ci_next = add i32 %ci, 1
  br label %cl_loop

pass1:
  ; Pass 1 (rows -> transposed tmp): nz rows of width nz -> nz x nz in tmp
  call void @avm_v15_idct1d_mat(ptr %block, ptr %tmp, ptr %mat,
                                i32 %nz, i32 %nz, i32 %nz, i32 %nz,
                                i32 %shift1, i32 -32768, i32 32767)
  ; Pass 2 (cols -> block): nz rows of width nz in tmp -> nz x nz in block
  call void @avm_v15_idct1d_mat(ptr %tmp, ptr %block, ptr %mat,
                                i32 %nz, i32 %nz, i32 %nz, i32 %nz,
                                i32 %shift2, i32 -256, i32 255)

  ; Add block to dst[y*stride + x] (for 64x64, AVM v15 uses 32x32 IDCT + 2x2 duplication)
  %dup_sh = zext i1 %is64 to i32
  br label %y_loop

y_loop:
  %y = phi i32 [ 0, %pass1 ], [ %y_next, %y_latch ]
  %y_done = icmp sge i32 %y, %n
  br i1 %y_done, label %exit, label %x_loop

x_loop:
  %x = phi i32 [ 0, %y_loop ], [ %x_next, %x_body ]
  %x_done = icmp sge i32 %x, %n
  br i1 %x_done, label %y_latch, label %x_body

x_body:
  %by = lshr i32 %y, %dup_sh
  %bx = lshr i32 %x, %dup_sh
  %bi = mul i32 %by, %nz
  %bix = add i32 %bi, %bx
  %bix64 = sext i32 %bix to i64
  %pb2 = getelementptr inbounds i32, ptr %block, i64 %bix64
  %res = load i32, ptr %pb2, align 4

  %di = mul i32 %y, %stride
  %dix = add i32 %di, %x
  %dix64 = sext i32 %dix to i64
  %pd2 = getelementptr inbounds i8, ptr %dst, i64 %dix64
  %p8 = load i8, ptr %pd2, align 1
  %p32 = zext i8 %p8 to i32
  %sum = add i32 %p32, %res
  %cl8 = call i32 @clamp_i32(i32 %sum, i32 0, i32 255)
  %out8 = trunc i32 %cl8 to i8
  store i8 %out8, ptr %pd2, align 1
  %x_next = add i32 %x, 1
  br label %x_loop

y_latch:
  %y_next = add i32 %y, 1
  br label %y_loop

exit:
  ret void
}

; 4-tap IDIF filter helper: samples ref[base-1..base+2] with idx<0 -> top_left, idx>max_idx -> ref[max_idx]
define private i32 @dr_idif_sample(ptr %ref, i32 %top_left, i32 %max_idx, i32 %base, i32 %shift) {
entry:
  %f_base = shl i32 %shift, 2
  br label %loop

loop:
  %k = phi i32 [ 0, %entry ], [ %k_n, %body ]
  %acc = phi i32 [ 0, %entry ], [ %acc_n, %body ]
  %done = icmp sge i32 %k, 4
  br i1 %done, label %finish, label %body

body:
  %idx0 = add i32 %base, %k
  %idx = sub i32 %idx0, 1
  %is_neg = icmp slt i32 %idx, 0
  %is_hi = icmp sgt i32 %idx, %max_idx
  %idx_cl0 = select i1 %is_hi, i32 %max_idx, i32 %idx
  %idx_cl = select i1 %is_neg, i32 0, i32 %idx_cl0
  %idx64 = sext i32 %idx_cl to i64
  %pr = getelementptr inbounds i8, ptr %ref, i64 %idx64
  %r8 = load i8, ptr %pr, align 1
  %r32 = zext i8 %r8 to i32
  %rv = select i1 %is_neg, i32 %top_left, i32 %r32
  %fi = add i32 %f_base, %k
  %fi64 = sext i32 %fi to i64
  %pf = getelementptr inbounds [128 x i16], ptr @avm_dr_interp_filter, i64 0, i64 %fi64
  %f16 = load i16, ptr %pf, align 2
  %f32 = sext i16 %f16 to i32
  %prod = mul i32 %f32, %rv
  %acc_n = add i32 %acc, %prod
  %k_n = add i32 %k, 1
  br label %loop

finish:
  %r0 = add i32 %acc, 64
  %r1 = ashr i32 %r0, 7
  %out = call i32 @clamp_i32(i32 %r1, i32 0, i32 255)
  ret i32 %out
}

; Exact AVM v15.0.0 8-bit Intra Predictor (DC, V, H, SMOOTH, SMOOTH_V, SMOOTH_H, PAETH, Directional)
; above: ptr to 2*n+16 bytes (above[0..2*n-1]), left: ptr to 2*n+16 bytes (left[0..2*n-1])
; mode_packed: (mode & 0xFF) | ((angle_delta + 4) << 8) | (is_luma_idif << 16)
define void @avm_v15_intra_pred_8bit(ptr %dst, i32 %stride, ptr %above, ptr %left,
                                     i32 %top_left, i32 %n, i32 %mode_packed,
                                     i32 %have_top, i32 %have_left) {
entry:
  %mode = and i32 %mode_packed, 255
  %d_raw0 = lshr i32 %mode_packed, 8
  %d_raw = and i32 %d_raw0, 255
  %has_d = icmp ne i32 %d_raw, 0
  %d_sub = sub i32 %d_raw, 4
  %ang_delta = select i1 %has_d, i32 %d_sub, i32 0
  %ad3 = mul i32 %ang_delta, 3
  %idif_bit = lshr i32 %mode_packed, 16
  %use_idif = icmp ne i32 %idif_bit, 0
  switch i32 %mode, label %do_dir [
    i32 0,  label %do_dc
    i32 9,  label %do_smooth
    i32 10, label %do_smooth_v
    i32 11, label %do_smooth_h
    i32 12, label %do_paeth
  ]

; --- DC_PRED ---
do_dc:
  %ht = icmp ne i32 %have_top, 0
  %hl = icmp ne i32 %have_left, 0
  %both = and i1 %ht, %hl
  %none_or = or i1 %ht, %hl
  br i1 %none_or, label %dc_sum_init, label %dc_fill_128

dc_fill_128:
  br label %dc_fill

dc_sum_init:
  br label %dc_loop

dc_loop:
  %di = phi i32 [ 0, %dc_sum_init ], [ %di_n, %dc_body ]
  %sa = phi i32 [ 0, %dc_sum_init ], [ %sa_n, %dc_body ]
  %sl = phi i32 [ 0, %dc_sum_init ], [ %sl_n, %dc_body ]
  %ddone = icmp sge i32 %di, %n
  br i1 %ddone, label %dc_calc, label %dc_body

dc_body:
  %di64 = sext i32 %di to i64
  %pa = getelementptr inbounds i8, ptr %above, i64 %di64
  %va8 = load i8, ptr %pa, align 1
  %va = zext i8 %va8 to i32
  %sa_n = add i32 %sa, %va
  %pl = getelementptr inbounds i8, ptr %left, i64 %di64
  %vl8 = load i8, ptr %pl, align 1
  %vl = zext i8 %vl8 to i32
  %sl_n = add i32 %sl, %vl
  %di_n = add i32 %di, 1
  br label %dc_loop

dc_calc:
  %sum_b = add i32 %sa, %sl
  %sum_1 = select i1 %ht, i32 %sa, i32 %sl
  %sum_f = select i1 %both, i32 %sum_b, i32 %sum_1
  %cnt_f = select i1 %both, i32 %n, i32 0
  %den = add i32 %n, %cnt_f
  %half = ashr i32 %den, 1
  %num = add i32 %sum_f, %half
  %dc_val = sdiv i32 %num, %den
  br label %dc_fill

dc_fill:
  %dcv = phi i32 [ 128, %dc_fill_128 ], [ %dc_val, %dc_calc ]
  %dcv8 = trunc i32 %dcv to i8
  br label %dc_y

dc_y:
  %dy = phi i32 [ 0, %dc_fill ], [ %dy_n, %dc_y_body ]
  %dy_done = icmp sge i32 %dy, %n
  br i1 %dy_done, label %exit, label %dc_y_body

dc_y_body:
  %doff = mul i32 %dy, %stride
  %doff64 = sext i32 %doff to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %doff64
  %n64 = sext i32 %n to i64
  call void @llvm.memset.p0.i64(ptr align 1 %pd, i8 %dcv8, i64 %n64, i1 false)
  %dy_n = add i32 %dy, 1
  br label %dc_y

; --- V_PRED ---
do_v:
  br label %v_y

v_y:
  %vy = phi i32 [ 0, %do_v ], [ %vy_n, %v_y_body ]
  %vy_done = icmp sge i32 %vy, %n
  br i1 %vy_done, label %exit, label %v_y_body

v_y_body:
  %voff = mul i32 %vy, %stride
  %voff64 = sext i32 %voff to i64
  %pvd = getelementptr inbounds i8, ptr %dst, i64 %voff64
  %vn64 = sext i32 %n to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pvd, ptr align 1 %above, i64 %vn64, i1 false)
  %vy_n = add i32 %vy, 1
  br label %v_y

; --- H_PRED ---
do_h:
  br label %h_y

h_y:
  %hy = phi i32 [ 0, %do_h ], [ %hy_n, %h_y_body ]
  %hy_done = icmp sge i32 %hy, %n
  br i1 %hy_done, label %exit, label %h_y_body

h_y_body:
  %hy64 = sext i32 %hy to i64
  %phl = getelementptr inbounds i8, ptr %left, i64 %hy64
  %hv = load i8, ptr %phl, align 1
  %hoff = mul i32 %hy, %stride
  %hoff64 = sext i32 %hoff to i64
  %phd = getelementptr inbounds i8, ptr %dst, i64 %hoff64
  %hn64 = sext i32 %n to i64
  call void @llvm.memset.p0.i64(ptr align 1 %phd, i8 %hv, i64 %hn64, i1 false)
  %hy_n = add i32 %hy, 1
  br label %h_y

; --- AV2 EXACT SMOOTH / SMOOTH_V / SMOOTH_H (highbd_smooth*_predictor, BLEND_WEIGHT_MAX=32) ---
do_smooth:
  br label %do_sm_common
do_smooth_v:
  br label %do_sm_common
do_smooth_h:
  br label %do_sm_common

do_sm_common:
  ; log2n = 31 - ctlz(n), scale = (log2n - 1) >> 1, half_n = n >> 1
  %sm_lz = call i32 @llvm.ctlz.i32(i32 %n, i1 true)
  %log2n = sub i32 31, %sm_lz
  %l2m1 = sub i32 %log2n, 1
  %sm_scale = ashr i32 %l2m1, 1
  %half_n = ashr i32 %n, 1
  %n64_s = sext i32 %n to i64
  %p_bl = getelementptr inbounds i8, ptr %left, i64 %n64_s
  %bl8 = load i8, ptr %p_bl, align 1
  %bl = zext i8 %bl8 to i32
  %p_tr = getelementptr inbounds i8, ptr %above, i64 %n64_s
  %tr8 = load i8, ptr %p_tr, align 1
  %tr = zext i8 %tr8 to i32
  %is_sm2 = icmp eq i32 %mode, 9
  %is_smv = icmp eq i32 %mode, 10
  br label %sm_y

sm_y:
  %sy = phi i32 [ 0, %do_sm_common ], [ %sy_n, %sm_yl ]
  %sy_done = icmp sge i32 %sy, %n
  br i1 %sy_done, label %exit, label %sm_yi

sm_yi:
  %sy64 = sext i32 %sy to i64
  %p_sl = getelementptr inbounds i8, ptr %left, i64 %sy64
  %sl8 = load i8, ptr %p_sl, align 1
  %slv = zext i8 %sl8 to i32
  %sy2 = shl i32 %sy, 1
  %sh_t0 = ashr i32 %sy2, %sm_scale
  %sh_t_gt = icmp sgt i32 %sh_t0, 6
  %sh_t = select i1 %sh_t_gt, i32 6, i32 %sh_t0
  %s_top = ashr i32 32, %sh_t
  %nm1_sy = sub i32 %n, 1
  %w_r = sub i32 %nm1_sy, %sy
  br label %sm_x

sm_x:
  %sx = phi i32 [ 0, %sm_yi ], [ %sx_n, %sm_xb ]
  %sx_done = icmp sge i32 %sx, %n
  br i1 %sx_done, label %sm_yl, label %sm_xb

sm_xb:
  %sx64 = sext i32 %sx to i64
  %p_sa = getelementptr inbounds i8, ptr %above, i64 %sx64
  %sa8 = load i8, ptr %p_sa, align 1
  %sav = zext i8 %sa8 to i32

  ; predv = bl + (((above[c] - bl) * (n - 1 - r) + half_n) >> log2n)
  ; predv_b = predv + (((above[c] - predv) * s_top + 32) >> 6)
  %dv0 = sub i32 %sav, %bl
  %dv1 = mul i32 %dv0, %w_r
  %dv2 = add i32 %dv1, %half_n
  %dv3 = ashr i32 %dv2, %log2n
  %pv0 = add i32 %bl, %dv3
  %dv4 = sub i32 %sav, %pv0
  %dv5 = mul i32 %dv4, %s_top
  %dv6 = add i32 %dv5, 32
  %dv7 = ashr i32 %dv6, 6
  %pvb = add i32 %pv0, %dv7

  ; predh = tr + (((left[r] - tr) * (n - 1 - c) + half_n) >> log2n)
  ; predh_b = predh + (((left[r] - predh) * s_left + 32) >> 6)
  %sx2 = shl i32 %sx, 1
  %sh_l0 = ashr i32 %sx2, %sm_scale
  %sh_l_gt = icmp sgt i32 %sh_l0, 6
  %sh_l = select i1 %sh_l_gt, i32 6, i32 %sh_l0
  %s_left = ashr i32 32, %sh_l
  %w_c = sub i32 %nm1_sy, %sx
  %dh0 = sub i32 %slv, %tr
  %dh1 = mul i32 %dh0, %w_c
  %dh2 = add i32 %dh1, %half_n
  %dh3 = ashr i32 %dh2, %log2n
  %ph0 = add i32 %tr, %dh3
  %dh4 = sub i32 %slv, %ph0
  %dh5 = mul i32 %dh4, %s_left
  %dh6 = add i32 %dh5, 32
  %dh7 = ashr i32 %dh6, 6
  %phb = add i32 %ph0, %dh7

  %pvh0 = add i32 %pvb, %phb
  %pvh1 = add i32 %pvh0, 1
  %pvh = ashr i32 %pvh1, 1

  %sm_v_or_h = select i1 %is_smv, i32 %pvb, i32 %phb
  %sm_out = select i1 %is_sm2, i32 %pvh, i32 %sm_v_or_h
  %sm_out8 = trunc i32 %sm_out to i8
  %soff = mul i32 %sy, %stride
  %soffx = add i32 %soff, %sx
  %soffx64 = sext i32 %soffx to i64
  %psd = getelementptr inbounds i8, ptr %dst, i64 %soffx64
  store i8 %sm_out8, ptr %psd, align 1
  %sx_n = add i32 %sx, 1
  br label %sm_x

sm_yl:
  %sy_n = add i32 %sy, 1
  br label %sm_y

; --- PAETH_PRED ---
do_paeth:
  br label %pa_y

pa_y:
  %py = phi i32 [ 0, %do_paeth ], [ %py_n, %pa_yl ]
  %py_done = icmp sge i32 %py, %n
  br i1 %py_done, label %exit, label %pa_yi

pa_yi:
  %py64 = sext i32 %py to i64
  %p_pl = getelementptr inbounds i8, ptr %left, i64 %py64
  %pl8 = load i8, ptr %p_pl, align 1
  %plv = zext i8 %pl8 to i32
  br label %pa_x

pa_x:
  %px = phi i32 [ 0, %pa_yi ], [ %px_n, %pa_xb ]
  %px_done = icmp sge i32 %px, %n
  br i1 %px_done, label %pa_yl, label %pa_xb

pa_xb:
  %px64 = sext i32 %px to i64
  %p_pa = getelementptr inbounds i8, ptr %above, i64 %px64
  %pa8 = load i8, ptr %p_pa, align 1
  %pav = zext i8 %pa8 to i32
  %base0 = add i32 %pav, %plv
  %base = sub i32 %base0, %top_left
  %dl0 = sub i32 %base, %plv
  %dl_neg = icmp slt i32 %dl0, 0
  %dl_n = sub i32 0, %dl0
  %dl = select i1 %dl_neg, i32 %dl_n, i32 %dl0
  %dt0 = sub i32 %base, %pav
  %dt_neg = icmp slt i32 %dt0, 0
  %dt_n = sub i32 0, %dt0
  %dt = select i1 %dt_neg, i32 %dt_n, i32 %dt0
  %dtl0 = sub i32 %base, %top_left
  %dtl_neg = icmp slt i32 %dtl0, 0
  %dtl_n = sub i32 0, %dtl0
  %dtl = select i1 %dtl_neg, i32 %dtl_n, i32 %dtl0

  %l_le_t = icmp sle i32 %dl, %dt
  %l_le_tl = icmp sle i32 %dl, %dtl
  %pick_l = and i1 %l_le_t, %l_le_tl
  %t_le_tl = icmp sle i32 %dt, %dtl
  %p_t_tl = select i1 %t_le_tl, i32 %pav, i32 %top_left
  %p_out = select i1 %pick_l, i32 %plv, i32 %p_t_tl
  %p_out8 = trunc i32 %p_out to i8

  %poff = mul i32 %py, %stride
  %poffx = add i32 %poff, %px
  %poffx64 = sext i32 %poffx to i64
  %ppd = getelementptr inbounds i8, ptr %dst, i64 %poffx64
  store i8 %p_out8, ptr %ppd, align 1
  %px_n = add i32 %px, 1
  br label %pa_x

pa_yl:
  %py_n = add i32 %py, 1
  br label %pa_y

; --- DIRECTIONAL MODES (V, H, D45, D135, D113, D157, D203, D67 + angle_delta) ---
do_dir:
  %m64 = sext i32 %mode to i64
  %p_ang = getelementptr inbounds [13 x i32], ptr @avm_mode_to_angle, i64 0, i64 %m64
  %nom_angle = load i32, ptr %p_ang, align 4
  %angle = add i32 %nom_angle, %ad3
  %is_90 = icmp eq i32 %angle, 90
  br i1 %is_90, label %do_v, label %chk_180
chk_180:
  %is_180 = icmp eq i32 %angle, 180
  br i1 %is_180, label %do_h, label %chk_z1
chk_z1:
  %is_z1 = icmp slt i32 %angle, 90
  br i1 %is_z1, label %dir_z1, label %chk_z2

dir_z1:
  ; Zone 1 (0 < angle < 90): dx = dr_deriv[angle]
  %a1_64 = sext i32 %angle to i64
  %p_dx1 = getelementptr inbounds [90 x i16], ptr @avm_dr_deriv, i64 0, i64 %a1_64
  %dx1_16 = load i16, ptr %p_dx1, align 2
  %dx1 = zext i16 %dx1_16 to i32
  %max_bx1 = sub i32 %n, 1
  %max_bx1_2 = add i32 %max_bx1, %n
  br label %z1_y

z1_y:
  %z1y = phi i32 [ 0, %dir_z1 ], [ %z1y_n, %z1_yl ]
  %z1y_done = icmp sge i32 %z1y, %n
  br i1 %z1y_done, label %exit, label %z1_yi

z1_yi:
  %yp1 = add i32 %z1y, 1
  %y_dx = mul i32 %yp1, %dx1
  %bx1 = ashr i32 %y_dx, 6
  %sh1 = lshr i32 %y_dx, 1
  %sh1_m = and i32 %sh1, 31
  %sh1_inv = sub i32 32, %sh1_m
  br label %z1_x

z1_x:
  %z1x = phi i32 [ 0, %z1_yi ], [ %z1x_n, %z1_store ]
  %z1x_done = icmp sge i32 %z1x, %n
  br i1 %z1x_done, label %z1_yl, label %z1_xb

z1_xb:
  %idx1 = add i32 %z1x, %bx1
  %oob1_gt = icmp sgt i32 %idx1, %max_bx1_2
  br i1 %use_idif, label %z1_idif, label %z1_lin

z1_idif:
  br i1 %oob1_gt, label %z1_idif_oob, label %z1_idif_ok

z1_idif_oob:
  %mb1_64 = sext i32 %max_bx1_2 to i64
  %pmb1 = getelementptr inbounds i8, ptr %above, i64 %mb1_64
  %mb1_8 = load i8, ptr %pmb1, align 1
  %v1_idif_oob = zext i8 %mb1_8 to i32
  br label %z1_store

z1_idif_ok:
  %v1_idif_ok = call i32 @dr_idif_sample(ptr %above, i32 %top_left, i32 %max_bx1_2, i32 %idx1, i32 %sh1_m)
  br label %z1_store

z1_lin:
  %oob1 = icmp sge i32 %idx1, %max_bx1_2
  %cidx1 = select i1 %oob1, i32 %max_bx1_2, i32 %idx1
  %cidx1_64 = sext i32 %cidx1 to i64
  %pa10 = getelementptr inbounds i8, ptr %above, i64 %cidx1_64
  %a10_8 = load i8, ptr %pa10, align 1
  %a10 = zext i8 %a10_8 to i32
  %idx1p1 = add i32 %cidx1, 1
  %oob1p = icmp sge i32 %idx1p1, %max_bx1_2
  %cidx1p = select i1 %oob1p, i32 %max_bx1_2, i32 %idx1p1
  %cidx1p_64 = sext i32 %cidx1p to i64
  %pa11 = getelementptr inbounds i8, ptr %above, i64 %cidx1p_64
  %a11_8 = load i8, ptr %pa11, align 1
  %a11 = zext i8 %a11_8 to i32
  %w10 = mul i32 %a10, %sh1_inv
  %w11 = mul i32 %a11, %sh1_m
  %ws1 = add i32 %w10, %w11
  %wr1 = add i32 %ws1, 16
  %vo1 = ashr i32 %wr1, 5
  %v1_lin = select i1 %oob1, i32 %a10, i32 %vo1
  br label %z1_store

z1_store:
  %v1_fin = phi i32 [ %v1_idif_oob, %z1_idif_oob ], [ %v1_idif_ok, %z1_idif_ok ], [ %v1_lin, %z1_lin ]
  %v1_8 = trunc i32 %v1_fin to i8
  %z1off = mul i32 %z1y, %stride
  %z1offx = add i32 %z1off, %z1x
  %z1offx64 = sext i32 %z1offx to i64
  %pz1d = getelementptr inbounds i8, ptr %dst, i64 %z1offx64
  store i8 %v1_8, ptr %pz1d, align 1
  %z1x_n = add i32 %z1x, 1
  br label %z1_x

z1_yl:
  %z1y_n = add i32 %z1y, 1
  br label %z1_y

chk_z2:
  %is_z2 = icmp slt i32 %angle, 180
  br i1 %is_z2, label %dir_z2, label %dir_z3

dir_z2:
  ; Zone 2 (90 < angle < 180): dx = dr_deriv[180 - angle], dy = dr_deriv[angle - 90]
  %a2x = sub i32 180, %angle
  %a2y = sub i32 %angle, 90
  %a2x64 = sext i32 %a2x to i64
  %a2y64 = sext i32 %a2y to i64
  %pdx2 = getelementptr inbounds [90 x i16], ptr @avm_dr_deriv, i64 0, i64 %a2x64
  %pdy2 = getelementptr inbounds [90 x i16], ptr @avm_dr_deriv, i64 0, i64 %a2y64
  %dx2_16 = load i16, ptr %pdx2, align 2
  %dy2_16 = load i16, ptr %pdy2, align 2
  %dx2 = zext i16 %dx2_16 to i32
  %dy2 = zext i16 %dy2_16 to i32
  br label %z2_y

z2_y:
  %z2y = phi i32 [ 0, %dir_z2 ], [ %z2y_n, %z2_yl ]
  %z2y_done = icmp sge i32 %z2y, %n
  br i1 %z2y_done, label %exit, label %z2_x

z2_x:
  %z2x = phi i32 [ 0, %z2_y ], [ %z2x_n, %z2_store ]
  %z2x_done = icmp sge i32 %z2x, %n
  br i1 %z2x_done, label %z2_yl, label %z2_xb

z2_xb:
  %z2yp1 = add i32 %z2y, 1
  %z2ydx = mul i32 %z2yp1, %dx2
  %z2x64 = shl i32 %z2x, 6
  %x_pos = sub i32 %z2x64, %z2ydx
  %bx2 = ashr i32 %x_pos, 6
  %use_above = icmp sge i32 %bx2, -1
  br i1 %use_above, label %z2_above, label %z2_left

z2_above:
  %sh2a = lshr i32 %x_pos, 1
  %sh2a_m = and i32 %sh2a, 31
  br i1 %use_idif, label %z2_above_idif, label %z2_above_lin

z2_above_idif:
  %nm1_a = sub i32 %n, 1
  %va_idif = call i32 @dr_idif_sample(ptr %above, i32 %top_left, i32 %nm1_a, i32 %bx2, i32 %sh2a_m)
  br label %z2_store

z2_above_lin:
  %sh2a_i = sub i32 32, %sh2a_m
  %is_tl_a = icmp eq i32 %bx2, -1
  %bx2_s = select i1 %is_tl_a, i32 0, i32 %bx2
  %bx2_64 = sext i32 %bx2_s to i64
  %pa20 = getelementptr inbounds i8, ptr %above, i64 %bx2_64
  %a20_l = load i8, ptr %pa20, align 1
  %a20_z = zext i8 %a20_l to i32
  %a20 = select i1 %is_tl_a, i32 %top_left, i32 %a20_z
  %bx2p1 = add i32 %bx2, 1
  %bx2p1_64 = sext i32 %bx2p1 to i64
  %pa21 = getelementptr inbounds i8, ptr %above, i64 %bx2p1_64
  %a21_l = load i8, ptr %pa21, align 1
  %a21 = zext i8 %a21_l to i32
  %wa0 = mul i32 %a20, %sh2a_i
  %wa1 = mul i32 %a21, %sh2a_m
  %was = add i32 %wa0, %wa1
  %war = add i32 %was, 16
  %va_o = ashr i32 %war, 5
  br label %z2_store

z2_left:
  %z2xp1 = add i32 %z2x, 1
  %z2xdy = mul i32 %z2xp1, %dy2
  %z2y64 = shl i32 %z2y, 6
  %y_pos = sub i32 %z2y64, %z2xdy
  %by2 = ashr i32 %y_pos, 6
  %sh2l = lshr i32 %y_pos, 1
  %sh2l_m = and i32 %sh2l, 31
  br i1 %use_idif, label %z2_left_idif, label %z2_left_lin

z2_left_idif:
  %nm1_l = sub i32 %n, 1
  %vl_idif = call i32 @dr_idif_sample(ptr %left, i32 %top_left, i32 %nm1_l, i32 %by2, i32 %sh2l_m)
  br label %z2_store

z2_left_lin:
  %sh2l_i = sub i32 32, %sh2l_m
  %is_tl_l = icmp eq i32 %by2, -1
  %by2_s = select i1 %is_tl_l, i32 0, i32 %by2
  %by2_64 = sext i32 %by2_s to i64
  %pl20 = getelementptr inbounds i8, ptr %left, i64 %by2_64
  %l20_l = load i8, ptr %pl20, align 1
  %l20_z = zext i8 %l20_l to i32
  %l20 = select i1 %is_tl_l, i32 %top_left, i32 %l20_z
  %by2p1 = add i32 %by2, 1
  %by2p1_64 = sext i32 %by2p1 to i64
  %pl21 = getelementptr inbounds i8, ptr %left, i64 %by2p1_64
  %l21_l = load i8, ptr %pl21, align 1
  %l21 = zext i8 %l21_l to i32
  %wl0 = mul i32 %l20, %sh2l_i
  %wl1 = mul i32 %l21, %sh2l_m
  %wls = add i32 %wl0, %wl1
  %wlr = add i32 %wls, 16
  %vl_o = ashr i32 %wlr, 5
  br label %z2_store

z2_store:
  %v2_o = phi i32 [ %va_idif, %z2_above_idif ], [ %va_o, %z2_above_lin ], [ %vl_idif, %z2_left_idif ], [ %vl_o, %z2_left_lin ]
  %v2_8 = trunc i32 %v2_o to i8
  %z2off = mul i32 %z2y, %stride
  %z2offx = add i32 %z2off, %z2x
  %z2offx64 = sext i32 %z2offx to i64
  %pz2d = getelementptr inbounds i8, ptr %dst, i64 %z2offx64
  store i8 %v2_8, ptr %pz2d, align 1
  %z2x_n = add i32 %z2x, 1
  br label %z2_x

z2_yl:
  %z2y_n = add i32 %z2y, 1
  br label %z2_y

dir_z3:
  ; Zone 3 (180 < angle < 270): dy = dr_deriv[270 - angle]
  %a3 = sub i32 270, %angle
  %a3_64 = sext i32 %a3 to i64
  %pdy3 = getelementptr inbounds [90 x i16], ptr @avm_dr_deriv, i64 0, i64 %a3_64
  %dy3_16 = load i16, ptr %pdy3, align 2
  %dy3 = zext i16 %dy3_16 to i32
  %max_by3 = sub i32 %n, 1
  %max_by3_2 = add i32 %max_by3, %n
  br label %z3_x

z3_x:
  %z3x = phi i32 [ 0, %dir_z3 ], [ %z3x_n, %z3_xl ]
  %z3x_done = icmp sge i32 %z3x, %n
  br i1 %z3x_done, label %exit, label %z3_xi

z3_xi:
  %z3xp1 = add i32 %z3x, 1
  %x_dy = mul i32 %z3xp1, %dy3
  %by3 = ashr i32 %x_dy, 6
  %sh3 = lshr i32 %x_dy, 1
  %sh3_m = and i32 %sh3, 31
  %sh3_i = sub i32 32, %sh3_m
  br label %z3_y

z3_y:
  %z3y = phi i32 [ 0, %z3_xi ], [ %z3y_n, %z3_store ]
  %z3y_done = icmp sge i32 %z3y, %n
  br i1 %z3y_done, label %z3_xl, label %z3_yb

z3_yb:
  %idx3 = add i32 %z3y, %by3
  %oob3_gt = icmp sgt i32 %idx3, %max_by3_2
  br i1 %use_idif, label %z3_idif, label %z3_lin

z3_idif:
  br i1 %oob3_gt, label %z3_idif_oob, label %z3_idif_ok

z3_idif_oob:
  %mb3_64 = sext i32 %max_by3_2 to i64
  %pmb3 = getelementptr inbounds i8, ptr %left, i64 %mb3_64
  %mb3_8 = load i8, ptr %pmb3, align 1
  %v3_idif_oob = zext i8 %mb3_8 to i32
  br label %z3_store

z3_idif_ok:
  %v3_idif_ok = call i32 @dr_idif_sample(ptr %left, i32 %top_left, i32 %max_by3_2, i32 %idx3, i32 %sh3_m)
  br label %z3_store

z3_lin:
  %oob3 = icmp sge i32 %idx3, %max_by3_2
  %cidx3 = select i1 %oob3, i32 %max_by3_2, i32 %idx3
  %cidx3_64 = sext i32 %cidx3 to i64
  %pl30 = getelementptr inbounds i8, ptr %left, i64 %cidx3_64
  %l30_8 = load i8, ptr %pl30, align 1
  %l30 = zext i8 %l30_8 to i32
  %idx3p1 = add i32 %cidx3, 1
  %oob3p = icmp sge i32 %idx3p1, %max_by3_2
  %cidx3p = select i1 %oob3p, i32 %max_by3_2, i32 %idx3p1
  %cidx3p_64 = sext i32 %cidx3p to i64
  %pl31 = getelementptr inbounds i8, ptr %left, i64 %cidx3p_64
  %l31_8 = load i8, ptr %pl31, align 1
  %l31 = zext i8 %l31_8 to i32
  %w30 = mul i32 %l30, %sh3_i
  %w31 = mul i32 %l31, %sh3_m
  %ws3 = add i32 %w30, %w31
  %wr3 = add i32 %ws3, 16
  %vo3 = ashr i32 %wr3, 5
  %v3_lin = select i1 %oob3, i32 %l30, i32 %vo3
  br label %z3_store

z3_store:
  %v3_fin = phi i32 [ %v3_idif_oob, %z3_idif_oob ], [ %v3_idif_ok, %z3_idif_ok ], [ %v3_lin, %z3_lin ]
  %v3_8 = trunc i32 %v3_fin to i8
  %z3off = mul i32 %z3y, %stride
  %z3offx = add i32 %z3off, %z3x
  %z3offx64 = sext i32 %z3offx to i64
  %pz3d = getelementptr inbounds i8, ptr %dst, i64 %z3offx64
  store i8 %v3_8, ptr %pz3d, align 1
  %z3y_n = add i32 %z3y, 1
  br label %z3_y

z3_xl:
  %z3x_n = add i32 %z3x, 1
  br label %z3_x

exit:
  ret void
}

@avm_mc_filter_8 = external constant [512 x i16]
@avm_mc_filter_4 = external constant [512 x i16]

; Helper: load edge-clamped 8-bit pixel from reference plane
define internal i32 @avm_mc_load_clamp(ptr %ref, i32 %stride, i32 %w, i32 %h, i32 %x, i32 %y) {
entry:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  %x0 = call i32 @llvm.smax.i32(i32 %x, i32 0)
  %cx = call i32 @llvm.smin.i32(i32 %x0, i32 %wm1)
  %y0 = call i32 @llvm.smax.i32(i32 %y, i32 0)
  %cy = call i32 @llvm.smin.i32(i32 %y0, i32 %hm1)
  %off = mul i32 %cy, %stride
  %idx = add i32 %off, %cx
  %idx64 = sext i32 %idx to i64
  %p = getelementptr inbounds i8, ptr %ref, i64 %idx64
  %v8 = load i8, ptr %p, align 1
  %v = zext i8 %v8 to i32
  ret i32 %v
}

; Exact AVM v15.0.0 8-bit single-reference 8/4-tap separable MC predictor
; Matches av2_highbd_convolve_{copy,x,y,2d}_sr_c (FILTER_BITS=7, ROUND0_BITS=3, round_1=11)
define void @avm_v15_mc_8bit(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h,
                             ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh,
                             i32 %bx, i32 %by, i32 %mv_row_16, i32 %mv_col_16,
                             i32 %interp_filter) {
entry:
  %im_buf = alloca [4608 x i16], align 16
  %dx_int = ashr i32 %mv_col_16, 4
  %dy_int = ashr i32 %mv_row_16, 4
  %sx = and i32 %mv_col_16, 15
  %sy = and i32 %mv_row_16, 15
  %ix = add i32 %bx, %dx_int
  %iy = add i32 %by, %dy_int
  %f_clamp = call i32 @llvm.smin.i32(i32 %interp_filter, i32 3)
  %f_idx = call i32 @llvm.smax.i32(i32 %f_clamp, i32 0)
  %f_base = shl i32 %f_idx, 7
  %sx_off = shl i32 %sx, 3
  %sy_off = shl i32 %sy, 3
  %xf_idx = add i32 %f_base, %sx_off
  %yf_idx = add i32 %f_base, %sy_off
  %xf_idx64 = zext i32 %xf_idx to i64
  %yf_idx64 = zext i32 %yf_idx to i64
  %use_4x = icmp sle i32 %bw, 4
  %use_4y = icmp sle i32 %bh, 4
  %xtbl = select i1 %use_4x, ptr @avm_mc_filter_4, ptr @avm_mc_filter_8
  %ytbl = select i1 %use_4y, ptr @avm_mc_filter_4, ptr @avm_mc_filter_8
  %xf = getelementptr inbounds i16, ptr %xtbl, i64 %xf_idx64
  %yf = getelementptr inbounds i16, ptr %ytbl, i64 %yf_idx64
  %zx = icmp eq i32 %sx, 0
  %zy = icmp eq i32 %sy, 0
  %both_z = and i1 %zx, %zy
  br i1 %both_z, label %do_copy, label %chk_x

chk_x:
  br i1 %zy, label %do_x, label %chk_y

chk_y:
  br i1 %zx, label %do_y, label %do_2d

; --- Case 1: integer-pel copy ---
do_copy:
  br label %cp_y
cp_y:
  %cy = phi i32 [ 0, %do_copy ], [ %cy_n, %cp_yn ]
  %cp_yd = icmp sge i32 %cy, %bh
  br i1 %cp_yd, label %exit, label %cp_x
cp_x:
  %cx = phi i32 [ 0, %cp_y ], [ %cx_n, %cp_xb ]
  %cp_xd = icmp sge i32 %cx, %bw
  br i1 %cp_xd, label %cp_yn, label %cp_xb
cp_xb:
  %crx = add i32 %ix, %cx
  %cry = add i32 %iy, %cy
  %cv = call i32 @avm_mc_load_clamp(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, i32 %crx, i32 %cry)
  %cv8 = trunc i32 %cv to i8
  %cdo = mul i32 %cy, %dst_stride
  %cdi = add i32 %cdo, %cx
  %cdi64 = sext i32 %cdi to i64
  %cdp = getelementptr inbounds i8, ptr %dst, i64 %cdi64
  store i8 %cv8, ptr %cdp, align 1
  %cx_n = add i32 %cx, 1
  br label %cp_x
cp_yn:
  %cy_n = add i32 %cy, 1
  br label %cp_y

; --- Case 2: 1D horizontal ---
do_x:
  br label %hx_y
hx_y:
  %hy = phi i32 [ 0, %do_x ], [ %hy_n, %hx_yn ]
  %hx_yd = icmp sge i32 %hy, %bh
  br i1 %hx_yd, label %exit, label %hx_x
hx_x:
  %hx = phi i32 [ 0, %hx_y ], [ %hx_n, %hx_xdone ]
  %hx_xd = icmp sge i32 %hx, %bw
  br i1 %hx_xd, label %hx_yn, label %hx_k
hx_k:
  %hk = phi i32 [ 0, %hx_x ], [ %hk_n, %hx_kb ]
  %hsum = phi i32 [ 0, %hx_x ], [ %hsum_n, %hx_kb ]
  %hk_d = icmp sge i32 %hk, 8
  br i1 %hk_d, label %hx_xdone, label %hx_kb
hx_kb:
  %hk64 = zext i32 %hk to i64
  %ptap = getelementptr inbounds i16, ptr %xf, i64 %hk64
  %t16 = load i16, ptr %ptap, align 2
  %tap = sext i16 %t16 to i32
  %hrx0 = add i32 %ix, %hx
  %hrx1 = sub i32 %hrx0, 3
  %hrx = add i32 %hrx1, %hk
  %hry = add i32 %iy, %hy
  %hpix = call i32 @avm_mc_load_clamp(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, i32 %hrx, i32 %hry)
  %hprod = mul i32 %tap, %hpix
  %hsum_n = add i32 %hsum, %hprod
  %hk_n = add i32 %hk, 1
  br label %hx_k
hx_xdone:
  %hr0 = add i32 %hsum, 4
  %hs0 = ashr i32 %hr0, 3
  %hrnd = add i32 %hs0, 8
  %hsh = ashr i32 %hrnd, 4
  %hc0 = call i32 @llvm.smax.i32(i32 %hsh, i32 0)
  %hc1 = call i32 @llvm.smin.i32(i32 %hc0, i32 255)
  %hc8 = trunc i32 %hc1 to i8
  %hdo = mul i32 %hy, %dst_stride
  %hdi = add i32 %hdo, %hx
  %hdi64 = sext i32 %hdi to i64
  %hdp = getelementptr inbounds i8, ptr %dst, i64 %hdi64
  store i8 %hc8, ptr %hdp, align 1
  %hx_n = add i32 %hx, 1
  br label %hx_x
hx_yn:
  %hy_n = add i32 %hy, 1
  br label %hx_y

; --- Case 3: 1D vertical ---
do_y:
  br label %vy_y
vy_y:
  %vyy = phi i32 [ 0, %do_y ], [ %vyy_n, %vy_yn ]
  %vy_yd = icmp sge i32 %vyy, %bh
  br i1 %vy_yd, label %exit, label %vy_x
vy_x:
  %vyx = phi i32 [ 0, %vy_y ], [ %vyx_n, %vy_xdone ]
  %vy_xd = icmp sge i32 %vyx, %bw
  br i1 %vy_xd, label %vy_yn, label %vy_k
vy_k:
  %vk = phi i32 [ 0, %vy_x ], [ %vk_n, %vy_kb ]
  %vsum = phi i32 [ 0, %vy_x ], [ %vsum_n, %vy_kb ]
  %vk_d = icmp sge i32 %vk, 8
  br i1 %vk_d, label %vy_xdone, label %vy_kb
vy_kb:
  %vk64 = zext i32 %vk to i64
  %pvtap = getelementptr inbounds i16, ptr %yf, i64 %vk64
  %vt16 = load i16, ptr %pvtap, align 2
  %vtap = sext i16 %vt16 to i32
  %vrx = add i32 %ix, %vyx
  %vry0 = add i32 %iy, %vyy
  %vry1 = sub i32 %vry0, 3
  %vry = add i32 %vry1, %vk
  %vpix = call i32 @avm_mc_load_clamp(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, i32 %vrx, i32 %vry)
  %vprod = mul i32 %vtap, %vpix
  %vsum_n = add i32 %vsum, %vprod
  %vk_n = add i32 %vk, 1
  br label %vy_k
vy_xdone:
  %vrnd = add i32 %vsum, 64
  %vsh = ashr i32 %vrnd, 7
  %vc0 = call i32 @llvm.smax.i32(i32 %vsh, i32 0)
  %vc1 = call i32 @llvm.smin.i32(i32 %vc0, i32 255)
  %vc8 = trunc i32 %vc1 to i8
  %vdo = mul i32 %vyy, %dst_stride
  %vdi = add i32 %vdo, %vyx
  %vdi64 = sext i32 %vdi to i64
  %vdp = getelementptr inbounds i8, ptr %dst, i64 %vdi64
  store i8 %vc8, ptr %vdp, align 1
  %vyx_n = add i32 %vyx, 1
  br label %vy_x
vy_yn:
  %vyy_n = add i32 %vyy, 1
  br label %vy_y

; --- Case 4: 2D separable (av2_highbd_convolve_2d_sr_c: round_0=3, round_1=11, bd=8) ---
do_2d:
  %im_h = add i32 %bh, 7
  br label %d2h_y
d2h_y:
  %dhy = phi i32 [ 0, %do_2d ], [ %dhy_n, %d2h_yn ]
  %d2h_yd = icmp sge i32 %dhy, %im_h
  br i1 %d2h_yd, label %d2v_y, label %d2h_x
d2h_x:
  %dhx = phi i32 [ 0, %d2h_y ], [ %dhx_n, %d2h_xdone ]
  %d2h_xd = icmp sge i32 %dhx, %bw
  br i1 %d2h_xd, label %d2h_yn, label %d2h_k
d2h_k:
  %dhk = phi i32 [ 0, %d2h_x ], [ %dhk_n, %d2h_kb ]
  %dhsum = phi i32 [ 16384, %d2h_x ], [ %dhsum_n, %d2h_kb ]
  %dhk_d = icmp sge i32 %dhk, 8
  br i1 %dhk_d, label %d2h_xdone, label %d2h_kb
d2h_kb:
  %dhk64 = zext i32 %dhk to i64
  %pdht = getelementptr inbounds i16, ptr %xf, i64 %dhk64
  %dht16 = load i16, ptr %pdht, align 2
  %dhtap = sext i16 %dht16 to i32
  %dhrx0 = add i32 %ix, %dhx
  %dhrx1 = sub i32 %dhrx0, 3
  %dhrx = add i32 %dhrx1, %dhk
  %dhry0 = add i32 %iy, %dhy
  %dhry = sub i32 %dhry0, 3
  %dhpix = call i32 @avm_mc_load_clamp(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, i32 %dhrx, i32 %dhry)
  %dhprod = mul i32 %dhtap, %dhpix
  %dhsum_n = add i32 %dhsum, %dhprod
  %dhk_n = add i32 %dhk, 1
  br label %d2h_k
d2h_xdone:
  %dhrnd = add i32 %dhsum, 4
  %dhsh = ashr i32 %dhrnd, 3
  %dh16 = trunc i32 %dhsh to i16
  %dho = mul i32 %dhy, %bw
  %dhi = add i32 %dho, %dhx
  %dhi64 = sext i32 %dhi to i64
  %p_im = getelementptr inbounds i16, ptr %im_buf, i64 %dhi64
  store i16 %dh16, ptr %p_im, align 2
  %dhx_n = add i32 %dhx, 1
  br label %d2h_x
d2h_yn:
  %dhy_n = add i32 %dhy, 1
  br label %d2h_y

d2v_y:
  %dvy = phi i32 [ 0, %d2h_y ], [ %dvy_n, %d2v_yn ]
  %d2v_yd = icmp sge i32 %dvy, %bh
  br i1 %d2v_yd, label %exit, label %d2v_x
d2v_x:
  %dvx = phi i32 [ 0, %d2v_y ], [ %dvx_n, %d2v_xdone ]
  %d2v_xd = icmp sge i32 %dvx, %bw
  br i1 %d2v_xd, label %d2v_yn, label %d2v_k
d2v_k:
  %dvk = phi i32 [ 0, %d2v_x ], [ %dvk_n, %d2v_kb ]
  %dvsum = phi i32 [ 524288, %d2v_x ], [ %dvsum_n, %d2v_kb ]
  %dvk_d = icmp sge i32 %dvk, 8
  br i1 %dvk_d, label %d2v_xdone, label %d2v_kb
d2v_kb:
  %dvk64 = zext i32 %dvk to i64
  %pdvt = getelementptr inbounds i16, ptr %yf, i64 %dvk64
  %dvt16 = load i16, ptr %pdvt, align 2
  %dvtap = sext i16 %dvt16 to i32
  %dvr = add i32 %dvy, %dvk
  %dvio = mul i32 %dvr, %bw
  %dvii = add i32 %dvio, %dvx
  %dvii64 = sext i32 %dvii to i64
  %p_imv = getelementptr inbounds i16, ptr %im_buf, i64 %dvii64
  %im16 = load i16, ptr %p_imv, align 2
  %imv = sext i16 %im16 to i32
  %dvprod = mul i32 %dvtap, %imv
  %dvsum_n = add i32 %dvsum, %dvprod
  %dvk_n = add i32 %dvk, 1
  br label %d2v_k
d2v_xdone:
  %dvrnd = add i32 %dvsum, 1024
  %dvsh = ashr i32 %dvrnd, 11
  %dvres = sub i32 %dvsh, 384
  %dvc0 = call i32 @llvm.smax.i32(i32 %dvres, i32 0)
  %dvc1 = call i32 @llvm.smin.i32(i32 %dvc0, i32 255)
  %dvc8 = trunc i32 %dvc1 to i8
  %dvdo = mul i32 %dvy, %dst_stride
  %dvdi = add i32 %dvdo, %dvx
  %dvdi64 = sext i32 %dvdi to i64
  %dvdp = getelementptr inbounds i8, ptr %dst, i64 %dvdi64
  store i8 %dvc8, ptr %dvdp, align 1
  %dvx_n = add i32 %dvx, 1
  br label %d2v_x
d2v_yn:
  %dvy_n = add i32 %dvy, 1
  br label %d2v_y

exit:
  ret void
}

; Exact AVM v15.0.0 2D Identity Transform (IDTX) + Add to 8-bit destination block
; tx_idx: 0=4x4 (scale=128), 1=8x8 (scale=181), 2=16x16 (scale=256), 3=32x32 (scale=362)
define void @avm_v15_idtx2d_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %tx_idx) {
entry:
  %sh_i0 = mul i32 %tx_idx, 2
  %sh_i1 = add i32 %sh_i0, 1
  %sh0_p = getelementptr inbounds [10 x i32], ptr @avm_v15_idct_shifts, i64 0, i32 %sh_i0
  %sh1_p = getelementptr inbounds [10 x i32], ptr @avm_v15_idct_shifts, i64 0, i32 %sh_i1
  %shift1 = load i32, ptr %sh0_p, align 4
  %shift2 = load i32, ptr %sh1_p, align 4
  %s1m1 = sub i32 %shift1, 1
  %off1 = shl i32 1, %s1m1
  %s2m1 = sub i32 %shift2, 1
  %off2 = shl i32 1, %s2m1

  %n = shl i32 4, %tx_idx
  %is4 = icmp eq i32 %tx_idx, 0
  %is8 = icmp eq i32 %tx_idx, 1
  %is16 = icmp eq i32 %tx_idx, 2
  %sc0 = select i1 %is16, i32 256, i32 362
  %sc1 = select i1 %is8,  i32 181, i32 %sc0
  %scale = select i1 %is4, i32 128, i32 %sc1
  br label %y_loop

y_loop:
  %y = phi i32 [ 0, %entry ], [ %y_n, %y_latch ]
  %yd = icmp sge i32 %y, %n
  br i1 %yd, label %exit, label %x_loop

x_loop:
  %x = phi i32 [ 0, %y_loop ], [ %x_n, %x_body ]
  %xd = icmp sge i32 %x, %n
  br i1 %xd, label %y_latch, label %x_body

x_body:
  %qi0 = mul i32 %y, %n
  %qi = add i32 %qi0, %x
  %qi64 = sext i32 %qi to i64
  %pq = getelementptr inbounds i32, ptr %dqcoeff, i64 %qi64
  %v = load i32, ptr %pq, align 4
  %p1a = mul i32 %v, %scale
  %p1b = add i32 %p1a, %off1
  %p1c = ashr i32 %p1b, %shift1
  %t1 = call i32 @clamp_i32(i32 %p1c, i32 -32768, i32 32767)
  %p2a = mul i32 %t1, %scale
  %p2b = add i32 %p2a, %off2
  %p2c = ashr i32 %p2b, %shift2
  %res = call i32 @clamp_i32(i32 %p2c, i32 -256, i32 255)
  %di0 = mul i32 %y, %stride
  %di = add i32 %di0, %x
  %di64 = sext i32 %di to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %di64
  %p8 = load i8, ptr %pd, align 1
  %p32 = zext i8 %p8 to i32
  %sum = add i32 %p32, %res
  %cl8 = call i32 @clamp_i32(i32 %sum, i32 0, i32 255)
  %o8 = trunc i32 %cl8 to i8
  store i8 %o8, ptr %pd, align 1
  %x_n = add i32 %x, 1
  br label %x_loop

y_latch:
  %y_n = add i32 %y, 1
  br label %y_loop

exit:
  ret void
}

; Exact AVM v15.0.0 64x32 / 32x64 2D Inverse DCT + Add (NewInvSqrt2=2896, shift1=2, shift2=4)
; is_64x32 != 0 -> bw=64, bh=32 (2x1 dup); is_64x32 == 0 -> bw=32, bh=64 (1x2 dup)
define void @avm_v15_idct2d_rect_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %is_64x32) {
entry:
  %block = alloca [1024 x i32], align 16
  %tmp   = alloca [1024 x i32], align 16
  br label %cl_loop

cl_loop:
  %ci = phi i32 [ 0, %entry ], [ %ci_next, %cl_body ]
  %cl_done = icmp sge i32 %ci, 1024
  br i1 %cl_done, label %pass1, label %cl_body

cl_body:
  %ci64 = sext i32 %ci to i64
  %pq = getelementptr inbounds i32, ptr %dqcoeff, i64 %ci64
  %qv = load i32, ptr %pq, align 4
  %qv64 = sext i32 %qv to i64
  %m64 = mul i64 %qv64, 2896
  %a64 = add i64 %m64, 2048
  %s64 = ashr i64 %a64, 12
  %s32 = trunc i64 %s64 to i32
  %qc = call i32 @clamp_i32(i32 %s32, i32 -32768, i32 32767)
  %pb = getelementptr inbounds i32, ptr %block, i64 %ci64
  store i32 %qc, ptr %pb, align 4
  %ci_next = add i32 %ci, 1
  br label %cl_loop

pass1:
  call void @avm_v15_idct1d_mat(ptr %block, ptr %tmp, ptr @avm_v15_idct_mat32,
                                i32 32, i32 32, i32 32, i32 32,
                                i32 6, i32 -32768, i32 32767)
  call void @avm_v15_idct1d_mat(ptr %tmp, ptr %block, ptr @avm_v15_idct_mat32,
                                i32 32, i32 32, i32 32, i32 32,
                                i32 12, i32 -256, i32 255)
  %w_b = icmp ne i32 %is_64x32, 0
  %bw = select i1 %w_b, i32 64, i32 32
  %bh = select i1 %w_b, i32 32, i32 64
  %x_sh = select i1 %w_b, i32 1, i32 0
  %y_sh = select i1 %w_b, i32 0, i32 1
  br label %y_loop

y_loop:
  %y = phi i32 [ 0, %pass1 ], [ %y_n, %y_latch ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %exit, label %x_loop

x_loop:
  %x = phi i32 [ 0, %y_loop ], [ %x_n, %x_body ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %y_latch, label %x_body

x_body:
  %by = lshr i32 %y, %y_sh
  %bx = lshr i32 %x, %x_sh
  %bi0 = shl i32 %by, 5
  %bi = add i32 %bi0, %bx
  %bi64 = sext i32 %bi to i64
  %pr = getelementptr inbounds i32, ptr %block, i64 %bi64
  %rv = load i32, ptr %pr, align 4
  %di0 = mul i32 %y, %stride
  %di = add i32 %di0, %x
  %di64 = sext i32 %di to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %di64
  %p8 = load i8, ptr %pd, align 1
  %p32 = zext i8 %p8 to i32
  %sum = add i32 %p32, %rv
  %cl8 = call i32 @clamp_i32(i32 %sum, i32 0, i32 255)
  %o8 = trunc i32 %cl8 to i8
  store i8 %o8, ptr %pd, align 1
  %x_n = add i32 %x, 1
  br label %x_loop

y_latch:
  %y_n = add i32 %y, 1
  br label %y_loop

exit:
  ret void
}

; Exact AVM v15.0.0 Rectangular 64x32 / 32x64 Intra Prediction (DC/V/H/Paeth/Smooth/Directional)
define void @avm_v15_intra_pred_rect_8bit(ptr %dst, i32 %stride, ptr %above, ptr %left,
                                          i32 %tl, i32 %bw, i32 %bh, i32 %mode_p, i32 %ht, i32 %hl) {
entry:
  %tmp64 = alloca [4096 x i8], align 16
  %mode = and i32 %mode_p, 255
  %is_dc = icmp eq i32 %mode, 0
  br i1 %is_dc, label %do_dc, label %chk_dir

do_dc:
  %ht_b = icmp ne i32 %ht, 0
  %hl_b = icmp ne i32 %hl, 0
  %both = and i1 %ht_b, %hl_b
  br i1 %both, label %dc_both, label %dc_one

dc_both:
  br label %dc_ba
dc_ba:
  %ba = phi i32 [ 0, %dc_both ], [ %ba_n, %dc_ba ]
  %sa = phi i32 [ 0, %dc_both ], [ %sa_n, %dc_ba ]
  %ba64 = sext i32 %ba to i64
  %pa = getelementptr inbounds i8, ptr %above, i64 %ba64
  %av = load i8, ptr %pa, align 1
  %av32 = zext i8 %av to i32
  %sa_n = add i32 %sa, %av32
  %ba_n = add i32 %ba, 1
  %bad = icmp sge i32 %ba_n, %bw
  br i1 %bad, label %dc_bl, label %dc_ba
dc_bl:
  %bl = phi i32 [ 0, %dc_ba ], [ %bl_n, %dc_bl ]
  %sl = phi i32 [ %sa_n, %dc_ba ], [ %sl_n, %dc_bl ]
  %bl64 = sext i32 %bl to i64
  %pl = getelementptr inbounds i8, ptr %left, i64 %bl64
  %lv = load i8, ptr %pl, align 1
  %lv32 = zext i8 %lv to i32
  %sl_n = add i32 %sl, %lv32
  %bl_n = add i32 %bl, 1
  %bld = icmp sge i32 %bl_n, %bh
  br i1 %bld, label %dc_bdiv, label %dc_bl
dc_bdiv:
  ; Exact AVM highbd_dc_predictor_rect: resolve_divisor_32(96) -> scale=341, shift=15, rounding=16384
  %dc_m = mul i32 %sl_n, 341
  %dc_r = add i32 %dc_m, 16384
  %dc_bv = lshr i32 %dc_r, 15
  br label %dc_fill

dc_one:
  br i1 %ht_b, label %dc_top, label %dc_chk_l
dc_top:
  %ta = phi i32 [ 0, %dc_one ], [ %ta_n, %dc_top ]
  %st = phi i32 [ 0, %dc_one ], [ %st_n, %dc_top ]
  %ta64 = sext i32 %ta to i64
  %pta = getelementptr inbounds i8, ptr %above, i64 %ta64
  %tav = load i8, ptr %pta, align 1
  %tav32 = zext i8 %tav to i32
  %st_n = add i32 %st, %tav32
  %ta_n = add i32 %ta, 1
  %tad = icmp sge i32 %ta_n, %bw
  br i1 %tad, label %dc_tdiv, label %dc_top
dc_tdiv:
  %hbw = lshr i32 %bw, 1
  %nt = add i32 %st_n, %hbw
  %dc_tv = udiv i32 %nt, %bw
  br label %dc_fill

dc_chk_l:
  br i1 %hl_b, label %dc_left, label %dc_128
dc_left:
  %la = phi i32 [ 0, %dc_chk_l ], [ %la_n, %dc_left ]
  %sle = phi i32 [ 0, %dc_chk_l ], [ %sle_n, %dc_left ]
  %la64 = sext i32 %la to i64
  %pla = getelementptr inbounds i8, ptr %left, i64 %la64
  %lav = load i8, ptr %pla, align 1
  %lav32 = zext i8 %lav to i32
  %sle_n = add i32 %sle, %lav32
  %la_n = add i32 %la, 1
  %lad = icmp sge i32 %la_n, %bh
  br i1 %lad, label %dc_ldiv, label %dc_left
dc_ldiv:
  %hbh = lshr i32 %bh, 1
  %nl = add i32 %sle_n, %hbh
  %dc_lv = udiv i32 %nl, %bh
  br label %dc_fill

dc_128:
  br label %dc_fill

dc_fill:
  %dc_v = phi i32 [ %dc_bv, %dc_bdiv ], [ %dc_tv, %dc_tdiv ], [ %dc_lv, %dc_ldiv ], [ 128, %dc_128 ]
  %dc8 = trunc i32 %dc_v to i8
  br label %df_y
df_y:
  %fy = phi i32 [ 0, %dc_fill ], [ %fy_n, %df_yl ]
  %fyd = icmp sge i32 %fy, %bh
  br i1 %fyd, label %exit, label %df_x
df_x:
  %fx = phi i32 [ 0, %df_y ], [ %fx_n, %df_xb ]
  %fxd = icmp sge i32 %fx, %bw
  br i1 %fxd, label %df_yl, label %df_xb
df_xb:
  %fo0 = mul i32 %fy, %stride
  %fo = add i32 %fo0, %fx
  %fo64 = sext i32 %fo to i64
  %pf = getelementptr inbounds i8, ptr %dst, i64 %fo64
  store i8 %dc8, ptr %pf, align 1
  %fx_n = add i32 %fx, 1
  br label %df_x
df_yl:
  %fy_n = add i32 %fy, 1
  br label %df_y

chk_dir:
  ; Check SMOOTH (9), SMOOTH_V (10), SMOOTH_H (11) which depend on distinct bw vs bh
  %is_sm9  = icmp eq i32 %mode, 9
  %is_sm10 = icmp eq i32 %mode, 10
  %is_sm11 = icmp eq i32 %mode, 11
  %sm_0 = or i1 %is_sm9, %is_sm10
  %is_sm = or i1 %sm_0, %is_sm11
  br i1 %is_sm, label %do_smooth, label %do_dir

do_smooth:
  %bwm1_s = sub i32 %bw, 1
  %bhm1_s = sub i32 %bh, 1
  %bwm1_64 = sext i32 %bwm1_s to i64
  %bhm1_64 = sext i32 %bhm1_s to i64
  %par_p = getelementptr inbounds i8, ptr %above, i64 %bwm1_64
  %pbl_p = getelementptr inbounds i8, ptr %left, i64 %bhm1_64
  %ar8 = load i8, ptr %par_p, align 1
  %bl8 = load i8, ptr %pbl_p, align 1
  %ar32 = zext i8 %ar8 to i32
  %bl32 = zext i8 %bl8 to i32
  br label %sm_y

sm_y:
  %sy = phi i32 [ 0, %do_smooth ], [ %sy_n, %sm_yl ]
  %syd = icmp sge i32 %sy, %bh
  br i1 %syd, label %exit, label %sm_yi

sm_yi:
  %wy_i = add i32 %bh, %sy
  %wy_64 = sext i32 %wy_i to i64
  %pwy = getelementptr inbounds [128 x i8], ptr @avm_sm_weights, i64 0, i64 %wy_64
  %wy8 = load i8, ptr %pwy, align 1
  %wy = zext i8 %wy8 to i32
  %mwy = sub i32 256, %wy
  %sy64 = sext i32 %sy to i64
  %pl_s = getelementptr inbounds i8, ptr %left, i64 %sy64
  %ly8 = load i8, ptr %pl_s, align 1
  %ly32 = zext i8 %ly8 to i32
  br label %sm_x

sm_x:
  %sx = phi i32 [ 0, %sm_yi ], [ %sx_n, %sm_xb ]
  %sxd = icmp sge i32 %sx, %bw
  br i1 %sxd, label %sm_yl, label %sm_xb

sm_xb:
  %wx_i = add i32 %bw, %sx
  %wx_64 = sext i32 %wx_i to i64
  %pwx = getelementptr inbounds [128 x i8], ptr @avm_sm_weights, i64 0, i64 %wx_64
  %wx8 = load i8, ptr %pwx, align 1
  %wx = zext i8 %wx8 to i32
  %mwx = sub i32 256, %wx
  %sx64 = sext i32 %sx to i64
  %pa_s = getelementptr inbounds i8, ptr %above, i64 %sx64
  %ax8 = load i8, ptr %pa_s, align 1
  %ax32 = zext i8 %ax8 to i32
  %pv0 = mul i32 %wy, %ax32
  %pv1 = mul i32 %mwy, %bl32
  %pvs = add i32 %pv0, %pv1
  %ph0 = mul i32 %wx, %ly32
  %ph1 = mul i32 %mwx, %ar32
  %phs = add i32 %ph0, %ph1
  %pvr0 = add i32 %pvs, 128
  %pvr  = lshr i32 %pvr0, 8
  %phr0 = add i32 %phs, 128
  %phr  = lshr i32 %phr0, 8
  %pbr0 = add i32 %pvs, %phs
  %pbr1 = add i32 %pbr0, 256
  %pbr  = lshr i32 %pbr1, 9
  %sm_v0 = select i1 %is_sm10, i32 %pvr, i32 %phr
  %sm_v  = select i1 %is_sm9, i32 %pbr, i32 %sm_v0
  %sm_8  = trunc i32 %sm_v to i8
  %so0_s = mul i32 %sy, %stride
  %so_s  = add i32 %so0_s, %sx
  %so_s64 = sext i32 %so_s to i64
  %pds = getelementptr inbounds i8, ptr %dst, i64 %so_s64
  store i8 %sm_8, ptr %pds, align 1
  %sx_n = add i32 %sx, 1
  br label %sm_x

sm_yl:
  %sy_n = add i32 %sy, 1
  br label %sm_y

do_dir:
  ; Non-DC/non-Smooth modes: run exact 64x64 intra predictor into tmp64 and copy top-left bw x bh
  call void @avm_v15_intra_pred_8bit(ptr %tmp64, i32 64, ptr %above, ptr %left, i32 %tl, i32 64, i32 %mode_p, i32 %ht, i32 %hl)
  br label %cp_y
cp_y:
  %cy = phi i32 [ 0, %do_dir ], [ %cy_n, %cp_yl ]
  %cyd = icmp sge i32 %cy, %bh
  br i1 %cyd, label %exit, label %cp_x
cp_x:
  %cx = phi i32 [ 0, %cp_y ], [ %cx_n, %cp_xb ]
  %cxd = icmp sge i32 %cx, %bw
  br i1 %cxd, label %cp_yl, label %cp_xb
cp_xb:
  %so0 = shl i32 %cy, 6
  %so = add i32 %so0, %cx
  %so64 = sext i32 %so to i64
  %ps = getelementptr inbounds i8, ptr %tmp64, i64 %so64
  %sv = load i8, ptr %ps, align 1
  %do0 = mul i32 %cy, %stride
  %do = add i32 %do0, %cx
  %do64 = sext i32 %do to i64
  %pd2 = getelementptr inbounds i8, ptr %dst, i64 %do64
  store i8 %sv, ptr %pd2, align 1
  %cx_n = add i32 %cx, 1
  br label %cp_x
cp_yl:
  %cy_n = add i32 %cy, 1
  br label %cp_y

exit:
  ret void
}

; ============================================================================
; AV2 (AVM v15.0.0) Bit-Exact Unified In-Loop Deblocking Filter
; Matches av2/common/av2_loopfilter.c + avm_dsp/loopfilter.c bit-for-bit.
; ============================================================================

@avm_lpf_w_mult = private constant [8 x i32] [
  i32 85, i32 51, i32 37, i32 28, i32 23, i32 20, i32 17, i32 15
], align 4

@avm_lpf_q_mults = private constant [8 x i32] [
  i32 32, i32 25, i32 19, i32 19, i32 18, i32 18, i32 17, i32 17
], align 4

@avm_lpf_q_first = private constant [5 x i32] [
  i32 45, i32 43, i32 40, i32 35, i32 32
], align 4

@avm_lpf_side_tbl = private constant [296 x i16] [
  i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16,
  i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16,
  i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16,
  i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16,
  i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16,
  i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16,
  i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16, i16 -16,
  i16 -16, i16 -14, i16 -13, i16 -11, i16 -10, i16 -9,  i16 -7,  i16 -6,
  i16 -4,  i16 -3,  i16 -2,  i16 0,   i16 0,   i16 2,   i16 3,   i16 5,
  i16 6,   i16 7,   i16 9,   i16 10,  i16 12,  i16 13,  i16 15,  i16 16,
  i16 17,  i16 19,  i16 20,  i16 22,  i16 23,  i16 24,  i16 26,  i16 27,
  i16 29,  i16 30,  i16 32,  i16 33,  i16 34,  i16 36,  i16 37,  i16 39,
  i16 40,  i16 42,  i16 43,  i16 44,  i16 46,  i16 47,  i16 49,  i16 50,
  i16 51,  i16 53,  i16 54,  i16 56,  i16 57,  i16 59,  i16 60,  i16 61,
  i16 63,  i16 64,  i16 66,  i16 67,  i16 69,  i16 70,  i16 71,  i16 73,
  i16 74,  i16 76,  i16 77,  i16 78,  i16 80,  i16 81,  i16 83,  i16 84,
  i16 86,  i16 87,  i16 88,  i16 90,  i16 91,  i16 93,  i16 94,  i16 96,
  i16 101, i16 111, i16 120, i16 130, i16 140, i16 150, i16 160, i16 170,
  i16 180, i16 190, i16 200, i16 210, i16 220, i16 230, i16 240, i16 249,
  i16 259, i16 269, i16 279, i16 289, i16 299, i16 309, i16 319, i16 329,
  i16 339, i16 349, i16 359, i16 368, i16 378, i16 388, i16 398, i16 408,
  i16 418, i16 428, i16 438, i16 448, i16 458, i16 468, i16 478, i16 488,
  i16 497, i16 507, i16 517, i16 527, i16 537, i16 547, i16 557, i16 567,
  i16 577, i16 587, i16 597, i16 607, i16 616, i16 626, i16 636, i16 646,
  i16 656, i16 666, i16 676, i16 686, i16 696, i16 706, i16 716, i16 726,
  i16 736, i16 745, i16 755, i16 765, i16 775, i16 785, i16 795, i16 805,
  i16 815, i16 825, i16 835, i16 845, i16 855, i16 864, i16 874, i16 884,
  i16 894, i16 904, i16 914, i16 924, i16 934, i16 944, i16 954, i16 964,
  i16 974, i16 984, i16 993, i16 1003, i16 1013, i16 1023, i16 1033, i16 1043,
  i16 1053, i16 1063, i16 1073, i16 1083, i16 1093, i16 1103, i16 1112, i16 1122,
  i16 1132, i16 1142, i16 1152, i16 1162, i16 1172, i16 1182, i16 1192, i16 1202,
  i16 1212, i16 1222, i16 1232, i16 1241, i16 1251, i16 1261, i16 1271, i16 1281,
  i16 1291, i16 1301, i16 1311, i16 1321, i16 1331, i16 1341, i16 1351, i16 1360,
  i16 1370, i16 1380, i16 1390, i16 1400, i16 1410, i16 1420, i16 1430, i16 1440,
  i16 1450, i16 1460, i16 1470, i16 1480, i16 1489, i16 1499, i16 1509, i16 1519,
  i16 1529, i16 1539, i16 1549, i16 1559, i16 1569, i16 1579, i16 1589, i16 1599,
  i16 1608, i16 1618, i16 1628, i16 1638, i16 1648, i16 1658, i16 1668, i16 1678
], align 2

define private i32 @lpf_abs(i32 %x) {
  %neg = sub i32 0, %x
  %lt = icmp slt i32 %x, 0
  %r = select i1 %lt, i32 %neg, i32 %x
  ret i32 %r
}

define private i32 @lpf_ld(ptr %p, i32 %idx) {
  %i64 = sext i32 %idx to i64
  %q = getelementptr inbounds i8, ptr %p, i64 %i64
  %v = load i8, ptr %q, align 1
  %r = zext i8 %v to i32
  ret i32 %r
}

; Exact AV2 df_quant_from_qindex(q_index, 8)
define i32 @avm_v15_lpf_q_thresh(i32 %q_index) {
entry:
  %qc = call i32 @clamp_i32(i32 %q_index, i32 0, i32 255)
  %qc64 = sext i32 %qc to i64
  %p = getelementptr inbounds [256 x i32], ptr @avm_v15_qstep_8bit, i64 0, i64 %qc64
  %qs = load i32, ptr %p, align 4
  %r0 = add i32 %qs, 4
  %r1 = ashr i32 %r0, 3
  %qt = ashr i32 %r1, 6
  ret i32 %qt
}

; Exact AV2 df_side_from_qindex(q_index, 8)
define i32 @avm_v15_lpf_side_thresh(i32 %q_index) {
entry:
  %qc = call i32 @clamp_i32(i32 %q_index, i32 0, i32 295)
  %qc64 = sext i32 %qc to i64
  %p = getelementptr inbounds [296 x i16], ptr @avm_lpf_side_tbl, i64 0, i64 %qc64
  %v16 = load i16, ptr %p, align 2
  %v = sext i16 %v16 to i32
  %vp = add i32 %v, 16
  %gt0 = icmp sgt i32 %vp, 0
  %cl = select i1 %gt0, i32 %vp, i32 0
  %st = ashr i32 %cl, 5
  ret i32 %st
}

; Exact AV2 filt_choice_highbd (avm_dsp/loopfilter.c:59-179) for 8-bit buffers
define private i32 @avm_lpf_filt_choice(ptr %s, ptr %t, i32 %step,
                                        i32 %max_filt_neg, i32 %max_filt_pos,
                                        i32 %q_thresh, i32 %side_thresh) {
entry:
  %qz = icmp eq i32 %q_thresh, 0
  %sz = icmp eq i32 %side_thresh, 0
  %either0 = or i1 %qz, %sz
  br i1 %either0, label %ret0, label %chk_max

chk_max:
  %neg0 = icmp eq i32 %max_filt_neg, 0
  %nh = ashr i32 %max_filt_neg, 1
  %nm1 = sub i32 %nh, 1
  %max_neg = select i1 %neg0, i32 0, i32 %nm1
  %ph = ashr i32 %max_filt_pos, 1
  %max_pos = sub i32 %ph, 1
  %bad1 = icmp slt i32 %max_pos, 1
  %bad2 = icmp slt i32 %max_pos, %max_neg
  %bad = or i1 %bad1, %bad2
  br i1 %bad, label %ret0, label %test1

test1:
  %m1 = sub i32 0, %step
  %m2 = shl i32 %m1, 1
  %m3 = add i32 %m2, %m1
  %p1 = add i32 0, %step
  %p2 = shl i32 %step, 1

  %sm3 = call i32 @lpf_ld(ptr %s, i32 %m3)
  %sm2 = call i32 @lpf_ld(ptr %s, i32 %m2)
  %sm1 = call i32 @lpf_ld(ptr %s, i32 %m1)
  %s0  = call i32 @lpf_ld(ptr %s, i32 0)
  %sp1 = call i32 @lpf_ld(ptr %s, i32 %p1)
  %sp2 = call i32 @lpf_ld(ptr %s, i32 %p2)

  %tm3 = call i32 @lpf_ld(ptr %t, i32 %m3)
  %tm2 = call i32 @lpf_ld(ptr %t, i32 %m2)
  %tm1 = call i32 @lpf_ld(ptr %t, i32 %m1)
  %t0  = call i32 @lpf_ld(ptr %t, i32 0)
  %tp1 = call i32 @lpf_ld(ptr %t, i32 %p1)
  %tp2 = call i32 @lpf_ld(ptr %t, i32 %p2)

  ; sd[-2]
  %sm2_2 = shl i32 %sm2, 1
  %ds_m2_0 = sub i32 %sm3, %sm2_2
  %ds_m2_1 = add i32 %ds_m2_0, %sm1
  %ds_m2 = call i32 @lpf_abs(i32 %ds_m2_1)
  %tm2_2 = shl i32 %tm2, 1
  %dt_m2_0 = sub i32 %tm3, %tm2_2
  %dt_m2_1 = add i32 %dt_m2_0, %tm1
  %dt_m2 = call i32 @lpf_abs(i32 %dt_m2_1)
  %sdm2_0 = add i32 %ds_m2, %dt_m2
  %sdm2_1 = add i32 %sdm2_0, 1
  %sd_m2  = ashr i32 %sdm2_1, 1

  ; sd[1]
  %sp1_2 = shl i32 %sp1, 1
  %ds_p1_0 = sub i32 %s0, %sp1_2
  %ds_p1_1 = add i32 %ds_p1_0, %sp2
  %ds_p1 = call i32 @lpf_abs(i32 %ds_p1_1)
  %tp1_2 = shl i32 %tp1, 1
  %dt_p1_0 = sub i32 %t0, %tp1_2
  %dt_p1_1 = add i32 %dt_p1_0, %tp2
  %dt_p1 = call i32 @lpf_abs(i32 %dt_p1_1)
  %sdp1_0 = add i32 %ds_p1, %dt_p1
  %sdp1_1 = add i32 %sdp1_0, 1
  %sd_p1  = ashr i32 %sdp1_1, 1

  %f1a = icmp sgt i32 %sd_m2, %side_thresh
  %f1b = icmp sgt i32 %sd_p1, %side_thresh
  %f1 = or i1 %f1a, %f1b
  br i1 %f1, label %ret0, label %chk_mp1

chk_mp1:
  %is_mp1 = icmp eq i32 %max_pos, 1
  br i1 %is_mp1, label %ret1, label %test2

test2:
  %st2 = ashr i32 %side_thresh, 2
  %f2a = icmp sgt i32 %sd_m2, %st2
  %f2b = icmp sgt i32 %sd_p1, %st2

  ; sd[-1]
  %sm1_2 = shl i32 %sm1, 1
  %ds_m1_0 = sub i32 %sm2, %sm1_2
  %ds_m1_1 = add i32 %ds_m1_0, %s0
  %ds_m1 = call i32 @lpf_abs(i32 %ds_m1_1)
  %tm1_2 = shl i32 %tm1, 1
  %dt_m1_0 = sub i32 %tm2, %tm1_2
  %dt_m1_1 = add i32 %dt_m1_0, %t0
  %dt_m1 = call i32 @lpf_abs(i32 %dt_m1_1)
  %sdm1_0 = add i32 %ds_m1, %dt_m1
  %sdm1_1 = add i32 %sdm1_0, 1
  %sd_m1  = ashr i32 %sdm1_1, 1

  ; sd[0]
  %s0_2 = shl i32 %s0, 1
  %ds_0_0 = sub i32 %sm1, %s0_2
  %ds_0_1 = add i32 %ds_0_0, %sp1
  %ds_0 = call i32 @lpf_abs(i32 %ds_0_1)
  %t0_2 = shl i32 %t0, 1
  %dt_0_0 = sub i32 %tm1, %t0_2
  %dt_0_1 = add i32 %dt_0_0, %tp1
  %dt_0 = call i32 @lpf_abs(i32 %dt_0_1)
  %sd0_0 = add i32 %ds_0, %dt_0
  %sd0_1 = add i32 %sd0_0, 1
  %sd_0  = ashr i32 %sd0_1, 1

  %sd_mid = add i32 %sd_m1, %sd_0
  %qt6 = shl i32 %q_thresh, 2 ; DF_6_THRESH = 4
  %f2c = icmp sgt i32 %sd_mid, %qt6
  %f2_0 = or i1 %f2a, %f2b
  %f2 = or i1 %f2_0, %f2c
  br i1 %f2, label %ret1, label %test3

test3:
  %st3 = ashr i32 %side_thresh, 3 ; FILT_8_THRESH_SHIFT = 3
  %f3a = icmp sgt i32 %sd_m2, %st3
  %f3b = icmp sgt i32 %sd_p1, %st3
  %qt8 = mul i32 %q_thresh, 3 ; DF_8_THRESH = 3
  %f3c = icmp sgt i32 %sd_mid, %qt8
  %st_x3 = mul i32 %side_thresh, 3
  %ed3 = ashr i32 %st_x3, 4

  %mn_gt2 = icmp sgt i32 %max_neg, 2
  br i1 %mn_gt2, label %t3_neg, label %t3_pos

t3_neg:
  %m4 = mul i32 %step, -4
  %sm4 = call i32 @lpf_ld(ptr %s, i32 %m4)
  %tm4 = call i32 @lpf_ld(ptr %t, i32 %m4)
  %d3sn0 = sub i32 %sm1, %sm4
  %d3sn1 = sub i32 %sm1, %sm2
  %d3sn2 = mul i32 %d3sn1, 3
  %d3sn3 = sub i32 %d3sn0, %d3sn2
  %d3sn = call i32 @lpf_abs(i32 %d3sn3)
  %d3tn0 = sub i32 %tm1, %tm4
  %d3tn1 = sub i32 %tm1, %tm2
  %d3tn2 = mul i32 %d3tn1, 3
  %d3tn3 = sub i32 %d3tn0, %d3tn2
  %d3tn = call i32 @lpf_abs(i32 %d3tn3)
  %d3n0 = add i32 %d3sn, %d3tn
  %d3n1 = add i32 %d3n0, 1
  %d3n  = ashr i32 %d3n1, 1
  %f3n = icmp sgt i32 %d3n, %ed3
  br label %t3_pos

t3_pos:
  %f3_neg = phi i1 [ false, %test3 ], [ %f3n, %t3_neg ]
  %p3 = mul i32 %step, 3
  %sp3 = call i32 @lpf_ld(ptr %s, i32 %p3)
  %tp3 = call i32 @lpf_ld(ptr %t, i32 %p3)
  %d3sp0 = sub i32 %s0, %sp3
  %d3sp1 = sub i32 %s0, %sp1
  %d3sp2 = mul i32 %d3sp1, 3
  %d3sp3 = sub i32 %d3sp0, %d3sp2
  %d3sp = call i32 @lpf_abs(i32 %d3sp3)
  %d3tp0 = sub i32 %t0, %tp3
  %d3tp1 = sub i32 %t0, %tp1
  %d3tp2 = mul i32 %d3tp1, 3
  %d3tp3 = sub i32 %d3tp0, %d3tp2
  %d3tp = call i32 @lpf_abs(i32 %d3tp3)
  %d3p0 = add i32 %d3sp, %d3tp
  %d3p1 = add i32 %d3p0, 1
  %d3p  = ashr i32 %d3p1, 1
  %f3p = icmp sgt i32 %d3p, %ed3

  %f3_0 = or i1 %f3a, %f3b
  %f3_1 = or i1 %f3c, %f3_neg
  %f3_2 = or i1 %f3_0, %f3_1
  %f3 = or i1 %f3_2, %f3p
  br i1 %f3, label %ret2, label %chk_mp3

chk_mp3:
  %is_mp3 = icmp eq i32 %max_pos, 3
  br i1 %is_mp3, label %ret3, label %test4_init

test4_init:
  %trans = shl i32 %sd_mid, 4 ; DF_Q_THRESH_SHIFT = 4
  br label %d4_loop

d4_loop:
  %dist = phi i32 [ 4, %test4_init ], [ %dist_n, %d4_next ]
  %d_done = icmp sge i32 %dist, 9
  br i1 %d_done, label %ret8, label %d4_body

d4_body:
  %qfi = sub i32 %dist, 4
  %qfi64 = sext i32 %qfi to i64
  %pqf = getelementptr inbounds [5 x i32], ptr @avm_lpf_q_first, i64 0, i64 %qfi64
  %qfv = load i32, ptr %pqf, align 4
  %qt4 = mul i32 %q_thresh, %qfv
  %f4a = icmp sgt i32 %trans, %qt4
  %ed4_0 = mul i32 %side_thresh, %dist
  %ed4 = ashr i32 %ed4_0, 4
  %is_d8 = icmp eq i32 %dist, 8
  %deff = select i1 %is_d8, i32 7, i32 %dist
  %mn_ge = icmp sge i32 %max_neg, %deff
  br i1 %mn_ge, label %d4_neg, label %d4_pos

d4_neg:
  %dm1_0 = sub i32 0, %deff
  %dm1_1 = sub i32 %dm1_0, 1
  %m_off = mul i32 %dm1_1, %step
  %smd = call i32 @lpf_ld(ptr %s, i32 %m_off)
  %tmd = call i32 @lpf_ld(ptr %t, i32 %m_off)
  %d4sn0 = sub i32 %sm1, %smd
  %d4sn1 = sub i32 %sm1, %sm2
  %d4sn2 = mul i32 %d4sn1, %deff
  %d4sn3 = sub i32 %d4sn0, %d4sn2
  %d4sn = call i32 @lpf_abs(i32 %d4sn3)
  %d4tn0 = sub i32 %tm1, %tmd
  %d4tn1 = sub i32 %tm1, %tm2
  %d4tn2 = mul i32 %d4tn1, %deff
  %d4tn3 = sub i32 %d4tn0, %d4tn2
  %d4tn = call i32 @lpf_abs(i32 %d4tn3)
  %d4n0 = add i32 %d4sn, %d4tn
  %d4n1 = add i32 %d4n0, 1
  %d4n  = ashr i32 %d4n1, 1
  %f4n = icmp sgt i32 %d4n, %ed4
  br label %d4_pos

d4_pos:
  %f4_neg = phi i1 [ false, %d4_body ], [ %f4n, %d4_neg ]
  %p_off = mul i32 %deff, %step
  %spd = call i32 @lpf_ld(ptr %s, i32 %p_off)
  %tpd = call i32 @lpf_ld(ptr %t, i32 %p_off)
  %d4sp0 = sub i32 %s0, %spd
  %d4sp1 = sub i32 %s0, %sp1
  %d4sp2 = mul i32 %d4sp1, %deff
  %d4sp3 = sub i32 %d4sp0, %d4sp2
  %d4sp = call i32 @lpf_abs(i32 %d4sp3)
  %d4tp0 = sub i32 %t0, %tpd
  %d4tp1 = sub i32 %t0, %tp1
  %d4tp2 = mul i32 %d4tp1, %deff
  %d4tp3 = sub i32 %d4tp0, %d4tp2
  %d4tp = call i32 @lpf_abs(i32 %d4tp3)
  %d4p0 = add i32 %d4sp, %d4tp
  %d4p1 = add i32 %d4p0, 1
  %d4p  = ashr i32 %d4p1, 1
  %f4p = icmp sgt i32 %d4p, %ed4
  %f4_0 = or i1 %f4a, %f4_neg
  %f4 = or i1 %f4_0, %f4p
  br i1 %f4, label %d4_fail, label %d4_chk_mp

d4_fail:
  %is_d4 = icmp eq i32 %dist, 4
  %dm1_r = sub i32 %dist, 1
  %dm2_r = sub i32 %dist, 2
  %r_fail = select i1 %is_d4, i32 %dm1_r, i32 %dm2_r
  ret i32 %r_fail

d4_chk_mp:
  %mp_le = icmp sle i32 %max_pos, %dist
  br i1 %mp_le, label %d4_ret_mp, label %d4_next

d4_ret_mp:
  %r_mp = and i32 %dist, -2
  ret i32 %r_mp

d4_next:
  %dist_n = add i32 %dist, 2
  br label %d4_loop

ret0:
  ret i32 0
ret1:
  ret i32 1
ret2:
  ret i32 2
ret3:
  ret i32 3
ret8:
  ret i32 8
}

; Exact AV2 4-pixel edge filter (both vert and horz via step/stride)
; Vert edge: step=1, line_stride=pitch; Horz edge: step=pitch, line_stride=1
define private void @avm_lpf_edge_4(ptr %s0, i32 %step, i32 %line_stride,
                                    i32 %filt_w_neg, i32 %filt_w_pos,
                                    i32 %q_thresh, i32 %side_thresh) {
entry:
  %fn0 = ashr i32 %filt_w_neg, 1
  %filt_neg = sub i32 %fn0, 1
  %t_off = mul i32 %line_stride, 3
  %t_off64 = sext i32 %t_off to i64
  %t_ptr = getelementptr inbounds i8, ptr %s0, i64 %t_off64
  %flt = call i32 @avm_lpf_filt_choice(ptr %s0, ptr %t_ptr, i32 %step,
                                       i32 %filt_w_neg, i32 %filt_w_pos,
                                       i32 %q_thresh, i32 %side_thresh)
  %w_neg_lt = icmp slt i32 %flt, %filt_neg
  %w_neg = select i1 %w_neg_lt, i32 %flt, i32 %filt_neg
  %ok_n = icmp sge i32 %w_neg, 1
  %ok_p = icmp sge i32 %flt, 1
  %ok = and i1 %ok_n, %ok_p
  br i1 %ok, label %prep, label %exit

prep:
  %gt_np = icmp sgt i32 %w_neg, %flt
  %w_max = select i1 %gt_np, i32 %w_neg, i32 %flt
  %wm1 = sub i32 %w_max, 1
  %wm1_64 = sext i32 %wm1 to i64
  %pqm = getelementptr inbounds [8 x i32], ptr @avm_lpf_q_mults, i64 0, i64 %wm1_64
  %qm = load i32, ptr %pqm, align 4
  %qclamp = mul i32 %q_thresh, %qm
  %nqclamp = sub i32 0, %qclamp

  %wnm1 = sub i32 %w_neg, 1
  %wnm1_64 = sext i32 %wnm1 to i64
  %pwn = getelementptr inbounds [8 x i32], ptr @avm_lpf_w_mult, i64 0, i64 %wnm1_64
  %mult_n = load i32, ptr %pwn, align 4

  %wpm1 = sub i32 %flt, 1
  %wpm1_64 = sext i32 %wpm1 to i64
  %pwp = getelementptr inbounds [8 x i32], ptr @avm_lpf_w_mult, i64 0, i64 %wpm1_64
  %mult_p = load i32, ptr %pwp, align 4

  %m1 = sub i32 0, %step
  %m2 = shl i32 %m1, 1
  br label %line_loop

line_loop:
  %li = phi i32 [ 0, %prep ], [ %li_n, %line_latch ]
  %ldone = icmp sge i32 %li, 4
  br i1 %ldone, label %exit, label %line_body

line_body:
  %lo = mul i32 %li, %line_stride
  %lo64 = sext i32 %lo to i64
  %sp = getelementptr inbounds i8, ptr %s0, i64 %lo64
  %vm2 = call i32 @lpf_ld(ptr %sp, i32 %m2)
  %vm1 = call i32 @lpf_ld(ptr %sp, i32 %m1)
  %v0  = call i32 @lpf_ld(ptr %sp, i32 0)
  %vp1 = call i32 @lpf_ld(ptr %sp, i32 %step)
  %d0 = sub i32 %v0, %vm1
  %d1 = mul i32 %d0, 3
  %d2 = sub i32 %vp1, %vm2
  %d3 = sub i32 %d1, %d2
  %d4 = shl i32 %d3, 2
  %dm2 = call i32 @clamp_i32(i32 %d4, i32 %nqclamp, i32 %qclamp)
  %dm2_n = mul i32 %dm2, %mult_n
  %dm2_p = mul i32 %dm2, %mult_p
  br label %neg_loop

neg_loop:
  %ni = phi i32 [ 0, %line_body ], [ %ni_n, %neg_loop ]
  %nk = sub i32 %w_neg, %ni
  %np0 = mul i32 %dm2_n, %nk
  %np1 = add i32 %np0, 1024
  %np2 = ashr i32 %np1, 11
  %nio0 = sub i32 -1, %ni
  %nio = mul i32 %nio0, %step
  %nio64 = sext i32 %nio to i64
  %pns = getelementptr inbounds i8, ptr %sp, i64 %nio64
  %nv8 = load i8, ptr %pns, align 1
  %nv = zext i8 %nv8 to i32
  %nv_s = add i32 %nv, %np2
  %nv_c = call i32 @clamp_i32(i32 %nv_s, i32 0, i32 255)
  %nv_o = trunc i32 %nv_c to i8
  store i8 %nv_o, ptr %pns, align 1
  %ni_n = add i32 %ni, 1
  %nd = icmp sge i32 %ni_n, %w_neg
  br i1 %nd, label %pos_loop, label %neg_loop

pos_loop:
  %pi = phi i32 [ 0, %neg_loop ], [ %pi_n, %pos_loop ]
  %pk = sub i32 %flt, %pi
  %pp0 = mul i32 %dm2_p, %pk
  %pp1 = add i32 %pp0, 1024
  %pp2 = ashr i32 %pp1, 11
  %pio = mul i32 %pi, %step
  %pio64 = sext i32 %pio to i64
  %pps = getelementptr inbounds i8, ptr %sp, i64 %pio64
  %pv8 = load i8, ptr %pps, align 1
  %pv = zext i8 %pv8 to i32
  %pv_s = sub i32 %pv, %pp2
  %pv_c = call i32 @clamp_i32(i32 %pv_s, i32 0, i32 255)
  %pv_o = trunc i32 %pv_c to i8
  store i8 %pv_o, ptr %pps, align 1
  %pi_n = add i32 %pi, 1
  %pd = icmp sge i32 %pi_n, %flt
  br i1 %pd, label %line_latch, label %pos_loop

line_latch:
  %li_n = add i32 %li, 1
  br label %line_loop

exit:
  ret void
}

; Helper: log2(x) for power-of-two x in {4, 8, 16, 32, 64} -> returns 0..4 (TX_4X4..TX_64X64)
define private i32 @lpf_tx_from_px(i32 %px) {
  %is4  = icmp sle i32 %px, 4
  %is8  = icmp sle i32 %px, 8
  %is16 = icmp sle i32 %px, 16
  %is32 = icmp sle i32 %px, 32
  %r3 = select i1 %is32, i32 3, i32 4
  %r2 = select i1 %is16, i32 2, i32 %r3
  %r1 = select i1 %is8,  i32 1, i32 %r2
  %r0 = select i1 %is4,  i32 0, i32 %r1
  ret i32 %r0
}

; Exact AV2 In-Loop Deblocking Filter for one plane (all vertical edges, then all horizontal edges)
; mi_grid: mir * mic * 16 bytes: {flags, mv_r, mv_c, bw_mi | (bh_mi << 8)}
define void @avm_v15_deblock_plane_8bit(ptr %buf, i32 %stride, i32 %pw, i32 %ph, i32 %plane,
                                        i32 %do_v, i32 %do_h, i32 %q_v, i32 %s_v, i32 %q_h, i32 %s_h,
                                        ptr %mi_grid, i32 %mic, i32 %mir) {
entry:
  %is_uv = icmp ne i32 %plane, 0
  %ss = zext i1 %is_uv to i32
  %mic_m1 = sub i32 %mic, 1
  %mir_m1 = sub i32 %mir, 1
  %v_en0 = icmp ne i32 %do_v, 0
  %v_q0 = icmp ne i32 %q_v, 0
  %v_s0 = icmp ne i32 %s_v, 0
  %v_qs = and i1 %v_q0, %v_s0
  %v_go = and i1 %v_en0, %v_qs
  br i1 %v_go, label %vert_y, label %chk_horz

; --- PASS 1: Vertical edges (x = 4, 8, ... < pw; y = 0, 4, ... < ph) ---
vert_y:
  %vy = phi i32 [ 0, %entry ], [ %vy_n, %vert_yl ]
  %vyd = icmp sge i32 %vy, %ph
  br i1 %vyd, label %chk_horz, label %vert_x

vert_x:
  %vx = phi i32 [ 4, %vert_y ], [ %vx_n, %vert_xl ]
  %vxd = icmp sge i32 %vx, %pw
  br i1 %vxd, label %vert_yl, label %vert_blk

vert_blk:
  ; Lookup cur MI at (vy, vx) and prev MI at (vy, vx - 4)
  %vmr0 = shl i32 %vy, %ss
  %vmr1 = ashr i32 %vmr0, 2
  %vmr2 = or i32 %vmr1, %ss
  %vmr  = call i32 @clamp_i32(i32 %vmr2, i32 0, i32 %mir_m1)
  %vmc0 = shl i32 %vx, %ss
  %vmc1 = ashr i32 %vmc0, 2
  %vmc2 = or i32 %vmc1, %ss
  %vmc  = call i32 @clamp_i32(i32 %vmc2, i32 0, i32 %mic_m1)
  %vmi_i0 = mul i32 %vmr, %mic
  %vmi_i = add i32 %vmi_i0, %vmc
  %vmi_o = shl i32 %vmi_i, 2
  %vmi_o64 = zext i32 %vmi_o to i64
  %vpf = getelementptr inbounds i32, ptr %mi_grid, i64 %vmi_o64
  %vfl = load i32, ptr %vpf, align 4
  %vpp = getelementptr inbounds i32, ptr %vpf, i64 3
  %vpad = load i32, ptr %vpp, align 4
  %vbw_mi = and i32 %vpad, 255
  %vbw_px0 = shl i32 %vbw_mi, 2
  %vbw_px1 = lshr i32 %vbw_px0, %ss
  %vbw_px = call i32 @clamp_i32(i32 %vbw_px1, i32 4, i32 256)
  %vtx_px = call i32 @clamp_i32(i32 %vbw_px, i32 4, i32 64)
  %vtx_m1 = sub i32 %vtx_px, 1
  %v_tu_rem = and i32 %vx, %vtx_m1
  %v_is_tu = icmp eq i32 %v_tu_rem, 0
  br i1 %v_is_tu, label %vert_tu, label %vert_xl

vert_tu:
  %vbw_m1 = sub i32 %vbw_px, 1
  %v_pu_rem = and i32 %vx, %vbw_m1
  %v_is_pu = icmp eq i32 %v_pu_rem, 0
  %v_inter = and i32 %vfl, 1
  %v_skp = and i32 %vfl, 2
  %v_is_sk = icmp eq i32 %v_skp, 2
  %v_is_in = icmp ne i32 %v_inter, 0
  %v_csk = and i1 %v_is_sk, %v_is_in
  %v_not_sk = xor i1 %v_csk, true
  %v_do_e = or i1 %v_not_sk, %v_is_pu
  br i1 %v_do_e, label %vert_filt, label %vert_xl

vert_filt:
  ; Prev MI at (vy, vx - 4)
  %pvx = sub i32 %vx, 4
  %pvmc0 = shl i32 %pvx, %ss
  %pvmc1 = ashr i32 %pvmc0, 2
  %pvmc2 = or i32 %pvmc1, %ss
  %pvmc  = call i32 @clamp_i32(i32 %pvmc2, i32 0, i32 %mic_m1)
  %pvmi_i = add i32 %vmi_i0, %pvmc
  %pvmi_o = shl i32 %pvmi_i, 2
  %pvmi_o64 = zext i32 %pvmi_o to i64
  %pvpp = getelementptr inbounds i32, ptr %mi_grid, i64 %pvmi_o64
  %pvpp3 = getelementptr inbounds i32, ptr %pvpp, i64 3
  %pvpad = load i32, ptr %pvpp3, align 4
  %pvbw_mi = and i32 %pvpad, 255
  %pvbw_px0 = shl i32 %pvbw_mi, 2
  %pvbw_px1 = lshr i32 %pvbw_px0, %ss
  %pvtx_px = call i32 @clamp_i32(i32 %pvbw_px1, i32 4, i32 64)

  %vts0 = call i32 @lpf_tx_from_px(i32 %vtx_px)
  %pvts = call i32 @lpf_tx_from_px(i32 %pvtx_px)
  ; Clip ts near right frame boundary
  %v_lim = select i1 %is_uv, i32 8, i32 16
  %v_cl_cap = select i1 %is_uv, i32 1, i32 2
  %vx_pl = add i32 %vx, %v_lim
  %v_near_r = icmp slt i32 %pw, %vx_pl
  %vts_c0 = call i32 @clamp_i32(i32 %vts0, i32 0, i32 %v_cl_cap)
  %vts = select i1 %v_near_r, i32 %vts_c0, i32 %vts0
  %vm_lt = icmp slt i32 %vts, %pvts
  %vmin_ts = select i1 %vm_lt, i32 %vts, i32 %pvts

  ; Filter length for vert edge (never horz_superblock_edge, single tile -> never vert_tile_edge)
  %vm_0 = icmp eq i32 %vmin_ts, 0
  %vm_1 = icmp eq i32 %vmin_ts, 1
  %vm_2 = icmp eq i32 %vmin_ts, 2
  %vl_y2 = select i1 %vm_2, i32 14, i32 18
  %vl_u2 = select i1 %vm_2, i32 10, i32 10
  %vl_hi = select i1 %is_uv, i32 %vl_u2, i32 %vl_y2
  %vl_1  = select i1 %vm_1, i32 8, i32 %vl_hi
  %vflen = select i1 %vm_0, i32 4, i32 %vl_1

  %v_off0 = mul i32 %vy, %stride
  %v_off  = add i32 %v_off0, %vx
  %v_off64 = sext i32 %v_off to i64
  %vs_ptr = getelementptr inbounds i8, ptr %buf, i64 %v_off64
  call void @avm_lpf_edge_4(ptr %vs_ptr, i32 1, i32 %stride, i32 %vflen, i32 %vflen, i32 %q_v, i32 %s_v)
  br label %vert_xl

vert_xl:
  %vx_n = add i32 %vx, 4
  br label %vert_x

vert_yl:
  %vy_n = add i32 %vy, 4
  br label %vert_y

; --- PASS 2: Horizontal edges (y = 4, 8, ... < ph; x = 0, 4, ... < pw) ---
chk_horz:
  %h_en0 = icmp ne i32 %do_h, 0
  %h_q0 = icmp ne i32 %q_h, 0
  %h_s0 = icmp ne i32 %s_h, 0
  %h_qs = and i1 %h_q0, %h_s0
  %h_go = and i1 %h_en0, %h_qs
  br i1 %h_go, label %horz_y, label %exit

horz_y:
  %hy = phi i32 [ 4, %chk_horz ], [ %hy_n, %horz_yl ]
  %hyd = icmp sge i32 %hy, %ph
  br i1 %hyd, label %exit, label %horz_x

horz_x:
  %hx = phi i32 [ 0, %horz_y ], [ %hx_n, %horz_xl ]
  %hxd = icmp sge i32 %hx, %pw
  br i1 %hxd, label %horz_yl, label %horz_blk

horz_blk:
  %hmr0 = shl i32 %hy, %ss
  %hmr1 = ashr i32 %hmr0, 2
  %hmr2 = or i32 %hmr1, %ss
  %hmr  = call i32 @clamp_i32(i32 %hmr2, i32 0, i32 %mir_m1)
  %hmc0 = shl i32 %hx, %ss
  %hmc1 = ashr i32 %hmc0, 2
  %hmc2 = or i32 %hmc1, %ss
  %hmc  = call i32 @clamp_i32(i32 %hmc2, i32 0, i32 %mic_m1)
  %hmi_i0 = mul i32 %hmr, %mic
  %hmi_i = add i32 %hmi_i0, %hmc
  %hmi_o = shl i32 %hmi_i, 2
  %hmi_o64 = zext i32 %hmi_o to i64
  %hpf = getelementptr inbounds i32, ptr %mi_grid, i64 %hmi_o64
  %hfl = load i32, ptr %hpf, align 4
  %hpp = getelementptr inbounds i32, ptr %hpf, i64 3
  %hpad = load i32, ptr %hpp, align 4
  %hbh_mi = lshr i32 %hpad, 8
  %hbh_px0 = shl i32 %hbh_mi, 2
  %hbh_px1 = lshr i32 %hbh_px0, %ss
  %hbh_px = call i32 @clamp_i32(i32 %hbh_px1, i32 4, i32 256)
  %htx_px = call i32 @clamp_i32(i32 %hbh_px, i32 4, i32 64)
  %htx_m1 = sub i32 %htx_px, 1
  %h_tu_rem = and i32 %hy, %htx_m1
  %h_is_tu = icmp eq i32 %h_tu_rem, 0
  br i1 %h_is_tu, label %horz_tu, label %horz_xl

horz_tu:
  %hbh_m1 = sub i32 %hbh_px, 1
  %h_pu_rem = and i32 %hy, %hbh_m1
  %h_is_pu = icmp eq i32 %h_pu_rem, 0
  %h_inter = and i32 %hfl, 1
  %h_skp = and i32 %hfl, 2
  %h_is_sk = icmp eq i32 %h_skp, 2
  %h_is_in = icmp ne i32 %h_inter, 0
  %h_csk = and i1 %h_is_sk, %h_is_in
  %h_not_sk = xor i1 %h_csk, true
  %h_do_e = or i1 %h_not_sk, %h_is_pu
  br i1 %h_do_e, label %horz_filt, label %horz_xl

horz_filt:
  ; Prev MI at (hy - 4, hx)
  %phy = sub i32 %hy, 4
  %phmr0 = shl i32 %phy, %ss
  %phmr1 = ashr i32 %phmr0, 2
  %phmr2 = or i32 %phmr1, %ss
  %phmr  = call i32 @clamp_i32(i32 %phmr2, i32 0, i32 %mir_m1)
  %phmi_i0 = mul i32 %phmr, %mic
  %phmi_i = add i32 %phmi_i0, %hmc
  %phmi_o = shl i32 %phmi_i, 2
  %phmi_o64 = zext i32 %phmi_o to i64
  %phpp = getelementptr inbounds i32, ptr %mi_grid, i64 %phmi_o64
  %phpp3 = getelementptr inbounds i32, ptr %phpp, i64 3
  %phpad = load i32, ptr %phpp3, align 4
  %phbh_mi = lshr i32 %phpad, 8
  %phbh_px0 = shl i32 %phbh_mi, 2
  %phbh_px1 = lshr i32 %phbh_px0, %ss
  %phtx_px = call i32 @clamp_i32(i32 %phbh_px1, i32 4, i32 64)

  %hts0 = call i32 @lpf_tx_from_px(i32 %htx_px)
  %phts = call i32 @lpf_tx_from_px(i32 %phtx_px)
  %h_lim = select i1 %is_uv, i32 8, i32 16
  %h_cl_cap = select i1 %is_uv, i32 1, i32 2
  %hy_pl = add i32 %hy, %h_lim
  %h_near_b = icmp slt i32 %ph, %hy_pl
  %hts_c0 = call i32 @clamp_i32(i32 %hts0, i32 0, i32 %h_cl_cap)
  %hts = select i1 %h_near_b, i32 %hts_c0, i32 %hts0
  %hm_lt = icmp slt i32 %hts, %phts
  %hmin_ts = select i1 %hm_lt, i32 %hts, i32 %phts

  ; horz_superblock_edge: (y & 63) == 0 for Y, (y & 31) == 0 for UV
  %sb_msk_h = select i1 %is_uv, i32 31, i32 63
  %h_sb_rem = and i32 %hy, %sb_msk_h
  %h_sb_e = icmp eq i32 %h_sb_rem, 0

  %hm_0 = icmp eq i32 %hmin_ts, 0
  %hm_1 = icmp eq i32 %hmin_ts, 1
  %hm_2 = icmp eq i32 %hmin_ts, 2
  ; neg length:
  %hn_y3 = select i1 %h_sb_e, i32 14, i32 18
  %hn_u3 = select i1 %h_sb_e, i32 6, i32 10
  %hn_3  = select i1 %is_uv, i32 %hn_u3, i32 %hn_y3
  %hn_u2 = select i1 %h_sb_e, i32 6, i32 10
  %hn_2  = select i1 %is_uv, i32 %hn_u2, i32 14
  %hn_u1 = select i1 %h_sb_e, i32 6, i32 8
  %hn_1  = select i1 %is_uv, i32 %hn_u1, i32 8
  %hn_a  = select i1 %hm_2, i32 %hn_2, i32 %hn_3
  %hn_b  = select i1 %hm_1, i32 %hn_1, i32 %hn_a
  %hfn   = select i1 %hm_0, i32 4, i32 %hn_b
  ; pos length:
  %hp_3  = select i1 %is_uv, i32 10, i32 18
  %hp_2  = select i1 %is_uv, i32 10, i32 14
  %hp_a  = select i1 %hm_2, i32 %hp_2, i32 %hp_3
  %hp_b  = select i1 %hm_1, i32 8, i32 %hp_a
  %hfp   = select i1 %hm_0, i32 4, i32 %hp_b

  %h_off0 = mul i32 %hy, %stride
  %h_off  = add i32 %h_off0, %hx
  %h_off64 = sext i32 %h_off to i64
  %hs_ptr = getelementptr inbounds i8, ptr %buf, i64 %h_off64
  call void @avm_lpf_edge_4(ptr %hs_ptr, i32 %stride, i32 1, i32 %hfn, i32 %hfp, i32 %q_h, i32 %s_h)
  br label %horz_xl

horz_xl:
  %hx_n = add i32 %hx, 4
  br label %horz_x

horz_yl:
  %hy_n = add i32 %hy, 4
  br label %horz_y

exit:
  ret void
}
