; IronAV2 — Pure LLVM IR Unit Test for AV2 Uniform Tile Grid & Multi-Tile OBU_TILE_GROUP

declare i32 @puts(ptr)
declare i32 @av2_tile_log2(i32, i32)
declare i32 @av2_calc_uniform_tile_starts(i32, i32, ptr)
declare i64 @av2_tile_group_pack(ptr, ptr, i32, ptr)
declare i32 @av2_tile_group_unpack(ptr, i64, i32, ptr, ptr)

@.str.pass = private unnamed_addr constant [67 x i8] c"[PASS] test_tile: AV2 uniform tile grid & 4-tile OBU_TILE_GROUP OK\00"
@.str.fail = private unnamed_addr constant [37 x i8] c"[FAIL] test_tile: tile check failed!\00"

define i32 @main() {
entry:
  ; 1. Verify tile_log2(1, 15) == 4 (for 1920px = 15 SBs of 128px)
  %l2 = call i32 @av2_tile_log2(i32 1, i32 15)
  %ok1 = icmp eq i32 %l2, 4
  br i1 %ok1, label %t_grid, label %fail

t_grid:
  ; 2. Uniform 4-tile split of 15 SBs (log2=2) -> starts [0, 4, 8, 12, 15]
  %starts = alloca [8 x i32], align 16
  %nt = call i32 @av2_calc_uniform_tile_starts(i32 15, i32 2, ptr %starts)
  %p1 = getelementptr inbounds [8 x i32], ptr %starts, i32 0, i32 1
  %p4 = getelementptr inbounds [8 x i32], ptr %starts, i32 0, i32 4
  %s1 = load i32, ptr %p1, align 4
  %s4 = load i32, ptr %p4, align 4
  %ok2a = icmp eq i32 %nt, 4
  %ok2b = icmp eq i32 %s1, 4
  %ok2c = icmp eq i32 %s4, 15
  %ok2ab = and i1 %ok2a, %ok2b
  %ok2 = and i1 %ok2ab, %ok2c
  br i1 %ok2, label %t_pack, label %fail

t_pack:
  ; 3. Pack & unpack 4 independent tiles [5B, 8B, 3B, 7B]
  %t0 = alloca [8 x i8], align 8
  %t1 = alloca [8 x i8], align 8
  %t2 = alloca [8 x i8], align 8
  %t3 = alloca [8 x i8], align 8
  store i8 11, ptr %t0, align 1
  store i8 22, ptr %t1, align 1
  store i8 33, ptr %t2, align 1
  store i8 44, ptr %t3, align 1

  %in_ptrs = alloca [4 x ptr], align 8
  %in_szs  = alloca [4 x i64], align 8
  %out_ptrs = alloca [4 x ptr], align 8
  %out_szs  = alloca [4 x i64], align 8
  %tg_buf = alloca [128 x i8], align 16

  %ip0 = getelementptr inbounds [4 x ptr], ptr %in_ptrs, i32 0, i32 0
  %ip1 = getelementptr inbounds [4 x ptr], ptr %in_ptrs, i32 0, i32 1
  %ip2 = getelementptr inbounds [4 x ptr], ptr %in_ptrs, i32 0, i32 2
  %ip3 = getelementptr inbounds [4 x ptr], ptr %in_ptrs, i32 0, i32 3
  store ptr %t0, ptr %ip0, align 8
  store ptr %t1, ptr %ip1, align 8
  store ptr %t2, ptr %ip2, align 8
  store ptr %t3, ptr %ip3, align 8
  store [4 x i64] [i64 5, i64 8, i64 3, i64 7], ptr %in_szs, align 8

  %packed_len = call i64 @av2_tile_group_pack(ptr %in_ptrs, ptr %in_szs, i32 4, ptr %tg_buf)
  ; Expected packed length = 3*4 (headers) + (5+8+3+7) = 35 bytes
  %ok3a = icmp eq i64 %packed_len, 35
  %urc = call i32 @av2_tile_group_unpack(ptr %tg_buf, i64 %packed_len, i32 4, ptr %out_ptrs, ptr %out_szs)
  %ok3b = icmp eq i32 %urc, 0

  %op3 = getelementptr inbounds [4 x ptr], ptr %out_ptrs, i32 0, i32 3
  %os3 = getelementptr inbounds [4 x i64], ptr %out_szs, i32 0, i32 3
  %ptr3 = load ptr, ptr %op3, align 8
  %sz3 = load i64, ptr %os3, align 8
  %b3 = load i8, ptr %ptr3, align 1
  %ok3c = icmp eq i64 %sz3, 7
  %ok3d = icmp eq i8 %b3, 44
  %ok3ab = and i1 %ok3a, %ok3b
  %ok3cd = and i1 %ok3c, %ok3d
  %ok3 = and i1 %ok3ab, %ok3cd
  br i1 %ok3, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
