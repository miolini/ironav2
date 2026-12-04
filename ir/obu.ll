; IronAV2 — Pure LLVM IR AV2 Open Bitstream Unit (OBU) Framing & Headers
; Implements AV2 OBU header framing, Temporal Delimiter, Sequence Header, and Frame Header.
; 100% pure LLVM 23 IR.

%BitWriter = type { ptr, i64, i64 }
%BitReader = type { ptr, i64, i64 }

; AV2 Sequence Header descriptor
; { seq_profile, width, height, bit_depth, color_primaries, sb_size }
%Av2SeqHeader = type { i32, i32, i32, i32, i32, i32 }

; AV2 Frame Header descriptor
; { frame_type, base_q_idx, tile_cols, tile_rows, cdef_damping, lr_type }
%Av2FrameHeader = type { i32, i32, i32, i32, i32, i32 }

declare void @av2_bw_write_bit(ptr, i32)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare void @av2_bw_write_leb128(ptr, i64)
declare void @av2_bw_byte_align(ptr)
declare i32 @av2_br_read_bit(ptr)
declare i64 @av2_br_read_bits(ptr, i32)
declare i64 @av2_br_read_leb128(ptr)
declare void @av2_br_byte_align(ptr)

; OBU header: forbidden(1)=0 | obu_type(4) | extension(1)=0 | has_size(1)=1 | reserved(1)=0
; Followed by LEB128 payload_size.
define void @av2_obu_write_header(ptr %bw, i32 %obu_type, i64 %payload_size) {
entry:
  call void @av2_bw_write_bit(ptr %bw, i32 0) ; obu_forbidden_bit
  %type64 = zext i32 %obu_type to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %type64, i32 4)
  call void @av2_bw_write_bit(ptr %bw, i32 0) ; obu_extension_flag
  call void @av2_bw_write_bit(ptr %bw, i32 1) ; obu_has_size_field
  call void @av2_bw_write_bit(ptr %bw, i32 0) ; obu_reserved_1bit
  call void @av2_bw_write_leb128(ptr %bw, i64 %payload_size)
  ret void
}

; Reads OBU header into *out_type and *out_size. Returns 0 on success, -1 on error.
define i32 @av2_obu_read_header(ptr %br, ptr %out_type, ptr %out_size) {
entry:
  %forbidden = call i32 @av2_br_read_bit(ptr %br)
  %bad = icmp ne i32 %forbidden, 0
  br i1 %bad, label %err, label %ok

err:
  ret i32 -1

ok:
  %type64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %type32 = trunc i64 %type64 to i32
  store i32 %type32, ptr %out_type, align 4
  %ext = call i32 @av2_br_read_bit(ptr %br)
  %has_size = call i32 @av2_br_read_bit(ptr %br)
  %_res = call i32 @av2_br_read_bit(ptr %br)
  %has_ext = icmp ne i32 %ext, 0
  br i1 %has_ext, label %skip_ext, label %check_size

skip_ext:
  %_ext_byte = call i64 @av2_br_read_bits(ptr %br, i32 8)
  br label %check_size

check_size:
  %sz_present = icmp ne i32 %has_size, 0
  br i1 %sz_present, label %read_sz, label %no_sz

read_sz:
  %sz = call i64 @av2_br_read_leb128(ptr %br)
  store i64 %sz, ptr %out_size, align 8
  ret i32 0

no_sz:
  store i64 0, ptr %out_size, align 8
  ret i32 0
}

; OBU_TEMPORAL_DELIMITER (type = 2, payload = 0 bytes)
define void @av2_write_temporal_delimiter(ptr %bw) {
entry:
  call void @av2_obu_write_header(ptr %bw, i32 2, i64 0)
  ret void
}

; OBU_SEQUENCE_HEADER (type = 1, fixed 7-byte compact AV2 sequence header payload)
; Layout (56 bits):
;   seq_profile(3) | bit_depth_idx(2) | sb_size_idx(2) | color_primaries(5)
;   | max_frame_width_minus_1(16) | max_frame_height_minus_1(16) | reserved(12)
define void @av2_write_seq_header_obu(ptr %bw, ptr %seq) {
entry:
  call void @av2_obu_write_header(ptr %bw, i32 1, i64 7)

  %p_prof = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 0
  %prof = load i32, ptr %p_prof, align 4
  %prof64 = zext i32 %prof to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %prof64, i32 3)

  ; bit_depth: 8 -> 0, 10 -> 1, 12 -> 2
  %p_bd = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 3
  %bd = load i32, ptr %p_bd, align 4
  %bd_m8 = sub i32 %bd, 8
  %bd_idx = lshr i32 %bd_m8, 1
  %bd_idx64 = zext i32 %bd_idx to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %bd_idx64, i32 2)

  ; sb_size: 64 -> 0, 128 -> 1, 256 -> 2 (AV2 supports up to 256x256 superblocks)
  %p_sb = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 5
  %sb = load i32, ptr %p_sb, align 4
  %is_256 = icmp eq i32 %sb, 256
  %is_128 = icmp eq i32 %sb, 128
  %sb_idx0 = select i1 %is_128, i64 1, i64 0
  %sb_idx = select i1 %is_256, i64 2, i64 %sb_idx0
  call void @av2_bw_write_bits(ptr %bw, i64 %sb_idx, i32 2)

  %p_cp = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 4
  %cp = load i32, ptr %p_cp, align 4
  %cp64 = zext i32 %cp to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %cp64, i32 5)

  %p_w = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 1
  %w = load i32, ptr %p_w, align 4
  %w_m1 = sub i32 %w, 1
  %w_m1_64 = zext i32 %w_m1 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %w_m1_64, i32 16)

  %p_h = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 2
  %h = load i32, ptr %p_h, align 4
  %h_m1 = sub i32 %h, 1
  %h_m1_64 = zext i32 %h_m1 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %h_m1_64, i32 16)

  ; trailing 12 reserved bits to align to 56 bits (7 bytes)
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 12)
  ret void
}

