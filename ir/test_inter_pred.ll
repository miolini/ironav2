; IronAV2 — Pure LLVM IR Unit Test for MLIR Inter Prediction & MC Kernels
; Verifies 8-tap full-pel & half-pel MC, compound blending, OBMC, and 4x4 SAD.

declare i32 @puts(ptr)
declare void @av2_inter_mc_8tap_4x4(ptr, i32, i32, ptr)
declare void @av2_inter_compound_blend_4x4(ptr, ptr, i32, ptr)
declare void @av2_inter_obmc_blend_4x4(ptr, ptr, ptr)
declare i32 @av2_sad_4x4(ptr, ptr)
declare void @av2_inter_warp_affine_4x4(ptr, i32, i32, i32, i32, ptr)
declare void @av2_inter_opfl_refine_4x4(ptr, ptr, ptr)
declare void @av2_interintra_blend_4x4(ptr, ptr, ptr, ptr)
declare void @av2_inter_diffwtd_blend_4x4(ptr, ptr, ptr)
declare void @av2_global_motion_project_4x4(ptr, ptr, ptr)
declare void @av2_inter_refine_mv_4x4(ptr, ptr, ptr, ptr)
declare void @av2_inter_wedge_blend_4x4(ptr, ptr, i32, i32, ptr)
declare void @av2_inter_mc_chroma_6tap_4x4(ptr, i32, i32, ptr)
declare void @av2_local_warp_fit_lsq(ptr, ptr, ptr)
declare void @av2_inter_tip_blend_4x4(ptr, ptr, i32, i32, ptr)

@.str.pass = private unnamed_addr constant [91 x i8] c"[PASS] test_inter_pred: 8-tap MC, compound, OBMC, Warp, OPFL, InterIntra, DiffWtd, SAD OK!\00"
@.str.fail = private unnamed_addr constant [43 x i8] c"[FAIL] test_inter_pred: verification error\00"

