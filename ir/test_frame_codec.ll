; IronAV2 — Pure LLVM IR End-to-End Test for Arbitrary-Resolution (W x H) MSAC AV2 Codec
; Encodes & decodes a full CIF 352x288 (101,376 px, 6,336 4x4 blocks) frame using
; AV2-exact 15-bit MSAC + Level-Map TXB + 23-field FrameHdr + In-Loop Deblocking!

declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @printf(ptr, ...)
declare i64 @av2_encode_frame_wx_h_msac(ptr, i32, i32, i32, i32, ptr, i64)
declare i32 @av2_decode_frame_wx_h_msac(ptr, i64, ptr, ptr, ptr)
declare i64 @av2_encode_yuv420_wx_h_msac(ptr, ptr, ptr, i32, i32, i32, ptr, i64)
declare i32 @av2_decode_yuv420_wx_h_msac(ptr, ptr, ptr, ptr, ptr, ptr)
declare i64 @av2_encode_b_frame_wx_h_msac(ptr, ptr, ptr, i32, i32, i32, ptr, i64)
declare i32 @av2_decode_b_frame_wx_h_msac(ptr, i64, ptr, ptr, i32, i32, i32, ptr)

@.str.pass = private unnamed_addr constant [83 x i8] c"[PASS] test_frame_codec: CIF %dx%d MSAC+TXB+DBF OK! (%lld B / 101376 B, MSE=%.2f)\0A\00"
@.str.fail = private unnamed_addr constant [58 x i8] c"[FAIL] test_frame_codec: err rc=%d w=%d h=%d nbytes=%lld\0A\00"

