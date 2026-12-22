; =============================================================================
; Pure LLVM 23 IR: AV2 (AVM v15.0.0) CCSO & GDF Pixel Post-Filters (8-bit)
; Zero-libc, WASM-safe, opaque pointers exclusively.
; =============================================================================

@avm_ccso_pos = private constant [14 x i8] [
  i8 -1, i8 0,
  i8  0, i8 -1,
  i8 -1, i8 -1,
  i8 -1, i8 1,
  i8 -1, i8 -2,
  i8  1, i8 -2,
  i8  0, i8 2
], align 1

@avm_ccso_quant_sz = private constant [16 x i16] [
  i16 16, i16 8,   i16 32,  i16 0,
  i16 56, i16 40,  i16 64,  i16 128,
  i16 48, i16 24,  i16 96,  i16 192,
  i16 80, i16 112, i16 160, i16 256
], align 2

@avm_ccso_offset = private constant [32 x i8] [
  i8 0, i8 1, i8 -1, i8 3,  i8 -3,  i8 7,   i8 -7,  i8 -10,
  i8 0, i8 2, i8 -2, i8 6,  i8 -6,  i8 14,  i8 -14, i8 -20,
  i8 0, i8 3, i8 -3, i8 9,  i8 -9,  i8 21,  i8 -21, i8 -30,
  i8 0, i8 4, i8 -4, i8 12, i8 -12, i8 28,  i8 -28, i8 -40
], align 1

@avm_gdf_grad_offs = private constant [8 x i8] [
  i8  1, i8 0,
  i8  0, i8 1,
  i8  1, i8 1,
  i8 -1, i8 1
], align 1

declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.smin.i32(i32, i32)
declare i32 @llvm.abs.i32(i32, i1)
declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)

@avm_v15_qstep_8bit = external constant [256 x i32]
@avm_pc_wiener_filters = external constant [3328 x i8]
@avm_pretrained_wiener_class = external constant [16384 x i8]
@avm_pc_wiener_config = external constant [24 x i8]
@avm_pc_wiener_normalizer = external constant [3 x i16]
@avm_wiener_lut_to_class = external constant [4096 x i8]
@avm_wiener_user_sub_classify = external constant [7168 x i8]
@avm_ns_wiener_cfg_y = external constant [32 x i8]

@avm_pc_wiener_mode_weights = private constant [12 x i16] [
  i16 -527,  i16 15325,  i16 321,
  i16 26436, i16 -17705, i16 17905,
  i16 366,   i16 -147,   i16 -194,
  i16 202,   i16 -267,   i16 -179
], align 2

@avm_pc_wiener_mode_offsets = private constant [4 x i16] [
  i16 -547, i16 -21565, i16 -573, i16 -680
], align 2

; -----------------------------------------------------------------------------
; CCSO 8-bit frame filter (4:2:0)
; Reads pre-CDEF/pre-CCSO luma (%y_pre), modifies %y_dst/%u_dst/%v_dst in-place.
; ccso_params: [3 x [80 x i8]]
;   [0]=enabled, [4]=bo_only, [5]=scale_idx, [6]=quant_idx,
;   [7]=ext_filter_support, [8]=edge_clf, [9]=max_band_log2, [16..79]=filter_off
; ccso_map: [3 x [4096 x i8]], 1 byte per 64x64 unit (or null -> all enabled)
; -----------------------------------------------------------------------------
define void @avm_v15_ccso_frame_8bit(ptr %y_pre, ptr %y_dst, ptr %u_dst, ptr %v_dst,
                                     i32 %y_stride, i32 %uv_stride, i32 %w, i32 %h,
                                     ptr %ccso_params, ptr %ccso_map, i32 %sb64_stride,
                                     i32 %en_mask) {
entry:
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  %yst64 = sext i32 %y_stride to i64
  %uvst64 = sext i32 %uv_stride to i64
  br label %pl_lp

pl_lp:
  %pl = phi i32 [ 0, %entry ], [ %pl_n, %pl_next ]
  %pl_done = icmp sge i32 %pl, 3
  br i1 %pl_done, label %ret_ccso, label %pl_chk

pl_chk:
  %pbit = shl i32 1, %pl
  %pm = and i32 %en_mask, %pbit
  %p_on = icmp ne i32 %pm, 0
  br i1 %p_on, label %pl_setup, label %pl_next

pl_setup:
  %pl64 = zext i32 %pl to i64
  %p_off = mul i64 %pl64, 80
  %ppar = getelementptr inbounds i8, ptr %ccso_params, i64 %p_off
  %en_p8 = load i8, ptr %ppar, align 1
  %en_p = icmp ne i8 %en_p8, 0
  br i1 %en_p, label %pl_load, label %pl_next

pl_load:
  %p_bo   = getelementptr inbounds i8, ptr %ppar, i64 4
  %p_si   = getelementptr inbounds i8, ptr %ppar, i64 5
  %p_qi   = getelementptr inbounds i8, ptr %ppar, i64 6
  %p_efs  = getelementptr inbounds i8, ptr %ppar, i64 7
  %p_eclf = getelementptr inbounds i8, ptr %ppar, i64 8
  %p_mbl  = getelementptr inbounds i8, ptr %ppar, i64 9
  %foff_ptr = getelementptr inbounds i8, ptr %ppar, i64 16

  %bo8   = load i8, ptr %p_bo, align 1
  %si8   = load i8, ptr %p_si, align 1
  %qi8   = load i8, ptr %p_qi, align 1
  %efs8  = load i8, ptr %p_efs, align 1
  %eclf8 = load i8, ptr %p_eclf, align 1
  %mbl8  = load i8, ptr %p_mbl, align 1

  %bo   = zext i8 %bo8 to i32
  %si   = zext i8 %si8 to i32
  %qi   = zext i8 %qi8 to i32
  %efs  = zext i8 %efs8 to i32
  %eclf = zext i8 %eclf8 to i32
  %mbl  = zext i8 %mbl8 to i32

  %is_bo = icmp ne i32 %bo, 0
  %bshift = sub i32 8, %mbl
  %si4 = shl i32 %si, 2
  %sq_idx = add i32 %si4, %qi
  %sq_i64 = zext i32 %sq_idx to i64
  %p_qsz = getelementptr inbounds [16 x i16], ptr @avm_ccso_quant_sz, i64 0, i64 %sq_i64
  %qsz16 = load i16, ptr %p_qsz, align 2
  %qstep = zext i16 %qsz16 to i32
  %nqstep = sub i32 0, %qstep
  %eclf_z = icmp eq i32 %eclf, 0

  %efs2 = shl i32 %efs, 1
  %efs_i0 = zext i32 %efs2 to i64
  %efs_i1 = add i64 %efs_i0, 1
  %p_dy = getelementptr inbounds [14 x i8], ptr @avm_ccso_pos, i64 0, i64 %efs_i0
  %p_dx = getelementptr inbounds [14 x i8], ptr @avm_ccso_pos, i64 0, i64 %efs_i1
  %dy8 = load i8, ptr %p_dy, align 1
  %dx8 = load i8, ptr %p_dx, align 1
  %dy = sext i8 %dy8 to i32
  %dx = sext i8 %dx8 to i32

  %si8_off = shl i32 %si, 3
  %is_y = icmp eq i32 %pl, 0
  %is_u = icmp eq i32 %pl, 1
  %ss = select i1 %is_y, i32 0, i32 1
  %w1 = add i32 %w, 1
  %h1 = add i32 %h, 1
  %w_uv = ashr i32 %w1, 1
  %h_uv = ashr i32 %h1, 1
  %pl_w = select i1 %is_y, i32 %w, i32 %w_uv
  %pl_h = select i1 %is_y, i32 %h, i32 %h_uv
  %dst_uv = select i1 %is_u, ptr %u_dst, ptr %v_dst
  %dst_p  = select i1 %is_y, ptr %y_dst, ptr %dst_uv
  %dst_st = select i1 %is_y, i64 %yst64, i64 %uvst64
  %map_off = mul i64 %pl64, 4096
  %has_map = icmp ne ptr %ccso_map, null
  %pmap = getelementptr inbounds i8, ptr %ccso_map, i64 %map_off
  br label %y_lp

y_lp:
  %y = phi i32 [ 0, %pl_load ], [ %y_n, %y_next ]
  %y_done = icmp sge i32 %y, %pl_h
  br i1 %y_done, label %pl_next, label %y_body

y_body:
  %ly = shl i32 %y, %ss
  %ly64 = zext i32 %ly to i64
  %y64 = zext i32 %y to i64
  %py_row_off = mul i64 %ly64, %yst64
  %dy_row_off = mul i64 %y64, %dst_st
  %uy = lshr i32 %ly, 6
  %uy_s = mul i32 %uy, %sb64_stride

  %lyp_raw = add i32 %ly, %dy
  %lyp_0 = call i32 @llvm.smax.i32(i32 %lyp_raw, i32 0)
  %lyp = call i32 @llvm.smin.i32(i32 %lyp_0, i32 %hm1)
  %lyp64 = zext i32 %lyp to i64
  %pyp_row_off = mul i64 %lyp64, %yst64

  %lym_raw = sub i32 %ly, %dy
  %lym_0 = call i32 @llvm.smax.i32(i32 %lym_raw, i32 0)
  %lym = call i32 @llvm.smin.i32(i32 %lym_0, i32 %hm1)
  %lym64 = zext i32 %lym to i64
  %pym_row_off = mul i64 %lym64, %yst64
  br label %x_lp

x_lp:
  %x = phi i32 [ 0, %y_body ], [ %x_n, %x_next ]
  %x_done = icmp sge i32 %x, %pl_w
  br i1 %x_done, label %y_next, label %x_chk_map

x_chk_map:
  %lx = shl i32 %x, %ss
  br i1 %has_map, label %do_map, label %x_calc

do_map:
  %ux = lshr i32 %lx, 6
  %uidx = add i32 %uy_s, %ux
  %uidx64 = zext i32 %uidx to i64
  %p_uon = getelementptr inbounds i8, ptr %pmap, i64 %uidx64
  %uon = load i8, ptr %p_uon, align 1
  %is_uon = icmp ne i8 %uon, 0
  br i1 %is_uon, label %x_calc, label %x_next

x_calc:
  %lx64 = zext i32 %lx to i64
  %c_off = add i64 %py_row_off, %lx64
  %p_c = getelementptr inbounds i8, ptr %y_pre, i64 %c_off
  %c8 = load i8, ptr %p_c, align 1
  %c = zext i8 %c8 to i32
  %band = lshr i32 %c, %bshift
  br i1 %is_bo, label %x_apply, label %x_clf

x_clf:
  %lxp_raw = add i32 %lx, %dx
  %lxp_0 = call i32 @llvm.smax.i32(i32 %lxp_raw, i32 0)
  %lxp = call i32 @llvm.smin.i32(i32 %lxp_0, i32 %wm1)
  %lxp64 = zext i32 %lxp to i64
  %p0_off = add i64 %pyp_row_off, %lxp64
  %p_p0 = getelementptr inbounds i8, ptr %y_pre, i64 %p0_off
  %p0_8 = load i8, ptr %p_p0, align 1
  %p0 = zext i8 %p0_8 to i32
  %d0 = sub i32 %p0, %c
  %d0_gt = icmp sgt i32 %d0, %qstep
  %d0_2  = and i1 %d0_gt, %eclf_z
  %d0_lt = icmp slt i32 %d0, %nqstep
  %c0_a  = select i1 %d0_lt, i32 0, i32 1
  %cls0  = select i1 %d0_2, i32 2, i32 %c0_a

  %lxm_raw = sub i32 %lx, %dx
  %lxm_0 = call i32 @llvm.smax.i32(i32 %lxm_raw, i32 0)
  %lxm = call i32 @llvm.smin.i32(i32 %lxm_0, i32 %wm1)
  %lxm64 = zext i32 %lxm to i64
  %p1_off = add i64 %pym_row_off, %lxm64
  %p_p1 = getelementptr inbounds i8, ptr %y_pre, i64 %p1_off
  %p1_8 = load i8, ptr %p_p1, align 1
  %p1 = zext i8 %p1_8 to i32
  %d1 = sub i32 %p1, %c
  %d1_gt = icmp sgt i32 %d1, %qstep
  %d1_2  = and i1 %d1_gt, %eclf_z
  %d1_lt = icmp slt i32 %d1, %nqstep
  %c1_a  = select i1 %d1_lt, i32 0, i32 1
  %cls1  = select i1 %d1_2, i32 2, i32 %c1_a

  %cls0_s = shl i32 %cls0, 5
  %cls1_s = shl i32 %cls1, 3
  %idx0 = or i32 %cls0_s, %cls1_s
  %idx_clf = or i32 %idx0, %band
  br label %x_apply

x_apply:
  %idx = phi i32 [ %band, %x_calc ], [ %idx_clf, %x_clf ]
  %bidx = lshr i32 %idx, 1
  %hidx = and i32 %idx, 1
  %bidx64 = zext i32 %bidx to i64
  %p_fo = getelementptr inbounds i8, ptr %foff_ptr, i64 %bidx64
  %fo8 = load i8, ptr %p_fo, align 1
  %fo32 = zext i8 %fo8 to i32
  %hsh = shl i32 %hidx, 2
  %fo_sh = lshr i32 %fo32, %hsh
  %oidx = and i32 %fo_sh, 7
  %lut_idx = add i32 %si8_off, %oidx
  %lut64 = zext i32 %lut_idx to i64
  %p_ol = getelementptr inbounds [32 x i8], ptr @avm_ccso_offset, i64 0, i64 %lut64
  %del8 = load i8, ptr %p_ol, align 1
  %del = sext i8 %del8 to i32

  %x64 = zext i32 %x to i64
  %dst_off = add i64 %dy_row_off, %x64
  %p_d = getelementptr inbounds i8, ptr %dst_p, i64 %dst_off
  %cur8 = load i8, ptr %p_d, align 1
  %cur = zext i8 %cur8 to i32
  %sum = add i32 %cur, %del
  %cl0 = call i32 @llvm.smax.i32(i32 %sum, i32 0)
  %cl1 = call i32 @llvm.smin.i32(i32 %cl0, i32 255)
  %cl8 = trunc i32 %cl1 to i8
  store i8 %cl8, ptr %p_d, align 1
  br label %x_next

x_next:
  %x_n = add nuw nsw i32 %x, 1
  br label %x_lp

y_next:
  %y_n = add nuw nsw i32 %y, 1
  br label %y_lp

pl_next:
  %pl_n = add nuw nsw i32 %pl, 1
  br label %pl_lp

ret_ccso:
  ret void
}