define i32 @av2_read_seq_header_payload(ptr %br, ptr %seq) {
entry:
  %prof64 = call i64 @av2_br_read_bits(ptr %br, i32 3)
  %prof = trunc i64 %prof64 to i32
  %p_prof = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 0
  store i32 %prof, ptr %p_prof, align 4

  %bd_idx64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %bd_idx = trunc i64 %bd_idx64 to i32
  %bd_x2 = shl i32 %bd_idx, 1
  %bd = add i32 %bd_x2, 8
  %p_bd = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 3
  store i32 %bd, ptr %p_bd, align 4

  %sb_idx64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %sb_idx = trunc i64 %sb_idx64 to i32
  %is_2 = icmp eq i32 %sb_idx, 2
  %is_1 = icmp eq i32 %sb_idx, 1
  %sb0 = select i1 %is_1, i32 128, i32 64
  %sb = select i1 %is_2, i32 256, i32 %sb0
  %p_sb = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 5
  store i32 %sb, ptr %p_sb, align 4

  %cp64 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %cp = trunc i64 %cp64 to i32
  %p_cp = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 4
  store i32 %cp, ptr %p_cp, align 4

  %w_m1_64 = call i64 @av2_br_read_bits(ptr %br, i32 16)
  %w_m1 = trunc i64 %w_m1_64 to i32
  %w = add i32 %w_m1, 1
  %p_w = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 1
  store i32 %w, ptr %p_w, align 4

  %h_m1_64 = call i64 @av2_br_read_bits(ptr %br, i32 16)
  %h_m1 = trunc i64 %h_m1_64 to i32
  %h = add i32 %h_m1, 1
  %p_h = getelementptr inbounds %Av2SeqHeader, ptr %seq, i32 0, i32 2
  store i32 %h, ptr %p_h, align 4

  %_res = call i64 @av2_br_read_bits(ptr %br, i32 12)
  ret i32 0
}

; AV2 Frame Header (32 bits = 4 bytes):
;   frame_type(2) | base_q_idx(8) | tile_cols(4) | tile_rows(4) | cdef_damping(4) | lr_type(2) | pad(8)
define void @av2_write_frame_header(ptr %bw, ptr %fh) {
entry:
  %p_ft = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 0
  %ft = load i32, ptr %p_ft, align 4
  %ft64 = zext i32 %ft to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %ft64, i32 2)

  %p_q = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  %q = load i32, ptr %p_q, align 4
  %q64 = zext i32 %q to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %q64, i32 8)

  %p_tc = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 2
  %tc = load i32, ptr %p_tc, align 4
  %tc64 = zext i32 %tc to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %tc64, i32 4)

  %p_tr = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 3
  %tr = load i32, ptr %p_tr, align 4
  %tr64 = zext i32 %tr to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %tr64, i32 4)

  %p_cd = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 4
  %cd = load i32, ptr %p_cd, align 4
  %cd64 = zext i32 %cd to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %cd64, i32 4)

  %p_lr = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 5
  %lr = load i32, ptr %p_lr, align 4
  %lr64 = zext i32 %lr to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %lr64, i32 2)

  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 8)
  ret void
}

define i32 @av2_read_frame_header(ptr %br, ptr %fh) {
entry:
  %ft64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %ft = trunc i64 %ft64 to i32
  %p_ft = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 0
  store i32 %ft, ptr %p_ft, align 4

  %q64 = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %q = trunc i64 %q64 to i32
  %p_q = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  store i32 %q, ptr %p_q, align 4

  %tc64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %tc = trunc i64 %tc64 to i32
  %p_tc = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 2
  store i32 %tc, ptr %p_tc, align 4

  %tr64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %tr = trunc i64 %tr64 to i32
  %p_tr = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 3
  store i32 %tr, ptr %p_tr, align 4

  %cd64 = call i64 @av2_br_read_bits(ptr %br, i32 4)
  %cd = trunc i64 %cd64 to i32
  %p_cd = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 4
  store i32 %cd, ptr %p_cd, align 4

  %lr64 = call i64 @av2_br_read_bits(ptr %br, i32 2)
  %lr = trunc i64 %lr64 to i32
  %p_lr = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 5
  store i32 %lr, ptr %p_lr, align 4

  %_pad = call i64 @av2_br_read_bits(ptr %br, i32 8)
  ret i32 0
}
