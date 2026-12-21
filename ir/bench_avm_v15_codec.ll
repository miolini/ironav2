; ============================================================================
; IronAV2 — Pure LLVM 23 IR AVM v15.0.0 5-Slot Permanent-GOLDEN 8-Frame B-Pyramid
; ============================================================================
; Slot 0: Permanent crisp GOLDEN Keyframe F0 (never overwritten!)
; Slot 1/2: Ping-Pong L1 Anchors (F8, F16, F24...) with 2-Ref (GOLDEN F0 + prev L1)
; Slot 3: L2 Mid-B-Ref (F4, F12, F20...) with COMPOUND
; Slot 4: L3 Sub-B-Ref (F2, F6, F10, F14...) with COMPOUND
; L4 Leaf B (F1, F3, F5, F7...) with COMPOUND (rff=0)
; ============================================================================

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @printf(ptr, ...)
declare i32 @atoi(ptr)
declare i32 @clock_gettime(i32, ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr nocapture writeonly, ptr nocapture readonly, i64, i1 immarg)
declare i32 @llvm.smin.i32(i32, i32)
declare i32 @llvm.smax.i32(i32, i32)

declare i64 @avm_v15_encode_keyframe_obu_pad(ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, ptr, i64, i32)
declare i64 @avm_v15_encode_pframe_obu_2ref_pad(ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, ptr, ptr, ptr, i32, i32, i32, i32, i32, ptr, i64, ptr, i32, ptr, i32, i32, i32, i32)
declare i64 @avm_v15_write_sef_obu(ptr, i64, i32)
declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare void @avm_v15_dec_set_mt_pool(ptr, ptr)
declare void @avm_v15_dec_set_tmv_buf(ptr, ptr, i64)
declare void @avm_v15_enc_set_tmv_buf(ptr, i64)
declare void @avm_v15_enc_mfmv_kf(i32, i32, i32)
declare void @avm_v15_mctf_filter_frame(ptr, i32, i32, i32, i32, ptr, ptr)
declare void @avm_v15_compute_tpl_dq_map(ptr, i32, i32, i32, i32, ptr)
declare void @avm_v15_compute_vaq_dq_map(ptr, i32, i32, i32, ptr)
declare void @avm_v15_compute_inter_tpl_dq_map(ptr, i32, i32, i32, i32, ptr)
declare i32  @avm_v15_estimate_gop_corr(ptr, i32, i32, i32)
declare void @avm_v15_set_kf_tpl_dq(ptr, i32)
declare void @avm_v15_set_inter_dq(ptr, i32)
declare void @avm_v15_set_lr_orig_y(ptr)
declare void @avm_v15_enc_set_explicit_refs(i32)
declare void @avm_v15_enc_set_opfl(i32)
declare ptr @avm_mt_pool_create(i32)
declare void @avm_mt_pool_destroy(ptr)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)
declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(ptr, ptr)
declare void @avm_enc_frame_ctx_save(ptr)
declare void @avm_enc_frame_ctx_load(ptr)
declare void @avm_v15_enc_mfmv_clone(ptr, ptr)
declare void @avm_v15_enc_bind_mfmv(ptr)
declare ptr @getenv(ptr)
declare i32 @ironav2_metal_me_prepare_pair(ptr, ptr, ptr, ptr, ptr, ptr, i32, i32)
declare void @ironav2_metal_me_clear()
declare i64 @ironav2_metal_get_dispatches()
declare void @ironav2_metal_warmup()

@.str_rb  = private unnamed_addr constant [3 x i8] c"rb\00"
@.str_wb  = private unnamed_addr constant [3 x i8] c"wb\00"
@.str_use = private unnamed_addr constant [80 x i8] c"Usage: bench_avm_v15_codec <in.yuv> <w> <h> <nframes> <qp> <out.obu> <dec.yuv>\0A\00"
@.str_res = private unnamed_addr constant [98 x i8] c"IronAV2 AVM-v15 (%dx%d, %df, q=%d): %lld bytes | Enc=%.1f fps | Dec=%.1f fps | BitExactDiff=%lld\0A\00"
@.str_err = private unnamed_addr constant [29 x i8] c"ERROR: decode rc=%d at f=%d\0A\00"
@.env_gpu_stats = private unnamed_addr constant [18 x i8] c"IRONAV2_GPU_STATS\00"
@.str_gpu_stats = private unnamed_addr constant [32 x i8] c"[GPU] metal_me_dispatches=%lld\0A\00"

define internal i32 @clamp_q(i32 %q) alwaysinline {
entry:
  %a = call i32 @llvm.smax.i32(i32 %q, i32 16)
  %b = call i32 @llvm.smin.i32(i32 %a, i32 248)
  ret i32 %b
}

define internal i32 @pack_ex1(i32 %s0) alwaysinline {
entry:
  %a = shl i32 %s0, 4
  %r = or i32 1, %a
  ret i32 %r
}

define internal i32 @pack_ex2(i32 %s0, i32 %s1) alwaysinline {
entry:
  %a = shl i32 %s0, 4
  %b = shl i32 %s1, 7
  %t = or i32 2, %a
  %r = or i32 %t, %b
  ret i32 %r
}

define internal i32 @past_score(i32 %tdist, i32 %q) alwaysinline {
entry:
  %m6  = call i32 @llvm.smin.i32(i32 %tdist, i32 6)
  %s1  = ashr i32 128, %m6
  %s2  = sub i32 128, %s1
  %ex0 = sub i32 %tdist, 6
  %ex  = call i32 @llvm.smax.i32(i32 %ex0, i32 0)
  %s3  = add i32 %s2, %ex
  %tot = add i32 %s3, %q
  ret i32 %tot
}

define internal double @now_sec() {
entry:
  %ts = alloca [2 x i64], align 8
  %_r = call i32 @clock_gettime(i32 6, ptr %ts)
  %s  = load i64, ptr %ts, align 8
  %p_ns = getelementptr inbounds [2 x i64], ptr %ts, i64 0, i64 1
  %ns = load i64, ptr %p_ns, align 8
  %sd = sitofp i64 %s to double
  %nsd = sitofp i64 %ns to double
  %ns_s = fmul double %nsd, 1.000000e-09
  %tot = fadd double %sd, %ns_s
  ret double %tot
}

define internal i64 @count_diffs(ptr %a, ptr %b, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %in, %loop ]
  %d = phi i64 [ 0, %entry ], [ %dn, %loop ]
  %pa = getelementptr inbounds i8, ptr %a, i64 %i
  %pb = getelementptr inbounds i8, ptr %b, i64 %i
  %va = load i8, ptr %pa, align 1
  %vb = load i8, ptr %pb, align 1
  %neq = icmp ne i8 %va, %vb
  %inc = zext i1 %neq to i64
  %dn = add i64 %d, %inc
  %in = add i64 %i, 1
  %c = icmp slt i64 %in, %n
  br i1 %c, label %loop, label %done
done:
  ret i64 %dn
}