; -----------------------------------------------------------------------------
; GDF Helpers (8-bit, normalized to 10-bit << 2)
; -----------------------------------------------------------------------------
define internal void @avm_gdf_backup_row_8bit(ptr %dst_mid, ptr %src, i32 %w, i32 %have_l, i32 %have_r) {
entry:
  ; Left 6 pixels (-6..-1)
  %hl = icmp ne i32 %have_l, 0
  %p_s0 = load i8, ptr %src, align 1
  %s0_32 = zext i8 %p_s0 to i32
  %s0_10 = shl i32 %s0_32, 2
  %s0_16 = trunc i32 %s0_10 to i16
  br label %l_lp
l_lp:
  %lx = phi i32 [ -6, %entry ], [ %lxn, %l_nxt ]
  %ldone = icmp sge i32 %lx, 0
  br i1 %ldone, label %m_lp, label %l_bd
l_bd:
  %lx64 = sext i32 %lx to i64
  %pd_l = getelementptr inbounds i16, ptr %dst_mid, i64 %lx64
  br i1 %hl, label %l_rd, label %l_rep
l_rd:
  %ps_l = getelementptr inbounds i8, ptr %src, i64 %lx64
  %v_l8 = load i8, ptr %ps_l, align 1
  %v_l32 = zext i8 %v_l8 to i32
  %v_l10 = shl i32 %v_l32, 2
  %v_l16 = trunc i32 %v_l10 to i16
  store i16 %v_l16, ptr %pd_l, align 2
  br label %l_nxt
l_rep:
  store i16 %s0_16, ptr %pd_l, align 2
  br label %l_nxt
l_nxt:
  %lxn = add nsw i32 %lx, 1
  br label %l_lp

m_lp:
  %mx = phi i32 [ 0, %l_lp ], [ %mxn, %m_bd ]
  %mdone = icmp sge i32 %mx, %w
  br i1 %mdone, label %r_prep, label %m_bd
m_bd:
  %mx64 = zext i32 %mx to i64
  %ps_m = getelementptr inbounds i8, ptr %src, i64 %mx64
  %pd_m = getelementptr inbounds i16, ptr %dst_mid, i64 %mx64
  %v_m8 = load i8, ptr %ps_m, align 1
  %v_m32 = zext i8 %v_m8 to i32
  %v_m10 = shl i32 %v_m32, 2
  %v_m16 = trunc i32 %v_m10 to i16
  store i16 %v_m16, ptr %pd_m, align 2
  %mxn = add nuw nsw i32 %mx, 1
  br label %m_lp

r_prep:
  %hr = icmp ne i32 %have_r, 0
  %wm1 = sub i32 %w, 1
  %wm1_64 = sext i32 %wm1 to i64
  %ps_last = getelementptr inbounds i8, ptr %src, i64 %wm1_64
  %v_last8 = load i8, ptr %ps_last, align 1
  %v_last32 = zext i8 %v_last8 to i32
  %v_last10 = shl i32 %v_last32, 2
  %v_last16 = trunc i32 %v_last10 to i16
  %w6 = add i32 %w, 6
  br label %r_lp
r_lp:
  %rx = phi i32 [ %w, %r_prep ], [ %rxn, %r_nxt ]
  %rdone = icmp sge i32 %rx, %w6
  br i1 %rdone, label %ret_bk, label %r_bd
r_bd:
  %rx64 = sext i32 %rx to i64
  %pd_r = getelementptr inbounds i16, ptr %dst_mid, i64 %rx64
  br i1 %hr, label %r_rd, label %r_rep
r_rd:
  %ps_r = getelementptr inbounds i8, ptr %src, i64 %rx64
  %v_r8 = load i8, ptr %ps_r, align 1
  %v_r32 = zext i8 %v_r8 to i32
  %v_r10 = shl i32 %v_r32, 2
  %v_r16 = trunc i32 %v_r10 to i16
  store i16 %v_r16, ptr %pd_r, align 2
  br label %r_nxt
r_rep:
  store i16 %v_last16, ptr %pd_r, align 2
  br label %r_nxt
r_nxt:
  %rxn = add nsw i32 %rx, 1
  br label %r_lp

ret_bk:
  ret void
}

; compute_gradient_row(uint16_t (*dst)[4], const uint16_t **src, int w)
; src_ptrs is ptr to [4 x ptr] (indices -1, 0, 1, 2 relative to src[0], i.e. ptrs[base - 1 .. base + 2])
; Note: in dav2d: compute_gradient_row(dst, &ptrs[base], w) accesses src[y - 1 - dy] where y in {0,1} and dy in {-1,0,1}!
; So src[-2], src[-1], src[0], src[1], src[2] are accessed!
define internal void @avm_gdf_compute_grad_row(ptr %dst, ptr %src_base, i32 %w) {
entry:
  %tmp = alloca [132 x i16], align 4 ; 33 * 4
  %wp2 = add i32 %w, 2
  br label %x1_lp

x1_lp:
  %x1 = phi i32 [ 0, %entry ], [ %x1n, %x1_next ]
  %x1_done = icmp sge i32 %x1, %wp2
  br i1 %x1_done, label %sum_prep, label %d_lp_init

x1_next:
  %x1n = add nuw nsw i32 %x1, 2
  br label %x1_lp

d_lp_init:
  %x1h = lshr i32 %x1, 1
  %x1h4 = shl i32 %x1h, 2
  br label %d_lp

d_lp:
  %d = phi i32 [ 0, %d_lp_init ], [ %dn, %d_store ]
  %d_done = icmp sge i32 %d, 4
  br i1 %d_done, label %x1_next, label %d_body

d_body:
  %d2 = shl i32 %d, 1
  %d2_0 = zext i32 %d2 to i64
  %d2_1 = add i64 %d2_0, 1
  %p_dy = getelementptr inbounds [8 x i8], ptr @avm_gdf_grad_offs, i64 0, i64 %d2_0
  %p_dx = getelementptr inbounds [8 x i8], ptr @avm_gdf_grad_offs, i64 0, i64 %d2_1
  %dy8 = load i8, ptr %p_dy, align 1
  %dx8 = load i8, ptr %p_dx, align 1
  %dy = sext i8 %dy8 to i32
  %dx = sext i8 %dx8 to i32
  br label %x2_lp

x2_lp:
  %x2 = phi i32 [ 0, %d_body ], [ %x2n, %x2_next ]
  %grad_x2 = phi i32 [ 0, %d_body ], [ %grad_y1, %x2_next ]
  %x2_done = icmp sge i32 %x2, 2
  br i1 %x2_done, label %d_store, label %y_lp_init

x2_next:
  %x2n = add nuw nsw i32 %x2, 1
  br label %x2_lp

y_lp_init:
  %x = add i32 %x1, %x2
  %xm1 = sub i32 %x, 1
  %xa = sub i32 %xm1, %dx
  %xc = add i32 %xm1, %dx
  %xm1_64 = sext i32 %xm1 to i64
  %xa64 = sext i32 %xa to i64
  %xc64 = sext i32 %xc to i64
  br label %y_lp

y_lp:
  %y = phi i32 [ 0, %y_lp_init ], [ %yn, %y_body ]
  %grad_y = phi i32 [ %grad_x2, %y_lp_init ], [ %grad_y_n, %y_body ]
  %y_done = icmp sge i32 %y, 2
  br i1 %y_done, label %x2_next_prep, label %y_body

x2_next_prep:
  %grad_y1 = add i32 %grad_y, 0
  br label %x2_next

y_body:
  %ym1 = sub i32 %y, 1
  %ya = sub i32 %ym1, %dy
  %yc = add i32 %ym1, %dy
  %ya64 = sext i32 %ya to i64
  %ym1_64 = sext i32 %ym1 to i64
  %yc64 = sext i32 %yc to i64

  %p_ra = getelementptr inbounds ptr, ptr %src_base, i64 %ya64
  %p_rb = getelementptr inbounds ptr, ptr %src_base, i64 %ym1_64
  %p_rc = getelementptr inbounds ptr, ptr %src_base, i64 %yc64
  %ra = load ptr, ptr %p_ra, align 8
  %rb = load ptr, ptr %p_rb, align 8
  %rc = load ptr, ptr %p_rc, align 8

  %pa = getelementptr inbounds i16, ptr %ra, i64 %xa64
  %pb = getelementptr inbounds i16, ptr %rb, i64 %xm1_64
  %pc = getelementptr inbounds i16, ptr %rc, i64 %xc64
  %va16 = load i16, ptr %pa, align 2
  %vb16 = load i16, ptr %pb, align 2
  %vc16 = load i16, ptr %pc, align 2
  %va = zext i16 %va16 to i32
  %vb = zext i16 %vb16 to i32
  %vc = zext i16 %vc16 to i32
  %vb2 = shl i32 %vb, 1
  %s0 = sub i32 %vb2, %va
  %s1 = sub i32 %s0, %vc
  %ab = call i32 @llvm.abs.i32(i32 %s1, i1 false)
  %grad_y_n = add i32 %grad_y, %ab
  %yn = add nuw nsw i32 %y, 1
  br label %y_lp

d_store:
  %t_idx = add i32 %x1h4, %d
  %t_idx64 = zext i32 %t_idx to i64
  %p_t = getelementptr inbounds [132 x i16], ptr %tmp, i64 0, i64 %t_idx64
  %g16 = trunc i32 %grad_x2 to i16
  store i16 %g16, ptr %p_t, align 2
  %dn = add nuw nsw i32 %d, 1
  br label %d_lp

sum_prep:
  %wh = lshr i32 %w, 1
  br label %sx_lp

sx_lp:
  %sx = phi i32 [ 0, %sum_prep ], [ %sxn, %sx_next ]
  %sx_done = icmp sge i32 %sx, %wh
  br i1 %sx_done, label %ret_cg, label %sd_lp_init

sx_next:
  %sxn = add nuw nsw i32 %sx, 1
  br label %sx_lp

sd_lp_init:
  %sx4 = shl i32 %sx, 2
  br label %sd_lp

sd_lp:
  %sd = phi i32 [ 0, %sd_lp_init ], [ %sdn, %sd_body ]
  %sd_done = icmp sge i32 %sd, 4
  br i1 %sd_done, label %sx_next, label %sd_body

sd_body:
  %i0 = add i32 %sx4, %sd
  %i1 = add i32 %i0, 4
  %i0_64 = zext i32 %i0 to i64
  %i1_64 = zext i32 %i1 to i64
  %p_t0 = getelementptr inbounds [132 x i16], ptr %tmp, i64 0, i64 %i0_64
  %p_t1 = getelementptr inbounds [132 x i16], ptr %tmp, i64 0, i64 %i1_64
  %v0 = load i16, ptr %p_t0, align 2
  %v1 = load i16, ptr %p_t1, align 2
  %sum = add i16 %v0, %v1
  %p_d = getelementptr inbounds i16, ptr %dst, i64 %i0_64
  store i16 %sum, ptr %p_d, align 2
  %sdn = add nuw nsw i32 %sd, 1
  br label %sd_lp

ret_cg:
  ret void
}

define internal i32 @avm_gdf_sum(i32 %a, i32 %b, i32 %alpha, i32 %m) alwaysinline {
entry:
  %nalpha = sub i32 0, %alpha
  %am = sub i32 %a, %m
  %bm = sub i32 %b, %m
  %a0 = call i32 @llvm.smax.i32(i32 %am, i32 %nalpha)
  %a1 = call i32 @llvm.smin.i32(i32 %a0, i32 %alpha)
  %b0 = call i32 @llvm.smax.i32(i32 %bm, i32 %nalpha)
  %b1 = call i32 @llvm.smin.i32(i32 %b0, i32 %alpha)
  %s = add i32 %a1, %b1
  %s0 = call i32 @llvm.smax.i32(i32 %s, i32 -512)
  %s1 = call i32 @llvm.smin.i32(i32 %s0, i32 511)
  ret i32 %s1
}

