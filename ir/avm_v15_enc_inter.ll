; ============================================================================
; IronAV2 — Pure LLVM 23 IR Spec-Compliant AVM v15.0.0 Inter P-Frame Encoder
;   100% pure LLVM 23 IR (opaque pointers, zero C/C++).
;   Produces real AVM v15.0.0 OBU_REGULAR_FRAME (obu_type=7) bitstreams
;   verified bit-exact against official VideoLAN dav2d (--strict 1) and
;   IronAV2's own AVM v15.0.0 Inter decoder (@avm_v15_dec_frame).
; ============================================================================

%BitWriter  = type { ptr, i64, i64 }
%AvmMsacEnc = type { i64, i32, i32, ptr, i64, i64 }

%AvmCoreCtx = type {
  [768 x i16], [96 x i16], [8 x i16], [36 x i16], [30 x i16], [24 x i16],
  [600 x i16], [72 x i16], [27 x i16], [30 x i16], [33 x i16], [36 x i16],
  [36 x i16], [36 x i16], [36 x i16], [6 x i16], [72 x i16], [3300 x i16],
  [180 x i16], [1600 x i16], [140 x i16], [112 x i16], [56 x i16], [120 x i16],
  [36 x i16], [96 x i16], [28 x i16], [32 x i16],
  [1024 x i8], [64 x i8], [1024 x i8], [64 x i8], [3072 x i8], [192 x i8],
  i32, i32, i32, i32, i32, i32, i32, i32, i32,
  ptr, ptr, ptr,
  [6 x i16], i32, [4096 x i8], i32, i32,
  i32, i32, i32, i32, [12 x i16],
  i32, [18 x i16], [6 x i16], [12 x i16], [72 x i16], [1024 x i8], [64 x i8], i32,
  i32, [18 x i16], [33 x i16], i32, [6 x i16]
}

declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(ptr, ptr)

%AvmInterCtx = type {
  [24 x i16], [36 x i16], [108 x i16], [35 x i16],
  [90 x i16], [112 x i16], [362 x i16],
  [8 x ptr], [8 x ptr], [8 x ptr],
  [8 x i32], [8 x i32], [8 x i32],
  [7 x i32], [7 x i32],
  i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32,
  ptr, ptr, ptr, ptr, ptr,
  [40 x i32], i32, i32,
  [8 x i32], [8 x [15292 x i8]], [8 x [1534 x i8]],
  [72 x i16], [8 x [144 x i8]], [8 x [12 x i8]],
  ptr,
  [13 x ptr], [13 x ptr], [13 x ptr],
  [4 x ptr], i32,
  [264 x i16], [8 x [528 x i8]],
  [30 x i16], [12 x i16], [45 x i16], i32,
  [18 x i16], [36 x i16], [8 x [282 x i8]],
  i32, i32, [8 x [7 x i32]], [8 x i32], [8 x ptr], ptr, i32, i32,
  i32, [18 x i16], [18 x i16], [8 x [72 x i8]],
  [8 x [360 x i8]],
  i32, i32, ptr
}

@enc_mfmv_ictx = internal global ptr null, align 8
@enc_mfmv_use  = internal global i32 0, align 4

declare void @avm_v15_dec_set_tmv_buf(ptr, ptr, i64)
declare void @avm_v15_mfmv_project_frame(ptr)
declare void @avm_v15_mfmv_save_frame(ptr, i32, i32)
declare void @avm_rank_ref_frames(ptr)
declare i32 @avm_enc_lr_dpb_count()
declare void @avm_enc_lr_dpb_update(i32, i32)
declare void @avm_v15_write_lr_hdr_y(ptr, i32, i32, i32, ptr, i32)
declare void @avm_enc_sb_restoration(ptr, ptr, i32, i32, i32, i32, i32, i32)
declare i32 @avm_v15_ns_wiener_solve_y_8bit(ptr, ptr, i32, i32, i32, ptr)
declare void @avm_v15_ns_wiener_frame_y_8bit(ptr, ptr, ptr, i32, i32, i32, ptr, ptr, i32, ptr, i32)
declare void @avm_v15_copy_lr_lpf_rows(ptr, ptr, i32, i32)
declare void @avm_mt_lr(ptr, ptr, ptr, ptr, i32, i32, i32, ptr, ptr, i32, ptr, i32)

define void @avm_v15_enc_set_tmv_buf(ptr %buf, i64 %slot_bytes) {
entry:
  %is_null = icmp eq ptr %buf, null
  br i1 %is_null, label %clr, label %set_on
clr:
  store ptr null, ptr @enc_mfmv_ictx, align 8
  store i32 0, ptr @enc_mfmv_use, align 4
  ret void
set_on:
  %cur = load ptr, ptr @enc_mfmv_ictx, align 8
  %has = icmp ne ptr %cur, null
  br i1 %has, label %have_c, label %alloc_c
alloc_c:
  %nc = call ptr @malloc(i64 262144)
  call void @llvm.memset.p0.i64(ptr align 8 %nc, i8 0, i64 262144, i1 false)
  store ptr %nc, ptr @enc_mfmv_ictx, align 8
  br label %have_c
have_c:
  %ctx = phi ptr [ %cur, %set_on ], [ %nc, %alloc_c ]
  call void @avm_v15_dec_set_tmv_buf(ptr %ctx, ptr %buf, i64 %slot_bytes)
  ret void
}

define void @avm_v15_enc_mfmv_kf(i32 %kf_oh, i32 %w, i32 %h) {
entry:
  %ctx = load ptr, ptr @enc_mfmv_ictx, align 8
  %has = icmp ne ptr %ctx, null
  br i1 %has, label %go, label %ret_now
ret_now:
  ret void
go:
  %wp7 = add i32 %w, 7
  %iw8 = lshr i32 %wp7, 3
  %hp7 = add i32 %h, 7
  %ih8 = lshr i32 %hp7, 3
  %p20 = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 20
  %p29 = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 29
  %p65 = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 65
  %p66 = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 66
  store i32 8, ptr %p20, align 4
  store i32 8, ptr %p29, align 4
  store i32 %iw8, ptr %p65, align 4
  store i32 %ih8, ptr %p66, align 4
  %oh_v = and i32 %kf_oh, 65535
  %qk_v = lshr i32 %kf_oh, 16
  br label %lp
lp:
  %i = phi i32 [ 0, %go ], [ %in, %lp ]
  %i64 = zext i32 %i to i64
  %po = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 10, i64 %i64
  %pq = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 11, i64 %i64
  %pv = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 12, i64 %i64
  %pf = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 38, i64 %i64
  %pr = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 62, i64 %i64
  store i32 %oh_v, ptr %po, align 4
  store i32 %qk_v, ptr %pq, align 4
  store i32 1,     ptr %pv, align 4
  store i32 0,     ptr %pf, align 4
  store i32 0,     ptr %pr, align 4
  %in = add i32 %i, 1
  %c  = icmp slt i32 %in, 8
  br i1 %c, label %lp, label %ret_now
}

declare i32 @avm_calc_comp_ctx(ptr, i1, i32, i1, i32)
declare i32 @avm_calc_compref_ctx(i1, i32, i1, i32, i1, i32, i1, i32)
declare i32 @avm_calc_sngl_mode_ctx(i1, i32, i1, i32, i32, i32, i32)
declare i32 @avm_calc_comp01_ctxs(i1, i32, i1, i32)
declare void @avm_v15_avg_pred_8bit(ptr, i32, ptr, i32, i32, i32)
declare void @avm_setup_comp_ref_mv_list(ptr, i32, i32, i32, i32, ptr, ptr, ptr, ptr)

@avm_cdf_part_dir = external constant [264 x i16]

declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias nocapture writeonly, ptr noalias nocapture readonly, i64, i1 immarg)
declare i32 @llvm.ctlz.i32(i32, i1 immarg)
declare i32 @llvm.smin.i32(i32, i32)
declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.abs.i32(i32, i1)
declare ptr @malloc(i64)
declare void @free(ptr)

; BitWriter & OBU helpers
declare void @av2_bw_init(ptr, ptr, i64)
declare void @av2_bw_write_bit(ptr, i32)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare void @av2_bw_write_uvlc(ptr, i32)
declare void @av2_bw_byte_align(ptr)
declare i64 @av2_bw_bytes_written(ptr)

; MSAC encoder & keyframe helpers (ir/avm_v15_enc.ll)
declare void @avm_v15_msac_enc_init(ptr, ptr, i64)
declare void @avm_v15_msac_enc_symbol(ptr, i32, ptr, i32, i32)
declare void @avm_v15_msac_enc_bit(ptr, i32)
declare void @avm_v15_msac_enc_literal(ptr, i32, i32)
declare i64 @avm_v15_msac_enc_finish(ptr)
declare i64 @avm_v15_write_td_obu(ptr)
declare i64 @avm_v15_wrap_obu(ptr, i64, i32, ptr, i64)
declare i32 @avm_v15_encode_txb_ex(ptr, ptr, i32, i32, i32, i32, ptr, ptr, i32, ptr)
declare void @enc_fwd_dct_quant(ptr, i32, ptr, i32, i32, i32, ptr)
declare void @enc_fwd_dct_quant_ex(ptr, i32, ptr, i32, i32, i32, ptr, i32)
declare void @enc_intra_leaf(ptr, ptr, ptr, ptr, ptr, i32, i32, i32)
declare void @enc_write_bt_split(ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32)

; Core & Inter decoder helpers (exact shared logic!)
declare void @avm_v15_core_ctx_init(ptr, i32, i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_set_cfl(ptr, i32)
declare void @avm_v15_set_red_txtp(ptr, i32)
declare void @avm_v15_set_part_ctx(ptr, i32, i32, i32)
declare void @avm_v15_mark_coded_and_dc(ptr, i32, i32, i32, i32)
declare void @avm_v15_clear_txb_ent(ptr, i32, i32, i32, i32)
declare void @avm_v15_idct2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_idct2d_dc_add_8bit(i32, ptr, i32, i32)
declare i32 @avm_v15_lpf_q_thresh(i32)
declare i32 @avm_v15_lpf_side_thresh(i32)
declare void @avm_v15_deblock_plane_8bit(ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32)
declare i32 @avm_v15_calc_cdef_lvl(i32)
declare void @avm_v15_cdef_frame_8bit(ptr, i32, ptr, ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_cdef_band_8bit(ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, ptr, ptr, i32, i32, ptr, i32)

%CdefBandTask = type {
  ptr, ptr, ptr, ptr, ptr, ptr, ptr,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32
}

define internal ptr @cdef_band_worker(ptr %arg) {
entry:
  %p0 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 0
  %p1 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 1
  %p2 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 2
  %p3 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 3
  %p4 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 4
  %p5 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 5
  %p6 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 6
  %p7 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 7
  %p8 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 8
  %p9 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 9
  %p10 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 10
  %p11 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 11
  %p12 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 12
  %p13 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 13
  %p14 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 14
  %p15 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 15
  %p16 = getelementptr inbounds %CdefBandTask, ptr %arg, i32 0, i32 16
  %y = load ptr, ptr %p0, align 8
  %u = load ptr, ptr %p1, align 8
  %v = load ptr, ptr %p2, align 8
  %sy = load ptr, ptr %p3, align 8
  %su = load ptr, ptr %p4, align 8
  %sv = load ptr, ptr %p5, align 8
  %mig = load ptr, ptr %p6, align 8
  %ys = load i32, ptr %p7, align 4
  %uvs = load i32, ptr %p8, align 4
  %fw = load i32, ptr %p9, align 4
  %fh = load i32, ptr %p10, align 4
  %dp = load i32, ptr %p11, align 4
  %yl = load i32, ptr %p12, align 4
  %ul = load i32, ptr %p13, align 4
  %y0 = load i32, ptr %p14, align 4
  %y1 = load i32, ptr %p15, align 4
  %mic = load i32, ptr %p16, align 4
  call void @avm_v15_cdef_band_8bit(ptr %y, i32 %ys, ptr %u, ptr %v, i32 %uvs, i32 %fw, i32 %fh, i32 %dp, i32 %yl, i32 %ul, ptr %sy, ptr %su, ptr %sv, i32 %y0, i32 %y1, ptr %mig, i32 %mic)
  ret ptr null
}

define void @avm_v15_cdef_frame_mt(
    ptr %y_buf, i32 %ys, ptr %u_buf, ptr %v_buf, i32 %uvs,
    i32 %fw, i32 %fh, i32 %damping, i32 %y_lvl, i32 %uv_lvl,
    ptr %src_y, ptr %src_u, ptr %src_v, ptr %mi_grid, i32 %mic) {
entry:
  %uv_h = lshr i32 %fh, 1
  %ys64 = zext i32 %ys to i64
  %fh64 = zext i32 %fh to i64
  %uvs64 = zext i32 %uvs to i64
  %uvh64 = zext i32 %uv_h to i64
  %yb = mul i64 %ys64, %fh64
  %uvb = mul i64 %uvs64, %uvh64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %src_y, ptr align 1 %y_buf, i64 %yb, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %src_u, ptr align 1 %u_buf, i64 %uvb, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %src_v, ptr align 1 %v_buf, i64 %uvb, i1 false)
  %use_mt = icmp sge i32 %fh, 256
  br i1 %use_mt, label %mt_go, label %st_go
st_go:
  call void @avm_v15_cdef_band_8bit(ptr %y_buf, i32 %ys, ptr %u_buf, ptr %v_buf, i32 %uvs, i32 %fw, i32 %fh, i32 %damping, i32 %y_lvl, i32 %uv_lvl, ptr %src_y, ptr %src_u, ptr %src_v, i32 0, i32 %fh, ptr %mi_grid, i32 %mic)
  ret void
mt_go:
  %tasks = alloca [8 x %CdefBandTask], align 8
  %tids  = alloca [8 x ptr], align 8
  %n_blk = lshr i32 %fh, 3
  %b_per0 = add i32 %n_blk, 7
  %b_per = lshr i32 %b_per0, 3
  %rows_p = shl i32 %b_per, 3
  br label %sp_l
sp_l:
  %ti = phi i32 [ 0, %mt_go ], [ %tin, %sp_n ]
  %ti64 = zext i32 %ti to i64
  %tk = getelementptr inbounds [8 x %CdefBandTask], ptr %tasks, i64 0, i64 %ti64
  %y0 = mul i32 %ti, %rows_p
  %y1_0 = add i32 %y0, %rows_p
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %fh)
  %f0 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 0
  %f1 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 1
  %f2 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 2
  %f3 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 3
  %f4 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 4
  %f5 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 5
  %f6 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 6
  %f7 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 7
  %f8 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 8
  %f9 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 9
  %f10 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 10
  %f11 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 11
  %f12 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 12
  %f13 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 13
  %f14 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 14
  %f15 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 15
  %f16 = getelementptr inbounds %CdefBandTask, ptr %tk, i32 0, i32 16
  store ptr %y_buf, ptr %f0, align 8
  store ptr %u_buf, ptr %f1, align 8
  store ptr %v_buf, ptr %f2, align 8
  store ptr %src_y, ptr %f3, align 8
  store ptr %src_u, ptr %f4, align 8
  store ptr %src_v, ptr %f5, align 8
  store ptr %mi_grid, ptr %f6, align 8
  store i32 %ys, ptr %f7, align 4
  store i32 %uvs, ptr %f8, align 4
  store i32 %fw, ptr %f9, align 4
  store i32 %fh, ptr %f10, align 4
  store i32 %damping, ptr %f11, align 4
  store i32 %y_lvl, ptr %f12, align 4
  store i32 %uv_lvl, ptr %f13, align 4
  store i32 %y0, ptr %f14, align 4
  store i32 %y1, ptr %f15, align 4
  store i32 %mic, ptr %f16, align 4
  %is_w = icmp sgt i32 %ti, 0
  br i1 %is_w, label %do_sp, label %sp_n
do_sp:
  %pt = getelementptr inbounds [8 x ptr], ptr %tids, i64 0, i64 %ti64
  %_pc = call i32 @pthread_create(ptr %pt, ptr null, ptr @cdef_band_worker, ptr %tk)
  br label %sp_n
sp_n:
  %tin = add i32 %ti, 1
  %mc = icmp slt i32 %tin, 8
  br i1 %mc, label %sp_l, label %run0
run0:
  %tk0 = getelementptr inbounds [8 x %CdefBandTask], ptr %tasks, i64 0, i64 0
  %_r0 = call ptr @cdef_band_worker(ptr %tk0)
  br label %jn_l
jn_l:
  %ji = phi i32 [ 1, %run0 ], [ %jin, %jn_l ]
  %ji64 = zext i32 %ji to i64
  %pj = getelementptr inbounds [8 x ptr], ptr %tids, i64 0, i64 %ji64
  %tid = load ptr, ptr %pj, align 8
  %_pj = call i32 @pthread_join(ptr %tid, ptr null)
  %jin = add i32 %ji, 1
  %jc = icmp slt i32 %jin, 8
  br i1 %jc, label %jn_l, label %ret_mt
ret_mt:
  ret void
}
declare void @avm_v15_mc_8bit(ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_mc_prep_16bit(ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_avg_prep_8bit(ptr, i32, ptr, ptr, i32, i32)
declare void @avm_inter_reset_cdfs(ptr)
declare ptr @avm_mi_ptr(ptr, i32, i32)
declare void @avm_mi_fill_rect(ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_mi_fill_mv1(ptr, i32, i32, i32, i32, i32, i32)
declare void @avm_setup_ref_mv_list(ptr, i32, i32, i32, i32, i32, ptr, ptr)

; ============================================================================
; 1. Exact AVM v15.0.0 OBU_REGULAR_FRAME (INTER P-Frame) Header Writer
; ============================================================================

declare void @avm_v15_reset_core_cdf_counts(ptr)
declare void @avm_v15_reset_cdf_arr(ptr, i32, i32)
declare void @avm_inter_reset_cdf_counts(ptr)
declare ptr @avm_v15_get_pal_cdf(ptr)
declare void @avm_mt_deblock(ptr, ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32)
declare void @avm_mt_cdef(ptr, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, ptr, ptr, ptr, i32)

define internal void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %ref_frame) {
entry:
  %p_nt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %ntot = load i32, ptr %p_nt, align 4
  %nt_m1 = sub i32 %ntot, 1
  %n0_is_i = and i32 %n0_fl, 1
  %n1_is_i = and i32 %n1_fl, 1
  %n0_rf0 = lshr i32 %n0_fl, 2
  %n0_rf1 = and i32 %n0_rf0, 15
  %n0_ib  = icmp ne i32 %n0_is_i, 0
  %n0_hr  = and i1 %has_n0, %n0_ib
  %n1_rf0 = lshr i32 %n1_fl, 2
  %n1_rf1 = and i32 %n1_rf0, 15
  %n1_ib  = icmp ne i32 %n1_is_i, 0
  %n1_hr  = and i1 %has_n1, %n1_ib
  %n0_cp0 = and i32 %n0_fl, 1024
  %n0_isc = icmp ne i32 %n0_cp0, 0
  %n1_cp0 = and i32 %n1_fl, 1024
  %n1_isc = icmp ne i32 %n1_cp0, 0
  br label %sr_loop
sr_loop:
  %sri = phi i32 [ 0, %entry ], [ %sri_n, %sr_next ]
  %sr_d = icmp sge i32 %sri, %nt_m1
  br i1 %sr_d, label %sr_done, label %sr_body
sr_body:
  %sri_e1 = icmp eq i32 %sri, 1
  %sri_l1 = icmp slt i32 %sri, 1
  %aeq = icmp eq i32 %n0_rf1, %sri
  %agt = icmp sgt i32 %n0_rf1, %sri
  %leq = icmp eq i32 %n1_rf1, %sri
  %lgt = icmp sgt i32 %n1_rf1, %sri
  %ac_eq = and i1 %n0_hr, %aeq
  %lc_eq = and i1 %n1_hr, %leq
  %ac_gt = and i1 %n0_hr, %agt
  %lc_gt = and i1 %n1_hr, %lgt
  %ac_c1e0 = and i1 %n0_hr, %n0_isc
  %ac_c1e  = and i1 %ac_c1e0, %sri_e1
  %lc_c1e0 = and i1 %n1_hr, %n1_isc
  %lc_c1e  = and i1 %lc_c1e0, %sri_e1
  %ac_c1g  = and i1 %ac_c1e0, %sri_l1
  %lc_c1g  = and i1 %lc_c1e0, %sri_l1
  %tc0 = zext i1 %ac_eq to i32
  %tc1 = zext i1 %lc_eq to i32
  %tc2 = zext i1 %ac_c1e to i32
  %tc3 = zext i1 %lc_c1e to i32
  %this_c0 = add i32 %tc0, %tc1
  %this_c1 = add i32 %tc2, %tc3
  %this_c = add i32 %this_c0, %this_c1
  %nc0 = zext i1 %ac_gt to i32
  %nc1 = zext i1 %lc_gt to i32
  %nc2 = zext i1 %ac_c1g to i32
  %nc3 = zext i1 %lc_c1g to i32
  %next_c0 = add i32 %nc0, %nc1
  %next_c1 = add i32 %nc2, %nc3
  %next_c = add i32 %next_c0, %next_c1
  %c_eq = icmp eq i32 %this_c, %next_c
  %c_lt = icmp slt i32 %this_c, %next_c
  %rc0 = select i1 %c_lt, i32 0, i32 2
  %rctx = select i1 %c_eq, i32 1, i32 %rc0
  %sr_o0 = mul i32 %rctx, 36
  %sr_o1 = mul i32 %sri, 6
  %sr_o  = add i32 %sr_o0, %sr_o1
  %sr_64 = zext i32 %sr_o to i64
  %p_src = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 2, i64 %sr_64
  %is_hit = icmp eq i32 %ref_frame, %sri
  %sym    = zext i1 %is_hit to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sym, ptr %p_src, i32 2, i32 %upd)
  br i1 %is_hit, label %sr_done, label %sr_next
sr_next:
  %sri_n = add i32 %sri, 1
  br label %sr_loop
sr_done:
  ret void
}

define internal void @enc_write_comp01_refs(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl) {
entry:
  %p_nt = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %nt = load i32, ptr %p_nt, align 4
  %need = icmp sgt i32 %nt, 2
  br i1 %need, label %wr, label %done
wr:
  %pk = call i32 @avm_calc_comp01_ctxs(i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl)
  %c0 = and i32 %pk, 255
  %c1 = lshr i32 %pk, 8
  %c0_o = mul i32 %c0, 6
  %c0_64 = zext i32 %c0_o to i64
  %p_c0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 56, i64 %c0_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_c0, i32 2, i32 %upd)
  %p_rd0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 0
  %p_rd1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 1
  %rd0 = load i32, ptr %p_rd0, align 4
  %rd1 = load i32, ptr %p_rd1, align 4
  %d0 = icmp slt i32 %rd0, 0
  %d1 = icmp slt i32 %rd1, 0
  %dd = xor i1 %d0, %d1
  %dd_i = zext i1 %dd to i32
  %c1_i0 = shl i32 %c1, 1
  %c1_i = add i32 %c1_i0, %dd_i
  %c1_o = mul i32 %c1_i, 6
  %c1_64 = zext i32 %c1_o to i64
  %p_c1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 57, i64 %c1_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_c1, i32 2, i32 %upd)
  br label %done
done:
  ret void
}

define internal i32 @enc_calc_mode_ctx(i1 %has_a, i32 %afl, i1 %has_l, i32 %lfl, i32 %flb, i32 %far, i32 %rf) {
entry:
  %a_is_i = and i32 %afl, 1
  %a_rf0 = lshr i32 %afl, 2
  %a_rf1 = and i32 %a_rf0, 15
  %a_ib = icmp ne i32 %a_is_i, 0
  %a_hr = and i1 %has_a, %a_ib
  %l_is_i = and i32 %lfl, 1
  %l_rf0 = lshr i32 %lfl, 2
  %l_rf1 = and i32 %l_rf0, 15
  %l_ib = icmp ne i32 %l_is_i, 0
  %l_hr = and i1 %has_l, %l_ib
  %lb_i = and i32 %flb, 1
  %lb_r0 = lshr i32 %flb, 2
  %lb_r = and i32 %lb_r0, 15
  %lb_m0 = lshr i32 %flb, 6
  %lb_m = and i32 %lb_m0, 3
  %is_rf1 = icmp eq i32 %rf, 1
  %lb_c0 = and i32 %flb, 1024
  %lb_c1 = icmp ne i32 %lb_c0, 0
  %lb_c2 = and i1 %lb_c1, %is_rf1
  %lb_ok0 = icmp ne i32 %lb_i, 0
  %lb_ok1a = icmp eq i32 %lb_r, %rf
  %lb_ok1 = or i1 %lb_ok1a, %lb_c2
  %lb_mt = and i1 %lb_ok0, %lb_ok1
  %lb_m2 = icmp eq i32 %lb_m, 2
  %lb_nm = and i1 %lb_mt, %lb_m2
  %ar_i = and i32 %far, 1
  %ar_r0 = lshr i32 %far, 2
  %ar_r = and i32 %ar_r0, 15
  %ar_m0 = lshr i32 %far, 6
  %ar_m = and i32 %ar_m0, 3
  %ar_c0 = and i32 %far, 1024
  %ar_c1 = icmp ne i32 %ar_c0, 0
  %ar_c2 = and i1 %ar_c1, %is_rf1
  %ar_ok0 = icmp ne i32 %ar_i, 0
  %ar_ok1a = icmp eq i32 %ar_r, %rf
  %ar_ok1 = or i1 %ar_ok1a, %ar_c2
  %ar_mt = and i1 %ar_ok0, %ar_ok1
  %ar_m2 = icmp eq i32 %ar_m, 2
  %ar_nm = and i1 %ar_mt, %ar_m2
  %l0_m0 = lshr i32 %lfl, 6
  %l0_m = and i32 %l0_m0, 3
  %l0_c0 = and i32 %lfl, 1024
  %l0_c1 = icmp ne i32 %l0_c0, 0
  %l0_c2 = and i1 %l0_c1, %is_rf1
  %l0_ok1a = icmp eq i32 %l_rf1, %rf
  %l0_ok1 = or i1 %l0_ok1a, %l0_c2
  %l0_mt = and i1 %l_hr, %l0_ok1
  %l0_m2 = icmp eq i32 %l0_m, 2
  %l0_nm = and i1 %l0_mt, %l0_m2
  %a0_m0 = lshr i32 %afl, 6
  %a0_m = and i32 %a0_m0, 3
  %a0_c0 = and i32 %afl, 1024
  %a0_c1 = icmp ne i32 %a0_c0, 0
  %a0_c2 = and i1 %a0_c1, %is_rf1
  %a0_ok1a = icmp eq i32 %a_rf1, %rf
  %a0_ok1 = or i1 %a0_ok1a, %a0_c2
  %a0_mt = and i1 %a_hr, %a0_ok1
  %a0_m2 = icmp eq i32 %a0_m, 2
  %a0_nm = and i1 %a0_mt, %a0_m2
  %col_m = or i1 %lb_mt, %l0_mt
  %row_m = or i1 %ar_mt, %a0_mt
  %any_nm0 = or i1 %lb_nm, %ar_nm
  %any_nm1 = or i1 %l0_nm, %a0_nm
  %any_nm = or i1 %any_nm0, %any_nm1
  %cm_i = zext i1 %col_m to i32
  %rm_i = zext i1 %row_m to i32
  %nm_i = select i1 %any_nm, i32 2, i32 0
  %mctx0 = add i32 %cm_i, %rm_i
  %mode_ctx = add i32 %mctx0, %nm_i
  ret i32 %mode_ctx
}

define i64 @avm_v15_write_inter_hdr(ptr %out, i64 %cap, i32 %w, i32 %h,
                                    i32 %base_q, i32 %order_hint, i32 %rff, i32 %use_prev_cdf, i32 %show_frame, i32 %ref_mode) {
entry:
  %r = call i64 @avm_v15_write_inter_hdr_lr(ptr %out, i64 %cap, i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff, i32 %use_prev_cdf, i32 %show_frame, i32 %ref_mode, i32 0, ptr null, i32 0)
  ret i64 %r
}

define i64 @avm_v15_write_inter_hdr_lr(ptr %out, i64 %cap, i32 %w, i32 %h,
                                       i32 %base_q, i32 %order_hint, i32 %rff, i32 %use_prev_cdf, i32 %show_frame, i32 %ref_mode,
                                       i32 %ref_lr_cnt, ptr %lr_flt16, i32 %has_lr) {
entry:
  %bw = alloca %BitWriter, align 8
  call void @av2_bw_init(ptr %bw, ptr %out, i64 %cap)

  ; first_tile=1(1b), mfh_id=0(uvlc), sh_id=0(uvlc)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)

  ; OBU_REGULAR_FRAME: is_inter=1(1b), immediate_output=show_frame(1b), frame_size_override=0(1b), order_hint(8b)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bit(ptr %bw, i32 %show_frame)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  %oh8 = and i32 %order_hint, 255
  %oh64 = zext i32 %oh8 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %oh64, i32 8)

  ; When use_prev_cdf == 0: signal_primary_ref_frame=1, cfc=0, primary_ref_frame=7 (NONE)
  ; When use_prev_cdf == 1: signal_primary_ref_frame=0, cfc=0 (auto-derive INTER primary ref)
  ; When use_prev_cdf >= 2: signal_primary_ref_frame=1, cfc=0, primary_ref_frame=(use_prev_cdf - 2)
  %upc_is1 = icmp eq i32 %use_prev_cdf, 1
  br i1 %upc_is1, label %w_prf_auto, label %w_prf_expl
w_prf_auto:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_rff
w_prf_expl:
  %upc_ge2 = icmp sge i32 %use_prev_cdf, 2
  %prf_m2  = sub i32 %use_prev_cdf, 2
  %prf_v   = select i1 %upc_ge2, i32 %prf_m2, i32 7
  %prf_64  = zext i32 %prf_v to i64
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 %prf_64, i32 3)
  br label %w_rff