define internal void @emit_inter_frame_src(
    ptr %sy, ptr %rec_all, i32 %fidx, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
    ptr %r0_buf, ptr %r1_buf, i32 %gld_flags, ptr %dpb_dst,
    i32 %q, i32 %rff, i32 %show_f, i32 %rd0, i32 %rd1,
    ptr %obu_all, i64 %obu_cap, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
    ptr %epool, ptr %cdf_in, ptr %cdf_out, i32 %upc, ptr %cdf_tmp) {
entry:
  %fi64 = zext i32 %fidx to i64
  %foff = mul i64 %fi64, %f_sz
  %su = getelementptr inbounds i8, ptr %sy, i64 %y_sz
  %sv = getelementptr inbounds i8, ptr %su, i64 %uv_sz
  %ry = getelementptr inbounds i8, ptr %rec_all, i64 %foff
  %ru = getelementptr inbounds i8, ptr %ry, i64 %y_sz
  %rv = getelementptr inbounds i8, ptr %ru, i64 %uv_sz

  %hp7_e = add i32 %h, 7
  %hpad_e = and i32 %hp7_e, -8
  %need_p = icmp ne i32 %hpad_e, %h
  %w64_e = zext i32 %w to i64
  %hp64_e = zext i32 %hpad_e to i64
  %uvw_e = lshr i32 %w, 1
  %uvhp_e = lshr i32 %hpad_e, 1
  %uvw64_e = zext i32 %uvw_e to i64
  %uvhp64_e = zext i32 %uvhp_e to i64
  %ysz_pad_e = mul i64 %w64_e, %hp64_e
  %uvsz_pad_e = mul i64 %uvw64_e, %uvhp64_e
  %uv2_pad_e = shl i64 %uvsz_pad_e, 1
  %fsz_pad_e = add i64 %ysz_pad_e, %uv2_pad_e

  %r0u = getelementptr inbounds i8, ptr %r0_buf, i64 %ysz_pad_e
  %r0v = getelementptr inbounds i8, ptr %r0u, i64 %uvsz_pad_e
  %has_r1 = icmp ne ptr %r1_buf, null
  %r1u0 = getelementptr inbounds i8, ptr %r1_buf, i64 %ysz_pad_e
  %r1v0 = getelementptr inbounds i8, ptr %r1u0, i64 %uvsz_pad_e
  %r1u = select i1 %has_r1, ptr %r1u0, ptr null
  %r1v = select i1 %has_r1, ptr %r1v0, ptr null

  br i1 %need_p, label %alloc_rp, label %no_rp

alloc_rp:
  %rp_buf = call ptr @malloc(i64 %fsz_pad_e)
  call void @llvm.memset.p0.i64(ptr align 1 %rp_buf, i8 0, i64 %fsz_pad_e, i1 false)
  %rp_u = getelementptr inbounds i8, ptr %rp_buf, i64 %ysz_pad_e
  %rp_v = getelementptr inbounds i8, ptr %rp_u, i64 %uvsz_pad_e
  br label %no_rp

no_rp:
  %rp_ptr = phi ptr [ null, %entry ], [ %rp_buf, %alloc_rp ]
  %ry_u = phi ptr [ %ry, %entry ], [ %rp_buf, %alloc_rp ]
  %ru_u = phi ptr [ %ru, %entry ], [ %rp_u, %alloc_rp ]
  %rv_u = phi ptr [ %rv, %entry ], [ %rp_v, %alloc_rp ]

  %has_ci = icmp ne ptr %cdf_in, null
  br i1 %has_ci, label %cp_ci, label %enc_go
cp_ci:
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %cdf_tmp, ptr align 8 %cdf_in, i64 20176, i1 false)
  br label %enc_go
enc_go:
  %ob_cur = load i64, ptr %p_ob, align 8
  %po = getelementptr inbounds i8, ptr %obu_all, i64 %ob_cur
  %rem = sub i64 %obu_cap, %ob_cur
  %oh = and i32 %fidx, 255
  %nb = call i64 @avm_v15_encode_pframe_obu_2ref_pad(
      ptr %sy, ptr %su, ptr %sv,
      ptr %r0_buf, ptr %r0u, ptr %r0v,
      ptr %r1_buf, ptr %r1u, ptr %r1v, i32 %gld_flags,
      ptr %ry_u, ptr %ru_u, ptr %rv_u,
      i32 %w, i32 %h, i32 %q, i32 %oh, i32 %rff,
      ptr %po, i64 %rem, ptr %cdf_tmp, i32 %upc, ptr %epool, i32 %show_f, i32 %rd0, i32 %rd1, i32 1)
  br i1 %need_p, label %cp_rec_back, label %after_rec_back

cp_rec_back:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ry, ptr align 1 %ry_u, i64 %y_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ru, ptr align 1 %ru_u, i64 %uv_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %rv, ptr align 1 %rv_u, i64 %uv_sz, i1 false)
  br label %after_rec_back

after_rec_back:
  %has_co = icmp ne ptr %cdf_out, null
  br i1 %has_co, label %cp_co, label %after_co
cp_co:
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %cdf_out, ptr align 8 %cdf_tmp, i64 20176, i1 false)
  br label %after_co
after_co:

  %np = load i32, ptr %p_npkt, align 4
  %np64 = zext i32 %np to i64
  %p_off = getelementptr inbounds i64, ptr %obu_offs, i64 %np64
  %p_len = getelementptr inbounds i64, ptr %obu_lens, i64 %np64
  store i64 %ob_cur, ptr %p_off, align 8
  store i64 %nb,     ptr %p_len, align 8
  %ob_n = add i64 %ob_cur, %nb
  %np_n = add i32 %np, 1
  store i64 %ob_n, ptr %p_ob, align 8
  store i32 %np_n, ptr %p_npkt, align 4

  %do_cp = icmp ne ptr %dpb_dst, null
  br i1 %do_cp, label %cp_dpb, label %done
cp_dpb:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dpb_dst, ptr align 1 %ry_u, i64 %fsz_pad_e, i1 false)
  br label %done
done:
  br i1 %need_p, label %free_rp, label %ret_eif
free_rp:
  call void @free(ptr %rp_ptr)
  br label %ret_eif
ret_eif:
  ret void
}

define internal void @emit_inter_frame(
    ptr %in_buf, ptr %rec_all, i32 %fidx, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
    ptr %r0_buf, ptr %r1_buf, i32 %gld_flags, ptr %dpb_dst,
    i32 %q, i32 %rff, i32 %show_f, i32 %rd0, i32 %rd1,
    ptr %obu_all, i64 %obu_cap, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
    ptr %epool, ptr %cdf_in, ptr %cdf_out, i32 %upc, ptr %cdf_tmp) {
entry:
  %fi64 = zext i32 %fidx to i64
  %foff = mul i64 %fi64, %f_sz
  %sy = getelementptr inbounds i8, ptr %in_buf, i64 %foff
  call void @emit_inter_frame_src(ptr %sy, ptr %rec_all, i32 %fidx, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %r0_buf, ptr %r1_buf, i32 %gld_flags, ptr %dpb_dst,
      i32 %q, i32 %rff, i32 %show_f, i32 %rd0, i32 %rd1,
      ptr %obu_all, i64 %obu_cap, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
      ptr %epool, ptr %cdf_in, ptr %cdf_out, i32 %upc, ptr %cdf_tmp)
  ret void
}

define internal void @emit_sef_pkt(i32 %slot, ptr %obu_all, i64 %obu_cap, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt) {
entry:
  %ob_cur = load i64, ptr %p_ob, align 8
  %po = getelementptr inbounds i8, ptr %obu_all, i64 %ob_cur
  %rem = sub i64 %obu_cap, %ob_cur
  %ns = call i64 @avm_v15_write_sef_obu(ptr %po, i64 %rem, i32 %slot)
  %np = load i32, ptr %p_npkt, align 4
  %np64 = zext i32 %np to i64
  %p_off = getelementptr inbounds i64, ptr %obu_offs, i64 %np64
  %p_len = getelementptr inbounds i64, ptr %obu_lens, i64 %np64
  store i64 %ob_cur, ptr %p_off, align 8
  store i64 %ns,     ptr %p_len, align 8
  %ob_n = add i64 %ob_cur, %ns
  %np_n = add i32 %np, 1
  store i64 %ob_n, ptr %p_ob, align 8
  store i32 %np_n, ptr %p_npkt, align 4
  ret void
}

%L5Task = type {
  ptr, ptr, i32, i32, i32, i64, i64, i64,
  ptr, ptr, i32, i32, i32, i32, i32, ptr,
  ptr, ptr, ptr, ptr, i64
}

define internal ptr @l5_worker(ptr %arg) {
entry:
  %p0  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 0
  %p1  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 1
  %p2  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 2
  %p3  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 3
  %p4  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 4
  %p5  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 5
  %p6  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 6
  %p7  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 7
  %p8  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 8
  %p9  = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 9
  %p10 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 10
  %p11 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 11
  %p12 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 12
  %p13 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 13
  %p14 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 14
  %p15 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 15
  %p16 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 16
  %p17 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 17
  %p18 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 18
  %p19 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 19
  %p20 = getelementptr inbounds %L5Task, ptr %arg, i32 0, i32 20

  %in_buf  = load ptr, ptr %p0,  align 8
  %rec_all = load ptr, ptr %p1,  align 8
  %fidx    = load i32, ptr %p2,  align 4
  %w       = load i32, ptr %p3,  align 4
  %h       = load i32, ptr %p4,  align 4
  %y_sz    = load i64, ptr %p5,  align 8
  %uv_sz   = load i64, ptr %p6,  align 8
  %f_sz    = load i64, ptr %p7,  align 8
  %r0_buf  = load ptr, ptr %p8,  align 8
  %r1_buf  = load ptr, ptr %p9,  align 8
  %gld_flg = load i32, ptr %p10, align 4
  %q       = load i32, ptr %p11, align 4
  %rd0     = load i32, ptr %p12, align 4
  %rd1     = load i32, ptr %p13, align 4
  %ex_pk   = load i32, ptr %p14, align 4
  %cdf_in  = load ptr, ptr %p15, align 8
  %obu_b   = load ptr, ptr %p16, align 8
  %fctx_b  = load ptr, ptr %p17, align 8
  %ictx_b  = load ptr, ptr %p18, align 8
  %cdf_b   = load ptr, ptr %p19, align 8

  call void @avm_enc_frame_ctx_load(ptr %fctx_b)
  call void @avm_v15_enc_bind_mfmv(ptr %ictx_b)
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_pk)

  %w_ob  = alloca i64, align 8
  %w_off = alloca i64, align 8
  %w_len = alloca i64, align 8
  %w_np  = alloca i32, align 4
  store i64 0, ptr %w_ob, align 8
  store i32 0, ptr %w_np, align 4
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %fidx, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %r0_buf, ptr %r1_buf, i32 %gld_flg, ptr null,
      i32 %q, i32 0, i32 1, i32 %rd0, i32 %rd1,
      ptr %obu_b, i64 2097152, ptr %w_ob, ptr %w_off, ptr %w_len, ptr %w_np, ptr null,
      ptr %cdf_in, ptr null, i32 3, ptr %cdf_b)
  %nb = load i64, ptr %w_len, align 8
  store i64 %nb, ptr %p20, align 8
  ret ptr null
}

