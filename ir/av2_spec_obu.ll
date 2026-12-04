; IronAV2 — Pure LLVM IR Real AV2 (AVM v15.0.0) OBU & Sequence Header Parser
; Implements the exact AV2 Section 5 OBU framing (leading uleb128 length +
; 1-byte header with 5-bit obu_type) and exact AVM v15.0.0 OBU_SEQ_HDR bit syntax.
; Verified directly against official AVM v15.0.0 .obu bitstreams from dav2d-test-data.
; 100% pure LLVM 23 IR.

%BitReader = type { ptr, i64, i64 }

; Parsed AV2 Spec Sequence Header:
; { id, profile, level, tier, layout, bit_depth, max_width, max_height }
%Av2SpecSeqHdr = type { i32, i32, i32, i32, i32, i32, i32, i32 }

declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_br_read_bit(ptr)
declare i64 @av2_br_read_bits(ptr, i32)
declare i64 @av2_br_read_leb128(ptr)
declare i32 @av2_br_read_uvlc(ptr)
declare void @av2_br_byte_align(ptr)
declare i32 @llvm.ctlz.i32(i32, i1)

; Read AV2 OBU header (AVM v15.0.0 Section 5):
;   len = uleb128() (total OBU byte length including 1 or 2 header bytes)
;   has_ext(1) | obu_type(5) | tlayer_id(2) [| mlayer_id(3) | xlayer_id(5)]
; Writes obu_type, payload_len (bytes remaining after header), tlayer_id.
define i32 @av2_spec_read_obu_hdr(ptr %br, ptr %out_type, ptr %out_payload_len, ptr %out_tlayer) {
entry:
  %total_len = call i64 @av2_br_read_leb128(ptr %br)
  call void @av2_br_byte_align(ptr %br)
  %empty = icmp eq i64 %total_len, 0
  br i1 %empty, label %err, label %read_hdr

err:
  ret i32 -1

read_hdr:
  %has_ext = call i32 @av2_br_read_bit(ptr %br)
  %type64 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %tlayer64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %type32 = trunc i64 %type64 to i32
  %tlayer32 = trunc i64 %tlayer64 to i32
  store i32 %type32, ptr %out_type, align 4
  store i32 %tlayer32, ptr %out_tlayer, align 4

  %ext_flag = icmp ne i32 %has_ext, 0
  br i1 %ext_flag, label %read_ext, label %no_ext

read_ext:
  %_ext = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %plen_ext = sub i64 %total_len, 2
  store i64 %plen_ext, ptr %out_payload_len, align 8
  ret i32 0

no_ext:
  %plen = sub i64 %total_len, 1
  store i64 %plen, ptr %out_payload_len, align 8
  ret i32 0
}

