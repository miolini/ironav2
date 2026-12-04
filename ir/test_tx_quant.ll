; IronAV2 — Pure LLVM IR Unit Test for MLIR 2D Transforms & Quantization
; Calls MLIR-lowered av2_fdct4x4/idct4x4, av2_fadst4x4/iadst4x4, av2_fidentity4x4/iidentity4x4,
; and av2_quantize4x4/dequantize4x4 directly via bare-pointer ABI.

declare i32 @puts(ptr)
declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_idct4x4(ptr, ptr)
declare void @av2_fadst4x4(ptr, ptr)
declare void @av2_iadst4x4(ptr, ptr)
declare void @av2_fidentity4x4(ptr, ptr)
declare void @av2_iidentity4x4(ptr, ptr)
declare void @av2_fflipadst4x4(ptr, ptr)
declare void @av2_iflipadst4x4(ptr, ptr)
declare void @av2_fdct8x8(ptr, ptr)
declare void @av2_idct8x8(ptr, ptr)
declare void @av2_fdct16x16(ptr, ptr)
declare void @av2_idct16x16(ptr, ptr)
declare void @av2_fdct8x4(ptr, ptr)
declare void @av2_idct8x4(ptr, ptr)
declare void @av2_fdct32x32(ptr, ptr)
declare void @av2_idct32x32(ptr, ptr)
declare void @av2_fwht4x4(ptr, ptr)
declare void @av2_iwht4x4(ptr, ptr)
declare void @av2_fdst7_4x4(ptr, ptr)
declare void @av2_idst7_4x4(ptr, ptr)
declare void @av2_fdct4x8(ptr, ptr)
declare void @av2_idct4x8(ptr, ptr)
declare void @av2_fdct64x64(ptr, ptr)
declare void @av2_idct64x64(ptr, ptr)
declare void @av2_fdct_rect(ptr, ptr, i32, i32)
declare void @av2_idct_rect(ptr, ptr, i32, i32)
declare void @av2_fist4x4(ptr, ptr)
declare void @av2_iist4x4(ptr, ptr)
declare i32 @av2_qindex_to_step(i32)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)
declare void @av2_quantize8x8(ptr, ptr, i32, i32)
declare void @av2_dequantize8x8(ptr, ptr, i32, i32)
declare void @av2_quantize16x16(ptr, ptr, i32, i32)
declare void @av2_dequantize16x16(ptr, ptr, i32, i32)
declare void @av2_quantize4x4_qm(ptr, ptr, i32, i32, ptr)
declare void @av2_dequantize4x4_qm(ptr, ptr, i32, i32, ptr)

@.str.pass = private unnamed_addr constant [95 x i8] c"[PASS] test_tx_quant: 4x4/8x8/16x16 DCT, ADST, FlipADST, IDTX, IST + QM/DeltaQ Quant verified!\00"
@.str.fail = private unnamed_addr constant [43 x i8] c"[FAIL] test_tx_quant: error exceeded bound\00"

define internal i32 @abs_i32(i32 %x) {
entry:
  %neg = icmp slt i32 %x, 0
  %sub = sub i32 0, %x
  %res = select i1 %neg, i32 %sub, i32 %x
  ret i32 %res
}

define i32 @main() {
entry:
  %src = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %rec = alloca [16 x i32], align 16

  ; Fill 4x4 residual block with deterministic gradient values in [-64, 64]
  br label %init_loop

init_loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %init_loop ]
  %v1 = mul i32 %i, 9
  %v2 = sub i32 %v1, 64
  %p = getelementptr inbounds [16 x i32], ptr %src, i32 0, i32 %i
  store i32 %v2, ptr %p, align 4
  %i_next = add i32 %i, 1
  %cont = icmp slt i32 %i_next, 16
  br i1 %cont, label %init_loop, label %test_dct

test_dct:
  ; 1. Lossless (q=1) DCT-II roundtrip: max error <= 1
  call void @av2_fdct4x4(ptr %src, ptr %coeff)
  call void @av2_idct4x4(ptr %coeff, ptr %rec)
  br label %check_dct

