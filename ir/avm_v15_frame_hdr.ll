; IronAV2 — Pure LLVM 23 IR Exact AVM v15.0.0 Sequence & Frame Header Parser
; Matches VideoLAN dav2d/src/obu.c parse_seq_hdr() + parse_frame_hdr() + parse_tile_hdr()
; bit-for-bit on official AVM v15.0.0 .obu bitstreams, byte-aligning directly to
; Tile 0's exact MSAC payload offset.
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++).

%BitReader = type { ptr, i64, i64 }

; Full AVM v15.0.0 Sequence Header state (28 x i32)
%AvmV15SeqExact = type {
  i32, ; 0:  id
  i32, ; 1:  profile
  i32, ; 2:  reduced_still_picture_header
  i32, ; 3:  level
  i32, ; 4:  layout (0=I420, 1=I400, 2=I444, 3=I422)
  i32, ; 5:  hbd (0=8b, 1=10b, 2=12b)
  i32, ; 6:  bitdepth (8/10/12)
  i32, ; 7:  max_width
  i32, ; 8:  max_height
  i32, ; 9:  sbsz_idx (0=64, 1=128, 2=256)
  i32, ; 10: sbsz (64/128/256)
  i32, ; 11: sdp
  i32, ; 12: ext_partitions
  i32, ; 13: uneven_4way
  i32, ; 14: max_pb_aspect_ratio_log2
  i32, ; 15: screen_content_tools (0/1/2=adaptive)
  i32, ; 16: force_integer_mv (0/1/2=adaptive)
  i32, ; 17: tcq (0/1/2=adaptive)
  i32, ; 18: parity_hiding
  i32, ; 19: separate_uv_delta_q
  i32, ; 20: equal_ac_dc_q
  i32, ; 21: ydc_dq_enabled
  i32, ; 22: uvdc_dq_enabled
  i32, ; 23: uvac_dq_enabled
  i32, ; 24: cdef
  i32, ; 25: cdef_on_skiptx (0/1/2=adaptive)
  i32, ; 26: gdf
  i32, ; 27: restoration
  i32, ; 28: rst_disable_mask_y
  i32, ; 29: rst_disable_mask_uv
  i32, ; 30: ccso
  i32, ; 31: df_par_bits
  i32, ; 32: order_hint_n_bits
  i32, ; 33: ref_frames
  i32  ; 34: bits_consumed
}

; Full AVM v15.0.0 Frame Header state (28 x i32)
%AvmV15FrameHdrExact = type {
  i32, ; 0:  first_tile
  i32, ; 1:  multi_frame_hdr_id
  i32, ; 2:  seq_hdr_id
  i32, ; 3:  frame_type (0=KEY, 1=INTER, 2=INTRA, 3=SWITCH)
  i32, ; 4:  width
  i32, ; 5:  height
  i32, ; 6:  allow_screen_content_tools
  i32, ; 7:  allow_intrabc
  i32, ; 8:  disable_cdf_update
  i32, ; 9:  tile_cols
  i32, ; 10: tile_rows
  i32, ; 11: tile_size_bytes
  i32, ; 12: yac (base qindex)
  i32, ; 13: seg_enabled
  i32, ; 14: qm_enabled
  i32, ; 15: delta_q_present
  i32, ; 16: tcq
  i32, ; 17: deblock_y0
  i32, ; 18: deblock_y1
  i32, ; 19: deblock_u
  i32, ; 20: deblock_v
  i32, ; 21: deblock_dqy0
  i32, ; 22: deblock_dqy1
  i32, ; 23: cdef_enabled
  i32, ; 24: cdef_damping
  i32, ; 25: cdef_n_strengths
  i32, ; 26: rst_type_y
  i32, ; 27: rst_type_u
  i32, ; 28: rst_type_v
  i32, ; 29: txfm_mode
  i32, ; 30: reduced_txtp_set
  i32, ; 31: hdr_bits (bits from start of frame OBU payload through reduced_txtp_set)
  i32  ; 32: tile_byte_offset (byte offset inside frame OBU payload where Tile 0 MSAC starts)
}

declare i32 @llvm.ctlz.i32(i32, i1)
declare i32 @av2_br_read_bit(ptr)
declare i64 @av2_br_read_bits(ptr, i32)
declare i32 @av2_br_read_uvlc(ptr)
declare void @av2_br_byte_align(ptr)
declare void @llvm.memset.p0.i64(ptr writeonly, i8, i64, i1 immarg)
@avm_ns_wiener_range_y  = external constant [32 x i8]
@avm_ns_wiener_masks_y  = external constant [4 x i32]
@avm_ns_wiener_range_uv = external constant [36 x i8]
@avm_ns_wiener_masks_uv = external constant [3 x i32]
@avm_wiener_ns_filters  = external constant [1024 x i8]

@avm_ns_shuffled_index = private constant [64 x i8] [
  i8 16, i8  7, i8 58, i8 21, i8 12, i8 61, i8 26, i8 38,
  i8 18, i8 30, i8 50, i8 45, i8 23, i8 49, i8 43, i8 62,
  i8 42, i8 54, i8 27, i8 36, i8 17, i8 44, i8 32, i8 34,
  i8  4, i8 24, i8 52, i8 31, i8 37, i8 11, i8 33, i8 19,
  i8 35, i8  6, i8 22, i8 53, i8 63, i8 25, i8 41, i8 47,
  i8  1, i8 59, i8  0, i8 28, i8 40, i8 55, i8 48, i8  8,
  i8  5, i8 51, i8  9, i8 46, i8 56, i8 60, i8 15, i8  2,
  i8 13, i8 14, i8 57, i8 29, i8  3, i8 20, i8 39, i8 10
], align 16

@avm_fh_temp_dist_score = private constant [7 x i32] [
  i32 0, i32 64, i32 96, i32 112, i32 120, i32 124, i32 126
], align 4

declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)
declare i32 @llvm.smin.i32(i32, i32)
declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.abs.i32(i32, i1)

define internal i32 @avm_fh_rel_dist(i32 %a, i32 %b, i32 %oh_bits) {
entry:
  %z = icmp sle i32 %oh_bits, 0
  br i1 %z, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %diff = sub i32 %a, %b
  %sh   = sub i32 %oh_bits, 1
  %m    = shl i32 1, %sh
  %mm1  = sub i32 %m, 1
  %lo   = and i32 %diff, %mm1
  %hi   = and i32 %diff, %m
  %res  = sub i32 %lo, %hi
  ret i32 %res
}

; Build exact AV2 refidx[0..n_ref_frames-1] for frame header restoration parsing.
; Reads %gmv_out[0..16] (0x54495000 | valid_mask, dpb_oh[0..7], dpb_q[0..7]) BEFORE gmv_sec overwrites it.
define internal i32 @avm_fh_build_refidx(i32 %ex_pack_f, i32 %imp_nr, ptr %gmv_out,
                                         i32 %cur_oh, i32 %oh_bits, i32 %rfs_in, ptr %out_refidx7) {
entry:
  call void @llvm.memset.p0.i64(ptr align 4 %out_refidx7, i8 0, i64 28, i1 false)
  %ex_nr = and i32 %ex_pack_f, 7
  %has_ex = icmp ne i32 %ex_nr, 0
  br i1 %has_ex, label %ex_lp, label %chk_imp

ex_lp:
  %ei = phi i32 [ 0, %entry ], [ %ei_n, %ex_bd ]
  %ed = icmp sge i32 %ei, %ex_nr
  br i1 %ed, label %ret_ex, label %ex_bd
ex_bd:
  %e3  = mul i32 %ei, 3
  %esh = add i32 %e3, 4
  %es0 = lshr i32 %ex_pack_f, %esh
  %esl = and i32 %es0, 7
  %ei64 = zext i32 %ei to i64
  %p_eo = getelementptr inbounds i32, ptr %out_refidx7, i64 %ei64
  store i32 %esl, ptr %p_eo, align 4
  %ei_n = add nuw nsw i32 %ei, 1
  br label %ex_lp
ret_ex:
  ret i32 %ex_nr

chk_imp:
  %has_g = icmp ne ptr %gmv_out, null
  br i1 %has_g, label %chk_tag, label %fb_lp
chk_tag:
  %tag = load i32, ptr %gmv_out, align 4
  %hi  = and i32 %tag, -256
  %is_t = icmp eq i32 %hi, 1414090752
  br i1 %is_t, label %imp_go, label %fb_lp

fb_lp:
  %fi = phi i32 [ 0, %chk_imp ], [ 0, %chk_tag ], [ %fi_n, %fb_bd ]
  %fd = icmp sge i32 %fi, %imp_nr
  br i1 %fd, label %ret_fb, label %fb_bd
fb_bd:
  %fi64 = zext i32 %fi to i64
  %p_fo = getelementptr inbounds i32, ptr %out_refidx7, i64 %fi64
  store i32 %fi, ptr %p_fo, align 4
  %fi_n = add nuw nsw i32 %fi, 1
  br label %fb_lp
ret_fb:
  ret i32 %imp_nr

imp_go:
  %sc_idx = alloca [8 x i32], align 4
  %sc_val = alloca [8 x i32], align 4
  %sc_dst = alloca [8 x i32], align 4
  %sc_oh  = alloca [8 x i32], align 4
  %sc_q   = alloca [8 x i32], align 4
  %rfs_z = icmp sle i32 %rfs_in, 0
  %rfs   = select i1 %rfs_z, i32 8, i32 %rfs_in
  br label %md_lp

md_lp:
  %mi = phi i32 [ 0, %imp_go ], [ %mi_n, %md_nx ]
  %maxd = phi i32 [ 0, %imp_go ], [ %maxd_n, %md_nx ]
  %mdd = icmp sge i32 %mi, %rfs
  br i1 %mdd, label %sc_lp, label %md_bd
md_bd:
  %mbit = shl i32 1, %mi
  %mvld = and i32 %tag, %mbit
  %mok  = icmp ne i32 %mvld, 0
  %mip1 = add i32 %mi, 1
  %mi64 = zext i32 %mip1 to i64
  %p_mo = getelementptr inbounds i32, ptr %gmv_out, i64 %mi64
  %mo   = load i32, ptr %p_mo, align 4
  %momx = call i32 @llvm.smax.i32(i32 %maxd, i32 %mo)
  %maxd_n = select i1 %mok, i32 %momx, i32 %maxd
  br label %md_nx
md_nx:
  %mi_n = add nuw nsw i32 %mi, 1
  br label %md_lp

sc_lp:
  %si = phi i32 [ 0, %md_lp ], [ %si_n, %sc_nx ]
  %nr = phi i32 [ 0, %md_lp ], [ %nr_n, %sc_nx ]
  %scd = icmp sge i32 %si, %rfs
  br i1 %scd, label %chk_um, label %sc_bd
sc_bd:
  %sbit = shl i32 1, %si
  %svld = and i32 %tag, %sbit
  %sok  = icmp ne i32 %svld, 0
  br i1 %sok, label %sc_calc, label %sc_nx
sc_calc:
  %sip1 = add i32 %si, 1
  %siq  = add i32 %si, 9
  %sip64 = zext i32 %sip1 to i64
  %siq64 = zext i32 %siq to i64
  %p_so = getelementptr inbounds i32, ptr %gmv_out, i64 %sip64
  %p_sq = getelementptr inbounds i32, ptr %gmv_out, i64 %siq64
  %so = load i32, ptr %p_so, align 4
  %sq = load i32, ptr %p_sq, align 4
  %dd = call i32 @avm_fh_rel_dist(i32 %cur_oh, i32 %so, i32 %oh_bits)
  %td = call i32 @llvm.abs.i32(i32 %dd, i1 false)
  %has_fut = icmp sgt i32 %maxd, %cur_oh
  %td_sh   = shl i32 %td, 6
  %td_cap  = call i32 @llvm.smin.i32(i32 %td, i32 6)
  %td_c64  = zext i32 %td_cap to i64
  %p_lut   = getelementptr inbounds [7 x i32], ptr @avm_fh_temp_dist_score, i64 0, i64 %td_c64
  %lutv    = load i32, ptr %p_lut, align 4
  %td_m6   = sub i32 %td, 6
  %td_ex   = call i32 @llvm.smax.i32(i32 %td_m6, i32 0)
  %td_past = add i32 %lutv, %td_ex
  %td_sc   = select i1 %has_fut, i32 %td_sh, i32 %td_past
  %score   = add i32 %td_sc, %sq
  br label %dup_lp
dup_lp:
  %dk = phi i32 [ 0, %sc_calc ], [ %dk_n, %dup_nx ]
  %dd_d = icmp sge i32 %dk, %nr
  br i1 %dd_d, label %sc_add, label %dup_chk
dup_chk:
  %dk64 = zext i32 %dk to i64
  %p_doh = getelementptr inbounds [8 x i32], ptr %sc_oh, i64 0, i64 %dk64
  %doh = load i32, ptr %p_doh, align 4
  %is_dup = icmp eq i32 %doh, %so
  br i1 %is_dup, label %sc_nx, label %dup_nx
dup_nx:
  %dk_n = add nuw nsw i32 %dk, 1
  br label %dup_lp
sc_add:
  %nr64 = zext i32 %nr to i64
  %p_ai = getelementptr inbounds [8 x i32], ptr %sc_idx, i64 0, i64 %nr64
  %p_av = getelementptr inbounds [8 x i32], ptr %sc_val, i64 0, i64 %nr64
  %p_ad = getelementptr inbounds [8 x i32], ptr %sc_dst, i64 0, i64 %nr64
  %p_ao = getelementptr inbounds [8 x i32], ptr %sc_oh, i64 0, i64 %nr64
  %p_aq = getelementptr inbounds [8 x i32], ptr %sc_q, i64 0, i64 %nr64
  store i32 %si, ptr %p_ai, align 4
  store i32 %score, ptr %p_av, align 4
  store i32 %dd, ptr %p_ad, align 4
  store i32 %so, ptr %p_ao, align 4
  store i32 %sq, ptr %p_aq, align 4
  %nr_inc = add nuw nsw i32 %nr, 1
  br label %sc_nx
sc_nx:
  %nr_n = phi i32 [ %nr, %sc_bd ], [ %nr, %dup_chk ], [ %nr_inc, %sc_add ]
  %si_n = add nuw nsw i32 %si, 1
  br label %sc_lp

chk_um:
  %need_um = icmp sgt i32 %nr, 7
  br i1 %need_um, label %um_mm, label %sort_out
um_mm:
  %ui = phi i32 [ 0, %chk_um ], [ %ui_n, %um_mm_b ]
  %minq = phi i32 [ 2147483647, %chk_um ], [ %minq_n, %um_mm_b ]
  %maxq = phi i32 [ -2147483648, %chk_um ], [ %maxq_n, %um_mm_b ]
  %um_d = icmp sge i32 %ui, %nr
  br i1 %um_d, label %um_si, label %um_mm_b
um_mm_b:
  %ui64 = zext i32 %ui to i64
  %puq = getelementptr inbounds [8 x i32], ptr %sc_q, i64 0, i64 %ui64
  %uq = load i32, ptr %puq, align 4
  %minq_n = call i32 @llvm.smin.i32(i32 %minq, i32 %uq)
  %maxq_n = call i32 @llvm.smax.i32(i32 %maxq, i32 %uq)
  %ui_n = add nuw nsw i32 %ui, 1
  br label %um_mm
um_si:
  %qs0 = add i32 %maxq, %minq
  %qs1 = add i32 %qs0, 1
  %qth = ashr i32 %qs1, 1
  br label %um_sc
um_sc:
  %uj = phi i32 [ 0, %um_si ], [ %uj_n, %um_sn ]
  %up_idx = phi i32 [ -1, %um_si ], [ %up_idx_n, %um_sn ]
  %uf_idx = phi i32 [ -1, %um_si ], [ %uf_idx_n, %um_sn ]
  %up_max = phi i32 [ 0, %um_si ], [ %up_max_n, %um_sn ]
  %uf_max = phi i32 [ 0, %um_si ], [ %uf_max_n, %um_sn ]
  %np = phi i32 [ 0, %um_si ], [ %np_n, %um_sn ]
  %nf = phi i32 [ 0, %um_si ], [ %nf_n, %um_sn ]
  %us_d = icmp sge i32 %uj, %nr
  br i1 %us_d, label %um_ap, label %um_sb
um_sb:
  %uj64 = zext i32 %uj to i64
  %pqj = getelementptr inbounds [8 x i32], ptr %sc_q, i64 0, i64 %uj64
  %pdj = getelementptr inbounds [8 x i32], ptr %sc_dst, i64 0, i64 %uj64
  %qj = load i32, ptr %pqj, align 4
  %dj = load i32, ptr %pdj, align 4
  %ge_th = icmp sge i32 %qj, %qth
  %is_p  = icmp sgt i32 %dj, 0
  %is_f  = icmp slt i32 %dj, 0
  %ok_p  = and i1 %ge_th, %is_p
  %ok_f  = and i1 %ge_th, %is_f
  %gt_pm = icmp sgt i32 %dj, %up_max
  %upd_p = and i1 %ok_p, %gt_pm
  %up_idx_n = select i1 %upd_p, i32 %uj, i32 %up_idx
  %up_max_n = select i1 %upd_p, i32 %dj, i32 %up_max
  %np_inc = zext i1 %ok_p to i32
  %np_n = add i32 %np, %np_inc
  %ndj = sub i32 0, %dj
  %gt_fm = icmp sgt i32 %ndj, %uf_max
  %upd_f = and i1 %ok_f, %gt_fm
  %uf_idx_n = select i1 %upd_f, i32 %uj, i32 %uf_idx
  %uf_max_n = select i1 %upd_f, i32 %ndj, i32 %uf_max
  %nf_inc = zext i1 %ok_f to i32
  %nf_n = add i32 %nf, %nf_inc
  br label %um_sn
um_sn:
  %uj_n = add nuw nsw i32 %uj, 1
  br label %um_sc
um_ap:
  %p_gt_f = icmp sgt i32 %np, %nf
  %p_lt_f = icmp slt i32 %np, %nf
  %p_pos  = icmp sgt i32 %np, 0
  %pm_ge_fm = icmp sge i32 %up_max, %uf_max
  %tie_i = select i1 %pm_ge_fm, i32 %up_idx, i32 %uf_idx
  %u0 = select i1 %p_pos, i32 %tie_i, i32 -1
  %u1 = select i1 %p_lt_f, i32 %uf_idx, i32 %u0
  %u_idx = select i1 %p_gt_f, i32 %up_idx, i32 %u1
  %u_ok = icmp sge i32 %u_idx, 0
  br i1 %u_ok, label %um_set, label %sort_out
um_set:
  %u64 = zext i32 %u_idx to i64
  %p_uv = getelementptr inbounds [8 x i32], ptr %sc_val, i64 0, i64 %u64
  store i32 2147483647, ptr %p_uv, align 4
  br label %sort_out

sort_out:
  %oi = phi i32 [ 0, %chk_um ], [ 0, %um_ap ], [ 0, %um_set ], [ %oi_n, %sort_on ]
  %nr_m1 = sub i32 %nr, 1
  %od = icmp sge i32 %oi, %nr_m1
  br i1 %od, label %st_refs, label %sort_in
sort_in:
  %oj = phi i32 [ 0, %sort_out ], [ %oj_n, %sort_nx ]
  %lim = sub i32 %nr_m1, %oi
  %id = icmp sge i32 %oj, %lim
  br i1 %id, label %sort_on, label %sort_cmp
sort_cmp:
  %oj64 = zext i32 %oj to i64
  %oj1  = add i32 %oj, 1
  %oj1_64 = zext i32 %oj1 to i64
  %pv0 = getelementptr inbounds [8 x i32], ptr %sc_val, i64 0, i64 %oj64
  %pv1 = getelementptr inbounds [8 x i32], ptr %sc_val, i64 0, i64 %oj1_64
  %v0 = load i32, ptr %pv0, align 4
  %v1 = load i32, ptr %pv1, align 4
  %sw = icmp sgt i32 %v0, %v1
  br i1 %sw, label %do_sw, label %sort_nx
do_sw:
  store i32 %v1, ptr %pv0, align 4
  store i32 %v0, ptr %pv1, align 4
  %pi0 = getelementptr inbounds [8 x i32], ptr %sc_idx, i64 0, i64 %oj64
  %pi1 = getelementptr inbounds [8 x i32], ptr %sc_idx, i64 0, i64 %oj1_64
  %i0 = load i32, ptr %pi0, align 4
  %i1 = load i32, ptr %pi1, align 4
  store i32 %i1, ptr %pi0, align 4
  store i32 %i0, ptr %pi1, align 4
  br label %sort_nx
sort_nx:
  %oj_n = add nuw nsw i32 %oj, 1
  br label %sort_in
sort_on:
  %oi_n = add nuw nsw i32 %oi, 1
  br label %sort_out

st_refs:
  %max_r = call i32 @llvm.smin.i32(i32 %rfs, i32 7)
  %ntot  = call i32 @llvm.smin.i32(i32 %nr, i32 %max_r)
  br label %st_lp
st_lp:
  %ri = phi i32 [ 0, %st_refs ], [ %ri_n, %st_bd ]
  %ri_d = icmp sge i32 %ri, %ntot
  br i1 %ri_d, label %ret_ntot, label %st_bd
st_bd:
  %ri64 = zext i32 %ri to i64
  %p_si = getelementptr inbounds [8 x i32], ptr %sc_idx, i64 0, i64 %ri64
  %ridx = load i32, ptr %p_si, align 4
  %p_ro = getelementptr inbounds i32, ptr %out_refidx7, i64 %ri64
  store i32 %ridx, ptr %p_ro, align 4
  %ri_n = add nuw nsw i32 %ri, 1
  br label %st_lp
ret_ntot:
  ret i32 %ntot
}

; Exact normative AV2 NS_WIENER plane filter parser (dav2d/src/obu.c:1866-1991)
; Returns 1 if any filter coefficient is non-zero, else 0.
define internal i32 @avm_br_parse_ns_plane_filters(ptr %br, i32 %p, i1 %is_inter_only,
                                                   i32 %n_ref_frames, ptr %refidx7,
                                                   i32 %no_pc_wiener, i32 %ff_on,
                                                   i32 %temporal, i32 %t_slot,
                                                   i32 %num_classes, ptr %dpb_lr_bank,
                                                   ptr %out_plane_filters) {
entry:
  %ff_z = icmp eq i32 %ff_on, 0
  br i1 %ff_z, label %ret0, label %init
ret0:
  ret i32 0

init:
  %is_uv  = icmp ne i32 %p, 0
  %n_feat = select i1 %is_uv, i32 18, i32 16
  %n_feat64 = zext i32 %n_feat to i64
  %scratch_flt = alloca [256 x i8], align 16
  %has_out = icmp ne ptr %out_plane_filters, null
  %dst_flt = select i1 %has_out, ptr %out_plane_filters, ptr %scratch_flt

  %tmp_on = icmp ne i32 %temporal, 0
  br i1 %tmp_on, label %do_temporal, label %non_temporal

do_temporal:
  %has_bank_t = icmp ne ptr %dpb_lr_bank, null
  br i1 %has_bank_t, label %tmp_copy, label %ret0
tmp_copy:
  %ts64   = sext i32 %t_slot to i64
  %ts_off = mul i64 %ts64, 320
  %rbank  = getelementptr inbounds i8, ptr %dpb_lr_bank, i64 %ts_off
  %p_is0  = icmp eq i32 %p, 0
  br i1 %p_is0, label %tmp_y, label %tmp_uv
tmp_y:
  %ty_bytes = mul i32 %num_classes, 16
  %ty_b64   = zext i32 %ty_bytes to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst_flt, ptr align 1 %rbank, i64 %ty_b64, i1 false)
  br label %scan_nz
tmp_uv:
  %p_is1   = icmp eq i32 %p, 1
  %ff_off  = select i1 %p_is1, i64 295, i64 296
  %pri_off = select i1 %p_is1, i64 256, i64 274
  %alt_off = select i1 %p_is1, i64 274, i64 256
  %p_rff   = getelementptr inbounds i8, ptr %rbank, i64 %ff_off
  %rff8    = load i8, ptr %p_rff, align 1
  %rff_nz  = icmp ne i8 %rff8, 0
  %src_off = select i1 %rff_nz, i64 %pri_off, i64 %alt_off
  %p_tsrc  = getelementptr inbounds i8, ptr %rbank, i64 %src_off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst_flt, ptr align 1 %p_tsrc, i64 18, i1 false)
  br label %scan_nz

non_temporal:
  %no_pc_b = icmp ne i32 %no_pc_wiener, 0
  %n_filters = select i1 %no_pc_b, i32 16, i32 64
  %not_uv  = xor i1 %is_uv, true
  %not_nopc = xor i1 %no_pc_b, true
  %use_pc_b = and i1 %not_uv, %not_nopc
  %use_pc   = zext i1 %use_pc_b to i32
  %pc16     = mul i32 %use_pc, 16
  %nrf0     = sub i32 %n_filters, %num_classes
  %n_ref_filters = sub i32 %nrf0, %pc16

  %ref_filters = alloca [846 x i8], align 16
  call void @llvm.memset.p0.i64(ptr align 16 %ref_filters, i8 0, i64 846, i1 false)
  %has_bank_nt = icmp ne ptr %dpb_lr_bank, null
  %do_col = and i1 %is_inter_only, %has_bank_nt
  br i1 %do_col, label %col_lp, label %grp_setup

col_lp:
  %ri = phi i32 [ 0, %non_temporal ], [ %ri_n, %col_nx ]
  %cnt = phi i32 [ 0, %non_temporal ], [ %cnt_n, %col_nx ]
  %r_done = icmp sge i32 %ri, %n_ref_frames
  br i1 %r_done, label %grp_setup, label %col_bd
col_bd:
  %ri64  = zext i32 %ri to i64
  %p_rslot = getelementptr inbounds i32, ptr %refidx7, i64 %ri64
  %rslot = load i32, ptr %p_rslot, align 4
  %rsl64 = sext i32 %rslot to i64
  %rboff = mul i64 %rsl64, 320
  %cbank = getelementptr inbounds i8, ptr %dpb_lr_bank, i64 %rboff
  br i1 %is_uv, label %col_uv, label %col_y

col_y:
  %p_cyff = getelementptr inbounds i8, ptr %cbank, i64 292
  %cyff   = load i8, ptr %p_cyff, align 1
  %cy_on  = icmp ne i8 %cyff, 0
  br i1 %cy_on, label %col_y_cp, label %col_nx
col_y_cp:
  %p_cnc = getelementptr inbounds i8, ptr %cbank, i64 294
  %cnc8  = load i8, ptr %p_cnc, align 1
  %cnc   = zext i8 %cnc8 to i32
  %crem  = sub i32 %n_ref_filters, %cnt
  %nc_c0 = call i32 @llvm.smin.i32(i32 %crem, i32 %cnc)
  %nc_c  = call i32 @llvm.smax.i32(i32 %nc_c0, i32 0)
  br label %col_y_lp
col_y_lp:
  %yn = phi i32 [ 0, %col_y_cp ], [ %yn_n, %col_y_bd ]
  %yd = icmp sge i32 %yn, %nc_c
  br i1 %yd, label %col_y_done, label %col_y_bd
col_y_bd:
  %yn64  = zext i32 %yn to i64
  %ys_off = mul i64 %yn64, 16
  %p_ysrc = getelementptr inbounds i8, ptr %cbank, i64 %ys_off
  %yd_idx = add i32 %cnt, %yn
  %yd_i64 = zext i32 %yd_idx to i64
  %yd_off = mul i64 %yd_i64, 18
  %p_ydst = getelementptr inbounds i8, ptr %ref_filters, i64 %yd_off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_ydst, ptr align 1 %p_ysrc, i64 16, i1 false)
  %yn_n = add nuw nsw i32 %yn, 1
  br label %col_y_lp
col_y_done:
  %cnt_y_n = add i32 %cnt, %nc_c
  br label %col_nx

col_uv:
  %c_is1 = icmp eq i32 %p, 1
  %c_f0  = select i1 %c_is1, i64 295, i64 296
  %c_o0  = select i1 %c_is1, i64 256, i64 274
  %c_f1  = select i1 %c_is1, i64 296, i64 295
  %c_o1  = select i1 %c_is1, i64 274, i64 256
  %p_cf0 = getelementptr inbounds i8, ptr %cbank, i64 %c_f0
  %cf0_8 = load i8, ptr %p_cf0, align 1
  %cf0_on = icmp ne i8 %cf0_8, 0
  %can0   = icmp slt i32 %cnt, %n_ref_filters
  %do_c0  = and i1 %cf0_on, %can0
  br i1 %do_c0, label %col_uv0, label %col_uv1_chk
col_uv0:
  %p_cs0 = getelementptr inbounds i8, ptr %cbank, i64 %c_o0
  %c0_64 = zext i32 %cnt to i64
  %c0_off = mul i64 %c0_64, 18
  %p_cd0 = getelementptr inbounds i8, ptr %ref_filters, i64 %c0_off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_cd0, ptr align 1 %p_cs0, i64 18, i1 false)
  %cnt_uv0 = add nuw nsw i32 %cnt, 1
  br label %col_uv1_chk
col_uv1_chk:
  %cnt_uv_m = phi i32 [ %cnt, %col_uv ], [ %cnt_uv0, %col_uv0 ]
  %p_cf1 = getelementptr inbounds i8, ptr %cbank, i64 %c_f1
  %cf1_8 = load i8, ptr %p_cf1, align 1
  %cf1_on = icmp ne i8 %cf1_8, 0
  %can1   = icmp slt i32 %cnt_uv_m, %n_ref_filters
  %do_c1  = and i1 %cf1_on, %can1
  br i1 %do_c1, label %col_uv1, label %col_nx
col_uv1:
  %p_cs1 = getelementptr inbounds i8, ptr %cbank, i64 %c_o1
  %c1_64 = zext i32 %cnt_uv_m to i64
  %c1_off = mul i64 %c1_64, 18
  %p_cd1 = getelementptr inbounds i8, ptr %ref_filters, i64 %c1_off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_cd1, ptr align 1 %p_cs1, i64 18, i1 false)
  %cnt_uv1 = add nuw nsw i32 %cnt_uv_m, 1
  br label %col_nx

col_nx:
  %cnt_n = phi i32 [ %cnt, %col_y ], [ %cnt_y_n, %col_y_done ], [ %cnt_uv_m, %col_uv1_chk ], [ %cnt_uv1, %col_uv1 ]
  %ri_n  = add nuw nsw i32 %ri, 1
  br label %col_lp

