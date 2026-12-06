; IronAV2 — Pure LLVM IR AV2 Level-Map TXB Entropy Coder over 15-bit MSAC
; Implements AV2 Spec Section 5.11.39 coeffs():
;   - txb_skip (adaptive 2-ary CDF)
;   - eob_pt + extra eob_extra equiprobable bits
;   - coeff_base_eob (3-ary: {1, 2, >=3}) at EOB-1
;   - coeff_base (4-ary: {0, 1, 2, >=3}) in reverse diagonal scan
;   - coeff_br (4-ary: {+0, +1, +2, +3} x up to 4 rounds -> levels 3..14)
;   - Exp-Golomb over MSAC equiprobable bits for levels >= 15
;   - Adaptive DC sign context + equiprobable AC signs
; 100% pure LLVM 23 IR.

%Av2TxbCdfs = type {
  [3 x i16], ; 0: txb_skip (n=1, 2 syms)
  [6 x i16], ; 1: eob_pt   (n=4, 5 syms: 0->1, 1->2, 2->3..4, 3->5..8, 4->9..16)
  [4 x i16], ; 2: base_eob (n=2, 3 syms: 0->1, 1->2, 2->=3)
  [5 x i16], ; 3: base     (n=3, 4 syms: 0..3)
  [5 x i16], ; 4: br       (n=3, 4 syms: 0..3)
  [3 x i16]  ; 5: dc_sign  (n=1, 2 syms)
}

@av2_txb_zigzag_4x4 = private unnamed_addr constant [16 x i32] [
  i32 0,  i32 1,  i32 4,  i32 8,
  i32 5,  i32 2,  i32 3,  i32 6,
  i32 9,  i32 12, i32 13, i32 10,
  i32 7,  i32 11, i32 14, i32 15
]

declare i32 @llvm.ctlz.i32(i32, i1)
declare void @llvm.memset.p0.i64(ptr writeonly, i8, i64, i1 immarg)
declare void @av2_msac_encode_symbol_adapt(ptr, i32, ptr, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)
declare void @av2_msac_encode_bool_equi(ptr, i32)
declare i32 @av2_msac_decode_bool_equi(ptr)

; Initialize %Av2TxbCdfs to AV2 descending Q15 inverse CDFs (para=0x4900 -> rate=4)
define void @av2_txb_cdfs_init(ptr %c) {
entry:
  %p0 = getelementptr inbounds %Av2TxbCdfs, ptr %c, i32 0, i32 0
  store [3 x i16] [i16 16384, i16 18688, i16 0], ptr %p0, align 2
  %p1 = getelementptr inbounds %Av2TxbCdfs, ptr %c, i32 0, i32 1
  store [6 x i16] [i16 26214, i16 19660, i16 13107, i16 6553, i16 18688, i16 0], ptr %p1, align 2
  %p2 = getelementptr inbounds %Av2TxbCdfs, ptr %c, i32 0, i32 2
  store [4 x i16] [i16 21845, i16 10922, i16 18688, i16 0], ptr %p2, align 2
  %p3 = getelementptr inbounds %Av2TxbCdfs, ptr %c, i32 0, i32 3
  store [5 x i16] [i16 24576, i16 16384, i16 8192, i16 18688, i16 0], ptr %p3, align 2
  %p4 = getelementptr inbounds %Av2TxbCdfs, ptr %c, i32 0, i32 4
  store [5 x i16] [i16 24576, i16 16384, i16 8192, i16 18688, i16 0], ptr %p4, align 2
  %p5 = getelementptr inbounds %Av2TxbCdfs, ptr %c, i32 0, i32 5
  store [3 x i16] [i16 16384, i16 18688, i16 0], ptr %p5, align 2
  ret void
}

; Exp-Golomb (order 0) over MSAC equiprobable bits for rem >= 0
define internal void @txb_enc_golomb(ptr %enc, i32 %rem) {
entry:
  %x = add i32 %rem, 1
  %lz = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %len = sub i32 31, %lz
  %has_z = icmp sgt i32 %len, 0
  br i1 %has_z, label %z_loop, label %emit_one

z_loop:
  %zi = phi i32 [ 0, %entry ], [ %zi_n, %z_loop ]
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 0)
  %zi_n = add i32 %zi, 1
  %zc = icmp slt i32 %zi_n, %len
  br i1 %zc, label %z_loop, label %emit_one

emit_one:
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 1)
  br i1 %has_z, label %b_loop, label %done

b_loop:
  %bi = phi i32 [ %len, %emit_one ], [ %bi_m1, %b_loop ]
  %bi_m1 = sub i32 %bi, 1
  %sh = lshr i32 %x, %bi_m1
  %bit = and i32 %sh, 1
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %bit)
  %bc = icmp sgt i32 %bi_m1, 0
  br i1 %bc, label %b_loop, label %done

done:
  ret void
}

define internal i32 @txb_dec_golomb(ptr %dec) {
entry:
  br label %z_loop

z_loop:
  %len = phi i32 [ 0, %entry ], [ %len_n, %z_cont ]
  %b = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  %is1 = icmp ne i32 %b, 0
  br i1 %is1, label %got_one, label %z_cont

z_cont:
  %len_n = add i32 %len, 1
  br label %z_loop

got_one:
  %has_b = icmp sgt i32 %len, 0
  br i1 %has_b, label %b_loop, label %finish

b_loop:
  %bi = phi i32 [ 0, %got_one ], [ %bi_n, %b_loop ]
  %acc = phi i32 [ 1, %got_one ], [ %acc_n, %b_loop ]
  %bit = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  %acc_sh = shl i32 %acc, 1
  %acc_n = or i32 %acc_sh, %bit
  %bi_n = add i32 %bi, 1
  %bc = icmp slt i32 %bi_n, %len
  br i1 %bc, label %b_loop, label %finish

finish:
  %x = phi i32 [ 1, %got_one ], [ %acc_n, %b_loop ]
  %rem = sub i32 %x, 1
  ret i32 %rem
}

; Encode a 4x4 quantized transform block using AV2 Level-Map TXB over MSAC
define void @av2_txb_msac_encode_4x4(ptr %enc, ptr %qcoeff, ptr %cdfs) {
entry:
  %levels = alloca [16 x i32], align 16
  %signs = alloca [16 x i32], align 16
  %p_skip = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 0, i32 0
  %p_eob = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 1, i32 0
  %p_beob = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 2, i32 0
  %p_base = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 3, i32 0
  %p_br = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 4, i32 0
  %p_dcs = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 5, i32 0
  br label %scan_l

scan_l:
  %si = phi i32 [ 0, %entry ], [ %si_n, %scan_l ]
  %eob = phi i32 [ 0, %entry ], [ %eob_n, %scan_l ]
  %pz = getelementptr inbounds [16 x i32], ptr @av2_txb_zigzag_4x4, i32 0, i32 %si
  %pos = load i32, ptr %pz, align 4
  %pq = getelementptr inbounds i32, ptr %qcoeff, i32 %pos
  %v = load i32, ptr %pq, align 4
  %neg = icmp slt i32 %v, 0
  %nv = sub i32 0, %v
  %av = select i1 %neg, i32 %nv, i32 %v
  %sg = zext i1 %neg to i32
  %pl = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %si
  %ps = getelementptr inbounds [16 x i32], ptr %signs, i32 0, i32 %si
  store i32 %av, ptr %pl, align 4
  store i32 %sg, ptr %ps, align 4
  %nz = icmp ne i32 %av, 0
  %si_p1 = add i32 %si, 1
  %eob_n = select i1 %nz, i32 %si_p1, i32 %eob
  %si_n = add i32 %si, 1
  %sc = icmp slt i32 %si_n, 16
  br i1 %sc, label %scan_l, label %chk_skip

chk_skip:
  %is_skip = icmp eq i32 %eob_n, 0
  %skip_sym = zext i1 %is_skip to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %skip_sym, ptr %p_skip, i32 1)
  br i1 %is_skip, label %done, label %enc_eob

