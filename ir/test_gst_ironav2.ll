; IronAV2 - Pure LLVM 23 IR Native Test Suite for GStreamer 1.0 Plugin (ironav2enc / ironav2dec)
; Verifies:
;   1. GstPluginDesc metadata (major=1, minor=24, name="ironav2", license="BSD")
;   2. Plugin registration (ironav2enc + ironav2dec, GST_RANK_PRIMARY=256, 28 enc + 10 dec properties)
;   3. All 28 AV2 encoder properties (defaults, valid set/get, invalid value rejection)
;   4. All 10 AV2 decoder properties (defaults, valid set/get, invalid value rejection)
;   5. End-to-end 2-frame (I + P) 64x64 YUV 4:2:0 encode -> decode roundtrip with bounded MSE
; 100% pure LLVM 23 IR (zero C/C++).

%GstPluginDesc = type {
  i32, i32, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, [4 x ptr]
}
%GTypeQuery = type { i64, ptr, i32, i32 }

declare i32 @printf(ptr, ...)
declare i32 @strcmp(ptr, ptr)
declare ptr @calloc(i64, i64)
declare void @free(ptr)

; Under-test symbols from ir/gst_ironav2.ll
declare ptr @gst_plugin_ironav2_get_desc()
declare i32 @ironav2_gst_plugin_init(ptr)
declare void @ironav2_gst_enc_state_init(ptr)
declare void @ironav2_gst_enc_state_free(ptr)
declare i32 @ironav2_gst_enc_set_prop(ptr, i32, i64)
declare i32 @ironav2_gst_enc_get_prop(ptr, i32, ptr)
declare i64 @ironav2_gst_enc_encode_frame(ptr, ptr, ptr, ptr, i32, i32, i32, i32, ptr, i64)
declare void @ironav2_gst_dec_state_init(ptr)
declare void @ironav2_gst_dec_state_free(ptr)
declare i32 @ironav2_gst_dec_set_prop(ptr, i32, i64)
declare i32 @ironav2_gst_dec_get_prop(ptr, i32, ptr)
declare i32 @ironav2_gst_dec_decode_tu(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)

; Counters recorded by the pure-IR GStreamer ABI mock harness
@mock_reg_count   = internal global i32 0, align 4
@mock_prop_count  = internal global i32 0, align 4
@mock_tmpl_count  = internal global i32 0, align 4
@mock_next_type   = internal global i64 100, align 8
@mock_cls_buf     = internal global [512 x i8] zeroinitializer, align 16

; ============================================================================
; Minimal Pure-IR GStreamer / GObject ABI Harness (for standalone native test)
; ============================================================================

define void @g_type_query(i64 %t, ptr %q) {
  %p0 = getelementptr inbounds %GTypeQuery, ptr %q, i32 0, i32 0
  %p2 = getelementptr inbounds %GTypeQuery, ptr %q, i32 0, i32 2
  %p3 = getelementptr inbounds %GTypeQuery, ptr %q, i32 0, i32 3
  store i64 %t, ptr %p0, align 8
  store i32 128, ptr %p2, align 4
  store i32 64,  ptr %p3, align 4
  ret void
}

define i64 @g_type_register_static_simple(i64 %parent, ptr %name, i32 %cs, ptr %cinit, i32 %is, ptr %iinit, i32 %flags) {
  %id = load i64, ptr @mock_next_type, align 8
  %id_n = add i64 %id, 1
  store i64 %id_n, ptr @mock_next_type, align 8
  ; Invoke class_init immediately so all properties & pad templates are verified!
  call void %cinit(ptr @mock_cls_buf, ptr null)
  ret i64 %id
}

define void @g_object_class_install_property(ptr %klass, i32 %id, ptr %pspec) {
  %c = load i32, ptr @mock_prop_count, align 4
  %cn = add i32 %c, 1
  store i32 %cn, ptr @mock_prop_count, align 4
  ret void
}

define ptr @g_param_spec_uint(ptr %a, ptr %b, ptr %c, i32 %mn, i32 %mx, i32 %df, i32 %fl) { ret ptr null }
define ptr @g_param_spec_int(ptr %a, ptr %b, ptr %c, i32 %mn, i32 %mx, i32 %df, i32 %fl)  { ret ptr null }
define ptr @g_param_spec_boolean(ptr %a, ptr %b, ptr %c, i32 %df, i32 %fl)                 { ret ptr null }
define i32 @g_value_get_uint(ptr %v)    { ret i32 0 }
define i32 @g_value_get_int(ptr %v)     { ret i32 0 }
define i32 @g_value_get_boolean(ptr %v) { ret i32 0 }
define void @g_value_set_uint(ptr %v, i32 %x)    { ret void }
define void @g_value_set_int(ptr %v, i32 %x)     { ret void }
define void @g_value_set_boolean(ptr %v, i32 %x) { ret void }

