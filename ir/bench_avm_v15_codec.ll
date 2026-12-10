; IronAV2 — Pure LLVM 23 IR Spec-Compliant AVM v15.0.0 (AV2) YUV420 Encoder & Decoder CLI
; Usage: bench_avm_v15_codec <in.yuv> <w> <h> <nframes> <qp> <out.obu> <dec.yuv> [keyint]
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++ codec logic).

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @atoi(ptr)
declare i32 @printf(ptr, ...)
declare i32 @clock_gettime(i32, ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

declare i64 @avm_v15_encode_keyframe_obu(ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, ptr, i64)
declare i64 @avm_v15_encode_pframe_obu_2ref(ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, ptr, ptr, ptr, i32, i32, i32, i32, i32, ptr, i64, ptr, i32, ptr, i32, i32, i32)

define internal i32 @av2_ref_score(i32 %tdist, i32 %qidx) {
entry:
  %c6 = icmp slt i32 %tdist, 6
  %m6 = select i1 %c6, i32 %tdist, i32 6
  %s1 = ashr i32 128, %m6
  %s2 = sub i32 128, %s1
  %ex0 = sub i32 %tdist, 6
  %ex_pos = icmp sgt i32 %ex0, 0
  %ex = select i1 %ex_pos, i32 %ex0, i32 0
  %s3 = add i32 %s2, %ex
  %tot = add i32 %s3, %qidx
  ret i32 %tot
}
declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare void @avm_v15_dec_set_mt_pool(ptr, ptr)
declare ptr @avm_mt_pool_create(i32)
declare void @avm_mt_pool_destroy(ptr)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)

@.str_rb  = private unnamed_addr constant [3 x i8] c"rb\00"
@.str_wb  = private unnamed_addr constant [3 x i8] c"wb\00"
@.str_use = private unnamed_addr constant [80 x i8] c"Usage: bench_avm_v15_codec <in.yuv> <w> <h> <nframes> <qp> <out.obu> <dec.yuv>\0A\00"
@.str_res = private unnamed_addr constant [98 x i8] c"IronAV2 AVM-v15 (%dx%d, %df, q=%d): %lld bytes | Enc=%.1f fps | Dec=%.1f fps | BitExactDiff=%lld\0A\00"
@.str_err = private unnamed_addr constant [29 x i8] c"ERROR: decode rc=%d at f=%d\0A\00"