enc_eob:
  ; Map eob (1..16) -> eob_pt (0..4):
  ;   1->0, 2->1, 3..4->2 (1 extra bit), 5..8->3 (2 extra), 9..16->4 (3 extra)
  %em1 = sub i32 %eob_n, 1
  %is_e0 = icmp eq i32 %em1, 0
  br i1 %is_e0, label %eob_pt0, label %eob_pt_gt0

eob_pt0:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_eob, i32 4)
  br label %enc_base_eob

eob_pt_gt0:
  %elz = call i32 @llvm.ctlz.i32(i32 %em1, i1 true)
  %ebits = sub i32 31, %elz       ; 0 for em1=1, 1 for 2..3, 2 for 4..7, 3 for 8..15
  %ept = add i32 %ebits, 1        ; 1..4
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %ept, ptr %p_eob, i32 4)
  %has_ex = icmp sgt i32 %ebits, 0
  br i1 %has_ex, label %eob_ex_l, label %enc_base_eob

eob_ex_l:
  %exi = phi i32 [ %ebits, %eob_pt_gt0 ], [ %exi_m1, %eob_ex_l ]
  %exi_m1 = sub i32 %exi, 1
  %esh = lshr i32 %em1, %exi_m1
  %eb = and i32 %esh, 1
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %eb)
  %exc = icmp sgt i32 %exi_m1, 0
  br i1 %exc, label %eob_ex_l, label %enc_base_eob

enc_base_eob:
  ; Pass 1: coeff_base_eob at scan index eob-1 (level >= 1 -> sym in {0, 1, 2})
  %pl_eob = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %em1
  %lv_eob = load i32, ptr %pl_eob, align 4
  %be_m1 = sub i32 %lv_eob, 1
  %be_gt2 = icmp sgt i32 %be_m1, 2
  %be_sym = select i1 %be_gt2, i32 2, i32 %be_m1
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %be_sym, ptr %p_beob, i32 2)
  %has_prev = icmp sgt i32 %em1, 0
  br i1 %has_prev, label %base_l, label %br_start

base_l:
  %bi = phi i32 [ %em1, %enc_base_eob ], [ %bi_m1, %base_l ]
  %bi_m1 = sub i32 %bi, 1
  %pl_b = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %bi_m1
  %lv_b = load i32, ptr %pl_b, align 4
  %b_gt3 = icmp sgt i32 %lv_b, 3
  %b_sym = select i1 %b_gt3, i32 3, i32 %lv_b
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %b_sym, ptr %p_base, i32 3)
  %bc = icmp sgt i32 %bi_m1, 0
  br i1 %bc, label %base_l, label %br_start

br_start:
  ; Pass 2: coeff_br (levels >= 3) in reverse scan order eob-1..0 (4 rounds of +0..+3 -> up to 15)
  br label %br_l

br_l:
  %ri = phi i32 [ %em1, %br_start ], [ %ri_m1, %br_next ]
  %pl_r = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %ri
  %lv_r = load i32, ptr %pl_r, align 4
  %need_br = icmp sge i32 %lv_r, 3
  br i1 %need_br, label %br_rounds, label %br_next

br_rounds:
  %rem0 = sub i32 %lv_r, 3
  br label %br_rd

br_rd:
  %rd = phi i32 [ 0, %br_rounds ], [ %rd_n, %br_rd_cont ]
  %rem = phi i32 [ %rem0, %br_rounds ], [ %rem_n, %br_rd_cont ]
  %r_gt3 = icmp sge i32 %rem, 3
  %r_sym = select i1 %r_gt3, i32 3, i32 %rem
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %r_sym, ptr %p_br, i32 3)
  %rem_n = sub i32 %rem, 3
  %rd_n = add i32 %rd, 1
  %more_rd = icmp slt i32 %rd_n, 4
  %keep_rd = and i1 %r_gt3, %more_rd
  br i1 %keep_rd, label %br_rd_cont, label %br_next

br_rd_cont:
  br label %br_rd

br_next:
  %ri_m1 = sub i32 %ri, 1
  %rc = icmp sge i32 %ri_m1, 0
  br i1 %rc, label %br_l, label %sign_gol_start

sign_gol_start:
  ; Pass 3: Signs (adaptive DC sign, equiprobable AC signs) + Exp-Golomb for levels >= 15
  br label %sg_l

sg_l:
  %gi = phi i32 [ 0, %sign_gol_start ], [ %gi_n, %sg_next ]
  %pl_g = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %gi
  %lv_g = load i32, ptr %pl_g, align 4
  %g_nz = icmp ne i32 %lv_g, 0
  br i1 %g_nz, label %sg_sign, label %sg_next

sg_sign:
  %ps_g = getelementptr inbounds [16 x i32], ptr %signs, i32 0, i32 %gi
  %s_g = load i32, ptr %ps_g, align 4
  %is_dc = icmp eq i32 %gi, 0
  br i1 %is_dc, label %sg_dc, label %sg_ac

sg_dc:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %s_g, ptr %p_dcs, i32 1)
  br label %sg_gol_chk

sg_ac:
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %s_g)
  br label %sg_gol_chk

sg_gol_chk:
  %need_gol = icmp sge i32 %lv_g, 15
  br i1 %need_gol, label %sg_gol, label %sg_next

sg_gol:
  %grem = sub i32 %lv_g, 15
  call void @txb_enc_golomb(ptr %enc, i32 %grem)
  br label %sg_next

sg_next:
  %gi_n = add i32 %gi, 1
  %gc = icmp slt i32 %gi_n, %eob_n
  br i1 %gc, label %sg_l, label %done

done:
  ret void
}

; Fast skip-first 4x4 Level-Map TXB decoder: returns 0 on txb_skip (without touching qcoeff), 1 on non-skip
define i32 @av2_txb_msac_decode_4x4_nz(ptr %dec, ptr %qcoeff, ptr %cdfs) {
entry:
  %levels = alloca [16 x i32], align 16
  %p_skip = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 0, i32 0
  %skip = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_skip, i32 1)
  %is_skip = icmp ne i32 %skip, 0
  br i1 %is_skip, label %ret_zero, label %dec_eob

ret_zero:
  ret i32 0

dec_eob:
  %p_eob = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 1, i32 0
  %p_beob = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 2, i32 0
  %p_base = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 3, i32 0
  %p_br = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 4, i32 0
  %p_dcs = getelementptr inbounds %Av2TxbCdfs, ptr %cdfs, i32 0, i32 5, i32 0
  call void @llvm.memset.p0.i64(ptr align 4 %qcoeff, i8 0, i64 64, i1 false)
  %ept = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_eob, i32 4)
  %is_pt0 = icmp eq i32 %ept, 0
  br i1 %is_pt0, label %have_eob, label %dec_eob_ex

dec_eob_ex:
  %ebits = sub i32 %ept, 1
  %has_ex = icmp sgt i32 %ebits, 0
  br i1 %has_ex, label %ex_l, label %have_eob