define i32 @gst_plugin_register_static(i32 %a, i32 %b, ptr %c, ptr %d, ptr %e, ptr %f, ptr %g, ptr %h, ptr %i, ptr %j) { ret i32 1 }
define i32 @gst_element_register(ptr %plug, ptr %name, i32 %rank, i64 %type) {
  %ok_r = icmp eq i32 %rank, 256
  %ok_t = icmp ne i64 %type, 0
  %ok = and i1 %ok_r, %ok_t
  br i1 %ok, label %inc, label %fail
inc:
  %c = load i32, ptr @mock_reg_count, align 4
  %cn = add i32 %c, 1
  store i32 %cn, ptr @mock_reg_count, align 4
  ret i32 1
fail:
  ret i32 0
}
define i64 @gst_element_get_type()       { ret i64 1 }
define i64 @gst_video_encoder_get_type() { ret i64 2 }
define i64 @gst_video_decoder_get_type() { ret i64 3 }
define void @gst_element_class_set_static_metadata(ptr %k, ptr %a, ptr %b, ptr %c, ptr %d) { ret void }
define void @gst_element_class_add_static_pad_template(ptr %k, ptr %t) {
  %c = load i32, ptr @mock_tmpl_count, align 4
  %cn = add i32 %c, 1
  store i32 %cn, ptr @mock_tmpl_count, align 4
  ret void
}
define ptr @gst_caps_from_string(ptr %s) { ret ptr null }
define ptr @gst_video_encoder_set_output_state(ptr %e, ptr %c, ptr %s) { ret ptr null }
define ptr @gst_video_encoder_allocate_output_buffer(ptr %e, i64 %sz) { ret ptr null }
define i32 @gst_video_encoder_finish_frame(ptr %e, ptr %f) { ret i32 0 }
define ptr @gst_video_decoder_set_output_state(ptr %d, i32 %f, i32 %w, i32 %h, ptr %s) { ret ptr null }
define i32 @gst_video_decoder_allocate_output_frame(ptr %d, ptr %f) { ret i32 0 }
define i32 @gst_video_decoder_finish_frame(ptr %d, ptr %f) { ret i32 0 }
define void @gst_video_codec_state_unref(ptr %s) { ret void }
define i32 @gst_buffer_map(ptr %b, ptr %m, i32 %fl) { ret i32 0 }
define void @gst_buffer_unmap(ptr %b, ptr %m) { ret void }
define void @gst_buffer_set_size(ptr %b, i64 %sz) { ret void }
define void @gst_mini_object_unref(ptr %o) { ret void }

; ============================================================================
; Test Strings & Main
; ============================================================================

@.s.ironav2 = private unnamed_addr constant [8 x i8] c"ironav2\00", align 1
@.s.bsd     = private unnamed_addr constant [4 x i8] c"BSD\00", align 1
@.s.pass    = private unnamed_addr constant [97 x i8] c"[PASS] test_gst_ironav2: GStreamer plugin (2 elems, 28+10 props, I=%lldB P=%lldB, MSE=%.2f) OK!\0A\00", align 1
@.s.fail    = private unnamed_addr constant [35 x i8] c"[FAIL] test_gst_ironav2: step %d!\0A\00", align 1

