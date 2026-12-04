; IronAV2 — Pure LLVM IR Unit Test for Bitstream & OBU Layer
; Verifies f(n) bit I/O, LEB128, UVLC, Temporal Delimiter, Sequence Header, and Frame Header.

%BitWriter = type { ptr, i64, i64 }
%BitReader = type { ptr, i64, i64 }
%Av2SeqHeader = type { i32, i32, i32, i32, i32, i32 }
%Av2FrameHeader = type { i32, i32, i32, i32, i32, i32 }

declare i32 @puts(ptr)
declare void @av2_bw_init(ptr, ptr, i64)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare void @av2_bw_write_leb128(ptr, i64)
declare void @av2_bw_write_uvlc(ptr, i32)
declare void @av2_bw_byte_align(ptr)
declare i64 @av2_bw_bytes_written(ptr)

declare void @av2_br_init(ptr, ptr, i64)
declare i64 @av2_br_read_bits(ptr, i32)
declare i64 @av2_br_read_leb128(ptr)
declare i32 @av2_br_read_uvlc(ptr)
declare void @av2_br_byte_align(ptr)

declare void @av2_write_temporal_delimiter(ptr)
declare void @av2_write_seq_header_obu(ptr, ptr)
declare i32 @av2_obu_read_header(ptr, ptr, ptr)
declare i32 @av2_read_seq_header_payload(ptr, ptr)
declare void @av2_write_frame_header(ptr, ptr)
declare i32 @av2_read_frame_header(ptr, ptr)

@.str.pass = private unnamed_addr constant [53 x i8] c"[PASS] test_bitstream: bits/LEB128/UVLC/OBU verified\00"
@.str.fail = private unnamed_addr constant [38 x i8] c"[FAIL] test_bitstream: mismatch found\00"

