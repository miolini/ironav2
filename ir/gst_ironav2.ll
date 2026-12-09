; IronAV2 - Pure LLVM 23 IR GStreamer 1.0 Plugin (ironav2enc / ironav2dec)
; Implements GStreamer 1.0 GstVideoEncoder (ironav2enc) and GstVideoDecoder
; (ironav2dec) elements in 100% pure LLVM 23 IR (opaque pointers, zero C/C++).
;
; Elements registered:
;   - ironav2enc : AV2 video encoder with 28 AV2 spec GObject properties
;                  (default: non-realtime max-PSNR CBR, drop-frame=0, sb=128, dbf=1)
;   - ironav2dec : AV2 video decoder (AVM v15.0.0 bit-exact + IronAV2 QT/MSAC)
;                  with 10 AV2 spec GObject properties
;
; Caps:
;   - Raw video : video/x-raw, format=(string){ I420, I420_10LE, I420_12LE },
;                 width=(int)[16, 8192], height=(int)[16, 4320], framerate=(fraction)[0/1, 240/1]
;   - AV2 stream: video/x-av2, stream-format=(string){ obu-stream, av02 }, alignment=(string)tu

; ============================================================================
; 1. GStreamer 1.0 / GLib / GObject ABI Types & Plugin Descriptor
; ============================================================================

; struct _GstPluginDesc (gstplugin.h, GStreamer 1.0 ABI)
%GstPluginDesc = type {
  i32,          ; 0: major_version (1)
  i32,          ; 1: minor_version (24)
  ptr,          ; 2: name ("ironav2")
  ptr,          ; 3: description
  ptr,          ; 4: plugin_init
  ptr,          ; 5: version
  ptr,          ; 6: license ("BSD")
  ptr,          ; 7: source
  ptr,          ; 8: package
  ptr,          ; 9: origin
  ptr,          ; 10: release_datetime
  [4 x ptr]     ; 11: _gst_reserved[GST_PADDING]
}

; struct _GTypeQuery (gtype.h)
%GTypeQuery = type {
  i64,          ; 0: type
  ptr,          ; 1: type_name
  i32,          ; 2: class_size
  i32           ; 3: instance_size
}

; struct _GstStaticCaps (gstcaps.h)
%GstStaticCaps = type {
  ptr,          ; 0: caps (NULL)
  ptr,          ; 1: string
  [4 x ptr]     ; 2: _gst_reserved[4]
}

; struct _GstStaticPadTemplate (gstpadtemplate.h)
%GstStaticPadTemplate = type {
  ptr,          ; 0: name_template
  i32,          ; 1: direction (0=UNKNOWN, 1=SRC, 2=SINK)
  i32,          ; 2: presence (0=ALWAYS)
  %GstStaticCaps ; 3: static_caps
}

; struct _GstMapInfo (gstmemory.h, 88 bytes on 64-bit)
%GstMapInfo = type {
  ptr,          ; 0: memory
  i32,          ; 1: flags
  i32,          ; 2: pad
  ptr,          ; 3: data
  i64,          ; 4: size
  i64,          ; 5: maxsize
  [4 x ptr],    ; 6: user_data[4]
  [4 x ptr]     ; 7: _gst_reserved[4]
}

; ============================================================================
; 2. IronAV2 Encoder & Decoder Configuration & Runtime State Structs
; ============================================================================

; All 28 AV2 Encoder Specification Properties (112 bytes, 28 x i32)
; Property IDs 1..28 map 1-to-1 to field indices 0..27:
;   1 (0) : bitrate            (1..500000 kbps, default 2000)
;   2 (1) : end-usage          (0=VBR, 1=CBR, 2=CQ, 3=Q, default 0)
;   3 (2) : qp                 (0..255, default 64)
;   4 (3) : min-q              (0..255, default 0)
;   5 (4) : max-q              (0..255, default 255)
;   6 (5) : cpu-used           (0..8, default 4 - non-realtime max-PSNR)
;   7 (6) : drop-frame         (0..100, default 0 - zero frame dropping)
;   8 (7) : superblock-size    (64, 128, 256, default 128)
;   9 (8) : keyframe-max-dist  (0..9999, default 60)
;  10 (9) : keyframe-min-dist  (0..9999, default 60)
;  11 (10): bit-depth          (8, 10, 12, default 8)
;  12 (11): tile-columns       (0..6 log2, default 0)
;  13 (12): tile-rows          (0..6 log2, default 0)
;  14 (13): threads            (1..64, default 4)
;  15 (14): enable-deblocking  (0/1, default 1)
;  16 (15): enable-cdef        (0/1, default 1)
;  17 (16): enable-restoration (0/1, default 1)
;  18 (17): enable-ccso        (0/1, default 0)
;  19 (18): enable-smooth-intra(0/1, default 1)
;  20 (19): enable-paeth-intra (0/1, default 1)
;  21 (20): enable-cfl         (0/1, default 0)
;  22 (21): enable-superres    (0/1, default 0)
;  23 (22): enable-film-grain  (0/1, default 0)
;  24 (23): enable-scc         (0/1, default 0)
;  25 (24): enable-sef         (0/1, default 1)
;  26 (25): skip-threshold     (0..65535, default 0)
;  27 (26): overshoot-pct      (0..1000, default 0)
;  28 (27): undershoot-pct     (0..100, default 25)
%IronAv2GstEncCfg = type { [28 x i32] }

; Encoder runtime state (attached to GstIronAV2Enc instance)
%IronAv2GstEncState = type {
  %IronAv2GstEncCfg, ; 0: config (28 x i32)
  i32,               ; 1: width
  i32,               ; 2: height
  i32,               ; 3: fps_num
  i32,               ; 4: fps_den
  i64,               ; 5: frame_count
  ptr,               ; 6: src_y (i32 buffer w*h)
  ptr,               ; 7: src_u (i32 buffer cw*ch)
  ptr,               ; 8: src_v (i32 buffer cw*ch)
  ptr,               ; 9: ref_y (i32 recon buffer w*h)
  ptr,               ; 10: ref_u (i32 recon buffer cw*ch)
  ptr,               ; 11: ref_v (i32 recon buffer cw*ch)
  i32,               ; 12: alloc_w
  i32,               ; 13: alloc_h
  ptr,               ; 14: mt_pool (%AvmMtPool*)
  ptr                ; 15: pending_frame (GstVideoCodecFrame* for 2-frame B-pyramid)
}

; All 10 AV2 Decoder Specification Properties (40 bytes, 10 x i32)
; Property IDs 1..10 map 1-to-1 to field indices 0..9:
;   1 (0): threads            (1..64, default 4)
;   2 (1): apply-deblocking   (0/1, default 1)
;   3 (2): apply-cdef         (0/1, default 1)
;   4 (3): apply-restoration  (0/1, default 1)
;   5 (4): apply-film-grain   (0/1, default 1)
;   6 (5): operating-point    (-1..31, default -1)
;   7 (6): output-all-layers  (0/1, default 0)
;   8 (7): strict-conformance (0/1, default 1)
;   9 (8): max-frame-delay    (0..16, default 0)
;  10 (9): gpu-accel          (0/1, default 0)
%IronAv2GstDecCfg = type { [10 x i32] }

; Decoder runtime state (attached to GstIronAV2Dec instance)
%IronAv2GstDecState = type {
  %IronAv2GstDecCfg, ; 0: config (10 x i32)
  i32,               ; 1: width
  i32,               ; 2: height
  i32,               ; 3: avm_initialized
  i32,               ; 4: pad
  ptr,               ; 5: avm_ictx (200 KB)
  ptr,               ; 6: avm_core (400 KB)
  ptr,               ; 7: avm_mig  (mir*mic*16)
  ptr,               ; 8: avm_dpb  (8 slots)
  ptr,               ; 9: qt_ry    (i32 buffer w*h)
  ptr,               ; 10: qt_ru   (i32 buffer cw*ch)
  ptr,               ; 11: qt_rv   (i32 buffer cw*ch)
  i32,               ; 12: alloc_w
  i32,               ; 13: alloc_h
  ptr,               ; 14: mt_pool (%AvmMtPool*)
  ptr                ; 15: pending_frame (GstVideoCodecFrame* for 2-frame B-pyramid)
}

; ============================================================================
; 3. External Declarations (libc, GLib/GObject, GStreamer 1.0, IronAV2 Core)
; ============================================================================

declare ptr @malloc(i64)
declare ptr @calloc(i64, i64)
declare ptr @realloc(ptr, i64)
declare void @free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

; GLib / GObject C ABI
declare void @g_type_query(i64, ptr)
declare i64 @g_type_register_static_simple(i64, ptr, i32, ptr, i32, ptr, i32)
declare void @g_object_class_install_property(ptr, i32, ptr)
declare ptr @g_param_spec_uint(ptr, ptr, ptr, i32, i32, i32, i32)
declare ptr @g_param_spec_int(ptr, ptr, ptr, i32, i32, i32, i32)
declare ptr @g_param_spec_boolean(ptr, ptr, ptr, i32, i32)
declare i32 @g_value_get_uint(ptr)
declare i32 @g_value_get_int(ptr)
declare i32 @g_value_get_boolean(ptr)
declare void @g_value_set_uint(ptr, i32)
declare void @g_value_set_int(ptr, i32)
declare void @g_value_set_boolean(ptr, i32)

; GStreamer 1.0 Core & Video Base Class C ABI
declare i32 @gst_plugin_register_static(i32, i32, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr)
declare i32 @gst_element_register(ptr, ptr, i32, i64)
declare i64 @gst_element_get_type()
declare i64 @gst_video_encoder_get_type()
declare i64 @gst_video_decoder_get_type()
declare void @gst_element_class_set_static_metadata(ptr, ptr, ptr, ptr, ptr)
declare void @gst_element_class_add_static_pad_template(ptr, ptr)
declare ptr @gst_caps_from_string(ptr)
declare ptr @gst_video_encoder_set_output_state(ptr, ptr, ptr)
declare ptr @gst_video_encoder_allocate_output_buffer(ptr, i64)
declare i32 @gst_video_encoder_finish_frame(ptr, ptr)
declare ptr @gst_video_decoder_set_output_state(ptr, i32, i32, i32, ptr)
declare i32 @gst_video_decoder_allocate_output_frame(ptr, ptr)
declare i32 @gst_video_decoder_finish_frame(ptr, ptr)
declare void @gst_video_codec_state_unref(ptr)
declare i32 @gst_buffer_map(ptr, ptr, i32)
declare void @gst_buffer_unmap(ptr, ptr)
declare i32 @gst_video_frame_map(ptr, ptr, ptr, i32)
declare void @gst_video_frame_unmap(ptr)
declare void @gst_buffer_set_size(ptr, i64)
declare ptr @gst_buffer_new_allocate(ptr, i64, ptr)
declare void @gst_mini_object_unref(ptr)
declare ptr @gst_pad_new_from_static_template(ptr, ptr)
declare i32 @gst_element_add_pad(ptr, ptr)
declare void @gst_pad_set_chain_function_full(ptr, ptr, ptr, ptr)
declare void @gst_pad_set_event_function_full(ptr, ptr, ptr, ptr)
declare i32 @gst_pad_push(ptr, ptr)
declare i32 @gst_pad_push_event(ptr, ptr)
declare i32 @gst_pad_event_default(ptr, ptr, ptr)
declare void @gst_event_parse_caps(ptr, ptr)
declare ptr @gst_event_new_caps(ptr)
declare ptr @gst_caps_get_structure(ptr, i32)
declare i32 @gst_structure_get_int(ptr, ptr, ptr)
declare i32 @gst_structure_get_fraction(ptr, ptr, ptr, ptr)
declare i64 @av2_mp4_mux(ptr, ptr, i32, i32, i32, i32, ptr, i32, ptr, i64)

; IronAV2 Pure LLVM IR + MLIR Codec Entrypoints
declare i64 @av2_qt_encode_yuv420_frame(ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, i64)
declare i32 @av2_qt_decode_yuv420_frame(ptr, i64, ptr, ptr, ptr, i32, i32)
declare i64 @av2_qt_encode_yuv420_frame_mt(ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, i64, i32)
declare i32 @av2_qt_decode_yuv420_frame_mt(ptr, i64, ptr, ptr, ptr, i32, i32, i32)
declare i64 @av2_qt_encode_yuv420_frame_mt_ref(ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, ptr, i64, i32)
declare i32 @av2_qt_decode_yuv420_frame_mt_ref(ptr, i64, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32)
declare i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr, i64, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, i32)
declare void @av2_qt_set_enc_last2(ptr, ptr, ptr)
declare void @av2_qt_set_dec_last2(ptr, ptr, ptr)
declare void @av2_inloop_cdef_lr_frame(ptr, i32, i32, i32)
declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare void @avm_v15_dec_set_mt_pool(ptr, ptr)
declare ptr @avm_mt_pool_create(i32)
declare void @avm_mt_pool_destroy(ptr)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)

; ============================================================================
; 4. Static Plugin Metadata, Pad Templates & Property Strings
; ============================================================================

@.str.plug_name = private unnamed_addr constant [8 x i8] c"ironav2\00", align 1
@.str.plug_desc = private unnamed_addr constant [58 x i8] c"IronAV2 pure LLVM IR + MLIR AV2 video encoder and decoder\00", align 1
@.str.plug_ver  = private unnamed_addr constant [6 x i8] c"1.0.0\00", align 1
@.str.plug_lic  = private unnamed_addr constant [4 x i8] c"BSD\00", align 1
@.str.plug_src  = private unnamed_addr constant [8 x i8] c"ironav2\00", align 1
@.str.plug_pkg  = private unnamed_addr constant [24 x i8] c"IronAV2 AV2 Codec Suite\00", align 1
@.str.plug_org  = private unnamed_addr constant [35 x i8] c"https://github.com/miolini/ironav2\00", align 1
@.str.plug_dt   = private unnamed_addr constant [11 x i8] c"2026-12-04\00", align 1
@.str.author    = private unnamed_addr constant [26 x i8] c"Artem Andreenko (miolini)\00", align 1

@.str.enc_name  = private unnamed_addr constant [11 x i8] c"ironav2enc\00", align 1
@.str.enc_type  = private unnamed_addr constant [14 x i8] c"GstIronAV2Enc\00", align 1
@.str.enc_long  = private unnamed_addr constant [20 x i8] c"IronAV2 AV2 Encoder\00", align 1
@.str.enc_klass = private unnamed_addr constant [20 x i8] c"Codec/Encoder/Video\00", align 1
@.str.enc_desc  = private unnamed_addr constant [61 x i8] c"Encode raw YUV video into AV2 bitstreams via IronAV2 LLVM IR\00", align 1

@.str.dec_name  = private unnamed_addr constant [11 x i8] c"ironav2dec\00", align 1
@.str.dec_type  = private unnamed_addr constant [14 x i8] c"GstIronAV2Dec\00", align 1
@.str.dec_long  = private unnamed_addr constant [20 x i8] c"IronAV2 AV2 Decoder\00", align 1
@.str.dec_klass = private unnamed_addr constant [20 x i8] c"Codec/Decoder/Video\00", align 1
@.str.dec_desc  = private unnamed_addr constant [66 x i8] c"Decode AV2 (AVM v15.0.0 & IronAV2) bitstreams via IronAV2 LLVM IR\00", align 1

@.str.mux_name  = private unnamed_addr constant [14 x i8] c"ironav2mp4mux\00", align 1
@.str.mux_type  = private unnamed_addr constant [17 x i8] c"GstIronAV2Mp4Mux\00", align 1
@.str.mux_long  = private unnamed_addr constant [22 x i8] c"IronAV2 AV2 MP4 Muxer\00", align 1
@.str.mux_klass = private unnamed_addr constant [18 x i8] c"Codec/Muxer/Video\00", align 1
@.str.mux_desc  = private unnamed_addr constant [61 x i8] c"Mux AV2 bitstreams into ISOBMFF av02 MP4 via IronAV2 LLVM IR\00", align 1
@.str.caps_mp4  = private unnamed_addr constant [37 x i8] c"video/quicktime, variant=(string)iso\00", align 1
@.str.width     = private unnamed_addr constant [6 x i8] c"width\00", align 1
@.str.height    = private unnamed_addr constant [7 x i8] c"height\00", align 1
@.str.framerate = private unnamed_addr constant [10 x i8] c"framerate\00", align 1

@.str.sink      = private unnamed_addr constant [5 x i8] c"sink\00", align 1
@.str.src       = private unnamed_addr constant [4 x i8] c"src\00", align 1
@.str.caps_raw  = private unnamed_addr constant [119 x i8] c"video/x-raw, format = (string) { I420, I420_10LE, I420_12LE }, width = (int) [ 16, 8192 ], height = (int) [ 16, 4320 ]\00", align 1
@.str.caps_av2  = private unnamed_addr constant [109 x i8] c"video/x-av2, stream-format = (string) { obu-stream, av02 }, alignment = (string) tu; video/x-gst-fourcc-av02\00", align 1
@.str.caps_av2_out = private unnamed_addr constant [52 x i8] c"video/x-av2, stream-format=obu-stream, alignment=tu\00", align 1

; Static pad templates (direction: 1=SRC, 2=SINK; presence: 0=ALWAYS)
@enc_sink_tmpl = internal global %GstStaticPadTemplate {
  ptr @.str.sink, i32 2, i32 0,
  %GstStaticCaps { ptr null, ptr @.str.caps_raw, [4 x ptr] zeroinitializer }
}, align 8
@enc_src_tmpl = internal global %GstStaticPadTemplate {
  ptr @.str.src, i32 1, i32 0,
  %GstStaticCaps { ptr null, ptr @.str.caps_av2, [4 x ptr] zeroinitializer }
}, align 8
@dec_sink_tmpl = internal global %GstStaticPadTemplate {
  ptr @.str.sink, i32 2, i32 0,
  %GstStaticCaps { ptr null, ptr @.str.caps_av2, [4 x ptr] zeroinitializer }
}, align 8
@dec_src_tmpl = internal global %GstStaticPadTemplate {
  ptr @.str.src, i32 1, i32 0,
  %GstStaticCaps { ptr null, ptr @.str.caps_raw, [4 x ptr] zeroinitializer }
}, align 8

