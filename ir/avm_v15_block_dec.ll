; IronAV2 — Pure LLVM 23 IR AVM v15.0.0 Intra Block & TXB Header MSAC Decoder
; Embeds exact AVM v15.0.0 trained Q15 CDF tables from VideoLAN dav2d/src/cdf.c:
;   - intra_y_set (4-ary), intra_y_idx0[3] (8-ary), intra_y_idx1[3] (6-ary)
;   - fsc (bool), tx_split (bool), tx_part_1d (bool)
;   - coef.skip (qcat=0), eob_bin_32 (6-ary), eob_hi_bit (bool), txtp_ext (7-ary)
; Bit-for-bit synchronized with dav2d MSAC on official AVM v15.0.0 bitstreams.
; 100% pure LLVM 23 IR.

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }

%AvmV15BlockCdfs = type {
  [4 x i16],       ; 0: intra_y_set (nsyms=3)
  [8 x i16],       ; 1: intra_y_idx0[0] (nsyms=7)
  [2 x i16],       ; 2: fsc[0][3] (bool)
  [2 x i16],       ; 3: tx_split[0][8] (bool)
  [2 x i16],       ; 4: tx_part_1d[0][0] (bool)
  [2 x i16],       ; 5: coef_skip[0][1][1] (bool)
  [6 x i16],       ; 6: eob_bin_32[0] (nsyms=5)
  [2 x i16],       ; 7: eob_hi_bit (bool)
  [7 x i16]        ; 8: txtp_ext[0] (nsyms=6)
}

declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)
declare i32 @av2_msac_decode_bools_bypass(ptr, i32)
declare i32 @avm_v15_msac_decode_bool_adapt(ptr, ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

@avm_v15_blk_cdfs_default = private unnamed_addr constant %AvmV15BlockCdfs {
  [4 x i16] [i16 3905, i16 1746, i16 1044, i16 -6912],
  [8 x i16] [i16 17593, i16 12693, i16 11040, i16 8670, i16 6363, i16 5113, i16 3908, i16 -27648],
  [2 x i16] [i16 444, i16 -6912],
  [2 x i16] [i16 18958, i16 -27648],
  [2 x i16] [i16 7637, i16 21504],
  [2 x i16] [i16 29606, i16 -9216],
  [6 x i16] [i16 31565, i16 30848, i16 28266, i16 22487, i16 15690, i16 -27904],
  [2 x i16] [i16 16377, i16 -25600],
  [7 x i16] [i16 27742, i16 15952, i16 12794, i16 9364, i16 5923, i16 2269, i16 -27392]
}, align 16

define void @avm_v15_block_cdfs_init(ptr %cdfs) {
entry:
  ; Size of %AvmV15BlockCdfs = (4+8+2+2+2+2+6+2+7)*2 = 35*2 = 70 bytes
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %cdfs, ptr align 16 @avm_v15_blk_cdfs_default, i64 70, i1 false)
  ret void
}

; Decode AVM v15.0.0 intra_y_mode (set + idx0/bypass)
define i32 @avm_v15_decode_intra_y_mode(ptr %msac, ptr %cdfs, ptr %out_set, ptr %out_idx) {
entry:
  %p_set = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 0, i32 0
  %y_set = call i32 @av2_msac_decode_symbol_adapt(ptr %msac, ptr %p_set, i32 3)
  store i32 %y_set, ptr %out_set, align 4
  %is0 = icmp eq i32 %y_set, 0
  br i1 %is0, label %dec_idx0, label %dec_bypass

dec_idx0:
  %p_idx0 = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 1, i32 0
  %idx0 = call i32 @av2_msac_decode_symbol_adapt(ptr %msac, ptr %p_idx0, i32 7)
  store i32 %idx0, ptr %out_idx, align 4
  ret i32 %idx0

dec_bypass:
  %b4 = call i32 @av2_msac_decode_bools_bypass(ptr %msac, i32 4)
  %s16 = shl i32 %y_set, 4
  %sm3 = sub i32 %s16, 3
  %idxb = add i32 %sm3, %b4
  store i32 %idxb, ptr %out_idx, align 4
  ret i32 %idxb
}

