; IronAV2 — Pure LLVM IR Unit Test for MLIR Intra Prediction Kernels
; Verifies DC, V, H, Smooth, Paeth, D45, and CfL predictions natively on ARM64.

declare i32 @puts(ptr)
declare void @av2_intra_predict_4x4(i32, ptr, ptr, i32, ptr)
declare void @av2_intra_cfl_4x4(ptr, i32, i32, ptr)

@.str.pass = private unnamed_addr constant [66 x i8] c"[PASS] test_intra_pred: DC/V/H/Smooth/Paeth/D45/CfL modes checked\00"
@.str.fail = private unnamed_addr constant [41 x i8] c"[FAIL] test_intra_pred: prediction error\00"

define i32 @main() {
entry:
  %top = alloca [4 x i32], align 16
  %left = alloca [4 x i32], align 16
  %pred = alloca [16 x i32], align 16
  %luma_ac = alloca [16 x i32], align 16

  ; top = [100, 110, 120, 130], left = [100, 120, 140, 160], top_left = 90
  store [4 x i32] [i32 100, i32 110, i32 120, i32 130], ptr %top, align 16
  store [4 x i32] [i32 100, i32 120, i32 140, i32 160], ptr %left, align 16

  ; 1. DC: (100+110+120+130 + 100+120+140+160 + 4) >> 3 = 984 >> 3 = 123
  call void @av2_intra_predict_4x4(i32 0, ptr %top, ptr %left, i32 90, ptr %pred)
  %dc0 = load i32, ptr %pred, align 4
  %ok_dc = icmp eq i32 %dc0, 123
  br i1 %ok_dc, label %t_v, label %fail

t_v:
  ; 2. V: pred[15] == top[3] == 130
  call void @av2_intra_predict_4x4(i32 1, ptr %top, ptr %left, i32 90, ptr %pred)
  %p15 = getelementptr inbounds [16 x i32], ptr %pred, i32 0, i32 15
  %v15 = load i32, ptr %p15, align 4
  %ok_v = icmp eq i32 %v15, 130
  br i1 %ok_v, label %t_h, label %fail

t_h:
  ; 3. H: pred[12] == left[3] == 160
  call void @av2_intra_predict_4x4(i32 2, ptr %top, ptr %left, i32 90, ptr %pred)
  %p12 = getelementptr inbounds [16 x i32], ptr %pred, i32 0, i32 12
  %h12 = load i32, ptr %p12, align 4
  %ok_h = icmp eq i32 %h12, 160
  br i1 %ok_h, label %t_paeth, label %fail

t_paeth:
  ; 4. Paeth at (r=0, c=0): top=100, left=100, tl=90 -> base=110 -> closest is 100
  call void @av2_intra_predict_4x4(i32 4, ptr %top, ptr %left, i32 90, ptr %pred)
  %pa0 = load i32, ptr %pred, align 4
  %ok_pa = icmp eq i32 %pa0, 100
  br i1 %ok_pa, label %t_smooth, label %fail

t_smooth:
  ; 5. Smooth: pred[0] should be in [95, 115]
  call void @av2_intra_predict_4x4(i32 3, ptr %top, ptr %left, i32 90, ptr %pred)
  %sm0 = load i32, ptr %pred, align 4
  %sm_ge = icmp sge i32 %sm0, 95
  %sm_le = icmp sle i32 %sm0, 115
  %ok_sm = and i1 %sm_ge, %sm_le
  br i1 %ok_sm, label %t_d45, label %fail

t_d45:
  ; 6. D45: pred[1*4 + 1] == top[2] == 120
  call void @av2_intra_predict_4x4(i32 5, ptr %top, ptr %left, i32 90, ptr %pred)
  %p5 = getelementptr inbounds [16 x i32], ptr %pred, i32 0, i32 5
  %d5 = load i32, ptr %p5, align 4
  %ok_d45 = icmp eq i32 %d5, 120
  br i1 %ok_d45, label %t_cfl, label %fail

t_cfl:
  ; 7. CfL: dc=128, alpha_q3=4 (0.5), luma_ac[0]=20 -> 128 + ((80+4)>>3) = 138
  store i32 20, ptr %luma_ac, align 4
  call void @av2_intra_cfl_4x4(ptr %luma_ac, i32 128, i32 4, ptr %pred)
  %cfl0 = load i32, ptr %pred, align 4
  %ok_cfl = icmp eq i32 %cfl0, 138
  br i1 %ok_cfl, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