ex_l:
  %exi = phi i32 [ 0, %dec_eob_ex ], [ %exi_n, %ex_l ]
  %eacc = phi i32 [ 1, %dec_eob_ex ], [ %eacc_n, %ex_l ]
  %eb = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  %eacc_sh = shl i32 %eacc, 1
  %eacc_n = or i32 %eacc_sh, %eb
  %exi_n = add i32 %exi, 1
  %exc = icmp slt i32 %exi_n, %ebits
  br i1 %exc, label %ex_l, label %have_eob

have_eob:
  %em1 = phi i32 [ 0, %dec_eob ], [ 1, %dec_eob_ex ], [ %eacc_n, %ex_l ]
  %eob = add i32 %em1, 1

  ; Pass 1: coeff_base_eob at em1
  %be = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_beob, i32 2)
  %be_lv = add i32 %be, 1
  %pl_eob = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %em1
  store i32 %be_lv, ptr %pl_eob, align 4
  %has_prev = icmp sgt i32 %em1, 0
  br i1 %has_prev, label %base_l, label %br_start

base_l:
  %bi = phi i32 [ %em1, %have_eob ], [ %bi_m1, %base_l ]
  %bi_m1 = sub i32 %bi, 1
  %bsym = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_base, i32 3)
  %pl_b = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %bi_m1
  store i32 %bsym, ptr %pl_b, align 4
  %bc = icmp sgt i32 %bi_m1, 0
  br i1 %bc, label %base_l, label %br_start

br_start:
  br label %br_l

br_l:
  %ri = phi i32 [ %em1, %br_start ], [ %ri_m1, %br_next ]
  %pl_r = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %ri
  %lv_r = load i32, ptr %pl_r, align 4
  %need_br = icmp sge i32 %lv_r, 3
  br i1 %need_br, label %br_rd, label %br_next

br_rd:
  %rd = phi i32 [ 0, %br_l ], [ %rd_n, %br_rd_cont ]
  %cur_lv = phi i32 [ %lv_r, %br_l ], [ %new_lv, %br_rd_cont ]
  %rsym = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_br, i32 3)
  %new_lv = add i32 %cur_lv, %rsym
  store i32 %new_lv, ptr %pl_r, align 4
  %is3 = icmp eq i32 %rsym, 3
  %rd_n = add i32 %rd, 1
  %more = icmp slt i32 %rd_n, 4
  %keep = and i1 %is3, %more
  br i1 %keep, label %br_rd_cont, label %br_next

br_rd_cont:
  br label %br_rd

br_next:
  %ri_m1 = sub i32 %ri, 1
  %rc = icmp sge i32 %ri_m1, 0
  br i1 %rc, label %br_l, label %sg_start

sg_start:
  br label %sg_l

sg_l:
  %gi = phi i32 [ 0, %sg_start ], [ %gi_n, %sg_next ]
  %pl_g = getelementptr inbounds [16 x i32], ptr %levels, i32 0, i32 %gi
  %lv_g = load i32, ptr %pl_g, align 4
  %g_nz = icmp ne i32 %lv_g, 0
  br i1 %g_nz, label %sg_sign, label %sg_next

sg_sign:
  %is_dc = icmp eq i32 %gi, 0
  br i1 %is_dc, label %sg_dc, label %sg_ac

sg_dc:
  %sdc = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dcs, i32 1)
  br label %sg_gol_chk

sg_ac:
  %sac = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  br label %sg_gol_chk

sg_gol_chk:
  %sign = phi i32 [ %sdc, %sg_dc ], [ %sac, %sg_ac ]
  %need_gol = icmp sge i32 %lv_g, 15
  br i1 %need_gol, label %sg_gol, label %sg_store

sg_gol:
  %grem = call i32 @txb_dec_golomb(ptr %dec)
  %lv_full = add i32 %lv_g, %grem
  br label %sg_store

sg_store:
  %mag = phi i32 [ %lv_g, %sg_gol_chk ], [ %lv_full, %sg_gol ]
  %is_neg = icmp ne i32 %sign, 0
  %nmag = sub i32 0, %mag
  %sval = select i1 %is_neg, i32 %nmag, i32 %mag
  %pz = getelementptr inbounds [16 x i32], ptr @av2_txb_zigzag_4x4, i32 0, i32 %gi
  %pos = load i32, ptr %pz, align 4
  %pq = getelementptr inbounds i32, ptr %qcoeff, i32 %pos
  store i32 %sval, ptr %pq, align 4
  br label %sg_next

sg_next:
  %gi_n = add i32 %gi, 1
  %gc = icmp slt i32 %gi_n, %eob
  br i1 %gc, label %sg_l, label %done

done:
  ret i32 1
}

; Backward-compatible void wrapper that always guarantees zeroed qcoeff on skip
define void @av2_txb_msac_decode_4x4(ptr %dec, ptr %qcoeff, ptr %cdfs) {
entry:
  %nz = call i32 @av2_txb_msac_decode_4x4_nz(ptr %dec, ptr %qcoeff, ptr %cdfs)
  %is_z = icmp eq i32 %nz, 0
  br i1 %is_z, label %zero_q, label %ret_ok
zero_q:
  call void @llvm.memset.p0.i64(ptr align 4 %qcoeff, i8 0, i64 64, i1 false)
  br label %ret_ok
ret_ok:
  ret void
}

; ============================================================================
; AV2 Spec Section 5.11.39 Context-Adaptive 2D Neighborhood Level-Map TXB
; Supports unified 8x8 (64 coeffs) and 4x4 (16 coeffs) with:
;   - 6-context coeff_base (ctx 0=DC, ctx 1..5=AC by 2D causal neighbor sum)
;   - 3-context coeff_br   (ctx 0=DC, ctx 1=AC nbr==0, ctx 2=AC nbr>0)
;   - Optional skip_known_nz=1 when caller already signaled has_res=1
; ============================================================================
%Av2Txb8Cdfs = type {
  [3 x i16],       ; 0: txb_skip (n=1, 2 syms)
  [8 x i16],       ; 1: eob_pt   (n=6 for 8x8 / n=4 for 4x4)
  [8 x [4 x i16]], ; 2: base_eob[8] (em1=0, 1..3, 4..15, 16+ x dir r>c vs c>=r)
  [41 x [5 x i16]], ; 3: base_ctx[41] (AV2 41-ctx: DC + r0_lo/hi + c0_lo/hi + int_v_lo/hi + int_h_lo/hi x 5 nbr)
  [11 x [5 x i16]], ; 4: br_ctx[11] (DC=0 + dir r>c (1..5) + c>=r (6..10))
  [3 x i16],       ; 5: dc_sign  (n=1, 2 syms)
  [6 x [3 x i16]]  ; 6: eob_extra_cdf[6] (AV2 MSB eob_extra adaptive CDF)
}

@av2_txb_scan_8x8 = private unnamed_addr constant [64 x i32] [
  i32 0,
  i32 1,  i32 8,
  i32 16, i32 9,  i32 2,
  i32 3,  i32 10, i32 17, i32 24,
  i32 32, i32 25, i32 18, i32 11, i32 4,
  i32 5,  i32 12, i32 19, i32 26, i32 33, i32 40,
  i32 48, i32 41, i32 34, i32 27, i32 20, i32 13, i32 6,
  i32 7,  i32 14, i32 21, i32 28, i32 35, i32 42, i32 49, i32 56,
  i32 57, i32 50, i32 43, i32 36, i32 29, i32 22, i32 15,
  i32 23, i32 30, i32 37, i32 44, i32 51, i32 58,
  i32 59, i32 52, i32 45, i32 38, i32 31,
  i32 39, i32 46, i32 53, i32 60,
  i32 61, i32 54, i32 47,
  i32 55, i32 62,
  i32 63
]