grp_setup:
  %gc1 = phi i32 [ 0, %non_temporal ], [ %cnt, %col_lp ]
  %gc0 = add i32 %num_classes, 0
  %gc01 = add i32 %gc0, %gc1
  %gc2_raw = sub i32 %n_filters, %gc01
  %gc2 = mul i32 %use_pc, %gc2_raw
  %grp_cnt = alloca [3 x i32], align 4
  %grp_ref = alloca [3 x i32], align 4
  %p_gc0 = getelementptr inbounds [3 x i32], ptr %grp_cnt, i64 0, i64 0
  %p_gc1 = getelementptr inbounds [3 x i32], ptr %grp_cnt, i64 0, i64 1
  %p_gc2 = getelementptr inbounds [3 x i32], ptr %grp_cnt, i64 0, i64 2
  store i32 %gc0, ptr %p_gc0, align 4
  store i32 %gc1, ptr %p_gc1, align 4
  store i32 %gc2, ptr %p_gc2, align 4
  call void @llvm.memset.p0.i64(ptr align 4 %grp_ref, i8 0, i64 12, i1 false)

  %gc1_gt2 = icmp sgt i32 %gc1, 2
  %gc1_le1 = icmp sle i32 %gc1, 1
  %gc2_le1 = icmp sle i32 %gc2, 1
  %both_le1 = and i1 %gc1_le1, %gc2_le1
  %gc1_ge2 = icmp sge i32 %gc1, %gc2
  %pg_c2 = select i1 %gc1_ge2, i32 1, i32 2
  %pg_c1 = select i1 %both_le1, i32 0, i32 %pg_c2
  %pred_grp_init = select i1 %gc1_gt2, i32 1, i32 %pg_c1
  %gc1_nz = icmp ne i32 %gc1, 0
  %gc2_nz = icmp ne i32 %gc2, 0
  %nnz_b1 = zext i1 %gc1_nz to i32
  %nnz_b2 = zext i1 %gc2_nz to i32
  %nnz_01 = add i32 1, %nnz_b1
  %nnz_grps = add i32 %nnz_01, %nnz_b2
  %nnz_is1 = icmp eq i32 %nnz_grps, 1
  %nnz_is2 = icmp eq i32 %nnz_grps, 2
  %gc2_z   = icmp eq i32 %gc2, 0
  %gc2_zb  = zext i1 %gc2_z to i32

  %filter_refs = alloca [64 x i8], align 16
  br label %fref_lp

fref_lp:
  %fn = phi i32 [ 0, %grp_setup ], [ %fn_n, %fref_nx ]
  %pred_grp = phi i32 [ %pred_grp_init, %grp_setup ], [ %pred_grp_n, %fref_nx ]
  %fn_d = icmp sge i32 %fn, %num_classes
  br i1 %fn_d, label %emm_init, label %fref_bd
fref_bd:
  br i1 %nnz_is1, label %fref_pred, label %fref_b0
fref_b0:
  %fg_b0 = call i32 @av2_br_read_bit(ptr %br)
  %fg_z0 = icmp eq i32 %fg_b0, 0
  br i1 %fg_z0, label %fref_pred, label %fref_chk2
fref_pred:
  br label %fref_got_g
fref_chk2:
  br i1 %nnz_is2, label %fref_g2, label %fref_b1
fref_g2:
  %g2_t0 = sub i32 2, %gc2_zb
  %g2_v  = sub i32 %g2_t0, %pred_grp
  br label %fref_got_g
fref_b1:
  %fg_b1 = call i32 @av2_br_read_bit(ptr %br)
  %fg_nz1 = icmp ne i32 %fg_b1, 0
  %pg_is2 = icmp eq i32 %pred_grp, 2
  %pg_is0 = icmp eq i32 %pred_grp, 0
  %pg_2i = zext i1 %pg_is2 to i32
  %g3_t  = sub i32 2, %pg_2i
  %g3_f  = zext i1 %pg_is0 to i32
  %g3_v  = select i1 %fg_nz1, i32 %g3_t, i32 %g3_f
  br label %fref_got_g

fref_got_g:
  %grp = phi i32 [ %pred_grp, %fref_pred ], [ %g2_v, %fref_g2 ], [ %g3_v, %fref_b1 ]
  %grp64 = zext i32 %grp to i64
  %pg64  = zext i32 %pred_grp to i64
  %p_grc = getelementptr inbounds [3 x i32], ptr %grp_ref, i64 0, i64 %grp64
  %grc0  = load i32, ptr %p_grc, align 4
  %grc1  = add i32 %grc0, 1
  store i32 %grc1, ptr %p_grc, align 4
  %p_pgr = getelementptr inbounds [3 x i32], ptr %grp_ref, i64 0, i64 %pg64
  %pgr_v = load i32, ptr %p_pgr, align 4
  %g_lt  = icmp slt i32 %grp, %pred_grp
  %g_lti = zext i1 %g_lt to i32
  %grc_c = add i32 %grc1, %g_lti
  %upd_pg = icmp sgt i32 %grc_c, %pgr_v
  %pred_grp_n = select i1 %upd_pg, i32 %grp, i32 %pred_grp

  %g_nz  = icmp ne i32 %grp, 0
  %g_is2 = icmp eq i32 %grp, 2
  %b_0   = select i1 %g_nz, i32 %gc0, i32 0
  %b_1   = select i1 %g_is2, i32 %gc1, i32 0
  %base  = add i32 %b_0, %b_1
  %p_gcv = getelementptr inbounds [3 x i32], ptr %grp_cnt, i64 0, i64 %grp64
  %gcv   = load i32, ptr %p_gcv, align 4
  %fnp1  = add i32 %fn, 1
  %range = select i1 %g_nz, i32 %gcv, i32 %fnp1
  %rng1  = icmp eq i32 %range, 1
  br i1 %rng1, label %fref_r1, label %fref_se
fref_r1:
  br label %fref_nx
fref_se:
  %rng_h = lshr i32 %range, 1
  %se_v  = call i32 @avm_br_read_subexp_u(ptr %br, i32 %rng_h, i32 %range, i32 4)
  br label %fref_nx
fref_nx:
  %delta = phi i32 [ 0, %fref_r1 ], [ %se_v, %fref_se ]
  %fref_v = add i32 %base, %delta
  %fn64   = zext i32 %fn to i64
  %p_fr   = getelementptr inbounds [64 x i8], ptr %filter_refs, i64 0, i64 %fn64
  %fr8    = trunc i32 %fref_v to i8
  store i8 %fr8, ptr %p_fr, align 1
  %fn_n   = add nuw nsw i32 %fn, 1
  br label %fref_lp

emm_init:
  br label %emm_lp
emm_lp:
  %en = phi i32 [ 0, %emm_init ], [ %en_n, %emm_bd ]
  %emm = phi i32 [ 0, %emm_init ], [ %emm_n, %emm_bd ]
  %ed = icmp sge i32 %en, %num_classes
  br i1 %ed, label %dec_cls_init, label %emm_bd
emm_bd:
  %eb   = call i32 @av2_br_read_bit(ptr %br)
  %eb_s = shl i32 %eb, %en
  %emm_n = or i32 %emm, %eb_s
  %en_n  = add nuw nsw i32 %en, 1
  br label %emm_lp

dec_cls_init:
  %zero18 = alloca [18 x i8], align 16
  call void @llvm.memset.p0.i64(ptr align 16 %zero18, i8 0, i64 18, i1 false)
  %max_s  = select i1 %is_uv, i32 2, i32 3
  %msk_tbl = select i1 %is_uv, ptr @avm_ns_wiener_masks_uv, ptr @avm_ns_wiener_masks_y
  %rng_tbl = select i1 %is_uv, ptr @avm_ns_wiener_range_uv, ptr @avm_ns_wiener_range_y
  br label %cls_lp

cls_lp:
  %cn = phi i32 [ 0, %dec_cls_init ], [ %cn_n, %cls_nx ]
  %emm_c = phi i32 [ %emm, %dec_cls_init ], [ %emm_cn, %cls_nx ]
  %cd = icmp sge i32 %cn, %num_classes
  br i1 %cd, label %scan_nz, label %cls_bd
cls_bd:
  %cn64 = zext i32 %cn to i64
  %p_cfr = getelementptr inbounds [64 x i8], ptr %filter_refs, i64 0, i64 %cn64
  %cfr8  = load i8, ptr %p_cfr, align 1
  %cfr   = zext i8 %cfr8 to i32
  %c_off = mul i64 %cn64, %n_feat64
  %cur_flt = getelementptr inbounds i8, ptr %dst_flt, i64 %c_off

  %is_r0 = icmp eq i32 %cfr, 0
  br i1 %is_r0, label %ref_zero, label %ref_chk_self
ref_zero:
  br label %got_ref
ref_chk_self:
  %is_self = icmp slt i32 %cfr, %num_classes
  br i1 %is_self, label %ref_self, label %ref_chk_inter
ref_self:
  %rm1 = sub i32 %cfr, 1
  %rm1_64 = zext i32 %rm1 to i64
  %rs_off = mul i64 %rm1_64, %n_feat64
  %p_rself = getelementptr inbounds i8, ptr %dst_flt, i64 %rs_off
  br label %got_ref
ref_chk_inter:
  %lim_inter = add i32 %num_classes, %gc1
  %is_inter_r = icmp slt i32 %cfr, %lim_inter
  br i1 %is_inter_r, label %ref_inter, label %ref_dict
ref_inter:
  %ri_off0 = sub i32 %cfr, %num_classes
  %ri_64   = zext i32 %ri_off0 to i64
  %ri_off  = mul i64 %ri_64, 18
  %p_rint  = getelementptr inbounds i8, ptr %ref_filters, i64 %ri_off
  br label %got_ref
ref_dict:
  %di_raw = sub i32 %cfr, %lim_inter
  %di_64  = zext i32 %di_raw to i64
  %p_shuf = getelementptr inbounds [64 x i8], ptr @avm_ns_shuffled_index, i64 0, i64 %di_64
  %shuf8  = load i8, ptr %p_shuf, align 1
  %shuf   = zext i8 %shuf8 to i64
  %d_off  = mul i64 %shuf, 16
  %p_rdict = getelementptr inbounds [1024 x i8], ptr @avm_wiener_ns_filters, i64 0, i64 %d_off
  br label %got_ref

got_ref:
  %ref_flt = phi ptr [ %zero18, %ref_zero ], [ %p_rself, %ref_self ], [ %p_rint, %ref_inter ], [ %p_rdict, %ref_dict ]
  %em_bit  = and i32 %emm_c, 1
  %is_em   = icmp ne i32 %em_bit, 0
  br i1 %is_em, label %do_em_cp, label %do_sub_rd

do_em_cp:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cur_flt, ptr align 1 %ref_flt, i64 %n_feat64, i1 false)
  br label %cls_nx

do_sub_rd:
  call void @llvm.memset.p0.i64(ptr align 1 %cur_flt, i8 0, i64 %n_feat64, i1 false)
  br label %sub_lp
sub_lp:
  %si2 = phi i32 [ 0, %do_sub_rd ], [ %si2_n, %sub_c2 ]
  %sb2 = call i32 @av2_br_read_bit(ptr %br)
  %sb2_z = icmp eq i32 %sb2, 0
  br i1 %sb2_z, label %taps_go, label %sub_c2
sub_c2:
  %si2_n = add nuw nsw i32 %si2, 1
  %si2_lt = icmp slt i32 %si2_n, %max_s
  br i1 %si2_lt, label %sub_lp, label %taps_go

taps_go:
  %sub_s  = phi i32 [ %si2, %sub_lp ], [ %max_s, %sub_c2 ]
  %sub_64 = zext i32 %sub_s to i64
  %p_msk  = getelementptr inbounds i32, ptr %msk_tbl, i64 %sub_64
  %t_msk  = load i32, ptr %p_msk, align 4
  %s_nz   = icmp sgt i32 %sub_s, 0
  %do_as  = and i1 %is_uv, %s_nz
  br i1 %do_as, label %rd_asym, label %tap_st_go
rd_asym:
  %as_b = call i32 @av2_br_read_bit(ptr %br)
  br label %tap_st_go
tap_st_go:
  %asym    = phi i32 [ 0, %taps_go ], [ %as_b, %rd_asym ]
  %is_asym = icmp ne i32 %asym, 0
  br label %tap_lp

tap_lp:
  %ti = phi i32 [ 0, %tap_st_go ], [ %ti_n, %tap_nx ]
  %tm = phi i32 [ %t_msk, %tap_st_go ], [ %tm_n, %tap_nx ]
  %t_on = and i32 %tm, 1
  %t_is = icmp ne i32 %t_on, 0
  br i1 %t_is, label %tap_rd, label %tap_sk
tap_sk:
  %ti_sk = add nuw nsw i32 %ti, 1
  %tm_sk = lshr i32 %tm, 1
  br label %tap_nx
tap_rd:
  %ri_t  = shl i32 %ti, 1
  %ri_t64 = zext i32 %ri_t to i64
  %ri_t1 = add nuw nsw i64 %ri_t64, 1
  %p_nb  = getelementptr inbounds i8, ptr %rng_tbl, i64 %ri_t64
  %p_mn  = getelementptr inbounds i8, ptr %rng_tbl, i64 %ri_t1
  %nb8   = load i8, ptr %p_nb, align 1
  %mn8   = load i8, ptr %p_mn, align 1
  %nb    = zext i8 %nb8 to i32
  %mn    = sext i8 %mn8 to i32
  %ti64  = zext i32 %ti to i64
  %p_rfk = getelementptr inbounds i8, ptr %ref_flt, i64 %ti64
  %rfk8  = load i8, ptr %p_rfk, align 1
  %rfk   = sext i8 %rfk8 to i32
  %ref_u = sub i32 %rfk, %mn
  %n_u   = shl i32 1, %nb
  %k_u   = sub i32 %nb, 3
  %sv_u  = call i32 @avm_br_read_subexp_u(ptr %br, i32 %ref_u, i32 %n_u, i32 %k_u)
  %fv    = add i32 %sv_u, %mn
  %fv8   = trunc i32 %fv to i8
  %p_cf  = getelementptr inbounds i8, ptr %cur_flt, i64 %ti64
  store i8 %fv8, ptr %p_cf, align 1
  %ge6   = icmp sge i32 %ti, 6
  %dup2  = and i1 %is_asym, %ge6
  br i1 %dup2, label %tap_dup2, label %tap_step
tap_dup2:
  %ti1_64 = add nuw nsw i64 %ti64, 1
  %p_cf2  = getelementptr inbounds i8, ptr %cur_flt, i64 %ti1_64
  store i8 %fv8, ptr %p_cf2, align 1
  br label %tap_step
tap_step:
  %step_i = select i1 %dup2, i32 2, i32 1
  %ti_a   = add nuw nsw i32 %ti, %step_i
  %tm_a   = lshr i32 %tm, %step_i
  br label %tap_nx
tap_nx:
  %ti_n = phi i32 [ %ti_sk, %tap_sk ], [ %ti_a, %tap_step ]
  %tm_n = phi i32 [ %tm_sk, %tap_sk ], [ %tm_a, %tap_step ]
  %t_cont = icmp slt i32 %ti_n, %n_feat
  br i1 %t_cont, label %tap_lp, label %cls_nx

cls_nx:
  %emm_cn = lshr i32 %emm_c, 1
  %cn_n   = add nuw nsw i32 %cn, 1
  br label %cls_lp

scan_nz:
  %tot_b = mul i32 %num_classes, %n_feat
  br label %scnz_lp
scnz_lp:
  %si3 = phi i32 [ 0, %scan_nz ], [ %si3_n, %scnz_bd ]
  %nz3 = phi i32 [ 0, %scan_nz ], [ %nz3_n, %scnz_bd ]
  %sd3 = icmp sge i32 %si3, %tot_b
  br i1 %sd3, label %ret_nz3, label %scnz_bd
scnz_bd:
  %si3_64 = zext i32 %si3 to i64
  %p_sb3  = getelementptr inbounds i8, ptr %dst_flt, i64 %si3_64
  %v3     = load i8, ptr %p_sb3, align 1
  %v3_nz  = icmp ne i8 %v3, 0
  %v3_b   = zext i1 %v3_nz to i32
  %nz3_n  = or i32 %nz3, %v3_b
  %si3_n  = add nuw nsw i32 %si3, 1
  br label %scnz_lp
ret_nz3:
  ret i32 %nz3
}

; Internal helper: parse one chroma plane (U or V) NS_WIENER filter into out_flt18 (if non-null), returns nz (0/1)
define internal i32 @avm_br_parse_ns_uv_flt(ptr %br, i1 %is_inter, i32 %ref_lr_cnt, ptr %out_flt18) {
entry:
  ; grp_cnt[0]=1, grp_cnt[1]=(is_inter ? min(15, 2*ref_lr_cnt) : 0), grp_cnt[2]=0
  %gc1_2  = shl i32 %ref_lr_cnt, 1
  %gc1_m  = select i1 %is_inter, i32 %gc1_2, i32 0
  %has_g1 = icmp sgt i32 %gc1_m, 0
  br i1 %has_g1, label %rd_grp, label %rd_em
rd_grp:
  %_gb = call i32 @av2_br_read_bit(ptr %br)
  br label %rd_em
rd_em:
  %em_b  = call i32 @av2_br_read_bit(ptr %br)
  %is_em = icmp ne i32 %em_b, 0
  br i1 %is_em, label %ret0, label %sub_l
ret0:
  ret i32 0
sub_l:
  %si = phi i32 [ 0, %rd_em ], [ %si_n, %sub_c ]
  %sb = call i32 @av2_br_read_bit(ptr %br)
  %sb_z = icmp eq i32 %sb, 0
  br i1 %sb_z, label %taps_init, label %sub_c
sub_c:
  %si_n = add nuw nsw i32 %si, 1
  %si_lt2 = icmp slt i32 %si_n, 2
  br i1 %si_lt2, label %sub_l, label %taps_init
taps_init:
  %sub_s = phi i32 [ %si, %sub_l ], [ 2, %sub_c ]
  %sub_s64 = zext i32 %sub_s to i64
  %p_msk = getelementptr inbounds [3 x i32], ptr @avm_ns_wiener_masks_uv, i64 0, i64 %sub_s64
  %t_msk = load i32, ptr %p_msk, align 4
  %s_gt0 = icmp sgt i32 %sub_s, 0
  br i1 %s_gt0, label %rd_asym, label %tap_start
rd_asym:
  %as_b = call i32 @av2_br_read_bit(ptr %br)
  br label %tap_start
tap_start:
  %asym = phi i32 [ 0, %taps_init ], [ %as_b, %rd_asym ]
  %is_asym = icmp ne i32 %asym, 0
  %has_out = icmp ne ptr %out_flt18, null
  br label %tap_l
tap_l:
  %ti = phi i32 [ 0, %tap_start ], [ %ti_n, %tap_n ]
  %tm = phi i32 [ %t_msk, %tap_start ], [ %tm_n, %tap_n ]
  %nz = phi i32 [ 0, %tap_start ], [ %nz_n, %tap_n ]
  %t_on = and i32 %tm, 1
  %t_is = icmp ne i32 %t_on, 0
  br i1 %t_is, label %tap_rd, label %tap_skip
tap_skip:
  %tms = lshr i32 %tm, 1
  %tis = add nuw nsw i32 %ti, 1
  br label %tap_n
tap_rd:
  %ri = shl i32 %ti, 1
  %ri64 = zext i32 %ri to i64
  %ri1  = add nuw nsw i64 %ri64, 1
  %p_nb = getelementptr inbounds [36 x i8], ptr @avm_ns_wiener_range_uv, i64 0, i64 %ri64
  %p_mn = getelementptr inbounds [36 x i8], ptr @avm_ns_wiener_range_uv, i64 0, i64 %ri1
  %nb8 = load i8, ptr %p_nb, align 1
  %mn8 = load i8, ptr %p_mn, align 1
  %nb = zext i8 %nb8 to i32
  %mn = sext i8 %mn8 to i32
  %ref_u = sub i32 0, %mn
  %n_u   = shl i32 1, %nb
  %k_u   = sub i32 %nb, 3
  %sv_u  = call i32 @avm_br_read_subexp_u(ptr %br, i32 %ref_u, i32 %n_u, i32 %k_u)
  %fv    = add i32 %sv_u, %mn
  %fv_nz = icmp ne i32 %fv, 0
  %fv_b  = zext i1 %fv_nz to i32
  %nz_rd = or i32 %nz, %fv_b
  %ge6   = icmp sge i32 %ti, 6
  %dup2  = and i1 %is_asym, %ge6
  br i1 %has_out, label %tap_st, label %tap_adv
tap_st:
  %ti64 = zext i32 %ti to i64
  %p_fo = getelementptr inbounds i8, ptr %out_flt18, i64 %ti64
  %fv8  = trunc i32 %fv to i8
  store i8 %fv8, ptr %p_fo, align 1
  br i1 %dup2, label %tap_st2, label %tap_adv
tap_st2:
  %ti1_64 = add nuw nsw i64 %ti64, 1
  %p_fo2  = getelementptr inbounds i8, ptr %out_flt18, i64 %ti1_64
  store i8 %fv8, ptr %p_fo2, align 1
  br label %tap_adv
tap_adv:
  %step_i = select i1 %dup2, i32 2, i32 1
  %ti_a   = add nuw nsw i32 %ti, %step_i
  %tm_a   = lshr i32 %tm, %step_i
  br label %tap_n
tap_n:
  %nz_n = phi i32 [ %nz, %tap_skip ], [ %nz_rd, %tap_adv ]
  %ti_n = phi i32 [ %tis, %tap_skip ], [ %ti_a, %tap_adv ]
  %tm_n = phi i32 [ %tms, %tap_skip ], [ %tm_a, %tap_adv ]
  %cont = icmp slt i32 %ti_n, 18
  br i1 %cont, label %tap_l, label %ret_nz
ret_nz:
  ret i32 %nz_n
}

; Exact dav2d_get_uniform(br, max) for max > 1
define internal i32 @avm_br_read_uniform(ptr %br, i32 %max) {
entry:
  %le1 = icmp sle i32 %max, 1
  br i1 %le1, label %ret0, label %go
ret0:
  ret i32 0
go:
  %lz = call i32 @llvm.ctlz.i32(i32 %max, i1 true)
  %ul = sub i32 31, %lz
  %l  = add i32 %ul, 1
  %lm1 = sub i32 %l, 1
  %p2 = shl i32 1, %l
  %m  = sub i32 %p2, %max
  %v64 = call i64 @av2_br_read_bits(ptr %br, i32 %lm1)
  %v   = trunc i64 %v64 to i32
  %lt  = icmp ult i32 %v, %m
  br i1 %lt, label %ret_v, label %extra
ret_v:
  ret i32 %v
extra:
  %b  = call i32 @av2_br_read_bit(ptr %br)
  %v2 = shl i32 %v, 1
  %vm = sub i32 %v2, %m
  %r  = add i32 %vm, %b
  ret i32 %r
}

; Exact inv_recenter(r, v) (dav2d/include/common/intops.h)
define internal i32 @avm_inv_recenter(i32 %r, i32 %v) alwaysinline {
entry:
  %r2  = shl i32 %r, 1
  %gt  = icmp ugt i32 %v, %r2
  %odd = and i32 %v, 1
  %is_o = icmp ne i32 %odd, 0
  %vp1 = add i32 %v, 1
  %vo  = lshr i32 %vp1, 1
  %ro  = sub i32 %r, %vo
  %ve  = lshr i32 %v, 1
  %re  = add i32 %r, %ve
  %c1  = select i1 %is_o, i32 %ro, i32 %re
  %res = select i1 %gt, i32 %v, i32 %c1
  ret i32 %res
}

; Exact dav2d_get_bits_subexp_u(br, ref, n, k) (dav2d/src/getbits.c:171-195)
define internal i32 @avm_br_read_subexp_u(ptr %br, i32 %ref, i32 %n, i32 %k) {
entry:
  br label %lp
lp:
  %i = phi i32 [ 0, %entry ], [ %in, %lp_cont ]
  %v = phi i32 [ 0, %entry ], [ %vn, %lp_cont ]
  %iz = icmp eq i32 %i, 0
  %ki = add i32 %k, %i
  %kim1 = sub i32 %ki, 1
  %b = select i1 %iz, i32 %k, i32 %kim1
  %a = shl i32 1, %b
  %a3 = mul i32 %a, 3
  %va3 = add i32 %v, %a3
  %do_unif = icmp ule i32 %n, %va3
  br i1 %do_unif, label %unif_b, label %chk_bit
unif_b:
  %rem = sub i32 %n, %v
  %uv = call i32 @avm_br_read_uniform(ptr %br, i32 %rem)
  %vu = add i32 %v, %uv
  br label %done
chk_bit:
  %bit = call i32 @av2_br_read_bit(ptr %br)
  %is0 = icmp eq i32 %bit, 0
  br i1 %is0, label %lit_b, label %lp_cont
lit_b:
  %lv64 = call i64 @av2_br_read_bits(ptr %br, i32 %b)
  %lv = trunc i64 %lv64 to i32
  %vl = add i32 %v, %lv
  br label %done
lp_cont:
  %vn = add i32 %v, %a
  %in = add nuw nsw i32 %i, 1
  br label %lp
done:
  %vf = phi i32 [ %vu, %unif_b ], [ %vl, %lit_b ]
  %r2 = shl i32 %ref, 1
  %lo = icmp ule i32 %r2, %n
  br i1 %lo, label %rc_lo, label %rc_hi
rc_lo:
  %rl = call i32 @avm_inv_recenter(i32 %ref, i32 %vf)
  ret i32 %rl
rc_hi:
  %nm1 = sub i32 %n, 1
  %mr  = sub i32 %nm1, %ref
  %rh0 = call i32 @avm_inv_recenter(i32 %mr, i32 %vf)
  %rh  = sub i32 %nm1, %rh0
  ret i32 %rh
}

define internal i32 @fh_read_sbits(ptr %br, i32 %n) {
entry:
  %v64 = call i64 @av2_br_read_bits(ptr %br, i32 %n)
  %v = trunc i64 %v64 to i32
  %sh = sub i32 32, %n
  %s1 = shl i32 %v, %sh
  %s2 = ashr i32 %s1, %sh
  ret i32 %s2
}

