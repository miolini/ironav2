; IronAV2 — Pure LLVM IR AV2 Multi-Symbol Arithmetic Entropy Coder
; Implements 15-bit CDF multi-symbol range coding (EcEnc / EcDec),
; adaptive CDF updates, boolean coding, and literal coding.
; 100% pure LLVM 23 IR.

; Encoder state: { low(i64), rng(i32), buf(ptr), pos(i64), cap(i64), cache(i32), ff_cnt(i64), started(i32) }
%Av2EcEnc = type { i64, i32, ptr, i64, i64, i32, i64, i32 }

; Decoder state: { code(i32), rng(i32), buf(ptr), pos(i64), len(i64) }
%Av2EcDec = type { i32, i32, ptr, i64, i64 }

; ============================================================================
; 15-bit CDF Adaptation (AV2 Daala-style multi-symbol CDF update)
; cdf[0..nsyms-1] are increasing u16 cumulative probs with cdf[nsyms-1] == 32768
; cdf[nsyms] holds the adaptation count (0..32).
; ============================================================================

define void @av2_cdf_init_uniform(ptr %cdf, i32 %nsyms) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %loop ]
  %i1 = add i32 %i, 1
  %num = mul i32 %i1, 32768
  %val = udiv i32 %num, %nsyms
  %val16 = trunc i32 %val to i16
  %ptr_i = getelementptr inbounds i16, ptr %cdf, i32 %i
  store i16 %val16, ptr %ptr_i, align 2
  %i_next = add i32 %i, 1
  %cont = icmp slt i32 %i_next, %nsyms
  br i1 %cont, label %loop, label %finish

finish:
  ; Force last entry to exact 32768 and count = 0
  %last = sub i32 %nsyms, 1
  %ptr_last = getelementptr inbounds i16, ptr %cdf, i32 %last
  store i16 -32768, ptr %ptr_last, align 2 ; u16 32768
  %ptr_cnt = getelementptr inbounds i16, ptr %cdf, i32 %nsyms
  store i16 0, ptr %ptr_cnt, align 2
  ret void
}

define void @av2_cdf_update(ptr %cdf, i32 %nsyms, i32 %sym) {
entry:
  %ptr_cnt = getelementptr inbounds i16, ptr %cdf, i32 %nsyms
  %cnt16 = load i16, ptr %ptr_cnt, align 2
  %cnt = zext i16 %cnt16 to i32

  ; rate = 4 + (cnt > 15) + (cnt > 31)
  %gt15 = icmp ugt i32 %cnt, 15
  %gt31 = icmp ugt i32 %cnt, 31
  %r1 = select i1 %gt15, i32 5, i32 4
  %rate = select i1 %gt31, i32 6, i32 %r1

  %limit = sub i32 %nsyms, 1
  %has_loop = icmp sgt i32 %limit, 0
  br i1 %has_loop, label %loop, label %update_cnt

loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %loop_end ]
  %ptr_i = getelementptr inbounds i16, ptr %cdf, i32 %i
  %cur16 = load i16, ptr %ptr_i, align 2
  %cur = zext i16 %cur16 to i32

  %ge_sym = icmp sge i32 %i, %sym
  br i1 %ge_sym, label %move_up, label %move_down

move_up:
  ; cdf[i] += (32768 - cdf[i]) >> rate, clamped <= 32768 - (nsyms - 1 - i) * 4
  %diff_up = sub i32 32768, %cur
  %step_up = lshr i32 %diff_up, %rate
  %cand_up = add i32 %cur, %step_up
  %rem_syms = sub i32 %limit, %i
  %margin_up = shl i32 %rem_syms, 2
  %max_val = sub i32 32768, %margin_up
  %too_high = icmp ugt i32 %cand_up, %max_val
  %new_up = select i1 %too_high, i32 %max_val, i32 %cand_up
  br label %loop_end

move_down:
  ; cdf[i] -= cdf[i] >> rate, clamped >= (i + 1) * 4
  %step_dn = lshr i32 %cur, %rate
  %cand_dn = sub i32 %cur, %step_dn
  %i1 = add i32 %i, 1
  %min_val = shl i32 %i1, 2
  %too_low = icmp ult i32 %cand_dn, %min_val
  %new_dn = select i1 %too_low, i32 %min_val, i32 %cand_dn
  br label %loop_end