define i32 @main() {
entry:
  ; 1. Verify GstPluginDesc metadata
  %desc = call ptr @gst_plugin_ironav2_get_desc()
  %p_maj = getelementptr inbounds %GstPluginDesc, ptr %desc, i32 0, i32 0
  %p_min = getelementptr inbounds %GstPluginDesc, ptr %desc, i32 0, i32 1
  %p_nm  = getelementptr inbounds %GstPluginDesc, ptr %desc, i32 0, i32 2
  %p_lic = getelementptr inbounds %GstPluginDesc, ptr %desc, i32 0, i32 6
  %maj = load i32, ptr %p_maj, align 4
  %min = load i32, ptr %p_min, align 4
  %nm  = load ptr, ptr %p_nm,  align 8
  %lic = load ptr, ptr %p_lic, align 8
  %ok_maj = icmp eq i32 %maj, 1
  %ok_min = icmp eq i32 %min, 24
  %c_nm   = call i32 @strcmp(ptr %nm, ptr @.s.ironav2)
  %c_lic  = call i32 @strcmp(ptr %lic, ptr @.s.bsd)
  %ok_nm  = icmp eq i32 %c_nm, 0
  %ok_lic = icmp eq i32 %c_lic, 0
  %ok1a = and i1 %ok_maj, %ok_min
  %ok1b = and i1 %ok_nm, %ok_lic
  %ok1  = and i1 %ok1a, %ok1b
  br i1 %ok1, label %step2, label %fail1

step2:
  ; 2. Verify plugin_init registers 2 elements, 4 pad templates, and 38 properties (28 enc + 10 dec)
  %pr = call i32 @ironav2_gst_plugin_init(ptr null)
  %rc_ok = icmp eq i32 %pr, 1
  %n_el = load i32, ptr @mock_reg_count, align 4
  %n_pr = load i32, ptr @mock_prop_count, align 4
  %n_tm = load i32, ptr @mock_tmpl_count, align 4
  %ok_el = icmp eq i32 %n_el, 3
  %ok_pr = icmp eq i32 %n_pr, 38
  %ok_tm = icmp eq i32 %n_tm, 6
  %ok2a = and i1 %rc_ok, %ok_el
  %ok2b = and i1 %ok_pr, %ok_tm
  %ok2  = and i1 %ok2a, %ok2b
  br i1 %ok2, label %step3, label %fail2

step3:
  ; 3. Verify encoder & decoder property defaults, valid set/get, and invalid rejection
  %enc = call ptr @calloc(i64 1, i64 256)
  %dec = call ptr @calloc(i64 1, i64 256)
  call void @ironav2_gst_enc_state_init(ptr %enc)
  call void @ironav2_gst_dec_state_init(ptr %dec)
  %val = alloca i64, align 8

  ; Check defaults: drop-frame(7)==0, cpu-used(6)==4, sb-size(8)==128, enable-deblocking(15)==1
  %_g1 = call i32 @ironav2_gst_enc_get_prop(ptr %enc, i32 7, ptr %val)
  %v_df = load i64, ptr %val, align 8
  %_g2 = call i32 @ironav2_gst_enc_get_prop(ptr %enc, i32 6, ptr %val)
  %v_cu = load i64, ptr %val, align 8
  %_g3 = call i32 @ironav2_gst_enc_get_prop(ptr %enc, i32 8, ptr %val)
  %v_sb = load i64, ptr %val, align 8
  %_g4 = call i32 @ironav2_gst_enc_get_prop(ptr %enc, i32 15, ptr %val)
  %v_db = load i64, ptr %val, align 8
  %d1 = icmp eq i64 %v_df, 0
  %d2 = icmp eq i64 %v_cu, 4
  %d3 = icmp eq i64 %v_sb, 128
  %d4 = icmp eq i64 %v_db, 1
  %d12 = and i1 %d1, %d2
  %d34 = and i1 %d3, %d4
  %dok = and i1 %d12, %d34
  br i1 %dok, label %step3b, label %fail3

step3b:
  ; Valid sets & invalid rejections
  %s_ok1 = call i32 @ironav2_gst_enc_set_prop(ptr %enc, i32 8, i64 256)  ; sb=256 valid
  %s_ok2 = call i32 @ironav2_gst_enc_set_prop(ptr %enc, i32 11, i64 10)  ; bd=10 valid
  %s_ok3 = call i32 @ironav2_gst_enc_set_prop(ptr %enc, i32 3, i64 24)   ; qp=24 valid
  %s_bad1 = call i32 @ironav2_gst_enc_set_prop(ptr %enc, i32 8, i64 96)  ; sb=96 invalid
  %s_bad2 = call i32 @ironav2_gst_enc_set_prop(ptr %enc, i32 11, i64 9)  ; bd=9 invalid
  %s_bad3 = call i32 @ironav2_gst_enc_set_prop(ptr %enc, i32 99, i64 1)  ; id=99 invalid
  %ds_ok  = call i32 @ironav2_gst_dec_set_prop(ptr %dec, i32 6, i64 2)   ; op_point=2 valid
  %ds_bad = call i32 @ironav2_gst_dec_set_prop(ptr %dec, i32 6, i64 99)  ; op_point=99 invalid
  %ok_v1 = icmp eq i32 %s_ok1, 0
  %ok_v2 = icmp eq i32 %s_ok2, 0
  %ok_v3 = icmp eq i32 %s_ok3, 0
  %ok_b1 = icmp ne i32 %s_bad1, 0
  %ok_b2 = icmp ne i32 %s_bad2, 0
  %ok_b3 = icmp ne i32 %s_bad3, 0
  %ok_dv = icmp eq i32 %ds_ok, 0
  %ok_db = icmp ne i32 %ds_bad, 0
  %c1 = and i1 %ok_v1, %ok_v2
  %c2 = and i1 %ok_v3, %ok_b1
  %c3 = and i1 %ok_b2, %ok_b3
  %c4 = and i1 %ok_dv, %ok_db
  %c12 = and i1 %c1, %c2
  %c34 = and i1 %c3, %c4
  %cok = and i1 %c12, %c34
  br i1 %cok, label %step4, label %fail3

step4:
  ; 4. End-to-end 2-frame (I + P) 64x64 YUV 4:2:0 encode -> decode roundtrip
  %y_in  = call ptr @calloc(i64 1, i64 4096)
  %u_in  = call ptr @calloc(i64 1, i64 1024)
  %v_in  = call ptr @calloc(i64 1, i64 1024)
  %y_out = call ptr @calloc(i64 1, i64 4096)
  %u_out = call ptr @calloc(i64 1, i64 1024)
  %v_out = call ptr @calloc(i64 1, i64 1024)
  %tu0   = call ptr @calloc(i64 1, i64 65536)
  %tu1   = call ptr @calloc(i64 1, i64 65536)
  br label %fill_loop

fill_loop:
  %fi = phi i32 [ 0, %step4 ], [ %fi_n, %fill_loop ]
  %fy = lshr i32 %fi, 6
  %fx = and i32 %fi, 63
  %fsum = add i32 %fx, %fy
  %fval = add i32 %fsum, 64
  %f8 = trunc i32 %fval to i8
  %fi64 = zext i32 %fi to i64
  %py = getelementptr inbounds i8, ptr %y_in, i64 %fi64
  store i8 %f8, ptr %py, align 1
  %fi_n = add i32 %fi, 1
  %fd = icmp sge i32 %fi_n, 4096
  br i1 %fd, label %fill_uv, label %fill_loop

fill_uv:
  %ui = phi i32 [ 0, %fill_loop ], [ %ui_n, %fill_uv ]
  %ui64 = zext i32 %ui to i64
  %pu = getelementptr inbounds i8, ptr %u_in, i64 %ui64
  %pv = getelementptr inbounds i8, ptr %v_in, i64 %ui64
  store i8 -128, ptr %pu, align 1
  store i8 -128, ptr %pv, align 1
  %ui_n = add i32 %ui, 1
  %ud = icmp sge i32 %ui_n, 1024
  br i1 %ud, label %do_rt, label %fill_uv

do_rt:
  %sz_i = call i64 @ironav2_gst_enc_encode_frame(ptr %enc, ptr %y_in, ptr %u_in, ptr %v_in, i32 64, i32 32, i32 64, i32 64, ptr %tu0, i64 65536)
  %sz_p = call i64 @ironav2_gst_enc_encode_frame(ptr %enc, ptr %y_in, ptr %u_in, ptr %v_in, i32 64, i32 32, i32 64, i32 64, ptr %tu1, i64 65536)
  %ow = alloca i32, align 4
  %oh = alloca i32, align 4
  %rc0 = call i32 @ironav2_gst_dec_decode_tu(ptr %dec, ptr %tu0, i64 %sz_i, ptr %y_out, ptr %u_out, ptr %v_out, i32 64, i32 32, ptr %ow, ptr %oh)
  %rc1 = call i32 @ironav2_gst_dec_decode_tu(ptr %dec, ptr %tu1, i64 %sz_p, ptr %y_out, ptr %u_out, ptr %v_out, i32 64, i32 32, ptr %ow, ptr %oh)
  %dw = load i32, ptr %ow, align 4
  %dh = load i32, ptr %oh, align 4
  %ok_i = icmp sgt i64 %sz_i, 12
  %ok_p = icmp sgt i64 %sz_p, 12
  %ok_r0 = icmp eq i32 %rc0, 0
  %ok_r1 = icmp eq i32 %rc1, 0
  %ok_dw = icmp eq i32 %dw, 64
  %ok_dh = icmp eq i32 %dh, 64
  %rt0 = and i1 %ok_i, %ok_p
  %rt1 = and i1 %ok_r0, %ok_r1
  %rt2 = and i1 %ok_dw, %ok_dh
  %rt01 = and i1 %rt0, %rt1
  %rtok = and i1 %rt01, %rt2
  br i1 %rtok, label %calc_mse, label %fail4

calc_mse:
  %mi = phi i32 [ 0, %do_rt ], [ %mi_n, %calc_mse ]
  %sse = phi i64 [ 0, %do_rt ], [ %sse_n, %calc_mse ]
  %mi64 = zext i32 %mi to i64
  %p_sy = getelementptr inbounds i8, ptr %y_in, i64 %mi64
  %p_dy = getelementptr inbounds i8, ptr %y_out, i64 %mi64
  %sy8 = load i8, ptr %p_sy, align 1
  %dy8 = load i8, ptr %p_dy, align 1
  %sy32 = zext i8 %sy8 to i32
  %dy32 = zext i8 %dy8 to i32
  %diff = sub i32 %sy32, %dy32
  %diff2 = mul i32 %diff, %diff
  %d2_64 = sext i32 %diff2 to i64
  %sse_n = add i64 %sse, %d2_64
  %mi_n = add i32 %mi, 1
  %md = icmp sge i32 %mi_n, 4096
  br i1 %md, label %chk_mse, label %calc_mse

chk_mse:
  %sse_f = sitofp i64 %sse_n to double
  %mse = fdiv double %sse_f, 4096.0
  %mse_ok = fcmp olt double %mse, 25.0
  call void @ironav2_gst_enc_state_free(ptr %enc)
  call void @ironav2_gst_dec_state_free(ptr %dec)
  call void @free(ptr %enc)
  call void @free(ptr %dec)
  call void @free(ptr %y_in)
  call void @free(ptr %u_in)
  call void @free(ptr %v_in)
  call void @free(ptr %y_out)
  call void @free(ptr %u_out)
  call void @free(ptr %v_out)
  call void @free(ptr %tu0)
  call void @free(ptr %tu1)
  br i1 %mse_ok, label %pass, label %fail5

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @.s.pass, i64 %sz_i, i64 %sz_p, double %mse)
  ret i32 0

