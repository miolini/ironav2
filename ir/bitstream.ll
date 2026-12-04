; IronAV2 — Pure LLVM IR Bitstream Reader & Writer
; Implements AV2 MSB-first bit I/O, LEB128 unsigned varints, UVLC, and byte alignment.
; 100% pure LLVM 23 IR (opaque pointers, target-independent).

%BitWriter = type { ptr, i64, i64 } ; { buf, byte_cap, bit_pos }
%BitReader = type { ptr, i64, i64 } ; { buf, byte_len, bit_pos }

; ============================================================================
; BitWriter
; ============================================================================

define void @av2_bw_init(ptr %bw, ptr %buf, i64 %cap) {
entry:
  %p_buf = getelementptr inbounds %BitWriter, ptr %bw, i32 0, i32 0
  store ptr %buf, ptr %p_buf, align 8
  %p_cap = getelementptr inbounds %BitWriter, ptr %bw, i32 0, i32 1
  store i64 %cap, ptr %p_cap, align 8
  %p_pos = getelementptr inbounds %BitWriter, ptr %bw, i32 0, i32 2
  store i64 0, ptr %p_pos, align 8
  ret void
}

define void @av2_bw_write_bit(ptr %bw, i32 %bit) {
entry:
  %p_buf = getelementptr inbounds %BitWriter, ptr %bw, i32 0, i32 0
  %buf = load ptr, ptr %p_buf, align 8
  %p_cap = getelementptr inbounds %BitWriter, ptr %bw, i32 0, i32 1
  %cap = load i64, ptr %p_cap, align 8
  %p_pos = getelementptr inbounds %BitWriter, ptr %bw, i32 0, i32 2
  %pos = load i64, ptr %p_pos, align 8

  %byte_idx = lshr i64 %pos, 3
  %in_bounds = icmp ult i64 %byte_idx, %cap
  br i1 %in_bounds, label %write, label %done

write:
  %bit_in_byte = and i64 %pos, 7
  %is_new_byte = icmp eq i64 %bit_in_byte, 0
  %byte_ptr = getelementptr inbounds i8, ptr %buf, i64 %byte_idx
  br i1 %is_new_byte, label %clear_byte, label %load_byte

clear_byte:
  store i8 0, ptr %byte_ptr, align 1
  br label %load_byte

load_byte:
  %cur = load i8, ptr %byte_ptr, align 1
  %shift64 = sub i64 7, %bit_in_byte
  %shift8 = trunc i64 %shift64 to i8
  %b_masked = and i32 %bit, 1
  %b8 = trunc i32 %b_masked to i8
  %shifted = shl i8 %b8, %shift8
  %next_byte = or i8 %cur, %shifted
  store i8 %next_byte, ptr %byte_ptr, align 1

  %next_pos = add i64 %pos, 1
  store i64 %next_pos, ptr %p_pos, align 8
  br label %done

done:
  ret void
}

define void @av2_bw_write_bits(ptr %bw, i64 %val, i32 %nbits) {
entry:
  %has_bits = icmp sgt i32 %nbits, 0
  br i1 %has_bits, label %loop.pre, label %done

loop.pre:
  %start_i = sub i32 %nbits, 1
  br label %loop

loop:
  %i = phi i32 [ %start_i, %loop.pre ], [ %i_next, %loop ]
  %i64 = zext i32 %i to i64
  %shifted = lshr i64 %val, %i64
  %bit64 = and i64 %shifted, 1
  %bit32 = trunc i64 %bit64 to i32
  call void @av2_bw_write_bit(ptr %bw, i32 %bit32)
  %i_next = sub i32 %i, 1
  %cont = icmp sge i32 %i_next, 0
  br i1 %cont, label %loop, label %done

done:
  ret void
}

define void @av2_bw_byte_align(ptr %bw) {
entry:
  %p_pos = getelementptr inbounds %BitWriter, ptr %bw, i32 0, i32 2
  %pos = load i64, ptr %p_pos, align 8
  %rem = and i64 %pos, 7
  %aligned = icmp eq i64 %rem, 0
  br i1 %aligned, label %done, label %pad

pad:
  %pad_bits64 = sub i64 8, %rem
  %pad_bits = trunc i64 %pad_bits64 to i32
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 %pad_bits)
  br label %done

done:
  ret void
}

define i64 @av2_bw_bytes_written(ptr %bw) {
entry:
  %p_pos = getelementptr inbounds %BitWriter, ptr %bw, i32 0, i32 2
  %pos = load i64, ptr %p_pos, align 8
  %plus7 = add i64 %pos, 7
  %bytes = lshr i64 %plus7, 3
  ret i64 %bytes
}

; AV2 LEB128 unsigned integer encoding (7 data bits + 1 continuation bit per byte)
define void @av2_bw_write_leb128(ptr %bw, i64 %val) {
entry:
  br label %loop

loop:
  %v = phi i64 [ %val, %entry ], [ %v_next, %loop ]
  %low7 = and i64 %v, 127
  %v_next = lshr i64 %v, 7
  %more = icmp ne i64 %v_next, 0
  %cont_bit = select i1 %more, i64 128, i64 0
  %byte_val = or i64 %low7, %cont_bit
  call void @av2_bw_write_bits(ptr %bw, i64 %byte_val, i32 8)
  br i1 %more, label %loop, label %done

done:
  ret void
}