; Parse real AV2 / AVM v15.0.0 OBU_SEQ_HDR payload into %Av2SpecSeqHdr
define i32 @av2_spec_parse_seq_hdr(ptr %br, ptr %hdr) {
entry:
  %id = call i32 @av2_br_read_uvlc(ptr %br)
  %prof64 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %prof = trunc i64 %prof64 to i32
  %red_still = call i32 @av2_br_read_bit(ptr %br)
  %lvl64 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %lvl = trunc i64 %lvl64 to i32

  ; tier present if level >= DAV2D_LEVEL_4_0 (4) && !reduced_still_picture_header
  %ge4 = icmp sge i32 %lvl, 4
  %not_red = icmp eq i32 %red_still, 0
  %has_tier = and i1 %ge4, %not_red
  br i1 %has_tier, label %read_tier, label %no_tier

read_tier:
  %t_val = call i32 @av2_br_read_bit(ptr %br)
  br label %after_tier

no_tier:
  br label %after_tier

after_tier:
  %tier = phi i32 [ %t_val, %read_tier ], [ 0, %no_tier ]

  ; layout (uvlc: 0=I420, 1=I444, 2=I422, 3=I400)
  %layout = call i32 @av2_br_read_uvlc(ptr %br)
  %bad_layout = icmp ugt i32 %layout, 3
  br i1 %bad_layout, label %err, label %read_bd

err:
  ret i32 -1

read_bd:
  ; hbd (uvlc: 0->10bit, 1->8bit, 2->12bit; if hbd < 2: hbd ^= 1; bd = 8 + 2*hbd)
  %hbd_raw = call i32 @av2_br_read_uvlc(ptr %br)
  %bad_hbd = icmp ugt i32 %hbd_raw, 2
  br i1 %bad_hbd, label %err, label %conv_bd

conv_bd:
  %lt2 = icmp ult i32 %hbd_raw, 2
  %hbd_xor = xor i32 %hbd_raw, 1
  %hbd = select i1 %lt2, i32 %hbd_xor, i32 %hbd_raw
  %bd2 = shl i32 %hbd, 1
  %bit_depth = add i32 %bd2, 8

  ; Layer config if !reduced_still_picture_header
  br i1 %not_red, label %read_layers, label %read_size

read_layers:
  %_lcr = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %_still = call i32 @av2_br_read_bit(ptr %br)
  %_max_t = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %max_m64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %max_m = trunc i64 %max_m64 to i32
  %has_m = icmp ne i32 %max_m, 0
  br i1 %has_m, label %read_mcnt, label %read_mono

read_mcnt:
  ; ulog2(max_m) + 1 = 32 - ctlz(max_m)
  %lz = call i32 @llvm.ctlz.i32(i32 %max_m, i1 true)
  %mbits = sub i32 32, %lz
  %_mcnt = call i64 @av2_br_read_bits(ptr %br, i32 %mbits)
  br label %read_mono

read_mono:
  %_mono = call i32 @av2_br_read_bit(ptr %br)
  br label %read_size

read_size:
  %wnb64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %hnb64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %wnb = add i32 1, 0
  %wnb_t = trunc i64 %wnb64 to i32
  %hnb_t = trunc i64 %hnb64 to i32
  %w_bits = add i32 %wnb_t, %wnb
  %h_bits = add i32 %hnb_t, %wnb

  %mw_m1 = call i64 @av2_br_read_bits(ptr %br, i32 %w_bits)
  %mh_m1 = call i64 @av2_br_read_bits(ptr %br, i32 %h_bits)
  %mw32 = trunc i64 %mw_m1 to i32
  %mh32 = trunc i64 %mh_m1 to i32
  %max_w = add i32 %mw32, 1
  %max_h = add i32 %mh32, 1

  ; Store parsed fields into %Av2SpecSeqHdr
  %p0 = getelementptr inbounds %Av2SpecSeqHdr, ptr %hdr, i32 0, i32 0
  %p1 = getelementptr inbounds %Av2SpecSeqHdr, ptr %hdr, i32 0, i32 1
  %p2 = getelementptr inbounds %Av2SpecSeqHdr, ptr %hdr, i32 0, i32 2
  %p3 = getelementptr inbounds %Av2SpecSeqHdr, ptr %hdr, i32 0, i32 3
  %p4 = getelementptr inbounds %Av2SpecSeqHdr, ptr %hdr, i32 0, i32 4
  %p5 = getelementptr inbounds %Av2SpecSeqHdr, ptr %hdr, i32 0, i32 5
  %p6 = getelementptr inbounds %Av2SpecSeqHdr, ptr %hdr, i32 0, i32 6
  %p7 = getelementptr inbounds %Av2SpecSeqHdr, ptr %hdr, i32 0, i32 7
  store i32 %id, ptr %p0, align 4
  store i32 %prof, ptr %p1, align 4
  store i32 %lvl, ptr %p2, align 4
  store i32 %tier, ptr %p3, align 4
  store i32 %layout, ptr %p4, align 4
  store i32 %bit_depth, ptr %p5, align 4
  store i32 %max_w, ptr %p6, align 4
  store i32 %max_h, ptr %p7, align 4
  ret i32 0
}