; Exact AVM v15.0.0 OBU_SEQ_HDR parser (supports reduced_still_picture_header=1 & full)
; Verified bit-for-bit against dav2d on avm-v15.0.0-bus.64x64.l1.sdp0.obu (88 bits).
define i32 @avm_v15_parse_seq_hdr_exact(ptr %br, ptr %seq) {
entry:
  call void @llvm.memset.p0.i64(ptr align 4 %seq, i8 0, i64 140, i1 false)
  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %b0 = load i64, ptr %p_pos, align 8

  %id = call i32 @av2_br_read_uvlc(ptr %br)
  %prof64 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %red = call i32 @av2_br_read_bit(ptr %br)
  %lvl64 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %prof = trunc i64 %prof64 to i32
  %lvl = trunc i64 %lvl64 to i32

  %ge40 = icmp sge i32 %lvl, 4
  %nred = icmp eq i32 %red, 0
  %has_tier = and i1 %ge40, %nred
  br i1 %has_tier, label %r_tier, label %r_lay

r_tier:
  %_t = call i32 @av2_br_read_bit(ptr %br)
  br label %r_lay

r_lay:
  %lay = call i32 @av2_br_read_uvlc(ptr %br)
  %hbd_v = call i32 @av2_br_read_uvlc(ptr %br)
  %lt2 = icmp slt i32 %hbd_v, 2
  %hbd_x = xor i32 %hbd_v, 1
  %hbd = select i1 %lt2, i32 %hbd_x, i32 %hbd_v
  %hbd2 = shl i32 %hbd, 1
  %bd = add i32 8, %hbd2

  ; Non-single-picture header fields (AVM v15.0.0 obu.c lines 572-596)
  br i1 %nred, label %r_non_single, label %r_dims

r_non_single:
  %_lcr = call i64 @av2_br_read_bits(ptr %br, i32 3) ; seq_lcr_id
  %_sp  = call i32 @av2_br_read_bit(ptr %br)          ; still_picture
  %_tl64 = call i64 @av2_br_read_bits(ptr %br, i32 2) ; max_tlayer_id (TLAYER_BITS=2)
  %tl32 = trunc i64 %_tl64 to i32
  %ml64 = call i64 @av2_br_read_bits(ptr %br, i32 3) ; max_mlayer_id (MLAYER_BITS=3)
  %ml32 = trunc i64 %ml64 to i32
  %has_ml = icmp sgt i32 %ml32, 0
  br i1 %has_ml, label %r_ml_cnt, label %r_mono

r_ml_cnt:
  %ml_lz = call i32 @llvm.ctlz.i32(i32 %ml32, i1 true)
  %ml_nb = sub i32 32, %ml_lz
  %_mlc = call i64 @av2_br_read_bits(ptr %br, i32 %ml_nb)
  br label %r_mono

r_mono:
  %_mono = call i32 @av2_br_read_bit(ptr %br)         ; monotonic_output_order_flag
  br label %r_dims

r_dims:
  %tl_fin = phi i32 [ 0, %r_lay ], [ %tl32, %r_mono ]
  %ml_fin = phi i32 [ 0, %r_lay ], [ %ml32, %r_mono ]
  %mono_fin = phi i32 [ 1, %r_lay ], [ %_mono, %r_mono ]
  ; max_width / max_height
  %wb64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %hb64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %wb = add i32 1, 0
  %wb32 = trunc i64 %wb64 to i32
  %hb32 = trunc i64 %hb64 to i32
  %wnb = add i32 %wb32, %wb
  %hnb = add i32 %hb32, %wb
  %mw64 = call i64 @av2_br_read_bits(ptr %br, i32 %wnb)
  %mh64 = call i64 @av2_br_read_bits(ptr %br, i32 %hnb)
  %mw32 = trunc i64 %mw64 to i32
  %mh32 = trunc i64 %mh64 to i32
  %mw = add i32 %mw32, 1
  %mh = add i32 %mh32, 1

  ; crop_window_present
  %crop = call i32 @av2_br_read_bit(ptr %br)
  %has_crop = icmp ne i32 %crop, 0
  br i1 %has_crop, label %r_crop, label %r_disp_chk

r_crop:
  %_cl = call i32 @av2_br_read_uvlc(ptr %br)
  %_cr = call i32 @av2_br_read_uvlc(ptr %br)
  %_ct = call i32 @av2_br_read_uvlc(ptr %br)
  %_cb = call i32 @av2_br_read_uvlc(ptr %br)
  br label %r_disp_chk

r_disp_chk:
  br i1 %nred, label %r_disp, label %r_sb

r_disp:
  %dm_p = call i32 @av2_br_read_bit(ptr %br)
  %has_dm = icmp ne i32 %dm_p, 0
  br i1 %has_dm, label %r_dm4, label %r_dec_m
r_dm4:
  %_dm4 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  br label %r_dec_m
r_dec_m:
  %dcm_p = call i32 @av2_br_read_bit(ptr %br)
  %has_dcm = icmp ne i32 %dcm_p, 0
  br i1 %has_dcm, label %r_dcm_body, label %r_sb
r_dcm_body:
  %_d32 = call i64 @av2_br_read_bits(ptr %br, i32 32)
  %dcm_m = call i32 @av2_br_read_bit(ptr %br)
  %has_dcmm = icmp ne i32 %dcm_m, 0
  br i1 %has_dcmm, label %r_dcm_u, label %r_sb
r_dcm_u:
  %_u1 = call i32 @av2_br_read_uvlc(ptr %br)
  %_u2 = call i32 @av2_br_read_uvlc(ptr %br)
  %_u3 = call i32 @av2_br_read_bit(ptr %br)
  br label %r_sb

r_sb:
  ; Layer dependency descriptors (dav2d/src/obu.c:341-360)
  %has_ml_d = icmp sgt i32 %ml_fin, 0
  br i1 %has_ml_d, label %r_mld_chk, label %r_tld_chk
r_mld_chk:
  %mld_p = call i32 @av2_br_read_bit(ptr %br)
  %mld_on = icmp ne i32 %mld_p, 0
  br i1 %mld_on, label %r_mld_lp, label %r_tld_chk
r_mld_lp:
  %mld_m = phi i32 [ 1, %r_mld_chk ], [ %mld_mn, %r_mld_bd ]
  %mld_d = icmp sgt i32 %mld_m, %ml_fin
  br i1 %mld_d, label %r_tld_chk, label %r_mld_bd
r_mld_bd:
  %mld_nb = add i32 %mld_m, 1
  %_mld_v = call i64 @av2_br_read_bits(ptr %br, i32 %mld_nb)
  %mld_mn = add nuw nsw i32 %mld_m, 1
  br label %r_mld_lp

r_tld_chk:
  %has_tl_d = icmp sgt i32 %tl_fin, 0
  br i1 %has_tl_d, label %r_tld_p, label %r_sb_sz
r_tld_p:
  %tld_p = call i32 @av2_br_read_bit(ptr %br)
  %tld_on = icmp ne i32 %tld_p, 0
  br i1 %tld_on, label %r_tld_mtl_chk, label %r_sb_sz
r_tld_mtl_chk:
  br i1 %has_ml_d, label %r_tld_mtl_rd, label %r_tld_m_init
r_tld_mtl_rd:
  %mtl_p = call i32 @av2_br_read_bit(ptr %br)
  br label %r_tld_m_init
r_tld_m_init:
  %mtl_v = phi i32 [ 0, %r_tld_mtl_chk ], [ %mtl_p, %r_tld_mtl_rd ]
  br label %r_tld_m_lp
r_tld_m_lp:
  %tld_m = phi i32 [ 0, %r_tld_m_init ], [ %tld_mn, %r_tld_m_nx ]
  %tld_md = icmp sgt i32 %tld_m, %ml_fin
  br i1 %tld_md, label %r_sb_sz, label %r_tld_t_lp
r_tld_t_lp:
  %tld_t = phi i32 [ 1, %r_tld_m_lp ], [ %tld_tn, %r_tld_t_nx ]
  %tld_td = icmp sgt i32 %tld_t, %tl_fin
  br i1 %tld_td, label %r_tld_m_nx, label %r_tld_t_bd
r_tld_t_bd:
  %tld_m0 = icmp eq i32 %tld_m, 0
  %tld_mt = icmp ne i32 %mtl_v, 0
  %tld_rd = or i1 %tld_m0, %tld_mt
  br i1 %tld_rd, label %r_tld_rd_b, label %r_tld_t_nx
r_tld_rd_b:
  %tld_nb = add i32 %tld_t, 1
  %_tld_v = call i64 @av2_br_read_bits(ptr %br, i32 %tld_nb)
  br label %r_tld_t_nx
r_tld_t_nx:
  %tld_tn = add nuw nsw i32 %tld_t, 1
  br label %r_tld_t_lp
r_tld_m_nx:
  %tld_mn = add nuw nsw i32 %tld_m, 1
  br label %r_tld_m_lp

r_sb_sz:
  ; Exact AVM v15.0.0 setup_seq_sb_size (decodeframe.c:4028):
  ; 1 -> 256x256 (idx=2), 01 -> 128x128 (idx=1), 00 -> 64x64 (idx=0)
  %sb0 = call i32 @av2_br_read_bit(ptr %br)
  %sb_is256 = icmp ne i32 %sb0, 0
  br i1 %sb_is256, label %sb_done, label %r_sb2

r_sb2:
  %sb1 = call i32 @av2_br_read_bit(ptr %br)
  %sb_is128 = icmp ne i32 %sb1, 0
  %sb_idx_lo = select i1 %sb_is128, i32 1, i32 0
  br label %sb_done

sb_done:
  %sbsz_idx = phi i32 [ 2, %r_sb_sz ], [ %sb_idx_lo, %r_sb2 ]
  %sbsz = shl i32 64, %sbsz_idx

  ; partition flags (off 39..43 for sdp=0):
  ; if lay!=1 (not I400): sdp(1), if sdp && !red { extsdp(1) }
  ; extpart(1), if extpart { uneven4way(1) }, max_pb_aspect(1)
  %not_mono_s = icmp ne i32 %lay, 1
  br i1 %not_mono_s, label %r_sdp, label %r_extp_0

r_sdp:
  %sdp_b = call i32 @av2_br_read_bit(ptr %br)
  %has_sdp = icmp ne i32 %sdp_b, 0
  %read_esdp = and i1 %has_sdp, %nred
  br i1 %read_esdp, label %r_extsdp, label %r_extp

r_extsdp:
  %_esdp = call i32 @av2_br_read_bit(ptr %br)
  br label %r_extp

r_extp_0:
  br label %r_extp

r_extp:
  %sdp = phi i32 [ 0, %r_extp_0 ], [ %sdp_b, %r_sdp ], [ %sdp_b, %r_extsdp ]
  %ext_sdp_s = phi i32 [ 0, %r_extp_0 ], [ 0, %r_sdp ], [ %_esdp, %r_extsdp ]
  %extp = call i32 @av2_br_read_bit(ptr %br)
  %has_extp = icmp ne i32 %extp, 0
  br i1 %has_extp, label %r_u4, label %r_asp

r_u4:
  %u4 = call i32 @av2_br_read_bit(ptr %br)
  br label %r_asp

r_asp:
  %uneven4 = phi i32 [ 0, %r_extp ], [ %u4, %r_u4 ]
  %asp_f = call i32 @av2_br_read_bit(ptr %br)
  %has_asp = icmp ne i32 %asp_f, 0
  br i1 %has_asp, label %r_asp2, label %r_seg_grp

r_asp2:
  %asp_b = call i32 @av2_br_read_bit(ptr %br)
  %asp_bp1 = add i32 %asp_b, 1
  br label %r_seg_grp

r_seg_grp:
  %asp_log2 = phi i32 [ 3, %r_asp ], [ %asp_bp1, %r_asp2 ]

  ; segmentation (2 bits: ext_seg, seg_info_present + if seg_info_present: allow_change(1) + max_seg*3 bits)
  %_extseg = call i32 @av2_br_read_bit(ptr %br)
  %_seginfo = call i32 @av2_br_read_bit(ptr %br)
  %has_segi = icmp ne i32 %_seginfo, 0
  br i1 %has_segi, label %r_seg_info, label %r_intra_grp
r_seg_info:
  %_seg_chg = call i32 @av2_br_read_bit(ptr %br)
  %is_extseg = icmp ne i32 %_extseg, 0
  %seg_bits = select i1 %is_extseg, i32 48, i32 24
  %_seg_m = call i64 @av2_br_read_bits(ptr %br, i32 %seg_bits)
  br label %r_intra_grp
r_intra_grp:

  ; intra tools (8 bits for I420: dip(1), edge(1), mrl(1), cfl(1), cfl_ds(2), mhccp(1), ibp(1))
  %_i8 = call i64 @av2_br_read_bits(ptr %br, i32 8)

  ; inter + scc tools: branch on single_picture_header_flag (%red)
  br i1 %nred, label %r_inter_full, label %r_inter_red

r_inter_red:
  ; single_picture_header_flag == 1: exact AVM v15.0.0 inter + scc reads
  %_rmvb_r = call i32 @av2_br_read_bit(ptr %br) ; enable_refmvbank
  %drl_dr = call i32 @av2_br_read_bit(ptr %br)
  %is_drl_er = icmp eq i32 %drl_dr, 0
  br i1 %is_drl_er, label %r_drl2_r, label %r_bvp_r
r_drl2_r:
  %_drl2_r = call i32 @av2_br_read_bit(ptr %br)
  br label %r_bvp_r
r_bvp_r:
  ; def_max_bvp_drl_bits: quniform(3) -> 1 bit, if 1 read 1 more bit
  %q2_r = call i32 @av2_br_read_bit(ptr %br)
  %q2_ge1r = icmp ne i32 %q2_r, 0
  br i1 %q2_ge1r, label %r_q2xr, label %r_bawp_r
r_q2xr:
  %_q2xr = call i32 @av2_br_read_bit(ptr %br)
  %bvp_r_x = add i32 2, %_q2xr
  br label %r_bawp_r
r_bawp_r:
  %bvp_drl_r = phi i32 [ 1, %r_bvp_r ], [ %bvp_r_x, %r_q2xr ]
  %_afbvp_r = call i32 @av2_br_read_bit(ptr %br) ; allow_frame_max_bvp_drl_bits
  %_bawp_r  = call i32 @av2_br_read_bit(ptr %br) ; enable_bawp
  br label %r_tx_grp

r_inter_full:
  ; single_picture_header_flag == 0: exact AVM v15.0.0 read_sequence_inter_group_tool_flags
  %mm0 = call i32 @av2_br_read_bit(ptr %br) ; INTERINTRA
  %mm1 = call i32 @av2_br_read_bit(ptr %br) ; WARP_CAUSAL
  %mm2 = call i32 @av2_br_read_bit(ptr %br) ; WARP_DELTA
  %mm3 = call i32 @av2_br_read_bit(ptr %br) ; WARP_EXTEND
  %mm01 = or i32 %mm0, %mm1
  %mm23 = or i32 %mm2, %mm3
  %mm_any = or i32 %mm01, %mm23
  %has_mm = icmp ne i32 %mm_any, 0
  br i1 %has_mm, label %r_mm_p, label %chk_wd
r_mm_p:
  %_mmp = call i32 @av2_br_read_bit(ptr %br)
  br label %chk_wd
chk_wd:
  %mm_p_v = phi i32 [ 0, %r_inter_full ], [ %_mmp, %r_mm_p ]
  %mm0_s  = shl i32 %mm0, 1
  %mm1_s  = shl i32 %mm1, 2
  %mm2_s  = shl i32 %mm2, 3
  %mm3_s  = shl i32 %mm3, 4
  %mmp_s  = shl i32 %mm_p_v, 5
  %smm_0  = or i32 1, %mm0_s
  %smm_1  = or i32 %smm_0, %mm1_s
  %smm_2  = or i32 %smm_1, %mm2_s
  %smm_3  = or i32 %smm_2, %mm3_s
  %smm_pk = or i32 %smm_3, %mmp_s
  %has_wd = icmp ne i32 %mm2, 0
  br i1 %has_wd, label %r_6p, label %r_mc
r_6p:
  %_6p = call i32 @av2_br_read_bit(ptr %br)
  br label %r_mc
r_mc:
  %seq_6p_raw = phi i32 [ 0, %chk_wd ], [ %_6p, %r_6p ]
  %_mc = call i32 @av2_br_read_bit(ptr %br) ; enable_masked_compound
  %rfmv = call i32 @av2_br_read_bit(ptr %br) ; enable_ref_frame_mvs
  %has_rfmv = icmp ne i32 %rfmv, 0
  br i1 %has_rfmv, label %r_rrfmv, label %r_ohb
r_rrfmv:
  %_rrfmv = call i32 @av2_br_read_bit(ptr %br)
  br label %r_ohb
r_ohb:
  %rrfmv_v = phi i32 [ 0, %r_mc ], [ %_rrfmv, %r_rrfmv ]
  %ohb64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %ohb32 = trunc i64 %ohb64 to i32
  %oh_nb = add i32 %ohb32, 1
  %_rmvb = call i32 @av2_br_read_bit(ptr %br) ; enable_refmvbank
  %drl_d = call i32 @av2_br_read_bit(ptr %br)
  %is_drl_e = icmp eq i32 %drl_d, 0
  br i1 %is_drl_e, label %r_drl2, label %r_exp_ref
r_drl2:
  %_drl2 = call i32 @av2_br_read_bit(ptr %br)
  %drl2_nz = icmp ne i32 %_drl2, 0
  %drl_ro_e = select i1 %drl2_nz, i32 2, i32 1
  br label %r_exp_ref
r_exp_ref:
  %drl_ro_f = phi i32 [ 0, %r_ohb ], [ %drl_ro_e, %r_drl2 ]
  %_erf = call i32 @av2_br_read_bit(ptr %br) ; enable_explicit_ref_frame_map
  %exp_dpb = call i32 @av2_br_read_bit(ptr %br)
  %has_dpb = icmp ne i32 %exp_dpb, 0
  br i1 %has_dpb, label %r_dpb4, label %r_lt
r_dpb4:
  %_dpb4 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %dpb4_32 = trunc i64 %_dpb4 to i32
  %dpb_exp = add i32 %dpb4_32, 1
  br label %r_lt
r_lt:
  %rf_full = phi i32 [ 8, %r_exp_ref ], [ %dpb_exp, %r_dpb4 ]
  %lt64 = call i64 @av2_br_read_bits(ptr %br, i32 3) ; number_of_bits_for_lt_frame_id
  %lt_nb = trunc i64 %lt64 to i32
  ; def_max_drl_bits = uniform(5) + 1 (m=3: 2 bits if v<3, else 3 bits -> 4 + bit) + allow_frame_max_drl_bits(1)
  %q1 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %q1_32 = trunc i64 %q1 to i32
  %q1_p1 = add i32 %q1_32, 1
  %q1_ge3 = icmp uge i64 %q1, 3
  br i1 %q1_ge3, label %r_q1x, label %r_drl_f
r_q1x:
  %_q1x = call i32 @av2_br_read_bit(ptr %br)
  %mdrl_x = add i32 4, %_q1x
  br label %r_drl_f
r_drl_f:
  %mdrl_full = phi i32 [ %q1_p1, %r_lt ], [ %mdrl_x, %r_q1x ]
  %_afmd = call i32 @av2_br_read_bit(ptr %br)
  ; def_max_bvp_drl_bits (quniform(3): 1 or 2 bits) + allow_frame_max_bvp_drl_bits(1)
  %q2 = call i32 @av2_br_read_bit(ptr %br)
  %q2_ge1 = icmp ne i32 %q2, 0
  br i1 %q2_ge1, label %r_q2x, label %r_bvp_f
r_q2x:
  %_q2x = call i32 @av2_br_read_bit(ptr %br)
  %bvp_f_x = add i32 2, %_q2x
  br label %r_bvp_f
r_bvp_f:
  %bvp_drl_f = phi i32 [ 1, %r_drl_f ], [ %bvp_f_x, %r_q2x ]
  %_afbvp = call i32 @av2_br_read_bit(ptr %br)
  %nsrc64 = call i64 @av2_br_read_bits(ptr %br, i32 2) ; num_same_ref_compound
  %nsrc32 = trunc i64 %nsrc64 to i32
  %tip0 = call i32 @av2_br_read_bit(ptr %br)
  %has_tip = icmp ne i32 %tip0, 0
  br i1 %has_tip, label %r_tip2, label %r_mvtraj
r_tip2:
  %_t2 = call i32 @av2_br_read_bit(ptr %br)
  %tip_p1 = add i32 1, %_t2
  %_thf = call i32 @av2_br_read_bit(ptr %br)
  br label %r_mvtraj
r_mvtraj:
  %tip_v  = phi i32 [ 0, %r_bvp_f ], [ %tip_p1, %r_tip2 ]
  %thf_v  = phi i32 [ 0, %r_bvp_f ], [ %_thf, %r_tip2 ]
  %_mvt = call i32 @av2_br_read_bit(ptr %br) ; mv_traj
  %_bawp = call i32 @av2_br_read_bit(ptr %br) ; bawp
  %_cwp = call i32 @av2_br_read_bit(ptr %br) ; cwp
  %_imb = call i32 @av2_br_read_bit(ptr %br) ; imp_msk_bld
  %lfs = call i32 @av2_br_read_bit(ptr %br) ; lf_sub_pu
  %tip_is1 = icmp eq i32 %tip_v, 1
  %lfs_nz  = icmp ne i32 %lfs, 0
  %need_tipqp = and i1 %tip_is1, %lfs_nz
  br i1 %need_tipqp, label %r_tipqp, label %r_intertools2
r_tipqp:
  %_tipqp = call i32 @av2_br_read_bit(ptr %br)
  br label %r_intertools2
r_intertools2:
  %tipqp_v = phi i32 [ 0, %r_mvtraj ], [ %_tipqp, %r_tipqp ]
  %opfl64 = call i64 @av2_br_read_bits(ptr %br, i32 2) ; opfl_refine (2 bits)
  %opfl = trunc i64 %opfl64 to i32
  %rmv = call i32 @av2_br_read_bit(ptr %br) ; refinemv
  %tip_nz_tr = icmp ne i32 %tip_v, 0
  %or_op_rmv = or i32 %opfl, %rmv
  %or_nz_tr  = icmp ne i32 %or_op_rmv, 0
  %need_trmv = and i1 %tip_nz_tr, %or_nz_tr
  br i1 %need_trmv, label %r_trmv, label %r_intertools2_rest
r_trmv:
  %_trmv = call i32 @av2_br_read_bit(ptr %br) ; tip_refine_mv
  br label %r_intertools2_rest
r_intertools2_rest:
  %trmv_v = phi i32 [ 0, %r_intertools2 ], [ %_trmv, %r_trmv ]
  %_bru = call i32 @av2_br_read_bit(ptr %br) ; bru
  %_amvd = call i32 @av2_br_read_bit(ptr %br) ; adaptive_mvd
  %_msd = call i32 @av2_br_read_bit(ptr %br) ; mvd_sign_derive
  %_fmvr = call i32 @av2_br_read_bit(ptr %br) ; flex_mvres
  %_gm = call i32 @av2_br_read_bit(ptr %br) ; global_motion
  %_srff = call i32 @av2_br_read_bit(ptr %br) ; short_refresh_frame_flags
  br label %r_scc_common

r_scc_common:
  ; read_sequence_scc_group_tool_flags (only when !single_picture_header_flag)
  %sct_sel = call i32 @av2_br_read_bit(ptr %br)
  %is_sct_adp = icmp ne i32 %sct_sel, 0
  br i1 %is_sct_adp, label %r_imv_chk, label %r_sct_fix
r_sct_fix:
  %sct_f = call i32 @av2_br_read_bit(ptr %br)
  br label %r_imv_chk
r_imv_chk:
  %sct_val = phi i32 [ 2, %r_scc_common ], [ %sct_f, %r_sct_fix ]
  %sct_gt0 = icmp sgt i32 %sct_val, 0
  br i1 %sct_gt0, label %r_imv, label %r_tx_grp
r_imv:
  %imv_sel = call i32 @av2_br_read_bit(ptr %br)
  %is_imv_fix = icmp eq i32 %imv_sel, 0
  br i1 %is_imv_fix, label %r_imv_f, label %r_tx_grp
r_imv_f:
  %_imvf = call i32 @av2_br_read_bit(ptr %br)
  br label %r_tx_grp

r_tx_grp:
  %seq_oh_nb = phi i32 [ 0, %r_bawp_r ], [ %oh_nb, %r_imv_chk ], [ %oh_nb, %r_imv ], [ %oh_nb, %r_imv_f ]
  %seq_srff  = phi i32 [ 0, %r_bawp_r ], [ %_srff, %r_imv_chk ], [ %_srff, %r_imv ], [ %_srff, %r_imv_f ]
  %seq_lfs   = phi i32 [ 0, %r_bawp_r ], [ %lfs, %r_imv_chk ], [ %lfs, %r_imv ], [ %lfs, %r_imv_f ]
  %seq_bawp  = phi i32 [ 0, %r_bawp_r ], [ %_bawp, %r_imv_chk ], [ %_bawp, %r_imv ], [ %_bawp, %r_imv_f ]
  %seq_amvd  = phi i32 [ 0, %r_bawp_r ], [ %_amvd, %r_imv_chk ], [ %_amvd, %r_imv ], [ %_amvd, %r_imv_f ]
  %seq_fmvr  = phi i32 [ 0, %r_bawp_r ], [ %_fmvr, %r_imv_chk ], [ %_fmvr, %r_imv ], [ %_fmvr, %r_imv_f ]
  %seq_6pw   = phi i32 [ 0, %r_bawp_r ], [ %seq_6p_raw, %r_imv_chk ], [ %seq_6p_raw, %r_imv ], [ %seq_6p_raw, %r_imv_f ]
  %seq_msd   = phi i32 [ 0, %r_bawp_r ], [ %_msd, %r_imv_chk ], [ %_msd, %r_imv ], [ %_msd, %r_imv_f ]
  %seq_sct = phi i32 [ 2, %r_bawp_r ], [ %sct_val, %r_imv_chk ], [ %sct_val, %r_imv ], [ %sct_val, %r_imv_f ]
  %seq_imv = phi i32 [ 2, %r_bawp_r ], [ 0, %r_imv_chk ], [ 2, %r_imv ], [ %_imvf, %r_imv_f ]
  %seq_rfmv  = phi i32 [ 0, %r_bawp_r ], [ %rfmv, %r_imv_chk ], [ %rfmv, %r_imv ], [ %rfmv, %r_imv_f ]
  %seq_rrfmv = phi i32 [ 0, %r_bawp_r ], [ %rrfmv_v, %r_imv_chk ], [ %rrfmv_v, %r_imv ], [ %rrfmv_v, %r_imv_f ]
  %seq_erf   = phi i32 [ 0, %r_bawp_r ], [ %_erf, %r_imv_chk ], [ %_erf, %r_imv ], [ %_erf, %r_imv_f ]
  %seq_rf  = phi i32 [ 2, %r_bawp_r ], [ %rf_full, %r_imv_chk ], [ %rf_full, %r_imv ], [ %rf_full, %r_imv_f ]
  %seq_nsrc = phi i32 [ 0, %r_bawp_r ], [ %nsrc32, %r_imv_chk ], [ %nsrc32, %r_imv ], [ %nsrc32, %r_imv_f ]
  %seq_mdrl = phi i32 [ 3, %r_bawp_r ], [ %mdrl_full, %r_imv_chk ], [ %mdrl_full, %r_imv ], [ %mdrl_full, %r_imv_f ]
  %seq_drlr = phi i32 [ 0, %r_bawp_r ], [ %drl_ro_f, %r_imv_chk ], [ %drl_ro_f, %r_imv ], [ %drl_ro_f, %r_imv_f ]
  %seq_cwp  = phi i32 [ 0, %r_bawp_r ], [ %_cwp, %r_imv_chk ], [ %_cwp, %r_imv ], [ %_cwp, %r_imv_f ]
  %seq_rmv  = phi i32 [ 0, %r_bawp_r ], [ %rmv,  %r_imv_chk ], [ %rmv,  %r_imv ], [ %rmv,  %r_imv_f ]
  %seq_afmd = phi i32 [ 0, %r_bawp_r ], [ %_afmd, %r_imv_chk ], [ %_afmd, %r_imv ], [ %_afmd, %r_imv_f ]
  %seq_bvp_drl = phi i32 [ %bvp_drl_r, %r_bawp_r ], [ %bvp_drl_f, %r_imv_chk ], [ %bvp_drl_f, %r_imv ], [ %bvp_drl_f, %r_imv_f ]
  %seq_afbvp = phi i32 [ %_afbvp_r, %r_bawp_r ], [ %_afbvp, %r_imv_chk ], [ %_afbvp, %r_imv ], [ %_afbvp, %r_imv_f ]
  %seq_opfl = phi i32 [ 0, %r_bawp_r ], [ %opfl, %r_imv_chk ], [ %opfl, %r_imv ], [ %opfl, %r_imv_f ]
  %seq_mm_f = phi i32 [ 1, %r_bawp_r ], [ %smm_pk, %r_imv_chk ], [ %smm_pk, %r_imv ], [ %smm_pk, %r_imv_f ]
  %seq_mc_f = phi i32 [ 0, %r_bawp_r ], [ %_mc, %r_imv_chk ], [ %_mc, %r_imv ], [ %_mc, %r_imv_f ]
  %seq_gm_f = phi i32 [ 0, %r_bawp_r ], [ %_gm, %r_imv_chk ], [ %_gm, %r_imv ], [ %_gm, %r_imv_f ]
  %seq_tip_v   = phi i32 [ 0, %r_bawp_r ], [ %tip_v, %r_imv_chk ], [ %tip_v, %r_imv ], [ %tip_v, %r_imv_f ]
  %seq_thf_v   = phi i32 [ 0, %r_bawp_r ], [ %thf_v, %r_imv_chk ], [ %thf_v, %r_imv ], [ %thf_v, %r_imv_f ]
  %seq_trmv_v  = phi i32 [ 0, %r_bawp_r ], [ %trmv_v, %r_imv_chk ], [ %trmv_v, %r_imv ], [ %trmv_v, %r_imv_f ]
  %seq_tipqp_v = phi i32 [ 0, %r_bawp_r ], [ %tipqp_v, %r_imv_chk ], [ %tipqp_v, %r_imv ], [ %tipqp_v, %r_imv_f ]
  %seq_rmvb    = phi i32 [ %_rmvb_r, %r_bawp_r ], [ %_rmvb, %r_imv_chk ], [ %_rmvb, %r_imv ], [ %_rmvb, %r_imv_f ]
  %seq_imb     = phi i32 [ 0, %r_bawp_r ], [ %_imb, %r_imv_chk ], [ %_imb, %r_imv ], [ %_imb, %r_imv_f ]
  %seq_mvt     = phi i32 [ 0, %r_bawp_r ], [ %_mvt, %r_imv_chk ], [ %_mvt, %r_imv ], [ %_mvt, %r_imv_f ]
  ; Exact read_sequence_transform_quant_entropy_group_tool_flags (decodeframe.c:6297)
  %fsc = call i32 @av2_br_read_bit(ptr %br)
  %no_fsc = icmp eq i32 %fsc, 0
  br i1 %no_fsc, label %r_idtx_i, label %r_tx_rest
r_idtx_i:
  %_idtxi = call i32 @av2_br_read_bit(ptr %br)
  br label %r_tx_rest
r_tx_rest:
  %idtx_i = phi i32 [ 1, %r_tx_grp ], [ %_idtxi, %r_idtx_i ]
  %_ist_i = call i32 @av2_br_read_bit(ptr %br)       ; enable_ist (intra) -> seq[18] bit 10
  %_ist_n = call i32 @av2_br_read_bit(ptr %br)       ; enable_inter_ist   -> seq[18] bit 11
  %_cdct = call i32 @av2_br_read_bit(ptr %br)         ; enable_chroma_dctonly
  br i1 %nred, label %r_iddt, label %r_tx_tail
r_iddt:
  %_iddt = call i32 @av2_br_read_bit(ptr %br)         ; enable_inter_ddt
  br label %r_tx_tail
r_tx_tail:
  %seq_iddt = phi i32 [ 0, %r_tx_rest ], [ %_iddt, %r_iddt ]
  %_rtps = call i32 @av2_br_read_bit(ptr %br)         ; reduced_tx_part_set
  %_cctx = call i32 @av2_br_read_bit(ptr %br)         ; enable_cctx
  %tcq0 = call i32 @av2_br_read_bit(ptr %br)          ; enable_tcq
  %tcq_nz = icmp ne i32 %tcq0, 0
  %tcq_ex = and i1 %tcq_nz, %nred
  br i1 %tcq_ex, label %r_tcq2, label %r_ph_chk
r_tcq2:
  %tcq_b2 = call i32 @av2_br_read_bit(ptr %br)
  %tcq_v2 = add i32 %tcq0, %tcq_b2
  br label %r_ph_chk
r_ph_chk:
  %tcq = phi i32 [ %tcq0, %r_tx_tail ], [ %tcq_v2, %r_tcq2 ]
  %ph_c0 = icmp eq i32 %tcq, 0
  %ph_c2 = icmp sge i32 %tcq, 2
  %has_ph = or i1 %ph_c0, %ph_c2
  br i1 %has_ph, label %r_ph, label %r_avgcdf_chk
r_ph:
  %_ph = call i32 @av2_br_read_bit(ptr %br)           ; enable_parity_hiding
  br label %r_avgcdf_chk
r_avgcdf_chk:
  %ph_seq = phi i32 [ 0, %r_ph_chk ], [ %_ph, %r_ph ]
  br i1 %nred, label %r_avgcdf, label %r_quant_grp
r_avgcdf:
  %acdf = call i32 @av2_br_read_bit(ptr %br)          ; enable_avg_cdf
  %has_acdf = icmp ne i32 %acdf, 0
  br i1 %has_acdf, label %r_acdf_t, label %r_quant_grp
r_acdf_t:
  %_acdft = call i32 @av2_br_read_bit(ptr %br)        ; avg_cdf_type
  br label %r_quant_grp
r_quant_grp:
  %acdf_fin  = phi i32 [ 0, %r_avgcdf_chk ], [ %acdf, %r_avgcdf ], [ %acdf, %r_acdf_t ]
  %acdft_fin = phi i32 [ 0, %r_avgcdf_chk ], [ 0, %r_avgcdf ], [ %_acdft, %r_acdf_t ]

  ; Exact AVM v15.0.0 quantflags (decodeframe.c:6344-6367)
  %sepuv = call i32 @av2_br_read_bit(ptr %br)
  %aceqdc = call i32 @av2_br_read_bit(ptr %br)
  %neq_dc = icmp eq i32 %aceqdc, 0
  br i1 %neq_dc, label %r_q_neq, label %r_q_uvac
r_q_neq:
  %_bydc = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %ydcdq_n = call i32 @av2_br_read_bit(ptr %br)
  %_buvdc = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %uvdcdq_n = call i32 @av2_br_read_bit(ptr %br)
  br label %r_q_uvac
r_q_uvac:
  %ydcdq  = phi i32 [ 0, %r_quant_grp ], [ %ydcdq_n,  %r_q_neq ]
  %uvdcdq = phi i32 [ 0, %r_quant_grp ], [ %uvdcdq_n, %r_q_neq ]
  %_buvac = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %buvac32 = trunc i64 %_buvac to i32
  %buvac_s = sub i32 %buvac32, 23
  %uvacdq0 = call i32 @av2_br_read_bit(ptr %br)
  %buvac_m = and i32 %buvac_s, 255
  %buvac_sh = shl i32 %buvac_m, 8
  %uvacdq = or i32 %uvacdq0, %buvac_sh

  ; Exact AVM v15.0.0 read_sequence_filter_group_tool_flags (decodeframe.c:6248)
  %_dlf = call i32 @av2_br_read_bit(ptr %br)
  %cdef = call i32 @av2_br_read_bit(ptr %br)
  %gdf = call i32 @av2_br_read_bit(ptr %br)
  %gdf_nz = icmp ne i32 %gdf, 0
  %sb_is64 = icmp eq i32 %sbsz, 64
  %need_gdf_u = and i1 %gdf_nz, %sb_is64
  br i1 %need_gdf_u, label %r_gdf_u, label %r_rst_chk_pre
r_rst_chk_pre:
  br label %r_rst_chk
r_gdf_u:
  %_gdfu = call i32 @av2_br_read_bit(ptr %br)
  br label %r_rst_chk
r_rst_chk:
  %gdfu_fin = phi i32 [ 1, %r_rst_chk_pre ], [ %_gdfu, %r_gdf_u ]
  %rst = call i32 @av2_br_read_bit(ptr %br)
  %has_rst = icmp ne i32 %rst, 0
  br i1 %has_rst, label %r_rstm, label %r_ccso

r_rstm:
  %no_pc = call i32 @av2_br_read_bit(ptr %br)
  %no_nsy = call i32 @av2_br_read_bit(ptr %br)
  %nsy2 = shl i32 %no_nsy, 1
  %lry = or i32 %nsy2, %no_pc
  %uv_ovr = call i32 @av2_br_read_bit(ptr %br)
  %has_uvo = icmp ne i32 %uv_ovr, 0
  br i1 %has_uvo, label %r_rstuv, label %r_rstuv_def

r_rstuv:
  %no_nsuv = call i32 @av2_br_read_bit(ptr %br)
  %nsuv2 = shl i32 %no_nsuv, 1
  %lruv_o = or i32 %nsuv2, 1
  br label %r_ccso

r_rstuv_def:
  %lruv_d = or i32 %lry, 1
  br label %r_ccso

r_ccso:
  %rst_my = phi i32 [ 3, %r_rst_chk ], [ %lry, %r_rstuv ], [ %lry, %r_rstuv_def ]
  %rst_muv = phi i32 [ 3, %r_rst_chk ], [ %lruv_o, %r_rstuv ], [ %lruv_d, %r_rstuv_def ]
  %ccso = call i32 @av2_br_read_bit(ptr %br)
  %has_ccso = icmp ne i32 %ccso, 0
  br i1 %has_ccso, label %r_ccso_u, label %r_cdef_sk_chk
r_ccso_u:
  %_ccsou = call i32 @av2_br_read_bit(ptr %br)
  br label %r_cdef_sk_chk
r_cdef_sk_chk:
  %ccso_u = phi i32 [ 0, %r_ccso ], [ %_ccsou, %r_ccso_u ]
  br i1 %nred, label %r_cdef_sk, label %r_df_bits
r_cdef_sk:
  %csk0 = call i32 @av2_br_read_bit(ptr %br)
  %csk_is0 = icmp eq i32 %csk0, 0
  br i1 %csk_is0, label %r_cdef_sk2, label %r_df_bits
r_cdef_sk2:
  %csk1 = call i32 @av2_br_read_bit(ptr %br)
  %csk1_is0 = icmp eq i32 %csk1, 0
  %csk1_v = select i1 %csk1_is0, i32 2, i32 0
  br label %r_df_bits
r_df_bits:
  %cdef_sk_f = phi i32 [ 2, %r_cdef_sk_chk ], [ 1, %r_cdef_sk ], [ %csk1_v, %r_cdef_sk2 ]
  %df_b64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %df_b32 = trunc i64 %df_b64 to i32
  %df_bits = add i32 2, %df_b32

  ; Exact AVM v15.0.0 read_sequence_tile_config (decodeframe.c:6008)
  %_ti = call i32 @av2_br_read_bit(ptr %br)
  %has_seq_ti = icmp ne i32 %_ti, 0
  br i1 %has_seq_ti, label %r_seq_ti, label %r_fg_ext
r_seq_ti:
  %allow_tic = call i32 @av2_br_read_bit(ptr %br) ; allow_tile_info_change
  %_st_unif  = call i32 @av2_br_read_bit(ptr %br) ; uniform_spacing
  %no_tic = icmp eq i32 %allow_tic, 0
  %reuse_ti_v = zext i1 %no_tic to i32
  br label %r_fg_ext
r_fg_ext:
  %reuse_tile = phi i32 [ 0, %r_df_bits ], [ %reuse_ti_v, %r_seq_ti ]
  %_fg = call i32 @av2_br_read_bit(ptr %br)
  %_ex = call i32 @av2_br_read_bit(ptr %br)

  %b1 = load i64, ptr %p_pos, align 8
  %db64 = sub i64 %b1, %b0
  %db = trunc i64 %db64 to i32

  ; Store key sequence header fields
  %p0  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 0
  %p1  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 1
  %p2  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 2
  %p3  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 3
  %p4  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 4
  %p5  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 5
  %p6  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 6
  %p7  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 7
  %p8  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 8
  %p9  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 9
  %p10 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 10
  %p11 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 11
  %p12 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 12
  %p13 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 13
  %p14 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 14
  %p15 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 15
  %p17 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 17
  %p19 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 19
  %p20 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 20
  %p21 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 21
  %p22 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 22
  %p23 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 23
  %p24 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 24
  %p25 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 25
  %p26 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 26
  %p27 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 27
  %p28 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 28
  %p29 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 29
  %p30 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 30
  %p31 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 31
  %p34 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 34

  store i32 %id, ptr %p0, align 4
  store i32 %prof, ptr %p1, align 4
  store i32 %red, ptr %p2, align 4
  store i32 %lvl, ptr %p3, align 4
  store i32 %lay, ptr %p4, align 4
  store i32 %hbd, ptr %p5, align 4
  store i32 %bd, ptr %p6, align 4
  store i32 %mw, ptr %p7, align 4
  store i32 %mh, ptr %p8, align 4
  store i32 %sbsz_idx, ptr %p9, align 4
  store i32 %sbsz, ptr %p10, align 4
  store i32 %sdp, ptr %p11, align 4
  store i32 %extp, ptr %p12, align 4
  store i32 %uneven4, ptr %p13, align 4
  store i32 %asp_log2, ptr %p14, align 4
  store i32 %seq_sct, ptr %p15, align 4
  %p16 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 16
  %rfmv_sh  = shl i32 %seq_rfmv, 8
  %rrfmv_sh = shl i32 %seq_rrfmv, 9
  %erf_sh   = shl i32 %seq_erf, 10
  %mdrl_sh  = shl i32 %seq_mdrl, 12
  %i8_32    = trunc i64 %_i8 to i32
  %i8_sh    = shl i32 %i8_32, 16
  %cwp_sh   = shl i32 %seq_cwp, 24
  %rmv_sh   = shl i32 %seq_rmv, 25
  %opfl_sh  = shl i32 %seq_opfl, 26
  %nsrc_sh  = shl i32 %seq_nsrc, 2
  %mvt_sh   = shl i32 %seq_mvt, 4
  %afmd_sh  = shl i32 %seq_afmd, 5
  %bvpd_sh  = shl i32 %seq_bvp_drl, 6
  %afbvp_sh = shl i32 %seq_afbvp, 11
  %imv_pk0a = or i32 %seq_imv, %nsrc_sh
  %imv_pk0b = or i32 %imv_pk0a, %mvt_sh
  %imv_pk0c = or i32 %imv_pk0b, %afmd_sh
  %imv_pk0d = or i32 %imv_pk0c, %bvpd_sh
  %imv_pk0e = or i32 %imv_pk0d, %afbvp_sh
  %imv_pk0  = or i32 %imv_pk0e, %rfmv_sh
  %imv_pk1  = or i32 %imv_pk0, %rrfmv_sh
  %imv_pk1e = or i32 %imv_pk1, %erf_sh
  %imv_pk2  = or i32 %imv_pk1e, %mdrl_sh
  %imv_pk3  = or i32 %imv_pk2, %i8_sh
  %imv_pk4  = or i32 %imv_pk3, %cwp_sh
  %imv_pk5  = or i32 %imv_pk4, %rmv_sh
  %drlr_sh  = shl i32 %seq_drlr, 30
  %imv_pk6  = or i32 %imv_pk5, %opfl_sh
  %imv_pk   = or i32 %imv_pk6, %drlr_sh
  store i32 %imv_pk, ptr %p16, align 4
  store i32 %tcq, ptr %p17, align 4
  %p18 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 18
  %idtx_sh = shl i32 %idtx_i, 8
  %fsc_sh  = shl i32 %fsc, 9
  %ist_i_sh = shl i32 %_ist_i, 10
  %ist_n_sh = shl i32 %_ist_n, 11
  %ist_sh   = or i32 %ist_i_sh, %ist_n_sh
  %cctx_sh = shl i32 %_cctx, 12
  %ph_sh   = shl i32 %ph_seq, 13
  %cdct_en = xor i32 %_cdct, 1
  %cdct_sh = shl i32 %cdct_en, 14
  %mono_sh = shl i32 %mono_fin, 15
  %srff_sh = shl i32 %seq_srff, 16
  %lfs_sh  = shl i32 %seq_lfs, 17
  %bawp_sh = shl i32 %seq_bawp, 18
  %esdp_sh = shl i32 %ext_sdp_s, 19
  %amvd_sh = shl i32 %seq_amvd, 20
  %fmvr_sh = shl i32 %seq_fmvr, 21
  %s6pw_sh = shl i32 %seq_6pw, 22
  %msd_sh  = shl i32 %seq_msd, 23
  %p18_0   = or i32 %reuse_tile, %idtx_sh
  %p18_1   = or i32 %p18_0, %fsc_sh
  %p18_2   = or i32 %p18_1, %ist_sh
  %p18_3   = or i32 %p18_2, %cctx_sh
  %p18_4   = or i32 %p18_3, %ph_sh
  %p18_5   = or i32 %p18_4, %cdct_sh
  %p18_6   = or i32 %p18_5, %mono_sh
  %p18_7   = or i32 %p18_6, %srff_sh
  %p18_8   = or i32 %p18_7, %lfs_sh
  %p18_9   = or i32 %p18_8, %bawp_sh
  %p18_10  = or i32 %p18_9, %esdp_sh
  %p18_11  = or i32 %p18_10, %amvd_sh
  %p18_12  = or i32 %p18_11, %fmvr_sh
  %p18_13  = or i32 %p18_12, %s6pw_sh
  %p18_14  = or i32 %p18_13, %msd_sh
  %stip_sh = shl i32 %seq_tip_v, 24
  %sthf_sh = shl i32 %seq_thf_v, 26
  %strm_sh = shl i32 %seq_trmv_v, 27
  %stqp_sh = shl i32 %seq_tipqp_v, 28
  %p18_15  = or i32 %p18_14, %stip_sh
  %p18_16  = or i32 %p18_15, %sthf_sh
  %p18_17  = or i32 %p18_16, %strm_sh
  %p18_18  = or i32 %p18_17, %stqp_sh
  %siddt_sh = shl i32 %seq_iddt, 29
  %p18_19  = or i32 %p18_18, %siddt_sh
  %srmvb_sh = shl i32 %seq_rmvb, 30
  %p18_20  = or i32 %p18_19, %srmvb_sh
  %simb_sh = shl i32 %seq_imb, 31
  %p18_21  = or i32 %p18_20, %simb_sh
  %has_ml_b = icmp sgt i32 %ml_fin, 0
  %has_ml_i = zext i1 %has_ml_b to i32
  %has_ml_sh = shl i32 %has_ml_i, 1
  %p18_pk  = or i32 %p18_21, %has_ml_sh
  store i32 %p18_pk, ptr %p18, align 4
  store i32 %sepuv, ptr %p19, align 4
  store i32 %aceqdc, ptr %p20, align 4
  store i32 %ydcdq, ptr %p21, align 4
  store i32 %uvdcdq, ptr %p22, align 4
  store i32 %uvacdq, ptr %p23, align 4
  store i32 %cdef, ptr %p24, align 4
  store i32 %cdef_sk_f, ptr %p25, align 4
  %gdfu_sh = shl i32 %gdfu_fin, 1
  %dlf_sh  = shl i32 %_dlf, 2
  %gdf_pk0 = or i32 %gdf, %gdfu_sh
  %gdf_pk  = or i32 %gdf_pk0, %dlf_sh
  store i32 %gdf_pk, ptr %p26, align 4
  store i32 %rst, ptr %p27, align 4
  store i32 %rst_my, ptr %p28, align 4
  store i32 %rst_muv, ptr %p29, align 4
  %ccso_u_sh = shl i32 %ccso_u, 1
  %ccso_pk   = or i32 %ccso, %ccso_u_sh
  store i32 %ccso_pk, ptr %p30, align 4
  store i32 3, ptr %p31, align 4 ; df_par_bits = 3
  %p32 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 32
  store i32 %seq_oh_nb, ptr %p32, align 4
  %p33 = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 33
  store i32 %seq_rf, ptr %p33, align 4
  %smm_sh   = shl i32 %seq_mm_f, 16
  %smc_sh   = shl i32 %seq_mc_f, 22
  %sgm_sh   = shl i32 %seq_gm_f, 23
  %sacdf_sh = shl i32 %acdf_fin, 24
  %sacdt_sh = shl i32 %acdft_fin, 25
  %db_pk0 = or i32 %db, %smm_sh
  %db_pk1 = or i32 %db_pk0, %smc_sh
  %db_pk2 = or i32 %db_pk1, %sgm_sh
  %db_pk3 = or i32 %db_pk2, %sacdf_sh
  %db_pk  = or i32 %db_pk3, %sacdt_sh
  store i32 %db_pk, ptr %p34, align 4
  ret i32 0
}

