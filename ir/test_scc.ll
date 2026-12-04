; IronAV2 — Pure LLVM IR Unit Test for MLIR AV2 Screen Content Coding (IntraBC + Palette)

declare i32 @puts(ptr)
declare void @av2_scc_intrablock_copy_4x4(ptr, i32, i32, i32, i32, ptr)
declare void @av2_scc_palette_reconstruct_4x4(ptr, ptr, ptr)

@.str.pass = private unnamed_addr constant [61 x i8] c"[PASS] test_scc: AV2 IntraBC & 8-color Palette Mode verified\00"
@.str.fail = private unnamed_addr constant [36 x i8] c"[FAIL] test_scc: SCC mismatch error\00"

define i32 @main() {
entry:
  %recon = alloca [256 x i32], align 16
  %pred = alloca [16 x i32], align 16
  %pal = alloca [8 x i32], align 16
  %cmap = alloca [16 x i32], align 16

  ; Fill recon[y*16 + x] = y*10 + x
  br label %init
init:
  %i = phi i32 [ 0, %entry ], [ %in, %init ]
  %y = lshr i32 %i, 4
  %x = and i32 %i, 15
  %y10 = mul i32 %y, 10
  %val = add i32 %y10, %x
  %pr = getelementptr inbounds [256 x i32], ptr %recon, i32 0, i32 %i
  store i32 %val, ptr %pr, align 4
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 256
  br i1 %c, label %init, label %t_ibc

t_ibc:
  ; 1. IntraBC: block (bx=2, by=1) -> (8,4) with BV=(-4, -4) copies from (4,0) -> pred[0] = 4, pred[5] = 1*10 + 5 = 15
  call void @av2_scc_intrablock_copy_4x4(ptr %recon, i32 2, i32 1, i32 -4, i32 -4, ptr %pred)
  %p0 = load i32, ptr %pred, align 4
  %pp5 = getelementptr inbounds [16 x i32], ptr %pred, i32 0, i32 5
  %p5 = load i32, ptr %pp5, align 4
  %ok1a = icmp eq i32 %p0, 4
  %ok1b = icmp eq i32 %p5, 15
  %ok1 = and i1 %ok1a, %ok1b
  br i1 %ok1, label %t_pal, label %fail

t_pal:
  ; 2. Palette mode: palette = [16, 48, 80, 112, 144, 176, 208, 240]
  store [8 x i32] [i32 16, i32 48, i32 80, i32 112, i32 144, i32 176, i32 208, i32 240], ptr %pal, align 16
  store [16 x i32] [i32 0, i32 7, i32 3, i32 2, i32 1, i32 6, i32 5, i32 4,
                    i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7], ptr %cmap, align 16
  call void @av2_scc_palette_reconstruct_4x4(ptr %pal, ptr %cmap, ptr %pred)
  %q0 = load i32, ptr %pred, align 4
  %pq1 = getelementptr inbounds [16 x i32], ptr %pred, i32 0, i32 1
  %q1 = load i32, ptr %pq1, align 4
  %ok2a = icmp eq i32 %q0, 16
  %ok2b = icmp eq i32 %q1, 240
  %ok2 = and i1 %ok2a, %ok2b
  br i1 %ok2, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