w_rff:

  ; refresh_frame_flags(8b)
  %rff8 = and i32 %rff, 255
  %rff64 = zext i32 %rff8 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %rff64, i32 8)

  ; use_ref_frame_mvs (1b, since seqhdr.ref_frame_mvs=1, sbsz=64x64 -> no sample_step bit)
  %em_u = load i32, ptr @enc_mfmv_use, align 4
  call void @av2_bw_write_bit(ptr %bw, i32 %em_u)

  ; allow_ibc=0(1b)
  call void @av2_bw_write_bit(ptr %bw, i32 0)

  ; fr_mv_precision: 1 (1b -> QPEL, mvp=2, prec=5)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  ; interp_filter: switchable=0(1b) + EIGHTTAP_REGULAR=00(2b)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)

  ; disable_cdf_update=0(1b)
  call void @av2_bw_write_bit(ptr %bw, i32 0)

  ; tile_info: uniform=1(1b), if sb_cols>1 write 0, if sb_rows>1 write 0 (1x1 tile)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  %w63 = add i32 %w, 63
  %sbc = lshr i32 %w63, 6
  %h63 = add i32 %h, 63
  %sbr = lshr i32 %h63, 6
  %mc  = icmp sgt i32 %sbc, 1
  br i1 %mc, label %w_tc0, label %chk_tr
w_tc0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %chk_tr
chk_tr:
  %mr  = icmp sgt i32 %sbr, 1
  br i1 %mr, label %w_tr_chk, label %w_quant
w_tr_chk:
  %use_mt = icmp sge i32 %sbr, 8
  br i1 %use_mt, label %w_tr_mt, label %w_tr0
w_tr0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_quant
w_tr_mt:
  call void @av2_bw_write_bits(ptr %bw, i64 7, i32 3)
  %gt8 = icmp sgt i32 %sbr, 8
  br i1 %gt8, label %w_tr_mt0, label %w_tr_ex
w_tr_mt0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_tr_ex
w_tr_ex:
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)
  call void @av2_bw_write_bits(ptr %bw, i64 3, i32 2)
  br label %w_quant

w_quant:
  %q64 = zext i32 %base_q to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %q64, i32 8)
  ; seg_en=0(1b), qm_en=0(1b), delta_q_present=0(1b if base_q != 0)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  %qnz = icmp ne i32 %base_q, 0
  br i1 %qnz, label %w_dq0, label %w_dbf
w_dq0:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_dbf

w_dbf:
  ; deblock: dby0=1, dby1=1, dbu=1, dbv=1, f_dqy0=0, f_dqy1=0, f_dqu=0, f_dqv=0 (8 bits: 0b11110000 = 240)
  call void @av2_bw_write_bits(ptr %bw, i64 240, i32 8)
  ; cdef: if cd_pk == 0 -> enabled=0(1b), else enabled=1(1b), damping-3=2(2b -> 5), n_strengths-1=0(3b -> 1), y_short=0+y_lvl(6b), uv_short=0+uv_lvl(6b)
  %cd_pk  = call i32 @avm_v15_calc_cdef_lvl(i32 %base_q)
  %cd_on  = icmp ne i32 %cd_pk, 0
  br i1 %cd_on, label %w_cdef_on, label %w_cdef_off
w_cdef_off:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_cdef_done
w_cdef_on:
  %cd_yl  = and i32 %cd_pk, 63
  %cd_ul0 = lshr i32 %cd_pk, 8
  %cd_ul  = and i32 %cd_ul0, 63
  %cd_yl64 = zext i32 %cd_yl to i64
  %cd_ul64 = zext i32 %cd_ul to i64
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 2, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 3)
  ; cdef.on_skiptx=0 (1b, adaptive per frame: INTER never blurs skipped static blocks!)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 %cd_yl64, i32 6)
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  call void @av2_bw_write_bits(ptr %bw, i64 %cd_ul64, i32 6)
  br label %w_cdef_done
w_cdef_done:
  ; Loop Restoration (NS_WIENER Y)
  call void @avm_v15_write_lr_hdr_y(ptr %bw, i32 %base_q, i32 1, i32 %ref_lr_cnt, ptr %lr_flt16, i32 %has_lr)
  ; tx_mode=0 (LARGEST, 1b), reference_mode=ref_mode (1b), skip_mode=ref_mode (1b), reduced_txtp_set=2 (2b -> 10)
  %rm_b3 = shl i32 %ref_mode, 3
  %sk_b2 = shl i32 %ref_mode, 2
  %mb5_0 = or i32 2, %rm_b3
  %mb5_32 = or i32 %mb5_0, %sk_b2
  %mb5_64 = zext i32 %mb5_32 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %mb5_64, i32 5)
  ; AV2 parse_tile_hdr (dav2d obu.c:2528): if n_tiles > 1 (sbr >= 8), write 1-bit have_tile_pos=0 before byte_align!
  %pf_mt_th = icmp sge i32 %sbr, 8
  br i1 %pf_mt_th, label %pf_wr_thp, label %pf_align
pf_wr_thp:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %pf_align
pf_align:
  call void @av2_bw_byte_align(ptr %bw)
  %hlen = call i64 @av2_bw_bytes_written(ptr %bw)
  ret i64 %hlen
}

; ============================================================================
; 2. Exact AVM v15.0.0 Shell MVD Encoder (Inverse of @avm_read_shell_mvd)
; ============================================================================

define internal void @avm_msac_enc_quniform(ptr %e, i32 %v, i32 %n) {
entry:
  %le1 = icmp sle i32 %n, 1
  br i1 %le1, label %done, label %enc
enc:
  %lz = call i32 @llvm.ctlz.i32(i32 %n, i1 true)
  %l  = sub i32 32, %lz
  %lm1 = sub i32 %l, 1
  %shl = shl i32 1, %l
  %m   = sub i32 %shl, %n
  %ltm = icmp slt i32 %v, %m
  br i1 %ltm, label %short_v, label %long_v
short_v:
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %v, i32 %lm1)
  ret void
long_v:
  %vm = add i32 %v, %m
  %hi = lshr i32 %vm, 1
  %lo = and i32 %vm, 1
  call void @avm_v15_msac_enc_literal(ptr %e, i32 %hi, i32 %lm1)
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %lo)
  ret void
done:
  ret void
}

; Encode (dr, dc) in 1/8-pel units (for prec=5/qpel, dr/dc are multiples of 2 -> lsb=1)
define void @avm_v15_write_shell_mvd_mag(ptr %ictx, ptr %e, i32 %prec, i32 %upd, i32 %dr, i32 %dc) {
entry:
  %nmvc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 6, i64 0
  %nmc  = add i32 %prec, 11
  %nmc0 = ashr i32 %nmc, 1
  %nmc1 = sub i32 %nmc, %nmc0
  %lsb  = sub i32 6, %prec

  %adr = call i32 @llvm.abs.i32(i32 %dr, i1 false)
  %adc = call i32 @llvm.abs.i32(i32 %dc, i1 false)
  %srow = lshr i32 %adr, %lsb
  %scol = lshr i32 %adc, %lsb
  %sidx = add i32 %srow, %scol

  ; Compute shell class sc and cls_off
  %lt2 = icmp slt i32 %sidx, 2
  br i1 %lt2, label %sc_small, label %sc_big
sc_small:
  br label %sc_ready
sc_big:
  %slz = call i32 @llvm.ctlz.i32(i32 %sidx, i1 true)
  %sc_b = sub i32 31, %slz
  %b_sh = shl i32 1, %sc_b
  %off_b = sub i32 %sidx, %b_sh
  br label %sc_ready
sc_ready:
  %sc      = phi i32 [ 0, %sc_small ], [ %sc_b, %sc_big ]
  %cls_off = phi i32 [ %sidx, %sc_small ], [ %off_b, %sc_big ]

  ; Encode shell_set
  %is_s1 = icmp sge i32 %sc, %nmc0
  %sset = zext i1 %is_s1 to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sset, ptr %nmvc, i32 2, i32 %upd)
  br i1 %is_s1, label %enc_s1, label %enc_s0

enc_s0:
  %c0_m = mul i32 %prec, 12
  %c0_o = add i32 %c0_m, 6
  %c0_64 = zext i32 %c0_o to i64
  %pc0 = getelementptr inbounds i16, ptr %nmvc, i64 %c0_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sc, ptr %pc0, i32 %nmc0, i32 %upd)
  br label %enc_off

enc_s1:
  %c1_m = mul i32 %prec, 12
  %c1_o = add i32 %c1_m, 90
  %c1_64 = zext i32 %c1_o to i64
  %pc1 = getelementptr inbounds i16, ptr %nmvc, i64 %c1_64
  %sc_rem = sub i32 %sc, %nmc0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sc_rem, ptr %pc1, i32 %nmc1, i32 %upd)
  br label %enc_off

enc_off:
  %o_lt2 = icmp slt i32 %sc, 2
  br i1 %o_lt2, label %off_low, label %chk_c2

off_low:
  %ol_m = mul i32 %sc, 6
  %ol_o = add i32 %ol_m, 180
  %ol_64 = zext i32 %ol_o to i64
  %pol = getelementptr inbounds i16, ptr %nmvc, i64 %ol_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cls_off, ptr %pol, i32 2, i32 %upd)
  br label %chk_sidx

chk_c2:
  %o_eq2 = icmp eq i32 %sc, 2
  br i1 %o_eq2, label %off_c2, label %off_other

off_c2:
  %pc2 = getelementptr inbounds i16, ptr %nmvc, i64 192
  %c2_gt0 = icmp sgt i32 %cls_off, 0
  %c2_b0 = zext i1 %c2_gt0 to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %c2_b0, ptr %pc2, i32 2, i32 %upd)
  br i1 %c2_gt0, label %c2_1, label %chk_sidx
c2_1:
  %c2_gt1 = icmp sgt i32 %cls_off, 1
  %c2_b1 = zext i1 %c2_gt1 to i32
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %c2_b1)
  br i1 %c2_gt1, label %c2_2, label %chk_sidx
c2_2:
  %c2_b2 = sub i32 %cls_off, 2
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %c2_b2)
  br label %chk_sidx

off_other:
  br label %oo_loop
oo_loop:
  %oi = phi i32 [ 0, %off_other ], [ %oi_n, %oo_body ]
  %ood = icmp sge i32 %oi, %sc
  br i1 %ood, label %chk_sidx, label %oo_body
oo_body:
  %oo_m = mul i32 %oi, 6
  %oo_o = add i32 %oo_m, 198
  %oo_64 = zext i32 %oo_o to i64
  %poo = getelementptr inbounds i16, ptr %nmvc, i64 %oo_64
  %ob0 = lshr i32 %cls_off, %oi
  %ob  = and i32 %ob0, 1
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ob, ptr %poo, i32 2, i32 %upd)
  %oi_n = add i32 %oi, 1
  br label %oo_loop

chk_sidx:
  %sidx_z = icmp sle i32 %sidx, 0
  br i1 %sidx_z, label %done, label %enc_col

enc_col:
  %max_pair = ashr i32 %sidx, 1
  %c_is_hi = icmp sgt i32 %scol, %max_pair
  %cbit = zext i1 %c_is_hi to i32
  %s_sub_c = sub i32 %sidx, %scol
  %pidx = select i1 %c_is_hi, i32 %s_sub_c, i32 %scol

  %has_pair = icmp sgt i32 %max_pair, 0
  br i1 %has_pair, label %tu_start, label %chk_cb

tu_start:
  %max_ib = call i32 @llvm.smin.i32(i32 %max_pair, i32 2)
  br label %tu_loop
tu_loop:
  %ti = phi i32 [ 0, %tu_start ], [ %ti_n, %tu_cont ]
  %tdone = icmp sge i32 %ti, %max_ib
  br i1 %tdone, label %tu_rem_chk, label %tu_body
tu_body:
  %tctx = call i32 @llvm.smin.i32(i32 %ti, i32 1)
  %tc_m = mul i32 %tctx, 6
  %tc_o = add i32 %tc_m, 294
  %tc_64 = zext i32 %tc_o to i64
  %ptc = getelementptr inbounds i16, ptr %nmvc, i64 %tc_64
  %gt_ti = icmp sgt i32 %pidx, %ti
  %tb = zext i1 %gt_ti to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %tb, ptr %ptc, i32 2, i32 %upd)
  br i1 %gt_ti, label %tu_cont, label %chk_cb
tu_cont:
  %ti_n = add i32 %ti, 1
  br label %tu_loop
tu_rem_chk:
  %gt2 = icmp sgt i32 %max_pair, 2
  %ge2 = icmp sge i32 %pidx, 2
  %need_q = and i1 %gt2, %ge2
  br i1 %need_q, label %tu_quni, label %chk_cb
tu_quni:
  %rem_v = sub i32 %pidx, 2
  %rem_n = sub i32 %max_pair, 1
  call void @avm_msac_enc_quniform(ptr %e, i32 %rem_v, i32 %rem_n)
  br label %chk_cb

chk_cb:
  %at_max = icmp eq i32 %pidx, %max_pair
  %sidx_ev0 = and i32 %sidx, 1
  %is_ev = icmp eq i32 %sidx_ev0, 0
  %skip_cb = and i1 %at_max, %is_ev
  br i1 %skip_cb, label %done, label %wr_cb
wr_cb:
  %cictx = call i32 @llvm.smin.i32(i32 %sc, i32 3)
  %ci_m = mul i32 %cictx, 6
  %ci_o = add i32 %ci_m, 306
  %ci_64 = zext i32 %ci_o to i64
  %pci = getelementptr inbounds i16, ptr %nmvc, i64 %ci_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cbit, ptr %pci, i32 2, i32 %upd)
  br label %done
done:
  ret void
}

define void @avm_v15_write_shell_mvd_signs(ptr %e, i32 %prec, i32 %dr, i32 %dc) {
entry:
  %lsb = sub i32 6, %prec
  %adr = call i32 @llvm.abs.i32(i32 %dr, i1 false)
  %adc = call i32 @llvm.abs.i32(i32 %dc, i1 false)
  %srow = lshr i32 %adr, %lsb
  %scol = lshr i32 %adc, %lsb
  %dr_nz = icmp ne i32 %srow, 0
  br i1 %dr_nz, label %wr_sr, label %chk_sc
wr_sr:
  %sr_b = icmp slt i32 %dr, 0
  %sr   = zext i1 %sr_b to i32
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %sr)
  br label %chk_sc
chk_sc:
  %dc_nz = icmp ne i32 %scol, 0
  br i1 %dc_nz, label %wr_sc, label %done
wr_sc:
  %sc_neg = icmp slt i32 %dc, 0
  %sc_i = zext i1 %sc_neg to i32
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %sc_i)
  br label %done
done:
  ret void
}

define void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 %prec, i32 %upd, i32 %dr, i32 %dc) {
entry:
  call void @avm_v15_write_shell_mvd_mag(ptr %ictx, ptr %e, i32 %prec, i32 %upd, i32 %dr, i32 %dc)
  call void @avm_v15_write_shell_mvd_signs(ptr %e, i32 %prec, i32 %dr, i32 %dc)
  ret void
}

; ============================================================================
; 3. Fast Multi-Scale Diamond + Qpel Motion Estimation (16x16)
; ============================================================================

; Generalized square-block SAD with configurable subsample step (1 for 8x8/16x16, 2 for 32x32/64x64)
; Returns normalized full-block SAD (scaled by step*step)
declare <16 x i16> @llvm.abs.v16i16(<16 x i16>, i1)
declare i16 @llvm.vector.reduce.add.v16i16(<16 x i16>)

define internal i32 @enc_sad_sq_raw(ptr %src, i32 %src_st, ptr %ref, i32 %ref_st,
                                    i32 %w, i32 %h, i32 %bx, i32 %by,
                                    i32 %dx, i32 %dy, i32 %bw, i32 %step) {
entry:
  %st_s = sext i32 %src_st to i64
  %st_r = sext i32 %ref_st to i64
  ; Fast NEON <16 x i8> SIMD path when in-bounds and bw >= 16!
  %rx_s = add i32 %bx, %dx
  %ry_s = add i32 %by, %dy
  %rx_e = add i32 %rx_s, %bw
  %ry_e = add i32 %ry_s, %bw
  %ib0 = icmp sge i32 %rx_s, 0
  %ib1 = icmp sge i32 %ry_s, 0
  %ib2 = icmp sle i32 %rx_e, %w
  %ib3 = icmp sle i32 %ry_e, %h
  %ib4 = icmp sge i32 %bw, 16
  %ib_a = and i1 %ib0, %ib1
  %ib_b = and i1 %ib2, %ib3
  %ib_c = and i1 %ib_a, %ib_b
  %use_simd = and i1 %ib_c, %ib4
  br i1 %use_simd, label %simd_init, label %scalar_init

simd_init:
  %s_by64 = sext i32 %by to i64
  %s_bx64 = sext i32 %bx to i64
  %s_ry64 = sext i32 %ry_s to i64
  %s_rx64 = sext i32 %rx_s to i64
  %s_off0 = mul i64 %s_by64, %st_s
  %s_off  = add i64 %s_off0, %s_bx64
  %r_off0 = mul i64 %s_ry64, %st_r
  %r_off  = add i64 %r_off0, %s_rx64
  %sp0 = getelementptr inbounds i8, ptr %src, i64 %s_off
  %rp0 = getelementptr inbounds i8, ptr %ref, i64 %r_off
  %step64 = sext i32 %step to i64
  %s_ystep = mul i64 %st_s, %step64
  %r_ystep = mul i64 %st_r, %step64
  br label %simd_y

simd_y:
  %sj = phi i32 [ 0, %simd_init ], [ %sjn, %simd_ye ]
  %sp_y = phi ptr [ %sp0, %simd_init ], [ %sp_yn, %simd_ye ]
  %rp_y = phi ptr [ %rp0, %simd_init ], [ %rp_yn, %simd_ye ]
  %ssad_y = phi i32 [ 0, %simd_init ], [ %ssad_x, %simd_ye ]
  br label %simd_x

simd_x:
  %si = phi i32 [ 0, %simd_y ], [ %sin, %simd_x ]
  %ssad_c = phi i32 [ %ssad_y, %simd_y ], [ %ssad_x, %simd_x ]
  %si64 = zext i32 %si to i64
  %ps_v = getelementptr inbounds i8, ptr %sp_y, i64 %si64
  %pr_v = getelementptr inbounds i8, ptr %rp_y, i64 %si64
  %vs16 = load <16 x i8>, ptr %ps_v, align 1
  %vr16 = load <16 x i8>, ptr %pr_v, align 1
  %vs_w = zext <16 x i8> %vs16 to <16 x i16>
  %vr_w = zext <16 x i8> %vr16 to <16 x i16>
  %vd_w = sub <16 x i16> %vs_w, %vr_w
  %va_w = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %vd_w, i1 false)
  %vsum16 = call i16 @llvm.vector.reduce.add.v16i16(<16 x i16> %va_w)
  %vsum32 = zext i16 %vsum16 to i32
  %ssad_x = add i32 %ssad_c, %vsum32
  %sin = add i32 %si, 16
  %sxc = icmp slt i32 %sin, %bw
  br i1 %sxc, label %simd_x, label %simd_ye

simd_ye:
  %sp_yn = getelementptr inbounds i8, ptr %sp_y, i64 %s_ystep
  %rp_yn = getelementptr inbounds i8, ptr %rp_y, i64 %r_ystep
  %sjn = add i32 %sj, %step
  %syc = icmp slt i32 %sjn, %bw
  br i1 %syc, label %simd_y, label %simd_done

simd_done:
  %s_scaled = mul i32 %ssad_x, %step
  ret i32 %s_scaled

scalar_init:
  %wm1  = sub i32 %w, 1
  %hm1  = sub i32 %h, 1
  br label %ly
ly:
  %j = phi i32 [ 0, %scalar_init ], [ %jn, %ly_e ]
  %sad_y = phi i32 [ 0, %scalar_init ], [ %sad_x, %ly_e ]
  %sy = add i32 %by, %j
  %ry0 = add i32 %sy, %dy
  %ry1 = call i32 @llvm.smax.i32(i32 %ry0, i32 0)
  %ry  = call i32 @llvm.smin.i32(i32 %ry1, i32 %hm1)
  %sy64 = sext i32 %sy to i64
  %ry64 = sext i32 %ry to i64
  %rs_row = mul i64 %sy64, %st_s
  %rr_row = mul i64 %ry64, %st_r
  br label %lx
lx:
  %i = phi i32 [ 0, %ly ], [ %in, %lx ]
  %sad_c = phi i32 [ %sad_y, %ly ], [ %sad_x, %lx ]
  %sx = add i32 %bx, %i
  %rx0 = add i32 %sx, %dx
  %rx1 = call i32 @llvm.smax.i32(i32 %rx0, i32 0)
  %rx  = call i32 @llvm.smin.i32(i32 %rx1, i32 %wm1)
  %sx64 = sext i32 %sx to i64
  %rx64 = sext i32 %rx to i64
  %is = add i64 %rs_row, %sx64
  %ir = add i64 %rr_row, %rx64
  %ps = getelementptr inbounds i8, ptr %src, i64 %is
  %pr = getelementptr inbounds i8, ptr %ref, i64 %ir
  %vs8 = load i8, ptr %ps, align 1
  %vr8 = load i8, ptr %pr, align 1
  %vs = zext i8 %vs8 to i32
  %vr = zext i8 %vr8 to i32
  %df = sub i32 %vs, %vr
  %ad = call i32 @llvm.abs.i32(i32 %df, i1 false)
  %sad_x = add i32 %sad_c, %ad
  %in = add i32 %i, %step
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %lx, label %ly_e
ly_e:
  %jn = add i32 %j, %step
  %yc = icmp slt i32 %jn, %bw
  br i1 %yc, label %ly, label %done
done:
  %st2 = mul i32 %step, %step
  %scaled = mul i32 %sad_x, %st2
  ret i32 %scaled
}

define internal i32 @enc_sad_sq_buf(ptr %src, i32 %src_st, i32 %bx, i32 %by, ptr %pred, i32 %bw) {
entry:
  %st_s = sext i32 %src_st to i64
  %ge16 = icmp sge i32 %bw, 16
  br i1 %ge16, label %bs_init, label %ly

bs_init:
  %by64_b = sext i32 %by to i64
  %bx64_b = sext i32 %bx to i64
  %so0 = mul i64 %by64_b, %st_s
  %so  = add i64 %so0, %bx64_b
  %sp0 = getelementptr inbounds i8, ptr %src, i64 %so
  %bw64_b = zext i32 %bw to i64
  br label %bs_y

bs_y:
  %bj = phi i32 [ 0, %bs_init ], [ %bjn, %bs_ye ]
  %bsp = phi ptr [ %sp0, %bs_init ], [ %bsp_n, %bs_ye ]
  %bpp = phi ptr [ %pred, %bs_init ], [ %bpp_n, %bs_ye ]
  %bs_sy = phi i32 [ 0, %bs_init ], [ %bs_sx, %bs_ye ]
  br label %bs_x

bs_x:
  %bi = phi i32 [ 0, %bs_y ], [ %bin, %bs_x ]
  %bs_sc = phi i32 [ %bs_sy, %bs_y ], [ %bs_sx, %bs_x ]
  %bi64 = zext i32 %bi to i64
  %p1 = getelementptr inbounds i8, ptr %bsp, i64 %bi64
  %p2 = getelementptr inbounds i8, ptr %bpp, i64 %bi64
  %v1 = load <16 x i8>, ptr %p1, align 1
  %v2 = load <16 x i8>, ptr %p2, align 1
  %w1 = zext <16 x i8> %v1 to <16 x i16>
  %w2 = zext <16 x i8> %v2 to <16 x i16>
  %wd = sub <16 x i16> %w1, %w2
  %wa = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %wd, i1 false)
  %ws = call i16 @llvm.vector.reduce.add.v16i16(<16 x i16> %wa)
  %ws32 = zext i16 %ws to i32
  %bs_sx = add i32 %bs_sc, %ws32
  %bin = add i32 %bi, 16
  %bxc = icmp slt i32 %bin, %bw
  br i1 %bxc, label %bs_x, label %bs_ye

bs_ye:
  %bsp_n = getelementptr inbounds i8, ptr %bsp, i64 %st_s
  %bpp_n = getelementptr inbounds i8, ptr %bpp, i64 %bw64_b
  %bjn = add i32 %bj, 1
  %byc = icmp slt i32 %bjn, %bw
  br i1 %byc, label %bs_y, label %bs_done

bs_done:
  ret i32 %bs_sx

ly:
  %j = phi i32 [ 0, %entry ], [ %jn, %ly_e ]
  %sad_y = phi i32 [ 0, %entry ], [ %sad_x, %ly_e ]
  %sy = add i32 %by, %j
  %sy64 = sext i32 %sy to i64
  %rs_row = mul i64 %sy64, %st_s
  %p_row = mul i32 %j, %bw
  br label %lx
lx:
  %i = phi i32 [ 0, %ly ], [ %in, %lx ]
  %sad_c = phi i32 [ %sad_y, %ly ], [ %sad_x, %lx ]
  %sx = add i32 %bx, %i
  %sx64 = sext i32 %sx to i64
  %is = add i64 %rs_row, %sx64
  %ps = getelementptr inbounds i8, ptr %src, i64 %is
  %pi = add i32 %p_row, %i
  %pi64 = zext i32 %pi to i64
  %pp = getelementptr inbounds i8, ptr %pred, i64 %pi64
  %vs8 = load i8, ptr %ps, align 1
  %vp8 = load i8, ptr %pp, align 1
  %vs = zext i8 %vs8 to i32
  %vp = zext i8 %vp8 to i32
  %df = sub i32 %vs, %vp
  %ad = call i32 @llvm.abs.i32(i32 %df, i1 false)
  %sad_x = add i32 %sad_c, %ad
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %lx, label %ly_e
ly_e:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bw
  br i1 %yc, label %ly, label %done
done:
  ret i32 %sad_x
}

@me_dx_tbl = private constant [8 x i32] [ i32 0, i32 0, i32 -1, i32 1, i32 -1, i32 1, i32 -1, i32 1 ], align 4
@me_dy_tbl = private constant [8 x i32] [ i32 -1, i32 1, i32 0, i32 0, i32 -1, i32 -1, i32 1, i32 1 ], align 4

; Fast multi-scale diamond full-pel + half-pel + qpel ME for square bw (8, 16, 32)
; Early-outs immediately if (0,0) or predictor SAD <= bw*bw*2!
define internal i32 @enc_me_search_sq(ptr %src, ptr %ref, i32 %st, i32 %w, i32 %h,
                                     i32 %bx, i32 %by, i32 %pmv_r, i32 %pmv_c,
                                     i32 %bw, ptr %out_r, ptr %out_c) {
entry:
  %tmp = alloca [1024 x i8], align 16
  %is_32 = icmp sge i32 %bw, 32
  %sstep = select i1 %is_32, i32 2, i32 1
  %area  = mul i32 %bw, %bw
  %sh_et = select i1 %is_32, i32 1, i32 0
  %early_th = lshr i32 %area, %sh_et ; avg SAD <= 1.0 per sampled pixel -> instant early-out!

  %s0 = call i32 @enc_sad_sq_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 0, i32 0, i32 %bw, i32 %sstep)
  %pr_i = ashr i32 %pmv_r, 3
  %pc_i = ashr i32 %pmv_c, 3
  %p_nz0 = icmp ne i32 %pr_i, 0
  %p_nz1 = icmp ne i32 %pc_i, 0
  %p_nz  = or i1 %p_nz0, %p_nz1
  br i1 %p_nz, label %chk_pred, label %after_pred

chk_pred:
  %p_min_y = sub i32 0, %by
  %p_max_y0 = sub i32 %h, %bw
  %p_max_y1 = sub i32 %p_max_y0, %by
  %p_max_y2 = sub i32 %p_max_y1, 1
  %p_max_y  = call i32 @llvm.smax.i32(i32 %p_max_y2, i32 %p_min_y)
  %p_min_x = sub i32 0, %bx
  %p_max_x0 = sub i32 %w, %bw
  %p_max_x1 = sub i32 %p_max_x0, %bx
  %p_max_x2 = sub i32 %p_max_x1, 1
  %p_max_x  = call i32 @llvm.smax.i32(i32 %p_max_x2, i32 %p_min_x)
  %pr_c0 = call i32 @llvm.smax.i32(i32 %pr_i, i32 %p_min_y)
  %pr_cl = call i32 @llvm.smin.i32(i32 %pr_c0, i32 %p_max_y)
  %pc_c0 = call i32 @llvm.smax.i32(i32 %pc_i, i32 %p_min_x)
  %pc_cl = call i32 @llvm.smin.i32(i32 %pc_c0, i32 %p_max_x)
  %sp = call i32 @enc_sad_sq_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %pc_cl, i32 %pr_cl, i32 %bw, i32 %sstep)
  %p_bet = icmp slt i32 %sp, %s0
  %ir_p = select i1 %p_bet, i32 %pr_cl, i32 0
  %ic_p = select i1 %p_bet, i32 %pc_cl, i32 0
  %bs_p = select i1 %p_bet, i32 %sp, i32 %s0
  br label %after_pred

after_pred:
  %ir0 = phi i32 [ 0, %entry ], [ %ir_p, %chk_pred ]
  %ic0 = phi i32 [ 0, %entry ], [ %ic_p, %chk_pred ]
  %bs0 = phi i32 [ %s0, %entry ], [ %bs_p, %chk_pred ]
  %is_early = icmp sle i32 %bs0, %early_th
  br i1 %is_early, label %early_ret, label %step_loop

early_ret:
  %er = shl i32 %ir0, 3
  %ec = shl i32 %ic0, 3
  store i32 %er, ptr %out_r, align 4
  store i32 %ec, ptr %out_c, align 4
  ret i32 %bs0

step_loop:
  ; Stage 1: 2D Coarse Grid Search around (ir0, ic0): dy in {-16,-8,0,+8,+16}, dx in {-24,-16,-8,0,+8,+16,+24}
  ; Eliminates local-minimum traps (e.g. step=32 jumping past true +8,+1 MV into uniform background!)
  %min_dy_g = sub i32 0, %by
  %max_dy0g = sub i32 %h, %bw
  %max_dy_g = sub i32 %max_dy0g, %by
  %min_dx_g = sub i32 0, %bx
  %max_dx0g = sub i32 %w, %bw
  %max_dx_g = sub i32 %max_dx0g, %bx
  %cstep_g  = shl i32 %sstep, 1
  br label %grid_y

