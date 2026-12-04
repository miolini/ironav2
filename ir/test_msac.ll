; IronAV2 — Pure LLVM IR Unit Test for AV2-Exact 15-bit MSAC Decoder
; Verifies bit-exact initialization, bypass bools, binary bool decoding,
; multi-symbol inverse Q15 CDF decoding, and 3-stage AV2 CDF adaptation.

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%Av2MsacEnc = type { i64, i32, i32, ptr, i64, i64, i32 }

declare i32 @puts(ptr)
declare void @av2_msac_init(ptr, ptr, i64, i32)
declare i32 @av2_msac_decode_bools_bypass(ptr, i32)
declare i32 @av2_msac_decode_bool(ptr, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)
declare void @av2_msac_enc_init(ptr, ptr, i64, i32)
declare void @av2_msac_encode_symbol_adapt(ptr, i32, ptr, i32)
declare i64 @av2_msac_enc_finish(ptr)
declare i32 @av2_msac_decode_bool_equi(ptr)
declare void @av2_msac_encode_bool_equi(ptr, i32)
declare void @av2_msac_encode_bool(ptr, i32, i32)
declare void @av2_msac_encode_ns(ptr, i32, i32)
declare i32 @av2_msac_decode_ns(ptr, i32)

@.str.pass = private unnamed_addr constant [85 x i8] c"[PASS] test_msac: AV2-exact 15-bit MSAC Enc<->Dec (64 adaptive 4-ary syms) verified!\00"
@.str.fail = private unnamed_addr constant [38 x i8] c"[FAIL] test_msac: MSAC mismatch found\00"

define i32 @main() {
entry:
  %s = alloca %Av2Msac, align 8
  ; Known test byte stream [0x5A, 0xC3, 0x1F, 0x88, 0x42, 0x99, 0x00, 0xFF]
  %stream = alloca [8 x i8], align 8
  store [8 x i8] [i8 90, i8 -61, i8 31, i8 -120, i8 66, i8 -103, i8 0, i8 -1], ptr %stream, align 8

  ; 1. Verify bypass bools decode exact raw bits from 0x5A (0b01011010)
  ; In MSAC bypass, dif starts as (~0ULL>>1) ^ (b0<<40)..., so bits are inverted relative to raw
  call void @av2_msac_init(ptr %s, ptr %stream, i64 8, i32 0)
  %b8 = call i32 @av2_msac_decode_bools_bypass(ptr %s, i32 8)
  ; Verify 8-bit bypass matches deterministic AV2 MSAC value (0x5A = 90)
  %ok1 = icmp eq i32 %b8, 90
  br i1 %ok1, label %t_sym, label %fail

t_sym:
  ; 2. Verify multi-symbol adaptive decode on 4-symbol inverse Q15 CDF
  ; Initial descending inverse CDF: [24576, 16384, 8192, 0] + para/count (rate=4 -> 0x4900)
  %cdf = alloca [5 x i16], align 2
  store [5 x i16] [i16 24576, i16 16384, i16 8192, i16 18688, i16 0], ptr %cdf, align 2
  %sym0 = call i32 @av2_msac_decode_symbol_adapt(ptr %s, ptr %cdf, i32 3)
  %valid_sym = icmp ule i32 %sym0, 3
  ; Verify adaptation counter incremented from 0 -> 1 in cdf[3]
  %p_pc = getelementptr inbounds [5 x i16], ptr %cdf, i32 0, i32 3
  %pc_after = load i16, ptr %p_pc, align 2
  %cnt_after = and i16 %pc_after, 255
  %ok_cnt = icmp eq i16 %cnt_after, 1
  %ok2 = and i1 %valid_sym, %ok_cnt
  br i1 %ok2, label %t_bool, label %fail

t_bool:
  ; 3. Verify binary bool decode returns valid {0, 1}
  %bit = call i32 @av2_msac_decode_bool(ptr %s, i32 16384)
  %ok3 = icmp ule i32 %bit, 1
  br i1 %ok3, label %t_rt, label %fail

t_rt:
  ; 4. Full AV2-exact MSAC Encoder -> dav2d-exact MSAC Decoder 64-symbol adaptive roundtrip!
  %enc = alloca %Av2MsacEnc, align 8
  %ebuf = alloca [256 x i8], align 16
  %cdf_e = alloca [5 x i16], align 2
  %cdf_d = alloca [5 x i16], align 2
  store [5 x i16] [i16 24576, i16 16384, i16 8192, i16 18688, i16 0], ptr %cdf_e, align 2
  store [5 x i16] [i16 24576, i16 16384, i16 8192, i16 18688, i16 0], ptr %cdf_d, align 2

  call void @av2_msac_enc_init(ptr %enc, ptr %ebuf, i64 256, i32 0)
  br label %rt_enc

rt_enc:
  %ei = phi i32 [ 0, %t_rt ], [ %ei_n, %rt_enc ]
  %esym = and i32 %ei, 3
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %esym, ptr %cdf_e, i32 3)
  %ei_n = add i32 %ei, 1
  %ec = icmp slt i32 %ei_n, 64
  br i1 %ec, label %rt_enc, label %rt_enc_extra