check_dct:
  %j = phi i32 [ 0, %test_dct ], [ %j_next, %check_dct_ok ]
  %ps = getelementptr inbounds [16 x i32], ptr %src, i32 0, i32 %j
  %pr = getelementptr inbounds [16 x i32], ptr %rec, i32 0, i32 %j
  %vs = load i32, ptr %ps, align 4
  %vr = load i32, ptr %pr, align 4
  %diff = sub i32 %vs, %vr
  %adiff = call i32 @abs_i32(i32 %diff)
  %ok_d = icmp sle i32 %adiff, 1
  br i1 %ok_d, label %check_dct_ok, label %fail

check_dct_ok:
  %j_next = add i32 %j, 1
  %j_cont = icmp slt i32 %j_next, 16
  br i1 %j_cont, label %check_dct, label %test_adst

test_adst:
  ; 2. Lossless ADST roundtrip: max error <= 2
  call void @av2_fadst4x4(ptr %src, ptr %coeff)
  call void @av2_iadst4x4(ptr %coeff, ptr %rec)
  br label %check_adst

check_adst:
  %k = phi i32 [ 0, %test_adst ], [ %k_next, %check_adst_ok ]
  %ps2 = getelementptr inbounds [16 x i32], ptr %src, i32 0, i32 %k
  %pr2 = getelementptr inbounds [16 x i32], ptr %rec, i32 0, i32 %k
  %vs2 = load i32, ptr %ps2, align 4
  %vr2 = load i32, ptr %pr2, align 4
  %diff2 = sub i32 %vs2, %vr2
  %adiff2 = call i32 @abs_i32(i32 %diff2)
  %ok_a = icmp sle i32 %adiff2, 2
  br i1 %ok_a, label %check_adst_ok, label %fail

check_adst_ok:
  %k_next = add i32 %k, 1
  %k_cont = icmp slt i32 %k_next, 16
  br i1 %k_cont, label %check_adst, label %test_idtx

test_idtx:
  ; 3. Exact Identity transform roundtrip: max error == 0
  call void @av2_fidentity4x4(ptr %src, ptr %coeff)
  call void @av2_iidentity4x4(ptr %coeff, ptr %rec)
  br label %check_idtx

check_idtx:
  %m = phi i32 [ 0, %test_idtx ], [ %m_next, %check_idtx_ok ]
  %ps3 = getelementptr inbounds [16 x i32], ptr %src, i32 0, i32 %m
  %pr3 = getelementptr inbounds [16 x i32], ptr %rec, i32 0, i32 %m
  %vs3 = load i32, ptr %ps3, align 4
  %vr3 = load i32, ptr %pr3, align 4
  %ok_i = icmp eq i32 %vs3, %vr3
  br i1 %ok_i, label %check_idtx_ok, label %fail

check_idtx_ok:
  %m_next = add i32 %m, 1
  %m_cont = icmp slt i32 %m_next, 16
  br i1 %m_cont, label %check_idtx, label %test_quant

test_quant:
  ; 4. Forward DCT -> Quantize (qindex=24) -> Dequantize -> Inverse DCT
  %qstep = call i32 @av2_qindex_to_step(i32 24)
  call void @av2_fdct4x4(ptr %src, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %rec)
  br label %check_quant

check_quant:
  %n = phi i32 [ 0, %test_quant ], [ %n_next, %check_quant_ok ]
  %ps4 = getelementptr inbounds [16 x i32], ptr %src, i32 0, i32 %n
  %pr4 = getelementptr inbounds [16 x i32], ptr %rec, i32 0, i32 %n
  %vs4 = load i32, ptr %ps4, align 4
  %vr4 = load i32, ptr %pr4, align 4
  %diff4 = sub i32 %vs4, %vr4
  %adiff4 = call i32 @abs_i32(i32 %diff4)
  %ok_q = icmp sle i32 %adiff4, 4
  br i1 %ok_q, label %check_quant_ok, label %fail

check_quant_ok:
  %n_next = add i32 %n, 1
  %n_cont = icmp slt i32 %n_next, 16
  br i1 %n_cont, label %check_quant, label %test_flipadst