loop_end:
  %new_val = phi i32 [ %new_up, %move_up ], [ %new_dn, %move_down ]
  %new16 = trunc i32 %new_val to i16
  store i16 %new16, ptr %ptr_i, align 2
  %i_next = add i32 %i, 1
  %cont = icmp slt i32 %i_next, %limit
  br i1 %cont, label %loop, label %update_cnt

update_cnt:
  %lt32 = icmp ult i32 %cnt, 32
  %cnt_inc = add i32 %cnt, 1
  %cnt_next = select i1 %lt32, i32 %cnt_inc, i32 32
  %cnt_next16 = trunc i32 %cnt_next to i16
  store i16 %cnt_next16, ptr %ptr_cnt, align 2
  ret void
}

; ============================================================================
; Internal helper: emit a byte from encoder
; ============================================================================

define internal void @ec_put_byte(ptr %enc, i8 %b) {
entry:
  %p_buf = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 2
  %buf = load ptr, ptr %p_buf, align 8
  %p_pos = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 3
  %pos = load i64, ptr %p_pos, align 8
  %p_cap = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 4
  %cap = load i64, ptr %p_cap, align 8
  %ok = icmp ult i64 %pos, %cap
  br i1 %ok, label %write, label %done

write:
  %dst = getelementptr inbounds i8, ptr %buf, i64 %pos
  store i8 %b, ptr %dst, align 1
  %next = add i64 %pos, 1
  store i64 %next, ptr %p_pos, align 8
  br label %done

done:
  ret void
}

; Carry-propagating shift-out of top byte of low
define internal void @ec_shift_low(ptr %enc) {
entry:
  %p_low = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 0
  %low = load i64, ptr %p_low, align 8
  %p_cache = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 5
  %cache = load i32, ptr %p_cache, align 4
  %p_ff = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 6
  %ff = load i64, ptr %p_ff, align 8
  %p_started = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 7
  %started = load i32, ptr %p_started, align 4

  ; If low < 0xFF000000 or low >= 0x100000000 -> flush cache + ff_cnt
  %lt_ff = icmp ult i64 %low, 4278190080       ; 0xFF000000
  %ge_carry = icmp uge i64 %low, 4294967296    ; 0x100000000
  %do_flush = or i1 %lt_ff, %ge_carry
  br i1 %do_flush, label %flush, label %inc_ff

inc_ff:
  %ff_inc = add i64 %ff, 1
  store i64 %ff_inc, ptr %p_ff, align 8
  br label %shift

flush:
  %carry64 = lshr i64 %low, 32
  %carry32 = trunc i64 %carry64 to i32
  %is_started = icmp ne i32 %started, 0
  br i1 %is_started, label %emit_cache, label %emit_ffs_check

emit_cache:
  %c_sum = add i32 %cache, %carry32
  %c_byte = trunc i32 %c_sum to i8
  call void @ec_put_byte(ptr %enc, i8 %c_byte)
  br label %emit_ffs_check

emit_ffs_check:
  %has_ffs = icmp ugt i64 %ff, 0
  br i1 %has_ffs, label %emit_ffs, label %update_cache

emit_ffs:
  %ff_i = phi i64 [ %ff, %emit_ffs_check ], [ %ff_next, %emit_ffs ]
  %ff_val = add i32 255, %carry32
  %ff_byte = trunc i32 %ff_val to i8
  call void @ec_put_byte(ptr %enc, i8 %ff_byte)
  %ff_next = sub i64 %ff_i, 1
  %ff_more = icmp ugt i64 %ff_next, 0
  br i1 %ff_more, label %emit_ffs, label %update_cache

update_cache:
  store i64 0, ptr %p_ff, align 8
  %top64 = lshr i64 %low, 24
  %top_masked = and i64 %top64, 255
  %top32 = trunc i64 %top_masked to i32
  store i32 %top32, ptr %p_cache, align 4
  store i32 1, ptr %p_started, align 4
  br label %shift

shift:
  %low_masked = and i64 %low, 16777215         ; 0x00FFFFFF
  %low_shl = shl i64 %low_masked, 8
  store i64 %low_shl, ptr %p_low, align 8
  ret void
}

; ============================================================================
; Public Encoder API
; ============================================================================