define internal double @now_sec() {
entry:
  %ts = alloca [2 x i64], align 8
  ; CLOCK_MONOTONIC = 6 on macOS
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

  %has_ki = icmp sge i32 %argc, 9
  br i1 %has_ki, label %rd_ki, label %def_ki
rd_ki:
  %p8 = getelementptr inbounds ptr, ptr %argv, i64 8
  %ki_str = load ptr, ptr %p8, align 8
  %ki_v = call i32 @atoi(ptr %ki_str)
  br label %setup
def_ki:
  br label %setup

setup:
  %keyint = phi i32 [ %ki_v, %rd_ki ], [ 60, %def_ki ]
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %uv_w = lshr i32 %w, 1
  %uv_h = lshr i32 %h, 1
  %uvw64 = sext i32 %uv_w to i64
  %uvh64 = sext i32 %uv_h to i64
  %y_sz  = mul i64 %w64, %h64
  %uv_sz = mul i64 %uvw64, %uvh64
  %f_sz0 = add i64 %y_sz, %uv_sz
  %f_sz  = add i64 %f_sz0, %uv_sz

  ; Preload all input frames into memory so I/O doesn't distort encode FPS
  %nf64 = sext i32 %nf to i64
  %in_tot = mul i64 %f_sz, %nf64
  %in_buf = call ptr @malloc(i64 %in_tot)
  %fi = call ptr @fopen(ptr %in_path, ptr @.str_rb)
  %_rd = call i64 @fread(ptr %in_buf, i64 1, i64 %in_tot, ptr %fi)
  %_ci = call i32 @fclose(ptr %fi)

  ; Allocate encoder working buffers + OBU ring (max 2MB/frame)
  %ref_y = call ptr @malloc(i64 %y_sz)
  %ref_u = call ptr @malloc(i64 %uv_sz)
  %ref_v = call ptr @malloc(i64 %uv_sz)
  %gld_y = call ptr @malloc(i64 %y_sz)
  %gld_u = call ptr @malloc(i64 %uv_sz)
  %gld_v = call ptr @malloc(i64 %uv_sz)
  %rec_y = call ptr @malloc(i64 %y_sz)
  %rec_u = call ptr @malloc(i64 %uv_sz)
  %rec_v = call ptr @malloc(i64 %uv_sz)
  %rec_all = call ptr @malloc(i64 %in_tot)
  %obu_cap_tot = mul i64 %nf64, 2097152
  %obu_all = call ptr @malloc(i64 %obu_cap_tot)
  %obu_offs = call ptr @malloc(i64 8192)
  %obu_lens = call ptr @malloc(i64 8192)
  %cdf_snap = call ptr @malloc(i64 20480)
  %epool = call ptr @avm_mt_pool_create(i32 8)

  ; 1. ENCODE PASS (timed)
  %t_enc0 = call double @now_sec()
  br label %enc_loop

enc_loop:
  %ef = phi i32 [ 0, %setup ], [ %ef_n, %enc_next ]
  %ob_cur = phi i64 [ 0, %setup ], [ %ob_next, %enc_next ]
  %has_pcdf = phi i32 [ 0, %setup ], [ %has_pcdf_n, %enc_next ]
  %has_gld  = phi i32 [ 0, %setup ], [ %has_gld_n, %enc_next ]
  %gld_q    = phi i32 [ 0, %setup ], [ %gld_q_n, %enc_next ]
  %last_oh  = phi i32 [ 0, %setup ], [ %last_oh_n, %enc_next ]
  %last_q   = phi i32 [ 0, %setup ], [ %last_q_n, %enc_next ]
  %ef_d = icmp sge i32 %ef, %nf
  br i1 %ef_d, label %enc_done, label %enc_body

enc_body:
  %ef64 = zext i32 %ef to i64
  %in_off = mul i64 %ef64, %f_sz
  %sy = getelementptr inbounds i8, ptr %in_buf, i64 %in_off
  %su = getelementptr inbounds i8, ptr %sy, i64 %y_sz
  %sv = getelementptr inbounds i8, ptr %su, i64 %uv_sz
  %po = getelementptr inbounds i8, ptr %obu_all, i64 %ob_cur
  %rem_cap = sub i64 %obu_cap_tot, %ob_cur

  %rem_ki = srem i32 %ef, %keyint
  %is_kf = icmp eq i32 %rem_ki, 0
  br i1 %is_kf, label %do_kf, label %do_pf

do_kf:
  ; Crisp keyframe boost: qp - 55 (clamped >= 16) -> preserved in DPB Slot 0 as permanent GOLDEN!
  %q_kf0 = sub i32 %qp, 55
  %q_kf_lo = icmp slt i32 %q_kf0, 16
  %q_kf = select i1 %q_kf_lo, i32 16, i32 %q_kf0
  %nk = call i64 @avm_v15_encode_keyframe_obu(ptr %sy, ptr %su, ptr %sv, ptr %rec_y, ptr %rec_u, ptr %rec_v, i32 %w, i32 %h, i32 %q_kf, ptr %po, i64 %rem_cap)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gld_y, ptr align 1 %rec_y, i64 %y_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gld_u, ptr align 1 %rec_u, i64 %uv_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gld_v, ptr align 1 %rec_v, i64 %uv_sz, i1 false)
  br label %enc_store

