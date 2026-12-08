; ============================================================================
; IronAV2 Pure LLVM 23 IR Standalone Frame-Parallel MP4 Decoder Benchmark
; Parses ISOBMFF stsz/stco and decodes all frames using 12-core work-stealing
; frame-level parallelism (@av2_qt_decode_pair_mt_prev: P[t+2] + B[t-1]) +
; batched 2-plane Apple Metal GPU CDEF (apples-to-apples vs dav1d CLI!).
; ============================================================================

target triple = "arm64-apple-macosx15.0.0"

%struct.timespec = type { i64, i64 }

%QtDecFrameSpec = type {
  ptr, i64,
  ptr, ptr, ptr,
  ptr, ptr, ptr,
  ptr, ptr, ptr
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
declare i32 @llvm.bswap.i32(i32)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

declare void @av2_qt_set_dec_last2(ptr, ptr, ptr)
declare i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr, i64, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32)
declare i32 @av2_qt_decode_pair_mt_prev(ptr, ptr, i32, i32, i32)

@.str.rb  = private unnamed_addr constant [3 x i8] c"rb\00"
@.str.wb  = private unnamed_addr constant [3 x i8] c"wb\00"
@.str.def = private unnamed_addr constant [21 x i8] c"/tmp/golden_m175.mp4\00"
@.str.hdr = private unnamed_addr constant [59 x i8] c"[bench_qt_decode PAIR] frames=%d threads=%d runs=%d %dx%d\0A\00"
@.str.run = private unnamed_addr constant [41 x i8] c"  run %d: %.2f ms (%.1f fps, %.2f ms/f)\0A\00"
@.str.err = private unnamed_addr constant [33 x i8] c"[bench_qt_decode] ERROR code=%d\0A\00"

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

define internal i64 @find_fourcc(ptr %buf, i64 %len, i32 %cc_le) {
entry:
  %lim = sub i64 %len, 4
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %in, %next ]
  %ok = icmp slt i64 %i, %lim
  br i1 %ok, label %chk, label %not_found
chk:
  %p = getelementptr inbounds i8, ptr %buf, i64 %i
  %v = load i32, ptr %p, align 1
  %eq = icmp eq i32 %v, %cc_le
  br i1 %eq, label %found, label %next
next:
  %in = add i64 %i, 1
  br label %loop
found:
  ret i64 %i
not_found:
  ret i64 -1
}

define internal ptr @slot_ptr(ptr %base, i32 %slot, i64 %plane_sz) alwaysinline {
  %s64 = zext i32 %slot to i64
  %off = mul i64 %s64, %plane_sz
  %p = getelementptr inbounds i8, ptr %base, i64 %off
  ret ptr %p
}

define internal void @write_yuv_frame(ptr %fp, ptr %y, ptr %u, ptr %v, i64 %ny, i64 %nc) {
  %is_null = icmp eq ptr %fp, null
  br i1 %is_null, label %done, label %wr
wr:
  %_1 = call i64 @fwrite(ptr %y, i64 1, i64 %ny, ptr %fp)
  %_2 = call i64 @fwrite(ptr %u, i64 1, i64 %nc, ptr %fp)
  %_3 = call i64 @fwrite(ptr %v, i64 1, i64 %nc, ptr %fp)
  br label %done
done:
  ret void
}

define internal void @fill_spec(
    ptr %sp, ptr %in_b, i64 %in_l,
    ptr %dy, ptr %du, ptr %dv,
    ptr %py, ptr %pu, ptr %pv,
    ptr %gy, ptr %gu, ptr %gv) alwaysinline {
  %f0  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 0
  %f1  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 1
  %f2  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 2
  %f3  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 3
  %f4  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 4
  %f5  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 5
  %f6  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 6
  %f7  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 7
  %f8  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 8
  %f9  = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 9
  %f10 = getelementptr inbounds %QtDecFrameSpec, ptr %sp, i32 0, i32 10
  store ptr %in_b, ptr %f0,  align 8
  store i64 %in_l, ptr %f1,  align 8
  store ptr %dy,   ptr %f2,  align 8
  store ptr %du,   ptr %f3,  align 8
  store ptr %dv,   ptr %f4,  align 8
  store ptr %py,   ptr %f5,  align 8
  store ptr %pu,   ptr %f6,  align 8
  store ptr %pv,   ptr %f7,  align 8
  store ptr %gy,   ptr %f8,  align 8
  store ptr %gu,   ptr %f9,  align 8
  store ptr %gv,   ptr %f10, align 8
  ret void
}