define i32 @main() {
entry:
  %buf = alloca [256 x i8], align 16
  %bw = alloca %BitWriter, align 8
  %br = alloca %BitReader, align 8
  %seq_in = alloca %Av2SeqHeader, align 4
  %seq_out = alloca %Av2SeqHeader, align 4
  %fh_in = alloca %Av2FrameHeader, align 4
  %fh_out = alloca %Av2FrameHeader, align 4
  %obu_type = alloca i32, align 4
  %obu_size = alloca i64, align 8

  ; Initialize writer
  call void @av2_bw_init(ptr %bw, ptr %buf, i64 256)

  ; 1. Write mixed-width bitfields + LEB128 + UVLC
  call void @av2_bw_write_bits(ptr %bw, i64 21, i32 5)        ; 0b10101
  call void @av2_bw_write_bits(ptr %bw, i64 5678, i32 13)
  call void @av2_bw_write_leb128(ptr %bw, i64 16384)
  call void @av2_bw_write_uvlc(ptr %bw, i32 42)
  call void @av2_bw_write_uvlc(ptr %bw, i32 0)
  call void @av2_bw_byte_align(ptr %bw)

  ; 2. Write AV2 OBUs: Temporal Delimiter + Sequence Header (1920x1080, 10-bit, SB=256)
  call void @av2_write_temporal_delimiter(ptr %bw)

  store %Av2SeqHeader { i32 1, i32 1920, i32 1080, i32 10, i32 9, i32 256 }, ptr %seq_in, align 4
  call void @av2_write_seq_header_obu(ptr %bw, ptr %seq_in)

  ; 3. Write Frame Header (KEY=0, q=48, 2x2 tiles, cdef_damping=5, lr=WIENER(1))
  store %Av2FrameHeader { i32 0, i32 48, i32 2, i32 2, i32 5, i32 1 }, ptr %fh_in, align 4
  call void @av2_write_frame_header(ptr %bw, ptr %fh_in)

  %written = call i64 @av2_bw_bytes_written(ptr %bw)

  ; Read back everything
  call void @av2_br_init(ptr %br, ptr %buf, i64 %written)

  %r1 = call i64 @av2_br_read_bits(ptr %br, i32 5)
  %ok1 = icmp eq i64 %r1, 21
  br i1 %ok1, label %c2, label %fail

c2:
  %r2 = call i64 @av2_br_read_bits(ptr %br, i32 13)
  %ok2 = icmp eq i64 %r2, 5678
  br i1 %ok2, label %c3, label %fail

c3:
  %r3 = call i64 @av2_br_read_leb128(ptr %br)
  %ok3 = icmp eq i64 %r3, 16384
  br i1 %ok3, label %c4, label %fail

c4:
  %r4 = call i32 @av2_br_read_uvlc(ptr %br)
  %ok4 = icmp eq i32 %r4, 42
  br i1 %ok4, label %c5, label %fail

c5:
  %r5 = call i32 @av2_br_read_uvlc(ptr %br)
  %ok5 = icmp eq i32 %r5, 0
  br i1 %ok5, label %c6, label %fail

c6:
  call void @av2_br_byte_align(ptr %br)
  ; Read Temporal Delimiter OBU
  %st_td = call i32 @av2_obu_read_header(ptr %br, ptr %obu_type, ptr %obu_size)
  %t_td = load i32, ptr %obu_type, align 4
  %s_td = load i64, ptr %obu_size, align 8
  %ok6a = icmp eq i32 %st_td, 0
  %ok6b = icmp eq i32 %t_td, 2
  %ok6c = icmp eq i64 %s_td, 0
  %ok6ab = and i1 %ok6a, %ok6b
  %ok6 = and i1 %ok6ab, %ok6c
  br i1 %ok6, label %c7, label %fail

c7:
  ; Read Sequence Header OBU
  %st_sh = call i32 @av2_obu_read_header(ptr %br, ptr %obu_type, ptr %obu_size)
  %t_sh = load i32, ptr %obu_type, align 4
  %s_sh = load i64, ptr %obu_size, align 8
  %ok7a = icmp eq i32 %st_sh, 0
  %ok7b = icmp eq i32 %t_sh, 1
  %ok7c = icmp eq i64 %s_sh, 7
  %ok7ab = and i1 %ok7a, %ok7b
  %ok7 = and i1 %ok7ab, %ok7c
  br i1 %ok7, label %c8, label %fail

c8:
  %_rs = call i32 @av2_read_seq_header_payload(ptr %br, ptr %seq_out)
  %w_ptr = getelementptr inbounds %Av2SeqHeader, ptr %seq_out, i32 0, i32 1
  %w_val = load i32, ptr %w_ptr, align 4
  %h_ptr = getelementptr inbounds %Av2SeqHeader, ptr %seq_out, i32 0, i32 2
  %h_val = load i32, ptr %h_ptr, align 4
  %bd_ptr = getelementptr inbounds %Av2SeqHeader, ptr %seq_out, i32 0, i32 3
  %bd_val = load i32, ptr %bd_ptr, align 4
  %sb_ptr = getelementptr inbounds %Av2SeqHeader, ptr %seq_out, i32 0, i32 5
  %sb_val = load i32, ptr %sb_ptr, align 4

  %ok8a = icmp eq i32 %w_val, 1920
  %ok8b = icmp eq i32 %h_val, 1080
  %ok8c = icmp eq i32 %bd_val, 10
  %ok8d = icmp eq i32 %sb_val, 256
  %ok8ab = and i1 %ok8a, %ok8b
  %ok8cd = and i1 %ok8c, %ok8d
  %ok8 = and i1 %ok8ab, %ok8cd
  br i1 %ok8, label %c9, label %fail

c9:
  %_rf = call i32 @av2_read_frame_header(ptr %br, ptr %fh_out)
  %q_ptr = getelementptr inbounds %Av2FrameHeader, ptr %fh_out, i32 0, i32 1
  %q_val = load i32, ptr %q_ptr, align 4
  %cd_ptr = getelementptr inbounds %Av2FrameHeader, ptr %fh_out, i32 0, i32 4
  %cd_val = load i32, ptr %cd_ptr, align 4
  %ok9a = icmp eq i32 %q_val, 48
  %ok9b = icmp eq i32 %cd_val, 5
  %ok9 = and i1 %ok9a, %ok9b
  br i1 %ok9, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
