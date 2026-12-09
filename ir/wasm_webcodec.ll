; IronAV2 — Universal Pure LLVM 23 IR WebAssembly (wasm32+simd128) WebCodecs Runtime
; Zero C, zero libc, zero WASI, zero hardcoded resolution caps:
;   - Dynamic WebAssembly linear memory allocator via llvm.wasm.memory.size / grow
;   - Automatic AV2 OBU_SEQUENCE_HEADER resolution probing (supports 64x64 .. 4K+)
;   - Universal decoders for both 3-plane YUV 4:2:0 AV2 OBU streams and raw AV2 .obu
;   - Integrated BT.601 YUV420 -> RGBA8888 conversion for W3C WebCodecs VideoFrame
; 100% pure LLVM 23 IR.

%BitReader = type { ptr, i64, i64 }
%Av2SeqHeader = type { i32, i32, i32, i32, i32, i32 }
%Mp4Av2Info = type { i32, i32, i32, i32, i64, i64, i32, i32 }

@__heap_base = external global i8
@wasm_heap_pos = internal global i32 0, align 4
@wasm_scratch_base = internal global i32 0, align 4
@wasm_ref_y = internal global ptr null, align 4
@wasm_ref_u = internal global ptr null, align 4
@wasm_ref_v = internal global ptr null, align 4
@wasm_ref_cap = internal global i32 0, align 4

; Real AVM v15.0.0 av02 MP4 decoder state (allocated dynamically in WASM linear memory)
@wasm_av2_mp4_buf  = internal global ptr null, align 4
@wasm_av2_offs     = internal global ptr null, align 4
@wasm_av2_szs      = internal global ptr null, align 4
@wasm_av2_ictx     = internal global ptr null, align 4
@wasm_av2_dpb      = internal global ptr null, align 4
@wasm_av2_w        = internal global i32 0, align 4
@wasm_av2_h        = internal global i32 0, align 4
@wasm_av2_nframes  = internal global i32 0, align 4
@wasm_av2_smap     = internal global i32 228, align 4

declare i32 @av2_mp4_demux(ptr, i64, ptr)
declare i32 @av2_mp4_get_samples(ptr, ptr, ptr, ptr, i32)
declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)

declare i32 @llvm.wasm.memory.size.i32(i32)
declare i32 @llvm.wasm.memory.grow.i32(i32, i32)

declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_obu_read_header(ptr, ptr, ptr)
declare i32 @av2_read_seq_header_payload(ptr, ptr)
declare i32 @av2_decode_frame_wx_h_msac(ptr, i64, ptr, ptr, ptr)
declare i32 @av2_decode_yuv420_wx_h_msac(ptr, ptr, ptr, ptr, ptr, ptr)
declare i32 @av2_decode_yuv420_p_frame(ptr, ptr, ptr, ptr, ptr, ptr)
declare i32 @av2_qt_decode_yuv420_frame(ptr, i64, ptr, ptr, ptr, i32, i32)
declare i32 @av2_qt_decode_yuv420_frame_ref(ptr, i64, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32)
declare i32 @av2_qt_decode_yuv420_tile_ref(ptr, i64, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32)
declare void @av2_qt_deblock_tile_seams(ptr, ptr, ptr, i32, i32, i32, i32)
declare void @av2_qt_cdef_luma_plane(ptr, i32, i32, i32)
declare void @av2_qt_wiener_dec_luma(ptr, i64, ptr, i32, i32)
declare void @av2_qt_set_dec_last2(ptr, ptr, ptr)
declare void @av2_inloop_cdef_lr_frame(ptr, i32, i32, i32)

; Single-threaded work-stealing pool stub for wasm32
define void @av2_qt_pool_dispatch(ptr %fn, ptr %tasks, i64 %stride, i32 %ntasks) {
entry:
  %has = icmp sgt i32 %ntasks, 0
  br i1 %has, label %loop, label %done
loop:
  %i = phi i32 [ 0, %entry ], [ %in, %loop ]
  %i64 = zext i32 %i to i64
  %off = mul i64 %i64, %stride
  %off32 = trunc i64 %off to i32
  %tk = getelementptr inbounds i8, ptr %tasks, i32 %off32
  %_r = call ptr %fn(ptr %tk)
  %in = add nuw nsw i32 %i, 1
  %cont = icmp slt i32 %in, %ntasks
  br i1 %cont, label %loop, label %done
done:
  ret void
}

define internal i32 @wasm_ensure_init() alwaysinline {
entry:
  %cur = load i32, ptr @wasm_heap_pos, align 4
  %is_zero = icmp eq i32 %cur, 0
  br i1 %is_zero, label %init, label %done
init:
  %base = ptrtoint ptr @__heap_base to i32
  %b_a = add i32 %base, 15
  %b_al = and i32 %b_a, -16
  store i32 %b_al, ptr @wasm_heap_pos, align 4
  store i32 %b_al, ptr @wasm_scratch_base, align 4
  ret i32 %b_al
done:
  ret i32 %cur
}

define internal ptr @wasm_bump_alloc(i32 %sz) {
entry:
  %pos = call i32 @wasm_ensure_init()
  %sz_a = add i32 %sz, 15
  %sz_al = and i32 %sz_a, -16
  %end = add i32 %pos, %sz_al
  %pages = call i32 @llvm.wasm.memory.size.i32(i32 0)
  %cap = shl i32 %pages, 16
  %need_grow = icmp ugt i32 %end, %cap
  br i1 %need_grow, label %grow, label %ok
grow:
  %deficit = sub i32 %end, %cap
  %def_p = add i32 %deficit, 65535
  %add_pages = lshr i32 %def_p, 16
  %prev = call i32 @llvm.wasm.memory.grow.i32(i32 0, i32 %add_pages)
  %failed = icmp eq i32 %prev, -1
  br i1 %failed, label %oom, label %ok
oom:
  ret ptr null
ok:
  store i32 %end, ptr @wasm_heap_pos, align 4
  %p = inttoptr i32 %pos to ptr
  ret ptr %p
}

; Dynamic scratch allocator (satisfies @malloc/@free for arbitrary resolutions)
define ptr @malloc(i64 %sz) {
entry:
  %sz32 = trunc i64 %sz to i32
  %p = call ptr @wasm_bump_alloc(i32 %sz32)
  ret ptr %p
}

define void @free(ptr %p) {
entry:
  ret void
}

; Exported persistent I/O buffer allocator for WebCodecs JS host
define ptr @ironav2_wasm_alloc(i32 %sz) {
entry:
  %p = call ptr @wasm_bump_alloc(i32 %sz)
  %new_pos = load i32, ptr @wasm_heap_pos, align 4
  store i32 %new_pos, ptr @wasm_scratch_base, align 4
  ret ptr %p
}

define void @ironav2_wasm_reset_io() {
entry:
  %base = ptrtoint ptr @__heap_base to i32
  %b_a = add i32 %base, 15
  %b_al = and i32 %b_a, -16
  store i32 %b_al, ptr @wasm_heap_pos, align 4
  store i32 %b_al, ptr @wasm_scratch_base, align 4
  store ptr null, ptr @wasm_ref_y, align 4
  store ptr null, ptr @wasm_ref_u, align 4
  store ptr null, ptr @wasm_ref_v, align 4
  store i32 0, ptr @wasm_ref_cap, align 4
  store ptr null, ptr @wasm_av2_mp4_buf, align 4
  store ptr null, ptr @wasm_av2_offs, align 4
  store ptr null, ptr @wasm_av2_szs, align 4
  store ptr null, ptr @wasm_av2_ictx, align 4
  store i32 0, ptr @wasm_av2_w, align 4
  store i32 0, ptr @wasm_av2_h, align 4
  store i32 0, ptr @wasm_av2_nframes, align 4
  ret void
}

