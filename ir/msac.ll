; IronAV2 — Pure LLVM IR AV2-Exact 15-bit MSAC (Multi-Symbol Arithmetic Coder)
; Bit-exact implementation of the AV2 / AVM v15.0.0 / dav2d MSAC decoder:
;   - 16-bit range rng in [32768, 65536), 64-bit dif window with byte refill
;   - AV2 dav2d_msac_min_prob[7][8] minimum probability floor table
;   - AV2 3-stage configurable CDF adaptation rate (upper bits of cdf[nsyms])
;   - Bypass bools and unary bypass decoding
; 100% pure LLVM 23 IR.

; %Av2Msac = { buf_pos(ptr), buf_end(ptr), dif(i64), rng(i32), cnt(i32), allow_update_cdf(i32) }
%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }

declare i32 @llvm.ctlz.i32(i32, i1)

; Exact AV2 minimum probability table (7 x 8 u16, matching AVM / dav2d_msac_min_prob)
@av2_msac_min_prob = private unnamed_addr constant [7 x [8 x i16]] [
  [8 x i16] [i16 63, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [8 x i16] [i16 47, i16 87, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [8 x i16] [i16 31, i16 63, i16 95, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [8 x i16] [i16 31, i16 55, i16 79, i16 103, i16 -1, i16 -1, i16 -1, i16 -1],
  [8 x i16] [i16 23, i16 47, i16 63, i16 87, i16 111, i16 -1, i16 -1, i16 -1],
  [8 x i16] [i16 23, i16 39, i16 55, i16 79, i16 95, i16 111, i16 -1, i16 -1],
  [8 x i16] [i16 15, i16 31, i16 47, i16 63, i16 79, i16 95, i16 111, i16 -1]
], align 16

; Internal: refill 64-bit dif window from bitstream
define internal void @msac_refill(ptr %s) {
entry:
  %p_pos = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 0
  %p_end = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 1
  %p_dif = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 2
  %p_cnt = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 4

  %pos0 = load ptr, ptr %p_pos, align 8
  %end = load ptr, ptr %p_end, align 8
  %dif0 = load i64, ptr %p_dif, align 8
  %cnt0 = load i32, ptr %p_cnt, align 4
  %c0 = sub i32 40, %cnt0
  br label %loop

loop:
  %pos = phi ptr [ %pos0, %entry ], [ %pos_n, %step ]
  %dif = phi i64 [ %dif0, %entry ], [ %dif_n, %step ]
  %c = phi i32 [ %c0, %entry ], [ %c_n, %step ]
  %at_end = icmp uge ptr %pos, %end
  br i1 %at_end, label %done, label %step

step:
  %b8 = load i8, ptr %pos, align 1
  %b64 = zext i8 %b8 to i64
  %c64 = zext i32 %c to i64
  %sh = shl i64 %b64, %c64
  %dif_n = xor i64 %dif, %sh
  %pos_n = getelementptr inbounds i8, ptr %pos, i64 1
  %c_n = sub i32 %c, 8
  %cont = icmp sge i32 %c_n, 0
  br i1 %cont, label %loop, label %done_step

done_step:
  br label %done

done:
  %pos_f = phi ptr [ %pos, %loop ], [ %pos_n, %done_step ]
  %dif_f = phi i64 [ %dif, %loop ], [ %dif_n, %done_step ]
  %c_f = phi i32 [ %c, %loop ], [ %c_n, %done_step ]
  store ptr %pos_f, ptr %p_pos, align 8
  store i64 %dif_f, ptr %p_dif, align 8
  %cnt_f = sub i32 40, %c_f
  store i32 %cnt_f, ptr %p_cnt, align 4
  ret void
}

; Internal: renormalize rng into [32768, 65536) and shift dif
define internal void @msac_norm(ptr %s, i64 %dif, i32 %rng) {
entry:
  %lz = call i32 @llvm.ctlz.i32(i32 %rng, i1 true)
  %x1 = xor i32 31, %lz
  %d = xor i32 15, %x1
  %p_dif = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 2
  %p_rng = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 3
  %p_cnt = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 4

  %cnt = load i32, ptr %p_cnt, align 4
  %d64 = zext i32 %d to i64
  %dif1 = add i64 %dif, 1
  %dif2 = shl i64 %dif1, %d64
  %dif_new = sub i64 %dif2, 1
  %rng_new = shl i32 %rng, %d
  %cnt_new = sub i32 %cnt, %d

  store i64 %dif_new, ptr %p_dif, align 8
  store i32 %rng_new, ptr %p_rng, align 4
  store i32 %cnt_new, ptr %p_cnt, align 4

  %need_refill = icmp ult i32 %cnt, %d
  br i1 %need_refill, label %do_refill, label %done

do_refill:
  call void @msac_refill(ptr %s)
  br label %done

done:
  ret void
}

; AV2 3-stage configurable CDF adaptation rate:
; rate = (((pc << ((count >> 4) * 3)) >> 14) & 7) + 2
define internal i32 @msac_get_rate(i32 %pc, i32 %count) {
entry:
  %idx = lshr i32 %count, 4
  %sh = mul i32 %idx, 3
  %p1 = shl i32 %pc, %sh
  %p2 = lshr i32 %p1, 14
  %p3 = and i32 %p2, 7
  %rate = add i32 %p3, 2
  ret i32 %rate
}

; ============================================================================
; Public AV2-Exact MSAC API
; ============================================================================

define void @av2_msac_init(ptr %s, ptr %data, i64 %sz, i32 %disable_cdf_update) {
entry:
  %p_pos = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 0
  %p_end = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 1
  %p_dif = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 2
  %p_rng = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 3
  %p_cnt = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 4
  %p_upd = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 5

  %end = getelementptr inbounds i8, ptr %data, i64 %sz
  store ptr %data, ptr %p_pos, align 8
  store ptr %end, ptr %p_end, align 8
  store i64 9223372036854775807, ptr %p_dif, align 8 ; (~0ULL) >> 1
  store i32 32768, ptr %p_rng, align 4               ; 0x8000
  store i32 -15, ptr %p_cnt, align 4
  %allow = icmp eq i32 %disable_cdf_update, 0
  %allow32 = zext i1 %allow to i32
  store i32 %allow32, ptr %p_upd, align 4
  call void @msac_refill(ptr %s)
  ret void
}

; AV2-exact bypass bools decoder (n_bits in 1..32)
define i32 @av2_msac_decode_bools_bypass(ptr %s, i32 %n_bits) {
entry:
  %p_dif = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 2
  %p_rng = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 3
  %p_cnt = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 4

  %cnt0 = load i32, ptr %p_cnt, align 4
  %need = icmp ult i32 %cnt0, %n_bits
  br i1 %need, label %refill, label %run

refill:
  call void @msac_refill(ptr %s)
  br label %run

run:
  %r32 = load i32, ptr %p_rng, align 4
  %r64 = zext i32 %r32 to i64
  %dif0 = load i64, ptr %p_dif, align 8
  %vw0 = shl i64 %r64, 47
  br label %loop

loop:
  %n = phi i32 [ 0, %run ], [ %n_next, %loop ]
  %dif = phi i64 [ %dif0, %run ], [ %dif_next, %loop ]
  %vw = phi i64 [ %vw0, %run ], [ %vw_next, %loop ]
  %ret = phi i32 [ 0, %run ], [ %ret_next, %loop ]

  %ret_shl = shl i32 %ret, 1
  %ge = icmp uge i64 %dif, %vw
  %dif_sub = sub i64 %dif, %vw
  %dif_next = select i1 %ge, i64 %dif_sub, i64 %dif
  %ret_or = or i32 %ret_shl, 1
  %ret_next = select i1 %ge, i32 %ret_shl, i32 %ret_or
  %vw_next = lshr i64 %vw, 1
  %n_next = add i32 %n, 1
  %cont = icmp ult i32 %n_next, %n_bits
  br i1 %cont, label %loop, label %done

done:
  %nb64 = zext i32 %n_bits to i64
  %d1 = add i64 %dif_next, 1
  %d2 = shl i64 %d1, %nb64
  %dif_f = sub i64 %d2, 1
  store i64 %dif_f, ptr %p_dif, align 8
  %cnt1 = load i32, ptr %p_cnt, align 4
  %cnt_f = sub i32 %cnt1, %n_bits
  store i32 %cnt_f, ptr %p_cnt, align 4
  ret i32 %ret_next
}

; AV2-exact single binary decode with probability f (Q15 prob of 1)
define i32 @av2_msac_decode_bool(ptr %s, i32 %f) {
entry:
  %p_dif = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 2
  %p_rng = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 3
  %r = load i32, ptr %p_rng, align 4
  %dif = load i64, ptr %p_dif, align 8

  %f1 = lshr i32 %f, 7
  %f2 = shl i32 %f1, 4
  %p = add i32 %f2, 8
  %r8 = lshr i32 %r, 8
  %rp = mul i32 %r8, %p
  %rp7 = lshr i32 %rp, 7
  %v = shl i32 %rp7, 3

  %v64 = zext i32 %v to i64
  %vw = shl i64 %v64, 48
  %ge = icmp uge i64 %dif, %vw
  %dif_sub = sub i64 %dif, %vw
  %dif_new = select i1 %ge, i64 %dif_sub, i64 %dif
  %rmv = sub i32 %r, %v
  %rng_new = select i1 %ge, i32 %rmv, i32 %v
  call void @msac_norm(ptr %s, i64 %dif_new, i32 %rng_new)
  %bit = select i1 %ge, i32 0, i32 1
  ret i32 %bit
}

; AV2-exact multi-symbol adaptive decode (n_symbols in 1..7, inverse Q15 CDF)
; cdf[0..n_symbols-1] are descending Q15 inverse CDF entries; cdf[n_symbols] is para/count
define i32 @av2_msac_decode_symbol_adapt(ptr %s, ptr %cdf, i32 %n_symbols) {
entry:
  %p_dif = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 2
  %p_rng = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 3
  %p_upd = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 5

  %dif = load i64, ptr %p_dif, align 8
  %rng = load i32, ptr %p_rng, align 4
  %c64 = lshr i64 %dif, 48
  %c = trunc i64 %c64 to i32
  %r = lshr i32 %rng, 8
  %tbl_row = sub i32 %n_symbols, 1
  br label %search

search:
  %val = phi i32 [ 0, %entry ], [ %val_next, %search_cont ]
  %v_prev = phi i32 [ %rng, %entry ], [ %v_cur, %search_cont ]
  %p_cdf = getelementptr inbounds i16, ptr %cdf, i32 %val
  %cdf16 = load i16, ptr %p_cdf, align 2
  %cdf32 = zext i16 %cdf16 to i32
  %p_mp = getelementptr inbounds [7 x [8 x i16]], ptr @av2_msac_min_prob, i32 0, i32 %tbl_row, i32 %val
  %mp16 = load i16, ptr %p_mp, align 2
  %mp32 = zext i16 %mp16 to i32

  %cdf_or = or i32 %cdf32, 127
  %p_raw = sub i32 %cdf_or, %mp32
  %p_pos = icmp sgt i32 %p_raw, 0
  %p = select i1 %p_pos, i32 %p_raw, i32 0
  %rp = mul i32 %r, %p
  %rp10 = lshr i32 %rp, 10
  %v_cur = shl i32 %rp10, 3

  %keep = icmp ult i32 %c, %v_cur
  br i1 %keep, label %search_cont, label %matched

search_cont:
  %val_next = add i32 %val, 1
  br label %search

matched:
  %v64 = zext i32 %v_cur to i64
  %v_sh = shl i64 %v64, 48
  %dif_new = sub i64 %dif, %v_sh
  %rng_new = sub i32 %v_prev, %v_cur
  call void @msac_norm(ptr %s, i64 %dif_new, i32 %rng_new)

  %allow = load i32, ptr %p_upd, align 4
  %do_upd = icmp ne i32 %allow, 0
  br i1 %do_upd, label %adapt, label %done

adapt:
  %p_pc = getelementptr inbounds i16, ptr %cdf, i32 %n_symbols
  %pc16 = load i16, ptr %p_pc, align 2
  %pc = zext i16 %pc16 to i32
  %count = and i32 %pc, 255
  %base_rate = call i32 @msac_get_rate(i32 %pc, i32 %count)
  %gt2 = icmp ugt i32 %n_symbols, 2
  %bonus = zext i1 %gt2 to i32
  %rate = add i32 %base_rate, %bonus
  br label %upd_loop

upd_loop:
  %i = phi i32 [ 0, %adapt ], [ %i_next, %upd_loop ]
  %pi = getelementptr inbounds i16, ptr %cdf, i32 %i
  %cur16 = load i16, ptr %pi, align 2
  %cur = zext i16 %cur16 to i32
  %lt_val = icmp ult i32 %i, %val
  %d_up = sub i32 32768, %cur
  %s_up = lshr i32 %d_up, %rate
  %v_up = add i32 %cur, %s_up
  %s_dn = lshr i32 %cur, %rate
  %v_dn = sub i32 %cur, %s_dn
  %v_new = select i1 %lt_val, i32 %v_up, i32 %v_dn
  %v_new16 = trunc i32 %v_new to i16
  store i16 %v_new16, ptr %pi, align 2
  %i_next = add i32 %i, 1
  %ucont = icmp ult i32 %i_next, %n_symbols
  br i1 %ucont, label %upd_loop, label %upd_cnt

upd_cnt:
  %lt32 = icmp ult i32 %count, 32
  %inc = zext i1 %lt32 to i32
  %pc_new = add i32 %pc, %inc
  %pc_new16 = trunc i32 %pc_new to i16
  store i16 %pc_new16, ptr %p_pc, align 2
  br label %done

done:
  ret i32 %val
}
