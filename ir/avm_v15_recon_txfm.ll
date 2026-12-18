; IronAV2 — Pure LLVM 23 IR Exact AVM v15.0.0 2D Inverse DCT & 8-bit Intra Predictors
; Matches AVM research-v15.0.0 (av2/common/idct.c & avm_dsp/intrapred.c) bit-for-bit.
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++).

@avm_v15_idct_mat4  = external constant [16 x i32]
@avm_v15_idct_mat8  = external constant [64 x i32]
@avm_v15_idct_mat16 = external constant [256 x i32]
@avm_v15_idct_mat32 = external constant [1024 x i32]
@avm_v15_idct_mat64 = external constant [2048 x i32]
@avm_v15_iadst_mat4      = external constant [16 x i32]
@avm_v15_iadst_mat8      = external constant [64 x i32]
@avm_v15_iadst_mat16     = external constant [256 x i32]
@avm_v15_iflipadst_mat4  = external constant [16 x i32]
@avm_v15_iflipadst_mat8  = external constant [64 x i32]
@avm_v15_iflipadst_mat16 = external constant [256 x i32]
@avm_v15_idct_shifts = external constant [10 x i32]
@avm_v15_qstep_8bit = external constant [256 x i32]
@avm_ns_wiener_cfg_y = external constant [32 x i8]
@avm_ns_wiener_range_y = external constant [32 x i8]
@avm_ext_warp_filter = external constant [504 x i8]
@avm_mc_warp_filter  = external constant [3592 x i8]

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
declare i32 @llvm.cttz.i32(i32, i1 immarg)
declare i32 @llvm.abs.i32(i32, i1 immarg)
@avm_div_recip = external constant [129 x i16]
declare i32 @llvm.umin.i32(i32, i32)
declare <8 x i32> @llvm.smax.v8i32(<8 x i32>, <8 x i32>)
declare <8 x i32> @llvm.smin.v8i32(<8 x i32>, <8 x i32>)
declare <4 x i32> @llvm.smax.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.smin.v4i32(<4 x i32>, <4 x i32>)
declare <8 x i16> @llvm.smax.v8i16(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.smin.v8i16(<8 x i16>, <8 x i16>)
declare i32 @llvm.vector.reduce.or.v8i32(<8 x i32>)
declare i32 @llvm.vector.reduce.or.v4i32(<4 x i32>)
declare <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32>, <16 x i32>)
declare <4 x i16> @llvm.abs.v4i16(<4 x i16>, i1 immarg)
declare <8 x i16> @llvm.abs.v8i16(<8 x i16>, i1 immarg)
declare <4 x i16> @llvm.smax.v4i16(<4 x i16>, <4 x i16>)
declare <4 x i16> @llvm.smin.v4i16(<4 x i16>, <4 x i16>)
declare i16 @llvm.vector.reduce.add.v8i16(<8 x i16>)
declare i32 @llvm.vector.reduce.add.v4i32(<4 x i32>)
declare i32 @llvm.vector.reduce.add.v8i32(<8 x i32>)
declare i32 @llvm.vector.reduce.add.v16i32(<16 x i32>)
declare i32 @avm_mc_2d_h_6tap_i8mm(ptr, i32, ptr, i32, i32, ptr)
declare i32 @avm_mc_h_6tap_i8mm(ptr, i32, ptr, i32, i32, i32, ptr)

; Clamp i32 to [lo, hi]
define private i32 @clamp_i32(i32 %v, i32 %lo, i32 %hi) {
  %lt = icmp slt i32 %v, %lo
  %v1 = select i1 %lt, i32 %lo, i32 %v
  %gt = icmp sgt i32 %v1, %hi
  %v2 = select i1 %gt, i32 %hi, i32 %v1
  ret i32 %v2
}

; Exact AVM v15.0.0 1D Inverse DCT via SIMD <8 x i32>/<4 x i32> zero-skipping matrix multiply + transpose:
;   src: [lines x src_stride] i32 (only first nz_in columns are non-zero)
;   dst: [n x lines] i32 (transposed output: dst[k * lines + j])
;   mat: [nz_in x n] i32 (tx_kernel_dct2_sizeN[INV_TXFM][0])
define void @avm_v15_idct1d_mat(ptr %src, ptr %dst, ptr %mat,
                                i32 %n, i32 %nz_in, i32 %src_stride, i32 %lines,
                                i32 %shift, i32 %cmin, i32 %cmax) {
entry:
  %sm1 = sub i32 %shift, 1
  %add = shl i32 1, %sm1
  %n64 = sext i32 %n to i64
  %l64 = sext i32 %lines to i64
  %l2 = shl i64 %l64, 1
  %l3 = add i64 %l2, %l64
  %l4 = shl i64 %l64, 2
  %l5 = add i64 %l4, %l64
  %l6 = add i64 %l4, %l2
  %l7 = add i64 %l4, %l3
  %is4 = icmp eq i32 %n, 4
  br i1 %is4, label %s4_init, label %chk_n8

chk_n8:
  %is8 = icmp eq i32 %n, 8
  br i1 %is8, label %n8_init, label %chk_n16

chk_n16:
  %is16 = icmp eq i32 %n, 16
  br i1 %is16, label %n16_init, label %chk_n32

chk_n32:
  %is32 = icmp eq i32 %n, 32
  br i1 %is32, label %n32_init, label %s8_init

; Fast preloaded even/odd symmetric 8-pt 1D IDCT (<4 x i32>: half the multiplies & registers!)
n8_init:
  %va8u_i = insertelement <4 x i32> poison, i32 %add, i64 0
  %va8u = shufflevector <4 x i32> %va8u_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vs8u_i = insertelement <4 x i32> poison, i32 %shift, i64 0
  %vs8u = shufflevector <4 x i32> %vs8u_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vlo8u_i = insertelement <4 x i32> poison, i32 %cmin, i64 0
  %vlo8u = shufflevector <4 x i32> %vlo8u_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vhi8u_i = insertelement <4 x i32> poison, i32 %cmax, i64 0
  %vhi8u = shufflevector <4 x i32> %vhi8u_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %pm8_1 = getelementptr inbounds i32, ptr %mat, i64 8
  %pm8_2 = getelementptr inbounds i32, ptr %mat, i64 16
  %pm8_3 = getelementptr inbounds i32, ptr %mat, i64 24
  %pm8_4 = getelementptr inbounds i32, ptr %mat, i64 32
  %pm8_5 = getelementptr inbounds i32, ptr %mat, i64 40
  %pm8_6 = getelementptr inbounds i32, ptr %mat, i64 48
  %pm8_7 = getelementptr inbounds i32, ptr %mat, i64 56
  %m8r0 = load <4 x i32>, ptr %mat, align 4
  %m8r1 = load <4 x i32>, ptr %pm8_1, align 4
  %m8r2 = load <4 x i32>, ptr %pm8_2, align 4
  %m8r3 = load <4 x i32>, ptr %pm8_3, align 4
  %m8r4 = load <4 x i32>, ptr %pm8_4, align 4
  %m8r5 = load <4 x i32>, ptr %pm8_5, align 4
  %m8r6 = load <4 x i32>, ptr %pm8_6, align 4
  %m8r7 = load <4 x i32>, ptr %pm8_7, align 4
  %nz8_gt1 = icmp sgt i32 %nz_in, 1
  %nz8_gt2 = icmp sgt i32 %nz_in, 2
  %nz8_gt3 = icmp sgt i32 %nz_in, 3
  %nz8_gt4 = icmp sgt i32 %nz_in, 4
  %nz8_gt5 = icmp sgt i32 %nz_in, 5
  %nz8_gt6 = icmp sgt i32 %nz_in, 6
  %nz8_gt7 = icmp sgt i32 %nz_in, 7
  %ss8_64 = sext i32 %src_stride to i64
  br label %n8_loop

n8_loop:
  %j8u = phi i32 [ 0, %n8_init ], [ %j8u_n, %n8_store ]
  %sr8u = phi ptr [ %src, %n8_init ], [ %sr8u_n, %n8_store ]
  %j8u_d = icmp sge i32 %j8u, %lines
  br i1 %j8u_d, label %exit, label %n8_body

n8_body:
  %j8u_64 = sext i32 %j8u to i64
  %c8_0 = load i32, ptr %sr8u, align 4
  %v8c0_i = insertelement <4 x i32> poison, i32 %c8_0, i64 0
  %v8c0 = shufflevector <4 x i32> %v8c0_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %ev8_0 = mul <4 x i32> %m8r0, %v8c0
  br i1 %nz8_gt1, label %n8_t1, label %n8_store

n8_t1:
  %p8_1 = getelementptr inbounds i32, ptr %sr8u, i64 1
  %c8_1 = load i32, ptr %p8_1, align 4
  %v8c1_i = insertelement <4 x i32> poison, i32 %c8_1, i64 0
  %v8c1 = shufflevector <4 x i32> %v8c1_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %o8_1 = mul <4 x i32> %m8r1, %v8c1
  br i1 %nz8_gt2, label %n8_t2, label %n8_store

n8_t2:
  %p8_2 = getelementptr inbounds i32, ptr %sr8u, i64 2
  %c8_2 = load i32, ptr %p8_2, align 4
  %v8c2_i = insertelement <4 x i32> poison, i32 %c8_2, i64 0
  %v8c2 = shufflevector <4 x i32> %v8c2_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %q8_2 = mul <4 x i32> %m8r2, %v8c2
  %ev8_2 = add <4 x i32> %ev8_0, %q8_2
  br i1 %nz8_gt3, label %n8_t3, label %n8_store

n8_t3:
  %p8_3 = getelementptr inbounds i32, ptr %sr8u, i64 3
  %c8_3 = load i32, ptr %p8_3, align 4
  %v8c3_i = insertelement <4 x i32> poison, i32 %c8_3, i64 0
  %v8c3 = shufflevector <4 x i32> %v8c3_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %q8_3 = mul <4 x i32> %m8r3, %v8c3
  %o8_3 = add <4 x i32> %o8_1, %q8_3
  br i1 %nz8_gt4, label %n8_t4, label %n8_store

n8_t4:
  %p8_4 = getelementptr inbounds i32, ptr %sr8u, i64 4
  %c8_4 = load i32, ptr %p8_4, align 4
  %v8c4_i = insertelement <4 x i32> poison, i32 %c8_4, i64 0
  %v8c4 = shufflevector <4 x i32> %v8c4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %q8_4 = mul <4 x i32> %m8r4, %v8c4
  %ev8_4 = add <4 x i32> %ev8_2, %q8_4
  br i1 %nz8_gt5, label %n8_t5, label %n8_store

n8_t5:
  %p8_5 = getelementptr inbounds i32, ptr %sr8u, i64 5
  %c8_5 = load i32, ptr %p8_5, align 4
  %v8c5_i = insertelement <4 x i32> poison, i32 %c8_5, i64 0
  %v8c5 = shufflevector <4 x i32> %v8c5_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %q8_5 = mul <4 x i32> %m8r5, %v8c5
  %o8_5 = add <4 x i32> %o8_3, %q8_5
  br i1 %nz8_gt6, label %n8_t6, label %n8_store

n8_t6:
  %p8_6 = getelementptr inbounds i32, ptr %sr8u, i64 6
  %c8_6 = load i32, ptr %p8_6, align 4
  %v8c6_i = insertelement <4 x i32> poison, i32 %c8_6, i64 0
  %v8c6 = shufflevector <4 x i32> %v8c6_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %q8_6 = mul <4 x i32> %m8r6, %v8c6
  %ev8_6 = add <4 x i32> %ev8_4, %q8_6
  br i1 %nz8_gt7, label %n8_t7, label %n8_store

n8_t7:
  %p8_7 = getelementptr inbounds i32, ptr %sr8u, i64 7
  %c8_7 = load i32, ptr %p8_7, align 4
  %v8c7_i = insertelement <4 x i32> poison, i32 %c8_7, i64 0
  %v8c7 = shufflevector <4 x i32> %v8c7_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %q8_7 = mul <4 x i32> %m8r7, %v8c7
  %o8_7 = add <4 x i32> %o8_5, %q8_7
  br label %n8_store

n8_store:
  %ev8u = phi <4 x i32> [ %ev8_0, %n8_body ], [ %ev8_0, %n8_t1 ], [ %ev8_2, %n8_t2 ], [ %ev8_2, %n8_t3 ], [ %ev8_4, %n8_t4 ], [ %ev8_4, %n8_t5 ], [ %ev8_6, %n8_t6 ], [ %ev8_6, %n8_t7 ]
  %od8u = phi <4 x i32> [ zeroinitializer, %n8_body ], [ %o8_1, %n8_t1 ], [ %o8_1, %n8_t2 ], [ %o8_3, %n8_t3 ], [ %o8_3, %n8_t4 ], [ %o8_5, %n8_t5 ], [ %o8_5, %n8_t6 ], [ %o8_7, %n8_t7 ]
  %lo8u = add <4 x i32> %ev8u, %od8u
  %hi8u = sub <4 x i32> %ev8u, %od8u
  %rlo8u = add <4 x i32> %lo8u, %va8u
  %rhi8u = add <4 x i32> %hi8u, %va8u
  %slo8u = ashr <4 x i32> %rlo8u, %vs8u
  %shi8u = ashr <4 x i32> %rhi8u, %vs8u
  %clo8u_0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %slo8u, <4 x i32> %vlo8u)
  %clo8u = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %clo8u_0, <4 x i32> %vhi8u)
  %chi8u_0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %shi8u, <4 x i32> %vlo8u)
  %chi8u = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %chi8u_0, <4 x i32> %vhi8u)
  %pu8_0 = getelementptr inbounds i32, ptr %dst, i64 %j8u_64
  %pu8_1 = getelementptr inbounds i32, ptr %pu8_0, i64 %l64
  %pu8_2 = getelementptr inbounds i32, ptr %pu8_0, i64 %l2
  %pu8_3 = getelementptr inbounds i32, ptr %pu8_0, i64 %l3
  %pu8_4 = getelementptr inbounds i32, ptr %pu8_0, i64 %l4
  %pu8_5 = getelementptr inbounds i32, ptr %pu8_0, i64 %l5
  %pu8_6 = getelementptr inbounds i32, ptr %pu8_0, i64 %l6
  %pu8_7 = getelementptr inbounds i32, ptr %pu8_0, i64 %l7
  %eu8_0 = extractelement <4 x i32> %clo8u, i64 0
  %eu8_1 = extractelement <4 x i32> %clo8u, i64 1
  %eu8_2 = extractelement <4 x i32> %clo8u, i64 2
  %eu8_3 = extractelement <4 x i32> %clo8u, i64 3
  %eu8_7 = extractelement <4 x i32> %chi8u, i64 0
  %eu8_6 = extractelement <4 x i32> %chi8u, i64 1
  %eu8_5 = extractelement <4 x i32> %chi8u, i64 2
  %eu8_4 = extractelement <4 x i32> %chi8u, i64 3
  store i32 %eu8_0, ptr %pu8_0, align 4
  store i32 %eu8_1, ptr %pu8_1, align 4
  store i32 %eu8_2, ptr %pu8_2, align 4
  store i32 %eu8_3, ptr %pu8_3, align 4
  store i32 %eu8_4, ptr %pu8_4, align 4
  store i32 %eu8_5, ptr %pu8_5, align 4
  store i32 %eu8_6, ptr %pu8_6, align 4
  store i32 %eu8_7, ptr %pu8_7, align 4
  %sr8u_n = getelementptr inbounds i32, ptr %sr8u, i64 %ss8_64
  %j8u_n = add nuw nsw i32 %j8u, 1
  br label %n8_loop

; Fast even/odd symmetric 16-pt 1D IDCT (<8 x i32>, branchless, zero k8_loop, 2x fewer ops!)
n16_init:
  %va16_i = insertelement <8 x i32> poison, i32 %add, i64 0
  %va16 = shufflevector <8 x i32> %va16_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vs16_i = insertelement <8 x i32> poison, i32 %shift, i64 0
  %vs16 = shufflevector <8 x i32> %vs16_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vlo16_i = insertelement <8 x i32> poison, i32 %cmin, i64 0
  %vlo16 = shufflevector <8 x i32> %vlo16_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vhi16_i = insertelement <8 x i32> poison, i32 %cmax, i64 0
  %vhi16 = shufflevector <8 x i32> %vhi16_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %ss16_64 = sext i32 %src_stride to i64
  %l8 = shl i64 %l64, 3
  br label %n16_loop

n16_loop:
  %j16 = phi i32 [ 0, %n16_init ], [ %j16_n, %n16_store ]
  %sr16 = phi ptr [ %src, %n16_init ], [ %sr16_n, %n16_store ]
  %j16_d = icmp sge i32 %j16, %lines
  br i1 %j16_d, label %exit, label %n16_i_init

n16_i_init:
  %j16_64 = sext i32 %j16 to i64
  br label %n16_i_loop

n16_i_loop:
  %i16 = phi i32 [ 0, %n16_i_init ], [ %i16_n, %n16_i_latch ]
  %ae16 = phi <8 x i32> [ zeroinitializer, %n16_i_init ], [ %ae16_n, %n16_i_latch ]
  %ao16 = phi <8 x i32> [ zeroinitializer, %n16_i_init ], [ %ao16_n, %n16_i_latch ]
  %mp16 = phi ptr [ %mat, %n16_i_init ], [ %mp16_n, %n16_i_latch ]
  %i16_d = icmp sge i32 %i16, %nz_in
  br i1 %i16_d, label %n16_store, label %n16_i_body

n16_i_body:
  %i16_64 = zext i32 %i16 to i64
  %ps16_e = getelementptr inbounds i32, ptr %sr16, i64 %i16_64
  %ce16 = load i32, ptr %ps16_e, align 4
  %vce16_i = insertelement <8 x i32> poison, i32 %ce16, i64 0
  %vce16 = shufflevector <8 x i32> %vce16_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %me16 = load <8 x i32>, ptr %mp16, align 4
  %pe16 = mul <8 x i32> %me16, %vce16
  %ae16_n = add <8 x i32> %ae16, %pe16
  %i16_p1 = add nuw nsw i32 %i16, 1
  %has_o16 = icmp slt i32 %i16_p1, %nz_in
  br i1 %has_o16, label %n16_i_odd, label %n16_i_latch

n16_i_odd:
  %i16_p1_64 = zext i32 %i16_p1 to i64
  %ps16_o = getelementptr inbounds i32, ptr %sr16, i64 %i16_p1_64
  %co16 = load i32, ptr %ps16_o, align 4
  %vco16_i = insertelement <8 x i32> poison, i32 %co16, i64 0
  %vco16 = shufflevector <8 x i32> %vco16_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %mp16_o = getelementptr inbounds i32, ptr %mp16, i64 16
  %mo16 = load <8 x i32>, ptr %mp16_o, align 4
  %po16 = mul <8 x i32> %mo16, %vco16
  %ao16_o = add <8 x i32> %ao16, %po16
  br label %n16_i_latch

n16_i_latch:
  %ao16_n = phi <8 x i32> [ %ao16, %n16_i_body ], [ %ao16_o, %n16_i_odd ]
  %mp16_n = getelementptr inbounds i32, ptr %mp16, i64 32
  %i16_n = add nuw nsw i32 %i16, 2
  br label %n16_i_loop

n16_store:
  %lo16 = add <8 x i32> %ae16, %ao16
  %hi16 = sub <8 x i32> %ae16, %ao16
  %rlo16 = add <8 x i32> %lo16, %va16
  %rhi16 = add <8 x i32> %hi16, %va16
  %slo16 = ashr <8 x i32> %rlo16, %vs16
  %shi16 = ashr <8 x i32> %rhi16, %vs16
  %clo16_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %slo16, <8 x i32> %vlo16)
  %clo16 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %clo16_0, <8 x i32> %vhi16)
  %chi16_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %shi16, <8 x i32> %vlo16)
  %chi16 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %chi16_0, <8 x i32> %vhi16)
  %p16_0 = getelementptr inbounds i32, ptr %dst, i64 %j16_64
  %p16_1 = getelementptr inbounds i32, ptr %p16_0, i64 %l64
  %p16_2 = getelementptr inbounds i32, ptr %p16_0, i64 %l2
  %p16_3 = getelementptr inbounds i32, ptr %p16_0, i64 %l3
  %p16_4 = getelementptr inbounds i32, ptr %p16_0, i64 %l4
  %p16_5 = getelementptr inbounds i32, ptr %p16_0, i64 %l5
  %p16_6 = getelementptr inbounds i32, ptr %p16_0, i64 %l6
  %p16_7 = getelementptr inbounds i32, ptr %p16_0, i64 %l7
  %p16_8 = getelementptr inbounds i32, ptr %p16_0, i64 %l8
  %p16_9 = getelementptr inbounds i32, ptr %p16_8, i64 %l64
  %p16_10 = getelementptr inbounds i32, ptr %p16_8, i64 %l2
  %p16_11 = getelementptr inbounds i32, ptr %p16_8, i64 %l3
  %p16_12 = getelementptr inbounds i32, ptr %p16_8, i64 %l4
  %p16_13 = getelementptr inbounds i32, ptr %p16_8, i64 %l5
  %p16_14 = getelementptr inbounds i32, ptr %p16_8, i64 %l6
  %p16_15 = getelementptr inbounds i32, ptr %p16_8, i64 %l7
  %x16_0 = extractelement <8 x i32> %clo16, i64 0
  %x16_1 = extractelement <8 x i32> %clo16, i64 1
  %x16_2 = extractelement <8 x i32> %clo16, i64 2
  %x16_3 = extractelement <8 x i32> %clo16, i64 3
  %x16_4 = extractelement <8 x i32> %clo16, i64 4
  %x16_5 = extractelement <8 x i32> %clo16, i64 5
  %x16_6 = extractelement <8 x i32> %clo16, i64 6
  %x16_7 = extractelement <8 x i32> %clo16, i64 7
  %x16_15 = extractelement <8 x i32> %chi16, i64 0
  %x16_14 = extractelement <8 x i32> %chi16, i64 1
  %x16_13 = extractelement <8 x i32> %chi16, i64 2
  %x16_12 = extractelement <8 x i32> %chi16, i64 3
  %x16_11 = extractelement <8 x i32> %chi16, i64 4
  %x16_10 = extractelement <8 x i32> %chi16, i64 5
  %x16_9  = extractelement <8 x i32> %chi16, i64 6
  %x16_8  = extractelement <8 x i32> %chi16, i64 7
  store i32 %x16_0, ptr %p16_0, align 4
  store i32 %x16_1, ptr %p16_1, align 4
  store i32 %x16_2, ptr %p16_2, align 4
  store i32 %x16_3, ptr %p16_3, align 4
  store i32 %x16_4, ptr %p16_4, align 4
  store i32 %x16_5, ptr %p16_5, align 4
  store i32 %x16_6, ptr %p16_6, align 4
  store i32 %x16_7, ptr %p16_7, align 4
  store i32 %x16_8, ptr %p16_8, align 4
  store i32 %x16_9, ptr %p16_9, align 4
  store i32 %x16_10, ptr %p16_10, align 4
  store i32 %x16_11, ptr %p16_11, align 4
  store i32 %x16_12, ptr %p16_12, align 4
  store i32 %x16_13, ptr %p16_13, align 4
  store i32 %x16_14, ptr %p16_14, align 4
  store i32 %x16_15, ptr %p16_15, align 4
  %sr16_n = getelementptr inbounds i32, ptr %sr16, i64 %ss16_64
  %j16_n = add nuw nsw i32 %j16, 1
  br label %n16_loop

; Fast even/odd symmetric 32-pt 1D IDCT (4x <8 x i32>, single pass, 2x fewer ops, 4x fewer src loads!)
n32_init:
  %va32_i = insertelement <8 x i32> poison, i32 %add, i64 0
  %va32 = shufflevector <8 x i32> %va32_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vs32_i = insertelement <8 x i32> poison, i32 %shift, i64 0
  %vs32 = shufflevector <8 x i32> %vs32_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vlo32_i = insertelement <8 x i32> poison, i32 %cmin, i64 0
  %vlo32 = shufflevector <8 x i32> %vlo32_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vhi32_i = insertelement <8 x i32> poison, i32 %cmax, i64 0
  %vhi32 = shufflevector <8 x i32> %vhi32_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %ss32_64 = sext i32 %src_stride to i64
  %l8_32 = shl i64 %l64, 3
  %l16_32 = shl i64 %l64, 4
  %l24_32 = add i64 %l16_32, %l8_32
  br label %n32_loop

n32_loop:
  %j32 = phi i32 [ 0, %n32_init ], [ %j32_n, %n32_store ]
  %sr32 = phi ptr [ %src, %n32_init ], [ %sr32_n, %n32_store ]
  %j32_d = icmp sge i32 %j32, %lines
  br i1 %j32_d, label %exit, label %n32_i_init

n32_i_init:
  %j32_64 = sext i32 %j32 to i64
  br label %n32_i_loop

n32_i_loop:
  %i32 = phi i32 [ 0, %n32_i_init ], [ %i32_n, %n32_i_latch ]
  %ae32_0 = phi <8 x i32> [ zeroinitializer, %n32_i_init ], [ %ae32_0n, %n32_i_latch ]
  %ae32_1 = phi <8 x i32> [ zeroinitializer, %n32_i_init ], [ %ae32_1n, %n32_i_latch ]
  %ao32_0 = phi <8 x i32> [ zeroinitializer, %n32_i_init ], [ %ao32_0n, %n32_i_latch ]
  %ao32_1 = phi <8 x i32> [ zeroinitializer, %n32_i_init ], [ %ao32_1n, %n32_i_latch ]
  %mp32 = phi ptr [ %mat, %n32_i_init ], [ %mp32_n, %n32_i_latch ]
  %i32_d = icmp sge i32 %i32, %nz_in
  br i1 %i32_d, label %n32_store, label %n32_i_body

n32_i_body:
  %i32_64 = zext i32 %i32 to i64
  %ps32_e = getelementptr inbounds i32, ptr %sr32, i64 %i32_64
  %ce32 = load i32, ptr %ps32_e, align 4
  %vce32_i = insertelement <8 x i32> poison, i32 %ce32, i64 0
  %vce32 = shufflevector <8 x i32> %vce32_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %me32_0 = load <8 x i32>, ptr %mp32, align 4
  %mp32_e1 = getelementptr inbounds i32, ptr %mp32, i64 8
  %me32_1 = load <8 x i32>, ptr %mp32_e1, align 4
  %pe32_0 = mul <8 x i32> %me32_0, %vce32
  %pe32_1 = mul <8 x i32> %me32_1, %vce32
  %ae32_0n = add <8 x i32> %ae32_0, %pe32_0
  %ae32_1n = add <8 x i32> %ae32_1, %pe32_1
  %i32_p1 = add nuw nsw i32 %i32, 1
  %has_o32 = icmp slt i32 %i32_p1, %nz_in
  br i1 %has_o32, label %n32_i_odd, label %n32_i_latch

n32_i_odd:
  %i32_p1_64 = zext i32 %i32_p1 to i64
  %ps32_o = getelementptr inbounds i32, ptr %sr32, i64 %i32_p1_64
  %co32 = load i32, ptr %ps32_o, align 4
  %vco32_i = insertelement <8 x i32> poison, i32 %co32, i64 0
  %vco32 = shufflevector <8 x i32> %vco32_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %mp32_o0 = getelementptr inbounds i32, ptr %mp32, i64 32
  %mp32_o1 = getelementptr inbounds i32, ptr %mp32, i64 40
  %mo32_0 = load <8 x i32>, ptr %mp32_o0, align 4
  %mo32_1 = load <8 x i32>, ptr %mp32_o1, align 4
  %po32_0 = mul <8 x i32> %mo32_0, %vco32
  %po32_1 = mul <8 x i32> %mo32_1, %vco32
  %ao32_0o = add <8 x i32> %ao32_0, %po32_0
  %ao32_1o = add <8 x i32> %ao32_1, %po32_1
  br label %n32_i_latch

n32_i_latch:
  %ao32_0n = phi <8 x i32> [ %ao32_0, %n32_i_body ], [ %ao32_0o, %n32_i_odd ]
  %ao32_1n = phi <8 x i32> [ %ao32_1, %n32_i_body ], [ %ao32_1o, %n32_i_odd ]
  %mp32_n = getelementptr inbounds i32, ptr %mp32, i64 64
  %i32_n = add nuw nsw i32 %i32, 2
  br label %n32_i_loop

n32_store:
  %q32_0 = add <8 x i32> %ae32_0, %ao32_0
  %q32_1 = add <8 x i32> %ae32_1, %ao32_1
  %q32_2 = sub <8 x i32> %ae32_1, %ao32_1
  %q32_3 = sub <8 x i32> %ae32_0, %ao32_0
  %r32_0 = add <8 x i32> %q32_0, %va32
  %r32_1 = add <8 x i32> %q32_1, %va32
  %r32_2 = add <8 x i32> %q32_2, %va32
  %r32_3 = add <8 x i32> %q32_3, %va32
  %s32_0 = ashr <8 x i32> %r32_0, %vs32
  %s32_1 = ashr <8 x i32> %r32_1, %vs32
  %s32_2 = ashr <8 x i32> %r32_2, %vs32
  %s32_3 = ashr <8 x i32> %r32_3, %vs32
  %c32_0a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s32_0, <8 x i32> %vlo32)
  %c32_0  = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c32_0a, <8 x i32> %vhi32)
  %c32_1a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s32_1, <8 x i32> %vlo32)
  %c32_1  = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c32_1a, <8 x i32> %vhi32)
  %c32_2a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s32_2, <8 x i32> %vlo32)
  %c32_2  = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c32_2a, <8 x i32> %vhi32)
  %c32_3a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s32_3, <8 x i32> %vlo32)
  %c32_3  = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c32_3a, <8 x i32> %vhi32)
  ; Store 0..7
  %b32_0 = getelementptr inbounds i32, ptr %dst, i64 %j32_64
  %d32_1 = getelementptr inbounds i32, ptr %b32_0, i64 %l64
  %d32_2 = getelementptr inbounds i32, ptr %b32_0, i64 %l2
  %d32_3 = getelementptr inbounds i32, ptr %b32_0, i64 %l3
  %d32_4 = getelementptr inbounds i32, ptr %b32_0, i64 %l4
  %d32_5 = getelementptr inbounds i32, ptr %b32_0, i64 %l5
  %d32_6 = getelementptr inbounds i32, ptr %b32_0, i64 %l6
  %d32_7 = getelementptr inbounds i32, ptr %b32_0, i64 %l7
  %v32_0 = extractelement <8 x i32> %c32_0, i64 0
  %v32_1 = extractelement <8 x i32> %c32_0, i64 1
  %v32_2 = extractelement <8 x i32> %c32_0, i64 2
  %v32_3 = extractelement <8 x i32> %c32_0, i64 3
  %v32_4 = extractelement <8 x i32> %c32_0, i64 4
  %v32_5 = extractelement <8 x i32> %c32_0, i64 5
  %v32_6 = extractelement <8 x i32> %c32_0, i64 6
  %v32_7 = extractelement <8 x i32> %c32_0, i64 7
  store i32 %v32_0, ptr %b32_0, align 4
  store i32 %v32_1, ptr %d32_1, align 4
  store i32 %v32_2, ptr %d32_2, align 4
  store i32 %v32_3, ptr %d32_3, align 4
  store i32 %v32_4, ptr %d32_4, align 4
  store i32 %v32_5, ptr %d32_5, align 4
  store i32 %v32_6, ptr %d32_6, align 4
  store i32 %v32_7, ptr %d32_7, align 4
  ; Store 8..15
  %b32_8 = getelementptr inbounds i32, ptr %b32_0, i64 %l8_32
  %d32_9 = getelementptr inbounds i32, ptr %b32_8, i64 %l64
  %d32_10 = getelementptr inbounds i32, ptr %b32_8, i64 %l2
  %d32_11 = getelementptr inbounds i32, ptr %b32_8, i64 %l3
  %d32_12 = getelementptr inbounds i32, ptr %b32_8, i64 %l4
  %d32_13 = getelementptr inbounds i32, ptr %b32_8, i64 %l5
  %d32_14 = getelementptr inbounds i32, ptr %b32_8, i64 %l6
  %d32_15 = getelementptr inbounds i32, ptr %b32_8, i64 %l7
  %v32_8 = extractelement <8 x i32> %c32_1, i64 0
  %v32_9 = extractelement <8 x i32> %c32_1, i64 1
  %v32_10 = extractelement <8 x i32> %c32_1, i64 2
  %v32_11 = extractelement <8 x i32> %c32_1, i64 3
  %v32_12 = extractelement <8 x i32> %c32_1, i64 4
  %v32_13 = extractelement <8 x i32> %c32_1, i64 5
  %v32_14 = extractelement <8 x i32> %c32_1, i64 6
  %v32_15 = extractelement <8 x i32> %c32_1, i64 7
  store i32 %v32_8, ptr %b32_8, align 4
  store i32 %v32_9, ptr %d32_9, align 4
  store i32 %v32_10, ptr %d32_10, align 4
  store i32 %v32_11, ptr %d32_11, align 4
  store i32 %v32_12, ptr %d32_12, align 4
  store i32 %v32_13, ptr %d32_13, align 4
  store i32 %v32_14, ptr %d32_14, align 4
  store i32 %v32_15, ptr %d32_15, align 4
  ; Store 16..23 (from reversed c32_2)
  %b32_16 = getelementptr inbounds i32, ptr %b32_0, i64 %l16_32
  %d32_17 = getelementptr inbounds i32, ptr %b32_16, i64 %l64
  %d32_18 = getelementptr inbounds i32, ptr %b32_16, i64 %l2
  %d32_19 = getelementptr inbounds i32, ptr %b32_16, i64 %l3
  %d32_20 = getelementptr inbounds i32, ptr %b32_16, i64 %l4
  %d32_21 = getelementptr inbounds i32, ptr %b32_16, i64 %l5
  %d32_22 = getelementptr inbounds i32, ptr %b32_16, i64 %l6
  %d32_23 = getelementptr inbounds i32, ptr %b32_16, i64 %l7
  %v32_23 = extractelement <8 x i32> %c32_2, i64 0
  %v32_22 = extractelement <8 x i32> %c32_2, i64 1
  %v32_21 = extractelement <8 x i32> %c32_2, i64 2
  %v32_20 = extractelement <8 x i32> %c32_2, i64 3
  %v32_19 = extractelement <8 x i32> %c32_2, i64 4
  %v32_18 = extractelement <8 x i32> %c32_2, i64 5
  %v32_17 = extractelement <8 x i32> %c32_2, i64 6
  %v32_16 = extractelement <8 x i32> %c32_2, i64 7
  store i32 %v32_16, ptr %b32_16, align 4
  store i32 %v32_17, ptr %d32_17, align 4
  store i32 %v32_18, ptr %d32_18, align 4
  store i32 %v32_19, ptr %d32_19, align 4
  store i32 %v32_20, ptr %d32_20, align 4
  store i32 %v32_21, ptr %d32_21, align 4
  store i32 %v32_22, ptr %d32_22, align 4
  store i32 %v32_23, ptr %d32_23, align 4
  ; Store 24..31 (from reversed c32_3)
  %b32_24 = getelementptr inbounds i32, ptr %b32_0, i64 %l24_32
  %d32_25 = getelementptr inbounds i32, ptr %b32_24, i64 %l64
  %d32_26 = getelementptr inbounds i32, ptr %b32_24, i64 %l2
  %d32_27 = getelementptr inbounds i32, ptr %b32_24, i64 %l3
  %d32_28 = getelementptr inbounds i32, ptr %b32_24, i64 %l4
  %d32_29 = getelementptr inbounds i32, ptr %b32_24, i64 %l5
  %d32_30 = getelementptr inbounds i32, ptr %b32_24, i64 %l6
  %d32_31 = getelementptr inbounds i32, ptr %b32_24, i64 %l7
  %v32_31 = extractelement <8 x i32> %c32_3, i64 0
  %v32_30 = extractelement <8 x i32> %c32_3, i64 1
  %v32_29 = extractelement <8 x i32> %c32_3, i64 2
  %v32_28 = extractelement <8 x i32> %c32_3, i64 3
  %v32_27 = extractelement <8 x i32> %c32_3, i64 4
  %v32_26 = extractelement <8 x i32> %c32_3, i64 5
  %v32_25 = extractelement <8 x i32> %c32_3, i64 6
  %v32_24 = extractelement <8 x i32> %c32_3, i64 7
  store i32 %v32_24, ptr %b32_24, align 4
  store i32 %v32_25, ptr %d32_25, align 4
  store i32 %v32_26, ptr %d32_26, align 4
  store i32 %v32_27, ptr %d32_27, align 4
  store i32 %v32_28, ptr %d32_28, align 4
  store i32 %v32_29, ptr %d32_29, align 4
  store i32 %v32_30, ptr %d32_30, align 4
  store i32 %v32_31, ptr %d32_31, align 4
  %sr32_n = getelementptr inbounds i32, ptr %sr32, i64 %ss32_64
  %j32_n = add nuw nsw i32 %j32, 1
  br label %n32_loop

s8_init:
  %va8_i = insertelement <8 x i32> poison, i32 %add, i64 0
  %va8 = shufflevector <8 x i32> %va8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vs8_i = insertelement <8 x i32> poison, i32 %shift, i64 0
  %vs8 = shufflevector <8 x i32> %vs8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vlo8_i = insertelement <8 x i32> poison, i32 %cmin, i64 0
  %vlo8 = shufflevector <8 x i32> %vlo8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vhi8_i = insertelement <8 x i32> poison, i32 %cmax, i64 0
  %vhi8 = shufflevector <8 x i32> %vhi8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  br label %j8_loop

j8_loop:
  %j8 = phi i32 [ 0, %s8_init ], [ %j8_n, %j8_latch ]
  %j8_d = icmp sge i32 %j8, %lines
  br i1 %j8_d, label %exit, label %j8_init

j8_init:
  %srow8_off = mul i32 %j8, %src_stride
  %srow8_64 = sext i32 %srow8_off to i64
  %srow8 = getelementptr inbounds i32, ptr %src, i64 %srow8_64
  %j8_64 = sext i32 %j8 to i64
  br label %k8_loop

k8_loop:
  %k8 = phi i32 [ 0, %j8_init ], [ %k8_n, %k8_store ]
  %k8_d = icmp sge i32 %k8, %n
  br i1 %k8_d, label %j8_latch, label %k8_init

k8_init:
  %k8_64 = sext i32 %k8 to i64
  %mk8 = getelementptr inbounds i32, ptr %mat, i64 %k8_64
  br label %i8_loop

i8_loop:
  %i8 = phi i32 [ 0, %k8_init ], [ %i8_n, %i8_latch ]
  %acc8 = phi <8 x i32> [ zeroinitializer, %k8_init ], [ %acc8_n, %i8_latch ]
  %mp8 = phi ptr [ %mk8, %k8_init ], [ %mp8_n, %i8_latch ]
  %i8_d = icmp sge i32 %i8, %nz_in
  br i1 %i8_d, label %k8_store, label %i8_body

i8_body:
  %i8_64 = zext i32 %i8 to i64
  %ps8 = getelementptr inbounds i32, ptr %srow8, i64 %i8_64
  %sv8 = load i32, ptr %ps8, align 4
  %sv8_z = icmp eq i32 %sv8, 0
  br i1 %sv8_z, label %i8_latch, label %i8_mac

i8_mac:
  %vsv8_i = insertelement <8 x i32> poison, i32 %sv8, i64 0
  %vsv8 = shufflevector <8 x i32> %vsv8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %mv8 = load <8 x i32>, ptr %mp8, align 4
  %prod8 = mul <8 x i32> %mv8, %vsv8
  %acc8_m = add <8 x i32> %acc8, %prod8
  br label %i8_latch

i8_latch:
  %acc8_n = phi <8 x i32> [ %acc8, %i8_body ], [ %acc8_m, %i8_mac ]
  %mp8_n = getelementptr inbounds i32, ptr %mp8, i64 %n64
  %i8_n = add nuw nsw i32 %i8, 1
  br label %i8_loop

k8_store:
  %rnd8 = add <8 x i32> %acc8, %va8
  %sh8 = ashr <8 x i32> %rnd8, %vs8
  %cl8_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %sh8, <8 x i32> %vlo8)
  %cl8 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %cl8_0, <8 x i32> %vhi8)
  %d8_base = mul i64 %k8_64, %l64
  %d8_0i = add i64 %d8_base, %j8_64
  %pd8_0 = getelementptr inbounds i32, ptr %dst, i64 %d8_0i
  %pd8_1 = getelementptr inbounds i32, ptr %pd8_0, i64 %l64
  %pd8_2 = getelementptr inbounds i32, ptr %pd8_0, i64 %l2
  %pd8_3 = getelementptr inbounds i32, ptr %pd8_0, i64 %l3
  %pd8_4 = getelementptr inbounds i32, ptr %pd8_0, i64 %l4
  %pd8_5 = getelementptr inbounds i32, ptr %pd8_0, i64 %l5
  %pd8_6 = getelementptr inbounds i32, ptr %pd8_0, i64 %l6
  %pd8_7 = getelementptr inbounds i32, ptr %pd8_0, i64 %l7
  %e8_0 = extractelement <8 x i32> %cl8, i64 0
  %e8_1 = extractelement <8 x i32> %cl8, i64 1
  %e8_2 = extractelement <8 x i32> %cl8, i64 2
  %e8_3 = extractelement <8 x i32> %cl8, i64 3
  %e8_4 = extractelement <8 x i32> %cl8, i64 4
  %e8_5 = extractelement <8 x i32> %cl8, i64 5
  %e8_6 = extractelement <8 x i32> %cl8, i64 6
  %e8_7 = extractelement <8 x i32> %cl8, i64 7
  store i32 %e8_0, ptr %pd8_0, align 4
  store i32 %e8_1, ptr %pd8_1, align 4
  store i32 %e8_2, ptr %pd8_2, align 4
  store i32 %e8_3, ptr %pd8_3, align 4
  store i32 %e8_4, ptr %pd8_4, align 4
  store i32 %e8_5, ptr %pd8_5, align 4
  store i32 %e8_6, ptr %pd8_6, align 4
  store i32 %e8_7, ptr %pd8_7, align 4
  %k8_n = add nuw nsw i32 %k8, 8
  br label %k8_loop

j8_latch:
  %j8_n = add nuw nsw i32 %j8, 1
  br label %j8_loop

s4_init:
  %va4_i = insertelement <4 x i32> poison, i32 %add, i64 0
  %va4 = shufflevector <4 x i32> %va4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vs4_i = insertelement <4 x i32> poison, i32 %shift, i64 0
  %vs4 = shufflevector <4 x i32> %vs4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vlo4_i = insertelement <4 x i32> poison, i32 %cmin, i64 0
  %vlo4 = shufflevector <4 x i32> %vlo4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vhi4_i = insertelement <4 x i32> poison, i32 %cmax, i64 0
  %vhi4 = shufflevector <4 x i32> %vhi4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  ; Preload all 4 basis rows of the 4x4 DCT matrix once into SIMD registers (branchless unrolled!)
  %pm4_1 = getelementptr inbounds i32, ptr %mat, i64 4
  %pm4_2 = getelementptr inbounds i32, ptr %mat, i64 8
  %pm4_3 = getelementptr inbounds i32, ptr %mat, i64 12
  %mr0 = load <4 x i32>, ptr %mat, align 4
  %mr1 = load <4 x i32>, ptr %pm4_1, align 4
  %mr2 = load <4 x i32>, ptr %pm4_2, align 4
  %mr3 = load <4 x i32>, ptr %pm4_3, align 4
  %nz4_gt1 = icmp sgt i32 %nz_in, 1
  %nz4_gt2 = icmp sgt i32 %nz_in, 2
  %nz4_gt3 = icmp sgt i32 %nz_in, 3
  %ss4_64 = sext i32 %src_stride to i64
  br label %j4_loop

j4_loop:
  %j4 = phi i32 [ 0, %s4_init ], [ %j4_n, %j4_store ]
  %srow4 = phi ptr [ %src, %s4_init ], [ %srow4_n, %j4_store ]
  %j4_d = icmp sge i32 %j4, %lines
  br i1 %j4_d, label %exit, label %j4_body

j4_body:
  %j4_64 = sext i32 %j4 to i64
  %c4_0 = load i32, ptr %srow4, align 4
  %vc0_i = insertelement <4 x i32> poison, i32 %c4_0, i64 0
  %vc0 = shufflevector <4 x i32> %vc0_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %acc4_0 = mul <4 x i32> %mr0, %vc0
  br i1 %nz4_gt1, label %j4_t1, label %j4_store

j4_t1:
  %ps4_1 = getelementptr inbounds i32, ptr %srow4, i64 1
  %c4_1 = load i32, ptr %ps4_1, align 4
  %vc1_i = insertelement <4 x i32> poison, i32 %c4_1, i64 0
  %vc1 = shufflevector <4 x i32> %vc1_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %p4_1 = mul <4 x i32> %mr1, %vc1
  %acc4_1 = add <4 x i32> %acc4_0, %p4_1
  br i1 %nz4_gt2, label %j4_t2, label %j4_store

j4_t2:
  %ps4_2 = getelementptr inbounds i32, ptr %srow4, i64 2
  %c4_2 = load i32, ptr %ps4_2, align 4
  %vc2_i = insertelement <4 x i32> poison, i32 %c4_2, i64 0
  %vc2 = shufflevector <4 x i32> %vc2_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %p4_2 = mul <4 x i32> %mr2, %vc2
  %acc4_2 = add <4 x i32> %acc4_1, %p4_2
  br i1 %nz4_gt3, label %j4_t3, label %j4_store

j4_t3:
  %ps4_3 = getelementptr inbounds i32, ptr %srow4, i64 3
  %c4_3 = load i32, ptr %ps4_3, align 4
  %vc3_i = insertelement <4 x i32> poison, i32 %c4_3, i64 0
  %vc3 = shufflevector <4 x i32> %vc3_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %p4_3 = mul <4 x i32> %mr3, %vc3
  %acc4_3 = add <4 x i32> %acc4_2, %p4_3
  br label %j4_store

j4_store:
  %acc4 = phi <4 x i32> [ %acc4_0, %j4_body ], [ %acc4_1, %j4_t1 ], [ %acc4_2, %j4_t2 ], [ %acc4_3, %j4_t3 ]
  %rnd4 = add <4 x i32> %acc4, %va4
  %sh4 = ashr <4 x i32> %rnd4, %vs4
  %cl4_0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %sh4, <4 x i32> %vlo4)
  %cl4 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %cl4_0, <4 x i32> %vhi4)
  %pd4_0 = getelementptr inbounds i32, ptr %dst, i64 %j4_64
  %pd4_1 = getelementptr inbounds i32, ptr %pd4_0, i64 %l64
  %pd4_2 = getelementptr inbounds i32, ptr %pd4_0, i64 %l2
  %pd4_3 = getelementptr inbounds i32, ptr %pd4_0, i64 %l3
  %e4_0 = extractelement <4 x i32> %cl4, i64 0
  %e4_1 = extractelement <4 x i32> %cl4, i64 1
  %e4_2 = extractelement <4 x i32> %cl4, i64 2
  %e4_3 = extractelement <4 x i32> %cl4, i64 3
  store i32 %e4_0, ptr %pd4_0, align 4
  store i32 %e4_1, ptr %pd4_1, align 4
  store i32 %e4_2, ptr %pd4_2, align 4
  store i32 %e4_3, ptr %pd4_3, align 4
  %srow4_n = getelementptr inbounds i32, ptr %srow4, i64 %ss4_64
  %j4_n = add nuw nsw i32 %j4, 1
  br label %j4_loop

exit:
  ret void
}


; Direct DC-only 2D IDCT + Add (skips coefficient scan when caller knows eob == 1)
define void @avm_v15_idct2d_dc_add_8bit(i32 %dc_in, ptr %dst, i32 %stride, i32 %tx_idx) {
entry:
  %sh_i0 = mul i32 %tx_idx, 2
  %sh_i1 = add i32 %sh_i0, 1
  %sh0_p = getelementptr inbounds [10 x i32], ptr @avm_v15_idct_shifts, i64 0, i32 %sh_i0
  %sh1_p = getelementptr inbounds [10 x i32], ptr @avm_v15_idct_shifts, i64 0, i32 %sh_i1
  %shift1 = load i32, ptr %sh0_p, align 4
  %shift2 = load i32, ptr %sh1_p, align 4
  %dc_raw = call i32 @clamp_i32(i32 %dc_in, i32 -32768, i32 32767)
  %dc_p1_0 = shl nsw i32 %dc_raw, 6
  %s1m1 = sub i32 %shift1, 1
  %off1 = shl i32 1, %s1m1
  %dc_p1_1 = add i32 %dc_p1_0, %off1
  %dc_p1_2 = ashr i32 %dc_p1_1, %shift1
  %dc_p1 = call i32 @clamp_i32(i32 %dc_p1_2, i32 -32768, i32 32767)
  %dc_p2_0 = shl nsw i32 %dc_p1, 6
  %s2m1 = sub i32 %shift2, 1
  %off2 = shl i32 1, %s2m1
  %dc_p2_1 = add i32 %dc_p2_0, %off2
  %dc_p2_2 = ashr i32 %dc_p2_1, %shift2
  %dc_val = call i32 @clamp_i32(i32 %dc_p2_2, i32 -256, i32 255)
  %dc_z = icmp eq i32 %dc_val, 0
  br i1 %dc_z, label %exit, label %apply
apply:
  %n = shl i32 4, %tx_idx
  %st64 = sext i32 %stride to i64
  %is4 = icmp eq i32 %tx_idx, 0
  br i1 %is4, label %a4_init, label %a8_init
a4_init:
  %v4_i = insertelement <4 x i32> poison, i32 %dc_val, i64 0
  %v4 = shufflevector <4 x i32> %v4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %a4
a4:
  %y4 = phi i32 [ 0, %a4_init ], [ %y4_n, %a4_b ]
  %dp4 = phi ptr [ %dst, %a4_init ], [ %dp4_n, %a4_b ]
  %y4d = icmp sge i32 %y4, 4
  br i1 %y4d, label %exit, label %a4_b
a4_b:
  %d4_8 = load <4 x i8>, ptr %dp4, align 1
  %d4 = zext <4 x i8> %d4_8 to <4 x i32>
  %s4 = add nsw <4 x i32> %d4, %v4
  %c4_0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %s4, <4 x i32> zeroinitializer)
  %c4_1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %c4_0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %o4 = trunc <4 x i32> %c4_1 to <4 x i8>
  store <4 x i8> %o4, ptr %dp4, align 1
  %dp4_n = getelementptr inbounds i8, ptr %dp4, i64 %st64
  %y4_n = add nuw nsw i32 %y4, 1
  br label %a4
a8_init:
  %v8_i = insertelement <8 x i32> poison, i32 %dc_val, i64 0
  %v8 = shufflevector <8 x i32> %v8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  br label %a8y
a8y:
  %y8 = phi i32 [ 0, %a8_init ], [ %y8_n, %a8y_l ]
  %dp8 = phi ptr [ %dst, %a8_init ], [ %dp8_n, %a8y_l ]
  %y8d = icmp sge i32 %y8, %n
  br i1 %y8d, label %exit, label %a8x
a8x:
  %x8 = phi i32 [ 0, %a8y ], [ %x8_n, %a8x_b ]
  %x8d = icmp sge i32 %x8, %n
  br i1 %x8d, label %a8y_l, label %a8x_b
a8x_b:
  %x8_64 = zext i32 %x8 to i64
  %dx8 = getelementptr inbounds i8, ptr %dp8, i64 %x8_64
  %d8_8 = load <8 x i8>, ptr %dx8, align 1
  %d8 = zext <8 x i8> %d8_8 to <8 x i32>
  %s8 = add nsw <8 x i32> %d8, %v8
  %c8_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s8, <8 x i32> zeroinitializer)
  %c8_1 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c8_0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>)
  %o8 = trunc <8 x i32> %c8_1 to <8 x i8>
  store <8 x i8> %o8, ptr %dx8, align 1
  %x8_n = add nuw nsw i32 %x8, 8
  br label %a8x
a8y_l:
  %dp8_n = getelementptr inbounds i8, ptr %dp8, i64 %st64
  %y8_n = add nuw nsw i32 %y8, 1
  br label %a8y
exit:
  ret void
}


; Exact AVM v15.0.0 2D Inverse DCT + Add to 8-bit destination block
; Optimized: SIMD bounding-box scan, DC-only fast path, pruned Pass1/Pass2, SIMD add-to-dst
; tx_idx: 0=4x4, 1=8x8, 2=16x16, 3=32x32, 4=64x64
define void @avm_v15_idct2d_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %tx_idx) {
entry:
  %block = alloca [1024 x i32], align 16
  %tmp   = alloca [1024 x i32], align 16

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

  %st64 = sext i32 %stride to i64
  %nz64 = sext i32 %nz to i64
  br i1 %is4, label %scan4, label %scan8

; --- SIMD clamp + bounding-box scan for 4x4 ---
scan4:
  br label %s4r
s4r:
  %r4 = phi i32 [ 0, %scan4 ], [ %r4_n, %s4r_b ]
  %mr4 = phi i32 [ -1, %scan4 ], [ %mr4_n, %s4r_b ]
  %s4d = icmp sge i32 %r4, 4
  br i1 %s4d, label %scan4_done, label %s4r_b
s4r_b:
  %r4_off = shl i32 %r4, 2
  %r4_off64 = zext i32 %r4_off to i64
  %pq4 = getelementptr inbounds i32, ptr %dqcoeff, i64 %r4_off64
  %pb4 = getelementptr inbounds i32, ptr %block, i64 %r4_off64
  %vq4 = load <4 x i32>, ptr %pq4, align 4
  %vc4_0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %vq4, <4 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %vc4 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %vc4_0, <4 x i32> <i32 32767, i32 32767, i32 32767, i32 32767>)
  store <4 x i32> %vc4, ptr %pb4, align 16
  %or4 = call i32 @llvm.vector.reduce.or.v4i32(<4 x i32> %vc4)
  %nz4 = icmp ne i32 %or4, 0
  %mr4_n = select i1 %nz4, i32 %r4, i32 %mr4
  %r4_n = add nuw nsw i32 %r4, 1
  br label %s4r
scan4_done:
  %allz4 = icmp slt i32 %mr4, 0
  br i1 %allz4, label %exit, label %chk_dc4
chk_dc4:
  %r0_only4 = icmp eq i32 %mr4, 0
  br i1 %r0_only4, label %chk_dc4_c, label %run_gen4
chk_dc4_c:
  %p4_1 = getelementptr inbounds i32, ptr %block, i64 1
  %p4_2 = getelementptr inbounds i32, ptr %block, i64 2
  %p4_3 = getelementptr inbounds i32, ptr %block, i64 3
  %b4_1 = load i32, ptr %p4_1, align 4
  %b4_2 = load i32, ptr %p4_2, align 4
  %b4_3 = load i32, ptr %p4_3, align 4
  %b4_o1 = or i32 %b4_1, %b4_2
  %b4_o = or i32 %b4_o1, %b4_3
  %is_dc4 = icmp eq i32 %b4_o, 0
  br i1 %is_dc4, label %dc_only, label %run_gen4
run_gen4:
  %l1_4 = add nuw nsw i32 %mr4, 1
  call void @avm_v15_idct1d_mat(ptr %block, ptr %tmp, ptr %mat, i32 4, i32 4, i32 4, i32 %l1_4, i32 %shift1, i32 -32768, i32 32767)
  call void @avm_v15_idct1d_mat(ptr %tmp, ptr %block, ptr %mat, i32 4, i32 %l1_4, i32 %l1_4, i32 4, i32 %shift2, i32 -256, i32 255)
  br label %add4_loop

add4_loop:
  %ay4 = phi i32 [ 0, %run_gen4 ], [ %ay4_n, %add4_b ]
  %adp4 = phi ptr [ %dst, %run_gen4 ], [ %adp4_n, %add4_b ]
  %abp4 = phi ptr [ %block, %run_gen4 ], [ %abp4_n, %add4_b ]
  %ay4_d = icmp sge i32 %ay4, 4
  br i1 %ay4_d, label %exit, label %add4_b
add4_b:
  %res4 = load <4 x i32>, ptr %abp4, align 16
  %dst4_8 = load <4 x i8>, ptr %adp4, align 1
  %dst4 = zext <4 x i8> %dst4_8 to <4 x i32>
  %sum4 = add nsw <4 x i32> %dst4, %res4
  %c4_0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %sum4, <4 x i32> zeroinitializer)
  %c4_1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %c4_0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %out4 = trunc <4 x i32> %c4_1 to <4 x i8>
  store <4 x i8> %out4, ptr %adp4, align 1
  %adp4_n = getelementptr inbounds i8, ptr %adp4, i64 %st64
  %abp4_n = getelementptr inbounds i32, ptr %abp4, i64 4
  %ay4_n = add nuw nsw i32 %ay4, 1
  br label %add4_loop

; --- SIMD clamp + bounding-box scan for 8x8, 16x16, 32x32, 64x64 ---
scan8:
  br label %s8r
s8r:
  %r8 = phi i32 [ 0, %scan8 ], [ %r8_n, %s8r_l ]
  %mr8 = phi i32 [ -1, %scan8 ], [ %mr8_out, %s8r_l ]
  %mc8 = phi i32 [ 0, %scan8 ], [ %mc8_out, %s8r_l ]
  %s8rd = icmp sge i32 %r8, %nz
  br i1 %s8rd, label %scan8_done, label %s8c_init
s8c_init:
  %r8_off = mul i32 %r8, %nz
  %r8_off64 = zext i32 %r8_off to i64
  %pq8_r = getelementptr inbounds i32, ptr %dqcoeff, i64 %r8_off64
  %pb8_r = getelementptr inbounds i32, ptr %block, i64 %r8_off64
  br label %s8c
s8c:
  %c8 = phi i32 [ 0, %s8c_init ], [ %c8_n, %s8c_b ]
  %mr8_c = phi i32 [ %mr8, %s8c_init ], [ %mr8_cn, %s8c_b ]
  %mc8_c = phi i32 [ %mc8, %s8c_init ], [ %mc8_cn, %s8c_b ]
  %s8cd = icmp sge i32 %c8, %nz
  br i1 %s8cd, label %s8r_l, label %s8c_b
s8c_b:
  %c8_64 = zext i32 %c8 to i64
  %pq8 = getelementptr inbounds i32, ptr %pq8_r, i64 %c8_64
  %pb8 = getelementptr inbounds i32, ptr %pb8_r, i64 %c8_64
  %vq8 = load <8 x i32>, ptr %pq8, align 4
  %vc8_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %vq8, <8 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %vc8 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %vc8_0, <8 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>)
  store <8 x i32> %vc8, ptr %pb8, align 16
  %or8 = call i32 @llvm.vector.reduce.or.v8i32(<8 x i32> %vc8)
  %nz8 = icmp ne i32 %or8, 0
  %c8_end = add nuw nsw i32 %c8, 8
  %mc8_m = call i32 @llvm.smax.i32(i32 %mc8_c, i32 %c8_end)
  %mr8_cn = select i1 %nz8, i32 %r8, i32 %mr8_c
  %mc8_cn = select i1 %nz8, i32 %mc8_m, i32 %mc8_c
  %c8_n = add nuw nsw i32 %c8, 8
  br label %s8c
s8r_l:
  %mr8_out = phi i32 [ %mr8_c, %s8c ]
  %mc8_out = phi i32 [ %mc8_c, %s8c ]
  %r8_n = add nuw nsw i32 %r8, 1
  br label %s8r

scan8_done:
  %allz8 = icmp slt i32 %mr8, 0
  br i1 %allz8, label %exit, label %chk_dc8
chk_dc8:
  %r0_only8 = icmp eq i32 %mr8, 0
  %c0_only8 = icmp sle i32 %mc8, 8
  %dc_cand8 = and i1 %r0_only8, %c0_only8
  br i1 %dc_cand8, label %chk_dc8_c, label %run_gen8
chk_dc8_c:
  %v0_8 = load <8 x i32>, ptr %block, align 16
  %v0_m = insertelement <8 x i32> %v0_8, i32 0, i64 0
  %or_dc8 = call i32 @llvm.vector.reduce.or.v8i32(<8 x i32> %v0_m)
  %is_dc8 = icmp eq i32 %or_dc8, 0
  br i1 %is_dc8, label %dc_only, label %run_gen8

; --- DC-only fast path (all sizes 4x4 .. 64x64) ---
dc_only:
  %dc_raw = load i32, ptr %block, align 16
  %dc_p1_0 = shl nsw i32 %dc_raw, 6
  %s1m1_dc = sub i32 %shift1, 1
  %off1_dc = shl i32 1, %s1m1_dc
  %dc_p1_1 = add i32 %dc_p1_0, %off1_dc
  %dc_p1_2 = ashr i32 %dc_p1_1, %shift1
  %dc_p1 = call i32 @clamp_i32(i32 %dc_p1_2, i32 -32768, i32 32767)
  %dc_p2_0 = shl nsw i32 %dc_p1, 6
  %s2m1_dc = sub i32 %shift2, 1
  %off2_dc = shl i32 1, %s2m1_dc
  %dc_p2_1 = add i32 %dc_p2_0, %off2_dc
  %dc_p2_2 = ashr i32 %dc_p2_1, %shift2
  %dc_val = call i32 @clamp_i32(i32 %dc_p2_2, i32 -256, i32 255)
  %dc_z = icmp eq i32 %dc_val, 0
  br i1 %dc_z, label %exit, label %dc_apply
dc_apply:
  br i1 %is4, label %dc_a4_init, label %dc_a8_init
dc_a4_init:
  %vdc4_i = insertelement <4 x i32> poison, i32 %dc_val, i64 0
  %vdc4 = shufflevector <4 x i32> %vdc4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %dc_a4
dc_a4:
  %dy4 = phi i32 [ 0, %dc_a4_init ], [ %dy4_n, %dc_a4_b ]
  %ddp4 = phi ptr [ %dst, %dc_a4_init ], [ %ddp4_n, %dc_a4_b ]
  %dy4_d = icmp sge i32 %dy4, 4
  br i1 %dy4_d, label %exit, label %dc_a4_b
dc_a4_b:
  %dp4_8 = load <4 x i8>, ptr %ddp4, align 1
  %dp4_32 = zext <4 x i8> %dp4_8 to <4 x i32>
  %ds4 = add nsw <4 x i32> %dp4_32, %vdc4
  %dc4_0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %ds4, <4 x i32> zeroinitializer)
  %dc4_1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %dc4_0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %do4 = trunc <4 x i32> %dc4_1 to <4 x i8>
  store <4 x i8> %do4, ptr %ddp4, align 1
  %ddp4_n = getelementptr inbounds i8, ptr %ddp4, i64 %st64
  %dy4_n = add nuw nsw i32 %dy4, 1
  br label %dc_a4
dc_a8_init:
  %vdc8_i = insertelement <8 x i32> poison, i32 %dc_val, i64 0
  %vdc8 = shufflevector <8 x i32> %vdc8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  br label %dc_a8y
dc_a8y:
  %dy8 = phi i32 [ 0, %dc_a8_init ], [ %dy8_n, %dc_a8y_l ]
  %ddp8 = phi ptr [ %dst, %dc_a8_init ], [ %ddp8_n, %dc_a8y_l ]
  %dy8_d = icmp sge i32 %dy8, %n
  br i1 %dy8_d, label %exit, label %dc_a8x
dc_a8x:
  %dx8 = phi i32 [ 0, %dc_a8y ], [ %dx8_n, %dc_a8x_b ]
  %dx8_d = icmp sge i32 %dx8, %n
  br i1 %dx8_d, label %dc_a8y_l, label %dc_a8x_b
dc_a8x_b:
  %dx8_64 = zext i32 %dx8 to i64
  %ddx8 = getelementptr inbounds i8, ptr %ddp8, i64 %dx8_64
  %dp8_8 = load <8 x i8>, ptr %ddx8, align 1
  %dp8_32 = zext <8 x i8> %dp8_8 to <8 x i32>
  %ds8 = add nsw <8 x i32> %dp8_32, %vdc8
  %dc8_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %ds8, <8 x i32> zeroinitializer)
  %dc8_1 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %dc8_0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>)
  %do8 = trunc <8 x i32> %dc8_1 to <8 x i8>
  store <8 x i8> %do8, ptr %ddx8, align 1
  %dx8_n = add nuw nsw i32 %dx8, 8
  br label %dc_a8x
dc_a8y_l:
  %ddp8_n = getelementptr inbounds i8, ptr %ddp8, i64 %st64
  %dy8_n = add nuw nsw i32 %dy8, 1
  br label %dc_a8y

; --- General pruned Pass 1 + Pass 2 for 8x8, 16x16, 32x32, 64x64 ---
run_gen8:
  %l1_8 = add nuw nsw i32 %mr8, 1
  call void @avm_v15_idct1d_mat(ptr %block, ptr %tmp, ptr %mat, i32 %nz, i32 %mc8, i32 %nz, i32 %l1_8, i32 %shift1, i32 -32768, i32 32767)
  call void @avm_v15_idct1d_mat(ptr %tmp, ptr %block, ptr %mat, i32 %nz, i32 %l1_8, i32 %l1_8, i32 %nz, i32 %shift2, i32 -256, i32 255)
  br i1 %is64, label %add64_y, label %add8_y

; SIMD add for 8x8, 16x16, 32x32
add8_y:
  %ay8 = phi i32 [ 0, %run_gen8 ], [ %ay8_n, %add8_yl ]
  %adp8 = phi ptr [ %dst, %run_gen8 ], [ %adp8_n, %add8_yl ]
  %abp8 = phi ptr [ %block, %run_gen8 ], [ %abp8_n, %add8_yl ]
  %ay8_d = icmp sge i32 %ay8, %nz
  br i1 %ay8_d, label %exit, label %add8_x
add8_x:
  %ax8 = phi i32 [ 0, %add8_y ], [ %ax8_n, %add8_xb ]
  %ax8_d = icmp sge i32 %ax8, %nz
  br i1 %ax8_d, label %add8_yl, label %add8_xb
add8_xb:
  %ax8_64 = zext i32 %ax8 to i64
  %pb_x = getelementptr inbounds i32, ptr %abp8, i64 %ax8_64
  %pd_x = getelementptr inbounds i8, ptr %adp8, i64 %ax8_64
  %res8 = load <8 x i32>, ptr %pb_x, align 16
  %d8_8 = load <8 x i8>, ptr %pd_x, align 1
  %d8_32 = zext <8 x i8> %d8_8 to <8 x i32>
  %sum8 = add nsw <8 x i32> %d8_32, %res8
  %ac8_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %sum8, <8 x i32> zeroinitializer)
  %ac8_1 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %ac8_0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>)
  %out8 = trunc <8 x i32> %ac8_1 to <8 x i8>
  store <8 x i8> %out8, ptr %pd_x, align 1
  %ax8_n = add nuw nsw i32 %ax8, 8
  br label %add8_x
add8_yl:
  %adp8_n = getelementptr inbounds i8, ptr %adp8, i64 %st64
  %abp8_n = getelementptr inbounds i32, ptr %abp8, i64 %nz64
  %ay8_n = add nuw nsw i32 %ay8, 1
  br label %add8_y

; SIMD add with 2x2 duplication for 64x64
add64_y:
  %ay64 = phi i32 [ 0, %run_gen8 ], [ %ay64_n, %add64_yl ]
  %adp64 = phi ptr [ %dst, %run_gen8 ], [ %adp64_n, %add64_yl ]
  %abp64 = phi ptr [ %block, %run_gen8 ], [ %abp64_n, %add64_yl ]
  %ay64_d = icmp sge i32 %ay64, 32
  br i1 %ay64_d, label %exit, label %add64_r
add64_r:
  %adp64_r1 = getelementptr inbounds i8, ptr %adp64, i64 %st64
  br label %add64_x
add64_x:
  %ax64 = phi i32 [ 0, %add64_r ], [ %ax64_n, %add64_xb ]
  %ax64_d = icmp sge i32 %ax64, 32
  br i1 %ax64_d, label %add64_yl, label %add64_xb
add64_xb:
  %ax64_64 = zext i32 %ax64 to i64
  %dx64_64 = shl i64 %ax64_64, 1
  %pb64 = getelementptr inbounds i32, ptr %abp64, i64 %ax64_64
  %res_raw = load <8 x i32>, ptr %pb64, align 16
  %res_lo = shufflevector <8 x i32> %res_raw, <8 x i32> poison, <8 x i32> <i32 0, i32 0, i32 1, i32 1, i32 2, i32 2, i32 3, i32 3>
  %res_hi = shufflevector <8 x i32> %res_raw, <8 x i32> poison, <8 x i32> <i32 4, i32 4, i32 5, i32 5, i32 6, i32 6, i32 7, i32 7>
  ; Row 2*y, pixels 2*x .. 2*x+15
  %p0l = getelementptr inbounds i8, ptr %adp64, i64 %dx64_64
  %p0h = getelementptr inbounds i8, ptr %p0l, i64 8
  %d0l_8 = load <8 x i8>, ptr %p0l, align 1
  %d0h_8 = load <8 x i8>, ptr %p0h, align 1
  %d0l = zext <8 x i8> %d0l_8 to <8 x i32>
  %d0h = zext <8 x i8> %d0h_8 to <8 x i32>
  %s0l = add nsw <8 x i32> %d0l, %res_lo
  %s0h = add nsw <8 x i32> %d0h, %res_hi
  %c0l_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s0l, <8 x i32> zeroinitializer)
  %c0l_1 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c0l_0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>)
  %c0h_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s0h, <8 x i32> zeroinitializer)
  %c0h_1 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c0h_0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>)
  %o0l = trunc <8 x i32> %c0l_1 to <8 x i8>
  %o0h = trunc <8 x i32> %c0h_1 to <8 x i8>
  store <8 x i8> %o0l, ptr %p0l, align 1
  store <8 x i8> %o0h, ptr %p0h, align 1
  ; Row 2*y+1, pixels 2*x .. 2*x+15
  %p1l = getelementptr inbounds i8, ptr %adp64_r1, i64 %dx64_64
  %p1h = getelementptr inbounds i8, ptr %p1l, i64 8
  %d1l_8 = load <8 x i8>, ptr %p1l, align 1
  %d1h_8 = load <8 x i8>, ptr %p1h, align 1
  %d1l = zext <8 x i8> %d1l_8 to <8 x i32>
  %d1h = zext <8 x i8> %d1h_8 to <8 x i32>
  %s1l = add nsw <8 x i32> %d1l, %res_lo
  %s1h = add nsw <8 x i32> %d1h, %res_hi
  %c1l_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s1l, <8 x i32> zeroinitializer)
  %c1l_1 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c1l_0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>)
  %c1h_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %s1h, <8 x i32> zeroinitializer)
  %c1h_1 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %c1h_0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>)
  %o1l = trunc <8 x i32> %c1l_1 to <8 x i8>
  %o1h = trunc <8 x i32> %c1h_1 to <8 x i8>
  store <8 x i8> %o1l, ptr %p1l, align 1
  store <8 x i8> %o1h, ptr %p1h, align 1
  %ax64_n = add nuw nsw i32 %ax64, 8
  br label %add64_x
add64_yl:
  %st2_64 = shl i64 %st64, 1
  %adp64_n = getelementptr inbounds i8, ptr %adp64, i64 %st2_64
  %abp64_n = getelementptr inbounds i32, ptr %abp64, i64 32
  %ay64_n = add nuw nsw i32 %ay64, 1
  br label %add64_y

exit:
  ret void
}


; Exact AVM v15.0.0 2:1 / 1:2 Rectangular 2D IDCT + Residual Add (8-bit)
; lw, lh in 0..4 (|lw - lh| == 1): 4x8, 8x4, 8x16, 16x8, 16x32, 32x16, 32x64, 64x32
; dqcoeff is in dav2d col-major layout: dqcoeff[x * sh + y] (x in 0..sw-1, y in 0..sh-1)
@avm_v15_tx_shift_wh = private constant [50 x i8] [
  i8 7, i8 10,  i8 7, i8 10,  i8 6, i8 12,  i8 7, i8 11,  i8 6, i8 13,
  i8 7, i8 10,  i8 7, i8 11,  i8 7, i8 11,  i8 6, i8 13,  i8 6, i8 12,
  i8 6, i8 12,  i8 7, i8 11,  i8 6, i8 13,  i8 6, i8 12,  i8 6, i8 13,
  i8 7, i8 11,  i8 6, i8 13,  i8 6, i8 12,  i8 6, i8 13,  i8 6, i8 12,
  i8 6, i8 13,  i8 6, i8 12,  i8 6, i8 13,  i8 6, i8 12,  i8 6, i8 13
], align 1

define internal void @avm_v15_itx1d_id_t(ptr %src, ptr %dst, i32 %n, i32 %lines,
                                         i32 %shift, i32 %cmin, i32 %cmax) {
entry:
  %is4  = icmp eq i32 %n, 4
  %is8  = icmp eq i32 %n, 8
  %is16 = icmp eq i32 %n, 16
  %sc0  = select i1 %is16, i32 256, i32 362
  %sc1  = select i1 %is8,  i32 181, i32 %sc0
  %sc   = select i1 %is4,  i32 128, i32 %sc1
  %sm1  = sub i32 %shift, 1
  %rnd  = shl i32 1, %sm1
  br label %l_loop

l_loop:
  %l = phi i32 [ 0, %entry ], [ %l_n, %l_end ]
  %l_done = icmp sge i32 %l, %lines
  br i1 %l_done, label %done, label %i_loop

i_loop:
  %i = phi i32 [ 0, %l_loop ], [ %i_n, %i_loop ]
  %si0 = mul i32 %l, %n
  %si  = add i32 %si0, %i
  %si64 = zext i32 %si to i64
  %ps = getelementptr inbounds i32, ptr %src, i64 %si64
  %v0 = load i32, ptr %ps, align 4
  %vm = mul nsw i32 %v0, %sc
  %va = add nsw i32 %vm, %rnd
  %vs = ashr i32 %va, %shift
  %vc = call i32 @clamp_i32(i32 %vs, i32 %cmin, i32 %cmax)
  %di0 = mul i32 %i, %lines
  %di  = add i32 %di0, %l
  %di64 = zext i32 %di to i64
  %pd = getelementptr inbounds i32, ptr %dst, i64 %di64
  store i32 %vc, ptr %pd, align 4
  %i_n = add nuw nsw i32 %i, 1
  %i_c = icmp slt i32 %i_n, %n
  br i1 %i_c, label %i_loop, label %l_end

l_end:
  %l_n = add nuw nsw i32 %l, 1
  br label %l_loop

done:
  ret void
}

define void @avm_v15_idct2d_wh_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %lw, i32 %lh) {
entry:
  tail call void @avm_v15_itx2d_wh_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %lw, i32 %lh, i32 0, i32 0)
  ret void
}

define void @avm_v15_itx2d_wh_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %lw, i32 %lh, i32 %tx_hor, i32 %tx_ver) {
entry:
  %block = alloca [1024 x i32], align 16
  %tmp   = alloca [1024 x i32], align 16
  %w     = shl i32 4, %lw
  %h     = shl i32 4, %lh
  %w_gt  = icmp sgt i32 %w, 32
  %h_gt  = icmp sgt i32 %h, 32
  %sw    = select i1 %w_gt, i32 32, i32 %w
  %sh    = select i1 %h_gt, i32 32, i32 %h
  %sum_l = add i32 %lw, %lh
  %r2_b  = and i32 %sum_l, 1
  %is_r2 = icmp ne i32 %r2_b, 0
  %lw_c5 = call i32 @clamp_i32(i32 %lw, i32 0, i32 4)
  %lh_c5 = call i32 @clamp_i32(i32 %lh, i32 0, i32 4)
  %tsi0  = mul i32 %lw_c5, 5
  %tsi1  = add i32 %tsi0, %lh_c5
  %tsi2  = shl i32 %tsi1, 1
  %tsi3  = add i32 %tsi2, 1
  %tsi2_64 = zext i32 %tsi2 to i64
  %tsi3_64 = zext i32 %tsi3 to i64
  %p_sh1 = getelementptr inbounds [50 x i8], ptr @avm_v15_tx_shift_wh, i64 0, i64 %tsi2_64
  %p_sh2 = getelementptr inbounds [50 x i8], ptr @avm_v15_tx_shift_wh, i64 0, i64 %tsi3_64
  %sh1_8 = load i8, ptr %p_sh1, align 1
  %sh2_8 = load i8, ptr %p_sh2, align 1
  %sh1   = zext i8 %sh1_8 to i32
  %sh2   = zext i8 %sh2_8 to i32
  ; Select 1D IDCT matrices for sw (lw) and sh (lh)
  %w_is4  = icmp eq i32 %sw, 4
  %w_is8  = icmp eq i32 %sw, 8
  %w_is16 = icmp eq i32 %sw, 16
  %mw1    = select i1 %w_is4,  ptr @avm_v15_idct_mat4,  ptr @avm_v15_idct_mat32
  %mw2    = select i1 %w_is8,  ptr @avm_v15_idct_mat8,  ptr %mw1
  %mat_w  = select i1 %w_is16, ptr @avm_v15_idct_mat16, ptr %mw2
  %h_is4  = icmp eq i32 %sh, 4
  %h_is8  = icmp eq i32 %sh, 8
  %h_is16 = icmp eq i32 %sh, 16
  %mh1    = select i1 %h_is4,  ptr @avm_v15_idct_mat4,  ptr @avm_v15_idct_mat32
  %mh2    = select i1 %h_is8,  ptr @avm_v15_idct_mat8,  ptr %mh1
  %mat_h  = select i1 %h_is16, ptr @avm_v15_idct_mat16, ptr %mh2
  %st64   = sext i32 %stride to i64
  br label %prep_y

prep_y:
  %py = phi i32 [ 0, %entry ], [ %py_n, %prep_ye ]
  %py_d = icmp sge i32 %py, %sh
  br i1 %py_d, label %run_2d, label %prep_x

prep_x:
  %px = phi i32 [ 0, %prep_y ], [ %px_n, %prep_x ]
  %src_i0 = mul i32 %px, %sh
  %src_i  = add i32 %src_i0, %py
  %src_64 = zext i32 %src_i to i64
  %ps     = getelementptr inbounds i32, ptr %dqcoeff, i64 %src_64
  %v0     = load i32, ptr %ps, align 4
  %vc     = call i32 @clamp_i32(i32 %v0, i32 -32768, i32 32767)
  %vm     = mul nsw i32 %vc, 181
  %vp     = add nsw i32 %vm, 128
  %vs     = ashr i32 %vp, 8
  %vf     = select i1 %is_r2, i32 %vs, i32 %vc
  %dst_i0 = mul i32 %py, %sw
  %dst_i  = add i32 %dst_i0, %px
  %dst_64 = zext i32 %dst_i to i64
  %pb     = getelementptr inbounds [1024 x i32], ptr %block, i64 0, i64 %dst_64
  store i32 %vf, ptr %pb, align 4
  %px_n   = add nuw nsw i32 %px, 1
  %px_c   = icmp slt i32 %px_n, %sw
  br i1 %px_c, label %prep_x, label %prep_ye

prep_ye:
  %py_n = add nuw nsw i32 %py, 1
  br label %prep_y

run_2d:
  %h_is_dct = icmp eq i32 %tx_hor, 0
  br i1 %h_is_dct, label %p1_dct, label %p1_chk_id

p1_dct:
  call void @avm_v15_idct1d_mat(ptr %block, ptr %tmp, ptr %mat_w, i32 %sw, i32 %sw, i32 %sw, i32 %sh, i32 %sh1, i32 -32768, i32 32767)
  br label %p2_disp

p1_chk_id:
  %h_is_id = icmp eq i32 %tx_hor, 3
  br i1 %h_is_id, label %p1_id, label %p1_gen

p1_id:
  call void @avm_v15_itx1d_id_t(ptr %block, ptr %tmp, i32 %sw, i32 %sh, i32 %sh1, i32 -32768, i32 32767)
  br label %p2_disp

p1_gen:
  %lw_c = call i32 @clamp_i32(i32 %lw, i32 0, i32 2)
  %mw_g = call ptr @avm_pick_tx_mat(i32 %lw_c, i32 %tx_hor)
  call void @avm_v15_itx1d_gen(ptr %block, ptr %tmp, ptr %mw_g, i32 %sw, i32 %sw, i32 %sh, i32 %sh1, i32 -32768, i32 32767)
  br label %p2_disp

p2_disp:
  %v_is_dct = icmp eq i32 %tx_ver, 0
  br i1 %v_is_dct, label %p2_dct, label %p2_chk_id

p2_dct:
  call void @avm_v15_idct1d_mat(ptr %tmp, ptr %block, ptr %mat_h, i32 %sh, i32 %sh, i32 %sh, i32 %sw, i32 %sh2, i32 -256, i32 255)
  br label %p2_done

p2_chk_id:
  %v_is_id = icmp eq i32 %tx_ver, 3
  br i1 %v_is_id, label %p2_id, label %p2_gen

p2_id:
  call void @avm_v15_itx1d_id_t(ptr %tmp, ptr %block, i32 %sh, i32 %sw, i32 %sh2, i32 -256, i32 255)
  br label %p2_done

p2_gen:
  %lh_c = call i32 @clamp_i32(i32 %lh, i32 0, i32 2)
  %mh_g = call ptr @avm_pick_tx_mat(i32 %lh_c, i32 %tx_ver)
  call void @avm_v15_itx1d_gen(ptr %tmp, ptr %block, ptr %mh_g, i32 %sh, i32 %sh, i32 %sw, i32 %sh2, i32 -256, i32 255)
  br label %p2_done

p2_done:
  br i1 %w_gt, label %add_w64_y, label %chk_h64

chk_h64:
  br i1 %h_gt, label %add_h64_y, label %add_norm_y

add_norm_y:
  %ay = phi i32 [ 0, %chk_h64 ], [ %ay_n, %add_norm_ye ]
  %ayd = icmp sge i32 %ay, %sh
  br i1 %ayd, label %done, label %add_norm_x
add_norm_x:
  %ax = phi i32 [ 0, %add_norm_y ], [ %ax_n, %add_norm_x ]
  %bi0 = mul i32 %ay, %sw
  %bi  = add i32 %bi0, %ax
  %bi64 = zext i32 %bi to i64
  %pb_a = getelementptr inbounds [1024 x i32], ptr %block, i64 0, i64 %bi64
  %rv   = load i32, ptr %pb_a, align 4
  %ay64 = zext i32 %ay to i64
  %ax64 = zext i32 %ax to i64
  %do0  = mul i64 %ay64, %st64
  %do1  = add i64 %do0, %ax64
  %pd   = getelementptr inbounds i8, ptr %dst, i64 %do1
  %dv8  = load i8, ptr %pd, align 1
  %dv   = zext i8 %dv8 to i32
  %sv   = add nsw i32 %dv, %rv
  %cv   = call i32 @clamp_i32(i32 %sv, i32 0, i32 255)
  %ov   = trunc i32 %cv to i8
  store i8 %ov, ptr %pd, align 1
  %ax_n = add nuw nsw i32 %ax, 1
  %ax_c = icmp slt i32 %ax_n, %sw
  br i1 %ax_c, label %add_norm_x, label %add_norm_ye
add_norm_ye:
  %ay_n = add nuw nsw i32 %ay, 1
  br label %add_norm_y

add_w64_y:
  %wy = phi i32 [ 0, %p2_done ], [ %wy_n, %add_w64_ye ]
  %wyd = icmp sge i32 %wy, 32
  br i1 %wyd, label %done, label %add_w64_x
add_w64_x:
  %wx = phi i32 [ 0, %add_w64_y ], [ %wx_n, %add_w64_x ]
  %wbi0 = shl i32 %wy, 5
  %wbi  = add i32 %wbi0, %wx
  %wbi64 = zext i32 %wbi to i64
  %wpb  = getelementptr inbounds [1024 x i32], ptr %block, i64 0, i64 %wbi64
  %wrv  = load i32, ptr %wpb, align 4
  %wy64 = zext i32 %wy to i64
  %wx2  = shl i32 %wx, 1
  %wx2_64 = zext i32 %wx2 to i64
  %wdo0 = mul i64 %wy64, %st64
  %wdo  = add i64 %wdo0, %wx2_64
  %wpd0 = getelementptr inbounds i8, ptr %dst, i64 %wdo
  %wpd1 = getelementptr inbounds i8, ptr %wpd0, i64 1
  %wd0  = load i8, ptr %wpd0, align 1
  %wd1  = load i8, ptr %wpd1, align 1
  %wz0  = zext i8 %wd0 to i32
  %wz1  = zext i8 %wd1 to i32
  %ws0  = add nsw i32 %wz0, %wrv
  %ws1  = add nsw i32 %wz1, %wrv
  %wc0  = call i32 @clamp_i32(i32 %ws0, i32 0, i32 255)
  %wc1  = call i32 @clamp_i32(i32 %ws1, i32 0, i32 255)
  %wo0  = trunc i32 %wc0 to i8
  %wo1  = trunc i32 %wc1 to i8
  store i8 %wo0, ptr %wpd0, align 1
  store i8 %wo1, ptr %wpd1, align 1
  %wx_n = add nuw nsw i32 %wx, 1
  %wx_c = icmp slt i32 %wx_n, 32
  br i1 %wx_c, label %add_w64_x, label %add_w64_ye
add_w64_ye:
  %wy_n = add nuw nsw i32 %wy, 1
  br label %add_w64_y

add_h64_y:
  %hy = phi i32 [ 0, %chk_h64 ], [ %hy_n, %add_h64_ye ]
  %hyd = icmp sge i32 %hy, 32
  br i1 %hyd, label %done, label %add_h64_x
add_h64_x:
  %hx = phi i32 [ 0, %add_h64_y ], [ %hx_n, %add_h64_x ]
  %hbi0 = shl i32 %hy, 5
  %hbi  = add i32 %hbi0, %hx
  %hbi64 = zext i32 %hbi to i64
  %hpb  = getelementptr inbounds [1024 x i32], ptr %block, i64 0, i64 %hbi64
  %hrv  = load i32, ptr %hpb, align 4
  %hy2  = shl i32 %hy, 1
  %hy2_64 = zext i32 %hy2 to i64
  %hx64 = zext i32 %hx to i64
  %hdo0 = mul i64 %hy2_64, %st64
  %hdo  = add i64 %hdo0, %hx64
  %hpd0 = getelementptr inbounds i8, ptr %dst, i64 %hdo
  %hpd1 = getelementptr inbounds i8, ptr %hpd0, i64 %st64
  %hd0  = load i8, ptr %hpd0, align 1
  %hd1  = load i8, ptr %hpd1, align 1
  %hz0  = zext i8 %hd0 to i32
  %hz1  = zext i8 %hd1 to i32
  %hs0  = add nsw i32 %hz0, %hrv
  %hs1  = add nsw i32 %hz1, %hrv
  %hc0  = call i32 @clamp_i32(i32 %hs0, i32 0, i32 255)
  %hc1  = call i32 @clamp_i32(i32 %hs1, i32 0, i32 255)
  %ho0  = trunc i32 %hc0 to i8
  %ho1  = trunc i32 %hc1 to i8
  store i8 %ho0, ptr %hpd0, align 1
  store i8 %ho1, ptr %hpd1, align 1
  %hx_n = add nuw nsw i32 %hx, 1
  %hx_c = icmp slt i32 %hx_n, 32
  br i1 %hx_c, label %add_h64_x, label %add_h64_ye
add_h64_ye:
  %hy_n = add nuw nsw i32 %hy, 1
  br label %add_h64_y

done:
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
  %n_pos = icmp sgt i32 %n, 0
  %n_le64 = icmp sle i32 %n, 64
  %n_ok = and i1 %n_pos, %n_le64
  br i1 %n_ok, label %mode_chk, label %bad_n
bad_n:
  ret void
mode_chk:
  %mode = and i32 %mode_packed, 255
  %d_raw0 = lshr i32 %mode_packed, 8
  %d_raw = and i32 %d_raw0, 255
  %d_ok = icmp ule i32 %d_raw, 7
  %d_cl = select i1 %d_ok, i32 %d_raw, i32 0
  %has_d = icmp ne i32 %d_cl, 0
  %d_sub = sub i32 %d_cl, 4
  %ang_delta = select i1 %has_d, i32 %d_sub, i32 0
  %ad3 = mul i32 %ang_delta, 3
  %idif_bit0 = lshr i32 %mode_packed, 16
  %idif_bit = and i32 %idif_bit0, 1
  %use_idif = icmp ne i32 %idif_bit, 0
  switch i32 %mode, label %do_dc [
    i32 0,  label %do_dc
    i32 1,  label %do_dir
    i32 2,  label %do_dir
    i32 3,  label %do_dir
    i32 4,  label %do_dir
    i32 5,  label %do_dir
    i32 6,  label %do_dir
    i32 7,  label %do_dir
    i32 8,  label %do_dir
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
  br i1 %dy_done, label %dc_chk_ibp, label %dc_y_body

dc_chk_ibp:
  %sq_ibp_m = and i32 %mode_packed, 131072
  %sq_ibp_b = icmp ne i32 %sq_ibp_m, 0
  %sq_n4_b  = icmp ne i32 %n, 4
  %sq_ibp_ok = and i1 %sq_ibp_b, %sq_n4_b
  br i1 %sq_ibp_ok, label %dc_do_ibp, label %exit

dc_do_ibp:
  call void @avm_v15_dc_ibp_8bit(ptr %dst, i32 %stride, ptr %above, ptr %left, i32 %n, i32 %n, i32 %dcv, i32 %have_top, i32 %have_left)
  br label %exit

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
  call void @avm_v15_dir_pred_wh_8bit(ptr %dst, i32 %stride, ptr %above, ptr %left, i32 %top_left, i32 %n, i32 %n, i32 %mode_packed, i32 %have_top, i32 %have_left)
  br label %exit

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

; Fast clamped border copy into temporary stack buffer (eliminates per-pixel clamping on frame edges)
define internal void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h,
                                      ptr %pad, i32 %pad_stride, i32 %x0, i32 %y0, i32 %pw, i32 %ph) {
entry:
  %wm1 = sub i32 %ref_w, 1
  %hm1 = sub i32 %ref_h, 1
  %wm1_64 = sext i32 %wm1 to i64
  %neg_x0 = sub i32 0, %x0
  %nl0 = call i32 @llvm.smax.i32(i32 %neg_x0, i32 0)
  %n_left = call i32 @llvm.smin.i32(i32 %nl0, i32 %pw)
  %rs0 = sub i32 %ref_w, %x0
  %rs1 = call i32 @llvm.smax.i32(i32 %rs0, i32 0)
  %r_start = call i32 @llvm.smin.i32(i32 %rs1, i32 %pw)
  %n_right = sub i32 %pw, %r_start
  %n_mid = sub i32 %r_start, %n_left
  %nl64 = zext i32 %n_left to i64
  %rs64 = zext i32 %r_start to i64
  %nr64 = zext i32 %n_right to i64
  %nm64 = zext i32 %n_mid to i64
  %src_x = add i32 %x0, %n_left
  %src_x64 = sext i32 %src_x to i64
  %has_l = icmp sgt i32 %n_left, 0
  %has_m = icmp sgt i32 %n_mid, 0
  %has_r = icmp sgt i32 %n_right, 0
  %ps64 = sext i32 %pad_stride to i64
  br label %loop
loop:
  %y = phi i32 [ 0, %entry ], [ %y_n, %row_done ]
  %dp = phi ptr [ %pad, %entry ], [ %dp_n, %row_done ]
  %yd = icmp sge i32 %y, %ph
  br i1 %yd, label %exit, label %row
row:
  %ry0 = add i32 %y0, %y
  %ry1 = call i32 @llvm.smax.i32(i32 %ry0, i32 0)
  %sy = call i32 @llvm.smin.i32(i32 %ry1, i32 %hm1)
  %soff = mul i32 %sy, %ref_stride
  %soff64 = sext i32 %soff to i64
  %srow = getelementptr inbounds i8, ptr %ref, i64 %soff64
  br i1 %has_l, label %do_l, label %chk_m
do_l:
  %lv = load i8, ptr %srow, align 1
  call void @llvm.memset.p0.i64(ptr align 1 %dp, i8 %lv, i64 %nl64, i1 false)
  br label %chk_m
chk_m:
  br i1 %has_m, label %do_m, label %chk_r
do_m:
  %dm = getelementptr inbounds i8, ptr %dp, i64 %nl64
  %sm = getelementptr inbounds i8, ptr %srow, i64 %src_x64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dm, ptr align 1 %sm, i64 %nm64, i1 false)
  br label %chk_r
chk_r:
  br i1 %has_r, label %do_r, label %row_done
do_r:
  %dr = getelementptr inbounds i8, ptr %dp, i64 %rs64
  %srp = getelementptr inbounds i8, ptr %srow, i64 %wm1_64
  %rv = load i8, ptr %srp, align 1
  call void @llvm.memset.p0.i64(ptr align 1 %dr, i8 %rv, i64 %nr64, i1 false)
  br label %row_done
row_done:
  %dp_n = getelementptr inbounds i8, ptr %dp, i64 %ps64
  %y_n = add nuw nsw i32 %y, 1
  br label %loop
exit:
  ret void
}


; Fast in-bounds integer-pel copy (inline 128-bit/64-bit/32-bit SIMD, zero libc memmove call!)
define internal void @avm_mc_copy_fast(ptr %src, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh) {
entry:
  %ss64 = sext i32 %src_stride to i64
  %ds64 = sext i32 %dst_stride to i64
  %ge16 = icmp sge i32 %bw, 16
  br i1 %ge16, label %c16_y, label %chk8
chk8:
  %is8 = icmp eq i32 %bw, 8
  br i1 %is8, label %c8_y, label %chk4
chk4:
  %is4 = icmp eq i32 %bw, 4
  br i1 %is4, label %c4_y, label %cgen_y

c16_y:
  %y16 = phi i32 [ 0, %entry ], [ %y16_n, %c16_yn ]
  %s16 = phi ptr [ %src, %entry ], [ %s16_n, %c16_yn ]
  %d16 = phi ptr [ %dst, %entry ], [ %d16_n, %c16_yn ]
  %d16_e = icmp sge i32 %y16, %bh
  br i1 %d16_e, label %exit, label %c16_x
c16_x:
  %x16 = phi i32 [ 0, %c16_y ], [ %x16_n, %c16_xb ]
  %x16_d = icmp sge i32 %x16, %bw
  br i1 %x16_d, label %c16_yn, label %c16_xb
c16_xb:
  %x16_64 = zext i32 %x16 to i64
  %ps16 = getelementptr inbounds i8, ptr %s16, i64 %x16_64
  %pd16 = getelementptr inbounds i8, ptr %d16, i64 %x16_64
  %v16 = load <16 x i8>, ptr %ps16, align 1
  store <16 x i8> %v16, ptr %pd16, align 1
  %x16_n = add nuw nsw i32 %x16, 16
  br label %c16_x
c16_yn:
  %s16_n = getelementptr inbounds i8, ptr %s16, i64 %ss64
  %d16_n = getelementptr inbounds i8, ptr %d16, i64 %ds64
  %y16_n = add nuw nsw i32 %y16, 1
  br label %c16_y

c8_y:
  %y8 = phi i32 [ 0, %chk8 ], [ %y8_n, %c8_b ]
  %s8 = phi ptr [ %src, %chk8 ], [ %s8_n, %c8_b ]
  %d8 = phi ptr [ %dst, %chk8 ], [ %d8_n, %c8_b ]
  %d8_e = icmp sge i32 %y8, %bh
  br i1 %d8_e, label %exit, label %c8_b
c8_b:
  %v8 = load <8 x i8>, ptr %s8, align 1
  store <8 x i8> %v8, ptr %d8, align 1
  %s8_n = getelementptr inbounds i8, ptr %s8, i64 %ss64
  %d8_n = getelementptr inbounds i8, ptr %d8, i64 %ds64
  %y8_n = add nuw nsw i32 %y8, 1
  br label %c8_y

c4_y:
  %y4 = phi i32 [ 0, %chk4 ], [ %y4_n, %c4_b ]
  %s4 = phi ptr [ %src, %chk4 ], [ %s4_n, %c4_b ]
  %d4 = phi ptr [ %dst, %chk4 ], [ %d4_n, %c4_b ]
  %d4_e = icmp sge i32 %y4, %bh
  br i1 %d4_e, label %exit, label %c4_b
c4_b:
  %v4 = load <4 x i8>, ptr %s4, align 1
  store <4 x i8> %v4, ptr %d4, align 1
  %s4_n = getelementptr inbounds i8, ptr %s4, i64 %ss64
  %d4_n = getelementptr inbounds i8, ptr %d4, i64 %ds64
  %y4_n = add nuw nsw i32 %y4, 1
  br label %c4_y

cgen_y:
  %bw64 = zext i32 %bw to i64
  br label %loop
loop:
  %y = phi i32 [ 0, %cgen_y ], [ %y_n, %body ]
  %sp = phi ptr [ %src, %cgen_y ], [ %sp_n, %body ]
  %dp = phi ptr [ %dst, %cgen_y ], [ %dp_n, %body ]
  %done = icmp sge i32 %y, %bh
  br i1 %done, label %exit, label %body
body:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dp, ptr align 1 %sp, i64 %bw64, i1 false)
  %sp_n = getelementptr inbounds i8, ptr %sp, i64 %ss64
  %dp_n = getelementptr inbounds i8, ptr %dp, i64 %ds64
  %y_n = add nuw nsw i32 %y, 1
  br label %loop
exit:
  ret void
}


; Ultra-fast portable LLVM 23 USDOT 1D horizontal 8-tap/4-tap MC (lowers to ARM64 tbl.16b + usdot.4s!)
define internal void @avm_mc_h_usdot(ptr %src_m3, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %xf) {
entry:
  %h_i8 = call i32 @avm_mc_h_6tap_i8mm(ptr %src_m3, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %xf)
  %h_i8_ok = icmp ne i32 %h_i8, 0
  br i1 %h_i8_ok, label %exit, label %usdot_go
usdot_go:
  %f8_16 = load <8 x i16>, ptr %xf, align 2
  %f8_8 = trunc <8 x i16> %f8_16 to <8 x i8>
  %flo_8 = shufflevector <8 x i8> %f8_8, <8 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2, i32 3>
  %fhi_8 = shufflevector <8 x i8> %f8_8, <8 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 4, i32 5, i32 6, i32 7, i32 4, i32 5, i32 6, i32 7, i32 4, i32 5, i32 6, i32 7>
  %flo = sext <16 x i8> %flo_8 to <16 x i32>
  %fhi = sext <16 x i8> %fhi_8 to <16 x i32>
  %ss64 = sext i32 %src_stride to i64
  %ds64 = sext i32 %dst_stride to i64
  %is4 = icmp eq i32 %bw, 4
  br i1 %is4, label %row4_init, label %chk_16
chk_16:
  %ge16 = icmp sge i32 %bw, 16
  br i1 %ge16, label %row16, label %row8

; 16-pixel-wide 1D horizontal USDOT MC: 2 ldr q + 5 tbl.16b + 8 usdot.4s per 16 pixels!
row16:
  %y16 = phi i32 [ 0, %chk_16 ], [ %y16_n, %row16_n ]
  %sp16 = phi ptr [ %src_m3, %chk_16 ], [ %sp16_n, %row16_n ]
  %dp16 = phi ptr [ %dst, %chk_16 ], [ %dp16_n, %row16_n ]
  %yd16 = icmp sge i32 %y16, %bh
  br i1 %yd16, label %exit, label %col16
col16:
  %x16 = phi i32 [ 0, %row16 ], [ %x16_n, %col16_b ]
  %xd16 = icmp sge i32 %x16, %bw
  br i1 %xd16, label %row16_n, label %col16_b
col16_b:
  %x16_64 = zext i32 %x16 to i64
  %s16_0 = getelementptr inbounds i8, ptr %sp16, i64 %x16_64
  %s16_8 = getelementptr inbounds i8, ptr %s16_0, i64 8
  %raw0 = load volatile <16 x i8>, ptr %s16_0, align 1
  %raw1 = load volatile <16 x i8>, ptr %s16_8, align 1
  %u0_16 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 1, i32 2, i32 3, i32 4, i32 2, i32 3, i32 4, i32 5, i32 3, i32 4, i32 5, i32 6>
  %u1_16 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %u2_16 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %u3_16 = shufflevector <16 x i8> %raw1, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %u4_16 = shufflevector <16 x i8> %raw1, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %u0_32_16 = zext <16 x i8> %u0_16 to <16 x i32>
  %u1_32_16 = zext <16 x i8> %u1_16 to <16 x i32>
  %u2_32_16 = zext <16 x i8> %u2_16 to <16 x i32>
  %u3_32_16 = zext <16 x i8> %u3_16 to <16 x i32>
  %u4_32_16 = zext <16 x i8> %u4_16 to <16 x i32>
  %pA0_16 = mul nsw <16 x i32> %u0_32_16, %flo
  %pA1_16 = mul nsw <16 x i32> %u1_32_16, %fhi
  %sA0_16 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i32> %pA0_16)
  %sA_16  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sA0_16, <16 x i32> %pA1_16)
  %pB0_16 = mul nsw <16 x i32> %u1_32_16, %flo
  %pB1_16 = mul nsw <16 x i32> %u2_32_16, %fhi
  %sB0_16 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i32> %pB0_16)
  %sB_16  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sB0_16, <16 x i32> %pB1_16)
  %pC0_16 = mul nsw <16 x i32> %u2_32_16, %flo
  %pC1_16 = mul nsw <16 x i32> %u3_32_16, %fhi
  %sC0_16 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i32> %pC0_16)
  %sC_16  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sC0_16, <16 x i32> %pC1_16)
  %pD0_16 = mul nsw <16 x i32> %u3_32_16, %flo
  %pD1_16 = mul nsw <16 x i32> %u4_32_16, %fhi
  %sD0_16 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i32> %pD0_16)
  %sD_16  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sD0_16, <16 x i32> %pD1_16)
  %s8_0 = shufflevector <4 x i32> %sA_16, <4 x i32> %sB_16, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %s8_1 = shufflevector <4 x i32> %sC_16, <4 x i32> %sD_16, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %sh0_0 = ashr <8 x i32> %s8_0, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %sh0_1 = ashr <8 x i32> %s8_1, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %r1_0 = add nsw <8 x i32> %sh0_0, <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %r1_1 = add nsw <8 x i32> %sh0_1, <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %sh1_0 = ashr <8 x i32> %r1_0, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %sh1_1 = ashr <8 x i32> %r1_1, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %t16_0 = trunc <8 x i32> %sh1_0 to <8 x i16>
  %t16_1 = trunc <8 x i32> %sh1_1 to <8 x i16>
  %c0_0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t16_0, <8 x i16> zeroinitializer)
  %c1_0 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %c0_1 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t16_1, <8 x i16> zeroinitializer)
  %c1_1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_1, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %o8_0 = trunc <8 x i16> %c1_0 to <8 x i8>
  %o8_1 = trunc <8 x i16> %c1_1 to <8 x i8>
  %o16  = shufflevector <8 x i8> %o8_0, <8 x i8> %o8_1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %d16_p = getelementptr inbounds i8, ptr %dp16, i64 %x16_64
  store <16 x i8> %o16, ptr %d16_p, align 1
  %x16_n = add nuw nsw i32 %x16, 16
  br label %col16
row16_n:
  %sp16_n = getelementptr inbounds i8, ptr %sp16, i64 %ss64
  %dp16_n = getelementptr inbounds i8, ptr %dp16, i64 %ds64
  %y16_n = add nuw nsw i32 %y16, 1
  br label %row16

row8:
  %y = phi i32 [ 0, %chk_16 ], [ %y_n, %row8_n ]
  %sp = phi ptr [ %src_m3, %chk_16 ], [ %sp_n, %row8_n ]
  %dp = phi ptr [ %dst, %chk_16 ], [ %dp_n, %row8_n ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %exit, label %col8
col8:
  %x = phi i32 [ 0, %row8 ], [ %x_n, %col8_b ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %row8_n, label %col8_b
col8_b:
  %x64 = zext i32 %x to i64
  %s0p = getelementptr inbounds i8, ptr %sp, i64 %x64
  %raw = load volatile <16 x i8>, ptr %s0p, align 1
  %u0 = shufflevector <16 x i8> %raw, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 1, i32 2, i32 3, i32 4, i32 2, i32 3, i32 4, i32 5, i32 3, i32 4, i32 5, i32 6>
  %u1 = shufflevector <16 x i8> %raw, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %u2 = shufflevector <16 x i8> %raw, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %u0_32 = zext <16 x i8> %u0 to <16 x i32>
  %u1_32 = zext <16 x i8> %u1 to <16 x i32>
  %u2_32 = zext <16 x i8> %u2 to <16 x i32>
  %pA0 = mul nsw <16 x i32> %u0_32, %flo
  %pA1 = mul nsw <16 x i32> %u1_32, %fhi
  %sA0 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i32> %pA0)
  %sA  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sA0, <16 x i32> %pA1)
  %pB0 = mul nsw <16 x i32> %u1_32, %flo
  %pB1 = mul nsw <16 x i32> %u2_32, %fhi
  %sB0 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i32> %pB0)
  %sB  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sB0, <16 x i32> %pB1)
  %s8 = shufflevector <4 x i32> %sA, <4 x i32> %sB, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %sh0 = ashr <8 x i32> %s8, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %r1 = add nsw <8 x i32> %sh0, <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %sh1 = ashr <8 x i32> %r1, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %sh1_16 = trunc <8 x i32> %sh1 to <8 x i16>
  %c0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %sh1_16, <8 x i16> zeroinitializer)
  %c1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %out = trunc <8 x i16> %c1 to <8 x i8>
  %d0p = getelementptr inbounds i8, ptr %dp, i64 %x64
  store <8 x i8> %out, ptr %d0p, align 1
  %x_n = add nuw nsw i32 %x, 8
  br label %col8
row8_n:
  %sp_n = getelementptr inbounds i8, ptr %sp, i64 %ss64
  %dp_n = getelementptr inbounds i8, ptr %dp, i64 %ds64
  %y_n = add nuw nsw i32 %y, 1
  br label %row8

row4_init:
  %f4_8 = shufflevector <8 x i8> %f8_8, <8 x i8> poison, <16 x i32> <i32 2, i32 3, i32 4, i32 5, i32 2, i32 3, i32 4, i32 5, i32 2, i32 3, i32 4, i32 5, i32 2, i32 3, i32 4, i32 5>
  %f4 = sext <16 x i8> %f4_8 to <16 x i32>
  br label %row4
row4:
  %y4 = phi i32 [ 0, %row4_init ], [ %y4_n, %row4_b ]
  %sp4 = phi ptr [ %src_m3, %row4_init ], [ %sp4_n, %row4_b ]
  %dp4 = phi ptr [ %dst, %row4_init ], [ %dp4_n, %row4_b ]
  %y4d = icmp sge i32 %y4, %bh
  br i1 %y4d, label %exit, label %row4_b
row4_b:
  %sp4_2 = getelementptr inbounds i8, ptr %sp4, i64 2
  %r4 = load volatile <8 x i8>, ptr %sp4_2, align 1
  %u4 = shufflevector <8 x i8> %r4, <8 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 1, i32 2, i32 3, i32 4, i32 2, i32 3, i32 4, i32 5, i32 3, i32 4, i32 5, i32 6>
  %u4_32 = zext <16 x i8> %u4 to <16 x i32>
  %p4 = mul nsw <16 x i32> %u4_32, %f4
  %s4 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i32> %p4)
  %qs0 = ashr <4 x i32> %s4, <i32 3, i32 3, i32 3, i32 3>
  %qr1 = add nsw <4 x i32> %qs0, <i32 8, i32 8, i32 8, i32 8>
  %qs1 = ashr <4 x i32> %qr1, <i32 4, i32 4, i32 4, i32 4>
  %qc0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %qs1, <4 x i32> zeroinitializer)
  %qc1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %qc0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %qout = trunc <4 x i32> %qc1 to <4 x i8>
  store <4 x i8> %qout, ptr %dp4, align 1
  %sp4_n = getelementptr inbounds i8, ptr %sp4, i64 %ss64
  %dp4_n = getelementptr inbounds i8, ptr %dp4, i64 %ds64
  %y4_n = add nuw nsw i32 %y4, 1
  br label %row4
exit:
  ret void
}


; Fast in-bounds 1D horizontal 8-tap MC using <8 x i16> signed-offset SIMD (1x 128-bit load per 8 pixels)
define internal void @avm_mc_h_fast(ptr %src_m3, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %xf) {
entry:
  %t0_16 = load i16, ptr %xf, align 2
  %p1 = getelementptr inbounds i16, ptr %xf, i64 1
  %t1_16 = load i16, ptr %p1, align 2
  %p2 = getelementptr inbounds i16, ptr %xf, i64 2
  %t2_16 = load i16, ptr %p2, align 2
  %p3 = getelementptr inbounds i16, ptr %xf, i64 3
  %t3_16 = load i16, ptr %p3, align 2
  %p4 = getelementptr inbounds i16, ptr %xf, i64 4
  %t4_16 = load i16, ptr %p4, align 2
  %p5 = getelementptr inbounds i16, ptr %xf, i64 5
  %t5_16 = load i16, ptr %p5, align 2
  %p6 = getelementptr inbounds i16, ptr %xf, i64 6
  %t6_16 = load i16, ptr %p6, align 2
  %p7 = getelementptr inbounds i16, ptr %xf, i64 7
  %t7_16 = load i16, ptr %p7, align 2
  %t0_8 = trunc i16 %t0_16 to i8
  %t1_8 = trunc i16 %t1_16 to i8
  %t2_8 = trunc i16 %t2_16 to i8
  %t3_8 = trunc i16 %t3_16 to i8
  %t4_8 = trunc i16 %t4_16 to i8
  %t5_8 = trunc i16 %t5_16 to i8
  %t6_8 = trunc i16 %t6_16 to i8
  %t7_8 = trunc i16 %t7_16 to i8
  %vt0_i = insertelement <8 x i8> poison, i8 %t0_8, i64 0
  %vt0_8 = shufflevector <8 x i8> %vt0_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt0 = sext <8 x i8> %vt0_8 to <8 x i16>
  %vt1_i = insertelement <8 x i8> poison, i8 %t1_8, i64 0
  %vt1_8 = shufflevector <8 x i8> %vt1_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt1 = sext <8 x i8> %vt1_8 to <8 x i16>
  %vt2_i = insertelement <8 x i8> poison, i8 %t2_8, i64 0
  %vt2_8 = shufflevector <8 x i8> %vt2_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt2 = sext <8 x i8> %vt2_8 to <8 x i16>
  %vt3_i = insertelement <8 x i8> poison, i8 %t3_8, i64 0
  %vt3_8 = shufflevector <8 x i8> %vt3_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt3 = sext <8 x i8> %vt3_8 to <8 x i16>
  %vt4_i = insertelement <8 x i8> poison, i8 %t4_8, i64 0
  %vt4_8 = shufflevector <8 x i8> %vt4_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt4 = sext <8 x i8> %vt4_8 to <8 x i16>
  %vt5_i = insertelement <8 x i8> poison, i8 %t5_8, i64 0
  %vt5_8 = shufflevector <8 x i8> %vt5_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt5 = sext <8 x i8> %vt5_8 to <8 x i16>
  %vt6_i = insertelement <8 x i8> poison, i8 %t6_8, i64 0
  %vt6_8 = shufflevector <8 x i8> %vt6_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt6 = sext <8 x i8> %vt6_8 to <8 x i16>
  %vt7_i = insertelement <8 x i8> poison, i8 %t7_8, i64 0
  %vt7_8 = shufflevector <8 x i8> %vt7_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt7 = sext <8 x i8> %vt7_8 to <8 x i16>
  %ss64 = sext i32 %src_stride to i64
  %ds64 = sext i32 %dst_stride to i64
  %z07 = or i16 %t0_16, %t7_16
  %is6tap = icmp eq i16 %z07, 0
  %is4 = icmp eq i32 %bw, 4
  br i1 %is4, label %row4_init, label %chk_h6
chk_h6:
  br i1 %is6tap, label %row8_h6, label %row8

; Fast 6-tap (t0 == 0 && t7 == 0) 1D horizontal SMULL/SMLAL SIMD path
row8_h6:
  %y6 = phi i32 [ 0, %chk_h6 ], [ %y6_n, %row8_h6_n ]
  %sp6 = phi ptr [ %src_m3, %chk_h6 ], [ %sp6_n, %row8_h6_n ]
  %dp6 = phi ptr [ %dst, %chk_h6 ], [ %dp6_n, %row8_h6_n ]
  %yd6 = icmp sge i32 %y6, %bh
  br i1 %yd6, label %exit, label %col8_h6
col8_h6:
  %x6 = phi i32 [ 0, %row8_h6 ], [ %x6_n, %col8_h6_b ]
  %xd6 = icmp sge i32 %x6, %bw
  br i1 %xd6, label %row8_h6_n, label %col8_h6_b
col8_h6_b:
  %x6_64 = zext i32 %x6 to i64
  %s6p = getelementptr inbounds i8, ptr %sp6, i64 %x6_64
  %raw6 = load <16 x i8>, ptr %s6p, align 1
  %q6 = xor <16 x i8> %raw6, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %h1_8 = shufflevector <16 x i8> %q6, <16 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %h2_8 = shufflevector <16 x i8> %q6, <16 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %h3_8 = shufflevector <16 x i8> %q6, <16 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %h4_8 = shufflevector <16 x i8> %q6, <16 x i8> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11>
  %h5_8 = shufflevector <16 x i8> %q6, <16 x i8> poison, <8 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12>
  %h6_8 = shufflevector <16 x i8> %q6, <16 x i8> poison, <8 x i32> <i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %h1 = sext <8 x i8> %h1_8 to <8 x i16>
  %h2 = sext <8 x i8> %h2_8 to <8 x i16>
  %h3 = sext <8 x i8> %h3_8 to <8 x i16>
  %h4 = sext <8 x i8> %h4_8 to <8 x i16>
  %h5 = sext <8 x i8> %h5_8 to <8 x i16>
  %h6 = sext <8 x i8> %h6_8 to <8 x i16>
  %hm1 = mul nsw <8 x i16> %h1, %vt1
  %hm2 = mul nsw <8 x i16> %h2, %vt2
  %hm3 = mul nsw <8 x i16> %h3, %vt3
  %hm4 = mul nsw <8 x i16> %h4, %vt4
  %hm5 = mul nsw <8 x i16> %h5, %vt5
  %hm6 = mul nsw <8 x i16> %h6, %vt6
  %ha2 = add nsw <8 x i16> %hm1, %hm2
  %ha3 = add nsw <8 x i16> %ha2, %hm3
  %ha4 = add nsw <8 x i16> %ha3, %hm4
  %ha5 = add nsw <8 x i16> %ha4, %hm5
  %hsum = add nsw <8 x i16> %ha5, %hm6
  %hr0 = add nsw <8 x i16> %hsum, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %hs0 = ashr <8 x i16> %hr0, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %hr1 = add nsw <8 x i16> %hs0, <i16 8, i16 8, i16 8, i16 8, i16 8, i16 8, i16 8, i16 8>
  %hs1 = ashr <8 x i16> %hr1, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %hres = add nsw <8 x i16> %hs1, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %hc0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %hres, <8 x i16> zeroinitializer)
  %hc1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %hc0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %hout = trunc <8 x i16> %hc1 to <8 x i8>
  %d6p = getelementptr inbounds i8, ptr %dp6, i64 %x6_64
  store <8 x i8> %hout, ptr %d6p, align 1
  %x6_n = add nuw nsw i32 %x6, 8
  br label %col8_h6
row8_h6_n:
  %sp6_n = getelementptr inbounds i8, ptr %sp6, i64 %ss64
  %dp6_n = getelementptr inbounds i8, ptr %dp6, i64 %ds64
  %y6_n = add nuw nsw i32 %y6, 1
  br label %row8_h6

row8:
  %y = phi i32 [ 0, %chk_h6 ], [ %y_n, %row8_n ]
  %sp = phi ptr [ %src_m3, %chk_h6 ], [ %sp_n, %row8_n ]
  %dp = phi ptr [ %dst, %chk_h6 ], [ %dp_n, %row8_n ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %exit, label %col8
col8:
  %x = phi i32 [ 0, %row8 ], [ %x_n, %col8_b ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %row8_n, label %col8_b
col8_b:
  %x64 = zext i32 %x to i64
  %s0p = getelementptr inbounds i8, ptr %sp, i64 %x64
  %raw16 = load <16 x i8>, ptr %s0p, align 1
  %q16 = xor <16 x i8> %raw16, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %v0_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %v1_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %v2_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %v3_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %v4_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11>
  %v5_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12>
  %v6_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %v7_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %v0 = sext <8 x i8> %v0_8 to <8 x i16>
  %v1 = sext <8 x i8> %v1_8 to <8 x i16>
  %v2 = sext <8 x i8> %v2_8 to <8 x i16>
  %v3 = sext <8 x i8> %v3_8 to <8 x i16>
  %v4 = sext <8 x i8> %v4_8 to <8 x i16>
  %v5 = sext <8 x i8> %v5_8 to <8 x i16>
  %v6 = sext <8 x i8> %v6_8 to <8 x i16>
  %v7 = sext <8 x i8> %v7_8 to <8 x i16>
  %m0 = mul nsw <8 x i16> %v0, %vt0
  %m1 = mul nsw <8 x i16> %v1, %vt1
  %m2 = mul nsw <8 x i16> %v2, %vt2
  %m3 = mul nsw <8 x i16> %v3, %vt3
  %m4 = mul nsw <8 x i16> %v4, %vt4
  %m5 = mul nsw <8 x i16> %v5, %vt5
  %m6 = mul nsw <8 x i16> %v6, %vt6
  %m7 = mul nsw <8 x i16> %v7, %vt7
  %a1 = add nsw <8 x i16> %m0, %m1
  %a2 = add nsw <8 x i16> %a1, %m2
  %a3 = add nsw <8 x i16> %a2, %m3
  %a4 = add nsw <8 x i16> %a3, %m4
  %a5 = add nsw <8 x i16> %a4, %m5
  %a6 = add nsw <8 x i16> %a5, %m6
  %sum = add nsw <8 x i16> %a6, %m7
  %r0 = add nsw <8 x i16> %sum, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %s0 = ashr <8 x i16> %r0, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %r1 = add nsw <8 x i16> %s0, <i16 8, i16 8, i16 8, i16 8, i16 8, i16 8, i16 8, i16 8>
  %s1 = ashr <8 x i16> %r1, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %res = add nsw <8 x i16> %s1, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %c0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %res, <8 x i16> zeroinitializer)
  %c1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %out = trunc <8 x i16> %c1 to <8 x i8>
  %d0p = getelementptr inbounds i8, ptr %dp, i64 %x64
  store <8 x i8> %out, ptr %d0p, align 1
  %x_n = add nuw nsw i32 %x, 8
  br label %col8
row8_n:
  %sp_n = getelementptr inbounds i8, ptr %sp, i64 %ss64
  %dp_n = getelementptr inbounds i8, ptr %dp, i64 %ds64
  %y_n = add nuw nsw i32 %y, 1
  br label %row8

row4_init:
  %t0 = sext i16 %t0_16 to i32
  %t1 = sext i16 %t1_16 to i32
  %t2 = sext i16 %t2_16 to i32
  %t3 = sext i16 %t3_16 to i32
  %t4 = sext i16 %t4_16 to i32
  %t5 = sext i16 %t5_16 to i32
  %t6 = sext i16 %t6_16 to i32
  %t7 = sext i16 %t7_16 to i32
  %qt0_i = insertelement <4 x i32> poison, i32 %t0, i64 0
  %qt0 = shufflevector <4 x i32> %qt0_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt1_i = insertelement <4 x i32> poison, i32 %t1, i64 0
  %qt1 = shufflevector <4 x i32> %qt1_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt2_i = insertelement <4 x i32> poison, i32 %t2, i64 0
  %qt2 = shufflevector <4 x i32> %qt2_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt3_i = insertelement <4 x i32> poison, i32 %t3, i64 0
  %qt3 = shufflevector <4 x i32> %qt3_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt4_i = insertelement <4 x i32> poison, i32 %t4, i64 0
  %qt4 = shufflevector <4 x i32> %qt4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt5_i = insertelement <4 x i32> poison, i32 %t5, i64 0
  %qt5 = shufflevector <4 x i32> %qt5_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt6_i = insertelement <4 x i32> poison, i32 %t6, i64 0
  %qt6 = shufflevector <4 x i32> %qt6_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt7_i = insertelement <4 x i32> poison, i32 %t7, i64 0
  %qt7 = shufflevector <4 x i32> %qt7_i, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %row4
row4:
  %y4 = phi i32 [ 0, %row4_init ], [ %y4_n, %row4_b ]
  %sp4 = phi ptr [ %src_m3, %row4_init ], [ %sp4_n, %row4_b ]
  %dp4 = phi ptr [ %dst, %row4_init ], [ %dp4_n, %row4_b ]
  %y4d = icmp sge i32 %y4, %bh
  br i1 %y4d, label %exit, label %row4_b
row4_b:
  %q1p = getelementptr inbounds i8, ptr %sp4, i64 1
  %q2p = getelementptr inbounds i8, ptr %sp4, i64 2
  %q3p = getelementptr inbounds i8, ptr %sp4, i64 3
  %q4p = getelementptr inbounds i8, ptr %sp4, i64 4
  %q5p = getelementptr inbounds i8, ptr %sp4, i64 5
  %q6p = getelementptr inbounds i8, ptr %sp4, i64 6
  %q7p = getelementptr inbounds i8, ptr %sp4, i64 7
  %qv0_8 = load <4 x i8>, ptr %sp4, align 1
  %qv1_8 = load <4 x i8>, ptr %q1p, align 1
  %qv2_8 = load <4 x i8>, ptr %q2p, align 1
  %qv3_8 = load <4 x i8>, ptr %q3p, align 1
  %qv4_8 = load <4 x i8>, ptr %q4p, align 1
  %qv5_8 = load <4 x i8>, ptr %q5p, align 1
  %qv6_8 = load <4 x i8>, ptr %q6p, align 1
  %qv7_8 = load <4 x i8>, ptr %q7p, align 1
  %qv0 = zext <4 x i8> %qv0_8 to <4 x i32>
  %qv1 = zext <4 x i8> %qv1_8 to <4 x i32>
  %qv2 = zext <4 x i8> %qv2_8 to <4 x i32>
  %qv3 = zext <4 x i8> %qv3_8 to <4 x i32>
  %qv4 = zext <4 x i8> %qv4_8 to <4 x i32>
  %qv5 = zext <4 x i8> %qv5_8 to <4 x i32>
  %qv6 = zext <4 x i8> %qv6_8 to <4 x i32>
  %qv7 = zext <4 x i8> %qv7_8 to <4 x i32>
  %qm0 = mul nsw <4 x i32> %qv0, %qt0
  %qm1 = mul nsw <4 x i32> %qv1, %qt1
  %qm2 = mul nsw <4 x i32> %qv2, %qt2
  %qm3 = mul nsw <4 x i32> %qv3, %qt3
  %qm4 = mul nsw <4 x i32> %qv4, %qt4
  %qm5 = mul nsw <4 x i32> %qv5, %qt5
  %qm6 = mul nsw <4 x i32> %qv6, %qt6
  %qm7 = mul nsw <4 x i32> %qv7, %qt7
  %qa01 = add nsw <4 x i32> %qm0, %qm1
  %qa23 = add nsw <4 x i32> %qm2, %qm3
  %qa45 = add nsw <4 x i32> %qm4, %qm5
  %qa67 = add nsw <4 x i32> %qm6, %qm7
  %qa03 = add nsw <4 x i32> %qa01, %qa23
  %qa47 = add nsw <4 x i32> %qa45, %qa67
  %qsum = add nsw <4 x i32> %qa03, %qa47
  %qr0 = add nsw <4 x i32> %qsum, <i32 4, i32 4, i32 4, i32 4>
  %qs0 = ashr <4 x i32> %qr0, <i32 3, i32 3, i32 3, i32 3>
  %qr1 = add nsw <4 x i32> %qs0, <i32 8, i32 8, i32 8, i32 8>
  %qs1 = ashr <4 x i32> %qr1, <i32 4, i32 4, i32 4, i32 4>
  %qc0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %qs1, <4 x i32> zeroinitializer)
  %qc1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %qc0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %qout = trunc <4 x i32> %qc1 to <4 x i8>
  store <4 x i8> %qout, ptr %dp4, align 1
  %sp4_n = getelementptr inbounds i8, ptr %sp4, i64 %ss64
  %dp4_n = getelementptr inbounds i8, ptr %dp4, i64 %ds64
  %y4_n = add nuw nsw i32 %y4, 1
  br label %row4
exit:
  ret void
}


; Fast in-bounds 1D vertical 8-tap MC using <8 x i16> signed-offset SIMD
define internal void @avm_mc_v_fast(ptr %src_m3, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %yf) {
entry:
  %t0_16 = load i16, ptr %yf, align 2
  %p1 = getelementptr inbounds i16, ptr %yf, i64 1
  %t1_16 = load i16, ptr %p1, align 2
  %p2 = getelementptr inbounds i16, ptr %yf, i64 2
  %t2_16 = load i16, ptr %p2, align 2
  %p3 = getelementptr inbounds i16, ptr %yf, i64 3
  %t3_16 = load i16, ptr %p3, align 2
  %p4 = getelementptr inbounds i16, ptr %yf, i64 4
  %t4_16 = load i16, ptr %p4, align 2
  %p5 = getelementptr inbounds i16, ptr %yf, i64 5
  %t5_16 = load i16, ptr %p5, align 2
  %p6 = getelementptr inbounds i16, ptr %yf, i64 6
  %t6_16 = load i16, ptr %p6, align 2
  %p7 = getelementptr inbounds i16, ptr %yf, i64 7
  %t7_16 = load i16, ptr %p7, align 2
  %t0_8 = trunc i16 %t0_16 to i8
  %t1_8 = trunc i16 %t1_16 to i8
  %t2_8 = trunc i16 %t2_16 to i8
  %t3_8 = trunc i16 %t3_16 to i8
  %t4_8 = trunc i16 %t4_16 to i8
  %t5_8 = trunc i16 %t5_16 to i8
  %t6_8 = trunc i16 %t6_16 to i8
  %t7_8 = trunc i16 %t7_16 to i8
  %vt0_i = insertelement <8 x i8> poison, i8 %t0_8, i64 0
  %vt0_8 = shufflevector <8 x i8> %vt0_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt0 = sext <8 x i8> %vt0_8 to <8 x i16>
  %vt1_i = insertelement <8 x i8> poison, i8 %t1_8, i64 0
  %vt1_8 = shufflevector <8 x i8> %vt1_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt1 = sext <8 x i8> %vt1_8 to <8 x i16>
  %vt2_i = insertelement <8 x i8> poison, i8 %t2_8, i64 0
  %vt2_8 = shufflevector <8 x i8> %vt2_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt2 = sext <8 x i8> %vt2_8 to <8 x i16>
  %vt3_i = insertelement <8 x i8> poison, i8 %t3_8, i64 0
  %vt3_8 = shufflevector <8 x i8> %vt3_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt3 = sext <8 x i8> %vt3_8 to <8 x i16>
  %vt4_i = insertelement <8 x i8> poison, i8 %t4_8, i64 0
  %vt4_8 = shufflevector <8 x i8> %vt4_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt4 = sext <8 x i8> %vt4_8 to <8 x i16>
  %vt5_i = insertelement <8 x i8> poison, i8 %t5_8, i64 0
  %vt5_8 = shufflevector <8 x i8> %vt5_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt5 = sext <8 x i8> %vt5_8 to <8 x i16>
  %vt6_i = insertelement <8 x i8> poison, i8 %t6_8, i64 0
  %vt6_8 = shufflevector <8 x i8> %vt6_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt6 = sext <8 x i8> %vt6_8 to <8 x i16>
  %vt7_i = insertelement <8 x i8> poison, i8 %t7_8, i64 0
  %vt7_8 = shufflevector <8 x i8> %vt7_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt7 = sext <8 x i8> %vt7_8 to <8 x i16>
  %ss64 = sext i32 %src_stride to i64
  %ss2 = shl i64 %ss64, 1
  %ss3 = add i64 %ss2, %ss64
  %ss4 = shl i64 %ss64, 2
  %ss5 = add i64 %ss4, %ss64
  %ss6 = add i64 %ss4, %ss2
  %ss7 = add i64 %ss4, %ss3
  %ds64 = sext i32 %dst_stride to i64
  %z07 = or i16 %t0_16, %t7_16
  %is6tap = icmp eq i16 %z07, 0
  %is4 = icmp eq i32 %bw, 4
  br i1 %is4, label %row4_init, label %chk_v16
chk_v16:
  %is_ge16 = icmp sge i32 %bw, 16
  %v16_6 = and i1 %is_ge16, %is6tap
  br i1 %v16_6, label %row16_6, label %chk_v6
chk_v6:
  br i1 %is6tap, label %row8_6, label %row8

; Fast 16-pixel-wide 6-tap 2-row-unrolled 1D vertical SIMD (ldr q + eor.16b + smull/smull2 + str q -> 2x fewer loads/stores/XORs!)
row16_6:
  %y16 = phi i32 [ 0, %chk_v16 ], [ %y16_n, %row16_6_n ]
  %sp16 = phi ptr [ %src_m3, %chk_v16 ], [ %sp16_n, %row16_6_n ]
  %dp16 = phi ptr [ %dst, %chk_v16 ], [ %dp16_n, %row16_6_n ]
  %yd16 = icmp sge i32 %y16, %bh
  br i1 %yd16, label %exit, label %row16_6_p
row16_6_p:
  %w1 = getelementptr inbounds i8, ptr %sp16, i64 %ss64
  %w2 = getelementptr inbounds i8, ptr %sp16, i64 %ss2
  %w3 = getelementptr inbounds i8, ptr %sp16, i64 %ss3
  %w4 = getelementptr inbounds i8, ptr %sp16, i64 %ss4
  %w5 = getelementptr inbounds i8, ptr %sp16, i64 %ss5
  %w6 = getelementptr inbounds i8, ptr %sp16, i64 %ss6
  %w7 = getelementptr inbounds i8, ptr %sp16, i64 %ss7
  %dp16_1 = getelementptr inbounds i8, ptr %dp16, i64 %ds64
  br label %col16_6
col16_6:
  %x16 = phi i32 [ 0, %row16_6_p ], [ %x16_n, %col16_6_b ]
  %xd16 = icmp sge i32 %x16, %bw
  br i1 %xd16, label %row16_6_n, label %col16_6_b
col16_6_b:
  %x16_64 = zext i32 %x16 to i64
  %sw1p = getelementptr inbounds i8, ptr %w1, i64 %x16_64
  %sw2p = getelementptr inbounds i8, ptr %w2, i64 %x16_64
  %sw3p = getelementptr inbounds i8, ptr %w3, i64 %x16_64
  %sw4p = getelementptr inbounds i8, ptr %w4, i64 %x16_64
  %sw5p = getelementptr inbounds i8, ptr %w5, i64 %x16_64
  %sw6p = getelementptr inbounds i8, ptr %w6, i64 %x16_64
  %sw7p = getelementptr inbounds i8, ptr %w7, i64 %x16_64
  %bw1 = load <16 x i8>, ptr %sw1p, align 1
  %bw2 = load <16 x i8>, ptr %sw2p, align 1
  %bw3 = load <16 x i8>, ptr %sw3p, align 1
  %bw4 = load <16 x i8>, ptr %sw4p, align 1
  %bw5 = load <16 x i8>, ptr %sw5p, align 1
  %bw6 = load <16 x i8>, ptr %sw6p, align 1
  %bw7 = load <16 x i8>, ptr %sw7p, align 1
  %qw1 = xor <16 x i8> %bw1, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qw2 = xor <16 x i8> %bw2, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qw3 = xor <16 x i8> %bw3, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qw4 = xor <16 x i8> %bw4, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qw5 = xor <16 x i8> %bw5, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qw6 = xor <16 x i8> %bw6, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qw7 = xor <16 x i8> %bw7, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  ; Low 8 pixels
  %ql1 = shufflevector <16 x i8> %qw1, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %ql2 = shufflevector <16 x i8> %qw2, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %ql3 = shufflevector <16 x i8> %qw3, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %ql4 = shufflevector <16 x i8> %qw4, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %ql5 = shufflevector <16 x i8> %qw5, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %ql6 = shufflevector <16 x i8> %qw6, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %ql7 = shufflevector <16 x i8> %qw7, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %vl1 = sext <8 x i8> %ql1 to <8 x i16>
  %vl2 = sext <8 x i8> %ql2 to <8 x i16>
  %vl3 = sext <8 x i8> %ql3 to <8 x i16>
  %vl4 = sext <8 x i8> %ql4 to <8 x i16>
  %vl5 = sext <8 x i8> %ql5 to <8 x i16>
  %vl6 = sext <8 x i8> %ql6 to <8 x i16>
  %vl7 = sext <8 x i8> %ql7 to <8 x i16>
  %la1 = mul nsw <8 x i16> %vl1, %vt1
  %la2 = mul nsw <8 x i16> %vl2, %vt2
  %la3 = mul nsw <8 x i16> %vl3, %vt3
  %la4 = mul nsw <8 x i16> %vl4, %vt4
  %la5 = mul nsw <8 x i16> %vl5, %vt5
  %la6 = mul nsw <8 x i16> %vl6, %vt6
  %ls2 = add nsw <8 x i16> %la1, %la2
  %ls3 = add nsw <8 x i16> %ls2, %la3
  %ls4 = add nsw <8 x i16> %ls3, %la4
  %ls5 = add nsw <8 x i16> %ls4, %la5
  %ls6 = add nsw <8 x i16> %ls5, %la6
  %lr0 = add nsw <8 x i16> %ls6, <i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64>
  %lh0 = ashr <8 x i16> %lr0, <i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %lx0 = add nsw <8 x i16> %lh0, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %lc0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %lx0, <8 x i16> zeroinitializer)
  %lc1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %lc0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %lo_y0 = trunc <8 x i16> %lc1 to <8 x i8>
  %lb1 = mul nsw <8 x i16> %vl2, %vt1
  %lb2 = mul nsw <8 x i16> %vl3, %vt2
  %lb3 = mul nsw <8 x i16> %vl4, %vt3
  %lb4 = mul nsw <8 x i16> %vl5, %vt4
  %lb5 = mul nsw <8 x i16> %vl6, %vt5
  %lb6 = mul nsw <8 x i16> %vl7, %vt6
  %lt2 = add nsw <8 x i16> %lb1, %lb2
  %lt3 = add nsw <8 x i16> %lt2, %lb3
  %lt4 = add nsw <8 x i16> %lt3, %lb4
  %lt5 = add nsw <8 x i16> %lt4, %lb5
  %lt6 = add nsw <8 x i16> %lt5, %lb6
  %lr1 = add nsw <8 x i16> %lt6, <i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64>
  %lh1 = ashr <8 x i16> %lr1, <i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %lx1 = add nsw <8 x i16> %lh1, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %ld0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %lx1, <8 x i16> zeroinitializer)
  %ld1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %ld0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %lo_y1 = trunc <8 x i16> %ld1 to <8 x i8>
  ; High 8 pixels
  %qh1 = shufflevector <16 x i8> %qw1, <16 x i8> poison, <8 x i32> <i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %qh2 = shufflevector <16 x i8> %qw2, <16 x i8> poison, <8 x i32> <i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %qh3 = shufflevector <16 x i8> %qw3, <16 x i8> poison, <8 x i32> <i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %qh4 = shufflevector <16 x i8> %qw4, <16 x i8> poison, <8 x i32> <i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %qh5 = shufflevector <16 x i8> %qw5, <16 x i8> poison, <8 x i32> <i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %qh6 = shufflevector <16 x i8> %qw6, <16 x i8> poison, <8 x i32> <i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %qh7 = shufflevector <16 x i8> %qw7, <16 x i8> poison, <8 x i32> <i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %vh1 = sext <8 x i8> %qh1 to <8 x i16>
  %vh2 = sext <8 x i8> %qh2 to <8 x i16>
  %vh3 = sext <8 x i8> %qh3 to <8 x i16>
  %vh4 = sext <8 x i8> %qh4 to <8 x i16>
  %vh5 = sext <8 x i8> %qh5 to <8 x i16>
  %vh6 = sext <8 x i8> %qh6 to <8 x i16>
  %vh7 = sext <8 x i8> %qh7 to <8 x i16>
  %ha1 = mul nsw <8 x i16> %vh1, %vt1
  %ha2 = mul nsw <8 x i16> %vh2, %vt2
  %ha3 = mul nsw <8 x i16> %vh3, %vt3
  %ha4 = mul nsw <8 x i16> %vh4, %vt4
  %ha5 = mul nsw <8 x i16> %vh5, %vt5
  %ha6 = mul nsw <8 x i16> %vh6, %vt6
  %hs2 = add nsw <8 x i16> %ha1, %ha2
  %hs3 = add nsw <8 x i16> %hs2, %ha3
  %hs4 = add nsw <8 x i16> %hs3, %ha4
  %hs5 = add nsw <8 x i16> %hs4, %ha5
  %hs6 = add nsw <8 x i16> %hs5, %ha6
  %hr0 = add nsw <8 x i16> %hs6, <i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64>
  %hh0 = ashr <8 x i16> %hr0, <i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %hx0 = add nsw <8 x i16> %hh0, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %hc0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %hx0, <8 x i16> zeroinitializer)
  %hc1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %hc0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %hi_y0 = trunc <8 x i16> %hc1 to <8 x i8>
  %hb1 = mul nsw <8 x i16> %vh2, %vt1
  %hb2 = mul nsw <8 x i16> %vh3, %vt2
  %hb3 = mul nsw <8 x i16> %vh4, %vt3
  %hb4 = mul nsw <8 x i16> %vh5, %vt4
  %hb5 = mul nsw <8 x i16> %vh6, %vt5
  %hb6 = mul nsw <8 x i16> %vh7, %vt6
  %ht2 = add nsw <8 x i16> %hb1, %hb2
  %ht3 = add nsw <8 x i16> %ht2, %hb3
  %ht4 = add nsw <8 x i16> %ht3, %hb4
  %ht5 = add nsw <8 x i16> %ht4, %hb5
  %ht6 = add nsw <8 x i16> %ht5, %hb6
  %hr1 = add nsw <8 x i16> %ht6, <i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64>
  %hh1 = ashr <8 x i16> %hr1, <i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %hx1 = add nsw <8 x i16> %hh1, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %hd0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %hx1, <8 x i16> zeroinitializer)
  %hd1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %hd0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %hi_y1 = trunc <8 x i16> %hd1 to <8 x i8>
  %out16_0 = shufflevector <8 x i8> %lo_y0, <8 x i8> %hi_y0, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %out16_1 = shufflevector <8 x i8> %lo_y1, <8 x i8> %hi_y1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %d16p0 = getelementptr inbounds i8, ptr %dp16, i64 %x16_64
  %d16p1 = getelementptr inbounds i8, ptr %dp16_1, i64 %x16_64
  store <16 x i8> %out16_0, ptr %d16p0, align 1
  store <16 x i8> %out16_1, ptr %d16p1, align 1
  %x16_n = add nuw nsw i32 %x16, 16
  br label %col16_6
row16_6_n:
  %sp16_n = getelementptr inbounds i8, ptr %sp16, i64 %ss2
  %ds2_16 = shl i64 %ds64, 1
  %dp16_n = getelementptr inbounds i8, ptr %dp16, i64 %ds2_16
  %y16_n = add nuw nsw i32 %y16, 2
  br label %row16_6

; Fast 6-tap (t0 == 0 && t7 == 0) 2-row-unrolled 1D vertical SMULL/SMLAL SIMD path (7 loads per 2 rows = 42% fewer loads/XORs!)
row8_6:
  %y6 = phi i32 [ 0, %chk_v6 ], [ %y6_n, %row8_6_n ]
  %sp6 = phi ptr [ %src_m3, %chk_v6 ], [ %sp6_n, %row8_6_n ]
  %dp6 = phi ptr [ %dst, %chk_v6 ], [ %dp6_n, %row8_6_n ]
  %yd6 = icmp sge i32 %y6, %bh
  br i1 %yd6, label %exit, label %row8_6_p
row8_6_p:
  %rv1 = getelementptr inbounds i8, ptr %sp6, i64 %ss64
  %rv2 = getelementptr inbounds i8, ptr %sp6, i64 %ss2
  %rv3 = getelementptr inbounds i8, ptr %sp6, i64 %ss3
  %rv4 = getelementptr inbounds i8, ptr %sp6, i64 %ss4
  %rv5 = getelementptr inbounds i8, ptr %sp6, i64 %ss5
  %rv6 = getelementptr inbounds i8, ptr %sp6, i64 %ss6
  %rv7 = getelementptr inbounds i8, ptr %sp6, i64 %ss7
  %dp6_1 = getelementptr inbounds i8, ptr %dp6, i64 %ds64
  br label %col8_6
col8_6:
  %x6 = phi i32 [ 0, %row8_6_p ], [ %x6_n, %col8_6_b ]
  %xd6 = icmp sge i32 %x6, %bw
  br i1 %xd6, label %row8_6_n, label %col8_6_b
col8_6_b:
  %x6_64 = zext i32 %x6 to i64
  %sv1p = getelementptr inbounds i8, ptr %rv1, i64 %x6_64
  %sv2p = getelementptr inbounds i8, ptr %rv2, i64 %x6_64
  %sv3p = getelementptr inbounds i8, ptr %rv3, i64 %x6_64
  %sv4p = getelementptr inbounds i8, ptr %rv4, i64 %x6_64
  %sv5p = getelementptr inbounds i8, ptr %rv5, i64 %x6_64
  %sv6p = getelementptr inbounds i8, ptr %rv6, i64 %x6_64
  %sv7p = getelementptr inbounds i8, ptr %rv7, i64 %x6_64
  %vv1_8 = load <8 x i8>, ptr %sv1p, align 1
  %vv2_8 = load <8 x i8>, ptr %sv2p, align 1
  %vv3_8 = load <8 x i8>, ptr %sv3p, align 1
  %vv4_8 = load <8 x i8>, ptr %sv4p, align 1
  %vv5_8 = load <8 x i8>, ptr %sv5p, align 1
  %vv6_8 = load <8 x i8>, ptr %sv6p, align 1
  %vv7_8 = load <8 x i8>, ptr %sv7p, align 1
  %qv1_6 = xor <8 x i8> %vv1_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qv2_6 = xor <8 x i8> %vv2_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qv3_6 = xor <8 x i8> %vv3_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qv4_6 = xor <8 x i8> %vv4_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qv5_6 = xor <8 x i8> %vv5_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qv6_6 = xor <8 x i8> %vv6_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qv7_6 = xor <8 x i8> %vv7_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %vv1 = sext <8 x i8> %qv1_6 to <8 x i16>
  %vv2 = sext <8 x i8> %qv2_6 to <8 x i16>
  %vv3 = sext <8 x i8> %qv3_6 to <8 x i16>
  %vv4 = sext <8 x i8> %qv4_6 to <8 x i16>
  %vv5 = sext <8 x i8> %qv5_6 to <8 x i16>
  %vv6 = sext <8 x i8> %qv6_6 to <8 x i16>
  %vv7 = sext <8 x i8> %qv7_6 to <8 x i16>
  ; Row y (taps 1..6 on vv1..vv6)
  %mv1 = mul nsw <8 x i16> %vv1, %vt1
  %mv2 = mul nsw <8 x i16> %vv2, %vt2
  %mv3 = mul nsw <8 x i16> %vv3, %vt3
  %mv4 = mul nsw <8 x i16> %vv4, %vt4
  %mv5 = mul nsw <8 x i16> %vv5, %vt5
  %mv6 = mul nsw <8 x i16> %vv6, %vt6
  %av2 = add nsw <8 x i16> %mv1, %mv2
  %av3 = add nsw <8 x i16> %av2, %mv3
  %av4 = add nsw <8 x i16> %av3, %mv4
  %av5 = add nsw <8 x i16> %av4, %mv5
  %sum6 = add nsw <8 x i16> %av5, %mv6
  %rnd6 = add nsw <8 x i16> %sum6, <i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64>
  %sh6 = ashr <8 x i16> %rnd6, <i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %res6 = add nsw <8 x i16> %sh6, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %c0_6 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %res6, <8 x i16> zeroinitializer)
  %c1_6 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_6, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %out6 = trunc <8 x i16> %c1_6 to <8 x i8>
  ; Row y+1 (taps 1..6 on vv2..vv7)
  %nv1 = mul nsw <8 x i16> %vv2, %vt1
  %nv2 = mul nsw <8 x i16> %vv3, %vt2
  %nv3 = mul nsw <8 x i16> %vv4, %vt3
  %nv4 = mul nsw <8 x i16> %vv5, %vt4
  %nv5 = mul nsw <8 x i16> %vv6, %vt5
  %nv6 = mul nsw <8 x i16> %vv7, %vt6
  %bv2 = add nsw <8 x i16> %nv1, %nv2
  %bv3 = add nsw <8 x i16> %bv2, %nv3
  %bv4 = add nsw <8 x i16> %bv3, %nv4
  %bv5 = add nsw <8 x i16> %bv4, %nv5
  %sum6b = add nsw <8 x i16> %bv5, %nv6
  %rnd6b = add nsw <8 x i16> %sum6b, <i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64>
  %sh6b = ashr <8 x i16> %rnd6b, <i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %res6b = add nsw <8 x i16> %sh6b, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %c0_6b = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %res6b, <8 x i16> zeroinitializer)
  %c1_6b = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_6b, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %out6b = trunc <8 x i16> %c1_6b to <8 x i8>
  %d6p = getelementptr inbounds i8, ptr %dp6, i64 %x6_64
  %d6pb = getelementptr inbounds i8, ptr %dp6_1, i64 %x6_64
  store <8 x i8> %out6, ptr %d6p, align 1
  store <8 x i8> %out6b, ptr %d6pb, align 1
  %x6_n = add nuw nsw i32 %x6, 8
  br label %col8_6
row8_6_n:
  %sp6_n = getelementptr inbounds i8, ptr %sp6, i64 %ss2
  %ds2 = shl i64 %ds64, 1
  %dp6_n = getelementptr inbounds i8, ptr %dp6, i64 %ds2
  %y6_n = add nuw nsw i32 %y6, 2
  br label %row8_6

; 2-row unrolled 8-tap vertical MC (9 loads/XORs per 2 rows instead of 16 = 44% fewer loads!)
row8:
  %y = phi i32 [ 0, %chk_v6 ], [ %y_n, %row8_n ]
  %sp = phi ptr [ %src_m3, %chk_v6 ], [ %sp_n, %row8_n ]
  %dp = phi ptr [ %dst, %chk_v6 ], [ %dp_n, %row8_n ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %exit, label %row8_p
row8_p:
  %ss8 = shl i64 %ss64, 3
  %r1 = getelementptr inbounds i8, ptr %sp, i64 %ss64
  %r2 = getelementptr inbounds i8, ptr %sp, i64 %ss2
  %r3 = getelementptr inbounds i8, ptr %sp, i64 %ss3
  %r4 = getelementptr inbounds i8, ptr %sp, i64 %ss4
  %r5 = getelementptr inbounds i8, ptr %sp, i64 %ss5
  %r6 = getelementptr inbounds i8, ptr %sp, i64 %ss6
  %r7 = getelementptr inbounds i8, ptr %sp, i64 %ss7
  %r8 = getelementptr inbounds i8, ptr %sp, i64 %ss8
  %dp_1 = getelementptr inbounds i8, ptr %dp, i64 %ds64
  br label %col8
col8:
  %x = phi i32 [ 0, %row8_p ], [ %x_n, %col8_b ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %row8_n, label %col8_b
col8_b:
  %x64 = zext i32 %x to i64
  %s0p = getelementptr inbounds i8, ptr %sp, i64 %x64
  %s1p = getelementptr inbounds i8, ptr %r1, i64 %x64
  %s2p = getelementptr inbounds i8, ptr %r2, i64 %x64
  %s3p = getelementptr inbounds i8, ptr %r3, i64 %x64
  %s4p = getelementptr inbounds i8, ptr %r4, i64 %x64
  %s5p = getelementptr inbounds i8, ptr %r5, i64 %x64
  %s6p = getelementptr inbounds i8, ptr %r6, i64 %x64
  %s7p = getelementptr inbounds i8, ptr %r7, i64 %x64
  %s8p = getelementptr inbounds i8, ptr %r8, i64 %x64
  %v0_8 = load <8 x i8>, ptr %s0p, align 1
  %v1_8 = load <8 x i8>, ptr %s1p, align 1
  %v2_8 = load <8 x i8>, ptr %s2p, align 1
  %v3_8 = load <8 x i8>, ptr %s3p, align 1
  %v4_8 = load <8 x i8>, ptr %s4p, align 1
  %v5_8 = load <8 x i8>, ptr %s5p, align 1
  %v6_8 = load <8 x i8>, ptr %s6p, align 1
  %v7_8 = load <8 x i8>, ptr %s7p, align 1
  %v8_8 = load <8 x i8>, ptr %s8p, align 1
  %q0_8 = xor <8 x i8> %v0_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %q1_8 = xor <8 x i8> %v1_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %q2_8 = xor <8 x i8> %v2_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %q3_8 = xor <8 x i8> %v3_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %q4_8 = xor <8 x i8> %v4_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %q5_8 = xor <8 x i8> %v5_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %q6_8 = xor <8 x i8> %v6_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %q7_8 = xor <8 x i8> %v7_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %q8_8 = xor <8 x i8> %v8_8, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %v0 = sext <8 x i8> %q0_8 to <8 x i16>
  %v1 = sext <8 x i8> %q1_8 to <8 x i16>
  %v2 = sext <8 x i8> %q2_8 to <8 x i16>
  %v3 = sext <8 x i8> %q3_8 to <8 x i16>
  %v4 = sext <8 x i8> %q4_8 to <8 x i16>
  %v5 = sext <8 x i8> %q5_8 to <8 x i16>
  %v6 = sext <8 x i8> %q6_8 to <8 x i16>
  %v7 = sext <8 x i8> %q7_8 to <8 x i16>
  %v8 = sext <8 x i8> %q8_8 to <8 x i16>
  ; Row y (v0..v7)
  %m0 = mul nsw <8 x i16> %v0, %vt0
  %m1 = mul nsw <8 x i16> %v1, %vt1
  %m2 = mul nsw <8 x i16> %v2, %vt2
  %m3 = mul nsw <8 x i16> %v3, %vt3
  %m4 = mul nsw <8 x i16> %v4, %vt4
  %m5 = mul nsw <8 x i16> %v5, %vt5
  %m6 = mul nsw <8 x i16> %v6, %vt6
  %m7 = mul nsw <8 x i16> %v7, %vt7
  %a1 = add nsw <8 x i16> %m0, %m1
  %a2 = add nsw <8 x i16> %a1, %m2
  %a3 = add nsw <8 x i16> %a2, %m3
  %a4 = add nsw <8 x i16> %a3, %m4
  %a5 = add nsw <8 x i16> %a4, %m5
  %a6 = add nsw <8 x i16> %a5, %m6
  %sum = add nsw <8 x i16> %a6, %m7
  %rnd = add nsw <8 x i16> %sum, <i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64>
  %sh = ashr <8 x i16> %rnd, <i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %res = add nsw <8 x i16> %sh, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %c0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %res, <8 x i16> zeroinitializer)
  %c1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %out = trunc <8 x i16> %c1 to <8 x i8>
  ; Row y+1 (v1..v8)
  %n0 = mul nsw <8 x i16> %v1, %vt0
  %n1 = mul nsw <8 x i16> %v2, %vt1
  %n2 = mul nsw <8 x i16> %v3, %vt2
  %n3 = mul nsw <8 x i16> %v4, %vt3
  %n4 = mul nsw <8 x i16> %v5, %vt4
  %n5 = mul nsw <8 x i16> %v6, %vt5
  %n6 = mul nsw <8 x i16> %v7, %vt6
  %n7 = mul nsw <8 x i16> %v8, %vt7
  %b1 = add nsw <8 x i16> %n0, %n1
  %b2 = add nsw <8 x i16> %b1, %n2
  %b3 = add nsw <8 x i16> %b2, %n3
  %b4 = add nsw <8 x i16> %b3, %n4
  %b5 = add nsw <8 x i16> %b4, %n5
  %b6 = add nsw <8 x i16> %b5, %n6
  %sumb = add nsw <8 x i16> %b6, %n7
  %rndb = add nsw <8 x i16> %sumb, <i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64, i16 64>
  %shb = ashr <8 x i16> %rndb, <i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %resb = add nsw <8 x i16> %shb, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %c0b = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %resb, <8 x i16> zeroinitializer)
  %c1b = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0b, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %outb = trunc <8 x i16> %c1b to <8 x i8>
  %d0p = getelementptr inbounds i8, ptr %dp, i64 %x64
  %d1p = getelementptr inbounds i8, ptr %dp_1, i64 %x64
  store <8 x i8> %out, ptr %d0p, align 1
  store <8 x i8> %outb, ptr %d1p, align 1
  %x_n = add nuw nsw i32 %x, 8
  br label %col8
row8_n:
  %sp_n = getelementptr inbounds i8, ptr %sp, i64 %ss2
  %ds2_8 = shl i64 %ds64, 1
  %dp_n = getelementptr inbounds i8, ptr %dp, i64 %ds2_8
  %y_n = add nuw nsw i32 %y, 2
  br label %row8

row4_init:
  %t0 = sext i16 %t0_16 to i32
  %t1 = sext i16 %t1_16 to i32
  %t2 = sext i16 %t2_16 to i32
  %t3 = sext i16 %t3_16 to i32
  %t4 = sext i16 %t4_16 to i32
  %t5 = sext i16 %t5_16 to i32
  %t6 = sext i16 %t6_16 to i32
  %t7 = sext i16 %t7_16 to i32
  %qt0_i = insertelement <4 x i32> poison, i32 %t0, i64 0
  %qt0 = shufflevector <4 x i32> %qt0_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt1_i = insertelement <4 x i32> poison, i32 %t1, i64 0
  %qt1 = shufflevector <4 x i32> %qt1_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt2_i = insertelement <4 x i32> poison, i32 %t2, i64 0
  %qt2 = shufflevector <4 x i32> %qt2_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt3_i = insertelement <4 x i32> poison, i32 %t3, i64 0
  %qt3 = shufflevector <4 x i32> %qt3_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt4_i = insertelement <4 x i32> poison, i32 %t4, i64 0
  %qt4 = shufflevector <4 x i32> %qt4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt5_i = insertelement <4 x i32> poison, i32 %t5, i64 0
  %qt5 = shufflevector <4 x i32> %qt5_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt6_i = insertelement <4 x i32> poison, i32 %t6, i64 0
  %qt6 = shufflevector <4 x i32> %qt6_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %qt7_i = insertelement <4 x i32> poison, i32 %t7, i64 0
  %qt7 = shufflevector <4 x i32> %qt7_i, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %row4
row4:
  %y4 = phi i32 [ 0, %row4_init ], [ %y4_n, %row4_b ]
  %sp4 = phi ptr [ %src_m3, %row4_init ], [ %sp4_n, %row4_b ]
  %dp4 = phi ptr [ %dst, %row4_init ], [ %dp4_n, %row4_b ]
  %y4d = icmp sge i32 %y4, %bh
  br i1 %y4d, label %exit, label %row4_b
row4_b:
  %q1p = getelementptr inbounds i8, ptr %sp4, i64 %ss64
  %q2p = getelementptr inbounds i8, ptr %sp4, i64 %ss2
  %q3p = getelementptr inbounds i8, ptr %sp4, i64 %ss3
  %q4p = getelementptr inbounds i8, ptr %sp4, i64 %ss4
  %q5p = getelementptr inbounds i8, ptr %sp4, i64 %ss5
  %q6p = getelementptr inbounds i8, ptr %sp4, i64 %ss6
  %q7p = getelementptr inbounds i8, ptr %sp4, i64 %ss7
  %qv0_8 = load <4 x i8>, ptr %sp4, align 1
  %qv1_8 = load <4 x i8>, ptr %q1p, align 1
  %qv2_8 = load <4 x i8>, ptr %q2p, align 1
  %qv3_8 = load <4 x i8>, ptr %q3p, align 1
  %qv4_8 = load <4 x i8>, ptr %q4p, align 1
  %qv5_8 = load <4 x i8>, ptr %q5p, align 1
  %qv6_8 = load <4 x i8>, ptr %q6p, align 1
  %qv7_8 = load <4 x i8>, ptr %q7p, align 1
  %qv0 = zext <4 x i8> %qv0_8 to <4 x i32>
  %qv1 = zext <4 x i8> %qv1_8 to <4 x i32>
  %qv2 = zext <4 x i8> %qv2_8 to <4 x i32>
  %qv3 = zext <4 x i8> %qv3_8 to <4 x i32>
  %qv4 = zext <4 x i8> %qv4_8 to <4 x i32>
  %qv5 = zext <4 x i8> %qv5_8 to <4 x i32>
  %qv6 = zext <4 x i8> %qv6_8 to <4 x i32>
  %qv7 = zext <4 x i8> %qv7_8 to <4 x i32>
  %qm0 = mul nsw <4 x i32> %qv0, %qt0
  %qm1 = mul nsw <4 x i32> %qv1, %qt1
  %qm2 = mul nsw <4 x i32> %qv2, %qt2
  %qm3 = mul nsw <4 x i32> %qv3, %qt3
  %qm4 = mul nsw <4 x i32> %qv4, %qt4
  %qm5 = mul nsw <4 x i32> %qv5, %qt5
  %qm6 = mul nsw <4 x i32> %qv6, %qt6
  %qm7 = mul nsw <4 x i32> %qv7, %qt7
  %qa01 = add nsw <4 x i32> %qm0, %qm1
  %qa23 = add nsw <4 x i32> %qm2, %qm3
  %qa45 = add nsw <4 x i32> %qm4, %qm5
  %qa67 = add nsw <4 x i32> %qm6, %qm7
  %qa03 = add nsw <4 x i32> %qa01, %qa23
  %qa47 = add nsw <4 x i32> %qa45, %qa67
  %qsum = add nsw <4 x i32> %qa03, %qa47
  %qrnd = add nsw <4 x i32> %qsum, <i32 64, i32 64, i32 64, i32 64>
  %qsh = ashr <4 x i32> %qrnd, <i32 7, i32 7, i32 7, i32 7>
  %qc0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %qsh, <4 x i32> zeroinitializer)
  %qc1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %qc0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %qout = trunc <4 x i32> %qc1 to <4 x i8>
  store <4 x i8> %qout, ptr %dp4, align 1
  %sp4_n = getelementptr inbounds i8, ptr %sp4, i64 %ss64
  %dp4_n = getelementptr inbounds i8, ptr %dp4, i64 %ds64
  %y4_n = add nuw nsw i32 %y4, 1
  br label %row4
exit:
  ret void
}


; Ultra-fast portable LLVM 23 USDOT 2D horizontal 8-tap/4-tap MC (lowers to ARM64 tbl.16b + usdot.4s!)
define internal void @avm_mc_2d_h_usdot(ptr %src_m3, i32 %src_stride, ptr %im_buf, i32 %bw, i32 %im_h, ptr %xf) {
entry:
  %h2_i8 = call i32 @avm_mc_2d_h_6tap_i8mm(ptr %src_m3, i32 %src_stride, ptr %im_buf, i32 %bw, i32 %im_h, ptr %xf)
  %h2_i8_ok = icmp ne i32 %h2_i8, 0
  br i1 %h2_i8_ok, label %exit, label %usdot2_go
usdot2_go:
  %f8_16 = load <8 x i16>, ptr %xf, align 2
  %f8_8 = trunc <8 x i16> %f8_16 to <8 x i8>
  %flo_8 = shufflevector <8 x i8> %f8_8, <8 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2, i32 3>
  %fhi_8 = shufflevector <8 x i8> %f8_8, <8 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 4, i32 5, i32 6, i32 7, i32 4, i32 5, i32 6, i32 7, i32 4, i32 5, i32 6, i32 7>
  %flo = sext <16 x i8> %flo_8 to <16 x i32>
  %fhi = sext <16 x i8> %fhi_8 to <16 x i32>
  %ss64 = sext i32 %src_stride to i64
  %bw64 = zext i32 %bw to i64
  %is4 = icmp eq i32 %bw, 4
  br i1 %is4, label %row4_init, label %chk_16
chk_16:
  %ge16 = icmp sge i32 %bw, 16
  br i1 %ge16, label %row16, label %row8

; 16-pixel-wide 2-row unrolled USDOT 2D horizontal MC!
row16:
  %ss2_64 = shl i64 %ss64, 1
  %bw2_64 = shl i64 %bw64, 1
  %im_h_m1 = sub i32 %im_h, 1
  br label %row16_2
row16_2:
  %y16 = phi i32 [ 0, %row16 ], [ %y16_n, %row16_2n ]
  %sp16 = phi ptr [ %src_m3, %row16 ], [ %sp16_n, %row16_2n ]
  %ip16 = phi ptr [ %im_buf, %row16 ], [ %ip16_n, %row16_2n ]
  %yd16 = icmp sge i32 %y16, %im_h_m1
  br i1 %yd16, label %row16_tail, label %row16_2p
row16_2p:
  %sp16_r1 = getelementptr inbounds i8, ptr %sp16, i64 %ss64
  %ip16_r1 = getelementptr inbounds i16, ptr %ip16, i64 %bw64
  br label %col16_2
col16_2:
  %x16 = phi i32 [ 0, %row16_2p ], [ %x16_n, %col16_2b ]
  %xd16 = icmp sge i32 %x16, %bw
  br i1 %xd16, label %row16_2n, label %col16_2b
col16_2b:
  %x16_64 = zext i32 %x16 to i64
  ; Row y
  %s16_0 = getelementptr inbounds i8, ptr %sp16, i64 %x16_64
  %s16_8 = getelementptr inbounds i8, ptr %s16_0, i64 8
  %raw0 = load volatile <16 x i8>, ptr %s16_0, align 1
  %raw1 = load volatile <16 x i8>, ptr %s16_8, align 1
  ; Row y+1
  %s16b_0 = getelementptr inbounds i8, ptr %sp16_r1, i64 %x16_64
  %s16b_8 = getelementptr inbounds i8, ptr %s16b_0, i64 8
  %raw0b = load volatile <16 x i8>, ptr %s16b_0, align 1
  %raw1b = load volatile <16 x i8>, ptr %s16b_8, align 1
  ; Compute row y
  %u0_16 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 1, i32 2, i32 3, i32 4, i32 2, i32 3, i32 4, i32 5, i32 3, i32 4, i32 5, i32 6>
  %u1_16 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %u2_16 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %u3_16 = shufflevector <16 x i8> %raw1, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %u4_16 = shufflevector <16 x i8> %raw1, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %u0_32_16 = zext <16 x i8> %u0_16 to <16 x i32>
  %u1_32_16 = zext <16 x i8> %u1_16 to <16 x i32>
  %u2_32_16 = zext <16 x i8> %u2_16 to <16 x i32>
  %u3_32_16 = zext <16 x i8> %u3_16 to <16 x i32>
  %u4_32_16 = zext <16 x i8> %u4_16 to <16 x i32>
  %pA0_16 = mul nsw <16 x i32> %u0_32_16, %flo
  %pA1_16 = mul nsw <16 x i32> %u1_32_16, %fhi
  %sA0_16 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pA0_16)
  %sA_16  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sA0_16, <16 x i32> %pA1_16)
  %pB0_16 = mul nsw <16 x i32> %u1_32_16, %flo
  %pB1_16 = mul nsw <16 x i32> %u2_32_16, %fhi
  %sB0_16 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pB0_16)
  %sB_16  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sB0_16, <16 x i32> %pB1_16)
  %pC0_16 = mul nsw <16 x i32> %u2_32_16, %flo
  %pC1_16 = mul nsw <16 x i32> %u3_32_16, %fhi
  %sC0_16 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pC0_16)
  %sC_16  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sC0_16, <16 x i32> %pC1_16)
  %pD0_16 = mul nsw <16 x i32> %u3_32_16, %flo
  %pD1_16 = mul nsw <16 x i32> %u4_32_16, %fhi
  %sD0_16 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pD0_16)
  %sD_16  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sD0_16, <16 x i32> %pD1_16)
  %shA_16 = ashr <4 x i32> %sA_16, <i32 3, i32 3, i32 3, i32 3>
  %shB_16 = ashr <4 x i32> %sB_16, <i32 3, i32 3, i32 3, i32 3>
  %shC_16 = ashr <4 x i32> %sC_16, <i32 3, i32 3, i32 3, i32 3>
  %shD_16 = ashr <4 x i32> %sD_16, <i32 3, i32 3, i32 3, i32 3>
  %oA_16 = trunc <4 x i32> %shA_16 to <4 x i16>
  %oB_16 = trunc <4 x i32> %shB_16 to <4 x i16>
  %oC_16 = trunc <4 x i32> %shC_16 to <4 x i16>
  %oD_16 = trunc <4 x i32> %shD_16 to <4 x i16>
  %out0_16 = shufflevector <4 x i16> %oA_16, <4 x i16> %oB_16, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %out1_16 = shufflevector <4 x i16> %oC_16, <4 x i16> %oD_16, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i16_0 = getelementptr inbounds i16, ptr %ip16, i64 %x16_64
  %i16_8 = getelementptr inbounds i16, ptr %i16_0, i64 8
  store <8 x i16> %out0_16, ptr %i16_0, align 2
  store <8 x i16> %out1_16, ptr %i16_8, align 2
  ; Compute row y+1
  %u0_16b = shufflevector <16 x i8> %raw0b, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 1, i32 2, i32 3, i32 4, i32 2, i32 3, i32 4, i32 5, i32 3, i32 4, i32 5, i32 6>
  %u1_16b = shufflevector <16 x i8> %raw0b, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %u2_16b = shufflevector <16 x i8> %raw0b, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %u3_16b = shufflevector <16 x i8> %raw1b, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %u4_16b = shufflevector <16 x i8> %raw1b, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %u0_32b = zext <16 x i8> %u0_16b to <16 x i32>
  %u1_32b = zext <16 x i8> %u1_16b to <16 x i32>
  %u2_32b = zext <16 x i8> %u2_16b to <16 x i32>
  %u3_32b = zext <16 x i8> %u3_16b to <16 x i32>
  %u4_32b = zext <16 x i8> %u4_16b to <16 x i32>
  %pA0b = mul nsw <16 x i32> %u0_32b, %flo
  %pA1b = mul nsw <16 x i32> %u1_32b, %fhi
  %sA0b = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pA0b)
  %sAb  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sA0b, <16 x i32> %pA1b)
  %pB0b = mul nsw <16 x i32> %u1_32b, %flo
  %pB1b = mul nsw <16 x i32> %u2_32b, %fhi
  %sB0b = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pB0b)
  %sBb  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sB0b, <16 x i32> %pB1b)
  %pC0b = mul nsw <16 x i32> %u2_32b, %flo
  %pC1b = mul nsw <16 x i32> %u3_32b, %fhi
  %sC0b = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pC0b)
  %sCb  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sC0b, <16 x i32> %pC1b)
  %pD0b = mul nsw <16 x i32> %u3_32b, %flo
  %pD1b = mul nsw <16 x i32> %u4_32b, %fhi
  %sD0b = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pD0b)
  %sDb  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sD0b, <16 x i32> %pD1b)
  %shAb = ashr <4 x i32> %sAb, <i32 3, i32 3, i32 3, i32 3>
  %shBb = ashr <4 x i32> %sBb, <i32 3, i32 3, i32 3, i32 3>
  %shCb = ashr <4 x i32> %sCb, <i32 3, i32 3, i32 3, i32 3>
  %shDb = ashr <4 x i32> %sDb, <i32 3, i32 3, i32 3, i32 3>
  %oAb = trunc <4 x i32> %shAb to <4 x i16>
  %oBb = trunc <4 x i32> %shBb to <4 x i16>
  %oCb = trunc <4 x i32> %shCb to <4 x i16>
  %oDb = trunc <4 x i32> %shDb to <4 x i16>
  %out0b = shufflevector <4 x i16> %oAb, <4 x i16> %oBb, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %out1b = shufflevector <4 x i16> %oCb, <4 x i16> %oDb, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i16b_0 = getelementptr inbounds i16, ptr %ip16_r1, i64 %x16_64
  %i16b_8 = getelementptr inbounds i16, ptr %i16b_0, i64 8
  store <8 x i16> %out0b, ptr %i16b_0, align 2
  store <8 x i16> %out1b, ptr %i16b_8, align 2
  %x16_n = add nuw nsw i32 %x16, 16
  br label %col16_2
row16_2n:
  %sp16_n = getelementptr inbounds i8, ptr %sp16, i64 %ss2_64
  %ip16_n = getelementptr inbounds i16, ptr %ip16, i64 %bw2_64
  %y16_n = add nuw nsw i32 %y16, 2
  br label %row16_2
row16_tail:
  %yt_d = icmp sge i32 %y16, %im_h
  br i1 %yt_d, label %exit, label %col16_t
col16_t:
  %xt = phi i32 [ 0, %row16_tail ], [ %xt_n, %col16_tb ]
  %xtd = icmp sge i32 %xt, %bw
  br i1 %xtd, label %exit, label %col16_tb
col16_tb:
  %xt_64 = zext i32 %xt to i64
  %st_0 = getelementptr inbounds i8, ptr %sp16, i64 %xt_64
  %st_8 = getelementptr inbounds i8, ptr %st_0, i64 8
  %traw0 = load volatile <16 x i8>, ptr %st_0, align 1
  %traw1 = load volatile <16 x i8>, ptr %st_8, align 1
  %tu0 = shufflevector <16 x i8> %traw0, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 1, i32 2, i32 3, i32 4, i32 2, i32 3, i32 4, i32 5, i32 3, i32 4, i32 5, i32 6>
  %tu1 = shufflevector <16 x i8> %traw0, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %tu2 = shufflevector <16 x i8> %traw0, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %tu3 = shufflevector <16 x i8> %traw1, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %tu4 = shufflevector <16 x i8> %traw1, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %tu0_32 = zext <16 x i8> %tu0 to <16 x i32>
  %tu1_32 = zext <16 x i8> %tu1 to <16 x i32>
  %tu2_32 = zext <16 x i8> %tu2 to <16 x i32>
  %tu3_32 = zext <16 x i8> %tu3 to <16 x i32>
  %tu4_32 = zext <16 x i8> %tu4 to <16 x i32>
  %tpA0 = mul nsw <16 x i32> %tu0_32, %flo
  %tpA1 = mul nsw <16 x i32> %tu1_32, %fhi
  %tsA0 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %tpA0)
  %tsA  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %tsA0, <16 x i32> %tpA1)
  %tpB0 = mul nsw <16 x i32> %tu1_32, %flo
  %tpB1 = mul nsw <16 x i32> %tu2_32, %fhi
  %tsB0 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %tpB0)
  %tsB  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %tsB0, <16 x i32> %tpB1)
  %tpC0 = mul nsw <16 x i32> %tu2_32, %flo
  %tpC1 = mul nsw <16 x i32> %tu3_32, %fhi
  %tsC0 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %tpC0)
  %tsC  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %tsC0, <16 x i32> %tpC1)
  %tpD0 = mul nsw <16 x i32> %tu3_32, %flo
  %tpD1 = mul nsw <16 x i32> %tu4_32, %fhi
  %tsD0 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %tpD0)
  %tsD  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %tsD0, <16 x i32> %tpD1)
  %tshA = ashr <4 x i32> %tsA, <i32 3, i32 3, i32 3, i32 3>
  %tshB = ashr <4 x i32> %tsB, <i32 3, i32 3, i32 3, i32 3>
  %tshC = ashr <4 x i32> %tsC, <i32 3, i32 3, i32 3, i32 3>
  %tshD = ashr <4 x i32> %tsD, <i32 3, i32 3, i32 3, i32 3>
  %toA = trunc <4 x i32> %tshA to <4 x i16>
  %toB = trunc <4 x i32> %tshB to <4 x i16>
  %toC = trunc <4 x i32> %tshC to <4 x i16>
  %toD = trunc <4 x i32> %tshD to <4 x i16>
  %tout0 = shufflevector <4 x i16> %toA, <4 x i16> %toB, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %tout1 = shufflevector <4 x i16> %toC, <4 x i16> %toD, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %it_0 = getelementptr inbounds i16, ptr %ip16, i64 %xt_64
  %it_8 = getelementptr inbounds i16, ptr %it_0, i64 8
  store <8 x i16> %tout0, ptr %it_0, align 2
  store <8 x i16> %tout1, ptr %it_8, align 2
  %xt_n = add nuw nsw i32 %xt, 16
  br label %col16_t

row8:
  %y = phi i32 [ 0, %chk_16 ], [ %y_n, %row8_n ]
  %sp = phi ptr [ %src_m3, %chk_16 ], [ %sp_n, %row8_n ]
  %ip = phi ptr [ %im_buf, %chk_16 ], [ %ip_n, %row8_n ]
  %yd = icmp sge i32 %y, %im_h
  br i1 %yd, label %exit, label %col8
col8:
  %x = phi i32 [ 0, %row8 ], [ %x_n, %col8_b ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %row8_n, label %col8_b
col8_b:
  %x64 = zext i32 %x to i64
  %s0p = getelementptr inbounds i8, ptr %sp, i64 %x64
  %raw = load volatile <16 x i8>, ptr %s0p, align 1
  ; 3 tbl.16b shuffles (u1 is shared by pixels 0..3 hi-taps and pixels 4..7 lo-taps!) + 4 usdot.4s!
  %u0 = shufflevector <16 x i8> %raw, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 1, i32 2, i32 3, i32 4, i32 2, i32 3, i32 4, i32 5, i32 3, i32 4, i32 5, i32 6>
  %u1 = shufflevector <16 x i8> %raw, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 5, i32 6, i32 7, i32 8, i32 6, i32 7, i32 8, i32 9, i32 7, i32 8, i32 9, i32 10>
  %u2 = shufflevector <16 x i8> %raw, <16 x i8> poison, <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 12, i32 10, i32 11, i32 12, i32 13, i32 11, i32 12, i32 13, i32 14>
  %u0_32 = zext <16 x i8> %u0 to <16 x i32>
  %u1_32 = zext <16 x i8> %u1 to <16 x i32>
  %u2_32 = zext <16 x i8> %u2 to <16 x i32>
  %pA0 = mul nsw <16 x i32> %u0_32, %flo
  %pA1 = mul nsw <16 x i32> %u1_32, %fhi
  %sA0 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pA0)
  %sA  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sA0, <16 x i32> %pA1)
  %pB0 = mul nsw <16 x i32> %u1_32, %flo
  %pB1 = mul nsw <16 x i32> %u2_32, %fhi
  %sB0 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %pB0)
  %sB  = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> %sB0, <16 x i32> %pB1)
  %shA = ashr <4 x i32> %sA, <i32 3, i32 3, i32 3, i32 3>
  %shB = ashr <4 x i32> %sB, <i32 3, i32 3, i32 3, i32 3>
  %oA = trunc <4 x i32> %shA to <4 x i16>
  %oB = trunc <4 x i32> %shB to <4 x i16>
  %out8 = shufflevector <4 x i16> %oA, <4 x i16> %oB, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i0p = getelementptr inbounds i16, ptr %ip, i64 %x64
  store <8 x i16> %out8, ptr %i0p, align 2
  %x_n = add nuw nsw i32 %x, 8
  br label %col8
row8_n:
  %sp_n = getelementptr inbounds i8, ptr %sp, i64 %ss64
  %ip_n = getelementptr inbounds i16, ptr %ip, i64 %bw64
  %y_n = add nuw nsw i32 %y, 1
  br label %row8

row4_init:
  ; bw == 4 uses 4-tap filter [f2,f3,f4,f5]: 1 tbl + 1 usdot.4s per row!
  %f4_8 = shufflevector <8 x i8> %f8_8, <8 x i8> poison, <16 x i32> <i32 2, i32 3, i32 4, i32 5, i32 2, i32 3, i32 4, i32 5, i32 2, i32 3, i32 4, i32 5, i32 2, i32 3, i32 4, i32 5>
  %f4 = sext <16 x i8> %f4_8 to <16 x i32>
  br label %row4
row4:
  %y4 = phi i32 [ 0, %row4_init ], [ %y4_n, %row4_b ]
  %sp4 = phi ptr [ %src_m3, %row4_init ], [ %sp4_n, %row4_b ]
  %ip4 = phi ptr [ %im_buf, %row4_init ], [ %ip4_n, %row4_b ]
  %y4d = icmp sge i32 %y4, %im_h
  br i1 %y4d, label %exit, label %row4_b
row4_b:
  %sp4_2 = getelementptr inbounds i8, ptr %sp4, i64 2
  %r4 = load volatile <8 x i8>, ptr %sp4_2, align 1
  %u4 = shufflevector <8 x i8> %r4, <8 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 1, i32 2, i32 3, i32 4, i32 2, i32 3, i32 4, i32 5, i32 3, i32 4, i32 5, i32 6>
  %u4_32 = zext <16 x i8> %u4 to <16 x i32>
  %p4 = mul nsw <16 x i32> %u4_32, %f4
  %s4 = call <4 x i32> @llvm.vector.partial.reduce.add.v4i32.v16i32(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i32> %p4)
  %sh4 = ashr <4 x i32> %s4, <i32 3, i32 3, i32 3, i32 3>
  %o4 = trunc <4 x i32> %sh4 to <4 x i16>
  store <4 x i16> %o4, ptr %ip4, align 2
  %sp4_n = getelementptr inbounds i8, ptr %sp4, i64 %ss64
  %ip4_n = getelementptr inbounds i16, ptr %ip4, i64 %bw64
  %y4_n = add nuw nsw i32 %y4, 1
  br label %row4
exit:
  ret void
}


; Fast in-bounds 2D horizontal pass (writes i16 intermediate buffer) using <8 x i16> signed-offset SIMD (1x 128-bit load per 8 pixels)
define internal void @avm_mc_2d_h_fast(ptr %src_m3, i32 %src_stride, ptr %im_buf, i32 %bw, i32 %im_h, ptr %xf) {
entry:
  %t0_16 = load i16, ptr %xf, align 2
  %p1 = getelementptr inbounds i16, ptr %xf, i64 1
  %t1_16 = load i16, ptr %p1, align 2
  %p2 = getelementptr inbounds i16, ptr %xf, i64 2
  %t2_16 = load i16, ptr %p2, align 2
  %p3 = getelementptr inbounds i16, ptr %xf, i64 3
  %t3_16 = load i16, ptr %p3, align 2
  %p4 = getelementptr inbounds i16, ptr %xf, i64 4
  %t4_16 = load i16, ptr %p4, align 2
  %p5 = getelementptr inbounds i16, ptr %xf, i64 5
  %t5_16 = load i16, ptr %p5, align 2
  %p6 = getelementptr inbounds i16, ptr %xf, i64 6
  %t6_16 = load i16, ptr %p6, align 2
  %p7 = getelementptr inbounds i16, ptr %xf, i64 7
  %t7_16 = load i16, ptr %p7, align 2
  ; All subpel != 0 AV2 taps fit in signed i8 [-128, 127].
  ; sext <8 x i8> * sext <8 x i8> lowers to ARM64 SMULL.8H / SMLAL.8H (zero SSHLL!).
  %t0_8 = trunc i16 %t0_16 to i8
  %t1_8 = trunc i16 %t1_16 to i8
  %t2_8 = trunc i16 %t2_16 to i8
  %t3_8 = trunc i16 %t3_16 to i8
  %t4_8 = trunc i16 %t4_16 to i8
  %t5_8 = trunc i16 %t5_16 to i8
  %t6_8 = trunc i16 %t6_16 to i8
  %t7_8 = trunc i16 %t7_16 to i8
  %vt0_i = insertelement <8 x i8> poison, i8 %t0_8, i64 0
  %vt0_8 = shufflevector <8 x i8> %vt0_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt0 = sext <8 x i8> %vt0_8 to <8 x i16>
  %vt1_i = insertelement <8 x i8> poison, i8 %t1_8, i64 0
  %vt1_8 = shufflevector <8 x i8> %vt1_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt1 = sext <8 x i8> %vt1_8 to <8 x i16>
  %vt2_i = insertelement <8 x i8> poison, i8 %t2_8, i64 0
  %vt2_8 = shufflevector <8 x i8> %vt2_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt2 = sext <8 x i8> %vt2_8 to <8 x i16>
  %vt3_i = insertelement <8 x i8> poison, i8 %t3_8, i64 0
  %vt3_8 = shufflevector <8 x i8> %vt3_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt3 = sext <8 x i8> %vt3_8 to <8 x i16>
  %vt4_i = insertelement <8 x i8> poison, i8 %t4_8, i64 0
  %vt4_8 = shufflevector <8 x i8> %vt4_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt4 = sext <8 x i8> %vt4_8 to <8 x i16>
  %vt5_i = insertelement <8 x i8> poison, i8 %t5_8, i64 0
  %vt5_8 = shufflevector <8 x i8> %vt5_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt5 = sext <8 x i8> %vt5_8 to <8 x i16>
  %vt6_i = insertelement <8 x i8> poison, i8 %t6_8, i64 0
  %vt6_8 = shufflevector <8 x i8> %vt6_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt6 = sext <8 x i8> %vt6_8 to <8 x i16>
  %vt7_i = insertelement <8 x i8> poison, i8 %t7_8, i64 0
  %vt7_8 = shufflevector <8 x i8> %vt7_i, <8 x i8> poison, <8 x i32> zeroinitializer
  %vt7 = sext <8 x i8> %vt7_8 to <8 x i16>
  %ss64 = sext i32 %src_stride to i64
  %bw64 = zext i32 %bw to i64
  %z07 = or i16 %t0_16, %t7_16
  %is6tap = icmp eq i16 %z07, 0
  %is4 = icmp eq i32 %bw, 4
  br i1 %is4, label %row4_init, label %chk_16
chk_16:
  %ge16 = icmp sge i32 %bw, 16
  br i1 %ge16, label %chk_16_taps, label %chk_8_taps
chk_16_taps:
  br i1 %is6tap, label %row16_6, label %row16
chk_8_taps:
  br i1 %is6tap, label %row8_6, label %row8

; Fast 6-tap (t0 == 0 && t7 == 0) 16-pixel-wide SMULL/SMLAL path
row16_6:
  %y166 = phi i32 [ 0, %chk_16_taps ], [ %y166_n, %row16_6_n ]
  %sp166 = phi ptr [ %src_m3, %chk_16_taps ], [ %sp166_n, %row16_6_n ]
  %ip166 = phi ptr [ %im_buf, %chk_16_taps ], [ %ip166_n, %row16_6_n ]
  %yd166 = icmp sge i32 %y166, %im_h
  br i1 %yd166, label %exit, label %col16_6
col16_6:
  %x166 = phi i32 [ 0, %row16_6 ], [ %x166_n, %col16_6_b ]
  %xd166 = icmp sge i32 %x166, %bw
  br i1 %xd166, label %row16_6_n, label %col16_6_b
col16_6_b:
  %x166_64 = zext i32 %x166 to i64
  %s166_0 = getelementptr inbounds i8, ptr %sp166, i64 %x166_64
  %s166_1 = getelementptr inbounds i8, ptr %s166_0, i64 8
  %rA6 = load <16 x i8>, ptr %s166_0, align 1
  %rB6 = load <16 x i8>, ptr %s166_1, align 1
  %qA6 = xor <16 x i8> %rA6, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qB6 = xor <16 x i8> %rB6, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %a16_8 = shufflevector <16 x i8> %qA6, <16 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %a26_8 = shufflevector <16 x i8> %qA6, <16 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %a36_8 = shufflevector <16 x i8> %qA6, <16 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a46_8 = shufflevector <16 x i8> %qA6, <16 x i8> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11>
  %a56_8 = shufflevector <16 x i8> %qA6, <16 x i8> poison, <8 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12>
  %a66_8 = shufflevector <16 x i8> %qA6, <16 x i8> poison, <8 x i32> <i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %a16_s = sext <8 x i8> %a16_8 to <8 x i16>
  %a26_s = sext <8 x i8> %a26_8 to <8 x i16>
  %a36_s = sext <8 x i8> %a36_8 to <8 x i16>
  %a46_s = sext <8 x i8> %a46_8 to <8 x i16>
  %a56_s = sext <8 x i8> %a56_8 to <8 x i16>
  %a66_s = sext <8 x i8> %a66_8 to <8 x i16>
  %am16 = mul nsw <8 x i16> %a16_s, %vt1
  %am26 = mul nsw <8 x i16> %a26_s, %vt2
  %am36 = mul nsw <8 x i16> %a36_s, %vt3
  %am46 = mul nsw <8 x i16> %a46_s, %vt4
  %am56 = mul nsw <8 x i16> %a56_s, %vt5
  %am66 = mul nsw <8 x i16> %a66_s, %vt6
  %as26 = add nsw <8 x i16> %am16, %am26
  %as36 = add nsw <8 x i16> %as26, %am36
  %as46 = add nsw <8 x i16> %as36, %am46
  %as56 = add nsw <8 x i16> %as46, %am56
  %as66 = add nsw <8 x i16> %as56, %am66
  %asum6 = add nsw <8 x i16> %as66, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %ash6 = ashr <8 x i16> %asum6, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %aout6 = add nsw <8 x i16> %ash6, <i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096>
  %b16_8 = shufflevector <16 x i8> %qB6, <16 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %b26_8 = shufflevector <16 x i8> %qB6, <16 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %b36_8 = shufflevector <16 x i8> %qB6, <16 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %b46_8 = shufflevector <16 x i8> %qB6, <16 x i8> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11>
  %b56_8 = shufflevector <16 x i8> %qB6, <16 x i8> poison, <8 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12>
  %b66_8 = shufflevector <16 x i8> %qB6, <16 x i8> poison, <8 x i32> <i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %b16_s = sext <8 x i8> %b16_8 to <8 x i16>
  %b26_s = sext <8 x i8> %b26_8 to <8 x i16>
  %b36_s = sext <8 x i8> %b36_8 to <8 x i16>
  %b46_s = sext <8 x i8> %b46_8 to <8 x i16>
  %b56_s = sext <8 x i8> %b56_8 to <8 x i16>
  %b66_s = sext <8 x i8> %b66_8 to <8 x i16>
  %bm16 = mul nsw <8 x i16> %b16_s, %vt1
  %bm26 = mul nsw <8 x i16> %b26_s, %vt2
  %bm36 = mul nsw <8 x i16> %b36_s, %vt3
  %bm46 = mul nsw <8 x i16> %b46_s, %vt4
  %bm56 = mul nsw <8 x i16> %b56_s, %vt5
  %bm66 = mul nsw <8 x i16> %b66_s, %vt6
  %bs26 = add nsw <8 x i16> %bm16, %bm26
  %bs36 = add nsw <8 x i16> %bs26, %bm36
  %bs46 = add nsw <8 x i16> %bs36, %bm46
  %bs56 = add nsw <8 x i16> %bs46, %bm56
  %bs66 = add nsw <8 x i16> %bs56, %bm66
  %bsum6 = add nsw <8 x i16> %bs66, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %bsh6 = ashr <8 x i16> %bsum6, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %bout6 = add nsw <8 x i16> %bsh6, <i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096>
  %i166_0 = getelementptr inbounds i16, ptr %ip166, i64 %x166_64
  %i166_1 = getelementptr inbounds i16, ptr %i166_0, i64 8
  store <8 x i16> %aout6, ptr %i166_0, align 2
  store <8 x i16> %bout6, ptr %i166_1, align 2
  %x166_n = add nuw nsw i32 %x166, 16
  br label %col16_6
row16_6_n:
  %sp166_n = getelementptr inbounds i8, ptr %sp166, i64 %ss64
  %ip166_n = getelementptr inbounds i16, ptr %ip166, i64 %bw64
  %y166_n = add nuw nsw i32 %y166, 1
  br label %row16_6

; Fast 6-tap 8-pixel-wide SMULL/SMLAL path for bw == 8
row8_6:
  %y86 = phi i32 [ 0, %chk_8_taps ], [ %y86_n, %row8_6_n ]
  %sp86 = phi ptr [ %src_m3, %chk_8_taps ], [ %sp86_n, %row8_6_n ]
  %ip86 = phi ptr [ %im_buf, %chk_8_taps ], [ %ip86_n, %row8_6_n ]
  %yd86 = icmp sge i32 %y86, %im_h
  br i1 %yd86, label %exit, label %col8_6
col8_6:
  %x86 = phi i32 [ 0, %row8_6 ], [ %x86_n, %col8_6_b ]
  %xd86 = icmp sge i32 %x86, %bw
  br i1 %xd86, label %row8_6_n, label %col8_6_b
col8_6_b:
  %x86_64 = zext i32 %x86 to i64
  %s86_p = getelementptr inbounds i8, ptr %sp86, i64 %x86_64
  %raw86 = load <16 x i8>, ptr %s86_p, align 1
  %q86 = xor <16 x i8> %raw86, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %e1_8 = shufflevector <16 x i8> %q86, <16 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %e2_8 = shufflevector <16 x i8> %q86, <16 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %e3_8 = shufflevector <16 x i8> %q86, <16 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %e4_8 = shufflevector <16 x i8> %q86, <16 x i8> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11>
  %e5_8 = shufflevector <16 x i8> %q86, <16 x i8> poison, <8 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12>
  %e6_8 = shufflevector <16 x i8> %q86, <16 x i8> poison, <8 x i32> <i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %e1 = sext <8 x i8> %e1_8 to <8 x i16>
  %e2 = sext <8 x i8> %e2_8 to <8 x i16>
  %e3 = sext <8 x i8> %e3_8 to <8 x i16>
  %e4 = sext <8 x i8> %e4_8 to <8 x i16>
  %e5 = sext <8 x i8> %e5_8 to <8 x i16>
  %e6 = sext <8 x i8> %e6_8 to <8 x i16>
  %em1 = mul nsw <8 x i16> %e1, %vt1
  %em2 = mul nsw <8 x i16> %e2, %vt2
  %em3 = mul nsw <8 x i16> %e3, %vt3
  %em4 = mul nsw <8 x i16> %e4, %vt4
  %em5 = mul nsw <8 x i16> %e5, %vt5
  %em6 = mul nsw <8 x i16> %e6, %vt6
  %ea2 = add nsw <8 x i16> %em1, %em2
  %ea3 = add nsw <8 x i16> %ea2, %em3
  %ea4 = add nsw <8 x i16> %ea3, %em4
  %ea5 = add nsw <8 x i16> %ea4, %em5
  %ea6 = add nsw <8 x i16> %ea5, %em6
  %esum = add nsw <8 x i16> %ea6, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %esh = ashr <8 x i16> %esum, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %eout = add nsw <8 x i16> %esh, <i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096>
  %i86_p = getelementptr inbounds i16, ptr %ip86, i64 %x86_64
  store <8 x i16> %eout, ptr %i86_p, align 2
  %x86_n = add nuw nsw i32 %x86, 8
  br label %col8_6
row8_6_n:
  %sp86_n = getelementptr inbounds i8, ptr %sp86, i64 %ss64
  %ip86_n = getelementptr inbounds i16, ptr %ip86, i64 %bw64
  %y86_n = add nuw nsw i32 %y86, 1
  br label %row8_6

; 16-pixel-wide unrolled <8 x i8> -> <8 x i16> SMULL/SMLAL SIMD path for bw in {16, 32, 64}
row16:
  %y16 = phi i32 [ 0, %chk_16_taps ], [ %y16_n, %row16_n ]
  %sp16 = phi ptr [ %src_m3, %chk_16_taps ], [ %sp16_n, %row16_n ]
  %ip16 = phi ptr [ %im_buf, %chk_16_taps ], [ %ip16_n, %row16_n ]
  %yd16 = icmp sge i32 %y16, %im_h
  br i1 %yd16, label %exit, label %col16
col16:
  %x16 = phi i32 [ 0, %row16 ], [ %x16_n, %col16_b ]
  %xd16 = icmp sge i32 %x16, %bw
  br i1 %xd16, label %row16_n, label %col16_b
col16_b:
  %x16_64 = zext i32 %x16 to i64
  %s16_0 = getelementptr inbounds i8, ptr %sp16, i64 %x16_64
  %s16_1 = getelementptr inbounds i8, ptr %s16_0, i64 8
  %rawA = load <16 x i8>, ptr %s16_0, align 1
  %rawB = load <16 x i8>, ptr %s16_1, align 1
  %qA = xor <16 x i8> %rawA, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %qB = xor <16 x i8> %rawB, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  ; First 8 pixels
  %a0_8 = shufflevector <16 x i8> %qA, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %a1_8 = shufflevector <16 x i8> %qA, <16 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %a2_8 = shufflevector <16 x i8> %qA, <16 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %a3_8 = shufflevector <16 x i8> %qA, <16 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a4_8 = shufflevector <16 x i8> %qA, <16 x i8> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11>
  %a5_8 = shufflevector <16 x i8> %qA, <16 x i8> poison, <8 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12>
  %a6_8 = shufflevector <16 x i8> %qA, <16 x i8> poison, <8 x i32> <i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %a7_8 = shufflevector <16 x i8> %qA, <16 x i8> poison, <8 x i32> <i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %a0 = sext <8 x i8> %a0_8 to <8 x i16>
  %a1 = sext <8 x i8> %a1_8 to <8 x i16>
  %a2 = sext <8 x i8> %a2_8 to <8 x i16>
  %a3 = sext <8 x i8> %a3_8 to <8 x i16>
  %a4 = sext <8 x i8> %a4_8 to <8 x i16>
  %a5 = sext <8 x i8> %a5_8 to <8 x i16>
  %a6 = sext <8 x i8> %a6_8 to <8 x i16>
  %a7 = sext <8 x i8> %a7_8 to <8 x i16>
  %am0 = mul nsw <8 x i16> %a0, %vt0
  %am1 = mul nsw <8 x i16> %a1, %vt1
  %am2 = mul nsw <8 x i16> %a2, %vt2
  %am3 = mul nsw <8 x i16> %a3, %vt3
  %am4 = mul nsw <8 x i16> %a4, %vt4
  %am5 = mul nsw <8 x i16> %a5, %vt5
  %am6 = mul nsw <8 x i16> %a6, %vt6
  %am7 = mul nsw <8 x i16> %a7, %vt7
  %as1 = add nsw <8 x i16> %am0, %am1
  %as2 = add nsw <8 x i16> %as1, %am2
  %as3 = add nsw <8 x i16> %as2, %am3
  %as4 = add nsw <8 x i16> %as3, %am4
  %as5 = add nsw <8 x i16> %as4, %am5
  %as6 = add nsw <8 x i16> %as5, %am6
  %asum0 = add nsw <8 x i16> %as6, %am7
  %asum = add nsw <8 x i16> %asum0, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %ash = ashr <8 x i16> %asum, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %aout = add nsw <8 x i16> %ash, <i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096>
  ; Second 8 pixels
  %b0_8 = shufflevector <16 x i8> %qB, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %b1_8 = shufflevector <16 x i8> %qB, <16 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %b2_8 = shufflevector <16 x i8> %qB, <16 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %b3_8 = shufflevector <16 x i8> %qB, <16 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %b4_8 = shufflevector <16 x i8> %qB, <16 x i8> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11>
  %b5_8 = shufflevector <16 x i8> %qB, <16 x i8> poison, <8 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12>
  %b6_8 = shufflevector <16 x i8> %qB, <16 x i8> poison, <8 x i32> <i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %b7_8 = shufflevector <16 x i8> %qB, <16 x i8> poison, <8 x i32> <i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %b0 = sext <8 x i8> %b0_8 to <8 x i16>
  %b1 = sext <8 x i8> %b1_8 to <8 x i16>
  %b2 = sext <8 x i8> %b2_8 to <8 x i16>
  %b3 = sext <8 x i8> %b3_8 to <8 x i16>
  %b4 = sext <8 x i8> %b4_8 to <8 x i16>
  %b5 = sext <8 x i8> %b5_8 to <8 x i16>
  %b6 = sext <8 x i8> %b6_8 to <8 x i16>
  %b7 = sext <8 x i8> %b7_8 to <8 x i16>
  %bm0 = mul nsw <8 x i16> %b0, %vt0
  %bm1 = mul nsw <8 x i16> %b1, %vt1
  %bm2 = mul nsw <8 x i16> %b2, %vt2
  %bm3 = mul nsw <8 x i16> %b3, %vt3
  %bm4 = mul nsw <8 x i16> %b4, %vt4
  %bm5 = mul nsw <8 x i16> %b5, %vt5
  %bm6 = mul nsw <8 x i16> %b6, %vt6
  %bm7 = mul nsw <8 x i16> %b7, %vt7
  %bs1 = add nsw <8 x i16> %bm0, %bm1
  %bs2 = add nsw <8 x i16> %bs1, %bm2
  %bs3 = add nsw <8 x i16> %bs2, %bm3
  %bs4 = add nsw <8 x i16> %bs3, %bm4
  %bs5 = add nsw <8 x i16> %bs4, %bm5
  %bs6 = add nsw <8 x i16> %bs5, %bm6
  %bsum0 = add nsw <8 x i16> %bs6, %bm7
  %bsum = add nsw <8 x i16> %bsum0, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %bsh = ashr <8 x i16> %bsum, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %bout = add nsw <8 x i16> %bsh, <i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096>
  %i16_0 = getelementptr inbounds i16, ptr %ip16, i64 %x16_64
  %i16_1 = getelementptr inbounds i16, ptr %i16_0, i64 8
  store <8 x i16> %aout, ptr %i16_0, align 2
  store <8 x i16> %bout, ptr %i16_1, align 2
  %x16_n = add nuw nsw i32 %x16, 16
  br label %col16
row16_n:
  %sp16_n = getelementptr inbounds i8, ptr %sp16, i64 %ss64
  %ip16_n = getelementptr inbounds i16, ptr %ip16, i64 %bw64
  %y16_n = add nuw nsw i32 %y16, 1
  br label %row16

row8:
  %y = phi i32 [ 0, %chk_8_taps ], [ %y_n, %row8_n ]
  %sp = phi ptr [ %src_m3, %chk_8_taps ], [ %sp_n, %row8_n ]
  %ip = phi ptr [ %im_buf, %chk_8_taps ], [ %ip_n, %row8_n ]
  %yd = icmp sge i32 %y, %im_h
  br i1 %yd, label %exit, label %col8
col8:
  %x = phi i32 [ 0, %row8 ], [ %x_n, %col8_b ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %row8_n, label %col8_b
col8_b:
  %x64 = zext i32 %x to i64
  %s0p = getelementptr inbounds i8, ptr %sp, i64 %x64
  %raw16 = load <16 x i8>, ptr %s0p, align 1
  %q16 = xor <16 x i8> %raw16, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %v0_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %v1_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %v2_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %v3_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %v4_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11>
  %v5_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12>
  %v6_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %v7_8 = shufflevector <16 x i8> %q16, <16 x i8> poison, <8 x i32> <i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %v0 = sext <8 x i8> %v0_8 to <8 x i16>
  %v1 = sext <8 x i8> %v1_8 to <8 x i16>
  %v2 = sext <8 x i8> %v2_8 to <8 x i16>
  %v3 = sext <8 x i8> %v3_8 to <8 x i16>
  %v4 = sext <8 x i8> %v4_8 to <8 x i16>
  %v5 = sext <8 x i8> %v5_8 to <8 x i16>
  %v6 = sext <8 x i8> %v6_8 to <8 x i16>
  %v7 = sext <8 x i8> %v7_8 to <8 x i16>
  %m0 = mul nsw <8 x i16> %v0, %vt0
  %m1 = mul nsw <8 x i16> %v1, %vt1
  %m2 = mul nsw <8 x i16> %v2, %vt2
  %m3 = mul nsw <8 x i16> %v3, %vt3
  %m4 = mul nsw <8 x i16> %v4, %vt4
  %m5 = mul nsw <8 x i16> %v5, %vt5
  %m6 = mul nsw <8 x i16> %v6, %vt6
  %m7 = mul nsw <8 x i16> %v7, %vt7
  %c1 = add nsw <8 x i16> %m0, %m1
  %c2 = add nsw <8 x i16> %c1, %m2
  %c3 = add nsw <8 x i16> %c2, %m3
  %c4 = add nsw <8 x i16> %c3, %m4
  %c5 = add nsw <8 x i16> %c4, %m5
  %c6 = add nsw <8 x i16> %c5, %m6
  %sum0 = add nsw <8 x i16> %c6, %m7
  %sum = add nsw <8 x i16> %sum0, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %sh = ashr <8 x i16> %sum, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %out = add nsw <8 x i16> %sh, <i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096>
  %i0p = getelementptr inbounds i16, ptr %ip, i64 %x64
  store <8 x i16> %out, ptr %i0p, align 2
  %x_n = add nuw nsw i32 %x, 8
  br label %col8
row8_n:
  %sp_n = getelementptr inbounds i8, ptr %sp, i64 %ss64
  %ip_n = getelementptr inbounds i16, ptr %ip, i64 %bw64
  %y_n = add nuw nsw i32 %y, 1
  br label %row8

row4_init:
  br label %row4
row4:
  %y4 = phi i32 [ 0, %row4_init ], [ %y4_n, %row4_b ]
  %sp4 = phi ptr [ %src_m3, %row4_init ], [ %sp4_n, %row4_b ]
  %ip4 = phi ptr [ %im_buf, %row4_init ], [ %ip4_n, %row4_b ]
  %y4d = icmp sge i32 %y4, %im_h
  br i1 %y4d, label %exit, label %row4_b
row4_b:
  ; bw == 4 always uses @avm_mc_filter_4 (4-tap: t2, t3, t4, t5) -> 1 single <8 x i8> load at +2!
  %sp4_2 = getelementptr inbounds i8, ptr %sp4, i64 2
  %r4 = load <8 x i8>, ptr %sp4_2, align 1
  %q4 = xor <8 x i8> %r4, <i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128>
  %w2_8 = shufflevector <8 x i8> %q4, <8 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 0, i32 0, i32 0, i32 0>
  %w3_8 = shufflevector <8 x i8> %q4, <8 x i8> poison, <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 0, i32 0, i32 0, i32 0>
  %w4_8 = shufflevector <8 x i8> %q4, <8 x i8> poison, <8 x i32> <i32 2, i32 3, i32 4, i32 5, i32 0, i32 0, i32 0, i32 0>
  %w5_8 = shufflevector <8 x i8> %q4, <8 x i8> poison, <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 0, i32 0, i32 0, i32 0>
  %w2 = sext <8 x i8> %w2_8 to <8 x i16>
  %w3 = sext <8 x i8> %w3_8 to <8 x i16>
  %w4 = sext <8 x i8> %w4_8 to <8 x i16>
  %w5 = sext <8 x i8> %w5_8 to <8 x i16>
  %wm2 = mul nsw <8 x i16> %w2, %vt2
  %wm3 = mul nsw <8 x i16> %w3, %vt3
  %wm4 = mul nsw <8 x i16> %w4, %vt4
  %wm5 = mul nsw <8 x i16> %w5, %vt5
  %ws3 = add nsw <8 x i16> %wm2, %wm3
  %ws4 = add nsw <8 x i16> %ws3, %wm4
  %wsum0 = add nsw <8 x i16> %ws4, %wm5
  %wsum = add nsw <8 x i16> %wsum0, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %wsh = ashr <8 x i16> %wsum, <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>
  %wout8 = add nsw <8 x i16> %wsh, <i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096, i16 4096>
  %qout = shufflevector <8 x i16> %wout8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  store <4 x i16> %qout, ptr %ip4, align 2
  %sp4_n = getelementptr inbounds i8, ptr %sp4, i64 %ss64
  %ip4_n = getelementptr inbounds i16, ptr %ip4, i64 %bw64
  %y4_n = add nuw nsw i32 %y4, 1
  br label %row4
exit:
  ret void
}


; Fast 2D vertical pass from i16 intermediate buffer using <8 x i32> + <4 x i32> SIMD
define internal void @avm_mc_2d_v_fast(ptr %im_buf, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %yf) {
entry:
  %vf8 = load <8 x i16>, ptr %yf, align 2
  %t0_16 = extractelement <8 x i16> %vf8, i64 0
  %t1_16 = extractelement <8 x i16> %vf8, i64 1
  %t2_16 = extractelement <8 x i16> %vf8, i64 2
  %t3_16 = extractelement <8 x i16> %vf8, i64 3
  %t4_16 = extractelement <8 x i16> %vf8, i64 4
  %t5_16 = extractelement <8 x i16> %vf8, i64 5
  %t6_16 = extractelement <8 x i16> %vf8, i64 6
  %t7_16 = extractelement <8 x i16> %vf8, i64 7
  %vt0_16 = shufflevector <8 x i16> %vf8, <8 x i16> poison, <8 x i32> <i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0>
  %vt0 = sext <8 x i16> %vt0_16 to <8 x i32>
  %vt1_16 = shufflevector <8 x i16> %vf8, <8 x i16> poison, <8 x i32> <i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1>
  %vt1 = sext <8 x i16> %vt1_16 to <8 x i32>
  %vt2_16 = shufflevector <8 x i16> %vf8, <8 x i16> poison, <8 x i32> <i32 2, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %vt2 = sext <8 x i16> %vt2_16 to <8 x i32>
  %vt3_16 = shufflevector <8 x i16> %vf8, <8 x i16> poison, <8 x i32> <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %vt3 = sext <8 x i16> %vt3_16 to <8 x i32>
  %vt4_16 = shufflevector <8 x i16> %vf8, <8 x i16> poison, <8 x i32> <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %vt4 = sext <8 x i16> %vt4_16 to <8 x i32>
  %vt5_16 = shufflevector <8 x i16> %vf8, <8 x i16> poison, <8 x i32> <i32 5, i32 5, i32 5, i32 5, i32 5, i32 5, i32 5, i32 5>
  %vt5 = sext <8 x i16> %vt5_16 to <8 x i32>
  %vt6_16 = shufflevector <8 x i16> %vf8, <8 x i16> poison, <8 x i32> <i32 6, i32 6, i32 6, i32 6, i32 6, i32 6, i32 6, i32 6>
  %vt6 = sext <8 x i16> %vt6_16 to <8 x i32>
  %vt7_16 = shufflevector <8 x i16> %vf8, <8 x i16> poison, <8 x i32> <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %vt7 = sext <8 x i16> %vt7_16 to <8 x i32>
  %bw64 = zext i32 %bw to i64
  %bw2 = shl i64 %bw64, 1
  %bw3 = add i64 %bw2, %bw64
  %bw4 = shl i64 %bw64, 2
  %bw5 = add i64 %bw4, %bw64
  %bw6 = add i64 %bw4, %bw2
  %bw7 = add i64 %bw4, %bw3
  %ds64 = sext i32 %dst_stride to i64
  %ds2_64 = shl i64 %ds64, 1
  %ds3_64 = add i64 %ds2_64, %ds64
  %ds4_64 = shl i64 %ds64, 2
  %z07 = or i16 %t0_16, %t7_16
  %is6tap = icmp eq i16 %z07, 0
  %is4 = icmp eq i32 %bw, 4
  br i1 %is4, label %row4_init, label %chk_16
chk_16:
  br i1 %is6tap, label %row8_6, label %row8

; Fast 6-tap 4-row unrolled column-major sliding-window 2D vertical SMULL/SMLAL (1 load/row, 8 accumulators!)
row8_6:
  %x86 = phi i32 [ 0, %chk_16 ], [ %x86_n, %col8_6_done ]
  %xd86 = icmp sge i32 %x86, %bw
  br i1 %xd86, label %exit, label %col8_6_init
col8_6_init:
  %x86_64 = zext i32 %x86 to i64
  %ip86_0 = getelementptr inbounds i16, ptr %im_buf, i64 %x86_64
  %dp86_0 = getelementptr inbounds i8, ptr %dst, i64 %x86_64
  %r1_6p = getelementptr inbounds i16, ptr %ip86_0, i64 %bw64
  %r2_6p = getelementptr inbounds i16, ptr %ip86_0, i64 %bw2
  %r3_6p = getelementptr inbounds i16, ptr %ip86_0, i64 %bw3
  %r4_6p = getelementptr inbounds i16, ptr %ip86_0, i64 %bw4
  %r5_6p = getelementptr inbounds i16, ptr %ip86_0, i64 %bw5
  %p1_6 = load <8 x i16>, ptr %r1_6p, align 2
  %p2_6 = load <8 x i16>, ptr %r2_6p, align 2
  %p3_6 = load <8 x i16>, ptr %r3_6p, align 2
  %p4_6 = load <8 x i16>, ptr %r4_6p, align 2
  %p5_6 = load <8 x i16>, ptr %r5_6p, align 2
  %ip86_s = getelementptr inbounds i16, ptr %ip86_0, i64 %bw6
  br label %col8_6_y
col8_6_y:
  %y86 = phi i32 [ 0, %col8_6_init ], [ %y86_n, %col8_6_yb ]
  %ip86 = phi ptr [ %ip86_s, %col8_6_init ], [ %ip86_n, %col8_6_yb ]
  %dp86 = phi ptr [ %dp86_0, %col8_6_init ], [ %dp86_n, %col8_6_yb ]
  %w1_6 = phi <8 x i16> [ %p1_6, %col8_6_init ], [ %w5_6, %col8_6_yb ]
  %w2_6 = phi <8 x i16> [ %p2_6, %col8_6_init ], [ %w6_6, %col8_6_yb ]
  %w3_6 = phi <8 x i16> [ %p3_6, %col8_6_init ], [ %w7_6, %col8_6_yb ]
  %w4_6 = phi <8 x i16> [ %p4_6, %col8_6_init ], [ %w8_6, %col8_6_yb ]
  %w5_6 = phi <8 x i16> [ %p5_6, %col8_6_init ], [ %w9_6, %col8_6_yb ]
  %yd86 = icmp sge i32 %y86, %bh
  br i1 %yd86, label %col8_6_done, label %col8_6_yb
col8_6_yb:
  %ip86_1 = getelementptr inbounds i16, ptr %ip86, i64 %bw64
  %ip86_2 = getelementptr inbounds i16, ptr %ip86, i64 %bw2
  %ip86_3 = getelementptr inbounds i16, ptr %ip86, i64 %bw3
  %w6_6 = load <8 x i16>, ptr %ip86, align 2
  %w7_6 = load <8 x i16>, ptr %ip86_1, align 2
  %w8_6 = load <8 x i16>, ptr %ip86_2, align 2
  %w9_6 = load <8 x i16>, ptr %ip86_3, align 2
  %e1 = sext <8 x i16> %w1_6 to <8 x i32>
  %e2 = sext <8 x i16> %w2_6 to <8 x i32>
  %e3 = sext <8 x i16> %w3_6 to <8 x i32>
  %e4 = sext <8 x i16> %w4_6 to <8 x i32>
  %e5 = sext <8 x i16> %w5_6 to <8 x i32>
  %e6 = sext <8 x i16> %w6_6 to <8 x i32>
  %e7 = sext <8 x i16> %w7_6 to <8 x i32>
  %e8 = sext <8 x i16> %w8_6 to <8 x i32>
  %e9 = sext <8 x i16> %w9_6 to <8 x i32>
  ; Row y: e1..e6
  %em1 = mul nsw <8 x i32> %e1, %vt1
  %em2 = mul nsw <8 x i32> %e2, %vt2
  %em3 = mul nsw <8 x i32> %e3, %vt3
  %em4 = mul nsw <8 x i32> %e4, %vt4
  %em5 = mul nsw <8 x i32> %e5, %vt5
  %em6 = mul nsw <8 x i32> %e6, %vt6
  %ea12 = add nsw <8 x i32> %em1, %em2
  %ea34 = add nsw <8 x i32> %em3, %em4
  %ea56 = add nsw <8 x i32> %em5, %em6
  %ea14 = add nsw <8 x i32> %ea12, %ea34
  %esum0 = add nsw <8 x i32> %ea14, %ea56
  %esum = add nsw <8 x i32> %esum0, <i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120>
  %eres = ashr <8 x i32> %esum, <i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11>
  %eres16 = trunc <8 x i32> %eres to <8 x i16>
  %ec0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %eres16, <8 x i16> zeroinitializer)
  %ec1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %ec0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %eout = trunc <8 x i16> %ec1 to <8 x i8>
  ; Row y+1: e2..e7
  %fm1 = mul nsw <8 x i32> %e2, %vt1
  %fm2 = mul nsw <8 x i32> %e3, %vt2
  %fm3 = mul nsw <8 x i32> %e4, %vt3
  %fm4 = mul nsw <8 x i32> %e5, %vt4
  %fm5 = mul nsw <8 x i32> %e6, %vt5
  %fm6 = mul nsw <8 x i32> %e7, %vt6
  %fa12 = add nsw <8 x i32> %fm1, %fm2
  %fa34 = add nsw <8 x i32> %fm3, %fm4
  %fa56 = add nsw <8 x i32> %fm5, %fm6
  %fa14 = add nsw <8 x i32> %fa12, %fa34
  %fsum0 = add nsw <8 x i32> %fa14, %fa56
  %fsum = add nsw <8 x i32> %fsum0, <i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120>
  %fres = ashr <8 x i32> %fsum, <i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11>
  %fres16 = trunc <8 x i32> %fres to <8 x i16>
  %fc0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %fres16, <8 x i16> zeroinitializer)
  %fc1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %fc0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %fout = trunc <8 x i16> %fc1 to <8 x i8>
  ; Row y+2: e3..e8
  %gm1 = mul nsw <8 x i32> %e3, %vt1
  %gm2 = mul nsw <8 x i32> %e4, %vt2
  %gm3 = mul nsw <8 x i32> %e5, %vt3
  %gm4 = mul nsw <8 x i32> %e6, %vt4
  %gm5 = mul nsw <8 x i32> %e7, %vt5
  %gm6 = mul nsw <8 x i32> %e8, %vt6
  %ga12 = add nsw <8 x i32> %gm1, %gm2
  %ga34 = add nsw <8 x i32> %gm3, %gm4
  %ga56 = add nsw <8 x i32> %gm5, %gm6
  %ga14 = add nsw <8 x i32> %ga12, %ga34
  %gsum0 = add nsw <8 x i32> %ga14, %ga56
  %gsum = add nsw <8 x i32> %gsum0, <i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120>
  %gres = ashr <8 x i32> %gsum, <i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11>
  %gres16 = trunc <8 x i32> %gres to <8 x i16>
  %gc0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %gres16, <8 x i16> zeroinitializer)
  %gc1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %gc0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %gout = trunc <8 x i16> %gc1 to <8 x i8>
  ; Row y+3: e4..e9
  %hm1 = mul nsw <8 x i32> %e4, %vt1
  %hm2 = mul nsw <8 x i32> %e5, %vt2
  %hm3 = mul nsw <8 x i32> %e6, %vt3
  %hm4 = mul nsw <8 x i32> %e7, %vt4
  %hm5 = mul nsw <8 x i32> %e8, %vt5
  %hm6 = mul nsw <8 x i32> %e9, %vt6
  %ha12 = add nsw <8 x i32> %hm1, %hm2
  %ha34 = add nsw <8 x i32> %hm3, %hm4
  %ha56 = add nsw <8 x i32> %hm5, %hm6
  %ha14 = add nsw <8 x i32> %ha12, %ha34
  %hsum0 = add nsw <8 x i32> %ha14, %ha56
  %hsum = add nsw <8 x i32> %hsum0, <i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120>
  %hres = ashr <8 x i32> %hsum, <i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11>
  %hres16 = trunc <8 x i32> %hres to <8 x i16>
  %hc0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %hres16, <8 x i16> zeroinitializer)
  %hc1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %hc0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %hout = trunc <8 x i16> %hc1 to <8 x i8>
  %dp86_1 = getelementptr inbounds i8, ptr %dp86, i64 %ds64
  %dp86_2 = getelementptr inbounds i8, ptr %dp86, i64 %ds2_64
  %dp86_3 = getelementptr inbounds i8, ptr %dp86, i64 %ds3_64
  store <8 x i8> %eout, ptr %dp86, align 1
  store <8 x i8> %fout, ptr %dp86_1, align 1
  store <8 x i8> %gout, ptr %dp86_2, align 1
  store <8 x i8> %hout, ptr %dp86_3, align 1
  %ip86_n = getelementptr inbounds i16, ptr %ip86, i64 %bw4
  %dp86_n = getelementptr inbounds i8, ptr %dp86, i64 %ds4_64
  %y86_n = add nuw nsw i32 %y86, 4
  br label %col8_6_y
col8_6_done:
  %x86_n = add nuw nsw i32 %x86, 8
  br label %row8_6

; Fast 8-tap 4-row unrolled column-major sliding-window 2D vertical SMULL/SMLAL (1 load/row, 8 accumulators!)
row8:
  %x = phi i32 [ 0, %chk_16 ], [ %x_n, %col8_done ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %exit, label %col8_init
col8_init:
  %x64 = zext i32 %x to i64
  %ip_0 = getelementptr inbounds i16, ptr %im_buf, i64 %x64
  %dp_0 = getelementptr inbounds i8, ptr %dst, i64 %x64
  %r1p = getelementptr inbounds i16, ptr %ip_0, i64 %bw64
  %r2p = getelementptr inbounds i16, ptr %ip_0, i64 %bw2
  %r3p = getelementptr inbounds i16, ptr %ip_0, i64 %bw3
  %r4p = getelementptr inbounds i16, ptr %ip_0, i64 %bw4
  %r5p = getelementptr inbounds i16, ptr %ip_0, i64 %bw5
  %r6p = getelementptr inbounds i16, ptr %ip_0, i64 %bw6
  %q0 = load <8 x i16>, ptr %ip_0, align 2
  %q1 = load <8 x i16>, ptr %r1p, align 2
  %q2 = load <8 x i16>, ptr %r2p, align 2
  %q3 = load <8 x i16>, ptr %r3p, align 2
  %q4 = load <8 x i16>, ptr %r4p, align 2
  %q5 = load <8 x i16>, ptr %r5p, align 2
  %q6 = load <8 x i16>, ptr %r6p, align 2
  %ip_s = getelementptr inbounds i16, ptr %ip_0, i64 %bw7
  br label %col8_y
col8_y:
  %y = phi i32 [ 0, %col8_init ], [ %y_n, %col8_yb ]
  %ip = phi ptr [ %ip_s, %col8_init ], [ %ip_n, %col8_yb ]
  %dp = phi ptr [ %dp_0, %col8_init ], [ %dp_n, %col8_yb ]
  %v0_16 = phi <8 x i16> [ %q0, %col8_init ], [ %v4_16, %col8_yb ]
  %v1_16 = phi <8 x i16> [ %q1, %col8_init ], [ %v5_16, %col8_yb ]
  %v2_16 = phi <8 x i16> [ %q2, %col8_init ], [ %v6_16, %col8_yb ]
  %v3_16 = phi <8 x i16> [ %q3, %col8_init ], [ %v7_16, %col8_yb ]
  %v4_16 = phi <8 x i16> [ %q4, %col8_init ], [ %v8_16, %col8_yb ]
  %v5_16 = phi <8 x i16> [ %q5, %col8_init ], [ %v9_16, %col8_yb ]
  %v6_16 = phi <8 x i16> [ %q6, %col8_init ], [ %v10_16, %col8_yb ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %col8_done, label %col8_yb
col8_yb:
  %ip_1 = getelementptr inbounds i16, ptr %ip, i64 %bw64
  %ip_2 = getelementptr inbounds i16, ptr %ip, i64 %bw2
  %ip_3 = getelementptr inbounds i16, ptr %ip, i64 %bw3
  %v7_16 = load <8 x i16>, ptr %ip, align 2
  %v8_16 = load <8 x i16>, ptr %ip_1, align 2
  %v9_16 = load <8 x i16>, ptr %ip_2, align 2
  %v10_16 = load <8 x i16>, ptr %ip_3, align 2
  %v0 = sext <8 x i16> %v0_16 to <8 x i32>
  %v1 = sext <8 x i16> %v1_16 to <8 x i32>
  %v2 = sext <8 x i16> %v2_16 to <8 x i32>
  %v3 = sext <8 x i16> %v3_16 to <8 x i32>
  %v4 = sext <8 x i16> %v4_16 to <8 x i32>
  %v5 = sext <8 x i16> %v5_16 to <8 x i32>
  %v6 = sext <8 x i16> %v6_16 to <8 x i32>
  %v7 = sext <8 x i16> %v7_16 to <8 x i32>
  %v8 = sext <8 x i16> %v8_16 to <8 x i32>
  %v9 = sext <8 x i16> %v9_16 to <8 x i32>
  %v10 = sext <8 x i16> %v10_16 to <8 x i32>
  ; Row y: v0..v7
  %m0 = mul nsw <8 x i32> %v0, %vt0
  %m1 = mul nsw <8 x i32> %v1, %vt1
  %m2 = mul nsw <8 x i32> %v2, %vt2
  %m3 = mul nsw <8 x i32> %v3, %vt3
  %m4 = mul nsw <8 x i32> %v4, %vt4
  %m5 = mul nsw <8 x i32> %v5, %vt5
  %m6 = mul nsw <8 x i32> %v6, %vt6
  %m7 = mul nsw <8 x i32> %v7, %vt7
  %a01 = add nsw <8 x i32> %m0, %m1
  %a23 = add nsw <8 x i32> %m2, %m3
  %a45 = add nsw <8 x i32> %m4, %m5
  %a67 = add nsw <8 x i32> %m6, %m7
  %a03 = add nsw <8 x i32> %a01, %a23
  %a47 = add nsw <8 x i32> %a45, %a67
  %sum0 = add nsw <8 x i32> %a03, %a47
  %sum = add nsw <8 x i32> %sum0, <i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120>
  %res = ashr <8 x i32> %sum, <i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11>
  %res16 = trunc <8 x i32> %res to <8 x i16>
  %c0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %res16, <8 x i16> zeroinitializer)
  %c1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %out = trunc <8 x i16> %c1 to <8 x i8>
  ; Row y+1: v1..v8
  %n0 = mul nsw <8 x i32> %v1, %vt0
  %n1 = mul nsw <8 x i32> %v2, %vt1
  %n2 = mul nsw <8 x i32> %v3, %vt2
  %n3 = mul nsw <8 x i32> %v4, %vt3
  %n4 = mul nsw <8 x i32> %v5, %vt4
  %n5 = mul nsw <8 x i32> %v6, %vt5
  %n6 = mul nsw <8 x i32> %v7, %vt6
  %n7 = mul nsw <8 x i32> %v8, %vt7
  %b01 = add nsw <8 x i32> %n0, %n1
  %b23 = add nsw <8 x i32> %n2, %n3
  %b45 = add nsw <8 x i32> %n4, %n5
  %b67 = add nsw <8 x i32> %n6, %n7
  %b03 = add nsw <8 x i32> %b01, %b23
  %b47 = add nsw <8 x i32> %b45, %b67
  %sumb0 = add nsw <8 x i32> %b03, %b47
  %sumb = add nsw <8 x i32> %sumb0, <i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120>
  %resb = ashr <8 x i32> %sumb, <i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11>
  %resb16 = trunc <8 x i32> %resb to <8 x i16>
  %c0b = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %resb16, <8 x i16> zeroinitializer)
  %c1b = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0b, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %outb = trunc <8 x i16> %c1b to <8 x i8>
  ; Row y+2: v2..v9
  %k0 = mul nsw <8 x i32> %v2, %vt0
  %k1 = mul nsw <8 x i32> %v3, %vt1
  %k2 = mul nsw <8 x i32> %v4, %vt2
  %k3 = mul nsw <8 x i32> %v5, %vt3
  %k4 = mul nsw <8 x i32> %v6, %vt4
  %k5 = mul nsw <8 x i32> %v7, %vt5
  %k6 = mul nsw <8 x i32> %v8, %vt6
  %k7 = mul nsw <8 x i32> %v9, %vt7
  %k01 = add nsw <8 x i32> %k0, %k1
  %k23 = add nsw <8 x i32> %k2, %k3
  %k45 = add nsw <8 x i32> %k4, %k5
  %k67 = add nsw <8 x i32> %k6, %k7
  %k03 = add nsw <8 x i32> %k01, %k23
  %k47 = add nsw <8 x i32> %k45, %k67
  %sumc0 = add nsw <8 x i32> %k03, %k47
  %sumc = add nsw <8 x i32> %sumc0, <i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120>
  %resc = ashr <8 x i32> %sumc, <i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11>
  %resc16 = trunc <8 x i32> %resc to <8 x i16>
  %c0c = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %resc16, <8 x i16> zeroinitializer)
  %c1c = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0c, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %outc = trunc <8 x i16> %c1c to <8 x i8>
  ; Row y+3: v3..v10
  %l0 = mul nsw <8 x i32> %v3, %vt0
  %l1 = mul nsw <8 x i32> %v4, %vt1
  %l2 = mul nsw <8 x i32> %v5, %vt2
  %l3 = mul nsw <8 x i32> %v6, %vt3
  %l4 = mul nsw <8 x i32> %v7, %vt4
  %l5 = mul nsw <8 x i32> %v8, %vt5
  %l6 = mul nsw <8 x i32> %v9, %vt6
  %l7 = mul nsw <8 x i32> %v10, %vt7
  %l01 = add nsw <8 x i32> %l0, %l1
  %l23 = add nsw <8 x i32> %l2, %l3
  %l45 = add nsw <8 x i32> %l4, %l5
  %l67 = add nsw <8 x i32> %l6, %l7
  %l03 = add nsw <8 x i32> %l01, %l23
  %l47 = add nsw <8 x i32> %l45, %l67
  %sumd0 = add nsw <8 x i32> %l03, %l47
  %sumd = add nsw <8 x i32> %sumd0, <i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120, i32 -261120>
  %resd = ashr <8 x i32> %sumd, <i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11, i32 11>
  %resd16 = trunc <8 x i32> %resd to <8 x i16>
  %c0d = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %resd16, <8 x i16> zeroinitializer)
  %c1d = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0d, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %outd = trunc <8 x i16> %c1d to <8 x i8>
  %dp_1 = getelementptr inbounds i8, ptr %dp, i64 %ds64
  %dp_2 = getelementptr inbounds i8, ptr %dp, i64 %ds2_64
  %dp_3 = getelementptr inbounds i8, ptr %dp, i64 %ds3_64
  store <8 x i8> %out, ptr %dp, align 1
  store <8 x i8> %outb, ptr %dp_1, align 1
  store <8 x i8> %outc, ptr %dp_2, align 1
  store <8 x i8> %outd, ptr %dp_3, align 1
  %ip_n = getelementptr inbounds i16, ptr %ip, i64 %bw4
  %dp_n = getelementptr inbounds i8, ptr %dp, i64 %ds4_64
  %y_n = add nuw nsw i32 %y, 4
  br label %col8_y
col8_done:
  %x_n = add nuw nsw i32 %x, 8
  br label %row8

row4_init:
  %qt0 = shufflevector <8 x i32> %vt0, <8 x i32> poison, <4 x i32> zeroinitializer
  %qt1 = shufflevector <8 x i32> %vt1, <8 x i32> poison, <4 x i32> zeroinitializer
  %qt2 = shufflevector <8 x i32> %vt2, <8 x i32> poison, <4 x i32> zeroinitializer
  %qt3 = shufflevector <8 x i32> %vt3, <8 x i32> poison, <4 x i32> zeroinitializer
  %qt4 = shufflevector <8 x i32> %vt4, <8 x i32> poison, <4 x i32> zeroinitializer
  %qt5 = shufflevector <8 x i32> %vt5, <8 x i32> poison, <4 x i32> zeroinitializer
  %qt6 = shufflevector <8 x i32> %vt6, <8 x i32> poison, <4 x i32> zeroinitializer
  %qt7 = shufflevector <8 x i32> %vt7, <8 x i32> poison, <4 x i32> zeroinitializer
  br label %row4
row4:
  %y4 = phi i32 [ 0, %row4_init ], [ %y4_n, %row4_b ]
  %ip4 = phi ptr [ %im_buf, %row4_init ], [ %ip4_n, %row4_b ]
  %dp4 = phi ptr [ %dst, %row4_init ], [ %dp4_n, %row4_b ]
  %y4d = icmp sge i32 %y4, %bh
  br i1 %y4d, label %exit, label %row4_b
row4_b:
  %q1p = getelementptr inbounds i16, ptr %ip4, i64 %bw64
  %q2p = getelementptr inbounds i16, ptr %ip4, i64 %bw2
  %q3p = getelementptr inbounds i16, ptr %ip4, i64 %bw3
  %q4p = getelementptr inbounds i16, ptr %ip4, i64 %bw4
  %q5p = getelementptr inbounds i16, ptr %ip4, i64 %bw5
  %q6p = getelementptr inbounds i16, ptr %ip4, i64 %bw6
  %q7p = getelementptr inbounds i16, ptr %ip4, i64 %bw7
  %qv0_16 = load <4 x i16>, ptr %ip4, align 2
  %qv1_16 = load <4 x i16>, ptr %q1p, align 2
  %qv2_16 = load <4 x i16>, ptr %q2p, align 2
  %qv3_16 = load <4 x i16>, ptr %q3p, align 2
  %qv4_16 = load <4 x i16>, ptr %q4p, align 2
  %qv5_16 = load <4 x i16>, ptr %q5p, align 2
  %qv6_16 = load <4 x i16>, ptr %q6p, align 2
  %qv7_16 = load <4 x i16>, ptr %q7p, align 2
  %qv0 = sext <4 x i16> %qv0_16 to <4 x i32>
  %qv1 = sext <4 x i16> %qv1_16 to <4 x i32>
  %qv2 = sext <4 x i16> %qv2_16 to <4 x i32>
  %qv3 = sext <4 x i16> %qv3_16 to <4 x i32>
  %qv4 = sext <4 x i16> %qv4_16 to <4 x i32>
  %qv5 = sext <4 x i16> %qv5_16 to <4 x i32>
  %qv6 = sext <4 x i16> %qv6_16 to <4 x i32>
  %qv7 = sext <4 x i16> %qv7_16 to <4 x i32>
  %qm0 = mul nsw <4 x i32> %qv0, %qt0
  %qm1 = mul nsw <4 x i32> %qv1, %qt1
  %qm2 = mul nsw <4 x i32> %qv2, %qt2
  %qm3 = mul nsw <4 x i32> %qv3, %qt3
  %qm4 = mul nsw <4 x i32> %qv4, %qt4
  %qm5 = mul nsw <4 x i32> %qv5, %qt5
  %qm6 = mul nsw <4 x i32> %qv6, %qt6
  %qm7 = mul nsw <4 x i32> %qv7, %qt7
  %qa01 = add nsw <4 x i32> %qm0, %qm1
  %qa23 = add nsw <4 x i32> %qm2, %qm3
  %qa45 = add nsw <4 x i32> %qm4, %qm5
  %qa67 = add nsw <4 x i32> %qm6, %qm7
  %qa03 = add nsw <4 x i32> %qa01, %qa23
  %qa47 = add nsw <4 x i32> %qa45, %qa67
  %qsum0 = add nsw <4 x i32> %qa03, %qa47
  %qsum = add nsw <4 x i32> %qsum0, <i32 525312, i32 525312, i32 525312, i32 525312>
  %qsh = ashr <4 x i32> %qsum, <i32 11, i32 11, i32 11, i32 11>
  %qres = sub nsw <4 x i32> %qsh, <i32 384, i32 384, i32 384, i32 384>
  %qc0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %qres, <4 x i32> zeroinitializer)
  %qc1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %qc0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %qout = trunc <4 x i32> %qc1 to <4 x i8>
  store <4 x i8> %qout, ptr %dp4, align 1
  %ip4_n = getelementptr inbounds i16, ptr %ip4, i64 %bw64
  %dp4_n = getelementptr inbounds i8, ptr %dp4, i64 %ds64
  %y4_n = add nuw nsw i32 %y4, 1
  br label %row4
exit:
  ret void
}


; Exact AVM v15.0.0 8-bit single-reference 8/4-tap separable MC predictor
; Matches av2_highbd_convolve_{copy,x,y,2d}_sr_c (FILTER_BITS=7, ROUND0_BITS=3, round_1=11)
define void @avm_v15_mc_8bit(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h,
                             ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh,
                             i32 %bx, i32 %by, i32 %mv_row_16, i32 %mv_col_16,
                             i32 %interp_filter) {
entry:
  %im_buf = alloca [4608 x i16], align 16
  %pad_buf = alloca [5184 x i8], align 16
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
  %cp_x0 = icmp sge i32 %ix, 0
  %cp_y0 = icmp sge i32 %iy, 0
  %cp_xe = add i32 %ix, %bw
  %cp_ye = add i32 %iy, %bh
  %cp_x1 = icmp sle i32 %cp_xe, %ref_w
  %cp_y1 = icmp sle i32 %cp_ye, %ref_h
  %cp_ok0 = and i1 %cp_x0, %cp_y0
  %cp_ok1 = and i1 %cp_x1, %cp_y1
  %cp_fast_ok = and i1 %cp_ok0, %cp_ok1
  br i1 %cp_fast_ok, label %do_copy_fast, label %do_copy_pad_chk
do_copy_pad_chk:
  %cp_b64 = icmp sle i32 %bw, 64
  %cp_h64 = icmp sle i32 %bh, 64
  %cp_pad_ok = and i1 %cp_b64, %cp_h64
  br i1 %cp_pad_ok, label %do_copy_pad, label %cp_y
do_copy_pad:
  call void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, ptr %pad_buf, i32 72, i32 %ix, i32 %iy, i32 %bw, i32 %bh)
  call void @avm_mc_copy_fast(ptr %pad_buf, i32 72, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh)
  ret void
do_copy_fast:
  %cp_off0 = mul i32 %iy, %ref_stride
  %cp_off = add i32 %cp_off0, %ix
  %cp_off64 = sext i32 %cp_off to i64
  %cp_src = getelementptr inbounds i8, ptr %ref, i64 %cp_off64
  call void @avm_mc_copy_fast(ptr %cp_src, i32 %ref_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh)
  ret void
cp_y:
  %cy = phi i32 [ 0, %do_copy_pad_chk ], [ %cy_n, %cp_yn ]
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
  %hx_m4 = and i32 %bw, 3
  %hx_okm = icmp eq i32 %hx_m4, 0
  %hx_x0 = icmp sge i32 %ix, 3
  %hx_y0 = icmp sge i32 %iy, 0
  %hx_xe = add i32 %ix, %bw
  %hx_xe4 = add i32 %hx_xe, 5
  %hx_ye = add i32 %iy, %bh
  %hx_x1 = icmp sle i32 %hx_xe4, %ref_w
  %hx_y1 = icmp sle i32 %hx_ye, %ref_h
  %hx_ok0 = and i1 %hx_okm, %hx_x0
  %hx_ok1 = and i1 %hx_y0, %hx_x1
  %hx_ok2 = and i1 %hx_ok0, %hx_ok1
  %hx_fast_ok = and i1 %hx_ok2, %hx_y1
  br i1 %hx_fast_ok, label %do_x_fast, label %do_x_pad_chk
do_x_pad_chk:
  %hx_b64 = icmp sle i32 %bw, 64
  %hx_h64 = icmp sle i32 %bh, 64
  %hx_p0 = and i1 %hx_okm, %hx_b64
  %hx_pad_ok = and i1 %hx_p0, %hx_h64
  br i1 %hx_pad_ok, label %do_x_pad, label %hx_y
do_x_pad:
  %hx_px0 = sub i32 %ix, 3
  %hx_pw = add i32 %bw, 7
  call void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, ptr %pad_buf, i32 72, i32 %hx_px0, i32 %iy, i32 %hx_pw, i32 %bh)
  call void @avm_mc_h_usdot(ptr %pad_buf, i32 72, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %xf)
  ret void
do_x_fast:
  %hx_off0 = mul i32 %iy, %ref_stride
  %hx_ix3 = sub i32 %ix, 3
  %hx_off = add i32 %hx_off0, %hx_ix3
  %hx_off64 = sext i32 %hx_off to i64
  %hx_src = getelementptr inbounds i8, ptr %ref, i64 %hx_off64
  call void @avm_mc_h_usdot(ptr %hx_src, i32 %ref_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %xf)
  ret void
hx_y:
  %hy = phi i32 [ 0, %do_x_pad_chk ], [ %hy_n, %hx_yn ]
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
  %vy_m4 = and i32 %bw, 3
  %vy_okm = icmp eq i32 %vy_m4, 0
  %vy_x0 = icmp sge i32 %ix, 0
  %vy_y0 = icmp sge i32 %iy, 3
  %vy_xe = add i32 %ix, %bw
  %vy_ye = add i32 %iy, %bh
  %vy_ye4 = add i32 %vy_ye, 4
  %vy_x1 = icmp sle i32 %vy_xe, %ref_w
  %vy_y1 = icmp sle i32 %vy_ye4, %ref_h
  %vy_ok0 = and i1 %vy_okm, %vy_x0
  %vy_ok1 = and i1 %vy_y0, %vy_x1
  %vy_ok2 = and i1 %vy_ok0, %vy_ok1
  %vy_fast_ok = and i1 %vy_ok2, %vy_y1
  br i1 %vy_fast_ok, label %do_y_fast, label %do_y_pad_chk
do_y_pad_chk:
  %vy_b64 = icmp sle i32 %bw, 64
  %vy_h64 = icmp sle i32 %bh, 64
  %vy_p0 = and i1 %vy_okm, %vy_b64
  %vy_pad_ok = and i1 %vy_p0, %vy_h64
  br i1 %vy_pad_ok, label %do_y_pad, label %vy_y
do_y_pad:
  %vy_py0 = sub i32 %iy, 3
  %vy_ph = add i32 %bh, 7
  call void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, ptr %pad_buf, i32 72, i32 %ix, i32 %vy_py0, i32 %bw, i32 %vy_ph)
  call void @avm_mc_v_fast(ptr %pad_buf, i32 72, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %yf)
  ret void
do_y_fast:
  %vy_iy3 = sub i32 %iy, 3
  %vy_off0 = mul i32 %vy_iy3, %ref_stride
  %vy_off = add i32 %vy_off0, %ix
  %vy_off64 = sext i32 %vy_off to i64
  %vy_src = getelementptr inbounds i8, ptr %ref, i64 %vy_off64
  call void @avm_mc_v_fast(ptr %vy_src, i32 %ref_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %yf)
  ret void
vy_y:
  %vyy = phi i32 [ 0, %do_y_pad_chk ], [ %vyy_n, %vy_yn ]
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
  %d2_m4 = and i32 %bw, 3
  %d2_okm = icmp eq i32 %d2_m4, 0
  %d2_x0 = icmp sge i32 %ix, 3
  %d2_y0 = icmp sge i32 %iy, 3
  %d2_xe = add i32 %ix, %bw
  %d2_xe4 = add i32 %d2_xe, 5
  %d2_ye = add i32 %iy, %bh
  %d2_ye4 = add i32 %d2_ye, 4
  %d2_x1 = icmp sle i32 %d2_xe4, %ref_w
  %d2_y1 = icmp sle i32 %d2_ye4, %ref_h
  %d2_ok0 = and i1 %d2_okm, %d2_x0
  %d2_ok1 = and i1 %d2_y0, %d2_x1
  %d2_ok2 = and i1 %d2_ok0, %d2_ok1
  %d2_fast_ok = and i1 %d2_ok2, %d2_y1
  br i1 %d2_fast_ok, label %do_2d_fast, label %do_2d_pad_chk
do_2d_pad_chk:
  %d2_b64 = icmp sle i32 %bw, 64
  %d2_h64 = icmp sle i32 %bh, 64
  %d2_p0 = and i1 %d2_okm, %d2_b64
  %d2_pad_ok = and i1 %d2_p0, %d2_h64
  br i1 %d2_pad_ok, label %do_2d_pad, label %d2h_y
do_2d_pad:
  %d2_px0 = sub i32 %ix, 3
  %d2_py0 = sub i32 %iy, 3
  %d2_pw = add i32 %bw, 7
  call void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, ptr %pad_buf, i32 72, i32 %d2_px0, i32 %d2_py0, i32 %d2_pw, i32 %im_h)
  call void @avm_mc_2d_h_usdot(ptr %pad_buf, i32 72, ptr %im_buf, i32 %bw, i32 %im_h, ptr %xf)
  call void @avm_mc_2d_v_fast(ptr %im_buf, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %yf)
  ret void
do_2d_fast:
  %yf_0 = load i16, ptr %yf, align 2
  %yf_p7 = getelementptr inbounds i16, ptr %yf, i64 7
  %yf_7 = load i16, ptr %yf_p7, align 2
  %yf_z07 = or i16 %yf_0, %yf_7
  %yf_is6 = icmp eq i16 %yf_z07, 0
  %d2_bw4 = icmp eq i32 %bw, 4
  %d2_not4 = xor i1 %d2_bw4, true
  %d2_skip2 = and i1 %yf_is6, %d2_not4
  %d2_iy_off = select i1 %d2_skip2, i32 2, i32 3
  %d2_imh_act = select i1 %d2_skip2, i32 5, i32 7
  %d2_imh = add i32 %bh, %d2_imh_act
  %d2_iy3 = sub i32 %iy, %d2_iy_off
  %d2_ix3 = sub i32 %ix, 3
  %d2_off0 = mul i32 %d2_iy3, %ref_stride
  %d2_off = add i32 %d2_off0, %d2_ix3
  %d2_off64 = sext i32 %d2_off to i64
  %d2_src = getelementptr inbounds i8, ptr %ref, i64 %d2_off64
  %d2_bw64 = zext i32 %bw to i64
  %d2_im_off = select i1 %d2_skip2, i64 %d2_bw64, i64 0
  %d2_im_dst = getelementptr inbounds i16, ptr %im_buf, i64 %d2_im_off
  call void @avm_mc_2d_h_usdot(ptr %d2_src, i32 %ref_stride, ptr %d2_im_dst, i32 %bw, i32 %d2_imh, ptr %xf)
  call void @avm_mc_2d_v_fast(ptr %im_buf, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %yf)
  ret void
d2h_y:
  %dhy = phi i32 [ 0, %do_2d_pad_chk ], [ %dhy_n, %d2h_yn ]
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


@avm_dc_ibp_weights = private constant [32 x i8] [
  i8 0,
  i8 96,
  i8 86, i8 107,
  i8 77, i8 90, i8 102, i8 115,
  i8 71, i8 78, i8 86, i8 92, i8 100, i8 107, i8 114, i8 121,
  i8 68, i8 72, i8 76, i8 79, i8 83, i8 87, i8 90, i8 94,
  i8 98, i8 102, i8 106, i8 109, i8 113, i8 117, i8 121, i8 124
], align 1

@avm_v2_sm_weights = private constant [48 x i8] [
  i8 32, i8 8,  i8 2,  i8 0,  i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 32, i8 16, i8 8,  i8 4,  i8 2, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 32, i8 32, i8 16, i8 16, i8 8, i8 8, i8 4, i8 4, i8 2, i8 2, i8 1, i8 1, i8 0, i8 0, i8 0, i8 0
], align 1

define internal void @avm_v15_dc_ibp_8bit(ptr %dst, i32 %stride, ptr %above, ptr %left,
                                          i32 %bw, i32 %bh, i32 %dc, i32 %ht, i32 %hl) {
entry:
  %le4_w = icmp sle i32 %bw, 4
  %le4_h = icmp sle i32 %bh, 4
  %both4 = and i1 %le4_w, %le4_h
  %ht_b  = icmp ne i32 %ht, 0
  %hl_b  = icmp ne i32 %hl, 0
  %any_e = or i1 %ht_b, %hl_b
  %no_e  = xor i1 %any_e, true
  %skip  = or i1 %both4, %no_e
  br i1 %skip, label %done, label %run

run:
  %w_ibp = lshr i32 %bw, 2
  %h_ibp = lshr i32 %bh, 2
  %st64  = sext i32 %stride to i64
  br i1 %ht_b, label %top_init, label %chk_left

top_init:
  %w_lt_h  = icmp slt i32 %bw, %bh
  %do_xs   = and i1 %hl_b, %w_lt_h
  %x_start = select i1 %do_xs, i32 %w_ibp, i32 0
  br label %top_y

top_y:
  %ty = phi i32 [ 0, %top_init ], [ %ty_n, %top_ye ]
  %ty_d = icmp sge i32 %ty, %h_ibp
  br i1 %ty_d, label %chk_left, label %top_yi

top_yi:
  %wy_i   = add i32 %h_ibp, %ty
  %wy_64  = zext i32 %wy_i to i64
  %p_wy   = getelementptr inbounds [32 x i8], ptr @avm_dc_ibp_weights, i64 0, i64 %wy_64
  %wy8    = load i8, ptr %p_wy, align 1
  %wy     = zext i8 %wy8 to i32
  %wy_c   = sub i32 128, %wy
  %dc_wy  = mul i32 %dc, %wy
  %ty64   = zext i32 %ty to i64
  %td_off = mul i64 %ty64, %st64
  br label %top_x

top_x:
  %tx = phi i32 [ %x_start, %top_yi ], [ %tx_n, %top_xb ]
  %tx_d = icmp sge i32 %tx, %bw
  br i1 %tx_d, label %top_ye, label %top_xb

top_xb:
  %tx64  = sext i32 %tx to i64
  %pa    = getelementptr inbounds i8, ptr %above, i64 %tx64
  %av8   = load i8, ptr %pa, align 1
  %av    = zext i8 %av8 to i32
  %tv0   = mul i32 %av, %wy_c
  %tv1   = add i32 %tv0, %dc_wy
  %tv2   = add i32 %tv1, 64
  %tv3   = ashr i32 %tv2, 7
  %tv8   = trunc i32 %tv3 to i8
  %tdo   = add i64 %td_off, %tx64
  %tpd   = getelementptr inbounds i8, ptr %dst, i64 %tdo
  store i8 %tv8, ptr %tpd, align 1
  %tx_n  = add nuw nsw i32 %tx, 1
  br label %top_x

top_ye:
  %ty_n = add nuw nsw i32 %ty, 1
  br label %top_y

chk_left:
  br i1 %hl_b, label %left_init, label %done

left_init:
  %w_ge_h  = icmp sge i32 %bw, %bh
  %do_ys   = and i1 %ht_b, %w_ge_h
  %y_start = select i1 %do_ys, i32 %h_ibp, i32 0
  br label %left_y

left_y:
  %ly = phi i32 [ %y_start, %left_init ], [ %ly_n, %left_ye ]
  %ly_d = icmp sge i32 %ly, %bh
  br i1 %ly_d, label %done, label %left_yi

left_yi:
  %ly64   = sext i32 %ly to i64
  %pl     = getelementptr inbounds i8, ptr %left, i64 %ly64
  %lv8    = load i8, ptr %pl, align 1
  %lv     = zext i8 %lv8 to i32
  %ld_off = mul i64 %ly64, %st64
  br label %left_x

left_x:
  %lx = phi i32 [ 0, %left_yi ], [ %lx_n, %left_xb ]
  %lx_d = icmp sge i32 %lx, %w_ibp
  br i1 %lx_d, label %left_ye, label %left_xb

left_xb:
  %wx_i  = add i32 %w_ibp, %lx
  %wx_64 = zext i32 %wx_i to i64
  %p_wx  = getelementptr inbounds [32 x i8], ptr @avm_dc_ibp_weights, i64 0, i64 %wx_64
  %wx8   = load i8, ptr %p_wx, align 1
  %wx    = zext i8 %wx8 to i32
  %wx_c  = sub i32 128, %wx
  %lv0   = mul i32 %lv, %wx_c
  %dc_wx = mul i32 %dc, %wx
  %lv1   = add i32 %lv0, %dc_wx
  %lv2   = add i32 %lv1, 64
  %lv3   = ashr i32 %lv2, 7
  %lv8_o = trunc i32 %lv3 to i8
  %lx64  = zext i32 %lx to i64
  %ldo   = add i64 %ld_off, %lx64
  %lpd   = getelementptr inbounds i8, ptr %dst, i64 %ldo
  store i8 %lv8_o, ptr %lpd, align 1
  %lx_n  = add nuw nsw i32 %lx, 1
  br label %left_x

left_ye:
  %ly_n = add nuw nsw i32 %ly, 1
  br label %left_y

done:
  ret void
}

@avm_ibp_weights = private constant [1792 x i8] [
  i8 117, i8 122, i8 124, i8 125, i8 126, i8 126, i8 126, i8 126, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127,
  i8 108, i8 117, i8 120, i8 122, i8 124, i8 124, i8 125, i8 125, i8 125, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126,
  i8 100, i8 112, i8 117, i8 119, i8 121, i8 122, i8 123, i8 123, i8 124, i8 124, i8 125, i8 125, i8 125, i8 126, i8 126, i8 126,
  i8 93, i8 108, i8 114, i8 117, i8 119, i8 120, i8 122, i8 122, i8 123, i8 124, i8 124, i8 124, i8 124, i8 125, i8 125, i8 125,
  i8 87, i8 104, i8 111, i8 114, i8 117, i8 119, i8 120, i8 121, i8 121, i8 122, i8 123, i8 123, i8 123, i8 124, i8 124, i8 124,
  i8 82, i8 100, i8 108, i8 112, i8 115, i8 117, i8 119, i8 119, i8 120, i8 121, i8 122, i8 122, i8 122, i8 123, i8 123, i8 123,
  i8 77, i8 96, i8 105, i8 110, i8 113, i8 115, i8 117, i8 118, i8 119, i8 120, i8 121, i8 121, i8 121, i8 122, i8 122, i8 123,
  i8 73, i8 93, i8 102, i8 108, i8 111, i8 114, i8 116, i8 117, i8 118, i8 119, i8 120, i8 120, i8 121, i8 122, i8 122, i8 122,
  i8 69, i8 90, i8 100, i8 106, i8 109, i8 112, i8 114, i8 116, i8 117, i8 118, i8 119, i8 119, i8 120, i8 121, i8 121, i8 121,
  i8 66, i8 87, i8 97, i8 104, i8 108, i8 111, i8 113, i8 114, i8 116, i8 117, i8 118, i8 119, i8 119, i8 120, i8 121, i8 121,
  i8 63, i8 85, i8 95, i8 102, i8 106, i8 109, i8 112, i8 113, i8 115, i8 116, i8 117, i8 118, i8 118, i8 119, i8 120, i8 120,
  i8 60, i8 82, i8 93, i8 100, i8 104, i8 108, i8 110, i8 112, i8 114, i8 115, i8 116, i8 117, i8 117, i8 119, i8 119, i8 119,
  i8 58, i8 80, i8 91, i8 98, i8 103, i8 106, i8 109, i8 111, i8 113, i8 114, i8 115, i8 116, i8 117, i8 118, i8 118, i8 119,
  i8 55, i8 77, i8 89, i8 96, i8 101, i8 105, i8 108, i8 110, i8 112, i8 113, i8 114, i8 115, i8 116, i8 117, i8 118, i8 118,
  i8 53, i8 75, i8 87, i8 95, i8 99, i8 104, i8 107, i8 109, i8 111, i8 112, i8 114, i8 114, i8 115, i8 117, i8 117, i8 117,
  i8 51, i8 73, i8 85, i8 93, i8 98, i8 102, i8 105, i8 108, i8 110, i8 111, i8 113, i8 114, i8 114, i8 116, i8 116, i8 117,
  i8 103, i8 114, i8 118, i8 121, i8 122, i8 123, i8 123, i8 124, i8 125, i8 125, i8 125, i8 125, i8 126, i8 126, i8 126, i8 126,
  i8 85, i8 103, i8 110, i8 114, i8 116, i8 118, i8 119, i8 121, i8 121, i8 122, i8 122, i8 123, i8 123, i8 123, i8 124, i8 124,
  i8 73, i8 93, i8 102, i8 108, i8 111, i8 114, i8 116, i8 117, i8 118, i8 119, i8 120, i8 120, i8 121, i8 122, i8 122, i8 122,
  i8 64, i8 85, i8 96, i8 103, i8 107, i8 110, i8 112, i8 114, i8 115, i8 116, i8 117, i8 118, i8 119, i8 119, i8 120, i8 121,
  i8 57, i8 79, i8 90, i8 98, i8 103, i8 106, i8 109, i8 111, i8 113, i8 114, i8 115, i8 116, i8 117, i8 118, i8 118, i8 119,
  i8 51, i8 73, i8 85, i8 93, i8 98, i8 102, i8 105, i8 108, i8 110, i8 111, i8 113, i8 114, i8 115, i8 116, i8 116, i8 117,
  i8 47, i8 68, i8 81, i8 89, i8 95, i8 99, i8 102, i8 105, i8 107, i8 109, i8 110, i8 112, i8 113, i8 114, i8 115, i8 116,
  i8 43, i8 64, i8 77, i8 85, i8 92, i8 96, i8 100, i8 103, i8 105, i8 107, i8 108, i8 110, i8 111, i8 112, i8 113, i8 114,
  i8 39, i8 60, i8 73, i8 82, i8 88, i8 93, i8 97, i8 100, i8 102, i8 104, i8 106, i8 108, i8 109, i8 110, i8 111, i8 112,
  i8 37, i8 57, i8 70, i8 79, i8 85, i8 90, i8 94, i8 98, i8 100, i8 103, i8 104, i8 106, i8 107, i8 109, i8 110, i8 111,
  i8 34, i8 54, i8 67, i8 76, i8 83, i8 88, i8 92, i8 95, i8 98, i8 100, i8 102, i8 104, i8 106, i8 107, i8 108, i8 109,
  i8 32, i8 51, i8 64, i8 73, i8 80, i8 85, i8 90, i8 93, i8 96, i8 98, i8 101, i8 102, i8 104, i8 105, i8 107, i8 108,
  i8 30, i8 49, i8 62, i8 71, i8 78, i8 83, i8 88, i8 91, i8 94, i8 97, i8 99, i8 101, i8 102, i8 104, i8 105, i8 107,
  i8 28, i8 47, i8 59, i8 68, i8 75, i8 81, i8 85, i8 89, i8 92, i8 95, i8 97, i8 99, i8 101, i8 102, i8 104, i8 105,
  i8 27, i8 45, i8 57, i8 66, i8 73, i8 79, i8 83, i8 87, i8 90, i8 93, i8 96, i8 98, i8 99, i8 101, i8 102, i8 104,
  i8 26, i8 43, i8 55, i8 64, i8 71, i8 77, i8 81, i8 85, i8 89, i8 92, i8 94, i8 96, i8 98, i8 100, i8 101, i8 103,
  i8 93, i8 108, i8 113, i8 117, i8 119, i8 120, i8 121, i8 122, i8 123, i8 123, i8 124, i8 124, i8 125, i8 124, i8 125, i8 125,
  i8 73, i8 93, i8 102, i8 108, i8 111, i8 113, i8 115, i8 117, i8 118, i8 119, i8 120, i8 120, i8 121, i8 121, i8 122, i8 122,
  i8 60, i8 82, i8 93, i8 100, i8 105, i8 107, i8 110, i8 112, i8 114, i8 115, i8 116, i8 117, i8 118, i8 118, i8 119, i8 120,
  i8 51, i8 73, i8 85, i8 93, i8 99, i8 102, i8 105, i8 108, i8 110, i8 111, i8 113, i8 113, i8 115, i8 115, i8 116, i8 117,
  i8 44, i8 66, i8 78, i8 87, i8 93, i8 97, i8 101, i8 104, i8 106, i8 107, i8 109, i8 110, i8 112, i8 113, i8 114, i8 115,
  i8 39, i8 60, i8 73, i8 82, i8 88, i8 93, i8 97, i8 100, i8 102, i8 105, i8 106, i8 107, i8 109, i8 110, i8 111, i8 112,
  i8 35, i8 55, i8 68, i8 77, i8 84, i8 89, i8 93, i8 96, i8 99, i8 101, i8 103, i8 105, i8 107, i8 107, i8 109, i8 110,
  i8 32, i8 51, i8 64, i8 73, i8 80, i8 85, i8 89, i8 93, i8 96, i8 99, i8 100, i8 102, i8 104, i8 105, i8 107, i8 108,
  i8 29, i8 47, i8 60, i8 69, i8 76, i8 82, i8 86, i8 90, i8 93, i8 96, i8 98, i8 100, i8 102, i8 103, i8 105, i8 106,
  i8 27, i8 44, i8 57, i8 66, i8 73, i8 78, i8 83, i8 87, i8 90, i8 93, i8 95, i8 97, i8 99, i8 101, i8 102, i8 104,
  i8 25, i8 42, i8 54, i8 63, i8 70, i8 75, i8 80, i8 84, i8 87, i8 91, i8 93, i8 95, i8 97, i8 99, i8 101, i8 102,
  i8 23, i8 39, i8 51, i8 60, i8 67, i8 73, i8 78, i8 82, i8 85, i8 88, i8 91, i8 93, i8 95, i8 97, i8 99, i8 100,
  i8 22, i8 37, i8 49, i8 58, i8 65, i8 70, i8 75, i8 79, i8 83, i8 86, i8 89, i8 91, i8 93, i8 95, i8 97, i8 98,
  i8 20, i8 35, i8 46, i8 55, i8 62, i8 68, i8 73, i8 77, i8 80, i8 84, i8 87, i8 89, i8 91, i8 93, i8 95, i8 96,
  i8 19, i8 33, i8 44, i8 53, i8 60, i8 66, i8 71, i8 75, i8 78, i8 82, i8 84, i8 87, i8 89, i8 91, i8 93, i8 95,
  i8 18, i8 32, i8 42, i8 51, i8 58, i8 64, i8 69, i8 73, i8 77, i8 80, i8 83, i8 85, i8 87, i8 89, i8 92, i8 93,
  i8 85, i8 103, i8 110, i8 114, i8 116, i8 118, i8 119, i8 121, i8 121, i8 122, i8 122, i8 123, i8 123, i8 123, i8 124, i8 124,
  i8 64, i8 85, i8 96, i8 103, i8 107, i8 110, i8 112, i8 114, i8 115, i8 116, i8 117, i8 118, i8 119, i8 119, i8 120, i8 121,
  i8 51, i8 73, i8 85, i8 93, i8 98, i8 102, i8 105, i8 108, i8 110, i8 111, i8 113, i8 114, i8 115, i8 116, i8 116, i8 117,
  i8 43, i8 64, i8 77, i8 85, i8 92, i8 96, i8 100, i8 103, i8 105, i8 107, i8 108, i8 110, i8 111, i8 112, i8 113, i8 114,
  i8 37, i8 57, i8 70, i8 79, i8 85, i8 90, i8 94, i8 98, i8 100, i8 103, i8 104, i8 106, i8 107, i8 109, i8 110, i8 111,
  i8 32, i8 51, i8 64, i8 73, i8 80, i8 85, i8 90, i8 93, i8 96, i8 98, i8 101, i8 102, i8 104, i8 105, i8 107, i8 108,
  i8 28, i8 47, i8 59, i8 68, i8 75, i8 81, i8 85, i8 89, i8 92, i8 95, i8 97, i8 99, i8 101, i8 102, i8 104, i8 105,
  i8 26, i8 43, i8 55, i8 64, i8 71, i8 77, i8 81, i8 85, i8 89, i8 92, i8 94, i8 96, i8 98, i8 100, i8 101, i8 103,
  i8 23, i8 39, i8 51, i8 60, i8 67, i8 73, i8 78, i8 82, i8 85, i8 88, i8 91, i8 93, i8 95, i8 97, i8 98, i8 100,
  i8 21, i8 37, i8 48, i8 57, i8 64, i8 70, i8 75, i8 79, i8 82, i8 85, i8 88, i8 90, i8 92, i8 94, i8 96, i8 98,
  i8 20, i8 34, i8 45, i8 54, i8 61, i8 67, i8 72, i8 76, i8 79, i8 83, i8 85, i8 88, i8 90, i8 92, i8 94, i8 95,
  i8 18, i8 32, i8 43, i8 51, i8 58, i8 64, i8 69, i8 73, i8 77, i8 80, i8 83, i8 85, i8 88, i8 90, i8 91, i8 93,
  i8 17, i8 30, i8 40, i8 49, i8 56, i8 62, i8 66, i8 71, i8 74, i8 78, i8 80, i8 83, i8 85, i8 88, i8 89, i8 91,
  i8 16, i8 28, i8 38, i8 47, i8 53, i8 59, i8 64, i8 68, i8 72, i8 75, i8 78, i8 81, i8 83, i8 85, i8 87, i8 89,
  i8 15, i8 27, i8 37, i8 45, i8 51, i8 57, i8 62, i8 66, i8 70, i8 73, i8 76, i8 79, i8 81, i8 83, i8 85, i8 87,
  i8 14, i8 26, i8 35, i8 43, i8 49, i8 55, i8 60, i8 64, i8 68, i8 71, i8 74, i8 77, i8 79, i8 81, i8 83, i8 85,
  i8 72, i8 92, i8 101, i8 107, i8 110, i8 113, i8 115, i8 116, i8 118, i8 118, i8 119, i8 120, i8 120, i8 121, i8 122, i8 122,
  i8 50, i8 72, i8 84, i8 92, i8 97, i8 101, i8 104, i8 107, i8 109, i8 110, i8 112, i8 113, i8 114, i8 115, i8 116, i8 116,
  i8 38, i8 59, i8 71, i8 80, i8 87, i8 92, i8 96, i8 99, i8 101, i8 103, i8 106, i8 107, i8 108, i8 109, i8 110, i8 111,
  i8 31, i8 50, i8 62, i8 72, i8 79, i8 84, i8 88, i8 92, i8 95, i8 97, i8 100, i8 101, i8 103, i8 104, i8 106, i8 107,
  i8 26, i8 43, i8 55, i8 64, i8 72, i8 77, i8 82, i8 86, i8 89, i8 92, i8 94, i8 96, i8 98, i8 100, i8 101, i8 103,
  i8 22, i8 38, i8 49, i8 59, i8 66, i8 71, i8 76, i8 80, i8 84, i8 87, i8 90, i8 92, i8 94, i8 96, i8 97, i8 99,
  i8 20, i8 34, i8 45, i8 54, i8 61, i8 66, i8 71, i8 76, i8 79, i8 82, i8 85, i8 87, i8 90, i8 92, i8 93, i8 95,
  i8 18, i8 31, i8 41, i8 50, i8 57, i8 62, i8 67, i8 72, i8 75, i8 79, i8 81, i8 84, i8 86, i8 88, i8 90, i8 92,
  i8 16, i8 28, i8 38, i8 46, i8 53, i8 58, i8 63, i8 68, i8 72, i8 75, i8 78, i8 80, i8 83, i8 85, i8 87, i8 89,
  i8 14, i8 26, i8 35, i8 43, i8 49, i8 55, i8 60, i8 64, i8 68, i8 72, i8 75, i8 77, i8 79, i8 82, i8 84, i8 86,
  i8 13, i8 24, i8 33, i8 40, i8 47, i8 52, i8 57, i8 61, i8 65, i8 69, i8 72, i8 74, i8 77, i8 79, i8 81, i8 83,
  i8 12, i8 22, i8 31, i8 38, i8 44, i8 49, i8 54, i8 59, i8 62, i8 66, i8 69, i8 71, i8 74, i8 76, i8 78, i8 80,
  i8 11, i8 21, i8 29, i8 36, i8 42, i8 47, i8 52, i8 56, i8 60, i8 63, i8 66, i8 69, i8 71, i8 74, i8 76, i8 78,
  i8 11, i8 20, i8 27, i8 34, i8 40, i8 45, i8 50, i8 54, i8 57, i8 61, i8 64, i8 66, i8 69, i8 71, i8 74, i8 76,
  i8 10, i8 19, i8 26, i8 32, i8 38, i8 43, i8 47, i8 52, i8 55, i8 59, i8 62, i8 64, i8 67, i8 69, i8 71, i8 74,
  i8 9, i8 18, i8 25, i8 31, i8 36, i8 41, i8 46, i8 50, i8 53, i8 57, i8 60, i8 62, i8 65, i8 67, i8 69, i8 72,
  i8 64, i8 85, i8 96, i8 103, i8 107, i8 110, i8 112, i8 114, i8 115, i8 116, i8 117, i8 118, i8 119, i8 119, i8 120, i8 121,
  i8 43, i8 64, i8 77, i8 85, i8 92, i8 96, i8 100, i8 103, i8 105, i8 107, i8 108, i8 110, i8 111, i8 112, i8 113, i8 114,
  i8 32, i8 51, i8 64, i8 73, i8 80, i8 85, i8 90, i8 93, i8 96, i8 98, i8 101, i8 102, i8 104, i8 105, i8 107, i8 108,
  i8 26, i8 43, i8 55, i8 64, i8 71, i8 77, i8 81, i8 85, i8 89, i8 92, i8 94, i8 96, i8 98, i8 100, i8 101, i8 103,
  i8 21, i8 37, i8 48, i8 57, i8 64, i8 70, i8 75, i8 79, i8 82, i8 85, i8 88, i8 90, i8 92, i8 94, i8 96, i8 98,
  i8 18, i8 32, i8 43, i8 51, i8 58, i8 64, i8 69, i8 73, i8 77, i8 80, i8 83, i8 85, i8 88, i8 90, i8 91, i8 93,
  i8 16, i8 28, i8 38, i8 47, i8 53, i8 59, i8 64, i8 68, i8 72, i8 75, i8 78, i8 81, i8 83, i8 85, i8 87, i8 89,
  i8 14, i8 26, i8 35, i8 43, i8 49, i8 55, i8 60, i8 64, i8 68, i8 71, i8 74, i8 77, i8 79, i8 81, i8 83, i8 85,
  i8 13, i8 23, i8 32, i8 39, i8 46, i8 51, i8 56, i8 60, i8 64, i8 67, i8 70, i8 73, i8 76, i8 78, i8 80, i8 82,
  i8 12, i8 21, i8 30, i8 37, i8 43, i8 48, i8 53, i8 57, i8 61, i8 64, i8 67, i8 70, i8 72, i8 75, i8 77, i8 79,
  i8 11, i8 20, i8 27, i8 34, i8 40, i8 45, i8 50, i8 54, i8 58, i8 61, i8 64, i8 67, i8 69, i8 72, i8 74, i8 76,
  i8 10, i8 18, i8 26, i8 32, i8 38, i8 43, i8 47, i8 51, i8 55, i8 58, i8 61, i8 64, i8 67, i8 69, i8 71, i8 73,
  i8 9, i8 17, i8 24, i8 30, i8 36, i8 40, i8 45, i8 49, i8 52, i8 56, i8 59, i8 62, i8 64, i8 66, i8 69, i8 71,
  i8 9, i8 16, i8 23, i8 28, i8 34, i8 38, i8 43, i8 47, i8 50, i8 53, i8 56, i8 59, i8 62, i8 64, i8 66, i8 68,
  i8 8, i8 15, i8 21, i8 27, i8 32, i8 37, i8 41, i8 45, i8 48, i8 51, i8 54, i8 57, i8 60, i8 62, i8 64, i8 66,
  i8 8, i8 14, i8 20, i8 26, i8 30, i8 35, i8 39, i8 43, i8 46, i8 49, i8 52, i8 55, i8 57, i8 60, i8 62, i8 64,
  i8 56, i8 78, i8 90, i8 97, i8 102, i8 105, i8 108, i8 110, i8 112, i8 114, i8 114, i8 116, i8 116, i8 117, i8 118, i8 118,
  i8 36, i8 56, i8 69, i8 78, i8 85, i8 90, i8 94, i8 97, i8 99, i8 102, i8 104, i8 105, i8 107, i8 108, i8 109, i8 110,
  i8 26, i8 44, i8 56, i8 65, i8 73, i8 78, i8 82, i8 87, i8 89, i8 93, i8 95, i8 97, i8 99, i8 100, i8 102, i8 103,
  i8 21, i8 36, i8 47, i8 56, i8 63, i8 69, i8 74, i8 78, i8 81, i8 85, i8 87, i8 90, i8 92, i8 94, i8 95, i8 97,
  i8 17, i8 30, i8 41, i8 49, i8 56, i8 62, i8 67, i8 71, i8 75, i8 78, i8 81, i8 83, i8 86, i8 88, i8 90, i8 91,
  i8 15, i8 26, i8 36, i8 44, i8 50, i8 56, i8 61, i8 65, i8 69, i8 73, i8 75, i8 78, i8 81, i8 82, i8 85, i8 87,
  i8 13, i8 23, i8 32, i8 40, i8 46, i8 51, i8 56, i8 60, i8 64, i8 68, i8 70, i8 73, i8 76, i8 78, i8 80, i8 82,
  i8 11, i8 21, i8 29, i8 36, i8 42, i8 47, i8 52, i8 56, i8 60, i8 63, i8 66, i8 69, i8 72, i8 74, i8 76, i8 78,
  i8 10, i8 19, i8 26, i8 33, i8 39, i8 44, i8 48, i8 53, i8 56, i8 59, i8 62, i8 65, i8 68, i8 70, i8 72, i8 74,
  i8 9, i8 17, i8 24, i8 30, i8 36, i8 41, i8 45, i8 49, i8 53, i8 56, i8 59, i8 62, i8 65, i8 67, i8 69, i8 71,
  i8 8, i8 16, i8 22, i8 28, i8 33, i8 38, i8 42, i8 46, i8 50, i8 53, i8 56, i8 59, i8 62, i8 64, i8 66, i8 68,
  i8 8, i8 15, i8 21, i8 26, i8 31, i8 36, i8 40, i8 44, i8 47, i8 50, i8 53, i8 56, i8 59, i8 61, i8 63, i8 65,
  i8 7, i8 14, i8 19, i8 25, i8 30, i8 34, i8 38, i8 42, i8 45, i8 48, i8 51, i8 54, i8 56, i8 58, i8 61, i8 63,
  i8 7, i8 13, i8 18, i8 23, i8 28, i8 32, i8 36, i8 40, i8 43, i8 46, i8 49, i8 51, i8 54, i8 56, i8 58, i8 60,
  i8 6, i8 12, i8 17, i8 22, i8 26, i8 30, i8 34, i8 38, i8 41, i8 44, i8 47, i8 49, i8 52, i8 54, i8 56, i8 58,
  i8 6, i8 11, i8 16, i8 21, i8 25, i8 29, i8 33, i8 36, i8 39, i8 42, i8 45, i8 47, i8 50, i8 52, i8 54, i8 56
], align 16

@avm_edge_filt_k = private constant [15 x i8] [
  i8 0, i8 4, i8 8, i8 4, i8 0,
  i8 0, i8 5, i8 6, i8 5, i8 0,
  i8 2, i8 4, i8 4, i8 4, i8 2
], align 1

@avm_wa_thresh = private constant [4 x i32] [i32 61, i32 73, i32 82, i32 86], align 4

define internal i32 @avm_v15_get_edge_filter_str(i32 %wh, i32 %ang_diff, i32 %is_sm) {
entry:
  %sm_b = icmp ne i32 %is_sm, 0
  br i1 %sm_b, label %sm_path, label %ns_path

sm_path:
  %s_le8 = icmp sle i32 %wh, 8
  br i1 %s_le8, label %s8, label %s_c16
s8:
  %s8_64 = icmp sge i32 %ang_diff, 64
  %s8_40 = icmp sge i32 %ang_diff, 40
  %s8_r0 = select i1 %s8_40, i32 1, i32 0
  %s8_r  = select i1 %s8_64, i32 2, i32 %s8_r0
  ret i32 %s8_r
s_c16:
  %s_le16 = icmp sle i32 %wh, 16
  br i1 %s_le16, label %s16, label %s_c24
s16:
  %s16_48 = icmp sge i32 %ang_diff, 48
  %s16_20 = icmp sge i32 %ang_diff, 20
  %s16_r0 = select i1 %s16_20, i32 1, i32 0
  %s16_r  = select i1 %s16_48, i32 2, i32 %s16_r0
  ret i32 %s16_r
s_c24:
  %s_le24 = icmp sle i32 %wh, 24
  br i1 %s_le24, label %s24, label %ret3
s24:
  %s24_4 = icmp sge i32 %ang_diff, 4
  %s24_r = select i1 %s24_4, i32 3, i32 0
  ret i32 %s24_r

ns_path:
  %n_le8 = icmp sle i32 %wh, 8
  br i1 %n_le8, label %n8, label %n_c16
n8:
  %n8_56 = icmp sge i32 %ang_diff, 56
  %n8_r  = select i1 %n8_56, i32 1, i32 0
  ret i32 %n8_r
n_c16:
  %n_le16 = icmp sle i32 %wh, 16
  br i1 %n_le16, label %n16, label %n_c24
n16:
  %n16_40 = icmp sge i32 %ang_diff, 40
  %n16_r  = select i1 %n16_40, i32 1, i32 0
  ret i32 %n16_r
n_c24:
  %n_le24 = icmp sle i32 %wh, 24
  br i1 %n_le24, label %n24, label %n_c32
n24:
  %n24_32 = icmp sge i32 %ang_diff, 32
  %n24_16 = icmp sge i32 %ang_diff, 16
  %n24_8  = icmp sge i32 %ang_diff, 8
  %n24_r0 = select i1 %n24_8,  i32 1, i32 0
  %n24_r1 = select i1 %n24_16, i32 2, i32 %n24_r0
  %n24_r  = select i1 %n24_32, i32 3, i32 %n24_r1
  ret i32 %n24_r
n_c32:
  %n_le32 = icmp sle i32 %wh, 32
  br i1 %n_le32, label %n32, label %ret3
n32:
  %n32_32 = icmp sge i32 %ang_diff, 32
  %n32_4  = icmp sge i32 %ang_diff, 4
  %n32_r0 = select i1 %n32_4,  i32 2, i32 1
  %n32_r  = select i1 %n32_32, i32 3, i32 %n32_r0
  ret i32 %n32_r

ret3:
  ret i32 3
}

define internal void @avm_v15_filter_edge_8bit(ptr %out, ptr %in_ref, i32 %tl, i32 %sz, i32 %str) {
entry:
  %tl8 = trunc i32 %tl to i8
  store i8 %tl8, ptr %out, align 1
  %out1 = getelementptr inbounds i8, ptr %out, i64 1
  %no_f = icmp sle i32 %str, 0
  br i1 %no_f, label %copy_only, label %do_filt

copy_only:
  %sz64 = sext i32 %sz to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %out1, ptr align 1 %in_ref, i64 %sz64, i1 false)
  ret void

do_filt:
  %sm1 = sub i32 %str, 1
  %kbase = mul i32 %sm1, 5
  br label %floop

floop:
  %i = phi i32 [ 1, %do_filt ], [ %i_n, %fstore ]
  %done = icmp sgt i32 %i, %sz
  br i1 %done, label %ret, label %jloop_init

jloop_init:
  br label %jloop

jloop:
  %j = phi i32 [ 0, %jloop_init ], [ %j_n, %jbody ]
  %acc = phi i32 [ 0, %jloop_init ], [ %acc_n, %jbody ]
  %jd = icmp sge i32 %j, 5
  br i1 %jd, label %fstore, label %jbody

jbody:
  %im2 = sub i32 %i, 2
  %idx0 = add i32 %im2, %j
  %idx1 = call i32 @llvm.smax.i32(i32 %idx0, i32 0)
  %idx  = call i32 @llvm.smin.i32(i32 %idx1, i32 %sz)
  %is0  = icmp eq i32 %idx, 0
  %im1  = sub i32 %idx, 1
  %im1s = select i1 %is0, i32 0, i32 %im1
  %im1_64 = sext i32 %im1s to i64
  %pr   = getelementptr inbounds i8, ptr %in_ref, i64 %im1_64
  %rv8  = load i8, ptr %pr, align 1
  %rv32 = zext i8 %rv8 to i32
  %val  = select i1 %is0, i32 %tl, i32 %rv32
  %ki   = add i32 %kbase, %j
  %ki64 = sext i32 %ki to i64
  %pk   = getelementptr inbounds [15 x i8], ptr @avm_edge_filt_k, i64 0, i64 %ki64
  %kv8  = load i8, ptr %pk, align 1
  %kv   = zext i8 %kv8 to i32
  %prod = mul i32 %val, %kv
  %acc_n = add i32 %acc, %prod
  %j_n  = add nuw nsw i32 %j, 1
  br label %jloop

fstore:
  %s8   = add i32 %acc, 8
  %res  = ashr i32 %s8, 4
  %res8 = trunc i32 %res to i8
  %i64  = sext i32 %i to i64
  %po   = getelementptr inbounds i8, ptr %out, i64 %i64
  store i8 %res8, ptr %po, align 1
  %i_n  = add nuw nsw i32 %i, 1
  br label %floop

ret:
  ret void
}

define internal void @avm_v15_ibp_blend_8bit(ptr %dst, i32 %stride, ptr %tmp64, i32 %bw, i32 %bh, i32 %inv, i32 %mode_idx) {
entry:
  %xs = lshr i32 %bw, 5
  %ys = lshr i32 %bh, 5
  %inv_b = icmp ne i32 %inv, 0
  %mb = mul i32 %mode_idx, 256
  br label %yl

yl:
  %y = phi i32 [ 0, %entry ], [ %y_n, %ye ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %ret, label %yi

yi:
  %wy = lshr i32 %y, %ys
  %doff = mul i32 %y, %stride
  %toff = shl i32 %y, 6
  br label %xl

xl:
  %x = phi i32 [ 0, %yi ], [ %x_n, %xb ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %ye, label %xb

xb:
  %wx = lshr i32 %x, %xs
  %ri = select i1 %inv_b, i32 %wx, i32 %wy
  %ci = select i1 %inv_b, i32 %wy, i32 %wx
  %ri16 = shl i32 %ri, 4
  %wi0 = add i32 %mb, %ri16
  %wi  = add i32 %wi0, %ci
  %wi64 = sext i32 %wi to i64
  %pw  = getelementptr inbounds [1792 x i8], ptr @avm_ibp_weights, i64 0, i64 %wi64
  %w8  = load i8, ptr %pw, align 1
  %w   = zext i8 %w8 to i32
  %wi_c = sub i32 128, %w
  %ti  = add i32 %toff, %x
  %ti64 = sext i32 %ti to i64
  %pt  = getelementptr inbounds i8, ptr %tmp64, i64 %ti64
  %t8  = load i8, ptr %pt, align 1
  %tv  = zext i8 %t8 to i32
  %di  = add i32 %doff, %x
  %di64 = sext i32 %di to i64
  %pd  = getelementptr inbounds i8, ptr %dst, i64 %di64
  %d8  = load i8, ptr %pd, align 1
  %dv  = zext i8 %d8 to i32
  %p0  = mul i32 %tv, %wi_c
  %p1  = mul i32 %dv, %w
  %ps  = add i32 %p0, %p1
  %pr  = add i32 %ps, 64
  %bv  = ashr i32 %pr, 7
  %b8  = trunc i32 %bv to i8
  store i8 %b8, ptr %pd, align 1
  %x_n = add nuw nsw i32 %x, 1
  br label %xl

ye:
  %y_n = add nuw nsw i32 %y, 1
  br label %yl

ret:
  ret void
}

define internal void @avm_v15_dir_z1_core(ptr %dst, i32 %stride, ptr %above, i32 %tl, i32 %bw, i32 %bh, i32 %angle, i32 %use_idif, i32 %use_ief, i32 %ht, i32 %sm_t) {
entry:
  %filt = alloca [136 x i8], align 16
  %sz = add i32 %bw, %bh
  %max_bx = sub i32 %sz, 1
  %ief_b = icmp ne i32 %use_ief, 0
  %ht_b  = icmp ne i32 %ht, 0
  %do_f  = and i1 %ief_b, %ht_b
  br i1 %do_f, label %get_str, label %run_f

get_str:
  %adiff = sub i32 90, %angle
  %str_v = call i32 @avm_v15_get_edge_filter_str(i32 %sz, i32 %adiff, i32 %sm_t)
  br label %run_f

run_f:
  %str = phi i32 [ 0, %entry ], [ %str_v, %get_str ]
  call void @avm_v15_filter_edge_8bit(ptr %filt, ptr %above, i32 %tl, i32 %sz, i32 %str)
  %top = getelementptr inbounds i8, ptr %filt, i64 1
  %tl_8 = load i8, ptr %filt, align 1
  %tl_f = zext i8 %tl_8 to i32
  %a64 = sext i32 %angle to i64
  %pdx = getelementptr inbounds [90 x i16], ptr @avm_dr_deriv, i64 0, i64 %a64
  %dx16 = load i16, ptr %pdx, align 2
  %dx = zext i16 %dx16 to i32
  %idif_b = icmp ne i32 %use_idif, 0
  br label %z1_y

z1_y:
  %y = phi i32 [ 0, %run_f ], [ %y_n, %z1_yl ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %ret, label %z1_yi

z1_yi:
  %yp1 = add i32 %y, 1
  %y_dx = mul i32 %yp1, %dx
  %bx = ashr i32 %y_dx, 6
  %sh = lshr i32 %y_dx, 1
  %sh_m = and i32 %sh, 31
  %sh_i = sub i32 32, %sh_m
  br label %z1_x

z1_x:
  %x = phi i32 [ 0, %z1_yi ], [ %x_n, %z1_store ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %z1_yl, label %z1_xb

z1_xb:
  %idx = add i32 %x, %bx
  %oob_gt = icmp sgt i32 %idx, %max_bx
  br i1 %idif_b, label %z1_idif, label %z1_lin

z1_idif:
  br i1 %oob_gt, label %z1_idif_oob, label %z1_idif_ok

z1_idif_oob:
  %mb64 = sext i32 %max_bx to i64
  %pmb = getelementptr inbounds i8, ptr %top, i64 %mb64
  %mb8 = load i8, ptr %pmb, align 1
  %v_ioob = zext i8 %mb8 to i32
  br label %z1_store

z1_idif_ok:
  %v_iok = call i32 @dr_idif_sample(ptr %top, i32 %tl_f, i32 %max_bx, i32 %idx, i32 %sh_m)
  br label %z1_store

z1_lin:
  %oob = icmp sge i32 %idx, %max_bx
  %cidx = select i1 %oob, i32 %max_bx, i32 %idx
  %cidx64 = sext i32 %cidx to i64
  %pa0 = getelementptr inbounds i8, ptr %top, i64 %cidx64
  %a08 = load i8, ptr %pa0, align 1
  %a0 = zext i8 %a08 to i32
  %idxp1 = add i32 %cidx, 1
  %oobp = icmp sge i32 %idxp1, %max_bx
  %cidxp = select i1 %oobp, i32 %max_bx, i32 %idxp1
  %cidxp64 = sext i32 %cidxp to i64
  %pa1 = getelementptr inbounds i8, ptr %top, i64 %cidxp64
  %a18 = load i8, ptr %pa1, align 1
  %a1 = zext i8 %a18 to i32
  %w0 = mul i32 %a0, %sh_i
  %w1 = mul i32 %a1, %sh_m
  %ws = add i32 %w0, %w1
  %wr = add i32 %ws, 16
  %vo = ashr i32 %wr, 5
  %v_lin = select i1 %oob, i32 %a0, i32 %vo
  br label %z1_store

z1_store:
  %vf = phi i32 [ %v_ioob, %z1_idif_oob ], [ %v_iok, %z1_idif_ok ], [ %v_lin, %z1_lin ]
  %v8 = trunc i32 %vf to i8
  %doff = mul i32 %y, %stride
  %doffx = add i32 %doff, %x
  %doffx64 = sext i32 %doffx to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %doffx64
  store i8 %v8, ptr %pd, align 1
  %x_n = add nuw nsw i32 %x, 1
  br label %z1_x

z1_yl:
  %y_n = add nuw nsw i32 %y, 1
  br label %z1_y

ret:
  ret void
}

define internal void @avm_v15_dir_z3_core(ptr %dst, i32 %stride, ptr %left, i32 %tl, i32 %bw, i32 %bh, i32 %angle, i32 %use_idif, i32 %use_ief, i32 %hl, i32 %sm_l) {
entry:
  %filt = alloca [136 x i8], align 16
  %sz = add i32 %bw, %bh
  %max_by = sub i32 %sz, 1
  %ief_b = icmp ne i32 %use_ief, 0
  %hl_b  = icmp ne i32 %hl, 0
  %do_f  = and i1 %ief_b, %hl_b
  br i1 %do_f, label %get_str, label %run_f

get_str:
  %adiff = sub i32 %angle, 180
  %str_v = call i32 @avm_v15_get_edge_filter_str(i32 %sz, i32 %adiff, i32 %sm_l)
  br label %run_f

run_f:
  %str = phi i32 [ 0, %entry ], [ %str_v, %get_str ]
  call void @avm_v15_filter_edge_8bit(ptr %filt, ptr %left, i32 %tl, i32 %sz, i32 %str)
  %lref = getelementptr inbounds i8, ptr %filt, i64 1
  %tl_8 = load i8, ptr %filt, align 1
  %tl_f = zext i8 %tl_8 to i32
  %a3 = sub i32 270, %angle
  %a3_64 = sext i32 %a3 to i64
  %pdy = getelementptr inbounds [90 x i16], ptr @avm_dr_deriv, i64 0, i64 %a3_64
  %dy16 = load i16, ptr %pdy, align 2
  %dy = zext i16 %dy16 to i32
  %idif_b = icmp ne i32 %use_idif, 0
  br label %z3_x

z3_x:
  %x = phi i32 [ 0, %run_f ], [ %x_n, %z3_xl ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %ret, label %z3_xi

z3_xi:
  %xp1 = add i32 %x, 1
  %x_dy = mul i32 %xp1, %dy
  %by = ashr i32 %x_dy, 6
  %sh = lshr i32 %x_dy, 1
  %sh_m = and i32 %sh, 31
  %sh_i = sub i32 32, %sh_m
  br label %z3_y

z3_y:
  %y = phi i32 [ 0, %z3_xi ], [ %y_n, %z3_store ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %z3_xl, label %z3_yb

z3_yb:
  %idx = add i32 %y, %by
  %oob_gt = icmp sgt i32 %idx, %max_by
  br i1 %idif_b, label %z3_idif, label %z3_lin

z3_idif:
  br i1 %oob_gt, label %z3_idif_oob, label %z3_idif_ok

z3_idif_oob:
  %mb64 = sext i32 %max_by to i64
  %pmb = getelementptr inbounds i8, ptr %lref, i64 %mb64
  %mb8 = load i8, ptr %pmb, align 1
  %v_ioob = zext i8 %mb8 to i32
  br label %z3_store

z3_idif_ok:
  %v_iok = call i32 @dr_idif_sample(ptr %lref, i32 %tl_f, i32 %max_by, i32 %idx, i32 %sh_m)
  br label %z3_store

z3_lin:
  %oob = icmp sge i32 %idx, %max_by
  %cidx = select i1 %oob, i32 %max_by, i32 %idx
  %cidx64 = sext i32 %cidx to i64
  %pl0 = getelementptr inbounds i8, ptr %lref, i64 %cidx64
  %l08 = load i8, ptr %pl0, align 1
  %l0 = zext i8 %l08 to i32
  %idxp1 = add i32 %cidx, 1
  %oobp = icmp sge i32 %idxp1, %max_by
  %cidxp = select i1 %oobp, i32 %max_by, i32 %idxp1
  %cidxp64 = sext i32 %cidxp to i64
  %pl1 = getelementptr inbounds i8, ptr %lref, i64 %cidxp64
  %l18 = load i8, ptr %pl1, align 1
  %l1 = zext i8 %l18 to i32
  %w0 = mul i32 %l0, %sh_i
  %w1 = mul i32 %l1, %sh_m
  %ws = add i32 %w0, %w1
  %wr = add i32 %ws, 16
  %vo = ashr i32 %wr, 5
  %v_lin = select i1 %oob, i32 %l0, i32 %vo
  br label %z3_store

z3_store:
  %vf = phi i32 [ %v_ioob, %z3_idif_oob ], [ %v_iok, %z3_idif_ok ], [ %v_lin, %z3_lin ]
  %v8 = trunc i32 %vf to i8
  %doff = mul i32 %y, %stride
  %doffx = add i32 %doff, %x
  %doffx64 = sext i32 %doffx to i64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %doffx64
  store i8 %v8, ptr %pd, align 1
  %y_n = add nuw nsw i32 %y, 1
  br label %z3_y

z3_xl:
  %x_n = add nuw nsw i32 %x, 1
  br label %z3_x

ret:
  ret void
}

define internal void @avm_v15_dir_pred_wh_8bit(ptr %dst, i32 %stride, ptr %above, ptr %left, i32 %tl_in, i32 %bw, i32 %bh, i32 %mode_p, i32 %ht, i32 %hl) {
entry:
  %tmp64 = alloca [4096 x i8], align 16
  %filt_t = alloca [72 x i8], align 16
  %filt_l = alloca [72 x i8], align 16
  %mode = and i32 %mode_p, 255
  %d_raw0 = lshr i32 %mode_p, 8
  %d_raw = and i32 %d_raw0, 255
  %d_ok = icmp ule i32 %d_raw, 7
  %d_cl = select i1 %d_ok, i32 %d_raw, i32 0
  %has_d = icmp ne i32 %d_cl, 0
  %d_sub = sub i32 %d_cl, 4
  %ang_delta = select i1 %has_d, i32 %d_sub, i32 0
  %ad3 = mul i32 %ang_delta, 3
  %m64 = sext i32 %mode to i64
  %p_ang = getelementptr inbounds [13 x i32], ptr @avm_mode_to_angle, i64 0, i64 %m64
  %nom_angle = load i32, ptr %p_ang, align 4
  %angle0 = add i32 %nom_angle, %ad3

  ; Unpack flags
  %idif0 = lshr i32 %mode_p, 16
  %use_idif = and i32 %idif0, 1
  %ibp0 = lshr i32 %mode_p, 17
  %ibp1 = and i32 %ibp0, 1
  %bw4 = icmp eq i32 %bw, 4
  %bh4 = icmp eq i32 %bh, 4
  %is_4x4 = and i1 %bw4, %bh4
  %ibp_b0 = icmp ne i32 %ibp1, 0
  %not_4x4 = xor i1 %is_4x4, true
  %ibp_b = and i1 %ibp_b0, %not_4x4
  %apply_ibp = zext i1 %ibp_b to i32
  %ief0 = lshr i32 %mode_p, 18
  %use_ief = and i32 %ief0, 1
  %sibp0 = lshr i32 %mode_p, 19
  %seq_ibp = and i32 %sibp0, 1
  %smt0 = lshr i32 %mode_p, 20
  %sm_top = and i32 %smt0, 1
  %sml0 = lshr i32 %mode_p, 21
  %sm_left = and i32 %sml0, 1

  ; Wide-angle remap (recon_tmpl.c:1180-1196)
  %bw_tz = call i32 @llvm.cttz.i32(i32 %bw, i1 true)
  %bh_tz = call i32 @llvm.cttz.i32(i32 %bh, i1 true)
  %lw = sub i32 %bw_tz, 2
  %lh = sub i32 %bh_tz, 2
  %rect = sub i32 %lw, %lh
  %r_gt0 = icmp sgt i32 %rect, 0
  br i1 %r_gt0, label %wa_gt, label %wa_chk_lt

wa_gt:
  %rm1 = sub i32 %rect, 1
  %rm1_c = call i32 @llvm.smin.i32(i32 %rm1, i32 3)
  %rm1_64 = sext i32 %rm1_c to i64
  %pth_gt = getelementptr inbounds [4 x i32], ptr @avm_wa_thresh, i64 0, i64 %rm1_64
  %th_gt = load i32, ptr %pth_gt, align 4
  %lim_gt = sub i32 270, %th_gt
  %do_wa_gt = icmp sgt i32 %angle0, %lim_gt
  %ang_wa_gt = sub i32 %angle0, 180
  %ang_gt = select i1 %do_wa_gt, i32 %ang_wa_gt, i32 %angle0
  br label %wa_done

wa_chk_lt:
  %r_lt0 = icmp slt i32 %rect, 0
  br i1 %r_lt0, label %wa_lt, label %wa_done

wa_lt:
  %m1mr = sub i32 -1, %rect
  %m1mr_c = call i32 @llvm.smin.i32(i32 %m1mr, i32 3)
  %m1mr_64 = sext i32 %m1mr_c to i64
  %pth_lt = getelementptr inbounds [4 x i32], ptr @avm_wa_thresh, i64 0, i64 %m1mr_64
  %th_lt = load i32, ptr %pth_lt, align 4
  %do_wa_lt = icmp slt i32 %angle0, %th_lt
  %ang_wa_lt = add i32 %angle0, 180
  %ang_lt = select i1 %do_wa_lt, i32 %ang_wa_lt, i32 %angle0
  br label %wa_done

wa_done:
  %angle = phi i32 [ %ang_gt, %wa_gt ], [ %angle0, %wa_chk_lt ], [ %ang_lt, %wa_lt ]

  ; Check V_PRED / H_PRED or missing edge without IBP (ipred_prepare_tmpl.c:113-118)
  %ht_z = icmp eq i32 %ht, 0
  %hl_z = icmp eq i32 %hl, 0
  %ibp_z = icmp eq i32 %apply_ibp, 0
  %is_90 = icmp eq i32 %angle, 90
  %lt_90 = icmp slt i32 %angle, 90
  %v_fb0 = and i1 %lt_90, %ht_z
  %v_fb  = and i1 %v_fb0, %ibp_z
  %use_v = or i1 %is_90, %v_fb
  br i1 %use_v, label %do_v, label %chk_h

do_v:
  %vy = phi i32 [ 0, %wa_done ], [ %vy_n, %do_v_b ]
  %vyd = icmp sge i32 %vy, %bh
  br i1 %vyd, label %exit, label %do_v_b
do_v_b:
  %voff = mul i32 %vy, %stride
  %voff64 = sext i32 %voff to i64
  %pvd = getelementptr inbounds i8, ptr %dst, i64 %voff64
  %bw64 = sext i32 %bw to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pvd, ptr align 1 %above, i64 %bw64, i1 false)
  %vy_n = add nuw nsw i32 %vy, 1
  br label %do_v

chk_h:
  %is_180 = icmp eq i32 %angle, 180
  %gt_180 = icmp sgt i32 %angle, 180
  %h_fb0 = and i1 %gt_180, %hl_z
  %h_fb  = and i1 %h_fb0, %ibp_z
  %use_h = or i1 %is_180, %h_fb
  br i1 %use_h, label %do_h, label %chk_tlf

do_h:
  %hy = phi i32 [ 0, %chk_h ], [ %hy_n, %do_h_b ]
  %hyd = icmp sge i32 %hy, %bh
  br i1 %hyd, label %exit, label %do_h_b
do_h_b:
  %hy64 = sext i32 %hy to i64
  %phl = getelementptr inbounds i8, ptr %left, i64 %hy64
  %hv = load i8, ptr %phl, align 1
  %hoff = mul i32 %hy, %stride
  %hoff64 = sext i32 %hoff to i64
  %phd = getelementptr inbounds i8, ptr %dst, i64 %hoff64
  %hbw64 = sext i32 %bw to i64
  call void @llvm.memset.p0.i64(ptr align 1 %phd, i8 %hv, i64 %hbw64, i1 false)
  %hy_n = add nuw nsw i32 %hy, 1
  br label %do_h

chk_tlf:
  ; Top-left filter (ipred_prepare_tmpl.c:119-121, 308-312)
  %ht_nz = icmp ne i32 %ht, 0
  %hl_nz = icmp ne i32 %hl, 0
  %ief_nz = icmp ne i32 %use_ief, 0
  %tw4 = lshr i32 %bw, 2
  %th4 = lshr i32 %bh, 2
  %twth4 = add i32 %tw4, %th4
  %sz_ge6 = icmp sge i32 %twth4, 6
  %sibp_nz = icmp ne i32 %seq_ibp, 0
  %gt90 = icmp sgt i32 %angle, 90
  %lt180 = icmp slt i32 %angle, 180
  %is_z2 = and i1 %gt90, %lt180
  %tlf_m = or i1 %sibp_nz, %is_z2
  %tlf_0 = and i1 %ht_nz, %hl_nz
  %tlf_1 = and i1 %tlf_0, %ief_nz
  %tlf_2 = and i1 %tlf_1, %sz_ge6
  %do_tlf = and i1 %tlf_2, %tlf_m
  br i1 %do_tlf, label %calc_tlf, label %after_tlf

calc_tlf:
  %l0_8 = load i8, ptr %left, align 1
  %l0_32 = zext i8 %l0_8 to i32
  %a0_8 = load i8, ptr %above, align 1
  %a0_32 = zext i8 %a0_8 to i32
  %sum3_0 = add i32 %l0_32, %tl_in
  %sum3 = add i32 %sum3_0, %a0_32
  %mul5 = mul i32 %sum3, 5
  %c_tl0 = add i32 %tl_in, %mul5
  %c_tl1 = add i32 %c_tl0, 8
  %tl_filt = ashr i32 %c_tl1, 4
  br label %after_tlf

after_tlf:
  %tl = phi i32 [ %tl_in, %chk_tlf ], [ %tl_filt, %calc_tlf ]
  %sm_or = or i32 %sm_top, %sm_left
  %sm_t = select i1 %ibp_b, i32 %sm_top, i32 %sm_or
  %sm_l = select i1 %ibp_b, i32 %sm_left, i32 %sm_or
  br i1 %lt_90, label %do_z1, label %chk_z2

do_z1:
  call void @avm_v15_dir_z1_core(ptr %dst, i32 %stride, ptr %above, i32 %tl, i32 %bw, i32 %bh, i32 %angle, i32 %use_idif, i32 %use_ief, i32 %ht, i32 %sm_t)
  br i1 %ibp_b, label %z1_ibp, label %exit

z1_ibp:
  %z1_a3 = add i32 %angle, 180
  call void @avm_v15_dir_z3_core(ptr %tmp64, i32 64, ptr %left, i32 %tl, i32 %bw, i32 %bh, i32 %z1_a3, i32 %use_idif, i32 %use_ief, i32 %hl, i32 %sm_l)
  %z1_ash = ashr i32 %angle, 3
  %z1_m0 = sub i32 10, %z1_ash
  %z1_m1 = call i32 @llvm.smax.i32(i32 %z1_m0, i32 0)
  %z1_mi = call i32 @llvm.smin.i32(i32 %z1_m1, i32 6)
  call void @avm_v15_ibp_blend_8bit(ptr %dst, i32 %stride, ptr %tmp64, i32 %bw, i32 %bh, i32 0, i32 %z1_mi)
  br label %exit

chk_z2:
  br i1 %is_z2, label %do_z2, label %do_z3

do_z3:
  call void @avm_v15_dir_z3_core(ptr %dst, i32 %stride, ptr %left, i32 %tl, i32 %bw, i32 %bh, i32 %angle, i32 %use_idif, i32 %use_ief, i32 %hl, i32 %sm_l)
  br i1 %ibp_b, label %z3_ibp, label %exit

z3_ibp:
  %z3_a1 = sub i32 %angle, 180
  call void @avm_v15_dir_z1_core(ptr %tmp64, i32 64, ptr %above, i32 %tl, i32 %bw, i32 %bh, i32 %z3_a1, i32 %use_idif, i32 %use_ief, i32 %ht, i32 %sm_t)
  %z3_m00 = sub i32 %angle, 183
  %z3_m0  = ashr i32 %z3_m00, 3
  %z3_m1  = call i32 @llvm.smax.i32(i32 %z3_m0, i32 0)
  %z3_mi  = call i32 @llvm.smin.i32(i32 %z3_m1, i32 6)
  call void @avm_v15_ibp_blend_8bit(ptr %dst, i32 %stride, ptr %tmp64, i32 %bw, i32 %bh, i32 1, i32 %z3_mi)
  br label %exit

do_z2:
  %z2_wh = add i32 %bw, %bh
  %z2_ft = and i1 %ief_nz, %ht_nz
  br i1 %z2_ft, label %z2_get_st, label %z2_run_ft
z2_get_st:
  %z2_at = sub i32 %angle, 90
  %z2_st_v = call i32 @avm_v15_get_edge_filter_str(i32 %z2_wh, i32 %z2_at, i32 %sm_t)
  br label %z2_run_ft
z2_run_ft:
  %z2_st = phi i32 [ 0, %do_z2 ], [ %z2_st_v, %z2_get_st ]
  call void @avm_v15_filter_edge_8bit(ptr %filt_t, ptr %above, i32 %tl, i32 %bw, i32 %z2_st)
  %z2_fl = and i1 %ief_nz, %hl_nz
  br i1 %z2_fl, label %z2_get_sl, label %z2_run_fl
z2_get_sl:
  %z2_al = sub i32 180, %angle
  %z2_sl_v = call i32 @avm_v15_get_edge_filter_str(i32 %z2_wh, i32 %z2_al, i32 %sm_l)
  br label %z2_run_fl
z2_run_fl:
  %z2_sl = phi i32 [ 0, %z2_run_ft ], [ %z2_sl_v, %z2_get_sl ]
  call void @avm_v15_filter_edge_8bit(ptr %filt_l, ptr %left, i32 %tl, i32 %bh, i32 %z2_sl)
  %top_z2 = getelementptr inbounds i8, ptr %filt_t, i64 1
  %left_z2 = getelementptr inbounds i8, ptr %filt_l, i64 1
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
  %idif_z2 = icmp ne i32 %use_idif, 0
  %nm1_a = sub i32 %bw, 1
  %nm1_l = sub i32 %bh, 1
  br label %z2_y

z2_y:
  %z2y = phi i32 [ 0, %z2_run_fl ], [ %z2y_n, %z2_yl ]
  %z2y_done = icmp sge i32 %z2y, %bh
  br i1 %z2y_done, label %exit, label %z2_x

z2_x:
  %z2x = phi i32 [ 0, %z2_y ], [ %z2x_n, %z2_store ]
  %z2x_done = icmp sge i32 %z2x, %bw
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
  br i1 %idif_z2, label %z2_above_idif, label %z2_above_lin

z2_above_idif:
  %va_idif = call i32 @dr_idif_sample(ptr %top_z2, i32 %tl, i32 %nm1_a, i32 %bx2, i32 %sh2a_m)
  br label %z2_store

z2_above_lin:
  %sh2a_i = sub i32 32, %sh2a_m
  %is_tl_a = icmp eq i32 %bx2, -1
  %bx2_s = select i1 %is_tl_a, i32 0, i32 %bx2
  %bx2_64 = sext i32 %bx2_s to i64
  %pa20 = getelementptr inbounds i8, ptr %top_z2, i64 %bx2_64
  %a20_l = load i8, ptr %pa20, align 1
  %a20_z = zext i8 %a20_l to i32
  %a20 = select i1 %is_tl_a, i32 %tl, i32 %a20_z
  %bx2p1 = add i32 %bx2, 1
  %bx2p1_64 = sext i32 %bx2p1 to i64
  %pa21 = getelementptr inbounds i8, ptr %top_z2, i64 %bx2p1_64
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
  br i1 %idif_z2, label %z2_left_idif, label %z2_left_lin

z2_left_idif:
  %vl_idif = call i32 @dr_idif_sample(ptr %left_z2, i32 %tl, i32 %nm1_l, i32 %by2, i32 %sh2l_m)
  br label %z2_store

z2_left_lin:
  %sh2l_i = sub i32 32, %sh2l_m
  %is_tl_l = icmp eq i32 %by2, -1
  %by2_s = select i1 %is_tl_l, i32 0, i32 %by2
  %by2_64 = sext i32 %by2_s to i64
  %pl20 = getelementptr inbounds i8, ptr %left_z2, i64 %by2_64
  %l20_l = load i8, ptr %pl20, align 1
  %l20_z = zext i8 %l20_l to i32
  %l20 = select i1 %is_tl_l, i32 %tl, i32 %l20_z
  %by2p1 = add i32 %by2, 1
  %by2p1_64 = sext i32 %by2p1 to i64
  %pl21 = getelementptr inbounds i8, ptr %left_z2, i64 %by2p1_64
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
  %z2x_n = add nuw nsw i32 %z2x, 1
  br label %z2_x

z2_yl:
  %z2y_n = add nuw nsw i32 %z2y, 1
  br label %z2_y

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
  %dc_den = add i32 %bw, %bh
  %dc_raw = call i32 @avm_fast_div32_dc(i32 %sl_n, i32 %dc_den)
  %dc_bv  = call i32 @clamp_i32(i32 %dc_raw, i32 0, i32 255)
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
  br i1 %fyd, label %rect_dc_chk_ibp, label %df_x

rect_dc_chk_ibp:
  %rc_ibp_m = and i32 %mode_p, 131072
  %rc_ibp_b = icmp ne i32 %rc_ibp_m, 0
  br i1 %rc_ibp_b, label %rect_dc_ibp, label %exit

rect_dc_ibp:
  call void @avm_v15_dc_ibp_8bit(ptr %dst, i32 %stride, ptr %above, ptr %left, i32 %bw, i32 %bh, i32 %dc_v, i32 %ht, i32 %hl)
  br label %exit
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
  %bw_64   = sext i32 %bw to i64
  %bh_64   = sext i32 %bh to i64
  %par_p   = getelementptr inbounds i8, ptr %above, i64 %bw_64
  %pbl_p   = getelementptr inbounds i8, ptr %left, i64 %bh_64
  %ar8     = load i8, ptr %par_p, align 1
  %bl8     = load i8, ptr %pbl_p, align 1
  %ar32    = zext i8 %ar8 to i32
  %bl32    = zext i8 %bl8 to i32
  %bwl2    = call i32 @llvm.cttz.i32(i32 %bw, i1 true)
  %bhl2    = call i32 @llvm.cttz.i32(i32 %bh, i1 true)
  %rnd_v   = lshr i32 %bh, 1
  %rnd_h   = lshr i32 %bw, 1
  %n_pel   = mul i32 %bw, %bh
  %sc_ge64 = icmp sge i32 %n_pel, 64
  %sc_gt512 = icmp sgt i32 %n_pel, 512
  %sc_i0   = zext i1 %sc_ge64 to i32
  %sc_i1   = zext i1 %sc_gt512 to i32
  %sm_sc   = add i32 %sc_i0, %sc_i1
  %sm_base = shl i32 %sm_sc, 4
  %bwm1_s  = sub i32 %bw, 1
  %bhm1_s  = sub i32 %bh, 1
  br label %sm_y

sm_y:
  %sy = phi i32 [ 0, %do_smooth ], [ %sy_n, %sm_yl ]
  %syd = icmp sge i32 %sy, %bh
  br i1 %syd, label %exit, label %sm_yi

sm_yi:
  %sy_c   = call i32 @clamp_i32(i32 %sy, i32 0, i32 15)
  %wy_i   = add i32 %sm_base, %sy_c
  %wy_64  = zext i32 %wy_i to i64
  %pwy    = getelementptr inbounds [48 x i8], ptr @avm_v2_sm_weights, i64 0, i64 %wy_64
  %wy8    = load i8, ptr %pwy, align 1
  %wy     = zext i8 %wy8 to i32
  %off_v  = sub i32 %bhm1_s, %sy
  %sy64   = sext i32 %sy to i64
  %pl_s   = getelementptr inbounds i8, ptr %left, i64 %sy64
  %ly8    = load i8, ptr %pl_s, align 1
  %ly32   = zext i8 %ly8 to i32
  %diff_h = sub i32 %ly32, %ar32
  br label %sm_x

sm_x:
  %sx = phi i32 [ 0, %sm_yi ], [ %sx_n, %sm_xb ]
  %sxd = icmp sge i32 %sx, %bw
  br i1 %sxd, label %sm_yl, label %sm_xb

sm_xb:
  %sx_c   = call i32 @clamp_i32(i32 %sx, i32 0, i32 15)
  %wx_i   = add i32 %sm_base, %sx_c
  %wx_64  = zext i32 %wx_i to i64
  %pwx    = getelementptr inbounds [48 x i8], ptr @avm_v2_sm_weights, i64 0, i64 %wx_64
  %wx8    = load i8, ptr %pwx, align 1
  %wx     = zext i8 %wx8 to i32
  %off_h  = sub i32 %bwm1_s, %sx
  %sx64   = sext i32 %sx to i64
  %pa_s   = getelementptr inbounds i8, ptr %above, i64 %sx64
  %ax8    = load i8, ptr %pa_s, align 1
  %ax32   = zext i8 %ax8 to i32
  %dv0    = sub i32 %ax32, %bl32
  %mv0    = mul i32 %dv0, %off_v
  %mv1    = add i32 %mv0, %rnd_v
  %mv2    = ashr i32 %mv1, %bhl2
  %pv_0   = add i32 %bl32, %mv2
  %pv_d   = sub i32 %ax32, %pv_0
  %pv_m   = mul i32 %pv_d, %wy
  %pv_a   = add i32 %pv_m, 32
  %pv_s   = ashr i32 %pv_a, 6
  %pred_v = add i32 %pv_0, %pv_s
  %mh0    = mul i32 %diff_h, %off_h
  %mh1    = add i32 %mh0, %rnd_h
  %mh2    = ashr i32 %mh1, %bwl2
  %ph_0   = add i32 %ar32, %mh2
  %ph_d   = sub i32 %ly32, %ph_0
  %ph_m   = mul i32 %ph_d, %wx
  %ph_a   = add i32 %ph_m, 32
  %ph_s   = ashr i32 %ph_a, 6
  %pred_h = add i32 %ph_0, %ph_s
  %pbr0   = add i32 %pred_v, %pred_h
  %pbr1   = add i32 %pbr0, 1
  %pbr    = ashr i32 %pbr1, 1
  %sm_v0  = select i1 %is_sm10, i32 %pred_v, i32 %pred_h
  %sm_v   = select i1 %is_sm9, i32 %pbr, i32 %sm_v0
  %sm_8   = trunc i32 %sm_v to i8
  %so0_s  = mul i32 %sy, %stride
  %so_s   = add i32 %so0_s, %sx
  %so_s64 = sext i32 %so_s to i64
  %pds    = getelementptr inbounds i8, ptr %dst, i64 %so_s64
  store i8 %sm_8, ptr %pds, align 1
  %sx_n   = add i32 %sx, 1
  br label %sm_x

sm_yl:
  %sy_n = add i32 %sy, 1
  br label %sm_y

do_dir:
  %dir_ge1 = icmp sge i32 %mode, 1
  %dir_le8 = icmp sle i32 %mode, 8
  %is_dir_m = and i1 %dir_ge1, %dir_le8
  br i1 %is_dir_m, label %do_dir_wh, label %do_dir_fb
do_dir_wh:
  call void @avm_v15_dir_pred_wh_8bit(ptr %dst, i32 %stride, ptr %above, ptr %left, i32 %tl, i32 %bw, i32 %bh, i32 %mode_p, i32 %ht, i32 %hl)
  br label %exit
do_dir_fb:
  ; Non-DC/non-Smooth/non-Directional (PAETH_PRED=12): run exact max(bw,bh) intra predictor into tmp64 and copy top-left bw x bh
  %dir_wgt = icmp sgt i32 %bw, %bh
  %n_dir   = select i1 %dir_wgt, i32 %bw, i32 %bh
  call void @avm_v15_intra_pred_8bit(ptr %tmp64, i32 64, ptr %above, ptr %left, i32 %tl, i32 %n_dir, i32 %mode_p, i32 %ht, i32 %hl)
  br label %cp_y
cp_y:
  %cy = phi i32 [ 0, %do_dir_fb ], [ %cy_n, %cp_yl ]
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

; Fast SIMD vertical-edge filter choice (step == 1): 2x <8 x i8> loads, test1-only early exit!
define private i32 @avm_lpf_filt_choice_v(ptr %s, ptr %t,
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
  ; Load s[-4..+3] and t[-4..+3] in 2 vector loads!
  %sp_m4 = getelementptr inbounds i8, ptr %s, i64 -4
  %tp_m4 = getelementptr inbounds i8, ptr %t, i64 -4
  %vs8 = load <8 x i8>, ptr %sp_m4, align 1
  %vt8 = load <8 x i8>, ptr %tp_m4, align 1
  ; Compute ONLY sd[-2] and sd[1] before test1 early exit:
  ; lanes: 0=[-4], 1=[-3], 2=[-2], 3=[-1], 4=[0], 5=[1], 6=[2], 7=[3]
  %a1_8 = shufflevector <8 x i8> %vs8, <8 x i8> %vt8, <4 x i32> <i32 1, i32 4, i32 9, i32 12>
  %b1_8 = shufflevector <8 x i8> %vs8, <8 x i8> %vt8, <4 x i32> <i32 2, i32 5, i32 10, i32 13>
  %c1_8 = shufflevector <8 x i8> %vs8, <8 x i8> %vt8, <4 x i32> <i32 3, i32 6, i32 11, i32 14>
  %a1 = zext <4 x i8> %a1_8 to <4 x i16>
  %b1 = zext <4 x i8> %b1_8 to <4 x i16>
  %c1 = zext <4 x i8> %c1_8 to <4 x i16>
  %ac1 = add nsw <4 x i16> %a1, %c1
  %b1_2 = shl nsw <4 x i16> %b1, <i16 1, i16 1, i16 1, i16 1>
  %d1 = sub nsw <4 x i16> %ac1, %b1_2
  %ad1 = call <4 x i16> @llvm.abs.v4i16(<4 x i16> %d1, i1 false)
  %ad1_32 = zext <4 x i16> %ad1 to <4 x i32>
  %ds_m2 = extractelement <4 x i32> %ad1_32, i64 0
  %ds_p1 = extractelement <4 x i32> %ad1_32, i64 1
  %dt_m2 = extractelement <4 x i32> %ad1_32, i64 2
  %dt_p1 = extractelement <4 x i32> %ad1_32, i64 3
  %sdm2_0 = add nuw nsw i32 %ds_m2, %dt_m2
  %sdm2_1 = add nuw nsw i32 %sdm2_0, 1
  %sd_m2  = lshr i32 %sdm2_1, 1
  %sdp1_0 = add nuw nsw i32 %ds_p1, %dt_p1
  %sdp1_1 = add nuw nsw i32 %sdp1_0, 1
  %sd_p1  = lshr i32 %sdp1_1, 1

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
  ; Reuse vs8 & vt8 for sd[-1] (lanes 2,3,4) and sd[0] (lanes 3,4,5)
  %a2_8 = shufflevector <8 x i8> %vs8, <8 x i8> %vt8, <4 x i32> <i32 2, i32 3, i32 10, i32 11>
  %b2_8 = shufflevector <8 x i8> %vs8, <8 x i8> %vt8, <4 x i32> <i32 3, i32 4, i32 11, i32 12>
  %c2_8 = shufflevector <8 x i8> %vs8, <8 x i8> %vt8, <4 x i32> <i32 4, i32 5, i32 12, i32 13>
  %a2 = zext <4 x i8> %a2_8 to <4 x i16>
  %b2 = zext <4 x i8> %b2_8 to <4 x i16>
  %c2 = zext <4 x i8> %c2_8 to <4 x i16>
  %ac2 = add nsw <4 x i16> %a2, %c2
  %b2_2 = shl nsw <4 x i16> %b2, <i16 1, i16 1, i16 1, i16 1>
  %d2 = sub nsw <4 x i16> %ac2, %b2_2
  %ad2 = call <4 x i16> @llvm.abs.v4i16(<4 x i16> %d2, i1 false)
  %ad2_32 = zext <4 x i16> %ad2 to <4 x i32>
  %ds_m1 = extractelement <4 x i32> %ad2_32, i64 0
  %ds_0  = extractelement <4 x i32> %ad2_32, i64 1
  %dt_m1 = extractelement <4 x i32> %ad2_32, i64 2
  %dt_0  = extractelement <4 x i32> %ad2_32, i64 3
  %sdm1_0 = add nuw nsw i32 %ds_m1, %dt_m1
  %sdm1_1 = add nuw nsw i32 %sdm1_0, 1
  %sd_m1  = lshr i32 %sdm1_1, 1
  %sd0_0 = add nuw nsw i32 %ds_0, %dt_0
  %sd0_1 = add nuw nsw i32 %sd0_0, 1
  %sd_0  = lshr i32 %sd0_1, 1

  %sd_mid = add nuw nsw i32 %sd_m1, %sd_0
  %qt6 = shl i32 %q_thresh, 2
  %f2c = icmp sgt i32 %sd_mid, %qt6
  %f2_0 = or i1 %f2a, %f2b
  %f2 = or i1 %f2_0, %f2c
  br i1 %f2, label %ret1, label %test3

test3:
  %st3 = ashr i32 %side_thresh, 3
  %f3a = icmp sgt i32 %sd_m2, %st3
  %f3b = icmp sgt i32 %sd_p1, %st3
  %qt8 = mul i32 %q_thresh, 3
  %f3c = icmp sgt i32 %sd_mid, %qt8
  %st_x3 = mul i32 %side_thresh, 3
  %ed3 = ashr i32 %st_x3, 4

  ; Extract needed scalar pixels from vs8 / vt8 (zero extra loads!)
  %sm2_8 = extractelement <8 x i8> %vs8, i64 2
  %sm1_8 = extractelement <8 x i8> %vs8, i64 3
  %s0_8  = extractelement <8 x i8> %vs8, i64 4
  %sp1_8 = extractelement <8 x i8> %vs8, i64 5
  %tm2_8 = extractelement <8 x i8> %vt8, i64 2
  %tm1_8 = extractelement <8 x i8> %vt8, i64 3
  %t0_8  = extractelement <8 x i8> %vt8, i64 4
  %tp1_8 = extractelement <8 x i8> %vt8, i64 5
  %sm2 = zext i8 %sm2_8 to i32
  %sm1 = zext i8 %sm1_8 to i32
  %s0  = zext i8 %s0_8 to i32
  %sp1 = zext i8 %sp1_8 to i32
  %tm2 = zext i8 %tm2_8 to i32
  %tm1 = zext i8 %tm1_8 to i32
  %t0  = zext i8 %t0_8 to i32
  %tp1 = zext i8 %tp1_8 to i32

  %mn_gt2 = icmp sgt i32 %max_neg, 2
  br i1 %mn_gt2, label %t3_neg, label %t3_pos

t3_neg:
  %sm4_8 = extractelement <8 x i8> %vs8, i64 0
  %tm4_8 = extractelement <8 x i8> %vt8, i64 0
  %sm4 = zext i8 %sm4_8 to i32
  %tm4 = zext i8 %tm4_8 to i32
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
  %sp3_8 = extractelement <8 x i8> %vs8, i64 7
  %tp3_8 = extractelement <8 x i8> %vt8, i64 7
  %sp3 = zext i8 %sp3_8 to i32
  %tp3 = zext i8 %tp3_8 to i32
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
  %trans = shl i32 %sd_mid, 4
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
  %m_off = sub i32 %dm1_0, 1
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
  %spd = call i32 @lpf_ld(ptr %s, i32 %deff)
  %tpd = call i32 @lpf_ld(ptr %t, i32 %deff)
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

; Fast row-wise contiguous SIMD helper for vertical LPF (w in 1..8)
define private void @lpf_v_row_side(ptr %edge_ptr, i32 %dm2_s, i32 %w, i1 %is_pos) alwaysinline {
entry:
  %is0 = icmp eq i32 %dm2_s, 0
  br i1 %is0, label %done, label %chk_dir
chk_dir:
  br i1 %is_pos, label %pos, label %neg

neg:
  ; Negative side: pixels at edge_ptr[-w .. -1], multipliers [1, 2, ..., w], add
  %nw_64 = sext i32 %w to i64
  %n_neg = sub i64 0, %nw_64
  %n_base = getelementptr inbounds i8, ptr %edge_ptr, i64 %n_neg
  %nspl0 = insertelement <4 x i32> poison, i32 %dm2_s, i64 0
  %nspl = shufflevector <4 x i32> %nspl0, <4 x i32> poison, <4 x i32> zeroinitializer
  %n_is8 = icmp eq i32 %w, 8
  br i1 %n_is8, label %neg8, label %neg_chk6
neg8:
  %n8_0 = load <4 x i8>, ptr %n_base, align 1
  %n8_p1 = getelementptr inbounds i8, ptr %n_base, i64 4
  %n8_1 = load <4 x i8>, ptr %n8_p1, align 1
  %n8_m0 = mul nsw <4 x i32> %nspl, <i32 1, i32 2, i32 3, i32 4>
  %n8_m1 = mul nsw <4 x i32> %nspl, <i32 5, i32 6, i32 7, i32 8>
  %n8_a0 = add nsw <4 x i32> %n8_m0, <i32 1024, i32 1024, i32 1024, i32 1024>
  %n8_a1 = add nsw <4 x i32> %n8_m1, <i32 1024, i32 1024, i32 1024, i32 1024>
  %n8_d0 = ashr <4 x i32> %n8_a0, <i32 11, i32 11, i32 11, i32 11>
  %n8_d1 = ashr <4 x i32> %n8_a1, <i32 11, i32 11, i32 11, i32 11>
  %n8_v0 = zext <4 x i8> %n8_0 to <4 x i32>
  %n8_v1 = zext <4 x i8> %n8_1 to <4 x i32>
  %n8_s0 = add nsw <4 x i32> %n8_v0, %n8_d0
  %n8_s1 = add nsw <4 x i32> %n8_v1, %n8_d1
  %n8_c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %n8_s0, <4 x i32> zeroinitializer)
  %n8_c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %n8_c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %n8_c2 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %n8_s1, <4 x i32> zeroinitializer)
  %n8_c3 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %n8_c2, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %n8_o0 = trunc <4 x i32> %n8_c1 to <4 x i8>
  %n8_o1 = trunc <4 x i32> %n8_c3 to <4 x i8>
  store <4 x i8> %n8_o0, ptr %n_base, align 1
  store <4 x i8> %n8_o1, ptr %n8_p1, align 1
  ret void
neg_chk6:
  %n_is6 = icmp eq i32 %w, 6
  br i1 %n_is6, label %neg6, label %neg_chk4
neg6:
  %n6_0 = load <4 x i8>, ptr %n_base, align 1
  %n6_m0 = mul nsw <4 x i32> %nspl, <i32 1, i32 2, i32 3, i32 4>
  %n6_a0 = add nsw <4 x i32> %n6_m0, <i32 1024, i32 1024, i32 1024, i32 1024>
  %n6_d0 = ashr <4 x i32> %n6_a0, <i32 11, i32 11, i32 11, i32 11>
  %n6_v0 = zext <4 x i8> %n6_0 to <4 x i32>
  %n6_s0 = add nsw <4 x i32> %n6_v0, %n6_d0
  %n6_c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %n6_s0, <4 x i32> zeroinitializer)
  %n6_c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %n6_c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %n6_o0 = trunc <4 x i32> %n6_c1 to <4 x i8>
  store <4 x i8> %n6_o0, ptr %n_base, align 1
  %n6_p4 = getelementptr inbounds i8, ptr %n_base, i64 4
  %n6_p5 = getelementptr inbounds i8, ptr %n_base, i64 5
  %n6_b4 = load i8, ptr %n6_p4, align 1
  %n6_b5 = load i8, ptr %n6_p5, align 1
  %n6_k4 = mul nsw i32 %dm2_s, 5
  %n6_k5 = mul nsw i32 %dm2_s, 6
  %n6_d4 = ashr i32 %n6_k4, 11
  %n6_r4a = add nsw i32 %n6_k4, 1024
  %n6_r4 = ashr i32 %n6_r4a, 11
  %n6_r5a = add nsw i32 %n6_k5, 1024
  %n6_r5 = ashr i32 %n6_r5a, 11
  %n6_z4 = zext i8 %n6_b4 to i32
  %n6_z5 = zext i8 %n6_b5 to i32
  %n6_u4 = add nsw i32 %n6_z4, %n6_r4
  %n6_u5 = add nsw i32 %n6_z5, %n6_r5
  %n6_q4 = call i32 @clamp_i32(i32 %n6_u4, i32 0, i32 255)
  %n6_q5 = call i32 @clamp_i32(i32 %n6_u5, i32 0, i32 255)
  %n6_t4 = trunc i32 %n6_q4 to i8
  %n6_t5 = trunc i32 %n6_q5 to i8
  store i8 %n6_t4, ptr %n6_p4, align 1
  store i8 %n6_t5, ptr %n6_p5, align 1
  ret void
neg_chk4:
  %n_is4 = icmp eq i32 %w, 4
  br i1 %n_is4, label %neg4, label %neg_sc
neg4:
  %n4_0 = load <4 x i8>, ptr %n_base, align 1
  %n4_m0 = mul nsw <4 x i32> %nspl, <i32 1, i32 2, i32 3, i32 4>
  %n4_a0 = add nsw <4 x i32> %n4_m0, <i32 1024, i32 1024, i32 1024, i32 1024>
  %n4_d0 = ashr <4 x i32> %n4_a0, <i32 11, i32 11, i32 11, i32 11>
  %n4_v0 = zext <4 x i8> %n4_0 to <4 x i32>
  %n4_s0 = add nsw <4 x i32> %n4_v0, %n4_d0
  %n4_c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %n4_s0, <4 x i32> zeroinitializer)
  %n4_c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %n4_c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %n4_o0 = trunc <4 x i32> %n4_c1 to <4 x i8>
  store <4 x i8> %n4_o0, ptr %n_base, align 1
  ret void
neg_sc:
  %ns_i = phi i32 [ 0, %neg_chk4 ], [ %ns_in, %neg_sc ]
  %ns_k = add nuw nsw i32 %ns_i, 1
  %ns_m = mul nsw i32 %dm2_s, %ns_k
  %ns_a = add nsw i32 %ns_m, 1024
  %ns_d = ashr i32 %ns_a, 11
  %ns_i64 = zext i32 %ns_i to i64
  %ns_p = getelementptr inbounds i8, ptr %n_base, i64 %ns_i64
  %ns_b = load i8, ptr %ns_p, align 1
  %ns_v = zext i8 %ns_b to i32
  %ns_s = add nsw i32 %ns_v, %ns_d
  %ns_c = call i32 @clamp_i32(i32 %ns_s, i32 0, i32 255)
  %ns_o = trunc i32 %ns_c to i8
  store i8 %ns_o, ptr %ns_p, align 1
  %ns_in = add nuw nsw i32 %ns_i, 1
  %ns_dn = icmp sge i32 %ns_in, %w
  br i1 %ns_dn, label %done, label %neg_sc

pos:
  ; Positive side: pixels at edge_ptr[0 .. w-1], multipliers [w, w-1, ..., 1], sub
  %pspl0 = insertelement <4 x i32> poison, i32 %dm2_s, i64 0
  %pspl = shufflevector <4 x i32> %pspl0, <4 x i32> poison, <4 x i32> zeroinitializer
  %p_is8 = icmp eq i32 %w, 8
  br i1 %p_is8, label %pos8, label %pos_chk6
pos8:
  %p8_0 = load <4 x i8>, ptr %edge_ptr, align 1
  %p8_p1 = getelementptr inbounds i8, ptr %edge_ptr, i64 4
  %p8_1 = load <4 x i8>, ptr %p8_p1, align 1
  %p8_m0 = mul nsw <4 x i32> %pspl, <i32 8, i32 7, i32 6, i32 5>
  %p8_m1 = mul nsw <4 x i32> %pspl, <i32 4, i32 3, i32 2, i32 1>
  %p8_a0 = add nsw <4 x i32> %p8_m0, <i32 1024, i32 1024, i32 1024, i32 1024>
  %p8_a1 = add nsw <4 x i32> %p8_m1, <i32 1024, i32 1024, i32 1024, i32 1024>
  %p8_d0 = ashr <4 x i32> %p8_a0, <i32 11, i32 11, i32 11, i32 11>
  %p8_d1 = ashr <4 x i32> %p8_a1, <i32 11, i32 11, i32 11, i32 11>
  %p8_v0 = zext <4 x i8> %p8_0 to <4 x i32>
  %p8_v1 = zext <4 x i8> %p8_1 to <4 x i32>
  %p8_s0 = sub nsw <4 x i32> %p8_v0, %p8_d0
  %p8_s1 = sub nsw <4 x i32> %p8_v1, %p8_d1
  %p8_c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %p8_s0, <4 x i32> zeroinitializer)
  %p8_c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %p8_c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %p8_c2 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %p8_s1, <4 x i32> zeroinitializer)
  %p8_c3 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %p8_c2, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %p8_o0 = trunc <4 x i32> %p8_c1 to <4 x i8>
  %p8_o1 = trunc <4 x i32> %p8_c3 to <4 x i8>
  store <4 x i8> %p8_o0, ptr %edge_ptr, align 1
  store <4 x i8> %p8_o1, ptr %p8_p1, align 1
  ret void
pos_chk6:
  %p_is6 = icmp eq i32 %w, 6
  br i1 %p_is6, label %pos6, label %pos_chk4
pos6:
  %p6_0 = load <4 x i8>, ptr %edge_ptr, align 1
  %p6_m0 = mul nsw <4 x i32> %pspl, <i32 6, i32 5, i32 4, i32 3>
  %p6_a0 = add nsw <4 x i32> %p6_m0, <i32 1024, i32 1024, i32 1024, i32 1024>
  %p6_d0 = ashr <4 x i32> %p6_a0, <i32 11, i32 11, i32 11, i32 11>
  %p6_v0 = zext <4 x i8> %p6_0 to <4 x i32>
  %p6_s0 = sub nsw <4 x i32> %p6_v0, %p6_d0
  %p6_c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %p6_s0, <4 x i32> zeroinitializer)
  %p6_c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %p6_c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %p6_o0 = trunc <4 x i32> %p6_c1 to <4 x i8>
  store <4 x i8> %p6_o0, ptr %edge_ptr, align 1
  %p6_p4 = getelementptr inbounds i8, ptr %edge_ptr, i64 4
  %p6_p5 = getelementptr inbounds i8, ptr %edge_ptr, i64 5
  %p6_b4 = load i8, ptr %p6_p4, align 1
  %p6_b5 = load i8, ptr %p6_p5, align 1
  %p6_k4 = shl nsw i32 %dm2_s, 1
  %p6_r4a = add nsw i32 %p6_k4, 1024
  %p6_r4 = ashr i32 %p6_r4a, 11
  %p6_r5a = add nsw i32 %dm2_s, 1024
  %p6_r5 = ashr i32 %p6_r5a, 11
  %p6_z4 = zext i8 %p6_b4 to i32
  %p6_z5 = zext i8 %p6_b5 to i32
  %p6_u4 = sub nsw i32 %p6_z4, %p6_r4
  %p6_u5 = sub nsw i32 %p6_z5, %p6_r5
  %p6_q4 = call i32 @clamp_i32(i32 %p6_u4, i32 0, i32 255)
  %p6_q5 = call i32 @clamp_i32(i32 %p6_u5, i32 0, i32 255)
  %p6_t4 = trunc i32 %p6_q4 to i8
  %p6_t5 = trunc i32 %p6_q5 to i8
  store i8 %p6_t4, ptr %p6_p4, align 1
  store i8 %p6_t5, ptr %p6_p5, align 1
  ret void
pos_chk4:
  %p_is4 = icmp eq i32 %w, 4
  br i1 %p_is4, label %pos4, label %pos_sc
pos4:
  %p4_0 = load <4 x i8>, ptr %edge_ptr, align 1
  %p4_m0 = mul nsw <4 x i32> %pspl, <i32 4, i32 3, i32 2, i32 1>
  %p4_a0 = add nsw <4 x i32> %p4_m0, <i32 1024, i32 1024, i32 1024, i32 1024>
  %p4_d0 = ashr <4 x i32> %p4_a0, <i32 11, i32 11, i32 11, i32 11>
  %p4_v0 = zext <4 x i8> %p4_0 to <4 x i32>
  %p4_s0 = sub nsw <4 x i32> %p4_v0, %p4_d0
  %p4_c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %p4_s0, <4 x i32> zeroinitializer)
  %p4_c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %p4_c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %p4_o0 = trunc <4 x i32> %p4_c1 to <4 x i8>
  store <4 x i8> %p4_o0, ptr %edge_ptr, align 1
  ret void
pos_sc:
  %ps_i = phi i32 [ 0, %pos_chk4 ], [ %ps_in, %pos_sc ]
  %ps_k = sub nsw i32 %w, %ps_i
  %ps_m = mul nsw i32 %dm2_s, %ps_k
  %ps_a = add nsw i32 %ps_m, 1024
  %ps_d = ashr i32 %ps_a, 11
  %ps_i64 = zext i32 %ps_i to i64
  %ps_p = getelementptr inbounds i8, ptr %edge_ptr, i64 %ps_i64
  %ps_b = load i8, ptr %ps_p, align 1
  %ps_v = zext i8 %ps_b to i32
  %ps_s = sub nsw i32 %ps_v, %ps_d
  %ps_c = call i32 @clamp_i32(i32 %ps_s, i32 0, i32 255)
  %ps_o = trunc i32 %ps_c to i8
  store i8 %ps_o, ptr %ps_p, align 1
  %ps_in = add nuw nsw i32 %ps_i, 1
  %ps_dn = icmp sge i32 %ps_in, %w
  br i1 %ps_dn, label %done, label %pos_sc

done:
  ret void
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
  %is_v_fc = icmp eq i32 %step, 1
  br i1 %is_v_fc, label %fc_v, label %fc_g
fc_v:
  %flt_v = call i32 @avm_lpf_filt_choice_v(ptr %s0, ptr %t_ptr,
                                           i32 %filt_w_neg, i32 %filt_w_pos,
                                           i32 %q_thresh, i32 %side_thresh)
  br label %fc_join
fc_g:
  %flt_g = call i32 @avm_lpf_filt_choice(ptr %s0, ptr %t_ptr, i32 %step,
                                         i32 %filt_w_neg, i32 %filt_w_pos,
                                         i32 %q_thresh, i32 %side_thresh)
  br label %fc_join
fc_join:
  %flt = phi i32 [ %flt_v, %fc_v ], [ %flt_g, %fc_g ]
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
  %is_h_edge = icmp eq i32 %line_stride, 1
  br i1 %is_h_edge, label %horz_simd, label %chk_v_simd

chk_v_simd:
  %is_v_step1 = icmp eq i32 %step, 1
  br i1 %is_v_step1, label %vert_simd, label %line_loop

; Fast <4 x i32> SIMD path for vertical edges (step == 1, 4x4 byte transpose!)
vert_simd:
  %ls64 = sext i32 %line_stride to i64
  %ls2 = shl i64 %ls64, 1
  %ls3 = add i64 %ls2, %ls64
  %vr0p = getelementptr inbounds i8, ptr %s0, i64 -2
  %vr1p = getelementptr inbounds i8, ptr %vr0p, i64 %ls64
  %vr2p = getelementptr inbounds i8, ptr %vr0p, i64 %ls2
  %vr3p = getelementptr inbounds i8, ptr %vr0p, i64 %ls3
  %vr0 = load <4 x i8>, ptr %vr0p, align 1
  %vr1 = load <4 x i8>, ptr %vr1p, align 1
  %vr2 = load <4 x i8>, ptr %vr2p, align 1
  %vr3 = load <4 x i8>, ptr %vr3p, align 1
  %vr01 = shufflevector <4 x i8> %vr0, <4 x i8> %vr1, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  %vr23 = shufflevector <4 x i8> %vr2, <4 x i8> %vr3, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  %vtm2_8 = shufflevector <8 x i8> %vr01, <8 x i8> %vr23, <4 x i32> <i32 0, i32 1, i32 8, i32 9>
  %vtm1_8 = shufflevector <8 x i8> %vr01, <8 x i8> %vr23, <4 x i32> <i32 2, i32 3, i32 10, i32 11>
  %vt0_8  = shufflevector <8 x i8> %vr01, <8 x i8> %vr23, <4 x i32> <i32 4, i32 5, i32 12, i32 13>
  %vtp1_8 = shufflevector <8 x i8> %vr01, <8 x i8> %vr23, <4 x i32> <i32 6, i32 7, i32 14, i32 15>
  %vtm2 = zext <4 x i8> %vtm2_8 to <4 x i32>
  %vtm1 = zext <4 x i8> %vtm1_8 to <4 x i32>
  %vt0  = zext <4 x i8> %vt0_8 to <4 x i32>
  %vtp1 = zext <4 x i8> %vtp1_8 to <4 x i32>
  %vd0 = sub nsw <4 x i32> %vt0, %vtm1
  %vd1 = mul nsw <4 x i32> %vd0, <i32 3, i32 3, i32 3, i32 3>
  %vd2 = sub nsw <4 x i32> %vtp1, %vtm2
  %vd3 = sub nsw <4 x i32> %vd1, %vd2
  %vd4 = shl nsw <4 x i32> %vd3, <i32 2, i32 2, i32 2, i32 2>
  %vvnqc_i = insertelement <4 x i32> poison, i32 %nqclamp, i64 0
  %vvnqc = shufflevector <4 x i32> %vvnqc_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vvqc_i = insertelement <4 x i32> poison, i32 %qclamp, i64 0
  %vvqc = shufflevector <4 x i32> %vvqc_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vdm0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %vd4, <4 x i32> %vvnqc)
  %vdm2 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %vdm0, <4 x i32> %vvqc)
  %vdm_i128 = bitcast <4 x i32> %vdm2 to i128
  %vdm_zero = icmp eq i128 %vdm_i128, 0
  br i1 %vdm_zero, label %exit, label %vert_simd_go
vert_simd_go:
  %vvmn_i = insertelement <4 x i32> poison, i32 %mult_n, i64 0
  %vvmn = shufflevector <4 x i32> %vvmn_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vvmp_i = insertelement <4 x i32> poison, i32 %mult_p, i64 0
  %vvmp = shufflevector <4 x i32> %vvmp_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vdm2_n = mul nsw <4 x i32> %vdm2, %vvmn
  %vdm2_p = mul nsw <4 x i32> %vdm2, %vvmp
  %v_w1 = icmp eq i32 %w_neg, 1
  %v_f1 = icmp eq i32 %flt, 1
  %v_11 = and i1 %v_w1, %v_f1
  br i1 %v_11, label %v_do_11, label %v_chk_22
v_chk_22:
  %v_w2 = icmp eq i32 %w_neg, 2
  %v_f2 = icmp eq i32 %flt, 2
  %v_22 = and i1 %v_w2, %v_f2
  br i1 %v_22, label %v_do_22, label %v_gen_init

; Row-wise contiguous SIMD vertical loop for any (w_neg, flt) in 1..8 (step == 1)!
v_gen_init:
  %vs0_1 = getelementptr inbounds i8, ptr %s0, i64 %ls64
  %vs0_2 = getelementptr inbounds i8, ptr %s0, i64 %ls2
  %vs0_3 = getelementptr inbounds i8, ptr %s0, i64 %ls3
  %vdn0 = extractelement <4 x i32> %vdm2_n, i64 0
  %vdn1 = extractelement <4 x i32> %vdm2_n, i64 1
  %vdn2 = extractelement <4 x i32> %vdm2_n, i64 2
  %vdn3 = extractelement <4 x i32> %vdm2_n, i64 3
  %vdp0 = extractelement <4 x i32> %vdm2_p, i64 0
  %vdp1 = extractelement <4 x i32> %vdm2_p, i64 1
  %vdp2 = extractelement <4 x i32> %vdm2_p, i64 2
  %vdp3 = extractelement <4 x i32> %vdm2_p, i64 3
  call void @lpf_v_row_side(ptr %s0,    i32 %vdn0, i32 %w_neg, i1 false)
  call void @lpf_v_row_side(ptr %s0,    i32 %vdp0, i32 %flt,   i1 true)
  call void @lpf_v_row_side(ptr %vs0_1, i32 %vdn1, i32 %w_neg, i1 false)
  call void @lpf_v_row_side(ptr %vs0_1, i32 %vdp1, i32 %flt,   i1 true)
  call void @lpf_v_row_side(ptr %vs0_2, i32 %vdn2, i32 %w_neg, i1 false)
  call void @lpf_v_row_side(ptr %vs0_2, i32 %vdp2, i32 %flt,   i1 true)
  call void @lpf_v_row_side(ptr %vs0_3, i32 %vdn3, i32 %w_neg, i1 false)
  call void @lpf_v_row_side(ptr %vs0_3, i32 %vdp3, i32 %flt,   i1 true)
  ret void

v_do_11:
  %v1n1 = add nsw <4 x i32> %vdm2_n, <i32 1024, i32 1024, i32 1024, i32 1024>
  %v1n2 = ashr <4 x i32> %v1n1, <i32 11, i32 11, i32 11, i32 11>
  %v1p1 = add nsw <4 x i32> %vdm2_p, <i32 1024, i32 1024, i32 1024, i32 1024>
  %v1p2 = ashr <4 x i32> %v1p1, <i32 11, i32 11, i32 11, i32 11>
  %v1_m1 = add nsw <4 x i32> %vtm1, %v1n2
  %v1_q0 = sub nsw <4 x i32> %vt0, %v1p2
  %v1_m1c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %v1_m1, <4 x i32> zeroinitializer)
  %v1_m1c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %v1_m1c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %v1_q0c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %v1_q0, <4 x i32> zeroinitializer)
  %v1_q0c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %v1_q0c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %v1_m1_8 = trunc <4 x i32> %v1_m1c1 to <4 x i8>
  %v1_q0_8 = trunc <4 x i32> %v1_q0c1 to <4 x i8>
  %v1_pairs = shufflevector <4 x i8> %v1_m1_8, <4 x i8> %v1_q0_8, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  %v1_p16 = bitcast <8 x i8> %v1_pairs to <4 x i16>
  %v1_w0 = extractelement <4 x i16> %v1_p16, i64 0
  %v1_w1 = extractelement <4 x i16> %v1_p16, i64 1
  %v1_w2 = extractelement <4 x i16> %v1_p16, i64 2
  %v1_w3 = extractelement <4 x i16> %v1_p16, i64 3
  %v1_d0 = getelementptr inbounds i8, ptr %s0, i64 -1
  %v1_d1 = getelementptr inbounds i8, ptr %v1_d0, i64 %ls64
  %v1_d2 = getelementptr inbounds i8, ptr %v1_d0, i64 %ls2
  %v1_d3 = getelementptr inbounds i8, ptr %v1_d0, i64 %ls3
  store i16 %v1_w0, ptr %v1_d0, align 1
  store i16 %v1_w1, ptr %v1_d1, align 1
  store i16 %v1_w2, ptr %v1_d2, align 1
  store i16 %v1_w3, ptr %v1_d3, align 1
  ret void

v_do_22:
  %v2_n2 = shl nsw <4 x i32> %vdm2_n, <i32 1, i32 1, i32 1, i32 1>
  %v2_p2 = shl nsw <4 x i32> %vdm2_p, <i32 1, i32 1, i32 1, i32 1>
  %v2_an0 = add nsw <4 x i32> %v2_n2, <i32 1024, i32 1024, i32 1024, i32 1024>
  %v2_an1 = add nsw <4 x i32> %vdm2_n, <i32 1024, i32 1024, i32 1024, i32 1024>
  %v2_ap0 = add nsw <4 x i32> %v2_p2, <i32 1024, i32 1024, i32 1024, i32 1024>
  %v2_ap1 = add nsw <4 x i32> %vdm2_p, <i32 1024, i32 1024, i32 1024, i32 1024>
  %v2_dn0 = ashr <4 x i32> %v2_an0, <i32 11, i32 11, i32 11, i32 11>
  %v2_dn1 = ashr <4 x i32> %v2_an1, <i32 11, i32 11, i32 11, i32 11>
  %v2_dp0 = ashr <4 x i32> %v2_ap0, <i32 11, i32 11, i32 11, i32 11>
  %v2_dp1 = ashr <4 x i32> %v2_ap1, <i32 11, i32 11, i32 11, i32 11>
  %v2_m2 = add nsw <4 x i32> %vtm2, %v2_dn1
  %v2_m1 = add nsw <4 x i32> %vtm1, %v2_dn0
  %v2_q0 = sub nsw <4 x i32> %vt0,  %v2_dp0
  %v2_q1 = sub nsw <4 x i32> %vtp1, %v2_dp1
  %v2_m2c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %v2_m2, <4 x i32> zeroinitializer)
  %v2_m2c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %v2_m2c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %v2_m1c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %v2_m1, <4 x i32> zeroinitializer)
  %v2_m1c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %v2_m1c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %v2_q0c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %v2_q0, <4 x i32> zeroinitializer)
  %v2_q0c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %v2_q0c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %v2_q1c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %v2_q1, <4 x i32> zeroinitializer)
  %v2_q1c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %v2_q1c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %v2_m2_8 = trunc <4 x i32> %v2_m2c1 to <4 x i8>
  %v2_m1_8 = trunc <4 x i32> %v2_m1c1 to <4 x i8>
  %v2_q0_8 = trunc <4 x i32> %v2_q0c1 to <4 x i8>
  %v2_q1_8 = trunc <4 x i32> %v2_q1c1 to <4 x i8>
  %v2_lo = shufflevector <4 x i8> %v2_m2_8, <4 x i8> %v2_m1_8, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  %v2_hi = shufflevector <4 x i8> %v2_q0_8, <4 x i8> %v2_q1_8, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  %v2_lo16 = bitcast <8 x i8> %v2_lo to <4 x i16>
  %v2_hi16 = bitcast <8 x i8> %v2_hi to <4 x i16>
  %v2_rows = shufflevector <4 x i16> %v2_lo16, <4 x i16> %v2_hi16, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  %v2_r32 = bitcast <8 x i16> %v2_rows to <4 x i32>
  %v2_w0 = extractelement <4 x i32> %v2_r32, i64 0
  %v2_w1 = extractelement <4 x i32> %v2_r32, i64 1
  %v2_w2 = extractelement <4 x i32> %v2_r32, i64 2
  %v2_w3 = extractelement <4 x i32> %v2_r32, i64 3
  store i32 %v2_w0, ptr %vr0p, align 1
  store i32 %v2_w1, ptr %vr1p, align 1
  store i32 %v2_w2, ptr %vr2p, align 1
  store i32 %v2_w3, ptr %vr3p, align 1
  ret void

; Fast <4 x i32> SIMD path for horizontal edges (line_stride == 1 -> 4 contiguous pixels per row!)
horz_simd:
  %m1_64 = sext i32 %m1 to i64
  %m2_64 = sext i32 %m2 to i64
  %st_64 = sext i32 %step to i64
  %pm2 = getelementptr inbounds i8, ptr %s0, i64 %m2_64
  %pm1 = getelementptr inbounds i8, ptr %s0, i64 %m1_64
  %hpp1_p = getelementptr inbounds i8, ptr %s0, i64 %st_64
  %vm2_8 = load <4 x i8>, ptr %pm2, align 1
  %vm1_8 = load <4 x i8>, ptr %pm1, align 1
  %v0_8  = load <4 x i8>, ptr %s0, align 1
  %vp1_8 = load <4 x i8>, ptr %hpp1_p, align 1
  %vm2_v = zext <4 x i8> %vm2_8 to <4 x i32>
  %vm1_v = zext <4 x i8> %vm1_8 to <4 x i32>
  %v0_v  = zext <4 x i8> %v0_8 to <4 x i32>
  %vp1_v = zext <4 x i8> %vp1_8 to <4 x i32>
  %hd0 = sub nsw <4 x i32> %v0_v, %vm1_v
  %hd1 = mul nsw <4 x i32> %hd0, <i32 3, i32 3, i32 3, i32 3>
  %hd2 = sub nsw <4 x i32> %vp1_v, %vm2_v
  %hd3 = sub nsw <4 x i32> %hd1, %hd2
  %hd4 = shl nsw <4 x i32> %hd3, <i32 2, i32 2, i32 2, i32 2>
  %vnqc_i = insertelement <4 x i32> poison, i32 %nqclamp, i64 0
  %vnqc = shufflevector <4 x i32> %vnqc_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vqc_i = insertelement <4 x i32> poison, i32 %qclamp, i64 0
  %vqc = shufflevector <4 x i32> %vqc_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %hdm0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %hd4, <4 x i32> %vnqc)
  %hdm2 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %hdm0, <4 x i32> %vqc)
  %hdm_i128 = bitcast <4 x i32> %hdm2 to i128
  %hdm_zero = icmp eq i128 %hdm_i128, 0
  br i1 %hdm_zero, label %exit, label %horz_simd_go
horz_simd_go:
  %vmn_i = insertelement <4 x i32> poison, i32 %mult_n, i64 0
  %vmn = shufflevector <4 x i32> %vmn_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vmp_i = insertelement <4 x i32> poison, i32 %mult_p, i64 0
  %vmp = shufflevector <4 x i32> %vmp_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %hdm2_n = mul nsw <4 x i32> %hdm2, %vmn
  %hdm2_p = mul nsw <4 x i32> %hdm2, %vmp
  %h_eq1n = icmp eq i32 %w_neg, 1
  %h_eq1p = icmp eq i32 %flt, 1
  %h_is11 = and i1 %h_eq1n, %h_eq1p
  br i1 %h_is11, label %h_do_11, label %h_chk_22
h_chk_22:
  %h_eq2n = icmp eq i32 %w_neg, 2
  %h_eq2p = icmp eq i32 %flt, 2
  %h_is22 = and i1 %h_eq2n, %h_eq2p
  br i1 %h_is22, label %h_do_22, label %hneg_loop

h_do_11:
  %h1_an = add nsw <4 x i32> %hdm2_n, <i32 1024, i32 1024, i32 1024, i32 1024>
  %h1_ap = add nsw <4 x i32> %hdm2_p, <i32 1024, i32 1024, i32 1024, i32 1024>
  %h1_dn = ashr <4 x i32> %h1_an, <i32 11, i32 11, i32 11, i32 11>
  %h1_dp = ashr <4 x i32> %h1_ap, <i32 11, i32 11, i32 11, i32 11>
  %h1_m1 = add nsw <4 x i32> %vm1_v, %h1_dn
  %h1_q0 = sub nsw <4 x i32> %v0_v,  %h1_dp
  %h1_m1c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %h1_m1, <4 x i32> zeroinitializer)
  %h1_m1c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %h1_m1c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %h1_q0c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %h1_q0, <4 x i32> zeroinitializer)
  %h1_q0c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %h1_q0c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %h1_m1_8 = trunc <4 x i32> %h1_m1c1 to <4 x i8>
  %h1_q0_8 = trunc <4 x i32> %h1_q0c1 to <4 x i8>
  store <4 x i8> %h1_m1_8, ptr %pm1, align 1
  store <4 x i8> %h1_q0_8, ptr %s0, align 1
  ret void

h_do_22:
  %h2_n2 = shl nsw <4 x i32> %hdm2_n, <i32 1, i32 1, i32 1, i32 1>
  %h2_p2 = shl nsw <4 x i32> %hdm2_p, <i32 1, i32 1, i32 1, i32 1>
  %h2_an0 = add nsw <4 x i32> %h2_n2, <i32 1024, i32 1024, i32 1024, i32 1024>
  %h2_an1 = add nsw <4 x i32> %hdm2_n, <i32 1024, i32 1024, i32 1024, i32 1024>
  %h2_ap0 = add nsw <4 x i32> %h2_p2, <i32 1024, i32 1024, i32 1024, i32 1024>
  %h2_ap1 = add nsw <4 x i32> %hdm2_p, <i32 1024, i32 1024, i32 1024, i32 1024>
  %h2_dn0 = ashr <4 x i32> %h2_an0, <i32 11, i32 11, i32 11, i32 11>
  %h2_dn1 = ashr <4 x i32> %h2_an1, <i32 11, i32 11, i32 11, i32 11>
  %h2_dp0 = ashr <4 x i32> %h2_ap0, <i32 11, i32 11, i32 11, i32 11>
  %h2_dp1 = ashr <4 x i32> %h2_ap1, <i32 11, i32 11, i32 11, i32 11>
  %h2_m2 = add nsw <4 x i32> %vm2_v, %h2_dn1
  %h2_m1 = add nsw <4 x i32> %vm1_v, %h2_dn0
  %h2_q0 = sub nsw <4 x i32> %v0_v,  %h2_dp0
  %h2_q1 = sub nsw <4 x i32> %vp1_v, %h2_dp1
  %h2_m2c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %h2_m2, <4 x i32> zeroinitializer)
  %h2_m2c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %h2_m2c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %h2_m1c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %h2_m1, <4 x i32> zeroinitializer)
  %h2_m1c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %h2_m1c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %h2_q0c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %h2_q0, <4 x i32> zeroinitializer)
  %h2_q0c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %h2_q0c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %h2_q1c0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %h2_q1, <4 x i32> zeroinitializer)
  %h2_q1c1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %h2_q1c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %h2_m2_8 = trunc <4 x i32> %h2_m2c1 to <4 x i8>
  %h2_m1_8 = trunc <4 x i32> %h2_m1c1 to <4 x i8>
  %h2_q0_8 = trunc <4 x i32> %h2_q0c1 to <4 x i8>
  %h2_q1_8 = trunc <4 x i32> %h2_q1c1 to <4 x i8>
  store <4 x i8> %h2_m2_8, ptr %pm2, align 1
  store <4 x i8> %h2_m1_8, ptr %pm1, align 1
  store <4 x i8> %h2_q0_8, ptr %s0, align 1
  store <4 x i8> %h2_q1_8, ptr %hpp1_p, align 1
  ret void

hneg_loop:
  %hni = phi i32 [ 0, %h_chk_22 ], [ %hni_n, %hneg_loop ]
  %hnk = sub i32 %w_neg, %hni
  %vhnk_i = insertelement <4 x i32> poison, i32 %hnk, i64 0
  %vhnk = shufflevector <4 x i32> %vhnk_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %hnp0 = mul nsw <4 x i32> %hdm2_n, %vhnk
  %hnp1 = add nsw <4 x i32> %hnp0, <i32 1024, i32 1024, i32 1024, i32 1024>
  %hnp2 = ashr <4 x i32> %hnp1, <i32 11, i32 11, i32 11, i32 11>
  %hnio0 = sub i32 -1, %hni
  %hnio = mul i32 %hnio0, %step
  %hnio64 = sext i32 %hnio to i64
  %hpns = getelementptr inbounds i8, ptr %s0, i64 %hnio64
  %hnv8 = load <4 x i8>, ptr %hpns, align 1
  %hnv = zext <4 x i8> %hnv8 to <4 x i32>
  %hnvs = add nsw <4 x i32> %hnv, %hnp2
  %hnc0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %hnvs, <4 x i32> zeroinitializer)
  %hnc1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %hnc0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %hno = trunc <4 x i32> %hnc1 to <4 x i8>
  store <4 x i8> %hno, ptr %hpns, align 1
  %hni_n = add nuw nsw i32 %hni, 1
  %hnd = icmp sge i32 %hni_n, %w_neg
  br i1 %hnd, label %hpos_loop, label %hneg_loop

hpos_loop:
  %hpi = phi i32 [ 0, %hneg_loop ], [ %hpi_n, %hpos_loop ]
  %hpk = sub i32 %flt, %hpi
  %vhpk_i = insertelement <4 x i32> poison, i32 %hpk, i64 0
  %vhpk = shufflevector <4 x i32> %vhpk_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %hpp0 = mul nsw <4 x i32> %hdm2_p, %vhpk
  %hpp1 = add nsw <4 x i32> %hpp0, <i32 1024, i32 1024, i32 1024, i32 1024>
  %hpp2 = ashr <4 x i32> %hpp1, <i32 11, i32 11, i32 11, i32 11>
  %hpio = mul i32 %hpi, %step
  %hpio64 = sext i32 %hpio to i64
  %hpps = getelementptr inbounds i8, ptr %s0, i64 %hpio64
  %hpv8 = load <4 x i8>, ptr %hpps, align 1
  %hpv = zext <4 x i8> %hpv8 to <4 x i32>
  %hpvs = sub nsw <4 x i32> %hpv, %hpp2
  %hpc0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %hpvs, <4 x i32> zeroinitializer)
  %hpc1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %hpc0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %hpo = trunc <4 x i32> %hpc1 to <4 x i8>
  store <4 x i8> %hpo, ptr %hpps, align 1
  %hpi_n = add nuw nsw i32 %hpi, 1
  %hpd = icmp sge i32 %hpi_n, %flt
  br i1 %hpd, label %exit, label %hpos_loop

line_loop:
  %li = phi i32 [ 0, %chk_v_simd ], [ %li_n, %line_latch ]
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

; Exact AV2 per-SB delta_q deblocking edge threshold blend (dav2d/src/deblock_tmpl.c:356-359)
; Returns (edge_q_thr & 65535) | (edge_side_thr << 16)
define internal i32 @lpf_dq_edge_thr(ptr %q_base, i32 %mi_cur, i32 %mi_prev, i32 %dq_off) alwaysinline {
entry:
  %mc64 = zext i32 %mi_cur to i64
  %mp64 = zext i32 %mi_prev to i64
  %pc   = getelementptr inbounds i8, ptr %q_base, i64 %mc64
  %pp   = getelementptr inbounds i8, ptr %q_base, i64 %mp64
  %qc8  = load i8, ptr %pc, align 1
  %qp8  = load i8, ptr %pp, align 1
  %qc0  = zext i8 %qc8 to i32
  %qp0  = zext i8 %qp8 to i32
  %qc1  = add i32 %qc0, %dq_off
  %qp1  = add i32 %qp0, %dq_off
  %same = icmp eq i32 %qc1, %qp1
  br i1 %same, label %fast_same, label %blend

fast_same:
  %qt_s = call i32 @avm_v15_lpf_q_thresh(i32 %qc1)
  %st_s = call i32 @avm_v15_lpf_side_thresh(i32 %qc1)
  %st_sh = shl i32 %st_s, 16
  %pk_s  = or i32 %qt_s, %st_sh
  ret i32 %pk_s

blend:
  %qt_c = call i32 @avm_v15_lpf_q_thresh(i32 %qc1)
  %qt_p = call i32 @avm_v15_lpf_q_thresh(i32 %qp1)
  %qb_c = icmp ne i32 %qt_c, 0
  %qb_p = icmp ne i32 %qt_p, 0
  %qb_b = and i1 %qb_c, %qb_p
  %q_sm = add i32 %qt_c, %qt_p
  %q_s1 = add i32 %q_sm, 1
  %q_av = lshr i32 %q_s1, 1
  %q_or = or i32 %qt_c, %qt_p
  %qt_b = select i1 %qb_b, i32 %q_av, i32 %q_or

  %st_c = call i32 @avm_v15_lpf_side_thresh(i32 %qc1)
  %st_p = call i32 @avm_v15_lpf_side_thresh(i32 %qp1)
  %sb_c = icmp ne i32 %st_c, 0
  %sb_p = icmp ne i32 %st_p, 0
  %sb_b = and i1 %sb_c, %sb_p
  %s_sm = add i32 %st_c, %st_p
  %s_s1 = add i32 %s_sm, 1
  %s_av = lshr i32 %s_s1, 1
  %s_or = or i32 %st_c, %st_p
  %st_b = select i1 %sb_b, i32 %s_av, i32 %s_or

  %stb_sh = shl i32 %st_b, 16
  %pk_b   = or i32 %qt_b, %stb_sh
  ret i32 %pk_b
}

; Band-ranged AV2 Vertical Deblocking Pass: filters vertical edges for y in [y0, y1)
define void @avm_v15_deblock_vert_band(ptr %buf, i32 %stride, i32 %pw, i32 %ph,
                                       i32 %y0, i32 %y1, i32 %plane,
                                       i32 %q_v, i32 %s_v,
                                       ptr %mi_grid, i32 %mic, i32 %mir) {
entry:
  %vqz = icmp eq i32 %q_v, 0
  %vsz = icmp eq i32 %s_v, 0
  %vskip0 = or i1 %vqz, %vsz
  br i1 %vskip0, label %exit, label %v_go
v_go:
  %use_dq_v = icmp slt i32 %q_v, 0
  %dq_off_v = sub i32 -1000, %q_v
  %vm_tot = mul i32 %mir, %mic
  %vm_tot64 = zext i32 %vm_tot to i64
  %vq_off64 = mul i64 %vm_tot64, 12
  %q_base_v = getelementptr inbounds i8, ptr %mi_grid, i64 %vq_off64
  %is_uv = icmp ne i32 %plane, 0
  %ss = zext i1 %is_uv to i32
  %mic_m1 = sub i32 %mic, 1
  %mir_m1 = sub i32 %mir, 1
  %y_end = call i32 @llvm.smin.i32(i32 %y1, i32 %ph)
  br label %vert_y

; --- PASS 1: Vertical edges (x = 4, 8, ... < pw; y = y0, y0+4, ... < y_end) ---
vert_y:
  %vy = phi i32 [ %y0, %v_go ], [ %vy_n, %vert_yl ]
  %vyd = icmp sge i32 %vy, %y_end
  br i1 %vyd, label %exit, label %vert_y_init

vert_y_init:
  %vmr0 = shl i32 %vy, %ss
  %vmr1 = ashr i32 %vmr0, 2
  %vmr2 = or i32 %vmr1, %ss
  %vmr  = call i32 @clamp_i32(i32 %vmr2, i32 0, i32 %mir_m1)
  %vmi_i0 = mul i32 %vmr, %mic
  %v_off0 = mul i32 %vy, %stride
  br label %vert_x

vert_x:
  %vx = phi i32 [ 4, %vert_y_init ], [ %vx_n, %vert_xl ]
  %vxd = icmp sge i32 %vx, %pw
  br i1 %vxd, label %vert_yl, label %vert_blk

vert_blk:
  %vmc0 = shl i32 %vx, %ss
  %vmc1 = ashr i32 %vmc0, 2
  %vmc2 = or i32 %vmc1, %ss
  %vmc  = call i32 @clamp_i32(i32 %vmc2, i32 0, i32 %mic_m1)
  %vmi_i = add i32 %vmi_i0, %vmc
  %vmi_o = shl i32 %vmi_i, 1
  %vmi_o64 = zext i32 %vmi_o to i64
  %vpf = getelementptr inbounds i32, ptr %mi_grid, i64 %vmi_o64
  %vfl = load i32, ptr %vpf, align 4
  %vpad = lshr i32 %vfl, 16
  %vbw_mi = and i32 %vpad, 63
  %vtx_sh0 = lshr i32 %vpad, 6
  %vtx_sh1 = and i32 %vtx_sh0, 3
  %vtx_sh  = select i1 %is_uv, i32 0, i32 %vtx_sh1
  %vbw_px0 = shl i32 %vbw_mi, 2
  %vbw_px1 = lshr i32 %vbw_px0, %ss
  %vbw_px = call i32 @clamp_i32(i32 %vbw_px1, i32 4, i32 256)
  %vtx_px0 = lshr i32 %vbw_px, %vtx_sh
  %vtx_px = call i32 @clamp_i32(i32 %vtx_px0, i32 4, i32 64)
  %vtx_m1 = sub i32 %vtx_px, 1
  %vtx_not = xor i32 %vtx_m1, -1
  %vx_al = and i32 %vx, %vtx_not
  %vx_jump = add i32 %vx_al, %vtx_px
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
  %pvmi_o = shl i32 %pvmi_i, 1
  %pvmi_o64 = zext i32 %pvmi_o to i64
  %pvpp = getelementptr inbounds i32, ptr %mi_grid, i64 %pvmi_o64
  %pvfl = load i32, ptr %pvpp, align 4
  %pvpad = lshr i32 %pvfl, 16
  %pvbw_mi = and i32 %pvpad, 63
  %pvtx_sh0 = lshr i32 %pvpad, 6
  %pvtx_sh1 = and i32 %pvtx_sh0, 3
  %pvtx_sh  = select i1 %is_uv, i32 0, i32 %pvtx_sh1
  %pvbw_px0 = shl i32 %pvbw_mi, 2
  %pvbw_px1 = lshr i32 %pvbw_px0, %ss
  %pvtx_px0 = lshr i32 %pvbw_px1, %pvtx_sh
  %pvtx_px = call i32 @clamp_i32(i32 %pvtx_px0, i32 4, i32 64)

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

  %v_off  = add i32 %v_off0, %vx
  %v_off64 = sext i32 %v_off to i64
  %vs_ptr = getelementptr inbounds i8, ptr %buf, i64 %v_off64
  br i1 %use_dq_v, label %vert_dq_thr, label %vert_do_lpf

vert_dq_thr:
  %v_pk = call i32 @lpf_dq_edge_thr(ptr %q_base_v, i32 %vmi_i, i32 %pvmi_i, i32 %dq_off_v)
  %v_qt = and i32 %v_pk, 65535
  %v_st = lshr i32 %v_pk, 16
  %v_q0 = icmp eq i32 %v_qt, 0
  %v_s0 = icmp eq i32 %v_st, 0
  %v_sk = or i1 %v_q0, %v_s0
  br i1 %v_sk, label %vert_xl, label %vert_do_lpf

vert_do_lpf:
  %vq_use = phi i32 [ %q_v, %vert_filt ], [ %v_qt, %vert_dq_thr ]
  %vs_use = phi i32 [ %s_v, %vert_filt ], [ %v_st, %vert_dq_thr ]
  call void @avm_lpf_edge_4(ptr %vs_ptr, i32 1, i32 %stride, i32 %vflen, i32 %vflen, i32 %vq_use, i32 %vs_use)
  br label %vert_xl

vert_xl:
  %vx_n = phi i32 [ %vx_jump, %vert_blk ], [ %vx_jump, %vert_tu ], [ %vx_jump, %vert_dq_thr ], [ %vx_jump, %vert_do_lpf ]
  br label %vert_x

vert_yl:
  %vy_n = add i32 %vy, 4
  br label %vert_y

exit:
  ret void
}


; Band-ranged AV2 Horizontal Deblocking Pass: filters horizontal edges for x in [x0, x1)
define void @avm_v15_deblock_horz_band(ptr %buf, i32 %stride, i32 %pw, i32 %ph,
                                       i32 %x0, i32 %x1, i32 %plane,
                                       i32 %q_h, i32 %s_h,
                                       ptr %mi_grid, i32 %mic, i32 %mir) {
entry:
  %hqz = icmp eq i32 %q_h, 0
  %hsz = icmp eq i32 %s_h, 0
  %hskip0 = or i1 %hqz, %hsz
  br i1 %hskip0, label %exit, label %h_go
h_go:
  %use_dq_h = icmp slt i32 %q_h, 0
  %dq_off_h = sub i32 -1000, %q_h
  %hm_tot = mul i32 %mir, %mic
  %hm_tot64 = zext i32 %hm_tot to i64
  %hq_off64 = mul i64 %hm_tot64, 12
  %q_base_h = getelementptr inbounds i8, ptr %mi_grid, i64 %hq_off64
  %is_uv = icmp ne i32 %plane, 0
  %ss = zext i1 %is_uv to i32
  %mic_m1 = sub i32 %mic, 1
  %mir_m1 = sub i32 %mir, 1
  %x_end = call i32 @llvm.smin.i32(i32 %x1, i32 %pw)
  br label %horz_y

horz_y:
  %hy = phi i32 [ 4, %h_go ], [ %hy_n, %horz_yl ]
  %hyd = icmp sge i32 %hy, %ph
  br i1 %hyd, label %exit, label %horz_y_init

horz_y_init:
  %hmr0 = shl i32 %hy, %ss
  %hmr1 = ashr i32 %hmr0, 2
  %hmr2 = or i32 %hmr1, %ss
  %hmr  = call i32 @clamp_i32(i32 %hmr2, i32 0, i32 %mir_m1)
  %hmi_i0 = mul i32 %hmr, %mic
  %phy = sub i32 %hy, 4
  %phmr0 = shl i32 %phy, %ss
  %phmr1 = ashr i32 %phmr0, 2
  %phmr2 = or i32 %phmr1, %ss
  %phmr  = call i32 @clamp_i32(i32 %phmr2, i32 0, i32 %mir_m1)
  %phmi_i0 = mul i32 %phmr, %mic
  %h_off0 = mul i32 %hy, %stride
  br label %horz_x

horz_x:
  %hx = phi i32 [ %x0, %horz_y_init ], [ %hx_n, %horz_xl ]
  %hxd = icmp sge i32 %hx, %x_end
  br i1 %hxd, label %horz_yl, label %horz_blk

horz_blk:
  %hmc0 = shl i32 %hx, %ss
  %hmc1 = ashr i32 %hmc0, 2
  %hmc2 = or i32 %hmc1, %ss
  %hmc  = call i32 @clamp_i32(i32 %hmc2, i32 0, i32 %mic_m1)
  %hmi_i = add i32 %hmi_i0, %hmc
  %hmi_o = shl i32 %hmi_i, 1
  %hmi_o64 = zext i32 %hmi_o to i64
  %hpf = getelementptr inbounds i32, ptr %mi_grid, i64 %hmi_o64
  %hfl = load i32, ptr %hpf, align 4
  %hpad = lshr i32 %hfl, 16
  %hbw_mi = and i32 %hpad, 63
  %hbw_px0 = shl i32 %hbw_mi, 2
  %hbw_px1 = lshr i32 %hbw_px0, %ss
  %hbw_px = call i32 @clamp_i32(i32 %hbw_px1, i32 4, i32 256)
  %hbw_m1 = sub i32 %hbw_px, 1
  %hbw_not = xor i32 %hbw_m1, -1
  %hx_al = and i32 %hx, %hbw_not
  %hx_jump = add i32 %hx_al, %hbw_px
  %hbh_mi0 = lshr i32 %hpad, 8
  %hbh_mi = and i32 %hbh_mi0, 63
  %htx_sh0 = lshr i32 %hpad, 14
  %htx_sh  = select i1 %is_uv, i32 0, i32 %htx_sh0
  %hbh_px0 = shl i32 %hbh_mi, 2
  %hbh_px1 = lshr i32 %hbh_px0, %ss
  %hbh_px = call i32 @clamp_i32(i32 %hbh_px1, i32 4, i32 256)
  %htx_px0 = lshr i32 %hbh_px, %htx_sh
  %htx_px = call i32 @clamp_i32(i32 %htx_px0, i32 4, i32 64)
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
  %phmi_i = add i32 %phmi_i0, %hmc
  %phmi_o = shl i32 %phmi_i, 1
  %phmi_o64 = zext i32 %phmi_o to i64
  %phpp = getelementptr inbounds i32, ptr %mi_grid, i64 %phmi_o64
  %phfl = load i32, ptr %phpp, align 4
  %phpad = lshr i32 %phfl, 16
  %phbh_mi0 = lshr i32 %phpad, 8
  %phbh_mi = and i32 %phbh_mi0, 63
  %phtx_sh0 = lshr i32 %phpad, 14
  %phtx_sh  = select i1 %is_uv, i32 0, i32 %phtx_sh0
  %phbh_px0 = shl i32 %phbh_mi, 2
  %phbh_px1 = lshr i32 %phbh_px0, %ss
  %phtx_px0 = lshr i32 %phbh_px1, %phtx_sh
  %phtx_px = call i32 @clamp_i32(i32 %phtx_px0, i32 4, i32 64)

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

  ; Coalesce contiguous horizontal edge run where both lower and upper blocks are unchanged!
  %phbw_mi = and i32 %phpad, 63
  %phbw_px0 = shl i32 %phbw_mi, 2
  %phbw_px1 = lshr i32 %phbw_px0, %ss
  %phbw_px = call i32 @clamp_i32(i32 %phbw_px1, i32 4, i32 256)
  %phbw_m1 = sub i32 %phbw_px, 1
  %phbw_not = xor i32 %phbw_m1, -1
  %phx_al = and i32 %hx, %phbw_not
  %phx_jump = add i32 %phx_al, %phbw_px
  %hrun_0 = call i32 @llvm.smin.i32(i32 %hx_jump, i32 %phx_jump)
  %hrun_end = call i32 @llvm.smin.i32(i32 %hrun_0, i32 %x_end)
  br i1 %use_dq_h, label %horz_dq_thr, label %hrun_prep

horz_dq_thr:
  %h_pk = call i32 @lpf_dq_edge_thr(ptr %q_base_h, i32 %hmi_i, i32 %phmi_i, i32 %dq_off_h)
  %h_qt = and i32 %h_pk, 65535
  %h_st = lshr i32 %h_pk, 16
  %h_q0 = icmp eq i32 %h_qt, 0
  %h_s0 = icmp eq i32 %h_st, 0
  %h_sk = or i1 %h_q0, %h_s0
  br i1 %h_sk, label %horz_xl, label %hrun_prep

hrun_prep:
  %hq_use = phi i32 [ %q_h, %horz_filt ], [ %h_qt, %horz_dq_thr ]
  %hs_use = phi i32 [ %s_h, %horz_filt ], [ %h_st, %horz_dq_thr ]
  br label %hrun_loop

hrun_loop:
  %hrx = phi i32 [ %hx, %hrun_prep ], [ %hrx_n, %hrun_loop ]
  %h_off  = add i32 %h_off0, %hrx
  %h_off64 = sext i32 %h_off to i64
  %hs_ptr = getelementptr inbounds i8, ptr %buf, i64 %h_off64
  call void @avm_lpf_edge_4(ptr %hs_ptr, i32 %stride, i32 1, i32 %hfn, i32 %hfp, i32 %hq_use, i32 %hs_use)
  %hrx_n = add i32 %hrx, 4
  %hrx_done = icmp sge i32 %hrx_n, %hrun_end
  br i1 %hrx_done, label %horz_xl, label %hrun_loop

horz_xl:
  %hx_n = phi i32 [ %hx_jump, %horz_blk ], [ %hx_jump, %horz_tu ], [ %hrun_end, %horz_dq_thr ], [ %hrx_n, %hrun_loop ]
  br label %horz_x

horz_yl:
  %hy_n = add i32 %hy, 4
  br label %horz_y

exit:
  ret void
}


; Exact AV2 In-Loop Deblocking Filter for one plane (all vertical edges, then all horizontal edges)
define void @avm_v15_deblock_plane_8bit(ptr %buf, i32 %stride, i32 %pw, i32 %ph, i32 %plane,
                                        i32 %do_v, i32 %do_h, i32 %q_v, i32 %s_v, i32 %q_h, i32 %s_h,
                                        ptr %mi_grid, i32 %mic, i32 %mir) {
entry:
  %v_en0 = icmp ne i32 %do_v, 0
  %v_q0 = icmp ne i32 %q_v, 0
  %v_s0 = icmp ne i32 %s_v, 0
  %v_qs = and i1 %v_q0, %v_s0
  %v_go = and i1 %v_en0, %v_qs
  br i1 %v_go, label %do_vert, label %chk_horz
do_vert:
  call void @avm_v15_deblock_vert_band(ptr %buf, i32 %stride, i32 %pw, i32 %ph, i32 0, i32 %ph, i32 %plane, i32 %q_v, i32 %s_v, ptr %mi_grid, i32 %mic, i32 %mir)
  br label %chk_horz
chk_horz:
  %h_en0 = icmp ne i32 %do_h, 0
  %h_q0 = icmp ne i32 %q_h, 0
  %h_s0 = icmp ne i32 %s_h, 0
  %h_qs = and i1 %h_q0, %h_s0
  %h_go = and i1 %h_en0, %h_qs
  br i1 %h_go, label %do_horz, label %exit
do_horz:
  call void @avm_v15_deblock_horz_band(ptr %buf, i32 %stride, i32 %pw, i32 %ph, i32 0, i32 %pw, i32 %plane, i32 %q_h, i32 %s_h, ptr %mi_grid, i32 %mic, i32 %mir)
  br label %exit
exit:
  ret void
}


; ============================================================================
; Exact AV2 16-bit Pre-Rounded Compound MC (@avm_v15_mc_prep_16bit) & Averager
; Matches AV2 §7.13.3 / dav2d prep_8tap_c + avg_c (FILTER_BITS=7, inter_bits=4):
;   int-pel: tmp = src << 4
;   1D H/V:  tmp = (sum + 4) >> 3
;   2D HV:   mid = (sum_h + 4) >> 3; tmp = (sum_v + 64) >> 7
;   avg:     dst = clip((tmp0 + tmp1 + 16) >> 5, 0, 255)
; ============================================================================
define internal void @avm_prep_copy_fast(ptr %src, i32 %ss, ptr %dst16, i32 %bw, i32 %bh) {
entry:
  %ss64 = sext i32 %ss to i64
  %bw64 = zext i32 %bw to i64
  %ge8  = icmp sge i32 %bw, 8
  br i1 %ge8, label %y8, label %y4
y8:
  %ry8 = phi i32 [ 0, %entry ], [ %ry8n, %y8n ]
  %sp8 = phi ptr [ %src, %entry ], [ %sp8n, %y8n ]
  %dp8 = phi ptr [ %dst16, %entry ], [ %dp8n, %y8n ]
  %y8d = icmp sge i32 %ry8, %bh
  br i1 %y8d, label %exit, label %x8
x8:
  %rx8 = phi i32 [ 0, %y8 ], [ %rx8n, %x8b ]
  %x8d = icmp sge i32 %rx8, %bw
  br i1 %x8d, label %y8n, label %x8b
x8b:
  %rx8_64 = zext i32 %rx8 to i64
  %ps8 = getelementptr inbounds i8,  ptr %sp8, i64 %rx8_64
  %pd8 = getelementptr inbounds i16, ptr %dp8, i64 %rx8_64
  %v8  = load <8 x i8>, ptr %ps8, align 1
  %z8  = zext <8 x i8> %v8 to <8 x i16>
  %s8  = shl nuw nsw <8 x i16> %z8, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  store <8 x i16> %s8, ptr %pd8, align 2
  %rx8n = add nuw nsw i32 %rx8, 8
  br label %x8
y8n:
  %sp8n = getelementptr inbounds i8,  ptr %sp8, i64 %ss64
  %dp8n = getelementptr inbounds i16, ptr %dp8, i64 %bw64
  %ry8n = add nuw nsw i32 %ry8, 1
  br label %y8
y4:
  %ry4 = phi i32 [ 0, %entry ], [ %ry4n, %y4b ]
  %sp4 = phi ptr [ %src, %entry ], [ %sp4n, %y4b ]
  %dp4 = phi ptr [ %dst16, %entry ], [ %dp4n, %y4b ]
  %y4d = icmp sge i32 %ry4, %bh
  br i1 %y4d, label %exit, label %y4b
y4b:
  %v4 = load <4 x i8>, ptr %sp4, align 1
  %z4 = zext <4 x i8> %v4 to <4 x i16>
  %s4 = shl nuw nsw <4 x i16> %z4, <i16 4, i16 4, i16 4, i16 4>
  store <4 x i16> %s4, ptr %dp4, align 2
  %sp4n = getelementptr inbounds i8,  ptr %sp4, i64 %ss64
  %dp4n = getelementptr inbounds i16, ptr %dp4, i64 %bw64
  %ry4n = add nuw nsw i32 %ry4, 1
  br label %y4
exit:
  ret void
}


define internal void @avm_prep_h_fast(ptr %src, i32 %ss, ptr %dst16, i32 %bw, i32 %bh, ptr %xf) {
entry:
  %ss64 = sext i32 %ss to i64
  %bw64 = zext i32 %bw to i64
  %f0_16 = load i16, ptr %xf, align 2
  %pf1 = getelementptr inbounds i16, ptr %xf, i64 1
  %pf2 = getelementptr inbounds i16, ptr %xf, i64 2
  %pf3 = getelementptr inbounds i16, ptr %xf, i64 3
  %pf4 = getelementptr inbounds i16, ptr %xf, i64 4
  %pf5 = getelementptr inbounds i16, ptr %xf, i64 5
  %pf6 = getelementptr inbounds i16, ptr %xf, i64 6
  %pf7 = getelementptr inbounds i16, ptr %xf, i64 7
  %f1_16 = load i16, ptr %pf1, align 2
  %f2_16 = load i16, ptr %pf2, align 2
  %f3_16 = load i16, ptr %pf3, align 2
  %f4_16 = load i16, ptr %pf4, align 2
  %f5_16 = load i16, ptr %pf5, align 2
  %f6_16 = load i16, ptr %pf6, align 2
  %f7_16 = load i16, ptr %pf7, align 2
  %f0 = sext i16 %f0_16 to i32
  %f1 = sext i16 %f1_16 to i32
  %f2 = sext i16 %f2_16 to i32
  %f3 = sext i16 %f3_16 to i32
  %f4 = sext i16 %f4_16 to i32
  %f5 = sext i16 %f5_16 to i32
  %f6 = sext i16 %f6_16 to i32
  %f7 = sext i16 %f7_16 to i32
  %ge8 = icmp sge i32 %bw, 8
  br i1 %ge8, label %init8, label %init4
init8:
  %i0 = insertelement <8 x i32> poison, i32 %f0, i64 0
  %i1 = insertelement <8 x i32> poison, i32 %f1, i64 0
  %i2 = insertelement <8 x i32> poison, i32 %f2, i64 0
  %i3 = insertelement <8 x i32> poison, i32 %f3, i64 0
  %i4 = insertelement <8 x i32> poison, i32 %f4, i64 0
  %i5 = insertelement <8 x i32> poison, i32 %f5, i64 0
  %i6 = insertelement <8 x i32> poison, i32 %f6, i64 0
  %i7 = insertelement <8 x i32> poison, i32 %f7, i64 0
  %t0 = shufflevector <8 x i32> %i0, <8 x i32> poison, <8 x i32> zeroinitializer
  %t1 = shufflevector <8 x i32> %i1, <8 x i32> poison, <8 x i32> zeroinitializer
  %t2 = shufflevector <8 x i32> %i2, <8 x i32> poison, <8 x i32> zeroinitializer
  %t3 = shufflevector <8 x i32> %i3, <8 x i32> poison, <8 x i32> zeroinitializer
  %t4 = shufflevector <8 x i32> %i4, <8 x i32> poison, <8 x i32> zeroinitializer
  %t5 = shufflevector <8 x i32> %i5, <8 x i32> poison, <8 x i32> zeroinitializer
  %t6 = shufflevector <8 x i32> %i6, <8 x i32> poison, <8 x i32> zeroinitializer
  %t7 = shufflevector <8 x i32> %i7, <8 x i32> poison, <8 x i32> zeroinitializer
  br label %y8
y8:
  %ry8 = phi i32 [ 0, %init8 ], [ %ry8n, %y8n ]
  %sp8 = phi ptr [ %src, %init8 ], [ %sp8n, %y8n ]
  %dp8 = phi ptr [ %dst16, %init8 ], [ %dp8n, %y8n ]
  %y8d = icmp sge i32 %ry8, %bh
  br i1 %y8d, label %exit, label %x8
x8:
  %rx8 = phi i32 [ 0, %y8 ], [ %rx8n, %x8b ]
  %x8d = icmp sge i32 %rx8, %bw
  br i1 %x8d, label %y8n, label %x8b
x8b:
  %rx8_64 = zext i32 %rx8 to i64
  %s0p = getelementptr inbounds i8, ptr %sp8, i64 %rx8_64
  %s1p = getelementptr inbounds i8, ptr %s0p, i64 1
  %s2p = getelementptr inbounds i8, ptr %s0p, i64 2
  %s3p = getelementptr inbounds i8, ptr %s0p, i64 3
  %s4p = getelementptr inbounds i8, ptr %s0p, i64 4
  %s5p = getelementptr inbounds i8, ptr %s0p, i64 5
  %s6p = getelementptr inbounds i8, ptr %s0p, i64 6
  %s7p = getelementptr inbounds i8, ptr %s0p, i64 7
  %v0_8 = load <8 x i8>, ptr %s0p, align 1
  %v1_8 = load <8 x i8>, ptr %s1p, align 1
  %v2_8 = load <8 x i8>, ptr %s2p, align 1
  %v3_8 = load <8 x i8>, ptr %s3p, align 1
  %v4_8 = load <8 x i8>, ptr %s4p, align 1
  %v5_8 = load <8 x i8>, ptr %s5p, align 1
  %v6_8 = load <8 x i8>, ptr %s6p, align 1
  %v7_8 = load <8 x i8>, ptr %s7p, align 1
  %v0 = zext <8 x i8> %v0_8 to <8 x i32>
  %v1 = zext <8 x i8> %v1_8 to <8 x i32>
  %v2 = zext <8 x i8> %v2_8 to <8 x i32>
  %v3 = zext <8 x i8> %v3_8 to <8 x i32>
  %v4 = zext <8 x i8> %v4_8 to <8 x i32>
  %v5 = zext <8 x i8> %v5_8 to <8 x i32>
  %v6 = zext <8 x i8> %v6_8 to <8 x i32>
  %v7 = zext <8 x i8> %v7_8 to <8 x i32>
  %m0 = mul nsw <8 x i32> %v0, %t0
  %m1 = mul nsw <8 x i32> %v1, %t1
  %m2 = mul nsw <8 x i32> %v2, %t2
  %m3 = mul nsw <8 x i32> %v3, %t3
  %m4 = mul nsw <8 x i32> %v4, %t4
  %m5 = mul nsw <8 x i32> %v5, %t5
  %m6 = mul nsw <8 x i32> %v6, %t6
  %m7 = mul nsw <8 x i32> %v7, %t7
  %a01 = add nsw <8 x i32> %m0, %m1
  %a23 = add nsw <8 x i32> %m2, %m3
  %a45 = add nsw <8 x i32> %m4, %m5
  %a67 = add nsw <8 x i32> %m6, %m7
  %a03 = add nsw <8 x i32> %a01, %a23
  %a47 = add nsw <8 x i32> %a45, %a67
  %sum = add nsw <8 x i32> %a03, %a47
  %rnd = add nsw <8 x i32> %sum, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %sh  = ashr <8 x i32> %rnd, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %out = trunc <8 x i32> %sh to <8 x i16>
  %pd8 = getelementptr inbounds i16, ptr %dp8, i64 %rx8_64
  store <8 x i16> %out, ptr %pd8, align 2
  %rx8n = add nuw nsw i32 %rx8, 8
  br label %x8
y8n:
  %sp8n = getelementptr inbounds i8,  ptr %sp8, i64 %ss64
  %dp8n = getelementptr inbounds i16, ptr %dp8, i64 %bw64
  %ry8n = add nuw nsw i32 %ry8, 1
  br label %y8
init4:
  %j0 = insertelement <4 x i32> poison, i32 %f0, i64 0
  %j1 = insertelement <4 x i32> poison, i32 %f1, i64 0
  %j2 = insertelement <4 x i32> poison, i32 %f2, i64 0
  %j3 = insertelement <4 x i32> poison, i32 %f3, i64 0
  %j4 = insertelement <4 x i32> poison, i32 %f4, i64 0
  %j5 = insertelement <4 x i32> poison, i32 %f5, i64 0
  %j6 = insertelement <4 x i32> poison, i32 %f6, i64 0
  %j7 = insertelement <4 x i32> poison, i32 %f7, i64 0
  %q0 = shufflevector <4 x i32> %j0, <4 x i32> poison, <4 x i32> zeroinitializer
  %q1 = shufflevector <4 x i32> %j1, <4 x i32> poison, <4 x i32> zeroinitializer
  %q2 = shufflevector <4 x i32> %j2, <4 x i32> poison, <4 x i32> zeroinitializer
  %q3 = shufflevector <4 x i32> %j3, <4 x i32> poison, <4 x i32> zeroinitializer
  %q4 = shufflevector <4 x i32> %j4, <4 x i32> poison, <4 x i32> zeroinitializer
  %q5 = shufflevector <4 x i32> %j5, <4 x i32> poison, <4 x i32> zeroinitializer
  %q6 = shufflevector <4 x i32> %j6, <4 x i32> poison, <4 x i32> zeroinitializer
  %q7 = shufflevector <4 x i32> %j7, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %y4
y4:
  %ry4 = phi i32 [ 0, %init4 ], [ %ry4n, %y4b ]
  %sp4 = phi ptr [ %src, %init4 ], [ %sp4n, %y4b ]
  %dp4 = phi ptr [ %dst16, %init4 ], [ %dp4n, %y4b ]
  %y4d = icmp sge i32 %ry4, %bh
  br i1 %y4d, label %exit, label %y4b
y4b:
  %r1p = getelementptr inbounds i8, ptr %sp4, i64 1
  %r2p = getelementptr inbounds i8, ptr %sp4, i64 2
  %r3p = getelementptr inbounds i8, ptr %sp4, i64 3
  %r4p = getelementptr inbounds i8, ptr %sp4, i64 4
  %r5p = getelementptr inbounds i8, ptr %sp4, i64 5
  %r6p = getelementptr inbounds i8, ptr %sp4, i64 6
  %r7p = getelementptr inbounds i8, ptr %sp4, i64 7
  %u0_8 = load <4 x i8>, ptr %sp4, align 1
  %u1_8 = load <4 x i8>, ptr %r1p, align 1
  %u2_8 = load <4 x i8>, ptr %r2p, align 1
  %u3_8 = load <4 x i8>, ptr %r3p, align 1
  %u4_8 = load <4 x i8>, ptr %r4p, align 1
  %u5_8 = load <4 x i8>, ptr %r5p, align 1
  %u6_8 = load <4 x i8>, ptr %r6p, align 1
  %u7_8 = load <4 x i8>, ptr %r7p, align 1
  %u0 = zext <4 x i8> %u0_8 to <4 x i32>
  %u1 = zext <4 x i8> %u1_8 to <4 x i32>
  %u2 = zext <4 x i8> %u2_8 to <4 x i32>
  %u3 = zext <4 x i8> %u3_8 to <4 x i32>
  %u4 = zext <4 x i8> %u4_8 to <4 x i32>
  %u5 = zext <4 x i8> %u5_8 to <4 x i32>
  %u6 = zext <4 x i8> %u6_8 to <4 x i32>
  %u7 = zext <4 x i8> %u7_8 to <4 x i32>
  %p0 = mul nsw <4 x i32> %u0, %q0
  %p1 = mul nsw <4 x i32> %u1, %q1
  %p2 = mul nsw <4 x i32> %u2, %q2
  %p3 = mul nsw <4 x i32> %u3, %q3
  %p4 = mul nsw <4 x i32> %u4, %q4
  %p5 = mul nsw <4 x i32> %u5, %q5
  %p6 = mul nsw <4 x i32> %u6, %q6
  %p7 = mul nsw <4 x i32> %u7, %q7
  %b01 = add nsw <4 x i32> %p0, %p1
  %b23 = add nsw <4 x i32> %p2, %p3
  %b45 = add nsw <4 x i32> %p4, %p5
  %b67 = add nsw <4 x i32> %p6, %p7
  %b03 = add nsw <4 x i32> %b01, %b23
  %b47 = add nsw <4 x i32> %b45, %b67
  %bsm = add nsw <4 x i32> %b03, %b47
  %brd = add nsw <4 x i32> %bsm, <i32 4, i32 4, i32 4, i32 4>
  %bsh = ashr <4 x i32> %brd, <i32 3, i32 3, i32 3, i32 3>
  %bo  = trunc <4 x i32> %bsh to <4 x i16>
  store <4 x i16> %bo, ptr %dp4, align 2
  %sp4n = getelementptr inbounds i8,  ptr %sp4, i64 %ss64
  %dp4n = getelementptr inbounds i16, ptr %dp4, i64 %bw64
  %ry4n = add nuw nsw i32 %ry4, 1
  br label %y4
exit:
  ret void
}


define internal void @avm_prep_v_fast(ptr %src, i32 %ss, ptr %dst16, i32 %bw, i32 %bh, ptr %yf) {
entry:
  %ss64 = sext i32 %ss to i64
  %ss2 = mul nsw i64 %ss64, 2
  %ss3 = mul nsw i64 %ss64, 3
  %ss4 = mul nsw i64 %ss64, 4
  %ss5 = mul nsw i64 %ss64, 5
  %ss6 = mul nsw i64 %ss64, 6
  %ss7 = mul nsw i64 %ss64, 7
  %bw64 = zext i32 %bw to i64
  %f0_16 = load i16, ptr %yf, align 2
  %pf1 = getelementptr inbounds i16, ptr %yf, i64 1
  %pf2 = getelementptr inbounds i16, ptr %yf, i64 2
  %pf3 = getelementptr inbounds i16, ptr %yf, i64 3
  %pf4 = getelementptr inbounds i16, ptr %yf, i64 4
  %pf5 = getelementptr inbounds i16, ptr %yf, i64 5
  %pf6 = getelementptr inbounds i16, ptr %yf, i64 6
  %pf7 = getelementptr inbounds i16, ptr %yf, i64 7
  %f1_16 = load i16, ptr %pf1, align 2
  %f2_16 = load i16, ptr %pf2, align 2
  %f3_16 = load i16, ptr %pf3, align 2
  %f4_16 = load i16, ptr %pf4, align 2
  %f5_16 = load i16, ptr %pf5, align 2
  %f6_16 = load i16, ptr %pf6, align 2
  %f7_16 = load i16, ptr %pf7, align 2
  %f0 = sext i16 %f0_16 to i32
  %f1 = sext i16 %f1_16 to i32
  %f2 = sext i16 %f2_16 to i32
  %f3 = sext i16 %f3_16 to i32
  %f4 = sext i16 %f4_16 to i32
  %f5 = sext i16 %f5_16 to i32
  %f6 = sext i16 %f6_16 to i32
  %f7 = sext i16 %f7_16 to i32
  %ge8 = icmp sge i32 %bw, 8
  br i1 %ge8, label %init8, label %init4
init8:
  %i0 = insertelement <8 x i32> poison, i32 %f0, i64 0
  %i1 = insertelement <8 x i32> poison, i32 %f1, i64 0
  %i2 = insertelement <8 x i32> poison, i32 %f2, i64 0
  %i3 = insertelement <8 x i32> poison, i32 %f3, i64 0
  %i4 = insertelement <8 x i32> poison, i32 %f4, i64 0
  %i5 = insertelement <8 x i32> poison, i32 %f5, i64 0
  %i6 = insertelement <8 x i32> poison, i32 %f6, i64 0
  %i7 = insertelement <8 x i32> poison, i32 %f7, i64 0
  %t0 = shufflevector <8 x i32> %i0, <8 x i32> poison, <8 x i32> zeroinitializer
  %t1 = shufflevector <8 x i32> %i1, <8 x i32> poison, <8 x i32> zeroinitializer
  %t2 = shufflevector <8 x i32> %i2, <8 x i32> poison, <8 x i32> zeroinitializer
  %t3 = shufflevector <8 x i32> %i3, <8 x i32> poison, <8 x i32> zeroinitializer
  %t4 = shufflevector <8 x i32> %i4, <8 x i32> poison, <8 x i32> zeroinitializer
  %t5 = shufflevector <8 x i32> %i5, <8 x i32> poison, <8 x i32> zeroinitializer
  %t6 = shufflevector <8 x i32> %i6, <8 x i32> poison, <8 x i32> zeroinitializer
  %t7 = shufflevector <8 x i32> %i7, <8 x i32> poison, <8 x i32> zeroinitializer
  br label %y8
y8:
  %ry8 = phi i32 [ 0, %init8 ], [ %ry8n, %y8n ]
  %sp8 = phi ptr [ %src, %init8 ], [ %sp8n, %y8n ]
  %dp8 = phi ptr [ %dst16, %init8 ], [ %dp8n, %y8n ]
  %y8d = icmp sge i32 %ry8, %bh
  br i1 %y8d, label %exit, label %x8
x8:
  %rx8 = phi i32 [ 0, %y8 ], [ %rx8n, %x8b ]
  %x8d = icmp sge i32 %rx8, %bw
  br i1 %x8d, label %y8n, label %x8b
x8b:
  %rx8_64 = zext i32 %rx8 to i64
  %s0p = getelementptr inbounds i8, ptr %sp8, i64 %rx8_64
  %s1p = getelementptr inbounds i8, ptr %s0p, i64 %ss64
  %s2p = getelementptr inbounds i8, ptr %s0p, i64 %ss2
  %s3p = getelementptr inbounds i8, ptr %s0p, i64 %ss3
  %s4p = getelementptr inbounds i8, ptr %s0p, i64 %ss4
  %s5p = getelementptr inbounds i8, ptr %s0p, i64 %ss5
  %s6p = getelementptr inbounds i8, ptr %s0p, i64 %ss6
  %s7p = getelementptr inbounds i8, ptr %s0p, i64 %ss7
  %v0_8 = load <8 x i8>, ptr %s0p, align 1
  %v1_8 = load <8 x i8>, ptr %s1p, align 1
  %v2_8 = load <8 x i8>, ptr %s2p, align 1
  %v3_8 = load <8 x i8>, ptr %s3p, align 1
  %v4_8 = load <8 x i8>, ptr %s4p, align 1
  %v5_8 = load <8 x i8>, ptr %s5p, align 1
  %v6_8 = load <8 x i8>, ptr %s6p, align 1
  %v7_8 = load <8 x i8>, ptr %s7p, align 1
  %v0 = zext <8 x i8> %v0_8 to <8 x i32>
  %v1 = zext <8 x i8> %v1_8 to <8 x i32>
  %v2 = zext <8 x i8> %v2_8 to <8 x i32>
  %v3 = zext <8 x i8> %v3_8 to <8 x i32>
  %v4 = zext <8 x i8> %v4_8 to <8 x i32>
  %v5 = zext <8 x i8> %v5_8 to <8 x i32>
  %v6 = zext <8 x i8> %v6_8 to <8 x i32>
  %v7 = zext <8 x i8> %v7_8 to <8 x i32>
  %m0 = mul nsw <8 x i32> %v0, %t0
  %m1 = mul nsw <8 x i32> %v1, %t1
  %m2 = mul nsw <8 x i32> %v2, %t2
  %m3 = mul nsw <8 x i32> %v3, %t3
  %m4 = mul nsw <8 x i32> %v4, %t4
  %m5 = mul nsw <8 x i32> %v5, %t5
  %m6 = mul nsw <8 x i32> %v6, %t6
  %m7 = mul nsw <8 x i32> %v7, %t7
  %a01 = add nsw <8 x i32> %m0, %m1
  %a23 = add nsw <8 x i32> %m2, %m3
  %a45 = add nsw <8 x i32> %m4, %m5
  %a67 = add nsw <8 x i32> %m6, %m7
  %a03 = add nsw <8 x i32> %a01, %a23
  %a47 = add nsw <8 x i32> %a45, %a67
  %sum = add nsw <8 x i32> %a03, %a47
  %rnd = add nsw <8 x i32> %sum, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %sh  = ashr <8 x i32> %rnd, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %out = trunc <8 x i32> %sh to <8 x i16>
  %pd8 = getelementptr inbounds i16, ptr %dp8, i64 %rx8_64
  store <8 x i16> %out, ptr %pd8, align 2
  %rx8n = add nuw nsw i32 %rx8, 8
  br label %x8
y8n:
  %sp8n = getelementptr inbounds i8,  ptr %sp8, i64 %ss64
  %dp8n = getelementptr inbounds i16, ptr %dp8, i64 %bw64
  %ry8n = add nuw nsw i32 %ry8, 1
  br label %y8
init4:
  %j0 = insertelement <4 x i32> poison, i32 %f0, i64 0
  %j1 = insertelement <4 x i32> poison, i32 %f1, i64 0
  %j2 = insertelement <4 x i32> poison, i32 %f2, i64 0
  %j3 = insertelement <4 x i32> poison, i32 %f3, i64 0
  %j4 = insertelement <4 x i32> poison, i32 %f4, i64 0
  %j5 = insertelement <4 x i32> poison, i32 %f5, i64 0
  %j6 = insertelement <4 x i32> poison, i32 %f6, i64 0
  %j7 = insertelement <4 x i32> poison, i32 %f7, i64 0
  %q0 = shufflevector <4 x i32> %j0, <4 x i32> poison, <4 x i32> zeroinitializer
  %q1 = shufflevector <4 x i32> %j1, <4 x i32> poison, <4 x i32> zeroinitializer
  %q2 = shufflevector <4 x i32> %j2, <4 x i32> poison, <4 x i32> zeroinitializer
  %q3 = shufflevector <4 x i32> %j3, <4 x i32> poison, <4 x i32> zeroinitializer
  %q4 = shufflevector <4 x i32> %j4, <4 x i32> poison, <4 x i32> zeroinitializer
  %q5 = shufflevector <4 x i32> %j5, <4 x i32> poison, <4 x i32> zeroinitializer
  %q6 = shufflevector <4 x i32> %j6, <4 x i32> poison, <4 x i32> zeroinitializer
  %q7 = shufflevector <4 x i32> %j7, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %y4
y4:
  %ry4 = phi i32 [ 0, %init4 ], [ %ry4n, %y4b ]
  %sp4 = phi ptr [ %src, %init4 ], [ %sp4n, %y4b ]
  %dp4 = phi ptr [ %dst16, %init4 ], [ %dp4n, %y4b ]
  %y4d = icmp sge i32 %ry4, %bh
  br i1 %y4d, label %exit, label %y4b
y4b:
  %r1p = getelementptr inbounds i8, ptr %sp4, i64 %ss64
  %r2p = getelementptr inbounds i8, ptr %sp4, i64 %ss2
  %r3p = getelementptr inbounds i8, ptr %sp4, i64 %ss3
  %r4p = getelementptr inbounds i8, ptr %sp4, i64 %ss4
  %r5p = getelementptr inbounds i8, ptr %sp4, i64 %ss5
  %r6p = getelementptr inbounds i8, ptr %sp4, i64 %ss6
  %r7p = getelementptr inbounds i8, ptr %sp4, i64 %ss7
  %u0_8 = load <4 x i8>, ptr %sp4, align 1
  %u1_8 = load <4 x i8>, ptr %r1p, align 1
  %u2_8 = load <4 x i8>, ptr %r2p, align 1
  %u3_8 = load <4 x i8>, ptr %r3p, align 1
  %u4_8 = load <4 x i8>, ptr %r4p, align 1
  %u5_8 = load <4 x i8>, ptr %r5p, align 1
  %u6_8 = load <4 x i8>, ptr %r6p, align 1
  %u7_8 = load <4 x i8>, ptr %r7p, align 1
  %u0 = zext <4 x i8> %u0_8 to <4 x i32>
  %u1 = zext <4 x i8> %u1_8 to <4 x i32>
  %u2 = zext <4 x i8> %u2_8 to <4 x i32>
  %u3 = zext <4 x i8> %u3_8 to <4 x i32>
  %u4 = zext <4 x i8> %u4_8 to <4 x i32>
  %u5 = zext <4 x i8> %u5_8 to <4 x i32>
  %u6 = zext <4 x i8> %u6_8 to <4 x i32>
  %u7 = zext <4 x i8> %u7_8 to <4 x i32>
  %p0 = mul nsw <4 x i32> %u0, %q0
  %p1 = mul nsw <4 x i32> %u1, %q1
  %p2 = mul nsw <4 x i32> %u2, %q2
  %p3 = mul nsw <4 x i32> %u3, %q3
  %p4 = mul nsw <4 x i32> %u4, %q4
  %p5 = mul nsw <4 x i32> %u5, %q5
  %p6 = mul nsw <4 x i32> %u6, %q6
  %p7 = mul nsw <4 x i32> %u7, %q7
  %b01 = add nsw <4 x i32> %p0, %p1
  %b23 = add nsw <4 x i32> %p2, %p3
  %b45 = add nsw <4 x i32> %p4, %p5
  %b67 = add nsw <4 x i32> %p6, %p7
  %b03 = add nsw <4 x i32> %b01, %b23
  %b47 = add nsw <4 x i32> %b45, %b67
  %bsm = add nsw <4 x i32> %b03, %b47
  %brd = add nsw <4 x i32> %bsm, <i32 4, i32 4, i32 4, i32 4>
  %bsh = ashr <4 x i32> %brd, <i32 3, i32 3, i32 3, i32 3>
  %bo  = trunc <4 x i32> %bsh to <4 x i16>
  store <4 x i16> %bo, ptr %dp4, align 2
  %sp4n = getelementptr inbounds i8,  ptr %sp4, i64 %ss64
  %dp4n = getelementptr inbounds i16, ptr %dp4, i64 %bw64
  %ry4n = add nuw nsw i32 %ry4, 1
  br label %y4
exit:
  ret void
}


define internal void @avm_prep_2dv_fast(ptr %mid, ptr %dst16, i32 %bw, i32 %bh, ptr %yf) {
entry:
  %bw64 = zext i32 %bw to i64
  %bw2 = mul nuw nsw i64 %bw64, 2
  %bw3 = mul nuw nsw i64 %bw64, 3
  %bw4 = mul nuw nsw i64 %bw64, 4
  %bw5 = mul nuw nsw i64 %bw64, 5
  %bw6 = mul nuw nsw i64 %bw64, 6
  %bw7 = mul nuw nsw i64 %bw64, 7
  %f0_16 = load i16, ptr %yf, align 2
  %pf1 = getelementptr inbounds i16, ptr %yf, i64 1
  %pf2 = getelementptr inbounds i16, ptr %yf, i64 2
  %pf3 = getelementptr inbounds i16, ptr %yf, i64 3
  %pf4 = getelementptr inbounds i16, ptr %yf, i64 4
  %pf5 = getelementptr inbounds i16, ptr %yf, i64 5
  %pf6 = getelementptr inbounds i16, ptr %yf, i64 6
  %pf7 = getelementptr inbounds i16, ptr %yf, i64 7
  %f1_16 = load i16, ptr %pf1, align 2
  %f2_16 = load i16, ptr %pf2, align 2
  %f3_16 = load i16, ptr %pf3, align 2
  %f4_16 = load i16, ptr %pf4, align 2
  %f5_16 = load i16, ptr %pf5, align 2
  %f6_16 = load i16, ptr %pf6, align 2
  %f7_16 = load i16, ptr %pf7, align 2
  %f0 = sext i16 %f0_16 to i32
  %f1 = sext i16 %f1_16 to i32
  %f2 = sext i16 %f2_16 to i32
  %f3 = sext i16 %f3_16 to i32
  %f4 = sext i16 %f4_16 to i32
  %f5 = sext i16 %f5_16 to i32
  %f6 = sext i16 %f6_16 to i32
  %f7 = sext i16 %f7_16 to i32
  %ge8 = icmp sge i32 %bw, 8
  br i1 %ge8, label %init8, label %init4
init8:
  %i0 = insertelement <8 x i32> poison, i32 %f0, i64 0
  %i1 = insertelement <8 x i32> poison, i32 %f1, i64 0
  %i2 = insertelement <8 x i32> poison, i32 %f2, i64 0
  %i3 = insertelement <8 x i32> poison, i32 %f3, i64 0
  %i4 = insertelement <8 x i32> poison, i32 %f4, i64 0
  %i5 = insertelement <8 x i32> poison, i32 %f5, i64 0
  %i6 = insertelement <8 x i32> poison, i32 %f6, i64 0
  %i7 = insertelement <8 x i32> poison, i32 %f7, i64 0
  %t0 = shufflevector <8 x i32> %i0, <8 x i32> poison, <8 x i32> zeroinitializer
  %t1 = shufflevector <8 x i32> %i1, <8 x i32> poison, <8 x i32> zeroinitializer
  %t2 = shufflevector <8 x i32> %i2, <8 x i32> poison, <8 x i32> zeroinitializer
  %t3 = shufflevector <8 x i32> %i3, <8 x i32> poison, <8 x i32> zeroinitializer
  %t4 = shufflevector <8 x i32> %i4, <8 x i32> poison, <8 x i32> zeroinitializer
  %t5 = shufflevector <8 x i32> %i5, <8 x i32> poison, <8 x i32> zeroinitializer
  %t6 = shufflevector <8 x i32> %i6, <8 x i32> poison, <8 x i32> zeroinitializer
  %t7 = shufflevector <8 x i32> %i7, <8 x i32> poison, <8 x i32> zeroinitializer
  br label %y8
y8:
  %ry8 = phi i32 [ 0, %init8 ], [ %ry8n, %y8n ]
  %sp8 = phi ptr [ %mid, %init8 ], [ %sp8n, %y8n ]
  %dp8 = phi ptr [ %dst16, %init8 ], [ %dp8n, %y8n ]
  %y8d = icmp sge i32 %ry8, %bh
  br i1 %y8d, label %exit, label %x8
x8:
  %rx8 = phi i32 [ 0, %y8 ], [ %rx8n, %x8b ]
  %x8d = icmp sge i32 %rx8, %bw
  br i1 %x8d, label %y8n, label %x8b
x8b:
  %rx8_64 = zext i32 %rx8 to i64
  %s0p = getelementptr inbounds i16, ptr %sp8, i64 %rx8_64
  %s1p = getelementptr inbounds i16, ptr %s0p, i64 %bw64
  %s2p = getelementptr inbounds i16, ptr %s0p, i64 %bw2
  %s3p = getelementptr inbounds i16, ptr %s0p, i64 %bw3
  %s4p = getelementptr inbounds i16, ptr %s0p, i64 %bw4
  %s5p = getelementptr inbounds i16, ptr %s0p, i64 %bw5
  %s6p = getelementptr inbounds i16, ptr %s0p, i64 %bw6
  %s7p = getelementptr inbounds i16, ptr %s0p, i64 %bw7
  %v0_16 = load <8 x i16>, ptr %s0p, align 2
  %v1_16 = load <8 x i16>, ptr %s1p, align 2
  %v2_16 = load <8 x i16>, ptr %s2p, align 2
  %v3_16 = load <8 x i16>, ptr %s3p, align 2
  %v4_16 = load <8 x i16>, ptr %s4p, align 2
  %v5_16 = load <8 x i16>, ptr %s5p, align 2
  %v6_16 = load <8 x i16>, ptr %s6p, align 2
  %v7_16 = load <8 x i16>, ptr %s7p, align 2
  %v0 = sext <8 x i16> %v0_16 to <8 x i32>
  %v1 = sext <8 x i16> %v1_16 to <8 x i32>
  %v2 = sext <8 x i16> %v2_16 to <8 x i32>
  %v3 = sext <8 x i16> %v3_16 to <8 x i32>
  %v4 = sext <8 x i16> %v4_16 to <8 x i32>
  %v5 = sext <8 x i16> %v5_16 to <8 x i32>
  %v6 = sext <8 x i16> %v6_16 to <8 x i32>
  %v7 = sext <8 x i16> %v7_16 to <8 x i32>
  %m0 = mul nsw <8 x i32> %v0, %t0
  %m1 = mul nsw <8 x i32> %v1, %t1
  %m2 = mul nsw <8 x i32> %v2, %t2
  %m3 = mul nsw <8 x i32> %v3, %t3
  %m4 = mul nsw <8 x i32> %v4, %t4
  %m5 = mul nsw <8 x i32> %v5, %t5
  %m6 = mul nsw <8 x i32> %v6, %t6
  %m7 = mul nsw <8 x i32> %v7, %t7
  %a01 = add nsw <8 x i32> %m0, %m1
  %a23 = add nsw <8 x i32> %m2, %m3
  %a45 = add nsw <8 x i32> %m4, %m5
  %a67 = add nsw <8 x i32> %m6, %m7
  %a03 = add nsw <8 x i32> %a01, %a23
  %a47 = add nsw <8 x i32> %a45, %a67
  %sum = add nsw <8 x i32> %a03, %a47
  %rnd = add nsw <8 x i32> %sum, <i32 64, i32 64, i32 64, i32 64, i32 64, i32 64, i32 64, i32 64>
  %sh  = ashr <8 x i32> %rnd, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %out = trunc <8 x i32> %sh to <8 x i16>
  %pd8 = getelementptr inbounds i16, ptr %dp8, i64 %rx8_64
  store <8 x i16> %out, ptr %pd8, align 2
  %rx8n = add nuw nsw i32 %rx8, 8
  br label %x8
y8n:
  %sp8n = getelementptr inbounds i16, ptr %sp8, i64 %bw64
  %dp8n = getelementptr inbounds i16, ptr %dp8, i64 %bw64
  %ry8n = add nuw nsw i32 %ry8, 1
  br label %y8
init4:
  %j0 = insertelement <4 x i32> poison, i32 %f0, i64 0
  %j1 = insertelement <4 x i32> poison, i32 %f1, i64 0
  %j2 = insertelement <4 x i32> poison, i32 %f2, i64 0
  %j3 = insertelement <4 x i32> poison, i32 %f3, i64 0
  %j4 = insertelement <4 x i32> poison, i32 %f4, i64 0
  %j5 = insertelement <4 x i32> poison, i32 %f5, i64 0
  %j6 = insertelement <4 x i32> poison, i32 %f6, i64 0
  %j7 = insertelement <4 x i32> poison, i32 %f7, i64 0
  %q0 = shufflevector <4 x i32> %j0, <4 x i32> poison, <4 x i32> zeroinitializer
  %q1 = shufflevector <4 x i32> %j1, <4 x i32> poison, <4 x i32> zeroinitializer
  %q2 = shufflevector <4 x i32> %j2, <4 x i32> poison, <4 x i32> zeroinitializer
  %q3 = shufflevector <4 x i32> %j3, <4 x i32> poison, <4 x i32> zeroinitializer
  %q4 = shufflevector <4 x i32> %j4, <4 x i32> poison, <4 x i32> zeroinitializer
  %q5 = shufflevector <4 x i32> %j5, <4 x i32> poison, <4 x i32> zeroinitializer
  %q6 = shufflevector <4 x i32> %j6, <4 x i32> poison, <4 x i32> zeroinitializer
  %q7 = shufflevector <4 x i32> %j7, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %y4
y4:
  %ry4 = phi i32 [ 0, %init4 ], [ %ry4n, %y4b ]
  %sp4 = phi ptr [ %mid, %init4 ], [ %sp4n, %y4b ]
  %dp4 = phi ptr [ %dst16, %init4 ], [ %dp4n, %y4b ]
  %y4d = icmp sge i32 %ry4, %bh
  br i1 %y4d, label %exit, label %y4b
y4b:
  %r1p = getelementptr inbounds i16, ptr %sp4, i64 %bw64
  %r2p = getelementptr inbounds i16, ptr %sp4, i64 %bw2
  %r3p = getelementptr inbounds i16, ptr %sp4, i64 %bw3
  %r4p = getelementptr inbounds i16, ptr %sp4, i64 %bw4
  %r5p = getelementptr inbounds i16, ptr %sp4, i64 %bw5
  %r6p = getelementptr inbounds i16, ptr %sp4, i64 %bw6
  %r7p = getelementptr inbounds i16, ptr %sp4, i64 %bw7
  %u0_16 = load <4 x i16>, ptr %sp4, align 2
  %u1_16 = load <4 x i16>, ptr %r1p, align 2
  %u2_16 = load <4 x i16>, ptr %r2p, align 2
  %u3_16 = load <4 x i16>, ptr %r3p, align 2
  %u4_16 = load <4 x i16>, ptr %r4p, align 2
  %u5_16 = load <4 x i16>, ptr %r5p, align 2
  %u6_16 = load <4 x i16>, ptr %r6p, align 2
  %u7_16 = load <4 x i16>, ptr %r7p, align 2
  %u0 = sext <4 x i16> %u0_16 to <4 x i32>
  %u1 = sext <4 x i16> %u1_16 to <4 x i32>
  %u2 = sext <4 x i16> %u2_16 to <4 x i32>
  %u3 = sext <4 x i16> %u3_16 to <4 x i32>
  %u4 = sext <4 x i16> %u4_16 to <4 x i32>
  %u5 = sext <4 x i16> %u5_16 to <4 x i32>
  %u6 = sext <4 x i16> %u6_16 to <4 x i32>
  %u7 = sext <4 x i16> %u7_16 to <4 x i32>
  %p0 = mul nsw <4 x i32> %u0, %q0
  %p1 = mul nsw <4 x i32> %u1, %q1
  %p2 = mul nsw <4 x i32> %u2, %q2
  %p3 = mul nsw <4 x i32> %u3, %q3
  %p4 = mul nsw <4 x i32> %u4, %q4
  %p5 = mul nsw <4 x i32> %u5, %q5
  %p6 = mul nsw <4 x i32> %u6, %q6
  %p7 = mul nsw <4 x i32> %u7, %q7
  %b01 = add nsw <4 x i32> %p0, %p1
  %b23 = add nsw <4 x i32> %p2, %p3
  %b45 = add nsw <4 x i32> %p4, %p5
  %b67 = add nsw <4 x i32> %p6, %p7
  %b03 = add nsw <4 x i32> %b01, %b23
  %b47 = add nsw <4 x i32> %b45, %b67
  %bsm = add nsw <4 x i32> %b03, %b47
  %brd = add nsw <4 x i32> %bsm, <i32 64, i32 64, i32 64, i32 64>
  %bsh = ashr <4 x i32> %brd, <i32 7, i32 7, i32 7, i32 7>
  %bo  = trunc <4 x i32> %bsh to <4 x i16>
  store <4 x i16> %bo, ptr %dp4, align 2
  %sp4n = getelementptr inbounds i16, ptr %sp4, i64 %bw64
  %dp4n = getelementptr inbounds i16, ptr %dp4, i64 %bw64
  %ry4n = add nuw nsw i32 %ry4, 1
  br label %y4
exit:
  ret void
}


define void @avm_v15_mc_prep_16bit(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h,
                                   ptr %dst16, i32 %bw, i32 %bh,
                                   i32 %bx, i32 %by, i32 %mv_row_16, i32 %mv_col_16,
                                   i32 %interp_filter) {
entry:
  %mid = alloca [4608 x i16], align 16
  %pad_buf = alloca [5184 x i8], align 16
  %dx_int = ashr i32 %mv_col_16, 4
  %dy_int = ashr i32 %mv_row_16, 4
  %sx = and i32 %mv_col_16, 15
  %sy = and i32 %mv_row_16, 15
  %ix = add i32 %bx, %dx_int
  %iy = add i32 %by, %dy_int
  %f_clamp = call i32 @llvm.smin.i32(i32 %interp_filter, i32 3)
  %f_idx   = call i32 @llvm.smax.i32(i32 %f_clamp, i32 0)
  %f_base  = shl i32 %f_idx, 7
  %sx_off  = shl i32 %sx, 3
  %sy_off  = shl i32 %sy, 3
  %xf_idx  = add i32 %f_base, %sx_off
  %yf_idx  = add i32 %f_base, %sy_off
  %xf_64   = zext i32 %xf_idx to i64
  %yf_64   = zext i32 %yf_idx to i64
  %use_4x  = icmp sle i32 %bw, 4
  %use_4y  = icmp sle i32 %bh, 4
  %xtbl    = select i1 %use_4x, ptr @avm_mc_filter_4, ptr @avm_mc_filter_8
  %ytbl    = select i1 %use_4y, ptr @avm_mc_filter_4, ptr @avm_mc_filter_8
  %xf      = getelementptr inbounds i16, ptr %xtbl, i64 %xf_64
  %yf      = getelementptr inbounds i16, ptr %ytbl, i64 %yf_64
  %bw_m4   = and i32 %bw, 3
  %ok_m4   = icmp eq i32 %bw_m4, 0
  %ok_b64  = icmp sle i32 %bw, 64
  %ok_h64  = icmp sle i32 %bh, 64
  %pad_ok0 = and i1 %ok_m4, %ok_b64
  %pad_ok  = and i1 %pad_ok0, %ok_h64
  %zx = icmp eq i32 %sx, 0
  %zy = icmp eq i32 %sy, 0
  %both_z = and i1 %zx, %zy
  br i1 %both_z, label %do_copy, label %chk_x

chk_x:
  br i1 %zy, label %do_x, label %chk_y

chk_y:
  br i1 %zx, label %do_y, label %do_2d

do_copy:
  %cp_x0 = icmp sge i32 %ix, 0
  %cp_y0 = icmp sge i32 %iy, 0
  %cp_xe = add i32 %ix, %bw
  %cp_ye = add i32 %iy, %bh
  %cp_x1 = icmp sle i32 %cp_xe, %ref_w
  %cp_y1 = icmp sle i32 %cp_ye, %ref_h
  %cp_ok0 = and i1 %ok_m4, %cp_x0
  %cp_ok1 = and i1 %cp_y0, %cp_x1
  %cp_ok2 = and i1 %cp_ok0, %cp_ok1
  %cp_fast = and i1 %cp_ok2, %cp_y1
  br i1 %cp_fast, label %do_copy_fast, label %do_copy_pad_chk
do_copy_fast:
  %cp_o0 = mul i32 %iy, %ref_stride
  %cp_o  = add i32 %cp_o0, %ix
  %cp_o64 = sext i32 %cp_o to i64
  %cp_sp = getelementptr inbounds i8, ptr %ref, i64 %cp_o64
  call void @avm_prep_copy_fast(ptr %cp_sp, i32 %ref_stride, ptr %dst16, i32 %bw, i32 %bh)
  ret void
do_copy_pad_chk:
  br i1 %pad_ok, label %do_copy_pad, label %cp_y
do_copy_pad:
  call void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, ptr %pad_buf, i32 72, i32 %ix, i32 %iy, i32 %bw, i32 %bh)
  call void @avm_prep_copy_fast(ptr %pad_buf, i32 72, ptr %dst16, i32 %bw, i32 %bh)
  ret void
cp_y:
  %cy = phi i32 [ 0, %do_copy_pad_chk ], [ %cy_n, %cp_yn ]
  %cp_yd = icmp sge i32 %cy, %bh
  br i1 %cp_yd, label %exit, label %cp_x
cp_x:
  %cx = phi i32 [ 0, %cp_y ], [ %cx_n, %cp_xb ]
  %cp_xd = icmp sge i32 %cx, %bw
  br i1 %cp_xd, label %cp_yn, label %cp_xb
cp_xb:
  %crx = add i32 %ix, %cx
  %cry = add i32 %iy, %cy
  %cv  = call i32 @avm_mc_load_clamp(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, i32 %crx, i32 %cry)
  %cv4 = shl i32 %cv, 4
  %cv16 = trunc i32 %cv4 to i16
  %cdo = mul i32 %cy, %bw
  %cdi = add i32 %cdo, %cx
  %cdi64 = sext i32 %cdi to i64
  %cdp = getelementptr inbounds i16, ptr %dst16, i64 %cdi64
  store i16 %cv16, ptr %cdp, align 2
  %cx_n = add i32 %cx, 1
  br label %cp_x
cp_yn:
  %cy_n = add i32 %cy, 1
  br label %cp_y

do_x:
  %hx_x0 = icmp sge i32 %ix, 3
  %hx_y0 = icmp sge i32 %iy, 0
  %hx_xe = add i32 %ix, %bw
  %hx_xe4 = add i32 %hx_xe, 4
  %hx_ye = add i32 %iy, %bh
  %hx_x1 = icmp sle i32 %hx_xe4, %ref_w
  %hx_y1 = icmp sle i32 %hx_ye, %ref_h
  %hx_ok0 = and i1 %ok_m4, %hx_x0
  %hx_ok1 = and i1 %hx_y0, %hx_x1
  %hx_ok2 = and i1 %hx_ok0, %hx_ok1
  %hx_fast = and i1 %hx_ok2, %hx_y1
  br i1 %hx_fast, label %do_x_fast, label %do_x_pad_chk
do_x_fast:
  %hx_ix3 = sub i32 %ix, 3
  %hx_o0  = mul i32 %iy, %ref_stride
  %hx_o   = add i32 %hx_o0, %hx_ix3
  %hx_o64 = sext i32 %hx_o to i64
  %hx_sp  = getelementptr inbounds i8, ptr %ref, i64 %hx_o64
  call void @avm_prep_h_fast(ptr %hx_sp, i32 %ref_stride, ptr %dst16, i32 %bw, i32 %bh, ptr %xf)
  ret void
do_x_pad_chk:
  br i1 %pad_ok, label %do_x_pad, label %hx_y
do_x_pad:
  %hx_px0 = sub i32 %ix, 3
  %hx_pw  = add i32 %bw, 7
  call void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, ptr %pad_buf, i32 72, i32 %hx_px0, i32 %iy, i32 %hx_pw, i32 %bh)
  call void @avm_prep_h_fast(ptr %pad_buf, i32 72, ptr %dst16, i32 %bw, i32 %bh, ptr %xf)
  ret void
hx_y:
  %hy = phi i32 [ 0, %do_x_pad_chk ], [ %hy_n, %hx_yn ]
  %hx_yd = icmp sge i32 %hy, %bh
  br i1 %hx_yd, label %exit, label %hx_x
hx_x:
  %hx = phi i32 [ 0, %hx_y ], [ %hx_n, %hx_st ]
  %hx_xd = icmp sge i32 %hx, %bw
  br i1 %hx_xd, label %hx_yn, label %hx_xb
hx_xb:
  %hry = add i32 %iy, %hy
  %hrx0 = add i32 %ix, %hx
  br label %hx_t
hx_t:
  %ht = phi i32 [ 0, %hx_xb ], [ %ht_n, %hx_t ]
  %hsum = phi i32 [ 0, %hx_xb ], [ %hsum_n, %hx_t ]
  %ht_m3 = sub i32 %ht, 3
  %hrx = add i32 %hrx0, %ht_m3
  %hpv = call i32 @avm_mc_load_clamp(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, i32 %hrx, i32 %hry)
  %ht64 = zext i32 %ht to i64
  %hfp = getelementptr inbounds i16, ptr %xf, i64 %ht64
  %hf16 = load i16, ptr %hfp, align 2
  %hf = sext i16 %hf16 to i32
  %hpr = mul nsw i32 %hpv, %hf
  %hsum_n = add nsw i32 %hsum, %hpr
  %ht_n = add i32 %ht, 1
  %ht_c = icmp slt i32 %ht_n, 8
  br i1 %ht_c, label %hx_t, label %hx_st
hx_st:
  %hrnd = add nsw i32 %hsum_n, 4
  %hsh  = ashr i32 %hrnd, 3
  %h16  = trunc i32 %hsh to i16
  %hdo = mul i32 %hy, %bw
  %hdi = add i32 %hdo, %hx
  %hdi64 = sext i32 %hdi to i64
  %hdp = getelementptr inbounds i16, ptr %dst16, i64 %hdi64
  store i16 %h16, ptr %hdp, align 2
  %hx_n = add i32 %hx, 1
  br label %hx_x
hx_yn:
  %hy_n = add i32 %hy, 1
  br label %hx_y

do_y:
  %vy_x0 = icmp sge i32 %ix, 0
  %vy_y0 = icmp sge i32 %iy, 3
  %vy_xe = add i32 %ix, %bw
  %vy_ye = add i32 %iy, %bh
  %vy_ye4 = add i32 %vy_ye, 4
  %vy_x1 = icmp sle i32 %vy_xe, %ref_w
  %vy_y1 = icmp sle i32 %vy_ye4, %ref_h
  %vy_ok0 = and i1 %ok_m4, %vy_x0
  %vy_ok1 = and i1 %vy_y0, %vy_x1
  %vy_ok2 = and i1 %vy_ok0, %vy_ok1
  %vy_fast = and i1 %vy_ok2, %vy_y1
  br i1 %vy_fast, label %do_y_fast, label %do_y_pad_chk
do_y_fast:
  %vy_iy3 = sub i32 %iy, 3
  %vy_o0  = mul i32 %vy_iy3, %ref_stride
  %vy_o   = add i32 %vy_o0, %ix
  %vy_o64 = sext i32 %vy_o to i64
  %vy_sp  = getelementptr inbounds i8, ptr %ref, i64 %vy_o64
  call void @avm_prep_v_fast(ptr %vy_sp, i32 %ref_stride, ptr %dst16, i32 %bw, i32 %bh, ptr %yf)
  ret void
do_y_pad_chk:
  br i1 %pad_ok, label %do_y_pad, label %vy_y
do_y_pad:
  %vy_py0 = sub i32 %iy, 3
  %vy_ph  = add i32 %bh, 7
  call void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, ptr %pad_buf, i32 72, i32 %ix, i32 %vy_py0, i32 %bw, i32 %vy_ph)
  call void @avm_prep_v_fast(ptr %pad_buf, i32 72, ptr %dst16, i32 %bw, i32 %bh, ptr %yf)
  ret void
vy_y:
  %vy = phi i32 [ 0, %do_y_pad_chk ], [ %vy_n, %vy_yn ]
  %vy_yd = icmp sge i32 %vy, %bh
  br i1 %vy_yd, label %exit, label %vy_x
vy_x:
  %vx = phi i32 [ 0, %vy_y ], [ %vx_n, %vy_st ]
  %vy_xd = icmp sge i32 %vx, %bw
  br i1 %vy_xd, label %vy_yn, label %vy_xb
vy_xb:
  %vrx = add i32 %ix, %vx
  %vry0 = add i32 %iy, %vy
  br label %vy_t
vy_t:
  %vt = phi i32 [ 0, %vy_xb ], [ %vt_n, %vy_t ]
  %vsum = phi i32 [ 0, %vy_xb ], [ %vsum_n, %vy_t ]
  %vt_m3 = sub i32 %vt, 3
  %vry = add i32 %vry0, %vt_m3
  %vpv = call i32 @avm_mc_load_clamp(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, i32 %vrx, i32 %vry)
  %vt64 = zext i32 %vt to i64
  %vfp = getelementptr inbounds i16, ptr %yf, i64 %vt64
  %vf16 = load i16, ptr %vfp, align 2
  %vf = sext i16 %vf16 to i32
  %vpr = mul nsw i32 %vpv, %vf
  %vsum_n = add nsw i32 %vsum, %vpr
  %vt_n = add i32 %vt, 1
  %vt_c = icmp slt i32 %vt_n, 8
  br i1 %vt_c, label %vy_t, label %vy_st
vy_st:
  %vrnd = add nsw i32 %vsum_n, 4
  %vsh  = ashr i32 %vrnd, 3
  %v16  = trunc i32 %vsh to i16
  %vdo = mul i32 %vy, %bw
  %vdi = add i32 %vdo, %vx
  %vdi64 = sext i32 %vdi to i64
  %vdp = getelementptr inbounds i16, ptr %dst16, i64 %vdi64
  store i16 %v16, ptr %vdp, align 2
  %vx_n = add i32 %vx, 1
  br label %vy_x
vy_yn:
  %vy_n = add i32 %vy, 1
  br label %vy_y

do_2d:
  %mh = add i32 %bh, 7
  %d2_x0 = icmp sge i32 %ix, 3
  %d2_y0 = icmp sge i32 %iy, 3
  %d2_xe = add i32 %ix, %bw
  %d2_xe4 = add i32 %d2_xe, 4
  %d2_ye = add i32 %iy, %bh
  %d2_ye4 = add i32 %d2_ye, 4
  %d2_x1 = icmp sle i32 %d2_xe4, %ref_w
  %d2_y1 = icmp sle i32 %d2_ye4, %ref_h
  %d2_ok0 = and i1 %ok_m4, %d2_x0
  %d2_ok1 = and i1 %d2_y0, %d2_x1
  %d2_ok2 = and i1 %d2_ok0, %d2_ok1
  %d2_fast = and i1 %d2_ok2, %d2_y1
  br i1 %d2_fast, label %do_2d_fast, label %do_2d_pad_chk
do_2d_fast:
  %d2_ix3 = sub i32 %ix, 3
  %d2_iy3 = sub i32 %iy, 3
  %d2_o0  = mul i32 %d2_iy3, %ref_stride
  %d2_o   = add i32 %d2_o0, %d2_ix3
  %d2_o64 = sext i32 %d2_o to i64
  %d2_sp  = getelementptr inbounds i8, ptr %ref, i64 %d2_o64
  call void @avm_prep_h_fast(ptr %d2_sp, i32 %ref_stride, ptr %mid, i32 %bw, i32 %mh, ptr %xf)
  call void @avm_prep_2dv_fast(ptr %mid, ptr %dst16, i32 %bw, i32 %bh, ptr %yf)
  ret void
do_2d_pad_chk:
  br i1 %pad_ok, label %do_2d_pad, label %d2h_y
do_2d_pad:
  %d2_px0 = sub i32 %ix, 3
  %d2_py0 = sub i32 %iy, 3
  %d2_pw  = add i32 %bw, 7
  call void @avm_mc_pad_rect(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, ptr %pad_buf, i32 72, i32 %d2_px0, i32 %d2_py0, i32 %d2_pw, i32 %mh)
  call void @avm_prep_h_fast(ptr %pad_buf, i32 72, ptr %mid, i32 %bw, i32 %mh, ptr %xf)
  call void @avm_prep_2dv_fast(ptr %mid, ptr %dst16, i32 %bw, i32 %bh, ptr %yf)
  ret void
d2h_y:
  %dhy = phi i32 [ 0, %do_2d_pad_chk ], [ %dhy_n, %d2h_yn ]
  %d2h_yd = icmp sge i32 %dhy, %mh
  br i1 %d2h_yd, label %d2v_i, label %d2h_x
d2h_x:
  %dhx = phi i32 [ 0, %d2h_y ], [ %dhx_n, %d2h_st ]
  %d2h_xd = icmp sge i32 %dhx, %bw
  br i1 %d2h_xd, label %d2h_yn, label %d2h_xb
d2h_xb:
  %dhy_m3 = sub i32 %dhy, 3
  %d2ry = add i32 %iy, %dhy_m3
  %d2rx0 = add i32 %ix, %dhx
  br label %d2h_t
d2h_t:
  %dht = phi i32 [ 0, %d2h_xb ], [ %dht_n, %d2h_t ]
  %dhsum = phi i32 [ 0, %d2h_xb ], [ %dhsum_n, %d2h_t ]
  %dht_m3 = sub i32 %dht, 3
  %d2rx = add i32 %d2rx0, %dht_m3
  %d2pv = call i32 @avm_mc_load_clamp(ptr %ref, i32 %ref_stride, i32 %ref_w, i32 %ref_h, i32 %d2rx, i32 %d2ry)
  %dht64 = zext i32 %dht to i64
  %dhfp = getelementptr inbounds i16, ptr %xf, i64 %dht64
  %dhf16 = load i16, ptr %dhfp, align 2
  %dhf = sext i16 %dhf16 to i32
  %dhpr = mul nsw i32 %d2pv, %dhf
  %dhsum_n = add nsw i32 %dhsum, %dhpr
  %dht_n = add i32 %dht, 1
  %dht_c = icmp slt i32 %dht_n, 8
  br i1 %dht_c, label %d2h_t, label %d2h_st
d2h_st:
  %dhrnd = add nsw i32 %dhsum_n, 4
  %dhsh  = ashr i32 %dhrnd, 3
  %dh16  = trunc i32 %dhsh to i16
  %dho = mul i32 %dhy, %bw
  %dhi = add i32 %dho, %dhx
  %dhi64 = sext i32 %dhi to i64
  %dhp = getelementptr inbounds [4608 x i16], ptr %mid, i64 0, i64 %dhi64
  store i16 %dh16, ptr %dhp, align 2
  %dhx_n = add i32 %dhx, 1
  br label %d2h_x
d2h_yn:
  %dhy_n = add i32 %dhy, 1
  br label %d2h_y

d2v_i:
  br label %d2v_y
d2v_y:
  %dvy = phi i32 [ 0, %d2v_i ], [ %dvy_n, %d2v_yn ]
  %d2v_yd = icmp sge i32 %dvy, %bh
  br i1 %d2v_yd, label %exit, label %d2v_x
d2v_x:
  %dvx = phi i32 [ 0, %d2v_y ], [ %dvx_n, %d2v_st ]
  %d2v_xd = icmp sge i32 %dvx, %bw
  br i1 %d2v_xd, label %d2v_yn, label %d2v_xb
d2v_xb:
  br label %d2v_t
d2v_t:
  %dvt = phi i32 [ 0, %d2v_xb ], [ %dvt_n, %d2v_t ]
  %dvsum = phi i32 [ 0, %d2v_xb ], [ %dvsum_n, %d2v_t ]
  %dmy = add i32 %dvy, %dvt
  %dmo = mul i32 %dmy, %bw
  %dmi = add i32 %dmo, %dvx
  %dmi64 = sext i32 %dmi to i64
  %dmp = getelementptr inbounds [4608 x i16], ptr %mid, i64 0, i64 %dmi64
  %dmv16 = load i16, ptr %dmp, align 2
  %dmv = sext i16 %dmv16 to i32
  %dvt64 = zext i32 %dvt to i64
  %dvfp = getelementptr inbounds i16, ptr %yf, i64 %dvt64
  %dvf16 = load i16, ptr %dvfp, align 2
  %dvf = sext i16 %dvf16 to i32
  %dvpr = mul nsw i32 %dmv, %dvf
  %dvsum_n = add nsw i32 %dvsum, %dvpr
  %dvt_n = add i32 %dvt, 1
  %dvt_c = icmp slt i32 %dvt_n, 8
  br i1 %dvt_c, label %d2v_t, label %d2v_st
d2v_st:
  %dvrnd = add nsw i32 %dvsum_n, 64
  %dvsh  = ashr i32 %dvrnd, 7
  %dv16  = trunc i32 %dvsh to i16
  %dvo = mul i32 %dvy, %bw
  %dvi = add i32 %dvo, %dvx
  %dvi64 = sext i32 %dvi to i64
  %dvp = getelementptr inbounds i16, ptr %dst16, i64 %dvi64
  store i16 %dv16, ptr %dvp, align 2
  %dvx_n = add i32 %dvx, 1
  br label %d2v_x
d2v_yn:
  %dvy_n = add i32 %dvy, 1
  br label %d2v_y

exit:
  ret void
}


define void @avm_v15_avg_prep_8bit(ptr %dst, i32 %ds, ptr %p0, ptr %p1, i32 %bw, i32 %bh) {
entry:
  %ds64 = sext i32 %ds to i64
  %bw64 = zext i32 %bw to i64
  %m7   = and i32 %bw, 7
  %ok8  = icmp eq i32 %m7, 0
  br i1 %ok8, label %y8, label %chk4
chk4:
  %is4  = icmp eq i32 %bw, 4
  br i1 %is4, label %y4, label %yl
y8:
  %ry8 = phi i32 [ 0, %entry ], [ %ry8n, %y8n ]
  %q08 = phi ptr [ %p0, %entry ], [ %q08n, %y8n ]
  %q18 = phi ptr [ %p1, %entry ], [ %q18n, %y8n ]
  %dd8 = phi ptr [ %dst, %entry ], [ %dd8n, %y8n ]
  %y8d = icmp sge i32 %ry8, %bh
  br i1 %y8d, label %exit, label %x8
x8:
  %rx8 = phi i32 [ 0, %y8 ], [ %rx8n, %x8b ]
  %x8d = icmp sge i32 %rx8, %bw
  br i1 %x8d, label %y8n, label %x8b
x8b:
  %rx8_64 = zext i32 %rx8 to i64
  %pp08 = getelementptr inbounds i16, ptr %q08, i64 %rx8_64
  %pp18 = getelementptr inbounds i16, ptr %q18, i64 %rx8_64
  %pd8  = getelementptr inbounds i8,  ptr %dd8, i64 %rx8_64
  %a0 = load <8 x i16>, ptr %pp08, align 2
  %a1 = load <8 x i16>, ptr %pp18, align 2
  %as0 = add nsw <8 x i16> %a0, %a1
  %as1 = add nsw <8 x i16> %as0, <i16 16, i16 16, i16 16, i16 16, i16 16, i16 16, i16 16, i16 16>
  %as2 = ashr <8 x i16> %as1, <i16 5, i16 5, i16 5, i16 5, i16 5, i16 5, i16 5, i16 5>
  %ac0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %as2, <8 x i16> zeroinitializer)
  %ac1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %ac0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %ao8 = trunc <8 x i16> %ac1 to <8 x i8>
  store <8 x i8> %ao8, ptr %pd8, align 1
  %rx8n = add nuw nsw i32 %rx8, 8
  br label %x8
y8n:
  %q08n = getelementptr inbounds i16, ptr %q08, i64 %bw64
  %q18n = getelementptr inbounds i16, ptr %q18, i64 %bw64
  %dd8n = getelementptr inbounds i8,  ptr %dd8, i64 %ds64
  %ry8n = add nuw nsw i32 %ry8, 1
  br label %y8
y4:
  %ry4 = phi i32 [ 0, %chk4 ], [ %ry4n, %y4b ]
  %q04 = phi ptr [ %p0, %chk4 ], [ %q04n, %y4b ]
  %q14 = phi ptr [ %p1, %chk4 ], [ %q14n, %y4b ]
  %dd4 = phi ptr [ %dst, %chk4 ], [ %dd4n, %y4b ]
  %y4d = icmp sge i32 %ry4, %bh
  br i1 %y4d, label %exit, label %y4b
y4b:
  %b0 = load <4 x i16>, ptr %q04, align 2
  %b1 = load <4 x i16>, ptr %q14, align 2
  %bs0 = add nsw <4 x i16> %b0, %b1
  %bs1 = add nsw <4 x i16> %bs0, <i16 16, i16 16, i16 16, i16 16>
  %bs2 = ashr <4 x i16> %bs1, <i16 5, i16 5, i16 5, i16 5>
  %bc0 = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %bs2, <4 x i16> zeroinitializer)
  %bc1 = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %bc0, <4 x i16> <i16 255, i16 255, i16 255, i16 255>)
  %bo8 = trunc <4 x i16> %bc1 to <4 x i8>
  store <4 x i8> %bo8, ptr %dd4, align 1
  %q04n = getelementptr inbounds i16, ptr %q04, i64 %bw64
  %q14n = getelementptr inbounds i16, ptr %q14, i64 %bw64
  %dd4n = getelementptr inbounds i8,  ptr %dd4, i64 %ds64
  %ry4n = add nuw nsw i32 %ry4, 1
  br label %y4
yl:
  %y = phi i32 [ 0, %chk4 ], [ %yn, %ynext ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %exit, label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xb ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %ynext, label %xb
xb:
  %po0 = mul i32 %y, %bw
  %pi  = add i32 %po0, %x
  %pi64 = sext i32 %pi to i64
  %pp0 = getelementptr inbounds i16, ptr %p0, i64 %pi64
  %pp1 = getelementptr inbounds i16, ptr %p1, i64 %pi64
  %v0_16 = load i16, ptr %pp0, align 2
  %v1_16 = load i16, ptr %pp1, align 2
  %v0 = sext i16 %v0_16 to i32
  %v1 = sext i16 %v1_16 to i32
  %s0 = add nsw i32 %v0, %v1
  %s1 = add nsw i32 %s0, 16
  %s2 = ashr i32 %s1, 5
  %c0 = call i32 @llvm.smax.i32(i32 %s2, i32 0)
  %c1 = call i32 @llvm.smin.i32(i32 %c0, i32 255)
  %o8 = trunc i32 %c1 to i8
  %do0 = mul i32 %y, %ds
  %di  = add i32 %do0, %x
  %di64 = sext i32 %di to i64
  %dp = getelementptr inbounds i8, ptr %dst, i64 %di64
  store i8 %o8, ptr %dp, align 1
  %xn = add i32 %x, 1
  br label %xl
ynext:
  %yn = add i32 %y, 1
  br label %yl
exit:
  ret void
}


; Normative AV2 CWP weighted compound average (dav2d/src/mc_tmpl.c:831-851, PREP_BIAS=0, intermediate_bits=4)
; dst[x] = clamp((p0[x]*wt + p1[x]*(16-wt) + 128) >> 8, 0, 255); fast-paths wt==8 to avg_prep_8bit.
define void @avm_v15_wtd_avg_prep_8bit(ptr %dst, i32 %ds, ptr %p0, ptr %p1, i32 %bw, i32 %bh, i32 %wt) {
entry:
  %is_eq8 = icmp eq i32 %wt, 8
  br i1 %is_eq8, label %fast_avg, label %wtd_go
fast_avg:
  tail call void @avm_v15_avg_prep_8bit(ptr %dst, i32 %ds, ptr %p0, ptr %p1, i32 %bw, i32 %bh)
  ret void
wtd_go:
  %w1 = sub i32 16, %wt
  %ds64 = sext i32 %ds to i64
  %bw64 = zext i32 %bw to i64
  %m7 = and i32 %bw, 7
  %ok8 = icmp eq i32 %m7, 0
  br i1 %ok8, label %v8_init, label %chk4
v8_init:
  %w0_i = insertelement <8 x i32> poison, i32 %wt, i64 0
  %w0_v = shufflevector <8 x i32> %w0_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %w1_i = insertelement <8 x i32> poison, i32 %w1, i64 0
  %w1_v = shufflevector <8 x i32> %w1_i, <8 x i32> poison, <8 x i32> zeroinitializer
  br label %y8
y8:
  %ry8 = phi i32 [ 0, %v8_init ], [ %ry8n, %y8n ]
  %q08 = phi ptr [ %p0, %v8_init ], [ %q08n, %y8n ]
  %q18 = phi ptr [ %p1, %v8_init ], [ %q18n, %y8n ]
  %dd8 = phi ptr [ %dst, %v8_init ], [ %dd8n, %y8n ]
  %y8d = icmp sge i32 %ry8, %bh
  br i1 %y8d, label %exit, label %x8
x8:
  %rx8 = phi i32 [ 0, %y8 ], [ %rx8n, %x8b ]
  %x8d = icmp sge i32 %rx8, %bw
  br i1 %x8d, label %y8n, label %x8b
x8b:
  %rx8_64 = zext i32 %rx8 to i64
  %pp08 = getelementptr inbounds i16, ptr %q08, i64 %rx8_64
  %pp18 = getelementptr inbounds i16, ptr %q18, i64 %rx8_64
  %pd8  = getelementptr inbounds i8,  ptr %dd8, i64 %rx8_64
  %a0_16 = load <8 x i16>, ptr %pp08, align 2
  %a1_16 = load <8 x i16>, ptr %pp18, align 2
  %a0 = sext <8 x i16> %a0_16 to <8 x i32>
  %a1 = sext <8 x i16> %a1_16 to <8 x i32>
  %m0 = mul nsw <8 x i32> %a0, %w0_v
  %m1 = mul nsw <8 x i32> %a1, %w1_v
  %s0 = add nsw <8 x i32> %m0, %m1
  %s1 = add nsw <8 x i32> %s0, <i32 128, i32 128, i32 128, i32 128, i32 128, i32 128, i32 128, i32 128>
  %s2 = ashr <8 x i32> %s1, <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %ge0 = icmp sgt <8 x i32> %s2, zeroinitializer
  %c0  = select <8 x i1> %ge0, <8 x i32> %s2, <8 x i32> zeroinitializer
  %le2 = icmp slt <8 x i32> %c0, <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>
  %c1  = select <8 x i1> %le2, <8 x i32> %c0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>
  %o8  = trunc <8 x i32> %c1 to <8 x i8>
  store <8 x i8> %o8, ptr %pd8, align 1
  %rx8n = add nuw nsw i32 %rx8, 8
  br label %x8
y8n:
  %q08n = getelementptr inbounds i16, ptr %q08, i64 %bw64
  %q18n = getelementptr inbounds i16, ptr %q18, i64 %bw64
  %dd8n = getelementptr inbounds i8,  ptr %dd8, i64 %ds64
  %ry8n = add nuw nsw i32 %ry8, 1
  br label %y8
chk4:
  %is4 = icmp eq i32 %bw, 4
  br i1 %is4, label %v4_init, label %yl
v4_init:
  %w04_i = insertelement <4 x i32> poison, i32 %wt, i64 0
  %w04_v = shufflevector <4 x i32> %w04_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %w14_i = insertelement <4 x i32> poison, i32 %w1, i64 0
  %w14_v = shufflevector <4 x i32> %w14_i, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %y4
y4:
  %ry4 = phi i32 [ 0, %v4_init ], [ %ry4n, %y4b ]
  %q04 = phi ptr [ %p0, %v4_init ], [ %q04n, %y4b ]
  %q14 = phi ptr [ %p1, %v4_init ], [ %q14n, %y4b ]
  %dd4 = phi ptr [ %dst, %v4_init ], [ %dd4n, %y4b ]
  %y4d = icmp sge i32 %ry4, %bh
  br i1 %y4d, label %exit, label %y4b
y4b:
  %b0_16 = load <4 x i16>, ptr %q04, align 2
  %b1_16 = load <4 x i16>, ptr %q14, align 2
  %b0 = sext <4 x i16> %b0_16 to <4 x i32>
  %b1 = sext <4 x i16> %b1_16 to <4 x i32>
  %n0 = mul nsw <4 x i32> %b0, %w04_v
  %n1 = mul nsw <4 x i32> %b1, %w14_v
  %t0 = add nsw <4 x i32> %n0, %n1
  %t1 = add nsw <4 x i32> %t0, <i32 128, i32 128, i32 128, i32 128>
  %t2 = ashr <4 x i32> %t1, <i32 8, i32 8, i32 8, i32 8>
  %g4 = icmp sgt <4 x i32> %t2, zeroinitializer
  %k0 = select <4 x i1> %g4, <4 x i32> %t2, <4 x i32> zeroinitializer
  %l4 = icmp slt <4 x i32> %k0, <i32 255, i32 255, i32 255, i32 255>
  %k1 = select <4 x i1> %l4, <4 x i32> %k0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>
  %bo4 = trunc <4 x i32> %k1 to <4 x i8>
  store <4 x i8> %bo4, ptr %dd4, align 1
  %q04n = getelementptr inbounds i16, ptr %q04, i64 4
  %q14n = getelementptr inbounds i16, ptr %q14, i64 4
  %dd4n = getelementptr inbounds i8,  ptr %dd4, i64 %ds64
  %ry4n = add nuw nsw i32 %ry4, 1
  br label %y4
yl:
  %y = phi i32 [ 0, %chk4 ], [ %yn, %ynext ]
  %yd = icmp sge i32 %y, %bh
  br i1 %yd, label %exit, label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xb ]
  %xd = icmp sge i32 %x, %bw
  br i1 %xd, label %ynext, label %xb
xb:
  %po0 = mul i32 %y, %bw
  %pi = add i32 %po0, %x
  %pi64 = sext i32 %pi to i64
  %pp0 = getelementptr inbounds i16, ptr %p0, i64 %pi64
  %pp1 = getelementptr inbounds i16, ptr %p1, i64 %pi64
  %v0_16 = load i16, ptr %pp0, align 2
  %v1_16 = load i16, ptr %pp1, align 2
  %v0 = sext i16 %v0_16 to i32
  %v1 = sext i16 %v1_16 to i32
  %p0w = mul nsw i32 %v0, %wt
  %p1w = mul nsw i32 %v1, %w1
  %ss0 = add nsw i32 %p0w, %p1w
  %ss1 = add nsw i32 %ss0, 128
  %ss2 = ashr i32 %ss1, 8
  %sc0 = call i32 @llvm.smax.i32(i32 %ss2, i32 0)
  %sc1 = call i32 @llvm.smin.i32(i32 %sc0, i32 255)
  %so8 = trunc i32 %sc1 to i8
  %do0 = mul i32 %y, %ds
  %di = add i32 %do0, %x
  %di64 = sext i32 %di to i64
  %dp = getelementptr inbounds i8, ptr %dst, i64 %di64
  store i8 %so8, ptr %dp, align 1
  %xn = add i32 %x, 1
  br label %xl
ynext:
  %yn = add i32 %y, 1
  br label %yl
exit:
  ret void
}


; ============================================================================
; AV2 In-Loop CDEF (Constrained Directional Enhancement Filter, 100% bit-exact)
; Matches dav2d/src/cdef_tmpl.c + dav2d/src/cdef_apply_tmpl.c
; ============================================================================

@avm_cdef_dirs = private constant [24 x i8] [
  i8 12, i8 24,   ; idx 0  (dir 6)
  i8 12, i8 23,   ; idx 1  (dir 7)
  i8 -11, i8 -22, ; idx 2  (dir 0)
  i8 1,  i8 -10,  ; idx 3  (dir 1)
  i8 1,  i8 2,    ; idx 4  (dir 2)
  i8 1,  i8 14,   ; idx 5  (dir 3)
  i8 13, i8 26,   ; idx 6  (dir 4)
  i8 12, i8 25,   ; idx 7  (dir 5)
  i8 12, i8 24,   ; idx 8  (dir 6)
  i8 12, i8 23,   ; idx 9  (dir 7)
  i8 -11, i8 -22, ; idx 10 (dir 0)
  i8 1,  i8 -10   ; idx 11 (dir 1)
], align 1

@avm_cdef_div_tbl = private constant [7 x i32] [
  i32 840, i32 420, i32 280, i32 210, i32 168, i32 140, i32 120
], align 4

@avm_cdef_dy = private constant [24 x i8] [
  i8 1, i8 2,   i8 1, i8 2,
  i8 -1, i8 -2, i8 0, i8 -1,
  i8 0, i8 0,   i8 0, i8 1,
  i8 1, i8 2,   i8 1, i8 2,
  i8 1, i8 2,   i8 1, i8 2,
  i8 -1, i8 -2, i8 0, i8 -1
], align 1

@avm_cdef_dx = private constant [24 x i8] [
  i8 0, i8 0,   i8 0, i8 -1,
  i8 1, i8 2,   i8 1, i8 2,
  i8 1, i8 2,   i8 1, i8 2,
  i8 1, i8 2,   i8 0, i8 1,
  i8 0, i8 0,   i8 0, i8 -1,
  i8 1, i8 2,   i8 1, i8 2
], align 1

define internal <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %diff, <8 x i16> %th, <8 x i16> %sh) alwaysinline {
entry:
  %ad  = call <8 x i16> @llvm.abs.v8i16(<8 x i16> %diff, i1 false)
  %ash = lshr <8 x i16> %ad, %sh
  %t0  = sub <8 x i16> %th, %ash
  %t1  = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t0, <8 x i16> zeroinitializer)
  %m   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %ad, <8 x i16> %t1)
  %neg = icmp slt <8 x i16> %diff, zeroinitializer
  %nm  = sub <8 x i16> zeroinitializer, %m
  %res = select <8 x i1> %neg, <8 x i16> %nm, <8 x i16> %m
  ret <8 x i16> %res
}

; Fast <8 x i16> NEON SIMD interior 8x8 CDEF filter (bx>=2, by>=2, bx+10<=pw, by+10<=ph, pri>0 && sec>0)
define internal void @avm_v15_cdef_filter_8x8_simd(
    ptr %dst, i32 %dst_st, ptr %src, i32 %src_st,
    i32 %bx, i32 %by, i32 %pri_str, i32 %sec_str, i32 %dir, i32 %damping) {
entry:
  %st_s = sext i32 %src_st to i64
  %st_d = sext i32 %dst_st to i64
  %pri_tap0 = and i32 %pri_str, 1
  %pri_tap  = sub i32 4, %pri_tap0
  %ptap1_0  = and i32 %pri_tap, 3
  %ptap1    = or i32 %ptap1_0, 2
  %plz      = call i32 @llvm.ctlz.i32(i32 %pri_str, i1 true)
  %plg      = sub i32 31, %plz
  %psh0     = sub i32 %damping, %plg
  %pri_sh   = call i32 @llvm.smax.i32(i32 %psh0, i32 0)
  %slz      = call i32 @llvm.ctlz.i32(i32 %sec_str, i1 true)
  %slg      = sub i32 31, %slz
  %sec_sh   = sub i32 %damping, %slg

  %pstr16 = trunc i32 %pri_str to i16
  %sstr16 = trunc i32 %sec_str to i16
  %psh16  = trunc i32 %pri_sh to i16
  %ssh16  = trunc i32 %sec_sh to i16
  %pt0_16 = trunc i32 %pri_tap to i16
  %pt1_16 = trunc i32 %ptap1 to i16
  %v_pstr0 = insertelement <8 x i16> poison, i16 %pstr16, i32 0
  %v_pstr  = shufflevector <8 x i16> %v_pstr0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_sstr0 = insertelement <8 x i16> poison, i16 %sstr16, i32 0
  %v_sstr  = shufflevector <8 x i16> %v_sstr0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_psh0  = insertelement <8 x i16> poison, i16 %psh16, i32 0
  %v_psh   = shufflevector <8 x i16> %v_psh0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_ssh0  = insertelement <8 x i16> poison, i16 %ssh16, i32 0
  %v_ssh   = shufflevector <8 x i16> %v_ssh0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_pt0_0 = insertelement <8 x i16> poison, i16 %pt0_16, i32 0
  %v_pt0   = shufflevector <8 x i16> %v_pt0_0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_pt1_0 = insertelement <8 x i16> poison, i16 %pt1_16, i32 0
  %v_pt1   = shufflevector <8 x i16> %v_pt1_0, <8 x i16> poison, <8 x i32> zeroinitializer

  ; Compute 6 byte offsets in src: op0, op1 (dir+2), os10, os11 (dir+4), os20, os21 (dir)
  %dp_i = add i32 %dir, 2
  %ds1_i = add i32 %dir, 4
  %dp_b = shl i32 %dp_i, 1
  %ds1_b = shl i32 %ds1_i, 1
  %ds2_b = shl i32 %dir, 1
  %dp_b1 = add i32 %dp_b, 1
  %ds1_b1 = add i32 %ds1_b, 1
  %ds2_b1 = add i32 %ds2_b, 1

  %yp0 = load i8, ptr getelementptr inbounds ([24 x i8], ptr @avm_cdef_dy, i64 0, i32 0), align 1
  %py_p0  = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %dp_b
  %px_p0  = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %dp_b
  %py_p1  = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %dp_b1
  %px_p1  = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %dp_b1
  %py_s10 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds1_b
  %px_s10 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds1_b
  %py_s11 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds1_b1
  %px_s11 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds1_b1
  %py_s20 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds2_b
  %px_s20 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds2_b
  %py_s21 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds2_b1
  %px_s21 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds2_b1

  %dy_p0 = load i8, ptr %py_p0, align 1
  %dx_p0 = load i8, ptr %px_p0, align 1
  %dy_p1 = load i8, ptr %py_p1, align 1
  %dx_p1 = load i8, ptr %px_p1, align 1
  %dy_s10 = load i8, ptr %py_s10, align 1
  %dx_s10 = load i8, ptr %px_s10, align 1
  %dy_s11 = load i8, ptr %py_s11, align 1
  %dx_s11 = load i8, ptr %px_s11, align 1
  %dy_s20 = load i8, ptr %py_s20, align 1
  %dx_s20 = load i8, ptr %px_s20, align 1
  %dy_s21 = load i8, ptr %py_s21, align 1
  %dx_s21 = load i8, ptr %px_s21, align 1

  %yp0_64 = sext i8 %dy_p0 to i64
  %xp0_64 = sext i8 %dx_p0 to i64
  %op0_0  = mul i64 %yp0_64, %st_s
  %op0    = add i64 %op0_0, %xp0_64
  %nop0   = sub i64 0, %op0

  %yp1_64 = sext i8 %dy_p1 to i64
  %xp1_64 = sext i8 %dx_p1 to i64
  %op1_0  = mul i64 %yp1_64, %st_s
  %op1    = add i64 %op1_0, %xp1_64
  %nop1   = sub i64 0, %op1

  %ys10_64 = sext i8 %dy_s10 to i64
  %xs10_64 = sext i8 %dx_s10 to i64
  %os10_0  = mul i64 %ys10_64, %st_s
  %os10    = add i64 %os10_0, %xs10_64
  %nos10   = sub i64 0, %os10

  %ys11_64 = sext i8 %dy_s11 to i64
  %xs11_64 = sext i8 %dx_s11 to i64
  %os11_0  = mul i64 %ys11_64, %st_s
  %os11    = add i64 %os11_0, %xs11_64
  %nos11   = sub i64 0, %os11

  %ys20_64 = sext i8 %dy_s20 to i64
  %xs20_64 = sext i8 %dx_s20 to i64
  %os20_0  = mul i64 %ys20_64, %st_s
  %os20    = add i64 %os20_0, %xs20_64
  %nos20   = sub i64 0, %os20

  %ys21_64 = sext i8 %dy_s21 to i64
  %xs21_64 = sext i8 %dx_s21 to i64
  %os21_0  = mul i64 %ys21_64, %st_s
  %os21    = add i64 %os21_0, %xs21_64
  %nos21   = sub i64 0, %os21

  %by64 = zext i32 %by to i64
  %bx64 = zext i32 %bx to i64
  %sb0  = mul i64 %by64, %st_s
  %sb   = add i64 %sb0, %bx64
  %db0  = mul i64 %by64, %st_d
  %db   = add i64 %db0, %bx64
  %ps_base = getelementptr inbounds i8, ptr %src, i64 %sb
  %pd_base = getelementptr inbounds i8, ptr %dst, i64 %db
  br label %row_l

row_l:
  %y = phi i32 [ 0, %entry ], [ %yn, %row_l ]
  %y64 = zext i32 %y to i64
  %ro_s = mul i64 %y64, %st_s
  %ro_d = mul i64 %y64, %st_d
  %ps   = getelementptr inbounds i8, ptr %ps_base, i64 %ro_s
  %pd   = getelementptr inbounds i8, ptr %pd_base, i64 %ro_d
  %px8  = load <8 x i8>, ptr %ps, align 1
  %px   = zext <8 x i8> %px8 to <8 x i16>

  ; Primary k=0
  %p0a_p = getelementptr inbounds i8, ptr %ps, i64 %op0
  %p0b_p = getelementptr inbounds i8, ptr %ps, i64 %nop0
  %p0a8  = load <8 x i8>, ptr %p0a_p, align 1
  %p0b8  = load <8 x i8>, ptr %p0b_p, align 1
  %p0a   = zext <8 x i8> %p0a8 to <8 x i16>
  %p0b   = zext <8 x i8> %p0b8 to <8 x i16>
  %d0a   = sub <8 x i16> %p0a, %px
  %d0b   = sub <8 x i16> %p0b, %px
  %c0a   = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %d0a, <8 x i16> %v_pstr, <8 x i16> %v_psh)
  %c0b   = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %d0b, <8 x i16> %v_pstr, <8 x i16> %v_psh)
  %sp0_0 = add <8 x i16> %c0a, %c0b
  %sp0   = mul <8 x i16> %sp0_0, %v_pt0
  %mn0   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %px, <8 x i16> %p0a)
  %mx0   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %px, <8 x i16> %p0a)
  %mn1   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn0, <8 x i16> %p0b)
  %mx1   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx0, <8 x i16> %p0b)

  ; Primary k=1
  %p1a_p = getelementptr inbounds i8, ptr %ps, i64 %op1
  %p1b_p = getelementptr inbounds i8, ptr %ps, i64 %nop1
  %p1a8  = load <8 x i8>, ptr %p1a_p, align 1
  %p1b8  = load <8 x i8>, ptr %p1b_p, align 1
  %p1a   = zext <8 x i8> %p1a8 to <8 x i16>
  %p1b   = zext <8 x i8> %p1b8 to <8 x i16>
  %d1a   = sub <8 x i16> %p1a, %px
  %d1b   = sub <8 x i16> %p1b, %px
  %c1a   = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %d1a, <8 x i16> %v_pstr, <8 x i16> %v_psh)
  %c1b   = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %d1b, <8 x i16> %v_pstr, <8 x i16> %v_psh)
  %sp1_0 = add <8 x i16> %c1a, %c1b
  %sp1   = mul <8 x i16> %sp1_0, %v_pt1
  %mn2   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn1, <8 x i16> %p1a)
  %mx2   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx1, <8 x i16> %p1a)
  %mn3   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn2, <8 x i16> %p1b)
  %mx3   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx2, <8 x i16> %p1b)

  ; Secondary k=0 (tap=2)
  %s0a_p = getelementptr inbounds i8, ptr %ps, i64 %os10
  %s0b_p = getelementptr inbounds i8, ptr %ps, i64 %nos10
  %s0c_p = getelementptr inbounds i8, ptr %ps, i64 %os20
  %s0d_p = getelementptr inbounds i8, ptr %ps, i64 %nos20
  %s0a8  = load <8 x i8>, ptr %s0a_p, align 1
  %s0b8  = load <8 x i8>, ptr %s0b_p, align 1
  %s0c8  = load <8 x i8>, ptr %s0c_p, align 1
  %s0d8  = load <8 x i8>, ptr %s0d_p, align 1
  %s0a   = zext <8 x i8> %s0a8 to <8 x i16>
  %s0b   = zext <8 x i8> %s0b8 to <8 x i16>
  %s0c   = zext <8 x i8> %s0c8 to <8 x i16>
  %s0d   = zext <8 x i8> %s0d8 to <8 x i16>
  %ds0a  = sub <8 x i16> %s0a, %px
  %ds0b  = sub <8 x i16> %s0b, %px
  %ds0c  = sub <8 x i16> %s0c, %px
  %ds0d  = sub <8 x i16> %s0d, %px
  %cs0a  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds0a, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs0b  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds0b, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs0c  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds0c, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs0d  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds0d, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %ss0_0 = add <8 x i16> %cs0a, %cs0b
  %ss0_1 = add <8 x i16> %cs0c, %cs0d
  %ss0_2 = add <8 x i16> %ss0_0, %ss0_1
  %ss0   = shl <8 x i16> %ss0_2, <i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1>
  %mn4   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn3, <8 x i16> %s0a)
  %mx4   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx3, <8 x i16> %s0a)
  %mn5   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn4, <8 x i16> %s0b)
  %mx5   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx4, <8 x i16> %s0b)
  %mn6   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn5, <8 x i16> %s0c)
  %mx6   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx5, <8 x i16> %s0c)
  %mn7   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn6, <8 x i16> %s0d)
  %mx7   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx6, <8 x i16> %s0d)

  ; Secondary k=1 (tap=1)
  %s1a_p = getelementptr inbounds i8, ptr %ps, i64 %os11
  %s1b_p = getelementptr inbounds i8, ptr %ps, i64 %nos11
  %s1c_p = getelementptr inbounds i8, ptr %ps, i64 %os21
  %s1d_p = getelementptr inbounds i8, ptr %ps, i64 %nos21
  %s1a8  = load <8 x i8>, ptr %s1a_p, align 1
  %s1b8  = load <8 x i8>, ptr %s1b_p, align 1
  %s1c8  = load <8 x i8>, ptr %s1c_p, align 1
  %s1d8  = load <8 x i8>, ptr %s1d_p, align 1
  %s1a   = zext <8 x i8> %s1a8 to <8 x i16>
  %s1b   = zext <8 x i8> %s1b8 to <8 x i16>
  %s1c   = zext <8 x i8> %s1c8 to <8 x i16>
  %s1d   = zext <8 x i8> %s1d8 to <8 x i16>
  %ds1a  = sub <8 x i16> %s1a, %px
  %ds1b  = sub <8 x i16> %s1b, %px
  %ds1c  = sub <8 x i16> %s1c, %px
  %ds1d  = sub <8 x i16> %s1d, %px
  %cs1a  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds1a, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs1b  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds1b, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs1c  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds1c, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs1d  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds1d, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %ss1_0 = add <8 x i16> %cs1a, %cs1b
  %ss1_1 = add <8 x i16> %cs1c, %cs1d
  %ss1   = add <8 x i16> %ss1_0, %ss1_1
  %mn8   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn7, <8 x i16> %s1a)
  %mx8   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx7, <8 x i16> %s1a)
  %mn9   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn8, <8 x i16> %s1b)
  %mx9   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx8, <8 x i16> %s1b)
  %mn10  = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn9, <8 x i16> %s1c)
  %mx10  = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx9, <8 x i16> %s1c)
  %mn11  = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %mn10, <8 x i16> %s1d)
  %mx11  = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %mx10, <8 x i16> %s1d)

  %sum_p = add <8 x i16> %sp0, %sp1
  %sum_s = add <8 x i16> %ss0, %ss1
  %sum_f = add <8 x i16> %sum_p, %sum_s
  %s_neg = icmp slt <8 x i16> %sum_f, zeroinitializer
  %s_ni  = zext <8 x i1> %s_neg to <8 x i16>
  %s_a0  = sub <8 x i16> %sum_f, %s_ni
  %s_a1  = add <8 x i16> %s_a0, <i16 8, i16 8, i16 8, i16 8, i16 8, i16 8, i16 8, i16 8>
  %s_sh  = ashr <8 x i16> %s_a1, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %raw_o = add <8 x i16> %px, %s_sh
  %cl0   = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %raw_o, <8 x i16> %mn11)
  %cl1   = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %cl0, <8 x i16> %mx11)
  %out8  = trunc <8 x i16> %cl1 to <8 x i8>
  store <8 x i8> %out8, ptr %pd, align 1

  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, 8
  br i1 %yc, label %row_l, label %exit
exit:
  ret void
}


define internal <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %diff, <4 x i16> %th, <4 x i16> %sh) alwaysinline {
entry:
  %ad  = call <4 x i16> @llvm.abs.v4i16(<4 x i16> %diff, i1 false)
  %ash = lshr <4 x i16> %ad, %sh
  %t0  = sub <4 x i16> %th, %ash
  %t1  = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %t0, <4 x i16> zeroinitializer)
  %m   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %ad, <4 x i16> %t1)
  %neg = icmp slt <4 x i16> %diff, zeroinitializer
  %nm  = sub <4 x i16> zeroinitializer, %m
  %res = select <4 x i1> %neg, <4 x i16> %nm, <4 x i16> %m
  ret <4 x i16> %res
}

; Fast <8 x i16> NEON SIMD interior 8x8 CDEF secondary-only filter (pri==0, sec>0)
define internal void @avm_v15_cdef_filter_8x8_sec_simd(
    ptr %dst, i32 %dst_st, ptr %src, i32 %src_st,
    i32 %bx, i32 %by, i32 %sec_str, i32 %dir, i32 %damping) {
entry:
  %st_s = sext i32 %src_st to i64
  %st_d = sext i32 %dst_st to i64
  %slz      = call i32 @llvm.ctlz.i32(i32 %sec_str, i1 true)
  %slg      = sub i32 31, %slz
  %sec_sh   = sub i32 %damping, %slg
  %sstr16 = trunc i32 %sec_str to i16
  %ssh16  = trunc i32 %sec_sh to i16
  %v_sstr0 = insertelement <8 x i16> poison, i16 %sstr16, i32 0
  %v_sstr  = shufflevector <8 x i16> %v_sstr0, <8 x i16> poison, <8 x i32> zeroinitializer
  %v_ssh0  = insertelement <8 x i16> poison, i16 %ssh16, i32 0
  %v_ssh   = shufflevector <8 x i16> %v_ssh0, <8 x i16> poison, <8 x i32> zeroinitializer

  %ds1_i = add i32 %dir, 4
  %ds1_b = shl i32 %ds1_i, 1
  %ds2_b = shl i32 %dir, 1
  %ds1_b1 = add i32 %ds1_b, 1
  %ds2_b1 = add i32 %ds2_b, 1
  %py_s10 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds1_b
  %px_s10 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds1_b
  %py_s11 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds1_b1
  %px_s11 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds1_b1
  %py_s20 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds2_b
  %px_s20 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds2_b
  %py_s21 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds2_b1
  %px_s21 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds2_b1
  %dy_s10 = load i8, ptr %py_s10, align 1
  %dx_s10 = load i8, ptr %px_s10, align 1
  %dy_s11 = load i8, ptr %py_s11, align 1
  %dx_s11 = load i8, ptr %px_s11, align 1
  %dy_s20 = load i8, ptr %py_s20, align 1
  %dx_s20 = load i8, ptr %px_s20, align 1
  %dy_s21 = load i8, ptr %py_s21, align 1
  %dx_s21 = load i8, ptr %px_s21, align 1

  %ys10_64 = sext i8 %dy_s10 to i64
  %xs10_64 = sext i8 %dx_s10 to i64
  %os10_0  = mul i64 %ys10_64, %st_s
  %os10    = add i64 %os10_0, %xs10_64
  %nos10   = sub i64 0, %os10
  %ys11_64 = sext i8 %dy_s11 to i64
  %xs11_64 = sext i8 %dx_s11 to i64
  %os11_0  = mul i64 %ys11_64, %st_s
  %os11    = add i64 %os11_0, %xs11_64
  %nos11   = sub i64 0, %os11
  %ys20_64 = sext i8 %dy_s20 to i64
  %xs20_64 = sext i8 %dx_s20 to i64
  %os20_0  = mul i64 %ys20_64, %st_s
  %os20    = add i64 %os20_0, %xs20_64
  %nos20   = sub i64 0, %os20
  %ys21_64 = sext i8 %dy_s21 to i64
  %xs21_64 = sext i8 %dx_s21 to i64
  %os21_0  = mul i64 %ys21_64, %st_s
  %os21    = add i64 %os21_0, %xs21_64
  %nos21   = sub i64 0, %os21

  %by64 = zext i32 %by to i64
  %bx64 = zext i32 %bx to i64
  %sb0  = mul i64 %by64, %st_s
  %sb   = add i64 %sb0, %bx64
  %db0  = mul i64 %by64, %st_d
  %db   = add i64 %db0, %bx64
  %ps_base = getelementptr inbounds i8, ptr %src, i64 %sb
  %pd_base = getelementptr inbounds i8, ptr %dst, i64 %db
  br label %row_l

row_l:
  %y = phi i32 [ 0, %entry ], [ %yn, %row_l ]
  %y64 = zext i32 %y to i64
  %ro_s = mul i64 %y64, %st_s
  %ro_d = mul i64 %y64, %st_d
  %ps   = getelementptr inbounds i8, ptr %ps_base, i64 %ro_s
  %pd   = getelementptr inbounds i8, ptr %pd_base, i64 %ro_d
  %px8  = load <8 x i8>, ptr %ps, align 1
  %px   = zext <8 x i8> %px8 to <8 x i16>

  %s0a_p = getelementptr inbounds i8, ptr %ps, i64 %os10
  %s0b_p = getelementptr inbounds i8, ptr %ps, i64 %nos10
  %s0c_p = getelementptr inbounds i8, ptr %ps, i64 %os20
  %s0d_p = getelementptr inbounds i8, ptr %ps, i64 %nos20
  %s0a8  = load <8 x i8>, ptr %s0a_p, align 1
  %s0b8  = load <8 x i8>, ptr %s0b_p, align 1
  %s0c8  = load <8 x i8>, ptr %s0c_p, align 1
  %s0d8  = load <8 x i8>, ptr %s0d_p, align 1
  %s0a   = zext <8 x i8> %s0a8 to <8 x i16>
  %s0b   = zext <8 x i8> %s0b8 to <8 x i16>
  %s0c   = zext <8 x i8> %s0c8 to <8 x i16>
  %s0d   = zext <8 x i8> %s0d8 to <8 x i16>
  %ds0a  = sub <8 x i16> %s0a, %px
  %ds0b  = sub <8 x i16> %s0b, %px
  %ds0c  = sub <8 x i16> %s0c, %px
  %ds0d  = sub <8 x i16> %s0d, %px
  %cs0a  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds0a, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs0b  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds0b, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs0c  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds0c, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs0d  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds0d, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %ss0_0 = add <8 x i16> %cs0a, %cs0b
  %ss0_1 = add <8 x i16> %cs0c, %cs0d
  %ss0_2 = add <8 x i16> %ss0_0, %ss0_1
  %ss0   = shl <8 x i16> %ss0_2, <i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1>

  %s1a_p = getelementptr inbounds i8, ptr %ps, i64 %os11
  %s1b_p = getelementptr inbounds i8, ptr %ps, i64 %nos11
  %s1c_p = getelementptr inbounds i8, ptr %ps, i64 %os21
  %s1d_p = getelementptr inbounds i8, ptr %ps, i64 %nos21
  %s1a8  = load <8 x i8>, ptr %s1a_p, align 1
  %s1b8  = load <8 x i8>, ptr %s1b_p, align 1
  %s1c8  = load <8 x i8>, ptr %s1c_p, align 1
  %s1d8  = load <8 x i8>, ptr %s1d_p, align 1
  %s1a   = zext <8 x i8> %s1a8 to <8 x i16>
  %s1b   = zext <8 x i8> %s1b8 to <8 x i16>
  %s1c   = zext <8 x i8> %s1c8 to <8 x i16>
  %s1d   = zext <8 x i8> %s1d8 to <8 x i16>
  %ds1a  = sub <8 x i16> %s1a, %px
  %ds1b  = sub <8 x i16> %s1b, %px
  %ds1c  = sub <8 x i16> %s1c, %px
  %ds1d  = sub <8 x i16> %s1d, %px
  %cs1a  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds1a, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs1b  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds1b, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs1c  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds1c, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %cs1d  = call <8 x i16> @avm_cdef_constrain_v8i16(<8 x i16> %ds1d, <8 x i16> %v_sstr, <8 x i16> %v_ssh)
  %ss1_0 = add <8 x i16> %cs1a, %cs1b
  %ss1_1 = add <8 x i16> %cs1c, %cs1d
  %ss1   = add <8 x i16> %ss1_0, %ss1_1

  %sum_f = add <8 x i16> %ss0, %ss1
  %s_neg = icmp slt <8 x i16> %sum_f, zeroinitializer
  %s_ni  = zext <8 x i1> %s_neg to <8 x i16>
  %s_a0  = sub <8 x i16> %sum_f, %s_ni
  %s_a1  = add <8 x i16> %s_a0, <i16 8, i16 8, i16 8, i16 8, i16 8, i16 8, i16 8, i16 8>
  %s_sh  = ashr <8 x i16> %s_a1, <i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4, i16 4>
  %raw_o = add <8 x i16> %px, %s_sh
  %out8  = trunc <8 x i16> %raw_o to <8 x i8>
  store <8 x i8> %out8, ptr %pd, align 1

  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, 8
  br i1 %yc, label %row_l, label %exit
exit:
  ret void
}


; Fast <4 x i16> NEON SIMD interior 4x4 CDEF chroma filter (handles both pri>0&&sec>0 and pri==0&&sec>0)
define internal void @avm_v15_cdef_filter_4x4_simd(
    ptr %dst, i32 %dst_st, ptr %src, i32 %src_st,
    i32 %bx, i32 %by, i32 %pri_str, i32 %sec_str, i32 %dir, i32 %damping) {
entry:
  %st_s = sext i32 %src_st to i64
  %st_d = sext i32 %dst_st to i64
  %has_p = icmp ne i32 %pri_str, 0
  %pri_tap0 = and i32 %pri_str, 1
  %pri_tap  = sub i32 4, %pri_tap0
  %ptap1_0  = and i32 %pri_tap, 3
  %ptap1    = or i32 %ptap1_0, 2
  %ps_safe  = call i32 @llvm.smax.i32(i32 %pri_str, i32 1)
  %plz      = call i32 @llvm.ctlz.i32(i32 %ps_safe, i1 true)
  %plg      = sub i32 31, %plz
  %psh0     = sub i32 %damping, %plg
  %pri_sh   = call i32 @llvm.smax.i32(i32 %psh0, i32 0)
  %slz      = call i32 @llvm.ctlz.i32(i32 %sec_str, i1 true)
  %slg      = sub i32 31, %slz
  %sec_sh   = sub i32 %damping, %slg

  %pstr16 = trunc i32 %pri_str to i16
  %sstr16 = trunc i32 %sec_str to i16
  %psh16  = trunc i32 %pri_sh to i16
  %ssh16  = trunc i32 %sec_sh to i16
  %pt0_16 = trunc i32 %pri_tap to i16
  %pt1_16 = trunc i32 %ptap1 to i16
  %v_pstr0 = insertelement <4 x i16> poison, i16 %pstr16, i32 0
  %v_pstr  = shufflevector <4 x i16> %v_pstr0, <4 x i16> poison, <4 x i32> zeroinitializer
  %v_sstr0 = insertelement <4 x i16> poison, i16 %sstr16, i32 0
  %v_sstr  = shufflevector <4 x i16> %v_sstr0, <4 x i16> poison, <4 x i32> zeroinitializer
  %v_psh0  = insertelement <4 x i16> poison, i16 %psh16, i32 0
  %v_psh   = shufflevector <4 x i16> %v_psh0, <4 x i16> poison, <4 x i32> zeroinitializer
  %v_ssh0  = insertelement <4 x i16> poison, i16 %ssh16, i32 0
  %v_ssh   = shufflevector <4 x i16> %v_ssh0, <4 x i16> poison, <4 x i32> zeroinitializer
  %v_pt0_0 = insertelement <4 x i16> poison, i16 %pt0_16, i32 0
  %v_pt0   = shufflevector <4 x i16> %v_pt0_0, <4 x i16> poison, <4 x i32> zeroinitializer
  %v_pt1_0 = insertelement <4 x i16> poison, i16 %pt1_16, i32 0
  %v_pt1   = shufflevector <4 x i16> %v_pt1_0, <4 x i16> poison, <4 x i32> zeroinitializer

  %dp_i = add i32 %dir, 2
  %ds1_i = add i32 %dir, 4
  %dp_b = shl i32 %dp_i, 1
  %ds1_b = shl i32 %ds1_i, 1
  %ds2_b = shl i32 %dir, 1
  %dp_b1 = add i32 %dp_b, 1
  %ds1_b1 = add i32 %ds1_b, 1
  %ds2_b1 = add i32 %ds2_b, 1
  %py_p0  = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %dp_b
  %px_p0  = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %dp_b
  %py_p1  = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %dp_b1
  %px_p1  = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %dp_b1
  %py_s10 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds1_b
  %px_s10 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds1_b
  %py_s11 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds1_b1
  %px_s11 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds1_b1
  %py_s20 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds2_b
  %px_s20 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds2_b
  %py_s21 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dy, i64 0, i32 %ds2_b1
  %px_s21 = getelementptr inbounds [24 x i8], ptr @avm_cdef_dx, i64 0, i32 %ds2_b1

  %dy_p0 = load i8, ptr %py_p0, align 1
  %dx_p0 = load i8, ptr %px_p0, align 1
  %dy_p1 = load i8, ptr %py_p1, align 1
  %dx_p1 = load i8, ptr %px_p1, align 1
  %dy_s10 = load i8, ptr %py_s10, align 1
  %dx_s10 = load i8, ptr %px_s10, align 1
  %dy_s11 = load i8, ptr %py_s11, align 1
  %dx_s11 = load i8, ptr %px_s11, align 1
  %dy_s20 = load i8, ptr %py_s20, align 1
  %dx_s20 = load i8, ptr %px_s20, align 1
  %dy_s21 = load i8, ptr %py_s21, align 1
  %dx_s21 = load i8, ptr %px_s21, align 1

  %yp0_64 = sext i8 %dy_p0 to i64
  %xp0_64 = sext i8 %dx_p0 to i64
  %op0_0  = mul i64 %yp0_64, %st_s
  %op0    = add i64 %op0_0, %xp0_64
  %nop0   = sub i64 0, %op0
  %yp1_64 = sext i8 %dy_p1 to i64
  %xp1_64 = sext i8 %dx_p1 to i64
  %op1_0  = mul i64 %yp1_64, %st_s
  %op1    = add i64 %op1_0, %xp1_64
  %nop1   = sub i64 0, %op1
  %ys10_64 = sext i8 %dy_s10 to i64
  %xs10_64 = sext i8 %dx_s10 to i64
  %os10_0  = mul i64 %ys10_64, %st_s
  %os10    = add i64 %os10_0, %xs10_64
  %nos10   = sub i64 0, %os10
  %ys11_64 = sext i8 %dy_s11 to i64
  %xs11_64 = sext i8 %dx_s11 to i64
  %os11_0  = mul i64 %ys11_64, %st_s
  %os11    = add i64 %os11_0, %xs11_64
  %nos11   = sub i64 0, %os11
  %ys20_64 = sext i8 %dy_s20 to i64
  %xs20_64 = sext i8 %dx_s20 to i64
  %os20_0  = mul i64 %ys20_64, %st_s
  %os20    = add i64 %os20_0, %xs20_64
  %nos20   = sub i64 0, %os20
  %ys21_64 = sext i8 %dy_s21 to i64
  %xs21_64 = sext i8 %dx_s21 to i64
  %os21_0  = mul i64 %ys21_64, %st_s
  %os21    = add i64 %os21_0, %xs21_64
  %nos21   = sub i64 0, %os21

  %by64 = zext i32 %by to i64
  %bx64 = zext i32 %bx to i64
  %sb0  = mul i64 %by64, %st_s
  %sb   = add i64 %sb0, %bx64
  %db0  = mul i64 %by64, %st_d
  %db   = add i64 %db0, %bx64
  %ps_base = getelementptr inbounds i8, ptr %src, i64 %sb
  %pd_base = getelementptr inbounds i8, ptr %dst, i64 %db
  br i1 %has_p, label %row_both, label %row_sec

row_both:
  %yb = phi i32 [ 0, %entry ], [ %ybn, %row_both ]
  %yb64 = zext i32 %yb to i64
  %ro_sb = mul i64 %yb64, %st_s
  %ro_db = mul i64 %yb64, %st_d
  %psb   = getelementptr inbounds i8, ptr %ps_base, i64 %ro_sb
  %pdb   = getelementptr inbounds i8, ptr %pd_base, i64 %ro_db
  %pxb4  = load <4 x i8>, ptr %psb, align 1
  %pxb   = zext <4 x i8> %pxb4 to <4 x i16>

  %p0a_p = getelementptr inbounds i8, ptr %psb, i64 %op0
  %p0b_p = getelementptr inbounds i8, ptr %psb, i64 %nop0
  %p0a4  = load <4 x i8>, ptr %p0a_p, align 1
  %p0b4  = load <4 x i8>, ptr %p0b_p, align 1
  %p0a   = zext <4 x i8> %p0a4 to <4 x i16>
  %p0b   = zext <4 x i8> %p0b4 to <4 x i16>
  %d0a   = sub <4 x i16> %p0a, %pxb
  %d0b   = sub <4 x i16> %p0b, %pxb
  %c0a   = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %d0a, <4 x i16> %v_pstr, <4 x i16> %v_psh)
  %c0b   = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %d0b, <4 x i16> %v_pstr, <4 x i16> %v_psh)
  %sp0_0 = add <4 x i16> %c0a, %c0b
  %sp0   = mul <4 x i16> %sp0_0, %v_pt0
  %mn0   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %pxb, <4 x i16> %p0a)
  %mx0   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %pxb, <4 x i16> %p0a)
  %mn1   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn0, <4 x i16> %p0b)
  %mx1   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx0, <4 x i16> %p0b)

  %p1a_p = getelementptr inbounds i8, ptr %psb, i64 %op1
  %p1b_p = getelementptr inbounds i8, ptr %psb, i64 %nop1
  %p1a4  = load <4 x i8>, ptr %p1a_p, align 1
  %p1b4  = load <4 x i8>, ptr %p1b_p, align 1
  %p1a   = zext <4 x i8> %p1a4 to <4 x i16>
  %p1b   = zext <4 x i8> %p1b4 to <4 x i16>
  %d1a   = sub <4 x i16> %p1a, %pxb
  %d1b   = sub <4 x i16> %p1b, %pxb
  %c1a   = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %d1a, <4 x i16> %v_pstr, <4 x i16> %v_psh)
  %c1b   = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %d1b, <4 x i16> %v_pstr, <4 x i16> %v_psh)
  %sp1_0 = add <4 x i16> %c1a, %c1b
  %sp1   = mul <4 x i16> %sp1_0, %v_pt1
  %mn2   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn1, <4 x i16> %p1a)
  %mx2   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx1, <4 x i16> %p1a)
  %mn3   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn2, <4 x i16> %p1b)
  %mx3   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx2, <4 x i16> %p1b)

  %s0a_p = getelementptr inbounds i8, ptr %psb, i64 %os10
  %s0b_p = getelementptr inbounds i8, ptr %psb, i64 %nos10
  %s0c_p = getelementptr inbounds i8, ptr %psb, i64 %os20
  %s0d_p = getelementptr inbounds i8, ptr %psb, i64 %nos20
  %s0a4  = load <4 x i8>, ptr %s0a_p, align 1
  %s0b4  = load <4 x i8>, ptr %s0b_p, align 1
  %s0c4  = load <4 x i8>, ptr %s0c_p, align 1
  %s0d4  = load <4 x i8>, ptr %s0d_p, align 1
  %s0a   = zext <4 x i8> %s0a4 to <4 x i16>
  %s0b   = zext <4 x i8> %s0b4 to <4 x i16>
  %s0c   = zext <4 x i8> %s0c4 to <4 x i16>
  %s0d   = zext <4 x i8> %s0d4 to <4 x i16>
  %ds0a  = sub <4 x i16> %s0a, %pxb
  %ds0b  = sub <4 x i16> %s0b, %pxb
  %ds0c  = sub <4 x i16> %s0c, %pxb
  %ds0d  = sub <4 x i16> %s0d, %pxb
  %cs0a  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %ds0a, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cs0b  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %ds0b, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cs0c  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %ds0c, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cs0d  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %ds0d, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %ss0_0 = add <4 x i16> %cs0a, %cs0b
  %ss0_1 = add <4 x i16> %cs0c, %cs0d
  %ss0_2 = add <4 x i16> %ss0_0, %ss0_1
  %ss0   = shl <4 x i16> %ss0_2, <i16 1, i16 1, i16 1, i16 1>
  %mn4   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn3, <4 x i16> %s0a)
  %mx4   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx3, <4 x i16> %s0a)
  %mn5   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn4, <4 x i16> %s0b)
  %mx5   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx4, <4 x i16> %s0b)
  %mn6   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn5, <4 x i16> %s0c)
  %mx6   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx5, <4 x i16> %s0c)
  %mn7   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn6, <4 x i16> %s0d)
  %mx7   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx6, <4 x i16> %s0d)

  %s1a_p = getelementptr inbounds i8, ptr %psb, i64 %os11
  %s1b_p = getelementptr inbounds i8, ptr %psb, i64 %nos11
  %s1c_p = getelementptr inbounds i8, ptr %psb, i64 %os21
  %s1d_p = getelementptr inbounds i8, ptr %psb, i64 %nos21
  %s1a4  = load <4 x i8>, ptr %s1a_p, align 1
  %s1b4  = load <4 x i8>, ptr %s1b_p, align 1
  %s1c4  = load <4 x i8>, ptr %s1c_p, align 1
  %s1d4  = load <4 x i8>, ptr %s1d_p, align 1
  %s1a   = zext <4 x i8> %s1a4 to <4 x i16>
  %s1b   = zext <4 x i8> %s1b4 to <4 x i16>
  %s1c   = zext <4 x i8> %s1c4 to <4 x i16>
  %s1d   = zext <4 x i8> %s1d4 to <4 x i16>
  %ds1a  = sub <4 x i16> %s1a, %pxb
  %ds1b  = sub <4 x i16> %s1b, %pxb
  %ds1c  = sub <4 x i16> %s1c, %pxb
  %ds1d  = sub <4 x i16> %s1d, %pxb
  %cs1a  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %ds1a, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cs1b  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %ds1b, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cs1c  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %ds1c, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cs1d  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %ds1d, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %ss1_0 = add <4 x i16> %cs1a, %cs1b
  %ss1_1 = add <4 x i16> %cs1c, %cs1d
  %ss1   = add <4 x i16> %ss1_0, %ss1_1
  %mn8   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn7, <4 x i16> %s1a)
  %mx8   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx7, <4 x i16> %s1a)
  %mn9   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn8, <4 x i16> %s1b)
  %mx9   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx8, <4 x i16> %s1b)
  %mn10  = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn9, <4 x i16> %s1c)
  %mx10  = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx9, <4 x i16> %s1c)
  %mn11  = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %mn10, <4 x i16> %s1d)
  %mx11  = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %mx10, <4 x i16> %s1d)

  %sum_p = add <4 x i16> %sp0, %sp1
  %sum_s = add <4 x i16> %ss0, %ss1
  %sum_f = add <4 x i16> %sum_p, %sum_s
  %s_neg = icmp slt <4 x i16> %sum_f, zeroinitializer
  %s_ni  = zext <4 x i1> %s_neg to <4 x i16>
  %s_a0  = sub <4 x i16> %sum_f, %s_ni
  %s_a1  = add <4 x i16> %s_a0, <i16 8, i16 8, i16 8, i16 8>
  %s_sh  = ashr <4 x i16> %s_a1, <i16 4, i16 4, i16 4, i16 4>
  %raw_o = add <4 x i16> %pxb, %s_sh
  %cl0   = call <4 x i16> @llvm.smax.v4i16(<4 x i16> %raw_o, <4 x i16> %mn11)
  %cl1   = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %cl0, <4 x i16> %mx11)
  %out4  = trunc <4 x i16> %cl1 to <4 x i8>
  store <4 x i8> %out4, ptr %pdb, align 1
  %ybn = add i32 %yb, 1
  %ybc = icmp slt i32 %ybn, 4
  br i1 %ybc, label %row_both, label %exit

row_sec:
  %ys = phi i32 [ 0, %entry ], [ %ysn, %row_sec ]
  %ys64 = zext i32 %ys to i64
  %ro_ss = mul i64 %ys64, %st_s
  %ro_ds = mul i64 %ys64, %st_d
  %pss   = getelementptr inbounds i8, ptr %ps_base, i64 %ro_ss
  %pds   = getelementptr inbounds i8, ptr %pd_base, i64 %ro_ds
  %pxs4  = load <4 x i8>, ptr %pss, align 1
  %pxs   = zext <4 x i8> %pxs4 to <4 x i16>

  %r0a_p = getelementptr inbounds i8, ptr %pss, i64 %os10
  %r0b_p = getelementptr inbounds i8, ptr %pss, i64 %nos10
  %r0c_p = getelementptr inbounds i8, ptr %pss, i64 %os20
  %r0d_p = getelementptr inbounds i8, ptr %pss, i64 %nos20
  %r0a4  = load <4 x i8>, ptr %r0a_p, align 1
  %r0b4  = load <4 x i8>, ptr %r0b_p, align 1
  %r0c4  = load <4 x i8>, ptr %r0c_p, align 1
  %r0d4  = load <4 x i8>, ptr %r0d_p, align 1
  %r0a   = zext <4 x i8> %r0a4 to <4 x i16>
  %r0b   = zext <4 x i8> %r0b4 to <4 x i16>
  %r0c   = zext <4 x i8> %r0c4 to <4 x i16>
  %r0d   = zext <4 x i8> %r0d4 to <4 x i16>
  %dr0a  = sub <4 x i16> %r0a, %pxs
  %dr0b  = sub <4 x i16> %r0b, %pxs
  %dr0c  = sub <4 x i16> %r0c, %pxs
  %dr0d  = sub <4 x i16> %r0d, %pxs
  %cr0a  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %dr0a, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cr0b  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %dr0b, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cr0c  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %dr0c, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cr0d  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %dr0d, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %sr0_0 = add <4 x i16> %cr0a, %cr0b
  %sr0_1 = add <4 x i16> %cr0c, %cr0d
  %sr0_2 = add <4 x i16> %sr0_0, %sr0_1
  %sr0   = shl <4 x i16> %sr0_2, <i16 1, i16 1, i16 1, i16 1>

  %r1a_p = getelementptr inbounds i8, ptr %pss, i64 %os11
  %r1b_p = getelementptr inbounds i8, ptr %pss, i64 %nos11
  %r1c_p = getelementptr inbounds i8, ptr %pss, i64 %os21
  %r1d_p = getelementptr inbounds i8, ptr %pss, i64 %nos21
  %r1a4  = load <4 x i8>, ptr %r1a_p, align 1
  %r1b4  = load <4 x i8>, ptr %r1b_p, align 1
  %r1c4  = load <4 x i8>, ptr %r1c_p, align 1
  %r1d4  = load <4 x i8>, ptr %r1d_p, align 1
  %r1a   = zext <4 x i8> %r1a4 to <4 x i16>
  %r1b   = zext <4 x i8> %r1b4 to <4 x i16>
  %r1c   = zext <4 x i8> %r1c4 to <4 x i16>
  %r1d   = zext <4 x i8> %r1d4 to <4 x i16>
  %dr1a  = sub <4 x i16> %r1a, %pxs
  %dr1b  = sub <4 x i16> %r1b, %pxs
  %dr1c  = sub <4 x i16> %r1c, %pxs
  %dr1d  = sub <4 x i16> %r1d, %pxs
  %cr1a  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %dr1a, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cr1b  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %dr1b, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cr1c  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %dr1c, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %cr1d  = call <4 x i16> @avm_cdef_constrain_v4i16(<4 x i16> %dr1d, <4 x i16> %v_sstr, <4 x i16> %v_ssh)
  %sr1_0 = add <4 x i16> %cr1a, %cr1b
  %sr1_1 = add <4 x i16> %cr1c, %cr1d
  %sr1   = add <4 x i16> %sr1_0, %sr1_1

  %sum_r = add <4 x i16> %sr0, %sr1
  %r_neg = icmp slt <4 x i16> %sum_r, zeroinitializer
  %r_ni  = zext <4 x i1> %r_neg to <4 x i16>
  %r_a0  = sub <4 x i16> %sum_r, %r_ni
  %r_a1  = add <4 x i16> %r_a0, <i16 8, i16 8, i16 8, i16 8>
  %r_sh  = ashr <4 x i16> %r_a1, <i16 4, i16 4, i16 4, i16 4>
  %raw_r = add <4 x i16> %pxs, %r_sh
  %out_r = trunc <4 x i16> %raw_r to <4 x i8>
  store <4 x i8> %out_r, ptr %pds, align 1
  %ysn = add i32 %ys, 1
  %ysc = icmp slt i32 %ysn, 4
  br i1 %ysc, label %row_sec, label %exit

exit:
  ret void
}


define internal i32 @avm_cdef_constrain(i32 %diff, i32 %th, i32 %sh) alwaysinline {
entry:
  %neg = icmp slt i32 %diff, 0
  %nd  = sub i32 0, %diff
  %ad  = select i1 %neg, i32 %nd, i32 %diff
  %ash = ashr i32 %ad, %sh
  %t0  = sub i32 %th, %ash
  %t1  = call i32 @llvm.smax.i32(i32 %t0, i32 0)
  %m   = call i32 @llvm.smin.i32(i32 %ad, i32 %t1)
  %nm  = sub i32 0, %m
  %res = select i1 %neg, i32 %nm, i32 %m
  ret i32 %res
}

define internal i32 @avm_cdef_adjust_strength(i32 %str, i32 %var) {
entry:
  %vz = icmp eq i32 %var, 0
  br i1 %vz, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %vs = lshr i32 %var, 6
  %vsz = icmp eq i32 %vs, 0
  br i1 %vsz, label %i0, label %ilog
i0:
  br label %fin
ilog:
  %lz = call i32 @llvm.ctlz.i32(i32 %vs, i1 true)
  %lg = sub i32 31, %lz
  %cl = call i32 @llvm.smin.i32(i32 %lg, i32 12)
  br label %fin
fin:
  %iv = phi i32 [ 0, %i0 ], [ %cl, %ilog ]
  %f4 = add i32 %iv, 4
  %m0 = mul i32 %str, %f4
  %m1 = add i32 %m0, 8
  %r  = ashr i32 %m1, 4
  ret i32 %r
}

; Fast pure NEON SIMD 8x8 CDEF direction & variance finder (exact match to dav2d cdef_tmpl.c:238-304)
define internal i32 @avm_v15_cdef_find_dir(ptr %img, i32 %stride, ptr %out_var) {
entry:
  %st64 = sext i32 %stride to i64
  %st2  = shl i64 %st64, 1
  %st3  = add i64 %st2, %st64
  %st4  = shl i64 %st64, 2
  %st5  = add i64 %st4, %st64
  %st6  = add i64 %st4, %st2
  %st7  = add i64 %st4, %st3
  %p1 = getelementptr inbounds i8, ptr %img, i64 %st64
  %p2 = getelementptr inbounds i8, ptr %img, i64 %st2
  %p3 = getelementptr inbounds i8, ptr %img, i64 %st3
  %p4 = getelementptr inbounds i8, ptr %img, i64 %st4
  %p5 = getelementptr inbounds i8, ptr %img, i64 %st5
  %p6 = getelementptr inbounds i8, ptr %img, i64 %st6
  %p7 = getelementptr inbounds i8, ptr %img, i64 %st7
  %b0 = load <8 x i8>, ptr %img, align 1
  %b1 = load <8 x i8>, ptr %p1, align 1
  %b2 = load <8 x i8>, ptr %p2, align 1
  %b3 = load <8 x i8>, ptr %p3, align 1
  %b4 = load <8 x i8>, ptr %p4, align 1
  %b5 = load <8 x i8>, ptr %p5, align 1
  %b6 = load <8 x i8>, ptr %p6, align 1
  %b7 = load <8 x i8>, ptr %p7, align 1
  %z0 = zext <8 x i8> %b0 to <8 x i16>
  %z1 = zext <8 x i8> %b1 to <8 x i16>
  %z2 = zext <8 x i8> %b2 to <8 x i16>
  %z3 = zext <8 x i8> %b3 to <8 x i16>
  %z4 = zext <8 x i8> %b4 to <8 x i16>
  %z5 = zext <8 x i8> %b5 to <8 x i16>
  %z6 = zext <8 x i8> %b6 to <8 x i16>
  %z7 = zext <8 x i8> %b7 to <8 x i16>
  %v0 = sub <8 x i16> %z0, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %v1 = sub <8 x i16> %z1, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %v2 = sub <8 x i16> %z2, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %v3 = sub <8 x i16> %z3, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %v4 = sub <8 x i16> %z4, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %v5 = sub <8 x i16> %z5, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %v6 = sub <8 x i16> %z6, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>
  %v7 = sub <8 x i16> %z7, <i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128, i16 128>

  ; Dir 6 (vertical column sums)
  %v01 = add <8 x i16> %v0, %v1
  %v23 = add <8 x i16> %v2, %v3
  %v45 = add <8 x i16> %v4, %v5
  %v67 = add <8 x i16> %v6, %v7
  %v03 = add <8 x i16> %v01, %v23
  %v47 = add <8 x i16> %v45, %v67
  %col = add <8 x i16> %v03, %v47
  %col32 = sext <8 x i16> %col to <8 x i32>
  %colsq = mul <8 x i32> %col32, %col32
  %c6_0  = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %colsq)
  %c6    = mul i32 %c6_0, 105

  ; Dir 2 (horizontal row sums)
  %r0 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v0)
  %r1 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v1)
  %r2 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v2)
  %r3 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v3)
  %r4 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v4)
  %r5 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v5)
  %r6 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v6)
  %r7 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v7)
  %rv0 = insertelement <8 x i16> poison, i16 %r0, i32 0
  %rv1 = insertelement <8 x i16> %rv0, i16 %r1, i32 1
  %rv2 = insertelement <8 x i16> %rv1, i16 %r2, i32 2
  %rv3 = insertelement <8 x i16> %rv2, i16 %r3, i32 3
  %rv4 = insertelement <8 x i16> %rv3, i16 %r4, i32 4
  %rv5 = insertelement <8 x i16> %rv4, i16 %r5, i32 5
  %rv6 = insertelement <8 x i16> %rv5, i16 %r6, i32 6
  %rv7 = insertelement <8 x i16> %rv6, i16 %r7, i32 7
  %row32 = sext <8 x i16> %rv7 to <8 x i32>
  %rowsq = mul <8 x i32> %row32, %row32
  %c2_0  = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %rowsq)
  %c2    = mul i32 %c2_0, 105

  ; Dir 7 (alt[3]: (y>>1)+x) & Dir 5 (alt[2]: 3-(y>>1)+x)
  %a3_0 = shufflevector <8 x i16> %v01, <8 x i16> zeroinitializer, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %a3_1 = shufflevector <8 x i16> %v23, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %a3_2 = shufflevector <8 x i16> %v45, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %a3_3 = shufflevector <8 x i16> %v67, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8>
  %a3_a = add <16 x i16> %a3_0, %a3_1
  %a3_b = add <16 x i16> %a3_2, %a3_3
  %a3_s = add <16 x i16> %a3_a, %a3_b
  %a3_32 = sext <16 x i16> %a3_s to <16 x i32>
  %a3_sq = mul <16 x i32> %a3_32, %a3_32
  %a3_w  = mul <16 x i32> %a3_sq, <i32 420, i32 210, i32 140, i32 105, i32 105, i32 105, i32 105, i32 105, i32 140, i32 210, i32 420, i32 0, i32 0, i32 0, i32 0, i32 0>
  %c7    = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %a3_w)

  %a2_0 = shufflevector <8 x i16> %v01, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8>
  %a2_1 = shufflevector <8 x i16> %v23, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %a2_2 = shufflevector <8 x i16> %v45, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %a2_3 = shufflevector <8 x i16> %v67, <8 x i16> zeroinitializer, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %a2_a = add <16 x i16> %a2_0, %a2_1
  %a2_b = add <16 x i16> %a2_2, %a2_3
  %a2_s = add <16 x i16> %a2_a, %a2_b
  %a2_32 = sext <16 x i16> %a2_s to <16 x i32>
  %a2_sq = mul <16 x i32> %a2_32, %a2_32
  %a2_w  = mul <16 x i32> %a2_sq, <i32 420, i32 210, i32 140, i32 105, i32 105, i32 105, i32 105, i32 105, i32 140, i32 210, i32 420, i32 0, i32 0, i32 0, i32 0, i32 0>
  %c5    = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %a2_w)

  ; Dir 0 (diag[0]: y+x)
  %d0_0 = shufflevector <8 x i16> %v0, <8 x i16> zeroinitializer, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %d0_1 = shufflevector <8 x i16> %v1, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %d0_2 = shufflevector <8 x i16> %v2, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %d0_3 = shufflevector <8 x i16> %v3, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8, i32 8>
  %d0_4 = shufflevector <8 x i16> %v4, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8, i32 8>
  %d0_5 = shufflevector <8 x i16> %v5, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8, i32 8>
  %d0_6 = shufflevector <8 x i16> %v6, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 8>
  %d0_7 = shufflevector <8 x i16> %v7, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  %d0_01 = add <16 x i16> %d0_0, %d0_1
  %d0_23 = add <16 x i16> %d0_2, %d0_3
  %d0_45 = add <16 x i16> %d0_4, %d0_5
  %d0_67 = add <16 x i16> %d0_6, %d0_7
  %d0_03 = add <16 x i16> %d0_01, %d0_23
  %d0_47 = add <16 x i16> %d0_45, %d0_67
  %d0_s  = add <16 x i16> %d0_03, %d0_47
  %d0_32 = sext <16 x i16> %d0_s to <16 x i32>
  %d0_sq = mul <16 x i32> %d0_32, %d0_32
  %d0_w  = mul <16 x i32> %d0_sq, <i32 840, i32 420, i32 280, i32 210, i32 168, i32 140, i32 120, i32 105, i32 120, i32 140, i32 168, i32 210, i32 280, i32 420, i32 840, i32 0>
  %c0    = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %d0_w)

  ; Dir 4 (diag[1]: 7+y-x)
  %d1_0 = shufflevector <8 x i16> %v0, <8 x i16> zeroinitializer, <16 x i32> <i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %d1_1 = shufflevector <8 x i16> %v1, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %d1_2 = shufflevector <8 x i16> %v2, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %d1_3 = shufflevector <8 x i16> %v3, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 8, i32 8, i32 8, i32 8, i32 8>
  %d1_4 = shufflevector <8 x i16> %v4, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 8, i32 8, i32 8, i32 8>
  %d1_5 = shufflevector <8 x i16> %v5, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 8, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 8, i32 8, i32 8>
  %d1_6 = shufflevector <8 x i16> %v6, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 8, i32 8>
  %d1_7 = shufflevector <8 x i16> %v7, <8 x i16> zeroinitializer, <16 x i32> <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 8>
  %d1_01 = add <16 x i16> %d1_0, %d1_1
  %d1_23 = add <16 x i16> %d1_2, %d1_3
  %d1_45 = add <16 x i16> %d1_4, %d1_5
  %d1_67 = add <16 x i16> %d1_6, %d1_7
  %d1_03 = add <16 x i16> %d1_01, %d1_23
  %d1_47 = add <16 x i16> %d1_45, %d1_67
  %d1_s  = add <16 x i16> %d1_03, %d1_47
  %d1_32 = sext <16 x i16> %d1_s to <16 x i32>
  %d1_sq = mul <16 x i32> %d1_32, %d1_32
  %d1_w  = mul <16 x i32> %d1_sq, <i32 840, i32 420, i32 280, i32 210, i32 168, i32 140, i32 120, i32 105, i32 120, i32 140, i32 168, i32 210, i32 280, i32 420, i32 840, i32 0>
  %c4    = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %d1_w)

  ; Pairwise horizontal sums (x=0+1, 2+3, 4+5, 6+7) for Dir 1 (alt[0]) & Dir 3 (alt[1])
  %e0 = shufflevector <8 x i16> %v0, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o0 = shufflevector <8 x i16> %v0, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %w0 = add <4 x i16> %e0, %o0
  %e1 = shufflevector <8 x i16> %v1, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o1 = shufflevector <8 x i16> %v1, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %w1 = add <4 x i16> %e1, %o1
  %e2 = shufflevector <8 x i16> %v2, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o2 = shufflevector <8 x i16> %v2, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %w2 = add <4 x i16> %e2, %o2
  %e3 = shufflevector <8 x i16> %v3, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o3 = shufflevector <8 x i16> %v3, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %w3 = add <4 x i16> %e3, %o3
  %e4 = shufflevector <8 x i16> %v4, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o4 = shufflevector <8 x i16> %v4, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %w4 = add <4 x i16> %e4, %o4
  %e5 = shufflevector <8 x i16> %v5, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o5 = shufflevector <8 x i16> %v5, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %w5 = add <4 x i16> %e5, %o5
  %e6 = shufflevector <8 x i16> %v6, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o6 = shufflevector <8 x i16> %v6, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %w6 = add <4 x i16> %e6, %o6
  %e7 = shufflevector <8 x i16> %v7, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o7 = shufflevector <8 x i16> %v7, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %w7 = add <4 x i16> %e7, %o7

  ; Dir 1 (alt[0]: y+(x>>1))
  %a0_0 = shufflevector <4 x i16> %w0, <4 x i16> zeroinitializer, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a0_1 = shufflevector <4 x i16> %w1, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a0_2 = shufflevector <4 x i16> %w2, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a0_3 = shufflevector <4 x i16> %w3, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a0_4 = shufflevector <4 x i16> %w4, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 4, i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a0_5 = shufflevector <4 x i16> %w5, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 4, i32 4, i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a0_6 = shufflevector <4 x i16> %w6, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a0_7 = shufflevector <4 x i16> %w7, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a0_01 = add <16 x i16> %a0_0, %a0_1
  %a0_23 = add <16 x i16> %a0_2, %a0_3
  %a0_45 = add <16 x i16> %a0_4, %a0_5
  %a0_67 = add <16 x i16> %a0_6, %a0_7
  %a0_03 = add <16 x i16> %a0_01, %a0_23
  %a0_47 = add <16 x i16> %a0_45, %a0_67
  %a0_s  = add <16 x i16> %a0_03, %a0_47
  %a0_32 = sext <16 x i16> %a0_s to <16 x i32>
  %a0_sq = mul <16 x i32> %a0_32, %a0_32
  %a0_w  = mul <16 x i32> %a0_sq, <i32 420, i32 210, i32 140, i32 105, i32 105, i32 105, i32 105, i32 105, i32 140, i32 210, i32 420, i32 0, i32 0, i32 0, i32 0, i32 0>
  %c1    = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %a0_w)

  ; Dir 3 (alt[1]: 3+y-(x>>1))
  %a1_0 = shufflevector <4 x i16> %w0, <4 x i16> zeroinitializer, <16 x i32> <i32 3, i32 2, i32 1, i32 0, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a1_1 = shufflevector <4 x i16> %w1, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 3, i32 2, i32 1, i32 0, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a1_2 = shufflevector <4 x i16> %w2, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 3, i32 2, i32 1, i32 0, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a1_3 = shufflevector <4 x i16> %w3, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 3, i32 2, i32 1, i32 0, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a1_4 = shufflevector <4 x i16> %w4, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 4, i32 3, i32 2, i32 1, i32 0, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a1_5 = shufflevector <4 x i16> %w5, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 4, i32 4, i32 3, i32 2, i32 1, i32 0, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a1_6 = shufflevector <4 x i16> %w6, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 3, i32 2, i32 1, i32 0, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a1_7 = shufflevector <4 x i16> %w7, <4 x i16> zeroinitializer, <16 x i32> <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 3, i32 2, i32 1, i32 0, i32 4, i32 4, i32 4, i32 4, i32 4>
  %a1_01 = add <16 x i16> %a1_0, %a1_1
  %a1_23 = add <16 x i16> %a1_2, %a1_3
  %a1_45 = add <16 x i16> %a1_4, %a1_5
  %a1_67 = add <16 x i16> %a1_6, %a1_7
  %a1_03 = add <16 x i16> %a1_01, %a1_23
  %a1_47 = add <16 x i16> %a1_45, %a1_67
  %a1_s  = add <16 x i16> %a1_03, %a1_47
  %a1_32 = sext <16 x i16> %a1_s to <16 x i32>
  %a1_sq = mul <16 x i32> %a1_32, %a1_32
  %a1_w  = mul <16 x i32> %a1_sq, <i32 420, i32 210, i32 140, i32 105, i32 105, i32 105, i32 105, i32 105, i32 140, i32 210, i32 420, i32 0, i32 0, i32 0, i32 0, i32 0>
  %c3    = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %a1_w)

  ; Pick argmax over c0..c7 (strict ugt preserves lowest index on ties)
  %g1 = icmp ugt i32 %c1, %c0
  %bd1 = select i1 %g1, i32 1, i32 0
  %bc1 = select i1 %g1, i32 %c1, i32 %c0
  %g2 = icmp ugt i32 %c2, %bc1
  %bd2 = select i1 %g2, i32 2, i32 %bd1
  %bc2 = select i1 %g2, i32 %c2, i32 %bc1
  %g3 = icmp ugt i32 %c3, %bc2
  %bd3 = select i1 %g3, i32 3, i32 %bd2
  %bc3 = select i1 %g3, i32 %c3, i32 %bc2
  %g4 = icmp ugt i32 %c4, %bc3
  %bd4 = select i1 %g4, i32 4, i32 %bd3
  %bc4 = select i1 %g4, i32 %c4, i32 %bc3
  %g5 = icmp ugt i32 %c5, %bc4
  %bd5 = select i1 %g5, i32 5, i32 %bd4
  %bc5 = select i1 %g5, i32 %c5, i32 %bc4
  %g6 = icmp ugt i32 %c6, %bc5
  %bd6 = select i1 %g6, i32 6, i32 %bd5
  %bc6 = select i1 %g6, i32 %c6, i32 %bc5
  %g7 = icmp ugt i32 %c7, %bc6
  %bd7 = select i1 %g7, i32 7, i32 %bd6
  %bc7 = select i1 %g7, i32 %c7, i32 %bc6

  ; Orthogonal cost cost[best ^ 4]
  %opp = xor i32 %bd7, 4
  %v0_c = insertelement <8 x i32> poison, i32 %c0, i32 0
  %v1_c = insertelement <8 x i32> %v0_c, i32 %c1, i32 1
  %v2_c = insertelement <8 x i32> %v1_c, i32 %c2, i32 2
  %v3_c = insertelement <8 x i32> %v2_c, i32 %c3, i32 3
  %v4_c = insertelement <8 x i32> %v3_c, i32 %c4, i32 4
  %v5_c = insertelement <8 x i32> %v4_c, i32 %c5, i32 5
  %v6_c = insertelement <8 x i32> %v5_c, i32 %c6, i32 6
  %v7_c = insertelement <8 x i32> %v6_c, i32 %c7, i32 7
  %voc = extractelement <8 x i32> %v7_c, i32 %opp
  %vdf = sub i32 %bc7, %voc
  %var = lshr i32 %vdf, 10
  store i32 %var, ptr %out_var, align 4
  ret i32 %bd7
}

; Exact AV2 CDEF block filter (w,h in {4,8}, reads pre-CDEF src, writes dst)
define internal void @avm_v15_cdef_filter_block_8bit(
    ptr %dst, i32 %dst_st, ptr %src, i32 %src_st,
    i32 %pw, i32 %ph, i32 %bx, i32 %by, i32 %w, i32 %h,
    i32 %pri_str, i32 %sec_str, i32 %dir, i32 %damping) {
entry:
  ; Fast NEON SIMD interior paths when sec_str > 0 (covers 99.5%+ of luma 8x8 & chroma 4x4!)
  %hs_s  = icmp ne i32 %sec_str, 0
  %ok_l  = icmp sge i32 %bx, 2
  %ok_t  = icmp sge i32 %by, 2
  %bxp2  = add i32 %bx, %w
  %bxp2b = add i32 %bxp2, 2
  %byp2  = add i32 %by, %h
  %byp2b = add i32 %byp2, 2
  %ok_r  = icmp sle i32 %bxp2b, %pw
  %ok_b  = icmp sle i32 %byp2b, %ph
  %in0   = and i1 %ok_l, %ok_t
  %in1   = and i1 %ok_r, %ok_b
  %in_f  = and i1 %in0, %in1
  %ok_in = and i1 %hs_s, %in_f
  br i1 %ok_in, label %chk_simd_sz, label %slow_scalar
chk_simd_sz:
  %is_w8 = icmp eq i32 %w, 8
  %is_h8 = icmp eq i32 %h, 8
  %is_88 = and i1 %is_w8, %is_h8
  br i1 %is_88, label %fast_88, label %chk_44
fast_88:
  %hp_s8 = icmp ne i32 %pri_str, 0
  br i1 %hp_s8, label %fast_88_both, label %fast_88_sec
fast_88_both:
  call void @avm_v15_cdef_filter_8x8_simd(ptr %dst, i32 %dst_st, ptr %src, i32 %src_st, i32 %bx, i32 %by, i32 %pri_str, i32 %sec_str, i32 %dir, i32 %damping)
  ret void
fast_88_sec:
  call void @avm_v15_cdef_filter_8x8_sec_simd(ptr %dst, i32 %dst_st, ptr %src, i32 %src_st, i32 %bx, i32 %by, i32 %sec_str, i32 %dir, i32 %damping)
  ret void
chk_44:
  %is_w4 = icmp eq i32 %w, 4
  %is_h4 = icmp eq i32 %h, 4
  %is_44 = and i1 %is_w4, %is_h4
  br i1 %is_44, label %fast_44, label %slow_scalar
fast_44:
  call void @avm_v15_cdef_filter_4x4_simd(ptr %dst, i32 %dst_st, ptr %src, i32 %src_st, i32 %bx, i32 %by, i32 %pri_str, i32 %sec_str, i32 %dir, i32 %damping)
  ret void
slow_scalar:
  %tmp = alloca [144 x i16], align 16
  %st_s = sext i32 %src_st to i64
  %st_d = sext i32 %dst_st to i64
  ; Fill 12x(h+4) padded window centered at (bx,by); out-of-frame = INT16_MIN (-32768)
  %hp4 = add i32 %h, 4
  %wp4 = add i32 %w, 4
  br label %py
py:
  %jy = phi i32 [ 0, %slow_scalar ], [ %jyn, %pye ]
  %jyc = icmp slt i32 %jy, %hp4
  br i1 %jyc, label %px_pre, label %filt_go
px_pre:
  %sy0 = add i32 %by, %jy
  %sy  = sub i32 %sy0, 2
  %sy_ok0 = icmp sge i32 %sy, 0
  %sy_ok1 = icmp slt i32 %sy, %ph
  %sy_ok  = and i1 %sy_ok0, %sy_ok1
  %sy64   = sext i32 %sy to i64
  %sro    = mul i64 %sy64, %st_s
  %tro    = mul i32 %jy, 12
  br label %pad_x
pad_x:
  %jx = phi i32 [ 0, %px_pre ], [ %jxn, %px_st ]
  %sx0 = add i32 %bx, %jx
  %sx  = sub i32 %sx0, 2
  %sx_ok0 = icmp sge i32 %sx, 0
  %sx_ok1 = icmp slt i32 %sx, %pw
  %sx_ok  = and i1 %sx_ok0, %sx_ok1
  %in_b   = and i1 %sy_ok, %sx_ok
  br i1 %in_b, label %px_ld, label %px_st
px_ld:
  %sx64 = sext i32 %sx to i64
  %so   = add i64 %sro, %sx64
  %ps   = getelementptr inbounds i8, ptr %src, i64 %so
  %v8   = load i8, ptr %ps, align 1
  %v16  = zext i8 %v8 to i16
  br label %px_st
px_st:
  %tv = phi i16 [ -32768, %pad_x ], [ %v16, %px_ld ]
  %ti = add i32 %tro, %jx
  %pt = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %ti
  store i16 %tv, ptr %pt, align 2
  %jxn = add i32 %jx, 1
  %jxc = icmp slt i32 %jxn, %wp4
  br i1 %jxc, label %pad_x, label %pye
pye:
  %jyn = add i32 %jy, 1
  br label %py

filt_go:
  %has_p = icmp ne i32 %pri_str, 0
  %has_s = icmp ne i32 %sec_str, 0
  %pri_tap0 = and i32 %pri_str, 1
  %pri_tap  = sub i32 4, %pri_tap0
  %ps_safe  = call i32 @llvm.smax.i32(i32 %pri_str, i32 1)
  %plz      = call i32 @llvm.ctlz.i32(i32 %ps_safe, i1 true)
  %plg      = sub i32 31, %plz
  %psh0     = sub i32 %damping, %plg
  %pri_sh   = call i32 @llvm.smax.i32(i32 %psh0, i32 0)
  %ss_safe  = call i32 @llvm.smax.i32(i32 %sec_str, i32 1)
  %slz      = call i32 @llvm.ctlz.i32(i32 %ss_safe, i1 true)
  %slg      = sub i32 31, %slz
  %sec_sh   = sub i32 %damping, %slg

  ; Preload direction offsets for k=0,1: dir+2 (pri), dir+4 (sec1), dir+0 (sec2)
  %dp_i = add i32 %dir, 2
  %ds1_i = add i32 %dir, 4
  %dp_b = shl i32 %dp_i, 1
  %ds1_b = shl i32 %ds1_i, 1
  %ds2_b = shl i32 %dir, 1
  %dp_b1 = add i32 %dp_b, 1
  %ds1_b1 = add i32 %ds1_b, 1
  %ds2_b1 = add i32 %ds2_b, 1
  %pp0_p = getelementptr inbounds [24 x i8], ptr @avm_cdef_dirs, i64 0, i32 %dp_b
  %pp1_p = getelementptr inbounds [24 x i8], ptr @avm_cdef_dirs, i64 0, i32 %dp_b1
  %ps10_p = getelementptr inbounds [24 x i8], ptr @avm_cdef_dirs, i64 0, i32 %ds1_b
  %ps11_p = getelementptr inbounds [24 x i8], ptr @avm_cdef_dirs, i64 0, i32 %ds1_b1
  %ps20_p = getelementptr inbounds [24 x i8], ptr @avm_cdef_dirs, i64 0, i32 %ds2_b
  %ps21_p = getelementptr inbounds [24 x i8], ptr @avm_cdef_dirs, i64 0, i32 %ds2_b1
  %op0_8 = load i8, ptr %pp0_p, align 1
  %op1_8 = load i8, ptr %pp1_p, align 1
  %os10_8 = load i8, ptr %ps10_p, align 1
  %os11_8 = load i8, ptr %ps11_p, align 1
  %os20_8 = load i8, ptr %ps20_p, align 1
  %os21_8 = load i8, ptr %ps21_p, align 1
  %op0 = sext i8 %op0_8 to i32
  %op1 = sext i8 %op1_8 to i32
  %os10 = sext i8 %os10_8 to i32
  %os11 = sext i8 %os11_8 to i32
  %os20 = sext i8 %os20_8 to i32
  %os21 = sext i8 %os21_8 to i32
  %ptap1_0 = and i32 %pri_tap, 3
  %ptap1   = or i32 %ptap1_0, 2

  %both_ps = and i1 %has_p, %has_s
  %cw0 = sub i32 %pw, %bx
  %ch0 = sub i32 %ph, %by
  %cw  = call i32 @llvm.smin.i32(i32 %w, i32 %cw0)
  %ch  = call i32 @llvm.smin.i32(i32 %h, i32 %ch0)
  br label %fy
fy:
  %y = phi i32 [ 0, %filt_go ], [ %yn, %fye ]
  %yc = icmp slt i32 %y, %ch
  br i1 %yc, label %fx_pre, label %fexit
fx_pre:
  %dy = add i32 %by, %y
  %dy64 = zext i32 %dy to i64
  %dro = mul i64 %dy64, %st_d
  %ty0 = add i32 %y, 2
  %tro_f = mul i32 %ty0, 12
  br label %fx
fx:
  %x = phi i32 [ 0, %fx_pre ], [ %xn, %fx_st ]
  %tx  = add i32 %x, 2
  %ci  = add i32 %tro_f, %tx
  %pc  = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %ci
  %px16 = load i16, ptr %pc, align 2
  %px  = sext i16 %px16 to i32
  br i1 %has_p, label %do_pri, label %do_sec_only

do_pri:
  ; k=0 primary
  %ip0a = add i32 %ci, %op0
  %ip0b = sub i32 %ci, %op0
  %pp0a = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %ip0a
  %pp0b = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %ip0b
  %p0a16 = load i16, ptr %pp0a, align 2
  %p0b16 = load i16, ptr %pp0b, align 2
  %p0a = sext i16 %p0a16 to i32
  %p0b = sext i16 %p0b16 to i32
  %dp0a = sub i32 %p0a, %px
  %dp0b = sub i32 %p0b, %px
  %cp0a = call i32 @avm_cdef_constrain(i32 %dp0a, i32 %pri_str, i32 %pri_sh)
  %cp0b = call i32 @avm_cdef_constrain(i32 %dp0b, i32 %pri_str, i32 %pri_sh)
  %sp0_0 = add i32 %cp0a, %cp0b
  %sp0   = mul i32 %sp0_0, %pri_tap
  ; k=1 primary
  %ip1a = add i32 %ci, %op1
  %ip1b = sub i32 %ci, %op1
  %pp1a = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %ip1a
  %pp1b = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %ip1b
  %p1a16 = load i16, ptr %pp1a, align 2
  %p1b16 = load i16, ptr %pp1b, align 2
  %p1a = sext i16 %p1a16 to i32
  %p1b = sext i16 %p1b16 to i32
  %dp1a = sub i32 %p1a, %px
  %dp1b = sub i32 %p1b, %px
  %cp1a = call i32 @avm_cdef_constrain(i32 %dp1a, i32 %pri_str, i32 %pri_sh)
  %cp1b = call i32 @avm_cdef_constrain(i32 %dp1b, i32 %pri_str, i32 %pri_sh)
  %sp1_0 = add i32 %cp1a, %cp1b
  %sp1   = mul i32 %sp1_0, %ptap1
  %sum_p = add i32 %sp0, %sp1
  br i1 %has_s, label %do_both_sec, label %pri_only_fin

pri_only_fin:
  %po_neg = icmp slt i32 %sum_p, 0
  %po_ni  = zext i1 %po_neg to i32
  %po_0   = sub i32 %sum_p, %po_ni
  %po_1   = add i32 %po_0, 8
  %po_2   = ashr i32 %po_1, 4
  %po_out = add i32 %px, %po_2
  br label %fx_st

do_both_sec:
  ; Track unsigned min / signed max over px + p0a,p0b,p1a,p1b + s0..s7
  %mn0 = call i32 @llvm.umin.i32(i32 %p0a, i32 %px)
  %mx0 = call i32 @llvm.smax.i32(i32 %p0a, i32 %px)
  %mn1 = call i32 @llvm.umin.i32(i32 %p0b, i32 %mn0)
  %mx1 = call i32 @llvm.smax.i32(i32 %p0b, i32 %mx0)
  %mn2 = call i32 @llvm.umin.i32(i32 %p1a, i32 %mn1)
  %mx2 = call i32 @llvm.smax.i32(i32 %p1a, i32 %mx1)
  %mn3 = call i32 @llvm.umin.i32(i32 %p1b, i32 %mn2)
  %mx3 = call i32 @llvm.smax.i32(i32 %p1b, i32 %mx2)
  br label %do_sec_shared

do_sec_only:
  br label %do_sec_shared

do_sec_shared:
  %sum_in = phi i32 [ %sum_p, %do_both_sec ], [ 0, %do_sec_only ]
  %mn_in  = phi i32 [ %mn3, %do_both_sec ], [ %px, %do_sec_only ]
  %mx_in  = phi i32 [ %mx3, %do_both_sec ], [ %px, %do_sec_only ]
  ; k=0 secondary (tap=2)
  %is0a = add i32 %ci, %os10
  %is0b = sub i32 %ci, %os10
  %is0c = add i32 %ci, %os20
  %is0d = sub i32 %ci, %os20
  %ps0a = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %is0a
  %ps0b = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %is0b
  %ps0c = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %is0c
  %ps0d = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %is0d
  %s0a16 = load i16, ptr %ps0a, align 2
  %s0b16 = load i16, ptr %ps0b, align 2
  %s0c16 = load i16, ptr %ps0c, align 2
  %s0d16 = load i16, ptr %ps0d, align 2
  %s0a = sext i16 %s0a16 to i32
  %s0b = sext i16 %s0b16 to i32
  %s0c = sext i16 %s0c16 to i32
  %s0d = sext i16 %s0d16 to i32
  %ds0a = sub i32 %s0a, %px
  %ds0b = sub i32 %s0b, %px
  %ds0c = sub i32 %s0c, %px
  %ds0d = sub i32 %s0d, %px
  %cs0a = call i32 @avm_cdef_constrain(i32 %ds0a, i32 %sec_str, i32 %sec_sh)
  %cs0b = call i32 @avm_cdef_constrain(i32 %ds0b, i32 %sec_str, i32 %sec_sh)
  %cs0c = call i32 @avm_cdef_constrain(i32 %ds0c, i32 %sec_str, i32 %sec_sh)
  %cs0d = call i32 @avm_cdef_constrain(i32 %ds0d, i32 %sec_str, i32 %sec_sh)
  %ss0_0 = add i32 %cs0a, %cs0b
  %ss0_1 = add i32 %cs0c, %cs0d
  %ss0_2 = add i32 %ss0_0, %ss0_1
  %ss0   = shl i32 %ss0_2, 1
  ; k=1 secondary (tap=1)
  %is1a = add i32 %ci, %os11
  %is1b = sub i32 %ci, %os11
  %is1c = add i32 %ci, %os21
  %is1d = sub i32 %ci, %os21
  %ps1a = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %is1a
  %ps1b = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %is1b
  %ps1c = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %is1c
  %ps1d = getelementptr inbounds [144 x i16], ptr %tmp, i64 0, i32 %is1d
  %s1a16 = load i16, ptr %ps1a, align 2
  %s1b16 = load i16, ptr %ps1b, align 2
  %s1c16 = load i16, ptr %ps1c, align 2
  %s1d16 = load i16, ptr %ps1d, align 2
  %s1a = sext i16 %s1a16 to i32
  %s1b = sext i16 %s1b16 to i32
  %s1c = sext i16 %s1c16 to i32
  %s1d = sext i16 %s1d16 to i32
  %ds1a = sub i32 %s1a, %px
  %ds1b = sub i32 %s1b, %px
  %ds1c = sub i32 %s1c, %px
  %ds1d = sub i32 %s1d, %px
  %cs1a = call i32 @avm_cdef_constrain(i32 %ds1a, i32 %sec_str, i32 %sec_sh)
  %cs1b = call i32 @avm_cdef_constrain(i32 %ds1b, i32 %sec_str, i32 %sec_sh)
  %cs1c = call i32 @avm_cdef_constrain(i32 %ds1c, i32 %sec_str, i32 %sec_sh)
  %cs1d = call i32 @avm_cdef_constrain(i32 %ds1d, i32 %sec_str, i32 %sec_sh)
  %ss1_0 = add i32 %cs1a, %cs1b
  %ss1_1 = add i32 %cs1c, %cs1d
  %ss1   = add i32 %ss1_0, %ss1_1
  %sum_a = add i32 %sum_in, %ss0
  %sum_f = add i32 %sum_a, %ss1
  %sf_neg = icmp slt i32 %sum_f, 0
  %sf_ni  = zext i1 %sf_neg to i32
  %sf_0   = sub i32 %sum_f, %sf_ni
  %sf_1   = add i32 %sf_0, 8
  %sf_2   = ashr i32 %sf_1, 4
  %raw_o  = add i32 %px, %sf_2
  br i1 %both_ps, label %do_clip, label %fx_st

do_clip:
  %mn4  = call i32 @llvm.umin.i32(i32 %s0a, i32 %mn_in)
  %mx4  = call i32 @llvm.smax.i32(i32 %s0a, i32 %mx_in)
  %mn5  = call i32 @llvm.umin.i32(i32 %s0b, i32 %mn4)
  %mx5  = call i32 @llvm.smax.i32(i32 %s0b, i32 %mx4)
  %mn6  = call i32 @llvm.umin.i32(i32 %s0c, i32 %mn5)
  %mx6  = call i32 @llvm.smax.i32(i32 %s0c, i32 %mx5)
  %mn7  = call i32 @llvm.umin.i32(i32 %s0d, i32 %mn6)
  %mx7  = call i32 @llvm.smax.i32(i32 %s0d, i32 %mx6)
  %mn8  = call i32 @llvm.umin.i32(i32 %s1a, i32 %mn7)
  %mx8  = call i32 @llvm.smax.i32(i32 %s1a, i32 %mx7)
  %mn9  = call i32 @llvm.umin.i32(i32 %s1b, i32 %mn8)
  %mx9  = call i32 @llvm.smax.i32(i32 %s1b, i32 %mx8)
  %mn10 = call i32 @llvm.umin.i32(i32 %s1c, i32 %mn9)
  %mx10 = call i32 @llvm.smax.i32(i32 %s1c, i32 %mx9)
  %mn11 = call i32 @llvm.umin.i32(i32 %s1d, i32 %mn10)
  %mx11 = call i32 @llvm.smax.i32(i32 %s1d, i32 %mx10)
  %cl0  = call i32 @llvm.smax.i32(i32 %raw_o, i32 %mn11)
  %cl1  = call i32 @llvm.smin.i32(i32 %cl0, i32 %mx11)
  br label %fx_st

fx_st:
  %fv_o = phi i32 [ %po_out, %pri_only_fin ], [ %raw_o, %do_sec_shared ], [ %cl1, %do_clip ]
  %o8   = trunc i32 %fv_o to i8
  %dx   = add i32 %bx, %x
  %dx64 = zext i32 %dx to i64
  %doff = add i64 %dro, %dx64
  %pd   = getelementptr inbounds i8, ptr %dst, i64 %doff
  store i8 %o8, ptr %pd, align 1
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, %cw
  br i1 %xc, label %fx, label %fye
fye:
  %yn = add i32 %y, 1
  br label %fy
fexit:
  ret void
}


; Shared Q-adaptive CDEF strength selector: returns y_lvl | (uv_lvl << 8)
; Returns 0 on high-QP leaf B-frames (base_q >= 160) to avoid multi-generation blur on static copied blocks!
define i32 @avm_v15_calc_cdef_lvl(i32 %base_q) {
entry:
  %is_leaf = icmp sge i32 %base_q, 145
  br i1 %is_leaf, label %ret_off, label %calc_on
ret_off:
  ret i32 0
calc_on:
  %lt115 = icmp slt i32 %base_q, 115
  %lt140 = icmp slt i32 %base_q, 140
  %y0 = select i1 %lt140, i32 9, i32 13
  %yl = select i1 %lt115, i32 5, i32 %y0
  %ul = select i1 %lt115, i32 1, i32 5
  %us = shl i32 %ul, 8
  %pk = or i32 %yl, %us
  ret i32 %pk
}

; Band-parallel AV2 In-Loop CDEF worker (filters SB rows [sby_start, sby_end) from pre-copied src_y/u/v)
; When %mi_grid != null (cdef_on_skiptx == 0), skips 8x8 blocks where all 4x4 sub-blocks have skip_txfm=1 (flags & 2).
define void @avm_v15_cdef_band_8bit(
    ptr %y_buf, i32 %ys, ptr %u_buf, ptr %v_buf, i32 %uvs,
    i32 %fw, i32 %fh, i32 %damping, i32 %y_lvl, i32 %uv_lvl,
    ptr %src_y, ptr %src_u, ptr %src_v, i32 %sby_start, i32 %sby_end,
    ptr %mi_grid, i32 %mic) {
entry:
  %uv_w = lshr i32 %fw, 1
  %uv_h = lshr i32 %fh, 1
  %ys64 = zext i32 %ys to i64
  %y_pri = lshr i32 %y_lvl, 2
  %y_s0  = and i32 %y_lvl, 3
  %y_s3  = icmp eq i32 %y_s0, 3
  %y_s3i = zext i1 %y_s3 to i32
  %y_sec = add i32 %y_s0, %y_s3i
  %uv_pri = lshr i32 %uv_lvl, 2
  %uv_s0  = and i32 %uv_lvl, 3
  %uv_s3  = icmp eq i32 %uv_s0, 3
  %uv_s3i = zext i1 %uv_s3 to i32
  %uv_sec = add i32 %uv_s0, %uv_s3i
  %has_dir_0 = icmp ne i32 %y_pri, 0
  %has_dir_1 = icmp ne i32 %uv_pri, 0
  %need_dir  = or i1 %has_dir_0, %has_dir_1
  %p_var = alloca i32, align 4
  %lim_y = call i32 @llvm.smin.i32(i32 %sby_end, i32 %fh)
  %chk_skip = icmp ne ptr %mi_grid, null
  %fh3 = add i32 %fh, 3
  %mir = lshr i32 %fh3, 2
  %mir_m1 = sub i32 %mir, 1
  %mic_m1 = sub i32 %mic, 1
  br label %by_l
by_l:
  %by = phi i32 [ %sby_start, %entry ], [ %byn, %by_e ]
  %by_c = icmp slt i32 %by, %lim_y
  br i1 %by_c, label %bx_l, label %done
bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bxn, %bx_e ]
  %bx_c = icmp slt i32 %bx, %fw
  br i1 %bx_c, label %blk_chk_sk, label %by_e
blk_chk_sk:
  br i1 %chk_skip, label %blk_test_sk, label %blk_do
blk_test_sk:
  %mr0 = lshr i32 %by, 2
  %mc0 = lshr i32 %bx, 2
  %mr1_0 = add i32 %mr0, 1
  %mc1_0 = add i32 %mc0, 1
  %mr1 = call i32 @llvm.smin.i32(i32 %mr1_0, i32 %mir_m1)
  %mc1 = call i32 @llvm.smin.i32(i32 %mc1_0, i32 %mic_m1)
  %r0o = mul i32 %mr0, %mic
  %r1o = mul i32 %mr1, %mic
  %i00 = add i32 %r0o, %mc0
  %i01 = add i32 %r0o, %mc1
  %i10 = add i32 %r1o, %mc0
  %i11 = add i32 %r1o, %mc1
  %b00 = shl i32 %i00, 3
  %b01 = shl i32 %i01, 3
  %b10 = shl i32 %i10, 3
  %b11 = shl i32 %i11, 3
  %b00_64 = zext i32 %b00 to i64
  %b01_64 = zext i32 %b01 to i64
  %b10_64 = zext i32 %b10 to i64
  %b11_64 = zext i32 %b11 to i64
  %pm00 = getelementptr inbounds i8, ptr %mi_grid, i64 %b00_64
  %pm01 = getelementptr inbounds i8, ptr %mi_grid, i64 %b01_64
  %pm10 = getelementptr inbounds i8, ptr %mi_grid, i64 %b10_64
  %pm11 = getelementptr inbounds i8, ptr %mi_grid, i64 %b11_64
  %f00 = load i32, ptr %pm00, align 4
  %f01 = load i32, ptr %pm01, align 4
  %f10 = load i32, ptr %pm10, align 4
  %f11 = load i32, ptr %pm11, align 4
  %fa0 = and i32 %f00, %f01
  %fa1 = and i32 %f10, %f11
  %fa  = and i32 %fa0, %fa1
  %sk_b = and i32 %fa, 2
  %all_sk = icmp ne i32 %sk_b, 0
  br i1 %all_sk, label %bx_e, label %blk_do
blk_do:
  br i1 %need_dir, label %calc_dir, label %dir_ready
calc_dir:
  %by64 = zext i32 %by to i64
  %bx64 = zext i32 %bx to i64
  %dyo0 = mul i64 %by64, %ys64
  %dyo  = add i64 %dyo0, %bx64
  %p_img = getelementptr inbounds i8, ptr %src_y, i64 %dyo
  %dir_v = call i32 @avm_v15_cdef_find_dir(ptr %p_img, i32 %ys, ptr %p_var)
  %var_v = load i32, ptr %p_var, align 4
  br label %dir_ready
dir_ready:
  %dir = phi i32 [ 0, %blk_do ], [ %dir_v, %calc_dir ]
  %var = phi i32 [ 0, %blk_do ], [ %var_v, %calc_dir ]
  %yp_nz = icmp ne i32 %y_pri, 0
  br i1 %yp_nz, label %adj_yp, label %chk_ys_only
adj_yp:
  %adj_p = call i32 @avm_cdef_adjust_strength(i32 %y_pri, i32 %var)
  %any_y0 = or i32 %adj_p, %y_sec
  %do_y0  = icmp ne i32 %any_y0, 0
  br i1 %do_y0, label %run_y, label %do_uv
chk_ys_only:
  %ys_nz = icmp ne i32 %y_sec, 0
  br i1 %ys_nz, label %run_y, label %do_uv
run_y:
  %use_yp = phi i32 [ %adj_p, %adj_yp ], [ 0, %chk_ys_only ]
  %use_yd = phi i32 [ %dir, %adj_yp ], [ 0, %chk_ys_only ]
  call void @avm_v15_cdef_filter_block_8bit(ptr %y_buf, i32 %ys, ptr %src_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 8, i32 8, i32 %use_yp, i32 %y_sec, i32 %use_yd, i32 %damping)
  br label %do_uv
do_uv:
  %uv_nz = icmp ne i32 %uv_lvl, 0
  br i1 %uv_nz, label %run_uv, label %bx_e
run_uv:
  %cbx = lshr i32 %bx, 1
  %cby = lshr i32 %by, 1
  %uvd = select i1 %has_dir_1, i32 %dir, i32 0
  %damp_uv = sub i32 %damping, 1
  call void @avm_v15_cdef_filter_block_8bit(ptr %u_buf, i32 %uvs, ptr %src_u, i32 %uvs, i32 %uv_w, i32 %uv_h, i32 %cbx, i32 %cby, i32 4, i32 4, i32 %uv_pri, i32 %uv_sec, i32 %uvd, i32 %damp_uv)
  call void @avm_v15_cdef_filter_block_8bit(ptr %v_buf, i32 %uvs, ptr %src_v, i32 %uvs, i32 %uv_w, i32 %uv_h, i32 %cbx, i32 %cby, i32 4, i32 4, i32 %uv_pri, i32 %uv_sec, i32 %uvd, i32 %damp_uv)
  br label %bx_e
bx_e:
  %bxn = add i32 %bx, 8
  br label %bx_l
by_e:
  %byn = add i32 %by, 8
  br label %by_l
done:
  ret void
}

; Top-level AV2 In-Loop CDEF frame filter (n_strengths == 1, on_skiptx == 1)
; src_y/u/v are caller-provided scratch planes (zero-malloc, WASM-safe!)
define void @avm_v15_cdef_frame_8bit(
    ptr %y_buf, i32 %ys, ptr %u_buf, ptr %v_buf, i32 %uvs,
    i32 %fw, i32 %fh, ptr %mi_grid, i32 %mic, i32 %is_kf,
    i32 %damping, i32 %y_lvl, i32 %uv_lvl, ptr %src_y, ptr %src_u, ptr %src_v) {
entry:
  %no_y = icmp eq i32 %y_lvl, 0
  %no_uv = icmp eq i32 %uv_lvl, 0
  %no_any = and i1 %no_y, %no_uv
  br i1 %no_any, label %ret_now, label %setup
ret_now:
  ret void
setup:
  %uv_h = lshr i32 %fh, 1
  %ys64 = zext i32 %ys to i64
  %fh64 = zext i32 %fh to i64
  %uvs64 = zext i32 %uvs to i64
  %uvh64 = zext i32 %uv_h to i64
  %y_bytes = mul i64 %ys64, %fh64
  %uv_bytes = mul i64 %uvs64, %uvh64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %src_y, ptr align 1 %y_buf, i64 %y_bytes, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %src_u, ptr align 1 %u_buf, i64 %uv_bytes, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %src_v, ptr align 1 %v_buf, i64 %uv_bytes, i1 false)
  %onsk_b = icmp ne i32 %is_kf, 0
  %mig_use = select i1 %onsk_b, ptr null, ptr %mi_grid
  call void @avm_v15_cdef_band_8bit(ptr %y_buf, i32 %ys, ptr %u_buf, ptr %v_buf, i32 %uvs, i32 %fw, i32 %fh, i32 %damping, i32 %y_lvl, i32 %uv_lvl, ptr %src_y, ptr %src_u, ptr %src_v, i32 0, i32 %fh, ptr %mig_use, i32 %mic)
  ret void
}

; ============================================================================
; AV2 Normative CfL (Chroma-from-Luma) — Explicit & Implicit (dav2d ipred_tmpl.c)
; Zero-libc, portable pure LLVM 23 IR (ARM64, x86_64, WASM32).
; ============================================================================

define internal i32 @avm_fast_div32_dc(i32 %num, i32 %den) {
entry:
  %lz   = call i32 @llvm.ctlz.i32(i32 %den, i1 true)
  %sh0  = sub i32 31, %lz
  %p2   = shl i32 1, %sh0
  %rem  = sub i32 %den, %p2
  %s7   = sub i32 7, %sh0
  %idx  = shl i32 %rem, %s7
  %i64  = zext i32 %idx to i64
  %pr   = getelementptr inbounds [129 x i16], ptr @avm_div_recip, i64 0, i64 %i64
  %rv16 = load i16, ptr %pr, align 2
  %rv   = zext i16 %rv16 to i32
  %sh   = add i32 %sh0, 9
  %rnd0 = shl i32 1, %sh
  %rnd  = lshr i32 %rnd0, 1
  %prod = mul i32 %num, %rv
  %sum  = add i32 %prod, %rnd
  %res  = lshr i32 %sum, %sh
  ret i32 %res
}

; Exact dav2d/src/derivation.h derive_alpha(num, den, 0)
define internal i32 @avm_derive_alpha(i32 %num, i32 %den) {
entry:
  %nz_n = icmp ne i32 %num, 0
  %nz_d = icmp sgt i32 %den, 0
  %ok   = and i1 %nz_n, %nz_d
  br i1 %ok, label %calc, label %ret0
ret0:
  ret i32 0
calc:
  %na   = call i32 @llvm.abs.i32(i32 %num, i1 false)
  %lzn  = call i32 @llvm.ctlz.i32(i32 %na, i1 true)
  %sh_n = sub i32 31, %lzn
  %lzd  = call i32 @llvm.ctlz.i32(i32 %den, i1 true)
  %sh_d = sub i32 31, %lzd
  %p2d  = shl i32 1, %sh_d
  %e_d  = sub i32 %den, %p2d

  %d_gt7 = icmp sgt i32 %sh_d, 7
  br i1 %d_gt7, label %fd_hi, label %fd_lo
fd_hi:
  %ds8  = sub i32 %sh_d, 8
  %ds7  = sub i32 %sh_d, 7
  %drnd = shl i32 1, %ds8
  %de1  = add i32 %e_d, %drnd
  %fd_h = lshr i32 %de1, %ds7
  br label %fd_m
fd_lo:
  %d7s  = sub i32 7, %sh_d
  %fd_l = shl i32 %e_d, %d7s
  br label %fd_m
fd_m:
  %f_d = phi i32 [ %fd_h, %fd_hi ], [ %fd_l, %fd_lo ]

  %n_gt7 = icmp sgt i32 %sh_n, 7
  br i1 %n_gt7, label %fn_hi, label %fn_lo
fn_hi:
  %ns8  = sub i32 %sh_n, 8
  %ns7  = sub i32 %sh_n, 7
  %nrnd = shl i32 1, %ns8
  %na1  = add i32 %na, %nrnd
  %fn_h = lshr i32 %na1, %ns7
  br label %fn_m
fn_lo:
  %n7s  = sub i32 7, %sh_n
  %fn_l = shl i32 %na, %n7s
  br label %fn_m
fn_m:
  %f_n = phi i32 [ %fn_h, %fn_hi ], [ %fn_l, %fn_lo ]

  %sa0 = sub i32 %sh_d, %sh_n
  %sa  = sub i32 %sa0, 8
  %ok_sa = icmp sle i32 %sa, 1
  br i1 %ok_sa, label %do_div, label %ret0
do_div:
  %sh0 = add i32 16, %sa
  %neg_sh = icmp slt i32 %sh0, 0
  br i1 %neg_sh, label %use_max, label %div_calc
div_calc:
  %fd64 = zext i32 %f_d to i64
  %pr   = getelementptr inbounds [129 x i16], ptr @avm_div_recip, i64 0, i64 %fd64
  %rv16 = load i16, ptr %pr, align 2
  %rv   = zext i16 %rv16 to i32
  %pr0  = mul i32 %rv, %f_n
  %ta0  = ashr i32 %pr0, %sh0
  %ta1  = call i32 @llvm.smin.i32(i32 %ta0, i32 511)
  br label %have_ta
use_max:
  br label %have_ta
have_ta:
  %ta = phi i32 [ %ta1, %div_calc ], [ 511, %use_max ]
  %is_neg = icmp slt i32 %num, 0
  %ta_neg = sub i32 0, %ta
  %res    = select i1 %is_neg, i32 %ta_neg, i32 %ta
  ret i32 %res
}

; Spec-exact AV2 8-bit 4:2:0 CfL predictor (CFL_FLT_TYPE_UNIFORM, Explicit + Implicit)
; Matches dav2d/src/ipred_tmpl.c:cfl_pred(ss_hor=1, ss_ver=1, filter=UNIFORM) bit-for-bit!
define void @avm_v15_cfl_pred_8bit(
    ptr %y_blk, i32 %ys, ptr %u_blk, ptr %v_blk, i32 %uvs,
    ptr %u_dst, ptr %v_dst, i32 %dst_stride,
    i32 %cw, i32 %ch, i32 %xlim, i32 %ylim,
    i32 %has_t, i32 %has_l, i32 %is_top_sb_edge,
    i32 %implicit, i32 %alpha_u_raw, i32 %alpha_v_raw) {
entry:
  %edge0 = alloca [8 x i32], align 16
  %edge1 = alloca [8 x i32], align 16
  %edge2 = alloca [8 x i32], align 16
  %ys64  = sext i32 %ys to i64
  %uvs64 = sext i32 %uvs to i64
  %ds64  = sext i32 %dst_stride to i64
  %ys2   = shl i64 %ys64, 1
  %skiph_b = icmp eq i32 %cw, 64
  %skipv_b = icmp eq i32 %ch, 64
  %ht_b  = icmp ne i32 %has_t, 0
  %hl_b  = icmp ne i32 %has_l, 0
  %imp_b = icmp ne i32 %implicit, 0

  ; Compute n_top, n_left for implicit CfL
  br i1 %imp_b, label %calc_ntnl, label %ntnl_done
calc_ntnl:
  %both_tl = and i1 %ht_b, %hl_b
  br i1 %both_tl, label %ntnl_both, label %ntnl_one
ntnl_both:
  %ch2 = shl i32 %ch, 1
  %cw2 = shl i32 %cw, 1
  %w_gt = icmp sgt i32 %cw, %ch2
  %h_gt = icmp sgt i32 %ch, %cw2
  %nt_b0 = select i1 %h_gt, i32 0, i32 4
  %nl_b0 = select i1 %h_gt, i32 8, i32 4
  %nt_b  = select i1 %w_gt, i32 8, i32 %nt_b0
  %nl_b  = select i1 %w_gt, i32 0, i32 %nl_b0
  br label %ntnl_done
ntnl_one:
  %mw8 = call i32 @llvm.smin.i32(i32 %cw, i32 8)
  %mh8 = call i32 @llvm.smin.i32(i32 %ch, i32 8)
  %nt_o = select i1 %ht_b, i32 %mw8, i32 0
  %nl_o = select i1 %hl_b, i32 %mh8, i32 0
  br label %ntnl_done
ntnl_done:
  %n_top  = phi i32 [ 0, %entry ], [ %nt_b, %ntnl_both ], [ %nt_o, %ntnl_one ]
  %n_left = phi i32 [ 0, %entry ], [ %nl_b, %ntnl_both ], [ %nl_o, %ntnl_one ]

  ; --- LEFT BORDER ---
  br i1 %hl_b, label %left_init, label %top_check

left_init:
  %has_nl = icmp sgt i32 %n_left, 0
  %nl_tz  = call i32 @llvm.cttz.i32(i32 %n_left, i1 false)
  %lstep  = lshr i32 %ch, %nl_tz
  %lsm1   = sub i32 %lstep, 1
  %lsh2   = lshr i32 %lstep, 1
  %yl_p0  = getelementptr i8, ptr %y_blk, i64 -2
  %ul_p0  = getelementptr i8, ptr %u_blk, i64 -1
  %vl_p0  = getelementptr i8, ptr %v_blk, i64 -1
  br label %left_l

left_l:
  %ly   = phi i32 [ 0, %left_init ], [ %ly_n, %left_next ]
  %ld0  = phi i32 [ 0, %left_init ], [ %ld0_n, %left_next ]
  %ld1  = phi i32 [ 0, %left_init ], [ %ld1_n, %left_next ]
  %ld2  = phi i32 [ 0, %left_init ], [ %ld2_n, %left_next ]
  %lei  = phi i32 [ 0, %left_init ], [ %lei_n, %left_next ]
  %last_l = phi i32 [ 0, %left_init ], [ %lv_cur, %left_next ]
  %yl_p = phi ptr [ %yl_p0, %left_init ], [ %yl_pn, %left_next ]
  %ul_p = phi ptr [ %ul_p0, %left_init ], [ %ul_pn, %left_next ]
  %vl_p = phi ptr [ %vl_p0, %left_init ], [ %vl_pn, %left_next ]
  %ly_d = icmp sge i32 %ly, %ch
  br i1 %ly_d, label %top_check, label %left_b

left_b:
  %in_yl = icmp slt i32 %ly, %ylim
  br i1 %in_yl, label %left_rd, label %left_pad

left_rd:
  %y00_8 = load i8, ptr %yl_p, align 1
  %py01  = getelementptr inbounds i8, ptr %yl_p, i64 1
  %y01_8 = load i8, ptr %py01, align 1
  %py10  = getelementptr inbounds i8, ptr %yl_p, i64 %ys64
  %y10_8 = load i8, ptr %py10, align 1
  %py11  = getelementptr inbounds i8, ptr %py10, i64 1
  %y11_8 = load i8, ptr %py11, align 1
  %y00 = zext i8 %y00_8 to i32
  %y01 = zext i8 %y01_8 to i32
  %y10 = zext i8 %y10_8 to i32
  %y11 = zext i8 %y11_8 to i32
  %ys0 = add i32 %y00, %y01
  %ys1 = add i32 %y10, %y11
  %ys2v = add i32 %ys0, %ys1
  %lv_rd = shl i32 %ys2v, 1
  %uv_8 = load i8, ptr %ul_p, align 1
  %vv_8 = load i8, ptr %vl_p, align 1
  %uv_rd = zext i8 %uv_8 to i32
  %vv_rd = zext i8 %vv_8 to i32
  %yl_p1 = getelementptr i8, ptr %yl_p, i64 %ys2
  %ul_p1 = getelementptr i8, ptr %ul_p, i64 %uvs64
  %vl_p1 = getelementptr i8, ptr %vl_p, i64 %uvs64
  br label %left_acc

left_pad:
  %neg_uvs = sub i64 0, %uvs64
  %ul_prev = getelementptr i8, ptr %ul_p, i64 %neg_uvs
  %vl_prev = getelementptr i8, ptr %vl_p, i64 %neg_uvs
  %uvp8 = load i8, ptr %ul_prev, align 1
  %vvp8 = load i8, ptr %vl_prev, align 1
  %uv_pd = zext i8 %uvp8 to i32
  %vv_pd = zext i8 %vvp8 to i32
  br label %left_acc

left_acc:
  %lv_cur = phi i32 [ %lv_rd, %left_rd ], [ %last_l, %left_pad ]
  %uv_cur = phi i32 [ %uv_rd, %left_rd ], [ %uv_pd, %left_pad ]
  %vv_cur = phi i32 [ %vv_rd, %left_rd ], [ %vv_pd, %left_pad ]
  %yl_pn  = phi ptr [ %yl_p1, %left_rd ], [ %yl_p, %left_pad ]
  %ul_pn  = phi ptr [ %ul_p1, %left_rd ], [ %ul_p, %left_pad ]
  %vl_pn  = phi ptr [ %vl_p1, %left_rd ], [ %vl_p, %left_pad ]

  %ly_odd = and i32 %ly, 1
  %ly_sk  = icmp ne i32 %ly_odd, 0
  %do_skv = and i1 %skipv_b, %ly_sk
  %ad0 = add i32 %ld0, %lv_cur
  %ad1 = add i32 %ld1, %uv_cur
  %ad2 = add i32 %ld2, %vv_cur
  %ld0_n = select i1 %do_skv, i32 %ld0, i32 %ad0
  %ld1_n = select i1 %do_skv, i32 %ld1, i32 %ad1
  %ld2_n = select i1 %do_skv, i32 %ld2, i32 %ad2

  %l_m = and i32 %ly, %lsm1
  %l_x = xor i32 %l_m, %lsh2
  %l_hit0 = icmp eq i32 %l_x, 0
  %l_hit  = and i1 %has_nl, %l_hit0
  br i1 %l_hit, label %left_smp, label %left_next

left_smp:
  %ei64 = zext i32 %lei to i64
  %lv_d8 = lshr i32 %lv_cur, 3
  %pe0 = getelementptr inbounds [8 x i32], ptr %edge0, i64 0, i64 %ei64
  %pe1 = getelementptr inbounds [8 x i32], ptr %edge1, i64 0, i64 %ei64
  %pe2 = getelementptr inbounds [8 x i32], ptr %edge2, i64 0, i64 %ei64
  store i32 %lv_d8,  ptr %pe0, align 4
  store i32 %uv_cur, ptr %pe1, align 4
  store i32 %vv_cur, ptr %pe2, align 4
  %lei_1 = add i32 %lei, 1
  br label %left_next

left_next:
  %lei_n = phi i32 [ %lei, %left_acc ], [ %lei_1, %left_smp ]
  %ly_n  = add nuw nsw i32 %ly, 1
  br label %left_l

  ; --- TOP BORDER ---
top_check:
  %dc0_l = phi i32 [ 0, %ntnl_done ], [ %ld0, %left_l ]
  %dc1_l = phi i32 [ 0, %ntnl_done ], [ %ld1, %left_l ]
  %dc2_l = phi i32 [ 0, %ntnl_done ], [ %ld2, %left_l ]
  %ei_l  = phi i32 [ 0, %ntnl_done ], [ %lei, %left_l ]
  br i1 %ht_b, label %top_init, label %dc_finalize

top_init:
  %has_nt = icmp sgt i32 %n_top, 0
  %nt_tz  = call i32 @llvm.cttz.i32(i32 %n_top, i1 false)
  %tstep  = lshr i32 %cw, %nt_tz
  %tsm1   = sub i32 %tstep, 1
  %tsh2   = lshr i32 %tstep, 1
  %is_tsb = icmp ne i32 %is_top_sb_edge, 0
  %neg_ys = sub i64 0, %ys64
  %neg_ys2 = sub i64 0, %ys2
  %ytop_o = select i1 %is_tsb, i64 %neg_ys, i64 %neg_ys2
  %t_bot  = select i1 %is_tsb, i64 0, i64 %ys64
  %yt_p   = getelementptr i8, ptr %y_blk, i64 %ytop_o
  %neg_uvs_t = sub i64 0, %uvs64
  %ut_p   = getelementptr i8, ptr %u_blk, i64 %neg_uvs_t
  %vt_p   = getelementptr i8, ptr %v_blk, i64 %neg_uvs_t
  %xlm1   = sub i32 %xlim, 1
  %xlm1_64 = sext i32 %xlm1 to i64
  br label %top_l

top_l:
  %tx   = phi i32 [ 0, %top_init ], [ %tx_n, %top_next ]
  %td0  = phi i32 [ %dc0_l, %top_init ], [ %td0_n, %top_next ]
  %td1  = phi i32 [ %dc1_l, %top_init ], [ %td1_n, %top_next ]
  %td2  = phi i32 [ %dc2_l, %top_init ], [ %td2_n, %top_next ]
  %tei  = phi i32 [ %ei_l,  %top_init ], [ %tei_n, %top_next ]
  %last_t = phi i32 [ 0, %top_init ], [ %tv_cur, %top_next ]
  %tx_d = icmp sge i32 %tx, %cw
  br i1 %tx_d, label %dc_finalize, label %top_b

top_b:
  %in_xl = icmp slt i32 %tx, %xlim
  br i1 %in_xl, label %top_rd, label %top_pad

top_rd:
  %tx64 = zext i32 %tx to i64
  %txl  = shl i64 %tx64, 1
  %txl1 = add i64 %txl, 1
  %ty00p = getelementptr inbounds i8, ptr %yt_p, i64 %txl
  %ty01p = getelementptr inbounds i8, ptr %yt_p, i64 %txl1
  %ty10p = getelementptr inbounds i8, ptr %ty00p, i64 %t_bot
  %ty11p = getelementptr inbounds i8, ptr %ty01p, i64 %t_bot
  %ty00_8 = load i8, ptr %ty00p, align 1
  %ty01_8 = load i8, ptr %ty01p, align 1
  %ty10_8 = load i8, ptr %ty10p, align 1
  %ty11_8 = load i8, ptr %ty11p, align 1
  %ty00 = zext i8 %ty00_8 to i32
  %ty01 = zext i8 %ty01_8 to i32
  %ty10 = zext i8 %ty10_8 to i32
  %ty11 = zext i8 %ty11_8 to i32
  %ts0  = add i32 %ty00, %ty01
  %ts1  = add i32 %ty10, %ty11
  %ts2  = add i32 %ts0, %ts1
  %tv_rd = shl i32 %ts2, 1
  %ptu  = getelementptr inbounds i8, ptr %ut_p, i64 %tx64
  %ptv  = getelementptr inbounds i8, ptr %vt_p, i64 %tx64
  %tu8  = load i8, ptr %ptu, align 1
  %tv8  = load i8, ptr %ptv, align 1
  %tu_rd = zext i8 %tu8 to i32
  %tv_rd2 = zext i8 %tv8 to i32
  br label %top_acc

top_pad:
  %ptup = getelementptr inbounds i8, ptr %ut_p, i64 %xlm1_64
  %ptvp = getelementptr inbounds i8, ptr %vt_p, i64 %xlm1_64
  %tup8 = load i8, ptr %ptup, align 1
  %tvp8 = load i8, ptr %ptvp, align 1
  %tu_pd = zext i8 %tup8 to i32
  %tv_pd = zext i8 %tvp8 to i32
  br label %top_acc

top_acc:
  %tv_cur = phi i32 [ %tv_rd, %top_rd ], [ %last_t, %top_pad ]
  %tu_cur = phi i32 [ %tu_rd, %top_rd ], [ %tu_pd, %top_pad ]
  %tv2_cur = phi i32 [ %tv_rd2, %top_rd ], [ %tv_pd, %top_pad ]
  %tx_odd = and i32 %tx, 1
  %tx_sk  = icmp ne i32 %tx_odd, 0
  %do_skh = and i1 %skiph_b, %tx_sk
  %at0 = add i32 %td0, %tv_cur
  %at1 = add i32 %td1, %tu_cur
  %at2 = add i32 %td2, %tv2_cur
  %td0_n = select i1 %do_skh, i32 %td0, i32 %at0
  %td1_n = select i1 %do_skh, i32 %td1, i32 %at1
  %td2_n = select i1 %do_skh, i32 %td2, i32 %at2

  %t_m = and i32 %tx, %tsm1
  %t_x = xor i32 %t_m, %tsh2
  %t_hit0 = icmp eq i32 %t_x, 0
  %t_hit  = and i1 %has_nt, %t_hit0
  br i1 %t_hit, label %top_smp, label %top_next

top_smp:
  %tei64 = zext i32 %tei to i64
  %tv_d8 = lshr i32 %tv_cur, 3
  %pte0 = getelementptr inbounds [8 x i32], ptr %edge0, i64 0, i64 %tei64
  %pte1 = getelementptr inbounds [8 x i32], ptr %edge1, i64 0, i64 %tei64
  %pte2 = getelementptr inbounds [8 x i32], ptr %edge2, i64 0, i64 %tei64
  store i32 %tv_d8,   ptr %pte0, align 4
  store i32 %tu_cur,  ptr %pte1, align 4
  store i32 %tv2_cur, ptr %pte2, align 4
  %tei_1 = add i32 %tei, 1
  br label %top_next

top_next:
  %tei_n = phi i32 [ %tei, %top_acc ], [ %tei_1, %top_smp ]
  %tx_n  = add nuw nsw i32 %tx, 1
  br label %top_l

  ; --- DC FINALIZE ---
dc_finalize:
  %dc0_s = phi i32 [ %dc0_l, %top_check ], [ %td0, %top_l ]
  %dc1_s = phi i32 [ %dc1_l, %top_check ], [ %td1, %top_l ]
  %dc2_s = phi i32 [ %dc2_l, %top_check ], [ %td2, %top_l ]
  %any_tl = or i1 %ht_b, %hl_b
  br i1 %any_tl, label %dc_div, label %dc_def

dc_def:
  br label %alpha_calc

dc_div:
  %skh_i = zext i1 %skiph_b to i32
  %skv_i = zext i1 %skipv_b to i32
  %cw_s  = lshr i32 %cw, %skh_i
  %ch_s  = lshr i32 %ch, %skv_i
  %npx_t = select i1 %ht_b, i32 %cw_s, i32 0
  %npx_l = select i1 %hl_b, i32 %ch_s, i32 0
  %npx   = add i32 %npx_t, %npx_l
  %npx_m1 = sub i32 %npx, 1
  %npx_and = and i32 %npx, %npx_m1
  %is_p2 = icmp eq i32 %npx_and, 0
  br i1 %is_p2, label %dc_p2, label %dc_np2

dc_p2:
  %sh_p2 = call i32 @llvm.cttz.i32(i32 %npx, i1 true)
  %rnd_p2 = lshr i32 %npx, 1
  %d0_a = add i32 %dc0_s, %rnd_p2
  %d1_a = add i32 %dc1_s, %rnd_p2
  %d2_a = add i32 %dc2_s, %rnd_p2
  %d0_p = lshr i32 %d0_a, %sh_p2
  %d1_p = lshr i32 %d1_a, %sh_p2
  %d2_p = lshr i32 %d2_a, %sh_p2
  br label %alpha_calc

dc_np2:
  %d0_q0 = call i32 @avm_fast_div32_dc(i32 %dc0_s, i32 %npx)
  %d1_q0 = call i32 @avm_fast_div32_dc(i32 %dc1_s, i32 %npx)
  %d2_q0 = call i32 @avm_fast_div32_dc(i32 %dc2_s, i32 %npx)
  %d0_q = call i32 @llvm.umin.i32(i32 %d0_q0, i32 2047)
  %d1_q = call i32 @llvm.umin.i32(i32 %d1_q0, i32 255)
  %d2_q = call i32 @llvm.umin.i32(i32 %d2_q0, i32 255)
  br label %alpha_calc

  ; --- ALPHA COMPUTATION ---
alpha_calc:
  %dc0 = phi i32 [ 1024, %dc_def ], [ %d0_p, %dc_p2 ], [ %d0_q, %dc_np2 ]
  %dc1 = phi i32 [ 128,  %dc_def ], [ %d1_p, %dc_p2 ], [ %d1_q, %dc_np2 ]
  %dc2 = phi i32 [ 128,  %dc_def ], [ %d2_p, %dc_p2 ], [ %d2_q, %dc_np2 ]
  br i1 %imp_b, label %imp_loop_init, label %exp_alpha

exp_alpha:
  %au_e = shl i32 %alpha_u_raw, 5
  %av_e = shl i32 %alpha_v_raw, 5
  br label %render_init

imp_loop_init:
  %ncnt = add i32 %n_top, %n_left
  %nc_gt0 = icmp sgt i32 %ncnt, 0
  br i1 %nc_gt0, label %imp_l, label %imp_zero

imp_zero:
  br label %render_init

imp_l:
  %ii    = phi i32 [ 0, %imp_loop_init ], [ %ii_n, %imp_l ]
  %sx    = phi i32 [ 0, %imp_loop_init ], [ %sx_n, %imp_l ]
  %sy0   = phi i32 [ 0, %imp_loop_init ], [ %sy0_n, %imp_l ]
  %sy1   = phi i32 [ 0, %imp_loop_init ], [ %sy1_n, %imp_l ]
  %sxx   = phi i32 [ 0, %imp_loop_init ], [ %sxx_n, %imp_l ]
  %sxy0  = phi i32 [ 0, %imp_loop_init ], [ %sxy0_n, %imp_l ]
  %sxy1  = phi i32 [ 0, %imp_loop_init ], [ %sxy1_n, %imp_l ]
  %ii64  = zext i32 %ii to i64
  %px_p  = getelementptr inbounds [8 x i32], ptr %edge0, i64 0, i64 %ii64
  %py0_p = getelementptr inbounds [8 x i32], ptr %edge1, i64 0, i64 %ii64
  %py1_p = getelementptr inbounds [8 x i32], ptr %edge2, i64 0, i64 %ii64
  %ex    = load i32, ptr %px_p, align 4
  %ey0   = load i32, ptr %py0_p, align 4
  %ey1   = load i32, ptr %py1_p, align 4
  %sx_n  = add i32 %sx, %ex
  %sy0_n = add i32 %sy0, %ey0
  %sy1_n = add i32 %sy1, %ey1
  %xx_v  = mul i32 %ex, %ex
  %xy0_v = mul i32 %ex, %ey0
  %xy1_v = mul i32 %ex, %ey1
  %sxx_n  = add i32 %sxx, %xx_v
  %sxy0_n = add i32 %sxy0, %xy0_v
  %sxy1_n = add i32 %sxy1, %xy1_v
  %ii_n  = add nuw nsw i32 %ii, 1
  %ii_c  = icmp slt i32 %ii_n, %ncnt
  br i1 %ii_c, label %imp_l, label %imp_fin

imp_fin:
  %cl2   = call i32 @llvm.cttz.i32(i32 %ncnt, i1 true)
  %cl2_64 = zext i32 %cl2 to i64
  %sx64  = sext i32 %sx_n to i64
  %sy064 = sext i32 %sy0_n to i64
  %sy164 = sext i32 %sy1_n to i64
  %mxx   = mul i64 %sx64, %sx64
  %mxx_s = ashr i64 %mxx, %cl2_64
  %mxx_32 = trunc i64 %mxx_s to i32
  %den_i = sub i32 %sxx_n, %mxx_32
  %mxy0  = mul i64 %sx64, %sy064
  %mxy0_s = ashr i64 %mxy0, %cl2_64
  %mxy0_32 = trunc i64 %mxy0_s to i32
  %num0  = sub i32 %sxy0_n, %mxy0_32
  %mxy1  = mul i64 %sx64, %sy164
  %mxy1_s = ashr i64 %mxy1, %cl2_64
  %mxy1_32 = trunc i64 %mxy1_s to i32
  %num1  = sub i32 %sxy1_n, %mxy1_32
  %au_i  = call i32 @avm_derive_alpha(i32 %num0, i32 %den_i)
  %av_i  = call i32 @avm_derive_alpha(i32 %num1, i32 %den_i)
  br label %render_init

  ; --- RENDER U & V PREDICTIONS ---
render_init:
  %alpha_u = phi i32 [ %au_e, %exp_alpha ], [ 0, %imp_zero ], [ %au_i, %imp_fin ]
  %alpha_v = phi i32 [ %av_e, %exp_alpha ], [ 0, %imp_zero ], [ %av_i, %imp_fin ]
  %dc1_8   = trunc i32 %dc1 to i8
  %dc2_8   = trunc i32 %dc2 to i8
  %cw64    = zext i32 %cw to i64
  %au_nz   = icmp ne i32 %alpha_u, 0
  %av_nz   = icmp ne i32 %alpha_v, 0
  %any_a   = or i1 %au_nz, %av_nz

  ; Splat DC if alpha == 0
  br i1 %au_nz, label %chk_splat_v, label %splat_u_init
splat_u_init:
  br label %splat_u_l
splat_u_l:
  %su_y = phi i32 [ 0, %splat_u_init ], [ %su_yn, %splat_u_l ]
  %su_y64 = zext i32 %su_y to i64
  %su_o = mul i64 %su_y64, %ds64
  %su_p = getelementptr inbounds i8, ptr %u_dst, i64 %su_o
  call void @llvm.memset.p0.i64(ptr align 1 %su_p, i8 %dc1_8, i64 %cw64, i1 false)
  %su_yn = add nuw nsw i32 %su_y, 1
  %su_c = icmp slt i32 %su_yn, %ch
  br i1 %su_c, label %splat_u_l, label %chk_splat_v

chk_splat_v:
  br i1 %av_nz, label %chk_any_a, label %splat_v_init
splat_v_init:
  br label %splat_v_l
splat_v_l:
  %sv_y = phi i32 [ 0, %splat_v_init ], [ %sv_yn, %splat_v_l ]
  %sv_y64 = zext i32 %sv_y to i64
  %sv_o = mul i64 %sv_y64, %ds64
  %sv_p = getelementptr inbounds i8, ptr %v_dst, i64 %sv_o
  call void @llvm.memset.p0.i64(ptr align 1 %sv_p, i8 %dc2_8, i64 %cw64, i1 false)
  %sv_yn = add nuw nsw i32 %sv_y, 1
  %sv_c = icmp slt i32 %sv_yn, %ch
  br i1 %sv_c, label %splat_v_l, label %chk_any_a

chk_any_a:
  br i1 %any_a, label %ry_l, label %done

ry_l:
  %ry = phi i32 [ 0, %chk_any_a ], [ %ry_n, %ry_pad_x_done ]
  %ry_d = icmp sge i32 %ry, %ylim
  br i1 %ry_d, label %pad_y_check, label %ry_init

ry_init:
  %ry64 = zext i32 %ry to i64
  %ry_yoff = mul i64 %ry64, %ys2
  %ry_doff = mul i64 %ry64, %ds64
  %ry_yp0 = getelementptr inbounds i8, ptr %y_blk, i64 %ry_yoff
  %ry_yp1 = getelementptr inbounds i8, ptr %ry_yp0, i64 %ys64
  %ry_up  = getelementptr inbounds i8, ptr %u_dst, i64 %ry_doff
  %ry_vp  = getelementptr inbounds i8, ptr %v_dst, i64 %ry_doff
  br label %rx_l

rx_l:
  %rx = phi i32 [ 0, %ry_init ], [ %rx_n, %rx_next ]
  %rx_d = icmp sge i32 %rx, %xlim
  br i1 %rx_d, label %ry_pad_x, label %rx_b

rx_b:
  %rx64 = zext i32 %rx to i64
  %rxl  = shl i64 %rx64, 1
  %rxl1 = add i64 %rxl, 1
  %p00 = getelementptr inbounds i8, ptr %ry_yp0, i64 %rxl
  %p01 = getelementptr inbounds i8, ptr %ry_yp0, i64 %rxl1
  %p10 = getelementptr inbounds i8, ptr %ry_yp1, i64 %rxl
  %p11 = getelementptr inbounds i8, ptr %ry_yp1, i64 %rxl1
  %b00 = load i8, ptr %p00, align 1
  %b01 = load i8, ptr %p01, align 1
  %b10 = load i8, ptr %p10, align 1
  %b11 = load i8, ptr %p11, align 1
  %v00 = zext i8 %b00 to i32
  %v01 = zext i8 %b01 to i32
  %v10 = zext i8 %b10 to i32
  %v11 = zext i8 %b11 to i32
  %s01 = add i32 %v00, %v01
  %s23 = add i32 %v10, %v11
  %s4  = add i32 %s01, %s23
  %ac0 = shl i32 %s4, 1
  %ac  = sub i32 %ac0, %dc0
  br i1 %au_nz, label %rx_u, label %rx_chk_v

rx_u:
  %du  = mul i32 %alpha_u, %ac
  %dua = call i32 @llvm.abs.i32(i32 %du, i1 false)
  %du1 = add i32 %dua, 1024
  %du2 = lshr i32 %du1, 11
  %dun = icmp slt i32 %du, 0
  %du3 = sub i32 0, %du2
  %du4 = select i1 %dun, i32 %du3, i32 %du2
  %uv0 = add i32 %dc1, %du4
  %uv1 = call i32 @clamp_i32(i32 %uv0, i32 0, i32 255)
  %uv8 = trunc i32 %uv1 to i8
  %pud = getelementptr inbounds i8, ptr %ry_up, i64 %rx64
  store i8 %uv8, ptr %pud, align 1
  br label %rx_chk_v

rx_chk_v:
  br i1 %av_nz, label %rx_v, label %rx_next

rx_v:
  %dv  = mul i32 %alpha_v, %ac
  %dva = call i32 @llvm.abs.i32(i32 %dv, i1 false)
  %dv1 = add i32 %dva, 1024
  %dv2 = lshr i32 %dv1, 11
  %dvn = icmp slt i32 %dv, 0
  %dv3 = sub i32 0, %dv2
  %dv4 = select i1 %dvn, i32 %dv3, i32 %dv2
  %vv0 = add i32 %dc2, %dv4
  %vv1 = call i32 @clamp_i32(i32 %vv0, i32 0, i32 255)
  %vv8 = trunc i32 %vv1 to i8
  %pvd = getelementptr inbounds i8, ptr %ry_vp, i64 %rx64
  store i8 %vv8, ptr %pvd, align 1
  br label %rx_next

rx_next:
  %rx_n = add nuw nsw i32 %rx, 1
  br label %rx_l

ry_pad_x:
  %need_xp = icmp slt i32 %xlim, %cw
  br i1 %need_xp, label %px_init, label %ry_pad_x_done
px_init:
  %xl_m1 = sub i32 %xlim, 1
  %xl_m1_64 = zext i32 %xl_m1 to i64
  %xl_64 = zext i32 %xlim to i64
  %xp_cnt = sub i32 %cw, %xlim
  %xp_c64 = zext i32 %xp_cnt to i64
  br i1 %au_nz, label %px_u, label %px_chk_v
px_u:
  %pul = getelementptr inbounds i8, ptr %ry_up, i64 %xl_m1_64
  %ul_v = load i8, ptr %pul, align 1
  %pup = getelementptr inbounds i8, ptr %ry_up, i64 %xl_64
  call void @llvm.memset.p0.i64(ptr align 1 %pup, i8 %ul_v, i64 %xp_c64, i1 false)
  br label %px_chk_v
px_chk_v:
  br i1 %av_nz, label %px_v, label %ry_pad_x_done
px_v:
  %pvl = getelementptr inbounds i8, ptr %ry_vp, i64 %xl_m1_64
  %vl_v = load i8, ptr %pvl, align 1
  %pvp = getelementptr inbounds i8, ptr %ry_vp, i64 %xl_64
  call void @llvm.memset.p0.i64(ptr align 1 %pvp, i8 %vl_v, i64 %xp_c64, i1 false)
  br label %ry_pad_x_done

ry_pad_x_done:
  %ry_n = add nuw nsw i32 %ry, 1
  br label %ry_l

pad_y_check:
  %need_yp = icmp slt i32 %ylim, %ch
  br i1 %need_yp, label %py_init, label %done
py_init:
  %yl_m1 = sub i32 %ylim, 1
  %yl_m1_64 = zext i32 %yl_m1 to i64
  %yl_off = mul i64 %yl_m1_64, %ds64
  %usrc_py = getelementptr inbounds i8, ptr %u_dst, i64 %yl_off
  %vsrc_py = getelementptr inbounds i8, ptr %v_dst, i64 %yl_off
  br label %py_l
py_l:
  %py = phi i32 [ %ylim, %py_init ], [ %py_n, %py_next ]
  %py_d = icmp sge i32 %py, %ch
  br i1 %py_d, label %done, label %py_b
py_b:
  %py64 = zext i32 %py to i64
  %py_off = mul i64 %py64, %ds64
  br i1 %au_nz, label %py_u, label %py_chk_v
py_u:
  %udst_py = getelementptr inbounds i8, ptr %u_dst, i64 %py_off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %udst_py, ptr align 1 %usrc_py, i64 %cw64, i1 false)
  br label %py_chk_v
py_chk_v:
  br i1 %av_nz, label %py_v, label %py_next
py_v:
  %vdst_py = getelementptr inbounds i8, ptr %v_dst, i64 %py_off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %vdst_py, ptr align 1 %vsrc_py, i64 %cw64, i1 false)
  br label %py_next
py_next:
  %py_n = add nuw nsw i32 %py, 1
  br label %py_l

done:
  ret void
}

; Fast closed-form encoder solver for optimal Explicit CfL alpha_u, alpha_v in [-8..+8]
; Returns packed ((alpha_v + 8) << 8) | (alpha_u + 8)
define i32 @avm_v15_cfl_solve_alpha_8bit(
    ptr %y_blk, i32 %ys, ptr %u_src, ptr %v_src, i32 %src_uvs,
    ptr %u_rec, ptr %v_rec, i32 %rec_uvs,
    i32 %cw, i32 %ch, i32 %has_t, i32 %has_l, i32 %is_top_sb_edge) {
entry:
  ; Compute exact border DC (dc0, dc1, dc2) matching avm_v15_cfl_pred_8bit
  %ys64  = sext i32 %ys to i64
  %ys2   = shl i64 %ys64, 1
  %ruvs64 = sext i32 %rec_uvs to i64
  %suvs64 = sext i32 %src_uvs to i64
  %ht_b  = icmp ne i32 %has_t, 0
  %hl_b  = icmp ne i32 %has_l, 0
  br i1 %hl_b, label %sl_init, label %st_chk
sl_init:
  %yl0 = getelementptr i8, ptr %y_blk, i64 -2
  %ul0 = getelementptr i8, ptr %u_rec, i64 -1
  %vl0 = getelementptr i8, ptr %v_rec, i64 -1
  br label %sl_l
sl_l:
  %ly = phi i32 [ 0, %sl_init ], [ %ly_n, %sl_l ]
  %ld0 = phi i32 [ 0, %sl_init ], [ %ld0_n, %sl_l ]
  %ld1 = phi i32 [ 0, %sl_init ], [ %ld1_n, %sl_l ]
  %ld2 = phi i32 [ 0, %sl_init ], [ %ld2_n, %sl_l ]
  %yl = phi ptr [ %yl0, %sl_init ], [ %yl_n, %sl_l ]
  %ul = phi ptr [ %ul0, %sl_init ], [ %ul_n, %sl_l ]
  %vl = phi ptr [ %vl0, %sl_init ], [ %vl_n, %sl_l ]
  %b00 = load i8, ptr %yl, align 1
  %p01 = getelementptr inbounds i8, ptr %yl, i64 1
  %b01 = load i8, ptr %p01, align 1
  %p10 = getelementptr inbounds i8, ptr %yl, i64 %ys64
  %b10 = load i8, ptr %p10, align 1
  %p11 = getelementptr inbounds i8, ptr %p10, i64 1
  %b11 = load i8, ptr %p11, align 1
  %v00 = zext i8 %b00 to i32
  %v01 = zext i8 %b01 to i32
  %v10 = zext i8 %b10 to i32
  %v11 = zext i8 %b11 to i32
  %s0 = add i32 %v00, %v01
  %s1 = add i32 %v10, %v11
  %s2 = add i32 %s0, %s1
  %lv = shl i32 %s2, 1
  %ub = load i8, ptr %ul, align 1
  %vb = load i8, ptr %vl, align 1
  %uv = zext i8 %ub to i32
  %vv = zext i8 %vb to i32
  %ld0_n = add i32 %ld0, %lv
  %ld1_n = add i32 %ld1, %uv
  %ld2_n = add i32 %ld2, %vv
  %yl_n = getelementptr i8, ptr %yl, i64 %ys2
  %ul_n = getelementptr i8, ptr %ul, i64 %ruvs64
  %vl_n = getelementptr i8, ptr %vl, i64 %ruvs64
  %ly_n = add nuw nsw i32 %ly, 1
  %ly_c = icmp slt i32 %ly_n, %ch
  br i1 %ly_c, label %sl_l, label %st_chk
st_chk:
  %d0_l = phi i32 [ 0, %entry ], [ %ld0_n, %sl_l ]
  %d1_l = phi i32 [ 0, %entry ], [ %ld1_n, %sl_l ]
  %d2_l = phi i32 [ 0, %entry ], [ %ld2_n, %sl_l ]
  br i1 %ht_b, label %st_init, label %sdc_fin
st_init:
  %is_tsb = icmp ne i32 %is_top_sb_edge, 0
  %nys  = sub i64 0, %ys64
  %nys2 = sub i64 0, %ys2
  %yto  = select i1 %is_tsb, i64 %nys, i64 %nys2
  %tbot = select i1 %is_tsb, i64 0, i64 %ys64
  %yt   = getelementptr i8, ptr %y_blk, i64 %yto
  %nruvs = sub i64 0, %ruvs64
  %ut   = getelementptr i8, ptr %u_rec, i64 %nruvs
  %vt   = getelementptr i8, ptr %v_rec, i64 %nruvs
  br label %st_l
st_l:
  %tx  = phi i32 [ 0, %st_init ], [ %tx_n, %st_l ]
  %td0 = phi i32 [ %d0_l, %st_init ], [ %td0_n, %st_l ]
  %td1 = phi i32 [ %d1_l, %st_init ], [ %td1_n, %st_l ]
  %td2 = phi i32 [ %d2_l, %st_init ], [ %td2_n, %st_l ]
  %tx64 = zext i32 %tx to i64
  %txl  = shl i64 %tx64, 1
  %txl1 = add i64 %txl, 1
  %tp00 = getelementptr inbounds i8, ptr %yt, i64 %txl
  %tp01 = getelementptr inbounds i8, ptr %yt, i64 %txl1
  %tp10 = getelementptr inbounds i8, ptr %tp00, i64 %tbot
  %tp11 = getelementptr inbounds i8, ptr %tp01, i64 %tbot
  %tb00 = load i8, ptr %tp00, align 1
  %tb01 = load i8, ptr %tp01, align 1
  %tb10 = load i8, ptr %tp10, align 1
  %tb11 = load i8, ptr %tp11, align 1
  %tv00 = zext i8 %tb00 to i32
  %tv01 = zext i8 %tb01 to i32
  %tv10 = zext i8 %tb10 to i32
  %tv11 = zext i8 %tb11 to i32
  %ts0  = add i32 %tv00, %tv01
  %ts1  = add i32 %tv10, %tv11
  %ts2  = add i32 %ts0, %ts1
  %tv   = shl i32 %ts2, 1
  %tup  = getelementptr inbounds i8, ptr %ut, i64 %tx64
  %tvp  = getelementptr inbounds i8, ptr %vt, i64 %tx64
  %tub  = load i8, ptr %tup, align 1
  %tvb  = load i8, ptr %tvp, align 1
  %tuv  = zext i8 %tub to i32
  %tvv  = zext i8 %tvb to i32
  %td0_n = add i32 %td0, %tv
  %td1_n = add i32 %td1, %tuv
  %td2_n = add i32 %td2, %tvv
  %tx_n = add nuw nsw i32 %tx, 1
  %tx_c = icmp slt i32 %tx_n, %cw
  br i1 %tx_c, label %st_l, label %sdc_fin
sdc_fin:
  %sd0 = phi i32 [ %d0_l, %st_chk ], [ %td0_n, %st_l ]
  %sd1 = phi i32 [ %d1_l, %st_chk ], [ %td1_n, %st_l ]
  %sd2 = phi i32 [ %d2_l, %st_chk ], [ %td2_n, %st_l ]
  %nt0 = select i1 %ht_b, i32 %cw, i32 0
  %nl0 = select i1 %hl_b, i32 %ch, i32 0
  %npx = add i32 %nt0, %nl0
  %has_n = icmp sgt i32 %npx, 0
  %npx_s = select i1 %has_n, i32 %npx, i32 1
  %rnd   = lshr i32 %npx_s, 1
  %q0a   = add i32 %sd0, %rnd
  %q1a   = add i32 %sd1, %rnd
  %q2a   = add i32 %sd2, %rnd
  %q0    = sdiv i32 %q0a, %npx_s
  %q1    = sdiv i32 %q1a, %npx_s
  %q2    = sdiv i32 %q2a, %npx_s
  %dc0   = select i1 %has_n, i32 %q0, i32 1024
  %dc1   = select i1 %has_n, i32 %q1, i32 128
  %dc2   = select i1 %has_n, i32 %q2, i32 128

  ; Accumulate sum(ac*ac), sum(ac*(u-dc1)), sum(ac*(v-dc2))
  br label %ls_y
ls_y:
  %yy = phi i32 [ 0, %sdc_fin ], [ %yy_n, %ls_yn ]
  %saa = phi i64 [ 0, %sdc_fin ], [ %saa_x, %ls_yn ]
  %sau = phi i64 [ 0, %sdc_fin ], [ %sau_x, %ls_yn ]
  %sav = phi i64 [ 0, %sdc_fin ], [ %sav_x, %ls_yn ]
  %yy64 = zext i32 %yy to i64
  %y_off = mul i64 %yy64, %ys2
  %c_off = mul i64 %yy64, %suvs64
  %yp0 = getelementptr inbounds i8, ptr %y_blk, i64 %y_off
  %yp1 = getelementptr inbounds i8, ptr %yp0, i64 %ys64
  %up  = getelementptr inbounds i8, ptr %u_src, i64 %c_off
  %vp  = getelementptr inbounds i8, ptr %v_src, i64 %c_off
  br label %ls_x
ls_x:
  %xx = phi i32 [ 0, %ls_y ], [ %xx_n, %ls_x ]
  %aa = phi i64 [ %saa, %ls_y ], [ %aa_n, %ls_x ]
  %au = phi i64 [ %sau, %ls_y ], [ %au_n, %ls_x ]
  %av = phi i64 [ %sav, %ls_y ], [ %av_n, %ls_x ]
  %xx64 = zext i32 %xx to i64
  %xl   = shl i64 %xx64, 1
  %xl1  = add i64 %xl, 1
  %q00p = getelementptr inbounds i8, ptr %yp0, i64 %xl
  %q01p = getelementptr inbounds i8, ptr %yp0, i64 %xl1
  %q10p = getelementptr inbounds i8, ptr %yp1, i64 %xl
  %q11p = getelementptr inbounds i8, ptr %yp1, i64 %xl1
  %r00 = load i8, ptr %q00p, align 1
  %r01 = load i8, ptr %q01p, align 1
  %r10 = load i8, ptr %q10p, align 1
  %r11 = load i8, ptr %q11p, align 1
  %w00 = zext i8 %r00 to i32
  %w01 = zext i8 %r01 to i32
  %w10 = zext i8 %r10 to i32
  %w11 = zext i8 %r11 to i32
  %ws0 = add i32 %w00, %w01
  %ws1 = add i32 %w10, %w11
  %ws2 = add i32 %ws0, %ws1
  %wac0 = shl i32 %ws2, 1
  %wac = sub i32 %wac0, %dc0
  %pup = getelementptr inbounds i8, ptr %up, i64 %xx64
  %pvp = getelementptr inbounds i8, ptr %vp, i64 %xx64
  %ub8 = load i8, ptr %pup, align 1
  %vb8 = load i8, ptr %pvp, align 1
  %ui  = zext i8 %ub8 to i32
  %vi  = zext i8 %vb8 to i32
  %duv = sub i32 %ui, %dc1
  %dvv = sub i32 %vi, %dc2
  %wac64 = sext i32 %wac to i64
  %du64  = sext i32 %duv to i64
  %dv64  = sext i32 %dvv to i64
  %paa = mul i64 %wac64, %wac64
  %pau = mul i64 %wac64, %du64
  %pav = mul i64 %wac64, %dv64
  %aa_n = add i64 %aa, %paa
  %au_n = add i64 %au, %pau
  %av_n = add i64 %av, %pav
  %xx_n = add nuw nsw i32 %xx, 1
  %xx_c = icmp slt i32 %xx_n, %cw
  br i1 %xx_c, label %ls_x, label %ls_yn
ls_yn:
  %saa_x = phi i64 [ %aa_n, %ls_x ]
  %sau_x = phi i64 [ %au_n, %ls_x ]
  %sav_x = phi i64 [ %av_n, %ls_x ]
  %yy_n  = add nuw nsw i32 %yy, 1
  %yy_c  = icmp slt i32 %yy_n, %ch
  br i1 %yy_c, label %ls_y, label %ls_done
ls_done:
  ; Optimal alpha_raw = round( (sau * 64) / saa ) clamped to [-8..+8]
  ; (since pred = dc + (alpha_raw * 32 * ac) / 2048 = dc + alpha_raw * ac / 64)
  %den_ok = icmp sgt i64 %saa_x, 256
  br i1 %den_ok, label %solve_a, label %ret_zero
ret_zero:
  ret i32 2056 ; (8 << 8) | 8 -> (0, 0)
solve_a:
  %num_u = shl i64 %sau_x, 6
  %num_v = shl i64 %sav_x, 6
  %hd    = lshr i64 %saa_x, 1
  %uneg  = icmp slt i64 %num_u, 0
  %nu_p  = add i64 %num_u, %hd
  %nu_m  = sub i64 %num_u, %hd
  %nu_r  = select i1 %uneg, i64 %nu_m, i64 %nu_p
  %au64  = sdiv i64 %nu_r, %saa_x
  %au32  = trunc i64 %au64 to i32
  %au_c  = call i32 @clamp_i32(i32 %au32, i32 -8, i32 8)

  %vneg  = icmp slt i64 %num_v, 0
  %nv_p  = add i64 %num_v, %hd
  %nv_m  = sub i64 %num_v, %hd
  %nv_r  = select i1 %vneg, i64 %nv_m, i64 %nv_p
  %av64  = sdiv i64 %nv_r, %saa_x
  %av32  = trunc i64 %av64 to i32
  %av_c  = call i32 @clamp_i32(i32 %av32, i32 -8, i32 8)

  %au_o  = add i32 %au_c, 8
  %av_o  = add i32 %av_c, 8
  %av_sh = shl i32 %av_o, 8
  %pk    = or i32 %av_sh, %au_o
  ret i32 %pk
}

; ============================================================================
; AV2 Normative General 1D/2D ADST & FlipADST Transforms (4x4, 8x8, 16x16)
; Matches dav2d/src/itx_1d.c & itx_tmpl.c bit-for-bit!
; ============================================================================

define internal ptr @avm_pick_tx_mat(i32 %tx_idx, i32 %tx1d) {
entry:
  %is4 = icmp eq i32 %tx_idx, 0
  %is8 = icmp eq i32 %tx_idx, 1
  %is_adst = icmp eq i32 %tx1d, 1
  %is_flip = icmp eq i32 %tx1d, 2
  br i1 %is4, label %m4, label %chk8
m4:
  %m4_0 = select i1 %is_adst, ptr @avm_v15_iadst_mat4, ptr @avm_v15_idct_mat4
  %m4_1 = select i1 %is_flip, ptr @avm_v15_iflipadst_mat4, ptr %m4_0
  ret ptr %m4_1
chk8:
  br i1 %is8, label %m8, label %m16
m8:
  %m8_0 = select i1 %is_adst, ptr @avm_v15_iadst_mat8, ptr @avm_v15_idct_mat8
  %m8_1 = select i1 %is_flip, ptr @avm_v15_iflipadst_mat8, ptr %m8_0
  ret ptr %m8_1
m16:
  %m16_0 = select i1 %is_adst, ptr @avm_v15_iadst_mat16, ptr @avm_v15_idct_mat16
  %m16_1 = select i1 %is_flip, ptr @avm_v15_iflipadst_mat16, ptr %m16_0
  ret ptr %m16_1
}

; General SIMD 1D inverse transform + transpose (no even/odd symmetry assumption: supports ADST/FlipADST!)
define internal void @avm_v15_itx1d_gen(ptr %src, ptr %dst, ptr %mat,
                                        i32 %n, i32 %src_stride, i32 %lines,
                                        i32 %shift, i32 %cmin, i32 %cmax) {
entry:
  %sm1 = sub i32 %shift, 1
  %add = shl i32 1, %sm1
  %n64 = sext i32 %n to i64
  %l64 = sext i32 %lines to i64
  %ss64 = sext i32 %src_stride to i64
  %is4 = icmp eq i32 %n, 4
  br i1 %is4, label %g4_init, label %g8_init

g4_init:
  %va4_i = insertelement <4 x i32> poison, i32 %add, i64 0
  %va4   = shufflevector <4 x i32> %va4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vs4_i = insertelement <4 x i32> poison, i32 %shift, i64 0
  %vs4   = shufflevector <4 x i32> %vs4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vlo4_i = insertelement <4 x i32> poison, i32 %cmin, i64 0
  %vlo4   = shufflevector <4 x i32> %vlo4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vhi4_i = insertelement <4 x i32> poison, i32 %cmax, i64 0
  %vhi4   = shufflevector <4 x i32> %vhi4_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %pm4_1 = getelementptr inbounds i32, ptr %mat, i64 4
  %pm4_2 = getelementptr inbounds i32, ptr %mat, i64 8
  %pm4_3 = getelementptr inbounds i32, ptr %mat, i64 12
  %mr0 = load <4 x i32>, ptr %mat, align 4
  %mr1 = load <4 x i32>, ptr %pm4_1, align 4
  %mr2 = load <4 x i32>, ptr %pm4_2, align 4
  %mr3 = load <4 x i32>, ptr %pm4_3, align 4
  %l2_4 = shl i64 %l64, 1
  %l3_4 = add i64 %l2_4, %l64
  br label %g4_l

g4_l:
  %j4 = phi i32 [ 0, %g4_init ], [ %j4_n, %g4_l ]
  %sr4 = phi ptr [ %src, %g4_init ], [ %sr4_n, %g4_l ]
  %j4_64 = sext i32 %j4 to i64
  %c0 = load i32, ptr %sr4, align 4
  %p1 = getelementptr inbounds i32, ptr %sr4, i64 1
  %c1 = load i32, ptr %p1, align 4
  %p2 = getelementptr inbounds i32, ptr %sr4, i64 2
  %c2 = load i32, ptr %p2, align 4
  %p3 = getelementptr inbounds i32, ptr %sr4, i64 3
  %c3 = load i32, ptr %p3, align 4
  %v0i = insertelement <4 x i32> poison, i32 %c0, i64 0
  %v0  = shufflevector <4 x i32> %v0i, <4 x i32> poison, <4 x i32> zeroinitializer
  %v1i = insertelement <4 x i32> poison, i32 %c1, i64 0
  %v1  = shufflevector <4 x i32> %v1i, <4 x i32> poison, <4 x i32> zeroinitializer
  %v2i = insertelement <4 x i32> poison, i32 %c2, i64 0
  %v2  = shufflevector <4 x i32> %v2i, <4 x i32> poison, <4 x i32> zeroinitializer
  %v3i = insertelement <4 x i32> poison, i32 %c3, i64 0
  %v3  = shufflevector <4 x i32> %v3i, <4 x i32> poison, <4 x i32> zeroinitializer
  %a0 = mul <4 x i32> %mr0, %v0
  %a1 = mul <4 x i32> %mr1, %v1
  %a2 = mul <4 x i32> %mr2, %v2
  %a3 = mul <4 x i32> %mr3, %v3
  %s01 = add <4 x i32> %a0, %a1
  %s23 = add <4 x i32> %a2, %a3
  %s4  = add <4 x i32> %s01, %s23
  %r4  = add <4 x i32> %s4, %va4
  %sh4 = ashr <4 x i32> %r4, %vs4
  %cl0 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %sh4, <4 x i32> %vlo4)
  %cl1 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %cl0, <4 x i32> %vhi4)
  %d0 = getelementptr inbounds i32, ptr %dst, i64 %j4_64
  %d1 = getelementptr inbounds i32, ptr %d0, i64 %l64
  %d2 = getelementptr inbounds i32, ptr %d0, i64 %l2_4
  %d3 = getelementptr inbounds i32, ptr %d0, i64 %l3_4
  %e0 = extractelement <4 x i32> %cl1, i64 0
  %e1 = extractelement <4 x i32> %cl1, i64 1
  %e2 = extractelement <4 x i32> %cl1, i64 2
  %e3 = extractelement <4 x i32> %cl1, i64 3
  store i32 %e0, ptr %d0, align 4
  store i32 %e1, ptr %d1, align 4
  store i32 %e2, ptr %d2, align 4
  store i32 %e3, ptr %d3, align 4
  %sr4_n = getelementptr inbounds i32, ptr %sr4, i64 %ss64
  %j4_n = add nuw nsw i32 %j4, 1
  %g4_c = icmp slt i32 %j4_n, %lines
  br i1 %g4_c, label %g4_l, label %done

g8_init:
  %va8_i = insertelement <8 x i32> poison, i32 %add, i64 0
  %va8   = shufflevector <8 x i32> %va8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vs8_i = insertelement <8 x i32> poison, i32 %shift, i64 0
  %vs8   = shufflevector <8 x i32> %vs8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vlo8_i = insertelement <8 x i32> poison, i32 %cmin, i64 0
  %vlo8   = shufflevector <8 x i32> %vlo8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vhi8_i = insertelement <8 x i32> poison, i32 %cmax, i64 0
  %vhi8   = shufflevector <8 x i32> %vhi8_i, <8 x i32> poison, <8 x i32> zeroinitializer
  %l2 = shl i64 %l64, 1
  %l3 = add i64 %l2, %l64
  %l4 = shl i64 %l64, 2
  %l5 = add i64 %l4, %l64
  %l6 = add i64 %l4, %l2
  %l7 = add i64 %l4, %l3
  br label %g8_j

g8_j:
  %j8 = phi i32 [ 0, %g8_init ], [ %j8_n, %g8_jn ]
  %sr8 = phi ptr [ %src, %g8_init ], [ %sr8_n, %g8_jn ]
  %j8_64 = sext i32 %j8 to i64
  br label %g8_k

g8_k:
  %k8 = phi i32 [ 0, %g8_j ], [ %k8_n, %g8_ks ]
  %k8_64 = sext i32 %k8 to i64
  %mk8 = getelementptr inbounds i32, ptr %mat, i64 %k8_64
  br label %g8_i

g8_i:
  %i8 = phi i32 [ 0, %g8_k ], [ %i8_n, %g8_i ]
  %acc8 = phi <8 x i32> [ zeroinitializer, %g8_k ], [ %acc8_n, %g8_i ]
  %mp8 = phi ptr [ %mk8, %g8_k ], [ %mp8_n, %g8_i ]
  %i8_64 = zext i32 %i8 to i64
  %ps8 = getelementptr inbounds i32, ptr %sr8, i64 %i8_64
  %cv8 = load i32, ptr %ps8, align 4
  %vc8i = insertelement <8 x i32> poison, i32 %cv8, i64 0
  %vc8  = shufflevector <8 x i32> %vc8i, <8 x i32> poison, <8 x i32> zeroinitializer
  %mv8  = load <8 x i32>, ptr %mp8, align 4
  %pv8  = mul <8 x i32> %mv8, %vc8
  %acc8_n = add <8 x i32> %acc8, %pv8
  %mp8_n  = getelementptr inbounds i32, ptr %mp8, i64 %n64
  %i8_n   = add nuw nsw i32 %i8, 1
  %i8_c   = icmp slt i32 %i8_n, %n
  br i1 %i8_c, label %g8_i, label %g8_ks

g8_ks:
  %r8  = add <8 x i32> %acc8_n, %va8
  %sh8 = ashr <8 x i32> %r8, %vs8
  %cl8_0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %sh8, <8 x i32> %vlo8)
  %cl8   = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %cl8_0, <8 x i32> %vhi8)
  %kb_off = mul i64 %k8_64, %l64
  %db_off = add i64 %kb_off, %j8_64
  %pd0 = getelementptr inbounds i32, ptr %dst, i64 %db_off
  %pd1 = getelementptr inbounds i32, ptr %pd0, i64 %l64
  %pd2 = getelementptr inbounds i32, ptr %pd0, i64 %l2
  %pd3 = getelementptr inbounds i32, ptr %pd0, i64 %l3
  %pd4 = getelementptr inbounds i32, ptr %pd0, i64 %l4
  %pd5 = getelementptr inbounds i32, ptr %pd0, i64 %l5
  %pd6 = getelementptr inbounds i32, ptr %pd0, i64 %l6
  %pd7 = getelementptr inbounds i32, ptr %pd0, i64 %l7
  %x0 = extractelement <8 x i32> %cl8, i64 0
  %x1 = extractelement <8 x i32> %cl8, i64 1
  %x2 = extractelement <8 x i32> %cl8, i64 2
  %x3 = extractelement <8 x i32> %cl8, i64 3
  %x4 = extractelement <8 x i32> %cl8, i64 4
  %x5 = extractelement <8 x i32> %cl8, i64 5
  %x6 = extractelement <8 x i32> %cl8, i64 6
  %x7 = extractelement <8 x i32> %cl8, i64 7
  store i32 %x0, ptr %pd0, align 4
  store i32 %x1, ptr %pd1, align 4
  store i32 %x2, ptr %pd2, align 4
  store i32 %x3, ptr %pd3, align 4
  store i32 %x4, ptr %pd4, align 4
  store i32 %x5, ptr %pd5, align 4
  store i32 %x6, ptr %pd6, align 4
  store i32 %x7, ptr %pd7, align 4
  %k8_n = add nuw nsw i32 %k8, 8
  %k8_c = icmp slt i32 %k8_n, %n
  br i1 %k8_c, label %g8_k, label %g8_jn

g8_jn:
  %sr8_n = getelementptr inbounds i32, ptr %sr8, i64 %ss64
  %j8_n  = add nuw nsw i32 %j8, 1
  %j8_c  = icmp slt i32 %j8_n, %lines
  br i1 %j8_c, label %g8_j, label %done

done:
  ret void
}

; Spec-exact 2D Inverse Transform + Add for 4x4, 8x8, 16x16 across all {DCT=0, ADST=1, FLIPADST=2} pairs
define void @avm_v15_itx2d_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %tx_idx, i32 %tx_hor, i32 %tx_ver) {
entry:
  %hv_or = or i32 %tx_hor, %tx_ver
  %is_dct = icmp eq i32 %hv_or, 0
  br i1 %is_dct, label %fast_dct, label %chk_id_1d
fast_dct:
  tail call void @avm_v15_idct2d_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %tx_idx)
  ret void

chk_id_1d:
  %h_id1 = icmp eq i32 %tx_hor, 3
  %v_id1 = icmp eq i32 %tx_ver, 3
  %has_id1 = or i1 %h_id1, %v_id1
  br i1 %has_id1, label %fast_wh, label %gen_tx

fast_wh:
  tail call void @avm_v15_itx2d_wh_add_8bit(ptr %dqcoeff, ptr %dst, i32 %stride, i32 %tx_idx, i32 %tx_idx, i32 %tx_hor, i32 %tx_ver)
  ret void

gen_tx:
  %block = alloca [256 x i32], align 16
  %tmp   = alloca [256 x i32], align 16
  %n     = shl i32 4, %tx_idx
  %n2    = mul i32 %n, %n
  %sh_i0 = shl i32 %tx_idx, 1
  %sh_i1 = add i32 %sh_i0, 1
  %sh0_p = getelementptr inbounds [10 x i32], ptr @avm_v15_idct_shifts, i64 0, i32 %sh_i0
  %sh1_p = getelementptr inbounds [10 x i32], ptr @avm_v15_idct_shifts, i64 0, i32 %sh_i1
  %shift1 = load i32, ptr %sh0_p, align 4
  %shift2 = load i32, ptr %sh1_p, align 4
  %mat_h = call ptr @avm_pick_tx_mat(i32 %tx_idx, i32 %tx_hor)
  %mat_v = call ptr @avm_pick_tx_mat(i32 %tx_idx, i32 %tx_ver)

  ; Clamp dqcoeff to [-32768, 32767]
  br label %cl_l
cl_l:
  %ci = phi i32 [ 0, %gen_tx ], [ %ci_n, %cl_l ]
  %ci64 = zext i32 %ci to i64
  %pq = getelementptr inbounds i32, ptr %dqcoeff, i64 %ci64
  %pb = getelementptr inbounds [256 x i32], ptr %block, i64 0, i64 %ci64
  %v4 = load <4 x i32>, ptr %pq, align 4
  %v4a = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %v4, <4 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %v4b = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %v4a, <4 x i32> <i32 32767, i32 32767, i32 32767, i32 32767>)
  store <4 x i32> %v4b, ptr %pb, align 16
  %ci_n = add nuw nsw i32 %ci, 4
  %ci_c = icmp slt i32 %ci_n, %n2
  br i1 %ci_c, label %cl_l, label %p1

p1:
  ; Pass 1: horizontal rows (tx_hor) -> transposed tmp
  call void @avm_v15_itx1d_gen(ptr %block, ptr %tmp, ptr %mat_h, i32 %n, i32 %n, i32 %n, i32 %shift1, i32 -32768, i32 32767)
  ; Pass 2: vertical cols (tx_ver) -> row-major block
  call void @avm_v15_itx1d_gen(ptr %tmp, ptr %block, ptr %mat_v, i32 %n, i32 %n, i32 %n, i32 %shift2, i32 -256, i32 255)

  ; Add block to 8-bit dst (4-pixel SIMD chunks)
  %st64 = sext i32 %stride to i64
  br label %ay_l
ay_l:
  %ay = phi i32 [ 0, %p1 ], [ %ay_n, %ay_e ]
  %ay64 = zext i32 %ay to i64
  %doff = mul i64 %ay64, %st64
  %boff = mul i32 %ay, %n
  %boff64 = zext i32 %boff to i64
  %dp = getelementptr inbounds i8, ptr %dst, i64 %doff
  %bp = getelementptr inbounds [256 x i32], ptr %block, i64 0, i64 %boff64
  br label %ax_l
ax_l:
  %ax = phi i32 [ 0, %ay_l ], [ %ax_n, %ax_l ]
  %ax64 = zext i32 %ax to i64
  %pdp = getelementptr inbounds i8, ptr %dp, i64 %ax64
  %pbp = getelementptr inbounds i32, ptr %bp, i64 %ax64
  %rv4 = load <4 x i32>, ptr %pbp, align 16
  %dv8 = load <4 x i8>, ptr %pdp, align 1
  %dv4 = zext <4 x i8> %dv8 to <4 x i32>
  %sm4 = add nsw <4 x i32> %dv4, %rv4
  %c0  = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %sm4, <4 x i32> zeroinitializer)
  %c1  = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %c0, <4 x i32> <i32 255, i32 255, i32 255, i32 255>)
  %ob4 = trunc <4 x i32> %c1 to <4 x i8>
  store <4 x i8> %ob4, ptr %pdp, align 1
  %ax_n = add nuw nsw i32 %ax, 4
  %ax_c = icmp slt i32 %ax_n, %n
  br i1 %ax_c, label %ax_l, label %ay_e
ay_e:
  %ay_n = add nuw nsw i32 %ay, 1
  %ay_c = icmp slt i32 %ay_n, %n
  br i1 %ay_c, label %ay_l, label %ret_tx
ret_tx:
  ret void
}

; Exact Forward 2D Separable Transform for Encoder outputting c64-scaled coefficients
; (directly ready for division by qstep! 4x4: sh1=4,sh2=4; 8x8: sh1=4,sh2=5; 16x16: sh1=5,sh2=5)
define void @avm_v15_ftx2d_c64(ptr %res, ptr %c64_out, i32 %tx_idx, i32 %tx_hor, i32 %tx_ver) {
entry:
  %tmp = alloca [256 x i32], align 16
  %n   = shl i32 4, %tx_idx
  %n64 = zext i32 %n to i64
  %is4  = icmp eq i32 %tx_idx, 0
  %is16 = icmp eq i32 %tx_idx, 2
  %sh1  = select i1 %is16, i32 5, i32 4
  %sh2  = select i1 %is4,  i32 4, i32 5
  %r1_0 = shl i32 1, %sh1
  %rnd1 = lshr i32 %r1_0, 1
  %r2_0 = shl i32 1, %sh2
  %rnd2 = lshr i32 %r2_0, 1
  %mat_h = call ptr @avm_pick_tx_mat(i32 %tx_idx, i32 %tx_hor)
  %mat_v = call ptr @avm_pick_tx_mat(i32 %tx_idx, i32 %tx_ver)

  ; Pass 1: horizontal rows: tmp[y*n + fx] = (sum_x res[y*n + x] * mat_h[fx*n + x] + rnd1) >> sh1
  br label %p1_y
p1_y:
  %y1 = phi i32 [ 0, %entry ], [ %y1_n, %p1_ye ]
  %y1_o = mul i32 %y1, %n
  %y1_o64 = zext i32 %y1_o to i64
  %r_row = getelementptr inbounds i32, ptr %res, i64 %y1_o64
  %t_row = getelementptr inbounds [256 x i32], ptr %tmp, i64 0, i64 %y1_o64
  br label %p1_f
p1_f:
  %fx = phi i32 [ 0, %p1_y ], [ %fx_n, %p1_fe ]
  %fx_o = mul i32 %fx, %n
  %fx_o64 = zext i32 %fx_o to i64
  %mh_r = getelementptr inbounds i32, ptr %mat_h, i64 %fx_o64
  br label %p1_x
p1_x:
  %x1 = phi i32 [ 0, %p1_f ], [ %x1_n, %p1_x ]
  %ac1 = phi <4 x i32> [ zeroinitializer, %p1_f ], [ %ac1_n, %p1_x ]
  %x1_64 = zext i32 %x1 to i64
  %pr1 = getelementptr inbounds i32, ptr %r_row, i64 %x1_64
  %pm1 = getelementptr inbounds i32, ptr %mh_r, i64 %x1_64
  %vr1 = load <4 x i32>, ptr %pr1, align 4
  %vm1 = load <4 x i32>, ptr %pm1, align 4
  %vp1 = mul <4 x i32> %vr1, %vm1
  %ac1_n = add <4 x i32> %ac1, %vp1
  %x1_n = add nuw nsw i32 %x1, 4
  %x1_c = icmp slt i32 %x1_n, %n
  br i1 %x1_c, label %p1_x, label %p1_fe
p1_fe:
  %e1_0 = extractelement <4 x i32> %ac1_n, i64 0
  %e1_1 = extractelement <4 x i32> %ac1_n, i64 1
  %e1_2 = extractelement <4 x i32> %ac1_n, i64 2
  %e1_3 = extractelement <4 x i32> %ac1_n, i64 3
  %s1_01 = add i32 %e1_0, %e1_1
  %s1_23 = add i32 %e1_2, %e1_3
  %s1_4  = add i32 %s1_01, %s1_23
  %s1_r  = add i32 %s1_4, %rnd1
  %s1_q  = ashr i32 %s1_r, %sh1
  %fx64 = zext i32 %fx to i64
  %pt1 = getelementptr inbounds i32, ptr %t_row, i64 %fx64
  store i32 %s1_q, ptr %pt1, align 4
  %fx_n = add nuw nsw i32 %fx, 1
  %fx_c = icmp slt i32 %fx_n, %n
  br i1 %fx_c, label %p1_f, label %p1_ye
p1_ye:
  %y1_n = add nuw nsw i32 %y1, 1
  %y1_c = icmp slt i32 %y1_n, %n
  br i1 %y1_c, label %p1_y, label %p2_init

  ; Pass 2: vertical cols (4 columns in parallel via <4 x i32>!)
p2_init:
  %vr2_i = insertelement <4 x i32> poison, i32 %rnd2, i64 0
  %vr2   = shufflevector <4 x i32> %vr2_i, <4 x i32> poison, <4 x i32> zeroinitializer
  %vs2_i = insertelement <4 x i32> poison, i32 %sh2, i64 0
  %vs2   = shufflevector <4 x i32> %vs2_i, <4 x i32> poison, <4 x i32> zeroinitializer
  br label %p2_f
p2_f:
  %fy = phi i32 [ 0, %p2_init ], [ %fy_n, %p2_fe ]
  %fy_o = mul i32 %fy, %n
  %fy_o64 = zext i32 %fy_o to i64
  %mv_r = getelementptr inbounds i32, ptr %mat_v, i64 %fy_o64
  %co_r = getelementptr inbounds i32, ptr %c64_out, i64 %fy_o64
  br label %p2_x
p2_x:
  %x2 = phi i32 [ 0, %p2_f ], [ %x2_n, %p2_xe ]
  %x2_64 = zext i32 %x2 to i64
  br label %p2_y
p2_y:
  %y2 = phi i32 [ 0, %p2_x ], [ %y2_n, %p2_y ]
  %ac2 = phi <4 x i32> [ zeroinitializer, %p2_x ], [ %ac2_n, %p2_y ]
  %y2_64 = zext i32 %y2 to i64
  %pm2 = getelementptr inbounds i32, ptr %mv_r, i64 %y2_64
  %mv_s = load i32, ptr %pm2, align 4
  %vm2i = insertelement <4 x i32> poison, i32 %mv_s, i64 0
  %vm2  = shufflevector <4 x i32> %vm2i, <4 x i32> poison, <4 x i32> zeroinitializer
  %ty_o0 = mul i64 %y2_64, %n64
  %ty_o  = add i64 %ty_o0, %x2_64
  %pt2   = getelementptr inbounds [256 x i32], ptr %tmp, i64 0, i64 %ty_o
  %vt2   = load <4 x i32>, ptr %pt2, align 16
  %vp2   = mul <4 x i32> %vt2, %vm2
  %ac2_n = add <4 x i32> %ac2, %vp2
  %y2_n  = add nuw nsw i32 %y2, 1
  %y2_c  = icmp slt i32 %y2_n, %n
  br i1 %y2_c, label %p2_y, label %p2_xe
p2_xe:
  %s2_r = add <4 x i32> %ac2_n, %vr2
  %s2_q = ashr <4 x i32> %s2_r, %vs2
  %pco = getelementptr inbounds i32, ptr %co_r, i64 %x2_64
  store <4 x i32> %s2_q, ptr %pco, align 16
  %x2_n = add nuw nsw i32 %x2, 4
  %x2_c = icmp slt i32 %x2_n, %n
  br i1 %x2_c, label %p2_x, label %p2_fe
p2_fe:
  %fy_n = add nuw nsw i32 %fy, 1
  %fy_c = icmp slt i32 %fy_n, %n
  br i1 %fy_c, label %p2_f, label %ret_ftx
ret_ftx:
  ret void
}

; ============================================================================
; Spec-Exact AV2 Non-Separable Wiener Loop Restoration (NS_WIENER, 8-bit Y)
; Matches dav2d/src/looprestoration_tmpl.c:ns_wiener_single_y_c & lr_apply_tmpl.c
; Zero-libc / WASM-safe pure LLVM 23 IR with <8 x i32> portable SIMD fast-path!
; ============================================================================

; Pick exact row pointer for neighbor row ny = y + dy given stripe [y_start, y_end)
; top_mode: 0=frame top (cdef[y_start]), 1=LR_HAVE_TOP (lpf[max(ny, y_start-2)]), 2=LR_HAVE_TOP_INTEGRATED (cdef[ny])
; bot_mode: 0=frame bot (cdef[y_end-1]), 1=LR_HAVE_BOTTOM (lpf[min(ny, y_end+1)]), 2=LR_HAVE_BOTTOM_INTEGRATED (cdef[ny])
define internal ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h,
                                       i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode,
                                       i32 %ny) alwaysinline {
entry:
  %lt_s = icmp slt i32 %ny, %y_start
  br i1 %lt_s, label %above_s, label %chk_bot

above_s:
  %tm_0 = icmp eq i32 %top_mode, 0
  br i1 %tm_0, label %top_clamp0, label %chk_tm2
top_clamp0:
  %ys64 = zext i32 %y_start to i64
  %o0 = mul i64 %ys64, %st64
  %p0 = getelementptr inbounds i8, ptr %cdef_y, i64 %o0
  ret ptr %p0
chk_tm2:
  %tm_2 = icmp eq i32 %top_mode, 2
  br i1 %tm_2, label %top_int, label %top_lpf
top_int:
  %ni_0 = call i32 @llvm.smax.i32(i32 %ny, i32 0)
  %ni64 = zext i32 %ni_0 to i64
  %oi = mul i64 %ni64, %st64
  %pi = getelementptr inbounds i8, ptr %cdef_y, i64 %oi
  ret ptr %pi
top_lpf:
  %tl_min = sub i32 %y_start, 2
  %nl_0 = call i32 @llvm.smax.i32(i32 %ny, i32 %tl_min)
  %nl_1 = call i32 @llvm.smax.i32(i32 %nl_0, i32 0)
  %nl64 = zext i32 %nl_1 to i64
  %ol = mul i64 %nl64, %st64
  %pl = getelementptr inbounds i8, ptr %lpf_y, i64 %ol
  ret ptr %pl

chk_bot:
  %ge_e = icmp sge i32 %ny, %y_end
  br i1 %ge_e, label %below_e, label %in_stripe

below_e:
  %bm_0 = icmp eq i32 %bot_mode, 0
  br i1 %bm_0, label %bot_clamp0, label %chk_bm2
bot_clamp0:
  %ye_m1 = sub i32 %y_end, 1
  %ye64 = zext i32 %ye_m1 to i64
  %ob0 = mul i64 %ye64, %st64
  %pb0 = getelementptr inbounds i8, ptr %cdef_y, i64 %ob0
  ret ptr %pb0
chk_bm2:
  %bm_2 = icmp eq i32 %bot_mode, 2
  br i1 %bm_2, label %bot_int, label %bot_lpf
bot_int:
  %hm1 = sub i32 %h, 1
  %bi_0 = call i32 @llvm.smin.i32(i32 %ny, i32 %hm1)
  %bi64 = zext i32 %bi_0 to i64
  %obi = mul i64 %bi64, %st64
  %pbi = getelementptr inbounds i8, ptr %cdef_y, i64 %obi
  ret ptr %pbi
bot_lpf:
  %bl_max = add i32 %y_end, 1
  %hm1_b = sub i32 %h, 1
  %bl_c0 = call i32 @llvm.smin.i32(i32 %ny, i32 %bl_max)
  %bl_c1 = call i32 @llvm.smin.i32(i32 %bl_c0, i32 %hm1_b)
  %bl64 = zext i32 %bl_c1 to i64
  %obl = mul i64 %bl64, %st64
  %pbl = getelementptr inbounds i8, ptr %lpf_y, i64 %obl
  ret ptr %pbl

in_stripe:
  %ny64 = zext i32 %ny to i64
  %os = mul i64 %ny64, %st64
  %ps = getelementptr inbounds i8, ptr %cdef_y, i64 %os
  ret ptr %ps
}

; Scalar 6-tap NS_WIENER pixel helper (for left/right border pixels)
define internal i8 @ns_wiener_6tap_px(ptr %r2, ptr %r3, ptr %r4, ptr %r5, ptr %r6,
                                      i32 %x, i32 %wm1,
                                      i32 %f0, i32 %f1, i32 %f2, i32 %f3, i32 %f4, i32 %f5) alwaysinline {
entry:
  %x64  = zext i32 %x to i64
  %xm2  = call i32 @clamp_i32(i32 %x, i32 0, i32 %wm1)
  %x_m2 = sub i32 %x, 2
  %x_m1 = sub i32 %x, 1
  %x_p1 = add i32 %x, 1
  %x_p2 = add i32 %x, 2
  %cm2  = call i32 @clamp_i32(i32 %x_m2, i32 0, i32 %wm1)
  %cm1  = call i32 @clamp_i32(i32 %x_m1, i32 0, i32 %wm1)
  %cp1  = call i32 @clamp_i32(i32 %x_p1, i32 0, i32 %wm1)
  %cp2  = call i32 @clamp_i32(i32 %x_p2, i32 0, i32 %wm1)
  %cm2_64 = zext i32 %cm2 to i64
  %cm1_64 = zext i32 %cm1 to i64
  %cp1_64 = zext i32 %cp1 to i64
  %cp2_64 = zext i32 %cp2 to i64
  %pm   = getelementptr inbounds i8, ptr %r4, i64 %x64
  %m8   = load i8, ptr %pm, align 1
  %m    = zext i8 %m8 to i32
  %m2   = shl i32 %m, 1
  %s0   = shl i32 %m, 7
  ; 0: {1,0} r5[x]+r3[x]-2m
  %p0a = getelementptr inbounds i8, ptr %r5, i64 %x64
  %p0b = getelementptr inbounds i8, ptr %r3, i64 %x64
  %v0a = load i8, ptr %p0a, align 1
  %v0b = load i8, ptr %p0b, align 1
  %i0a = zext i8 %v0a to i32
  %i0b = zext i8 %v0b to i32
  %d0a = add i32 %i0a, %i0b
  %d0  = sub i32 %d0a, %m2
  %t0  = mul i32 %d0, %f0
  %s1  = add i32 %s0, %t0
  ; 1: {0,1} r4[x+1]+r4[x-1]-2m
  %p1a = getelementptr inbounds i8, ptr %r4, i64 %cp1_64
  %p1b = getelementptr inbounds i8, ptr %r4, i64 %cm1_64
  %v1a = load i8, ptr %p1a, align 1
  %v1b = load i8, ptr %p1b, align 1
  %i1a = zext i8 %v1a to i32
  %i1b = zext i8 %v1b to i32
  %d1a = add i32 %i1a, %i1b
  %d1  = sub i32 %d1a, %m2
  %t1  = mul i32 %d1, %f1
  %s2  = add i32 %s1, %t1
  ; 2: {2,0} r6[x]+r2[x]-2m
  %p2a = getelementptr inbounds i8, ptr %r6, i64 %x64
  %p2b = getelementptr inbounds i8, ptr %r2, i64 %x64
  %v2a = load i8, ptr %p2a, align 1
  %v2b = load i8, ptr %p2b, align 1
  %i2a = zext i8 %v2a to i32
  %i2b = zext i8 %v2b to i32
  %d2a = add i32 %i2a, %i2b
  %d2  = sub i32 %d2a, %m2
  %t2  = mul i32 %d2, %f2
  %s3  = add i32 %s2, %t2
  ; 3: {0,2} r4[x+2]+r4[x-2]-2m
  %p3a = getelementptr inbounds i8, ptr %r4, i64 %cp2_64
  %p3b = getelementptr inbounds i8, ptr %r4, i64 %cm2_64
  %v3a = load i8, ptr %p3a, align 1
  %v3b = load i8, ptr %p3b, align 1
  %i3a = zext i8 %v3a to i32
  %i3b = zext i8 %v3b to i32
  %d3a = add i32 %i3a, %i3b
  %d3  = sub i32 %d3a, %m2
  %t3  = mul i32 %d3, %f3
  %s4  = add i32 %s3, %t3
  ; 4: {1,1} r5[x+1]+r3[x-1]-2m
  %p4a = getelementptr inbounds i8, ptr %r5, i64 %cp1_64
  %p4b = getelementptr inbounds i8, ptr %r3, i64 %cm1_64
  %v4a = load i8, ptr %p4a, align 1
  %v4b = load i8, ptr %p4b, align 1
  %i4a = zext i8 %v4a to i32
  %i4b = zext i8 %v4b to i32
  %d4a = add i32 %i4a, %i4b
  %d4  = sub i32 %d4a, %m2
  %t4  = mul i32 %d4, %f4
  %s5  = add i32 %s4, %t4
  ; 5: {-1,1} r3[x+1]+r5[x-1]-2m
  %p5a = getelementptr inbounds i8, ptr %r3, i64 %cp1_64
  %p5b = getelementptr inbounds i8, ptr %r5, i64 %cm1_64
  %v5a = load i8, ptr %p5a, align 1
  %v5b = load i8, ptr %p5b, align 1
  %i5a = zext i8 %v5a to i32
  %i5b = zext i8 %v5b to i32
  %d5a = add i32 %i5a, %i5b
  %d5  = sub i32 %d5a, %m2
  %t5  = mul i32 %d5, %f5
  %s6  = add i32 %s5, %t5
  %sr  = add i32 %s6, 64
  %sq  = ashr i32 %sr, 7
  %sc  = call i32 @clamp_i32(i32 %sq, i32 0, i32 255)
  %o8  = trunc i32 %sc to i8
  ret i8 %o8
}

; Apply NS_WIENER Y to stripe [y_start, y_end) x [x0, x1) into dst_y
define void @avm_v15_ns_wiener_stripe_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y,
                                             i32 %stride, i32 %w, i32 %h,
                                             i32 %y_start, i32 %y_end,
                                             i32 %top_mode, i32 %bot_mode,
                                             ptr %filter16, i32 %n_taps,
                                             i32 %x0, i32 %x1) {
entry:
  %st64 = sext i32 %stride to i64
  %wm1  = sub i32 %w, 1
  %is6  = icmp sle i32 %n_taps, 6
  %rptr = alloca [9 x ptr], align 8
  %pf0 = getelementptr inbounds i8, ptr %filter16, i64 0
  %pf1 = getelementptr inbounds i8, ptr %filter16, i64 1
  %pf2 = getelementptr inbounds i8, ptr %filter16, i64 2
  %pf3 = getelementptr inbounds i8, ptr %filter16, i64 3
  %pf4 = getelementptr inbounds i8, ptr %filter16, i64 4
  %pf5 = getelementptr inbounds i8, ptr %filter16, i64 5
  %f0_8 = load i8, ptr %pf0, align 1
  %f1_8 = load i8, ptr %pf1, align 1
  %f2_8 = load i8, ptr %pf2, align 1
  %f3_8 = load i8, ptr %pf3, align 1
  %f4_8 = load i8, ptr %pf4, align 1
  %f5_8 = load i8, ptr %pf5, align 1
  %f0 = sext i8 %f0_8 to i32
  %f1 = sext i8 %f1_8 to i32
  %f2 = sext i8 %f2_8 to i32
  %f3 = sext i8 %f3_8 to i32
  %f4 = sext i8 %f4_8 to i32
  %f5 = sext i8 %f5_8 to i32
  %vf0i = insertelement <8 x i32> poison, i32 %f0, i64 0
  %vf0  = shufflevector <8 x i32> %vf0i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vf1i = insertelement <8 x i32> poison, i32 %f1, i64 0
  %vf1  = shufflevector <8 x i32> %vf1i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vf2i = insertelement <8 x i32> poison, i32 %f2, i64 0
  %vf2  = shufflevector <8 x i32> %vf2i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vf3i = insertelement <8 x i32> poison, i32 %f3, i64 0
  %vf3  = shufflevector <8 x i32> %vf3i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vf4i = insertelement <8 x i32> poison, i32 %f4, i64 0
  %vf4  = shufflevector <8 x i32> %vf4i, <8 x i32> poison, <8 x i32> zeroinitializer
  %vf5i = insertelement <8 x i32> poison, i32 %f5, i64 0
  %vf5  = shufflevector <8 x i32> %vf5i, <8 x i32> poison, <8 x i32> zeroinitializer
  %wm2 = sub i32 %w, 2
  %sx0_0 = call i32 @llvm.smax.i32(i32 %x0, i32 2)
  %sx1_0 = call i32 @llvm.smin.i32(i32 %x1, i32 %wm2)
  %sx_ok = icmp sgt i32 %sx1_0, %sx0_0
  %sx_len0 = sub i32 %sx1_0, %sx0_0
  %sx_len  = select i1 %sx_ok, i32 %sx_len0, i32 0
  %sx_n8   = and i32 %sx_len, -8
  %sx_end  = add i32 %sx0_0, %sx_n8
  %fl_end  = call i32 @llvm.smin.i32(i32 %sx0_0, i32 %x1)
  %fr_beg  = call i32 @llvm.smax.i32(i32 %sx_end, i32 %fl_end)
  br label %row_l

row_l:
  %y = phi i32 [ %y_start, %entry ], [ %yn, %row_e ]
  %yd = icmp sge i32 %y, %y_end
  br i1 %yd, label %done, label %row_prep

row_prep:
  %y64 = zext i32 %y to i64
  %doff = mul i64 %y64, %st64
  %drow = getelementptr inbounds i8, ptr %dst_y, i64 %doff
  %ym2 = sub i32 %y, 2
  %ym1 = sub i32 %y, 1
  %yp1 = add i32 %y, 1
  %yp2 = add i32 %y, 2
  %r2 = call ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h, i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode, i32 %ym2)
  %r3 = call ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h, i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode, i32 %ym1)
  %r4 = getelementptr inbounds i8, ptr %cdef_y, i64 %doff
  %r5 = call ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h, i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode, i32 %yp1)
  %r6 = call ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h, i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode, i32 %yp2)
  br i1 %is6, label %f6_l_loop, label %gen_rows

; --- 6-tap <8 x i32> SIMD fast path ---
f6_l_loop:
  %xl = phi i32 [ %x0, %row_prep ], [ %xln, %f6_l_b ]
  %xld = icmp sge i32 %xl, %fl_end
  br i1 %xld, label %f6_m_loop, label %f6_l_b
f6_l_b:
  %vl8 = call i8 @ns_wiener_6tap_px(ptr %r2, ptr %r3, ptr %r4, ptr %r5, ptr %r6, i32 %xl, i32 %wm1, i32 %f0, i32 %f1, i32 %f2, i32 %f3, i32 %f4, i32 %f5)
  %xl64 = zext i32 %xl to i64
  %pdl = getelementptr inbounds i8, ptr %drow, i64 %xl64
  store i8 %vl8, ptr %pdl, align 1
  %xln = add nuw nsw i32 %xl, 1
  br label %f6_l_loop

f6_m_loop:
  %xm = phi i32 [ %sx0_0, %f6_l_loop ], [ %xmn, %f6_m_b ]
  %xmd = icmp sge i32 %xm, %sx_end
  br i1 %xmd, label %f6_r_loop, label %f6_m_b
f6_m_b:
  %xm64 = zext i32 %xm to i64
  %xm_m2 = sub i64 %xm64, 2
  %xm_m1 = sub i64 %xm64, 1
  %xm_p1 = add i64 %xm64, 1
  %xm_p2 = add i64 %xm64, 2
  %pm4  = getelementptr inbounds i8, ptr %r4, i64 %xm64
  %vm8  = load <8 x i8>, ptr %pm4, align 1
  %vm   = zext <8 x i8> %vm8 to <8 x i32>
  %vm2  = shl <8 x i32> %vm, <i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1>
  %vs0  = shl <8 x i32> %vm, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  ; 0: r5[x] + r3[x] - 2m
  %q0a = getelementptr inbounds i8, ptr %r5, i64 %xm64
  %q0b = getelementptr inbounds i8, ptr %r3, i64 %xm64
  %u0a = load <8 x i8>, ptr %q0a, align 1
  %u0b = load <8 x i8>, ptr %q0b, align 1
  %w0a = zext <8 x i8> %u0a to <8 x i32>
  %w0b = zext <8 x i8> %u0b to <8 x i32>
  %vd0 = sub <8 x i32> %w0a, %vm2
  %vd0b = add <8 x i32> %vd0, %w0b
  %vt0 = mul <8 x i32> %vd0b, %vf0
  %vs1 = add <8 x i32> %vs0, %vt0
  ; 1: r4[x+1] + r4[x-1] - 2m
  %q1a = getelementptr inbounds i8, ptr %r4, i64 %xm_p1
  %q1b = getelementptr inbounds i8, ptr %r4, i64 %xm_m1
  %u1a = load <8 x i8>, ptr %q1a, align 1
  %u1b = load <8 x i8>, ptr %q1b, align 1
  %w1a = zext <8 x i8> %u1a to <8 x i32>
  %w1b = zext <8 x i8> %u1b to <8 x i32>
  %vd1 = sub <8 x i32> %w1a, %vm2
  %vd1b = add <8 x i32> %vd1, %w1b
  %vt1 = mul <8 x i32> %vd1b, %vf1
  %vs2 = add <8 x i32> %vs1, %vt1
  ; 2: r6[x] + r2[x] - 2m
  %q2a = getelementptr inbounds i8, ptr %r6, i64 %xm64
  %q2b = getelementptr inbounds i8, ptr %r2, i64 %xm64
  %u2a = load <8 x i8>, ptr %q2a, align 1
  %u2b = load <8 x i8>, ptr %q2b, align 1
  %w2a = zext <8 x i8> %u2a to <8 x i32>
  %w2b = zext <8 x i8> %u2b to <8 x i32>
  %vd2 = sub <8 x i32> %w2a, %vm2
  %vd2b = add <8 x i32> %vd2, %w2b
  %vt2 = mul <8 x i32> %vd2b, %vf2
  %vs3 = add <8 x i32> %vs2, %vt2
  ; 3: r4[x+2] + r4[x-2] - 2m
  %q3a = getelementptr inbounds i8, ptr %r4, i64 %xm_p2
  %q3b = getelementptr inbounds i8, ptr %r4, i64 %xm_m2
  %u3a = load <8 x i8>, ptr %q3a, align 1
  %u3b = load <8 x i8>, ptr %q3b, align 1
  %w3a = zext <8 x i8> %u3a to <8 x i32>
  %w3b = zext <8 x i8> %u3b to <8 x i32>
  %vd3 = sub <8 x i32> %w3a, %vm2
  %vd3b = add <8 x i32> %vd3, %w3b
  %vt3 = mul <8 x i32> %vd3b, %vf3
  %vs4 = add <8 x i32> %vs3, %vt3
  ; 4: r5[x+1] + r3[x-1] - 2m
  %q4a = getelementptr inbounds i8, ptr %r5, i64 %xm_p1
  %q4b = getelementptr inbounds i8, ptr %r3, i64 %xm_m1
  %u4a = load <8 x i8>, ptr %q4a, align 1
  %u4b = load <8 x i8>, ptr %q4b, align 1
  %w4a = zext <8 x i8> %u4a to <8 x i32>
  %w4b = zext <8 x i8> %u4b to <8 x i32>
  %vd4 = sub <8 x i32> %w4a, %vm2
  %vd4b = add <8 x i32> %vd4, %w4b
  %vt4 = mul <8 x i32> %vd4b, %vf4
  %vs5 = add <8 x i32> %vs4, %vt4
  ; 5: r3[x+1] + r5[x-1] - 2m
  %q5a = getelementptr inbounds i8, ptr %r3, i64 %xm_p1
  %q5b = getelementptr inbounds i8, ptr %r5, i64 %xm_m1
  %u5a = load <8 x i8>, ptr %q5a, align 1
  %u5b = load <8 x i8>, ptr %q5b, align 1
  %w5a = zext <8 x i8> %u5a to <8 x i32>
  %w5b = zext <8 x i8> %u5b to <8 x i32>
  %vd5 = sub <8 x i32> %w5a, %vm2
  %vd5b = add <8 x i32> %vd5, %w5b
  %vt5 = mul <8 x i32> %vd5b, %vf5
  %vs6 = add <8 x i32> %vs5, %vt5
  %vsr = add <8 x i32> %vs6, <i32 64, i32 64, i32 64, i32 64, i32 64, i32 64, i32 64, i32 64>
  %vsq = ashr <8 x i32> %vsr, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %vc0 = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %vsq, <8 x i32> zeroinitializer)
  %vc1 = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %vc0, <8 x i32> <i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255, i32 255>)
  %vo8 = trunc <8 x i32> %vc1 to <8 x i8>
  %pdm = getelementptr inbounds i8, ptr %drow, i64 %xm64
  store <8 x i8> %vo8, ptr %pdm, align 1
  %xmn = add nuw nsw i32 %xm, 8
  br label %f6_m_loop

f6_r_loop:
  %xr = phi i32 [ %fr_beg, %f6_m_loop ], [ %xrn, %f6_r_b ]
  %xrd = icmp sge i32 %xr, %x1
  br i1 %xrd, label %row_e, label %f6_r_b
f6_r_b:
  %vr8 = call i8 @ns_wiener_6tap_px(ptr %r2, ptr %r3, ptr %r4, ptr %r5, ptr %r6, i32 %xr, i32 %wm1, i32 %f0, i32 %f1, i32 %f2, i32 %f3, i32 %f4, i32 %f5)
  %xr64 = zext i32 %xr to i64
  %pdr = getelementptr inbounds i8, ptr %drow, i64 %xr64
  store i8 %vr8, ptr %pdr, align 1
  %xrn = add nuw nsw i32 %xr, 1
  br label %f6_r_loop

; --- General up-to-16-tap path ---
gen_rows:
  %ym4 = sub i32 %y, 4
  %ym3 = sub i32 %y, 3
  %yp3 = add i32 %y, 3
  %yp4 = add i32 %y, 4
  %r0 = call ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h, i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode, i32 %ym4)
  %r1 = call ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h, i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode, i32 %ym3)
  %r7 = call ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h, i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode, i32 %yp3)
  %r8 = call ptr @ns_wiener_row_ptr(ptr %cdef_y, ptr %lpf_y, i64 %st64, i32 %h, i32 %y_start, i32 %y_end, i32 %top_mode, i32 %bot_mode, i32 %yp4)
  %pr0 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 0
  %pr1 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 1
  %pr2 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 2
  %pr3 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 3
  %pr4 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 4
  %pr5 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 5
  %pr6 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 6
  %pr7 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 7
  %pr8 = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 8
  store ptr %r0, ptr %pr0, align 8
  store ptr %r1, ptr %pr1, align 8
  store ptr %r2, ptr %pr2, align 8
  store ptr %r3, ptr %pr3, align 8
  store ptr %r4, ptr %pr4, align 8
  store ptr %r5, ptr %pr5, align 8
  store ptr %r6, ptr %pr6, align 8
  store ptr %r7, ptr %pr7, align 8
  store ptr %r8, ptr %pr8, align 8
  br label %gx_l

gx_l:
  %gx = phi i32 [ %x0, %gen_rows ], [ %gxn, %gx_e ]
  %gxd = icmp sge i32 %gx, %x1
  br i1 %gxd, label %row_e, label %gx_b
gx_b:
  %gx64 = zext i32 %gx to i64
  %pgm  = getelementptr inbounds i8, ptr %r4, i64 %gx64
  %gm8  = load i8, ptr %pgm, align 1
  %gm   = zext i8 %gm8 to i32
  %gm2  = shl i32 %gm, 1
  %gs0  = shl i32 %gm, 7
  br label %gt_l
gt_l:
  %ti = phi i32 [ 0, %gx_b ], [ %tin, %gt_l ]
  %gs = phi i32 [ %gs0, %gx_b ], [ %gsn, %gt_l ]
  %ti64 = zext i32 %ti to i64
  %ptf = getelementptr inbounds i8, ptr %filter16, i64 %ti64
  %tf8 = load i8, ptr %ptf, align 1
  %tf  = sext i8 %tf8 to i32
  %co0 = shl i64 %ti64, 1
  %co1 = add nuw nsw i64 %co0, 1
  %pdy = getelementptr inbounds [32 x i8], ptr @avm_ns_wiener_cfg_y, i64 0, i64 %co0
  %pdx = getelementptr inbounds [32 x i8], ptr @avm_ns_wiener_cfg_y, i64 0, i64 %co1
  %dy8 = load i8, ptr %pdy, align 1
  %dx8 = load i8, ptr %pdx, align 1
  %dy  = sext i8 %dy8 to i32
  %dx  = sext i8 %dx8 to i32
  %ryp = add i32 4, %dy
  %ryn = sub i32 4, %dy
  %ryp64 = zext i32 %ryp to i64
  %ryn64 = zext i32 %ryn to i64
  %prp = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 %ryp64
  %prn = getelementptr inbounds [9 x ptr], ptr %rptr, i64 0, i64 %ryn64
  %rp_v = load ptr, ptr %prp, align 8
  %rn_v = load ptr, ptr %prn, align 8
  %xp0 = add i32 %gx, %dx
  %xn0 = sub i32 %gx, %dx
  %xpc = call i32 @clamp_i32(i32 %xp0, i32 0, i32 %wm1)
  %xnc = call i32 @clamp_i32(i32 %xn0, i32 0, i32 %wm1)
  %xpc64 = zext i32 %xpc to i64
  %xnc64 = zext i32 %xnc to i64
  %pp_v = getelementptr inbounds i8, ptr %rp_v, i64 %xpc64
  %pn_v = getelementptr inbounds i8, ptr %rn_v, i64 %xnc64
  %vp8  = load i8, ptr %pp_v, align 1
  %vn8  = load i8, ptr %pn_v, align 1
  %vp   = zext i8 %vp8 to i32
  %vn   = zext i8 %vn8 to i32
  %vsm  = add i32 %vp, %vn
  %vdf  = sub i32 %vsm, %gm2
  %vpr  = mul i32 %vdf, %tf
  %gsn  = add i32 %gs, %vpr
  %tin  = add nuw nsw i32 %ti, 1
  %tc   = icmp slt i32 %tin, %n_taps
  br i1 %tc, label %gt_l, label %gx_e
gx_e:
  %gsr = add i32 %gsn, 64
  %gsq = ashr i32 %gsr, 7
  %gsc = call i32 @clamp_i32(i32 %gsq, i32 0, i32 255)
  %go8 = trunc i32 %gsc to i8
  %pdg = getelementptr inbounds i8, ptr %drow, i64 %gx64
  store i8 %go8, ptr %pdg, align 1
  %gxn = add nuw nsw i32 %gx, 1
  br label %gx_l

row_e:
  %yn = add nuw nsw i32 %y, 1
  br label %row_l

done:
  ret void
}

; Helper: apply one stripe [ys, ye) honoring per-unit unit_on[64x64] map (or null = all ON)
define internal void @ns_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y,
                                                   i32 %stride, i32 %w, i32 %h,
                                                   i32 %ys, i32 %ye, i32 %row_y,
                                                   i32 %top_mode, i32 %bot_mode,
                                                   ptr %filter16, i32 %n_taps,
                                                   ptr %unit_on, i32 %unit_sz_log2,
                                                   i32 %tile_y_start, i32 %tile_y_end) {
entry:
  %no_u = icmp eq ptr %unit_on, null
  br i1 %no_u, label %all_on, label %chk_units

all_on:
  call void @avm_v15_ns_wiener_stripe_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, ptr %filter16, i32 %n_taps, i32 0, i32 %w)
  ret void

chk_units:
  %usz   = shl i32 1, %unit_sz_log2
  %husz  = lshr i32 %usz, 1
  %umsk  = sub i32 %usz, 1
  %unmsk = xor i32 %umsk, -1
  %dy_t  = sub i32 %row_y, %tile_y_start
  %dy_a  = and i32 %dy_t, %unmsk
  %ay0   = add i32 %tile_y_start, %dy_a
  %ay_gt = icmp sgt i32 %ay0, %tile_y_start
  %ay_pl = add i32 %ay0, %husz
  %ay_ov = icmp sgt i32 %ay_pl, %tile_y_end
  %ay_bk = and i1 %ay_gt, %ay_ov
  %ay_m  = sub i32 %ay0, %usz
  %ay    = select i1 %ay_bk, i32 %ay_m, i32 %ay0
  %uy64  = lshr i32 %ay, 6
  %u_row = shl i32 %uy64, 6
  %st64  = sext i32 %stride to i64
  br label %col_l

col_l:
  %cx = phi i32 [ 0, %chk_units ], [ %cx_n, %col_next ]
  %cd = icmp sge i32 %cx, %w
  br i1 %cd, label %done, label %col_b

col_b:
  %cx_n0 = add i32 %cx, 64
  %cx_n  = call i32 @llvm.smin.i32(i32 %cx_n0, i32 %w)
  %ax0   = and i32 %cx, %unmsk
  %ax_gt = icmp sgt i32 %ax0, 0
  %w_rem = sub i32 %w, %ax0
  %ax_ov = icmp slt i32 %w_rem, %husz
  %ax_bk = and i1 %ax_gt, %ax_ov
  %ax_m  = sub i32 %ax0, %usz
  %ax    = select i1 %ax_bk, i32 %ax_m, i32 %ax0
  %ux64  = lshr i32 %ax, 6
  %uidx  = add i32 %u_row, %ux64
  %uidx64 = zext i32 %uidx to i64
  %pu    = getelementptr inbounds i8, ptr %unit_on, i64 %uidx64
  %u8    = load i8, ptr %pu, align 1
  %is_on = icmp ne i8 %u8, 0
  br i1 %is_on, label %col_flt, label %col_cpy

col_flt:
  call void @avm_v15_ns_wiener_stripe_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, ptr %filter16, i32 %n_taps, i32 %cx, i32 %cx_n)
  br label %col_next

col_cpy:
  %cw = sub i32 %cx_n, %cx
  %cw64 = zext i32 %cw to i64
  %cx64 = zext i32 %cx to i64
  br label %cpy_l
cpy_l:
  %cy = phi i32 [ %ys, %col_cpy ], [ %cy_n, %cpy_l ]
  %cy64 = zext i32 %cy to i64
  %co0 = mul i64 %cy64, %st64
  %co  = add i64 %co0, %cx64
  %ps  = getelementptr inbounds i8, ptr %cdef_y, i64 %co
  %pd  = getelementptr inbounds i8, ptr %dst_y, i64 %co
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %cw64, i1 false)
  %cy_n = add nuw nsw i32 %cy, 1
  %cyc  = icmp slt i32 %cy_n, %ye
  br i1 %cyc, label %cpy_l, label %col_next

col_next:
  br label %col_l

done:
  ret void
}

; Copy ONLY the 4 post-deblock boundary rows per 64px SB (64*k - 10 .. 64*k - 7) needed by NS_WIENER!
; 17x less memory bandwidth than copying the full luma plane.
define void @avm_v15_copy_lr_lpf_rows(ptr %dst_lpf, ptr %src_y, i32 %stride, i32 %h) {
entry:
  %h63 = add i32 %h, 63
  %sb64h = lshr i32 %h63, 6
  %st64 = sext i32 %stride to i64
  br label %lp
lp:
  %k = phi i32 [ 1, %entry ], [ %kn, %nxt ]
  %done = icmp sgt i32 %k, %sb64h
  br i1 %done, label %ret_now, label %body
body:
  %k64 = shl i32 %k, 6
  %y0 = sub i32 %k64, 10
  %y1_0 = add i32 %y0, 4
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %h)
  %cnt = sub i32 %y1, %y0
  %ok = icmp sgt i32 %cnt, 0
  br i1 %ok, label %do_cp, label %nxt
do_cp:
  %y0_64 = sext i32 %y0 to i64
  %cnt64 = zext i32 %cnt to i64
  %off = mul i64 %y0_64, %st64
  %len = mul i64 %cnt64, %st64
  %ps = getelementptr inbounds i8, ptr %src_y, i64 %off
  %pd = getelementptr inbounds i8, ptr %dst_lpf, i64 %off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %len, i1 false)
  br label %nxt
nxt:
  %kn = add nuw nsw i32 %k, 1
  br label %lp
ret_now:
  ret void
}

; Spec-exact band-parallel AV2 NS_WIENER Y Loop Restoration for 64px SB rows [sb_r0, sb_r1)
define void @avm_v15_ns_wiener_band_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y,
                                           i32 %stride, i32 %w, i32 %h,
                                           ptr %filter16, ptr %unit_on, i32 %unit_sz_log2,
                                           ptr %tile_rows_sb, i32 %n_tile_rows,
                                           i32 %sb_r0, i32 %sb_r1) {
entry:
  ; Count active taps (6 if filter[6..15] == 0, else 16)
  br label %chk_nt
chk_nt:
  %ti = phi i32 [ 16, %entry ], [ %tim1, %chk_nt_b ]
  %gt6 = icmp sgt i32 %ti, 6
  br i1 %gt6, label %chk_nt_b, label %nt_done
chk_nt_b:
  %tim1 = sub i32 %ti, 1
  %ti64 = zext i32 %tim1 to i64
  %pf = getelementptr inbounds i8, ptr %filter16, i64 %ti64
  %fv = load i8, ptr %pf, align 1
  %nz = icmp ne i8 %fv, 0
  br i1 %nz, label %nt_done, label %chk_nt
nt_done:
  %n_taps = phi i32 [ 6, %chk_nt ], [ %ti, %chk_nt_b ]

  %h63 = add i32 %h, 63
  %sb64h = lshr i32 %h63, 6
  %sb_end = call i32 @llvm.smin.i32(i32 %sb_r1, i32 %sb64h)
  ; Find initial tile index containing sb_r0
  %has_tr0 = icmp ne ptr %tile_rows_sb, null
  br i1 %has_tr0, label %find_t, label %sb_start
find_t:
  %ft = phi i32 [ 0, %nt_done ], [ %ft_n, %find_t_c ]
  %ft_n = add nuw nsw i32 %ft, 1
  %ft_lt = icmp slt i32 %ft_n, %n_tile_rows
  br i1 %ft_lt, label %find_t_c, label %sb_start
find_t_c:
  %ftn64 = zext i32 %ft_n to i64
  %p_ft = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %ftn64
  %ft_sb = load i32, ptr %p_ft, align 4
  %ft_ge = icmp sge i32 %sb_r0, %ft_sb
  br i1 %ft_ge, label %find_t, label %sb_start
sb_start:
  %tidx_init = phi i32 [ 0, %nt_done ], [ %ft, %find_t ], [ %ft, %find_t_c ]
  br label %sb_l

sb_l:
  %by64 = phi i32 [ %sb_r0, %sb_start ], [ %by64_n, %sb_next ]
  %tidx = phi i32 [ %tidx_init, %sb_start ], [ %tidx_n, %sb_next ]
  %sbd  = icmp sge i32 %by64, %sb_end
  br i1 %sbd, label %done, label %sb_prep

sb_prep:
  ; Advance tile index if by64 == tile_rows_sb[tidx + 1]
  %has_tr = icmp ne ptr %tile_rows_sb, null
  br i1 %has_tr, label %chk_tr, label %no_tr

chk_tr:
  %tp1 = add i32 %tidx, 1
  %tp1_lt = icmp slt i32 %tp1, %n_tile_rows
  br i1 %tp1_lt, label %chk_tr_ld, label %tr_cur
chk_tr_ld:
  %tp1_64 = zext i32 %tp1 to i64
  %p_tsb = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tp1_64
  %tsb_next = load i32, ptr %p_tsb, align 4
  %is_new_t = icmp eq i32 %by64, %tsb_next
  %tidx_u = select i1 %is_new_t, i32 %tp1, i32 %tidx
  br label %tr_cur

tr_cur:
  %tidx_c = phi i32 [ %tidx, %chk_tr ], [ %tidx_u, %chk_tr_ld ]
  %tc64 = zext i32 %tidx_c to i64
  %tc1_64 = add nuw nsw i64 %tc64, 1
  %p_ts0 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tc64
  %p_ts1 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tc1_64
  %ts0_sb = load i32, ptr %p_ts0, align 4
  %ts1_sb = load i32, ptr %p_ts1, align 4
  %ts_gt0 = icmp sgt i32 %tidx_c, 0
  %ts_eq  = icmp eq i32 %by64, %ts0_sb
  %is_tstart = and i1 %ts_gt0, %ts_eq
  %ty_s = shl i32 %ts0_sb, 6
  %ty_e0 = shl i32 %ts1_sb, 6
  %ty_e = call i32 @llvm.smin.i32(i32 %ty_e0, i32 %h)
  br label %tr_done

no_tr:
  br label %tr_done

tr_done:
  %tidx_n = phi i32 [ %tidx_c, %tr_cur ], [ 0, %no_tr ]
  %is_ft  = phi i1 [ %is_tstart, %tr_cur ], [ false, %no_tr ]
  %tile_ys = phi i32 [ %ty_s, %tr_cur ], [ 0, %no_tr ]
  %tile_ye = phi i32 [ %ty_e, %tr_cur ], [ %h, %no_tr ]

  %by_p1 = add i32 %by64, 1
  %not_last = icmp slt i32 %by_p1, %sb64h
  %nl_8 = select i1 %not_last, i32 8, i32 0
  %next_ry = shl i32 %by_p1, 6
  %rh0 = sub i32 %next_ry, %nl_8
  %row_h = call i32 @llvm.smin.i32(i32 %rh0, i32 %h)
  %by_gt0 = icmp sgt i32 %by64, 0
  %off_y = select i1 %by_gt0, i32 8, i32 0
  %by_px = shl i32 %by64, 6
  %ys0 = sub i32 %by_px, %off_y
  %do_cap = and i1 %by_gt0, %is_ft
  br i1 %do_cap, label %emit_cap, label %emit_body

emit_cap:
  ; FIRST_SB_TOP 8-row cap [by_px - 8, by_px) belonging to PREVIOUS tile (tidx_n - 1)!
  %pt_i = sub i32 %tidx_n, 1
  %pt_64 = zext i32 %pt_i to i64
  %pt1_64 = add nuw nsw i64 %pt_64, 1
  %p_pts0 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %pt_64
  %p_pts1 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %pt1_64
  %pts0 = load i32, ptr %p_pts0, align 4
  %pts1 = load i32, ptr %p_pts1, align 4
  %pty_s = shl i32 %pts0, 6
  %pty_e0 = shl i32 %pts1, 6
  %pty_e = call i32 @llvm.smin.i32(i32 %pty_e0, i32 %h)
  ; row_y = ys0 + 8 = by_px? Wait: dav2d lr_sbrow line 316: row_y = y + 8 * !first_sby_in_tile_row!
  ; For FIRST_SB_TOP, first_sby_in_tile_row = 1 != 0 -> row_y = ys0 = by_px - 8!
  call void @ns_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys0, i32 %by_px, i32 %ys0, i32 1, i32 2, ptr %filter16, i32 %n_taps, ptr %unit_on, i32 %unit_sz_log2, i32 %pty_s, i32 %pty_e)
  br label %emit_body

emit_body:
  %ys_b = phi i32 [ %ys0, %tr_done ], [ %by_px, %emit_cap ]
  %tm_b = phi i32 [ 0, %tr_done ], [ 2, %emit_cap ]
  %tm_use = select i1 %do_cap, i32 2, i32 1
  %tm_fin = select i1 %by_gt0, i32 %tm_use, i32 0
  ; row_y for body: ys_b + 8 if !is_ft && by_gt0, else ys_b (equals by_px always!)
  ; Note: first stripe in a tile row has max height 56 (64 - 8 * first_sby_in_tile_row), else 64!
  %by_eq0 = icmp eq i32 %by64, 0
  %is_fsr = or i1 %by_eq0, %is_ft
  %max_sh = select i1 %is_fsr, i32 56, i32 64
  %sh_b = sub i32 %row_h, %ys_b
  %gt64 = icmp sgt i32 %sh_b, %max_sh
  br i1 %gt64, label %body_split, label %body_single

body_single:
  %bm_s = select i1 %not_last, i32 1, i32 0
  call void @ns_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys_b, i32 %row_h, i32 %by_px, i32 %tm_fin, i32 %bm_s, ptr %filter16, i32 %n_taps, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye)
  br label %sb_next

body_split:
  %ymid = add i32 %ys_b, %max_sh
  call void @ns_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys_b, i32 %ymid, i32 %by_px, i32 %tm_fin, i32 1, ptr %filter16, i32 %n_taps, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye)
  call void @ns_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ymid, i32 %row_h, i32 %by_px, i32 1, i32 0, ptr %filter16, i32 %n_taps, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye)
  br label %sb_next

sb_next:
  %by64_n = add nuw nsw i32 %by64, 1
  br label %sb_l

done:
  ret void
}

define void @avm_v15_ns_wiener_frame_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y,
                                            i32 %stride, i32 %w, i32 %h,
                                            ptr %filter16, ptr %unit_on, i32 %unit_sz_log2,
                                            ptr %tile_rows_sb, i32 %n_tile_rows) {
entry:
  %h63 = add i32 %h, 63
  %sb64h = lshr i32 %h63, 6
  call void @avm_v15_ns_wiener_band_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, ptr %filter16, ptr %unit_on, i32 %unit_sz_log2, ptr %tile_rows_sb, i32 %n_tile_rows, i32 0, i32 %sb64h)
  ret void
}

; Fast Exact Least-Squares 6-tap NS_WIENER Y Solver (pure LLVM 23 IR, zero libc)
; Solves optimal integer taps w[0..5] clamped to AV2 dav2d_ns_wiener_coef_range_y,
; returns 1 if filter reduces SSE (writes taps to out_filter16), else 0 (zeros out_filter16).
define i32 @avm_v15_ns_wiener_solve_y_8bit(ptr %src_y, ptr %cdef_y, i32 %stride,
                                          i32 %w, i32 %h, ptr %out_filter16) {
entry:
  call void @llvm.memset.p0.i64(ptr align 1 %out_filter16, i8 0, i64 16, i1 false)
  %ok_w = icmp sgt i32 %w, 8
  %ok_h = icmp sgt i32 %h, 8
  %ok_d = and i1 %ok_w, %ok_h
  br i1 %ok_d, label %init_mat, label %ret0

ret0:
  ret i32 0

init_mat:
  %H = alloca [36 x double], align 16
  %A = alloca [42 x double], align 16 ; 6x7 augmented matrix for Gaussian elimination
  %g = alloca [6 x double], align 16
  %d = alloca [6 x double], align 16
  %wq = alloca [6 x i32], align 16
  call void @llvm.memset.p0.i64(ptr align 16 %H, i8 0, i64 288, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %g, i8 0, i64 48, i1 false)

  %st64 = sext i32 %stride to i64
  %st2  = shl i64 %st64, 1
  %hm4  = sub i32 %h, 4
  %wm4  = sub i32 %w, 4
  br label %yl

yl:
  %y = phi i32 [ 4, %init_mat ], [ %yn, %ye ]
  %yd = icmp sge i32 %y, %hm4
  br i1 %yd, label %solve_init, label %yb

yb:
  %y64 = zext i32 %y to i64
  %roff = mul i64 %y64, %st64
  %srow = getelementptr inbounds i8, ptr %src_y, i64 %roff
  %c4   = getelementptr inbounds i8, ptr %cdef_y, i64 %roff
  %c3   = getelementptr inbounds i8, ptr %c4, i64 %st64 ; wait: negate below
  %nst  = sub i64 0, %st64
  %nst2 = sub i64 0, %st2
  %rm2  = getelementptr inbounds i8, ptr %c4, i64 %nst2
  %rm1  = getelementptr inbounds i8, ptr %c4, i64 %nst
  %rp1  = getelementptr inbounds i8, ptr %c4, i64 %st64
  %rp2  = getelementptr inbounds i8, ptr %c4, i64 %st2
  br label %xl

xl:
  %x = phi i32 [ 4, %yb ], [ %xn, %xe ]
  %xd = icmp sge i32 %x, %wm4
  br i1 %xd, label %ye, label %xb

xb:
  %x64  = zext i32 %x to i64
  %xm2  = sub i64 %x64, 2
  %xm1  = sub i64 %x64, 1
  %xp1  = add i64 %x64, 1
  %xp2  = add i64 %x64, 2
  %ps   = getelementptr inbounds i8, ptr %srow, i64 %x64
  %pm   = getelementptr inbounds i8, ptr %c4, i64 %x64
  %sv8  = load i8, ptr %ps, align 1
  %mv8  = load i8, ptr %pm, align 1
  %sv   = zext i8 %sv8 to i32
  %mv   = zext i8 %mv8 to i32
  %m2   = shl i32 %mv, 1
  %err0 = sub i32 %sv, %mv
  %err  = shl i32 %err0, 7
  %ed   = sitofp i32 %err to double

  ; d0: rp1[x]+rm1[x]-2m
  %p0a = getelementptr inbounds i8, ptr %rp1, i64 %x64
  %p0b = getelementptr inbounds i8, ptr %rm1, i64 %x64
  %a0 = load i8, ptr %p0a, align 1
  %b0 = load i8, ptr %p0b, align 1
  %ia0 = zext i8 %a0 to i32
  %ib0 = zext i8 %b0 to i32
  %s0_ = add i32 %ia0, %ib0
  %di0 = sub i32 %s0_, %m2
  %dd0 = sitofp i32 %di0 to double
  ; d1: c4[x+1]+c4[x-1]-2m
  %p1a = getelementptr inbounds i8, ptr %c4, i64 %xp1
  %p1b = getelementptr inbounds i8, ptr %c4, i64 %xm1
  %a1 = load i8, ptr %p1a, align 1
  %b1 = load i8, ptr %p1b, align 1
  %ia1 = zext i8 %a1 to i32
  %ib1 = zext i8 %b1 to i32
  %s1_ = add i32 %ia1, %ib1
  %di1 = sub i32 %s1_, %m2
  %dd1 = sitofp i32 %di1 to double
  ; d2: rp2[x]+rm2[x]-2m
  %p2a = getelementptr inbounds i8, ptr %rp2, i64 %x64
  %p2b = getelementptr inbounds i8, ptr %rm2, i64 %x64
  %a2 = load i8, ptr %p2a, align 1
  %b2 = load i8, ptr %p2b, align 1
  %ia2 = zext i8 %a2 to i32
  %ib2 = zext i8 %b2 to i32
  %s2_ = add i32 %ia2, %ib2
  %di2 = sub i32 %s2_, %m2
  %dd2 = sitofp i32 %di2 to double
  ; d3: c4[x+2]+c4[x-2]-2m
  %p3a = getelementptr inbounds i8, ptr %c4, i64 %xp2
  %p3b = getelementptr inbounds i8, ptr %c4, i64 %xm2
  %a3 = load i8, ptr %p3a, align 1
  %b3 = load i8, ptr %p3b, align 1
  %ia3 = zext i8 %a3 to i32
  %ib3 = zext i8 %b3 to i32
  %s3_ = add i32 %ia3, %ib3
  %di3 = sub i32 %s3_, %m2
  %dd3 = sitofp i32 %di3 to double
  ; d4: rp1[x+1]+rm1[x-1]-2m
  %p4a = getelementptr inbounds i8, ptr %rp1, i64 %xp1
  %p4b = getelementptr inbounds i8, ptr %rm1, i64 %xm1
  %a4 = load i8, ptr %p4a, align 1
  %b4 = load i8, ptr %p4b, align 1
  %ia4 = zext i8 %a4 to i32
  %ib4 = zext i8 %b4 to i32
  %s4_ = add i32 %ia4, %ib4
  %di4 = sub i32 %s4_, %m2
  %dd4 = sitofp i32 %di4 to double
  ; d5: rm1[x+1]+rp1[x-1]-2m
  %p5a = getelementptr inbounds i8, ptr %rm1, i64 %xp1
  %p5b = getelementptr inbounds i8, ptr %rp1, i64 %xm1
  %a5 = load i8, ptr %p5a, align 1
  %b5 = load i8, ptr %p5b, align 1
  %ia5 = zext i8 %a5 to i32
  %ib5 = zext i8 %b5 to i32
  %s5_ = add i32 %ia5, %ib5
  %di5 = sub i32 %s5_, %m2
  %dd5 = sitofp i32 %di5 to double

  %pd0 = getelementptr inbounds [6 x double], ptr %d, i64 0, i64 0
  %pd1 = getelementptr inbounds [6 x double], ptr %d, i64 0, i64 1
  %pd2 = getelementptr inbounds [6 x double], ptr %d, i64 0, i64 2
  %pd3 = getelementptr inbounds [6 x double], ptr %d, i64 0, i64 3
  %pd4 = getelementptr inbounds [6 x double], ptr %d, i64 0, i64 4
  %pd5 = getelementptr inbounds [6 x double], ptr %d, i64 0, i64 5
  store double %dd0, ptr %pd0, align 8
  store double %dd1, ptr %pd1, align 8
  store double %dd2, ptr %pd2, align 8
  store double %dd3, ptr %pd3, align 8
  store double %dd4, ptr %pd4, align 8
  store double %dd5, ptr %pd5, align 8

  br label %acc_i
acc_i:
  %ai = phi i32 [ 0, %xb ], [ %ain, %acc_ie ]
  %ai64 = zext i32 %ai to i64
  %pdi = getelementptr inbounds [6 x double], ptr %d, i64 0, i64 %ai64
  %di_v = load double, ptr %pdi, align 8
  %pgi = getelementptr inbounds [6 x double], ptr %g, i64 0, i64 %ai64
  %gv0 = load double, ptr %pgi, align 8
  %eg  = fmul double %ed, %di_v
  %gv1 = fadd double %gv0, %eg
  store double %gv1, ptr %pgi, align 8
  %hrow = mul i64 %ai64, 6
  br label %acc_j
acc_j:
  %aj = phi i32 [ %ai, %acc_i ], [ %ajn, %acc_j ]
  %aj64 = zext i32 %aj to i64
  %pdj = getelementptr inbounds [6 x double], ptr %d, i64 0, i64 %aj64
  %dj_v = load double, ptr %pdj, align 8
  %hidx = add i64 %hrow, %aj64
  %phij = getelementptr inbounds [36 x double], ptr %H, i64 0, i64 %hidx
  %hv0 = load double, ptr %phij, align 8
  %ddp = fmul double %di_v, %dj_v
  %hv1 = fadd double %hv0, %ddp
  store double %hv1, ptr %phij, align 8
  %ajn = add nuw nsw i32 %aj, 1
  %ajc = icmp slt i32 %ajn, 6
  br i1 %ajc, label %acc_j, label %acc_ie
acc_ie:
  %ain = add nuw nsw i32 %ai, 1
  %aic = icmp slt i32 %ain, 6
  br i1 %aic, label %acc_i, label %xe

xe:
  %xn = add nuw nsw i32 %x, 4
  br label %xl

ye:
  %yn = add nuw nsw i32 %y, 4
  br label %yl

solve_init:
  ; Symmetrize H and build 6x7 augmented matrix A with small ridge regularization
  br label %sym_i
sym_i:
  %si = phi i32 [ 0, %solve_init ], [ %sin, %sym_ie ]
  %si64 = zext i32 %si to i64
  %pg_s = getelementptr inbounds [6 x double], ptr %g, i64 0, i64 %si64
  %gs_v = load double, ptr %pg_s, align 8
  %arow = mul i64 %si64, 7
  %a6   = add i64 %arow, 6
  %pa6  = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %a6
  store double %gs_v, ptr %pa6, align 8
  br label %sym_j
sym_j:
  %sj = phi i32 [ 0, %sym_i ], [ %sjn, %sym_j ]
  %sj64 = zext i32 %sj to i64
  %lo_ij = icmp sle i32 %si, %sj
  %r_u = select i1 %lo_ij, i64 %si64, i64 %sj64
  %c_u = select i1 %lo_ij, i64 %sj64, i64 %si64
  %hu0 = mul i64 %r_u, 6
  %hu  = add i64 %hu0, %c_u
  %phu = getelementptr inbounds [36 x double], ptr %H, i64 0, i64 %hu
  %hv_s = load double, ptr %phu, align 8
  %is_dg = icmp eq i32 %si, %sj
  %hv_rg = fadd double %hv_s, 1.000000e+02
  %hv_f  = select i1 %is_dg, double %hv_rg, double %hv_s
  %hd0 = mul i64 %si64, 6
  %hd  = add i64 %hd0, %sj64
  %phd = getelementptr inbounds [36 x double], ptr %H, i64 0, i64 %hd
  store double %hv_s, ptr %phd, align 8
  %aij = add i64 %arow, %sj64
  %paij = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %aij
  store double %hv_f, ptr %paij, align 8
  %sjn = add nuw nsw i32 %sj, 1
  %sjc = icmp slt i32 %sjn, 6
  br i1 %sjc, label %sym_j, label %sym_ie
sym_ie:
  %sin = add nuw nsw i32 %si, 1
  %sic = icmp slt i32 %sin, 6
  br i1 %sic, label %sym_i, label %ge_k

; Gaussian elimination with partial pivoting on 6x7 A
ge_k:
  %k = phi i32 [ 0, %sym_ie ], [ %kn, %ge_ke ]
  %k64 = zext i32 %k to i64
  br label %piv_l
piv_l:
  %pr = phi i32 [ %k, %ge_k ], [ %prn, %piv_l ]
  %best_r = phi i32 [ %k, %ge_k ], [ %best_rn, %piv_l ]
  %best_v = phi double [ -1.000000e+00, %ge_k ], [ %best_vn, %piv_l ]
  %pr64 = zext i32 %pr to i64
  %po0  = mul i64 %pr64, 7
  %po   = add i64 %po0, %k64
  %ppiv = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %po
  %pv   = load double, ptr %ppiv, align 8
  %pneg = fcmp olt double %pv, 0.000000e+00
  %npv  = fneg double %pv
  %apv  = select i1 %pneg, double %npv, double %pv
  %pbet = fcmp ogt double %apv, %best_v
  %best_rn = select i1 %pbet, i32 %pr, i32 %best_r
  %best_vn = select i1 %pbet, double %apv, double %best_v
  %prn = add nuw nsw i32 %pr, 1
  %prc = icmp slt i32 %prn, 6
  br i1 %prc, label %piv_l, label %piv_done

piv_done:
  %too_sm = fcmp olt double %best_vn, 1.000000e-06
  br i1 %too_sm, label %ret0, label %chk_swp
chk_swp:
  %do_swp = icmp ne i32 %best_rn, %k
  br i1 %do_swp, label %swp_l, label %elim_init
swp_l:
  %sc = phi i32 [ %k, %chk_swp ], [ %scn, %swp_l ]
  %sc64 = zext i32 %sc to i64
  %kr64 = mul i64 %k64, 7
  %br64 = zext i32 %best_rn to i64
  %br7  = mul i64 %br64, 7
  %ko   = add i64 %kr64, %sc64
  %bo   = add i64 %br7, %sc64
  %pk   = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %ko
  %pb   = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %bo
  %vk   = load double, ptr %pk, align 8
  %vb   = load double, ptr %pb, align 8
  store double %vb, ptr %pk, align 8
  store double %vk, ptr %pb, align 8
  %scn = add nuw nsw i32 %sc, 1
  %scc = icmp slt i32 %scn, 7
  br i1 %scc, label %swp_l, label %elim_init

elim_init:
  %kk0 = mul i64 %k64, 7
  %kk  = add i64 %kk0, %k64
  %pkk = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %kk
  %akk = load double, ptr %pkk, align 8
  %kp1 = add nuw nsw i32 %k, 1
  %has_er = icmp slt i32 %kp1, 6
  br i1 %has_er, label %er_l, label %ge_ke

er_l:
  %er = phi i32 [ %kp1, %elim_init ], [ %ern, %er_e ]
  %er64 = zext i32 %er to i64
  %ero0 = mul i64 %er64, 7
  %erk  = add i64 %ero0, %k64
  %perk = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %erk
  %aerk = load double, ptr %perk, align 8
  %fac  = fdiv double %aerk, %akk
  br label %ec_l
ec_l:
  %ec = phi i32 [ %kp1, %er_l ], [ %ecn, %ec_l ]
  %ec64 = zext i32 %ec to i64
  %eo   = add i64 %ero0, %ec64
  %ko2  = add i64 %kk0, %ec64
  %peo  = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %eo
  %pko2 = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %ko2
  %veo  = load double, ptr %peo, align 8
  %vko2 = load double, ptr %pko2, align 8
  %sub0 = fmul double %fac, %vko2
  %veo1 = fsub double %veo, %sub0
  store double %veo1, ptr %peo, align 8
  %ecn = add nuw nsw i32 %ec, 1
  %ecc = icmp slt i32 %ecn, 7
  br i1 %ecc, label %ec_l, label %er_e
er_e:
  %ern = add nuw nsw i32 %er, 1
  %erc = icmp slt i32 %ern, 6
  br i1 %erc, label %er_l, label %ge_ke

ge_ke:
  %kn = add nuw nsw i32 %k, 1
  %kc = icmp slt i32 %kn, 6
  br i1 %kc, label %ge_k, label %bsub_init

; Back-substitution + clamp to exact AV2 ranges
bsub_init:
  %sol = alloca [6 x double], align 16
  br label %bs_i
bs_i:
  %bi = phi i32 [ 5, %bsub_init ], [ %bim1, %bs_ie ]
  %bi64 = zext i32 %bi to i64
  %bo0  = mul i64 %bi64, 7
  %bo6  = add i64 %bo0, 6
  %pbo6 = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %bo6
  %rhs0 = load double, ptr %pbo6, align 8
  %bip1 = add nuw nsw i32 %bi, 1
  %has_bj = icmp slt i32 %bip1, 6
  br i1 %has_bj, label %bs_j, label %bs_div
bs_j:
  %bj = phi i32 [ %bip1, %bs_i ], [ %bjn, %bs_j ]
  %acc_b = phi double [ %rhs0, %bs_i ], [ %acc_bn, %bs_j ]
  %bj64 = zext i32 %bj to i64
  %boj  = add i64 %bo0, %bj64
  %pboj = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %boj
  %psj  = getelementptr inbounds [6 x double], ptr %sol, i64 0, i64 %bj64
  %abj  = load double, ptr %pboj, align 8
  %xsj  = load double, ptr %psj, align 8
  %pr_b = fmul double %abj, %xsj
  %acc_bn = fsub double %acc_b, %pr_b
  %bjn = add nuw nsw i32 %bj, 1
  %bjc = icmp slt i32 %bjn, 6
  br i1 %bjc, label %bs_j, label %bs_div
bs_div:
  %rhs_f = phi double [ %rhs0, %bs_i ], [ %acc_bn, %bs_j ]
  %bii  = add i64 %bo0, %bi64
  %pbii = getelementptr inbounds [42 x double], ptr %A, i64 0, i64 %bii
  %abii = load double, ptr %pbii, align 8
  %xi   = fdiv double %rhs_f, %abii
  %psi  = getelementptr inbounds [6 x double], ptr %sol, i64 0, i64 %bi64
  store double %xi, ptr %psi, align 8
  ; Round to nearest int & clamp to AV2 [min, min + (1<<nbits) - 1]
  %xi_neg = fcmp olt double %xi, 0.000000e+00
  %xi_adj = select i1 %xi_neg, double -5.000000e-01, double 5.000000e-01
  %xi_r   = fadd double %xi, %xi_adj
  %wi_raw = fptosi double %xi_r to i32
  %ri0    = shl i64 %bi64, 1
  %ri1    = add nuw nsw i64 %ri0, 1
  %p_nb   = getelementptr inbounds [32 x i8], ptr @avm_ns_wiener_range_y, i64 0, i64 %ri0
  %p_mn   = getelementptr inbounds [32 x i8], ptr @avm_ns_wiener_range_y, i64 0, i64 %ri1
  %nb8    = load i8, ptr %p_nb, align 1
  %mn8    = load i8, ptr %p_mn, align 1
  %nb     = zext i8 %nb8 to i32
  %mn     = sext i8 %mn8 to i32
  %span   = shl i32 1, %nb
  %mx0    = add i32 %mn, %span
  %mx     = sub i32 %mx0, 1
  %wi_cl  = call i32 @clamp_i32(i32 %wi_raw, i32 %mn, i32 %mx)
  %pwq    = getelementptr inbounds [6 x i32], ptr %wq, i64 0, i64 %bi64
  store i32 %wi_cl, ptr %pwq, align 4
  br label %bs_ie
bs_ie:
  %bim1 = sub i32 %bi, 1
  %more_b = icmp sge i32 %bim1, 0
  br i1 %more_b, label %bs_i, label %eval_gain

eval_gain:
  ; Verify quantized integer filter achieves positive SSE reduction: gain = 2*g.w - w^T H w
  br label %eg_i
eg_i:
  %ei = phi i32 [ 0, %eval_gain ], [ %ein, %eg_ie ]
  %lin = phi double [ 0.000000e+00, %eval_gain ], [ %lin_n, %eg_ie ]
  %qud = phi double [ 0.000000e+00, %eval_gain ], [ %qud_y, %eg_ie ]
  %any_nz = phi i32 [ 0, %eval_gain ], [ %any_nzn, %eg_ie ]
  %ei64 = zext i32 %ei to i64
  %pw_i = getelementptr inbounds [6 x i32], ptr %wq, i64 0, i64 %ei64
  %wi_v = load i32, ptr %pw_i, align 4
  %wi_nz = icmp ne i32 %wi_v, 0
  %wi_b  = zext i1 %wi_nz to i32
  %any_nzn = or i32 %any_nz, %wi_b
  %wi_d = sitofp i32 %wi_v to double
  %pg_e = getelementptr inbounds [6 x double], ptr %g, i64 0, i64 %ei64
  %ge_v = load double, ptr %pg_e, align 8
  %gw   = fmul double %ge_v, %wi_d
  %lin_n = fadd double %lin, %gw
  %er6  = mul i64 %ei64, 6
  br label %eg_j
eg_j:
  %ej = phi i32 [ 0, %eg_i ], [ %ejn, %eg_j ]
  %qa = phi double [ %qud, %eg_i ], [ %qa_n, %eg_j ]
  %ej64 = zext i32 %ej to i64
  %pw_j = getelementptr inbounds [6 x i32], ptr %wq, i64 0, i64 %ej64
  %wj_v = load i32, ptr %pw_j, align 4
  %wj_d = sitofp i32 %wj_v to double
  %hij  = add i64 %er6, %ej64
  %ph_e = getelementptr inbounds [36 x double], ptr %H, i64 0, i64 %hij
  %he_v = load double, ptr %ph_e, align 8
  %t1_q = fmul double %wi_d, %wj_d
  %t2_q = fmul double %t1_q, %he_v
  %qa_n = fadd double %qa, %t2_q
  %ejn = add nuw nsw i32 %ej, 1
  %ejc = icmp slt i32 %ejn, 6
  br i1 %ejc, label %eg_j, label %eg_ie
eg_ie:
  %qud_y = phi double [ %qa_n, %eg_j ]
  %ein = add nuw nsw i32 %ei, 1
  %eic = icmp slt i32 %ein, 6
  br i1 %eic, label %eg_i, label %eg_chk

eg_chk:
  %lin2 = fmul double %lin_n, 2.000000e+00
  %gain = fsub double %lin2, %qud_y
  ; Require positive SSE reduction (gain > 16384.0 in 128^2 units = > 1 pixel SSE improvement!)
  %g_ok = fcmp ogt double %gain, 1.638400e+04
  %nz_ok = icmp ne i32 %any_nzn, 0
  %use_f = and i1 %g_ok, %nz_ok
  br i1 %use_f, label %store_f, label %ret0

store_f:
  br label %sf_l
sf_l:
  %fi = phi i32 [ 0, %store_f ], [ %fin, %sf_l ]
  %fi64 = zext i32 %fi to i64
  %pw_s = getelementptr inbounds [6 x i32], ptr %wq, i64 0, i64 %fi64
  %wv_s = load i32, ptr %pw_s, align 4
  %w8_s = trunc i32 %wv_s to i8
  %pfo  = getelementptr inbounds i8, ptr %out_filter16, i64 %fi64
  store i8 %w8_s, ptr %pfo, align 1
  %fin = add nuw nsw i32 %fi, 1
  %fic = icmp slt i32 %fin, 6
  br i1 %fic, label %sf_l, label %ret1

ret1:
  ret i32 1
}

; ============================================================================
; 17. Exact AVM v15.0.0 Normative RefineMV (DMVR: Bilinear + SAD + Windowed 8-tap MC)
; ============================================================================

; Exact dav2d put_bilin_c with reference window clamping [cl_l, cl_r-1] x [cl_t, cl_b-1]
; mv_r8, mv_c8 are in 1/8-pel luma units (caller passes mv - 32 for RefineMV -4px pad)
define void @avm_v15_mc_bilin_win_8bit(
    ptr %ref, i32 %ref_stride, i32 %cl_l, i32 %cl_r, i32 %cl_t, i32 %cl_b,
    ptr %dst, i32 %dst_stride, i32 %w, i32 %h,
    i32 %bx, i32 %by, i32 %mv_r8, i32 %mv_c8) {
entry:
  %mid  = alloca [625 x i16], align 16
  %dx_i = ashr i32 %mv_c8, 3
  %dy_i = ashr i32 %mv_r8, 3
  %ix   = add i32 %bx, %dx_i
  %iy   = add i32 %by, %dy_i
  %mx0  = and i32 %mv_c8, 7
  %my0  = and i32 %mv_r8, 7
  %mx   = shl i32 %mx0, 1
  %my   = shl i32 %my0, 1
  %cl_r1 = sub i32 %cl_r, 1
  %cl_b1 = sub i32 %cl_b, 1
  %rs64 = sext i32 %ref_stride to i64
  %ds64 = sext i32 %dst_stride to i64
  %has_x = icmp ne i32 %mx, 0
  %has_y = icmp ne i32 %my, 0
  %ex_x  = zext i1 %has_x to i32
  %ex_y  = zext i1 %has_y to i32
  %in_l  = icmp sge i32 %ix, %cl_l
  %in_t  = icmp sge i32 %iy, %cl_t
  %xe0   = add i32 %ix, %w
  %xe    = add i32 %xe0, %ex_x
  %ye0   = add i32 %iy, %h
  %ye    = add i32 %ye0, %ex_y
  %in_r  = icmp sle i32 %xe, %cl_r
  %in_b  = icmp sle i32 %ye, %cl_b
  %in0   = and i1 %in_l, %in_t
  %in1   = and i1 %in_r, %in_b
  %fast  = and i1 %in0, %in1
  %both_z = and i1 %has_x, %has_y
  br i1 %both_z, label %do_2d, label %chk_1d

chk_1d:
  br i1 %has_x, label %do_hx, label %chk_vy
chk_vy:
  br i1 %has_y, label %do_vy, label %do_copy

do_copy:
  br label %cp_y
cp_y:
  %cy = phi i32 [ 0, %do_copy ], [ %cy_n, %cp_ye ]
  %cyd = icmp sge i32 %cy, %h
  br i1 %cyd, label %exit, label %cp_row
cp_row:
  %sy_r0 = add i32 %iy, %cy
  %sy_r1 = call i32 @llvm.smax.i32(i32 %sy_r0, i32 %cl_t)
  %sy_r  = call i32 @llvm.smin.i32(i32 %sy_r1, i32 %cl_b1)
  %sy64  = sext i32 %sy_r to i64
  %sro   = mul i64 %sy64, %rs64
  %cy64  = zext i32 %cy to i64
  %dro   = mul i64 %cy64, %ds64
  br i1 %fast, label %cp_fast, label %cp_x
cp_fast:
  %ix64_f = sext i32 %ix to i64
  %so_f   = add i64 %sro, %ix64_f
  %ps_f   = getelementptr inbounds i8, ptr %ref, i64 %so_f
  %pd_f   = getelementptr inbounds i8, ptr %dst, i64 %dro
  %w64_f  = zext i32 %w to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd_f, ptr align 1 %ps_f, i64 %w64_f, i1 false)
  br label %cp_ye
cp_x:
  %cx = phi i32 [ 0, %cp_row ], [ %cx_n, %cp_x ]
  %sx_0 = add i32 %ix, %cx
  %sx_1 = call i32 @llvm.smax.i32(i32 %sx_0, i32 %cl_l)
  %sx_c = call i32 @llvm.smin.i32(i32 %sx_1, i32 %cl_r1)
  %sx64 = sext i32 %sx_c to i64
  %so_c = add i64 %sro, %sx64
  %ps_c = getelementptr inbounds i8, ptr %ref, i64 %so_c
  %v_c  = load i8, ptr %ps_c, align 1
  %cx64 = zext i32 %cx to i64
  %do_c = add i64 %dro, %cx64
  %pd_c = getelementptr inbounds i8, ptr %dst, i64 %do_c
  store i8 %v_c, ptr %pd_c, align 1
  %cx_n = add nuw nsw i32 %cx, 1
  %cxc  = icmp slt i32 %cx_n, %w
  br i1 %cxc, label %cp_x, label %cp_ye
cp_ye:
  %cy_n = add nuw nsw i32 %cy, 1
  br label %cp_y

do_hx:
  br label %hx_y
hx_y:
  %hy = phi i32 [ 0, %do_hx ], [ %hy_n, %hx_ye ]
  %hyd = icmp sge i32 %hy, %h
  br i1 %hyd, label %exit, label %hx_row
hx_row:
  %hsy0 = add i32 %iy, %hy
  %hsy1 = call i32 @llvm.smax.i32(i32 %hsy0, i32 %cl_t)
  %hsy  = call i32 @llvm.smin.i32(i32 %hsy1, i32 %cl_b1)
  %hsy64 = sext i32 %hsy to i64
  %hsro  = mul i64 %hsy64, %rs64
  %hy64  = zext i32 %hy to i64
  %hdro  = mul i64 %hy64, %ds64
  br label %hx_x
hx_x:
  %hx = phi i32 [ 0, %hx_row ], [ %hx_n, %hx_x ]
  %hx0 = add i32 %ix, %hx
  %hx1 = add i32 %hx0, 1
  %hxc0a = call i32 @llvm.smax.i32(i32 %hx0, i32 %cl_l)
  %hxc0  = call i32 @llvm.smin.i32(i32 %hxc0a, i32 %cl_r1)
  %hxc1a = call i32 @llvm.smax.i32(i32 %hx1, i32 %cl_l)
  %hxc1  = call i32 @llvm.smin.i32(i32 %hxc1a, i32 %cl_r1)
  %hxc0_64 = sext i32 %hxc0 to i64
  %hxc1_64 = sext i32 %hxc1 to i64
  %hso0 = add i64 %hsro, %hxc0_64
  %hso1 = add i64 %hsro, %hxc1_64
  %hps0 = getelementptr inbounds i8, ptr %ref, i64 %hso0
  %hps1 = getelementptr inbounds i8, ptr %ref, i64 %hso1
  %hv0_8 = load i8, ptr %hps0, align 1
  %hv1_8 = load i8, ptr %hps1, align 1
  %hv0 = zext i8 %hv0_8 to i32
  %hv1 = zext i8 %hv1_8 to i32
  %hd0 = sub i32 %hv1, %hv0
  %hm0 = mul i32 %mx, %hd0
  %hs0 = shl i32 %hv0, 4
  %hs1 = add i32 %hs0, %hm0
  %hs2 = add i32 %hs1, 8
  %hs3 = ashr i32 %hs2, 4
  %ho8 = trunc i32 %hs3 to i8
  %hx64 = zext i32 %hx to i64
  %hdo = add i64 %hdro, %hx64
  %hpd = getelementptr inbounds i8, ptr %dst, i64 %hdo
  store i8 %ho8, ptr %hpd, align 1
  %hx_n = add nuw nsw i32 %hx, 1
  %hxc  = icmp slt i32 %hx_n, %w
  br i1 %hxc, label %hx_x, label %hx_ye
hx_ye:
  %hy_n = add nuw nsw i32 %hy, 1
  br label %hx_y

do_vy:
  br label %vy_y
vy_y:
  %vy = phi i32 [ 0, %do_vy ], [ %vy_n, %vy_ye ]
  %vyd = icmp sge i32 %vy, %h
  br i1 %vyd, label %exit, label %vy_row
vy_row:
  %vsy0 = add i32 %iy, %vy
  %vsy1 = add i32 %vsy0, 1
  %vsy0a = call i32 @llvm.smax.i32(i32 %vsy0, i32 %cl_t)
  %vsy0c = call i32 @llvm.smin.i32(i32 %vsy0a, i32 %cl_b1)
  %vsy1a = call i32 @llvm.smax.i32(i32 %vsy1, i32 %cl_t)
  %vsy1c = call i32 @llvm.smin.i32(i32 %vsy1a, i32 %cl_b1)
  %vsy0_64 = sext i32 %vsy0c to i64
  %vsy1_64 = sext i32 %vsy1c to i64
  %vsro0 = mul i64 %vsy0_64, %rs64
  %vsro1 = mul i64 %vsy1_64, %rs64
  %vy64  = zext i32 %vy to i64
  %vdro  = mul i64 %vy64, %ds64
  br label %vy_x
vy_x:
  %vx = phi i32 [ 0, %vy_row ], [ %vx_n, %vy_x ]
  %vx0 = add i32 %ix, %vx
  %vxc0 = call i32 @llvm.smax.i32(i32 %vx0, i32 %cl_l)
  %vxc  = call i32 @llvm.smin.i32(i32 %vxc0, i32 %cl_r1)
  %vxc64 = sext i32 %vxc to i64
  %vso0 = add i64 %vsro0, %vxc64
  %vso1 = add i64 %vsro1, %vxc64
  %vps0 = getelementptr inbounds i8, ptr %ref, i64 %vso0
  %vps1 = getelementptr inbounds i8, ptr %ref, i64 %vso1
  %vv0_8 = load i8, ptr %vps0, align 1
  %vv1_8 = load i8, ptr %vps1, align 1
  %vv0 = zext i8 %vv0_8 to i32
  %vv1 = zext i8 %vv1_8 to i32
  %vd0 = sub i32 %vv1, %vv0
  %vm0 = mul i32 %my, %vd0
  %vs0 = shl i32 %vv0, 4
  %vs1 = add i32 %vs0, %vm0
  %vs2 = add i32 %vs1, 8
  %vs3 = ashr i32 %vs2, 4
  %vo8 = trunc i32 %vs3 to i8
  %vx64 = zext i32 %vx to i64
  %vdo = add i64 %vdro, %vx64
  %vpd = getelementptr inbounds i8, ptr %dst, i64 %vdo
  store i8 %vo8, ptr %vpd, align 1
  %vx_n = add nuw nsw i32 %vx, 1
  %vxc_l = icmp slt i32 %vx_n, %w
  br i1 %vxc_l, label %vy_x, label %vy_ye
vy_ye:
  %vy_n = add nuw nsw i32 %vy, 1
  br label %vy_y

do_2d:
  %hp1 = add i32 %h, 1
  br label %b2_hy
b2_hy:
  %ty = phi i32 [ 0, %do_2d ], [ %ty_n, %b2_hye ]
  %tyd = icmp sge i32 %ty, %hp1
  br i1 %tyd, label %b2_vy_init, label %b2_hrow
b2_hrow:
  %tsy0 = add i32 %iy, %ty
  %tsy1 = call i32 @llvm.smax.i32(i32 %tsy0, i32 %cl_t)
  %tsy  = call i32 @llvm.smin.i32(i32 %tsy1, i32 %cl_b1)
  %tsy64 = sext i32 %tsy to i64
  %tsro = mul i64 %tsy64, %rs64
  %tmro = mul i32 %ty, 24
  br label %b2_hx
b2_hx:
  %tx = phi i32 [ 0, %b2_hrow ], [ %tx_n, %b2_hx ]
  %tx0 = add i32 %ix, %tx
  %tx1 = add i32 %tx0, 1
  %txc0a = call i32 @llvm.smax.i32(i32 %tx0, i32 %cl_l)
  %txc0  = call i32 @llvm.smin.i32(i32 %txc0a, i32 %cl_r1)
  %txc1a = call i32 @llvm.smax.i32(i32 %tx1, i32 %cl_l)
  %txc1  = call i32 @llvm.smin.i32(i32 %txc1a, i32 %cl_r1)
  %txc0_64 = sext i32 %txc0 to i64
  %txc1_64 = sext i32 %txc1 to i64
  %tso0 = add i64 %tsro, %txc0_64
  %tso1 = add i64 %tsro, %txc1_64
  %tps0 = getelementptr inbounds i8, ptr %ref, i64 %tso0
  %tps1 = getelementptr inbounds i8, ptr %ref, i64 %tso1
  %tv0_8 = load i8, ptr %tps0, align 1
  %tv1_8 = load i8, ptr %tps1, align 1
  %tv0 = zext i8 %tv0_8 to i32
  %tv1 = zext i8 %tv1_8 to i32
  %td0 = sub i32 %tv1, %tv0
  %tm0 = mul i32 %mx, %td0
  %ts0 = shl i32 %tv0, 4
  %ts1 = add i32 %ts0, %tm0
  %ts16 = trunc i32 %ts1 to i16
  %tmi = add i32 %tmro, %tx
  %tmi64 = zext i32 %tmi to i64
  %pm = getelementptr inbounds [625 x i16], ptr %mid, i64 0, i64 %tmi64
  store i16 %ts16, ptr %pm, align 2
  %tx_n = add nuw nsw i32 %tx, 1
  %txc = icmp slt i32 %tx_n, %w
  br i1 %txc, label %b2_hx, label %b2_hye
b2_hye:
  %ty_n = add nuw nsw i32 %ty, 1
  br label %b2_hy

b2_vy_init:
  br label %b2_vy
b2_vy:
  %oy = phi i32 [ 0, %b2_vy_init ], [ %oy_n, %b2_vye ]
  %oyd = icmp sge i32 %oy, %h
  br i1 %oyd, label %exit, label %b2_vrow
b2_vrow:
  %om0 = mul i32 %oy, 24
  %oy1 = add i32 %oy, 1
  %om1 = mul i32 %oy1, 24
  %oy64 = zext i32 %oy to i64
  %odro = mul i64 %oy64, %ds64
  br label %b2_vx
b2_vx:
  %ox = phi i32 [ 0, %b2_vrow ], [ %ox_n, %b2_vx ]
  %oi0 = add i32 %om0, %ox
  %oi1 = add i32 %om1, %ox
  %oi0_64 = zext i32 %oi0 to i64
  %oi1_64 = zext i32 %oi1 to i64
  %pm0 = getelementptr inbounds [625 x i16], ptr %mid, i64 0, i64 %oi0_64
  %pm1 = getelementptr inbounds [625 x i16], ptr %mid, i64 0, i64 %oi1_64
  %mv0_16 = load i16, ptr %pm0, align 2
  %mv1_16 = load i16, ptr %pm1, align 2
  %mv0 = sext i16 %mv0_16 to i32
  %mv1 = sext i16 %mv1_16 to i32
  %md0 = sub i32 %mv1, %mv0
  %mm0 = mul i32 %my, %md0
  %ms0 = shl i32 %mv0, 4
  %ms1 = add i32 %ms0, %mm0
  %ms2 = add i32 %ms1, 128
  %ms3 = ashr i32 %ms2, 8
  %ms4 = call i32 @clamp_i32(i32 %ms3, i32 0, i32 255)
  %mo8 = trunc i32 %ms4 to i8
  %ox64 = zext i32 %ox to i64
  %odo = add i64 %odro, %ox64
  %opd = getelementptr inbounds i8, ptr %dst, i64 %odo
  store i8 %mo8, ptr %opd, align 1
  %ox_n = add nuw nsw i32 %ox, 1
  %oxc = icmp slt i32 %ox_n, %w
  br i1 %oxc, label %b2_vx, label %b2_vye
b2_vye:
  %oy_n = add nuw nsw i32 %oy, 1
  br label %b2_vy

exit:
  ret void
}


; Fast SIMD <4 x i8> 2x-vertically-subsampled SAD (exact dav2d sad_nxn: y += 2, p += 2*stride!)
define internal i32 @avm_sad_rect4_8bit(ptr %a, ptr %b, i32 %st, i32 %w, i32 %h) alwaysinline {
entry:
  %st64 = sext i32 %st to i64
  %st2  = shl i64 %st64, 1
  br label %yl
yl:
  %y = phi i32 [ 0, %entry ], [ %yn, %ye ]
  %acc_y = phi <4 x i32> [ zeroinitializer, %entry ], [ %acc_x, %ye ]
  %pa_r = phi ptr [ %a, %entry ], [ %pa_rn, %ye ]
  %pb_r = phi ptr [ %b, %entry ], [ %pb_rn, %ye ]
  %yd = icmp sge i32 %y, %h
  br i1 %yd, label %done, label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xl ]
  %acc_c = phi <4 x i32> [ %acc_y, %yl ], [ %acc_x, %xl ]
  %x64 = zext i32 %x to i64
  %pa = getelementptr inbounds i8, ptr %pa_r, i64 %x64
  %pb = getelementptr inbounds i8, ptr %pb_r, i64 %x64
  %va8 = load <4 x i8>, ptr %pa, align 1
  %vb8 = load <4 x i8>, ptr %pb, align 1
  %va = zext <4 x i8> %va8 to <4 x i32>
  %vb = zext <4 x i8> %vb8 to <4 x i32>
  %df = sub nsw <4 x i32> %va, %vb
  %ng = sub nsw <4 x i32> zeroinitializer, %df
  %lt = icmp slt <4 x i32> %df, zeroinitializer
  %ad = select <4 x i1> %lt, <4 x i32> %ng, <4 x i32> %df
  %acc_x = add <4 x i32> %acc_c, %ad
  %xn = add nuw nsw i32 %x, 4
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye
ye:
  %pa_rn = getelementptr inbounds i8, ptr %pa_r, i64 %st2
  %pb_rn = getelementptr inbounds i8, ptr %pb_r, i64 %st2
  %yn = add nuw nsw i32 %y, 2
  br label %yl
done:
  %e0 = extractelement <4 x i32> %acc_y, i64 0
  %e1 = extractelement <4 x i32> %acc_y, i64 1
  %e2 = extractelement <4 x i32> %acc_y, i64 2
  %e3 = extractelement <4 x i32> %acc_y, i64 3
  %s01 = add i32 %e0, %e1
  %s23 = add i32 %e2, %e3
  %sum = add i32 %s01, %s23
  ret i32 %sum
}

; Exact dav2d sad_refine_mv_c (mc_tmpl.c:1126-1165)
; Returns packed (dy << 16) | (dx & 0xffff), with dx, dy in [-2..+2].
define i32 @avm_v15_sad_refine_mv_8bit(ptr %p0, ptr %p1, i32 %st, i32 %w, i32 %h, i32 %is_implicit) {
entry:
  %sadw = add i32 %w, 4
  %sadh = add i32 %h, 4
  %area = mul i32 %sadw, %sadh
  %thr  = shl i32 %area, 1
  %st64 = sext i32 %st to i64
  %imp_b = icmp ne i32 %is_implicit, 0
  br i1 %imp_b, label %do_imp, label %loop_init

do_imp:
  %o2y = mul i64 %st64, 2
  %o2  = add i64 %o2y, 2
  %p0_c = getelementptr inbounds i8, ptr %p0, i64 %o2
  %p1_c = getelementptr inbounds i8, ptr %p1, i64 %o2
  %s0   = call i32 @avm_sad_rect4_8bit(ptr %p0_c, ptr %p1_c, i32 %st, i32 %sadw, i32 %sadh)
  %s0_7 = mul i32 %s0, 7
  %s0_r = add i32 %s0_7, 7
  %s0_b = lshr i32 %s0_r, 3
  %early = icmp ult i32 %s0_b, %thr
  br i1 %early, label %ret_zero, label %loop_init

ret_zero:
  ret i32 0

loop_init:
  %bs_init = phi i32 [ -1, %entry ], [ %s0_b, %do_imp ]
  br label %yl

yl:
  %yo = phi i32 [ -2, %loop_init ], [ %yo_n, %ye ]
  %bs_y = phi i32 [ %bs_init, %loop_init ], [ %bs_x, %ye ]
  %bx_y = phi i32 [ 0, %loop_init ], [ %bx_x, %ye ]
  %by_y = phi i32 [ 0, %loop_init ], [ %by_x, %ye ]
  %yd = icmp sgt i32 %yo, 2
  br i1 %yd, label %done, label %xl_init

xl_init:
  %y0 = add i32 2, %yo
  %y1 = sub i32 2, %yo
  %y0_64 = sext i32 %y0 to i64
  %y1_64 = sext i32 %y1 to i64
  %r0 = mul i64 %y0_64, %st64
  %r1 = mul i64 %y1_64, %st64
  br label %xl

xl:
  %xo = phi i32 [ -2, %xl_init ], [ %xo_n, %x_next ]
  %bs_c = phi i32 [ %bs_y, %xl_init ], [ %bs_x, %x_next ]
  %bx_c = phi i32 [ %bx_y, %xl_init ], [ %bx_x, %x_next ]
  %by_c = phi i32 [ %by_y, %xl_init ], [ %by_x, %x_next ]
  %is_z0 = or i32 %xo, %yo
  %skip0 = icmp eq i32 %is_z0, 0
  br i1 %skip0, label %x_next, label %x_eval

x_eval:
  %x0 = add i32 2, %xo
  %x1 = sub i32 2, %xo
  %x0_64 = sext i32 %x0 to i64
  %x1_64 = sext i32 %x1 to i64
  %o0 = add i64 %r0, %x0_64
  %o1 = add i64 %r1, %x1_64
  %q0 = getelementptr inbounds i8, ptr %p0, i64 %o0
  %q1 = getelementptr inbounds i8, ptr %p1, i64 %o1
  %sc = call i32 @avm_sad_rect4_8bit(ptr %q0, ptr %q1, i32 %st, i32 %sadw, i32 %sadh)
  %lt = icmp ult i32 %sc, %bs_c
  %bs_e = select i1 %lt, i32 %sc, i32 %bs_c
  %bx_e = select i1 %lt, i32 %xo, i32 %bx_c
  %by_e = select i1 %lt, i32 %yo, i32 %by_c
  br label %x_next

x_next:
  %bs_x = phi i32 [ %bs_c, %xl ], [ %bs_e, %x_eval ]
  %bx_x = phi i32 [ %bx_c, %xl ], [ %bx_e, %x_eval ]
  %by_x = phi i32 [ %by_c, %xl ], [ %by_e, %x_eval ]
  %xo_n = add nsw i32 %xo, 1
  %xc   = icmp sle i32 %xo_n, 2
  br i1 %xc, label %xl, label %ye

ye:
  %yo_n = add nsw i32 %yo, 1
  br label %yl

done:
  %dy_sh = shl i32 %by_y, 16
  %dx_m  = and i32 %bx_y, 65535
  %pk    = or i32 %dy_sh, %dx_m
  ret i32 %pk
}

; Exact AVM v15.0.0 RefineMV (DMVR) compound prediction for Y (+ optional U/V + optional rmv_grid)
; If dst_u == null, runs Y-only (fast encoder evaluation!).
; If rmv_grid != null, writes refined (mv0_pk, mv1_pk) into rmv_grid[(by8+y8)*iw8 + (bx8+x8)] (8 bytes per 8x8 cell).
define void @avm_v15_refine_mv_pred_8bit(
    ptr %ref0_y, ptr %ref1_y, i32 %ys, i32 %fw, i32 %fh,
    ptr %ref0_u, ptr %ref1_u, ptr %ref0_v, ptr %ref1_v, i32 %uvs,
    ptr %dst_y, i32 %dst_ys, ptr %dst_u, ptr %dst_v, i32 %dst_uvs,
    i32 %bx, i32 %by, i32 %bw, i32 %bh,
    i32 %mv0_r8, i32 %mv0_c8, i32 %mv1_r8, i32 %mv1_c8,
    i32 %is_implicit, ptr %rmv_grid, i32 %iw8) {
entry:
  %p0_b   = alloca [576 x i8], align 16
  %p1_b   = alloca [576 x i8], align 16
  %tmp0   = alloca [256 x i16], align 16
  %tmp1   = alloca [256 x i16], align 16
  %sw     = call i32 @llvm.smin.i32(i32 16, i32 %bw)
  %sh     = call i32 @llvm.smin.i32(i32 16, i32 %bh)
  %sw_p8  = add i32 %sw, 8
  %sh_p8  = add i32 %sh, 8
  %rem_w  = sub i32 %fw, %bx
  %rem_h  = sub i32 %fh, %by
  %w_lim  = call i32 @llvm.smin.i32(i32 %bw, i32 %rem_w)
  %h_lim  = call i32 @llvm.smin.i32(i32 %bh, i32 %rem_h)
  %fw_m1  = sub i32 %fw, 1
  %fh_m1  = sub i32 %fh, 1
  %cw     = lshr i32 %fw, 1
  %ch     = lshr i32 %fh, 1
  %cw_m1  = sub i32 %cw, 1
  %ch_m1  = sub i32 %ch, 1
  %csw    = lshr i32 %sw, 1
  %csh    = lshr i32 %sh, 1
  %sw_gt8 = icmp sgt i32 %sw, 8
  %sh_gt8 = icmp sgt i32 %sh, 8
  %hht    = select i1 %sw_gt8, i32 4, i32 2
  %hvt    = select i1 %sh_gt8, i32 4, i32 2
  %hht2   = shl i32 %hht, 1
  %hvt2   = shl i32 %hvt, 1
  %wsx0   = add i32 %csw, %hht2
  %wsx    = sub i32 %wsx0, 1
  %wsy0   = add i32 %csh, %hvt2
  %wsy    = sub i32 %wsy0, 1
  %do_uv  = icmp ne ptr %dst_u, null
  %do_rg  = icmp ne ptr %rmv_grid, null
  %ys64   = sext i32 %ys to i64
  %uvs64  = sext i32 %uvs to i64
  %dys64  = sext i32 %dst_ys to i64
  %duvs64 = sext i32 %dst_uvs to i64
  %iw8_64 = sext i32 %iw8 to i64
  %m0r_s3 = ashr i32 %mv0_r8, 3
  %m0c_s3 = ashr i32 %mv0_c8, 3
  %m1r_s3 = ashr i32 %mv1_r8, 3
  %m1c_s3 = ashr i32 %mv1_c8, 3
  %m0r_s4 = ashr i32 %mv0_r8, 4
  %m0c_s4 = ashr i32 %mv0_c8, 4
  %m1r_s4 = ashr i32 %mv1_r8, 4
  %m1c_s4 = ashr i32 %mv1_c8, 4
  %m0r_m32 = sub i32 %mv0_r8, 32
  %m0c_m32 = sub i32 %mv0_c8, 32
  %m1r_m32 = sub i32 %mv1_r8, 32
  %m1c_m32 = sub i32 %mv1_c8, 32
  br label %sy_l

sy_l:
  %y = phi i32 [ 0, %entry ], [ %y_n, %sy_e ]
  %yd = icmp sge i32 %y, %h_lim
  br i1 %yd, label %exit, label %sy_prep

sy_prep:
  %by_y = add i32 %by, %y
  %t0_0 = add i32 %by_y, %m0r_s3
  %t0   = sub i32 %t0_0, 3
  %t1_0 = add i32 %by_y, %m1r_s3
  %t1   = sub i32 %t1_0, 3
  %cl_t0a = call i32 @llvm.smax.i32(i32 %t0, i32 0)
  %cl_t0  = call i32 @llvm.smin.i32(i32 %cl_t0a, i32 %fh_m1)
  %b0_0   = add i32 %t0, %sh
  %b0_1   = add i32 %b0_0, 7
  %cl_b0a = call i32 @llvm.smax.i32(i32 %b0_1, i32 1)
  %cl_b0  = call i32 @llvm.smin.i32(i32 %cl_b0a, i32 %fh)
  %cl_t1a = call i32 @llvm.smax.i32(i32 %t1, i32 0)
  %cl_t1  = call i32 @llvm.smin.i32(i32 %cl_t1a, i32 %fh_m1)
  %b1_0   = add i32 %t1, %sh
  %b1_1   = add i32 %b1_0, 7
  %cl_b1a = call i32 @llvm.smax.i32(i32 %b1_1, i32 1)
  %cl_b1  = call i32 @llvm.smin.i32(i32 %cl_b1a, i32 %fh)
  %wh0_y  = sub i32 %cl_b0, %cl_t0
  %wh1_y  = sub i32 %cl_b1, %cl_t1
  %y64    = zext i32 %y to i64
  %dy_ro  = mul i64 %y64, %dys64
  br label %sx_l

sx_l:
  %x = phi i32 [ 0, %sy_prep ], [ %x_n, %sx_e ]
  %xd = icmp sge i32 %x, %w_lim
  br i1 %xd, label %sy_e, label %sx_do

sx_do:
  %bx_x = add i32 %bx, %x
  %l0_0 = add i32 %bx_x, %m0c_s3
  %l0   = sub i32 %l0_0, 3
  %l1_0 = add i32 %bx_x, %m1c_s3
  %l1   = sub i32 %l1_0, 3
  %cl_l0a = call i32 @llvm.smax.i32(i32 %l0, i32 0)
  %cl_l0  = call i32 @llvm.smin.i32(i32 %cl_l0a, i32 %fw_m1)
  %r0_0   = add i32 %l0, %sw
  %r0_1   = add i32 %r0_0, 7
  %cl_r0a = call i32 @llvm.smax.i32(i32 %r0_1, i32 1)
  %cl_r0  = call i32 @llvm.smin.i32(i32 %cl_r0a, i32 %fw)
  %cl_l1a = call i32 @llvm.smax.i32(i32 %l1, i32 0)
  %cl_l1  = call i32 @llvm.smin.i32(i32 %cl_l1a, i32 %fw_m1)
  %r1_0   = add i32 %l1, %sw
  %r1_1   = add i32 %r1_0, 7
  %cl_r1a = call i32 @llvm.smax.i32(i32 %r1_1, i32 1)
  %cl_r1  = call i32 @llvm.smin.i32(i32 %cl_r1a, i32 %fw)

  ; 1. Bilinear (sw+8)x(sh+8) patches at mv - (32, 32) clamped to [cl_l, cl_r) x [cl_t, cl_b)
  call void @avm_v15_mc_bilin_win_8bit(ptr %ref0_y, i32 %ys, i32 %cl_l0, i32 %cl_r0, i32 %cl_t0, i32 %cl_b0, ptr %p0_b, i32 24, i32 %sw_p8, i32 %sh_p8, i32 %bx_x, i32 %by_y, i32 %m0r_m32, i32 %m0c_m32)
  call void @avm_v15_mc_bilin_win_8bit(ptr %ref1_y, i32 %ys, i32 %cl_l1, i32 %cl_r1, i32 %cl_t1, i32 %cl_b1, ptr %p1_b, i32 24, i32 %sw_p8, i32 %sh_p8, i32 %bx_x, i32 %by_y, i32 %m1r_m32, i32 %m1c_m32)

  ; 2. Exact AV2 SAD refinement over [-2..+2] x [-2..+2]
  %pk_d = call i32 @avm_v15_sad_refine_mv_8bit(ptr %p0_b, ptr %p1_b, i32 24, i32 %sw, i32 %sh, i32 %is_implicit)
  %dy_d = ashr i32 %pk_d, 16
  %dx_0 = shl i32 %pk_d, 16
  %dx_d = ashr i32 %dx_0, 16
  %dy8  = shl i32 %dy_d, 3
  %dx8  = shl i32 %dx_d, 3
  %rm0_r8 = add i32 %mv0_r8, %dy8
  %rm0_c8 = add i32 %mv0_c8, %dx8
  %rm1_r8 = sub i32 %mv1_r8, %dy8
  %rm1_c8 = sub i32 %mv1_c8, %dx8

  ; 3. Window-clamped 8-tap SHARP compound luma MC via shifted ref pointers
  %ww0_y  = sub i32 %cl_r0, %cl_l0
  %ww1_y  = sub i32 %cl_r1, %cl_l1
  %t0_64  = sext i32 %cl_t0 to i64
  %l0_64  = sext i32 %cl_l0 to i64
  %ro0_y0 = mul i64 %t0_64, %ys64
  %ro0_y  = add i64 %ro0_y0, %l0_64
  %wref0  = getelementptr inbounds i8, ptr %ref0_y, i64 %ro0_y
  %t1_64  = sext i32 %cl_t1 to i64
  %l1_64  = sext i32 %cl_l1 to i64
  %ro1_y0 = mul i64 %t1_64, %ys64
  %ro1_y  = add i64 %ro1_y0, %l1_64
  %wref1  = getelementptr inbounds i8, ptr %ref1_y, i64 %ro1_y
  %wbx0_y = sub i32 %bx_x, %cl_l0
  %wby0_y = sub i32 %by_y, %cl_t0
  %wbx1_y = sub i32 %bx_x, %cl_l1
  %wby1_y = sub i32 %by_y, %cl_t1
  %rm0_r16 = shl i32 %rm0_r8, 1
  %rm0_c16 = shl i32 %rm0_c8, 1
  %rm1_r16 = shl i32 %rm1_r8, 1
  %rm1_c16 = shl i32 %rm1_c8, 1
  call void @avm_v15_mc_prep_16bit(ptr %wref0, i32 %ys, i32 %ww0_y, i32 %wh0_y, ptr %tmp0, i32 %sw, i32 %sh, i32 %wbx0_y, i32 %wby0_y, i32 %rm0_r16, i32 %rm0_c16, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %wref1, i32 %ys, i32 %ww1_y, i32 %wh1_y, ptr %tmp1, i32 %sw, i32 %sh, i32 %wbx1_y, i32 %wby1_y, i32 %rm1_r16, i32 %rm1_c16, i32 2)
  %x64    = zext i32 %x to i64
  %dy_o   = add i64 %dy_ro, %x64
  %pdy    = getelementptr inbounds i8, ptr %dst_y, i64 %dy_o
  call void @avm_v15_avg_prep_8bit(ptr %pdy, i32 %dst_ys, ptr %tmp0, ptr %tmp1, i32 %sw, i32 %sh)

  ; 4. Optional temporal MFMV rmv_grid write (per 8x8 cell in sw x sh subblock)
  br i1 %do_rg, label %rg_wr, label %chk_uv
rg_wr:
  %r0_lo = and i32 %rm0_r8, 65535
  %c0_hi = shl i32 %rm0_c8, 16
  %pk0_r = or i32 %r0_lo, %c0_hi
  %r1_lo = and i32 %rm1_r8, 65535
  %c1_hi = shl i32 %rm1_c8, 16
  %pk1_r = or i32 %r1_lo, %c1_hi
  %pk0_64 = zext i32 %pk0_r to i64
  %pk1_64 = zext i32 %pk1_r to i64
  %pk1_sh = shl i64 %pk1_64, 32
  %pk_both = or i64 %pk0_64, %pk1_sh
  %rg_x0 = lshr i32 %bx_x, 3
  %rg_y0 = lshr i32 %by_y, 3
  %rg_w8 = lshr i32 %sw, 3
  %rg_h8 = lshr i32 %sh, 3
  br label %rg_yl
rg_yl:
  %ry8 = phi i32 [ 0, %rg_wr ], [ %ry8_n, %rg_ye ]
  %ry8_d = icmp sge i32 %ry8, %rg_h8
  br i1 %ry8_d, label %chk_uv, label %rg_xl
rg_xl:
  %rx8 = phi i32 [ 0, %rg_yl ], [ %rx8_n, %rg_xl ]
  %gy8 = add i32 %rg_y0, %ry8
  %gx8 = add i32 %rg_x0, %rx8
  %gy64 = sext i32 %gy8 to i64
  %gx64 = sext i32 %gx8 to i64
  %gro  = mul i64 %gy64, %iw8_64
  %go   = add i64 %gro, %gx64
  %prg  = getelementptr inbounds i64, ptr %rmv_grid, i64 %go
  store i64 %pk_both, ptr %prg, align 8
  %rx8_n = add nuw nsw i32 %rx8, 1
  %rx8_c = icmp slt i32 %rx8_n, %rg_w8
  br i1 %rx8_c, label %rg_xl, label %rg_ye
rg_ye:
  %ry8_n = add nuw nsw i32 %ry8, 1
  br label %rg_yl

chk_uv:
  br i1 %do_uv, label %uv_do, label %sx_e

uv_do:
  ; Exact dav2d rmv_uvpred (4:2:0): window [cl_lc, cl_rc) x [cl_tc, cl_bc) + 8-tap SHARP compound MC!
  %cbx_x = lshr i32 %bx_x, 1
  %cby_y = lshr i32 %by_y, 1
  %wx_0  = add i32 %cbx_x, 1
  %wx_c  = sub i32 %wx_0, %hht
  %wy_0  = add i32 %cby_y, 1
  %wy_c  = sub i32 %wy_0, %hvt
  %cl0_0 = add i32 %wx_c, %m0c_s4
  %ct0_0 = add i32 %wy_c, %m0r_s4
  %cl1_0 = add i32 %wx_c, %m1c_s4
  %ct1_0 = add i32 %wy_c, %m1r_s4
  %clc0a = call i32 @llvm.smax.i32(i32 %cl0_0, i32 0)
  %clc0  = call i32 @llvm.smin.i32(i32 %clc0a, i32 %cw_m1)
  %crc0_0 = add i32 %cl0_0, %wsx
  %crc0a = call i32 @llvm.smax.i32(i32 %crc0_0, i32 1)
  %crc0  = call i32 @llvm.smin.i32(i32 %crc0a, i32 %cw)
  %ctc0a = call i32 @llvm.smax.i32(i32 %ct0_0, i32 0)
  %ctc0  = call i32 @llvm.smin.i32(i32 %ctc0a, i32 %ch_m1)
  %cbc0_0 = add i32 %ct0_0, %wsy
  %cbc0a = call i32 @llvm.smax.i32(i32 %cbc0_0, i32 1)
  %cbc0  = call i32 @llvm.smin.i32(i32 %cbc0a, i32 %ch)
  %clc1a = call i32 @llvm.smax.i32(i32 %cl1_0, i32 0)
  %clc1  = call i32 @llvm.smin.i32(i32 %clc1a, i32 %cw_m1)
  %crc1_0 = add i32 %cl1_0, %wsx
  %crc1a = call i32 @llvm.smax.i32(i32 %crc1_0, i32 1)
  %crc1  = call i32 @llvm.smin.i32(i32 %crc1a, i32 %cw)
  %ctc1a = call i32 @llvm.smax.i32(i32 %ct1_0, i32 0)
  %ctc1  = call i32 @llvm.smin.i32(i32 %ctc1a, i32 %ch_m1)
  %cbc1_0 = add i32 %ct1_0, %wsy
  %cbc1a = call i32 @llvm.smax.i32(i32 %cbc1_0, i32 1)
  %cbc1  = call i32 @llvm.smin.i32(i32 %cbc1a, i32 %ch)
  %ww0_c = sub i32 %crc0, %clc0
  %wh0_c = sub i32 %cbc0, %ctc0
  %ww1_c = sub i32 %crc1, %clc1
  %wh1_c = sub i32 %cbc1, %ctc1
  %ctc0_64 = sext i32 %ctc0 to i64
  %clc0_64 = sext i32 %clc0 to i64
  %cro0_0  = mul i64 %ctc0_64, %uvs64
  %cro0    = add i64 %cro0_0, %clc0_64
  %ctc1_64 = sext i32 %ctc1 to i64
  %clc1_64 = sext i32 %clc1 to i64
  %cro1_0  = mul i64 %ctc1_64, %uvs64
  %cro1    = add i64 %cro1_0, %clc1_64
  %wru0 = getelementptr inbounds i8, ptr %ref0_u, i64 %cro0
  %wru1 = getelementptr inbounds i8, ptr %ref1_u, i64 %cro1
  %wrv0 = getelementptr inbounds i8, ptr %ref0_v, i64 %cro0
  %wrv1 = getelementptr inbounds i8, ptr %ref1_v, i64 %cro1
  %wbx0_c = sub i32 %cbx_x, %clc0
  %wby0_c = sub i32 %cby_y, %ctc0
  %wbx1_c = sub i32 %cbx_x, %clc1
  %wby1_c = sub i32 %cby_y, %ctc1
  %cy_loc = lshr i32 %y, 1
  %cx_loc = lshr i32 %x, 1
  %cyl64  = zext i32 %cy_loc to i64
  %cxl64  = zext i32 %cx_loc to i64
  %duv_r  = mul i64 %cyl64, %duvs64
  %duv_o  = add i64 %duv_r, %cxl64
  %pdu    = getelementptr inbounds i8, ptr %dst_u, i64 %duv_o
  %pdv    = getelementptr inbounds i8, ptr %dst_v, i64 %duv_o
  call void @avm_v15_mc_prep_16bit(ptr %wru0, i32 %uvs, i32 %ww0_c, i32 %wh0_c, ptr %tmp0, i32 %csw, i32 %csh, i32 %wbx0_c, i32 %wby0_c, i32 %rm0_r8, i32 %rm0_c8, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %wru1, i32 %uvs, i32 %ww1_c, i32 %wh1_c, ptr %tmp1, i32 %csw, i32 %csh, i32 %wbx1_c, i32 %wby1_c, i32 %rm1_r8, i32 %rm1_c8, i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %pdu, i32 %dst_uvs, ptr %tmp0, ptr %tmp1, i32 %csw, i32 %csh)
  call void @avm_v15_mc_prep_16bit(ptr %wrv0, i32 %uvs, i32 %ww0_c, i32 %wh0_c, ptr %tmp0, i32 %csw, i32 %csh, i32 %wbx0_c, i32 %wby0_c, i32 %rm0_r8, i32 %rm0_c8, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %wrv1, i32 %uvs, i32 %ww1_c, i32 %wh1_c, ptr %tmp1, i32 %csw, i32 %csh, i32 %wbx1_c, i32 %wby1_c, i32 %rm1_r8, i32 %rm1_c8, i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %pdv, i32 %dst_uvs, ptr %tmp0, ptr %tmp1, i32 %csw, i32 %csh)
  br label %sx_e

sx_e:
  %x_n = add nuw nsw i32 %x, %sw
  br label %sx_l

sy_e:
  %y_n = add nuw nsw i32 %y, %sh
  br label %sy_l

exit:
  ret void
}


; ============================================================================
; AV2 Normative OPFL (Optical Flow 1/16-pel Sub-block MV Refinement)
; Exact dav2d opfl_refine_mv_c + opfl_mv_adj + opfl_pred + rmv_uvpred (8-bit)
; Zero-libc, portable pure LLVM 23 IR (ARM64, x86_64, WASM32).
; ============================================================================

; Exact dav2d opfl_refine_mv_c (mc_tmpl.c:1167-1251) for a single stripe w in {8,16}, h in {8,16}, bs in {4,8}
; SIMD <8 x i16> / <8 x i32> / <4 x i32> vectorized (bit-exact with scalar reference, portable ARM64/x86_64/WASM)
define internal void @avm_v15_opfl_refine_mv(
    ptr %out, ptr %p0, ptr %p1, i32 %st, i32 %w, i32 %h, i32 %bs, i32 %d0_w, i32 %d1_w) {
entry:
  %tmp0 = alloca [256 x i16], align 16
  %tmp1 = alloca [256 x i16], align 16
  %gx0  = alloca [256 x i16], align 16
  %gy0  = alloca [256 x i16], align 16
  %hpad = alloca [24 x i16], align 16
  %st64 = sext i32 %st to i64
  %hm1  = sub i32 %h, 1
  %bs2  = mul i32 %bs, %bs
  %w16  = icmp eq i32 %w, 16
  ; Splat d0_w, d1_w to <8 x i16> (|d0_w|, |d1_w| <= 2 -> exact in i16)
  %d0_16 = trunc i32 %d0_w to i16
  %d1_16 = trunc i32 %d1_w to i16
  %d0_i0 = insertelement <8 x i16> poison, i16 %d0_16, i32 0
  %vd0   = shufflevector <8 x i16> %d0_i0, <8 x i16> poison, <8 x i32> zeroinitializer
  %d1_i0 = insertelement <8 x i16> poison, i16 %d1_16, i32 0
  %vd1   = shufflevector <8 x i16> %d1_i0, <8 x i16> poison, <8 x i32> zeroinitializer
  br label %p1_yl

; Pass 1: tmp0 = d0_w * p0 + d1_w * p1, tmp1 = p0 - p1 (8 pixels/step SIMD)
p1_yl:
  %y1 = phi i32 [ 0, %entry ], [ %y1_n, %p1_ye ]
  %y1_d = icmp sge i32 %y1, %h
  br i1 %y1_d, label %p2_init, label %p1_yr
p1_yr:
  %y1_64 = zext i32 %y1 to i64
  %sro   = mul i64 %y1_64, %st64
  %tro   = shl i64 %y1_64, 4
  %q0_0  = getelementptr inbounds i8, ptr %p0, i64 %sro
  %q1_0  = getelementptr inbounds i8, ptr %p1, i64 %sro
  %b0_0  = load <8 x i8>, ptr %q0_0, align 1
  %b1_0  = load <8 x i8>, ptr %q1_0, align 1
  %v0_0  = zext <8 x i8> %b0_0 to <8 x i16>
  %v1_0  = zext <8 x i8> %b1_0 to <8 x i16>
  %m0_0  = mul nsw <8 x i16> %vd0, %v0_0
  %m1_0  = mul nsw <8 x i16> %vd1, %v1_0
  %t0_0  = add nsw <8 x i16> %m0_0, %m1_0
  %t1_0  = sub nsw <8 x i16> %v0_0, %v1_0
  %pt0_0 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %tro
  %pt1_0 = getelementptr inbounds [256 x i16], ptr %tmp1, i64 0, i64 %tro
  store <8 x i16> %t0_0, ptr %pt0_0, align 16
  store <8 x i16> %t1_0, ptr %pt1_0, align 16
  br i1 %w16, label %p1_hi, label %p1_ye
p1_hi:
  %sro8  = add i64 %sro, 8
  %tro8  = add i64 %tro, 8
  %q0_1  = getelementptr inbounds i8, ptr %p0, i64 %sro8
  %q1_1  = getelementptr inbounds i8, ptr %p1, i64 %sro8
  %b0_1  = load <8 x i8>, ptr %q0_1, align 1
  %b1_1  = load <8 x i8>, ptr %q1_1, align 1
  %v0_1  = zext <8 x i8> %b0_1 to <8 x i16>
  %v1_1  = zext <8 x i8> %b1_1 to <8 x i16>
  %m0_1  = mul nsw <8 x i16> %vd0, %v0_1
  %m1_1  = mul nsw <8 x i16> %vd1, %v1_1
  %t0_1  = add nsw <8 x i16> %m0_1, %m1_1
  %t1_1  = sub nsw <8 x i16> %v0_1, %v1_1
  %pt0_1 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %tro8
  %pt1_1 = getelementptr inbounds [256 x i16], ptr %tmp1, i64 0, i64 %tro8
  store <8 x i16> %t0_1, ptr %pt0_1, align 16
  store <8 x i16> %t1_1, ptr %pt1_1, align 16
  br label %p1_ye
p1_ye:
  %y1_n  = add nuw nsw i32 %y1, 1
  br label %p1_yl

; Pass 2: 4-tap subpel gradient gx0, gy0 (8 pixels/step SIMD, zero inner clamping branches)
p2_init:
  %ex_lo_v = select i1 %w16, <8 x i32> <i32 2, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1>, <8 x i32> <i32 2, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 2>
  %hp_p0 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 0
  %hp_p1 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 1
  %hp_p2 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 2
  %hp_p3 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 3
  %hp_p4 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 4
  %hp_p8 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 8
  %hp_p9 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 9
  %hp_p10 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 10
  %hp_p11 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 11
  %hp_p12 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 12
  %hp_p18 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 18
  %hp_p19 = getelementptr inbounds [24 x i16], ptr %hpad, i64 0, i64 19
  br label %p2_yl
p2_yl:
  %y2 = phi i32 [ 0, %p2_init ], [ %y2_n, %p2_ye ]
  %y2_d = icmp sge i32 %y2, %h
  br i1 %y2_d, label %p3_init, label %p2_yr
p2_yr:
  %ym2_0 = sub i32 %y2, 2
  %ym1_0 = sub i32 %y2, 1
  %yp1_0 = add i32 %y2, 1
  %yp2_0 = add i32 %y2, 2
  %ym2   = call i32 @llvm.smax.i32(i32 0, i32 %ym2_0)
  %ym1   = call i32 @llvm.smax.i32(i32 0, i32 %ym1_0)
  %yp1   = call i32 @llvm.smin.i32(i32 %hm1, i32 %yp1_0)
  %yp2   = call i32 @llvm.smin.i32(i32 %hm1, i32 %yp2_0)
  %ey_hi = icmp sgt i32 %yp1_0, %hm1
  %ey_lo = icmp slt i32 %ym1_0, 0
  %ey_b  = or i1 %ey_hi, %ey_lo
  %ey_m  = select i1 %ey_b, i32 2, i32 1
  %ey_i0 = insertelement <8 x i32> poison, i32 %ey_m, i32 0
  %vey   = shufflevector <8 x i32> %ey_i0, <8 x i32> poison, <8 x i32> zeroinitializer
  %ym2_64 = zext i32 %ym2 to i64
  %ym1_64 = zext i32 %ym1 to i64
  %y2_64  = zext i32 %y2 to i64
  %yp1_64 = zext i32 %yp1 to i64
  %yp2_64 = zext i32 %yp2 to i64
  %r_ym2 = shl nuw nsw i64 %ym2_64, 4
  %r_ym1 = shl nuw nsw i64 %ym1_64, 4
  %r_y2  = shl nuw nsw i64 %y2_64, 4
  %r_yp1 = shl nuw nsw i64 %yp1_64, 4
  %r_yp2 = shl nuw nsw i64 %yp2_64, 4
  ; Load row y2 low 8 pixels and pad hpad[0..11] (or [0..19] for w=16)
  %pr_y2_0 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %r_y2
  %row_lo  = load <8 x i16>, ptr %pr_y2_0, align 16
  %e_first = extractelement <8 x i16> %row_lo, i32 0
  store i16 %e_first, ptr %hp_p0, align 2
  store i16 %e_first, ptr %hp_p1, align 2
  store <8 x i16> %row_lo, ptr %hp_p2, align 2
  br i1 %w16, label %p2_pad16, label %p2_pad8
p2_pad8:
  %e_last8 = extractelement <8 x i16> %row_lo, i32 7
  store i16 %e_last8, ptr %hp_p10, align 2
  store i16 %e_last8, ptr %hp_p11, align 2
  br label %p2_lo
p2_pad16:
  %r_y2_8  = add nuw nsw i64 %r_y2, 8
  %pr_y2_1 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %r_y2_8
  %row_hi  = load <8 x i16>, ptr %pr_y2_1, align 16
  store <8 x i16> %row_hi, ptr %hp_p10, align 2
  %e_last16 = extractelement <8 x i16> %row_hi, i32 7
  store i16 %e_last16, ptr %hp_p18, align 2
  store i16 %e_last16, ptr %hp_p19, align 2
  br label %p2_lo

p2_lo:
  ; gx0[y2][0..7]
  %h0_0 = load <8 x i16>, ptr %hp_p0, align 2
  %h1_0 = load <8 x i16>, ptr %hp_p1, align 2
  %h2_0 = load <8 x i16>, ptr %hp_p3, align 2
  %h3_0 = load <8 x i16>, ptr %hp_p4, align 2
  %hd1_0s = sub nsw <8 x i16> %h2_0, %h1_0
  %hd2_0s = sub nsw <8 x i16> %h3_0, %h0_0
  %hd1_0  = sext <8 x i16> %hd1_0s to <8 x i32>
  %hd2_0  = sext <8 x i16> %hd2_0s to <8 x i32>
  %hma_0  = mul nsw <8 x i32> %hd1_0, <i32 42, i32 42, i32 42, i32 42, i32 42, i32 42, i32 42, i32 42>
  %hmb_0  = mul nsw <8 x i32> %hd2_0, <i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5>
  %hsm_0  = add nsw <8 x i32> %hma_0, %hmb_0
  %gxr_0  = mul nsw <8 x i32> %hsm_0, %ex_lo_v
  %gxg_0  = icmp sgt <8 x i32> %gxr_0, zeroinitializer
  %gxb_0  = zext <8 x i1> %gxg_0 to <8 x i32>
  %gx0_0  = add nsw <8 x i32> %gxr_0, <i32 63, i32 63, i32 63, i32 63, i32 63, i32 63, i32 63, i32 63>
  %gx1_0  = add nsw <8 x i32> %gx0_0, %gxb_0
  %gxs_0  = ashr <8 x i32> %gx1_0, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %gxt_0  = trunc <8 x i32> %gxs_0 to <8 x i16>
  %pgx_0  = getelementptr inbounds [256 x i16], ptr %gx0, i64 0, i64 %r_y2
  store <8 x i16> %gxt_0, ptr %pgx_0, align 16
  ; gy0[y2][0..7]
  %vp0p_0 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %r_ym2
  %vp1p_0 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %r_ym1
  %vp2p_0 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %r_yp1
  %vp3p_0 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %r_yp2
  %v0_y0  = load <8 x i16>, ptr %vp0p_0, align 16
  %v1_y0  = load <8 x i16>, ptr %vp1p_0, align 16
  %v2_y0  = load <8 x i16>, ptr %vp2p_0, align 16
  %v3_y0  = load <8 x i16>, ptr %vp3p_0, align 16
  %vd1_0s = sub nsw <8 x i16> %v2_y0, %v1_y0
  %vd2_0s = sub nsw <8 x i16> %v3_y0, %v0_y0
  %vd1_0  = sext <8 x i16> %vd1_0s to <8 x i32>
  %vd2_0  = sext <8 x i16> %vd2_0s to <8 x i32>
  %vma_0  = mul nsw <8 x i32> %vd1_0, <i32 42, i32 42, i32 42, i32 42, i32 42, i32 42, i32 42, i32 42>
  %vmb_0  = mul nsw <8 x i32> %vd2_0, <i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5>
  %vsm_0  = add nsw <8 x i32> %vma_0, %vmb_0
  %gyr_0  = mul nsw <8 x i32> %vsm_0, %vey
  %gyg_0  = icmp sgt <8 x i32> %gyr_0, zeroinitializer
  %gyb_0  = zext <8 x i1> %gyg_0 to <8 x i32>
  %gy0_0  = add nsw <8 x i32> %gyr_0, <i32 63, i32 63, i32 63, i32 63, i32 63, i32 63, i32 63, i32 63>
  %gy1_0  = add nsw <8 x i32> %gy0_0, %gyb_0
  %gys_0  = ashr <8 x i32> %gy1_0, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %gyt_0  = trunc <8 x i32> %gys_0 to <8 x i16>
  %pgy_0  = getelementptr inbounds [256 x i16], ptr %gy0, i64 0, i64 %r_y2
  store <8 x i16> %gyt_0, ptr %pgy_0, align 16
  br i1 %w16, label %p2_hi, label %p2_ye

p2_hi:
  ; gx0[y2][8..15]
  %h0_1 = load <8 x i16>, ptr %hp_p8, align 2
  %h1_1 = load <8 x i16>, ptr %hp_p9, align 2
  %h2_1 = load <8 x i16>, ptr %hp_p11, align 2
  %h3_1 = load <8 x i16>, ptr %hp_p12, align 2
  %hd1_1s = sub nsw <8 x i16> %h2_1, %h1_1
  %hd2_1s = sub nsw <8 x i16> %h3_1, %h0_1
  %hd1_1  = sext <8 x i16> %hd1_1s to <8 x i32>
  %hd2_1  = sext <8 x i16> %hd2_1s to <8 x i32>
  %hma_1  = mul nsw <8 x i32> %hd1_1, <i32 42, i32 42, i32 42, i32 42, i32 42, i32 42, i32 42, i32 42>
  %hmb_1  = mul nsw <8 x i32> %hd2_1, <i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5>
  %hsm_1  = add nsw <8 x i32> %hma_1, %hmb_1
  %gxr_1  = mul nsw <8 x i32> %hsm_1, <i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 2>
  %gxg_1  = icmp sgt <8 x i32> %gxr_1, zeroinitializer
  %gxb_1  = zext <8 x i1> %gxg_1 to <8 x i32>
  %gx0_1  = add nsw <8 x i32> %gxr_1, <i32 63, i32 63, i32 63, i32 63, i32 63, i32 63, i32 63, i32 63>
  %gx1_1  = add nsw <8 x i32> %gx0_1, %gxb_1
  %gxs_1  = ashr <8 x i32> %gx1_1, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %gxt_1  = trunc <8 x i32> %gxs_1 to <8 x i16>
  %ry2_8  = add nuw nsw i64 %r_y2, 8
  %pgx_1  = getelementptr inbounds [256 x i16], ptr %gx0, i64 0, i64 %ry2_8
  store <8 x i16> %gxt_1, ptr %pgx_1, align 16
  ; gy0[y2][8..15]
  %rym2_8 = add nuw nsw i64 %r_ym2, 8
  %rym1_8 = add nuw nsw i64 %r_ym1, 8
  %ryp1_8 = add nuw nsw i64 %r_yp1, 8
  %ryp2_8 = add nuw nsw i64 %r_yp2, 8
  %vp0p_1 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %rym2_8
  %vp1p_1 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %rym1_8
  %vp2p_1 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %ryp1_8
  %vp3p_1 = getelementptr inbounds [256 x i16], ptr %tmp0, i64 0, i64 %ryp2_8
  %v0_y1  = load <8 x i16>, ptr %vp0p_1, align 16
  %v1_y1  = load <8 x i16>, ptr %vp1p_1, align 16
  %v2_y1  = load <8 x i16>, ptr %vp2p_1, align 16
  %v3_y1  = load <8 x i16>, ptr %vp3p_1, align 16
  %vd1_1s = sub nsw <8 x i16> %v2_y1, %v1_y1
  %vd2_1s = sub nsw <8 x i16> %v3_y1, %v0_y1
  %vd1_1  = sext <8 x i16> %vd1_1s to <8 x i32>
  %vd2_1  = sext <8 x i16> %vd2_1s to <8 x i32>
  %vma_1  = mul nsw <8 x i32> %vd1_1, <i32 42, i32 42, i32 42, i32 42, i32 42, i32 42, i32 42, i32 42>
  %vmb_1  = mul nsw <8 x i32> %vd2_1, <i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5, i32 -5>
  %vsm_1  = add nsw <8 x i32> %vma_1, %vmb_1
  %gyr_1  = mul nsw <8 x i32> %vsm_1, %vey
  %gyg_1  = icmp sgt <8 x i32> %gyr_1, zeroinitializer
  %gyb_1  = zext <8 x i1> %gyg_1 to <8 x i32>
  %gy0_1  = add nsw <8 x i32> %gyr_1, <i32 63, i32 63, i32 63, i32 63, i32 63, i32 63, i32 63, i32 63>
  %gy1_1  = add nsw <8 x i32> %gy0_1, %gyb_1
  %gys_1  = ashr <8 x i32> %gy1_1, <i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7, i32 7>
  %gyt_1  = trunc <8 x i32> %gys_1 to <8 x i16>
  %pgy_1  = getelementptr inbounds [256 x i16], ptr %gy0, i64 0, i64 %ry2_8
  store <8 x i16> %gyt_1, ptr %pgy_1, align 16
  br label %p2_ye

p2_ye:
  %y2_n   = add nuw nsw i32 %y2, 1
  br label %p2_yl

; Pass 3: accumulate bs x bs regression data -> out[idx*5 + 0..4] (SIMD <8 x i32> for bs=8, <4 x i32> for bs=4)
p3_init:
  %is_bs8 = icmp eq i32 %bs, 8
  br label %p3_by
p3_by:
  %by3 = phi i32 [ 0, %p3_init ], [ %by3_n, %p3_bye ]
  %oi_y = phi i32 [ 0, %p3_init ], [ %oi_x, %p3_bye ]
  %by3_d = icmp sge i32 %by3, %h
  br i1 %by3_d, label %exit, label %p3_bx
p3_bx:
  %bx3 = phi i32 [ 0, %p3_by ], [ %bx3_n, %p3_bxe ]
  %oi_c = phi i32 [ %oi_y, %p3_by ], [ %oi_n, %p3_bxe ]
  %bx3_d = icmp sge i32 %bx3, %w
  br i1 %bx3_d, label %p3_bye, label %p3_sub_init
p3_sub_init:
  %py_end = add i32 %by3, %bs
  %bx3_64 = zext i32 %bx3 to i64
  br i1 %is_bs8, label %p3_8_py, label %p3_4_py

p3_8_py:
  %py8   = phi i32 [ %by3, %p3_sub_init ], [ %py8_n, %p3_8_py ]
  %vsu2  = phi <8 x i32> [ zeroinitializer, %p3_sub_init ], [ %vsu2_n, %p3_8_py ]
  %vsuv  = phi <8 x i32> [ zeroinitializer, %p3_sub_init ], [ %vsuv_n, %p3_8_py ]
  %vsv2  = phi <8 x i32> [ zeroinitializer, %p3_sub_init ], [ %vsv2_n, %p3_8_py ]
  %vsuw  = phi <8 x i32> [ zeroinitializer, %p3_sub_init ], [ %vsuw_n, %p3_8_py ]
  %vsvw  = phi <8 x i32> [ zeroinitializer, %p3_sub_init ], [ %vsvw_n, %p3_8_py ]
  %py8_6 = zext i32 %py8 to i64
  %si8_r = shl nuw nsw i64 %py8_6, 4
  %si8   = add nuw nsw i64 %si8_r, %bx3_64
  %pu8   = getelementptr inbounds [256 x i16], ptr %gx0, i64 0, i64 %si8
  %pv8   = getelementptr inbounds [256 x i16], ptr %gy0, i64 0, i64 %si8
  %pw8   = getelementptr inbounds [256 x i16], ptr %tmp1, i64 0, i64 %si8
  %u8_16 = load <8 x i16>, ptr %pu8, align 16
  %v8_16 = load <8 x i16>, ptr %pv8, align 16
  %w8_16 = load <8 x i16>, ptr %pw8, align 16
  %u8    = sext <8 x i16> %u8_16 to <8 x i32>
  %v8    = sext <8 x i16> %v8_16 to <8 x i32>
  %w8    = sext <8 x i16> %w8_16 to <8 x i32>
  %uu8   = mul nsw <8 x i32> %u8, %u8
  %uv8   = mul nsw <8 x i32> %u8, %v8
  %vv8   = mul nsw <8 x i32> %v8, %v8
  %uw8   = mul nsw <8 x i32> %u8, %w8
  %vw8   = mul nsw <8 x i32> %v8, %w8
  %vsu2_n = add <8 x i32> %vsu2, %uu8
  %vsuv_n = add <8 x i32> %vsuv, %uv8
  %vsv2_n = add <8 x i32> %vsv2, %vv8
  %vsuw_n = add <8 x i32> %vsuw, %uw8
  %vsvw_n = add <8 x i32> %vsvw, %vw8
  %py8_n = add nuw nsw i32 %py8, 1
  %py8_c = icmp slt i32 %py8_n, %py_end
  br i1 %py8_c, label %p3_8_py, label %p3_8_red
p3_8_red:
  %r8_u20 = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %vsu2_n)
  %r8_u2  = add i32 %r8_u20, %bs2
  %r8_uv  = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %vsuv_n)
  %r8_v20 = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %vsv2_n)
  %r8_v2  = add i32 %r8_v20, %bs2
  %r8_uw  = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %vsuw_n)
  %r8_vw  = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %vsvw_n)
  br label %p3_store

p3_4_py:
  %py4   = phi i32 [ %by3, %p3_sub_init ], [ %py4_n, %p3_4_py ]
  %fsu2  = phi <4 x i32> [ zeroinitializer, %p3_sub_init ], [ %fsu2_n, %p3_4_py ]
  %fsuv  = phi <4 x i32> [ zeroinitializer, %p3_sub_init ], [ %fsuv_n, %p3_4_py ]
  %fsv2  = phi <4 x i32> [ zeroinitializer, %p3_sub_init ], [ %fsv2_n, %p3_4_py ]
  %fsuw  = phi <4 x i32> [ zeroinitializer, %p3_sub_init ], [ %fsuw_n, %p3_4_py ]
  %fsvw  = phi <4 x i32> [ zeroinitializer, %p3_sub_init ], [ %fsvw_n, %p3_4_py ]
  %py4_6 = zext i32 %py4 to i64
  %si4_r = shl nuw nsw i64 %py4_6, 4
  %si4   = add nuw nsw i64 %si4_r, %bx3_64
  %pu4   = getelementptr inbounds [256 x i16], ptr %gx0, i64 0, i64 %si4
  %pv4   = getelementptr inbounds [256 x i16], ptr %gy0, i64 0, i64 %si4
  %pw4   = getelementptr inbounds [256 x i16], ptr %tmp1, i64 0, i64 %si4
  %u4_16 = load <4 x i16>, ptr %pu4, align 8
  %v4_16 = load <4 x i16>, ptr %pv4, align 8
  %w4_16 = load <4 x i16>, ptr %pw4, align 8
  %u4    = sext <4 x i16> %u4_16 to <4 x i32>
  %v4    = sext <4 x i16> %v4_16 to <4 x i32>
  %w4    = sext <4 x i16> %w4_16 to <4 x i32>
  %uu4   = mul nsw <4 x i32> %u4, %u4
  %uv4   = mul nsw <4 x i32> %u4, %v4
  %vv4   = mul nsw <4 x i32> %v4, %v4
  %uw4   = mul nsw <4 x i32> %u4, %w4
  %vw4   = mul nsw <4 x i32> %v4, %w4
  %fsu2_n = add <4 x i32> %fsu2, %uu4
  %fsuv_n = add <4 x i32> %fsuv, %uv4
  %fsv2_n = add <4 x i32> %fsv2, %vv4
  %fsuw_n = add <4 x i32> %fsuw, %uw4
  %fsvw_n = add <4 x i32> %fsvw, %vw4
  %py4_n = add nuw nsw i32 %py4, 1
  %py4_c = icmp slt i32 %py4_n, %py_end
  br i1 %py4_c, label %p3_4_py, label %p3_4_red
p3_4_red:
  %r4_u20 = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %fsu2_n)
  %r4_u2  = add i32 %r4_u20, %bs2
  %r4_uv  = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %fsuv_n)
  %r4_v20 = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %fsv2_n)
  %r4_v2  = add i32 %r4_v20, %bs2
  %r4_uw  = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %fsuw_n)
  %r4_vw  = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %fsvw_n)
  br label %p3_store

p3_store:
  %su2_f = phi i32 [ %r8_u2, %p3_8_red ], [ %r4_u2, %p3_4_red ]
  %suv_f = phi i32 [ %r8_uv, %p3_8_red ], [ %r4_uv, %p3_4_red ]
  %sv2_f = phi i32 [ %r8_v2, %p3_8_red ], [ %r4_v2, %p3_4_red ]
  %suw_f = phi i32 [ %r8_uw, %p3_8_red ], [ %r4_uw, %p3_4_red ]
  %svw_f = phi i32 [ %r8_vw, %p3_8_red ], [ %r4_vw, %p3_4_red ]
  %ob    = mul i32 %oi_c, 5
  %ob0   = zext i32 %ob to i64
  %ob1   = add i64 %ob0, 1
  %ob2   = add i64 %ob0, 2
  %ob3   = add i64 %ob0, 3
  %ob4   = add i64 %ob0, 4
  %po0   = getelementptr inbounds i32, ptr %out, i64 %ob0
  %po1   = getelementptr inbounds i32, ptr %out, i64 %ob1
  %po2   = getelementptr inbounds i32, ptr %out, i64 %ob2
  %po3   = getelementptr inbounds i32, ptr %out, i64 %ob3
  %po4   = getelementptr inbounds i32, ptr %out, i64 %ob4
  store i32 %su2_f, ptr %po0, align 4
  store i32 %suv_f, ptr %po1, align 4
  store i32 %sv2_f, ptr %po2, align 4
  store i32 %suw_f, ptr %po3, align 4
  store i32 %svw_f, ptr %po4, align 4
  br label %p3_bxe
p3_bxe:
  %oi_n  = add nuw nsw i32 %oi_c, 1
  %bx3_n = add nuw nsw i32 %bx3, %bs
  br label %p3_bx
p3_bye:
  %oi_x  = phi i32 [ %oi_c, %p3_bx ]
  %by3_n = add nuw nsw i32 %by3, %bs
  br label %p3_by
exit:
  ret void
}


; Exact dav2d opfl_mv_adj (recon_tmpl.c:2128-2171) + dav2d_resolve_divisor_32 (warpmv.c:41-50)
; Writes 4 i32s into dd_out: [dd0_x, dd0_y, dd1_x, dd1_y].
define internal void @avm_v15_opfl_mv_adj(ptr %r, i32 %d0_w, i32 %d1_w, ptr %dd_out) {
entry:
  %p0 = getelementptr inbounds i32, ptr %r, i64 0
  %p1 = getelementptr inbounds i32, ptr %r, i64 1
  %p2 = getelementptr inbounds i32, ptr %r, i64 2
  %p3 = getelementptr inbounds i32, ptr %r, i64 3
  %p4 = getelementptr inbounds i32, ptr %r, i64 4
  %su2_0 = load i32, ptr %p0, align 4
  %suv_0 = load i32, ptr %p1, align 4
  %sv2_0 = load i32, ptr %p2, align 4
  %suw_0 = load i32, ptr %p3, align 4
  %svw_0 = load i32, ptr %p4, align 4

  %c_su2 = icmp eq i32 %su2_0, 0
  %e_su2 = zext i1 %c_su2 to i32
  %a_su2 = add i32 %su2_0, %e_su2
  %l_su2 = call i32 @llvm.ctlz.i32(i32 %a_su2, i1 true)
  %n_su2 = sub i32 32, %l_su2

  %c_sv2 = icmp eq i32 %sv2_0, 0
  %e_sv2 = zext i1 %c_sv2 to i32
  %a_sv2 = add i32 %sv2_0, %e_sv2
  %l_sv2 = call i32 @llvm.ctlz.i32(i32 %a_sv2, i1 true)
  %n_sv2 = sub i32 32, %l_sv2

  %ab_suv = call i32 @llvm.abs.i32(i32 %suv_0, i1 false)
  %c_suv  = icmp eq i32 %suv_0, 0
  %e_suv  = zext i1 %c_suv to i32
  %a_suv  = add i32 %ab_suv, %e_suv
  %l_suv  = call i32 @llvm.ctlz.i32(i32 %a_suv, i1 true)
  %n_suv  = sub i32 32, %l_suv

  %ab_suw = call i32 @llvm.abs.i32(i32 %suw_0, i1 false)
  %c_suw  = icmp eq i32 %suw_0, 0
  %e_suw  = zext i1 %c_suw to i32
  %a_suw  = add i32 %ab_suw, %e_suw
  %l_suw  = call i32 @llvm.ctlz.i32(i32 %a_suw, i1 true)
  %n_suw  = sub i32 32, %l_suw

  %ab_svw = call i32 @llvm.abs.i32(i32 %svw_0, i1 false)
  %c_svw  = icmp eq i32 %svw_0, 0
  %e_svw  = zext i1 %c_svw to i32
  %a_svw  = add i32 %ab_svw, %e_svw
  %l_svw  = call i32 @llvm.ctlz.i32(i32 %a_svw, i1 true)
  %n_svw  = sub i32 32, %l_svw

  %nm0 = add i32 %n_su2, %n_sv2
  %nm1 = add i32 %n_sv2, %n_suw
  %nm2 = add i32 %n_suv, %n_svw
  %nm3 = add i32 %n_su2, %n_svw
  %nm4 = add i32 %n_suv, %n_suw
  %mx0 = call i32 @llvm.smax.i32(i32 %nm1, i32 %nm2)
  %mx1 = call i32 @llvm.smax.i32(i32 %nm3, i32 %nm4)
  %mx2 = call i32 @llvm.smax.i32(i32 %mx0, i32 %mx1)
  %nmax = call i32 @llvm.smax.i32(i32 %nm0, i32 %mx2)
  %nm_sub = sub i32 %nmax, 23
  %nm_cl  = call i32 @llvm.smax.i32(i32 0, i32 %nm_sub)
  %rbits  = ashr i32 %nm_cl, 1
  %has_rb = icmp ne i32 %rbits, 0
  br i1 %has_rb, label %do_rb, label %after_rb

do_rb:
  %rb_sh = shl i32 1, %rbits
  %rnd   = lshr i32 %rb_sh, 1
  %su2_a = add i32 %su2_0, %rnd
  %su2_r = ashr i32 %su2_a, %rbits
  %sv2_a = add i32 %sv2_0, %rnd
  %sv2_r = ashr i32 %sv2_a, %rbits
  %lt_uv = icmp slt i32 %suv_0, 0
  %lu_i  = zext i1 %lt_uv to i32
  %suv_a = add i32 %suv_0, %rnd
  %suv_b = sub i32 %suv_a, %lu_i
  %suv_r = ashr i32 %suv_b, %rbits
  %lt_uw = icmp slt i32 %suw_0, 0
  %lw_i  = zext i1 %lt_uw to i32
  %suw_a = add i32 %suw_0, %rnd
  %suw_b = sub i32 %suw_a, %lw_i
  %suw_r = ashr i32 %suw_b, %rbits
  %lt_vw = icmp slt i32 %svw_0, 0
  %lv_i  = zext i1 %lt_vw to i32
  %svw_a = add i32 %svw_0, %rnd
  %svw_b = sub i32 %svw_a, %lv_i
  %svw_r = ashr i32 %svw_b, %rbits
  br label %after_rb

after_rb:
  %su2 = phi i32 [ %su2_0, %entry ], [ %su2_r, %do_rb ]
  %suv = phi i32 [ %suv_0, %entry ], [ %suv_r, %do_rb ]
  %sv2 = phi i32 [ %sv2_0, %entry ], [ %sv2_r, %do_rb ]
  %suw = phi i32 [ %suw_0, %entry ], [ %suw_r, %do_rb ]
  %svw = phi i32 [ %svw_0, %entry ], [ %svw_r, %do_rb ]
  %d_a = mul i32 %su2, %sv2
  %d_b = mul i32 %suv, %suv
  %det = sub i32 %d_a, %d_b
  %det_ok = icmp sgt i32 %det, 0
  br i1 %det_ok, label %solve, label %ret_zero

solve:
  %s0_a = mul i32 %sv2, %suw
  %s0_b = mul i32 %suv, %svw
  %s0_0 = sub i32 %s0_a, %s0_b
  %s1_a = mul i32 %su2, %svw
  %s1_b = mul i32 %suv, %suw
  %s1_0 = sub i32 %s1_a, %s1_b

  ; dav2d_resolve_divisor_32(det, &shift)
  %dlz  = call i32 @llvm.ctlz.i32(i32 %det, i1 true)
  %dsh0 = sub i32 31, %dlz
  %dp2  = shl i32 1, %dsh0
  %de   = sub i32 %det, %dp2
  %gt7  = icmp sgt i32 %dsh0, 7
  br i1 %gt7, label %f_gt7, label %f_le7
f_gt7:
  %sh_m8 = sub i32 %dsh0, 8
  %sh_m7 = sub i32 %dsh0, 7
  %frnd  = shl i32 1, %sh_m8
  %fe_r  = add i32 %de, %frnd
  %f_hi  = lshr i32 %fe_r, %sh_m7
  br label %f_done
f_le7:
  %s7_m  = sub i32 7, %dsh0
  %f_lo  = shl i32 %de, %s7_m
  br label %f_done
f_done:
  %f_idx  = phi i32 [ %f_hi, %f_gt7 ], [ %f_lo, %f_le7 ]
  %shift  = add i32 %dsh0, 9
  %f64    = zext i32 %f_idx to i64
  %p_rec  = getelementptr inbounds [129 x i16], ptr @avm_div_recip, i64 0, i64 %f64
  %rec16  = load i16, ptr %p_rec, align 2
  %idet   = zext i16 %rec16 to i32
  %ilz    = call i32 @llvm.ctlz.i32(i32 %idet, i1 true)
  %ib_id  = sub i32 31, %ilz

  ; Solve s[0]
  %s0_nz  = icmp ne i32 %s0_0, 0
  br i1 %s0_nz, label %do_s0, label %s0_done
do_s0:
  %as0_0  = call i32 @llvm.abs.i32(i32 %s0_0, i1 false)
  %as0_lz = call i32 @llvm.ctlz.i32(i32 %as0_0, i1 true)
  %as0_lg = sub i32 31, %as0_lz
  %rb0_0  = add i32 %as0_lg, %ib_id
  %rb0_1  = sub i32 %rb0_0, 22
  %rb0    = call i32 @llvm.smax.i32(i32 0, i32 %rb0_1)
  %rb0_p  = icmp sgt i32 %rb0, 0
  br i1 %rb0_p, label %s0_shr, label %s0_ib
s0_shr:
  %rb0_r0 = shl i32 1, %rb0
  %rb0_r  = lshr i32 %rb0_r0, 1
  %as0_a  = add i32 %as0_0, %rb0_r
  %as0_s  = ashr i32 %as0_a, %rb0
  br label %s0_ib
s0_ib:
  %as0_1  = phi i32 [ %as0_0, %do_s0 ], [ %as0_s, %s0_shr ]
  %ib0_0  = add i32 3, %rb0
  %ib0    = sub i32 %ib0_0, %shift
  %ib0_ge = icmp sge i32 %ib0, 0
  %p_s0   = mul i32 %as0_1, %idet
  br i1 %ib0_ge, label %s0_ge, label %s0_lt
s0_ge:
  %as0_ge = shl i32 %p_s0, %ib0
  br label %s0_sgn
s0_lt:
  %nib0   = sub i32 0, %ib0
  %r_ib0a = shl i32 1, %nib0
  %r_ib0  = lshr i32 %r_ib0a, 1
  %p_s0r  = add i32 %p_s0, %r_ib0
  %as0_lt = ashr i32 %p_s0r, %nib0
  br label %s0_sgn
s0_sgn:
  %as0_2  = phi i32 [ %as0_ge, %s0_ge ], [ %as0_lt, %s0_lt ]
  %s0_neg = icmp slt i32 %s0_0, 0
  %ns0_2  = sub i32 0, %as0_2
  %s0_v   = select i1 %s0_neg, i32 %ns0_2, i32 %as0_2
  br label %s0_done
s0_done:
  %s0_f   = phi i32 [ 0, %f_done ], [ %s0_v, %s0_sgn ]

  ; Solve s[1]
  %s1_nz  = icmp ne i32 %s1_0, 0
  br i1 %s1_nz, label %do_s1, label %s1_done
do_s1:
  %as1_0  = call i32 @llvm.abs.i32(i32 %s1_0, i1 false)
  %as1_lz = call i32 @llvm.ctlz.i32(i32 %as1_0, i1 true)
  %as1_lg = sub i32 31, %as1_lz
  %rb1_0  = add i32 %as1_lg, %ib_id
  %rb1_1  = sub i32 %rb1_0, 22
  %rb1    = call i32 @llvm.smax.i32(i32 0, i32 %rb1_1)
  %rb1_p  = icmp sgt i32 %rb1, 0
  br i1 %rb1_p, label %s1_shr, label %s1_ib
s1_shr:
  %rb1_r0 = shl i32 1, %rb1
  %rb1_r  = lshr i32 %rb1_r0, 1
  %as1_a  = add i32 %as1_0, %rb1_r
  %as1_s  = ashr i32 %as1_a, %rb1
  br label %s1_ib
s1_ib:
  %as1_1  = phi i32 [ %as1_0, %do_s1 ], [ %as1_s, %s1_shr ]
  %ib1_0  = add i32 3, %rb1
  %ib1    = sub i32 %ib1_0, %shift
  %ib1_ge = icmp sge i32 %ib1, 0
  %p_s1   = mul i32 %as1_1, %idet
  br i1 %ib1_ge, label %s1_ge, label %s1_lt
s1_ge:
  %as1_ge = shl i32 %p_s1, %ib1
  br label %s1_sgn
s1_lt:
  %nib1   = sub i32 0, %ib1
  %r_ib1a = shl i32 1, %nib1
  %r_ib1  = lshr i32 %r_ib1a, 1
  %p_s1r  = add i32 %p_s1, %r_ib1
  %as1_lt = ashr i32 %p_s1r, %nib1
  br label %s1_sgn
s1_sgn:
  %as1_2  = phi i32 [ %as1_ge, %s1_ge ], [ %as1_lt, %s1_lt ]
  %s1_neg = icmp slt i32 %s1_0, 0
  %ns1_2  = sub i32 0, %as1_2
  %s1_v   = select i1 %s1_neg, i32 %ns1_2, i32 %as1_2
  br label %s1_done
s1_done:
  %s1_f   = phi i32 [ 0, %s0_done ], [ %s1_v, %s1_sgn ]

  ; dd[0].x = -iclip(d0_w * s0, -16, 16), dd[0].y = -iclip(d0_w * s1, -16, 16)
  ; dd[1].x = +iclip(d1_w * s0, -16, 16), dd[1].y = +iclip(d1_w * s1, -16, 16)
  %m0x = mul i32 %d0_w, %s0_f
  %m0y = mul i32 %d0_w, %s1_f
  %m1x = mul i32 %d1_w, %s0_f
  %m1y = mul i32 %d1_w, %s1_f
  %c0x = call i32 @clamp_i32(i32 %m0x, i32 -16, i32 16)
  %c0y = call i32 @clamp_i32(i32 %m0y, i32 -16, i32 16)
  %dd1x = call i32 @clamp_i32(i32 %m1x, i32 -16, i32 16)
  %dd1y = call i32 @clamp_i32(i32 %m1y, i32 -16, i32 16)
  %dd0x = sub i32 0, %c0x
  %dd0y = sub i32 0, %c0y
  %o0 = getelementptr inbounds i32, ptr %dd_out, i64 0
  %o1 = getelementptr inbounds i32, ptr %dd_out, i64 1
  %o2 = getelementptr inbounds i32, ptr %dd_out, i64 2
  %o3 = getelementptr inbounds i32, ptr %dd_out, i64 3
  store i32 %dd0x, ptr %o0, align 4
  store i32 %dd0y, ptr %o1, align 4
  store i32 %dd1x, ptr %o2, align 4
  store i32 %dd1y, ptr %o3, align 4
  ret void

ret_zero:
  %z0 = getelementptr inbounds i32, ptr %dd_out, i64 0
  %z1 = getelementptr inbounds i32, ptr %dd_out, i64 1
  %z2 = getelementptr inbounds i32, ptr %dd_out, i64 2
  %z3 = getelementptr inbounds i32, ptr %dd_out, i64 3
  store i32 0, ptr %z0, align 4
  store i32 0, ptr %z1, align 4
  store i32 0, ptr %z2, align 4
  store i32 0, ptr %z3, align 4
  ret void
}

; Exact AVM v15.0.0 OPFL (+ optional RefineMV) compound prediction for Y (+ optional U/V + optional rmv_grid)
; refine_mode: 0 = OPFL-only (supports 8x8 bs=4 & >8x8 bs=8), 1 = explicit RefineMV + OPFL, 2 = implicit RefineMV + OPFL
; rd0_ours, rd1_ours: our ictx ref_dist (cur_oh - ref_oh = -dav2d.refdist)
define void @avm_v15_opfl_pred_8bit(
    ptr %ref0_y, ptr %ref1_y, i32 %ys, i32 %fw, i32 %fh,
    ptr %ref0_u, ptr %ref1_u, ptr %ref0_v, ptr %ref1_v, i32 %uvs,
    ptr %dst_y, i32 %dst_ys, ptr %dst_u, ptr %dst_v, i32 %dst_uvs,
    i32 %bx, i32 %by, i32 %bw, i32 %bh,
    i32 %mv0_r8, i32 %mv0_c8, i32 %mv1_r8, i32 %mv1_c8,
    i32 %refine_mode, i32 %rd0_ours, i32 %rd1_ours,
    ptr %rmv_grid, i32 %iw8) {
entry:
  %p0_b   = alloca [576 x i8], align 16
  %p1_b   = alloca [576 x i8], align 16
  %tmp0   = alloca [64 x i16], align 16
  %tmp1   = alloca [64 x i16], align 16
  %res_b  = alloca [20 x i32], align 16
  %dd_b   = alloca [4 x i32], align 16

  ; Distance weights d0_w, d1_w (exact dav2d recon_tmpl.c:2391-2396; dav2d.refdist = -rd_ours)
  %ad0    = call i32 @llvm.abs.i32(i32 %rd0_ours, i1 false)
  %ad1    = call i32 @llvm.abs.i32(i32 %rd1_ours, i1 false)
  %ad0_nz = icmp ne i32 %ad0, 0
  %ad1_nz = icmp ne i32 %ad1, 0
  %d_nz   = and i1 %ad0_nz, %ad1_nz
  %d0_gt  = icmp sgt i32 %ad0, %ad1
  %d1_gt  = icmp sgt i32 %ad1, %ad0
  %d0_m   = select i1 %d0_gt, i32 2, i32 1
  %d1_m   = select i1 %d1_gt, i32 2, i32 1
  %nd0_m  = sub i32 0, %d0_m
  %nd1_m  = sub i32 0, %d1_m
  %s0_neg = icmp slt i32 %rd0_ours, 0
  %s1_neg = icmp sgt i32 %rd1_ours, 0
  %d0_s   = select i1 %s0_neg, i32 %nd0_m, i32 %d0_m
  %d1_s   = select i1 %s1_neg, i32 %nd1_m, i32 %d1_m
  %d0_w   = select i1 %d_nz, i32 %d0_s, i32 0
  %d1_w   = select i1 %d_nz, i32 %d1_s, i32 0

  %sw     = call i32 @llvm.smin.i32(i32 16, i32 %bw)
  %sh     = call i32 @llvm.smin.i32(i32 16, i32 %bh)
  %sw_p8  = add i32 %sw, 8
  %sh_p8  = add i32 %sh, 8
  %bw_is8 = icmp eq i32 %bw, 8
  %bh_is8 = icmp eq i32 %bh, 8
  %is_8x8 = and i1 %bw_is8, %bh_is8
  %bs     = select i1 %is_8x8, i32 4, i32 8
  %is_ref = icmp ne i32 %refine_mode, 0
  %is_i0  = icmp eq i32 %refine_mode, 2
  %is_imp = zext i1 %is_i0 to i32

  %rem_w  = sub i32 %fw, %bx
  %rem_h  = sub i32 %fh, %by
  %w_lim  = call i32 @llvm.smin.i32(i32 %bw, i32 %rem_w)
  %h_lim  = call i32 @llvm.smin.i32(i32 %bh, i32 %rem_h)
  %fw_m1  = sub i32 %fw, 1
  %fh_m1  = sub i32 %fh, 1
  %cw     = lshr i32 %fw, 1
  %ch     = lshr i32 %fh, 1
  %cw_m1  = sub i32 %cw, 1
  %ch_m1  = sub i32 %ch, 1
  %csw    = lshr i32 %sw, 1
  %csh    = lshr i32 %sh, 1
  %sw_gt8 = icmp sgt i32 %sw, 8
  %sh_gt8 = icmp sgt i32 %sh, 8
  %hht    = select i1 %sw_gt8, i32 4, i32 2
  %hvt    = select i1 %sh_gt8, i32 4, i32 2
  %hht2   = shl i32 %hht, 1
  %hvt2   = shl i32 %hvt, 1
  %wsx0   = add i32 %csw, %hht2
  %wsx    = sub i32 %wsx0, 1
  %wsy0   = add i32 %csh, %hvt2
  %wsy    = sub i32 %wsy0, 1
  %do_uv  = icmp ne ptr %dst_u, null
  %do_rg  = icmp ne ptr %rmv_grid, null
  %ys64   = sext i32 %ys to i64
  %uvs64  = sext i32 %uvs to i64
  %dys64  = sext i32 %dst_ys to i64
  %duvs64 = sext i32 %dst_uvs to i64
  %iw8_64 = sext i32 %iw8 to i64
  %m0r_s3 = ashr i32 %mv0_r8, 3
  %m0c_s3 = ashr i32 %mv0_c8, 3
  %m1r_s3 = ashr i32 %mv1_r8, 3
  %m1c_s3 = ashr i32 %mv1_c8, 3
  %m0r_s4 = ashr i32 %mv0_r8, 4
  %m0c_s4 = ashr i32 %mv0_c8, 4
  %m1r_s4 = ashr i32 %mv1_r8, 4
  %m1c_s4 = ashr i32 %mv1_c8, 4
  %m0r_m32 = sub i32 %mv0_r8, 32
  %m0c_m32 = sub i32 %mv0_c8, 32
  %m1r_m32 = sub i32 %mv1_r8, 32
  %m1c_m32 = sub i32 %mv1_c8, 32
  %m0r_x2 = shl i32 %mv0_r8, 1
  %m0c_x2 = shl i32 %mv0_c8, 1
  %m1r_x2 = shl i32 %mv1_r8, 1
  %m1c_x2 = shl i32 %mv1_c8, 1
  br label %sy_l

sy_l:
  %y = phi i32 [ 0, %entry ], [ %y_n, %sy_e ]
  %yd = icmp sge i32 %y, %h_lim
  br i1 %yd, label %exit, label %sy_prep

sy_prep:
  %by_y = add i32 %by, %y
  br i1 %is_ref, label %ref_sy_prep, label %noref_sx_l

; ================= BRANCH A: refine != 0 && opfl != 0 (bs == 8) =================
ref_sy_prep:
  %t0_0 = add i32 %by_y, %m0r_s3
  %t0   = sub i32 %t0_0, 3
  %t1_0 = add i32 %by_y, %m1r_s3
  %t1   = sub i32 %t1_0, 3
  %cl_t0a = call i32 @llvm.smax.i32(i32 %t0, i32 0)
  %cl_t0  = call i32 @llvm.smin.i32(i32 %cl_t0a, i32 %fh_m1)
  %b0_0   = add i32 %t0, %sh
  %b0_1   = add i32 %b0_0, 7
  %cl_b0a = call i32 @llvm.smax.i32(i32 %b0_1, i32 1)
  %cl_b0  = call i32 @llvm.smin.i32(i32 %cl_b0a, i32 %fh)
  %cl_t1a = call i32 @llvm.smax.i32(i32 %t1, i32 0)
  %cl_t1  = call i32 @llvm.smin.i32(i32 %cl_t1a, i32 %fh_m1)
  %b1_0   = add i32 %t1, %sh
  %b1_1   = add i32 %b1_0, 7
  %cl_b1a = call i32 @llvm.smax.i32(i32 %b1_1, i32 1)
  %cl_b1  = call i32 @llvm.smin.i32(i32 %cl_b1a, i32 %fh)
  %wh0_y  = sub i32 %cl_b0, %cl_t0
  %wh1_y  = sub i32 %cl_b1, %cl_t1
  br label %ref_sx_l

ref_sx_l:
  %rx = phi i32 [ 0, %ref_sy_prep ], [ %rx_n, %ref_sx_e ]
  %rxd = icmp sge i32 %rx, %w_lim
  br i1 %rxd, label %sy_e, label %ref_sx_do

ref_sx_do:
  %rbx_x = add i32 %bx, %rx
  %l0_0 = add i32 %rbx_x, %m0c_s3
  %l0   = sub i32 %l0_0, 3
  %l1_0 = add i32 %rbx_x, %m1c_s3
  %l1   = sub i32 %l1_0, 3
  %cl_l0a = call i32 @llvm.smax.i32(i32 %l0, i32 0)
  %cl_l0  = call i32 @llvm.smin.i32(i32 %cl_l0a, i32 %fw_m1)
  %r0_0   = add i32 %l0, %sw
  %r0_1   = add i32 %r0_0, 7
  %cl_r0a = call i32 @llvm.smax.i32(i32 %r0_1, i32 1)
  %cl_r0  = call i32 @llvm.smin.i32(i32 %cl_r0a, i32 %fw)
  %cl_l1a = call i32 @llvm.smax.i32(i32 %l1, i32 0)
  %cl_l1  = call i32 @llvm.smin.i32(i32 %cl_l1a, i32 %fw_m1)
  %r1_0   = add i32 %l1, %sw
  %r1_1   = add i32 %r1_0, 7
  %cl_r1a = call i32 @llvm.smax.i32(i32 %r1_1, i32 1)
  %cl_r1  = call i32 @llvm.smin.i32(i32 %cl_r1a, i32 %fw)

  call void @avm_v15_mc_bilin_win_8bit(ptr %ref0_y, i32 %ys, i32 %cl_l0, i32 %cl_r0, i32 %cl_t0, i32 %cl_b0, ptr %p0_b, i32 24, i32 %sw_p8, i32 %sh_p8, i32 %rbx_x, i32 %by_y, i32 %m0r_m32, i32 %m0c_m32)
  call void @avm_v15_mc_bilin_win_8bit(ptr %ref1_y, i32 %ys, i32 %cl_l1, i32 %cl_r1, i32 %cl_t1, i32 %cl_b1, ptr %p1_b, i32 24, i32 %sw_p8, i32 %sh_p8, i32 %rbx_x, i32 %by_y, i32 %m1r_m32, i32 %m1c_m32)
  %pk_d = call i32 @avm_v15_sad_refine_mv_8bit(ptr %p0_b, ptr %p1_b, i32 24, i32 %sw, i32 %sh, i32 %is_imp)
  %dy_d = ashr i32 %pk_d, 16
  %dx_0 = shl i32 %pk_d, 16
  %dx_d = ashr i32 %dx_0, 16
  %dy16 = shl i32 %dy_d, 4
  %dx16 = shl i32 %dx_d, 4

  ; opfl_refine_mv on shifted bilinear patches: &p0[(4+dy)*24 + (4+dx)], &p1[(4-dy)*24 + (4-dx)]
  %p0_oy = add i32 4, %dy_d
  %p0_ox = add i32 4, %dx_d
  %p1_oy = sub i32 4, %dy_d
  %p1_ox = sub i32 4, %dx_d
  %p0_r  = mul i32 %p0_oy, 24
  %p0_o  = add i32 %p0_r, %p0_ox
  %p1_r  = mul i32 %p1_oy, 24
  %p1_o  = add i32 %p1_r, %p1_ox
  %p0_o6 = zext i32 %p0_o to i64
  %p1_o6 = zext i32 %p1_o to i64
  %q0_op = getelementptr inbounds [576 x i8], ptr %p0_b, i64 0, i64 %p0_o6
  %q1_op = getelementptr inbounds [576 x i8], ptr %p1_b, i64 0, i64 %p1_o6
  call void @avm_v15_opfl_refine_mv(ptr %res_b, ptr %q0_op, ptr %q1_op, i32 24, i32 %sw, i32 %sh, i32 8, i32 %d0_w, i32 %d1_w)

  ; Precompute luma window ref pointers
  %ww0_y  = sub i32 %cl_r0, %cl_l0
  %ww1_y  = sub i32 %cl_r1, %cl_l1
  %t0_64  = sext i32 %cl_t0 to i64
  %l0_64  = sext i32 %cl_l0 to i64
  %ro0_y0 = mul i64 %t0_64, %ys64
  %ro0_y  = add i64 %ro0_y0, %l0_64
  %wref0  = getelementptr inbounds i8, ptr %ref0_y, i64 %ro0_y
  %t1_64  = sext i32 %cl_t1 to i64
  %l1_64  = sext i32 %cl_l1 to i64
  %ro1_y0 = mul i64 %t1_64, %ys64
  %ro1_y  = add i64 %ro1_y0, %l1_64
  %wref1  = getelementptr inbounds i8, ptr %ref1_y, i64 %ro1_y

  ; Precompute chroma window for this (sw, sh) cell
  %rcbx_x = lshr i32 %rbx_x, 1
  %rcby_y = lshr i32 %by_y, 1
  %rwx_0  = add i32 %rcbx_x, 1
  %rwx_c  = sub i32 %rwx_0, %hht
  %rwy_0  = add i32 %rcby_y, 1
  %rwy_c  = sub i32 %rwy_0, %hvt
  %rcl0_0 = add i32 %rwx_c, %m0c_s4
  %rct0_0 = add i32 %rwy_c, %m0r_s4
  %rcl1_0 = add i32 %rwx_c, %m1c_s4
  %rct1_0 = add i32 %rwy_c, %m1r_s4
  %rclc0a = call i32 @llvm.smax.i32(i32 %rcl0_0, i32 0)
  %rclc0  = call i32 @llvm.smin.i32(i32 %rclc0a, i32 %cw_m1)
  %rcrc00 = add i32 %rcl0_0, %wsx
  %rcrc0a = call i32 @llvm.smax.i32(i32 %rcrc00, i32 1)
  %rcrc0  = call i32 @llvm.smin.i32(i32 %rcrc0a, i32 %cw)
  %rctc0a = call i32 @llvm.smax.i32(i32 %rct0_0, i32 0)
  %rctc0  = call i32 @llvm.smin.i32(i32 %rctc0a, i32 %ch_m1)
  %rcbc00 = add i32 %rct0_0, %wsy
  %rcbc0a = call i32 @llvm.smax.i32(i32 %rcbc00, i32 1)
  %rcbc0  = call i32 @llvm.smin.i32(i32 %rcbc0a, i32 %ch)
  %rclc1a = call i32 @llvm.smax.i32(i32 %rcl1_0, i32 0)
  %rclc1  = call i32 @llvm.smin.i32(i32 %rclc1a, i32 %cw_m1)
  %rcrc10 = add i32 %rcl1_0, %wsx
  %rcrc1a = call i32 @llvm.smax.i32(i32 %rcrc10, i32 1)
  %rcrc1  = call i32 @llvm.smin.i32(i32 %rcrc1a, i32 %cw)
  %rctc1a = call i32 @llvm.smax.i32(i32 %rct1_0, i32 0)
  %rctc1  = call i32 @llvm.smin.i32(i32 %rctc1a, i32 %ch_m1)
  %rcbc10 = add i32 %rct1_0, %wsy
  %rcbc1a = call i32 @llvm.smax.i32(i32 %rcbc10, i32 1)
  %rcbc1  = call i32 @llvm.smin.i32(i32 %rcbc1a, i32 %ch)
  %rww0_c = sub i32 %rcrc0, %rclc0
  %rwh0_c = sub i32 %rcbc0, %rctc0
  %rww1_c = sub i32 %rcrc1, %rclc1
  %rwh1_c = sub i32 %rcbc1, %rctc1
  %rctc06 = sext i32 %rctc0 to i64
  %rclc06 = sext i32 %rclc0 to i64
  %rcro00 = mul i64 %rctc06, %uvs64
  %rcro0  = add i64 %rcro00, %rclc06
  %rctc16 = sext i32 %rctc1 to i64
  %rclc16 = sext i32 %rclc1 to i64
  %rcro10 = mul i64 %rctc16, %uvs64
  %rcro1  = add i64 %rcro10, %rclc16

  ; Iterate 8x8 subblocks (roy, rox)
  br label %ref_oy_l
ref_oy_l:
  %roy = phi i32 [ 0, %ref_sx_do ], [ %roy_n, %ref_oy_e ]
  %ri_y = phi i32 [ 0, %ref_sx_do ], [ %ri_x, %ref_oy_e ]
  %roy_d = icmp sge i32 %roy, %sh
  br i1 %roy_d, label %ref_sx_e, label %ref_ox_l
ref_ox_l:
  %rox = phi i32 [ 0, %ref_oy_l ], [ %rox_n, %ref_ox_e ]
  %ri_c = phi i32 [ %ri_y, %ref_oy_l ], [ %ri_n, %ref_ox_e ]
  %rox_d = icmp sge i32 %rox, %sw
  br i1 %rox_d, label %ref_oy_e, label %ref_sub_do
ref_sub_do:
  %ro_5 = mul i32 %ri_c, 5
  %ro_6 = zext i32 %ro_5 to i64
  %pr_s = getelementptr inbounds [20 x i32], ptr %res_b, i64 0, i64 %ro_6
  call void @avm_v15_opfl_mv_adj(ptr %pr_s, i32 %d0_w, i32 %d1_w, ptr %dd_b)
  %pdd0 = getelementptr inbounds [4 x i32], ptr %dd_b, i64 0, i64 0
  %pdd1 = getelementptr inbounds [4 x i32], ptr %dd_b, i64 0, i64 1
  %pdd2 = getelementptr inbounds [4 x i32], ptr %dd_b, i64 0, i64 2
  %pdd3 = getelementptr inbounds [4 x i32], ptr %dd_b, i64 0, i64 3
  %rdd0x = load i32, ptr %pdd0, align 4
  %rdd0y = load i32, ptr %pdd1, align 4
  %rdd1x = load i32, ptr %pdd2, align 4
  %rdd1y = load i32, ptr %pdd3, align 4
  %rm0y_0 = add i32 %m0r_x2, %rdd0y
  %rm0y16 = add i32 %rm0y_0, %dy16
  %rm0x_0 = add i32 %m0c_x2, %rdd0x
  %rm0x16 = add i32 %rm0x_0, %dx16
  %rm1y_0 = add i32 %m1r_x2, %rdd1y
  %rm1y16 = sub i32 %rm1y_0, %dy16
  %rm1x_0 = add i32 %m1c_x2, %rdd1x
  %rm1x16 = sub i32 %rm1x_0, %dx16

  %ly_r = add i32 %y, %roy
  %lx_r = add i32 %rx, %rox
  %ry_in = icmp slt i32 %ly_r, %h_lim
  %rx_in = icmp slt i32 %lx_r, %w_lim
  %r_in  = and i1 %ry_in, %rx_in
  br i1 %r_in, label %ref_sub_mc, label %ref_ox_e

ref_sub_mc:
  %gbx_r = add i32 %bx, %lx_r
  %gby_r = add i32 %by, %ly_r
  %wbx0_r = sub i32 %gbx_r, %cl_l0
  %wby0_r = sub i32 %gby_r, %cl_t0
  %wbx1_r = sub i32 %gbx_r, %cl_l1
  %wby1_r = sub i32 %gby_r, %cl_t1
  call void @avm_v15_mc_prep_16bit(ptr %wref0, i32 %ys, i32 %ww0_y, i32 %wh0_y, ptr %tmp0, i32 8, i32 8, i32 %wbx0_r, i32 %wby0_r, i32 %rm0y16, i32 %rm0x16, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %wref1, i32 %ys, i32 %ww1_y, i32 %wh1_y, ptr %tmp1, i32 8, i32 8, i32 %wbx1_r, i32 %wby1_r, i32 %rm1y16, i32 %rm1x16, i32 2)
  %lyr64 = zext i32 %ly_r to i64
  %lxr64 = zext i32 %lx_r to i64
  %dyo0_r = mul i64 %lyr64, %dys64
  %dyo_r  = add i64 %dyo0_r, %lxr64
  %pdy_r  = getelementptr inbounds i8, ptr %dst_y, i64 %dyo_r
  call void @avm_v15_avg_prep_8bit(ptr %pdy_r, i32 %dst_ys, ptr %tmp0, ptr %tmp1, i32 8, i32 8)

  br i1 %do_rg, label %ref_rg_wr, label %ref_chk_uv
ref_rg_wr:
  %g0y = icmp sgt i32 %rdd0y, 0
  %g0x = icmp sgt i32 %rdd0x, 0
  %g1y = icmp sgt i32 %rdd1y, 0
  %g1x = icmp sgt i32 %rdd1x, 0
  %b0y = zext i1 %g0y to i32
  %b0x = zext i1 %g0x to i32
  %b1y = zext i1 %g1y to i32
  %b1x = zext i1 %g1x to i32
  %dm0y0 = add i32 %rm0y16, %b0y
  %dm0y  = ashr i32 %dm0y0, 1
  %dm0x0 = add i32 %rm0x16, %b0x
  %dm0x  = ashr i32 %dm0x0, 1
  %dm1y0 = add i32 %rm1y16, %b1y
  %dm1y  = ashr i32 %dm1y0, 1
  %dm1x0 = add i32 %rm1x16, %b1x
  %dm1x  = ashr i32 %dm1x0, 1
  %rpk0_lo = and i32 %dm0y, 65535
  %rpk0_hi = shl i32 %dm0x, 16
  %rpk0    = or i32 %rpk0_lo, %rpk0_hi
  %rpk1_lo = and i32 %dm1y, 65535
  %rpk1_hi = shl i32 %dm1x, 16
  %rpk1    = or i32 %rpk1_lo, %rpk1_hi
  %rpk0_6  = zext i32 %rpk0 to i64
  %rpk1_6  = zext i32 %rpk1 to i64
  %rpk1_s  = shl i64 %rpk1_6, 32
  %rpk_b   = or i64 %rpk0_6, %rpk1_s
  %rgy8    = lshr i32 %gby_r, 3
  %rgx8    = lshr i32 %gbx_r, 3
  %rgy64   = sext i32 %rgy8 to i64
  %rgx64   = sext i32 %rgx8 to i64
  %rgro_r  = mul i64 %rgy64, %iw8_64
  %rgo_r   = add i64 %rgro_r, %rgx64
  %prg_r   = getelementptr inbounds i64, ptr %rmv_grid, i64 %rgo_r
  store i64 %rpk_b, ptr %prg_r, align 8
  br label %ref_chk_uv

ref_chk_uv:
  br i1 %do_uv, label %ref_uv_do, label %ref_ox_e
ref_uv_do:
  ; scaledown_16pel_mv_for_chroma (4:2:0)
  %m0y_gt = icmp sgt i32 %rm0y16, 0
  %m0x_gt = icmp sgt i32 %rm0x16, 0
  %m1y_gt = icmp sgt i32 %rm1y16, 0
  %m1x_gt = icmp sgt i32 %rm1x16, 0
  %c0y_i  = zext i1 %m0y_gt to i32
  %c0x_i  = zext i1 %m0x_gt to i32
  %c1y_i  = zext i1 %m1y_gt to i32
  %c1x_i  = zext i1 %m1x_gt to i32
  %cm0y0  = add i32 %rm0y16, %c0y_i
  %cm0y   = ashr i32 %cm0y0, 1
  %cm0x0  = add i32 %rm0x16, %c0x_i
  %cm0x   = ashr i32 %cm0x0, 1
  %cm1y0  = add i32 %rm1y16, %c1y_i
  %cm1y   = ashr i32 %cm1y0, 1
  %cm1x0  = add i32 %rm1x16, %c1x_i
  %cm1x   = ashr i32 %cm1x0, 1
  %rwru0  = getelementptr inbounds i8, ptr %ref0_u, i64 %rcro0
  %rwru1  = getelementptr inbounds i8, ptr %ref1_u, i64 %rcro1
  %rwrv0  = getelementptr inbounds i8, ptr %ref0_v, i64 %rcro0
  %rwrv1  = getelementptr inbounds i8, ptr %ref1_v, i64 %rcro1
  %cgbx_r = lshr i32 %gbx_r, 1
  %cgby_r = lshr i32 %gby_r, 1
  %rwbx0c = sub i32 %cgbx_r, %rclc0
  %rwby0c = sub i32 %cgby_r, %rctc0
  %rwbx1c = sub i32 %cgbx_r, %rclc1
  %rwby1c = sub i32 %cgby_r, %rctc1
  %rcyl   = lshr i32 %ly_r, 1
  %rcxl   = lshr i32 %lx_r, 1
  %rcyl6  = zext i32 %rcyl to i64
  %rcxl6  = zext i32 %rcxl to i64
  %rduvr  = mul i64 %rcyl6, %duvs64
  %rduvo  = add i64 %rduvr, %rcxl6
  %rpdu   = getelementptr inbounds i8, ptr %dst_u, i64 %rduvo
  %rpdv   = getelementptr inbounds i8, ptr %dst_v, i64 %rduvo
  call void @avm_v15_mc_prep_16bit(ptr %rwru0, i32 %uvs, i32 %rww0_c, i32 %rwh0_c, ptr %tmp0, i32 4, i32 4, i32 %rwbx0c, i32 %rwby0c, i32 %cm0y, i32 %cm0x, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %rwru1, i32 %uvs, i32 %rww1_c, i32 %rwh1_c, ptr %tmp1, i32 4, i32 4, i32 %rwbx1c, i32 %rwby1c, i32 %cm1y, i32 %cm1x, i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %rpdu, i32 %dst_uvs, ptr %tmp0, ptr %tmp1, i32 4, i32 4)
  call void @avm_v15_mc_prep_16bit(ptr %rwrv0, i32 %uvs, i32 %rww0_c, i32 %rwh0_c, ptr %tmp0, i32 4, i32 4, i32 %rwbx0c, i32 %rwby0c, i32 %cm0y, i32 %cm0x, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %rwrv1, i32 %uvs, i32 %rww1_c, i32 %rwh1_c, ptr %tmp1, i32 4, i32 4, i32 %rwbx1c, i32 %rwby1c, i32 %cm1y, i32 %cm1x, i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %rpdv, i32 %dst_uvs, ptr %tmp0, ptr %tmp1, i32 4, i32 4)
  br label %ref_ox_e

ref_ox_e:
  %ri_n  = add nuw nsw i32 %ri_c, 1
  %rox_n = add nuw nsw i32 %rox, 8
  br label %ref_ox_l
ref_oy_e:
  %ri_x  = phi i32 [ %ri_c, %ref_ox_l ]
  %roy_n = add nuw nsw i32 %roy, 8
  br label %ref_oy_l
ref_sx_e:
  %rx_n = add nuw nsw i32 %rx, %sw
  br label %ref_sx_l

; ================= BRANCH B: refine == 0 && opfl != 0 (bs == 4 for 8x8, bs == 8 for >8x8) =================
noref_sx_l:
  %nx = phi i32 [ 0, %sy_prep ], [ %nx_n, %noref_sx_e ]
  %nxd = icmp sge i32 %nx, %w_lim
  br i1 %nxd, label %sy_e, label %noref_sx_do

noref_sx_do:
  %nbx_x = add i32 %bx, %nx
  call void @avm_v15_mc_bilin_win_8bit(ptr %ref0_y, i32 %ys, i32 0, i32 %fw, i32 0, i32 %fh, ptr %p0_b, i32 24, i32 %sw, i32 %sh, i32 %nbx_x, i32 %by_y, i32 %mv0_r8, i32 %mv0_c8)
  call void @avm_v15_mc_bilin_win_8bit(ptr %ref1_y, i32 %ys, i32 0, i32 %fw, i32 0, i32 %fh, ptr %p1_b, i32 24, i32 %sw, i32 %sh, i32 %nbx_x, i32 %by_y, i32 %mv1_r8, i32 %mv1_c8)
  call void @avm_v15_opfl_refine_mv(ptr %res_b, ptr %p0_b, ptr %p1_b, i32 24, i32 %sw, i32 %sh, i32 %bs, i32 %d0_w, i32 %d1_w)
  br label %nr_oy_l

nr_oy_l:
  %noy = phi i32 [ 0, %noref_sx_do ], [ %noy_n, %nr_oy_e ]
  %ni_y = phi i32 [ 0, %noref_sx_do ], [ %ni_x, %nr_oy_e ]
  %sd0x_y = phi i32 [ 0, %noref_sx_do ], [ %sd0x_x, %nr_oy_e ]
  %sd0y_y = phi i32 [ 0, %noref_sx_do ], [ %sd0y_x, %nr_oy_e ]
  %sd1x_y = phi i32 [ 0, %noref_sx_do ], [ %sd1x_x, %nr_oy_e ]
  %sd1y_y = phi i32 [ 0, %noref_sx_do ], [ %sd1y_x, %nr_oy_e ]
  %noy_d = icmp sge i32 %noy, %sh
  br i1 %noy_d, label %nr_after_sub, label %nr_ox_l

nr_ox_l:
  %nox = phi i32 [ 0, %nr_oy_l ], [ %nox_n, %nr_ox_e ]
  %ni_c = phi i32 [ %ni_y, %nr_oy_l ], [ %ni_n, %nr_ox_e ]
  %sd0x_c = phi i32 [ %sd0x_y, %nr_oy_l ], [ %sd0x_n, %nr_ox_e ]
  %sd0y_c = phi i32 [ %sd0y_y, %nr_oy_l ], [ %sd0y_n, %nr_ox_e ]
  %sd1x_c = phi i32 [ %sd1x_y, %nr_oy_l ], [ %sd1x_n, %nr_ox_e ]
  %sd1y_c = phi i32 [ %sd1y_y, %nr_oy_l ], [ %sd1y_n, %nr_ox_e ]
  %nox_d = icmp sge i32 %nox, %sw
  br i1 %nox_d, label %nr_oy_e, label %nr_sub_do

nr_sub_do:
  %no_5 = mul i32 %ni_c, 5
  %no_6 = zext i32 %no_5 to i64
  %pn_s = getelementptr inbounds [20 x i32], ptr %res_b, i64 0, i64 %no_6
  call void @avm_v15_opfl_mv_adj(ptr %pn_s, i32 %d0_w, i32 %d1_w, ptr %dd_b)
  %pnd0 = getelementptr inbounds [4 x i32], ptr %dd_b, i64 0, i64 0
  %pnd1 = getelementptr inbounds [4 x i32], ptr %dd_b, i64 0, i64 1
  %pnd2 = getelementptr inbounds [4 x i32], ptr %dd_b, i64 0, i64 2
  %pnd3 = getelementptr inbounds [4 x i32], ptr %dd_b, i64 0, i64 3
  %ndd0x = load i32, ptr %pnd0, align 4
  %ndd0y = load i32, ptr %pnd1, align 4
  %ndd1x = load i32, ptr %pnd2, align 4
  %ndd1y = load i32, ptr %pnd3, align 4
  %sd0x_n = add i32 %sd0x_c, %ndd0x
  %sd0y_n = add i32 %sd0y_c, %ndd0y
  %sd1x_n = add i32 %sd1x_c, %ndd1x
  %sd1y_n = add i32 %sd1y_c, %ndd1y

  %nm0y16 = add i32 %m0r_x2, %ndd0y
  %nm0x16 = add i32 %m0c_x2, %ndd0x
  %nm1y16 = add i32 %m1r_x2, %ndd1y
  %nm1x16 = add i32 %m1c_x2, %ndd1x

  %ly_n = add i32 %y, %noy
  %lx_n = add i32 %nx, %nox
  %ny_in = icmp slt i32 %ly_n, %h_lim
  %nx_in = icmp slt i32 %lx_n, %w_lim
  %n_in  = and i1 %ny_in, %nx_in
  br i1 %n_in, label %nr_sub_mc, label %nr_ox_e

nr_sub_mc:
  %gbx_n = add i32 %bx, %lx_n
  %gby_n = add i32 %by, %ly_n
  ; Per-subblock 15x15 luma window: clip(gb + (mv>>3) - 3, 0, f-1) .. +15
  %nl0_0 = add i32 %gbx_n, %m0c_s3
  %nl0   = sub i32 %nl0_0, 3
  %nt0_0 = add i32 %gby_n, %m0r_s3
  %nt0   = sub i32 %nt0_0, 3
  %nl1_0 = add i32 %gbx_n, %m1c_s3
  %nl1   = sub i32 %nl1_0, 3
  %nt1_0 = add i32 %gby_n, %m1r_s3
  %nt1   = sub i32 %nt1_0, 3
  %ncl0a = call i32 @llvm.smax.i32(i32 %nl0, i32 0)
  %ncl0  = call i32 @llvm.smin.i32(i32 %ncl0a, i32 %fw_m1)
  %ncr00 = add i32 %nl0, 15
  %ncr0a = call i32 @llvm.smax.i32(i32 %ncr00, i32 1)
  %ncr0  = call i32 @llvm.smin.i32(i32 %ncr0a, i32 %fw)
  %nct0a = call i32 @llvm.smax.i32(i32 %nt0, i32 0)
  %nct0  = call i32 @llvm.smin.i32(i32 %nct0a, i32 %fh_m1)
  %ncb00 = add i32 %nt0, 15
  %ncb0a = call i32 @llvm.smax.i32(i32 %ncb00, i32 1)
  %ncb0  = call i32 @llvm.smin.i32(i32 %ncb0a, i32 %fh)
  %ncl1a = call i32 @llvm.smax.i32(i32 %nl1, i32 0)
  %ncl1  = call i32 @llvm.smin.i32(i32 %ncl1a, i32 %fw_m1)
  %ncr10 = add i32 %nl1, 15
  %ncr1a = call i32 @llvm.smax.i32(i32 %ncr10, i32 1)
  %ncr1  = call i32 @llvm.smin.i32(i32 %ncr1a, i32 %fw)
  %nct1a = call i32 @llvm.smax.i32(i32 %nt1, i32 0)
  %nct1  = call i32 @llvm.smin.i32(i32 %nct1a, i32 %fh_m1)
  %ncb10 = add i32 %nt1, 15
  %ncb1a = call i32 @llvm.smax.i32(i32 %ncb10, i32 1)
  %ncb1  = call i32 @llvm.smin.i32(i32 %ncb1a, i32 %fh)
  %nww0  = sub i32 %ncr0, %ncl0
  %nwh0  = sub i32 %ncb0, %nct0
  %nww1  = sub i32 %ncr1, %ncl1
  %nwh1  = sub i32 %ncb1, %nct1
  %nct06 = sext i32 %nct0 to i64
  %ncl06 = sext i32 %ncl0 to i64
  %nro00 = mul i64 %nct06, %ys64
  %nro0  = add i64 %nro00, %ncl06
  %nwref0 = getelementptr inbounds i8, ptr %ref0_y, i64 %nro0
  %nct16 = sext i32 %nct1 to i64
  %ncl16 = sext i32 %ncl1 to i64
  %nro10 = mul i64 %nct16, %ys64
  %nro1  = add i64 %nro10, %ncl16
  %nwref1 = getelementptr inbounds i8, ptr %ref1_y, i64 %nro1
  %nwbx0 = sub i32 %gbx_n, %ncl0
  %nwby0 = sub i32 %gby_n, %nct0
  %nwbx1 = sub i32 %gbx_n, %ncl1
  %nwby1 = sub i32 %gby_n, %nct1
  call void @avm_v15_mc_prep_16bit(ptr %nwref0, i32 %ys, i32 %nww0, i32 %nwh0, ptr %tmp0, i32 %bs, i32 %bs, i32 %nwbx0, i32 %nwby0, i32 %nm0y16, i32 %nm0x16, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %nwref1, i32 %ys, i32 %nww1, i32 %nwh1, ptr %tmp1, i32 %bs, i32 %bs, i32 %nwbx1, i32 %nwby1, i32 %nm1y16, i32 %nm1x16, i32 2)
  %lyn64 = zext i32 %ly_n to i64
  %lxn64 = zext i32 %lx_n to i64
  %dyo0_n = mul i64 %lyn64, %dys64
  %dyo_n  = add i64 %dyo0_n, %lxn64
  %pdy_n  = getelementptr inbounds i8, ptr %dst_y, i64 %dyo_n
  call void @avm_v15_avg_prep_8bit(ptr %pdy_n, i32 %dst_ys, ptr %tmp0, ptr %tmp1, i32 %bs, i32 %bs)

  ; Temporal rmv_grid write for bs == 8 (bs == 4 writes averaged dmv after 4 subblocks!)
  %nr_bs8 = icmp eq i32 %bs, 8
  %nr_rg8 = and i1 %nr_bs8, %do_rg
  br i1 %nr_rg8, label %nr_rg_wr8, label %nr_chk_uv
nr_rg_wr8:
  %ng0y = icmp sgt i32 %ndd0y, 0
  %ng0x = icmp sgt i32 %ndd0x, 0
  %ng1y = icmp sgt i32 %ndd1y, 0
  %ng1x = icmp sgt i32 %ndd1x, 0
  %nb0y = zext i1 %ng0y to i32
  %nb0x = zext i1 %ng0x to i32
  %nb1y = zext i1 %ng1y to i32
  %nb1x = zext i1 %ng1x to i32
  %ndm0y0 = add i32 %nm0y16, %nb0y
  %ndm0y  = ashr i32 %ndm0y0, 1
  %ndm0x0 = add i32 %nm0x16, %nb0x
  %ndm0x  = ashr i32 %ndm0x0, 1
  %ndm1y0 = add i32 %nm1y16, %nb1y
  %ndm1y  = ashr i32 %ndm1y0, 1
  %ndm1x0 = add i32 %nm1x16, %nb1x
  %ndm1x  = ashr i32 %ndm1x0, 1
  %npk0_lo = and i32 %ndm0y, 65535
  %npk0_hi = shl i32 %ndm0x, 16
  %npk0    = or i32 %npk0_lo, %npk0_hi
  %npk1_lo = and i32 %ndm1y, 65535
  %npk1_hi = shl i32 %ndm1x, 16
  %npk1    = or i32 %npk1_lo, %npk1_hi
  %npk0_6  = zext i32 %npk0 to i64
  %npk1_6  = zext i32 %npk1 to i64
  %npk1_s  = shl i64 %npk1_6, 32
  %npk_b   = or i64 %npk0_6, %npk1_s
  %ngy8    = lshr i32 %gby_n, 3
  %ngx8    = lshr i32 %gbx_n, 3
  %ngy64   = sext i32 %ngy8 to i64
  %ngx64   = sext i32 %ngx8 to i64
  %ngro_n  = mul i64 %ngy64, %iw8_64
  %ngo_n   = add i64 %ngro_n, %ngx64
  %png_n   = getelementptr inbounds i64, ptr %rmv_grid, i64 %ngo_n
  store i64 %npk_b, ptr %png_n, align 8
  br label %nr_chk_uv

nr_chk_uv:
  ; For bs == 8: every 8x8 subblock does 4x4 chroma; for bs == 4 (8x8 block): ONLY top-left (noy==0 && nox==0)!
  %nr_tl0  = or i32 %noy, %nox
  %nr_is00 = icmp eq i32 %nr_tl0, 0
  %nr_uv_ok = or i1 %nr_bs8, %nr_is00
  %nr_do_uv = and i1 %do_uv, %nr_uv_ok
  br i1 %nr_do_uv, label %nr_uv_do, label %nr_ox_e

nr_uv_do:
  ; scaledown_16pel_mv_for_chroma (4:2:0) + 7x7 chroma window (r_step=2, hhtaps=hvtaps=2)
  %nm0y_gt = icmp sgt i32 %nm0y16, 0
  %nm0x_gt = icmp sgt i32 %nm0x16, 0
  %nm1y_gt = icmp sgt i32 %nm1y16, 0
  %nm1x_gt = icmp sgt i32 %nm1x16, 0
  %nc0y_i  = zext i1 %nm0y_gt to i32
  %nc0x_i  = zext i1 %nm0x_gt to i32
  %nc1y_i  = zext i1 %nm1y_gt to i32
  %nc1x_i  = zext i1 %nm1x_gt to i32
  %ncm0y0  = add i32 %nm0y16, %nc0y_i
  %ncm0y   = ashr i32 %ncm0y0, 1
  %ncm0x0  = add i32 %nm0x16, %nc0x_i
  %ncm0x   = ashr i32 %ncm0x0, 1
  %ncm1y0  = add i32 %nm1y16, %nc1y_i
  %ncm1y   = ashr i32 %ncm1y0, 1
  %ncm1x0  = add i32 %nm1x16, %nc1x_i
  %ncm1x   = ashr i32 %ncm1x0, 1
  %cgbx_n  = lshr i32 %gbx_n, 1
  %cgby_n  = lshr i32 %gby_n, 1
  %nwx_c   = sub i32 %cgbx_n, 1
  %nwy_c   = sub i32 %cgby_n, 1
  %ncl0_c0 = add i32 %nwx_c, %m0c_s4
  %nct0_c0 = add i32 %nwy_c, %m0r_s4
  %ncl1_c0 = add i32 %nwx_c, %m1c_s4
  %nct1_c0 = add i32 %nwy_c, %m1r_s4
  %nclc0a  = call i32 @llvm.smax.i32(i32 %ncl0_c0, i32 0)
  %nclc0   = call i32 @llvm.smin.i32(i32 %nclc0a, i32 %cw_m1)
  %ncrc00  = add i32 %ncl0_c0, 7
  %ncrc0a  = call i32 @llvm.smax.i32(i32 %ncrc00, i32 1)
  %ncrc0   = call i32 @llvm.smin.i32(i32 %ncrc0a, i32 %cw)
  %nctc0a  = call i32 @llvm.smax.i32(i32 %nct0_c0, i32 0)
  %nctc0   = call i32 @llvm.smin.i32(i32 %nctc0a, i32 %ch_m1)
  %ncbc00  = add i32 %nct0_c0, 7
  %ncbc0a  = call i32 @llvm.smax.i32(i32 %ncbc00, i32 1)
  %ncbc0   = call i32 @llvm.smin.i32(i32 %ncbc0a, i32 %ch)
  %nclc1a  = call i32 @llvm.smax.i32(i32 %ncl1_c0, i32 0)
  %nclc1   = call i32 @llvm.smin.i32(i32 %nclc1a, i32 %cw_m1)
  %ncrc10  = add i32 %ncl1_c0, 7
  %ncrc1a  = call i32 @llvm.smax.i32(i32 %ncrc10, i32 1)
  %ncrc1   = call i32 @llvm.smin.i32(i32 %ncrc1a, i32 %cw)
  %nctc1a  = call i32 @llvm.smax.i32(i32 %nct1_c0, i32 0)
  %nctc1   = call i32 @llvm.smin.i32(i32 %nctc1a, i32 %ch_m1)
  %ncbc10  = add i32 %nct1_c0, 7
  %ncbc1a  = call i32 @llvm.smax.i32(i32 %ncbc10, i32 1)
  %ncbc1   = call i32 @llvm.smin.i32(i32 %ncbc1a, i32 %ch)
  %nww0_c  = sub i32 %ncrc0, %nclc0
  %nwh0_c  = sub i32 %ncbc0, %nctc0
  %nww1_c  = sub i32 %ncrc1, %nclc1
  %nwh1_c  = sub i32 %ncbc1, %nctc1
  %nctc06  = sext i32 %nctc0 to i64
  %nclc06  = sext i32 %nclc0 to i64
  %ncro00  = mul i64 %nctc06, %uvs64
  %ncro0   = add i64 %ncro00, %nclc06
  %nctc16  = sext i32 %nctc1 to i64
  %nclc16  = sext i32 %nclc1 to i64
  %ncro10  = mul i64 %nctc16, %uvs64
  %ncro1   = add i64 %ncro10, %nclc16
  %nwru0   = getelementptr inbounds i8, ptr %ref0_u, i64 %ncro0
  %nwru1   = getelementptr inbounds i8, ptr %ref1_u, i64 %ncro1
  %nwrv0   = getelementptr inbounds i8, ptr %ref0_v, i64 %ncro0
  %nwrv1   = getelementptr inbounds i8, ptr %ref1_v, i64 %ncro1
  %nwbx0c  = sub i32 %cgbx_n, %nclc0
  %nwby0c  = sub i32 %cgby_n, %nctc0
  %nwbx1c  = sub i32 %cgbx_n, %nclc1
  %nwby1c  = sub i32 %cgby_n, %nctc1
  %ncyl    = lshr i32 %ly_n, 1
  %ncxl    = lshr i32 %lx_n, 1
  %ncyl6   = zext i32 %ncyl to i64
  %ncxl6   = zext i32 %ncxl to i64
  %nduvr   = mul i64 %ncyl6, %duvs64
  %nduvo   = add i64 %nduvr, %ncxl6
  %npdu    = getelementptr inbounds i8, ptr %dst_u, i64 %nduvo
  %npdv    = getelementptr inbounds i8, ptr %dst_v, i64 %nduvo
  call void @avm_v15_mc_prep_16bit(ptr %nwru0, i32 %uvs, i32 %nww0_c, i32 %nwh0_c, ptr %tmp0, i32 4, i32 4, i32 %nwbx0c, i32 %nwby0c, i32 %ncm0y, i32 %ncm0x, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %nwru1, i32 %uvs, i32 %nww1_c, i32 %nwh1_c, ptr %tmp1, i32 4, i32 4, i32 %nwbx1c, i32 %nwby1c, i32 %ncm1y, i32 %ncm1x, i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %npdu, i32 %dst_uvs, ptr %tmp0, ptr %tmp1, i32 4, i32 4)
  call void @avm_v15_mc_prep_16bit(ptr %nwrv0, i32 %uvs, i32 %nww0_c, i32 %nwh0_c, ptr %tmp0, i32 4, i32 4, i32 %nwbx0c, i32 %nwby0c, i32 %ncm0y, i32 %ncm0x, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %nwrv1, i32 %uvs, i32 %nww1_c, i32 %nwh1_c, ptr %tmp1, i32 4, i32 4, i32 %nwbx1c, i32 %nwby1c, i32 %ncm1y, i32 %ncm1x, i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %npdv, i32 %dst_uvs, ptr %tmp0, ptr %tmp1, i32 4, i32 4)
  br label %nr_ox_e

nr_ox_e:
  %ni_n  = add nuw nsw i32 %ni_c, 1
  %nox_n = add nuw nsw i32 %nox, %bs
  br label %nr_ox_l

nr_oy_e:
  %ni_x   = phi i32 [ %ni_c, %nr_ox_l ]
  %sd0x_x = phi i32 [ %sd0x_c, %nr_ox_l ]
  %sd0y_x = phi i32 [ %sd0y_c, %nr_ox_l ]
  %sd1x_x = phi i32 [ %sd1x_c, %nr_ox_l ]
  %sd1y_x = phi i32 [ %sd1y_c, %nr_ox_l ]
  %noy_n  = add nuw nsw i32 %noy, %bs
  br label %nr_oy_l

nr_after_sub:
  ; For BS_8x8 (bs == 4): write 4-subblock averaged temporal MV to rmv_grid!
  %nr_rg4 = and i1 %is_8x8, %do_rg
  br i1 %nr_rg4, label %nr_rg_wr4, label %noref_sx_e

nr_rg_wr4:
  %m0r_x8 = shl i32 %mv0_r8, 3
  %m0c_x8 = shl i32 %mv0_c8, 3
  %m1r_x8 = shl i32 %mv1_r8, 3
  %m1c_x8 = shl i32 %mv1_c8, 3
  %gt_0y  = icmp sgt i32 %sd0y_y, 0
  %gt_0x  = icmp sgt i32 %sd0x_y, 0
  %gt_1y  = icmp sgt i32 %sd1y_y, 0
  %gt_1x  = icmp sgt i32 %sd1x_y, 0
  %bi_0y  = zext i1 %gt_0y to i32
  %bi_0x  = zext i1 %gt_0x to i32
  %bi_1y  = zext i1 %gt_1y to i32
  %bi_1x  = zext i1 %gt_1x to i32
  %a0y_0  = add i32 %m0r_x8, %sd0y_y
  %a0y_1  = add i32 %a0y_0, 3
  %a0y_2  = add i32 %a0y_1, %bi_0y
  %a0y    = ashr i32 %a0y_2, 3
  %a0x_0  = add i32 %m0c_x8, %sd0x_y
  %a0x_1  = add i32 %a0x_0, 3
  %a0x_2  = add i32 %a0x_1, %bi_0x
  %a0x    = ashr i32 %a0x_2, 3
  %a1y_0  = add i32 %m1r_x8, %sd1y_y
  %a1y_1  = add i32 %a1y_0, 3
  %a1y_2  = add i32 %a1y_1, %bi_1y
  %a1y    = ashr i32 %a1y_2, 3
  %a1x_0  = add i32 %m1c_x8, %sd1x_y
  %a1x_1  = add i32 %a1x_0, 3
  %a1x_2  = add i32 %a1x_1, %bi_1x
  %a1x    = ashr i32 %a1x_2, 3
  %qpk0_l = and i32 %a0y, 65535
  %qpk0_h = shl i32 %a0x, 16
  %qpk0   = or i32 %qpk0_l, %qpk0_h
  %qpk1_l = and i32 %a1y, 65535
  %qpk1_h = shl i32 %a1x, 16
  %qpk1   = or i32 %qpk1_l, %qpk1_h
  %qpk0_6 = zext i32 %qpk0 to i64
  %qpk1_6 = zext i32 %qpk1 to i64
  %qpk1_s = shl i64 %qpk1_6, 32
  %qpk_b  = or i64 %qpk0_6, %qpk1_s
  %qgy8   = lshr i32 %by, 3
  %qgx8   = lshr i32 %bx, 3
  %qgy64  = sext i32 %qgy8 to i64
  %qgx64  = sext i32 %qgx8 to i64
  %qgro   = mul i64 %qgy64, %iw8_64
  %qgo    = add i64 %qgro, %qgx64
  %qpg    = getelementptr inbounds i64, ptr %rmv_grid, i64 %qgo
  store i64 %qpk_b, ptr %qpg, align 8
  br label %noref_sx_e

noref_sx_e:
  %nx_n = add nuw nsw i32 %nx, %sw
  br label %noref_sx_l

sy_e:
  %y_n = add nuw nsw i32 %y, %sh
  br label %sy_l

exit:
  ret void
}

; =============================================================================
; Normative AV2 Chroma NS_WIENER Loop Restoration (18-tap: 6 self-UV + 12 Y->UV)
; Exact match to dav2d/src/looprestoration_tmpl.c:329-510 & lr_apply_tmpl.c
; Zero-libc, WASM-clean pure LLVM 23 IR.
; =============================================================================

@avm_ns_uv_y_dy = private constant [12 x i32] [
  i32 1, i32 -1, i32 0, i32 0, i32 1, i32 -1, i32 -1, i32 1, i32 2, i32 -2, i32 0, i32 0
], align 4
@avm_ns_uv_y_dx = private constant [12 x i32] [
  i32 0, i32 0, i32 1, i32 -1, i32 1, i32 -1, i32 1, i32 -1, i32 0, i32 0, i32 2, i32 -2
], align 4
@avm_ns_uv_min = private constant [10 x i32] [
  i32 -24, i32 -24, i32 -14, i32 -14, i32 -16, i32 -16, i32 -16, i32 -16, i32 -16, i32 -16
], align 4
@avm_ns_uv_max = private constant [10 x i32] [
  i32 39, i32 39, i32 17, i32 17, i32 15, i32 15, i32 15, i32 15, i32 15, i32 15
], align 4

; Copy ONLY the 4 post-deblock chroma boundary rows per 32px SB (32*k - 6 .. 32*k - 3)
define void @avm_v15_copy_lr_lpf_rows_uv(ptr %dst_lpf, ptr %src_uv, i32 %stride, i32 %uv_h) {
entry:
  %h31   = add i32 %uv_h, 31
  %sb32h = lshr i32 %h31, 5
  %st64  = sext i32 %stride to i64
  br label %lp
lp:
  %k    = phi i32 [ 1, %entry ], [ %kn, %nxt ]
  %done = icmp sgt i32 %k, %sb32h
  br i1 %done, label %ret_now, label %body
body:
  %k32  = shl i32 %k, 5
  %y0   = sub i32 %k32, 6
  %y1_0 = add i32 %y0, 4
  %y1   = call i32 @llvm.smin.i32(i32 %y1_0, i32 %uv_h)
  %cnt  = sub i32 %y1, %y0
  %ok   = icmp sgt i32 %cnt, 0
  br i1 %ok, label %do_cp, label %nxt
do_cp:
  %y0_64 = sext i32 %y0 to i64
  %cnt64 = zext i32 %cnt to i64
  %off   = mul i64 %y0_64, %st64
  %len   = mul i64 %cnt64, %st64
  %ps    = getelementptr inbounds i8, ptr %src_uv, i64 %off
  %pd    = getelementptr inbounds i8, ptr %dst_lpf, i64 %off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %len, i1 false)
  br label %nxt
nxt:
  %kn = add nuw nsw i32 %k, 1
  br label %lp
ret_now:
  ret void
}

; Resolve chroma row pointer for row ry within stripe [cy0, cy1) (exact dav2d wiener_uv_chroma_c)
define internal ptr @ns_wiener_uv_row_ptr(ptr %cdef_uv, ptr %lpf_uv, i64 %st64, i32 %uv_h,
                                          i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %ry) {
entry:
  %lt0 = icmp slt i32 %ry, %cy0
  br i1 %lt0, label %top_b, label %chk_bot
top_b:
  %tm0 = icmp eq i32 %tm, 0
  br i1 %tm0, label %t_clamp, label %t_src
t_clamp:
  %c0_64 = sext i32 %cy0 to i64
  %off_c0 = mul i64 %c0_64, %st64
  %p_c0 = getelementptr inbounds i8, ptr %cdef_uv, i64 %off_c0
  ret ptr %p_c0
t_src:
  %t_int = icmp eq i32 %tm, 2
  %t_base = select i1 %t_int, ptr %cdef_uv, ptr %lpf_uv
  %ry_c0 = call i32 @llvm.smax.i32(i32 %ry, i32 0)
  %ry_64 = sext i32 %ry_c0 to i64
  %off_t = mul i64 %ry_64, %st64
  %p_t   = getelementptr inbounds i8, ptr %t_base, i64 %off_t
  ret ptr %p_t
chk_bot:
  %ge1 = icmp sge i32 %ry, %cy1
  br i1 %ge1, label %bot_b, label %in_s
bot_b:
  %bm0 = icmp eq i32 %bm, 0
  br i1 %bm0, label %b_clamp, label %b_src
b_clamp:
  %cm1 = sub i32 %cy1, 1
  %cm1_64 = sext i32 %cm1 to i64
  %off_cm = mul i64 %cm1_64, %st64
  %p_cm = getelementptr inbounds i8, ptr %cdef_uv, i64 %off_cm
  ret ptr %p_cm
b_src:
  %b_int = icmp eq i32 %bm, 2
  %b_base = select i1 %b_int, ptr %cdef_uv, ptr %lpf_uv
  %hm1 = sub i32 %uv_h, 1
  %ry_cb = call i32 @llvm.smin.i32(i32 %ry, i32 %hm1)
  %ryb64 = sext i32 %ry_cb to i64
  %off_b = mul i64 %ryb64, %st64
  %p_b   = getelementptr inbounds i8, ptr %b_base, i64 %off_b
  ret ptr %p_b
in_s:
  %ri64 = sext i32 %ry to i64
  %off_i = mul i64 %ri64, %st64
  %p_i   = getelementptr inbounds i8, ptr %cdef_uv, i64 %off_i
  ret ptr %p_i
}

; Fast helper: downsample one 4:2:0 luma row for chroma cols [cx0-2 .. cx1+1] into dst_buf[0 .. cw+3] (offset +2 = cx0)
define internal void @ns_wiener_uv_luma_row(ptr %dst_buf, ptr %cdef_y, ptr %lpf_y, i64 %yst64,
                                            i32 %uv_w, i32 %cx0, i32 %cx1,
                                            i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %ry) {
entry:
  %lt0 = icmp slt i32 %ry, %cy0
  br i1 %lt0, label %top_b, label %chk_bot
top_b:
  %tm0 = icmp eq i32 %tm, 0
  br i1 %tm0, label %t_clamp, label %t_src
t_clamp:
  %y_tc = shl i32 %cy0, 1
  br label %r_cdef
t_src:
  %t_int = icmp eq i32 %tm, 2
  br i1 %t_int, label %t_int_p, label %t_lpf_p
t_int_p:
  %y_ti = shl i32 %ry, 1
  br label %r_cdef
t_lpf_p:
  %ly_t0  = shl i32 %cy0, 1
  %ly_tm2 = sub i32 %ly_t0, 2
  %diff_t = sub i32 %cy0, %ry
  %is_tm2 = icmp sge i32 %diff_t, 2
  %ly_r2a = add i32 %ly_tm2, 1
  %ly_r2  = select i1 %is_tm2, i32 %ly_tm2, i32 %ly_r2a
  br label %r_lpf
chk_bot:
  %ge1 = icmp sge i32 %ry, %cy1
  br i1 %ge1, label %bot_b, label %in_s
bot_b:
  %bm0 = icmp eq i32 %bm, 0
  br i1 %bm0, label %b_clamp, label %b_src
b_clamp:
  %cm1 = sub i32 %cy1, 1
  %y_bc = shl i32 %cm1, 1
  br label %r_cdef
b_src:
  %b_int = icmp eq i32 %bm, 2
  br i1 %b_int, label %b_int_p, label %b_lpf_p
b_int_p:
  %y_bi = shl i32 %ry, 1
  br label %r_cdef
b_lpf_p:
  %ly_b0  = shl i32 %cy1, 1
  %ly_bp1 = add i32 %ly_b0, 1
  %is_bp1 = icmp sgt i32 %ry, %cy1
  %ly_br1 = select i1 %is_bp1, i32 %ly_bp1, i32 %ly_b0
  br label %r_lpf
in_s:
  %y_in = shl i32 %ry, 1
  br label %r_cdef
r_cdef:
  %yc0 = phi i32 [ %y_tc, %t_clamp ], [ %y_ti, %t_int_p ], [ %y_bc, %b_clamp ], [ %y_bi, %b_int_p ], [ %y_in, %in_s ]
  %yc1 = add i32 %yc0, 1
  br label %do_row
r_lpf:
  %yl0 = phi i32 [ %ly_tm2, %t_lpf_p ], [ %ly_br1, %b_lpf_p ]
  %yl1 = phi i32 [ %ly_r2,  %t_lpf_p ], [ %ly_bp1, %b_lpf_p ]
  br label %do_row
do_row:
  %base  = phi ptr [ %cdef_y, %r_cdef ], [ %lpf_y, %r_lpf ]
  %r0    = phi i32 [ %yc0, %r_cdef ], [ %yl0, %r_lpf ]
  %r1    = phi i32 [ %yc1, %r_cdef ], [ %yl1, %r_lpf ]
  %r0_64 = sext i32 %r0 to i64
  %r1_64 = sext i32 %r1 to i64
  %o0    = mul i64 %r0_64, %yst64
  %o1    = mul i64 %r1_64, %yst64
  %p0    = getelementptr inbounds i8, ptr %base, i64 %o0
  %p1    = getelementptr inbounds i8, ptr %base, i64 %o1
  %uwm1  = sub i32 %uv_w, 1
  %x_s   = sub i32 %cx0, 2
  %x_e   = add i32 %cx1, 2
  br label %lp
lp:
  %rx = phi i32 [ %x_s, %do_row ], [ %rxn, %lp ]
  %bi = phi i64 [ 0, %do_row ], [ %bin, %lp ]
  %cx_a = call i32 @llvm.smax.i32(i32 %rx, i32 0)
  %cx_b = call i32 @llvm.smin.i32(i32 %cx_a, i32 %uwm1)
  %x2   = shl i32 %cx_b, 1
  %x2_6 = zext i32 %x2 to i64
  %x2p1 = add nuw nsw i64 %x2_6, 1
  %q00  = getelementptr inbounds i8, ptr %p0, i64 %x2_6
  %q01  = getelementptr inbounds i8, ptr %p0, i64 %x2p1
  %q10  = getelementptr inbounds i8, ptr %p1, i64 %x2_6
  %q11  = getelementptr inbounds i8, ptr %p1, i64 %x2p1
  %v00  = load i8, ptr %q00, align 1
  %v01  = load i8, ptr %q01, align 1
  %v10  = load i8, ptr %q10, align 1
  %v11  = load i8, ptr %q11, align 1
  %i00  = zext i8 %v00 to i32
  %i01  = zext i8 %v01 to i32
  %i10  = zext i8 %v10 to i32
  %i11  = zext i8 %v11 to i32
  %s0   = add i32 %i00, %i01
  %s1   = add i32 %i10, %i11
  %s2   = add i32 %s0, %s1
  %avg  = lshr i32 %s2, 2
  %avg8 = trunc i32 %avg to i8
  %pd   = getelementptr inbounds i8, ptr %dst_buf, i64 %bi
  store i8 %avg8, ptr %pd, align 1
  %rxn  = add nsw i32 %rx, 1
  %bin  = add nuw nsw i64 %bi, 1
  %cont = icmp slt i32 %rxn, %x_e
  br i1 %cont, label %lp, label %ret_now
ret_now:
  ret void
}

; Apply AV2 Chroma NS_WIENER to chroma stripe [cy0, cy1) x [cx0, cx1) (cx1 - cx0 <= 32, zero calls in inner x-loop!)
define internal void @ns_wiener_uv_stripe_8bit(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv,
                                               ptr %cdef_y, ptr %lpf_y,
                                               i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h,
                                               i32 %cx0, i32 %cx1, i32 %cy0, i32 %cy1,
                                               i32 %tm, i32 %bm, ptr %flt18, i32 %has_luma) {
entry:
  %lbuf = alloca [5 x [40 x i8]], align 16
  %ust64 = sext i32 %uv_st to i64
  %yst64 = sext i32 %y_st to i64
  %uwm1  = sub i32 %uv_w, 1
  ; Load 6 self-UV taps + 4 primary Y->UV taps
  %pf0 = getelementptr inbounds i8, ptr %flt18, i64 0
  %pf1 = getelementptr inbounds i8, ptr %flt18, i64 1
  %pf2 = getelementptr inbounds i8, ptr %flt18, i64 2
  %pf3 = getelementptr inbounds i8, ptr %flt18, i64 3
  %pf4 = getelementptr inbounds i8, ptr %flt18, i64 4
  %pf5 = getelementptr inbounds i8, ptr %flt18, i64 5
  %pf6 = getelementptr inbounds i8, ptr %flt18, i64 6
  %pf7 = getelementptr inbounds i8, ptr %flt18, i64 7
  %pf8 = getelementptr inbounds i8, ptr %flt18, i64 8
  %pf9 = getelementptr inbounds i8, ptr %flt18, i64 9
  %f0_8 = load i8, ptr %pf0, align 1
  %f1_8 = load i8, ptr %pf1, align 1
  %f2_8 = load i8, ptr %pf2, align 1
  %f3_8 = load i8, ptr %pf3, align 1
  %f4_8 = load i8, ptr %pf4, align 1
  %f5_8 = load i8, ptr %pf5, align 1
  %f6_8 = load i8, ptr %pf6, align 1
  %f7_8 = load i8, ptr %pf7, align 1
  %f8_8 = load i8, ptr %pf8, align 1
  %f9_8 = load i8, ptr %pf9, align 1
  %f0 = sext i8 %f0_8 to i32
  %f1 = sext i8 %f1_8 to i32
  %f2 = sext i8 %f2_8 to i32
  %f3 = sext i8 %f3_8 to i32
  %f4 = sext i8 %f4_8 to i32
  %f5 = sext i8 %f5_8 to i32
  %f6 = sext i8 %f6_8 to i32
  %f7 = sext i8 %f7_8 to i32
  %f8 = sext i8 %f8_8 to i32
  %f9 = sext i8 %f9_8 to i32
  %do_luma = icmp ne i32 %has_luma, 0
  ; Check if taps 10..17 are all zero (fast 4-tap luma path vs full 12-tap luma path)
  %p_f10 = getelementptr inbounds i8, ptr %flt18, i64 10
  %p_f11 = getelementptr inbounds i8, ptr %flt18, i64 11
  %p_f12 = getelementptr inbounds i8, ptr %flt18, i64 12
  %p_f13 = getelementptr inbounds i8, ptr %flt18, i64 13
  %p_f14 = getelementptr inbounds i8, ptr %flt18, i64 14
  %p_f15 = getelementptr inbounds i8, ptr %flt18, i64 15
  %p_f16 = getelementptr inbounds i8, ptr %flt18, i64 16
  %p_f17 = getelementptr inbounds i8, ptr %flt18, i64 17
  %v10 = load i8, ptr %p_f10, align 1
  %v11 = load i8, ptr %p_f11, align 1
  %v12 = load i8, ptr %p_f12, align 1
  %v13 = load i8, ptr %p_f13, align 1
  %v14 = load i8, ptr %p_f14, align 1
  %v15 = load i8, ptr %p_f15, align 1
  %v16 = load i8, ptr %p_f16, align 1
  %v17 = load i8, ptr %p_f17, align 1
  %or_a = or i8 %v10, %v11
  %or_b = or i8 %v12, %v13
  %or_c = or i8 %v14, %v15
  %or_d = or i8 %v16, %v17
  %or_e = or i8 %or_a, %or_b
  %or_f = or i8 %or_c, %or_d
  %or_g = or i8 %or_e, %or_f
  %has_ext_l = icmp ne i8 %or_g, 0
  %f10 = sext i8 %v10 to i32
  %f11 = sext i8 %v11 to i32
  %f12 = sext i8 %v12 to i32
  %f13 = sext i8 %v13 to i32
  %f14 = sext i8 %v14 to i32
  %f15 = sext i8 %v15 to i32
  %f16 = sext i8 %v16 to i32
  %f17 = sext i8 %v17 to i32
  ; Pre-seed rolling luma rows 0..3 for cy0-2, cy0-1, cy0, cy0+1 if do_luma!
  %lb0 = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 0, i64 0
  %lb1 = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 1, i64 0
  %lb2 = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 2, i64 0
  %lb3 = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 3, i64 0
  br i1 %do_luma, label %pre_luma, label %yl

pre_luma:
  %cy0_m2 = sub i32 %cy0, 2
  %cy0_m1 = sub i32 %cy0, 1
  %cy0_p1 = add i32 %cy0, 1
  call void @ns_wiener_uv_luma_row(ptr %lb0, ptr %cdef_y, ptr %lpf_y, i64 %yst64, i32 %uv_w, i32 %cx0, i32 %cx1, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cy0_m2)
  call void @ns_wiener_uv_luma_row(ptr %lb1, ptr %cdef_y, ptr %lpf_y, i64 %yst64, i32 %uv_w, i32 %cx0, i32 %cx1, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cy0_m1)
  call void @ns_wiener_uv_luma_row(ptr %lb2, ptr %cdef_y, ptr %lpf_y, i64 %yst64, i32 %uv_w, i32 %cx0, i32 %cx1, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cy0)
  call void @ns_wiener_uv_luma_row(ptr %lb3, ptr %cdef_y, ptr %lpf_y, i64 %yst64, i32 %uv_w, i32 %cx0, i32 %cx1, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cy0_p1)
  br label %yl

yl:
  %cy   = phi i32 [ %cy0, %entry ], [ %cy0, %pre_luma ], [ %cyn, %ye ]
  %lrot = phi i32 [ 0, %entry ], [ 0, %pre_luma ], [ %lrot_n, %ye ]
  %yd = icmp sge i32 %cy, %cy1
  br i1 %yd, label %done, label %yb

yb:
  %cym2 = sub i32 %cy, 2
  %cym1 = sub i32 %cy, 1
  %cyp1 = add i32 %cy, 1
  %cyp2 = add i32 %cy, 2
  %rm2 = call ptr @ns_wiener_uv_row_ptr(ptr %cdef_uv, ptr %lpf_uv, i64 %ust64, i32 %uv_h, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cym2)
  %rm1 = call ptr @ns_wiener_uv_row_ptr(ptr %cdef_uv, ptr %lpf_uv, i64 %ust64, i32 %uv_h, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cym1)
  %r0  = call ptr @ns_wiener_uv_row_ptr(ptr %cdef_uv, ptr %lpf_uv, i64 %ust64, i32 %uv_h, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cy)
  %rp1 = call ptr @ns_wiener_uv_row_ptr(ptr %cdef_uv, ptr %lpf_uv, i64 %ust64, i32 %uv_h, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cyp1)
  %rp2 = call ptr @ns_wiener_uv_row_ptr(ptr %cdef_uv, ptr %lpf_uv, i64 %ust64, i32 %uv_h, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cyp2)
  %cy64 = sext i32 %cy to i64
  %doff = mul i64 %cy64, %ust64
  %drow = getelementptr inbounds i8, ptr %dst_uv, i64 %doff
  %lr0_i = add i32 %lrot, 0
  %lr1_i = add i32 %lrot, 1
  %lr2_i = add i32 %lrot, 2
  %lr3_i = add i32 %lrot, 3
  %lr4_i = add i32 %lrot, 4
  %lr0_m = urem i32 %lr0_i, 5
  %lr1_m = urem i32 %lr1_i, 5
  %lr2_m = urem i32 %lr2_i, 5
  %lr3_m = urem i32 %lr3_i, 5
  %lr4_m = urem i32 %lr4_i, 5
  %lr0_6 = zext i32 %lr0_m to i64
  %lr1_6 = zext i32 %lr1_m to i64
  %lr2_6 = zext i32 %lr2_m to i64
  %lr3_6 = zext i32 %lr3_m to i64
  %lr4_6 = zext i32 %lr4_m to i64
  %lm2   = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 %lr0_6, i64 0
  %lm1   = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 %lr1_6, i64 0
  %l0    = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 %lr2_6, i64 0
  %lp1   = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 %lr3_6, i64 0
  %lp2   = getelementptr inbounds [5 x [40 x i8]], ptr %lbuf, i64 0, i64 %lr4_6, i64 0
  br i1 %do_luma, label %fill_lp2, label %xl

fill_lp2:
  call void @ns_wiener_uv_luma_row(ptr %lp2, ptr %cdef_y, ptr %lpf_y, i64 %yst64, i32 %uv_w, i32 %cx0, i32 %cx1, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, i32 %cyp2)
  br label %xl

xl:
  %cx = phi i32 [ %cx0, %yb ], [ %cx0, %fill_lp2 ], [ %cxn, %xe ]
  %lx = phi i64 [ 2, %yb ], [ 2, %fill_lp2 ], [ %lxn, %xe ]
  %xd = icmp sge i32 %cx, %cx1
  br i1 %xd, label %ye, label %xb

xb:
  %xm2_0 = sub i32 %cx, 2
  %xm1_0 = sub i32 %cx, 1
  %xp1_0 = add i32 %cx, 1
  %xp2_0 = add i32 %cx, 2
  %xm2 = call i32 @llvm.smax.i32(i32 %xm2_0, i32 0)
  %xm1 = call i32 @llvm.smax.i32(i32 %xm1_0, i32 0)
  %xp1 = call i32 @llvm.smin.i32(i32 %xp1_0, i32 %uwm1)
  %xp2 = call i32 @llvm.smin.i32(i32 %xp2_0, i32 %uwm1)
  %cx64  = zext i32 %cx to i64
  %xm2_6 = zext i32 %xm2 to i64
  %xm1_6 = zext i32 %xm1 to i64
  %xp1_6 = zext i32 %xp1 to i64
  %xp2_6 = zext i32 %xp2 to i64
  %pm = getelementptr inbounds i8, ptr %r0, i64 %cx64
  %m8 = load i8, ptr %pm, align 1
  %m  = zext i8 %m8 to i32
  %m2 = shl i32 %m, 1
  %p0a = getelementptr inbounds i8, ptr %rp1, i64 %cx64
  %p0b = getelementptr inbounds i8, ptr %rm1, i64 %cx64
  %v0a = load i8, ptr %p0a, align 1
  %v0b = load i8, ptr %p0b, align 1
  %z0a = zext i8 %v0a to i32
  %z0b = zext i8 %v0b to i32
  %d0a = add i32 %z0a, %z0b
  %d0  = sub i32 %d0a, %m2
  %p1a = getelementptr inbounds i8, ptr %r0, i64 %xp1_6
  %p1b = getelementptr inbounds i8, ptr %r0, i64 %xm1_6
  %v1a = load i8, ptr %p1a, align 1
  %v1b = load i8, ptr %p1b, align 1
  %z1a = zext i8 %v1a to i32
  %z1b = zext i8 %v1b to i32
  %d1a = add i32 %z1a, %z1b
  %d1  = sub i32 %d1a, %m2
  %p2a = getelementptr inbounds i8, ptr %rp1, i64 %xp1_6
  %p2b = getelementptr inbounds i8, ptr %rm1, i64 %xm1_6
  %v2a = load i8, ptr %p2a, align 1
  %v2b = load i8, ptr %p2b, align 1
  %z2a = zext i8 %v2a to i32
  %z2b = zext i8 %v2b to i32
  %d2a = add i32 %z2a, %z2b
  %d2  = sub i32 %d2a, %m2
  %p3a = getelementptr inbounds i8, ptr %rm1, i64 %xp1_6
  %p3b = getelementptr inbounds i8, ptr %rp1, i64 %xm1_6
  %v3a = load i8, ptr %p3a, align 1
  %v3b = load i8, ptr %p3b, align 1
  %z3a = zext i8 %v3a to i32
  %z3b = zext i8 %v3b to i32
  %d3a = add i32 %z3a, %z3b
  %d3  = sub i32 %d3a, %m2
  %p4a = getelementptr inbounds i8, ptr %rp2, i64 %cx64
  %p4b = getelementptr inbounds i8, ptr %rm2, i64 %cx64
  %v4a = load i8, ptr %p4a, align 1
  %v4b = load i8, ptr %p4b, align 1
  %z4a = zext i8 %v4a to i32
  %z4b = zext i8 %v4b to i32
  %d4a = add i32 %z4a, %z4b
  %d4  = sub i32 %d4a, %m2
  %p5a = getelementptr inbounds i8, ptr %r0, i64 %xp2_6
  %p5b = getelementptr inbounds i8, ptr %r0, i64 %xm2_6
  %v5a = load i8, ptr %p5a, align 1
  %v5b = load i8, ptr %p5b, align 1
  %z5a = zext i8 %v5a to i32
  %z5b = zext i8 %v5b to i32
  %d5a = add i32 %z5a, %z5b
  %d5  = sub i32 %d5a, %m2
  %s_base = shl i32 %m, 7
  %t0 = mul i32 %d0, %f0
  %t1 = mul i32 %d1, %f1
  %t2 = mul i32 %d2, %f2
  %t3 = mul i32 %d3, %f3
  %t4 = mul i32 %d4, %f4
  %t5 = mul i32 %d5, %f5
  %sa = add i32 %s_base, %t0
  %sb = add i32 %sa, %t1
  %sc = add i32 %sb, %t2
  %sd = add i32 %sc, %t3
  %se = add i32 %sd, %t4
  %s_uv = add i32 %se, %t5
  br i1 %do_luma, label %luma_4, label %px_store

luma_4:
  %lxm1 = sub i64 %lx, 1
  %lxp1 = add nuw nsw i64 %lx, 1
  %plc  = getelementptr inbounds i8, ptr %l0,  i64 %lx
  %pld  = getelementptr inbounds i8, ptr %lp1, i64 %lx
  %plu  = getelementptr inbounds i8, ptr %lm1, i64 %lx
  %plr  = getelementptr inbounds i8, ptr %l0,  i64 %lxp1
  %pll  = getelementptr inbounds i8, ptr %l0,  i64 %lxm1
  %lc8  = load i8, ptr %plc, align 1
  %ld8  = load i8, ptr %pld, align 1
  %lu8  = load i8, ptr %plu, align 1
  %lr8  = load i8, ptr %plr, align 1
  %ll8  = load i8, ptr %pll, align 1
  %lc   = zext i8 %lc8 to i32
  %ldv  = zext i8 %ld8 to i32
  %luv  = zext i8 %lu8 to i32
  %lrv  = zext i8 %lr8 to i32
  %llv  = zext i8 %ll8 to i32
  %df6  = sub i32 %ldv, %lc
  %df7  = sub i32 %luv, %lc
  %df8  = sub i32 %lrv, %lc
  %df9  = sub i32 %llv, %lc
  %tl6  = mul i32 %df6, %f6
  %tl7  = mul i32 %df7, %f7
  %tl8  = mul i32 %df8, %f8
  %tl9  = mul i32 %df9, %f9
  %sl0  = add i32 %s_uv, %tl6
  %sl1  = add i32 %sl0,  %tl7
  %sl2  = add i32 %sl1,  %tl8
  %s_l4 = add i32 %sl2,  %tl9
  br i1 %has_ext_l, label %luma_ext, label %px_store

luma_ext:
  %lxm2 = sub i64 %lx, 2
  %lxp2 = add nuw nsw i64 %lx, 2
  %pe10 = getelementptr inbounds i8, ptr %lp1, i64 %lxp1
  %pe11 = getelementptr inbounds i8, ptr %lm1, i64 %lxm1
  %pe12 = getelementptr inbounds i8, ptr %lm1, i64 %lxp1
  %pe13 = getelementptr inbounds i8, ptr %lp1, i64 %lxm1
  %pe14 = getelementptr inbounds i8, ptr %lp2, i64 %lx
  %pe15 = getelementptr inbounds i8, ptr %lm2, i64 %lx
  %pe16 = getelementptr inbounds i8, ptr %l0,  i64 %lxp2
  %pe17 = getelementptr inbounds i8, ptr %l0,  i64 %lxm2
  %e10  = load i8, ptr %pe10, align 1
  %e11  = load i8, ptr %pe11, align 1
  %e12  = load i8, ptr %pe12, align 1
  %e13  = load i8, ptr %pe13, align 1
  %e14  = load i8, ptr %pe14, align 1
  %e15  = load i8, ptr %pe15, align 1
  %e16  = load i8, ptr %pe16, align 1
  %e17  = load i8, ptr %pe17, align 1
  %z10  = zext i8 %e10 to i32
  %z11  = zext i8 %e11 to i32
  %z12  = zext i8 %e12 to i32
  %z13  = zext i8 %e13 to i32
  %z14  = zext i8 %e14 to i32
  %z15  = zext i8 %e15 to i32
  %z16  = zext i8 %e16 to i32
  %z17  = zext i8 %e17 to i32
  %df10 = sub i32 %z10, %lc
  %df11 = sub i32 %z11, %lc
  %df12 = sub i32 %z12, %lc
  %df13 = sub i32 %z13, %lc
  %df14 = sub i32 %z14, %lc
  %df15 = sub i32 %z15, %lc
  %df16 = sub i32 %z16, %lc
  %df17 = sub i32 %z17, %lc
  %tl10 = mul i32 %df10, %f10
  %tl11 = mul i32 %df11, %f11
  %tl12 = mul i32 %df12, %f12
  %tl13 = mul i32 %df13, %f13
  %tl14 = mul i32 %df14, %f14
  %tl15 = mul i32 %df15, %f15
  %tl16 = mul i32 %df16, %f16
  %tl17 = mul i32 %df17, %f17
  %sx0  = add i32 %s_l4, %tl10
  %sx1  = add i32 %sx0,  %tl11
  %sx2  = add i32 %sx1,  %tl12
  %sx3  = add i32 %sx2,  %tl13
  %sx4  = add i32 %sx3,  %tl14
  %sx5  = add i32 %sx4,  %tl15
  %sx6  = add i32 %sx5,  %tl16
  %s_l12 = add i32 %sx6, %tl17
  br label %px_store

px_store:
  %s_fin = phi i32 [ %s_uv, %xb ], [ %s_l4, %luma_4 ], [ %s_l12, %luma_ext ]
  %sr  = add i32 %s_fin, 64
  %sv  = ashr i32 %sr, 7
  %sc0 = call i32 @llvm.smax.i32(i32 %sv, i32 0)
  %sc1 = call i32 @llvm.smin.i32(i32 %sc0, i32 255)
  %sb8 = trunc i32 %sc1 to i8
  %pdst = getelementptr inbounds i8, ptr %drow, i64 %cx64
  store i8 %sb8, ptr %pdst, align 1
  br label %xe

xe:
  %cxn = add nuw nsw i32 %cx, 1
  %lxn = add nuw nsw i64 %lx, 1
  br label %xl

ye:
  %cyn = add nuw nsw i32 %cy, 1
  %lrot_1 = add nuw nsw i32 %lrot, 1
  %lrot_5 = icmp eq i32 %lrot_1, 5
  %lrot_n = select i1 %lrot_5, i32 0, i32 %lrot_1
  br label %yl

done:
  ret void
}

define internal void @ns_wiener_apply_stripe_units_uv(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv,
                                                      ptr %cdef_y, ptr %lpf_y,
                                                      i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h,
                                                      i32 %cy0, i32 %cy1, i32 %row_cy,
                                                      i32 %tm, i32 %bm, ptr %flt18, i32 %has_luma,
                                                      ptr %unit_on, i32 %unit_sz_log2,
                                                      i32 %tile_cys, i32 %tile_cye) {
entry:
  %usz = shl i32 1, %unit_sz_log2
  %half = lshr i32 %usz, 1
  %umask = sub i32 %usz, 1
  %numask = xor i32 %umask, -1
  %dy_t = sub i32 %row_cy, %tile_cys
  %dy_al = and i32 %dy_t, %numask
  %ay0 = add i32 %tile_cys, %dy_al
  %ay_gt = icmp sgt i32 %ay0, %tile_cys
  %ay_hp = add i32 %ay0, %half
  %ay_ov = icmp sgt i32 %ay_hp, %tile_cye
  %ay_sh = and i1 %ay_gt, %ay_ov
  %ay_sub = sub i32 %ay0, %usz
  %ay = select i1 %ay_sh, i32 %ay_sub, i32 %ay0
  ; Unit grid index matches avm_dec_sb_restoration: (uy << 6) | ux (stride 64!)
  %uy = lshr i32 %ay, 5
  %u_row = shl i32 %uy, 6
  %ust64 = sext i32 %uv_st to i64
  br label %xl

xl:
  %cx = phi i32 [ 0, %entry ], [ %cxn, %x_next ]
  %xd = icmp sge i32 %cx, %uv_w
  br i1 %xd, label %done, label %xb

xb:
  %cxn0 = add i32 %cx, 32
  %cxn = call i32 @llvm.smin.i32(i32 %cxn0, i32 %uv_w)
  %ax0 = and i32 %cx, %numask
  %ax_gt = icmp sgt i32 %ax0, 0
  %ax_hp = add i32 %ax0, %half
  %ax_ov = icmp sgt i32 %ax_hp, %uv_w
  %ax_sh = and i1 %ax_gt, %ax_ov
  %ax_sub = sub i32 %ax0, %usz
  %ax = select i1 %ax_sh, i32 %ax_sub, i32 %ax0
  %ux = lshr i32 %ax, 5
  %uidx = add i32 %u_row, %ux
  %has_uo = icmp ne ptr %unit_on, null
  br i1 %has_uo, label %ld_uo, label %do_flt
ld_uo:
  %u64 = zext i32 %uidx to i64
  %pu = getelementptr inbounds i8, ptr %unit_on, i64 %u64
  %uv = load i8, ptr %pu, align 1
  %is_on = icmp ne i8 %uv, 0
  br i1 %is_on, label %do_flt, label %do_cpy

do_flt:
  call void @ns_wiener_uv_stripe_8bit(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv, ptr %cdef_y, ptr %lpf_y, i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h, i32 %cx, i32 %cxn, i32 %cy0, i32 %cy1, i32 %tm, i32 %bm, ptr %flt18, i32 %has_luma)
  br label %x_next

do_cpy:
  %cw = sub i32 %cxn, %cx
  %cw64 = zext i32 %cw to i64
  %cx64 = zext i32 %cx to i64
  br label %cp_l

cp_l:
  %cy = phi i32 [ %cy0, %do_cpy ], [ %cyn, %cp_l ]
  %cy64 = sext i32 %cy to i64
  %roff = mul i64 %cy64, %ust64
  %poff = add i64 %roff, %cx64
  %ps = getelementptr inbounds i8, ptr %cdef_uv, i64 %poff
  %pd = getelementptr inbounds i8, ptr %dst_uv, i64 %poff
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %cw64, i1 false)
  %cyn = add nuw nsw i32 %cy, 1
  %cyc = icmp slt i32 %cyn, %cy1
  br i1 %cyc, label %cp_l, label %x_next

x_next:
  br label %xl

done:
  ret void
}

; Spec-exact band-parallel AV2 Chroma NS_WIENER Filter (4:2:0) for 32px chroma SB rows [sb_r0, sb_r1)
define void @avm_v15_ns_wiener_band_uv_8bit(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv,
                                            ptr %cdef_y, ptr %lpf_y,
                                            i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h,
                                            ptr %flt18, ptr %unit_on, i32 %unit_sz_uv_log2,
                                            ptr %tile_rows_sb, i32 %n_tile_rows,
                                            i32 %sb_r0, i32 %sb_r1) {
entry:
  ; Check if any luma-to-chroma tap [6..17] is non-zero
  br label %chk_lt
chk_lt:
  %li = phi i32 [ 6, %entry ], [ %lin, %chk_lt_b ]
  %lt18 = icmp slt i32 %li, 18
  br i1 %lt18, label %chk_lt_b, label %lt_done
chk_lt_b:
  %li64 = zext i32 %li to i64
  %plf  = getelementptr inbounds i8, ptr %flt18, i64 %li64
  %lfv  = load i8, ptr %plf, align 1
  %lnz  = icmp ne i8 %lfv, 0
  %lin  = add nuw nsw i32 %li, 1
  br i1 %lnz, label %lt_done, label %chk_lt
lt_done:
  %has_luma = phi i32 [ 0, %chk_lt ], [ 1, %chk_lt_b ]

  %h31    = add i32 %uv_h, 31
  %sb64h  = lshr i32 %h31, 5
  %sb_end = call i32 @llvm.smin.i32(i32 %sb_r1, i32 %sb64h)
  %has_tr0 = icmp ne ptr %tile_rows_sb, null
  br i1 %has_tr0, label %find_t, label %sb_start
find_t:
  %ft = phi i32 [ 0, %lt_done ], [ %ft_n, %find_t_c ]
  %ft_n = add nuw nsw i32 %ft, 1
  %ft_lt = icmp slt i32 %ft_n, %n_tile_rows
  br i1 %ft_lt, label %find_t_c, label %sb_start
find_t_c:
  %ftn64 = zext i32 %ft_n to i64
  %p_ft = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %ftn64
  %ft_sb = load i32, ptr %p_ft, align 4
  %ft_ge = icmp sge i32 %sb_r0, %ft_sb
  br i1 %ft_ge, label %find_t, label %sb_start
sb_start:
  %tidx_init = phi i32 [ 0, %lt_done ], [ %ft, %find_t ], [ %ft, %find_t_c ]
  br label %sb_l

sb_l:
  %by64 = phi i32 [ %sb_r0, %sb_start ], [ %by64_n, %sb_next ]
  %tidx = phi i32 [ %tidx_init, %sb_start ], [ %tidx_n, %sb_next ]
  %sbd  = icmp sge i32 %by64, %sb_end
  br i1 %sbd, label %done, label %sb_prep

sb_prep:
  %has_tr = icmp ne ptr %tile_rows_sb, null
  br i1 %has_tr, label %chk_tr, label %no_tr

chk_tr:
  %tp1 = add i32 %tidx, 1
  %tp1_lt = icmp slt i32 %tp1, %n_tile_rows
  br i1 %tp1_lt, label %chk_tr_ld, label %tr_cur
chk_tr_ld:
  %tp1_64 = zext i32 %tp1 to i64
  %p_tsb = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tp1_64
  %tsb_next = load i32, ptr %p_tsb, align 4
  %is_new_t = icmp eq i32 %by64, %tsb_next
  %tidx_u = select i1 %is_new_t, i32 %tp1, i32 %tidx
  br label %tr_cur

tr_cur:
  %tidx_c = phi i32 [ %tidx, %chk_tr ], [ %tidx_u, %chk_tr_ld ]
  %tc64 = zext i32 %tidx_c to i64
  %tc1_64 = add nuw nsw i64 %tc64, 1
  %p_ts0 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tc64
  %p_ts1 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tc1_64
  %ts0_sb = load i32, ptr %p_ts0, align 4
  %ts1_sb = load i32, ptr %p_ts1, align 4
  %ts_gt0 = icmp sgt i32 %tidx_c, 0
  %ts_eq  = icmp eq i32 %by64, %ts0_sb
  %is_tstart = and i1 %ts_gt0, %ts_eq
  %ty_s = shl i32 %ts0_sb, 5
  %ty_e0 = shl i32 %ts1_sb, 5
  %ty_e = call i32 @llvm.smin.i32(i32 %ty_e0, i32 %uv_h)
  br label %tr_done

no_tr:
  br label %tr_done

tr_done:
  %tidx_n  = phi i32 [ %tidx_c, %tr_cur ], [ 0, %no_tr ]
  %is_ft   = phi i1 [ %is_tstart, %tr_cur ], [ false, %no_tr ]
  %tile_ys = phi i32 [ %ty_s, %tr_cur ], [ 0, %no_tr ]
  %tile_ye = phi i32 [ %ty_e, %tr_cur ], [ %uv_h, %no_tr ]

  %by_p1 = add i32 %by64, 1
  %not_last = icmp slt i32 %by_p1, %sb64h
  %nl_4 = select i1 %not_last, i32 4, i32 0
  %next_ry = shl i32 %by_p1, 5
  %rh0 = sub i32 %next_ry, %nl_4
  %row_h = call i32 @llvm.smin.i32(i32 %rh0, i32 %uv_h)
  %by_gt0 = icmp sgt i32 %by64, 0
  %off_y = select i1 %by_gt0, i32 4, i32 0
  %by_px = shl i32 %by64, 5
  %ys0 = sub i32 %by_px, %off_y
  %do_cap = and i1 %by_gt0, %is_ft
  br i1 %do_cap, label %emit_cap, label %emit_body

emit_cap:
  %pt_i = sub i32 %tidx_n, 1
  %pt_64 = zext i32 %pt_i to i64
  %pt1_64 = add nuw nsw i64 %pt_64, 1
  %p_pts0 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %pt_64
  %p_pts1 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %pt1_64
  %pts0 = load i32, ptr %p_pts0, align 4
  %pts1 = load i32, ptr %p_pts1, align 4
  %pty_s = shl i32 %pts0, 5
  %pty_e0 = shl i32 %pts1, 5
  %pty_e = call i32 @llvm.smin.i32(i32 %pty_e0, i32 %uv_h)
  call void @ns_wiener_apply_stripe_units_uv(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv, ptr %cdef_y, ptr %lpf_y, i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h, i32 %ys0, i32 %by_px, i32 %ys0, i32 1, i32 2, ptr %flt18, i32 %has_luma, ptr %unit_on, i32 %unit_sz_uv_log2, i32 %pty_s, i32 %pty_e)
  br label %emit_body

emit_body:
  %ys_b = phi i32 [ %ys0, %tr_done ], [ %by_px, %emit_cap ]
  %tm_use = select i1 %do_cap, i32 2, i32 1
  %tm_fin = select i1 %by_gt0, i32 %tm_use, i32 0
  %by_eq0 = icmp eq i32 %by64, 0
  %is_fsr = or i1 %by_eq0, %is_ft
  %max_sh = select i1 %is_fsr, i32 28, i32 32
  %sh_b = sub i32 %row_h, %ys_b
  %gt32 = icmp sgt i32 %sh_b, %max_sh
  br i1 %gt32, label %body_split, label %body_single

body_single:
  %bm_s = select i1 %not_last, i32 1, i32 0
  call void @ns_wiener_apply_stripe_units_uv(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv, ptr %cdef_y, ptr %lpf_y, i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h, i32 %ys_b, i32 %row_h, i32 %by_px, i32 %tm_fin, i32 %bm_s, ptr %flt18, i32 %has_luma, ptr %unit_on, i32 %unit_sz_uv_log2, i32 %tile_ys, i32 %tile_ye)
  br label %sb_next

body_split:
  %ymid = add i32 %ys_b, %max_sh
  call void @ns_wiener_apply_stripe_units_uv(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv, ptr %cdef_y, ptr %lpf_y, i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h, i32 %ys_b, i32 %ymid, i32 %by_px, i32 %tm_fin, i32 1, ptr %flt18, i32 %has_luma, ptr %unit_on, i32 %unit_sz_uv_log2, i32 %tile_ys, i32 %tile_ye)
  call void @ns_wiener_apply_stripe_units_uv(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv, ptr %cdef_y, ptr %lpf_y, i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h, i32 %ymid, i32 %row_h, i32 %by_px, i32 1, i32 0, ptr %flt18, i32 %has_luma, ptr %unit_on, i32 %unit_sz_uv_log2, i32 %tile_ys, i32 %tile_ye)
  br label %sb_next

sb_next:
  %by64_n = add nuw nsw i32 %by64, 1
  br label %sb_l

done:
  ret void
}

define void @avm_v15_ns_wiener_frame_uv_8bit(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv,
                                             ptr %cdef_y, ptr %lpf_y,
                                             i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h,
                                             ptr %flt18, ptr %unit_on, i32 %unit_sz_uv_log2,
                                             ptr %tile_rows_sb, i32 %n_tile_rows) {
entry:
  %h31   = add i32 %uv_h, 31
  %sb64h = lshr i32 %h31, 5
  call void @avm_v15_ns_wiener_band_uv_8bit(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv, ptr %cdef_y, ptr %lpf_y, i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h, ptr %flt18, ptr %unit_on, i32 %unit_sz_uv_log2, ptr %tile_rows_sb, i32 %n_tile_rows, i32 0, i32 %sb64h)
  ret void
}

; Fast Exact Least-Squares 10-tap Chroma NS_WIENER Solver (6 self-UV + 4 cross-channel Y->UV!)
; Subsamples 2x2 for <0.3ms solve on 960x540 chroma; returns 1 if SSE drops > 0.25% (writes out_flt18), else 0.
define i32 @avm_v15_ns_wiener_solve_uv_8bit(ptr %orig_uv, ptr %cdef_uv, ptr %cdef_y,
                                            i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h,
                                            ptr %out_flt18) {
entry:
  call void @llvm.memset.p0.i64(ptr align 1 %out_flt18, i8 0, i64 18, i1 false)
  %ok_w = icmp sgt i32 %uv_w, 8
  %ok_h = icmp sgt i32 %uv_h, 8
  %ok_d = and i1 %ok_w, %ok_h
  br i1 %ok_d, label %init_mat, label %ret0
ret0:
  ret i32 0

init_mat:
  %H  = alloca [100 x double], align 16
  %A  = alloca [110 x double], align 16 ; 10x11 augmented matrix
  %g  = alloca [10 x double], align 16
  %d  = alloca [10 x double], align 16
  %wq = alloca [10 x i32], align 16
  call void @llvm.memset.p0.i64(ptr align 16 %H, i8 0, i64 800, i1 false)
  call void @llvm.memset.p0.i64(ptr align 16 %g, i8 0, i64 80, i1 false)
  %ust64 = sext i32 %uv_st to i64
  %yst64 = sext i32 %y_st to i64
  %ust2  = shl i64 %ust64, 1
  %nust  = sub i64 0, %ust64
  %nust2 = sub i64 0, %ust2
  %hm3   = sub i32 %uv_h, 3
  %wm3   = sub i32 %uv_w, 3
  br label %yl

yl:
  %y = phi i32 [ 3, %init_mat ], [ %yn, %ye ]
  %yd = icmp sge i32 %y, %hm3
  br i1 %yd, label %solve_init, label %yb

yb:
  %y64  = zext i32 %y to i64
  %roff = mul i64 %y64, %ust64
  %srow = getelementptr inbounds i8, ptr %orig_uv, i64 %roff
  %r0   = getelementptr inbounds i8, ptr %cdef_uv, i64 %roff
  %rm2  = getelementptr inbounds i8, ptr %r0, i64 %nust2
  %rm1  = getelementptr inbounds i8, ptr %r0, i64 %nust
  %rp1  = getelementptr inbounds i8, ptr %r0, i64 %ust64
  %rp2  = getelementptr inbounds i8, ptr %r0, i64 %ust2
  ; Luma rows for cy-1, cy, cy+1 (box avg 2x2)
  %ym1_2 = shl i32 %y, 1
  %ym1_0 = sub i32 %ym1_2, 2
  %ym1_1 = sub i32 %ym1_2, 1
  %y0_1  = add i32 %ym1_2, 1
  %yp1_0 = add i32 %ym1_2, 2
  %yp1_1 = add i32 %ym1_2, 3
  %ym1_0_6 = zext i32 %ym1_0 to i64
  %ym1_1_6 = zext i32 %ym1_1 to i64
  %y0_0_6  = zext i32 %ym1_2 to i64
  %y0_1_6  = zext i32 %y0_1 to i64
  %yp1_0_6 = zext i32 %yp1_0 to i64
  %yp1_1_6 = zext i32 %yp1_1 to i64
  %lym1a = mul i64 %ym1_0_6, %yst64
  %lym1b = mul i64 %ym1_1_6, %yst64
  %ly0a  = mul i64 %y0_0_6,  %yst64
  %ly0b  = mul i64 %y0_1_6,  %yst64
  %lyp1a = mul i64 %yp1_0_6, %yst64
  %lyp1b = mul i64 %yp1_1_6, %yst64
  %pym1a = getelementptr inbounds i8, ptr %cdef_y, i64 %lym1a
  %pym1b = getelementptr inbounds i8, ptr %cdef_y, i64 %lym1b
  %py0a  = getelementptr inbounds i8, ptr %cdef_y, i64 %ly0a
  %py0b  = getelementptr inbounds i8, ptr %cdef_y, i64 %ly0b
  %pyp1a = getelementptr inbounds i8, ptr %cdef_y, i64 %lyp1a
  %pyp1b = getelementptr inbounds i8, ptr %cdef_y, i64 %lyp1b
  br label %xl

xl:
  %x = phi i32 [ 3, %yb ], [ %xn, %xe ]
  %xd = icmp sge i32 %x, %wm3
  br i1 %xd, label %ye, label %xb

xb:
  %x64  = zext i32 %x to i64
  %xm1  = sub i64 %x64, 1
  %xp1  = add nuw nsw i64 %x64, 1
  %xm2  = sub i64 %x64, 2
  %xp2  = add nuw nsw i64 %x64, 2
  %ps   = getelementptr inbounds i8, ptr %srow, i64 %x64
  %pm   = getelementptr inbounds i8, ptr %r0, i64 %x64
  %s8   = load i8, ptr %ps, align 1
  %m8   = load i8, ptr %pm, align 1
  %sv   = zext i8 %s8 to i32
  %mv   = zext i8 %m8 to i32
  %m2   = shl i32 %mv, 1
  %err  = sub i32 %sv, %mv
  %errd = sitofp i32 %err to double
  ; 6 self-UV features
  %p0a = getelementptr inbounds i8, ptr %rp1, i64 %x64
  %p0b = getelementptr inbounds i8, ptr %rm1, i64 %x64
  %p1a = getelementptr inbounds i8, ptr %r0,  i64 %xp1
  %p1b = getelementptr inbounds i8, ptr %r0,  i64 %xm1
  %p2a = getelementptr inbounds i8, ptr %rp1, i64 %xp1
  %p2b = getelementptr inbounds i8, ptr %rm1, i64 %xm1
  %p3a = getelementptr inbounds i8, ptr %rm1, i64 %xp1
  %p3b = getelementptr inbounds i8, ptr %rp1, i64 %xm1
  %p4a = getelementptr inbounds i8, ptr %rp2, i64 %x64
  %p4b = getelementptr inbounds i8, ptr %rm2, i64 %x64
  %p5a = getelementptr inbounds i8, ptr %r0,  i64 %xp2
  %p5b = getelementptr inbounds i8, ptr %r0,  i64 %xm2
  %v0a = load i8, ptr %p0a, align 1
  %v0b = load i8, ptr %p0b, align 1
  %v1a = load i8, ptr %p1a, align 1
  %v1b = load i8, ptr %p1b, align 1
  %v2a = load i8, ptr %p2a, align 1
  %v2b = load i8, ptr %p2b, align 1
  %v3a = load i8, ptr %p3a, align 1
  %v3b = load i8, ptr %p3b, align 1
  %v4a = load i8, ptr %p4a, align 1
  %v4b = load i8, ptr %p4b, align 1
  %v5a = load i8, ptr %p5a, align 1
  %v5b = load i8, ptr %p5b, align 1
  %z0a = zext i8 %v0a to i32
  %z0b = zext i8 %v0b to i32
  %z1a = zext i8 %v1a to i32
  %z1b = zext i8 %v1b to i32
  %z2a = zext i8 %v2a to i32
  %z2b = zext i8 %v2b to i32
  %z3a = zext i8 %v3a to i32
  %z3b = zext i8 %v3b to i32
  %z4a = zext i8 %v4a to i32
  %z4b = zext i8 %v4b to i32
  %z5a = zext i8 %v5a to i32
  %z5b = zext i8 %v5b to i32
  %f0i = sub i32 %z0a, %m2
  %f0  = add i32 %f0i, %z0b
  %f1i = sub i32 %z1a, %m2
  %f1  = add i32 %f1i, %z1b
  %f2i = sub i32 %z2a, %m2
  %f2  = add i32 %f2i, %z2b
  %f3i = sub i32 %z3a, %m2
  %f3  = add i32 %f3i, %z3b
  %f4i = sub i32 %z4a, %m2
  %f4  = add i32 %f4i, %z4b
  %f5i = sub i32 %z5a, %m2
  %f5  = add i32 %f5i, %z5b
  ; 4 nearest cross-channel luma features: {1,0},{-1,0},{0,1},{0,-1}
  %x2  = shl i64 %x64, 1
  %x2p1 = add nuw nsw i64 %x2, 1
  %x2m2 = sub i64 %x2, 2
  %x2m1 = sub i64 %x2, 1
  %x2p2 = add nuw nsw i64 %x2, 2
  %x2p3 = add nuw nsw i64 %x2, 3
  ; Center L(y, x)
  %lc00p = getelementptr inbounds i8, ptr %py0a, i64 %x2
  %lc01p = getelementptr inbounds i8, ptr %py0a, i64 %x2p1
  %lc10p = getelementptr inbounds i8, ptr %py0b, i64 %x2
  %lc11p = getelementptr inbounds i8, ptr %py0b, i64 %x2p1
  %lc00 = load i8, ptr %lc00p, align 1
  %lc01 = load i8, ptr %lc01p, align 1
  %lc10 = load i8, ptr %lc10p, align 1
  %lc11 = load i8, ptr %lc11p, align 1
  %lc_a = add i32 0, 0
  %zlc0 = zext i8 %lc00 to i32
  %zlc1 = zext i8 %lc01 to i32
  %zlc2 = zext i8 %lc10 to i32
  %zlc3 = zext i8 %lc11 to i32
  %slc0 = add i32 %zlc0, %zlc1
  %slc1 = add i32 %zlc2, %zlc3
  %slc2 = add i32 %slc0, %slc1
  %lc   = lshr i32 %slc2, 2
  ; Down L(y+1, x)
  %ld00p = getelementptr inbounds i8, ptr %pyp1a, i64 %x2
  %ld01p = getelementptr inbounds i8, ptr %pyp1a, i64 %x2p1
  %ld10p = getelementptr inbounds i8, ptr %pyp1b, i64 %x2
  %ld11p = getelementptr inbounds i8, ptr %pyp1b, i64 %x2p1
  %ld00 = load i8, ptr %ld00p, align 1
  %ld01 = load i8, ptr %ld01p, align 1
  %ld10 = load i8, ptr %ld10p, align 1
  %ld11 = load i8, ptr %ld11p, align 1
  %zld0 = zext i8 %ld00 to i32
  %zld1 = zext i8 %ld01 to i32
  %zld2 = zext i8 %ld10 to i32
  %zld3 = zext i8 %ld11 to i32
  %sld0 = add i32 %zld0, %zld1
  %sld1 = add i32 %zld2, %zld3
  %sld2 = add i32 %sld0, %sld1
  %ld_v = lshr i32 %sld2, 2
  %f6   = sub i32 %ld_v, %lc
  ; Up L(y-1, x)
  %lu00p = getelementptr inbounds i8, ptr %pym1a, i64 %x2
  %lu01p = getelementptr inbounds i8, ptr %pym1a, i64 %x2p1
  %lu10p = getelementptr inbounds i8, ptr %pym1b, i64 %x2
  %lu11p = getelementptr inbounds i8, ptr %pym1b, i64 %x2p1
  %lu00 = load i8, ptr %lu00p, align 1
  %lu01 = load i8, ptr %lu01p, align 1
  %lu10 = load i8, ptr %lu10p, align 1
  %lu11 = load i8, ptr %lu11p, align 1
  %zlu0 = zext i8 %lu00 to i32
  %zlu1 = zext i8 %lu01 to i32
  %zlu2 = zext i8 %lu10 to i32
  %zlu3 = zext i8 %lu11 to i32
  %slu0 = add i32 %zlu0, %zlu1
  %slu1 = add i32 %zlu2, %zlu3
  %slu2 = add i32 %slu0, %slu1
  %lu_v = lshr i32 %slu2, 2
  %f7   = sub i32 %lu_v, %lc
  ; Right L(y, x+1)
  %lr00p = getelementptr inbounds i8, ptr %py0a, i64 %x2p2
  %lr01p = getelementptr inbounds i8, ptr %py0a, i64 %x2p3
  %lr10p = getelementptr inbounds i8, ptr %py0b, i64 %x2p2
  %lr11p = getelementptr inbounds i8, ptr %py0b, i64 %x2p3
  %lr00 = load i8, ptr %lr00p, align 1
  %lr01 = load i8, ptr %lr01p, align 1
  %lr10 = load i8, ptr %lr10p, align 1
  %lr11 = load i8, ptr %lr11p, align 1
  %zlr0 = zext i8 %lr00 to i32
  %zlr1 = zext i8 %lr01 to i32
  %zlr2 = zext i8 %lr10 to i32
  %zlr3 = zext i8 %lr11 to i32
  %slr0 = add i32 %zlr0, %zlr1
  %slr1 = add i32 %zlr2, %zlr3
  %slr2 = add i32 %slr0, %slr1
  %lr_v = lshr i32 %slr2, 2
  %f8   = sub i32 %lr_v, %lc
  ; Left L(y, x-1)
  %ll00p = getelementptr inbounds i8, ptr %py0a, i64 %x2m2
  %ll01p = getelementptr inbounds i8, ptr %py0a, i64 %x2m1
  %ll10p = getelementptr inbounds i8, ptr %py0b, i64 %x2m2
  %ll11p = getelementptr inbounds i8, ptr %py0b, i64 %x2m1
  %ll00 = load i8, ptr %ll00p, align 1
  %ll01 = load i8, ptr %ll01p, align 1
  %ll10 = load i8, ptr %ll10p, align 1
  %ll11 = load i8, ptr %ll11p, align 1
  %zll0 = zext i8 %ll00 to i32
  %zll1 = zext i8 %ll01 to i32
  %zll2 = zext i8 %ll10 to i32
  %zll3 = zext i8 %ll11 to i32
  %sll0 = add i32 %zll0, %zll1
  %sll1 = add i32 %zll2, %zll3
  %sll2 = add i32 %sll0, %sll1
  %ll_v = lshr i32 %sll2, 2
  %f9   = sub i32 %ll_v, %lc

  %d0 = sitofp i32 %f0 to double
  %d1 = sitofp i32 %f1 to double
  %d2 = sitofp i32 %f2 to double
  %d3 = sitofp i32 %f3 to double
  %d4 = sitofp i32 %f4 to double
  %d5 = sitofp i32 %f5 to double
  %d6 = sitofp i32 %f6 to double
  %d7 = sitofp i32 %f7 to double
  %d8 = sitofp i32 %f8 to double
  %d9 = sitofp i32 %f9 to double
  %pd0 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 0
  %pd1 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 1
  %pd2 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 2
  %pd3 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 3
  %pd4 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 4
  %pd5 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 5
  %pd6 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 6
  %pd7 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 7
  %pd8 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 8
  %pd9 = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 9
  store double %d0, ptr %pd0, align 8
  store double %d1, ptr %pd1, align 8
  store double %d2, ptr %pd2, align 8
  store double %d3, ptr %pd3, align 8
  store double %d4, ptr %pd4, align 8
  store double %d5, ptr %pd5, align 8
  store double %d6, ptr %pd6, align 8
  store double %d7, ptr %pd7, align 8
  store double %d8, ptr %pd8, align 8
  store double %d9, ptr %pd9, align 8
  br label %acc_i

acc_i:
  %ai = phi i64 [ 0, %xb ], [ %ain, %acc_ie ]
  %pdi = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 %ai
  %di  = load double, ptr %pdi, align 8
  %pgi = getelementptr inbounds [10 x double], ptr %g, i64 0, i64 %ai
  %gi  = load double, ptr %pgi, align 8
  %gn  = fmul double %di, %errd
  %gn2 = fadd double %gi, %gn
  store double %gn2, ptr %pgi, align 8
  %hr0 = mul i64 %ai, 10
  br label %acc_j

acc_j:
  %aj = phi i64 [ %ai, %acc_i ], [ %ajn, %acc_j ]
  %pdj = getelementptr inbounds [10 x double], ptr %d, i64 0, i64 %aj
  %dj  = load double, ptr %pdj, align 8
  %hij_i = add i64 %hr0, %aj
  %phij = getelementptr inbounds [100 x double], ptr %H, i64 0, i64 %hij_i
  %hij = load double, ptr %phij, align 8
  %hp  = fmul double %di, %dj
  %hn  = fadd double %hij, %hp
  store double %hn, ptr %phij, align 8
  %ajn = add nuw nsw i64 %aj, 1
  %ajc = icmp slt i64 %ajn, 10
  br i1 %ajc, label %acc_j, label %acc_ie

acc_ie:
  %ain = add nuw nsw i64 %ai, 1
  %aic = icmp slt i64 %ain, 10
  br i1 %aic, label %acc_i, label %xe

xe:
  %xn = add nuw nsw i32 %x, 2
  br label %xl

ye:
  %yn = add nuw nsw i32 %y, 2
  br label %yl

solve_init:
  ; Build 10x11 augmented system (H + ridge*I) * w = 128 * g
  br label %sym_i
sym_i:
  %si = phi i64 [ 0, %solve_init ], [ %sin, %sym_ie ]
  %sr = mul i64 %si, 10
  %ar = mul i64 %si, 11
  br label %sym_j
sym_j:
  %sj = phi i64 [ 0, %sym_i ], [ %sjn, %sym_j ]
  %jlt = icmp slt i64 %sj, %si
  %r_lo = select i1 %jlt, i64 %sj, i64 %si
  %c_hi = select i1 %jlt, i64 %si, i64 %sj
  %r_lo10 = mul i64 %r_lo, 10
  %hidx = add i64 %r_lo10, %c_hi
  %phv  = getelementptr inbounds [100 x double], ptr %H, i64 0, i64 %hidx
  %hv   = load double, ptr %phv, align 8
  %isd  = icmp eq i64 %si, %sj
  %hv_r = fadd double %hv, 1.000000e+03
  %hvf  = select i1 %isd, double %hv_r, double %hv
  %aidx = add i64 %ar, %sj
  %pav  = getelementptr inbounds [110 x double], ptr %A, i64 0, i64 %aidx
  store double %hvf, ptr %pav, align 8
  %sjn = add nuw nsw i64 %sj, 1
  %sjc = icmp slt i64 %sjn, 10
  br i1 %sjc, label %sym_j, label %sym_ie
sym_ie:
  %pgs = getelementptr inbounds [10 x double], ptr %g, i64 0, i64 %si
  %gsv = load double, ptr %pgs, align 8
  %g128 = fmul double %gsv, 1.280000e+02
  %ar10 = add i64 %ar, 10
  %par10 = getelementptr inbounds [110 x double], ptr %A, i64 0, i64 %ar10
  store double %g128, ptr %par10, align 8
  %sin = add nuw nsw i64 %si, 1
  %sic = icmp slt i64 %sin, 10
  br i1 %sic, label %sym_i, label %ge_k

ge_k:
  %gk = phi i64 [ 0, %sym_ie ], [ %gkn, %ge_ke ]
  %gkr = mul i64 %gk, 11
  %gkd = add i64 %gkr, %gk
  %ppiv = getelementptr inbounds [110 x double], ptr %A, i64 0, i64 %gkd
  %piv  = load double, ptr %ppiv, align 8
  %piv_a = call double @llvm.fabs.f64(double %piv)
  %piv_ok = fcmp ogt double %piv_a, 1.000000e-06
  br i1 %piv_ok, label %ge_norm, label %ret0
ge_norm:
  br label %ge_nj
ge_nj:
  %gnj = phi i64 [ %gk, %ge_norm ], [ %gnjn, %ge_nj ]
  %gnji = add i64 %gkr, %gnj
  %pgnj = getelementptr inbounds [110 x double], ptr %A, i64 0, i64 %gnji
  %gnv  = load double, ptr %pgnj, align 8
  %gnd  = fdiv double %gnv, %piv
  store double %gnd, ptr %pgnj, align 8
  %gnjn = add nuw nsw i64 %gnj, 1
  %gnjc = icmp slt i64 %gnjn, 11
  br i1 %gnjc, label %ge_nj, label %ge_el_i
ge_el_i:
  br label %ge_ei
ge_ei:
  %gei = phi i64 [ 0, %ge_el_i ], [ %gein, %ge_eie ]
  %eqk = icmp eq i64 %gei, %gk
  br i1 %eqk, label %ge_eie, label %ge_eib
ge_eib:
  %geir = mul i64 %gei, 11
  %geik = add i64 %geir, %gk
  %pfac = getelementptr inbounds [110 x double], ptr %A, i64 0, i64 %geik
  %fac  = load double, ptr %pfac, align 8
  br label %ge_ej
ge_ej:
  %gej = phi i64 [ %gk, %ge_eib ], [ %gejn, %ge_ej ]
  %geij = add i64 %geir, %gej
  %gkkj = add i64 %gkr, %gej
  %paij = getelementptr inbounds [110 x double], ptr %A, i64 0, i64 %geij
  %pakj = getelementptr inbounds [110 x double], ptr %A, i64 0, i64 %gkkj
  %aij  = load double, ptr %paij, align 8
  %akj  = load double, ptr %pakj, align 8
  %subp = fmul double %fac, %akj
  %nval = fsub double %aij, %subp
  store double %nval, ptr %paij, align 8
  %gejn = add nuw nsw i64 %gej, 1
  %gejc = icmp slt i64 %gejn, 11
  br i1 %gejc, label %ge_ej, label %ge_eie
ge_eie:
  %gein = add nuw nsw i64 %gei, 1
  %geic = icmp slt i64 %gein, 10
  br i1 %geic, label %ge_ei, label %ge_ke
ge_ke:
  %gkn = add nuw nsw i64 %gk, 1
  %gkc = icmp slt i64 %gkn, 10
  br i1 %gkc, label %ge_k, label %quant_w

quant_w:
  br label %qw_l
qw_l:
  %qi = phi i64 [ 0, %quant_w ], [ %qin, %qw_l ]
  %qnz = phi i32 [ 0, %quant_w ], [ %qnzn, %qw_l ]
  %qr  = mul i64 %qi, 11
  %qr10 = add i64 %qr, 10
  %pqv = getelementptr inbounds [110 x double], ptr %A, i64 0, i64 %qr10
  %qv  = load double, ptr %pqv, align 8
  %qneg = fcmp olt double %qv, 0.000000e+00
  %qadj = select i1 %qneg, double -5.000000e-01, double 5.000000e-01
  %qvr  = fadd double %qv, %qadj
  %qvi  = fptosi double %qvr to i32
  %pmn  = getelementptr inbounds [10 x i32], ptr @avm_ns_uv_min, i64 0, i64 %qi
  %pmx  = getelementptr inbounds [10 x i32], ptr @avm_ns_uv_max, i64 0, i64 %qi
  %mnv  = load i32, ptr %pmn, align 4
  %mxv  = load i32, ptr %pmx, align 4
  %qc0  = call i32 @llvm.smax.i32(i32 %qvi, i32 %mnv)
  %qc1  = call i32 @llvm.smin.i32(i32 %qc0, i32 %mxv)
  %pwq  = getelementptr inbounds [10 x i32], ptr %wq, i64 0, i64 %qi
  store i32 %qc1, ptr %pwq, align 4
  %qis  = icmp ne i32 %qc1, 0
  %qib  = zext i1 %qis to i32
  %qnzn = or i32 %qnz, %qib
  %qin  = add nuw nsw i64 %qi, 1
  %qic  = icmp slt i64 %qin, 10
  br i1 %qic, label %qw_l, label %eval_gain

eval_gain:
  %any_nz = icmp ne i32 %qnzn, 0
  br i1 %any_nz, label %gain_l, label %ret0
gain_l:
  ; Delta SSE = w^T H w / 16384 - 2 * w^T g / 128; accept if Delta SSE < -2048.0
  %gi2 = phi i64 [ 0, %eval_gain ], [ %gi2n, %gain_ie ]
  %wg_acc = phi double [ 0.000000e+00, %eval_gain ], [ %wg_n, %gain_ie ]
  %whw_acc = phi double [ 0.000000e+00, %eval_gain ], [ %whw_j, %gain_ie ]
  %pwqi = getelementptr inbounds [10 x i32], ptr %wq, i64 0, i64 %gi2
  %wqi  = load i32, ptr %pwqi, align 4
  %wqd  = sitofp i32 %wqi to double
  %pg2  = getelementptr inbounds [10 x double], ptr %g, i64 0, i64 %gi2
  %g2v  = load double, ptr %pg2, align 8
  %wgp  = fmul double %wqd, %g2v
  %wg_n = fadd double %wg_acc, %wgp
  br label %gain_j
gain_j:
  %gj2 = phi i64 [ 0, %gain_l ], [ %gj2n, %gain_j ]
  %whw_j = phi double [ %whw_acc, %gain_l ], [ %whw_jn, %gain_j ]
  %pwqj = getelementptr inbounds [10 x i32], ptr %wq, i64 0, i64 %gj2
  %wqj  = load i32, ptr %pwqj, align 4
  %wqdj = sitofp i32 %wqj to double
  %jlt2 = icmp slt i64 %gj2, %gi2
  %r2   = select i1 %jlt2, i64 %gj2, i64 %gi2
  %c2   = select i1 %jlt2, i64 %gi2, i64 %gj2
  %r210 = mul i64 %r2, 10
  %hi2  = add i64 %r210, %c2
  %ph2  = getelementptr inbounds [100 x double], ptr %H, i64 0, i64 %hi2
  %h2v  = load double, ptr %ph2, align 8
  %p1   = fmul double %wqd, %wqdj
  %p2   = fmul double %p1, %h2v
  %whw_jn = fadd double %whw_j, %p2
  %gj2n = add nuw nsw i64 %gj2, 1
  %gj2c = icmp slt i64 %gj2n, 10
  br i1 %gj2c, label %gain_j, label %gain_ie
gain_ie:
  %gi2n = add nuw nsw i64 %gi2, 1
  %gi2c = icmp slt i64 %gi2n, 10
  br i1 %gi2c, label %gain_l, label %gain_chk

gain_chk:
  %term1 = fdiv double %whw_j, 1.638400e+04
  %term2 = fdiv double %wg_n, 6.400000e+01
  %dsse  = fsub double %term1, %term2
  %good  = fcmp olt double %dsse, -2.048000e+03
  br i1 %good, label %store_out, label %ret0

store_out:
  br label %st_l
st_l:
  %sti = phi i64 [ 0, %store_out ], [ %stin, %st_l ]
  %pwqs = getelementptr inbounds [10 x i32], ptr %wq, i64 0, i64 %sti
  %wqs  = load i32, ptr %pwqs, align 4
  %wqs8 = trunc i32 %wqs to i8
  %pout = getelementptr inbounds i8, ptr %out_flt18, i64 %sti
  store i8 %wqs8, ptr %pout, align 1
  %stin = add nuw nsw i64 %sti, 1
  %stic = icmp slt i64 %stin, 10
  br i1 %stic, label %st_l, label %ret1

ret1:
  ret i32 1
}

; ============================================================================
; AV2 Normative MM_INTERINTRA Smooth Blend (exact dav2d wedge.c + ipred + mc.blend)
; Zero-libc, portable pure LLVM 23 IR (ARM64, x86_64, WASM32).
; ============================================================================
@avm_ii_weights_1d = private unnamed_addr constant [64 x i8] [
  i8 60, i8 56, i8 52, i8 48, i8 45, i8 42, i8 39, i8 37,
  i8 34, i8 32, i8 30, i8 28, i8 26, i8 24, i8 22, i8 21,
  i8 19, i8 18, i8 17, i8 16, i8 15, i8 14, i8 13, i8 12,
  i8 11, i8 10, i8 10, i8  9, i8  8, i8  8, i8  7, i8  7,
  i8  6, i8  6, i8  6, i8  5, i8  5, i8  4, i8  4, i8  4,
  i8  4, i8  3, i8  3, i8  3, i8  3, i8  3, i8  2, i8  2,
  i8  2, i8  2, i8  2, i8  2, i8  2, i8  1, i8  1, i8  1,
  i8  1, i8  1, i8  1, i8  1, i8  1, i8  1, i8  1, i8  1
], align 16

; Exact AV2 iiblend (wedge_idx == -1 smooth 2D blend) for plane Y, U, or V.
; ii_mode: 0=II_DC, 1=II_VERT, 2=II_HOR, 3=II_SMOOTH.
; dst/dst_st: inter prediction buffer to blend in-place (recon ptr or scratch pred_y/u/v).
; plane_base/plane_st: reconstructed frame plane for reading causal above/left neighbors at (px, py).
define void @avm_v15_iiblend_8bit(
    ptr %dst, i32 %dst_st, ptr %plane_base, i32 %plane_st,
    i32 %px, i32 %py, i32 %w, i32 %h,
    i32 %tx0, i32 %ty0, i32 %tx1, i32 %ty1,
    i32 %n_tr, i32 %n_bl, i32 %ii_mode) {
entry:
  %top_b  = alloca [68 x i8], align 16
  %left_b = alloca [68 x i8], align 16
  %have_l = icmp sgt i32 %px, %tx0
  %have_t = icmp sgt i32 %py, %ty0
  %pst64  = sext i32 %plane_st to i64
  %dst64  = sext i32 %dst_st to i64
  %rem_x  = sub i32 %tx1, %px
  %rem_y  = sub i32 %ty1, %py
  %x_lim  = call i32 @llvm.smin.i32(i32 %w, i32 %rem_x)
  %y_lim  = call i32 @llvm.smin.i32(i32 %h, i32 %rem_y)
  %px64   = sext i32 %px to i64
  %py64   = sext i32 %py to i64
  %pym1   = sub i64 %py64, 1
  %top_ro = mul i64 %pym1, %pst64
  %top_o0 = add i64 %top_ro, %px64
  %lft_ro = mul i64 %py64, %pst64
  %pxm1   = sub i64 %px64, 1
  %lft_o0 = add i64 %lft_ro, %pxm1

  ; 1. Build top_b[0..w] (top[w] is top-right for SMOOTH)
  br i1 %have_t, label %t_copy, label %t_notop
t_copy:
  %ti = phi i32 [ 0, %entry ], [ %tin, %t_copy ]
  %ti64 = zext i32 %ti to i64
  %ts_o = add i64 %top_o0, %ti64
  %ts_p = getelementptr inbounds i8, ptr %plane_base, i64 %ts_o
  %tv   = load i8, ptr %ts_p, align 1
  %td_p = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %ti64
  store i8 %tv, ptr %td_p, align 1
  %tin  = add nuw nsw i32 %ti, 1
  %tc   = icmp slt i32 %tin, %x_lim
  br i1 %tc, label %t_copy, label %t_tr_chk
t_tr_chk:
  %px_w    = add i32 %px, %w
  %tr_inb  = icmp slt i32 %px_w, %tx1
  %tr_has  = icmp ne i32 %n_tr, 0
  %tr_ok   = and i1 %tr_inb, %tr_has
  br i1 %tr_ok, label %t_tr_ld, label %t_pad_init
t_tr_ld:
  %w64_t   = zext i32 %w to i64
  %tr_o    = add i64 %top_o0, %w64_t
  %tr_p    = getelementptr inbounds i8, ptr %plane_base, i64 %tr_o
  %tr_v    = load i8, ptr %tr_p, align 1
  %td_w    = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %w64_t
  store i8 %tr_v, ptr %td_w, align 1
  br label %left_prep
t_pad_init:
  %xlm1    = sub i32 %x_lim, 1
  %xlm1_64 = zext i32 %xlm1 to i64
  %tp_last = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %xlm1_64
  %tv_last = load i8, ptr %tp_last, align 1
  br label %t_pad
t_pad:
  %tpi = phi i32 [ %x_lim, %t_pad_init ], [ %tpin, %t_pad ]
  %tpi64 = zext i32 %tpi to i64
  %tpp = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %tpi64
  store i8 %tv_last, ptr %tpp, align 1
  %tpin = add nuw nsw i32 %tpi, 1
  %tpc  = icmp sle i32 %tpin, %w
  br i1 %tpc, label %t_pad, label %left_prep

t_notop:
  br i1 %have_l, label %t_fl_l, label %t_fl_fill
t_fl_l:
  %tl_p = getelementptr inbounds i8, ptr %plane_base, i64 %lft_o0
  %tl_v = load i8, ptr %tl_p, align 1
  br label %t_fl_fill
t_fl_fill:
  %tfill = phi i8 [ 127, %t_notop ], [ %tl_v, %t_fl_l ]
  br label %t_fl_lp
t_fl_lp:
  %tfi = phi i32 [ 0, %t_fl_fill ], [ %tfin, %t_fl_lp ]
  %tfi64 = zext i32 %tfi to i64
  %tfp = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %tfi64
  store i8 %tfill, ptr %tfp, align 1
  %tfin = add nuw nsw i32 %tfi, 1
  %tfc  = icmp sle i32 %tfin, %w
  br i1 %tfc, label %t_fl_lp, label %left_prep

  ; 2. Build left_b[0..h] (left[h] is bottom-left for SMOOTH)
left_prep:
  br i1 %have_l, label %l_copy, label %l_nolft
l_copy:
  %li = phi i32 [ 0, %left_prep ], [ %lin, %l_copy ]
  %li64 = zext i32 %li to i64
  %lr_o = mul i64 %li64, %pst64
  %ls_o = add i64 %lft_o0, %lr_o
  %ls_p = getelementptr inbounds i8, ptr %plane_base, i64 %ls_o
  %lv   = load i8, ptr %ls_p, align 1
  %ld_p = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %li64
  store i8 %lv, ptr %ld_p, align 1
  %lin  = add nuw nsw i32 %li, 1
  %lc   = icmp slt i32 %lin, %y_lim
  br i1 %lc, label %l_copy, label %l_bl_chk
l_bl_chk:
  %py_h    = add i32 %py, %h
  %bl_inb  = icmp slt i32 %py_h, %ty1
  %bl_has  = icmp ne i32 %n_bl, 0
  %bl_ok   = and i1 %bl_inb, %bl_has
  br i1 %bl_ok, label %l_bl_ld, label %l_pad_init
l_bl_ld:
  %h64_l   = zext i32 %h to i64
  %blr_o   = mul i64 %h64_l, %pst64
  %bl_o    = add i64 %lft_o0, %blr_o
  %bl_p    = getelementptr inbounds i8, ptr %plane_base, i64 %bl_o
  %bl_v    = load i8, ptr %bl_p, align 1
  %ld_h    = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %h64_l
  store i8 %bl_v, ptr %ld_h, align 1
  br label %mode_disp
l_pad_init:
  %ylm1    = sub i32 %y_lim, 1
  %ylm1_64 = zext i32 %ylm1 to i64
  %lp_last = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %ylm1_64
  %lv_last = load i8, ptr %lp_last, align 1
  br label %l_pad
l_pad:
  %lpi = phi i32 [ %y_lim, %l_pad_init ], [ %lpin, %l_pad ]
  %lpi64 = zext i32 %lpi to i64
  %lpp = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %lpi64
  store i8 %lv_last, ptr %lpp, align 1
  %lpin = add nuw nsw i32 %lpi, 1
  %lpc  = icmp sle i32 %lpin, %h
  br i1 %lpc, label %l_pad, label %mode_disp

l_nolft:
  br i1 %have_t, label %l_fl_t, label %l_fl_fill
l_fl_t:
  %lt_p = getelementptr inbounds i8, ptr %plane_base, i64 %top_o0
  %lt_v = load i8, ptr %lt_p, align 1
  br label %l_fl_fill
l_fl_fill:
  %lfill = phi i8 [ 129, %l_nolft ], [ %lt_v, %l_fl_t ]
  br label %l_fl_lp
l_fl_lp:
  %lfi = phi i32 [ 0, %l_fl_fill ], [ %lfin, %l_fl_lp ]
  %lfi64 = zext i32 %lfi to i64
  %lfp = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %lfi64
  store i8 %lfill, ptr %lfp, align 1
  %lfin = add nuw nsw i32 %lfi, 1
  %lfc  = icmp sle i32 %lfin, %h
  br i1 %lfc, label %l_fl_lp, label %mode_disp

  ; 3. Mode dispatch: 0=DC, 1=VERT, 2=HOR, 3=SMOOTH
mode_disp:
  %max_wh = call i32 @llvm.smax.i32(i32 %w, i32 %h)
  %step   = udiv i32 64, %max_wh
  switch i32 %ii_mode, label %do_smooth [
    i32 0, label %do_dc
    i32 1, label %do_vert
    i32 2, label %do_hor
  ]

do_dc:
  %dc_st_chk = or i1 %have_t, %have_l
  br i1 %dc_st_chk, label %dc_sum_t0, label %dc_apply
dc_sum_t0:
  br i1 %have_t, label %dc_sum_t, label %dc_sum_l0
dc_sum_t:
  %dti = phi i32 [ 0, %dc_sum_t0 ], [ %dtin, %dc_sum_t ]
  %dts = phi i32 [ 0, %dc_sum_t0 ], [ %dtsn, %dc_sum_t ]
  %dti64 = zext i32 %dti to i64
  %dtp = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %dti64
  %dtv8 = load i8, ptr %dtp, align 1
  %dtv  = zext i8 %dtv8 to i32
  %dtsn = add nuw nsw i32 %dts, %dtv
  %dtin = add nuw nsw i32 %dti, 1
  %dtc  = icmp slt i32 %dtin, %w
  br i1 %dtc, label %dc_sum_t, label %dc_sum_l0
dc_sum_l0:
  %sum_t = phi i32 [ 0, %dc_sum_t0 ], [ %dtsn, %dc_sum_t ]
  %cnt_t = select i1 %have_t, i32 %w, i32 0
  br i1 %have_l, label %dc_sum_l, label %dc_div
dc_sum_l:
  %dli = phi i32 [ 0, %dc_sum_l0 ], [ %dlin, %dc_sum_l ]
  %dls = phi i32 [ %sum_t, %dc_sum_l0 ], [ %dlsn, %dc_sum_l ]
  %dli64 = zext i32 %dli to i64
  %dlp = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %dli64
  %dlv8 = load i8, ptr %dlp, align 1
  %dlv  = zext i8 %dlv8 to i32
  %dlsn = add nuw nsw i32 %dls, %dlv
  %dlin = add nuw nsw i32 %dli, 1
  %dlc  = icmp slt i32 %dlin, %h
  br i1 %dlc, label %dc_sum_l, label %dc_div
dc_div:
  %sum_all = phi i32 [ %sum_t, %dc_sum_l0 ], [ %dlsn, %dc_sum_l ]
  %cnt_l   = select i1 %have_l, i32 %h, i32 0
  %cnt_all = add nuw nsw i32 %cnt_t, %cnt_l
  %dc_c0   = call i32 @avm_fast_div32_dc(i32 %sum_all, i32 %cnt_all)
  %dc_c    = call i32 @clamp_i32(i32 %dc_c0, i32 0, i32 255)
  br label %dc_apply
dc_apply:
  %dc_val = phi i32 [ 128, %do_dc ], [ %dc_c, %dc_div ]
  br label %dc_yl
dc_yl:
  %dy = phi i32 [ 0, %dc_apply ], [ %dyn, %dc_ye ]
  %dy64 = zext i32 %dy to i64
  %dro = mul i64 %dy64, %dst64
  br label %dc_xl
dc_xl:
  %dx = phi i32 [ 0, %dc_yl ], [ %dxn, %dc_xl ]
  %dx64 = zext i32 %dx to i64
  %doff = add i64 %dro, %dx64
  %dp   = getelementptr inbounds i8, ptr %dst, i64 %doff
  %dv8  = load i8, ptr %dp, align 1
  %dv   = zext i8 %dv8 to i32
  %ds0  = add nuw nsw i32 %dv, %dc_val
  %ds1  = add nuw nsw i32 %ds0, 1
  %ds2  = lshr i32 %ds1, 1
  %ds8  = trunc i32 %ds2 to i8
  store i8 %ds8, ptr %dp, align 1
  %dxn  = add nuw nsw i32 %dx, 1
  %dxc  = icmp slt i32 %dxn, %x_lim
  br i1 %dxc, label %dc_xl, label %dc_ye
dc_ye:
  %dyn  = add nuw nsw i32 %dy, 1
  %dyc  = icmp slt i32 %dyn, %y_lim
  br i1 %dyc, label %dc_yl, label %exit

do_vert:
  br label %v_yl
v_yl:
  %vy = phi i32 [ 0, %do_vert ], [ %vyn, %v_ye ]
  %vy64 = zext i32 %vy to i64
  %vro = mul i64 %vy64, %dst64
  %vm_i = mul nuw nsw i32 %vy, %step
  %vm_i6 = zext i32 %vm_i to i64
  %vm_p = getelementptr inbounds [64 x i8], ptr @avm_ii_weights_1d, i64 0, i64 %vm_i6
  %vm8  = load i8, ptr %vm_p, align 1
  %vm   = zext i8 %vm8 to i32
  %vm_c = sub nuw nsw i32 64, %vm
  br label %v_xl
v_xl:
  %vx = phi i32 [ 0, %v_yl ], [ %vxn, %v_xl ]
  %vx64 = zext i32 %vx to i64
  %vtp  = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %vx64
  %vtv8 = load i8, ptr %vtp, align 1
  %vtv  = zext i8 %vtv8 to i32
  %voff = add i64 %vro, %vx64
  %vdp  = getelementptr inbounds i8, ptr %dst, i64 %voff
  %vdv8 = load i8, ptr %vdp, align 1
  %vdv  = zext i8 %vdv8 to i32
  %vp0  = mul nuw nsw i32 %vdv, %vm_c
  %vp1  = mul nuw nsw i32 %vtv, %vm
  %vs0  = add nuw nsw i32 %vp0, %vp1
  %vs1  = add nuw nsw i32 %vs0, 32
  %vs2  = lshr i32 %vs1, 6
  %vs8  = trunc i32 %vs2 to i8
  store i8 %vs8, ptr %vdp, align 1
  %vxn  = add nuw nsw i32 %vx, 1
  %vxc  = icmp slt i32 %vxn, %x_lim
  br i1 %vxc, label %v_xl, label %v_ye
v_ye:
  %vyn  = add nuw nsw i32 %vy, 1
  %vyc  = icmp slt i32 %vyn, %y_lim
  br i1 %vyc, label %v_yl, label %exit

do_hor:
  br label %h_yl
h_yl:
  %hy = phi i32 [ 0, %do_hor ], [ %hyn, %h_ye ]
  %hy64 = zext i32 %hy to i64
  %hro = mul i64 %hy64, %dst64
  %hlp  = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %hy64
  %hlv8 = load i8, ptr %hlp, align 1
  %hlv  = zext i8 %hlv8 to i32
  br label %h_xl
h_xl:
  %hx = phi i32 [ 0, %h_yl ], [ %hxn, %h_xl ]
  %hx64 = zext i32 %hx to i64
  %hm_i = mul nuw nsw i32 %hx, %step
  %hm_i6 = zext i32 %hm_i to i64
  %hm_p = getelementptr inbounds [64 x i8], ptr @avm_ii_weights_1d, i64 0, i64 %hm_i6
  %hm8  = load i8, ptr %hm_p, align 1
  %hm   = zext i8 %hm8 to i32
  %hm_c = sub nuw nsw i32 64, %hm
  %hoff = add i64 %hro, %hx64
  %hdp  = getelementptr inbounds i8, ptr %dst, i64 %hoff
  %hdv8 = load i8, ptr %hdp, align 1
  %hdv  = zext i8 %hdv8 to i32
  %hp0  = mul nuw nsw i32 %hdv, %hm_c
  %hp1  = mul nuw nsw i32 %hlv, %hm
  %hs0  = add nuw nsw i32 %hp0, %hp1
  %hs1  = add nuw nsw i32 %hs0, 32
  %hs2  = lshr i32 %hs1, 6
  %hs8  = trunc i32 %hs2 to i8
  store i8 %hs8, ptr %hdp, align 1
  %hxn  = add nuw nsw i32 %hx, 1
  %hxc  = icmp slt i32 %hxn, %x_lim
  br i1 %hxc, label %h_xl, label %h_ye
h_ye:
  %hyn  = add nuw nsw i32 %hy, 1
  %hyc  = icmp slt i32 %hyn, %y_lim
  br i1 %hyc, label %h_yl, label %exit

do_smooth:
  %wlz    = call i32 @llvm.ctlz.i32(i32 %w, i1 true)
  %hlz    = call i32 @llvm.ctlz.i32(i32 %h, i1 true)
  %bwl2   = sub i32 31, %wlz
  %bhl2   = sub i32 31, %hlz
  %rnd_h  = lshr i32 %w, 1
  %rnd_v  = lshr i32 %h, 1
  %npel   = mul nuw nsw i32 %w, %h
  %sc_0   = icmp sge i32 %npel, 64
  %sc_1   = icmp sgt i32 %npel, 512
  %sc_0i  = zext i1 %sc_0 to i32
  %sc_1i  = zext i1 %sc_1 to i32
  %sc     = add nuw nsw i32 %sc_0i, %sc_1i
  %w64_s  = zext i32 %w to i64
  %h64_s  = zext i32 %h to i64
  %pr_s   = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %w64_s
  %pb_s   = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %h64_s
  %rt8    = load i8, ptr %pr_s, align 1
  %bt8    = load i8, ptr %pb_s, align 1
  %right  = zext i8 %rt8 to i32
  %bottom = zext i8 %bt8 to i32
  %wm1_s  = sub i32 %w, 1
  %hm1_s  = sub i32 %h, 1
  br label %s_yl
s_yl:
  %sy = phi i32 [ 0, %do_smooth ], [ %syn, %s_ye ]
  %sy64 = zext i32 %sy to i64
  %sro = mul i64 %sy64, %dst64
  %slp = getelementptr inbounds [68 x i8], ptr %left_b, i64 0, i64 %sy64
  %sl8 = load i8, ptr %slp, align 1
  %slv = zext i8 %sl8 to i32
  %df_h = sub nsw i32 %slv, %right
  %ov_s = sub nsw i32 %hm1_s, %sy
  %sy_2 = shl i32 %sy, 1
  %sy_s = lshr i32 %sy_2, %sc
  %sy_c = call i32 @llvm.smin.i32(i32 6, i32 %sy_s)
  %w_v  = lshr i32 32, %sy_c
  br label %s_xl
s_xl:
  %sx = phi i32 [ 0, %s_yl ], [ %sxn, %s_xl ]
  %sx64 = zext i32 %sx to i64
  %stp = getelementptr inbounds [68 x i8], ptr %top_b, i64 0, i64 %sx64
  %sa8 = load i8, ptr %stp, align 1
  %sav = zext i8 %sa8 to i32
  %df_v = sub nsw i32 %sav, %bottom
  %oh_s = sub nsw i32 %wm1_s, %sx
  %mv_s = mul nsw i32 %df_v, %ov_s
  %mh_s = mul nsw i32 %df_h, %oh_s
  %mv_r = add nsw i32 %mv_s, %rnd_v
  %mh_r = add nsw i32 %mh_s, %rnd_h
  %mv_q = ashr i32 %mv_r, %bhl2
  %mh_q = ashr i32 %mh_r, %bwl2
  %pv0  = add nsw i32 %bottom, %mv_q
  %ph0  = add nsw i32 %right, %mh_q
  %sx_2 = shl i32 %sx, 1
  %sx_s = lshr i32 %sx_2, %sc
  %sx_c = call i32 @llvm.smin.i32(i32 6, i32 %sx_s)
  %w_h  = lshr i32 32, %sx_c
  %ev0  = sub nsw i32 %sav, %pv0
  %ev1  = mul nsw i32 %ev0, %w_v
  %ev2  = add nsw i32 %ev1, 32
  %ev3  = ashr i32 %ev2, 6
  %pv1  = add nsw i32 %pv0, %ev3
  %eh0  = sub nsw i32 %slv, %ph0
  %eh1  = mul nsw i32 %eh0, %w_h
  %eh2  = add nsw i32 %eh1, 32
  %eh3  = ashr i32 %eh2, 6
  %ph1  = add nsw i32 %ph0, %eh3
  %sp0  = add nsw i32 %pv1, %ph1
  %sp1  = add nsw i32 %sp0, 1
  %stmp = ashr i32 %sp1, 1
  %mnxy = call i32 @llvm.smin.i32(i32 %sx, i32 %sy)
  %sm_i = mul nuw nsw i32 %mnxy, %step
  %sm_i6 = zext i32 %sm_i to i64
  %sm_p = getelementptr inbounds [64 x i8], ptr @avm_ii_weights_1d, i64 0, i64 %sm_i6
  %sm8  = load i8, ptr %sm_p, align 1
  %sm   = zext i8 %sm8 to i32
  %sm_c = sub nuw nsw i32 64, %sm
  %soff = add i64 %sro, %sx64
  %sdp  = getelementptr inbounds i8, ptr %dst, i64 %soff
  %sdv8 = load i8, ptr %sdp, align 1
  %sdv  = zext i8 %sdv8 to i32
  %sb0  = mul nsw i32 %sdv, %sm_c
  %sb1  = mul nsw i32 %stmp, %sm
  %sb2  = add nsw i32 %sb0, %sb1
  %sb3  = add nsw i32 %sb2, 32
  %sb4  = ashr i32 %sb3, 6
  %sb8  = trunc i32 %sb4 to i8
  store i8 %sb8, ptr %sdp, align 1
  %sxn  = add nuw nsw i32 %sx, 1
  %sxc  = icmp slt i32 %sxn, %x_lim
  br i1 %sxc, label %s_xl, label %s_ye
s_ye:
  %syn  = add nuw nsw i32 %sy, 1
  %syc  = icmp slt i32 %syn, %y_lim
  br i1 %syc, label %s_yl, label %exit

exit:
  ret void
}

; =============================================================================
; Normative AV2 COMP_INTER_SEG (DIFFWTD) Masked Compound Blend (dav2d mc_tmpl.c:853-943)
; Zero-libc, WASM-clean, 8-bit (intermediate_bits=4, PREP_BIAS=0, sh=10, rnd=512, mask_sh=8, mask_rnd=8).
; =============================================================================

define void @avm_v15_w_mask_420_8bit(ptr %dst, i32 %dst_st, ptr %tmp1, ptr %tmp2,
                                     i32 %w, i32 %h, ptr %mask, i32 %mask_st, i32 %sign) {
entry:
  %dst_st64 = sext i32 %dst_st to i64
  %w64      = zext i32 %w to i64
  %mst64    = zext i32 %mask_st to i64
  %rnd_m    = sub i32 2, %sign
  %has_m    = icmp ne ptr %mask, null
  br label %yl

yl:
  %y = phi i32 [ 0, %entry ], [ %yn, %ye ]
  %y64 = zext i32 %y to i64
  %dr  = mul i64 %y64, %dst_st64
  %tr  = mul i64 %y64, %w64
  %y_o = and i32 %y, 1
  %is_odd = icmp ne i32 %y_o, 0
  %y2  = lshr i32 %y, 1
  %y2_64 = zext i32 %y2 to i64
  %mr  = mul i64 %y2_64, %mst64
  br label %xl

xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %x_next ]
  %x64  = zext i32 %x to i64
  %x1   = or i32 %x, 1
  %x1_64 = zext i32 %x1 to i64
  ; Pixel 0 (even x)
  %to0  = add i64 %tr, %x64
  %p10  = getelementptr inbounds i16, ptr %tmp1, i64 %to0
  %p20  = getelementptr inbounds i16, ptr %tmp2, i64 %to0
  %v10s = load i16, ptr %p10, align 2
  %v20s = load i16, ptr %p20, align 2
  %v10  = sext i16 %v10s to i32
  %v20  = sext i16 %v20s to i32
  %df0  = sub nsw i32 %v10, %v20
  %ad0  = call i32 @llvm.abs.i32(i32 %df0, i1 false)
  %ad0r = add nuw nsw i32 %ad0, 8
  %ad0s = ashr i32 %ad0r, 8
  %m0a  = add nuw nsw i32 %ad0s, 38
  %m0   = call i32 @llvm.smin.i32(i32 %m0a, i32 64)
  %b0a  = mul nsw i32 %df0, %m0
  %b0b  = shl nsw i32 %v20, 6
  %b0c  = add nsw i32 %b0a, %b0b
  %b0d  = add nsw i32 %b0c, 512
  %b0e  = ashr i32 %b0d, 10
  %b0f  = call i32 @clamp_i32(i32 %b0e, i32 0, i32 255)
  %b0_8 = trunc i32 %b0f to i8
  %do0  = add i64 %dr, %x64
  %pd0  = getelementptr inbounds i8, ptr %dst, i64 %do0
  store i8 %b0_8, ptr %pd0, align 1
  ; Pixel 1 (odd x)
  %to1  = add i64 %tr, %x1_64
  %p11  = getelementptr inbounds i16, ptr %tmp1, i64 %to1
  %p21  = getelementptr inbounds i16, ptr %tmp2, i64 %to1
  %v11s = load i16, ptr %p11, align 2
  %v21s = load i16, ptr %p21, align 2
  %v11  = sext i16 %v11s to i32
  %v21  = sext i16 %v21s to i32
  %df1  = sub nsw i32 %v11, %v21
  %ad1  = call i32 @llvm.abs.i32(i32 %df1, i1 false)
  %ad1r = add nuw nsw i32 %ad1, 8
  %ad1s = ashr i32 %ad1r, 8
  %m1a  = add nuw nsw i32 %ad1s, 38
  %m1   = call i32 @llvm.smin.i32(i32 %m1a, i32 64)
  %b1a  = mul nsw i32 %df1, %m1
  %b1b  = shl nsw i32 %v21, 6
  %b1c  = add nsw i32 %b1a, %b1b
  %b1d  = add nsw i32 %b1c, 512
  %b1e  = ashr i32 %b1d, 10
  %b1f  = call i32 @clamp_i32(i32 %b1e, i32 0, i32 255)
  %b1_8 = trunc i32 %b1f to i8
  %do1  = add i64 %dr, %x1_64
  %pd1  = getelementptr inbounds i8, ptr %dst, i64 %do1
  store i8 %b1_8, ptr %pd1, align 1
  br i1 %has_m, label %wr_mask, label %x_next

wr_mask:
  %msum = add nuw nsw i32 %m0, %m1
  %xh   = lshr i32 %x, 1
  %xh64 = zext i32 %xh to i64
  %mo   = add i64 %mr, %xh64
  %pm   = getelementptr inbounds i8, ptr %mask, i64 %mo
  br i1 %is_odd, label %wr_m_odd, label %wr_m_even

wr_m_even:
  %ms8 = trunc i32 %msum to i8
  store i8 %ms8, ptr %pm, align 1
  br label %x_next

wr_m_odd:
  %prev8 = load i8, ptr %pm, align 1
  %prev  = zext i8 %prev8 to i32
  %m4a   = add nuw nsw i32 %msum, %prev
  %m4b   = add nuw nsw i32 %m4a, %rnd_m
  %m4c   = lshr i32 %m4b, 2
  %m4_8  = trunc i32 %m4c to i8
  store i8 %m4_8, ptr %pm, align 1
  br label %x_next

x_next:
  %xn = add nuw nsw i32 %x, 2
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye

ye:
  %yn = add nuw nsw i32 %y, 1
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %yl, label %done

done:
  ret void
}

define void @avm_v15_mask_blend_8bit(ptr %dst, i32 %dst_st, ptr %tmp1, ptr %tmp2,
                                     i32 %w, i32 %h, ptr %mask) {
entry:
  %dst_st64 = sext i32 %dst_st to i64
  %w64      = zext i32 %w to i64
  br label %yl

yl:
  %y = phi i32 [ 0, %entry ], [ %yn, %ye ]
  %y64 = zext i32 %y to i64
  %dr  = mul i64 %y64, %dst_st64
  %tr  = mul i64 %y64, %w64
  br label %xl

xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xl ]
  %x64  = zext i32 %x to i64
  %to   = add i64 %tr, %x64
  %p1   = getelementptr inbounds i16, ptr %tmp1, i64 %to
  %p2   = getelementptr inbounds i16, ptr %tmp2, i64 %to
  %pm   = getelementptr inbounds i8,  ptr %mask, i64 %to
  %v1s  = load i16, ptr %p1, align 2
  %v2s  = load i16, ptr %p2, align 2
  %m8   = load i8,  ptr %pm, align 1
  %v1   = sext i16 %v1s to i32
  %v2   = sext i16 %v2s to i32
  %m    = zext i8 %m8 to i32
  %mc   = sub nuw nsw i32 64, %m
  %a0   = mul nsw i32 %v1, %m
  %a1   = mul nsw i32 %v2, %mc
  %a2   = add nsw i32 %a0, %a1
  %a3   = add nsw i32 %a2, 512
  %a4   = ashr i32 %a3, 10
  %a5   = call i32 @clamp_i32(i32 %a4, i32 0, i32 255)
  %a8   = trunc i32 %a5 to i8
  %do   = add i64 %dr, %x64
  %pd   = getelementptr inbounds i8, ptr %dst, i64 %do
  store i8 %a8, ptr %pd, align 1
  %xn   = add nuw nsw i32 %x, 1
  %xc   = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye

ye:
  %yn = add nuw nsw i32 %y, 1
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %yl, label %done

done:
  ret void
}

; =============================================================================
; Normative AV2 Affine Warped Motion Engine (dav2d warpmv.c + mc_tmpl.c + recon_tmpl.c)
; Zero-libc, WASM-clean, 100% pure LLVM 23 IR. Shared by GLOBAL_MOTION & MM_WARP_*.
; =============================================================================

define internal i32 @avm_iclip_wmp(i32 %v) alwaysinline {
entry:
  %neg = icmp slt i32 %v, 0
  %nb  = zext i1 %neg to i32
  %v1  = add i32 %v, 32
  %v2  = sub i32 %v1, %nb
  %v3  = and i32 %v2, -64
  %r   = call i32 @clamp_i32(i32 %v3, i32 -32768, i32 32704)
  ret i32 %r
}

define i32 @avm_v15_resolve_divisor_32(i32 %d, ptr %out_shift) {
entry:
  %lz   = call i32 @llvm.ctlz.i32(i32 %d, i1 true)
  %sh   = sub i32 31, %lz
  %p2   = shl i32 1, %sh
  %e    = sub i32 %d, %p2
  %gt7  = icmp sgt i32 %sh, 7
  br i1 %gt7, label %hi, label %lo
hi:
  %sm8  = sub i32 %sh, 8
  %sm7  = sub i32 %sh, 7
  %r1   = shl i32 1, %sm8
  %er   = add i32 %e, %r1
  %fh   = lshr i32 %er, %sm7
  br label %fin
lo:
  %s7m  = sub i32 7, %sh
  %fl   = shl i32 %e, %s7m
  br label %fin
fin:
  %f    = phi i32 [ %fh, %hi ], [ %fl, %lo ]
  %shp9 = add i32 %sh, 9
  store i32 %shp9, ptr %out_shift, align 4
  %f64  = zext i32 %f to i64
  %pr   = getelementptr inbounds [129 x i16], ptr @avm_div_recip, i64 0, i64 %f64
  %rv16 = load i16, ptr %pr, align 2
  %rv   = zext i16 %rv16 to i32
  ret i32 %rv
}

define i32 @avm_v15_get_shear_params(ptr %mat6, ptr %abcd4, ptr %out_affine) {
entry:
  %p2 = getelementptr inbounds i32, ptr %mat6, i64 2
  %m2 = load i32, ptr %p2, align 4
  %bad = icmp sle i32 %m2, 0
  br i1 %bad, label %ret1, label %ok
ret1:
  ret i32 1
ok:
  %p3 = getelementptr inbounds i32, ptr %mat6, i64 3
  %p4 = getelementptr inbounds i32, ptr %mat6, i64 4
  %p5 = getelementptr inbounds i32, ptr %mat6, i64 5
  %m3 = load i32, ptr %p3, align 4
  %m4 = load i32, ptr %p4, align 4
  %m5 = load i32, ptr %p5, align 4
  %a0 = sub i32 %m2, 65536
  %alpha = call i32 @avm_iclip_wmp(i32 %a0)
  %beta  = call i32 @avm_iclip_wmp(i32 %m3)
  %shp = alloca i32, align 4
  %y   = call i32 @avm_v15_resolve_divisor_32(i32 %m2, ptr %shp)
  %sh  = load i32, ptr %shp, align 4
  %sh64 = zext i32 %sh to i64
  %sm1  = sub i64 %sh64, 1
  %rnd  = shl i64 1, %sm1
  %y64  = sext i32 %y to i64
  %m3_6 = sext i32 %m3 to i64
  %m4_6 = sext i32 %m4 to i64
  %v1a  = shl i64 %m4_6, 16
  %v1   = mul i64 %v1a, %y64
  %v1_n = icmp slt i64 %v1, 0
  %v1_a0 = sub i64 0, %v1
  %v1_a  = select i1 %v1_n, i64 %v1_a0, i64 %v1
  %v1_r  = add i64 %v1_a, %rnd
  %v1_s  = lshr i64 %v1_r, %sh64
  %v1_32 = trunc i64 %v1_s to i32
  %v1_ng = sub i32 0, %v1_32
  %g0    = select i1 %v1_n, i32 %v1_ng, i32 %v1_32
  %gamma = call i32 @avm_iclip_wmp(i32 %g0)
  %v2a  = mul i64 %m3_6, %m4_6
  %v2   = mul i64 %v2a, %y64
  %v2_n = icmp slt i64 %v2, 0
  %v2_a0 = sub i64 0, %v2
  %v2_a  = select i1 %v2_n, i64 %v2_a0, i64 %v2
  %v2_r  = add i64 %v2_a, %rnd
  %v2_s  = lshr i64 %v2_r, %sh64
  %v2_32 = trunc i64 %v2_s to i32
  %v2_ng = sub i32 0, %v2_32
  %d0    = select i1 %v2_n, i32 %v2_ng, i32 %v2_32
  %d1    = sub i32 %m5, %d0
  %d2    = sub i32 %d1, 65536
  %delta = call i32 @avm_iclip_wmp(i32 %d2)
  %a16 = trunc i32 %alpha to i16
  %b16 = trunc i32 %beta  to i16
  %g16 = trunc i32 %gamma to i16
  %d16 = trunc i32 %delta to i16
  %q0 = getelementptr inbounds i16, ptr %abcd4, i64 0
  %q1 = getelementptr inbounds i16, ptr %abcd4, i64 1
  %q2 = getelementptr inbounds i16, ptr %abcd4, i64 2
  %q3 = getelementptr inbounds i16, ptr %abcd4, i64 3
  store i16 %a16, ptr %q0, align 2
  store i16 %b16, ptr %q1, align 2
  store i16 %g16, ptr %q2, align 2
  store i16 %d16, ptr %q3, align 2
  %aa = call i32 @llvm.abs.i32(i32 %alpha, i1 false)
  %ab = call i32 @llvm.abs.i32(i32 %beta,  i1 false)
  %ag = call i32 @llvm.abs.i32(i32 %gamma, i1 false)
  %ad = call i32 @llvm.abs.i32(i32 %delta, i1 false)
  %c1a = shl i32 %aa, 2
  %c1b = mul i32 %ab, 7
  %c1  = add i32 %c1a, %c1b
  %c2a = shl i32 %ag, 2
  %c2b = shl i32 %ad, 2
  %c2  = add i32 %c2a, %c2b
  %ok1 = icmp slt i32 %c1, 196608
  %ok2 = icmp slt i32 %c2, 196608
  %aff = and i1 %ok1, %ok2
  %affi = zext i1 %aff to i32
  store i32 %affi, ptr %out_affine, align 4
  ret i32 0
}

define void @avm_v15_get_warpmv_2d(ptr %mat6, i32 %bx4, i32 %by4, i32 %bw4, i32 %bh4,
                                   i32 %iw4, i32 %ih4, i32 %mv_prec, ptr %out_r, ptr %out_c) {
entry:
  %x0 = shl i32 %bx4, 2
  %x1 = shl i32 %bw4, 1
  %x2 = add i32 %x0, %x1
  %x  = sub i32 %x2, 1
  %y0 = shl i32 %by4, 2
  %y1 = shl i32 %bh4, 1
  %y2 = add i32 %y0, %y1
  %y  = sub i32 %y2, 1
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
  %m2d = sub i32 %m2, 65536
  %m5d = sub i32 %m5, 65536
  %m0_6 = sext i32 %m0 to i64
  %m1_6 = sext i32 %m1 to i64
  %m2_6 = sext i32 %m2d to i64
  %m3_6 = sext i32 %m3 to i64
  %m4_6 = sext i32 %m4 to i64
  %m5_6 = sext i32 %m5d to i64
  %xc0 = mul i64 %m2_6, %x64
  %xc1 = mul i64 %m3_6, %y64
  %xc2 = add i64 %xc0, %xc1
  %xc  = add i64 %xc2, %m0_6
  %yc0 = mul i64 %m5_6, %y64
  %yc1 = mul i64 %m4_6, %x64
  %yc2 = add i64 %yc0, %yc1
  %yc  = add i64 %yc2, %m1_6
  %nep_b = icmp slt i32 %mv_prec, 6
  %nep   = zext i1 %nep_b to i32
  %sh    = add i32 13, %nep
  %sh64  = zext i32 %sh to i64
  %sm1   = sub i64 %sh64, 1
  %rnd   = shl i64 1, %sm1
  %nep64 = zext i32 %nep to i64
  %maxv  = sub i32 65535, %nep
  %nmaxv = sub i32 0, %maxv
  ; rx
  %xn    = icmp slt i64 %xc, 0
  %xa0   = sub i64 0, %xc
  %xa    = select i1 %xn, i64 %xa0, i64 %xc
  %xr    = add i64 %xa, %rnd
  %xs    = lshr i64 %xr, %sh64
  %xl    = shl i64 %xs, %nep64
  %x32   = trunc i64 %xl to i32
  %xng   = sub i32 0, %x32
  %rx0   = select i1 %xn, i32 %xng, i32 %x32
  %rx1   = call i32 @clamp_i32(i32 %rx0, i32 %nmaxv, i32 %maxv)
  ; ry
  %yn    = icmp slt i64 %yc, 0
  %ya0   = sub i64 0, %yc
  %ya    = select i1 %yn, i64 %ya0, i64 %yc
  %yr    = add i64 %ya, %rnd
  %ys    = lshr i64 %yr, %sh64
  %yl    = shl i64 %ys, %nep64
  %y32   = trunc i64 %yl to i32
  %yng   = sub i32 0, %y32
  %ry0   = select i1 %yn, i32 %yng, i32 %y32
  %ry1   = call i32 @clamp_i32(i32 %ry0, i32 %nmaxv, i32 %maxv)
  ; Clamp to frame bounds
  %byp   = add i32 %by4, %bh4
  %byp4  = add i32 %byp, 4
  %miny0 = shl i32 %byp4, 5
  %miny  = sub i32 0, %miny0
  %ihd   = sub i32 %ih4, %by4
  %ihp4  = add i32 %ihd, 4
  %maxy  = shl i32 %ihp4, 5
  %ry    = call i32 @clamp_i32(i32 %ry1, i32 %miny, i32 %maxy)
  %bxp   = add i32 %bx4, %bw4
  %bxp4  = add i32 %bxp, 4
  %minx0 = shl i32 %bxp4, 5
  %minx  = sub i32 0, %minx0
  %iwd   = sub i32 %iw4, %bx4
  %iwp4  = add i32 %iwd, 4
  %maxx  = shl i32 %iwp4, 5
  %rx    = call i32 @clamp_i32(i32 %rx1, i32 %minx, i32 %maxx)
  store i32 %ry, ptr %out_r, align 4
  store i32 %rx, ptr %out_c, align 4
  ret void
}

define void @avm_v15_get_gmv_2d(i32 %type, ptr %mat6, i32 %bx4, i32 %by4, i32 %bw4, i32 %bh4,
                                i32 %iw4, i32 %ih4, i32 %mv_prec, ptr %out_r, ptr %out_c) {
entry:
  %is_id = icmp eq i32 %type, 0
  br i1 %is_id, label %ret0, label %do_aff
ret0:
  store i32 0, ptr %out_r, align 4
  store i32 0, ptr %out_c, align 4
  ret void
do_aff:
  call void @avm_v15_get_warpmv_2d(ptr %mat6, i32 %bx4, i32 %by4, i32 %bw4, i32 %bh4, i32 %iw4, i32 %ih4, i32 %mv_prec, ptr %out_r, ptr %out_c)
  ret void
}

define internal void @avm_v15_warp_emu_edge(i32 %bw, i32 %bh, i32 %iw, i32 %ih,
                                            i32 %x, i32 %y, ptr %dst, i32 %dst_st,
                                            ptr %ref, i32 %ref_st) {
entry:
  %dst_st64 = sext i32 %dst_st to i64
  %ref_st64 = sext i32 %ref_st to i64
  %iwm1 = sub i32 %iw, 1
  %ihm1 = sub i32 %ih, 1
  br label %yl
yl:
  %j = phi i32 [ 0, %entry ], [ %jn, %ye ]
  %sy0 = add i32 %y, %j
  %sy  = call i32 @clamp_i32(i32 %sy0, i32 0, i32 %ihm1)
  %sy64 = sext i32 %sy to i64
  %rr   = mul i64 %sy64, %ref_st64
  %j64  = zext i32 %j to i64
  %dr   = mul i64 %j64, %dst_st64
  br label %xl
xl:
  %i = phi i32 [ 0, %yl ], [ %in, %xl ]
  %sx0 = add i32 %x, %i
  %sx  = call i32 @clamp_i32(i32 %sx0, i32 0, i32 %iwm1)
  %sx64 = sext i32 %sx to i64
  %ro   = add i64 %rr, %sx64
  %pr   = getelementptr inbounds i8, ptr %ref, i64 %ro
  %v    = load i8, ptr %pr, align 1
  %i64  = zext i32 %i to i64
  %do   = add i64 %dr, %i64
  %pd   = getelementptr inbounds i8, ptr %dst, i64 %do
  store i8 %v, ptr %pd, align 1
  %in   = add nuw nsw i32 %i, 1
  %xc   = icmp slt i32 %in, %bw
  br i1 %xc, label %xl, label %ye
ye:
  %jn = add nuw nsw i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @avm_v15_warp_affine_8x8(ptr %dst8, ptr %dst16, i32 %dst_st,
                                              ptr %src, i32 %src_st, ptr %abcd4, i32 %mx0, i32 %my0) {
entry:
  %mid = alloca [120 x i16], align 16
  %src_st64 = sext i32 %src_st to i64
  %dst_st64 = sext i32 %dst_st to i64
  %pa = getelementptr inbounds i16, ptr %abcd4, i64 0
  %pb = getelementptr inbounds i16, ptr %abcd4, i64 1
  %pg = getelementptr inbounds i16, ptr %abcd4, i64 2
  %pd = getelementptr inbounds i16, ptr %abcd4, i64 3
  %a16 = load i16, ptr %pa, align 2
  %b16 = load i16, ptr %pb, align 2
  %g16 = load i16, ptr %pg, align 2
  %d16 = load i16, ptr %pd, align 2
  %alpha = sext i16 %a16 to i32
  %beta  = sext i16 %b16 to i32
  %gamma = sext i16 %g16 to i32
  %delta = sext i16 %d16 to i32
  %s3 = mul i64 %src_st64, -3
  %src_base = getelementptr inbounds i8, ptr %src, i64 %s3
  br label %h_yl

h_yl:
  %hy = phi i32 [ 0, %entry ], [ %hyn, %h_ye ]
  %mx = phi i32 [ %mx0, %entry ], [ %mx_n, %h_ye ]
  %hy64 = zext i32 %hy to i64
  %hso  = mul i64 %hy64, %src_st64
  %hmo  = shl i32 %hy, 3
  br label %h_xl
h_xl:
  %hx  = phi i32 [ 0, %h_yl ], [ %hxn, %h_xl ]
  %tmx = phi i32 [ %mx, %h_yl ], [ %tmx_n, %h_xl ]
  %fi0 = add i32 %tmx, 512
  %fi1 = ashr i32 %fi0, 10
  %fi2 = add i32 %fi1, 192
  %fi3 = shl i32 %fi2, 3
  %fi64 = sext i32 %fi3 to i64
  %pf0 = getelementptr inbounds [3592 x i8], ptr @avm_mc_warp_filter, i64 0, i64 %fi64
  %hx64 = zext i32 %hx to i64
  %sx0 = add i64 %hso, %hx64
  %sx_m3 = sub i64 %sx0, 3
  %ps0 = getelementptr inbounds i8, ptr %src_base, i64 %sx_m3
  %v_s8 = load <8 x i8>, ptr %ps0, align 1
  %v_f8 = load <8 x i8>, ptr %pf0, align 1
  %v_s32 = zext <8 x i8> %v_s8 to <8 x i32>
  %v_f32 = sext <8 x i8> %v_f8 to <8 x i32>
  %v_p32 = mul nsw <8 x i32> %v_s32, %v_f32
  %hsum  = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %v_p32)
  %hsumr = add nsw i32 %hsum, 4
  %hval  = ashr i32 %hsumr, 3
  %hval16 = trunc i32 %hval to i16
  %mi   = add i32 %hmo, %hx
  %mi64 = zext i32 %mi to i64
  %pm   = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %mi64
  store i16 %hval16, ptr %pm, align 2
  %tmx_n = add i32 %tmx, %alpha
  %hxn   = add nuw nsw i32 %hx, 1
  %hxc   = icmp slt i32 %hxn, 8
  br i1 %hxc, label %h_xl, label %h_ye
h_ye:
  %mx_n = add i32 %mx, %beta
  %hyn  = add nuw nsw i32 %hy, 1
  %hyc  = icmp slt i32 %hyn, 15
  br i1 %hyc, label %h_yl, label %v_init

v_init:
  %is16 = icmp ne ptr %dst16, null
  br label %v_yl

v_yl:
  %vy = phi i32 [ 0, %v_init ], [ %vyn, %v_ye ]
  %my = phi i32 [ %my0, %v_init ], [ %my_n, %v_ye ]
  %vy64 = zext i32 %vy to i64
  %vdo  = mul i64 %vy64, %dst_st64
  br label %v_xl
v_xl:
  %vx  = phi i32 [ 0, %v_yl ], [ %vxn, %v_xnext ]
  %tmy = phi i32 [ %my, %v_yl ], [ %tmy_n, %v_xnext ]
  %vf0 = add i32 %tmy, 512
  %vf1 = ashr i32 %vf0, 10
  %vf2 = add i32 %vf1, 192
  %vf3 = shl i32 %vf2, 3
  %vf64 = sext i32 %vf3 to i64
  %pvf = getelementptr inbounds [3592 x i8], ptr @avm_mc_warp_filter, i64 0, i64 %vf64
  %m0i = add i32 %vy, 0
  %m1i = add i32 %vy, 1
  %m2i = add i32 %vy, 2
  %m3i = add i32 %vy, 3
  %m4i = add i32 %vy, 4
  %m5i = add i32 %vy, 5
  %m6i = add i32 %vy, 6
  %m7i = add i32 %vy, 7
  %o0 = add i32 %vx, 0
  %r0 = shl i32 %m0i, 3
  %r1 = shl i32 %m1i, 3
  %r2 = shl i32 %m2i, 3
  %r3 = shl i32 %m3i, 3
  %r4 = shl i32 %m4i, 3
  %r5 = shl i32 %m5i, 3
  %r6 = shl i32 %m6i, 3
  %r7 = shl i32 %m7i, 3
  %i0 = add i32 %r0, %o0
  %i1 = add i32 %r1, %o0
  %i2 = add i32 %r2, %o0
  %i3 = add i32 %r3, %o0
  %i4 = add i32 %r4, %o0
  %i5 = add i32 %r5, %o0
  %i6 = add i32 %r6, %o0
  %i7 = add i32 %r7, %o0
  %i0_6 = zext i32 %i0 to i64
  %i1_6 = zext i32 %i1 to i64
  %i2_6 = zext i32 %i2 to i64
  %i3_6 = zext i32 %i3 to i64
  %i4_6 = zext i32 %i4 to i64
  %i5_6 = zext i32 %i5 to i64
  %i6_6 = zext i32 %i6 to i64
  %i7_6 = zext i32 %i7 to i64
  %pm0 = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %i0_6
  %pm1 = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %i1_6
  %pm2 = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %i2_6
  %pm3 = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %i3_6
  %pm4 = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %i4_6
  %pm5 = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %i5_6
  %pm6 = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %i6_6
  %pm7 = getelementptr inbounds [120 x i16], ptr %mid, i64 0, i64 %i7_6
  %mv0 = load i16, ptr %pm0, align 2
  %mv1 = load i16, ptr %pm1, align 2
  %mv2 = load i16, ptr %pm2, align 2
  %mv3 = load i16, ptr %pm3, align 2
  %mv4 = load i16, ptr %pm4, align 2
  %mv5 = load i16, ptr %pm5, align 2
  %mv6 = load i16, ptr %pm6, align 2
  %mv7 = load i16, ptr %pm7, align 2
  %vm0 = insertelement <8 x i16> poison, i16 %mv0, i32 0
  %vm1 = insertelement <8 x i16> %vm0, i16 %mv1, i32 1
  %vm2 = insertelement <8 x i16> %vm1, i16 %mv2, i32 2
  %vm3 = insertelement <8 x i16> %vm2, i16 %mv3, i32 3
  %vm4 = insertelement <8 x i16> %vm3, i16 %mv4, i32 4
  %vm5 = insertelement <8 x i16> %vm4, i16 %mv5, i32 5
  %vm6 = insertelement <8 x i16> %vm5, i16 %mv6, i32 6
  %vm7 = insertelement <8 x i16> %vm6, i16 %mv7, i32 7
  %vf8 = load <8 x i8>, ptr %pvf, align 1
  %vm32 = sext <8 x i16> %vm7 to <8 x i32>
  %vf32 = sext <8 x i8> %vf8 to <8 x i32>
  %vp32 = mul nsw <8 x i32> %vm32, %vf32
  %vsum = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %vp32)
  %vx64 = zext i32 %vx to i64
  %do   = add i64 %vdo, %vx64
  br i1 %is16, label %v_st16, label %v_st8
v_st16:
  %vs16a = add nsw i32 %vsum, 64
  %vs16b = ashr i32 %vs16a, 7
  %vs16  = trunc i32 %vs16b to i16
  %pd16  = getelementptr inbounds i16, ptr %dst16, i64 %do
  store i16 %vs16, ptr %pd16, align 2
  br label %v_xnext
v_st8:
  %vs8a = add nsw i32 %vsum, 1024
  %vs8b = ashr i32 %vs8a, 11
  %vs8c = call i32 @clamp_i32(i32 %vs8b, i32 0, i32 255)
  %vs8  = trunc i32 %vs8c to i8
  %pd8  = getelementptr inbounds i8, ptr %dst8, i64 %do
  store i8 %vs8, ptr %pd8, align 1
  br label %v_xnext
v_xnext:
  %tmy_n = add i32 %tmy, %gamma
  %vxn   = add nuw nsw i32 %vx, 1
  %vxc   = icmp slt i32 %vxn, 8
  br i1 %vxc, label %v_xl, label %v_ye
v_ye:
  %my_n = add i32 %my, %delta
  %vyn  = add nuw nsw i32 %vy, 1
  %vyc  = icmp slt i32 %vyn, 8
  br i1 %vyc, label %v_yl, label %done
done:
  ret void
}

define internal void @avm_v15_ext_warp4x4(ptr %dst8, ptr %dst16, i32 %dst_st,
                                          ptr %src, i32 %src_st, i32 %mx, i32 %my) {
entry:
  %mid = alloca [44 x i16], align 16
  %src_st64 = sext i32 %src_st to i64
  %dst_st64 = sext i32 %dst_st to i64
  %is16 = icmp ne ptr %dst16, null
  %has_h = icmp ne i32 %mx, 0
  %has_v = icmp ne i32 %my, 0
  br i1 %has_h, label %h_on, label %h_off

h_on:
  %mxm1 = sub i32 %mx, 1
  %mxo  = shl i32 %mxm1, 3
  %mxo64 = zext i32 %mxo to i64
  %pfh  = getelementptr inbounds [504 x i8], ptr @avm_ext_warp_filter, i64 0, i64 %mxo64
  %fh8  = load <8 x i8>, ptr %pfh, align 1
  %fh32 = sext <8 x i8> %fh8 to <8 x i32>
  br i1 %has_v, label %hv_both, label %h_only

hv_both:
  %mym1 = sub i32 %my, 1
  %myo  = shl i32 %mym1, 3
  %myo64 = zext i32 %myo to i64
  %pfv  = getelementptr inbounds [504 x i8], ptr @avm_ext_warp_filter, i64 0, i64 %myo64
  %fv8  = load <8 x i8>, ptr %pfv, align 1
  %fv32 = sext <8 x i8> %fv8 to <8 x i32>
  %s3   = mul i64 %src_st64, -3
  %sb   = getelementptr inbounds i8, ptr %src, i64 %s3
  br label %hb_yl
hb_yl:
  %hby = phi i32 [ 0, %hv_both ], [ %hbyn, %hb_ye ]
  %hby64 = zext i32 %hby to i64
  %hbso  = mul i64 %hby64, %src_st64
  %hbmo  = shl i32 %hby, 2
  br label %hb_xl
hb_xl:
  %hbx = phi i32 [ 0, %hb_yl ], [ %hbxn, %hb_xl ]
  %hbx64 = zext i32 %hbx to i64
  %hbs0 = add i64 %hbso, %hbx64
  %hbsm = sub i64 %hbs0, 3
  %phbs = getelementptr inbounds i8, ptr %sb, i64 %hbsm
  %s8b  = load <8 x i8>, ptr %phbs, align 1
  %s32b = zext <8 x i8> %s8b to <8 x i32>
  %p32b = mul nsw <8 x i32> %s32b, %fh32
  %sumh = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %p32b)
  %sh_r = add nsw i32 %sumh, 4
  %sh_v = ashr i32 %sh_r, 3
  %sh16 = trunc i32 %sh_v to i16
  %mbi  = add i32 %hbmo, %hbx
  %mbi6 = zext i32 %mbi to i64
  %pmb  = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %mbi6
  store i16 %sh16, ptr %pmb, align 2
  %hbxn = add nuw nsw i32 %hbx, 1
  %hbxc = icmp slt i32 %hbxn, 4
  br i1 %hbxc, label %hb_xl, label %hb_ye
hb_ye:
  %hbyn = add nuw nsw i32 %hby, 1
  %hbyc = icmp slt i32 %hbyn, 11
  br i1 %hbyc, label %hb_yl, label %vb_yl
vb_yl:
  %vby = phi i32 [ 0, %hb_ye ], [ %vbyn, %vb_ye ]
  %vby64 = zext i32 %vby to i64
  %vbdo  = mul i64 %vby64, %dst_st64
  br label %vb_xl
vb_xl:
  %vbx = phi i32 [ 0, %vb_yl ], [ %vbxn, %vb_xn ]
  %vr0 = shl i32 %vby, 2
  %vp1 = add i32 %vby, 1
  %vp2 = add i32 %vby, 2
  %vp3 = add i32 %vby, 3
  %vp4 = add i32 %vby, 4
  %vp5 = add i32 %vby, 5
  %vp6 = add i32 %vby, 6
  %vp7 = add i32 %vby, 7
  %vr1 = shl i32 %vp1, 2
  %vr2 = shl i32 %vp2, 2
  %vr3 = shl i32 %vp3, 2
  %vr4 = shl i32 %vp4, 2
  %vr5 = shl i32 %vp5, 2
  %vr6 = shl i32 %vp6, 2
  %vr7 = shl i32 %vp7, 2
  %vi0 = add i32 %vr0, %vbx
  %vi1 = add i32 %vr1, %vbx
  %vi2 = add i32 %vr2, %vbx
  %vi3 = add i32 %vr3, %vbx
  %vi4 = add i32 %vr4, %vbx
  %vi5 = add i32 %vr5, %vbx
  %vi6 = add i32 %vr6, %vbx
  %vi7 = add i32 %vr7, %vbx
  %vi0_6 = zext i32 %vi0 to i64
  %vi1_6 = zext i32 %vi1 to i64
  %vi2_6 = zext i32 %vi2 to i64
  %vi3_6 = zext i32 %vi3 to i64
  %vi4_6 = zext i32 %vi4 to i64
  %vi5_6 = zext i32 %vi5 to i64
  %vi6_6 = zext i32 %vi6 to i64
  %vi7_6 = zext i32 %vi7 to i64
  %q0 = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %vi0_6
  %q1 = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %vi1_6
  %q2 = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %vi2_6
  %q3 = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %vi3_6
  %q4 = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %vi4_6
  %q5 = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %vi5_6
  %q6 = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %vi6_6
  %q7 = getelementptr inbounds [44 x i16], ptr %mid, i64 0, i64 %vi7_6
  %b0 = load i16, ptr %q0, align 2
  %b1 = load i16, ptr %q1, align 2
  %b2 = load i16, ptr %q2, align 2
  %b3 = load i16, ptr %q3, align 2
  %b4 = load i16, ptr %q4, align 2
  %b5 = load i16, ptr %q5, align 2
  %b6 = load i16, ptr %q6, align 2
  %b7 = load i16, ptr %q7, align 2
  %u0 = insertelement <8 x i16> poison, i16 %b0, i32 0
  %u1 = insertelement <8 x i16> %u0, i16 %b1, i32 1
  %u2 = insertelement <8 x i16> %u1, i16 %b2, i32 2
  %u3 = insertelement <8 x i16> %u2, i16 %b3, i32 3
  %u4 = insertelement <8 x i16> %u3, i16 %b4, i32 4
  %u5 = insertelement <8 x i16> %u4, i16 %b5, i32 5
  %u6 = insertelement <8 x i16> %u5, i16 %b6, i32 6
  %u7 = insertelement <8 x i16> %u6, i16 %b7, i32 7
  %u32 = sext <8 x i16> %u7 to <8 x i32>
  %wp32 = mul nsw <8 x i32> %u32, %fv32
  %wsum = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %wp32)
  %vbx64 = zext i32 %vbx to i64
  %vbdo2 = add i64 %vbdo, %vbx64
  br i1 %is16, label %vb_s16, label %vb_s8
vb_s16:
  %w16a = add nsw i32 %wsum, 64
  %w16b = ashr i32 %w16a, 7
  %w16  = trunc i32 %w16b to i16
  %pw16 = getelementptr inbounds i16, ptr %dst16, i64 %vbdo2
  store i16 %w16, ptr %pw16, align 2
  br label %vb_xn
vb_s8:
  %w8a = add nsw i32 %wsum, 1024
  %w8b = ashr i32 %w8a, 11
  %w8c = call i32 @clamp_i32(i32 %w8b, i32 0, i32 255)
  %w8  = trunc i32 %w8c to i8
  %pw8 = getelementptr inbounds i8, ptr %dst8, i64 %vbdo2
  store i8 %w8, ptr %pw8, align 1
  br label %vb_xn
vb_xn:
  %vbxn = add nuw nsw i32 %vbx, 1
  %vbxc = icmp slt i32 %vbxn, 4
  br i1 %vbxc, label %vb_xl, label %vb_ye
vb_ye:
  %vbyn = add nuw nsw i32 %vby, 1
  %vbyc = icmp slt i32 %vbyn, 4
  br i1 %vbyc, label %vb_yl, label %done

h_only:
  br label %ho_yl
ho_yl:
  %hoy = phi i32 [ 0, %h_only ], [ %hoyn, %ho_ye ]
  %hoy64 = zext i32 %hoy to i64
  %hoso  = mul i64 %hoy64, %src_st64
  %hodo  = mul i64 %hoy64, %dst_st64
  br label %ho_xl
ho_xl:
  %hox = phi i32 [ 0, %ho_yl ], [ %hoxn, %ho_xn ]
  %hox64 = zext i32 %hox to i64
  %hos0  = add i64 %hoso, %hox64
  %hosm  = sub i64 %hos0, 3
  %phos  = getelementptr inbounds i8, ptr %src, i64 %hosm
  %s8ho  = load <8 x i8>, ptr %phos, align 1
  %s32ho = zext <8 x i8> %s8ho to <8 x i32>
  %p32ho = mul nsw <8 x i32> %s32ho, %fh32
  %sumho = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %p32ho)
  %hod2  = add i64 %hodo, %hox64
  br i1 %is16, label %ho_s16, label %ho_s8
ho_s16:
  %ho16a = add nsw i32 %sumho, 4
  %ho16b = ashr i32 %ho16a, 3
  %ho16  = trunc i32 %ho16b to i16
  %pho16 = getelementptr inbounds i16, ptr %dst16, i64 %hod2
  store i16 %ho16, ptr %pho16, align 2
  br label %ho_xn
ho_s8:
  ; intermediate_rnd = (1<<7)>>1 + (1<<3)>>1 = 68 (dav2d mc_tmpl.c:150, 187)
  %ho8a = add nsw i32 %sumho, 68
  %ho8b = ashr i32 %ho8a, 7
  %ho8c = call i32 @clamp_i32(i32 %ho8b, i32 0, i32 255)
  %ho8  = trunc i32 %ho8c to i8
  %pho8 = getelementptr inbounds i8, ptr %dst8, i64 %hod2
  store i8 %ho8, ptr %pho8, align 1
  br label %ho_xn
ho_xn:
  %hoxn = add nuw nsw i32 %hox, 1
  %hoxc = icmp slt i32 %hoxn, 4
  br i1 %hoxc, label %ho_xl, label %ho_ye
ho_ye:
  %hoyn = add nuw nsw i32 %hoy, 1
  %hoyc = icmp slt i32 %hoyn, 4
  br i1 %hoyc, label %ho_yl, label %done

h_off:
  br i1 %has_v, label %v_only, label %copy_only

v_only:
  %vm1   = sub i32 %my, 1
  %vmo   = shl i32 %vm1, 3
  %vmo64 = zext i32 %vmo to i64
  %pfvo  = getelementptr inbounds [504 x i8], ptr @avm_ext_warp_filter, i64 0, i64 %vmo64
  %fvo8  = load <8 x i8>, ptr %pfvo, align 1
  %fvo32 = sext <8 x i8> %fvo8 to <8 x i32>
  %sv3   = mul i64 %src_st64, -3
  %svb   = getelementptr inbounds i8, ptr %src, i64 %sv3
  br label %vo_yl
vo_yl:
  %voy = phi i32 [ 0, %v_only ], [ %voyn, %vo_ye ]
  %voy64 = zext i32 %voy to i64
  %vodo  = mul i64 %voy64, %dst_st64
  br label %vo_xl
vo_xl:
  %vox = phi i32 [ 0, %vo_yl ], [ %voxn, %vo_xn ]
  %vox64 = zext i32 %vox to i64
  %k0 = add i64 %voy64, 0
  %k1 = add i64 %voy64, 1
  %k2 = add i64 %voy64, 2
  %k3 = add i64 %voy64, 3
  %k4 = add i64 %voy64, 4
  %k5 = add i64 %voy64, 5
  %k6 = add i64 %voy64, 6
  %k7 = add i64 %voy64, 7
  %sr0 = mul i64 %k0, %src_st64
  %sr1 = mul i64 %k1, %src_st64
  %sr2 = mul i64 %k2, %src_st64
  %sr3 = mul i64 %k3, %src_st64
  %sr4 = mul i64 %k4, %src_st64
  %sr5 = mul i64 %k5, %src_st64
  %sr6 = mul i64 %k6, %src_st64
  %sr7 = mul i64 %k7, %src_st64
  %so0 = add i64 %sr0, %vox64
  %so1 = add i64 %sr1, %vox64
  %so2 = add i64 %sr2, %vox64
  %so3 = add i64 %sr3, %vox64
  %so4 = add i64 %sr4, %vox64
  %so5 = add i64 %sr5, %vox64
  %so6 = add i64 %sr6, %vox64
  %so7 = add i64 %sr7, %vox64
  %psv0 = getelementptr inbounds i8, ptr %svb, i64 %so0
  %psv1 = getelementptr inbounds i8, ptr %svb, i64 %so1
  %psv2 = getelementptr inbounds i8, ptr %svb, i64 %so2
  %psv3 = getelementptr inbounds i8, ptr %svb, i64 %so3
  %psv4 = getelementptr inbounds i8, ptr %svb, i64 %so4
  %psv5 = getelementptr inbounds i8, ptr %svb, i64 %so5
  %psv6 = getelementptr inbounds i8, ptr %svb, i64 %so6
  %psv7 = getelementptr inbounds i8, ptr %svb, i64 %so7
  %c0 = load i8, ptr %psv0, align 1
  %c1 = load i8, ptr %psv1, align 1
  %c2 = load i8, ptr %psv2, align 1
  %c3 = load i8, ptr %psv3, align 1
  %c4 = load i8, ptr %psv4, align 1
  %c5 = load i8, ptr %psv5, align 1
  %c6 = load i8, ptr %psv6, align 1
  %c7 = load i8, ptr %psv7, align 1
  %w0 = insertelement <8 x i8> poison, i8 %c0, i32 0
  %w1 = insertelement <8 x i8> %w0, i8 %c1, i32 1
  %w2 = insertelement <8 x i8> %w1, i8 %c2, i32 2
  %w3 = insertelement <8 x i8> %w2, i8 %c3, i32 3
  %w4 = insertelement <8 x i8> %w3, i8 %c4, i32 4
  %w5 = insertelement <8 x i8> %w4, i8 %c5, i32 5
  %w6 = insertelement <8 x i8> %w5, i8 %c6, i32 6
  %w7 = insertelement <8 x i8> %w6, i8 %c7, i32 7
  %w32 = zext <8 x i8> %w7 to <8 x i32>
  %vp = mul nsw <8 x i32> %w32, %fvo32
  %sumvo = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %vp)
  %vod2  = add i64 %vodo, %vox64
  br i1 %is16, label %vo_s16, label %vo_s8
vo_s16:
  %vo16a = add nsw i32 %sumvo, 4
  %vo16b = ashr i32 %vo16a, 3
  %vo16  = trunc i32 %vo16b to i16
  %pvo16 = getelementptr inbounds i16, ptr %dst16, i64 %vod2
  store i16 %vo16, ptr %pvo16, align 2
  br label %vo_xn
vo_s8:
  %vo8a = add nsw i32 %sumvo, 64
  %vo8b = ashr i32 %vo8a, 7
  %vo8c = call i32 @clamp_i32(i32 %vo8b, i32 0, i32 255)
  %vo8  = trunc i32 %vo8c to i8
  %pvo8 = getelementptr inbounds i8, ptr %dst8, i64 %vod2
  store i8 %vo8, ptr %pvo8, align 1
  br label %vo_xn
vo_xn:
  %voxn = add nuw nsw i32 %vox, 1
  %voxc = icmp slt i32 %voxn, 4
  br i1 %voxc, label %vo_xl, label %vo_ye
vo_ye:
  %voyn = add nuw nsw i32 %voy, 1
  %voyc = icmp slt i32 %voyn, 4
  br i1 %voyc, label %vo_yl, label %done

copy_only:
  br label %cp_yl
cp_yl:
  %cpy = phi i32 [ 0, %copy_only ], [ %cpyn, %cp_ye ]
  %cpy64 = zext i32 %cpy to i64
  %cpso  = mul i64 %cpy64, %src_st64
  %cpdo  = mul i64 %cpy64, %dst_st64
  br label %cp_xl
cp_xl:
  %cpx = phi i32 [ 0, %cp_yl ], [ %cpxn, %cp_xn ]
  %cpx64 = zext i32 %cpx to i64
  %cps2  = add i64 %cpso, %cpx64
  %cpd2  = add i64 %cpdo, %cpx64
  %pcps  = getelementptr inbounds i8, ptr %src, i64 %cps2
  %cpv   = load i8, ptr %pcps, align 1
  br i1 %is16, label %cp_s16, label %cp_s8
cp_s16:
  %cpz   = zext i8 %cpv to i16
  %cpsh  = shl i16 %cpz, 4
  %pcp16 = getelementptr inbounds i16, ptr %dst16, i64 %cpd2
  store i16 %cpsh, ptr %pcp16, align 2
  br label %cp_xn
cp_s8:
  %pcp8 = getelementptr inbounds i8, ptr %dst8, i64 %cpd2
  store i8 %cpv, ptr %pcp8, align 1
  br label %cp_xn
cp_xn:
  %cpxn = add nuw nsw i32 %cpx, 1
  %cpxc = icmp slt i32 %cpxn, 4
  br i1 %cpxc, label %cp_xl, label %cp_ye
cp_ye:
  %cpyn = add nuw nsw i32 %cpy, 1
  %cpyc = icmp slt i32 %cpyn, 4
  br i1 %cpyc, label %cp_yl, label %done

done:
  ret void
}

define void @avm_v15_warp_affine_block(ptr %ref, i32 %ref_st, i32 %iw4, i32 %ih4,
                                       ptr %dst8, ptr %dst16, i32 %dst_st,
                                       i32 %bx4, i32 %by4, i32 %bw4, i32 %bh4,
                                       i32 %ss_hor, i32 %ss_ver,
                                       ptr %mat6, ptr %abcd4, i32 %is_affine) {
entry:
  %emu = alloca [512 x i8], align 16
  %ref_st64 = sext i32 %ref_st to i64
  %dst_st64 = sext i32 %dst_st to i64
  %hmul = lshr i32 4, %ss_hor
  %vmul = lshr i32 4, %ss_ver
  %w    = mul i32 %bw4, %hmul
  %h    = mul i32 %bh4, %vmul
  %iw0  = shl i32 %iw4, 2
  %ih0  = shl i32 %ih4, 2
  %iw   = lshr i32 %iw0, %ss_hor
  %ih   = lshr i32 %ih0, %ss_ver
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
  %m0_6 = sext i32 %m0 to i64
  %m1_6 = sext i32 %m1 to i64
  %m2_6 = sext i32 %m2 to i64
  %m3_6 = sext i32 %m3 to i64
  %m4_6 = sext i32 %m4 to i64
  %m5_6 = sext i32 %m5 to i64
  %ss_h64 = zext i32 %ss_hor to i64
  %ss_v64 = zext i32 %ss_ver to i64
  %bx_px = shl i32 %bx4, 2
  %by_px = shl i32 %by4, 2
  %mn_wh = call i32 @llvm.smin.i32(i32 %w, i32 %h)
  %ge8   = icmp sge i32 %mn_wh, 8
  %aff_b = icmp ne i32 %is_affine, 0
  %use_a = and i1 %aff_b, %ge8
  %is16  = icmp ne ptr %dst16, null
  br i1 %use_a, label %aff_init, label %ext_init

aff_init:
  %pa = getelementptr inbounds i16, ptr %abcd4, i64 0
  %pb = getelementptr inbounds i16, ptr %abcd4, i64 1
  %pg = getelementptr inbounds i16, ptr %abcd4, i64 2
  %pd = getelementptr inbounds i16, ptr %abcd4, i64 3
  %a16 = load i16, ptr %pa, align 2
  %b16 = load i16, ptr %pb, align 2
  %g16 = load i16, ptr %pg, align 2
  %d16 = load i16, ptr %pd, align 2
  %alpha = sext i16 %a16 to i32
  %beta  = sext i16 %b16 to i32
  %gamma = sext i16 %g16 to i32
  %delta = sext i16 %d16 to i32
  %a4 = shl i32 %alpha, 2
  %b7 = mul i32 %beta, 7
  %ab_sub = add i32 %a4, %b7
  %g4 = shl i32 %gamma, 2
  %d4 = shl i32 %delta, 2
  %gd_sub = add i32 %g4, %d4
  %iw_lim = sub i32 %iw, 12
  %ih_lim = sub i32 %ih, 12
  br label %aff_yl

aff_yl:
  %ay = phi i32 [ 0, %aff_init ], [ %ayn, %aff_ye ]
  %ay4 = add i32 %ay, 4
  %ays = shl i32 %ay4, %ss_ver
  %sy_a = add i32 %by_px, %ays
  %sy_a6 = sext i32 %sy_a to i64
  %m3y_a0 = mul i64 %m3_6, %sy_a6
  %m3y_a  = add i64 %m3y_a0, %m0_6
  %m5y_a0 = mul i64 %m5_6, %sy_a6
  %m5y_a  = add i64 %m5y_a0, %m1_6
  %ay64 = zext i32 %ay to i64
  %ado_y = mul i64 %ay64, %dst_st64
  br label %aff_xl
aff_xl:
  %ax = phi i32 [ 0, %aff_yl ], [ %axn, %aff_xn ]
  %ax4 = add i32 %ax, 4
  %axs = shl i32 %ax4, %ss_hor
  %sx_a = add i32 %bx_px, %axs
  %sx_a6 = sext i32 %sx_a to i64
  %mvx_a0 = mul i64 %m2_6, %sx_a6
  %mvx_a1 = add i64 %mvx_a0, %m3y_a
  %mvx_a  = ashr i64 %mvx_a1, %ss_h64
  %mvy_a0 = mul i64 %m4_6, %sx_a6
  %mvy_a1 = add i64 %mvy_a0, %m5y_a
  %mvy_a  = ashr i64 %mvy_a1, %ss_v64
  %dx_a0 = ashr i64 %mvx_a, 16
  %dx_a1 = trunc i64 %dx_a0 to i32
  %dx_a  = sub i32 %dx_a1, 4
  %mx_a0 = trunc i64 %mvx_a to i32
  %mx_a1 = and i32 %mx_a0, 65535
  %mx_a2 = sub i32 %mx_a1, %ab_sub
  %mx_a  = and i32 %mx_a2, -64
  %dy_a0 = ashr i64 %mvy_a, 16
  %dy_a1 = trunc i64 %dy_a0 to i32
  %dy_a  = sub i32 %dy_a1, 4
  %my_a0 = trunc i64 %mvy_a to i32
  %my_a1 = and i32 %my_a0, 65535
  %my_a2 = sub i32 %my_a1, %gd_sub
  %my_a  = and i32 %my_a2, -64
  %oob0 = icmp slt i32 %dx_a, 3
  %oob1 = icmp sgt i32 %dx_a, %iw_lim
  %oob2 = icmp slt i32 %dy_a, 3
  %oob3 = icmp sgt i32 %dy_a, %ih_lim
  %ooba = or i1 %oob0, %oob1
  %oobb = or i1 %oob2, %oob3
  %oob  = or i1 %ooba, %oobb
  br i1 %oob, label %aff_emu, label %aff_dir
aff_emu:
  %ex_a = sub i32 %dx_a, 3
  %ey_a = sub i32 %dy_a, 3
  call void @avm_v15_warp_emu_edge(i32 15, i32 15, i32 %iw, i32 %ih, i32 %ex_a, i32 %ey_a, ptr %emu, i32 32, ptr %ref, i32 %ref_st)
  %ep_a = getelementptr inbounds [512 x i8], ptr %emu, i64 0, i64 99
  br label %aff_call
aff_dir:
  %dy_a6 = sext i32 %dy_a to i64
  %dx_a6 = sext i32 %dx_a to i64
  %ro_a0 = mul i64 %dy_a6, %ref_st64
  %ro_a  = add i64 %ro_a0, %dx_a6
  %rp_a  = getelementptr inbounds i8, ptr %ref, i64 %ro_a
  br label %aff_call
aff_call:
  %sr_a  = phi ptr [ %ep_a, %aff_emu ], [ %rp_a, %aff_dir ]
  %st_a  = phi i32 [ 32,    %aff_emu ], [ %ref_st, %aff_dir ]
  %ax64  = zext i32 %ax to i64
  %ado   = add i64 %ado_y, %ax64
  %ad8   = getelementptr inbounds i8,  ptr %dst8,  i64 %ado
  %ad16  = getelementptr inbounds i16, ptr %dst16, i64 %ado
  %cd8   = select i1 %is16, ptr null,  ptr %ad8
  %cd16  = select i1 %is16, ptr %ad16, ptr null
  call void @avm_v15_warp_affine_8x8(ptr %cd8, ptr %cd16, i32 %dst_st, ptr %sr_a, i32 %st_a, ptr %abcd4, i32 %mx_a, i32 %my_a)
  br label %aff_xn
aff_xn:
  %axn = add nuw nsw i32 %ax, 8
  %axc = icmp slt i32 %axn, %w
  br i1 %axc, label %aff_xl, label %aff_ye
aff_ye:
  %ayn = add nuw nsw i32 %ay, 8
  %ayc = icmp slt i32 %ayn, %h
  br i1 %ayc, label %aff_yl, label %done

ext_init:
  %sw = call i32 @llvm.smin.i32(i32 %w, i32 8)
  %sh = call i32 @llvm.smin.i32(i32 %h, i32 8)
  %hsw = lshr i32 %sw, 1
  %hsh = lshr i32 %sh, 1
  %iwm1_e = sub i32 %iw, 1
  %ihm1_e = sub i32 %ih, 1
  br label %ext_yl
ext_yl:
  %ey = phi i32 [ 0, %ext_init ], [ %eyn, %ext_ye ]
  %eyh = add i32 %ey, %hsh
  %eys = shl i32 %eyh, %ss_ver
  %sy_e = add i32 %by_px, %eys
  %sy_e6 = sext i32 %sy_e to i64
  %m3y_e0 = mul i64 %m3_6, %sy_e6
  %m3y_e  = add i64 %m3y_e0, %m0_6
  %m5y_e0 = mul i64 %m5_6, %sy_e6
  %m5y_e  = add i64 %m5y_e0, %m1_6
  br label %ext_xl
ext_xl:
  %ex = phi i32 [ 0, %ext_yl ], [ %exn, %ext_xe ]
  %exh = add i32 %ex, %hsw
  %exs = shl i32 %exh, %ss_hor
  %sx_e = add i32 %bx_px, %exs
  %sx_e6 = sext i32 %sx_e to i64
  %mvx_e0 = mul i64 %m2_6, %sx_e6
  %mvx_e1 = add i64 %mvx_e0, %m3y_e
  %mvx_e  = ashr i64 %mvx_e1, %ss_h64
  %mvy_e0 = mul i64 %m4_6, %sx_e6
  %mvy_e1 = add i64 %mvy_e0, %m5y_e
  %mvy_e  = ashr i64 %mvy_e1, %ss_v64
  %lw0 = ashr i64 %mvx_e, 16
  %lw1 = trunc i64 %lw0 to i32
  %lw2 = sub i32 %lw1, %hsw
  %lwin = sub i32 %lw2, 3
  %tw0 = ashr i64 %mvy_e, 16
  %tw1 = trunc i64 %tw0 to i32
  %tw2 = sub i32 %tw1, %hsh
  %twin = sub i32 %tw2, 3
  %left  = call i32 @clamp_i32(i32 %lwin, i32 0, i32 %iwm1_e)
  %rwin0 = add i32 %lwin, %sw
  %rwin  = add i32 %rwin0, 7
  %right = call i32 @clamp_i32(i32 %rwin, i32 1, i32 %iw)
  %top   = call i32 @clamp_i32(i32 %twin, i32 0, i32 %ihm1_e)
  %bwin0 = add i32 %twin, %sh
  %bwin  = add i32 %bwin0, 7
  %bot   = call i32 @clamp_i32(i32 %bwin, i32 1, i32 %ih)
  %win_w = sub i32 %right, %left
  %win_h = sub i32 %bot, %top
  %top64 = sext i32 %top to i64
  %lft64 = sext i32 %left to i64
  %wr_o0 = mul i64 %top64, %ref_st64
  %wr_o  = add i64 %wr_o0, %lft64
  %wref  = getelementptr inbounds i8, ptr %ref, i64 %wr_o
  %ey_end = add i32 %ey, %sh
  %ex_end = add i32 %ex, %sw
  br label %ext_yyl
ext_yyl:
  %yy = phi i32 [ %ey, %ext_xl ], [ %yyn, %ext_yye ]
  %yy2 = add i32 %yy, 2
  %yys = shl i32 %yy2, %ss_ver
  %sy_4 = add i32 %by_px, %yys
  %sy_46 = sext i32 %sy_4 to i64
  %m3y_40 = mul i64 %m3_6, %sy_46
  %m3y_4  = add i64 %m3y_40, %m0_6
  %m5y_40 = mul i64 %m5_6, %sy_46
  %m5y_4  = add i64 %m5y_40, %m1_6
  %yy64 = zext i32 %yy to i64
  %edo_y = mul i64 %yy64, %dst_st64
  br label %ext_xxl
ext_xxl:
  %xx = phi i32 [ %ex, %ext_yyl ], [ %xxn, %ext_xxn ]
  %xx2 = add i32 %xx, 2
  %xxs = shl i32 %xx2, %ss_hor
  %sx_4 = add i32 %bx_px, %xxs
  %sx_46 = sext i32 %sx_4 to i64
  %mvx_40 = mul i64 %m2_6, %sx_46
  %mvx_41 = add i64 %mvx_40, %m3y_4
  %mvx_42 = ashr i64 %mvx_41, %ss_h64
  %mvx_4  = add i64 %mvx_42, 512
  %mvy_40 = mul i64 %m4_6, %sx_46
  %mvy_41 = add i64 %mvy_40, %m5y_4
  %mvy_42 = ashr i64 %mvy_41, %ss_v64
  %mvy_4  = add i64 %mvy_42, 512
  %dx_40 = ashr i64 %mvx_4, 16
  %dx_41 = trunc i64 %dx_40 to i32
  %dx_4  = sub i32 %dx_41, 2
  %mx_40 = ashr i64 %mvx_4, 10
  %mx_41 = trunc i64 %mx_40 to i32
  %mx_4  = and i32 %mx_41, 63
  %dy_40 = ashr i64 %mvy_4, 16
  %dy_41 = trunc i64 %dy_40 to i32
  %dy_4  = sub i32 %dy_41, 2
  %my_40 = ashr i64 %mvy_4, 10
  %my_41 = trunc i64 %my_40 to i32
  %my_4  = and i32 %my_41, 63
  %d4_l  = sub i32 %dx_4, 3
  %d4_r  = add i32 %dx_4, 8
  %d4_t  = sub i32 %dy_4, 3
  %d4_b  = add i32 %dy_4, 8
  %eob0  = icmp slt i32 %d4_l, %left
  %eob1  = icmp sgt i32 %d4_r, %right
  %eob2  = icmp slt i32 %d4_t, %top
  %eob3  = icmp sgt i32 %d4_b, %bot
  %eoba  = or i1 %eob0, %eob1
  %eobb  = or i1 %eob2, %eob3
  %eob   = or i1 %eoba, %eobb
  br i1 %eob, label %ext_emu, label %ext_dir
ext_emu:
  %ex_4 = sub i32 %d4_l, %left
  %ey_4 = sub i32 %d4_t, %top
  call void @avm_v15_warp_emu_edge(i32 11, i32 11, i32 %win_w, i32 %win_h, i32 %ex_4, i32 %ey_4, ptr %emu, i32 32, ptr %wref, i32 %ref_st)
  %ep_4 = getelementptr inbounds [512 x i8], ptr %emu, i64 0, i64 99
  br label %ext_call
ext_dir:
  %dy_46 = sext i32 %dy_4 to i64
  %dx_46 = sext i32 %dx_4 to i64
  %ro_40 = mul i64 %dy_46, %ref_st64
  %ro_4  = add i64 %ro_40, %dx_46
  %rp_4  = getelementptr inbounds i8, ptr %ref, i64 %ro_4
  br label %ext_call
ext_call:
  %sr_4  = phi ptr [ %ep_4, %ext_emu ], [ %rp_4, %ext_dir ]
  %st_4  = phi i32 [ 32,    %ext_emu ], [ %ref_st, %ext_dir ]
  %xx64  = zext i32 %xx to i64
  %edo   = add i64 %edo_y, %xx64
  %ed8   = getelementptr inbounds i8,  ptr %dst8,  i64 %edo
  %ed16  = getelementptr inbounds i16, ptr %dst16, i64 %edo
  %ce8   = select i1 %is16, ptr null,  ptr %ed8
  %ce16  = select i1 %is16, ptr %ed16, ptr null
  call void @avm_v15_ext_warp4x4(ptr %ce8, ptr %ce16, i32 %dst_st, ptr %sr_4, i32 %st_4, i32 %mx_4, i32 %my_4)
  br label %ext_xxn
ext_xxn:
  %xxn = add nuw nsw i32 %xx, 4
  %xxc = icmp slt i32 %xxn, %ex_end
  br i1 %xxc, label %ext_xxl, label %ext_yye
ext_yye:
  %yyn = add nuw nsw i32 %yy, 4
  %yyc = icmp slt i32 %yyn, %ey_end
  br i1 %yyc, label %ext_yyl, label %ext_xe
ext_xe:
  %exn = add nuw nsw i32 %ex, %sw
  %exc = icmp slt i32 %exn, %w
  br i1 %exc, label %ext_xl, label %ext_ye
ext_ye:
  %eyn = add nuw nsw i32 %ey, %sh
  %eyc = icmp slt i32 %eyn, %h
  br i1 %eyc, label %ext_yl, label %done

done:
  ret void
}

; ============================================================================
; Normative AV2 COMP_INTER_WEDGE Mask & TMVP Generator (dav2d/src/wedge.c)
; Zero-libc, WASM-clean; exact 68-orientation 8x8..64x64 luma + 4:2:0 chroma + 8x8 TMVP
; ============================================================================
@avm_wedge_dir = private constant [68 x i8] [
  i8 0, i8 0, i8 0,
  i8 1, i8 1, i8 1, i8 1,
  i8 2, i8 2, i8 2, i8 2,
  i8 3, i8 3, i8 3, i8 3,
  i8 4, i8 4, i8 4, i8 4,
  i8 5, i8 5, i8 5,
  i8 6, i8 6, i8 6, i8 6,
  i8 7, i8 7, i8 7, i8 7,
  i8 8, i8 8, i8 8, i8 8,
  i8 9, i8 9, i8 9, i8 9,
  i8 10, i8 10, i8 10,
  i8 11, i8 11, i8 11,
  i8 12, i8 12, i8 12,
  i8 13, i8 13, i8 13,
  i8 14, i8 14, i8 14,
  i8 15, i8 15, i8 15,
  i8 16, i8 16, i8 16,
  i8 17, i8 17, i8 17,
  i8 18, i8 18, i8 18,
  i8 19, i8 19, i8 19
], align 1

@avm_wedge_xoff = private constant [68 x i8] [
  i8 5, i8 6, i8 7,
  i8 4, i8 5, i8 6, i8 7,
  i8 4, i8 5, i8 6, i8 7,
  i8 4, i8 5, i8 6, i8 7,
  i8 4, i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4, i8 4,
  i8 4, i8 3, i8 2, i8 1,
  i8 4, i8 3, i8 2, i8 1,
  i8 4, i8 3, i8 2, i8 1,
  i8 3, i8 2, i8 1,
  i8 3, i8 2, i8 1,
  i8 3, i8 2, i8 1,
  i8 3, i8 2, i8 1,
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4,
  i8 5, i8 6, i8 7,
  i8 5, i8 6, i8 7,
  i8 5, i8 6, i8 7
], align 1

@avm_wedge_yoff = private constant [68 x i8] [
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4, i8 4,
  i8 4, i8 3, i8 2, i8 1,
  i8 3, i8 2, i8 1,
  i8 4, i8 3, i8 2, i8 1,
  i8 4, i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4,
  i8 5, i8 6, i8 7,
  i8 5, i8 6, i8 7,
  i8 5, i8 6, i8 7,
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4,
  i8 4, i8 4, i8 4
], align 1

@avm_wedge_cos = private constant [20 x i8] [
  i8 4, i8 4, i8 4, i8 2, i8 2, i8 0, i8 -2, i8 -2, i8 -4, i8 -4,
  i8 -4, i8 -4, i8 -4, i8 -2, i8 -2, i8 0, i8 2, i8 2, i8 4, i8 4
], align 1

@avm_wedge_sin = private constant [20 x i8] [
  i8 0, i8 -1, i8 -2, i8 -2, i8 -4, i8 -4, i8 -4, i8 -2, i8 -2, i8 -1,
  i8 0, i8 1, i8 2, i8 2, i8 4, i8 4, i8 4, i8 2, i8 2, i8 1
], align 1

@avm_wedge_wt = private constant [29 x i8] [
  i8 8, i8 8, i8 7, i8 7, i8 6, i8 6, i8 5, i8 5, i8 4, i8 4, i8 4, i8 3, i8 3, i8 3, i8 2, i8 2,
  i8 2, i8 2, i8 2, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0
], align 1

@avm_wedge_ad2idx = constant [80 x i8] [
  i8 -1, i8 0, i8 1, i8 2,
  i8 3, i8 4, i8 5, i8 6,
  i8 7, i8 8, i8 9, i8 10,
  i8 11, i8 12, i8 13, i8 14,
  i8 15, i8 16, i8 17, i8 18,
  i8 -1, i8 19, i8 20, i8 21,
  i8 22, i8 23, i8 24, i8 25,
  i8 26, i8 27, i8 28, i8 29,
  i8 30, i8 31, i8 32, i8 33,
  i8 34, i8 35, i8 36, i8 37,
  i8 -1, i8 38, i8 39, i8 40,
  i8 -1, i8 41, i8 42, i8 43,
  i8 -1, i8 44, i8 45, i8 46,
  i8 -1, i8 47, i8 48, i8 49,
  i8 -1, i8 50, i8 51, i8 52,
  i8 -1, i8 53, i8 54, i8 55,
  i8 -1, i8 56, i8 57, i8 58,
  i8 -1, i8 59, i8 60, i8 61,
  i8 -1, i8 62, i8 63, i8 64,
  i8 -1, i8 65, i8 66, i8 67
], align 1

@avm_wedge_idx2ad = constant [68 x i8] [
  i8 1, i8 2, i8 3,
  i8 4, i8 5, i8 6, i8 7,
  i8 8, i8 9, i8 10, i8 11,
  i8 12, i8 13, i8 14, i8 15,
  i8 16, i8 17, i8 18, i8 19,
  i8 21, i8 22, i8 23,
  i8 24, i8 25, i8 26, i8 27,
  i8 28, i8 29, i8 30, i8 31,
  i8 32, i8 33, i8 34, i8 35,
  i8 36, i8 37, i8 38, i8 39,
  i8 41, i8 42, i8 43,
  i8 45, i8 46, i8 47,
  i8 49, i8 50, i8 51,
  i8 53, i8 54, i8 55,
  i8 57, i8 58, i8 59,
  i8 61, i8 62, i8 63,
  i8 65, i8 66, i8 67,
  i8 69, i8 70, i8 71,
  i8 73, i8 74, i8 75,
  i8 77, i8 78, i8 79
], align 1

; Generate exact AV2 COMP_INTER_WEDGE luma mask (bw x bh), optional 4:2:0 chroma mask (bw/2 x bh/2),
; and optional 8x8 TMVP dominance grid (w8 x h8: 0 if count(<4)>=60, 1 if count(>60)>=60, else 2).
define void @avm_v15_wedge_gen_masks(i32 %widx, i32 %bw, i32 %bh, ptr %mask_y, ptr %mask_uv, ptr %tmvp_out) {
entry:
  %wi64 = zext i32 %widx to i64
  %pd   = getelementptr inbounds [68 x i8], ptr @avm_wedge_dir,  i64 0, i64 %wi64
  %pxo  = getelementptr inbounds [68 x i8], ptr @avm_wedge_xoff, i64 0, i64 %wi64
  %pyo  = getelementptr inbounds [68 x i8], ptr @avm_wedge_yoff, i64 0, i64 %wi64
  %d8   = load i8, ptr %pd,  align 1
  %xo8  = load i8, ptr %pxo, align 1
  %yo8  = load i8, ptr %pyo, align 1
  %dir  = zext i8 %d8  to i32
  %xoff = zext i8 %xo8 to i32
  %yoff = zext i8 %yo8 to i32
  %d64  = zext i32 %dir to i64
  %pcos = getelementptr inbounds [20 x i8], ptr @avm_wedge_cos, i64 0, i64 %d64
  %psin = getelementptr inbounds [20 x i8], ptr @avm_wedge_sin, i64 0, i64 %d64
  %c8   = load i8, ptr %pcos, align 1
  %s8   = load i8, ptr %psin, align 1
  %c0   = sext i8 %c8 to i32
  %s0   = sext i8 %s8 to i32
  %le16w = icmp sle i32 %bw, 16
  %le16h = icmp sle i32 %bh, 16
  %sharp = and i1 %le16w, %le16h
  %mul   = select i1 %sharp, i32 2, i32 1
  %c     = mul i32 %c0, %mul
  %s     = mul i32 %s0, %mul
  %w8    = lshr i32 %bw, 3
  %h8    = lshr i32 %bh, 3
  %xw    = mul i32 %xoff, %w8
  %yh    = mul i32 %yoff, %h8
  %x0    = sub i32 64, %xw
  %y0    = sub i32 64, %yh
  br label %yl

yl:
  %y  = phi i32 [ 0, %entry ], [ %yn, %ye ]
  %my = add i32 %y0, %y
  %my2 = shl i32 %my, 1
  %my2m = sub i32 %my2, 127
  %dy = mul i32 %my2m, %s
  %yrow = mul i32 %y, %bw
  br label %xl

xl:
  %x   = phi i32 [ 0, %yl ], [ %xn, %xl ]
  %mx  = add i32 %x0, %x
  %mx2 = shl i32 %mx, 1
  %mx2m = sub i32 %mx2, 127
  %dx  = mul i32 %mx2m, %c
  %d0  = add i32 %dx, %dy
  %d1  = call i32 @llvm.smax.i32(i32 %d0, i32 -28)
  %d   = call i32 @llvm.smin.i32(i32 %d1, i32 28)
  %ge0 = icmp sge i32 %d, 0
  %nd  = sub i32 0, %d
  %ad  = select i1 %ge0, i32 %d, i32 %nd
  %ad64 = zext i32 %ad to i64
  %pw  = getelementptr inbounds [29 x i8], ptr @avm_wedge_wt, i64 0, i64 %ad64
  %w8v = load i8, ptr %pw, align 1
  %w32 = zext i8 %w8v to i32
  %w16 = sub i32 16, %w32
  %w_u = select i1 %ge0, i32 %w16, i32 %w32
  %w4  = shl i32 %w_u, 2
  %w4b = trunc i32 %w4 to i8
  %yo  = add i32 %yrow, %x
  %yo64 = zext i32 %yo to i64
  %pym = getelementptr inbounds i8, ptr %mask_y, i64 %yo64
  store i8 %w4b, ptr %pym, align 1
  %xn  = add nuw nsw i32 %x, 1
  %xc  = icmp slt i32 %xn, %bw
  br i1 %xc, label %xl, label %ye

ye:
  %yn = add nuw nsw i32 %y, 1
  %yc = icmp slt i32 %yn, %bh
  br i1 %yc, label %yl, label %chk_uv

chk_uv:
  %do_uv = icmp ne ptr %mask_uv, null
  br i1 %do_uv, label %uv_init, label %chk_tmvp

uv_init:
  %cbw = lshr i32 %bw, 1
  %cbh = lshr i32 %bh, 1
  br label %uv_y

uv_y:
  %cy = phi i32 [ 0, %uv_init ], [ %cyn, %uv_ye ]
  %sy0 = shl i32 %cy, 1
  %sy1 = or i32 %sy0, 1
  %sr0 = mul i32 %sy0, %bw
  %sr1 = mul i32 %sy1, %bw
  %cr  = mul i32 %cy, %cbw
  br label %uv_x

uv_x:
  %cx = phi i32 [ 0, %uv_y ], [ %cxn, %uv_x ]
  %sx0 = shl i32 %cx, 1
  %sx1 = or i32 %sx0, 1
  %i00 = add i32 %sr0, %sx0
  %i01 = add i32 %sr0, %sx1
  %i10 = add i32 %sr1, %sx0
  %i11 = add i32 %sr1, %sx1
  %i00_6 = zext i32 %i00 to i64
  %i01_6 = zext i32 %i01 to i64
  %i10_6 = zext i32 %i10 to i64
  %i11_6 = zext i32 %i11 to i64
  %p00 = getelementptr inbounds i8, ptr %mask_y, i64 %i00_6
  %p01 = getelementptr inbounds i8, ptr %mask_y, i64 %i01_6
  %p10 = getelementptr inbounds i8, ptr %mask_y, i64 %i10_6
  %p11 = getelementptr inbounds i8, ptr %mask_y, i64 %i11_6
  %v00 = load i8, ptr %p00, align 1
  %v01 = load i8, ptr %p01, align 1
  %v10 = load i8, ptr %p10, align 1
  %v11 = load i8, ptr %p11, align 1
  %z00 = zext i8 %v00 to i32
  %z01 = zext i8 %v01 to i32
  %z10 = zext i8 %v10 to i32
  %z11 = zext i8 %v11 to i32
  %sa  = add i32 %z00, %z01
  %sb  = add i32 %z10, %z11
  %ss  = add i32 %sa, %sb
  %ssr = add i32 %ss, 2
  %avg = lshr i32 %ssr, 2
  %avg8 = trunc i32 %avg to i8
  %co  = add i32 %cr, %cx
  %co6 = zext i32 %co to i64
  %pc  = getelementptr inbounds i8, ptr %mask_uv, i64 %co6
  store i8 %avg8, ptr %pc, align 1
  %cxn = add nuw nsw i32 %cx, 1
  %cxc = icmp slt i32 %cxn, %cbw
  br i1 %cxc, label %uv_x, label %uv_ye

uv_ye:
  %cyn = add nuw nsw i32 %cy, 1
  %cyc = icmp slt i32 %cyn, %cbh
  br i1 %cyc, label %uv_y, label %chk_tmvp

chk_tmvp:
  %do_tm = icmp ne ptr %tmvp_out, null
  br i1 %do_tm, label %tm_y, label %ret_now

tm_y:
  %ty = phi i32 [ 0, %chk_tmvp ], [ %tyn, %tm_ye ]
  %ty8 = shl i32 %ty, 3
  %tro = mul i32 %ty, %w8
  br label %tm_x

tm_x:
  %tx = phi i32 [ 0, %tm_y ], [ %txn, %tm_xe ]
  %tx8 = shl i32 %tx, 3
  br label %tm_yy

tm_yy:
  %yy = phi i32 [ 0, %tm_x ], [ %yyn, %tm_yye ]
  %s0y = phi i32 [ 0, %tm_x ], [ %s0x, %tm_yye ]
  %s1y = phi i32 [ 0, %tm_x ], [ %s1x, %tm_yye ]
  %ry  = add i32 %ty8, %yy
  %rro = mul i32 %ry, %bw
  br label %tm_xx

tm_xx:
  %xx  = phi i32 [ 0, %tm_yy ], [ %xxn, %tm_xx ]
  %s0c = phi i32 [ %s0y, %tm_yy ], [ %s0x, %tm_xx ]
  %s1c = phi i32 [ %s1y, %tm_yy ], [ %s1x, %tm_xx ]
  %rx  = add i32 %tx8, %xx
  %ro  = add i32 %rro, %rx
  %ro6 = zext i32 %ro to i64
  %pm  = getelementptr inbounds i8, ptr %mask_y, i64 %ro6
  %mv8 = load i8, ptr %pm, align 1
  %mv  = zext i8 %mv8 to i32
  %lt4 = icmp slt i32 %mv, 4
  %gt60 = icmp sgt i32 %mv, 60
  %a0  = zext i1 %lt4 to i32
  %a1  = zext i1 %gt60 to i32
  %s0x = add i32 %s0c, %a0
  %s1x = add i32 %s1c, %a1
  %xxn = add nuw nsw i32 %xx, 1
  %xxc = icmp slt i32 %xxn, 8
  br i1 %xxc, label %tm_xx, label %tm_yye

tm_yye:
  %yyn = add nuw nsw i32 %yy, 1
  %yyc = icmp slt i32 %yyn, 8
  br i1 %yyc, label %tm_yy, label %tm_xe

tm_xe:
  %dom0 = icmp sge i32 %s0x, 60
  %dom1 = icmp sge i32 %s1x, 60
  %tv1  = select i1 %dom1, i8 1, i8 2
  %tv   = select i1 %dom0, i8 0, i8 %tv1
  %to   = add i32 %tro, %tx
  %to6  = zext i32 %to to i64
  %pt   = getelementptr inbounds i8, ptr %tmvp_out, i64 %to6
  store i8 %tv, ptr %pt, align 1
  %txn  = add nuw nsw i32 %tx, 1
  %txc  = icmp slt i32 %txn, %w8
  br i1 %txc, label %tm_x, label %tm_ye

tm_ye:
  %tyn = add nuw nsw i32 %ty, 1
  %tyc = icmp slt i32 %tyn, %h8
  br i1 %tyc, label %tm_y, label %ret_now

ret_now:
  ret void
}