@av2_txb_base_init_5 = private unnamed_addr constant [5 x [5 x i16]] [
  [5 x i16] [i16 4754,  i16 1234,  i16 708,   i16 18688, i16 0], ; nbr_sum=0 (AV2 Default_Coeff_Base_Cdf ctx 15)
  [5 x i16] [i16 14336, i16 4608,  i16 1536,  i16 18688, i16 0], ; nbr_sum=1
  [5 x i16] [i16 20480, i16 8704,  i16 3584,  i16 18688, i16 0], ; nbr_sum=2
  [5 x i16] [i16 25600, i16 13312, i16 6144,  i16 18688, i16 0], ; nbr_sum=3 (AV2 Default_Coeff_Base_Cdf ctx 1)
  [5 x i16] [i16 28672, i16 18432, i16 10240, i16 18688, i16 0]  ; nbr_sum=4 (AV2 Default_Coeff_Base_Cdf ctx 2)
]

define void @av2_txb8_cdfs_init(ptr %c, i32 %is8x8) {
entry:
  %p0 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 0
  store [3 x i16] [i16 16384, i16 18688, i16 0], ptr %p0, align 2
  %p1 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 1
  %b8 = icmp ne i32 %is8x8, 0
  br i1 %b8, label %init_eob8, label %init_eob4
init_eob8:
  store [8 x i16] [i16 28000, i16 23500, i16 18500, i16 13000, i16 7500, i16 3000, i16 18688, i16 0], ptr %p1, align 2
  br label %init_rest
init_eob4:
  store [8 x i16] [i16 26214, i16 19660, i16 13107, i16 6553, i16 18688, i16 0, i16 0, i16 0], ptr %p1, align 2
  br label %init_rest
init_rest:
  %p2_0 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 2, i32 0
  %p2_1 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 2, i32 1
  %p2_2 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 2, i32 2
  %p2_3 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 2, i32 3
  %p2_4 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 2, i32 4
  %p2_5 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 2, i32 5
  %p2_6 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 2, i32 6
  %p2_7 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 2, i32 7
  store [4 x i16] [i16 12288, i16 4096, i16 18688, i16 0], ptr %p2_0, align 2
  store [4 x i16] [i16 6144,  i16 1536, i16 18688, i16 0], ptr %p2_1, align 2
  store [4 x i16] [i16 3072,  i16 768,  i16 18688, i16 0], ptr %p2_2, align 2
  store [4 x i16] [i16 1536,  i16 384,  i16 18688, i16 0], ptr %p2_3, align 2
  store [4 x i16] [i16 12288, i16 4096, i16 18688, i16 0], ptr %p2_4, align 2
  store [4 x i16] [i16 6144,  i16 1536, i16 18688, i16 0], ptr %p2_5, align 2
  store [4 x i16] [i16 3072,  i16 768,  i16 18688, i16 0], ptr %p2_6, align 2
  store [4 x i16] [i16 1536,  i16 384,  i16 18688, i16 0], ptr %p2_7, align 2
  br label %bl
bl:
  %bi = phi i32 [ 0, %init_rest ], [ %bin, %bl ]
  %pb = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 3, i32 %bi
  %bi_m1 = sub i32 %bi, 1
  %bi_r5 = srem i32 %bi_m1, 5
  %is_dc0 = icmp eq i32 %bi, 0
  %tier = select i1 %is_dc0, i32 2, i32 %bi_r5
  %psrc = getelementptr inbounds [5 x [5 x i16]], ptr @av2_txb_base_init_5, i32 0, i32 %tier
  %v_cdf = load [5 x i16], ptr %psrc, align 2
  store [5 x i16] %v_cdf, ptr %pb, align 2
  %bin = add i32 %bi, 1
  %bc = icmp slt i32 %bin, 41
  br i1 %bc, label %bl, label %brl
brl:
  %ri = phi i32 [ 0, %bl ], [ %rin, %brl ]
  %pr = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 4, i32 %ri
  store [5 x i16] [i16 10240, i16 4096, i16 1536, i16 18688, i16 0], ptr %pr, align 2
  %rin = add i32 %ri, 1
  %rc = icmp slt i32 %rin, 11
  br i1 %rc, label %brl, label %init_dc
init_dc:
  %p5 = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 5
  store [3 x i16] [i16 16384, i16 18688, i16 0], ptr %p5, align 2
  br label %exl
exl:
  %exk = phi i32 [ 0, %init_dc ], [ %exkn, %exl ]
  %pex = getelementptr inbounds %Av2Txb8Cdfs, ptr %c, i32 0, i32 6, i32 %exk
  store [3 x i16] [i16 20480, i16 18688, i16 0], ptr %pex, align 2
  %exkn = add i32 %exk, 1
  %exkc = icmp slt i32 %exkn, 6
  br i1 %exkc, label %exl, label %init_done
init_done:
  ret void
}

define internal i32 @txb_grid_idx(i32 %pos, i32 %n, i32 %sh) alwaysinline {
entry:
  %nm1 = sub i32 %n, 1
  %r = lshr i32 %pos, %sh
  %c = and i32 %pos, %nm1
  %r10 = mul i32 %r, 10
  %gi = add i32 %r10, %c
  ret i32 %gi
}

define internal i32 @txb_nbr_sum(ptr %grid, i32 %pos, i32 %n, i32 %sh) alwaysinline {
entry:
  %gi = call i32 @txb_grid_idx(i32 %pos, i32 %n, i32 %sh)
  %i_r  = add i32 %gi, 1
  %i_r2 = add i32 %gi, 2
  %i_d  = add i32 %gi, 10
  %i_dr = add i32 %gi, 11
  %i_d2 = add i32 %gi, 20
  %p_r  = getelementptr inbounds i32, ptr %grid, i32 %i_r
  %p_r2 = getelementptr inbounds i32, ptr %grid, i32 %i_r2
  %p_d  = getelementptr inbounds i32, ptr %grid, i32 %i_d
  %p_dr = getelementptr inbounds i32, ptr %grid, i32 %i_dr
  %p_d2 = getelementptr inbounds i32, ptr %grid, i32 %i_d2
  %v_r  = load i32, ptr %p_r, align 4
  %v_r2 = load i32, ptr %p_r2, align 4
  %v_d  = load i32, ptr %p_d, align 4
  %v_dr = load i32, ptr %p_dr, align 4
  %v_d2 = load i32, ptr %p_d2, align 4
  %s0 = add i32 %v_r, %v_d
  %s1 = add i32 %s0, %v_dr
  %s2 = add i32 %s1, %v_r2
  %s3 = add i32 %s2, %v_d2
  ret i32 %s3
}

