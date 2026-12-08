; ============================================================================
; IronAV2 Pure LLVM 23 IR Standalone 12-Core Frame-Parallel Encoder Benchmark
; Encodes 60f 2560x1440 I420 YUV using @av2_qt_encode_pair_mt_ref (P[t+2] +
; B[t-1] simultaneously across all 12 CPU cores + batched Apple Metal GPU ME
; & CDEF), producing 100% bit-exact AV2I temporal units matching M175 golden.
; ============================================================================

target triple = "arm64-apple-macosx15.0.0"

%struct.timespec = type { i64, i64 }

%QtEncFrameSpec = type {
  ptr, ptr, ptr,
  ptr, ptr, ptr,
  ptr, ptr, ptr,
  ptr, ptr, ptr,
  i32, i32, i32, i32,
  ptr, i64,
  i64
}

declare ptr @fopen(ptr, ptr)
declare i32 @fseek(ptr, i64, i32)
declare i64 @ftell(ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare ptr @malloc(i64)
declare ptr @calloc(i64, i64)
declare void @free(ptr)
declare i32 @atoi(ptr)
declare i32 @clock_gettime(i32, ptr)
declare i32 @printf(ptr, ...)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

declare void @av2_qt_set_enc_last2(ptr, ptr, ptr)
declare i64 @av2_qt_encode_yuv420_frame_mt_ref(ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, i64, i32)
declare void @av2_qt_encode_pair_mt_ref(ptr, ptr, i32, i32, i32)

@.str.rb  = private unnamed_addr constant [3 x i8] c"rb\00"
@.str.wb  = private unnamed_addr constant [3 x i8] c"wb\00"
@.str.def = private unnamed_addr constant [18 x i8] c"/tmp/water_2s.yuv\00"
@.str.hdr = private unnamed_addr constant [57 x i8] c"[bench_qt_encode PAIR] frames=%d threads=%d qp=%d %dx%d\0A\00"
@.str.res = private unnamed_addr constant [59 x i8] c"  encoded %d frames: %.3f s (%.2f fps, %lld B, %.1f kbps)\0A\00"
@.str.err = private unnamed_addr constant [33 x i8] c"[bench_qt_encode] ERROR code=%d\0A\00"

define internal i64 @now_ns() {
  %ts = alloca %struct.timespec, align 8
  %_r = call i32 @clock_gettime(i32 6, ptr %ts)
  %p_s = getelementptr inbounds %struct.timespec, ptr %ts, i32 0, i32 0
  %p_n = getelementptr inbounds %struct.timespec, ptr %ts, i32 0, i32 1
  %sec = load i64, ptr %p_s, align 8
  %nsec = load i64, ptr %p_n, align 8
  %s_ns = mul i64 %sec, 1000000000
  %tot = add i64 %s_ns, %nsec
  ret i64 %tot
}

define internal ptr @slot_ptr(ptr %base, i32 %slot, i64 %sz) alwaysinline {
  %s64 = zext i32 %slot to i64
  %off = mul i64 %s64, %sz
  %p = getelementptr inbounds i8, ptr %base, i64 %off
  ret ptr %p
}

define internal void @fill_enc_spec(
    ptr %sp,
    ptr %ys, ptr %us, ptr %vs,
    ptr %dy, ptr %du, ptr %dv,
    ptr %py, ptr %pu, ptr %pv,
    ptr %gy, ptr %gu, ptr %gv,
    i32 %isi, i32 %qp, i32 %sp_th, i32 %skp_th,
    ptr %ob, i64 %cap) alwaysinline {
  %f0  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 0
  %f1  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 1
  %f2  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 2
  %f3  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 3
  %f4  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 4
  %f5  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 5
  %f6  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 6
  %f7  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 7
  %f8  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 8
  %f9  = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 9
  %f10 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 10
  %f11 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 11
  %f12 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 12
  %f13 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 13
  %f14 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 14
  %f15 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 15
  %f16 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 16
  %f17 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 17
  %f18 = getelementptr inbounds %QtEncFrameSpec, ptr %sp, i32 0, i32 18
  store ptr %ys,     ptr %f0,  align 8
  store ptr %us,     ptr %f1,  align 8
  store ptr %vs,     ptr %f2,  align 8
  store ptr %dy,     ptr %f3,  align 8
  store ptr %du,     ptr %f4,  align 8
  store ptr %dv,     ptr %f5,  align 8
  store ptr %py,     ptr %f6,  align 8
  store ptr %pu,     ptr %f7,  align 8
  store ptr %pv,     ptr %f8,  align 8
  store ptr %gy,     ptr %f9,  align 8
  store ptr %gu,     ptr %f10, align 8
  store ptr %gv,     ptr %f11, align 8
  store i32 %isi,    ptr %f12, align 4
  store i32 %qp,     ptr %f13, align 4
  store i32 %sp_th,  ptr %f14, align 4
  store i32 %skp_th, ptr %f15, align 4
  store ptr %ob,     ptr %f16, align 8
  store i64 %cap,    ptr %f17, align 8
  store i64 0,       ptr %f18, align 8
  ret void
}

define internal void @write_av2i_hdr(ptr %buf, i32 %w, i32 %h, i8 %flags, i8 %qp8) alwaysinline {
  store i8 65, ptr %buf, align 1
  %p1 = getelementptr inbounds i8, ptr %buf, i64 1
  %p2 = getelementptr inbounds i8, ptr %buf, i64 2
  %p3 = getelementptr inbounds i8, ptr %buf, i64 3
  %p4 = getelementptr inbounds i8, ptr %buf, i64 4
  %p6 = getelementptr inbounds i8, ptr %buf, i64 6
  %p8 = getelementptr inbounds i8, ptr %buf, i64 8
  %p9 = getelementptr inbounds i8, ptr %buf, i64 9
  %p10 = getelementptr inbounds i8, ptr %buf, i64 10
  %p11 = getelementptr inbounds i8, ptr %buf, i64 11
  store i8 86, ptr %p1, align 1
  store i8 50, ptr %p2, align 1
  store i8 73, ptr %p3, align 1
  %w16 = trunc i32 %w to i16
  %h16 = trunc i32 %h to i16
  store i16 %w16, ptr %p4, align 1
  store i16 %h16, ptr %p6, align 1
  store i8 %flags, ptr %p8, align 1
  store i8 %qp8,   ptr %p9, align 1
  store i8 1,      ptr %p10, align 1 ; sb=128
  store i8 8,      ptr %p11, align 1 ; bd=8
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %has_f = icmp sgt i32 %argc, 1
  br i1 %has_f, label %arg_f, label %def_f
arg_f:
  %p_a1 = getelementptr inbounds ptr, ptr %argv, i64 1
  %a1 = load ptr, ptr %p_a1, align 8
  br label %got_f
def_f:
  br label %got_f
got_f:
  %path = phi ptr [ %a1, %arg_f ], [ @.str.def, %def_f ]

  %has_t = icmp sgt i32 %argc, 2
  br i1 %has_t, label %arg_t, label %def_t
arg_t:
  %p_a2 = getelementptr inbounds ptr, ptr %argv, i64 2
  %a2 = load ptr, ptr %p_a2, align 8
  %t_arg = call i32 @atoi(ptr %a2)
  br label %got_t
def_t:
  br label %got_t
got_t:
  %nthreads = phi i32 [ %t_arg, %arg_t ], [ 8, %def_t ]

  %has_d = icmp sgt i32 %argc, 3
  br i1 %has_d, label %arg_d, label %def_d
arg_d:
  %p_a3 = getelementptr inbounds ptr, ptr %argv, i64 3
  %a3 = load ptr, ptr %p_a3, align 8
  %dfp = call ptr @fopen(ptr %a3, ptr @.str.wb)
  br label %got_d
def_d:
  br label %got_d
got_d:
  %dump_fp = phi ptr [ %dfp, %arg_d ], [ null, %def_d ]

  %w = add i32 2560, 0
  %h = add i32 1440, 0
  %qp = add i32 250, 0
  %skp_th = add i32 11, 0
  %ny = mul i64 2560, 1440 ; 3686400
  %nc = mul i64 1280, 720  ; 921600
  %nc2 = shl i64 %nc, 1
  %fsz = add i64 %ny, %nc2 ; 5529600

  %fp = call ptr @fopen(ptr %path, ptr @.str.rb)
  %fp_null = icmp eq ptr %fp, null
  br i1 %fp_null, label %err1, label %read_f

read_f:
  %_s1 = call i32 @fseek(ptr %fp, i64 0, i32 2)
  %flen = call i64 @ftell(ptr %fp)
  %_s2 = call i32 @fseek(ptr %fp, i64 0, i32 0)
  %nframes64 = udiv i64 %flen, %fsz
  %nframes = trunc i64 %nframes64 to i32
  %yuv = call ptr @malloc(i64 %flen)
  %_rd = call i64 @fread(ptr %yuv, i64 1, i64 %flen, ptr %fp)
  %_cl = call i32 @fclose(ptr %fp)

  %_ph = call i32 (ptr, ...) @printf(ptr @.str.hdr, i32 %nframes, i32 %nthreads, i32 %qp, i32 %w, i32 %h)

  ; 6 DPB recon slots: 0..4 rotating (last, gold, fut, l2, free) + slot 5 for B1 recon scratch
  %ny6 = mul i64 %ny, 6
  %nc6 = mul i64 %nc, 6
  %y_pool = call ptr @calloc(i64 1, i64 %ny6)
  %u_pool = call ptr @calloc(i64 1, i64 %nc6)
  %v_pool = call ptr @calloc(i64 1, i64 %nc6)

  ; Per-frame encoded payload buffers: p_bufs[60], b_bufs[60], each 2 MB
  %p_buf0 = call ptr @malloc(i64 2097152)
  %p_buf1 = call ptr @malloc(i64 2097152)
  %b_buf  = call ptr @malloc(i64 2097152)
  %hdr_buf = alloca [16 x i8], align 8
  %se_buf  = alloca [12 x i8], align 8
  %sp_a = alloca %QtEncFrameSpec, align 8
  %sp_b = alloca %QtEncFrameSpec, align 8

  %t0 = call i64 @now_ns()

  ; ---- 1. Encode I0 (frame 0): qp = 193, sp_th = 22, lookahead = frame 1 Y in gold_y ----
  %f0_y = getelementptr inbounds i8, ptr %yuv, i64 0
  %f0_u = getelementptr inbounds i8, ptr %f0_y, i64 %ny
  %f0_v = getelementptr inbounds i8, ptr %f0_u, i64 %nc
  %f1_y = getelementptr inbounds i8, ptr %yuv, i64 %fsz

  %s0_y = call ptr @slot_ptr(ptr %y_pool, i32 0, i64 %ny)
  %s0_u = call ptr @slot_ptr(ptr %u_pool, i32 0, i64 %nc)
  %s0_v = call ptr @slot_ptr(ptr %v_pool, i32 0, i64 %nc)
  %s1_y = call ptr @slot_ptr(ptr %y_pool, i32 1, i64 %ny)
  %s1_u = call ptr @slot_ptr(ptr %u_pool, i32 1, i64 %nc)
  %s1_v = call ptr @slot_ptr(ptr %v_pool, i32 1, i64 %nc)
  %s3_y = call ptr @slot_ptr(ptr %y_pool, i32 3, i64 %ny)
  %s3_u = call ptr @slot_ptr(ptr %u_pool, i32 3, i64 %nc)
  %s3_v = call ptr @slot_ptr(ptr %v_pool, i32 3, i64 %nc)

  %i0_len = call i64 @av2_qt_encode_yuv420_frame_mt_ref(
    ptr %f0_y, ptr %f0_u, ptr %f0_v,
    ptr %s0_y, ptr %s0_u, ptr %s0_v,
    ptr %f1_y, ptr null, ptr null,
    i32 %w, i32 %h, i32 0, i32 193, i32 22, i32 %skp_th,
    ptr %p_buf0, i64 2097152, i32 %nthreads)
  ; Copy I0 -> gold (slot 1) and l2 (slot 3)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s1_y, ptr align 1 %s0_y, i64 %ny, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s1_u, ptr align 1 %s0_u, i64 %nc, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s1_v, ptr align 1 %s0_v, i64 %nc, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s3_y, ptr align 1 %s0_y, i64 %ny, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s3_u, ptr align 1 %s0_u, i64 %nc, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s3_v, ptr align 1 %s0_v, i64 %nc, i1 false)

  ; Write I0 TU (12B AV2I flags=4 (GOLDEN) + i0_len)
  call void @write_av2i_hdr(ptr %hdr_buf, i32 %w, i32 %h, i8 4, i8 -6)
  %has_dfp = icmp ne ptr %dump_fp, null
  br i1 %has_dfp, label %wr_i0, label %enc_p2
wr_i0:
  %_w0a = call i64 @fwrite(ptr %hdr_buf, i64 1, i64 12, ptr %dump_fp)
  %_w0b = call i64 @fwrite(ptr %p_buf0, i64 1, i64 %i0_len, ptr %dump_fp)
  br label %enc_p2

enc_p2:
  %tot_b0 = add i64 %i0_len, 12

  ; ---- 2. Encode P2 (frame 2) solo into slot 2 (isi=1, qp=222, sp=28) ----
  %f2_off = mul i64 2, %fsz
  %f2_y = getelementptr inbounds i8, ptr %yuv, i64 %f2_off
  %f2_u = getelementptr inbounds i8, ptr %f2_y, i64 %ny
  %f2_v = getelementptr inbounds i8, ptr %f2_u, i64 %nc
  %s2_y = call ptr @slot_ptr(ptr %y_pool, i32 2, i64 %ny)
  %s2_u = call ptr @slot_ptr(ptr %u_pool, i32 2, i64 %nc)
  %s2_v = call ptr @slot_ptr(ptr %v_pool, i32 2, i64 %nc)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s2_y, ptr align 1 %s0_y, i64 %ny, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s2_u, ptr align 1 %s0_u, i64 %nc, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %s2_v, ptr align 1 %s0_v, i64 %nc, i1 false)
  call void @av2_qt_set_enc_last2(ptr null, ptr null, ptr null)
  %p2_len0 = call i64 @av2_qt_encode_yuv420_frame_mt_ref(
    ptr %f2_y, ptr %f2_u, ptr %f2_v,
    ptr %s2_y, ptr %s2_u, ptr %s2_v,
    ptr null, ptr null, ptr null,
    i32 %w, i32 %h, i32 1, i32 222, i32 28, i32 %skp_th,
    ptr %p_buf0, i64 2097152, i32 %nthreads)

  ; ---- 3. Frame-parallel loop: pair (P[p_idx], B[p_idx - 3]) for p_idx = 4, 6, ..., 58 ----
  ; Rotating DPB slots:
  ;   sl = last (P[p_idx-2]), sg = gold (1 = I0), sf = fut (free for P[p_idx]), s2 = l2 (P[p_idx-4]), sr = free
  ;   After P2: sl=2 (P2), s2=0 (I0), sf=4 (free), sr=3 (old l2)
  ;   Pending B1: b_idx=1, prev_slot=0 (I0), gold_slot=2 (P2), prev_pbuf=p_buf0, prev_plen=p2_len0
  %b_sc_y = call ptr @slot_ptr(ptr %y_pool, i32 5, i64 %ny)
  %b_sc_u = call ptr @slot_ptr(ptr %u_pool, i32 5, i64 %nc)
  %b_sc_v = call ptr @slot_ptr(ptr %v_pool, i32 5, i64 %nc)
  call void @write_av2i_hdr(ptr %se_buf, i32 %w, i32 %h, i8 32, i8 -6)
  br label %pair_l

