; IronAV2 — Pure LLVM IR Performance Benchmark Suite
; Measures throughput (MPix/s, MSym/s, equivalent 1080p FPS, ns/op) of all
; MLIR compute kernels, LLVM IR entropy coder, and end-to-end AV2 pipeline.
; 100% pure LLVM 23 IR.

%Av2EcEnc = type { i64, i32, ptr, i64, i64, i32, i64, i32 }
%Av2EcDec = type { i32, i32, ptr, i64, i64 }

declare i64 @clock_gettime_nsec_np(i32) ; CLOCK_MONOTONIC = 6 on Darwin
declare i32 @printf(ptr, ...)

declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_idct4x4(ptr, ptr)
declare void @av2_fadst4x4(ptr, ptr)
declare void @av2_iadst4x4(ptr, ptr)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)
declare void @av2_intra_predict_4x4(i32, ptr, ptr, i32, ptr)
declare void @av2_inter_mc_8tap_4x4(ptr, i32, i32, ptr)
declare void @av2_deblock_4x4(ptr, i32, i32)
declare void @av2_cdef_filter_4x4(ptr, i32, i32, ptr)
declare void @av2_lr_wiener_4x4(ptr, ptr, ptr, ptr)
declare void @av2_cdf_init_uniform(ptr, i32)
declare void @av2_ec_enc_init(ptr, ptr, i64)
declare void @av2_ec_encode_symbol(ptr, i32, ptr, i32, i32)
declare i64 @av2_ec_enc_finish(ptr)
declare void @av2_ec_dec_init(ptr, ptr, i64)
declare i32 @av2_ec_decode_symbol(ptr, ptr, i32, i32)
declare i64 @av2_encode_frame_16x16(ptr, i32, ptr, i64)
declare i32 @av2_decode_frame_16x16(ptr, i64, ptr)

@.str.hdr  = private unnamed_addr constant [67 x i8] c"=== IronAV2 Native ARM64 Benchmarks (Pure LLVM IR + MLIR -O2) ===\0A\00"
@.str.row  = private unnamed_addr constant [60 x i8] c"  %-28s : %8.2f MPix/s  (%6.1f ns/blk)  [1080p: %6.1f fps]\0A\00"
@.str.sym  = private unnamed_addr constant [40 x i8] c"  %-28s : %8.2f MSym/s  (%6.1f ns/sym)\0A\00"
@.str.e2e  = private unnamed_addr constant [63 x i8] c"  %-28s : %8.2f MPix/s  [1080p equiv: %6.2f fps] (%lld bytes)\0A\00"

@.lbl.dct  = private unnamed_addr constant [21 x i8] c"MLIR 4x4 FDCT + IDCT\00"
@.lbl.adst = private unnamed_addr constant [23 x i8] c"MLIR 4x4 FADST + IADST\00"
@.lbl.qnt  = private unnamed_addr constant [25 x i8] c"MLIR 4x4 Quant + Dequant\00"
@.lbl.intr = private unnamed_addr constant [24 x i8] c"MLIR 4x4 Intra (Smooth)\00"
@.lbl.mc   = private unnamed_addr constant [24 x i8] c"MLIR 4x4 Inter 8-tap MC\00"
@.lbl.dbf  = private unnamed_addr constant [21 x i8] c"MLIR 4x4 Deblock DBF\00"
@.lbl.cdef = private unnamed_addr constant [19 x i8] c"MLIR 4x4 CDEF Filt\00"
@.lbl.lr   = private unnamed_addr constant [24 x i8] c"MLIR 4x4 Wiener 7-tapLR\00"
@.lbl.ec_e = private unnamed_addr constant [26 x i8] c"LLVM IR EcEnc (8-ary CDF)\00"
@.lbl.ec_d = private unnamed_addr constant [26 x i8] c"LLVM IR EcDec (8-ary CDF)\00"
@.lbl.e2ee = private unnamed_addr constant [27 x i8] c"E2E AV2 Encode (16x16 q64)\00"
@.lbl.e2ed = private unnamed_addr constant [27 x i8] c"E2E AV2 Decode (16x16 q64)\00"