; Encoder GObject property names (28 AV2 spec options)
@.p.bitrate      = private unnamed_addr constant [8 x i8]  c"bitrate\00", align 1
@.p.end_usage    = private unnamed_addr constant [10 x i8] c"end-usage\00", align 1
@.p.qp           = private unnamed_addr constant [3 x i8]  c"qp\00", align 1
@.p.min_q        = private unnamed_addr constant [6 x i8]  c"min-q\00", align 1
@.p.max_q        = private unnamed_addr constant [6 x i8]  c"max-q\00", align 1
@.p.cpu_used     = private unnamed_addr constant [9 x i8]  c"cpu-used\00", align 1
@.p.drop_frame   = private unnamed_addr constant [11 x i8] c"drop-frame\00", align 1
@.p.sb_size      = private unnamed_addr constant [16 x i8] c"superblock-size\00", align 1
@.p.kf_max       = private unnamed_addr constant [18 x i8] c"keyframe-max-dist\00", align 1
@.p.kf_min       = private unnamed_addr constant [18 x i8] c"keyframe-min-dist\00", align 1
@.p.bit_depth    = private unnamed_addr constant [10 x i8] c"bit-depth\00", align 1
@.p.tile_cols    = private unnamed_addr constant [13 x i8] c"tile-columns\00", align 1
@.p.tile_rows    = private unnamed_addr constant [10 x i8] c"tile-rows\00", align 1
@.p.threads      = private unnamed_addr constant [8 x i8]  c"threads\00", align 1
@.p.en_dbf       = private unnamed_addr constant [18 x i8] c"enable-deblocking\00", align 1
@.p.en_cdef      = private unnamed_addr constant [12 x i8] c"enable-cdef\00", align 1
@.p.en_rst       = private unnamed_addr constant [19 x i8] c"enable-restoration\00", align 1
@.p.en_ccso      = private unnamed_addr constant [12 x i8] c"enable-ccso\00", align 1
@.p.en_smooth    = private unnamed_addr constant [20 x i8] c"enable-smooth-intra\00", align 1
@.p.en_paeth     = private unnamed_addr constant [19 x i8] c"enable-paeth-intra\00", align 1
@.p.en_cfl       = private unnamed_addr constant [11 x i8] c"enable-cfl\00", align 1
@.p.en_sr        = private unnamed_addr constant [16 x i8] c"enable-superres\00", align 1
@.p.en_fg        = private unnamed_addr constant [18 x i8] c"enable-film-grain\00", align 1
@.p.en_scc       = private unnamed_addr constant [11 x i8] c"enable-scc\00", align 1
@.p.en_sef       = private unnamed_addr constant [11 x i8] c"enable-sef\00", align 1
@.p.skip_th      = private unnamed_addr constant [15 x i8] c"skip-threshold\00", align 1
@.p.overshoot    = private unnamed_addr constant [14 x i8] c"overshoot-pct\00", align 1
@.p.undershoot   = private unnamed_addr constant [15 x i8] c"undershoot-pct\00", align 1

; Decoder GObject property names (10 AV2 spec options)
@.p.ap_dbf       = private unnamed_addr constant [17 x i8] c"apply-deblocking\00", align 1
@.p.ap_cdef      = private unnamed_addr constant [11 x i8] c"apply-cdef\00", align 1
@.p.ap_rst       = private unnamed_addr constant [18 x i8] c"apply-restoration\00", align 1
@.p.ap_fg        = private unnamed_addr constant [17 x i8] c"apply-film-grain\00", align 1
@.p.op_point     = private unnamed_addr constant [16 x i8] c"operating-point\00", align 1
@.p.out_layers   = private unnamed_addr constant [18 x i8] c"output-all-layers\00", align 1
@.p.strict_conf  = private unnamed_addr constant [19 x i8] c"strict-conformance\00", align 1
@.p.max_delay    = private unnamed_addr constant [16 x i8] c"max-frame-delay\00", align 1
@.p.gpu_accel    = private unnamed_addr constant [10 x i8] c"gpu-accel\00", align 1

; Runtime type IDs and dynamic parent offsets (queried via g_type_query)
@g_enc_type      = internal global i64 0, align 8
@g_dec_type      = internal global i64 0, align 8
@g_enc_priv_off  = internal global i32 0, align 4
@g_dec_priv_off  = internal global i32 0, align 4
@g_elem_cls_sz   = internal global i32 0, align 4

; Exported GStreamer 1.0 plugin descriptor (loaded by GStreamer plugin scanner)
@gst_plugin_desc = dllexport constant %GstPluginDesc {
  i32 1,
  i32 24,
  ptr @.str.plug_name,
  ptr @.str.plug_desc,
  ptr @ironav2_gst_plugin_init,
  ptr @.str.plug_ver,
  ptr @.str.plug_lic,
  ptr @.str.plug_src,
  ptr @.str.plug_pkg,
  ptr @.str.plug_org,
  ptr @.str.plug_dt,
  [4 x ptr] zeroinitializer
}, align 8

; ============================================================================
; 5. Pure-IR Encoder & Decoder Property Defaults, Validation, Get/Set
; ============================================================================

; Encoder property min/max/default tables (28 properties, 0-based)
@enc_prop_min = private constant [28 x i32] [
  i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 64,
  i32 0, i32 0, i32 8, i32 0, i32 0, i32 1, i32 0, i32 0,
  i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0,
  i32 0, i32 0, i32 0, i32 0
], align 4

@enc_prop_max = private constant [28 x i32] [
  i32 500000, i32 3, i32 255, i32 255, i32 255, i32 8, i32 100, i32 256,
  i32 9999, i32 9999, i32 12, i32 6, i32 6, i32 64, i32 1, i32 1,
  i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1,
  i32 1, i32 65535, i32 1000, i32 100
], align 4

@enc_prop_def = private constant [28 x i32] [
  i32 2000, i32 0, i32 64, i32 0, i32 255, i32 4, i32 0, i32 128,
  i32 60, i32 60, i32 8, i32 0, i32 0, i32 4, i32 1, i32 1,
  i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0,
  i32 1, i32 0, i32 0, i32 25
], align 4

; Decoder property min/max/default tables (10 properties, 0-based)
@dec_prop_min = private constant [10 x i32] [
  i32 1, i32 0, i32 0, i32 0, i32 0, i32 -1, i32 0, i32 0, i32 0, i32 0
], align 4

@dec_prop_max = private constant [10 x i32] [
  i32 64, i32 1, i32 1, i32 1, i32 1, i32 31, i32 1, i32 1, i32 16, i32 1
], align 4

@dec_prop_def = private constant [10 x i32] [
  i32 4, i32 1, i32 1, i32 1, i32 1, i32 -1, i32 0, i32 1, i32 0, i32 0
], align 4

define void @ironav2_gst_enc_cfg_init(ptr %cfg) {
entry:
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %cfg, ptr align 4 @enc_prop_def, i64 112, i1 false)
  ret void
}

define void @ironav2_gst_dec_cfg_init(ptr %cfg) {
entry:
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %cfg, ptr align 4 @dec_prop_def, i64 40, i1 false)
  ret void
}

; Validate and set encoder property (prop_id in 1..28). Returns 0 on success, -1 on invalid id/value.
define i32 @ironav2_gst_enc_set_prop(ptr %cfg, i32 %prop_id, i64 %val64) {
entry:
  %lo_ok = icmp sge i32 %prop_id, 1
  %hi_ok = icmp sle i32 %prop_id, 28
  %id_ok = and i1 %lo_ok, %hi_ok
  br i1 %id_ok, label %chk_range, label %err

chk_range:
  %idx = sub i32 %prop_id, 1
  %idx64 = zext i32 %idx to i64
  %pmin = getelementptr inbounds [28 x i32], ptr @enc_prop_min, i64 0, i64 %idx64
  %pmax = getelementptr inbounds [28 x i32], ptr @enc_prop_max, i64 0, i64 %idx64
  %vmin = load i32, ptr %pmin, align 4
  %vmax = load i32, ptr %pmax, align 4
  %v = trunc i64 %val64 to i32
  %ge_min = icmp sge i32 %v, %vmin
  %le_max = icmp sle i32 %v, %vmax
  %in_rng = and i1 %ge_min, %le_max
  br i1 %in_rng, label %chk_special, label %err

chk_special:
  ; superblock-size (id=8) must be 64, 128, or 256
  %is_sb = icmp eq i32 %prop_id, 8
  br i1 %is_sb, label %chk_sb, label %chk_bd

chk_sb:
  %s64  = icmp eq i32 %v, 64
  %s128 = icmp eq i32 %v, 128
  %s256 = icmp eq i32 %v, 256
  %s01  = or i1 %s64, %s128
  %sok  = or i1 %s01, %s256
  br i1 %sok, label %store_val, label %err

chk_bd:
  ; bit-depth (id=11) must be 8, 10, or 12
  %is_bd = icmp eq i32 %prop_id, 11
  br i1 %is_bd, label %chk_bd_v, label %store_val

chk_bd_v:
  %b8  = icmp eq i32 %v, 8
  %b10 = icmp eq i32 %v, 10
  %b12 = icmp eq i32 %v, 12
  %b01 = or i1 %b8, %b10
  %bok = or i1 %b01, %b12
  br i1 %bok, label %store_val, label %err

store_val:
  %pdst = getelementptr inbounds [28 x i32], ptr %cfg, i64 0, i64 %idx64
  store i32 %v, ptr %pdst, align 4
  ret i32 0

err:
  ret i32 -1
}

define i32 @ironav2_gst_enc_get_prop(ptr %cfg, i32 %prop_id, ptr %out_val) {
entry:
  %lo_ok = icmp sge i32 %prop_id, 1
  %hi_ok = icmp sle i32 %prop_id, 28
  %id_ok = and i1 %lo_ok, %hi_ok
  br i1 %id_ok, label %load_v, label %err
load_v:
  %idx = sub i32 %prop_id, 1
  %idx64 = zext i32 %idx to i64
  %psrc = getelementptr inbounds [28 x i32], ptr %cfg, i64 0, i64 %idx64
  %v = load i32, ptr %psrc, align 4
  %v64 = sext i32 %v to i64
  store i64 %v64, ptr %out_val, align 8
  ret i32 0
err:
  ret i32 -1
}

; Validate and set decoder property (prop_id in 1..10). Returns 0 on success, -1 on invalid id/value.
define i32 @ironav2_gst_dec_set_prop(ptr %cfg, i32 %prop_id, i64 %val64) {
entry:
  %lo_ok = icmp sge i32 %prop_id, 1
  %hi_ok = icmp sle i32 %prop_id, 10
  %id_ok = and i1 %lo_ok, %hi_ok
  br i1 %id_ok, label %chk_range, label %err

chk_range:
  %idx = sub i32 %prop_id, 1
  %idx64 = zext i32 %idx to i64
  %pmin = getelementptr inbounds [10 x i32], ptr @dec_prop_min, i64 0, i64 %idx64
  %pmax = getelementptr inbounds [10 x i32], ptr @dec_prop_max, i64 0, i64 %idx64
  %vmin = load i32, ptr %pmin, align 4
  %vmax = load i32, ptr %pmax, align 4
  %v = trunc i64 %val64 to i32
  %ge_min = icmp sge i32 %v, %vmin
  %le_max = icmp sle i32 %v, %vmax
  %in_rng = and i1 %ge_min, %le_max
  br i1 %in_rng, label %store_val, label %err

store_val:
  %pdst = getelementptr inbounds [10 x i32], ptr %cfg, i64 0, i64 %idx64
  store i32 %v, ptr %pdst, align 4
  ret i32 0

err:
  ret i32 -1
}

define i32 @ironav2_gst_dec_get_prop(ptr %cfg, i32 %prop_id, ptr %out_val) {
entry:
  %lo_ok = icmp sge i32 %prop_id, 1
  %hi_ok = icmp sle i32 %prop_id, 10
  %id_ok = and i1 %lo_ok, %hi_ok
  br i1 %id_ok, label %load_v, label %err
load_v:
  %idx = sub i32 %prop_id, 1
  %idx64 = zext i32 %idx to i64
  %psrc = getelementptr inbounds [10 x i32], ptr %cfg, i64 0, i64 %idx64
  %v = load i32, ptr %psrc, align 4
  %v64 = sext i32 %v to i64
  store i64 %v64, ptr %out_val, align 8
  ret i32 0
err:
  ret i32 -1
}

; ============================================================================
; 6. Pure-IR Encode & Decode Core Functions (used by GStreamer & Native Tests)
; ============================================================================

define internal void @gst_copy_u8_plane(ptr %src, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %w, i32 %h) {
entry:
  %w64 = zext i32 %w to i64
  br label %y_loop
y_loop:
  %y = phi i32 [ 0, %entry ], [ %yn, %y_body ]
  %yd = icmp sge i32 %y, %h
  br i1 %yd, label %done, label %y_body
y_body:
  %so = mul i32 %y, %src_stride
  %do = mul i32 %y, %dst_stride
  %so64 = sext i32 %so to i64
  %do64 = sext i32 %do to i64
  %ps = getelementptr inbounds i8, ptr %src, i64 %so64
  %pd = getelementptr inbounds i8, ptr %dst, i64 %do64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pd, ptr align 1 %ps, i64 %w64, i1 false)
  %yn = add i32 %y, 1
  br label %y_loop
done:
  ret void
}

@g_i0_has_la = internal global i32 0, align 4

define void @ironav2_gst_enc_state_init(ptr %st) {
entry:
  call void @llvm.memset.p0.i64(ptr align 8 %st, i8 0, i64 208, i1 false)
  call void @ironav2_gst_enc_cfg_init(ptr %st)
  ret void
}

define void @ironav2_gst_enc_state_free(ptr %st) {
entry:
  %p6  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 6
  %p7  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 7
  %p8  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 8
  %p9  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 9
  %p10 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 10
  %p11 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 11
  %b6  = load ptr, ptr %p6,  align 8
  %b7  = load ptr, ptr %p7,  align 8
  %b8  = load ptr, ptr %p8,  align 8
  %b9  = load ptr, ptr %p9,  align 8
  %b10 = load ptr, ptr %p10, align 8
  %b11 = load ptr, ptr %p11, align 8
  call void @free(ptr %b6)
  call void @free(ptr %b7)
  call void @free(ptr %b8)
  call void @free(ptr %b9)
  call void @free(ptr %b10)
  call void @free(ptr %b11)
  store ptr null, ptr %p6,  align 8
  store ptr null, ptr %p7,  align 8
  store ptr null, ptr %p8,  align 8
  store ptr null, ptr %p9,  align 8
  store ptr null, ptr %p10, align 8
  store ptr null, ptr %p11, align 8
  ret void
}