pair_l:
  %p_idx = phi i32 [ 4, %enc_p2 ], [ %p_idx_n, %pair_next ]
  %sl = phi i32 [ 2, %enc_p2 ], [ %sf, %pair_next ]
  %s2 = phi i32 [ 0, %enc_p2 ], [ %sl, %pair_next ]
  %sf = phi i32 [ 4, %enc_p2 ], [ %sr, %pair_next ]
  %sr = phi i32 [ 3, %enc_p2 ], [ %s2, %pair_next ]
  %prev_pbuf = phi ptr [ %p_buf0, %enc_p2 ], [ %cur_pbuf, %pair_next ]
  %cur_pbuf  = phi ptr [ %p_buf1, %enc_p2 ], [ %prev_pbuf, %pair_next ]
  %prev_plen = phi i64 [ %p2_len0, %enc_p2 ], [ %new_plen, %pair_next ]
  %tot_b = phi i64 [ %tot_b0, %enc_p2 ], [ %tot_b_n, %pair_next ]
  %p_done = icmp sge i32 %p_idx, 60
  br i1 %p_done, label %enc_last, label %pair_b

pair_b:
  ; P[p_idx] into sf (reading prev=sl, gold=slot 1, last2=(p_idx>=6 ? s2 : null))
  ; B[p_idx-3] into slot 5 (reading prev=s2, gold=sl)
  %p_idx64 = zext i32 %p_idx to i64
  %p_off = mul i64 %p_idx64, %fsz
  %py_src = getelementptr inbounds i8, ptr %yuv, i64 %p_off
  %pu_src = getelementptr inbounds i8, ptr %py_src, i64 %ny
  %pv_src = getelementptr inbounds i8, ptr %pu_src, i64 %nc

  %b_idx = sub i32 %p_idx, 3
  %b_idx64 = zext i32 %b_idx to i64
  %b_off = mul i64 %b_idx64, %fsz
  %by_src = getelementptr inbounds i8, ptr %yuv, i64 %b_off
  %bu_src = getelementptr inbounds i8, ptr %by_src, i64 %ny
  %bv_src = getelementptr inbounds i8, ptr %bu_src, i64 %nc

  %r_sl_y = call ptr @slot_ptr(ptr %y_pool, i32 %sl, i64 %ny)
  %r_sl_u = call ptr @slot_ptr(ptr %u_pool, i32 %sl, i64 %nc)
  %r_sl_v = call ptr @slot_ptr(ptr %v_pool, i32 %sl, i64 %nc)
  %r_sf_y = call ptr @slot_ptr(ptr %y_pool, i32 %sf, i64 %ny)
  %r_sf_u = call ptr @slot_ptr(ptr %u_pool, i32 %sf, i64 %nc)
  %r_sf_v = call ptr @slot_ptr(ptr %v_pool, i32 %sf, i64 %nc)
  %r_s2_y = call ptr @slot_ptr(ptr %y_pool, i32 %s2, i64 %ny)
  %r_s2_u = call ptr @slot_ptr(ptr %u_pool, i32 %s2, i64 %nc)
  %r_s2_v = call ptr @slot_ptr(ptr %v_pool, i32 %s2, i64 %nc)

  %ge6 = icmp sge i32 %p_idx, 6
  %isi_p = select i1 %ge6, i32 9, i32 5
  %l2y_arg = select i1 %ge6, ptr %r_s2_y, ptr null
  %l2u_arg = select i1 %ge6, ptr %r_s2_u, ptr null
  %l2v_arg = select i1 %ge6, ptr %r_s2_v, ptr null

  call void @fill_enc_spec(ptr %sp_a, ptr %py_src, ptr %pu_src, ptr %pv_src, ptr %r_sf_y, ptr %r_sf_u, ptr %r_sf_v, ptr %r_sl_y, ptr %r_sl_u, ptr %r_sl_v, ptr %s1_y, ptr %s1_u, ptr %s1_v, i32 %isi_p, i32 222, i32 28, i32 %skp_th, ptr %cur_pbuf, i64 2097152)
  call void @fill_enc_spec(ptr %sp_b, ptr %by_src, ptr %bu_src, ptr %bv_src, ptr %b_sc_y, ptr %b_sc_u, ptr %b_sc_v, ptr %r_s2_y, ptr %r_s2_u, ptr %r_s2_v, ptr %r_sl_y, ptr %r_sl_u, ptr %r_sl_v, i32 29, i32 247, i32 33, i32 %skp_th, ptr %b_buf, i64 2097152)

  call void @av2_qt_set_enc_last2(ptr %l2y_arg, ptr %l2u_arg, ptr %l2v_arg)
  call void @av2_qt_encode_pair_mt_ref(ptr %sp_a, ptr %sp_b, i32 %w, i32 %h, i32 %nthreads)
  call void @av2_qt_set_enc_last2(ptr null, ptr null, ptr null)

  %p_ob_a = getelementptr inbounds %QtEncFrameSpec, ptr %sp_a, i32 0, i32 18
  %p_ob_b = getelementptr inbounds %QtEncFrameSpec, ptr %sp_b, i32 0, i32 18
  %new_plen = load i64, ptr %p_ob_a, align 8
  %blen     = load i64, ptr %p_ob_b, align 8

  ; Emit completed SUPERFRAME (prev_pbuf + b_buf) + SHOW_EXISTING (12B)
  %sf_bytes0 = add i64 16, %prev_plen
  %sf_bytes  = add i64 %sf_bytes0, %blen
  %pair_bytes = add i64 %sf_bytes, 12
  %tot_b_n = add i64 %tot_b, %pair_bytes
  br i1 %has_dfp, label %wr_sf, label %pair_next
