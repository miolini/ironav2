; IronAV2 — Pure LLVM 23 IR Multi-Threaded Parallel AV2 Decoder Engine
; Provides:
;   1. Within-frame lock-free atomic work-stealing pthread worker pool (%AvmMtPool)
;      for parallel MC + IDCT/IDTX reconstruction and band-parallel AV2 deblocking
;   2. Multi-GOP parallel MP4 decoder (@avm_v15_dec_mp4_mt) combining GOP-level
;      and within-frame parallelism across CPU cores
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++).

; POSIX pthreads & libc declarations
declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(ptr, ptr)
declare i32 @pthread_mutex_init(ptr, ptr)
declare i32 @pthread_mutex_destroy(ptr)
declare i32 @pthread_mutex_lock(ptr)
declare i32 @pthread_mutex_unlock(ptr)
declare i32 @pthread_cond_init(ptr, ptr)
declare i32 @pthread_cond_destroy(ptr)
declare i32 @pthread_cond_wait(ptr, ptr)
declare i32 @pthread_cond_broadcast(ptr)
declare i32 @sched_yield()
declare ptr @malloc(i64)
declare ptr @calloc(i64, i64)
declare void @free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare i32 @llvm.smin.i32(i32, i32)
declare i32 @llvm.smax.i32(i32, i32)

; External IronAV2 decoder kernels
declare void @avm_v15_mc_8bit(ptr, i32, i32, i32, ptr, i32, i32, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_idct2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_idct2d_dc_add_8bit(i32, ptr, i32, i32)
declare void @avm_v15_idtx2d_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_itx2d_add_8bit(ptr, ptr, i32, i32, i32, i32)
declare void @avm_v15_idct2d_rect_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_deblock_vert_band(ptr, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32)
declare void @avm_v15_deblock_horz_band(ptr, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32)
declare void @avm_v15_cdef_band_8bit(ptr, i32, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, ptr, ptr, i32, i32, ptr, i32)
declare void @avm_v15_ns_wiener_band_y_8bit(ptr, ptr, ptr, i32, i32, i32, ptr, ptr, i32, ptr, i32, i32, i32)
declare void @avm_v15_ns_wiener_band_uv_8bit(ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, ptr, ptr, i32, ptr, i32, i32, i32)
declare void @avm_v15_intra_recon_blk(ptr, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32)
declare void @avm_v15_dec_tile_range(ptr, ptr, ptr, i64, i32, i32, i32, i32, i32, i32)
declare void @avm_v15_clone_tile_ctx(ptr, ptr, ptr, ptr)
declare void @avm_v15_dec_ctx_sizes(ptr, ptr)

; External MP4 demux & AVM v15 decoder API
%Mp4Av2Info = type { i32, i32, i32, i32, i64, i64, i32, i32 }
declare i32 @av2_mp4_demux(ptr, i64, ptr)
declare i32 @av2_mp4_get_samples(ptr, ptr, ptr, ptr, i32)
declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare void @avm_v15_dec_set_mt_pool(ptr, ptr)
declare void @avm_v15_dec_set_extra_dpb(ptr, ptr, ptr, ptr)
declare void @avm_v15_dec_set_pool_slot(ptr, i32, ptr, ptr, ptr)
declare i32 @ironav2_metal_me_prepare(ptr, ptr, ptr, i32, i32)
declare i32 @ironav2_metal_me_prepare_pair(ptr, ptr, ptr, ptr, ptr, ptr, i32, i32)
declare void @ironav2_metal_me_clear()
declare void @avm_v15_dec_set_mi_grid(ptr, ptr)
declare i32 @avm_v15_dec_get_free_dpb(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_br_read_bit(ptr)
declare i64 @av2_br_read_bits(ptr, i32)

; External Quadtree AV2 Encoder/Decoder API
declare i64 @av2_qt_encode_yuv420_frame_ref(ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, i64)
declare i32 @av2_qt_decode_yuv420_frame_ref(ptr, i64, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32)
declare i64 @av2_qt_encode_yuv420_tile_ref(ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i64)
declare i32 @av2_qt_decode_yuv420_tile_ref(ptr, i64, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32)
declare void @av2_qt_deblock_tile_seams(ptr, ptr, ptr, i32, i32, i32, i32)
declare void @av2_qt_cdef_luma_plane(ptr, i32, i32, i32)
declare void @av2_qt_cdef_2luma_planes(ptr, ptr, i32, i32, i32, i32)
declare i64 @av2_qt_wiener_enc_luma(ptr, ptr, i32, i32, ptr, i64)
declare void @av2_qt_wiener_dec_luma(ptr, i64, ptr, i32, i32)

; 128-byte cache-line-aligned job descriptor
%AvmMtJob = type {
  i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32,
  ptr, ptr, ptr, ptr,
  [32 x i8]
}

; Worker pool struct (first 3 fields are vtable pointers called by avm_v15_core_inter.ll)
; Atomic counters (head, tail, done) are separated onto distinct 128-byte cache lines (Apple Silicon M2)
%AvmMtPool = type {
  ptr,        ; 0: enqueue_mc_fn
  ptr,        ; 1: flush_fn
  ptr,        ; 2: deblock_fn
  i32,        ; 3: nworkers
  i32,        ; 4: shutdown (atomic)
  i32,        ; 5: active (atomic)
  [92 x i8],  ; pad to 128-byte boundary
  i32,        ; 7: head (atomic, own 128B cache line)
  [124 x i8], ; pad
  i32,        ; 9: tail (atomic, own 128B cache line)
  [124 x i8], ; pad
  i32,        ; 11: done (atomic, own 128B cache line)
  [124 x i8], ; pad
  i32,        ; 13: dq_off
  ptr,        ; 14: jobs (%AvmMtJob*, 16384 slots)
  ptr,        ; 15: dq_slab (i32*, 1048576 ints)
  ptr,        ; 16: threads (ptr*, 16 slots)
  [64 x i8],  ; 17: mutex
  [48 x i8],  ; 18: cond
  i32,        ; 19: b_head (atomic barrier read cursor)
  i32,        ; 20: b_tail (atomic barrier write cursor)
  i32,        ; 21: frames_done (atomic completed frames)
  i32,        ; 22: async_mode (1 = non-blocking pipelined barriers)
  ptr         ; 23: barriers (i32*, 1024 slots: (job_pos << 1) | is_frame_end)
}

; Execute one job at jobs[idx & 32767]
define internal void @avm_mt_exec_job(ptr %pool, i32 %idx) {
entry:
  %oob_tmp = alloca [4096 x i8], align 16
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %slot = and i32 %idx, 32767
  %idx64 = zext i32 %slot to i64
  %j = getelementptr inbounds %AvmMtJob, ptr %jobs, i64 %idx64
  %kind = load i32, ptr %j, align 4
  %is_mc = icmp eq i32 %kind, 0
  br i1 %is_mc, label %do_mc, label %chk_dbv

do_mc:
  %p_rs  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %p_rw  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %p_rh  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %p_ds  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %p_bw  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %p_bh  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %p_bx  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %p_by  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %p_mvr = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 9
  %p_mvc = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 10
  %p_ifi = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 11
  %p_tk  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 12
  %p_ti  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 13
  %p_ref = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %p_dst = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %p_dq  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  %rs  = load i32, ptr %p_rs, align 4
  %rw  = load i32, ptr %p_rw, align 4
  %rh  = load i32, ptr %p_rh, align 4
  %ds  = load i32, ptr %p_ds, align 4
  %bw  = load i32, ptr %p_bw, align 4
  %bh  = load i32, ptr %p_bh, align 4
  %bx  = load i32, ptr %p_bx, align 4
  %by  = load i32, ptr %p_by, align 4
  %mvr = load i32, ptr %p_mvr, align 4
  %mvc = load i32, ptr %p_mvc, align 4
  %ifi = load i32, ptr %p_ifi, align 4
  %tk  = load i32, ptr %p_tk, align 4
  %ti  = load i32, ptr %p_ti, align 4
  %ref = load ptr, ptr %p_ref, align 8
  %dst = load ptr, ptr %p_dst, align 8
  %xe = add i32 %bx, %bw
  %ye = add i32 %by, %bh
  %ox = icmp sgt i32 %xe, %rw
  %oy = icmp sgt i32 %ye, %rh
  %is_oob = or i1 %ox, %oy
  %mc_dst = select i1 %is_oob, ptr %oob_tmp, ptr %dst
  %mc_ds  = select i1 %is_oob, i32 %bw, i32 %ds
  call void @avm_v15_mc_8bit(ptr %ref, i32 %rs, i32 %rw, i32 %rh, ptr %mc_dst, i32 %mc_ds, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %mvr, i32 %mvc, i32 %ifi)
  %has_tx = icmp ne i32 %tk, 0
  br i1 %has_tx, label %do_tx, label %after_tx
do_tx:
  %is_dc = icmp eq i32 %tk, 5
  br i1 %is_dc, label %tx_dc, label %chk_idct
tx_dc:
  %p_dcv = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 15
  %dcv = load i32, ptr %p_dcv, align 4
  call void @avm_v15_idct2d_dc_add_8bit(i32 %dcv, ptr %mc_dst, i32 %mc_ds, i32 %ti)
  br label %after_tx
chk_idct:
  %dq = load ptr, ptr %p_dq, align 8
  %is_idct = icmp eq i32 %tk, 1
  br i1 %is_idct, label %tx_idct, label %chk_idtx
tx_idct:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %mc_dst, i32 %mc_ds, i32 %ti)
  br label %after_tx
chk_idtx:
  %is_itx_g = icmp sge i32 %tk, 16
  br i1 %is_itx_g, label %tx_gen_hv, label %chk_idtx2
tx_gen_hv:
  %hv_mt = sub i32 %tk, 16
  %h_mt  = and i32 %hv_mt, 15
  %v_mt  = lshr i32 %hv_mt, 4
  call void @avm_v15_itx2d_add_8bit(ptr %dq, ptr %mc_dst, i32 %mc_ds, i32 %ti, i32 %h_mt, i32 %v_mt)
  br label %after_tx
chk_idtx2:
  %is_idtx = icmp eq i32 %tk, 2
  br i1 %is_idtx, label %tx_idtx, label %tx_rect
tx_idtx:
  call void @avm_v15_idtx2d_add_8bit(ptr %dq, ptr %mc_dst, i32 %mc_ds, i32 %ti)
  br label %after_tx
tx_rect:
  %is_64x32 = icmp eq i32 %tk, 3
  %rflag = zext i1 %is_64x32 to i32
  call void @avm_v15_idct2d_rect_add_8bit(ptr %dq, ptr %mc_dst, i32 %mc_ds, i32 %rflag)
  br label %after_tx
after_tx:
  br i1 %is_oob, label %oob_cp_init, label %exit
oob_cp_init:
  %cw0 = sub i32 %rw, %bx
  %ch0 = sub i32 %rh, %by
  %cw = call i32 @llvm.smin.i32(i32 %bw, i32 %cw0)
  %ch = call i32 @llvm.smin.i32(i32 %bh, i32 %ch0)
  %ok_w = icmp sgt i32 %cw, 0
  %ok_h = icmp sgt i32 %ch, 0
  %ok_cp = and i1 %ok_w, %ok_h
  br i1 %ok_cp, label %oob_cp_go, label %exit
oob_cp_go:
  %cw64 = zext i32 %cw to i64
  %bw64 = zext i32 %bw to i64
  %ds64 = sext i32 %ds to i64
  br label %oob_cp_loop
oob_cp_loop:
  %cy = phi i32 [ 0, %oob_cp_go ], [ %cy_n, %oob_cp_b ]
  %sp_c = phi ptr [ %oob_tmp, %oob_cp_go ], [ %sp_cn, %oob_cp_b ]
  %dp_c = phi ptr [ %dst, %oob_cp_go ], [ %dp_cn, %oob_cp_b ]
  %cyd = icmp sge i32 %cy, %ch
  br i1 %cyd, label %exit, label %oob_cp_b
oob_cp_b:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dp_c, ptr align 1 %sp_c, i64 %cw64, i1 false)
  %sp_cn = getelementptr inbounds i8, ptr %sp_c, i64 %bw64
  %dp_cn = getelementptr inbounds i8, ptr %dp_c, i64 %ds64
  %cy_n = add nuw nsw i32 %cy, 1
  br label %oob_cp_loop

chk_dbv:
  %is_in = icmp eq i32 %kind, 3
  br i1 %is_in, label %do_intra_job, label %chk_tile_job

chk_tile_job:
  %is_tj = icmp eq i32 %kind, 4
  br i1 %is_tj, label %do_tile_job, label %chk_cdef_job

chk_cdef_job:
  %is_cj = icmp eq i32 %kind, 5
  br i1 %is_cj, label %do_cdef_job, label %chk_lr_job

chk_lr_job:
  %is_lj = icmp eq i32 %kind, 6
  br i1 %is_lj, label %do_lr_job, label %chk_lruv_job

chk_lruv_job:
  %is_lu = icmp eq i32 %kind, 7
  br i1 %is_lu, label %do_lruv_job, label %chk_dbv_real

do_lruv_job:
  %pu_ust = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %pu_yst = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %pu_uw  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %pu_uh  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %pu_uuv = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %pu_nt  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %pu_r0  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %pu_r1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %pu_dp  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %lu_ust = load i32, ptr %pu_ust, align 4
  %lu_yst = load i32, ptr %pu_yst, align 4
  %lu_uw  = load i32, ptr %pu_uw, align 4
  %lu_uh  = load i32, ptr %pu_uh, align 4
  %lu_uuv = load i32, ptr %pu_uuv, align 4
  %lu_nt  = load i32, ptr %pu_nt, align 4
  %lu_r0  = load i32, ptr %pu_r0, align 4
  %lu_r1  = load i32, ptr %pu_r1, align 4
  %lu_dp  = load ptr, ptr %pu_dp, align 8
  %p0_u   = getelementptr inbounds ptr, ptr %lu_dp, i64 0
  %p1_u   = getelementptr inbounds ptr, ptr %lu_dp, i64 1
  %p2_u   = getelementptr inbounds ptr, ptr %lu_dp, i64 2
  %p3_u   = getelementptr inbounds ptr, ptr %lu_dp, i64 3
  %p4_u   = getelementptr inbounds ptr, ptr %lu_dp, i64 4
  %p5_u   = getelementptr inbounds ptr, ptr %lu_dp, i64 5
  %p6_u   = getelementptr inbounds ptr, ptr %lu_dp, i64 6
  %p7_u   = getelementptr inbounds ptr, ptr %lu_dp, i64 7
  %lu_cuv = load ptr, ptr %p0_u, align 8
  %lu_luv = load ptr, ptr %p1_u, align 8
  %lu_duv = load ptr, ptr %p2_u, align 8
  %lu_cy  = load ptr, ptr %p3_u, align 8
  %lu_ly  = load ptr, ptr %p4_u, align 8
  %lu_fl  = load ptr, ptr %p5_u, align 8
  %lu_uo  = load ptr, ptr %p6_u, align 8
  %lu_tr  = load ptr, ptr %p7_u, align 8
  call void @avm_v15_ns_wiener_band_uv_8bit(ptr %lu_cuv, ptr %lu_luv, ptr %lu_duv, ptr %lu_cy, ptr %lu_ly, i32 %lu_ust, i32 %lu_yst, i32 %lu_uw, i32 %lu_uh, ptr %lu_fl, ptr %lu_uo, i32 %lu_uuv, ptr %lu_tr, i32 %lu_nt, i32 %lu_r0, i32 %lu_r1)
  ret void

do_lr_job:
  %pl_st  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %pl_w   = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %pl_h   = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %pl_uy  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %pl_nt  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %pl_r0  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %pl_r1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %pl_cy  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %pl_ly  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %pl_dy  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  %pl_fl  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 19
  %pl_ex  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 20
  %pl_uo  = getelementptr inbounds ptr, ptr %pl_ex, i64 0
  %pl_tr  = getelementptr inbounds ptr, ptr %pl_ex, i64 1
  %lj_st  = load i32, ptr %pl_st, align 4
  %lj_w   = load i32, ptr %pl_w, align 4
  %lj_h   = load i32, ptr %pl_h, align 4
  %lj_uy  = load i32, ptr %pl_uy, align 4
  %lj_nt  = load i32, ptr %pl_nt, align 4
  %lj_r0  = load i32, ptr %pl_r0, align 4
  %lj_r1  = load i32, ptr %pl_r1, align 4
  %lj_cy  = load ptr, ptr %pl_cy, align 8
  %lj_ly  = load ptr, ptr %pl_ly, align 8
  %lj_dy  = load ptr, ptr %pl_dy, align 8
  %lj_fl  = load ptr, ptr %pl_fl, align 8
  %lj_uo  = load ptr, ptr %pl_uo, align 8
  %lj_tr  = load ptr, ptr %pl_tr, align 8
  call void @avm_v15_ns_wiener_band_y_8bit(ptr %lj_cy, ptr %lj_ly, ptr %lj_dy, i32 %lj_st, i32 %lj_w, i32 %lj_h, ptr %lj_fl, ptr %lj_uo, i32 %lj_uy, ptr %lj_tr, i32 %lj_nt, i32 %lj_r0, i32 %lj_r1)
  ret void

do_cdef_job:
  %pc_ys  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %pc_uvs = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %pc_fw  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %pc_fh  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %pc_dp  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %pc_yl  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %pc_ul  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %pc_y0  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %pc_y1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 9
  %pc_mic = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 10
  %pc_yb  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %pc_ub  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %pc_vb  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  %pc_sy  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 19
  %pc_ex  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 20
  %pc_su  = getelementptr inbounds ptr, ptr %pc_ex, i64 0
  %pc_sv  = getelementptr inbounds ptr, ptr %pc_ex, i64 1
  %pc_mig = getelementptr inbounds ptr, ptr %pc_ex, i64 2
  %cj_ys  = load i32, ptr %pc_ys, align 4
  %cj_uvs = load i32, ptr %pc_uvs, align 4
  %cj_fw  = load i32, ptr %pc_fw, align 4
  %cj_fh  = load i32, ptr %pc_fh, align 4
  %cj_dp  = load i32, ptr %pc_dp, align 4
  %cj_yl  = load i32, ptr %pc_yl, align 4
  %cj_ul  = load i32, ptr %pc_ul, align 4
  %cj_y0  = load i32, ptr %pc_y0, align 4
  %cj_y1  = load i32, ptr %pc_y1, align 4
  %cj_mic = load i32, ptr %pc_mic, align 4
  %cj_yb  = load ptr, ptr %pc_yb, align 8
  %cj_ub  = load ptr, ptr %pc_ub, align 8
  %cj_vb  = load ptr, ptr %pc_vb, align 8
  %cj_sy  = load ptr, ptr %pc_sy, align 8
  %cj_su  = load ptr, ptr %pc_su, align 8
  %cj_sv  = load ptr, ptr %pc_sv, align 8
  %cj_mig = load ptr, ptr %pc_mig, align 8
  call void @avm_v15_cdef_band_8bit(ptr %cj_yb, i32 %cj_ys, ptr %cj_ub, ptr %cj_vb, i32 %cj_uvs, i32 %cj_fw, i32 %cj_fh, i32 %cj_dp, i32 %cj_yl, i32 %cj_ul, ptr %cj_sy, ptr %cj_su, ptr %cj_sv, i32 %cj_y0, i32 %cj_y1, ptr %cj_mig, i32 %cj_mic)
  ret void

do_tile_job:
  %pt_ii  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %pt_bt  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %pt_bsl = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %pt_smi = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %pt_r0  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %pt_r1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %pt_lo  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %pt_hi  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %pt_ic  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %pt_co  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %pt_tp  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  %tj_ii  = load i32, ptr %pt_ii, align 4
  %tj_bt  = load i32, ptr %pt_bt, align 4
  %tj_bsl = load i32, ptr %pt_bsl, align 4
  %tj_smi = load i32, ptr %pt_smi, align 4
  %tj_r0  = load i32, ptr %pt_r0, align 4
  %tj_r1  = load i32, ptr %pt_r1, align 4
  %tj_lo  = load i32, ptr %pt_lo, align 4
  %tj_hi  = load i32, ptr %pt_hi, align 4
  %tj_ic  = load ptr, ptr %pt_ic, align 8
  %tj_co  = load ptr, ptr %pt_co, align 8
  %tj_tp  = load ptr, ptr %pt_tp, align 8
  %tl_lo64 = zext i32 %tj_lo to i64
  %tl_hi64 = zext i32 %tj_hi to i64
  %tl_hsh  = shl i64 %tl_hi64, 32
  %tj_len  = or i64 %tl_lo64, %tl_hsh
  call void @avm_v15_dec_tile_range(ptr %tj_ic, ptr %tj_co, ptr %tj_tp, i64 %tj_len, i32 %tj_ii, i32 %tj_bt, i32 %tj_bsl, i32 %tj_smi, i32 %tj_r0, i32 %tj_r1)
  ret void

do_intra_job:
  %pi_st  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %pi_w   = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %pi_h   = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %pi_px  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %pi_py  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %pi_n   = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %pi_tr  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %pi_bl  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %pi_mp  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 9
  %pi_hh  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 10
  %pi_tk  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 12
  %pi_bs  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 13
  %pi_dc  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 15
  %pi_buf = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %pi_dq  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  %i_st  = load i32, ptr %pi_st, align 4
  %i_w   = load i32, ptr %pi_w, align 4
  %i_h   = load i32, ptr %pi_h, align 4
  %i_px  = load i32, ptr %pi_px, align 4
  %i_py  = load i32, ptr %pi_py, align 4
  %i_n   = load i32, ptr %pi_n, align 4
  %i_tr  = load i32, ptr %pi_tr, align 4
  %i_bl  = load i32, ptr %pi_bl, align 4
  %i_mp  = load i32, ptr %pi_mp, align 4
  %i_hh  = load i32, ptr %pi_hh, align 4
  %i_tk  = load i32, ptr %pi_tk, align 4
  %i_bs  = load i32, ptr %pi_bs, align 4
  %i_dc  = load i32, ptr %pi_dc, align 4
  %i_buf = load ptr, ptr %pi_buf, align 8
  %i_dq  = load ptr, ptr %pi_dq, align 8
  call void @avm_v15_intra_recon_blk(ptr %i_buf, i32 %i_st, i32 %i_w, i32 %i_h, i32 %i_px, i32 %i_py, i32 %i_n, i32 %i_tr, i32 %i_bl, i32 %i_mp, i32 %i_hh, i32 %i_tk, i32 %i_bs, ptr %i_dq, i32 %i_dc)
  ret void

chk_dbv_real:
  %p_st  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %p_pw  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %p_ph  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %p_b0  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %p_b1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %p_pl  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %p_qt  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %p_st2 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %p_mic = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 9
  %p_mir = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 10
  %p_buf = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %p_mig = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %st  = load i32, ptr %p_st, align 4
  %pw  = load i32, ptr %p_pw, align 4
  %ph  = load i32, ptr %p_ph, align 4
  %b0  = load i32, ptr %p_b0, align 4
  %b1  = load i32, ptr %p_b1, align 4
  %pl  = load i32, ptr %p_pl, align 4
  %qt  = load i32, ptr %p_qt, align 4
  %sth = load i32, ptr %p_st2, align 4
  %mic = load i32, ptr %p_mic, align 4
  %mir = load i32, ptr %p_mir, align 4
  %buf = load ptr, ptr %p_buf, align 8
  %mig = load ptr, ptr %p_mig, align 8
  %is_v = icmp eq i32 %kind, 1
  br i1 %is_v, label %do_dbv, label %do_dbh
do_dbv:
  call void @avm_v15_deblock_vert_band(ptr %buf, i32 %st, i32 %pw, i32 %ph, i32 %b0, i32 %b1, i32 %pl, i32 %qt, i32 %sth, ptr %mig, i32 %mic, i32 %mir)
  ret void
do_dbh:
  call void @avm_v15_deblock_horz_band(ptr %buf, i32 %st, i32 %pw, i32 %ph, i32 %b0, i32 %b1, i32 %pl, i32 %qt, i32 %sth, ptr %mig, i32 %mic, i32 %mir)
  ret void

exit:
  ret void
}