; Encode one YUV 4:2:0 frame using configured AV2 options into an AV2I-framed temporal unit.
; Returns encoded byte length (> 0) or -1 on error.
define i64 @ironav2_gst_enc_encode_frame(ptr %st, ptr %y_in, ptr %u_in, ptr %v_in,
                                         i32 %y_stride, i32 %uv_stride, i32 %w, i32 %h,
                                         ptr %out_buf, i64 %out_cap) {
entry:
  %ok_cap = icmp uge i64 %out_cap, 32
  %ok_w = icmp sge i32 %w, 16
  %ok_h = icmp sge i32 %h, 16
  %ok0 = and i1 %ok_cap, %ok_w
  %ok = and i1 %ok0, %ok_h
  br i1 %ok, label %chk_alloc, label %err

chk_alloc:
  %p_aw = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 12
  %p_ah = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 13
  %aw = load i32, ptr %p_aw, align 4
  %ah = load i32, ptr %p_ah, align 4
  %eq_w = icmp eq i32 %aw, %w
  %eq_h = icmp eq i32 %ah, %h
  %same = and i1 %eq_w, %eq_h
  br i1 %same, label %do_enc, label %realloc

realloc:
  call void @ironav2_gst_enc_state_free(ptr %st)
  %cw_a = lshr i32 %w, 1
  %ch_a = lshr i32 %h, 1
  %np_y = mul i32 %w, %h
  %np_c = mul i32 %cw_a, %ch_a
  %by_y = zext i32 %np_y to i64
  %by_c = zext i32 %np_c to i64
  %by_y2 = shl i64 %by_y, 1
  %by_c2 = shl i64 %by_c, 1
  %by_y3 = shl i64 %by_y, 2
  %by_c3 = shl i64 %by_c, 2
  %sy = call ptr @calloc(i64 1, i64 %by_y2)
  %su = call ptr @calloc(i64 1, i64 %by_c2)
  %sv = call ptr @calloc(i64 1, i64 %by_c2)
  %ry = call ptr @calloc(i64 1, i64 %by_y3)
  %ru = call ptr @calloc(i64 1, i64 %by_c3)
  %rv = call ptr @calloc(i64 1, i64 %by_c3)
  %p6  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 6
  %p7  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 7
  %p8  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 8
  %p9  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 9
  %p10 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 10
  %p11 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 11
  store ptr %sy, ptr %p6,  align 8
  store ptr %su, ptr %p7,  align 8
  store ptr %sv, ptr %p8,  align 8
  store ptr %ry, ptr %p9,  align 8
  store ptr %ru, ptr %p10, align 8
  store ptr %rv, ptr %p11, align 8
  store i32 %w, ptr %p_aw, align 4
  store i32 %h, ptr %p_ah, align 4
  br label %do_enc

do_enc:
  %q6  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 6
  %q7  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 7
  %q8  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 8
  %q9  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 9
  %q10 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 10
  %q11 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 11
  %src_y = load ptr, ptr %q6,  align 8
  %src_u = load ptr, ptr %q7,  align 8
  %src_v = load ptr, ptr %q8,  align 8
  %ref_y = load ptr, ptr %q9,  align 8
  %ref_u = load ptr, ptr %q10, align 8
  %ref_v = load ptr, ptr %q11, align 8
  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  call void @gst_copy_u8_plane(ptr %y_in, i32 %y_stride, ptr %src_y, i32 %w, i32 %w, i32 %h)
  call void @gst_copy_u8_plane(ptr %u_in, i32 %uv_stride, ptr %src_u, i32 %cw, i32 %cw, i32 %ch)
  call void @gst_copy_u8_plane(ptr %v_in, i32 %uv_stride, ptr %src_v, i32 %cw, i32 %cw, i32 %ch)

  ; Read AV2 config options: qp (idx 2), kf_max (idx 8), skip_th (idx 25), sb_size (idx 7), bit_depth (idx 10)
  %p_qp   = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 2
  %p_kfm  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 8
  %p_skp  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 25
  %p_sb   = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 7
  %p_bd   = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 10
  %p_fc   = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 5
  %qp     = load i32, ptr %p_qp,  align 4
  %kf_max = load i32, ptr %p_kfm, align 4
  %skp_th = load i32, ptr %p_skp, align 4
  %sb_sz  = load i32, ptr %p_sb,  align 4
  %bd     = load i32, ptr %p_bd,  align 4
  %fc     = load i64, ptr %p_fc,  align 8

  ; Determine keyframe vs inter frame (frame 0 or kf_max==0 or fc % kf_max == 0 -> KEY)
  %is_f0 = icmp eq i64 %fc, 0
  %kfm_z = icmp sle i32 %kf_max, 0
  %force_k = or i1 %is_f0, %kfm_z
  br i1 %force_k, label %set_key, label %chk_mod

chk_mod:
  %kfm64 = sext i32 %kf_max to i64
  %rem = urem i64 %fc, %kfm64
  %is_k = icmp eq i64 %rem, 0
  %inter_m = select i1 %is_k, i32 0, i32 1
  br label %run_qt

set_key:
  br label %run_qt

run_qt:
  %is_inter = phi i32 [ 0, %set_key ], [ %inter_m, %chk_mod ]
  ; Write 12-byte AV2I header: "AV2I" | u16 w | u16 h | u8 flags | u8 qp | u8 sb_idx | u8 bd
  %h0 = getelementptr inbounds i8, ptr %out_buf, i64 0
  %h1 = getelementptr inbounds i8, ptr %out_buf, i64 1
  %h2 = getelementptr inbounds i8, ptr %out_buf, i64 2
  %h3 = getelementptr inbounds i8, ptr %out_buf, i64 3
  store i8 65, ptr %h0, align 1 ; 'A'
  store i8 86, ptr %h1, align 1 ; 'V'
  store i8 50, ptr %h2, align 1 ; '2'
  store i8 73, ptr %h3, align 1 ; 'I'
  %w16 = trunc i32 %w to i16
  %h16 = trunc i32 %h to i16
  %pw16 = getelementptr inbounds i8, ptr %out_buf, i64 4
  %ph16 = getelementptr inbounds i8, ptr %out_buf, i64 6
  store i16 %w16, ptr %pw16, align 1
  store i16 %h16, ptr %ph16, align 1
  %is_key_g = icmp eq i32 %is_inter, 0
  %fc_m4_g = and i64 %fc, 7
  %is_l1_g = icmp eq i64 %fc_m4_g, 0
  %do_ref_g = or i1 %is_key_g, %is_l1_g
  %fl_b0 = select i1 %is_key_g, i32 0, i32 3
  %fl_b2 = select i1 %do_ref_g, i32 4, i32 0
  %fl_all = or i32 %fl_b0, %fl_b2
  %fl8 = trunc i32 %fl_all to i8
  %qp8 = trunc i32 %qp to i8
  %sb_is256 = icmp eq i32 %sb_sz, 256
  %sb_is128 = icmp eq i32 %sb_sz, 128
  %sb_i0 = select i1 %sb_is128, i8 1, i8 0
  %sb_i = select i1 %sb_is256, i8 2, i8 %sb_i0
  %bd8 = trunc i32 %bd to i8
  %p_h8  = getelementptr inbounds i8, ptr %out_buf, i64 8
  %p_h9  = getelementptr inbounds i8, ptr %out_buf, i64 9
  %p_h10 = getelementptr inbounds i8, ptr %out_buf, i64 10
  %p_h11 = getelementptr inbounds i8, ptr %out_buf, i64 11
  store i8 %fl8,  ptr %p_h8,  align 1
  store i8 %qp8,  ptr %p_h9,  align 1
  store i8 %sb_i, ptr %p_h10, align 1
  store i8 %bd8,  ptr %p_h11, align 1

  %pay = getelementptr inbounds i8, ptr %out_buf, i64 12
  %pay_cap = sub i64 %out_cap, 12
  %p_ethr = getelementptr inbounds %IronAv2GstEncCfg, ptr %st, i32 0, i32 0, i64 13
  %e_thr = load i32, ptr %p_ethr, align 4
  ; 4-Layer Hierarchical QP: Key (qp-57, or qp-26 in low-bitrate mode skip_th>15)
  %is_key_q = icmp eq i32 %is_inter, 0
  %k_lbr = icmp sgt i32 %skp_th, 15
  %k_off = select i1 %k_lbr, i32 26, i32 57
  %qp_m70 = sub i32 %qp, %k_off
  %qp_lt16 = icmp slt i32 %qp_m70, 16
  %qp_k = select i1 %qp_lt16, i32 16, i32 %qp_m70
  %fc_m16 = and i64 %fc, 15
  %is_l00 = icmp eq i64 %fc_m16, 0
  %fc_m8 = and i64 %fc, 7
  %is_l0 = icmp eq i64 %fc_m8, 0
  %fc_m4 = and i64 %fc, 3
  %is_l1 = icmp eq i64 %fc_m4, 0
  %qp_l00_0 = sub i32 %qp, 40
  %qp_l00_lt = icmp slt i32 %qp_l00_0, 16
  %qp_l00 = select i1 %qp_l00_lt, i32 16, i32 %qp_l00_0
  %qp_l0_0 = sub i32 %qp, 28
  %qp_l0_lt = icmp slt i32 %qp_l0_0, 16
  %qp_l0 = select i1 %qp_l0_lt, i32 16, i32 %qp_l0_0
  %qp_l1_0 = sub i32 %qp, 18
  %qp_l1_lt = icmp slt i32 %qp_l1_0, 16
  %qp_l1 = select i1 %qp_l1_lt, i32 16, i32 %qp_l1_0
  %qp_l2_0 = sub i32 %qp, 8
  %qp_l2_lt = icmp slt i32 %qp_l2_0, 16
  %qp_l2 = select i1 %qp_l2_lt, i32 16, i32 %qp_l2_0
  %qp_p1 = select i1 %is_l1, i32 %qp_l1, i32 %qp_l2
  %qp_p2 = select i1 %is_l0, i32 %qp_l0, i32 %qp_p1
  %qp_p = select i1 %is_l00, i32 %qp_l00, i32 %qp_p2
  %eff_qp = select i1 %is_key_q, i32 %qp_k, i32 %qp_p
  ; Quadratic quadtree split threshold from eff_qp (4..36)
  %sp_q2 = mul i32 %eff_qp, %eff_qp
  %sp_d = lshr i32 %sp_q2, 11
  %sp_th = add i32 %sp_d, 4
  %ny_enc = mul i32 %w, %h
  %nc_enc = mul i32 %cw, %ch
  %ny_enc64 = zext i32 %ny_enc to i64
  %nc_enc64 = zext i32 %nc_enc to i64
  %gold_y_p = getelementptr inbounds i8, ptr %ref_y, i64 %ny_enc64
  %gold_u_p = getelementptr inbounds i8, ptr %ref_u, i64 %nc_enc64
  %gold_v_p = getelementptr inbounds i8, ptr %ref_v, i64 %nc_enc64
  ; Skip redundant dual-ref on (fc & 7)==1 where LAST == GOLDEN; encode dt = min(((fc-1)&7)+1, 7) in bits 2..4
  %is_dt1 = icmp eq i64 %fc_m8, 1
  %no_gold = or i1 %is_key_q, %is_dt1
  %i0_la_v = load i32, ptr @g_i0_has_la, align 4
  %i0_la_on = icmp ne i32 %i0_la_v, 0
  %use_i0_la = and i1 %is_key_q, %i0_la_on
  %gy_arg0 = select i1 %no_gold, ptr null, ptr %gold_y_p
  %gy_arg  = select i1 %use_i0_la, ptr %gold_y_p, ptr %gy_arg0
  %gu_arg = select i1 %no_gold, ptr null, ptr %gold_u_p
  %gv_arg = select i1 %no_gold, ptr null, ptr %gold_v_p
  %fc_m1 = sub i64 %fc, 1
  %dt_c64_0 = and i64 %fc_m1, 7
  %dt_c64_gt = icmp ugt i64 %dt_c64_0, 6
  %dt_c64 = select i1 %dt_c64_gt, i64 6, i64 %dt_c64_0
  %dt_c32 = trunc i64 %dt_c64 to i32
  %dt_sh = shl i32 %dt_c32, 2
  %isi_p = or i32 1, %dt_sh
  %isi_arg = select i1 %is_key_q, i32 0, i32 %isi_p
  %n_pay = call i64 @av2_qt_encode_yuv420_frame_mt_ref(
    ptr %src_y, ptr %src_u, ptr %src_v,
    ptr %ref_y, ptr %ref_u, ptr %ref_v,
    ptr %gy_arg, ptr %gu_arg, ptr %gv_arg,
    i32 %w, i32 %h, i32 %isi_arg, i32 %eff_qp, i32 %sp_th, i32 %skp_th,
    ptr %pay, i64 %pay_cap, i32 %e_thr)
  br i1 %do_ref_g, label %enc_upd_gold, label %enc_done_gold
enc_upd_gold:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gold_y_p, ptr align 1 %ref_y, i64 %ny_enc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gold_u_p, ptr align 1 %ref_u, i64 %nc_enc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gold_v_p, ptr align 1 %ref_v, i64 %nc_enc64, i1 false)
  %l2_off_y = mul i64 %ny_enc64, 3
  %l2_off_c = mul i64 %nc_enc64, 3
  %l2_y_i0 = getelementptr inbounds i8, ptr %ref_y, i64 %l2_off_y
  %l2_u_i0 = getelementptr inbounds i8, ptr %ref_u, i64 %l2_off_c
  %l2_v_i0 = getelementptr inbounds i8, ptr %ref_v, i64 %l2_off_c
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2_y_i0, ptr align 1 %ref_y, i64 %ny_enc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2_u_i0, ptr align 1 %ref_u, i64 %nc_enc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2_v_i0, ptr align 1 %ref_v, i64 %nc_enc64, i1 false)
  br label %enc_done_gold
enc_done_gold:
  %fc_n = add i64 %fc, 1
  store i64 %fc_n, ptr %p_fc, align 8
  %tot = add i64 %n_pay, 12
  ret i64 %tot

err:
  ret i64 -1
}

; Edge-preserving bilateral temporal noise filter on adjacent (P2, B1) luma frames.
; Smooths temporal camera noise/micro-flicker (|a - b| <= 6) while leaving moving edges 100% untouched.
define internal void @gst_bilateral_tf_pair(ptr %p2, ptr %b1, i64 %n) {
entry:
  %ok = icmp ugt i64 %n, 0
  br i1 %ok, label %loop, label %done
loop:
  %i = phi i64 [ 0, %entry ], [ %in, %loop ]
  %pa = getelementptr inbounds i8, ptr %p2, i64 %i
  %pb = getelementptr inbounds i8, ptr %b1, i64 %i
  %a8 = load i8, ptr %pa, align 1
  %b8 = load i8, ptr %pb, align 1
  %a  = zext i8 %a8 to i32
  %b  = zext i8 %b8 to i32
  %d  = sub i32 %b, %a
  %neg = icmp slt i32 %d, 0
  %nd = sub i32 0, %d
  %ad = select i1 %neg, i32 %nd, i32 %d
  ; If |a-b| <= 3: gentle 1/4 sensor-noise blend; else 0 (preserves fine micro-texture & moving edges)
  %le3 = icmp sle i32 %ad, 3
  %a1 = mul i32 %a, 3
  %ab1 = add i32 %a1, %b
  %ab1r = add i32 %ab1, 2
  %na_3 = lshr i32 %ab1r, 2
  %na   = select i1 %le3, i32 %na_3, i32 %a
  %b1b = mul i32 %b, 3
  %ba1 = add i32 %b1b, %a
  %ba1r = add i32 %ba1, 2
  %nb_3 = lshr i32 %ba1r, 2
  %nb   = select i1 %le3, i32 %nb_3, i32 %b
  %na8 = trunc i32 %na to i8
  %nb8 = trunc i32 %nb to i8
  store i8 %na8, ptr %pa, align 1
  store i8 %nb8, ptr %pb, align 1
  %in = add i64 %i, 1
  %cont = icmp ult i64 %in, %n
  br i1 %cont, label %loop, label %done
done:
  ret void
}