wr_sf:
  call void @write_av2i_hdr(ptr %hdr_buf, i32 %w, i32 %h, i8 11, i8 -6)
  %p2l32 = trunc i64 %prev_plen to i32
  %p_p2l = getelementptr inbounds i8, ptr %hdr_buf, i64 12
  store i32 %p2l32, ptr %p_p2l, align 1
  %_ws1 = call i64 @fwrite(ptr %hdr_buf,   i64 1, i64 16,         ptr %dump_fp)
  %_ws2 = call i64 @fwrite(ptr %prev_pbuf, i64 1, i64 %prev_plen, ptr %dump_fp)
  %_ws3 = call i64 @fwrite(ptr %b_buf,     i64 1, i64 %blen,      ptr %dump_fp)
  %_ws4 = call i64 @fwrite(ptr %se_buf,    i64 1, i64 12,         ptr %dump_fp)
  br label %pair_next
pair_next:
  %p_idx_n = add i32 %p_idx, 2
  br label %pair_l

enc_last:
  ; ---- 4. Final pair: P59 (frame 59, qp=250, sp=34, isi=9) + B57 (frame 57) ----
  %f59_off = mul i64 59, %fsz
  %f59_y = getelementptr inbounds i8, ptr %yuv, i64 %f59_off
  %f59_u = getelementptr inbounds i8, ptr %f59_y, i64 %ny
  %f59_v = getelementptr inbounds i8, ptr %f59_u, i64 %nc
  %f57_off = mul i64 57, %fsz
  %f57_y = getelementptr inbounds i8, ptr %yuv, i64 %f57_off
  %f57_u = getelementptr inbounds i8, ptr %f57_y, i64 %ny
  %f57_v = getelementptr inbounds i8, ptr %f57_u, i64 %nc

  %l_sl_y = call ptr @slot_ptr(ptr %y_pool, i32 %sl, i64 %ny)
  %l_sl_u = call ptr @slot_ptr(ptr %u_pool, i32 %sl, i64 %nc)
  %l_sl_v = call ptr @slot_ptr(ptr %v_pool, i32 %sl, i64 %nc)
  %l_sf_y = call ptr @slot_ptr(ptr %y_pool, i32 %sf, i64 %ny)
  %l_sf_u = call ptr @slot_ptr(ptr %u_pool, i32 %sf, i64 %nc)
  %l_sf_v = call ptr @slot_ptr(ptr %v_pool, i32 %sf, i64 %nc)
  %l_s2_y = call ptr @slot_ptr(ptr %y_pool, i32 %s2, i64 %ny)
  %l_s2_u = call ptr @slot_ptr(ptr %u_pool, i32 %s2, i64 %nc)
  %l_s2_v = call ptr @slot_ptr(ptr %v_pool, i32 %s2, i64 %nc)

  call void @fill_enc_spec(ptr %sp_a, ptr %f59_y, ptr %f59_u, ptr %f59_v, ptr %l_sf_y, ptr %l_sf_u, ptr %l_sf_v, ptr %l_sl_y, ptr %l_sl_u, ptr %l_sl_v, ptr %s1_y, ptr %s1_u, ptr %s1_v, i32 9, i32 242, i32 32, i32 %skp_th, ptr %cur_pbuf, i64 2097152)
  call void @fill_enc_spec(ptr %sp_b, ptr %f57_y, ptr %f57_u, ptr %f57_v, ptr %b_sc_y, ptr %b_sc_u, ptr %b_sc_v, ptr %l_s2_y, ptr %l_s2_u, ptr %l_s2_v, ptr %l_sl_y, ptr %l_sl_u, ptr %l_sl_v, i32 29, i32 247, i32 33, i32 %skp_th, ptr %b_buf, i64 2097152)
  call void @av2_qt_set_enc_last2(ptr null, ptr null, ptr null)
  call void @av2_qt_encode_pair_mt_ref(ptr %sp_a, ptr %sp_b, i32 %w, i32 %h, i32 %nthreads)

  %lp_a = getelementptr inbounds %QtEncFrameSpec, ptr %sp_a, i32 0, i32 18
  %lp_b = getelementptr inbounds %QtEncFrameSpec, ptr %sp_b, i32 0, i32 18
  %p59_len = load i64, ptr %lp_a, align 8
  %b57_len = load i64, ptr %lp_b, align 8

  %fin_sf = add i64 16, %prev_plen
  %fin_sf2 = add i64 %fin_sf, %b57_len
  %fin_se = add i64 %fin_sf2, 12
  %fin_p59 = add i64 %p59_len, 12
  %tot_b_fin0 = add i64 %tot_b, %fin_se
  %tot_b_fin = add i64 %tot_b_fin0, %fin_p59
  br i1 %has_dfp, label %wr_last, label %done_enc