; Exact AVM v15.0.0 Frame Header + Tile Header parser matching dav2d/src/obu.c bit-for-bit.
; Expects %br positioned at byte 0 of the OBU_CLOSED_LOOP_KF / OBU_FRAME payload.
define i32 @avm_v15_parse_frame_hdr_exact(ptr %br, ptr %seq, i32 %obu_type, ptr %fh) {
entry:
  %rc = call i32 @avm_v15_parse_frame_hdr_lr(ptr %br, ptr %seq, i32 %obu_type, ptr %fh, i32 0, ptr null)
  ret i32 %rc
}

; Extended entry point accepting ref_lr_cnt (number of active refs with ns_wiener_y frame_filters_on)
; and out_lr_flt16 (16-byte signed i8 buffer for decoded Y NS_WIENER filter taps).
define i32 @avm_v15_parse_frame_hdr_lr(ptr %br, ptr %seq, i32 %obu_type, ptr %fh,
                                       i32 %ref_lr_cnt, ptr %out_lr_flt16) {
entry:
  %rc = call i32 @avm_v15_parse_frame_hdr_ex(ptr %br, ptr %seq, i32 %obu_type, ptr %fh, i32 %ref_lr_cnt, ptr %out_lr_flt16, ptr null)
  ret i32 %rc
}

define internal void @avm_parse_tile_info_helper(ptr %br, ptr %seq, i32 %mw, i32 %mh, ptr %out_l2c, ptr %out_l2r, ptr %out_tsb) {
entry:
  %_t_unif = call i32 @av2_br_read_bit(ptr %br)
  %p_sbsz = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 10
  %sbsz_fh = load i32, ptr %p_sbsz, align 4
  %sbsz_m1 = sub i32 %sbsz_fh, 1
  %w_p = add i32 %mw, %sbsz_m1
  %sb_cols = sdiv i32 %w_p, %sbsz_fh
  %h_p = add i32 %mh, %sbsz_m1
  %sb_rows = sdiv i32 %h_p, %sbsz_fh
  %multi_c = icmp sgt i32 %sb_cols, 1
  br i1 %multi_c, label %t_col_loop, label %t_row_chk
t_col_loop:
  %l2c = phi i32 [ 0, %entry ], [ %l2c_n, %t_col_cont ]
  %tc_b = call i32 @av2_br_read_bit(ptr %br)
  %tc_more = icmp ne i32 %tc_b, 0
  br i1 %tc_more, label %t_col_cont, label %t_row_chk
t_col_cont:
  %l2c_n = add i32 %l2c, 1
  %tc_lim = shl i32 1, %l2c_n
  %tc_lt = icmp slt i32 %tc_lim, %sb_cols
  br i1 %tc_lt, label %t_col_loop, label %t_row_chk
t_row_chk:
  %l2c_f = phi i32 [ 0, %entry ], [ %l2c, %t_col_loop ], [ %l2c_n, %t_col_cont ]
  %multi_r = icmp sgt i32 %sb_rows, 1
  br i1 %multi_r, label %t_row_loop, label %t_extra_chk
t_row_loop:
  %l2r = phi i32 [ 0, %t_row_chk ], [ %l2r_n, %t_row_cont ]
  %tr_b = call i32 @av2_br_read_bit(ptr %br)
  %tr_more = icmp ne i32 %tr_b, 0
  br i1 %tr_more, label %t_row_cont, label %t_extra_chk
t_row_cont:
  %l2r_n = add i32 %l2r, 1
  %tr_lim = shl i32 1, %l2r_n
  %tr_lt = icmp slt i32 %tr_lim, %sb_rows
  br i1 %tr_lt, label %t_row_loop, label %t_extra_chk
t_extra_chk:
  %l2r_f = phi i32 [ 0, %t_row_chk ], [ %l2r, %t_row_loop ], [ %l2r_n, %t_row_cont ]
  %l2_sum = add i32 %l2c_f, %l2r_f
  %has_mt = icmp sgt i32 %l2_sum, 0
  br i1 %has_mt, label %t_read_extra, label %t_done
t_read_extra:
  %_cutid = call i64 @av2_br_read_bits(ptr %br, i32 %l2_sum)
  %tsb64  = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %tsb32  = trunc i64 %tsb64 to i32
  %tsb_v  = add i32 %tsb32, 1
  br label %t_done
t_done:
  %tsb_f = phi i32 [ 0, %t_extra_chk ], [ %tsb_v, %t_read_extra ]
  store i32 %l2c_f, ptr %out_l2c, align 4
  store i32 %l2r_f, ptr %out_l2r, align 4
  store i32 %tsb_f, ptr %out_tsb, align 4
  ret void
}

define i32 @avm_v15_parse_frame_hdr_ex(ptr %br, ptr %seq, i32 %obu_type, ptr %fh,
                                       i32 %ref_cnt_pk, ptr %out_lr_flt16, ptr %gmv_out) {
entry:
  %rc = call i32 @avm_v15_parse_frame_hdr_v2(ptr %br, ptr %seq, i32 %obu_type, ptr %fh,
                                            i32 %ref_cnt_pk, ptr %out_lr_flt16, ptr %gmv_out, ptr null)
  ret i32 %rc
}

define i32 @avm_v15_parse_frame_hdr_v2(ptr %br, ptr %seq, i32 %obu_type, ptr %fh,
                                       i32 %ref_cnt_pk, ptr %out_lr_flt16, ptr %gmv_out, ptr %out_ccso) {
entry:
  %rc = call i32 @avm_v15_parse_frame_hdr_v3(ptr %br, ptr %seq, i32 %obu_type, ptr %fh,
                                            i32 %ref_cnt_pk, ptr %out_lr_flt16, ptr %gmv_out, ptr %out_ccso, ptr null)
  ret i32 %rc
}

define internal i32 @av2_br_read_ref_uniform(ptr %br, i32 %max_v, i32 %def_v) {
entry:
  %chg = call i32 @av2_br_read_bit(ptr %br)
  %is_chg = icmp ne i32 %chg, 0
  br i1 %is_chg, label %rd, label %ret_def
ret_def:
  ret i32 %def_v
rd:
  %is_m3 = icmp eq i32 %max_v, 3
  br i1 %is_m3, label %rd1, label %rd2
rd1:
  %r1 = call i32 @av2_br_read_bit(ptr %br)
  br label %adj
rd2:
  %r2_64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %r2 = trunc i64 %r2_64 to i32
  br label %adj
adj:
  %res = phi i32 [ %r1, %rd1 ], [ %r2, %rd2 ]
  %ge_d = icmp uge i32 %res, %def_v
  %inc  = zext i1 %ge_d to i32
  %out  = add i32 %res, %inc
  ret i32 %out
}

define i32 @avm_v15_parse_frame_hdr_v3(ptr %br, ptr %seq, i32 %obu_type, ptr %fh,
                                       i32 %ref_cnt_pk, ptr %out_lr_flt16, ptr %gmv_out, ptr %out_ccso, ptr %out_cdef_str) {
entry:
  %rc = call i32 @avm_v15_parse_frame_hdr_v4(ptr %br, ptr %seq, i32 %obu_type, ptr %fh,
                                            i32 %ref_cnt_pk, ptr %out_lr_flt16, ptr %gmv_out, ptr %out_ccso, ptr %out_cdef_str, ptr null)
  ret i32 %rc
}

