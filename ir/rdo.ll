; IronAV2 — Pure LLVM IR AV2 Rate-Distortion Optimization (RDO) Engine
; Implements Lagrangian RD cost J = SSE + lambda * R and 4-way AV2 transform
; type RDO selection (DCT_DCT=0, ADST_ADST=1, FLIPADST=2, IDTX=3) directly
; calling MLIR transform and quantization kernels via bare-pointer ABI.
; 100% pure LLVM 23 IR.

declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_idct4x4(ptr, ptr)
declare void @av2_fadst4x4(ptr, ptr)
declare void @av2_iadst4x4(ptr, ptr)
declare void @av2_fflipadst4x4(ptr, ptr)
declare void @av2_iflipadst4x4(ptr, ptr)
declare void @av2_fidentity4x4(ptr, ptr)
declare void @av2_iidentity4x4(ptr, ptr)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)
declare i32 @llvm.ctlz.i32(i32, i1)

; Quadratic AV2 Lagrangian multiplier: lambda = max(1, (qstep * qstep) >> 5)
define i64 @av2_rdo_lambda(i32 %qstep) {
entry:
  %q64 = zext i32 %qstep to i64
  %q2 = mul i64 %q64, %q64
  %s = lshr i64 %q2, 5
  %z = icmp eq i64 %s, 0
  %lam = select i1 %z, i64 1, i64 %s
  ret i64 %lam
}

; Estimate transform block bit cost from 16 quantized coefficients
define i32 @av2_rdo_estimate_txb_bits(ptr %qcoeff) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %in, %next ]
  %bits = phi i32 [ 4, %entry ], [ %bn, %next ] ; 4-bit EOB overhead
  %p = getelementptr inbounds i32, ptr %qcoeff, i32 %i
  %v = load i32, ptr %p, align 4
  %is_z = icmp eq i32 %v, 0
  br i1 %is_z, label %zero_b, label %nz_b

zero_b:
  %bz = add i32 %bits, 1
  br label %next

nz_b:
  %neg = icmp slt i32 %v, 0
  %nv = sub i32 0, %v
  %av = select i1 %neg, i32 %nv, i32 %v
  %lz = call i32 @llvm.ctlz.i32(i32 %av, i1 true)
  %log2 = sub i32 31, %lz
  %c_bits = add i32 %log2, 3 ; sign + magnitude + token
  %bnz = add i32 %bits, %c_bits
  br label %next

next:
  %bn = phi i32 [ %bz, %zero_b ], [ %bnz, %nz_b ]
  %in = add i32 %i, 1
  %cont = icmp slt i32 %in, 16
  br i1 %cont, label %loop, label %done

done:
  ret i32 %bn
}

define internal i64 @eval_tx_rd(ptr %res, i32 %tx_type, i32 %qstep, i64 %lambda) {
entry:
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %rec = alloca [16 x i32], align 16

  switch i32 %tx_type, label %t_dct [
    i32 0, label %t_dct
    i32 1, label %t_adst
    i32 2, label %t_flip
    i32 3, label %t_idtx
  ]

t_dct:
  call void @av2_fdct4x4(ptr %res, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %rec)
  br label %calc_rd

t_adst:
  call void @av2_fadst4x4(ptr %res, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_iadst4x4(ptr %dqcoeff, ptr %rec)
  br label %calc_rd

t_flip:
  call void @av2_fflipadst4x4(ptr %res, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_iflipadst4x4(ptr %dqcoeff, ptr %rec)
  br label %calc_rd

t_idtx:
  call void @av2_fidentity4x4(ptr %res, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_iidentity4x4(ptr %dqcoeff, ptr %rec)
  br label %calc_rd

calc_rd:
  br label %sse_l

sse_l:
  %i = phi i32 [ 0, %calc_rd ], [ %in, %sse_l ]
  %sse = phi i64 [ 0, %calc_rd ], [ %ssen, %sse_l ]
  %ps = getelementptr inbounds i32, ptr %res, i32 %i
  %pr = getelementptr inbounds [16 x i32], ptr %rec, i32 0, i32 %i
  %vs = load i32, ptr %ps, align 4
  %vr = load i32, ptr %pr, align 4
  %d = sub i32 %vs, %vr
  %d64 = sext i32 %d to i64
  %d2 = mul i64 %d64, %d64
  %ssen = add i64 %sse, %d2
  %in = add i32 %i, 1
  %sc = icmp slt i32 %in, 16
  br i1 %sc, label %sse_l, label %finish

finish:
  %bits32 = call i32 @av2_rdo_estimate_txb_bits(ptr %qcoeff)
  %bits64 = zext i32 %bits32 to i64
  %r_cost = mul i64 %lambda, %bits64
  %rd_cost = add i64 %ssen, %r_cost
  ret i64 %rd_cost
}

; Select optimal AV2 transform type (0=DCT, 1=ADST, 2=FlipADST, 3=IDTX) by min RD cost
define i32 @av2_rdo_select_tx_type_4x4(ptr %res, i32 %qstep, ptr %out_best_cost) {
entry:
  %lam = call i64 @av2_rdo_lambda(i32 %qstep)
  br label %loop

loop:
  %t = phi i32 [ 0, %entry ], [ %tn, %loop ]
  %best_t = phi i32 [ 0, %entry ], [ %bt_n, %loop ]
  %best_c = phi i64 [ 9223372036854775807, %entry ], [ %bc_n, %loop ]
  %cost = call i64 @eval_tx_rd(ptr %res, i32 %t, i32 %qstep, i64 %lam)
  %better = icmp slt i64 %cost, %best_c
  %bt_n = select i1 %better, i32 %t, i32 %best_t
  %bc_n = select i1 %better, i64 %cost, i64 %best_c
  %tn = add i32 %t, 1
  %cont = icmp slt i32 %tn, 4
  br i1 %cont, label %loop, label %done

done:
  store i64 %bc_n, ptr %out_best_cost, align 8
  ret i32 %bt_n
}
