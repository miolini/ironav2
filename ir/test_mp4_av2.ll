; IronAV2 — Pure LLVM 23 IR Unit Test for ISOBMFF MP4 (av02 + av2C) Muxer & Demuxer
%Mp4Av2Info = type { i32, i32, i32, i32, i64, i64, i32, i32 }

declare i64 @av2_mp4_mux(ptr, ptr, i32, i32, i32, i32, ptr, i32, ptr, i64)
declare i32 @av2_mp4_demux(ptr, i64, ptr)
declare i32 @av2_mp4_get_samples(ptr, ptr, ptr, ptr, i32)
declare i32 @printf(ptr, ...)

@.s0 = private unnamed_addr constant [6 x i8] c"\12\00\0A\02\AA\BB"
@.s1 = private unnamed_addr constant [4 x i8] c"\12\00\32\CC"
@.sh = private unnamed_addr constant [4 x i8] c"\0A\02\AA\BB"
@.ok = private unnamed_addr constant [76 x i8] c"[PASS] test_mp4_av2: ISOBMFF av02+av2C MP4 (%llu B, %dx%d @ %dfps, %d smp)\0A\00"
@.fail = private unnamed_addr constant [31 x i8] c"[FAIL] test_mp4_av2 mismatch!\0A\00"

define i32 @main() {
entry:
  %ptrs = alloca [2 x ptr], align 8
  %szs = alloca [2 x i32], align 4
  %mp4 = alloca [4096 x i8], align 8
  %info = alloca %Mp4Av2Info, align 8
  %offs = alloca [2 x i64], align 8
  %dszs = alloca [2 x i32], align 4

  %p0 = getelementptr inbounds [2 x ptr], ptr %ptrs, i32 0, i32 0
  %p1 = getelementptr inbounds [2 x ptr], ptr %ptrs, i32 0, i32 1
  store ptr @.s0, ptr %p0, align 8
  store ptr @.s1, ptr %p1, align 8

  %s0 = getelementptr inbounds [2 x i32], ptr %szs, i32 0, i32 0
  %s1 = getelementptr inbounds [2 x i32], ptr %szs, i32 0, i32 1
  store i32 6, ptr %s0, align 4
  store i32 4, ptr %s1, align 4

  %nb = call i64 @av2_mp4_mux(ptr %ptrs, ptr %szs, i32 2, i32 1920, i32 1080, i32 60, ptr @.sh, i32 4, ptr %mp4, i64 4096)
  %rc = call i32 @av2_mp4_demux(ptr %mp4, i64 %nb, ptr %info)
  %ns = call i32 @av2_mp4_get_samples(ptr %mp4, ptr %info, ptr %offs, ptr %dszs, i32 2)

  %pw = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 0
  %ph = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 1
  %pf = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 2
  %w = load i32, ptr %pw, align 4
  %h = load i32, ptr %ph, align 4
  %f = load i32, ptr %pf, align 4

  %o0 = load i64, ptr %offs, align 8
  %d0 = load i32, ptr %dszs, align 4
  %pb0 = getelementptr inbounds i8, ptr %mp4, i64 %o0
  %b0 = load i8, ptr %pb0, align 1

  %c0 = icmp eq i32 %rc, 0
  %c1 = icmp eq i32 %w, 1920
  %c2 = icmp eq i32 %h, 1080
  %c3 = icmp eq i32 %f, 60
  %c4 = icmp eq i32 %ns, 2
  %c5 = icmp eq i32 %d0, 6
  %c6 = icmp eq i8 %b0, 18
  %a1 = and i1 %c0, %c1
  %a2 = and i1 %c2, %c3
  %a3 = and i1 %c4, %c5
  %a4 = and i1 %a1, %a2
  %a5 = and i1 %a3, %c6
  %all = and i1 %a4, %a5
  br i1 %all, label %pass, label %fail

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @.ok, i64 %nb, i32 %w, i32 %h, i32 %f, i32 %ns)
  ret i32 0
fail:
  %_f = call i32 (ptr, ...) @printf(ptr @.fail)
  ret i32 1
}