define i32 @main() {
entry:
  %ref = alloca [144 x i32], align 16
  %p0 = alloca [16 x i32], align 16
  %p1 = alloca [16 x i32], align 16
  %out = alloca [16 x i32], align 16

  ; Fill 12x12 ref window with horizontal ramp: ref[r*12 + c] = c * 16
  br label %init_r

init_r:
  %r = phi i32 [ 0, %entry ], [ %r_next, %init_r_end ]
  br label %init_c

init_c:
  %c = phi i32 [ 0, %init_r ], [ %c_next, %init_c ]
  %r12 = mul i32 %r, 12
  %idx = add i32 %r12, %c
  %val = mul i32 %c, 16
  %ptr = getelementptr inbounds [144 x i32], ptr %ref, i32 0, i32 %idx
  store i32 %val, ptr %ptr, align 4
  %c_next = add i32 %c, 1
  %c_cont = icmp slt i32 %c_next, 12
  br i1 %c_cont, label %init_c, label %init_r_end

init_r_end:
  %r_next = add i32 %r, 1
  %r_cont = icmp slt i32 %r_next, 12
  br i1 %r_cont, label %init_r, label %test_fullpel

test_fullpel:
  ; 1. Full-pel MC (sub_x=0, sub_y=0): origin (3,3) -> p0[0] = 3*16 = 48
  call void @av2_inter_mc_8tap_4x4(ptr %ref, i32 0, i32 0, ptr %p0)
  %v0 = load i32, ptr %p0, align 4
  %ok1 = icmp eq i32 %v0, 48
  br i1 %ok1, label %test_halfpel, label %fail

test_halfpel:
  ; 2. Half-pel horizontal MC (sub_x=8, sub_y=0): linear ramp -> midpoint between 48 and 64 = 56!
  call void @av2_inter_mc_8tap_4x4(ptr %ref, i32 8, i32 0, ptr %p1)
  %v1 = load i32, ptr %p1, align 4
  %ok2 = icmp eq i32 %v1, 56
  br i1 %ok2, label %test_compound, label %fail

test_compound:
  ; 3. Compound 50/50 blend (weight0=8) of 48 and 56 -> 52
  call void @av2_inter_compound_blend_4x4(ptr %p0, ptr %p1, i32 8, ptr %out)
  %vc = load i32, ptr %out, align 4
  %ok3 = icmp eq i32 %vc, 52
  br i1 %ok3, label %test_obmc, label %fail

test_obmc:
  ; 4. OBMC blend: (45*48 + 19*56 + 32) >> 6 = (2160 + 1064 + 32) >> 6 = 3256 >> 6 = 50
  call void @av2_inter_obmc_blend_4x4(ptr %p0, ptr %p1, ptr %out)
  %vo = load i32, ptr %out, align 4
  %ok4 = icmp eq i32 %vo, 50
  br i1 %ok4, label %test_sad, label %fail

test_sad:
  ; 5. SAD between p0 (48,64,80,96...) and p1 (56,72,88,104...) = 16 * 8 = 128
  %sad = call i32 @av2_sad_4x4(ptr %p0, ptr %p1)
  %ok5 = icmp eq i32 %sad, 128
  br i1 %ok5, label %test_warp, label %fail

test_warp:
  ; 6. Affine Warped Motion: alpha_q6 = 32 (1.5x horizontal zoom) at (r=0, c=1):
  ; x = 3 + 1 + 0.5 = 4.5 -> 4.5 * 16 = 72
  call void @av2_inter_warp_affine_4x4(ptr %ref, i32 32, i32 0, i32 0, i32 0, ptr %out)
  %pw1 = getelementptr inbounds [16 x i32], ptr %out, i32 0, i32 1
  %vw1 = load i32, ptr %pw1, align 4
  %ok6 = icmp eq i32 %vw1, 72
  br i1 %ok6, label %test_opfl, label %fail

test_opfl:
  ; 7. AV2 OPFL Optical Flow Refinement on shifted ramp (p0 vs p1):
  ; Refined output stays bounded and shifts smoothly in [48, 80]
  call void @av2_inter_opfl_refine_4x4(ptr %p0, ptr %p1, ptr %out)
  %vop = load i32, ptr %out, align 4
  %op_lo = icmp sge i32 %vop, 48
  %op_hi = icmp sle i32 %vop, 80
  %ok7 = and i1 %op_lo, %op_hi
  br i1 %ok7, label %test_ii_dw, label %fail

test_ii_dw:
  ; 8. Inter-Intra blend: mask=32 (50/50) of p0[0]=48 and p1[0]=56 -> 52
  %mask = alloca [16 x i32], align 16
  store i32 32, ptr %mask, align 4
  call void @av2_interintra_blend_4x4(ptr %p0, ptr %p1, ptr %mask, ptr %out)
  %vii = load i32, ptr %out, align 4
  %ok8 = icmp eq i32 %vii, 52
  br i1 %ok8, label %test_dw, label %fail

test_dw:
  ; 9. DIFFWTD_COMP: p0[0]=48, p1[0]=56 -> |d|=8, mask=38 -> (38*48 + 26*56 + 32)>>6 = 51
  call void @av2_inter_diffwtd_blend_4x4(ptr %p0, ptr %p1, ptr %out)
  %vdw = load i32, ptr %out, align 4
  %ok9 = icmp eq i32 %vdw, 51
  br i1 %ok9, label %test_gm, label %fail

test_gm:
  ; 10. Global Motion: translation tx=+64 (+1.0 px) on horizontal ramp -> origin (3,3) -> (4,3) = 64
  %gm = alloca [6 x i32], align 16
  store [6 x i32] [i32 64, i32 0, i32 0, i32 0, i32 0, i32 0], ptr %gm, align 16
  call void @av2_global_motion_project_4x4(ptr %ref, ptr %gm, ptr %out)
  %vgm = load i32, ptr %out, align 4
  %ok10 = icmp eq i32 %vgm, 64
  br i1 %ok10, label %test_refinemv, label %fail

test_refinemv:
  ; 11. AV2 REFINE_MV: ref0 = ref(c*16), ref1 = shifted by +2 cols -> (c+2)*16
  ; Opposite offset dx=+1 makes ref0(c+1) = (c+1)*16 == ref1(c-1) = (c+1)*16 (SAD=0!)
  %ref1 = alloca [144 x i32], align 16
  %rdx = alloca i32, align 4
  %rdy = alloca i32, align 4
  br label %rmv_i
rmv_i:
  %ri = phi i32 [ 0, %test_refinemv ], [ %ri_n, %rmv_i ]
  %rc = urem i32 %ri, 12
  %rc2 = add i32 %rc, 2
  %rv = mul i32 %rc2, 16
  %pr1 = getelementptr inbounds [144 x i32], ptr %ref1, i32 0, i32 %ri
  store i32 %rv, ptr %pr1, align 4
  %ri_n = add i32 %ri, 1
  %rmc = icmp slt i32 %ri_n, 144
  br i1 %rmc, label %rmv_i, label %rmv_run
rmv_run:
  call void @av2_inter_refine_mv_4x4(ptr %ref, ptr %ref1, ptr %rdx, ptr %rdy)
  %gdx = load i32, ptr %rdx, align 4
  %ok11 = icmp eq i32 %gdx, 1
  br i1 %ok11, label %test_wedge, label %fail

test_wedge:
  ; 12. AV2 WEDGE_COMP: vertical wedge (idx=0, sign=0) -> (0,0) m=8 => 55; sign=1 -> (0,0) m=56 => 49
  call void @av2_inter_wedge_blend_4x4(ptr %p0, ptr %p1, i32 0, i32 0, ptr %out)
  %vwg0 = load i32, ptr %out, align 4
  call void @av2_inter_wedge_blend_4x4(ptr %p0, ptr %p1, i32 0, i32 1, ptr %out)
  %vwg1 = load i32, ptr %out, align 4
  %wg_a = icmp eq i32 %vwg0, 55
  %wg_b = icmp eq i32 %vwg1, 49
  %ok12 = and i1 %wg_a, %wg_b
  br i1 %ok12, label %test_m48, label %fail

test_m48:
  ; 13. 6-tap Chroma half-pel MC on linear ramp (c*16): at (3,3) -> 3.5*16 = 56
  call void @av2_inter_mc_chroma_6tap_4x4(ptr %ref, i32 8, i32 0, ptr %out)
  %vch0 = load i32, ptr %out, align 4
  %ok13 = icmp eq i32 %vch0, 56

  ; 14. Local Warped Motion LSQ fit: mvx = 0.5*x (alpha_q6 = 32), mvy = 0.25*y (delta_q6 = 16)
  %pts = alloca [8 x i32], align 16
  %mvs = alloca [8 x i32], align 16
  %wprm = alloca [4 x i32], align 16
  store [8 x i32] [i32 -4, i32 -4, i32 4, i32 -4, i32 -4, i32 4, i32 4, i32 4], ptr %pts, align 16
  store [8 x i32] [i32 -2, i32 -1, i32 2, i32 -1, i32 -2, i32 1, i32 2, i32 1], ptr %mvs, align 16
  call void @av2_local_warp_fit_lsq(ptr %pts, ptr %mvs, ptr %wprm)
  %wa = load i32, ptr %wprm, align 4
  %pwd = getelementptr inbounds [4 x i32], ptr %wprm, i32 0, i32 3
  %wd = load i32, ptr %pwd, align 4
  %ok14a = icmp eq i32 %wa, 32
  %ok14b = icmp eq i32 %wd, 16
  %ok14 = and i1 %ok14a, %ok14b

  ; 15. AV2 TIP distance-weighted blend: d_past=1, d_future=3 -> w0=48 (75% past=48, 25% future=56 -> 50)
  call void @av2_inter_tip_blend_4x4(ptr %p0, ptr %p1, i32 1, i32 3, ptr %out)
  %vtip = load i32, ptr %out, align 4
  %ok15 = icmp eq i32 %vtip, 50

  %ok_m48a = and i1 %ok13, %ok14
  %ok_m48 = and i1 %ok_m48a, %ok15
  br i1 %ok_m48, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
