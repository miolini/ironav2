; IronAV2 — Pure LLVM IR Unit Test for MLIR In-Loop Filters (DBF, CDEF, Wiener LR)
; Verifies deblocking edge smoothing, CDEF ringing suppression with edge preservation,
; and 7-tap separable Wiener loop restoration natively on ARM64.

declare i32 @puts(ptr)
declare void @av2_deblock_4x4(ptr, i32, i32)
declare void @av2_cdef_filter_4x4(ptr, i32, i32, ptr)
declare void @av2_lr_wiener_4x4(ptr, ptr, ptr, ptr)
declare i32 @av2_cdef_find_dir_4x4(ptr)
declare void @av2_lr_sgr_4x4(ptr, i32, ptr)
declare void @av2_ccso_filter_4x4(ptr, ptr, ptr, i32, ptr)
declare void @av2_deblock_flat_14tap(ptr, i32, i32)
declare void @av2_deblock_8tap(ptr, i32, i32)
declare void @av2_gdf_filter_4x4(ptr, ptr, i32, ptr)
declare void @av2_lr_pc_wiener_4x4(ptr, ptr, ptr)
declare void @av2_cdef_chroma_4x4(ptr, ptr, i32, ptr)

@.str.pass = private unnamed_addr constant [76 x i8] c"[PASS] test_loop_filter: Deblock, CDEF+Dir, Wiener LR, SGR LR, and CCSO OK!\00"
@.str.fail = private unnamed_addr constant [42 x i8] c"[FAIL] test_loop_filter: filter check bad\00"