do_pf:
  %oh = and i32 %rem_ki, 255
  ; 16-frame hierarchical QP pyramid with 2-Ref (LAST in slots 1..7 + GOLDEN KF in slot 0!):
  ;   L0 anchor (rem_ki % 16 == 0): qp - 14, rff = 254 (0xFE -> preserves GOLDEN slot 0!)
  ;   L1 anchor (rem_ki % 4  == 0 or rem_ki == 1): qp - 2, rff = 254
  ;   L2 non-ref (other frames):    qp + 8, rff = 0
  %m16 = and i32 %rem_ki, 15
  %m4  = and i32 %rem_ki, 3
  %is_f1 = icmp eq i32 %rem_ki, 1
  %is_l0 = icmp eq i32 %m16, 0
  %is_l2_0 = icmp ne i32 %m4, 0
  %not_f1 = xor i1 %is_f1, true
  %is_l2 = and i1 %is_l2_0, %not_f1
  %qp_l0 = sub i32 %qp, 14
  %qp_l1 = sub i32 %qp, 2
  %qp_l2 = add i32 %qp, 8
  %qp_p0 = select i1 %is_l2, i32 %qp_l2, i32 %qp_l1
  %qp_p1 = select i1 %is_l0, i32 %qp_l0, i32 %qp_p0
  %qp_lo = icmp slt i32 %qp_p1, 16
  %qp_hi = icmp sgt i32 %qp_p1, 250
  %qp_c0 = select i1 %qp_lo, i32 16, i32 %qp_p1
  %qp_pf = select i1 %qp_hi, i32 250, i32 %qp_c0
  %rff_pf = select i1 %is_l2, i32 0, i32 255
  %np = call i64 @avm_v15_encode_pframe_obu_2ref(ptr %sy, ptr %su, ptr %sv, ptr %ref_y, ptr %ref_u, ptr %ref_v, ptr null, ptr null, ptr null, i32 0, ptr %rec_y, ptr %rec_u, ptr %rec_v, i32 %w, i32 %h, i32 %qp_pf, i32 %oh, i32 %rff_pf, ptr %po, i64 %rem_cap, ptr %cdf_snap, i32 %has_pcdf, ptr %epool, i32 1, i32 1, i32 0)
  %pcdf_after_p = select i1 %is_l2, i32 %has_pcdf, i32 1
  %gld_after_p  = select i1 %is_l2, i32 %has_gld,  i32 1
  %loh_after_p  = select i1 %is_l2, i32 %last_oh,  i32 %oh
  %lq_after_p   = select i1 %is_l2, i32 %last_q,   i32 %qp_pf
  br label %enc_store

enc_store:
  %nb = phi i64 [ %nk, %do_kf ], [ %np, %do_pf ]
  %is_nonref = phi i1 [ false, %do_kf ], [ %is_l2, %do_pf ]
  %has_pcdf_n = phi i32 [ 0, %do_kf ], [ %pcdf_after_p, %do_pf ]
  %has_gld_n  = phi i32 [ 0, %do_kf ], [ %gld_after_p,  %do_pf ]
  %gld_q_n    = phi i32 [ %q_kf, %do_kf ], [ %gld_q, %do_pf ]
  %last_oh_n  = phi i32 [ 0, %do_kf ], [ %loh_after_p, %do_pf ]
  %last_q_n   = phi i32 [ %q_kf, %do_kf ], [ %lq_after_p, %do_pf ]
  %p_off = getelementptr inbounds i64, ptr %obu_offs, i64 %ef64
  %p_len = getelementptr inbounds i64, ptr %obu_lens, i64 %ef64
  store i64 %ob_cur, ptr %p_off, align 8
  store i64 %nb, ptr %p_len, align 8
  ; Save recon for bit-exact check
  %ry_all = getelementptr inbounds i8, ptr %rec_all, i64 %in_off
  %ru_all = getelementptr inbounds i8, ptr %ry_all, i64 %y_sz
  %rv_all = getelementptr inbounds i8, ptr %ru_all, i64 %uv_sz
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ry_all, ptr align 1 %rec_y, i64 %y_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ru_all, ptr align 1 %rec_u, i64 %uv_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %rv_all, ptr align 1 %rec_v, i64 %uv_sz, i1 false)
  ; Only update ref_y/u/v when rff != 0 (i.e. !is_nonref)!
  %need_cp = xor i1 %is_nonref, true
  br i1 %need_cp, label %cp_ref, label %enc_next

cp_ref:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_y, ptr align 1 %rec_y, i64 %y_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_u, ptr align 1 %rec_u, i64 %uv_sz, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_v, ptr align 1 %rec_v, i64 %uv_sz, i1 false)
  br label %enc_next

enc_next:
  %ob_next = add i64 %ob_cur, %nb
  %ef_n = add i32 %ef, 1
  br label %enc_loop