; gdf_prep_c for one <=64x64 unit
define internal void @avm_gdf_prep_unit_8bit(ptr %dst_err, ptr %p_in, i32 %stride,
                                             ptr %lpf, ptr %lpf_bot, ptr %params,
                                             i32 %w, i32 %h,
                                             i32 %have_l, i32 %have_r,
                                             i32 %have_t, i32 %have_b) {
entry:
  %grad = alloca [256 x i16], align 4     ; 2 * 32 * 4
  %row_bufs = alloca [1040 x i16], align 4 ; 13 * 80
  %bias_arr = alloca [32 x i32], align 4
  %cls_arr = alloca [32 x i8], align 1
  %bak_rows = alloca [13 x ptr], align 8
  %ptrs = alloca [13 x ptr], align 8
  %idx_vals = alloca [3 x i32], align 4
  %grad_sums = alloca [4 x i32], align 4

  %st64 = sext i32 %stride to i64
  %p_sc16 = load i16, ptr %params, align 2
  %scale = zext i16 %p_sc16 to i32
  %scale2 = shl i32 %scale, 1
  %nscale = sub i32 0, %scale
  %scalem1 = sub i32 %scale, 1

  %p_lut = getelementptr inbounds i8, ptr %params, i64 120

  ; Init bak_rows[0..12]
  br label %init_bak
init_bak:
  %bi = phi i32 [ 0, %entry ], [ %bin, %init_bak_bd ]
  %bdone = icmp sge i32 %bi, 13
  br i1 %bdone, label %init_top, label %init_bak_bd
init_bak_bd:
  %bi80 = mul i32 %bi, 80
  %bi80p6 = add i32 %bi80, 6
  %bi64 = zext i32 %bi to i64
  %off_64 = zext i32 %bi80p6 to i64
  %prb = getelementptr inbounds [1040 x i16], ptr %row_bufs, i64 0, i64 %off_64
  %pbr = getelementptr inbounds [13 x ptr], ptr %bak_rows, i64 0, i64 %bi64
  store ptr %prb, ptr %pbr, align 8
  %bin = add nuw nsw i32 %bi, 1
  br label %init_bak

init_top:
  %p_b6 = getelementptr inbounds [13 x ptr], ptr %bak_rows, i64 0, i64 6
  %b6 = load ptr, ptr %p_b6, align 8
  call void @avm_gdf_backup_row_8bit(ptr %b6, ptr %p_in, i32 %w, i32 %have_l, i32 %have_r)
  %p_p6 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 6
  store ptr %b6, ptr %p_p6, align 8

  %ht = icmp ne i32 %have_t, 0
  br i1 %ht, label %top_lpf, label %top_rep

top_lpf:
  %p_b4 = getelementptr inbounds [13 x ptr], ptr %bak_rows, i64 0, i64 4
  %p_b5 = getelementptr inbounds [13 x ptr], ptr %bak_rows, i64 0, i64 5
  %b4 = load ptr, ptr %p_b4, align 8
  %b5 = load ptr, ptr %p_b5, align 8
  %lpf1 = getelementptr inbounds i8, ptr %lpf, i64 %st64
  call void @avm_gdf_backup_row_8bit(ptr %b4, ptr %lpf, i32 %w, i32 %have_l, i32 %have_r)
  call void @avm_gdf_backup_row_8bit(ptr %b5, ptr %lpf1, i32 %w, i32 %have_l, i32 %have_r)
  br label %top_set_ptrs

top_rep:
  br label %top_set_ptrs

top_set_ptrs:
  %tp4 = phi ptr [ %b4, %top_lpf ], [ %b6, %top_rep ]
  %tp5 = phi ptr [ %b5, %top_lpf ], [ %b6, %top_rep ]
  %pp0 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 0
  %pp1 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 1
  %pp2 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 2
  %pp3 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 3
  %pp4 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 4
  %pp5 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 5
  store ptr %tp4, ptr %pp0, align 8
  store ptr %tp4, ptr %pp1, align 8
  store ptr %tp4, ptr %pp2, align 8
  store ptr %tp4, ptr %pp3, align 8
  store ptr %tp4, ptr %pp4, align 8
  store ptr %tp5, ptr %pp5, align 8
  br label %init_rows15

init_rows15:
  %ry = phi i32 [ 1, %top_set_ptrs ], [ %ryn, %init_rows15_bd ]
  %rdone = icmp sge i32 %ry, 6
  br i1 %rdone, label %init_grad1, label %init_rows15_bd
init_rows15_bd:
  %bidx = add i32 %ry, 6
  %bidx64 = zext i32 %bidx to i64
  %ry64 = zext i32 %ry to i64
  %p_bx = getelementptr inbounds [13 x ptr], ptr %bak_rows, i64 0, i64 %bidx64
  %bxp = load ptr, ptr %p_bx, align 8
  %ry_off = mul i64 %ry64, %st64
  %p_sr = getelementptr inbounds i8, ptr %p_in, i64 %ry_off
  call void @avm_gdf_backup_row_8bit(ptr %bxp, ptr %p_sr, i32 %w, i32 %have_l, i32 %have_r)
  %p_px = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 %bidx64
  store ptr %bxp, ptr %p_px, align 8
  %ryn = add nuw nsw i32 %ry, 1
  br label %init_rows15

init_grad1:
  %p_grad1 = getelementptr inbounds [256 x i16], ptr %grad, i64 0, i64 128
  call void @avm_gdf_compute_grad_row(ptr %p_grad1, ptr %p_p6, i32 %w)
  %wh = lshr i32 %w, 1
  %hb = icmp ne i32 %have_b, 0
  br label %y_lp

y_lp:
  %y = phi i32 [ 0, %init_grad1 ], [ %yn, %y_next ]
  %bak_idx = phi i32 [ 12, %init_grad1 ], [ %bak_idx_n, %y_next ]
  %p_cur = phi ptr [ %p_in, %init_grad1 ], [ %p_cur_n, %y_next ]
  %dst_cur = phi ptr [ %dst_err, %init_grad1 ], [ %dst_cur_n, %y_next ]
  %ydone = icmp sge i32 %y, %h
  br i1 %ydone, label %ret_prep, label %y_bak12

y_bak12:
  %bak64 = zext i32 %bak_idx to i64
  %p_bcur = getelementptr inbounds [13 x ptr], ptr %bak_rows, i64 0, i64 %bak64
  %bcur = load ptr, ptr %p_bcur, align 8
  %p_p12 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 12
  %yp6 = add i32 %y, 6
  %c_in = icmp slt i32 %yp6, %h
  br i1 %c_in, label %y_bak_in, label %y_bak_chk_b

y_bak_in:
  %off6 = mul i64 6, %st64
  %ps6 = getelementptr inbounds i8, ptr %p_cur, i64 %off6
  call void @avm_gdf_backup_row_8bit(ptr %bcur, ptr %ps6, i32 %w, i32 %have_l, i32 %have_r)
  store ptr %bcur, ptr %p_p12, align 8
  br label %y_bak_done

y_bak_chk_b:
  %yp4 = add i32 %y, 4
  %c_b0 = icmp slt i32 %yp4, %h
  %c_b  = and i1 %c_b0, %hb
  br i1 %c_b, label %y_bak_bot, label %y_bak_rep

y_bak_bot:
  %off_y = sub i32 %yp6, %h
  %off_y64 = zext i32 %off_y to i64
  %off_b = mul i64 %off_y64, %st64
  %ps_bot = getelementptr inbounds i8, ptr %lpf_bot, i64 %off_b
  call void @avm_gdf_backup_row_8bit(ptr %bcur, ptr %ps_bot, i32 %w, i32 %have_l, i32 %have_r)
  store ptr %bcur, ptr %p_p12, align 8
  br label %y_bak_done

y_bak_rep:
  %p_p11 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 11
  %p11 = load ptr, ptr %p_p11, align 8
  store ptr %p11, ptr %p_p12, align 8
  br label %y_bak_done

y_bak_done:
  %bak1 = add nuw nsw i32 %bak_idx, 1
  %bak_wrap = icmp eq i32 %bak1, 13
  %bak_idx_n = select i1 %bak_wrap, i32 0, i32 %bak1
  %y_even0 = and i32 %y, 1
  %y_even = icmp eq i32 %y_even0, 0
  br i1 %y_even, label %do_grad_cls, label %x1_loop_prep

do_grad_cls:
  %gbit0 = and i32 %y, 2
  %gbit = lshr i32 %gbit0, 1
  %goff = mul i32 %gbit, 128
  %goff64 = zext i32 %goff to i64
  %p_gdst = getelementptr inbounds [256 x i16], ptr %grad, i64 0, i64 %goff64
  %p_p8 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 8
  call void @avm_gdf_compute_grad_row(ptr %p_gdst, ptr %p_p8, i32 %w)

  %p_b2 = getelementptr inbounds i16, ptr %params, i64 3
  %b2_16 = load i16, ptr %p_b2, align 2
  %b2_32 = sext i16 %b2_16 to i32
  br label %gx_lp

gx_lp:
  %gx = phi i32 [ 0, %do_grad_cls ], [ %gxn, %gx_store ]
  %gx_done = icmp sge i32 %gx, %wh
  br i1 %gx_done, label %x1_loop_prep, label %gx_d_lp_init

gx_d_lp_init:
  %gx4 = shl i32 %gx, 2
  br label %gx_d_lp

gx_d_lp:
  %gd = phi i32 [ 0, %gx_d_lp_init ], [ %gdn, %gx_d_bd ]
  %gbias = phi i32 [ %b2_32, %gx_d_lp_init ], [ %gbias_n, %gx_d_bd ]
  %gd_done = icmp sge i32 %gd, 4
  br i1 %gd_done, label %gx_store, label %gx_d_bd

gx_d_bd:
  %gd_idx0 = add i32 %gx4, %gd
  %gd_idx1 = add i32 %gd_idx0, 128
  %gi0_64 = zext i32 %gd_idx0 to i64
  %gi1_64 = zext i32 %gd_idx1 to i64
  %pg0 = getelementptr inbounds [256 x i16], ptr %grad, i64 0, i64 %gi0_64
  %pg1 = getelementptr inbounds [256 x i16], ptr %grad, i64 0, i64 %gi1_64
  %gv0 = load i16, ptr %pg0, align 2
  %gv1 = load i16, ptr %pg1, align 2
  %gv0_32 = zext i16 %gv0 to i32
  %gv1_32 = zext i16 %gv1 to i32
  %gsum = add i32 %gv0_32, %gv1_32
  %gd64 = zext i32 %gd to i64
  %p_gs = getelementptr inbounds [4 x i32], ptr %grad_sums, i64 0, i64 %gd64
  store i32 %gsum, ptr %p_gs, align 4

  %gsum_sh = lshr i32 %gsum, 4
  %ga_off = add i64 4, %gd64
  %gw_off = add i64 8, %gd64
  %p_ga = getelementptr inbounds i16, ptr %params, i64 %ga_off
  %p_gw = getelementptr inbounds i16, ptr %params, i64 %gw_off
  %ga16 = load i16, ptr %p_ga, align 2
  %gw16 = load i16, ptr %p_gw, align 2
  %ga32 = zext i16 %ga16 to i32
  %gw32 = sext i16 %gw16 to i32
  %v_cl = call i32 @llvm.smin.i32(i32 %gsum_sh, i32 %ga32)
  %gw_mul = mul i32 %v_cl, %gw32
  %gbias_n = add i32 %gbias, %gw_mul
  %gdn = add nuw nsw i32 %gd, 1
  br label %gx_d_lp

gx_store:
  %gx64 = zext i32 %gx to i64
  %p_ba = getelementptr inbounds [32 x i32], ptr %bias_arr, i64 0, i64 %gx64
  store i32 %gbias, ptr %p_ba, align 4
  %p_gs0 = getelementptr inbounds [4 x i32], ptr %grad_sums, i64 0, i64 0
  %p_gs1 = getelementptr inbounds [4 x i32], ptr %grad_sums, i64 0, i64 1
  %p_gs2 = getelementptr inbounds [4 x i32], ptr %grad_sums, i64 0, i64 2
  %p_gs3 = getelementptr inbounds [4 x i32], ptr %grad_sums, i64 0, i64 3
  %gs0 = load i32, ptr %p_gs0, align 4
  %gs1 = load i32, ptr %p_gs1, align 4
  %gs2 = load i32, ptr %p_gs2, align 4
  %gs3 = load i32, ptr %p_gs3, align 4
  %c01 = icmp sle i32 %gs0, %gs1
  %c23 = icmp sle i32 %gs2, %gs3
  %b01 = zext i1 %c01 to i32
  %b23 = zext i1 %c23 to i32
  %b23s = shl i32 %b23, 1
  %cval = or i32 %b01, %b23s
  %cval8 = trunc i32 %cval to i8
  %p_ca = getelementptr inbounds [32 x i8], ptr %cls_arr, i64 0, i64 %gx64
  store i8 %cval8, ptr %p_ca, align 1
  %gxn = add nuw nsw i32 %gx, 1
  br label %gx_lp

x1_loop_prep:
  %p_b0 = getelementptr inbounds i16, ptr %params, i64 1
  %p_b1 = getelementptr inbounds i16, ptr %params, i64 2
  %b0_16 = load i16, ptr %p_b0, align 2
  %b1_16 = load i16, ptr %p_b1, align 2
  %b0_32 = sext i16 %b0_16 to i32
  %b1_32 = sext i16 %b1_16 to i32
  br label %x1_gdf_lp

x1_gdf_lp:
  %x1g = phi i32 [ 0, %x1_loop_prep ], [ %x1gn, %x1_gdf_next ]
  %x1g_done = icmp sge i32 %x1g, %wh
  br i1 %x1g_done, label %y_shift_ptrs, label %x1_gdf_bd

x1_gdf_next:
  %x1gn = add nuw nsw i32 %x1g, 1
  br label %x1_gdf_lp

x1_gdf_bd:
  %x1g64 = zext i32 %x1g to i64
  %p_fc = getelementptr inbounds [32 x i8], ptr %cls_arr, i64 0, i64 %x1g64
  %fc8 = load i8, ptr %p_fc, align 1
  %fc = zext i8 %fc8 to i32
  %fc_1 = and i32 %fc, 1
  %fc_2 = and i32 %fc, 2
  %sw1 = icmp ne i32 %fc_1, 0
  %sw2 = icmp ne i32 %fc_2, 0
  %p_bx2 = getelementptr inbounds [32 x i32], ptr %bias_arr, i64 0, i64 %x1g64
  %b2_val = load i32, ptr %p_bx2, align 4
  br label %x2_gdf_lp

x2_gdf_lp:
  %x2g = phi i32 [ 0, %x1_gdf_bd ], [ %x2gn, %x2_gdf_next ]
  %x2g_done = icmp sge i32 %x2g, 2
  br i1 %x2g_done, label %x1_gdf_next, label %x2_gdf_bd

x2_gdf_next:
  %x2gn = add nuw nsw i32 %x2g, 1
  br label %x2_gdf_lp

x2_gdf_bd:
  %x1_2 = shl i32 %x1g, 1
  %px = add i32 %x1_2, %x2g
  %px64 = sext i32 %px to i64
  %r6 = load ptr, ptr %p_p6, align 8
  %pm = getelementptr inbounds i16, ptr %r6, i64 %px64
  %m16 = load i16, ptr %pm, align 2
  %m = zext i16 %m16 to i32

  %pi0 = getelementptr inbounds [3 x i32], ptr %idx_vals, i64 0, i64 0
  %pi1 = getelementptr inbounds [3 x i32], ptr %idx_vals, i64 0, i64 1
  %pi2 = getelementptr inbounds [3 x i32], ptr %idx_vals, i64 0, i64 2
  store i32 %b0_32, ptr %pi0, align 4
  store i32 %b1_32, ptr %pi1, align 4
  store i32 %b2_val, ptr %pi2, align 4
  br label %k_lp

k_lp:
  %k = phi i32 [ 0, %x2_gdf_bd ], [ %kn, %k_next ]
  %k_done = icmp sge i32 %k, 6
  br i1 %k_done, label %diag1, label %k_bd

k_next:
  %kn = add nuw nsw i32 %k, 1
  br label %k_lp

k_bd:
  %r_ab = sub i32 5, %k
  %r_be = add i32 7, %k
  %c_lf = sub i32 %px, %k
  %c_lf1 = sub i32 %c_lf, 1
  %c_rg = add i32 %px, %k
  %c_rg1 = add i32 %c_rg, 1

  %r_ab64 = sext i32 %r_ab to i64
  %r_be64 = sext i32 %r_be to i64
  %c_lf64 = sext i32 %c_lf1 to i64
  %c_rg64 = sext i32 %c_rg1 to i64

  %p_rab = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 %r_ab64
  %p_rbe = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 %r_be64
  %rab = load ptr, ptr %p_rab, align 8
  %rbe = load ptr, ptr %p_rbe, align 8

  %p_ab = getelementptr inbounds i16, ptr %rab, i64 %px64
  %p_be = getelementptr inbounds i16, ptr %rbe, i64 %px64
  %p_lf = getelementptr inbounds i16, ptr %r6, i64 %c_lf64
  %p_rg = getelementptr inbounds i16, ptr %r6, i64 %c_rg64

  %v_ab16 = load i16, ptr %p_ab, align 2
  %v_be16 = load i16, ptr %p_be, align 2
  %v_lf16 = load i16, ptr %p_lf, align 2
  %v_rg16 = load i16, ptr %p_rg, align 2

  %v_ab0 = zext i16 %v_ab16 to i32
  %v_be0 = zext i16 %v_be16 to i32
  %v_lf0 = zext i16 %v_lf16 to i32
  %v_rg0 = zext i16 %v_rg16 to i32

  %ab_u = select i1 %sw1, i32 %v_lf0, i32 %v_ab0
  %be_u = select i1 %sw1, i32 %v_rg0, i32 %v_be0
  %lf_u = select i1 %sw1, i32 %v_ab0, i32 %v_lf0
  %rg_u = select i1 %sw1, i32 %v_be0, i32 %v_rg0

  %k2 = shl i32 %k, 1
  %ak0_off = add i32 12, %k2
  %ak1_off = add i32 %ak0_off, 1
  %ak0_64 = zext i32 %ak0_off to i64
  %ak1_64 = zext i32 %ak1_off to i64
  %p_ak0 = getelementptr inbounds i16, ptr %params, i64 %ak0_64
  %p_ak1 = getelementptr inbounds i16, ptr %params, i64 %ak1_64
  %ak0_16 = load i16, ptr %p_ak0, align 2
  %ak1_16 = load i16, ptr %p_ak1, align 2
  %ak0 = zext i16 %ak0_16 to i32
  %ak1 = zext i16 %ak1_16 to i32

  %sum_v = call i32 @avm_gdf_sum(i32 %ab_u, i32 %be_u, i32 %ak0, i32 %m)
  %sum_h = call i32 @avm_gdf_sum(i32 %lf_u, i32 %rg_u, i32 %ak1, i32 %m)

  %k_lt2 = icmp slt i32 %k, 2
  br i1 %k_lt2, label %k_w1, label %k_w2

k_w1:
  %k3 = mul i32 %k, 3
  br label %k_w1_lp
k_w1_lp:
  %wi = phi i32 [ 0, %k_w1 ], [ %win, %k_w1_bd ]
  %wi_done = icmp sge i32 %wi, 3
  br i1 %wi_done, label %k_next, label %k_w1_bd
k_w1_bd:
  %w_idx = add i32 %k3, %wi
  %w_idx2 = shl i32 %w_idx, 1
  %w0_off = add i32 30, %w_idx2
  %w1_off = add i32 %w0_off, 1
  %w0_64 = zext i32 %w0_off to i64
  %w1_64 = zext i32 %w1_off to i64
  %p_w0 = getelementptr inbounds i16, ptr %params, i64 %w0_64
  %p_w1 = getelementptr inbounds i16, ptr %params, i64 %w1_64
  %w0_16 = load i16, ptr %p_w0, align 2
  %w1_16 = load i16, ptr %p_w1, align 2
  %w0_32 = sext i16 %w0_16 to i32
  %w1_32 = sext i16 %w1_16 to i32
  %mv = mul i32 %sum_v, %w0_32
  %mh = mul i32 %sum_h, %w1_32
  %madd = add i32 %mv, %mh
  %wi64 = zext i32 %wi to i64
  %p_iv = getelementptr inbounds [3 x i32], ptr %idx_vals, i64 0, i64 %wi64
  %iv_c = load i32, ptr %p_iv, align 4
  %iv_n = add i32 %iv_c, %madd
  store i32 %iv_n, ptr %p_iv, align 4
  %win = add nuw nsw i32 %wi, 1
  br label %k_w1_lp

k_w2:
  %km2 = sub i32 %k, 2
  %w2_0_off = add i32 44, %km2
  %w2_1_off = add i32 48, %km2
  %w2_0_64 = zext i32 %w2_0_off to i64
  %w2_1_64 = zext i32 %w2_1_off to i64
  %p_w20 = getelementptr inbounds i16, ptr %params, i64 %w2_0_64
  %p_w21 = getelementptr inbounds i16, ptr %params, i64 %w2_1_64
  %w20_16 = load i16, ptr %p_w20, align 2
  %w21_16 = load i16, ptr %p_w21, align 2
  %w20 = sext i16 %w20_16 to i32
  %w21 = sext i16 %w21_16 to i32
  %mw20 = mul i32 %sum_v, %w20
  %mw21 = mul i32 %sum_h, %w21
  %iv0_c = load i32, ptr %pi0, align 4
  %iv1_c = load i32, ptr %pi1, align 4
  %iv0_n = add i32 %iv0_c, %mw20
  %iv1_n = add i32 %iv1_c, %mw21
  store i32 %iv0_n, ptr %pi0, align 4
  store i32 %iv1_n, ptr %pi1, align 4

  %k_eq2 = icmp eq i32 %k, 2
  br i1 %k_eq2, label %k_w2_eq2, label %k_next

k_w2_eq2:
  ; weight1[6][0] at i16 offset 42, weight1[6][1] at i16 offset 43
  %p_w160 = getelementptr inbounds i16, ptr %params, i64 42
  %p_w161 = getelementptr inbounds i16, ptr %params, i64 43
  %w160_16 = load i16, ptr %p_w160, align 2
  %w161_16 = load i16, ptr %p_w161, align 2
  %w160 = sext i16 %w160_16 to i32
  %w161 = sext i16 %w161_16 to i32
  %mw160 = mul i32 %sum_v, %w160
  %mw161 = mul i32 %sum_h, %w161
  %mw16 = add i32 %mw160, %mw161
  %iv2_c = load i32, ptr %pi2, align 4
  %iv2_n = add i32 %iv2_c, %mw16
  store i32 %iv2_n, ptr %pi2, align 4
  br label %k_next

diag1:
  ; { 1, 1 }, { 1, -1 }: ptrs[5], ptrs[7], x-1, x+1
  %p_r5 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 5
  %p_r7 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 7
  %r5 = load ptr, ptr %p_r5, align 8
  %r7 = load ptr, ptr %p_r7, align 8
  %pxm1 = sub i32 %px, 1
  %pxp1 = add i32 %px, 1
  %pxm1_64 = sext i32 %pxm1 to i64
  %pxp1_64 = sext i32 %pxp1 to i64

  %p_tl = getelementptr inbounds i16, ptr %r5, i64 %pxm1_64
  %p_br = getelementptr inbounds i16, ptr %r7, i64 %pxp1_64
  %p_tr = getelementptr inbounds i16, ptr %r5, i64 %pxp1_64
  %p_bl = getelementptr inbounds i16, ptr %r7, i64 %pxm1_64
  %tl16 = load i16, ptr %p_tl, align 2
  %br16 = load i16, ptr %p_br, align 2
  %tr16 = load i16, ptr %p_tr, align 2
  %bl16 = load i16, ptr %p_bl, align 2
  %tl0 = zext i16 %tl16 to i32
  %br0 = zext i16 %br16 to i32
  %tr0 = zext i16 %tr16 to i32
  %bl0 = zext i16 %bl16 to i32

  %tl_u = select i1 %sw2, i32 %tr0, i32 %tl0
  %br_u = select i1 %sw2, i32 %bl0, i32 %br0
  %tr_u = select i1 %sw2, i32 %tl0, i32 %tr0
  %bl_u = select i1 %sw2, i32 %br0, i32 %bl0

  ; alpha[6][0..1] at i16 offsets 24, 25
  %p_a60 = getelementptr inbounds i16, ptr %params, i64 24
  %p_a61 = getelementptr inbounds i16, ptr %params, i64 25
  %a60_16 = load i16, ptr %p_a60, align 2
  %a61_16 = load i16, ptr %p_a61, align 2
  %a60 = zext i16 %a60_16 to i32
  %a61 = zext i16 %a61_16 to i32
  %sum_dr = call i32 @avm_gdf_sum(i32 %tl_u, i32 %br_u, i32 %a60, i32 %m)
  %sum_dl = call i32 @avm_gdf_sum(i32 %tr_u, i32 %bl_u, i32 %a61, i32 %m)

  ; weight3[2][2] at i16 offsets 52..55
  %p_w300 = getelementptr inbounds i16, ptr %params, i64 52
  %p_w301 = getelementptr inbounds i16, ptr %params, i64 53
  %p_w310 = getelementptr inbounds i16, ptr %params, i64 54
  %p_w311 = getelementptr inbounds i16, ptr %params, i64 55
  %w300_16 = load i16, ptr %p_w300, align 2
  %w301_16 = load i16, ptr %p_w301, align 2
  %w310_16 = load i16, ptr %p_w310, align 2
  %w311_16 = load i16, ptr %p_w311, align 2
  %w300_32 = sext i16 %w300_16 to i32
  %w301_32 = sext i16 %w301_16 to i32
  %w310_32 = sext i16 %w310_16 to i32
  %w311_32 = sext i16 %w311_16 to i32

  %d3_0a = mul i32 %sum_dr, %w300_32
  %d3_0b = mul i32 %sum_dl, %w301_32
  %d3_0  = add i32 %d3_0a, %d3_0b
  %d3_1a = mul i32 %sum_dr, %w310_32
  %d3_1b = mul i32 %sum_dl, %w311_32
  %d3_1  = add i32 %d3_1a, %d3_1b

  %iv0_d3 = load i32, ptr %pi0, align 4
  %iv1_d3 = load i32, ptr %pi1, align 4
  %iv0_d3n = add i32 %iv0_d3, %d3_0
  %iv1_d3n = add i32 %iv1_d3, %d3_1
  store i32 %iv0_d3n, ptr %pi0, align 4
  store i32 %iv1_d3n, ptr %pi1, align 4
  br label %diag2

diag2:
  ; { 1, 2 }, { 1, -2 }, { 2, 1 }, { 2, -1 }
  %p_r4 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 4
  %p_r8 = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 8
  %r4 = load ptr, ptr %p_r4, align 8
  %r8 = load ptr, ptr %p_r8, align 8
  %pxm2 = sub i32 %px, 2
  %pxp2 = add i32 %px, 2
  %pxm2_64 = sext i32 %pxm2 to i64
  %pxp2_64 = sext i32 %pxp2 to i64

  %p_ttl = getelementptr inbounds i16, ptr %r4, i64 %pxm1_64
  %p_bbr = getelementptr inbounds i16, ptr %r8, i64 %pxp1_64
  %p_tll = getelementptr inbounds i16, ptr %r5, i64 %pxm2_64
  %p_brr = getelementptr inbounds i16, ptr %r7, i64 %pxp2_64
  %p_ttr = getelementptr inbounds i16, ptr %r4, i64 %pxp1_64
  %p_bbl = getelementptr inbounds i16, ptr %r8, i64 %pxm1_64
  %p_trr = getelementptr inbounds i16, ptr %r5, i64 %pxp2_64
  %p_bll = getelementptr inbounds i16, ptr %r7, i64 %pxm2_64

  %ttl16 = load i16, ptr %p_ttl, align 2
  %bbr16 = load i16, ptr %p_bbr, align 2
  %tll16 = load i16, ptr %p_tll, align 2
  %brr16 = load i16, ptr %p_brr, align 2
  %ttr16 = load i16, ptr %p_ttr, align 2
  %bbl16 = load i16, ptr %p_bbl, align 2
  %trr16 = load i16, ptr %p_trr, align 2
  %bll16 = load i16, ptr %p_bll, align 2

  %ttl0 = zext i16 %ttl16 to i32
  %bbr0 = zext i16 %bbr16 to i32
  %tll0 = zext i16 %tll16 to i32
  %brr0 = zext i16 %brr16 to i32
  %ttr0 = zext i16 %ttr16 to i32
  %bbl0 = zext i16 %bbl16 to i32
  %trr0 = zext i16 %trr16 to i32
  %bll0 = zext i16 %bll16 to i32

  ; SWAP_PAIR_IF_CLS(1, ttl, bbr, tll, brr)
  %ttl1 = select i1 %sw1, i32 %tll0, i32 %ttl0
  %bbr1 = select i1 %sw1, i32 %brr0, i32 %bbr0
  %tll1 = select i1 %sw1, i32 %ttl0, i32 %tll0
  %brr1 = select i1 %sw1, i32 %bbr0, i32 %brr0

  ; SWAP_PAIR_IF_CLS(1, ttr, bbl, trr, bll)
  %ttr1 = select i1 %sw1, i32 %trr0, i32 %ttr0
  %bbl1 = select i1 %sw1, i32 %bll0, i32 %bbl0
  %trr1 = select i1 %sw1, i32 %ttr0, i32 %trr0
  %bll1 = select i1 %sw1, i32 %bbl0, i32 %bll0

  ; SWAP_PAIR_IF_CLS(2, ttl, bbr, ttr, bbl)
  %ttl2 = select i1 %sw2, i32 %ttr1, i32 %ttl1
  %bbr2 = select i1 %sw2, i32 %bbl1, i32 %bbr1
  %ttr2 = select i1 %sw2, i32 %ttl1, i32 %ttr1
  %bbl2 = select i1 %sw2, i32 %bbr1, i32 %bbl1

  ; SWAP_PAIR_IF_CLS(2, tll, brr, trr, bll)
  %tll2 = select i1 %sw2, i32 %trr1, i32 %tll1
  %brr2 = select i1 %sw2, i32 %bll1, i32 %brr1
  %trr2 = select i1 %sw2, i32 %tll1, i32 %trr1
  %bll2 = select i1 %sw2, i32 %brr1, i32 %bll1

  ; alpha[7][0..1] at 26,27; alpha[8][0..1] at 28,29
  %p_a70 = getelementptr inbounds i16, ptr %params, i64 26
  %p_a71 = getelementptr inbounds i16, ptr %params, i64 27
  %p_a80 = getelementptr inbounds i16, ptr %params, i64 28
  %p_a81 = getelementptr inbounds i16, ptr %params, i64 29
  %a70_16 = load i16, ptr %p_a70, align 2
  %a71_16 = load i16, ptr %p_a71, align 2
  %a80_16 = load i16, ptr %p_a80, align 2
  %a81_16 = load i16, ptr %p_a81, align 2
  %a70 = zext i16 %a70_16 to i32
  %a71 = zext i16 %a71_16 to i32
  %a80 = zext i16 %a80_16 to i32
  %a81 = zext i16 %a81_16 to i32

  %sum_ddr = call i32 @avm_gdf_sum(i32 %ttl2, i32 %bbr2, i32 %a70, i32 %m)
  %sum_ddl = call i32 @avm_gdf_sum(i32 %ttr2, i32 %bbl2, i32 %a71, i32 %m)
  %sum_drr = call i32 @avm_gdf_sum(i32 %tll2, i32 %brr2, i32 %a80, i32 %m)
  %sum_dll = call i32 @avm_gdf_sum(i32 %trr2, i32 %bll2, i32 %a81, i32 %m)

  ; weight4[2][2] at i16 offsets 56..59
  %p_w400 = getelementptr inbounds i16, ptr %params, i64 56
  %p_w401 = getelementptr inbounds i16, ptr %params, i64 57
  %p_w410 = getelementptr inbounds i16, ptr %params, i64 58
  %p_w411 = getelementptr inbounds i16, ptr %params, i64 59
  %w400_16 = load i16, ptr %p_w400, align 2
  %w401_16 = load i16, ptr %p_w401, align 2
  %w410_16 = load i16, ptr %p_w410, align 2
  %w411_16 = load i16, ptr %p_w411, align 2
  %w400 = sext i16 %w400_16 to i32
  %w401 = sext i16 %w401_16 to i32
  %w410 = sext i16 %w410_16 to i32
  %w411 = sext i16 %w411_16 to i32

  %d4_0a = mul i32 %sum_ddr, %w400
  %d4_0b = mul i32 %sum_ddl, %w401
  %d4_0  = add i32 %d4_0a, %d4_0b
  %d4_1a = mul i32 %sum_drr, %w410
  %d4_1b = mul i32 %sum_dll, %w411
  %d4_1  = add i32 %d4_1a, %d4_1b

  %iv0_d4 = load i32, ptr %pi0, align 4
  %iv1_d4 = load i32, ptr %pi1, align 4
  %iv0_d4n = add i32 %iv0_d4, %d4_0
  %iv1_d4n = add i32 %iv1_d4, %d4_1
  store i32 %iv0_d4n, ptr %pi0, align 4
  store i32 %iv1_d4n, ptr %pi1, align 4
  br label %lut_lp

lut_lp:
  %li = phi i32 [ 0, %diag2 ], [ %lin, %lut_bd ]
  %full_idx = phi i32 [ 0, %diag2 ], [ %full_idx_n, %lut_bd ]
  %li_done = icmp sge i32 %li, 3
  br i1 %li_done, label %lut_store, label %lut_bd

lut_bd:
  %li64 = zext i32 %li to i64
  %p_ivl = getelementptr inbounds [3 x i32], ptr %idx_vals, i64 0, i64 %li64
  %ivl = load i32, ptr %p_ivl, align 4
  %vs = mul i32 %ivl, %scale
  %vs_abs = call i32 @llvm.abs.i32(i32 %vs, i1 false)
  %vs_rnd = add i32 %vs_abs, 16384
  %vs_mag = ashr i32 %vs_rnd, 15
  %vs_neg = sub i32 0, %vs_mag
  %vs_lt0 = icmp slt i32 %vs, 0
  %vs_sgn = select i1 %vs_lt0, i32 %vs_neg, i32 %vs_mag
  %sub_0 = call i32 @llvm.smax.i32(i32 %vs_sgn, i32 %nscale)
  %sub_1 = call i32 @llvm.smin.i32(i32 %sub_0, i32 %scalem1)
  %sub_idx = add i32 %sub_1, %scale
  %fm = mul i32 %full_idx, %scale2
  %full_idx_n = add i32 %fm, %sub_idx
  %lin = add nuw nsw i32 %li, 1
  br label %lut_lp

lut_store:
  %fidx64 = zext i32 %full_idx to i64
  %p_ev = getelementptr inbounds i8, ptr %p_lut, i64 %fidx64
  %ev8 = load i8, ptr %p_ev, align 1
  %p_de = getelementptr inbounds i8, ptr %dst_cur, i64 %px64
  store i8 %ev8, ptr %p_de, align 1
  br label %x2_gdf_next

y_shift_ptrs:
  br label %sh_lp
sh_lp:
  %si_p = phi i32 [ 0, %y_shift_ptrs ], [ %si_pn, %sh_bd ]
  %sh_done = icmp sge i32 %si_p, 12
  br i1 %sh_done, label %y_next, label %sh_bd
sh_bd:
  %sip64 = zext i32 %si_p to i64
  %sip1_64 = add i64 %sip64, 1
  %p_s_d = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 %sip64
  %p_s_s = getelementptr inbounds [13 x ptr], ptr %ptrs, i64 0, i64 %sip1_64
  %pv_s = load ptr, ptr %p_s_s, align 8
  store ptr %pv_s, ptr %p_s_d, align 8
  %si_pn = add nuw nsw i32 %si_p, 1
  br label %sh_lp

y_next:
  %p_cur_n = getelementptr inbounds i8, ptr %p_cur, i64 %st64
  %dst_cur_n = getelementptr inbounds i8, ptr %dst_cur, i64 64
  %yn = add nuw nsw i32 %y, 1
  br label %y_lp

ret_prep:
  ret void
}

