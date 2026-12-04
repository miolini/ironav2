; IronAV2 — Pure LLVM IR Unit Test for AV2 Lagrangian RDO Transform-Type Selector
; Verifies RDO selects DCT_DCT(0) for a flat DC block and IDTX(3) for a single-pixel
; screen-content impulse!

declare i32 @printf(ptr, ...)
declare i32 @av2_rdo_select_tx_type_4x4(ptr, i32, ptr)

@.str.pass = private unnamed_addr constant [76 x i8] c"[PASS] test_rdo: AV2 Lagrangian RDO picked DCT(%d) for flat, IDTX(%d) imp!\0A\00"
@.str.fail = private unnamed_addr constant [53 x i8] c"[FAIL] test_rdo: unexpected choice (flat=%d imp=%d)\0A\00"

define i32 @main() {
entry:
  %flat = alloca [16 x i32], align 16
  %imp = alloca [16 x i32], align 16
  %cost = alloca i64, align 8

  ; 1. Flat constant residual block (all 40s) -> DCT_DCT concentrates 100% energy into DC!
  store [16 x i32] [i32 40, i32 40, i32 40, i32 40, i32 40, i32 40, i32 40, i32 40,
                    i32 40, i32 40, i32 40, i32 40, i32 40, i32 40, i32 40, i32 40], ptr %flat, align 16
  %t_flat = call i32 @av2_rdo_select_tx_type_4x4(ptr %flat, i32 32, ptr %cost)

  ; 2. Single-pixel sharp screen-content impulse (80 at [0], 0 elsewhere) -> IDTX(3) concentrates 100% energy into 1 coeff!
  store [16 x i32] [i32 80, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0,
                    i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0], ptr %imp, align 16
  %t_imp = call i32 @av2_rdo_select_tx_type_4x4(ptr %imp, i32 32, ptr %cost)

  %ok1 = icmp eq i32 %t_flat, 0
  %ok2 = icmp eq i32 %t_imp, 3
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %pass, label %fail

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @.str.pass, i32 %t_flat, i32 %t_imp)
  ret i32 0

fail:
  %_f = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %t_flat, i32 %t_imp)
  ret i32 1
}