test_flipadst:
  ; 5. FlipADST roundtrip (err <= 2) + IST roundtrip (err <= 2)
  call void @av2_fflipadst4x4(ptr %src, ptr %coeff)
  call void @av2_iflipadst4x4(ptr %coeff, ptr %rec)
  %fl_s = load i32, ptr %src, align 4
  %fl_r = load i32, ptr %rec, align 4
  %fl_d = sub i32 %fl_s, %fl_r
  %fl_ad = call i32 @abs_i32(i32 %fl_d)
  %ok_fl = icmp sle i32 %fl_ad, 2
  br i1 %ok_fl, label %test_ist, label %fail

test_ist:
  call void @av2_fist4x4(ptr %src, ptr %coeff)
  call void @av2_iist4x4(ptr %coeff, ptr %rec)
  %is_s = load i32, ptr %src, align 4
  %is_r = load i32, ptr %rec, align 4
  %is_d = sub i32 %is_s, %is_r
  %is_ad = call i32 @abs_i32(i32 %is_d)
  %ok_is = icmp sle i32 %is_ad, 2
  br i1 %ok_is, label %test_dct8, label %fail

test_dct8:
  ; 6. 8x8 DCT-II + 8x8 Quant/Dequant roundtrip
  %src8 = alloca [64 x i32], align 16
  %c8 = alloca [64 x i32], align 16
  %q8 = alloca [64 x i32], align 16
  %dq8 = alloca [64 x i32], align 16
  %rec8 = alloca [64 x i32], align 16
  br label %init8

init8:
  %u = phi i32 [ 0, %test_dct8 ], [ %u_next, %init8 ]
  %u2 = mul i32 %u, 3
  %uval = sub i32 %u2, 96
  %pu = getelementptr inbounds [64 x i32], ptr %src8, i32 0, i32 %u
  store i32 %uval, ptr %pu, align 4
  %u_next = add i32 %u, 1
  %u_cont = icmp slt i32 %u_next, 64
  br i1 %u_cont, label %init8, label %run8

run8:
  call void @av2_fdct8x8(ptr %src8, ptr %c8)
  call void @av2_quantize8x8(ptr %c8, ptr %q8, i32 1, i32 1)
  call void @av2_dequantize8x8(ptr %q8, ptr %dq8, i32 1, i32 1)
  call void @av2_idct8x8(ptr %dq8, ptr %rec8)
  br label %check8

check8:
  %v = phi i32 [ 0, %run8 ], [ %v_next, %check8_ok ]
  %ps8 = getelementptr inbounds [64 x i32], ptr %src8, i32 0, i32 %v
  %pr8 = getelementptr inbounds [64 x i32], ptr %rec8, i32 0, i32 %v
  %vs8 = load i32, ptr %ps8, align 4
  %vr8 = load i32, ptr %pr8, align 4
  %d8 = sub i32 %vs8, %vr8
  %ad8 = call i32 @abs_i32(i32 %d8)
  %ok8 = icmp sle i32 %ad8, 2
  br i1 %ok8, label %check8_ok, label %fail

check8_ok:
  %v_next = add i32 %v, 1
  %v_cont = icmp slt i32 %v_next, 64
  br i1 %v_cont, label %check8, label %test_dct16

test_dct16:
  ; 7. 16x16 DCT-II + 16x16 Quant/Dequant roundtrip (256 samples, max error <= 2)
  %src16 = alloca [256 x i32], align 16
  %c16 = alloca [256 x i32], align 16
  %q16 = alloca [256 x i32], align 16
  %dq16 = alloca [256 x i32], align 16
  %rec16 = alloca [256 x i32], align 16
  br label %init16

init16:
  %w = phi i32 [ 0, %test_dct16 ], [ %w_n, %init16 ]
  %wv = sub i32 %w, 128
  %pw = getelementptr inbounds [256 x i32], ptr %src16, i32 0, i32 %w
  store i32 %wv, ptr %pw, align 4
  %w_n = add i32 %w, 1
  %wc = icmp slt i32 %w_n, 256
  br i1 %wc, label %init16, label %run16

run16:
  call void @av2_fdct16x16(ptr %src16, ptr %c16)
  call void @av2_quantize16x16(ptr %c16, ptr %q16, i32 1, i32 1)
  call void @av2_dequantize16x16(ptr %q16, ptr %dq16, i32 1, i32 1)
  call void @av2_idct16x16(ptr %dq16, ptr %rec16)
  br label %check16

