; IronAV2 — Pure LLVM 23 IR IVF (AVM/AV2) -> ISOBMFF MP4 (av02 + av2C) Muxer CLI
; Usage: ivf_to_mp4_av2 <in.ivf> <out.mp4>
; Reads standard DKIF/AV20 IVF output from official avmenc, extracts the
; OBU_SEQUENCE_HEADER for av2C, and muxes all AV2 temporal units into a
; fast-start ISO/IEC 14496-12 .mp4 (ftyp=av02, moov->stsd->av02->av2C, mdat).
; 100% pure LLVM 23 IR.

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @printf(ptr, ...)

declare i64 @av2_mp4_mux(ptr, ptr, i32, i32, i32, i32, ptr, i32, ptr, i64)

@.str.rb   = private unnamed_addr constant [3 x i8] c"rb\00"
@.str.wb   = private unnamed_addr constant [3 x i8] c"wb\00"
@.str.use  = private unnamed_addr constant [42 x i8] c"Usage: ivf_to_mp4_av2 <in.ivf> <out.mp4>\0A\00"
@.str.err  = private unnamed_addr constant [30 x i8] c"[ERR] Failed to open/mux IVF\0A\00"
@.str.done = private unnamed_addr constant [66 x i8] c"[IronAV2-MP4] Muxed %u AV2 frames (%ux%u @ %ufps) -> %llu B .mp4\0A\00"

define internal i32 @r16le(ptr %p, i64 %off) alwaysinline {
entry:
  %p0 = getelementptr inbounds i8, ptr %p, i64 %off
  %o1 = add i64 %off, 1
  %p1 = getelementptr inbounds i8, ptr %p, i64 %o1
  %b0 = load i8, ptr %p0, align 1
  %b1 = load i8, ptr %p1, align 1
  %z0 = zext i8 %b0 to i32
  %z1 = zext i8 %b1 to i32
  %s1 = shl i32 %z1, 8
  %r = or i32 %z0, %s1
  ret i32 %r
}

define internal i32 @r32le(ptr %p, i64 %off) alwaysinline {
entry:
  %lo = call i32 @r16le(ptr %p, i64 %off)
  %o2 = add i64 %off, 2
  %hi = call i32 @r16le(ptr %p, i64 %o2)
  %hs = shl i32 %hi, 16
  %r = or i32 %lo, %hs
  ret i32 %r
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %ok_a = icmp sge i32 %argc, 3
  br i1 %ok_a, label %open, label %usage
usage:
  %_u = call i32 (ptr, ...) @printf(ptr @.str.use)
  ret i32 1

open:
  %p1 = getelementptr inbounds ptr, ptr %argv, i64 1
  %p2 = getelementptr inbounds ptr, ptr %argv, i64 2
  %in_path = load ptr, ptr %p1, align 8
  %out_path = load ptr, ptr %p2, align 8
  %fin = call ptr @fopen(ptr %in_path, ptr @.str.rb)
  %fout = call ptr @fopen(ptr %out_path, ptr @.str.wb)
  %ok1 = icmp ne ptr %fin, null
  %ok2 = icmp ne ptr %fout, null
  %okf = and i1 %ok1, %ok2
  br i1 %okf, label %read_hdr, label %fail

fail:
  %_e = call i32 (ptr, ...) @printf(ptr @.str.err)
  ret i32 1

read_hdr:
  %ivf_hdr = alloca [32 x i8], align 4
  %rh = call i64 @fread(ptr %ivf_hdr, i64 1, i64 32, ptr %fin)
  %ok_h = icmp eq i64 %rh, 32
  br i1 %ok_h, label %parse_hdr, label %fail

parse_hdr:
  %w = call i32 @r16le(ptr %ivf_hdr, i64 12)
  %h = call i32 @r16le(ptr %ivf_hdr, i64 14)
  %rate = call i32 @r32le(ptr %ivf_hdr, i64 16)
  %scale = call i32 @r32le(ptr %ivf_hdr, i64 20)
  %ok_sc = icmp sgt i32 %scale, 0
  %sc_v = select i1 %ok_sc, i32 %scale, i32 1
  %fps0 = udiv i32 %rate, %sc_v
  %ok_fps = icmp sgt i32 %fps0, 0
  %fps = select i1 %ok_fps, i32 %fps0, i32 30

  ; Support up to 4096 frames
  %ptrs = call ptr @malloc(i64 32768)
  %szs = call ptr @malloc(i64 16384)
  %fhdr = alloca [12 x i8], align 4
  br label %read_loop

read_loop:
  %nf = phi i32 [ 0, %parse_hdr ], [ %nf_n, %read_ok ]
  %tot_pay = phi i64 [ 0, %parse_hdr ], [ %tot_n, %read_ok ]
  %rf = call i64 @fread(ptr %fhdr, i64 1, i64 12, ptr %fin)
  %got_f = icmp eq i64 %rf, 12
  br i1 %got_f, label %read_frame, label %mux_now

read_frame:
  %fsz = call i32 @r32le(ptr %fhdr, i64 0)
  %fsz64 = zext i32 %fsz to i64
  %fbuf = call ptr @malloc(i64 %fsz64)
  %rd = call i64 @fread(ptr %fbuf, i64 1, i64 %fsz64, ptr %fin)
  %ok_d = icmp eq i64 %rd, %fsz64
  br i1 %ok_d, label %read_ok, label %mux_now

read_ok:
  %pp = getelementptr inbounds ptr, ptr %ptrs, i32 %nf
  %ps = getelementptr inbounds i32, ptr %szs, i32 %nf
  store ptr %fbuf, ptr %pp, align 8
  store i32 %fsz, ptr %ps, align 4
  %nf_n = add i32 %nf, 1
  %tot_n = add i64 %tot_pay, %fsz64
  %lt_max = icmp slt i32 %nf_n, 4096
  br i1 %lt_max, label %read_loop, label %mux_now

mux_now:
  %n_fin = phi i32 [ %nf, %read_loop ], [ %nf, %read_frame ], [ %nf_n, %read_ok ]
  %pay_fin = phi i64 [ %tot_pay, %read_loop ], [ %tot_pay, %read_frame ], [ %tot_n, %read_ok ]
  %_cf = call i32 @fclose(ptr %fin)
  %has_f = icmp sgt i32 %n_fin, 0
  br i1 %has_f, label %do_mux, label %fail

do_mux:
  %out_cap = add i64 %pay_fin, 65536
  %out_buf = call ptr @malloc(i64 %out_cap)
  %p_f0 = load ptr, ptr %ptrs, align 8
  %s_f0 = load i32, ptr %szs, align 4
  %sh_l0 = icmp slt i32 %s_f0, 64
  %sh_len = select i1 %sh_l0, i32 %s_f0, i32 64
  %mp4_len = call i64 @av2_mp4_mux(ptr %ptrs, ptr %szs, i32 %n_fin, i32 %w, i32 %h, i32 %fps, ptr %p_f0, i32 %sh_len, ptr %out_buf, i64 %out_cap)
  %ok_m = icmp ugt i64 %mp4_len, 0
  br i1 %ok_m, label %write_out, label %fail

write_out:
  %_wo = call i64 @fwrite(ptr %out_buf, i64 1, i64 %mp4_len, ptr %fout)
  %_co = call i32 @fclose(ptr %fout)
  %_pr = call i32 (ptr, ...) @printf(ptr @.str.done, i32 %n_fin, i32 %w, i32 %h, i32 %fps, i64 %mp4_len)
  call void @free(ptr %out_buf)
  call void @free(ptr %ptrs)
  call void @free(ptr %szs)
  ret i32 0
}