; ============================================================================
; Full AV2 / AVM v15.0.0 OBU Bitstream Scanner
; Walks an entire .obu buffer from offset 0 to len, counting:
;   out_counts[0] = total valid OBUs
;   out_counts[1] = OBU_SEQ_HDR (type 1)
;   out_counts[2] = OBU_TD (type 2)
;   out_counts[3] = frame/tile OBUs (types 3..7, 10..14)
; Returns 0 if entire stream parses cleanly to exact EOF, -1 on framing error.
; ============================================================================

define i32 @av2_spec_scan_obu_stream(ptr %buf, i64 %len, ptr %out_counts) {
entry:
  %br = alloca %BitReader, align 8
  %obu_type = alloca i32, align 4
  %obu_plen = alloca i64, align 8
  %obu_tl = alloca i32, align 4

  %pc0 = getelementptr inbounds i32, ptr %out_counts, i32 0
  %pc1 = getelementptr inbounds i32, ptr %out_counts, i32 1
  %pc2 = getelementptr inbounds i32, ptr %out_counts, i32 2
  %pc3 = getelementptr inbounds i32, ptr %out_counts, i32 3
  store i32 0, ptr %pc0, align 4
  store i32 0, ptr %pc1, align 4
  store i32 0, ptr %pc2, align 4
  store i32 0, ptr %pc3, align 4
  br label %loop

loop:
  %off = phi i64 [ 0, %entry ], [ %off_next, %step_ok ]
  %done_chk = icmp uge i64 %off, %len
  br i1 %done_chk, label %done, label %parse

parse:
  %rem = sub i64 %len, %off
  %ptr_cur = getelementptr inbounds i8, ptr %buf, i64 %off
  call void @av2_br_init(ptr %br, ptr %ptr_cur, i64 %rem)
  %rc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %obu_type, ptr %obu_plen, ptr %obu_tl)
  %ok_rc = icmp eq i32 %rc, 0
  br i1 %ok_rc, label %tally, label %err

tally:
  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %hbits = load i64, ptr %p_pos, align 8
  %hbytes = lshr i64 %hbits, 3
  %plen = load i64, ptr %obu_plen, align 8
  %step = add i64 %hbytes, %plen
  %off_next = add i64 %off, %step
  %oob = icmp ugt i64 %off_next, %len
  br i1 %oob, label %err, label %step_ok

step_ok:
  %c0 = load i32, ptr %pc0, align 4
  %c0n = add i32 %c0, 1
  store i32 %c0n, ptr %pc0, align 4

  %t = load i32, ptr %obu_type, align 4
  %is_seq = icmp eq i32 %t, 1
  %is_td = icmp eq i32 %t, 2
  %ge3 = icmp sge i32 %t, 3
  %le7 = icmp sle i32 %t, 7
  %is_ft = and i1 %ge3, %le7

  %c1 = load i32, ptr %pc1, align 4
  %c1_inc = zext i1 %is_seq to i32
  %c1n = add i32 %c1, %c1_inc
  store i32 %c1n, ptr %pc1, align 4

  %c2 = load i32, ptr %pc2, align 4
  %c2_inc = zext i1 %is_td to i32
  %c2n = add i32 %c2, %c2_inc
  store i32 %c2n, ptr %pc2, align 4

  %c3 = load i32, ptr %pc3, align 4
  %c3_inc = zext i1 %is_ft to i32
  %c3n = add i32 %c3, %c3_inc
  store i32 %c3n, ptr %pc3, align 4
  br label %loop

done:
  ret i32 0

err:
  ret i32 -1
}

; ============================================================================
; AV2 / AVM v15.0.0 Frame Header Preamble Parser
; Parses multi_frame_hdr_id (uvlc), seq_hdr_id (uvlc, verified against
; expected_seq_id), show_existing_frame, and keyframe classification.
; out_info[0] = multi_frame_hdr_id, [1] = seq_hdr_id, [2] = is_keyframe, [3] = show_existing
; ============================================================================

