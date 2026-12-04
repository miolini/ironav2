; IronAV2 — Pure LLVM IR Full AVM v15.0.0 Sequence Header Tool-Flag Parser
; Matches dav2d/src/obu.c parse_seq_hdr() bit-for-bit through:
;   profile/level/tier -> layout/hbd -> layers/monotonic -> max_w/h & crop ->
;   decoder_model -> layer_deps -> sbsz(64/128/256) -> partition/SDP ->
;   segmentation -> intra_tools(DIP/edge/MRL/CfL/MHCCP/IBP) ->
;   inter_tools(motion_modes/masked_comp/MFMV/order_hint_n_bits) ->
;   refs(bank/DRL/ref_frames/TIP/mv_traj).
; 100% pure LLVM 23 IR.

%BitReader = type { ptr, i64, i64 }

%AvmV15SeqFull = type {
  i32, ; 0: id
  i32, ; 1: profile
  i32, ; 2: level
  i32, ; 3: layout (0=I420, 1=I400, 2=I444, 3=I422)
  i32, ; 4: bitdepth (8/10/12)
  i32, ; 5: max_width
  i32, ; 6: max_height
  i32, ; 7: sbsz (64/128/256)
  i32, ; 8: sdp
  i32, ; 9: ext_partitions
  i32, ; 10: intra_edge_filter
  i32, ; 11: mrls
  i32, ; 12: cfl
  i32, ; 13: masked_compound
  i32, ; 14: ref_frame_mvs
  i32, ; 15: order_hint_n_bits
  i32, ; 16: ref_frames
  i32  ; 17: bits_consumed
}

declare i32 @llvm.ctlz.i32(i32, i1)
declare i64 @av2_br_read_bits(ptr, i32)
declare i32 @av2_br_read_uvlc(ptr)

define internal i32 @br_read_ns(ptr %br, i32 %n) {
entry:
  %lz = call i32 @llvm.ctlz.i32(i32 %n, i1 true)
  %w = sub i32 32, %lz
  %wm1 = sub i32 %w, 1
  %one_sh = shl i32 1, %w
  %m = sub i32 %one_sh, %n
  %v64 = call i64 @av2_br_read_bits(ptr %br, i32 %wm1)
  %v = trunc i64 %v64 to i32
  %lt = icmp ult i32 %v, %m
  br i1 %lt, label %ret_v, label %extra
ret_v:
  ret i32 %v
extra:
  %e64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %e = trunc i64 %e64 to i32
  %v2 = shl i32 %v, 1
  %v2m = sub i32 %v2, %m
  %r = add i32 %v2m, %e
  ret i32 %r
}