; Try to steal one ready job (or advance a ready barrier) from another GOP's pool
define internal i32 @avm_mt_try_steal_one(ptr %spool) {
entry:
  %p_head  = getelementptr inbounds %AvmMtPool, ptr %spool, i32 0, i32 7
  %p_tail  = getelementptr inbounds %AvmMtPool, ptr %spool, i32 0, i32 9
  %p_done  = getelementptr inbounds %AvmMtPool, ptr %spool, i32 0, i32 11
  %p_bhead = getelementptr inbounds %AvmMtPool, ptr %spool, i32 0, i32 19
  %p_btail = getelementptr inbounds %AvmMtPool, ptr %spool, i32 0, i32 20
  %p_fdone = getelementptr inbounds %AvmMtPool, ptr %spool, i32 0, i32 21
  %p_barr  = getelementptr inbounds %AvmMtPool, ptr %spool, i32 0, i32 23
  %barrs   = load ptr, ptr %p_barr, align 8
  %bh = load atomic i32, ptr %p_bhead acquire, align 4
  %bt = load atomic i32, ptr %p_btail acquire, align 4
  %t  = load atomic i32, ptr %p_tail acquire, align 4
  %has_b = icmp slt i32 %bh, %bt
  br i1 %has_b, label %ld_b, label %no_b
ld_b:
  %bslot = and i32 %bh, 4095
  %bs64 = zext i32 %bslot to i64
  %pb = getelementptr inbounds i32, ptr %barrs, i64 %bs64
  %bval = load i32, ptr %pb, align 4
  %bpos = lshr i32 %bval, 1
  %lim_b = call i32 @llvm.smin.i32(i32 %t, i32 %bpos)
  br label %chk
no_b:
  br label %chk
chk:
  %lim = phi i32 [ %lim_b, %ld_b ], [ %t, %no_b ]
  %bv  = phi i32 [ %bval, %ld_b ], [ 0, %no_b ]
  %bp  = phi i32 [ %bpos, %ld_b ], [ %t, %no_b ]
  %h = load atomic i32, ptr %p_head acquire, align 4
  %has_w = icmp slt i32 %h, %lim
  br i1 %has_w, label %claim, label %chk_ba
claim:
  %h_p1 = add i32 %h, 1
  %cx = cmpxchg ptr %p_head, i32 %h, i32 %h_p1 acq_rel acquire
  %ok = extractvalue { i32, i1 } %cx, 1
  br i1 %ok, label %run, label %ret0
run:
  call void @avm_mt_exec_job(ptr %spool, i32 %h)
  %_d = atomicrmw add ptr %p_done, i32 1 release, align 4
  ret i32 1
chk_ba:
  br i1 %has_b, label %try_b, label %ret0
try_b:
  %d_now = load atomic i32, ptr %p_done acquire, align 4
  %br = icmp sge i32 %d_now, %bp
  br i1 %br, label %adv_b, label %ret0
adv_b:
  %bh_n = add i32 %bh, 1
  %bcx = cmpxchg ptr %p_bhead, i32 %bh, i32 %bh_n acq_rel acquire
  %bok = extractvalue { i32, i1 } %bcx, 1
  br i1 %bok, label %b_pass, label %ret0
b_pass:
  %is_fe = and i32 %bv, 1
  %fe_nz = icmp ne i32 %is_fe, 0
  br i1 %fe_nz, label %inc_f, label %ret1
inc_f:
  %_fd = atomicrmw add ptr %p_fdone, i32 1 release, align 4
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Worker thread main loop (batched 4-job atomic work-stealing, 128B-padded atomics)
define internal ptr @avm_mt_worker_main(ptr %pool) {
entry:
  %p_shut  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 4
  %p_act   = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 5
  %p_head  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 7
  %p_tail  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %p_done  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 11
  %p_mtx   = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 17
  %p_cnd   = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 18
  %p_bhead = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 19
  %p_btail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 20
  %p_fdone = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 21
  %p_barr  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 23
  %barrs   = load ptr, ptr %p_barr, align 8
  br label %loop

loop:
  %bh = load atomic i32, ptr %p_bhead acquire, align 4
  %bt = load atomic i32, ptr %p_btail acquire, align 4
  %t  = load atomic i32, ptr %p_tail acquire, align 4
  %has_b = icmp slt i32 %bh, %bt
  br i1 %has_b, label %ld_barr, label %no_barr

ld_barr:
  %bslot = and i32 %bh, 4095
  %bs64 = zext i32 %bslot to i64
  %pb = getelementptr inbounds i32, ptr %barrs, i64 %bs64
  %bval = load i32, ptr %pb, align 4
  %bpos = lshr i32 %bval, 1
  %lim_b = call i32 @llvm.smin.i32(i32 %t, i32 %bpos)
  br label %chk_work

no_barr:
  br label %chk_work

chk_work:
  %lim = phi i32 [ %lim_b, %ld_barr ], [ %t, %no_barr ]
  %bv  = phi i32 [ %bval, %ld_barr ], [ 0, %no_barr ]
  %bp  = phi i32 [ %bpos, %ld_barr ], [ 0, %no_barr ]
  %h = load atomic i32, ptr %p_head acquire, align 4
  %has_w = icmp slt i32 %h, %lim
  br i1 %has_w, label %claim, label %chk_barr_adv

claim:
  %h_end = add i32 %h, 1
  %cx = cmpxchg ptr %p_head, i32 %h, i32 %h_end acq_rel acquire
  %ok_c = extractvalue { i32, i1 } %cx, 1
  br i1 %ok_c, label %run_job, label %loop

run_job:
  call void @avm_mt_exec_job(ptr %pool, i32 %h)
  %_d = atomicrmw add ptr %p_done, i32 1 release, align 4
  br label %loop

chk_barr_adv:
  br i1 %has_b, label %try_barr, label %check_idle

try_barr:
  %d_now = load atomic i32, ptr %p_done acquire, align 4
  %b_ready = icmp sge i32 %d_now, %bp
  br i1 %b_ready, label %adv_barr, label %check_idle

adv_barr:
  %bh_n = add i32 %bh, 1
  %bcx = cmpxchg ptr %p_bhead, i32 %bh, i32 %bh_n acq_rel acquire
  %bok = extractvalue { i32, i1 } %bcx, 1
  br i1 %bok, label %barr_passed, label %loop

barr_passed:
  %is_fe = and i32 %bv, 1
  %fe_nz = icmp ne i32 %is_fe, 0
  br i1 %fe_nz, label %inc_fdone, label %loop

inc_fdone:
  %_fd = atomicrmw add ptr %p_fdone, i32 1 release, align 4
  br label %loop

check_idle:
  %p_gd_w = getelementptr inbounds i8, ptr %pool, i64 56
  %gd_w = load atomic i32, ptr %p_gd_w monotonic, align 4
  %own_done = icmp ne i32 %gd_w, 0
  br i1 %own_done, label %chk_steal_w, label %check_shut
chk_steal_w:
  %p_sp_w = getelementptr inbounds ptr, ptr %pool, i64 6
  %sp_w = load atomic ptr, ptr %p_sp_w acquire, align 8
  %has_sp_w = icmp ne ptr %sp_w, null
  br i1 %has_sp_w, label %try_steal_w, label %check_shut
try_steal_w:
  %st_ok = call i32 @avm_mt_try_steal_one(ptr %sp_w)
  %did_st = icmp ne i32 %st_ok, 0
  br i1 %did_st, label %loop, label %check_shut
check_shut:
  %sh = load atomic i32, ptr %p_shut acquire, align 4
  %is_sh = icmp ne i32 %sh, 0
  br i1 %is_sh, label %exit, label %chk_act

chk_act:
  %act = load atomic i32, ptr %p_act acquire, align 4
  %is_act = icmp ne i32 %act, 0
  br i1 %is_act, label %spin_init, label %sleep_wait

spin_init:
  %at_bp = icmp sge i32 %h, %bp
  %sp_wait_b = and i1 %has_b, %at_bp
  br label %spin_loop
spin_loop:
  %sp_i = phi i32 [ 0, %spin_init ], [ %sp_n, %spin_next ]
  %sp_bh = load atomic i32, ptr %p_bhead monotonic, align 4
  %sp_bchg = icmp ne i32 %sp_bh, %bh
  br i1 %sp_bchg, label %loop, label %spin_chk_work
spin_chk_work:
  br i1 %sp_wait_b, label %spin_has_b, label %spin_no_b
spin_has_b:
  ; Blocked at barrier bp (h >= bp): only wake when d >= bp (barrier ready) or bhead changed!
  %sp_d = load atomic i32, ptr %p_done monotonic, align 4
  %sp_brdy = icmp sge i32 %sp_d, %bp
  br i1 %sp_brdy, label %loop, label %spin_chk
spin_no_b:
  ; Not blocked at barrier: wake when tail > h or a new barrier arrives
  %sp_t = load atomic i32, ptr %p_tail monotonic, align 4
  %sp_h = load atomic i32, ptr %p_head monotonic, align 4
  %sp_w0 = icmp slt i32 %sp_h, %sp_t
  br i1 %sp_w0, label %loop, label %spin_chk
spin_chk:
  %sp_sh = load atomic i32, ptr %p_shut monotonic, align 4
  %sp_is_sh = icmp ne i32 %sp_sh, 0
  br i1 %sp_is_sh, label %exit, label %spin_next
spin_next:
  %sp_n = add nuw nsw i32 %sp_i, 1
  %sp_done = icmp sge i32 %sp_n, 4096
  br i1 %sp_done, label %yield_spin, label %spin_loop

yield_spin:
  %_y = call i32 @sched_yield()
  br label %loop

sleep_wait:
  %_l = call i32 @pthread_mutex_lock(ptr %p_mtx)
  %sh2 = load atomic i32, ptr %p_shut acquire, align 4
  %act2 = load atomic i32, ptr %p_act acquire, align 4
  %s_z = icmp eq i32 %sh2, 0
  %a_z = icmp eq i32 %act2, 0
  %do_w = and i1 %s_z, %a_z
  br i1 %do_w, label %cond_w, label %unlock
cond_w:
  %_w = call i32 @pthread_cond_wait(ptr %p_cnd, ptr %p_mtx)
  br label %unlock
unlock:
  %_u = call i32 @pthread_mutex_unlock(ptr %p_mtx)
  br label %loop

exit:
  ret ptr null
}

; Non-blocking barrier push (phase boundary or frame-end boundary)
define internal void @avm_mt_push_barrier(ptr %pool, i32 %is_frame_end) {
entry:
  %p_bhead = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 19
  %p_tail  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %p_btail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 20
  %p_barr  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 23
  %bh0 = load atomic i32, ptr %p_bhead acquire, align 4
  %bt0 = load i32, ptr %p_btail, align 4
  %b_inf = sub i32 %bt0, %bh0
  %b_full = icmp sge i32 %b_inf, 4000
  br i1 %b_full, label %b_fl, label %b_push
b_fl:
  call void @avm_mt_pool_flush(ptr %pool)
  br label %b_push
b_push:
  %t = load i32, ptr %p_tail, align 4
  %bt = load i32, ptr %p_btail, align 4
  %barrs = load ptr, ptr %p_barr, align 8
  %bslot = and i32 %bt, 4095
  %bs64 = zext i32 %bslot to i64
  %pb = getelementptr inbounds i32, ptr %barrs, i64 %bs64
  %t_sh = shl i32 %t, 1
  %bval = or i32 %t_sh, %is_frame_end
  store i32 %bval, ptr %pb, align 4
  %bt_n = add nuw nsw i32 %bt, 1
  store atomic i32 %bt_n, ptr %p_btail release, align 4
  call void @avm_mt_wake(ptr %pool)
  ret void
}

define void @avm_mt_pool_set_async(ptr %pool, i32 %en) {
entry:
  %p_am = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 22
  store i32 %en, ptr %p_am, align 4
  ret void
}

define internal void @avm_mt_wait_inflight(ptr %pool, i32 %submitted, i32 %max_inf) {
entry:
  %p_fdone = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 21
  br label %chk
chk:
  %fd = load atomic i32, ptr %p_fdone acquire, align 4
  %inf = sub i32 %submitted, %fd
  %ok = icmp slt i32 %inf, %max_inf
  br i1 %ok, label %done, label %help
help:
  %did = call i32 @avm_mt_try_steal_one(ptr %pool)
  %did_nz = icmp ne i32 %did, 0
  br i1 %did_nz, label %chk, label %w_spin
w_spin:
  %wi = phi i32 [ 0, %help ], [ %wi_n, %w_spin_n ]
  %fd_s = load atomic i32, ptr %p_fdone acquire, align 4
  %inf_s = sub i32 %submitted, %fd_s
  %ok_s = icmp slt i32 %inf_s, %max_inf
  br i1 %ok_s, label %done, label %w_spin_n
w_spin_n:
  %wi_n = add nuw nsw i32 %wi, 1
  %wi_d = icmp sge i32 %wi_n, 256
  br i1 %wi_d, label %do_y, label %w_spin
do_y:
  %_y = call i32 @sched_yield()
  br label %chk
done:
  ret void
}

; Wake workers if pool is currently sleeping
define internal void @avm_mt_wake(ptr %pool) {
entry:
  %p_act = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 5
  %act = load atomic i32, ptr %p_act acquire, align 4
  %is_z = icmp eq i32 %act, 0
  br i1 %is_z, label %do_wake, label %done
do_wake:
  %p_mtx = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 17
  %p_cnd = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 18
  %_l = call i32 @pthread_mutex_lock(ptr %p_mtx)
  store atomic i32 1, ptr %p_act release, align 4
  %_b = call i32 @pthread_cond_broadcast(ptr %p_cnd)
  %_u = call i32 @pthread_mutex_unlock(ptr %p_mtx)
  br label %done
done:
  ret void
}

; Flush all queued jobs and barriers (main thread helps drain, respects barriers, resets dq_off)
define void @avm_mt_pool_flush(ptr %pool) {
entry:
  %p_head  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 7
  %p_tail  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %p_done  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 11
  %p_dqo   = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 13
  %p_bhead = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 19
  %p_btail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 20
  %p_fdone = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 21
  %p_barr  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 23
  %barrs   = load ptr, ptr %p_barr, align 8
  %t  = load atomic i32, ptr %p_tail acquire, align 4
  %bt = load atomic i32, ptr %p_btail acquire, align 4
  br label %drain

drain:
  %bh = load atomic i32, ptr %p_bhead acquire, align 4
  %d0 = load atomic i32, ptr %p_done acquire, align 4
  %d_ok = icmp sge i32 %d0, %t
  %b_ok = icmp sge i32 %bh, %bt
  %all_ok = and i1 %d_ok, %b_ok
  br i1 %all_ok, label %reset, label %chk_lim

chk_lim:
  %has_b = icmp slt i32 %bh, %bt
  br i1 %has_b, label %fl_barr, label %fl_nobarr

fl_barr:
  %bslot = and i32 %bh, 4095
  %bs64 = zext i32 %bslot to i64
  %pb = getelementptr inbounds i32, ptr %barrs, i64 %bs64
  %bval = load i32, ptr %pb, align 4
  %bpos = lshr i32 %bval, 1
  %lim_b = call i32 @llvm.smin.i32(i32 %t, i32 %bpos)
  br label %fl_claim_chk

fl_nobarr:
  br label %fl_claim_chk

fl_claim_chk:
  %lim = phi i32 [ %lim_b, %fl_barr ], [ %t, %fl_nobarr ]
  %bv  = phi i32 [ %bval, %fl_barr ], [ 0, %fl_nobarr ]
  %bp  = phi i32 [ %bpos, %fl_barr ], [ %t, %fl_nobarr ]
  %h = load atomic i32, ptr %p_head acquire, align 4
  %has = icmp slt i32 %h, %lim
  br i1 %has, label %try_claim, label %chk_b_adv

try_claim:
  %h_p1 = add i32 %h, 1
  %cx = cmpxchg ptr %p_head, i32 %h, i32 %h_p1 acq_rel acquire
  %ok = extractvalue { i32, i1 } %cx, 1
  br i1 %ok, label %run_self, label %drain

run_self:
  call void @avm_mt_exec_job(ptr %pool, i32 %h)
  %_d = atomicrmw add ptr %p_done, i32 1 release, align 4
  br label %drain

chk_b_adv:
  br i1 %has_b, label %fl_try_b, label %wait_spin_i

fl_try_b:
  %d1 = load atomic i32, ptr %p_done acquire, align 4
  %br = icmp sge i32 %d1, %bp
  br i1 %br, label %fl_adv_b, label %wait_spin_i

fl_adv_b:
  %bh_n = add i32 %bh, 1
  %bcx = cmpxchg ptr %p_bhead, i32 %bh, i32 %bh_n acq_rel acquire
  %bok = extractvalue { i32, i1 } %bcx, 1
  br i1 %bok, label %fl_b_passed, label %drain

fl_b_passed:
  %is_fe = and i32 %bv, 1
  %fe_nz = icmp ne i32 %is_fe, 0
  br i1 %fe_nz, label %fl_inc_fd, label %drain

fl_inc_fd:
  %_fd = atomicrmw add ptr %p_fdone, i32 1 release, align 4
  br label %drain

wait_spin_i:
  br label %wait_spin
wait_spin:
  %wi = phi i32 [ 0, %wait_spin_i ], [ %wi_n, %wait_next ]
  %dw = load atomic i32, ptr %p_done monotonic, align 4
  %aw = icmp sge i32 %dw, %bp
  br i1 %aw, label %drain, label %wait_next
wait_next:
  %wi_n = add nuw nsw i32 %wi, 1
  %wd = icmp sge i32 %wi_n, 4096
  br i1 %wd, label %spin, label %wait_spin
spin:
  %_y = call i32 @sched_yield()
  br label %drain

reset:
  store i32 0, ptr %p_dqo, align 4
  ret void
}

; Enqueue an MC + optional IDCT/IDTX job (vtable slot 0)
define void @avm_mt_enqueue_mc(ptr %pool, ptr %ref, i32 %rs, i32 %rw, i32 %rh,
                               ptr %dst, i32 %ds, i32 %bw, i32 %bh, i32 %bx, i32 %by,
                               i32 %mvr, i32 %mvc, i32 %ifilt,
                               i32 %txb_kind, i32 %tx_idx, ptr %dq_src) {
entry:
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %p_done = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 11
  %p_dqo  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 13
  %t0 = load i32, ptr %p_tail, align 4
  %chk_fl = and i32 %t0, 63
  %do_chk = icmp eq i32 %chk_fl, 0
  br i1 %do_chk, label %chk_full, label %push
chk_full:
  %d0 = load atomic i32, ptr %p_done acquire, align 4
  %in_fl = sub i32 %t0, %d0
  %full_j = icmp sge i32 %in_fl, 32000
  %dqo0 = load i32, ptr %p_dqo, align 4
  %full_d = icmp sge i32 %dqo0, 16700000
  %need_fl = or i1 %full_j, %full_d
  br i1 %need_fl, label %do_fl, label %push
do_fl:
  call void @avm_mt_pool_flush(ptr %pool)
  br label %push

push:
  %t = load i32, ptr %p_tail, align 4
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %tslot = and i32 %t, 32767
  %t64 = zext i32 %tslot to i64
  %j = getelementptr inbounds %AvmMtJob, ptr %jobs, i64 %t64
  store i32 0, ptr %j, align 4
  %p1 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %p2 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %p3 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %p4 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %p5 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %p6 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %p7 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %p8 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %p9 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 9
  %p10 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 10
  %p11 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 11
  %p12 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 12
  %p13 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 13
  %p16 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %p17 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %p18 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  store i32 %rs, ptr %p1, align 4
  store i32 %rw, ptr %p2, align 4
  store i32 %rh, ptr %p3, align 4
  store i32 %ds, ptr %p4, align 4
  store i32 %bw, ptr %p5, align 4
  store i32 %bh, ptr %p6, align 4
  store i32 %bx, ptr %p7, align 4
  store i32 %by, ptr %p8, align 4
  store i32 %mvr, ptr %p9, align 4
  store i32 %mvc, ptr %p10, align 4
  store i32 %ifilt, ptr %p11, align 4
  store i32 %txb_kind, ptr %p12, align 4
  store i32 %tx_idx, ptr %p13, align 4
  store ptr %ref, ptr %p16, align 8
  store ptr %dst, ptr %p17, align 8

  %has_tx = icmp ne i32 %txb_kind, 0
  br i1 %has_tx, label %chk_dc_enq, label %no_dq

chk_dc_enq:
  %is_dc_e = icmp eq i32 %txb_kind, 5
  br i1 %is_dc_e, label %enq_dc, label %copy_dq

enq_dc:
  %dc_v = load i32, ptr %dq_src, align 4
  %p15 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 15
  store i32 %dc_v, ptr %p15, align 4
  store ptr null, ptr %p18, align 8
  br label %commit

copy_dq:
  %t_cl = call i32 @llvm.smin.i32(i32 %tx_idx, i32 3)
  %nz = shl i32 4, %t_cl
  %cnt = mul i32 %nz, %nz
  %bytes = shl i32 %cnt, 2
  %bytes64 = zext i32 %bytes to i64
  %dqo = load i32, ptr %p_dqo, align 4
  %dqo64 = zext i32 %dqo to i64
  %p_slab = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 15
  %slab = load ptr, ptr %p_slab, align 8
  %dq_dst = getelementptr inbounds i32, ptr %slab, i64 %dqo64
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %dq_dst, ptr align 4 %dq_src, i64 %bytes64, i1 false)
  %dqo_n = add nuw nsw i32 %dqo, %cnt
  store i32 %dqo_n, ptr %p_dqo, align 4
  store ptr %dq_dst, ptr %p18, align 8
  br label %commit

no_dq:
  store ptr null, ptr %p18, align 8
  br label %commit

commit:
  %t_n = add nuw nsw i32 %t, 1
  store atomic i32 %t_n, ptr %p_tail release, align 4
  call void @avm_mt_wake(ptr %pool)
  ret void
}

