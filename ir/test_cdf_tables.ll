; IronAV2 — Pure LLVM IR Unit Test for AV2 Default Q15 CDF Tables & 8-Slot Context Bank

%Av2TxbCdfs = type { [3 x i16], [6 x i16], [4 x i16], [5 x i16], [5 x i16], [3 x i16] }
%Av2FrameContext = type {
  [4 x [9 x i16]], [7 x i16], [5 x i16], [3 x i16],
  [5 x i16], [5 x i16], [3 x i16], [9 x i16], [3 x i16], %Av2TxbCdfs
}
%Av2CdfBank = type { [8 x %Av2FrameContext], [8 x i8] }

declare i32 @puts(ptr)
declare void @av2_cdf_bank_init(ptr)
declare void @av2_cdf_bank_load(ptr, i32, i32, ptr)
declare void @av2_cdf_bank_save(ptr, i32, ptr)

@.str.pass = private unnamed_addr constant [75 x i8] c"[PASS] test_cdf_tables: AV2 default Q15 CDFs & 8-slot primary_ref bank OK!\00"
@.str.fail = private unnamed_addr constant [42 x i8] c"[FAIL] test_cdf_tables: context mismatch!\00"

define i32 @main() {
entry:
  %bank = alloca %Av2CdfBank, align 8
  %ctx = alloca %Av2FrameContext, align 8
  %ctx2 = alloca %Av2FrameContext, align 8

  call void @av2_cdf_bank_init(ptr %bank)

  ; 1. PRIMARY_REF_NONE (7) loads default Q15 tables (base_q=64 -> skip prior 24576)
  call void @av2_cdf_bank_load(ptr %bank, i32 7, i32 64, ptr %ctx)
  %p_sk = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 6, i32 0
  %sk0 = load i16, ptr %p_sk, align 2
  %ok1 = icmp eq i16 %sk0, 24576

  ; 2. Mutate adapted intra CDF and save into DPB slot 2 (refresh_flags = 1<<2 = 4)
  %p_ic = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 1, i32 0
  store i16 19999, ptr %p_ic, align 2
  call void @av2_cdf_bank_save(ptr %bank, i32 4, ptr %ctx)

  ; 3. Restore from primary_ref_frame = 2 into ctx2 -> must recover 19999!
  call void @av2_cdf_bank_load(ptr %bank, i32 2, i32 200, ptr %ctx2)
  %p_ic2 = getelementptr inbounds %Av2FrameContext, ptr %ctx2, i32 0, i32 1, i32 0
  %ic2 = load i16, ptr %p_ic2, align 2
  %ok2 = icmp eq i16 %ic2, 19999

  ; 4. Restore from unpopulated slot 5 with base_q=200 -> falls back to default (skip prior 12288)
  call void @av2_cdf_bank_load(ptr %bank, i32 5, i32 200, ptr %ctx2)
  %p_sk2 = getelementptr inbounds %Av2FrameContext, ptr %ctx2, i32 0, i32 6, i32 0
  %sk2 = load i16, ptr %p_sk2, align 2
  %ok3 = icmp eq i16 %sk2, 12288

  %a12 = and i1 %ok1, %ok2
  %all = and i1 %a12, %ok3
  br i1 %all, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
