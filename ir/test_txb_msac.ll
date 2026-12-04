; IronAV2 — Pure LLVM IR Unit Test for AV2 Level-Map TXB over 15-bit MSAC
; Verifies bit-exact encode->decode roundtrip across:
;   1. All-zero skip block (txb_skip=1)
;   2. Mixed block with DC=-42 (Exp-Golomb >= 15), base-range levels (3..14),
;      base levels (1..2), zeros, and late AC coeff at scan index 13.

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%Av2MsacEnc = type { i64, i32, i32, ptr, i64, i64, i32 }
%Av2TxbCdfs = type { [3 x i16], [6 x i16], [4 x i16], [5 x i16], [5 x i16], [3 x i16] }

declare i32 @puts(ptr)
declare void @av2_msac_enc_init(ptr, ptr, i64, i32)
declare i64 @av2_msac_enc_finish(ptr)
declare void @av2_msac_init(ptr, ptr, i64, i32)
declare void @av2_txb_cdfs_init(ptr)
declare void @av2_txb_msac_encode_4x4(ptr, ptr, ptr)
declare void @av2_txb_msac_decode_4x4(ptr, ptr, ptr)

@.str.pass = private unnamed_addr constant [79 x i8] c"[PASS] test_txb_msac: AV2 Level-Map TXB (skip/base/br/Golomb/sign) MSAC exact!\00"
@.str.fail = private unnamed_addr constant [38 x i8] c"[FAIL] test_txb_msac: coeff mismatch!\00"

define i32 @main() {
entry:
  %enc = alloca %Av2MsacEnc, align 8
  %dec = alloca %Av2Msac, align 8
  %buf = alloca [256 x i8], align 16
  %c_e = alloca %Av2TxbCdfs, align 2
  %c_d = alloca %Av2TxbCdfs, align 2
  %blk0 = alloca [16 x i32], align 16
  %blk1 = alloca [16 x i32], align 16
  %out0 = alloca [16 x i32], align 16
  %out1 = alloca [16 x i32], align 16

  ; blk0 = all zeros (skip block)
  store [16 x i32] zeroinitializer, ptr %blk0, align 16
  ; blk1 = rich AV2 coefficient block exercising DC=-42 (Golomb), +19 (Golomb),
  ;        -9 (coeff_br), +5 (coeff_br), -2, +1, zeros, and tail -3 at index 11
  store [16 x i32] [
    i32 -42, i32 19,  i32 -2, i32 0,
    i32 -9,  i32 5,   i32 1,  i32 0,
    i32 0,   i32 0,   i32 0,  i32 -3,
    i32 0,   i32 0,   i32 0,  i32 0
  ], ptr %blk1, align 16

  call void @av2_txb_cdfs_init(ptr %c_e)
  call void @av2_txb_cdfs_init(ptr %c_d)
  call void @av2_msac_enc_init(ptr %enc, ptr %buf, i64 256, i32 0)
  call void @av2_txb_msac_encode_4x4(ptr %enc, ptr %blk0, ptr %c_e)
  call void @av2_txb_msac_encode_4x4(ptr %enc, ptr %blk1, ptr %c_e)
  %nbytes = call i64 @av2_msac_enc_finish(ptr %enc)

  call void @av2_msac_init(ptr %dec, ptr %buf, i64 %nbytes, i32 0)
  call void @av2_txb_msac_decode_4x4(ptr %dec, ptr %out0, ptr %c_d)
  call void @av2_txb_msac_decode_4x4(ptr %dec, ptr %out1, ptr %c_d)
  br label %chk

chk:
  %i = phi i32 [ 0, %entry ], [ %i_n, %chk_ok ]
  %p0e = getelementptr inbounds [16 x i32], ptr %blk0, i32 0, i32 %i
  %p0d = getelementptr inbounds [16 x i32], ptr %out0, i32 0, i32 %i
  %p1e = getelementptr inbounds [16 x i32], ptr %blk1, i32 0, i32 %i
  %p1d = getelementptr inbounds [16 x i32], ptr %out1, i32 0, i32 %i
  %v0e = load i32, ptr %p0e, align 4
  %v0d = load i32, ptr %p0d, align 4
  %v1e = load i32, ptr %p1e, align 4
  %v1d = load i32, ptr %p1d, align 4
  %m0 = icmp eq i32 %v0e, %v0d
  %m1 = icmp eq i32 %v1e, %v1d
  %m = and i1 %m0, %m1
  br i1 %m, label %chk_ok, label %fail

chk_ok:
  %i_n = add i32 %i, 1
  %cont = icmp slt i32 %i_n, 16
  br i1 %cont, label %chk, label %pass

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
