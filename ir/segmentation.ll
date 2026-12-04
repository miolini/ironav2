; IronAV2 — Pure LLVM IR AV2 Segmentation Map (SEG_ID), Per-SB Delta-Q/Delta-LF,
; and OBU_TILE_LIST / OBU_METADATA Framing (AV2 Spec Sections 5.9.14, 5.11.4, 5.8)
; 100% pure LLVM 23 IR.

; Feature IDs (AV2 Spec Table 8):
;   0 = SEG_LVL_ALT_Q      (signed 9-bit delta_q)
;   1 = SEG_LVL_ALT_LF_Y_V (signed 7-bit delta_lf)
;   2 = SEG_LVL_ALT_LF_Y_H
;   3 = SEG_LVL_ALT_LF_U
;   4 = SEG_LVL_ALT_LF_V
;   5 = SEG_LVL_REF_FRAME  (unsigned 3-bit ref idx)
;   6 = SEG_LVL_SKIP       (1-bit flag)
;   7 = SEG_LVL_GLOBALMV   (1-bit flag)

%Av2SegParams = type {
  i32,            ; 0: enabled (0/1)
  i32,            ; 1: last_active_seg_id (0..7)
  [8 x i8],       ; 2: feature_mask[8] (bitmask of enabled features 0..7)
  [8 x [8 x i16]] ; 3: feature_data[8][8]
}

%Av2DeltaState = type {
  i32, ; 0: cur_q_idx (0..255)
  i32, ; 1: cur_lf_y_v (0..63)
  i32, ; 2: cur_lf_y_h (0..63)
  i32, ; 3: cur_lf_u   (0..63)
  i32, ; 4: cur_lf_v   (0..63)
  i32, ; 5: delta_q_res (shift)
  i32  ; 6: delta_lf_res (shift)
}

declare void @av2_obu_write_header(ptr, i32, i64)
declare i32 @av2_obu_read_header(ptr, ptr, ptr)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare i64 @av2_br_read_bits(ptr, i32)
declare void @av2_bw_write_leb128(ptr, i64)
declare i64 @av2_br_read_leb128(ptr)

define internal i32 @clamp_i32(i32 %v, i32 %lo, i32 %hi) {
entry:
  %lt = icmp slt i32 %v, %lo
  %v1 = select i1 %lt, i32 %lo, i32 %v
  %gt = icmp sgt i32 %v1, %hi
  %v2 = select i1 %gt, i32 %hi, i32 %v1
  ret i32 %v2
}

define void @av2_seg_init(ptr %seg) {
entry:
  %p0 = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 0
  %p1 = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 1
  store i32 0, ptr %p0, align 4
  store i32 0, ptr %p1, align 4
  br label %sl

sl:
  %i = phi i32 [ 0, %entry ], [ %in, %sl_e ]
  %pm = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 2, i32 %i
  store i8 0, ptr %pm, align 1
  br label %fl

fl:
  %j = phi i32 [ 0, %sl ], [ %jn, %fl ]
  %pd = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 3, i32 %i, i32 %j
  store i16 0, ptr %pd, align 2
  %jn = add i32 %j, 1
  %fc = icmp slt i32 %jn, 8
  br i1 %fc, label %fl, label %sl_e

sl_e:
  %in = add i32 %i, 1
  %sc = icmp slt i32 %in, 8
  br i1 %sc, label %sl, label %done

done:
  ret void
}

define void @av2_seg_set_feature(ptr %seg, i32 %seg_id, i32 %feat_id, i32 %val) {
entry:
  %p_en = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 0
  store i32 1, ptr %p_en, align 4
  %p_last = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 1
  %cur_last = load i32, ptr %p_last, align 4
  %gt = icmp sgt i32 %seg_id, %cur_last
  %new_last = select i1 %gt, i32 %seg_id, i32 %cur_last
  store i32 %new_last, ptr %p_last, align 4

  %pm = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 2, i32 %seg_id
  %m8 = load i8, ptr %pm, align 1
  %m32 = zext i8 %m8 to i32
  %bit = shl i32 1, %feat_id
  %m_new = or i32 %m32, %bit
  %m_new8 = trunc i32 %m_new to i8
  store i8 %m_new8, ptr %pm, align 1

  %pd = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 3, i32 %seg_id, i32 %feat_id
  %v16 = trunc i32 %val to i16
  store i16 %v16, ptr %pd, align 2
  ret void
}

; Resolve effective q_index for (base_q_idx, seg_id, sb_delta_q)
define i32 @av2_seg_get_qindex(ptr %seg, i32 %seg_id, i32 %base_q_idx) {
entry:
  %p_en = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 0
  %en = load i32, ptr %p_en, align 4
  %is_en = icmp ne i32 %en, 0
  br i1 %is_en, label %chk_mask, label %ret_base

chk_mask:
  %pm = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 2, i32 %seg_id
  %m8 = load i8, ptr %pm, align 1
  %has_q = and i8 %m8, 1
  %ok = icmp ne i8 %has_q, 0
  br i1 %ok, label %apply, label %ret_base

apply:
  %pd = getelementptr inbounds %Av2SegParams, ptr %seg, i32 0, i32 3, i32 %seg_id, i32 0
  %dq16 = load i16, ptr %pd, align 2
  %dq = sext i16 %dq16 to i32
  %sum = add i32 %base_q_idx, %dq
  %clamped = call i32 @clamp_i32(i32 %sum, i32 0, i32 255)
  ret i32 %clamped

ret_base:
  ret i32 %base_q_idx
}