; Enqueue an async intra recon job (kind=3, vtable slot 5 at offset 40)
define void @avm_mt_enqueue_intra(ptr %pool, ptr %buf, i32 %stride, i32 %w, i32 %h,
                                  i32 %px, i32 %py, i32 %n, i32 %px_tr, i32 %px_bl,
                                  i32 %mode_p, i32 %hti_hli, i32 %tk, i32 %bsl,
                                  ptr %dq_src, i32 %bfl) {
entry:
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %p_done = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 11
  %p_dqo  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 13
  %t0 = load i32, ptr %p_tail, align 4
  %d0 = load atomic i32, ptr %p_done acquire, align 4
  %in_fl = sub i32 %t0, %d0
  %full_j = icmp sge i32 %in_fl, 32000
  %dqo0 = load i32, ptr %p_dqo, align 4
  %full_d = icmp sge i32 %dqo0, 16700000
  %need_fl = or i1 %full_j, %full_d
  br i1 %need_fl, label %do_fl, label %chk_b_pre
do_fl:
  call void @avm_mt_pool_flush(ptr %pool)
  br label %chk_b_pre

chk_b_pre:
  %pre_b = and i32 %bfl, 1
  %do_pre = icmp ne i32 %pre_b, 0
  br i1 %do_pre, label %b_pre, label %push
b_pre:
  call void @avm_mt_push_barrier(ptr %pool, i32 0)
  br label %push

push:
  %t = load i32, ptr %p_tail, align 4
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %tslot = and i32 %t, 32767
  %t64 = zext i32 %tslot to i64
  %j = getelementptr inbounds %AvmMtJob, ptr %jobs, i64 %t64
  store i32 3, ptr %j, align 4
  %p1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %p2  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %p3  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %p4  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %p5  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %p6  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %p7  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %p8  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %p9  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 9
  %p10 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 10
  %p12 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 12
  %p13 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 13
  %p15 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 15
  %p16 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %p18 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  store i32 %stride, ptr %p1, align 4
  store i32 %w, ptr %p2, align 4
  store i32 %h, ptr %p3, align 4
  store i32 %px, ptr %p4, align 4
  store i32 %py, ptr %p5, align 4
  store i32 %n, ptr %p6, align 4
  store i32 %px_tr, ptr %p7, align 4
  store i32 %px_bl, ptr %p8, align 4
  store i32 %mode_p, ptr %p9, align 4
  store i32 %hti_hli, ptr %p10, align 4
  store i32 %tk, ptr %p12, align 4
  store i32 %bsl, ptr %p13, align 4
  store ptr %buf, ptr %p16, align 8

  %is_dc = icmp eq i32 %tk, 5
  br i1 %is_dc, label %store_dc, label %chk_full
store_dc:
  %dcv = load i32, ptr %dq_src, align 4
  store i32 %dcv, ptr %p15, align 4
  store ptr null, ptr %p18, align 8
  br label %commit
chk_full:
  %is_f = icmp eq i32 %tk, 1
  br i1 %is_f, label %copy_dq, label %no_dq
copy_dq:
  %is4 = icmp eq i32 %bsl, 0
  %is8 = icmp eq i32 %bsl, 1
  %is16 = icmp eq i32 %bsl, 2
  %cnt0 = select i1 %is16, i32 256, i32 1024
  %cnt1 = select i1 %is8,  i32 64,  i32 %cnt0
  %cnt  = select i1 %is4,  i32 16,  i32 %cnt1
  %dqo = load i32, ptr %p_dqo, align 4
  %dqo64 = zext i32 %dqo to i64
  %p_slab = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 15
  %slab = load ptr, ptr %p_slab, align 8
  %dst_dq = getelementptr inbounds i32, ptr %slab, i64 %dqo64
  %cnt64 = zext i32 %cnt to i64
  %bytes = shl i64 %cnt64, 2
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %dst_dq, ptr align 4 %dq_src, i64 %bytes, i1 false)
  %dqo_n = add i32 %dqo, %cnt
  store i32 %dqo_n, ptr %p_dqo, align 4
  store ptr %dst_dq, ptr %p18, align 8
  br label %commit
no_dq:
  store ptr null, ptr %p18, align 8
  br label %commit

commit:
  %t_n = add i32 %t, 1
  store atomic i32 %t_n, ptr %p_tail release, align 4
  %post_b = and i32 %bfl, 2
  %do_post = icmp ne i32 %post_b, 0
  br i1 %do_post, label %b_post, label %wake_chk
b_post:
  call void @avm_mt_push_barrier(ptr %pool, i32 0)
  ret void
wake_chk:
  %p_act = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 5
  %act = load atomic i32, ptr %p_act monotonic, align 4
  %is_slp = icmp eq i32 %act, 0
  br i1 %is_slp, label %do_w, label %ret_ok
do_w:
  call void @avm_mt_wake(ptr %pool)
  br label %ret_ok
ret_ok:
  ret void
}

; Helper: enqueue one deblocking band job (kind 1 = vert, kind 2 = horz)
define internal void @avm_mt_enq_db(ptr %pool, i32 %kind, ptr %buf, i32 %stride,
                                   i32 %pw, i32 %ph, i32 %b0, i32 %b1, i32 %plane,
                                   i32 %qt, i32 %st, ptr %mig, i32 %mic, i32 %mir) {
entry:
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %t = load i32, ptr %p_tail, align 4
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %tslot = and i32 %t, 32767
  %t64 = zext i32 %tslot to i64
  %j = getelementptr inbounds %AvmMtJob, ptr %jobs, i64 %t64
  store i32 %kind, ptr %j, align 4
  %p1 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %p2 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %p3 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %p4 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %p5 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %p6 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %p7 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %p8 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %p9 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 9
  %p10 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 10
  %p16 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %p17 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  store i32 %stride, ptr %p1, align 4
  store i32 %pw, ptr %p2, align 4
  store i32 %ph, ptr %p3, align 4
  store i32 %b0, ptr %p4, align 4
  store i32 %b1, ptr %p5, align 4
  store i32 %plane, ptr %p6, align 4
  store i32 %qt, ptr %p7, align 4
  store i32 %st, ptr %p8, align 4
  store i32 %mic, ptr %p9, align 4
  store i32 %mir, ptr %p10, align 4
  store ptr %buf, ptr %p16, align 8
  store ptr %mig, ptr %p17, align 8
  %t_n = add nuw nsw i32 %t, 1
  store atomic i32 %t_n, ptr %p_tail release, align 4
  ret void
}

; Parallel AV2 deblocking across Y, U, V planes (vtable slot 2)
; Pass 1: vertical edges split into 128-row bands (Y) + full U + full V -> flush
; Pass 2: horizontal edges split into 256-col bands (Y) + full U + full V -> flush
define void @avm_mt_deblock(ptr %pool, ptr %y, ptr %u, ptr %v, i32 %ys, i32 %uvs,
                            i32 %fw, i32 %fh, i32 %uvw, i32 %uvh,
                            i32 %dby0, i32 %dby1, i32 %dbu, i32 %dbv,
                            i32 %qy0, i32 %sy0, i32 %qy1, i32 %sy1,
                            i32 %qu, i32 %su, i32 %qv, i32 %sv,
                            ptr %mig, i32 %mic, i32 %mir) {
entry:
  %p_am = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 22
  %am = load i32, ptr %p_am, align 4
  %is_async = icmp ne i32 %am, 0
  br i1 %is_async, label %pre_async, label %pre_sync
pre_async:
  call void @avm_mt_push_barrier(ptr %pool, i32 0)
  br label %pass1_go
pre_sync:
  call void @avm_mt_pool_flush(ptr %pool)
  call void @avm_mt_wake(ptr %pool)
  br label %pass1_go
pass1_go:
  ; --- Pass 1: Vertical edges ---
  %yv0 = icmp ne i32 %dby0, 0
  %yv1 = icmp ne i32 %qy0, 0
  %yv2 = icmp ne i32 %sy0, 0
  %yv_a = and i1 %yv0, %yv1
  %yv_go = and i1 %yv_a, %yv2
  br i1 %yv_go, label %vy_loop, label %chk_vu

vy_loop:
  %y0 = phi i32 [ 0, %pass1_go ], [ %y1, %vy_body ]
  %yd = icmp sge i32 %y0, %fh
  br i1 %yd, label %chk_vu, label %vy_body
vy_body:
  %y1_0 = add i32 %y0, 128
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %fh)
  call void @avm_mt_enq_db(ptr %pool, i32 1, ptr %y, i32 %ys, i32 %fw, i32 %fh, i32 %y0, i32 %y1, i32 0, i32 %qy0, i32 %sy0, ptr %mig, i32 %mic, i32 %mir)
  br label %vy_loop

chk_vu:
  %uv0 = icmp ne i32 %dbu, 0
  %uv1 = icmp ne i32 %qu, 0
  %uv2 = icmp ne i32 %su, 0
  %uv_a = and i1 %uv0, %uv1
  %uv_go = and i1 %uv_a, %uv2
  br i1 %uv_go, label %do_vu, label %chk_vv
do_vu:
  call void @avm_mt_enq_db(ptr %pool, i32 1, ptr %u, i32 %uvs, i32 %uvw, i32 %uvh, i32 0, i32 %uvh, i32 1, i32 %qu, i32 %su, ptr %mig, i32 %mic, i32 %mir)
  br label %chk_vv

chk_vv:
  %vv0 = icmp ne i32 %dbv, 0
  %vv1 = icmp ne i32 %qv, 0
  %vv2 = icmp ne i32 %sv, 0
  %vv_a = and i1 %vv0, %vv1
  %vv_go = and i1 %vv_a, %vv2
  br i1 %vv_go, label %do_vv, label %flush_v
do_vv:
  call void @avm_mt_enq_db(ptr %pool, i32 1, ptr %v, i32 %uvs, i32 %uvw, i32 %uvh, i32 0, i32 %uvh, i32 2, i32 %qv, i32 %sv, ptr %mig, i32 %mic, i32 %mir)
  br label %flush_v

flush_v:
  br i1 %is_async, label %fv_async, label %fv_sync
fv_async:
  call void @avm_mt_push_barrier(ptr %pool, i32 0)
  br label %pass2_go
fv_sync:
  call void @avm_mt_pool_flush(ptr %pool)
  br label %pass2_go
pass2_go:

  ; --- Pass 2: Horizontal edges ---
  %yh0 = icmp ne i32 %dby1, 0
  %yh1 = icmp ne i32 %qy1, 0
  %yh2 = icmp ne i32 %sy1, 0
  %yh_a = and i1 %yh0, %yh1
  %yh_go = and i1 %yh_a, %yh2
  br i1 %yh_go, label %hy_loop, label %chk_hu

hy_loop:
  %x0 = phi i32 [ 0, %pass2_go ], [ %x1, %hy_body ]
  %xd = icmp sge i32 %x0, %fw
  br i1 %xd, label %chk_hu, label %hy_body
hy_body:
  %x1_0 = add i32 %x0, 256
  %x1 = call i32 @llvm.smin.i32(i32 %x1_0, i32 %fw)
  call void @avm_mt_enq_db(ptr %pool, i32 2, ptr %y, i32 %ys, i32 %fw, i32 %fh, i32 %x0, i32 %x1, i32 0, i32 %qy1, i32 %sy1, ptr %mig, i32 %mic, i32 %mir)
  br label %hy_loop

chk_hu:
  br i1 %uv_go, label %do_hu, label %chk_hv
do_hu:
  call void @avm_mt_enq_db(ptr %pool, i32 2, ptr %u, i32 %uvs, i32 %uvw, i32 %uvh, i32 0, i32 %uvw, i32 1, i32 %qu, i32 %su, ptr %mig, i32 %mic, i32 %mir)
  br label %chk_hv

chk_hv:
  br i1 %vv_go, label %do_hv, label %flush_h
do_hv:
  call void @avm_mt_enq_db(ptr %pool, i32 2, ptr %v, i32 %uvs, i32 %uvw, i32 %uvh, i32 0, i32 %uvw, i32 2, i32 %qv, i32 %sv, ptr %mig, i32 %mic, i32 %mir)
  br label %flush_h

flush_h:
  br i1 %is_async, label %fh_async, label %fh_sync
fh_async:
  call void @avm_mt_push_barrier(ptr %pool, i32 1)
  ret void
fh_sync:
  call void @avm_mt_pool_flush(ptr %pool)
  ret void
}

; Parallel 1xN multi-tile frame decode dispatcher (vtable slot 6 on %AvmMtPool)
define void @avm_mt_dec_tiles(ptr %pool, ptr %ictx, ptr %core, i32 %n_tiles, ptr %t_ptrs, ptr %t_lens, ptr %t_r0s, ptr %t_r1s, i32 %is_inter, i32 %use_bt, i32 %sb_bsl, i32 %sb_mi, i32 %base_q, i32 %allow_upd) {
entry:
  call void @avm_mt_pool_flush(ptr %pool)
  %sz_ip = alloca i64, align 8
  %sz_cp = alloca i64, align 8
  call void @avm_v15_dec_ctx_sizes(ptr %sz_ip, ptr %sz_cp)
  %sz_i = load i64, ptr %sz_ip, align 8
  %sz_c = load i64, ptr %sz_cp, align 8
  %stride = add i64 %sz_i, %sz_c
  %p9 = getelementptr inbounds ptr, ptr %pool, i64 9
  %ts0 = load ptr, ptr %p9, align 8
  %has_ts = icmp ne ptr %ts0, null
  br i1 %has_ts, label %slab_ok, label %alloc_slab

alloc_slab:
  %tot = shl i64 %stride, 4
  %ts_new = call ptr @malloc(i64 %tot)
  store ptr %ts_new, ptr %p9, align 8
  br label %slab_ok

slab_ok:
  %tslab = phi ptr [ %ts0, %entry ], [ %ts_new, %alloc_slab ]
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %has_w = icmp sgt i32 %n_tiles, 1
  br i1 %has_w, label %enq_l, label %run_t0

enq_l:
  %ti = phi i32 [ 1, %slab_ok ], [ %tin, %enq_next ]
  %ti64 = zext i32 %ti to i64
  %off_w = mul i64 %ti64, %stride
  %w_ictx = getelementptr inbounds i8, ptr %tslab, i64 %off_w
  %w_core = getelementptr inbounds i8, ptr %w_ictx, i64 %sz_i
  call void @avm_v15_clone_tile_ctx(ptr %w_ictx, ptr %w_core, ptr %ictx, ptr %core)

  %pp = getelementptr inbounds ptr, ptr %t_ptrs, i64 %ti64
  %pl = getelementptr inbounds i64, ptr %t_lens, i64 %ti64
  %p0 = getelementptr inbounds i32, ptr %t_r0s, i64 %ti64
  %p1 = getelementptr inbounds i32, ptr %t_r1s, i64 %ti64
  %tp = load ptr, ptr %pp, align 8
  %tl = load i64, ptr %pl, align 8
  %r0 = load i32, ptr %p0, align 4
  %r1 = load i32, ptr %p1, align 4
  %tl_lo = trunc i64 %tl to i32
  %tl_s  = lshr i64 %tl, 32
  %tl_hi = trunc i64 %tl_s to i32

  %t_cur = load atomic i32, ptr %p_tail monotonic, align 4
  %slot  = and i32 %t_cur, 32767
  %slot64 = zext i32 %slot to i64
  %j = getelementptr inbounds %AvmMtJob, ptr %jobs, i64 %slot64
  store i32 4, ptr %j, align 4
  %j1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %j2  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %j3  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %j4  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %j5  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %j6  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %j7  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %j8  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %j16 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %j17 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %j18 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  store i32 %is_inter, ptr %j1, align 4
  store i32 %use_bt,   ptr %j2, align 4
  store i32 %sb_bsl,   ptr %j3, align 4
  store i32 %sb_mi,    ptr %j4, align 4
  store i32 %r0,       ptr %j5, align 4
  store i32 %r1,       ptr %j6, align 4
  store i32 %tl_lo,    ptr %j7, align 4
  store i32 %tl_hi,    ptr %j8, align 4
  store ptr %w_ictx,   ptr %j16, align 8
  store ptr %w_core,   ptr %j17, align 8
  store ptr %tp,       ptr %j18, align 8
  %t_n = add i32 %t_cur, 1
  store atomic i32 %t_n, ptr %p_tail release, align 4
  %is_t1 = icmp eq i32 %ti, 1
  br i1 %is_t1, label %wake_now, label %enq_next

wake_now:
  call void @avm_mt_wake(ptr %pool)
  br label %enq_next

enq_next:
  %tin = add i32 %ti, 1
  %more = icmp slt i32 %tin, %n_tiles
  br i1 %more, label %enq_l, label %run_t0

run_t0:
  %tp0 = load ptr, ptr %t_ptrs, align 8
  %tl0 = load i64, ptr %t_lens, align 8
  %r00 = load i32, ptr %t_r0s, align 4
  %r10 = load i32, ptr %t_r1s, align 4
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr null)
  call void @avm_v15_dec_tile_range(ptr %ictx, ptr %core, ptr %tp0, i64 %tl0, i32 %is_inter, i32 %use_bt, i32 %sb_bsl, i32 %sb_mi, i32 %r00, i32 %r10)
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %pool)
  call void @avm_mt_pool_flush(ptr %pool)
  ret void
}

; Parallel 8-band AV2 In-Loop CDEF dispatcher on persistent %AvmMtPool (vtable slot 10)
define void @avm_mt_cdef(
    ptr %pool, ptr %y_buf, i32 %ys, ptr %u_buf, ptr %v_buf, i32 %uvs,
    i32 %fw, i32 %fh, i32 %damping, i32 %y_lvl, i32 %uv_lvl,
    ptr %src_y_in, ptr %src_u_in, ptr %src_v_in, ptr %mi_grid, i32 %mic) {
entry:
  %no_y = icmp eq i32 %y_lvl, 0
  %no_uv = icmp eq i32 %uv_lvl, 0
  %no_any = and i1 %no_y, %no_uv
  br i1 %no_any, label %ret_now, label %setup
ret_now:
  ret void
setup:
  %uv_h = lshr i32 %fh, 1
  %ys64 = zext i32 %ys to i64
  %fh64 = zext i32 %fh to i64
  %uvs64 = zext i32 %uvs to i64
  %uvh64 = zext i32 %uv_h to i64
  %yb = mul i64 %ys64, %fh64
  %uvb = mul i64 %uvs64, %uvh64
  %uvb2 = shl i64 %uvb, 1
  %need_sz = add i64 %yb, %uvb2
  %has_ext = icmp ne ptr %src_y_in, null
  br i1 %has_ext, label %use_ext, label %use_pool_sc
use_pool_sc:
  %p11 = getelementptr inbounds ptr, ptr %pool, i64 11
  %p12 = getelementptr inbounds i64, ptr %pool, i64 12
  %sc0 = load ptr, ptr %p11, align 8
  %sz0 = load i64, ptr %p12, align 8
  %ok_sz = icmp uge i64 %sz0, %need_sz
  %ok_sc = icmp ne ptr %sc0, null
  %ok_both = and i1 %ok_sc, %ok_sz
  br i1 %ok_both, label %pool_sc_ok, label %alloc_sc
alloc_sc:
  call void @free(ptr %sc0)
  %sc_new = call ptr @malloc(i64 %need_sz)
  store ptr %sc_new, ptr %p11, align 8
  store i64 %need_sz, ptr %p12, align 8
  br label %pool_sc_ok
pool_sc_ok:
  %sc_base = phi ptr [ %sc0, %use_pool_sc ], [ %sc_new, %alloc_sc ]
  %pu_p = getelementptr inbounds i8, ptr %sc_base, i64 %yb
  %pv_p = getelementptr inbounds i8, ptr %pu_p, i64 %uvb
  br label %do_copy
use_ext:
  br label %do_copy
do_copy:
  %sy = phi ptr [ %src_y_in, %use_ext ], [ %sc_base, %pool_sc_ok ]
  %su = phi ptr [ %src_u_in, %use_ext ], [ %pu_p, %pool_sc_ok ]
  %sv = phi ptr [ %src_v_in, %use_ext ], [ %pv_p, %pool_sc_ok ]
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %sy, ptr align 1 %y_buf, i64 %yb, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %su, ptr align 1 %u_buf, i64 %uvb, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %sv, ptr align 1 %v_buf, i64 %uvb, i1 false)

  %p_nw = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 3
  %nw = load i32, ptr %p_nw, align 4
  %nt0 = add i32 %nw, 1
  %nt = call i32 @llvm.smin.i32(i32 %nt0, i32 8)
  %use_mt0 = icmp sgt i32 %nt, 1
  %use_mt1 = icmp sge i32 %fh, 128
  %use_mt = and i1 %use_mt0, %use_mt1
  br i1 %use_mt, label %mt_go, label %st_go
st_go:
  call void @avm_v15_cdef_band_8bit(ptr %y_buf, i32 %ys, ptr %u_buf, ptr %v_buf, i32 %uvs, i32 %fw, i32 %fh, i32 %damping, i32 %y_lvl, i32 %uv_lvl, ptr %sy, ptr %su, ptr %sv, i32 0, i32 %fh, ptr %mi_grid, i32 %mic)
  ret void
mt_go:
  %n_blk = lshr i32 %fh, 3
  %b_num = add i32 %n_blk, %nt
  %b_num1 = sub i32 %b_num, 1
  %b_per = sdiv i32 %b_num1, %nt
  %rows_p = shl i32 %b_per, 3
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  br label %enq_l
enq_l:
  %ti = phi i32 [ 1, %mt_go ], [ %tin, %enq_next ]
  %y0 = mul i32 %ti, %rows_p
  %y1_0 = add i32 %y0, %rows_p
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %fh)
  %valid = icmp slt i32 %y0, %y1
  br i1 %valid, label %enq_one, label %enq_next
enq_one:
  %t_cur = load atomic i32, ptr %p_tail monotonic, align 4
  %slot = and i32 %t_cur, 32767
  %slot64 = zext i32 %slot to i64
  %j = getelementptr inbounds %AvmMtJob, ptr %jobs, i64 %slot64
  store i32 5, ptr %j, align 4
  %j1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %j2  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %j3  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %j4  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %j5  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %j6  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %j7  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %j8  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %j9  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 9
  %j10 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 10
  %j16 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %j17 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %j18 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  %j19 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 19
  %jex = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 20
  %j20 = getelementptr inbounds ptr, ptr %jex, i64 0
  %j21 = getelementptr inbounds ptr, ptr %jex, i64 1
  %j22 = getelementptr inbounds ptr, ptr %jex, i64 2
  store i32 %ys,      ptr %j1, align 4
  store i32 %uvs,     ptr %j2, align 4
  store i32 %fw,      ptr %j3, align 4
  store i32 %fh,      ptr %j4, align 4
  store i32 %damping, ptr %j5, align 4
  store i32 %y_lvl,   ptr %j6, align 4
  store i32 %uv_lvl,  ptr %j7, align 4
  store i32 %y0,      ptr %j8, align 4
  store i32 %y1,      ptr %j9, align 4
  store i32 %mic,     ptr %j10, align 4
  store ptr %y_buf,   ptr %j16, align 8
  store ptr %u_buf,   ptr %j17, align 8
  store ptr %v_buf,   ptr %j18, align 8
  store ptr %sy,      ptr %j19, align 8
  store ptr %su,      ptr %j20, align 8
  store ptr %sv,      ptr %j21, align 8
  store ptr %mi_grid, ptr %j22, align 8
  %t_n = add i32 %t_cur, 1
  store atomic i32 %t_n, ptr %p_tail release, align 4
  %is_t1 = icmp eq i32 %ti, 1
  br i1 %is_t1, label %wake_now, label %enq_next
wake_now:
  call void @avm_mt_wake(ptr %pool)
  br label %enq_next
enq_next:
  %tin = add i32 %ti, 1
  %more = icmp slt i32 %tin, %nt
  br i1 %more, label %enq_l, label %run_b0