define internal void @emit_l5_pair(
    ptr %in_buf, ptr %rec_all, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz, i32 %q,
    i32 %fA, ptr %r0A, ptr %r1A, i32 %exA, i32 %sefA,
    i32 %fB, ptr %r0B, ptr %r1B, i32 %exB, i32 %sefB,
    ptr %cdf_in, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
    ptr %epool, ptr %cdf_tmp, ptr %l5_ws) {
entry:
  %pw0 = getelementptr inbounds ptr, ptr %l5_ws, i64 0
  %pw1 = getelementptr inbounds ptr, ptr %l5_ws, i64 1
  %pw2 = getelementptr inbounds ptr, ptr %l5_ws, i64 2
  %pw3 = getelementptr inbounds ptr, ptr %l5_ws, i64 3
  %pw4 = getelementptr inbounds ptr, ptr %l5_ws, i64 4
  %l5_obu_b  = load ptr, ptr %pw0, align 8
  %l5_fctx_b = load ptr, ptr %pw1, align 8
  %l5_ictx_b = load ptr, ptr %pw2, align 8
  %l5_tmv_b  = load ptr, ptr %pw3, align 8
  %l5_cdf_b  = load ptr, ptr %pw4, align 8

  call void @avm_v15_enc_mfmv_clone(ptr %l5_ictx_b, ptr %l5_tmv_b)
  call void @avm_enc_frame_ctx_save(ptr %l5_fctx_b)

  %task = alloca %L5Task, align 8
  %tid  = alloca ptr, align 8
  %t0  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 0
  %t1  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 1
  %t2  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 2
  %t3  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 3
  %t4  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 4
  %t5  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 5
  %t6  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 6
  %t7  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 7
  %t8  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 8
  %t9  = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 9
  %t10 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 10
  %t11 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 11
  %t12 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 12
  %t13 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 13
  %t14 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 14
  %t15 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 15
  %t16 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 16
  %t17 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 17
  %t18 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 18
  %t19 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 19
  %t20 = getelementptr inbounds %L5Task, ptr %task, i32 0, i32 20
  store ptr %in_buf,   ptr %t0,  align 8
  store ptr %rec_all,  ptr %t1,  align 8
  store i32 %fB,       ptr %t2,  align 4
  store i32 %w,        ptr %t3,  align 4
  store i32 %h,        ptr %t4,  align 4
  store i64 %y_sz,     ptr %t5,  align 8
  store i64 %uv_sz,    ptr %t6,  align 8
  store i64 %f_sz,     ptr %t7,  align 8
  store ptr %r0B,      ptr %t8,  align 8
  store ptr %r1B,      ptr %t9,  align 8
  store i32 528,       ptr %t10, align 4
  store i32 %q,        ptr %t11, align 4
  store i32 -1,        ptr %t12, align 4
  store i32 1,         ptr %t13, align 4
  store i32 %exB,      ptr %t14, align 4
  store ptr %cdf_in,   ptr %t15, align 8
  store ptr %l5_obu_b, ptr %t16, align 8
  store ptr %l5_fctx_b,ptr %t17, align 8
  store ptr %l5_ictx_b,ptr %t18, align 8
  store ptr %l5_cdf_b, ptr %t19, align 8
  store i64 0,         ptr %t20, align 8

  %h_m7 = and i32 %h, 7
  %h_al8 = icmp eq i32 %h_m7, 0
  br i1 %h_al8, label %prep_gpu_pair, label %skip_gpu_pair
prep_gpu_pair:
  %fA64 = sext i32 %fA to i64
  %offA = mul i64 %fA64, %f_sz
  %syA  = getelementptr inbounds i8, ptr %in_buf, i64 %offA
  %fB64 = sext i32 %fB to i64
  %offB = mul i64 %fB64, %f_sz
  %syB  = getelementptr inbounds i8, ptr %in_buf, i64 %offB
  %gp_r = call i32 @ironav2_metal_me_prepare_pair(ptr %syA, ptr %r0A, ptr %r1A, ptr %syB, ptr %r0B, ptr %r1B, i32 %w, i32 %h)
  br label %go_l5_pair
skip_gpu_pair:
  br label %go_l5_pair
go_l5_pair:
  %gpu_pair = phi i32 [ %gp_r, %prep_gpu_pair ], [ 0, %skip_gpu_pair ]

  %_pc = call i32 @pthread_create(ptr %tid, ptr null, ptr @l5_worker, ptr %task)

  call void @avm_v15_enc_set_explicit_refs(i32 %exA)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %fA, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %r0A, ptr %r1A, i32 528, ptr null,
      i32 %q, i32 0, i32 1, i32 1, i32 -1,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_in, ptr null, i32 3, ptr %cdf_tmp)
  call void @emit_sef_pkt(i32 %sefA, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt)

  %tid_v = load ptr, ptr %tid, align 8
  %_pj = call i32 @pthread_join(ptr %tid_v, ptr null)
  %has_gp_clr = icmp ne i32 %gpu_pair, 0
  br i1 %has_gp_clr, label %do_gp_clr, label %after_gp_clr
do_gp_clr:
  call void @ironav2_metal_me_clear()
  br label %after_gp_clr
after_gp_clr:

  %nbB = load i64, ptr %t20, align 8
  %ob_cur = load i64, ptr %p_ob, align 8
  %po = getelementptr inbounds i8, ptr %obu_all, i64 %ob_cur
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %po, ptr align 1 %l5_obu_b, i64 %nbB, i1 false)
  %np = load i32, ptr %p_npkt, align 4
  %np64 = zext i32 %np to i64
  %p_off = getelementptr inbounds i64, ptr %obu_offs, i64 %np64
  %p_len = getelementptr inbounds i64, ptr %obu_lens, i64 %np64
  store i64 %ob_cur, ptr %p_off, align 8
  store i64 %nbB,    ptr %p_len, align 8
  %ob_n = add i64 %ob_cur, %nbB
  %np_n = add i32 %np, 1
  store i64 %ob_n, ptr %p_ob, align 8
  store i32 %np_n, ptr %p_npkt, align 4

  call void @emit_sef_pkt(i32 %sefB, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt)
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %ok_arg = icmp sge i32 %argc, 8
  br i1 %ok_arg, label %parse_args, label %usage
usage:
  %_u = call i32 (ptr, ...) @printf(ptr @.str_use)
  ret i32 1