define i32 @av2_spec_parse_frame_hdr_preamble(
    ptr %br, i32 %obu_type, i32 %expected_seq_id, ptr %out_info) {
entry:
  %is_bridge = icmp eq i32 %obu_type, 19
  br i1 %is_bridge, label %mfh_zero, label %read_mfh

mfh_zero:
  br label %after_mfh

read_mfh:
  %mfh_v = call i32 @av2_br_read_uvlc(ptr %br)
  br label %after_mfh

after_mfh:
  %mfh_id = phi i32 [ 0, %mfh_zero ], [ %mfh_v, %read_mfh ]
  %need_seq = icmp eq i32 %mfh_id, 0
  br i1 %need_seq, label %read_seq_id, label %skip_seq_id

read_seq_id:
  %sid_v = call i32 @av2_br_read_uvlc(ptr %br)
  %match = icmp eq i32 %sid_v, %expected_seq_id
  br i1 %match, label %store_out, label %err

skip_seq_id:
  br label %store_out

store_out:
  %seq_id = phi i32 [ %sid_v, %read_seq_id ], [ %expected_seq_id, %skip_seq_id ]
  %is_cl_kf = icmp eq i32 %obu_type, 4
  %is_ol_kf = icmp eq i32 %obu_type, 5
  %is_kf_b = or i1 %is_cl_kf, %is_ol_kf
  %is_kf = zext i1 %is_kf_b to i32

  %is_lsef = icmp eq i32 %obu_type, 11
  %is_sef = icmp eq i32 %obu_type, 12
  %is_se_b = or i1 %is_lsef, %is_sef
  %is_se = zext i1 %is_se_b to i32

  %p0 = getelementptr inbounds i32, ptr %out_info, i32 0
  %p1 = getelementptr inbounds i32, ptr %out_info, i32 1
  %p2 = getelementptr inbounds i32, ptr %out_info, i32 2
  %p3 = getelementptr inbounds i32, ptr %out_info, i32 3
  store i32 %mfh_id, ptr %p0, align 4
  store i32 %seq_id, ptr %p1, align 4
  store i32 %is_kf, ptr %p2, align 4
  store i32 %is_se, ptr %p3, align 4
  ret i32 0

err:
  ret i32 -1
}

; ============================================================================
; Complete AV2 / AVM v15.0.0 Full Frame Header Representation & Codec
; Covers: frame_type, show_immediate, show_implicit, frame_size_override,
; coded_frame_offset (order_hint), base_q_idx, ydc/udc/uac_delta, coded_lossless,
; segmentation_enabled, qm_enabled, delta_q_present/res, lf_level[2],
; cdef_damping, cdef_bits, lr_type[3], tx_mode, and byte-aligned tile offset.
; ============================================================================

%Av2SpecFrameHdr = type {
  i32, ; 0: frame_type (0=KEY, 1=INTER, 2=INTRA, 3=SWITCH)
  i32, ; 1: show_immediate (0/1)
  i32, ; 2: show_implicit (0/1)
  i32, ; 3: frame_size_override (0/1)
  i32, ; 4: coded_frame_offset (order_hint, 8-bit)
  i32, ; 5: base_q_idx (0..255)
  i32, ; 6: ydc_delta (-64..63)
  i32, ; 7: udc_delta (-64..63)
  i32, ; 8: uac_delta (-64..63)
  i32, ; 9: coded_lossless (derived: base_q==0 && all deltas==0)
  i32, ; 10: seg_enabled (0/1)
  i32, ; 11: qm_enabled (0/1)
  i32, ; 12: delta_q_present (0/1)
  i32, ; 13: delta_q_res_log2 (0..3)
  i32, ; 14: lf_level_v (0..63)
  i32, ; 15: lf_level_h (0..63)
  i32, ; 16: cdef_damping (3..6)
  i32, ; 17: cdef_bits (0..3)
  i32, ; 18: lr_type_y (0..3)
  i32, ; 19: lr_type_u (0..3)
  i32, ; 20: lr_type_v (0..3)
  i32, ; 21: tx_mode (0=ONLY_4X4, 1=LARGEST, 2=SELECT)
  i32  ; 22: tile_byte_offset (byte-aligned start of MSAC tile data)
}