define i32 @avm_v15_parse_frame_hdr_v4(ptr %br, ptr %seq, i32 %obu_type, ptr %fh,
                                       i32 %ref_cnt_pk, ptr %out_lr_flt16, ptr %gmv_out, ptr %out_ccso, ptr %out_cdef_str, ptr %dpb_lr_bank) {
entry:
  %has_lr_bank = icmp ne ptr %dpb_lr_bank, null
  %has_cdef_str = icmp ne ptr %out_cdef_str, null
  br i1 %has_cdef_str, label %clr_cdef_str, label %chk_ccso_clr
clr_cdef_str:
  call void @llvm.memset.p0.i64(ptr align 1 %out_cdef_str, i8 0, i64 16, i1 false)
  br label %chk_ccso_clr
chk_ccso_clr:
  %has_ccso_out = icmp ne ptr %out_ccso, null
  br i1 %has_ccso_out, label %clr_ccso_out, label %entry_cont
clr_ccso_out:
  call void @llvm.memset.p0.i64(ptr align 1 %out_ccso, i8 0, i64 240, i1 false)
  br label %entry_cont
entry_cont:
  %ref_lr_cnt = and i32 %ref_cnt_pk, 65535
  %imp_nr0    = lshr i32 %ref_cnt_pk, 16
  %imp_nr_nz  = icmp ne i32 %imp_nr0, 0
  %imp_nr     = select i1 %imp_nr_nz, i32 %imp_nr0, i32 %ref_lr_cnt
  call void @llvm.memset.p0.i64(ptr align 4 %fh, i8 0, i64 132, i1 false)
  %has_flto = icmp ne ptr %out_lr_flt16, null
  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %b0 = load i64, ptr %p_pos, align 8

  ; Load sequence header flags
  %p_red  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 2
  %p_lay  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 4
  %p_hbd  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 5
  %p_mw   = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 7
  %p_mh   = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 8
  %p_sbsi = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 9
  %p_sct  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 15
  %p_imv  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 16
  %p_tcq  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 17
  %p_cdef = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 24
  %p_cskp = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 25
  %p_gdf  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 26
  %p_rst  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 27
  %p_rmy  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 28
  %p_rmuv = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 29
  %p_ccso = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 30
  %p_dfp  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 31
  %p_ohnb = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 32
  %p_rf   = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 33

  %red  = load i32, ptr %p_red, align 4
  %lay  = load i32, ptr %p_lay, align 4
  %hbd  = load i32, ptr %p_hbd, align 4
  %mw   = load i32, ptr %p_mw, align 4
  %mh   = load i32, ptr %p_mh, align 4
  %sbsi = load i32, ptr %p_sbsi, align 4
  %sct  = load i32, ptr %p_sct, align 4
  %simv_raw = load i32, ptr %p_imv, align 4
  %simv     = and i32 %simv_raw, 3
  %s_afmd0  = lshr i32 %simv_raw, 5
  %s_afmd   = and i32 %s_afmd0, 1
  %s_bvp0   = lshr i32 %simv_raw, 6
  %s_bvp1   = and i32 %s_bvp0, 3
  %s_bvp_z  = icmp eq i32 %s_bvp1, 0
  %s_bvp_drl = select i1 %s_bvp_z, i32 1, i32 %s_bvp1
  %s_afbvp0 = lshr i32 %simv_raw, 11
  %s_afbvp  = and i32 %s_afbvp0, 1
  %s_mdrl0  = lshr i32 %simv_raw, 12
  %s_mdrl1  = and i32 %s_mdrl0, 7
  %s_mdrl_z = icmp eq i32 %s_mdrl1, 0
  %s_mdrl   = select i1 %s_mdrl_z, i32 1, i32 %s_mdrl1
  %s_rfmv0  = lshr i32 %simv_raw, 8
  %s_rfmv   = and i32 %s_rfmv0, 1
  %s_erf0   = lshr i32 %simv_raw, 10
  %s_erf    = and i32 %s_erf0, 1
  %s_opfl0  = lshr i32 %simv_raw, 26
  %s_opfl   = and i32 %s_opfl0, 3
  %s_rmv0   = lshr i32 %simv_raw, 25
  %s_rmv    = and i32 %s_rmv0, 1
  %stcq = load i32, ptr %p_tcq, align 4
  %p_s18_ph = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 18
  %s18_ph_v = load i32, ptr %p_s18_ph, align 4
  %s_has_ml0 = lshr i32 %s18_ph_v, 1
  %s_has_ml  = and i32 %s_has_ml0, 1
  %sph0     = lshr i32 %s18_ph_v, 13
  %sph      = and i32 %sph0, 1
  %s_mono0  = lshr i32 %s18_ph_v, 15
  %s_mono   = and i32 %s_mono0, 1
  %s_srff0  = lshr i32 %s18_ph_v, 16
  %s_srff   = and i32 %s_srff0, 1
  %s_lfs0   = lshr i32 %s18_ph_v, 17
  %s_lfs    = and i32 %s_lfs0, 1
  %s_bawp0  = lshr i32 %s18_ph_v, 18
  %s_bawp   = and i32 %s_bawp0, 1
  %s_tip0   = lshr i32 %s18_ph_v, 24
  %s_tip    = and i32 %s_tip0, 3
  %s_thf0   = lshr i32 %s18_ph_v, 26
  %s_thf    = and i32 %s_thf0, 1
  %s_trmv0  = lshr i32 %s18_ph_v, 27
  %s_trmv   = and i32 %s_trmv0, 1
  %scdf = load i32, ptr %p_cdef, align 4
  %cskp = load i32, ptr %p_cskp, align 4
  %sgdf_pk = load i32, ptr %p_gdf, align 4
  %sgdf   = and i32 %sgdf_pk, 1
  %sgdf_u0 = lshr i32 %sgdf_pk, 1
  %sgdf_u = and i32 %sgdf_u0, 1
  %sdlf0  = lshr i32 %sgdf_pk, 2
  %sdlf   = and i32 %sdlf0, 1
  %srst = load i32, ptr %p_rst, align 4
  %rmy  = load i32, ptr %p_rmy, align 4
  %rmuv = load i32, ptr %p_rmuv, align 4
  %sccso_pk = load i32, ptr %p_ccso, align 4
  %sccso    = and i32 %sccso_pk, 1
  %sccso_u0 = lshr i32 %sccso_pk, 1
  %sccso_u  = and i32 %sccso_u0, 1
  %dfp  = load i32, ptr %p_dfp, align 4
  %ohnb = load i32, ptr %p_ohnb, align 4
  %s_rf = load i32, ptr %p_rf, align 4
  %is_reg_obu = icmp eq i32 %obu_type, 7
  %is_tip_13  = icmp eq i32 %obu_type, 13
  %is_tip_14  = icmp eq i32 %obu_type, 14
  %is_tip_obu = or i1 %is_tip_13, %is_tip_14
  %not_tip_obu = xor i1 %is_tip_obu, true

  ; 1. first_tile(1) (skipped for hdr-only OBU_TIP), multi_frame_hdr_id(uvlc), seq_hdr_id(uvlc)
  br i1 %is_tip_obu, label %r_fh_ids, label %r_fh_ft
r_fh_ft:
  %_ft = call i32 @av2_br_read_bit(ptr %br)
  br label %r_fh_ids
r_fh_ids:
  %first_tile = phi i32 [ 1, %entry_cont ], [ %_ft, %r_fh_ft ]
  %mfh_id = call i32 @av2_br_read_uvlc(ptr %br)
  %sh_id = call i32 @av2_br_read_uvlc(ptr %br)

  ; 1b. Non-single-picture header fields (AVM v15.0.0 decodeframe.c lines 8140-8438)
  %is_nred = icmp eq i32 %red, 0
  br i1 %is_nred, label %r_fh_nred, label %r_sct_chk

r_fh_nred:
  %is_sw_obu0 = icmp eq i32 %obu_type, 10
  br i1 %is_reg_obu, label %r_reg_ft, label %r_fh_sw_chk
r_reg_ft:
  %reg_ft_b = call i32 @av2_br_read_bit(ptr %br)      ; 1=INTER_FRAME, 0=INTRA_ONLY_FRAME
  br label %r_fh_imm
r_fh_sw_chk:
  br i1 %is_sw_obu0, label %r_sw_ft, label %r_fh_tip_chk
r_sw_ft:
  %_rps_sw = call i32 @av2_br_read_bit(ptr %br)      ; restricted_prediction_switch
  br label %r_fh_imm
r_fh_tip_chk:
  %tip_ft_v = zext i1 %is_tip_obu to i32
  br label %r_fh_imm
r_fh_imm:
  %ft_val_i = phi i32 [ %tip_ft_v, %r_fh_tip_chk ], [ %reg_ft_b, %r_reg_ft ], [ 3, %r_sw_ft ]
  %is_inter_fh = icmp ne i32 %ft_val_i, 0
  %_imm = call i32 @av2_br_read_bit(ptr %br)          ; immediate_output_picture
  %need_shimp0 = icmp eq i32 %_imm, 0
  %need_shimp1 = icmp eq i32 %s_mono, 0
  %need_shimp  = and i1 %need_shimp0, %need_shimp1
  br i1 %need_shimp, label %r_fh_shimp, label %r_fh_fso
r_fh_shimp:
  %_shimp = call i32 @av2_br_read_bit(ptr %br)        ; show_implicit
  br label %r_fh_fso
r_fh_fso:
  %shimp_v = phi i32 [ 0, %r_fh_imm ], [ %_shimp, %r_fh_shimp ]
  br i1 %is_sw_obu0, label %r_fh_oh_chk, label %r_fh_fso_bit
r_fh_fso_bit:
  %_fso_rd = call i32 @av2_br_read_bit(ptr %br)       ; frame_size_override_flag
  br label %r_fh_oh_chk
r_fh_oh_chk:
  %_fso = phi i32 [ 1, %r_fh_fso ], [ %_fso_rd, %r_fh_fso_bit ]
  %has_oh = icmp sgt i32 %ohnb, 0
  br i1 %has_oh, label %r_oh_bits, label %r_inter_hdr_chk
r_oh_bits:
  %_oh64 = call i64 @av2_br_read_bits(ptr %br, i32 %ohnb)
  %_oh32 = trunc i64 %_oh64 to i32
  br label %r_inter_hdr_chk

r_inter_hdr_chk:
  %fh_oh = phi i32 [ 0, %r_fh_oh_chk ], [ %_oh32, %r_oh_bits ]
  br i1 %is_inter_fh, label %r_inter_hdr, label %r_intra_rff

r_intra_rff:
  %ir_srf_gt2  = icmp sgt i32 %s_rf, 2
  %ir_srf_gt4  = icmp sgt i32 %s_rf, 4
  %ir_srf_gt8  = icmp sgt i32 %s_rf, 8
  %ir_srf_m1   = sub i32 %s_rf, 1
  %ir_srfl0    = select i1 %ir_srf_gt2, i32 2, i32 %ir_srf_m1
  %ir_srfl1    = select i1 %ir_srf_gt4, i32 3, i32 %ir_srfl0
  %ir_srf_log2 = select i1 %ir_srf_gt8, i32 4, i32 %ir_srfl1

  %ir_is_clkf = icmp eq i32 %obu_type, 4
  %ir_no_ml   = icmp eq i32 %s_has_ml, 0
  %ir_clkf_nm = and i1 %ir_is_clkf, %ir_no_ml
  br i1 %ir_clkf_nm, label %r_ir_all, label %r_ir_chk_kf

r_ir_all:
  %ir_sh_all = shl i32 1, %s_rf
  %ir_rff_all = sub i32 %ir_sh_all, 1
  br label %r_intra_rff_done

r_ir_chk_kf:
  %ir_is_olkf = icmp eq i32 %obu_type, 3
  %ir_is_kf   = or i1 %ir_is_olkf, %ir_is_clkf
  %ir_srff_on = icmp ne i32 %s_srff, 0
  br i1 %ir_is_kf, label %r_ir_kf, label %r_ir_io

r_ir_kf:
  br i1 %ir_srff_on, label %r_ir_sidx, label %r_ir_full

r_ir_io:
  br i1 %ir_srff_on, label %r_ir_io_bit, label %r_ir_full

r_ir_io_bit:
  %ir_ref_b = call i32 @av2_br_read_bit(ptr %br)
  %ir_ref_nz = icmp ne i32 %ir_ref_b, 0
  br i1 %ir_ref_nz, label %r_ir_sidx, label %r_intra_rff_done

r_ir_sidx:
  %ir_idx64 = call i64 @av2_br_read_bits(ptr %br, i32 %ir_srf_log2)
  %ir_idx   = trunc i64 %ir_idx64 to i32
  %ir_rff_s = shl i32 1, %ir_idx
  br label %r_intra_rff_done

r_ir_full:
  %ir_rff64 = call i64 @av2_br_read_bits(ptr %br, i32 %s_rf)
  %ir_rff_f = trunc i64 %ir_rff64 to i32
  br label %r_intra_rff_done

r_intra_rff_done:
  %intra_rff = phi i32 [ %ir_rff_all, %r_ir_all ], [ 0, %r_ir_io_bit ], [ %ir_rff_s, %r_ir_sidx ], [ %ir_rff_f, %r_ir_full ]
  br label %r_sct_chk

r_inter_hdr:
  ; OBU_REGULAR_FRAME (INTER_FRAME): signal_primary_ref_frame(1), cross_frame_context(1 if !TIP),
  ; [primary_ref_frame(3)], refresh_frame_flags(ref_frames). OBU_SWITCH skips pri_ref/cfc.
  %is_sw_obu = icmp eq i32 %obu_type, 10
  br i1 %is_sw_obu, label %r_rff, label %r_inter_prf
r_inter_prf:
  %sig_prf_rd = call i32 @av2_br_read_bit(ptr %br)
  br i1 %not_tip_obu, label %r_cfc_bit, label %r_prf_chk
r_cfc_bit:
  %cfc_rd = call i32 @av2_br_read_bit(ptr %br)
  br label %r_prf_chk
r_prf_chk:
  %cfc_i = phi i32 [ %cfc_rd, %r_cfc_bit ], [ 0, %r_inter_prf ]
  %has_prf = icmp ne i32 %sig_prf_rd, 0
  br i1 %has_prf, label %r_prf3, label %r_rff
r_prf3:
  %prf64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %prf32 = trunc i64 %prf64 to i32
  br label %r_rff
r_rff:
  %sig_prf = phi i32 [ 0, %r_inter_hdr ], [ %sig_prf_rd, %r_prf_chk ], [ %sig_prf_rd, %r_prf3 ]
  %cfc_fin_i = phi i32 [ 0, %r_inter_hdr ], [ %cfc_i, %r_prf_chk ], [ %cfc_i, %r_prf3 ]
  %prf_v = phi i32 [ 7, %r_inter_hdr ], [ 7, %r_prf_chk ], [ %prf32, %r_prf3 ]
  %srff_on0  = icmp ne i32 %s_srff, 0
  %not_sw    = xor i1 %is_sw_obu, true
  %use_srff  = and i1 %srff_on0, %not_sw
  br i1 %use_srff, label %r_rff_short, label %r_rff_full
r_rff_short:
  %srff_b = call i32 @av2_br_read_bit(ptr %br)
  %srff_nz = icmp ne i32 %srff_b, 0
  br i1 %srff_nz, label %r_rff_sidx, label %r_rff_done
r_rff_sidx:
  %srf_gt2  = icmp sgt i32 %s_rf, 2
  %srf_gt4  = icmp sgt i32 %s_rf, 4
  %srf_gt8  = icmp sgt i32 %s_rf, 8
  %srf_m1   = sub i32 %s_rf, 1
  %srfl0    = select i1 %srf_gt2, i32 2, i32 %srf_m1
  %srfl1    = select i1 %srf_gt4, i32 3, i32 %srfl0
  %srf_log2 = select i1 %srf_gt8, i32 4, i32 %srfl1
  %sr_idx64 = call i64 @av2_br_read_bits(ptr %br, i32 %srf_log2)
  %sr_idx   = trunc i64 %sr_idx64 to i32
  %rff_sval = shl i32 1, %sr_idx
  br label %r_rff_done
r_rff_full:
  %rff64 = call i64 @av2_br_read_bits(ptr %br, i32 %s_rf)
  %rff32_f = trunc i64 %rff64 to i32
  br label %r_rff_done
r_rff_done:
  %rff32 = phi i32 [ 0, %r_rff_short ], [ %rff_sval, %r_rff_sidx ], [ %rff32_f, %r_rff_full ]
  ; Explicit reference frame map (dav2d/src/obu.c:1291-1301)
  %has_seq_erf = icmp ne i32 %s_erf, 0
  br i1 %has_seq_erf, label %r_erf_chk, label %r_erf_done
r_erf_chk:
  %erf_b = call i32 @av2_br_read_bit(ptr %br)
  %do_erf = icmp ne i32 %erf_b, 0
  br i1 %do_erf, label %r_erf_rd, label %r_erf_done
r_erf_rd:
  %ex_nr64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %ex_nr   = trunc i64 %ex_nr64 to i32
  %rf_m1   = sub i32 %s_rf, 1
  %rf_gt4  = icmp sgt i32 %s_rf, 4
  %rf_gt2  = icmp sgt i32 %s_rf, 2
  %rf_gt8  = icmp sgt i32 %s_rf, 8
  %rfl0    = select i1 %rf_gt2, i32 2, i32 %rf_m1
  %rfl1    = select i1 %rf_gt4, i32 3, i32 %rfl0
  %rf_log2 = select i1 %rf_gt8, i32 4, i32 %rfl1
  br label %r_erf_l
r_erf_l:
  %ei   = phi i32 [ 0, %r_erf_rd ], [ %ei_n, %r_erf_b ]
  %epk  = phi i32 [ %ex_nr, %r_erf_rd ], [ %epk_n, %r_erf_b ]
  %ei_d = icmp sge i32 %ei, %ex_nr
  br i1 %ei_d, label %r_erf_done, label %r_erf_b
r_erf_b:
  %es64  = call i64 @av2_br_read_bits(ptr %br, i32 %rf_log2)
  %es32  = trunc i64 %es64 to i32
  %es_m  = and i32 %es32, 7
  %e3    = mul i32 %ei, 3
  %esh   = add i32 %e3, 4
  %es_s  = shl i32 %es_m, %esh
  %epk_n = or i32 %epk, %es_s
  %ei_n  = add nuw nsw i32 %ei, 1
  br label %r_erf_l
r_erf_done:
  %ex_pack_f = phi i32 [ 0, %r_rff_done ], [ 0, %r_erf_chk ], [ %epk, %r_erf_l ]
  %has_seq_rfmv = icmp ne i32 %s_rfmv, 0
  br i1 %has_seq_rfmv, label %r_use_rfmv, label %r_opfl_chk
r_use_rfmv:
  %urfmv_b = call i32 @av2_br_read_bit(ptr %br)
  br label %r_opfl_chk

r_opfl_chk:
  %urfmv_i = phi i32 [ 0, %r_erf_done ], [ %urfmv_b, %r_use_rfmv ]
  %eff_nr0 = and i32 %ex_pack_f, 7
  %eff_nr_z = icmp ne i32 %eff_nr0, 0
  %eff_nr = select i1 %eff_nr_z, i32 %eff_nr0, i32 %imp_nr
  %tmvp_c0 = icmp ne i32 %urfmv_i, 0
  %tmvp_c1 = icmp sgt i32 %eff_nr, 1
  %tmvp_c2 = icmp ne i32 %sbsi, 0
  %tmvp_c01 = and i1 %tmvp_c0, %tmvp_c1
  %tmvp_go  = and i1 %tmvp_c01, %tmvp_c2
  br i1 %tmvp_go, label %r_all_tmvp, label %r_tip_disp
r_all_tmvp:
  %tmvp_sb = call i32 @av2_br_read_bit(ptr %br)
  br label %r_tip_disp
r_tip_disp:
  %tmvp_step_m1 = phi i32 [ 0, %r_opfl_chk ], [ %tmvp_sb, %r_all_tmvp ]
  br i1 %is_tip_obu, label %r_tip_hdr, label %r_opfl_norm

r_tip_hdr:
  ; Normative OBU_TIP / OBU_LEADING_TIP header (dav2d/src/obu.c:1350-1464)
  br label %r_tip_hf_chk
r_tip_hf_chk:
  %thf_go = icmp ne i32 %s_thf, 0
  br i1 %thf_go, label %r_tip_hf, label %r_tip_wtd_chk
r_tip_hf:
  %tip_hf_b = call i32 @av2_br_read_bit(ptr %br)
  br label %r_tip_wtd_chk
r_tip_wtd_chk:
  %tip_hf_v = phi i32 [ 0, %r_tip_hf_chk ], [ %tip_hf_b, %r_tip_hf ]
  ; Read global_wtd_idx(3) if !has_bothside_refs || !tip_refine_mv || (!opfl_refine && !refine_mv)
  %wtd_no_tr = icmp eq i32 %s_trmv, 0
  %wtd_no_op = icmp eq i32 %s_opfl, 0
  %wtd_no_rm = icmp eq i32 %s_rmv, 0
  %wtd_no_or = and i1 %wtd_no_op, %wtd_no_rm
  %wtd_cond0 = or i1 %wtd_no_tr, %wtd_no_or
  br i1 %wtd_cond0, label %r_tip_wtd, label %r_tip_chk_bs
r_tip_chk_bs:
  %has_gout = icmp ne ptr %gmv_out, null
  br i1 %has_gout, label %r_tip_bs_lp_init, label %r_tip_gmv_chk
r_tip_bs_lp_init:
  %gt_tag = load i32, ptr %gmv_out, align 4
  %gt_hi  = and i32 %gt_tag, -256
  %gt_is  = icmp eq i32 %gt_hi, 1414090752 ; 0x54495000 "TIP\0"
  br i1 %gt_is, label %r_tip_bs_lp, label %r_tip_gmv_chk
r_tip_bs_lp:
  %bs_i    = phi i32 [ 0, %r_tip_bs_lp_init ], [ %bs_in, %r_tip_bs_nxt ]
  %bs_past = phi i1 [ false, %r_tip_bs_lp_init ], [ %bs_pn, %r_tip_bs_nxt ]
  %bs_fut  = phi i1 [ false, %r_tip_bs_lp_init ], [ %bs_fn, %r_tip_bs_nxt ]
  %bs_done = icmp sge i32 %bs_i, 8
  br i1 %bs_done, label %r_tip_bs_done, label %r_tip_bs_bd
r_tip_bs_bd:
  %bs_bit = shl i32 1, %bs_i
  %bs_vld = and i32 %gt_tag, %bs_bit
  %bs_on  = icmp ne i32 %bs_vld, 0
  br i1 %bs_on, label %r_tip_bs_oh, label %r_tip_bs_nxt
r_tip_bs_oh:
  %bs_ip1 = add i32 %bs_i, 1
  %bs_i64 = zext i32 %bs_ip1 to i64
  %p_bsoh = getelementptr inbounds i32, ptr %gmv_out, i64 %bs_i64
  %bsoh   = load i32, ptr %p_bsoh, align 4
  %bs_d0  = sub i32 %fh_oh, %bsoh
  %bs_oh_ok = icmp sgt i32 %ohnb, 0
  %bs_oh_cl = select i1 %bs_oh_ok, i32 %ohnb, i32 8
  %bs_sh    = sub i32 32, %bs_oh_cl
  %bs_d1    = shl i32 %bs_d0, %bs_sh
  %bs_d     = ashr i32 %bs_d1, %bs_sh
  %bs_is_p  = icmp sgt i32 %bs_d, 0
  %bs_is_f  = icmp slt i32 %bs_d, 0
  %bs_p1    = or i1 %bs_past, %bs_is_p
  %bs_f1    = or i1 %bs_fut, %bs_is_f
  br label %r_tip_bs_nxt
r_tip_bs_nxt:
  %bs_pn = phi i1 [ %bs_past, %r_tip_bs_bd ], [ %bs_p1, %r_tip_bs_oh ]
  %bs_fn = phi i1 [ %bs_fut, %r_tip_bs_bd ], [ %bs_f1, %r_tip_bs_oh ]
  %bs_in = add i32 %bs_i, 1
  br label %r_tip_bs_lp
r_tip_bs_done:
  %has_both = and i1 %bs_past, %bs_fut
  br i1 %has_both, label %r_tip_gmv_chk, label %r_tip_wtd
r_tip_wtd:
  %wtd64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %wtd32 = trunc i64 %wtd64 to i32
  br label %r_tip_gmv_chk
r_tip_gmv_chk:
  %tip_wtd_v = phi i32 [ 0, %r_tip_chk_bs ], [ 0, %r_tip_bs_lp_init ], [ 0, %r_tip_bs_done ], [ %wtd32, %r_tip_wtd ]
  %tip_zmv = call i32 @av2_br_read_bit(ptr %br)
  %has_tgmv = icmp eq i32 %tip_zmv, 0
  br i1 %has_tgmv, label %r_tip_gmv, label %r_tip_flt
r_tip_gmv:
  %tgy64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %tgx64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %tgy0  = trunc i64 %tgy64 to i32
  %tgx0  = trunc i64 %tgx64 to i32
  %tgy_nz = icmp ne i32 %tgy0, 0
  br i1 %tgy_nz, label %r_tip_gmv_sy, label %r_tip_gmv_cx
r_tip_gmv_sy:
  %tgy_sb = call i32 @av2_br_read_bit(ptr %br)
  %tgy_neg = sub i32 0, %tgy0
  %tgy_sn  = icmp ne i32 %tgy_sb, 0
  %tgy_s   = select i1 %tgy_sn, i32 %tgy_neg, i32 %tgy0
  br label %r_tip_gmv_cx
r_tip_gmv_cx:
  %tgy_fin = phi i32 [ 0, %r_tip_gmv ], [ %tgy_s, %r_tip_gmv_sy ]
  %tgx_nz = icmp ne i32 %tgx0, 0
  br i1 %tgx_nz, label %r_tip_gmv_sx, label %r_tip_flt
r_tip_gmv_sx:
  %tgx_sb = call i32 @av2_br_read_bit(ptr %br)
  %tgx_neg = sub i32 0, %tgx0
  %tgx_sn  = icmp ne i32 %tgx_sb, 0
  %tgx_s   = select i1 %tgx_sn, i32 %tgx_neg, i32 %tgx0
  br label %r_tip_flt
r_tip_flt:
  %tip_gy_v = phi i32 [ 0, %r_tip_gmv_chk ], [ %tgy_fin, %r_tip_gmv_cx ], [ %tgy_fin, %r_tip_gmv_sx ]
  %tip_gx_v = phi i32 [ 0, %r_tip_gmv_chk ], [ 0, %r_tip_gmv_cx ], [ %tgx_s, %r_tip_gmv_sx ]
  %tf_b0 = call i32 @av2_br_read_bit(ptr %br)
  %tf_is_sh = icmp ne i32 %tf_b0, 0
  br i1 %tf_is_sh, label %r_tip_db, label %r_tip_flt1
r_tip_flt1:
  %tf_b1 = call i32 @av2_br_read_bit(ptr %br)
  %tf_is_rg = icmp ne i32 %tf_b1, 0
  %tf_v1 = select i1 %tf_is_rg, i32 0, i32 1
  br label %r_tip_db
r_tip_db:
  %tip_flt_v = phi i32 [ 2, %r_tip_flt ], [ %tf_v1, %r_tip_flt1 ]
  %has_slfs = icmp ne i32 %s_lfs, 0
  br i1 %has_slfs, label %r_tip_spu, label %r_tip_ti_chk
r_tip_spu:
  %tip_spu_b = call i32 @av2_br_read_bit(ptr %br)
  %tip_spu_nz = icmp ne i32 %tip_spu_b, 0
  br i1 %tip_spu_nz, label %r_tip_apf, label %r_tip_ti_chk
r_tip_apf:
  %tip_apf_b = call i32 @av2_br_read_bit(ptr %br)
  br label %r_tip_ti_chk
r_tip_ti_chk:
  %tip_spu_v = phi i32 [ 0, %r_tip_db ], [ 0, %r_tip_spu ], [ 1, %r_tip_apf ]
  %tip_apf_v = phi i32 [ 0, %r_tip_db ], [ 0, %r_tip_spu ], [ %tip_apf_b, %r_tip_apf ]
  %tip_need_ti = icmp ne i32 %tip_apf_v, 0
  br i1 %tip_need_ti, label %r_tip_ti, label %tip_finish_fh

r_tip_ti:
  %t_l2c_p = alloca i32, align 4
  %t_l2r_p = alloca i32, align 4
  %t_tsb_p = alloca i32, align 4
  call void @avm_parse_tile_info_helper(ptr %br, ptr %seq, i32 %mw, i32 %mh, ptr %t_l2c_p, ptr %t_l2r_p, ptr %t_tsb_p)
  %t_l2c_v = load i32, ptr %t_l2c_p, align 4
  %t_l2r_v = load i32, ptr %t_l2r_p, align 4
  %t_tsb_v = load i32, ptr %t_tsb_p, align 4
  br label %tip_finish_fh

r_opfl_norm:
  %has_stip = icmp ne i32 %s_tip, 0
  %tip_rf_c = and i1 %has_stip, %tmvp_c01
  br i1 %tip_rf_c, label %r_norm_tip_fm, label %r_norm_opfl
r_norm_tip_fm:
  %norm_tip_fm_b = call i32 @av2_br_read_bit(ptr %br)
  br label %r_norm_opfl
r_norm_opfl:
  %norm_tip_fm = phi i32 [ 0, %r_opfl_norm ], [ %norm_tip_fm_b, %r_norm_tip_fm ]
  %opfl_auto = icmp eq i32 %s_opfl, 3
  br i1 %opfl_auto, label %r_opfl_b0, label %r_norm_tip_rest
r_opfl_b0:
  %op_b0 = call i32 @av2_br_read_bit(ptr %br)
  %op_sw = icmp ne i32 %op_b0, 0
  br i1 %op_sw, label %r_norm_tip_rest, label %r_opfl_b1
r_opfl_b1:
  %op_b1 = call i32 @av2_br_read_bit(ptr %br)
  %op_al = icmp ne i32 %op_b1, 0
  %op_v1 = select i1 %op_al, i32 2, i32 0
  br label %r_norm_tip_rest
r_norm_tip_rest:
  %opfl_norm_v = phi i32 [ %s_opfl, %r_norm_opfl ], [ 1, %r_opfl_b0 ], [ %op_v1, %r_opfl_b1 ]
  %is_tip_ref = icmp ne i32 %norm_tip_fm, 0
  br i1 %is_tip_ref, label %r_tref_hf_chk, label %r_sct_chk
r_tref_hf_chk:
  %tref_thf_go = icmp ne i32 %s_thf, 0
  br i1 %tref_thf_go, label %r_tref_hf, label %r_tref_wtd_chk
r_tref_hf:
  %_tref_hf_b = call i32 @av2_br_read_bit(ptr %br)
  br label %r_tref_wtd_chk
r_tref_wtd_chk:
  %tref_hf_v = phi i32 [ 0, %r_tref_hf_chk ], [ %_tref_hf_b, %r_tref_hf ]
  %tref_wtd_no_tr = icmp eq i32 %s_trmv, 0
  %tref_wtd_no_op = icmp eq i32 %s_opfl, 0
  %tref_wtd_no_rm = icmp eq i32 %s_rmv, 0
  %tref_wtd_no_or = and i1 %tref_wtd_no_op, %tref_wtd_no_rm
  %tref_wtd_c0    = or i1 %tref_wtd_no_tr, %tref_wtd_no_or
  br i1 %tref_wtd_c0, label %r_tref_wtd, label %r_tref_chk_bs
r_tref_chk_bs:
  %tref_has_gout = icmp ne ptr %gmv_out, null
  br i1 %tref_has_gout, label %r_tref_bs_lp_init, label %r_sct_chk
r_tref_bs_lp_init:
  %tgt_tag = load i32, ptr %gmv_out, align 4
  %tgt_hi  = and i32 %tgt_tag, -256
  %tgt_is  = icmp eq i32 %tgt_hi, 1414090752
  br i1 %tgt_is, label %r_tref_bs_lp, label %r_sct_chk
r_tref_bs_lp:
  %tbs_i    = phi i32 [ 0, %r_tref_bs_lp_init ], [ %tbs_in, %r_tref_bs_nxt ]
  %tbs_past = phi i1 [ false, %r_tref_bs_lp_init ], [ %tbs_pn, %r_tref_bs_nxt ]
  %tbs_fut  = phi i1 [ false, %r_tref_bs_lp_init ], [ %tbs_fn, %r_tref_bs_nxt ]
  %tbs_done = icmp sge i32 %tbs_i, 8
  br i1 %tbs_done, label %r_tref_bs_done, label %r_tref_bs_bd
r_tref_bs_bd:
  %tbs_bit = shl i32 1, %tbs_i
  %tbs_vld = and i32 %tgt_tag, %tbs_bit
  %tbs_on  = icmp ne i32 %tbs_vld, 0
  br i1 %tbs_on, label %r_tref_bs_oh, label %r_tref_bs_nxt
r_tref_bs_oh:
  %tbs_ip1 = add i32 %tbs_i, 1
  %tbs_i64 = zext i32 %tbs_ip1 to i64
  %p_tbsoh = getelementptr inbounds i32, ptr %gmv_out, i64 %tbs_i64
  %tbsoh   = load i32, ptr %p_tbsoh, align 4
  %tbs_d0  = sub i32 %fh_oh, %tbsoh
  %tbs_oh_ok = icmp sgt i32 %ohnb, 0
  %tbs_oh_cl = select i1 %tbs_oh_ok, i32 %ohnb, i32 8
  %tbs_sh    = sub i32 32, %tbs_oh_cl
  %tbs_d1    = shl i32 %tbs_d0, %tbs_sh
  %tbs_d     = ashr i32 %tbs_d1, %tbs_sh
  %tbs_is_p  = icmp sgt i32 %tbs_d, 0
  %tbs_is_f  = icmp slt i32 %tbs_d, 0
  %tbs_p1    = or i1 %tbs_past, %tbs_is_p
  %tbs_f1    = or i1 %tbs_fut, %tbs_is_f
  br label %r_tref_bs_nxt
r_tref_bs_nxt:
  %tbs_pn = phi i1 [ %tbs_past, %r_tref_bs_bd ], [ %tbs_p1, %r_tref_bs_oh ]
  %tbs_fn = phi i1 [ %tbs_fut, %r_tref_bs_bd ], [ %tbs_f1, %r_tref_bs_oh ]
  %tbs_in = add i32 %tbs_i, 1
  br label %r_tref_bs_lp
r_tref_bs_done:
  %t_has_both = and i1 %tbs_past, %tbs_fut
  br i1 %t_has_both, label %r_sct_chk, label %r_tref_wtd
r_tref_wtd:
  %_tref_wtd64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %_tref_wtd32 = trunc i64 %_tref_wtd64 to i32
  br label %r_sct_chk

r_sct_chk:
  %is_inter_fin = phi i1 [ false, %r_fh_ids ], [ %is_inter_fh, %r_intra_rff_done ], [ true, %r_norm_tip_rest ], [ true, %r_tref_chk_bs ], [ true, %r_tref_bs_lp_init ], [ true, %r_tref_bs_done ], [ true, %r_tref_wtd ]
  %imm_fin = phi i32 [ 1, %r_fh_ids ], [ %_imm, %r_intra_rff_done ], [ %_imm, %r_norm_tip_rest ], [ %_imm, %r_tref_chk_bs ], [ %_imm, %r_tref_bs_lp_init ], [ %_imm, %r_tref_bs_done ], [ %_imm, %r_tref_wtd ]
  %shimp_fin = phi i32 [ 0, %r_fh_ids ], [ %shimp_v, %r_intra_rff_done ], [ %shimp_v, %r_norm_tip_rest ], [ %shimp_v, %r_tref_chk_bs ], [ %shimp_v, %r_tref_bs_lp_init ], [ %shimp_v, %r_tref_bs_done ], [ %shimp_v, %r_tref_wtd ]
  %oh_fin  = phi i32 [ 0, %r_fh_ids ], [ %fh_oh, %r_intra_rff_done ], [ %fh_oh, %r_norm_tip_rest ], [ %fh_oh, %r_tref_chk_bs ], [ %fh_oh, %r_tref_bs_lp_init ], [ %fh_oh, %r_tref_bs_done ], [ %fh_oh, %r_tref_wtd ]
  %sig_prf_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ %sig_prf, %r_norm_tip_rest ], [ %sig_prf, %r_tref_chk_bs ], [ %sig_prf, %r_tref_bs_lp_init ], [ %sig_prf, %r_tref_bs_done ], [ %sig_prf, %r_tref_wtd ]
  %prf_fin = phi i32 [ 7, %r_fh_ids ], [ 7, %r_intra_rff_done ], [ %prf_v, %r_norm_tip_rest ], [ %prf_v, %r_tref_chk_bs ], [ %prf_v, %r_tref_bs_lp_init ], [ %prf_v, %r_tref_bs_done ], [ %prf_v, %r_tref_wtd ]
  %cfc_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ %cfc_fin_i, %r_norm_tip_rest ], [ %cfc_fin_i, %r_tref_chk_bs ], [ %cfc_fin_i, %r_tref_bs_lp_init ], [ %cfc_fin_i, %r_tref_bs_done ], [ %cfc_fin_i, %r_tref_wtd ]
  %rff_fin = phi i32 [ 255, %r_fh_ids ], [ %intra_rff, %r_intra_rff_done ], [ %rff32, %r_norm_tip_rest ], [ %rff32, %r_tref_chk_bs ], [ %rff32, %r_tref_bs_lp_init ], [ %rff32, %r_tref_bs_done ], [ %rff32, %r_tref_wtd ]
  %urfmv_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ %urfmv_i, %r_norm_tip_rest ], [ %urfmv_i, %r_tref_chk_bs ], [ %urfmv_i, %r_tref_bs_lp_init ], [ %urfmv_i, %r_tref_bs_done ], [ %urfmv_i, %r_tref_wtd ]
  %opfl_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ %opfl_norm_v, %r_norm_tip_rest ], [ %opfl_norm_v, %r_tref_chk_bs ], [ %opfl_norm_v, %r_tref_bs_lp_init ], [ %opfl_norm_v, %r_tref_bs_done ], [ %opfl_norm_v, %r_tref_wtd ]
  %ex_pack_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ %ex_pack_f, %r_norm_tip_rest ], [ %ex_pack_f, %r_tref_chk_bs ], [ %ex_pack_f, %r_tref_bs_lp_init ], [ %ex_pack_f, %r_tref_bs_done ], [ %ex_pack_f, %r_tref_wtd ]
  %tip_fm_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ %norm_tip_fm, %r_norm_tip_rest ], [ 1, %r_tref_chk_bs ], [ 1, %r_tref_bs_lp_init ], [ 1, %r_tref_bs_done ], [ 1, %r_tref_wtd ]
  %tip_hf_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ 0, %r_norm_tip_rest ], [ %tref_hf_v, %r_tref_chk_bs ], [ %tref_hf_v, %r_tref_bs_lp_init ], [ %tref_hf_v, %r_tref_bs_done ], [ %tref_hf_v, %r_tref_wtd ]
  %tip_wtd_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ 0, %r_norm_tip_rest ], [ 0, %r_tref_chk_bs ], [ 0, %r_tref_bs_lp_init ], [ 0, %r_tref_bs_done ], [ %_tref_wtd32, %r_tref_wtd ]
  %tms_fin = phi i32 [ 0, %r_fh_ids ], [ 0, %r_intra_rff_done ], [ %tmvp_step_m1, %r_norm_tip_rest ], [ %tmvp_step_m1, %r_tref_chk_bs ], [ %tmvp_step_m1, %r_tref_bs_lp_init ], [ %tmvp_step_m1, %r_tref_bs_done ], [ %tmvp_step_m1, %r_tref_wtd ]
  ; 2. screen_content_tools & intrabc
  %sct_adp = icmp eq i32 %sct, 2
  br i1 %sct_adp, label %r_sct, label %sct_done

r_sct:
  %sct_b = call i32 @av2_br_read_bit(ptr %br)
  br label %sct_done

sct_done:
  %allow_sct = phi i32 [ %sct, %r_sct_chk ], [ %sct_b, %r_sct ]
  %can_fimv = icmp ne i32 %allow_sct, 0
  br i1 %can_fimv, label %r_fimv_chk, label %r_ibc
r_fimv_chk:
  %imv_adp = icmp eq i32 %simv, 2
  br i1 %imv_adp, label %r_fimv, label %r_ibc
r_fimv:
  %_fimv = call i32 @av2_br_read_bit(ptr %br)
  br label %r_ibc
r_ibc:
  %fimv_v = phi i32 [ 0, %sct_done ], [ %simv, %r_fimv_chk ], [ %_fimv, %r_fimv ]
  %allow_ibc = call i32 @av2_br_read_bit(ptr %br)
  %ibc_on = icmp ne i32 %allow_ibc, 0
  br i1 %ibc_on, label %r_ibc_opts, label %r_ibc_done

r_ibc_opts:
  %is_ki_ibc = xor i1 %is_inter_fin, true
  br i1 %is_ki_ibc, label %r_ibc_glob, label %r_ibc_loc_chk
r_ibc_glob:
  %_glob_ibc = call i32 @av2_br_read_bit(ptr %br)
  br label %r_ibc_loc_chk
r_ibc_loc_chk:
  %glob_ibc = phi i32 [ 0, %r_ibc_opts ], [ %_glob_ibc, %r_ibc_glob ]
  %glob_is1 = icmp ne i32 %glob_ibc, 0
  br i1 %glob_is1, label %r_ibc_loc, label %r_ibc_bvp_chk
r_ibc_loc:
  %_loc_ibc = call i32 @av2_br_read_bit(ptr %br)
  br label %r_ibc_bvp_chk
r_ibc_bvp_chk:
  %loc_ibc = phi i32 [ 1, %r_ibc_loc_chk ], [ %_loc_ibc, %r_ibc_loc ]
  %afbvp_on = icmp ne i32 %s_afbvp, 0
  br i1 %afbvp_on, label %r_ibc_bvp, label %r_ibc_done
r_ibc_bvp:
  %bvp_def_m1 = sub i32 %s_bvp_drl, 1
  %bvp_ru = call i32 @av2_br_read_ref_uniform(ptr %br, i32 3, i32 %bvp_def_m1)
  %bvp_drl_rd = add i32 %bvp_ru, 1
  br label %r_ibc_done