parse_args:
  %p1 = getelementptr inbounds ptr, ptr %argv, i64 1
  %p2 = getelementptr inbounds ptr, ptr %argv, i64 2
  %p3 = getelementptr inbounds ptr, ptr %argv, i64 3
  %p4 = getelementptr inbounds ptr, ptr %argv, i64 4
  %p5 = getelementptr inbounds ptr, ptr %argv, i64 5
  %p6 = getelementptr inbounds ptr, ptr %argv, i64 6
  %p7 = getelementptr inbounds ptr, ptr %argv, i64 7
  %in_path  = load ptr, ptr %p1, align 8
  %w_str    = load ptr, ptr %p2, align 8
  %h_str    = load ptr, ptr %p3, align 8
  %nf_str   = load ptr, ptr %p4, align 8
  %qp_str   = load ptr, ptr %p5, align 8
  %obu_path = load ptr, ptr %p6, align 8
  %dec_path = load ptr, ptr %p7, align 8

  %w  = call i32 @atoi(ptr %w_str)
  %h  = call i32 @atoi(ptr %h_str)
  %nf = call i32 @atoi(ptr %nf_str)
  %qp = call i32 @atoi(ptr %qp_str)

  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %uv_w = lshr i32 %w, 1
  %uv_h = lshr i32 %h, 1
  %uvw64 = zext i32 %uv_w to i64
  %uvh64 = zext i32 %uv_h to i64
  %y_sz  = mul i64 %w64, %h64
  %uv_sz = mul i64 %uvw64, %uvh64
  %uv2   = shl i64 %uv_sz, 1
  %f_sz  = add i64 %y_sz, %uv2
  %hp7_p = add i32 %h, 7
  %h_pad = and i32 %hp7_p, -8
  %uvh_pad = lshr i32 %h_pad, 1
  %hp64_p = zext i32 %h_pad to i64
  %uvhp64 = zext i32 %uvh_pad to i64
  %y_sz_pad = mul i64 %w64, %hp64_p
  %uv_sz_pad = mul i64 %uvw64, %uvhp64
  %uv2_pad = shl i64 %uv_sz_pad, 1
  %f_sz_pad = add i64 %y_sz_pad, %uv2_pad
  %nf64  = zext i32 %nf to i64
  %in_tot = mul i64 %f_sz, %nf64

  %in_buf = call ptr @malloc(i64 %in_tot)
  %fi = call ptr @fopen(ptr %in_path, ptr @.str_rb)
  %_rd = call i64 @fread(ptr %in_buf, i64 1, i64 %in_tot, ptr %fi)
  %_ci = call i32 @fclose(ptr %fi)

  %rec_all = call ptr @malloc(i64 %in_tot)
  %s0_buf  = call ptr @malloc(i64 %f_sz_pad) ; slot 0: PERMANENT GOLDEN F0 (never overwritten!)
  %s1_buf  = call ptr @malloc(i64 %f_sz_pad) ; slot 1: L1 ping-pong A
  %s2_buf  = call ptr @malloc(i64 %f_sz_pad) ; slot 2: L1 ping-pong B
  %s3_buf  = call ptr @malloc(i64 %f_sz_pad) ; slot 3: L2 mid-B-ref
  %s4_buf  = call ptr @malloc(i64 %f_sz_pad) ; slot 4: L3 sub-B-ref
  %s5_buf  = call ptr @malloc(i64 %f_sz_pad) ; slot 5: L4 sub-sub-B-ref
  %tf_buf  = call ptr @malloc(i64 %f_sz_pad) ; MCTF temporal-filtered anchor source buffer
  call void @llvm.memset.p0.i64(ptr align 1 %s0_buf, i8 0, i64 %f_sz_pad, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %s1_buf, i8 0, i64 %f_sz_pad, i1 false)

  %obu_cap_f   = add i64 %f_sz, 131072
  %obu_cap_tot = mul i64 %obu_cap_f, %nf64
  %obu_all  = call ptr @malloc(i64 %obu_cap_tot)
  %obu_offs = call ptr @malloc(i64 32768)
  %obu_lens = call ptr @malloc(i64 32768)
  %p_ob     = alloca i64, align 8
  %p_npkt   = alloca i32, align 4
  store i64 0, ptr %p_ob, align 8
  store i32 0, ptr %p_npkt, align 4

  %epool = call ptr @avm_mt_pool_create(i32 8)
  %l5_ws    = alloca [5 x ptr], align 8
  %l5_obu_b  = call ptr @malloc(i64 2097152)
  %l5_fctx_b = call ptr @malloc(i64 1024)
  %l5_ictx_b = call ptr @malloc(i64 1048576)
  %l5_tmv_b  = call ptr @malloc(i64 524288)
  %l5_cdf_b  = call ptr @malloc(i64 24576)
  %l5_p0 = getelementptr inbounds [5 x ptr], ptr %l5_ws, i64 0, i64 0
  %l5_p1 = getelementptr inbounds [5 x ptr], ptr %l5_ws, i64 0, i64 1
  %l5_p2 = getelementptr inbounds [5 x ptr], ptr %l5_ws, i64 0, i64 2
  %l5_p3 = getelementptr inbounds [5 x ptr], ptr %l5_ws, i64 0, i64 3
  %l5_p4 = getelementptr inbounds [5 x ptr], ptr %l5_ws, i64 0, i64 4
  store ptr %l5_obu_b,  ptr %l5_p0, align 8
  store ptr %l5_fctx_b, ptr %l5_p1, align 8
  store ptr %l5_ictx_b, ptr %l5_p2, align 8
  store ptr %l5_tmv_b,  ptr %l5_p3, align 8
  store ptr %l5_cdf_b,  ptr %l5_p4, align 8
  %cdf_s0   = call ptr @malloc(i64 24576)
  %cdf_s1   = call ptr @malloc(i64 24576)
  %cdf_s2   = call ptr @malloc(i64 24576)
  %cdf_s3   = call ptr @malloc(i64 24576)
  %cdf_s4   = call ptr @malloc(i64 24576)
  %cdf_s5   = call ptr @malloc(i64 24576)
  %cdf_tmp  = call ptr @malloc(i64 24576)

  ; Content-Adaptive GOP16 Balanced L1-Anchor B-Pyramid QP schedule:
  ;   Low motion (corr <= 9):   KF(-58), L1(-50), L2(-22), L3(-11), L4(-2), L5(+5)
  ;   Med motion (corr <= 16):  KF(-54), L1(-44), L2(-18), L3(-9),  L4(-2), L5(+3)
  ;   High motion (corr > 16):  KF(-48), L1(-34), L2(-14), L3(-7),  L4(-2), L5(+1)
  %gcorr = call i32 @avm_v15_estimate_gop_corr(ptr %in_buf, i32 %nf, i32 %w, i32 %h)
  %gc_hi = icmp sgt i32 %gcorr, 16
  %gc_md = icmp sgt i32 %gcorr, 9
  %dkf0  = select i1 %gc_md, i32 54, i32 58
  %dkf   = select i1 %gc_hi, i32 48, i32 %dkf0
  %dl10  = select i1 %gc_md, i32 44, i32 50
  %dl1   = select i1 %gc_hi, i32 34, i32 %dl10
  %dl20  = select i1 %gc_md, i32 18, i32 22
  %dl2   = select i1 %gc_hi, i32 14, i32 %dl20
  %dl30  = select i1 %gc_md, i32 9,  i32 11
  %dl3   = select i1 %gc_hi, i32 7,  i32 %dl30
  %dl40  = select i1 %gc_md, i32 2,  i32 2
  %dl4   = select i1 %gc_hi, i32 2,  i32 %dl40
  %dl50  = select i1 %gc_md, i32 3,  i32 5
  %dl5   = select i1 %gc_hi, i32 1,  i32 %dl50
  %q_kf0 = sub i32 %qp, %dkf
  %q_kf  = call i32 @clamp_q(i32 %q_kf0)
  %q_l10 = sub i32 %qp, %dl1
  %q_l1  = call i32 @clamp_q(i32 %q_l10)
  %q_l20 = sub i32 %qp, %dl2
  %q_l2  = call i32 @clamp_q(i32 %q_l20)
  %q_l30 = sub i32 %qp, %dl3
  %q_l3  = call i32 @clamp_q(i32 %q_l30)
  %q_l40 = sub i32 %qp, %dl4
  %q_l4  = call i32 @clamp_q(i32 %q_l40)
  %q_l50 = add i32 %qp, %dl5
  %q_l5  = call i32 @clamp_q(i32 %q_l50)

  ; 1. ENCODE PASS (timed)
  %etmv_b = call ptr @malloc(i64 4718592)
  %tpl_dq = call ptr @malloc(i64 16384)
  call void @avm_v15_enc_set_tmv_buf(ptr %etmv_b, i64 524288)
  call void @ironav2_metal_warmup()
  %t_enc0 = call double @now_sec()

  ; Encode Keyframe F0 -> slot 0 (s0_buf) with true unfiltered original + spatial VAQ delta_q!
  call void @avm_v15_compute_vaq_dq_map(ptr %in_buf, i32 %w, i32 %h, i32 6, ptr %tpl_dq)
  %wp63_k = add i32 %w, 63
  %sbc_k  = lshr i32 %wp63_k, 6
  call void @avm_v15_set_kf_tpl_dq(ptr %tpl_dq, i32 %sbc_k)
  %su0 = getelementptr inbounds i8, ptr %in_buf, i64 %y_sz
  %sv0 = getelementptr inbounds i8, ptr %su0, i64 %uv_sz
  %s0_u = getelementptr inbounds i8, ptr %s0_buf, i64 %y_sz_pad
  %s0_v = getelementptr inbounds i8, ptr %s0_u, i64 %uv_sz_pad
  %ru0 = getelementptr inbounds i8, ptr %rec_all, i64 %y_sz
  %rv0 = getelementptr inbounds i8, ptr %ru0, i64 %uv_sz
  %nk0 = call i64 @avm_v15_encode_keyframe_obu_pad(ptr %in_buf, ptr %su0, ptr %sv0, ptr %s0_buf, ptr %s0_u, ptr %s0_v, i32 %w, i32 %h, i32 %q_kf, ptr %obu_all, i64 %obu_cap_tot, i32 1)
  call void @avm_v15_set_kf_tpl_dq(ptr null, i32 0)
  %kf_ohq = shl i32 %q_kf, 16
  call void @avm_v15_enc_mfmv_kf(i32 %kf_ohq, i32 %w, i32 %h)
  store i64 0,    ptr %obu_offs, align 8
  store i64 %nk0, ptr %obu_lens, align 8
  store i64 %nk0, ptr %p_ob, align 8
  store i32 1,    ptr %p_npkt, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %rec_all, ptr align 1 %s0_buf, i64 %y_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ru0, ptr align 1 %s0_u, i64 %uv_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %rv0, ptr align 1 %s0_v, i64 %uv_sz, i1 false)
  br label %chunk_loop