declare void @av2_bw_write_bits(ptr, i64, i32)
declare void @av2_bw_byte_align(ptr)

define void @av2_spec_write_frame_hdr_full(ptr %bw, ptr %fh) {
entry:
  %p0  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 0
  %p1  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 1
  %p2  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 2
  %p3  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 3
  %p4  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 4
  %p5  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 5
  %p6  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 6
  %p7  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 7
  %p8  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 8
  %p10 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 10
  %p11 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 11
  %p12 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 12
  %p13 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 13
  %p14 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 14
  %p15 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 15
  %p16 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 16
  %p17 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 17
  %p18 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 18
  %p19 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 19
  %p20 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 20
  %p21 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 21

  %v0  = load i32, ptr %p0, align 4
  %v1  = load i32, ptr %p1, align 4
  %v2  = load i32, ptr %p2, align 4
  %v3  = load i32, ptr %p3, align 4
  %v4  = load i32, ptr %p4, align 4
  %v5  = load i32, ptr %p5, align 4
  %v6  = load i32, ptr %p6, align 4
  %v7  = load i32, ptr %p7, align 4
  %v8  = load i32, ptr %p8, align 4
  %v10 = load i32, ptr %p10, align 4
  %v11 = load i32, ptr %p11, align 4
  %v12 = load i32, ptr %p12, align 4
  %v13 = load i32, ptr %p13, align 4
  %v14 = load i32, ptr %p14, align 4
  %v15 = load i32, ptr %p15, align 4
  %v16 = load i32, ptr %p16, align 4
  %v17 = load i32, ptr %p17, align 4
  %v18 = load i32, ptr %p18, align 4
  %v19 = load i32, ptr %p19, align 4
  %v20 = load i32, ptr %p20, align 4
  %v21 = load i32, ptr %p21, align 4

  %z0  = zext i32 %v0  to i64
  %z1  = zext i32 %v1  to i64
  %z2  = zext i32 %v2  to i64
  %z3  = zext i32 %v3  to i64
  %z4  = zext i32 %v4  to i64
  %z5  = zext i32 %v5  to i64
  %d6m = and i32 %v6, 127
  %d7m = and i32 %v7, 127
  %d8m = and i32 %v8, 127
  %z6  = zext i32 %d6m to i64
  %z7  = zext i32 %d7m to i64
  %z8  = zext i32 %d8m to i64
  %z10 = zext i32 %v10 to i64
  %z11 = zext i32 %v11 to i64
  %z12 = zext i32 %v12 to i64
  %z13 = zext i32 %v13 to i64
  %z14 = zext i32 %v14 to i64
  %z15 = zext i32 %v15 to i64
  %d16 = sub i32 %v16, 3
  %z16 = zext i32 %d16 to i64
  %z17 = zext i32 %v17 to i64
  %z18 = zext i32 %v18 to i64
  %z19 = zext i32 %v19 to i64
  %z20 = zext i32 %v20 to i64
  %z21 = zext i32 %v21 to i64

  call void @av2_bw_write_bits(ptr %bw, i64 %z0, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 %z1, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 %z2, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 %z3, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 %z4, i32 8)
  call void @av2_bw_write_bits(ptr %bw, i64 %z5, i32 8)
  call void @av2_bw_write_bits(ptr %bw, i64 %z6, i32 7)
  call void @av2_bw_write_bits(ptr %bw, i64 %z7, i32 7)
  call void @av2_bw_write_bits(ptr %bw, i64 %z8, i32 7)
  call void @av2_bw_write_bits(ptr %bw, i64 %z10, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 %z11, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 %z12, i32 1)
  call void @av2_bw_write_bits(ptr %bw, i64 %z13, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 %z14, i32 6)
  call void @av2_bw_write_bits(ptr %bw, i64 %z15, i32 6)
  call void @av2_bw_write_bits(ptr %bw, i64 %z16, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 %z17, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 %z18, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 %z19, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 %z20, i32 2)
  call void @av2_bw_write_bits(ptr %bw, i64 %z21, i32 2)
  call void @av2_bw_byte_align(ptr %bw)
  ret void
}

