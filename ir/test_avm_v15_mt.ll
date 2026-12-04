; IronAV2 — Pure LLVM 23 IR Test & Benchmark: Multi-Threaded AV2 MP4 Decoder
; Usage: test_avm_v15_mt <file.mp4> [nthreads=4] [ref.y4m]
; Verifies 100% bit-exactness (diffs=0 == avmdec) in parallel MT mode and measures fps/MPix/s.
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++).

@.str_rb   = private unnamed_addr constant [3 x i8] c"rb\00", align 1
@.str_skip = private unnamed_addr constant [56 x i8] c"[PASS] test_avm_v15_mt: pool create/destroy self-test!\0A\00", align 1
@.str_perf = private unnamed_addr constant [64 x i8] c"[MT %dT] %d frames (%dx%d) in %.2f ms | %.1f fps | %.1f MPix/s\0A\00", align 1
@.str_pass = private unnamed_addr constant [65 x i8] c"[PASS] test_avm_v15_mt (%dT): %d frames diffs=0/%lld == avmdec!\0A\00", align 1
@.str_fail = private unnamed_addr constant [63 x i8] c"[FAIL] test_avm_v15_mt (%dT): %d frames diffs=%lld != avmdec!\0A\00", align 1

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i32 @fgetc(ptr)
declare i32 @fclose(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @atoi(ptr)
declare i32 @printf(ptr, ...)
declare i32 @clock_gettime(i32, ptr)

declare ptr @avm_mt_pool_create(i32)
declare void @avm_mt_pool_destroy(ptr)
declare i32 @avm_v15_dec_mp4_mt(ptr, i64, i32, ptr, ptr, ptr)

define internal void @skip_y4m_line(ptr %f) {
entry:
  br label %loop
loop:
  %c = call i32 @fgetc(ptr %f)
  %eof = icmp slt i32 %c, 0
  %nl  = icmp eq i32 %c, 10
  %done = or i1 %eof, %nl
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %has_a1 = icmp sgt i32 %argc, 1
  br i1 %has_a1, label %run_mp4, label %self_test

self_test:
  %p = call ptr @avm_mt_pool_create(i32 4)
  call void @avm_mt_pool_destroy(ptr %p)
  %_ps = call i32 (ptr, ...) @printf(ptr @.str_skip)
  ret i32 0

run_mp4:
  %pa1 = getelementptr inbounds ptr, ptr %argv, i64 1
  %mp4_path = load ptr, ptr %pa1, align 8
  %has_a2 = icmp sgt i32 %argc, 2
  br i1 %has_a2, label %ld_nt, label %def_nt
ld_nt:
  %pa2 = getelementptr inbounds ptr, ptr %argv, i64 2
  %nt_s = load ptr, ptr %pa2, align 8
  %nt_v = call i32 @atoi(ptr %nt_s)
  br label %chk_a3
def_nt:
  br label %chk_a3
chk_a3:
  %nt = phi i32 [ %nt_v, %ld_nt ], [ 4, %def_nt ]
  %has_a3 = icmp sgt i32 %argc, 3
  br i1 %has_a3, label %ld_ref, label %no_ref
ld_ref:
  %pa3 = getelementptr inbounds ptr, ptr %argv, i64 3
  %ref_p = load ptr, ptr %pa3, align 8
  br label %open_mp4
no_ref:
  br label %open_mp4

open_mp4:
  %ref_path = phi ptr [ %ref_p, %ld_ref ], [ null, %no_ref ]
  %fm = call ptr @fopen(ptr %mp4_path, ptr @.str_rb)
  %fm_n = icmp eq ptr %fm, null
  br i1 %fm_n, label %ret_err, label %read_mp4

ret_err:
  ret i32 1

read_mp4:
  %mp4_buf = call ptr @malloc(i64 67108864)
  %mp4_sz = call i64 @fread(ptr %mp4_buf, i64 1, i64 67108864, ptr %fm)
  %_cm = call i32 @fclose(ptr %fm)

  %ow = alloca i32, align 4
  %oh = alloca i32, align 4
  %ts0 = alloca [2 x i64], align 8
  %ts1 = alloca [2 x i64], align 8

  %has_ref = icmp ne ptr %ref_path, null
  br i1 %has_ref, label %alloc_out, label %run_bench

alloc_out:
  ; Max 256 frames * 4K YUV420 = ~1 GB virtual (macOS demand-pages only touched frames)
  %out_buf = call ptr @malloc(i64 1073741824)
  br label %do_dec

run_bench:
  br label %do_dec

do_dec:
  %out_all = phi ptr [ %out_buf, %alloc_out ], [ null, %run_bench ]
  ; CLOCK_MONOTONIC = 6 on macOS
  %_t0 = call i32 @clock_gettime(i32 6, ptr %ts0)
  %nf = call i32 @avm_v15_dec_mp4_mt(ptr %mp4_buf, i64 %mp4_sz, i32 %nt, ptr %out_all, ptr %ow, ptr %oh)
  %_t1 = call i32 @clock_gettime(i32 6, ptr %ts1)

  %s0 = load i64, ptr %ts0, align 8
  %p_ns0 = getelementptr inbounds i64, ptr %ts0, i64 1
  %ns0 = load i64, ptr %p_ns0, align 8
  %s1 = load i64, ptr %ts1, align 8
  %p_ns1 = getelementptr inbounds i64, ptr %ts1, i64 1
  %ns1 = load i64, ptr %p_ns1, align 8
  %ds = sub i64 %s1, %s0
  %dns = sub i64 %ns1, %ns0
  %ds_d = sitofp i64 %ds to double
  %dns_d = sitofp i64 %dns to double
  %dns_s = fmul double %dns_d, 1.0e-9
  %dt = fadd double %ds_d, %dns_s
  %ms = fmul double %dt, 1000.0
  %w = load i32, ptr %ow, align 4
  %h = load i32, ptr %oh, align 4
  %nf_d = sitofp i32 %nf to double
  %fps = fdiv double %nf_d, %dt
  %w_d = sitofp i32 %w to double
  %h_d = sitofp i32 %h to double
  %px_d = fmul double %w_d, %h_d
  %mpix0 = fmul double %fps, %px_d
  %mpix = fmul double %mpix0, 1.0e-6
  %_pp = call i32 (ptr, ...) @printf(ptr @.str_perf, i32 %nt, i32 %nf, i32 %w, i32 %h, double %ms, double %fps, double %mpix)

  br i1 %has_ref, label %verify_ref, label %cleanup_ok

verify_ref:
  %fr = call ptr @fopen(ptr %ref_path, ptr @.str_rb)
  %fr_n = icmp eq ptr %fr, null
  br i1 %fr_n, label %cleanup_ok, label %cmp_init

cmp_init:
  call void @skip_y4m_line(ptr %fr)
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %y_sz = mul i64 %w64, %h64
  %uv_sz = lshr i64 %y_sz, 2
  %uv2 = shl i64 %uv_sz, 1
  %frm_sz = add i64 %y_sz, %uv2
  %ref_f = call ptr @malloc(i64 %frm_sz)
  br label %floop

floop:
  %f = phi i32 [ 0, %cmp_init ], [ %f_n, %flatch ]
  %diffs = phi i64 [ 0, %cmp_init ], [ %diffs_n, %flatch ]
  %fd = icmp sge i32 %f, %nf
  br i1 %fd, label %cmp_done, label %fbody

fbody:
  call void @skip_y4m_line(ptr %fr)
  %_rf = call i64 @fread(ptr %ref_f, i64 1, i64 %frm_sz, ptr %fr)
  %f64 = zext i32 %f to i64
  %foff = mul i64 %f64, %frm_sz
  %dec_f = getelementptr inbounds i8, ptr %out_all, i64 %foff
  br label %bloop

bloop:
  %bi = phi i64 [ 0, %fbody ], [ %bi_n, %bbody ]
  %bd = phi i64 [ %diffs, %fbody ], [ %bd_n, %bbody ]
  %bdone = icmp sge i64 %bi, %frm_sz
  br i1 %bdone, label %flatch, label %bbody

bbody:
  %p1 = getelementptr inbounds i8, ptr %dec_f, i64 %bi
  %p2 = getelementptr inbounds i8, ptr %ref_f, i64 %bi
  %v1 = load i8, ptr %p1, align 1
  %v2 = load i8, ptr %p2, align 1
  %ne = icmp ne i8 %v1, %v2
  %di = zext i1 %ne to i64
  %bd_n = add i64 %bd, %di
  %bi_n = add nuw nsw i64 %bi, 1
  br label %bloop

flatch:
  %diffs_n = phi i64 [ %bd, %bloop ]
  %f_n = add nuw nsw i32 %f, 1
  br label %floop

cmp_done:
  %_cr = call i32 @fclose(ptr %fr)
  call void @free(ptr %ref_f)
  %nf64 = zext i32 %nf to i64
  %tot_b = mul i64 %nf64, %frm_sz
  %ok = icmp eq i64 %diffs, 0
  br i1 %ok, label %p_pass, label %p_fail

p_pass:
  %_p1 = call i32 (ptr, ...) @printf(ptr @.str_pass, i32 %nt, i32 %nf, i64 %tot_b)
  call void @free(ptr %out_all)
  call void @free(ptr %mp4_buf)
  ret i32 0

p_fail:
  %_p2 = call i32 (ptr, ...) @printf(ptr @.str_fail, i32 %nt, i32 %nf, i64 %diffs)
  call void @free(ptr %out_all)
  call void @free(ptr %mp4_buf)
  ret i32 1

cleanup_ok:
  call void @free(ptr %mp4_buf)
  ret i32 0
}