define internal void @txb_enc_ctx_core(
    ptr %enc, ptr %qcoeff, ptr %cdfs, ptr %scan, i32 %n, i32 %sh, i32 %cnt, i32 %eob_nsyms, i32 %skip_known_nz) {
entry:
  %levels = alloca [64 x i32], align 16
  %signs  = alloca [64 x i32], align 16
  %grid   = alloca [100 x i32], align 16
  %p_skip = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 0, i32 0
  %p_eob  = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 1, i32 0
  %p_dcs  = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 5, i32 0
  br label %scan_l

scan_l:
  %si = phi i32 [ 0, %entry ], [ %si_n, %scan_l ]
  %eob = phi i32 [ 0, %entry ], [ %eob_n, %scan_l ]
  %pz = getelementptr inbounds i32, ptr %scan, i32 %si
  %pos = load i32, ptr %pz, align 4
  %pq = getelementptr inbounds i32, ptr %qcoeff, i32 %pos
  %v = load i32, ptr %pq, align 4
  %neg = icmp slt i32 %v, 0
  %nv = sub i32 0, %v
  %av = select i1 %neg, i32 %nv, i32 %v
  %sg = zext i1 %neg to i32
  %pl = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %si
  %ps = getelementptr inbounds [64 x i32], ptr %signs, i32 0, i32 %si
  store i32 %av, ptr %pl, align 4
  store i32 %sg, ptr %ps, align 4
  %nz = icmp ne i32 %av, 0
  %si_p1 = add i32 %si, 1
  %eob_n = select i1 %nz, i32 %si_p1, i32 %eob
  %si_n = add i32 %si, 1
  %sc = icmp slt i32 %si_n, %cnt
  br i1 %sc, label %scan_l, label %chk_skip

chk_skip:
  %sk_kn = icmp ne i32 %skip_known_nz, 0
  br i1 %sk_kn, label %enc_eob, label %emit_skip_sym

emit_skip_sym:
  %is_skip = icmp eq i32 %eob_n, 0
  %skip_sym = zext i1 %is_skip to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %skip_sym, ptr %p_skip, i32 1)
  br i1 %is_skip, label %done, label %enc_eob

enc_eob:
  %em1 = sub i32 %eob_n, 1
  %is_e0 = icmp eq i32 %em1, 0
  br i1 %is_e0, label %eob_pt0, label %eob_pt_gt0

eob_pt0:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_eob, i32 %eob_nsyms)
  br label %enc_base_eob

eob_pt_gt0:
  %elz = call i32 @llvm.ctlz.i32(i32 %em1, i1 true)
  %ebits = sub i32 31, %elz
  %ept = add i32 %ebits, 1
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %ept, ptr %p_eob, i32 %eob_nsyms)
  %has_ex = icmp sgt i32 %ebits, 0
  br i1 %has_ex, label %eob_ex_msb, label %enc_base_eob

eob_ex_msb:
  %ex_msb_sh = sub i32 %ebits, 1
  %ex_msb_v = lshr i32 %em1, %ex_msb_sh
  %ex_msb_b = and i32 %ex_msb_v, 1
  %p_ex_cdf = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 6, i32 %ex_msb_sh, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %ex_msb_b, ptr %p_ex_cdf, i32 1)
  %has_ex_rem = icmp sgt i32 %ex_msb_sh, 0
  br i1 %has_ex_rem, label %eob_ex_l, label %enc_base_eob

eob_ex_l:
  %exi = phi i32 [ %ex_msb_sh, %eob_ex_msb ], [ %exi_m1, %eob_ex_l ]
  %exi_m1 = sub i32 %exi, 1
  %esh = lshr i32 %em1, %exi_m1
  %eb = and i32 %esh, 1
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %eb)
  %exc = icmp sgt i32 %exi_m1, 0
  br i1 %exc, label %eob_ex_l, label %enc_base_eob

enc_base_eob:
  call void @llvm.memset.p0.i64(ptr align 16 %grid, i8 0, i64 400, i1 false)
  %pl_eob = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %em1
  %lv_eob = load i32, ptr %pl_eob, align 4
  %be_m1 = sub i32 %lv_eob, 1
  %be_gt2 = icmp sgt i32 %be_m1, 2
  %be_sym = select i1 %be_gt2, i32 2, i32 %be_m1
  %pz_eob = getelementptr inbounds i32, ptr %scan, i32 %em1
  %pos_eob = load i32, ptr %pz_eob, align 4
  %nm1_be = sub i32 %n, 1
  %r_be = lshr i32 %pos_eob, %sh
  %c_be = and i32 %pos_eob, %nm1_be
  %be_dir = icmp sgt i32 %r_be, %c_be
  %be_doff = select i1 %be_dir, i32 4, i32 0
  %be_c_0 = icmp eq i32 %em1, 0
  %be_c_1 = icmp sle i32 %em1, 3
  %be_c_2 = icmp sle i32 %em1, 15
  %be_ctx_a = select i1 %be_c_2, i32 2, i32 3
  %be_ctx_b = select i1 %be_c_1, i32 1, i32 %be_ctx_a
  %be_ctx0 = select i1 %be_c_0, i32 0, i32 %be_ctx_b
  %be_ctx = add i32 %be_ctx0, %be_doff
  %p_beob_c = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 2, i32 %be_ctx, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %be_sym, ptr %p_beob_c, i32 2)
  %be_base = add i32 %be_sym, 1
  %gi_eob = call i32 @txb_grid_idx(i32 %pos_eob, i32 %n, i32 %sh)
  %pg_eob = getelementptr inbounds [100 x i32], ptr %grid, i32 0, i32 %gi_eob
  store i32 %be_base, ptr %pg_eob, align 4
  %has_prev = icmp sgt i32 %em1, 0
  br i1 %has_prev, label %base_l, label %br_start

base_l:
  %bi = phi i32 [ %em1, %enc_base_eob ], [ %bi_m1, %base_l ]
  %bi_m1 = sub i32 %bi, 1
  %pz_b = getelementptr inbounds i32, ptr %scan, i32 %bi_m1
  %pos_b = load i32, ptr %pz_b, align 4
  %is_dc_b = icmp eq i32 %pos_b, 0
  %ns_b = call i32 @txb_nbr_sum(ptr %grid, i32 %pos_b, i32 %n, i32 %sh)
  %ns_p1 = add i32 %ns_b, 1
  %ns_h = lshr i32 %ns_p1, 1
  %ns_gt4 = icmp sgt i32 %ns_h, 4
  %ac_ctx = select i1 %ns_gt4, i32 4, i32 %ns_h
  %nm1_b = sub i32 %n, 1
  %r_b = lshr i32 %pos_b, %sh
  %c_b = and i32 %pos_b, %nm1_b
  %diag_b = add i32 %r_b, %c_b
  %r_is0 = icmp eq i32 %r_b, 0
  %c_is0 = icmp eq i32 %c_b, 0
  %c_ge3 = icmp sge i32 %c_b, 3
  %r_ge3 = icmp sge i32 %r_b, 3
  %d_ge6 = icmp sge i32 %diag_b, 6
  %r_gt_c = icmp sgt i32 %r_b, %c_b
  %band_r0  = select i1 %c_ge3, i32 6,  i32 1
  %band_c0  = select i1 %r_ge3, i32 16, i32 11
  %band_iv  = select i1 %d_ge6, i32 26, i32 21
  %band_ih  = select i1 %d_ge6, i32 36, i32 31
  %band_int = select i1 %r_gt_c, i32 %band_iv, i32 %band_ih
  %band_nc  = select i1 %c_is0, i32 %band_c0, i32 %band_int
  %band_off = select i1 %r_is0, i32 %band_r0, i32 %band_nc
  %ac_c1 = add i32 %ac_ctx, %band_off
  %b_ctx = select i1 %is_dc_b, i32 0, i32 %ac_c1
  %p_bctx = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 3, i32 %b_ctx, i32 0
  %pl_b = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %bi_m1
  %lv_b = load i32, ptr %pl_b, align 4
  %b_gt3 = icmp sgt i32 %lv_b, 3
  %b_sym = select i1 %b_gt3, i32 3, i32 %lv_b
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %b_sym, ptr %p_bctx, i32 3)
  %gi_b = call i32 @txb_grid_idx(i32 %pos_b, i32 %n, i32 %sh)
  %pg_b = getelementptr inbounds [100 x i32], ptr %grid, i32 0, i32 %gi_b
  store i32 %b_sym, ptr %pg_b, align 4
  %bc = icmp sgt i32 %bi_m1, 0
  br i1 %bc, label %base_l, label %br_start