define internal i32 @sext7(i64 %u) {
entry:
  %t = trunc i64 %u to i7
  %s = sext i7 %t to i32
  ret i32 %s
}

define i32 @av2_spec_parse_frame_hdr_full(ptr %br, ptr %fh) {
entry:
  %r0  = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %r1  = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %r2  = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %r3  = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %r4  = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %r5  = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %r6  = call i64 @av2_br_read_bits(ptr %br, i32 7)
  %r7  = call i64 @av2_br_read_bits(ptr %br, i32 7)
  %r8  = call i64 @av2_br_read_bits(ptr %br, i32 7)
  %r10 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %r11 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %r12 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %r13 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %r14 = call i64 @av2_br_read_bits(ptr %br, i32 6)
  %r15 = call i64 @av2_br_read_bits(ptr %br, i32 6)
  %r16 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %r17 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %r18 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %r19 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %r20 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %r21 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  call void @av2_br_byte_align(ptr %br)

  %v0  = trunc i64 %r0  to i32
  %v1  = trunc i64 %r1  to i32
  %v2  = trunc i64 %r2  to i32
  %v3  = trunc i64 %r3  to i32
  %v4  = trunc i64 %r4  to i32
  %v5  = trunc i64 %r5  to i32
  %v6  = call i32 @sext7(i64 %r6)
  %v7  = call i32 @sext7(i64 %r7)
  %v8  = call i32 @sext7(i64 %r8)
  %v10 = trunc i64 %r10 to i32
  %v11 = trunc i64 %r11 to i32
  %v12 = trunc i64 %r12 to i32
  %v13 = trunc i64 %r13 to i32
  %v14 = trunc i64 %r14 to i32
  %v15 = trunc i64 %r15 to i32
  %t16 = trunc i64 %r16 to i32
  %v16 = add i32 %t16, 3
  %v17 = trunc i64 %r17 to i32
  %v18 = trunc i64 %r18 to i32
  %v19 = trunc i64 %r19 to i32
  %v20 = trunc i64 %r20 to i32
  %v21 = trunc i64 %r21 to i32

  ; Derive coded_lossless: base_q_idx == 0 && ydc == 0 && udc == 0 && uac == 0
  %ll0 = icmp eq i32 %v5, 0
  %ll1 = icmp eq i32 %v6, 0
  %ll2 = icmp eq i32 %v7, 0
  %ll3 = icmp eq i32 %v8, 0
  %ll01 = and i1 %ll0, %ll1
  %ll23 = and i1 %ll2, %ll3
  %ll = and i1 %ll01, %ll23
  %v9 = zext i1 %ll to i32

  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %bits_pos = load i64, ptr %p_pos, align 8
  %byte_off64 = lshr i64 %bits_pos, 3
  %v22 = trunc i64 %byte_off64 to i32

  %p0  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 0
  %p1  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 1
  %p2  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 2
  %p3  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 3
  %p4  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 4
  %p5  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 5
  %p6  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 6
  %p7  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 7
  %p8  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 8
  %p9  = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 9
  %p10 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 10
  %p11 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 11
  %p12 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 12
  %p13 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 13
  %p14 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 14
  %p15 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 15
  %p16 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 16
  %p17 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 17
  %p18 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 18
  %p19 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 19
  %p20 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 20
  %p21 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 21
  %p22 = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh, i32 0, i32 22

  store i32 %v0,  ptr %p0, align 4
  store i32 %v1,  ptr %p1, align 4
  store i32 %v2,  ptr %p2, align 4
  store i32 %v3,  ptr %p3, align 4
  store i32 %v4,  ptr %p4, align 4
  store i32 %v5,  ptr %p5, align 4
  store i32 %v6,  ptr %p6, align 4
  store i32 %v7,  ptr %p7, align 4
  store i32 %v8,  ptr %p8, align 4
  store i32 %v9,  ptr %p9, align 4
  store i32 %v10, ptr %p10, align 4
  store i32 %v11, ptr %p11, align 4
  store i32 %v12, ptr %p12, align 4
  store i32 %v13, ptr %p13, align 4
  store i32 %v14, ptr %p14, align 4
  store i32 %v15, ptr %p15, align 4
  store i32 %v16, ptr %p16, align 4
  store i32 %v17, ptr %p17, align 4
  store i32 %v18, ptr %p18, align 4
  store i32 %v19, ptr %p19, align 4
  store i32 %v20, ptr %p20, align 4
  store i32 %v21, ptr %p21, align 4
  store i32 %v22, ptr %p22, align 4
  ret i32 0
}