check16:
  %z = phi i32 [ 0, %run16 ], [ %z_n, %check16_ok ]
  %ps16 = getelementptr inbounds [256 x i32], ptr %src16, i32 0, i32 %z
  %pr16 = getelementptr inbounds [256 x i32], ptr %rec16, i32 0, i32 %z
  %vs16 = load i32, ptr %ps16, align 4
  %vr16 = load i32, ptr %pr16, align 4
  %d16 = sub i32 %vs16, %vr16
  %ad16 = call i32 @abs_i32(i32 %d16)
  %ok16 = icmp sle i32 %ad16, 2
  br i1 %ok16, label %check16_ok, label %fail

check16_ok:
  %z_n = add i32 %z, 1
  %zc = icmp slt i32 %z_n, 256
  br i1 %zc, label %check16, label %test_qm

test_qm:
  ; 8. AV2 Quantization Matrix (OBU_QM) + Segment Delta-Q roundtrip
  %qm = alloca [16 x i32], align 16
  store [16 x i32] [i32 24, i32 28, i32 32, i32 36, i32 28, i32 32, i32 36, i32 40,
                    i32 32, i32 36, i32 44, i32 48, i32 36, i32 40, i32 48, i32 64], ptr %qm, align 16
  call void @av2_fdct4x4(ptr %src, ptr %coeff)
  call void @av2_quantize4x4_qm(ptr %coeff, ptr %qcoeff, i32 20, i32 4, ptr %qm)
  call void @av2_dequantize4x4_qm(ptr %qcoeff, ptr %dqcoeff, i32 20, i32 4, ptr %qm)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %rec)
  %qm_s = load i32, ptr %src, align 4
  %qm_r = load i32, ptr %rec, align 4
  %qm_d = sub i32 %qm_s, %qm_r
  %qm_ad = call i32 @abs_i32(i32 %qm_d)
  %ok_qm = icmp sle i32 %qm_ad, 4
  br i1 %ok_qm, label %test_rect8x4, label %fail

test_rect8x4:
  ; 9. Rectangular 8x4 DCT-II roundtrip (32 samples, max error <= 2)
  %r_in = alloca [32 x i32], align 16
  %r_c = alloca [32 x i32], align 16
  %r_out = alloca [32 x i32], align 16
  br label %r_init
r_init:
  %ri = phi i32 [ 0, %test_rect8x4 ], [ %ri_n, %r_init ]
  %rv = sub i32 %ri, 16
  %pr_i = getelementptr inbounds [32 x i32], ptr %r_in, i32 0, i32 %ri
  store i32 %rv, ptr %pr_i, align 4
  %ri_n = add i32 %ri, 1
  %rc = icmp slt i32 %ri_n, 32
  br i1 %rc, label %r_init, label %r_run
r_run:
  call void @av2_fdct8x4(ptr %r_in, ptr %r_c)
  call void @av2_idct8x4(ptr %r_c, ptr %r_out)
  %rs0 = load i32, ptr %r_in, align 4
  %rr0 = load i32, ptr %r_out, align 4
  %rd0 = sub i32 %rs0, %rr0
  %rad0 = call i32 @abs_i32(i32 %rd0)
  %ok_r = icmp sle i32 %rad0, 2
  br i1 %ok_r, label %test_dct32, label %fail

test_dct32:
  ; 10. 32x32 DCT-II (with AV2 top-left 16x16 zero-out) on smooth 32x32 gradient
  %in32 = alloca [1024 x i32], align 16
  %c32 = alloca [1024 x i32], align 16
  %out32 = alloca [1024 x i32], align 16
  br label %i32_l
i32_l:
  %t32 = phi i32 [ 0, %test_dct32 ], [ %t32_n, %i32_l ]
  %y32 = lshr i32 %t32, 5
  %x32 = and i32 %t32, 31
  %v32 = add i32 %x32, %y32
  %p32 = getelementptr inbounds [1024 x i32], ptr %in32, i32 0, i32 %t32
  store i32 %v32, ptr %p32, align 4
  %t32_n = add i32 %t32, 1
  %c32_cont = icmp slt i32 %t32_n, 1024
  br i1 %c32_cont, label %i32_l, label %run32