define internal void @wasm_reset_scratch() alwaysinline {
entry:
  %sb = load i32, ptr @wasm_scratch_base, align 4
  %is_z = icmp eq i32 %sb, 0
  br i1 %is_z, label %do_init, label %do_rst
do_init:
  %_ = call i32 @wasm_ensure_init()
  ret void
do_rst:
  store i32 %sb, ptr @wasm_heap_pos, align 4
  ret void
}

define internal i32 @wc_clamp255(i32 %v) alwaysinline {
entry:
  %lt = icmp slt i32 %v, 0
  %v1 = select i1 %lt, i32 0, i32 %v
  %gt = icmp sgt i32 %v1, 255
  %v2 = select i1 %gt, i32 255, i32 %v1
  ret i32 %v2
}

define internal i32 @wc_yuv_pixel(i32 %yv, i32 %ro, i32 %go, i32 %bo) alwaysinline {
entry:
  %c0 = sub i32 %yv, 16
  %c298 = mul i32 %c0, 298
  %r1 = add i32 %c298, %ro
  %r2 = ashr i32 %r1, 8
  %r = call i32 @wc_clamp255(i32 %r2)
  %g1 = add i32 %c298, %go
  %g2 = ashr i32 %g1, 8
  %g = call i32 @wc_clamp255(i32 %g2)
  %b1 = add i32 %c298, %bo
  %b2 = ashr i32 %b1, 8
  %b = call i32 @wc_clamp255(i32 %b2)
  %gs = shl i32 %g, 8
  %bs = shl i32 %b, 16
  %rg = or i32 %r, %gs
  %rgb = or i32 %rg, %bs
  %rgba = or i32 %rgb, -16777216
  ret i32 %rgba
}

; Probe AV2 OBU_SEQUENCE_HEADER to discover exact frame W x H before allocating planes
define i32 @ironav2_wasm_probe_obu(ptr %in_obu, i32 %in_len, ptr %out_w, ptr %out_h) {
entry:
  %br = alloca %BitReader, align 8
  %seq = alloca %Av2SeqHeader, align 4
  %ot = alloca i32, align 4
  %os = alloca i64, align 8
  %len64 = zext i32 %in_len to i64
  call void @av2_br_init(ptr %br, ptr %in_obu, i64 %len64)
  %s1 = call i32 @av2_obu_read_header(ptr %br, ptr %ot, ptr %os)
  %ok1 = icmp eq i32 %s1, 0
  br i1 %ok1, label %chk_t1, label %fail
chk_t1:
  %t1 = load i32, ptr %ot, align 4
  %is_seq1 = icmp eq i32 %t1, 1
  br i1 %is_seq1, label %parse_seq, label %read_second
read_second:
  %s2 = call i32 @av2_obu_read_header(ptr %br, ptr %ot, ptr %os)
  %ok2 = icmp eq i32 %s2, 0
  br i1 %ok2, label %parse_seq, label %fail
parse_seq:
  %_rs = call i32 @av2_read_seq_header_payload(ptr %br, ptr %seq)
  %pw = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 1
  %ph = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 2
  %w = load i32, ptr %pw, align 4
  %h = load i32, ptr %ph, align 4
  store i32 %w, ptr %out_w, align 4
  store i32 %h, ptr %out_h, align 4
  %valid_w = icmp sgt i32 %w, 0
  %valid_h = icmp sgt i32 %h, 0
  %valid = and i1 %valid_w, %valid_h
  %rc = select i1 %valid, i32 0, i32 -1
  ret i32 %rc
fail:
  ret i32 -1
}

; Universal 3-plane YUV 4:2:0 AV2 OBU decoder -> RGBA8888 (arbitrary W x H, 64x64 .. 4K+)
define i32 @ironav2_wasm_decode_yuv420_rgba(
    ptr %in_buf, ptr %out_rgba, ptr %out_w, ptr %out_h, i32 %apply_cdef_lr) {
entry:
  call void @wasm_reset_scratch()

  %h0 = getelementptr inbounds i64, ptr %in_buf, i64 0
  %h1 = getelementptr inbounds i64, ptr %in_buf, i64 1
  %h2 = getelementptr inbounds i64, ptr %in_buf, i64 2
  %ly = load i64, ptr %h0, align 8
  %lu = load i64, ptr %h1, align 8
  %lv = load i64, ptr %h2, align 8

  %p_y = getelementptr inbounds i8, ptr %in_buf, i64 24
  %ly32 = trunc i64 %ly to i32
  %prc = call i32 @ironav2_wasm_probe_obu(ptr %p_y, i32 %ly32, ptr %out_w, ptr %out_h)
  %pok = icmp eq i32 %prc, 0
  br i1 %pok, label %alloc_planes, label %fail

alloc_planes:
  %pw = load i32, ptr %out_w, align 4
  %ph = load i32, ptr %out_h, align 4
  %w64 = zext i32 %pw to i64
  %h64 = zext i32 %ph to i64
  %npix = mul i64 %w64, %h64
  %y_bytes = shl i64 %npix, 2
  %c_bytes = lshr i64 %y_bytes, 2

  %y_buf = call ptr @malloc(i64 %y_bytes)
  %u_buf = call ptr @malloc(i64 %c_bytes)
  %v_buf = call ptr @malloc(i64 %c_bytes)
  %ok_y = icmp ne ptr %y_buf, null
  %ok_u = icmp ne ptr %u_buf, null
  %ok_v = icmp ne ptr %v_buf, null
  %ok_yu = and i1 %ok_y, %ok_u
  %ok_all = and i1 %ok_yu, %ok_v
  br i1 %ok_all, label %decode_planes, label %fail

decode_planes:
  %cw = alloca i32, align 4
  %ch = alloca i32, align 4

  %rc_y = call i32 @av2_decode_frame_wx_h_msac(ptr %p_y, i64 %ly, ptr %y_buf, ptr %out_w, ptr %out_h)
  %off_u = add i64 24, %ly
  %p_u = getelementptr inbounds i8, ptr %in_buf, i64 %off_u
  %rc_u = call i32 @av2_decode_frame_wx_h_msac(ptr %p_u, i64 %lu, ptr %u_buf, ptr %cw, ptr %ch)
  %off_v = add i64 %off_u, %lu
  %p_v = getelementptr inbounds i8, ptr %in_buf, i64 %off_v
  %rc_v = call i32 @av2_decode_frame_wx_h_msac(ptr %p_v, i64 %lv, ptr %v_buf, ptr %cw, ptr %ch)

  %err1 = or i32 %rc_y, %rc_u
  %err2 = or i32 %err1, %rc_v
  %ok = icmp eq i32 %err2, 0
  br i1 %ok, label %post_dec, label %fail

post_dec:
  %w = load i32, ptr %out_w, align 4
  %h = load i32, ptr %out_h, align 4
  %do_cdef = icmp ne i32 %apply_cdef_lr, 0
  br i1 %do_cdef, label %run_cdef, label %yuv_start

run_cdef:
  call void @av2_inloop_cdef_lr_frame(ptr %y_buf, i32 %w, i32 %h, i32 8)
  br label %yuv_start

yuv_start:
  %cw2 = lshr i32 %w, 1
  %ch2 = lshr i32 %h, 1
  br label %row_l

row_l:
  %cy = phi i32 [ 0, %yuv_start ], [ %cyn, %row_e ]
  %y0 = shl i32 %cy, 1
  %y1 = or i32 %y0, 1
  %y_row0 = mul i32 %y0, %w
  %y_row1 = mul i32 %y1, %w
  %c_row = mul i32 %cy, %cw2
  br label %col_l

col_l:
  %cx = phi i32 [ 0, %row_l ], [ %cxn, %col_l ]
  %ci = add i32 %c_row, %cx
  %pu = getelementptr inbounds i32, ptr %u_buf, i32 %ci
  %pv = getelementptr inbounds i32, ptr %v_buf, i32 %ci
  %uv = load i32, ptr %pu, align 4
  %vv = load i32, ptr %pv, align 4

  ; Compute chroma RGB offsets ONCE per 2x2 quad
  %d0 = sub i32 %uv, 128
  %e0 = sub i32 %vv, 128
  %r_mul = mul i32 %e0, 409
  %ro = add i32 %r_mul, 128
  %g_d = mul i32 %d0, -100
  %g_e = mul i32 %e0, -208
  %g_de = add i32 %g_d, %g_e
  %go = add i32 %g_de, 128
  %b_mul = mul i32 %d0, 516
  %bo = add i32 %b_mul, 128

  %x0 = shl i32 %cx, 1
  %x1 = or i32 %x0, 1
  %i00 = add i32 %y_row0, %x0
  %i01 = add i32 %y_row0, %x1
  %i10 = add i32 %y_row1, %x0
  %i11 = add i32 %y_row1, %x1

  %py00 = getelementptr inbounds i32, ptr %y_buf, i32 %i00
  %py01 = getelementptr inbounds i32, ptr %y_buf, i32 %i01
  %py10 = getelementptr inbounds i32, ptr %y_buf, i32 %i10
  %py11 = getelementptr inbounds i32, ptr %y_buf, i32 %i11
  %y00 = load i32, ptr %py00, align 4
  %y01 = load i32, ptr %py01, align 4
  %y10 = load i32, ptr %py10, align 4
  %y11 = load i32, ptr %py11, align 4

  %p00 = call i32 @wc_yuv_pixel(i32 %y00, i32 %ro, i32 %go, i32 %bo)
  %p01 = call i32 @wc_yuv_pixel(i32 %y01, i32 %ro, i32 %go, i32 %bo)
  %p10 = call i32 @wc_yuv_pixel(i32 %y10, i32 %ro, i32 %go, i32 %bo)
  %p11 = call i32 @wc_yuv_pixel(i32 %y11, i32 %ro, i32 %go, i32 %bo)

  %po00 = getelementptr inbounds i32, ptr %out_rgba, i32 %i00
  %po01 = getelementptr inbounds i32, ptr %out_rgba, i32 %i01
  %po10 = getelementptr inbounds i32, ptr %out_rgba, i32 %i10
  %po11 = getelementptr inbounds i32, ptr %out_rgba, i32 %i11
  store i32 %p00, ptr %po00, align 4
  store i32 %p01, ptr %po01, align 4
  store i32 %p10, ptr %po10, align 4
  store i32 %p11, ptr %po11, align 4

  %cxn = add i32 %cx, 1
  %xc = icmp slt i32 %cxn, %cw2
  br i1 %xc, label %col_l, label %row_e

row_e:
  %cyn = add i32 %cy, 1
  %yc = icmp slt i32 %cyn, %ch2
  br i1 %yc, label %row_l, label %done

done:
  ret i32 0

fail:
  ret i32 -1
}

