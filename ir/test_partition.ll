; IronAV2 — Pure LLVM IR Unit Test for AV2 Recursive Superblock Partition Tree
; Encodes & decodes a 128x128 superblock using SPLIT, HORZ_3, VERT_3, HORZ, VERT, NONE,
; verifies exact leaf-by-leaf reconstruction and total area conservation (128*128 = 16384).

%Av2EcEnc = type { i64, i32, ptr, i64, i64, i32, i64, i32 }
%Av2EcDec = type { i32, i32, ptr, i64, i64 }
%Av2BlockRect = type { i32, i32, i32, i32 }

declare i32 @printf(ptr, ...)
declare void @av2_cdf_init_uniform(ptr, i32)
declare void @av2_ec_enc_init(ptr, ptr, i64)
declare i64 @av2_ec_enc_finish(ptr)
declare void @av2_ec_dec_init(ptr, ptr, i64)
declare void @av2_partition_encode_tree(ptr, ptr, i32, i32, i32, ptr, ptr, ptr, ptr)
declare void @av2_partition_decode_tree(ptr, ptr, i32, i32, i32, ptr, ptr)

@.str.pass = private unnamed_addr constant [76 x i8] c"[PASS] test_partition: 256x256 AV2 recursive tree (%d leaves, area=%d) OK!\0A\00"
@.str.fail = private unnamed_addr constant [50 x i8] c"[FAIL] test_partition: mismatch (cnt=%d area=%d)\0A\00"

define i32 @main() {
entry:
  %buf = alloca [256 x i8], align 16
  %enc = alloca %Av2EcEnc, align 8
  %dec = alloca %Av2EcDec, align 8
  %cdf_e = alloca [9 x i16], align 2
  %cdf_d = alloca [9 x i16], align 2

  ; 256x256 AV2 Superblock root = SPLIT(3) -> 4x 128x128:
  ;   Q0: HORZ_4(6) (4 leaves)
  ;   Q1: VERT_4(7) (4 leaves)
  ;   Q2: SPLIT(3) -> [HORZ_3(4), VERT_3(5), HORZ(1), VERT(2)] (3+3+2+2 = 10 leaves)
  ;   Q3: NONE(0) (1 leaf)
  ; Total leaves = 4 + 4 + 10 + 1 = 19, total area = 256*256 = 65536!
  %modes = alloca [9 x i32], align 16
  store [9 x i32] [i32 3, i32 6, i32 7, i32 3, i32 4, i32 5, i32 1, i32 2, i32 0], ptr %modes, align 16
  %midx = alloca i32, align 4
  store i32 0, ptr %midx, align 4

  %rects_e = alloca [32 x %Av2BlockRect], align 16
  %rects_d = alloca [32 x %Av2BlockRect], align 16
  %cnt_e = alloca i32, align 4
  %cnt_d = alloca i32, align 4
  store i32 0, ptr %cnt_e, align 4
  store i32 0, ptr %cnt_d, align 4

  call void @av2_cdf_init_uniform(ptr %cdf_e, i32 8)
  call void @av2_cdf_init_uniform(ptr %cdf_d, i32 8)
  call void @av2_ec_enc_init(ptr %enc, ptr %buf, i64 256)
  call void @av2_partition_encode_tree(ptr %enc, ptr %cdf_e, i32 0, i32 0, i32 256, ptr %modes, ptr %midx, ptr %rects_e, ptr %cnt_e)
  %nbytes = call i64 @av2_ec_enc_finish(ptr %enc)

  call void @av2_ec_dec_init(ptr %dec, ptr %buf, i64 %nbytes)
  call void @av2_partition_decode_tree(ptr %dec, ptr %cdf_d, i32 0, i32 0, i32 256, ptr %rects_d, ptr %cnt_d)

  %ce = load i32, ptr %cnt_e, align 4
  %cd = load i32, ptr %cnt_d, align 4
  %ok_c1 = icmp eq i32 %ce, 19
  %ok_c2 = icmp eq i32 %cd, 19
  %ok_c = and i1 %ok_c1, %ok_c2
  br i1 %ok_c, label %check_loop, label %fail_zero

check_loop:
  %i = phi i32 [ 0, %entry ], [ %i_n, %check_ok ]
  %area = phi i32 [ 0, %entry ], [ %area_n, %check_ok ]
  %pe0 = getelementptr inbounds [32 x %Av2BlockRect], ptr %rects_e, i32 0, i32 %i, i32 0
  %pe1 = getelementptr inbounds [32 x %Av2BlockRect], ptr %rects_e, i32 0, i32 %i, i32 1
  %pe2 = getelementptr inbounds [32 x %Av2BlockRect], ptr %rects_e, i32 0, i32 %i, i32 2
  %pe3 = getelementptr inbounds [32 x %Av2BlockRect], ptr %rects_e, i32 0, i32 %i, i32 3
  %pd0 = getelementptr inbounds [32 x %Av2BlockRect], ptr %rects_d, i32 0, i32 %i, i32 0
  %pd1 = getelementptr inbounds [32 x %Av2BlockRect], ptr %rects_d, i32 0, i32 %i, i32 1
  %pd2 = getelementptr inbounds [32 x %Av2BlockRect], ptr %rects_d, i32 0, i32 %i, i32 2
  %pd3 = getelementptr inbounds [32 x %Av2BlockRect], ptr %rects_d, i32 0, i32 %i, i32 3

  %ex = load i32, ptr %pe0, align 4
  %ey = load i32, ptr %pe1, align 4
  %ew = load i32, ptr %pe2, align 4
  %eh = load i32, ptr %pe3, align 4
  %dx = load i32, ptr %pd0, align 4
  %dy = load i32, ptr %pd1, align 4
  %dw = load i32, ptr %pd2, align 4
  %dh = load i32, ptr %pd3, align 4

  %m0 = icmp eq i32 %ex, %dx
  %m1 = icmp eq i32 %ey, %dy
  %m2 = icmp eq i32 %ew, %dw
  %m3 = icmp eq i32 %eh, %dh
  %m01 = and i1 %m0, %m1
  %m23 = and i1 %m2, %m3
  %mall = and i1 %m01, %m23
  br i1 %mall, label %check_ok, label %fail_zero

check_ok:
  %a = mul i32 %dw, %dh
  %area_n = add i32 %area, %a
  %i_n = add i32 %i, 1
  %cont = icmp slt i32 %i_n, 19
  br i1 %cont, label %check_loop, label %check_area

check_area:
  %ok_a = icmp eq i32 %area_n, 65536
  br i1 %ok_a, label %pass, label %fail_area

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @.str.pass, i32 %cd, i32 %area_n)
  ret i32 0

fail_area:
  %_fa = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %cd, i32 %area_n)
  ret i32 1

fail_zero:
  %_fz = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %cd, i32 0)
  ret i32 1
}