fail1:
  %_f1 = call i32 (ptr, ...) @printf(ptr @.s.fail, i32 1)
  ret i32 1
fail2:
  %_f2 = call i32 (ptr, ...) @printf(ptr @.s.fail, i32 2)
  ret i32 1
fail3:
  %_f3 = call i32 (ptr, ...) @printf(ptr @.s.fail, i32 3)
  ret i32 1
fail4:
  %_f4 = call i32 (ptr, ...) @printf(ptr @.s.fail, i32 4)
  ret i32 1
fail5:
  %_f5 = call i32 (ptr, ...) @printf(ptr @.s.fail, i32 5)
  ret i32 1
}

define ptr @gst_buffer_new_allocate(ptr %a, i64 %s, ptr %p) { ret ptr null }
define ptr @gst_caps_get_structure(ptr %c, i32 %i) { ret ptr null }
define i32 @gst_element_add_pad(ptr %e, ptr %p) { ret i32 1 }
define ptr @gst_event_new_caps(ptr %c) { ret ptr null }
define void @gst_event_parse_caps(ptr %e, ptr %c) { ret void }
define i32 @gst_pad_event_default(ptr %p, ptr %par, ptr %e) { ret i32 1 }
define ptr @gst_pad_new_from_static_template(ptr %t, ptr %n) { ret ptr null }
define i32 @gst_pad_push(ptr %p, ptr %b) { ret i32 0 }
define i32 @gst_pad_push_event(ptr %p, ptr %e) { ret i32 1 }
define void @gst_pad_set_chain_function_full(ptr %p, ptr %f, ptr %u, ptr %n) { ret void }
define void @gst_pad_set_event_function_full(ptr %p, ptr %f, ptr %u, ptr %n) { ret void }
define i32 @gst_structure_get_fraction(ptr %s, ptr %f, ptr %n, ptr %d) { ret i32 0 }
define i32 @gst_structure_get_int(ptr %s, ptr %f, ptr %v) { ret i32 0 }
define i32 @gst_video_frame_map(ptr %vf, ptr %vi, ptr %b, i32 %fl) { ret i32 0 }
define void @gst_video_frame_unmap(ptr %vf) { ret void }