grid_y:
  %gy   = phi i32 [ -16, %step_loop ], [ %gy_n, %grid_ye ]
  %br_y = phi i32 [ %ir0, %step_loop ], [ %br_x_e, %grid_ye ]
  %bc_y = phi i32 [ %ic0, %step_loop ], [ %bc_x_e, %grid_ye ]
  %bs_y = phi i32 [ 2147483647, %step_loop ], [ %bs_x_e, %grid_ye ]
  %gr0  = add i32 %ir0, %gy
  %gr_o0 = icmp slt i32 %gr0, %min_dy_g
  %gr_o1 = icmp sgt i32 %gr0, %max_dy_g
  %gr_oo = or i1 %gr_o0, %gr_o1
  br i1 %gr_oo, label %grid_ye, label %grid_x

grid_x:
  %gx   = phi i32 [ -24, %grid_y ], [ %gx_n, %grid_xn ]
  %br_x = phi i32 [ %br_y, %grid_y ], [ %br_x2, %grid_xn ]
  %bc_x = phi i32 [ %bc_y, %grid_y ], [ %bc_x2, %grid_xn ]
  %bs_x = phi i32 [ %bs_y, %grid_y ], [ %bs_x2, %grid_xn ]
  %gc0  = add i32 %ic0, %gx
  %gc_o0 = icmp slt i32 %gc0, %min_dx_g
  %gc_o1 = icmp sgt i32 %gc0, %max_dx_g
  %gc_oo = or i1 %gc_o0, %gc_o1
  br i1 %gc_oo, label %grid_xn, label %grid_eval

grid_eval:
  %gs   = call i32 @enc_sad_sq_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %gc0, i32 %gr0, i32 %bw, i32 %cstep_g)
  %g_bt = icmp slt i32 %gs, %bs_x
  %gbr  = select i1 %g_bt, i32 %gr0, i32 %br_x
  %gbc  = select i1 %g_bt, i32 %gc0, i32 %bc_x
  %gbs  = select i1 %g_bt, i32 %gs,  i32 %bs_x
  br label %grid_xn

grid_xn:
  %br_x2 = phi i32 [ %br_x, %grid_x ], [ %gbr, %grid_eval ]
  %bc_x2 = phi i32 [ %bc_x, %grid_x ], [ %gbc, %grid_eval ]
  %bs_x2 = phi i32 [ %bs_x, %grid_x ], [ %gbs, %grid_eval ]
  %gx_n  = add i32 %gx, 8
  %gx_c  = icmp sle i32 %gx_n, 24
  br i1 %gx_c, label %grid_x, label %grid_ye

grid_ye:
  %br_x_e = phi i32 [ %br_y, %grid_y ], [ %br_x2, %grid_xn ]
  %bc_x_e = phi i32 [ %bc_y, %grid_y ], [ %bc_x2, %grid_xn ]
  %bs_x_e = phi i32 [ %bs_y, %grid_y ], [ %bs_x2, %grid_xn ]
  %gy_n   = add i32 %gy, 8
  %gy_c   = icmp sle i32 %gy_n, 16
  br i1 %gy_c, label %grid_y, label %grid_reval

grid_reval:
  ; Re-evaluate best coarse-grid candidate at full sstep before fine 4 -> 2 -> 1 refinement
  %bs_gr = call i32 @enc_sad_sq_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %bc_x_e, i32 %br_x_e, i32 %bw, i32 %sstep)
  %gr_bt = icmp slt i32 %bs_gr, %bs0
  %fr0   = select i1 %gr_bt, i32 %br_x_e, i32 %ir0
  %fc0   = select i1 %gr_bt, i32 %bc_x_e, i32 %ic0
  %fs0   = select i1 %gr_bt, i32 %bs_gr,  i32 %bs0
  br label %fine_step

fine_step:
  %step = phi i32 [ 4, %grid_reval ], [ %step_n, %step_next ]
  %br_s = phi i32 [ %fr0, %grid_reval ], [ %br_dn, %step_next ]
  %bc_s = phi i32 [ %fc0, %grid_reval ], [ %bc_dn, %step_next ]
  %bs_s = phi i32 [ %fs0, %grid_reval ], [ %bs_dn, %step_next ]
  br label %dir_loop

dir_loop:
  %di = phi i32 [ 0, %fine_step ], [ %din, %dir_loop ]
  %br_d = phi i32 [ %br_s, %fine_step ], [ %br_dn, %dir_loop ]
  %bc_d = phi i32 [ %bc_s, %fine_step ], [ %bc_dn, %dir_loop ]
  %bs_d = phi i32 [ %bs_s, %fine_step ], [ %bs_dn, %dir_loop ]
  %di64 = zext i32 %di to i64
  %pdx = getelementptr inbounds [8 x i32], ptr @me_dx_tbl, i64 0, i64 %di64
  %pdy = getelementptr inbounds [8 x i32], ptr @me_dy_tbl, i64 0, i64 %di64
  %ddx = load i32, ptr %pdx, align 4
  %ddy = load i32, ptr %pdy, align 4
  %sdx = mul i32 %ddx, %step
  %sdy = mul i32 %ddy, %step
  %cr0 = add i32 %br_s, %sdy
  %cc0 = add i32 %bc_s, %sdx
  %cr1 = call i32 @llvm.smax.i32(i32 %cr0, i32 %min_dy_g)
  %cr  = call i32 @llvm.smin.i32(i32 %cr1, i32 %max_dy_g)
  %cc1 = call i32 @llvm.smax.i32(i32 %cc0, i32 %min_dx_g)
  %cc  = call i32 @llvm.smin.i32(i32 %cc1, i32 %max_dx_g)
  %cs  = call i32 @enc_sad_sq_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %cc, i32 %cr, i32 %bw, i32 %sstep)
  %c_bet = icmp slt i32 %cs, %bs_d
  %br_dn = select i1 %c_bet, i32 %cr, i32 %br_d
  %bc_dn = select i1 %c_bet, i32 %cc, i32 %bc_d
  %bs_dn = select i1 %c_bet, i32 %cs, i32 %bs_d
  %din = add i32 %di, 1
  %dc_c = icmp slt i32 %din, 8
  br i1 %dc_c, label %dir_loop, label %step_next

step_next:
  %step_n = lshr i32 %step, 1
  %more_s = icmp sgt i32 %step_n, 0
  br i1 %more_s, label %fine_step, label %subpel_init

subpel_init:
  %mr0 = shl i32 %br_dn, 3
  %mc0 = shl i32 %bc_dn, 3
  ; Skip subpel on 64x64 (tmp is 1024B) and near-exact 32x32 blocks (avg SAD <= 0.5 -> 512)
  %is_64 = icmp sge i32 %bw, 64
  %sm32  = icmp sle i32 %bs_dn, 512
  %sk32  = and i1 %is_32, %sm32
  %sk_sp = or i1 %is_64, %sk32
  br i1 %sk_sp, label %me_done_int, label %sp_step

me_done_int:
  store i32 %mr0, ptr %out_r, align 4
  store i32 %mc0, ptr %out_c, align 4
  ret i32 %bs_dn

sp_step:
  %sp_st = phi i32 [ 4, %subpel_init ], [ %sp_stn, %sp_next ]
  %sr_s  = phi i32 [ %mr0, %subpel_init ], [ %sr_dn, %sp_next ]
  %sc_s  = phi i32 [ %mc0, %subpel_init ], [ %sc_dn, %sp_next ]
  %ss_s  = phi i32 [ %bs_dn, %subpel_init ], [ %ss_dn, %sp_next ]
  br label %sp_dir

sp_dir:
  %sdi = phi i32 [ 0, %sp_step ], [ %sdin, %sp_dir ]
  %sr_d = phi i32 [ %sr_s, %sp_step ], [ %sr_dn, %sp_dir ]
  %sc_d = phi i32 [ %sc_s, %sp_step ], [ %sc_dn, %sp_dir ]
  %ss_d = phi i32 [ %ss_s, %sp_step ], [ %ss_dn, %sp_dir ]
  %sdi64 = zext i32 %sdi to i64
  %psdx = getelementptr inbounds [8 x i32], ptr @me_dx_tbl, i64 0, i64 %sdi64
  %psdy = getelementptr inbounds [8 x i32], ptr @me_dy_tbl, i64 0, i64 %sdi64
  %sddx = load i32, ptr %psdx, align 4
  %sddy = load i32, ptr %psdy, align 4
  %ssdx = mul i32 %sddx, %sp_st
  %ssdy = mul i32 %sddy, %sp_st
  %scr0 = add i32 %sr_s, %ssdy
  %scc0 = add i32 %sc_s, %ssdx
  %smin_y = shl i32 0, 3
  %smin_r0 = sub i32 0, %by
  %smin_r = shl i32 %smin_r0, 3
  %smax_r0 = sub i32 %h, %bw
  %smax_r1 = sub i32 %smax_r0, %by
  %smax_r2 = sub i32 %smax_r1, 1
  %smax_r3 = call i32 @llvm.smax.i32(i32 %smax_r2, i32 %smin_r0)
  %smax_r  = shl i32 %smax_r3, 3
  %smin_c0 = sub i32 0, %bx
  %smin_c = shl i32 %smin_c0, 3
  %smax_c0 = sub i32 %w, %bw
  %smax_c1 = sub i32 %smax_c0, %bx
  %smax_c2 = sub i32 %smax_c1, 1
  %smax_c3 = call i32 @llvm.smax.i32(i32 %smax_c2, i32 %smin_c0)
  %smax_c  = shl i32 %smax_c3, 3
  %scr1 = call i32 @llvm.smax.i32(i32 %scr0, i32 %smin_r)
  %scr  = call i32 @llvm.smin.i32(i32 %scr1, i32 %smax_r)
  %scc1 = call i32 @llvm.smax.i32(i32 %scc0, i32 %smin_c)
  %scc  = call i32 @llvm.smin.i32(i32 %scc1, i32 %smax_c)
  %scr16 = shl i32 %scr, 1
  %scc16 = shl i32 %scc, 1
  call void @avm_v15_mc_8bit(ptr %ref, i32 %st, i32 %w, i32 %h, ptr %tmp, i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %scr16, i32 %scc16, i32 0)
  %scs   = call i32 @enc_sad_sq_buf(ptr %src, i32 %st, i32 %bx, i32 %by, ptr %tmp, i32 %bw)
  %scs_b = add i32 %scs, 16
  %sc_bet = icmp slt i32 %scs_b, %ss_d
  %sr_dn = select i1 %sc_bet, i32 %scr, i32 %sr_d
  %sc_dn = select i1 %sc_bet, i32 %scc, i32 %sc_d
  %ss_dn = select i1 %sc_bet, i32 %scs, i32 %ss_d
  %sdin = add i32 %sdi, 1
  %sdc_c = icmp slt i32 %sdin, 4
  br i1 %sdc_c, label %sp_dir, label %sp_next

sp_next:
  %sp_stn = lshr i32 %sp_st, 1
  %sp_more = icmp sge i32 %sp_stn, 2
  br i1 %sp_more, label %sp_step, label %me_done

me_done:
  store i32 %sr_dn, ptr %out_r, align 4
  store i32 %sc_dn, ptr %out_c, align 4
  ret i32 %ss_dn
}

; ============================================================================
; 4. Exact AVM v15.0.0 Inter Block Encoder (16x16 leaf: SKIP / GLOBAL / NEAR / NEW)
; ============================================================================

; RD-aware inter skip check: returns 1 if all-zero OR if coding 1-3 tiny lvl=1 coeffs costs more R than D
define internal i32 @enc_rd_skip_y(ptr %q, i32 %n2, i32 %qstep) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %in, %next ]
  %nz = phi i32 [ 0, %entry ], [ %nzn, %next ]
  %i64 = zext i32 %i to i64
  %p = getelementptr inbounds i32, ptr %q, i64 %i64
  %v = load i32, ptr %p, align 4
  %is0 = icmp eq i32 %v, 0
  br i1 %is0, label %next, label %chk_v
chk_v:
  %av = call i32 @llvm.abs.i32(i32 %v, i1 false)
  %gt1 = icmp sgt i32 %av, 1
  br i1 %gt1, label %ret0, label %inc_nz
inc_nz:
  %nz1 = add i32 %nz, 1
  %gt3 = icmp sgt i32 %nz1, 3
  br i1 %gt3, label %ret0, label %next
next:
  %nzn = phi i32 [ %nz, %loop ], [ %nz1, %inc_nz ]
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, %n2
  br i1 %c, label %loop, label %done
done:
  %is_z = icmp eq i32 %nzn, 0
  br i1 %is_z, label %ret1, label %chk_rd
chk_rd:
  ; At qstep >= 1800 (q >= 134): skip if <= 2 single-level coeffs; at qstep >= 3200 (q >= 152): skip if <= 3
  %lim0 = icmp sge i32 %qstep, 3200
  %lim1 = icmp sge i32 %qstep, 1800
  %max_sk0 = select i1 %lim1, i32 2, i32 0
  %max_sk  = select i1 %lim0, i32 3, i32 %max_sk0
  %do_sk = icmp sle i32 %nzn, %max_sk
  %r_sk  = zext i1 %do_sk to i32
  ret i32 %r_sk
ret0:
  ret i32 0
ret1:
  ret i32 1
}

define internal i32 @enc_is_all_zero(ptr %q, i32 %n2) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %in, %next ]
  %i64 = zext i32 %i to i64
  %p = getelementptr inbounds i32, ptr %q, i64 %i64
  %v = load i32, ptr %p, align 4
  %nz = icmp ne i32 %v, 0
  br i1 %nz, label %ret0, label %next
next:
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, %n2
  br i1 %c, label %loop, label %ret1
ret0:
  ret i32 0
ret1:
  ret i32 1
}

define internal void @enc_inter_leaf(ptr %ictx, ptr %e,
                                     ptr %y_src, ptr %u_src, ptr %v_src,
                                     ptr %ref_y, ptr %ref_u, ptr %ref_v,
                                     ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0,
                                     i32 %mi_row, i32 %mi_col, i32 %bsl,
                                     i32 %has_pre, i32 %pre_r, i32 %pre_c, i32 %pre_sad) {
entry:
  %stk_r  = alloca [8 x i32], align 4
  %stk_c  = alloca [8 x i32], align 4
  %jstk0_r = alloca [8 x i32], align 4
  %jstk0_c = alloca [8 x i32], align 4
  %jstk1_r = alloca [8 x i32], align 4
  %jstk1_c = alloca [8 x i32], align 4
  %me_r_p = alloca i32, align 4
  %me_c_p = alloca i32, align 4
  %pred_y = alloca [1024 x i8], align 16
  %pred_u = alloca [256 x i8], align 16
  %pred_v = alloca [256 x i8], align 16
  %cp_ry  = alloca [1024 x i8], align 16
  %cp_ry0 = alloca [1024 x i8], align 16
  %cp_p0e = alloca [1024 x i16], align 16
  %cp_p1e = alloca [1024 x i16], align 16
  %qy     = alloca [1024 x i32], align 16
  %qu     = alloca [256 x i32], align 16
  %qv     = alloca [256 x i32], align 16
  %dq     = alloca [1024 x i32], align 16

  %p_core = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %core = load ptr, ptr %p_core, align 8
  %p_upd = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 28
  %upd = load i32, ptr %p_upd, align 4
  %p_mir = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %p_mic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mir = load i32, ptr %p_mir, align 4
  %mic = load i32, ptr %p_mic, align 4
  %p_w  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_h  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %p_ys = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %p_uvs = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %p_cy = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %p_cu = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %p_cv = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %fw  = load i32, ptr %p_w, align 4
  %fh  = load i32, ptr %p_h, align 4
  %ys  = load i32, ptr %p_ys, align 4
  %uvs = load i32, ptr %p_uvs, align 4
  %cy  = load ptr, ptr %p_cy, align 8
  %cu  = load ptr, ptr %p_cu, align 8
  %cv  = load ptr, ptr %p_cv, align 8
  %f38 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 38
  %qstep = load i32, ptr %f38, align 4

  %bw_mi = shl i32 1, %bsl
  %bw    = shl i32 4, %bsl
  %bw64  = zext i32 %bw to i64
  %c_bsl = sub i32 %bsl, 1
  %cbw   = lshr i32 %bw, 1
  %cbw64 = zext i32 %cbw to i64
  %bwm1  = sub i32 %bw_mi, 1

  ; Spatial neighbors (exact match with avm_v15_decode_block_inter!)
  %r_bot = add i32 %mi_row, %bwm1
  %c_rgt = add i32 %mi_col, %bwm1
  %f50_i = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  %r0_i  = load i32, ptr %f50_i, align 4
  %has_a = icmp sgt i32 %mi_row, %r0_i
  %has_l = icmp sgt i32 %mi_col, 0
  %in_bot = icmp slt i32 %r_bot, %mir
  %in_rgt = icmp slt i32 %c_rgt, %mic
  %ok_lb = and i1 %has_l, %in_bot
  %ok_ar = and i1 %has_a, %in_rgt

  br i1 %has_a, label %ld_a, label %no_a
ld_a:
  %rm1 = sub i32 %mi_row, 1
  %pa = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1, i32 %mi_col)
  %a_fl = load i32, ptr %pa, align 4
  br label %chk_l
no_a:
  br label %chk_l
chk_l:
  %afl = phi i32 [ %a_fl, %ld_a ], [ 0, %no_a ]
  br i1 %has_l, label %ld_l, label %no_l
ld_l:
  %cm1 = sub i32 %mi_col, 1
  %pl = call ptr @avm_mi_ptr(ptr %ictx, i32 %mi_row, i32 %cm1)
  %l_fl = load i32, ptr %pl, align 4
  br label %chk_lb
no_l:
  br label %chk_lb
chk_lb:
  %lfl = phi i32 [ %l_fl, %ld_l ], [ 0, %no_l ]
  br i1 %ok_lb, label %ld_lb, label %no_lb
ld_lb:
  %cm1_b = sub i32 %mi_col, 1
  %plb = call ptr @avm_mi_ptr(ptr %ictx, i32 %r_bot, i32 %cm1_b)
  %lb_fl = load i32, ptr %plb, align 4
  br label %chk_ar
no_lb:
  br label %chk_ar
chk_ar:
  %flb = phi i32 [ %lb_fl, %ld_lb ], [ 0, %no_lb ]
  br i1 %ok_ar, label %ld_ar, label %no_ar
ld_ar:
  %rm1_r = sub i32 %mi_row, 1
  %par = call ptr @avm_mi_ptr(ptr %ictx, i32 %rm1_r, i32 %c_rgt)
  %ar_fl = load i32, ptr %par, align 4
  br label %build_n2
no_ar:
  br label %build_n2

build_n2:
  %far = phi i32 [ %ar_fl, %ld_ar ], [ 0, %no_ar ]
  %n0_is_lb = and i1 %ok_lb, true
  %n0_no_lb = xor i1 %ok_lb, true
  %n0_is_ar = and i1 %n0_no_lb, %ok_ar
  %not_ar = xor i1 %ok_ar, true
  %n0_no_ar = and i1 %n0_no_lb, %not_ar
  %n0_is_l  = and i1 %n0_no_ar, %has_l
  %not_l = xor i1 %has_l, true
  %n0_no_l = and i1 %n0_no_ar, %not_l
  %n0_is_a = and i1 %n0_no_l, %has_a
  %has_n0_0 = or i1 %ok_lb, %ok_ar
  %has_n0_1 = or i1 %has_l, %has_a
  %has_n0 = or i1 %has_n0_0, %has_n0_1
  %n0_v0 = select i1 %n0_is_a, i32 %afl, i32 0
  %n0_v1 = select i1 %n0_is_l, i32 %lfl, i32 %n0_v0
  %n0_v2 = select i1 %n0_is_ar, i32 %far, i32 %n0_v1
  %n0_fl = select i1 %n0_is_lb, i32 %flb, i32 %n0_v2

  %n1_ar = and i1 %n0_is_lb, %ok_ar
  %n1_l0 = and i1 %n0_is_lb, %not_ar
  %n1_l1 = or i1 %n1_l0, %n0_is_ar
  %n1_l  = and i1 %n1_l1, %has_l
  %n1_a0 = and i1 %n1_l1, %not_l
  %n1_a1 = or i1 %n1_a0, %n0_is_l
  %n1_a  = and i1 %n1_a1, %has_a
  %has_n1_0 = or i1 %n1_ar, %n1_l
  %has_n1 = or i1 %has_n1_0, %n1_a
  %n1_v0 = select i1 %n1_a, i32 %afl, i32 0
  %n1_v1 = select i1 %n1_l, i32 %lfl, i32 %n1_v0
  %n1_fl = select i1 %n1_ar, i32 %far, i32 %n1_v1

  ; 1. Encode is_inter = 1
  %n0_is_i = and i32 %n0_fl, 1
  %n1_is_i = and i32 %n1_fl, 1
  %n0_intra = xor i32 %n0_is_i, 1
  %n1_intra = xor i32 %n1_is_i, 1
  %both_av = and i1 %has_n0, %has_n1
  %both_in = and i32 %n0_intra, %n1_intra
  %any_in = or i32 %n0_intra, %n1_intra
  %both_in_b = icmp ne i32 %both_in, 0
  %ctx_both = select i1 %both_in_b, i32 3, i32 %any_in
  %ctx_one = shl i32 %n0_intra, 1
  %ctx_e = select i1 %has_n0, i32 %ctx_one, i32 0
  %ii_ctx = select i1 %both_av, i32 %ctx_both, i32 %ctx_e
  %ii_o = mul i32 %ii_ctx, 6
  %ii_64 = zext i32 %ii_o to i64
  %p_iic = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 0, i64 %ii_64

  ; Compute mode_ctx & sk_ctx (shared by 64x64 skip and 8x8..32x32 paths)
  %n0_sk0 = lshr i32 %n0_fl, 1
  %n0_sk1 = and i32 %n0_sk0, 1
  %n0_sk = select i1 %has_n0, i32 %n0_sk1, i32 0
  %n1_sk0 = lshr i32 %n1_fl, 1
  %n1_sk1 = and i32 %n1_sk0, 1
  %n1_sk = select i1 %has_n1, i32 %n1_sk1, i32 0
  %sk_ctx = add i32 %n0_sk, %n1_sk
  %sk_o = mul i32 %sk_ctx, 6
  %sk_64 = zext i32 %sk_o to i64
  %p_skc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 1, i64 %sk_64
  %sk_ctx3 = add i32 %sk_ctx, 3
  %sk3_o   = mul i32 %sk_ctx3, 6
  %sk3_64  = zext i32 %sk3_o to i64
  %p_skc3  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 1, i64 %sk3_64
  %has_gld = icmp ne ptr %gld_y, null
  %rf_last = select i1 %has_gld, i32 %gld_is_r0, i32 0
  %rf_gld  = xor i32 %rf_last, 1

  %bx = shl i32 %mi_col, 2
  %by = shl i32 %mi_row, 2
  %uv_w = lshr i32 %fw, 1
  %uv_h = lshr i32 %fh, 1
  %cbx  = lshr i32 %bx, 1
  %cby  = lshr i32 %by, 1
  %ys64 = sext i32 %ys to i64
  %uvs64 = sext i32 %uvs to i64
  %by64 = zext i32 %by to i64
  %bx64 = zext i32 %bx to i64
  %yoff0 = mul i64 %by64, %ys64
  %yoff  = add i64 %yoff0, %bx64
  %pys = getelementptr inbounds i8, ptr %y_src, i64 %yoff
  %pyd = getelementptr inbounds i8, ptr %cy, i64 %yoff
  %cby64 = zext i32 %cby to i64
  %cbx64 = zext i32 %cbx to i64
  %uvoff0 = mul i64 %cby64, %uvs64
  %uvoff  = add i64 %uvoff0, %cbx64
  %pus = getelementptr inbounds i8, ptr %u_src, i64 %uvoff
  %pud = getelementptr inbounds i8, ptr %cu, i64 %uvoff
  %pvs = getelementptr inbounds i8, ptr %v_src, i64 %uvoff
  %pvd = getelementptr inbounds i8, ptr %cv, i64 %uvoff

  %p_rm_e = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 55
  %rm_e   = load i32, ptr %p_rm_e, align 4
  %has_cp_e = icmp ne i32 %rm_e, 0
  ; Precompute skip_mode CDF pointer (bit 13 = 8192 in mi_grid flags)
  %n0_sm0 = lshr i32 %n0_fl, 13
  %n0_sm1 = and i32 %n0_sm0, 1
  %n0_sm  = select i1 %has_n0, i32 %n0_sm1, i32 0
  %n1_sm0 = lshr i32 %n1_fl, 13
  %n1_sm1 = and i32 %n1_sm0, 1
  %n1_sm  = select i1 %has_n1, i32 %n1_sm1, i32 0
  %sm_ctx_e = add i32 %n0_sm, %n1_sm
  %sm_o_e   = mul i32 %sm_ctx_e, 6
  %sm_o64_e = zext i32 %sm_o_e to i64
  %p_smc_e  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 68, i64 %sm_o64_e
  %p_smdc_e = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 69, i64 0

  ; Fast 64x64 (bsl == 4) SKIP GLOBALMV / SKIP_MODE path!
  %is64_leaf = icmp eq i32 %bsl, 4
  br i1 %is64_leaf, label %fast_64_skip, label %regular_leaf

fast_64_skip:
  %s64_last0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 0, i32 0, i32 64, i32 2)
  br i1 %has_gld, label %f64_eval_gld, label %f64_no_gld

f64_eval_gld:
  %s64_gld0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 0, i32 0, i32 64, i32 2)
  br label %f64_have_sads

f64_no_gld:
  br label %f64_have_sads

f64_have_sads:
  %s64_gld_v = phi i32 [ %s64_gld0, %f64_eval_gld ], [ 2147483647, %f64_no_gld ]
  %s64_best_s = call i32 @llvm.smin.i32(i32 %s64_last0, i32 %s64_gld_v)
  br i1 %has_cp_e, label %f64_chk_comp, label %f64_single_pre

f64_chk_comp:
  %cp64_c = call i32 @avm_calc_comp_ctx(ptr %ictx, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl)
  %cp64_o = mul i32 %cp64_c, 6
  %cp64_o64 = zext i32 %cp64_o to i64
  %p_cp64 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 %cp64_o64
  ; On B-frames (skip_mode_enabled=1), test SKIP_MODE (jstk[0] compound) for 1-2 bit 64x64 skip!
  %c64_ok0 = icmp sle i32 %s64_last0, 4096
  %c64_ok1 = icmp sle i32 %s64_gld_v, 4096
  %c64_try = and i1 %c64_ok0, %c64_ok1
  br i1 %c64_try, label %f64_test_comp, label %f64_emit_comp0

f64_test_comp:
  call void @avm_setup_comp_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, ptr %jstk0_r, ptr %jstk0_c, ptr %jstk1_r, ptr %jstk1_c)
  %s64_r0 = load i32, ptr %jstk0_r, align 4
  %s64_c0 = load i32, ptr %jstk0_c, align 4
  %s64_r1 = load i32, ptr %jstk1_r, align 4
  %s64_c1 = load i32, ptr %jstk1_c, align 4
  %s64_r0_16 = shl i32 %s64_r0, 1
  %s64_c0_16 = shl i32 %s64_c0, 1
  %s64_r1_16 = shl i32 %s64_r1, 1
  %s64_c1_16 = shl i32 %s64_c1, 1
  %cp64_t0 = alloca [4096 x i8], align 16
  %cp64_t1 = alloca [4096 x i8], align 16
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp64_t0, i32 64, i32 64, i32 64, i32 %bx, i32 %by, i32 %s64_r0_16, i32 %s64_c0_16, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp64_t1, i32 64, i32 64, i32 64, i32 %bx, i32 %by, i32 %s64_r1_16, i32 %s64_c1_16, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp64_t0, i32 64, ptr %cp64_t1, i32 64, i32 64, i32 64)
  %s64_cp_full = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp64_t0, i32 64)
  %s64_best_b  = add i32 %s64_best_s, 384
  %pick_cp64   = icmp sle i32 %s64_cp_full, %s64_best_b
  br i1 %pick_cp64, label %f64_comp_gm, label %f64_emit_comp0

f64_emit_comp0:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_smc_e, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_iic, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_skc, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_cp64, i32 2, i32 %upd)
  br label %f64_single_pick

f64_single_pre:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_iic, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_skc, i32 2, i32 %upd)
  br label %f64_single_pick

f64_comp_gm:
  ; 64x64 AV2 SKIP_MODE (skip_mode=1, skip_txfm=1 @ ctx+3, drl_idx=0, ifilt=SHARP=2)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_smc_e, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_skc3, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_smdc_e, i32 2, i32 %upd)
  %cp64_p0 = alloca [4096 x i16], align 16
  %cp64_p1 = alloca [4096 x i16], align 16
  call void @avm_v15_mc_prep_16bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp64_p0, i32 64, i32 64, i32 %bx,  i32 %by,  i32 %s64_r0_16, i32 %s64_c0_16, i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %gld_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp64_p1, i32 64, i32 64, i32 %bx,  i32 %by,  i32 %s64_r1_16, i32 %s64_c1_16, i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %pyd, i32 %ys,  ptr %cp64_p0, ptr %cp64_p1, i32 64, i32 64)
  call void @avm_v15_mc_prep_16bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp64_p0, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %s64_r0,    i32 %s64_c0,    i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %gld_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp64_p1, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %s64_r1,    i32 %s64_c1,    i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %pud, i32 %uvs, ptr %cp64_p0, ptr %cp64_p1, i32 32, i32 32)
  call void @avm_v15_mc_prep_16bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp64_p0, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %s64_r0,    i32 %s64_c0,    i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %gld_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp64_p1, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %s64_r1,    i32 %s64_c1,    i32 2)
  call void @avm_v15_avg_prep_8bit(ptr %pvd, i32 %uvs, ptr %cp64_p0, ptr %cp64_p1, i32 32, i32 32)
  br label %f64_fin

f64_single_pick:
  ; Pick GOLDEN (ref=1) vs LAST (ref=0) for 64x64 SKIP so static background snaps to crisp ref!
  br i1 %has_gld, label %f64_chk_gld, label %f64_use_last

f64_chk_gld:
  %s64_gld_b = add i32 %s64_gld_v, 128
  %f64_pick_gld = icmp slt i32 %s64_gld_b, %s64_last0
  br i1 %f64_pick_gld, label %f64_gld_gm, label %f64_use_last