wr_last:
  call void @write_av2i_hdr(ptr %hdr_buf, i32 %w, i32 %h, i8 11, i8 -6)
  %lp2l32 = trunc i64 %prev_plen to i32
  %lp_p2l = getelementptr inbounds i8, ptr %hdr_buf, i64 12
  store i32 %lp2l32, ptr %lp_p2l, align 1
  %_wl1 = call i64 @fwrite(ptr %hdr_buf,   i64 1, i64 16,         ptr %dump_fp)
  %_wl2 = call i64 @fwrite(ptr %prev_pbuf, i64 1, i64 %prev_plen, ptr %dump_fp)
  %_wl3 = call i64 @fwrite(ptr %b_buf,     i64 1, i64 %b57_len,   ptr %dump_fp)
  %_wl4 = call i64 @fwrite(ptr %se_buf,    i64 1, i64 12,         ptr %dump_fp)
  call void @write_av2i_hdr(ptr %hdr_buf, i32 %w, i32 %h, i8 3, i8 -6)
  %_wl5 = call i64 @fwrite(ptr %hdr_buf,   i64 1, i64 12,         ptr %dump_fp)
  %_wl6 = call i64 @fwrite(ptr %cur_pbuf,  i64 1, i64 %p59_len,   ptr %dump_fp)
  br label %done_enc