chunk_loop:
  %s = phi i32 [ 0, %parse_args ], [ %s_next, %chunk_next ]
  %c = phi i32 [ 0, %parse_args ], [ %c_next, %chunk_next ]
  %f16 = add i32 %s, 16
  %has_16 = icmp slt i32 %f16, %nf
  br i1 %has_16, label %chunk_body, label %tail_init

chunk_body:
  %is_c0   = icmp eq i32 %c, 0
  %c_odd_i = and i32 %c, 1
  %c_odd   = icmp ne i32 %c_odd_i, 0
  ; 6-slot Permanent-Golden GOP16 with explicit_ref_frame_map=1:
  ;   slot 0 = PERMANENT GOLDEN F0 (NEVER overwritten!)
  ;   slot 1/2 = Ping-Pong L1 anchors (rff=2 or rff=4)
  ;   slot 3 = L2 (rff=8), slot 4 = L3 (rff=16), slot 5 = L4 (rff=32), L5 leaf (rff=0)
  %p_sl_gt0 = select i1 %c_odd, i32 1, i32 2
  %p_slot   = select i1 %is_c0, i32 0, i32 %p_sl_gt0
  %p_bf_gt0 = select i1 %c_odd, ptr %s1_buf, ptr %s2_buf
  %p_buf    = select i1 %is_c0, ptr %s0_buf, ptr %p_bf_gt0
  %cp_cdf0  = select i1 %c_odd, ptr %cdf_s1, ptr %cdf_s2
  %cp_cdf   = select i1 %is_c0, ptr null, ptr %cp_cdf0

  %f_slot   = select i1 %c_odd, i32 2, i32 1
  %f_buf    = select i1 %c_odd, ptr %s2_buf, ptr %s1_buf
  %cf_cdf   = select i1 %c_odd, ptr %cdf_s2, ptr %cdf_s1
  %rff_l1   = select i1 %c_odd, i32 4, i32 2

  ; Step 1: L1 anchor F[s+16] (show=0, MCTF + true orig_y for NS_WIENER!):
  ;   c==0 (F16): 1-ref explicit [0=F0] (n_refs=1, gld_flags=256, rff=2 -> slot 1)
  ;   c==1 (F32): 2-ref explicit [1=F16, 0=F0] (n_refs=2, gld_flags=512, primary_ref=0=F16!)
  ;   c>=2 (F48): 2-ref explicit [p_slot=F[s], f_slot=F[s-16]] BEFORE overwriting f_slot!
  %is_c1   = icmp eq i32 %c, 1
  %l1_s1   = select i1 %is_c1, i32 0, i32 %f_slot
  %l1_b1   = select i1 %is_c1, ptr %s0_buf, ptr %f_buf
  %ex_l1_0 = call i32 @pack_ex1(i32 0)
  %ex_l1_1 = call i32 @pack_ex2(i32 %p_slot, i32 %l1_s1)
  %ex_l1   = select i1 %is_c0, i32 %ex_l1_0, i32 %ex_l1_1
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_l1)
  %l1_r1   = select i1 %is_c0, ptr null, ptr %l1_b1
  %l1_d1   = select i1 %is_c0, i32 0, i32 32
  %l1_nr   = select i1 %is_c0, i32 256, i32 512
  %l1_upc  = select i1 %is_c0, i32 0, i32 2
  %f16_64  = zext i32 %f16 to i64
  %f16_off = mul i64 %f16_64, %f_sz
  %f16_ory = getelementptr inbounds i8, ptr %in_buf, i64 %f16_off
  call void @avm_v15_compute_vaq_dq_map(ptr %f16_ory, i32 %w, i32 %h, i32 4, ptr %tpl_dq)
  call void @avm_v15_set_inter_dq(ptr %tpl_dq, i32 %sbc_k)
  call void @avm_v15_enc_set_opfl(i32 0)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f16, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %p_buf, ptr %l1_r1, i32 %l1_nr, ptr %f_buf,
      i32 %q_l1, i32 %rff_l1, i32 0, i32 16, i32 %l1_d1,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cp_cdf, ptr %cf_cdf, i32 %l1_upc, ptr %cdf_tmp)
  call void @avm_v15_set_inter_dq(ptr null, i32 0)
  call void @avm_v15_enc_set_opfl(i32 2)

  ; Step 2: L2 mid-B-ref F[s+8] (show=0, rff=8 -> slot 3, explicit [p_slot, f_slot], COMPOUND + VAQ!)
  %f8 = add i32 %s, 8
  %f8_64  = zext i32 %f8 to i64
  %f8_off = mul i64 %f8_64, %f_sz
  %f8_ory = getelementptr inbounds i8, ptr %in_buf, i64 %f8_off
  call void @avm_v15_compute_vaq_dq_map(ptr %f8_ory, i32 %w, i32 %h, i32 3, ptr %tpl_dq)
  call void @avm_v15_set_inter_dq(ptr %tpl_dq, i32 %sbc_k)
  %ex_l2 = call i32 @pack_ex2(i32 %p_slot, i32 %f_slot)
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_l2)
  %l2_upc = select i1 %is_c0, i32 3, i32 2
  %l2_cin = select i1 %is_c0, ptr %cf_cdf, ptr %cp_cdf
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f8, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %p_buf, ptr %f_buf, i32 528, ptr %s3_buf,
      i32 %q_l2, i32 8, i32 0, i32 8, i32 -8,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %l2_cin, ptr %cdf_s3, i32 %l2_upc, ptr %cdf_tmp)
  call void @avm_v15_set_inter_dq(ptr null, i32 0)

  ; --- LEFT HALF: F[s+1..s+8] (ALL explicit 2-ref COMPOUND!) ---
  ; L3 left F[s+4] (show=0, rff=16 -> slot 4, explicit [p_slot(+4), 3(-4)])
  %f4 = add i32 %s, 4
  %ex_f4 = call i32 @pack_ex2(i32 %p_slot, i32 3)
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_f4)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f4, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %p_buf, ptr %s3_buf, i32 528, ptr %s4_buf,
      i32 %q_l3, i32 16, i32 0, i32 4, i32 -4,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s3, ptr %cdf_s4, i32 3, ptr %cdf_tmp)

  ; L4 F[s+2] (show=0, rff=32 -> slot 5, explicit [p_slot(+2), 4(-2)])
  %f2 = add i32 %s, 2
  %ex_f2 = call i32 @pack_ex2(i32 %p_slot, i32 4)
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_f2)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f2, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %p_buf, ptr %s4_buf, i32 528, ptr %s5_buf,
      i32 %q_l4, i32 32, i32 0, i32 2, i32 -2,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s4, ptr %cdf_s5, i32 3, ptr %cdf_tmp)

  ; L5 F[s+1] + F[s+3] (parallel!)
  %f1 = add i32 %s, 1
  %f3 = add i32 %s, 3
  %ex_f1 = call i32 @pack_ex2(i32 %p_slot, i32 5)
  %ex_f3 = call i32 @pack_ex2(i32 4, i32 5)
  call void @emit_l5_pair(ptr %in_buf, ptr %rec_all, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz, i32 %q_l5,
      i32 %f1, ptr %p_buf, ptr %s5_buf, i32 %ex_f1, i32 5,
      i32 %f3, ptr %s4_buf, ptr %s5_buf, i32 %ex_f3, i32 4,
      ptr %cdf_s5, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
      ptr %epool, ptr %cdf_tmp, ptr %l5_ws)

  ; L4 F[s+6] (show=0, rff=32 -> slot 5, explicit [3(-2), 4(+2)])
  %f6 = add i32 %s, 6
  %ex_f6 = call i32 @pack_ex2(i32 3, i32 4)
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_f6)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f6, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %s3_buf, ptr %s4_buf, i32 528, ptr %s5_buf,
      i32 %q_l4, i32 32, i32 0, i32 -2, i32 2,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s4, ptr %cdf_s5, i32 3, ptr %cdf_tmp)

  ; L5 F[s+5] + F[s+7] (parallel!)
  %f5 = add i32 %s, 5
  %f7 = add i32 %s, 7
  %ex_f7 = call i32 @pack_ex2(i32 3, i32 5)
  call void @emit_l5_pair(ptr %in_buf, ptr %rec_all, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz, i32 %q_l5,
      i32 %f5, ptr %s4_buf, ptr %s5_buf, i32 %ex_f3, i32 5,
      i32 %f7, ptr %s3_buf, ptr %s5_buf, i32 %ex_f7, i32 3,
      ptr %cdf_s5, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
      ptr %epool, ptr %cdf_tmp, ptr %l5_ws)

  ; --- RIGHT HALF: F[s+9..s+16] (ALL explicit 2-ref COMPOUND!) ---
  ; L3 right F[s+12] (show=0, rff=16 -> slot 4, explicit [f_slot(-4), 3(+4)])
  %f12 = add i32 %s, 12
  %ex_f12 = call i32 @pack_ex2(i32 %f_slot, i32 3)
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_f12)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f12, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %f_buf, ptr %s3_buf, i32 528, ptr %s4_buf,
      i32 %q_l3, i32 16, i32 0, i32 -4, i32 4,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s3, ptr %cdf_s4, i32 3, ptr %cdf_tmp)

  ; L4 F[s+10] (show=0, rff=32 -> slot 5, explicit [3(+2), 4(-2)])
  %f10 = add i32 %s, 10
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_f6)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f10, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %s3_buf, ptr %s4_buf, i32 528, ptr %s5_buf,
      i32 %q_l4, i32 32, i32 0, i32 2, i32 -2,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s4, ptr %cdf_s5, i32 3, ptr %cdf_tmp)

  ; L5 F[s+9] + F[s+11] (parallel!)
  %f9  = add i32 %s, 9
  %f11 = add i32 %s, 11
  call void @emit_l5_pair(ptr %in_buf, ptr %rec_all, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz, i32 %q_l5,
      i32 %f9,  ptr %s3_buf, ptr %s5_buf, i32 %ex_f7, i32 5,
      i32 %f11, ptr %s4_buf, ptr %s5_buf, i32 %ex_f3, i32 4,
      ptr %cdf_s5, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
      ptr %epool, ptr %cdf_tmp, ptr %l5_ws)

  ; L4 F[s+14] (show=0, rff=32 -> slot 5, explicit [f_slot(-2), 4(+2)])
  %f14 = add i32 %s, 14
  %ex_f14 = call i32 @pack_ex2(i32 %f_slot, i32 4)
  call void @avm_v15_enc_set_explicit_refs(i32 %ex_f14)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f14, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %f_buf, ptr %s4_buf, i32 528, ptr %s5_buf,
      i32 %q_l4, i32 32, i32 0, i32 -2, i32 2,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s4, ptr %cdf_s5, i32 3, ptr %cdf_tmp)

  ; L5 F[s+13] + F[s+15] (parallel!)
  %f13 = add i32 %s, 13
  %f15 = add i32 %s, 15
  %ex_f15 = call i32 @pack_ex2(i32 %f_slot, i32 5)
  call void @emit_l5_pair(ptr %in_buf, ptr %rec_all, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz, i32 %q_l5,
      i32 %f13, ptr %s4_buf, ptr %s5_buf, i32 %ex_f3,  i32 5,
      i32 %f15, ptr %f_buf,  ptr %s5_buf, i32 %ex_f15, i32 %f_slot,
      ptr %cdf_s5, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
      ptr %epool, ptr %cdf_tmp, ptr %l5_ws)
  br label %chunk_next