f64_gld_gm:
  %mctx_64g = call i32 @avm_calc_sngl_mode_ctx(i1 %has_a, i32 %afl, i1 %has_l, i32 %lfl, i32 %flb, i32 %far, i32 %rf_gld)
  %im_64g = mul i32 %mctx_64g, 7
  %im_64g64 = zext i32 %im_64g to i64
  %p_imc_64g = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3, i64 %im_64g64
  call void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %rf_gld)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_imc_64g, i32 3, i32 %upd)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %pyd, i32 %ys,  i32 64, i32 64, i32 %bx,  i32 %by,  i32 0, i32 0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pud, i32 %uvs, i32 32, i32 32, i32 %cbx, i32 %cby, i32 0, i32 0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pvd, i32 %uvs, i32 32, i32 32, i32 %cbx, i32 %cby, i32 0, i32 0, i32 0)
  %f64_fl_g0 = shl i32 %rf_gld, 2
  %f64_fl_g  = or i32 67, %f64_fl_g0
  br label %f64_fin

f64_use_last:
  %mctx_64l = call i32 @avm_calc_sngl_mode_ctx(i1 %has_a, i32 %afl, i1 %has_l, i32 %lfl, i32 %flb, i32 %far, i32 %rf_last)
  %im_64l = mul i32 %mctx_64l, 7
  %im_64l64 = zext i32 %im_64l to i64
  %p_imc_64l = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3, i64 %im_64l64
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %rf_last, ptr %stk_r, ptr %stk_c)
  %r64_r = load i32, ptr %stk_r, align 4
  %r64_c = load i32, ptr %stk_c, align 4
  %r64_ri = ashr i32 %r64_r, 3
  %r64_ci = ashr i32 %r64_c, 3
  %r64_nz0 = icmp ne i32 %r64_r, 0
  %r64_nz1 = icmp ne i32 %r64_c, 0
  %r64_nz_raw = or i1 %r64_nz0, %r64_nz1
  %r64_rx0 = add i32 %bx, %r64_ci
  %r64_ry0 = add i32 %by, %r64_ri
  %r64_rx1 = add i32 %r64_rx0, 64
  %r64_ry1 = add i32 %r64_ry0, 64
  %r64_ib0 = icmp sge i32 %r64_rx0, 0
  %r64_ib1 = icmp sge i32 %r64_ry0, 0
  %r64_ib2 = icmp slt i32 %r64_rx1, %fw
  %r64_ib3 = icmp slt i32 %r64_ry1, %fh
  %r64_iba = and i1 %r64_ib0, %r64_ib1
  %r64_ibb = and i1 %r64_ib2, %r64_ib3
  %r64_ib  = and i1 %r64_iba, %r64_ibb
  %r64_nz  = and i1 %r64_nz_raw, %r64_ib
  %has_p64 = icmp ne i32 %has_pre, 0
  br i1 %has_p64, label %f64_chk_new, label %f64_no_new

f64_chk_new:
  %p64_eq_0a = icmp eq i32 %pre_r, 0
  %p64_eq_0b = icmp eq i32 %pre_c, 0
  %p64_is_0  = and i1 %p64_eq_0a, %p64_eq_0b
  %p64_eq_na = icmp eq i32 %pre_r, %r64_r
  %p64_eq_nb = icmp eq i32 %pre_c, %r64_c
  %p64_is_n  = and i1 %p64_eq_na, %p64_eq_nb
  %p64_not_nw = or i1 %p64_is_0, %p64_is_n
  br i1 %p64_not_nw, label %f64_no_new, label %f64_new

f64_no_new:
  br i1 %r64_nz, label %f64_cmp, label %f64_gm

f64_cmp:
  %s64_r = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %r64_ci, i32 %r64_ri, i32 64, i32 2)
  %s64_rb = add i32 %s64_r, 256
  %use_n64 = icmp slt i32 %s64_rb, %s64_last0
  br i1 %use_n64, label %f64_near, label %f64_gm

f64_near:
  call void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %rf_last)
  br label %f64_nr_m
f64_nr_m:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_imc_64l, i32 3, i32 %upd)
  %do64_1 = mul i32 %mctx_64l, 6
  %do64_64 = zext i32 %do64_1 to i64
  %p_dc64 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %do64_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_dc64, i32 2, i32 %upd)
  %r64_r16 = shl i32 %r64_r, 1
  %r64_c16 = shl i32 %r64_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %pyd, i32 %ys,  i32 64, i32 64, i32 %bx,  i32 %by,  i32 %r64_r16, i32 %r64_c16, i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pud, i32 %uvs, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %r64_r,   i32 %r64_c,   i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pvd, i32 %uvs, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %r64_r,   i32 %r64_c,   i32 0)
  %f64_fl_n0 = shl i32 %rf_last, 2
  %f64_fl_n  = or i32 3, %f64_fl_n0
  br label %f64_fin

f64_gm:
  call void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %rf_last)
  br label %f64_gm_m
f64_gm_m:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_imc_64l, i32 3, i32 %upd)
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %pyd, i32 %ys,  i32 64, i32 64, i32 %bx,  i32 %by,  i32 0, i32 0, i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pud, i32 %uvs, i32 32, i32 32, i32 %cbx, i32 %cby, i32 0, i32 0, i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pvd, i32 %uvs, i32 32, i32 32, i32 %cbx, i32 %cby, i32 0, i32 0, i32 0)
  %f64_fl_l0 = shl i32 %rf_last, 2
  %f64_fl_l  = or i32 67, %f64_fl_l0
  br label %f64_fin

f64_new:
  ; 64x64 SKIP NEWMV (captures panning camera / large moving objects in ~14 bits!)
  call void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %rf_last)
  br label %f64_nw_m
f64_nw_m:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 2, ptr %p_imc_64l, i32 3, i32 %upd)
  %do64_n1 = mul i32 %mctx_64l, 6
  %do64_n64 = zext i32 %do64_n1 to i64
  %p_dc64n = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %do64_n64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_dc64n, i32 2, i32 %upd)
  %dr64_n = sub i32 %pre_r, %r64_r
  %dc64_n = sub i32 %pre_c, %r64_c
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %dr64_n, i32 %dc64_n)
  %p64_r16 = shl i32 %pre_r, 1
  %p64_c16 = shl i32 %pre_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %pyd, i32 %ys,  i32 64, i32 64, i32 %bx,  i32 %by,  i32 %p64_r16, i32 %p64_c16, i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pud, i32 %uvs, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %pre_r,   i32 %pre_c,   i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pvd, i32 %uvs, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %pre_r,   i32 %pre_c,   i32 0)
  %f64_fl_w0 = shl i32 %rf_last, 2
  %f64_fl_w  = or i32 131, %f64_fl_w0
  br label %f64_fin

f64_fin:
  %f64_fl   = phi i32 [ 9731, %f64_comp_gm ], [ %f64_fl_g, %f64_gld_gm ], [ %f64_fl_n, %f64_nr_m ], [ %f64_fl_l, %f64_gm_m ], [ %f64_fl_w, %f64_nw_m ]
  %f64_mvr  = phi i32 [ %s64_r0, %f64_comp_gm ], [ 0, %f64_gld_gm ], [ %r64_r, %f64_nr_m ], [ 0, %f64_gm_m ], [ %pre_r, %f64_nw_m ]
  %f64_mvc  = phi i32 [ %s64_c0, %f64_comp_gm ], [ 0, %f64_gld_gm ], [ %r64_c, %f64_nr_m ], [ 0, %f64_gm_m ], [ %pre_c, %f64_nw_m ]
  %f64_mv1r = phi i32 [ %s64_r1, %f64_comp_gm ], [ 0, %f64_gld_gm ], [ 0, %f64_nr_m ], [ 0, %f64_gm_m ], [ 0, %f64_nw_m ]
  %f64_mv1c = phi i32 [ %s64_c1, %f64_comp_gm ], [ 0, %f64_gld_gm ], [ 0, %f64_nr_m ], [ 0, %f64_gm_m ], [ 0, %f64_nw_m ]
  %cr64 = lshr i32 %mi_row, 1
  %cc64 = lshr i32 %mi_col, 1
  call void @avm_v15_clear_txb_ent(ptr %core, i32 0, i32 %mi_row, i32 %mi_col, i32 4)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 1, i32 %cr64, i32 %cc64, i32 3)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 2, i32 %cr64, i32 %cc64, i32 3)
  call void @avm_v15_set_part_ctx(ptr %core, i32 %mi_row, i32 %mi_col, i32 4)
  call void @avm_v15_mark_coded_and_dc(ptr %core, i32 %mi_row, i32 %mi_col, i32 4, i32 1)
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %f64_fl, i32 %f64_mvr, i32 %f64_mvc)
  %f64_is_cp = icmp eq i32 %f64_fl, 9731
  br i1 %f64_is_cp, label %f64_st_mv1, label %f64_ret
f64_st_mv1:
  call void @avm_mi_fill_mv1(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %f64_mv1r, i32 %f64_mv1c)
  br label %f64_ret
f64_ret:
  ret void

regular_leaf:
  ; 2. Build spatial MV reference stack & pick GLOBALMV(1) vs NEARMV(0) vs NEWMV(2)
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bw_mi, i32 %rf_last, ptr %stk_r, ptr %stk_c)
  %rmv_r = load i32, ptr %stk_r, align 4
  %rmv_c = load i32, ptr %stk_c, align 4
  %rmv_ri = ashr i32 %rmv_r, 3
  %rmv_ci = ashr i32 %rmv_c, 3
  %is32_l = icmp sge i32 %bw, 32
  %sstep_l = select i1 %is32_l, i32 2, i32 1
  %sad_gm = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 0, i32 0, i32 %bw, i32 %sstep_l)
  %rmv_nz0 = icmp ne i32 %rmv_r, 0
  %rmv_nz1 = icmp ne i32 %rmv_c, 0
  %rmv_nz_raw = or i1 %rmv_nz0, %rmv_nz1
  %rmv_rx0 = add i32 %bx, %rmv_ci
  %rmv_ry0 = add i32 %by, %rmv_ri
  %rmv_rx1 = add i32 %rmv_rx0, %bw
  %rmv_ry1 = add i32 %rmv_ry0, %bw
  %rmv_ib0 = icmp sge i32 %rmv_rx0, 0
  %rmv_ib1 = icmp sge i32 %rmv_ry0, 0
  %rmv_ib2 = icmp slt i32 %rmv_rx1, %fw
  %rmv_ib3 = icmp slt i32 %rmv_ry1, %fh
  %rmv_iba = and i1 %rmv_ib0, %rmv_ib1
  %rmv_ibb = and i1 %rmv_ib2, %rmv_ib3
  %rmv_ib  = and i1 %rmv_iba, %rmv_ibb
  %rmv_nz  = and i1 %rmv_nz_raw, %rmv_ib
  br i1 %rmv_nz, label %eval_near_sad, label %near_is_zero

eval_near_sad:
  %sad_nr_raw = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %rmv_ci, i32 %rmv_ri, i32 %bw, i32 %sstep_l)
  br label %chk_me_skip

near_is_zero:
  br label %chk_me_skip

chk_me_skip:
  %sad_near = phi i32 [ %sad_nr_raw, %eval_near_sad ], [ %sad_gm, %near_is_zero ]
  %sad_best0 = call i32 @llvm.smin.i32(i32 %sad_gm, i32 %sad_near)
  %use_pre = icmp ne i32 %has_pre, 0
  br i1 %use_pre, label %me_use_pre, label %chk_early_me

me_use_pre:
  br label %me_picked

chk_early_me:
  ; Early-skip full ME only when GLOBALMV or NEARMV already has avg SAD <= 1.0 per sampled pixel!
  %bw2_sk = mul i32 %bw, %bw
  %me_sksh = select i1 %is32_l, i32 1, i32 0
  %sk_thr = lshr i32 %bw2_sk, %me_sksh
  %do_skip_me = icmp sle i32 %sad_best0, %sk_thr
  br i1 %do_skip_me, label %me_early_done, label %run_full_me

me_early_done:
  %early_nr = icmp slt i32 %sad_near, %sad_gm
  %er_r = select i1 %early_nr, i32 %rmv_r, i32 0
  %er_c = select i1 %early_nr, i32 %rmv_c, i32 0
  br label %me_picked

run_full_me:
  %sad_me_f = call i32 @enc_me_search_sq(ptr %y_src, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %rmv_r, i32 %rmv_c, i32 %bw, ptr %me_r_p, ptr %me_c_p)
  %me_rf = load i32, ptr %me_r_p, align 4
  %me_cf = load i32, ptr %me_c_p, align 4
  br label %me_picked

me_picked:
  %me_r = phi i32 [ %pre_r, %me_use_pre ], [ %er_r, %me_early_done ], [ %me_rf, %run_full_me ]
  %me_c = phi i32 [ %pre_c, %me_use_pre ], [ %er_c, %me_early_done ], [ %me_cf, %run_full_me ]
  %sad_me = phi i32 [ %pre_sad, %me_use_pre ], [ %sad_best0, %me_early_done ], [ %sad_me_f, %run_full_me ]

  ; Lagrangian RD mode selection: GLOBALMV(1) vs NEARMV(0) vs NEWMV(2)
  ; lambda scales with qstep: newmv_pen = (qstep >> 6) * (bw >> 2) + bw * 2
  %lam_q = lshr i32 %qstep, 6
  %bw_q4 = lshr i32 %bw, 2
  %pen_n0 = mul i32 %lam_q, %bw_q4
  %pen_n1 = shl i32 %bw, 1
  %pen_new = add i32 %pen_n0, %pen_n1
  %pen_near = shl i32 %bw, 1
  %cost_gm = add i32 %sad_gm, 0
  %cost_near0 = add i32 %sad_near, %pen_near
  %cost_near = select i1 %rmv_nz, i32 %cost_near0, i32 2147483647
  %dr_new0 = sub i32 %me_r, %rmv_r
  %dc_new0 = sub i32 %me_c, %rmv_c
  %dr_new  = and i32 %dr_new0, -2
  %dc_new  = and i32 %dc_new0, -2
  %me_r_q  = add i32 %rmv_r, %dr_new
  %me_c_q  = add i32 %rmv_c, %dc_new
  %mr_z = icmp eq i32 %me_r_q, 0
  %mc_z = icmp eq i32 %me_c_q, 0
  %is_zero_mv = and i1 %mr_z, %mc_z
  %dr_z = icmp eq i32 %dr_new, 0
  %dc_z = icmp eq i32 %dc_new, 0
  %is_near_eq = and i1 %dr_z, %dc_z
  %not_new_ok = or i1 %is_zero_mv, %is_near_eq
  %cost_new0 = add i32 %sad_me, %pen_new
  %cost_new = select i1 %not_new_ok, i32 2147483647, i32 %cost_new0
  ; Pick min(cost_gm, cost_near, cost_new)
  %near_beats_gm = icmp slt i32 %cost_near, %cost_gm
  %best_c0 = select i1 %near_beats_gm, i32 %cost_near, i32 %cost_gm
  %best_m0 = select i1 %near_beats_gm, i32 0, i32 1
  %best_r0 = select i1 %near_beats_gm, i32 %rmv_r, i32 0
  %best_c0_mv = select i1 %near_beats_gm, i32 %rmv_c, i32 0
  %new_beats = icmp slt i32 %cost_new, %best_c0
  %best_c1 = select i1 %new_beats, i32 %cost_new, i32 %best_c0
  %mode_l = select i1 %new_beats, i32 2, i32 %best_m0
  %mv_r_l = select i1 %new_beats, i32 %me_r_q, i32 %best_r0
  %mv_c_l = select i1 %new_beats, i32 %me_c_q, i32 %best_c0_mv

  ; Compare ALTREF/GOLDEN (with full 2-ref ME!) against best LAST match
  br i1 %has_gld, label %reg_chk_gld, label %reg_ref_done

reg_chk_gld:
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bw_mi, i32 %rf_gld, ptr %stk_r, ptr %stk_c)
  %grmv_r = load i32, ptr %stk_r, align 4
  %grmv_c = load i32, ptr %stk_c, align 4
  %grmv_ri = ashr i32 %grmv_r, 3
  %grmv_ci = ashr i32 %grmv_c, 3
  %sad_g_gm = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 0, i32 0, i32 %bw, i32 %sstep_l)
  %g_nz0 = icmp ne i32 %grmv_r, 0
  %g_nz1 = icmp ne i32 %grmv_c, 0
  %g_nz_raw = or i1 %g_nz0, %g_nz1
  %g_rx0 = add i32 %bx, %grmv_ci
  %g_ry0 = add i32 %by, %grmv_ri
  %g_rx1 = add i32 %g_rx0, %bw
  %g_ry1 = add i32 %g_ry0, %bw
  %g_ib0 = icmp sge i32 %g_rx0, 0
  %g_ib1 = icmp sge i32 %g_ry0, 0
  %g_ib2 = icmp slt i32 %g_rx1, %fw
  %g_ib3 = icmp slt i32 %g_ry1, %fh
  %g_iba = and i1 %g_ib0, %g_ib1
  %g_ibb = and i1 %g_ib2, %g_ib3
  %g_ib  = and i1 %g_iba, %g_ibb
  %g_nz  = and i1 %g_nz_raw, %g_ib
  br i1 %g_nz, label %g_eval_nr, label %g_nr_z
g_eval_nr:
  %sad_g_nr0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %grmv_ci, i32 %grmv_ri, i32 %bw, i32 %sstep_l)
  br label %g_me_chk
g_nr_z:
  br label %g_me_chk
g_me_chk:
  %sad_g_nr = phi i32 [ %sad_g_nr0, %g_eval_nr ], [ %sad_g_gm, %g_nr_z ]
  %sad_g_b0 = call i32 @llvm.smin.i32(i32 %sad_g_gm, i32 %sad_g_nr)
  %g_bw2 = mul i32 %bw, %bw
  %g_sksh = select i1 %is32_l, i32 1, i32 0
  %g_skt = lshr i32 %g_bw2, %g_sksh
  %g_skip_me = icmp sle i32 %sad_g_b0, %g_skt
  br i1 %g_skip_me, label %g_me_early, label %g_me_full
g_me_early:
  %g_e_nr = icmp slt i32 %sad_g_nr, %sad_g_gm
  %g_er_r = select i1 %g_e_nr, i32 %grmv_r, i32 0
  %g_er_c = select i1 %g_e_nr, i32 %grmv_c, i32 0
  br label %g_me_done
g_me_full:
  %sad_g_mef = call i32 @enc_me_search_sq(ptr %y_src, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %grmv_r, i32 %grmv_c, i32 %bw, ptr %me_r_p, ptr %me_c_p)
  %g_me_rf = load i32, ptr %me_r_p, align 4
  %g_me_cf = load i32, ptr %me_c_p, align 4
  br label %g_me_done
g_me_done:
  %g_me_r = phi i32 [ %g_er_r, %g_me_early ], [ %g_me_rf, %g_me_full ]
  %g_me_c = phi i32 [ %g_er_c, %g_me_early ], [ %g_me_cf, %g_me_full ]
  %sad_g_me = phi i32 [ %sad_g_b0, %g_me_early ], [ %sad_g_mef, %g_me_full ]
  %cg_gm = add i32 %sad_g_gm, 0
  %cg_nr0 = add i32 %sad_g_nr, %pen_near
  %cg_nr = select i1 %g_nz, i32 %cg_nr0, i32 2147483647
  %dr_g_new0 = sub i32 %g_me_r, %grmv_r
  %dc_g_new0 = sub i32 %g_me_c, %grmv_c
  %dr_g_new  = and i32 %dr_g_new0, -2
  %dc_g_new  = and i32 %dc_g_new0, -2
  %g_me_rq   = add i32 %grmv_r, %dr_g_new
  %g_me_cq   = add i32 %grmv_c, %dc_g_new
  %g_mrz = icmp eq i32 %g_me_rq, 0
  %g_mcz = icmp eq i32 %g_me_cq, 0
  %g_zmv = and i1 %g_mrz, %g_mcz
  %g_drz = icmp eq i32 %dr_g_new, 0
  %g_dcz = icmp eq i32 %dc_g_new, 0
  %g_neq = and i1 %g_drz, %g_dcz
  %g_nnw = or i1 %g_zmv, %g_neq
  %cg_nw0 = add i32 %sad_g_me, %pen_new
  %cg_nw = select i1 %g_nnw, i32 2147483647, i32 %cg_nw0
  %g_nb_gm = icmp slt i32 %cg_nr, %cg_gm
  %gb_c0 = select i1 %g_nb_gm, i32 %cg_nr, i32 %cg_gm
  %gb_m0 = select i1 %g_nb_gm, i32 0, i32 1
  %gb_r0 = select i1 %g_nb_gm, i32 %grmv_r, i32 0
  %gb_c0m = select i1 %g_nb_gm, i32 %grmv_c, i32 0
  %g_nw_b = icmp slt i32 %cg_nw, %gb_c0
  %gb_c1 = select i1 %g_nw_b, i32 %cg_nw, i32 %gb_c0
  %mode_g = select i1 %g_nw_b, i32 2, i32 %gb_m0
  %mv_r_g = select i1 %g_nw_b, i32 %g_me_rq, i32 %gb_r0
  %mv_c_g = select i1 %g_nw_b, i32 %g_me_cq, i32 %gb_c0m
  %pick_gld = icmp slt i32 %gb_c1, %best_c1
  %gb_c1_fin = select i1 %pick_gld, i32 %gb_c1, i32 %best_c1
  br label %reg_ref_done

reg_ref_done:
  %use_gld = phi i1 [ false, %me_picked ], [ %pick_gld, %g_me_done ]
  %best_i_cost = phi i32 [ %best_c1, %me_picked ], [ %gb_c1_fin, %g_me_done ]
  %mode_gf = phi i32 [ 1, %me_picked ], [ %mode_g, %g_me_done ]
  %mvr_gf  = phi i32 [ 0, %me_picked ], [ %mv_r_g, %g_me_done ]
  %mvc_gf  = phi i32 [ 0, %me_picked ], [ %mv_c_g, %g_me_done ]
  %dr_gf   = phi i32 [ 0, %me_picked ], [ %dr_g_new, %g_me_done ]
  %dc_gf   = phi i32 [ 0, %me_picked ], [ %dc_g_new, %g_me_done ]
  %grmv_rf = phi i32 [ 0, %me_picked ], [ %grmv_r, %g_me_done ]
  %grmv_cf = phi i32 [ 0, %me_picked ], [ %grmv_c, %g_me_done ]

  ; Fast Intra Fallback check (is_inter = 0) when best inter cost is high (> 10 * bw * bw)
  %bw2_if = mul i32 %bw, %bw
  %if_thr = mul i32 %bw2_if, 10
  %try_intra = icmp sgt i32 %best_i_cost, %if_thr
  br i1 %try_intra, label %eval_intra_fb, label %emit_is_inter1

eval_intra_fb:
  ; Quick block variance around mean (proxy for DC intra SAD)
  br label %im_y
im_y:
  %imy = phi i32 [ 0, %eval_intra_fb ], [ %imyn, %im_ye ]
  %isum = phi i32 [ 0, %eval_intra_fb ], [ %isum_x, %im_ye ]
  %imy64 = zext i32 %imy to i64
  %im_r  = mul i64 %imy64, %ys64
  br label %im_x
im_x:
  %imx = phi i32 [ 0, %im_y ], [ %imxn, %im_x ]
  %isum_c = phi i32 [ %isum, %im_y ], [ %isum_x, %im_x ]
  %imx64 = zext i32 %imx to i64
  %ifb_o = add i64 %im_r, %imx64
  %im_p = getelementptr inbounds i8, ptr %pys, i64 %ifb_o
  %im_v8 = load i8, ptr %im_p, align 1
  %im_v = zext i8 %im_v8 to i32
  %isum_x = add i32 %isum_c, %im_v
  %imxn = add i32 %imx, 2
  %imxc = icmp slt i32 %imxn, %bw
  br i1 %imxc, label %im_x, label %im_ye
im_ye:
  %imyn = add i32 %imy, 2
  %imyc = icmp slt i32 %imyn, %bw
  br i1 %imyc, label %im_y, label %im_mean
im_mean:
  %im_cnt = lshr i32 %bw2_if, 2
  %im_avg = sdiv i32 %isum_x, %im_cnt
  br label %iv_y
iv_y:
  %ivy = phi i32 [ 0, %im_mean ], [ %ivyn, %iv_ye ]
  %ivad = phi i32 [ 0, %im_mean ], [ %ivad_x, %iv_ye ]
  %ivy64 = zext i32 %ivy to i64
  %iv_r  = mul i64 %ivy64, %ys64
  br label %iv_x
iv_x:
  %ivx = phi i32 [ 0, %iv_y ], [ %ivxn, %iv_x ]
  %ivad_c = phi i32 [ %ivad, %iv_y ], [ %ivad_x, %iv_x ]
  %ivx64 = zext i32 %ivx to i64
  %iv_o = add i64 %iv_r, %ivx64
  %iv_p = getelementptr inbounds i8, ptr %pys, i64 %iv_o
  %iv_v8 = load i8, ptr %iv_p, align 1
  %iv_v = zext i8 %iv_v8 to i32
  %iv_d = sub i32 %iv_v, %im_avg
  %iv_a = call i32 @llvm.abs.i32(i32 %iv_d, i1 false)
  %ivad_x = add i32 %ivad_c, %iv_a
  %ivxn = add i32 %ivx, 2
  %ivxc = icmp slt i32 %ivxn, %bw
  br i1 %ivxc, label %iv_x, label %iv_ye
iv_ye:
  %ivyn = add i32 %ivy, 2
  %ivyc = icmp slt i32 %ivyn, %bw
  br i1 %ivyc, label %iv_y, label %iv_cmp
iv_cmp:
  %intra_sad  = shl i32 %ivad_x, 2
  %intra_pen  = shl i32 %bw2_if, 1
  %intra_cost = add i32 %intra_sad, %intra_pen
  %pick_intra = icmp slt i32 %intra_cost, %best_i_cost
  br i1 %pick_intra, label %do_intra_fb, label %emit_is_inter1

do_intra_fb:
  br i1 %has_cp_e, label %intra_wr_skm0, label %intra_wr_ii0
intra_wr_skm0:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_smc_e, i32 2, i32 %upd)
  br label %intra_wr_ii0
intra_wr_ii0:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_iic, i32 2, i32 %upd)
  call void @enc_intra_leaf(ptr %core, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, i32 %mi_row, i32 %mi_col, i32 %bsl)
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bw_mi, i32 252, i32 0, i32 0)
  ret void

emit_is_inter1:
  %ref_frame = select i1 %use_gld, i32 %rf_gld, i32 %rf_last
  %mode = select i1 %use_gld, i32 %mode_gf, i32 %mode_l
  %mv_r = select i1 %use_gld, i32 %mvr_gf, i32 %mv_r_l
  %mv_c = select i1 %use_gld, i32 %mvc_gf, i32 %mv_c_l
  %dr_use = select i1 %use_gld, i32 %dr_gf, i32 %dr_new
  %dc_use = select i1 %use_gld, i32 %dc_gf, i32 %dc_new
  %use_ry = select i1 %use_gld, ptr %gld_y, ptr %ref_y
  %use_ru = select i1 %use_gld, ptr %gld_u, ptr %ref_u
  %use_rv = select i1 %use_gld, ptr %gld_v, ptr %ref_v
  %mode_ctx = call i32 @avm_calc_sngl_mode_ctx(i1 %has_a, i32 %afl, i1 %has_l, i32 %lfl, i32 %flb, i32 %far, i32 %ref_frame)
  %im_o = mul i32 %mode_ctx, 7
  %im_64 = zext i32 %im_o to i64
  %p_imc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3, i64 %im_64

  ; 3. Run exact 8-tap MC for Y (bw x bw), U (cbw x cbw), V (cbw x cbw)
  ;    When ref_mode == 1 (compound-enabled B-frame), also evaluate GLOBALMV_GLOBALMV compound avg!
  br i1 %has_cp_e, label %eval_reg_comp, label %run_single_mc

eval_reg_comp:
  %cp_sh32 = add i32 0, 0
  ; Setup joint compound MV list ONCE for SKIP_MODE (drl=0/1) AND joint compound modes (cm=2,4)
  call void @avm_setup_comp_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bw_mi, ptr %jstk0_r, ptr %jstk0_c, ptr %jstk1_r, ptr %jstk1_c)
  %jrm0_r = load i32, ptr %jstk0_r, align 4
  %jrm0_c = load i32, ptr %jstk0_c, align 4
  %jrm1_r = load i32, ptr %jstk1_r, align 4
  %jrm1_c = load i32, ptr %jstk1_c, align 4
  ; Candidate S0: AV2 SKIP_MODE drl=0 (cm=5): 1-2 bits header, SHARP filter (ifilt=2)!
  %s0_r0 = shl i32 %jrm0_r, 1
  %s0_c0 = shl i32 %jrm0_c, 1
  %s0_r1 = shl i32 %jrm1_r, 1
  %s0_c1 = shl i32 %jrm1_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_ry0, i32 %bw,  i32 %bw,  i32 %bw,  i32 %bx,  i32 %by,  i32 %s0_r0, i32 %s0_c0, i32 2)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_ry,  i32 %bw,  i32 %bw,  i32 %bw,  i32 %bx,  i32 %by,  i32 %s0_r1, i32 %s0_c1, i32 2)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bw)
  %sad_s0_raw = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw)
  %sad_s0_0   = lshr i32 %sad_s0_raw, %cp_sh32
  ; Give SKIP_MODE its true ~6-bit header savings bonus vs single-ref / normal compound
  %cost_s0    = sub i32 %sad_s0_0, %pen_near

  ; Candidate S1: AV2 SKIP_MODE drl=1 (cm=6) if jstk[1] != jstk[0]
  %p_j1r0 = getelementptr inbounds [8 x i32], ptr %jstk0_r, i64 0, i64 1
  %p_j1c0 = getelementptr inbounds [8 x i32], ptr %jstk0_c, i64 0, i64 1
  %p_j1r1 = getelementptr inbounds [8 x i32], ptr %jstk1_r, i64 0, i64 1
  %p_j1c1 = getelementptr inbounds [8 x i32], ptr %jstk1_c, i64 0, i64 1
  %j1_r0  = load i32, ptr %p_j1r0, align 4
  %j1_c0  = load i32, ptr %p_j1c0, align 4
  %j1_r1  = load i32, ptr %p_j1r1, align 4
  %j1_c1  = load i32, ptr %p_j1c1, align 4
  %j1_d0  = icmp ne i32 %j1_r0, %jrm0_r
  %j1_d1  = icmp ne i32 %j1_c0, %jrm0_c
  %j1_d2  = icmp ne i32 %j1_r1, %jrm1_r
  %j1_d3  = icmp ne i32 %j1_c1, %jrm1_c
  %j1_da  = or i1 %j1_d0, %j1_d1
  %j1_db  = or i1 %j1_d2, %j1_d3
  %try_s1 = or i1 %j1_da, %j1_db
  br i1 %try_s1, label %eval_cp_s1, label %after_cp_s1

