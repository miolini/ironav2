; IronAV2 — Pure LLVM IR E2E Test for 10-bit Multi-Plane YUV 4:2:0 Pipeline
; Encodes 10-bit Y(16x16) + U(8x8) + V(8x8) = 768 raw bytes into AV2 OBU stream,
; decodes all 3 planes, verifies compression (< 512 bytes) and low 10-bit SSE.

declare i32 @printf(ptr, ...)
declare i64 @av2_encode_yuv420_10bit(ptr, ptr, ptr, i32, ptr, i64)
declare i32 @av2_decode_yuv420_10bit(ptr, i64, ptr, ptr, ptr)

@.str.pass = private unnamed_addr constant [85 x i8] c"[PASS] test_yuv420_10bit: 10-bit YUV 4:2:0 OK! (%lld B / 768 B, SSE Y=%d U=%d V=%d)\0A\00"
@.str.fail = private unnamed_addr constant [59 x i8] c"[FAIL] test_yuv420_10bit: failed (%lld B, Y=%d U=%d V=%d)\0A\00"

define internal i32 @calc_sse(ptr %a, ptr %b, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %in, %loop ]
  %s = phi i32 [ 0, %entry ], [ %sn, %loop ]
  %pa = getelementptr inbounds i32, ptr %a, i32 %i
  %pb = getelementptr inbounds i32, ptr %b, i32 %i
  %va = load i32, ptr %pa, align 4
  %vb = load i32, ptr %pb, align 4
  %d = sub i32 %va, %vb
  %d2 = mul i32 %d, %d
  %sn = add i32 %s, %d2
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, %n
  br i1 %c, label %loop, label %done
done:
  ret i32 %sn
}

define i32 @main() {
entry:
  %sy = alloca [256 x i32], align 16
  %su = alloca [64 x i32], align 16
  %sv = alloca [64 x i32], align 16
  %ry = alloca [256 x i32], align 16
  %ru = alloca [64 x i32], align 16
  %rv = alloca [64 x i32], align 16
  %obu = alloca [4096 x i8], align 16

  ; Fill 10-bit Y (16x16, range ~200..800)
  br label %iy
iy:
  %i = phi i32 [ 0, %entry ], [ %in, %iy ]
  %v1 = mul i32 %i, 2
  %v2 = add i32 %v1, 256
  %py = getelementptr inbounds [256 x i32], ptr %sy, i32 0, i32 %i
  store i32 %v2, ptr %py, align 4
  %in = add i32 %i, 1
  %cy = icmp slt i32 %in, 256
  br i1 %cy, label %iy, label %iuv

iuv:
  %j = phi i32 [ 0, %iy ], [ %jn, %iuv ]
  %u1 = mul i32 %j, 3
  %u2 = add i32 %u1, 420
  %v_1 = sub i32 600, %u1
  %pu = getelementptr inbounds [64 x i32], ptr %su, i32 0, i32 %j
  %pv = getelementptr inbounds [64 x i32], ptr %sv, i32 0, i32 %j
  store i32 %u2, ptr %pu, align 4
  store i32 %v_1, ptr %pv, align 4
  %jn = add i32 %j, 1
  %cuv = icmp slt i32 %jn, 64
  br i1 %cuv, label %iuv, label %run

run:
  %nbytes = call i64 @av2_encode_yuv420_10bit(ptr %sy, ptr %su, ptr %sv, i32 80, ptr %obu, i64 4096)
  %_rc = call i32 @av2_decode_yuv420_10bit(ptr %obu, i64 %nbytes, ptr %ry, ptr %ru, ptr %rv)

  %sse_y = call i32 @calc_sse(ptr %sy, ptr %ry, i32 256)
  %sse_u = call i32 @calc_sse(ptr %su, ptr %ru, i32 64)
  %sse_v = call i32 @calc_sse(ptr %sv, ptr %rv, i32 64)

  %ok1 = icmp ult i64 %nbytes, 512
  %ok2 = icmp sle i32 %sse_y, 2048
  %ok3 = icmp sle i32 %sse_u, 1024
  %ok4 = icmp sle i32 %sse_v, 1024
  %ok12 = and i1 %ok1, %ok2
  %ok34 = and i1 %ok3, %ok4
  %ok = and i1 %ok12, %ok34
  br i1 %ok, label %pass, label %fail

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @.str.pass, i64 %nbytes, i32 %sse_y, i32 %sse_u, i32 %sse_v)
  ret i32 0

fail:
  %_f = call i32 (ptr, ...) @printf(ptr @.str.fail, i64 %nbytes, i32 %sse_y, i32 %sse_u, i32 %sse_v)
  ret i32 1
}