run_b0:
  %y1_b0 = call i32 @llvm.smin.i32(i32 %rows_p, i32 %fh)
  call void @avm_v15_cdef_band_8bit(ptr %y_buf, i32 %ys, ptr %u_buf, ptr %v_buf, i32 %uvs, i32 %fw, i32 %fh, i32 %damping, i32 %y_lvl, i32 %uv_lvl, ptr %sy, ptr %su, ptr %sv, i32 0, i32 %y1_b0, ptr %mi_grid, i32 %mic)
  call void @avm_mt_pool_flush(ptr %pool)
  ret void
}

; Parallel 8-band AV2 NS_WIENER Y Loop Restoration dispatcher on persistent %AvmMtPool (vtable slot 13)
define void @avm_mt_lr(
    ptr %pool, ptr %cdef_y, ptr %lpf_y, ptr %dst_y_in,
    i32 %stride, i32 %w, i32 %h,
    ptr %filter16, ptr %unit_on, i32 %unit_sz_log2,
    ptr %tile_rows_sb, i32 %n_tile_rows) {
entry:
  %st64 = zext i32 %stride to i64
  %h64  = zext i32 %h to i64
  %yb   = mul i64 %st64, %h64
  %has_d = icmp ne ptr %dst_y_in, null
  br i1 %has_d, label %use_ext, label %use_sc
use_sc:
  %p11 = getelementptr inbounds ptr, ptr %pool, i64 11
  %p12 = getelementptr inbounds i64, ptr %pool, i64 12
  %sc0 = load ptr, ptr %p11, align 8
  %sz0 = load i64, ptr %p12, align 8
  %ok0 = icmp ne ptr %sc0, null
  %ok1 = icmp uge i64 %sz0, %yb
  %okb = and i1 %ok0, %ok1
  br i1 %okb, label %sc_ok, label %alloc_sc
alloc_sc:
  call void @free(ptr %sc0)
  %sc_n = call ptr @malloc(i64 %yb)
  store ptr %sc_n, ptr %p11, align 8
  store i64 %yb, ptr %p12, align 8
  br label %sc_ok
sc_ok:
  %sc_u = phi ptr [ %sc0, %use_sc ], [ %sc_n, %alloc_sc ]
  br label %go
use_ext:
  br label %go
go:
  %dst_y = phi ptr [ %dst_y_in, %use_ext ], [ %sc_u, %sc_ok ]
  %h63   = add i32 %h, 63
  %sb64h = lshr i32 %h63, 6
  %p_nw  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 3
  %nw    = load i32, ptr %p_nw, align 4
  %nt0   = add i32 %nw, 1
  %nt1   = call i32 @llvm.smin.i32(i32 %nt0, i32 8)
  %nt    = call i32 @llvm.smin.i32(i32 %nt1, i32 %sb64h)
  %use_mt = icmp sgt i32 %nt, 1
  br i1 %use_mt, label %mt_go, label %st_go
st_go:
  call void @avm_v15_ns_wiener_band_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, ptr %filter16, ptr %unit_on, i32 %unit_sz_log2, ptr %tile_rows_sb, i32 %n_tile_rows, i32 0, i32 %sb64h)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cdef_y, ptr align 1 %dst_y, i64 %yb, i1 false)
  ret void
mt_go:
  %num0 = add i32 %sb64h, %nt
  %num1 = sub i32 %num0, 1
  %sbp  = sdiv i32 %num1, %nt
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs   = load ptr, ptr %p_jobs, align 8
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  br label %enq_l
enq_l:
  %ti = phi i32 [ 1, %mt_go ], [ %tin, %enq_n ]
  %r0 = mul i32 %ti, %sbp
  %r1_0 = add i32 %r0, %sbp
  %r1 = call i32 @llvm.smin.i32(i32 %r1_0, i32 %sb64h)
  %ok_r = icmp slt i32 %r0, %r1
  br i1 %ok_r, label %enq_one, label %enq_n
enq_one:
  %tc = load atomic i32, ptr %p_tail monotonic, align 4
  %sl = and i32 %tc, 32767
  %sl64 = zext i32 %sl to i64
  %j = getelementptr inbounds %AvmMtJob, ptr %jobs, i64 %sl64
  store i32 6, ptr %j, align 4
  %j1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %j2  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %j3  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %j4  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %j5  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %j6  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %j7  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %j16 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  %j17 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 17
  %j18 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 18
  %j19 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 19
  %jex = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 20
  %j20 = getelementptr inbounds ptr, ptr %jex, i64 0
  %j21 = getelementptr inbounds ptr, ptr %jex, i64 1
  store i32 %stride,       ptr %j1, align 4
  store i32 %w,            ptr %j2, align 4
  store i32 %h,            ptr %j3, align 4
  store i32 %unit_sz_log2, ptr %j4, align 4
  store i32 %n_tile_rows,  ptr %j5, align 4
  store i32 %r0,           ptr %j6, align 4
  store i32 %r1,           ptr %j7, align 4
  store ptr %cdef_y,       ptr %j16, align 8
  store ptr %lpf_y,        ptr %j17, align 8
  store ptr %dst_y,        ptr %j18, align 8
  store ptr %filter16,     ptr %j19, align 8
  store ptr %unit_on,      ptr %j20, align 8
  store ptr %tile_rows_sb, ptr %j21, align 8
  %tn = add i32 %tc, 1
  store atomic i32 %tn, ptr %p_tail release, align 4
  %is1 = icmp eq i32 %ti, 1
  br i1 %is1, label %wk, label %enq_n
wk:
  call void @avm_mt_wake(ptr %pool)
  br label %enq_n
enq_n:
  %tin = add nuw nsw i32 %ti, 1
  %mc  = icmp slt i32 %tin, %nt
  br i1 %mc, label %enq_l, label %run_b0
run_b0:
  %r1_b0 = call i32 @llvm.smin.i32(i32 %sbp, i32 %sb64h)
  call void @avm_v15_ns_wiener_band_y_8bit(ptr %cdef_y, ptr %lpf_y, ptr %dst_y, i32 %stride, i32 %w, i32 %h, ptr %filter16, ptr %unit_on, i32 %unit_sz_log2, ptr %tile_rows_sb, i32 %n_tile_rows, i32 0, i32 %r1_b0)
  call void @avm_mt_pool_flush(ptr %pool)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cdef_y, ptr align 1 %dst_y, i64 %yb, i1 false)
  ret void
}

; Band-parallel AV2 Chroma NS_WIENER using the persistent worker pool
define void @avm_mt_lr_uv(
    ptr %pool, ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv_in,
    ptr %cdef_y, ptr %lpf_y,
    i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h,
    ptr %flt18, ptr %unit_on, i32 %unit_sz_uv_log2,
    ptr %tile_rows_sb, i32 %n_tile_rows) {
entry:
  %ptrs = alloca [8 x ptr], align 8
  %st64 = zext i32 %uv_st to i64
  %h64  = zext i32 %uv_h to i64
  %uvb  = mul i64 %st64, %h64
  %has_d = icmp ne ptr %dst_uv_in, null
  br i1 %has_d, label %use_ext, label %use_sc
use_sc:
  %p11 = getelementptr inbounds ptr, ptr %pool, i64 11
  %p12 = getelementptr inbounds i64, ptr %pool, i64 12
  %sc0 = load ptr, ptr %p11, align 8
  %sz0 = load i64, ptr %p12, align 8
  %ok0 = icmp ne ptr %sc0, null
  %ok1 = icmp uge i64 %sz0, %uvb
  %okb = and i1 %ok0, %ok1
  br i1 %okb, label %sc_ok, label %alloc_sc
alloc_sc:
  call void @free(ptr %sc0)
  %sc_n = call ptr @malloc(i64 %uvb)
  store ptr %sc_n, ptr %p11, align 8
  store i64 %uvb, ptr %p12, align 8
  br label %sc_ok
sc_ok:
  %sc_u = phi ptr [ %sc0, %use_sc ], [ %sc_n, %alloc_sc ]
  br label %go
use_ext:
  br label %go
go:
  %dst_uv = phi ptr [ %dst_uv_in, %use_ext ], [ %sc_u, %sc_ok ]
  %h31    = add i32 %uv_h, 31
  %sb64h  = lshr i32 %h31, 5
  %p_nw   = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 3
  %nw     = load i32, ptr %p_nw, align 4
  %nt0    = add i32 %nw, 1
  %nt1    = call i32 @llvm.smin.i32(i32 %nt0, i32 8)
  %nt     = call i32 @llvm.smin.i32(i32 %nt1, i32 %sb64h)
  %use_mt = icmp sgt i32 %nt, 1
  br i1 %use_mt, label %mt_go, label %st_go
st_go:
  call void @avm_v15_ns_wiener_band_uv_8bit(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv, ptr %cdef_y, ptr %lpf_y, i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h, ptr %flt18, ptr %unit_on, i32 %unit_sz_uv_log2, ptr %tile_rows_sb, i32 %n_tile_rows, i32 0, i32 %sb64h)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cdef_uv, ptr align 1 %dst_uv, i64 %uvb, i1 false)
  ret void
mt_go:
  %d0 = getelementptr inbounds [8 x ptr], ptr %ptrs, i64 0, i64 0
  %d1 = getelementptr inbounds [8 x ptr], ptr %ptrs, i64 0, i64 1
  %d2 = getelementptr inbounds [8 x ptr], ptr %ptrs, i64 0, i64 2
  %d3 = getelementptr inbounds [8 x ptr], ptr %ptrs, i64 0, i64 3
  %d4 = getelementptr inbounds [8 x ptr], ptr %ptrs, i64 0, i64 4
  %d5 = getelementptr inbounds [8 x ptr], ptr %ptrs, i64 0, i64 5
  %d6 = getelementptr inbounds [8 x ptr], ptr %ptrs, i64 0, i64 6
  %d7 = getelementptr inbounds [8 x ptr], ptr %ptrs, i64 0, i64 7
  store ptr %cdef_uv,      ptr %d0, align 8
  store ptr %lpf_uv,       ptr %d1, align 8
  store ptr %dst_uv,       ptr %d2, align 8
  store ptr %cdef_y,       ptr %d3, align 8
  store ptr %lpf_y,        ptr %d4, align 8
  store ptr %flt18,        ptr %d5, align 8
  store ptr %unit_on,      ptr %d6, align 8
  store ptr %tile_rows_sb, ptr %d7, align 8
  %num0 = add i32 %sb64h, %nt
  %num1 = sub i32 %num0, 1
  %sbp  = sdiv i32 %num1, %nt
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs   = load ptr, ptr %p_jobs, align 8
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  br label %enq_l
enq_l:
  %ti = phi i32 [ 1, %mt_go ], [ %tin, %enq_n ]
  %r0 = mul i32 %ti, %sbp
  %r1_0 = add i32 %r0, %sbp
  %r1 = call i32 @llvm.smin.i32(i32 %r1_0, i32 %sb64h)
  %ok_r = icmp slt i32 %r0, %r1
  br i1 %ok_r, label %enq_one, label %enq_n
enq_one:
  %tc = load atomic i32, ptr %p_tail monotonic, align 4
  %sl = and i32 %tc, 32767
  %sl64 = zext i32 %sl to i64
  %j = getelementptr inbounds %AvmMtJob, ptr %jobs, i64 %sl64
  store i32 7, ptr %j, align 4
  %j1  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 1
  %j2  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 2
  %j3  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 3
  %j4  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 4
  %j5  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 5
  %j6  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 6
  %j7  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 7
  %j8  = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 8
  %j16 = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 16
  store i32 %uv_st,           ptr %j1, align 4
  store i32 %y_st,            ptr %j2, align 4
  store i32 %uv_w,            ptr %j3, align 4
  store i32 %uv_h,            ptr %j4, align 4
  store i32 %unit_sz_uv_log2, ptr %j5, align 4
  store i32 %n_tile_rows,     ptr %j6, align 4
  store i32 %r0,              ptr %j7, align 4
  store i32 %r1,              ptr %j8, align 4
  store ptr %ptrs,            ptr %j16, align 8
  %tn = add i32 %tc, 1
  store atomic i32 %tn, ptr %p_tail release, align 4
  %is1 = icmp eq i32 %ti, 1
  br i1 %is1, label %wk, label %enq_n
wk:
  call void @avm_mt_wake(ptr %pool)
  br label %enq_n
enq_n:
  %tin = add nuw nsw i32 %ti, 1
  %mc  = icmp slt i32 %tin, %nt
  br i1 %mc, label %enq_l, label %run_b0
run_b0:
  %r1_b0 = call i32 @llvm.smin.i32(i32 %sbp, i32 %sb64h)
  call void @avm_v15_ns_wiener_band_uv_8bit(ptr %cdef_uv, ptr %lpf_uv, ptr %dst_uv, ptr %cdef_y, ptr %lpf_y, i32 %uv_st, i32 %y_st, i32 %uv_w, i32 %uv_h, ptr %flt18, ptr %unit_on, i32 %unit_sz_uv_log2, ptr %tile_rows_sb, i32 %n_tile_rows, i32 0, i32 %r1_b0)
  call void @avm_mt_pool_flush(ptr %pool)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %cdef_uv, ptr align 1 %dst_uv, i64 %uvb, i1 false)
  ret void
}

; Create a persistent worker pool with (nthreads - 1) background threads
define ptr @avm_mt_pool_create(i32 %nthreads) {
entry:
  %nt_cl0 = call i32 @llvm.smax.i32(i32 %nthreads, i32 1)
  %nt_cl = call i32 @llvm.smin.i32(i32 %nt_cl0, i32 16)
  %nw = sub i32 %nt_cl, 1
  %pool = call ptr @calloc(i64 1, i64 1024)
  store ptr @avm_mt_enqueue_mc, ptr %pool, align 8
  %p1 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 1
  %p2 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 2
  %p3 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 3
  store ptr @avm_mt_pool_flush, ptr %p1, align 8
  store ptr @avm_mt_deblock, ptr %p2, align 8
  store i32 %nw, ptr %p3, align 4
  %p5_ei = getelementptr inbounds ptr, ptr %pool, i64 5
  store ptr @avm_mt_enqueue_intra, ptr %p5_ei, align 8
  %p8_td = getelementptr inbounds ptr, ptr %pool, i64 8
  store ptr @avm_mt_dec_tiles, ptr %p8_td, align 8
  %p9_ts = getelementptr inbounds ptr, ptr %pool, i64 9
  store ptr null, ptr %p9_ts, align 8
  %p10_cd = getelementptr inbounds ptr, ptr %pool, i64 10
  store ptr @avm_mt_cdef, ptr %p10_cd, align 8
  %p11_cs = getelementptr inbounds ptr, ptr %pool, i64 11
  store ptr null, ptr %p11_cs, align 8
  %p12_cz = getelementptr inbounds i64, ptr %pool, i64 12
  store i64 0, ptr %p12_cz, align 8
  %p13_lr = getelementptr inbounds ptr, ptr %pool, i64 13
  store ptr @avm_mt_lr, ptr %p13_lr, align 8
  %p14_lu = getelementptr inbounds ptr, ptr %pool, i64 14
  store ptr @avm_mt_lr_uv, ptr %p14_lu, align 8

  %jobs = call ptr @malloc(i64 4194304)
  %slab = call ptr @malloc(i64 67108864)
  %thrs = call ptr @calloc(i64 16, i64 8)
  %barr = call ptr @calloc(i64 4096, i64 4)
  %p10 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %p11 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 15
  %p12 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 16
  %p23 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 23
  store ptr %jobs, ptr %p10, align 8
  store ptr %slab, ptr %p11, align 8
  store ptr %thrs, ptr %p12, align 8
  store ptr %barr, ptr %p23, align 8

  %p_mtx = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 17
  %p_cnd = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 18
  %_mi = call i32 @pthread_mutex_init(ptr %p_mtx, ptr null)
  %_ci = call i32 @pthread_cond_init(ptr %p_cnd, ptr null)

  br label %spawn
spawn:
  %i = phi i32 [ 0, %entry ], [ %i_n, %spawn_b ]
  %done = icmp sge i32 %i, %nw
  br i1 %done, label %exit, label %spawn_b
spawn_b:
  %i64 = zext i32 %i to i64
  %pt = getelementptr inbounds ptr, ptr %thrs, i64 %i64
  %_rc = call i32 @pthread_create(ptr %pt, ptr null, ptr @avm_mt_worker_main, ptr %pool)
  %i_n = add nuw nsw i32 %i, 1
  br label %spawn
exit:
  ret ptr %pool
}

; Destroy a persistent worker pool cleanly
define void @avm_mt_pool_destroy(ptr %pool) {
entry:
  %is_n = icmp eq ptr %pool, null
  br i1 %is_n, label %ret_n, label %do_shut
ret_n:
  ret void
do_shut:
  %p_nw   = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 3
  %p_shut = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 4
  %p_mtx  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 17
  %p_cnd  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 18
  %nw = load i32, ptr %p_nw, align 4
  %_l = call i32 @pthread_mutex_lock(ptr %p_mtx)
  store atomic i32 1, ptr %p_shut release, align 4
  %_b = call i32 @pthread_cond_broadcast(ptr %p_cnd)
  %_u = call i32 @pthread_mutex_unlock(ptr %p_mtx)

  %p_thrs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 16
  %thrs = load ptr, ptr %p_thrs, align 8
  br label %join
join:
  %i = phi i32 [ 0, %do_shut ], [ %i_n, %join_b ]
  %jd = icmp sge i32 %i, %nw
  br i1 %jd, label %cleanup, label %join_b
join_b:
  %i64 = zext i32 %i to i64
  %pt = getelementptr inbounds ptr, ptr %thrs, i64 %i64
  %tid = load ptr, ptr %pt, align 8
  %_j = call i32 @pthread_join(ptr %tid, ptr null)
  %i_n = add nuw nsw i32 %i, 1
  br label %join

cleanup:
  %_cd = call i32 @pthread_cond_destroy(ptr %p_cnd)
  %_md = call i32 @pthread_mutex_destroy(ptr %p_mtx)
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %p_slab = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 15
  %p_barr = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 23
  %jobs = load ptr, ptr %p_jobs, align 8
  %slab = load ptr, ptr %p_slab, align 8
  %barr = load ptr, ptr %p_barr, align 8
  %p9_fr = getelementptr inbounds ptr, ptr %pool, i64 9
  %tslab = load ptr, ptr %p9_fr, align 8
  call void @free(ptr %tslab)
  %p11_fr = getelementptr inbounds ptr, ptr %pool, i64 11
  %csc = load ptr, ptr %p11_fr, align 8
  call void @free(ptr %csc)
  call void @free(ptr %barr)
  call void @free(ptr %jobs)
  call void @free(ptr %slab)
  call void @free(ptr %thrs)
  call void @free(ptr %pool)
  ret void
}

; ============================================================================
; Engine 2: Multi-GOP + Within-Frame Parallel MP4 Decoder (@avm_v15_dec_mp4_mt)
; ============================================================================

; Check whether an AV2 MP4 sample starts a new keyframe GOP (contains OBU_SEQUENCE_HEADER type=1)
define internal i32 @avm_sample_is_key(ptr %data, i64 %sz) {
entry:
  %br = alloca { ptr, i64, i64 }, align 8
  %ot = alloca i32, align 4
  %osz = alloca i64, align 8
  %ext = alloca i32, align 4
  call void @av2_br_init(ptr %br, ptr %data, i64 %sz)
  %p_bpos = getelementptr inbounds { ptr, i64, i64 }, ptr %br, i32 0, i32 2
  %tot_bits = shl i64 %sz, 3
  br label %scan
scan:
  %bp = load i64, ptr %p_bpos, align 8
  %done = icmp uge i64 %bp, %tot_bits
  br i1 %done, label %ret0, label %step
step:
  %rc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %ot, ptr %osz, ptr %ext)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %chk, label %ret0
chk:
  %t = load i32, ptr %ot, align 4
  %is_seq = icmp eq i32 %t, 1
  br i1 %is_seq, label %ret1, label %next
next:
  %bp_h = load i64, ptr %p_bpos, align 8
  %os = load i64, ptr %osz, align 8
  %os_bits = shl i64 %os, 3
  %bp_n = add i64 %bp_h, %os_bits
  store i64 %bp_n, ptr %p_bpos, align 8
  br label %scan
ret1:
  ret i32 1
ret0:
  ret i32 0
}

%GopTask = type {
  ptr,        ; 0: mp4_buf
  ptr,        ; 1: offs (i64*)
  ptr,        ; 2: szs (i32*)
  ptr,        ; 3: out_yuv_all (or null for discard)
  i32,        ; 4: start_f
  i32,        ; 5: end_f
  i32,        ; 6: w
  i32,        ; 7: h
  i32,        ; 8: inner_threads
  i32,        ; 9: rc_err
  ptr,        ; 10: pre_pool (pre-created by dec_mp4_mt for cross-GOP work stealing)
  ptr         ; 11: help_pool (sibling pool to help after finishing own 1T GOP)
}

define internal ptr @avm_gop_worker(ptr %arg) {
entry:
  %p_buf = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 0
  %p_off = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 1
  %p_sz  = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 2
  %p_out = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 3
  %p_sf  = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 4
  %p_ef  = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 5
  %p_w   = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 6
  %p_h   = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 7
  %p_it  = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 8
  %p_rc  = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 9

  %buf = load ptr, ptr %p_buf, align 8
  %offs = load ptr, ptr %p_off, align 8
  %szs = load ptr, ptr %p_sz, align 8
  %out_all = load ptr, ptr %p_out, align 8
  %sf = load i32, ptr %p_sf, align 4
  %ef = load i32, ptr %p_ef, align 4
  %w = load i32, ptr %p_w, align 4
  %h = load i32, ptr %p_h, align 4
  %it = load i32, ptr %p_it, align 4

  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %y_sz = mul i64 %w64, %h64
  %uv_w64 = lshr i64 %w64, 1
  %uv_h64 = lshr i64 %h64, 1
  %uv_sz = mul i64 %uv_w64, %uv_h64
  %uv2_sz = shl i64 %uv_sz, 1
  %frm_sz = add i64 %y_sz, %uv2_sz
  %uv_w = trunc i64 %uv_w64 to i32

  %ictx = call ptr @malloc(i64 262144)
  %core = call ptr @malloc(i64 65536)
  %mir_g = add i64 %h64, 3
  %mir_g2 = lshr i64 %mir_g, 2
  %mic_g = add i64 %w64, 3
  %mic_g2 = lshr i64 %mic_g, 2
  %mig_n = mul i64 %mir_g2, %mic_g2
  %mig_sz = shl i64 %mig_n, 4
  %p_pre0 = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 10
  %pre_p0 = load ptr, ptr %p_pre0, align 8
  %p_hlp0 = getelementptr inbounds %GopTask, ptr %arg, i32 0, i32 11
  %hlp_p0 = load ptr, ptr %p_hlp0, align 8
  %has_pre0 = icmp ne ptr %pre_p0, null
  %use_pool = icmp sgt i32 %it, 1
  %alloc_async = or i1 %use_pool, %has_pre0
  %mig_cnt = select i1 %alloc_async, i64 4, i64 1
  %mig_tot = mul i64 %mig_sz, %mig_cnt
  %mig  = call ptr @malloc(i64 %mig_tot)
  %dpb_cnt = select i1 %alloc_async, i64 13, i64 9
  %dpb_sz = mul i64 %frm_sz, %dpb_cnt
  %dpb  = call ptr @malloc(i64 %dpb_sz)
  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mig, ptr %dpb, i64 %y_sz, i64 %uv_sz)
  %off8 = mul i64 %frm_sz, 8
  %y8 = getelementptr inbounds i8, ptr %dpb, i64 %off8
  %u8 = getelementptr inbounds i8, ptr %y8, i64 %y_sz
  %v8 = getelementptr inbounds i8, ptr %u8, i64 %uv_sz
  call void @avm_v15_dec_set_pool_slot(ptr %ictx, i32 8, ptr %y8, ptr %u8, ptr %v8)

  br i1 %alloc_async, label %mk_pool, label %no_pool
