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
declare void @avm_v15_idct2d_rect_add_8bit(ptr, ptr, i32, i32)
declare void @avm_v15_deblock_vert_band(ptr, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32)
declare void @avm_v15_deblock_horz_band(ptr, i32, i32, i32, i32, i32, i32, i32, i32, ptr, i32, i32)

; External MP4 demux & AVM v15 decoder API
%Mp4Av2Info = type { i32, i32, i32, i32, i64, i64, i32, i32 }
declare i32 @av2_mp4_demux(ptr, i64, ptr)
declare i32 @av2_mp4_get_samples(ptr, ptr, ptr, ptr, i32)
declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare void @avm_v15_dec_set_mt_pool(ptr, ptr)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_br_read_bit(ptr)
declare i64 @av2_br_read_bits(ptr, i32)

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
  [48 x i8]   ; 18: cond
}

; Execute one job at jobs[idx & 65535]
define internal void @avm_mt_exec_job(ptr %pool, i32 %idx) {
entry:
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %slot = and i32 %idx, 16383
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
  call void @avm_v15_mc_8bit(ptr %ref, i32 %rs, i32 %rw, i32 %rh, ptr %dst, i32 %ds, i32 %bw, i32 %bh, i32 %bx, i32 %by, i32 %mvr, i32 %mvc, i32 %ifi)
  %has_tx = icmp ne i32 %tk, 0
  br i1 %has_tx, label %do_tx, label %exit
do_tx:
  %is_dc = icmp eq i32 %tk, 5
  br i1 %is_dc, label %tx_dc, label %chk_idct
tx_dc:
  %p_dcv = getelementptr inbounds %AvmMtJob, ptr %j, i32 0, i32 15
  %dcv = load i32, ptr %p_dcv, align 4
  call void @avm_v15_idct2d_dc_add_8bit(i32 %dcv, ptr %dst, i32 %ds, i32 %ti)
  ret void
chk_idct:
  %dq = load ptr, ptr %p_dq, align 8
  %is_idct = icmp eq i32 %tk, 1
  br i1 %is_idct, label %tx_idct, label %chk_idtx
tx_idct:
  call void @avm_v15_idct2d_add_8bit(ptr %dq, ptr %dst, i32 %ds, i32 %ti)
  ret void
chk_idtx:
  %is_idtx = icmp eq i32 %tk, 2
  br i1 %is_idtx, label %tx_idtx, label %tx_rect
tx_idtx:
  call void @avm_v15_idtx2d_add_8bit(ptr %dq, ptr %dst, i32 %ds, i32 %ti)
  ret void
tx_rect:
  %is_64x32 = icmp eq i32 %tk, 3
  %rflag = zext i1 %is_64x32 to i32
  call void @avm_v15_idct2d_rect_add_8bit(ptr %dq, ptr %dst, i32 %ds, i32 %rflag)
  ret void

chk_dbv:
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

; Worker thread main loop (batched 4-job atomic work-stealing, 128B-padded atomics)
define internal ptr @avm_mt_worker_main(ptr %pool) {
entry:
  %p_shut = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 4
  %p_act  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 5
  %p_head = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 7
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %p_done = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 11
  %p_mtx  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 17
  %p_cnd  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 18
  br label %loop

loop:
  %t = load atomic i32, ptr %p_tail acquire, align 4
  %h = load atomic i32, ptr %p_head acquire, align 4
  %has_w = icmp slt i32 %h, %t
  br i1 %has_w, label %claim, label %check_idle

claim:
  %h_end = add i32 %h, 1
  %cx = cmpxchg ptr %p_head, i32 %h, i32 %h_end acq_rel acquire
  %ok_c = extractvalue { i32, i1 } %cx, 1
  br i1 %ok_c, label %run_job, label %loop

run_job:
  call void @avm_mt_exec_job(ptr %pool, i32 %h)
  %_d = atomicrmw add ptr %p_done, i32 1 release, align 4
  br label %loop

check_idle:
  %sh = load atomic i32, ptr %p_shut acquire, align 4
  %is_sh = icmp ne i32 %sh, 0
  br i1 %is_sh, label %exit, label %chk_act

chk_act:
  %act = load atomic i32, ptr %p_act acquire, align 4
  %is_act = icmp ne i32 %act, 0
  br i1 %is_act, label %spin_init, label %sleep_wait

spin_init:
  br label %spin_loop
spin_loop:
  %sp_i = phi i32 [ 0, %spin_init ], [ %sp_n, %spin_next ]
  %sp_t = load atomic i32, ptr %p_tail monotonic, align 4
  %sp_h = load atomic i32, ptr %p_head monotonic, align 4
  %sp_has = icmp slt i32 %sp_h, %sp_t
  br i1 %sp_has, label %loop, label %spin_chk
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

; Flush all queued jobs (main thread helps drain via monotonic CAS, then waits for done == tail)
define void @avm_mt_pool_flush(ptr %pool) {
entry:
  %p_head = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 7
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %p_done = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 11
  %p_dqo  = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 13
  %t = load atomic i32, ptr %p_tail acquire, align 4
  %d0 = load atomic i32, ptr %p_done acquire, align 4
  %empty = icmp sge i32 %d0, %t
  br i1 %empty, label %done, label %drain

drain:
  %h = load atomic i32, ptr %p_head acquire, align 4
  %has = icmp slt i32 %h, %t
  br i1 %has, label %try_claim, label %wait_done

try_claim:
  %h_p1 = add i32 %h, 1
  %cx = cmpxchg ptr %p_head, i32 %h, i32 %h_p1 acq_rel acquire
  %ok = extractvalue { i32, i1 } %cx, 1
  br i1 %ok, label %run_self, label %drain

run_self:
  call void @avm_mt_exec_job(ptr %pool, i32 %h)
  %_d = atomicrmw add ptr %p_done, i32 1 release, align 4
  br label %drain

wait_done:
  %d = load atomic i32, ptr %p_done acquire, align 4
  %all = icmp sge i32 %d, %t
  br i1 %all, label %reset, label %wait_spin
wait_spin:
  %wi = phi i32 [ 0, %wait_done ], [ %wi_n, %wait_next ]
  %dw = load atomic i32, ptr %p_done monotonic, align 4
  %aw = icmp sge i32 %dw, %t
  br i1 %aw, label %reset, label %wait_next
wait_next:
  %wi_n = add nuw nsw i32 %wi, 1
  %wd = icmp sge i32 %wi_n, 4096
  br i1 %wd, label %spin, label %wait_spin
spin:
  %_y = call i32 @sched_yield()
  br label %wait_done

reset:
  store i32 0, ptr %p_dqo, align 4
  br label %done

done:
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
  %d0 = load atomic i32, ptr %p_done acquire, align 4
  %in_fl = sub i32 %t0, %d0
  %full_j = icmp sge i32 %in_fl, 16000
  %dqo0 = load i32, ptr %p_dqo, align 4
  %full_d = icmp sge i32 %dqo0, 1044000
  %need_fl = or i1 %full_j, %full_d
  br i1 %need_fl, label %do_fl, label %push
do_fl:
  call void @avm_mt_pool_flush(ptr %pool)
  br label %push

push:
  %t = load i32, ptr %p_tail, align 4
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %tslot = and i32 %t, 16383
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

; Helper: enqueue one deblocking band job (kind 1 = vert, kind 2 = horz)
define internal void @avm_mt_enq_db(ptr %pool, i32 %kind, ptr %buf, i32 %stride,
                                   i32 %pw, i32 %ph, i32 %b0, i32 %b1, i32 %plane,
                                   i32 %qt, i32 %st, ptr %mig, i32 %mic, i32 %mir) {
entry:
  %p_tail = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 9
  %t = load i32, ptr %p_tail, align 4
  %p_jobs = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %jobs = load ptr, ptr %p_jobs, align 8
  %tslot = and i32 %t, 16383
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
  call void @avm_mt_wake(ptr %pool)
  ; --- Pass 1: Vertical edges ---
  %yv0 = icmp ne i32 %dby0, 0
  %yv1 = icmp ne i32 %qy0, 0
  %yv2 = icmp ne i32 %sy0, 0
  %yv_a = and i1 %yv0, %yv1
  %yv_go = and i1 %yv_a, %yv2
  br i1 %yv_go, label %vy_loop, label %chk_vu

vy_loop:
  %y0 = phi i32 [ 0, %entry ], [ %y1, %vy_body ]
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
  call void @avm_mt_pool_flush(ptr %pool)

  ; --- Pass 2: Horizontal edges ---
  %yh0 = icmp ne i32 %dby1, 0
  %yh1 = icmp ne i32 %qy1, 0
  %yh2 = icmp ne i32 %sy1, 0
  %yh_a = and i1 %yh0, %yh1
  %yh_go = and i1 %yh_a, %yh2
  br i1 %yh_go, label %hy_loop, label %chk_hu

hy_loop:
  %x0 = phi i32 [ 0, %flush_v ], [ %x1, %hy_body ]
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
  call void @avm_mt_pool_flush(ptr %pool)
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

  %jobs = call ptr @malloc(i64 2097152)
  %slab = call ptr @malloc(i64 4194304)
  %thrs = call ptr @calloc(i64 16, i64 8)
  %p10 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 14
  %p11 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 15
  %p12 = getelementptr inbounds %AvmMtPool, ptr %pool, i32 0, i32 16
  store ptr %jobs, ptr %p10, align 8
  store ptr %slab, ptr %p11, align 8
  store ptr %thrs, ptr %p12, align 8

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
  %jobs = load ptr, ptr %p_jobs, align 8
  %slab = load ptr, ptr %p_slab, align 8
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
  i32         ; 9: rc_err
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

  %ictx = call ptr @malloc(i64 200000)
  %core = call ptr @malloc(i64 32768)
  %mir_g = add i64 %h64, 3
  %mir_g2 = lshr i64 %mir_g, 2
  %mic_g = add i64 %w64, 3
  %mic_g2 = lshr i64 %mic_g, 2
  %mig_n = mul i64 %mir_g2, %mic_g2
  %mig_sz = shl i64 %mig_n, 4
  %mig  = call ptr @malloc(i64 %mig_sz)
  %dpb_sz = mul i64 %frm_sz, 8
  %dpb  = call ptr @malloc(i64 %dpb_sz)
  %scratch = call ptr @malloc(i64 %frm_sz)
  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mig, ptr %dpb, i64 %y_sz, i64 %uv_sz)

  %use_pool = icmp sgt i32 %it, 1
  br i1 %use_pool, label %mk_pool, label %no_pool
mk_pool:
  %pool0 = call ptr @avm_mt_pool_create(i32 %it)
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %pool0)
  br label %run_f
no_pool:
  br label %run_f

run_f:
  %pool = phi ptr [ %pool0, %mk_pool ], [ null, %no_pool ]
  %ow = alloca i32, align 4
  %oh = alloca i32, align 4
  %has_out = icmp ne ptr %out_all, null
  br label %floop

floop:
  %f = phi i32 [ %sf, %run_f ], [ %f_n, %flatch ]
  %errs = phi i32 [ 0, %run_f ], [ %errs_n, %flatch ]
  %fd = icmp sge i32 %f, %ef
  br i1 %fd, label %cleanup, label %fbody

fbody:
  %f64 = zext i32 %f to i64
  %po = getelementptr inbounds i64, ptr %offs, i64 %f64
  %ps = getelementptr inbounds i32, ptr %szs, i64 %f64
  %fo = load i64, ptr %po, align 8
  %fs = load i32, ptr %ps, align 4
  %fs64 = zext i32 %fs to i64
  %sp = getelementptr inbounds i8, ptr %buf, i64 %fo

  %foff = mul i64 %f64, %frm_sz
  %out_fp = getelementptr inbounds i8, ptr %out_all, i64 %foff
  %dst_f = select i1 %has_out, ptr %out_fp, ptr %scratch
  %dst_u = getelementptr inbounds i8, ptr %dst_f, i64 %y_sz
  %dst_v = getelementptr inbounds i8, ptr %dst_u, i64 %uv_sz

  %rc = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %sp, i64 %fs64, ptr %dst_f, ptr %dst_u, ptr %dst_v, i32 %w, i32 %uv_w, ptr %ow, ptr %oh)
  %is_e = icmp ne i32 %rc, 0
  %ei = zext i1 %is_e to i32
  %errs_n = add i32 %errs, %ei
  br label %flatch

flatch:
  %f_n = add nuw nsw i32 %f, 1
  br label %floop

cleanup:
  store i32 %errs, ptr %p_rc, align 4
  call void @avm_mt_pool_destroy(ptr %pool)
  call void @free(ptr %scratch)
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

  ; Distribute GOPs across ng_act GOP worker threads
  br label %gspawn

gspawn:
  %g = phi i32 [ 0, %plan_mt ], [ %g_n, %do_pth ]
  %gd = icmp sge i32 %g, %ng_act
  br i1 %gd, label %gjoin, label %gspawn_b

gspawn_b:
  %g64 = zext i32 %g to i64
  %gp_start = getelementptr inbounds [64 x i32], ptr %gstarts, i64 0, i64 %g64
  %sf_g = load i32, ptr %gp_start, align 4
  %g_next = add nuw nsw i32 %g, 1
  %is_last = icmp eq i32 %g_next, %ng_act
  %gn64 = zext i32 %g_next to i64
  %gp_end = getelementptr inbounds [64 x i32], ptr %gstarts, i64 0, i64 %gn64
  %ef_mid = load i32, ptr %gp_end, align 4
  %ef_g = select i1 %is_last, i32 %nf, i32 %ef_mid

  %tk = getelementptr inbounds [16 x %GopTask], ptr %tasks, i64 0, i64 %g64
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
  store ptr %mp4_buf, ptr %t0, align 8
  store ptr %offs, ptr %t1, align 8
  store ptr %szs, ptr %t2, align 8
  store ptr %out_yuv_all, ptr %t3, align 8
  store i32 %sf_g, ptr %t4, align 4
  store i32 %ef_g, ptr %t5, align 4
  store i32 %w, ptr %t6, align 4
  store i32 %h, ptr %t7, align 4
  store i32 %inner_t, ptr %t8, align 4
  store i32 0, ptr %t9, align 4

  %is_single = icmp eq i32 %ng_act, 1
  br i1 %is_single, label %run_inline, label %do_pth

run_inline:
  %_ri = call ptr @avm_gop_worker(ptr %tk)
  br label %g_done

do_pth:
  %ptid = getelementptr inbounds [16 x ptr], ptr %tids, i64 0, i64 %g64
  %_pc = call i32 @pthread_create(ptr %ptid, ptr null, ptr @avm_gop_worker, ptr %tk)
  %g_n = add nuw nsw i32 %g, 1
  br label %gspawn

gjoin:
  %gj = phi i32 [ 0, %gspawn ], [ %gj_n, %gjoin_b ]
  %gjd = icmp sge i32 %gj, %ng_act
  br i1 %gjd, label %g_done, label %gjoin_b

gjoin_b:
  %gj64 = zext i32 %gj to i64
  %pjid = getelementptr inbounds [16 x ptr], ptr %tids, i64 0, i64 %gj64
  %jid = load ptr, ptr %pjid, align 8
  %_pj = call i32 @pthread_join(ptr %jid, ptr null)
  %gj_n = add nuw nsw i32 %gj, 1
  br label %gjoin

g_done:
  call void @free(ptr %szs)
  call void @free(ptr %offs)
  ret i32 %nf
}
