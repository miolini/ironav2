; IronAV2 — Pure LLVM IR Unit Test for MLIR AV2 Super-Resolution (Superres) Upscaler
; Verifies 2:1 horizontal upscaling (16 -> 32 pixels) on a linear ramp (exact midpoints).

declare i32 @puts(ptr)
declare void @av2_superres_upscale_row(ptr, i32, ptr, i32)

@.str.pass = private unnamed_addr constant [64 x i8] c"[PASS] test_superres: AV2 2:1 Super-Resolution upscaler checked\00"
@.str.fail = private unnamed_addr constant [38 x i8] c"[FAIL] test_superres: upscaling error\00"

define i32 @main() {
entry:
  %src = alloca [64 x i32], align 16
  %dst = alloca [64 x i32], align 16

  ; Fill src[0..15] = i * 16 (linear ramp 0, 16, 32, ..., 240)
  br label %init
init:
  %i = phi i32 [ 0, %entry ], [ %in, %init ]
  %v = mul i32 %i, 16
  %ps = getelementptr inbounds [64 x i32], ptr %src, i32 0, i32 %i
  store i32 %v, ptr %ps, align 4
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 16
  br i1 %c, label %init, label %run

run:
  ; Upscale 16 -> 32 (denom = 16, exact 2:1 Superres):
  ; dst[4] should be src[2] = 32; dst[5] should be midpoint(32, 48) = 40!
  call void @av2_superres_upscale_row(ptr %src, i32 16, ptr %dst, i32 32)
  %p4 = getelementptr inbounds [64 x i32], ptr %dst, i32 0, i32 4
  %p5 = getelementptr inbounds [64 x i32], ptr %dst, i32 0, i32 5
  %v4 = load i32, ptr %p4, align 4
  %v5 = load i32, ptr %p5, align 4
  %ok1 = icmp eq i32 %v4, 32
  %ok2 = icmp eq i32 %v5, 40
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