mk_pool:
  br label %reg_extra
reg_extra:
  %es = phi i32 [ 9, %mk_pool ], [ %es_n, %reg_extra ]
  %es64 = zext i32 %es to i64
  %eoff = mul i64 %frm_sz, %es64
  %ey = getelementptr inbounds i8, ptr %dpb, i64 %eoff
  %eu = getelementptr inbounds i8, ptr %ey, i64 %y_sz
  %ev = getelementptr inbounds i8, ptr %eu, i64 %uv_sz
  call void @avm_v15_dec_set_pool_slot(ptr %ictx, i32 %es, ptr %ey, ptr %eu, ptr %ev)
  %es_n = add nuw nsw i32 %es, 1
  %es_d = icmp sge i32 %es_n, 13
  br i1 %es_d, label %mk_pool_go, label %reg_extra
mk_pool_go:
  br i1 %has_pre0, label %use_pre_p, label %mk_own_p
use_pre_p:
  br i1 %use_pool, label %attach_now, label %run_f
attach_now:
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %pre_p0)
  br label %run_f
mk_own_p:
  %pool_own = call ptr @avm_mt_pool_create(i32 %it)
  call void @avm_mt_pool_set_async(ptr %pool_own, i32 1)
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %pool_own)
  br label %run_f
no_pool:
  br label %run_f

run_f:
  %pool = phi ptr [ %pre_p0, %use_pre_p ], [ %pre_p0, %attach_now ], [ %pool_own, %mk_own_p ], [ null, %no_pool ]
  %own_pool = phi i1 [ false, %use_pre_p ], [ false, %attach_now ], [ true, %mk_own_p ], [ false, %no_pool ]
  %p_act0 = phi i1 [ false, %use_pre_p ], [ true, %attach_now ], [ true, %mk_own_p ], [ false, %no_pool ]
  %ow = alloca i32, align 4
  %oh = alloca i32, align 4
  %zy = alloca ptr, align 8
  %zu = alloca ptr, align 8
  %zv = alloca ptr, align 8
  %scr_p = alloca ptr, align 8
  store ptr null, ptr %scr_p, align 8
  %has_out = icmp ne ptr %out_all, null
  br label %floop

floop:
  %f = phi i32 [ %sf, %run_f ], [ %f_n, %flatch ]
  %errs = phi i32 [ 0, %run_f ], [ %errs_n, %flatch ]
  %subm = phi i32 [ 0, %run_f ], [ %subm_n, %flatch ]
  %pact = phi i1 [ %p_act0, %run_f ], [ %pact_n, %flatch ]
  %fd = icmp sge i32 %f, %ef
  br i1 %fd, label %drain_gop, label %fbody

fbody:
  br i1 %pact, label %prep_async_f, label %chk_dyn_hlp
chk_dyn_hlp:
  br i1 %has_pre0, label %poll_hlp, label %fbody_go
poll_hlp:
  %p_hr = getelementptr inbounds i8, ptr %pool, i64 60
  %hr_v = load atomic i32, ptr %p_hr acquire, align 4
  %hr_go = icmp ne i32 %hr_v, 0
  br i1 %hr_go, label %enable_dyn, label %fbody_go
enable_dyn:
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %pool)
  br label %prep_async_f
prep_async_f:
  %subm_a = phi i32 [ %subm, %fbody ], [ 0, %enable_dyn ]
  call void @avm_mt_wait_inflight(ptr %pool, i32 %subm_a, i32 4)
  %mslot = and i32 %subm_a, 3
  %ms64 = zext i32 %mslot to i64
  %moff = mul i64 %ms64, %mig_sz
  %mig_cur = getelementptr inbounds i8, ptr %mig, i64 %moff
  call void @avm_v15_dec_set_mi_grid(ptr %ictx, ptr %mig_cur)
  br label %fbody_go
fbody_go:
  %pact_n = phi i1 [ false, %chk_dyn_hlp ], [ false, %poll_hlp ], [ true, %prep_async_f ]
  %subm_cur = phi i32 [ %subm, %chk_dyn_hlp ], [ %subm, %poll_hlp ], [ %subm_a, %prep_async_f ]
  %f64 = zext i32 %f to i64
  %po = getelementptr inbounds i64, ptr %offs, i64 %f64
  %ps = getelementptr inbounds i32, ptr %szs, i64 %f64
  %fo = load i64, ptr %po, align 8
  %fs = load i32, ptr %ps, align 4
  %fs64 = zext i32 %fs to i64
  %sp = getelementptr inbounds i8, ptr %buf, i64 %fo

  br i1 %has_out, label %use_out, label %try_zc

use_out:
  %foff = mul i64 %f64, %frm_sz
  %oy = getelementptr inbounds i8, ptr %out_all, i64 %foff
  %ou = getelementptr inbounds i8, ptr %oy, i64 %y_sz
  %ov = getelementptr inbounds i8, ptr %ou, i64 %uv_sz
  br label %do_call

try_zc:
  %zc_ok = call i32 @avm_v15_dec_get_free_dpb(ptr %ictx, ptr %zy, ptr %zu, ptr %zv)
  %is_zc = icmp ne i32 %zc_ok, 0
  br i1 %is_zc, label %use_zc, label %use_scr

use_zc:
  %zpy = load ptr, ptr %zy, align 8
  %zpu = load ptr, ptr %zu, align 8
  %zpv = load ptr, ptr %zv, align 8
  br label %do_call

use_scr:
  %scr0 = load ptr, ptr %scr_p, align 8
  %scr_null = icmp eq ptr %scr0, null
  br i1 %scr_null, label %alloc_scr, label %have_scr
alloc_scr:
  %scr_new = call ptr @malloc(i64 %frm_sz)
  store ptr %scr_new, ptr %scr_p, align 8
  br label %have_scr
have_scr:
  %scr = phi ptr [ %scr0, %use_scr ], [ %scr_new, %alloc_scr ]
  %su = getelementptr inbounds i8, ptr %scr, i64 %y_sz
  %sv = getelementptr inbounds i8, ptr %su, i64 %uv_sz
  br label %do_call

do_call:
  %dst_f = phi ptr [ %oy, %use_out ], [ %zpy, %use_zc ], [ %scr, %have_scr ]
  %dst_u = phi ptr [ %ou, %use_out ], [ %zpu, %use_zc ], [ %su, %have_scr ]
  %dst_v = phi ptr [ %ov, %use_out ], [ %zpv, %use_zc ], [ %sv, %have_scr ]

  %rc = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %sp, i64 %fs64, ptr %dst_f, ptr %dst_u, ptr %dst_v, i32 %w, i32 %uv_w, ptr %ow, ptr %oh)
  %is_e = icmp ne i32 %rc, 0
  %ei = zext i1 %is_e to i32
  %errs_n = add i32 %errs, %ei
  br label %flatch

flatch:
  %f_n = add nuw nsw i32 %f, 1
  %subm_n = add nuw nsw i32 %subm_cur, 1
  br label %floop

drain_gop:
  br i1 %pact, label %do_drain_gop, label %chk_mark_done
do_drain_gop:
  call void @avm_mt_pool_flush(ptr %pool)
  br label %chk_mark_done
chk_mark_done:
  %has_p_dr = icmp ne ptr %pool, null
  br i1 %has_p_dr, label %mark_gd, label %chk_hlp_1t
mark_gd:
  %p_gd = getelementptr inbounds i8, ptr %pool, i64 56
  store atomic i32 1, ptr %p_gd release, align 4
  %p_sp_g = getelementptr inbounds ptr, ptr %pool, i64 6
  %sp_g = load atomic ptr, ptr %p_sp_g acquire, align 8
  %has_sp_g = icmp ne ptr %sp_g, null
  br i1 %has_sp_g, label %help_sib_init, label %chk_hlp_1t
chk_hlp_1t:
  %has_hlp = icmp ne ptr %hlp_p0, null
  br i1 %has_hlp, label %sig_hlp, label %cleanup
sig_hlp:
  %p_hr_s = getelementptr inbounds i8, ptr %hlp_p0, i64 60
  store atomic i32 1, ptr %p_hr_s release, align 4
  br label %help_sib_init
help_sib_init:
  %sib_p = phi ptr [ %sp_g, %mark_gd ], [ %hlp_p0, %sig_hlp ]
  br label %help_sib
help_sib:
  %p_sgd = getelementptr inbounds i8, ptr %sib_p, i64 56
  %sgd = load atomic i32, ptr %p_sgd acquire, align 4
  %sib_done = icmp ne i32 %sgd, 0
  br i1 %sib_done, label %cleanup, label %help_sib_step
help_sib_step:
  %hs_ok = call i32 @avm_mt_try_steal_one(ptr %sib_p)
  %hs_did = icmp ne i32 %hs_ok, 0
  br i1 %hs_did, label %help_sib, label %help_sib_y
help_sib_y:
  %_hsy = call i32 @sched_yield()
  br label %help_sib

cleanup:
  store i32 %errs, ptr %p_rc, align 4
  br i1 %own_pool, label %dest_own, label %free_mem
dest_own:
  call void @avm_mt_pool_destroy(ptr %pool)
  br label %free_mem
free_mem:
  %scr_f = load ptr, ptr %scr_p, align 8
  call void @free(ptr %scr_f)
  call void @free(ptr %dpb)
  call void @free(ptr %mig)
  call void @free(ptr %core)
  call void @free(ptr %ictx)
  ret ptr null
}

; Top-level Multi-Threaded AV2 MP4 Decoder
; Returns number of decoded frames on success, negative on error.
define i32 @avm_v15_dec_mp4_mt(ptr %mp4_buf, i64 %mp4_sz, i32 %nthreads,
                               ptr %out_yuv_all, ptr %out_w, ptr %out_h) {
entry:
  %info = alloca %Mp4Av2Info, align 8
  %pr = call i32 @av2_mp4_demux(ptr %mp4_buf, i64 %mp4_sz, ptr %info)
  %bad_d = icmp ne i32 %pr, 0
  br i1 %bad_d, label %ret_err, label %get_s

ret_err:
  ret i32 -1

get_s:
  %p_w = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 0
  %p_h = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 1
  %p_nf = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 3
  %w = load i32, ptr %p_w, align 4
  %h = load i32, ptr %p_h, align 4
  %nf = load i32, ptr %p_nf, align 4
  store i32 %w, ptr %out_w, align 4
  store i32 %h, ptr %out_h, align 4

  %offs = call ptr @malloc(i64 65536)
  %szs  = call ptr @malloc(i64 32768)
  %_ns = call i32 @av2_mp4_get_samples(ptr %mp4_buf, ptr %info, ptr %offs, ptr %szs, i32 8192)

  ; Find keyframe sample indices (up to 64 GOPs)
  %gstarts = alloca [64 x i32], align 4
  store i32 0, ptr %gstarts, align 4
  br label %kf_scan

kf_scan:
  %fi = phi i32 [ 1, %get_s ], [ %fi_n, %kf_latch ]
  %ng = phi i32 [ 1, %get_s ], [ %ng_n, %kf_latch ]
  %kd = icmp sge i32 %fi, %nf
  %gmax = icmp sge i32 %ng, 64
  %kstop = or i1 %kd, %gmax
  br i1 %kstop, label %plan_mt, label %kf_body

kf_body:
  %fi64 = zext i32 %fi to i64
  %po = getelementptr inbounds i64, ptr %offs, i64 %fi64
  %ps = getelementptr inbounds i32, ptr %szs, i64 %fi64
  %fo = load i64, ptr %po, align 8
  %fs = load i32, ptr %ps, align 4
  %fs64 = zext i32 %fs to i64
  %sp = getelementptr inbounds i8, ptr %mp4_buf, i64 %fo
  %isk = call i32 @avm_sample_is_key(ptr %sp, i64 %fs64)
  %is_kf = icmp ne i32 %isk, 0
  br i1 %is_kf, label %kf_add, label %kf_latch

kf_add:
  %ng64 = zext i32 %ng to i64
  %pg = getelementptr inbounds [64 x i32], ptr %gstarts, i64 0, i64 %ng64
  store i32 %fi, ptr %pg, align 4
  %ng_a = add nuw nsw i32 %ng, 1
  br label %kf_latch

kf_latch:
  %ng_n = phi i32 [ %ng, %kf_body ], [ %ng_a, %kf_add ]
  %fi_n = add nuw nsw i32 %fi, 1
  br label %kf_scan

plan_mt:
  %nt0 = call i32 @llvm.smax.i32(i32 %nthreads, i32 1)
  %nt  = call i32 @llvm.smin.i32(i32 %nt0, i32 16)
  %ng_act = call i32 @llvm.smin.i32(i32 %ng, i32 %nt)
  %inner_t0 = sdiv i32 %nt, %ng_act
  %inner_t = call i32 @llvm.smax.i32(i32 %inner_t0, i32 1)

  %tasks = alloca [16 x %GopTask], align 8
  %tids  = alloca [16 x ptr], align 8
  %pools = alloca [16 x ptr], align 8

  ; First pass: plan GOP thread budgets & pre-create pools for cross-GOP work stealing
  br label %gplan

gplan:
  %gp = phi i32 [ 0, %plan_mt ], [ %gp_n, %gplan_next ]
  %rem_t = phi i32 [ %nt, %plan_mt ], [ %rem_t_n, %gplan_next ]
  %gpd = icmp sge i32 %gp, %ng_act
  br i1 %gpd, label %link_pools, label %gplan_b

gplan_b:
  %gp64 = zext i32 %gp to i64
  %gp_start = getelementptr inbounds [64 x i32], ptr %gstarts, i64 0, i64 %gp64
  %sf_g = load i32, ptr %gp_start, align 4
  %g_next = add nuw nsw i32 %gp, 1
  %is_last = icmp eq i32 %g_next, %ng_act
  %gn64 = zext i32 %g_next to i64
  %gp_end = getelementptr inbounds [64 x i32], ptr %gstarts, i64 0, i64 %gn64
  %ef_mid = load i32, ptr %gp_end, align 4
  %ef_g = select i1 %is_last, i32 %nf, i32 %ef_mid

  %len_g = sub i32 %ef_g, %sf_g
  %num0 = mul i32 %nt, %len_g
  %nf_half = lshr i32 %nf, 1
  %num1 = add i32 %num0, %nf_half
  %tg_prop = sdiv i32 %num1, %nf
  %g_left = sub i32 %ng_act, %g_next
  %tg_max = sub i32 %rem_t, %g_left
  %tg_c0 = call i32 @llvm.smax.i32(i32 %tg_prop, i32 1)
  %tg_c1 = call i32 @llvm.smin.i32(i32 %tg_c0, i32 %tg_max)
  %tg_act = select i1 %is_last, i32 %rem_t, i32 %tg_c1
  %rem_t_n = sub i32 %rem_t, %tg_act

  %need_pp = icmp sgt i32 %tg_act, 1
  br i1 %need_pp, label %mk_pp, label %no_pp
mk_pp:
  %pp_new = call ptr @avm_mt_pool_create(i32 %tg_act)
  call void @avm_mt_pool_set_async(ptr %pp_new, i32 1)
  br label %gplan_store
no_pp:
  br label %gplan_store
gplan_store:
  %pp_cur = phi ptr [ %pp_new, %mk_pp ], [ null, %no_pp ]
  %p_pl = getelementptr inbounds [16 x ptr], ptr %pools, i64 0, i64 %gp64
  store ptr %pp_cur, ptr %p_pl, align 8
  %tk = getelementptr inbounds [16 x %GopTask], ptr %tasks, i64 0, i64 %gp64
  %t0 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 0
  %t1 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 1
  %t2 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 2
  %t3 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 3
  %t4 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 4
  %t5 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 5
  %t6 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 6
  %t7 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 7
  %t8 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 8
  %t9 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 9
  %t10 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 10
  %t11 = getelementptr inbounds %GopTask, ptr %tk, i32 0, i32 11
  store ptr %mp4_buf, ptr %t0, align 8
  store ptr %offs, ptr %t1, align 8
  store ptr %szs, ptr %t2, align 8
  store ptr %out_yuv_all, ptr %t3, align 8
  store i32 %sf_g, ptr %t4, align 4
  store i32 %ef_g, ptr %t5, align 4
  store i32 %w, ptr %t6, align 4
  store i32 %h, ptr %t7, align 4
  store i32 %tg_act, ptr %t8, align 4
  store i32 0, ptr %t9, align 4
  store ptr %pp_cur, ptr %t10, align 8
  store ptr null, ptr %t11, align 8
  br label %gplan_next
gplan_next:
  %gp_n = add nuw nsw i32 %gp, 1
  br label %gplan

link_pools:
  ; Special case: 2T on 2 unbalanced GOPs -> create 0-worker helper pool on longer GOP
  %is_2t = icmp eq i32 %nt, 2
  %is_2g = icmp eq i32 %ng_act, 2
  %chk_2t2g = and i1 %is_2t, %is_2g
  br i1 %chk_2t2g, label %chk_unbal2, label %chk_sib_link
chk_unbal2:
  %g0_sf_p = getelementptr inbounds %GopTask, ptr %tasks, i64 0, i32 4
  %g0_ef_p = getelementptr inbounds %GopTask, ptr %tasks, i64 0, i32 5
  %g1_sf_p = getelementptr inbounds %GopTask, ptr %tasks, i64 1, i32 4
  %g1_ef_p = getelementptr inbounds %GopTask, ptr %tasks, i64 1, i32 5
  %g0_sf = load i32, ptr %g0_sf_p, align 4
  %g0_ef = load i32, ptr %g0_ef_p, align 4
  %g1_sf = load i32, ptr %g1_sf_p, align 4
  %g1_ef = load i32, ptr %g1_ef_p, align 4
  %l0 = sub i32 %g0_ef, %g0_sf
  %l1 = sub i32 %g1_ef, %g1_sf
  %l0_gt = icmp sgt i32 %l0, %l1
  %l1_gt = icmp sgt i32 %l1, %l0
  %unbal = or i1 %l0_gt, %l1_gt
  br i1 %unbal, label %mk_2t_hlp, label %chk_sib_link
mk_2t_hlp:
  %hp0 = call ptr @avm_mt_pool_create(i32 1)
  call void @avm_mt_pool_set_async(ptr %hp0, i32 1)
  %long_i = select i1 %l0_gt, i64 0, i64 1
  %shrt_i = select i1 %l0_gt, i64 1, i64 0
  %p_pl_l = getelementptr inbounds [16 x ptr], ptr %pools, i64 0, i64 %long_i
  store ptr %hp0, ptr %p_pl_l, align 8
  %p_tk_lp = getelementptr inbounds [16 x %GopTask], ptr %tasks, i64 0, i64 %long_i, i32 10
  store ptr %hp0, ptr %p_tk_lp, align 8
  %p_tk_sh = getelementptr inbounds [16 x %GopTask], ptr %tasks, i64 0, i64 %shrt_i, i32 11
  store ptr %hp0, ptr %p_tk_sh, align 8
  br label %gspawn
chk_sib_link:
  %has_sib = icmp sge i32 %ng_act, 2
  br i1 %has_sib, label %lp_loop, label %gspawn
lp_loop:
  %li = phi i32 [ 0, %chk_sib_link ], [ %li_n, %lp_next ]
  %lid = icmp sge i32 %li, %ng_act
  br i1 %lid, label %gspawn, label %lp_b
lp_b:
  %li64 = zext i32 %li to i64
  %p_la = getelementptr inbounds [16 x ptr], ptr %pools, i64 0, i64 %li64
  %la = load ptr, ptr %p_la, align 8
  %la_ok = icmp ne ptr %la, null
  br i1 %la_ok, label %lp_set, label %lp_next
lp_set:
  %ln0 = add nuw nsw i32 %li, 1
  %ln_w = icmp sge i32 %ln0, %ng_act
  %ln = select i1 %ln_w, i32 0, i32 %ln0
  %ln64 = zext i32 %ln to i64
  %p_lb = getelementptr inbounds [16 x ptr], ptr %pools, i64 0, i64 %ln64
  %lb = load ptr, ptr %p_lb, align 8
  %p_sp_set = getelementptr inbounds ptr, ptr %la, i64 6
  store atomic ptr %lb, ptr %p_sp_set release, align 8
  br label %lp_next
lp_next:
  %li_n = add nuw nsw i32 %li, 1
  br label %lp_loop

gspawn:
  %g = phi i32 [ 1, %mk_2t_hlp ], [ 1, %chk_sib_link ], [ 1, %lp_loop ], [ %g_n, %gspawn_b ]
  %gd = icmp sge i32 %g, %ng_act
  br i1 %gd, label %gjoin, label %gspawn_b

gspawn_b:
  %g64 = zext i32 %g to i64
  %tk_s = getelementptr inbounds [16 x %GopTask], ptr %tasks, i64 0, i64 %g64
  %ptid = getelementptr inbounds [16 x ptr], ptr %tids, i64 0, i64 %g64
  %_pc = call i32 @pthread_create(ptr %ptid, ptr null, ptr @avm_gop_worker, ptr %tk_s)
  %g_n = add nuw nsw i32 %g, 1
  br label %gspawn

gjoin:
  %_ri0 = call ptr @avm_gop_worker(ptr %tasks)
  br label %gjoin_loop

gjoin_loop:
  %gj = phi i32 [ 1, %gjoin ], [ %gj_n, %gjoin_b ]
  %gjd = icmp sge i32 %gj, %ng_act
  br i1 %gjd, label %g_dest_pools, label %gjoin_b

gjoin_b:
  %gj64 = zext i32 %gj to i64
  %pjid = getelementptr inbounds [16 x ptr], ptr %tids, i64 0, i64 %gj64
  %jid = load ptr, ptr %pjid, align 8
  %_pj = call i32 @pthread_join(ptr %jid, ptr null)
  %gj_n = add nuw nsw i32 %gj, 1
  br label %gjoin_loop

g_dest_pools:
  %dp = phi i32 [ 0, %gjoin_loop ], [ %dp_n, %g_dest_b ]
  %dpd = icmp sge i32 %dp, %ng_act
  br i1 %dpd, label %g_done, label %g_dest_b
g_dest_b:
  %dp64 = zext i32 %dp to i64
  %p_dp = getelementptr inbounds [16 x ptr], ptr %pools, i64 0, i64 %dp64
  %dp_ptr = load ptr, ptr %p_dp, align 8
  call void @avm_mt_pool_destroy(ptr %dp_ptr)
  %dp_n = add nuw nsw i32 %dp, 1
  br label %g_dest_pools

g_done:
  call void @free(ptr %szs)
  call void @free(ptr %offs)
  ret i32 %nf
}