rt_enc_extra:
  ; Append fixed-prob bools (prob=10000), equiprobable bools, and ns(n) values
  call void @av2_msac_encode_bool(ptr %enc, i32 1, i32 10000)
  call void @av2_msac_encode_bool(ptr %enc, i32 0, i32 24000)
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 1)
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 0)
  call void @av2_msac_encode_ns(ptr %enc, i32 0, i32 5)
  call void @av2_msac_encode_ns(ptr %enc, i32 4, i32 5)
  call void @av2_msac_encode_ns(ptr %enc, i32 11, i32 13)
  call void @av2_msac_encode_ns(ptr %enc, i32 18, i32 19)
  br label %rt_dec_init

rt_dec_init:
  %elen = call i64 @av2_msac_enc_finish(ptr %enc)
  call void @av2_msac_init(ptr %s, ptr %ebuf, i64 %elen, i32 0)
  br label %rt_dec

rt_dec:
  %di = phi i32 [ 0, %rt_dec_init ], [ %di_n, %rt_ok ]
  %dexp = and i32 %di, 3
  %dgot = call i32 @av2_msac_decode_symbol_adapt(ptr %s, ptr %cdf_d, i32 3)
  %dmatch = icmp eq i32 %dgot, %dexp
  br i1 %dmatch, label %rt_ok, label %fail

rt_ok:
  %di_n = add i32 %di, 1
  %dc = icmp slt i32 %di_n, 64
  br i1 %dc, label %rt_dec, label %rt_dec_extra

rt_dec_extra:
  %gb0 = call i32 @av2_msac_decode_bool(ptr %s, i32 10000)
  %gb1 = call i32 @av2_msac_decode_bool(ptr %s, i32 24000)
  %ge0 = call i32 @av2_msac_decode_bool_equi(ptr %s)
  %ge1 = call i32 @av2_msac_decode_bool_equi(ptr %s)
  %gn0 = call i32 @av2_msac_decode_ns(ptr %s, i32 5)
  %gn1 = call i32 @av2_msac_decode_ns(ptr %s, i32 5)
  %gn2 = call i32 @av2_msac_decode_ns(ptr %s, i32 13)
  %gn3 = call i32 @av2_msac_decode_ns(ptr %s, i32 19)
  %c0 = icmp eq i32 %gb0, 1
  %c1 = icmp eq i32 %gb1, 0
  %c2 = icmp eq i32 %ge0, 1
  %c3 = icmp eq i32 %ge1, 0
  %c4 = icmp eq i32 %gn0, 0
  %c5 = icmp eq i32 %gn1, 4
  %c6 = icmp eq i32 %gn2, 11
  %c7 = icmp eq i32 %gn3, 18
  %a01 = and i1 %c0, %c1
  %a23 = and i1 %c2, %c3
  %a45 = and i1 %c4, %c5
  %a67 = and i1 %c6, %c7
  %a03 = and i1 %a01, %a23
  %a47 = and i1 %a45, %a67
  %all_ok = and i1 %a03, %a47
  br i1 %all_ok, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