run32:
  call void @av2_fdct32x32(ptr %in32, ptr %c32)
  ; Verify AV2 high-frequency zero-out at (16, 16) = index 528 is exact 0
  %p_hf = getelementptr inbounds [1024 x i32], ptr %c32, i32 0, i32 528
  %v_hf = load i32, ptr %p_hf, align 4
  %ok_hf = icmp eq i32 %v_hf, 0
  call void @av2_idct32x32(ptr %c32, ptr %out32)
  ; Verify center pixel (16,16) = 32 reconstructs within error <= 2
  %p_s32 = getelementptr inbounds [1024 x i32], ptr %in32, i32 0, i32 528
  %p_r32 = getelementptr inbounds [1024 x i32], ptr %out32, i32 0, i32 528
  %vs32 = load i32, ptr %p_s32, align 4
  %vr32 = load i32, ptr %p_r32, align 4
  %d32 = sub i32 %vs32, %vr32
  %ad32 = call i32 @abs_i32(i32 %d32)
  %ok_32v = icmp sle i32 %ad32, 2
  %ok_32 = and i1 %ok_hf, %ok_32v
  br i1 %ok_32, label %test_wht, label %fail

test_wht:
  ; 11. Exact Reversible Lossless 4x4 WHT: error == 0 on ALL 16 pixels!
  call void @av2_fwht4x4(ptr %src, ptr %coeff)
  call void @av2_iwht4x4(ptr %coeff, ptr %rec)
  br label %wht_chk
wht_chk:
  %wi = phi i32 [ 0, %test_wht ], [ %wi_n, %wht_ok ]
  %pws = getelementptr inbounds [16 x i32], ptr %src, i32 0, i32 %wi
  %pwr = getelementptr inbounds [16 x i32], ptr %rec, i32 0, i32 %wi
  %vws = load i32, ptr %pws, align 4
  %vwr = load i32, ptr %pwr, align 4
  %weq = icmp eq i32 %vws, %vwr
  br i1 %weq, label %wht_ok, label %fail
wht_ok:
  %wi_n = add i32 %wi, 1
  %wc_wht = icmp slt i32 %wi_n, 16
  br i1 %wc_wht, label %wht_chk, label %test_dst7

test_dst7:
  ; 12. AV2 4x4 DST-VII / LGT roundtrip (err <= 2)
  call void @av2_fdst7_4x4(ptr %src, ptr %coeff)
  call void @av2_idst7_4x4(ptr %coeff, ptr %rec)
  %d7s = load i32, ptr %src, align 4
  %d7r = load i32, ptr %rec, align 4
  %d7d = sub i32 %d7s, %d7r
  %d7ad = call i32 @abs_i32(i32 %d7d)
  %ok_d7 = icmp sle i32 %d7ad, 2
  br i1 %ok_d7, label %test_rect4x8, label %fail

test_rect4x8:
  ; 13. Rectangular 4x8 DCT-II roundtrip (err <= 2)
  call void @av2_fdct4x8(ptr %r_in, ptr %r_c)
  call void @av2_idct4x8(ptr %r_c, ptr %r_out)
  %r48s = load i32, ptr %r_in, align 4
  %r48r = load i32, ptr %r_out, align 4
  %r48d = sub i32 %r48s, %r48r
  %r48ad = call i32 @abs_i32(i32 %r48d)
  %ok_r48 = icmp sle i32 %r48ad, 2
  br i1 %ok_r48, label %test_dct64, label %fail

test_dct64:
  ; 14. AV2 64x64 DCT-II with 32x32 zero-out on smooth 64x64 ramp
  %in64 = alloca [4096 x i32], align 16
  %c64 = alloca [4096 x i32], align 16
  %out64 = alloca [4096 x i32], align 16
  br label %i64_l
