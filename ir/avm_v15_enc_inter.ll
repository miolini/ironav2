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
  i32, [18 x i16], [33 x i16], i32, [6 x i16], i32, i32,
  i32, [108 x i16], [308 x i16], [24 x i16],
  i32, [144 x i16], [24 x i16], [18 x i16], [1024 x i8], [64 x i8], i32,
  [18 x i16], [10 x i16], [80 x i16], [11 x i16], [8 x i16], [11 x i16], i32,
  i32, [6 x i16], [28 x i16],
  [63 x i16], [168 x i16], [168 x i16], [162 x i16]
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
  [336 x i16], [8 x [672 x i8]], [8 x [12 x i8]],
  ptr,
  [13 x ptr], [13 x ptr], [13 x ptr],
  [4 x ptr], i32,
  [264 x i16], [8 x [528 x i8]],
  [30 x i16], [12 x i16], [45 x i16], i32,
  [18 x i16], [36 x i16], [8 x [282 x i8]],
  i32, i32, [8 x [7 x i32]], [8 x i32], [8 x ptr], ptr, i32, i32,
  i32, [18 x i16], [18 x i16], [8 x [72 x i8]],
  [8 x [360 x i8]],
  i32, i32, ptr,
  [24 x i16], [8 x [48 x i8]],
  [9 x i16], [8 x [18 x i8]],
  [42 x i16], [8 x [84 x i8]],
  [8 x [880 x i8]],
  i32, [24 x i16], [32 x i16], [6 x i16], [8 x [124 x i8]],
  [72 x i16], [6 x i16], [8 x [156 x i8]],
  [7 x i32], [42 x i32], [28 x i16], [7 x i32], [7 x i32],
  [8 x i16], [36 x i16], [8 x i16], [7 x i16], [8 x [118 x i8]],
  [168 x i16], [168 x i16], [8 x [672 x i8]]
}

@avm_enc_cwp_wt = private constant [10 x i8] [
  i8 8, i8 12, i8 4, i8 10, i8 6,
  i8 8, i8 12, i8 4, i8 20, i8 -4
], align 1

define internal void @enc_write_cwp_idx(ptr %ictx, ptr %e, i32 %upd, i32 %cwp_n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %in, %cont ]
  %o = mul i32 %i, 6
  %o64 = zext i32 %o to i64
  %pc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 75, i64 %o64
  %is_stop = icmp eq i32 %i, %cwp_n
  %sym = select i1 %is_stop, i32 0, i32 1
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %sym, ptr %pc, i32 2, i32 %upd)
  br i1 %is_stop, label %done, label %cont
cont:
  %in = add i32 %i, 1
  %lt4 = icmp slt i32 %in, 4
  br i1 %lt4, label %loop, label %done
done:
  ret void
}

@enc_mfmv_ictx = internal thread_local global ptr null, align 8
@enc_mfmv_use  = internal thread_local global i32 0, align 4
@enc_expl_pack = internal thread_local global i32 0, align 4
@enc_opfl_mode = internal thread_local global i32 0, align 4
define void @avm_v15_enc_set_opfl(i32 %m) {
entry:
  store i32 %m, ptr @enc_opfl_mode, align 4
  ret void
}
@avm_lr_orig_y = external thread_local global ptr
@avm_inter_dq_map = internal thread_local global ptr null, align 8
@avm_inter_dq_sbc = internal thread_local global i32 0, align 4
@enc_gm0_r = internal thread_local global i32 0, align 4
@enc_gm0_c = internal thread_local global i32 0, align 4
@enc_gm1_r = internal thread_local global i32 0, align 4
@enc_gm1_c = internal thread_local global i32 0, align 4
@enc_gmv_type = internal thread_local global [7 x i32] zeroinitializer, align 4
@enc_gmv_mat  = internal thread_local global [42 x i32] zeroinitializer, align 4
@enc_gmv_abcd = internal thread_local global [28 x i16] zeroinitializer, align 2
@enc_gmv_aff  = internal thread_local global [7 x i32] zeroinitializer, align 4
@enc_gmv_wok  = internal thread_local global [7 x i32] zeroinitializer, align 4
@enc_gmv_nref = internal thread_local global i32 1, align 4

declare void @avm_enc_lr_dpb_save(ptr, ptr)
declare void @avm_enc_lr_dpb_load(ptr, ptr)

%AvmEncFrameCtx = type {
  ptr, i32, i32, i32, ptr, ptr, i32, i32, i32, i32, i32,
  [7 x i32], [42 x i32], [28 x i16], [7 x i32], [7 x i32], i32,
  [8 x i32], [8 x i32]
}

define void @avm_enc_frame_ctx_save(ptr %dst) {
entry:
  %v0  = load ptr, ptr @enc_mfmv_ictx, align 8
  %v1  = load i32, ptr @enc_mfmv_use, align 4
  %v2  = load i32, ptr @enc_expl_pack, align 4
  %v3  = load i32, ptr @enc_opfl_mode, align 4
  %v4  = load ptr, ptr @avm_lr_orig_y, align 8
  %v5  = load ptr, ptr @avm_inter_dq_map, align 8
  %v6  = load i32, ptr @avm_inter_dq_sbc, align 4
  %v7  = load i32, ptr @enc_gm0_r, align 4
  %v8  = load i32, ptr @enc_gm0_c, align 4
  %v9  = load i32, ptr @enc_gm1_r, align 4
  %v10 = load i32, ptr @enc_gm1_c, align 4
  %v16 = load i32, ptr @enc_gmv_nref, align 4
  %p0  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 0
  %p1  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 1
  %p2  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 2
  %p3  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 3
  %p4  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 4
  %p5  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 5
  %p6  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 6
  %p7  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 7
  %p8  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 8
  %p9  = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 9
  %p10 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 10
  %p11 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 11, i64 0
  %p12 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 12, i64 0
  %p13 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 13, i64 0
  %p14 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 14, i64 0
  %p15 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 15, i64 0
  %p16 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 16
  %p17 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 17, i64 0
  %p18 = getelementptr inbounds %AvmEncFrameCtx, ptr %dst, i32 0, i32 18, i64 0
  store ptr %v0,  ptr %p0,  align 8
  store i32 %v1,  ptr %p1,  align 4
  store i32 %v2,  ptr %p2,  align 4
  store i32 %v3,  ptr %p3,  align 4
  store ptr %v4,  ptr %p4,  align 8
  store ptr %v5,  ptr %p5,  align 8
  store i32 %v6,  ptr %p6,  align 4
  store i32 %v7,  ptr %p7,  align 4
  store i32 %v8,  ptr %p8,  align 4
  store i32 %v9,  ptr %p9,  align 4
  store i32 %v10, ptr %p10, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p11, ptr align 4 @enc_gmv_type, i64 28,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p12, ptr align 4 @enc_gmv_mat,  i64 168, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p13, ptr align 2 @enc_gmv_abcd, i64 56,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p14, ptr align 4 @enc_gmv_aff,  i64 28,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %p15, ptr align 4 @enc_gmv_wok,  i64 28,  i1 false)
  store i32 %v16, ptr %p16, align 4
  call void @avm_enc_lr_dpb_save(ptr %p17, ptr %p18)
  ret void
}

define void @avm_enc_frame_ctx_load(ptr %src) {
entry:
  %p0  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 0
  %p1  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 1
  %p2  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 2
  %p3  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 3
  %p4  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 4
  %p5  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 5
  %p6  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 6
  %p7  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 7
  %p8  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 8
  %p9  = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 9
  %p10 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 10
  %p11 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 11, i64 0
  %p12 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 12, i64 0
  %p13 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 13, i64 0
  %p14 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 14, i64 0
  %p15 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 15, i64 0
  %p16 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 16
  %p17 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 17, i64 0
  %p18 = getelementptr inbounds %AvmEncFrameCtx, ptr %src, i32 0, i32 18, i64 0
  %v0  = load ptr, ptr %p0,  align 8
  %v1  = load i32, ptr %p1,  align 4
  %v2  = load i32, ptr %p2,  align 4
  %v3  = load i32, ptr %p3,  align 4
  %v4  = load ptr, ptr %p4,  align 8
  %v5  = load ptr, ptr %p5,  align 8
  %v6  = load i32, ptr %p6,  align 4
  %v7  = load i32, ptr %p7,  align 4
  %v8  = load i32, ptr %p8,  align 4
  %v9  = load i32, ptr %p9,  align 4
  %v10 = load i32, ptr %p10, align 4
  %v16 = load i32, ptr %p16, align 4
  store ptr %v0,  ptr @enc_mfmv_ictx, align 8
  store i32 %v1,  ptr @enc_mfmv_use, align 4
  store i32 %v2,  ptr @enc_expl_pack, align 4
  store i32 %v3,  ptr @enc_opfl_mode, align 4
  store ptr %v4,  ptr @avm_lr_orig_y, align 8
  store ptr %v5,  ptr @avm_inter_dq_map, align 8
  store i32 %v6,  ptr @avm_inter_dq_sbc, align 4
  store i32 %v7,  ptr @enc_gm0_r, align 4
  store i32 %v8,  ptr @enc_gm0_c, align 4
  store i32 %v9,  ptr @enc_gm1_r, align 4
  store i32 %v10, ptr @enc_gm1_c, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 @enc_gmv_type, ptr align 4 %p11, i64 28,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 @enc_gmv_mat,  ptr align 4 %p12, i64 168, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 @enc_gmv_abcd, ptr align 2 %p13, i64 56,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 @enc_gmv_aff,  ptr align 4 %p14, i64 28,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 @enc_gmv_wok,  ptr align 4 %p15, i64 28,  i1 false)
  store i32 %v16, ptr @enc_gmv_nref, align 4
  call void @avm_enc_lr_dpb_load(ptr %p17, ptr %p18)
  ret void
}

define void @avm_v15_enc_mfmv_clone(ptr %dst_ictx, ptr %dst_tmv_cur) {
entry:
  %src = load ptr, ptr @enc_mfmv_ictx, align 8
  %has = icmp ne ptr %src, null
  br i1 %has, label %go, label %ret_now
go:
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %dst_ictx, ptr align 8 %src, i64 524288, i1 false)
  %p64 = getelementptr inbounds %AvmInterCtx, ptr %dst_ictx, i32 0, i32 64
  store ptr %dst_tmv_cur, ptr %p64, align 8
  br label %ret_now
ret_now:
  ret void
}

define void @avm_v15_enc_bind_mfmv(ptr %ictx) {
entry:
  store ptr %ictx, ptr @enc_mfmv_ictx, align 8
  ret void
}

define i64 @avm_enc_frame_ctx_size() {
entry:
  ret i64 1024
}

declare void @avm_v15_write_gmv_hdr(ptr, i32, ptr, ptr)
declare i32  @avm_v15_get_shear_params(ptr, ptr, ptr)
declare void @avm_cur_gmv_2d(ptr, i32, i32, i32, i32, i32, ptr, ptr)
declare void @avm_v15_warp_affine_block(ptr, i32, i32, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, ptr, ptr, i32)

declare void @avm_v15_dec_set_tmv_buf(ptr, ptr, i64)
declare void @avm_v15_mfmv_project_frame(ptr)
declare void @avm_v15_mfmv_save_frame(ptr, i32, i32)
declare void @avm_rank_ref_frames(ptr)
declare void @avm_set_explicit_refs(ptr, i32)
declare void @avm_v15_set_delta_q(ptr, i32, i32)
declare void @avm_v15_reset_tile_q(ptr)
declare void @avm_v15_enc_write_delta_q(ptr, ptr, i32, i32)
declare i32  @avm_v15_enc_preview_qstep(ptr, i32, i32)
declare i32  @avm_v15_enc_preview_qstep_uv(ptr, i32, i32)
declare void @avm_v15_set_uv_dq(ptr, i32)

define void @avm_v15_enc_set_explicit_refs(i32 %pk) {
entry:
  store i32 %pk, ptr @enc_expl_pack, align 4
  ret void
}

define void @avm_v15_set_inter_dq(ptr %dq_map, i32 %sb_cols) {
entry:
  store ptr %dq_map, ptr @avm_inter_dq_map, align 8
  store i32 %sb_cols, ptr @avm_inter_dq_sbc, align 4
  ret void
}
declare i32 @avm_enc_lr_dpb_count()
declare void @avm_enc_lr_dpb_update(i32, i32)
declare void @avm_v15_write_lr_hdr_y(ptr, i32, i32, i32, ptr, i32)
declare void @avm_enc_sb_restoration(ptr, ptr, i32, i32, i32, i32, i32, i32)
declare i32 @avm_v15_ns_wiener_solve_y_8bit(ptr, ptr, i32, i32, i32, ptr)
declare void @avm_v15_ns_wiener_frame_y_8bit(ptr, ptr, ptr, i32, i32, i32, ptr, ptr, i32, ptr, i32)
declare void @avm_v15_copy_lr_lpf_rows(ptr, ptr, i32, i32)
declare i32 @avm_v15_ns_wiener_solve_uv_8bit(ptr, ptr, ptr, i32, i32, i32, i32, ptr)
declare void @avm_v15_ns_wiener_frame_uv_8bit(ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, ptr, ptr, i32, ptr, i32)
declare void @avm_v15_copy_lr_lpf_rows_uv(ptr, ptr, i32, i32)
declare void @avm_mt_lr(ptr, ptr, ptr, ptr, i32, i32, i32, ptr, ptr, i32, ptr, i32)
declare void @avm_mt_lr_uv(ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, ptr, ptr, i32, ptr, i32)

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
  %nc = call ptr @malloc(i64 524288)
  call void @llvm.memset.p0.i64(ptr align 8 %nc, i8 0, i64 524288, i1 false)
  store ptr %nc, ptr @enc_mfmv_ictx, align 8
  br label %have_c
have_c:
  %ctx = phi ptr [ %cur, %set_on ], [ %nc, %alloc_c ]
  %p_s16_em = getelementptr inbounds %AvmInterCtx, ptr %ctx, i32 0, i32 35, i64 16
  store i32 261031680, ptr %p_s16_em, align 4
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
declare i32 @avm_calc_compref_ctx(ptr, i1, i32, i32, i1, i32, i32, i1, i32, i32, i1, i32, i32, i32, i32)
declare i32 @avm_calc_filter_ctx(ptr, i32, i1, i32, i32, i1, i32, i32, i1, i32, i32, i1, i32, i32, i32, i1)
declare i32 @avm_calc_sngl_mode_ctx(i1, i32, i32, i1, i32, i32, i32, i32, i32, i32, i32)
declare i32 @avm_calc_comp01_ctxs(i1, i32, i1, i32)
declare void @avm_v15_avg_pred_8bit(ptr, i32, ptr, i32, i32, i32)
declare void @avm_setup_comp_ref_mv_list(ptr, i32, i32, i32, i32, i32, i32, ptr, ptr, ptr, ptr)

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
declare i32 @ironav2_metal_me_prepare(ptr, ptr, ptr, i32, i32)
declare i32 @ironav2_metal_me_lookup_sr(ptr, ptr, i32, i32, ptr, ptr)
declare void @ironav2_metal_me_clear()
declare void @enc_fwd_dct_quant_ex(ptr, i32, ptr, i32, i32, i32, ptr, i32)
declare void @enc_fwd_dct_quant_wh(ptr, i32, ptr, i32, i32, i32, i32, ptr)
declare void @enc_intra_leaf(ptr, ptr, ptr, ptr, ptr, i32, i32, i32)
declare void @enc_write_bt_split(ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32)

; Core & Inter decoder helpers (exact shared logic!)
declare void @avm_v15_core_ctx_init(ptr, i32, i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_set_cfl(ptr, i32)
declare void @avm_v15_clear_cfl_blk(ptr, i32, i32, i32, i32)
declare void @avm_v15_clear_ym_blk(ptr, i32, i32, i32, i32)
declare void @avm_v15_eval_intra_pred_sq(ptr, ptr, i32, i32, i32, ptr)
declare void @avm_v15_set_red_txtp(ptr, i32)
declare void @avm_v15_set_tx_mode(ptr, i32)
declare void @avm_v15_write_tx_part(ptr, ptr, i32, i32, i32, i32)
declare void @avm_v15_set_part_ctx(ptr, i32, i32, i32)
declare void @avm_v15_set_part_ctx_rect(ptr, i32, i32, i32, i32)
declare void @avm_v15_mark_coded_and_dc(ptr, i32, i32, i32, i32)
declare void @avm_v15_mark_coded_rect(ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_clear_txb_ent(ptr, i32, i32, i32, i32)
declare void @avm_v15_clear_txb_ent_wh(ptr, i32, i32, i32, i32, i32)
declare void @avm_v15_idct2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_itx2d_add_8bit(ptr, ptr, i32, i32, i32, i32)
declare void @avm_v15_ftx2d_c64(ptr, ptr, i32, i32, i32)
declare i64  @enc_quant_c64_rdo(ptr, i32, i32, ptr, ptr, i64)
declare void @avm_v15_idct2d_dc_add_8bit(i32, ptr, i32, i32)
declare void @avm_v15_idct2d_wh_add_8bit(ptr, ptr, i32, i32, i32)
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
declare void @avm_v15_iiblend_8bit(ptr, i32, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr)
declare void @avm_v15_w_mask_420_8bit(ptr, i32, ptr, ptr, i32, i32, ptr, i32, i32)
declare void @avm_v15_mask_blend_8bit(ptr, i32, ptr, ptr, i32, i32, ptr)
declare void @avm_v15_wedge_gen_masks(i32, i32, i32, ptr, ptr, ptr)
declare void @avm_v15_write_wedge_tmvp(ptr, i32, i32, i32, i32, i32, ptr)
declare i32  @avm_calc_comp_type_ctx(ptr, i1, i32, i1, i32, i32, i32)
@avm_wedge_idx2ad = external constant [68 x i8]
@enc_wedge_cands  = private constant [12 x i8] [
  i8 0, i8 11, i8 12, i8 19, i8 26, i8 27, i8 38, i8 47, i8 53, i8 59, i8 4, i8 23
], align 1

; Fast 12-orientation COMP_INTER_WEDGE RDO (returns 1 if wedge beats best_cost, writing widx & wsgn)
define internal i32 @enc_eval_wedge_rdo(ptr %y_src, i32 %ys, i32 %bx, i32 %by,
                                        ptr %cp_p0, ptr %cp_p1, i32 %bw, i32 %bh,
                                        i32 %lam_mv, i32 %best_cost, ptr %out_widx, ptr %out_wsgn) {
entry:
  %mx = call i32 @llvm.smax.i32(i32 %bw, i32 %bh)
  %ok_mx = icmp sle i32 %mx, 64
  br i1 %ok_mx, label %go, label %ret0
ret0:
  ret i32 0
go:
  %wmask = alloca [4096 x i8], align 16
  %tmp   = alloca [4096 x i8], align 16
  %wpen  = mul i32 %lam_mv, 7
  br label %lp
lp:
  %i   = phi i32 [ 0, %go ], [ %in, %lp ]
  %bc  = phi i32 [ %best_cost, %go ], [ %bcn, %lp ]
  %bwv = phi i32 [ -1, %go ], [ %bwvn, %lp ]
  %bsv = phi i32 [ 0, %go ], [ %bsvn, %lp ]
  %i64 = zext i32 %i to i64
  %pc  = getelementptr inbounds [12 x i8], ptr @enc_wedge_cands, i64 0, i64 %i64
  %wi8 = load i8, ptr %pc, align 1
  %wi  = zext i8 %wi8 to i32
  call void @avm_v15_wedge_gen_masks(i32 %wi, i32 %bw, i32 %bh, ptr %wmask, ptr null, ptr null)
  call void @avm_v15_mask_blend_8bit(ptr %tmp, i32 %bw, ptr %cp_p0, ptr %cp_p1, i32 %bw, i32 %bh, ptr %wmask)
  %sd0 = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %tmp, i32 %bw, i32 %bh)
  call void @avm_v15_mask_blend_8bit(ptr %tmp, i32 %bw, ptr %cp_p1, ptr %cp_p0, i32 %bw, i32 %bh, ptr %wmask)
  %sd1 = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %tmp, i32 %bw, i32 %bh)
  %s1b = icmp slt i32 %sd1, %sd0
  %sd  = select i1 %s1b, i32 %sd1, i32 %sd0
  %sg  = zext i1 %s1b to i32
  %cst = add i32 %sd, %wpen
  %bt  = icmp slt i32 %cst, %bc
  %bcn  = select i1 %bt, i32 %cst, i32 %bc
  %bwvn = select i1 %bt, i32 %wi,  i32 %bwv
  %bsvn = select i1 %bt, i32 %sg,  i32 %bsv
  %in   = add nuw nsw i32 %i, 1
  %more = icmp slt i32 %in, 12
  br i1 %more, label %lp, label %fin
fin:
  %won = icmp sge i32 %bwvn, 0
  br i1 %won, label %ret1, label %ret0
ret1:
  store i32 %bwvn, ptr %out_widx, align 4
  store i32 %bsvn, ptr %out_wsgn, align 4
  ret i32 1
}

define internal void @enc_write_comp_mask(ptr %ictx, ptr %e, i32 %upd,
                                          i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl,
                                          i32 %bw_mi, i32 %bh_mi, i32 %ct_f, i32 %ms_f) {
entry:
  %mn_mi = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %ok_sz = icmp sge i32 %mn_mi, 2
  br i1 %ok_sz, label %wr_hm, label %done
wr_hm:
  %mc_ctx = call i32 @avm_calc_comp_type_ctx(ptr %ictx, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 0, i32 1)
  %mc_o   = mul i32 %mc_ctx, 6
  %mc_o64 = zext i32 %mc_o to i64
  %p_mcc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 87, i64 %mc_o64
  %hm_b   = icmp ne i32 %ct_f, 0
  %hm_sym = zext i1 %hm_b to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %hm_sym, ptr %p_mcc, i32 2, i32 %upd)
  br i1 %hm_b, label %wr_seg, label %done
wr_seg:
  %mx_mi  = call i32 @llvm.smax.i32(i32 %bw_mi, i32 %bh_mi)
  %has_w  = icmp sle i32 %mx_mi, 16
  br i1 %has_w, label %wr_wtd, label %wr_sgn
wr_wtd:
  %is_wdg = icmp eq i32 %ct_f, 2
  %wtd_s  = select i1 %is_wdg, i32 0, i32 1
  %p_mcwc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 88, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %wtd_s, ptr %p_mcwc, i32 2, i32 %upd)
  br i1 %is_wdg, label %wr_wedge, label %wr_sgn
wr_wedge:
  %widx  = lshr i32 %ms_f, 1
  %wsgn  = and i32 %ms_f, 1
  %wi64  = zext i32 %widx to i64
  %pad   = getelementptr inbounds [68 x i8], ptr @avm_wedge_idx2ad, i64 0, i64 %wi64
  %ad8   = load i8, ptr %pad, align 1
  %ad    = zext i8 %ad8 to i32
  %ang   = lshr i32 %ad, 2
  %dist  = and i32 %ad, 3
  %quad  = udiv i32 %ang, 5
  %q5    = mul i32 %quad, 5
  %ar    = sub i32 %ang, %q5
  %p_wq  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 95, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %quad, ptr %p_wq, i32 4, i32 %upd)
  %ao    = mul i32 %quad, 9
  %ao64  = zext i32 %ao to i64
  %p_wa  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 96, i64 %ao64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %ar, ptr %p_wa, i32 5, i32 %upd)
  %am1   = sub i32 %ang, 1
  %d2_a  = icmp uge i32 %am1, 9
  %d2_b  = icmp eq i32 %ang, 5
  %use_d2 = or i1 %d2_a, %d2_b
  br i1 %use_d2, label %wr_wd2, label %wr_wd4
wr_wd2:
  %dm1   = sub i32 %dist, 1
  %p_wd2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 98, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %dm1, ptr %p_wd2, i32 3, i32 %upd)
  br label %wr_wsgn
wr_wd4:
  %p_wd4 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 97, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %dist, ptr %p_wd4, i32 4, i32 %upd)
  br label %wr_wsgn
wr_wsgn:
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %wsgn)
  br label %done
wr_sgn:
  call void @avm_v15_msac_enc_bit(ptr %e, i32 %ms_f)
  br label %done
done:
  ret void
}
declare void @avm_v15_mc_prep_16bit(ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_avg_prep_8bit(ptr, i32, ptr, ptr, i32, i32)
declare void @avm_v15_wtd_avg_prep_8bit(ptr, i32, ptr, ptr, i32, i32, i32)
declare void @avm_v15_refine_mv_pred_8bit(ptr, ptr, i32, i32, i32, ptr, ptr, ptr, ptr, i32, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32, i32)
declare void @avm_v15_opfl_pred_8bit(ptr, ptr, i32, i32, i32, ptr, ptr, ptr, ptr, i32, ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32, i32)
declare void @avm_inter_reset_cdfs(ptr)
declare ptr @avm_mi_ptr(ptr, i32, i32)
declare void @avm_mi_fill_rect(ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_mi_fill_mv1(ptr, i32, i32, i32, i32, i32, i32)
declare void @avm_mi_fill_cwp(ptr, i32, i32, i32, i32, i32, i32)
declare void @avm_setup_ref_mv_list(ptr, i32, i32, i32, i32, i32, ptr, ptr)
declare void @avm_setup_comp_ref_mv_list_cwp(ptr, i32, i32, i32, i32, i32, i32, ptr, ptr, ptr, ptr, ptr)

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

  ; explicit_ref_frame_map (seqhdr.explicit_ref_frame_map=1): 1b flag + (if 1: 3b n_ref + n_ref*3b refidx)
  %epk_h = load i32, ptr @enc_expl_pack, align 4
  %enr_h = and i32 %epk_h, 15
  %has_epk_h = icmp ne i32 %enr_h, 0
  br i1 %has_epk_h, label %w_erf_on, label %w_erf_off
w_erf_off:
  call void @av2_bw_write_bit(ptr %bw, i32 0)
  br label %w_erf_done
w_erf_on:
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  %enr_h64 = zext i32 %enr_h to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %enr_h64, i32 3)
  br label %w_erf_lp
w_erf_lp:
  %ei_h = phi i32 [ 0, %w_erf_on ], [ %ei_hn, %w_erf_lp ]
  %esh0 = mul i32 %ei_h, 3
  %esh  = add i32 %esh0, 4
  %es0  = lshr i32 %epk_h, %esh
  %es   = and i32 %es0, 7
  %es64 = zext i32 %es to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %es64, i32 3)
  %ei_hn = add i32 %ei_h, 1
  %em_h  = icmp slt i32 %ei_hn, %enr_h
  br i1 %em_h, label %w_erf_lp, label %w_erf_done
w_erf_done:

  ; use_ref_frame_mvs (1b, since seqhdr.ref_frame_mvs=1, sbsz=64x64 -> no sample_step bit)
  %em_u = load i32, ptr @enc_mfmv_use, align 4
  call void @av2_bw_write_bit(ptr %bw, i32 %em_u)

  ; opfl_refine_type (seqhdr.opfl_refine == 3 AUTO: 00 = NONE, 01 = ALL, 1 = SWITCHABLE)
  %eop_m = load i32, ptr @enc_opfl_mode, align 4
  %eop_al = icmp eq i32 %eop_m, 2
  %eop_b  = select i1 %eop_al, i64 1, i64 0
  call void @av2_bw_write_bits(ptr %bw, i64 %eop_b, i32 2)

  ; allow_ibc=0(1b)
  call void @av2_bw_write_bit(ptr %bw, i32 0)

  ; fr_mv_precision: 1 (1b -> QPEL, mvp=2, prec=5)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  ; interp_filter: switchable=1(1b -> DAV2D_FILTER_SWITCHABLE, saves 2 header bits & enables REGULAR/SMOOTH/SHARP per block!)
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  ; frame_motion_modes (seq_hdr has MM_INTERINTRA + frame_motion_modes_present=1 -> 1 bit: enable MM_INTERINTRA=1!)
  call void @av2_bw_write_bit(ptr %bw, i32 1)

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
  ; seg_en=0(1b), qm_en=0(1b), delta_q_present (1b + 2b res_log2=2 if active) when base_q != 0
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 2)
  %qnz = icmp ne i32 %base_q, 0
  br i1 %qnz, label %w_dq_chk, label %w_dbf
w_dq_chk:
  %idq_mp_h = load ptr, ptr @avm_inter_dq_map, align 8
  %idq_on_h = icmp ne ptr %idq_mp_h, null
  br i1 %idq_on_h, label %w_dq1, label %w_dq0
w_dq1:
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 2, i32 2)
  br label %w_dbf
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
  ; tx_mode=1 (SWITCHABLE=2, 1b -> bit 4 = 16), reference_mode=ref_mode (1b), skip_mode=ref_mode (1b), reduced_txtp_set=0 (2b -> 00: full ADST/FlipADST!)
  %rm_b3 = shl i32 %ref_mode, 3
  %sk_b2 = shl i32 %ref_mode, 2
  %mb5_0 = or i32 %rm_b3, %sk_b2
  %mb5_32 = or i32 %mb5_0, 16
  %mb5_64 = zext i32 %mb5_32 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %mb5_64, i32 5)
  ; Normative AV2 Global Motion frame header (dav2d/src/obu.c:2120-2182)
  %gm_nr_w = load i32, ptr @enc_gmv_nref, align 4
  call void @avm_v15_write_gmv_hdr(ptr %bw, i32 %gm_nr_w, ptr @enc_gmv_type, ptr @enc_gmv_mat)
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
declare <4 x i32> @llvm.abs.v4i32(<4 x i32>, i1)
declare i32 @llvm.vector.reduce.add.v4i32(<4 x i32>)

define internal i32 @enc_sad_rect_raw(ptr %src, i32 %src_st, ptr %ref, i32 %ref_st,
                                      i32 %w, i32 %h, i32 %bx, i32 %by,
                                      i32 %dx, i32 %dy, i32 %bw, i32 %bh, i32 %step) {
entry:
  %st_s = sext i32 %src_st to i64
  %st_r = sext i32 %ref_st to i64
  %rx_s = add i32 %bx, %dx
  %ry_s = add i32 %by, %dy
  %rx_e = add i32 %rx_s, %bw
  %ry_e = add i32 %ry_s, %bh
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
  %syc = icmp slt i32 %sjn, %bh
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
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %ly, label %done
done:
  %st2 = mul i32 %step, %step
  %scaled = mul i32 %sad_x, %st2
  ret i32 %scaled
}

define internal i32 @enc_sad_sq_raw(ptr %src, i32 %src_st, ptr %ref, i32 %ref_st,
                                    i32 %w, i32 %h, i32 %bx, i32 %by,
                                    i32 %dx, i32 %dy, i32 %bw, i32 %step) {
entry:
  %r = call i32 @enc_sad_rect_raw(ptr %src, i32 %src_st, ptr %ref, i32 %ref_st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %dx, i32 %dy, i32 %bw, i32 %bw, i32 %step)
  ret i32 %r
}

define internal i32 @enc_sad_rect_buf(ptr %src, i32 %src_st, i32 %bx, i32 %by, ptr %pred, i32 %bw, i32 %bh) {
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
  %byc = icmp slt i32 %bjn, %bh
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
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %ly, label %done
done:
  ret i32 %sad_x
}

define internal i32 @enc_sad_sq_buf(ptr %src, i32 %src_st, i32 %bx, i32 %by, ptr %pred, i32 %bw) {
entry:
  %r = call i32 @enc_sad_rect_buf(ptr %src, i32 %src_st, i32 %bx, i32 %by, ptr %pred, i32 %bw, i32 %bw)
  ret i32 %r
}

; NEON <4 x i32> 4x4 Hadamard SATD for arbitrary (bw x bh) multiples of 4 (pred stride = bw)
; Returns (sum |H4(src - pred)| + 1) >> 1 (standard x264/SVT-AV1 SATD scale!)
define internal i32 @enc_satd_rect_buf(ptr %src, i32 %src_st, i32 %bx, i32 %by, ptr %pred, i32 %bw, i32 %bh) {
entry:
  %st_s  = sext i32 %src_st to i64
  %st_2  = shl i64 %st_s, 1
  %st_3  = add i64 %st_2, %st_s
  %st_4  = shl i64 %st_s, 2
  %bw64  = zext i32 %bw to i64
  %bw_2  = shl i64 %bw64, 1
  %bw_3  = add i64 %bw_2, %bw64
  %bw_4  = shl i64 %bw64, 2
  %by64  = sext i32 %by to i64
  %bx64  = sext i32 %bx to i64
  %so0   = mul i64 %by64, %st_s
  %so    = add i64 %so0, %bx64
  %sp0   = getelementptr inbounds i8, ptr %src, i64 %so
  br label %by_l

by_l:
  %y   = phi i32 [ 0, %entry ], [ %yn, %by_e ]
  %sp  = phi ptr [ %sp0, %entry ], [ %sp_n, %by_e ]
  %pp  = phi ptr [ %pred, %entry ], [ %pp_n, %by_e ]
  %sy  = phi i32 [ 0, %entry ], [ %sx, %by_e ]
  br label %bx_l

bx_l:
  %x   = phi i32 [ 0, %by_l ], [ %xn, %bx_l ]
  %sc  = phi i32 [ %sy, %by_l ], [ %sx, %bx_l ]
  %x64 = zext i32 %x to i64
  %s0p = getelementptr inbounds i8, ptr %sp, i64 %x64
  %s1p = getelementptr inbounds i8, ptr %s0p, i64 %st_s
  %s2p = getelementptr inbounds i8, ptr %s0p, i64 %st_2
  %s3p = getelementptr inbounds i8, ptr %s0p, i64 %st_3
  %p0p = getelementptr inbounds i8, ptr %pp, i64 %x64
  %p1p = getelementptr inbounds i8, ptr %p0p, i64 %bw64
  %p2p = getelementptr inbounds i8, ptr %p0p, i64 %bw_2
  %p3p = getelementptr inbounds i8, ptr %p0p, i64 %bw_3

  %sv0 = load <4 x i8>, ptr %s0p, align 1
  %sv1 = load <4 x i8>, ptr %s1p, align 1
  %sv2 = load <4 x i8>, ptr %s2p, align 1
  %sv3 = load <4 x i8>, ptr %s3p, align 1
  %pv0 = load <4 x i8>, ptr %p0p, align 1
  %pv1 = load <4 x i8>, ptr %p1p, align 1
  %pv2 = load <4 x i8>, ptr %p2p, align 1
  %pv3 = load <4 x i8>, ptr %p3p, align 1

  %sw0 = zext <4 x i8> %sv0 to <4 x i32>
  %sw1 = zext <4 x i8> %sv1 to <4 x i32>
  %sw2 = zext <4 x i8> %sv2 to <4 x i32>
  %sw3 = zext <4 x i8> %sv3 to <4 x i32>
  %pw0 = zext <4 x i8> %pv0 to <4 x i32>
  %pw1 = zext <4 x i8> %pv1 to <4 x i32>
  %pw2 = zext <4 x i8> %pv2 to <4 x i32>
  %pw3 = zext <4 x i8> %pv3 to <4 x i32>

  %r0 = sub <4 x i32> %sw0, %pw0
  %r1 = sub <4 x i32> %sw1, %pw1
  %r2 = sub <4 x i32> %sw2, %pw2
  %r3 = sub <4 x i32> %sw3, %pw3

  ; Vertical 4-point Hadamard
  %t0 = add <4 x i32> %r0, %r1
  %t1 = sub <4 x i32> %r0, %r1
  %t2 = add <4 x i32> %r2, %r3
  %t3 = sub <4 x i32> %r2, %r3
  %v0 = add <4 x i32> %t0, %t2
  %v1 = add <4 x i32> %t1, %t3
  %v2 = sub <4 x i32> %t0, %t2
  %v3 = sub <4 x i32> %t1, %t3

  ; 4x4 Transpose
  %u0 = shufflevector <4 x i32> %v0, <4 x i32> %v1, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %u1 = shufflevector <4 x i32> %v0, <4 x i32> %v1, <4 x i32> <i32 1, i32 5, i32 3, i32 7>
  %u2 = shufflevector <4 x i32> %v2, <4 x i32> %v3, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %u3 = shufflevector <4 x i32> %v2, <4 x i32> %v3, <4 x i32> <i32 1, i32 5, i32 3, i32 7>
  %c0 = shufflevector <4 x i32> %u0, <4 x i32> %u2, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %c1 = shufflevector <4 x i32> %u1, <4 x i32> %u3, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %c2 = shufflevector <4 x i32> %u0, <4 x i32> %u2, <4 x i32> <i32 2, i32 3, i32 6, i32 7>
  %c3 = shufflevector <4 x i32> %u1, <4 x i32> %u3, <4 x i32> <i32 2, i32 3, i32 6, i32 7>

  ; Horizontal 4-point Hadamard
  %q0 = add <4 x i32> %c0, %c1
  %q1 = sub <4 x i32> %c0, %c1
  %q2 = add <4 x i32> %c2, %c3
  %q3 = sub <4 x i32> %c2, %c3
  %h0 = add <4 x i32> %q0, %q2
  %h1 = add <4 x i32> %q1, %q3
  %h2 = sub <4 x i32> %q0, %q2
  %h3 = sub <4 x i32> %q1, %q3

  %a0 = call <4 x i32> @llvm.abs.v4i32(<4 x i32> %h0, i1 false)
  %a1 = call <4 x i32> @llvm.abs.v4i32(<4 x i32> %h1, i1 false)
  %a2 = call <4 x i32> @llvm.abs.v4i32(<4 x i32> %h2, i1 false)
  %a3 = call <4 x i32> @llvm.abs.v4i32(<4 x i32> %h3, i1 false)
  %s01 = add <4 x i32> %a0, %a1
  %s23 = add <4 x i32> %a2, %a3
  %sall = add <4 x i32> %s01, %s23
  %blk = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %sall)
  %sx  = add i32 %sc, %blk
  %xn  = add nuw nsw i32 %x, 4
  %xc  = icmp slt i32 %xn, %bw
  br i1 %xc, label %bx_l, label %by_e

by_e:
  %sp_n = getelementptr inbounds i8, ptr %sp, i64 %st_4
  %pp_n = getelementptr inbounds i8, ptr %pp, i64 %bw_4
  %yn   = add nuw nsw i32 %y, 4
  %yc   = icmp slt i32 %yn, %bh
  br i1 %yc, label %by_l, label %satd_done

satd_done:
  %sp1  = add i32 %sx, 1
  %res  = lshr i32 %sp1, 1
  ret i32 %res
}

@me_dx_tbl = private constant [8 x i32] [ i32 0, i32 0, i32 -1, i32 1, i32 -1, i32 1, i32 -1, i32 1 ], align 4
@me_dy_tbl = private constant [8 x i32] [ i32 -1, i32 1, i32 0, i32 0, i32 -1, i32 -1, i32 1, i32 1 ], align 4

; Fast multi-scale diamond full-pel + half-pel + qpel ME for square bw (8, 16, 32)
; Early-outs immediately if (0,0) or predictor SAD <= bw*bw*2!
; Fast AV2 shell-MVD bit-cost estimator: returns lam_mv * est_bits(dr, dc) (dr, dc in 1/8-pel units)
define internal i32 @enc_mvd_cost(i32 %dr, i32 %dc, i32 %lam_mv) {
entry:
  %adr0 = call i32 @llvm.abs.i32(i32 %dr, i1 false)
  %adc0 = call i32 @llvm.abs.i32(i32 %dc, i1 false)
  %adr  = lshr i32 %adr0, 1
  %adc  = lshr i32 %adc0, 1
  %r_nz = icmp ne i32 %adr, 0
  %c_nz = icmp ne i32 %adc, 0
  %rp1  = add i32 %adr, 1
  %cp1  = add i32 %adc, 1
  %lzr  = call i32 @llvm.ctlz.i32(i32 %rp1, i1 true)
  %lzc  = call i32 @llvm.ctlz.i32(i32 %cp1, i1 true)
  %br0  = sub i32 32, %lzr
  %bc0  = sub i32 32, %lzc
  %br1  = shl i32 %br0, 1
  %bc1  = shl i32 %bc0, 1
  %br2  = add i32 %br1, 1
  %bc2  = add i32 %bc1, 1
  %br   = select i1 %r_nz, i32 %br2, i32 1
  %bc   = select i1 %c_nz, i32 %bc2, i32 1
  %bits = add i32 %br, %bc
  %cost = mul i32 %bits, %lam_mv
  ret i32 %cost
}

; Fast 0.1ms 16x16-strided global pan estimator over [-128..+128] x [-96..+96]
define internal void @enc_est_global_mv(ptr %src, ptr %ref, i32 %w, i32 %h, ptr %out_r, ptr %out_c) {
entry:
  store i32 0, ptr %out_r, align 4
  store i32 0, ptr %out_c, align 4
  %ok_w = icmp sge i32 %w, 384
  %ok_h = icmp sge i32 %h, 256
  %ok   = and i1 %ok_w, %ok_h
  br i1 %ok, label %run, label %ret_now
ret_now:
  ret void
run:
  %w64 = sext i32 %w to i64
  %x0  = lshr i32 %w, 2
  %x1  = sub i32 %w, %x0
  %y0  = lshr i32 %h, 2
  %y1  = sub i32 %h, %y0
  ; Clamp search bounds so [x0+dx, x1+dx) and [y0+dy, y1+dy) stay strictly in bounds
  %rx_lim = call i32 @llvm.smin.i32(i32 %x0, i32 128)
  %ry_lim = call i32 @llvm.smin.i32(i32 %y0, i32 96)
  %rx_min = sub i32 0, %rx_lim
  %ry_min = sub i32 0, %ry_lim
  ; Compute (0,0) baseline SAD
  br label %z_y
z_y:
  %zy = phi i32 [ %y0, %run ], [ %zy_n, %z_ye ]
  %zs = phi i32 [ 0, %run ], [ %zx_s, %z_ye ]
  %zy64 = sext i32 %zy to i64
  %zr = mul i64 %zy64, %w64
  br label %z_x
z_x:
  %zx = phi i32 [ %x0, %z_y ], [ %zx_n, %z_x ]
  %zc = phi i32 [ %zs, %z_y ], [ %zx_s, %z_x ]
  %zx64 = sext i32 %zx to i64
  %zo = add i64 %zr, %zx64
  %ps0 = getelementptr inbounds i8, ptr %src, i64 %zo
  %pr0 = getelementptr inbounds i8, ptr %ref, i64 %zo
  %vs0 = load i8, ptr %ps0, align 1
  %vr0 = load i8, ptr %pr0, align 1
  %zs0 = zext i8 %vs0 to i32
  %zr0 = zext i8 %vr0 to i32
  %zd0 = sub i32 %zs0, %zr0
  %za0 = call i32 @llvm.abs.i32(i32 %zd0, i1 false)
  %zx_s = add i32 %zc, %za0
  %zx_n = add i32 %zx, 16
  %zxc = icmp slt i32 %zx_n, %x1
  br i1 %zxc, label %z_x, label %z_ye
z_ye:
  %zy_n = add i32 %zy, 16
  %zyc = icmp slt i32 %zy_n, %y1
  br i1 %zyc, label %z_y, label %s1_init

s1_init:
  br label %s1_dy
s1_dy:
  %dy1 = phi i32 [ %ry_min, %s1_init ], [ %dy1_n, %s1_dye ]
  %by1 = phi i32 [ 0, %s1_init ], [ %by1_e, %s1_dye ]
  %bx1 = phi i32 [ 0, %s1_init ], [ %bx1_e, %s1_dye ]
  %bs1 = phi i32 [ %zx_s, %s1_init ], [ %bs1_e, %s1_dye ]
  br label %s1_dx
s1_dx:
  %dx1 = phi i32 [ %rx_min, %s1_dy ], [ %dx1_n, %s1_dxe ]
  %by1c = phi i32 [ %by1, %s1_dy ], [ %by1_e, %s1_dxe ]
  %bx1c = phi i32 [ %bx1, %s1_dy ], [ %bx1_e, %s1_dxe ]
  %bs1c = phi i32 [ %bs1, %s1_dy ], [ %bs1_e, %s1_dxe ]
  %dy1_64 = sext i32 %dy1 to i64
  %dx1_64 = sext i32 %dx1 to i64
  %d1_ro  = mul i64 %dy1_64, %w64
  %d1_off = add i64 %d1_ro, %dx1_64
  br label %s1_py
s1_py:
  %py1 = phi i32 [ %y0, %s1_dx ], [ %py1_n, %s1_pye ]
  %ps1 = phi i32 [ 0, %s1_dx ], [ %px1_s, %s1_pye ]
  %py1_64 = sext i32 %py1 to i64
  %pr1_r  = mul i64 %py1_64, %w64
  br label %s1_px
s1_px:
  %px1 = phi i32 [ %x0, %s1_py ], [ %px1_n, %s1_px ]
  %pc1 = phi i32 [ %ps1, %s1_py ], [ %px1_s, %s1_px ]
  %px1_64 = sext i32 %px1 to i64
  %so1 = add i64 %pr1_r, %px1_64
  %ro1 = add i64 %so1, %d1_off
  %p_s1 = getelementptr inbounds i8, ptr %src, i64 %so1
  %p_r1 = getelementptr inbounds i8, ptr %ref, i64 %ro1
  %v_s1 = load i8, ptr %p_s1, align 1
  %v_r1 = load i8, ptr %p_r1, align 1
  %z_s1 = zext i8 %v_s1 to i32
  %z_r1 = zext i8 %v_r1 to i32
  %df1  = sub i32 %z_s1, %z_r1
  %ad1  = call i32 @llvm.abs.i32(i32 %df1, i1 false)
  %px1_s = add i32 %pc1, %ad1
  %px1_n = add i32 %px1, 16
  %px1c = icmp slt i32 %px1_n, %x1
  br i1 %px1c, label %s1_px, label %s1_pye
s1_pye:
  %py1_n = add i32 %py1, 16
  %py1c  = icmp slt i32 %py1_n, %y1
  br i1 %py1c, label %s1_py, label %s1_dxe
s1_dxe:
  %bt1   = icmp slt i32 %px1_s, %bs1c
  %by1_e = select i1 %bt1, i32 %dy1,   i32 %by1c
  %bx1_e = select i1 %bt1, i32 %dx1,   i32 %bx1c
  %bs1_e = select i1 %bt1, i32 %px1_s, i32 %bs1c
  %dx1_n = add i32 %dx1, 16
  %dx1c  = icmp sle i32 %dx1_n, %rx_lim
  br i1 %dx1c, label %s1_dx, label %s1_dye
s1_dye:
  %dy1_n = add i32 %dy1, 16
  %dy1c  = icmp sle i32 %dy1_n, %ry_lim
  br i1 %dy1c, label %s1_dy, label %s2_init

s2_init:
  ; Stage 2: refine +/-12 step 4 around (by1_e, bx1_e)
  %r2_y0 = sub i32 %by1_e, 12
  %r2_y1 = add i32 %by1_e, 12
  %r2_x0 = sub i32 %bx1_e, 12
  %r2_x1 = add i32 %bx1_e, 12
  %s2_ymin = call i32 @llvm.smax.i32(i32 %r2_y0, i32 %ry_min)
  %s2_ymax = call i32 @llvm.smin.i32(i32 %r2_y1, i32 %ry_lim)
  %s2_xmin = call i32 @llvm.smax.i32(i32 %r2_x0, i32 %rx_min)
  %s2_xmax = call i32 @llvm.smin.i32(i32 %r2_x1, i32 %rx_lim)
  br label %s2_dy
s2_dy:
  %dy2 = phi i32 [ %s2_ymin, %s2_init ], [ %dy2_n, %s2_dye ]
  %by2 = phi i32 [ %by1_e, %s2_init ], [ %by2_e, %s2_dye ]
  %bx2 = phi i32 [ %bx1_e, %s2_init ], [ %bx2_e, %s2_dye ]
  %bs2 = phi i32 [ %bs1_e, %s2_init ], [ %bs2_e, %s2_dye ]
  br label %s2_dx
s2_dx:
  %dx2 = phi i32 [ %s2_xmin, %s2_dy ], [ %dx2_n, %s2_dxe ]
  %by2c = phi i32 [ %by2, %s2_dy ], [ %by2_e, %s2_dxe ]
  %bx2c = phi i32 [ %bx2, %s2_dy ], [ %bx2_e, %s2_dxe ]
  %bs2c = phi i32 [ %bs2, %s2_dy ], [ %bs2_e, %s2_dxe ]
  %dy2_64 = sext i32 %dy2 to i64
  %dx2_64 = sext i32 %dx2 to i64
  %d2_ro  = mul i64 %dy2_64, %w64
  %d2_off = add i64 %d2_ro, %dx2_64
  br label %s2_py
s2_py:
  %py2 = phi i32 [ %y0, %s2_dx ], [ %py2_n, %s2_pye ]
  %ps2 = phi i32 [ 0, %s2_dx ], [ %px2_s, %s2_pye ]
  %py2_64 = sext i32 %py2 to i64
  %pr2_r  = mul i64 %py2_64, %w64
  br label %s2_px
s2_px:
  %px2 = phi i32 [ %x0, %s2_py ], [ %px2_n, %s2_px ]
  %pc2 = phi i32 [ %ps2, %s2_py ], [ %px2_s, %s2_px ]
  %px2_64 = sext i32 %px2 to i64
  %so2 = add i64 %pr2_r, %px2_64
  %ro2 = add i64 %so2, %d2_off
  %p_s2 = getelementptr inbounds i8, ptr %src, i64 %so2
  %p_r2 = getelementptr inbounds i8, ptr %ref, i64 %ro2
  %v_s2 = load i8, ptr %p_s2, align 1
  %v_r2 = load i8, ptr %p_r2, align 1
  %z_s2 = zext i8 %v_s2 to i32
  %z_r2 = zext i8 %v_r2 to i32
  %df2  = sub i32 %z_s2, %z_r2
  %ad2  = call i32 @llvm.abs.i32(i32 %df2, i1 false)
  %px2_s = add i32 %pc2, %ad2
  %px2_n = add i32 %px2, 16
  %px2c = icmp slt i32 %px2_n, %x1
  br i1 %px2c, label %s2_px, label %s2_pye
s2_pye:
  %py2_n = add i32 %py2, 16
  %py2c  = icmp slt i32 %py2_n, %y1
  br i1 %py2c, label %s2_py, label %s2_dxe
s2_dxe:
  %bt2   = icmp slt i32 %px2_s, %bs2c
  %by2_e = select i1 %bt2, i32 %dy2,   i32 %by2c
  %bx2_e = select i1 %bt2, i32 %dx2,   i32 %bx2c
  %bs2_e = select i1 %bt2, i32 %px2_s, i32 %bs2c
  %dx2_n = add i32 %dx2, 4
  %dx2c  = icmp sle i32 %dx2_n, %s2_xmax
  br i1 %dx2c, label %s2_dx, label %s2_dye
s2_dye:
  %dy2_n = add i32 %dy2, 4
  %dy2c  = icmp sle i32 %dy2_n, %s2_ymax
  br i1 %dy2c, label %s2_dy, label %fin_gm

fin_gm:
  ; Only adopt global shift when it beats (0,0) SAD by at least 10%
  %z_90 = mul i32 %zx_s, 9
  %b_10 = mul i32 %bs2_e, 10
  %adopt = icmp slt i32 %b_10, %z_90
  %fr = select i1 %adopt, i32 %by2_e, i32 0
  %fc = select i1 %adopt, i32 %bx2_e, i32 0
  store i32 %fr, ptr %out_r, align 4
  store i32 %fc, ptr %out_c, align 4
  ret void
}

; Fast 0.25ms 4-param ROT_ZOOM Global Motion estimator (12 interior 16x16 patches -> diagonal LLS -> AV2 quant -> warp SAD gate)
; Returns 2 (ROT_ZOOM) if valid & >=6% SAD better than IDENTITY, else 0 (IDENTITY).
define internal i32 @enc_est_global_rotzoom(ptr %src, ptr %ref, i32 %w, i32 %h,
                                            i32 %init_r, i32 %init_c,
                                            ptr %out_mat6, ptr %out_abcd4, ptr %out_aff) {
entry:
  %px_a = alloca [12 x double], align 8
  %py_a = alloca [12 x double], align 8
  %pu_a = alloca [12 x double], align 8
  %pv_a = alloca [12 x double], align 8
  %wbuf = alloca [256 x i8], align 16
  %w_ok = icmp sge i32 %w, 320
  %h_ok = icmp sge i32 %h, 240
  %sz_ok = and i1 %w_ok, %h_ok
  br i1 %sz_ok, label %init_pts, label %ret_id

init_pts:
  %w64   = zext i32 %w to i64
  %stepx = ashr i32 %w, 2
  %stepy = sdiv i32 %h, 3
  %x0_0  = ashr i32 %w, 3
  %y0_0  = sdiv i32 %h, 6
  %x0_a  = and i32 %x0_0, -4
  %y0_a  = and i32 %y0_0, -4
  %stx_a = and i32 %stepx, -4
  %sty_a = and i32 %stepy, -4
  br label %iy_l

iy_l:
  %iy   = phi i32 [ 0, %init_pts ], [ %iyn, %iy_e ]
  %nin  = phi i32 [ 0, %init_pts ], [ %nin_x, %iy_e ]
  %sumx = phi double [ 0.0, %init_pts ], [ %sumx_x, %iy_e ]
  %sumy = phi double [ 0.0, %init_pts ], [ %sumy_x, %iy_e ]
  %sumu = phi double [ 0.0, %init_pts ], [ %sumu_x, %iy_e ]
  %sumv = phi double [ 0.0, %init_pts ], [ %sumv_x, %iy_e ]
  %iyd  = icmp sge i32 %iy, 3
  br i1 %iyd, label %fit_chk, label %ix_init
ix_init:
  %py_o = mul i32 %iy, %sty_a
  %py_p = add i32 %y0_a, %py_o
  br label %ix_l
ix_l:
  %ix    = phi i32 [ 0, %ix_init ], [ %ixn, %ix_e ]
  %nin_c = phi i32 [ %nin, %ix_init ], [ %nin_n, %ix_e ]
  %sx_c  = phi double [ %sumx, %ix_init ], [ %sx_n, %ix_e ]
  %sy_c  = phi double [ %sumy, %ix_init ], [ %sy_n, %ix_e ]
  %su_c  = phi double [ %sumu, %ix_init ], [ %su_n, %ix_e ]
  %sv_c  = phi double [ %sumv, %ix_init ], [ %sv_n, %ix_e ]
  %ixd   = icmp sge i32 %ix, 4
  br i1 %ixd, label %iy_e, label %pt_chk
pt_chk:
  %px_o  = mul i32 %ix, %stx_a
  %px_p  = add i32 %x0_a, %px_o
  ; Skip flat patches (sky/walls) using 4-corner gradient check
  %py64  = zext i32 %py_p to i64
  %px64  = zext i32 %px_p to i64
  %py8   = add i64 %py64, 8
  %ro0   = mul i64 %py64, %w64
  %ro8   = mul i64 %py8,  %w64
  %o00   = add i64 %ro0, %px64
  %o08   = add i64 %o00, 8
  %o80   = add i64 %ro8, %px64
  %o88   = add i64 %o80, 8
  %p00   = getelementptr inbounds i8, ptr %src, i64 %o00
  %p08   = getelementptr inbounds i8, ptr %src, i64 %o08
  %p80   = getelementptr inbounds i8, ptr %src, i64 %o80
  %p88   = getelementptr inbounds i8, ptr %src, i64 %o88
  %v00   = load i8, ptr %p00, align 1
  %v08   = load i8, ptr %p08, align 1
  %v80   = load i8, ptr %p80, align 1
  %v88   = load i8, ptr %p88, align 1
  %z00   = zext i8 %v00 to i32
  %z08   = zext i8 %v08 to i32
  %z80   = zext i8 %v80 to i32
  %z88   = zext i8 %v88 to i32
  %dg0   = sub i32 %z00, %z88
  %dg1   = sub i32 %z08, %z80
  %adg0  = call i32 @llvm.abs.i32(i32 %dg0, i1 false)
  %adg1  = call i32 @llvm.abs.i32(i32 %dg1, i1 false)
  %grad  = add i32 %adg0, %adg1
  %tx_ok = icmp sge i32 %grad, 6
  br i1 %tx_ok, label %c1_y, label %ix_e

  ; Stage 1: coarse ±6 step-2 around (init_c, init_r)
c1_y:
  %c1_dy = phi i32 [ -6, %pt_chk ], [ %c1_dyn, %c1_ye ]
  %c1_bs = phi i32 [ 2147483647, %pt_chk ], [ %c1_bsx, %c1_ye ]
  %c1_bx = phi i32 [ %init_c, %pt_chk ], [ %c1_bxx, %c1_ye ]
  %c1_by = phi i32 [ %init_r, %pt_chk ], [ %c1_byx, %c1_ye ]
  %ry1   = add i32 %init_r, %c1_dy
  br label %c1_x
c1_x:
  %c1_dx = phi i32 [ -6, %c1_y ], [ %c1_dxn, %c1_x ]
  %c1_sc = phi i32 [ %c1_bs, %c1_y ], [ %c1_bsx, %c1_x ]
  %c1_xc = phi i32 [ %c1_bx, %c1_y ], [ %c1_bxx, %c1_x ]
  %c1_yc = phi i32 [ %c1_by, %c1_y ], [ %c1_byx, %c1_x ]
  %rx1   = add i32 %init_c, %c1_dx
  %s1    = call i32 @enc_sad_sq_raw(ptr %src, i32 %w, ptr %ref, i32 %w, i32 %w, i32 %h, i32 %px_p, i32 %py_p, i32 %rx1, i32 %ry1, i32 16, i32 2)
  %bt1   = icmp slt i32 %s1, %c1_sc
  %c1_bsx = select i1 %bt1, i32 %s1,  i32 %c1_sc
  %c1_bxx = select i1 %bt1, i32 %rx1, i32 %c1_xc
  %c1_byx = select i1 %bt1, i32 %ry1, i32 %c1_yc
  %c1_dxn = add i32 %c1_dx, 2
  %c1_dxc = icmp sle i32 %c1_dxn, 6
  br i1 %c1_dxc, label %c1_x, label %c1_ye
c1_ye:
  %c1_dyn = add i32 %c1_dy, 2
  %c1_dyc = icmp sle i32 %c1_dyn, 6
  br i1 %c1_dyc, label %c1_y, label %c2_y

  ; Stage 2: fine ±1 step-1 around (c1_bxx, c1_byx)
c2_y:
  %c2_dy = phi i32 [ -1, %c1_ye ], [ %c2_dyn, %c2_ye ]
  %c2_bs = phi i32 [ %c1_bsx, %c1_ye ], [ %c2_bsx, %c2_ye ]
  %c2_bx = phi i32 [ %c1_bxx, %c1_ye ], [ %c2_bxx, %c2_ye ]
  %c2_by = phi i32 [ %c1_byx, %c1_ye ], [ %c2_byx, %c2_ye ]
  %ry2   = add i32 %c1_byx, %c2_dy
  br label %c2_x
c2_x:
  %c2_dx = phi i32 [ -1, %c2_y ], [ %c2_dxn, %c2_x ]
  %c2_sc = phi i32 [ %c2_bs, %c2_y ], [ %c2_bsx, %c2_x ]
  %c2_xc = phi i32 [ %c2_bx, %c2_y ], [ %c2_bxx, %c2_x ]
  %c2_yc = phi i32 [ %c2_by, %c2_y ], [ %c2_byx, %c2_x ]
  %rx2   = add i32 %c1_bxx, %c2_dx
  %s2    = call i32 @enc_sad_sq_raw(ptr %src, i32 %w, ptr %ref, i32 %w, i32 %w, i32 %h, i32 %px_p, i32 %py_p, i32 %rx2, i32 %ry2, i32 16, i32 2)
  %bt2   = icmp slt i32 %s2, %c2_sc
  %c2_bsx = select i1 %bt2, i32 %s2,  i32 %c2_sc
  %c2_bxx = select i1 %bt2, i32 %rx2, i32 %c2_xc
  %c2_byx = select i1 %bt2, i32 %ry2, i32 %c2_yc
  %c2_dxn = add i32 %c2_dx, 1
  %c2_dxc = icmp sle i32 %c2_dxn, 1
  br i1 %c2_dxc, label %c2_x, label %c2_ye
c2_ye:
  %c2_dyn = add i32 %c2_dy, 1
  %c2_dyc = icmp sle i32 %c2_dyn, 1
  br i1 %c2_dyc, label %c2_y, label %pt_add

pt_add:
  %px_ctr = add i32 %px_p, 8
  %py_ctr = add i32 %py_p, 8
  %fx     = sitofp i32 %px_ctr to double
  %fy     = sitofp i32 %py_ctr to double
  %fu     = sitofp i32 %c2_bxx to double
  %fv     = sitofp i32 %c2_byx to double
  %ni64   = zext i32 %nin_c to i64
  %p_pxa  = getelementptr inbounds [12 x double], ptr %px_a, i64 0, i64 %ni64
  %p_pya  = getelementptr inbounds [12 x double], ptr %py_a, i64 0, i64 %ni64
  %p_pua  = getelementptr inbounds [12 x double], ptr %pu_a, i64 0, i64 %ni64
  %p_pva  = getelementptr inbounds [12 x double], ptr %pv_a, i64 0, i64 %ni64
  store double %fx, ptr %p_pxa, align 8
  store double %fy, ptr %p_pya, align 8
  store double %fu, ptr %p_pua, align 8
  store double %fv, ptr %p_pva, align 8
  %nin_a  = add nuw nsw i32 %nin_c, 1
  %sx_a   = fadd double %sx_c, %fx
  %sy_a   = fadd double %sy_c, %fy
  %su_a   = fadd double %su_c, %fu
  %sv_a   = fadd double %sv_c, %fv
  br label %ix_e

ix_e:
  %nin_n = phi i32    [ %nin_c, %pt_chk ], [ %nin_a, %pt_add ]
  %sx_n  = phi double [ %sx_c,  %pt_chk ], [ %sx_a,  %pt_add ]
  %sy_n  = phi double [ %sy_c,  %pt_chk ], [ %sy_a,  %pt_add ]
  %su_n  = phi double [ %su_c,  %pt_chk ], [ %su_a,  %pt_add ]
  %sv_n  = phi double [ %sv_c,  %pt_chk ], [ %sv_a,  %pt_add ]
  %ixn   = add nuw nsw i32 %ix, 1
  br label %ix_l
iy_e:
  %nin_x  = phi i32    [ %nin_c, %ix_l ]
  %sumx_x = phi double [ %sx_c,  %ix_l ]
  %sumy_x = phi double [ %sy_c,  %ix_l ]
  %sumu_x = phi double [ %su_c,  %ix_l ]
  %sumv_x = phi double [ %sv_c,  %ix_l ]
  %iyn    = add nuw nsw i32 %iy, 1
  br label %iy_l

fit_chk:
  %has_5 = icmp sge i32 %nin, 5
  br i1 %has_5, label %fit_lls, label %ret_id

fit_lls:
  %fn  = sitofp i32 %nin to double
  %mx  = fdiv double %sumx, %fn
  %my  = fdiv double %sumy, %fn
  %mu  = fdiv double %sumu, %fn
  %mv  = fdiv double %sumv, %fn
  br label %lls_lp
lls_lp:
  %li   = phi i32    [ 0, %fit_lls ], [ %lin, %lls_lp ]
  %s_d  = phi double [ 0.0, %fit_lls ], [ %sd_n, %lls_lp ]
  %s_a  = phi double [ 0.0, %fit_lls ], [ %sa_n, %lls_lp ]
  %s_b  = phi double [ 0.0, %fit_lls ], [ %sb_n, %lls_lp ]
  %li64 = zext i32 %li to i64
  %plx  = getelementptr inbounds [12 x double], ptr %px_a, i64 0, i64 %li64
  %ply  = getelementptr inbounds [12 x double], ptr %py_a, i64 0, i64 %li64
  %plu  = getelementptr inbounds [12 x double], ptr %pu_a, i64 0, i64 %li64
  %plv  = getelementptr inbounds [12 x double], ptr %pv_a, i64 0, i64 %li64
  %lx   = load double, ptr %plx, align 8
  %ly   = load double, ptr %ply, align 8
  %lu   = load double, ptr %plu, align 8
  %lv   = load double, ptr %plv, align 8
  %xc   = fsub double %lx, %mx
  %yc   = fsub double %ly, %my
  %uc   = fsub double %lu, %mu
  %vc   = fsub double %lv, %mv
  %x2   = fmul double %xc, %xc
  %y2   = fmul double %yc, %yc
  %r2   = fadd double %x2, %y2
  %sd_n = fadd double %s_d, %r2
  %xucu = fmul double %xc, %uc
  %ycvc = fmul double %yc, %vc
  %da   = fadd double %xucu, %ycvc
  %sa_n = fadd double %s_a, %da
  %ycuc = fmul double %yc, %uc
  %xcvc = fmul double %xc, %vc
  %db   = fsub double %ycuc, %xcvc
  %sb_n = fadd double %s_b, %db
  %lin  = add nuw nsw i32 %li, 1
  %lic  = icmp slt i32 %lin, %nin
  br i1 %lic, label %lls_lp, label %lls_fin

lls_fin:
  %sd_ok = fcmp ogt double %sd_n, 1.0
  br i1 %sd_ok, label %lls_quant, label %ret_id

lls_quant:
  %fa  = fdiv double %sa_n, %sd_n
  %fb  = fdiv double %sb_n, %sd_n
  %amx = fmul double %fa, %mx
  %bmy = fmul double %fb, %my
  %tx0 = fsub double %mu, %amx
  %ftx = fsub double %tx0, %bmy
  %bmx = fmul double %fb, %mx
  %amy = fmul double %fa, %my
  %ty0 = fadd double %mv, %bmx
  %fty = fsub double %ty0, %amy
  ; Quantize to AV2 ROT_ZOOM grid (a,b in 1/1024; tx,ty in 1/8)
  %aq0 = fmul double %fa, 1024.0
  %bq0 = fmul double %fb, 1024.0
  %tq0 = fmul double %ftx, 8.0
  %tq1 = fmul double %fty, 8.0
  %aq_n = fcmp olt double %aq0, 0.0
  %aq_p = fadd double %aq0, 0.5
  %aq_m = fsub double %aq0, 0.5
  %aq_r = select i1 %aq_n, double %aq_m, double %aq_p
  %aq_i = fptosi double %aq_r to i32
  %bq_n = fcmp olt double %bq0, 0.0
  %bq_p = fadd double %bq0, 0.5
  %bq_m = fsub double %bq0, 0.5
  %bq_r = select i1 %bq_n, double %bq_m, double %bq_p
  %bq_i = fptosi double %bq_r to i32
  %t0_n = fcmp olt double %tq0, 0.0
  %t0_p = fadd double %tq0, 0.5
  %t0_m = fsub double %tq0, 0.5
  %t0_r = select i1 %t0_n, double %t0_m, double %t0_p
  %t0_i = fptosi double %t0_r to i32
  %t1_n = fcmp olt double %tq1, 0.0
  %t1_p = fadd double %tq1, 0.5
  %t1_m = fsub double %tq1, 0.5
  %t1_r = select i1 %t1_n, double %t1_m, double %t1_p
  %t1_i = fptosi double %t1_r to i32
  %aq_c0 = call i32 @llvm.smax.i32(i32 %aq_i, i32 -511)
  %aq_c  = call i32 @llvm.smin.i32(i32 %aq_c0, i32 511)
  %bq_c0 = call i32 @llvm.smax.i32(i32 %bq_i, i32 -511)
  %bq_c  = call i32 @llvm.smin.i32(i32 %bq_c0, i32 511)
  %t0_c0 = call i32 @llvm.smax.i32(i32 %t0_i, i32 -16383)
  %t0_c  = call i32 @llvm.smin.i32(i32 %t0_c0, i32 16383)
  %t1_c0 = call i32 @llvm.smax.i32(i32 %t1_i, i32 -16383)
  %t1_c  = call i32 @llvm.smin.i32(i32 %t1_c0, i32 16383)
  ; Require non-trivial global motion (|tx|>=0.5px or |ty|>=0.5px or zoom/rot != 0)
  %at0   = call i32 @llvm.abs.i32(i32 %t0_c, i1 false)
  %at1   = call i32 @llvm.abs.i32(i32 %t1_c, i1 false)
  %nz_t0 = icmp sge i32 %at0, 4
  %nz_t1 = icmp sge i32 %at1, 4
  %nz_a  = icmp ne i32 %aq_c, 0
  %nz_b  = icmp ne i32 %bq_c, 0
  %nz_01 = or i1 %nz_t0, %nz_t1
  %nz_ab = or i1 %nz_a, %nz_b
  %is_nt = or i1 %nz_01, %nz_ab
  br i1 %is_nt, label %fill_mat, label %ret_id

fill_mat:
  %m0    = shl i32 %t0_c, 13
  %m1    = shl i32 %t1_c, 13
  %m2d   = shl i32 %aq_c, 6
  %m2    = add i32 %m2d, 65536
  %m3    = shl i32 %bq_c, 6
  %m4    = sub i32 0, %m3
  %p0    = getelementptr inbounds i32, ptr %out_mat6, i64 0
  %p1    = getelementptr inbounds i32, ptr %out_mat6, i64 1
  %p2    = getelementptr inbounds i32, ptr %out_mat6, i64 2
  %p3    = getelementptr inbounds i32, ptr %out_mat6, i64 3
  %p4    = getelementptr inbounds i32, ptr %out_mat6, i64 4
  %p5    = getelementptr inbounds i32, ptr %out_mat6, i64 5
  store i32 %m0, ptr %p0, align 4
  store i32 %m1, ptr %p1, align 4
  store i32 %m2, ptr %p2, align 4
  store i32 %m3, ptr %p3, align 4
  store i32 %m4, ptr %p4, align 4
  store i32 %m2, ptr %p5, align 4
  %sh_rc = call i32 @avm_v15_get_shear_params(ptr %out_mat6, ptr %out_abcd4, ptr %out_aff)
  %sh_ok = icmp eq i32 %sh_rc, 0
  br i1 %sh_ok, label %verify_sad, label %ret_id

verify_sad:
  ; Verify warp_affine beats IDENTITY (0,0) by >= 6% across the 12 sampled patches!
  %aff_v = load i32, ptr %out_aff, align 4
  %wp7   = add i32 %w, 7
  %hp7   = add i32 %h, 7
  %iw8   = lshr i32 %wp7, 3
  %ih8   = lshr i32 %hp7, 3
  %iw4   = shl i32 %iw8, 1
  %ih4   = shl i32 %ih8, 1
  br label %vy_l
vy_l:
  %vy  = phi i32 [ 0, %verify_sad ], [ %vyn, %vy_e ]
  %sw  = phi i32 [ 0, %verify_sad ], [ %sw_x, %vy_e ]
  %si  = phi i32 [ 0, %verify_sad ], [ %si_x, %vy_e ]
  %vyd = icmp sge i32 %vy, 3
  br i1 %vyd, label %v_chk, label %vx_init
vx_init:
  %vpy0 = mul i32 %vy, %sty_a
  %vpy  = add i32 %y0_a, %vpy0
  %vby4 = lshr i32 %vpy, 2
  br label %vx_l
vx_l:
  %vx   = phi i32 [ 0, %vx_init ], [ %vxn, %vx_l ]
  %sw_c = phi i32 [ %sw, %vx_init ], [ %sw_x, %vx_l ]
  %si_c = phi i32 [ %si, %vx_init ], [ %si_x, %vx_l ]
  %vpx0 = mul i32 %vx, %stx_a
  %vpx  = add i32 %x0_a, %vpx0
  %vbx4 = lshr i32 %vpx, 2
  call void @avm_v15_warp_affine_block(ptr %ref, i32 %w, i32 %iw4, i32 %ih4, ptr %wbuf, ptr null, i32 16, i32 %vbx4, i32 %vby4, i32 4, i32 4, i32 0, i32 0, ptr %out_mat6, ptr %out_abcd4, i32 %aff_v)
  %sd_w = call i32 @enc_sad_rect_buf(ptr %src, i32 %w, i32 %vpx, i32 %vpy, ptr %wbuf, i32 16, i32 16)
  %sd_i = call i32 @enc_sad_sq_raw(ptr %src, i32 %w, ptr %ref, i32 %w, i32 %w, i32 %h, i32 %vpx, i32 %vpy, i32 0, i32 0, i32 16, i32 1)
  %sw_x = add i32 %sw_c, %sd_w
  %si_x = add i32 %si_c, %sd_i
  %vxn  = add nuw nsw i32 %vx, 1
  %vxc  = icmp slt i32 %vxn, 4
  br i1 %vxc, label %vx_l, label %vy_e
vy_e:
  %vyn  = add nuw nsw i32 %vy, 1
  br label %vy_l

v_chk:
  %sw100 = mul i32 %sw, 100
  %si85  = mul i32 %si, 85
  %wins  = icmp slt i32 %sw100, %si85
  br i1 %wins, label %ret_rz, label %ret_id

ret_rz:
  ret i32 2

ret_id:
  %ip0 = getelementptr inbounds i32, ptr %out_mat6, i64 0
  %ip1 = getelementptr inbounds i32, ptr %out_mat6, i64 1
  %ip2 = getelementptr inbounds i32, ptr %out_mat6, i64 2
  %ip3 = getelementptr inbounds i32, ptr %out_mat6, i64 3
  %ip4 = getelementptr inbounds i32, ptr %out_mat6, i64 4
  %ip5 = getelementptr inbounds i32, ptr %out_mat6, i64 5
  store i32 0,     ptr %ip0, align 4
  store i32 0,     ptr %ip1, align 4
  store i32 65536, ptr %ip2, align 4
  store i32 0,     ptr %ip3, align 4
  store i32 0,     ptr %ip4, align 4
  store i32 65536, ptr %ip5, align 4
  store i32 0, ptr %out_aff, align 4
  ret i32 0
}

; Evaluate GLOBALMV SAD + output block's (gmv_r, gmv_c) (fast-path raw SAD when IDENTITY)
define internal i32 @enc_eval_gmv_sad(ptr %ictx, i32 %ref_idx, ptr %ref_y, i32 %ys,
                                      i32 %fw, i32 %fh, ptr %y_src, i32 %bx, i32 %by,
                                      i32 %bw, i32 %bh, i32 %mi_row, i32 %mi_col,
                                      i32 %bw_mi, i32 %bh_mi, i32 %sstep, ptr %tmp_buf,
                                      ptr %out_r, ptr %out_c) {
entry:
  %rf64 = zext i32 %ref_idx to i64
  %pgt  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 %rf64
  %gt   = load i32, ptr %pgt, align 4
  %is0  = icmp eq i32 %gt, 0
  br i1 %is0, label %fast_id, label %non_id
fast_id:
  store i32 0, ptr %out_r, align 4
  store i32 0, ptr %out_c, align 4
  %s0 = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 0, i32 0, i32 %bw, i32 %bh, i32 %sstep)
  ret i32 %s0
non_id:
  call void @avm_cur_gmv_2d(ptr %ictx, i32 %ref_idx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %out_r, ptr %out_c)
  %mn_mi = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %gt1   = icmp sgt i32 %mn_mi, 1
  %pwok  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %rf64
  %wok   = load i32, ptr %pwok, align 4
  %wok_b = icmp ne i32 %wok, 0
  %use_w = and i1 %gt1, %wok_b
  br i1 %use_w, label %do_warp, label %do_mc
do_warp:
  %fw7 = add i32 %fw, 7
  %fh7 = add i32 %fh, 7
  %iw8 = lshr i32 %fw7, 3
  %ih8 = lshr i32 %fh7, 3
  %iw4 = shl i32 %iw8, 1
  %ih4 = shl i32 %ih8, 1
  %mo  = mul i32 %ref_idx, 6
  %mo6 = zext i32 %mo to i64
  %ao  = shl i32 %ref_idx, 2
  %ao6 = zext i32 %ao to i64
  %pm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %mo6
  %pa  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 92, i64 %ao6
  %pf  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 93, i64 %rf64
  %aff = load i32, ptr %pf, align 4
  call void @avm_v15_warp_affine_block(ptr %ref_y, i32 %ys, i32 %iw4, i32 %ih4, ptr %tmp_buf, ptr null, i32 %bw, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0, i32 0, ptr %pm, ptr %pa, i32 %aff)
  %sw  = call i32 @enc_sad_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %tmp_buf, i32 %bw, i32 %bh)
  ret i32 %sw
do_mc:
  %gr   = load i32, ptr %out_r, align 4
  %gc   = load i32, ptr %out_c, align 4
  %gr16 = shl i32 %gr, 1
  %gc16 = shl i32 %gc, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %tmp_buf, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %gr16, i32 %gc16, i32 0)
  %sm   = call i32 @enc_sad_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %tmp_buf, i32 %bw, i32 %bh)
  ret i32 %sm
}

; Predict Y, U, V for single-ref GLOBALMV (warped if gmv_warp_ok && min(bw_mi,bh_mi)>1, else mc_8bit)
define internal void @enc_pred_single_gmv(ptr %ictx, i32 %ref_idx,
                                          ptr %ref_y, ptr %ref_u, ptr %ref_v,
                                          i32 %ys, i32 %uvs, i32 %fw, i32 %fh, i32 %uv_w, i32 %uv_h,
                                          ptr %dst_y, i32 %dy_st, ptr %dst_u, ptr %dst_v, i32 %duv_st,
                                          i32 %bx, i32 %by, i32 %bw, i32 %bh,
                                          i32 %cbx, i32 %cby, i32 %cbw, i32 %cbh,
                                          i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi,
                                          i32 %gmv_r, i32 %gmv_c) {
entry:
  %rf64  = zext i32 %ref_idx to i64
  %mn_mi = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %gt1   = icmp sgt i32 %mn_mi, 1
  %pwok  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 %rf64
  %wok   = load i32, ptr %pwok, align 4
  %wok_b = icmp ne i32 %wok, 0
  %use_w = and i1 %gt1, %wok_b
  br i1 %use_w, label %do_warp, label %do_mc
do_warp:
  %fw7 = add i32 %fw, 7
  %fh7 = add i32 %fh, 7
  %iw8 = lshr i32 %fw7, 3
  %ih8 = lshr i32 %fh7, 3
  %iw4 = shl i32 %iw8, 1
  %ih4 = shl i32 %ih8, 1
  %mo  = mul i32 %ref_idx, 6
  %mo6 = zext i32 %mo to i64
  %ao  = shl i32 %ref_idx, 2
  %ao6 = zext i32 %ao to i64
  %pm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %mo6
  %pa  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 92, i64 %ao6
  %pf  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 93, i64 %rf64
  %aff = load i32, ptr %pf, align 4
  call void @avm_v15_warp_affine_block(ptr %ref_y, i32 %ys,  i32 %iw4, i32 %ih4, ptr %dst_y, ptr null, i32 %dy_st,  i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0, i32 0, ptr %pm, ptr %pa, i32 %aff)
  call void @avm_v15_warp_affine_block(ptr %ref_u, i32 %uvs, i32 %iw4, i32 %ih4, ptr %dst_u, ptr null, i32 %duv_st, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, i32 1, ptr %pm, ptr %pa, i32 %aff)
  call void @avm_v15_warp_affine_block(ptr %ref_v, i32 %uvs, i32 %iw4, i32 %ih4, ptr %dst_v, ptr null, i32 %duv_st, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1, i32 1, ptr %pm, ptr %pa, i32 %aff)
  ret void
do_mc:
  %gr16 = shl i32 %gmv_r, 1
  %gc16 = shl i32 %gmv_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %dst_y, i32 %dy_st,  i32 %bw,  i32 %bh,  i32 %bx,  i32 %by,  i32 %gr16,  i32 %gc16,  i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %dst_u, i32 %duv_st, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %gmv_r, i32 %gmv_c, i32 0)
  call void @avm_v15_mc_8bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %dst_v, i32 %duv_st, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %gmv_r, i32 %gmv_c, i32 0)
  ret void
}

; Prepare 16-bit compound plane prediction (warped for GLOBALMV_GLOBALMV when gmv_warp_ok, else mc_prep_16bit)
define internal void @enc_prep_comp_16bit(ptr %ictx, i32 %ref_idx, i1 %use_warp,
                                          ptr %ref_p, i32 %ref_st, i32 %pw, i32 %ph,
                                          ptr %dst16, i32 %bw_p, i32 %bh_p, i32 %px, i32 %py,
                                          i32 %mvr, i32 %mvc, i32 %ifilt,
                                          i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 %ss) {
entry:
  br i1 %use_warp, label %do_warp, label %do_mc
do_warp:
  %p_w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 22
  %p_h = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 23
  %fw  = load i32, ptr %p_w, align 4
  %fh  = load i32, ptr %p_h, align 4
  %fw7 = add i32 %fw, 7
  %fh7 = add i32 %fh, 7
  %iw8 = lshr i32 %fw7, 3
  %ih8 = lshr i32 %fh7, 3
  %iw4 = shl i32 %iw8, 1
  %ih4 = shl i32 %ih8, 1
  %mo  = mul i32 %ref_idx, 6
  %mo6 = zext i32 %mo to i64
  %ao  = shl i32 %ref_idx, 2
  %ao6 = zext i32 %ao to i64
  %ri6 = zext i32 %ref_idx to i64
  %pm  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 %mo6
  %pa  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 92, i64 %ao6
  %pf  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 93, i64 %ri6
  %aff = load i32, ptr %pf, align 4
  call void @avm_v15_warp_affine_block(ptr %ref_p, i32 %ref_st, i32 %iw4, i32 %ih4, ptr null, ptr %dst16, i32 %bw_p, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 %ss, i32 %ss, ptr %pm, ptr %pa, i32 %aff)
  ret void
do_mc:
  call void @avm_v15_mc_prep_16bit(ptr %ref_p, i32 %ref_st, i32 %pw, i32 %ph, ptr %dst16, i32 %bw_p, i32 %bh_p, i32 %px, i32 %py, i32 %mvr, i32 %mvc, i32 %ifilt)
  ret void
}

define internal i32 @enc_me_search_rect(ptr %src, ptr %ref, i32 %st, i32 %w, i32 %h,
                                        i32 %bx, i32 %by, i32 %pmv_r, i32 %pmv_c,
                                        i32 %bw, i32 %bh, i32 %qstep, ptr %out_r, ptr %out_c) {
entry:
  %tmp = alloca [4096 x i8], align 16
  %gpu_mx = alloca i32, align 4
  %gpu_my = alloca i32, align 4
  %is_32 = icmp sge i32 %bh, 32
  %sstep = select i1 %is_32, i32 2, i32 1
  %area  = mul i32 %bw, %bh
  ; enc_sad_rect_raw ALWAYS returns exact full-area bw*bh SAD!
  %early_th = add i32 %area, 0
  %lm0   = lshr i32 %qstep, 8
  %lam_f = call i32 @llvm.smax.i32(i32 %lm0, i32 2)
  %lam_i = add i32 %lam_f, 0
  %lam_c = add i32 %lam_f, 0

  %s0_r  = call i32 @enc_sad_rect_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 0, i32 0, i32 %bw, i32 %bh, i32 %sstep)
  %dr_0  = sub i32 0, %pmv_r
  %dc_0  = sub i32 0, %pmv_c
  %mc_0  = call i32 @enc_mvd_cost(i32 %dr_0, i32 %dc_0, i32 %lam_i)
  %s0    = add i32 %s0_r, %mc_0
  %pr_i = ashr i32 %pmv_r, 3
  %pc_i = ashr i32 %pmv_c, 3
  %p_nz0 = icmp ne i32 %pr_i, 0
  %p_nz1 = icmp ne i32 %pc_i, 0
  %p_nz  = or i1 %p_nz0, %p_nz1
  br i1 %p_nz, label %chk_pred, label %after_pred

chk_pred:
  %p_min_y = sub i32 0, %by
  %p_max_y0 = sub i32 %h, %bh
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
  %sp_r = call i32 @enc_sad_rect_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %pc_cl, i32 %pr_cl, i32 %bw, i32 %bh, i32 %sstep)
  %p_bet = icmp slt i32 %sp_r, %s0
  %ir_p = select i1 %p_bet, i32 %pr_cl, i32 0
  %ic_p = select i1 %p_bet, i32 %pc_cl, i32 0
  %bs_p = select i1 %p_bet, i32 %sp_r, i32 %s0
  %bsr_p = select i1 %p_bet, i32 %sp_r, i32 %s0_r
  br label %after_pred

after_pred:
  %ir0_p = phi i32 [ 0, %entry ], [ %ir_p, %chk_pred ]
  %ic0_p = phi i32 [ 0, %entry ], [ %ic_p, %chk_pred ]
  %bs0_p = phi i32 [ %s0, %entry ], [ %bs_p, %chk_pred ]
  %bsr0_p = phi i32 [ %s0_r, %entry ], [ %bsr_p, %chk_pred ]
  ; Also test frame-level global pan vectors (gm0, gm1) so wide-pan scenes (e.g. dogs +48,+24) are seeded instantly!
  %gm_qnz = icmp ne i32 %qstep, 0
  %gm0_rv = load i32, ptr @enc_gm0_r, align 4
  %gm0_cv = load i32, ptr @enc_gm0_c, align 4
  %gm0_or = or i32 %gm0_rv, %gm0_cv
  %gm0_nz = icmp ne i32 %gm0_or, 0
  %try_gm0 = and i1 %gm_qnz, %gm0_nz
  br i1 %try_gm0, label %eval_gm0, label %chk_gm1

eval_gm0:
  %g0_miny = sub i32 0, %by
  %g0_my0  = sub i32 %h, %bh
  %g0_my1  = sub i32 %g0_my0, %by
  %g0_my2  = sub i32 %g0_my1, 1
  %g0_maxy = call i32 @llvm.smax.i32(i32 %g0_my2, i32 %g0_miny)
  %g0_minx = sub i32 0, %bx
  %g0_mx0  = sub i32 %w, %bw
  %g0_mx1  = sub i32 %g0_mx0, %bx
  %g0_mx2  = sub i32 %g0_mx1, 1
  %g0_maxx = call i32 @llvm.smax.i32(i32 %g0_mx2, i32 %g0_minx)
  %g0_rc0  = call i32 @llvm.smax.i32(i32 %gm0_rv, i32 %g0_miny)
  %g0_rcl  = call i32 @llvm.smin.i32(i32 %g0_rc0, i32 %g0_maxy)
  %g0_cc0  = call i32 @llvm.smax.i32(i32 %gm0_cv, i32 %g0_minx)
  %g0_ccl  = call i32 @llvm.smin.i32(i32 %g0_cc0, i32 %g0_maxx)
  %g0_sr   = call i32 @enc_sad_rect_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %g0_ccl, i32 %g0_rcl, i32 %bw, i32 %bh, i32 %sstep)
  %g0_r8   = shl i32 %g0_rcl, 3
  %g0_c8   = shl i32 %g0_ccl, 3
  %g0_dr   = sub i32 %g0_r8, %pmv_r
  %g0_dc   = sub i32 %g0_c8, %pmv_c
  %g0_mc   = call i32 @enc_mvd_cost(i32 %g0_dr, i32 %g0_dc, i32 %lam_i)
  %g0_sc   = add i32 %g0_sr, %g0_mc
  %g0_bt   = icmp slt i32 %g0_sc, %bs0_p
  %ir0_g0  = select i1 %g0_bt, i32 %g0_rcl, i32 %ir0_p
  %ic0_g0  = select i1 %g0_bt, i32 %g0_ccl, i32 %ic0_p
  %bs0_g0  = select i1 %g0_bt, i32 %g0_sc,  i32 %bs0_p
  %bsr0_g0 = select i1 %g0_bt, i32 %g0_sr,  i32 %bsr0_p
  br label %chk_gm1

chk_gm1:
  %ir0_a  = phi i32 [ %ir0_p, %after_pred ], [ %ir0_g0, %eval_gm0 ]
  %ic0_a  = phi i32 [ %ic0_p, %after_pred ], [ %ic0_g0, %eval_gm0 ]
  %bs0_a  = phi i32 [ %bs0_p, %after_pred ], [ %bs0_g0, %eval_gm0 ]
  %bsr0_a = phi i32 [ %bsr0_p, %after_pred ], [ %bsr0_g0, %eval_gm0 ]
  %gm1_rv = load i32, ptr @enc_gm1_r, align 4
  %gm1_cv = load i32, ptr @enc_gm1_c, align 4
  %gm1_or = or i32 %gm1_rv, %gm1_cv
  %gm1_nz = icmp ne i32 %gm1_or, 0
  %try_gm1 = and i1 %gm_qnz, %gm1_nz
  br i1 %try_gm1, label %eval_gm1, label %after_gm

eval_gm1:
  %g1_miny = sub i32 0, %by
  %g1_my0  = sub i32 %h, %bh
  %g1_my1  = sub i32 %g1_my0, %by
  %g1_my2  = sub i32 %g1_my1, 1
  %g1_maxy = call i32 @llvm.smax.i32(i32 %g1_my2, i32 %g1_miny)
  %g1_minx = sub i32 0, %bx
  %g1_mx0  = sub i32 %w, %bw
  %g1_mx1  = sub i32 %g1_mx0, %bx
  %g1_mx2  = sub i32 %g1_mx1, 1
  %g1_maxx = call i32 @llvm.smax.i32(i32 %g1_mx2, i32 %g1_minx)
  %g1_rc0  = call i32 @llvm.smax.i32(i32 %gm1_rv, i32 %g1_miny)
  %g1_rcl  = call i32 @llvm.smin.i32(i32 %g1_rc0, i32 %g1_maxy)
  %g1_cc0  = call i32 @llvm.smax.i32(i32 %gm1_cv, i32 %g1_minx)
  %g1_ccl  = call i32 @llvm.smin.i32(i32 %g1_cc0, i32 %g1_maxx)
  %g1_sr   = call i32 @enc_sad_rect_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %g1_ccl, i32 %g1_rcl, i32 %bw, i32 %bh, i32 %sstep)
  %g1_r8   = shl i32 %g1_rcl, 3
  %g1_c8   = shl i32 %g1_ccl, 3
  %g1_dr   = sub i32 %g1_r8, %pmv_r
  %g1_dc   = sub i32 %g1_c8, %pmv_c
  %g1_mc   = call i32 @enc_mvd_cost(i32 %g1_dr, i32 %g1_dc, i32 %lam_i)
  %g1_sc   = add i32 %g1_sr, %g1_mc
  %g1_bt   = icmp slt i32 %g1_sc, %bs0_a
  %ir0_g1  = select i1 %g1_bt, i32 %g1_rcl, i32 %ir0_a
  %ic0_g1  = select i1 %g1_bt, i32 %g1_ccl, i32 %ic0_a
  %bs0_g1  = select i1 %g1_bt, i32 %g1_sc,  i32 %bs0_a
  %bsr0_g1 = select i1 %g1_bt, i32 %g1_sr,  i32 %bsr0_a
  br label %after_gm

after_gm:
  %ir0_gm  = phi i32 [ %ir0_a, %chk_gm1 ], [ %ir0_g1, %eval_gm1 ]
  %ic0_gm  = phi i32 [ %ic0_a, %chk_gm1 ], [ %ic0_g1, %eval_gm1 ]
  %bs0_gm  = phi i32 [ %bs0_a, %chk_gm1 ], [ %bs0_g1, %eval_gm1 ]
  %bsr0_gm = phi i32 [ %bsr0_a, %chk_gm1 ], [ %bsr0_g1, %eval_gm1 ]
  br i1 %gm_qnz, label %chk_gpu_me, label %after_gpu_me

chk_gpu_me:
  %gh = call i32 @ironav2_metal_me_lookup_sr(ptr %src, ptr %ref, i32 %bx, i32 %by, ptr %gpu_mx, ptr %gpu_my)
  %gh_ok = icmp ne i32 %gh, 0
  br i1 %gh_ok, label %eval_gpu_me, label %after_gpu_me

eval_gpu_me:
  %g_mx_q = load i32, ptr %gpu_mx, align 4
  %g_my_q = load i32, ptr %gpu_my, align 4
  %gmv_c = ashr i32 %g_mx_q, 2
  %gmv_r = ashr i32 %g_my_q, 2
  %gpu_miny = sub i32 0, %by
  %gpu_my0  = sub i32 %h, %bh
  %gpu_my1  = sub i32 %gpu_my0, %by
  %gpu_my2  = sub i32 %gpu_my1, 1
  %gpu_maxy = call i32 @llvm.smax.i32(i32 %gpu_my2, i32 %gpu_miny)
  %gpu_minx = sub i32 0, %bx
  %gpu_mx0  = sub i32 %w, %bw
  %gpu_mx1  = sub i32 %gpu_mx0, %bx
  %gpu_mx2  = sub i32 %gpu_mx1, 1
  %gpu_maxx = call i32 @llvm.smax.i32(i32 %gpu_mx2, i32 %gpu_minx)
  %gpu_rc0  = call i32 @llvm.smax.i32(i32 %gmv_r, i32 %gpu_miny)
  %gpu_rcl  = call i32 @llvm.smin.i32(i32 %gpu_rc0, i32 %gpu_maxy)
  %gpu_cc0  = call i32 @llvm.smax.i32(i32 %gmv_c, i32 %gpu_minx)
  %gpu_ccl  = call i32 @llvm.smin.i32(i32 %gpu_cc0, i32 %gpu_maxx)
  %gpu_sr   = call i32 @enc_sad_rect_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %gpu_ccl, i32 %gpu_rcl, i32 %bw, i32 %bh, i32 %sstep)
  %gpu_r8   = shl i32 %gpu_rcl, 3
  %gpu_c8   = shl i32 %gpu_ccl, 3
  %gpu_dr   = sub i32 %gpu_r8, %pmv_r
  %gpu_dc   = sub i32 %gpu_c8, %pmv_c
  %gpu_mc   = call i32 @enc_mvd_cost(i32 %gpu_dr, i32 %gpu_dc, i32 %lam_i)
  %gpu_sc   = add i32 %gpu_sr, %gpu_mc
  %gpu_bt   = icmp slt i32 %gpu_sc, %bs0_gm
  %ir0_g    = select i1 %gpu_bt, i32 %gpu_rcl, i32 %ir0_gm
  %ic0_g    = select i1 %gpu_bt, i32 %gpu_ccl, i32 %ic0_gm
  %bs0_g    = select i1 %gpu_bt, i32 %gpu_sc,  i32 %bs0_gm
  %bsr0_g   = select i1 %gpu_bt, i32 %gpu_sr,  i32 %bsr0_gm
  br label %after_gpu_me

after_gpu_me:
  %ir0       = phi i32 [ %ir0_gm, %after_gm ], [ %ir0_gm, %chk_gpu_me ], [ %ir0_g, %eval_gpu_me ]
  %ic0       = phi i32 [ %ic0_gm, %after_gm ], [ %ic0_gm, %chk_gpu_me ], [ %ic0_g, %eval_gpu_me ]
  %bs0       = phi i32 [ %bs0_gm, %after_gm ], [ %bs0_gm, %chk_gpu_me ], [ %bs0_g, %eval_gpu_me ]
  %bsr0      = phi i32 [ %bsr0_gm, %after_gm ], [ %bsr0_gm, %chk_gpu_me ], [ %bsr0_g, %eval_gpu_me ]
  %gpu_hit_b = phi i1  [ false, %after_gm ], [ false, %chk_gpu_me ], [ true, %eval_gpu_me ]
  %is_early = icmp sle i32 %bsr0, %early_th
  %eth_qtr  = lshr i32 %area, 2
  %is_vlow  = icmp sle i32 %bsr0, %eth_qtr
  br i1 %is_vlow, label %early_ret, label %chk_early_sp

chk_early_sp:
  br i1 %is_early, label %subpel_init, label %step_loop

early_ret:
  %er = shl i32 %ir0, 3
  %ec = shl i32 %ic0, 3
  store i32 %er, ptr %out_r, align 4
  store i32 %ec, ptr %out_c, align 4
  ret i32 %bsr0

step_loop:
  %min_dy_g = sub i32 0, %by
  %max_dy0g = sub i32 %h, %bh
  %max_dy_g = sub i32 %max_dy0g, %by
  %min_dx_g = sub i32 0, %bx
  %max_dx0g = sub i32 %w, %bw
  %max_dx_g = sub i32 %max_dx0g, %bx
  ; Fast hierarchical gate: skip 77-point coarse grid on 8x8 blocks, MCTF (qstep==0), or clean low-SAD predictors (<= 5/px)!
  %is_bw8  = icmp sle i32 %area, 128
  %is_mctf = icmp eq i32 %qstep, 0
  %skip_g0 = or i1 %is_bw8, %is_mctf
  %eth5    = mul i32 %early_th, 5
  %low_sad = icmp sle i32 %bsr0, %eth5
  %skip_g1 = or i1 %skip_g0, %low_sad
  %skip_g  = or i1 %skip_g1, %gpu_hit_b
  br i1 %skip_g, label %fine_step, label %coarse_go

coarse_go:
  ; Stage 1: 2D Coarse Grid Search around (ir0, ic0): dy in [-24..24], dx in [-40..40]
  %cstep_g  = shl i32 %sstep, 1
  br label %grid_y

grid_y:
  %gy   = phi i32 [ -24, %coarse_go ], [ %gy_n, %grid_ye ]
  %br_y = phi i32 [ %ir0, %coarse_go ], [ %br_x_e, %grid_ye ]
  %bc_y = phi i32 [ %ic0, %coarse_go ], [ %bc_x_e, %grid_ye ]
  %bs_y = phi i32 [ 2147483647, %coarse_go ], [ %bs_x_e, %grid_ye ]
  %gr0  = add i32 %ir0, %gy
  %gr_o0 = icmp slt i32 %gr0, %min_dy_g
  %gr_o1 = icmp sgt i32 %gr0, %max_dy_g
  %gr_oo = or i1 %gr_o0, %gr_o1
  br i1 %gr_oo, label %grid_ye, label %grid_x

grid_x:
  %gx   = phi i32 [ -40, %grid_y ], [ %gx_n, %grid_xn ]
  %br_x = phi i32 [ %br_y, %grid_y ], [ %br_x2, %grid_xn ]
  %bc_x = phi i32 [ %bc_y, %grid_y ], [ %bc_x2, %grid_xn ]
  %bs_x = phi i32 [ %bs_y, %grid_y ], [ %bs_x2, %grid_xn ]
  %gc0  = add i32 %ic0, %gx
  %gc_o0 = icmp slt i32 %gc0, %min_dx_g
  %gc_o1 = icmp sgt i32 %gc0, %max_dx_g
  %gc_oo = or i1 %gc_o0, %gc_o1
  br i1 %gc_oo, label %grid_xn, label %grid_eval

grid_eval:
  %gs0  = call i32 @enc_sad_rect_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %gc0, i32 %gr0, i32 %bw, i32 %bh, i32 %cstep_g)
  %gr8  = shl i32 %gr0, 3
  %gc8  = shl i32 %gc0, 3
  %gdr  = sub i32 %gr8, %pmv_r
  %gdc  = sub i32 %gc8, %pmv_c
  %gmc  = call i32 @enc_mvd_cost(i32 %gdr, i32 %gdc, i32 %lam_c)
  %gs   = add i32 %gs0, %gmc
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
  %gx_c  = icmp sle i32 %gx_n, 40
  br i1 %gx_c, label %grid_x, label %grid_ye

grid_ye:
  %br_x_e = phi i32 [ %br_y, %grid_y ], [ %br_x2, %grid_xn ]
  %bc_x_e = phi i32 [ %bc_y, %grid_y ], [ %bc_x2, %grid_xn ]
  %bs_x_e = phi i32 [ %bs_y, %grid_y ], [ %bs_x2, %grid_xn ]
  %gy_n   = add i32 %gy, 8
  %gy_c   = icmp sle i32 %gy_n, 24
  br i1 %gy_c, label %grid_y, label %grid_reval

grid_reval:
  %bs_gr0 = call i32 @enc_sad_rect_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %bc_x_e, i32 %br_x_e, i32 %bw, i32 %bh, i32 %sstep)
  %gr_r8  = shl i32 %br_x_e, 3
  %gr_c8  = shl i32 %bc_x_e, 3
  %gr_dr  = sub i32 %gr_r8, %pmv_r
  %gr_dc  = sub i32 %gr_c8, %pmv_c
  %gr_mc  = call i32 @enc_mvd_cost(i32 %gr_dr, i32 %gr_dc, i32 %lam_i)
  %bs_gr  = add i32 %bs_gr0, %gr_mc
  %gr_bt  = icmp slt i32 %bs_gr, %bs0
  %fr0    = select i1 %gr_bt, i32 %br_x_e, i32 %ir0
  %fc0    = select i1 %gr_bt, i32 %bc_x_e, i32 %ic0
  %fs0    = select i1 %gr_bt, i32 %bs_gr,  i32 %bs0
  %fsr0   = select i1 %gr_bt, i32 %bs_gr0, i32 %bsr0
  br label %fine_step

fine_step:
  %step  = phi i32 [ 4, %step_loop ], [ 4, %grid_reval ], [ %step_n, %step_next ]
  %br_s  = phi i32 [ %ir0, %step_loop ], [ %fr0, %grid_reval ], [ %br_dn, %step_next ]
  %bc_s  = phi i32 [ %ic0, %step_loop ], [ %fc0, %grid_reval ], [ %bc_dn, %step_next ]
  %bs_s  = phi i32 [ %bs0, %step_loop ], [ %fs0, %grid_reval ], [ %bs_dn, %step_next ]
  %bsr_s = phi i32 [ %bsr0, %step_loop ], [ %fsr0, %grid_reval ], [ %bsr_dn, %step_next ]
  br label %dir_loop

dir_loop:
  %di    = phi i32 [ 0, %fine_step ], [ %din, %dir_loop ]
  %br_d  = phi i32 [ %br_s, %fine_step ], [ %br_dn, %dir_loop ]
  %bc_d  = phi i32 [ %bc_s, %fine_step ], [ %bc_dn, %dir_loop ]
  %bs_d  = phi i32 [ %bs_s, %fine_step ], [ %bs_dn, %dir_loop ]
  %bsr_d = phi i32 [ %bsr_s, %fine_step ], [ %bsr_dn, %dir_loop ]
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
  %cs_r = call i32 @enc_sad_rect_raw(ptr %src, i32 %st, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %cc, i32 %cr, i32 %bw, i32 %bh, i32 %sstep)
  %cr8  = shl i32 %cr, 3
  %cc8  = shl i32 %cc, 3
  %cdr  = sub i32 %cr8, %pmv_r
  %cdc  = sub i32 %cc8, %pmv_c
  %cmc  = call i32 @enc_mvd_cost(i32 %cdr, i32 %cdc, i32 %lam_i)
  %cs   = add i32 %cs_r, %cmc
  %c_bet  = icmp slt i32 %cs, %bs_d
  %br_dn  = select i1 %c_bet, i32 %cr,   i32 %br_d
  %bc_dn  = select i1 %c_bet, i32 %cc,   i32 %bc_d
  %bs_dn  = select i1 %c_bet, i32 %cs,   i32 %bs_d
  %bsr_dn = select i1 %c_bet, i32 %cs_r, i32 %bsr_d
  %din = add i32 %di, 1
  %dc_c = icmp slt i32 %din, 8
  br i1 %dc_c, label %dir_loop, label %step_next

step_next:
  %step_n = lshr i32 %step, 1
  %more_s = icmp sgt i32 %step_n, 0
  br i1 %more_s, label %fine_step, label %subpel_init

subpel_init:
  %sp_br0  = phi i32 [ %ir0, %chk_early_sp ], [ %br_dn, %step_next ]
  %sp_bc0  = phi i32 [ %ic0, %chk_early_sp ], [ %bc_dn, %step_next ]
  %sp_bsr0 = phi i32 [ %bsr0, %chk_early_sp ], [ %bsr_dn, %step_next ]
  %mr0 = shl i32 %sp_br0, 3
  %mc0 = shl i32 %sp_bc0, 3
  %bsr_full = add i32 %sp_bsr0, 0
  ; Skip subpel only on >= 2048-px blocks (64x32, 32x64, 64x64) or MCTF (qstep == 0)
  %is_big_a = icmp sge i32 %area, 2048
  %is_mctf2 = icmp eq i32 %qstep, 0
  %sk_sp = or i1 %is_big_a, %is_mctf2
  br i1 %sk_sp, label %me_done_int, label %sp_satd_init

me_done_int:
  store i32 %mr0, ptr %out_r, align 4
  store i32 %mc0, ptr %out_c, align 4
  ret i32 %bsr_full

sp_satd_init:
  %mr0_16 = shl i32 %mr0, 1
  %mc0_16 = shl i32 %mc0, 1
  call void @avm_v15_mc_8bit(ptr %ref, i32 %st, i32 %w, i32 %h, ptr %tmp, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %mr0_16, i32 %mc0_16, i32 0)
  %satd0_r = call i32 @enc_satd_rect_buf(ptr %src, i32 %st, i32 %bx, i32 %by, ptr %tmp, i32 %bw, i32 %bh)
  %dr_f0 = sub i32 %mr0, %pmv_r
  %dc_f0 = sub i32 %mc0, %pmv_c
  %mc_f0 = call i32 @enc_mvd_cost(i32 %dr_f0, i32 %dc_f0, i32 %lam_f)
  %bs_full = add i32 %satd0_r, %mc_f0
  br label %sp_step

sp_step:
  %sp_st = phi i32 [ 4, %sp_satd_init ], [ %sp_stn, %sp_next ]
  %sr_s  = phi i32 [ %mr0, %sp_satd_init ], [ %sr_dn, %sp_next ]
  %sc_s  = phi i32 [ %mc0, %sp_satd_init ], [ %sc_dn, %sp_next ]
  %ss_s  = phi i32 [ %bs_full, %sp_satd_init ], [ %ss_dn, %sp_next ]
  %ssr_s = phi i32 [ %bsr_full, %sp_satd_init ], [ %ssr_dn, %sp_next ]
  br label %sp_dir

sp_dir:
  %sdi   = phi i32 [ 0, %sp_step ], [ %sdin, %sp_dir ]
  %sr_d  = phi i32 [ %sr_s, %sp_step ], [ %sr_dn, %sp_dir ]
  %sc_d  = phi i32 [ %sc_s, %sp_step ], [ %sc_dn, %sp_dir ]
  %ss_d  = phi i32 [ %ss_s, %sp_step ], [ %ss_dn, %sp_dir ]
  %ssr_d = phi i32 [ %ssr_s, %sp_step ], [ %ssr_dn, %sp_dir ]
  %sdi64 = zext i32 %sdi to i64
  %psdx = getelementptr inbounds [8 x i32], ptr @me_dx_tbl, i64 0, i64 %sdi64
  %psdy = getelementptr inbounds [8 x i32], ptr @me_dy_tbl, i64 0, i64 %sdi64
  %sddx = load i32, ptr %psdx, align 4
  %sddy = load i32, ptr %psdy, align 4
  %ssdx = mul i32 %sddx, %sp_st
  %ssdy = mul i32 %sddy, %sp_st
  %scr0 = add i32 %sr_s, %ssdy
  %scc0 = add i32 %sc_s, %ssdx
  %smin_r0 = sub i32 0, %by
  %smin_r = shl i32 %smin_r0, 3
  %smax_r0 = sub i32 %h, %bh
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
  call void @avm_v15_mc_8bit(ptr %ref, i32 %st, i32 %w, i32 %h, ptr %tmp, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %scr16, i32 %scc16, i32 0)
  %scs_r = call i32 @enc_satd_rect_buf(ptr %src, i32 %st, i32 %bx, i32 %by, ptr %tmp, i32 %bw, i32 %bh)
  %sdr_s = sub i32 %scr, %pmv_r
  %sdc_s = sub i32 %scc, %pmv_c
  %smc_s = call i32 @enc_mvd_cost(i32 %sdr_s, i32 %sdc_s, i32 %lam_f)
  %scs_c = add i32 %scs_r, %smc_s
  %sc_bet = icmp slt i32 %scs_c, %ss_d
  %sr_dn  = select i1 %sc_bet, i32 %scr,   i32 %sr_d
  %sc_dn  = select i1 %sc_bet, i32 %scc,   i32 %sc_d
  %ss_dn  = select i1 %sc_bet, i32 %scs_c, i32 %ss_d
  %ssr_dn = select i1 %sc_bet, i32 %scs_r, i32 %ssr_d
  %sdin = add i32 %sdi, 1
  %sp_is_hp = icmp eq i32 %sp_st, 4
  %sp_ndir  = select i1 %sp_is_hp, i32 8, i32 4
  %sdc_c = icmp slt i32 %sdin, %sp_ndir
  br i1 %sdc_c, label %sp_dir, label %sp_next

sp_next:
  %sp_stn = lshr i32 %sp_st, 1
  %sp_more = icmp sge i32 %sp_stn, 2
  br i1 %sp_more, label %sp_step, label %me_done

me_done:
  %fr16_m = shl i32 %sr_dn, 1
  %fc16_m = shl i32 %sc_dn, 1
  call void @avm_v15_mc_8bit(ptr %ref, i32 %st, i32 %w, i32 %h, ptr %tmp, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %fr16_m, i32 %fc16_m, i32 0)
  %fin_sad = call i32 @enc_sad_rect_buf(ptr %src, i32 %st, i32 %bx, i32 %by, ptr %tmp, i32 %bw, i32 %bh)
  store i32 %sr_dn, ptr %out_r, align 4
  store i32 %sc_dn, ptr %out_c, align 4
  ret i32 %fin_sad
}

define internal i32 @enc_me_search_sq(ptr %src, ptr %ref, i32 %st, i32 %w, i32 %h,
                                     i32 %bx, i32 %by, i32 %pmv_r, i32 %pmv_c,
                                     i32 %bw, i32 %qstep, ptr %out_r, ptr %out_c) {
entry:
  %r = call i32 @enc_me_search_rect(ptr %src, ptr %ref, i32 %st, i32 %w, i32 %h, i32 %bx, i32 %by, i32 %pmv_r, i32 %pmv_c, i32 %bw, i32 %bw, i32 %qstep, ptr %out_r, ptr %out_c)
  ret i32 %r
}

; Fast 4-dir +/-1 pel & +/-0.5 pel iterative bi-pred MV1 refinement given fixed pred0 (arbitrary bw x bh)!
define internal i32 @enc_bipred_refine_mv1(ptr %src, ptr %ref1, i32 %st, i32 %w, i32 %h,
                                           i32 %bx, i32 %by, ptr %pred0, i32 %bw, i32 %bh,
                                           i32 %init_r, i32 %init_c, i32 %pmv_r, i32 %pmv_c,
                                           i32 %lam_mv, ptr %out_r, ptr %out_c) {
entry:
  %tmp1 = alloca [4096 x i8], align 16
  %avg1 = alloca [4096 x i8], align 16
  %ir16 = shl i32 %init_r, 1
  %ic16 = shl i32 %init_c, 1
  call void @avm_v15_mc_8bit(ptr %ref1, i32 %st, i32 %w, i32 %h, ptr %tmp1, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %ir16, i32 %ic16, i32 0)
  %bw2 = mul i32 %bw, %bh
  %bw2_64 = zext i32 %bw2 to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %avg1, ptr align 16 %pred0, i64 %bw2_64, i1 false)
  call void @avm_v15_avg_pred_8bit(ptr %avg1, i32 %bw, ptr %tmp1, i32 %bw, i32 %bw, i32 %bh)
  %s0_raw = call i32 @enc_satd_rect_buf(ptr %src, i32 %st, i32 %bx, i32 %by, ptr %avg1, i32 %bw, i32 %bh)
  %dr0 = sub i32 %init_r, %pmv_r
  %dc0 = sub i32 %init_c, %pmv_c
  %mc0 = call i32 @enc_mvd_cost(i32 %dr0, i32 %dc0, i32 %lam_mv)
  %c0  = add i32 %s0_raw, %mc0
  %min_r0 = sub i32 0, %by
  %min_r  = shl i32 %min_r0, 3
  %max_r0 = sub i32 %h, %bh
  %max_r1 = sub i32 %max_r0, %by
  %max_r2 = sub i32 %max_r1, 1
  %max_r3 = call i32 @llvm.smax.i32(i32 %max_r2, i32 %min_r0)
  %max_r  = shl i32 %max_r3, 3
  %min_c0 = sub i32 0, %bx
  %min_c  = shl i32 %min_c0, 3
  %max_c0 = sub i32 %w, %bw
  %max_c1 = sub i32 %max_c0, %bx
  %max_c2 = sub i32 %max_c1, 1
  %max_c3 = call i32 @llvm.smax.i32(i32 %max_c2, i32 %min_c0)
  %max_c  = shl i32 %max_c3, 3
  br label %st_l
st_l:
  %stp = phi i32 [ 8, %entry ], [ %stp_n, %st_n ]
  %br  = phi i32 [ %init_r, %entry ], [ %br_d, %st_n ]
  %bc  = phi i32 [ %init_c, %entry ], [ %bc_d, %st_n ]
  %best_c = phi i32 [ %c0, %entry ], [ %best_cd, %st_n ]
  %best_s = phi i32 [ %s0_raw, %entry ], [ %best_sd, %st_n ]
  br label %dl
dl:
  %di = phi i32 [ 0, %st_l ], [ %din, %dl ]
  %br_i = phi i32 [ %br, %st_l ], [ %br_d, %dl ]
  %bc_i = phi i32 [ %bc, %st_l ], [ %bc_d, %dl ]
  %bc_c = phi i32 [ %best_c, %st_l ], [ %best_cd, %dl ]
  %bc_s = phi i32 [ %best_s, %st_l ], [ %best_sd, %dl ]
  %di64 = zext i32 %di to i64
  %pdx = getelementptr inbounds [8 x i32], ptr @me_dx_tbl, i64 0, i64 %di64
  %pdy = getelementptr inbounds [8 x i32], ptr @me_dy_tbl, i64 0, i64 %di64
  %ddx = load i32, ptr %pdx, align 4
  %ddy = load i32, ptr %pdy, align 4
  %sdx = mul i32 %ddx, %stp
  %sdy = mul i32 %ddy, %stp
  %cr0 = add i32 %br, %sdy
  %cc0 = add i32 %bc, %sdx
  %cr1 = call i32 @llvm.smax.i32(i32 %cr0, i32 %min_r)
  %cr  = call i32 @llvm.smin.i32(i32 %cr1, i32 %max_r)
  %cc1 = call i32 @llvm.smax.i32(i32 %cc0, i32 %min_c)
  %cc  = call i32 @llvm.smin.i32(i32 %cc1, i32 %max_c)
  %cr16 = shl i32 %cr, 1
  %cc16 = shl i32 %cc, 1
  call void @avm_v15_mc_8bit(ptr %ref1, i32 %st, i32 %w, i32 %h, ptr %tmp1, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cr16, i32 %cc16, i32 0)
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %avg1, ptr align 16 %pred0, i64 %bw2_64, i1 false)
  call void @avm_v15_avg_pred_8bit(ptr %avg1, i32 %bw, ptr %tmp1, i32 %bw, i32 %bw, i32 %bh)
  %cs_r = call i32 @enc_satd_rect_buf(ptr %src, i32 %st, i32 %bx, i32 %by, ptr %avg1, i32 %bw, i32 %bh)
  %dr_i = sub i32 %cr, %pmv_r
  %dc_i = sub i32 %cc, %pmv_c
  %mc_i = call i32 @enc_mvd_cost(i32 %dr_i, i32 %dc_i, i32 %lam_mv)
  %cs_c = add i32 %cs_r, %mc_i
  %bet  = icmp slt i32 %cs_c, %bc_c
  %br_d = select i1 %bet, i32 %cr,   i32 %br_i
  %bc_d = select i1 %bet, i32 %cc,   i32 %bc_i
  %best_cd = select i1 %bet, i32 %cs_c, i32 %bc_c
  %best_sd = select i1 %bet, i32 %cs_r, i32 %bc_s
  %din = add nuw nsw i32 %di, 1
  %dc_l = icmp slt i32 %din, 4
  br i1 %dc_l, label %dl, label %st_n
st_n:
  %stp_n = lshr i32 %stp, 1
  %more  = icmp sge i32 %stp_n, 2
  br i1 %more, label %st_l, label %done
done:
  store i32 %br_d, ptr %out_r, align 4
  store i32 %bc_d, ptr %out_c, align 4
  ret i32 %best_sd
}

; ============================================================================
; 4. Exact AVM v15.0.0 Inter Block Encoder (16x16 leaf: SKIP / GLOBAL / NEAR / NEW)
; ============================================================================

; RD-aware inter skip check: returns 1 if all-zero OR if coding 1-3 tiny lvl=1 coeffs costs more R than D
; Fast 9-way Inter {DCT, ADST, FLIPADST} x {DCT, ADST, FLIPADST} Parseval RDO for 8x8 / 16x16
@enc_itx_cands = private constant [9 x i8] [
  i8 0, i8 17, i8 16, i8 1, i8 34, i8 32, i8 2, i8 18, i8 33
], align 1

define internal i32 @enc_inter_tx_rdo_sq(ptr %src, i32 %src_st, ptr %pred, i32 %bw_sh, i32 %qstep, ptr %qy) {
entry:
  %res  = alloca [256 x i32], align 16
  %c64  = alloca [256 x i32], align 16
  %qtmp = alloca [256 x i32], align 16
  %eobp = alloca i32, align 4
  %n    = shl i32 4, %bw_sh
  %n2   = mul i32 %n, %n
  %n2b  = shl i32 %n2, 2
  %n2b64 = zext i32 %n2b to i64
  %st64 = sext i32 %src_st to i64
  br label %ry
ry:
  %j = phi i32 [ 0, %entry ], [ %jn, %ry_e ]
  %j64 = zext i32 %j to i64
  %sr = mul i64 %j64, %st64
  %pr = mul i32 %j, %n
  br label %rx
rx:
  %i = phi i32 [ 0, %ry ], [ %in, %rx ]
  %i64 = zext i32 %i to i64
  %so = add i64 %sr, %i64
  %pi = add i32 %pr, %i
  %pi64 = zext i32 %pi to i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %so
  %pp = getelementptr inbounds i8, ptr %pred, i64 %pi64
  %vs8 = load i8, ptr %ps, align 1
  %vp8 = load i8, ptr %pp, align 1
  %vs = zext i8 %vs8 to i32
  %vp = zext i8 %vp8 to i32
  %df = sub i32 %vs, %vp
  %po = getelementptr inbounds [256 x i32], ptr %res, i64 0, i64 %pi64
  store i32 %df, ptr %po, align 4
  %in = add nuw nsw i32 %i, 1
  %xc = icmp slt i32 %in, %n
  br i1 %xc, label %rx, label %ry_e
ry_e:
  %jn = add nuw nsw i32 %j, 1
  %yc = icmp slt i32 %jn, %n
  br i1 %yc, label %ry, label %try_dct
try_dct:
  call void @avm_v15_ftx2d_c64(ptr %res, ptr %c64, i32 %bw_sh, i32 0, i32 0)
  %rd0 = call i64 @enc_quant_c64_rdo(ptr %c64, i32 %bw_sh, i32 %qstep, ptr %qy, ptr %eobp, i64 0)
  %eob0 = load i32, ptr %eobp, align 4
  %do_rdo = icmp sge i32 %eob0, 2
  br i1 %do_rdo, label %cand_loop, label %ret0
ret0:
  ret i32 0
cand_loop:
  %ci  = phi i32 [ 1, %try_dct ], [ %cin, %cand_next ]
  %bhv = phi i32 [ 0, %try_dct ], [ %bhv_n, %cand_next ]
  %brd = phi i64 [ %rd0, %try_dct ], [ %brd_n, %cand_next ]
  %ci64 = zext i32 %ci to i64
  %pc = getelementptr inbounds [9 x i8], ptr @enc_itx_cands, i64 0, i64 %ci64
  %hv8 = load i8, ptr %pc, align 1
  %hv  = zext i8 %hv8 to i32
  %ch  = and i32 %hv, 15
  %cv  = lshr i32 %hv, 4
  call void @avm_v15_ftx2d_c64(ptr %res, ptr %c64, i32 %bw_sh, i32 %ch, i32 %cv)
  %rdc = call i64 @enc_quant_c64_rdo(ptr %c64, i32 %bw_sh, i32 %qstep, ptr %qtmp, ptr %eobp, i64 32)
  %eobc = load i32, ptr %eobp, align 4
  %eok  = icmp sge i32 %eobc, 2
  %rlt  = icmp slt i64 %rdc, %brd
  %win  = and i1 %eok, %rlt
  br i1 %win, label %cand_take, label %cand_next
cand_take:
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %qy, ptr align 16 %qtmp, i64 %n2b64, i1 false)
  br label %cand_next
cand_next:
  %bhv_n = phi i32 [ %bhv, %cand_loop ], [ %hv, %cand_take ]
  %brd_n = phi i64 [ %brd, %cand_loop ], [ %rdc, %cand_take ]
  %cin = add nuw nsw i32 %ci, 1
  %cmore = icmp slt i32 %cin, 9
  br i1 %cmore, label %cand_loop, label %cand_done
cand_done:
  ret i32 %bhv_n
}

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
  ; Never zero out DC (q[0] != 0) on coarse B-frames; only RD-skip <= 1-2 tiny +-1 AC coeffs!
  %q0_v  = load i32, ptr %q, align 4
  %q0_nz = icmp ne i32 %q0_v, 0
  br i1 %q0_nz, label %ret0, label %chk_rd_ac
chk_rd_ac:
  %lim0 = icmp sge i32 %qstep, 3200
  %lim1 = icmp sge i32 %qstep, 1800
  %max_sk0 = select i1 %lim1, i32 1, i32 0
  %max_sk  = select i1 %lim0, i32 2, i32 %max_sk0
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

; Evaluate exact pixel-domain RD cost (SSE + lambda * est_bits) for a candidate tx_part (0=NONE, 1=SPLIT, 2=H, 3=V)
define internal i64 @enc_eval_tx_part_rd(
    ptr %pys, i32 %ys, ptr %pred_y, i32 %bw, i32 %bh,
    i32 %bw_sh, i32 %bh_sh, i32 %qstep, i32 %tx_part,
    ptr %tmp_rec, ptr %q_none_opt, i32 %hv_none_opt) {
entry:
  %qsub = alloca [1024 x i32], align 16
  %dqsub = alloca [1024 x i32], align 16
  %tp_is1 = icmp eq i32 %tx_part, 1
  %tp_is2 = icmp eq i32 %tx_part, 2
  %tp_is3 = icmp eq i32 %tx_part, 3
  %tv_b   = or i1 %tp_is1, %tp_is3
  %th_b   = or i1 %tp_is1, %tp_is2
  %tx_v_sh = zext i1 %tv_b to i32
  %tx_h_sh = zext i1 %th_b to i32
  %stw_sh = sub i32 %bw_sh, %tx_v_sh
  %sth_sh = sub i32 %bh_sh, %tx_h_sh
  %stw    = shl i32 4, %stw_sh
  %sth    = shl i32 4, %sth_sh
  %st_rect = icmp ne i32 %stw_sh, %sth_sh
  %sw_c   = call i32 @llvm.smin.i32(i32 %stw, i32 32)
  %sh_c   = call i32 @llvm.smin.i32(i32 %sth, i32 32)
  %cn2    = mul i32 %sw_c, %sh_c
  %tctx   = call i32 @llvm.smax.i32(i32 %stw_sh, i32 %sth_sh)
  %sc_ge3 = icmp sge i32 %tctx, 3
  %sc_eq4 = icmp eq i32 %tctx, 4
  %ts1    = zext i1 %sc_ge3 to i32
  %ts2    = zext i1 %sc_eq4 to i32
  %tx_sc  = add i32 %ts1, %ts2
  %bwh    = mul i32 %bw, %bh
  %bwh64  = zext i32 %bwh to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %tmp_rec, ptr align 16 %pred_y, i64 %bwh64, i1 false)
  %ys64   = sext i32 %ys to i64
  %bw64   = sext i32 %bw to i64
  %is_tp0 = icmp eq i32 %tx_part, 0
  %has_qn = icmp ne ptr %q_none_opt, null
  %reuse_q = and i1 %is_tp0, %has_qn
  br label %yloop

yloop:
  %sy   = phi i32 [ 0, %entry ], [ %sy_n, %ynext ]
  %bits_y = phi i64 [ 0, %entry ], [ %bits_x, %ynext ]
  %ydone = icmp sge i32 %sy, %bh
  br i1 %ydone, label %sse_init, label %xloop

xloop:
  %sx   = phi i32 [ 0, %yloop ], [ %sx_n, %xnext ]
  %bits_x = phi i64 [ %bits_y, %yloop ], [ %bits_xn, %xnext ]
  %xdone = icmp sge i32 %sx, %bw
  br i1 %xdone, label %ynext, label %xbody

xbody:
  %sy64 = zext i32 %sy to i64
  %sx64 = zext i32 %sx to i64
  %s_ro = mul i64 %sy64, %ys64
  %s_o  = add i64 %s_ro, %sx64
  %p_s  = getelementptr inbounds i8, ptr %pys, i64 %s_o
  %p_ro = mul i64 %sy64, %bw64
  %p_o  = add i64 %p_ro, %sx64
  %p_p  = getelementptr inbounds i8, ptr %pred_y, i64 %p_o
  %p_r  = getelementptr inbounds i8, ptr %tmp_rec, i64 %p_o
  br i1 %reuse_q, label %dq_prep, label %do_fdct

do_fdct:
  br i1 %st_rect, label %fd_rect, label %fd_sq
fd_rect:
  call void @enc_fwd_dct_quant_wh(ptr %p_s, i32 %ys, ptr %p_p, i32 %bw, i32 %stw_sh, i32 %sth_sh, i32 %qstep, ptr %qsub)
  br label %dq_prep
fd_sq:
  call void @enc_fwd_dct_quant_ex(ptr %p_s, i32 %ys, ptr %p_p, i32 %bw, i32 %stw_sh, i32 %qstep, ptr %qsub, i32 1)
  br label %dq_prep

dq_prep:
  %qsrc = phi ptr [ %q_none_opt, %xbody ], [ %qsub, %fd_rect ], [ %qsub, %fd_sq ]
  %hv_use = select i1 %reuse_q, i32 %hv_none_opt, i32 0
  br label %dql

dql:
  %ci   = phi i32 [ 0, %dq_prep ], [ %ci_n, %dql ]
  %nz   = phi i32 [ 0, %dq_prep ], [ %nz_n, %dql ]
  %sabs = phi i32 [ 0, %dq_prep ], [ %sabs_n, %dql ]
  %ci64 = zext i32 %ci to i64
  %pq   = getelementptr inbounds i32, ptr %qsrc, i64 %ci64
  %qv   = load i32, ptr %pq, align 4
  %aq   = call i32 @llvm.abs.i32(i32 %qv, i1 false)
  %qneg = icmp slt i32 %qv, 0
  %dq0  = mul i32 %aq, %qstep
  %dqr  = add i32 %dq0, 4
  %dqb  = lshr i32 %dqr, 3
  %dq1  = ashr i32 %dqb, %tx_sc
  %dqn  = sub i32 0, %dq1
  %dqv  = select i1 %qneg, i32 %dqn, i32 %dq1
  %pdq  = getelementptr inbounds [1024 x i32], ptr %dqsub, i64 0, i64 %ci64
  store i32 %dqv, ptr %pdq, align 4
  %isnz = icmp ne i32 %aq, 0
  %incn = zext i1 %isnz to i32
  %nz_n = add i32 %nz, %incn
  %sabs_n = add i32 %sabs, %aq
  %ci_n = add nuw nsw i32 %ci, 1
  %cdone = icmp slt i32 %ci_n, %cn2
  br i1 %cdone, label %dql, label %dq_done

dq_done:
  %has_nz = icmp sgt i32 %nz_n, 0
  br i1 %has_nz, label %sub_add, label %sub_az

sub_az:
  %b_az = add i64 %bits_x, 1
  br label %xnext

sub_add:
  %nz3   = mul i32 %nz_n, 3
  %b0    = add i32 %nz3, %sabs_n
  %b1    = add i32 %b0, 8
  %hvnz  = icmp ne i32 %hv_use, 0
  %b_hv  = select i1 %hvnz, i32 3, i32 0
  %b2    = add i32 %b1, %b_hv
  %b2_64 = zext i32 %b2 to i64
  %b_nz  = add i64 %bits_x, %b2_64
  br i1 %st_rect, label %sa_rect, label %sa_sq
sa_rect:
  call void @avm_v15_idct2d_wh_add_8bit(ptr %dqsub, ptr %p_r, i32 %bw, i32 %stw_sh, i32 %sth_sh)
  br label %xnext
sa_sq:
  br i1 %hvnz, label %sa_hv, label %sa_dct
sa_hv:
  %sh_h = and i32 %hv_use, 15
  %sh_v = lshr i32 %hv_use, 4
  call void @avm_v15_itx2d_add_8bit(ptr %dqsub, ptr %p_r, i32 %bw, i32 %stw_sh, i32 %sh_h, i32 %sh_v)
  br label %xnext
sa_dct:
  call void @avm_v15_idct2d_add_8bit(ptr %dqsub, ptr %p_r, i32 %bw, i32 %stw_sh)
  br label %xnext

xnext:
  %bits_xn = phi i64 [ %b_az, %sub_az ], [ %b_nz, %sa_rect ], [ %b_nz, %sa_hv ], [ %b_nz, %sa_dct ]
  %sx_n = add i32 %sx, %stw
  br label %xloop

ynext:
  %sy_n = add i32 %sy, %sth
  br label %yloop

sse_init:
  br label %sse_y
sse_y:
  %ry_i = phi i32 [ 0, %sse_init ], [ %ry_n, %sse_yn ]
  %sse_a = phi i64 [ 0, %sse_init ], [ %sse_x, %sse_yn ]
  %ry_d = icmp sge i32 %ry_i, %bh
  br i1 %ry_d, label %rd_fin, label %sse_yr
sse_yr:
  %ry64 = zext i32 %ry_i to i64
  %sr_o = mul i64 %ry64, %ys64
  %pr_o = mul i64 %ry64, %bw64
  br label %sse_x_l
sse_x_l:
  %rx_i = phi i32 [ 0, %sse_yr ], [ %rx_n, %sse_x_l ]
  %sse_x = phi i64 [ %sse_a, %sse_yr ], [ %sse_xn, %sse_x_l ]
  %rx64 = zext i32 %rx_i to i64
  %so_x = add i64 %sr_o, %rx64
  %po_x = add i64 %pr_o, %rx64
  %ps_x = getelementptr inbounds i8, ptr %pys, i64 %so_x
  %pr_x = getelementptr inbounds i8, ptr %tmp_rec, i64 %po_x
  %vs8  = load i8, ptr %ps_x, align 1
  %vr8  = load i8, ptr %pr_x, align 1
  %vs32 = zext i8 %vs8 to i32
  %vr32 = zext i8 %vr8 to i32
  %df   = sub i32 %vs32, %vr32
  %df2  = mul i32 %df, %df
  %df64 = zext i32 %df2 to i64
  %sse_xn = add i64 %sse_x, %df64
  %rx_n = add nuw nsw i32 %rx_i, 1
  %rxc  = icmp slt i32 %rx_n, %bw
  br i1 %rxc, label %sse_x_l, label %sse_yn
sse_yn:
  %ry_n = add nuw nsw i32 %ry_i, 1
  br label %sse_y

rd_fin:
  %tp_pen = select i1 %is_tp0, i64 0, i64 5
  %tot_b  = add i64 %bits_y, %tp_pen
  %qs64   = zext i32 %qstep to i64
  %qs2    = mul i64 %qs64, %qs64
  %lam    = sdiv i64 %qs2, 4800
  %rcost  = mul i64 %tot_b, %lam
  %rd     = add i64 %sse_a, %rcost
  ret i64 %rd
}

; Pick optimal tx_part in {0=NONE, 1=SPLIT, 2=H, 3=V} for an in-bounds coded inter block
define internal i32 @enc_pick_tx_part(
    ptr %pys, i32 %ys, ptr %pred_y, i32 %bw, i32 %bh,
    i32 %bw_sh, i32 %bh_sh, i32 %qstep, ptr %tmp_rec,
    ptr %q_none, i32 %hv_none) {
entry:
  %rd0 = call i64 @enc_eval_tx_part_rd(ptr %pys, i32 %ys, ptr %pred_y, i32 %bw, i32 %bh, i32 %bw_sh, i32 %bh_sh, i32 %qstep, i32 0, ptr %tmp_rec, ptr %q_none, i32 %hv_none)
  %min_s = call i32 @llvm.smin.i32(i32 %bw_sh, i32 %bh_sh)
  %can_sp = icmp sge i32 %min_s, 1
  br i1 %can_sp, label %try_sp, label %chk_h
try_sp:
  %rd1 = call i64 @enc_eval_tx_part_rd(ptr %pys, i32 %ys, ptr %pred_y, i32 %bw, i32 %bh, i32 %bw_sh, i32 %bh_sh, i32 %qstep, i32 1, ptr %tmp_rec, ptr null, i32 0)
  %w1  = icmp slt i64 %rd1, %rd0
  %bp1 = select i1 %w1, i32 1, i32 0
  %br1 = select i1 %w1, i64 %rd1, i64 %rd0
  br label %chk_h
chk_h:
  %bp_a = phi i32 [ 0, %entry ], [ %bp1, %try_sp ]
  %br_a = phi i64 [ %rd0, %entry ], [ %br1, %try_sp ]
  ; Allow H (2) when bh_sh >= 1, max(bw_sh, bh_sh) >= 2 (skip 8x8 H/V for speed), and |bw_sh - (bh_sh - 1)| <= 1
  %max_s_hv = call i32 @llvm.smax.i32(i32 %bw_sh, i32 %bh_sh)
  %ge_16_hv = icmp sge i32 %max_s_hv, 2
  %hm1  = sub i32 %bh_sh, 1
  %hd0  = sub i32 %bw_sh, %hm1
  %hda  = call i32 @llvm.abs.i32(i32 %hd0, i1 false)
  %h_ok0 = icmp sge i32 %bh_sh, 1
  %h_ok1 = icmp sle i32 %hda, 1
  %h_ok2 = and i1 %h_ok0, %h_ok1
  %can_h = and i1 %h_ok2, %ge_16_hv
  br i1 %can_h, label %try_h, label %chk_v
try_h:
  %rd2 = call i64 @enc_eval_tx_part_rd(ptr %pys, i32 %ys, ptr %pred_y, i32 %bw, i32 %bh, i32 %bw_sh, i32 %bh_sh, i32 %qstep, i32 2, ptr %tmp_rec, ptr null, i32 0)
  %w2  = icmp slt i64 %rd2, %br_a
  %bp2 = select i1 %w2, i32 2, i32 %bp_a
  %br2 = select i1 %w2, i64 %rd2, i64 %br_a
  br label %chk_v
chk_v:
  %bp_b = phi i32 [ %bp_a, %chk_h ], [ %bp2, %try_h ]
  %br_b = phi i64 [ %br_a, %chk_h ], [ %br2, %try_h ]
  ; Allow V (3) when bw_sh >= 1, max(bw_sh, bh_sh) >= 2, and |(bw_sh - 1) - bh_sh| <= 1
  %wm1  = sub i32 %bw_sh, 1
  %vd0  = sub i32 %wm1, %bh_sh
  %vda  = call i32 @llvm.abs.i32(i32 %vd0, i1 false)
  %v_ok0 = icmp sge i32 %bw_sh, 1
  %v_ok1 = icmp sle i32 %vda, 1
  %v_ok2 = and i1 %v_ok0, %v_ok1
  %can_v = and i1 %v_ok2, %ge_16_hv
  br i1 %can_v, label %try_v, label %done
try_v:
  %rd3 = call i64 @enc_eval_tx_part_rd(ptr %pys, i32 %ys, ptr %pred_y, i32 %bw, i32 %bh, i32 %bw_sh, i32 %bh_sh, i32 %qstep, i32 3, ptr %tmp_rec, ptr null, i32 0)
  %w3  = icmp slt i64 %rd3, %br_b
  %bp3 = select i1 %w3, i32 3, i32 %bp_b
  br label %done
done:
  %best_tp = phi i32 [ %bp_b, %chk_v ], [ %bp3, %try_v ]
  ret i32 %best_tp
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
  %jstk_cw = alloca [8 x i32], align 4
  %me_r_p = alloca i32, align 4
  %me_c_p = alloca i32, align 4
  %pred_y = alloca [4096 x i8], align 16
  %pred_u = alloca [1024 x i8], align 16
  %pred_v = alloca [1024 x i8], align 16
  %cp_ry  = alloca [4096 x i8], align 16
  %cp_ry0 = alloca [4096 x i8], align 16
  %cp_p0e = alloca [4096 x i16], align 16
  %cp_p1e = alloca [4096 x i16], align 16
  %seg_mk = alloca [1024 x i8], align 16
  %wtmvp_e = alloca [64 x i8], align 16
  %w_idx_p = alloca i32, align 4
  %w_sgn_p = alloca i32, align 4
  %qy     = alloca [1024 x i32], align 16
  %qu     = alloca [1024 x i32], align 16
  %qv     = alloca [1024 x i32], align 16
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

  ; Unpack %bsl: 0..4 = square (lw=lh=bsl), >=256 = rect (0x100 | (lw << 4) | lh)
  %is_rect_l = icmp sge i32 %bsl, 256
  %lw_l0 = lshr i32 %bsl, 4
  %lw_l1 = and i32 %lw_l0, 7
  %lh_l1 = and i32 %bsl, 7
  %bw_sh = select i1 %is_rect_l, i32 %lw_l1, i32 %bsl
  %bh_sh = select i1 %is_rect_l, i32 %lh_l1, i32 %bsl
  %bw_mi = shl i32 1, %bw_sh
  %bh_mi = shl i32 1, %bh_sh
  %bw    = shl i32 4, %bw_sh
  %bh    = shl i32 4, %bh_sh
  %bw64  = zext i32 %bw to i64
  %c_bw_sh0 = sub i32 %bw_sh, 1
  %c_bh_sh0 = sub i32 %bh_sh, 1
  %c_bw_sh  = call i32 @llvm.smax.i32(i32 %c_bw_sh0, i32 0)
  %c_bh_sh  = call i32 @llvm.smax.i32(i32 %c_bh_sh0, i32 0)
  %c_is_rect = icmp ne i32 %c_bw_sh, %c_bh_sh
  %cbw   = shl i32 4, %c_bw_sh
  %cbh   = shl i32 4, %c_bh_sh
  %cbw64 = zext i32 %cbw to i64
  %bwm1  = sub i32 %bw_mi, 1
  %bhm1  = sub i32 %bh_mi, 1

  ; Spatial neighbors (exact match with avm_v15_decode_block_inter!)
  %r_bot = add i32 %mi_row, %bhm1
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

  ; Fast 64x64 (bsl == 4, has_pre == 0) SKIP path; bsl == 4 && has_pre == 2 enters full coded TX_64X64 regular_leaf!
  %is64_leaf0 = icmp eq i32 %bsl, 4
  %is64_sk    = icmp eq i32 %has_pre, 0
  %is64_leaf  = and i1 %is64_leaf0, %is64_sk
  br i1 %is64_leaf, label %fast_64_skip, label %regular_leaf

fast_64_skip:
  %s64_last0 = call i32 @enc_eval_gmv_sad(ptr %ictx, i32 %rf_last, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %y_src, i32 %bx, i32 %by, i32 64, i32 64, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 2, ptr %cp_ry0, ptr %me_r_p, ptr %me_c_p)
  %gm64_lr = load i32, ptr %me_r_p, align 4
  %gm64_lc = load i32, ptr %me_c_p, align 4
  br i1 %has_gld, label %f64_eval_gld, label %f64_no_gld

f64_eval_gld:
  %s64_gld0 = call i32 @enc_eval_gmv_sad(ptr %ictx, i32 %rf_gld, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %y_src, i32 %bx, i32 %by, i32 64, i32 64, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 2, ptr %cp_ry, ptr %me_r_p, ptr %me_c_p)
  %gm64_gr0 = load i32, ptr %me_r_p, align 4
  %gm64_gc0 = load i32, ptr %me_c_p, align 4
  br label %f64_have_sads

f64_no_gld:
  br label %f64_have_sads

f64_have_sads:
  %s64_gld_v = phi i32 [ %s64_gld0, %f64_eval_gld ], [ 2147483647, %f64_no_gld ]
  %gm64_gr   = phi i32 [ %gm64_gr0, %f64_eval_gld ], [ 0, %f64_no_gld ]
  %gm64_gc   = phi i32 [ %gm64_gc0, %f64_eval_gld ], [ 0, %f64_no_gld ]
  %s64_best_s = call i32 @llvm.smin.i32(i32 %s64_last0, i32 %s64_gld_v)
  br i1 %has_cp_e, label %f64_chk_comp, label %f64_single_pre

f64_chk_comp:
  %cp64_c = call i32 @avm_calc_comp_ctx(ptr %ictx, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl)
  %cp64_o = mul i32 %cp64_c, 6
  %cp64_o64 = zext i32 %cp64_o to i64
  %p_cp64 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 52, i64 %cp64_o64
  ; On B-frames (skip_mode_enabled=1), ALWAYS test SKIP_MODE (jstk[0] compound) for 1-2 bit 64x64 panning skip!
  br label %f64_test_comp

f64_test_comp:
  call void @avm_setup_comp_ref_mv_list_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 0, i32 1, ptr %jstk0_r, ptr %jstk0_c, ptr %jstk1_r, ptr %jstk1_c, ptr %jstk_cw)
  %s64_r0 = load i32, ptr %jstk0_r, align 4
  %s64_c0 = load i32, ptr %jstk0_c, align 4
  %s64_r1 = load i32, ptr %jstk1_r, align 4
  %s64_c1 = load i32, ptr %jstk1_c, align 4
  %s64_cw = load i32, ptr %jstk_cw, align 4
  %s64_r0_16 = shl i32 %s64_r0, 1
  %s64_c0_16 = shl i32 %s64_c0, 1
  %s64_r1_16 = shl i32 %s64_r1, 1
  %s64_c1_16 = shl i32 %s64_c1, 1
  %cp64_t0 = alloca [4096 x i8], align 16
  %cp64_t1 = alloca [4096 x i8], align 16
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp64_t0, i32 64, i32 64, i32 64, i32 %bx, i32 %by, i32 %s64_r0_16, i32 %s64_c0_16, i32 2)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp64_t1, i32 64, i32 64, i32 64, i32 %bx, i32 %by, i32 %s64_r1_16, i32 %s64_c1_16, i32 2)
  call void @avm_v15_avg_pred_8bit(ptr %cp64_t0, i32 64, ptr %cp64_t1, i32 64, i32 64, i32 64)
  %s64_cp_full = call i32 @enc_sad_sq_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp64_t0, i32 64)
  ; Also check single-ref NEARMV on ref0 so panning NEARMV competes fairly against SKIP_MODE!
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %rf_last, ptr %stk_r, ptr %stk_c)
  %s64_nr0 = load i32, ptr %stk_r, align 4
  %s64_nc0 = load i32, ptr %stk_c, align 4
  %s64_nri = ashr i32 %s64_nr0, 3
  %s64_nci = ashr i32 %s64_nc0, 3
  %s64_nr_sad = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %s64_nci, i32 %s64_nri, i32 64, i32 2)
  %s64_best_s2 = call i32 @llvm.smin.i32(i32 %s64_best_s, i32 %s64_nr_sad)
  ; Both s64_best_s2 and s64_cp_full are exact 4096-px full-area SAD! Give SKIP_MODE ~1024 bias for ~6 saved bits!
  %s64_best_b    = add i32 %s64_best_s2, 1024
  %pick_cp64     = icmp sle i32 %s64_cp_full, %s64_best_b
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
  call void @avm_v15_wtd_avg_prep_8bit(ptr %pyd, i32 %ys,  ptr %cp64_p0, ptr %cp64_p1, i32 64, i32 64, i32 %s64_cw)
  call void @avm_v15_mc_prep_16bit(ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp64_p0, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %s64_r0,    i32 %s64_c0,    i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %gld_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp64_p1, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %s64_r1,    i32 %s64_c1,    i32 2)
  call void @avm_v15_wtd_avg_prep_8bit(ptr %pud, i32 %uvs, ptr %cp64_p0, ptr %cp64_p1, i32 32, i32 32, i32 %s64_cw)
  call void @avm_v15_mc_prep_16bit(ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp64_p0, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %s64_r0,    i32 %s64_c0,    i32 2)
  call void @avm_v15_mc_prep_16bit(ptr %gld_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp64_p1, i32 32, i32 32, i32 %cbx, i32 %cby, i32 %s64_r1,    i32 %s64_c1,    i32 2)
  call void @avm_v15_wtd_avg_prep_8bit(ptr %pvd, i32 %uvs, ptr %cp64_p0, ptr %cp64_p1, i32 32, i32 32, i32 %s64_cw)
  br label %f64_fin

f64_single_pick:
  ; Pick GOLDEN (ref=1) vs LAST (ref=0) for 64x64 SKIP so static background snaps to crisp ref!
  br i1 %has_gld, label %f64_chk_gld, label %f64_use_last

f64_chk_gld:
  ; Compare GOLDEN (0,0) against BEST of LAST (0,0) and LAST NEARMV!
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %rf_last, ptr %stk_r, ptr %stk_c)
  %g64_nr0 = load i32, ptr %stk_r, align 4
  %g64_nc0 = load i32, ptr %stk_c, align 4
  %g64_nri = ashr i32 %g64_nr0, 3
  %g64_nci = ashr i32 %g64_nc0, 3
  %g64_nsad = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %g64_nci, i32 %g64_nri, i32 64, i32 2)
  %g64_lbest = call i32 @llvm.smin.i32(i32 %s64_last0, i32 %g64_nsad)
  %s64_gld_b = add i32 %s64_gld_v, 128
  %f64_pick_gld = icmp slt i32 %s64_gld_b, %g64_lbest
  br i1 %f64_pick_gld, label %f64_gld_gm, label %f64_use_last

f64_gld_gm:
  %mctx_64g = call i32 @avm_calc_sngl_mode_ctx(i1 %has_a, i32 %afl, i32 1, i1 %has_l, i32 %lfl, i32 1, i32 %flb, i32 1, i32 %far, i32 1, i32 %rf_gld)
  %im_64g = mul i32 %mctx_64g, 7
  %im_64g64 = zext i32 %im_64g to i64
  %p_imc_64g = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3, i64 %im_64g64
  call void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %rf_gld)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_imc_64g, i32 3, i32 %upd)
  %p_ii64g = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 18
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_ii64g, i32 2, i32 %upd)
  call void @enc_pred_single_gmv(ptr %ictx, i32 %rf_gld, ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %ys, i32 %uvs, i32 %fw, i32 %fh, i32 %uv_w, i32 %uv_h, ptr %pyd, i32 %ys, ptr %pud, ptr %pvd, i32 %uvs, i32 %bx, i32 %by, i32 64, i32 64, i32 %cbx, i32 %cby, i32 32, i32 32, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %gm64_gr, i32 %gm64_gc)
  %f64_fl_g0 = shl i32 %rf_gld, 2
  %f64_fl_g  = or i32 67, %f64_fl_g0
  br label %f64_fin

f64_use_last:
  %mctx_64l = call i32 @avm_calc_sngl_mode_ctx(i1 %has_a, i32 %afl, i32 1, i1 %has_l, i32 %lfl, i32 1, i32 %flb, i32 1, i32 %far, i32 1, i32 %rf_last)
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
  %p_ii64n = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 18
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_ii64n, i32 2, i32 %upd)
  %do64_1 = mul i32 %mctx_64l, 6
  %do64_64 = zext i32 %do64_1 to i64
  %p_dc64 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %do64_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_dc64, i32 2, i32 %upd)
  %f64_ifcn = call i32 @avm_calc_filter_ctx(ptr %ictx, i32 %mi_row, i1 %has_a, i32 %afl, i32 1, i1 %has_l, i32 %lfl, i32 1, i1 %ok_lb, i32 %flb, i32 1, i1 %ok_ar, i32 %far, i32 1, i32 %rf_last, i1 false)
  %f64_ifon = mul i32 %f64_ifcn, 7
  %f64_ifo64n = zext i32 %f64_ifon to i64
  %p_f64swn = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 5, i64 %f64_ifo64n
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_f64swn, i32 3, i32 %upd)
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
  %p_ii64l = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 18
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_ii64l, i32 2, i32 %upd)
  call void @enc_pred_single_gmv(ptr %ictx, i32 %rf_last, ptr %ref_y, ptr %ref_u, ptr %ref_v, i32 %ys, i32 %uvs, i32 %fw, i32 %fh, i32 %uv_w, i32 %uv_h, ptr %pyd, i32 %ys, ptr %pud, ptr %pvd, i32 %uvs, i32 %bx, i32 %by, i32 64, i32 64, i32 %cbx, i32 %cby, i32 32, i32 32, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %gm64_lr, i32 %gm64_lc)
  %f64_fl_l0 = shl i32 %rf_last, 2
  %f64_fl_l  = or i32 67, %f64_fl_l0
  br label %f64_fin

f64_new:
  ; 64x64 SKIP NEWMV (captures panning camera / large moving objects in ~14 bits!)
  call void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %rf_last)
  br label %f64_nw_m
f64_nw_m:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 2, ptr %p_imc_64l, i32 3, i32 %upd)
  %p_ii64w = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 18
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_ii64w, i32 2, i32 %upd)
  %do64_n1 = mul i32 %mctx_64l, 6
  %do64_n64 = zext i32 %do64_n1 to i64
  %p_dc64n = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %do64_n64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_dc64n, i32 2, i32 %upd)
  %dr64_n = sub i32 %pre_r, %r64_r
  %dc64_n = sub i32 %pre_c, %r64_c
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %dr64_n, i32 %dc64_n)
  %f64_ifcw = call i32 @avm_calc_filter_ctx(ptr %ictx, i32 %mi_row, i1 %has_a, i32 %afl, i32 1, i1 %has_l, i32 %lfl, i32 1, i1 %ok_lb, i32 %flb, i32 1, i1 %ok_ar, i32 %far, i32 1, i32 %rf_last, i1 false)
  %f64_ifow = mul i32 %f64_ifcw, 7
  %f64_ifo64w = zext i32 %f64_ifow to i64
  %p_f64sww = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 5, i64 %f64_ifo64w
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_f64sww, i32 3, i32 %upd)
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
  %f64_mvr  = phi i32 [ %s64_r0, %f64_comp_gm ], [ %gm64_gr, %f64_gld_gm ], [ %r64_r, %f64_nr_m ], [ %gm64_lr, %f64_gm_m ], [ %pre_r, %f64_nw_m ]
  %f64_mvc  = phi i32 [ %s64_c0, %f64_comp_gm ], [ %gm64_gc, %f64_gld_gm ], [ %r64_c, %f64_nr_m ], [ %gm64_lc, %f64_gm_m ], [ %pre_c, %f64_nw_m ]
  %f64_mv1r = phi i32 [ %s64_r1, %f64_comp_gm ], [ 0, %f64_gld_gm ], [ 0, %f64_nr_m ], [ 0, %f64_gm_m ], [ 0, %f64_nw_m ]
  %f64_mv1c = phi i32 [ %s64_c1, %f64_comp_gm ], [ 0, %f64_gld_gm ], [ 0, %f64_nr_m ], [ 0, %f64_gm_m ], [ 0, %f64_nw_m ]
  %f64_cwp  = phi i32 [ %s64_cw, %f64_comp_gm ], [ 8, %f64_gld_gm ], [ 8, %f64_nr_m ], [ 8, %f64_gm_m ], [ 8, %f64_nw_m ]
  %cr64 = lshr i32 %mi_row, 1
  %cc64 = lshr i32 %mi_col, 1
  call void @avm_v15_clear_txb_ent(ptr %core, i32 0, i32 %mi_row, i32 %mi_col, i32 4)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 1, i32 %cr64, i32 %cc64, i32 3)
  call void @avm_v15_clear_txb_ent(ptr %core, i32 2, i32 %cr64, i32 %cc64, i32 3)
  call void @avm_v15_clear_cfl_blk(ptr %core, i32 %mi_row, i32 %mi_col, i32 16, i32 16)
  call void @avm_v15_clear_ym_blk(ptr %core, i32 %mi_row, i32 %mi_col, i32 16, i32 16)
  call void @avm_v15_set_part_ctx(ptr %core, i32 %mi_row, i32 %mi_col, i32 4)
  call void @avm_v15_mark_coded_and_dc(ptr %core, i32 %mi_row, i32 %mi_col, i32 4, i32 1)
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %f64_fl, i32 %f64_mvr, i32 %f64_mvc)
  %f64_is_cp = icmp eq i32 %f64_fl, 9731
  br i1 %f64_is_cp, label %f64_st_mv1, label %f64_ret
f64_st_mv1:
  call void @avm_mi_fill_mv1(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %f64_mv1r, i32 %f64_mv1c)
  call void @avm_mi_fill_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 %f64_cwp, i32 1)
  br label %f64_ret
f64_ret:
  ret void

regular_leaf:
  ; 2. Build spatial MV reference stack & pick GLOBALMV(1) vs NEARMV(0, drl=0/1) vs NEWMV(2)
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %rf_last, ptr %stk_r, ptr %stk_c)
  %rmv_r  = load i32, ptr %stk_r, align 4
  %rmv_c  = load i32, ptr %stk_c, align 4
  %p_sr1  = getelementptr inbounds [8 x i32], ptr %stk_r, i64 0, i64 1
  %p_sc1  = getelementptr inbounds [8 x i32], ptr %stk_c, i64 0, i64 1
  %rmv1_r = load i32, ptr %p_sr1, align 4
  %rmv1_c = load i32, ptr %p_sc1, align 4
  %rmv_ri = ashr i32 %rmv_r, 3
  %rmv_ci = ashr i32 %rmv_c, 3
  %is32_l = icmp sge i32 %bh, 32
  %sstep_l = select i1 %is32_l, i32 2, i32 1
  %sad_gm  = call i32 @enc_eval_gmv_sad(ptr %ictx, i32 %rf_last, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %y_src, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %sstep_l, ptr %cp_ry0, ptr %me_r_p, ptr %me_c_p)
  %gmv_lr  = load i32, ptr %me_r_p, align 4
  %gmv_lc  = load i32, ptr %me_c_p, align 4
  %rmv_nz0 = icmp ne i32 %rmv_r, %gmv_lr
  %rmv_nz1 = icmp ne i32 %rmv_c, %gmv_lc
  %rmv_nz_raw = or i1 %rmv_nz0, %rmv_nz1
  %rmv_rx0 = add i32 %bx, %rmv_ci
  %rmv_ry0 = add i32 %by, %rmv_ri
  %rmv_rx1 = add i32 %rmv_rx0, %bw
  %rmv_ry1 = add i32 %rmv_ry0, %bh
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
  %nr0_sub0 = or i32 %rmv_r, %rmv_c
  %nr0_sub1 = and i32 %nr0_sub0, 7
  %nr0_iss  = icmp ne i32 %nr0_sub1, 0
  br i1 %nr0_iss, label %eval_near_sub, label %eval_near_int
eval_near_sub:
  %nr0_r16 = shl i32 %rmv_r, 1
  %nr0_c16 = shl i32 %rmv_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %nr0_r16, i32 %nr0_c16, i32 0)
  %sad_nr_sub = call i32 @enc_sad_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  br label %chk_near1
eval_near_int:
  %sad_nr_raw = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %rmv_ci, i32 %rmv_ri, i32 %bw, i32 %bh, i32 %sstep_l)
  br label %chk_near1

near_is_zero:
  br label %chk_near1

chk_near1:
  %sad_near0 = phi i32 [ %sad_nr_raw, %eval_near_int ], [ %sad_nr_sub, %eval_near_sub ], [ %sad_gm, %near_is_zero ]
  ; Also evaluate DRL=1 (stk[1]) for single-ref NEARMV when stk[1] != stk[0] and != (0,0) and in-bounds!
  %r1_d0 = icmp ne i32 %rmv1_r, %rmv_r
  %r1_d1 = icmp ne i32 %rmv1_c, %rmv_c
  %r1_z0 = icmp ne i32 %rmv1_r, 0
  %r1_z1 = icmp ne i32 %rmv1_c, 0
  %r1_df = or i1 %r1_d0, %r1_d1
  %r1_nz = or i1 %r1_z0, %r1_z1
  %r1_ri = ashr i32 %rmv1_r, 3
  %r1_ci = ashr i32 %rmv1_c, 3
  %r1_x0 = add i32 %bx, %r1_ci
  %r1_y0 = add i32 %by, %r1_ri
  %r1_x1 = add i32 %r1_x0, %bw
  %r1_y1 = add i32 %r1_y0, %bh
  %r1_b0 = icmp sge i32 %r1_x0, 0
  %r1_b1 = icmp sge i32 %r1_y0, 0
  %r1_b2 = icmp slt i32 %r1_x1, %fw
  %r1_b3 = icmp slt i32 %r1_y1, %fh
  %r1_ba = and i1 %r1_b0, %r1_b1
  %r1_bb = and i1 %r1_b2, %r1_b3
  %r1_ib = and i1 %r1_ba, %r1_bb
  %r1_ok0 = and i1 %r1_df, %r1_nz
  %r1_ok  = and i1 %r1_ok0, %r1_ib
  br i1 %r1_ok, label %eval_near1_sad, label %chk_me_skip

eval_near1_sad:
  %nr1_sub0 = or i32 %rmv1_r, %rmv1_c
  %nr1_sub1 = and i32 %nr1_sub0, 7
  %nr1_iss  = icmp ne i32 %nr1_sub1, 0
  br i1 %nr1_iss, label %eval_near1_sub, label %eval_near1_int
eval_near1_sub:
  %nr1_r16 = shl i32 %rmv1_r, 1
  %nr1_c16 = shl i32 %rmv1_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %nr1_r16, i32 %nr1_c16, i32 0)
  %sad_nr1_sub = call i32 @enc_sad_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  br label %chk_me_skip
eval_near1_int:
  %sad_nr1_f = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %r1_ci, i32 %r1_ri, i32 %bw, i32 %bh, i32 %sstep_l)
  br label %chk_me_skip

chk_me_skip:
  %sad_near1 = phi i32 [ 2147483647, %chk_near1 ], [ %sad_nr1_f, %eval_near1_int ], [ %sad_nr1_sub, %eval_near1_sub ]
  %n1_bt_n0  = icmp slt i32 %sad_near1, %sad_near0
  %sad_near  = select i1 %n1_bt_n0, i32 %sad_near1, i32 %sad_near0
  %near_drl_l = select i1 %n1_bt_n0, i32 1, i32 0
  %near_r_l   = select i1 %n1_bt_n0, i32 %rmv1_r, i32 %rmv_r
  %near_c_l   = select i1 %n1_bt_n0, i32 %rmv1_c, i32 %rmv_c
  %near_ok_l  = or i1 %rmv_nz, %r1_ok
  %sad_best0 = call i32 @llvm.smin.i32(i32 %sad_gm, i32 %sad_near)
  %use_pre = icmp eq i32 %has_pre, 1
  br i1 %use_pre, label %me_use_pre, label %chk_early_me

me_use_pre:
  br label %me_picked

chk_early_me:
  ; Early-skip full ME only when GLOBALMV or NEARMV already has avg SAD <= 0.5 per pixel!
  %bw2_sk0 = mul i32 %bw, %bh
  %bw2_sk  = lshr i32 %bw2_sk0, 1
  %do_skip_me = icmp sle i32 %sad_best0, %bw2_sk
  br i1 %do_skip_me, label %me_early_done, label %run_full_me

me_early_done:
  %early_nr = icmp slt i32 %sad_near, %sad_gm
  %er_r = select i1 %early_nr, i32 %near_r_l, i32 %gmv_lr
  %er_c = select i1 %early_nr, i32 %near_c_l, i32 %gmv_lc
  br label %me_picked

run_full_me:
  %sad_me_f = call i32 @enc_me_search_rect(ptr %y_src, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %rmv_r, i32 %rmv_c, i32 %bw, i32 %bh, i32 %qstep, ptr %me_r_p, ptr %me_c_p)
  %me_rf = load i32, ptr %me_r_p, align 4
  %me_cf = load i32, ptr %me_c_p, align 4
  br label %me_picked

me_picked:
  %me_r = phi i32 [ %pre_r, %me_use_pre ], [ %er_r, %me_early_done ], [ %me_rf, %run_full_me ]
  %me_c = phi i32 [ %pre_c, %me_use_pre ], [ %er_c, %me_early_done ], [ %me_cf, %run_full_me ]
  %sad_me = phi i32 [ %pre_sad, %me_use_pre ], [ %sad_best0, %me_early_done ], [ %sad_me_f, %run_full_me ]

  ; Lagrangian RD mode selection: GLOBALMV(1) vs NEARMV(0, drl=0/1) vs NEWMV(2) with calibrated MVD bit-cost!
  %lam_q = lshr i32 %qstep, 8
  %lam_mv = call i32 @llvm.smax.i32(i32 %lam_q, i32 2)
  %pen_near = shl i32 %lam_mv, 1
  %pen_new  = mul i32 %lam_mv, 4
  %cost_gm = add i32 %sad_gm, 0
  %drl1_pen = select i1 %n1_bt_n0, i32 %lam_mv, i32 0
  %cost_near0 = add i32 %sad_near, %pen_near
  %cost_near1 = add i32 %cost_near0, %drl1_pen
  %cost_near = select i1 %near_ok_l, i32 %cost_near1, i32 2147483647
  %dr_new0 = sub i32 %me_r, %rmv_r
  %dc_new0 = sub i32 %me_c, %rmv_c
  %dr_new  = and i32 %dr_new0, -2
  %dc_new  = and i32 %dc_new0, -2
  %me_r_q  = add i32 %rmv_r, %dr_new
  %me_c_q  = add i32 %rmv_c, %dc_new
  %mr_z = icmp eq i32 %me_r_q, %gmv_lr
  %mc_z = icmp eq i32 %me_c_q, %gmv_lc
  %is_zero_mv = and i1 %mr_z, %mc_z
  %dr_z = icmp eq i32 %dr_new, 0
  %dc_z = icmp eq i32 %dc_new, 0
  %is_near_eq = and i1 %dr_z, %dc_z
  %not_new_ok = or i1 %is_zero_mv, %is_near_eq
  %mvd_c_l   = call i32 @enc_mvd_cost(i32 %dr_new, i32 %dc_new, i32 %lam_mv)
  %cost_new0 = add i32 %sad_me, %pen_new
  %cost_new1 = add i32 %cost_new0, %mvd_c_l
  %cost_new = select i1 %not_new_ok, i32 2147483647, i32 %cost_new1
  ; Pick min(cost_gm, cost_near, cost_new)
  %near_beats_gm = icmp slt i32 %cost_near, %cost_gm
  %best_c0 = select i1 %near_beats_gm, i32 %cost_near, i32 %cost_gm
  %best_m0 = select i1 %near_beats_gm, i32 0, i32 1
  %best_r0 = select i1 %near_beats_gm, i32 %near_r_l, i32 %gmv_lr
  %best_c0_mv = select i1 %near_beats_gm, i32 %near_c_l, i32 %gmv_lc
  %best_d0_l  = select i1 %near_beats_gm, i32 %near_drl_l, i32 0
  %new_beats = icmp slt i32 %cost_new, %best_c0
  %best_c1 = select i1 %new_beats, i32 %cost_new, i32 %best_c0
  %mode_l = select i1 %new_beats, i32 2, i32 %best_m0
  %mv_r_l = select i1 %new_beats, i32 %me_r_q, i32 %best_r0
  %mv_c_l = select i1 %new_beats, i32 %me_c_q, i32 %best_c0_mv
  %drl_l  = select i1 %new_beats, i32 0, i32 %best_d0_l

  ; Compare ALTREF/GOLDEN (with full 2-ref ME + DRL=1!) against best LAST match
  br i1 %has_gld, label %reg_chk_gld, label %reg_ref_done

reg_chk_gld:
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %rf_gld, ptr %stk_r, ptr %stk_c)
  %grmv_r  = load i32, ptr %stk_r, align 4
  %grmv_c  = load i32, ptr %stk_c, align 4
  %grmv1_r = load i32, ptr %p_sr1, align 4
  %grmv1_c = load i32, ptr %p_sc1, align 4
  %grmv_ri = ashr i32 %grmv_r, 3
  %grmv_ci = ashr i32 %grmv_c, 3
  %sad_g_gm  = call i32 @enc_eval_gmv_sad(ptr %ictx, i32 %rf_gld, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %y_src, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %sstep_l, ptr %cp_ry0, ptr %me_r_p, ptr %me_c_p)
  %gmv_gr    = load i32, ptr %me_r_p, align 4
  %gmv_gc    = load i32, ptr %me_c_p, align 4
  %g_nz0 = icmp ne i32 %grmv_r, %gmv_gr
  %g_nz1 = icmp ne i32 %grmv_c, %gmv_gc
  %g_nz_raw = or i1 %g_nz0, %g_nz1
  %g_rx0 = add i32 %bx, %grmv_ci
  %g_ry0 = add i32 %by, %grmv_ri
  %g_rx1 = add i32 %g_rx0, %bw
  %g_ry1 = add i32 %g_ry0, %bh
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
  %gn0_sub0 = or i32 %grmv_r, %grmv_c
  %gn0_sub1 = and i32 %gn0_sub0, 7
  %gn0_iss  = icmp ne i32 %gn0_sub1, 0
  br i1 %gn0_iss, label %g_eval_nr_sub, label %g_eval_nr_int
g_eval_nr_sub:
  %gn0_r16 = shl i32 %grmv_r, 1
  %gn0_c16 = shl i32 %grmv_c, 1
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %gn0_r16, i32 %gn0_c16, i32 0)
  %sad_g_nr0s = call i32 @enc_sad_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  br label %g_chk_nr1
g_eval_nr_int:
  %sad_g_nr0 = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %grmv_ci, i32 %grmv_ri, i32 %bw, i32 %bh, i32 %sstep_l)
  br label %g_chk_nr1
g_nr_z:
  br label %g_chk_nr1
g_chk_nr1:
  %sad_g_nr_a = phi i32 [ %sad_g_nr0, %g_eval_nr_int ], [ %sad_g_nr0s, %g_eval_nr_sub ], [ %sad_g_gm, %g_nr_z ]
  %g1_d0 = icmp ne i32 %grmv1_r, %grmv_r
  %g1_d1 = icmp ne i32 %grmv1_c, %grmv_c
  %g1_z0 = icmp ne i32 %grmv1_r, 0
  %g1_z1 = icmp ne i32 %grmv1_c, 0
  %g1_df = or i1 %g1_d0, %g1_d1
  %g1_nz = or i1 %g1_z0, %g1_z1
  %g1_ri = ashr i32 %grmv1_r, 3
  %g1_ci = ashr i32 %grmv1_c, 3
  %g1_x0 = add i32 %bx, %g1_ci
  %g1_y0 = add i32 %by, %g1_ri
  %g1_x1 = add i32 %g1_x0, %bw
  %g1_y1 = add i32 %g1_y0, %bh
  %g1_b0 = icmp sge i32 %g1_x0, 0
  %g1_b1 = icmp sge i32 %g1_y0, 0
  %g1_b2 = icmp slt i32 %g1_x1, %fw
  %g1_b3 = icmp slt i32 %g1_y1, %fh
  %g1_ba = and i1 %g1_b0, %g1_b1
  %g1_bb = and i1 %g1_b2, %g1_b3
  %g1_ib = and i1 %g1_ba, %g1_bb
  %g1_ok0 = and i1 %g1_df, %g1_nz
  %g1_ok  = and i1 %g1_ok0, %g1_ib
  br i1 %g1_ok, label %g_eval_nr1, label %g_me_chk
g_eval_nr1:
  %gn1_sub0 = or i32 %grmv1_r, %grmv1_c
  %gn1_sub1 = and i32 %gn1_sub0, 7
  %gn1_iss  = icmp ne i32 %gn1_sub1, 0
  br i1 %gn1_iss, label %g_eval_nr1_sub, label %g_eval_nr1_int
g_eval_nr1_sub:
  %gn1_r16 = shl i32 %grmv1_r, 1
  %gn1_c16 = shl i32 %grmv1_c, 1
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %gn1_r16, i32 %gn1_c16, i32 0)
  %sad_gn1_s = call i32 @enc_sad_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  br label %g_me_chk
g_eval_nr1_int:
  %sad_gn1_f = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %g1_ci, i32 %g1_ri, i32 %bw, i32 %bh, i32 %sstep_l)
  br label %g_me_chk
g_me_chk:
  %sad_g_nr1  = phi i32 [ 2147483647, %g_chk_nr1 ], [ %sad_gn1_f, %g_eval_nr1_int ], [ %sad_gn1_s, %g_eval_nr1_sub ]
  %gn1_bt_gn0 = icmp slt i32 %sad_g_nr1, %sad_g_nr_a
  %sad_g_nr   = select i1 %gn1_bt_gn0, i32 %sad_g_nr1, i32 %sad_g_nr_a
  %near_drl_g = select i1 %gn1_bt_gn0, i32 1, i32 0
  %near_r_g   = select i1 %gn1_bt_gn0, i32 %grmv1_r, i32 %grmv_r
  %near_c_g   = select i1 %gn1_bt_gn0, i32 %grmv1_c, i32 %grmv_c
  %near_ok_g  = or i1 %g_nz, %g1_ok
  %sad_g_b0 = call i32 @llvm.smin.i32(i32 %sad_g_gm, i32 %sad_g_nr)
  %g_bw20 = mul i32 %bw, %bh
  %g_bw2  = lshr i32 %g_bw20, 1
  %g_skip_me = icmp sle i32 %sad_g_b0, %g_bw2
  br i1 %g_skip_me, label %g_me_early, label %g_me_full
g_me_early:
  %g_e_nr = icmp slt i32 %sad_g_nr, %sad_g_gm
  %g_er_r = select i1 %g_e_nr, i32 %near_r_g, i32 %gmv_gr
  %g_er_c = select i1 %g_e_nr, i32 %near_c_g, i32 %gmv_gc
  br label %g_me_done
g_me_full:
  %sad_g_mef = call i32 @enc_me_search_rect(ptr %y_src, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, i32 %grmv_r, i32 %grmv_c, i32 %bw, i32 %bh, i32 %qstep, ptr %me_r_p, ptr %me_c_p)
  %g_me_rf = load i32, ptr %me_r_p, align 4
  %g_me_cf = load i32, ptr %me_c_p, align 4
  br label %g_me_done
g_me_done:
  %g_me_r = phi i32 [ %g_er_r, %g_me_early ], [ %g_me_rf, %g_me_full ]
  %g_me_c = phi i32 [ %g_er_c, %g_me_early ], [ %g_me_cf, %g_me_full ]
  %sad_g_me = phi i32 [ %sad_g_b0, %g_me_early ], [ %sad_g_mef, %g_me_full ]
  %cg_gm = add i32 %sad_g_gm, 0
  %gdrl1_pen = select i1 %gn1_bt_gn0, i32 %lam_mv, i32 0
  %cg_nr0 = add i32 %sad_g_nr, %pen_near
  %cg_nr1 = add i32 %cg_nr0, %gdrl1_pen
  %cg_nr = select i1 %near_ok_g, i32 %cg_nr1, i32 2147483647
  %dr_g_new0 = sub i32 %g_me_r, %grmv_r
  %dc_g_new0 = sub i32 %g_me_c, %grmv_c
  %dr_g_new  = and i32 %dr_g_new0, -2
  %dc_g_new  = and i32 %dc_g_new0, -2
  %g_me_rq   = add i32 %grmv_r, %dr_g_new
  %g_me_cq   = add i32 %grmv_c, %dc_g_new
  %g_mrz = icmp eq i32 %g_me_rq, %gmv_gr
  %g_mcz = icmp eq i32 %g_me_cq, %gmv_gc
  %g_zmv = and i1 %g_mrz, %g_mcz
  %g_drz = icmp eq i32 %dr_g_new, 0
  %g_dcz = icmp eq i32 %dc_g_new, 0
  %g_neq = and i1 %g_drz, %g_dcz
  %g_nnw = or i1 %g_zmv, %g_neq
  %mvd_c_g = call i32 @enc_mvd_cost(i32 %dr_g_new, i32 %dc_g_new, i32 %lam_mv)
  %cg_nw0  = add i32 %sad_g_me, %pen_new
  %cg_nw1  = add i32 %cg_nw0, %mvd_c_g
  %cg_nw   = select i1 %g_nnw, i32 2147483647, i32 %cg_nw1
  %g_nb_gm = icmp slt i32 %cg_nr, %cg_gm
  %gb_c0 = select i1 %g_nb_gm, i32 %cg_nr, i32 %cg_gm
  %gb_m0 = select i1 %g_nb_gm, i32 0, i32 1
  %gb_r0 = select i1 %g_nb_gm, i32 %near_r_g, i32 %gmv_gr
  %gb_c0m = select i1 %g_nb_gm, i32 %near_c_g, i32 %gmv_gc
  %gb_d0  = select i1 %g_nb_gm, i32 %near_drl_g, i32 0
  %g_nw_b = icmp slt i32 %cg_nw, %gb_c0
  %gb_c1 = select i1 %g_nw_b, i32 %cg_nw, i32 %gb_c0
  %mode_g = select i1 %g_nw_b, i32 2, i32 %gb_m0
  %mv_r_g = select i1 %g_nw_b, i32 %g_me_rq, i32 %gb_r0
  %mv_c_g = select i1 %g_nw_b, i32 %g_me_cq, i32 %gb_c0m
  %drl_g  = select i1 %g_nw_b, i32 0, i32 %gb_d0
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
  %drl_gf  = phi i32 [ 0, %me_picked ], [ %drl_g, %g_me_done ]

  ; Fast Intra Fallback check (is_inter = 0) when best inter cost is high (> 10 * bw * bh) and square <= 32x32
  %bw2_if = mul i32 %bw, %bh
  %if_thr = mul i32 %bw2_if, 10
  %try_intra0 = icmp sgt i32 %best_i_cost, %if_thr
  %can_intra0 = icmp slt i32 %bsl, 4
  %not_rect_i = xor i1 %is_rect_l, true
  %can_intra  = and i1 %can_intra0, %not_rect_i
  %try_intra  = and i1 %try_intra0, %can_intra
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
  %intra_sad   = shl i32 %ivad_x, 2
  %intra_pen   = shl i32 %bw2_if, 1
  %intra_cost  = add i32 %intra_sad, %intra_pen
  %pick_intra0 = icmp slt i32 %intra_cost, %best_i_cost
  %no_cp_ia    = xor i1 %has_cp_e, true
  %pick_intra  = and i1 %pick_intra0, %no_cp_ia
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
  %drl_use = select i1 %use_gld, i32 %drl_gf, i32 %drl_l
  %mv_r = select i1 %use_gld, i32 %mvr_gf, i32 %mv_r_l
  %mv_c = select i1 %use_gld, i32 %mvc_gf, i32 %mv_c_l
  %dr_use = select i1 %use_gld, i32 %dr_gf, i32 %dr_new
  %dc_use = select i1 %use_gld, i32 %dc_gf, i32 %dc_new
  %use_ry = select i1 %use_gld, ptr %gld_y, ptr %ref_y
  %use_ru = select i1 %use_gld, ptr %gld_u, ptr %ref_u
  %use_rv = select i1 %use_gld, ptr %gld_v, ptr %ref_v
  %mode_ctx = call i32 @avm_calc_sngl_mode_ctx(i1 %has_a, i32 %afl, i32 1, i1 %has_l, i32 %lfl, i32 1, i32 %flb, i32 1, i32 %far, i32 1, i32 %ref_frame)
  %im_o = mul i32 %mode_ctx, 7
  %im_64 = zext i32 %im_o to i64
  %p_imc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 3, i64 %im_64

  ; 3. Run exact 8-tap MC for Y (bw x bw), U (cbw x cbw), V (cbw x cbw)
  ;    When ref_mode == 1 (compound-enabled B-frame), also evaluate GLOBALMV_GLOBALMV compound avg!
  br i1 %has_cp_e, label %eval_reg_comp, label %run_single_mc

eval_reg_comp:
  %cp_sh32 = add i32 0, 0
  ; Re-evaluate single-ref winner with EXACT 8-tap MC + 4x4 Hadamard SATD so single vs compound is 100% apples-to-apples!
  %sr_r16 = shl i32 %mv_r, 1
  %sr_c16 = shl i32 %mv_c, 1
  call void @avm_v15_mc_8bit(ptr %use_ry, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %sr_r16, i32 %sr_c16, i32 0)
  %sr_satd = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %sr_is_nr = icmp eq i32 %mode, 0
  %sr_is_nw = icmp eq i32 %mode, 2
  %sr_mvd_c = call i32 @enc_mvd_cost(i32 %dr_use, i32 %dc_use, i32 %lam_mv)
  %sr_pnw   = add i32 %pen_new, %sr_mvd_c
  %sr_p0    = select i1 %sr_is_nr, i32 %pen_near, i32 0
  %sr_pen   = select i1 %sr_is_nw, i32 %sr_pnw, i32 %sr_p0
  %sr_cost_satd = add i32 %sr_satd, %sr_pen
  ; Setup joint compound MV list ONCE for SKIP_MODE (drl=0/1) AND joint compound modes (cm=2,4)
  call void @avm_setup_comp_ref_mv_list_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 0, i32 1, ptr %jstk0_r, ptr %jstk0_c, ptr %jstk1_r, ptr %jstk1_c, ptr %jstk_cw)
  %jrm0_r = load i32, ptr %jstk0_r, align 4
  %jrm0_c = load i32, ptr %jstk0_c, align 4
  %jrm1_r = load i32, ptr %jstk1_r, align 4
  %jrm1_c = load i32, ptr %jstk1_c, align 4
  ; Candidate S0: AV2 SKIP_MODE drl=0 (cm=5): 1-2 bits header, SHARP filter (ifilt=2)!
  %s0_r0 = shl i32 %jrm0_r, 1
  %s0_c0 = shl i32 %jrm0_c, 1
  %s0_r1 = shl i32 %jrm1_r, 1
  %s0_c1 = shl i32 %jrm1_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_ry0, i32 %bw,  i32 %bw,  i32 %bh,  i32 %bx,  i32 %by,  i32 %s0_r0, i32 %s0_c0, i32 2)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_ry,  i32 %bw,  i32 %bw,  i32 %bh,  i32 %bx,  i32 %by,  i32 %s0_r1, i32 %s0_c1, i32 2)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bh)
  %sad_s0_raw = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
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
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %s1_r0, i32 %s1_c0, i32 2)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %s1_r1, i32 %s1_c1, i32 2)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bh)
  %sad_s1_raw = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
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

  ; Candidate A: GLOBALMV_GLOBALMV (cm=3)
  %p_cg0t = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 0
  %p_cg1t = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 1
  %cg0_tv = load i32, ptr %p_cg0t, align 4
  %cg1_tv = load i32, ptr %p_cg1t, align 4
  %cg_any = or i32 %cg0_tv, %cg1_tv
  %s0_or0  = or i32 %jrm0_r, %jrm0_c
  %s0_or1  = or i32 %jrm1_r, %jrm1_c
  %s0_ora0 = or i32 %s0_or0, %s0_or1
  %s0_ora  = or i32 %s0_ora0, %cg_any
  %try_gm  = icmp ne i32 %s0_ora, 0
  br i1 %try_gm, label %eval_cp_gm, label %after_cp_gm

eval_cp_gm:
  call void @avm_cur_gmv_2d(ptr %ictx, i32 0, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %me_r_p, ptr %me_c_p)
  %cg_0r = load i32, ptr %me_r_p, align 4
  %cg_0c = load i32, ptr %me_c_p, align 4
  call void @avm_cur_gmv_2d(ptr %ictx, i32 1, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, ptr %me_r_p, ptr %me_c_p)
  %cg_1r = load i32, ptr %me_r_p, align 4
  %cg_1c = load i32, ptr %me_c_p, align 4
  %cg_min = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %cg_gt1 = icmp sgt i32 %cg_min, 1
  %p_cgw0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 0
  %p_cgw1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 1
  %cgw0_v = load i32, ptr %p_cgw0, align 4
  %cgw1_v = load i32, ptr %p_cgw1, align 4
  %cgw0_b = icmp ne i32 %cgw0_v, 0
  %cgw1_b = icmp ne i32 %cgw1_v, 0
  %cg_uw0 = and i1 %cg_gt1, %cgw0_b
  %cg_uw1 = and i1 %cg_gt1, %cgw1_b
  %cg_0r16 = shl i32 %cg_0r, 1
  %cg_0c16 = shl i32 %cg_0c, 1
  %cg_1r16 = shl i32 %cg_1r, 1
  %cg_1c16 = shl i32 %cg_1c, 1
  call void @enc_prep_comp_16bit(ptr %ictx, i32 0, i1 %cg_uw0, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_p0e, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cg_0r16, i32 %cg_0c16, i32 0, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 1, i1 %cg_uw1, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_p1e, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cg_1r16, i32 %cg_1c16, i32 0, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0)
  call void @avm_v15_avg_prep_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh)
  %sad_cp_gm_raw = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %sad_cp_gm0    = lshr i32 %sad_cp_gm_raw, %cp_sh32
  %sad_cp_gm_v   = add i32 %sad_cp_gm0, %pen_near
  br label %after_cp_gm

after_cp_gm:
  %sad_cp_gm = phi i32 [ 2147483647, %after_cp_s1 ], [ %sad_cp_gm_v, %eval_cp_gm ]
  %cg_0r_p   = phi i32 [ 0, %after_cp_s1 ], [ %cg_0r, %eval_cp_gm ]
  %cg_0c_p   = phi i32 [ 0, %after_cp_s1 ], [ %cg_0c, %eval_cp_gm ]
  %cg_1r_p   = phi i32 [ 0, %after_cp_s1 ], [ %cg_1r, %eval_cp_gm ]
  %cg_1c_p   = phi i32 [ 0, %after_cp_s1 ], [ %cg_1c, %eval_cp_gm ]
  %gm_bt_s   = icmp slt i32 %sad_cp_gm, %cp_cs
  %cp_cg     = select i1 %gm_bt_s, i32 %sad_cp_gm, i32 %cp_cs
  %cp_mg     = select i1 %gm_bt_s, i32 3, i32 %cp_ms
  %cp_r0_g   = select i1 %gm_bt_s, i32 %cg_0r_p, i32 %cp_r0_s
  %cp_c0_g   = select i1 %gm_bt_s, i32 %cg_0c_p, i32 %cp_c0_s
  %cp_r1_g   = select i1 %gm_bt_s, i32 %cg_1r_p, i32 %cp_r1_s
  %cp_c1_g   = select i1 %gm_bt_s, i32 %cg_1c_p, i32 %cp_c1_s

  ; Candidate B: NEARMV_NEARMV (cm=0): mv0=(rmv_r, rmv_c), mv1=(grmv_rf, grmv_cf)
  %cn_r0 = icmp ne i32 %rmv_r, 0
  %cn_c0 = icmp ne i32 %rmv_c, 0
  %cn_r1 = icmp ne i32 %grmv_rf, 0
  %cn_c1 = icmp ne i32 %grmv_cf, 0
  %cn_0  = or i1 %cn_r0, %cn_c0
  %cn_1  = or i1 %cn_r1, %cn_c1
  %cn_nz0 = or i1 %cn_0, %cn_1
  ; Normative AV2 RefineMV eligibility: min(bw,bh)>=8 && bw*bh>64 && refdist[0]==-refdist[1] && refdist[0]!=0
  %rmv_min_e = call i32 @llvm.smin.i32(i32 %bw, i32 %bh)
  %rmv_ar_e  = mul i32 %bw, %bh
  %rmv_s0_e  = icmp sge i32 %rmv_min_e, 8
  %rmv_s1_e  = icmp sgt i32 %rmv_ar_e, 64
  %p_rd0_re  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 0
  %p_rd1_re  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 1
  %rd0_re    = load i32, ptr %p_rd0_re, align 4
  %rd1_re    = load i32, ptr %p_rd1_re, align 4
  %n_rd1_re  = sub i32 0, %rd1_re
  %rmv_d0_e  = icmp eq i32 %rd0_re, %n_rd1_re
  %rmv_d1_e  = icmp ne i32 %rd0_re, 0
  %rmv_e0_e  = and i1 %rmv_s0_e, %rmv_s1_e
  %rmv_e1_e  = and i1 %rmv_d0_e, %rmv_d1_e
  %rmv_elig_e = and i1 %rmv_e0_e, %rmv_e1_e
  %op_s0_e   = icmp sle i32 %rd0_re, 0
  %op_s1_e   = icmp sle i32 %rd1_re, 0
  %op_opp_e  = xor i1 %op_s0_e, %op_s1_e
  %eop_m_b   = load i32, ptr @enc_opfl_mode, align 4
  %eop_on_b  = icmp eq i32 %eop_m_b, 2
  %opfl_e0   = and i1 %rmv_s0_e, %op_opp_e
  %opfl_elig_e = and i1 %opfl_e0, %eop_on_b
  %cn_nz0a = or i1 %cn_nz0, %rmv_elig_e
  %cn_nz   = or i1 %cn_nz0a, %opfl_elig_e
  br i1 %cn_nz, label %eval_cp_nn, label %after_cp_nn

eval_cp_nn:
  %nn_use_ro = or i1 %opfl_elig_e, %rmv_elig_e
  br i1 %nn_use_ro, label %eval_cp_nn_rmv, label %eval_cp_nn_std
eval_cp_nn_rmv:
  br i1 %opfl_elig_e, label %eval_cp_nn_opfl, label %eval_cp_nn_rmv_only
eval_cp_nn_opfl:
  %nn_rmv_m = select i1 %rmv_elig_e, i32 2, i32 0
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr null, ptr null, ptr null, ptr null, i32 %uvs, ptr %cp_ry0, i32 %bw, ptr null, ptr null, i32 0, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %rmv_r, i32 %rmv_c, i32 %grmv_rf, i32 %grmv_cf, i32 %nn_rmv_m, i32 %rd0_re, i32 %rd1_re, ptr null, i32 0, i32 2, i32 8)
  br label %eval_cp_nn_satd
eval_cp_nn_rmv_only:
  call void @avm_v15_refine_mv_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr null, ptr null, ptr null, ptr null, i32 %uvs, ptr %cp_ry0, i32 %bw, ptr null, ptr null, i32 0, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %rmv_r, i32 %rmv_c, i32 %grmv_rf, i32 %grmv_cf, i32 1, ptr null, i32 0, i32 2, i32 8)
  br label %eval_cp_nn_satd
eval_cp_nn_std:
  %cnn_r0 = shl i32 %rmv_r, 1
  %cnn_c0 = shl i32 %rmv_c, 1
  %cnn_r1 = shl i32 %grmv_rf, 1
  %cnn_c1 = shl i32 %grmv_cf, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cnn_r0, i32 %cnn_c0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cnn_r1, i32 %cnn_c1, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bh)
  br label %eval_cp_nn_satd
eval_cp_nn_satd:
  %sad_cp_nn_raw = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %sad_cp_nn_v   = lshr i32 %sad_cp_nn_raw, %cp_sh32
  br label %after_cp_nn

after_cp_nn:
  %sad_cp_nn = phi i32 [ 2147483647, %after_cp_gm ], [ %sad_cp_nn_v, %eval_cp_nn_satd ]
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
  br i1 %opfl_elig_e, label %eval_cp_nw_opfl, label %eval_cp_nw_std
eval_cp_nw_opfl:
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr null, ptr null, ptr null, ptr null, i32 %uvs, ptr %cp_ry0, i32 %bw, ptr null, ptr null, i32 0, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %rmv_r, i32 %rmv_c, i32 %mvr_gf, i32 %mvc_gf, i32 0, i32 %rd0_re, i32 %rd1_re, ptr null, i32 0, i32 2, i32 8)
  br label %eval_cp_nw_satd
eval_cp_nw_std:
  %cnw_r0 = shl i32 %rmv_r, 1
  %cnw_c0 = shl i32 %rmv_c, 1
  %cnw_r1 = shl i32 %mvr_gf, 1
  %cnw_c1 = shl i32 %mvc_gf, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cnw_r0, i32 %cnw_c0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cnw_r1, i32 %cnw_c1, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bh)
  br label %eval_cp_nw_satd
eval_cp_nw_satd:
  %sad_cp_nw_raw = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %sad_cp_nw_r   = lshr i32 %sad_cp_nw_raw, %cp_sh32
  %mvd_cp_nw     = call i32 @enc_mvd_cost(i32 %dr_gf, i32 %dc_gf, i32 %lam_mv)
  %cost_cp_nw0   = add i32 %sad_cp_nw_r, %pen_new
  %cost_cp_nw    = add i32 %cost_cp_nw0, %mvd_cp_nw
  br label %after_cp_nw

after_cp_nw:
  %cost_cp_nw_f = phi i32 [ 2147483647, %after_cp_nn ], [ %cost_cp_nw, %eval_cp_nw_satd ]
  %nw_bt_c0 = icmp slt i32 %cost_cp_nw_f, %cp_c0
  %cp_c1    = select i1 %nw_bt_c0, i32 %cost_cp_nw_f, i32 %cp_c0
  %cp_m1    = select i1 %nw_bt_c0, i32 1, i32 %cp_m0
  %cp_r0_1  = select i1 %nw_bt_c0, i32 %rmv_r, i32 %cp_r0_0
  %cp_c0_1  = select i1 %nw_bt_c0, i32 %rmv_c, i32 %cp_c0_0
  %cp_r1_1  = select i1 %nw_bt_c0, i32 %mvr_gf, i32 %cp_r1_0
  %cp_c1_1  = select i1 %nw_bt_c0, i32 %mvc_gf, i32 %cp_c1_0

  ; Joint compound candidates D: NEWMV_NEARMV (cm=2), E: NEWMV_NEWMV (cm=4), F: JOINT_NEWMV (cm=7)
  %is_ml2  = icmp eq i32 %mode_l, 2
  %is_mg2  = icmp eq i32 %mode_gf, 2
  %bw2_jnt = mul i32 %bw, %bh
  %is_hi_e = icmp sgt i32 %best_i_cost, %bw2_jnt
  %try_j0  = or i1 %is_ml2, %is_mg2
  %try_jnt = or i1 %try_j0, %is_hi_e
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
  br i1 %opfl_elig_e, label %eval_cp_wn_opfl, label %eval_cp_wn_std
eval_cp_wn_opfl:
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr null, ptr null, ptr null, ptr null, i32 %uvs, ptr %cp_ry0, i32 %bw, ptr null, ptr null, i32 0, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %j_mv0r, i32 %j_mv0c, i32 %jrm1_r, i32 %jrm1_c, i32 0, i32 %rd0_re, i32 %rd1_re, ptr null, i32 0, i32 2, i32 8)
  br label %eval_cp_wn_satd
eval_cp_wn_std:
  %cwn_r0 = shl i32 %j_mv0r, 1
  %cwn_c0 = shl i32 %j_mv0c, 1
  %cwn_r1 = shl i32 %jrm1_r, 1
  %cwn_c1 = shl i32 %jrm1_c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cwn_r0, i32 %cwn_c0, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cwn_r1, i32 %cwn_c1, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bh)
  br label %eval_cp_wn_satd
eval_cp_wn_satd:
  %sad_cp_wn_raw = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %sad_cp_wn_r   = lshr i32 %sad_cp_wn_raw, %cp_sh32
  %mvd_cp_wn     = call i32 @enc_mvd_cost(i32 %j_dr0_v, i32 %j_dc0_v, i32 %lam_mv)
  %cost_cp_wn0   = add i32 %sad_cp_wn_r, %pen_new
  %cost_cp_wn    = add i32 %cost_cp_wn0, %mvd_cp_wn
  br label %after_cp_wn

after_cp_wn:
  %cost_cp_wn_f = phi i32 [ 2147483647, %eval_cp_jnt ], [ %cost_cp_wn, %eval_cp_wn_satd ]
  %wn_bt_c1 = icmp slt i32 %cost_cp_wn_f, %cp_c1
  %cp_c2    = select i1 %wn_bt_c1, i32 %cost_cp_wn_f, i32 %cp_c1
  %cp_m2    = select i1 %wn_bt_c1, i32 2, i32 %cp_m1
  %cp_r0_2  = select i1 %wn_bt_c1, i32 %j_mv0r, i32 %cp_r0_1
  %cp_c0_2  = select i1 %wn_bt_c1, i32 %j_mv0c, i32 %cp_c0_1
  %cp_r1_2  = select i1 %wn_bt_c1, i32 %jrm1_r, i32 %cp_r1_1
  %cp_c1_2  = select i1 %wn_bt_c1, i32 %jrm1_c, i32 %cp_c1_1

  ; Candidate E: NEWMV_NEWMV (cm=4) with 2-pass alternating 1/4-pel SATD bi-pred refinement (MV1 then MV0)!
  %cww_r0 = shl i32 %j_mv0r, 1
  %cww_c0 = shl i32 %j_mv0c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cww_r0, i32 %cww_c0, i32 0)
  %_s_p1  = call i32 @enc_bipred_refine_mv1(ptr %y_src, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh, i32 %j_mv1r, i32 %j_mv1c, i32 %jrm1_r, i32 %jrm1_c, i32 %lam_mv, ptr %me_r_p, ptr %me_c_p)
  %rf_m1r0 = load i32, ptr %me_r_p, align 4
  %rf_m1c0 = load i32, ptr %me_c_p, align 4
  %j_dr1_r0 = sub i32 %rf_m1r0, %jrm1_r
  %j_dc1_r0 = sub i32 %rf_m1c0, %jrm1_c
  %j_dr1_rf = and i32 %j_dr1_r0, -2
  %j_dc1_rf = and i32 %j_dc1_r0, -2
  %j_mv1r_rf = add i32 %jrm1_r, %j_dr1_rf
  %j_mv1c_rf = add i32 %jrm1_c, %j_dc1_rf
  ; Pass 2: hold refined pred1 fixed and refine MV0 against pred1!
  %cww_r1 = shl i32 %j_mv1r_rf, 1
  %cww_c1 = shl i32 %j_mv1c_rf, 1
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %cww_r1, i32 %cww_c1, i32 0)
  %sad_cp_ww_raw = call i32 @enc_bipred_refine_mv1(ptr %y_src, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx, i32 %by, ptr %cp_ry, i32 %bw, i32 %bh, i32 %j_mv0r, i32 %j_mv0c, i32 %jrm0_r, i32 %jrm0_c, i32 %lam_mv, ptr %me_r_p, ptr %me_c_p)
  %rf_m0r0 = load i32, ptr %me_r_p, align 4
  %rf_m0c0 = load i32, ptr %me_c_p, align 4
  %j_dr0_r0 = sub i32 %rf_m0r0, %jrm0_r
  %j_dc0_r0 = sub i32 %rf_m0c0, %jrm0_c
  %j_dr0_rf = and i32 %j_dr0_r0, -2
  %j_dc0_rf = and i32 %j_dc0_r0, -2
  %j_mv0r_rf = add i32 %jrm0_r, %j_dr0_rf
  %j_mv0c_rf = add i32 %jrm0_c, %j_dc0_rf
  %sad_cp_ww_r = lshr i32 %sad_cp_ww_raw, %cp_sh32
  %mvd_ww0     = call i32 @enc_mvd_cost(i32 %j_dr0_rf, i32 %j_dc0_rf, i32 %lam_mv)
  %mvd_ww1     = call i32 @enc_mvd_cost(i32 %j_dr1_rf, i32 %j_dc1_rf, i32 %lam_mv)
  %mvd_ww      = add i32 %mvd_ww0, %mvd_ww1
  %pen_ww0     = add i32 %pen_new, %pen_new
  %pen_ww      = add i32 %pen_ww0, %mvd_ww
  %cost_cp_ww  = add i32 %sad_cp_ww_r, %pen_ww
  %ww_bt_c2    = icmp slt i32 %cost_cp_ww, %cp_c2
  %cp_c3       = select i1 %ww_bt_c2, i32 %cost_cp_ww, i32 %cp_c2
  %cp_m3       = select i1 %ww_bt_c2, i32 4, i32 %cp_m2
  %cp_r0_3     = select i1 %ww_bt_c2, i32 %j_mv0r_rf, i32 %cp_r0_2
  %cp_c0_3     = select i1 %ww_bt_c2, i32 %j_mv0c_rf, i32 %cp_c0_2
  %cp_r1_3     = select i1 %ww_bt_c2, i32 %j_mv1r_rf, i32 %cp_r1_2
  %cp_c1_3     = select i1 %ww_bt_c2, i32 %j_mv1c_rf, i32 %cp_c1_2
  %cp_jdr0_3   = select i1 %ww_bt_c2, i32 %j_dr0_rf,  i32 %j_dr0_v
  %cp_jdc0_3   = select i1 %ww_bt_c2, i32 %j_dc0_rf,  i32 %j_dc0_v
  ; Candidate F: JOINT_NEWMV (cm=7) on symmetric B-frames (rd0 == -rd1, 1 MVD mirrored to ref1 + unlocks CWP!)
  %p_rd0_jn = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 0
  %p_rd1_jn = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 1
  %rd0_jn   = load i32, ptr %p_rd0_jn, align 4
  %rd1_jn   = load i32, ptr %p_rd1_jn, align 4
  %n_rd1_jn = sub i32 0, %rd1_jn
  %jn_sym   = icmp eq i32 %rd0_jn, %n_rd1_jn
  %jn_nz0   = icmp ne i32 %rd0_jn, 0
  %try_jn_c = and i1 %jn_sym, %jn_nz0
  br i1 %try_jn_c, label %eval_cp_jnmv, label %after_cp_jnt

eval_cp_jnmv:
  %jd_r_diff = sub i32 %j_dr0_rf, %j_dr1_rf
  %jd_c_diff = sub i32 %j_dc0_rf, %j_dc1_rf
  %jd_r_avg  = ashr i32 %jd_r_diff, 1
  %jd_c_avg  = ashr i32 %jd_c_diff, 1
  %jd_r_q    = and i32 %jd_r_avg, -2
  %jd_c_q    = and i32 %jd_c_avg, -2
  %jn_m0r    = add i32 %jrm0_r, %jd_r_q
  %jn_m0c    = add i32 %jrm0_c, %jd_c_q
  %jn_m1r    = sub i32 %jrm1_r, %jd_r_q
  %jn_m1c    = sub i32 %jrm1_c, %jd_c_q
  br i1 %opfl_elig_e, label %jn_do_opfl, label %jn_do_std
jn_do_opfl:
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr null, ptr null, ptr null, ptr null, i32 %uvs, ptr %cp_ry0, i32 %bw, ptr null, ptr null, i32 0, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %jn_m0r, i32 %jn_m0c, i32 %jn_m1r, i32 %jn_m1c, i32 0, i32 %rd0_jn, i32 %rd1_jn, ptr null, i32 0, i32 2, i32 8)
  br label %jn_do_satd
jn_do_std:
  %jn_r0_16  = shl i32 %jn_m0r, 1
  %jn_c0_16  = shl i32 %jn_m0c, 1
  %jn_r1_16  = shl i32 %jn_m1r, 1
  %jn_c1_16  = shl i32 %jn_m1c, 1
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry0, i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %jn_r0_16, i32 %jn_c0_16, i32 0)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_ry,  i32 %bw, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %jn_r1_16, i32 %jn_c1_16, i32 0)
  call void @avm_v15_avg_pred_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_ry, i32 %bw, i32 %bw, i32 %bh)
  br label %jn_do_satd
jn_do_satd:
  %sad_jn_raw = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %sad_jn_r   = lshr i32 %sad_jn_raw, %cp_sh32
  %mvd_jn     = call i32 @enc_mvd_cost(i32 %jd_r_q, i32 %jd_c_q, i32 %lam_mv)
  %cost_jn0   = add i32 %sad_jn_r, %pen_new
  %cost_jn    = add i32 %cost_jn0, %mvd_jn
  %jn_bt_c3   = icmp slt i32 %cost_jn, %cp_c3
  %cp_c4      = select i1 %jn_bt_c3, i32 %cost_jn, i32 %cp_c3
  %cp_m4      = select i1 %jn_bt_c3, i32 7,        i32 %cp_m3
  %cp_r0_4    = select i1 %jn_bt_c3, i32 %jn_m0r,  i32 %cp_r0_3
  %cp_c0_4    = select i1 %jn_bt_c3, i32 %jn_m0c,  i32 %cp_c0_3
  %cp_r1_4    = select i1 %jn_bt_c3, i32 %jn_m1r,  i32 %cp_r1_3
  %cp_c1_4    = select i1 %jn_bt_c3, i32 %jn_m1c,  i32 %cp_c1_3
  %cp_jdr0_4  = select i1 %jn_bt_c3, i32 %jd_r_q,  i32 %cp_jdr0_3
  %cp_jdc0_4  = select i1 %jn_bt_c3, i32 %jd_c_q,  i32 %cp_jdc0_3
  br label %after_cp_jnt

after_cp_jnt:
  %cp_best_c = phi i32 [ %cp_c1, %after_cp_nw ], [ %cp_c3, %after_cp_wn ], [ %cp_c4, %jn_do_satd ]
  %cp_best_m = phi i32 [ %cp_m1, %after_cp_nw ], [ %cp_m3, %after_cp_wn ], [ %cp_m4, %jn_do_satd ]
  %cp_mv0r   = phi i32 [ %cp_r0_1, %after_cp_nw ], [ %cp_r0_3, %after_cp_wn ], [ %cp_r0_4, %jn_do_satd ]
  %cp_mv0c   = phi i32 [ %cp_c0_1, %after_cp_nw ], [ %cp_c0_3, %after_cp_wn ], [ %cp_c0_4, %jn_do_satd ]
  %cp_mv1r   = phi i32 [ %cp_r1_1, %after_cp_nw ], [ %cp_r1_3, %after_cp_wn ], [ %cp_r1_4, %jn_do_satd ]
  %cp_mv1c   = phi i32 [ %cp_c1_1, %after_cp_nw ], [ %cp_c1_3, %after_cp_wn ], [ %cp_c1_4, %jn_do_satd ]
  %cp_jdr0   = phi i32 [ 0, %after_cp_nw ], [ %cp_jdr0_3, %after_cp_wn ], [ %cp_jdr0_4, %jn_do_satd ]
  %cp_jdc0   = phi i32 [ 0, %after_cp_nw ], [ %cp_jdc0_3, %after_cp_wn ], [ %cp_jdc0_4, %jn_do_satd ]
  %cp_jdr1   = phi i32 [ 0, %after_cp_nw ], [ %j_dr1_rf, %after_cp_wn ], [ %j_dr1_rf, %jn_do_satd ]
  %cp_jdc1   = phi i32 [ 0, %after_cp_nw ], [ %j_dc1_rf, %after_cp_wn ], [ %j_dc1_rf, %jn_do_satd ]
  %pick_cp = icmp sle i32 %cp_best_c, %sr_cost_satd
  br i1 %pick_cp, label %do_comp_uv, label %run_single_mc

do_comp_uv:
  %cp_is_nn_r = icmp eq i32 %cp_best_m, 0
  %cp_use_rmv = and i1 %cp_is_nn_r, %rmv_elig_e
  %cp_is_m1   = icmp eq i32 %cp_best_m, 1
  %cp_is_m2   = icmp eq i32 %cp_best_m, 2
  %cp_is_m4   = icmp eq i32 %cp_best_m, 4
  %cp_is_12   = or i1 %cp_is_m1, %cp_is_m2
  %cp_is_124  = or i1 %cp_is_12, %cp_is_m4
  %cp_dir_op  = and i1 %cp_is_124, %opfl_elig_e
  %cp_go_op   = or i1 %cp_use_rmv, %cp_dir_op
  br i1 %cp_go_op, label %do_comp_rmv, label %do_comp_std
do_comp_rmv:
  %cp_ro_m   = phi i32 [ %cp_best_m, %do_comp_uv ], [ %cp_best_m, %cwp_rdo_done ]
  %cp_ro_rm  = phi i32 [ 0, %cwp_rdo_done ], [ 2, %do_comp_uv ]
  %cp_ro_rmf = select i1 %cp_use_rmv, i32 %cp_ro_rm, i32 0
  %p_mig_re  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 31
  %p_mic_re  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 25
  %mig_re    = load ptr, ptr %p_mig_re, align 8
  %mic_re    = load i32, ptr %p_mic_re, align 4
  %fhp7_re   = add i32 %fh, 7
  %fmir0_re  = lshr i32 %fhp7_re, 3
  %fmir_re   = shl i32 %fmir0_re, 1
  %mic_re64  = zext i32 %mic_re to i64
  %fmir_re64 = zext i32 %fmir_re to i64
  %mi_tot_re = mul i64 %mic_re64, %fmir_re64
  %rmv_off_e = mul i64 %mi_tot_re, 14
  %rmv_grd_e = getelementptr inbounds i8, ptr %mig_re, i64 %rmv_off_e
  %iw8_re    = lshr i32 %mic_re, 1
  br i1 %opfl_elig_e, label %do_comp_opfl_call, label %do_comp_rmv_only_call
do_comp_opfl_call:
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %ref_u, ptr %gld_u, ptr %ref_v, ptr %gld_v, i32 %uvs, ptr %pred_y, i32 %bw, ptr %pred_u, ptr %pred_v, i32 %cbw, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %cp_mv0r, i32 %cp_mv0c, i32 %cp_mv1r, i32 %cp_mv1c, i32 %cp_ro_rmf, i32 %rd0_re, i32 %rd1_re, ptr %rmv_grd_e, i32 %iw8_re, i32 2, i32 8)
  br label %do_comp_ro_done
do_comp_rmv_only_call:
  call void @avm_v15_refine_mv_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %ref_u, ptr %gld_u, ptr %ref_v, ptr %gld_v, i32 %uvs, ptr %pred_y, i32 %bw, ptr %pred_u, ptr %pred_v, i32 %cbw, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %cp_mv0r, i32 %cp_mv0c, i32 %cp_mv1r, i32 %cp_mv1c, i32 1, ptr %rmv_grd_e, i32 %iw8_re, i32 2, i32 8)
  br label %do_comp_ro_done
do_comp_ro_done:
  ; 1. Normative AV2 RefineMV Stage B (explicit refine_mv=1 + OPFL) RDO on NEARMV_NEWMV/NEWMV_NEARMV/NEWMV_NEWMV/JOINT_NEWMV!
  %ro_sd0   = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %pred_y, i32 %bw, i32 %bh)
  %ro_px    = mul i32 %bw, %bh
  %ro_hi0   = icmp sgt i32 %ro_sd0, %ro_px
  %ro_nimp  = xor i1 %cp_use_rmv, true
  %ro_r1_0  = and i1 %rmv_elig_e, %ro_nimp
  %ro_r1_1  = and i1 %ro_r1_0, %opfl_elig_e
  %ro_try_r1 = and i1 %ro_r1_1, %ro_hi0
  br i1 %ro_try_r1, label %ro_eval_rmv1, label %ro_chk_seg

ro_eval_rmv1:
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr null, ptr null, ptr null, ptr null, i32 %uvs, ptr %cp_ry0, i32 %bw, ptr null, ptr null, i32 0, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %cp_mv0r, i32 %cp_mv0c, i32 %cp_mv1r, i32 %cp_mv1c, i32 1, i32 %rd0_re, i32 %rd1_re, ptr null, i32 0, i32 2, i32 8)
  %r1_sd    = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %r1_pen   = mul i32 %lam_mv, 3
  %r1_cost  = add i32 %r1_sd, %r1_pen
  %r1_win   = icmp slt i32 %r1_cost, %ro_sd0
  br i1 %r1_win, label %ro_apply_rmv1, label %ro_chk_seg

ro_apply_rmv1:
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %ref_u, ptr %gld_u, ptr %ref_v, ptr %gld_v, i32 %uvs, ptr %pred_y, i32 %bw, ptr %pred_u, ptr %pred_v, i32 %cbw, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %cp_mv0r, i32 %cp_mv0c, i32 %cp_mv1r, i32 %cp_mv1c, i32 1, i32 %rd0_re, i32 %rd1_re, ptr %rmv_grd_e, i32 %iw8_re, i32 2, i32 8)
  br label %mc_pred_ready

ro_chk_seg:
  ; 2. Test COMP_INTER_SEG (DIFFWTD) vs OPFL/RefineMV when non-trivial error & min(bw,bh) >= 8!
  %ro_try_s = and i1 %ro_hi0, %rmv_s0_e
  br i1 %ro_try_s, label %ro_eval_seg, label %mc_pred_ready

ro_eval_seg:
  %ro_sif   = select i1 %cp_use_rmv, i32 2, i32 0
  %ro_r0_16 = shl i32 %cp_mv0r, 1
  %ro_c0_16 = shl i32 %cp_mv0c, 1
  %ro_r1_16 = shl i32 %cp_mv1r, 1
  %ro_c1_16 = shl i32 %cp_mv1c, 1
  call void @avm_v15_mc_prep_16bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_p0e, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %ro_r0_16, i32 %ro_c0_16, i32 %ro_sif)
  call void @avm_v15_mc_prep_16bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %cp_p1e, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %ro_r1_16, i32 %ro_c1_16, i32 %ro_sif)
  call void @avm_v15_w_mask_420_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh, ptr null, i32 %cbw, i32 0)
  %rsg_sd0  = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  call void @avm_v15_w_mask_420_8bit(ptr %cp_ry,  i32 %bw, ptr %cp_p1e, ptr %cp_p0e, i32 %bw, i32 %bh, ptr null, i32 %cbw, i32 1)
  %rsg_sd1  = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry,  i32 %bw, i32 %bh)
  %rsg_1bt0 = icmp slt i32 %rsg_sd1, %rsg_sd0
  %rsg_bsd  = select i1 %rsg_1bt0, i32 %rsg_sd1, i32 %rsg_sd0
  %rsg_sgn  = zext i1 %rsg_1bt0 to i32
  %rsg_pen  = mul i32 %lam_mv, 4
  %rsg_cost = add i32 %rsg_bsd, %rsg_pen
  %rsg_win  = icmp slt i32 %rsg_cost, %ro_sd0
  %rsg_best = select i1 %rsg_win, i32 %rsg_cost, i32 %ro_sd0
  %rwdg_won = call i32 @enc_eval_wedge_rdo(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh, i32 %lam_mv, i32 %rsg_best, ptr %w_idx_p, ptr %w_sgn_p)
  %rwdg_b   = icmp ne i32 %rwdg_won, 0
  br i1 %rwdg_b, label %comp_apply_wedge, label %ro_chk_seg_win
ro_chk_seg_win:
  br i1 %rsg_win, label %comp_apply_seg, label %mc_pred_ready

do_comp_std:
  %cp_is_s5  = icmp eq i32 %cp_best_m, 5
  %cp_is_s6  = icmp eq i32 %cp_best_m, 6
  %cp_is_skm = or i1 %cp_is_s5, %cp_is_s6
  %cp_ifilt  = select i1 %cp_is_skm, i32 2, i32 0
  %cp_r0_16 = shl i32 %cp_mv0r, 1
  %cp_c0_16 = shl i32 %cp_mv0c, 1
  %cp_r1_16 = shl i32 %cp_mv1r, 1
  %cp_c1_16 = shl i32 %cp_mv1c, 1
  %cp_is_3  = icmp eq i32 %cp_best_m, 3
  %cp_mmin  = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %cp_mgt1  = icmp sgt i32 %cp_mmin, 1
  %p_cpw0   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 0
  %p_cpw1   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 1
  %cpw0_v   = load i32, ptr %p_cpw0, align 4
  %cpw1_v   = load i32, ptr %p_cpw1, align 4
  %cpw0_b   = icmp ne i32 %cpw0_v, 0
  %cpw1_b   = icmp ne i32 %cpw1_v, 0
  %cp_gmb   = and i1 %cp_is_3, %cp_mgt1
  %cp_uw0   = and i1 %cp_gmb, %cpw0_b
  %cp_uw1   = and i1 %cp_gmb, %cpw1_b
  call void @enc_prep_comp_16bit(ptr %ictx, i32 0, i1 %cp_uw0, ptr %ref_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_p0e, i32 %bw,  i32 %bh,  i32 %bx,  i32 %by,  i32 %cp_r0_16, i32 %cp_c0_16, i32 %cp_ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 1, i1 %cp_uw1, ptr %gld_y, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_p1e, i32 %bw,  i32 %bh,  i32 %bx,  i32 %by,  i32 %cp_r1_16, i32 %cp_c1_16, i32 %cp_ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 0)
  ; Normative AV2 CWP: SKIP_MODE inherits jstk_cw[drl]; NEARMV_NEARMV (0) & JOINT_NEWMV (7) do 5-weight zero-MC-overhead RDO!
  %cwp_is_nn = icmp eq i32 %cp_best_m, 0
  %cwp_is_jn = icmp eq i32 %cp_best_m, 7
  %cwp_do_rd = or i1 %cwp_is_nn, %cwp_is_jn
  br i1 %cp_is_skm, label %cwp_use_skm, label %cwp_chk_rdo
cwp_use_skm:
  %skm_di   = sub i32 %cp_best_m, 5
  %skm_di64 = zext i32 %skm_di to i64
  %p_skmcw  = getelementptr inbounds [8 x i32], ptr %jstk_cw, i64 0, i64 %skm_di64
  %skm_cwv  = load i32, ptr %p_skmcw, align 4
  call void @avm_v15_wtd_avg_prep_8bit(ptr %pred_y, i32 %bw, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh, i32 %skm_cwv)
  br label %cwp_uv_go
cwp_chk_rdo:
  br i1 %cwp_do_rd, label %cwp_rdo_init, label %cwp_eq8
cwp_eq8:
  call void @avm_v15_avg_prep_8bit(ptr %pred_y, i32 %bw, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh)
  br i1 %rmv_s0_e, label %std_eval_seg, label %cwp_uv_go
cwp_rdo_init:
  %p_rd0_cw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 0
  %p_rd1_cw = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 14, i64 1
  %rd0_cw   = load i32, ptr %p_rd0_cw, align 4
  %rd1_cw   = load i32, ptr %p_rd1_cw, align 4
  %cwp_p0   = icmp sgt i32 %rd0_cw, 0
  %cwp_p1   = icmp sgt i32 %rd1_cw, 0
  %cwp_n0   = icmp slt i32 %rd0_cw, 0
  %cwp_n1   = icmp slt i32 %rd1_cw, 0
  %cwp_pp   = and i1 %cwp_p0, %cwp_p1
  %cwp_nn   = and i1 %cwp_n0, %cwp_n1
  %cwp_ss   = or i1 %cwp_pp, %cwp_nn
  %cwp_base = select i1 %cwp_ss, i32 5, i32 0
  %cwp_lam  = lshr i32 %lam_mv, 1
  br label %cwp_rdo_loop
cwp_rdo_loop:
  %cwi     = phi i32 [ 0, %cwp_rdo_init ], [ %cwin, %cwp_rdo_next ]
  %cw_bc   = phi i32 [ 2147483647, %cwp_rdo_init ], [ %cw_bcn, %cwp_rdo_next ]
  %cw_bn   = phi i32 [ 0, %cwp_rdo_init ], [ %cw_bnn, %cwp_rdo_next ]
  %cw_bw   = phi i32 [ 8, %cwp_rdo_init ], [ %cw_bwn, %cwp_rdo_next ]
  %cw_ti   = add i32 %cwp_base, %cwi
  %cw_ti64 = zext i32 %cw_ti to i64
  %p_ecwt  = getelementptr inbounds [10 x i8], ptr @avm_enc_cwp_wt, i64 0, i64 %cw_ti64
  %ecwt8   = load i8, ptr %p_ecwt, align 1
  %ecwt    = sext i8 %ecwt8 to i32
  %cw_is0  = icmp eq i32 %cwi, 0
  %cw_op0  = and i1 %cw_is0, %opfl_elig_e
  br i1 %cw_op0, label %cwp_rdo_opfl, label %cwp_rdo_wtd
cwp_rdo_opfl:
  call void @avm_v15_opfl_pred_8bit(ptr %ref_y, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr null, ptr null, ptr null, ptr null, i32 %uvs, ptr %cp_ry0, i32 %bw, ptr null, ptr null, i32 0, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %cp_mv0r, i32 %cp_mv0c, i32 %cp_mv1r, i32 %cp_mv1c, i32 0, i32 %rd0_re, i32 %rd1_re, ptr null, i32 0, i32 2, i32 8)
  br label %cwp_rdo_next
cwp_rdo_wtd:
  call void @avm_v15_wtd_avg_prep_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh, i32 %ecwt)
  br label %cwp_rdo_next
cwp_rdo_next:
  %cw_sd   = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %cw_lt4  = icmp slt i32 %cwi, 4
  %cw_ip1  = add i32 %cwi, 1
  %cw_nb0  = select i1 %cw_lt4, i32 %cw_ip1, i32 4
  %cw_nb   = select i1 %cw_is0, i32 0, i32 %cw_nb0
  %cw_pen  = mul i32 %cw_nb, %cwp_lam
  %cw_tot  = add i32 %cw_sd, %cw_pen
  %cw_bt   = icmp slt i32 %cw_tot, %cw_bc
  %cw_bcn  = select i1 %cw_bt, i32 %cw_tot, i32 %cw_bc
  %cw_bnn  = select i1 %cw_bt, i32 %cwi,    i32 %cw_bn
  %cw_bwn  = select i1 %cw_bt, i32 %ecwt,   i32 %cw_bw
  %cwin    = add i32 %cwi, 1
  %cw_more = icmp slt i32 %cwin, 5
  br i1 %cw_more, label %cwp_rdo_loop, label %cwp_rdo_done
cwp_rdo_done:
  %cw_win8 = icmp eq i32 %cw_bwn, 8
  %cw_go_op = and i1 %cw_win8, %opfl_elig_e
  br i1 %cw_go_op, label %do_comp_rmv, label %cwp_rdo_wfin
cwp_rdo_wfin:
  call void @avm_v15_wtd_avg_prep_8bit(ptr %pred_y, i32 %bw, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh, i32 %cw_bwn)
  br i1 %rmv_s0_e, label %std_eval_seg, label %cwp_uv_go

std_eval_seg:
  %st_wt_p  = phi i32 [ 8, %cwp_eq8 ], [ %cw_bwn, %cwp_rdo_wfin ]
  %st_wn_p  = phi i32 [ 0, %cwp_eq8 ], [ %cw_bnn, %cwp_rdo_wfin ]
  %st_base  = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %pred_y, i32 %bw, i32 %bh)
  call void @avm_v15_w_mask_420_8bit(ptr %cp_ry0, i32 %bw, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh, ptr null, i32 %cbw, i32 0)
  %ssg_sd0  = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  call void @avm_v15_w_mask_420_8bit(ptr %cp_ry,  i32 %bw, ptr %cp_p1e, ptr %cp_p0e, i32 %bw, i32 %bh, ptr null, i32 %cbw, i32 1)
  %ssg_sd1  = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry,  i32 %bw, i32 %bh)
  %ssg_1bt0 = icmp slt i32 %ssg_sd1, %ssg_sd0
  %ssg_bsd  = select i1 %ssg_1bt0, i32 %ssg_sd1, i32 %ssg_sd0
  %ssg_sgn  = zext i1 %ssg_1bt0 to i32
  %ssg_pen  = mul i32 %lam_mv, 4
  %ssg_cost = add i32 %ssg_bsd, %ssg_pen
  %ssg_win  = icmp slt i32 %ssg_cost, %st_base
  %ssg_best = select i1 %ssg_win, i32 %ssg_cost, i32 %st_base
  %swdg_won = call i32 @enc_eval_wedge_rdo(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_p0e, ptr %cp_p1e, i32 %bw, i32 %bh, i32 %lam_mv, i32 %ssg_best, ptr %w_idx_p, ptr %w_sgn_p)
  %swdg_b   = icmp ne i32 %swdg_won, 0
  br i1 %swdg_b, label %comp_apply_wedge, label %std_chk_seg_win
std_chk_seg_win:
  br i1 %ssg_win, label %comp_apply_seg, label %cwp_uv_go

comp_apply_wedge:
  %caw_if   = phi i32 [ %ro_sif,  %ro_eval_seg ], [ 0,        %std_eval_seg ]
  %caw_uw0  = phi i1  [ false,    %ro_eval_seg ], [ %cp_uw0,  %std_eval_seg ]
  %caw_uw1  = phi i1  [ false,    %ro_eval_seg ], [ %cp_uw1,  %std_eval_seg ]
  %caw_widx = load i32, ptr %w_idx_p, align 4
  %caw_wsgn = load i32, ptr %w_sgn_p, align 4
  %caw_pk0  = shl i32 %caw_widx, 1
  %caw_pk   = or i32 %caw_pk0, %caw_wsgn
  %caw_sb   = icmp ne i32 %caw_wsgn, 0
  %caw_p0   = select i1 %caw_sb, ptr %cp_p1e, ptr %cp_p0e
  %caw_p1   = select i1 %caw_sb, ptr %cp_p0e, ptr %cp_p1e
  call void @avm_v15_wedge_gen_masks(i32 %caw_widx, i32 %bw, i32 %bh, ptr %cp_ry0, ptr %seg_mk, ptr %wtmvp_e)
  call void @avm_v15_write_wedge_tmvp(ptr %ictx, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %caw_wsgn, ptr %wtmvp_e)
  call void @avm_v15_mask_blend_8bit(ptr %pred_y, i32 %bw, ptr %caw_p0, ptr %caw_p1, i32 %bw, i32 %bh, ptr %cp_ry0)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 0, i1 %caw_uw0, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv0r, i32 %cp_mv0c, i32 %caw_if, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 1, i1 %caw_uw1, ptr %gld_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv1r, i32 %cp_mv1c, i32 %caw_if, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @avm_v15_mask_blend_8bit(ptr %pred_u, i32 %cbw, ptr %caw_p0, ptr %caw_p1, i32 %cbw, i32 %cbh, ptr %seg_mk)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 0, i1 %caw_uw0, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv0r, i32 %cp_mv0c, i32 %caw_if, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 1, i1 %caw_uw1, ptr %gld_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv1r, i32 %cp_mv1c, i32 %caw_if, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @avm_v15_mask_blend_8bit(ptr %pred_v, i32 %cbw, ptr %caw_p0, ptr %caw_p1, i32 %cbw, i32 %cbh, ptr %seg_mk)
  br label %mc_pred_ready

comp_apply_seg:
  %cas_sgn  = phi i32 [ %rsg_sgn, %ro_chk_seg_win ], [ %ssg_sgn, %std_chk_seg_win ]
  %cas_if   = phi i32 [ %ro_sif,  %ro_chk_seg_win ], [ 0,        %std_chk_seg_win ]
  %cas_uw0  = phi i1  [ false,    %ro_chk_seg_win ], [ %cp_uw0,  %std_chk_seg_win ]
  %cas_uw1  = phi i1  [ false,    %ro_chk_seg_win ], [ %cp_uw1,  %std_chk_seg_win ]
  %cas_sb   = icmp ne i32 %cas_sgn, 0
  %cas_p0   = select i1 %cas_sb, ptr %cp_p1e, ptr %cp_p0e
  %cas_p1   = select i1 %cas_sb, ptr %cp_p0e, ptr %cp_p1e
  call void @avm_v15_w_mask_420_8bit(ptr %pred_y, i32 %bw, ptr %cas_p0, ptr %cas_p1, i32 %bw, i32 %bh, ptr %seg_mk, i32 %cbw, i32 %cas_sgn)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 0, i1 %cas_uw0, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv0r, i32 %cp_mv0c, i32 %cas_if, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 1, i1 %cas_uw1, ptr %gld_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv1r, i32 %cp_mv1c, i32 %cas_if, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @avm_v15_mask_blend_8bit(ptr %pred_u, i32 %cbw, ptr %cas_p0, ptr %cas_p1, i32 %cbw, i32 %cbh, ptr %seg_mk)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 0, i1 %cas_uw0, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv0r, i32 %cp_mv0c, i32 %cas_if, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 1, i1 %cas_uw1, ptr %gld_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv1r, i32 %cp_mv1c, i32 %cas_if, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @avm_v15_mask_blend_8bit(ptr %pred_v, i32 %cbw, ptr %cas_p0, ptr %cas_p1, i32 %cbw, i32 %cbh, ptr %seg_mk)
  br label %mc_pred_ready

cwp_uv_go:
  %cp_cwp_wt = phi i32 [ %skm_cwv, %cwp_use_skm ], [ 8, %cwp_eq8 ], [ %cw_bwn, %cwp_rdo_wfin ], [ %st_wt_p, %std_chk_seg_win ]
  %cp_cwp_n  = phi i32 [ 0, %cwp_use_skm ], [ 0, %cwp_eq8 ], [ %cw_bnn, %cwp_rdo_wfin ], [ %st_wn_p, %std_chk_seg_win ]
  call void @enc_prep_comp_16bit(ptr %ictx, i32 0, i1 %cp_uw0, ptr %ref_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv0r,  i32 %cp_mv0c,  i32 %cp_ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 1, i1 %cp_uw1, ptr %gld_u, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv1r,  i32 %cp_mv1c,  i32 %cp_ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @avm_v15_wtd_avg_prep_8bit(ptr %pred_u, i32 %cbw, ptr %cp_p0e, ptr %cp_p1e, i32 %cbw, i32 %cbh, i32 %cp_cwp_wt)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 0, i1 %cp_uw0, ptr %ref_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p0e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv0r,  i32 %cp_mv0c,  i32 %cp_ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @enc_prep_comp_16bit(ptr %ictx, i32 1, i1 %cp_uw1, ptr %gld_v, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %cp_p1e, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %cp_mv1r,  i32 %cp_mv1c,  i32 %cp_ifilt, i32 %mi_col, i32 %mi_row, i32 %bw_mi, i32 %bh_mi, i32 1)
  call void @avm_v15_wtd_avg_prep_8bit(ptr %pred_v, i32 %cbw, ptr %cp_p0e, ptr %cp_p1e, i32 %cbw, i32 %cbh, i32 %cp_cwp_wt)
  br label %mc_pred_ready

run_single_mc:
  %sr_is_gm = icmp eq i32 %mode, 1
  br i1 %sr_is_gm, label %sr_gmv_mc, label %sr_non_gm_mc
sr_gmv_mc:
  call void @enc_pred_single_gmv(ptr %ictx, i32 %ref_frame, ptr %use_ry, ptr %use_ru, ptr %use_rv, i32 %ys, i32 %uvs, i32 %fw, i32 %fh, i32 %uv_w, i32 %uv_h, ptr %pred_y, i32 %bw, ptr %pred_u, ptr %pred_v, i32 %cbw, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %cbx, i32 %cby, i32 %cbw, i32 %cbh, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %mv_r, i32 %mv_c)
  br label %sr_after_uv
sr_non_gm_mc:
  %mv_r16 = shl i32 %mv_r, 1
  %mv_c16 = shl i32 %mv_c, 1
  ; Normative AV2 SWITCHABLE subpel filter RDO (REGULAR=0 / SMOOTH=1 / SHARP=2) for fractional NEARMV/NEWMV!
  %sr_f_or = or i32 %mv_r, %mv_c
  %sr_f_m  = and i32 %sr_f_or, 7
  %sr_fr   = icmp ne i32 %sr_f_m, 0
  call void @avm_v15_mc_8bit(ptr %use_ry, i32 %ys,  i32 %fw,   i32 %fh,   ptr %pred_y, i32 %bw,  i32 %bw,  i32 %bh,  i32 %bx,  i32 %by,  i32 %mv_r16, i32 %mv_c16, i32 0)
  br i1 %sr_fr, label %sr_sw_rdo, label %sr_uv_mc

sr_sw_rdo:
  %sr_sd0  = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %pred_y, i32 %bw, i32 %bh)
  %sr_fpen = lshr i32 %lam_mv, 1
  ; Test SHARP (2)
  call void @avm_v15_mc_8bit(ptr %use_ry, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_ry0, i32 %bw,  i32 %bw,  i32 %bh,  i32 %bx,  i32 %by,  i32 %mv_r16, i32 %mv_c16, i32 2)
  %sr_sd2a = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %sr_sd2  = add i32 %sr_sd2a, %sr_fpen
  %sr_2bt0 = icmp slt i32 %sr_sd2, %sr_sd0
  %sr_bc1  = select i1 %sr_2bt0, i32 %sr_sd2, i32 %sr_sd0
  %sr_bf1  = select i1 %sr_2bt0, i32 2,       i32 0
  ; Test SMOOTH (1)
  call void @avm_v15_mc_8bit(ptr %use_ry, i32 %ys,  i32 %fw,   i32 %fh,   ptr %cp_ry,  i32 %bw,  i32 %bw,  i32 %bh,  i32 %bx,  i32 %by,  i32 %mv_r16, i32 %mv_c16, i32 1)
  %sr_sd1a = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry,  i32 %bw, i32 %bh)
  %sr_sd1  = add i32 %sr_sd1a, %sr_fpen
  %sr_1bt  = icmp slt i32 %sr_sd1, %sr_bc1
  %sr_bf   = select i1 %sr_1bt, i32 1, i32 %sr_bf1
  %sr_cpy  = icmp ne i32 %sr_bf, 0
  br i1 %sr_cpy, label %sr_sw_cpy, label %sr_uv_mc
sr_sw_cpy:
  %sr_is1  = icmp eq i32 %sr_bf, 1
  %sr_src  = select i1 %sr_is1, ptr %cp_ry, ptr %cp_ry0
  %sr_nb   = mul i32 %bw, %bh
  %sr_nb64 = zext i32 %sr_nb to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %pred_y, ptr align 16 %sr_src, i64 %sr_nb64, i1 false)
  br label %sr_uv_mc

sr_uv_mc:
  %sr_ifilt_u = phi i32 [ 0, %sr_non_gm_mc ], [ 0, %sr_sw_rdo ], [ %sr_bf, %sr_sw_cpy ]
  call void @avm_v15_mc_8bit(ptr %use_ru, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pred_u, i32 %cbw, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_r,   i32 %mv_c,   i32 %sr_ifilt_u)
  call void @avm_v15_mc_8bit(ptr %use_rv, i32 %uvs, i32 %uv_w, i32 %uv_h, ptr %pred_v, i32 %cbw, i32 %cbw, i32 %cbh, i32 %cbx, i32 %cby, i32 %mv_r,   i32 %mv_c,   i32 %sr_ifilt_u)
  br label %sr_after_uv
sr_after_uv:
  %sr_ifilt = phi i32 [ 0, %sr_gmv_mc ], [ %sr_ifilt_u, %sr_uv_mc ]
  ; Normative AV2 MM_INTERINTRA RDO (8x8..32x32 in-bounds single-ref blocks with non-trivial error)
  %sii_ar   = mul i32 %bw_mi, %bh_mi
  %sii_ok0  = icmp sgt i32 %sii_ar, 2
  %sii_mx   = call i32 @llvm.smax.i32(i32 %bw, i32 %bh)
  %sii_ok1  = icmp sle i32 %sii_mx, 32
  %sii_ex   = add i32 %bx, %bw
  %sii_ey   = add i32 %by, %bh
  %sii_ok2  = icmp sle i32 %sii_ex, %fw
  %sii_ok3  = icmp sle i32 %sii_ey, %fh
  %sii_ok01 = and i1 %sii_ok0, %sii_ok1
  %sii_ok23 = and i1 %sii_ok2, %sii_ok3
  %sii_try  = and i1 %sii_ok01, %sii_ok23
  br i1 %sii_try, label %sr_ii_chk, label %sr_ii_done

sr_ii_chk:
  %sii_sd0  = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %pred_y, i32 %bw, i32 %bh)
  %sii_px   = mul i32 %bw, %bh
  %sii_hi   = icmp sgt i32 %sii_sd0, %sii_px
  br i1 %sii_hi, label %sr_ii_rdo, label %sr_ii_done

sr_ii_rdo:
  %sii_px64 = zext i32 %sii_px to i64
  %sii_ty0  = shl i32 %r0_i, 2
  %sii_ty0c = shl i32 %r0_i, 1
  %sii_tr0  = icmp sgt i32 %by, %sii_ty0
  %sii_tr1  = icmp slt i32 %sii_ex, %fw
  %sii_tr01 = and i1 %sii_tr0, %sii_tr1
  br i1 %sii_tr01, label %sii_ctr, label %sii_tr_d
sii_ctr:
  %sii_bm64 = and i32 %by, 63
  %sii_bs0  = icmp eq i32 %sii_bm64, 0
  br i1 %sii_bs0, label %sii_tr_d, label %sii_ctr2
sii_ctr2:
  %sii_em64 = and i32 %sii_ex, 63
  %sii_es0  = icmp eq i32 %sii_em64, 0
  br i1 %sii_es0, label %sii_tr_d, label %sii_trm
sii_trm:
  %sii_tmr  = sub i32 %mi_row, 1
  %sii_tmc  = add i32 %mi_col, %bw_mi
  %p_siitr  = call ptr @avm_mi_ptr(ptr %ictx, i32 %sii_tmr, i32 %sii_tmc)
  %siitr_v  = load i32, ptr %p_siitr, align 4
  %siitr_b  = icmp ne i32 %siitr_v, 0
  %siitr_i  = zext i1 %siitr_b to i32
  br label %sii_tr_d
sii_tr_d:
  %sii_ntr  = phi i32 [ 0, %sr_ii_rdo ], [ 1, %sii_ctr ], [ 0, %sii_ctr2 ], [ %siitr_i, %sii_trm ]
  %sii_bl0  = icmp sgt i32 %bx, 0
  %sii_bl1  = icmp slt i32 %sii_ey, %fh
  %sii_bl01 = and i1 %sii_bl0, %sii_bl1
  br i1 %sii_bl01, label %sii_cbl, label %sii_bl_d
sii_cbl:
  %sii_ym64 = and i32 %sii_ey, 63
  %sii_ys0  = icmp eq i32 %sii_ym64, 0
  br i1 %sii_ys0, label %sii_bl_d, label %sii_cbl2
sii_cbl2:
  %sii_xm64 = and i32 %bx, 63
  %sii_xs0  = icmp eq i32 %sii_xm64, 0
  br i1 %sii_xs0, label %sii_bl_d, label %sii_blm
sii_blm:
  %sii_bmr  = add i32 %mi_row, %bh_mi
  %sii_bmc  = sub i32 %mi_col, 1
  %p_siibl  = call ptr @avm_mi_ptr(ptr %ictx, i32 %sii_bmr, i32 %sii_bmc)
  %siibl_v  = load i32, ptr %p_siibl, align 4
  %siibl_b  = icmp ne i32 %siibl_v, 0
  %siibl_i  = zext i1 %siibl_b to i32
  br label %sii_bl_d
sii_bl_d:
  %sii_nbl  = phi i32 [ 0, %sii_tr_d ], [ 0, %sii_cbl ], [ 1, %sii_cbl2 ], [ %siibl_i, %sii_blm ]
  %sii_pen  = mul i32 %lam_mv, 5
  br label %sii_lp

sii_lp:
  %sii_m    = phi i32 [ 0, %sii_bl_d ], [ %sii_mn, %sii_lp ]
  %sii_bc   = phi i32 [ %sii_sd0, %sii_bl_d ], [ %sii_bcn, %sii_lp ]
  %sii_bm   = phi i32 [ -1, %sii_bl_d ], [ %sii_bmn, %sii_lp ]
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %cp_ry0, ptr align 16 %pred_y, i64 %sii_px64, i1 false)
  call void @avm_v15_iiblend_8bit(ptr %cp_ry0, i32 %bw, ptr %cy, i32 %ys, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 0, i32 %sii_ty0, i32 %fw, i32 %fh, i32 %sii_ntr, i32 %sii_nbl, i32 %sii_m, i32 0, ptr null)
  %sii_sdm  = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %sii_cm   = add i32 %sii_sdm, %sii_pen
  %sii_bt   = icmp slt i32 %sii_cm, %sii_bc
  %sii_bcn  = select i1 %sii_bt, i32 %sii_cm, i32 %sii_bc
  %sii_bmn  = select i1 %sii_bt, i32 %sii_m,  i32 %sii_bm
  %sii_mn   = add nuw nsw i32 %sii_m, 1
  %sii_mc   = icmp slt i32 %sii_mn, 4
  br i1 %sii_mc, label %sii_lp, label %sii_pick

sii_pick:
  %sii_won  = icmp sge i32 %sii_bmn, 0
  br i1 %sii_won, label %sii_apply, label %sr_ii_done

sii_apply:
  call void @avm_v15_iiblend_8bit(ptr %pred_y, i32 %bw,  ptr %cy, i32 %ys,  i32 %bx,  i32 %by,  i32 %bw,  i32 %bh,  i32 0, i32 %sii_ty0,  i32 %fw,   i32 %fh,   i32 %sii_ntr, i32 %sii_nbl, i32 %sii_bmn, i32 0, ptr null)
  call void @avm_v15_iiblend_8bit(ptr %pred_u, i32 %cbw, ptr %cu, i32 %uvs, i32 %cbx, i32 %cby, i32 %cbw, i32 %cbh, i32 0, i32 %sii_ty0c, i32 %uv_w, i32 %uv_h, i32 %sii_ntr, i32 %sii_nbl, i32 %sii_bmn, i32 0, ptr null)
  call void @avm_v15_iiblend_8bit(ptr %pred_v, i32 %cbw, ptr %cv, i32 %uvs, i32 %cbx, i32 %cby, i32 %cbw, i32 %cbh, i32 0, i32 %sii_ty0c, i32 %uv_w, i32 %uv_h, i32 %sii_ntr, i32 %sii_nbl, i32 %sii_bmn, i32 0, ptr null)
  br label %sr_ii_done

sr_ii_done:
  %sr_ii_fin = phi i32 [ -1, %sr_after_uv ], [ -1, %sr_ii_chk ], [ -1, %sii_pick ], [ %sii_bmn, %sii_apply ]
  br label %mc_pred_ready

mc_pred_ready:
  %use_comp  = phi i1  [ true, %cwp_uv_go ], [ true, %ro_apply_rmv1 ], [ true, %ro_chk_seg ], [ true, %ro_chk_seg_win ], [ true, %comp_apply_seg ], [ true, %comp_apply_wedge ], [ false, %sr_ii_done ]
  %cm_fin    = phi i32 [ %cp_best_m, %cwp_uv_go ], [ %cp_ro_m, %ro_apply_rmv1 ], [ %cp_ro_m, %ro_chk_seg ], [ %cp_ro_m, %ro_chk_seg_win ], [ %cp_best_m, %comp_apply_seg ], [ %cp_best_m, %comp_apply_wedge ], [ 3, %sr_ii_done ]
  %cm_mv0r_f = phi i32 [ %cp_mv0r, %cwp_uv_go ], [ %cp_mv0r, %ro_apply_rmv1 ], [ %cp_mv0r, %ro_chk_seg ], [ %cp_mv0r, %ro_chk_seg_win ], [ %cp_mv0r, %comp_apply_seg ], [ %cp_mv0r, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_mv0c_f = phi i32 [ %cp_mv0c, %cwp_uv_go ], [ %cp_mv0c, %ro_apply_rmv1 ], [ %cp_mv0c, %ro_chk_seg ], [ %cp_mv0c, %ro_chk_seg_win ], [ %cp_mv0c, %comp_apply_seg ], [ %cp_mv0c, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_mv1r_f = phi i32 [ %cp_mv1r, %cwp_uv_go ], [ %cp_mv1r, %ro_apply_rmv1 ], [ %cp_mv1r, %ro_chk_seg ], [ %cp_mv1r, %ro_chk_seg_win ], [ %cp_mv1r, %comp_apply_seg ], [ %cp_mv1r, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_mv1c_f = phi i32 [ %cp_mv1c, %cwp_uv_go ], [ %cp_mv1c, %ro_apply_rmv1 ], [ %cp_mv1c, %ro_chk_seg ], [ %cp_mv1c, %ro_chk_seg_win ], [ %cp_mv1c, %comp_apply_seg ], [ %cp_mv1c, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_jdr0_f = phi i32 [ %cp_jdr0, %cwp_uv_go ], [ %cp_jdr0, %ro_apply_rmv1 ], [ %cp_jdr0, %ro_chk_seg ], [ %cp_jdr0, %ro_chk_seg_win ], [ %cp_jdr0, %comp_apply_seg ], [ %cp_jdr0, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_jdc0_f = phi i32 [ %cp_jdc0, %cwp_uv_go ], [ %cp_jdc0, %ro_apply_rmv1 ], [ %cp_jdc0, %ro_chk_seg ], [ %cp_jdc0, %ro_chk_seg_win ], [ %cp_jdc0, %comp_apply_seg ], [ %cp_jdc0, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_jdr1_f = phi i32 [ %cp_jdr1, %cwp_uv_go ], [ %cp_jdr1, %ro_apply_rmv1 ], [ %cp_jdr1, %ro_chk_seg ], [ %cp_jdr1, %ro_chk_seg_win ], [ %cp_jdr1, %comp_apply_seg ], [ %cp_jdr1, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_jdc1_f = phi i32 [ %cp_jdc1, %cwp_uv_go ], [ %cp_jdc1, %ro_apply_rmv1 ], [ %cp_jdc1, %ro_chk_seg ], [ %cp_jdc1, %ro_chk_seg_win ], [ %cp_jdc1, %comp_apply_seg ], [ %cp_jdc1, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_cwp_wt = phi i32 [ %cp_cwp_wt, %cwp_uv_go ], [ 8, %ro_apply_rmv1 ], [ 8, %ro_chk_seg ], [ 8, %ro_chk_seg_win ], [ 8, %comp_apply_seg ], [ 8, %comp_apply_wedge ], [ 8, %sr_ii_done ]
  %cm_cwp_n  = phi i32 [ %cp_cwp_n,  %cwp_uv_go ], [ 0, %ro_apply_rmv1 ], [ 0, %ro_chk_seg ], [ 0, %ro_chk_seg_win ], [ 0, %comp_apply_seg ], [ 0, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_rmv_el = phi i1  [ %rmv_elig_e, %cwp_uv_go ], [ %rmv_elig_e, %ro_apply_rmv1 ], [ %rmv_elig_e, %ro_chk_seg ], [ %rmv_elig_e, %ro_chk_seg_win ], [ %rmv_elig_e, %comp_apply_seg ], [ %rmv_elig_e, %comp_apply_wedge ], [ false, %sr_ii_done ]
  %cm_used_ro = phi i1 [ false, %cwp_uv_go ], [ true, %ro_apply_rmv1 ], [ true, %ro_chk_seg ], [ true, %ro_chk_seg_win ], [ false, %comp_apply_seg ], [ false, %comp_apply_wedge ], [ false, %sr_ii_done ]
  %cm_imp_rmv = phi i1 [ %cp_use_rmv, %cwp_uv_go ], [ %cp_use_rmv, %ro_apply_rmv1 ], [ %cp_use_rmv, %ro_chk_seg ], [ %cp_use_rmv, %ro_chk_seg_win ], [ %cp_use_rmv, %comp_apply_seg ], [ %cp_use_rmv, %comp_apply_wedge ], [ false, %sr_ii_done ]
  %cm_rmv_exp = phi i32 [ 0, %cwp_uv_go ], [ 1, %ro_apply_rmv1 ], [ 0, %ro_chk_seg ], [ 0, %ro_chk_seg_win ], [ 0, %comp_apply_seg ], [ 0, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_ct_f    = phi i32 [ 0, %cwp_uv_go ], [ 0, %ro_apply_rmv1 ], [ 0, %ro_chk_seg ], [ 0, %ro_chk_seg_win ], [ 1, %comp_apply_seg ], [ 2, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %cm_ms_f    = phi i32 [ 0, %cwp_uv_go ], [ 0, %ro_apply_rmv1 ], [ 0, %ro_chk_seg ], [ 0, %ro_chk_seg_win ], [ %cas_sgn, %comp_apply_seg ], [ %caw_pk, %comp_apply_wedge ], [ 0, %sr_ii_done ]
  %blk_if_fin = phi i32 [ %cp_ifilt, %cwp_uv_go ], [ 2, %ro_apply_rmv1 ], [ 2, %ro_chk_seg ], [ 2, %ro_chk_seg_win ], [ %cas_if, %comp_apply_seg ], [ %caw_if, %comp_apply_wedge ], [ %sr_ifilt, %sr_ii_done ]
  %blk_ii_fin = phi i32 [ -1, %cwp_uv_go ], [ -1, %ro_apply_rmv1 ], [ -1, %ro_chk_seg ], [ -1, %ro_chk_seg_win ], [ -1, %comp_apply_seg ], [ -1, %comp_apply_wedge ], [ %sr_ii_fin, %sr_ii_done ]

  ; Normative Intra-in-Inter check (8x8 / 16x16 / 32x32 square in-bounds blocks with high inter error)
  %ia_not_r  = xor i1 %is_rect_l, true
  %ia_ge1    = icmp sge i32 %bsl, 1
  %ia_le3    = icmp sle i32 %bsl, 3
  %ia_ex     = add i32 %bx, %bw
  %ia_ey     = add i32 %by, %bh
  %ia_inx    = icmp sle i32 %ia_ex, %fw
  %ia_iny    = icmp sle i32 %ia_ey, %fh
  %ia_ok0    = and i1 %ia_not_r, %ia_ge1
  %ia_ok1    = and i1 %ia_le3, %ia_inx
  %ia_ok2    = and i1 %ia_ok0, %ia_ok1
  %ia_ok     = and i1 %ia_ok2, %ia_iny
  br i1 %ia_ok, label %chk_intra_inter, label %do_inter_fdct

chk_intra_inter:
  %ii_sd     = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %pred_y, i32 %bw, i32 %bh)
  %ii_area   = mul i32 %bw, %bh
  %ii_thr    = mul i32 %ii_area, 3
  %ii_high   = icmp sgt i32 %ii_sd, %ii_thr
  br i1 %ii_high, label %eval_intra_cand, label %do_inter_fdct

eval_intra_cand:
  call void @avm_v15_eval_intra_pred_sq(ptr %core, ptr %y_src, i32 %mi_row, i32 %mi_col, i32 %bsl, ptr %cp_ry0)
  %ia_sd     = call i32 @enc_satd_rect_buf(ptr %y_src, i32 %ys, i32 %bx, i32 %by, ptr %cp_ry0, i32 %bw, i32 %bh)
  %ia_pen    = shl i32 %lam_mv, 2
  %ia_cost   = add i32 %ia_sd, %ia_pen
  %pick_ia   = icmp slt i32 %ia_cost, %ii_sd
  br i1 %pick_ia, label %emit_intra_blk, label %do_inter_fdct

emit_intra_blk:
  br i1 %has_cp_e, label %ia_wr_skm0, label %ia_wr_ii0
ia_wr_skm0:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_smc_e, i32 2, i32 %upd)
  br label %ia_wr_ii0
ia_wr_ii0:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_iic, i32 2, i32 %upd)
  call void @enc_intra_leaf(ptr %core, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, i32 %mi_row, i32 %mi_col, i32 %bsl)
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 252, i32 0, i32 0)
  ret void

do_inter_fdct:
  ; 4. Forward Transform (with 9-way ADST/FlipADST RDO on 8x8/16x16!) + Quantize Y, U, V!
  %p_hv_st = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 67
  store i32 0, ptr %p_hv_st, align 4
  %qstep_blk = call i32 @avm_v15_enc_preview_qstep(ptr %core, i32 %mi_row, i32 %mi_col)
  %qstep_uv  = call i32 @avm_v15_enc_preview_qstep_uv(ptr %core, i32 %mi_row, i32 %mi_col)
  %sw_q = call i32 @llvm.smin.i32(i32 %bw, i32 32)
  %sh_q = call i32 @llvm.smin.i32(i32 %bh, i32 32)
  %yn2  = mul i32 %sw_q, %sh_q
  %csw_q = call i32 @llvm.smin.i32(i32 %cbw, i32 32)
  %csh_q = call i32 @llvm.smin.i32(i32 %cbh, i32 32)
  %uvn2 = mul i32 %csw_q, %csh_q
  br i1 %is_rect_l, label %fdct_rect, label %fdct_sq
fdct_rect:
  call void @enc_fwd_dct_quant_wh(ptr %pys, i32 %ys,  ptr %pred_y, i32 %bw,  i32 %bw_sh,   i32 %bh_sh,   i32 %qstep_blk, ptr %qy)
  br i1 %c_is_rect, label %fdct_uv_rect, label %fdct_uv_sq
fdct_uv_rect:
  %c_bw_chr = or i32 %c_bw_sh, 256
  call void @enc_fwd_dct_quant_wh(ptr %pus, i32 %uvs, ptr %pred_u, i32 %cbw, i32 %c_bw_chr, i32 %c_bh_sh, i32 %qstep_uv,  ptr %qu)
  call void @enc_fwd_dct_quant_wh(ptr %pvs, i32 %uvs, ptr %pred_v, i32 %cbw, i32 %c_bw_chr, i32 %c_bh_sh, i32 %qstep_uv,  ptr %qv)
  br label %fdct_done
fdct_uv_sq:
  call void @enc_fwd_dct_quant_ex(ptr %pus, i32 %uvs, ptr %pred_u, i32 %cbw, i32 %c_bw_sh, i32 %qstep_uv,  ptr %qu, i32 2)
  call void @enc_fwd_dct_quant_ex(ptr %pvs, i32 %uvs, ptr %pred_v, i32 %cbw, i32 %c_bw_sh, i32 %qstep_uv,  ptr %qv, i32 2)
  br label %fdct_done
fdct_sq:
  %sq_b1 = icmp eq i32 %bw_sh, 1
  %sq_b2 = icmp eq i32 %bw_sh, 2
  %sq_tx_rdo = or i1 %sq_b1, %sq_b2
  br i1 %sq_tx_rdo, label %fdct_sq_adst, label %fdct_sq_dct
fdct_sq_adst:
  %win_hv_y = call i32 @enc_inter_tx_rdo_sq(ptr %pys, i32 %ys, ptr %pred_y, i32 %bw_sh, i32 %qstep_blk, ptr %qy)
  store i32 %win_hv_y, ptr %p_hv_st, align 4
  br label %fdct_sq_uv
fdct_sq_dct:
  call void @enc_fwd_dct_quant_ex(ptr %pys, i32 %ys,  ptr %pred_y, i32 %bw,  i32 %bw_sh,   i32 %qstep_blk, ptr %qy, i32 1)
  br label %fdct_sq_uv
fdct_sq_uv:
  call void @enc_fwd_dct_quant_ex(ptr %pus, i32 %uvs, ptr %pred_u, i32 %cbw, i32 %c_bw_sh, i32 %qstep_uv,  ptr %qu, i32 2)
  call void @enc_fwd_dct_quant_ex(ptr %pvs, i32 %uvs, ptr %pred_v, i32 %cbw, i32 %c_bw_sh, i32 %qstep_uv,  ptr %qv, i32 2)
  br label %fdct_done
fdct_done:
  %zy = call i32 @enc_rd_skip_y(ptr %qy, i32 %yn2, i32 %qstep_blk)
  %zu = call i32 @enc_is_all_zero(ptr %qu, i32 %uvn2)
  %zv = call i32 @enc_is_all_zero(ptr %qv, i32 %uvn2)
  %zyu = and i32 %zy, %zu
  %skip_txfm = and i32 %zyu, %zv
  ; Spec: skip writing delta_q when root SB (bsl == 4) has skip_txfm != 0!
  %dq_is_r64 = icmp eq i32 %bsl, 4
  %dq_is_sk  = icmp ne i32 %skip_txfm, 0
  %dq_skip_r = and i1 %dq_is_r64, %dq_is_sk

  ; 5. Encode SKIP_MODE (cm_fin >= 5 -> already MC'd with SHARP filter, works for BOTH skip_txfm=0 and 1!)
  ;    else skip_mode=0 (if ref_mode==1) + is_inter=1 + skip_txfm + is_comp + single_ref/comp_mode
  %skm_is5    = icmp eq i32 %cm_fin, 5
  %skm_is6    = icmp eq i32 %cm_fin, 6
  %skm_picked = or i1 %skm_is5, %skm_is6
  %skm_go     = and i1 %use_comp, %skm_picked
  br i1 %skm_go, label %reg_emit_skm, label %reg_no_skm

reg_emit_skm:
  %skm_drl_e = sub i32 %cm_fin, 5
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 1, ptr %p_smc_e, i32 2, i32 %upd)
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %skip_txfm, ptr %p_skc3, i32 2, i32 %upd)
  br i1 %dq_skip_r, label %reg_skm_drl, label %reg_skm_dq
reg_skm_dq:
  call void @avm_v15_enc_write_delta_q(ptr %core, ptr %e, i32 %mi_row, i32 %mi_col)
  br label %reg_skm_drl
reg_skm_drl:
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
  br i1 %dq_skip_r, label %reg_after_dq, label %reg_do_dq
reg_do_dq:
  call void @avm_v15_enc_write_delta_q(ptr %core, ptr %e, i32 %mi_row, i32 %mi_col)
  br label %reg_after_dq
reg_after_dq:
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
  %cr_rc = call i32 @avm_calc_compref_ctx(ptr %ictx, i1 %has_a, i32 %afl, i32 1, i1 %has_l, i32 %lfl, i32 1, i1 %ok_lb, i32 %flb, i32 1, i1 %ok_ar, i32 %far, i32 1, i32 0, i32 1)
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
  %cm_is_jn_e = icmp eq i32 %cm_fin, 7
  %jr_sym = zext i1 %cm_is_jn_e to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %jr_sym, ptr %p_jr, i32 2, i32 %upd)
  br i1 %cm_is_jn_e, label %reg_wr_comp_jnmv, label %reg_wr_comp_cm5
reg_wr_comp_jnmv:
  %p_ejmsc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 77, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_ejmsc, i32 5, i32 %upd)
  %jdo1 = mul i32 %cr_rc, 6
  %jdo64 = zext i32 %jdo1 to i64
  %p_jdc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %jdo64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_jdc, i32 2, i32 %upd)
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %cm_jdr0_f, i32 %cm_jdc0_f)
  br i1 %cm_rmv_el, label %reg_wr_jn_rmv0, label %reg_wr_jn_cwp
reg_wr_jn_rmv0:
  %p_ermv3 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 18
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cm_rmv_exp, ptr %p_ermv3, i32 2, i32 %upd)
  %jn_is_r1 = icmp ne i32 %cm_rmv_exp, 0
  br i1 %jn_is_r1, label %copy_pred, label %reg_wr_jn_cwp
reg_wr_jn_cwp:
  call void @enc_write_comp_mask(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %bw_mi, i32 %bh_mi, i32 %cm_ct_f, i32 %cm_ms_f)
  %jn_ct0 = icmp eq i32 %cm_ct_f, 0
  br i1 %jn_ct0, label %reg_wr_jn_cwp_do, label %copy_pred
reg_wr_jn_cwp_do:
  call void @enc_write_cwp_idx(ptr %ictx, ptr %e, i32 %upd, i32 %cm_cwp_n)
  br label %copy_pred
reg_wr_comp_cm5:
  %cmr_o = mul i32 %cr_rc, 9
  %cmr_o64 = zext i32 %cmr_o to i64
  %p_cmr = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 54, i64 %cmr_o64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cm_fin, ptr %p_cmr, i32 5, i32 %upd)
  %cm_is_gm_e = icmp eq i32 %cm_fin, 3
  br i1 %cm_is_gm_e, label %reg_wr_gm_msk, label %reg_wr_comp_drl
reg_wr_gm_msk:
  call void @enc_write_comp_mask(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %bw_mi, i32 %bh_mi, i32 %cm_ct_f, i32 %cm_ms_f)
  br label %copy_pred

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
  br i1 %cm_is_nw_e, label %reg_wr_comp_mvd1, label %reg_wr_comp_nn_cwp
reg_wr_comp_nn_cwp:
  call void @enc_write_comp_mask(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %bw_mi, i32 %bh_mi, i32 %cm_ct_f, i32 %cm_ms_f)
  %nn_ct0  = icmp eq i32 %cm_ct_f, 0
  %nn_nrmv = xor i1 %cm_rmv_el, true
  %nn_wcwp = and i1 %nn_ct0, %nn_nrmv
  br i1 %nn_wcwp, label %reg_wr_nn_cwp_do, label %copy_pred
reg_wr_nn_cwp_do:
  call void @enc_write_cwp_idx(ptr %ictx, ptr %e, i32 %upd, i32 %cm_cwp_n)
  br label %copy_pred
reg_wr_comp_mvd1:
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %dr_gf, i32 %dc_gf)
  br i1 %cm_rmv_el, label %reg_wr_nw_rmv0, label %reg_wr_nw_msk
reg_wr_nw_rmv0:
  %p_ermv0 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cm_rmv_exp, ptr %p_ermv0, i32 2, i32 %upd)
  %nw_is_r1 = icmp ne i32 %cm_rmv_exp, 0
  br i1 %nw_is_r1, label %copy_pred, label %reg_wr_nw_msk
reg_wr_nw_msk:
  call void @enc_write_comp_mask(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %bw_mi, i32 %bh_mi, i32 %cm_ct_f, i32 %cm_ms_f)
  br label %copy_pred
reg_wr_comp_jnt_mvd:
  %cm_is_wn_e = icmp eq i32 %cm_fin, 2
  br i1 %cm_is_wn_e, label %reg_wr_comp_wn, label %reg_wr_comp_ww
reg_wr_comp_wn:
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %cm_jdr0_f, i32 %cm_jdc0_f)
  br i1 %cm_rmv_el, label %reg_wr_wn_rmv0, label %reg_wr_wn_msk
reg_wr_wn_rmv0:
  %p_ermv1 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 6
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cm_rmv_exp, ptr %p_ermv1, i32 2, i32 %upd)
  %wn_is_r1 = icmp ne i32 %cm_rmv_exp, 0
  br i1 %wn_is_r1, label %copy_pred, label %reg_wr_wn_msk
reg_wr_wn_msk:
  call void @enc_write_comp_mask(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %bw_mi, i32 %bh_mi, i32 %cm_ct_f, i32 %cm_ms_f)
  br label %copy_pred
reg_wr_comp_ww:
  call void @avm_v15_write_shell_mvd_mag(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %cm_jdr0_f, i32 %cm_jdc0_f)
  call void @avm_v15_write_shell_mvd_mag(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %cm_jdr1_f, i32 %cm_jdc1_f)
  call void @avm_v15_write_shell_mvd_signs(ptr %e, i32 5, i32 %cm_jdr0_f, i32 %cm_jdc0_f)
  call void @avm_v15_write_shell_mvd_signs(ptr %e, i32 5, i32 %cm_jdr1_f, i32 %cm_jdc1_f)
  br i1 %cm_rmv_el, label %reg_wr_ww_rmv0, label %reg_wr_ww_msk
reg_wr_ww_rmv0:
  %p_ermv2 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 12
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %cm_rmv_exp, ptr %p_ermv2, i32 2, i32 %upd)
  %ww_is_r1 = icmp ne i32 %cm_rmv_exp, 0
  br i1 %ww_is_r1, label %copy_pred, label %reg_wr_ww_msk
reg_wr_ww_msk:
  call void @enc_write_comp_mask(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %bw_mi, i32 %bh_mi, i32 %cm_ct_f, i32 %cm_ms_f)
  br label %copy_pred

reg_chk_sr:
  call void @enc_write_single_ref(ptr %ictx, ptr %e, i32 %upd, i1 %has_n0, i32 %n0_fl, i1 %has_n1, i32 %n1_fl, i32 %ref_frame)
  br label %reg_wr_mode
reg_wr_mode:
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %mode, ptr %p_imc, i32 3, i32 %upd)
  ; Normative AV2 MM_INTERINTRA syntax (BEFORE drl/mvd, when bw4*bh4 > 2 && max(bw4,bh4) <= 16)
  %wii_ar   = mul i32 %bw_mi, %bh_mi
  %wii_ok   = icmp sgt i32 %wii_ar, 2
  br i1 %wii_ok, label %reg_wr_ii, label %reg_after_ii
reg_wr_ii:
  %wii_msh  = call i32 @llvm.smin.i32(i32 %bw_sh, i32 %bh_sh)
  %wii_sg   = call i32 @llvm.smin.i32(i32 %wii_msh, i32 3)
  %wii_co   = mul i32 %wii_sg, 6
  %wii_co64 = zext i32 %wii_co to i64
  %p_wiic   = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 %wii_co64
  %wii_on   = icmp sge i32 %blk_ii_fin, 0
  %wii_sym  = zext i1 %wii_on to i32
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %wii_sym, ptr %p_wiic, i32 2, i32 %upd)
  br i1 %wii_on, label %reg_wr_iim, label %reg_after_ii
reg_wr_iim:
  %wiim_co  = shl i32 %wii_sg, 3
  %wiim_64  = zext i32 %wiim_co to i64
  %p_wiimc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 84, i64 %wiim_64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %blk_ii_fin, ptr %p_wiimc, i32 4, i32 %upd)
  %wii_min4 = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %wii_hw   = icmp sgt i32 %wii_min4, 1
  br i1 %wii_hw, label %reg_wr_iiw, label %reg_after_ii
reg_wr_iiw:
  %p_wiiwc  = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 85, i64 0
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 0, ptr %p_wiiwc, i32 2, i32 %upd)
  br label %reg_after_ii
reg_after_ii:

  ; 7. Encode DRL (drl_idx = 0) + Shell MVD if NEWMV
  %is_gm_b = icmp eq i32 %mode, 1
  br i1 %is_gm_b, label %copy_pred, label %wr_drl

wr_drl:
  %do1 = mul i32 %mode_ctx, 6
  %do64 = zext i32 %do1 to i64
  %p_dc = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 4, i64 %do64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %drl_use, ptr %p_dc, i32 2, i32 %upd)
  %is_new_b = icmp eq i32 %mode, 2
  br i1 %is_new_b, label %wr_mvd, label %copy_pred

wr_mvd:
  call void @avm_v15_write_shell_mvd(ptr %ictx, ptr %e, i32 5, i32 %upd, i32 %dr_use, i32 %dc_use)
  br label %copy_pred

copy_pred:
  %used_skm = phi i1 [ true, %reg_skm_drl ], [ false, %reg_wr_jn_rmv0 ], [ false, %reg_wr_jn_cwp ], [ false, %reg_wr_jn_cwp_do ], [ false, %reg_wr_gm_msk ], [ false, %reg_wr_comp_nn_cwp ], [ false, %reg_wr_nn_cwp_do ], [ false, %reg_wr_nw_rmv0 ], [ false, %reg_wr_nw_msk ], [ false, %reg_wr_wn_rmv0 ], [ false, %reg_wr_wn_msk ], [ false, %reg_wr_ww_rmv0 ], [ false, %reg_wr_ww_msk ], [ false, %reg_after_ii ], [ false, %wr_drl ], [ false, %wr_mvd ]
  ; Encode SWITCHABLE subpel filter when has_subpel_filter == 1 (exact dav2d decode.c:3485-3506!)
  %if_min_mi = call i32 @llvm.smin.i32(i32 %bw_mi, i32 %bh_mi)
  %if_is_m1  = icmp eq i32 %if_min_mi, 1
  %if_no_skm = xor i1 %used_skm, true
  %if_has_ro = or i1 %cm_used_ro, %cm_imp_rmv
  %if_no_ro  = xor i1 %if_has_ro, true
  %if_cm_ngm = icmp ne i32 %cm_fin, 3
  %if_cm_ok0 = or i1 %if_cm_ngm, %if_is_m1
  %if_cm_ok1 = and i1 %if_no_skm, %if_no_ro
  %if_cm_ok  = and i1 %if_cm_ok1, %if_cm_ok0
  %if_sr_ngm = icmp ne i32 %mode, 1
  %if_sr_ok  = or i1 %if_sr_ngm, %if_is_m1
  %if_wr_go  = select i1 %use_comp, i1 %if_cm_ok, i1 %if_sr_ok
  br i1 %if_wr_go, label %wr_blk_ifilt, label %cpy_y
wr_blk_ifilt:
  %if_rf_w   = select i1 %use_comp, i32 0, i32 %ref_frame
  %if_ctx_w  = call i32 @avm_calc_filter_ctx(ptr %ictx, i32 %mi_row, i1 %has_a, i32 %afl, i32 1, i1 %has_l, i32 %lfl, i32 1, i1 %ok_lb, i32 %flb, i32 1, i1 %ok_ar, i32 %far, i32 1, i32 %if_rf_w, i1 %use_comp)
  %if_wo     = mul i32 %if_ctx_w, 7
  %if_w64    = zext i32 %if_wo to i64
  %p_eswc    = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 5, i64 %if_w64
  call void @avm_v15_msac_enc_symbol(ptr %e, i32 %blk_if_fin, ptr %p_eswc, i32 3, i32 %upd)
  br label %cpy_y
cpy_y:
  %yj = phi i32 [ 0, %copy_pred ], [ 0, %wr_blk_ifilt ], [ %yjn, %cpy_y ]
  %yj64 = zext i32 %yj to i64
  %yd_r = mul i64 %yj64, %ys64
  %yd_p = getelementptr inbounds i8, ptr %pyd, i64 %yd_r
  %ys_r = mul i32 %yj, %bw
  %ys_r64 = zext i32 %ys_r to i64
  %ys_p = getelementptr inbounds [4096 x i8], ptr %pred_y, i64 0, i64 %ys_r64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %yd_p, ptr align 1 %ys_p, i64 %bw64, i1 false)
  %yjn = add i32 %yj, 1
  %yc_y = icmp slt i32 %yjn, %bh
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
  %us_p = getelementptr inbounds [1024 x i8], ptr %pred_u, i64 0, i64 %us_r64
  %vs_p = getelementptr inbounds [1024 x i8], ptr %pred_v, i64 0, i64 %us_r64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ud_p, ptr align 1 %us_p, i64 %cbw64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %vd_p, ptr align 1 %vs_p, i64 %cbw64, i1 false)
  %ujn = add i32 %uj, 1
  %uc_uv = icmp slt i32 %ujn, %cbh
  br i1 %uc_uv, label %cpy_uv, label %txb_chk

txb_chk:
  %cr = lshr i32 %mi_row, 1
  %cc = lshr i32 %mi_col, 1
  %is_sk = icmp ne i32 %skip_txfm, 0
  br i1 %is_sk, label %do_skip, label %do_txb

do_skip:
  call void @avm_v15_clear_txb_ent_wh(ptr %core, i32 0, i32 %mi_row, i32 %mi_col, i32 %bw_sh, i32 %bh_sh)
  call void @avm_v15_clear_txb_ent_wh(ptr %core, i32 1, i32 %cr, i32 %cc, i32 %c_bw_sh, i32 %c_bh_sh)
  call void @avm_v15_clear_txb_ent_wh(ptr %core, i32 2, i32 %cr, i32 %cc, i32 %c_bw_sh, i32 %c_bh_sh)
  br label %fin_mi

do_txb:
  %ecpk_0 = shl i32 %c_bw_sh, 4
  %ecpk_1 = or i32 %ecpk_0, %c_bh_sh
  %ecpk_r = or i32 %ecpk_1, 256
  %ectx_i = select i1 %c_is_rect, i32 %ecpk_r, i32 %c_bw_sh
  %p_itx = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 0
  ; Normative AV2 TX_MODE_SELECT RDO on coded in-bounds inter blocks with non-zero Luma!
  %tp_y_nz  = icmp eq i32 %zy, 0
  %tp_x_end = add i32 %bx, %bw
  %tp_y_end = add i32 %by, %bh
  %tp_x_in  = icmp sle i32 %tp_x_end, %fw
  %tp_y_in  = icmp sle i32 %tp_y_end, %fh
  %tp_inb   = and i1 %tp_x_in, %tp_y_in
  %tp_max_s = call i32 @llvm.smax.i32(i32 %bw_sh, i32 %bh_sh)
  %tp_sz_ok = icmp sge i32 %tp_max_s, 3
  %tp_eval0 = and i1 %tp_y_nz, %tp_inb
  %tp_eval  = and i1 %tp_eval0, %tp_sz_ok
  br i1 %tp_eval, label %pick_txp, label %wr_txp
pick_txp:
  %hv_none_e = load i32, ptr %p_hv_st, align 4
  %txp_best  = call i32 @enc_pick_tx_part(ptr %pys, i32 %ys, ptr %pred_y, i32 %bw, i32 %bh, i32 %bw_sh, i32 %bh_sh, i32 %qstep_blk, ptr %cp_ry, ptr %qy, i32 %hv_none_e)
  br label %wr_txp
wr_txp:
  %tx_part_e = phi i32 [ 0, %do_txb ], [ %txp_best, %pick_txp ]
  call void @avm_v15_write_tx_part(ptr %core, ptr %e, i32 %bw_sh, i32 %bh_sh, i32 1, i32 %tx_part_e)
  %has_sub_e = icmp ne i32 %tx_part_e, 0
  br i1 %has_sub_e, label %enc_sub_txb, label %enc_full_txb

enc_sub_txb:
  store i32 0, ptr %p_hv_st, align 4
  %etp_1   = icmp eq i32 %tx_part_e, 1
  %etp_2   = icmp eq i32 %tx_part_e, 2
  %etp_3   = icmp eq i32 %tx_part_e, 3
  %etv_b   = or i1 %etp_1, %etp_3
  %eth_b   = or i1 %etp_1, %etp_2
  %etv_sh  = zext i1 %etv_b to i32
  %eth_sh  = zext i1 %eth_b to i32
  %estw_sh = sub i32 %bw_sh, %etv_sh
  %esth_sh = sub i32 %bh_sh, %eth_sh
  %estw_mi = shl i32 1, %estw_sh
  %esth_mi = shl i32 1, %esth_sh
  %est_rc  = icmp ne i32 %estw_sh, %esth_sh
  %est_pk0 = shl i32 %estw_sh, 4
  %est_pk1 = or i32 %est_pk0, %esth_sh
  %est_pkr = or i32 %est_pk1, 256
  %est_ytx = select i1 %est_rc, i32 %est_pkr, i32 %estw_sh
  br label %esub_yl
esub_yl:
  %esy_mi = phi i32 [ 0, %enc_sub_txb ], [ %esy_mi_n, %esub_yn ]
  %esy_dn = icmp sge i32 %esy_mi, %bh_mi
  br i1 %esy_dn, label %txb_u, label %esub_yc
esub_yc:
  %es_row = add i32 %mi_row, %esy_mi
  %es_roob = icmp sge i32 %es_row, %mir
  br i1 %es_roob, label %txb_u, label %esub_xl
esub_xl:
  %esx_mi = phi i32 [ 0, %esub_yc ], [ %esx_mi_n, %esub_xn ]
  %esx_dn = icmp sge i32 %esx_mi, %bw_mi
  br i1 %esx_dn, label %esub_yn, label %esub_xc
esub_xc:
  %es_col = add i32 %mi_col, %esx_mi
  %es_coob = icmp sge i32 %es_col, %mic
  br i1 %es_coob, label %esub_yn, label %esub_bd
esub_bd:
  %es_dy   = shl i32 %esy_mi, 2
  %es_dx   = shl i32 %esx_mi, 2
  %es_dy64 = zext i32 %es_dy to i64
  %es_dx64 = zext i32 %es_dx to i64
  %es_sro  = mul i64 %es_dy64, %ys64
  %es_so   = add i64 %es_sro, %es_dx64
  %es_ps   = getelementptr inbounds i8, ptr %pys, i64 %es_so
  %es_pd   = getelementptr inbounds i8, ptr %pyd, i64 %es_so
  %es_pro  = mul i64 %es_dy64, %bw64
  %es_po   = add i64 %es_pro, %es_dx64
  %es_pp   = getelementptr inbounds [4096 x i8], ptr %pred_y, i64 0, i64 %es_po
  br i1 %est_rc, label %esub_fdr, label %esub_fds
esub_fdr:
  call void @enc_fwd_dct_quant_wh(ptr %es_ps, i32 %ys, ptr %es_pp, i32 %bw, i32 %estw_sh, i32 %esth_sh, i32 %qstep_blk, ptr %qy)
  br label %esub_enc
esub_fds:
  call void @enc_fwd_dct_quant_ex(ptr %es_ps, i32 %ys, ptr %es_pp, i32 %bw, i32 %estw_sh, i32 %qstep_blk, ptr %qy, i32 1)
  br label %esub_enc
esub_enc:
  %es_ey = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 0, i32 %es_row, i32 %es_col, i32 %est_ytx, ptr %qy, ptr %dq, i32 3, ptr %p_itx)
  %es_hy = icmp sgt i32 %es_ey, 0
  br i1 %es_hy, label %esub_itx, label %esub_xn
esub_itx:
  br i1 %est_rc, label %esub_ir, label %esub_is
esub_ir:
  call void @avm_v15_idct2d_wh_add_8bit(ptr %dq, ptr %es_pd, i32 %ys, i32 %estw_sh, i32 %esth_sh)
  br label %esub_xn
esub_is:
  %es_e1 = icmp eq i32 %es_ey, 1
  br i1 %es_e1, label %esub_idc, label %esub_ifull
esub_idc:
  %es_dc0 = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %es_dc0, ptr %es_pd, i32 %ys, i32 %estw_sh)
  br label %esub_xn
esub_ifull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %es_pd, i32 %ys, i32 %estw_sh)
  br label %esub_xn
esub_xn:
  %esx_mi_n = add i32 %esx_mi, %estw_mi
  br label %esub_xl
esub_yn:
  %esy_mi_n = add i32 %esy_mi, %esth_mi
  br label %esub_yl

enc_full_txb:
  %ey = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 0, i32 %mi_row, i32 %mi_col, i32 %bsl, ptr %qy, ptr %dq, i32 1, ptr %p_itx)
  %hy = icmp sgt i32 %ey, 0
  br i1 %hy, label %idct_y_chk, label %txb_u
idct_y_chk:
  br i1 %is_rect_l, label %idct_y_rect, label %idct_y
idct_y_rect:
  call void @avm_v15_idct2d_wh_add_8bit(ptr %dq, ptr %pyd, i32 %ys, i32 %bw_sh, i32 %bh_sh)
  br label %txb_u
idct_y:
  %ey_hv  = load i32, ptr %p_hv_st, align 4
  %ey_hnz = icmp ne i32 %ey_hv, 0
  br i1 %ey_hnz, label %idct_yhv, label %idct_ydct
idct_yhv:
  %ey_h = and i32 %ey_hv, 15
  %ey_v = lshr i32 %ey_hv, 4
  call void @avm_v15_itx2d_add_8bit(ptr %dq, ptr %pyd, i32 %ys, i32 %bw_sh, i32 %ey_h, i32 %ey_v)
  br label %txb_u
idct_ydct:
  %ey1 = icmp eq i32 %ey, 1
  br i1 %ey1, label %idct_ydc, label %idct_yfull
idct_ydc:
  %ydc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %ydc, ptr %pyd, i32 %ys, i32 %bw_sh)
  br label %txb_u
idct_yfull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pyd, i32 %ys, i32 %bw_sh)
  br label %txb_u

txb_u:
  %eu = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 1, i32 %cr, i32 %cc, i32 %ectx_i, ptr %qu, ptr %dq, i32 1, ptr null)
  %hu = icmp sgt i32 %eu, 0
  br i1 %hu, label %idct_u_chk, label %txb_v
idct_u_chk:
  br i1 %c_is_rect, label %idct_u_rect, label %idct_u
idct_u_rect:
  call void @avm_v15_idct2d_wh_add_8bit(ptr %dq, ptr %pud, i32 %uvs, i32 %c_bw_sh, i32 %c_bh_sh)
  br label %txb_v
idct_u:
  %eu1 = icmp eq i32 %eu, 1
  br i1 %eu1, label %idct_udc, label %idct_ufull
idct_udc:
  %udc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %udc, ptr %pud, i32 %uvs, i32 %c_bw_sh)
  br label %txb_v
idct_ufull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pud, i32 %uvs, i32 %c_bw_sh)
  br label %txb_v

txb_v:
  %ev = call i32 @avm_v15_encode_txb_ex(ptr %core, ptr %e, i32 2, i32 %cr, i32 %cc, i32 %ectx_i, ptr %qv, ptr %dq, i32 1, ptr null)
  %hv = icmp sgt i32 %ev, 0
  br i1 %hv, label %idct_v_chk, label %fin_mi
idct_v_chk:
  br i1 %c_is_rect, label %idct_v_rect, label %idct_v
idct_v_rect:
  call void @avm_v15_idct2d_wh_add_8bit(ptr %dq, ptr %pvd, i32 %uvs, i32 %c_bw_sh, i32 %c_bh_sh)
  br label %fin_mi
idct_v:
  %ev1 = icmp eq i32 %ev, 1
  br i1 %ev1, label %idct_vdc, label %idct_vfull
idct_vdc:
  %vdc = load i32, ptr %dq, align 16
  call void @avm_v15_idct2d_dc_add_8bit(i32 %vdc, ptr %pvd, i32 %uvs, i32 %c_bw_sh)
  br label %fin_mi
idct_vfull:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %pvd, i32 %uvs, i32 %c_bw_sh)
  br label %fin_mi

fin_mi:
  %txp_fin = phi i32 [ 0, %do_skip ], [ %tx_part_e, %txb_v ], [ %tx_part_e, %idct_v_rect ], [ %tx_part_e, %idct_vdc ], [ %tx_part_e, %idct_vfull ]
  call void @avm_v15_clear_cfl_blk(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  call void @avm_v15_clear_ym_blk(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  call void @avm_v15_set_part_ctx_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi)
  call void @avm_v15_mark_coded_rect(ptr %core, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 1)
  %rf_mi = select i1 %use_comp, i32 0, i32 %ref_frame
  %md_mi = select i1 %use_comp, i32 0, i32 %mode
  %mr_mi = select i1 %use_comp, i32 %cm_mv0r_f, i32 %mv_r
  %mc_mi = select i1 %use_comp, i32 %cm_mv0c_f, i32 %mv_c
  %sk_sh = shl i32 %skip_txfm, 1
  %rf_sh = shl i32 %rf_mi, 2
  %md_sh = shl i32 %md_mi, 6
  %cm_is_1  = icmp eq i32 %cm_fin, 1
  %cm_is_2a = icmp eq i32 %cm_fin, 2
  %cm_is_7a = icmp eq i32 %cm_fin, 7
  %cm_is_2  = or i1 %cm_is_2a, %cm_is_7a
  %cm_is_3  = icmp eq i32 %cm_fin, 3
  %cm_is_4  = icmp eq i32 %cm_fin, 4
  %cp_sh0a = select i1 %cm_is_1, i32 5120, i32 1024
  %cp_sh0b = select i1 %cm_is_2, i32 3072, i32 %cp_sh0a
  %cp_sh0d = select i1 %cm_is_3, i32 1088, i32 %cp_sh0b
  %cp_sh0c = select i1 %cm_is_4, i32 7168, i32 %cp_sh0d
  %cp_sh0  = select i1 %used_skm, i32 9216, i32 %cp_sh0c
  %cp_sh   = select i1 %use_comp, i32 %cp_sh0, i32 0
  %ct_is_w_e = icmp eq i32 %cm_ct_f, 2
  %ro_on_e   = or i1 %cm_used_ro, %ct_is_w_e
  %ro_sh     = select i1 %ro_on_e, i32 16384, i32 0
  %mc_b_e  = icmp ne i32 %cm_ct_f, 0
  %mc_on_e = and i1 %use_comp, %mc_b_e
  %mc_sh   = select i1 %mc_on_e, i32 32768, i32 0
  %if_sh   = shl i32 %blk_if_fin, 8
  %ft_1    = icmp eq i32 %txp_fin, 1
  %ft_2    = icmp eq i32 %txp_fin, 2
  %ft_3    = icmp eq i32 %txp_fin, 3
  %ft_vb   = or i1 %ft_1, %ft_3
  %ft_hb   = or i1 %ft_1, %ft_2
  %ft_vs   = select i1 %ft_vb, i32 4194304, i32 0
  %ft_hs   = select i1 %ft_hb, i32 1073741824, i32 0
  %ft_bits = or i32 %ft_vs, %ft_hs
  %fl0 = or i32 1, %sk_sh
  %fl1 = or i32 %fl0, %rf_sh
  %fl2 = or i32 %fl1, %md_sh
  %fl3 = or i32 %fl2, %cp_sh
  %fl4a = or i32 %fl3, %ro_sh
  %fl4 = or i32 %fl4a, %mc_sh
  %fl5 = or i32 %fl4, %if_sh
  %fl  = or i32 %fl5, %ft_bits
  call void @avm_mi_fill_rect(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %fl, i32 %mr_mi, i32 %mc_mi)
  br i1 %use_comp, label %fin_st_mv1, label %fin_ret
fin_st_mv1:
  call void @avm_mi_fill_mv1(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %cm_mv1r_f, i32 %cm_mv1c_f)
  call void @avm_mi_fill_cwp(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %bw_mi, i32 %bh_mi, i32 %cm_cwp_wt, i32 1)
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

define internal i32 @enc_maxq_sad64_buf(ptr %src, i32 %src_st, i32 %bx, i32 %by, ptr %pred64) {
entry:
  %st64 = sext i32 %src_st to i64
  %by64 = sext i32 %by to i64
  %bx64 = sext i32 %bx to i64
  %so0  = mul i64 %by64, %st64
  %so   = add i64 %so0, %bx64
  %sp0  = getelementptr inbounds i8, ptr %src, i64 %so
  br label %q_y
q_y:
  %y  = phi i32 [ 0, %entry ], [ %yn, %q_y ]
  %q0 = phi i32 [ 0, %entry ], [ %q0n, %q_y ]
  %q1 = phi i32 [ 0, %entry ], [ %q1n, %q_y ]
  %q2 = phi i32 [ 0, %entry ], [ %q2n, %q_y ]
  %q3 = phi i32 [ 0, %entry ], [ %q3n, %q_y ]
  %y64 = zext i32 %y to i64
  %sry = mul i64 %y64, %st64
  %pry = shl i64 %y64, 6
  %sr0 = getelementptr inbounds i8, ptr %sp0, i64 %sry
  %pr0 = getelementptr inbounds i8, ptr %pred64, i64 %pry
  ; Left half (x=0..31): two 16-byte SIMD loads
  %sl0 = load <16 x i8>, ptr %sr0, align 1
  %pl0 = load <16 x i8>, ptr %pr0, align 16
  %sr16 = getelementptr inbounds i8, ptr %sr0, i64 16
  %pr16 = getelementptr inbounds i8, ptr %pr0, i64 16
  %sl1 = load <16 x i8>, ptr %sr16, align 1
  %pl1 = load <16 x i8>, ptr %pr16, align 16
  %sl0_16 = zext <16 x i8> %sl0 to <16 x i16>
  %pl0_16 = zext <16 x i8> %pl0 to <16 x i16>
  %df0_16 = sub <16 x i16> %sl0_16, %pl0_16
  %ad0_16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %df0_16, i1 false)
  %sl1_16 = zext <16 x i8> %sl1 to <16 x i16>
  %pl1_16 = zext <16 x i8> %pl1 to <16 x i16>
  %df1_16 = sub <16 x i16> %sl1_16, %pl1_16
  %ad1_16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %df1_16, i1 false)
  %adl = add <16 x i16> %ad0_16, %ad1_16
  %sl_sum16 = call i16 @llvm.vector.reduce.add.v16i16(<16 x i16> %adl)
  %sl_sum = zext i16 %sl_sum16 to i32
  ; Right half (x=32..63)
  %sr32 = getelementptr inbounds i8, ptr %sr0, i64 32
  %pr32 = getelementptr inbounds i8, ptr %pr0, i64 32
  %sr48 = getelementptr inbounds i8, ptr %sr0, i64 48
  %pr48 = getelementptr inbounds i8, ptr %pr0, i64 48
  %sr2 = load <16 x i8>, ptr %sr32, align 1
  %pr2 = load <16 x i8>, ptr %pr32, align 16
  %sr3 = load <16 x i8>, ptr %sr48, align 1
  %pr3 = load <16 x i8>, ptr %pr48, align 16
  %sr2_16 = zext <16 x i8> %sr2 to <16 x i16>
  %pr2_16 = zext <16 x i8> %pr2 to <16 x i16>
  %df2_16 = sub <16 x i16> %sr2_16, %pr2_16
  %ad2_16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %df2_16, i1 false)
  %sr3_16 = zext <16 x i8> %sr3 to <16 x i16>
  %pr3_16 = zext <16 x i8> %pr3 to <16 x i16>
  %df3_16 = sub <16 x i16> %sr3_16, %pr3_16
  %ad3_16 = call <16 x i16> @llvm.abs.v16i16(<16 x i16> %df3_16, i1 false)
  %adr = add <16 x i16> %ad2_16, %ad3_16
  %sr_sum16 = call i16 @llvm.vector.reduce.add.v16i16(<16 x i16> %adr)
  %sr_sum = zext i16 %sr_sum16 to i32
  %is_top = icmp slt i32 %y, 32
  %q0a = add i32 %q0, %sl_sum
  %q1a = add i32 %q1, %sr_sum
  %q2a = add i32 %q2, %sl_sum
  %q3a = add i32 %q3, %sr_sum
  %q0n = select i1 %is_top, i32 %q0a, i32 %q0
  %q1n = select i1 %is_top, i32 %q1a, i32 %q1
  %q2n = select i1 %is_top, i32 %q2,  i32 %q2a
  %q3n = select i1 %is_top, i32 %q3,  i32 %q3a
  %yn = add nuw nsw i32 %y, 2
  %yc = icmp slt i32 %yn, 64
  br i1 %yc, label %q_y, label %q_done
q_done:
  %ma = call i32 @llvm.smax.i32(i32 %q0n, i32 %q1n)
  %mb = call i32 @llvm.smax.i32(i32 %q2n, i32 %q3n)
  %mx0 = call i32 @llvm.smax.i32(i32 %ma, i32 %mb)
  %mx  = shl i32 %mx0, 1 ; scale 512-px subsample to exact 1024-px quadrant SAD!
  ret i32 %mx
}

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
  br i1 %is_rect, label %eval_rect, label %chk_sq_sz

eval_rect:
  ; Evaluate 2:1 / 1:2 rectangular leaf (64x32, 32x64, 32x16, 16x32, 16x8, 8x16)!
  %rect_v = icmp sgt i32 %bw_l, %bh_l
  %rect_dir = zext i1 %rect_v to i32
  %rbw_ok = icmp sge i32 %bw_l, 1
  %rbh_ok = icmp sge i32 %bh_l, 1
  %r_min1 = and i1 %rbw_ok, %rbh_ok
  %rbx = shl i32 %mi_col, 2
  %rby = shl i32 %mi_row, 2
  %rbw = shl i32 4, %bw_l
  %rbh = shl i32 4, %bh_l
  %rex = add i32 %rbx, %rbw
  %rey = add i32 %rby, %rbh
  %rin_x = icmp sle i32 %rex, %fw
  %rin_y = icmp sle i32 %rey, %fh
  %rin0  = and i1 %rin_x, %rin_y
  %rin   = and i1 %rin0, %r_min1
  br i1 %rin, label %eval_rect_sad, label %want_split_rect

eval_rect_sad:
  ; Check MAX of the two square halves so a moving sub-block is NEVER swallowed into a coarse rect!
  %rbw_mi = shl i32 1, %bw_l
  %rbh_mi = shl i32 1, %bh_l
  %rh_sz  = call i32 @llvm.smin.i32(i32 %rbw, i32 %rbh)
  %rh_x1  = select i1 %rect_v, i32 %rh_sz, i32 0
  %rh_y1  = select i1 %rect_v, i32 0, i32 %rh_sz
  %rbx1   = add i32 %rbx, %rh_x1
  %rby1   = add i32 %rby, %rh_y1
  %rh_ge32 = icmp sge i32 %rh_sz, 32
  %r_step  = select i1 %rh_ge32, i32 2, i32 1
  %rp_r = alloca [8 x i32], align 4
  %rp_c = alloca [8 x i32], align 4
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %rbw_mi, i32 %rbh_mi, i32 0, ptr %rp_r, ptr %rp_c)
  %rpm_r = load i32, ptr %rp_r, align 4
  %rpm_c = load i32, ptr %rp_c, align 4
  %rpm_ri = ashr i32 %rpm_r, 3
  %rpm_ci = ashr i32 %rpm_c, 3
  %rs_0a = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %rbx,  i32 %rby,  i32 0, i32 0, i32 %rh_sz, i32 %r_step)
  %rs_0b = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %rbx1, i32 %rby1, i32 0, i32 0, i32 %rh_sz, i32 %r_step)
  %rs_0  = call i32 @llvm.smax.i32(i32 %rs_0a, i32 %rs_0b)
  %rs_na = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %rbx,  i32 %rby,  i32 %rpm_ci, i32 %rpm_ri, i32 %rh_sz, i32 %r_step)
  %rs_nb = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %rbx1, i32 %rby1, i32 %rpm_ci, i32 %rpm_ri, i32 %rh_sz, i32 %r_step)
  %rs_n  = call i32 @llvm.smax.i32(i32 %rs_na, i32 %rs_nb)
  %rs_b0 = call i32 @llvm.smin.i32(i32 %rs_0, i32 %rs_n)
  %r_hasg = icmp ne ptr %gld_y, null
  br i1 %r_hasg, label %eval_rect_gld, label %eval_rect_dec

eval_rect_gld:
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 %rbw_mi, i32 %rbh_mi, i32 1, ptr %rp_r, ptr %rp_c)
  %rgm_r = load i32, ptr %rp_r, align 4
  %rgm_c = load i32, ptr %rp_c, align 4
  %rgm_ri = ashr i32 %rgm_r, 3
  %rgm_ci = ashr i32 %rgm_c, 3
  %rs_g0a = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %rbx,  i32 %rby,  i32 0, i32 0, i32 %rh_sz, i32 %r_step)
  %rs_g0b = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %rbx1, i32 %rby1, i32 0, i32 0, i32 %rh_sz, i32 %r_step)
  %rs_g0  = call i32 @llvm.smax.i32(i32 %rs_g0a, i32 %rs_g0b)
  %rs_gna = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %rbx,  i32 %rby,  i32 %rgm_ci, i32 %rgm_ri, i32 %rh_sz, i32 %r_step)
  %rs_gnb = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %rbx1, i32 %rby1, i32 %rgm_ci, i32 %rgm_ri, i32 %rh_sz, i32 %r_step)
  %rs_gn  = call i32 @llvm.smax.i32(i32 %rs_gna, i32 %rs_gnb)
  %rs_gb = call i32 @llvm.smin.i32(i32 %rs_g0, i32 %rs_gn)
  %rs_ba = call i32 @llvm.smin.i32(i32 %rs_b0, i32 %rs_gb)
  br label %eval_rect_dec

eval_rect_dec:
  %rs_best = phi i32 [ %rs_b0, %eval_rect_sad ], [ %rs_ba, %eval_rect_gld ]
  ; Stop as rectangular leaf ONLY when BOTH square halves have avg SAD/px <= clamp(qstep >> 9, 1, 2)!
  %rh_area = mul i32 %rh_sz, %rh_sz
  %r_q0    = lshr i32 %qstep, 9
  %r_q1    = call i32 @llvm.smax.i32(i32 %r_q0, i32 1)
  %r_q2    = call i32 @llvm.smin.i32(i32 %r_q1, i32 2)
  %r_thr   = mul i32 %rh_area, %r_q2
  %stay_r  = icmp sle i32 %rs_best, %r_thr
  br i1 %stay_r, label %want_leaf, label %want_split_rect

want_split_rect:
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
  ; Check MAX of four 32x32 quadrants at (0,0), NEARMV[0] (panning!), AND SKIP_MODE (B-frame compound panning!)
  ; Note: enc_sad_sq_raw(..., 32, 2) and enc_maxq_sad64_buf both sum 512 pixels per quadrant!
  %bx64_r = add i32 %bx64, 32
  %by64_b = add i32 %by64, 32
  %q00_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64,   i32 0, i32 0, i32 32, i32 2)
  %q01_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64,   i32 0, i32 0, i32 32, i32 2)
  %q10_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64_b, i32 0, i32 0, i32 32, i32 2)
  %q11_0 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64_b, i32 0, i32 0, i32 32, i32 2)
  %m0a = call i32 @llvm.smax.i32(i32 %q00_0, i32 %q01_0)
  %m0b = call i32 @llvm.smax.i32(i32 %q10_0, i32 %q11_0)
  %sad64_l0 = call i32 @llvm.smax.i32(i32 %m0a, i32 %m0b)
  ; Check NEARMV[0] on ref0 for panning camera 64x64 skip!
  %p64_r = alloca [8 x i32], align 4
  %p64_c = alloca [8 x i32], align 4
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 0, ptr %p64_r, ptr %p64_c)
  %pm64_r = load i32, ptr %p64_r, align 4
  %pm64_c = load i32, ptr %p64_c, align 4
  %pm64_nz0 = icmp ne i32 %pm64_r, 0
  %pm64_nz1 = icmp ne i32 %pm64_c, 0
  %pm64_nz  = or i1 %pm64_nz0, %pm64_nz1
  br i1 %pm64_nz, label %eval_64_near, label %eval_64_chk_gld

eval_64_near:
  %pm64_ri = ashr i32 %pm64_r, 3
  %pm64_ci = ashr i32 %pm64_c, 3
  %qn00 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64,   i32 %pm64_ci, i32 %pm64_ri, i32 32, i32 2)
  %qn01 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64,   i32 %pm64_ci, i32 %pm64_ri, i32 32, i32 2)
  %qn10 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64_b, i32 %pm64_ci, i32 %pm64_ri, i32 32, i32 2)
  %qn11 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64_b, i32 %pm64_ci, i32 %pm64_ri, i32 32, i32 2)
  %mna = call i32 @llvm.smax.i32(i32 %qn00, i32 %qn01)
  %mnb = call i32 @llvm.smax.i32(i32 %qn10, i32 %qn11)
  %sad64_nr = call i32 @llvm.smax.i32(i32 %mna, i32 %mnb)
  %sad64_ln = call i32 @llvm.smin.i32(i32 %sad64_l0, i32 %sad64_nr)
  br label %eval_64_chk_gld

eval_64_chk_gld:
  %sad64_l1 = phi i32 [ %sad64_l0, %eval_64_sad ], [ %sad64_ln, %eval_64_near ]
  ; Also check global pan MV (@enc_gm0_r, @enc_gm0_c) so panning 64x64 blocks on L1/F16 stay 64x64!
  %gm64_r  = load i32, ptr @enc_gm0_r, align 4
  %gm64_c  = load i32, ptr @enc_gm0_c, align 4
  %gm64_nz0 = icmp ne i32 %gm64_r, 0
  %gm64_nz1 = icmp ne i32 %gm64_c, 0
  %gm64_nz  = or i1 %gm64_nz0, %gm64_nz1
  br i1 %gm64_nz, label %eval_64_gm, label %eval_64_after_gm
eval_64_gm:
  %gm64_ri = ashr i32 %gm64_r, 3
  %gm64_ci = ashr i32 %gm64_c, 3
  %qg00 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64,   i32 %gm64_ci, i32 %gm64_ri, i32 32, i32 2)
  %qg01 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64,   i32 %gm64_ci, i32 %gm64_ri, i32 32, i32 2)
  %qg10 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64,   i32 %by64_b, i32 %gm64_ci, i32 %gm64_ri, i32 32, i32 2)
  %qg11 = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx64_r, i32 %by64_b, i32 %gm64_ci, i32 %gm64_ri, i32 32, i32 2)
  %mg0a = call i32 @llvm.smax.i32(i32 %qg00, i32 %qg01)
  %mg0b = call i32 @llvm.smax.i32(i32 %qg10, i32 %qg11)
  %sad64_gm = call i32 @llvm.smax.i32(i32 %mg0a, i32 %mg0b)
  %sad64_lg = call i32 @llvm.smin.i32(i32 %sad64_l1, i32 %sad64_gm)
  br label %eval_64_after_gm
eval_64_after_gm:
  %sad64_l = phi i32 [ %sad64_l1, %eval_64_chk_gld ], [ %sad64_lg, %eval_64_gm ]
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
  %sad64_g0 = call i32 @llvm.smin.i32(i32 %sad64_l, i32 %maxq_g)
  ; On compound B-frames, ALSO evaluate 64x64 SKIP_MODE (jstk[0] bi-pred MC!)
  %p_rm64 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 55
  %rm64   = load i32, ptr %p_rm64, align 4
  %en_cp64 = icmp ne i32 %rm64, 0
  br i1 %en_cp64, label %eval_64_skm, label %eval_64_dec

eval_64_skm:
  %e64_j0r = alloca [8 x i32], align 4
  %e64_j0c = alloca [8 x i32], align 4
  %e64_j1r = alloca [8 x i32], align 4
  %e64_j1c = alloca [8 x i32], align 4
  call void @avm_setup_comp_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 16, i32 16, i32 0, i32 1, ptr %e64_j0r, ptr %e64_j0c, ptr %e64_j1r, ptr %e64_j1c)
  %ej0r = load i32, ptr %e64_j0r, align 4
  %ej0c = load i32, ptr %e64_j0c, align 4
  %ej1r = load i32, ptr %e64_j1r, align 4
  %ej1c = load i32, ptr %e64_j1c, align 4
  %ej0r16 = shl i32 %ej0r, 1
  %ej0c16 = shl i32 %ej0c, 1
  %ej1r16 = shl i32 %ej1r, 1
  %ej1c16 = shl i32 %ej1c, 1
  %e64_b0 = alloca [4096 x i8], align 16
  %e64_b1 = alloca [4096 x i8], align 16
  call void @avm_v15_mc_8bit(ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, ptr %e64_b0, i32 64, i32 64, i32 64, i32 %bx64, i32 %by64, i32 %ej0r16, i32 %ej0c16, i32 2)
  call void @avm_v15_mc_8bit(ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, ptr %e64_b1, i32 64, i32 64, i32 64, i32 %bx64, i32 %by64, i32 %ej1r16, i32 %ej1c16, i32 2)
  call void @avm_v15_avg_pred_8bit(ptr %e64_b0, i32 64, ptr %e64_b1, i32 64, i32 64, i32 64)
  %maxq_skm = call i32 @enc_maxq_sad64_buf(ptr %y_src, i32 %ys, i32 %bx64, i32 %by64, ptr %e64_b0)
  %sad64_gc = call i32 @llvm.smin.i32(i32 %sad64_g0, i32 %maxq_skm)
  br label %eval_64_dec

eval_64_dec:
  %sad64_0r = phi i32 [ %sad64_l, %eval_64_after_gm ], [ %sad64_g0, %eval_64_gld ], [ %sad64_gc, %eval_64_skm ]
  ; Balanced 64x64 skip/coded thresholds (avoid over-splitting headers!)
  %th64_q   = lshr i32 %qstep, 1
  %th64_0   = call i32 @llvm.smax.i32(i32 %th64_q, i32 768)
  %th64_sk  = call i32 @llvm.smin.i32(i32 %th64_0, i32 2048)
  %stay64_sk = icmp sle i32 %sad64_0r, %th64_sk
  br i1 %stay64_sk, label %want_leaf, label %eval_64_coded

eval_64_coded:
  %th64_c0  = call i32 @llvm.smax.i32(i32 %qstep, i32 1280)
  %th64_cd  = call i32 @llvm.smin.i32(i32 %th64_c0, i32 2048)
  %stay64_cd = icmp sle i32 %sad64_0r, %th64_cd
  br i1 %stay64_cd, label %want_leaf, label %want_split_sq

chk_32:
  %is32 = icmp eq i32 %bw_l, 3
  br i1 %is32, label %eval_32, label %chk_16

chk_16:
  %is16 = icmp eq i32 %bw_l, 2
  br i1 %is16, label %eval_16, label %want_leaf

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
  ; Also check ref1 (gld_y) NEARMV so blocks visible in future/golden ref don't needlessly split!
  %has_g16 = icmp ne ptr %gld_y, null
  br i1 %has_g16, label %e16_chk_gld, label %e16_chk_fast
e16_chk_gld:
  %p16_gr = alloca [8 x i32], align 4
  %p16_gc = alloca [8 x i32], align 4
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 4, i32 4, i32 1, ptr %p16_gr, ptr %p16_gc)
  %pm16_grv = load i32, ptr %p16_gr, align 4
  %pm16_gcv = load i32, ptr %p16_gc, align 4
  %pm16_grs = ashr i32 %pm16_grv, 3
  %pm16_gcs = ashr i32 %pm16_gcv, 3
  %s16_gn = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx16, i32 %by16, i32 %pm16_gcs, i32 %pm16_grs, i32 16, i32 1)
  br label %e16_chk_fast
e16_chk_fast:
  %s16_gmin = phi i32 [ 2147483647, %eval_16_sad ], [ %s16_gn, %e16_chk_gld ]
  %s16_all0 = call i32 @llvm.smin.i32(i32 %s16_b0, i32 %s16_gmin)
  ; Skip ME on 16x16 when avg SAD <= 2.0 (512 / 256 px)
  %s16_fast = icmp sle i32 %s16_b0, 512
  br i1 %s16_fast, label %e16_fast_hit, label %e16_chk_gfast
e16_chk_gfast:
  %s16_gf = icmp sle i32 %s16_gmin, 512
  br i1 %s16_gf, label %want_leaf, label %e16_run_me

e16_fast_hit:
  %e16_un = icmp slt i32 %s16_n, %s16_0
  %e16_fr = select i1 %e16_un, i32 %pm16_r, i32 0
  %e16_fc = select i1 %e16_un, i32 %pm16_c, i32 0
  br label %want_leaf

e16_run_me:
  %sad16_0 = call i32 @enc_me_search_sq(ptr %y_src, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx16, i32 %by16, i32 %pm16_r, i32 %pm16_c, i32 16, i32 %qstep, ptr %m16_r, ptr %m16_c)
  %sad16   = call i32 @llvm.smin.i32(i32 %sad16_0, i32 %s16_gmin)
  %m16_rv = load i32, ptr %m16_r, align 4
  %m16_cv = load i32, ptr %m16_c, align 4
  ; Balanced 16x16 -> 8x8 split
  %th16_0 = add i32 %qstep, 256
  %th16_1 = call i32 @llvm.smax.i32(i32 %th16_0, i32 1024)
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
  ; Also check ref1 (gld_y) NEARMV so blocks visible in future/golden ref don't needlessly split 32x32->16x16!
  %has_g32 = icmp ne ptr %gld_y, null
  br i1 %has_g32, label %e32_chk_gld, label %e32_chk_fast
e32_chk_gld:
  %p32_gr = alloca [8 x i32], align 4
  %p32_gc = alloca [8 x i32], align 4
  call void @avm_setup_ref_mv_list(ptr %ictx, i32 %mi_row, i32 %mi_col, i32 8, i32 8, i32 1, ptr %p32_gr, ptr %p32_gc)
  %pm32_grv = load i32, ptr %p32_gr, align 4
  %pm32_gcv = load i32, ptr %p32_gc, align 4
  %pm32_grs = ashr i32 %pm32_grv, 3
  %pm32_gcs = ashr i32 %pm32_gcv, 3
  %s32_gn = call i32 @enc_sad_sq_raw(ptr %y_src, i32 %ys, ptr %gld_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx32, i32 %by32, i32 %pm32_gcs, i32 %pm32_grs, i32 32, i32 2)
  br label %e32_chk_fast
e32_chk_fast:
  %s32_gmin = phi i32 [ 2147483647, %eval_32_sad ], [ %s32_gn, %e32_chk_gld ]
  ; Full-area 1024-px SAD: skip ME when avg SAD <= 1.25 (1280 / 1024 px)
  %s32_fast = icmp sle i32 %s32_b0, 1280
  br i1 %s32_fast, label %e32_fast_hit, label %e32_chk_gfast
e32_chk_gfast:
  %s32_gf = icmp sle i32 %s32_gmin, 1280
  br i1 %s32_gf, label %want_leaf, label %e32_run_me

e32_fast_hit:
  %e32_un = icmp slt i32 %s32_n, %s32_0
  %e32_fr = select i1 %e32_un, i32 %pm32_r, i32 0
  %e32_fc = select i1 %e32_un, i32 %pm32_c, i32 0
  br label %want_leaf

e32_run_me:
  %sad32_0 = call i32 @enc_me_search_sq(ptr %y_src, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %bx32, i32 %by32, i32 %pm32_r, i32 %pm32_c, i32 32, i32 %qstep, ptr %m32_r, ptr %m32_c)
  %sad32   = call i32 @llvm.smin.i32(i32 %sad32_0, i32 %s32_gmin)
  %m32_rv = load i32, ptr %m32_r, align 4
  %m32_cv = load i32, ptr %m32_c, align 4
  ; Balanced 32x32 -> 16x16 split
  %th32_q = mul i32 %qstep, 3
  %th32_h = lshr i32 %th32_q, 1
  %th32_0 = call i32 @llvm.smax.i32(i32 %th32_h, i32 1792)
  %th32   = call i32 @llvm.smin.i32(i32 %th32_0, i32 4608)
  %stay32 = icmp sle i32 %sad32, %th32
  br i1 %stay32, label %want_leaf, label %want_split_sq

want_split_sq:
  ; Quadrant-gradient split direction selection for 64x64 / 32x32 / 16x16!
  %sp_ge2 = icmp sge i32 %bw_l, 2
  %sq_bx  = shl i32 %mi_col, 2
  %sq_by  = shl i32 %mi_row, 2
  %sq_bw  = shl i32 4, %bw_l
  %sq_ex  = add i32 %sq_bx, %sq_bw
  %sq_ey  = add i32 %sq_by, %sq_bw
  %sq_ix  = icmp sle i32 %sq_ex, %fw
  %sq_iy  = icmp sle i32 %sq_ey, %fh
  %sq_i0  = and i1 %sq_ix, %sq_iy
  %sq_ok  = and i1 %sq_i0, %sp_ge2
  br i1 %sq_ok, label %sq_pick_dir, label %emit_split_sym

sq_pick_dir:
  %sq_hw  = lshr i32 %sq_bw, 1
  %sq_mx  = add i32 %sq_bx, %sq_hw
  %sq_my  = add i32 %sq_by, %sq_hw
  %sq_ge32 = icmp sge i32 %sq_hw, 32
  %sq_st  = select i1 %sq_ge32, i32 2, i32 1
  %sq_gmr0 = load i32, ptr @enc_gm0_r, align 4
  %sq_gmc0 = load i32, ptr @enc_gm0_c, align 4
  %sq_gmr  = ashr i32 %sq_gmr0, 3
  %sq_gmc  = ashr i32 %sq_gmc0, 3
  %dq00 = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %sq_bx, i32 %sq_by, i32 %sq_gmc, i32 %sq_gmr, i32 %sq_hw, i32 %sq_hw, i32 %sq_st)
  %dq01 = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %sq_mx, i32 %sq_by, i32 %sq_gmc, i32 %sq_gmr, i32 %sq_hw, i32 %sq_hw, i32 %sq_st)
  %dq10 = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %sq_bx, i32 %sq_my, i32 %sq_gmc, i32 %sq_gmr, i32 %sq_hw, i32 %sq_hw, i32 %sq_st)
  %dq11 = call i32 @enc_sad_rect_raw(ptr %y_src, i32 %ys, ptr %ref_y, i32 %ys, i32 %fw, i32 %fh, i32 %sq_mx, i32 %sq_my, i32 %sq_gmc, i32 %sq_gmr, i32 %sq_hw, i32 %sq_hw, i32 %sq_st)
  %d_top = add i32 %dq00, %dq01
  %d_bot = add i32 %dq10, %dq11
  %d_lft = add i32 %dq00, %dq10
  %d_rgt = add i32 %dq01, %dq11
  %dh_0  = sub i32 %d_top, %d_bot
  %dv_0  = sub i32 %d_lft, %d_rgt
  %dh_c  = call i32 @llvm.abs.i32(i32 %dh_0, i1 false)
  %dv_c  = call i32 @llvm.abs.i32(i32 %dv_0, i1 false)
  %pick_v_dir = icmp sgt i32 %dv_c, %dh_c
  %sq_dir = zext i1 %pick_v_dir to i32
  br label %emit_split_sym

want_leaf:
  %wl_hp  = phi i32 [ 0, %eval_rect_dec ], [ 0, %eval_64_dec ], [ 2, %eval_64_coded ], [ 0, %chk_16 ], [ 0, %eval_16 ], [ 0, %e16_chk_gfast ], [ 0, %e16_fast_hit ], [ 1, %e16_run_me ], [ 0, %e32_chk_gfast ], [ 0, %e32_fast_hit ], [ 1, %e32_run_me ]
  %wl_pr  = phi i32 [ 0, %eval_rect_dec ], [ 0, %eval_64_dec ], [ 0, %eval_64_coded ], [ 0, %chk_16 ], [ 0, %eval_16 ], [ 0, %e16_chk_gfast ], [ %e16_fr, %e16_fast_hit ], [ %m16_rv, %e16_run_me ], [ 0, %e32_chk_gfast ], [ %e32_fr, %e32_fast_hit ], [ %m32_rv, %e32_run_me ]
  %wl_pc  = phi i32 [ 0, %eval_rect_dec ], [ 0, %eval_64_dec ], [ 0, %eval_64_coded ], [ 0, %chk_16 ], [ 0, %eval_16 ], [ 0, %e16_chk_gfast ], [ %e16_fc, %e16_fast_hit ], [ %m16_cv, %e16_run_me ], [ 0, %e32_chk_gfast ], [ %e32_fc, %e32_fast_hit ], [ %m32_cv, %e32_run_me ]
  %wl_ps  = phi i32 [ 0, %eval_rect_dec ], [ 0, %eval_64_dec ], [ 0, %eval_64_coded ], [ 0, %chk_16 ], [ 0, %eval_16 ], [ 0, %e16_chk_gfast ], [ %s16_b0, %e16_fast_hit ], [ %sad16_0, %e16_run_me ], [ 0, %e32_chk_gfast ], [ %s32_b0, %e32_fast_hit ], [ %sad32_0, %e32_run_me ]
  br label %emit_split_sym

emit_split_sym:
  %do_sp = phi i32 [ 1, %want_split_rect ], [ 1, %want_split_sq ], [ 1, %sq_pick_dir ], [ 0, %want_leaf ]
  %pref_dir = phi i32 [ %rect_dir, %want_split_rect ], [ 0, %want_split_sq ], [ %sq_dir, %sq_pick_dir ], [ 0, %want_leaf ]
  %em_hp = phi i32 [ 0, %want_split_rect ], [ 0, %want_split_sq ], [ 0, %sq_pick_dir ], [ %wl_hp, %want_leaf ]
  %em_pr = phi i32 [ 0, %want_split_rect ], [ 0, %want_split_sq ], [ 0, %sq_pick_dir ], [ %wl_pr, %want_leaf ]
  %em_pc = phi i32 [ 0, %want_split_rect ], [ 0, %want_split_sq ], [ 0, %sq_pick_dir ], [ %wl_pc, %want_leaf ]
  %em_ps = phi i32 [ 0, %want_split_rect ], [ 0, %want_split_sq ], [ 0, %sq_pick_dir ], [ %wl_ps, %want_leaf ]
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
  %lt_wh = icmp slt i32 %bw_l, %bh_l
  %gt_wh = icmp sgt i32 %bw_l, %bh_l
  %qw_ed = lshr i32 %hw_v, 1
  %qh_ed = lshr i32 %hh_v, 1
  %c_qtr = add i32 %mi_col, %qw_ed
  %r_qtr = add i32 %mi_row, %qh_ed
  %no_qw = icmp sge i32 %c_qtr, %mic
  %no_qh = icmp sge i32 %r_qtr, %mir
  %fh_e0 = and i1 %no_v, %le_wh
  %fh_e1 = and i1 %no_qw, %lt_wh
  %fh_edge = or i1 %fh_e0, %fh_e1
  %d_hw = sub i32 %bh_l, %bw_l
  %tall8 = icmp sge i32 %d_hw, 3
  %only_h0 = or i1 %fh_edge, %is_w0
  %only_h = or i1 %only_h0, %tall8
  br i1 %only_h, label %do_horz, label %chk_only_v

chk_only_v:
  %fv_e0 = and i1 %no_h, %ge_wh
  %fv_e1 = and i1 %no_qh, %gt_wh
  %fv_edge = or i1 %fv_e0, %fv_e1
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
  %dl_is_r = icmp ne i32 %bw_l, %bh_l
  %dl_pk0  = shl i32 %bw_l, 4
  %dl_pk1  = or i32 %dl_pk0, %bh_l
  %dl_pkr  = or i32 %dl_pk1, 256
  %dl_bsl  = select i1 %dl_is_r, i32 %dl_pkr, i32 %bw_l
  call void @enc_inter_leaf(ptr %ictx, ptr %e, ptr %y_src, ptr %u_src, ptr %v_src, ptr %ref_y, ptr %ref_u, ptr %ref_v, ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0, i32 %mi_row, i32 %mi_col, i32 %dl_bsl, i32 %dl_hp, i32 %dl_pr, i32 %dl_pc, i32 %dl_ps)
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
  i32, i32, i32, ; 25..27: rdist0, rdist1, ref_mode
  ptr            ; 28: AvmEncFrameCtx*
}

define internal ptr @enc_pf_tile_worker(ptr %arg) {
entry:
  %p28 = getelementptr inbounds %PfTileTask, ptr %arg, i32 0, i32 28
  %pf_fctx = load ptr, ptr %p28, align 8
  call void @avm_enc_frame_ctx_load(ptr %pf_fctx)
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
  %ictx = call ptr @malloc(i64 524288)
  call void @llvm.memset.p0.i64(ptr align 8 %ictx, i8 0, i64 524288, i1 false)
  %wp7 = add i32 %w, 7
  %mic0 = lshr i32 %wp7, 3
  %mic = shl i32 %mic0, 1
  %uvs = lshr i32 %w, 1

  %pdir_cdf = alloca [264 x i16], align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %pdir_cdf, ptr align 2 @avm_cdf_part_dir, i64 528, i1 false)
  %msac = alloca %AvmMsacEnc, align 8

  call void @avm_v15_core_ctx_init(ptr %core, i32 %base_q, i32 1, i32 %w, i32 %h, ptr %y_rec, ptr %u_rec, ptr %v_rec)
  call void @avm_v15_set_uv_dq(ptr %core, i32 -4)
  call void @avm_v15_set_cfl(ptr %core, i32 1)
  call void @avm_v15_set_red_txtp(ptr %core, i32 0)
  %f37 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 37
  %f47 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 47
  %f49 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 49
  %f50 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 50
  store i32 %r1_mi, ptr %f37, align 4
  store i32 0,      ptr %f47, align 4
  store i32 15,     ptr %f49, align 4
  store i32 %r0_mi, ptr %f50, align 4

  call void @avm_inter_reset_cdfs(ptr %ictx)
  %p_s16_ew = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 35, i64 16
  store i32 261031680, ptr %p_s16_ew, align 4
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
  %ci_c7 = getelementptr inbounds i8, ptr %cdf_in, i64 18220
  %p_lc7 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 72
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc7, ptr align 2 %ci_c7, i64 156, i1 false)
  %ci_c8 = getelementptr inbounds i8, ptr %cdf_in, i64 18376
  %p_lc8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 75, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc8, ptr align 2 %ci_c8, i64 48, i1 false)
  %ci_c9 = getelementptr inbounds i8, ptr %cdf_in, i64 18424
  %p_lc9 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 77, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc9, ptr align 2 %ci_c9, i64 18, i1 false)
  %ci_c10 = getelementptr inbounds i8, ptr %cdf_in, i64 18442
  %p_lc10 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 150
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc10, ptr align 2 %ci_c10, i64 372, i1 false)
  %ci_c11 = getelementptr inbounds i8, ptr %cdf_in, i64 18814
  %p_lc11 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc11, ptr align 2 %ci_c11, i64 84, i1 false)
  %ci_c12 = getelementptr inbounds i8, ptr %cdf_in, i64 18898
  %ci_c13 = getelementptr inbounds i8, ptr %cdf_in, i64 19114
  %ci_c14 = getelementptr inbounds i8, ptr %cdf_in, i64 19730
  %p_lc12 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 72, i64 0
  %p_lc13 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 73, i64 0
  %p_lc14 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 74, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc12, ptr align 2 %ci_c12, i64 216, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc13, ptr align 2 %ci_c13, i64 616, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc14, ptr align 2 %ci_c14, i64 48,  i1 false)
  %ci_c15 = getelementptr inbounds i8, ptr %cdf_in, i64 19778
  %p_lc15 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc15, ptr align 2 %ci_c15, i64 124, i1 false)
  %ci_c16 = getelementptr inbounds i8, ptr %cdf_in, i64 19902
  %p_lc16 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 87, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc16, ptr align 2 %ci_c16, i64 156, i1 false)
  %ci_c17 = getelementptr inbounds i8, ptr %cdf_in, i64 20058
  %p_lc17 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 95, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %p_lc17, ptr align 2 %ci_c17, i64 118, i1 false)
  br label %start_enc

start_enc:
  ; Copy frame Global Motion parameters (fields 90..94) into tile worker ictx!
  %w_g90 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 90, i64 0
  %w_g91 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 91, i64 0
  %w_g92 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 92, i64 0
  %w_g93 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 93, i64 0
  %w_g94 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 94, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %w_g90, ptr align 4 @enc_gmv_type, i64 28,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %w_g91, ptr align 4 @enc_gmv_mat,  i64 168, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %w_g92, ptr align 2 @enc_gmv_abcd, i64 56,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %w_g93, ptr align 4 @enc_gmv_aff,  i64 28,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %w_g94, ptr align 4 @enc_gmv_wok,  i64 28,  i1 false)
  call void @avm_v15_set_tx_mode(ptr %core, i32 2)
  %p_fmm_ew = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 82
  store i32 3, ptr %p_fmm_ew, align 4
  %idq_mp_w = load ptr, ptr @avm_inter_dq_map, align 8
  %idq_sc_w = load i32, ptr @avm_inter_dq_sbc, align 4
  %idq_nz0  = icmp ne ptr %idq_mp_w, null
  %idq_qnz  = icmp ne i32 %base_q, 0
  %idq_en_w = and i1 %idq_nz0, %idq_qnz
  %idq_pk_w = select i1 %idq_en_w, i32 5, i32 0
  call void @avm_v15_set_delta_q(ptr %core, i32 %idq_pk_w, i32 %base_q)
  call void @avm_v15_reset_tile_q(ptr %core)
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
  %sbc = phi i32 [ 0, %sbr_init ], [ %sbc_n, %sb_idq_go ]
  %sbc_d = icmp sge i32 %sbc, %mic
  br i1 %sbc_d, label %sbr_e, label %sbc_b

sbc_b:
  %pic = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 48
  call void @llvm.memset.p0.i64(ptr align 1 %pic, i8 0, i64 4096, i1 false)
  call void @avm_enc_sb_restoration(ptr %core, ptr %msac, i32 %base_q, i32 %sbr, i32 %sbc, i32 %r0_mi, i32 %r1_mi, i32 %mic)
  br i1 %idq_en_w, label %sb_idq_set, label %sb_idq_go
sb_idq_set:
  %isb_r = lshr i32 %sbr, 4
  %isb_c = lshr i32 %sbc, 4
  %isb_i0 = mul i32 %isb_r, %idq_sc_w
  %isb_i  = add i32 %isb_i0, %isb_c
  %isb_64 = zext i32 %isb_i to i64
  %p_idqo = getelementptr inbounds i8, ptr %idq_mp_w, i64 %isb_64
  %idqo8  = load i8, ptr %p_idqo, align 1
  %idqo   = sext i8 %idqo8 to i32
  %itq0   = add i32 %base_q, %idqo
  %itq1   = call i32 @llvm.smax.i32(i32 %itq0, i32 16)
  %itq    = call i32 @llvm.smin.i32(i32 %itq1, i32 248)
  %p_f54i = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 54
  store i32 %itq, ptr %p_f54i, align 4
  br label %sb_idq_go
sb_idq_go:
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
  %co_c7 = getelementptr inbounds i8, ptr %cdf_out, i64 18220
  %p_sc7 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 72
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c7, ptr align 2 %p_sc7, i64 156, i1 false)
  %co_c8 = getelementptr inbounds i8, ptr %cdf_out, i64 18376
  %p_sc8 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 75, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c8, ptr align 2 %p_sc8, i64 48, i1 false)
  %co_c9 = getelementptr inbounds i8, ptr %cdf_out, i64 18424
  %p_sc9 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 77, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c9, ptr align 2 %p_sc9, i64 18, i1 false)
  %co_c10 = getelementptr inbounds i8, ptr %cdf_out, i64 18442
  %p_sc10 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 41, i64 150
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c10, ptr align 2 %p_sc10, i64 372, i1 false)
  %co_c11 = getelementptr inbounds i8, ptr %cdf_out, i64 18814
  %p_sc11 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 79, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c11, ptr align 2 %p_sc11, i64 84, i1 false)
  %co_c12 = getelementptr inbounds i8, ptr %cdf_out, i64 18898
  %co_c13 = getelementptr inbounds i8, ptr %cdf_out, i64 19114
  %co_c14 = getelementptr inbounds i8, ptr %cdf_out, i64 19730
  %p_sc12 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 72, i64 0
  %p_sc13 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 73, i64 0
  %p_sc14 = getelementptr inbounds %AvmCoreCtx, ptr %core, i32 0, i32 74, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c12, ptr align 2 %p_sc12, i64 216, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c13, ptr align 2 %p_sc13, i64 616, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c14, ptr align 2 %p_sc14, i64 48,  i1 false)
  %co_c15 = getelementptr inbounds i8, ptr %cdf_out, i64 19778
  %p_sc15 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 83, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c15, ptr align 2 %p_sc15, i64 124, i1 false)
  %co_c16 = getelementptr inbounds i8, ptr %cdf_out, i64 19902
  %p_sc16 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 87, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c16, ptr align 2 %p_sc16, i64 156, i1 false)
  %co_c17 = getelementptr inbounds i8, ptr %cdf_out, i64 20058
  %p_sc17 = getelementptr inbounds %AvmInterCtx, ptr %ictx, i32 0, i32 95, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %co_c17, ptr align 2 %p_sc17, i64 118, i1 false)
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

define internal ptr @pad_plane_h(ptr %src, i32 %w, i32 %h, i32 %h_pad) {
entry:
  %is_null = icmp eq ptr %src, null
  br i1 %is_null, label %ret_null, label %do_pad
ret_null:
  ret ptr null
do_pad:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %hp64 = zext i32 %h_pad to i64
  %sz = mul i64 %w64, %h64
  %sz_p = mul i64 %w64, %hp64
  %dst = call ptr @malloc(i64 %sz_p)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst, ptr align 1 %src, i64 %sz, i1 false)
  %hm1 = sub i32 %h, 1
  %hm1_64 = zext i32 %hm1 to i64
  %last_o = mul i64 %hm1_64, %w64
  %last_p = getelementptr inbounds i8, ptr %src, i64 %last_o
  br label %pad_l
pad_l:
  %r = phi i32 [ %h, %do_pad ], [ %rn, %pad_l ]
  %r64 = zext i32 %r to i64
  %ro = mul i64 %r64, %w64
  %dp = getelementptr inbounds i8, ptr %dst, i64 %ro
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dp, ptr align 1 %last_p, i64 %w64, i1 false)
  %rn = add i32 %r, 1
  %c = icmp slt i32 %rn, %h_pad
  br i1 %c, label %pad_l, label %pad_done
pad_done:
  ret ptr %dst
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
  %r = call i64 @avm_v15_encode_pframe_obu_2ref_pad(
      ptr %y_src, ptr %u_src, ptr %v_src,
      ptr %ref_y, ptr %ref_u, ptr %ref_v,
      ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0,
      ptr %y_rec, ptr %u_rec, ptr %v_rec,
      i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff,
      ptr %out_buf, i64 %out_cap,
      ptr %cdf_snap, i32 %use_prev_cdf, ptr %mt_pool,
      i32 %show_frame, i32 %rdist0, i32 %rdist1, i32 0)
  ret i64 %r
}

define i64 @avm_v15_encode_pframe_obu_2ref_pad(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ref_y, ptr %ref_u, ptr %ref_v,
    ptr %gld_y, ptr %gld_u, ptr %gld_v, i32 %gld_is_r0,
    ptr %y_rec, ptr %u_rec, ptr %v_rec,
    i32 %w, i32 %h, i32 %base_q, i32 %order_hint, i32 %rff,
    ptr %out_buf, i64 %out_cap,
    ptr %cdf_snap, i32 %use_prev_cdf, ptr %mt_pool,
    i32 %show_frame, i32 %rdist0, i32 %rdist1, i32 %rec_pad) {
entry:
  %cdf_next = alloca [24576 x i8], align 8
  %wp7 = add i32 %w, 7
  %mic0 = lshr i32 %wp7, 3
  %mic = shl i32 %mic0, 1
  %hp7 = add i32 %h, 7
  %mir0 = lshr i32 %hp7, 3
  %mir = shl i32 %mir0, 1
  %uvs = lshr i32 %w, 1
  %h_pad_p = and i32 %hp7, -8
  %uvh_p = lshr i32 %h, 1
  %uvhp_p = lshr i32 %h_pad_p, 1
  %need_hp = icmp ne i32 %h_pad_p, %h
  %w64_p = zext i32 %w to i64
  %h64_p = zext i32 %h to i64
  %hp64_p = zext i32 %h_pad_p to i64
  %uvw64_p = zext i32 %uvs to i64
  %uvh64_p = zext i32 %uvh_p to i64
  %uvhp64_p = zext i32 %uvhp_p to i64
  %ysz_p = mul i64 %w64_p, %h64_p
  %ysz_pad_p = mul i64 %w64_p, %hp64_p
  %uvsz_p = mul i64 %uvw64_p, %uvh64_p
  %uvsz_pad_p = mul i64 %uvw64_p, %uvhp64_p
  %uv2_pad_p = shl i64 %uvsz_pad_p, 1
  %fsz_pad_p = add i64 %ysz_pad_p, %uv2_pad_p
  br i1 %need_hp, label %alloc_pf_hpad, label %no_pf_hpad

alloc_pf_hpad:
  %ys_pad = call ptr @pad_plane_h(ptr %y_src, i32 %w, i32 %h, i32 %h_pad_p)
  %us_pad = call ptr @pad_plane_h(ptr %u_src, i32 %uvs, i32 %uvh_p, i32 %uvhp_p)
  %vs_pad = call ptr @pad_plane_h(ptr %v_src, i32 %uvs, i32 %uvh_p, i32 %uvhp_p)
  %pf_rec_is_pad = icmp ne i32 %rec_pad, 0
  br i1 %pf_rec_is_pad, label %pf_pad_src_only, label %pf_pad_all

pf_pad_src_only:
  br label %pf_hpad_join

pf_pad_all:
  %ry_pad = call ptr @pad_plane_h(ptr %ref_y, i32 %w, i32 %h, i32 %h_pad_p)
  %ru_pad = call ptr @pad_plane_h(ptr %ref_u, i32 %uvs, i32 %uvh_p, i32 %uvhp_p)
  %rv_pad = call ptr @pad_plane_h(ptr %ref_v, i32 %uvs, i32 %uvh_p, i32 %uvhp_p)
  %gy_pad = call ptr @pad_plane_h(ptr %gld_y, i32 %w, i32 %h, i32 %h_pad_p)
  %gu_pad = call ptr @pad_plane_h(ptr %gld_u, i32 %uvs, i32 %uvh_p, i32 %uvhp_p)
  %gv_pad = call ptr @pad_plane_h(ptr %gld_v, i32 %uvs, i32 %uvh_p, i32 %uvhp_p)
  %rec_pad_buf = call ptr @malloc(i64 %fsz_pad_p)
  call void @llvm.memset.p0.i64(ptr align 1 %rec_pad_buf, i8 0, i64 %fsz_pad_p, i1 false)
  %yr_pad = getelementptr inbounds i8, ptr %rec_pad_buf, i64 0
  %ur_pad = getelementptr inbounds i8, ptr %yr_pad, i64 %ysz_pad_p
  %vr_pad = getelementptr inbounds i8, ptr %ur_pad, i64 %uvsz_pad_p
  br label %pf_hpad_join

pf_hpad_join:
  %pf_rec_pad_a = phi ptr [ null, %pf_pad_src_only ], [ %rec_pad_buf, %pf_pad_all ]
  %ry_a = phi ptr [ %ref_y, %pf_pad_src_only ], [ %ry_pad, %pf_pad_all ]
  %ru_a = phi ptr [ %ref_u, %pf_pad_src_only ], [ %ru_pad, %pf_pad_all ]
  %rv_a = phi ptr [ %ref_v, %pf_pad_src_only ], [ %rv_pad, %pf_pad_all ]
  %gy_a = phi ptr [ %gld_y, %pf_pad_src_only ], [ %gy_pad, %pf_pad_all ]
  %gu_a = phi ptr [ %gld_u, %pf_pad_src_only ], [ %gu_pad, %pf_pad_all ]
  %gv_a = phi ptr [ %gld_v, %pf_pad_src_only ], [ %gv_pad, %pf_pad_all ]
  %yr_a = phi ptr [ %y_rec, %pf_pad_src_only ], [ %yr_pad, %pf_pad_all ]
  %ur_a = phi ptr [ %u_rec, %pf_pad_src_only ], [ %ur_pad, %pf_pad_all ]
  %vr_a = phi ptr [ %v_rec, %pf_pad_src_only ], [ %vr_pad, %pf_pad_all ]
  br label %no_pf_hpad

no_pf_hpad:
  %pf_rec_pad_ptr = phi ptr [ null, %entry ], [ %pf_rec_pad_a, %pf_hpad_join ]
  %ys_u  = phi ptr [ %y_src, %entry ], [ %ys_pad, %pf_hpad_join ]
  %us_u  = phi ptr [ %u_src, %entry ], [ %us_pad, %pf_hpad_join ]
  %vs_u  = phi ptr [ %v_src, %entry ], [ %vs_pad, %pf_hpad_join ]
  %ry_u  = phi ptr [ %ref_y, %entry ], [ %ry_a, %pf_hpad_join ]
  %ru_u  = phi ptr [ %ref_u, %entry ], [ %ru_a, %pf_hpad_join ]
  %rv_u  = phi ptr [ %ref_v, %entry ], [ %rv_a, %pf_hpad_join ]
  %gy_u  = phi ptr [ %gld_y, %entry ], [ %gy_a, %pf_hpad_join ]
  %gu_u  = phi ptr [ %gld_u, %entry ], [ %gu_a, %pf_hpad_join ]
  %gv_u  = phi ptr [ %gld_v, %entry ], [ %gv_a, %pf_hpad_join ]
  %yr_u  = phi ptr [ %y_rec, %entry ], [ %yr_a, %pf_hpad_join ]
  %ur_u  = phi ptr [ %u_rec, %entry ], [ %ur_a, %pf_hpad_join ]
  %vr_u  = phi ptr [ %v_rec, %entry ], [ %vr_a, %pf_hpad_join ]
  %mi_cnt = mul i32 %mir, %mic
  %mi_sz0 = zext i32 %mi_cnt to i64
  %mi_sz  = shl i64 %mi_sz0, 4
  %mig    = call ptr @malloc(i64 %mi_sz)
  call void @llvm.memset.p0.i64(ptr align 8 %mig, i8 0, i64 %mi_sz, i1 false)
  %rmv_eo = mul i64 %mi_sz0, 14
  %rmv_eb = shl i64 %mi_sz0, 1
  %rmv_ep = getelementptr inbounds i8, ptr %mig, i64 %rmv_eo
  call void @llvm.memset.p0.i64(ptr align 2 %rmv_ep, i8 -128, i64 %rmv_eb, i1 false)

  %n_td = call i64 @avm_v15_write_td_obu(ptr %out_buf)
  %pf_cap = sub i64 %out_cap, %n_td
  %pf_tmp = call ptr @malloc(i64 %pf_cap)
  %has_g_rm = icmp ne ptr %gld_y, null
  ; Estimate wide-range [-128..+128] x [-96..+96] global pan seeds for ref0 & ref1 (~0.1ms)!
  call void @enc_est_global_mv(ptr %y_src, ptr %ref_y, i32 %w, i32 %h, ptr @enc_gm0_r, ptr @enc_gm0_c)
  br i1 %has_g_rm, label %est_gm1_go, label %est_gm1_z
est_gm1_go:
  call void @enc_est_global_mv(ptr %y_src, ptr %gld_y, i32 %w, i32 %h, ptr @enc_gm1_r, ptr @enc_gm1_c)
  br label %est_gm_done
est_gm1_z:
  store i32 0, ptr @enc_gm1_r, align 4
  store i32 0, ptr @enc_gm1_c, align 4
  br label %est_gm_done
est_gm_done:
  br i1 %need_hp, label %gpu_me_skip, label %gpu_me_try
gpu_me_try:
  %gpu_me_r = call i32 @ironav2_metal_me_prepare(ptr %ys_u, ptr %ry_u, ptr %gy_u, i32 %w, i32 %h)
  br label %gpu_me_done
gpu_me_skip:
  br label %gpu_me_done
gpu_me_done:
  %gpu_me_own = phi i32 [ %gpu_me_r, %gpu_me_try ], [ 0, %gpu_me_skip ]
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
  store i32 %h_pad_p,    ptr %em_p23, align 4
  store i32 %mir,        ptr %em_p24, align 4
  store i32 %mic,        ptr %em_p25, align 4
  %em_epk = load i32, ptr @enc_expl_pack, align 4
  %em_enr = and i32 %em_epk, 15
  %em_ex  = icmp ne i32 %em_enr, 0
  br i1 %em_ex, label %em_ref_ex, label %em_ref_im
em_ref_ex:
  call void @avm_set_explicit_refs(ptr %em_ctx0, i32 %em_epk)
  br label %em_ref_done
em_ref_im:
  call void @avm_rank_ref_frames(ptr %em_ctx0)
  br label %em_ref_done
em_ref_done:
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
  ; Estimate Normative AV2 ROT_ZOOM Global Motion for ref0 & ref1 (stored at slots rf_last & rf_gld!)
  %gm_nref_f = phi i32 [ 1, %enc_mfmv_off ], [ %em_nr, %em_ref_done ]
  %gm_nr_epk = load i32, ptr @enc_expl_pack, align 4
  %gm_nr_ex  = and i32 %gm_nr_epk, 15
  %gm_nr_uex = icmp sgt i32 %gm_nr_ex, 0
  %gm_nr_fb  = select i1 %has_g_rm, i32 2, i32 1
  %gm_nr_im0 = call i32 @llvm.smax.i32(i32 %gm_nref_f, i32 %gm_nr_fb)
  %gm_nr_fin = select i1 %gm_nr_uex, i32 %gm_nr_ex, i32 %gm_nr_im0
  store i32 %gm_nr_fin, ptr @enc_gmv_nref, align 4
  call void @llvm.memset.p0.i64(ptr align 4 @enc_gmv_type, i8 0, i64 28,  i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 @enc_gmv_mat,  i8 0, i64 168, i1 false)
  call void @llvm.memset.p0.i64(ptr align 2 @enc_gmv_abcd, i8 0, i64 56,  i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 @enc_gmv_aff,  i8 0, i64 28,  i1 false)
  call void @llvm.memset.p0.i64(ptr align 4 @enc_gmv_wok,  i8 0, i64 28,  i1 false)
  br label %gm_id_lp
gm_id_lp:
  %gii = phi i32 [ 0, %enc_mfmv_rdy ], [ %giin, %gm_id_lp ]
  %gio = mul i32 %gii, 6
  %gi2 = add i32 %gio, 2
  %gi5 = add i32 %gio, 5
  %gi26 = zext i32 %gi2 to i64
  %gi56 = zext i32 %gi5 to i64
  %pgi2 = getelementptr inbounds [42 x i32], ptr @enc_gmv_mat, i64 0, i64 %gi26
  %pgi5 = getelementptr inbounds [42 x i32], ptr @enc_gmv_mat, i64 0, i64 %gi56
  store i32 65536, ptr %pgi2, align 4
  store i32 65536, ptr %pgi5, align 4
  %giin = add nuw nsw i32 %gii, 1
  %giic = icmp slt i32 %giin, 7
  br i1 %giic, label %gm_id_lp, label %gm_est_r0
gm_est_r0:
  %gm_rf0   = and i32 %gld_is_r0, 1
  %gm_rf1   = xor i32 %gm_rf0, 1
  %gm_rf0_6 = zext i32 %gm_rf0 to i64
  %gm_rf1_6 = zext i32 %gm_rf1 to i64
  %gm_m0o   = mul i32 %gm_rf0, 6
  %gm_m0o6  = zext i32 %gm_m0o to i64
  %gm_a0o   = shl i32 %gm_rf0, 2
  %gm_a0o6  = zext i32 %gm_a0o to i64
  %gm_i0r   = load i32, ptr @enc_gm0_r, align 4
  %gm_i0c   = load i32, ptr @enc_gm0_c, align 4
  %p_gm0m   = getelementptr inbounds [42 x i32], ptr @enc_gmv_mat,  i64 0, i64 %gm_m0o6
  %p_gm0a   = getelementptr inbounds [28 x i16], ptr @enc_gmv_abcd, i64 0, i64 %gm_a0o6
  %p_gm0f   = getelementptr inbounds [7 x i32],  ptr @enc_gmv_aff,  i64 0, i64 %gm_rf0_6
  %gm0_t    = call i32 @enc_est_global_rotzoom(ptr %y_src, ptr %ref_y, i32 %w, i32 %h, i32 %gm_i0r, i32 %gm_i0c, ptr %p_gm0m, ptr %p_gm0a, ptr %p_gm0f)
  %p_gm0t   = getelementptr inbounds [7 x i32], ptr @enc_gmv_type, i64 0, i64 %gm_rf0_6
  %p_gm0w   = getelementptr inbounds [7 x i32], ptr @enc_gmv_wok,  i64 0, i64 %gm_rf0_6
  store i32 %gm0_t, ptr %p_gm0t, align 4
  %gm0_ok0  = icmp sgt i32 %gm0_t, 1
  %gm0_ok   = zext i1 %gm0_ok0 to i32
  store i32 %gm0_ok, ptr %p_gm0w, align 4
  %gm_can1  = icmp slt i32 %gm_rf1, %gm_nr_fin
  %gm_do1   = and i1 %has_g_rm, %gm_can1
  br i1 %gm_do1, label %gm_est_r1, label %gm_est_done
gm_est_r1:
  %gm_m1o   = mul i32 %gm_rf1, 6
  %gm_m1o6  = zext i32 %gm_m1o to i64
  %gm_a1o   = shl i32 %gm_rf1, 2
  %gm_a1o6  = zext i32 %gm_a1o to i64
  %gm_i1r   = load i32, ptr @enc_gm1_r, align 4
  %gm_i1c   = load i32, ptr @enc_gm1_c, align 4
  %p_gm1m   = getelementptr inbounds [42 x i32], ptr @enc_gmv_mat,  i64 0, i64 %gm_m1o6
  %p_gm1a   = getelementptr inbounds [28 x i16], ptr @enc_gmv_abcd, i64 0, i64 %gm_a1o6
  %p_gm1f   = getelementptr inbounds [7 x i32],  ptr @enc_gmv_aff,  i64 0, i64 %gm_rf1_6
  %gm1_t    = call i32 @enc_est_global_rotzoom(ptr %y_src, ptr %gld_y, i32 %w, i32 %h, i32 %gm_i1r, i32 %gm_i1c, ptr %p_gm1m, ptr %p_gm1a, ptr %p_gm1f)
  %p_gm1t   = getelementptr inbounds [7 x i32], ptr @enc_gmv_type, i64 0, i64 %gm_rf1_6
  %p_gm1w   = getelementptr inbounds [7 x i32], ptr @enc_gmv_wok,  i64 0, i64 %gm_rf1_6
  store i32 %gm1_t, ptr %p_gm1t, align 4
  %gm1_ok0  = icmp sgt i32 %gm1_t, 1
  %gm1_ok   = zext i1 %gm1_ok0 to i32
  store i32 %gm1_ok, ptr %p_gm1w, align 4
  br label %gm_est_done
gm_est_done:
  %pf_lr_flt16 = alloca [64 x i8], align 16
  call void @llvm.memset.p0.i64(ptr align 16 %pf_lr_flt16, i8 0, i64 64, i1 false)
  %pf_ref_lrc0 = call i32 @avm_enc_lr_dpb_count()
  %pf_epk_lr   = load i32, ptr @enc_expl_pack, align 4
  %pf_enr_lr   = and i32 %pf_epk_lr, 15
  %pf_has_elr  = icmp ne i32 %pf_enr_lr, 0
  %pf_lrc_cl   = call i32 @llvm.smin.i32(i32 %pf_ref_lrc0, i32 %pf_enr_lr)
  %pf_ref_lrc  = select i1 %pf_has_elr, i32 %pf_lrc_cl, i32 %pf_ref_lrc0

  %h63 = add i32 %h, 63
  %sb_rows = lshr i32 %h63, 6
  %use_mt = icmp sge i32 %sb_rows, 8
  %l2r_e  = select i1 %use_mt, i32 3, i32 0
  %starts_sb = alloca [17 x i32], align 4
  %n_tiles = call i32 @avm_v15_calc_uniform_tiles(i32 %h, i32 6, i32 %l2r_e, ptr %starts_sb)

  %tasks = alloca [8 x %PfTileTask], align 8
  %tids  = alloca [8 x ptr], align 8
  %pf_fctx_s = alloca %AvmEncFrameCtx, align 8
  call void @avm_enc_frame_ctx_save(ptr %pf_fctx_s)
  %t_cap_each = sdiv i64 %pf_cap, 8
  %t_cap_use  = select i1 %use_mt, i64 %t_cap_each, i64 %pf_cap

  br label %init_l

init_l:
  %ti = phi i32 [ 0, %gm_est_done ], [ %tin, %init_next ]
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
  store ptr %ys_u, ptr %f0, align 8
  store ptr %us_u, ptr %f1, align 8
  store ptr %vs_u, ptr %f2, align 8
  store ptr %ry_u, ptr %f3, align 8
  store ptr %ru_u, ptr %f4, align 8
  store ptr %rv_u, ptr %f5, align 8
  store ptr %yr_u, ptr %f6, align 8
  store ptr %ur_u, ptr %f7, align 8
  store ptr %vr_u, ptr %f8, align 8
  store ptr %mig,   ptr %f9, align 8
  store i32 %w,     ptr %f10, align 4
  store i32 %h_pad_p, ptr %f11, align 4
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
  store ptr %gy_u, ptr %f21, align 8
  store ptr %gu_u, ptr %f22, align 8
  store ptr %gv_u, ptr %f23, align 8
  %f24 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 24
  store i32 %gld_is_r0, ptr %f24, align 4
  %f25 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 25
  %f26 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 26
  %f27 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 27
  %f28 = getelementptr inbounds %PfTileTask, ptr %tk, i32 0, i32 28
  store i32 %rdist0, ptr %f25, align 4
  store i32 %rdist1, ptr %f26, align 4
  store i32 %ref_mode, ptr %f27, align 4
  store ptr %pf_fctx_s, ptr %f28, align 8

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
  call void @llvm.memcpy.p0.p0.i64(ptr align 2 %cdf_snap, ptr align 2 %cdf_next, i64 20176, i1 false)
  br label %concat_go
concat_go:
  ; Run exact AV2 spec in-loop deblocking (with per-SB delta_q & base_uvac_dq=-4!) + CDEF + NS_WIENER BEFORE writing frame header!
  %db_qt0  = call i32 @avm_v15_lpf_q_thresh(i32 %base_q)
  %db_st0  = call i32 @avm_v15_lpf_side_thresh(i32 %base_q)
  %db_uvq0 = sub i32 %base_q, 4
  %db_uvq1 = call i32 @llvm.smax.i32(i32 %db_uvq0, i32 1)
  %db_qnz_0 = icmp ne i32 %base_q, 0
  %db_uvq  = select i1 %db_qnz_0, i32 %db_uvq1, i32 0
  %db_qtu0 = call i32 @avm_v15_lpf_q_thresh(i32 %db_uvq)
  %db_stu0 = call i32 @avm_v15_lpf_side_thresh(i32 %db_uvq)
  %db_idq_p = load ptr, ptr @avm_inter_dq_map, align 8
  %db_idq_0 = icmp ne ptr %db_idq_p, null
  %db_idq   = and i1 %db_idq_0, %db_qnz_0
  %db_qt    = select i1 %db_idq, i32 -1000, i32 %db_qt0
  %db_st    = select i1 %db_idq, i32 1,     i32 %db_st0
  %db_qtu   = select i1 %db_idq, i32 -996,  i32 %db_qtu0
  %db_stu   = select i1 %db_idq, i32 1,     i32 %db_stu0
  %uv_h_db = lshr i32 %h_pad_p, 1
  %has_mtp = icmp ne ptr %mt_pool, null
  br i1 %has_mtp, label %db_par, label %db_seq
db_par:
  call void @avm_mt_deblock(ptr %mt_pool, ptr %yr_u, ptr %ur_u, ptr %vr_u, i32 %w, i32 %uvs, i32 %w, i32 %h_pad_p, i32 %uvs, i32 %uv_h_db, i32 1, i32 1, i32 1, i32 1, i32 %db_qt, i32 %db_st, i32 %db_qt, i32 %db_st, i32 %db_qtu, i32 %db_stu, i32 %db_qtu, i32 %db_stu, ptr %mig, i32 %mic, i32 %mir)
  br label %db_done
db_seq:
  call void @avm_v15_deblock_plane_8bit(ptr %yr_u, i32 %w,   i32 %w,   i32 %h_pad_p, i32 0, i32 1, i32 1, i32 %db_qt,  i32 %db_st,  i32 %db_qt,  i32 %db_st,  ptr %mig, i32 %mic, i32 %mir)
  call void @avm_v15_deblock_plane_8bit(ptr %ur_u, i32 %uvs, i32 %uvs, i32 %uv_h_db, i32 1, i32 1, i32 1, i32 %db_qtu, i32 %db_stu, i32 %db_qtu, i32 %db_stu, ptr %mig, i32 %mic, i32 %mir)
  call void @avm_v15_deblock_plane_8bit(ptr %vr_u, i32 %uvs, i32 %uvs, i32 %uv_h_db, i32 2, i32 1, i32 1, i32 %db_qtu, i32 %db_stu, i32 %db_qtu, i32 %db_stu, ptr %mig, i32 %mic, i32 %mir)
  br label %db_done
db_done:
  %pf_w64    = zext i32 %w to i64
  %pf_h64    = zext i32 %h_pad_p to i64
  %pf_y_sz   = mul i64 %pf_w64, %pf_h64
  %pf_uv_sz0 = lshr i64 %pf_y_sz, 2
  %pf_uv_20  = shl i64 %pf_uv_sz0, 1
  %pf_yuv_sz = add i64 %pf_y_sz, %pf_uv_20
  %pf_cd_pk  = call i32 @avm_v15_calc_cdef_lvl(i32 %base_q)
  %pf_cd_yl  = and i32 %pf_cd_pk, 63
  %pf_cd_ul0 = lshr i32 %pf_cd_pk, 8
  %pf_cd_ul  = and i32 %pf_cd_ul0, 63
  %pf_qnz    = icmp ne i32 %base_q, 0
  %pf_cd_nz  = icmp ne i32 %pf_cd_pk, 0
  %pf_sv_lpf = and i1 %pf_qnz, %pf_cd_nz
  br i1 %pf_sv_lpf, label %pf_cp_lpf, label %pf_no_lpf
pf_cp_lpf:
  %pf_lpf_b  = call ptr @malloc(i64 %pf_yuv_sz)
  %pf_lpf_ub = getelementptr inbounds i8, ptr %pf_lpf_b, i64 %pf_y_sz
  %pf_lpf_vb = getelementptr inbounds i8, ptr %pf_lpf_ub, i64 %pf_uv_sz0
  call void @avm_v15_copy_lr_lpf_rows(ptr %pf_lpf_b, ptr %yr_u, i32 %w, i32 %h_pad_p)
  call void @avm_v15_copy_lr_lpf_rows_uv(ptr %pf_lpf_ub, ptr %ur_u, i32 %uvs, i32 %uv_h_db)
  call void @avm_v15_copy_lr_lpf_rows_uv(ptr %pf_lpf_vb, ptr %vr_u, i32 %uvs, i32 %uv_h_db)
  br label %pf_run_cd
pf_no_lpf:
  br label %pf_run_cd
pf_run_cd:
  %pf_lpf_u  = phi ptr [ %pf_lpf_b, %pf_cp_lpf ], [ %yr_u, %pf_no_lpf ]
  %pf_lpf_uu = phi ptr [ %pf_lpf_ub, %pf_cp_lpf ], [ %ur_u, %pf_no_lpf ]
  %pf_lpf_vu = phi ptr [ %pf_lpf_vb, %pf_cp_lpf ], [ %vr_u, %pf_no_lpf ]
  br i1 %pf_cd_nz, label %pf_cd_go, label %cd_done
pf_cd_go:
  br i1 %has_mtp, label %cd_par, label %cd_seq
cd_par:
  call void @avm_mt_cdef(ptr %mt_pool, ptr %yr_u, i32 %w, ptr %ur_u, ptr %vr_u, i32 %uvs, i32 %w, i32 %h_pad_p, i32 5, i32 %pf_cd_yl, i32 %pf_cd_ul, ptr null, ptr null, ptr null, ptr %mig, i32 %mic)
  br label %cd_done
cd_seq:
  %pf_uv_sz  = lshr i64 %pf_y_sz, 2
  %pf_uv_2   = shl i64 %pf_uv_sz, 1
  %pf_sc_sz  = add i64 %pf_y_sz, %pf_uv_2
  %pf_sc     = call ptr @malloc(i64 %pf_sc_sz)
  %pf_su     = getelementptr inbounds i8, ptr %pf_sc, i64 %pf_y_sz
  %pf_sv     = getelementptr inbounds i8, ptr %pf_su, i64 %pf_uv_sz
  call void @avm_v15_cdef_frame_mt(ptr %yr_u, i32 %w, ptr %ur_u, ptr %vr_u, i32 %uvs, i32 %w, i32 %h_pad_p, i32 5, i32 %pf_cd_yl, i32 %pf_cd_ul, ptr %pf_sc, ptr %pf_su, ptr %pf_sv, ptr %mig, i32 %mic)
  call void @free(ptr %pf_sc)
  br label %cd_done
cd_done:
  br i1 %pf_qnz, label %pf_do_lr, label %pf_lr_done
pf_do_lr:
  %pf_has_tr = icmp sgt i32 %n_tiles, 1
  %pf_tr_ptr = select i1 %pf_has_tr, ptr %starts_sb, ptr null
  ; Solve & apply Chroma U/V NS_WIENER BEFORE Luma NS_WIENER (reads post-CDEF / pre-LR luma!)
  %pf_fltu   = getelementptr inbounds [64 x i8], ptr %pf_lr_flt16, i64 0, i64 16
  %pf_fltv   = getelementptr inbounds [64 x i8], ptr %pf_lr_flt16, i64 0, i64 34
  %pf_has_u  = call i32 @avm_v15_ns_wiener_solve_uv_8bit(ptr %us_u, ptr %ur_u, ptr %yr_u, i32 %uvs, i32 %w, i32 %uvs, i32 %uv_h_db, ptr %pf_fltu)
  %pf_has_v  = call i32 @avm_v15_ns_wiener_solve_uv_8bit(ptr %vs_u, ptr %vr_u, ptr %yr_u, i32 %uvs, i32 %w, i32 %uvs, i32 %uv_h_db, ptr %pf_fltv)
  %pf_uv_any = or i32 %pf_has_u, %pf_has_v
  %pf_uv_nz  = icmp ne i32 %pf_uv_any, 0
  br i1 %pf_uv_nz, label %pf_lr_uv_go, label %pf_do_lr_y
pf_lr_uv_go:
  %pf_u_nz   = icmp ne i32 %pf_has_u, 0
  br i1 %pf_u_nz, label %pf_apply_u, label %pf_chk_v
pf_apply_u:
  br i1 %has_mtp, label %pf_u_par, label %pf_u_seq
pf_u_par:
  call void @avm_mt_lr_uv(ptr %mt_pool, ptr %ur_u, ptr %pf_lpf_uu, ptr null, ptr %yr_u, ptr %pf_lpf_u, i32 %uvs, i32 %w, i32 %uvs, i32 %uv_h_db, ptr %pf_fltu, ptr null, i32 8, ptr %pf_tr_ptr, i32 %n_tiles)
  br label %pf_chk_v
pf_u_seq:
  %pf_u_dst = call ptr @malloc(i64 %pf_uv_sz0)
  call void @avm_v15_ns_wiener_frame_uv_8bit(ptr %ur_u, ptr %pf_lpf_uu, ptr %pf_u_dst, ptr %yr_u, ptr %pf_lpf_u, i32 %uvs, i32 %w, i32 %uvs, i32 %uv_h_db, ptr %pf_fltu, ptr null, i32 8, ptr %pf_tr_ptr, i32 %n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ur_u, ptr align 1 %pf_u_dst, i64 %pf_uv_sz0, i1 false)
  call void @free(ptr %pf_u_dst)
  br label %pf_chk_v
pf_chk_v:
  %pf_v_nz   = icmp ne i32 %pf_has_v, 0
  br i1 %pf_v_nz, label %pf_apply_v, label %pf_do_lr_y
pf_apply_v:
  br i1 %has_mtp, label %pf_v_par, label %pf_v_seq
pf_v_par:
  call void @avm_mt_lr_uv(ptr %mt_pool, ptr %vr_u, ptr %pf_lpf_vu, ptr null, ptr %yr_u, ptr %pf_lpf_u, i32 %uvs, i32 %w, i32 %uvs, i32 %uv_h_db, ptr %pf_fltv, ptr null, i32 8, ptr %pf_tr_ptr, i32 %n_tiles)
  br label %pf_do_lr_y
pf_v_seq:
  %pf_v_dst = call ptr @malloc(i64 %pf_uv_sz0)
  call void @avm_v15_ns_wiener_frame_uv_8bit(ptr %vr_u, ptr %pf_lpf_vu, ptr %pf_v_dst, ptr %yr_u, ptr %pf_lpf_u, i32 %uvs, i32 %w, i32 %uvs, i32 %uv_h_db, ptr %pf_fltv, ptr null, i32 8, ptr %pf_tr_ptr, i32 %n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %vr_u, ptr align 1 %pf_v_dst, i64 %pf_uv_sz0, i1 false)
  call void @free(ptr %pf_v_dst)
  br label %pf_do_lr_y
pf_do_lr_y:
  %pf_loy = load ptr, ptr @avm_lr_orig_y, align 8
  %pf_hloy = icmp ne ptr %pf_loy, null
  %pf_lsrc = select i1 %pf_hloy, ptr %pf_loy, ptr %ys_u
  %pf_has_lr = call i32 @avm_v15_ns_wiener_solve_y_8bit(ptr %pf_lsrc, ptr %yr_u, i32 %w, i32 %w, i32 %h_pad_p, ptr %pf_lr_flt16)
  %pf_lr_nz  = icmp ne i32 %pf_has_lr, 0
  br i1 %pf_lr_nz, label %pf_apply_lr, label %pf_lr_pack
pf_apply_lr:
  br i1 %has_mtp, label %pf_lr_par, label %pf_lr_seq
pf_lr_par:
  call void @avm_mt_lr(ptr %mt_pool, ptr %yr_u, ptr %pf_lpf_u, ptr null, i32 %w, i32 %w, i32 %h_pad_p, ptr %pf_lr_flt16, ptr null, i32 9, ptr %pf_tr_ptr, i32 %n_tiles)
  br label %pf_lr_pack
pf_lr_seq:
  %pf_lr_dst = call ptr @malloc(i64 %pf_y_sz)
  call void @avm_v15_ns_wiener_frame_y_8bit(ptr %yr_u, ptr %pf_lpf_u, ptr %pf_lr_dst, i32 %w, i32 %w, i32 %h_pad_p, ptr %pf_lr_flt16, ptr null, i32 9, ptr %pf_tr_ptr, i32 %n_tiles)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %yr_u, ptr align 1 %pf_lr_dst, i64 %pf_y_sz, i1 false)
  call void @free(ptr %pf_lr_dst)
  br label %pf_lr_pack
pf_lr_pack:
  %pf_u_sh  = shl i32 %pf_has_u, 1
  %pf_v_sh  = shl i32 %pf_has_v, 2
  %pf_lr_m0 = or i32 %pf_has_lr, %pf_u_sh
  %pf_lr_m  = or i32 %pf_lr_m0, %pf_v_sh
  br label %pf_lr_done
pf_lr_done:
  %pf_lr_f = phi i32 [ 0, %cd_done ], [ %pf_lr_m, %pf_lr_pack ]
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
  %em_g90 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx1, i32 0, i32 90, i64 0
  %em_g91 = getelementptr inbounds %AvmInterCtx, ptr %em_ctx1, i32 0, i32 91, i64 0
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %em_g90, ptr align 4 @enc_gmv_type, i64 28,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %em_g91, ptr align 4 @enc_gmv_mat,  i64 168, i1 false)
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
  br i1 %need_hp, label %free_pf_hpad, label %ret_pf_total

free_pf_hpad:
  call void @free(ptr %ys_u)
  call void @free(ptr %us_u)
  call void @free(ptr %vs_u)
  %pf_rec_is_pad_f = icmp ne i32 %rec_pad, 0
  br i1 %pf_rec_is_pad_f, label %ret_pf_total, label %free_pf_ref_rec

free_pf_ref_rec:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %y_rec, ptr align 1 %yr_u, i64 %ysz_p, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %u_rec, ptr align 1 %ur_u, i64 %uvsz_p, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %v_rec, ptr align 1 %vr_u, i64 %uvsz_p, i1 false)
  call void @free(ptr %ry_u)
  call void @free(ptr %ru_u)
  call void @free(ptr %rv_u)
  call void @free(ptr %gy_u)
  call void @free(ptr %gu_u)
  call void @free(ptr %gv_u)
  call void @free(ptr %pf_rec_pad_ptr)
  br label %ret_pf_total

ret_pf_total:
  %gpu_me_clr = icmp ne i32 %gpu_me_own, 0
  br i1 %gpu_me_clr, label %do_gpu_clr, label %skip_gpu_clr
do_gpu_clr:
  call void @ironav2_metal_me_clear()
  br label %skip_gpu_clr
skip_gpu_clr:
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
@mctf_wy_lut = private constant [16 x i32] [ i32 14, i32 13, i32 12, i32 10, i32 8, i32 6, i32 4, i32 2, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0 ], align 16
@mctf_wc_lut = private constant [16 x i32] [ i32 12, i32 10, i32 8, i32 6, i32 4, i32 2, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0 ], align 16

; Compute per-64x64-SB Spatial Variance AQ (VAQ) delta_q map for Anchor frames (KF / L1 / L2)
; Low-variance smooth/edge SBs get -4/-8/-12 QP (massive SSIM & PSNR boost);
; high-variance chaotic texture SBs get +4/+8/+12 QP (saves bits without visual loss).
define void @avm_v15_compute_vaq_dq_map(ptr %y_src, i32 %w, i32 %h, i32 %strength, ptr %dq_out) {
entry:
  %w64 = zext i32 %w to i64
  %wp63 = add i32 %w, 63
  %hp63 = add i32 %h, 63
  %sbc_tot = lshr i32 %wp63, 6
  %sbr_tot = lshr i32 %hp63, 6
  %nsb = mul i32 %sbr_tot, %sbc_tot
  %nsb_ok = icmp sgt i32 %nsb, 0
  br i1 %nsb_ok, label %p1_init, label %ret_now
ret_now:
  ret void
p1_init:
  %lv_buf = alloca [4096 x i8], align 16
  br label %p1_r
p1_r:
  %sr = phi i32 [ 0, %p1_init ], [ %sr_n, %p1_re ]
  %sum_lv = phi i32 [ 0, %p1_init ], [ %sum_lv_c, %p1_re ]
  %rd = icmp sge i32 %sr, %sbr_tot
  br i1 %rd, label %p2_init, label %p1_c
p1_c:
  %sc = phi i32 [ 0, %p1_r ], [ %sc_n, %p1_ce ]
  %slv = phi i32 [ %sum_lv, %p1_r ], [ %slv_n, %p1_ce ]
  %cd = icmp sge i32 %sc, %sbc_tot
  br i1 %cd, label %p1_re, label %p1_sb
p1_sb:
  %bx = shl i32 %sc, 6
  %by = shl i32 %sr, 6
  %ex0 = add i32 %bx, 64
  %ey0 = add i32 %by, 64
  %ex = call i32 @llvm.smin.i32(i32 %ex0, i32 %w)
  %ey = call i32 @llvm.smin.i32(i32 %ey0, i32 %h)
  br label %vy
vy:
  %y = phi i32 [ %by, %p1_sb ], [ %yn, %vye ]
  %s1_y = phi i64 [ 0, %p1_sb ], [ %s1_x, %vye ]
  %s2_y = phi i64 [ 0, %p1_sb ], [ %s2_x, %vye ]
  %cn_y = phi i32 [ 0, %p1_sb ], [ %cn_x, %vye ]
  %y64 = zext i32 %y to i64
  %ry_o = mul i64 %y64, %w64
  br label %vx
vx:
  %x = phi i32 [ %bx, %vy ], [ %xn, %vx ]
  %s1_c = phi i64 [ %s1_y, %vy ], [ %s1_x, %vx ]
  %s2_c = phi i64 [ %s2_y, %vy ], [ %s2_x, %vx ]
  %cn_c = phi i32 [ %cn_y, %vy ], [ %cn_x, %vx ]
  %x64 = zext i32 %x to i64
  %po = add i64 %ry_o, %x64
  %pp = getelementptr inbounds i8, ptr %y_src, i64 %po
  %v8 = load i8, ptr %pp, align 1
  %v64 = zext i8 %v8 to i64
  %v2  = mul i64 %v64, %v64
  %s1_x = add i64 %s1_c, %v64
  %s2_x = add i64 %s2_c, %v2
  %cn_x = add i32 %cn_c, 1
  %xn = add i32 %x, 4
  %xc = icmp slt i32 %xn, %ex
  br i1 %xc, label %vx, label %vye
vye:
  %yn = add i32 %y, 4
  %yc = icmp slt i32 %yn, %ey
  br i1 %yc, label %vy, label %vcalc
vcalc:
  %cn64 = zext i32 %cn_x to i64
  %cn_ok = icmp sgt i64 %cn64, 0
  %cn_s  = select i1 %cn_ok, i64 %cn64, i64 1
  %mean  = udiv i64 %s1_x, %cn_s
  %e2    = udiv i64 %s2_x, %cn_s
  %m2    = mul i64 %mean, %mean
  %v0    = sub i64 %e2, %m2
  %v1    = call i64 @llvm.smax.i64(i64 %v0, i64 0)
  %vp16  = add i64 %v1, 16
  %vp32  = trunc i64 %vp16 to i32
  %lz    = call i32 @llvm.ctlz.i32(i32 %vp32, i1 true)
  %lv0   = sub i32 31, %lz
  ; Add fractional bit (half-log2 resolution!) using bit (lv0 - 1) of vp32
  %lvm1  = sub i32 %lv0, 1
  %fbit0 = lshr i32 %vp32, %lvm1
  %fbit  = and i32 %fbit0, 1
  %lv_x2 = shl i32 %lv0, 1
  %lv    = or i32 %lv_x2, %fbit
  %idx0  = mul i32 %sr, %sbc_tot
  %idx   = add i32 %idx0, %sc
  %idx_ok = icmp slt i32 %idx, 4096
  br i1 %idx_ok, label %st_lv, label %p1_ce
st_lv:
  %idx64 = zext i32 %idx to i64
  %plv   = getelementptr inbounds [4096 x i8], ptr %lv_buf, i64 0, i64 %idx64
  %lv8   = trunc i32 %lv to i8
  store i8 %lv8, ptr %plv, align 1
  br label %p1_ce
p1_ce:
  %slv_n = add i32 %slv, %lv
  %sc_n  = add i32 %sc, 1
  br label %p1_c
p1_re:
  %sum_lv_c = phi i32 [ %slv, %p1_c ]
  %sr_n = add i32 %sr, 1
  br label %p1_r

p2_init:
  %avg_lv = sdiv i32 %sum_lv, %nsb
  %lim    = call i32 @llvm.smin.i32(i32 %nsb, i32 4096)
  br label %p2_l
p2_l:
  %i = phi i32 [ 0, %p2_init ], [ %in, %p2_l ]
  %i64 = zext i32 %i to i64
  %pl  = getelementptr inbounds [4096 x i8], ptr %lv_buf, i64 0, i64 %i64
  %l8  = load i8, ptr %pl, align 1
  %lv_i = zext i8 %l8 to i32
  %df  = sub i32 %lv_i, %avg_lv
  %dq0 = mul i32 %df, %strength
  %dq1 = ashr i32 %dq0, 1
  %dq2 = call i32 @llvm.smax.i32(i32 %dq1, i32 -12)
  %dq3 = call i32 @llvm.smin.i32(i32 %dq2, i32 12)
  ; Snap to nearest multiple of 4 (exact delta_q_res = 2!)
  %dq_r = add i32 %dq3, 2
  %dq_4 = and i32 %dq_r, -4
  %dq8  = trunc i32 %dq_4 to i8
  %pd   = getelementptr inbounds i8, ptr %dq_out, i64 %i64
  store i8 %dq8, ptr %pd, align 1
  %in = add i32 %i, 1
  %c2 = icmp slt i32 %in, %lim
  br i1 %c2, label %p2_l, label %done
done:
  ret void
}

; Compute per-64x64-SB Temporal-Persistence (TPL) delta_q map for Keyframe F[f_idx]
; Static background SBs (reused across entire GOP!) get -16/-8 QP; ephemeral moving SBs get +8/+16 QP.
define void @avm_v15_compute_tpl_dq_map(ptr %in_all, i32 %f_idx, i32 %nf, i32 %w, i32 %h, ptr %dq_out) {
entry:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %y_sz = mul i64 %w64, %h64
  %uv_sz = lshr i64 %y_sz, 2
  %uv2 = shl i64 %uv_sz, 1
  %f_sz = add i64 %y_sz, %uv2
  %fi64 = sext i32 %f_idx to i64
  %fo0 = mul i64 %fi64, %f_sz
  %y0  = getelementptr inbounds i8, ptr %in_all, i64 %fo0
  %wp63 = add i32 %w, 63
  %hp63 = add i32 %h, 63
  %sbc_tot = lshr i32 %wp63, 6
  %sbr_tot = lshr i32 %hp63, 6
  br label %r_l
r_l:
  %sr = phi i32 [ 0, %entry ], [ %sr_n, %r_e ]
  %rd = icmp sge i32 %sr, %sbr_tot
  br i1 %rd, label %done, label %c_l
c_l:
  %sc = phi i32 [ 0, %r_l ], [ %sc_n, %c_e ]
  %cd = icmp sge i32 %sc, %sbc_tot
  br i1 %cd, label %r_e, label %c_b
c_b:
  %bx = shl i32 %sc, 6
  %by = shl i32 %sr, 6
  %ex = add i32 %bx, 64
  %ey = add i32 %by, 64
  %ix = icmp sle i32 %ex, %w
  %iy = icmp sle i32 %ey, %h
  %in_b = and i1 %ix, %iy
  br i1 %in_b, label %tpl_k, label %st_z
tpl_k:
  ; Sample 4 future offsets: +1, +2, +4, +8 (step 4 -> 256 samples/SB -> <0.2ms for 1080p!)
  br label %fl
fl:
  %k = phi i32 [ 0, %tpl_k ], [ %kn, %fl_e ]
  %sum_s = phi i32 [ 0, %tpl_k ], [ %sum_n, %fl_e ]
  %cnt_s = phi i32 [ 0, %tpl_k ], [ %cnt_n, %fl_e ]
  %off_f = shl i32 1, %k
  %ft = add i32 %f_idx, %off_f
  %ok_f = icmp slt i32 %ft, %nf
  br i1 %ok_f, label %fl_add, label %fl_e
fl_add:
  %ft64 = sext i32 %ft to i64
  %fto  = mul i64 %ft64, %f_sz
  %yt   = getelementptr inbounds i8, ptr %in_all, i64 %fto
  %sad4 = call i32 @enc_sad_sq_raw(ptr %y0, i32 %w, ptr %yt, i32 %w, i32 %w, i32 %h, i32 %bx, i32 %by, i32 0, i32 0, i32 64, i32 4)
  %s_a  = add i32 %sum_s, %sad4
  %c_a  = add i32 %cnt_s, 1
  br label %fl_e
fl_e:
  %sum_n = phi i32 [ %sum_s, %fl ], [ %s_a, %fl_add ]
  %cnt_n = phi i32 [ %cnt_s, %fl ], [ %c_a, %fl_add ]
  %kn = add i32 %k, 1
  %kc = icmp slt i32 %kn, 4
  br i1 %kc, label %fl, label %fl_done
fl_done:
  %cnz = icmp sgt i32 %cnt_n, 0
  %divc = select i1 %cnz, i32 %cnt_n, i32 1
  %avg_256 = sdiv i32 %sum_n, %divc
  ; avg_256 = 1024 * avg_pixel_diff (SIMD enc_sad_sq_raw(..., 64, 4) sums 16 rows x 64 cols = 1024 px!)
  ; Balanced TPL AQ: static background gets -8/-4 QP (reused 16-60x), fast moving gets +4/+8 QP (no MSE blowup!)
  %c1 = icmp sle i32 %avg_256, 2048
  %c2 = icmp sle i32 %avg_256, 4608
  %c3 = icmp sle i32 %avg_256, 10240
  %c4 = icmp sle i32 %avg_256, 20480
  %d4 = select i1 %c4, i8 4,  i8 8
  %d3 = select i1 %c3, i8 0,  i8 %d4
  %d2 = select i1 %c2, i8 -4, i8 %d3
  %d1 = select i1 %c1, i8 -8, i8 %d2
  br label %st_dq
st_z:
  br label %st_dq
st_dq:
  %dqv = phi i8 [ %d1, %fl_done ], [ 0, %st_z ]
  %idx0 = mul i32 %sr, %sbc_tot
  %idx  = add i32 %idx0, %sc
  %idx64 = zext i32 %idx to i64
  %pdq  = getelementptr inbounds i8, ptr %dq_out, i64 %idx64
  store i8 %dqv, ptr %pdq, align 1
  br label %c_e
c_e:
  %sc_n = add i32 %sc, 1
  br label %c_l
r_e:
  %sr_n = add i32 %sr, 1
  br label %r_l
done:
  ret void
}

; Inter Anchor TPL AQ: bidirectional temporal persistence (-4, -2, +2, +4) -> [-20, -12, 0, +8, +16] QP!
define void @avm_v15_compute_inter_tpl_dq_map(ptr %in_all, i32 %f_idx, i32 %nf, i32 %w, i32 %h, ptr %dq_out) {
entry:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %y_sz = mul i64 %w64, %h64
  %uv_sz = lshr i64 %y_sz, 2
  %uv2 = shl i64 %uv_sz, 1
  %f_sz = add i64 %y_sz, %uv2
  %fi64 = sext i32 %f_idx to i64
  %fo0 = mul i64 %fi64, %f_sz
  %y0  = getelementptr inbounds i8, ptr %in_all, i64 %fo0
  %wp63 = add i32 %w, 63
  %hp63 = add i32 %h, 63
  %sbc_tot = lshr i32 %wp63, 6
  %sbr_tot = lshr i32 %hp63, 6
  %offs = alloca [4 x i32], align 16
  %po0 = getelementptr inbounds [4 x i32], ptr %offs, i64 0, i64 0
  %po1 = getelementptr inbounds [4 x i32], ptr %offs, i64 0, i64 1
  %po2 = getelementptr inbounds [4 x i32], ptr %offs, i64 0, i64 2
  %po3 = getelementptr inbounds [4 x i32], ptr %offs, i64 0, i64 3
  store i32 -4, ptr %po0, align 4
  store i32 -2, ptr %po1, align 4
  store i32  2, ptr %po2, align 4
  store i32  4, ptr %po3, align 4
  br label %r_l
r_l:
  %sr = phi i32 [ 0, %entry ], [ %sr_n, %r_e ]
  %rd = icmp sge i32 %sr, %sbr_tot
  br i1 %rd, label %done, label %c_l
c_l:
  %sc = phi i32 [ 0, %r_l ], [ %sc_n, %c_e ]
  %cd = icmp sge i32 %sc, %sbc_tot
  br i1 %cd, label %r_e, label %c_b
c_b:
  %bx = shl i32 %sc, 6
  %by = shl i32 %sr, 6
  %ex = add i32 %bx, 64
  %ey = add i32 %by, 64
  %ix = icmp sle i32 %ex, %w
  %iy = icmp sle i32 %ey, %h
  %in_b = and i1 %ix, %iy
  br i1 %in_b, label %tpl_k, label %st_z
tpl_k:
  br label %fl
fl:
  %k = phi i32 [ 0, %tpl_k ], [ %kn, %fl_e ]
  %sum_s = phi i32 [ 0, %tpl_k ], [ %sum_n, %fl_e ]
  %cnt_s = phi i32 [ 0, %tpl_k ], [ %cnt_n, %fl_e ]
  %k64 = zext i32 %k to i64
  %pok = getelementptr inbounds [4 x i32], ptr %offs, i64 0, i64 %k64
  %off_f = load i32, ptr %pok, align 4
  %ft = add i32 %f_idx, %off_f
  %ok_lo = icmp sge i32 %ft, 0
  %ok_hi = icmp slt i32 %ft, %nf
  %ok_f  = and i1 %ok_lo, %ok_hi
  br i1 %ok_f, label %fl_add, label %fl_e
fl_add:
  %ft64 = sext i32 %ft to i64
  %fto  = mul i64 %ft64, %f_sz
  %yt   = getelementptr inbounds i8, ptr %in_all, i64 %fto
  %sad4 = call i32 @enc_sad_sq_raw(ptr %y0, i32 %w, ptr %yt, i32 %w, i32 %w, i32 %h, i32 %bx, i32 %by, i32 0, i32 0, i32 64, i32 4)
  %s_a  = add i32 %sum_s, %sad4
  %c_a  = add i32 %cnt_s, 1
  br label %fl_e
fl_e:
  %sum_n = phi i32 [ %sum_s, %fl ], [ %s_a, %fl_add ]
  %cnt_n = phi i32 [ %cnt_s, %fl ], [ %c_a, %fl_add ]
  %kn = add i32 %k, 1
  %kc = icmp slt i32 %kn, 4
  br i1 %kc, label %fl, label %fl_done
fl_done:
  %cnz = icmp sgt i32 %cnt_n, 0
  %divc = select i1 %cnz, i32 %cnt_n, i32 1
  %avg_s = sdiv i32 %sum_n, %divc
  ; Persistent static/slow-panning SBs get strong negative delta_q (-20/-12), fast moving gets +8/+16!
  %c1 = icmp sle i32 %avg_s, 2048
  %c2 = icmp sle i32 %avg_s, 5120
  %c3 = icmp sle i32 %avg_s, 11264
  %c4 = icmp sle i32 %avg_s, 22528
  %d4 = select i1 %c4, i8 8,   i8 16
  %d3 = select i1 %c3, i8 0,   i8 %d4
  %d2 = select i1 %c2, i8 -12, i8 %d3
  %d1 = select i1 %c1, i8 -20, i8 %d2
  br label %st_dq
st_z:
  br label %st_dq
st_dq:
  %dqv = phi i8 [ %d1, %fl_done ], [ 0, %st_z ]
  %idx0 = mul i32 %sr, %sbc_tot
  %idx  = add i32 %idx0, %sc
  %idx64 = zext i32 %idx to i64
  %pdq  = getelementptr inbounds i8, ptr %dq_out, i64 %idx64
  store i8 %dqv, ptr %pdq, align 1
  br label %c_e
c_e:
  %sc_n = add i32 %sc, 1
  br label %c_l
r_e:
  %sr_n = add i32 %sr, 1
  br label %r_l
done:
  ret void
}

; Fast 0.5ms lookahead: MC-aligned temporal correlation (avg best-MV |F[0] - F[min(8,nf-1)]| in Q0 pixels)
; Low (<=7): high temporal reuse (deep B-pyramid QP ladder); High (>=15): turbulent/chaotic (flat QP ladder!)
define i32 @avm_v15_estimate_gop_corr(ptr %in_all, i32 %nf, i32 %w, i32 %h) {
entry:
  %lt2 = icmp slt i32 %nf, 2
  br i1 %lt2, label %ret0, label %go
ret0:
  ret i32 0
go:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %y_sz = mul i64 %w64, %h64
  %uv_sz = lshr i64 %y_sz, 2
  %uv2 = shl i64 %uv_sz, 1
  %f_sz = add i64 %y_sz, %uv2
  %nfm1 = sub i32 %nf, 1
  %f_t  = call i32 @llvm.smin.i32(i32 8, i32 %nfm1)
  %ft64 = zext i32 %f_t to i64
  %ft_o = mul i64 %ft64, %f_sz
  %yt   = getelementptr inbounds i8, ptr %in_all, i64 %ft_o
  %wlim = sub i32 %w, 128
  %hlim = sub i32 %h, 128
  br label %yl
yl:
  %y = phi i32 [ 128, %go ], [ %yn, %ye ]
  %sum_y = phi i64 [ 0, %go ], [ %sum_x, %ye ]
  %cnt_y = phi i64 [ 0, %go ], [ %cnt_x, %ye ]
  %yd = icmp sgt i32 %y, %hlim
  br i1 %yd, label %fin, label %xl
xl:
  %x = phi i32 [ 128, %yl ], [ %xn, %x_end ]
  %sum_c = phi i64 [ %sum_y, %yl ], [ %sum_x, %x_end ]
  %cnt_c = phi i64 [ %cnt_y, %yl ], [ %cnt_x, %x_end ]
  br label %dy_l
dy_l:
  %dy = phi i32 [ -32, %xl ], [ %dyn, %dy_e ]
  %best_y = phi i32 [ 2147483647, %xl ], [ %best_x, %dy_e ]
  %bdx_y  = phi i32 [ 0, %xl ], [ %bdx_x, %dy_e ]
  %bdy_y  = phi i32 [ 0, %xl ], [ %bdy_x, %dy_e ]
  br label %dx_l
dx_l:
  %dx = phi i32 [ -64, %dy_l ], [ %dxn, %dx_l ]
  %best_c = phi i32 [ %best_y, %dy_l ], [ %best_x, %dx_l ]
  %bdx_c  = phi i32 [ %bdx_y, %dy_l ], [ %bdx_x, %dx_l ]
  %bdy_c  = phi i32 [ %bdy_y, %dy_l ], [ %bdy_x, %dx_l ]
  %s = call i32 @enc_sad_sq_raw(ptr %in_all, i32 %w, ptr %yt, i32 %w, i32 %w, i32 %h, i32 %x, i32 %y, i32 %dx, i32 %dy, i32 64, i32 4)
  %s_bt   = icmp slt i32 %s, %best_c
  %best_x = select i1 %s_bt, i32 %s,  i32 %best_c
  %bdx_x  = select i1 %s_bt, i32 %dx, i32 %bdx_c
  %bdy_x  = select i1 %s_bt, i32 %dy, i32 %bdy_c
  %dxn = add i32 %dx, 16
  %dxc = icmp sle i32 %dxn, 64
  br i1 %dxc, label %dx_l, label %dy_e
dy_e:
  %dyn = add i32 %dy, 16
  %dyc = icmp sle i32 %dyn, 32
  br i1 %dyc, label %dy_l, label %rf_y
rf_y:
  %rdy = phi i32 [ -4, %dy_e ], [ %rdyn, %rf_ye ]
  %rbest_y = phi i32 [ %best_x, %dy_e ], [ %rbest_x, %rf_ye ]
  %cy_r = add i32 %bdy_x, %rdy
  br label %rf_x
rf_x:
  %rdx = phi i32 [ -4, %rf_y ], [ %rdxn, %rf_x ]
  %rbest_c = phi i32 [ %rbest_y, %rf_y ], [ %rbest_x, %rf_x ]
  %cx_r = add i32 %bdx_x, %rdx
  %sr = call i32 @enc_sad_sq_raw(ptr %in_all, i32 %w, ptr %yt, i32 %w, i32 %w, i32 %h, i32 %x, i32 %y, i32 %cx_r, i32 %cy_r, i32 64, i32 4)
  %rbest_x = call i32 @llvm.smin.i32(i32 %rbest_c, i32 %sr)
  %rdxn = add i32 %rdx, 2
  %rdxc = icmp sle i32 %rdxn, 4
  br i1 %rdxc, label %rf_x, label %rf_ye
rf_ye:
  %rdyn = add i32 %rdy, 2
  %rdyc = icmp sle i32 %rdyn, 4
  br i1 %rdyc, label %rf_y, label %x_end
x_end:
  ; enc_sad_sq_raw(..., 64, 4) returns exact full-area 4096-px SAD!
  %s64 = zext i32 %rbest_x to i64
  %sum_x = add i64 %sum_c, %s64
  %cnt_x = add i64 %cnt_c, 4096
  %xn = add i32 %x, 256
  %xc = icmp sle i32 %xn, %wlim
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add i32 %y, 256
  br label %yl
fin:
  %cnz = icmp sgt i64 %cnt_y, 0
  %div = select i1 %cnz, i64 %cnt_y, i64 1
  %avg = udiv i64 %sum_y, %div
  %r32 = trunc i64 %avg to i32
  ret i32 %r32
}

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
  %nbs = alloca [6 x i32], align 16
  %is0 = icmp eq i32 %cur_f, 0
  %cm2 = sub i32 %cur_f, 2
  %cm1 = sub i32 %cur_f, 1
  %cp1 = add i32 %cur_f, 1
  %cp2 = add i32 %cur_f, 2
  %nb0 = select i1 %is0, i32 1, i32 %cm2
  %nb1 = select i1 %is0, i32 2, i32 %cm1
  %nb2 = select i1 %is0, i32 3, i32 %cp1
  %nb3 = select i1 %is0, i32 4, i32 %cp2
  %pnb0 = getelementptr inbounds [6 x i32], ptr %nbs, i64 0, i64 0
  %pnb1 = getelementptr inbounds [6 x i32], ptr %nbs, i64 0, i64 1
  %pnb2 = getelementptr inbounds [6 x i32], ptr %nbs, i64 0, i64 2
  %pnb3 = getelementptr inbounds [6 x i32], ptr %nbs, i64 0, i64 3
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
  %pnbi = getelementptr inbounds [6 x i32], ptr %nbs, i64 0, i64 %ni64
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
  %s0_st = icmp sle i32 %s0, 160
  br i1 %s0_st, label %nb_mc, label %nb_search
nb_search:
  %sme = call i32 @enc_me_search_sq(ptr %src_y, ptr %nb_y, i32 %w, i32 %w, i32 %h, i32 %bx, i32 %by, i32 0, i32 0, i32 16, i32 0, ptr %pmvr, ptr %pmvc)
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