chunk_next:
  %s_next = add i32 %s, 16
  %c_next = add i32 %c, 1
  br label %chunk_loop

tail_init:
  ; If >= 8 frames remain (e.g. F49..F56 on 60f videos), emit an 8-frame Hierarchical B-Pyramid!
  %f8_t = add i32 %s, 8
  %has_8 = icmp slt i32 %f8_t, %nf
  br i1 %has_8, label %gop8_body, label %tail_pre

gop8_body:
  %g8_isc0 = icmp eq i32 %c, 0
  %g8_oddi = and i32 %c, 1
  %g8_odd  = icmp ne i32 %g8_oddi, 0
  %g8_ps0  = select i1 %g8_odd, i32 1, i32 2
  %g8_psl  = select i1 %g8_isc0, i32 0, i32 %g8_ps0
  %g8_pb0  = select i1 %g8_odd, ptr %s1_buf, ptr %s2_buf
  %g8_pbuf = select i1 %g8_isc0, ptr %s0_buf, ptr %g8_pb0
  %g8_cp0  = select i1 %g8_odd, ptr %cdf_s1, ptr %cdf_s2
  %g8_cp   = select i1 %g8_isc0, ptr null, ptr %g8_cp0
  %g8_fsl  = select i1 %g8_odd, i32 2, i32 1
  %g8_fbuf = select i1 %g8_odd, ptr %s2_buf, ptr %s1_buf
  %g8_cf   = select i1 %g8_odd, ptr %cdf_s2, ptr %cdf_s1
  %g8_rff  = select i1 %g8_odd, i32 4, i32 2

  ; Step 1: Anchor F[s+8] (q_l2 + MCTF + true orig_y for NS_WIENER + 2-ref [p_slot, prev_L1]!)
  %g8_isc1 = icmp eq i32 %c, 1
  %g8_s1   = select i1 %g8_isc1, i32 0, i32 %g8_fsl
  %g8_b1   = select i1 %g8_isc1, ptr %s0_buf, ptr %g8_fbuf
  %g8_ex0  = call i32 @pack_ex1(i32 0)
  %g8_ex1  = call i32 @pack_ex2(i32 %g8_psl, i32 %g8_s1)
  %g8_ex   = select i1 %g8_isc0, i32 %g8_ex0, i32 %g8_ex1
  call void @avm_v15_enc_set_explicit_refs(i32 %g8_ex)
  %g8_r1   = select i1 %g8_isc0, ptr null, ptr %g8_b1
  %g8_d1   = select i1 %g8_isc0, i32 0, i32 24
  %g8_nr   = select i1 %g8_isc0, i32 256, i32 512
  %g8_upc  = select i1 %g8_isc0, i32 0, i32 2
  %g8_qsum = add i32 %q_l1, %q_l2
  %g8_qa   = lshr i32 %g8_qsum, 1
  %g8_f64  = zext i32 %f8_t to i64
  %g8_foff = mul i64 %g8_f64, %f_sz
  %g8_ory  = getelementptr inbounds i8, ptr %in_buf, i64 %g8_foff
  call void @avm_v15_compute_vaq_dq_map(ptr %g8_ory, i32 %w, i32 %h, i32 4, ptr %tpl_dq)
  call void @avm_v15_set_inter_dq(ptr %tpl_dq, i32 %sbc_k)
  call void @avm_v15_enc_set_opfl(i32 0)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %f8_t, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %g8_pbuf, ptr %g8_r1, i32 %g8_nr, ptr %g8_fbuf,
      i32 %g8_qa, i32 %g8_rff, i32 0, i32 8, i32 %g8_d1,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %g8_cp, ptr %g8_cf, i32 %g8_upc, ptr %cdf_tmp)
  call void @avm_v15_set_inter_dq(ptr null, i32 0)
  call void @avm_v15_enc_set_opfl(i32 2)

  ; Step 2: L3 mid-B-ref F[s+4] (show=0, rff=16 -> slot 4, explicit [p_slot(+4), f_slot(-4)])
  %g8_f4  = add i32 %s, 4
  %g8_ex4 = call i32 @pack_ex2(i32 %g8_psl, i32 %g8_fsl)
  call void @avm_v15_enc_set_explicit_refs(i32 %g8_ex4)
  %g8_u2  = select i1 %g8_isc0, i32 3, i32 2
  %g8_c2  = select i1 %g8_isc0, ptr %g8_cf, ptr %g8_cp
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %g8_f4, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %g8_pbuf, ptr %g8_fbuf, i32 528, ptr %s4_buf,
      i32 %q_l3, i32 16, i32 0, i32 4, i32 -4,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %g8_c2, ptr %cdf_s4, i32 %g8_u2, ptr %cdf_tmp)

  ; L4 F[s+2] (show=0, rff=32 -> slot 5, explicit [p_slot(+2), 4(-2)])
  %g8_f2 = add i32 %s, 2
  %g8_ex2 = call i32 @pack_ex2(i32 %g8_psl, i32 4)
  call void @avm_v15_enc_set_explicit_refs(i32 %g8_ex2)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %g8_f2, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %g8_pbuf, ptr %s4_buf, i32 528, ptr %s5_buf,
      i32 %q_l4, i32 32, i32 0, i32 2, i32 -2,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s4, ptr %cdf_s5, i32 3, ptr %cdf_tmp)

  ; L5 F[s+1] + F[s+3] (GOP8 parallel!)
  %g8_f1 = add i32 %s, 1
  %g8_f3 = add i32 %s, 3
  %g8_ex1b = call i32 @pack_ex2(i32 %g8_psl, i32 5)
  %g8_ex3 = call i32 @pack_ex2(i32 4, i32 5)
  call void @emit_l5_pair(ptr %in_buf, ptr %rec_all, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz, i32 %q_l5,
      i32 %g8_f1, ptr %g8_pbuf, ptr %s5_buf, i32 %g8_ex1b, i32 5,
      i32 %g8_f3, ptr %s4_buf,  ptr %s5_buf, i32 %g8_ex3,  i32 4,
      ptr %cdf_s5, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
      ptr %epool, ptr %cdf_tmp, ptr %l5_ws)

  ; L4 F[s+6] (show=0, rff=32 -> slot 5, explicit [f_slot(-2), 4(+2)])
  %g8_f6 = add i32 %s, 6
  %g8_ex6 = call i32 @pack_ex2(i32 %g8_fsl, i32 4)
  call void @avm_v15_enc_set_explicit_refs(i32 %g8_ex6)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %g8_f6, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %g8_fbuf, ptr %s4_buf, i32 528, ptr %s5_buf,
      i32 %q_l4, i32 32, i32 0, i32 -2, i32 2,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s4, ptr %cdf_s5, i32 3, ptr %cdf_tmp)

  ; L5 F[s+5] + F[s+7] (GOP8 parallel!)
  %g8_f5 = add i32 %s, 5
  %g8_f7 = add i32 %s, 7
  %g8_ex7 = call i32 @pack_ex2(i32 %g8_fsl, i32 5)
  call void @emit_l5_pair(ptr %in_buf, ptr %rec_all, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz, i32 %q_l5,
      i32 %g8_f5, ptr %s4_buf,  ptr %s5_buf, i32 %g8_ex3, i32 5,
      i32 %g8_f7, ptr %g8_fbuf, ptr %s5_buf, i32 %g8_ex7, i32 %g8_fsl,
      ptr %cdf_s5, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt,
      ptr %epool, ptr %cdf_tmp, ptr %l5_ws)
  %g8_sn = add i32 %s, 8
  %g8_cn = add i32 %c, 1
  br label %tail_pre