; Encode a 2-frame Bidirectional B-Pyramid pair: P2 (at fc+1) + B1 (buffered in b_src at fc).
; Writes SUPERFRAME [12B AV2I | u32 p2_len | P2 | B1] into sf_buf (returns total bytes)
; and 12-byte SHOW_EXISTING_FRAME into se_buf.
define i64 @ironav2_gst_enc_encode_superframe(
    ptr %st, ptr %y_in, ptr %u_in, ptr %v_in,
    i32 %y_stride, i32 %uv_stride, i32 %w, i32 %h,
    ptr %sf_buf, i64 %sf_cap, ptr %se_buf) {
entry:
  %q6  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 6
  %q7  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 7
  %q8  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 8
  %q9  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 9
  %q10 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 10
  %q11 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 11
  %src_y = load ptr, ptr %q6,  align 8
  %src_u = load ptr, ptr %q7,  align 8
  %src_v = load ptr, ptr %q8,  align 8
  %ref_y = load ptr, ptr %q9,  align 8
  %ref_u = load ptr, ptr %q10, align 8
  %ref_v = load ptr, ptr %q11, align 8
  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  %ny = mul i32 %w, %h
  %nc = mul i32 %cw, %ch
  %ny64 = zext i32 %ny to i64
  %nc64 = zext i32 %nc to i64
  ; Copy P2 raw YUV into src (slot 0); B1 raw YUV is already in b_src (slot 1)
  call void @gst_copy_u8_plane(ptr %y_in, i32 %y_stride, ptr %src_y, i32 %w, i32 %w, i32 %h)
  call void @gst_copy_u8_plane(ptr %u_in, i32 %uv_stride, ptr %src_u, i32 %cw, i32 %cw, i32 %ch)
  call void @gst_copy_u8_plane(ptr %v_in, i32 %uv_stride, ptr %src_v, i32 %cw, i32 %cw, i32 %ch)
  %bsrc_y = getelementptr inbounds i8, ptr %src_y, i64 %ny64
  %bsrc_u = getelementptr inbounds i8, ptr %src_u, i64 %nc64
  %bsrc_v = getelementptr inbounds i8, ptr %src_v, i64 %nc64
  %gold_y = getelementptr inbounds i8, ptr %ref_y, i64 %ny64
  %gold_u = getelementptr inbounds i8, ptr %ref_u, i64 %nc64
  %gold_v = getelementptr inbounds i8, ptr %ref_v, i64 %nc64
  %fut_y  = getelementptr inbounds i8, ptr %gold_y, i64 %ny64
  %fut_u  = getelementptr inbounds i8, ptr %gold_u, i64 %nc64
  %fut_v  = getelementptr inbounds i8, ptr %gold_v, i64 %nc64
  %last2_y = getelementptr inbounds i8, ptr %fut_y, i64 %ny64
  %last2_u = getelementptr inbounds i8, ptr %fut_u, i64 %nc64
  %last2_v = getelementptr inbounds i8, ptr %fut_v, i64 %nc64

  %p_qp   = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 2
  %p_skp  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 25
  %p_sb   = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 7
  %p_bd   = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 10
  %p_ethr = getelementptr inbounds %IronAv2GstEncCfg, ptr %st, i32 0, i32 0, i64 13
  %p_fc   = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 5
  %qp     = load i32, ptr %p_qp,   align 4
  %skp_th = load i32, ptr %p_skp,  align 4
  %sb_sz  = load i32, ptr %p_sb,   align 4
  %bd     = load i32, ptr %p_bd,   align 4
  %e_thr  = load i32, ptr %p_ethr, align 4
  %fc_b1  = load i64, ptr %p_fc,   align 8
  %fc_p2  = add i64 %fc_b1, 1

  ; P2 hierarchical QP: standard qp-28; low-bitrate (skip_th>15) 16-frame pyramid:
  ;   L0 (fc_p2%16==0): qp-32, L1 (fc_p2%8==0): qp-20, P2 (other): qp-10
  %sf_lbr = icmp sgt i32 %skp_th, 15
  %m16 = and i64 %fc_p2, 15
  %is_l0 = icmp eq i64 %m16, 0
  %m8  = and i64 %fc_p2, 7
  %is_l1 = icmp eq i64 %m8, 0
  %m4  = and i64 %fc_p2, 3
  %is_l2 = icmp eq i64 %m4, 0
  %p2_off_l0 = select i1 %sf_lbr, i32 32, i32 28
  %p2_off_l1 = select i1 %sf_lbr, i32 20, i32 28
  %p2_off_p2 = select i1 %sf_lbr, i32 10, i32 28
  %q_l0_0 = sub i32 %qp, %p2_off_l0
  %q_l0 = select i1 %is_l0, i32 %q_l0_0, i32 0
  %q_l1_0 = sub i32 %qp, %p2_off_l1
  %q_l2_0 = sub i32 %qp, %p2_off_p2
  %q_p2_0 = sub i32 %qp, %p2_off_p2
  %qp_t1 = select i1 %is_l2, i32 %q_l2_0, i32 %q_p2_0
  %qp_t2 = select i1 %is_l1, i32 %q_l1_0, i32 %qp_t1
  %qp_p2_raw = select i1 %is_l0, i32 %q_l0_0, i32 %qp_t2
  %qp_p2_lt = icmp slt i32 %qp_p2_raw, 16
  %qp_p2 = select i1 %qp_p2_lt, i32 16, i32 %qp_p2_raw
  %sp_p2_q2 = mul i32 %qp_p2, %qp_p2
  %sp_p2_d = lshr i32 %sp_p2_q2, 11
  %sp_p2 = add i32 %sp_p2_d, 4

  ; B1 non-reference bidirectional QP: qp - 3 (or qp in low-bitrate mode skip_th>15)
  %b1_qoff = select i1 %sf_lbr, i32 0, i32 3
  %qp_b1_0 = sub i32 %qp, %b1_qoff
  %qp_b1_gt = icmp sgt i32 %qp_b1_0, 255
  %qp_b1 = select i1 %qp_b1_gt, i32 255, i32 %qp_b1_0
  %sp_b1_q2 = mul i32 %qp_b1, %qp_b1
  %sp_b1_d = lshr i32 %sp_b1_q2, 11
  %sp_b1 = add i32 %sp_b1_d, 4

  ; Low-bitrate (skip_th>15) edge-preserving bilateral temporal pre-filter on P2/B1 luma
  br i1 %sf_lbr, label %tf_go, label %tf_done
tf_go:
  call void @gst_bilateral_tf_pair(ptr %src_y, ptr %bsrc_y, i64 %ny64)
  br label %tf_done
tf_done:

  ; 1. Copy LAST (slot 0) -> FUTURE (slot 2), encode P2 in-place into FUTURE (slot 2)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %fut_y, ptr align 1 %ref_y, i64 %ny64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %fut_u, ptr align 1 %ref_u, i64 %nc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %fut_v, ptr align 1 %ref_v, i64 %nc64, i1 false)
  ; 3-reference P2: fc_p2==2 -> single LAST (isi=1); fc_p2==4 -> LAST+GOLDEN (isi=5); fc_p2>=6 -> LAST+GOLDEN+LAST2 (isi=9, dt=3)
  %p2_no_g = icmp eq i64 %fc_p2, 2
  %p2_has_l2 = icmp uge i64 %fc_p2, 6
  %p2_gy = select i1 %p2_no_g, ptr null, ptr %gold_y
  %p2_gu = select i1 %p2_no_g, ptr null, ptr %gold_u
  %p2_gv = select i1 %p2_no_g, ptr null, ptr %gold_v
  %p2_l2y = select i1 %p2_has_l2, ptr %last2_y, ptr null
  %p2_l2u = select i1 %p2_has_l2, ptr %last2_u, ptr null
  %p2_l2v = select i1 %p2_has_l2, ptr %last2_v, ptr null
  %isi_p2_0 = select i1 %p2_has_l2, i32 9, i32 5
  %isi_p2 = select i1 %p2_no_g, i32 1, i32 %isi_p2_0
  call void @av2_qt_set_enc_last2(ptr %p2_l2y, ptr %p2_l2u, ptr %p2_l2v)
  %p2_pay = getelementptr inbounds i8, ptr %sf_buf, i64 16
  %p2_cap = sub i64 %sf_cap, 16
  %p2_len = call i64 @av2_qt_encode_yuv420_frame_mt_ref(
    ptr %src_y, ptr %src_u, ptr %src_v,
    ptr %fut_y, ptr %fut_u, ptr %fut_v,
    ptr %p2_gy, ptr %p2_gu, ptr %p2_gv,
    i32 %w, i32 %h, i32 %isi_p2, i32 %qp_p2, i32 %sp_p2, i32 %skp_th,
    ptr %p2_pay, i64 %p2_cap, i32 %e_thr)
  call void @av2_qt_set_enc_last2(ptr null, ptr null, ptr null)

  ; Save LAST (slot 0 = P[t-2]) -> LAST2 (slot 3) BEFORE B1 overwrites slot 0!
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %last2_y, ptr align 1 %ref_y, i64 %ny64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %last2_u, ptr align 1 %ref_u, i64 %nc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %last2_v, ptr align 1 %ref_v, i64 %nc64, i1 false)

  ; 2. Encode B1 in-place into LAST (slot 0) using prev=LAST (slot 0 = t-1) and gold=FUTURE (slot 2 = t+1), dt=-1 (isi=29)
  %b1_off = add i64 16, %p2_len
  %b1_pay = getelementptr inbounds i8, ptr %sf_buf, i64 %b1_off
  %b1_cap = sub i64 %sf_cap, %b1_off
  %b1_len = call i64 @av2_qt_encode_yuv420_frame_mt_ref(
    ptr %bsrc_y, ptr %bsrc_u, ptr %bsrc_v,
    ptr %ref_y, ptr %ref_u, ptr %ref_v,
    ptr %fut_y, ptr %fut_u, ptr %fut_v,
    i32 %w, i32 %h, i32 29, i32 %qp_b1, i32 %sp_b1, i32 %skp_th,
    ptr %b1_pay, i64 %b1_cap, i32 %e_thr)

  ; 3. Write 16-byte SUPERFRAME header (AV2I + flags=0x0B + u32 p2_len) into sf_buf
  %w16 = trunc i32 %w to i16
  %h16 = trunc i32 %h to i16
  %qp8 = trunc i32 %qp to i8
  %sb_is256 = icmp eq i32 %sb_sz, 256
  %sb_is128 = icmp eq i32 %sb_sz, 128
  %sb_i0 = select i1 %sb_is128, i8 1, i8 0
  %sb_i = select i1 %sb_is256, i8 2, i8 %sb_i0
  %bd8 = trunc i32 %bd to i8
  store i8 65, ptr %sf_buf, align 1
  %sf1 = getelementptr inbounds i8, ptr %sf_buf, i64 1
  %sf2 = getelementptr inbounds i8, ptr %sf_buf, i64 2
  %sf3 = getelementptr inbounds i8, ptr %sf_buf, i64 3
  store i8 86, ptr %sf1, align 1
  store i8 50, ptr %sf2, align 1
  store i8 73, ptr %sf3, align 1
  %sf_w = getelementptr inbounds i8, ptr %sf_buf, i64 4
  %sf_h = getelementptr inbounds i8, ptr %sf_buf, i64 6
  store i16 %w16, ptr %sf_w, align 1
  store i16 %h16, ptr %sf_h, align 1
  %sf_fl = getelementptr inbounds i8, ptr %sf_buf, i64 8
  %sf_qp = getelementptr inbounds i8, ptr %sf_buf, i64 9
  %sf_sb = getelementptr inbounds i8, ptr %sf_buf, i64 10
  %sf_bd = getelementptr inbounds i8, ptr %sf_buf, i64 11
  store i8 11,    ptr %sf_fl, align 1 ; 0x08 (SUPERFRAME) | 0x03 (INTER)
  store i8 %qp8,  ptr %sf_qp, align 1
  store i8 %sb_i, ptr %sf_sb, align 1
  store i8 %bd8,  ptr %sf_bd, align 1
  %p2_len32 = trunc i64 %p2_len to i32
  %sf_p2l = getelementptr inbounds i8, ptr %sf_buf, i64 12
  store i32 %p2_len32, ptr %sf_p2l, align 1

  ; 4. Write 12-byte SHOW_EXISTING_FRAME header into se_buf (flags = 0x20 | (is_l1 ? 4 : 0))
  store i8 65, ptr %se_buf, align 1
  %se1 = getelementptr inbounds i8, ptr %se_buf, i64 1
  %se2 = getelementptr inbounds i8, ptr %se_buf, i64 2
  %se3 = getelementptr inbounds i8, ptr %se_buf, i64 3
  store i8 86, ptr %se1, align 1
  store i8 50, ptr %se2, align 1
  store i8 73, ptr %se3, align 1
  %se_w = getelementptr inbounds i8, ptr %se_buf, i64 4
  %se_h = getelementptr inbounds i8, ptr %se_buf, i64 6
  store i16 %w16, ptr %se_w, align 1
  store i16 %h16, ptr %se_h, align 1
  %do_g_ref = and i1 %sf_lbr, %is_l0
  %se_fl_v = select i1 %do_g_ref, i8 36, i8 32 ; 0x20 | (0x04 GOLDEN refresh on L0 in low-bitrate mode)
  %se_fl = getelementptr inbounds i8, ptr %se_buf, i64 8
  %se_qp = getelementptr inbounds i8, ptr %se_buf, i64 9
  %se_sb = getelementptr inbounds i8, ptr %se_buf, i64 10
  %se_bd = getelementptr inbounds i8, ptr %se_buf, i64 11
  store i8 %se_fl_v, ptr %se_fl, align 1
  store i8 %qp8,     ptr %se_qp, align 1
  store i8 %sb_i,    ptr %se_sb, align 1
  store i8 %bd8,     ptr %se_bd, align 1

  ; 5. Swap FUTURE (slot 2) -> LAST (slot 0); if L0 GOLDEN refresh, also update GOLDEN & LAST2 (bit-exact with dec_se_upd_gold!)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_y, ptr align 1 %fut_y, i64 %ny64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_u, ptr align 1 %fut_u, i64 %nc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ref_v, ptr align 1 %fut_v, i64 %nc64, i1 false)
  br i1 %do_g_ref, label %sf_upd_gold, label %sf_done
sf_upd_gold:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gold_y,  ptr align 1 %fut_y, i64 %ny64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gold_u,  ptr align 1 %fut_u, i64 %nc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gold_v,  ptr align 1 %fut_v, i64 %nc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %last2_y, ptr align 1 %fut_y, i64 %ny64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %last2_u, ptr align 1 %fut_u, i64 %nc64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %last2_v, ptr align 1 %fut_v, i64 %nc64, i1 false)
  br label %sf_done
sf_done:
  %fc_next = add i64 %fc_b1, 2
  store i64 %fc_next, ptr %p_fc, align 8
  %tot = add i64 %b1_off, %b1_len
  ret i64 %tot
}

define void @ironav2_gst_dec_state_init(ptr %st) {
entry:
  call void @llvm.memset.p0.i64(ptr align 8 %st, i8 0, i64 128, i1 false)
  call void @ironav2_gst_dec_cfg_init(ptr %st)
  ret void
}

define void @ironav2_gst_dec_state_free(ptr %st) {
entry:
  %p14 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 14
  %b14 = load ptr, ptr %p14, align 8
  call void @avm_mt_pool_destroy(ptr %b14)
  store ptr null, ptr %p14, align 8
  %p5  = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 5
  %p6  = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 6
  %p7  = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 7
  %p8  = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 8
  %p9  = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 9
  %p10 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 10
  %p11 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 11
  %b5  = load ptr, ptr %p5,  align 8
  %b6  = load ptr, ptr %p6,  align 8
  %b7  = load ptr, ptr %p7,  align 8
  %b8  = load ptr, ptr %p8,  align 8
  %b9  = load ptr, ptr %p9,  align 8
  %b10 = load ptr, ptr %p10, align 8
  %b11 = load ptr, ptr %p11, align 8
  call void @free(ptr %b5)
  call void @free(ptr %b6)
  call void @free(ptr %b7)
  call void @free(ptr %b8)
  call void @free(ptr %b9)
  call void @free(ptr %b10)
  call void @free(ptr %b11)
  store ptr null, ptr %p5,  align 8
  store ptr null, ptr %p6,  align 8
  store ptr null, ptr %p7,  align 8
  store ptr null, ptr %p8,  align 8
  store ptr null, ptr %p9,  align 8
  store ptr null, ptr %p10, align 8
  store ptr null, ptr %p11, align 8
  %p3 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 3
  store i32 0, ptr %p3, align 4
  ret void
}

; Decode one AV2 Temporal Unit (auto-detects AV2I IronAV2 QT/MSAC or official AVM v15.0.0 OBU)
define i32 @ironav2_gst_dec_decode_tu(ptr %st, ptr %tu, i64 %tu_len,
                                      ptr %y_out, ptr %u_out, ptr %v_out,
                                      i32 %y_stride, i32 %uv_stride,
                                      ptr %w_out, ptr %h_out) {
entry:
  %has_hdr = icmp uge i64 %tu_len, 12
  br i1 %has_hdr, label %chk_magic, label %try_avm

chk_magic:
  %m0 = load i8, ptr %tu, align 1
  %p1 = getelementptr inbounds i8, ptr %tu, i64 1
  %p2 = getelementptr inbounds i8, ptr %tu, i64 2
  %p3 = getelementptr inbounds i8, ptr %tu, i64 3
  %m1 = load i8, ptr %p1, align 1
  %m2 = load i8, ptr %p2, align 1
  %m3 = load i8, ptr %p3, align 1
  %e0 = icmp eq i8 %m0, 65
  %e1 = icmp eq i8 %m1, 86
  %e2 = icmp eq i8 %m2, 50
  %e3 = icmp eq i8 %m3, 73
  %e01 = and i1 %e0, %e1
  %e23 = and i1 %e2, %e3
  %is_av2i = and i1 %e01, %e23
  br i1 %is_av2i, label %dec_av2i, label %try_avm

dec_av2i:
  %pw16 = getelementptr inbounds i8, ptr %tu, i64 4
  %ph16 = getelementptr inbounds i8, ptr %tu, i64 6
  %w16 = load i16, ptr %pw16, align 1
  %h16 = load i16, ptr %ph16, align 1
  %w = zext i16 %w16 to i32
  %h = zext i16 %h16 to i32
  %p_aw = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 12
  %p_ah = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 13
  %aw = load i32, ptr %p_aw, align 4
  %ah = load i32, ptr %p_ah, align 4
  %eq_w = icmp eq i32 %aw, %w
  %eq_h = icmp eq i32 %ah, %h
  %same = and i1 %eq_w, %eq_h
  br i1 %same, label %run_qt_dec, label %alloc_qt

alloc_qt:
  %p9_o  = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 9
  %p10_o = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 10
  %p11_o = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 11
  %o9  = load ptr, ptr %p9_o,  align 8
  %o10 = load ptr, ptr %p10_o, align 8
  %o11 = load ptr, ptr %p11_o, align 8
  call void @free(ptr %o9)
  call void @free(ptr %o10)
  call void @free(ptr %o11)
  %cw_a = lshr i32 %w, 1
  %ch_a = lshr i32 %h, 1
  %ny = mul i32 %w, %h
  %nc = mul i32 %cw_a, %ch_a
  %ny64 = zext i32 %ny to i64
  %nc64 = zext i32 %nc to i64
  %ny64_2 = shl i64 %ny64, 1
  %nc64_2 = shl i64 %nc64, 1
  %ny64_3 = shl i64 %ny64, 2
  %nc64_3 = shl i64 %nc64, 2
  %ry_n = call ptr @calloc(i64 1, i64 %ny64_3)
  %ru_n = call ptr @calloc(i64 1, i64 %nc64_3)
  %rv_n = call ptr @calloc(i64 1, i64 %nc64_3)
  store ptr %ry_n, ptr %p9_o,  align 8
  store ptr %ru_n, ptr %p10_o, align 8
  store ptr %rv_n, ptr %p11_o, align 8
  store i32 %w, ptr %p_aw, align 4
  store i32 %h, ptr %p_ah, align 4
  %p_smap_i = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 4
  store i32 228, ptr %p_smap_i, align 4 ; (l2=3<<6)|(fut=2<<4)|(gold=1<<2)|last=0
  br label %run_qt_dec

run_qt_dec:
  %p9  = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 9
  %p10 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 10
  %p11 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 11
  %ry_base = load ptr, ptr %p9,  align 8
  %ru_base = load ptr, ptr %p10, align 8
  %rv_base = load ptr, ptr %p11, align 8
  %p_smap = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 4
  %smap0 = load i32, ptr %p_smap, align 4
  %smap_z = icmp eq i32 %smap0, 0
  %smap = select i1 %smap_z, i32 228, i32 %smap0
  %s_last = and i32 %smap, 3
  %s_g0   = lshr i32 %smap, 2
  %s_gold = and i32 %s_g0, 3
  %s_f0   = lshr i32 %smap, 4
  %s_fut  = and i32 %s_f0, 3
  %s_l0   = lshr i32 %smap, 6
  %s_l2   = and i32 %s_l0, 3
  %p_dthr0 = getelementptr inbounds %IronAv2GstDecCfg, ptr %st, i32 0, i32 0, i64 0
  %d_thr0 = load i32, ptr %p_dthr0, align 4
  %cw_d = lshr i32 %w, 1
  %ch_d = lshr i32 %h, 1
  %ny_d = mul i32 %w, %h
  %nc_d = mul i32 %cw_d, %ch_d
  %ny_d64 = zext i32 %ny_d to i64
  %nc_d64 = zext i32 %nc_d to i64
  %sl_64 = zext i32 %s_last to i64
  %sg_64 = zext i32 %s_gold to i64
  %sf_64 = zext i32 %s_fut  to i64
  %s2_64 = zext i32 %s_l2   to i64
  %oy_last = mul i64 %sl_64, %ny_d64
  %oc_last = mul i64 %sl_64, %nc_d64
  %oy_gold = mul i64 %sg_64, %ny_d64
  %oc_gold = mul i64 %sg_64, %nc_d64
  %oy_fut  = mul i64 %sf_64, %ny_d64
  %oc_fut  = mul i64 %sf_64, %nc_d64
  %oy_l2   = mul i64 %s2_64, %ny_d64
  %oc_l2   = mul i64 %s2_64, %nc_d64
  %ry    = getelementptr inbounds i8, ptr %ry_base, i64 %oy_last
  %ru    = getelementptr inbounds i8, ptr %ru_base, i64 %oc_last
  %rv    = getelementptr inbounds i8, ptr %rv_base, i64 %oc_last
  %gy_d  = getelementptr inbounds i8, ptr %ry_base, i64 %oy_gold
  %gu_d  = getelementptr inbounds i8, ptr %ru_base, i64 %oc_gold
  %gv_d  = getelementptr inbounds i8, ptr %rv_base, i64 %oc_gold
  %fy_d  = getelementptr inbounds i8, ptr %ry_base, i64 %oy_fut
  %fu_d  = getelementptr inbounds i8, ptr %ru_base, i64 %oc_fut
  %fv_d  = getelementptr inbounds i8, ptr %rv_base, i64 %oc_fut
  %l2y_d = getelementptr inbounds i8, ptr %ry_base, i64 %oy_l2
  %l2u_d = getelementptr inbounds i8, ptr %ru_base, i64 %oc_l2
  %l2v_d = getelementptr inbounds i8, ptr %rv_base, i64 %oc_l2
  %p_fl8_0 = getelementptr inbounds i8, ptr %tu, i64 8
  %dfl8_0 = load i8, ptr %p_fl8_0, align 1
  %dfl_0 = zext i8 %dfl8_0 to i32
  %is_se_b = and i32 %dfl_0, 32
  %is_se = icmp ne i32 %is_se_b, 0
  br i1 %is_se, label %dec_show_existing, label %chk_sf

dec_show_existing:
  ; SHOW_EXISTING_FRAME (flags & 0x20): O(1) zero-copy DPB rotation:
  ; new_last = s_fut, new_l2 = s_last, new_fut = s_l2, new_gold = s_gold
  %ns_g = shl i32 %s_gold, 2
  %ns_f = shl i32 %s_l2, 4
  %ns_2 = shl i32 %s_last, 6
  %ns0  = or i32 %s_fut, %ns_g
  %ns1  = or i32 %ns0, %ns_f
  %ns_m = or i32 %ns1, %ns_2
  store i32 %ns_m, ptr %p_smap, align 4
  %se_rf = and i32 %dfl_0, 4
  %se_upd_g = icmp ne i32 %se_rf, 0
  br i1 %se_upd_g, label %dec_se_upd_gold, label %post_qt
dec_se_upd_gold:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gy_d, ptr align 1 %fy_d, i64 %ny_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gu_d, ptr align 1 %fu_d, i64 %nc_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gv_d, ptr align 1 %fv_d, i64 %nc_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ry,   ptr align 1 %fy_d, i64 %ny_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %ru,   ptr align 1 %fu_d, i64 %nc_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %rv,   ptr align 1 %fv_d, i64 %nc_d64, i1 false)
  br label %post_qt