; Decode one full 60-frame pass using frame-parallel P[t+2] + B[t-1] pairing
define internal i32 @decode_stream_pair(
    ptr %ptrs, ptr %lens, i32 %nframes, i32 %w, i32 %h, i32 %nthreads,
    ptr %y_pool, ptr %u_pool, ptr %v_pool,
    ptr %by_out, ptr %bu_out, ptr %bv_out,
    ptr %dump_fp) {
entry:
  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  %ny32 = mul i32 %w, %h
  %nc32 = mul i32 %cw, %ch
  %ny = zext i32 %ny32 to i64
  %nc = zext i32 %nc32 to i64
  %sp_a = alloca %QtDecFrameSpec, align 8
  %sp_b = alloca %QtDecFrameSpec, align 8

  ; 5 DPB slots: 0=last, 1=gold, 2=fut, 3=l2, 4=free
  %s_last = alloca i32, align 4
  %s_gold = alloca i32, align 4
  %s_fut  = alloca i32, align 4
  %s_l2   = alloca i32, align 4
  %s_free = alloca i32, align 4
  store i32 0, ptr %s_last, align 4
  store i32 1, ptr %s_gold, align 4
  store i32 2, ptr %s_fut,  align 4
  store i32 3, ptr %s_l2,   align 4
  store i32 4, ptr %s_free, align 4

  ; Pending B1 state (from previous superframe)
  %has_pb  = alloca i32, align 4
  %pb_pay  = alloca ptr, align 8
  %pb_len  = alloca i64, align 8
  %pb_prev = alloca i32, align 4
  %pb_gold = alloca i32, align 4
  %has_se_hold = alloca i32, align 4
  %se_hold_slot = alloca i32, align 4
  store i32 0, ptr %has_pb, align 4
  store i32 0, ptr %has_se_hold, align 4

  br label %loop

loop:
  %k = phi i32 [ 0, %entry ], [ %kn, %next ]
  %done = icmp sge i32 %k, %nframes
  br i1 %done, label %flush_end, label %body

body:
  %k64 = zext i32 %k to i64
  %p_tu = getelementptr inbounds ptr, ptr %ptrs, i64 %k64
  %p_tl = getelementptr inbounds i64, ptr %lens, i64 %k64
  %tu = load ptr, ptr %p_tu, align 8
  %tl = load i64, ptr %p_tl, align 8
  %p_fl = getelementptr inbounds i8, ptr %tu, i64 8
  %fl8 = load i8, ptr %p_fl, align 1
  %fl = zext i8 %fl8 to i32

  %sl = load i32, ptr %s_last, align 4
  %sg = load i32, ptr %s_gold, align 4
  %sf = load i32, ptr %s_fut,  align 4
  %s2 = load i32, ptr %s_l2,   align 4
  %sr = load i32, ptr %s_free, align 4

  %ry  = call ptr @slot_ptr(ptr %y_pool, i32 %sl, i64 %ny)
  %ru  = call ptr @slot_ptr(ptr %u_pool, i32 %sl, i64 %nc)
  %rv  = call ptr @slot_ptr(ptr %v_pool, i32 %sl, i64 %nc)
  %gy  = call ptr @slot_ptr(ptr %y_pool, i32 %sg, i64 %ny)
  %gu  = call ptr @slot_ptr(ptr %u_pool, i32 %sg, i64 %nc)
  %gv  = call ptr @slot_ptr(ptr %v_pool, i32 %sg, i64 %nc)
  %fy  = call ptr @slot_ptr(ptr %y_pool, i32 %sf, i64 %ny)
  %fu  = call ptr @slot_ptr(ptr %u_pool, i32 %sf, i64 %nc)
  %fv  = call ptr @slot_ptr(ptr %v_pool, i32 %sf, i64 %nc)
  %l2y = call ptr @slot_ptr(ptr %y_pool, i32 %s2, i64 %ny)
  %l2u = call ptr @slot_ptr(ptr %u_pool, i32 %s2, i64 %nc)
  %l2v = call ptr @slot_ptr(ptr %v_pool, i32 %s2, i64 %nc)

  %is_se_b = and i32 %fl, 32
  %is_se = icmp ne i32 %is_se_b, 0
  br i1 %is_se, label %do_se, label %chk_sf

do_se:
  ; SHOW_EXISTING: P2 is in slot %sf. Hold it for output right after pending B1 finishes!
  ; Rotate 5 slots: new_last = sf, new_l2 = sl, new_fut = sr, new_free = s2
  store i32 %sf, ptr %s_last, align 4
  store i32 %sl, ptr %s_l2,   align 4
  store i32 %sr, ptr %s_fut,  align 4
  store i32 %s2, ptr %s_free, align 4
  ; Check golden refresh (flags & 4)
  %se_rf = and i32 %fl, 4
  %se_ug = icmp ne i32 %se_rf, 0
  br i1 %se_ug, label %se_gold_upd, label %se_hold
se_gold_upd:
  ; Copy new_last (sf) -> gold (sg), and set new_l2 = sg (preserving sl for pending B1!)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gy, ptr align 1 %fy, i64 %ny, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gu, ptr align 1 %fu, i64 %nc, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gv, ptr align 1 %fv, i64 %nc, i1 false)
  store i32 %sg, ptr %s_l2,   align 4
  store i32 %sl, ptr %s_free, align 4
  ; Put old s2 in fut (free!)
  store i32 %s2, ptr %s_fut,  align 4
  br label %se_hold
