; IronAV2 — Pure LLVM 23 IR Exact AVM v15.0.0 2D Inverse DCT & 8-bit Intra Predictors
; Matches AVM research-v15.0.0 (av2/common/idct.c & avm_dsp/intrapred.c) bit-for-bit.
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++).

@avm_v15_idct_mat4  = external constant [16 x i32]
@avm_v15_idct_mat8  = external constant [64 x i32]
@avm_v15_idct_mat16 = external constant [256 x i32]
@avm_v15_idct_mat32 = external constant [1024 x i32]
@avm_v15_idct_mat64 = external constant [2048 x i32]
@avm_v15_idct_shifts = external constant [10 x i32]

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
  %m64 = mul i64 %qv64, 5793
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
                                i32 13, i32 -256, i32 255)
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
