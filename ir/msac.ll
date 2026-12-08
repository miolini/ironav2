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

; Exact AV2 minimum probability table (15 x 16 u16; rows 0..6 exact AVM / dav2d_msac_min_prob, rows 7..14 extended up to 16-ary)
@av2_msac_min_prob = private unnamed_addr constant [15 x [16 x i16]] [
  [16 x i16] [i16 63, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 47, i16 87, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 31, i16 63, i16 95, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 31, i16 55, i16 79, i16 103, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 23, i16 47, i16 63, i16 87, i16 111, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 23, i16 39, i16 55, i16 79, i16 95, i16 111, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 15, i16 31, i16 47, i16 63, i16 79, i16 95, i16 111, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 15, i16 27, i16 39, i16 55, i16 71, i16 83, i16 95, i16 111, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 15, i16 23, i16 35, i16 47, i16 63, i16 75, i16 87, i16 99, i16 111, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 11, i16 23, i16 35, i16 47, i16 55, i16 67, i16 79, i16 91, i16 103, i16 115, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 11, i16 19, i16 31, i16 39, i16 51, i16 63, i16 71, i16 83, i16 95, i16 103, i16 115, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 11, i16 19, i16 27, i16 39, i16 47, i16 55, i16 67, i16 75, i16 87, i16 95, i16 107, i16 115, i16 -1, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 7,  i16 15, i16 27, i16 35, i16 43, i16 55, i16 63, i16 71, i16 79, i16 91, i16 99, i16 107, i16 119, i16 -1, i16 -1, i16 -1],
  [16 x i16] [i16 7,  i16 15, i16 23, i16 31, i16 39, i16 47, i16 59, i16 67, i16 75, i16 83, i16 91, i16 103, i16 111, i16 119, i16 -1, i16 -1],
  [16 x i16] [i16 7,  i16 15, i16 23, i16 31, i16 39, i16 47, i16 55, i16 63, i16 71, i16 79, i16 87, i16 95, i16 103, i16 111, i16 119, i16 -1]
], align 16

; Internal: refill 64-bit dif window from bitstream
define internal void @msac_refill(ptr %s) {
entry:
  %p_pos = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 0
  %p_end = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 1
  %p_dif = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 2
  %p_cnt = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 4

  %pos0 = load ptr, ptr %p_pos, align 4
  %end = load ptr, ptr %p_end, align 4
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
  store ptr %pos_f, ptr %p_pos, align 4
  store i64 %dif_f, ptr %p_dif, align 8
  %cnt_f = sub i32 40, %c_f
  store i32 %cnt_f, ptr %p_cnt, align 4
  ret void
}