se_hold:
  store i32 1,   ptr %has_se_hold, align 4
  store i32 %sf, ptr %se_hold_slot, align 4
  br label %next

chk_sf:
  %is_sf_b = and i32 %fl, 8
  %is_sf = icmp ne i32 %is_sf_b, 0
  br i1 %is_sf, label %do_sf, label %do_single

do_sf:
  %p_p2l = getelementptr inbounds i8, ptr %tu, i64 12
  %p2l32 = load i32, ptr %p_p2l, align 1
  %p2l = zext i32 %p2l32 to i64
  %p2e = add i64 16, %p2l
  %p2_pay = getelementptr inbounds i8, ptr %tu, i64 16
  %b1_pay = getelementptr inbounds i8, ptr %tu, i64 %p2e
  %b1_len = sub i64 %tl, %p2e

  %hpb = load i32, ptr %has_pb, align 4
  %have_pb = icmp ne i32 %hpb, 0
  br i1 %have_pb, label %sf_pair, label %sf_solo

sf_pair:
  ; Decode NEW P2 (into sf) AND PENDING B1 (into by_out) SIMULTANEOUSLY across all 12 cores!
  %op_pay  = load ptr, ptr %pb_pay,  align 8
  %op_len  = load i64, ptr %pb_len,  align 8
  %op_ps   = load i32, ptr %pb_prev, align 4
  %op_gs   = load i32, ptr %pb_gold, align 4
  %op_py = call ptr @slot_ptr(ptr %y_pool, i32 %op_ps, i64 %ny)
  %op_pu = call ptr @slot_ptr(ptr %u_pool, i32 %op_ps, i64 %nc)
  %op_pv = call ptr @slot_ptr(ptr %v_pool, i32 %op_ps, i64 %nc)
  %op_gy = call ptr @slot_ptr(ptr %y_pool, i32 %op_gs, i64 %ny)
  %op_gu = call ptr @slot_ptr(ptr %u_pool, i32 %op_gs, i64 %nc)
  %op_gv = call ptr @slot_ptr(ptr %v_pool, i32 %op_gs, i64 %nc)
  call void @fill_spec(ptr %sp_a, ptr %p2_pay, i64 %p2l, ptr %fy, ptr %fu, ptr %fv, ptr %ry, ptr %ru, ptr %rv, ptr %gy, ptr %gu, ptr %gv)
  call void @fill_spec(ptr %sp_b, ptr %op_pay, i64 %op_len, ptr %by_out, ptr %bu_out, ptr %bv_out, ptr %op_py, ptr %op_pu, ptr %op_pv, ptr %op_gy, ptr %op_gu, ptr %op_gv)
  call void @av2_qt_set_dec_last2(ptr %l2y, ptr %l2u, ptr %l2v)
  %rc_pair = call i32 @av2_qt_decode_pair_mt_prev(ptr %sp_a, ptr %sp_b, i32 %w, i32 %h, i32 %nthreads)
  call void @av2_qt_set_dec_last2(ptr null, ptr null, ptr null)
  ; Emit B1 (frame t-1) then held SE (frame t) in exact display order!
  call void @write_yuv_frame(ptr %dump_fp, ptr %by_out, ptr %bu_out, ptr %bv_out, i64 %ny, i64 %nc)
  %hs_s = load i32, ptr %se_hold_slot, align 4
  %hs_y = call ptr @slot_ptr(ptr %y_pool, i32 %hs_s, i64 %ny)
  %hs_u = call ptr @slot_ptr(ptr %u_pool, i32 %hs_s, i64 %nc)
  %hs_v = call ptr @slot_ptr(ptr %v_pool, i32 %hs_s, i64 %nc)
  call void @write_yuv_frame(ptr %dump_fp, ptr %hs_y, ptr %hs_u, ptr %hs_v, i64 %ny, i64 %nc)
  store i32 0, ptr %has_se_hold, align 4
  ; Defer new B1
  store i32 1,       ptr %has_pb,  align 4
  store ptr %b1_pay, ptr %pb_pay,  align 8
  store i64 %b1_len, ptr %pb_len,  align 8
  store i32 %sl,     ptr %pb_prev, align 4
  store i32 %sf,     ptr %pb_gold, align 4
  br label %next