; -----------------------------------------------------------------------------
; GDF 8-bit frame filter (Y plane)
; pre_lr: post-CDEF/CCSO Y plane (read-only)
; lpf_y:  post-deblock / pre-CDEF Y plane (borders at stripe boundaries)
; dst_y:  post-LR Y plane (modified in-place by gdf_add)
; gdf_params: ptr to Dav2dGdfIntraParams or Dav2dGdfInterParams
; gdf_map: [4096 x i8] per-64x64 unit enable (or null -> all enabled)
; -----------------------------------------------------------------------------
define void @avm_v15_gdf_frame_8bit(ptr %pre_lr, ptr %lpf_y, ptr %dst_y,
                                    i32 %stride, i32 %w, i32 %h,
                                    ptr %gdf_params, ptr %gdf_map,
                                    i32 %sb64_stride, i32 %gdf_scale) {
entry:
  %gdf_err = alloca [4096 x i8], align 64
  %st64 = sext i32 %stride to i64
  %has_map = icmp ne ptr %gdf_map, null
  br label %stripe_lp

stripe_lp:
  %y0 = phi i32 [ 0, %entry ], [ %y0_n, %stripe_next ]
  %s_done = icmp sge i32 %y0, %h
  br i1 %s_done, label %ret_gdf, label %stripe_setup

stripe_setup:
  %is_s0 = icmp eq i32 %y0, 0
  %max_sh = select i1 %is_s0, i32 56, i32 64
  %rem_h = sub i32 %h, %y0
  %sh = call i32 @llvm.smin.i32(i32 %max_sh, i32 %rem_h)
  %have_t = select i1 %is_s0, i32 0, i32 1
  %y_end = add i32 %y0, %sh
  %lt_h = icmp slt i32 %y_end, %h
  %have_b = zext i1 %lt_h to i32

  %y_inc8 = add i32 %y0, 8
  %inc_ok = icmp slt i32 %y_inc8, %h
  %y_map = select i1 %inc_ok, i32 %y_inc8, i32 %y0
  %uy = lshr i32 %y_map, 6
  %uy_s = mul i32 %uy, %sb64_stride

  %y0_64 = zext i32 %y0 to i64
  %y0_off = mul i64 %y0_64, %st64
  %ym2 = sub i32 %y0, 2
  %ym2_0 = call i32 @llvm.smax.i32(i32 %ym2, i32 0)
  %ym2_64 = zext i32 %ym2_0 to i64
  %ym2_off = mul i64 %ym2_64, %st64
  %ye64 = zext i32 %y_end to i64
  %ye_off = mul i64 %ye64, %st64
  br label %sbx_lp

sbx_lp:
  %sbx = phi i32 [ 0, %stripe_setup ], [ %sbxn, %sbx_next ]
  %sbx_done = icmp sge i32 %sbx, %sb64_stride
  br i1 %sbx_done, label %stripe_next, label %sbx_chk

sbx_chk:
  br i1 %has_map, label %do_gmap, label %sbx_run

do_gmap:
  %uidx = add i32 %uy_s, %sbx
  %uidx64 = zext i32 %uidx to i64
  %p_gon = getelementptr inbounds i8, ptr %gdf_map, i64 %uidx64
  %gon = load i8, ptr %p_gon, align 1
  %is_gon = icmp ne i8 %gon, 0
  br i1 %is_gon, label %sbx_run, label %sbx_next

sbx_run:
  %x0 = shl i32 %sbx, 6
  %rem_w = sub i32 %w, %x0
  %c_rem = icmp sgt i32 %rem_w, 0
  br i1 %c_rem, label %sbx_prep, label %sbx_next

sbx_prep:
  %uw = call i32 @llvm.smin.i32(i32 64, i32 %rem_w)
  %uw_ev0 = add i32 %uw, 1
  %uw_ev = and i32 %uw_ev0, -2
  %hl0 = icmp sgt i32 %x0, 0
  %have_l = zext i1 %hl0 to i32
  %x_end = add i32 %x0, 64
  %hr0 = icmp slt i32 %x_end, %w
  %have_r = zext i1 %hr0 to i32

  %x0_64 = zext i32 %x0 to i64
  %pre_off = add i64 %y0_off, %x0_64
  %lpf_off = add i64 %ym2_off, %x0_64
  %bot_off = add i64 %ye_off, %x0_64
  %p_pre = getelementptr inbounds i8, ptr %pre_lr, i64 %pre_off
  %p_lpf = getelementptr inbounds i8, ptr %lpf_y, i64 %lpf_off
  %p_bot = getelementptr inbounds i8, ptr %lpf_y, i64 %bot_off
  %p_dst = getelementptr inbounds i8, ptr %dst_y, i64 %pre_off

  call void @avm_gdf_prep_unit_8bit(ptr %gdf_err, ptr %p_pre, i32 %stride, ptr %p_lpf, ptr %p_bot, ptr %gdf_params, i32 %uw_ev, i32 %sh, i32 %have_l, i32 %have_r, i32 %have_t, i32 %have_b)

  ; gdf_add_c(p_dst, stride, gdf_err, uw, sh, gdf_scale)
  br label %ay_lp

ay_lp:
  %ay = phi i32 [ 0, %sbx_prep ], [ %ayn, %ay_next ]
  %ay_done = icmp sge i32 %ay, %sh
  br i1 %ay_done, label %sbx_next, label %ax_lp

ax_lp:
  %ax = phi i32 [ 0, %ay_lp ], [ %axn, %ax_bd ]
  %ax_done = icmp sge i32 %ax, %uw
  br i1 %ax_done, label %ay_next, label %ax_bd

ax_bd:
  %ay64 = zext i32 %ay to i64
  %ax64 = zext i32 %ax to i64
  %e_row = mul i64 %ay64, 64
  %e_off = add i64 %e_row, %ax64
  %p_e = getelementptr inbounds [4096 x i8], ptr %gdf_err, i64 0, i64 %e_off
  %e8 = load i8, ptr %p_e, align 1
  %e32 = sext i8 %e8 to i32
  %diff = mul i32 %e32, %gdf_scale
  %dabs = call i32 @llvm.abs.i32(i32 %diff, i1 false)
  %drnd = add i32 %dabs, 8
  %dmag = ashr i32 %drnd, 4
  %dneg = sub i32 0, %dmag
  %dlt0 = icmp slt i32 %diff, 0
  %delta = select i1 %dlt0, i32 %dneg, i32 %dmag

  %d_row = mul i64 %ay64, %st64
  %d_off = add i64 %d_row, %ax64
  %p_dy = getelementptr inbounds i8, ptr %p_dst, i64 %d_off
  %cur8 = load i8, ptr %p_dy, align 1
  %cur = zext i8 %cur8 to i32
  %nsum = add i32 %cur, %delta
  %cl0 = call i32 @llvm.smax.i32(i32 %nsum, i32 0)
  %cl1 = call i32 @llvm.smin.i32(i32 %cl0, i32 255)
  %cl8 = trunc i32 %cl1 to i8
  store i8 %cl8, ptr %p_dy, align 1
  %axn = add nuw nsw i32 %ax, 1
  br label %ax_lp

ay_next:
  %ayn = add nuw nsw i32 %ay, 1
  br label %ay_lp

sbx_next:
  %sbxn = add nuw nsw i32 %sbx, 1
  br label %sbx_lp

stripe_next:
  %y0_n = add i32 %y0, %sh
  br label %stripe_lp

ret_gdf:
  ret void
}