; Pack i32 plane [0..255] into tight u8 plane for zero-overhead WebGPU/WebGL2/WebGL texture upload
define internal void @wc_pack_i32_to_u8(ptr %src, ptr %dst, i32 %n) alwaysinline {
entry:
  %ok = icmp sgt i32 %n, 0
  br i1 %ok, label %loop, label %done
loop:
  %i = phi i32 [ 0, %entry ], [ %in, %loop ]
  %ps = getelementptr inbounds i32, ptr %src, i32 %i
  %pd = getelementptr inbounds i8, ptr %dst, i32 %i
  %v = load i32, ptr %ps, align 4
  %c = call i32 @wc_clamp255(i32 %v)
  %b = trunc i32 %c to i8
  store i8 %b, ptr %pd, align 1
  %in = add i32 %i, 1
  %cont = icmp slt i32 %in, %n
  br i1 %cont, label %loop, label %done
done:
  ret void
}

; Universal 3-plane YUV 4:2:0 AV2 OBU decoder -> tight 8-bit Y, U, V planes for GPU shaders
; (WebGPU r8unorm / WebGL2 R8 / WebGL LUMINANCE: zero CPU YUV->RGB, 2.67x less memory bandwidth)
define i32 @ironav2_wasm_decode_yuv420_planes(
    ptr %in_buf, ptr %out_y8, ptr %out_u8, ptr %out_v8,
    ptr %out_w, ptr %out_h, i32 %apply_cdef_lr) {
entry:
  call void @wasm_reset_scratch()

  %h0 = getelementptr inbounds i64, ptr %in_buf, i64 0
  %h1 = getelementptr inbounds i64, ptr %in_buf, i64 1
  %h2 = getelementptr inbounds i64, ptr %in_buf, i64 2
  %ly = load i64, ptr %h0, align 8
  %lu = load i64, ptr %h1, align 8
  %lv = load i64, ptr %h2, align 8

  %p_y = getelementptr inbounds i8, ptr %in_buf, i64 24
  %ly32 = trunc i64 %ly to i32
  %prc = call i32 @ironav2_wasm_probe_obu(ptr %p_y, i32 %ly32, ptr %out_w, ptr %out_h)
  %pok = icmp eq i32 %prc, 0
  br i1 %pok, label %alloc_planes, label %fail

alloc_planes:
  %pw = load i32, ptr %out_w, align 4
  %ph = load i32, ptr %out_h, align 4
  %w64 = zext i32 %pw to i64
  %h64 = zext i32 %ph to i64
  %npix = mul i64 %w64, %h64
  %y_bytes = shl i64 %npix, 2
  %c_bytes = lshr i64 %y_bytes, 2

  %y_buf = call ptr @malloc(i64 %y_bytes)
  %u_buf = call ptr @malloc(i64 %c_bytes)
  %v_buf = call ptr @malloc(i64 %c_bytes)
  %ok_y = icmp ne ptr %y_buf, null
  %ok_u = icmp ne ptr %u_buf, null
  %ok_v = icmp ne ptr %v_buf, null
  %ok_yu = and i1 %ok_y, %ok_u
  %ok_all = and i1 %ok_yu, %ok_v
  br i1 %ok_all, label %decode_planes, label %fail

decode_planes:
  %cw = alloca i32, align 4
  %ch = alloca i32, align 4

  %rc_y = call i32 @av2_decode_frame_wx_h_msac(ptr %p_y, i64 %ly, ptr %y_buf, ptr %out_w, ptr %out_h)
  %off_u = add i64 24, %ly
  %p_u = getelementptr inbounds i8, ptr %in_buf, i64 %off_u
  %rc_u = call i32 @av2_decode_frame_wx_h_msac(ptr %p_u, i64 %lu, ptr %u_buf, ptr %cw, ptr %ch)
  %off_v = add i64 %off_u, %lu
  %p_v = getelementptr inbounds i8, ptr %in_buf, i64 %off_v
  %rc_v = call i32 @av2_decode_frame_wx_h_msac(ptr %p_v, i64 %lv, ptr %v_buf, ptr %cw, ptr %ch)

  %err1 = or i32 %rc_y, %rc_u
  %err2 = or i32 %err1, %rc_v
  %ok = icmp eq i32 %err2, 0
  br i1 %ok, label %post_dec, label %fail

post_dec:
  %w = load i32, ptr %out_w, align 4
  %h = load i32, ptr %out_h, align 4
  %do_cdef = icmp ne i32 %apply_cdef_lr, 0
  br i1 %do_cdef, label %run_cdef, label %pack_planes

run_cdef:
  call void @av2_inloop_cdef_lr_frame(ptr %y_buf, i32 %w, i32 %h, i32 8)
  br label %pack_planes

pack_planes:
  %yn32 = mul i32 %w, %h
  %cn32 = lshr i32 %yn32, 2
  call void @wc_pack_i32_to_u8(ptr %y_buf, ptr %out_y8, i32 %yn32)
  call void @wc_pack_i32_to_u8(ptr %u_buf, ptr %out_u8, i32 %cn32)
  call void @wc_pack_i32_to_u8(ptr %v_buf, ptr %out_v8, i32 %cn32)
  ret i32 0

fail:
  ret i32 -1
}

