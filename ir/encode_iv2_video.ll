; IronAV2 — Pure LLVM 23 IR Multi-Frame YUV 4:2:0 -> .iv2 Video Encoder CLI
; Usage: encode_iv2_video <in.yuv> <out.iv2> <width> <height> <fps> <base_q>
; Container format (.iv2):
;   [4B "IV2\x01"][u32 width][u32 height][u32 fps][u32 frame_count]
;   Repeated frame_count times:
;     [u32 frame_bytes][frame_bytes of IronAV2 3-plane YUV420 AV2 OBU bitstream]
; 100% pure LLVM 23 IR.

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fseek(ptr, i64, i32)
declare i32 @fclose(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @atoi(ptr)
declare i32 @printf(ptr, ...)

declare i64 @av2_encode_yuv420_wx_h_msac(ptr, ptr, ptr, i32, i32, i32, ptr, i64)

@.str.rb   = private unnamed_addr constant [3 x i8] c"rb\00"
@.str.wb   = private unnamed_addr constant [3 x i8] c"wb\00"
@.str.use  = private unnamed_addr constant [67 x i8] c"Usage: encode_iv2_video <in.yuv> <out.iv2> <w> <h> <fps> <base_q>\0A\00"
@.str.err  = private unnamed_addr constant [29 x i8] c"[ERR] Failed to open files.\0A\00"
@.str.done = private unnamed_addr constant [78 x i8] c"[IronAV2] Encoded %u frames (%ux%u @ %ufps, q=%u): %llu B (%.2fx vs raw YUV)\0A\00"
@.magic    = private unnamed_addr constant [4 x i8] c"IV2\01"

define internal void @u8_to_i32(ptr %src, ptr %dst, i64 %n) {
entry:
  %ok = icmp ugt i64 %n, 0
  br i1 %ok, label %loop, label %done
loop:
  %i = phi i64 [ 0, %entry ], [ %in, %loop ]
  %ps = getelementptr inbounds i8, ptr %src, i64 %i
  %pd = getelementptr inbounds i32, ptr %dst, i64 %i
  %b = load i8, ptr %ps, align 1
  %v = zext i8 %b to i32
  store i32 %v, ptr %pd, align 4
  %in = add i64 %i, 1
  %c = icmp ult i64 %in, %n
  br i1 %c, label %loop, label %done
done:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %ok_args = icmp sge i32 %argc, 7
  br i1 %ok_args, label %parse, label %usage

usage:
  %_u = call i32 (ptr, ...) @printf(ptr @.str.use)
  ret i32 1

parse:
  %p1 = getelementptr inbounds ptr, ptr %argv, i64 1
  %p2 = getelementptr inbounds ptr, ptr %argv, i64 2
  %p3 = getelementptr inbounds ptr, ptr %argv, i64 3
  %p4 = getelementptr inbounds ptr, ptr %argv, i64 4
  %p5 = getelementptr inbounds ptr, ptr %argv, i64 5
  %p6 = getelementptr inbounds ptr, ptr %argv, i64 6
  %in_path  = load ptr, ptr %p1, align 8
  %out_path = load ptr, ptr %p2, align 8
  %s_w = load ptr, ptr %p3, align 8
  %s_h = load ptr, ptr %p4, align 8
  %s_f = load ptr, ptr %p5, align 8
  %s_q = load ptr, ptr %p6, align 8

  %w   = call i32 @atoi(ptr %s_w)
  %h   = call i32 @atoi(ptr %s_h)
  %fps = call i32 @atoi(ptr %s_f)
  %q   = call i32 @atoi(ptr %s_q)

  %fin  = call ptr @fopen(ptr %in_path, ptr @.str.rb)
  %fout = call ptr @fopen(ptr %out_path, ptr @.str.wb)
  %ok_in  = icmp ne ptr %fin, null
  %ok_out = icmp ne ptr %fout, null
  %ok_f = and i1 %ok_in, %ok_out
  br i1 %ok_f, label %setup, label %open_err

open_err:
  %_e = call i32 (ptr, ...) @printf(ptr @.str.err)
  ret i32 1

setup:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %yn = mul i64 %w64, %h64
  %cn = lshr i64 %yn, 2
  %raw_frame_bytes = add i64 %yn, %cn
  %raw_frame_bytes2 = add i64 %raw_frame_bytes, %cn

  %y8 = call ptr @malloc(i64 %yn)
  %u8 = call ptr @malloc(i64 %cn)
  %v8 = call ptr @malloc(i64 %cn)
  %y32_sz = shl i64 %yn, 2
  %c32_sz = shl i64 %cn, 2
  %y32 = call ptr @malloc(i64 %y32_sz)
  %u32 = call ptr @malloc(i64 %c32_sz)
  %v32 = call ptr @malloc(i64 %c32_sz)
  %cap = add i64 %y32_sz, 65536
  %obu = call ptr @malloc(i64 %cap)

  ; Write 20-byte .iv2 header (frame_count placeholder = 0)
  %hdr = alloca [4 x i32], align 4
  %ph0 = getelementptr inbounds [4 x i32], ptr %hdr, i32 0, i32 0
  %ph1 = getelementptr inbounds [4 x i32], ptr %hdr, i32 0, i32 1
  %ph2 = getelementptr inbounds [4 x i32], ptr %hdr, i32 0, i32 2
  %ph3 = getelementptr inbounds [4 x i32], ptr %hdr, i32 0, i32 3
  store i32 %w, ptr %ph0, align 4
  store i32 %h, ptr %ph1, align 4
  store i32 %fps, ptr %ph2, align 4
  store i32 0, ptr %ph3, align 4
  %_wm = call i64 @fwrite(ptr @.magic, i64 1, i64 4, ptr %fout)
  %_wh = call i64 @fwrite(ptr %hdr, i64 4, i64 4, ptr %fout)

  %flen_box = alloca i32, align 4
  br label %frame_l

frame_l:
  %nframes = phi i32 [ 0, %setup ], [ %nf_n, %frame_enc ]
  %tot_out = phi i64 [ 20, %setup ], [ %tot_n, %frame_enc ]
  %ry = call i64 @fread(ptr %y8, i64 1, i64 %yn, ptr %fin)
  %ru = call i64 @fread(ptr %u8, i64 1, i64 %cn, ptr %fin)
  %rv = call i64 @fread(ptr %v8, i64 1, i64 %cn, ptr %fin)
  %ok_y = icmp eq i64 %ry, %yn
  %ok_u = icmp eq i64 %ru, %cn
  %ok_v = icmp eq i64 %rv, %cn
  %ok_yu = and i1 %ok_y, %ok_u
  %ok_all = and i1 %ok_yu, %ok_v
  br i1 %ok_all, label %frame_enc, label %finish

frame_enc:
  call void @u8_to_i32(ptr %y8, ptr %y32, i64 %yn)
  call void @u8_to_i32(ptr %u8, ptr %u32, i64 %cn)
  call void @u8_to_i32(ptr %v8, ptr %v32, i64 %cn)
  %nb = call i64 @av2_encode_yuv420_wx_h_msac(ptr %y32, ptr %u32, ptr %v32, i32 %w, i32 %h, i32 %q, ptr %obu, i64 %cap)
  %nb32 = trunc i64 %nb to i32
  store i32 %nb32, ptr %flen_box, align 4
  %_wl = call i64 @fwrite(ptr %flen_box, i64 4, i64 1, ptr %fout)
  %_wb = call i64 @fwrite(ptr %obu, i64 1, i64 %nb, ptr %fout)
  %nf_n = add i32 %nframes, 1
  %add4 = add i64 %nb, 4
  %tot_n = add i64 %tot_out, %add4
  br label %frame_l

finish:
  ; Patch frame_count at byte offset 16
  %_sk = call i32 @fseek(ptr %fout, i64 16, i32 0)
  store i32 %nframes, ptr %flen_box, align 4
  %_wf = call i64 @fwrite(ptr %flen_box, i64 4, i64 1, ptr %fout)
  %_c1 = call i32 @fclose(ptr %fin)
  %_c2 = call i32 @fclose(ptr %fout)

  %nf64 = zext i32 %nframes to i64
  %raw_tot = mul i64 %nf64, %raw_frame_bytes2
  %raw_d = uitofp i64 %raw_tot to double
  %out_d = uitofp i64 %tot_out to double
  %ratio = fdiv double %raw_d, %out_d
  %_pr = call i32 (ptr, ...) @printf(ptr @.str.done, i32 %nframes, i32 %w, i32 %h, i32 %fps, i32 %q, i64 %tot_out, double %ratio)

  call void @free(ptr %y8)
  call void @free(ptr %u8)
  call void @free(ptr %v8)
  call void @free(ptr %y32)
  call void @free(ptr %u32)
  call void @free(ptr %v32)
  call void @free(ptr %obu)
  ret i32 0
}