; =============================================================================
; Normative AV2 PC_WIENER (wiener_multi) Loop Restoration (8-bit Y)
; =============================================================================

define internal i32 @pc_wiener_setup_qval(ptr %err_lut, ptr %offsets, ptr %slopes, i32 %qstep, ptr %out_chg) {
entry:
  %tmp = alloca [37 x i32], align 4
  br label %s0_lp

s0_lp:
  %s0 = phi i32 [ 0, %entry ], [ %s0_n, %s0_next ]
  %init_idx0 = phi i32 [ 0, %entry ], [ %init_idx0_n, %s0_next ]
  %idx0_low  = phi i32 [ 0, %entry ], [ %idx0_low_n, %s0_next ]
  %s0_done = icmp sgt i32 %s0, 36
  br i1 %s0_done, label %s0_end, label %s0_body

s0_body:
  %tskip0 = mul i32 %s0, 7
  %prod0_0 = mul i32 %tskip0, %qstep
  %prod0_1 = add i32 %prod0_0, 128
  %prod0 = ashr i32 %prod0_1, 8
  %ts0_sh = shl i32 %tskip0, 5
  %q0_t0 = mul i32 -527, %ts0_sh
  %q0_t1 = mul i32 15325, %qstep
  %q0_t2 = mul i32 321, %prod0
  %q0_01 = add i32 %q0_t0, %q0_t1
  %q0_raw = add i32 %q0_01, %q0_t2
  %aq0 = call i32 @llvm.abs.i32(i32 %q0_raw, i1 false)
  %aq0_1 = add i32 %aq0, 4096
  %mag0 = ashr i32 %aq0_1, 13
  %nmag0 = sub i32 0, %mag0
  %q0_neg = icmp slt i32 %q0_raw, 0
  %q0_s = select i1 %q0_neg, i32 %nmag0, i32 %mag0
  %q0_o = add i32 -547, %q0_s
  %q0_m = mul i32 255, %q0_o
  %q0_mx = call i32 @llvm.smax.i32(i32 0, i32 %q0_m)
  %q0_a1 = add i32 %q0_mx, 8192
  %q0_sh = ashr i32 %q0_a1, 14
  %q0_mn = call i32 @llvm.smin.i32(i32 %q0_sh, i32 255)
  %q0_fin = lshr i32 %q0_mn, 5
  %is_s0_0 = icmp eq i32 %s0, 0
  br i1 %is_s0_0, label %s0_first, label %s0_chk

s0_first:
  br label %s0_next

s0_chk:
  %chg0 = icmp ne i32 %q0_fin, %init_idx0
  br i1 %chg0, label %s0_found, label %s0_next

s0_found:
  br label %s0_end

s0_next:
  %init_idx0_n = phi i32 [ %q0_fin, %s0_first ], [ %init_idx0, %s0_chk ]
  %idx0_low_n  = phi i32 [ %q0_fin, %s0_first ], [ %idx0_low, %s0_chk ]
  %s0_n = add nuw nsw i32 %s0, 1
  br label %s0_lp

s0_end:
  %idx0_low_fin = phi i32 [ %idx0_low, %s0_lp ], [ %q0_fin, %s0_found ]
  %idx0_chg_fin = phi i32 [ -1, %s0_lp ], [ %s0, %s0_found ]
  store i32 %idx0_chg_fin, ptr %out_chg, align 4
  %lut_off = shl i32 %idx0_low_fin, 9
  br label %i_lp

i_lp:
  %i = phi i32 [ 0, %s0_end ], [ %i_n, %i_next ]
  %i_done = icmp sge i32 %i, 3
  br i1 %i_done, label %ret_off, label %i_body

i_body:
  %ip1 = add i32 %i, 1
  %mw_base = mul i32 %ip1, 3
  %mw_b64 = zext i32 %mw_base to i64
  %p_w0 = getelementptr inbounds [12 x i16], ptr @avm_pc_wiener_mode_weights, i64 0, i64 %mw_b64
  %mw_1 = add i64 %mw_b64, 1
  %mw_2 = add i64 %mw_b64, 2
  %p_w1 = getelementptr inbounds [12 x i16], ptr @avm_pc_wiener_mode_weights, i64 0, i64 %mw_1
  %p_w2 = getelementptr inbounds [12 x i16], ptr @avm_pc_wiener_mode_weights, i64 0, i64 %mw_2
  %w0_16 = load i16, ptr %p_w0, align 2
  %w1_16 = load i16, ptr %p_w1, align 2
  %w2_16 = load i16, ptr %p_w2, align 2
  %w0 = sext i16 %w0_16 to i32
  %w1 = sext i16 %w1_16 to i32
  %w2 = sext i16 %w2_16 to i32
  %ip1_64 = zext i32 %ip1 to i64
  %p_mo = getelementptr inbounds [4 x i16], ptr @avm_pc_wiener_mode_offsets, i64 0, i64 %ip1_64
  %mo_16 = load i16, ptr %p_mo, align 2
  %mo = sext i16 %mo_16 to i32

  %w2_64 = sext i32 %w2 to i64
  %qs64  = sext i32 %qstep to i64
  %sl_p0 = mul i64 7, %w2_64
  %sl_p1 = mul i64 %sl_p0, %qs64
  %sl_sh = ashr i64 %sl_p1, 8
  %sl_sh32 = trunc i64 %sl_sh to i32
  %sl_t0 = mul i32 224, %w0
  %sl_0  = add i32 %sl_t0, %sl_sh32
  %sl_1  = add i32 %sl_0, 4096
  %slope = ashr i32 %sl_1, 13
  %i64   = zext i32 %i to i64
  %p_slp = getelementptr inbounds i32, ptr %slopes, i64 %i64
  store i32 %slope, ptr %p_slp, align 4
  br label %si_lp

si_lp:
  %si = phi i32 [ 0, %i_body ], [ %si_n, %si_body ]
  %si_done = icmp sgt i32 %si, 36
  br i1 %si_done, label %si_end, label %si_body

si_body:
  %tsi = mul i32 %si, 7
  %pr_i0 = mul i32 %tsi, %qstep
  %pr_i1 = add i32 %pr_i0, 128
  %pr_i  = ashr i32 %pr_i1, 8
  %tsi_sh = shl i32 %tsi, 5
  %qi_t0 = mul i32 %w0, %tsi_sh
  %qi_t1 = mul i32 %w1, %qstep
  %qi_t2 = mul i32 %w2, %pr_i
  %qi_01 = add i32 %qi_t0, %qi_t1
  %qi_raw = add i32 %qi_01, %qi_t2
  %aqi = call i32 @llvm.abs.i32(i32 %qi_raw, i1 false)
  %aqi_1 = add i32 %aqi, 4096
  %magi = ashr i32 %aqi_1, 13
  %nmagi = sub i32 0, %magi
  %qi_neg = icmp slt i32 %qi_raw, 0
  %qi_s = select i1 %qi_neg, i32 %nmagi, i32 %magi
  %qi_o = add i32 %mo, %qi_s
  %ss_i = mul i32 %si, %slope
  %tmp_v = sub i32 %qi_o, %ss_i
  %si64 = zext i32 %si to i64
  %p_tmp = getelementptr inbounds [37 x i32], ptr %tmp, i64 0, i64 %si64
  store i32 %tmp_v, ptr %p_tmp, align 4
  %si_n = add nuw nsw i32 %si, 1
  br label %si_lp

si_end:
  %tmp0 = load i32, ptr %tmp, align 4
  %p_off = getelementptr inbounds i32, ptr %offsets, i64 %i64
  store i32 %tmp0, ptr %p_off, align 4
  %el_base = mul i32 %i, 64
  br label %el_lp

el_lp:
  %se = phi i32 [ 0, %si_end ], [ %se_n, %el_body ]
  %se_done = icmp sgt i32 %se, 36
  br i1 %se_done, label %i_next, label %el_body

el_body:
  %se64 = zext i32 %se to i64
  %p_ts = getelementptr inbounds [37 x i32], ptr %tmp, i64 0, i64 %se64
  %ts_v = load i32, ptr %p_ts, align 4
  %el_d = sub i32 %ts_v, %tmp0
  %el_8 = trunc i32 %el_d to i8
  %el_idx = add i32 %el_base, %se
  %el_idx64 = zext i32 %el_idx to i64
  %p_el = getelementptr inbounds i8, ptr %err_lut, i64 %el_idx64
  store i8 %el_8, ptr %p_el, align 1
  %se_n = add nuw nsw i32 %se, 1
  br label %el_lp

i_next:
  %i_n = add nuw nsw i32 %i, 1
  br label %i_lp

ret_off:
  ret i32 %lut_off
}

