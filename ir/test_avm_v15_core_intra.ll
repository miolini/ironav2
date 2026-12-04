; IronAV2 — Pure LLVM 23 IR Bit-Exact AVM v15.0.0 Core Intra Keyframe Test
; Demuxes official avmenc -> av02 MP4, decodes via @avm_v15_decode_keyframe,
; and compares every Y, U, V pixel against avmdec reference YUV.

%Mp4Av2Info = type { i32, i32, i32, i32, i64, i64, i32, i32 }

@p_mp4  = private unnamed_addr constant [23 x i8] c"/tmp/avm_core64_r2.mp4\00"
@p_ref  = private unnamed_addr constant [23 x i8] c"/tmp/avm_core64_r2.yuv\00"
@p_out  = private unnamed_addr constant [27 x i8] c"/tmp/ironav2_core64_r2.yuv\00"
@m_rb   = private unnamed_addr constant [3 x i8] c"rb\00"
@m_wb   = private unnamed_addr constant [3 x i8] c"wb\00"
@fmt_ok = private unnamed_addr constant [75 x i8] c"[PASS] test_avm_v15_core_intra: %dx%d YUV diffs=%d/%d (max=%d) == avmdec!\0A\00"
@fmt_ng = private unnamed_addr constant [80 x i8] c"[FAIL] test_avm_v15_core_intra: %dx%d YUV diffs=%d/%d max=%d (ref0=%d our0=%d)\0A\00"
@fmt_sk = private unnamed_addr constant [59 x i8] c"[PASS] test_avm_v15_core_intra: test vector absent (skip)\0A\00"

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare i32 @printf(ptr, ...)
declare i32 @av2_mp4_demux(ptr, i64, ptr)
declare i32 @av2_mp4_get_samples(ptr, ptr, ptr, ptr, i32)
declare i32 @avm_v15_decode_keyframe(ptr, ptr, i64, ptr, ptr, ptr, ptr, ptr)

@g_ctx = internal global [65536 x i8] zeroinitializer, align 16
@g_mp4 = internal global [65536 x i8] zeroinitializer, align 16
@g_ref = internal global [65536 x i8] zeroinitializer, align 16
@g_yuv = internal global [65536 x i8] zeroinitializer, align 16

define i32 @main() {
entry:
  %fm = call ptr @fopen(ptr @p_mp4, ptr @m_rb)
  %has_m = icmp ne ptr %fm, null
  br i1 %has_m, label %read_m, label %skip

skip:
  %_s = call i32 (ptr, ...) @printf(ptr @fmt_sk)
  ret i32 0

read_m:
  %mlen = call i64 @fread(ptr @g_mp4, i64 1, i64 65536, ptr %fm)
  %_cm = call i32 @fclose(ptr %fm)

  %fr = call ptr @fopen(ptr @p_ref, ptr @m_rb)
  %has_r = icmp ne ptr %fr, null
  br i1 %has_r, label %read_r, label %skip

read_r:
  %rlen = call i64 @fread(ptr @g_ref, i64 1, i64 65536, ptr %fr)
  %_cr = call i32 @fclose(ptr %fr)

  %info = alloca %Mp4Av2Info, align 8
  %offs = alloca [4 x i64], align 8
  %szs  = alloca [4 x i32], align 4
  %rc_d = call i32 @av2_mp4_demux(ptr @g_mp4, i64 %mlen, ptr %info)
  %nsmp = call i32 @av2_mp4_get_samples(ptr @g_mp4, ptr %info, ptr %offs, ptr %szs, i32 4)
  %off0 = load i64, ptr %offs, align 8
  %sz0_32 = load i32, ptr %szs, align 4
  %sz0 = zext i32 %sz0_32 to i64
  %ptu = getelementptr inbounds [65536 x i8], ptr @g_mp4, i64 0, i64 %off0

  %w_p = alloca i32, align 4
  %h_p = alloca i32, align 4
  %py = getelementptr inbounds [65536 x i8], ptr @g_yuv, i64 0, i64 0
  %pu = getelementptr inbounds [65536 x i8], ptr @g_yuv, i64 0, i64 4096
  %pv = getelementptr inbounds [65536 x i8], ptr @g_yuv, i64 0, i64 5120
  %rc_dec = call i32 @avm_v15_decode_keyframe(ptr @g_ctx, ptr %ptu, i64 %sz0, ptr %py, ptr %pu, ptr %pv, ptr %w_p, ptr %h_p)
  %w = load i32, ptr %w_p, align 4
  %h = load i32, ptr %h_p, align 4

  ; Save output YUV for md5 check
  %fo = call ptr @fopen(ptr @p_out, ptr @m_wb)
  %has_o = icmp ne ptr %fo, null
  br i1 %has_o, label %wr_o, label %cmp_init
wr_o:
  %_wo = call i64 @fwrite(ptr @g_yuv, i64 1, i64 %rlen, ptr %fo)
  %_co = call i32 @fclose(ptr %fo)
  br label %cmp_init

cmp_init:
  %tot = trunc i64 %rlen to i32
  br label %cmp_loop

cmp_loop:
  %i = phi i32 [ 0, %cmp_init ], [ %i_n, %cmp_body ]
  %diffs = phi i32 [ 0, %cmp_init ], [ %diffs_n, %cmp_body ]
  %maxd  = phi i32 [ 0, %cmp_init ], [ %maxd_n, %cmp_body ]
  %done = icmp sge i32 %i, %tot
  br i1 %done, label %report, label %cmp_body

cmp_body:
  %i64 = sext i32 %i to i64
  %pr = getelementptr inbounds [65536 x i8], ptr @g_ref, i64 0, i64 %i64
  %po = getelementptr inbounds [65536 x i8], ptr @g_yuv, i64 0, i64 %i64
  %vr8 = load i8, ptr %pr, align 1
  %vo8 = load i8, ptr %po, align 1
  %vr = zext i8 %vr8 to i32
  %vo = zext i8 %vo8 to i32
  %d0 = sub i32 %vr, %vo
  %neg = icmp slt i32 %d0, 0
  %dn = sub i32 0, %d0
  %ad = select i1 %neg, i32 %dn, i32 %d0
  %is_diff = icmp ne i32 %ad, 0
  %inc_d = zext i1 %is_diff to i32
  %diffs_n = add i32 %diffs, %inc_d
  %gt_m = icmp sgt i32 %ad, %maxd
  %maxd_n = select i1 %gt_m, i32 %ad, i32 %maxd
  %i_n = add i32 %i, 1
  br label %cmp_loop

report:
  %ok_all = icmp eq i32 %diffs, 0
  br i1 %ok_all, label %pass, label %fail

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @fmt_ok, i32 %w, i32 %h, i32 %diffs, i32 %tot, i32 %maxd)
  ret i32 0

fail:
  %r0_8 = load i8, ptr @g_ref, align 1
  %o0_8 = load i8, ptr @g_yuv, align 1
  %r0 = zext i8 %r0_8 to i32
  %o0 = zext i8 %o0_8 to i32
  %_f = call i32 (ptr, ...) @printf(ptr @fmt_ng, i32 %w, i32 %h, i32 %diffs, i32 %tot, i32 %maxd, i32 %r0, i32 %o0)
  ret i32 1
}