sf_solo:
  ; First superframe (no pending B1 yet): decode P2 into sf, defer B1
  call void @av2_qt_set_dec_last2(ptr %l2y, ptr %l2u, ptr %l2v)
  %rc_p2 = call i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr %p2_pay, i64 %p2l, ptr %fy, ptr %fu, ptr %fv, ptr %ry, ptr %ru, ptr %rv, ptr %gy, ptr %gu, ptr %gv, i32 %w, i32 %h, i32 %nthreads)
  call void @av2_qt_set_dec_last2(ptr null, ptr null, ptr null)
  store i32 1,       ptr %has_pb,  align 4
  store ptr %b1_pay, ptr %pb_pay,  align 8
  store i64 %b1_len, ptr %pb_len,  align 8
  store i32 %sl,     ptr %pb_prev, align 4
  store i32 %sf,     ptr %pb_gold, align 4
  br label %next

do_single:
  %pay = getelementptr inbounds i8, ptr %tu, i64 12
  %plen = sub i64 %tl, 12
  %hpb_s = load i32, ptr %has_pb, align 4
  %have_pb_s = icmp ne i32 %hpb_s, 0
  br i1 %have_pb_s, label %single_pair, label %single_solo

single_pair:
  ; Last single frame (e.g., P59) paired with pending B57!
  %sp_op_pay  = load ptr, ptr %pb_pay,  align 8
  %sp_op_len  = load i64, ptr %pb_len,  align 8
  %sp_op_ps   = load i32, ptr %pb_prev, align 4
  %sp_op_gs   = load i32, ptr %pb_gold, align 4
  %sp_op_py = call ptr @slot_ptr(ptr %y_pool, i32 %sp_op_ps, i64 %ny)
  %sp_op_pu = call ptr @slot_ptr(ptr %u_pool, i32 %sp_op_ps, i64 %nc)
  %sp_op_pv = call ptr @slot_ptr(ptr %v_pool, i32 %sp_op_ps, i64 %nc)
  %sp_op_gy = call ptr @slot_ptr(ptr %y_pool, i32 %sp_op_gs, i64 %ny)
  %sp_op_gu = call ptr @slot_ptr(ptr %u_pool, i32 %sp_op_gs, i64 %nc)
  %sp_op_gv = call ptr @slot_ptr(ptr %v_pool, i32 %sp_op_gs, i64 %nc)
  call void @fill_spec(ptr %sp_a, ptr %pay, i64 %plen, ptr %fy, ptr %fu, ptr %fv, ptr %ry, ptr %ru, ptr %rv, ptr %gy, ptr %gu, ptr %gv)
  call void @fill_spec(ptr %sp_b, ptr %sp_op_pay, i64 %sp_op_len, ptr %by_out, ptr %bu_out, ptr %bv_out, ptr %sp_op_py, ptr %sp_op_pu, ptr %sp_op_pv, ptr %sp_op_gy, ptr %sp_op_gu, ptr %sp_op_gv)
  %rc_sp = call i32 @av2_qt_decode_pair_mt_prev(ptr %sp_a, ptr %sp_b, i32 %w, i32 %h, i32 %nthreads)
  call void @write_yuv_frame(ptr %dump_fp, ptr %by_out, ptr %bu_out, ptr %bv_out, i64 %ny, i64 %nc)
  %hs_s2 = load i32, ptr %se_hold_slot, align 4
  %hs_y2 = call ptr @slot_ptr(ptr %y_pool, i32 %hs_s2, i64 %ny)
  %hs_u2 = call ptr @slot_ptr(ptr %u_pool, i32 %hs_s2, i64 %nc)
  %hs_v2 = call ptr @slot_ptr(ptr %v_pool, i32 %hs_s2, i64 %nc)
  call void @write_yuv_frame(ptr %dump_fp, ptr %hs_y2, ptr %hs_u2, ptr %hs_v2, i64 %ny, i64 %nc)
  call void @write_yuv_frame(ptr %dump_fp, ptr %fy, ptr %fu, ptr %fv, i64 %ny, i64 %nc)
  store i32 0, ptr %has_pb, align 4
  store i32 0, ptr %has_se_hold, align 4
  ; Rotate sf -> last
  store i32 %sf, ptr %s_last, align 4
  store i32 %sl, ptr %s_fut,  align 4
  br label %next