; Stateful IV2 v2 (Key I + Inter P) YUV 4:2:0 decoder -> tight 8-bit Y, U, V planes
; Maintains persistent reference planes across P-frames (frame_type: 0=Key I, 1=Inter P).
define i32 @ironav2_wasm_decode_iv2_frame_planes(
    ptr %in_buf, i32 %frame_type,
    ptr %out_y8, ptr %out_u8, ptr %out_v8,
    ptr %out_w, ptr %out_h, i32 %apply_cdef_lr) {
entry:
  %is_p = icmp ne i32 %frame_type, 0
  br i1 %is_p, label %dec_p, label %dec_i

dec_i:
  %h0 = getelementptr inbounds i64, ptr %in_buf, i64 0
  %ly = load i64, ptr %h0, align 8
  %p_y = getelementptr inbounds i8, ptr %in_buf, i64 24
  %ly32 = trunc i64 %ly to i32
  %prc = call i32 @ironav2_wasm_probe_obu(ptr %p_y, i32 %ly32, ptr %out_w, ptr %out_h)
  %pok = icmp eq i32 %prc, 0
  br i1 %pok, label %chk_ref, label %fail

chk_ref:
  %pw = load i32, ptr %out_w, align 4
  %ph = load i32, ptr %out_h, align 4
  %npix = mul i32 %pw, %ph
  %cur_cap = load i32, ptr @wasm_ref_cap, align 4
  %need_alloc = icmp sgt i32 %npix, %cur_cap
  br i1 %need_alloc, label %alloc_ref, label %run_dec_i

alloc_ref:
  ; Allocate persistent reference planes above scratch base so wasm_reset_scratch keeps them intact
  call void @wasm_reset_scratch()
  %y_bytes = shl i32 %npix, 2
  %c_bytes = lshr i32 %y_bytes, 2
  %new_ry = call ptr @ironav2_wasm_alloc(i32 %y_bytes)
  %new_ru = call ptr @ironav2_wasm_alloc(i32 %c_bytes)
  %new_rv = call ptr @ironav2_wasm_alloc(i32 %c_bytes)
  %ok_ry = icmp ne ptr %new_ry, null
  %ok_ru = icmp ne ptr %new_ru, null
  %ok_rv = icmp ne ptr %new_rv, null
  %ok_ryu = and i1 %ok_ry, %ok_ru
  %ok_rall = and i1 %ok_ryu, %ok_rv
  br i1 %ok_rall, label %store_ref, label %fail

store_ref:
  store ptr %new_ry, ptr @wasm_ref_y, align 4
  store ptr %new_ru, ptr @wasm_ref_u, align 4
  store ptr %new_rv, ptr @wasm_ref_v, align 4
  store i32 %npix, ptr @wasm_ref_cap, align 4
  br label %run_dec_i

run_dec_i:
  call void @wasm_reset_scratch()
  %ry_i = load ptr, ptr @wasm_ref_y, align 4
  %ru_i = load ptr, ptr @wasm_ref_u, align 4
  %rv_i = load ptr, ptr @wasm_ref_v, align 4
  %rc_i = call i32 @av2_decode_yuv420_wx_h_msac(ptr %in_buf, ptr %ry_i, ptr %ru_i, ptr %rv_i, ptr %out_w, ptr %out_h)
  %ok_i = icmp eq i32 %rc_i, 0
  br i1 %ok_i, label %pack_ref, label %fail

dec_p:
  call void @wasm_reset_scratch()
  %ry_p = load ptr, ptr @wasm_ref_y, align 4
  %ru_p = load ptr, ptr @wasm_ref_u, align 4
  %rv_p = load ptr, ptr @wasm_ref_v, align 4
  %has_ry = icmp ne ptr %ry_p, null
  br i1 %has_ry, label %run_dec_p, label %fail

run_dec_p:
  %rc_p = call i32 @av2_decode_yuv420_p_frame(ptr %in_buf, ptr %ry_p, ptr %ru_p, ptr %rv_p, ptr %out_w, ptr %out_h)
  %ok_p = icmp eq i32 %rc_p, 0
  br i1 %ok_p, label %pack_ref, label %fail

pack_ref:
  %ry_f = load ptr, ptr @wasm_ref_y, align 4
  %ru_f = load ptr, ptr @wasm_ref_u, align 4
  %rv_f = load ptr, ptr @wasm_ref_v, align 4
  %fw = load i32, ptr %out_w, align 4
  %fh = load i32, ptr %out_h, align 4
  %yn32 = mul i32 %fw, %fh
  %cn32 = lshr i32 %yn32, 2
  call void @wc_pack_i32_to_u8(ptr %ry_f, ptr %out_y8, i32 %yn32)
  call void @wc_pack_i32_to_u8(ptr %ru_f, ptr %out_u8, i32 %cn32)
  call void @wc_pack_i32_to_u8(ptr %rv_f, ptr %out_v8, i32 %cn32)
  ret i32 0

fail:
  ret i32 -1
}

; Native-resolution AV2 Superblock Quadtree (IV2 v3) decoder -> tight u8 Y, U, V in-place
define i32 @ironav2_wasm_decode_qt_frame_planes(
    ptr %in_buf, i32 %in_len, i32 %w, i32 %h,
    ptr %ry_u8, ptr %ru_u8, ptr %rv_u8) {
entry:
  call void @wasm_reset_scratch()
  %len64 = zext i32 %in_len to i64
  %rc = call i32 @av2_qt_decode_yuv420_frame(ptr %in_buf, i64 %len64, ptr %ry_u8, ptr %ru_u8, ptr %rv_u8, i32 %w, i32 %h)
  ret i32 %rc
}

; Universal single-plane raw AV2 .obu frame decoder -> RGBA8888 (arbitrary W x H)
define i32 @ironav2_wasm_decode_obu_rgba(
    ptr %in_obu, i32 %in_len, ptr %out_rgba, ptr %out_w, ptr %out_h, i32 %apply_cdef_lr) {
entry:
  call void @wasm_reset_scratch()
  %prc = call i32 @ironav2_wasm_probe_obu(ptr %in_obu, i32 %in_len, ptr %out_w, ptr %out_h)
  %pok = icmp eq i32 %prc, 0
  br i1 %pok, label %alloc_y, label %fail

alloc_y:
  %pw = load i32, ptr %out_w, align 4
  %ph = load i32, ptr %out_h, align 4
  %w64 = zext i32 %pw to i64
  %h64 = zext i32 %ph to i64
  %npix = mul i64 %w64, %h64
  %y_bytes = shl i64 %npix, 2
  %y_buf = call ptr @malloc(i64 %y_bytes)
  %ok_y = icmp ne ptr %y_buf, null
  br i1 %ok_y, label %dec_y, label %fail

dec_y:
  %len64 = zext i32 %in_len to i64
  %rc = call i32 @av2_decode_frame_wx_h_msac(ptr %in_obu, i64 %len64, ptr %y_buf, ptr %out_w, ptr %out_h)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %post, label %fail

post:
  %do_cdef = icmp ne i32 %apply_cdef_lr, 0
  br i1 %do_cdef, label %run_cdef, label %gray_start

run_cdef:
  call void @av2_inloop_cdef_lr_frame(ptr %y_buf, i32 %pw, i32 %ph, i32 8)
  br label %gray_start

gray_start:
  %npix32 = trunc i64 %npix to i32
  br label %gl

gl:
  %i = phi i32 [ 0, %gray_start ], [ %in, %gl ]
  %py = getelementptr inbounds i32, ptr %y_buf, i32 %i
  %yv = load i32, ptr %py, align 4
  %y = call i32 @wc_clamp255(i32 %yv)
  %gs = shl i32 %y, 8
  %bs = shl i32 %y, 16
  %rg = or i32 %y, %gs
  %rgb = or i32 %rg, %bs
  %rgba = or i32 %rgb, -16777216
  %po = getelementptr inbounds i32, ptr %out_rgba, i32 %i
  store i32 %rgba, ptr %po, align 4
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, %npix32
  br i1 %c, label %gl, label %done

done:
  ret i32 0

fail:
  ret i32 -1
}