define i32 @main() {
entry:
  ; CIF 352 x 288 = 101,376 pixels
  %src = call ptr @malloc(i64 405504)
  %rec = call ptr @malloc(i64 405504)
  %obu = call ptr @malloc(i64 262144)
  %dw = alloca i32, align 4
  %dh = alloca i32, align 4
  br label %init_y

init_y:
  %y = phi i32 [ 0, %entry ], [ %yn, %init_ye ]
  %yb = mul i32 %y, 352
  br label %init_x

init_x:
  %x = phi i32 [ 0, %init_y ], [ %xn, %init_x ]
  %xs = lshr i32 %x, 1
  %ys = lshr i32 %y, 2
  %sum = add i32 %xs, %ys
  %val = add i32 %sum, 16
  %idx = add i32 %yb, %x
  %ps = getelementptr inbounds i32, ptr %src, i32 %idx
  store i32 %val, ptr %ps, align 4
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, 352
  br i1 %xc, label %init_x, label %init_ye

init_ye:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, 288
  br i1 %yc, label %init_y, label %run

run:
  %nbytes = call i64 @av2_encode_frame_wx_h_msac(ptr %src, i32 352, i32 288, i32 64, i32 8, ptr %obu, i64 262144)
  %rc = call i32 @av2_decode_frame_wx_h_msac(ptr %obu, i64 %nbytes, ptr %rec, ptr %dw, ptr %dh)
  br label %sse_l

sse_l:
  %i = phi i32 [ 0, %run ], [ %in, %sse_l ]
  %sse = phi i64 [ 0, %run ], [ %sse_n, %sse_l ]
  %p1 = getelementptr inbounds i32, ptr %src, i32 %i
  %p2 = getelementptr inbounds i32, ptr %rec, i32 %i
  %v1 = load i32, ptr %p1, align 4
  %v2 = load i32, ptr %p2, align 4
  %d = sub i32 %v1, %v2
  %d64 = sext i32 %d to i64
  %d2 = mul i64 %d64, %d64
  %sse_n = add i64 %sse, %d2
  %in = add i32 %i, 1
  %sc = icmp slt i32 %in, 101376
  br i1 %sc, label %sse_l, label %chk

chk:
  %w = load i32, ptr %dw, align 4
  %h = load i32, ptr %dh, align 4
  %ok1 = icmp eq i32 %rc, 0
  %ok2 = icmp eq i32 %w, 352
  %ok3 = icmp eq i32 %h, 288
  %ok4 = icmp ult i64 %nbytes, 30000 ; > 3.3x compression on CIF!
  %ok5 = icmp ult i64 %sse_n, 2000000 ; MSE < 20
  %a12 = and i1 %ok1, %ok2
  %a34 = and i1 %ok3, %ok4
  %a14 = and i1 %a12, %a34
  %ok = and i1 %a14, %ok5
  call void @free(ptr %src)
  call void @free(ptr %rec)
  call void @free(ptr %obu)
  br i1 %ok, label %test_yuv_b, label %fail

test_yuv_b:
  ; 2. 64x64 3-Plane YUV 4:2:0 (Y=64x64, U=32x32, V=32x32) + CDEF/PC-Wiener LR + OPFL B-Frame
  %sy = call ptr @malloc(i64 16384)
  %su = call ptr @malloc(i64 4096)
  %sv = call ptr @malloc(i64 4096)
  %ry = call ptr @malloc(i64 16384)
  %ru = call ptr @malloc(i64 4096)
  %rv = call ptr @malloc(i64 4096)
  %by_out = call ptr @malloc(i64 16384)
  %ybuf = call ptr @malloc(i64 65536)
  %bbuf = call ptr @malloc(i64 32768)
  br label %y64_l
y64_l:
  %yi = phi i32 [ 0, %test_yuv_b ], [ %yin, %y64_l ]
  %yx = and i32 %yi, 63
  %yy = lshr i32 %yi, 6
  %yv = add i32 %yx, %yy
  %yv2 = add i32 %yv, 40
  %py = getelementptr inbounds i32, ptr %sy, i32 %yi
  store i32 %yv2, ptr %py, align 4
  %yin = add i32 %yi, 1
  %yc64 = icmp slt i32 %yin, 4096
  br i1 %yc64, label %y64_l, label %uv32_l
uv32_l:
  %ui = phi i32 [ 0, %y64_l ], [ %uin, %uv32_l ]
  %pu = getelementptr inbounds i32, ptr %su, i32 %ui
  %pv = getelementptr inbounds i32, ptr %sv, i32 %ui
  store i32 120, ptr %pu, align 4
  store i32 136, ptr %pv, align 4
  %uin = add i32 %ui, 1
  %uc32 = icmp slt i32 %uin, 1024
  br i1 %uc32, label %uv32_l, label %run_yuv_b
run_yuv_b:
  %ylen = call i64 @av2_encode_yuv420_wx_h_msac(ptr %sy, ptr %su, ptr %sv, i32 64, i32 64, i32 64, ptr %ybuf, i64 65536)
  %yw = alloca i32, align 4
  %yh = alloca i32, align 4
  %yrc = call i32 @av2_decode_yuv420_wx_h_msac(ptr %ybuf, ptr %ry, ptr %ru, ptr %rv, ptr %yw, ptr %yh)
  %blen = call i64 @av2_encode_b_frame_wx_h_msac(ptr %sy, ptr %ry, ptr %ry, i32 64, i32 64, i32 64, ptr %bbuf, i64 32768)
  %brc = call i32 @av2_decode_b_frame_wx_h_msac(ptr %bbuf, i64 %blen, ptr %ry, ptr %ry, i32 64, i32 64, i32 64, ptr %by_out)
  %vyw = load i32, ptr %yw, align 4
  %vyh = load i32, ptr %yh, align 4
  %yok1 = icmp eq i32 %yrc, 0
  %yok2 = icmp eq i32 %brc, 0
  %yok3 = icmp eq i32 %vyw, 64
  %yok4 = icmp eq i32 %vyh, 64
  %yok5 = icmp ult i64 %blen, %ylen ; B-frame strictly smaller than I-frame!
  %ya1 = and i1 %yok1, %yok2
  %ya2 = and i1 %yok3, %yok4
  %ya3 = and i1 %ya1, %ya2
  %yok = and i1 %ya3, %yok5
  call void @free(ptr %sy)
  call void @free(ptr %su)
  call void @free(ptr %sv)
  call void @free(ptr %ry)
  call void @free(ptr %ru)
  call void @free(ptr %rv)
  call void @free(ptr %by_out)
  call void @free(ptr %ybuf)
  call void @free(ptr %bbuf)
  br i1 %yok, label %pass, label %fail

pass:
  %sse_f = sitofp i64 %sse_n to double
  %mse = fdiv double %sse_f, 101376.0
  %_p = call i32 (ptr, ...) @printf(ptr @.str.pass, i32 %w, i32 %h, i64 %nbytes, double %mse)
  ret i32 0

fail:
  %_f = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %rc, i32 %w, i32 %h, i64 %nbytes)
  ret i32 1
}