define void @av2_ec_enc_init(ptr %enc, ptr %buf, i64 %cap) {
entry:
  %p_low = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 0
  store i64 0, ptr %p_low, align 8
  %p_rng = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 1
  store i32 -1, ptr %p_rng, align 4 ; 0xFFFFFFFF
  %p_buf = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 2
  store ptr %buf, ptr %p_buf, align 8
  %p_pos = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 3
  store i64 0, ptr %p_pos, align 8
  %p_cap = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 4
  store i64 %cap, ptr %p_cap, align 8
  %p_cache = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 5
  store i32 0, ptr %p_cache, align 4
  %p_ff = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 6
  store i64 0, ptr %p_ff, align 8
  %p_started = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 7
  store i32 0, ptr %p_started, align 4
  ret void
}

define void @av2_ec_encode_symbol(ptr %enc, i32 %sym, ptr %cdf, i32 %nsyms, i32 %adapt) {
entry:
  ; fl = (sym == 0 ? 0 : cdf[sym - 1]), fh = cdf[sym]
  %is_zero = icmp eq i32 %sym, 0
  br i1 %is_zero, label %fl_zero, label %fl_load

fl_zero:
  br label %have_fl

fl_load:
  %sym_m1 = sub i32 %sym, 1
  %p_fl = getelementptr inbounds i16, ptr %cdf, i32 %sym_m1
  %fl16 = load i16, ptr %p_fl, align 2
  %fl_loaded = zext i16 %fl16 to i32
  br label %have_fl

have_fl:
  %fl = phi i32 [ 0, %fl_zero ], [ %fl_loaded, %fl_load ]
  %p_fh = getelementptr inbounds i16, ptr %cdf, i32 %sym
  %fh16 = load i16, ptr %p_fh, align 2
  %fh = zext i16 %fh16 to i32

  %p_low = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 0
  %low = load i64, ptr %p_low, align 8
  %p_rng = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 1
  %rng = load i32, ptr %p_rng, align 4

  %r = lshr i32 %rng, 15
  %r64 = zext i32 %r to i64
  %fl64 = zext i32 %fl to i64
  %delta = mul i64 %r64, %fl64
  %low_new = add i64 %low, %delta
  store i64 %low_new, ptr %p_low, align 8

  %span = sub i32 %fh, %fl
  %rng_new = mul i32 %r, %span
  store i32 %rng_new, ptr %p_rng, align 4
  br label %renorm_check

renorm_check:
  %cur_rng = load i32, ptr %p_rng, align 4
  %need_renorm = icmp ult i32 %cur_rng, 16777216 ; 0x01000000
  br i1 %need_renorm, label %renorm_step, label %maybe_adapt

renorm_step:
  call void @ec_shift_low(ptr %enc)
  %rng_shl = shl i32 %cur_rng, 8
  store i32 %rng_shl, ptr %p_rng, align 4
  br label %renorm_check

maybe_adapt:
  %do_adapt = icmp ne i32 %adapt, 0
  br i1 %do_adapt, label %adapt_cdf, label %done

adapt_cdf:
  call void @av2_cdf_update(ptr %cdf, i32 %nsyms, i32 %sym)
  br label %done

done:
  ret void
}

define void @av2_ec_encode_bool(ptr %enc, i32 %bit, i32 %prob15) {
entry:
  %cdf = alloca [3 x i16], align 2
  %p0 = getelementptr inbounds [3 x i16], ptr %cdf, i32 0, i32 0
  %p1 = getelementptr inbounds [3 x i16], ptr %cdf, i32 0, i32 1
  %p2 = getelementptr inbounds [3 x i16], ptr %cdf, i32 0, i32 2
  %pr16 = trunc i32 %prob15 to i16
  store i16 %pr16, ptr %p0, align 2
  store i16 -32768, ptr %p1, align 2
  store i16 0, ptr %p2, align 2
  %b = and i32 %bit, 1
  call void @av2_ec_encode_symbol(ptr %enc, i32 %b, ptr %cdf, i32 2, i32 0)
  ret void
}

define void @av2_ec_encode_literal(ptr %enc, i32 %val, i32 %nbits) {
entry:
  %has = icmp sgt i32 %nbits, 0
  br i1 %has, label %loop.pre, label %done

loop.pre:
  %start = sub i32 %nbits, 1
  br label %loop

loop:
  %i = phi i32 [ %start, %loop.pre ], [ %i_next, %loop ]
  %shifted = lshr i32 %val, %i
  %bit = and i32 %shifted, 1
  call void @av2_ec_encode_bool(ptr %enc, i32 %bit, i32 16384)
  %i_next = sub i32 %i, 1
  %cont = icmp sge i32 %i_next, 0
  br i1 %cont, label %loop, label %done

done:
  ret void
}