eval_cp_s1:
  %s1_r0 = shl i32 %j1_r0, 1
  %s1_c0 = shl i32 %j1_c0, 1
  %s1_r1 = shl i32 %j1_r1, 1
  %s1_c1 = shl i32 %j1_c1, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %s1_r0, i32 %s1_c0, i32 2)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %s1_r1, i32 %s1_c1, i32 2)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bw)
  %sad_s1_raw = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw)
  %sad_s1_0   = lshr i32 %sad_s1_raw, %cp_sh32
  %pen_s1_b   = lshr i32 %pen_near, 1
  %cost_s1    = sub i32 %sad_s1_0, %pen_s1_b
  br label %after_cp_s1

after_cp_s1:
  %cost_s1_f = phi i32 [ 2147483647, %eval_reg_comp ], [ %cost_s1, %eval_cp_s1 ]
  %s1_bt_s0  = icmp slt i32 %cost_s1_f, %cost_s0
  %cp_cs     = select i1 %s1_bt_s0, i32 %cost_s1_f, i32 %cost_s0
  %cp_ms     = select i1 %s1_bt_s0, i32 6, i32 5
  %cp_r0_s   = select i1 %s1_bt_s0, i32 %j1_r0, i32 %jrm0_r
  %cp_c0_s   = select i1 %s1_bt_s0, i32 %j1_c0, i32 %jrm0_c
  %cp_r1_s   = select i1 %s1_bt_s0, i32 %j1_r1, i32 %jrm1_r
  %cp_c1_s   = select i1 %s1_bt_s0, i32 %j1_c1, i32 %jrm1_c

  ; Candidate A: GLOBALMV_GLOBALMV (cm=3) only if jstk[0] != (0,0)+(0,0)
  %s0_or0  = or i32 %jrm0_r, %jrm0_c
  %s0_or1  = or i32 %jrm1_r, %jrm1_c
  %s0_ora  = or i32 %s0_or0, %s0_or1
  %try_gm  = icmp ne i32 %s0_ora, 0
  br i1 %try_gm, label %eval_cp_gm, label %after_cp_gm

eval_cp_gm:
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_ry0, i32 %bw,  i32 %bw,  i32 %bw,  i32 %bx,  i32 %by,  i32 0, i32 0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_ry,  i32 %bw,  i32 %bw,  i32 %bw,  i32 %bx,  i32 %by,  i32 0, i32 0, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bw)
  %sad_cp_gm_raw = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw)
  %sad_cp_gm0    = lshr i32 %sad_cp_gm_raw, %cp_sh32
  %sad_cp_gm_v   = add i32 %sad_cp_gm0, %pen_near
  br label %after_cp_gm

after_cp_gm:
  %sad_cp_gm = phi i32 [ 2147483647, %after_cp_s1 ], [ %sad_cp_gm_v, %eval_cp_gm ]
  %gm_bt_s   = icmp slt i32 %sad_cp_gm, %cp_cs
  %cp_cg     = select i1 %gm_bt_s, i32 %sad_cp_gm, i32 %cp_cs
  %cp_mg     = select i1 %gm_bt_s, i32 3, i32 %cp_ms
  %cp_r0_g   = select i1 %gm_bt_s, i32 0, i32 %cp_r0_s
  %cp_c0_g   = select i1 %gm_bt_s, i32 0, i32 %cp_c0_s
  %cp_r1_g   = select i1 %gm_bt_s, i32 0, i32 %cp_r1_s
  %cp_c1_g   = select i1 %gm_bt_s, i32 0, i32 %cp_c1_s

  ; Candidate B: NEARMV_NEARMV (cm=0): mv0=(rmv_r, rmv_c), mv1=(grmv_rf, grmv_cf)
  %cn_r0 = icmp ne i32 %rmv_r, 0
  %cn_c0 = icmp ne i32 %rmv_c, 0
  %cn_r1 = icmp ne i32 %grmv_rf, 0
  %cn_c1 = icmp ne i32 %grmv_cf, 0
  %cn_0  = or i1 %cn_r0, %cn_c0
  %cn_1  = or i1 %cn_r1, %cn_c1
  %cn_nz = or i1 %cn_0, %cn_1
  br i1 %cn_nz, label %eval_cp_nn, label %after_cp_nn

eval_cp_nn:
  %cnn_r0 = shl i32 %rmv_r, 1
  %cnn_c0 = shl i32 %rmv_c, 1
  %cnn_r1 = shl i32 %grmv_rf, 1
  %cnn_c1 = shl i32 %grmv_cf, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %cnn_r0, i32 %cnn_c0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %cnn_r1, i32 %cnn_c1, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bw)
  %sad_cp_nn_raw = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw)
  %sad_cp_nn_v   = lshr i32 %sad_cp_nn_raw, %cp_sh32
  br label %after_cp_nn

after_cp_nn:
  %sad_cp_nn = phi i32 [ 2147483647, %after_cp_gm ], [ %sad_cp_nn_v, %eval_cp_nn ]
  %nn_bt_gm  = icmp slt i32 %sad_cp_nn, %cp_cg
  %cp_c0     = select i1 %nn_bt_gm, i32 %sad_cp_nn, i32 %cp_cg
  %cp_m0     = select i1 %nn_bt_gm, i32 0, i32 %cp_mg
  %cp_r0_0   = select i1 %nn_bt_gm, i32 %rmv_r, i32 %cp_r0_g
  %cp_c0_0   = select i1 %nn_bt_gm, i32 %rmv_c, i32 %cp_c0_g
  %cp_r1_0   = select i1 %nn_bt_gm, i32 %grmv_rf, i32 %cp_r1_g
  %cp_c1_0   = select i1 %nn_bt_gm, i32 %grmv_cf, i32 %cp_c1_g

  ; Candidate C: NEARMV_NEWMV (cm=1): mv0=(rmv_r, rmv_c), mv1=(mvr_gf, mvc_gf) when mode_gf == 2
  %try_cp_nw = icmp eq i32 %mode_gf, 2
  br i1 %try_cp_nw, label %eval_cp_nw, label %after_cp_nw

eval_cp_nw:
  %cnw_r0 = shl i32 %rmv_r, 1
  %cnw_c0 = shl i32 %rmv_c, 1
  %cnw_r1 = shl i32 %mvr_gf, 1
  %cnw_c1 = shl i32 %mvc_gf, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %cnw_r0, i32 %cnw_c0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %cnw_r1, i32 %cnw_c1, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bw)
  %sad_cp_nw_raw = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw)
  %sad_cp_nw_r   = lshr i32 %sad_cp_nw_raw, %cp_sh32
  %cost_cp_nw  = add i32 %sad_cp_nw_r, %pen_new
  br label %after_cp_nw

after_cp_nw:
  %cost_cp_nw_f = phi i32 [ 2147483647, %after_cp_nn ], [ %cost_cp_nw, %eval_cp_nw ]
  %nw_bt_c0 = icmp slt i32 %cost_cp_nw_f, %cp_c0
  %cp_c1    = select i1 %nw_bt_c0, i32 %cost_cp_nw_f, i32 %cp_c0
  %cp_m1    = select i1 %nw_bt_c0, i32 1, i32 %cp_m0
  %cp_r0_1  = select i1 %nw_bt_c0, i32 %rmv_r, i32 %cp_r0_0
  %cp_c0_1  = select i1 %nw_bt_c0, i32 %rmv_c, i32 %cp_c0_0
  %cp_r1_1  = select i1 %nw_bt_c0, i32 %mvr_gf, i32 %cp_r1_0
  %cp_c1_1  = select i1 %nw_bt_c0, i32 %mvc_gf, i32 %cp_c1_0

  ; Joint compound candidates D: NEWMV_NEARMV (cm=2) and E: NEWMV_NEWMV (cm=4)
  %is_ml2  = icmp eq i32 %mode_l, 2
  %is_mg2  = icmp eq i32 %mode_gf, 2
  %try_jnt = or i1 %is_ml2, %is_mg2
  br i1 %try_jnt, label %eval_cp_jnt, label %after_cp_jnt

eval_cp_jnt:
  %j_dr0_0 = sub i32 %mv_r_l, %jrm0_r
  %j_dc0_0 = sub i32 %mv_c_l, %jrm0_c
  %j_dr0_v = and i32 %j_dr0_0, -2
  %j_dc0_v = and i32 %j_dc0_0, -2
  %j_mv0r  = add i32 %jrm0_r, %j_dr0_v
  %j_mv0c  = add i32 %jrm0_c, %j_dc0_v
  %j_dr1_0 = sub i32 %mvr_gf, %jrm1_r
  %j_dc1_0 = sub i32 %mvc_gf, %jrm1_c
  %j_dr1_v = and i32 %j_dr1_0, -2
  %j_dc1_v = and i32 %j_dc1_0, -2
  %j_mv1r  = add i32 %jrm1_r, %j_dr1_v
  %j_mv1c  = add i32 %jrm1_c, %j_dc1_v
  ; Candidate D: NEWMV_NEARMV (cm=2): mv0=(j_mv0r, j_mv0c), mv1=(jrm1_r, jrm1_c)
  br i1 %is_ml2, label %eval_cp_wn, label %after_cp_wn

eval_cp_wn:
  %cwn_r0 = shl i32 %j_mv0r, 1
  %cwn_c0 = shl i32 %j_mv0c, 1
  %cwn_r1 = shl i32 %jrm1_r, 1
  %cwn_c1 = shl i32 %jrm1_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %cwn_r0, i32 %cwn_c0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %cwn_r1, i32 %cwn_c1, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bw)
  %sad_cp_wn_raw = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw)
  %sad_cp_wn_r   = lshr i32 %sad_cp_wn_raw, %cp_sh32
  %cost_cp_wn  = add i32 %sad_cp_wn_r, %pen_new
  br label %after_cp_wn

after_cp_wn:
  %cost_cp_wn_f = phi i32 [ 2147483647, %eval_cp_jnt ], [ %cost_cp_wn, %eval_cp_wn ]
  %wn_bt_c1 = icmp slt i32 %cost_cp_wn_f, %cp_c1
  %cp_c2    = select i1 %wn_bt_c1, i32 %cost_cp_wn_f, i32 %cp_c1
  %cp_m2    = select i1 %wn_bt_c1, i32 2, i32 %cp_m1
  %cp_r0_2  = select i1 %wn_bt_c1, i32 %j_mv0r, i32 %cp_r0_1
  %cp_c0_2  = select i1 %wn_bt_c1, i32 %j_mv0c, i32 %cp_c0_1
  %cp_r1_2  = select i1 %wn_bt_c1, i32 %jrm1_r, i32 %cp_r1_1
  %cp_c1_2  = select i1 %wn_bt_c1, i32 %jrm1_c, i32 %cp_c1_1

  ; Candidate E: NEWMV_NEWMV (cm=4): mv0=(j_mv0r, j_mv0c), mv1=(j_mv1r, j_mv1c)
  %cww_r0 = shl i32 %j_mv0r, 1
  %cww_c0 = shl i32 %j_mv0c, 1
  %cww_r1 = shl i32 %j_mv1r, 1
  %cww_c1 = shl i32 %j_mv1c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %cww_r0, i32 %cww_c0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bw, i32 %bx, i32 %by, i32 %cww_r1, i32 %cww_c1, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bw)
  %sad_cp_ww_raw = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw)
  %sad_cp_ww_r   = lshr i32 %sad_cp_ww_raw, %cp_sh32
  %pen_new_h   = lshr i32 %pen_new, 1
  %pen_ww      = add i32 %pen_new, %pen_new_h
  %cost_cp_ww  = add i32 %sad_cp_ww_r, %pen_ww
  %ww_bt_c2    = icmp slt i32 %cost_cp_ww, %cp_c2
  %cp_c3       = select i1 %ww_bt_c2, i32 %cost_cp_ww, i32 %cp_c2
  %cp_m3       = select i1 %ww_bt_c2, i32 4, i32 %cp_m2
  %cp_r0_3     = select i1 %ww_bt_c2, i32 %j_mv0r, i32 %cp_r0_2
  %cp_c0_3     = select i1 %ww_bt_c2, i32 %j_mv0c, i32 %cp_c0_2
  %cp_r1_3     = select i1 %ww_bt_c2, i32 %j_mv1r, i32 %cp_r1_2
  %cp_c1_3     = select i1 %ww_bt_c2, i32 %j_mv1c, i32 %cp_c1_2
  br label %after_cp_jnt

after_cp_jnt:
  %cp_best_c = phi i32 [ %cp_c1, %after_cp_nw ], [ %cp_c3, %after_cp_wn ]
  %cp_best_m = phi i32 [ %cp_m1, %after_cp_nw ], [ %cp_m3, %after_cp_wn ]
  %cp_mv0r   = phi i32 [ %cp_r0_1, %after_cp_nw ], [ %cp_r0_3, %after_cp_wn ]
  %cp_mv0c   = phi i32 [ %cp_c0_1, %after_cp_nw ], [ %cp_c0_3, %after_cp_wn ]
  %cp_mv1r   = phi i32 [ %cp_r1_1, %after_cp_nw ], [ %cp_r1_3, %after_cp_wn ]
  %cp_mv1c   = phi i32 [ %cp_c1_1, %after_cp_nw ], [ %cp_c1_3, %after_cp_wn ]
  %cp_jdr0   = phi i32 [ 0, %after_cp_nw ], [ %j_dr0_v, %after_cp_wn ]
  %cp_jdc0   = phi i32 [ 0, %after_cp_nw ], [ %j_dc0_v, %after_cp_wn ]
  %cp_jdr1   = phi i32 [ 0, %after_cp_nw ], [ %j_dr1_v, %after_cp_wn ]
  %cp_jdc1   = phi i32 [ 0, %after_cp_nw ], [ %j_dc1_v, %after_cp_wn ]
  %pick_cp = icmp sle i32 %cp_best_c, %best_i_cost
  br i1 %pick_cp, label %do_comp_uv, label %run_single_mc

do_comp_uv:
  %cp_is_skm = icmp sge i32 %cp_best_m, 5
  %cp_ifilt  = select i1 %cp_is_skm, i32 2, i32 0
  %cp_r0_16 = shl i32 %cp_mv0r, 1
  %cp_c0_16 = shl i32 %cp_mv0c, 1
  %cp_r1_16 = shl i32 %cp_mv1r, 1
  %cp_c1_16 = shl i32 %cp_mv1c, 1
  call void @avm_v15_mc_prep_16bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_p0e, i32 %bw,  i32 %bw,  i32 %bx,  i32 %by,  i32 %cp_r0_16, i32 %cp_c0_16, i32 %cp_ifilt)
  call void @avm_v15_mc_prep_16bit(ptr %gld_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_p1e, i32 %bw,  i32 %bw,  i32 %bx,  i32 %by,  i32 %cp_r1_16, i32 %cp_c1_16, i32 %cp_ifilt)
  call void @avm_v15_avg_prep_8bit(ptr %pred_y, i32 %bw, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bw)
  call void @avm_v15_mc_prep_16bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0e, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %cp_mv0r,  i32 %cp_mv0c,  i32 %cp_ifilt)
  call void @avm_v15_mc_prep_16bit(ptr %gld_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1e, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %cp_mv1r,  i32 %cp_mv1c,  i32 %cp_ifilt)
  call void @avm_v15_avg_prep_8bit(ptr %pred_u, i32 %cbw, ptr %cp_p0e, ptr %cp_p1e, i32 %cbw, i32 %cbw)
  call void @avm_v15_mc_prep_16bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0e, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %cp_mv0r,  i32 %cp_mv0c,  i32 %cp_ifilt)
  call void @avm_v15_mc_prep_16bit(ptr %gld_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1e, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %cp_mv1r,  i32 %cp_mv1c,  i32 %cp_ifilt)
  call void @avm_v15_avg_prep_8bit(ptr %pred_v, i32 %cbw, ptr %cp_p0e, ptr %cp_p1e, i32 %cbw, i32 %cbw)
  br label %mc_pred_ready

run_single_mc:
  %mv_r16 = shl i32 %mv_r, 1
  %mv_c16 = shl i32 %mv_c, 1
  call void @avm_v15_mc_8bit(ptr %use_ry, i32 %ys,  i32 %fw,   i32 %fh,   ptr %pred_y, i32 %bw,  i32 %bw,  i32 %bw,  i32 %bx,  i32 %by,  i32 %mv_r16, i32 %mv_c16, i32 0)
  call void @avm_v15_mc_8bit(ptr %use_ru, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pred_u, i32 %cbw, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %mv_r,   i32 %mv_c,   i32 0)
  call void @avm_v15_mc_8bit(ptr %use_rv, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pred_v, i32 %cbw, i32 %cbw, i32 %cbw, i32 %cbx, i32 %cby, i32 %mv_r,   i32 %mv_c,   i32 0)
  br label %mc_pred_ready

mc_pred_ready:
  %use_comp  = phi i1  [ true, %do_comp_uv ], [ false, %run_single_mc ]
  %cm_fin    = phi i32 [ %cp_best_m, %do_comp_uv ], [ 3, %run_single_mc ]
  %cm_mv0r_f = phi i32 [ %cp_mv0r, %do_comp_uv ], [ 0, %run_single_mc ]
  %cm_mv0c_f = phi i32 [ %cp_mv0c, %do_comp_uv ], [ 0, %run_single_mc ]
  %cm_mv1r_f = phi i32 [ %cp_mv1r, %do_comp_uv ], [ 0, %run_single_mc ]
  %cm_mv1c_f = phi i32 [ %cp_mv1c, %do_comp_uv ], [ 0, %run_single_mc ]
  %cm_jdr0_f = phi i32 [ %cp_jdr0, %do_comp_uv ], [ 0, %run_single_mc ]
  %cm_jdc0_f = phi i32 [ %cp_jdc0, %do_comp_uv ], [ 0, %run_single_mc ]
  %cm_jdr1_f = phi i32 [ %cp_jdr1, %do_comp_uv ], [ 0, %run_single_mc ]
  %cm_jdc1_f = phi i32 [ %cp_jdc1, %do_comp_uv ], [ 0, %run_single_mc ]

  ; 4. Forward DCT + Quantize Y, U, V to determine skip_txfm!
  %yn2  = mul i32 %bw, %bw
  %uvn2 = mul i32 %cbw, %cbw
  call void @enc_fwd_dct_quant_ex(ptr %pys, i32 %ys,  ptr %pred_y, i32 %bw,  i32 %bsl,   i32 %qstep, ptr %qy, i32 1)
  call void @enc_fwd_dct_quant_ex(ptr %pus, i32 %uvs, ptr %pred_u, i32 %cbw, i32 %c_bsl, i32 %qstep, ptr %qu, i32 1)
  call void @enc_fwd_dct_quant_ex(ptr %pvs, i32 %uvs, ptr %pred_v, i32 %cbw, i32 %c_bsl, i32 %qstep, ptr %qv, i32 1)
  %zy = call i32 @enc_rd_skip_y(ptr %qy, i32 %yn2, i32 %qstep)
  %zu = call i32 @enc_is_all_zero(ptr %qu, i32 %uvn2)
  %zv = call i32 @enc_is_all_zero(ptr %qv, i32 %uvn2)
  %zyu = and i32 %zy, %zu
  %skip_txfm = and i32 %zyu, %zv

  ; 5. Encode SKIP_MODE (cm_fin >= 5 -> already MC'd with SHARP filter, works for BOTH skip_txfm=0 and 1!)
  ;    else skip_mode=0 (if ref_mode==1) + is_inter=1 + skip_txfm + is_comp + single_ref/comp_mode
  %skm_picked = icmp sge i32 %cm_fin, 5
  %skm_go     = and i1 %use_comp, %skm_picked
  br i1 %skm_go, label %reg_emit_skm, label %reg_no_skm

reg_emit_skm:
  %skm_drl_e = sub i32 %cm_fin, 5
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_smc_e, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %skip_txfm, ptr %p_skc3, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %skm_drl_e, ptr %p_smdc_e, i32 2, i32 %upd)
  br label %copy_pred

reg_no_skm:
  br i1 %has_cp_e, label %reg_wr_skm0, label %reg_wr_ii1
reg_wr_skm0:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_smc_e, i32 2, i32 %upd)
  br label %reg_wr_ii1
reg_wr_ii1:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_iic, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %skip_txfm, ptr %p_skc, i32 2, i32 %upd)
  br i1 %has_cp_e, label %reg_wr_is_comp, label %reg_chk_sr

reg_wr_is_comp:
  %cp_rc = call i32 @avm_calc_comp_ctx(ptr %ictx, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl)
  %cp_ro = mul i32 %cp_rc, 6
  %cp_ro64 = zext i32 %cp_ro to i64
  %p_cpr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 %cp_ro64
  %cp_sym = zext i1 %use_comp to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cp_sym, ptr %p_cpr, i32 2, i32 %upd)
  br i1 %use_comp, label %reg_wr_comp_mode, label %reg_chk_sr

reg_wr_comp_mode:
  call void @enc_write_comp01_refs(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl)
  %cr_rc = call i32 @avm_calc_compref_ctx(i1 %has_a, i32 %afl, i1 %has_l, i32 %lfl, i1 %ok_lb, i32 %flb, i1 %ok_ar, i32 %far)
  %p_rd0_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 0
  %p_rd1_r = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 1
  %rd0_r = load i32, ptr %p_rd0_r, align 4
  %rd1_r = load i32, ptr %p_rd1_r, align 4
  %n_rd1_r = sub i32 0, %rd1_r
  %jr_neq = icmp ne i32 %rd0_r, %n_rd1_r
  %jr_ctx = zext i1 %jr_neq to i32
  %jr_o = mul i32 %jr_ctx, 6
  %jr_o64 = zext i32 %jr_o to i64
  %p_jr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 53, i64 %jr_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_jr, i32 2, i32 %upd)
  %cmr_o = mul i32 %cr_rc, 9
  %cmr_o64 = zext i32 %cmr_o to i64
  %p_cmr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 54, i64 %cmr_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cm_fin, ptr %p_cmr, i32 5, i32 %upd)
  %cm_is_gm_e = icmp eq i32 %cm_fin, 3
  br i1 %cm_is_gm_e, label %copy_pred, label %reg_wr_comp_drl

reg_wr_comp_drl:
  ; Write DRL0 (0) using cr_rc (max_drl_bits = 1)
  %cdo1 = mul i32 %cr_rc, 6
  %cdo64 = zext i32 %cdo1 to i64
  %p_cdc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %cdo64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_cdc, i32 2, i32 %upd)
  %cm_is_2drl_e = icmp sle i32 %cm_fin, 1
  br i1 %cm_is_2drl_e, label %reg_wr_comp_drl1, label %reg_wr_comp_jnt_mvd
reg_wr_comp_drl1:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_cdc, i32 2, i32 %upd)
  %cm_is_nw_e = icmp eq i32 %cm_fin, 1
  br i1 %cm_is_nw_e, label %reg_wr_comp_mvd1, label %copy_pred
reg_wr_comp_mvd1:
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %dr_gf, i32 %dc_gf)
  br label %copy_pred
reg_wr_comp_jnt_mvd:
  %cm_is_wn_e = icmp eq i32 %cm_fin, 2
  br i1 %cm_is_wn_e, label %reg_wr_comp_wn, label %reg_wr_comp_ww
reg_wr_comp_wn:
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %cm_jdr0_f, i32 %cm_jdc0_f)
  br label %copy_pred
reg_wr_comp_ww:
  call void @avm_v15_write_shell_mvd_mag(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %cm_jdr0_f, i32 %cm_jdc0_f)
  call void @avm_v15_write_shell_mvd_mag(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %cm_jdr1_f, i32 %cm_jdc1_f)
  call void @avm_v15_write_shell_mvd_signs(ptr %e, i32 5, i32 %cm_jdr0_f, i32 %cm_jdc0_f)
  call void @avm_v15_write_shell_mvd_signs(ptr %e, i32 5, i32 %cm_jdr1_f, i32 %cm_jdc1_f)
  br label %copy_pred

reg_chk_sr:
  call void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %ref_frame)
  br label %reg_wr_mode
reg_wr_mode:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %mode, ptr %p_imc, i32 3, i32 %upd)

  ; 7. Encode DRL (drl_idx = 0) + Shell MVD if NEWMV
  %is_gm_b = icmp eq i32 %mode, 1
  br i1 %is_gm_b, label %copy_pred, label %wr_drl

wr_drl:
  %do1 = mul i32 %mode_ctx, 6
  %do64 = zext i32 %do1 to i64
  %p_dc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %do64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_dc, i32 2, i32 %upd)
  %is_new_b = icmp eq i32 %mode, 2
  br i1 %is_new_b, label %wr_mvd, label %copy_pred

wr_mvd:
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %dr_use, i32 %dc_use)
  br label %copy_pred

copy_pred:
  %used_skm = phi i1 [ true, %reg_emit_skm ], [ false, %reg_wr_comp_mode ], [ false, %reg_wr_comp_drl1 ], [ false, %reg_wr_comp_mvd1 ], [ false, %reg_wr_comp_wn ], [ false, %reg_wr_comp_ww ], [ false, %reg_wr_mode ], [ false, %wr_drl ], [ false, %wr_mvd ]
  br label %cpy_y
cpy_y:
  %yj = phi i32 [ 0, %copy_pred ], [ %yjn, %cpy_y ]
  %yj64 = zext i32 %yj to i64
  %yd_r = mul i64 %yj64, %ys64
  %yd_p = getelementptr inbounds i8, ptr %pyd, i64 %yd_r
  %ys_r = mul i32 %yj, %bw
  %ys_r64 = zext i32 %ys_r to i64
  %ys_p = getelementptr inbounds [1024 x i8], ptr %pred_y, i64 0, i64 %ys_r64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %yd_p, ptr align 1 %ys_p, i64 %bw64, i1 false)
  %yjn = add i32 %yj, 1
  %yc_y = icmp slt i32 %yjn, %bw
  br i1 %yc_y, label %cpy_y, label %cpy_uv_i

cpy_uv_i:
  br label %cpy_uv
cpy_uv:
  %uj = phi i32 [ 0, %cpy_uv_i ], [ %ujn, %cpy_uv ]
  %uj64 = zext i32 %uj to i64
  %uv_r = mul i64 %uj64, %uvs64
  %ud_p = getelementptr inbounds i8, ptr %pud, i64 %uv_r
  %vd_p = getelementptr inbounds i8, ptr %pvd, i64 %uv_r
  %us_r = mul i32 %uj, %cbw
  %us_r64 = zext i32 %us_r to i64
  %us_p = getelementptr inbounds [256 x i8], ptr %pred_u, i64 0, i64 %us_r64
  %vs_p = getelementptr inbounds [256 x i8], ptr %pred_v, i64 0, i64 %us_r64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ud_p, ptr align 1 %us_p, i64 %cbw64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %vd_p, ptr align 1 %vs_p, i64 %cbw64, i1 false)
  %ujn = add i32 %uj, 1
  %uc_uv = icmp slt i32 %ujn, %cbw
  br i1 %uc_uv, label %cpy_uv, label %txb_chk

txb_chk:
  %cr = lshr i32 %mi_row, 1
  %cc = lshr i32 %mi_col, 1
  %is_sk = icmp ne i32 %skip_txfm, 0
  br i1 %is_sk, label %do_skip, label %do_txb

do_skip:
  call void @avm_v15_clear_txb_ent(ptr %core, i32 0, i32 %mi_row, i32 %mi_col, i32 %bsl)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 1, i32 %cr, i32 %cc, i32 %c_bsl)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 2, i32 %cr, i32 %cc, i32 %c_bsl)
  br label %fin_mi

do_txb:
  %p_itx = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %ey = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 0, i32 %mi_row, i32 %mi_col, i32 %bsl, ptr %qy, ptr %dq, i32 1, ptr %p_itx)
  %hy = icmp sgt i32 %ey, 0
  br i1 %hy, label %idct_y, label %txb_u
idct_y:
  %ey1 = icmp eq i32 %ey, 1
  br i1 %ey1, label %idct_ydc, label %idct_yfull
idct_ydc:
  %ydc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %ydc, ptr %pyd, i32 %ys, i32 %bsl)
  br label %txb_u
idct_yfull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pyd, i32 %ys, i32 %bsl)
  br label %txb_u

txb_u:
  %eu = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 1, i32 %cr, i32 %cc, i32 %c_bsl, ptr %qu, ptr %dq, i32 1, ptr null)
  %hu = icmp sgt i32 %eu, 0
  br i1 %hu, label %idct_u, label %txb_v
idct_u:
  %eu1 = icmp eq i32 %eu, 1
  br i1 %eu1, label %idct_udc, label %idct_ufull
idct_udc:
  %udc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %udc, ptr %pud, i32 %uvs, i32 %c_bsl)
  br label %txb_v
idct_ufull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pud, i32 %uvs, i32 %c_bsl)
  br label %txb_v

txb_v:
  %ev = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 2, i32 %cr, i32 %cc, i32 %c_bsl, ptr %qv, ptr %dq, i32 1, ptr null)
  %hv = icmp sgt i32 %ev, 0
  br i1 %hv, label %idct_v, label %fin_mi
idct_v:
  %ev1 = icmp eq i32 %ev, 1
  br i1 %ev1, label %idct_vdc, label %idct_vfull
idct_vdc:
  %vdc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %vdc, ptr %pvd, i32 %uvs, i32 %c_bsl)
  br label %fin_mi
idct_vfull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pvd, i32 %uvs, i32 %c_bsl)
  br label %fin_mi