define i32 @avm_v15_parse_seq_hdr_full(ptr %br, ptr %out) {
entry:
  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %b0 = load i64, ptr %p_pos, align 8

  %id = call i32 @av2_br_read_uvlc(ptr %br)
  %prof64 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %red64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %lvl64 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %prof = trunc i64 %prof64 to i32
  %red = trunc i64 %red64 to i32
  %lvl = trunc i64 %lvl64 to i32

  %ge40 = icmp sge i32 %lvl, 8
  %nred = icmp eq i32 %red, 0
  %has_tier = and i1 %ge40, %nred
  br i1 %has_tier, label %r_tier, label %r_lay

r_tier:
  %_t = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_lay

r_lay:
  %lay = call i32 @av2_br_read_uvlc(ptr %br)
  %hbd_v = call i32 @av2_br_read_uvlc(ptr %br)
  %lt2 = icmp slt i32 %hbd_v, 2
  %hbd_x = xor i32 %hbd_v, 1
  %hbd = select i1 %lt2, i32 %hbd_x, i32 %hbd_v
  %hbd2 = shl i32 %hbd, 1
  %bd = add i32 8, %hbd2

  br i1 %nred, label %r_layers, label %r_dims

r_layers:
  %_lcr = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %_sp = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %mt64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %mm64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %mt = trunc i64 %mt64 to i32
  %mm = trunc i64 %mm64 to i32
  %has_mm = icmp ne i32 %mm, 0
  br i1 %has_mm, label %r_mmcnt, label %r_mono

r_mmcnt:
  %mmlz = call i32 @llvm.ctlz.i32(i32 %mm, i1 true)
  %mmbits = sub i32 32, %mmlz
  %_mmc = call i64 @av2_br_read_bits(ptr %br, i32 %mmbits)
  br label %r_mono

r_mono:
  %_mono = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_dims

r_dims:
  %max_t = phi i32 [ 0, %r_lay ], [ %mt, %r_mono ]
  %max_m = phi i32 [ 0, %r_lay ], [ %mm, %r_mono ]
  %wb64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %hb64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %wb = add i32 1, 0
  %wb32 = trunc i64 %wb64 to i32
  %hb32 = trunc i64 %hb64 to i32
  %wnb = add i32 %wb32, %wb
  %hnb = add i32 %hb32, 1
  %mw64 = call i64 @av2_br_read_bits(ptr %br, i32 %wnb)
  %mh64 = call i64 @av2_br_read_bits(ptr %br, i32 %hnb)
  %mw32 = trunc i64 %mw64 to i32
  %mh32 = trunc i64 %mh64 to i32
  %max_w = add i32 %mw32, 1
  %max_h = add i32 %mh32, 1

  ; Crop window
  %cr64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %has_cr = icmp ne i64 %cr64, 0
  br i1 %has_cr, label %r_crop, label %r_dmod

r_crop:
  %_cl = call i32 @av2_br_read_uvlc(ptr %br)
  %_cr = call i32 @av2_br_read_uvlc(ptr %br)
  %_ct = call i32 @av2_br_read_uvlc(ptr %br)
  %_cb = call i32 @av2_br_read_uvlc(ptr %br)
  br label %r_dmod

r_dmod:
  br i1 %nred, label %r_dmod_go, label %r_ldep

r_dmod_go:
  %mdm = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %has_mdm = icmp ne i64 %mdm, 0
  br i1 %has_mdm, label %r_mdm_v, label %r_dmip
r_mdm_v:
  %_idd = call i64 @av2_br_read_bits(ptr %br, i32 4)
  br label %r_dmip
r_dmip:
  %dmip = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %has_dmip = icmp ne i64 %dmip, 0
  br i1 %has_dmip, label %r_dmip_v, label %r_ldep
r_dmip_v:
  %_tick = call i64 @av2_br_read_bits(ptr %br, i32 32)
  %mdmp = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %has_mdmp = icmp ne i64 %mdmp, 0
  br i1 %has_mdmp, label %r_mdmp_v, label %r_ldep
r_mdmp_v:
  %_db = call i32 @av2_br_read_uvlc(ptr %br)
  %_eb = call i32 @av2_br_read_uvlc(ptr %br)
  %_ld = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_ldep

r_ldep:
  ; Layer dependency flags (when max_m > 0 or max_t > 0)
  %has_mdep = icmp ne i32 %max_m, 0
  br i1 %has_mdep, label %r_mdep, label %r_tdep_chk
r_mdep:
  %mdp = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %do_mdp = icmp ne i64 %mdp, 0
  br i1 %do_mdp, label %mdep_l, label %r_tdep_chk
mdep_l:
  %mi = phi i32 [ 1, %r_mdep ], [ %min, %mdep_l ]
  %mbits = add i32 %mi, 1
  %_mv = call i64 @av2_br_read_bits(ptr %br, i32 %mbits)
  %min = add i32 %mi, 1
  %mc = icmp sle i32 %min, %max_m
  br i1 %mc, label %mdep_l, label %r_tdep_chk

r_tdep_chk:
  %has_tdep = icmp ne i32 %max_t, 0
  br i1 %has_tdep, label %r_tdep, label %r_sbsz
r_tdep:
  %tdp = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %do_tdp = icmp ne i64 %tdp, 0
  br i1 %do_tdp, label %tdep_l, label %r_sbsz
tdep_l:
  %ti = phi i32 [ 1, %r_tdep ], [ %tin, %tdep_l ]
  %tbits = add i32 %ti, 1
  %_tv = call i64 @av2_br_read_bits(ptr %br, i32 %tbits)
  %tin = add i32 %ti, 1
  %tc = icmp sle i32 %tin, %max_t
  br i1 %tc, label %tdep_l, label %r_sbsz

r_sbsz:
  ; sbsz: 1 -> 256, 01 -> 128, 00 -> 64
  %sb1 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %is256 = icmp ne i64 %sb1, 0
  br i1 %is256, label %sb_done, label %r_sb2
r_sb2:
  %sb2 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %is128 = icmp ne i64 %sb2, 0
  %sb_lo = select i1 %is128, i32 128, i32 64
  br label %sb_done

sb_done:
  %sbsz = phi i32 [ 256, %r_sbsz ], [ %sb_lo, %r_sb2 ]

  ; Partition & SDP flags
  %not_mono = icmp ne i32 %lay, 1
  br i1 %not_mono, label %r_sdp, label %r_extp
r_sdp:
  %sdp64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %sdp_v = trunc i64 %sdp64 to i32
  %has_esdp = and i1 %nred, %not_mono
  %sdp_nz = icmp ne i32 %sdp_v, 0
  %do_esdp = and i1 %has_esdp, %sdp_nz
  br i1 %do_esdp, label %r_esdp, label %r_extp
r_esdp:
  %_esdp = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_extp

r_extp:
  %sdp = phi i32 [ 0, %sb_done ], [ %sdp_v, %r_sdp ], [ %sdp_v, %r_esdp ]
  %ep64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %extp = trunc i64 %ep64 to i32
  %has_ep = icmp ne i32 %extp, 0
  br i1 %has_ep, label %r_u4, label %r_ar
r_u4:
  %_u4 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_ar
r_ar:
  %ar1 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %has_ar2 = icmp ne i64 %ar1, 0
  br i1 %has_ar2, label %r_ar2, label %r_seg
r_ar2:
  %_ar2 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_seg

r_seg:
  %_sext = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %_sinfo = call i64 @av2_br_read_bits(ptr %br, i32 1)

  ; Intra tools: DIP, edge_filter, MRL, CfL, (cfl_ds_filter:2 if !I400), MHCCP, IBP
  %_dip = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %ief64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %mrl64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %cfl64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %ief = trunc i64 %ief64 to i32
  %mrl = trunc i64 %mrl64 to i32
  %cfl = trunc i64 %cfl64 to i32
  br i1 %not_mono, label %r_cflds, label %r_mhccp
r_cflds:
  %_cflds = call i64 @av2_br_read_bits(ptr %br, i32 2)
  br label %r_mhccp
r_mhccp:
  %_mhccp = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %_ibp = call i64 @av2_br_read_bits(ptr %br, i32 1)

  ; Inter frame tools
  br i1 %nred, label %r_inter, label %r_refs
r_inter:
  %mm0 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %mm1 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %mm2 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %mm3 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %mmo1 = or i64 %mm0, %mm1
  %mmo2 = or i64 %mm2, %mm3
  %mmo = or i64 %mmo1, %mmo2
  %any_mm = icmp ne i64 %mmo, 0
  br i1 %any_mm, label %r_fmm, label %chk_wd
r_fmm:
  %_fmm = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %chk_wd
chk_wd:
  %has_wd = icmp ne i64 %mm3, 0
  br i1 %has_wd, label %r_6pw, label %r_mc_mfmv
r_6pw:
  %_6pw = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_mc_mfmv
r_mc_mfmv:
  %mc64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %mf64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %mcomp = trunc i64 %mc64 to i32
  %mfmv = trunc i64 %mf64 to i32
  %has_mf = icmp ne i32 %mfmv, 0
  br i1 %has_mf, label %r_rmf, label %r_ohb
r_rmf:
  %_rmf = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_ohb
r_ohb:
  %oh64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %oh32 = trunc i64 %oh64 to i32
  %ohb = add i32 %oh32, 1
  br label %r_refs

r_refs:
  %f_mc = phi i32 [ 0, %r_mhccp ], [ %mcomp, %r_ohb ]
  %f_mf = phi i32 [ 0, %r_mhccp ], [ %mfmv, %r_ohb ]
  %f_oh = phi i32 [ 0, %r_mhccp ], [ %ohb, %r_ohb ]

  %_rbk = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %drl1 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %drl_z = icmp eq i64 %drl1, 0
  br i1 %drl_z, label %r_drl2, label %r_rf_chk
r_drl2:
  %_drl2 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %r_rf_chk

r_rf_chk:
  br i1 %nred, label %r_rf, label %store_out
r_rf:
  %_erfm = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %rf_f = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %rf_cust = icmp ne i64 %rf_f, 0
  br i1 %rf_cust, label %r_rf4, label %r_rf_rest
r_rf4:
  %rf4 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %rf4_32 = trunc i64 %rf4 to i32
  %rf_v = add i32 %rf4_32, 1
  br label %r_rf_rest
r_rf_rest:
  %n_refs = phi i32 [ 8, %r_rf ], [ %rf_v, %r_rf4 ]
  %_ltf = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %_drlb = call i32 @br_read_ns(ptr %br, i32 5)
  %_afdb = call i64 @av2_br_read_bits(ptr %br, i32 1)
  br label %store_out

store_out:
  %refs_fin = phi i32 [ 2, %r_rf_chk ], [ %n_refs, %r_rf_rest ]
  %b1 = load i64, ptr %p_pos, align 8
  %dbits64 = sub i64 %b1, %b0
  %dbits = trunc i64 %dbits64 to i32

  %o0  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 0
  %o1  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 1
  %o2  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 2
  %o3  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 3
  %o4  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 4
  %o5  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 5
  %o6  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 6
  %o7  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 7
  %o8  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 8
  %o9  = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 9
  %o10 = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 10
  %o11 = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 11
  %o12 = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 12
  %o13 = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 13
  %o14 = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 14
  %o15 = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 15
  %o16 = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 16
  %o17 = getelementptr inbounds %AvmV15SeqFull, ptr %out, i32 0, i32 17

  store i32 %id,       ptr %o0, align 4
  store i32 %prof,     ptr %o1, align 4
  store i32 %lvl,      ptr %o2, align 4
  store i32 %lay,      ptr %o3, align 4
  store i32 %bd,       ptr %o4, align 4
  store i32 %max_w,    ptr %o5, align 4
  store i32 %max_h,    ptr %o6, align 4
  store i32 %sbsz,     ptr %o7, align 4
  store i32 %sdp,      ptr %o8, align 4
  store i32 %extp,     ptr %o9, align 4
  store i32 %ief,      ptr %o10, align 4
  store i32 %mrl,      ptr %o11, align 4
  store i32 %cfl,      ptr %o12, align 4
  store i32 %f_mc,     ptr %o13, align 4
  store i32 %f_mf,     ptr %o14, align 4
  store i32 %f_oh,     ptr %o15, align 4
  store i32 %refs_fin, ptr %o16, align 4
  store i32 %dbits,    ptr %o17, align 4
  ret i32 0
}