; Internal: renormalize rng into [32768, 65536) and shift dif
define internal void @msac_norm(ptr %s, i64 %dif, i32 %rng) alwaysinline {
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
define internal i32 @msac_get_rate(i32 %pc, i32 %count) alwaysinline {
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
  store ptr %data, ptr %p_pos, align 4
  store ptr %end, ptr %p_end, align 4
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
  %is_bin = icmp eq i32 %n_symbols, 1
  br i1 %is_bin, label %bin_fast, label %chk_4ary

chk_4ary:
  %is_4ary = icmp eq i32 %n_symbols, 3
  br i1 %is_4ary, label %fast4, label %multi_init

fast4:
  ; Branchless 4-ary NEON SIMD MSAC (matches dav2d_msac_decode_symbol_adapt4 bit-for-bit!)
  %f4_raw = load <4 x i16>, ptr %cdf, align 2
  %f4_c32 = zext <4 x i16> %f4_raw to <4 x i32>
  %f4_or  = or <4 x i32> %f4_c32, splat (i32 127)
  %f4_pr  = sub <4 x i32> %f4_or, <i32 31, i32 63, i32 95, i32 65535>
  %f4_ppos = icmp sgt <4 x i32> %f4_pr, zeroinitializer
  %f4_p   = select <4 x i1> %f4_ppos, <4 x i32> %f4_pr, <4 x i32> zeroinitializer
  %f4_rv0 = insertelement <4 x i32> poison, i32 %r, i32 0
  %f4_rv  = shufflevector <4 x i32> %f4_rv0, <4 x i32> poison, <4 x i32> zeroinitializer
  %f4_rp  = mul <4 x i32> %f4_rv, %f4_p
  %f4_r10 = lshr <4 x i32> %f4_rp, splat (i32 10)
  %f4_v   = shl <4 x i32> %f4_r10, splat (i32 3)
  %f4_v0  = extractelement <4 x i32> %f4_v, i32 0
  %f4_v1  = extractelement <4 x i32> %f4_v, i32 1
  %f4_v2  = extractelement <4 x i32> %f4_v, i32 2
  %f4_lt0 = icmp ult i32 %c, %f4_v0
  %f4_lt1 = icmp ult i32 %c, %f4_v1
  %f4_lt2 = icmp ult i32 %c, %f4_v2
  ; Guaranteed monotone: v0 >= v1 >= v2 >= 0
  %f4_g1 = and i1 %f4_lt0, %f4_lt1
  %f4_g2 = and i1 %f4_g1, %f4_lt2
  %f4_b0 = zext i1 %f4_lt0 to i32
  %f4_b1 = zext i1 %f4_g1 to i32
  %f4_b2 = zext i1 %f4_g2 to i32
  %f4_val0 = add i32 %f4_b0, %f4_b1
  %f4_val  = add i32 %f4_val0, %f4_b2
  %f4_vp1 = select i1 %f4_lt0, i32 %f4_v0, i32 %rng
  %f4_vp2 = select i1 %f4_g1,  i32 %f4_v1, i32 %f4_vp1
  %f4_vp  = select i1 %f4_g2,  i32 %f4_v2, i32 %f4_vp2
  %f4_vc1 = select i1 %f4_lt0, i32 %f4_v1, i32 %f4_v0
  %f4_vc2 = select i1 %f4_g1,  i32 %f4_v2, i32 %f4_vc1
  %f4_vc  = select i1 %f4_g2,  i32 0,      i32 %f4_vc2
  %f4_v64 = zext i32 %f4_vc to i64
  %f4_vsh = shl i64 %f4_v64, 48
  %f4_dif = sub i64 %dif, %f4_vsh
  %f4_rng = sub i32 %f4_vp, %f4_vc
  call void @msac_norm(ptr %s, i64 %f4_dif, i32 %f4_rng)
  %f4_allow = load i32, ptr %p_upd, align 4
  %f4_du = icmp ne i32 %f4_allow, 0
  br i1 %f4_du, label %fast4_adapt, label %fast4_done
fast4_adapt:
  %f4_pc = extractelement <4 x i32> %f4_c32, i32 3
  %f4_cnt = and i32 %f4_pc, 255
  %f4_brate = call i32 @msac_get_rate(i32 %f4_pc, i32 %f4_cnt)
  %f4_rate = add i32 %f4_brate, 1 ; n_symbols == 3 > 2 -> bonus = 1
  %f4_rt0 = insertelement <4 x i32> poison, i32 %f4_rate, i32 0
  %f4_rtv = shufflevector <4 x i32> %f4_rt0, <4 x i32> poison, <4 x i32> zeroinitializer
  %f4_vl0 = insertelement <4 x i32> poison, i32 %f4_val, i32 0
  %f4_vlv = shufflevector <4 x i32> %f4_vl0, <4 x i32> poison, <4 x i32> zeroinitializer
  %f4_ltv = icmp ult <4 x i32> <i32 0, i32 1, i32 2, i32 3>, %f4_vlv
  %f4_dup = sub <4 x i32> splat (i32 32768), %f4_c32
  %f4_sup = lshr <4 x i32> %f4_dup, %f4_rtv
  %f4_vup = add <4 x i32> %f4_c32, %f4_sup
  %f4_sdn = lshr <4 x i32> %f4_c32, %f4_rtv
  %f4_vdn = sub <4 x i32> %f4_c32, %f4_sdn
  %f4_vnew = select <4 x i1> %f4_ltv, <4 x i32> %f4_vup, <4 x i32> %f4_vdn
  %f4_lt32 = icmp ult i32 %f4_cnt, 32
  %f4_inc = zext i1 %f4_lt32 to i32
  %f4_pcn = add i32 %f4_pc, %f4_inc
  %f4_fin32 = insertelement <4 x i32> %f4_vnew, i32 %f4_pcn, i32 3
  %f4_fin16 = trunc <4 x i32> %f4_fin32 to <4 x i16>
  store <4 x i16> %f4_fin16, ptr %cdf, align 2
  br label %fast4_done
fast4_done:
  ret i32 %f4_val

bin_fast:
  %b_cdf16 = load i16, ptr %cdf, align 2
  %b_cdf32 = zext i16 %b_cdf16 to i32
  %b_or = or i32 %b_cdf32, 127
  %b_p = sub i32 %b_or, 63
  %b_rp = mul i32 %r, %b_p
  %b_rp10 = lshr i32 %b_rp, 10
  %b_v = shl i32 %b_rp10, 3
  %b_is1 = icmp ult i32 %c, %b_v
  %b_val = zext i1 %b_is1 to i32
  %b_vcur = select i1 %b_is1, i32 0, i32 %b_v
  %b_vprev = select i1 %b_is1, i32 %b_v, i32 %rng
  %b_v64 = zext i32 %b_vcur to i64
  %b_vsh = shl i64 %b_v64, 48
  %b_dif = sub i64 %dif, %b_vsh
  %b_rng = sub i32 %b_vprev, %b_vcur
  call void @msac_norm(ptr %s, i64 %b_dif, i32 %b_rng)
  %b_allow = load i32, ptr %p_upd, align 4
  %b_du = icmp ne i32 %b_allow, 0
  br i1 %b_du, label %bin_adapt, label %bin_done
bin_adapt:
  %b_ppc = getelementptr inbounds i16, ptr %cdf, i32 1
  %b_pc16 = load i16, ptr %b_ppc, align 2
  %b_pc = zext i16 %b_pc16 to i32
  %b_cnt = and i32 %b_pc, 255
  %b_rate = call i32 @msac_get_rate(i32 %b_pc, i32 %b_cnt)
  %b_dup = sub i32 32768, %b_cdf32
  %b_sup = lshr i32 %b_dup, %b_rate
  %b_vup = add i32 %b_cdf32, %b_sup
  %b_sdn = lshr i32 %b_cdf32, %b_rate
  %b_vdn = sub i32 %b_cdf32, %b_sdn
  %b_vnew = select i1 %b_is1, i32 %b_vup, i32 %b_vdn
  %b_vnew16 = trunc i32 %b_vnew to i16
  store i16 %b_vnew16, ptr %cdf, align 2
  %b_lt32 = icmp ult i32 %b_cnt, 32
  %b_inc = zext i1 %b_lt32 to i32
  %b_pcn = add i32 %b_pc, %b_inc
  %b_pcn16 = trunc i32 %b_pcn to i16
  store i16 %b_pcn16, ptr %b_ppc, align 2
  br label %bin_done
bin_done:
  ret i32 %b_val

multi_init:
  %tbl_row = sub i32 %n_symbols, 1
  br label %search

search:
  %val = phi i32 [ 0, %multi_init ], [ %val_next, %search_cont ]
  %v_prev = phi i32 [ %rng, %multi_init ], [ %v_cur, %search_cont ]
  %p_cdf = getelementptr inbounds i16, ptr %cdf, i32 %val
  %cdf16 = load i16, ptr %p_cdf, align 2
  %cdf32 = zext i16 %cdf16 to i32
  %p_mp = getelementptr inbounds [15 x [16 x i16]], ptr @av2_msac_min_prob, i32 0, i32 %tbl_row, i32 %val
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

; ============================================================================
; AV2-Exact 15-bit MSAC Encoder (Daala / AVM od_ec_enc paired bit-exact with
; av2_msac_decode_symbol_adapt / dav2d_msac_decode_symbol_adapt_c)
; %Av2MsacEnc = { low(i64), rng(i32), cnt(i32), buf(ptr), pos(i64), cap(i64), allow_upd(i32) }
; ============================================================================

%Av2MsacEnc = type { i64, i32, i32, ptr, i64, i64, i32 }

define internal void @msac_enc_carry_byte(ptr %e, i32 %byte_with_carry) {
entry:
  %p_buf = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 3
  %p_pos = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 4
  %p_cap = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 5
  %buf = load ptr, ptr %p_buf, align 8
  %pos = load i64, ptr %p_pos, align 8
  %cap = load i64, ptr %p_cap, align 8

  %carry = icmp sge i32 %byte_with_carry, 256
  br i1 %carry, label %prop_carry, label %store_b

prop_carry:
  ; Propagate carry backward through previous 0xFF bytes in buf[0..pos-1]
  %has_prev = icmp ugt i64 %pos, 0
  br i1 %has_prev, label %prop_loop, label %store_b

prop_loop:
  %idx = phi i64 [ %pos, %prop_carry ], [ %idx_m1, %prop_cont ]
  %idx_m1 = sub i64 %idx, 1
  %pp = getelementptr inbounds i8, ptr %buf, i64 %idx_m1
  %pv = load i8, ptr %pp, align 1
  %pv_inc = add i8 %pv, 1
  store i8 %pv_inc, ptr %pp, align 1
  %was_ff = icmp eq i8 %pv, -1
  %can_more = icmp ugt i64 %idx_m1, 0
  %keep = and i1 %was_ff, %can_more
  br i1 %keep, label %prop_cont, label %store_b

prop_cont:
  br label %prop_loop

store_b:
  %ok = icmp ult i64 %pos, %cap
  br i1 %ok, label %do_store, label %done

do_store:
  %b8 = trunc i32 %byte_with_carry to i8
  %pd = getelementptr inbounds i8, ptr %buf, i64 %pos
  store i8 %b8, ptr %pd, align 1
  %pos_n = add i64 %pos, 1
  store i64 %pos_n, ptr %p_pos, align 8
  br label %done

done:
  ret void
}

define internal void @msac_enc_norm(ptr %e, i64 %low0, i32 %rng0) alwaysinline {
entry:
  %lz = call i32 @llvm.ctlz.i32(i32 %rng0, i1 true)
  %x1 = xor i32 31, %lz
  %d = xor i32 15, %x1
  %p_low = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 1
  %p_cnt = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 2
  %cnt0 = load i32, ptr %p_cnt, align 4
  %c0 = add i32 %cnt0, %d
  %rng_new = shl i32 %rng0, %d
  store i32 %rng_new, ptr %p_rng, align 4

  %ge0 = icmp sge i32 %c0, 0
  br i1 %ge0, label %emit_bytes, label %no_emit

no_emit:
  %d64 = zext i32 %d to i64
  %low_sh = shl i64 %low0, %d64
  store i64 %low_sh, ptr %p_low, align 8
  store i32 %c0, ptr %p_cnt, align 4
  ret void

emit_bytes:
  ; First byte sits at bit (16 - (d - c0)) = (16 + c0 - d), then shift remaining c0 bits
  %s1 = sub i32 %d, %c0
  %s1_64 = zext i32 %s1 to i64
  %low1 = shl i64 %low0, %s1_64
  %b1_64 = lshr i64 %low1, 16
  %b1 = trunc i64 %b1_64 to i32
  call void @msac_enc_carry_byte(ptr %e, i32 %b1)
  %low1_m = and i64 %low1, 65535
  %c1 = sub i32 %c0, 8
  %ge8 = icmp sge i32 %c1, 0
  br i1 %ge8, label %emit_second, label %finish_sh

emit_second:
  %low2 = shl i64 %low1_m, 8
  %b2_64 = lshr i64 %low2, 16
  %b2 = trunc i64 %b2_64 to i32
  call void @msac_enc_carry_byte(ptr %e, i32 %b2)
  %low2_m = and i64 %low2, 65535
  %c2 = sub i32 %c1, 8
  br label %finish_sh

finish_sh:
  %low_rem = phi i64 [ %low1_m, %emit_bytes ], [ %low2_m, %emit_second ]
  %c_rem = phi i32 [ %c1, %emit_bytes ], [ %c2, %emit_second ]
  %rem_sh = add i32 %c_rem, 8
  %rem_sh64 = zext i32 %rem_sh to i64
  %low_final = shl i64 %low_rem, %rem_sh64
  store i64 %low_final, ptr %p_low, align 8
  store i32 %c_rem, ptr %p_cnt, align 4
  ret void
}

define void @av2_msac_enc_init(ptr %e, ptr %buf, i64 %cap, i32 %disable_cdf_update) {
entry:
  %p_low = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 1
  %p_cnt = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 2
  %p_buf = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 3
  %p_pos = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 4
  %p_cap = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 5
  %p_upd = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 6

  store i64 0, ptr %p_low, align 8
  store i32 32768, ptr %p_rng, align 4
  store i32 -9, ptr %p_cnt, align 4
  store ptr %buf, ptr %p_buf, align 8
  store i64 0, ptr %p_pos, align 8
  store i64 %cap, ptr %p_cap, align 8
  %allow = icmp eq i32 %disable_cdf_update, 0
  %allow32 = zext i1 %allow to i32
  store i32 %allow32, ptr %p_upd, align 4
  ret void
}

define internal i32 @msac_calc_v(i32 %rng, ptr %cdf, i32 %n_symbols, i32 %idx) alwaysinline {
entry:
  %is_end = icmp uge i32 %idx, %n_symbols
  br i1 %is_end, label %ret_zero, label %calc

ret_zero:
  ret i32 0

calc:
  %r = lshr i32 %rng, 8
  %tbl_row = sub i32 %n_symbols, 1
  %p_cdf = getelementptr inbounds i16, ptr %cdf, i32 %idx
  %cdf16 = load i16, ptr %p_cdf, align 2
  %cdf32 = zext i16 %cdf16 to i32
  %p_mp = getelementptr inbounds [15 x [16 x i16]], ptr @av2_msac_min_prob, i32 0, i32 %tbl_row, i32 %idx
  %mp16 = load i16, ptr %p_mp, align 2
  %mp32 = zext i16 %mp16 to i32
  %cdf_or = or i32 %cdf32, 127
  %p_raw = sub i32 %cdf_or, %mp32
  %p_pos = icmp sgt i32 %p_raw, 0
  %p = select i1 %p_pos, i32 %p_raw, i32 0
  %rp = mul i32 %r, %p
  %rp10 = lshr i32 %rp, 10
  %v = shl i32 %rp10, 3
  ret i32 %v
}

define void @av2_msac_encode_symbol_adapt(ptr %e, i32 %val, ptr %cdf, i32 %n_symbols) {
entry:
  %p_low = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 1
  %p_upd = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 6
  %low = load i64, ptr %p_low, align 8
  %rng = load i32, ptr %p_rng, align 4

  %v = call i32 @msac_calc_v(i32 %rng, ptr %cdf, i32 %n_symbols, i32 %val)
  %is_z = icmp eq i32 %val, 0
  br i1 %is_z, label %u_is_rng, label %u_calc

u_is_rng:
  br label %have_u

u_calc:
  %vm1 = sub i32 %val, 1
  %u_v = call i32 @msac_calc_v(i32 %rng, ptr %cdf, i32 %n_symbols, i32 %vm1)
  br label %have_u

have_u:
  %u = phi i32 [ %rng, %u_is_rng ], [ %u_v, %u_calc ]
  %delta = sub i32 %rng, %u
  %delta64 = zext i32 %delta to i64
  %low_new = add i64 %low, %delta64
  %rng_new = sub i32 %u, %v
  call void @msac_enc_norm(ptr %e, i64 %low_new, i32 %rng_new)

  ; Identical AV2 3-stage CDF adaptation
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
  ret void
}

define i64 @av2_msac_enc_finish(ptr %e) {
entry:
  %p_low = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 0
  %p_cnt = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 2
  %p_pos = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 4

  %low0 = load i64, ptr %p_low, align 8
  %cnt0 = load i32, ptr %p_cnt, align 4
  ; Shift out remaining bits (add 0x7FFF to place final value strictly inside [low, low+rng))
  %low_r = add i64 %low0, 32767
  %rem = sub i32 8, %cnt0
  %rem64 = zext i32 %rem to i64
  %low_sh = shl i64 %low_r, %rem64
  ; Emit 3 bytes (bits 23..16, 15..8, 7..0)
  %b0_64 = lshr i64 %low_sh, 24
  %b0 = trunc i64 %b0_64 to i32
  call void @msac_enc_carry_byte(ptr %e, i32 %b0)
  %b1_64 = lshr i64 %low_sh, 16
  %b1_m = and i64 %b1_64, 255
  %b1 = trunc i64 %b1_m to i32
  call void @msac_enc_carry_byte(ptr %e, i32 %b1)
  %b2_64 = lshr i64 %low_sh, 8
  %b2_m = and i64 %b2_64, 255
  %b2 = trunc i64 %b2_m to i32
  call void @msac_enc_carry_byte(ptr %e, i32 %b2)

  %pos = load i64, ptr %p_pos, align 8
  ret i64 %pos
}

; ============================================================================
; AV2-Exact MSAC Equiprobable Bool, Fixed-Prob Bool, and Non-Symmetric ns(n)
; Matches dav2d_msac_decode_bool_equi / dav2d_msac_decode_bool / Spec 4.10.7
; ============================================================================

define i32 @av2_msac_decode_bool_equi(ptr %s) {
entry:
  %p_dif = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 2
  %p_rng = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 3
  %r = load i32, ptr %p_rng, align 4
  %dif = load i64, ptr %p_dif, align 8

  %r_hi = and i32 %r, 65280
  %v = lshr i32 %r_hi, 1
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

define void @av2_msac_encode_bool_equi(ptr %e, i32 %bit) {
entry:
  %p_low = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 1
  %low = load i64, ptr %p_low, align 8
  %r = load i32, ptr %p_rng, align 4

  %r_hi = and i32 %r, 65280
  %v = lshr i32 %r_hi, 1
  %rmv = sub i32 %r, %v
  %is0 = icmp eq i32 %bit, 0
  %delta = select i1 %is0, i32 0, i32 %rmv
  %delta64 = zext i32 %delta to i64
  %low_new = add i64 %low, %delta64
  %rng_new = select i1 %is0, i32 %rmv, i32 %v
  call void @msac_enc_norm(ptr %e, i64 %low_new, i32 %rng_new)
  ret void
}

define void @av2_msac_encode_bool(ptr %e, i32 %bit, i32 %f) {
entry:
  %p_low = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 0
  %p_rng = getelementptr inbounds %Av2MsacEnc, ptr %e, i32 0, i32 1
  %low = load i64, ptr %p_low, align 8
  %r = load i32, ptr %p_rng, align 4

  %f1 = lshr i32 %f, 7
  %f2 = shl i32 %f1, 4
  %p = add i32 %f2, 8
  %r8 = lshr i32 %r, 8
  %rp = mul i32 %r8, %p
  %rp7 = lshr i32 %rp, 7
  %v = shl i32 %rp7, 3

  %rmv = sub i32 %r, %v
  %is0 = icmp eq i32 %bit, 0
  %delta = select i1 %is0, i32 0, i32 %rmv
  %delta64 = zext i32 %delta to i64
  %low_new = add i64 %low, %delta64
  %rng_new = select i1 %is0, i32 %rmv, i32 %v
  call void @msac_enc_norm(ptr %e, i64 %low_new, i32 %rng_new)
  ret void
}

define void @av2_msac_encode_ns(ptr %e, i32 %val, i32 %n) {
entry:
  %lt2 = icmp ule i32 %n, 1
  br i1 %lt2, label %done, label %calc

calc:
  %lz = call i32 @llvm.ctlz.i32(i32 %n, i1 true)
  %w = sub i32 32, %lz
  %wm1 = sub i32 %w, 1
  %one_sh = shl i32 1, %w
  %m = sub i32 %one_sh, %n
  %is_short = icmp ult i32 %val, %m
  %val_pm = add i32 %val, %m
  %prefix = select i1 %is_short, i32 %val, i32 0
  %v_long = lshr i32 %val_pm, 1
  %code = select i1 %is_short, i32 %prefix, i32 %v_long
  %has_bits = icmp sgt i32 %wm1, 0
  br i1 %has_bits, label %bit_loop, label %extra_chk

bit_loop:
  %bi = phi i32 [ %wm1, %calc ], [ %bi_m1, %bit_loop ]
  %bi_m1 = sub i32 %bi, 1
  %sh = lshr i32 %code, %bi_m1
  %bit = and i32 %sh, 1
  call void @av2_msac_encode_bool_equi(ptr %e, i32 %bit)
  %cont = icmp sgt i32 %bi_m1, 0
  br i1 %cont, label %bit_loop, label %extra_chk

extra_chk:
  br i1 %is_short, label %done, label %emit_extra

emit_extra:
  %ebit = and i32 %val_pm, 1
  call void @av2_msac_encode_bool_equi(ptr %e, i32 %ebit)
  br label %done

done:
  ret void
}

define i32 @av2_msac_decode_ns(ptr %s, i32 %n) {
entry:
  %lt2 = icmp ule i32 %n, 1
  br i1 %lt2, label %ret0, label %calc

ret0:
  ret i32 0

calc:
  %lz = call i32 @llvm.ctlz.i32(i32 %n, i1 true)
  %w = sub i32 32, %lz
  %wm1 = sub i32 %w, 1
  %one_sh = shl i32 1, %w
  %m = sub i32 %one_sh, %n
  %has_bits = icmp sgt i32 %wm1, 0
  br i1 %has_bits, label %bit_loop, label %check_m

bit_loop:
  %bi = phi i32 [ 0, %calc ], [ %bi_n, %bit_loop ]
  %acc = phi i32 [ 0, %calc ], [ %acc_n, %bit_loop ]
  %bit = call i32 @av2_msac_decode_bool_equi(ptr %s)
  %acc_sh = shl i32 %acc, 1
  %acc_n = or i32 %acc_sh, %bit
  %bi_n = add i32 %bi, 1
  %cont = icmp slt i32 %bi_n, %wm1
  br i1 %cont, label %bit_loop, label %check_m

check_m:
  %v = phi i32 [ 0, %calc ], [ %acc_n, %bit_loop ]
  %is_short = icmp ult i32 %v, %m
  br i1 %is_short, label %ret_short, label %read_extra

ret_short:
  ret i32 %v

read_extra:
  %ebit = call i32 @av2_msac_decode_bool_equi(ptr %s)
  %v2 = shl i32 %v, 1
  %v2_m = sub i32 %v2, %m
  %res = add i32 %v2_m, %ebit
  ret i32 %res
}
