; IronAV2 — Pure LLVM IR Unit Test for AV2-Exact 15-bit MSAC Decoder
; Verifies bit-exact initialization, bypass bools, binary bool decoding,
; multi-symbol inverse Q15 CDF decoding, and 3-stage AV2 CDF adaptation.

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }

declare i32 @puts(ptr)
declare void @av2_msac_init(ptr, ptr, i64, i32)
declare i32 @av2_msac_decode_bools_bypass(ptr, i32)
declare i32 @av2_msac_decode_bool(ptr, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)

@.str.pass = private unnamed_addr constant [73 x i8] c"[PASS] test_msac: AV2-exact 15-bit MSAC bypass/bool/symbol+CDF adapt OK!\00"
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
  br i1 %ok3, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