; ============================================================================
; Real AOMedia AVM v15.0.0 ISOBMFF MP4 (av02 + av2C) Streaming WASM Decoder
; ============================================================================
; ironav2_wasm_av2_mp4_open(mp4_buf, mp4_len, info_out[5 x i32]) -> num_frames (<0 on err)
; Writes { width, height, fps_num, fps_den, num_frames } to info_out.
define i32 @ironav2_wasm_av2_mp4_open(ptr %mp4_buf, i32 %mp4_len, ptr %info_out) {
entry:
  %info = alloca %Mp4Av2Info, align 8
  %len64 = zext i32 %mp4_len to i64
  %rc = call i32 @av2_mp4_demux(ptr %mp4_buf, i64 %len64, ptr %info)
  %ok_d = icmp eq i32 %rc, 0
  br i1 %ok_d, label %alloc_smp, label %err_demux

alloc_smp:
  %p_w   = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 0
  %p_h   = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 1
  %p_fn  = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 2
  %p_fd  = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 3
  %w     = load i32, ptr %p_w, align 4
  %h     = load i32, ptr %p_h, align 4
  %fnum  = load i32, ptr %p_fn, align 4
  %fden  = load i32, ptr %p_fd, align 4

  ; Allocate sample offset/size tables (up to 4096 frames)
  %offs = call ptr @ironav2_wasm_alloc(i32 32768)
  %szs  = call ptr @ironav2_wasm_alloc(i32 16384)
  %ok_o = icmp ne ptr %offs, null
  %ok_s = icmp ne ptr %szs, null
  %ok_os = and i1 %ok_o, %ok_s
  br i1 %ok_os, label %get_smp, label %err_oom

get_smp:
  %nf = call i32 @av2_mp4_get_samples(ptr %mp4_buf, ptr %info, ptr %offs, ptr %szs, i32 4096)
  %has_f = icmp sgt i32 %nf, 0
  br i1 %has_f, label %alloc_dec, label %err_smp

alloc_dec:
  ; Allocate AvmInterCtx (200 KB) + AvmCoreCtx (400 KB) + mi_grid + 8-slot DPB slab
  %ictx = call ptr @ironav2_wasm_alloc(i32 200000)
  %core = call ptr @ironav2_wasm_alloc(i32 400000)
  %w3   = add i32 %w, 3
  %mic  = ashr i32 %w3, 2
  %h3   = add i32 %h, 3
  %mir  = ashr i32 %h3, 2
  %mi_n = mul i32 %mic, %mir
  %mi_b = shl i32 %mi_n, 4
  %mig  = call ptr @ironav2_wasm_alloc(i32 %mi_b)

  %uv_w0 = add i32 %w, 1
  %uv_w  = ashr i32 %uv_w0, 1
  %uv_h0 = add i32 %h, 1
  %uv_h  = ashr i32 %uv_h0, 1
  %y_sz32 = mul i32 %w, %h
  %uv_sz32 = mul i32 %uv_w, %uv_h
  %uv2 = shl i32 %uv_sz32, 1
  %frm_sz = add i32 %y_sz32, %uv2
  %dpb_sz = shl i32 %frm_sz, 3
  %dpb  = call ptr @ironav2_wasm_alloc(i32 %dpb_sz)

  %ok1 = icmp ne ptr %ictx, null
  %ok2 = icmp ne ptr %core, null
  %ok3 = icmp ne ptr %mig, null
  %ok4 = icmp ne ptr %dpb, null
  %ok12 = and i1 %ok1, %ok2
  %ok34 = and i1 %ok3, %ok4
  %ok_all = and i1 %ok12, %ok34
  br i1 %ok_all, label %init_dec, label %err_oom

init_dec:
  %y_sz64  = zext i32 %y_sz32 to i64
  %uv_sz64 = zext i32 %uv_sz32 to i64
  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mig, ptr %dpb, i64 %y_sz64, i64 %uv_sz64)

  store ptr %mp4_buf, ptr @wasm_av2_mp4_buf, align 4
  store ptr %offs,    ptr @wasm_av2_offs, align 4
  store ptr %szs,     ptr @wasm_av2_szs, align 4
  store ptr %ictx,    ptr @wasm_av2_ictx, align 4
  store ptr %dpb,     ptr @wasm_av2_dpb, align 4
  store i32 %w,       ptr @wasm_av2_w, align 4
  store i32 %h,       ptr @wasm_av2_h, align 4
  store i32 %nf,      ptr @wasm_av2_nframes, align 4
  store i32 228,      ptr @wasm_av2_smap, align 4

  %has_io = icmp ne ptr %info_out, null
  br i1 %has_io, label %wr_info, label %ret_nf

wr_info:
  %pi0 = getelementptr inbounds i32, ptr %info_out, i32 0
  %pi1 = getelementptr inbounds i32, ptr %info_out, i32 1
  %pi2 = getelementptr inbounds i32, ptr %info_out, i32 2
  %pi3 = getelementptr inbounds i32, ptr %info_out, i32 3
  %pi4 = getelementptr inbounds i32, ptr %info_out, i32 4
  store i32 %w,    ptr %pi0, align 4
  store i32 %h,    ptr %pi1, align 4
  store i32 %fnum, ptr %pi2, align 4
  store i32 %fden, ptr %pi3, align 4
  store i32 %nf,   ptr %pi4, align 4
  br label %ret_nf

ret_nf:
  ret i32 %nf

err_demux:
  ret i32 -1
err_oom:
  ret i32 -2
err_smp:
  ret i32 -3
}

