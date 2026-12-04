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
declare i32 @av2_qindex_to_step(i32)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)

@.str.pass = private unnamed_addr constant [67 x i8] c"[PASS] test_tx_quant: 4x4 DCT/ADST/IDTX + Quant/Dequant roundtrips\00"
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
  br i1 %n_cont, label %check_quant, label %pass

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