r_ibc_done:
  %glob_ibc_f = phi i32 [ 0, %r_ibc ], [ %glob_ibc, %r_ibc_bvp_chk ], [ %glob_ibc, %r_ibc_bvp ]
  %loc_ibc_f  = phi i32 [ 0, %r_ibc ], [ %loc_ibc, %r_ibc_bvp_chk ], [ %loc_ibc, %r_ibc_bvp ]
  %bvp_drl_f  = phi i32 [ 0, %r_ibc ], [ %s_bvp_drl, %r_ibc_bvp_chk ], [ %bvp_drl_rd, %r_ibc_bvp ]
  %ibc_pk_g   = shl i32 %glob_ibc_f, 1
  %ibc_pk_l   = shl i32 %loc_ibc_f, 2
  %ibc_pk_fm  = shl i32 %fimv_v, 3
  %ibc_pk_b   = shl i32 %bvp_drl_f, 4
  %ibc_pk0    = or i32 %allow_ibc, %ibc_pk_g
  %ibc_pk1    = or i32 %ibc_pk0, %ibc_pk_l
  %ibc_pk2    = or i32 %ibc_pk1, %ibc_pk_fm
  %ibc_pk_fin = or i32 %ibc_pk2, %ibc_pk_b
  br i1 %is_inter_fin, label %r_inter_drl_chk, label %ibc_done

r_inter_drl_chk:
  %afmd_on = icmp ne i32 %s_afmd, 0
  br i1 %afmd_on, label %r_inter_drl_rd, label %r_inter_mv_prec
r_inter_drl_rd:
  %mdrl_def_m1 = sub i32 %s_mdrl, 1
  %mdrl_ru = call i32 @av2_br_read_ref_uniform(ptr %br, i32 5, i32 %mdrl_def_m1)
  %fr_mdrl_rd = add i32 %mdrl_ru, 1
  br label %r_inter_mv_prec

r_inter_mv_prec:
  %fr_mdrl_fin = phi i32 [ %s_mdrl, %r_inter_drl_chk ], [ %fr_mdrl_rd, %r_inter_drl_rd ]
  ; Inter frame: fr_mv_precision + interp_filter (decodeframe.c:8946-8965)
  %is_fimv1 = icmp ne i32 %fimv_v, 0
  br i1 %is_fimv1, label %r_interp_f, label %r_mvp1
r_mvp1:
  %mvp_q = call i32 @av2_br_read_bit(ptr %br)
  %is_qpel = icmp ne i32 %mvp_q, 0
  br i1 %is_qpel, label %r_interp_f, label %r_mvp2
r_mvp2:
  %mvp_8 = call i32 @av2_br_read_bit(ptr %br)
  %mvp_v2 = select i1 %is_qpel, i32 2, i32 1
  %is_8th = icmp ne i32 %mvp_8, 0
  %mvp_v3 = select i1 %is_8th, i32 3, i32 1
  br label %r_interp_f
r_interp_f:
  %mvp_fin = phi i32 [ 0, %r_inter_mv_prec ], [ 2, %r_mvp1 ], [ %mvp_v3, %r_mvp2 ]
  %if_sw = call i32 @av2_br_read_bit(ptr %br)
  %is_if_sw = icmp ne i32 %if_sw, 0
  br i1 %is_if_sw, label %r_frm_mm, label %r_if_lit
r_if_lit:
  %if2_64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %if2_32 = trunc i64 %if2_64 to i32
  br label %r_frm_mm

r_frm_mm:
  %ifilt_pre = phi i32 [ 3, %r_interp_f ], [ %if2_32, %r_if_lit ]
  %p_smm_fh  = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 34
  %smm_raw   = load i32, ptr %p_smm_fh, align 4
  %smm_bits  = lshr i32 %smm_raw, 16
  %smm_msk   = and i32 %smm_bits, 31
  %smm_fmp   = and i32 %smm_bits, 32
  %has_fmm   = icmp ne i32 %smm_fmp, 0
  br i1 %has_fmm, label %r_fmm_lp, label %ibc_done
r_fmm_lp:
  %fmm_n   = phi i32 [ 2, %r_frm_mm ], [ %fmm_nn, %r_fmm_nx ]
  %fmm_acc = phi i32 [ 1, %r_frm_mm ], [ %fmm_an, %r_fmm_nx ]
  %fmm_en  = and i32 %smm_msk, %fmm_n
  %fmm_has = icmp ne i32 %fmm_en, 0
  br i1 %fmm_has, label %r_fmm_rd, label %r_fmm_nx
r_fmm_rd:
  %fmm_b   = call i32 @av2_br_read_bit(ptr %br)
  %fmm_b1  = icmp ne i32 %fmm_b, 0
  %fmm_or  = or i32 %fmm_acc, %fmm_n
  %fmm_v   = select i1 %fmm_b1, i32 %fmm_or, i32 %fmm_acc
  br label %r_fmm_nx
r_fmm_nx:
  %fmm_an  = phi i32 [ %fmm_acc, %r_fmm_lp ], [ %fmm_v, %r_fmm_rd ]
  %fmm_nn  = shl i32 %fmm_n, 1
  %fmm_ok  = icmp sle i32 %fmm_nn, 16
  br i1 %fmm_ok, label %r_fmm_lp, label %ibc_done

ibc_done:
  %fr_mdrl_v  = phi i32 [ 0, %r_ibc_done ], [ %fr_mdrl_fin, %r_frm_mm ], [ %fr_mdrl_fin, %r_fmm_nx ]
  %fr_mvp_fin = phi i32 [ 0, %r_ibc_done ], [ %mvp_fin, %r_frm_mm ], [ %mvp_fin, %r_fmm_nx ]
  %ifilt_fin  = phi i32 [ 0, %r_ibc_done ], [ %ifilt_pre, %r_frm_mm ], [ %ifilt_pre, %r_fmm_nx ]
  %fmm_fin    = phi i32 [ 1, %r_ibc_done ], [ %smm_msk, %r_frm_mm ], [ %fmm_an, %r_fmm_nx ]

  ; 3. disable_cdf_update -> off=6
  %dis_cdf = call i32 @av2_br_read_bit(ptr %br)

  ; 4. tile_info (skip if seq_tile_info_present_flag && !allow_tile_info_change)
  %p_rti = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 18
  %rti_pk = load i32, ptr %p_rti, align 4
  %rti_v  = and i32 %rti_pk, 1
  %skip_ti = icmp ne i32 %rti_v, 0
  br i1 %skip_ti, label %t_done_quant, label %t_read_unif
t_read_unif:
  %n_l2c_p = alloca i32, align 4
  %n_l2r_p = alloca i32, align 4
  %n_tsb_p = alloca i32, align 4
  call void @avm_parse_tile_info_helper(ptr %br, ptr %seq, i32 %mw, i32 %mh, ptr %n_l2c_p, ptr %n_l2r_p, ptr %n_tsb_p)
  %n_l2c_v = load i32, ptr %n_l2c_p, align 4
  %n_l2r_v = load i32, ptr %n_l2r_p, align 4
  %n_tsb_v = load i32, ptr %n_tsb_p, align 4
  br label %t_done_quant

tip_finish_fh:
  %tl2c_fin = phi i32 [ 0, %r_tip_ti_chk ], [ %t_l2c_v, %r_tip_ti ]
  %tl2r_fin = phi i32 [ 0, %r_tip_ti_chk ], [ %t_l2r_v, %r_tip_ti ]
  %ttsb_fin = phi i32 [ 0, %r_tip_ti_chk ], [ %t_tsb_v, %r_tip_ti ]
  %tb2 = load i64, ptr %p_pos, align 8
  %tt_bits = sub i64 %tb2, %b0
  %tt_off64 = lshr i64 %tt_bits, 3
  %tt_off = trunc i64 %tt_off64 to i32
  %tf0  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 0
  %tf1  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 1
  %tf2  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 2
  %tf3  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 3
  %tf4  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 4
  %tf5  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 5
  %tf8  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 8
  %tf9  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 9
  %tf10 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 10
  %tf11 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 11
  %tf16 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 16
  %tf17 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 17
  %tf18 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 18
  %tf19 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 19
  %tf20 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 20
  %tf25 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 25
  %tf30 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 30
  %tf31 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 31
  %tf32 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 32
  %tf34 = getelementptr inbounds i32, ptr %fh, i64 34
  %tf35 = getelementptr inbounds i32, ptr %fh, i64 35
  %tf36 = getelementptr inbounds i32, ptr %fh, i64 36
  store i32 %first_tile, ptr %tf0, align 4
  store i32 %mfh_id, ptr %tf1, align 4
  store i32 %sh_id, ptr %tf2, align 4
  store i32 1, ptr %tf3, align 4
  store i32 %mw, ptr %tf4, align 4
  store i32 %mh, ptr %tf5, align 4
  store i32 1, ptr %tf8, align 4
  %ttc = shl i32 1, %tl2c_fin
  %ttr = shl i32 1, %tl2r_fin
  %tl2c_sh = shl i32 %tl2c_fin, 16
  %tf9_pk  = or i32 %ttc, %tl2c_sh
  %tl2r_sh = shl i32 %tl2r_fin, 16
  %ttsb_sh = shl i32 %ttsb_fin, 24
  %tf10_0  = or i32 %ttr, %tl2r_sh
  %tf10_pk = or i32 %tf10_0, %ttsb_sh
  store i32 %tf9_pk, ptr %tf9, align 4
  store i32 %tf10_pk, ptr %tf10, align 4
  %tpk_prf = shl i32 %prf_v, 8
  %tpk_sp  = shl i32 %sig_prf, 15
  %tpk_imm = shl i32 %_imm, 19
  %tpk_oh  = shl i32 %fh_oh, 20
  %tpk0 = or i32 %rff32, %tpk_prf
  %tpk1 = or i32 %tpk0, %tpk_sp
  %tpk2 = or i32 %tpk1, %tpk_imm
  %tpk3 = or i32 %tpk2, %tpk_oh
  store i32 %tpk3, ptr %tf11, align 4
  ; Pack TIP params into fh[16]: mode(2) | hf<<2 | wtd<<3 | flt<<6 | apf<<8 | tmvp_step_m1<<9 | spu<<10 | urfmv<<11
  %tp_hf  = shl i32 %tip_hf_v, 2
  %tp_wtd = shl i32 %tip_wtd_v, 3
  %tp_flt = shl i32 %tip_flt_v, 6
  %tp_apf = shl i32 %tip_apf_v, 8
  %tp_tms = shl i32 %tmvp_step_m1, 9
  %tp_spu = shl i32 %tip_spu_v, 10
  %tp_ur  = shl i32 %urfmv_i, 11
  %tp0 = or i32 2, %tp_hf
  %tp1 = or i32 %tp0, %tp_wtd
  %tp2 = or i32 %tp1, %tp_flt
  %tp3 = or i32 %tp2, %tp_apf
  %tp4 = or i32 %tp3, %tp_tms
  %tp5 = or i32 %tp4, %tp_spu
  %tp6 = or i32 %tp5, %tp_ur
  store i32 %tp6, ptr %tf16, align 4
  store i32 %tip_apf_v, ptr %tf17, align 4
  store i32 %tip_apf_v, ptr %tf18, align 4
  store i32 %tip_apf_v, ptr %tf19, align 4
  store i32 %tip_apf_v, ptr %tf20, align 4
  %turfmv_sh = shl i32 %urfmv_i, 24
  store i32 %turfmv_sh, ptr %tf25, align 4
  %tgy_m = and i32 %tip_gy_v, 65535
  %tgx_s16 = shl i32 %tip_gx_v, 16
  %tgmv_pk = or i32 %tgy_m, %tgx_s16
  store i32 %tgmv_pk, ptr %tf30, align 4
  %t_hb32 = trunc i64 %tt_bits to i32
  store i32 %t_hb32, ptr %tf31, align 4
  store i32 %tt_off, ptr %tf32, align 4
  store i32 %shimp_v, ptr %tf34, align 4
  store i32 0, ptr %tf35, align 4
  store i32 0, ptr %tf36, align 4
  %tf37 = getelementptr inbounds i32, ptr %fh, i64 37
  store i32 0, ptr %tf37, align 4
  %tf39 = getelementptr inbounds i32, ptr %fh, i64 39
  store i32 0, ptr %tf39, align 4
  ret i32 0

t_done_quant:
  %l2c_fin = phi i32 [ 0, %ibc_done ], [ %n_l2c_v, %t_read_unif ]
  %l2r_fin = phi i32 [ 0, %ibc_done ], [ %n_l2r_v, %t_read_unif ]
  %tsb_fin = phi i32 [ 0, %ibc_done ], [ %n_tsb_v, %t_read_unif ]

  ; 5. quant: yac (8 + !!hbd bits) -> off=15
  %has_hbd = icmp ne i32 %hbd, 0
  %hbd_i = zext i1 %has_hbd to i32
  %qb = add i32 8, %hbd_i
  %yac64 = call i64 @av2_br_read_bits(ptr %br, i32 %qb)
  %yac = trunc i64 %yac64 to i32

  ; 6. segmentation(1), qm(1), delta_q(1 if yac != 0) -> off=16, 17, 18
  %seg_en = call i32 @av2_br_read_bit(ptr %br)
  %qm_en = call i32 @av2_br_read_bit(ptr %br)
  %qm_on = icmp ne i32 %qm_en, 0
  br i1 %qm_on, label %r_qm_init, label %qm_done

r_qm_init:
  %p_sep_uv_q = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 19
  %sep_uv_q = load i32, ptr %p_sep_uv_q, align 4
  %sep_uv_qb = icmp ne i32 %sep_uv_q, 0
  %qm_seg_b = icmp ne i32 %seg_en, 0
  br i1 %qm_seg_b, label %r_qm_num, label %r_qm_lp_init

r_qm_num:
  %qmn64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %qmn32 = trunc i64 %qmn64 to i32
  %qmn_p1 = add i32 %qmn32, 1
  br label %r_qm_lp_init

r_qm_lp_init:
  %qm_num = phi i32 [ 1, %r_qm_init ], [ %qmn_p1, %r_qm_num ]
  %qm_not_mono = icmp ne i32 %lay, 1
  br label %r_qm_lp

r_qm_lp:
  %qi = phi i32 [ 0, %r_qm_lp_init ], [ %qi_n, %r_qm_next ]
  %qy0_acc = phi i32 [ 15, %r_qm_lp_init ], [ %qy0_next, %r_qm_next ]
  %qu0_acc = phi i32 [ 15, %r_qm_lp_init ], [ %qu0_next, %r_qm_next ]
  %qv0_acc = phi i32 [ 15, %r_qm_lp_init ], [ %qv0_next, %r_qm_next ]
  %qdone = icmp sge i32 %qi, %qm_num
  br i1 %qdone, label %r_qm_pack, label %r_qm_body

r_qm_body:
  %qy64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %qy_i = trunc i64 %qy64 to i32
  br i1 %qm_not_mono, label %r_qm_uv, label %r_qm_next

r_qm_uv:
  %qm_same = call i32 @av2_br_read_bit(ptr %br)
  %qm_same_b = icmp ne i32 %qm_same, 0
  br i1 %qm_same_b, label %r_qm_next, label %r_qm_uv_sep

r_qm_uv_sep:
  %qu64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %qu_i = trunc i64 %qu64 to i32
  br i1 %sep_uv_qb, label %r_qm_v, label %r_qm_next

r_qm_v:
  %qv64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %qv_i = trunc i64 %qv64 to i32
  br label %r_qm_next

r_qm_next:
  %qu_cur = phi i32 [ 15, %r_qm_body ], [ %qy_i, %r_qm_uv ], [ %qu_i, %r_qm_uv_sep ], [ %qu_i, %r_qm_v ]
  %qv_cur = phi i32 [ 15, %r_qm_body ], [ %qy_i, %r_qm_uv ], [ %qu_i, %r_qm_uv_sep ], [ %qv_i, %r_qm_v ]
  %qi_is0 = icmp eq i32 %qi, 0
  %qy0_next = select i1 %qi_is0, i32 %qy_i, i32 %qy0_acc
  %qu0_next = select i1 %qi_is0, i32 %qu_cur, i32 %qu0_acc
  %qv0_next = select i1 %qi_is0, i32 %qv_cur, i32 %qv0_acc
  %qi_n = add nuw nsw i32 %qi, 1
  br label %r_qm_lp

r_qm_pack:
  %qy0_s = shl i32 %qy0_acc, 4
  %qu0_s = shl i32 %qu0_acc, 8
  %qv0_s = shl i32 %qv0_acc, 12
  %qmp0 = or i32 1, %qy0_s
  %qmp1 = or i32 %qmp0, %qu0_s
  %qm_pk_v = or i32 %qmp1, %qv0_s
  br label %qm_done

qm_done:
  %qm_pk = phi i32 [ 0, %t_done_quant ], [ %qm_pk_v, %r_qm_pack ]
  %yac_nz = icmp ne i32 %yac, 0
  br i1 %yac_nz, label %r_dq, label %dq_done

r_dq:
  %dq_p = call i32 @av2_br_read_bit(ptr %br)
  %has_dq = icmp ne i32 %dq_p, 0
  br i1 %has_dq, label %r_dqres, label %dq_done

r_dqres:
  %dqr64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %dqr32 = trunc i64 %dqr64 to i32
  %dqr_sh = shl i32 %dqr32, 1
  %dq_pk1 = or i32 1, %dqr_sh
  br label %dq_done

dq_done:
  %dq_present = phi i32 [ 0, %qm_done ], [ 0, %r_dq ], [ %dq_pk1, %r_dqres ]

  ; 6b. tcq & parity_hiding (for !all_lossless: dav2d/src/obu.c:1682-1685)
  %n_all_ll = icmp ne i32 %yac, 0
  br i1 %n_all_ll, label %chk_fh_tcq, label %tcq_done
chk_fh_tcq:
  %tcq_adapt = icmp eq i32 %stcq, 2
  br i1 %tcq_adapt, label %rd_fh_tcq, label %chk_fh_ph
rd_fh_tcq:
  %fh_tcq_b = call i32 @av2_br_read_bit(ptr %br)
  br label %chk_fh_ph
chk_fh_ph:
  %fh_tcq = phi i32 [ %stcq, %chk_fh_tcq ], [ %fh_tcq_b, %rd_fh_tcq ]
  %tcq_z  = icmp eq i32 %fh_tcq, 0
  %sph_nz = icmp ne i32 %sph, 0
  %do_fh_ph = and i1 %tcq_z, %sph_nz
  br i1 %do_fh_ph, label %rd_fh_ph, label %tcq_done
rd_fh_ph:
  %fh_ph_b = call i32 @av2_br_read_bit(ptr %br)
  br label %tcq_done
tcq_done:
  %fh_tcq_f = phi i32 [ 0, %dq_done ], [ %fh_tcq, %chk_fh_ph ], [ 0, %rd_fh_ph ]
  %fh_ph_f  = phi i32 [ 0, %dq_done ], [ 0, %chk_fh_ph ], [ %fh_ph_b, %rd_fh_ph ]
  %fh_ph_sh = shl i32 %fh_ph_f, 1
  %fh_tcq_pk = or i32 %fh_tcq_f, %fh_ph_sh

  ; 7. deblock (for !all_lossless): sub_pu (if inter && seq->db_sub_pu), level_y[0..1], level_u/v, delta_q_y[0..1], u, v -> off=30
  %db_not_sw = icmp ne i32 %obu_type, 10
  %db_spu_0  = icmp ne i32 %s_lfs, 0
  %db_spu_1  = and i1 %is_inter_fin, %db_not_sw
  %db_spu_en = and i1 %db_spu_1, %db_spu_0
  br i1 %db_spu_en, label %r_db_spu, label %r_db_lvls
r_db_spu:
  %_db_spu = call i32 @av2_br_read_bit(ptr %br)
  br label %r_db_lvls
r_db_lvls:
  %db_sub_pu_f = phi i32 [ 0, %tcq_done ], [ %_db_spu, %r_db_spu ]
  %dby0 = call i32 @av2_br_read_bit(ptr %br)
  %dby1 = call i32 @av2_br_read_bit(ptr %br)
  %any_y = or i32 %dby0, %dby1
  %not_mono = icmp ne i32 %lay, 1
  %y_nz = icmp ne i32 %any_y, 0
  %read_uv_db = and i1 %not_mono, %y_nz
  br i1 %read_uv_db, label %r_dbuv, label %db_dq

r_dbuv:
  %dbu_b = call i32 @av2_br_read_bit(ptr %br)
  %dbv_b = call i32 @av2_br_read_bit(ptr %br)
  br label %db_dq

db_dq:
  %dbu = phi i32 [ 0, %r_db_lvls ], [ %dbu_b, %r_dbuv ]
  %dbv = phi i32 [ 0, %r_db_lvls ], [ %dbv_b, %r_dbuv ]
  %df_m1 = sub i32 %dfp, 1
  %df_off = shl i32 1, %df_m1

  ; delta_q_y[0]
  %has_y0 = icmp ne i32 %dby0, 0
  br i1 %has_y0, label %chk_dqy0, label %done_dqy0

chk_dqy0:
  %f_dqy0 = call i32 @av2_br_read_bit(ptr %br)
  %do_dqy0 = icmp ne i32 %f_dqy0, 0
  br i1 %do_dqy0, label %rd_dqy0, label %done_dqy0

rd_dqy0:
  %v_dqy0_64 = call i64 @av2_br_read_bits(ptr %br, i32 %dfp)
  %v_dqy0_u = trunc i64 %v_dqy0_64 to i32
  %v_dqy0 = sub i32 %v_dqy0_u, %df_off
  br label %done_dqy0

done_dqy0:
  %dqy0 = phi i32 [ 0, %db_dq ], [ 0, %chk_dqy0 ], [ %v_dqy0, %rd_dqy0 ]

  ; delta_q_y[1]
  %has_y1 = icmp ne i32 %dby1, 0
  br i1 %has_y1, label %chk_dqy1, label %done_dqy1

chk_dqy1:
  %f_dqy1 = call i32 @av2_br_read_bit(ptr %br)
  %do_dqy1 = icmp ne i32 %f_dqy1, 0
  br i1 %do_dqy1, label %rd_dqy1, label %done_dqy1

rd_dqy1:
  %v_dqy1_64 = call i64 @av2_br_read_bits(ptr %br, i32 %dfp)
  %v_dqy1_u = trunc i64 %v_dqy1_64 to i32
  %v_dqy1 = sub i32 %v_dqy1_u, %df_off
  br label %done_dqy1

done_dqy1:
  %dqy1 = phi i32 [ 0, %done_dqy0 ], [ %dqy0, %chk_dqy1 ], [ %v_dqy1, %rd_dqy1 ]

  ; delta_q_u / delta_q_v
  %has_u = icmp ne i32 %dbu, 0
  br i1 %has_u, label %chk_dqu, label %done_dqu

chk_dqu:
  %f_dqu = call i32 @av2_br_read_bit(ptr %br)
  %do_dqu = icmp ne i32 %f_dqu, 0
  br i1 %do_dqu, label %rd_dqu, label %done_dqu

rd_dqu:
  %v_dqu_64 = call i64 @av2_br_read_bits(ptr %br, i32 %dfp)
  %v_dqu_u = trunc i64 %v_dqu_64 to i32
  %v_dqu = sub i32 %v_dqu_u, %df_off
  br label %done_dqu

done_dqu:
  %dqu = phi i32 [ 0, %done_dqy1 ], [ 0, %chk_dqu ], [ %v_dqu, %rd_dqu ]
  %has_v = icmp ne i32 %dbv, 0
  br i1 %has_v, label %chk_dqv, label %gdf_sec

chk_dqv:
  %f_dqv = call i32 @av2_br_read_bit(ptr %br)
  %do_dqv = icmp ne i32 %f_dqv, 0
  br i1 %do_dqv, label %rd_dqv, label %gdf_sec

rd_dqv:
  %v_dqv_64 = call i64 @av2_br_read_bits(ptr %br, i32 %dfp)
  %v_dqv_u = trunc i64 %v_dqv_64 to i32
  %v_dqv = sub i32 %v_dqv_u, %df_off
  br label %gdf_sec

gdf_sec:
  %dqv = phi i32 [ 0, %done_dqu ], [ 0, %chk_dqv ], [ %v_dqv, %rd_dqv ]
  %has_gdf_s = icmp ne i32 %sgdf, 0
  %not_ll_gdf = icmp ne i32 %yac, 0
  %do_gdf_s = and i1 %has_gdf_s, %not_ll_gdf
  br i1 %do_gdf_s, label %gdf_en_chk, label %cdef_sec

gdf_en_chk:
  %red_gdf = icmp ne i32 %red, 0
  br i1 %red_gdf, label %gdf_read, label %gdf_bit

gdf_bit:
  %gb_en = call i32 @av2_br_read_bit(ptr %br)
  %g_on = icmp ne i32 %gb_en, 0
  br i1 %g_on, label %gdf_read, label %cdef_sec

gdf_read:
  %g_not_um = icmp eq i32 %sgdf_u, 0
  %g_not_um_i = zext i1 %g_not_um to i32
  %g_sb_cl = call i32 @llvm.smin.i32(i32 %sbsi, i32 1)
  %g_sb_eff = select i1 %is_inter_fin, i32 %sbsi, i32 %g_sb_cl
  %g_sh = call i32 @llvm.smax.i32(i32 %g_not_um_i, i32 %g_sb_eff)
  %gdf_bs = shl i32 64, %g_sh
  %g_mxwh = call i32 @llvm.smax.i32(i32 %mw, i32 %mh)
  %g_big = icmp sgt i32 %g_mxwh, %gdf_bs
  %g_mtc = icmp sgt i32 %l2c_fin, 0
  %g_mtr = icmp sgt i32 %l2r_fin, 0
  %g_mt  = or i1 %g_mtc, %g_mtr
  %g_dlf = icmp ne i32 %sdlf, 0
  %g_dlft = and i1 %g_dlf, %g_mt
  %g_extra = or i1 %g_big, %g_dlft
  br i1 %g_extra, label %gdf_extra_b, label %gdf_qps

gdf_extra_b:
  %_g_ex = call i32 @av2_br_read_bit(ptr %br)
  br label %gdf_qps

gdf_qps:
  %g_ex_v = phi i32 [ 0, %gdf_read ], [ %_g_ex, %gdf_extra_b ]
  %g_en_v = add i32 1, %g_ex_v
  %_g_qp64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %_g_sc64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %_g_qp = trunc i64 %_g_qp64 to i32
  %_g_sc = trunc i64 %_g_sc64 to i32
  %g_sh_pk = shl i32 %g_sh, 2
  %g_qp_pk = shl i32 %_g_qp, 4
  %g_sc_pk = shl i32 %_g_sc, 6
  %g_pk0   = or i32 %g_en_v, %g_sh_pk
  %g_pk1   = or i32 %g_pk0, %g_qp_pk
  %g_pk_v  = or i32 %g_pk1, %g_sc_pk
  br label %cdef_sec

cdef_sec:
  %gdf_pk_fin = phi i32 [ 0, %gdf_sec ], [ 0, %gdf_bit ], [ %g_pk_v, %gdf_qps ]
  ; 8. CDEF -> off=42
  %has_cdef_seq = icmp ne i32 %scdf, 0
  br i1 %has_cdef_seq, label %cdef_en_chk, label %rst_sec

cdef_en_chk:
  %red_nz = icmp ne i32 %red, 0
  br i1 %red_nz, label %cdef_read, label %cdef_bit

cdef_bit:
  %cb_en = call i32 @av2_br_read_bit(ptr %br)
  %c_on = icmp ne i32 %cb_en, 0
  br i1 %c_on, label %cdef_read, label %rst_sec

cdef_read:
  %damp64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %damp32 = trunc i64 %damp64 to i32
  %cdef_damp = add i32 %damp32, 3
  %ns64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %ns32 = trunc i64 %ns64 to i32
  %cdef_nstr = add i32 %ns32, 1
  %cskp_adp = icmp eq i32 %cskp, 2
  br i1 %cskp_adp, label %cdef_skp_b, label %cdef_loop_pre

cdef_skp_b:
  %_csb = call i32 @av2_br_read_bit(ptr %br)
  br label %cdef_loop_pre

cdef_loop_pre:
  %cdef_onsk = phi i32 [ %cskp, %cdef_read ], [ %_csb, %cdef_skp_b ]
  br label %cdef_loop

cdef_loop:
  %ci = phi i32 [ 0, %cdef_loop_pre ], [ %cin, %cdef_next ]
  %y_s0_acc = phi i32 [ 0, %cdef_loop_pre ], [ %y_s0_n, %cdef_next ]
  %u_s0_acc = phi i32 [ 0, %cdef_loop_pre ], [ %u_s0_n, %cdef_next ]
  %y_short = call i32 @av2_br_read_bit(ptr %br)
  %y_s4 = shl i32 %y_short, 2
  %y_bits = sub i32 6, %y_s4
  %ys_64 = call i64 @av2_br_read_bits(ptr %br, i32 %y_bits)
  %ys_32 = trunc i64 %ys_64 to i32
  %ci_z = icmp eq i32 %ci, 0
  %y_s0_n = select i1 %ci_z, i32 %ys_32, i32 %y_s0_acc
  br i1 %has_cdef_str, label %cdef_st_y, label %cdef_chk_uv
cdef_st_y:
  %ci64_y = zext i32 %ci to i64
  %p_csy = getelementptr inbounds i8, ptr %out_cdef_str, i64 %ci64_y
  %ys_8 = trunc i32 %ys_32 to i8
  store i8 %ys_8, ptr %p_csy, align 1
  br label %cdef_chk_uv
cdef_chk_uv:
  br i1 %not_mono, label %cdef_uv, label %cdef_next

cdef_uv:
  %uv_short = call i32 @av2_br_read_bit(ptr %br)
  %uv_s4 = shl i32 %uv_short, 2
  %uv_bits = sub i32 6, %uv_s4
  %uvs_64 = call i64 @av2_br_read_bits(ptr %br, i32 %uv_bits)
  %uvs_32 = trunc i64 %uvs_64 to i32
  %u_s0_c = select i1 %ci_z, i32 %uvs_32, i32 %u_s0_acc
  br i1 %has_cdef_str, label %cdef_st_uv, label %cdef_next
cdef_st_uv:
  %ci_u = add i32 %ci, 8
  %ci64_u = zext i32 %ci_u to i64
  %p_csu = getelementptr inbounds i8, ptr %out_cdef_str, i64 %ci64_u
  %uvs_8 = trunc i32 %uvs_32 to i8
  store i8 %uvs_8, ptr %p_csu, align 1
  br label %cdef_next

cdef_next:
  %u_s0_n = phi i32 [ %u_s0_acc, %cdef_chk_uv ], [ %u_s0_c, %cdef_uv ], [ %u_s0_c, %cdef_st_uv ]
  %cin = add i32 %ci, 1
  %c_cont = icmp slt i32 %cin, %cdef_nstr
  br i1 %c_cont, label %cdef_loop, label %rst_sec