fin_mi:
  call void @avm_v15_set_part_ctx(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bsl)
  call void @avm_v15_mark_coded_and_dc(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bsl, i32 1)
  %rf_mi = select i1 %use_comp, i32 0, i32 %ref_frame
  %md_mi = select i1 %use_comp, i32 0, i32 %mode
  %mr_mi = select i1 %use_comp, i32 %cm_mv0r_f, i32 %mv_r
  %mc_mi = select i1 %use_comp, i32 %cm_mv0c_f, i32 %mv_c
  %sk_sh = shl i32 %skip_txfm, 1
  %rf_sh = shl i32 %rf_mi, 2
  %md_sh = shl i32 %md_mi, 6
  %cm_is_1 = icmp eq i32 %cm_fin, 1
  %cm_is_2 = icmp eq i32 %cm_fin, 2
  %cm_is_4 = icmp eq i32 %cm_fin, 4
  %cp_sh0a = select i1 %cm_is_1, i32 5120, i32 1024
  %cp_sh0b = select i1 %cm_is_2, i32 3072, i32 %cp_sh0a
  %cp_sh0c = select i1 %cm_is_4, i32 7168, i32 %cp_sh0b
  %cp_sh0  = select i1 %used_skm, i32 9728, i32 %cp_sh0c
  %cp_sh   = select i1 %use_comp, i32 %cp_sh0, i32 0
  %fl0 = or i32 1, %sk_sh
  %fl1 = or i32 %fl0, %rf_sh
  %fl2 = or i32 %fl1, %md_sh
  %fl  = or i32 %fl2, %cp_sh
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bw_mi, i32 %fl, i32 %mr_mi, i32 %mc_mi)
  br i1 %use_comp, label %fin_st_mv1, label %fin_ret
fin_st_mv1:
  call void @avm_mi_fill_mv1(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bw_mi, i32 %cm_mv1r_f, i32 %cm_mv1c_f)
  br label %fin_ret
fin_ret:
  ret void
}

; ============================================================================
; 5. Adaptive Binary-Tree Partition Driver & Top-Level P-Frame Encoder API
; ============================================================================

@avm_ienc_bt_split_grp = private constant [25 x i8] [
  i8 0,  i8 0,  i8 10, i8 0,  i8 0,
  i8 0,  i8 0,  i8 1,  i8 12, i8 0,
  i8 11, i8 1,  i8 1,  i8 2,  i8 0,
  i8 0,  i8 14, i8 2,  i8 2,  i8 3,
  i8 0,  i8 0,  i8 15, i8 3,  i8 3
], align 1

@avm_ienc_bt_dir_grp = private constant [25 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 0, i8 1, i8 9, i8 0,
  i8 0, i8 2, i8 0, i8 1, i8 0,
  i8 0, i8 9, i8 2, i8 3, i8 4,
  i8 0, i8 0, i8 10, i8 5, i8 6
], align 1

define internal void @enc_bt_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e,
                                              ptr %y_src, ptr %u_src, ptr %v_src,
                                              ptr %ref_y, ptr %ref_u, ptr %ref_v,
                                              ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0,
                                              i32 %mi_row, i32 %mi_col,
                                              i32 %bw_l, i32 %bh_l) {
entry:
  %f36 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 36
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 37
  %f38 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 38
  %f39 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 39
  %f41 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 41
  %f34 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 34
  %f35 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 35
  %mic = load i32, ptr %f36, align 4
  %mir = load i32, ptr %f37, align 4
  %oob_r = icmp sge i32 %mi_row, %mir
  %oob_c = icmp sge i32 %mi_col, %mic
  %oob = or i1 %oob_r, %oob_c
  br i1 %oob, label %ret_now, label %chk_node

ret_now:
  ret void

chk_node:
  %qstep = load i32, ptr %f38, align 4
  %upd   = load i32, ptr %f39, align 4
  %ys    = load i32, ptr %f41, align 4
  %fw    = load i32, ptr %f34, align 4
  %fh    = load i32, ptr %f35, align 4
  %is_w0 = icmp eq i32 %bw_l, 0
  %is_h0 = icmp eq i32 %bh_l, 0
  %is_4x4 = and i1 %is_w0, %is_h0
  br i1 %is_4x4, label %do_leaf, label %calc_bounds

calc_bounds:
  %bw_m1 = sub i32 %bw_l, 1
  %bh_m1 = sub i32 %bh_l, 1
  %hw_mi = select i1 %is_w0, i32 0, i32 1
  %hw_sh = select i1 %is_w0, i32 0, i32 %bw_m1
  %hw_v  = shl i32 %hw_mi, %hw_sh
  %hh_mi = select i1 %is_h0, i32 0, i32 1
  %hh_sh = select i1 %is_h0, i32 0, i32 %bh_m1
  %hh_v  = shl i32 %hh_mi, %hh_sh
  %c_mid = add i32 %mi_col, %hw_v
  %r_mid = add i32 %mi_row, %hh_v
  %have_h = icmp slt i32 %c_mid, %mic
  %have_v = icmp slt i32 %r_mid, %mir
  %both_in = and i1 %have_h, %have_v

  %sha = select i1 %is_w0, i32 0, i32 %bw_m1
  %shl = select i1 %is_h0, i32 0, i32 %bh_m1
  %mc64 = sext i32 %mi_col to i64
  %pa = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 28, i64 %mc64
  %av8 = load i8, ptr %pa, align 1
  %av = zext i8 %av8 to i32
  %ab = lshr i32 %av, %sha
  %a1 = and i32 %ab, 1
  %lr = and i32 %mi_row, 63
  %lr64 = sext i32 %lr to i64
  %pl = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 29, i64 %lr64
  %lv8 = load i8, ptr %pl, align 1
  %lv = zext i8 %lv8 to i32
  %lb = lshr i32 %lv, %shl
  %l1 = and i32 %lb, 1
  %l2 = shl i32 %l1, 1
  %ctx1 = or i32 %l2, %a1

  %tidx0 = mul i32 %bw_l, 5
  %tidx  = add i32 %tidx0, %bh_l
  %tidx64 = zext i32 %tidx to i64

  br i1 %both_in, label %decide_split, label %forced_split

decide_split:
  %is_rect = icmp ne i32 %bw_l, %bh_l
  br i1 %is_rect, label %want_split_rect, label %chk_sq_sz

want_split_rect:
  %rect_v = icmp sgt i32 %bw_l, %bh_l
  %rect_dir = zext i1 %rect_v to i32
  br label %emit_split_sym

chk_sq_sz:
  %is64 = icmp eq i32 %bw_l, 4
  br i1 %is64, label %eval_64, label %chk_32

eval_64:
  ; Check if entire 64x64 block is inside frame AND static/smooth enough for 64x64 SKIP!
  %bx64 = shl i32 %mi_col, 2
  %by64 = shl i32 %mi_row, 2
  %ex64 = add i32 %bx64, 64
  %ey64 = add i32 %by64, 64
  %in64_x = icmp sle i32 %ex64, %fw
  %in64_y = icmp sle i32 %ey64, %fh
  %in64   = and i1 %in64_x, %in64_y
  br i1 %in64, label %eval_64_sad, label %want_split_sq

eval_64_sad:
  ; Check MAX of four 32x32 quadrants at (0,0) (since fast_64_skip emits GLOBALMV=(0,0)!)
  ; Note: enc_sad_sq_raw(..., 32, 2) sums 512 pixels per quadrant!
  %bx64_r = add i32 %bx64, 32
  %by64_b = add i32 %by64, 32
  %q00_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64,   i32 0, i32 0, i32 32, i32 2)
  %q01_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64,   i32 0, i32 0, i32 32, i32 2)
  %q10_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64_b, i32 0, i32 0, i32 32, i32 2)
  %q11_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64_b, i32 0, i32 0, i32 32, i32 2)
  %m0a = call i32 @llvm.smax.i32(i32 %q00_0, i32 %q01_0)
  %m0b = call i32 @llvm.smax.i32(i32 %q10_0, i32 %q11_0)
  %sad64_l = call i32 @llvm.smax.i32(i32 %m0a, i32 %m0b)
  %has_g64 = icmp ne ptr %gld_y, null
  br i1 %has_g64, label %eval_64_gld, label %eval_64_dec

eval_64_gld:
  %q00_g = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64,   i32 0, i32 0, i32 32, i32 2)
  %q01_g = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64,   i32 0, i32 0, i32 32, i32 2)
  %q10_g = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64_b, i32 0, i32 0, i32 32, i32 2)
  %q11_g = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64_b, i32 0, i32 0, i32 32, i32 2)
  %mga = call i32 @llvm.smax.i32(i32 %q00_g, i32 %q01_g)
  %mgb = call i32 @llvm.smax.i32(i32 %q10_g, i32 %q11_g)
  %maxq_g = call i32 @llvm.smax.i32(i32 %mga, i32 %mgb)
  %sad64_g = call i32 @llvm.smin.i32(i32 %sad64_l, i32 %maxq_g)
  br label %eval_64_dec

eval_64_dec:
  %sad64_0r = phi i32 [ %sad64_l, %eval_64_sad ], [ %sad64_g, %eval_64_gld ]
  ; Stay 64x64 SKIP (GLOBALMV 0,0) ONLY when all 4 quadrants <= 768 (avg SAD <= 1.50 on 512 sampled px)
  %stay64_0 = icmp sle i32 %sad64_0r, 768
  br i1 %stay64_0, label %want_leaf, label %want_split_sq

chk_32:
  %is32 = icmp eq i32 %bw_l, 3
  br i1 %is32, label %eval_32, label %chk_16

chk_16:
  %is16 = icmp eq i32 %bw_l, 2
  %low_q16 = icmp sle i32 %qstep, 1400
  %try_16 = and i1 %is16, %low_q16
  br i1 %try_16, label %eval_16, label %want_leaf

eval_16:
  %bx16 = shl i32 %mi_col, 2
  %by16 = shl i32 %mi_row, 2
  %ex16 = add i32 %bx16, 16
  %ey16 = add i32 %by16, 16
  %in16_x = icmp sle i32 %ex16, %fw
  %in16_y = icmp sle i32 %ey16, %fh
  %in16   = and i1 %in16_x, %in16_y
  br i1 %in16, label %eval_16_sad, label %want_leaf

eval_16_sad:
  %p16_r = alloca [8 x i32], align 4
  %p16_c = alloca [8 x i32], align 4
  %m16_r = alloca i32, align 4
  %m16_c = alloca i32, align 4
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 4, i32 4, i32 0, ptr %p16_r, ptr %p16_c)
  %pm16_r  = load i32, ptr %p16_r, align 4
  %pm16_c  = load i32, ptr %p16_c, align 4
  %pm16_ri = ashr i32 %pm16_r, 3
  %pm16_ci = ashr i32 %pm16_c, 3
  %s16_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx16, i32 %by16, i32 0, i32 0, i32 16, i32 1)
  %s16_n = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx16, i32 %by16, i32 %pm16_ci, i32 %pm16_ri, i32 16, i32 1)
  %s16_b0 = call i32 @llvm.smin.i32(i32 %s16_0, i32 %s16_n)
  ; Skip ME on 16x16 when avg SAD <= 2.0 (512 / 256 px)
  %s16_fast = icmp sle i32 %s16_b0, 512
  br i1 %s16_fast, label %e16_fast_hit, label %e16_run_me

e16_fast_hit:
  %e16_un = icmp slt i32 %s16_n, %s16_0
  %e16_fr = select i1 %e16_un, i32 %pm16_r, i32 0
  %e16_fc = select i1 %e16_un, i32 %pm16_c, i32 0
  br label %want_leaf

e16_run_me:
  %sad16 = call i32 @enc_me_search_sq(ptr %y_src, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx16, i32 %by16, i32 %pm16_r, i32 %pm16_c, i32 16, ptr %m16_r, ptr %m16_c)
  %m16_rv = load i32, ptr %m16_r, align 4
  %m16_cv = load i32, ptr %m16_c, align 4
  ; Split 16x16 -> 8x8 on sharp moving boundaries (avg SAD > 9.0 -> 2304, or > 6.0 on low-q anchors)
  %th16_0 = mul i32 %qstep, 3
  %th16_1 = call i32 @llvm.smax.i32(i32 %th16_0, i32 1536)
  %th16   = call i32 @llvm.smin.i32(i32 %th16_1, i32 2560)
  %stay16 = icmp sle i32 %sad16, %th16
  br i1 %stay16, label %want_leaf, label %want_split_sq

eval_32:
  %bx32 = shl i32 %mi_col, 2
  %by32 = shl i32 %mi_row, 2
  %ex32 = add i32 %bx32, 32
  %ey32 = add i32 %by32, 32
  %in32_x = icmp sle i32 %ex32, %fw
  %in32_y = icmp sle i32 %ey32, %fh
  %in32   = and i1 %in32_x, %in32_y
  br i1 %in32, label %eval_32_sad, label %want_split_sq

eval_32_sad:
  %p32_r = alloca [8 x i32], align 4
  %p32_c = alloca [8 x i32], align 4
  %m32_r = alloca i32, align 4
  %m32_c = alloca i32, align 4
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 8, i32 8, i32 0, ptr %p32_r, ptr %p32_c)
  %pm32_r = load i32, ptr %p32_r, align 4
  %pm32_c = load i32, ptr %p32_c, align 4
  %pm32_ri = ashr i32 %pm32_r, 3
  %pm32_ci = ashr i32 %pm32_c, 3
  %s32_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx32, i32 %by32, i32 0, i32 0, i32 32, i32 2)
  %s32_n = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx32, i32 %by32, i32 %pm32_ci, i32 %pm32_ri, i32 32, i32 2)
  %s32_b0 = call i32 @llvm.smin.i32(i32 %s32_0, i32 %s32_n)
  ; Note: enc_sad_sq_raw(..., 32, 2) sums 512 pixels! Skip ME only when avg SAD <= 1.25 (640 / 512 px)
  %s32_fast = icmp sle i32 %s32_b0, 640
  br i1 %s32_fast, label %e32_fast_hit, label %e32_run_me

e32_fast_hit:
  %e32_un = icmp slt i32 %s32_n, %s32_0
  %e32_fr = select i1 %e32_un, i32 %pm32_r, i32 0
  %e32_fc = select i1 %e32_un, i32 %pm32_c, i32 0
  br label %want_leaf

e32_run_me:
  %sad32 = call i32 @enc_me_search_sq(ptr %y_src, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx32, i32 %by32, i32 %pm32_r, i32 %pm32_c, i32 32, ptr %m32_r, ptr %m32_c)
  %m32_rv = load i32, ptr %m32_r, align 4
  %m32_cv = load i32, ptr %m32_c, align 4
  ; qstep-adaptive 32x32 -> 16x16 split (full-area 1024-px scaled SAD)
  %th32_0 = call i32 @llvm.smax.i32(i32 %qstep, i32 1280)
  %th32   = call i32 @llvm.smin.i32(i32 %th32_0, i32 2048)
  %stay32 = icmp sle i32 %sad32, %th32
  br i1 %stay32, label %want_leaf, label %want_split_sq

want_split_sq:
  br label %emit_split_sym

want_leaf:
  %wl_hp  = phi i32 [ 0, %eval_64_dec ], [ 0, %chk_16 ], [ 0, %eval_16 ], [ 1, %e16_fast_hit ], [ 1, %e16_run_me ], [ 1, %e32_fast_hit ], [ 1, %e32_run_me ]
  %wl_pr  = phi i32 [ 0, %eval_64_dec ], [ 0, %chk_16 ], [ 0, %eval_16 ], [ %e16_fr, %e16_fast_hit ], [ %m16_rv, %e16_run_me ], [ %e32_fr, %e32_fast_hit ], [ %m32_rv, %e32_run_me ]
  %wl_pc  = phi i32 [ 0, %eval_64_dec ], [ 0, %chk_16 ], [ 0, %eval_16 ], [ %e16_fc, %e16_fast_hit ], [ %m16_cv, %e16_run_me ], [ %e32_fc, %e32_fast_hit ], [ %m32_cv, %e32_run_me ]
  %wl_ps  = phi i32 [ 0, %eval_64_dec ], [ 0, %chk_16 ], [ 0, %eval_16 ], [ %s16_b0, %e16_fast_hit ], [ %sad16, %e16_run_me ], [ %s32_b0, %e32_fast_hit ], [ %sad32, %e32_run_me ]
  br label %emit_split_sym

emit_split_sym:
  %do_sp = phi i32 [ 1, %want_split_rect ], [ 1, %want_split_sq ], [ 0, %want_leaf ]
  %pref_dir = phi i32 [ %rect_dir, %want_split_rect ], [ 0, %want_split_sq ], [ 0, %want_leaf ]
  %em_hp = phi i32 [ 0, %want_split_rect ], [ 0, %want_split_sq ], [ %wl_hp, %want_leaf ]
  %em_pr = phi i32 [ 0, %want_split_rect ], [ 0, %want_split_sq ], [ %wl_pr, %want_leaf ]
  %em_pc = phi i32 [ 0, %want_split_rect ], [ 0, %want_split_sq ], [ %wl_pc, %want_leaf ]
  %em_ps = phi i32 [ 0, %want_split_rect ], [ 0, %want_split_sq ], [ %wl_ps, %want_leaf ]
  %psg = getelementptr inbounds [25 x i8], ptr @avm_ienc_bt_split_grp, i64 0, i64 %tidx64
  %sg8 = load i8, ptr %psg, align 1
  %sg  = zext i8 %sg8 to i32
  %sbase = shl i32 %sg, 2
  %sctx  = add i32 %sbase, %ctx1
  %soff  = mul i32 %sctx, 6
  %soff64 = sext i32 %soff to i64
  %scdf = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 0, i64 %soff64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %do_sp, ptr %scdf, i32 2, i32 %upd)
  %sp_b = icmp ne i32 %do_sp, 0
  br i1 %sp_b, label %wr_dir, label %do_leaf

forced_split:
  %f_v = icmp sgt i32 %bw_l, %bh_l
  %f_dir = zext i1 %f_v to i32
  br label %wr_dir

wr_dir:
  %dir_use = phi i32 [ %pref_dir, %emit_split_sym ], [ %f_dir, %forced_split ]
  %no_v = xor i1 %have_v, true
  %no_h = xor i1 %have_h, true
  %le_wh = icmp sle i32 %bw_l, %bh_l
  %ge_wh = icmp sge i32 %bw_l, %bh_l
  %fh_edge = and i1 %no_v, %le_wh
  %d_hw = sub i32 %bh_l, %bw_l
  %tall8 = icmp sge i32 %d_hw, 3
  %only_h0 = or i1 %fh_edge, %is_w0
  %only_h = or i1 %only_h0, %tall8
  br i1 %only_h, label %do_horz, label %chk_only_v

chk_only_v:
  %fv_edge = and i1 %no_h, %ge_wh
  %d_wh = sub i32 %bw_l, %bh_l
  %wide8 = icmp sge i32 %d_wh, 3
  %only_v0 = or i1 %fv_edge, %is_h0
  %only_v = or i1 %only_v0, %wide8
  br i1 %only_v, label %do_vert, label %msac_dir

msac_dir:
  %pdg = getelementptr inbounds [25 x i8], ptr @avm_ienc_bt_dir_grp, i64 0, i64 %tidx64
  %dg8 = load i8, ptr %pdg, align 1
  %dg  = zext i8 %dg8 to i32
  %dbase = shl i32 %dg, 2
  %dctx  = add i32 %dbase, %ctx1
  %doff  = mul i32 %dctx, 6
  %doff64 = sext i32 %doff to i64
  %dcdf = getelementptr inbounds i16, ptr %pdir_cdf, i64 %doff64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %dir_use, ptr %dcdf, i32 2, i32 %upd)
  %is_v = icmp ne i32 %dir_use, 0
  br i1 %is_v, label %do_vert, label %do_horz

do_horz:
  call void @enc_bt_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0, i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %bh_m1)
  call void @enc_bt_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0, i32 %r_mid,  i32 %mi_col, i32 %bw_l, i32 %bh_m1)
  ret void

do_vert:
  call void @enc_bt_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0, i32 %mi_row, i32 %mi_col, i32 %bw_m1, i32 %bh_l)
  call void @enc_bt_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0, i32 %mi_row, i32 %c_mid,  i32 %bw_m1, i32 %bh_l)
  ret void

do_leaf:
  %dl_hp = phi i32 [ 0, %chk_node ], [ %em_hp, %emit_split_sym ]
  %dl_pr = phi i32 [ 0, %chk_node ], [ %em_pr, %emit_split_sym ]
  %dl_pc = phi i32 [ 0, %chk_node ], [ %em_pc, %emit_split_sym ]
  %dl_ps = phi i32 [ 0, %chk_node ], [ %em_ps, %emit_split_sym ]
  call void @enc_inter_leaf(ptr %ictx, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0, i32 %mi_row, i32 %mi_col, i32 %bw_l, i32 %dl_hp, i32 %dl_pr, i32 %dl_pc, i32 %dl_ps)
  ret void
}

%PfTileTask = type {
  ptr, ptr, ptr, ; 0..2: y_src, u_src, v_src
  ptr, ptr, ptr, ; 3..5: ref_y, ref_u, ref_v
  ptr, ptr, ptr, ; 6..8: y_rec, u_rec, v_rec
  ptr,           ; 9: shared mi_grid (disjoint row bands per tile!)
  i32, i32, i32, i32, ; 10..13: w, h, base_q, order_hint
  i32, i32,      ; 14..15: r0_mi, r1_mi
  ptr, i64, i64, ; 16..18: out_buf, out_cap, out_len
  ptr, ptr,      ; 19..20: cdf_in (read-only), cdf_out (tile 0 save if rff!=0)
  ptr, ptr, ptr, i32, ; 21..24: gld_y, gld_u, gld_v, gld_is_r0
  i32, i32, i32  ; 25..27: rdist0, rdist1, ref_mode
}

define internal ptr @enc_pf_tile_worker(ptr %arg) {
entry:
  %p0  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 0
  %p1  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 1
  %p2  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 2
  %p3  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 3
  %p4  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 4
  %p5  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 5
  %p6  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 6
  %p7  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 7
  %p8  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 8
  %p9  = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 9
  %p10 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 10
  %p11 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 11
  %p12 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 12
  %p13 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 13
  %p14 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 14
  %p15 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 15
  %p16 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 16
  %p17 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 17
  %p18 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 18
  %p19 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 19
  %p20 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 20
  %p21 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 21
  %p22 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 22
  %p23 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 23
  %p24 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 24
  %p25 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 25
  %p26 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 26
  %p27 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 27

  %y_src  = load ptr, ptr %p0, align 8
  %u_src  = load ptr, ptr %p1, align 8
  %v_src  = load ptr, ptr %p2, align 8
  %ref_y  = load ptr, ptr %p3, align 8
  %ref_u  = load ptr, ptr %p4, align 8
  %ref_v  = load ptr, ptr %p5, align 8
  %y_rec  = load ptr, ptr %p6, align 8
  %u_rec  = load ptr, ptr %p7, align 8
  %v_rec  = load ptr, ptr %p8, align 8
  %mig    = load ptr, ptr %p9, align 8
  %w      = load i32, ptr %p10, align 4
  %h      = load i32, ptr %p11, align 4
  %base_q = load i32, ptr %p12, align 4
  %oh     = load i32, ptr %p13, align 4
  %r0_mi  = load i32, ptr %p14, align 4
  %r1_mi  = load i32, ptr %p15, align 4
  %tbuf   = load ptr, ptr %p16, align 8
  %tcap   = load i64, ptr %p17, align 8
  %cdf_in  = load ptr, ptr %p19, align 8
  %cdf_out = load ptr, ptr %p20, align 8
  %gld_y   = load ptr, ptr %p21, align 8
  %gld_u   = load ptr, ptr %p22, align 8
  %gld_v   = load ptr, ptr %p23, align 8
  %gld_r0  = load i32, ptr %p24, align 4
  %rdist0  = load i32, ptr %p25, align 4
  %rdist1  = load i32, ptr %p26, align 4
  %rmode_w = load i32, ptr %p27, align 4

  %core = call ptr @malloc(i64 65536)
  %ictx = call ptr @malloc(i64 262144)
  ; Only zero the 2560-byte active prefix (skips 136KB unused DPB CDF history!)
  call void @llvm.memset.p0.i64(ptr align 8 %ictx, i8 0, i64 2560, i1 false)
  %wp3 = add i32 %w, 3
  %mic = ashr i32 %wp3, 2
  %uvs = lshr i32 %w, 1

  %pdir_cdf = alloca [264 x i16], align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pdir_cdf, ptr align 2 @avm_cdf_part_dir, i64 528, i1 false)
  %msac = alloca %AvmMsacEnc, align 8

  call void @avm_v15_core_ctx_init(ptr %core, i32 %base_q, i32 1, i32 %w, i32 %h, ptr %y_rec, ptr %u_rec, ptr %v_rec)
  call void @avm_v15_set_cfl(ptr %core, i32 1)
  call void @avm_v15_set_red_txtp(ptr %core, i32 2)
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 37
  %f47 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 47
  %f49 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %f50 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  store i32 %r1_mi, ptr %f37, align 4
  store i32 0,      ptr %f47, align 4
  store i32 15,     ptr %f49, align 4
  store i32 %r0_mi, ptr %f50, align 4

  call void @avm_inter_reset_cdfs(ptr %ictx)
  %fi15 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 15
  %fi16 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 16
  %fi17 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 17
  %fi18 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 18
  %fi19 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 19
  %fi20 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 20
  %fi21 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 21
  %fi22 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %fi23 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fi24 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 24
  %fi25 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %fi26 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 26
  %fi27 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 27
  %fi28 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 28
  %fi29 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 29
  %fi30 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 30
  %fi31 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %fi32 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 32
  %fi33 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 33
  %fi34 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 34
  %has_gw = icmp ne ptr %gld_y, null
  %ntot_def = select i1 %has_gw, i32 2, i32 1
  %ntot_hi  = lshr i32 %gld_r0, 8
  %ntot_nz  = icmp sgt i32 %ntot_hi, 0
  %ntot_w   = select i1 %ntot_nz, i32 %ntot_hi, i32 %ntot_def
  %gld_r0_lo = and i32 %gld_r0, 1
  %fi14_0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 0
  %fi14_1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 1
  store i32 %rdist0, ptr %fi14_0, align 4
  store i32 %rdist1, ptr %fi14_1, align 4
  %fi55_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 55
  store i32 %rmode_w, ptr %fi55_w, align 4
  %fi67_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 67
  store i32 %rmode_w, ptr %fi67_w, align 4
  store i32 %ntot_w, ptr %fi15, align 4
  store i32 1,     ptr %fi16, align 4
  store i32 5,     ptr %fi17, align 4
  store i32 0,     ptr %fi18, align 4
  store i32 %oh,   ptr %fi19, align 4
  store i32 8,     ptr %fi20, align 4
  store i32 1,     ptr %fi21, align 4
  store i32 %w,    ptr %fi22, align 4
  store i32 %h,    ptr %fi23, align 4
  store i32 %r1_mi, ptr %fi24, align 4
  store i32 %mic,  ptr %fi25, align 4
  store i32 %w,    ptr %fi26, align 4
  store i32 %uvs,  ptr %fi27, align 4
  store i32 1,     ptr %fi28, align 4
  store i32 8,     ptr %fi29, align 4
  store ptr %core, ptr %fi30, align 8
  store ptr %mig,  ptr %fi31, align 8
  store ptr %y_rec, ptr %fi32, align 8
  store ptr %u_rec, ptr %fi33, align 8
  store ptr %v_rec, ptr %fi34, align 8
  ; Attach read-only MFMV projection from @enc_mfmv_ictx if active
  %em_ctx_w = load ptr, ptr @enc_mfmv_ictx, align 8
  %em_has_w = icmp ne ptr %em_ctx_w, null
  br i1 %em_has_w, label %copy_mfmv_w, label %no_mfmv_w
no_mfmv_w:
  %em_z59 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  %em_z64 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  store i32 0, ptr %em_z59, align 4
  store ptr null, ptr %em_z64, align 8
  br label %after_mfmv_w
copy_mfmv_w:
  %em_s59 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx_w, i32 0, i32 59
  %em_s60 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx_w, i32 0, i32 60
  %em_s64 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx_w, i32 0, i32 64
  %em_s65 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx_w, i32 0, i32 65
  %em_s66 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx_w, i32 0, i32 66
  %em_v59 = load i32, ptr %em_s59, align 4
  %em_v60 = load i32, ptr %em_s60, align 4
  %em_v64 = load ptr, ptr %em_s64, align 8
  %em_v65 = load i32, ptr %em_s65, align 4
  %em_v66 = load i32, ptr %em_s66, align 4
  %em_d59 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 59
  %em_d60 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 60
  %em_d64 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 64
  %em_d65 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 65
  %em_d66 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 66
  store i32 %em_v59, ptr %em_d59, align 4
  store i32 %em_v60, ptr %em_d60, align 4
  store ptr %em_v64, ptr %em_d64, align 8
  store i32 %em_v65, ptr %em_d65, align 4
  store i32 %em_v66, ptr %em_d66, align 4
  br label %after_mfmv_w
after_mfmv_w:

  ; Inherit cross-frame CDFs from previous anchor P-frame if cdf_in != null!
  %has_ci = icmp ne ptr %cdf_in, null
  br i1 %has_ci, label %load_cdf, label %start_enc

load_cdf:
  ; Layout of cdf_snap (17510 bytes): core[15292] @0 | inter[1534] @15292 | ext_tx[144] @16826 | pal[12] @16970 | pdir[528] @16982
  %ci_i = getelementptr inbounds i8, ptr %cdf_in, i64 15292
  %ci_t = getelementptr inbounds i8, ptr %cdf_in, i64 16826
  %ci_p = getelementptr inbounds i8, ptr %cdf_in, i64 16970
  %ci_d = getelementptr inbounds i8, ptr %cdf_in, i64 16982
  %p_et = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %p_pl = call ptr @avm_v15_get_pal_cdf(ptr %core)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %core, ptr align 2 %cdf_in, i64 15292, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %ictx, ptr align 2 %ci_i, i64 1534, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_et, ptr align 2 %ci_t, i64 144, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_pl, ptr align 2 %ci_p, i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %pdir_cdf, ptr align 2 %ci_d, i64 528, i1 false)
  %ci_c0 = getelementptr inbounds i8, ptr %cdf_in, i64 17510
  %ci_c1 = getelementptr inbounds i8, ptr %cdf_in, i64 17684
  %ci_c2 = getelementptr inbounds i8, ptr %cdf_in, i64 17792
  %p_lc0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 0
  %p_lc1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 56, i64 0
  %p_lc2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 68, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc0, ptr align 2 %ci_c0, i64 174, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc1, ptr align 2 %ci_c1, i64 108, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc2, ptr align 2 %ci_c2, i64 72, i1 false)
  %ci_c3 = getelementptr inbounds i8, ptr %cdf_in, i64 17864
  %ci_c4 = getelementptr inbounds i8, ptr %cdf_in, i64 17888
  %ci_c5 = getelementptr inbounds i8, ptr %cdf_in, i64 18104
  %p_lc3 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 55, i64 0
  %p_lc4 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 57, i64 0
  %p_lc5 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 65, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc3, ptr align 2 %ci_c3, i64 24,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc4, ptr align 2 %ci_c4, i64 216, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc5, ptr align 2 %ci_c5, i64 102, i1 false)
  %ci_c6 = getelementptr inbounds i8, ptr %cdf_in, i64 18208
  %p_lc6 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 68, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc6, ptr align 2 %ci_c6, i64 12, i1 false)
  br label %start_enc