define i64 @av2_ec_enc_finish(ptr %enc) {
entry:
  br label %flush_loop

flush_loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %flush_loop ]
  call void @ec_shift_low(ptr %enc)
  %i_next = add i32 %i, 1
  %cont = icmp slt i32 %i_next, 5
  br i1 %cont, label %flush_loop, label %done

done:
  %p_pos = getelementptr inbounds %Av2EcEnc, ptr %enc, i32 0, i32 3
  %pos = load i64, ptr %p_pos, align 8
  ret i64 %pos
}

; ============================================================================
; Public Decoder API
; ============================================================================

define internal i32 @ec_get_byte(ptr %dec) {
entry:
  %p_buf = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 2
  %buf = load ptr, ptr %p_buf, align 8
  %p_pos = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 3
  %pos = load i64, ptr %p_pos, align 8
  %p_len = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 4
  %len = load i64, ptr %p_len, align 8
  %ok = icmp ult i64 %pos, %len
  br i1 %ok, label %read, label %eof

read:
  %src = getelementptr inbounds i8, ptr %buf, i64 %pos
  %b8 = load i8, ptr %src, align 1
  %b32 = zext i8 %b8 to i32
  %next = add i64 %pos, 1
  store i64 %next, ptr %p_pos, align 8
  ret i32 %b32

eof:
  ret i32 0
}

define void @av2_ec_dec_init(ptr %dec, ptr %buf, i64 %len) {
entry:
  %p_buf = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 2
  store ptr %buf, ptr %p_buf, align 8
  %p_pos = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 3
  store i64 0, ptr %p_pos, align 8
  %p_len = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 4
  store i64 %len, ptr %p_len, align 8
  %p_rng = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 1
  store i32 -1, ptr %p_rng, align 4 ; 0xFFFFFFFF

  %b0 = call i32 @ec_get_byte(ptr %dec)
  %b1 = call i32 @ec_get_byte(ptr %dec)
  %b2 = call i32 @ec_get_byte(ptr %dec)
  %b3 = call i32 @ec_get_byte(ptr %dec)
  %c0 = shl i32 %b0, 24
  %c1 = shl i32 %b1, 16
  %c2 = shl i32 %b2, 8
  %c01 = or i32 %c0, %c1
  %c23 = or i32 %c2, %b3
  %code = or i32 %c01, %c23
  %p_code = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 0
  store i32 %code, ptr %p_code, align 4
  ret void
}

define i32 @av2_ec_decode_symbol(ptr %dec, ptr %cdf, i32 %nsyms, i32 %adapt) {
entry:
  %p_code = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 0
  %code = load i32, ptr %p_code, align 4
  %p_rng = getelementptr inbounds %Av2EcDec, ptr %dec, i32 0, i32 1
  %rng = load i32, ptr %p_rng, align 4

  %r = lshr i32 %rng, 15
  %raw_target = udiv i32 %code, %r
  %oob = icmp uge i32 %raw_target, 32768
  %target = select i1 %oob, i32 32767, i32 %raw_target
  br label %search

search:
  %s = phi i32 [ 0, %entry ], [ %s_next, %search_next ]
  %p_fh = getelementptr inbounds i16, ptr %cdf, i32 %s
  %fh16 = load i16, ptr %p_fh, align 2
  %fh = zext i16 %fh16 to i32
  %found = icmp ugt i32 %fh, %target
  %is_last = icmp eq i32 %s, %nsyms
  %stop = or i1 %found, %is_last
  br i1 %stop, label %matched, label %search_next

search_next:
  %s_next = add i32 %s, 1
  br label %search

matched:
  %is_zero = icmp eq i32 %s, 0
  br i1 %is_zero, label %fl_zero, label %fl_load

fl_zero:
  br label %update_state

fl_load:
  %s_m1 = sub i32 %s, 1
  %p_fl = getelementptr inbounds i16, ptr %cdf, i32 %s_m1
  %fl16 = load i16, ptr %p_fl, align 2
  %fl_loaded = zext i16 %fl16 to i32
  br label %update_state

update_state:
  %fl = phi i32 [ 0, %fl_zero ], [ %fl_loaded, %fl_load ]
  %delta = mul i32 %r, %fl
  %code_new = sub i32 %code, %delta
  store i32 %code_new, ptr %p_code, align 4

  %span = sub i32 %fh, %fl
  %rng_new = mul i32 %r, %span
  store i32 %rng_new, ptr %p_rng, align 4
  br label %renorm_check

renorm_check:
  %cur_rng = load i32, ptr %p_rng, align 4
  %need_renorm = icmp ult i32 %cur_rng, 16777216
  br i1 %need_renorm, label %renorm_step, label %maybe_adapt

renorm_step:
  %cur_code = load i32, ptr %p_code, align 4
  %nb = call i32 @ec_get_byte(ptr %dec)
  %code_shl = shl i32 %cur_code, 8
  %code_renorm = or i32 %code_shl, %nb
  store i32 %code_renorm, ptr %p_code, align 4
  %rng_shl = shl i32 %cur_rng, 8
  store i32 %rng_shl, ptr %p_rng, align 4
  br label %renorm_check

maybe_adapt:
  %do_adapt = icmp ne i32 %adapt, 0
  br i1 %do_adapt, label %adapt_cdf, label %done

adapt_cdf:
  call void @av2_cdf_update(ptr %cdf, i32 %nsyms, i32 %s)
  br label %done

done:
  ret i32 %s
}