br_start:
  br label %br_l

br_l:
  %ri = phi i32 [ %em1, %br_start ], [ %ri_m1, %br_next ]
  %pl_r = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %ri
  %lv_r = load i32, ptr %pl_r, align 4
  %need_br = icmp sge i32 %lv_r, 3
  br i1 %need_br, label %br_rounds, label %br_next

br_rounds:
  %pz_r = getelementptr inbounds i32, ptr %scan, i32 %ri
  %pos_r = load i32, ptr %pz_r, align 4
  %is_dc_r = icmp eq i32 %pos_r, 0
  %ns_r = call i32 @txb_nbr_sum(ptr %grid, i32 %pos_r, i32 %n, i32 %sh)
  %ns_r_p1 = add i32 %ns_r, 1
  %ns_r_h = lshr i32 %ns_r_p1, 1
  %ns_r_gt4 = icmp sgt i32 %ns_r_h, 4
  %ac_r0 = select i1 %ns_r_gt4, i32 4, i32 %ns_r_h
  %nm1_r = sub i32 %n, 1
  %r_r = lshr i32 %pos_r, %sh
  %c_r = and i32 %pos_r, %nm1_r
  %r_dir = icmp sgt i32 %r_r, %c_r
  %r_doff = select i1 %r_dir, i32 1, i32 6
  %ac_rctx = add i32 %ac_r0, %r_doff
  %br_ctx = select i1 %is_dc_r, i32 0, i32 %ac_rctx
  %p_brctx = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 4, i32 %br_ctx, i32 0
  %rem0 = sub i32 %lv_r, 3
  br label %br_rd

br_rd:
  %rd = phi i32 [ 0, %br_rounds ], [ %rd_n, %br_rd_cont ]
  %rem = phi i32 [ %rem0, %br_rounds ], [ %rem_n, %br_rd_cont ]
  %r_gt3 = icmp sge i32 %rem, 3
  %r_sym = select i1 %r_gt3, i32 3, i32 %rem
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %r_sym, ptr %p_brctx, i32 3)
  %rem_n = sub i32 %rem, 3
  %rd_n = add i32 %rd, 1
  %more_rd = icmp slt i32 %rd_n, 4
  %keep_rd = and i1 %r_gt3, %more_rd
  br i1 %keep_rd, label %br_rd_cont, label %br_next

br_rd_cont:
  br label %br_rd

br_next:
  %ri_m1 = sub i32 %ri, 1
  %rc = icmp sge i32 %ri_m1, 0
  br i1 %rc, label %br_l, label %sign_gol_start

sign_gol_start:
  br label %sg_l

sg_l:
  %gi = phi i32 [ 0, %sign_gol_start ], [ %gi_n, %sg_next ]
  %pl_g = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %gi
  %lv_g = load i32, ptr %pl_g, align 4
  %is_nz = icmp sgt i32 %lv_g, 0
  br i1 %is_nz, label %sg_sign, label %sg_next

sg_sign:
  %ps_g = getelementptr inbounds [64 x i32], ptr %signs, i32 0, i32 %gi
  %sg_g = load i32, ptr %ps_g, align 4
  %is_dc = icmp eq i32 %gi, 0
  br i1 %is_dc, label %sg_dc, label %sg_ac

sg_dc:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %sg_g, ptr %p_dcs, i32 1)
  br label %sg_gol_chk

sg_ac:
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %sg_g)
  br label %sg_gol_chk

sg_gol_chk:
  %need_gol = icmp sge i32 %lv_g, 15
  br i1 %need_gol, label %sg_gol, label %sg_next

sg_gol:
  %grem = sub i32 %lv_g, 15
  call void @txb_enc_golomb(ptr %enc, i32 %grem)
  br label %sg_next

sg_next:
  %gi_n = add i32 %gi, 1
  %gc = icmp slt i32 %gi_n, %eob_n
  br i1 %gc, label %sg_l, label %done

done:
  ret void
}

define internal void @txb_dec_ctx_core(
    ptr %dec, ptr %qcoeff, ptr %cdfs, ptr %scan, i32 %n, i32 %sh, i32 %cnt, i32 %eob_nsyms, i32 %skip_known_nz) {
entry:
  %levels = alloca [64 x i32], align 16
  %grid   = alloca [100 x i32], align 16
  %p_skip = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 0, i32 0
  %p_eob  = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 1, i32 0
  %p_dcs  = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 5, i32 0
  %bytes64 = zext i32 %cnt to i64
  %qbytes = shl i64 %bytes64, 2
  call void @llvm.memset.p0.i64(ptr align 4 %qcoeff, i8 0, i64 %qbytes, i1 false)
  %sk_kn = icmp ne i32 %skip_known_nz, 0
  br i1 %sk_kn, label %dec_eob, label %chk_skip

chk_skip:
  %sk = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_skip, i32 1)
  %is_skip = icmp ne i32 %sk, 0
  br i1 %is_skip, label %done, label %dec_eob

dec_eob:
  %ept = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_eob, i32 %eob_nsyms)
  %is_pt0 = icmp eq i32 %ept, 0
  br i1 %is_pt0, label %eob_ready, label %eob_gt0

eob_gt0:
  %ebits = sub i32 %ept, 1
  %has_ex = icmp sgt i32 %ebits, 0
  br i1 %has_ex, label %eob_ex_msb_d, label %eob_ready

eob_ex_msb_d:
  %dex_sh = sub i32 %ebits, 1
  %p_dex_cdf = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 6, i32 %dex_sh, i32 0
  %dex_b = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dex_cdf, i32 1)
  %acc_msb = or i32 2, %dex_b
  %d_has_rem = icmp sgt i32 %dex_sh, 0
  br i1 %d_has_rem, label %eob_ex_l, label %eob_ready

eob_ex_l:
  %exi = phi i32 [ 0, %eob_ex_msb_d ], [ %exi_n, %eob_ex_l ]
  %acc = phi i32 [ %acc_msb, %eob_ex_msb_d ], [ %acc_n, %eob_ex_l ]
  %eb = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  %acc_sh = shl i32 %acc, 1
  %acc_n = or i32 %acc_sh, %eb
  %exi_n = add i32 %exi, 1
  %exc = icmp slt i32 %exi_n, %dex_sh
  br i1 %exc, label %eob_ex_l, label %eob_ready