; ============================================================================
; Engine 3: Multi-Threaded Tile-Parallel Pure-IR AV2 Encoder & Decoder
; ============================================================================
%QtEncTileTask = type {
  ptr, ptr, ptr,      ; 0..2: y_src, u_src, v_src
  ptr, ptr, ptr,      ; 3..5: ry_io, ru_io, rv_io
  i32, i32, i32,      ; 6..8: w, th, is_inter
  i32, i32, i32,      ; 9..11: base_q, split_th, skip_th
  ptr, i64,           ; 12..13: tile_out, tile_cap
  i64,                ; 14: out_len
  ptr, ptr, ptr,      ; 15..17: gy_full, gu_full, gv_full
  ptr, ptr, ptr,      ; 18..20: py_full, pu_full, pv_full
  i32, i32            ; 21..22: full_h, y0
}

define internal ptr @qt_enc_tile_worker(ptr %arg) {
entry:
  %p0  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 0
  %p1  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 1
  %p2  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 2
  %p3  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 3
  %p4  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 4
  %p5  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 5
  %p6  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 6
  %p7  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 7
  %p8  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 8
  %p9  = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 9
  %p10 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 10
  %p11 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 11
  %p12 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 12
  %p13 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 13
  %p14 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 14
  %p15 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 15
  %p16 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 16
  %p17 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 17
  %p18 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 18
  %p19 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 19
  %p20 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 20
  %p21 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 21
  %p22 = getelementptr inbounds %QtEncTileTask, ptr %arg, i32 0, i32 22
  %ys  = load ptr, ptr %p0, align 8
  %us  = load ptr, ptr %p1, align 8
  %vs  = load ptr, ptr %p2, align 8
  %ry  = load ptr, ptr %p3, align 8
  %ru  = load ptr, ptr %p4, align 8
  %rv  = load ptr, ptr %p5, align 8
  %w   = load i32, ptr %p6, align 4
  %th  = load i32, ptr %p7, align 4
  %isi = load i32, ptr %p8, align 4
  %bq  = load i32, ptr %p9, align 4
  %sp  = load i32, ptr %p10, align 4
  %sk  = load i32, ptr %p11, align 4
  %ob  = load ptr, ptr %p12, align 8
  %oc  = load i64, ptr %p13, align 8
  %gy  = load ptr, ptr %p15, align 8
  %gu  = load ptr, ptr %p16, align 8
  %gv  = load ptr, ptr %p17, align 8
  %py  = load ptr, ptr %p18, align 8
  %pu  = load ptr, ptr %p19, align 8
  %pv  = load ptr, ptr %p20, align 8
  %fh  = load i32, ptr %p21, align 4
  %y0  = load i32, ptr %p22, align 4
  %nb = call i64 @av2_qt_encode_yuv420_tile_ref(ptr %ys, ptr %us, ptr %vs, ptr %ry, ptr %ru, ptr %rv,
                                                 ptr %py, ptr %pu, ptr %pv,
                                                 ptr %gy, ptr %gu, ptr %gv,
                                                 i32 %w, i32 %th, i32 %fh, i32 %y0, i32 %isi, i32 %bq, i32 %sp, i32 %sk,
                                                 ptr %ob, i64 %oc)
  store i64 %nb, ptr %p14, align 8
  ret ptr null
}

@g_qt_enc_tmp_ptr = internal global ptr null, align 8
@g_qt_enc_tmp_cap = internal global i64 0, align 8
@g_qt_enc_snap_ptr = internal global ptr null, align 8
@g_qt_enc_snap_cap = internal global i64 0, align 8
@g_qt_dec_snap_ptr = internal global ptr null, align 8
@g_qt_dec_snap_cap = internal global i64 0, align 8

define i64 @av2_qt_encode_yuv420_frame_mt(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    i32 %w, i32 %h, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap, i32 %nthreads) {
entry:
  %r = call i64 @av2_qt_encode_yuv420_frame_mt_ref(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr null, ptr null, ptr null,
    i32 %w, i32 %h, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap, i32 %nthreads)
  ret i64 %r
}

define i64 @av2_qt_encode_yuv420_frame_mt_ref(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap, i32 %nthreads) {
entry:
  %st0 = icmp sle i32 %nthreads, 1
  %st1 = icmp slt i32 %h, 64
  %use_1t = or i1 %st0, %st1
  br i1 %use_1t, label %single, label %mt_plan

single:
  %nb1 = call i64 @av2_qt_encode_yuv420_frame_ref(ptr %y_src, ptr %u_src, ptr %v_src,
                                                  ptr %ry_io, ptr %ru_io, ptr %rv_io,
                                                  ptr %gy_in, ptr %gu_in, ptr %gv_in,
                                                  i32 %w, i32 %h, i32 %is_inter,
                                                  i32 %base_q, i32 %split_th, i32 %skip_th,
                                                  ptr %out_buf, i64 %cap)
  ret i64 %nb1

mt_plan:
  %nt0 = call i32 @llvm.smin.i32(i32 %nthreads, i32 16)
  %h_num = add i32 %h, %nt0
  %h_num1 = sub i32 %h_num, 1
  %sh0 = sdiv i32 %h_num1, %nt0
  %sh1 = add i32 %sh0, 127
  %sh2 = and i32 %sh1, -128
  %step_h = call i32 @llvm.smax.i32(i32 %sh2, i32 128)
  %nt_n0 = add i32 %h, %step_h
  %nt_n1 = sub i32 %nt_n0, 1
  %ntiles = sdiv i32 %nt_n1, %step_h
  %is_one = icmp sle i32 %ntiles, 1
  br i1 %is_one, label %single, label %mt_go

mt_go:
  %w64 = zext i32 %w to i64
  %cw64 = lshr i64 %w64, 1
  %sh64 = zext i32 %step_h to i64
  %tpx = mul i64 %w64, %sh64
  %tpx3 = mul i64 %tpx, 3
  %tcap0 = lshr i64 %tpx3, 1
  %tcap = add i64 %tcap0, 65536
  %nt64 = zext i32 %ntiles to i64
  %tot_tmp = mul i64 %nt64, %tcap
  %cur_cap = load i64, ptr @g_qt_enc_tmp_cap, align 8
  %cur_ptr = load ptr, ptr @g_qt_enc_tmp_ptr, align 8
  %cap_ok = icmp uge i64 %cur_cap, %tot_tmp
  br i1 %cap_ok, label %have_tmp, label %grow_tmp

grow_tmp:
  call void @free(ptr %cur_ptr)
  %new_tmp = call ptr @malloc(i64 %tot_tmp)
  store ptr %new_tmp, ptr @g_qt_enc_tmp_ptr, align 8
  store i64 %tot_tmp, ptr @g_qt_enc_tmp_cap, align 8
  br label %have_tmp

have_tmp:
  %tmp_buf = phi ptr [ %cur_ptr, %mt_go ], [ %new_tmp, %grow_tmp ]

  ; Snapshot full-frame prev (ry_io, ru_io, rv_io) once so all tiles share cross-tile vertical MVs
  %h64_s = zext i32 %h to i64
  %ch64_s = lshr i64 %h64_s, 1
  %fy_sz = mul i64 %w64, %h64_s
  %fc_sz = mul i64 %cw64, %ch64_s
  %fc_sz2 = shl i64 %fc_sz, 1
  %ff_sz = add i64 %fy_sz, %fc_sz2
  %es_cap = load i64, ptr @g_qt_enc_snap_cap, align 8
  %es_ptr = load ptr, ptr @g_qt_enc_snap_ptr, align 8
  %es_ok = icmp uge i64 %es_cap, %ff_sz
  br i1 %es_ok, label %have_esnap, label %grow_esnap
grow_esnap:
  call void @free(ptr %es_ptr)
  %new_es = call ptr @malloc(i64 %ff_sz)
  store ptr %new_es, ptr @g_qt_enc_snap_ptr, align 8
  store i64 %ff_sz, ptr @g_qt_enc_snap_cap, align 8
  br label %have_esnap
have_esnap:
  %psnap = phi ptr [ %es_ptr, %have_tmp ], [ %new_es, %grow_esnap ]
  %psnap_u = getelementptr inbounds i8, ptr %psnap, i64 %fy_sz
  %psnap_v = getelementptr inbounds i8, ptr %psnap_u, i64 %fc_sz
  %isi_p0 = and i32 %is_inter, 1
  %do_snap = icmp ne i32 %isi_p0, 0
  br i1 %do_snap, label %cp_snap, label %init_tasks
cp_snap:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %psnap, ptr align 1 %ry_io, i64 %fy_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %psnap_u, ptr align 1 %ru_io, i64 %fc_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %psnap_v, ptr align 1 %rv_io, i64 %fc_sz, i1 false)
  %_gme = call i32 @ironav2_metal_me_prepare(ptr %y_src, ptr %psnap, ptr %gy_in, i32 %w, i32 %h)
  br label %init_tasks
init_tasks:
  %tasks = alloca [16 x %QtEncTileTask], align 8
  %tids  = alloca [16 x ptr], align 8
  br label %tspawn

tspawn:
  %t = phi i32 [ 0, %init_tasks ], [ %t_n, %tspawn_next ]
  %td = icmp sge i32 %t, %ntiles
  br i1 %td, label %trun0, label %tspawn_b

tspawn_b:
  %t64 = zext i32 %t to i64
  %y0 = mul i32 %t, %step_h
  %y1_0 = add i32 %y0, %step_h
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %h)
  %th = sub i32 %y1, %y0
  %y0_64 = zext i32 %y0 to i64
  %cy0_64 = lshr i64 %y0_64, 1
  %y_off = mul i64 %y0_64, %w64
  %c_off = mul i64 %cy0_64, %cw64
  %ys_t = getelementptr inbounds i8, ptr %y_src, i64 %y_off
  %us_t = getelementptr inbounds i8, ptr %u_src, i64 %c_off
  %vs_t = getelementptr inbounds i8, ptr %v_src, i64 %c_off
  %ry_t = getelementptr inbounds i8, ptr %ry_io, i64 %y_off
  %ru_t = getelementptr inbounds i8, ptr %ru_io, i64 %c_off
  %rv_t = getelementptr inbounds i8, ptr %rv_io, i64 %c_off
  %boff = mul i64 %t64, %tcap
  %ob_t = getelementptr inbounds i8, ptr %tmp_buf, i64 %boff

  %tk = getelementptr inbounds [16 x %QtEncTileTask], ptr %tasks, i64 0, i64 %t64
  %f0  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 0
  %f1  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 1
  %f2  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 2
  %f3  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 3
  %f4  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 4
  %f5  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 5
  %f6  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 6
  %f7  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 7
  %f8  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 8
  %f9  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 9
  %f10 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 10
  %f11 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 11
  %f12 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 12
  %f13 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 13
  %f14 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 14
  store ptr %ys_t, ptr %f0, align 8
  store ptr %us_t, ptr %f1, align 8
  store ptr %vs_t, ptr %f2, align 8
  store ptr %ry_t, ptr %f3, align 8
  store ptr %ru_t, ptr %f4, align 8
  store ptr %rv_t, ptr %f5, align 8
  store i32 %w, ptr %f6, align 4
  store i32 %th, ptr %f7, align 4
  store i32 %is_inter, ptr %f8, align 4
  store i32 %base_q, ptr %f9, align 4
  store i32 %split_th, ptr %f10, align 4
  store i32 %skip_th, ptr %f11, align 4
  store ptr %ob_t, ptr %f12, align 8
  store i64 %tcap, ptr %f13, align 8
  store i64 0, ptr %f14, align 8
  %f15 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 15
  %f16 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 16
  %f17 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 17
  %f18 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 18
  %f19 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 19
  %f20 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 20
  %f21 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 21
  %f22 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 22
  store ptr %gy_in, ptr %f15, align 8
  store ptr %gu_in, ptr %f16, align 8
  store ptr %gv_in, ptr %f17, align 8
  store ptr %psnap, ptr %f18, align 8
  store ptr %psnap_u, ptr %f19, align 8
  store ptr %psnap_v, ptr %f20, align 8
  store i32 %h, ptr %f21, align 4
  store i32 %y0, ptr %f22, align 4
  br label %tspawn_next

tspawn_next:
  %t_n = add nuw nsw i32 %t, 1
  br label %tspawn

trun0:
  %enc_stride = ptrtoint ptr getelementptr (%QtEncTileTask, ptr null, i32 1) to i64
  call void @av2_qt_pool_dispatch(ptr @qt_enc_tile_worker, ptr %tasks, i64 %enc_stride, i32 %ntiles)
  br label %pack_hdr

pack_hdr:
  call void @ironav2_metal_me_clear()
  call void @av2_qt_deblock_tile_seams(ptr %ry_io, ptr %ru_io, ptr %rv_io, i32 %w, i32 %h, i32 %step_h, i32 %base_q)
  call void @av2_qt_cdef_luma_plane(ptr %ry_io, i32 %w, i32 %h, i32 %base_q)
  ; Header: [0]=0xFE, [1]=ntiles, [2..3]=step_h (u16 LE), [4..4+4*ntiles-1]=tile_len[t] (u32 LE)
  store i8 -2, ptr %out_buf, align 1
  %nt8 = trunc i32 %ntiles to i8
  %p_nt = getelementptr inbounds i8, ptr %out_buf, i64 1
  store i8 %nt8, ptr %p_nt, align 1
  %sh16 = trunc i32 %step_h to i16
  %p_sh = getelementptr inbounds i8, ptr %out_buf, i64 2
  store i16 %sh16, ptr %p_sh, align 1
  %hdr_lens = shl i64 %nt64, 2
  %hdr_sz = add i64 4, %hdr_lens
  br label %pack_loop

pack_loop:
  %pk = phi i32 [ 0, %pack_hdr ], [ %pk_n, %pack_b ]
  %pos = phi i64 [ %hdr_sz, %pack_hdr ], [ %pos_n, %pack_b ]
  %pkd = icmp sge i32 %pk, %ntiles
  br i1 %pkd, label %pack_done, label %pack_b

pack_b:
  %pk64 = zext i32 %pk to i64
  %tk_p = getelementptr inbounds [16 x %QtEncTileTask], ptr %tasks, i64 0, i64 %pk64
  %pl_p = getelementptr inbounds %QtEncTileTask, ptr %tk_p, i32 0, i32 14
  %pb_p = getelementptr inbounds %QtEncTileTask, ptr %tk_p, i32 0, i32 12
  %tlen = load i64, ptr %pl_p, align 8
  %tbuf = load ptr, ptr %pb_p, align 8
  %tlen32 = trunc i64 %tlen to i32
  %lo_off0 = shl i64 %pk64, 2
  %lo_off = add i64 4, %lo_off0
  %p_lo = getelementptr inbounds i8, ptr %out_buf, i64 %lo_off
  store i32 %tlen32, ptr %p_lo, align 1
  %dst_p = getelementptr inbounds i8, ptr %out_buf, i64 %pos
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst_p, ptr align 1 %tbuf, i64 %tlen, i1 false)
  %pos_n = add i64 %pos, %tlen
  %pk_n = add nuw nsw i32 %pk, 1
  br label %pack_loop

pack_done:
  %skip_lr_sm = icmp sle i32 %w, 512
  br i1 %skip_lr_sm, label %pack_ret_nolr, label %pack_do_lr
pack_ret_nolr:
  ret i64 %pos
pack_do_lr:
  %lr_hdr_p = getelementptr inbounds i8, ptr %out_buf, i64 %pos
  %lr_pay_off = add i64 %pos, 2
  %lr_pay_p = getelementptr inbounds i8, ptr %out_buf, i64 %lr_pay_off
  %lr_cap = sub i64 %cap, %lr_pay_off
  %lr_len = call i64 @av2_qt_wiener_enc_luma(ptr %y_src, ptr %ry_io, i32 %w, i32 %h, ptr %lr_pay_p, i64 %lr_cap)
  %lr_len16 = trunc i64 %lr_len to i16
  store i16 %lr_len16, ptr %lr_hdr_p, align 1
  %pos_fin = add i64 %lr_pay_off, %lr_len
  ret i64 %pos_fin
}

%QtDecTileTask = type {
  ptr, i64,           ; 0..1: tile_in, tile_len
  ptr, ptr, ptr,      ; 2..4: ry_io, ru_io, rv_io
  i32, i32, i32,      ; 5..7: w, th, rc
  ptr, ptr, ptr,      ; 8..10: gy_full, gu_full, gv_full
  ptr, ptr, ptr,      ; 11..13: py_full, pu_full, pv_full
  i32, i32            ; 14..15: full_h, y0
}

define internal ptr @qt_dec_tile_worker(ptr %arg) {
entry:
  %p0 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 0
  %p1 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 1
  %p2 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 2
  %p3 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 3
  %p4 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 4
  %p5 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 5
  %p6 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 6
  %p7 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 7
  %p8 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 8
  %p9 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 9
  %p10 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 10
  %p11 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 11
  %p12 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 12
  %p13 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 13
  %p14 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 14
  %p15 = getelementptr inbounds %QtDecTileTask, ptr %arg, i32 0, i32 15
  %ib = load ptr, ptr %p0, align 8
  %il = load i64, ptr %p1, align 8
  %ry = load ptr, ptr %p2, align 8
  %ru = load ptr, ptr %p3, align 8
  %rv = load ptr, ptr %p4, align 8
  %w  = load i32, ptr %p5, align 4
  %th = load i32, ptr %p6, align 4
  %gy = load ptr, ptr %p8, align 8
  %gu = load ptr, ptr %p9, align 8
  %gv = load ptr, ptr %p10, align 8
  %py = load ptr, ptr %p11, align 8
  %pu = load ptr, ptr %p12, align 8
  %pv = load ptr, ptr %p13, align 8
  %fh = load i32, ptr %p14, align 4
  %y0 = load i32, ptr %p15, align 4
  %rc = call i32 @av2_qt_decode_yuv420_tile_ref(ptr %ib, i64 %il, ptr %ry, ptr %ru, ptr %rv, ptr %py, ptr %pu, ptr %pv, ptr %gy, ptr %gu, ptr %gv, i32 %w, i32 %th, i32 %fh, i32 %y0)
  store i32 %rc, ptr %p7, align 4
  ret ptr null
}

define i32 @av2_qt_decode_yuv420_frame_mt(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    i32 %w, i32 %h, i32 %nthreads) {
entry:
  %r = call i32 @av2_qt_decode_yuv420_frame_mt_ref(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr null, ptr null, ptr null,
    i32 %w, i32 %h, i32 %nthreads)
  ret i32 %r
}

define i32 @av2_qt_decode_yuv420_frame_mt_ref(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h, i32 %nthreads) {
entry:
  %ok4 = icmp uge i64 %in_len, 4
  br i1 %ok4, label %chk_magic, label %single
chk_magic:
  %m0 = load i8, ptr %in_buf, align 1
  %is_mt = icmp eq i8 %m0, -2
  br i1 %is_mt, label %mt_dec, label %single

single:
  %rc1 = call i32 @av2_qt_decode_yuv420_frame_ref(ptr %in_buf, i64 %in_len, ptr %ry_io, ptr %ru_io, ptr %rv_io, ptr %gy_in, ptr %gu_in, ptr %gv_in, i32 %w, i32 %h)
  ret i32 %rc1

mt_dec:
  %p_nt = getelementptr inbounds i8, ptr %in_buf, i64 1
  %nt8 = load i8, ptr %p_nt, align 1
  %ntiles = zext i8 %nt8 to i32
  %p_sh = getelementptr inbounds i8, ptr %in_buf, i64 2
  %sh16 = load i16, ptr %p_sh, align 1
  %step_h = zext i16 %sh16 to i32
  %nt64 = zext i32 %ntiles to i64
  %hdr_lens = shl i64 %nt64, 2
  %hdr_sz = add i64 4, %hdr_lens
  %w64 = zext i32 %w to i64
  %cw64 = lshr i64 %w64, 1
  %dh64 = zext i32 %h to i64
  %dch64 = lshr i64 %dh64, 1
  %dfy_sz = mul i64 %w64, %dh64
  %dfc_sz = mul i64 %cw64, %dch64
  %dfc_sz2 = shl i64 %dfc_sz, 1
  %dff_sz = add i64 %dfy_sz, %dfc_sz2
  %ds_cap = load i64, ptr @g_qt_dec_snap_cap, align 8
  %ds_ptr = load ptr, ptr @g_qt_dec_snap_ptr, align 8
  %ds_ok = icmp uge i64 %ds_cap, %dff_sz
  br i1 %ds_ok, label %have_dsnap, label %grow_dsnap
grow_dsnap:
  call void @free(ptr %ds_ptr)
  %new_ds = call ptr @malloc(i64 %dff_sz)
  store ptr %new_ds, ptr @g_qt_dec_snap_ptr, align 8
  store i64 %dff_sz, ptr @g_qt_dec_snap_cap, align 8
  br label %have_dsnap
have_dsnap:
  %dsnap = phi ptr [ %ds_ptr, %mt_dec ], [ %new_ds, %grow_dsnap ]
  %dsnap_u = getelementptr inbounds i8, ptr %dsnap, i64 %dfy_sz
  %dsnap_v = getelementptr inbounds i8, ptr %dsnap_u, i64 %dfc_sz
  %p_t0_fl = getelementptr inbounds i8, ptr %in_buf, i64 %hdr_sz
  %t0_fl8 = load i8, ptr %p_t0_fl, align 1
  %t0_fl = zext i8 %t0_fl8 to i32
  %t0_isp = and i32 %t0_fl, 1
  %need_dsnap = icmp ne i32 %t0_isp, 0
  br i1 %need_dsnap, label %cp_dsnap, label %init_dtasks
cp_dsnap:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dsnap, ptr align 1 %ry_io, i64 %dfy_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dsnap_u, ptr align 1 %ru_io, i64 %dfc_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dsnap_v, ptr align 1 %rv_io, i64 %dfc_sz, i1 false)
  br label %init_dtasks
init_dtasks:
  %tasks = alloca [16 x %QtDecTileTask], align 8
  %tids  = alloca [16 x ptr], align 8
  %use_pth = icmp sgt i32 %nthreads, 1
  br label %dspawn

dspawn:
  %t = phi i32 [ 0, %init_dtasks ], [ %t_n, %dspawn_next ]
  %off = phi i64 [ %hdr_sz, %init_dtasks ], [ %off_n, %dspawn_next ]
  %td = icmp sge i32 %t, %ntiles
  br i1 %td, label %drun0, label %dspawn_b