define i32 @av2_ec_decode_bool(ptr %dec, i32 %prob15) {
entry:
  %cdf = alloca [3 x i16], align 2
  %p0 = getelementptr inbounds [3 x i16], ptr %cdf, i32 0, i32 0
  %p1 = getelementptr inbounds [3 x i16], ptr %cdf, i32 0, i32 1
  %p2 = getelementptr inbounds [3 x i16], ptr %cdf, i32 0, i32 2
  %pr16 = trunc i32 %prob15 to i16
  store i16 %pr16, ptr %p0, align 2
  store i16 -32768, ptr %p1, align 2
  store i16 0, ptr %p2, align 2
  %b = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %cdf, i32 2, i32 0)
  ret i32 %b
}

define i32 @av2_ec_decode_literal(ptr %dec, i32 %nbits) {
entry:
  %has = icmp sgt i32 %nbits, 0
  br i1 %has, label %loop, label %ret_zero

ret_zero:
  ret i32 0

loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %loop ]
  %acc = phi i32 [ 0, %entry ], [ %acc_next, %loop ]
  %bit = call i32 @av2_ec_decode_bool(ptr %dec, i32 16384)
  %shl_acc = shl i32 %acc, 1
  %acc_next = or i32 %shl_acc, %bit
  %i_next = add i32 %i, 1
  %cont = icmp slt i32 %i_next, %nbits
  br i1 %cont, label %loop, label %done

done:
  ret i32 %acc_next
}

; ============================================================================
; AV2 Transform Block (4x4) Diagonal Zigzag Scan + EOB Coefficient Coding
; Scan order: [0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15]
; eob_cdf: 17-symbol adaptive CDF (eob in 0..16), tok_cdf: 4-symbol token CDF
; ============================================================================

@av2_scan_4x4 = private unnamed_addr constant [16 x i32] [
  i32 0, i32 1, i32 4, i32 8,
  i32 5, i32 2, i32 3, i32 6,
  i32 9, i32 12, i32 13, i32 10,
  i32 7, i32 11, i32 14, i32 15
], align 16