rst_sec:
  %cdef_en_f = phi i32 [ 0, %cdef_sec ], [ 0, %cdef_bit ], [ 1, %cdef_next ]
  %cdef_damp_f = phi i32 [ 0, %cdef_sec ], [ 0, %cdef_bit ], [ %cdef_damp, %cdef_next ]
  %cdef_nstr_0 = phi i32 [ 0, %cdef_sec ], [ 0, %cdef_bit ], [ %cdef_nstr, %cdef_next ]
  %cdef_ys0_f  = phi i32 [ 0, %cdef_sec ], [ 0, %cdef_bit ], [ %y_s0_n, %cdef_next ]
  %cdef_us0_f  = phi i32 [ 0, %cdef_sec ], [ 0, %cdef_bit ], [ %u_s0_n, %cdef_next ]
  %cdef_onsk_f = phi i32 [ 0, %cdef_sec ], [ 0, %cdef_bit ], [ %cdef_onsk, %cdef_next ]
  %cdef_ys_sh  = shl i32 %cdef_ys0_f, 8
  %cdef_us_sh  = shl i32 %cdef_us0_f, 16
  %cdef_os_sh  = shl i32 %cdef_onsk_f, 23
  %cdef_pk0    = or i32 %cdef_nstr_0, %cdef_ys_sh
  %cdef_pk1    = or i32 %cdef_pk0, %cdef_us_sh
  %cdef_nstr_f = or i32 %cdef_pk1, %cdef_os_sh

  ; 9. Loop Restoration (for y, u, v planes — dav2d/src/obu.c:1785-1991)
  br i1 %has_flto, label %clr_flto, label %rst_chk_seq
clr_flto:
  %lr_clr_sz = select i1 %has_lr_bank, i64 320, i64 52
  call void @llvm.memset.p0.i64(ptr align 1 %out_lr_flt16, i8 0, i64 %lr_clr_sz, i1 false)
  br label %rst_chk_seq
rst_chk_seq:
  %has_rst_seq = icmp ne i32 %srst, 0
  %not_ll_rst  = icmp ne i32 %yac, 0
  %do_rst_sec  = and i1 %has_rst_seq, %not_ll_rst
  br i1 %do_rst_sec, label %rst_y, label %ccso_sec

rst_y:
  %refidx7 = alloca [7 x i32], align 4
  %not_sw_rst = icmp ne i32 %obu_type, 10
  %is_inter_only = and i1 %is_inter_fin, %not_sw_rst
  %n_ref_rst = call i32 @avm_fh_build_refidx(i32 %ex_pack_fin, i32 %imp_nr, ptr %gmv_out, i32 %oh_fin, i32 %ohnb, i32 %s_rf, ptr %refidx7)
  %nr_m1_r = sub i32 %n_ref_rst, 1
  %nr_m1_c = call i32 @llvm.smax.i32(i32 %nr_m1_r, i32 0)
  %nr_gt2  = icmp sgt i32 %n_ref_rst, 2
  %nr_gt4  = icmp sgt i32 %n_ref_rst, 4
  %nb_hi   = select i1 %nr_gt4, i32 3, i32 2
  %n_bits_rst = select i1 %nr_gt2, i32 %nb_hi, i32 %nr_m1_c
  %has_nb_rst = icmp sgt i32 %n_bits_rst, 0

  %rmy_z = icmp eq i32 %rmy, 0
  %rmy_3 = icmp eq i32 %rmy, 3
  br i1 %rmy_3, label %rst_y_ns_chk, label %rst_y_rd
rst_y_rd:
  br i1 %rmy_z, label %rst_y2, label %rst_y1

rst_y2:
  %ry64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %ry2 = trunc i64 %ry64 to i32
  br label %rst_y_ns_chk

rst_y1:
  %ry_b = call i32 @av2_br_read_bit(ptr %br)
  %ry_m = sub i32 3, %rmy
  %ry1 = mul i32 %ry_b, %ry_m
  br label %rst_y_ns_chk

rst_y_ns_chk:
  %rst_ty = phi i32 [ 0, %rst_y ], [ %ry2, %rst_y2 ], [ %ry1, %rst_y1 ]
  %ry_ge2 = icmp sge i32 %rst_ty, 2
  br i1 %ry_ge2, label %rst_y_ff, label %rst_u

rst_y_ff:
  %ry_ffon = call i32 @av2_br_read_bit(ptr %br)
  %ry_ff_b = icmp ne i32 %ry_ffon, 0
  br i1 %ry_ff_b, label %rst_y_ff_det, label %rst_u

rst_y_ff_det:
  br i1 %is_inter_only, label %rst_y_tmp, label %rst_y_cls
rst_y_tmp:
  %ry_t = call i32 @av2_br_read_bit(ptr %br)
  %ry_t_b = icmp ne i32 %ry_t, 0
  br i1 %ry_t_b, label %rst_y_tref, label %rst_y_cls
rst_y_tref:
  br i1 %has_nb_rst, label %rst_y_tref_rd, label %rst_y_tref_lu
rst_y_tref_rd:
  %ry_tr64 = call i64 @av2_br_read_bits(ptr %br, i32 %n_bits_rst)
  %ry_tr32 = trunc i64 %ry_tr64 to i32
  br label %rst_y_tref_lu
rst_y_tref_lu:
  %ry_tref_i = phi i32 [ 0, %rst_y_tref ], [ %ry_tr32, %rst_y_tref_rd ]
  %ry_tr_c  = call i32 @llvm.smin.i32(i32 %ry_tref_i, i32 6)
  %ry_tr_64 = zext i32 %ry_tr_c to i64
  %p_ry_sl  = getelementptr inbounds [7 x i32], ptr %refidx7, i64 0, i64 %ry_tr_64
  %ry_tslot = load i32, ptr %p_ry_sl, align 4
  br i1 %has_lr_bank, label %rst_y_tref_bank, label %rst_u
rst_y_tref_bank:
  %ry_bs64 = sext i32 %ry_tslot to i64
  %ry_boff = mul i64 %ry_bs64, 320
  %ry_off_ci = add i64 %ry_boff, 293
  %ry_off_nc = add i64 %ry_boff, 294
  %p_ry_ci   = getelementptr inbounds i8, ptr %dpb_lr_bank, i64 %ry_off_ci
  %p_ry_nc   = getelementptr inbounds i8, ptr %dpb_lr_bank, i64 %ry_off_nc
  %ry_ci_b8  = load i8, ptr %p_ry_ci, align 1
  %ry_nc_b8  = load i8, ptr %p_ry_nc, align 1
  %ry_ci_bk  = zext i8 %ry_ci_b8 to i32
  %ry_nc_bk0 = zext i8 %ry_nc_b8 to i32
  %ry_nc_bk  = call i32 @llvm.smax.i32(i32 %ry_nc_bk0, i32 1)
  br label %rst_u
rst_y_cls:
  %ry_ci64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %ry_ci   = trunc i64 %ry_ci64 to i32
  %ry_m3_0 = sub i32 %ry_ci, 3
  %ry_m3   = call i32 @llvm.smax.i32(i32 %ry_m3_0, i32 0)
  %ry_m5_0 = sub i32 %ry_ci, 5
  %ry_m5   = call i32 @llvm.smax.i32(i32 %ry_m5_0, i32 0)
  %ry_m5_2 = shl i32 %ry_m5, 1
  %ry_nc0  = add i32 1, %ry_ci
  %ry_nc1  = add i32 %ry_nc0, %ry_m3
  %ry_nc   = add i32 %ry_nc1, %ry_m5_2
  br label %rst_u

rst_u:
  %ry_ff_f     = phi i32 [ 0, %rst_y_ns_chk ], [ 0, %rst_y_ff ], [ 1, %rst_y_tref_lu ], [ 1, %rst_y_tref_bank ], [ 1, %rst_y_cls ]
  %ry_tmp_f    = phi i32 [ 0, %rst_y_ns_chk ], [ 0, %rst_y_ff ], [ 1, %rst_y_tref_lu ], [ 1, %rst_y_tref_bank ], [ 0, %rst_y_cls ]
  %ry_tslot_f  = phi i32 [ 0, %rst_y_ns_chk ], [ 0, %rst_y_ff ], [ %ry_tslot, %rst_y_tref_lu ], [ %ry_tslot, %rst_y_tref_bank ], [ 0, %rst_y_cls ]
  %ry_cls_idx  = phi i32 [ 0, %rst_y_ns_chk ], [ 0, %rst_y_ff ], [ 0, %rst_y_tref_lu ], [ %ry_ci_bk, %rst_y_tref_bank ], [ %ry_ci, %rst_y_cls ]
  %ry_num_cls  = phi i32 [ 1, %rst_y_ns_chk ], [ 1, %rst_y_ff ], [ 1, %rst_y_tref_lu ], [ %ry_nc_bk, %rst_y_tref_bank ], [ %ry_nc, %rst_y_cls ]
  br i1 %not_mono, label %rst_u_rd, label %rst_usz_y

rst_u_rd:
  %rmuv_3 = icmp eq i32 %rmuv, 3
  br i1 %rmuv_3, label %rst_usz_y, label %rst_u_go
rst_u_go:
  %rmuv_z = icmp eq i32 %rmuv, 0
  br i1 %rmuv_z, label %rst_u2, label %rst_u1
rst_u2:
  %ru64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %ru2 = trunc i64 %ru64 to i32
  br label %rst_u_ff_chk
rst_u1:
  %ru_b = call i32 @av2_br_read_bit(ptr %br)
  %ruv_mu = sub i32 3, %rmuv
  %ru1 = mul i32 %ru_b, %ruv_mu
  br label %rst_u_ff_chk
rst_u_ff_chk:
  %rst_tu_c = phi i32 [ %ru2, %rst_u2 ], [ %ru1, %rst_u1 ]
  %ru_ge2 = icmp sge i32 %rst_tu_c, 2
  br i1 %ru_ge2, label %rst_u_ff, label %rst_v_go
rst_u_ff:
  %ru_ffon = call i32 @av2_br_read_bit(ptr %br)
  %ru_ff_b = icmp ne i32 %ru_ffon, 0
  %ru_tmp_go = and i1 %ru_ff_b, %is_inter_only
  br i1 %ru_tmp_go, label %rst_u_tmp, label %rst_v_go
rst_u_tmp:
  %ru_t = call i32 @av2_br_read_bit(ptr %br)
  %ru_t_b = icmp ne i32 %ru_t, 0
  br i1 %ru_t_b, label %rst_u_tref, label %rst_v_go
rst_u_tref:
  br i1 %has_nb_rst, label %rst_u_tref_rd, label %rst_u_tref_lu
rst_u_tref_rd:
  %ru_tr64 = call i64 @av2_br_read_bits(ptr %br, i32 %n_bits_rst)
  %ru_tr32 = trunc i64 %ru_tr64 to i32
  br label %rst_u_tref_lu
rst_u_tref_lu:
  %ru_tref_i = phi i32 [ 0, %rst_u_tref ], [ %ru_tr32, %rst_u_tref_rd ]
  %ru_tr_c  = call i32 @llvm.smin.i32(i32 %ru_tref_i, i32 6)
  %ru_tr_64 = zext i32 %ru_tr_c to i64
  %p_ru_sl  = getelementptr inbounds [7 x i32], ptr %refidx7, i64 0, i64 %ru_tr_64
  %ru_tslot = load i32, ptr %p_ru_sl, align 4
  br label %rst_v_go

rst_v_go:
  %ru_ff_v    = phi i32 [ 0, %rst_u_ff_chk ], [ %ru_ffon, %rst_u_ff ], [ 1, %rst_u_tmp ], [ 1, %rst_u_tref_lu ]
  %ru_tmp_v   = phi i32 [ 0, %rst_u_ff_chk ], [ 0, %rst_u_ff ], [ 0, %rst_u_tmp ], [ 1, %rst_u_tref_lu ]
  %ru_tslot_v = phi i32 [ 0, %rst_u_ff_chk ], [ 0, %rst_u_ff ], [ 0, %rst_u_tmp ], [ %ru_tslot, %rst_u_tref_lu ]
  br i1 %rmuv_z, label %rst_v2, label %rst_v1
rst_v2:
  %rv64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %rv2 = trunc i64 %rv64 to i32
  br label %rst_v_ff_chk
rst_v1:
  %rv_b = call i32 @av2_br_read_bit(ptr %br)
  %ruv_mv = sub i32 3, %rmuv
  %rv1 = mul i32 %rv_b, %ruv_mv
  br label %rst_v_ff_chk
rst_v_ff_chk:
  %rst_tv_c = phi i32 [ %rv2, %rst_v2 ], [ %rv1, %rst_v1 ]
  %rv_ge2 = icmp sge i32 %rst_tv_c, 2
  br i1 %rv_ge2, label %rst_v_ff, label %rst_usz_y
rst_v_ff:
  %rv_ffon = call i32 @av2_br_read_bit(ptr %br)
  %rv_ff_b = icmp ne i32 %rv_ffon, 0
  %rv_tmp_go = and i1 %rv_ff_b, %is_inter_only
  br i1 %rv_tmp_go, label %rst_v_tmp, label %rst_usz_y
rst_v_tmp:
  %rv_t = call i32 @av2_br_read_bit(ptr %br)
  %rv_t_b = icmp ne i32 %rv_t, 0
  br i1 %rv_t_b, label %rst_v_tref, label %rst_usz_y
rst_v_tref:
  br i1 %has_nb_rst, label %rst_v_tref_rd, label %rst_v_tref_lu
rst_v_tref_rd:
  %rv_tr64 = call i64 @av2_br_read_bits(ptr %br, i32 %n_bits_rst)
  %rv_tr32 = trunc i64 %rv_tr64 to i32
  br label %rst_v_tref_lu
rst_v_tref_lu:
  %rv_tref_i = phi i32 [ 0, %rst_v_tref ], [ %rv_tr32, %rst_v_tref_rd ]
  %rv_tr_c  = call i32 @llvm.smin.i32(i32 %rv_tref_i, i32 6)
  %rv_tr_64 = zext i32 %rv_tr_c to i64
  %p_rv_sl  = getelementptr inbounds [7 x i32], ptr %refidx7, i64 0, i64 %rv_tr_64
  %rv_tslot = load i32, ptr %p_rv_sl, align 4
  br label %rst_usz_y

rst_usz_y:
  %rst_tu_v   = phi i32 [ 0, %rst_u ], [ 0, %rst_u_rd ], [ %rst_tu_c, %rst_v_ff_chk ], [ %rst_tu_c, %rst_v_ff ], [ %rst_tu_c, %rst_v_tmp ], [ %rst_tu_c, %rst_v_tref_lu ]
  %rst_tv_v   = phi i32 [ 0, %rst_u ], [ 0, %rst_u_rd ], [ %rst_tv_c, %rst_v_ff_chk ], [ %rst_tv_c, %rst_v_ff ], [ %rst_tv_c, %rst_v_tmp ], [ %rst_tv_c, %rst_v_tref_lu ]
  %ru_ff_f    = phi i32 [ 0, %rst_u ], [ 0, %rst_u_rd ], [ %ru_ff_v, %rst_v_ff_chk ], [ %ru_ff_v, %rst_v_ff ], [ %ru_ff_v, %rst_v_tmp ], [ %ru_ff_v, %rst_v_tref_lu ]
  %ru_tmp_f   = phi i32 [ 0, %rst_u ], [ 0, %rst_u_rd ], [ %ru_tmp_v, %rst_v_ff_chk ], [ %ru_tmp_v, %rst_v_ff ], [ %ru_tmp_v, %rst_v_tmp ], [ %ru_tmp_v, %rst_v_tref_lu ]
  %ru_tslot_f = phi i32 [ 0, %rst_u ], [ 0, %rst_u_rd ], [ %ru_tslot_v, %rst_v_ff_chk ], [ %ru_tslot_v, %rst_v_ff ], [ %ru_tslot_v, %rst_v_tmp ], [ %ru_tslot_v, %rst_v_tref_lu ]
  %rv_ff_f    = phi i32 [ 0, %rst_u ], [ 0, %rst_u_rd ], [ 0, %rst_v_ff_chk ], [ %rv_ffon, %rst_v_ff ], [ 1, %rst_v_tmp ], [ 1, %rst_v_tref_lu ]
  %rv_tmp_f   = phi i32 [ 0, %rst_u ], [ 0, %rst_u_rd ], [ 0, %rst_v_ff_chk ], [ 0, %rst_v_ff ], [ 0, %rst_v_tmp ], [ 1, %rst_v_tref_lu ]
  %rv_tslot_f = phi i32 [ 0, %rst_u ], [ 0, %rst_u_rd ], [ 0, %rst_v_ff_chk ], [ 0, %rst_v_ff ], [ 0, %rst_v_tmp ], [ %rv_tslot, %rst_v_tref_lu ]
  %ry_nz = icmp ne i32 %rst_ty, 0
  br i1 %ry_nz, label %rst_usz_y_rd, label %rst_usz_uv_chk

rst_usz_y_rd:
  %uy_b0 = call i32 @av2_br_read_bit(ptr %br)
  %uy_is1 = icmp ne i32 %uy_b0, 0
  br i1 %uy_is1, label %rst_usz_y_done, label %rst_usz_y_b1
rst_usz_y_b1:
  %uy_lt2 = icmp slt i32 %sbsi, 2
  br i1 %uy_lt2, label %rst_usz_y_b1r, label %rst_usz_y_done
rst_usz_y_b1r:
  %uy_b1 = call i32 @av2_br_read_bit(ptr %br)
  %uy_b1z = icmp eq i32 %uy_b1, 0
  br i1 %uy_b1z, label %rst_usz_y_b2, label %rst_usz_y_done
rst_usz_y_b2:
  %uy_sb0 = icmp eq i32 %sbsi, 0
  br i1 %uy_sb0, label %rst_usz_y_b2r, label %rst_usz_y_done
rst_usz_y_b2r:
  %uy_b2 = call i32 @av2_br_read_bit(ptr %br)
  %uy_b2z = icmp eq i32 %uy_b2, 0
  %uy_sz2 = select i1 %uy_b2z, i32 6, i32 7
  br label %rst_usz_y_done

rst_usz_y_done:
  %rst_uy_sz = phi i32 [ 8, %rst_usz_y_rd ], [ 9, %rst_usz_y_b1 ], [ 9, %rst_usz_y_b1r ], [ 7, %rst_usz_y_b2 ], [ %uy_sz2, %rst_usz_y_b2r ]
  br label %rst_usz_uv_chk

rst_usz_uv_chk:
  %rst_uy_f = phi i32 [ 9, %rst_usz_y ], [ %rst_uy_sz, %rst_usz_y_done ]
  %ruv_or = or i32 %rst_tu_v, %rst_tv_v
  %ruv_nz = icmp ne i32 %ruv_or, 0
  br i1 %ruv_nz, label %rst_usz_uv_rd, label %rst_flt_y_chk

rst_usz_uv_rd:
  %uuv_b0 = call i32 @av2_br_read_bit(ptr %br)
  %uuv_is1 = icmp ne i32 %uuv_b0, 0
  br i1 %uuv_is1, label %rst_usz_uv_done, label %rst_usz_uv_b1
rst_usz_uv_b1:
  %uuv_lt2 = icmp slt i32 %sbsi, 2
  br i1 %uuv_lt2, label %rst_usz_uv_b1r, label %rst_usz_uv_done
rst_usz_uv_b1r:
  %uuv_b1 = call i32 @av2_br_read_bit(ptr %br)
  %uuv_b1z = icmp eq i32 %uuv_b1, 0
  br i1 %uuv_b1z, label %rst_usz_uv_b2, label %rst_usz_uv_done
rst_usz_uv_b2:
  %uuv_sb0 = icmp eq i32 %sbsi, 0
  br i1 %uuv_sb0, label %rst_usz_uv_b2r, label %rst_usz_uv_done
rst_usz_uv_b2r:
  %uuv_b2 = call i32 @av2_br_read_bit(ptr %br)
  %uuv_b2z = icmp eq i32 %uuv_b2, 0
  %uuv_sz2 = select i1 %uuv_b2z, i32 5, i32 6
  br label %rst_usz_uv_done

rst_usz_uv_done:
  %rst_uuv_sz = phi i32 [ 7, %rst_usz_uv_rd ], [ 8, %rst_usz_uv_b1 ], [ 8, %rst_usz_uv_b1r ], [ 6, %rst_usz_uv_b2 ], [ %uuv_sz2, %rst_usz_uv_b2r ]
  br label %rst_flt_y_chk

rst_flt_y_chk:
  %rst_uuv_f = phi i32 [ 8, %rst_usz_uv_chk ], [ %rst_uuv_sz, %rst_usz_uv_done ]
  %no_pc_wiener = and i32 %rmy, 1
  %has_ff_y = icmp ne i32 %ry_ff_f, 0
  br i1 %has_ff_y, label %rst_flt_y_rd, label %rst_flt_u_chk

rst_flt_y_rd:
  %p_flty_use = select i1 %has_flto, ptr %out_lr_flt16, ptr null
  %rst_ynz_rd = call i32 @avm_br_parse_ns_plane_filters(ptr %br, i32 0, i1 %is_inter_only, i32 %n_ref_rst, ptr %refidx7, i32 %no_pc_wiener, i32 %ry_ff_f, i32 %ry_tmp_f, i32 %ry_tslot_f, i32 %ry_num_cls, ptr %dpb_lr_bank, ptr %p_flty_use)
  br label %rst_flt_u_chk

rst_flt_u_chk:
  %rst_ynz_v = phi i32 [ 0, %rst_flt_y_chk ], [ %rst_ynz_rd, %rst_flt_y_rd ]
  %has_ff_u = icmp ne i32 %ru_ff_f, 0
  br i1 %has_ff_u, label %rst_flt_u_rd, label %rst_flt_v_chk

rst_flt_u_rd:
  %u_lr_off = select i1 %has_lr_bank, i64 256, i64 16
  %p_fltu = getelementptr inbounds i8, ptr %out_lr_flt16, i64 %u_lr_off
  %p_fltu_use = select i1 %has_flto, ptr %p_fltu, ptr null
  %rst_unz_rd = call i32 @avm_br_parse_ns_plane_filters(ptr %br, i32 1, i1 %is_inter_only, i32 %n_ref_rst, ptr %refidx7, i32 %no_pc_wiener, i32 %ru_ff_f, i32 %ru_tmp_f, i32 %ru_tslot_f, i32 1, ptr %dpb_lr_bank, ptr %p_fltu_use)
  br label %rst_flt_v_chk

rst_flt_v_chk:
  %rst_unz_v = phi i32 [ 0, %rst_flt_u_chk ], [ %rst_unz_rd, %rst_flt_u_rd ]
  %has_ff_v = icmp ne i32 %rv_ff_f, 0
  br i1 %has_ff_v, label %rst_flt_v_rd, label %rst_store_meta

rst_flt_v_rd:
  %v_lr_off = select i1 %has_lr_bank, i64 274, i64 34
  %p_fltv = getelementptr inbounds i8, ptr %out_lr_flt16, i64 %v_lr_off
  %p_fltv_use = select i1 %has_flto, ptr %p_fltv, ptr null
  %rst_vnz_rd = call i32 @avm_br_parse_ns_plane_filters(ptr %br, i32 2, i1 %is_inter_only, i32 %n_ref_rst, ptr %refidx7, i32 %no_pc_wiener, i32 %rv_ff_f, i32 %rv_tmp_f, i32 %rv_tslot_f, i32 1, ptr %dpb_lr_bank, ptr %p_fltv_use)
  br label %rst_store_meta

rst_store_meta:
  %rst_vnz_v = phi i32 [ 0, %rst_flt_v_chk ], [ %rst_vnz_rd, %rst_flt_v_rd ]
  %do_st_meta = and i1 %has_flto, %has_lr_bank
  br i1 %do_st_meta, label %rst_st_meta_go, label %ccso_sec
rst_st_meta_go:
  %p_m292 = getelementptr inbounds i8, ptr %out_lr_flt16, i64 292
  %p_m293 = getelementptr inbounds i8, ptr %out_lr_flt16, i64 293
  %p_m294 = getelementptr inbounds i8, ptr %out_lr_flt16, i64 294
  %p_m295 = getelementptr inbounds i8, ptr %out_lr_flt16, i64 295
  %p_m296 = getelementptr inbounds i8, ptr %out_lr_flt16, i64 296
  %m292_8 = trunc i32 %ry_ff_f to i8
  %m293_8 = trunc i32 %ry_cls_idx to i8
  %m294_8 = trunc i32 %ry_num_cls to i8
  %m295_8 = trunc i32 %ru_ff_f to i8
  %m296_8 = trunc i32 %rv_ff_f to i8
  store i8 %m292_8, ptr %p_m292, align 1
  store i8 %m293_8, ptr %p_m293, align 1
  store i8 %m294_8, ptr %p_m294, align 1
  store i8 %m295_8, ptr %p_m295, align 1
  store i8 %m296_8, ptr %p_m296, align 1
  br label %ccso_sec

ccso_sec:
  %rst_ty_f   = phi i32 [ 0, %rst_chk_seq ], [ %rst_ty, %rst_store_meta ], [ %rst_ty, %rst_st_meta_go ]
  %rst_tu_f   = phi i32 [ 0, %rst_chk_seq ], [ %rst_tu_v, %rst_store_meta ], [ %rst_tu_v, %rst_st_meta_go ]
  %rst_tv_f   = phi i32 [ 0, %rst_chk_seq ], [ %rst_tv_v, %rst_store_meta ], [ %rst_tv_v, %rst_st_meta_go ]
  %rst_yff_f  = phi i32 [ 0, %rst_chk_seq ], [ %ry_ff_f, %rst_store_meta ], [ %ry_ff_f, %rst_st_meta_go ]
  %rst_uff_f  = phi i32 [ 0, %rst_chk_seq ], [ %ru_ff_f, %rst_store_meta ], [ %ru_ff_f, %rst_st_meta_go ]
  %rst_vff_f  = phi i32 [ 0, %rst_chk_seq ], [ %rv_ff_f, %rst_store_meta ], [ %rv_ff_f, %rst_st_meta_go ]
  %rst_uy_fin = phi i32 [ 9, %rst_chk_seq ], [ %rst_uy_f, %rst_store_meta ], [ %rst_uy_f, %rst_st_meta_go ]
  %rst_uuv_fin = phi i32 [ 8, %rst_chk_seq ], [ %rst_uuv_f, %rst_store_meta ], [ %rst_uuv_f, %rst_st_meta_go ]
  %rst_ynz_f  = phi i32 [ 0, %rst_chk_seq ], [ %rst_ynz_v, %rst_store_meta ], [ %rst_ynz_v, %rst_st_meta_go ]
  %rst_unz_f  = phi i32 [ 0, %rst_chk_seq ], [ %rst_unz_v, %rst_store_meta ], [ %rst_unz_v, %rst_st_meta_go ]
  %rst_vnz_f  = phi i32 [ 0, %rst_chk_seq ], [ %rst_vnz_v, %rst_store_meta ], [ %rst_vnz_v, %rst_st_meta_go ]
  %rst_ycls_f = phi i32 [ 0, %rst_chk_seq ], [ %ry_cls_idx, %rst_store_meta ], [ %ry_cls_idx, %rst_st_meta_go ]

  %has_ccso_s = icmp ne i32 %sccso, 0
  %not_ll_cc  = icmp ne i32 %yac, 0
  %do_ccso_s  = and i1 %has_ccso_s, %not_ll_cc
  br i1 %do_ccso_s, label %ccso_en_chk, label %mode_sec

ccso_en_chk:
  %red_cc = icmp ne i32 %red, 0
  br i1 %red_cc, label %ccso_planes, label %ccso_bit

ccso_bit:
  %cc_en = call i32 @av2_br_read_bit(ptr %br)
  %cc_on = icmp ne i32 %cc_en, 0
  br i1 %cc_on, label %ccso_planes, label %mode_sec

ccso_planes:
  %cc_mono = icmp eq i32 %lay, 1
  %cc_np   = select i1 %cc_mono, i32 1, i32 3
  %cc_ex_n = and i32 %ex_pack_fin, 7
  %cc_has_ex = icmp ne i32 %cc_ex_n, 0
  %cc_nrf  = select i1 %cc_has_ex, i32 %cc_ex_n, i32 %imp_nr
  %cc_gt2  = icmp sgt i32 %cc_nrf, 2
  %cc_gt4  = icmp sgt i32 %cc_nrf, 4
  %cc_gt8  = icmp sgt i32 %cc_nrf, 8
  %cc_m1_0 = sub i32 %cc_nrf, 1
  %cc_m1   = call i32 @llvm.smax.i32(i32 %cc_m1_0, i32 0)
  %cc_nb0  = select i1 %cc_gt2, i32 2, i32 %cc_m1
  %cc_nb1  = select i1 %cc_gt4, i32 3, i32 %cc_nb0
  %cc_nb   = select i1 %cc_gt8, i32 4, i32 %cc_nb1
  %cc_nb_pos = icmp sgt i32 %cc_nb, 0
  br label %ccso_p_loop

ccso_p_loop:
  %ccp = phi i32 [ 0, %ccso_planes ], [ %ccp_n, %ccso_p_next ]
  %cc_en_m  = phi i32 [ 0, %ccso_planes ], [ %cc_en_mn, %ccso_p_next ]
  %cc_sru_m = phi i32 [ 0, %ccso_planes ], [ %cc_sru_mn, %ccso_p_next ]
  %cc_done = icmp sge i32 %ccp, %cc_np
  br i1 %cc_done, label %mode_sec, label %ccso_p_body

ccso_p_body:
  %cc_p_bit = shl i32 1, %ccp
  %ccp_en = call i32 @av2_br_read_bit(ptr %br)
  %ccp64 = zext i32 %ccp to i64
  %ccp_off = mul i64 %ccp64, 80
  br i1 %has_ccso_out, label %ccso_st_en, label %ccso_p_en_chk
ccso_st_en:
  %p_cc_p = getelementptr inbounds i8, ptr %out_ccso, i64 %ccp_off
  %ccp_en8 = trunc i32 %ccp_en to i8
  store i8 %ccp_en8, ptr %p_cc_p, align 1
  br label %ccso_p_en_chk
ccso_p_en_chk:
  %ccp_on = icmp ne i32 %ccp_en, 0
  br i1 %ccp_on, label %ccso_p_inter_chk, label %ccso_p_next

ccso_p_inter_chk:
  br i1 %is_inter_fin, label %ccso_p_inter, label %ccso_p_hdr

ccso_p_inter:
  %cc_ru = call i32 @av2_br_read_bit(ptr %br)
  %cc_sru = call i32 @av2_br_read_bit(ptr %br)
  br i1 %has_ccso_out, label %ccso_st_ru, label %ccso_p_inter_c
ccso_st_ru:
  %p_cc_p1 = getelementptr inbounds i8, ptr %out_ccso, i64 %ccp_off
  %p_cc_ru = getelementptr inbounds i8, ptr %p_cc_p1, i64 1
  %p_cc_sru = getelementptr inbounds i8, ptr %p_cc_p1, i64 2
  %cc_ru8 = trunc i32 %cc_ru to i8
  %cc_sru8 = trunc i32 %cc_sru to i8
  store i8 %cc_ru8, ptr %p_cc_ru, align 1
  store i8 %cc_sru8, ptr %p_cc_sru, align 1
  br label %ccso_p_inter_c
ccso_p_inter_c:
  %cc_r_or = or i32 %cc_ru, %cc_sru
  %cc_r_nz = icmp ne i32 %cc_r_or, 0
  %cc_need_ref = and i1 %cc_r_nz, %cc_nb_pos
  br i1 %cc_need_ref, label %ccso_p_ref, label %ccso_p_ru_chk