start_enc:
  call void @avm_v15_msac_enc_init(ptr %msac, ptr %tbuf, i64 %tcap)
  br label %sbr_l

sbr_l:
  %sbr = phi i32 [ %r0_mi, %start_enc ], [ %sbr_n, %sbr_e ]
  %sbr_d = icmp sge i32 %sbr, %r1_mi
  br i1 %sbr_d, label %fin, label %sbr_init

sbr_init:
  %plp = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 29
  %ply = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 31
  %ple = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 33
  call void @llvm.memset.p0.i64(ptr align 1 %plp, i8 0, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %ply, i8 0, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %ple, i8 0, i64 192, i1 false)
  %plcf_p = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 62
  call void @llvm.memset.p0.i64(ptr align 1 %plcf_p, i8 0, i64 64, i1 false)
  br label %sbc_l

sbc_l:
  %sbc = phi i32 [ 0, %sbr_init ], [ %sbc_n, %sbc_b ]
  %sbc_d = icmp sge i32 %sbc, %mic
  br i1 %sbc_d, label %sbr_e, label %sbc_b

sbc_b:
  %pic = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 48
  call void @llvm.memset.p0.i64(ptr align 1 %pic, i8 0, i64 4096, i1 false)
  call void @avm_enc_sb_restoration(ptr %core, ptr %msac, i32 %base_q, i32 %sbr, i32 %sbc, i32 %r0_mi, i32 %r1_mi, i32 %mic)
  call void @enc_bt_partition_inter(ptr %ictx, ptr %core, ptr %pdir_cdf, ptr %msac,
                                     ptr %y_src, ptr %u_src, ptr %v_src,
                                     ptr %ref_y, ptr %ref_u, ptr %ref_v,
                                     ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_r0_lo,
                                     i32 %sbr, i32 %sbc, i32 4, i32 4)
  %sbc_n = add i32 %sbc, 16
  br label %sbc_l

sbr_e:
  %sbr_n = add i32 %sbr, 16
  br label %sbr_l

fin:
  %t_len = call i64 @avm_v15_msac_enc_finish(ptr %msac)
  store i64 %t_len, ptr %p18, align 8
  %has_co = icmp ne ptr %cdf_out, null
  br i1 %has_co, label %save_cdf, label %free_w

save_cdf:
  call void @avm_v15_reset_core_cdf_counts(ptr %core)
  call void @avm_inter_reset_cdf_counts(ptr %ictx)
  call void @avm_v15_reset_cdf_arr(ptr %pdir_cdf, i32 44, i32 2)
  %co_i = getelementptr inbounds i8, ptr %cdf_out, i64 15292
  %co_t = getelementptr inbounds i8, ptr %cdf_out, i64 16826
  %co_p = getelementptr inbounds i8, ptr %cdf_out, i64 16970
  %co_d = getelementptr inbounds i8, ptr %cdf_out, i64 16982
  %p_eto = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  %p_plo = call ptr @avm_v15_get_pal_cdf(ptr %core)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %cdf_out, ptr align 2 %core, i64 15292, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_i, ptr align 2 %ictx, i64 1534, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_t, ptr align 2 %p_eto, i64 144, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_p, ptr align 2 %p_plo, i64 12, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_d, ptr align 2 %pdir_cdf, i64 528, i1 false)
  %co_c0 = getelementptr inbounds i8, ptr %cdf_out, i64 17510
  %co_c1 = getelementptr inbounds i8, ptr %cdf_out, i64 17684
  %co_c2 = getelementptr inbounds i8, ptr %cdf_out, i64 17792
  %p_sc0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 0
  %p_sc1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 56, i64 0
  %p_sc2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 68, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c0, ptr align 2 %p_sc0, i64 174, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c1, ptr align 2 %p_sc1, i64 108, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c2, ptr align 2 %p_sc2, i64 72, i1 false)
  %co_c3 = getelementptr inbounds i8, ptr %cdf_out, i64 17864
  %co_c4 = getelementptr inbounds i8, ptr %cdf_out, i64 17888
  %co_c5 = getelementptr inbounds i8, ptr %cdf_out, i64 18104
  %p_sc3 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 55, i64 0
  %p_sc4 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 57, i64 0
  %p_sc5 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 65, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c3, ptr align 2 %p_sc3, i64 24,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c4, ptr align 2 %p_sc4, i64 216, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c5, ptr align 2 %p_sc5, i64 102, i1 false)
  %co_c6 = getelementptr inbounds i8, ptr %cdf_out, i64 18208
  %p_sc6 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 68, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c6, ptr align 2 %p_sc6, i64 12, i1 false)
  br label %free_w

free_w:
  call void @free(ptr %ictx)
  call void @free(ptr %core)
  ret ptr null
}

; Top-level public API: Encode one spec-compliant AVM v15.0.0 Inter P-frame (TD + OBU_REGULAR_FRAME)
; Automatically uses 1xN parallel horizontal tiles (6-8 threads) when H >= 450!
declare i32 @avm_v15_calc_uniform_tiles(i32, i32, i32, ptr)

; Write TD + OBU_SEF (obu_type=12, show_existing_frame) for DPB slot_idx (0..7)
define i64 @avm_v15_write_sef_obu(ptr %out_buf, i64 %out_cap, i32 %slot_idx) {
entry:
  %bw = alloca %BitWriter, align 8
  %pay = alloca [4 x i8], align 4
  %n_td = call i64 @avm_v15_write_td_obu(ptr %out_buf)
  call void @av2_bw_init(ptr %bw, ptr %pay, i64 4)
  ; mfh_id=0 (uvlc: 1b '1'), sh_id=0 (uvlc: 1b '1'), existing_frame_idx (3b), display_oh_eq=1 (1b '1')
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)
  %s3 = and i32 %slot_idx, 7
  %s64 = zext i32 %s3 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %s64, i32 3)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  ; AV2 trailing_one_bit before byte alignment (required by dav2d check_trailing_bits!)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_byte_align(ptr %bw)
  %plen = call i64 @av2_bw_bytes_written(ptr %bw)
  %p_sef = getelementptr inbounds i8, ptr %out_buf, i64 %n_td
  %rem = sub i64 %out_cap, %n_td
  %n_sef = call i64 @avm_v15_wrap_obu(ptr %p_sef, i64 %rem, i32 12, ptr %pay, i64 %plen)
  %tot = add i64 %n_td, %n_sef
  ret i64 %tot
}

define i64 @avm_v15_encode_pframe_obu_2ref(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ref_y, ptr %ref_u, ptr %ref_v,
    ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0,
    ptr %y_rec, ptr %u_rec, ptr %v_rec,
    i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff,
    ptr %out_buf, i64 %out_cap,
    ptr %cdf_snap, i32 %use_prev_cdf, ptr %mt_pool,
    i32 %show_frame, i32 %rdist0, i32 %rdist1) {
entry:
  %cdf_next = alloca [18432 x i8], align 8
  %wp3 = add i32 %w, 3
  %mic = ashr i32 %wp3, 2
  %hp3 = add i32 %h, 3
  %mir = ashr i32 %hp3, 2
  %uvs = lshr i32 %w, 1
  %mi_cnt = mul i32 %mir, %mic
  %mi_sz0 = zext i32 %mi_cnt to i64
  %mi_sz  = shl i64 %mi_sz0, 4
  %mig    = call ptr @malloc(i64 %mi_sz)
  call void @llvm.memset.p0.i64(ptr align 8 %mig, i8 0, i64 %mi_sz, i1 false)

  %n_td = call i64 @avm_v15_write_td_obu(ptr %out_buf)
  %pf_cap = sub i64 %out_cap, %n_td
  %pf_tmp = call ptr @malloc(i64 %pf_cap)
  %has_g_rm = icmp ne ptr %gld_y, null
  %rff_z_rm = icmp eq i32 %rff, 0
  %fc_bit   = and i32 %gld_is_r0, 16
  %fc_on    = icmp ne i32 %fc_bit, 0
  %allow_cp = or i1 %rff_z_rm, %fc_on
  %en_comp  = and i1 %has_g_rm, %allow_cp
  %ref_mode = zext i1 %en_comp to i32
  ; Run MFMV temporal projection on @enc_mfmv_ictx before writing header & spawning tile workers
  %em_ctx0 = load ptr, ptr @enc_mfmv_ictx, align 8
  %em_on0  = icmp ne ptr %em_ctx0, null
  br i1 %em_on0, label %enc_mfmv_pre, label %enc_mfmv_off
enc_mfmv_off:
  store i32 0, ptr @enc_mfmv_use, align 4
  br label %enc_mfmv_rdy
enc_mfmv_pre:
  %em_p19 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx0, i32 0, i32 19
  %em_p22 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx0, i32 0, i32 22
  %em_p23 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx0, i32 0, i32 23
  %em_p24 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx0, i32 0, i32 24
  %em_p25 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx0, i32 0, i32 25
  store i32 %order_hint, ptr %em_p19, align 4
  store i32 %w,          ptr %em_p22, align 4
  store i32 %h,          ptr %em_p23, align 4
  store i32 %mir,        ptr %em_p24, align 4
  store i32 %mic,        ptr %em_p25, align 4
  call void @avm_rank_ref_frames(ptr %em_ctx0)
  %em_p15 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx0, i32 0, i32 15
  %em_nr  = load i32, ptr %em_p15, align 4
  %em_ge2 = icmp sge i32 %em_nr, 2
  %em_uf  = zext i1 %em_ge2 to i32
  store i32 %em_uf, ptr @enc_mfmv_use, align 4
  %em_p59 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx0, i32 0, i32 59
  store i32 %em_uf, ptr %em_p59, align 4
  call void @avm_v15_mfmv_project_frame(ptr %em_ctx0)
  br label %enc_mfmv_rdy
enc_mfmv_rdy:
  %pf_lr_flt16 = alloca [16 x i8], align 16
  call void @llvm.memset.p0.i64(ptr align 16 %pf_lr_flt16, i8 0, i64 16, i1 false)
  %pf_ref_lrc = call i32 @avm_enc_lr_dpb_count()

  %h63 = add i32 %h, 63
  %sb_rows = lshr i32 %h63, 6
  %use_mt = icmp sge i32 %sb_rows, 8
  %l2r_e  = select i1 %use_mt, i32 3, i32 0
  %starts_sb = alloca [17 x i32], align 4
  %n_tiles = call i32 @avm_v15_calc_uniform_tiles(i32 %h, i32 6, i32 %l2r_e, ptr %starts_sb)

  %tasks = alloca [8 x %PfTileTask], align 8
  %tids  = alloca [8 x ptr], align 8
  %t_cap_each = sdiv i64 %pf_cap, 8
  %t_cap_use  = select i1 %use_mt, i64 %t_cap_each, i64 %pf_cap

  br label %init_l

init_l:
  %ti = phi i32 [ 0, %enc_mfmv_rdy ], [ %tin, %init_next ]
  %ti64 = zext i32 %ti to i64
  %tk = getelementptr inbounds [8 x %PfTileTask], ptr %tasks, i64 0, i64 %ti64
  %p_sb0 = getelementptr inbounds [17 x i32], ptr %starts_sb, i64 0, i64 %ti64
  %ti1_64 = add nuw nsw i64 %ti64, 1
  %p_sb1 = getelementptr inbounds [17 x i32], ptr %starts_sb, i64 0, i64 %ti1_64
  %sb0 = load i32, ptr %p_sb0, align 4
  %sb1_0 = load i32, ptr %p_sb1, align 4
  %r0_m = shl i32 %sb0, 4
  %r1_m0 = shl i32 %sb1_0, 4
  %r1_lt = icmp slt i32 %r1_m0, %mir
  %r1_m  = select i1 %r1_lt, i32 %r1_m0, i32 %mir
  %tbuf = call ptr @malloc(i64 %t_cap_use)

  %f0  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 0
  %f1  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 1
  %f2  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 2
  %f3  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 3
  %f4  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 4
  %f5  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 5
  %f6  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 6
  %f7  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 7
  %f8  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 8
  %f9  = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 9
  %f10 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 10
  %f11 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 11
  %f12 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 12
  %f13 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 13
  %f14 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 14
  %f15 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 15
  %f16 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 16
  %f17 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 17
  store ptr %y_src, ptr %f0, align 8
  store ptr %u_src, ptr %f1, align 8
  store ptr %v_src, ptr %f2, align 8
  store ptr %ref_y, ptr %f3, align 8
  store ptr %ref_u, ptr %f4, align 8
  store ptr %ref_v, ptr %f5, align 8
  store ptr %y_rec, ptr %f6, align 8
  store ptr %u_rec, ptr %f7, align 8
  store ptr %v_rec, ptr %f8, align 8
  store ptr %mig,   ptr %f9, align 8
  store i32 %w,     ptr %f10, align 4
  store i32 %h,     ptr %f11, align 4
  store i32 %base_q, ptr %f12, align 4
  store i32 %order_hint, ptr %f13, align 4
  store i32 %r0_m,  ptr %f14, align 4
  store i32 %r1_m,  ptr %f15, align 4
  store ptr %tbuf,  ptr %f16, align 8
  store i64 %t_cap_use, ptr %f17, align 8
  %f19 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 19
  %f20 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 20
  %ci_ok = icmp ne i32 %use_prev_cdf, 0
  %ci_ptr = select i1 %ci_ok, ptr %cdf_snap, ptr null
  %is_t0_sv = icmp eq i32 %ti, 0
  %rff_nz_sv = icmp ne i32 %rff, 0
  %has_sn_sv = icmp ne ptr %cdf_snap, null
  %sv0 = and i1 %is_t0_sv, %rff_nz_sv
  %sv1 = and i1 %sv0, %has_sn_sv
  %co_ptr = select i1 %sv1, ptr %cdf_next, ptr null
  store ptr %ci_ptr, ptr %f19, align 8
  store ptr %co_ptr, ptr %f20, align 8
  %f21 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 21
  %f22 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 22
  %f23 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 23
  store ptr %gld_y, ptr %f21, align 8
  store ptr %gld_u, ptr %f22, align 8
  store ptr %gld_v, ptr %f23, align 8
  %f24 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 24
  store i32 %gld_is_r0, ptr %f24, align 4
  %f25 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 25
  %f26 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 26
  %f27 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 27
  store i32 %rdist0, ptr %f25, align 4
  store i32 %rdist1, ptr %f26, align 4
  store i32 %ref_mode, ptr %f27, align 4

  %is_w = icmp sgt i32 %ti, 0
  br i1 %is_w, label %spawn_w, label %init_next

spawn_w:
  %pt = getelementptr inbounds [8 x ptr], ptr %tids, i64 0, i64 %ti64
  %_pc = call i32 @pthread_create(ptr %pt, ptr null, ptr @enc_pf_tile_worker, ptr %tk)
  br label %init_next

init_next:
  %tin = add i32 %ti, 1
  %more_i = icmp slt i32 %tin, %n_tiles
  br i1 %more_i, label %init_l, label %run_t0

run_t0:
  %tk0 = getelementptr inbounds [8 x %PfTileTask], ptr %tasks, i64 0, i64 0
  %_r0 = call ptr @enc_pf_tile_worker(ptr %tk0)
  %has_w = icmp sgt i32 %n_tiles, 1
  br i1 %has_w, label %join_l, label %concat_init

join_l:
  %ji = phi i32 [ 1, %run_t0 ], [ %jin, %join_l ]
  %ji64 = zext i32 %ji to i64
  %pj = getelementptr inbounds [8 x ptr], ptr %tids, i64 0, i64 %ji64
  %tid = load ptr, ptr %pj, align 8
  %_pj = call i32 @pthread_join(ptr %tid, ptr null)
  %jin = add i32 %ji, 1
  %more_j = icmp slt i32 %jin, %n_tiles
  br i1 %more_j, label %join_l, label %concat_init

concat_init:
  ; Commit tile 0's updated CDF snapshot AFTER all parallel workers joined (zero data race!)
  %rff_cm = icmp ne i32 %rff, 0
  %sn_cm  = icmp ne ptr %cdf_snap, null
  %do_cm  = and i1 %rff_cm, %sn_cm
  br i1 %do_cm, label %commit_cdf, label %concat_go
commit_cdf:
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %cdf_snap, ptr align 2 %cdf_next, i64 18220, i1 false)
  br label %concat_go
concat_go:
  ; Run exact AV2 spec in-loop deblocking + CDEF + NS_WIENER BEFORE writing frame header!
  %db_qt = call i32 @avm_v15_lpf_q_thresh(i32 %base_q)
  %db_st = call i32 @avm_v15_lpf_side_thresh(i32 %base_q)
  %uv_h_db = lshr i32 %h, 1
  %has_mtp = icmp ne ptr %mt_pool, null
  br i1 %has_mtp, label %db_par, label %db_seq
db_par:
  call void @avm_mt_deblock(ptr %mt_pool, ptr %y_rec, ptr %u_rec, ptr %v_rec, i32 %w, i32 %uvs, i32 %w, i32 %h, i32 %uvs, i32 %uv_h_db, i32 1, i32 1, i32 1, i32 1, i32 %db_qt, i32 %db_st, i32 %db_qt, i32 %db_st, i32 %db_qt, i32 %db_st, i32 %db_qt, i32 %db_st, ptr %mig, i32 %mic, i32 %mir)
  br label %db_done
db_seq:
  call void @avm_v15_deblock_plane_8bit(ptr %y_rec, i32 %w,   i32 %w,   i32 %h,       i32 0, i32 1, i32 1, i32 %db_qt, i32 %db_st, i32 %db_qt, i32 %db_st, ptr %mig, i32 %mic, i32 %mir)
  call void @avm_v15_deblock_plane_8bit(ptr %u_rec, i32 %uvs, i32 %uvs, i32 %uv_h_db, i32 1, i32 1, i32 1, i32 %db_qt, i32 %db_st, i32 %db_qt, i32 %db_st, ptr %mig, i32 %mic, i32 %mir)
  call void @avm_v15_deblock_plane_8bit(ptr %v_rec, i32 %uvs, i32 %uvs, i32 %uv_h_db, i32 2, i32 1, i32 1, i32 %db_qt, i32 %db_st, i32 %db_qt, i32 %db_st, ptr %mig, i32 %mic, i32 %mir)
  br label %db_done
db_done:
  %pf_w64    = zext i32 %w to i64
  %pf_h64    = zext i32 %h to i64
  %pf_y_sz   = mul i64 %pf_w64, %pf_h64
  %pf_cd_pk  = call i32 @avm_v15_calc_cdef_lvl(i32 %base_q)
  %pf_cd_yl  = and i32 %pf_cd_pk, 63
  %pf_cd_ul0 = lshr i32 %pf_cd_pk, 8
  %pf_cd_ul  = and i32 %pf_cd_ul0, 63
  %pf_qnz    = icmp ne i32 %base_q, 0
  %pf_cd_nz  = icmp ne i32 %pf_cd_pk, 0
  %pf_sv_lpf = and i1 %pf_qnz, %pf_cd_nz
  br i1 %pf_sv_lpf, label %pf_cp_lpf, label %pf_no_lpf
pf_cp_lpf:
  %pf_lpf_b = call ptr @malloc(i64 %pf_y_sz)
  call void @avm_v15_copy_lr_lpf_rows(ptr %pf_lpf_b, ptr %y_rec, i32 %w, i32 %h)
  br label %pf_run_cd
pf_no_lpf:
  br label %pf_run_cd
pf_run_cd:
  %pf_lpf_u = phi ptr [ %pf_lpf_b, %pf_cp_lpf ], [ %y_rec, %pf_no_lpf ]
  br i1 %pf_cd_nz, label %pf_cd_go, label %cd_done
pf_cd_go:
  br i1 %has_mtp, label %cd_par, label %cd_seq
cd_par:
  call void @avm_mt_cdef(ptr %mt_pool, ptr %y_rec, i32 %w, ptr %u_rec, ptr %v_rec, i32 %uvs, i32 %w, i32 %h, i32 5, i32 %pf_cd_yl, i32 %pf_cd_ul, ptr null, ptr null, ptr null, ptr %mig, i32 %mic)
  br label %cd_done
cd_seq:
  %pf_uv_sz  = lshr i64 %pf_y_sz, 2
  %pf_uv_2   = shl i64 %pf_uv_sz, 1
  %pf_sc_sz  = add i64 %pf_y_sz, %pf_uv_2
  %pf_sc     = call ptr @malloc(i64 %pf_sc_sz)
  %pf_su     = getelementptr inbounds i8, ptr %pf_sc, i64 %pf_y_sz
  %pf_sv     = getelementptr inbounds i8, ptr %pf_su, i64 %pf_uv_sz
  call void @avm_v15_cdef_frame_mt(ptr %y_rec, i32 %w, ptr %u_rec, ptr %v_rec, i32 %uvs, i32 %w, i32 %h, i32 5, i32 %pf_cd_yl, i32 %pf_cd_ul, ptr %pf_sc, ptr %pf_su, ptr %pf_sv, ptr %mig, i32 %mic)
  call void @free(ptr %pf_sc)
  br label %cd_done
cd_done:
  br i1 %pf_qnz, label %pf_do_lr, label %pf_lr_done
pf_do_lr:
  %pf_has_lr = call i32 @avm_v15_ns_wiener_solve_y_8bit(ptr %y_src, ptr %y_rec, i32 %w, i32 %w, i32 %h, ptr %pf_lr_flt16)
  %pf_lr_nz  = icmp ne i32 %pf_has_lr, 0
  br i1 %pf_lr_nz, label %pf_apply_lr, label %pf_lr_done
pf_apply_lr:
  %pf_has_tr = icmp sgt i32 %n_tiles, 1
  %pf_tr_ptr = select i1 %pf_has_tr, ptr %starts_sb, ptr null
  br i1 %has_mtp, label %pf_lr_par, label %pf_lr_seq
pf_lr_par:
  call void @avm_mt_lr(ptr %mt_pool, ptr %y_rec, ptr %pf_lpf_u, ptr null, i32 %w, i32 %w, i32 %h, ptr %pf_lr_flt16, ptr null, i32 9, ptr %pf_tr_ptr, i32 %n_tiles)
  br label %pf_lr_done
pf_lr_seq:
  %pf_lr_dst = call ptr @malloc(i64 %pf_y_sz)
  call void @avm_v15_ns_wiener_frame_y_8bit(ptr %y_rec, ptr %pf_lpf_u, ptr %pf_lr_dst, i32 %w, i32 %w, i32 %h, ptr %pf_lr_flt16, ptr null, i32 9, ptr %pf_tr_ptr, i32 %n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_rec, ptr align 1 %pf_lr_dst, i64 %pf_y_sz, i1 false)
  call void @free(ptr %pf_lr_dst)
  br label %pf_lr_done
pf_lr_done:
  %pf_lr_f = phi i32 [ 0, %cd_done ], [ 0, %pf_do_lr ], [ 1, %pf_lr_par ], [ 1, %pf_lr_seq ]
  br i1 %pf_sv_lpf, label %pf_fr_lpf, label %pf_wr_hdr
pf_fr_lpf:
  call void @free(ptr %pf_lpf_u)
  br label %pf_wr_hdr
pf_wr_hdr:
  %hdr_len = call i64 @avm_v15_write_inter_hdr_lr(ptr %pf_tmp, i64 %pf_cap, i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff, i32 %use_prev_cdf, i32 %show_frame, i32 %ref_mode, i32 %pf_ref_lrc, ptr %pf_lr_flt16, i32 %pf_lr_f)
  call void @avm_enc_lr_dpb_update(i32 %rff, i32 %order_hint)
  %nt_m1 = sub i32 %n_tiles, 1
  br label %concat_l

concat_l:
  %ci = phi i32 [ 0, %pf_wr_hdr ], [ %cin, %concat_next ]
  %pos = phi i64 [ %hdr_len, %pf_wr_hdr ], [ %pos_n, %concat_next ]
  %ci64 = zext i32 %ci to i64
  %ctk = getelementptr inbounds [8 x %PfTileTask], ptr %tasks, i64 0, i64 %ci64
  %cp_b = getelementptr inbounds %PfTileTask, ptr %ctk, i32 0, i32 16
  %cp_l = getelementptr inbounds %PfTileTask, ptr %ctk, i32 0, i32 18
  %cbuf = load ptr, ptr %cp_b, align 8
  %clen = load i64, ptr %cp_l, align 8
  %need_sz = icmp slt i32 %ci, %nt_m1
  br i1 %need_sz, label %wr_sz, label %cp_tile

wr_sz:
  %clen_m1 = sub i64 %clen, 1
  %b0 = trunc i64 %clen_m1 to i8
  %s1 = lshr i64 %clen_m1, 8
  %b1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %clen_m1, 16
  %b2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %clen_m1, 24
  %b3 = trunc i64 %s3 to i8
  %ps0 = getelementptr inbounds i8, ptr %pf_tmp, i64 %pos
  %p1_o = add i64 %pos, 1
  %p2_o = add i64 %pos, 2
  %p3_o = add i64 %pos, 3
  %ps1 = getelementptr inbounds i8, ptr %pf_tmp, i64 %p1_o
  %ps2 = getelementptr inbounds i8, ptr %pf_tmp, i64 %p2_o
  %ps3 = getelementptr inbounds i8, ptr %pf_tmp, i64 %p3_o
  store i8 %b0, ptr %ps0, align 1
  store i8 %b1, ptr %ps1, align 1
  store i8 %b2, ptr %ps2, align 1
  store i8 %b3, ptr %ps3, align 1
  %pos_sz = add i64 %pos, 4
  br label %cp_tile

cp_tile:
  %pos_c = phi i64 [ %pos, %concat_l ], [ %pos_sz, %wr_sz ]
  %pdst = getelementptr inbounds i8, ptr %pf_tmp, i64 %pos_c
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pdst, ptr align 1 %cbuf, i64 %clen, i1 false)
  call void @free(ptr %cbuf)
  %pos_n = add i64 %pos_c, %clen
  br label %concat_next

concat_next:
  %cin = add i32 %ci, 1
  %more_c = icmp slt i32 %cin, %n_tiles
  br i1 %more_c, label %concat_l, label %fin

fin:
  %p_pf = getelementptr inbounds i8, ptr %out_buf, i64 %n_td
  %n_pf = call i64 @avm_v15_wrap_obu(ptr %p_pf, i64 %pf_cap, i32 7, ptr %pf_tmp, i64 %pos_n)
  call void @free(ptr %pf_tmp)
  ; Save current inter frame's 8x8 temporal MV field + DPB metadata into @enc_mfmv_ictx
  %em_ctx1 = load ptr, ptr @enc_mfmv_ictx, align 8
  %em_on1  = icmp ne ptr %em_ctx1, null
  %em_rnz  = icmp ne i32 %rff, 0
  %em_sv   = and i1 %em_on1, %em_rnz
  br i1 %em_sv, label %enc_mfmv_post, label %enc_mfmv_free
enc_mfmv_post:
  %em_p31 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx1, i32 0, i32 31
  store ptr %mig, ptr %em_p31, align 8
  call void @avm_v15_mfmv_save_frame(ptr %em_ctx1, i32 %rff, i32 1)
  br label %em_dpb_l
em_dpb_l:
  %esi = phi i32 [ 0, %enc_mfmv_post ], [ %esin, %em_dpb_n ]
  %esb = lshr i32 %rff, %esi
  %esa = and i32 %esb, 1
  %esh = icmp ne i32 %esa, 0
  br i1 %esh, label %em_dpb_st, label %em_dpb_n
em_dpb_st:
  %esi64 = zext i32 %esi to i64
  %epo = getelementptr inbounds %AvmInterCtx, ptr %em_ctx1, i32 0, i32 10, i64 %esi64
  %epq = getelementptr inbounds %AvmInterCtx, ptr %em_ctx1, i32 0, i32 11, i64 %esi64
  %epv = getelementptr inbounds %AvmInterCtx, ptr %em_ctx1, i32 0, i32 12, i64 %esi64
  %epf = getelementptr inbounds %AvmInterCtx, ptr %em_ctx1, i32 0, i32 38, i64 %esi64
  store i32 %order_hint, ptr %epo, align 4
  store i32 %base_q,     ptr %epq, align 4
  store i32 1,           ptr %epv, align 4
  store i32 1,           ptr %epf, align 4
  br label %em_dpb_n
em_dpb_n:
  %esin = add i32 %esi, 1
  %esc  = icmp slt i32 %esin, 8
  br i1 %esc, label %em_dpb_l, label %enc_mfmv_free
enc_mfmv_free:
  call void @free(ptr %mig)
  %total = add i64 %n_td, %n_pf
  ret i64 %total
}

define i64 @avm_v15_encode_pframe_obu_cdf(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ref_y, ptr %ref_u, ptr %ref_v,
    ptr %y_rec, ptr %u_rec, ptr %v_rec,
    i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff,
    ptr %out_buf, i64 %out_cap,
    ptr %cdf_snap, i32 %use_prev_cdf) {
entry:
  %r = call i64 @avm_v15_encode_pframe_obu_2ref(
      ptr %y_src, ptr %u_src, ptr %v_src,
      ptr %ref_y, ptr %ref_u, ptr %ref_v,
      ptr null, ptr null, ptr null, i32 0,
      ptr %y_rec, ptr %u_rec, ptr %v_rec,
      i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff,
      ptr %out_buf, i64 %out_cap, ptr %cdf_snap, i32 %use_prev_cdf, ptr null,
      i32 1, i32 1, i32 0)
  ret i64 %r
}

define i64 @avm_v15_encode_pframe_obu_ex(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ref_y, ptr %ref_u, ptr %ref_v,
    ptr %y_rec, ptr %u_rec, ptr %v_rec,
    i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff,
    ptr %out_buf, i64 %out_cap) {
entry:
  %r = call i64 @avm_v15_encode_pframe_obu_cdf(
      ptr %y_src, ptr %u_src, ptr %v_src,
      ptr %ref_y, ptr %ref_u, ptr %ref_v,
      ptr %y_rec, ptr %u_rec, ptr %v_rec,
      i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff,
      ptr %out_buf, i64 %out_cap, ptr null, i32 0)
  ret i64 %r
}

