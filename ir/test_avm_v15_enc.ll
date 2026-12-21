; ============================================================================
; IronAV2 — Gate 1 Test: Spec-Compliant AVM v15.0.0 Keyframe Encoder <-> Decoder
;   1. Generates 128x128 8-bit YUV 4:2:0 test frame (gradient + edges + chroma)
;   2. Encodes via @avm_v15_encode_keyframe_obu -> /tmp/ironav2_avm_kf.obu
;   3. Decodes via @avm_v15_decode_keyframe -> /tmp/ironav2_avm_kf_dec.yuv
;   4. Asserts 0 pixel mismatches between encoder closed-loop recon & decoder
;   5. Reports OBU byte size and Y/U/V MSE (for PSNR check)
; ============================================================================

declare ptr @malloc(i64)
declare void @free(ptr)
declare ptr @fopen(ptr, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare i32 @printf(ptr, ...)

declare i64 @avm_v15_encode_keyframe_obu(
    ptr, ptr, ptr,
    ptr, ptr, ptr,
    i32, i32, i32,
    ptr, i64)

declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)

@.str_obu = private unnamed_addr constant [25 x i8] c"/tmp/ironav2_avm_kf.obu\00\00"
@.str_rec = private unnamed_addr constant [29 x i8] c"/tmp/ironav2_avm_kf_rec.yuv\00\00"
@.str_yuv = private unnamed_addr constant [29 x i8] c"/tmp/ironav2_avm_kf_dec.yuv\00\00"
@.str_wb  = private unnamed_addr constant [3 x i8] c"wb\00"
@.str_msg = private unnamed_addr constant [96 x i8] c"AVM v15 KF Encode: %lld bytes | Dec rc=%d (%dx%d) | ReconDiff=%d | Y_MSE=%.2f | UV_MSE=%.2f\0A\00\00\00\00"