; Per-superblock delta_q & delta_lf accumulator update
define void @av2_delta_init(ptr %st, i32 %base_q, i32 %base_lf, i32 %q_res, i32 %lf_res) {
entry:
  %p0 = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 0
  %p1 = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 1
  %p2 = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 2
  %p3 = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 3
  %p4 = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 4
  %p5 = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 5
  %p6 = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 6
  store i32 %base_q,  ptr %p0, align 4
  store i32 %base_lf, ptr %p1, align 4
  store i32 %base_lf, ptr %p2, align 4
  store i32 %base_lf, ptr %p3, align 4
  store i32 %base_lf, ptr %p4, align 4
  store i32 %q_res,   ptr %p5, align 4
  store i32 %lf_res,  ptr %p6, align 4
  ret void
}

define i32 @av2_delta_apply_sb_q(ptr %st, i32 %signed_delta) {
entry:
  %pq = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 0
  %pr = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 5
  %cur = load i32, ptr %pq, align 4
  %res = load i32, ptr %pr, align 4
  %step = shl i32 %signed_delta, %res
  %raw = add i32 %cur, %step
  %clamped = call i32 @clamp_i32(i32 %raw, i32 1, i32 255)
  store i32 %clamped, ptr %pq, align 4
  ret i32 %clamped
}

define i32 @av2_delta_apply_sb_lf(ptr %st, i32 %signed_delta) {
entry:
  %pl = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 1
  %pr = getelementptr inbounds %Av2DeltaState, ptr %st, i32 0, i32 6
  %cur = load i32, ptr %pl, align 4
  %res = load i32, ptr %pr, align 4
  %step = shl i32 %signed_delta, %res
  %raw = add i32 %cur, %step
  %clamped = call i32 @clamp_i32(i32 %raw, i32 0, i32 63)
  store i32 %clamped, ptr %pl, align 4
  ret i32 %clamped
}

; OBU_METADATA (obu_type=5): HDR_CLL (metadata_type=1, max_cll:16, max_fall:16)
define void @av2_write_metadata_hdr_cll_obu(ptr %bw, i32 %max_cll, i32 %max_fall) {
entry:
  ; Payload = 1 byte LEB128(1) + 4 bytes (max_cll, max_fall) = 5 bytes
  call void @av2_obu_write_header(ptr %bw, i32 5, i64 5)
  call void @av2_bw_write_leb128(ptr %bw, i64 1)
  %c64 = zext i32 %max_cll to i64
  %f64 = zext i32 %max_fall to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %c64, i32 16)
  call void @av2_bw_write_bits(ptr %bw, i64 %f64, i32 16)
  ret void
}

define i32 @av2_read_metadata_hdr_cll_obu(ptr %br, ptr %out_cll, ptr %out_fall) {
entry:
  %ot = alloca i32, align 4
  %os = alloca i64, align 8
  %st = call i32 @av2_obu_read_header(ptr %br, ptr %ot, ptr %os)
  %ok1 = icmp eq i32 %st, 0
  %t = load i32, ptr %ot, align 4
  %ok2 = icmp eq i32 %t, 5
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %parse, label %err

parse:
  %mt = call i64 @av2_br_read_leb128(ptr %br)
  %ok_mt = icmp eq i64 %mt, 1
  br i1 %ok_mt, label %read_vals, label %err

read_vals:
  %c64 = call i64 @av2_br_read_bits(ptr %br, i32 16)
  %f64 = call i64 @av2_br_read_bits(ptr %br, i32 16)
  %c32 = trunc i64 %c64 to i32
  %f32 = trunc i64 %f64 to i32
  store i32 %c32, ptr %out_cll, align 4
  store i32 %f32, ptr %out_fall, align 4
  ret i32 0

err:
  ret i32 -1
}

; OBU_TILE_LIST (obu_type=8): output_frame_width_in_tiles_minus_1(8),
; output_frame_height_in_tiles_minus_1(8), tile_count_minus_1(16)
define void @av2_write_tile_list_obu(ptr %bw, i32 %w_tiles, i32 %h_tiles, i32 %tile_cnt) {
entry:
  call void @av2_obu_write_header(ptr %bw, i32 8, i64 4)
  %wm1 = sub i32 %w_tiles, 1
  %hm1 = sub i32 %h_tiles, 1
  %cm1 = sub i32 %tile_cnt, 1
  %w64 = zext i32 %wm1 to i64
  %h64 = zext i32 %hm1 to i64
  %c64 = zext i32 %cm1 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %w64, i32 8)
  call void @av2_bw_write_bits(ptr %bw, i64 %h64, i32 8)
  call void @av2_bw_write_bits(ptr %bw, i64 %c64, i32 16)
  ret void
}

define i32 @av2_read_tile_list_obu(ptr %br, ptr %out_w, ptr %out_h, ptr %out_cnt) {
entry:
  %ot = alloca i32, align 4
  %os = alloca i64, align 8
  %st = call i32 @av2_obu_read_header(ptr %br, ptr %ot, ptr %os)
  %ok1 = icmp eq i32 %st, 0
  %t = load i32, ptr %ot, align 4
  %ok2 = icmp eq i32 %t, 8
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %parse, label %err

parse:
  %w64 = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %h64 = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %c64 = call i64 @av2_br_read_bits(ptr %br, i32 16)
  %w = add i32 1, 0
  %w32 = trunc i64 %w64 to i32
  %h32 = trunc i64 %h64 to i32
  %c32 = trunc i64 %c64 to i32
  %wf = add i32 %w32, %w
  %hf = add i32 %h32, 1
  %cf = add i32 %c32, 1
  store i32 %wf, ptr %out_w, align 4
  store i32 %hf, ptr %out_h, align 4
  store i32 %cf, ptr %out_cnt, align 4
  ret i32 0

err:
  ret i32 -1
}