tail_pre:
  %ts = phi i32 [ %s, %tail_init ], [ %g8_sn, %gop8_body ]
  %tc = phi i32 [ %c, %tail_init ], [ %g8_cn, %gop8_body ]
  %t_is_c0 = icmp eq i32 %tc, 0
  %t_c_odd_i = and i32 %tc, 1
  %t_c_odd   = icmp ne i32 %t_c_odd_i, 0
  %t_sl_gt0  = select i1 %t_c_odd, i32 1, i32 2
  %t_sl0     = select i1 %t_is_c0, i32 0, i32 %t_sl_gt0
  %t_rf_gt0  = select i1 %t_c_odd, ptr %s1_buf, ptr %s2_buf
  %t_ref0    = select i1 %t_is_c0, ptr %s0_buf, ptr %t_rf_gt0
  %t_cdf_gt0 = select i1 %t_c_odd, ptr %cdf_s1, ptr %cdf_s2
  %t_cin0    = select i1 %t_is_c0, ptr null, ptr %t_cdf_gt0
  %t_upc0    = select i1 %t_is_c0, i32 0, i32 2
  %t_start   = add i32 %ts, 1
  %t_rem     = sub i32 %nf, %t_start
  %t_is3     = icmp eq i32 %t_rem, 3
  br i1 %t_is3, label %tail_b3, label %tail_loop

tail_b3:
  ; 3-frame Mini-GOP B-Pyramid for exact tail (e.g. F57, F58, F59):
  ;   Anchor F[ts+3] (show=0, rff=16 -> slot 4, q=q_l2, 2-ref [t_sl0(+3), prev_L1(+11)])
  ;   Mid B  F[ts+2] (show=0, rff=32 -> slot 5, q=q_l4, comp [t_sl0(+2), 4(-1)])
  ;   Leaf B F[ts+1] (show=1, rff=0,            q=q_l5, comp [t_sl0(+1), 5(-1)])
  ;   SEF(5) -> F[ts+2], SEF(4) -> F[ts+3]
  %tb3_f3   = add i32 %ts, 3
  %tb3_f2   = add i32 %ts, 2
  %tb3_f1   = add i32 %ts, 1
  %tb3_c1   = icmp eq i32 %tc, 1
  %tb3_p2sl = select i1 %t_c_odd, i32 2, i32 1
  %tb3_s1   = select i1 %tb3_c1, i32 0, i32 %tb3_p2sl
  %tb3_p2bf = select i1 %t_c_odd, ptr %s2_buf, ptr %s1_buf
  %tb3_b1   = select i1 %tb3_c1, ptr %s0_buf, ptr %tb3_p2bf
  %tb3_ex0  = call i32 @pack_ex1(i32 0)
  %tb3_ex1  = call i32 @pack_ex2(i32 %t_sl0, i32 %tb3_s1)
  %tb3_ex3  = select i1 %t_is_c0, i32 %tb3_ex0, i32 %tb3_ex1
  %tb3_r1   = select i1 %t_is_c0, ptr null, ptr %tb3_b1
  %tb3_d1   = select i1 %t_is_c0, i32 0, i32 11
  %tb3_nr   = select i1 %t_is_c0, i32 256, i32 512
  call void @avm_v15_enc_set_explicit_refs(i32 %tb3_ex3)
  call void @avm_v15_enc_set_opfl(i32 0)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %tb3_f3, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %t_ref0, ptr %tb3_r1, i32 %tb3_nr, ptr %s4_buf,
      i32 %q_l2, i32 16, i32 0, i32 3, i32 %tb3_d1,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %t_cin0, ptr %cdf_s4, i32 %t_upc0, ptr %cdf_tmp)
  call void @avm_v15_enc_set_opfl(i32 2)

  %tb3_ex2 = call i32 @pack_ex2(i32 %t_sl0, i32 4)
  call void @avm_v15_enc_set_explicit_refs(i32 %tb3_ex2)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %tb3_f2, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %t_ref0, ptr %s4_buf, i32 528, ptr %s5_buf,
      i32 %q_l4, i32 32, i32 0, i32 2, i32 -1,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s4, ptr %cdf_s5, i32 3, ptr %cdf_tmp)

  %tb3_ex1b = call i32 @pack_ex2(i32 %t_sl0, i32 5)
  call void @avm_v15_enc_set_explicit_refs(i32 %tb3_ex1b)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %tb3_f1, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %t_ref0, ptr %s5_buf, i32 528, ptr null,
      i32 %q_l5, i32 0, i32 1, i32 1, i32 -1,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %cdf_s5, ptr null, i32 3, ptr %cdf_tmp)
  call void @emit_sef_pkt(i32 5, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt)
  call void @emit_sef_pkt(i32 4, ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt)
  br label %enc_done

tail_loop:
  %tf    = phi i32 [ %t_start, %tail_pre ], [ %tf_n, %tail_body ]
  %tsl   = phi i32 [ %t_sl0, %tail_pre ],   [ %t_dst_sl, %tail_body ]
  %tref  = phi ptr [ %t_ref0, %tail_pre ],  [ %t_dst_bf, %tail_body ]
  %tcin  = phi ptr [ %t_cin0, %tail_pre ],  [ %t_dst_cf, %tail_body ]
  %tupc  = phi i32 [ %t_upc0, %tail_pre ],  [ 2, %tail_body ]
  %t_pp  = phi i32 [ 0, %tail_pre ],        [ %t_pp_n, %tail_body ]
  %t_ok  = icmp slt i32 %tf, %nf
  br i1 %t_ok, label %tail_body, label %enc_done