; Helper: report block kernel benchmark (N blocks of 16 pixels)
define internal void @report_blk(ptr %label, i64 %iters, i64 %dt_ns) {
entry:
  %iters_d = sitofp i64 %iters to double
  %dt_d = sitofp i64 %dt_ns to double
  %ns_per_blk = fdiv double %dt_d, %iters_d
  %pix = fmul double %iters_d, 1.600000e+01
  %sec = fdiv double %dt_d, 1.000000e+09
  %mpix_s = fdiv double %pix, %sec
  %mpix_s2 = fdiv double %mpix_s, 1.000000e+06
  ; 1080p = 1920*1080 = 2.0736 MPix
  %fps1080 = fdiv double %mpix_s2, 2.073600e+00
  %_p = call i32 (ptr, ...) @printf(ptr @.str.row, ptr %label, double %mpix_s2, double %ns_per_blk, double %fps1080)
  ret void
}

define i32 @main() {
entry:
  %_h = call i32 (ptr, ...) @printf(ptr @.str.hdr)

  %blk_a = alloca [16 x i32], align 16
  %blk_b = alloca [16 x i32], align 16
  %blk_c = alloca [16 x i32], align 16
  %top = alloca [4 x i32], align 16
  %left = alloca [4 x i32], align 16
  %ref144 = alloca [144 x i32], align 16
  %cdef64 = alloca [64 x i32], align 16
  %lr100 = alloca [100 x i32], align 16
  %taps7 = alloca [7 x i32], align 16
  %frame_src = alloca [256 x i32], align 16
  %frame_rec = alloca [256 x i32], align 16
  %obu_buf = alloca [4096 x i8], align 16
  %ec_buf = alloca [65536 x i8], align 16
  %enc = alloca %Av2EcEnc, align 8
  %dec = alloca %Av2EcDec, align 8
  %cdf = alloca [9 x i16], align 2

  store [4 x i32] [i32 100, i32 110, i32 120, i32 130], ptr %top, align 16
  store [4 x i32] [i32 100, i32 120, i32 140, i32 160], ptr %left, align 16
  store [7 x i32] [i32 0, i32 4, i32 24, i32 72, i32 24, i32 4, i32 0], ptr %taps7, align 16

  ; Initialize buffers
  br label %init_f

init_f:
  %fi = phi i32 [ 0, %entry ], [ %fi_next, %init_f ]
  %fy = lshr i32 %fi, 4
  %fx = and i32 %fi, 15
  %fx4 = mul i32 %fx, 4
  %fy6 = mul i32 %fy, 6
  %fxy = add i32 %fx4, %fy6
  %fpx = add i32 %fxy, 64
  %pf = getelementptr inbounds [256 x i32], ptr %frame_src, i32 0, i32 %fi
  store i32 %fpx, ptr %pf, align 4
  %fi_next = add i32 %fi, 1
  %fc = icmp slt i32 %fi_next, 256
  br i1 %fc, label %init_f, label %init_b

init_b:
  %bi = phi i32 [ 0, %init_f ], [ %bi_next, %init_b ]
  %bv = mul i32 %bi, 7
  %pb = getelementptr inbounds [16 x i32], ptr %blk_a, i32 0, i32 %bi
  store i32 %bv, ptr %pb, align 4
  %bi_next = add i32 %bi, 1
  %bc = icmp slt i32 %bi_next, 16
  br i1 %bc, label %init_b, label %b_dct

; 1. MLIR 4x4 FDCT + IDCT (500,000 iters)
b_dct:
  %t0 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %dct_l
dct_l:
  %i1 = phi i64 [ 0, %b_dct ], [ %i1n, %dct_l ]
  call void @av2_fdct4x4(ptr %blk_a, ptr %blk_b)
  call void @av2_idct4x4(ptr %blk_b, ptr %blk_c)
  %i1n = add i64 %i1, 1
  %c1 = icmp slt i64 %i1n, 500000
  br i1 %c1, label %dct_l, label %dct_d
dct_d:
  %t1 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt1 = sub i64 %t1, %t0
  call void @report_blk(ptr @.lbl.dct, i64 500000, i64 %dt1)

; 2. MLIR 4x4 FADST + IADST (500,000 iters)
  %t2 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %adst_l
adst_l:
  %i2 = phi i64 [ 0, %dct_d ], [ %i2n, %adst_l ]
  call void @av2_fadst4x4(ptr %blk_a, ptr %blk_b)
  call void @av2_iadst4x4(ptr %blk_b, ptr %blk_c)
  %i2n = add i64 %i2, 1
  %c2 = icmp slt i64 %i2n, 500000
  br i1 %c2, label %adst_l, label %adst_d
adst_d:
  %t3 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt2 = sub i64 %t3, %t2
  call void @report_blk(ptr @.lbl.adst, i64 500000, i64 %dt2)

; 3. MLIR 4x4 Quant + Dequant (500,000 iters)
  %t4 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %q_l
q_l:
  %i3 = phi i64 [ 0, %adst_d ], [ %i3n, %q_l ]
  call void @av2_quantize4x4(ptr %blk_b, ptr %blk_c, i32 33, i32 33)
  call void @av2_dequantize4x4(ptr %blk_c, ptr %blk_b, i32 33, i32 33)
  %i3n = add i64 %i3, 1
  %c3 = icmp slt i64 %i3n, 500000
  br i1 %c3, label %q_l, label %q_d
q_d:
  %t5 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt3 = sub i64 %t5, %t4
  call void @report_blk(ptr @.lbl.qnt, i64 500000, i64 %dt3)

; 4. MLIR 4x4 Intra Smooth (500,000 iters)
  %t6 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %intr_l
intr_l:
  %i4 = phi i64 [ 0, %q_d ], [ %i4n, %intr_l ]
  call void @av2_intra_predict_4x4(i32 3, ptr %top, ptr %left, i32 90, ptr %blk_c)
  %i4n = add i64 %i4, 1
  %c4 = icmp slt i64 %i4n, 500000
  br i1 %c4, label %intr_l, label %intr_d
intr_d:
  %t7 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt4 = sub i64 %t7, %t6
  call void @report_blk(ptr @.lbl.intr, i64 500000, i64 %dt4)

; 5. MLIR 4x4 Inter 8-tap Sub-pel MC (200,000 iters)
  %t8 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %mc_l
mc_l:
  %i5 = phi i64 [ 0, %intr_d ], [ %i5n, %mc_l ]
  call void @av2_inter_mc_8tap_4x4(ptr %ref144, i32 8, i32 8, ptr %blk_c)
  %i5n = add i64 %i5, 1
  %c5 = icmp slt i64 %i5n, 200000
  br i1 %c5, label %mc_l, label %mc_d
mc_d:
  %t9 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt5 = sub i64 %t9, %t8
  call void @report_blk(ptr @.lbl.mc, i64 200000, i64 %dt5)

; 6. MLIR 4x4 Deblock DBF (500,000 iters)
  %t10 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %dbf_l
dbf_l:
  %i6 = phi i64 [ 0, %mc_d ], [ %i6n, %dbf_l ]
  call void @av2_deblock_4x4(ptr %blk_a, i32 20, i32 40)
  %i6n = add i64 %i6, 1
  %c6 = icmp slt i64 %i6n, 500000
  br i1 %c6, label %dbf_l, label %dbf_d
dbf_d:
  %t11 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt6 = sub i64 %t11, %t10
  call void @report_blk(ptr @.lbl.dbf, i64 500000, i64 %dt6)

; 7. MLIR 4x4 CDEF (200,000 iters)
  %t12 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %cdef_l
cdef_l:
  %i7 = phi i64 [ 0, %dbf_d ], [ %i7n, %cdef_l ]
  call void @av2_cdef_filter_4x4(ptr %cdef64, i32 16, i32 1, ptr %blk_c)
  %i7n = add i64 %i7, 1
  %c7 = icmp slt i64 %i7n, 200000
  br i1 %c7, label %cdef_l, label %cdef_d
cdef_d:
  %t13 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt7 = sub i64 %t13, %t12
  call void @report_blk(ptr @.lbl.cdef, i64 200000, i64 %dt7)

; 8. MLIR 4x4 Wiener 7-tap LR (200,000 iters)
  %t14 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %lr_l
lr_l:
  %i8 = phi i64 [ 0, %cdef_d ], [ %i8n, %lr_l ]
  call void @av2_lr_wiener_4x4(ptr %lr100, ptr %taps7, ptr %taps7, ptr %blk_c)
  %i8n = add i64 %i8, 1
  %c8 = icmp slt i64 %i8n, 200000
  br i1 %c8, label %lr_l, label %lr_d
lr_d:
  %t15 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt8 = sub i64 %t15, %t14
  call void @report_blk(ptr @.lbl.lr, i64 200000, i64 %dt8)

; 9. LLVM IR Multi-Symbol Entropy Encode & Decode (100,000 symbols)
  call void @av2_cdf_init_uniform(ptr %cdf, i32 8)
  call void @av2_ec_enc_init(ptr %enc, ptr %ec_buf, i64 65536)
  %t16 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %ece_l
ece_l:
  %i9 = phi i32 [ 0, %lr_d ], [ %i9n, %ece_l ]
  %s9 = and i32 %i9, 3
  call void @av2_ec_encode_symbol(ptr %enc, i32 %s9, ptr %cdf, i32 8, i32 1)
  %i9n = add i32 %i9, 1
  %c9 = icmp slt i32 %i9n, 100000
  br i1 %c9, label %ece_l, label %ece_d
ece_d:
  %ec_len = call i64 @av2_ec_enc_finish(ptr %enc)
  %t17 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt9 = sub i64 %t17, %t16
  %dt9d = sitofp i64 %dt9 to double
  %ns9 = fdiv double %dt9d, 1.000000e+05
  %msym9 = fdiv double 1.000000e+05, %dt9d
  %msym9s = fmul double %msym9, 1.000000e+03
  %_pe9 = call i32 (ptr, ...) @printf(ptr @.str.sym, ptr @.lbl.ec_e, double %msym9s, double %ns9)

  call void @av2_cdf_init_uniform(ptr %cdf, i32 8)
  call void @av2_ec_dec_init(ptr %dec, ptr %ec_buf, i64 %ec_len)
  %t18 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %ecd_l
ecd_l:
  %i10 = phi i32 [ 0, %ece_d ], [ %i10n, %ecd_l ]
  %_sym = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %cdf, i32 8, i32 1)
  %i10n = add i32 %i10, 1
  %c10 = icmp slt i32 %i10n, 100000
  br i1 %c10, label %ecd_l, label %ecd_d