; Helper: decode single-tile or 0xFE multi-tile QT/MSAC payload into (ry,ru,rv)
; reading prev from (py,pu,pv) and gold/future from (gy,gu,gv), with M181 post-tile
; seam deblocking, CDEF, and Wiener loop restoration.
define internal i32 @wasm_av2_dec_payload_prev(
    ptr %pay, i64 %psz64,
    ptr %ry, ptr %ru, ptr %rv,
    ptr %py, ptr %pu, ptr %pv,
    ptr %gy, ptr %gu, ptr %gv,
    i32 %w, i32 %h) {
entry:
  %has4 = icmp uge i64 %psz64, 4
  br i1 %has4, label %chk_mt, label %single
chk_mt:
  %m0 = load i8, ptr %pay, align 1
  %is_mt = icmp eq i8 %m0, -2
  br i1 %is_mt, label %mt, label %single
single:
  %s_diff = icmp ne ptr %ry, %py
  br i1 %s_diff, label %single_cp, label %single_go
single_cp:
  %scw = lshr i32 %w, 1
  %sch = lshr i32 %h, 1
  %sy_sz = mul i32 %w, %h
  %sc_sz = mul i32 %scw, %sch
  %sy_sz64 = zext i32 %sy_sz to i64
  %sc_sz64 = zext i32 %sc_sz to i64
  call void @llvm.memcpy.p0.p0.i64(ptr %ry, ptr %py, i64 %sy_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %ru, ptr %pu, i64 %sc_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %rv, ptr %pv, i64 %sc_sz64, i1 false)
  br label %single_go
single_go:
  %rc_s = call i32 @av2_qt_decode_yuv420_frame_ref(ptr %pay, i64 %psz64, ptr %ry, ptr %ru, ptr %rv, ptr %gy, ptr %gu, ptr %gv, i32 %w, i32 %h)
  ret i32 %rc_s
mt:
  %p_nt = getelementptr inbounds i8, ptr %pay, i32 1
  %nt8 = load i8, ptr %p_nt, align 1
  %ntiles = zext i8 %nt8 to i32
  %p_sh = getelementptr inbounds i8, ptr %pay, i32 2
  %sh16 = load i16, ptr %p_sh, align 1
  %step_h = zext i16 %sh16 to i32
  %hdr_l = shl i32 %ntiles, 2
  %hdr_sz = add i32 4, %hdr_l
  %cw32 = lshr i32 %w, 1
  %ch32 = lshr i32 %h, 1
  %same_prev = icmp eq ptr %ry, %py
  br i1 %same_prev, label %mt_snap, label %tloop_pre
mt_snap:
  %wy_sz = mul i32 %w, %h
  %wc_sz = mul i32 %cw32, %ch32
  %wc_sz2 = shl i32 %wc_sz, 1
  %wf_sz = add i32 %wy_sz, %wc_sz2
  %wsnap = call ptr @wasm_bump_alloc(i32 %wf_sz)
  %wsnap_u = getelementptr inbounds i8, ptr %wsnap, i32 %wy_sz
  %wsnap_v = getelementptr inbounds i8, ptr %wsnap_u, i32 %wc_sz
  %wy_sz64 = zext i32 %wy_sz to i64
  %wc_sz64 = zext i32 %wc_sz to i64
  call void @llvm.memcpy.p0.p0.i64(ptr %wsnap, ptr %ry, i64 %wy_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %wsnap_u, ptr %ru, i64 %wc_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %wsnap_v, ptr %rv, i64 %wc_sz64, i1 false)
  br label %tloop_pre
tloop_pre:
  %ref_y = phi ptr [ %wsnap, %mt_snap ], [ %py, %mt ]
  %ref_u = phi ptr [ %wsnap_u, %mt_snap ], [ %pu, %mt ]
  %ref_v = phi ptr [ %wsnap_v, %mt_snap ], [ %pv, %mt ]
  br label %tloop
tloop:
  %ti = phi i32 [ 0, %tloop_pre ], [ %ti_n, %tbody ]
  %toff = phi i32 [ %hdr_sz, %tloop_pre ], [ %toff_n, %tbody ]
  %tdone = icmp sge i32 %ti, %ntiles
  br i1 %tdone, label %done, label %tbody
tbody:
  %tlo0 = shl i32 %ti, 2
  %tlo = add i32 4, %tlo0
  %p_tl = getelementptr inbounds i8, ptr %pay, i32 %tlo
  %tlen32 = load i32, ptr %p_tl, align 1
  %tlen64 = zext i32 %tlen32 to i64
  %tib = getelementptr inbounds i8, ptr %pay, i32 %toff
  %toff_n = add i32 %toff, %tlen32
  %ty0 = mul i32 %ti, %step_h
  %ty1_0 = add i32 %ty0, %step_h
  %ty1_lt = icmp slt i32 %ty1_0, %h
  %ty1 = select i1 %ty1_lt, i32 %ty1_0, i32 %h
  %th = sub i32 %ty1, %ty0
  %ty_off = mul i32 %ty0, %w
  %tcy0 = lshr i32 %ty0, 1
  %tc_off = mul i32 %tcy0, %cw32
  %td_y = getelementptr inbounds i8, ptr %ry, i32 %ty_off
  %td_u = getelementptr inbounds i8, ptr %ru, i32 %tc_off
  %td_v = getelementptr inbounds i8, ptr %rv, i32 %tc_off
  %_trc = call i32 @av2_qt_decode_yuv420_tile_ref(ptr %tib, i64 %tlen64, ptr %td_y, ptr %td_u, ptr %td_v, ptr %ref_y, ptr %ref_u, ptr %ref_v, ptr %gy, ptr %gu, ptr %gv, i32 %w, i32 %th, i32 %h, i32 %ty0)
  %ti_n = add i32 %ti, 1
  br label %tloop
done:
  %q_off = add i32 %hdr_sz, 1
  %p_t0_q = getelementptr inbounds i8, ptr %pay, i32 %q_off
  %t0_q8 = load i8, ptr %p_t0_q, align 1
  %t0_q = zext i8 %t0_q8 to i32
  call void @av2_qt_deblock_tile_seams(ptr %ry, ptr %ru, ptr %rv, i32 %w, i32 %h, i32 %step_h, i32 %t0_q)
  call void @av2_qt_cdef_luma_plane(ptr %ry, i32 %w, i32 %h, i32 %t0_q)
  %toff64 = zext i32 %toff to i64
  %lr_end_chk = add i64 %toff64, 2
  %has_lr = icmp ule i64 %lr_end_chk, %psz64
  br i1 %has_lr, label %do_lr, label %ret_ok
do_lr:
  %p_lr_hdr = getelementptr inbounds i8, ptr %pay, i32 %toff
  %lr_len16 = load i16, ptr %p_lr_hdr, align 1
  %lr_len = zext i16 %lr_len16 to i64
  %lr_pay_off = add i32 %toff, 2
  %p_lr_pay = getelementptr inbounds i8, ptr %pay, i32 %lr_pay_off
  call void @av2_qt_wiener_dec_luma(ptr %p_lr_pay, i64 %lr_len, ptr %ry, i32 %w, i32 %h)
  br label %ret_ok
ret_ok:
  ret i32 0
}

define internal i32 @wasm_av2_dec_payload(
    ptr %pay, i64 %psz64,
    ptr %ry, ptr %ru, ptr %rv,
    ptr %gy, ptr %gu, ptr %gv,
    i32 %w, i32 %h) {
entry:
  %rc = call i32 @wasm_av2_dec_payload_prev(ptr %pay, i64 %psz64, ptr %ry, ptr %ru, ptr %rv, ptr %ry, ptr %ru, ptr %rv, ptr %gy, ptr %gu, ptr %gv, i32 %w, i32 %h)
  ret i32 %rc
}