enc_done:
  %t_enc1 = call double @now_sec()
  call void @avm_mt_pool_destroy(ptr %epool)
  %dt_enc = fsub double %t_enc1, %t_enc0
  %nf_d   = sitofp i32 %nf to double
  %enc_fps = fdiv double %nf_d, %dt_enc

  ; Write combined .obu file
  %fo = call ptr @fopen(ptr %obu_path, ptr @.str_wb)
  %_wo = call i64 @fwrite(ptr %obu_all, i64 1, i64 %ob_cur, ptr %fo)
  %_co = call i32 @fclose(ptr %fo)

  ; 2. DECODE PASS (timed)
  %ictx = call ptr @malloc(i64 163840)
  %core = call ptr @malloc(i64 36864)
  %wp3  = add i32 %w, 3
  %mic  = ashr i32 %wp3, 2
  %hp3  = add i32 %h, 3
  %mir  = ashr i32 %hp3, 2
  %micnt = mul i32 %mir, %mic
  %misz0 = zext i32 %micnt to i64
  %misz  = shl i64 %misz0, 4
  %mig   = call ptr @malloc(i64 %misz)
  %dpb_f = mul i64 %f_sz, 14
  %dpb   = call ptr @malloc(i64 %dpb_f)
  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mig, ptr %dpb, i64 %y_sz, i64 %uv_sz)
  %dpool = call ptr @avm_mt_pool_create(i32 8)
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %dpool)

  %dec_all = call ptr @malloc(i64 %in_tot)
  %dw_p = alloca i32, align 4
  %dh_p = alloca i32, align 4

  %t_dec0 = call double @now_sec()
  br label %dec_loop

dec_loop:
  %df = phi i32 [ 0, %enc_done ], [ %df_n, %dec_next ]
  %df_d = icmp sge i32 %df, %nf
  br i1 %df_d, label %dec_done, label %dec_body

dec_body:
  %df64 = zext i32 %df to i64
  %p_doff = getelementptr inbounds i64, ptr %obu_offs, i64 %df64
  %p_dlen = getelementptr inbounds i64, ptr %obu_lens, i64 %df64
  %doff = load i64, ptr %p_doff, align 8
  %dlen = load i64, ptr %p_dlen, align 8
  %pd_obu = getelementptr inbounds i8, ptr %obu_all, i64 %doff

  %dout_off = mul i64 %df64, %f_sz
  %dy = getelementptr inbounds i8, ptr %dec_all, i64 %dout_off
  %du = getelementptr inbounds i8, ptr %dy, i64 %y_sz
  %dv = getelementptr inbounds i8, ptr %du, i64 %uv_sz
  %drc = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %pd_obu, i64 %dlen, ptr %dy, ptr %du, ptr %dv, i32 %w, i32 %uv_w, ptr %dw_p, ptr %dh_p)
  %dok = icmp eq i32 %drc, 0
  br i1 %dok, label %dec_next, label %dec_err

dec_err:
  %_pe = call i32 (ptr, ...) @printf(ptr @.str_err, i32 %drc, i32 %df)
  ret i32 2

dec_next:
  %df_n = add i32 %df, 1
  br label %dec_loop

dec_done:
  %t_dec1 = call double @now_sec()
  %dt_dec = fsub double %t_dec1, %t_dec0
  %dec_fps = fdiv double %nf_d, %dt_dec
  call void @avm_mt_pool_destroy(ptr %dpool)

  ; Write decoded YUV
  %fd = call ptr @fopen(ptr %dec_path, ptr @.str_wb)
  %_wd = call i64 @fwrite(ptr %dec_all, i64 1, i64 %in_tot, ptr %fd)
  %_cd = call i32 @fclose(ptr %fd)

  %diffs = call i64 @count_diffs(ptr %rec_all, ptr %dec_all, i64 %in_tot)
  %_pr = call i32 (ptr, ...) @printf(ptr @.str_res, i32 %w, i32 %h, i32 %nf, i32 %qp, i64 %ob_cur, double %enc_fps, double %dec_fps, i64 %diffs)
  %is_z = icmp eq i64 %diffs, 0
  %ret_v = select i1 %is_z, i32 0, i32 3
  ret i32 %ret_v
}
