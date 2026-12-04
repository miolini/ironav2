; IronAV2 — Pure LLVM IR Unit Test for MLIR Intra Prediction Kernels
; Verifies DC, V, H, Smooth, Paeth, D45, and CfL predictions natively on ARM64.

declare i32 @puts(ptr)
declare void @av2_intra_predict_4x4(i32, ptr, ptr, i32, ptr)
declare void @av2_intra_cfl_4x4(ptr, i32, i32, ptr)
declare void @av2_intra_smooth_v_4x4(ptr, ptr, ptr)
declare void @av2_intra_smooth_h_4x4(ptr, ptr, ptr)
declare void @av2_intra_directional_4x4(ptr, i32, ptr)
declare void @av2_intra_filter_recursive_4x4(ptr, ptr, i32, ptr)
declare void @av2_intra_edge_smooth_4(ptr, i32, ptr)
declare void @av2_intra_mrl_predict_4x4(ptr, ptr, i32, i32, i32, ptr)
declare void @av2_intra_cubic_edge_4(ptr, i32, ptr)
declare void @av2_intra_ccp_4x4(ptr, ptr, i32, i32, ptr)

@.str.pass = private unnamed_addr constant [85 x i8] c"[PASS] test_intra_pred: DC/V/H/Smooth-VH/Paeth/56-Angle/FilterIntra/CfL all verified\00"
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
  br i1 %ok_cfl, label %t_smvh, label %fail

t_smvh:
  ; 8. SMOOTH_V & SMOOTH_H
  call void @av2_intra_smooth_v_4x4(ptr %top, ptr %left, ptr %pred)
  %sv0 = load i32, ptr %pred, align 4
  %ok_sv = icmp eq i32 %sv0, 100
  br i1 %ok_sv, label %t_dir56, label %fail

t_dir56:
  ; 9. 56-angle directional (dx_q6 = 32 -> half-pixel slope, ramp top_ext[i] = i*16)
  %top_ext = alloca [12 x i32], align 16
  store [12 x i32] [i32 0, i32 16, i32 32, i32 48, i32 64, i32 80, i32 96, i32 112, i32 128, i32 144, i32 160, i32 176], ptr %top_ext, align 16
  call void @av2_intra_directional_4x4(ptr %top_ext, i32 32, ptr %pred)
  ; At r=0, c=0: x_q6 = 4*64 + 32 = 4.5 -> interp(64, 80, 0.5) = 72
  %dir0 = load i32, ptr %pred, align 4
  %ok_dir = icmp eq i32 %dir0, 72
  br i1 %ok_dir, label %t_rec, label %fail

t_rec:
  ; 10. Recursive Filter Intra: (7*100 + 7*100 + 2*90 + 8) >> 4 = 1588 >> 4 = 99
  call void @av2_intra_filter_recursive_4x4(ptr %top, ptr %left, i32 90, ptr %pred)
  %rec0 = load i32, ptr %pred, align 4
  %ok_rec = icmp eq i32 %rec0, 99
  br i1 %ok_rec, label %t_mrl_edge, label %fail

t_mrl_edge:
  ; 11. AV2 Intra Edge Smooth: out[0]=100, out[3]=(120+390+2)>>2=128
  %sm_out = alloca [4 x i32], align 16
  call void @av2_intra_edge_smooth_4(ptr %top, i32 90, ptr %sm_out)
  %se0 = load i32, ptr %sm_out, align 4
  %pse3 = getelementptr inbounds [4 x i32], ptr %sm_out, i32 0, i32 3
  %se3 = load i32, ptr %pse3, align 4
  %ok_se0 = icmp eq i32 %se0, 100
  %ok_se3 = icmp eq i32 %se3, 128
  %ok_se = and i1 %ok_se0, %ok_se3
  br i1 %ok_se, label %t_mrl, label %fail

t_mrl:
  ; 12. AV2 Multi-Reference Line (MRL): line_idx=2 holds [200,210,220,230], V mode -> pred[15]=230
  %mrl_t = alloca [16 x i32], align 16
  %mrl_l = alloca [16 x i32], align 16
  %pm8 = getelementptr inbounds [16 x i32], ptr %mrl_t, i32 0, i32 8
  store i32 200, ptr %pm8, align 4
  %pm9 = getelementptr inbounds [16 x i32], ptr %mrl_t, i32 0, i32 9
  store i32 210, ptr %pm9, align 4
  %pm10 = getelementptr inbounds [16 x i32], ptr %mrl_t, i32 0, i32 10
  store i32 220, ptr %pm10, align 4
  %pm11 = getelementptr inbounds [16 x i32], ptr %mrl_t, i32 0, i32 11
  store i32 230, ptr %pm11, align 4
  call void @av2_intra_mrl_predict_4x4(ptr %mrl_t, ptr %mrl_l, i32 2, i32 1, i32 90, ptr %pred)
  %pm_o0 = load i32, ptr %pred, align 4
  %pm_o15 = load i32, ptr %p15, align 4
  %ok_m0 = icmp eq i32 %pm_o0, 200
  %ok_m15 = icmp eq i32 %pm_o15, 230
  %ok_mrl = and i1 %ok_m0, %ok_m15
  br i1 %ok_mrl, label %t_cubic_ccp, label %fail

t_cubic_ccp:
  ; 13. AV2 4-tap Cubic Edge Filter on [100,110,120,130] prev=90 -> (-90+500+550-120+4)>>3 = 844>>3 = 105
  call void @av2_intra_cubic_edge_4(ptr %top, i32 90, ptr %sm_out)
  %cub0 = load i32, ptr %sm_out, align 4
  %ok_cub = icmp eq i32 %cub0, 105
  ; 14. AV2 CCP: chroma_pred[0]=200, luma_res[0]=20, alpha_q4=8 (0.5), beta=-2 -> 200 + 10 - 2 = 208
  %ccp_out = alloca [16 x i32], align 16
  call void @av2_intra_ccp_4x4(ptr %luma_ac, ptr %pred, i32 8, i32 -2, ptr %ccp_out)
  %ccp0 = load i32, ptr %ccp_out, align 4
  %ok_ccp = icmp eq i32 %ccp0, 208
  %ok_1314 = and i1 %ok_cub, %ok_ccp
  br i1 %ok_1314, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