dspawn_b:
  %t64 = zext i32 %t to i64
  %lo_off0 = shl i64 %t64, 2
  %lo_off = add i64 4, %lo_off0
  %p_lo = getelementptr inbounds i8, ptr %in_buf, i64 %lo_off
  %tlen32 = load i32, ptr %p_lo, align 1
  %tlen = zext i32 %tlen32 to i64
  %ib_t = getelementptr inbounds i8, ptr %in_buf, i64 %off
  %off_n = add i64 %off, %tlen

  %y0 = mul i32 %t, %step_h
  %y1_0 = add i32 %y0, %step_h
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %h)
  %th = sub i32 %y1, %y0
  %y0_64 = zext i32 %y0 to i64
  %cy0_64 = lshr i64 %y0_64, 1
  %y_off = mul i64 %y0_64, %w64
  %c_off = mul i64 %cy0_64, %cw64
  %ry_t = getelementptr inbounds i8, ptr %ry_io, i64 %y_off
  %ru_t = getelementptr inbounds i8, ptr %ru_io, i64 %c_off
  %rv_t = getelementptr inbounds i8, ptr %rv_io, i64 %c_off

  %tk = getelementptr inbounds [16 x %QtDecTileTask], ptr %tasks, i64 0, i64 %t64
  %f0 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 0
  %f1 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 1
  %f2 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 2
  %f3 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 3
  %f4 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 4
  %f5 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 5
  %f6 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 6
  %f7 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 7
  %f8 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 8
  %f9 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 9
  %f10 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 10
  %f11 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 11
  %f12 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 12
  %f13 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 13
  %f14 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 14
  %f15 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 15
  store ptr %ib_t, ptr %f0, align 8
  store i64 %tlen, ptr %f1, align 8
  store ptr %ry_t, ptr %f2, align 8
  store ptr %ru_t, ptr %f3, align 8
  store ptr %rv_t, ptr %f4, align 8
  store i32 %w, ptr %f5, align 4
  store i32 %th, ptr %f6, align 4
  store i32 0, ptr %f7, align 4
  store ptr %gy_in, ptr %f8, align 8
  store ptr %gu_in, ptr %f9, align 8
  store ptr %gv_in, ptr %f10, align 8
  store ptr %dsnap, ptr %f11, align 8
  store ptr %dsnap_u, ptr %f12, align 8
  store ptr %dsnap_v, ptr %f13, align 8
  store i32 %h, ptr %f14, align 4
  store i32 %y0, ptr %f15, align 4

  %is_t0 = icmp eq i32 %t, 0
  %do_p0 = xor i1 %is_t0, true
  %do_pth = and i1 %do_p0, %use_pth
  br i1 %do_pth, label %dspawn_pth, label %dspawn_seq

dspawn_pth:
  %ptid = getelementptr inbounds [16 x ptr], ptr %tids, i64 0, i64 %t64
  %_pc = call i32 @pthread_create(ptr %ptid, ptr null, ptr @qt_dec_tile_worker, ptr %tk)
  br label %dspawn_next

dspawn_seq:
  br i1 %is_t0, label %dspawn_next, label %dspawn_inline

dspawn_inline:
  %_ri = call ptr @qt_dec_tile_worker(ptr %tk)
  br label %dspawn_next

dspawn_next:
  %t_n = add nuw nsw i32 %t, 1
  br label %dspawn

drun0:
  %_r0 = call ptr @qt_dec_tile_worker(ptr %tasks)
  br i1 %use_pth, label %djoin, label %ddone

djoin:
  %tj = phi i32 [ 1, %drun0 ], [ %tj_n, %djoin_b ]
  %tjd = icmp sge i32 %tj, %ntiles
  br i1 %tjd, label %ddone, label %djoin_b

djoin_b:
  %tj64 = zext i32 %tj to i64
  %pjid = getelementptr inbounds [16 x ptr], ptr %tids, i64 0, i64 %tj64
  %jid = load ptr, ptr %pjid, align 8
  %_pj = call i32 @pthread_join(ptr %jid, ptr null)
  %tj_n = add nuw nsw i32 %tj, 1
  br label %djoin

ddone:
  %q_off = add i64 %hdr_sz, 1
  %p_t0_q = getelementptr inbounds i8, ptr %in_buf, i64 %q_off
  %t0_q8 = load i8, ptr %p_t0_q, align 1
  %t0_q = zext i8 %t0_q8 to i32
  call void @av2_qt_deblock_tile_seams(ptr %ry_io, ptr %ru_io, ptr %rv_io, i32 %w, i32 %h, i32 %step_h, i32 %t0_q)
  call void @av2_qt_cdef_luma_plane(ptr %ry_io, i32 %w, i32 %h, i32 %t0_q)
  %lr_end_chk = add i64 %off, 2
  %has_lr = icmp ule i64 %lr_end_chk, %in_len
  br i1 %has_lr, label %do_lr, label %dec_ret
do_lr:
  %p_lr_hdr = getelementptr inbounds i8, ptr %in_buf, i64 %off
  %lr_len16 = load i16, ptr %p_lr_hdr, align 1
  %lr_len = zext i16 %lr_len16 to i64
  %p_lr_pay = getelementptr inbounds i8, ptr %in_buf, i64 %lr_end_chk
  call void @av2_qt_wiener_dec_luma(ptr %p_lr_pay, i64 %lr_len, ptr %ry_io, i32 %w, i32 %h)
  br label %dec_ret
dec_ret:
  ret i32 0
}

; ============================================================================
; Frame-Level Parallel Dual-Frame Decoder (P[t+2] + B[t-1] simultaneously!)
; Runs all 12 tiles of 2 independent frames across all 12 CPU cores in a single
; work-stealing dispatch + batched 2-plane Apple Metal GPU CDEF command buffer!
; ============================================================================
%QtDecFrameSpec = type {
  ptr, i64,
  ptr, ptr, ptr,
  ptr, ptr, ptr,
  ptr, ptr, ptr
}

define internal i32 @qt_parse_dec_frame_tasks(
    ptr %spec, i32 %w, i32 %h, ptr %tasks, i32 %base_idx,
    ptr %out_ntiles, ptr %out_step_h, ptr %out_q, ptr %out_lr_off) {
entry:
  %p_in  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 0
  %p_len = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 1
  %p_dy  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 2
  %p_du  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 3
  %p_dv  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 4
  %p_py  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 5
  %p_pu  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 6
  %p_pv  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 7
  %p_gy  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 8
  %p_gu  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 9
  %p_gv  = getelementptr inbounds %QtDecFrameSpec, ptr %spec, i32 0, i32 10
  %in_buf = load ptr, ptr %p_in,  align 8
  %in_len = load i64, ptr %p_len, align 8
  %dst_y  = load ptr, ptr %p_dy,  align 8
  %dst_u  = load ptr, ptr %p_du,  align 8
  %dst_v  = load ptr, ptr %p_dv,  align 8
  %prev_y = load ptr, ptr %p_py,  align 8
  %prev_u = load ptr, ptr %p_pu,  align 8
  %prev_v = load ptr, ptr %p_pv,  align 8
  %gold_y = load ptr, ptr %p_gy,  align 8
  %gold_u = load ptr, ptr %p_gu,  align 8
  %gold_v = load ptr, ptr %p_gv,  align 8
  %ok_len = icmp uge i64 %in_len, 8
  br i1 %ok_len, label %chk_m, label %fail
chk_m:
  %m = load i8, ptr %in_buf, align 1
  %is_fe = icmp eq i8 %m, -2
  br i1 %is_fe, label %hdr, label %fail
hdr:
  %p_nt = getelementptr inbounds i8, ptr %in_buf, i64 1
  %nt8 = load i8, ptr %p_nt, align 1
  %ntiles = zext i8 %nt8 to i32
  %nt_ok1 = icmp sge i32 %ntiles, 1
  %nt_ok2 = icmp sle i32 %ntiles, 16
  %nt_ok = and i1 %nt_ok1, %nt_ok2
  br i1 %nt_ok, label %go, label %fail
go:
  %p_sh = getelementptr inbounds i8, ptr %in_buf, i64 2
  %sh16 = load i16, ptr %p_sh, align 1
  %step_h = zext i16 %sh16 to i32
  %nt64 = zext i32 %ntiles to i64
  %hdr_lens = shl i64 %nt64, 2
  %hdr_sz = add i64 4, %hdr_lens
  %w64 = zext i32 %w to i64
  %cw64 = lshr i64 %w64, 1
  br label %dprep
dprep:
  %t = phi i32 [ 0, %go ], [ %t_n, %dprep_b ]
  %off = phi i64 [ %hdr_sz, %go ], [ %off_n, %dprep_b ]
  %td = icmp sge i32 %t, %ntiles
  br i1 %td, label %ok, label %dprep_b
dprep_b:
  %t64 = zext i32 %t to i64
  %lo_off0 = shl i64 %t64, 2
  %lo_off = add i64 4, %lo_off0
  %p_lo = getelementptr inbounds i8, ptr %in_buf, i64 %lo_off
  %tlen32 = load i32, ptr %p_lo, align 1
  %tlen = zext i32 %tlen32 to i64
  %ib_t = getelementptr inbounds i8, ptr %in_buf, i64 %off
  %off_n = add i64 %off, %tlen
  %y0 = mul i32 %t, %step_h
  %y1_0 = add i32 %y0, %step_h
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %h)
  %th = sub i32 %y1, %y0
  %y0_64 = zext i32 %y0 to i64
  %cy0_64 = lshr i64 %y0_64, 1
  %y_off = mul i64 %y0_64, %w64
  %c_off = mul i64 %cy0_64, %cw64
  %ry_t = getelementptr inbounds i8, ptr %dst_y, i64 %y_off
  %ru_t = getelementptr inbounds i8, ptr %dst_u, i64 %c_off
  %rv_t = getelementptr inbounds i8, ptr %dst_v, i64 %c_off
  %idx = add i32 %base_idx, %t
  %idx64 = zext i32 %idx to i64
  %tk = getelementptr inbounds %QtDecTileTask, ptr %tasks, i64 %idx64
  %f0  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 0
  %f1  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 1
  %f2  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 2
  %f3  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 3
  %f4  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 4
  %f5  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 5
  %f6  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 6
  %f7  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 7
  %f8  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 8
  %f9  = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 9
  %f10 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 10
  %f11 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 11
  %f12 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 12
  %f13 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 13
  %f14 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 14
  %f15 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 15
  store ptr %ib_t,   ptr %f0,  align 8
  store i64 %tlen,   ptr %f1,  align 8
  store ptr %ry_t,   ptr %f2,  align 8
  store ptr %ru_t,   ptr %f3,  align 8
  store ptr %rv_t,   ptr %f4,  align 8
  store i32 %w,      ptr %f5,  align 4
  store i32 %th,     ptr %f6,  align 4
  store i32 0,       ptr %f7,  align 4
  store ptr %gold_y, ptr %f8,  align 8
  store ptr %gold_u, ptr %f9,  align 8
  store ptr %gold_v, ptr %f10, align 8
  store ptr %prev_y, ptr %f11, align 8
  store ptr %prev_u, ptr %f12, align 8
  store ptr %prev_v, ptr %f13, align 8
  store i32 %h,      ptr %f14, align 4
  store i32 %y0,     ptr %f15, align 4
  %t_n = add nuw nsw i32 %t, 1
  br label %dprep
ok:
  %q_off = add i64 %hdr_sz, 1
  %p_q8 = getelementptr inbounds i8, ptr %in_buf, i64 %q_off
  %q8 = load i8, ptr %p_q8, align 1
  %q32 = zext i8 %q8 to i32
  store i32 %ntiles, ptr %out_ntiles, align 4
  store i32 %step_h, ptr %out_step_h, align 4
  store i32 %q32,    ptr %out_q,      align 4
  store i64 %off,    ptr %out_lr_off, align 8
  ret i32 1
fail:
  ret i32 0
}

define i32 @av2_qt_decode_pair_mt_prev(ptr %spec_a, ptr %spec_b, i32 %w, i32 %h, i32 %nthreads) {
entry:
  %tasks = alloca [32 x %QtDecTileTask], align 8
  %nta_p = alloca i32, align 4
  %sha_p = alloca i32, align 4
  %qa_p  = alloca i32, align 4
  %lra_p = alloca i64, align 8
  %ntb_p = alloca i32, align 4
  %shb_p = alloca i32, align 4
  %qb_p  = alloca i32, align 4
  %lrb_p = alloca i64, align 8
  %ok_a = call i32 @qt_parse_dec_frame_tasks(ptr %spec_a, i32 %w, i32 %h, ptr %tasks, i32 0, ptr %nta_p, ptr %sha_p, ptr %qa_p, ptr %lra_p)
  %a_good = icmp ne i32 %ok_a, 0
  br i1 %a_good, label %parse_b, label %fallback
parse_b:
  %nta = load i32, ptr %nta_p, align 4
  %ok_b = call i32 @qt_parse_dec_frame_tasks(ptr %spec_b, i32 %w, i32 %h, ptr %tasks, i32 %nta, ptr %ntb_p, ptr %shb_p, ptr %qb_p, ptr %lrb_p)
  %b_good = icmp ne i32 %ok_b, 0
  br i1 %b_good, label %run_pair, label %fallback
run_pair:
  %ntb = load i32, ptr %ntb_p, align 4
  %ntot = add i32 %nta, %ntb
  %stride = ptrtoint ptr getelementptr (%QtDecTileTask, ptr null, i32 1) to i64
  call void @av2_qt_pool_dispatch(ptr @qt_dec_tile_worker, ptr %tasks, i64 %stride, i32 %ntot)

  %pa_in  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 0
  %pa_len = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 1
  %pa_dy  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 2
  %pa_du  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 3
  %pa_dv  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 4
  %pb_in  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 0
  %pb_len = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 1
  %pb_dy  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 2
  %pb_du  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 3
  %pb_dv  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 4
  %ina  = load ptr, ptr %pa_in,  align 8
  %lena = load i64, ptr %pa_len, align 8
  %dya  = load ptr, ptr %pa_dy,  align 8
  %dua  = load ptr, ptr %pa_du,  align 8
  %dva  = load ptr, ptr %pa_dv,  align 8
  %inb  = load ptr, ptr %pb_in,  align 8
  %lenb = load i64, ptr %pb_len, align 8
  %dyb  = load ptr, ptr %pb_dy,  align 8
  %dub  = load ptr, ptr %pb_du,  align 8
  %dvb  = load ptr, ptr %pb_dv,  align 8
  %sha = load i32, ptr %sha_p, align 4
  %shb = load i32, ptr %shb_p, align 4
  %qa  = load i32, ptr %qa_p,  align 4
  %qb  = load i32, ptr %qb_p,  align 4
  %offa = load i64, ptr %lra_p, align 8
  %offb = load i64, ptr %lrb_p, align 8

  call void @av2_qt_deblock_tile_seams(ptr %dya, ptr %dua, ptr %dva, i32 %w, i32 %h, i32 %sha, i32 %qa)
  call void @av2_qt_deblock_tile_seams(ptr %dyb, ptr %dub, ptr %dvb, i32 %w, i32 %h, i32 %shb, i32 %qb)
  call void @av2_qt_cdef_2luma_planes(ptr %dya, ptr %dyb, i32 %w, i32 %h, i32 %qa, i32 %qb)

  %lra_e = add i64 %offa, 2
  %has_lra = icmp ule i64 %lra_e, %lena
  br i1 %has_lra, label %do_lra, label %chk_lrb
do_lra:
  %p_lha = getelementptr inbounds i8, ptr %ina, i64 %offa
  %lla16 = load i16, ptr %p_lha, align 1
  %lla = zext i16 %lla16 to i64
  %p_lpa = getelementptr inbounds i8, ptr %ina, i64 %lra_e
  call void @av2_qt_wiener_dec_luma(ptr %p_lpa, i64 %lla, ptr %dya, i32 %w, i32 %h)
  br label %chk_lrb
chk_lrb:
  %lrb_e = add i64 %offb, 2
  %has_lrb = icmp ule i64 %lrb_e, %lenb
  br i1 %has_lrb, label %do_lrb, label %ret_ok
do_lrb:
  %p_lhb = getelementptr inbounds i8, ptr %inb, i64 %offb
  %llb16 = load i16, ptr %p_lhb, align 1
  %llb = zext i16 %llb16 to i64
  %p_lpb = getelementptr inbounds i8, ptr %inb, i64 %lrb_e
  call void @av2_qt_wiener_dec_luma(ptr %p_lpb, i64 %llb, ptr %dyb, i32 %w, i32 %h)
  br label %ret_ok
ret_ok:
  ret i32 0

fallback:
  %fa0  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 0
  %fa1  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 1
  %fa2  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 2
  %fa3  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 3
  %fa4  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 4
  %fa5  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 5
  %fa6  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 6
  %fa7  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 7
  %fa8  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 8
  %fa9  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 9
  %fa10 = getelementptr inbounds %QtDecFrameSpec, ptr %spec_a, i32 0, i32 10
  %a0 = load ptr, ptr %fa0, align 8
  %a1 = load i64, ptr %fa1, align 8
  %a2 = load ptr, ptr %fa2, align 8
  %a3 = load ptr, ptr %fa3, align 8
  %a4 = load ptr, ptr %fa4, align 8
  %a5 = load ptr, ptr %fa5, align 8
  %a6 = load ptr, ptr %fa6, align 8
  %a7 = load ptr, ptr %fa7, align 8
  %a8 = load ptr, ptr %fa8, align 8
  %a9 = load ptr, ptr %fa9, align 8
  %a10 = load ptr, ptr %fa10, align 8
  %ra = call i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr %a0, i64 %a1, ptr %a2, ptr %a3, ptr %a4, ptr %a5, ptr %a6, ptr %a7, ptr %a8, ptr %a9, ptr %a10, i32 %w, i32 %h, i32 %nthreads)
  %fb0  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 0
  %fb1  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 1
  %fb2  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 2
  %fb3  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 3
  %fb4  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 4
  %fb5  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 5
  %fb6  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 6
  %fb7  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 7
  %fb8  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 8
  %fb9  = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 9
  %fb10 = getelementptr inbounds %QtDecFrameSpec, ptr %spec_b, i32 0, i32 10
  %b0 = load ptr, ptr %fb0, align 8
  %b1 = load i64, ptr %fb1, align 8
  %b2 = load ptr, ptr %fb2, align 8
  %b3 = load ptr, ptr %fb3, align 8
  %b4 = load ptr, ptr %fb4, align 8
  %b5 = load ptr, ptr %fb5, align 8
  %b6 = load ptr, ptr %fb6, align 8
  %b7 = load ptr, ptr %fb7, align 8
  %b8 = load ptr, ptr %fb8, align 8
  %b9 = load ptr, ptr %fb9, align 8
  %b10 = load ptr, ptr %fb10, align 8
  %rb = call i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr %b0, i64 %b1, ptr %b2, ptr %b3, ptr %b4, ptr %b5, ptr %b6, ptr %b7, ptr %b8, ptr %b9, ptr %b10, i32 %w, i32 %h, i32 %nthreads)
  %rc = or i32 %ra, %rb
  ret i32 %rc
}

; ============================================================================
; Persistent Hybrid Spin-Sleep Work-Stealing Thread Pool (Pure LLVM 23 IR)
; Eliminates per-frame pthread_create/pthread_join (~660 OS thread spawns/2s).
; ============================================================================
@g_qt_pool_init = internal global i32 0, align 4
@g_qt_pool_gen  = internal global i32 0, align 4
@g_qt_pool_fn   = internal global ptr null, align 8
@g_qt_pool_base = internal global ptr null, align 8
@g_qt_pool_str  = internal global i64 0, align 8
@g_qt_pool_nt   = internal global i32 0, align 4
@g_qt_pool_next = internal global i32 0, align 4
@g_qt_pool_done = internal global i32 0, align 4
@g_qt_pool_mtx  = internal global [64 x i8] zeroinitializer, align 8
@g_qt_pool_cnd  = internal global [64 x i8] zeroinitializer, align 8
@g_qt_pool_tids = internal global [15 x ptr] zeroinitializer, align 8

define internal void @qt_pool_run_tasks() {
entry:
  %fn = load ptr, ptr @g_qt_pool_fn, align 8
  %base = load ptr, ptr @g_qt_pool_base, align 8
  %str = load i64, ptr @g_qt_pool_str, align 8
  %nt = load i32, ptr @g_qt_pool_nt, align 4
  br label %loop
loop:
  %idx = atomicrmw add ptr @g_qt_pool_next, i32 1 acq_rel, align 4
  %in_b = icmp slt i32 %idx, %nt
  br i1 %in_b, label %exec, label %done
exec:
  %idx64 = zext i32 %idx to i64
  %off = mul i64 %idx64, %str
  %arg = getelementptr inbounds i8, ptr %base, i64 %off
  %_r = call ptr %fn(ptr %arg)
  %_d = atomicrmw add ptr @g_qt_pool_done, i32 1 release, align 4
  br label %loop
done:
  ret void
}

define internal ptr @qt_pool_worker(ptr %unused) {
entry:
  br label %outer
outer:
  %my_gen = phi i32 [ 0, %entry ], [ %cur_gen, %work ]
  br label %spin
spin:
  %sc = phi i32 [ 0, %outer ], [ %sc_n, %spin_next ]
  %g0 = load atomic i32, ptr @g_qt_pool_gen acquire, align 4
  %chg0 = icmp ne i32 %g0, %my_gen
  br i1 %chg0, label %work, label %spin_next
spin_next:
  %sc_n = add nuw nsw i32 %sc, 1
  %sc_lim = icmp slt i32 %sc_n, 4000
  br i1 %sc_lim, label %spin, label %sleep_lock
sleep_lock:
  %_l = call i32 @pthread_mutex_lock(ptr @g_qt_pool_mtx)
  br label %sleep_chk
sleep_chk:
  %g1 = load atomic i32, ptr @g_qt_pool_gen acquire, align 4
  %chg1 = icmp ne i32 %g1, %my_gen
  br i1 %chg1, label %sleep_unlock, label %do_wait
do_wait:
  %_w = call i32 @pthread_cond_wait(ptr @g_qt_pool_cnd, ptr @g_qt_pool_mtx)
  br label %sleep_chk
sleep_unlock:
  %_u = call i32 @pthread_mutex_unlock(ptr @g_qt_pool_mtx)
  br label %work
work:
  %cur_gen = phi i32 [ %g0, %spin ], [ %g1, %sleep_unlock ]
  call void @qt_pool_run_tasks()
  br label %outer
}

define void @av2_qt_pool_dispatch(ptr %fn, ptr %base, i64 %stride, i32 %ntasks) {
entry:
  %init = load i32, ptr @g_qt_pool_init, align 4
  %is_init = icmp ne i32 %init, 0
  br i1 %is_init, label %go, label %do_init
do_init:
  %_mi = call i32 @pthread_mutex_init(ptr @g_qt_pool_mtx, ptr null)
  %_ci = call i32 @pthread_cond_init(ptr @g_qt_pool_cnd, ptr null)
  store i32 1, ptr @g_qt_pool_init, align 4
  br label %sp_l
sp_l:
  %wi = phi i32 [ 0, %do_init ], [ %wi_n, %sp_l ]
  %wi64 = zext i32 %wi to i64
  %ptid = getelementptr inbounds [15 x ptr], ptr @g_qt_pool_tids, i64 0, i64 %wi64
  %_pc = call i32 @pthread_create(ptr %ptid, ptr null, ptr @qt_pool_worker, ptr null)
  %wi_n = add nuw nsw i32 %wi, 1
  %sp_c = icmp slt i32 %wi_n, 11
  br i1 %sp_c, label %sp_l, label %go
go:
  store ptr %fn, ptr @g_qt_pool_fn, align 8
  store ptr %base, ptr @g_qt_pool_base, align 8
  store i64 %stride, ptr @g_qt_pool_str, align 8
  store i32 %ntasks, ptr @g_qt_pool_nt, align 4
  store atomic i32 0, ptr @g_qt_pool_next release, align 4
  store atomic i32 0, ptr @g_qt_pool_done release, align 4
  %_l = call i32 @pthread_mutex_lock(ptr @g_qt_pool_mtx)
  %_g = atomicrmw add ptr @g_qt_pool_gen, i32 1 release, align 4
  %_b = call i32 @pthread_cond_broadcast(ptr @g_qt_pool_cnd)
  %_u = call i32 @pthread_mutex_unlock(ptr @g_qt_pool_mtx)
  call void @qt_pool_run_tasks()
  br label %wait_done
wait_done:
  %dn = load atomic i32, ptr @g_qt_pool_done acquire, align 4
  %all_done = icmp sge i32 %dn, %ntasks
  br i1 %all_done, label %ret_now, label %wait_done
ret_now:
  ret void
}