chk_sf:
  %is_sf_b = and i32 %dfl_0, 8
  %is_sf = icmp ne i32 %is_sf_b, 0
  br i1 %is_sf, label %dec_superframe, label %dec_single

dec_superframe:
  ; SUPERFRAME (flags & 0x08): [12-byte AV2I | u32 p2_len | P2 payload | B1 payload]
  %has_sf_hdr = icmp uge i64 %tu_len, 18
  br i1 %has_sf_hdr, label %dec_sf_go, label %fail
dec_sf_go:
  %p_p2len = getelementptr inbounds i8, ptr %tu, i64 12
  %p2_len32 = load i32, ptr %p_p2len, align 1
  %p2_len = zext i32 %p2_len32 to i64
  %p2_end = add i64 16, %p2_len
  %sf_ok = icmp ule i64 %p2_end, %tu_len
  br i1 %sf_ok, label %dec_sf_run, label %fail
dec_sf_run:
  %p2_pay = getelementptr inbounds i8, ptr %tu, i64 16
  %b1_pay = getelementptr inbounds i8, ptr %tu, i64 %p2_end
  %b1_len = sub i64 %tu_len, %p2_end
  ; 1. Decode P2 directly into FUTURE slot reading prev=LAST, gold=GOLDEN, last2=LAST2 — ZERO copy!
  call void @av2_qt_set_dec_last2(ptr %l2y_d, ptr %l2u_d, ptr %l2v_d)
  %rc_p2 = call i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr %p2_pay, i64 %p2_len, ptr %fy_d, ptr %fu_d, ptr %fv_d, ptr %ry, ptr %ru, ptr %rv, ptr %gy_d, ptr %gu_d, ptr %gv_d, i32 %w, i32 %h, i32 %d_thr0)
  call void @av2_qt_set_dec_last2(ptr null, ptr null, ptr null)
  %ok_p2 = icmp eq i32 %rc_p2, 0
  br i1 %ok_p2, label %dec_sf_b1, label %fail
dec_sf_b1:
  ; 2. Decode non-reference B1 DIRECTLY into (y_out, u_out, v_out) when strides are packed — ZERO copy!
  %st_y_ok = icmp eq i32 %y_stride, %w
  %st_u_ok = icmp eq i32 %uv_stride, %cw_d
  %can_direct = and i1 %st_y_ok, %st_u_ok
  br i1 %can_direct, label %dec_sf_b1_direct, label %dec_sf_b1_buf
dec_sf_b1_direct:
  %rc_b1d = call i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr %b1_pay, i64 %b1_len, ptr %y_out, ptr %u_out, ptr %v_out, ptr %ry, ptr %ru, ptr %rv, ptr %fy_d, ptr %fu_d, ptr %fv_d, i32 %w, i32 %h, i32 %d_thr0)
  %ok_b1d = icmp eq i32 %rc_b1d, 0
  br i1 %ok_b1d, label %post_qt_dims, label %fail
dec_sf_b1_buf:
  %rc_b1 = call i32 @av2_qt_decode_yuv420_frame_mt_prev(ptr %b1_pay, i64 %b1_len, ptr %l2y_d, ptr %l2u_d, ptr %l2v_d, ptr %ry, ptr %ru, ptr %rv, ptr %fy_d, ptr %fu_d, ptr %fv_d, i32 %w, i32 %h, i32 %d_thr0)
  %ok_b1 = icmp eq i32 %rc_b1, 0
  br i1 %ok_b1, label %post_qt, label %fail

dec_single:
  %pay = getelementptr inbounds i8, ptr %tu, i64 12
  %plen = sub i64 %tu_len, 12
  %rc = call i32 @av2_qt_decode_yuv420_frame_mt_ref(ptr %pay, i64 %plen, ptr %ry, ptr %ru, ptr %rv, ptr %gy_d, ptr %gu_d, ptr %gv_d, i32 %w, i32 %h, i32 %d_thr0)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %chk_dec_gold, label %fail

chk_dec_gold:
  %p_fl8 = getelementptr inbounds i8, ptr %tu, i64 8
  %dfl8 = load i8, ptr %p_fl8, align 1
  %dfl = zext i8 %dfl8 to i32
  %d_is_key = icmp eq i32 %dfl, 0
  %d_rf = and i32 %dfl, 4
  %d_has_rf = icmp ne i32 %d_rf, 0
  %d_upd_g = or i1 %d_is_key, %d_has_rf
  br i1 %d_upd_g, label %dec_upd_gold, label %post_qt
dec_upd_gold:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gy_d, ptr align 1 %ry, i64 %ny_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gu_d, ptr align 1 %ru, i64 %nc_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %gv_d, ptr align 1 %rv, i64 %nc_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2y_d, ptr align 1 %ry, i64 %ny_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2u_d, ptr align 1 %ru, i64 %nc_d64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %l2v_d, ptr align 1 %rv, i64 %nc_d64, i1 false)
  br label %post_qt

post_qt:
  %out_sy = phi ptr [ %fy_d, %dec_show_existing ], [ %fy_d, %dec_se_upd_gold ], [ %l2y_d, %dec_sf_b1_buf ], [ %ry, %chk_dec_gold ], [ %ry, %dec_upd_gold ]
  %out_su = phi ptr [ %fu_d, %dec_show_existing ], [ %fu_d, %dec_se_upd_gold ], [ %l2u_d, %dec_sf_b1_buf ], [ %ru, %chk_dec_gold ], [ %ru, %dec_upd_gold ]
  %out_sv = phi ptr [ %fv_d, %dec_show_existing ], [ %fv_d, %dec_se_upd_gold ], [ %l2v_d, %dec_sf_b1_buf ], [ %rv, %chk_dec_gold ], [ %rv, %dec_upd_gold ]
  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  call void @gst_copy_u8_plane(ptr %out_sy, i32 %w, ptr %y_out, i32 %y_stride, i32 %w, i32 %h)
  call void @gst_copy_u8_plane(ptr %out_su, i32 %cw, ptr %u_out, i32 %uv_stride, i32 %cw, i32 %ch)
  call void @gst_copy_u8_plane(ptr %out_sv, i32 %cw, ptr %v_out, i32 %uv_stride, i32 %cw, i32 %ch)
  br label %post_qt_dims
post_qt_dims:
  %has_wo = icmp ne ptr %w_out, null
  br i1 %has_wo, label %st_wo, label %chk_ho
st_wo:
  store i32 %w, ptr %w_out, align 4
  br label %chk_ho
chk_ho:
  %has_ho = icmp ne ptr %h_out, null
  br i1 %has_ho, label %st_ho, label %ret_ok
st_ho:
  store i32 %h, ptr %h_out, align 4
  br label %ret_ok

try_avm:
  ; Official AVM v15.0.0 OBU temporal unit decode
  %p_init = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 3
  %inited = load i32, ptr %p_init, align 4
  %is_init = icmp ne i32 %inited, 0
  br i1 %is_init, label %call_avm, label %init_avm

init_avm:
  ; Allocate AvmInterCtx (200 KB), AvmCoreCtx (400 KB), mi_grid (4K max: 1024*540*16 = 8.9 MB), DPB (8 x 4K 4:2:0)
  %ictx = call ptr @calloc(i64 1, i64 200000)
  %core = call ptr @calloc(i64 1, i64 400000)
  %mig  = call ptr @calloc(i64 1, i64 9000000)
  %dpb  = call ptr @calloc(i64 1, i64 99532800) ; 8 * (3840*2160*3/2)
  %p5 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 5
  %p6 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 6
  %p7 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 7
  %p8 = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 8
  store ptr %ictx, ptr %p5, align 8
  store ptr %core, ptr %p6, align 8
  store ptr %mig,  ptr %p7, align 8
  store ptr %dpb,  ptr %p8, align 8
  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mig, ptr %dpb, i64 8294400, i64 2073600)
  %p_dthr1 = getelementptr inbounds %IronAv2GstDecCfg, ptr %st, i32 0, i32 0, i64 0
  %d_thr1 = load i32, ptr %p_dthr1, align 4
  %use_mt_d = icmp sgt i32 %d_thr1, 1
  br i1 %use_mt_d, label %mk_dpool, label %no_dpool
mk_dpool:
  %dpool = call ptr @avm_mt_pool_create(i32 %d_thr1)
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %dpool)
  %p14_s = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 14
  store ptr %dpool, ptr %p14_s, align 8
  br label %no_dpool
no_dpool:
  store i32 1, ptr %p_init, align 4
  br label %call_avm

call_avm:
  %p5_c = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 5
  %ictx_c = load ptr, ptr %p5_c, align 8
  %arc = call i32 @avm_v15_dec_frame(ptr %ictx_c, ptr %tu, i64 %tu_len,
                                    ptr %y_out, ptr %u_out, ptr %v_out,
                                    i32 %y_stride, i32 %uv_stride, ptr %w_out, ptr %h_out)
  ret i32 %arc

ret_ok:
  ret i32 0
fail:
  ret i32 -1
}

; ============================================================================
; 7. GStreamer 1.0 GObject / GstVideoEncoder / GstVideoDecoder Callbacks
; ============================================================================

define internal ptr @enc_priv(ptr %obj) alwaysinline {
  %off = load i32, ptr @g_enc_priv_off, align 4
  %off64 = zext i32 %off to i64
  %p = getelementptr inbounds i8, ptr %obj, i64 %off64
  ret ptr %p
}

define internal ptr @dec_priv(ptr %obj) alwaysinline {
  %off = load i32, ptr @g_dec_priv_off, align 4
  %off64 = zext i32 %off to i64
  %p = getelementptr inbounds i8, ptr %obj, i64 %off64
  ret ptr %p
}

define internal void @gst_ironav2_enc_set_property(ptr %obj, i32 %prop_id, ptr %val, ptr %pspec) {
entry:
  %st = call ptr @enc_priv(ptr %obj)
  %is_bool0 = icmp sge i32 %prop_id, 15
  %is_bool1 = icmp sle i32 %prop_id, 25
  %is_bool  = and i1 %is_bool0, %is_bool1
  br i1 %is_bool, label %rd_bool, label %chk_int
rd_bool:
  %bv = call i32 @g_value_get_boolean(ptr %val)
  %bv64 = sext i32 %bv to i64
  %_r0 = call i32 @ironav2_gst_enc_set_prop(ptr %st, i32 %prop_id, i64 %bv64)
  ret void
chk_int:
  %is_int = icmp eq i32 %prop_id, 2
  br i1 %is_int, label %rd_int, label %rd_uint
rd_int:
  %iv = call i32 @g_value_get_int(ptr %val)
  %iv64 = sext i32 %iv to i64
  %_r1 = call i32 @ironav2_gst_enc_set_prop(ptr %st, i32 %prop_id, i64 %iv64)
  ret void
rd_uint:
  %uv = call i32 @g_value_get_uint(ptr %val)
  %uv64 = zext i32 %uv to i64
  %_r2 = call i32 @ironav2_gst_enc_set_prop(ptr %st, i32 %prop_id, i64 %uv64)
  ret void
}

define internal void @gst_ironav2_enc_get_property(ptr %obj, i32 %prop_id, ptr %val, ptr %pspec) {
entry:
  %st = call ptr @enc_priv(ptr %obj)
  %out = alloca i64, align 8
  store i64 0, ptr %out, align 8
  %_r = call i32 @ironav2_gst_enc_get_prop(ptr %st, i32 %prop_id, ptr %out)
  %v64 = load i64, ptr %out, align 8
  %v32 = trunc i64 %v64 to i32
  %is_bool0 = icmp sge i32 %prop_id, 15
  %is_bool1 = icmp sle i32 %prop_id, 25
  %is_bool  = and i1 %is_bool0, %is_bool1
  br i1 %is_bool, label %wr_bool, label %chk_int
wr_bool:
  call void @g_value_set_boolean(ptr %val, i32 %v32)
  ret void
chk_int:
  %is_int = icmp eq i32 %prop_id, 2
  br i1 %is_int, label %wr_int, label %wr_uint
wr_int:
  call void @g_value_set_int(ptr %val, i32 %v32)
  ret void
wr_uint:
  call void @g_value_set_uint(ptr %val, i32 %v32)
  ret void
}

define internal void @gst_ironav2_dec_set_property(ptr %obj, i32 %prop_id, ptr %val, ptr %pspec) {
entry:
  %st = call ptr @dec_priv(ptr %obj)
  %is_int = icmp eq i32 %prop_id, 6
  br i1 %is_int, label %rd_int, label %chk_uint
rd_int:
  %iv = call i32 @g_value_get_int(ptr %val)
  %iv64 = sext i32 %iv to i64
  %_r0 = call i32 @ironav2_gst_dec_set_prop(ptr %st, i32 %prop_id, i64 %iv64)
  ret void
chk_uint:
  %u1 = icmp eq i32 %prop_id, 1
  %u9 = icmp eq i32 %prop_id, 9
  %is_u = or i1 %u1, %u9
  br i1 %is_u, label %rd_uint, label %rd_bool
rd_uint:
  %uv = call i32 @g_value_get_uint(ptr %val)
  %uv64 = zext i32 %uv to i64
  %_r1 = call i32 @ironav2_gst_dec_set_prop(ptr %st, i32 %prop_id, i64 %uv64)
  ret void
rd_bool:
  %bv = call i32 @g_value_get_boolean(ptr %val)
  %bv64 = sext i32 %bv to i64
  %_r2 = call i32 @ironav2_gst_dec_set_prop(ptr %st, i32 %prop_id, i64 %bv64)
  ret void
}

define internal void @gst_ironav2_dec_get_property(ptr %obj, i32 %prop_id, ptr %val, ptr %pspec) {
entry:
  %st = call ptr @dec_priv(ptr %obj)
  %out = alloca i64, align 8
  store i64 0, ptr %out, align 8
  %_r = call i32 @ironav2_gst_dec_get_prop(ptr %st, i32 %prop_id, ptr %out)
  %v64 = load i64, ptr %out, align 8
  %v32 = trunc i64 %v64 to i32
  %is_int = icmp eq i32 %prop_id, 6
  br i1 %is_int, label %wr_int, label %chk_uint
wr_int:
  call void @g_value_set_int(ptr %val, i32 %v32)
  ret void
chk_uint:
  %u1 = icmp eq i32 %prop_id, 1
  %u9 = icmp eq i32 %prop_id, 9
  %is_u = or i1 %u1, %u9
  br i1 %is_u, label %wr_uint, label %wr_bool
wr_uint:
  call void @g_value_set_uint(ptr %val, i32 %v32)
  ret void
wr_bool:
  call void @g_value_set_boolean(ptr %val, i32 %v32)
  ret void
}

; GstVideoEncoder vtable callbacks
define internal i32 @gst_ironav2_enc_start(ptr %enc) {
  %st = call ptr @enc_priv(ptr %enc)
  %p_fc = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 5
  store i64 0, ptr %p_fc, align 8
  ret i32 1
}

define internal i32 @gst_ironav2_enc_stop(ptr %enc) {
  %st = call ptr @enc_priv(ptr %enc)
  call void @ironav2_gst_enc_state_free(ptr %st)
  ret i32 1
}