single_solo:
  ; Keyframe I0 (or standalone single frame)
  %rc_s = call i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr %pay, i64 %plen, ptr %ry, ptr %ru, ptr %rv, ptr %ry, ptr %ru, ptr %rv, ptr %gy, ptr %gu, ptr %gv, i32 %w, i32 %h, i32 %nthreads)
  %is_key = icmp eq i32 %fl, 0
  %rf_b = and i32 %fl, 4
  %has_rf = icmp ne i32 %rf_b, 0
  %upd_g = or i1 %is_key, %has_rf
  br i1 %upd_g, label %single_upd_g, label %single_out
single_upd_g:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gy,  ptr align 1 %ry, i64 %ny, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gu,  ptr align 1 %ru, i64 %nc, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gv,  ptr align 1 %rv, i64 %nc, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2y, ptr align 1 %ry, i64 %ny, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2u, ptr align 1 %ru, i64 %nc, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2v, ptr align 1 %rv, i64 %nc, i1 false)
  br label %single_out
single_out:
  call void @write_yuv_frame(ptr %dump_fp, ptr %ry, ptr %ru, ptr %rv, i64 %ny, i64 %nc)
  br label %next

next:
  %kn = add i32 %k, 1
  br label %loop

flush_end:
  ; If stream ended with a pending B1, decode and emit it
  %hpb_e = load i32, ptr %has_pb, align 4
  %have_pb_e = icmp ne i32 %hpb_e, 0
  br i1 %have_pb_e, label %do_flush_b, label %ret_ok
do_flush_b:
  %ep_pay = load ptr, ptr %pb_pay,  align 8
  %ep_len = load i64, ptr %pb_len,  align 8
  %ep_ps  = load i32, ptr %pb_prev, align 4
  %ep_gs  = load i32, ptr %pb_gold, align 4
  %ep_py = call ptr @slot_ptr(ptr %y_pool, i32 %ep_ps, i64 %ny)
  %ep_pu = call ptr @slot_ptr(ptr %u_pool, i32 %ep_ps, i64 %nc)
  %ep_pv = call ptr @slot_ptr(ptr %v_pool, i32 %ep_ps, i64 %nc)
  %ep_gy = call ptr @slot_ptr(ptr %y_pool, i32 %ep_gs, i64 %ny)
  %ep_gu = call ptr @slot_ptr(ptr %u_pool, i32 %ep_gs, i64 %nc)
  %ep_gv = call ptr @slot_ptr(ptr %v_pool, i32 %ep_gs, i64 %nc)
  %rc_fb = call i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr %ep_pay, i64 %ep_len, ptr %by_out, ptr %bu_out, ptr %bv_out, ptr %ep_py, ptr %ep_pu, ptr %ep_pv, ptr %ep_gy, ptr %ep_gu, ptr %ep_gv, i32 %w, i32 %h, i32 %nthreads)
  call void @write_yuv_frame(ptr %dump_fp, ptr %by_out, ptr %bu_out, ptr %bv_out, i64 %ny, i64 %nc)
  %hse_e = load i32, ptr %has_se_hold, align 4
  %have_se_e = icmp ne i32 %hse_e, 0
  br i1 %have_se_e, label %do_flush_se, label %ret_ok