ecd_d:
  %t19 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt10 = sub i64 %t19, %t18
  %dt10d = sitofp i64 %dt10 to double
  %ns10 = fdiv double %dt10d, 1.000000e+05
  %msym10 = fdiv double 1.000000e+05, %dt10d
  %msym10s = fmul double %msym10, 1.000000e+03
  %_pd10 = call i32 (ptr, ...) @printf(ptr @.str.sym, ptr @.lbl.ec_d, double %msym10s, double %ns10)

; 10. End-to-End AV2 16x16 Frame Encode & Decode (20,000 frames = 5.12 MPix)
  %t20 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %e2ee_l
e2ee_l:
  %i11 = phi i64 [ 0, %ecd_d ], [ %i11n, %e2ee_l ]
  %ebytes = call i64 @av2_encode_frame_16x16(ptr %frame_src, i32 64, ptr %obu_buf, i64 4096)
  %i11n = add i64 %i11, 1
  %c11 = icmp slt i64 %i11n, 20000
  br i1 %c11, label %e2ee_l, label %e2ee_d
e2ee_d:
  %t21 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt11 = sub i64 %t21, %t20
  %dt11s = sitofp i64 %dt11 to double
  %sec11 = fdiv double %dt11s, 1.000000e+09
  %mpix11 = fdiv double 5.120000e+00, %sec11
  %fps11 = fdiv double %mpix11, 2.073600e+00
  %_p11 = call i32 (ptr, ...) @printf(ptr @.str.e2e, ptr @.lbl.e2ee, double %mpix11, double %fps11, i64 %ebytes)

  %t22 = call i64 @clock_gettime_nsec_np(i32 6)
  br label %e2ed_l
e2ed_l:
  %i12 = phi i64 [ 0, %e2ee_d ], [ %i12n, %e2ed_l ]
  %_rc = call i32 @av2_decode_frame_16x16(ptr %obu_buf, i64 %ebytes, ptr %frame_rec)
  %i12n = add i64 %i12, 1
  %c12 = icmp slt i64 %i12n, 20000
  br i1 %c12, label %e2ed_l, label %e2ed_d
e2ed_d:
  %t23 = call i64 @clock_gettime_nsec_np(i32 6)
  %dt12 = sub i64 %t23, %t22
  %dt12s = sitofp i64 %dt12 to double
  %sec12 = fdiv double %dt12s, 1.000000e+09
  %mpix12 = fdiv double 5.120000e+00, %sec12
  %fps12 = fdiv double %mpix12, 2.073600e+00
  %_p12 = call i32 (ptr, ...) @printf(ptr @.str.e2e, ptr @.lbl.e2ed, double %mpix12, double %fps12, i64 %ebytes)

  ret i32 0
}