; Decode frame `frame_idx` of the opened av02 MP4 directly into caller's Y, U, V 8-bit planes
define i32 @ironav2_wasm_av2_mp4_decode_frame(i32 %frame_idx, ptr %y_out, ptr %u_out, ptr %v_out) {
entry:
  %ictx = load ptr, ptr @wasm_av2_ictx, align 4
  %mp4  = load ptr, ptr @wasm_av2_mp4_buf, align 4
  %offs = load ptr, ptr @wasm_av2_offs, align 4
  %szs  = load ptr, ptr @wasm_av2_szs, align 4
  %nf   = load i32, ptr @wasm_av2_nframes, align 4
  %w    = load i32, ptr @wasm_av2_w, align 4
  %ok_i = icmp ne ptr %ictx, null
  %ok_l = icmp sge i32 %frame_idx, 0
  %ok_h = icmp slt i32 %frame_idx, %nf
  %ok0  = and i1 %ok_i, %ok_l
  %ok   = and i1 %ok0, %ok_h
  br i1 %ok, label %dec, label %fail

dec:
  %fi64 = zext i32 %frame_idx to i64
  %poff = getelementptr inbounds i64, ptr %offs, i64 %fi64
  %psz  = getelementptr inbounds i32, ptr %szs, i64 %fi64
  %off  = load i64, ptr %poff, align 8
  %sz32 = load i32, ptr %psz, align 4
  %off32 = trunc i64 %off to i32
  %tu   = getelementptr inbounds i8, ptr %mp4, i32 %off32
  %sz64 = zext i32 %sz32 to i64
  %ge12 = icmp uge i32 %sz32, 12
  br i1 %ge12, label %chk_av2i, label %dec_avm

chk_av2i:
  %mgc = load i32, ptr %tu, align 1
  %is_av2i = icmp eq i32 %mgc, 1228035649 ; "AV2I" LE
  br i1 %is_av2i, label %dec_av2i, label %chk_av2b

chk_av2b:
  %is_av2b = icmp eq i32 %mgc, 1110595137 ; "AV2B" LE (Hierarchical B-frame Temporal Unit)
  br i1 %is_av2b, label %dec_av2b, label %dec_avm

dec_av2b:
  call void @wasm_reset_scratch()
  %hb = load i32, ptr @wasm_av2_h, align 4
  %dpb_b = load ptr, ptr @wasm_av2_dpb, align 4
  %yb_sz = mul i32 %w, %hb
  %uvb_wa = add i32 %w, 1
  %uvb_wb = ashr i32 %uvb_wa, 1
  %uvb_ha = add i32 %hb, 1
  %uvb_hb = ashr i32 %uvb_ha, 1
  %uvb_sz = mul i32 %uvb_wb, %uvb_hb
  %uvb_sz2 = shl i32 %uvb_sz, 1
  %fb_sz = add i32 %yb_sz, %uvb_sz2
  %fb_sz64 = zext i32 %fb_sz to i64
  %p_nops = getelementptr inbounds i8, ptr %tu, i32 8
  %p_shs  = getelementptr inbounds i8, ptr %tu, i32 9
  %p_prom = getelementptr inbounds i8, ptr %tu, i32 10
  %nops8 = load i8, ptr %p_nops, align 1
  %shs8  = load i8, ptr %p_shs,  align 1
  %prom8 = load i8, ptr %p_prom, align 1
  %nops  = zext i8 %nops8 to i32
  %shs   = zext i8 %shs8  to i32
  %prom  = zext i8 %prom8 to i32
  br label %av2b_loop

av2b_loop:
  %op_i = phi i32 [ 0, %dec_av2b ], [ %op_in, %av2b_next ]
  %b_off = phi i32 [ 12, %dec_av2b ], [ %b_off_n, %av2b_next ]
  %op_done = icmp sge i32 %op_i, %nops
  br i1 %op_done, label %av2b_show, label %av2b_body

av2b_body:
  %p_ds = getelementptr inbounds i8, ptr %tu, i32 %b_off
  %o1 = add i32 %b_off, 1
  %o2 = add i32 %b_off, 2
  %o4 = add i32 %b_off, 4
  %o8 = add i32 %b_off, 8
  %p_r0 = getelementptr inbounds i8, ptr %tu, i32 %o1
  %p_r1 = getelementptr inbounds i8, ptr %tu, i32 %o2
  %p_pl = getelementptr inbounds i8, ptr %tu, i32 %o4
  %ds8 = load i8, ptr %p_ds, align 1
  %r08 = load i8, ptr %p_r0, align 1
  %r18 = load i8, ptr %p_r1, align 1
  %plen32 = load i32, ptr %p_pl, align 1
  %ds = zext i8 %ds8 to i32
  %r0 = zext i8 %r08 to i32
  %r1 = zext i8 %r18 to i32
  %plen64 = zext i32 %plen32 to i64
  %b_pay = getelementptr inbounds i8, ptr %tu, i32 %o8
  %b_off_n = add i32 %o8, %plen32

  %ds_off = mul i32 %ds, %fb_sz
  %ds_y = getelementptr inbounds i8, ptr %dpb_b, i32 %ds_off
  %ds_u = getelementptr inbounds i8, ptr %ds_y, i32 %yb_sz
  %ds_v = getelementptr inbounds i8, ptr %ds_u, i32 %uvb_sz

  %r0_valid = icmp ne i32 %r0, 255
  %r0_diff  = icmp ne i32 %r0, %ds
  %do_cp_r0 = and i1 %r0_valid, %r0_diff
  br i1 %do_cp_r0, label %av2b_cp_r0, label %av2b_prep_r1

av2b_cp_r0:
  %r0_off = mul i32 %r0, %fb_sz
  %r0_y = getelementptr inbounds i8, ptr %dpb_b, i32 %r0_off
  call void @llvm.memcpy.p0.p0.i64(ptr %ds_y, ptr %r0_y, i64 %fb_sz64, i1 false)
  br label %av2b_prep_r1

av2b_prep_r1:
  %r1_valid = icmp ne i32 %r1, 255
  %r1_off = mul i32 %r1, %fb_sz
  %r1_y0 = getelementptr inbounds i8, ptr %dpb_b, i32 %r1_off
  %r1_u0 = getelementptr inbounds i8, ptr %r1_y0, i32 %yb_sz
  %r1_v0 = getelementptr inbounds i8, ptr %r1_u0, i32 %uvb_sz
  %r1_y = select i1 %r1_valid, ptr %r1_y0, ptr null
  %r1_u = select i1 %r1_valid, ptr %r1_u0, ptr null
  %r1_v = select i1 %r1_valid, ptr %r1_v0, ptr null
  %_brc = call i32 @wasm_av2_dec_payload(ptr %b_pay, i64 %plen64, ptr %ds_y, ptr %ds_u, ptr %ds_v, ptr %r1_y, ptr %r1_u, ptr %r1_v, i32 %w, i32 %hb)
  br label %av2b_next

av2b_next:
  %op_in = add i32 %op_i, 1
  br label %av2b_loop

av2b_show:
  %sh_off = mul i32 %shs, %fb_sz
  %sh_y = getelementptr inbounds i8, ptr %dpb_b, i32 %sh_off
  %sh_u = getelementptr inbounds i8, ptr %sh_y, i32 %yb_sz
  %sh_v = getelementptr inbounds i8, ptr %sh_u, i32 %uvb_sz
  %yb_sz64 = zext i32 %yb_sz to i64
  %uvb_sz64 = zext i32 %uvb_sz to i64
  call void @llvm.memcpy.p0.p0.i64(ptr %y_out, ptr %sh_y, i64 %yb_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %u_out, ptr %sh_u, i64 %uvb_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %v_out, ptr %sh_v, i64 %uvb_sz64, i1 false)
  %do_prom = icmp ne i32 %prom, 255
  br i1 %do_prom, label %av2b_prom, label %av2b_ret

av2b_prom:
  %psrc = lshr i32 %prom, 4
  %pdst = and i32 %prom, 15
  %psrc_off = mul i32 %psrc, %fb_sz
  %pdst_off = mul i32 %pdst, %fb_sz
  %psrc_p = getelementptr inbounds i8, ptr %dpb_b, i32 %psrc_off
  %pdst_p = getelementptr inbounds i8, ptr %dpb_b, i32 %pdst_off
  call void @llvm.memcpy.p0.p0.i64(ptr %pdst_p, ptr %psrc_p, i64 %fb_sz64, i1 false)
  br label %av2b_ret

av2b_ret:
  ret i32 0

dec_av2i:
  call void @wasm_reset_scratch()
  %h    = load i32, ptr @wasm_av2_h, align 4
  %dpb  = load ptr, ptr @wasm_av2_dpb, align 4
  %y_sz = mul i32 %w, %h
  %uv_w_a = add i32 %w, 1
  %uv_w_b = ashr i32 %uv_w_a, 1
  %uv_h_a = add i32 %h, 1
  %uv_h_b = ashr i32 %uv_h_a, 1
  %uv_sz = mul i32 %uv_w_b, %uv_h_b
  %uv_sz2 = shl i32 %uv_sz, 1
  %frm_sz_g = add i32 %y_sz, %uv_sz2
  %y_sz64  = zext i32 %y_sz to i64
  %uv_sz64 = zext i32 %uv_sz to i64
  %fsz64   = zext i32 %frm_sz_g to i64

  ; 4-slot O(1) DPB map (matches gst_ironav2.ll bit-for-bit)
  %smap0 = load i32, ptr @wasm_av2_smap, align 4
  %smap_z = icmp eq i32 %smap0, 0
  %smap = select i1 %smap_z, i32 228, i32 %smap0
  %s_last = and i32 %smap, 3
  %s_g0   = lshr i32 %smap, 2
  %s_gold = and i32 %s_g0, 3
  %s_f0   = lshr i32 %smap, 4
  %s_fut  = and i32 %s_f0, 3
  %s_l0   = lshr i32 %smap, 6
  %s_l2   = and i32 %s_l0, 3

  %off_last = mul i32 %s_last, %frm_sz_g
  %off_gold = mul i32 %s_gold, %frm_sz_g
  %off_fut  = mul i32 %s_fut,  %frm_sz_g
  %off_l2   = mul i32 %s_l2,   %frm_sz_g

  %ry_w   = getelementptr inbounds i8, ptr %dpb, i32 %off_last
  %ru_w   = getelementptr inbounds i8, ptr %ry_w, i32 %y_sz
  %rv_w   = getelementptr inbounds i8, ptr %ru_w, i32 %uv_sz
  %gy_w   = getelementptr inbounds i8, ptr %dpb, i32 %off_gold
  %gu_w   = getelementptr inbounds i8, ptr %gy_w, i32 %y_sz
  %gv_w   = getelementptr inbounds i8, ptr %gu_w, i32 %uv_sz
  %fy_w   = getelementptr inbounds i8, ptr %dpb, i32 %off_fut
  %fu_w   = getelementptr inbounds i8, ptr %fy_w, i32 %y_sz
  %fv_w   = getelementptr inbounds i8, ptr %fu_w, i32 %uv_sz
  %l2y_w  = getelementptr inbounds i8, ptr %dpb, i32 %off_l2
  %l2u_w  = getelementptr inbounds i8, ptr %l2y_w, i32 %y_sz
  %l2v_w  = getelementptr inbounds i8, ptr %l2u_w, i32 %uv_sz

  %p_wfl8 = getelementptr inbounds i8, ptr %tu, i32 8
  %wfl8 = load i8, ptr %p_wfl8, align 1
  %wfl = zext i8 %wfl8 to i32
  %w_se_b = and i32 %wfl, 32
  %w_is_se = icmp ne i32 %w_se_b, 0
  br i1 %w_is_se, label %av2i_show_existing, label %av2i_chk_sf

av2i_show_existing:
  ; SHOW_EXISTING_FRAME (flags & 0x20): O(1) DPB rotation
  %wns_g = shl i32 %s_gold, 2
  %wns_f = shl i32 %s_l2, 4
  %wns_2 = shl i32 %s_last, 6
  %wns0  = or i32 %s_fut, %wns_g
  %wns1  = or i32 %wns0, %wns_f
  %wns_m = or i32 %wns1, %wns_2
  store i32 %wns_m, ptr @wasm_av2_smap, align 4
  %wse_rf = and i32 %wfl, 4
  %wse_ug = icmp ne i32 %wse_rf, 0
  br i1 %wse_ug, label %av2i_se_gold, label %av2i_se_out
av2i_se_gold:
  call void @llvm.memcpy.p0.p0.i64(ptr %gy_w, ptr %fy_w, i64 %fsz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %ry_w, ptr %fy_w, i64 %fsz64, i1 false)
  br label %av2i_se_out
av2i_se_out:
  call void @llvm.memcpy.p0.p0.i64(ptr %y_out, ptr %fy_w, i64 %y_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %u_out, ptr %fu_w, i64 %uv_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %v_out, ptr %fv_w, i64 %uv_sz64, i1 false)
  ret i32 0

av2i_chk_sf:
  %w_sf_b = and i32 %wfl, 8
  %w_is_sf = icmp ne i32 %w_sf_b, 0
  br i1 %w_is_sf, label %av2i_superframe, label %av2i_single_frame

av2i_superframe:
  ; SUPERFRAME (flags & 0x08): [12-byte AV2I | u32 p2_len | P2 payload | B1 payload]
  %p_p2l = getelementptr inbounds i8, ptr %tu, i32 12
  %p2_len32 = load i32, ptr %p_p2l, align 1
  %p2_len64 = zext i32 %p2_len32 to i64
  %p2_end32 = add i32 16, %p2_len32
  %p2_end64 = zext i32 %p2_end32 to i64
  %p2_pay = getelementptr inbounds i8, ptr %tu, i32 16
  %b1_pay = getelementptr inbounds i8, ptr %tu, i32 %p2_end32
  %b1_len64 = sub i64 %sz64, %p2_end64
  ; 1. Decode P2 into FUTURE slot reading prev=LAST, gold=GOLDEN, last2=LAST2
  call void @av2_qt_set_dec_last2(ptr %l2y_w, ptr %l2u_w, ptr %l2v_w)
  %rc_p2w = call i32 @wasm_av2_dec_payload_prev(ptr %p2_pay, i64 %p2_len64, ptr %fy_w, ptr %fu_w, ptr %fv_w, ptr %ry_w, ptr %ru_w, ptr %rv_w, ptr %gy_w, ptr %gu_w, ptr %gv_w, i32 %w, i32 %h)
  call void @av2_qt_set_dec_last2(ptr null, ptr null, ptr null)
  ; 2. Decode B1 directly into (y_out, u_out, v_out) reading prev=LAST, gold=FUTURE
  %rc_b1w = call i32 @wasm_av2_dec_payload_prev(ptr %b1_pay, i64 %b1_len64, ptr %y_out, ptr %u_out, ptr %v_out, ptr %ry_w, ptr %ru_w, ptr %rv_w, ptr %fy_w, ptr %fu_w, ptr %fv_w, i32 %w, i32 %h)
  ret i32 %rc_b1w

av2i_single_frame:
  %pay   = getelementptr inbounds i8, ptr %tu, i32 12
  %psz64 = sub i64 %sz64, 12
  %qrc = call i32 @wasm_av2_dec_payload_prev(ptr %pay, i64 %psz64, ptr %ry_w, ptr %ru_w, ptr %rv_w, ptr %ry_w, ptr %ru_w, ptr %rv_w, ptr %gy_w, ptr %gu_w, ptr %gv_w, i32 %w, i32 %h)
  %w_is_k = icmp eq i32 %wfl, 0
  %w_rf = and i32 %wfl, 4
  %w_has_rf = icmp ne i32 %w_rf, 0
  %w_upd_g = or i1 %w_is_k, %w_has_rf
  br i1 %w_upd_g, label %av2i_upd_gold, label %av2i_out
av2i_upd_gold:
  call void @llvm.memcpy.p0.p0.i64(ptr %gy_w, ptr %ry_w, i64 %fsz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %l2y_w, ptr %ry_w, i64 %fsz64, i1 false)
  br label %av2i_out
av2i_out:
  call void @llvm.memcpy.p0.p0.i64(ptr %y_out, ptr %ry_w, i64 %y_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %u_out, ptr %ru_w, i64 %uv_sz64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %v_out, ptr %rv_w, i64 %uv_sz64, i1 false)
  ret i32 %qrc

dec_avm:
  %uw0  = add i32 %w, 1
  %uv_w = ashr i32 %uw0, 1
  %dw_p = alloca i32, align 4
  %dh_p = alloca i32, align 4
  %rc   = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %tu, i64 %sz64, ptr %y_out, ptr %u_out, ptr %v_out, i32 %w, i32 %uv_w, ptr %dw_p, ptr %dh_p)
  ret i32 %rc

fail:
  ret i32 -1
}

; Direct temporal-unit decode for WebCodecs EncodedVideoChunk
define i32 @ironav2_wasm_av2_mp4_decode_tu(ptr %tu, i32 %tu_len, ptr %y_out, ptr %u_out, ptr %v_out, i32 %y_stride, i32 %uv_stride) {
entry:
  %ictx = load ptr, ptr @wasm_av2_ictx, align 4
  %ok_i = icmp ne ptr %ictx, null
  br i1 %ok_i, label %dec, label %fail
dec:
  %sz64 = zext i32 %tu_len to i64
  %dw_p = alloca i32, align 4
  %dh_p = alloca i32, align 4
  %rc   = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %tu, i64 %sz64, ptr %y_out, ptr %u_out, ptr %v_out, i32 %y_stride, i32 %uv_stride, ptr %dw_p, ptr %dh_p)
  ret i32 %rc
fail:
  ret i32 -1
}