define i32 @main() {
entry:
  %w = add i32 0, 128
  %h = add i32 0, 128
  %y_sz = mul i64 128, 128
  %uv_sz = mul i64 64, 64

  %src_y = call ptr @malloc(i64 %y_sz)
  %src_u = call ptr @malloc(i64 %uv_sz)
  %src_v = call ptr @malloc(i64 %uv_sz)
  %rec_y = call ptr @malloc(i64 %y_sz)
  %rec_u = call ptr @malloc(i64 %uv_sz)
  %rec_v = call ptr @malloc(i64 %uv_sz)
  %dec_y = call ptr @malloc(i64 %y_sz)
  %dec_u = call ptr @malloc(i64 %uv_sz)
  %dec_v = call ptr @malloc(i64 %uv_sz)
  %obu   = call ptr @malloc(i64 262144)
  %ctx   = call ptr @malloc(i64 40960)
  %dw_p  = alloca i32, align 4
  %dh_p  = alloca i32, align 4

  ; Generate 128x128 synthetic Y plane: smooth gradient + sharp block edge
  br label %gy
gy:
  %y = phi i32 [ 0, %entry ], [ %yn, %gy_e ]
  br label %gx
gx:
  %x = phi i32 [ 0, %gy ], [ %xn, %gx ]
  %sum = add i32 %x, %y
  %grad = lshr i32 %sum, 1
  %in_box1 = icmp sge i32 %x, 32
  %in_box2 = icmp slt i32 %x, 96
  %in_box3 = icmp sge i32 %y, 32
  %in_box4 = icmp slt i32 %y, 96
  %b12 = and i1 %in_box1, %in_box2
  %b34 = and i1 %in_box3, %in_box4
  %in_box = and i1 %b12, %b34
  %bump = select i1 %in_box, i32 50, i32 0
  %yv0 = add i32 %grad, %bump
  %yv1 = add i32 %yv0, 30
  %y_hi = icmp sgt i32 %yv1, 235
  %yv2 = select i1 %y_hi, i32 235, i32 %yv1
  %yv8 = trunc i32 %yv2 to i8
  %yoff = mul i32 %y, 128
  %off = add i32 %yoff, %x
  %off64 = zext i32 %off to i64
  %py = getelementptr inbounds i8, ptr %src_y, i64 %off64
  store i8 %yv8, ptr %py, align 1
  %xn = add i32 %x, 1
  %xc = icmp slt i32 %xn, 128
  br i1 %xc, label %gx, label %gy_e
gy_e:
  %yn = add i32 %y, 1
  %yc = icmp slt i32 %yn, 128
  br i1 %yc, label %gy, label %guv_init

guv_init:
  br label %guy
guy:
  %uy = phi i32 [ 0, %guv_init ], [ %uyn, %guy_e ]
  br label %gux
gux:
  %ux = phi i32 [ 0, %guy ], [ %uxn, %gux ]
  %uv0 = add i32 %ux, 96
  %vv0 = sub i32 160, %uy
  %uv8 = trunc i32 %uv0 to i8
  %vv8 = trunc i32 %vv0 to i8
  %uyoff = mul i32 %uy, 64
  %uoff = add i32 %uyoff, %ux
  %uoff64 = zext i32 %uoff to i64
  %pu = getelementptr inbounds i8, ptr %src_u, i64 %uoff64
  %pv = getelementptr inbounds i8, ptr %src_v, i64 %uoff64
  store i8 %uv8, ptr %pu, align 1
  store i8 %vv8, ptr %pv, align 1
  %uxn = add i32 %ux, 1
  %uxc = icmp slt i32 %uxn, 64
  br i1 %uxc, label %gux, label %guy_e
guy_e:
  %uyn = add i32 %uy, 1
  %uyc = icmp slt i32 %uyn, 64
  br i1 %uyc, label %guy, label %do_enc

do_enc:
  %obu_len = call i64 @avm_v15_encode_keyframe_obu(
      ptr %src_y, ptr %src_u, ptr %src_v,
      ptr %rec_y, ptr %rec_u, ptr %rec_v,
      i32 128, i32 128, i32 80,
      ptr %obu, i64 262144)

  ; Write OBU file and encoder closed-loop recon YUV
  %f_obu = call ptr @fopen(ptr @.str_obu, ptr @.str_wb)
  %nw1 = call i64 @fwrite(ptr %obu, i64 1, i64 %obu_len, ptr %f_obu)
  %cl1 = call i32 @fclose(ptr %f_obu)
  %f_rec = call ptr @fopen(ptr @.str_rec, ptr @.str_wb)
  %nr1 = call i64 @fwrite(ptr %rec_y, i64 1, i64 %y_sz, ptr %f_rec)
  %nr2 = call i64 @fwrite(ptr %rec_u, i64 1, i64 %uv_sz, ptr %f_rec)
  %nr3 = call i64 @fwrite(ptr %rec_v, i64 1, i64 %uv_sz, ptr %f_rec)
  %clr = call i32 @fclose(ptr %f_rec)

  ; Decode with IronAV2 unified AVM v15.0.0 decoder (@avm_v15_dec_frame, includes CDEF)
  %ictx  = call ptr @malloc(i64 1048576)
  %mig   = call ptr @malloc(i64 16384)
  %dpb   = call ptr @malloc(i64 262144)
  call void @avm_v15_dec_init(ptr %ictx, ptr %ctx, ptr %mig, ptr %dpb, i64 16384, i64 4096)
  %rc = call i32 @avm_v15_dec_frame(
      ptr %ictx, ptr %obu, i64 %obu_len,
      ptr %dec_y, ptr %dec_u, ptr %dec_v,
      i32 128, i32 64,
      ptr %dw_p, ptr %dh_p)
  %dw = load i32, ptr %dw_p, align 4
  %dh = load i32, ptr %dh_p, align 4

  ; Write decoded YUV file
  %f_yuv = call ptr @fopen(ptr @.str_yuv, ptr @.str_wb)
  %nw2 = call i64 @fwrite(ptr %dec_y, i64 1, i64 %y_sz, ptr %f_yuv)
  %nw3 = call i64 @fwrite(ptr %dec_u, i64 1, i64 %uv_sz, ptr %f_yuv)
  %nw4 = call i64 @fwrite(ptr %dec_v, i64 1, i64 %uv_sz, ptr %f_yuv)
  %cl2 = call i32 @fclose(ptr %f_yuv)

  ; Compare enc recon vs dec output AND compute Y/UV MSE vs src
  br label %cy
cy:
  %ci = phi i64 [ 0, %do_enc ], [ %cin, %cy ]
  %diff_y = phi i32 [ 0, %do_enc ], [ %diff_yn, %cy ]
  %sse_y  = phi i64 [ 0, %do_enc ], [ %sse_yn, %cy ]
  %psy = getelementptr inbounds i8, ptr %src_y, i64 %ci
  %pry = getelementptr inbounds i8, ptr %rec_y, i64 %ci
  %pdy = getelementptr inbounds i8, ptr %dec_y, i64 %ci
  %vsy = load i8, ptr %psy, align 1
  %vry = load i8, ptr %pry, align 1
  %vdy = load i8, ptr %pdy, align 1
  %neq_y = icmp ne i8 %vry, %vdy
  %inc_y = zext i1 %neq_y to i32
  %diff_yn = add i32 %diff_y, %inc_y
  %isy = zext i8 %vsy to i64
  %idy = zext i8 %vdy to i64
  %ey = sub i64 %isy, %idy
  %ey2 = mul i64 %ey, %ey
  %sse_yn = add i64 %sse_y, %ey2
  %cin = add i64 %ci, 1
  %cyc = icmp slt i64 %cin, %y_sz
  br i1 %cyc, label %cy, label %cuv_init

cuv_init:
  br label %cuv
cuv:
  %ui = phi i64 [ 0, %cuv_init ], [ %uin, %cuv ]
  %diff_uv = phi i32 [ %diff_yn, %cuv_init ], [ %diff_uvn, %cuv ]
  %sse_uv  = phi i64 [ 0, %cuv_init ], [ %sse_uvn, %cuv ]
  %psu = getelementptr inbounds i8, ptr %src_u, i64 %ui
  %pru = getelementptr inbounds i8, ptr %rec_u, i64 %ui
  %pdu = getelementptr inbounds i8, ptr %dec_u, i64 %ui
  %psv = getelementptr inbounds i8, ptr %src_v, i64 %ui
  %prv = getelementptr inbounds i8, ptr %rec_v, i64 %ui
  %pdv = getelementptr inbounds i8, ptr %dec_v, i64 %ui
  %vsu = load i8, ptr %psu, align 1
  %vru = load i8, ptr %pru, align 1
  %vdu = load i8, ptr %pdu, align 1
  %vsv = load i8, ptr %psv, align 1
  %vrv = load i8, ptr %prv, align 1
  %vdv = load i8, ptr %pdv, align 1
  %neq_u = icmp ne i8 %vru, %vdu
  %neq_v = icmp ne i8 %vrv, %vdv
  %iu = zext i1 %neq_u to i32
  %iv = zext i1 %neq_v to i32
  %duv0 = add i32 %diff_uv, %iu
  %diff_uvn = add i32 %duv0, %iv
  %isu = zext i8 %vsu to i64
  %idu = zext i8 %vdu to i64
  %eu = sub i64 %isu, %idu
  %eu2 = mul i64 %eu, %eu
  %isv = zext i8 %vsv to i64
  %idv = zext i8 %vdv to i64
  %ev = sub i64 %isv, %idv
  %ev2 = mul i64 %ev, %ev
  %euv = add i64 %eu2, %ev2
  %sse_uvn = add i64 %sse_uv, %euv
  %uin = add i64 %ui, 1
  %cuvc = icmp slt i64 %uin, %uv_sz
  br i1 %cuvc, label %cuv, label %report

report:
  %fy = sitofp i64 %sse_yn to double
  %mse_y = fdiv double %fy, 16384.0
  %fuv = sitofp i64 %sse_uvn to double
  %mse_uv = fdiv double %fuv, 8192.0
  %pr = call i32 (ptr, ...) @printf(ptr @.str_msg, i64 %obu_len, i32 %rc, i32 %dw, i32 %dh, i32 %diff_uvn, double %mse_y, double %mse_uv)

  call void @free(ptr %src_y)
  call void @free(ptr %src_u)
  call void @free(ptr %src_v)
  call void @free(ptr %rec_y)
  call void @free(ptr %rec_u)
  call void @free(ptr %rec_v)
  call void @free(ptr %dec_y)
  call void @free(ptr %dec_u)
  call void @free(ptr %dec_v)
  call void @free(ptr %obu)
  call void @free(ptr %ctx)

  %ok1 = icmp eq i32 %rc, 0
  %ok2 = icmp eq i32 %diff_uvn, 0
  %ok  = and i1 %ok1, %ok2
  %exit = select i1 %ok, i32 0, i32 1
  ret i32 %exit
}