tail_body:
  %t_p1     = icmp ne i32 %t_pp, 0
  %t_dst_sl = select i1 %t_p1, i32 5, i32 4
  %t_dst_rf = select i1 %t_p1, i32 32, i32 16
  %t_dst_bf = select i1 %t_p1, ptr %s5_buf, ptr %s4_buf
  %t_dst_cf = select i1 %t_p1, ptr %cdf_s5, ptr %cdf_s4
  %t_ex     = call i32 @pack_ex1(i32 %tsl)
  call void @avm_v15_enc_set_explicit_refs(i32 %t_ex)
  call void @emit_inter_frame(ptr %in_buf, ptr %rec_all, i32 %tf, i32 %w, i32 %h, i64 %y_sz, i64 %uv_sz, i64 %f_sz,
      ptr %tref, ptr null, i32 256, ptr %t_dst_bf,
      i32 %q_l3, i32 %t_dst_rf, i32 1, i32 1, i32 0,
      ptr %obu_all, i64 %obu_cap_tot, ptr %p_ob, ptr %obu_offs, ptr %obu_lens, ptr %p_npkt, ptr %epool,
      ptr %tcin, ptr %t_dst_cf, i32 %tupc, ptr %cdf_tmp)
  %tf_n   = add i32 %tf, 1
  %t_pp_n = xor i32 %t_pp, 1
  br label %tail_loop

enc_done:
  call void @avm_v15_enc_set_explicit_refs(i32 0)
  %ob_tot  = load i64, ptr %p_ob, align 8
  %tot_pkt = load i32, ptr %p_npkt, align 4
  %t_enc1 = call double @now_sec()
  call void @avm_mt_pool_destroy(ptr %epool)
  %dt_enc = fsub double %t_enc1, %t_enc0
  %nf_d   = sitofp i32 %nf to double
  %enc_fps = fdiv double %nf_d, %dt_enc

  %fo = call ptr @fopen(ptr %obu_path, ptr @.str_wb)
  %_wo = call i64 @fwrite(ptr %obu_all, i64 1, i64 %ob_tot, ptr %fo)
  %_co = call i32 @fclose(ptr %fo)

  ; 2. DECODE PASS (timed)
  %ictx = call ptr @malloc(i64 1048576)
  %core = call ptr @malloc(i64 40960)
  %wp7  = add i32 %w, 7
  %mic0 = lshr i32 %wp7, 3
  %mic  = shl i32 %mic0, 1
  %hp7  = add i32 %h, 7
  %mir0 = lshr i32 %hp7, 3
  %mir  = shl i32 %mir0, 1
  %micnt = mul i32 %mir, %mic
  %misz0 = zext i32 %micnt to i64
  %misz  = shl i64 %misz0, 4
  %mig   = call ptr @malloc(i64 %misz)
  %dpb_f = mul i64 %f_sz_pad, 14
  %dpb   = call ptr @malloc(i64 %dpb_f)
  call void @llvm.memset.p0.i64(ptr align 1 %mig, i8 0, i64 %misz, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %dpb, i8 0, i64 %dpb_f, i1 false)
  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mig, ptr %dpb, i64 %y_sz_pad, i64 %uv_sz_pad)
  %dtmv_b = call ptr @malloc(i64 4718592)
  call void @avm_v15_dec_set_tmv_buf(ptr %ictx, ptr %dtmv_b, i64 524288)
  %dpool = call ptr @avm_mt_pool_create(i32 8)
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %dpool)

  %dec_all = call ptr @malloc(i64 %in_tot)
  %dec_tmp = call ptr @malloc(i64 %f_sz_pad)
  call void @llvm.memset.p0.i64(ptr align 1 %dec_tmp, i8 0, i64 %f_sz_pad, i1 false)
  %dec_ty  = getelementptr inbounds i8, ptr %dec_tmp, i64 0
  %dec_tu  = getelementptr inbounds i8, ptr %dec_ty, i64 %y_sz_pad
  %dec_tv  = getelementptr inbounds i8, ptr %dec_tu, i64 %uv_sz_pad
  %dw_p = alloca i32, align 4
  %dh_p = alloca i32, align 4

  %t_dec0 = call double @now_sec()
  br label %dec_loop

dec_loop:
  %dp = phi i32 [ 0, %enc_done ], [ %dp_n, %dec_next ]
  %disp_f = phi i32 [ 0, %enc_done ], [ %disp_f_n, %dec_next ]
  %dp_d = icmp sge i32 %dp, %tot_pkt
  br i1 %dp_d, label %dec_done, label %dec_body

dec_body:
  %dp64 = zext i32 %dp to i64
  %p_doff = getelementptr inbounds i64, ptr %obu_offs, i64 %dp64
  %p_dlen = getelementptr inbounds i64, ptr %obu_lens, i64 %dp64
  %doff = load i64, ptr %p_doff, align 8
  %dlen = load i64, ptr %p_dlen, align 8
  %pd_obu = getelementptr inbounds i8, ptr %obu_all, i64 %doff

  %disp_m1 = sub i32 %nf, 1
  %disp_idx = call i32 @llvm.smin.i32(i32 %disp_f, i32 %disp_m1)
  %di64 = zext i32 %disp_idx to i64
  %dout_off = mul i64 %di64, %f_sz
  %dy = getelementptr inbounds i8, ptr %dec_all, i64 %dout_off
  %du = getelementptr inbounds i8, ptr %dy, i64 %y_sz
  %dv = getelementptr inbounds i8, ptr %du, i64 %uv_sz
  %drc = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %pd_obu, i64 %dlen, ptr %dec_ty, ptr %dec_tu, ptr %dec_tv, i32 %w, i32 %uv_w, ptr %dw_p, ptr %dh_p)
  %dok0 = icmp eq i32 %drc, 0
  %dok1 = icmp eq i32 %drc, 1
  %dok  = or i1 %dok0, %dok1
  br i1 %dok, label %dec_copy_chk, label %dec_err

dec_copy_chk:
  br i1 %dok0, label %dec_copy, label %dec_next

dec_copy:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dy, ptr align 1 %dec_ty, i64 %y_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %du, ptr align 1 %dec_tu, i64 %uv_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dv, ptr align 1 %dec_tv, i64 %uv_sz, i1 false)
  br label %dec_next

dec_err:
  %_pe = call i32 (ptr, ...) @printf(ptr @.str_err, i32 %drc, i32 %dp)
  ret i32 2

dec_next:
  %inc_disp = zext i1 %dok0 to i32
  %disp_f_n = add i32 %disp_f, %inc_disp
  %dp_n = add i32 %dp, 1
  br label %dec_loop

dec_done:
  %t_dec1 = call double @now_sec()
  %dt_dec = fsub double %t_dec1, %t_dec0
  %dec_fps = fdiv double %nf_d, %dt_dec
  call void @avm_mt_pool_destroy(ptr %dpool)

  %fd = call ptr @fopen(ptr %dec_path, ptr @.str_wb)
  %_wd = call i64 @fwrite(ptr %dec_all, i64 1, i64 %in_tot, ptr %fd)
  %_cd = call i32 @fclose(ptr %fd)

  %diffs = call i64 @count_diffs(ptr %rec_all, ptr %dec_all, i64 %in_tot)
  %_pr = call i32 (ptr, ...) @printf(ptr @.str_res, i32 %w, i32 %h, i32 %nf, i32 %qp, i64 %ob_tot, double %enc_fps, double %dec_fps, i64 %diffs)
  %gs_env = call ptr @getenv(ptr @.env_gpu_stats)
  %gs_has = icmp ne ptr %gs_env, null
  br i1 %gs_has, label %chk_gs_1, label %after_gs
chk_gs_1:
  %gs_c0 = load i8, ptr %gs_env, align 1
  %gs_is1 = icmp eq i8 %gs_c0, 49
  br i1 %gs_is1, label %pr_gs, label %after_gs
pr_gs:
  %ndisp = call i64 @ironav2_metal_get_dispatches()
  %_pgs = call i32 (ptr, ...) @printf(ptr @.str_gpu_stats, i64 %ndisp)
  br label %after_gs
after_gs:

  call void @free(ptr %in_buf)
  call void @free(ptr %rec_all)
  call void @free(ptr %s0_buf)
  call void @free(ptr %s1_buf)
  call void @free(ptr %s2_buf)
  call void @free(ptr %s3_buf)
  call void @free(ptr %s4_buf)
  call void @free(ptr %obu_all)
  call void @free(ptr %obu_offs)
  call void @free(ptr %obu_lens)
  call void @free(ptr %ictx)
  call void @free(ptr %core)
  call void @free(ptr %mig)
  call void @free(ptr %dpb)
  call void @free(ptr %dec_tmp)
  call void @free(ptr %dec_all)
  call void @free(ptr %l5_obu_b)
  call void @free(ptr %l5_fctx_b)
  call void @free(ptr %l5_ictx_b)
  call void @free(ptr %l5_tmv_b)
  call void @free(ptr %l5_cdf_b)
  %ok = icmp eq i64 %diffs, 0
  %rc = select i1 %ok, i32 0, i32 3
  ret i32 %rc
}