eob_ready:
  %em1 = phi i32 [ 0, %dec_eob ], [ 1, %eob_gt0 ], [ %acc_msb, %eob_ex_msb_d ], [ %acc_n, %eob_ex_l ]
  %eob = add i32 %em1, 1
  call void @llvm.memset.p0.i64(ptr align 16 %grid, i8 0, i64 400, i1 false)
  %pz_eob = getelementptr inbounds i32, ptr %scan, i32 %em1
  %pos_eob = load i32, ptr %pz_eob, align 4
  %dnm1_be = sub i32 %n, 1
  %dr_be = lshr i32 %pos_eob, %sh
  %dc_be = and i32 %pos_eob, %dnm1_be
  %dbe_dir = icmp sgt i32 %dr_be, %dc_be
  %dbe_doff = select i1 %dbe_dir, i32 4, i32 0
  %dbe_c_0 = icmp eq i32 %em1, 0
  %dbe_c_1 = icmp sle i32 %em1, 3
  %dbe_c_2 = icmp sle i32 %em1, 15
  %dbe_ctx_a = select i1 %dbe_c_2, i32 2, i32 3
  %dbe_ctx_b = select i1 %dbe_c_1, i32 1, i32 %dbe_ctx_a
  %dbe_ctx0 = select i1 %dbe_c_0, i32 0, i32 %dbe_ctx_b
  %dbe_ctx = add i32 %dbe_ctx0, %dbe_doff
  %p_dbeob_c = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 2, i32 %dbe_ctx, i32 0
  %be_sym = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dbeob_c, i32 2)
  %be_lv = add i32 %be_sym, 1
  %pl_eob = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %em1
  store i32 %be_lv, ptr %pl_eob, align 4
  %gi_eob = call i32 @txb_grid_idx(i32 %pos_eob, i32 %n, i32 %sh)
  %pg_eob = getelementptr inbounds [100 x i32], ptr %grid, i32 0, i32 %gi_eob
  store i32 %be_lv, ptr %pg_eob, align 4
  %has_prev = icmp sgt i32 %em1, 0
  br i1 %has_prev, label %base_l, label %br_start

base_l:
  %bi = phi i32 [ %em1, %eob_ready ], [ %bi_m1, %base_l ]
  %bi_m1 = sub i32 %bi, 1
  %pz_b = getelementptr inbounds i32, ptr %scan, i32 %bi_m1
  %pos_b = load i32, ptr %pz_b, align 4
  %is_dc_b = icmp eq i32 %pos_b, 0
  %ns_b = call i32 @txb_nbr_sum(ptr %grid, i32 %pos_b, i32 %n, i32 %sh)
  %ns_p1 = add i32 %ns_b, 1
  %ns_h = lshr i32 %ns_p1, 1
  %ns_gt4 = icmp sgt i32 %ns_h, 4
  %ac_ctx = select i1 %ns_gt4, i32 4, i32 %ns_h
  %nm1_b = sub i32 %n, 1
  %r_b = lshr i32 %pos_b, %sh
  %c_b = and i32 %pos_b, %nm1_b
  %diag_b = add i32 %r_b, %c_b
  %r_is0 = icmp eq i32 %r_b, 0
  %c_is0 = icmp eq i32 %c_b, 0
  %c_ge3 = icmp sge i32 %c_b, 3
  %r_ge3 = icmp sge i32 %r_b, 3
  %d_ge6 = icmp sge i32 %diag_b, 6
  %r_gt_c = icmp sgt i32 %r_b, %c_b
  %band_r0  = select i1 %c_ge3, i32 6,  i32 1
  %band_c0  = select i1 %r_ge3, i32 16, i32 11
  %band_iv  = select i1 %d_ge6, i32 26, i32 21
  %band_ih  = select i1 %d_ge6, i32 36, i32 31
  %band_int = select i1 %r_gt_c, i32 %band_iv, i32 %band_ih
  %band_nc  = select i1 %c_is0, i32 %band_c0, i32 %band_int
  %band_off = select i1 %r_is0, i32 %band_r0, i32 %band_nc
  %ac_c1 = add i32 %ac_ctx, %band_off
  %b_ctx = select i1 %is_dc_b, i32 0, i32 %ac_c1
  %p_bctx = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 3, i32 %b_ctx, i32 0
  %b_sym = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_bctx, i32 3)
  %pl_b = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %bi_m1
  store i32 %b_sym, ptr %pl_b, align 4
  %gi_b = call i32 @txb_grid_idx(i32 %pos_b, i32 %n, i32 %sh)
  %pg_b = getelementptr inbounds [100 x i32], ptr %grid, i32 0, i32 %gi_b
  store i32 %b_sym, ptr %pg_b, align 4
  %bc = icmp sgt i32 %bi_m1, 0
  br i1 %bc, label %base_l, label %br_start

br_start:
  br label %br_l

br_l:
  %ri = phi i32 [ %em1, %br_start ], [ %ri_m1, %br_next ]
  %pl_r = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %ri
  %lv_r = load i32, ptr %pl_r, align 4
  %need_br = icmp eq i32 %lv_r, 3
  br i1 %need_br, label %br_rounds, label %br_next

br_rounds:
  %pz_r = getelementptr inbounds i32, ptr %scan, i32 %ri
  %pos_r = load i32, ptr %pz_r, align 4
  %is_dc_r = icmp eq i32 %pos_r, 0
  %ns_r = call i32 @txb_nbr_sum(ptr %grid, i32 %pos_r, i32 %n, i32 %sh)
  %ns_r_p1 = add i32 %ns_r, 1
  %ns_r_h = lshr i32 %ns_r_p1, 1
  %ns_r_gt4 = icmp sgt i32 %ns_r_h, 4
  %ac_r0 = select i1 %ns_r_gt4, i32 4, i32 %ns_r_h
  %nm1_r = sub i32 %n, 1
  %r_r = lshr i32 %pos_r, %sh
  %c_r = and i32 %pos_r, %nm1_r
  %r_dir = icmp sgt i32 %r_r, %c_r
  %r_doff = select i1 %r_dir, i32 1, i32 6
  %ac_rctx = add i32 %ac_r0, %r_doff
  %br_ctx = select i1 %is_dc_r, i32 0, i32 %ac_rctx
  %p_brctx = getelementptr inbounds %Av2Txb8Cdfs, ptr %cdfs, i32 0, i32 4, i32 %br_ctx, i32 0
  br label %br_rd

br_rd:
  %rd = phi i32 [ 0, %br_rounds ], [ %rd_n, %br_rd_cont ]
  %lv_acc = phi i32 [ 3, %br_rounds ], [ %lv_n, %br_rd_cont ]
  %r_sym = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_brctx, i32 3)
  %lv_n = add i32 %lv_acc, %r_sym
  %rd_n = add i32 %rd, 1
  %is3 = icmp eq i32 %r_sym, 3
  %more_rd = icmp slt i32 %rd_n, 4
  %keep_rd = and i1 %is3, %more_rd
  br i1 %keep_rd, label %br_rd_cont, label %br_store

br_rd_cont:
  br label %br_rd

br_store:
  store i32 %lv_n, ptr %pl_r, align 4
  br label %br_next

br_next:
  %ri_m1 = sub i32 %ri, 1
  %rc = icmp sge i32 %ri_m1, 0
  br i1 %rc, label %br_l, label %sign_gol_start

sign_gol_start:
  br label %sg_l

sg_l:
  %gi = phi i32 [ 0, %sign_gol_start ], [ %gi_n, %sg_next ]
  %pl_g = getelementptr inbounds [64 x i32], ptr %levels, i32 0, i32 %gi
  %lv_g = load i32, ptr %pl_g, align 4
  %is_nz = icmp sgt i32 %lv_g, 0
  br i1 %is_nz, label %sg_sign, label %sg_next

sg_sign:
  %is_dc = icmp eq i32 %gi, 0
  br i1 %is_dc, label %sg_dc, label %sg_ac

sg_dc:
  %s_dc = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_dcs, i32 1)
  br label %sg_gol_chk

sg_ac:
  %s_ac = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  br label %sg_gol_chk

sg_gol_chk:
  %sign = phi i32 [ %s_dc, %sg_dc ], [ %s_ac, %sg_ac ]
  %need_gol = icmp sge i32 %lv_g, 15
  br i1 %need_gol, label %sg_gol, label %sg_store

sg_gol:
  %grem = call i32 @txb_dec_golomb(ptr %dec)
  %lv_full = add i32 %lv_g, %grem
  br label %sg_store