define internal i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w,
                                        i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode,
                                        i32 %fy_in, i32 %fx_in) {
entry:
  %wm1 = sub i32 %w, 1
  %fx0 = call i32 @llvm.smax.i32(i32 %fx_in, i32 0)
  %fx  = call i32 @llvm.smin.i32(i32 %fx0, i32 %wm1)
  %is_top = icmp slt i32 %fy_in, %ys
  br i1 %is_top, label %do_top, label %chk_bot

do_top:
  %tm0 = icmp eq i32 %top_mode, 0
  br i1 %tm0, label %top_clamp, label %top_chk1
top_clamp:
  br label %load_pix
top_chk1:
  %tm1 = icmp eq i32 %top_mode, 1
  br i1 %tm1, label %top_lpf, label %top_cdef
top_lpf:
  %ysm2 = sub i32 %ys, 2
  %fy_tl = call i32 @llvm.smax.i32(i32 %fy_in, i32 %ysm2)
  br label %load_pix
top_cdef:
  %ysm4 = sub i32 %ys, 4
  %fy_tc = call i32 @llvm.smax.i32(i32 %fy_in, i32 %ysm4)
  br label %load_pix

chk_bot:
  %is_bot = icmp sge i32 %fy_in, %ye
  br i1 %is_bot, label %do_bot, label %load_pix

do_bot:
  %bm0 = icmp eq i32 %bot_mode, 0
  br i1 %bm0, label %bot_clamp, label %bot_chk1
bot_clamp:
  %yem1 = sub i32 %ye, 1
  br label %load_pix
bot_chk1:
  %bm1 = icmp eq i32 %bot_mode, 1
  br i1 %bm1, label %bot_lpf, label %bot_cdef
bot_lpf:
  %yep1 = add i32 %ye, 1
  %fy_bl = call i32 @llvm.smin.i32(i32 %fy_in, i32 %yep1)
  br label %load_pix
bot_cdef:
  %yep3 = add i32 %ye, 3
  %fy_bc = call i32 @llvm.smin.i32(i32 %fy_in, i32 %yep3)
  br label %load_pix

load_pix:
  %src = phi ptr [ %cdef_y, %top_clamp ], [ %lpf_y, %top_lpf ], [ %cdef_y, %top_cdef ],
                 [ %cdef_y, %chk_bot ], [ %cdef_y, %bot_clamp ], [ %lpf_y, %bot_lpf ], [ %cdef_y, %bot_cdef ]
  %fy  = phi i32 [ %ys, %top_clamp ], [ %fy_tl, %top_lpf ], [ %fy_tc, %top_cdef ],
                 [ %fy_in, %chk_bot ], [ %yem1, %bot_clamp ], [ %fy_bl, %bot_lpf ], [ %fy_bc, %bot_cdef ]
  %off0 = mul i32 %fy, %stride
  %off  = add i32 %off0, %fx
  %off64 = sext i32 %off to i64
  %p = getelementptr inbounds i8, ptr %src, i64 %off64
  %v8 = load i8, ptr %p, align 1
  %v  = zext i8 %v8 to i32
  ret i32 %v
}

define internal i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes,
                                        i32 %ys, i32 %cx, i32 %bh, i32 %bw,
                                        i32 %r_in, i32 %c_in) {
entry:
  %has_g = icmp ne ptr %noskip_grid, null
  br i1 %has_g, label %chk, label %ret1
ret1:
  ret i32 1
chk:
  %bhm1 = sub i32 %bh, 1
  %bwm1 = sub i32 %bw, 1
  %r0 = call i32 @llvm.smax.i32(i32 %r_in, i32 0)
  %r  = call i32 @llvm.smin.i32(i32 %r0, i32 %bhm1)
  %c0 = call i32 @llvm.smax.i32(i32 %c_in, i32 0)
  %c  = call i32 @llvm.smin.i32(i32 %c0, i32 %bwm1)
  %ys4 = lshr i32 %ys, 2
  %cx4 = lshr i32 %cx, 2
  %gr  = add i32 %ys4, %r
  %gc  = add i32 %cx4, %c
  %gr64 = zext i32 %gr to i64
  %rb64 = zext i32 %row_bytes to i64
  %gc3  = lshr i32 %gc, 3
  %gc64 = zext i32 %gc3 to i64
  %bo0  = mul i64 %gr64, %rb64
  %bo   = add i64 %bo0, %gc64
  %inb  = icmp ult i64 %bo, 131072
  br i1 %inb, label %rd, label %ret1
rd:
  %p_b = getelementptr inbounds i8, ptr %noskip_grid, i64 %bo
  %b8  = load i8, ptr %p_b, align 1
  %b32 = zext i8 %b8 to i32
  %bit = and i32 %gc, 7
  %sh  = lshr i32 %b32, %bit
  %ns  = and i32 %sh, 1
  %sk  = xor i32 %ns, 1
  ret i32 %sk
}

define internal void @pc_wiener_apply_col_64(ptr %cdef_y, ptr %lpf_y, ptr %dst_y,
                                            i32 %stride, i32 %w,
                                            i32 %ys, i32 %ye, i32 %cx, i32 %cx_n,
                                            i32 %top_mode, i32 %bot_mode,
                                            ptr %filters, ptr %class_lut,
                                            ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg,
                                            ptr %noskip_grid, i32 %row_bytes, i32 %is_user_ns) {
entry:
  %cw = sub i32 %cx_n, %cx
  %ch = sub i32 %ye, %ys
  %cw3 = add i32 %cw, 3
  %ch3 = add i32 %ch, 3
  %bw = lshr i32 %cw3, 2
  %bh = lshr i32 %ch3, 2
  %st64 = sext i32 %stride to i64
  %s_row_buf = alloca [16 x i32], align 4
  br label %by_lp

by_lp:
  %by = phi i32 [ 0, %entry ], [ %by_n, %by_next ]
  %by_done = icmp sge i32 %by, %bh
  br i1 %by_done, label %exit, label %bx_lp

bx_lp:
  %bx = phi i32 [ 0, %by_lp ], [ %bx_n, %bx_next ]
  %bx_done = icmp sge i32 %bx, %bw
  br i1 %bx_done, label %by_next, label %blk_body

blk_body:
  ; 1. Compute 6x6 skip count s
  %bym1 = sub i32 %by, 1
  %byp1 = add i32 %by, 1
  %bxm1 = sub i32 %bx, 1
  %bxp1 = add i32 %bx, 1
  %sk_00 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %bym1, i32 %bxm1)
  %sk_01 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %bym1, i32 %bx)
  %sk_02 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %bym1, i32 %bxp1)
  %sr0_0 = mul i32 %sk_01, 4
  %sr0_1 = add i32 %sr0_0, %sk_00
  %sr0   = add i32 %sr0_1, %sk_02

  %sk_10 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %by, i32 %bxm1)
  %sk_11 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %by, i32 %bx)
  %sk_12 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %by, i32 %bxp1)
  %sr1_0 = mul i32 %sk_11, 4
  %sr1_1 = add i32 %sr1_0, %sk_10
  %sr1   = add i32 %sr1_1, %sk_12

  %sk_20 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %byp1, i32 %bxm1)
  %sk_21 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %byp1, i32 %bx)
  %sk_22 = call i32 @pc_wiener_is_skip(ptr %noskip_grid, i32 %row_bytes, i32 %ys, i32 %cx, i32 %bh, i32 %bw, i32 %byp1, i32 %bxp1)
  %sr2_0 = mul i32 %sk_21, 4
  %sr2_1 = add i32 %sr2_0, %sk_20
  %sr2   = add i32 %sr2_1, %sk_22

  %sr1_4 = mul i32 %sr1, 4
  %s_01  = add i32 %sr0, %sr1_4
  %s_cnt = add i32 %s_01, %sr2

  ; 2. Compute 6x6 gradient features f0 (vert), f1 (anti-diag), f2 (diag)
  %by4   = shl i32 %by, 2
  %bx4   = shl i32 %bx, 2
  %y_b0  = add i32 %ys, %by4
  %x_b0  = add i32 %cx, %bx4
  %fy_s  = sub i32 %y_b0, 1
  %fy_e  = add i32 %y_b0, 5
  %fx_s  = sub i32 %x_b0, 1
  %fx_e  = add i32 %x_b0, 5
  br label %fy_lp

fy_lp:
  %fy = phi i32 [ %fy_s, %blk_body ], [ %fy_n, %fy_next ]
  %f0_y = phi i32 [ 0, %blk_body ], [ %f0_xn, %fy_next ]
  %f1_y = phi i32 [ 0, %blk_body ], [ %f1_xn, %fy_next ]
  %f2_y = phi i32 [ 0, %blk_body ], [ %f2_xn, %fy_next ]
  %fy_d = icmp sge i32 %fy, %fy_e
  br i1 %fy_d, label %feat_done, label %fx_lp

fx_lp:
  %fx = phi i32 [ %fx_s, %fy_lp ], [ %fx_n, %fx_body ]
  %f0_x = phi i32 [ %f0_y, %fy_lp ], [ %f0_next, %fx_body ]
  %f1_x = phi i32 [ %f1_y, %fy_lp ], [ %f1_next, %fx_body ]
  %f2_x = phi i32 [ %f2_y, %fy_lp ], [ %f2_next, %fx_body ]
  %fx_d = icmp sge i32 %fx, %fx_e
  br i1 %fx_d, label %fy_next, label %fx_body

fx_body:
  %fym1 = sub i32 %fy, 1
  %fyp1 = add i32 %fy, 1
  %fxm1 = sub i32 %fx, 1
  %fxp1 = add i32 %fx, 1
  %pm = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %fy, i32 %fx)
  %p2m = shl i32 %pm, 1
  %p_up = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %fym1, i32 %fx)
  %p_dn = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %fyp1, i32 %fx)
  %v0_0 = add i32 %p_up, %p_dn
  %v0_1 = sub i32 %v0_0, %p2m
  %av0  = call i32 @llvm.abs.i32(i32 %v0_1, i1 false)
  %f0_next = add i32 %f0_x, %av0

  %p_ur = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %fym1, i32 %fxp1)
  %p_dl = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %fyp1, i32 %fxm1)
  %v1_0 = add i32 %p_ur, %p_dl
  %v1_1 = sub i32 %v1_0, %p2m
  %av1  = call i32 @llvm.abs.i32(i32 %v1_1, i1 false)
  %f1_next = add i32 %f1_x, %av1

  %p_ul = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %fym1, i32 %fxm1)
  %p_dr = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %fyp1, i32 %fxp1)
  %v2_0 = add i32 %p_ul, %p_dr
  %v2_1 = sub i32 %v2_0, %p2m
  %av2  = call i32 @llvm.abs.i32(i32 %v2_1, i1 false)
  %f2_next = add i32 %f2_x, %av2

  %fx_n = add nuw nsw i32 %fx, 1
  br label %fx_lp