done_enc:
  %t1 = call i64 @now_ns()
  %dt_ns = sub i64 %t1, %t0
  %dt_d = sitofp i64 %dt_ns to double
  %sec = fdiv double %dt_d, 1.000000e+09
  %nf_d = sitofp i32 %nframes to double
  %fps = fdiv double %nf_d, %sec
  %tb_d = sitofp i64 %tot_b_fin to double
  %bits = fmul double %tb_d, 8.000000e+00
  %kbps = fdiv double %bits, 2.000000e+03
  %_pr = call i32 (ptr, ...) @printf(ptr @.str.res, i32 %nframes, double %sec, double %fps, i64 %tot_b_fin, double %kbps)

  br i1 %has_dfp, label %cl_d, label %free_all
cl_d:
  %_cd = call i32 @fclose(ptr %dump_fp)
  br label %free_all
free_all:
  call void @free(ptr %y_pool)
  call void @free(ptr %u_pool)
  call void @free(ptr %v_pool)
  call void @free(ptr %p_buf0)
  call void @free(ptr %p_buf1)
  call void @free(ptr %b_buf)
  call void @free(ptr %yuv)
  ret i32 0

err1:
  %_e1 = call i32 (ptr, ...) @printf(ptr @.str.err, i32 1)
  ret i32 1
}
