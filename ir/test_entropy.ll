; IronAV2 — Pure LLVM IR Unit Test for AV2 Multi-Symbol Arithmetic Entropy Coder
; Encodes 256 skewed 8-ary symbols with adaptive 15-bit CDFs + 16-bit literals,
; verifies compression (< 256 bytes for 256 3-bit symbols) and exact symbol-by-symbol roundtrip.

%Av2EcEnc = type { i64, i32, ptr, i64, i64, i32, i64, i32 }
%Av2EcDec = type { i32, i32, ptr, i64, i64 }

declare i32 @puts(ptr)
declare void @av2_cdf_init_uniform(ptr, i32)
declare void @av2_ec_enc_init(ptr, ptr, i64)
declare void @av2_ec_encode_symbol(ptr, i32, ptr, i32, i32)
declare void @av2_ec_encode_literal(ptr, i32, i32)
declare i64 @av2_ec_enc_finish(ptr)
declare void @av2_ec_dec_init(ptr, ptr, i64)
declare i32 @av2_ec_decode_symbol(ptr, ptr, i32, i32)
declare i32 @av2_ec_decode_literal(ptr, i32)
declare void @av2_ec_encode_txb4x4(ptr, ptr, ptr, ptr)
declare void @av2_ec_decode_txb4x4(ptr, ptr, ptr, ptr)

@.str.pass = private unnamed_addr constant [76 x i8] c"[PASS] test_entropy: 256 adaptive symbols, literals & EOB/zigzag TXB4x4 OK!\00"
@.str.fail = private unnamed_addr constant [37 x i8] c"[FAIL] test_entropy: decode mismatch\00"

define i32 @main() {
entry:
  %buf = alloca [1024 x i8], align 16
  %enc = alloca %Av2EcEnc, align 8
  %dec = alloca %Av2EcDec, align 8
  %cdf_enc = alloca [9 x i16], align 2
  %cdf_dec = alloca [9 x i16], align 2

  call void @av2_cdf_init_uniform(ptr %cdf_enc, i32 8)
  call void @av2_cdf_init_uniform(ptr %cdf_dec, i32 8)
  call void @av2_ec_enc_init(ptr %enc, ptr %buf, i64 1024)

  ; Encode 256 skewed symbols: mostly 0 and 1, occasional 2..7
  br label %enc_loop

enc_loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %enc_loop ]
  %m7 = and i32 %i, 7
  %is_rare = icmp eq i32 %m7, 7
  %m1 = and i32 %i, 1
  %rare_sym = lshr i32 %i, 3
  %rare_sym_m = and i32 %rare_sym, 7
  %sym = select i1 %is_rare, i32 %rare_sym_m, i32 %m1
  call void @av2_ec_encode_symbol(ptr %enc, i32 %sym, ptr %cdf_enc, i32 8, i32 1)
  %i_next = add i32 %i, 1
  %cont = icmp slt i32 %i_next, 256
  br i1 %cont, label %enc_loop, label %enc_lit

enc_lit:
  call void @av2_ec_encode_literal(ptr %enc, i32 43981, i32 16) ; 0xABCD
  %nbytes = call i64 @av2_ec_enc_finish(ptr %enc)

  ; Verify compression actually occurred (256 * 3 bits = 96 bytes raw; skewed should be < 72 bytes)
  %compressed_ok = icmp ult i64 %nbytes, 72
  br i1 %compressed_ok, label %dec_start, label %fail

dec_start:
  call void @av2_ec_dec_init(ptr %dec, ptr %buf, i64 %nbytes)
  br label %dec_loop

dec_loop:
  %j = phi i32 [ 0, %dec_start ], [ %j_next, %dec_ok ]
  %jm7 = and i32 %j, 7
  %jis_rare = icmp eq i32 %jm7, 7
  %jm1 = and i32 %j, 1
  %jrare = lshr i32 %j, 3
  %jrare_m = and i32 %jrare, 7
  %expected = select i1 %jis_rare, i32 %jrare_m, i32 %jm1

  %got = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %cdf_dec, i32 8, i32 1)
  %match = icmp eq i32 %got, %expected
  br i1 %match, label %dec_ok, label %fail

dec_ok:
  %j_next = add i32 %j, 1
  %j_cont = icmp slt i32 %j_next, 256
  br i1 %j_cont, label %dec_loop, label %dec_lit

dec_lit:
  %lit = call i32 @av2_ec_decode_literal(ptr %dec, i32 16)
  %lit_ok = icmp eq i32 %lit, 43981
  br i1 %lit_ok, label %test_txb, label %fail

test_txb:
  ; Test AV2 EOB + diagonal zigzag 4x4 transform block coding (sparse block: DC=12, AC[1]=-2, AC[4]=1)
  %eob_ce = alloca [18 x i16], align 2
  %eob_cd = alloca [18 x i16], align 2
  %tok_ce = alloca [5 x i16], align 2
  %tok_cd = alloca [5 x i16], align 2
  %qc_in = alloca [16 x i32], align 16
  %qc_out = alloca [16 x i32], align 16
  store [16 x i32] [i32 12, i32 -2, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0], ptr %qc_in, align 16

  call void @av2_cdf_init_uniform(ptr %eob_ce, i32 17)
  call void @av2_cdf_init_uniform(ptr %eob_cd, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_ce, i32 4)
  call void @av2_cdf_init_uniform(ptr %tok_cd, i32 4)

  call void @av2_ec_enc_init(ptr %enc, ptr %buf, i64 1024)
  call void @av2_ec_encode_txb4x4(ptr %enc, ptr %qc_in, ptr %eob_ce, ptr %tok_ce)
  %tb_len = call i64 @av2_ec_enc_finish(ptr %enc)

  call void @av2_ec_dec_init(ptr %dec, ptr %buf, i64 %tb_len)
  call void @av2_ec_decode_txb4x4(ptr %dec, ptr %qc_out, ptr %eob_cd, ptr %tok_cd)

  br label %txb_chk

txb_chk:
  %t = phi i32 [ 0, %test_txb ], [ %t_next, %txb_ok ]
  %pi = getelementptr inbounds [16 x i32], ptr %qc_in, i32 0, i32 %t
  %po = getelementptr inbounds [16 x i32], ptr %qc_out, i32 0, i32 %t
  %vi = load i32, ptr %pi, align 4
  %vo = load i32, ptr %po, align 4
  %eq = icmp eq i32 %vi, %vo
  br i1 %eq, label %txb_ok, label %fail

txb_ok:
  %t_next = add i32 %t, 1
  %t_cont = icmp slt i32 %t_next, 16
  br i1 %t_cont, label %txb_chk, label %pass

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