fy_next:
  %f0_xn = phi i32 [ %f0_x, %fx_lp ]
  %f1_xn = phi i32 [ %f1_x, %fx_lp ]
  %f2_xn = phi i32 [ %f2_x, %fx_lp ]
  %fy_n  = add nuw nsw i32 %fy, 1
  br label %fy_lp

feat_done:
  %fn0 = mul i32 %f0_y, 3739
  %fn1 = mul i32 %f1_y, 3273
  %fn2 = mul i32 %f2_y, 3074
  %lt_chg = icmp slt i32 %s_cnt, %idx0_chg
  %lut0 = select i1 %lt_chg, i32 512, i32 0

  %slp0 = load i32, ptr %slopes, align 4
  %off0 = load i32, ptr %offsets, align 4
  %s64 = zext i32 %s_cnt to i64
  %p_e0 = getelementptr inbounds i8, ptr %err_lut, i64 %s64
  %e0_8 = load i8, ptr %p_e0, align 1
  %e0   = sext i8 %e0_8 to i32
  %qv0_0 = mul i32 %slp0, %s_cnt
  %qv0_1 = add i32 %qv0_0, %e0
  %qv0   = add i32 %qv0_1, %off0
  %qv0_m = mul i32 255, %qv0
  %si0_a = add i32 %fn0, %qv0_m
  %si0_x = call i32 @llvm.smax.i32(i32 0, i32 %si0_a)
  %si0_r = add i32 %si0_x, 8192
  %si0_s = ashr i32 %si0_r, 14
  %si0_n = call i32 @llvm.smin.i32(i32 %si0_s, i32 255)
  %sub0  = lshr i32 %si0_n, 5
  %sh0   = shl i32 %sub0, 6
  %lut1  = or i32 %lut0, %sh0

  %p_slp1 = getelementptr inbounds i32, ptr %slopes, i64 1
  %p_off1 = getelementptr inbounds i32, ptr %offsets, i64 1
  %slp1 = load i32, ptr %p_slp1, align 4
  %off1 = load i32, ptr %p_off1, align 4
  %e1_idx = add i64 %s64, 64
  %p_e1 = getelementptr inbounds i8, ptr %err_lut, i64 %e1_idx
  %e1_8 = load i8, ptr %p_e1, align 1
  %e1   = sext i8 %e1_8 to i32
  %qv1_0 = mul i32 %slp1, %s_cnt
  %qv1_1 = add i32 %qv1_0, %e1
  %qv1   = add i32 %qv1_1, %off1
  %qv1_m = mul i32 255, %qv1
  %si1_a = add i32 %fn1, %qv1_m
  %si1_x = call i32 @llvm.smax.i32(i32 0, i32 %si1_a)
  %si1_r = add i32 %si1_x, 8192
  %si1_s = ashr i32 %si1_r, 14
  %si1_n = call i32 @llvm.smin.i32(i32 %si1_s, i32 255)
  %sub1  = lshr i32 %si1_n, 5
  %sh1   = shl i32 %sub1, 3
  %lut2  = or i32 %lut1, %sh1

  %p_slp2 = getelementptr inbounds i32, ptr %slopes, i64 2
  %p_off2 = getelementptr inbounds i32, ptr %offsets, i64 2
  %slp2 = load i32, ptr %p_slp2, align 4
  %off2 = load i32, ptr %p_off2, align 4
  %e2_idx = add i64 %s64, 128
  %p_e2 = getelementptr inbounds i8, ptr %err_lut, i64 %e2_idx
  %e2_8 = load i8, ptr %p_e2, align 1
  %e2   = sext i8 %e2_8 to i32
  %qv2_0 = mul i32 %slp2, %s_cnt
  %qv2_1 = add i32 %qv2_0, %e2
  %qv2   = add i32 %qv2_1, %off2
  %qv2_m = mul i32 255, %qv2
  %si2_a = add i32 %fn2, %qv2_m
  %si2_x = call i32 @llvm.smax.i32(i32 0, i32 %si2_a)
  %si2_r = add i32 %si2_x, 8192
  %si2_s = ashr i32 %si2_r, 14
  %si2_n = call i32 @llvm.smin.i32(i32 %si2_s, i32 255)
  %sub2  = lshr i32 %si2_n, 5
  %lut_fin = or i32 %lut2, %sub2

  %lut64 = zext i32 %lut_fin to i64
  %p_cls = getelementptr inbounds i8, ptr %class_lut, i64 %lut64
  %cls8  = load i8, ptr %p_cls, align 1
  %cls   = zext i8 %cls8 to i32
  %uns_b = icmp ne i32 %is_user_ns, 0
  %f_str = select i1 %uns_b, i32 16, i32 13
  %foff  = mul i32 %cls, %f_str
  %foff64 = zext i32 %foff to i64
  %flt   = getelementptr inbounds i8, ptr %filters, i64 %foff64
  %p_f12 = getelementptr inbounds i8, ptr %flt, i64 12
  %f12_8 = load i8, ptr %p_f12, align 1
  %f12   = sext i8 %f12_8 to i32

  ; 3. Filter 4x4 pixels
  %py_e0 = add i32 %y_b0, 4
  %py_e  = call i32 @llvm.smin.i32(i32 %py_e0, i32 %ye)
  %px_e0 = add i32 %x_b0, 4
  %px_e  = call i32 @llvm.smin.i32(i32 %px_e0, i32 %cx_n)
  br label %py_lp

py_lp:
  %py = phi i32 [ %y_b0, %feat_done ], [ %py_n, %py_next ]
  %py_d = icmp sge i32 %py, %py_e
  br i1 %py_d, label %bx_next, label %px_lp

px_lp:
  %px = phi i32 [ %x_b0, %py_lp ], [ %px_n, %px_done ]
  %px_d = icmp sge i32 %px, %px_e
  br i1 %px_d, label %py_next, label %px_body

px_body:
  %c_pix = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %py, i32 %px)
  %c_2   = shl i32 %c_pix, 1
  %c_128 = shl i32 %c_pix, 7
  %sum_pc0 = mul i32 %c_2, %f12
  %sum0    = select i1 %uns_b, i32 %c_128, i32 %sum_pc0
  %n_taps  = select i1 %uns_b, i32 16, i32 12
  %cfg_ptr = select i1 %uns_b, ptr @avm_ns_wiener_cfg_y, ptr @avm_pc_wiener_config
  br label %tap_lp

tap_lp:
  %tk = phi i32 [ 0, %px_body ], [ %tk_n, %tap_body ]
  %sum = phi i32 [ %sum0, %px_body ], [ %sum_n, %tap_body ]
  %tk_d = icmp sge i32 %tk, %n_taps
  br i1 %tk_d, label %px_done, label %tap_body

tap_body:
  %tk64  = zext i32 %tk to i64
  %tk2   = shl i64 %tk64, 1
  %tk2p1 = add nuw nsw i64 %tk2, 1
  %p_dy  = getelementptr inbounds i8, ptr %cfg_ptr, i64 %tk2
  %p_dx  = getelementptr inbounds i8, ptr %cfg_ptr, i64 %tk2p1
  %dy8   = load i8, ptr %p_dy, align 1
  %dx8   = load i8, ptr %p_dx, align 1
  %dy    = sext i8 %dy8 to i32
  %dx    = sext i8 %dx8 to i32
  %py_p  = add i32 %py, %dy
  %px_p  = add i32 %px, %dx
  %py_m  = sub i32 %py, %dy
  %px_m  = sub i32 %px, %dx
  %pp    = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %py_p, i32 %px_p)
  %pmn   = call i32 @pc_wiener_get_pix(ptr %cdef_y, ptr %lpf_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %top_mode, i32 %bot_mode, i32 %py_m, i32 %px_m)
  %psum  = add i32 %pp, %pmn
  %pdiff = sub i32 %psum, %c_2
  %pval  = select i1 %uns_b, i32 %pdiff, i32 %psum
  %p_fk  = getelementptr inbounds i8, ptr %flt, i64 %tk64
  %fk8   = load i8, ptr %p_fk, align 1
  %fk    = sext i8 %fk8 to i32
  %tprod = mul i32 %fk, %pval
  %sum_n = add i32 %sum, %tprod
  %tk_n  = add nuw nsw i32 %tk, 1
  br label %tap_lp

px_done:
  %srnd = add i32 %sum, 64
  %ssht = ashr i32 %srnd, 7
  %scl0 = call i32 @llvm.smax.i32(i32 %ssht, i32 0)
  %scl1 = call i32 @llvm.smin.i32(i32 %scl0, i32 255)
  %s8   = trunc i32 %scl1 to i8
  %py64 = sext i32 %py to i64
  %px64 = sext i32 %px to i64
  %doff0 = mul i64 %py64, %st64
  %doff  = add i64 %doff0, %px64
  %p_dst = getelementptr inbounds i8, ptr %dst_y, i64 %doff
  store i8 %s8, ptr %p_dst, align 1
  %px_n = add nuw nsw i32 %px, 1
  br label %px_lp

py_next:
  %py_n = add nuw nsw i32 %py, 1
  br label %py_lp

bx_next:
  %bx_n = add nuw nsw i32 %bx, 1
  br label %bx_lp

by_next:
  %by_n = add nuw nsw i32 %by, 1
  br label %by_lp

exit:
  ret void
}

define internal void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y,
                                                    i32 %stride, i32 %w, i32 %h,
                                                    i32 %ys, i32 %ye, i32 %row_y,
                                                    i32 %top_mode, i32 %bot_mode,
                                                    ptr %unit_on, i32 %unit_sz_log2,
                                                    i32 %tile_y_start, i32 %tile_y_end,
                                                    ptr %filters, ptr %class_lut,
                                                    ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg,
                                                    ptr %noskip_grid, i32 %row_bytes, i32 %is_user_ns) {
entry:
  %no_u = icmp eq ptr %unit_on, null
  br i1 %no_u, label %done, label %chk_units

chk_units:
  %usz   = shl i32 1, %unit_sz_log2
  %husz  = lshr i32 %usz, 1
  %umsk  = sub i32 %usz, 1
  %unmsk = xor i32 %umsk, -1
  %dy_t  = sub i32 %row_y, %tile_y_start
  %dy_a  = and i32 %dy_t, %unmsk
  %ay0   = add i32 %tile_y_start, %dy_a
  %ay_gt = icmp sgt i32 %ay0, %tile_y_start
  %ay_pl = add i32 %ay0, %husz
  %ay_ov = icmp sgt i32 %ay_pl, %tile_y_end
  %ay_bk = and i1 %ay_gt, %ay_ov
  %ay_m  = sub i32 %ay0, %usz
  %ay    = select i1 %ay_bk, i32 %ay_m, i32 %ay0
  %uy64  = lshr i32 %ay, 6
  %u_row = shl i32 %uy64, 6
  br label %col_l

col_l:
  %cx = phi i32 [ 0, %chk_units ], [ %cx_n, %col_next ]
  %cd = icmp sge i32 %cx, %w
  br i1 %cd, label %done, label %col_b

col_b:
  %cx_n0 = add i32 %cx, 64
  %cx_n  = call i32 @llvm.smin.i32(i32 %cx_n0, i32 %w)
  %ax0   = and i32 %cx, %unmsk
  %ax_gt = icmp sgt i32 %ax0, 0
  %w_rem = sub i32 %w, %ax0
  %ax_ov = icmp slt i32 %w_rem, %husz
  %ax_bk = and i1 %ax_gt, %ax_ov
  %ax_m  = sub i32 %ax0, %usz
  %ax    = select i1 %ax_bk, i32 %ax_m, i32 %ax0
  %ux64  = lshr i32 %ax, 6
  %uidx  = add i32 %u_row, %ux64
  %uidx64 = zext i32 %uidx to i64
  %pu    = getelementptr inbounds i8, ptr %unit_on, i64 %uidx64
  %u8    = load i8, ptr %pu, align 1
  %uns_s = icmp ne i32 %is_user_ns, 0
  %want_u = select i1 %uns_s, i8 1, i8 2
  %is_pc = icmp eq i8 %u8, %want_u
  br i1 %is_pc, label %col_flt, label %col_next

col_flt:
  call void @pc_wiener_apply_col_64(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %ys, i32 %ye, i32 %cx, i32 %cx_n, i32 %top_mode, i32 %bot_mode, ptr %filters, ptr %class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 %is_user_ns)
  br label %col_next

col_next:
  br label %col_l

done:
  ret void
}