define internal i32 @gst_ironav2_enc_set_format(ptr %enc, ptr %state) {
  ; Store negotiated width/height from GstVideoCodecState->info (+24/+28)
  %st = call ptr @enc_priv(ptr %enc)
  %p_sw = getelementptr inbounds i8, ptr %state, i64 24
  %p_sh = getelementptr inbounds i8, ptr %state, i64 28
  %sw = load i32, ptr %p_sw, align 4
  %sh = load i32, ptr %p_sh, align 4
  %p_w = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 1
  %p_h = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 2
  store i32 %sw, ptr %p_w, align 4
  store i32 %sh, ptr %p_h, align 4
  ; Save 152-byte GstVideoInfo (state + 8) in field 14 for exact GstVideoFrame stride/offset mapping
  %p_vi = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 14
  %old_vi = load ptr, ptr %p_vi, align 8
  %has_old = icmp ne ptr %old_vi, null
  br i1 %has_old, label %free_vi, label %alloc_vi
free_vi:
  call void @free(ptr %old_vi)
  br label %alloc_vi
alloc_vi:
  %vi_buf = call ptr @malloc(i64 152)
  %src_vi = getelementptr inbounds i8, ptr %state, i64 8
  call void @llvm.memcpy.p0.p0.i64(ptr %vi_buf, ptr %src_vi, i64 152, i1 false)
  store ptr %vi_buf, ptr %p_vi, align 8
  ; Negotiate video/x-av2 output caps with downstream
  %caps = call ptr @gst_caps_from_string(ptr @.str.caps_av2_out)
  %out_st = call ptr @gst_video_encoder_set_output_state(ptr %enc, ptr %caps, ptr %state)
  %ok = icmp ne ptr %out_st, null
  br i1 %ok, label %unref, label %fail
unref:
  call void @gst_video_codec_state_unref(ptr %out_st)
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @gst_ironav2_enc_handle_frame(ptr %enc, ptr %frame) {
entry:
  ; GstVideoCodecFrame: input_buffer at offset 56, output_buffer at offset 64 (GStreamer 1.x 64-bit ABI)
  %st = call ptr @enc_priv(ptr %enc)
  %p_w = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 1
  %p_h = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 2
  %w0 = load i32, ptr %p_w, align 4
  %h0 = load i32, ptr %p_h, align 4
  %w_z = icmp sle i32 %w0, 0
  %h_z = icmp sle i32 %h0, 0
  %w = select i1 %w_z, i32 320, i32 %w0
  %h = select i1 %h_z, i32 240, i32 %h0
  %p_ib = getelementptr inbounds i8, ptr %frame, i64 56
  %ibuf = load ptr, ptr %p_ib, align 8
  %has_ib = icmp ne ptr %ibuf, null
  br i1 %has_ib, label %map_in, label %finish

map_in:
  %vframe = alloca [664 x i8], align 8
  %omap = alloca %GstMapInfo, align 8
  %p_vi2 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 14
  %vinfo = load ptr, ptr %p_vi2, align 8
  %has_vi = icmp ne ptr %vinfo, null
  br i1 %has_vi, label %do_vmap, label %finish

do_vmap:
  %mok = call i32 @gst_video_frame_map(ptr %vframe, ptr %vinfo, ptr %ibuf, i32 1) ; GST_MAP_READ=1
  %m_ok = icmp ne i32 %mok, 0
  br i1 %m_ok, label %alloc_out, label %finish

alloc_out:
  ; Extract exact GstVideoMeta-aware plane pointers (data[0..2] @ +184,+192,+200) and strides (+104,+108)
  %p_yptr = getelementptr inbounds i8, ptr %vframe, i64 184
  %p_uptr = getelementptr inbounds i8, ptr %vframe, i64 192
  %p_vptr = getelementptr inbounds i8, ptr %vframe, i64 200
  %p_ystr = getelementptr inbounds i8, ptr %vframe, i64 104
  %p_ustr = getelementptr inbounds i8, ptr %vframe, i64 108
  %y_in   = load ptr, ptr %p_yptr, align 8
  %u_in   = load ptr, ptr %p_uptr, align 8
  %v_in   = load ptr, ptr %p_vptr, align 8
  %y_str  = load i32, ptr %p_ystr, align 4
  %uv_str = load i32, ptr %p_ustr, align 4
  %ysz32 = mul i32 %w, %h
  %ysz64 = zext i32 %ysz32 to i64

  ; 2-Frame Bidirectional B-Pyramid scheduling:
  ; Keyframe (fc == 0 or kf_max <= 0 or fc % kf_max == 0): encode immediately as I-frame
  ; Odd inter frame (pending_frame == null): buffer raw YUV in b_src and hold frame
  ; Even inter frame (pending_frame != null): encode SUPERFRAME (P2+B1) -> pending_frame, SHOW_EXISTING -> frame
  %p_fc_h  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 5
  %p_kfm_h = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 0, i32 0, i64 8
  %p_pf_h  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 15
  %fc_h    = load i64, ptr %p_fc_h, align 8
  %kfm_h   = load i32, ptr %p_kfm_h, align 4
  %pf_h    = load ptr, ptr %p_pf_h, align 8
  %has_pf  = icmp ne ptr %pf_h, null
  br i1 %has_pf, label %chk_pf_k, label %chk_key_h

chk_pf_k:
  %pf_is_f0 = icmp eq i64 %fc_h, 0
  br i1 %pf_is_f0, label %do_i0_with_la, label %do_superframe

chk_key_h:
  %is_f0_h = icmp eq i64 %fc_h, 0
  %kfm_z_h = icmp sle i32 %kfm_h, 0
  %kfm_gt0 = icmp sgt i32 %kfm_h, 0
  %hold_f0 = and i1 %is_f0_h, %kfm_gt0
  br i1 %hold_f0, label %hold_b_frame, label %chk_key_h2

chk_key_h2:
  %force_k_h = or i1 %is_f0_h, %kfm_z_h
  br i1 %force_k_h, label %single_enc, label %chk_kfm_h

chk_kfm_h:
  %kfm64_h = sext i32 %kfm_h to i64
  %rem_h = urem i64 %fc_h, %kfm64_h
  %is_k_h = icmp eq i64 %rem_h, 0
  br i1 %is_k_h, label %single_enc, label %hold_b_frame

hold_b_frame:
  ; Ensure enc src/ref buffers exist (needed when holding f0 for I0 lookahead)
  %q6_b = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 6
  %q7_b = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 7
  %q8_b = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 8
  %sy_b0 = load ptr, ptr %q6_b, align 8
  %need_ab = icmp eq ptr %sy_b0, null
  br i1 %need_ab, label %hb_alloc, label %hb_copy
hb_alloc:
  %cw_ba = lshr i32 %w, 1
  %ch_ba = lshr i32 %h, 1
  %nc_ba = mul i32 %cw_ba, %ch_ba
  %nc64_ba = zext i32 %nc_ba to i64
  %by_y2_a = shl i64 %ysz64, 1
  %by_c2_a = shl i64 %nc64_ba, 1
  %by_y3_a = shl i64 %ysz64, 2
  %by_c3_a = shl i64 %nc64_ba, 2
  %sy_a = call ptr @calloc(i64 1, i64 %by_y2_a)
  %su_a = call ptr @calloc(i64 1, i64 %by_c2_a)
  %sv_a = call ptr @calloc(i64 1, i64 %by_c2_a)
  %ry_a = call ptr @calloc(i64 1, i64 %by_y3_a)
  %ru_a = call ptr @calloc(i64 1, i64 %by_c3_a)
  %rv_a = call ptr @calloc(i64 1, i64 %by_c3_a)
  %q9_a  = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 9
  %q10_a = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 10
  %q11_a = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 11
  %paw_a = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 12
  %pah_a = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 13
  store ptr %sy_a, ptr %q6_b, align 8
  store ptr %su_a, ptr %q7_b, align 8
  store ptr %sv_a, ptr %q8_b, align 8
  store ptr %ry_a, ptr %q9_a, align 8
  store ptr %ru_a, ptr %q10_a, align 8
  store ptr %rv_a, ptr %q11_a, align 8
  store i32 %w, ptr %paw_a, align 4
  store i32 %h, ptr %pah_a, align 4
  br label %hb_copy
hb_copy:
  ; Copy frame raw YUV into b_src (slot 1 of src_y/u/v) and defer finish_frame
  %sy_b = load ptr, ptr %q6_b, align 8
  %su_b = load ptr, ptr %q7_b, align 8
  %sv_b = load ptr, ptr %q8_b, align 8
  %cw_b = lshr i32 %w, 1
  %ch_b = lshr i32 %h, 1
  %nc_b = mul i32 %cw_b, %ch_b
  %nc64_b = zext i32 %nc_b to i64
  %bsy = getelementptr inbounds i8, ptr %sy_b, i64 %ysz64
  %bsu = getelementptr inbounds i8, ptr %su_b, i64 %nc64_b
  %bsv = getelementptr inbounds i8, ptr %sv_b, i64 %nc64_b
  call void @gst_copy_u8_plane(ptr %y_in, i32 %y_str, ptr %bsy, i32 %w, i32 %w, i32 %h)
  call void @gst_copy_u8_plane(ptr %u_in, i32 %uv_str, ptr %bsu, i32 %cw_b, i32 %cw_b, i32 %ch_b)
  call void @gst_copy_u8_plane(ptr %v_in, i32 %uv_str, ptr %bsv, i32 %cw_b, i32 %cw_b, i32 %ch_b)
  store ptr %frame, ptr %p_pf_h, align 8
  call void @gst_video_frame_unmap(ptr %vframe)
  ret i32 0

do_i0_with_la:
  ; f0 is in b_src (pf_h) and f1 is in (y_in, u_in, v_in). Copy f1 Y into gold_y as lookahead, encode I0, then hold f1 in b_src!
  %q6_la = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 6
  %q7_la = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 7
  %q8_la = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 8
  %q9_la = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 9
  %sy_la = load ptr, ptr %q6_la, align 8
  %su_la = load ptr, ptr %q7_la, align 8
  %sv_la = load ptr, ptr %q8_la, align 8
  %ry_la = load ptr, ptr %q9_la, align 8
  %cw_la = lshr i32 %w, 1
  %ch_la = lshr i32 %h, 1
  %nc_la = mul i32 %cw_la, %ch_la
  %nc64_la = zext i32 %nc_la to i64
  %bsy_la = getelementptr inbounds i8, ptr %sy_la, i64 %ysz64
  %bsu_la = getelementptr inbounds i8, ptr %su_la, i64 %nc64_la
  %bsv_la = getelementptr inbounds i8, ptr %sv_la, i64 %nc64_la
  %gy_la  = getelementptr inbounds i8, ptr %ry_la, i64 %ysz64
  call void @gst_copy_u8_plane(ptr %y_in, i32 %y_str, ptr %gy_la, i32 %w, i32 %w, i32 %h)
  %cap_la = add i64 %ysz64, 65536
  %obuf_la = call ptr @gst_video_encoder_allocate_output_buffer(ptr %enc, i64 %cap_la)
  %has_ola = icmp ne ptr %obuf_la, null
  br i1 %has_ola, label %map_la, label %unmap_in
map_la:
  %mok_la = call i32 @gst_buffer_map(ptr %obuf_la, ptr %omap, i32 2)
  %mok_lab = icmp ne i32 %mok_la, 0
  br i1 %mok_lab, label %run_la, label %unmap_in
run_la:
  %pod_la = getelementptr inbounds %GstMapInfo, ptr %omap, i32 0, i32 3
  %od_la = load ptr, ptr %pod_la, align 8
  store i32 1, ptr @g_i0_has_la, align 4
  %nb_la = call i64 @ironav2_gst_enc_encode_frame(ptr %st, ptr %bsy_la, ptr %bsu_la, ptr %bsv_la, i32 %w, i32 %cw_la, i32 %w, i32 %h, ptr %od_la, i64 %cap_la)
  store i32 0, ptr @g_i0_has_la, align 4
  call void @gst_buffer_unmap(ptr %obuf_la, ptr %omap)
  %vnb_la = icmp sgt i64 %nb_la, 0
  %sz_la = select i1 %vnb_la, i64 %nb_la, i64 0
  call void @gst_buffer_set_size(ptr %obuf_la, i64 %sz_la)
  %pob_f0 = getelementptr inbounds i8, ptr %pf_h, i64 64
  store ptr %obuf_la, ptr %pob_f0, align 8
  %_rf0 = call i32 @gst_video_encoder_finish_frame(ptr %enc, ptr %pf_h)
  ; Now copy f1 into b_src and hold f1 in p_pf_h for P2+B1!
  call void @gst_copy_u8_plane(ptr %y_in, i32 %y_str, ptr %bsy_la, i32 %w, i32 %w, i32 %h)
  call void @gst_copy_u8_plane(ptr %u_in, i32 %uv_str, ptr %bsu_la, i32 %cw_la, i32 %cw_la, i32 %ch_la)
  call void @gst_copy_u8_plane(ptr %v_in, i32 %uv_str, ptr %bsv_la, i32 %cw_la, i32 %cw_la, i32 %ch_la)
  store ptr %frame, ptr %p_pf_h, align 8
  call void @gst_video_frame_unmap(ptr %vframe)
  ret i32 0

do_superframe:
  %omap_se = alloca %GstMapInfo, align 8
  %cap_sf0 = shl i64 %ysz64, 1
  %cap_sf = add i64 %cap_sf0, 131072
  %obuf_sf = call ptr @gst_video_encoder_allocate_output_buffer(ptr %enc, i64 %cap_sf)
  %obuf_se = call ptr @gst_video_encoder_allocate_output_buffer(ptr %enc, i64 12)
  %ok_sf1 = icmp ne ptr %obuf_sf, null
  %ok_sf2 = icmp ne ptr %obuf_se, null
  %ok_sf = and i1 %ok_sf1, %ok_sf2
  br i1 %ok_sf, label %map_sf, label %unmap_in

map_sf:
  %mok_sf = call i32 @gst_buffer_map(ptr %obuf_sf, ptr %omap, i32 2)
  %mok_se = call i32 @gst_buffer_map(ptr %obuf_se, ptr %omap_se, i32 2)
  %mok_sf_b = icmp ne i32 %mok_sf, 0
  %mok_se_b = icmp ne i32 %mok_se, 0
  %mok_both = and i1 %mok_sf_b, %mok_se_b
  br i1 %mok_both, label %run_sf, label %unmap_in

run_sf:
  %p_sf_d = getelementptr inbounds %GstMapInfo, ptr %omap, i32 0, i32 3
  %p_se_d = getelementptr inbounds %GstMapInfo, ptr %omap_se, i32 0, i32 3
  %sf_d = load ptr, ptr %p_sf_d, align 8
  %se_d = load ptr, ptr %p_se_d, align 8
  %sf_bytes = call i64 @ironav2_gst_enc_encode_superframe(
    ptr %st, ptr %y_in, ptr %u_in, ptr %v_in,
    i32 %y_str, i32 %uv_str, i32 %w, i32 %h,
    ptr %sf_d, i64 %cap_sf, ptr %se_d)
  call void @gst_buffer_unmap(ptr %obuf_sf, ptr %omap)
  call void @gst_buffer_unmap(ptr %obuf_se, ptr %omap_se)
  %sf_v = icmp sgt i64 %sf_bytes, 0
  %sf_sz = select i1 %sf_v, i64 %sf_bytes, i64 0
  call void @gst_buffer_set_size(ptr %obuf_sf, i64 %sf_sz)
  call void @gst_buffer_set_size(ptr %obuf_se, i64 12)
  %p_ob_pf = getelementptr inbounds i8, ptr %pf_h, i64 64
  store ptr %obuf_sf, ptr %p_ob_pf, align 8
  store ptr null, ptr %p_pf_h, align 8
  %p_ob_cur = getelementptr inbounds i8, ptr %frame, i64 64
  store ptr %obuf_se, ptr %p_ob_cur, align 8
  call void @gst_video_frame_unmap(ptr %vframe)
  %_r1 = call i32 @gst_video_encoder_finish_frame(ptr %enc, ptr %pf_h)
  %r2 = call i32 @gst_video_encoder_finish_frame(ptr %enc, ptr %frame)
  ret i32 %r2

single_enc:
  %cap0 = add i64 %ysz64, 65536
  %obuf = call ptr @gst_video_encoder_allocate_output_buffer(ptr %enc, i64 %cap0)
  %has_ob = icmp ne ptr %obuf, null
  br i1 %has_ob, label %map_out, label %unmap_in

map_out:
  %omok = call i32 @gst_buffer_map(ptr %obuf, ptr %omap, i32 2) ; GST_MAP_WRITE=2
  %om_ok = icmp ne i32 %omok, 0
  br i1 %om_ok, label %do_encode, label %unmap_in

do_encode:
  %p_odata = getelementptr inbounds %GstMapInfo, ptr %omap, i32 0, i32 3
  %odata = load ptr, ptr %p_odata, align 8
  %nbytes = call i64 @ironav2_gst_enc_encode_frame(ptr %st, ptr %y_in, ptr %u_in, ptr %v_in,
                                                   i32 %y_str, i32 %uv_str, i32 %w, i32 %h,
                                                   ptr %odata, i64 %cap0)
  call void @gst_buffer_unmap(ptr %obuf, ptr %omap)
  %valid_n = icmp sgt i64 %nbytes, 0
  %sz_set = select i1 %valid_n, i64 %nbytes, i64 0
  call void @gst_buffer_set_size(ptr %obuf, i64 %sz_set)
  %p_ob = getelementptr inbounds i8, ptr %frame, i64 64
  store ptr %obuf, ptr %p_ob, align 8
  br label %unmap_in

unmap_in:
  call void @gst_video_frame_unmap(ptr %vframe)
  br label %finish

finish:
  %ret = call i32 @gst_video_encoder_finish_frame(ptr %enc, ptr %frame)
  ret i32 %ret
}

define internal i32 @gst_ironav2_enc_finish(ptr %enc) {
entry:
  %st = call ptr @enc_priv(ptr %enc)
  %p_pf = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 15
  %pf = load ptr, ptr %p_pf, align 8
  %has_pf = icmp ne ptr %pf, null
  br i1 %has_pf, label %flush_pf, label %done
flush_pf:
  store ptr null, ptr %p_pf, align 8
  %p_w = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 1
  %p_h = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 2
  %w = load i32, ptr %p_w, align 4
  %h = load i32, ptr %p_h, align 4
  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  %ny = mul i32 %w, %h
  %nc = mul i32 %cw, %ch
  %ny64 = zext i32 %ny to i64
  %nc64 = zext i32 %nc to i64
  %q6 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 6
  %q7 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 7
  %q8 = getelementptr inbounds %IronAv2GstEncState, ptr %st, i32 0, i32 8
  %sy = load ptr, ptr %q6, align 8
  %su = load ptr, ptr %q7, align 8
  %sv = load ptr, ptr %q8, align 8
  %bsy = getelementptr inbounds i8, ptr %sy, i64 %ny64
  %bsu = getelementptr inbounds i8, ptr %su, i64 %nc64
  %bsv = getelementptr inbounds i8, ptr %sv, i64 %nc64
  %cap0 = add i64 %ny64, 65536
  %obuf = call ptr @gst_video_encoder_allocate_output_buffer(ptr %enc, i64 %cap0)
  %has_ob = icmp ne ptr %obuf, null
  br i1 %has_ob, label %map_fl, label %fin_fl
map_fl:
  %omap = alloca %GstMapInfo, align 8
  %mok = call i32 @gst_buffer_map(ptr %obuf, ptr %omap, i32 2)
  %m_ok = icmp ne i32 %mok, 0
  br i1 %m_ok, label %enc_fl, label %fin_fl
enc_fl:
  %p_od = getelementptr inbounds %GstMapInfo, ptr %omap, i32 0, i32 3
  %od = load ptr, ptr %p_od, align 8
  %nb = call i64 @ironav2_gst_enc_encode_frame(ptr %st, ptr %bsy, ptr %bsu, ptr %bsv, i32 %w, i32 %cw, i32 %w, i32 %h, ptr %od, i64 %cap0)
  call void @gst_buffer_unmap(ptr %obuf, ptr %omap)
  %v_nb = icmp sgt i64 %nb, 0
  %sz = select i1 %v_nb, i64 %nb, i64 0
  call void @gst_buffer_set_size(ptr %obuf, i64 %sz)
  %p_ob = getelementptr inbounds i8, ptr %pf, i64 64
  store ptr %obuf, ptr %p_ob, align 8
  br label %fin_fl
fin_fl:
  %rc = call i32 @gst_video_encoder_finish_frame(ptr %enc, ptr %pf)
  ret i32 %rc
done:
  ret i32 0
}

; GstVideoDecoder vtable callbacks
define internal i32 @gst_ironav2_dec_start(ptr %dec) {
  %st = call ptr @dec_priv(ptr %dec)
  call void @ironav2_gst_dec_state_init(ptr %st)
  ret i32 1
}

define internal i32 @gst_ironav2_dec_stop(ptr %dec) {
  %st = call ptr @dec_priv(ptr %dec)
  call void @ironav2_gst_dec_state_free(ptr %st)
  ret i32 1
}

define internal i32 @gst_ironav2_dec_set_format(ptr %dec, ptr %state) {
  %st = call ptr @dec_priv(ptr %dec)
  %p_sw = getelementptr inbounds i8, ptr %state, i64 24
  %p_sh = getelementptr inbounds i8, ptr %state, i64 28
  %sw0 = load i32, ptr %p_sw, align 4
  %sh0 = load i32, ptr %p_sh, align 4
  %sw_ok = icmp sgt i32 %sw0, 0
  %sh_ok = icmp sgt i32 %sh0, 0
  %sw = select i1 %sw_ok, i32 %sw0, i32 320
  %sh = select i1 %sh_ok, i32 %sh0, i32 240
  %p_w = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 1
  %p_h = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 2
  store i32 %sw, ptr %p_w, align 4
  store i32 %sh, ptr %p_h, align 4
  ; GST_VIDEO_FORMAT_I420 = 2
  %out_st = call ptr @gst_video_decoder_set_output_state(ptr %dec, i32 2, i32 %sw, i32 %sh, ptr %state)
  %ok = icmp ne ptr %out_st, null
  br i1 %ok, label %unref, label %fail
unref:
  call void @gst_video_codec_state_unref(ptr %out_st)
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @gst_ironav2_dec_handle_frame(ptr %dec, ptr %frame) {
entry:
  %st = call ptr @dec_priv(ptr %dec)
  %p_ib = getelementptr inbounds i8, ptr %frame, i64 56
  %ibuf = load ptr, ptr %p_ib, align 8
  %has_ib = icmp ne ptr %ibuf, null
  br i1 %has_ib, label %map_in, label %finish

map_in:
  %imap = alloca %GstMapInfo, align 8
  %omap = alloca %GstMapInfo, align 8
  %mok = call i32 @gst_buffer_map(ptr %ibuf, ptr %imap, i32 1)
  %m_ok = icmp ne i32 %mok, 0
  br i1 %m_ok, label %alloc_out, label %finish

alloc_out:
  %p_idata = getelementptr inbounds %GstMapInfo, ptr %imap, i32 0, i32 3
  %p_isize = getelementptr inbounds %GstMapInfo, ptr %imap, i32 0, i32 4
  %idata = load ptr, ptr %p_idata, align 8
  %isize = load i64, ptr %p_isize, align 8
  %arc = call i32 @gst_video_decoder_allocate_output_frame(ptr %dec, ptr %frame)
  %aok = icmp eq i32 %arc, 0
  br i1 %aok, label %map_out, label %unmap_in

map_out:
  %p_ob = getelementptr inbounds i8, ptr %frame, i64 64
  %obuf = load ptr, ptr %p_ob, align 8
  %omok = call i32 @gst_buffer_map(ptr %obuf, ptr %omap, i32 2)
  %om_ok = icmp ne i32 %omok, 0
  br i1 %om_ok, label %do_dec, label %unmap_in

do_dec:
  %p_odata = getelementptr inbounds %GstMapInfo, ptr %omap, i32 0, i32 3
  %odata = load ptr, ptr %p_odata, align 8
  %p_w = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 1
  %p_h = getelementptr inbounds %IronAv2GstDecState, ptr %st, i32 0, i32 2
  %w0 = load i32, ptr %p_w, align 4
  %h0 = load i32, ptr %p_h, align 4
  %w_gt0 = icmp sgt i32 %w0, 0
  %h_gt0 = icmp sgt i32 %h0, 0
  %w_use = select i1 %w_gt0, i32 %w0, i32 320
  %h_use = select i1 %h_gt0, i32 %h0, i32 240
  %ysz32 = mul i32 %w_use, %h_use
  %uvsz32 = lshr i32 %ysz32, 2
  %ysz64 = zext i32 %ysz32 to i64
  %uvsz64 = zext i32 %uvsz32 to i64
  %u_out = getelementptr inbounds i8, ptr %odata, i64 %ysz64
  %v_out = getelementptr inbounds i8, ptr %u_out, i64 %uvsz64
  %uv_s = lshr i32 %w_use, 1
  %_rc = call i32 @ironav2_gst_dec_decode_tu(ptr %st, ptr %idata, i64 %isize,
                                             ptr %odata, ptr %u_out, ptr %v_out,
                                             i32 %w_use, i32 %uv_s, ptr %p_w, ptr %p_h)
  call void @gst_buffer_unmap(ptr %obuf, ptr %omap)
  br label %unmap_in

unmap_in:
  call void @gst_buffer_unmap(ptr %ibuf, ptr %imap)
  br label %finish

finish:
  %ret = call i32 @gst_video_decoder_finish_frame(ptr %dec, ptr %frame)
  ret i32 %ret
}

; ============================================================================
; 8. GObject Class & Instance Initializers + GStreamer Plugin Registration
; ============================================================================

define internal void @install_u(ptr %klass, i32 %id, ptr %name, i32 %mn, i32 %mx, i32 %df) {
  %ps = call ptr @g_param_spec_uint(ptr %name, ptr %name, ptr %name, i32 %mn, i32 %mx, i32 %df, i32 3)
  call void @g_object_class_install_property(ptr %klass, i32 %id, ptr %ps)
  ret void
}

define internal void @install_i(ptr %klass, i32 %id, ptr %name, i32 %mn, i32 %mx, i32 %df) {
  %ps = call ptr @g_param_spec_int(ptr %name, ptr %name, ptr %name, i32 %mn, i32 %mx, i32 %df, i32 3)
  call void @g_object_class_install_property(ptr %klass, i32 %id, ptr %ps)
  ret void
}

define internal void @install_b(ptr %klass, i32 %id, ptr %name, i32 %df) {
  %ps = call ptr @g_param_spec_boolean(ptr %name, ptr %name, ptr %name, i32 %df, i32 3)
  call void @g_object_class_install_property(ptr %klass, i32 %id, ptr %ps)
  ret void
}

define internal void @gst_ironav2_enc_class_init(ptr %klass, ptr %data) {
entry:
  ; Wire GObjectClass::set_property (slot 3, +24) and get_property (slot 4, +32)
  %p_sp = getelementptr inbounds ptr, ptr %klass, i64 3
  %p_gp = getelementptr inbounds ptr, ptr %klass, i64 4
  store ptr @gst_ironav2_enc_set_property, ptr %p_sp, align 8
  store ptr @gst_ironav2_enc_get_property, ptr %p_gp, align 8

  ; Register element metadata & static pad templates
  call void @gst_element_class_set_static_metadata(ptr %klass, ptr @.str.enc_long, ptr @.str.enc_klass, ptr @.str.enc_desc, ptr @.str.author)
  call void @gst_element_class_add_static_pad_template(ptr %klass, ptr @enc_sink_tmpl)
  call void @gst_element_class_add_static_pad_template(ptr %klass, ptr @enc_src_tmpl)

  ; Wire GstVideoEncoderClass vtable slots right after GstElementClass
  %ec_sz = load i32, ptr @g_elem_cls_sz, align 4
  %ec_sz64 = zext i32 %ec_sz to i64
  %vbase = getelementptr inbounds i8, ptr %klass, i64 %ec_sz64
  %p_start = getelementptr inbounds ptr, ptr %vbase, i64 2
  %p_stop  = getelementptr inbounds ptr, ptr %vbase, i64 3
  %p_sfmt  = getelementptr inbounds ptr, ptr %vbase, i64 4
  %p_hf    = getelementptr inbounds ptr, ptr %vbase, i64 5
  %p_fin   = getelementptr inbounds ptr, ptr %vbase, i64 7
  store ptr @gst_ironav2_enc_start,        ptr %p_start, align 8
  store ptr @gst_ironav2_enc_stop,         ptr %p_stop,  align 8
  store ptr @gst_ironav2_enc_set_format,   ptr %p_sfmt,  align 8
  store ptr @gst_ironav2_enc_handle_frame, ptr %p_hf,    align 8
  store ptr @gst_ironav2_enc_finish,       ptr %p_fin,   align 8

  ; Install all 28 AV2 encoder GObject properties
  call void @install_u(ptr %klass, i32 1,  ptr @.p.bitrate,    i32 1,   i32 500000, i32 2000)
  call void @install_i(ptr %klass, i32 2,  ptr @.p.end_usage,  i32 0,   i32 3,      i32 0)
  call void @install_u(ptr %klass, i32 3,  ptr @.p.qp,         i32 0,   i32 255,    i32 64)
  call void @install_u(ptr %klass, i32 4,  ptr @.p.min_q,      i32 0,   i32 255,    i32 0)
  call void @install_u(ptr %klass, i32 5,  ptr @.p.max_q,      i32 0,   i32 255,    i32 255)
  call void @install_u(ptr %klass, i32 6,  ptr @.p.cpu_used,   i32 0,   i32 8,      i32 4)
  call void @install_u(ptr %klass, i32 7,  ptr @.p.drop_frame, i32 0,   i32 100,    i32 0)
  call void @install_u(ptr %klass, i32 8,  ptr @.p.sb_size,    i32 64,  i32 256,    i32 128)
  call void @install_u(ptr %klass, i32 9,  ptr @.p.kf_max,     i32 0,   i32 9999,   i32 60)
  call void @install_u(ptr %klass, i32 10, ptr @.p.kf_min,     i32 0,   i32 9999,   i32 60)
  call void @install_u(ptr %klass, i32 11, ptr @.p.bit_depth,  i32 8,   i32 12,     i32 8)
  call void @install_u(ptr %klass, i32 12, ptr @.p.tile_cols,  i32 0,   i32 6,      i32 0)
  call void @install_u(ptr %klass, i32 13, ptr @.p.tile_rows,  i32 0,   i32 6,      i32 0)
  call void @install_u(ptr %klass, i32 14, ptr @.p.threads,    i32 1,   i32 64,     i32 4)
  call void @install_b(ptr %klass, i32 15, ptr @.p.en_dbf,     i32 1)
  call void @install_b(ptr %klass, i32 16, ptr @.p.en_cdef,    i32 1)
  call void @install_b(ptr %klass, i32 17, ptr @.p.en_rst,     i32 1)
  call void @install_b(ptr %klass, i32 18, ptr @.p.en_ccso,    i32 0)
  call void @install_b(ptr %klass, i32 19, ptr @.p.en_smooth,  i32 1)
  call void @install_b(ptr %klass, i32 20, ptr @.p.en_paeth,   i32 1)
  call void @install_b(ptr %klass, i32 21, ptr @.p.en_cfl,     i32 0)
  call void @install_b(ptr %klass, i32 22, ptr @.p.en_sr,      i32 0)
  call void @install_b(ptr %klass, i32 23, ptr @.p.en_fg,      i32 0)
  call void @install_b(ptr %klass, i32 24, ptr @.p.en_scc,     i32 0)
  call void @install_b(ptr %klass, i32 25, ptr @.p.en_sef,     i32 1)
  call void @install_u(ptr %klass, i32 26, ptr @.p.skip_th,    i32 0,   i32 65535,  i32 0)
  call void @install_u(ptr %klass, i32 27, ptr @.p.overshoot,  i32 0,   i32 1000,   i32 0)
  call void @install_u(ptr %klass, i32 28, ptr @.p.undershoot, i32 0,   i32 100,    i32 25)
  ret void
}

define internal void @gst_ironav2_enc_init(ptr %obj, ptr %klass) {
  %st = call ptr @enc_priv(ptr %obj)
  call void @ironav2_gst_enc_state_init(ptr %st)
  ret void
}

define internal void @gst_ironav2_dec_class_init(ptr %klass, ptr %data) {
entry:
  %p_sp = getelementptr inbounds ptr, ptr %klass, i64 3
  %p_gp = getelementptr inbounds ptr, ptr %klass, i64 4
  store ptr @gst_ironav2_dec_set_property, ptr %p_sp, align 8
  store ptr @gst_ironav2_dec_get_property, ptr %p_gp, align 8

  call void @gst_element_class_set_static_metadata(ptr %klass, ptr @.str.dec_long, ptr @.str.dec_klass, ptr @.str.dec_desc, ptr @.str.author)
  call void @gst_element_class_add_static_pad_template(ptr %klass, ptr @dec_sink_tmpl)
  call void @gst_element_class_add_static_pad_template(ptr %klass, ptr @dec_src_tmpl)

  ; Wire GstVideoDecoderClass vtable slots right after GstElementClass
  %ec_sz = load i32, ptr @g_elem_cls_sz, align 4
  %ec_sz64 = zext i32 %ec_sz to i64
  %vbase = getelementptr inbounds i8, ptr %klass, i64 %ec_sz64
  %p_start = getelementptr inbounds ptr, ptr %vbase, i64 2
  %p_stop  = getelementptr inbounds ptr, ptr %vbase, i64 3
  %p_sfmt  = getelementptr inbounds ptr, ptr %vbase, i64 5
  %p_hf    = getelementptr inbounds ptr, ptr %vbase, i64 8
  store ptr @gst_ironav2_dec_start,        ptr %p_start, align 8
  store ptr @gst_ironav2_dec_stop,         ptr %p_stop,  align 8
  store ptr @gst_ironav2_dec_set_format,   ptr %p_sfmt,  align 8
  store ptr @gst_ironav2_dec_handle_frame, ptr %p_hf,    align 8

  ; Install all 10 AV2 decoder GObject properties
  call void @install_u(ptr %klass, i32 1,  ptr @.p.threads,     i32 1,  i32 64, i32 4)
  call void @install_b(ptr %klass, i32 2,  ptr @.p.ap_dbf,      i32 1)
  call void @install_b(ptr %klass, i32 3,  ptr @.p.ap_cdef,     i32 1)
  call void @install_b(ptr %klass, i32 4,  ptr @.p.ap_rst,      i32 1)
  call void @install_b(ptr %klass, i32 5,  ptr @.p.ap_fg,       i32 1)
  call void @install_i(ptr %klass, i32 6,  ptr @.p.op_point,    i32 -1, i32 31, i32 -1)
  call void @install_b(ptr %klass, i32 7,  ptr @.p.out_layers,  i32 0)
  call void @install_b(ptr %klass, i32 8,  ptr @.p.strict_conf, i32 1)
  call void @install_u(ptr %klass, i32 9,  ptr @.p.max_delay,   i32 0,  i32 16, i32 0)
  call void @install_b(ptr %klass, i32 10, ptr @.p.gpu_accel,   i32 0)
  ret void
}

define internal void @gst_ironav2_dec_init(ptr %obj, ptr %klass) {
  %st = call ptr @dec_priv(ptr %obj)
  call void @ironav2_gst_dec_state_init(ptr %st)
  ret void
}

define dllexport i64 @gst_ironav2_enc_get_type() {
entry:
  %cur = load i64, ptr @g_enc_type, align 8
  %done = icmp ne i64 %cur, 0
  br i1 %done, label %ret_t, label %reg
reg:
  %eq = alloca %GTypeQuery, align 8
  %pq = alloca %GTypeQuery, align 8
  %et = call i64 @gst_element_get_type()
  call void @g_type_query(i64 %et, ptr %eq)
  %p_ecs = getelementptr inbounds %GTypeQuery, ptr %eq, i32 0, i32 2
  %ecs = load i32, ptr %p_ecs, align 4
  %ecs_a0 = add i32 %ecs, 7
  %ecs_a = and i32 %ecs_a0, -8
  store i32 %ecs_a, ptr @g_elem_cls_sz, align 4

  %pt = call i64 @gst_video_encoder_get_type()
  call void @g_type_query(i64 %pt, ptr %pq)
  %p_cs = getelementptr inbounds %GTypeQuery, ptr %pq, i32 0, i32 2
  %p_is = getelementptr inbounds %GTypeQuery, ptr %pq, i32 0, i32 3
  %cs = load i32, ptr %p_cs, align 4
  %is = load i32, ptr %p_is, align 4
  %is_a0 = add i32 %is, 7
  %is_a = and i32 %is_a0, -8
  store i32 %is_a, ptr @g_enc_priv_off, align 4
  %tot_is = add i32 %is_a, 208
  %t = call i64 @g_type_register_static_simple(i64 %pt, ptr @.str.enc_type, i32 %cs,
                                              ptr @gst_ironav2_enc_class_init, i32 %tot_is,
                                              ptr @gst_ironav2_enc_init, i32 0)
  store i64 %t, ptr @g_enc_type, align 8
  ret i64 %t
ret_t:
  ret i64 %cur
}

define dllexport i64 @gst_ironav2_dec_get_type() {
entry:
  %cur = load i64, ptr @g_dec_type, align 8
  %done = icmp ne i64 %cur, 0
  br i1 %done, label %ret_t, label %reg
reg:
  %eq = alloca %GTypeQuery, align 8
  %pq = alloca %GTypeQuery, align 8
  %et = call i64 @gst_element_get_type()
  call void @g_type_query(i64 %et, ptr %eq)
  %p_ecs = getelementptr inbounds %GTypeQuery, ptr %eq, i32 0, i32 2
  %ecs = load i32, ptr %p_ecs, align 4
  %ecs_a0 = add i32 %ecs, 7
  %ecs_a = and i32 %ecs_a0, -8
  store i32 %ecs_a, ptr @g_elem_cls_sz, align 4

  %pt = call i64 @gst_video_decoder_get_type()
  call void @g_type_query(i64 %pt, ptr %pq)
  %p_cs = getelementptr inbounds %GTypeQuery, ptr %pq, i32 0, i32 2
  %p_is = getelementptr inbounds %GTypeQuery, ptr %pq, i32 0, i32 3
  %cs = load i32, ptr %p_cs, align 4
  %is = load i32, ptr %p_is, align 4
  %is_a0 = add i32 %is, 7
  %is_a = and i32 %is_a0, -8
  store i32 %is_a, ptr @g_dec_priv_off, align 4
  %tot_is = add i32 %is_a, 128
  %t = call i64 @g_type_register_static_simple(i64 %pt, ptr @.str.dec_type, i32 %cs,
                                              ptr @gst_ironav2_dec_class_init, i32 %tot_is,
                                              ptr @gst_ironav2_dec_init, i32 0)
  store i64 %t, ptr @g_dec_type, align 8
  ret i64 %t
ret_t:
  ret i64 %cur
}

; GStreamer plugin_init callback: registers ironav2enc, ironav2dec, and ironav2mp4mux (GST_RANK_PRIMARY = 256)
%IronAv2GstMp4MuxState = type {
  ptr, ; 0: sinkpad
  ptr, ; 1: srcpad
  ptr, ; 2: sample_ptrs (ptr*)
  ptr, ; 3: sample_szs (i32*)
  i32, ; 4: n_samples
  i32, ; 5: cap_samples
  i32, ; 6: width
  i32, ; 7: height
  i32, ; 8: fps
  i64  ; 9: total_bytes
}

@mux_sink_tmpl = internal global %GstStaticPadTemplate {
  ptr @.str.sink, i32 2, i32 0,
  %GstStaticCaps { ptr null, ptr @.str.caps_av2, [4 x ptr] zeroinitializer }
}, align 8

@mux_src_tmpl = internal global %GstStaticPadTemplate {
  ptr @.str.src, i32 1, i32 0,
  %GstStaticCaps { ptr null, ptr @.str.caps_mp4, [4 x ptr] zeroinitializer }
}, align 8

@g_mux_type     = internal global i64 0, align 8
@g_mux_priv_off = internal global i32 0, align 4

define internal ptr @mux_priv(ptr %obj) alwaysinline {
  %off = load i32, ptr @g_mux_priv_off, align 4
  %off64 = zext i32 %off to i64
  %p = getelementptr inbounds i8, ptr %obj, i64 %off64
  ret ptr %p
}

define internal i32 @gst_ironav2_mp4mux_chain(ptr %pad, ptr %parent, ptr %buf) {
entry:
  %st = call ptr @mux_priv(ptr %parent)
  %map = alloca %GstMapInfo, align 8
  %ok = call i32 @gst_buffer_map(ptr %buf, ptr %map, i32 1)
  %mapped = icmp ne i32 %ok, 0
  br i1 %mapped, label %got_buf, label %drop

got_buf:
  %p_data = getelementptr inbounds %GstMapInfo, ptr %map, i32 0, i32 3
  %p_size = getelementptr inbounds %GstMapInfo, ptr %map, i32 0, i32 4
  %data = load ptr, ptr %p_data, align 8
  %size = load i64, ptr %p_size, align 8
  %nonempty = icmp ugt i64 %size, 0
  br i1 %nonempty, label %store_s, label %unmap_ret

store_s:
  %p_n = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 4
  %p_c = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 5
  %n = load i32, ptr %p_n, align 4
  %cap = load i32, ptr %p_c, align 4
  ; Probe width/height from AV2I header if width == 0
  %p_w = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 6
  %cur_w = load i32, ptr %p_w, align 4
  %need_wh = icmp sle i32 %cur_w, 0
  %ge12 = icmp uge i64 %size, 12
  %do_probe = and i1 %need_wh, %ge12
  br i1 %do_probe, label %probe_av2i, label %chk_grow

probe_av2i:
  %magic = load i32, ptr %data, align 1
  %is_av2i = icmp eq i32 %magic, 1228035649 ; "AV2I" LE
  br i1 %is_av2i, label %set_wh, label %chk_grow

set_wh:
  %pw16 = getelementptr inbounds i8, ptr %data, i64 4
  %ph16 = getelementptr inbounds i8, ptr %data, i64 6
  %w16 = load i16, ptr %pw16, align 1
  %h16 = load i16, ptr %ph16, align 1
  %w32 = zext i16 %w16 to i32
  %h32 = zext i16 %h16 to i32
  %p_h = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 7
  store i32 %w32, ptr %p_w, align 4
  store i32 %h32, ptr %p_h, align 4
  br label %chk_grow

chk_grow:
  %need_g = icmp sge i32 %n, %cap
  br i1 %need_g, label %grow, label %append

grow:
  %cap0 = icmp eq i32 %cap, 0
  %cap2 = shl i32 %cap, 1
  %ncap = select i1 %cap0, i32 256, i32 %cap2
  %ncap64 = zext i32 %ncap to i64
  %p_ptrs = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 2
  %p_szs  = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 3
  %old_p = load ptr, ptr %p_ptrs, align 8
  %old_s = load ptr, ptr %p_szs, align 8
  %pb_sz = shl i64 %ncap64, 3
  %sb_sz = shl i64 %ncap64, 2
  %new_p = call ptr @realloc(ptr %old_p, i64 %pb_sz)
  %new_s = call ptr @realloc(ptr %old_s, i64 %sb_sz)
  store ptr %new_p, ptr %p_ptrs, align 8
  store ptr %new_s, ptr %p_szs, align 8
  store i32 %ncap, ptr %p_c, align 4
  br label %append

append:
  %cp = call ptr @malloc(i64 %size)
  call void @llvm.memcpy.p0.p0.i64(ptr %cp, ptr %data, i64 %size, i1 false)
  %p_ptrs2 = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 2
  %p_szs2  = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 3
  %ptrs = load ptr, ptr %p_ptrs2, align 8
  %szs  = load ptr, ptr %p_szs2, align 8
  %n64 = zext i32 %n to i64
  %ep = getelementptr inbounds ptr, ptr %ptrs, i64 %n64
  %es = getelementptr inbounds i32, ptr %szs, i64 %n64
  store ptr %cp, ptr %ep, align 8
  %sz32 = trunc i64 %size to i32
  store i32 %sz32, ptr %es, align 4
  %n_next = add i32 %n, 1
  store i32 %n_next, ptr %p_n, align 4
  %p_tot = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 9
  %tot = load i64, ptr %p_tot, align 8
  %tot_n = add i64 %tot, %size
  store i64 %tot_n, ptr %p_tot, align 8
  br label %unmap_ret

unmap_ret:
  call void @gst_buffer_unmap(ptr %buf, ptr %map)
  br label %drop

drop:
  call void @gst_mini_object_unref(ptr %buf)
  ret i32 0
}

define internal i32 @gst_ironav2_mp4mux_sink_event(ptr %pad, ptr %parent, ptr %event) {
entry:
  %st = call ptr @mux_priv(ptr %parent)
  %p_src = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 1
  %srcpad = load ptr, ptr %p_src, align 8
  %p_et = getelementptr inbounds i8, ptr %event, i64 64
  %et = load i32, ptr %p_et, align 4
  %is_caps = icmp eq i32 %et, 12814 ; GST_EVENT_CAPS
  br i1 %is_caps, label %on_caps, label %chk_eos

on_caps:
  %caps_p = alloca ptr, align 8
  call void @gst_event_parse_caps(ptr %event, ptr %caps_p)
  %caps = load ptr, ptr %caps_p, align 8
  %has_c = icmp ne ptr %caps, null
  br i1 %has_c, label %parse_s, label %push_mp4_caps

parse_s:
  %s = call ptr @gst_caps_get_structure(ptr %caps, i32 0)
  %has_s = icmp ne ptr %s, null
  br i1 %has_s, label %read_fields, label %push_mp4_caps

read_fields:
  %w_box = alloca i32, align 4
  %h_box = alloca i32, align 4
  %fn_box = alloca i32, align 4
  %fd_box = alloca i32, align 4
  %gw = call i32 @gst_structure_get_int(ptr %s, ptr @.str.width, ptr %w_box)
  %ok_w = icmp ne i32 %gw, 0
  br i1 %ok_w, label %st_w, label %get_h
st_w:
  %wv = load i32, ptr %w_box, align 4
  %p_w = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 6
  store i32 %wv, ptr %p_w, align 4
  br label %get_h
get_h:
  %gh = call i32 @gst_structure_get_int(ptr %s, ptr @.str.height, ptr %h_box)
  %ok_h = icmp ne i32 %gh, 0
  br i1 %ok_h, label %st_h, label %get_fps
st_h:
  %hv = load i32, ptr %h_box, align 4
  %p_h = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 7
  store i32 %hv, ptr %p_h, align 4
  br label %get_fps
get_fps:
  %gf = call i32 @gst_structure_get_fraction(ptr %s, ptr @.str.framerate, ptr %fn_box, ptr %fd_box)
  %ok_f = icmp ne i32 %gf, 0
  br i1 %ok_f, label %st_fps, label %push_mp4_caps
st_fps:
  %fn = load i32, ptr %fn_box, align 4
  %fd = load i32, ptr %fd_box, align 4
  %ok_fd = icmp sgt i32 %fd, 0
  %ok_fn = icmp sgt i32 %fn, 0
  %ok_fr = and i1 %ok_fd, %ok_fn
  br i1 %ok_fr, label %calc_fps, label %push_mp4_caps
calc_fps:
  %fd_h = lshr i32 %fd, 1
  %fn_r = add i32 %fn, %fd_h
  %fps_v = sdiv i32 %fn_r, %fd
  %fps_ok = icmp sgt i32 %fps_v, 0
  %fps_f = select i1 %fps_ok, i32 %fps_v, i32 30
  %p_fps = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 8
  store i32 %fps_f, ptr %p_fps, align 4
  br label %push_mp4_caps

push_mp4_caps:
  call void @gst_mini_object_unref(ptr %event)
  %mcaps = call ptr @gst_caps_from_string(ptr @.str.caps_mp4)
  %mev = call ptr @gst_event_new_caps(ptr %mcaps)
  call void @gst_mini_object_unref(ptr %mcaps)
  %rc_c = call i32 @gst_pad_push_event(ptr %srcpad, ptr %mev)
  ret i32 %rc_c

chk_eos:
  %is_eos = icmp eq i32 %et, 28174 ; GST_EVENT_EOS
  br i1 %is_eos, label %on_eos, label %def_ev

on_eos:
  %p_n = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 4
  %n = load i32, ptr %p_n, align 4
  %has_n = icmp sgt i32 %n, 0
  br i1 %has_n, label %do_mux, label %fwd_eos

do_mux:
  %p_ptrs = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 2
  %p_szs  = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 3
  %p_w2   = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 6
  %p_h2   = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 7
  %p_fps2 = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 8
  %p_tot  = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 9
  %ptrs = load ptr, ptr %p_ptrs, align 8
  %szs  = load ptr, ptr %p_szs, align 8
  %w    = load i32, ptr %p_w2, align 4
  %h    = load i32, ptr %p_h2, align 4
  %fps  = load i32, ptr %p_fps2, align 4
  %tot  = load i64, ptr %p_tot, align 8
  %n64 = zext i32 %n to i64
  %hdr_ov = shl i64 %n64, 4
  %cap0 = add i64 %tot, %hdr_ov
  %out_cap = add i64 %cap0, 65536
  %out_buf = call ptr @malloc(i64 %out_cap)
  %p0 = load ptr, ptr %ptrs, align 8
  %s0 = load i32, ptr %szs, align 4
  %lt64 = icmp slt i32 %s0, 64
  %sh_len = select i1 %lt64, i32 %s0, i32 64
  %mp4_len = call i64 @av2_mp4_mux(ptr %ptrs, ptr %szs, i32 %n, i32 %w, i32 %h, i32 %fps, ptr %p0, i32 %sh_len, ptr %out_buf, i64 %out_cap)
  %ok_m = icmp ugt i64 %mp4_len, 0
  br i1 %ok_m, label %push_mp4, label %free_all

push_mp4:
  %gbuf = call ptr @gst_buffer_new_allocate(ptr null, i64 %mp4_len, ptr null)
  %omap = alloca %GstMapInfo, align 8
  %mok = call i32 @gst_buffer_map(ptr %gbuf, ptr %omap, i32 2)
  %mok_b = icmp ne i32 %mok, 0
  br i1 %mok_b, label %copy_push, label %unref_gbuf

copy_push:
  %p_od = getelementptr inbounds %GstMapInfo, ptr %omap, i32 0, i32 3
  %od = load ptr, ptr %p_od, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr %od, ptr %out_buf, i64 %mp4_len, i1 false)
  call void @gst_buffer_unmap(ptr %gbuf, ptr %omap)
  %_pr = call i32 @gst_pad_push(ptr %srcpad, ptr %gbuf)
  br label %free_all

unref_gbuf:
  call void @gst_mini_object_unref(ptr %gbuf)
  br label %free_all

free_all:
  call void @free(ptr %out_buf)
  br label %free_loop

free_loop:
  %fi = phi i32 [ 0, %free_all ], [ %fi_n, %free_loop ]
  %fi64 = zext i32 %fi to i64
  %fp = getelementptr inbounds ptr, ptr %ptrs, i64 %fi64
  %fb = load ptr, ptr %fp, align 8
  call void @free(ptr %fb)
  %fi_n = add i32 %fi, 1
  %fdone = icmp sge i32 %fi_n, %n
  br i1 %fdone, label %free_arrs, label %free_loop

free_arrs:
  call void @free(ptr %ptrs)
  call void @free(ptr %szs)
  store ptr null, ptr %p_ptrs, align 8
  store ptr null, ptr %p_szs, align 8
  store i32 0, ptr %p_n, align 4
  store i64 0, ptr %p_tot, align 8
  br label %fwd_eos

fwd_eos:
  %rc_e = call i32 @gst_pad_push_event(ptr %srcpad, ptr %event)
  ret i32 %rc_e

def_ev:
  %rc_d = call i32 @gst_pad_event_default(ptr %pad, ptr %parent, ptr %event)
  ret i32 %rc_d
}

define internal void @gst_ironav2_mp4mux_class_init(ptr %klass, ptr %data) {
entry:
  call void @gst_element_class_set_static_metadata(ptr %klass,
    ptr @.str.mux_long, ptr @.str.mux_klass, ptr @.str.mux_desc, ptr @.str.author)
  call void @gst_element_class_add_static_pad_template(ptr %klass, ptr @mux_sink_tmpl)
  call void @gst_element_class_add_static_pad_template(ptr %klass, ptr @mux_src_tmpl)
  ret void
}

define internal void @gst_ironav2_mp4mux_init(ptr %obj, ptr %klass) {
entry:
  %st = call ptr @mux_priv(ptr %obj)
  call void @llvm.memset.p0.i64(ptr align 8 %st, i8 0, i64 64, i1 false)
  %p_fps = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 8
  store i32 30, ptr %p_fps, align 4
  %sink = call ptr @gst_pad_new_from_static_template(ptr @mux_sink_tmpl, ptr @.str.sink)
  %src  = call ptr @gst_pad_new_from_static_template(ptr @mux_src_tmpl, ptr @.str.src)
  call void @gst_pad_set_chain_function_full(ptr %sink, ptr @gst_ironav2_mp4mux_chain, ptr null, ptr null)
  call void @gst_pad_set_event_function_full(ptr %sink, ptr @gst_ironav2_mp4mux_sink_event, ptr null, ptr null)
  %_a1 = call i32 @gst_element_add_pad(ptr %obj, ptr %sink)
  %_a2 = call i32 @gst_element_add_pad(ptr %obj, ptr %src)
  %p_sk = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 0
  %p_sr = getelementptr inbounds %IronAv2GstMp4MuxState, ptr %st, i32 0, i32 1
  store ptr %sink, ptr %p_sk, align 8
  store ptr %src,  ptr %p_sr, align 8
  ret void
}

define dllexport i64 @gst_ironav2_mp4mux_get_type() {
entry:
  %cur = load i64, ptr @g_mux_type, align 8
  %done = icmp ne i64 %cur, 0
  br i1 %done, label %ret_t, label %reg
reg:
  %eq = alloca %GTypeQuery, align 8
  %et = call i64 @gst_element_get_type()
  call void @g_type_query(i64 %et, ptr %eq)
  %p_cs = getelementptr inbounds %GTypeQuery, ptr %eq, i32 0, i32 2
  %p_is = getelementptr inbounds %GTypeQuery, ptr %eq, i32 0, i32 3
  %cs = load i32, ptr %p_cs, align 4
  %is = load i32, ptr %p_is, align 4
  %is_a0 = add i32 %is, 7
  %is_a = and i32 %is_a0, -8
  store i32 %is_a, ptr @g_mux_priv_off, align 4
  %tot_is = add i32 %is_a, 64
  %t = call i64 @g_type_register_static_simple(i64 %et, ptr @.str.mux_type, i32 %cs,
                                              ptr @gst_ironav2_mp4mux_class_init, i32 %tot_is,
                                              ptr @gst_ironav2_mp4mux_init, i32 0)
  store i64 %t, ptr @g_mux_type, align 8
  ret i64 %t
ret_t:
  ret i64 %cur
}

define i32 @ironav2_gst_plugin_init(ptr %plugin) {
entry:
  %te = call i64 @gst_ironav2_enc_get_type()
  %r1 = call i32 @gst_element_register(ptr %plugin, ptr @.str.enc_name, i32 256, i64 %te)
  %ok1 = icmp ne i32 %r1, 0
  br i1 %ok1, label %reg_dec, label %fail
reg_dec:
  %td = call i64 @gst_ironav2_dec_get_type()
  %r2 = call i32 @gst_element_register(ptr %plugin, ptr @.str.dec_name, i32 256, i64 %td)
  %ok2 = icmp ne i32 %r2, 0
  br i1 %ok2, label %reg_mux, label %fail
reg_mux:
  %tm = call i64 @gst_ironav2_mp4mux_get_type()
  %r3 = call i32 @gst_element_register(ptr %plugin, ptr @.str.mux_name, i32 256, i64 %tm)
  ret i32 %r3
fail:
  ret i32 0
}

; GStreamer 1.14+ dynamic plugin descriptor getter & static registration entrypoint
define dllexport ptr @gst_plugin_ironav2_get_desc() {
  ret ptr @gst_plugin_desc
}

define dllexport void @gst_plugin_ironav2_register() {
  %_r = call i32 @gst_plugin_register_static(
    i32 1, i32 24,
    ptr @.str.plug_name, ptr @.str.plug_desc,
    ptr @ironav2_gst_plugin_init,
    ptr @.str.plug_ver, ptr @.str.plug_lic,
    ptr @.str.plug_src, ptr @.str.plug_pkg, ptr @.str.plug_org)
  ret void
}