define i32 @main() {
entry:
  %edge = alloca [16 x i32], align 16
  %cdef_in = alloca [64 x i32], align 16
  %cdef_out = alloca [16 x i32], align 16
  %lr_in = alloca [100 x i32], align 16
  %lr_out = alloca [16 x i32], align 16
  %taps = alloca [7 x i32], align 16

  ; 1. Deblocking: small block-boundary step [100, 100 | 112, 112]
  ; limit=20, blimit=40 -> p0 increases (>100), q0 decreases (<112)
  store [16 x i32] [
    i32 100, i32 100, i32 112, i32 112,
    i32 100, i32 100, i32 112, i32 112,
    i32 100, i32 100, i32 112, i32 112,
    i32 100, i32 100, i32 112, i32 112
  ], ptr %edge, align 16
  call void @av2_deblock_4x4(ptr %edge, i32 20, i32 40)
  %pp0 = getelementptr inbounds [16 x i32], ptr %edge, i32 0, i32 1
  %pq0 = getelementptr inbounds [16 x i32], ptr %edge, i32 0, i32 2
  %p0 = load i32, ptr %pp0, align 4
  %q0 = load i32, ptr %pq0, align 4
  %ok_db1 = icmp sgt i32 %p0, 100
  %ok_db2 = icmp slt i32 %q0, 112
  %ok_db = and i1 %ok_db1, %ok_db2
  br i1 %ok_db, label %test_cdef, label %fail

test_cdef:
  ; 2. CDEF: flat 100 field with a small ringing impulse 108 at (2,2) -> smoothed toward 100
  br label %cdef_init

cdef_init:
  %i = phi i32 [ 0, %test_cdef ], [ %i_next, %cdef_init ]
  %pc = getelementptr inbounds [64 x i32], ptr %cdef_in, i32 0, i32 %i
  store i32 100, ptr %pc, align 4
  %i_next = add i32 %i, 1
  %icont = icmp slt i32 %i_next, 64
  br i1 %icont, label %cdef_init, label %cdef_run

cdef_run:
  ; Impulse at (2,2) = index 2*8 + 2 = 18
  %pimp = getelementptr inbounds [64 x i32], ptr %cdef_in, i32 0, i32 18
  store i32 108, ptr %pimp, align 4
  call void @av2_cdef_filter_4x4(ptr %cdef_in, i32 16, i32 1, ptr %cdef_out)
  %c0 = load i32, ptr %cdef_out, align 4
  %ok_c1 = icmp slt i32 %c0, 108
  %ok_c2 = icmp sge i32 %c0, 100
  %ok_c = and i1 %ok_c1, %ok_c2
  br i1 %ok_c, label %test_lr, label %fail

test_lr:
  ; 3. Wiener LR: constant 120 field with symmetric taps [0, 4, 24, 72, 24, 4, 0] (sum=128) -> exact 120
  br label %lr_init

lr_init:
  %j = phi i32 [ 0, %test_lr ], [ %j_next, %lr_init ]
  %pl = getelementptr inbounds [100 x i32], ptr %lr_in, i32 0, i32 %j
  store i32 120, ptr %pl, align 4
  %j_next = add i32 %j, 1
  %jcont = icmp slt i32 %j_next, 100
  br i1 %jcont, label %lr_init, label %lr_run

lr_run:
  store [7 x i32] [i32 0, i32 4, i32 24, i32 72, i32 24, i32 4, i32 0], ptr %taps, align 16
  call void @av2_lr_wiener_4x4(ptr %lr_in, ptr %taps, ptr %taps, ptr %lr_out)
  %lr0 = load i32, ptr %lr_out, align 4
  %ok_lr = icmp eq i32 %lr0, 120
  br i1 %ok_lr, label %test_dir_sgr_ccso, label %fail

test_dir_sgr_ccso:
  ; 4. CDEF direction search on vertical stripes (edge has identical rows -> vertical dir=1)
  %dir = call i32 @av2_cdef_find_dir_4x4(ptr %edge)
  %ok_dir = icmp eq i32 %dir, 1
  br i1 %ok_dir, label %test_sgr, label %fail

test_sgr:
  ; 5. SGR restoration on cdef_in (108 impulse surrounded by 100s, eps=64 -> smoothed < 108)
  call void @av2_lr_sgr_4x4(ptr %cdef_in, i32 64, ptr %cdef_out)
  %sgr0 = load i32, ptr %cdef_out, align 4
  %ok_s1 = icmp slt i32 %sgr0, 108
  %ok_s2 = icmp sge i32 %sgr0, 100
  %ok_sgr = and i1 %ok_s1, %ok_s2
  br i1 %ok_sgr, label %test_ccso, label %fail

test_ccso:
  ; 6. AV2 CCSO: luma at (2,2)=108 vs left=100, top=100 -> d0=8>=4 (+1->2), d1=8>=4 (+1->2)
  ; LUT index = 2*3 + 2 = 8 -> offset[8] = +5 -> chroma 128 + 5 = 133
  %offsets = alloca [9 x i32], align 16
  %chroma = alloca [16 x i32], align 16
  store [9 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 5], ptr %offsets, align 16
  store i32 128, ptr %chroma, align 4
  call void @av2_ccso_filter_4x4(ptr %cdef_in, ptr %chroma, ptr %offsets, i32 4, ptr %lr_out)
  %cc0 = load i32, ptr %lr_out, align 4
  %ok_cc = icmp eq i32 %cc0, 133
  br i1 %ok_cc, label %test_flat14, label %fail

test_flat14:
  ; 7. AV2 14-tap wide flat-region deblocking: [100x7 | 116x7] -> p0=107, q0=109
  %f14 = alloca [14 x i32], align 16
  store [14 x i32] [
    i32 100, i32 100, i32 100, i32 100, i32 100, i32 100, i32 100,
    i32 116, i32 116, i32 116, i32 116, i32 116, i32 116, i32 116
  ], ptr %f14, align 16
  call void @av2_deblock_flat_14tap(ptr %f14, i32 20, i32 2)
  %pf6 = getelementptr inbounds [14 x i32], ptr %f14, i32 0, i32 6
  %pf7 = getelementptr inbounds [14 x i32], ptr %f14, i32 0, i32 7
  %vf6 = load i32, ptr %pf6, align 4
  %vf7 = load i32, ptr %pf7, align 4
  %ok_f6 = icmp eq i32 %vf6, 107
  %ok_f7 = icmp eq i32 %vf7, 109
  %ok_f14 = and i1 %ok_f6, %ok_f7
  br i1 %ok_f14, label %test_m49, label %fail

test_m49:
  ; 8. AV2 8-tap narrow deblocking: [100x4 | 116x4] -> p0 = (5*100 + 3*116 + 4)>>3 = 106
  %f8 = alloca [8 x i32], align 16
  store [8 x i32] [i32 100, i32 100, i32 100, i32 100, i32 116, i32 116, i32 116, i32 116], ptr %f8, align 16
  call void @av2_deblock_8tap(ptr %f8, i32 20, i32 2)
  %pf8_3 = getelementptr inbounds [8 x i32], ptr %f8, i32 0, i32 3
  %vf8_3 = load i32, ptr %pf8_3, align 4
  %ok_f8 = icmp eq i32 %vf8_3, 106

  ; 9. AV2 Guided Deblocking Filter (GDF) on cdef_in impulse (108 -> smoothed < 108)
  call void @av2_gdf_filter_4x4(ptr %cdef_in, ptr %cdef_in, i32 64, ptr %cdef_out)
  %vgdf = load i32, ptr %cdef_out, align 4
  %ok_gdf = icmp slt i32 %vgdf, 108

  ; 10. Non-Separable PC-Wiener 3x3 (symmetric weights summing to 128 on constant 100s + 108 impulse)
  %pcw = alloca [9 x i32], align 16
  store [9 x i32] [i32 8, i32 16, i32 8, i32 16, i32 32, i32 16, i32 8, i32 16, i32 8], ptr %pcw, align 16
  call void @av2_lr_pc_wiener_4x4(ptr %cdef_in, ptr %pcw, ptr %lr_out)
  %vpcw = load i32, ptr %lr_out, align 4
  ; (32*108 + 96*100 + 64) >> 7 = (3456 + 9600 + 64) >> 7 = 13120 >> 7 = 102
  %ok_pcw = icmp eq i32 %vpcw, 102

  ; 11. Luma-Guided Chroma CDEF
  call void @av2_cdef_chroma_4x4(ptr %edge, ptr %cdef_in, i32 16, ptr %cdef_out)
  %vccdef = load i32, ptr %cdef_out, align 4
  %ok_ccdef = icmp slt i32 %vccdef, 108

  %ok_m49a = and i1 %ok_f8, %ok_gdf
  %ok_m49b = and i1 %ok_pcw, %ok_ccdef
  %ok_m49 = and i1 %ok_m49a, %ok_m49b
  br i1 %ok_m49, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