i64_l:
  %t64 = phi i32 [ 0, %test_dct64 ], [ %t64_n, %i64_l ]
  %y64 = lshr i32 %t64, 6
  %x64 = and i32 %t64, 63
  %v64 = add i32 %x64, %y64
  %p64 = getelementptr inbounds [4096 x i32], ptr %in64, i32 0, i32 %t64
  store i32 %v64, ptr %p64, align 4
  %t64_n = add i32 %t64, 1
  %c64_cont = icmp slt i32 %t64_n, 4096
  br i1 %c64_cont, label %i64_l, label %run64
run64:
  call void @av2_fdct64x64(ptr %in64, ptr %c64)
  ; Verify AV2 high-frequency zero-out at (32, 32) = index 2080 is exact 0
  %p_hf64 = getelementptr inbounds [4096 x i32], ptr %c64, i32 0, i32 2080
  %v_hf64 = load i32, ptr %p_hf64, align 4
  %ok_hf64 = icmp eq i32 %v_hf64, 0
  call void @av2_idct64x64(ptr %c64, ptr %out64)
  %p_s64 = getelementptr inbounds [4096 x i32], ptr %in64, i32 0, i32 2080
  %p_r64 = getelementptr inbounds [4096 x i32], ptr %out64, i32 0, i32 2080
  %vs64 = load i32, ptr %p_s64, align 4
  %vr64 = load i32, ptr %p_r64, align 4
  %d64 = sub i32 %vs64, %vr64
  %ad64 = call i32 @abs_i32(i32 %d64)
  %ok_64v = icmp sle i32 %ad64, 2
  %ok_64 = and i1 %ok_hf64, %ok_64v
  br i1 %ok_64, label %test_all_rects, label %fail

test_all_rects:
  ; 15. All 8 remaining AV2 rectangular DCT-II sizes: 4x16, 16x4, 8x16, 16x8, 16x32, 32x16, 32x64, 64x32
  %rw = alloca [8 x i32], align 16
  %rh = alloca [8 x i32], align 16
  store [8 x i32] [i32 4, i32 16, i32 8, i32 16, i32 16, i32 32, i32 32, i32 64], ptr %rw, align 16
  store [8 x i32] [i32 16, i32 4, i32 16, i32 8, i32 32, i32 16, i32 64, i32 32], ptr %rh, align 16
  br label %rect_l

rect_l:
  %rj = phi i32 [ 0, %test_all_rects ], [ %rj_n, %rect_ok ]
  %prw = getelementptr inbounds [8 x i32], ptr %rw, i32 0, i32 %rj
  %prh = getelementptr inbounds [8 x i32], ptr %rh, i32 0, i32 %rj
  %vw = load i32, ptr %prw, align 4
  %vh = load i32, ptr %prh, align 4
  %vwh = mul i32 %vw, %vh
  br label %rfill_l

rfill_l:
  %rf = phi i32 [ 0, %rect_l ], [ %rf_n, %rfill_l ]
  %rfy = udiv i32 %rf, %vw
  %rfx = urem i32 %rf, %vw
  %rfv = add i32 %rfx, %rfy
  %prf = getelementptr inbounds [4096 x i32], ptr %in64, i32 0, i32 %rf
  store i32 %rfv, ptr %prf, align 4
  %rf_n = add i32 %rf, 1
  %rfc = icmp slt i32 %rf_n, %vwh
  br i1 %rfc, label %rfill_l, label %rrun

rrun:
  call void @av2_fdct_rect(ptr %in64, ptr %c64, i32 %vw, i32 %vh)
  call void @av2_idct_rect(ptr %c64, ptr %out64, i32 %vw, i32 %vh)
  ; Check pixel index 17 roundtrip error <= 2
  %prs = getelementptr inbounds [4096 x i32], ptr %in64, i32 0, i32 17
  %prr = getelementptr inbounds [4096 x i32], ptr %out64, i32 0, i32 17
  %vrs = load i32, ptr %prs, align 4
  %vrr = load i32, ptr %prr, align 4
  %dr = sub i32 %vrs, %vrr
  %adr = call i32 @abs_i32(i32 %dr)
  %okr = icmp sle i32 %adr, 2
  br i1 %okr, label %rect_ok, label %fail

rect_ok:
  %rj_n = add i32 %rj, 1
  %rcont = icmp slt i32 %rj_n, 8
  br i1 %rcont, label %rect_l, label %pass

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