ccso_p_ref:
  %_cc_ref = call i64 @av2_br_read_bits(ptr %br, i32 %cc_nb)
  br i1 %has_ccso_out, label %ccso_st_ref, label %ccso_p_ru_chk
ccso_st_ref:
  %p_cc_p2 = getelementptr inbounds i8, ptr %out_ccso, i64 %ccp_off
  %p_cc_ref = getelementptr inbounds i8, ptr %p_cc_p2, i64 3
  %cc_ref8 = trunc i64 %_cc_ref to i8
  store i8 %cc_ref8, ptr %p_cc_ref, align 1
  br label %ccso_p_ru_chk

ccso_p_ru_chk:
  %cc_not_ru = icmp eq i32 %cc_ru, 0
  br i1 %cc_not_ru, label %ccso_p_hdr, label %ccso_p_next

ccso_p_hdr:
  %cc_sru_h = phi i32 [ 0, %ccso_p_inter_chk ], [ %cc_sru, %ccso_p_ru_chk ]
  %cc_bo = call i32 @av2_br_read_bit(ptr %br)
  %cc_si64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %cc_si = trunc i64 %cc_si64 to i32
  %cc_is_bo = icmp ne i32 %cc_bo, 0
  br i1 %cc_is_bo, label %ccso_bo_only, label %ccso_edge

ccso_bo_only:
  %cc_mbl_bo64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %cc_mbl_bo = trunc i64 %cc_mbl_bo64 to i32
  br label %ccso_off_prep

ccso_edge:
  %cc_qi64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %cc_qi = trunc i64 %cc_qi64 to i32
  %_cc_efs64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %cc_efs = trunc i64 %_cc_efs64 to i32
  %cc_si0 = icmp eq i32 %cc_si, 0
  %cc_qi3 = icmp eq i32 %cc_qi, 3
  %cc_qzero = and i1 %cc_si0, %cc_qi3
  br i1 %cc_qzero, label %ccso_mbl_e, label %ccso_eclf

ccso_eclf:
  %cc_eclf_b = call i32 @av2_br_read_bit(ptr %br)
  br label %ccso_mbl_e

ccso_mbl_e:
  %cc_eclf = phi i32 [ 0, %ccso_edge ], [ %cc_eclf_b, %ccso_eclf ]
  %cc_mbl_e64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %cc_mbl_e = trunc i64 %cc_mbl_e64 to i32
  %cc_ne_e = sub i32 3, %cc_eclf
  br label %ccso_off_prep

ccso_off_prep:
  %cc_ne  = phi i32 [ 1, %ccso_bo_only ], [ %cc_ne_e, %ccso_mbl_e ]
  %cc_mbl = phi i32 [ %cc_mbl_bo, %ccso_bo_only ], [ %cc_mbl_e, %ccso_mbl_e ]
  %cc_qi_f   = phi i32 [ 0, %ccso_bo_only ], [ %cc_qi, %ccso_mbl_e ]
  %cc_efs_f  = phi i32 [ 0, %ccso_bo_only ], [ %cc_efs, %ccso_mbl_e ]
  %cc_eclf_f = phi i32 [ 0, %ccso_bo_only ], [ %cc_eclf, %ccso_mbl_e ]
  br i1 %has_ccso_out, label %ccso_st_hdr, label %ccso_off_prep2
ccso_st_hdr:
  %p_cc_p3   = getelementptr inbounds i8, ptr %out_ccso, i64 %ccp_off
  %p_cc_bo   = getelementptr inbounds i8, ptr %p_cc_p3, i64 4
  %p_cc_si   = getelementptr inbounds i8, ptr %p_cc_p3, i64 5
  %p_cc_qi   = getelementptr inbounds i8, ptr %p_cc_p3, i64 6
  %p_cc_efs  = getelementptr inbounds i8, ptr %p_cc_p3, i64 7
  %p_cc_eclf = getelementptr inbounds i8, ptr %p_cc_p3, i64 8
  %p_cc_mbl  = getelementptr inbounds i8, ptr %p_cc_p3, i64 9
  %cc_bo8   = trunc i32 %cc_bo to i8
  %cc_si8   = trunc i32 %cc_si to i8
  %cc_qi8   = trunc i32 %cc_qi_f to i8
  %cc_efs8  = trunc i32 %cc_efs_f to i8
  %cc_eclf8 = trunc i32 %cc_eclf_f to i8
  %cc_mbl8  = trunc i32 %cc_mbl to i8
  store i8 %cc_bo8,   ptr %p_cc_bo, align 1
  store i8 %cc_si8,   ptr %p_cc_si, align 1
  store i8 %cc_qi8,   ptr %p_cc_qi, align 1
  store i8 %cc_efs8,  ptr %p_cc_efs, align 1
  store i8 %cc_eclf8, ptr %p_cc_eclf, align 1
  store i8 %cc_mbl8,  ptr %p_cc_mbl, align 1
  br label %ccso_off_prep2
ccso_off_prep2:
  %cc_mb  = shl i32 1, %cc_mbl
  %cc_mb_m1 = sub i32 %cc_mb, 1
  %cc_tot_o = mul i32 %cc_ne, %cc_ne
  %cc_tot   = mul i32 %cc_tot_o, %cc_mb
  br label %ccso_o_loop

ccso_o_loop:
  %cco = phi i32 [ 0, %ccso_off_prep2 ], [ %cco_n, %ccso_o_inc ]
  %cco_d = icmp sge i32 %cco, %cc_tot
  br i1 %cco_d, label %ccso_p_next, label %ccso_u_loop

ccso_u_loop:
  %ccu = phi i32 [ 0, %ccso_o_loop ], [ %ccu_n, %ccso_u_next ]
  %ccu_d = icmp sge i32 %ccu, 7
  br i1 %ccu_d, label %ccso_o_done, label %ccso_u_bit

ccso_u_bit:
  %ccu_b = call i32 @av2_br_read_bit(ptr %br)
  %ccu_0 = icmp eq i32 %ccu_b, 0
  br i1 %ccu_0, label %ccso_o_done, label %ccso_u_next

ccso_u_next:
  %ccu_n = add nuw nsw i32 %ccu, 1
  br label %ccso_u_loop

ccso_o_done:
  %ccu_nz = icmp ne i32 %ccu, 0
  %st_fo = and i1 %has_ccso_out, %ccu_nz
  br i1 %st_fo, label %ccso_st_fo, label %ccso_o_inc
ccso_st_fo:
  %cco_o  = and i32 %cco, %cc_mb_m1
  %cco_nm = lshr i32 %cco, %cc_mbl
  %cco_n_i = udiv i32 %cco_nm, %cc_ne
  %cco_m_i = urem i32 %cco_nm, %cc_ne
  %fo_n16 = shl i32 %cco_n_i, 4
  %fo_m4  = shl i32 %cco_m_i, 2
  %fo_oh  = lshr i32 %cco_o, 1
  %fo_b0  = add i32 16, %fo_n16
  %fo_b1  = add i32 %fo_b0, %fo_m4
  %fo_b   = add i32 %fo_b1, %fo_oh
  %fo_b64 = zext i32 %fo_b to i64
  %p_cc_p4 = getelementptr inbounds i8, ptr %out_ccso, i64 %ccp_off
  %p_fo_b  = getelementptr inbounds i8, ptr %p_cc_p4, i64 %fo_b64
  %fo_old8 = load i8, ptr %p_fo_b, align 1
  %fo_old  = zext i8 %fo_old8 to i32
  %fo_nib  = and i32 %cco_o, 1
  %fo_sh   = shl i32 %fo_nib, 2
  %fo_val  = shl i32 %ccu, %fo_sh
  %fo_new  = or i32 %fo_old, %fo_val
  %fo_new8 = trunc i32 %fo_new to i8
  store i8 %fo_new8, ptr %p_fo_b, align 1
  br label %ccso_o_inc
ccso_o_inc:
  %cco_n = add nuw nsw i32 %cco, 1
  br label %ccso_o_loop

ccso_p_next:
  %cc_sru_p  = phi i32 [ 0, %ccso_p_en_chk ], [ %cc_sru, %ccso_p_ru_chk ], [ %cc_sru_h, %ccso_o_loop ]
  %cc_en_b   = phi i32 [ 0, %ccso_p_en_chk ], [ %cc_p_bit, %ccso_p_ru_chk ], [ %cc_p_bit, %ccso_o_loop ]
  %cc_sru_nz = icmp ne i32 %cc_sru_p, 0
  %cc_sru_b  = select i1 %cc_sru_nz, i32 %cc_p_bit, i32 0
  %cc_en_mn  = or i32 %cc_en_m, %cc_en_b
  %cc_sru_mn = or i32 %cc_sru_m, %cc_sru_b
  %ccp_n = add nuw nsw i32 %ccp, 1
  br label %ccso_p_loop

mode_sec:
  %cc_en_fin  = phi i32 [ 0, %ccso_sec ], [ 0, %ccso_bit ], [ 1, %ccso_p_loop ]
  %cc_enm_fin = phi i32 [ 0, %ccso_sec ], [ 0, %ccso_bit ], [ %cc_en_m, %ccso_p_loop ]
  %cc_srum_fin = phi i32 [ 0, %ccso_sec ], [ 0, %ccso_bit ], [ %cc_sru_m, %ccso_p_loop ]
  %cc_b64_l2_0 = icmp ne i32 %sccso_u, 0
  %cc_sb_cl    = call i32 @llvm.smin.i32(i32 %sbsi, i32 1)
  %cc_sb_eff   = select i1 %is_inter_fin, i32 %sbsi, i32 %cc_sb_cl
  %cc_b64_l2   = select i1 %cc_b64_l2_0, i32 %cc_sb_eff, i32 2
  %cc_pk_sru   = shl i32 %cc_srum_fin, 3
  %cc_pk_b64   = shl i32 %cc_b64_l2, 6
  %cc_pk_en    = shl i32 %cc_en_fin, 8
  %cc_pk0      = or i32 %cc_enm_fin, %cc_pk_sru
  %cc_pk1      = or i32 %cc_pk0, %cc_pk_b64
  %cc_pk_fin   = or i32 %cc_pk1, %cc_pk_en

  ; 10. txfm_mode (1 bit: 1->2 SWITCHABLE, 0->1 LARGEST),
  ;     if INTER: reference_mode(1) + skip_mode_flag(1 if num_same_ref_compound > 0),
  ;     reduced_txtp_set (2 bits)
  %tx_b = call i32 @av2_br_read_bit(ptr %br)
  %tx_mode = add i32 1, %tx_b
  br i1 %is_inter_fin, label %r_inter_refmode, label %r_rtx_bits

r_inter_refmode:
  %ref_mode_b = call i32 @av2_br_read_bit(ptr %br) ; SINGLE_REFERENCE(0) vs REFERENCE_MODE_SELECT(1)
  %_skm_f = call i32 @av2_br_read_bit(ptr %br)    ; skip_mode_flag (always present on INTER frames)
  %mb_bawp_en = icmp ne i32 %s_bawp, 0
  br i1 %mb_bawp_en, label %r_mb_bawp, label %r_mb_warp_chk
r_mb_bawp:
  %_mb_bawp = call i32 @av2_br_read_bit(ptr %br)
  br label %r_mb_warp_chk
r_mb_warp_chk:
  %mb_bawp_f = phi i32 [ 0, %r_inter_refmode ], [ %_mb_bawp, %r_mb_bawp ]
  %mb_wm_b   = and i32 %fmm_fin, 8
  %mb_wm_en  = icmp ne i32 %mb_wm_b, 0
  br i1 %mb_wm_en, label %r_mb_warp, label %r_rtx_bits_inter
r_mb_warp:
  %_mb_warp = call i32 @av2_br_read_bit(ptr %br)
  br label %r_rtx_bits_inter
r_rtx_bits_inter:
  %mb_warp_f = phi i32 [ 0, %r_mb_warp_chk ], [ %_mb_warp, %r_mb_warp ]
  br label %r_rtx_bits

r_rtx_bits:
  %ref_mode_fin = phi i32 [ 0, %mode_sec ], [ %ref_mode_b, %r_rtx_bits_inter ]
  %skm_fin      = phi i32 [ 0, %mode_sec ], [ %_skm_f, %r_rtx_bits_inter ]
  %bawp_fin     = phi i32 [ 0, %mode_sec ], [ %mb_bawp_f, %r_rtx_bits_inter ]
  %warp_fin     = phi i32 [ 0, %mode_sec ], [ %mb_warp_f, %r_rtx_bits_inter ]
  %rtx64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %rtx = trunc i64 %rtx64 to i32

  ; Normative AV2 Global Motion (dav2d/src/obu.c:2116-2182)
  %has_gmv_p = icmp ne ptr %gmv_out, null
  br i1 %has_gmv_p, label %gm_init_lp, label %gm_chk
gm_init_lp:
  %gmi = phi i32 [ 0, %r_rtx_bits ], [ %gmin, %gm_init_lp ]
  %gmi64 = zext i32 %gmi to i64
  %pgt0  = getelementptr inbounds i32, ptr %gmv_out, i64 %gmi64
  store i32 0, ptr %pgt0, align 4
  %gmo0  = mul i32 %gmi, 6
  %gmo   = add i32 %gmo0, 7
  %gmo64 = zext i32 %gmo to i64
  %pm0   = getelementptr inbounds i32, ptr %gmv_out, i64 %gmo64
  %pm1   = getelementptr inbounds i32, ptr %pm0, i64 1
  %pm2   = getelementptr inbounds i32, ptr %pm0, i64 2
  %pm3   = getelementptr inbounds i32, ptr %pm0, i64 3
  %pm4   = getelementptr inbounds i32, ptr %pm0, i64 4
  %pm5   = getelementptr inbounds i32, ptr %pm0, i64 5
  store i32 0,     ptr %pm0, align 4
  store i32 0,     ptr %pm1, align 4
  store i32 65536, ptr %pm2, align 4
  store i32 0,     ptr %pm3, align 4
  store i32 0,     ptr %pm4, align 4
  store i32 65536, ptr %pm5, align 4
  %gmin  = add nuw nsw i32 %gmi, 1
  %gmic  = icmp slt i32 %gmin, 7
  br i1 %gmic, label %gm_init_lp, label %gm_chk

gm_chk:
  %p_s34_gm = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 34
  %s34_gm   = load i32, ptr %p_s34_gm, align 4
  %seq_gm_b = and i32 %s34_gm, 8388608
  %seq_gm   = icmp ne i32 %seq_gm_b, 0
  %rd_gm_ok = and i1 %is_inter_fin, %seq_gm
  br i1 %rd_gm_ok, label %gm_rd_en, label %gm_done
gm_rd_en:
  %gm_en_b  = call i32 @av2_br_read_bit(ptr %br)
  %gm_en    = icmp ne i32 %gm_en_b, 0
  br i1 %gm_en, label %gm_rd_hdr, label %gm_done
gm_rd_hdr:
  %gm_enr   = and i32 %ex_pack_fin, 15
  %gm_uex   = icmp sgt i32 %gm_enr, 0
  %gm_nr    = select i1 %gm_uex, i32 %gm_enr, i32 %imp_nr
  %gm_nrp1  = add i32 %gm_nr, 1
  %_gm_ref  = call i32 @avm_br_read_uniform(ptr %br, i32 %gm_nrp1)
  br label %gm_ref_lp
gm_ref_lp:
  %gri = phi i32 [ 0, %gm_rd_hdr ], [ %grin, %gm_ref_nxt ]
  %gr_dn = icmp sge i32 %gri, %gm_nr
  br i1 %gr_dn, label %gm_done, label %gm_ref_bd
gm_ref_bd:
  %gt_b0 = call i32 @av2_br_read_bit(ptr %br)
  %gt_nz = icmp ne i32 %gt_b0, 0
  br i1 %gt_nz, label %gm_rd_t1, label %gm_ref_nxt
gm_rd_t1:
  %gt_b1 = call i32 @av2_br_read_bit(ptr %br)
  %gt_rz = icmp ne i32 %gt_b1, 0
  %gt_v  = select i1 %gt_rz, i32 2, i32 3
  %s2_u  = call i32 @avm_br_read_subexp_u(ptr %br, i32 511, i32 1023, i32 3)
  %s2_s  = sub i32 %s2_u, 511
  %s2_m  = shl i32 %s2_s, 6
  %gm_m2 = add i32 %s2_m, 65536
  %s3_u  = call i32 @avm_br_read_subexp_u(ptr %br, i32 511, i32 1023, i32 3)
  %s3_s  = sub i32 %s3_u, 511
  %gm_m3 = shl i32 %s3_s, 6
  br i1 %gt_rz, label %gm_rz_fill, label %gm_aff_rd
gm_aff_rd:
  %s4_u  = call i32 @avm_br_read_subexp_u(ptr %br, i32 511, i32 1023, i32 3)
  %s4_s  = sub i32 %s4_u, 511
  %gm_m4a = shl i32 %s4_s, 6
  %s5_u  = call i32 @avm_br_read_subexp_u(ptr %br, i32 511, i32 1023, i32 3)
  %s5_s  = sub i32 %s5_u, 511
  %s5_m  = shl i32 %s5_s, 6
  %gm_m5a = add i32 %s5_m, 65536
  br label %gm_rd_tx
gm_rz_fill:
  %gm_m4r = sub i32 0, %gm_m3
  br label %gm_rd_tx
gm_rd_tx:
  %gm_m4 = phi i32 [ %gm_m4a, %gm_aff_rd ], [ %gm_m4r, %gm_rz_fill ]
  %gm_m5 = phi i32 [ %gm_m5a, %gm_aff_rd ], [ %gm_m2,  %gm_rz_fill ]
  %s0_u  = call i32 @avm_br_read_subexp_u(ptr %br, i32 16383, i32 32767, i32 3)
  %s0_s  = sub i32 %s0_u, 16383
  %gm_m0 = shl i32 %s0_s, 13
  %s1_u  = call i32 @avm_br_read_subexp_u(ptr %br, i32 16383, i32 32767, i32 3)
  %s1_s  = sub i32 %s1_u, 16383
  %gm_m1 = shl i32 %s1_s, 13
  br i1 %has_gmv_p, label %gm_store, label %gm_ref_nxt
gm_store:
  %gri64 = zext i32 %gri to i64
  %pgts  = getelementptr inbounds i32, ptr %gmv_out, i64 %gri64
  store i32 %gt_v, ptr %pgts, align 4
  %gso0  = mul i32 %gri, 6
  %gso   = add i32 %gso0, 7
  %gso64 = zext i32 %gso to i64
  %pms0  = getelementptr inbounds i32, ptr %gmv_out, i64 %gso64
  %pms1  = getelementptr inbounds i32, ptr %pms0, i64 1
  %pms2  = getelementptr inbounds i32, ptr %pms0, i64 2
  %pms3  = getelementptr inbounds i32, ptr %pms0, i64 3
  %pms4  = getelementptr inbounds i32, ptr %pms0, i64 4
  %pms5  = getelementptr inbounds i32, ptr %pms0, i64 5
  store i32 %gm_m0, ptr %pms0, align 4
  store i32 %gm_m1, ptr %pms1, align 4
  store i32 %gm_m2, ptr %pms2, align 4
  store i32 %gm_m3, ptr %pms3, align 4
  store i32 %gm_m4, ptr %pms4, align 4
  store i32 %gm_m5, ptr %pms5, align 4
  br label %gm_ref_nxt
gm_ref_nxt:
  %grin = add nuw nsw i32 %gri, 1
  br label %gm_ref_lp
gm_done:

  ; AV2 parse_tile_hdr (dav2d obu.c:2528): if n_tiles > 1, read 1-bit have_tile_pos before byte_align!
  %l2_or = or i32 %l2c_fin, %l2r_fin
  %has_mt_th = icmp ne i32 %l2_or, 0
  br i1 %has_mt_th, label %rd_th_pos, label %post_th_pos
rd_th_pos:
  %_thp = call i32 @av2_br_read_bit(ptr %br)
  br label %post_th_pos
post_th_pos:
  %b1 = load i64, ptr %p_pos, align 8
  %db64 = sub i64 %b1, %b0
  %hdr_bits = trunc i64 %db64 to i32

  ; Byte-align directly to Tile 0 MSAC payload start!
  call void @av2_br_byte_align(ptr %br)
  %b2 = load i64, ptr %p_pos, align 8
  %t_bits = sub i64 %b2, %b0
  %t_off64 = lshr i64 %t_bits, 3
  %t_off = trunc i64 %t_off64 to i32

  ; Store Frame Header fields
  %f0  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 0
  %f1  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 1
  %f2  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 2
  %f3  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 3
  %f4  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 4
  %f5  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 5
  %f6  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 6
  %f7  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 7
  %f8  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 8
  %f9  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 9
  %f10 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 10
  %f12 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 12
  %f13 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 13
  %f14 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 14
  %f15 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 15
  %f16 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 16
  %f17 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 17
  %f18 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 18
  %f19 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 19
  %f20 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 20
  %f21 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 21
  %f22 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 22
  %f23 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 23
  %f24 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 24
  %f25 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 25
  %f26 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 26
  %f27 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 27
  %f28 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 28
  %f29 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 29
  %f30 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 30
  %f31 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 31
  %f32 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 32

  store i32 %first_tile, ptr %f0, align 4
  store i32 %mfh_id, ptr %f1, align 4
  store i32 %sh_id, ptr %f2, align 4
  %is_sw_fin = icmp eq i32 %obu_type, 10
  %ft_val0 = zext i1 %is_inter_fin to i32
  %ft_val  = select i1 %is_sw_fin, i32 3, i32 %ft_val0
  store i32 %ft_val, ptr %f3, align 4 ; 0=KEY, 1=INTER, 3=SWITCH
  ; Pack inter metadata into fh[11]: rff(0..7) | prf(8..10) | cfc(11) | mvp(12..14) | sig_prf(15) | ifilt(16..18) | show_imm(19) | oh(20..31)
  %f11 = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 11
  %pk_prf = shl i32 %prf_fin, 8
  %pk_cfc = shl i32 %cfc_fin, 11
  %pk_mvp = shl i32 %fr_mvp_fin, 12
  %pk_sp  = shl i32 %sig_prf_fin, 15
  %pk_if  = shl i32 %ifilt_fin, 16
  %pk_imm = shl i32 %imm_fin, 19
  %pk_oh  = shl i32 %oh_fin, 20
  %pk1 = or i32 %rff_fin, %pk_prf
  %pk2 = or i32 %pk1, %pk_cfc
  %pk3 = or i32 %pk2, %pk_mvp
  %pk3b = or i32 %pk3, %pk_sp
  %pk4 = or i32 %pk3b, %pk_if
  %pk4b = or i32 %pk4, %pk_imm
  %pk5 = or i32 %pk4b, %pk_oh
  store i32 %pk5, ptr %f11, align 4
  store i32 %mw, ptr %f4, align 4
  store i32 %mh, ptr %f5, align 4
  store i32 %allow_sct, ptr %f6, align 4
  store i32 %ibc_pk_fin, ptr %f7, align 4
  store i32 %dis_cdf, ptr %f8, align 4
  %tc_cnt = shl i32 1, %l2c_fin
  %tr_cnt = shl i32 1, %l2r_fin
  %l2c_sh = shl i32 %l2c_fin, 16
  %f9_pk  = or i32 %tc_cnt, %l2c_sh
  %l2r_sh = shl i32 %l2r_fin, 16
  %tsb_sh = shl i32 %tsb_fin, 24
  %f10_0  = or i32 %tr_cnt, %l2r_sh
  %f10_pk = or i32 %f10_0, %tsb_sh
  store i32 %f9_pk, ptr %f9, align 4
  store i32 %f10_pk, ptr %f10, align 4
  store i32 %yac, ptr %f12, align 4
  store i32 %seg_en, ptr %f13, align 4
  store i32 %qm_pk, ptr %f14, align 4
  store i32 %dq_present, ptr %f15, align 4
  store i32 %fh_tcq_pk, ptr %f16, align 4
  store i32 %dby0, ptr %f17, align 4
  store i32 %dby1, ptr %f18, align 4
  %dqu_sh = shl i32 %dqu, 16
  %dbu_pk = or i32 %dbu, %dqu_sh
  %dqv_sh = shl i32 %dqv, 16
  %dbv_pk = or i32 %dbv, %dqv_sh
  store i32 %dbu_pk, ptr %f19, align 4
  store i32 %dbv_pk, ptr %f20, align 4
  store i32 %dqy0, ptr %f21, align 4
  store i32 %dqy1, ptr %f22, align 4
  store i32 %cdef_en_f, ptr %f23, align 4
  store i32 %cdef_damp_f, ptr %f24, align 4
  %urfmv_sh = shl i32 %urfmv_fin, 24
  %opfl_fsh = shl i32 %opfl_fin, 25
  %bawp_fsh = shl i32 %bawp_fin, 27
  %warp_fsh = shl i32 %warp_fin, 28
  %f25_pk0  = or i32 %cdef_nstr_f, %urfmv_sh
  %f25_pk1  = or i32 %f25_pk0, %opfl_fsh
  %f25_pk2  = or i32 %f25_pk1, %bawp_fsh
  %f25_pk   = or i32 %f25_pk2, %warp_fsh
  store i32 %f25_pk, ptr %f25, align 4
  %ry_ff_sh = shl i32 %rst_yff_f, 4
  %ry_us_sh = shl i32 %rst_uy_fin, 8
  %ry_nz_sh = shl i32 %rst_ynz_f, 12
  %ry_cl_sh = shl i32 %rst_ycls_f, 16
  %ry_pk0   = or i32 %rst_ty_f, %ry_ff_sh
  %ry_pk1   = or i32 %ry_pk0, %ry_us_sh
  %ry_pk2   = or i32 %ry_pk1, %ry_nz_sh
  %ry_pk    = or i32 %ry_pk2, %ry_cl_sh
  store i32 %ry_pk, ptr %f26, align 4
  %ru_ff_sh = shl i32 %rst_uff_f, 4
  %ru_us_sh = shl i32 %rst_uuv_fin, 8
  %ru_nz_sh = shl i32 %rst_unz_f, 12
  %ru_pk0   = or i32 %rst_tu_f, %ru_ff_sh
  %ru_pk1   = or i32 %ru_pk0, %ru_us_sh
  %ru_pk    = or i32 %ru_pk1, %ru_nz_sh
  store i32 %ru_pk, ptr %f27, align 4
  %rv_ff_sh = shl i32 %rst_vff_f, 4
  %rv_nz_sh = shl i32 %rst_vnz_f, 12
  %rv_pk0   = or i32 %rst_tv_f, %rv_ff_sh
  %rv_pk1   = or i32 %rv_pk0, %ru_us_sh
  %rv_pk    = or i32 %rv_pk1, %rv_nz_sh
  store i32 %rv_pk, ptr %f28, align 4
  %rm_sh = shl i32 %ref_mode_fin, 8
  %skm_sh = shl i32 %skm_fin, 9
  %fmm_sh = shl i32 %fmm_fin, 16
  %tx_rm0 = or i32 %tx_mode, %rm_sh
  %tx_rm1 = or i32 %tx_rm0, %skm_sh
  %tx_rm_pk = or i32 %tx_rm1, %fmm_sh
  store i32 %tx_rm_pk, ptr %f29, align 4
  %fh30_tfm = shl i32 %tip_fm_fin, 8
  %fh30_thf = shl i32 %tip_hf_fin, 9
  %fh30_wtd = shl i32 %tip_wtd_fin, 10
  %fh30_tms = shl i32 %tms_fin, 14
  %fh30_0 = or i32 %rtx, %fh30_tfm
  %fh30_1 = or i32 %fh30_0, %fh30_thf
  %fh30_2 = or i32 %fh30_1, %fh30_wtd
  %fh30_pk = or i32 %fh30_2, %fh30_tms
  store i32 %fh30_pk, ptr %f30, align 4
  store i32 %hdr_bits, ptr %f31, align 4
  store i32 %t_off, ptr %f32, align 4
  %f33 = getelementptr inbounds i32, ptr %fh, i64 33
  store i32 %ex_pack_fin, ptr %f33, align 4
  %f34 = getelementptr inbounds i32, ptr %fh, i64 34
  store i32 %shimp_fin, ptr %f34, align 4
  %f35 = getelementptr inbounds i32, ptr %fh, i64 35
  store i32 %cc_pk_fin, ptr %f35, align 4
  %f36 = getelementptr inbounds i32, ptr %fh, i64 36
  store i32 %gdf_pk_fin, ptr %f36, align 4
  %f37_md = getelementptr inbounds i32, ptr %fh, i64 37
  store i32 %fr_mdrl_v, ptr %f37_md, align 4
  %f39_sp = getelementptr inbounds i32, ptr %fh, i64 39
  store i32 %db_sub_pu_f, ptr %f39_sp, align 4
  ret i32 0
}

; =============================================================================
; Exact AV2 calc_uniform_tiles (matches dav2d/src/obu.c:104-126)
; Writes start_sb[0..n] (with start_sb[n] = ssb) and returns n (number of tiles).
; =============================================================================
define i32 @avm_v15_calc_uniform_tiles(i32 %sz, i32 %sb_log2, i32 %log2_n, ptr %starts_out) {
entry:
  %sz7 = add i32 %sz, 7
  %fsb0 = ashr i32 %sz7, %sb_log2
  %fsb_lt1 = icmp slt i32 %fsb0, 1
  %fsb = select i1 %fsb_lt1, i32 1, i32 %fsb0
  %szm1 = sub i32 %sz, 1
  %ssb0 = ashr i32 %szm1, %sb_log2
  %ssb = add i32 %ssb0, 1
  %tsz = ashr i32 %fsb, %log2_n
  %tsz_s = shl i32 %tsz, %log2_n
  %ex0 = sub i32 %fsb, %tsz_s
  %ex_lt0 = icmp slt i32 %ex0, 0
  %ex1 = select i1 %ex_lt0, i32 0, i32 %ex0
  %tsz_z = icmp eq i32 %tsz, 0
  %sf_diff = sub i32 %ssb, %fsb
  %ex_add = select i1 %tsz_z, i32 %sf_diff, i32 0
  %ex_init = add i32 %ex1, %ex_add
  %max_n = shl i32 1, %log2_n
  br label %loop

loop:
  %sb = phi i32 [ 0, %entry ], [ %sb_n, %body ]
  %n  = phi i32 [ 0, %entry ], [ %n_n, %body ]
  %ex = phi i32 [ %ex_init, %entry ], [ %ex_n, %body ]
  %c1 = icmp slt i32 %sb, %ssb
  %c2 = icmp slt i32 %n, %max_n
  %ok = and i1 %c1, %c2
  br i1 %ok, label %body, label %done

body:
  %n64 = sext i32 %n to i64
  %p_st = getelementptr inbounds i32, ptr %starts_out, i64 %n64
  store i32 %sb, ptr %p_st, align 4
  %ex_pos = icmp sgt i32 %ex, 0
  %ex_b = zext i1 %ex_pos to i32
  %step = add i32 %tsz, %ex_b
  %sb_n = add i32 %sb, %step
  %n_n = add i32 %n, 1
  %ex_n = sub i32 %ex, 1
  br label %loop

done:
  %nf64 = sext i32 %n to i64
  %p_end = getelementptr inbounds i32, ptr %starts_out, i64 %nf64
  store i32 %ssb, ptr %p_end, align 4
  ret i32 %n
}
