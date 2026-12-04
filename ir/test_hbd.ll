; IronAV2 — Pure LLVM IR Unit Test for MLIR AV2 8/10/12-bit High-Bit-Depth (HBD) Kernels

declare i32 @puts(ptr)
declare void @av2_hbd_reconstruct_4x4(ptr, ptr, i32, ptr)
declare void @av2_hbd_deblock_4x4(ptr, i32, i32, i32)
declare void @av2_hbd_cfl_4x4(ptr, i32, i32, i32, ptr)

@.str.pass = private unnamed_addr constant [66 x i8] c"[PASS] test_hbd: AV2 12-bit HBD recon, deblock & CfL verified OK!\00"
@.str.fail = private unnamed_addr constant [37 x i8] c"[FAIL] test_hbd: HBD check mismatch!\00"

define i32 @main() {
entry:
  %pred = alloca [16 x i32], align 16
  %res = alloca [16 x i32], align 16
  %rec = alloca [16 x i32], align 16
  %edge = alloca [16 x i32], align 16

  ; 1. 12-bit reconstruction clamping at 4095: 4000 + 200 -> 4095
  store i32 4000, ptr %pred, align 4
  store i32 200, ptr %res, align 4
  call void @av2_hbd_reconstruct_4x4(ptr %pred, ptr %res, i32 12, ptr %rec)
  %r0 = load i32, ptr %rec, align 4
  %ok1 = icmp eq i32 %r0, 4095
  br i1 %ok1, label %t_dbf, label %fail

t_dbf:
  ; 2. 12-bit scaled deblocking: [2000, 2000 | 2160, 2160], limit8=20 (320 at 12-bit), blimit8=40 (640)
  store [16 x i32] [
    i32 2000, i32 2000, i32 2160, i32 2160,
    i32 2000, i32 2000, i32 2160, i32 2160,
    i32 2000, i32 2000, i32 2160, i32 2160,
    i32 2000, i32 2000, i32 2160, i32 2160
  ], ptr %edge, align 16
  call void @av2_hbd_deblock_4x4(ptr %edge, i32 20, i32 40, i32 12)
  %pp0 = getelementptr inbounds [16 x i32], ptr %edge, i32 0, i32 1
  %pq0 = getelementptr inbounds [16 x i32], ptr %edge, i32 0, i32 2
  %p0 = load i32, ptr %pp0, align 4
  %q0 = load i32, ptr %pq0, align 4
  %ok2a = icmp sgt i32 %p0, 2000
  %ok2b = icmp slt i32 %q0, 2160
  %ok2 = and i1 %ok2a, %ok2b
  br i1 %ok2, label %t_cfl, label %fail

t_cfl:
  ; 3. 12-bit CfL: dc=2048, alpha_q3=4 (0.5), luma_ac=400 -> 2048 + 200 = 2248
  store i32 400, ptr %res, align 4
  call void @av2_hbd_cfl_4x4(ptr %res, i32 2048, i32 4, i32 12, ptr %rec)
  %c0 = load i32, ptr %rec, align 4
  %ok3 = icmp eq i32 %c0, 2248
  br i1 %ok3, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