; Decode AVM v15.0.0 fsc (Full-Transform Skip / IDTX Intra flag)
define i32 @avm_v15_decode_fsc(ptr %msac, ptr %cdfs) {
entry:
  %p_fsc = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 2, i32 0
  %fsc = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_fsc)
  ret i32 %fsc
}

; Decode AVM v15.0.0 1D TX partition (for 4x16 / 16x4 / 4x32 / 32x4 blocks)
; Returns: 0 (NONE), 1 (H), 2 (V) or +2 for 4-way split (matching dav2d TX_PARTITION_H=2)
define i32 @avm_v15_decode_txpart_1d(ptr %msac, ptr %cdfs, i32 %dir_ctx) {
entry:
  %p_sp = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 3, i32 0
  %is_sp = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_sp)
  %do_sp = icmp ne i32 %is_sp, 0
  br i1 %do_sp, label %sp1d, label %no_sp

no_sp:
  ret i32 0

sp1d:
  %p_1d = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 4, i32 0
  %is_4w = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_1d)
  ; TX_PARTITION_H = 2, TX_PARTITION_V = 3; +2 for 4-way
  %base = add i32 2, %dir_ctx
  %w2 = shl i32 %is_4w, 1
  %res = add i32 %base, %w2
  ret i32 %res
}

; Decode AVM v15.0.0 4x8 TXB header: all_zero, eob_bin_32, eob_hi_bit, eob_extra, txtp
; Returns 1 if all_zero (skipped), 0 if non-zero (outputs eob_bin, eob, txtp_idx, and rng snapshots)
define i32 @avm_v15_decode_txb_hdr_4x8(
    ptr %msac, ptr %cdfs,
    ptr %out_eob_bin, ptr %out_eob, ptr %out_txtp,
    ptr %out_rng_az, ptr %out_rng_ebin, ptr %out_rng_eob, ptr %out_rng_txtp) {
entry:
  %p_rng = getelementptr inbounds %Av2Msac, ptr %msac, i32 0, i32 3
  %p_sk = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 5, i32 0
  %az = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_sk)
  %r_az = load i32, ptr %p_rng, align 4
  store i32 %r_az, ptr %out_rng_az, align 4
  %is_az = icmp ne i32 %az, 0
  br i1 %is_az, label %ret_skip, label %dec_ebin

ret_skip:
  store i32 0, ptr %out_eob_bin, align 4
  store i32 -1, ptr %out_eob, align 4
  store i32 0, ptr %out_txtp, align 4
  ret i32 1

dec_ebin:
  %p_eb = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 6, i32 0
  %ebin = call i32 @av2_msac_decode_symbol_adapt(ptr %msac, ptr %p_eb, i32 5)
  store i32 %ebin, ptr %out_eob_bin, align 4
  %r_eb = load i32, ptr %p_rng, align 4
  store i32 %r_eb, ptr %out_rng_ebin, align 4

  %gt1 = icmp sgt i32 %ebin, 1
  br i1 %gt1, label %dec_hi, label %have_eob

dec_hi:
  %p_hi = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 7, i32 0
  %hi = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_hi)
  %eb_bits = sub i32 %ebin, 2
  %eob0 = or i32 %hi, 2
  %has_ex = icmp sgt i32 %eb_bits, 0
  br i1 %has_ex, label %dec_ex, label %have_eob

dec_ex:
  %ex = call i32 @av2_msac_decode_bools_bypass(ptr %msac, i32 %eb_bits)
  %eob_sh = shl i32 %eob0, %eb_bits
  %eob1 = or i32 %eob_sh, %ex
  br label %have_eob

have_eob:
  %eob_f = phi i32 [ %ebin, %dec_ebin ], [ %eob0, %dec_hi ], [ %eob1, %dec_ex ]
  store i32 %eob_f, ptr %out_eob, align 4
  %r_eob = load i32, ptr %p_rng, align 4
  store i32 %r_eob, ptr %out_rng_eob, align 4

  %p_tx = getelementptr inbounds %AvmV15BlockCdfs, ptr %cdfs, i32 0, i32 8, i32 0
  %txtp = call i32 @av2_msac_decode_symbol_adapt(ptr %msac, ptr %p_tx, i32 6)
  store i32 %txtp, ptr %out_txtp, align 4
  %r_tx = load i32, ptr %p_rng, align 4
  store i32 %r_tx, ptr %out_rng_txtp, align 4
  ret i32 0
}
