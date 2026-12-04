; IronAV2 — Pure LLVM 23 IR WebAssembly (wasm32) WebCodecs Decoder Runtime
; Zero C, zero libc, zero WASI: exports linear-memory allocator and full
; 3-plane YUV 4:2:0 AV2 MSAC + Level-Map TXB + Intra + IDCT + DBF + CDEF/LR
; decoder with integrated BT.601 YUV420 -> RGBA8888 conversion for W3C VideoFrame.
; 100% pure LLVM 23 IR.

@wasm_io_heap  = internal global [8388608 x i8] zeroinitializer, align 16
@wasm_io_pos   = internal global i32 0, align 4
@wasm_tmp_heap = internal global [8388608 x i8] zeroinitializer, align 16
@wasm_tmp_pos  = internal global i32 0, align 4

declare i32 @av2_decode_frame_wx_h_msac(ptr, i64, ptr, ptr, ptr)
declare void @av2_inloop_cdef_lr_frame(ptr, i32, i32, i32)

; Bump allocator for internal codec scratch buffers (satisfies @malloc/@free in wasm32)
define ptr @malloc(i64 %sz) {
entry:
  %sz32 = trunc i64 %sz to i32
  %sz_a = add i32 %sz32, 15
  %sz_al = and i32 %sz_a, -16
  %pos = load i32, ptr @wasm_tmp_pos, align 4
  %next = add i32 %pos, %sz_al
  store i32 %next, ptr @wasm_tmp_pos, align 4
  %p = getelementptr inbounds [8388608 x i8], ptr @wasm_tmp_heap, i32 0, i32 %pos
  ret ptr %p
}

define void @free(ptr %p) {
entry:
  ret void
}

; Exported persistent I/O buffer allocator for WebCodecs JS host
define ptr @ironav2_wasm_alloc(i32 %sz) {
entry:
  %sz_a = add i32 %sz, 15
  %sz_al = and i32 %sz_a, -16
  %pos = load i32, ptr @wasm_io_pos, align 4
  %next = add i32 %pos, %sz_al
  store i32 %next, ptr @wasm_io_pos, align 4
  %p = getelementptr inbounds [8388608 x i8], ptr @wasm_io_heap, i32 0, i32 %pos
  ret ptr %p
}

define void @ironav2_wasm_reset_io() {
entry:
  store i32 0, ptr @wasm_io_pos, align 4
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

; Decode 3-plane YUV 4:2:0 IronAV2 OBU frame -> packed RGBA8888 (for W3C VideoFrame)
; in_buf layout: [i64 ly][i64 lu][i64 lv][Y OBU][U OBU][V OBU]
define i32 @ironav2_wasm_decode_yuv420_rgba(
    ptr %in_buf, ptr %out_rgba, ptr %out_w, ptr %out_h, i32 %apply_cdef_lr) {
entry:
  ; Reset per-frame scratch allocator
  store i32 0, ptr @wasm_tmp_pos, align 4

  %h0 = getelementptr inbounds i64, ptr %in_buf, i64 0
  %h1 = getelementptr inbounds i64, ptr %in_buf, i64 1
  %h2 = getelementptr inbounds i64, ptr %in_buf, i64 2
  %ly = load i64, ptr %h0, align 8
  %lu = load i64, ptr %h1, align 8
  %lv = load i64, ptr %h2, align 8

  ; Allocate scratch Y, U, V planes (supports up to 960x540 = 518,400 px -> 2.07 MB Y + 0.52 MB U + 0.52 MB V)
  %y_buf = call ptr @malloc(i64 2097152)
  %u_buf = call ptr @malloc(i64 524288)
  %v_buf = call ptr @malloc(i64 524288)
  %cw = alloca i32, align 4
  %ch = alloca i32, align 4

  %p_y = getelementptr inbounds i8, ptr %in_buf, i64 24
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
  %c_stride = lshr i32 %w, 1
  br label %row_l

row_l:
  %y = phi i32 [ 0, %yuv_start ], [ %yn, %row_e ]
  %y_row = mul i32 %y, %w
  %cy = lshr i32 %y, 1
  %c_row = mul i32 %cy, %c_stride
  br label %col_l

col_l:
  %x = phi i32 [ 0, %row_l ], [ %xn, %col_l ]
  %yi = add i32 %y_row, %x
  %cx = lshr i32 %x, 1
  %ci = add i32 %c_row, %cx

  %py = getelementptr inbounds i32, ptr %y_buf, i32 %yi
  %pu = getelementptr inbounds i32, ptr %u_buf, i32 %ci
  %pv = getelementptr inbounds i32, ptr %v_buf, i32 %ci
  %yv = load i32, ptr %py, align 4
  %uv = load i32, ptr %pu, align 4
  %vv = load i32, ptr %pv, align 4

  ; BT.601 studio-swing YUV -> RGB
  %c0 = sub i32 %yv, 16
  %d0 = sub i32 %uv, 128
  %e0 = sub i32 %vv, 128
  %c298 = mul i32 %c0, 298

  %r0 = mul i32 %e0, 409
  %r1 = add i32 %c298, %r0
  %r2 = add i32 %r1, 128
  %r3 = ashr i32 %r2, 8
  %r = call i32 @wc_clamp255(i32 %r3)

  %g0 = mul i32 %d0, 100
  %g1 = mul i32 %e0, 208
  %g2 = sub i32 %c298, %g0
  %g3 = sub i32 %g2, %g1
  %g4 = add i32 %g3, 128
  %g5 = ashr i32 %g4, 8
  %g = call i32 @wc_clamp255(i32 %g5)

  %b0 = mul i32 %d0, 516
  %b1 = add i32 %c298, %b0
  %b2 = add i32 %b1, 128
  %b3 = ashr i32 %b2, 8
  %b = call i32 @wc_clamp255(i32 %b3)

  ; Pack little-endian RGBA8888: R | (G<<8) | (B<<16) | (255<<24)
  %gs = shl i32 %g, 8
  %bs = shl i32 %b, 16
  %rg = or i32 %r, %gs
  %rgb = or i32 %rg, %bs
  %rgba = or i32 %rgb, -16777216

  %po = getelementptr inbounds i32, ptr %out_rgba, i32 %yi
  store i32 %rgba, ptr %po, align 4

  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %col_l, label %row_e

row_e:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %row_l, label %done

done:
  ret i32 0

fail:
  ret i32 -1
}