sg_store:
  %mag = phi i32 [ %lv_g, %sg_gol_chk ], [ %lv_full, %sg_gol ]
  %is_neg = icmp ne i32 %sign, 0
  %nmag = sub i32 0, %mag
  %sval = select i1 %is_neg, i32 %nmag, i32 %mag
  %pz = getelementptr inbounds i32, ptr %scan, i32 %gi
  %pos = load i32, ptr %pz, align 4
  %pq = getelementptr inbounds i32, ptr %qcoeff, i32 %pos
  store i32 %sval, ptr %pq, align 4
  br label %sg_next

sg_next:
  %gi_n = add i32 %gi, 1
  %gc = icmp slt i32 %gi_n, %eob
  br i1 %gc, label %sg_l, label %done

done:
  ret void
}

define void @av2_txb_msac_encode_8x8_ctx(ptr %enc, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz) {
entry:
  %p_sc = getelementptr inbounds [64 x i32], ptr @av2_txb_scan_8x8, i32 0, i32 0
  call void @txb_enc_ctx_core(ptr %enc, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 8, i32 3, i32 64, i32 6, i32 %skip_known_nz)
  ret void
}

define void @av2_txb_msac_decode_8x8_ctx(ptr %dec, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz) {
entry:
  %p_sc = getelementptr inbounds [64 x i32], ptr @av2_txb_scan_8x8, i32 0, i32 0
  call void @txb_dec_ctx_core(ptr %dec, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 8, i32 3, i32 64, i32 6, i32 %skip_known_nz)
  ret void
}

@av2_txb_col_scan_8x8 = private unnamed_addr constant [64 x i32] [
  i32 0,  i32 8,  i32 16, i32 24, i32 32, i32 40, i32 48, i32 56,
  i32 1,  i32 9,  i32 17, i32 25, i32 33, i32 41, i32 49, i32 57,
  i32 2,  i32 10, i32 18, i32 26, i32 34, i32 42, i32 50, i32 58,
  i32 3,  i32 11, i32 19, i32 27, i32 35, i32 43, i32 51, i32 59,
  i32 4,  i32 12, i32 20, i32 28, i32 36, i32 44, i32 52, i32 60,
  i32 5,  i32 13, i32 21, i32 29, i32 37, i32 45, i32 53, i32 61,
  i32 6,  i32 14, i32 22, i32 30, i32 38, i32 46, i32 54, i32 62,
  i32 7,  i32 15, i32 23, i32 31, i32 39, i32 47, i32 55, i32 63
]

define void @av2_txb_msac_encode_8x8_col(ptr %enc, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz) {
entry:
  %p_sc = getelementptr inbounds [64 x i32], ptr @av2_txb_col_scan_8x8, i32 0, i32 0
  call void @txb_enc_ctx_core(ptr %enc, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 8, i32 3, i32 64, i32 6, i32 %skip_known_nz)
  ret void
}

define void @av2_txb_msac_decode_8x8_col(ptr %dec, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz) {
entry:
  %p_sc = getelementptr inbounds [64 x i32], ptr @av2_txb_col_scan_8x8, i32 0, i32 0
  call void @txb_dec_ctx_core(ptr %dec, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 8, i32 3, i32 64, i32 6, i32 %skip_known_nz)
  ret void
}

@av2_txb_row_scan_8x8 = private unnamed_addr constant [64 x i32] [
  i32 0,  i32 1,  i32 2,  i32 3,  i32 4,  i32 5,  i32 6,  i32 7,
  i32 8,  i32 9,  i32 10, i32 11, i32 12, i32 13, i32 14, i32 15,
  i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23,
  i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31,
  i32 32, i32 33, i32 34, i32 35, i32 36, i32 37, i32 38, i32 39,
  i32 40, i32 41, i32 42, i32 43, i32 44, i32 45, i32 46, i32 47,
  i32 48, i32 49, i32 50, i32 51, i32 52, i32 53, i32 54, i32 55,
  i32 56, i32 57, i32 58, i32 59, i32 60, i32 61, i32 62, i32 63
]

define void @av2_txb_msac_encode_8x8_row(ptr %enc, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz) {
entry:
  %p_sc = getelementptr inbounds [64 x i32], ptr @av2_txb_row_scan_8x8, i32 0, i32 0
  call void @txb_enc_ctx_core(ptr %enc, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 8, i32 3, i32 64, i32 6, i32 %skip_known_nz)
  ret void
}

define void @av2_txb_msac_decode_8x8_row(ptr %dec, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz) {
entry:
  %p_sc = getelementptr inbounds [64 x i32], ptr @av2_txb_row_scan_8x8, i32 0, i32 0
  call void @txb_dec_ctx_core(ptr %dec, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 8, i32 3, i32 64, i32 6, i32 %skip_known_nz)
  ret void
}

define void @av2_txb_msac_encode_8x8_sc(ptr %enc, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz, i32 %sc_mode) {
entry:
  %is_c = icmp eq i32 %sc_mode, 1
  %is_r = icmp eq i32 %sc_mode, 2
  %p_d = getelementptr inbounds [64 x i32], ptr @av2_txb_scan_8x8, i32 0, i32 0
  %p_c = getelementptr inbounds [64 x i32], ptr @av2_txb_col_scan_8x8, i32 0, i32 0
  %p_r = getelementptr inbounds [64 x i32], ptr @av2_txb_row_scan_8x8, i32 0, i32 0
  %p0 = select i1 %is_c, ptr %p_c, ptr %p_d
  %p_sc = select i1 %is_r, ptr %p_r, ptr %p0
  call void @txb_enc_ctx_core(ptr %enc, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 8, i32 3, i32 64, i32 6, i32 %skip_known_nz)
  ret void
}

define void @av2_txb_msac_decode_8x8_sc(ptr %dec, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz, i32 %sc_mode) {
entry:
  %is_c = icmp eq i32 %sc_mode, 1
  %is_r = icmp eq i32 %sc_mode, 2
  %p_d = getelementptr inbounds [64 x i32], ptr @av2_txb_scan_8x8, i32 0, i32 0
  %p_c = getelementptr inbounds [64 x i32], ptr @av2_txb_col_scan_8x8, i32 0, i32 0
  %p_r = getelementptr inbounds [64 x i32], ptr @av2_txb_row_scan_8x8, i32 0, i32 0
  %p0 = select i1 %is_c, ptr %p_c, ptr %p_d
  %p_sc = select i1 %is_r, ptr %p_r, ptr %p0
  call void @txb_dec_ctx_core(ptr %dec, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 8, i32 3, i32 64, i32 6, i32 %skip_known_nz)
  ret void
}

define void @av2_txb_msac_encode_4x4_ctx(ptr %enc, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz) {
entry:
  %p_sc = getelementptr inbounds [16 x i32], ptr @av2_txb_zigzag_4x4, i32 0, i32 0
  call void @txb_enc_ctx_core(ptr %enc, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 4, i32 2, i32 16, i32 4, i32 %skip_known_nz)
  ret void
}

define void @av2_txb_msac_decode_4x4_ctx(ptr %dec, ptr %qcoeff, ptr %cdfs, i32 %skip_known_nz) {
entry:
  %p_sc = getelementptr inbounds [16 x i32], ptr @av2_txb_zigzag_4x4, i32 0, i32 0
  call void @txb_dec_ctx_core(ptr %dec, ptr %qcoeff, ptr %cdfs, ptr %p_sc, i32 4, i32 2, i32 16, i32 4, i32 %skip_known_nz)
  ret void
}