define void @av2_ec_encode_txb4x4(ptr %enc, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf) {
entry:
  ; Find eob = 1 + last non-zero scan index (0 if all-zero block)
  br label %find_eob

find_eob:
  %si = phi i32 [ 0, %entry ], [ %si_next, %find_eob ]
  %eob = phi i32 [ 0, %entry ], [ %eob_next, %find_eob ]
  %pscan = getelementptr inbounds [16 x i32], ptr @av2_scan_4x4, i32 0, i32 %si
  %pos = load i32, ptr %pscan, align 4
  %pq = getelementptr inbounds i32, ptr %qcoeff, i32 %pos
  %qv = load i32, ptr %pq, align 4
  %nz = icmp ne i32 %qv, 0
  %si_p1 = add i32 %si, 1
  %eob_next = select i1 %nz, i32 %si_p1, i32 %eob
  %si_next = add i32 %si, 1
  %fcont = icmp slt i32 %si_next, 16
  br i1 %fcont, label %find_eob, label %emit_eob

emit_eob:
  call void @av2_ec_encode_symbol(ptr %enc, i32 %eob_next, ptr %eob_cdf, i32 17, i32 1)
  %has_nz = icmp sgt i32 %eob_next, 0
  br i1 %has_nz, label %code_loop, label %done

code_loop:
  %k = phi i32 [ 0, %emit_eob ], [ %k_next, %code_next ]
  %ps = getelementptr inbounds [16 x i32], ptr @av2_scan_4x4, i32 0, i32 %k
  %cpos = load i32, ptr %ps, align 4
  %pc = getelementptr inbounds i32, ptr %qcoeff, i32 %cpos
  %val = load i32, ptr %pc, align 4
  %is_z = icmp eq i32 %val, 0
  br i1 %is_z, label %c_zero, label %c_nz

c_zero:
  call void @av2_ec_encode_symbol(ptr %enc, i32 0, ptr %tok_cdf, i32 4, i32 1)
  br label %code_next

c_nz:
  %is_neg = icmp slt i32 %val, 0
  %nv = sub i32 0, %val
  %mag = select i1 %is_neg, i32 %nv, i32 %val
  %sign = select i1 %is_neg, i32 1, i32 0
  %is1 = icmp eq i32 %mag, 1
  %is2 = icmp eq i32 %mag, 2
  %t0 = select i1 %is2, i32 2, i32 3
  %tok = select i1 %is1, i32 1, i32 %t0
  call void @av2_ec_encode_symbol(ptr %enc, i32 %tok, ptr %tok_cdf, i32 4, i32 1)
  call void @av2_ec_encode_bool(ptr %enc, i32 %sign, i32 16384)
  %is_esc = icmp eq i32 %tok, 3
  br i1 %is_esc, label %c_esc, label %code_next

c_esc:
  %rem = sub i32 %mag, 3
  call void @av2_ec_encode_literal(ptr %enc, i32 %rem, i32 11)
  br label %code_next

code_next:
  %k_next = add i32 %k, 1
  %k_cont = icmp slt i32 %k_next, %eob_next
  br i1 %k_cont, label %code_loop, label %done

done:
  ret void
}

define void @av2_ec_decode_txb4x4(ptr %dec, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf) {
entry:
  ; Zero-initialize output block
  br label %zero_loop

zero_loop:
  %z = phi i32 [ 0, %entry ], [ %z_next, %zero_loop ]
  %pz = getelementptr inbounds i32, ptr %qcoeff, i32 %z
  store i32 0, ptr %pz, align 4
  %z_next = add i32 %z, 1
  %zcont = icmp slt i32 %z_next, 16
  br i1 %zcont, label %zero_loop, label %read_eob

read_eob:
  %eob = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %eob_cdf, i32 17, i32 1)
  %has_nz = icmp sgt i32 %eob, 0
  br i1 %has_nz, label %dec_loop, label %done

dec_loop:
  %k = phi i32 [ 0, %read_eob ], [ %k_next, %dec_store ]
  %tok = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %tok_cdf, i32 4, i32 1)
  %is_z = icmp eq i32 %tok, 0
  br i1 %is_z, label %dec_store_zero, label %dec_nz

dec_store_zero:
  br label %dec_store

dec_nz:
  %sign = call i32 @av2_ec_decode_bool(ptr %dec, i32 16384)
  %is_esc = icmp eq i32 %tok, 3
  br i1 %is_esc, label %dec_esc, label %dec_apply_sign

dec_esc:
  %rem = call i32 @av2_ec_decode_literal(ptr %dec, i32 11)
  %emag = add i32 %rem, 3
  br label %dec_apply_sign

dec_apply_sign:
  %mag = phi i32 [ %tok, %dec_nz ], [ %emag, %dec_esc ]
  %is_neg = icmp ne i32 %sign, 0
  %nmag = sub i32 0, %mag
  %sval = select i1 %is_neg, i32 %nmag, i32 %mag
  br label %dec_store

dec_store:
  %final_val = phi i32 [ 0, %dec_store_zero ], [ %sval, %dec_apply_sign ]
  %ps = getelementptr inbounds [16 x i32], ptr @av2_scan_4x4, i32 0, i32 %k
  %cpos = load i32, ptr %ps, align 4
  %pc = getelementptr inbounds i32, ptr %qcoeff, i32 %cpos
  store i32 %final_val, ptr %pc, align 4
  %k_next = add i32 %k, 1
  %k_cont = icmp slt i32 %k_next, %eob
  br i1 %k_cont, label %dec_loop, label %done

done:
  ret void
}
