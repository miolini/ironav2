; ============================================================================
; IronAV2 — Gate 2 Test: 4-Frame AVM v15.0.0 GOP (I + P + P + P) vs dav2d
;   Generates 4 moving 128x128 YUV 4:2:0 frames (box shifting +3x, +2y/frame),
;   encodes Frame 0 as OBU_CLOSED_LOOP_KF and Frames 1..3 as OBU_REGULAR_FRAME,
;   writes /tmp/ironav2_avm_gop.obu & /tmp/ironav2_avm_gop_rec.yuv for bit-exact
;   verification against official VideoLAN dav2d (--strict 1).
; ============================================================================

declare ptr @malloc(i64)
declare void @free(ptr)
declare ptr @fopen(ptr, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare i32 @printf(ptr, ...)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)

declare i64 @avm_v15_encode_keyframe_obu(
    ptr, ptr, ptr,
    ptr, ptr, ptr,
    i32, i32, i32,
    ptr, i64)

declare i64 @avm_v15_encode_pframe_obu(
    ptr, ptr, ptr,
    ptr, ptr, ptr,
    ptr, ptr, ptr,
    i32, i32, i32, i32,
    ptr, i64)

declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)

@.str_obu = private unnamed_addr constant [26 x i8] c"/tmp/ironav2_avm_gop.obu\00\00"
@.str_rec = private unnamed_addr constant [30 x i8] c"/tmp/ironav2_avm_gop_rec.yuv\00\00"
@.str_dec = private unnamed_addr constant [30 x i8] c"/tmp/ironav2_avm_gop_dec.yuv\00\00"
@.str_wb  = private unnamed_addr constant [3 x i8] c"wb\00"
@.str_fmt = private unnamed_addr constant [56 x i8] c"Frame %d (%s): %lld bytes | Y_MSE=%.2f | DecDiff=%d\0A\00\00\00\00"
@.str_kf  = private unnamed_addr constant [2 x i8] c"I\00"
@.str_pf  = private unnamed_addr constant [2 x i8] c"P\00"

define internal void @gen_moving_frame(ptr %y_buf, ptr %u_buf, ptr %v_buf, i32 %f) {
entry:
  %dx = mul i32 %f, 3
  %dy = mul i32 %f, 2
  %bx0 = add i32 24, %dx
  %bx1 = add i32 88, %dx
  %by0 = add i32 24, %dy
  %by1 = add i32 88, %dy
  br label %gy
gy:
  %y = phi i32 [ 0, %entry ], [ %yn, %gy_e ]
  br label %gx
gx:
  %x = phi i32 [ 0, %gy ], [ %xn, %gx ]
  %sum = add i32 %x, %y
  %grad = lshr i32 %sum, 1
  %c1 = icmp sge i32 %x, %bx0
  %c2 = icmp slt i32 %x, %bx1
  %c3 = icmp sge i32 %y, %by0
  %c4 = icmp slt i32 %y, %by1
  %c12 = and i1 %c1, %c2
  %c34 = and i1 %c3, %c4
  %inb = and i1 %c12, %c34
  %bump = select i1 %inb, i32 60, i32 0
  %v0 = add i32 %grad, %bump
  %v1 = add i32 %v0, 28
  %hi = icmp sgt i32 %v1, 235
  %v2 = select i1 %hi, i32 235, i32 %v1
  %v8 = trunc i32 %v2 to i8
  %row = mul i32 %y, 128
  %off = add i32 %row, %x
  %off64 = zext i32 %off to i64
  %py = getelementptr inbounds i8, ptr %y_buf, i64 %off64
  store i8 %v8, ptr %py, align 1
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, 128
  br i1 %xc, label %gx, label %gy_e
gy_e:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, 128
  br i1 %yc, label %gy, label %guv_i

guv_i:
  br label %guy
guy:
  %uy = phi i32 [ 0, %guv_i ], [ %uyn, %guy_e ]
  br label %gux
gux:
  %ux = phi i32 [ 0, %guy ], [ %uxn, %gux ]
  %uv0 = add i32 %ux, 96
  %uv1 = add i32 %uv0, %f
  %vv0 = sub i32 160, %uy
  %vv1 = sub i32 %vv0, %f
  %uv8 = trunc i32 %uv1 to i8
  %vv8 = trunc i32 %vv1 to i8
  %urow = mul i32 %uy, 64
  %uoff = add i32 %urow, %ux
  %uoff64 = zext i32 %uoff to i64
  %pu = getelementptr inbounds i8, ptr %u_buf, i64 %uoff64
  %pv = getelementptr inbounds i8, ptr %v_buf, i64 %uoff64
  store i8 %uv8, ptr %pu, align 1
  store i8 %vv8, ptr %pv, align 1
  %uxn = add i32 %ux, 1
  %uxc = icmp slt i32 %uxn, 64
  br i1 %uxc, label %gux, label %guy_e
guy_e:
  %uyn = add i32 %uy, 1
  %uyc = icmp slt i32 %uyn, 64
  br i1 %uyc, label %guy, label %done
done:
  ret void
}

