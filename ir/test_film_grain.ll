; IronAV2 — Pure LLVM IR Unit Test for MLIR AV2 Film Grain Synthesis (OBU_FGM)
; Verifies exact AV2 LFSR PRNG, 2D AR grain generation, and intensity-scaled application.

declare i32 @puts(ptr)
declare i32 @av2_fgm_prng_step(i32)
declare void @av2_fgm_gen_ar_grain_16x16(i32, i32, i32, i32, i32, ptr)
declare void @av2_fgm_apply_luma_16x16(ptr, ptr, ptr, i32, ptr)

@.str.pass = private unnamed_addr constant [67 x i8] c"[PASS] test_film_grain: AV2 LFSR PRNG, 2D AR grain & LUT apply OK!\00"
@.str.fail = private unnamed_addr constant [41 x i8] c"[FAIL] test_film_grain: FGM check failed\00"

define i32 @main() {
entry:
  %src = alloca [256 x i32], align 16
  %grain = alloca [256 x i32], align 16
  %out = alloca [256 x i32], align 16
  %lut = alloca [16 x i32], align 16

  ; 1. Verify exact AV2 LFSR step on seed 0x7391 (29585):
  ; bit = ((29585>>0)^(29585>>1)^(29585>>3)^(29585>>12)) & 1 = (1^0^0^1)&1 = 0
  ; next = (29585 >> 1) | 0 = 14792
  %p1 = call i32 @av2_fgm_prng_step(i32 29585)
  %ok1 = icmp eq i32 %p1, 14792
  br i1 %ok1, label %init, label %fail

init:
  br label %init_l
init_l:
  %i = phi i32 [ 0, %init ], [ %in, %init_l ]
  %ps = getelementptr inbounds [256 x i32], ptr %src, i32 0, i32 %i
  store i32 128, ptr %ps, align 4
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 256
  br i1 %c, label %init_l, label %run_fgm

run_fgm:
  store [16 x i32] [i32 8, i32 12, i32 16, i32 20, i32 24, i32 28, i32 32, i32 32,
                    i32 32, i32 28, i32 24, i32 20, i32 16, i32 12, i32 8, i32 4], ptr %lut, align 16
  call void @av2_fgm_gen_ar_grain_16x16(i32 29585, i32 32, i32 32, i32 -16, i32 7, ptr %grain)
  call void @av2_fgm_apply_luma_16x16(ptr %src, ptr %grain, ptr %lut, i32 8, ptr %out)

  ; Verify output pixels stay bounded in [96, 160] and have non-zero variance
  br label %chk
chk:
  %j = phi i32 [ 0, %run_fgm ], [ %jn, %chk_ok ]
  %changed = phi i32 [ 0, %run_fgm ], [ %ch_n, %chk_ok ]
  %po = getelementptr inbounds [256 x i32], ptr %out, i32 0, i32 %j
  %v = load i32, ptr %po, align 4
  %ge = icmp sge i32 %v, 96
  %le = icmp sle i32 %v, 160
  %ok_b = and i1 %ge, %le
  br i1 %ok_b, label %chk_ok, label %fail

chk_ok:
  %neq = icmp ne i32 %v, 128
  %inc = zext i1 %neq to i32
  %ch_n = add i32 %changed, %inc
  %jn = add i32 %j, 1
  %jc = icmp slt i32 %jn, 256
  br i1 %jc, label %chk, label %fin

fin:
  %has_grain = icmp sgt i32 %ch_n, 100
  br i1 %has_grain, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