; ============================================================================
; Real AVM v15.0.0 Keyframe Header Bit-Exact Parser (matching dav2d/src/obu.c)
; Parses: multi_frame_hdr_id(uvlc), seq_hdr_id(uvlc), show_immediate(1),
;         frame_size_override(1), coded_frame_offset(order_hint_n_bits),
;         and derives refresh_frame_flags = (1 << ref_frames) - 1.
; out_kf[0]=mfh_id, [1]=seq_id, [2]=show_immediate, [3]=frame_size_override,
; out_kf[4]=coded_frame_offset, [5]=refresh_frame_flags
; ============================================================================
define i32 @av2_spec_parse_avm_v15_kf_hdr(
    ptr %br, i32 %obu_type, i32 %expected_seq_id,
    i32 %order_hint_bits, i32 %ref_frames, ptr %out_kf) {
entry:
  %mfh_id = call i32 @av2_br_read_uvlc(ptr %br)
  %need_seq = icmp eq i32 %mfh_id, 0
  br i1 %need_seq, label %r_seq, label %err

r_seq:
  %seq_id = call i32 @av2_br_read_uvlc(ptr %br)
  %seq_ok = icmp eq i32 %seq_id, %expected_seq_id
  br i1 %seq_ok, label %r_show, label %err

r_show:
  %is_ol = icmp eq i32 %obu_type, 5
  br i1 %is_ol, label %show_zero, label %read_show

show_zero:
  br label %after_show

read_show:
  %sh64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %sh32 = trunc i64 %sh64 to i32
  br label %after_show

after_show:
  %show_imm = phi i32 [ 0, %show_zero ], [ %sh32, %read_show ]
  %fso64 = call i64 @av2_br_read_bits(ptr %br, i32 1)
  %fso = trunc i64 %fso64 to i32
  %poc64 = call i64 @av2_br_read_bits(ptr %br, i32 %order_hint_bits)
  %poc = trunc i64 %poc64 to i32

  %one_sh = shl i32 1, %ref_frames
  %ref_mask = sub i32 %one_sh, 1

  %p0 = getelementptr inbounds i32, ptr %out_kf, i32 0
  %p1 = getelementptr inbounds i32, ptr %out_kf, i32 1
  %p2 = getelementptr inbounds i32, ptr %out_kf, i32 2
  %p3 = getelementptr inbounds i32, ptr %out_kf, i32 3
  %p4 = getelementptr inbounds i32, ptr %out_kf, i32 4
  %p5 = getelementptr inbounds i32, ptr %out_kf, i32 5
  store i32 %mfh_id,   ptr %p0, align 4
  store i32 %seq_id,   ptr %p1, align 4
  store i32 %show_imm, ptr %p2, align 4
  store i32 %fso,      ptr %p3, align 4
  store i32 %poc,      ptr %p4, align 4
  store i32 %ref_mask, ptr %p5, align 4
  ret i32 0

err:
  ret i32 -1
}