define internal double @calc_y_mse(ptr %a, ptr %b) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %in, %loop ]
  %sse = phi i64 [ 0, %entry ], [ %ssen, %loop ]
  %pa = getelementptr inbounds i8, ptr %a, i64 %i
  %pb = getelementptr inbounds i8, ptr %b, i64 %i
  %va = load i8, ptr %pa, align 1
  %vb = load i8, ptr %pb, align 1
  %ia = zext i8 %va to i64
  %ib = zext i8 %vb to i64
  %df = sub i64 %ia, %ib
  %d2 = mul i64 %df, %df
  %ssen = add i64 %sse, %d2
  %in = add i64 %i, 1
  %c = icmp slt i64 %in, 16384
  br i1 %c, label %loop, label %done
done:
  %f = sitofp i64 %ssen to double
  %mse = fdiv double %f, 16384.0
  ret double %mse
}

define internal i32 @count_diffs(ptr %a, ptr %b, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %in, %loop ]
  %d = phi i32 [ 0, %entry ], [ %dn, %loop ]
  %pa = getelementptr inbounds i8, ptr %a, i64 %i
  %pb = getelementptr inbounds i8, ptr %b, i64 %i
  %va = load i8, ptr %pa, align 1
  %vb = load i8, ptr %pb, align 1
  %neq = icmp ne i8 %va, %vb
  %inc = zext i1 %neq to i32
  %dn = add i32 %d, %inc
  %in = add i64 %i, 1
  %c = icmp slt i64 %in, %n
  br i1 %c, label %loop, label %done
done:
  ret i32 %dn
}

define i32 @main() {
entry:
  %src_y = call ptr @malloc(i64 16384)
  %src_u = call ptr @malloc(i64 4096)
  %src_v = call ptr @malloc(i64 4096)
  %ref_y = call ptr @malloc(i64 16384)
  %ref_u = call ptr @malloc(i64 4096)
  %ref_v = call ptr @malloc(i64 4096)
  %rec_y = call ptr @malloc(i64 16384)
  %rec_u = call ptr @malloc(i64 4096)
  %rec_v = call ptr @malloc(i64 4096)
  %dec_y = call ptr @malloc(i64 16384)
  %dec_u = call ptr @malloc(i64 4096)
  %dec_v = call ptr @malloc(i64 4096)
  %obu   = call ptr @malloc(i64 262144)

  %ictx  = call ptr @malloc(i64 1048576)
  %core  = call ptr @malloc(i64 40960)
  %mig   = call ptr @malloc(i64 16384)
  %dpb   = call ptr @malloc(i64 262144)
  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mig, ptr %dpb, i64 16384, i64 4096)
  %dw_p  = alloca i32, align 4
  %dh_p  = alloca i32, align 4

  %f_obu = call ptr @fopen(ptr @.str_obu, ptr @.str_wb)
  %f_rec = call ptr @fopen(ptr @.str_rec, ptr @.str_wb)
  %f_dec = call ptr @fopen(ptr @.str_dec, ptr @.str_wb)

  ; Frame 0: Keyframe
  call void @gen_moving_frame(ptr %src_y, ptr %src_u, ptr %src_v, i32 0)
  %n0 = call i64 @avm_v15_encode_keyframe_obu(
      ptr %src_y, ptr %src_u, ptr %src_v,
      ptr %rec_y, ptr %rec_u, ptr %rec_v,
      i32 128, i32 128, i32 80,
      ptr %obu, i64 262144)
  %rc0 = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %obu, i64 %n0, ptr %dec_y, ptr %dec_u, ptr %dec_v, i32 128, i32 64, ptr %dw_p, ptr %dh_p)
  %d0y = call i32 @count_diffs(ptr %rec_y, ptr %dec_y, i64 16384)
  %d0u = call i32 @count_diffs(ptr %rec_u, ptr %dec_u, i64 4096)
  %d0v = call i32 @count_diffs(ptr %rec_v, ptr %dec_v, i64 4096)
  %d0a = add i32 %d0y, %d0u
  %d0  = add i32 %d0a, %d0v
  %m0 = call double @calc_y_mse(ptr %src_y, ptr %rec_y)
  %_p0 = call i32 (ptr, ...) @printf(ptr @.str_fmt, i32 0, ptr @.str_kf, i64 %n0, double %m0, i32 %d0)
  %_w0 = call i64 @fwrite(ptr %obu, i64 1, i64 %n0, ptr %f_obu)
  %_r0y = call i64 @fwrite(ptr %rec_y, i64 1, i64 16384, ptr %f_rec)
  %_r0u = call i64 @fwrite(ptr %rec_u, i64 1, i64 4096, ptr %f_rec)
  %_r0v = call i64 @fwrite(ptr %rec_v, i64 1, i64 4096, ptr %f_rec)
  %_d0y = call i64 @fwrite(ptr %dec_y, i64 1, i64 16384, ptr %f_dec)
  %_d0u = call i64 @fwrite(ptr %dec_u, i64 1, i64 4096, ptr %f_dec)
  %_d0v = call i64 @fwrite(ptr %dec_v, i64 1, i64 4096, ptr %f_dec)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_y, ptr align 1 %rec_y, i64 16384, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_u, ptr align 1 %rec_u, i64 4096, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_v, ptr align 1 %rec_v, i64 4096, i1 false)

  ; Frames 1..3: Inter P-frames
  br label %ploop