do_flush_se:
  %es_s = load i32, ptr %se_hold_slot, align 4
  %es_y = call ptr @slot_ptr(ptr %y_pool, i32 %es_s, i64 %ny)
  %es_u = call ptr @slot_ptr(ptr %u_pool, i32 %es_s, i64 %nc)
  %es_v = call ptr @slot_ptr(ptr %v_pool, i32 %es_s, i64 %nc)
  call void @write_yuv_frame(ptr %dump_fp, ptr %es_y, ptr %es_u, ptr %es_v, i64 %ny, i64 %nc)
  br label %ret_ok
ret_ok:
  ret i32 0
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
  %nthreads = phi i32 [ %t_arg, %arg_t ], [ 12, %def_t ]

  %has_r = icmp sgt i32 %argc, 3
  br i1 %has_r, label %arg_r, label %def_r
arg_r:
  %p_a3 = getelementptr inbounds ptr, ptr %argv, i64 3
  %a3 = load ptr, ptr %p_a3, align 8
  %r_arg = call i32 @atoi(ptr %a3)
  br label %got_r
def_r:
  br label %got_r
got_r:
  %nruns = phi i32 [ %r_arg, %arg_r ], [ 5, %def_r ]

  %has_d = icmp sgt i32 %argc, 4
  br i1 %has_d, label %arg_d, label %def_d
arg_d:
  %p_a4 = getelementptr inbounds ptr, ptr %argv, i64 4
  %a4 = load ptr, ptr %p_a4, align 8
  %dfp = call ptr @fopen(ptr %a4, ptr @.str.wb)
  br label %got_d
def_d:
  br label %got_d
got_d:
  %dump_fp = phi ptr [ %dfp, %arg_d ], [ null, %def_d ]

  %fp = call ptr @fopen(ptr %path, ptr @.str.rb)
  %fp_null = icmp eq ptr %fp, null
  br i1 %fp_null, label %err1, label %read_f

read_f:
  %_s1 = call i32 @fseek(ptr %fp, i64 0, i32 2)
  %flen = call i64 @ftell(ptr %fp)
  %_s2 = call i32 @fseek(ptr %fp, i64 0, i32 0)
  %fbuf = call ptr @malloc(i64 %flen)
  %_rd = call i64 @fread(ptr %fbuf, i64 1, i64 %flen, ptr %fp)
  %_cl = call i32 @fclose(ptr %fp)

  %i_stsz = call i64 @find_fourcc(ptr %fbuf, i64 %flen, i32 2054386803)
  %i_stco = call i64 @find_fourcc(ptr %fbuf, i64 %flen, i32 1868788851)
  %ok_sz = icmp sge i64 %i_stsz, 0
  %ok_co = icmp sge i64 %i_stco, 0
  %ok_mp4 = and i1 %ok_sz, %ok_co
  br i1 %ok_mp4, label %parse_mp4, label %err2

parse_mp4:
  %cnt_off = add i64 %i_stsz, 12
  %p_cnt = getelementptr inbounds i8, ptr %fbuf, i64 %cnt_off
  %cnt_be = load i32, ptr %p_cnt, align 1
  %nframes = call i32 @llvm.bswap.i32(i32 %cnt_be)
  %co_off = add i64 %i_stco, 12
  %p_co = getelementptr inbounds i8, ptr %fbuf, i64 %co_off
  %co_be = load i32, ptr %p_co, align 1
  %off0_32 = call i32 @llvm.bswap.i32(i32 %co_be)
  %off0 = zext i32 %off0_32 to i64

  %sz_tbl_off = add i64 %i_stsz, 16
  %sz_tbl = getelementptr inbounds i8, ptr %fbuf, i64 %sz_tbl_off

  %nf64 = zext i32 %nframes to i64
  %arr_b = shl i64 %nf64, 3
  %ptrs = call ptr @malloc(i64 %arr_b)
  %lens = call ptr @malloc(i64 %arr_b)
  br label %fill_l

fill_l:
  %fi = phi i32 [ 0, %parse_mp4 ], [ %fin, %fill_b ]
  %cur_off = phi i64 [ %off0, %parse_mp4 ], [ %next_off, %fill_b ]
  %fdone = icmp sge i32 %fi, %nframes
  br i1 %fdone, label %alloc_dec, label %fill_b

