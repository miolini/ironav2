; IronAV2 — Pure LLVM IR Unit Test for AV2 DRL Motion Vector Prediction & MFMV Projection

%Av2Mv = type { i16, i16 }

declare i32 @puts(ptr)
declare i32 @av2_drl_build(ptr, i32, i16, i16, i32, i32, ptr)
declare void @av2_mv_subblock_mfmv_4x4(ptr, i32, i32, ptr)

@.str.pass = private unnamed_addr constant [66 x i8] c"[PASS] test_mv_pred: AV2 DRL dedup & temporal MFMV projection OK!\00"
@.str.fail = private unnamed_addr constant [38 x i8] c"[FAIL] test_mv_pred: DRL check failed\00"

define i32 @main() {
entry:
  %spatial = alloca [3 x %Av2Mv], align 4
  %drl = alloca [4 x %Av2Mv], align 4

  ; Spatial neighbors: [(16, -8), (16, -8) [duplicate!], (32, 0)]
  store [3 x %Av2Mv] [%Av2Mv { i16 16, i16 -8 }, %Av2Mv { i16 16, i16 -8 }, %Av2Mv { i16 32, i16 0 }], ptr %spatial, align 4

  ; Temporal MFMV: (-40, 20) over ref_dist=4 projected to cur_dist=2 -> (-20, 10)
  ; Expected DRL (4 unique entries): [(16,-8), (32,0), (-20,10), (0,0)]
  %cnt = call i32 @av2_drl_build(ptr %spatial, i32 3, i16 -40, i16 20, i32 2, i32 4, ptr %drl)
  %ok_cnt = icmp eq i32 %cnt, 4
  br i1 %ok_cnt, label %chk_vals, label %fail

chk_vals:
  %p2r = getelementptr inbounds [4 x %Av2Mv], ptr %drl, i32 0, i32 2, i32 0
  %p2c = getelementptr inbounds [4 x %Av2Mv], ptr %drl, i32 0, i32 2, i32 1
  %v2r = load i16, ptr %p2r, align 2
  %v2c = load i16, ptr %p2c, align 2
  %ok_r = icmp eq i16 %v2r, -20
  %ok_c = icmp eq i16 %v2c, 10
  %ok = and i1 %ok_r, %ok_c
  br i1 %ok, label %chk_subblock, label %fail

chk_subblock:
  ; Sub-block 2x2 temporal MFMV projection (cur_dist=1, ref_dist=2 -> halve each MV)
  %col = alloca [4 x %Av2Mv], align 4
  %sub = alloca [4 x %Av2Mv], align 4
  store [4 x %Av2Mv] [
    %Av2Mv { i16 16, i16 -8 }, %Av2Mv { i16 -24, i16 12 },
    %Av2Mv { i16 8, i16 4 },   %Av2Mv { i16 -10, i16 -6 }
  ], ptr %col, align 4
  call void @av2_mv_subblock_mfmv_4x4(ptr %col, i32 1, i32 2, ptr %sub)
  %ps1r = getelementptr inbounds [4 x %Av2Mv], ptr %sub, i32 0, i32 1, i32 0
  %vs1r = load i16, ptr %ps1r, align 2
  %ok_sb = icmp eq i16 %vs1r, -12
  br i1 %ok_sb, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