define void @avm_v15_pc_wiener_frame_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y,
                                            i32 %stride, i32 %w, i32 %h,
                                            i32 %base_q, ptr %unit_on, i32 %unit_sz_log2,
                                            ptr %noskip_grid, i32 %mic,
                                            ptr %tile_rows_sb, i32 %n_tile_rows) {
entry:
  %err_lut = alloca [192 x i8], align 16
  %offsets = alloca [3 x i32], align 4
  %slopes  = alloca [3 x i32], align 4
  %chg_box = alloca i32, align 4
  call void @llvm.memset.p0.i64(ptr align 16 %err_lut, i8 0, i64 192, i1 false)
  %q0 = call i32 @llvm.smax.i32(i32 %base_q, i32 0)
  %qidx = call i32 @llvm.smin.i32(i32 %q0, i32 255)
  %qidx64 = zext i32 %qidx to i64
  %p_qs = getelementptr inbounds [256 x i32], ptr @avm_v15_qstep_8bit, i64 0, i64 %qidx64
  %qstep = load i32, ptr %p_qs, align 4
  %lt130 = icmp slt i32 %qidx, 130
  %lt190 = icmp slt i32 %qidx, 190
  %lt220 = icmp slt i32 %qidx, 220
  %idx2 = select i1 %lt220, i32 2, i32 3
  %idx1 = select i1 %lt190, i32 1, i32 %idx2
  %idx  = select i1 %lt130, i32 0, i32 %idx1
  %lut_off = call i32 @pc_wiener_setup_qval(ptr %err_lut, ptr %offsets, ptr %slopes, i32 %qstep, ptr %chg_box)
  %idx0_chg = load i32, ptr %chg_box, align 4

  %cls_b0 = mul i32 %idx, 4096
  %cls_b  = add i32 %cls_b0, %lut_off
  %cls_b64 = zext i32 %cls_b to i64
  %class_lut = getelementptr inbounds [16384 x i8], ptr @avm_pretrained_wiener_class, i64 0, i64 %cls_b64
  %flt_b = mul i32 %idx, 832
  %flt_b64 = zext i32 %flt_b to i64
  %filters = getelementptr inbounds [3328 x i8], ptr @avm_pc_wiener_filters, i64 0, i64 %flt_b64
  %mic7 = add i32 %mic, 7
  %row_bytes = lshr i32 %mic7, 3

  %h63 = add i32 %h, 63
  %sb64h = lshr i32 %h63, 6
  br label %sb_l

sb_l:
  %by64 = phi i32 [ 0, %entry ], [ %by64_n, %sb_next ]
  %tidx = phi i32 [ 0, %entry ], [ %tidx_n, %sb_next ]
  %sbd  = icmp sge i32 %by64, %sb64h
  br i1 %sbd, label %done, label %sb_prep

sb_prep:
  %has_tr = icmp ne ptr %tile_rows_sb, null
  br i1 %has_tr, label %chk_tr, label %no_tr

chk_tr:
  %tp1 = add i32 %tidx, 1
  %tp1_lt = icmp slt i32 %tp1, %n_tile_rows
  br i1 %tp1_lt, label %chk_tr_ld, label %tr_cur
chk_tr_ld:
  %tp1_64 = zext i32 %tp1 to i64
  %p_tsb = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tp1_64
  %tsb_next = load i32, ptr %p_tsb, align 4
  %is_new_t = icmp eq i32 %by64, %tsb_next
  %tidx_u = select i1 %is_new_t, i32 %tp1, i32 %tidx
  br label %tr_cur

tr_cur:
  %tidx_c = phi i32 [ %tidx, %chk_tr ], [ %tidx_u, %chk_tr_ld ]
  %tc64 = zext i32 %tidx_c to i64
  %tc1_64 = add nuw nsw i64 %tc64, 1
  %p_ts0 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tc64
  %p_ts1 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tc1_64
  %ts0_sb = load i32, ptr %p_ts0, align 4
  %ts1_sb = load i32, ptr %p_ts1, align 4
  %ts_gt0 = icmp sgt i32 %tidx_c, 0
  %ts_eq  = icmp eq i32 %by64, %ts0_sb
  %is_tstart = and i1 %ts_gt0, %ts_eq
  %ty_s = shl i32 %ts0_sb, 6
  %ty_e0 = shl i32 %ts1_sb, 6
  %ty_e = call i32 @llvm.smin.i32(i32 %ty_e0, i32 %h)
  br label %tr_done

no_tr:
  br label %tr_done

tr_done:
  %tidx_n = phi i32 [ %tidx_c, %tr_cur ], [ 0, %no_tr ]
  %is_ft  = phi i1 [ %is_tstart, %tr_cur ], [ false, %no_tr ]
  %tile_ys = phi i32 [ %ty_s, %tr_cur ], [ 0, %no_tr ]
  %tile_ye = phi i32 [ %ty_e, %tr_cur ], [ %h, %no_tr ]

  %by_p1 = add i32 %by64, 1
  %not_last = icmp slt i32 %by_p1, %sb64h
  %nl_8 = select i1 %not_last, i32 8, i32 0
  %next_ry = shl i32 %by_p1, 6
  %rh0 = sub i32 %next_ry, %nl_8
  %row_h = call i32 @llvm.smin.i32(i32 %rh0, i32 %h)
  %by_gt0 = icmp sgt i32 %by64, 0
  %off_y = select i1 %by_gt0, i32 8, i32 0
  %by_px = shl i32 %by64, 6
  %ys0 = sub i32 %by_px, %off_y
  %do_cap = and i1 %by_gt0, %is_ft
  br i1 %do_cap, label %emit_cap, label %emit_body

emit_cap:
  %pt_i = sub i32 %tidx_n, 1
  %pt_64 = zext i32 %pt_i to i64
  %pt1_64 = add nuw nsw i64 %pt_64, 1
  %p_pts0 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %pt_64
  %p_pts1 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %pt1_64
  %pts0 = load i32, ptr %p_pts0, align 4
  %pts1 = load i32, ptr %p_pts1, align 4
  %pty_s = shl i32 %pts0, 6
  %pty_e0 = shl i32 %pts1, 6
  %pty_e = call i32 @llvm.smin.i32(i32 %pty_e0, i32 %h)
  call void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys0, i32 %by_px, i32 %ys0, i32 1, i32 2, ptr %unit_on, i32 %unit_sz_log2, i32 %pty_s, i32 %pty_e, ptr %filters, ptr %class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 0)
  br label %emit_body

emit_body:
  %ys_b = phi i32 [ %ys0, %tr_done ], [ %by_px, %emit_cap ]
  %tm_use = select i1 %do_cap, i32 2, i32 1
  %tm_fin = select i1 %by_gt0, i32 %tm_use, i32 0
  %by_eq0 = icmp eq i32 %by64, 0
  %is_fsr = or i1 %by_eq0, %is_ft
  %max_sh = select i1 %is_fsr, i32 56, i32 64
  %sh_b = sub i32 %row_h, %ys_b
  %gt64 = icmp sgt i32 %sh_b, %max_sh
  br i1 %gt64, label %body_split, label %body_single

body_single:
  %bm_s = select i1 %not_last, i32 1, i32 0
  call void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys_b, i32 %row_h, i32 %by_px, i32 %tm_fin, i32 %bm_s, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye, ptr %filters, ptr %class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 0)
  br label %sb_next

body_split:
  %ymid = add i32 %ys_b, %max_sh
  call void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys_b, i32 %ymid, i32 %by_px, i32 %tm_fin, i32 1, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye, ptr %filters, ptr %class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 0)
  call void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ymid, i32 %row_h, i32 %by_px, i32 1, i32 0, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye, ptr %filters, ptr %class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 0)
  br label %sb_next

sb_next:
  %by64_n = add nuw nsw i32 %by64, 1
  br label %sb_l

done:
  ret void
}

define void @avm_v15_ns_wiener_multi_frame_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y,
                                                   i32 %stride, i32 %w, i32 %h,
                                                   i32 %base_q, i32 %num_classes_idx, ptr %user_filters,
                                                   ptr %unit_on, i32 %unit_sz_log2,
                                                   ptr %noskip_grid, i32 %mic,
                                                   ptr %tile_rows_sb, i32 %n_tile_rows) {
entry:
  %err_lut = alloca [192 x i8], align 16
  %offsets = alloca [3 x i32], align 4
  %slopes  = alloca [3 x i32], align 4
  %chg_box = alloca i32, align 4
  %user_class_lut = alloca [1024 x i8], align 16
  call void @llvm.memset.p0.i64(ptr align 16 %err_lut, i8 0, i64 192, i1 false)
  %q0 = call i32 @llvm.smax.i32(i32 %base_q, i32 0)
  %qidx = call i32 @llvm.smin.i32(i32 %q0, i32 255)
  %qidx64 = zext i32 %qidx to i64
  %p_qs = getelementptr inbounds [256 x i32], ptr @avm_v15_qstep_8bit, i64 0, i64 %qidx64
  %qstep = load i32, ptr %p_qs, align 4
  %lt130 = icmp slt i32 %qidx, 130
  %lt190 = icmp slt i32 %qidx, 190
  %lt220 = icmp slt i32 %qidx, 220
  %idx2 = select i1 %lt220, i32 2, i32 3
  %idx1 = select i1 %lt190, i32 1, i32 %idx2
  %idx  = select i1 %lt130, i32 0, i32 %idx1
  %lut_off = call i32 @pc_wiener_setup_qval(ptr %err_lut, ptr %offsets, ptr %slopes, i32 %qstep, ptr %chg_box)
  %idx0_chg = load i32, ptr %chg_box, align 4

  %nci_c0 = call i32 @llvm.smax.i32(i32 %num_classes_idx, i32 1)
  %nci_c  = call i32 @llvm.smin.i32(i32 %nci_c0, i32 7)
  %nci_m1 = sub i32 %nci_c, 1
  %idx_7  = mul i32 %idx, 7
  %sub_i  = add i32 %idx_7, %nci_m1
  %sub_b  = mul i32 %sub_i, 256
  br label %lut_lp

lut_lp:
  %lk = phi i32 [ 0, %entry ], [ %lk_n, %lut_bd ]
  %ld = icmp sge i32 %lk, 1024
  br i1 %ld, label %lut_done, label %lut_bd
lut_bd:
  %lsrc = add i32 %lut_off, %lk
  %lsrc64 = zext i32 %lsrc to i64
  %p_ltc = getelementptr inbounds [4096 x i8], ptr @avm_wiener_lut_to_class, i64 0, i64 %lsrc64
  %c8 = load i8, ptr %p_ltc, align 1
  %c32 = zext i8 %c8 to i32
  %uoff = add i32 %sub_b, %c32
  %uoff64 = zext i32 %uoff to i64
  %p_usc = getelementptr inbounds [7168 x i8], ptr @avm_wiener_user_sub_classify, i64 0, i64 %uoff64
  %ucls = load i8, ptr %p_usc, align 1
  %lk64 = zext i32 %lk to i64
  %p_ucl = getelementptr inbounds [1024 x i8], ptr %user_class_lut, i64 0, i64 %lk64
  store i8 %ucls, ptr %p_ucl, align 1
  %lk_n = add nuw nsw i32 %lk, 1
  br label %lut_lp

lut_done:
  %mic7 = add i32 %mic, 7
  %row_bytes = lshr i32 %mic7, 3
  %h63 = add i32 %h, 63
  %sb64h = lshr i32 %h63, 6
  br label %sb_l

sb_l:
  %by64 = phi i32 [ 0, %lut_done ], [ %by64_n, %sb_next ]
  %tidx = phi i32 [ 0, %lut_done ], [ %tidx_n, %sb_next ]
  %sbd  = icmp sge i32 %by64, %sb64h
  br i1 %sbd, label %done, label %sb_prep

sb_prep:
  %has_tr = icmp ne ptr %tile_rows_sb, null
  br i1 %has_tr, label %chk_tr, label %no_tr

chk_tr:
  %tp1 = add i32 %tidx, 1
  %tp1_lt = icmp slt i32 %tp1, %n_tile_rows
  br i1 %tp1_lt, label %chk_tr_ld, label %tr_cur
chk_tr_ld:
  %tp1_64 = zext i32 %tp1 to i64
  %p_tsb = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tp1_64
  %tsb_next = load i32, ptr %p_tsb, align 4
  %is_new_t = icmp eq i32 %by64, %tsb_next
  %tidx_u = select i1 %is_new_t, i32 %tp1, i32 %tidx
  br label %tr_cur

tr_cur:
  %tidx_c = phi i32 [ %tidx, %chk_tr ], [ %tidx_u, %chk_tr_ld ]
  %tc64 = zext i32 %tidx_c to i64
  %tc1_64 = add nuw nsw i64 %tc64, 1
  %p_ts0 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tc64
  %p_ts1 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %tc1_64
  %ts0_sb = load i32, ptr %p_ts0, align 4
  %ts1_sb = load i32, ptr %p_ts1, align 4
  %ts_gt0 = icmp sgt i32 %tidx_c, 0
  %ts_eq  = icmp eq i32 %by64, %ts0_sb
  %is_tstart = and i1 %ts_gt0, %ts_eq
  %ty_s = shl i32 %ts0_sb, 6
  %ty_e0 = shl i32 %ts1_sb, 6
  %ty_e = call i32 @llvm.smin.i32(i32 %ty_e0, i32 %h)
  br label %tr_done

no_tr:
  br label %tr_done

tr_done:
  %tidx_n = phi i32 [ %tidx_c, %tr_cur ], [ 0, %no_tr ]
  %is_ft  = phi i1 [ %is_tstart, %tr_cur ], [ false, %no_tr ]
  %tile_ys = phi i32 [ %ty_s, %tr_cur ], [ 0, %no_tr ]
  %tile_ye = phi i32 [ %ty_e, %tr_cur ], [ %h, %no_tr ]

  %by_p1 = add i32 %by64, 1
  %not_last = icmp slt i32 %by_p1, %sb64h
  %nl_8 = select i1 %not_last, i32 8, i32 0
  %next_ry = shl i32 %by_p1, 6
  %rh0 = sub i32 %next_ry, %nl_8
  %row_h = call i32 @llvm.smin.i32(i32 %rh0, i32 %h)
  %by_gt0 = icmp sgt i32 %by64, 0
  %off_y = select i1 %by_gt0, i32 8, i32 0
  %by_px = shl i32 %by64, 6
  %ys0 = sub i32 %by_px, %off_y
  %do_cap = and i1 %by_gt0, %is_ft
  br i1 %do_cap, label %emit_cap, label %emit_body

emit_cap:
  %pt_i = sub i32 %tidx_n, 1
  %pt_64 = zext i32 %pt_i to i64
  %pt1_64 = add nuw nsw i64 %pt_64, 1
  %p_pts0 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %pt_64
  %p_pts1 = getelementptr inbounds i32, ptr %tile_rows_sb, i64 %pt1_64
  %pts0 = load i32, ptr %p_pts0, align 4
  %pts1 = load i32, ptr %p_pts1, align 4
  %pty_s = shl i32 %pts0, 6
  %pty_e0 = shl i32 %pts1, 6
  %pty_e = call i32 @llvm.smin.i32(i32 %pty_e0, i32 %h)
  call void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys0, i32 %by_px, i32 %ys0, i32 1, i32 2, ptr %unit_on, i32 %unit_sz_log2, i32 %pty_s, i32 %pty_e, ptr %user_filters, ptr %user_class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 1)
  br label %emit_body

emit_body:
  %ys_b = phi i32 [ %ys0, %tr_done ], [ %by_px, %emit_cap ]
  %tm_use = select i1 %do_cap, i32 2, i32 1
  %tm_fin = select i1 %by_gt0, i32 %tm_use, i32 0
  %by_eq0 = icmp eq i32 %by64, 0
  %is_fsr = or i1 %by_eq0, %is_ft
  %max_sh = select i1 %is_fsr, i32 56, i32 64
  %sh_b = sub i32 %row_h, %ys_b
  %gt64 = icmp sgt i32 %sh_b, %max_sh
  br i1 %gt64, label %body_split, label %body_single

body_single:
  %bm_s = select i1 %not_last, i32 1, i32 0
  call void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys_b, i32 %row_h, i32 %by_px, i32 %tm_fin, i32 %bm_s, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye, ptr %user_filters, ptr %user_class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 1)
  br label %sb_next

body_split:
  %ymid = add i32 %ys_b, %max_sh
  call void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ys_b, i32 %ymid, i32 %by_px, i32 %tm_fin, i32 1, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye, ptr %user_filters, ptr %user_class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 1)
  call void @pc_wiener_apply_stripe_units(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, i32 %ymid, i32 %row_h, i32 %by_px, i32 1, i32 0, ptr %unit_on, i32 %unit_sz_log2, i32 %tile_ys, i32 %tile_ye, ptr %user_filters, ptr %user_class_lut, ptr %err_lut, ptr %offsets, ptr %slopes, i32 %idx0_chg, ptr %noskip_grid, i32 %row_bytes, i32 1)
  br label %sb_next

sb_next:
  %by64_n = add nuw nsw i32 %by64, 1
  br label %sb_l

done:
  ret void
}