fill_b:
  %fi64 = zext i32 %fi to i64
  %p_sbe = getelementptr inbounds i32, ptr %sz_tbl, i64 %fi64
  %sbe = load i32, ptr %p_sbe, align 1
  %s32 = call i32 @llvm.bswap.i32(i32 %sbe)
  %s64 = zext i32 %s32 to i64
  %fp_i = getelementptr inbounds i8, ptr %fbuf, i64 %cur_off
  %pp_i = getelementptr inbounds ptr, ptr %ptrs, i64 %fi64
  %pl_i = getelementptr inbounds i64, ptr %lens, i64 %fi64
  store ptr %fp_i, ptr %pp_i, align 8
  store i64 %s64, ptr %pl_i, align 8
  %next_off = add i64 %cur_off, %s64
  %fin = add i32 %fi, 1
  br label %fill_l

alloc_dec:
  ; Read w, h from first AV2I header (+4 u16 w, +6 u16 h)
  %tu0 = load ptr, ptr %ptrs, align 8
  %p_w0 = getelementptr inbounds i8, ptr %tu0, i64 4
  %p_h0 = getelementptr inbounds i8, ptr %tu0, i64 6
  %w16 = load i16, ptr %p_w0, align 1
  %h16 = load i16, ptr %p_h0, align 1
  %w = zext i16 %w16 to i32
  %h = zext i16 %h16 to i32
  %_ph = call i32 (ptr, ...) @printf(ptr @.str.hdr, i32 %nframes, i32 %nthreads, i32 %nruns, i32 %w, i32 %h)

  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %ny = mul i64 %w64, %h64
  %nc = lshr i64 %ny, 2
  %ny5 = mul i64 %ny, 5
  %nc5 = mul i64 %nc, 5
  %y_pool = call ptr @calloc(i64 1, i64 %ny5)
  %u_pool = call ptr @calloc(i64 1, i64 %nc5)
  %v_pool = call ptr @calloc(i64 1, i64 %nc5)
  %by_out = call ptr @malloc(i64 %ny)
  %bu_out = call ptr @malloc(i64 %nc)
  %bv_out = call ptr @malloc(i64 %nc)

  ; Warmup run (ri = -1, dumps YUV if dump_fp != null) + nruns timed runs (no disk I/O)
  br label %run_l

run_l:
  %ri = phi i32 [ -1, %alloc_dec ], [ %rin, %run_inc ]
  %rdone = icmp sge i32 %ri, %nruns
  br i1 %rdone, label %cleanup, label %run_b

run_b:
  %is_w = icmp slt i32 %ri, 0
  %fp_use = select i1 %is_w, ptr %dump_fp, ptr null
  %t0 = call i64 @now_ns()
  %_rc = call i32 @decode_stream_pair(ptr %ptrs, ptr %lens, i32 %nframes, i32 %w, i32 %h, i32 %nthreads, ptr %y_pool, ptr %u_pool, ptr %v_pool, ptr %by_out, ptr %bu_out, ptr %bv_out, ptr %fp_use)
  %t1 = call i64 @now_ns()
  br i1 %is_w, label %run_inc, label %print_r

print_r:
  %dt_ns = sub i64 %t1, %t0
  %dt_d = sitofp i64 %dt_ns to double
  %ms = fdiv double %dt_d, 1.000000e+06
  %nf_d = sitofp i32 %nframes to double
  %sec = fdiv double %dt_d, 1.000000e+09
  %fps = fdiv double %nf_d, %sec
  %msf = fdiv double %ms, %nf_d
  %r1 = add i32 %ri, 1
  %_pr = call i32 (ptr, ...) @printf(ptr @.str.run, i32 %r1, double %ms, double %fps, double %msf)
  br label %run_inc

run_inc:
  %rin = add i32 %ri, 1
  br label %run_l

cleanup:
  %has_dfp = icmp ne ptr %dump_fp, null
  br i1 %has_dfp, label %close_d, label %free_all
close_d:
  %_cd = call i32 @fclose(ptr %dump_fp)
  br label %free_all
free_all:
  call void @free(ptr %y_pool)
  call void @free(ptr %u_pool)
  call void @free(ptr %v_pool)
  call void @free(ptr %by_out)
  call void @free(ptr %bu_out)
  call void @free(ptr %bv_out)
  call void @free(ptr %ptrs)
  call void @free(ptr %lens)
  call void @free(ptr %fbuf)
  ret i32 0

err1:
  %_e1 = call i32 (ptr, ...) @printf(ptr @.str.err, i32 1)
  ret i32 1
err2:
  %_e2 = call i32 (ptr, ...) @printf(ptr @.str.err, i32 2)
  ret i32 2
}