; Zero-copy-prev persistent-pool MT decoder: decodes directly into (dst_y, dst_u, dst_v)
; reading prev from (prev_y, prev_u, prev_v) without copying 5.5 MB into dsnap!
define i32 @av2_qt_decode_yuv420_frame_mt_prev(
    ptr %in_buf, i64 %in_len,
    ptr %dst_y, ptr %dst_u, ptr %dst_v,
    ptr %prev_y, ptr %prev_u, ptr %prev_v,
    ptr %gy_in, ptr %gu_in, ptr %gv_in,
    i32 %w, i32 %h, i32 %nthreads) {
entry:
  %ok4 = icmp uge i64 %in_len, 4
  br i1 %ok4, label %chk_magic, label %single
chk_magic:
  %m0 = load i8, ptr %in_buf, align 1
  %is_mt = icmp eq i8 %m0, -2
  br i1 %is_mt, label %mt_dec, label %single

single:
  %rc1 = call i32 @av2_qt_decode_yuv420_frame_ref(ptr %in_buf, i64 %in_len, ptr %dst_y, ptr %dst_u, ptr %dst_v, ptr %gy_in, ptr %gu_in, ptr %gv_in, i32 %w, i32 %h)
  ret i32 %rc1

mt_dec:
  %p_nt = getelementptr inbounds i8, ptr %in_buf, i64 1
  %nt8 = load i8, ptr %p_nt, align 1
  %ntiles = zext i8 %nt8 to i32
  %p_sh = getelementptr inbounds i8, ptr %in_buf, i64 2
  %sh16 = load i16, ptr %p_sh, align 1
  %step_h = zext i16 %sh16 to i32
  %nt64 = zext i32 %ntiles to i64
  %hdr_lens = shl i64 %nt64, 2
  %hdr_sz = add i64 4, %hdr_lens
  %w64 = zext i32 %w to i64
  %cw64 = lshr i64 %w64, 1
  %tasks = alloca [16 x %QtDecTileTask], align 8
  br label %dprep

dprep:
  %t = phi i32 [ 0, %mt_dec ], [ %t_n, %dprep_b ]
  %off = phi i64 [ %hdr_sz, %mt_dec ], [ %off_n, %dprep_b ]
  %td = icmp sge i32 %t, %ntiles
  br i1 %td, label %ddisp, label %dprep_b

dprep_b:
  %t64 = zext i32 %t to i64
  %lo_off0 = shl i64 %t64, 2
  %lo_off = add i64 4, %lo_off0
  %p_lo = getelementptr inbounds i8, ptr %in_buf, i64 %lo_off
  %tlen32 = load i32, ptr %p_lo, align 1
  %tlen = zext i32 %tlen32 to i64
  %ib_t = getelementptr inbounds i8, ptr %in_buf, i64 %off
  %off_n = add i64 %off, %tlen

  %y0 = mul i32 %t, %step_h
  %y1_0 = add i32 %y0, %step_h
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %h)
  %th = sub i32 %y1, %y0
  %y0_64 = zext i32 %y0 to i64
  %cy0_64 = lshr i64 %y0_64, 1
  %y_off = mul i64 %y0_64, %w64
  %c_off = mul i64 %cy0_64, %cw64
  %ry_t = getelementptr inbounds i8, ptr %dst_y, i64 %y_off
  %ru_t = getelementptr inbounds i8, ptr %dst_u, i64 %c_off
  %rv_t = getelementptr inbounds i8, ptr %dst_v, i64 %c_off

  %tk = getelementptr inbounds [16 x %QtDecTileTask], ptr %tasks, i64 0, i64 %t64
  %f0 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 0
  %f1 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 1
  %f2 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 2
  %f3 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 3
  %f4 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 4
  %f5 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 5
  %f6 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 6
  %f7 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 7
  %f8 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 8
  %f9 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 9
  %f10 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 10
  %f11 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 11
  %f12 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 12
  %f13 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 13
  %f14 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 14
  %f15 = getelementptr inbounds %QtDecTileTask, ptr %tk, i32 0, i32 15
  store ptr %ib_t, ptr %f0, align 8
  store i64 %tlen, ptr %f1, align 8
  store ptr %ry_t, ptr %f2, align 8
  store ptr %ru_t, ptr %f3, align 8
  store ptr %rv_t, ptr %f4, align 8
  store i32 %w, ptr %f5, align 4
  store i32 %th, ptr %f6, align 4
  store i32 0, ptr %f7, align 4
  store ptr %gy_in, ptr %f8, align 8
  store ptr %gu_in, ptr %f9, align 8
  store ptr %gv_in, ptr %f10, align 8
  store ptr %prev_y, ptr %f11, align 8
  store ptr %prev_u, ptr %f12, align 8
  store ptr %prev_v, ptr %f13, align 8
  store i32 %h, ptr %f14, align 4
  store i32 %y0, ptr %f15, align 4
  %t_n = add nuw nsw i32 %t, 1
  br label %dprep

ddisp:
  %use_pth = icmp sgt i32 %nthreads, 1
  br i1 %use_pth, label %do_mt, label %do_seq
do_mt:
  %stride = ptrtoint ptr getelementptr (%QtDecTileTask, ptr null, i32 1) to i64
  call void @av2_qt_pool_dispatch(ptr @qt_dec_tile_worker, ptr %tasks, i64 %stride, i32 %ntiles)
  br label %ddone
do_seq:
  %si = phi i32 [ 0, %ddisp ], [ %si_n, %do_seq ]
  %si64 = zext i32 %si to i64
  %stk = getelementptr inbounds [16 x %QtDecTileTask], ptr %tasks, i64 0, i64 %si64
  %_sr = call ptr @qt_dec_tile_worker(ptr %stk)
  %si_n = add nuw nsw i32 %si, 1
  %sc = icmp slt i32 %si_n, %ntiles
  br i1 %sc, label %do_seq, label %ddone

ddone:
  %q_off = add i64 %hdr_sz, 1
  %p_t0_q = getelementptr inbounds i8, ptr %in_buf, i64 %q_off
  %t0_q8 = load i8, ptr %p_t0_q, align 1
  %t0_q = zext i8 %t0_q8 to i32
  call void @av2_qt_deblock_tile_seams(ptr %dst_y, ptr %dst_u, ptr %dst_v, i32 %w, i32 %h, i32 %step_h, i32 %t0_q)
  call void @av2_qt_cdef_luma_plane(ptr %dst_y, i32 %w, i32 %h, i32 %t0_q)
  %lr_end_chk = add i64 %off, 2
  %has_lr = icmp ule i64 %lr_end_chk, %in_len
  br i1 %has_lr, label %do_lr, label %dec_ret
do_lr:
  %p_lr_hdr = getelementptr inbounds i8, ptr %in_buf, i64 %off
  %lr_len16 = load i16, ptr %p_lr_hdr, align 1
  %lr_len = zext i16 %lr_len16 to i64
  %p_lr_pay = getelementptr inbounds i8, ptr %in_buf, i64 %lr_end_chk
  call void @av2_qt_wiener_dec_luma(ptr %p_lr_pay, i64 %lr_len, ptr %dst_y, i32 %w, i32 %h)
  br label %dec_ret
dec_ret:
  ret i32 0
}

; ============================================================================
; Frame-Level Parallel Dual-Frame Encoder (P[t+2] + B[t-1] simultaneously!)
; Runs all 12 tiles of 2 independent frames across all 12 CPU cores in a single
; work-stealing dispatch + batched Metal GPU ME & 2-plane Metal GPU CDEF!
; ============================================================================
%QtEncFrameSpec = type {
  ptr, ptr, ptr,
  ptr, ptr, ptr,
  ptr, ptr, ptr,
  ptr, ptr, ptr,
  i32, i32, i32, i32,
  ptr, i64,
  i64
}

define internal void @qt_fill_enc_frame_tasks(
    ptr %spec, i32 %w, i32 %h, i32 %step_h, i32 %ntiles,
    ptr %tasks, i32 %base_idx, ptr %tmp_buf, i64 %tcap) {
entry:
  %p0  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 0
  %p1  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 1
  %p2  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 2
  %p3  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 3
  %p4  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 4
  %p5  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 5
  %p6  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 6
  %p7  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 7
  %p8  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 8
  %p9  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 9
  %p10 = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 10
  %p11 = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 11
  %p12 = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 12
  %p13 = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 13
  %p14 = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 14
  %p15 = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 15
  %y_src    = load ptr, ptr %p0,  align 8
  %u_src    = load ptr, ptr %p1,  align 8
  %v_src    = load ptr, ptr %p2,  align 8
  %dst_y    = load ptr, ptr %p3,  align 8
  %dst_u    = load ptr, ptr %p4,  align 8
  %dst_v    = load ptr, ptr %p5,  align 8
  %prev_y   = load ptr, ptr %p6,  align 8
  %prev_u   = load ptr, ptr %p7,  align 8
  %prev_v   = load ptr, ptr %p8,  align 8
  %gold_y   = load ptr, ptr %p9,  align 8
  %gold_u   = load ptr, ptr %p10, align 8
  %gold_v   = load ptr, ptr %p11, align 8
  %is_inter = load i32, ptr %p12, align 4
  %base_q   = load i32, ptr %p13, align 4
  %split_th = load i32, ptr %p14, align 4
  %skip_th  = load i32, ptr %p15, align 4
  %w64 = zext i32 %w to i64
  %cw64 = lshr i64 %w64, 1
  br label %loop
loop:
  %t = phi i32 [ 0, %entry ], [ %tn, %body ]
  %td = icmp sge i32 %t, %ntiles
  br i1 %td, label %done, label %body
body:
  %idx = add i32 %base_idx, %t
  %idx64 = zext i32 %idx to i64
  %y0 = mul i32 %t, %step_h
  %y1_0 = add i32 %y0, %step_h
  %y1 = call i32 @llvm.smin.i32(i32 %y1_0, i32 %h)
  %th = sub i32 %y1, %y0
  %y0_64 = zext i32 %y0 to i64
  %cy0_64 = lshr i64 %y0_64, 1
  %y_off = mul i64 %y0_64, %w64
  %c_off = mul i64 %cy0_64, %cw64
  %ys_t = getelementptr inbounds i8, ptr %y_src, i64 %y_off
  %us_t = getelementptr inbounds i8, ptr %u_src, i64 %c_off
  %vs_t = getelementptr inbounds i8, ptr %v_src, i64 %c_off
  %ry_t = getelementptr inbounds i8, ptr %dst_y, i64 %y_off
  %ru_t = getelementptr inbounds i8, ptr %dst_u, i64 %c_off
  %rv_t = getelementptr inbounds i8, ptr %dst_v, i64 %c_off
  %boff = mul i64 %idx64, %tcap
  %ob_t = getelementptr inbounds i8, ptr %tmp_buf, i64 %boff
  %tk = getelementptr inbounds %QtEncTileTask, ptr %tasks, i64 %idx64
  %f0  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 0
  %f1  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 1
  %f2  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 2
  %f3  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 3
  %f4  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 4
  %f5  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 5
  %f6  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 6
  %f7  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 7
  %f8  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 8
  %f9  = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 9
  %f10 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 10
  %f11 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 11
  %f12 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 12
  %f13 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 13
  %f14 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 14
  %f15 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 15
  %f16 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 16
  %f17 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 17
  %f18 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 18
  %f19 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 19
  %f20 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 20
  %f21 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 21
  %f22 = getelementptr inbounds %QtEncTileTask, ptr %tk, i32 0, i32 22
  store ptr %ys_t,     ptr %f0,  align 8
  store ptr %us_t,     ptr %f1,  align 8
  store ptr %vs_t,     ptr %f2,  align 8
  store ptr %ry_t,     ptr %f3,  align 8
  store ptr %ru_t,     ptr %f4,  align 8
  store ptr %rv_t,     ptr %f5,  align 8
  store i32 %w,        ptr %f6,  align 4
  store i32 %th,       ptr %f7,  align 4
  store i32 %is_inter, ptr %f8,  align 4
  store i32 %base_q,   ptr %f9,  align 4
  store i32 %split_th, ptr %f10, align 4
  store i32 %skip_th,  ptr %f11, align 4
  store ptr %ob_t,     ptr %f12, align 8
  store i64 %tcap,     ptr %f13, align 8
  store i64 0,         ptr %f14, align 8
  store ptr %gold_y,   ptr %f15, align 8
  store ptr %gold_u,   ptr %f16, align 8
  store ptr %gold_v,   ptr %f17, align 8
  store ptr %prev_y,   ptr %f18, align 8
  store ptr %prev_u,   ptr %f19, align 8
  store ptr %prev_v,   ptr %f20, align 8
  store i32 %h,        ptr %f21, align 4
  store i32 %y0,       ptr %f22, align 4
  %tn = add nuw nsw i32 %t, 1
  br label %loop
done:
  ret void
}

define internal i64 @qt_pack_enc_frame(
    ptr %spec, ptr %tasks, i32 %base_idx, i32 %ntiles, i32 %step_h, i32 %w, i32 %h) {
entry:
  %p0  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 0
  %p3  = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 3
  %p16 = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 16
  %p17 = getelementptr inbounds %QtEncFrameSpec, ptr %spec, i32 0, i32 17
  %y_src   = load ptr, ptr %p0,  align 8
  %dst_y   = load ptr, ptr %p3,  align 8
  %out_buf = load ptr, ptr %p16, align 8
  %cap     = load i64, ptr %p17, align 8
  store i8 -2, ptr %out_buf, align 1
  %nt8 = trunc i32 %ntiles to i8
  %p_nt = getelementptr inbounds i8, ptr %out_buf, i64 1
  store i8 %nt8, ptr %p_nt, align 1
  %sh16 = trunc i32 %step_h to i16
  %p_sh = getelementptr inbounds i8, ptr %out_buf, i64 2
  store i16 %sh16, ptr %p_sh, align 1
  %nt64 = zext i32 %ntiles to i64
  %hdr_lens = shl i64 %nt64, 2
  %hdr_sz = add i64 4, %hdr_lens
  br label %ploop
ploop:
  %pk = phi i32 [ 0, %entry ], [ %pkn, %pbody ]
  %pos = phi i64 [ %hdr_sz, %entry ], [ %pos_n, %pbody ]
  %pd = icmp sge i32 %pk, %ntiles
  br i1 %pd, label %pdone, label %pbody
pbody:
  %pk64 = zext i32 %pk to i64
  %idx = add i32 %base_idx, %pk
  %idx64 = zext i32 %idx to i64
  %tk_p = getelementptr inbounds %QtEncTileTask, ptr %tasks, i64 %idx64
  %pl_p = getelementptr inbounds %QtEncTileTask, ptr %tk_p, i32 0, i32 14
  %pb_p = getelementptr inbounds %QtEncTileTask, ptr %tk_p, i32 0, i32 12
  %tlen = load i64, ptr %pl_p, align 8
  %tbuf = load ptr, ptr %pb_p, align 8
  %tlen32 = trunc i64 %tlen to i32
  %lo_off0 = shl i64 %pk64, 2
  %lo_off = add i64 4, %lo_off0
  %p_lo = getelementptr inbounds i8, ptr %out_buf, i64 %lo_off
  store i32 %tlen32, ptr %p_lo, align 1
  %dst_p = getelementptr inbounds i8, ptr %out_buf, i64 %pos
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst_p, ptr align 1 %tbuf, i64 %tlen, i1 false)
  %pos_n = add i64 %pos, %tlen
  %pkn = add nuw nsw i32 %pk, 1
  br label %ploop
pdone:
  %lr_hdr_p = getelementptr inbounds i8, ptr %out_buf, i64 %pos
  %lr_pay_off = add i64 %pos, 2
  %lr_pay_p = getelementptr inbounds i8, ptr %out_buf, i64 %lr_pay_off
  %lr_cap = sub i64 %cap, %lr_pay_off
  %lr_len = call i64 @av2_qt_wiener_enc_luma(ptr %y_src, ptr %dst_y, i32 %w, i32 %h, ptr %lr_pay_p, i64 %lr_cap)
  %lr_len16 = trunc i64 %lr_len to i16
  store i16 %lr_len16, ptr %lr_hdr_p, align 1
  %pos_fin = add i64 %lr_pay_off, %lr_len
  ret i64 %pos_fin
}

define void @av2_qt_encode_pair_mt_ref(ptr %spec_a, ptr %spec_b, i32 %w, i32 %h, i32 %nthreads) {
entry:
  %nt0 = call i32 @llvm.smin.i32(i32 %nthreads, i32 16)
  %h_num = add i32 %h, %nt0
  %h_num1 = sub i32 %h_num, 1
  %sh0 = sdiv i32 %h_num1, %nt0
  %sh1 = add i32 %sh0, 127
  %sh2 = and i32 %sh1, -128
  %step_h = call i32 @llvm.smax.i32(i32 %sh2, i32 128)
  %nt_n0 = add i32 %h, %step_h
  %nt_n1 = sub i32 %nt_n0, 1
  %ntiles = sdiv i32 %nt_n1, %step_h

  %w64 = zext i32 %w to i64
  %sh64 = zext i32 %step_h to i64
  %tpx = mul i64 %w64, %sh64
  %tpx3 = mul i64 %tpx, 3
  %tcap0 = lshr i64 %tpx3, 1
  %tcap = add i64 %tcap0, 65536
  %ntot = shl i32 %ntiles, 1
  %ntot64 = zext i32 %ntot to i64
  %tot_tmp = mul i64 %ntot64, %tcap
  %cur_cap = load i64, ptr @g_qt_enc_tmp_cap, align 8
  %cur_ptr = load ptr, ptr @g_qt_enc_tmp_ptr, align 8
  %cap_ok = icmp uge i64 %cur_cap, %tot_tmp
  br i1 %cap_ok, label %have_tmp, label %grow_tmp
grow_tmp:
  call void @free(ptr %cur_ptr)
  %new_tmp = call ptr @malloc(i64 %tot_tmp)
  store ptr %new_tmp, ptr @g_qt_enc_tmp_ptr, align 8
  store i64 %tot_tmp, ptr @g_qt_enc_tmp_cap, align 8
  br label %have_tmp
have_tmp:
  %tmp_buf = phi ptr [ %cur_ptr, %entry ], [ %new_tmp, %grow_tmp ]

  %pa_ys = getelementptr inbounds %QtEncFrameSpec, ptr %spec_a, i32 0, i32 0
  %pa_dy = getelementptr inbounds %QtEncFrameSpec, ptr %spec_a, i32 0, i32 3
  %pa_du = getelementptr inbounds %QtEncFrameSpec, ptr %spec_a, i32 0, i32 4
  %pa_dv = getelementptr inbounds %QtEncFrameSpec, ptr %spec_a, i32 0, i32 5
  %pa_py = getelementptr inbounds %QtEncFrameSpec, ptr %spec_a, i32 0, i32 6
  %pa_gy = getelementptr inbounds %QtEncFrameSpec, ptr %spec_a, i32 0, i32 9
  %pa_q  = getelementptr inbounds %QtEncFrameSpec, ptr %spec_a, i32 0, i32 13
  %pa_ob = getelementptr inbounds %QtEncFrameSpec, ptr %spec_a, i32 0, i32 18
  %pb_ys = getelementptr inbounds %QtEncFrameSpec, ptr %spec_b, i32 0, i32 0
  %pb_dy = getelementptr inbounds %QtEncFrameSpec, ptr %spec_b, i32 0, i32 3
  %pb_du = getelementptr inbounds %QtEncFrameSpec, ptr %spec_b, i32 0, i32 4
  %pb_dv = getelementptr inbounds %QtEncFrameSpec, ptr %spec_b, i32 0, i32 5
  %pb_py = getelementptr inbounds %QtEncFrameSpec, ptr %spec_b, i32 0, i32 6
  %pb_gy = getelementptr inbounds %QtEncFrameSpec, ptr %spec_b, i32 0, i32 9
  %pb_q  = getelementptr inbounds %QtEncFrameSpec, ptr %spec_b, i32 0, i32 13
  %pb_ob = getelementptr inbounds %QtEncFrameSpec, ptr %spec_b, i32 0, i32 18

  %ysa = load ptr, ptr %pa_ys, align 8
  %dya = load ptr, ptr %pa_dy, align 8
  %dua = load ptr, ptr %pa_du, align 8
  %dva = load ptr, ptr %pa_dv, align 8
  %pya = load ptr, ptr %pa_py, align 8
  %gya = load ptr, ptr %pa_gy, align 8
  %qa  = load i32, ptr %pa_q,  align 4
  %ysb = load ptr, ptr %pb_ys, align 8
  %dyb = load ptr, ptr %pb_dy, align 8
  %dub = load ptr, ptr %pb_du, align 8
  %dvb = load ptr, ptr %pb_dv, align 8
  %pyb = load ptr, ptr %pb_py, align 8
  %gyb = load ptr, ptr %pb_gy, align 8
  %qb  = load i32, ptr %pb_q,  align 4

  %_gme = call i32 @ironav2_metal_me_prepare_pair(ptr %ysa, ptr %pya, ptr %gya, ptr %ysb, ptr %pyb, ptr %gyb, i32 %w, i32 %h)

  %tasks = alloca [32 x %QtEncTileTask], align 8
  call void @qt_fill_enc_frame_tasks(ptr %spec_a, i32 %w, i32 %h, i32 %step_h, i32 %ntiles, ptr %tasks, i32 0,       ptr %tmp_buf, i64 %tcap)
  call void @qt_fill_enc_frame_tasks(ptr %spec_b, i32 %w, i32 %h, i32 %step_h, i32 %ntiles, ptr %tasks, i32 %ntiles, ptr %tmp_buf, i64 %tcap)

  %enc_stride = ptrtoint ptr getelementptr (%QtEncTileTask, ptr null, i32 1) to i64
  call void @av2_qt_pool_dispatch(ptr @qt_enc_tile_worker, ptr %tasks, i64 %enc_stride, i32 %ntot)
  call void @ironav2_metal_me_clear()

  call void @av2_qt_deblock_tile_seams(ptr %dya, ptr %dua, ptr %dva, i32 %w, i32 %h, i32 %step_h, i32 %qa)
  call void @av2_qt_deblock_tile_seams(ptr %dyb, ptr %dub, ptr %dvb, i32 %w, i32 %h, i32 %step_h, i32 %qb)
  call void @av2_qt_cdef_2luma_planes(ptr %dya, ptr %dyb, i32 %w, i32 %h, i32 %qa, i32 %qb)

  %nba = call i64 @qt_pack_enc_frame(ptr %spec_a, ptr %tasks, i32 0,       i32 %ntiles, i32 %step_h, i32 %w, i32 %h)
  %nbb = call i64 @qt_pack_enc_frame(ptr %spec_b, ptr %tasks, i32 %ntiles, i32 %ntiles, i32 %step_h, i32 %w, i32 %h)
  store i64 %nba, ptr %pa_ob, align 8
  store i64 %nbb, ptr %pb_ob, align 8
  ret void
}