ploop:
  %fi = phi i32 [ 1, %entry ], [ %fin, %ploop ]
  %tot_d = phi i32 [ %d0, %entry ], [ %tot_dn, %ploop ]
  call void @gen_moving_frame(ptr %src_y, ptr %src_u, ptr %src_v, i32 %fi)
  %ni = call i64 @avm_v15_encode_pframe_obu(
      ptr %src_y, ptr %src_u, ptr %src_v,
      ptr %ref_y, ptr %ref_u, ptr %ref_v,
      ptr %rec_y, ptr %rec_u, ptr %rec_v,
      i32 128, i32 128, i32 80, i32 %fi,
      ptr %obu, i64 262144)
  %rci = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %obu, i64 %ni, ptr %dec_y, ptr %dec_u, ptr %dec_v, i32 128, i32 64, ptr %dw_p, ptr %dh_p)
  %diy = call i32 @count_diffs(ptr %rec_y, ptr %dec_y, i64 16384)
  %diu = call i32 @count_diffs(ptr %rec_u, ptr %dec_u, i64 4096)
  %div = call i32 @count_diffs(ptr %rec_v, ptr %dec_v, i64 4096)
  %dia = add i32 %diy, %diu
  %di  = add i32 %dia, %div
  %tot_dn = add i32 %tot_d, %di
  %mi = call double @calc_y_mse(ptr %src_y, ptr %rec_y)
  %_pi = call i32 (ptr, ...) @printf(ptr @.str_fmt, i32 %fi, ptr @.str_pf, i64 %ni, double %mi, i32 %di)
  %_wi = call i64 @fwrite(ptr %obu, i64 1, i64 %ni, ptr %f_obu)
  %_riy = call i64 @fwrite(ptr %rec_y, i64 1, i64 16384, ptr %f_rec)
  %_riu = call i64 @fwrite(ptr %rec_u, i64 1, i64 4096, ptr %f_rec)
  %_riv = call i64 @fwrite(ptr %rec_v, i64 1, i64 4096, ptr %f_rec)
  %_diy = call i64 @fwrite(ptr %dec_y, i64 1, i64 16384, ptr %f_dec)
  %_diu = call i64 @fwrite(ptr %dec_u, i64 1, i64 4096, ptr %f_dec)
  %_div = call i64 @fwrite(ptr %dec_v, i64 1, i64 4096, ptr %f_dec)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_y, ptr align 1 %rec_y, i64 16384, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_u, ptr align 1 %rec_u, i64 4096, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_v, ptr align 1 %rec_v, i64 4096, i1 false)
  %fin = add i32 %fi, 1
  %more = icmp sle i32 %fin, 3
  br i1 %more, label %ploop, label %done

done:
  %_c1 = call i32 @fclose(ptr %f_obu)
  %_c2 = call i32 @fclose(ptr %f_rec)
  %_c3 = call i32 @fclose(ptr %f_dec)
  call void @free(ptr %src_y)
  call void @free(ptr %src_u)
  call void @free(ptr %src_v)
  call void @free(ptr %ref_y)
  call void @free(ptr %ref_u)
  call void @free(ptr %ref_v)
  call void @free(ptr %rec_y)
  call void @free(ptr %rec_u)
  call void @free(ptr %rec_v)
  call void @free(ptr %dec_y)
  call void @free(ptr %dec_u)
  call void @free(ptr %dec_v)
  call void @free(ptr %obu)
  call void @free(ptr %ictx)
  call void @free(ptr %core)
  call void @free(ptr %mig)
  call void @free(ptr %dpb)
  %ok = icmp eq i32 %tot_dn, 0
  %exit = select i1 %ok, i32 0, i32 1
  ret i32 %exit
}