; AV2 UVLC unsigned Exp-Golomb-like variable-length code:
; Encodes v >= 0 by writing leadingZeros '0' bits, a '1' bit, and leadingZeros LSBs of (v + 1).
define void @av2_bw_write_uvlc(ptr %bw, i32 %val) {
entry:
  %v1 = add i32 %val, 1
  ; Find leadingZeros = floor(log2(v1))
  br label %count_loop

count_loop:
  %tmp = phi i32 [ %v1, %entry ], [ %tmp_next, %count_loop ]
  %lz = phi i32 [ 0, %entry ], [ %lz_next, %count_loop ]
  %gt1 = icmp ugt i32 %tmp, 1
  %tmp_next = lshr i32 %tmp, 1
  %lz_next = add i32 %lz, 1
  br i1 %gt1, label %count_loop, label %emit

emit:
  %has_lz = icmp sgt i32 %lz, 0
  br i1 %has_lz, label %emit_zeros, label %emit_one

emit_zeros:
  call void @av2_bw_write_bits(ptr %bw, i64 0, i32 %lz)
  br label %emit_one

emit_one:
  call void @av2_bw_write_bit(ptr %bw, i32 1)
  br i1 %has_lz, label %emit_rem, label %done

emit_rem:
  %v1_64 = zext i32 %v1 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %v1_64, i32 %lz)
  br label %done

done:
  ret void
}

; ============================================================================
; BitReader
; ============================================================================

define void @av2_br_init(ptr %br, ptr %buf, i64 %len) {
entry:
  %p_buf = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 0
  store ptr %buf, ptr %p_buf, align 8
  %p_len = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 1
  store i64 %len, ptr %p_len, align 8
  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  store i64 0, ptr %p_pos, align 8
  ret void
}

define i32 @av2_br_read_bit(ptr %br) {
entry:
  %p_buf = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 0
  %buf = load ptr, ptr %p_buf, align 8
  %p_len = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 1
  %len = load i64, ptr %p_len, align 8
  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %pos = load i64, ptr %p_pos, align 8

  %byte_idx = lshr i64 %pos, 3
  %in_bounds = icmp ult i64 %byte_idx, %len
  br i1 %in_bounds, label %read, label %eof

read:
  %byte_ptr = getelementptr inbounds i8, ptr %buf, i64 %byte_idx
  %byte_val = load i8, ptr %byte_ptr, align 1
  %bit_in_byte = and i64 %pos, 7
  %shift64 = sub i64 7, %bit_in_byte
  %shift8 = trunc i64 %shift64 to i8
  %shifted = lshr i8 %byte_val, %shift8
  %bit8 = and i8 %shifted, 1
  %bit32 = zext i8 %bit8 to i32

  %next_pos = add i64 %pos, 1
  store i64 %next_pos, ptr %p_pos, align 8
  ret i32 %bit32

eof:
  ret i32 0
}

define i64 @av2_br_read_bits(ptr %br, i32 %nbits) {
entry:
  %has_bits = icmp sgt i32 %nbits, 0
  br i1 %has_bits, label %loop, label %done_zero

done_zero:
  ret i64 0

loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %loop ]
  %acc = phi i64 [ 0, %entry ], [ %acc_next, %loop ]
  %b32 = call i32 @av2_br_read_bit(ptr %br)
  %b64 = zext i32 %b32 to i64
  %acc_shl = shl i64 %acc, 1
  %acc_next = or i64 %acc_shl, %b64
  %i_next = add i32 %i, 1
  %cont = icmp slt i32 %i_next, %nbits
  br i1 %cont, label %loop, label %done

done:
  ret i64 %acc_next
}

define void @av2_br_byte_align(ptr %br) {
entry:
  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %pos = load i64, ptr %p_pos, align 8
  %rem = and i64 %pos, 7
  %aligned = icmp eq i64 %rem, 0
  br i1 %aligned, label %done, label %skip

skip:
  %pad = sub i64 8, %rem
  %next_pos = add i64 %pos, %pad
  store i64 %next_pos, ptr %p_pos, align 8
  br label %done

done:
  ret void
}

define i64 @av2_br_read_leb128(ptr %br) {
entry:
  br label %loop

loop:
  %shift = phi i64 [ 0, %entry ], [ %shift_next, %loop ]
  %acc = phi i64 [ 0, %entry ], [ %acc_next, %loop ]
  %byte64 = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %low7 = and i64 %byte64, 127
  %part = shl i64 %low7, %shift
  %acc_next = or i64 %acc, %part
  %cont_bit = and i64 %byte64, 128
  %more = icmp ne i64 %cont_bit, 0
  %shift_next = add i64 %shift, 7
  %safe = icmp ult i64 %shift_next, 56
  %keep_going = and i1 %more, %safe
  br i1 %keep_going, label %loop, label %done

done:
  ret i64 %acc_next
}

define i32 @av2_br_read_uvlc(ptr %br) {
entry:
  br label %zero_loop

zero_loop:
  %lz = phi i32 [ 0, %entry ], [ %lz_next, %zero_loop ]
  %bit = call i32 @av2_br_read_bit(ptr %br)
  %is_zero = icmp eq i32 %bit, 0
  %lz_next = add i32 %lz, 1
  %safe = icmp ult i32 %lz_next, 32
  %cont = and i1 %is_zero, %safe
  br i1 %cont, label %zero_loop, label %read_val

read_val:
  %is_lz_zero = icmp eq i32 %lz, 0
  br i1 %is_lz_zero, label %ret_zero, label %read_rem

ret_zero:
  ret i32 0

read_rem:
  %rem64 = call i64 @av2_br_read_bits(ptr %br, i32 %lz)
  %rem32 = trunc i64 %rem64 to i32
  %base = shl i32 1, %lz
  %sum = add i32 %base, %rem32
  %res = sub i32 %sum, 1
  ret i32 %res
}
