; Quick native ARM64 verification test for ir/quadtree_codec.ll
declare i64 @av2_qt_encode_yuv420_frame(ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, i64)
declare i32 @av2_qt_decode_yuv420_frame(ptr, i64, ptr, ptr, ptr, i32, i32)
declare i32 @printf(ptr, ...)

@.fmt = private unnamed_addr constant [63 x i8] c"[test_quadtree] bytes=%llu rc=%d diff_enc_dec=%d mse_src=%.2f\0A\00"

define i32 @main() {
entry:
  %ys = alloca [256 x i8], align 16
  %us = alloca [64 x i8], align 16
  %vs = alloca [64 x i8], align 16
  %rye = alloca [256 x i8], align 16
  %rue = alloca [64 x i8], align 16
  %rve = alloca [64 x i8], align 16
  %ryd = alloca [256 x i8], align 16
  %rud = alloca [64 x i8], align 16
  %rvd = alloca [64 x i8], align 16
  %buf = alloca [4096 x i8], align 16

  br label %init_y
init_y:
  %i = phi i32 [ 0, %entry ], [ %in, %init_y ]
  %y = lshr i32 %i, 4
  %x = and i32 %i, 15
  %v0 = mul i32 %x, 12
  %v1 = mul i32 %y, 4
  %v2 = add i32 %v0, %v1
  %v3 = add i32 %v2, 20
  %b = trunc i32 %v3 to i8
  %p = getelementptr inbounds [256 x i8], ptr %ys, i32 0, i32 %i
  store i8 %b, ptr %p, align 1
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 256
  br i1 %c, label %init_y, label %init_c

init_c:
  %j = phi i32 [ 0, %init_y ], [ %jn, %init_c ]
  %pu = getelementptr inbounds [64 x i8], ptr %us, i32 0, i32 %j
  %pv = getelementptr inbounds [64 x i8], ptr %vs, i32 0, i32 %j
  store i8 128, ptr %pu, align 1
  store i8 128, ptr %pv, align 1
  %jn = add i32 %j, 1
  %cc = icmp slt i32 %jn, 64
  br i1 %cc, label %init_c, label %run

run:
  %nb = call i64 @av2_qt_encode_yuv420_frame(ptr %ys, ptr %us, ptr %vs, ptr %rye, ptr %rue, ptr %rve, i32 16, i32 16, i32 0, i32 24, i32 4, i32 4, ptr %buf, i64 4096)
  %rc = call i32 @av2_qt_decode_yuv420_frame(ptr %buf, i64 %nb, ptr %ryd, ptr %rud, ptr %rvd, i32 16, i32 16)

  br label %chk
chk:
  %k = phi i32 [ 0, %run ], [ %kn, %chk ]
  %diff_ed = phi i32 [ 0, %run ], [ %diff_ed_n, %chk ]
  %sse_s = phi i32 [ 0, %run ], [ %sse_s_n, %chk ]
  %p1 = getelementptr inbounds [256 x i8], ptr %rye, i32 0, i32 %k
  %p2 = getelementptr inbounds [256 x i8], ptr %ryd, i32 0, i32 %k
  %ps = getelementptr inbounds [256 x i8], ptr %ys, i32 0, i32 %k
  %b1 = load i8, ptr %p1, align 1
  %b2 = load i8, ptr %p2, align 1
  %bs = load i8, ptr %ps, align 1
  %v1i = zext i8 %b1 to i32
  %v2i = zext i8 %b2 to i32
  %vsi = zext i8 %bs to i32
  %neq = icmp ne i32 %v1i, %v2i
  %neqi = zext i1 %neq to i32
  %diff_ed_n = add i32 %diff_ed, %neqi
  %ds = sub i32 %vsi, %v2i
  %ds2 = mul i32 %ds, %ds
  %sse_s_n = add i32 %sse_s, %ds2
  %kn = add i32 %k, 1
  %kc = icmp slt i32 %kn, 256
  br i1 %kc, label %chk, label %done

done:
  %sd = sitofp i32 %sse_s_n to double
  %mse = fdiv double %sd, 256.0
  %_p = call i32 (ptr, ...) @printf(ptr @.fmt, i64 %nb, i32 %rc, i32 %diff_ed_n, double %mse)
  %ok = icmp eq i32 %diff_ed_n, 0
  %retv = select i1 %ok, i32 0, i32 1
  ret i32 %retv
}