define i64 @avm_v15_encode_pframe_obu(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ref_y, ptr %ref_u, ptr %ref_v,
    ptr %y_rec, ptr %u_rec, ptr %v_rec,
    i32 %w, i32 %h, i32 %base_q, i32 %order_hint,
    ptr %out_buf, i64 %out_cap) {
entry:
  %r = call i64 @avm_v15_encode_pframe_obu_ex(
      ptr %y_src, ptr %u_src, ptr %v_src,
      ptr %ref_y, ptr %ref_u, ptr %ref_v,
      ptr %y_rec, ptr %u_rec, ptr %v_rec,
      i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 255,
      ptr %out_buf, i64 %out_cap)
  ret i64 %r
}

; ============================================================================
; Encoder-Side Motion-Compensated Temporal Filter (MCTF) for Anchor Frames
; Standard AV2 encoder preprocessing (0 bitstream changes, 0 decode overhead)
; ============================================================================
@mctf_wy_lut = private constant [16 x i32] [ i32 12, i32 11, i32 9, i32 7, i32 6, i32 4, i32 3, i32 2, i32 2, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0 ], align 16
@mctf_wc_lut = private constant [16 x i32] [ i32 12, i32 11, i32 8, i32 6, i32 4, i32 3, i32 2, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0 ], align 16

%MctfTask = type { ptr, i32, i32, i32, i32, ptr, i32, i32 }

define internal ptr @mctf_band_worker(ptr %arg) {
entry:
  %p0 = getelementptr inbounds %MctfTask, ptr %arg, i32 0, i32 0
  %p1 = getelementptr inbounds %MctfTask, ptr %arg, i32 0, i32 1
  %p2 = getelementptr inbounds %MctfTask, ptr %arg, i32 0, i32 2
  %p3 = getelementptr inbounds %MctfTask, ptr %arg, i32 0, i32 3
  %p4 = getelementptr inbounds %MctfTask, ptr %arg, i32 0, i32 4
  %p5 = getelementptr inbounds %MctfTask, ptr %arg, i32 0, i32 5
  %p6 = getelementptr inbounds %MctfTask, ptr %arg, i32 0, i32 6
  %p7 = getelementptr inbounds %MctfTask, ptr %arg, i32 0, i32 7
  %in_all = load ptr, ptr %p0, align 8
  %cur_f  = load i32, ptr %p1, align 4
  %nf     = load i32, ptr %p2, align 4
  %w      = load i32, ptr %p3, align 4
  %h      = load i32, ptr %p4, align 4
  %dst    = load ptr, ptr %p5, align 8
  %y_beg  = load i32, ptr %p6, align 4
  %y_end  = load i32, ptr %p7, align 4

  %uv_w  = lshr i32 %w, 1
  %uv_h  = lshr i32 %h, 1
  %w64   = zext i32 %w to i64
  %h64   = zext i32 %h to i64
  %uvw64 = zext i32 %uv_w to i64
  %uvh64 = zext i32 %uv_h to i64
  %y_sz  = mul i64 %w64, %h64
  %uv_sz = mul i64 %uvw64, %uvh64
  %uv2   = shl i64 %uv_sz, 1
  %f_sz  = add i64 %y_sz, %uv2

  %cf64  = zext i32 %cur_f to i64
  %cf_o  = mul i64 %cf64, %f_sz
  %src_y = getelementptr inbounds i8, ptr %in_all, i64 %cf_o
  %src_u = getelementptr inbounds i8, ptr %src_y, i64 %y_sz
  %src_v = getelementptr inbounds i8, ptr %src_u, i64 %uv_sz
  %dst_y = getelementptr inbounds i8, ptr %dst, i64 0
  %dst_u = getelementptr inbounds i8, ptr %dst, i64 %y_sz
  %dst_v = getelementptr inbounds i8, ptr %dst_u, i64 %uv_sz

  ; Neighbor window: for F00 use {1,2,3,4}; for cur_f > 0 use {cur-2, cur-1, cur+1, cur+2}
  %nbs = alloca [4 x i32], align 16
  %is0 = icmp eq i32 %cur_f, 0
  %cm2 = sub i32 %cur_f, 2
  %cm1 = sub i32 %cur_f, 1
  %cp1 = add i32 %cur_f, 1
  %cp2 = add i32 %cur_f, 2
  %nb0 = select i1 %is0, i32 1, i32 %cm2
  %nb1 = select i1 %is0, i32 2, i32 %cm1
  %nb2 = select i1 %is0, i32 3, i32 %cp1
  %nb3 = select i1 %is0, i32 4, i32 %cp2
  %pnb0 = getelementptr inbounds [4 x i32], ptr %nbs, i64 0, i64 0
  %pnb1 = getelementptr inbounds [4 x i32], ptr %nbs, i64 0, i64 1
  %pnb2 = getelementptr inbounds [4 x i32], ptr %nbs, i64 0, i64 2
  %pnb3 = getelementptr inbounds [4 x i32], ptr %nbs, i64 0, i64 3
  store i32 %nb0, ptr %pnb0, align 4
  store i32 %nb1, ptr %pnb1, align 4
  store i32 %nb2, ptr %pnb2, align 4
  store i32 %nb3, ptr %pnb3, align 4

  %acc_y  = alloca [256 x i32], align 16
  %w_y    = alloca [256 x i32], align 16
  %acc_u  = alloca [64 x i32], align 16
  %w_u    = alloca [64 x i32], align 16
  %acc_v  = alloca [64 x i32], align 16
  %w_v    = alloca [64 x i32], align 16
  %pred_y = alloca [256 x i8], align 16
  %pred_u = alloca [64 x i8], align 16
  %pred_v = alloca [64 x i8], align 16
  %pmvr   = alloca i32, align 4
  %pmvc   = alloca i32, align 4
  %w_lim  = sub i32 %w, 15
  br label %by_l

by_l:
  %by = phi i32 [ %y_beg, %entry ], [ %by_n, %by_next ]
  %by_d = icmp sge i32 %by, %y_end
  br i1 %by_d, label %exit, label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bx_n, %bx_next ]
  %bx_d = icmp sge i32 %bx, %w_lim
  br i1 %bx_d, label %by_next, label %init_y

init_y:
  %iy = phi i32 [ 0, %bx_l ], [ %iy_n, %init_yn ]
  %iyd = icmp sge i32 %iy, 16
  br i1 %iyd, label %init_uv_pre, label %init_yx
init_yx:
  %ix = phi i32 [ 0, %init_y ], [ %ix_n, %init_yx ]
  %sy_r = add i32 %by, %iy
  %sy_o0 = mul i32 %sy_r, %w
  %sy_o1 = add i32 %sy_o0, %bx
  %sy_o2 = add i32 %sy_o1, %ix
  %sy_64 = sext i32 %sy_o2 to i64
  %psy   = getelementptr inbounds i8, ptr %src_y, i64 %sy_64
  %yv8   = load i8, ptr %psy, align 1
  %yv32  = zext i8 %yv8 to i32
  %yv16  = shl i32 %yv32, 4
  %bi0   = shl i32 %iy, 4
  %bi    = add i32 %bi0, %ix
  %bi64  = zext i32 %bi to i64
  %pay   = getelementptr inbounds [256 x i32], ptr %acc_y, i64 0, i64 %bi64
  %pwy   = getelementptr inbounds [256 x i32], ptr %w_y,   i64 0, i64 %bi64
  store i32 %yv16, ptr %pay, align 4
  store i32 16,    ptr %pwy, align 4
  %ix_n = add nuw nsw i32 %ix, 1
  %ixc  = icmp slt i32 %ix_n, 16
  br i1 %ixc, label %init_yx, label %init_yn
init_yn:
  %iy_n = add nuw nsw i32 %iy, 1
  br label %init_y

init_uv_pre:
  %cbx = lshr i32 %bx, 1
  %cby = lshr i32 %by, 1
  br label %init_uv
init_uv:
  %cy = phi i32 [ 0, %init_uv_pre ], [ %cy_n, %init_uvn ]
  %cyd = icmp sge i32 %cy, 8
  br i1 %cyd, label %nb_loop, label %init_uvx
init_uvx:
  %cx = phi i32 [ 0, %init_uv ], [ %cx_n, %init_uvx ]
  %su_r = add i32 %cby, %cy
  %su_o0 = mul i32 %su_r, %uv_w
  %su_o1 = add i32 %su_o0, %cbx
  %su_o2 = add i32 %su_o1, %cx
  %su_64 = sext i32 %su_o2 to i64
  %psu   = getelementptr inbounds i8, ptr %src_u, i64 %su_64
  %psv   = getelementptr inbounds i8, ptr %src_v, i64 %su_64
  %uv8   = load i8, ptr %psu, align 1
  %vv8   = load i8, ptr %psv, align 1
  %uv32  = zext i8 %uv8 to i32
  %uv16  = shl i32 %uv32, 4
  %vv32  = zext i8 %vv8 to i32
  %vv16  = shl i32 %vv32, 4
  %ci0   = shl i32 %cy, 3
  %ci    = add i32 %ci0, %cx
  %ci64  = zext i32 %ci to i64
  %pau   = getelementptr inbounds [64 x i32], ptr %acc_u, i64 0, i64 %ci64
  %pwu   = getelementptr inbounds [64 x i32], ptr %w_u,   i64 0, i64 %ci64
  %pav   = getelementptr inbounds [64 x i32], ptr %acc_v, i64 0, i64 %ci64
  %pwv   = getelementptr inbounds [64 x i32], ptr %w_v,   i64 0, i64 %ci64
  store i32 %uv16, ptr %pau, align 4
  store i32 16,    ptr %pwu, align 4
  store i32 %vv16, ptr %pav, align 4
  store i32 16,    ptr %pwv, align 4
  %cx_n = add nuw nsw i32 %cx, 1
  %cxc  = icmp slt i32 %cx_n, 8
  br i1 %cxc, label %init_uvx, label %init_uvn
init_uvn:
  %cy_n = add nuw nsw i32 %cy, 1
  br label %init_uv

nb_loop:
  %ni = phi i32 [ 0, %init_uv ], [ %ni_n, %nb_next ]
  %nid = icmp sge i32 %ni, 4
  br i1 %nid, label %norm_y, label %nb_chk
nb_chk:
  %ni64 = zext i32 %ni to i64
  %pnbi = getelementptr inbounds [4 x i32], ptr %nbs, i64 0, i64 %ni64
  %nf_i = load i32, ptr %pnbi, align 4
  %nb_ok0 = icmp sge i32 %nf_i, 0
  %nb_ok1 = icmp slt i32 %nf_i, %nf
  %nb_ok  = and i1 %nb_ok0, %nb_ok1
  br i1 %nb_ok, label %nb_me, label %nb_next

nb_me:
  %nfi64 = zext i32 %nf_i to i64
  %nfo   = mul i64 %nfi64, %f_sz
  %nb_y  = getelementptr inbounds i8, ptr %in_all, i64 %nfo
  %nb_u  = getelementptr inbounds i8, ptr %nb_y, i64 %y_sz
  %nb_v  = getelementptr inbounds i8, ptr %nb_u, i64 %uv_sz
  %s0    = call i32 @enc_sad_sq_raw(ptr %src_y, i32 %w, ptr %nb_y, i32 %w, i32 %w, i32 %h, i32 %bx, i32 %by, i32 0, i32 0, i32 16, i32 1)
  %s0_st = icmp sle i32 %s0, 384
  br i1 %s0_st, label %nb_mc, label %nb_search
nb_search:
  %sme = call i32 @enc_me_search_sq(ptr %src_y, ptr %nb_y, i32 %w, i32 %w, i32 %h, i32 %bx, i32 %by, i32 0, i32 0, i32 16, ptr %pmvr, ptr %pmvc)
  %mvr_s = load i32, ptr %pmvr, align 4
  %mvc_s = load i32, ptr %pmvc, align 4
  br label %nb_mc
nb_mc:
  %nsad = phi i32 [ %s0, %nb_me ], [ %sme, %nb_search ]
  %nmvr = phi i32 [ 0,   %nb_me ], [ %mvr_s, %nb_search ]
  %nmvc = phi i32 [ 0,   %nb_me ], [ %mvc_s, %nb_search ]
  %sad_ok = icmp sle i32 %nsad, 2048
  br i1 %sad_ok, label %nb_do_mc, label %nb_next

nb_do_mc:
  %nmvr16 = shl i32 %nmvr, 1
  %nmvc16 = shl i32 %nmvc, 1
  call void @avm_v15_mc_8bit(ptr %nb_y, i32 %w,    i32 %w,    i32 %h,    ptr %pred_y, i32 16, i32 16, i32 16, i32 %bx,  i32 %by,  i32 %nmvr16, i32 %nmvc16, i32 0)
  call void @avm_v15_mc_8bit(ptr %nb_u, i32 %uv_w, i32 %uv_w, i32 %uv_h, ptr %pred_u, i32 8,  i32 8,  i32 8,  i32 %cbx, i32 %cby, i32 %nmvr,   i32 %nmvc,   i32 0)
  call void @avm_v15_mc_8bit(ptr %nb_v, i32 %uv_w, i32 %uv_w, i32 %uv_h, ptr %pred_v, i32 8,  i32 8,  i32 8,  i32 %cbx, i32 %cby, i32 %nmvr,   i32 %nmvc,   i32 0)
  br label %acc_yl

acc_yl:
  %ay = phi i32 [ 0, %nb_do_mc ], [ %ay_n, %acc_yn ]
  %ayd = icmp sge i32 %ay, 16
  br i1 %ayd, label %acc_uvl, label %acc_yx
acc_yx:
  %ax = phi i32 [ 0, %acc_yl ], [ %ax_n, %acc_yx_e ]
  %asy_r = add i32 %by, %ay
  %asy_o0 = mul i32 %asy_r, %w
  %asy_o1 = add i32 %asy_o0, %bx
  %asy_o2 = add i32 %asy_o1, %ax
  %asy_64 = sext i32 %asy_o2 to i64
  %pasy   = getelementptr inbounds i8, ptr %src_y, i64 %asy_64
  %sv_y8  = load i8, ptr %pasy, align 1
  %sv_y   = zext i8 %sv_y8 to i32
  %abi0   = shl i32 %ay, 4
  %abi    = add i32 %abi0, %ax
  %abi64  = zext i32 %abi to i64
  %ppy    = getelementptr inbounds [256 x i8], ptr %pred_y, i64 0, i64 %abi64
  %pv_y8  = load i8, ptr %ppy, align 1
  %pv_y   = zext i8 %pv_y8 to i32
  %dy_0   = sub i32 %sv_y, %pv_y
  %dy_a   = call i32 @llvm.abs.i32(i32 %dy_0, i1 false)
  %dy_ok  = icmp sle i32 %dy_a, 8
  br i1 %dy_ok, label %acc_y_add, label %acc_yx_e
acc_y_add:
  %dya64  = zext i32 %dy_a to i64
  %pwy_l  = getelementptr inbounds [16 x i32], ptr @mctf_wy_lut, i64 0, i64 %dya64
  %wy_p   = load i32, ptr %pwy_l, align 4
  %pay2   = getelementptr inbounds [256 x i32], ptr %acc_y, i64 0, i64 %abi64
  %pwy2   = getelementptr inbounds [256 x i32], ptr %w_y,   i64 0, i64 %abi64
  %oa_y   = load i32, ptr %pay2, align 4
  %ow_y   = load i32, ptr %pwy2, align 4
  %py_mul = mul nsw i32 %wy_p, %pv_y
  %na_y   = add nsw i32 %oa_y, %py_mul
  %nw_y   = add nsw i32 %ow_y, %wy_p
  store i32 %na_y, ptr %pay2, align 4
  store i32 %nw_y, ptr %pwy2, align 4
  br label %acc_yx_e
acc_yx_e:
  %ax_n = add nuw nsw i32 %ax, 1
  %axc  = icmp slt i32 %ax_n, 16
  br i1 %axc, label %acc_yx, label %acc_yn
acc_yn:
  %ay_n = add nuw nsw i32 %ay, 1
  br label %acc_yl

acc_uvl:
  %auy = phi i32 [ 0, %acc_yl ], [ %auy_n, %acc_uvn ]
  %auyd = icmp sge i32 %auy, 8
  br i1 %auyd, label %nb_next, label %acc_uvx
acc_uvx:
  %aux = phi i32 [ 0, %acc_uvl ], [ %aux_n, %acc_uvx_e ]
  %asu_r = add i32 %cby, %auy
  %asu_o0 = mul i32 %asu_r, %uv_w
  %asu_o1 = add i32 %asu_o0, %cbx
  %asu_o2 = add i32 %asu_o1, %aux
  %asu_64 = sext i32 %asu_o2 to i64
  %pasu   = getelementptr inbounds i8, ptr %src_u, i64 %asu_64
  %pasv   = getelementptr inbounds i8, ptr %src_v, i64 %asu_64
  %sv_u8  = load i8, ptr %pasu, align 1
  %sv_v8  = load i8, ptr %pasv, align 1
  %sv_u   = zext i8 %sv_u8 to i32
  %sv_v   = zext i8 %sv_v8 to i32
  %aci0   = shl i32 %auy, 3
  %aci    = add i32 %aci0, %aux
  %aci64  = zext i32 %aci to i64
  %ppu    = getelementptr inbounds [64 x i8], ptr %pred_u, i64 0, i64 %aci64
  %ppv    = getelementptr inbounds [64 x i8], ptr %pred_v, i64 0, i64 %aci64
  %pv_u8  = load i8, ptr %ppu, align 1
  %pv_v8  = load i8, ptr %ppv, align 1
  %pv_u   = zext i8 %pv_u8 to i32
  %pv_v   = zext i8 %pv_v8 to i32
  %du_0   = sub i32 %sv_u, %pv_u
  %du_a   = call i32 @llvm.abs.i32(i32 %du_0, i1 false)
  %du_ok  = icmp sle i32 %du_a, 6
  br i1 %du_ok, label %acc_u_add, label %acc_v_chk
acc_u_add:
  %dua64  = zext i32 %du_a to i64
  %pwu_l  = getelementptr inbounds [16 x i32], ptr @mctf_wc_lut, i64 0, i64 %dua64
  %wu_p   = load i32, ptr %pwu_l, align 4
  %pau2   = getelementptr inbounds [64 x i32], ptr %acc_u, i64 0, i64 %aci64
  %pwu2   = getelementptr inbounds [64 x i32], ptr %w_u,   i64 0, i64 %aci64
  %oa_u   = load i32, ptr %pau2, align 4
  %ow_u   = load i32, ptr %pwu2, align 4
  %pu_mul = mul nsw i32 %wu_p, %pv_u
  %na_u   = add nsw i32 %oa_u, %pu_mul
  %nw_u   = add nsw i32 %ow_u, %wu_p
  store i32 %na_u, ptr %pau2, align 4
  store i32 %nw_u, ptr %pwu2, align 4
  br label %acc_v_chk
acc_v_chk:
  %dv_0   = sub i32 %sv_v, %pv_v
  %dv_a   = call i32 @llvm.abs.i32(i32 %dv_0, i1 false)
  %dv_ok  = icmp sle i32 %dv_a, 6
  br i1 %dv_ok, label %acc_v_add, label %acc_uvx_e
acc_v_add:
  %dva64  = zext i32 %dv_a to i64
  %pwv_l  = getelementptr inbounds [16 x i32], ptr @mctf_wc_lut, i64 0, i64 %dva64
  %wv_p   = load i32, ptr %pwv_l, align 4
  %pav2   = getelementptr inbounds [64 x i32], ptr %acc_v, i64 0, i64 %aci64
  %pwv2   = getelementptr inbounds [64 x i32], ptr %w_v,   i64 0, i64 %aci64
  %oa_v   = load i32, ptr %pav2, align 4
  %ow_v   = load i32, ptr %pwv2, align 4
  %pv_mul = mul nsw i32 %wv_p, %pv_v
  %na_v   = add nsw i32 %oa_v, %pv_mul
  %nw_v   = add nsw i32 %ow_v, %wv_p
  store i32 %na_v, ptr %pav2, align 4
  store i32 %nw_v, ptr %pwv2, align 4
  br label %acc_uvx_e
acc_uvx_e:
  %aux_n = add nuw nsw i32 %aux, 1
  %auxc  = icmp slt i32 %aux_n, 8
  br i1 %auxc, label %acc_uvx, label %acc_uvn
acc_uvn:
  %auy_n = add nuw nsw i32 %auy, 1
  br label %acc_uvl

nb_next:
  %ni_n = add nuw nsw i32 %ni, 1
  br label %nb_loop

norm_y:
  %ny = phi i32 [ 0, %nb_loop ], [ %ny_n, %norm_yn ]
  %nyd = icmp sge i32 %ny, 16
  br i1 %nyd, label %norm_uv, label %norm_yx
norm_yx:
  %nx = phi i32 [ 0, %norm_y ], [ %nx_n, %norm_yx ]
  %nbi0 = shl i32 %ny, 4
  %nbi  = add i32 %nbi0, %nx
  %nbi64 = zext i32 %nbi to i64
  %pnay = getelementptr inbounds [256 x i32], ptr %acc_y, i64 0, i64 %nbi64
  %pnwy = getelementptr inbounds [256 x i32], ptr %w_y,   i64 0, i64 %nbi64
  %av_y = load i32, ptr %pnay, align 4
  %wv_y = load i32, ptr %pnwy, align 4
  %wh_y = lshr i32 %wv_y, 1
  %an_y = add nsw i32 %av_y, %wh_y
  %qo_y = sdiv i32 %an_y, %wv_y
  %qo_y8 = trunc i32 %qo_y to i8
  %dy_r = add i32 %by, %ny
  %dy_o0 = mul i32 %dy_r, %w
  %dy_o1 = add i32 %dy_o0, %bx
  %dy_o2 = add i32 %dy_o1, %nx
  %dy_64 = sext i32 %dy_o2 to i64
  %pdy   = getelementptr inbounds i8, ptr %dst_y, i64 %dy_64
  store i8 %qo_y8, ptr %pdy, align 1
  %nx_n = add nuw nsw i32 %nx, 1
  %nxc  = icmp slt i32 %nx_n, 16
  br i1 %nxc, label %norm_yx, label %norm_yn
norm_yn:
  %ny_n = add nuw nsw i32 %ny, 1
  br label %norm_y

norm_uv:
  %nuy = phi i32 [ 0, %norm_y ], [ %nuy_n, %norm_uvn ]
  %nuyd = icmp sge i32 %nuy, 8
  br i1 %nuyd, label %bx_next, label %norm_uvx
norm_uvx:
  %nux = phi i32 [ 0, %norm_uv ], [ %nux_n, %norm_uvx ]
  %nci0 = shl i32 %nuy, 3
  %nci  = add i32 %nci0, %nux
  %nci64 = zext i32 %nci to i64
  %pnau = getelementptr inbounds [64 x i32], ptr %acc_u, i64 0, i64 %nci64
  %pnwu = getelementptr inbounds [64 x i32], ptr %w_u,   i64 0, i64 %nci64
  %pnav = getelementptr inbounds [64 x i32], ptr %acc_v, i64 0, i64 %nci64
  %pnwv = getelementptr inbounds [64 x i32], ptr %w_v,   i64 0, i64 %nci64
  %av_u = load i32, ptr %pnau, align 4
  %wv_u = load i32, ptr %pnwu, align 4
  %av_v = load i32, ptr %pnav, align 4
  %wv_v = load i32, ptr %pnwv, align 4
  %wh_u = lshr i32 %wv_u, 1
  %wh_v = lshr i32 %wv_v, 1
  %an_u = add nsw i32 %av_u, %wh_u
  %an_v = add nsw i32 %av_v, %wh_v
  %qo_u = sdiv i32 %an_u, %wv_u
  %qo_v = sdiv i32 %an_v, %wv_v
  %qo_u8 = trunc i32 %qo_u to i8
  %qo_v8 = trunc i32 %qo_v to i8
  %du_r = add i32 %cby, %nuy
  %du_o0 = mul i32 %du_r, %uv_w
  %du_o1 = add i32 %du_o0, %cbx
  %du_o2 = add i32 %du_o1, %nux
  %du_64 = sext i32 %du_o2 to i64
  %pdu   = getelementptr inbounds i8, ptr %dst_u, i64 %du_64
  %pdv   = getelementptr inbounds i8, ptr %dst_v, i64 %du_64
  store i8 %qo_u8, ptr %pdu, align 1
  store i8 %qo_v8, ptr %pdv, align 1
  %nux_n = add nuw nsw i32 %nux, 1
  %nuxc  = icmp slt i32 %nux_n, 8
  br i1 %nuxc, label %norm_uvx, label %norm_uvn
norm_uvn:
  %nuy_n = add nuw nsw i32 %nuy, 1
  br label %norm_uv

bx_next:
  %bx_n = add nuw nsw i32 %bx, 16
  br label %bx_l

by_next:
  %by_n = add nuw nsw i32 %by, 16
  br label %by_l

exit:
  ret ptr null
}

define void @avm_v15_mctf_filter_frame(ptr %in_all, i32 %cur_f, i32 %nf, i32 %w, i32 %h, ptr %dst_buf, ptr %pool) {
entry:
  %uv_w  = lshr i32 %w, 1
  %uv_h  = lshr i32 %h, 1
  %w64   = zext i32 %w to i64
  %h64   = zext i32 %h to i64
  %uvw64 = zext i32 %uv_w to i64
  %uvh64 = zext i32 %uv_h to i64
  %y_sz  = mul i64 %w64, %h64
  %uv_sz = mul i64 %uvw64, %uvh64
  %uv2   = shl i64 %uv_sz, 1
  %f_sz  = add i64 %y_sz, %uv2
  %cf64  = zext i32 %cur_f to i64
  %cf_o  = mul i64 %cf64, %f_sz
  %src_p = getelementptr inbounds i8, ptr %in_all, i64 %cf_o
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst_buf, ptr align 1 %src_p, i64 %f_sz, i1 false)

  %h16   = and i32 %h, -16
  %nblk  = lshr i32 %h16, 4
  %ok_h  = icmp sgt i32 %nblk, 0
  br i1 %ok_h, label %dispatch, label %ret_now

dispatch:
  %tasks = alloca [8 x %MctfTask], align 16
  %tids  = alloca [8 x ptr], align 16
  %has_p = icmp ne ptr %pool, null
  %nt    = select i1 %has_p, i32 8, i32 1
  br label %fill_l

fill_l:
  %ti = phi i32 [ 0, %dispatch ], [ %ti_n, %fill_l ]
  %ti64 = zext i32 %ti to i64
  %b0_0 = mul i32 %ti, %nblk
  %b0   = sdiv i32 %b0_0, %nt
  %tin  = add i32 %ti, 1
  %b1_0 = mul i32 %tin, %nblk
  %b1   = sdiv i32 %b1_0, %nt
  %y0   = shl i32 %b0, 4
  %y1   = shl i32 %b1, 4
  %pt   = getelementptr inbounds [8 x %MctfTask], ptr %tasks, i64 0, i64 %ti64
  %f0 = getelementptr inbounds %MctfTask, ptr %pt, i32 0, i32 0
  %f1 = getelementptr inbounds %MctfTask, ptr %pt, i32 0, i32 1
  %f2 = getelementptr inbounds %MctfTask, ptr %pt, i32 0, i32 2
  %f3 = getelementptr inbounds %MctfTask, ptr %pt, i32 0, i32 3
  %f4 = getelementptr inbounds %MctfTask, ptr %pt, i32 0, i32 4
  %f5 = getelementptr inbounds %MctfTask, ptr %pt, i32 0, i32 5
  %f6 = getelementptr inbounds %MctfTask, ptr %pt, i32 0, i32 6
  %f7 = getelementptr inbounds %MctfTask, ptr %pt, i32 0, i32 7
  store ptr %in_all,  ptr %f0, align 8
  store i32 %cur_f,   ptr %f1, align 4
  store i32 %nf,      ptr %f2, align 4
  store i32 %w,       ptr %f3, align 4
  store i32 %h,       ptr %f4, align 4
  store ptr %dst_buf, ptr %f5, align 8
  store i32 %y0,      ptr %f6, align 4
  store i32 %y1,      ptr %f7, align 4
  %ti_n = add nuw nsw i32 %ti, 1
  %tic  = icmp slt i32 %ti_n, %nt
  br i1 %tic, label %fill_l, label %run_t

run_t:
  br i1 %has_p, label %spawn_l, label %run_st
spawn_l:
  %si = phi i32 [ 1, %run_t ], [ %si_n, %spawn_l ]
  %si64 = zext i32 %si to i64
  %ps_tid = getelementptr inbounds [8 x ptr], ptr %tids, i64 0, i64 %si64
  %ps_tk  = getelementptr inbounds [8 x %MctfTask], ptr %tasks, i64 0, i64 %si64
  %_pc = call i32 @pthread_create(ptr %ps_tid, ptr null, ptr @mctf_band_worker, ptr %ps_tk)
  %si_n = add nuw nsw i32 %si, 1
  %sic  = icmp slt i32 %si_n, %nt
  br i1 %sic, label %spawn_l, label %run_t0
run_t0:
  %t0_m = getelementptr inbounds [8 x %MctfTask], ptr %tasks, i64 0, i64 0
  %_r0  = call ptr @mctf_band_worker(ptr %t0_m)
  br label %join_l
join_l:
  %ji = phi i32 [ 1, %run_t0 ], [ %ji_n, %join_l ]
  %ji64 = zext i32 %ji to i64
  %pj_tid = getelementptr inbounds [8 x ptr], ptr %tids, i64 0, i64 %ji64
  %j_tid  = load ptr, ptr %pj_tid, align 8
  %_pj = call i32 @pthread_join(ptr %j_tid, ptr null)
  %ji_n = add nuw nsw i32 %ji, 1
  %jic  = icmp slt i32 %ji_n, %nt
  br i1 %jic, label %join_l, label %ret_now
run_st:
  %t0 = getelementptr inbounds [8 x %MctfTask], ptr %tasks, i64 0, i64 0
  %_rs = call ptr @mctf_band_worker(ptr %t0)
  ret void
ret_now:
  ret void
}
