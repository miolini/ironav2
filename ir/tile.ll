; IronAV2 — Pure LLVM IR AV2 Uniform Tile Grid & Multi-Tile OBU_TILE_GROUP Framing
; Implements AV2 tile_log2, uniform superblock tile grid distribution (matching
; dav2d/src/obu.c), and multi-tile OBU_TILE_GROUP packing/unpacking with
; 4-byte little-endian tile_size_minus_1 headers for parallel tile decoding.
; 100% pure LLVM 23 IR.

declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

; Exact AV2 tile_log2(blk_sz, target): smallest k >= 0 with (blk_sz << k) >= target
define i32 @av2_tile_log2(i32 %blk_sz, i32 %target) {
entry:
  br label %loop

loop:
  %k = phi i32 [ 0, %entry ], [ %kn, %step ]
  %sh = shl i32 %blk_sz, %k
  %lt = icmp slt i32 %sh, %target
  br i1 %lt, label %step, label %done

step:
  %kn = add i32 %k, 1
  br label %loop

done:
  ret i32 %k
}

; Compute uniform AV2 tile start SB indices for n_sbs superblocks and 2^log2_tiles tiles
; Stores out_starts[0..n_tiles] (sentinel out_starts[n_tiles] = n_sbs), returns n_tiles.
define i32 @av2_calc_uniform_tile_starts(i32 %n_sbs, i32 %log2_tiles, ptr %out_starts) {
entry:
  %max_tiles = shl i32 1, %log2_tiles
  %base_w = lshr i32 %n_sbs, %log2_tiles
  %covered = shl i32 %base_w, %log2_tiles
  %extra0 = sub i32 %n_sbs, %covered
  br label %loop

loop:
  %n = phi i32 [ 0, %entry ], [ %nn, %step ]
  %sb = phi i32 [ 0, %entry ], [ %sbn, %step ]
  %extra = phi i32 [ %extra0, %entry ], [ %extra_n, %step ]
  %lt_sb = icmp slt i32 %sb, %n_sbs
  %lt_n = icmp slt i32 %n, %max_tiles
  %cont = and i1 %lt_sb, %lt_n
  br i1 %cont, label %step, label %done

step:
  %p = getelementptr inbounds i32, ptr %out_starts, i32 %n
  store i32 %sb, ptr %p, align 4
  %has_ex = icmp sgt i32 %extra, 0
  %add1 = zext i1 %has_ex to i32
  %w = add i32 %base_w, %add1
  %w_pos = icmp sgt i32 %w, 0
  %w_safe = select i1 %w_pos, i32 %w, i32 1
  %sbn = add i32 %sb, %w_safe
  %extra_dec = sub i32 %extra, 1
  %extra_n = select i1 %has_ex, i32 %extra_dec, i32 0
  %nn = add i32 %n, 1
  br label %loop

done:
  %psent = getelementptr inbounds i32, ptr %out_starts, i32 %n
  store i32 %n_sbs, ptr %psent, align 4
  ret i32 %n
}

; Pack N independent tiles into AV2 OBU_TILE_GROUP payload:
; tiles 0..N-2 prefixed with 4-byte LE (tile_size - 1); final tile N-1 has no size prefix.
define i64 @av2_tile_group_pack(ptr %tile_ptrs, ptr %tile_sizes, i32 %n_tiles, ptr %out_buf) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %in, %copy_done ]
  %off = phi i64 [ 0, %entry ], [ %off_after_copy, %copy_done ]
  %ps = getelementptr inbounds i64, ptr %tile_sizes, i32 %i
  %sz = load i64, ptr %ps, align 8
  %pp = getelementptr inbounds ptr, ptr %tile_ptrs, i32 %i
  %src = load ptr, ptr %pp, align 8

  %last_idx = sub i32 %n_tiles, 1
  %is_last = icmp eq i32 %i, %last_idx
  br i1 %is_last, label %do_copy, label %write_hdr

write_hdr:
  %sz_m1 = sub i64 %sz, 1
  %sz32 = trunc i64 %sz_m1 to i32
  %ph = getelementptr inbounds i8, ptr %out_buf, i64 %off
  store i32 %sz32, ptr %ph, align 1
  %off_hdr = add i64 %off, 4
  br label %do_copy

do_copy:
  %off_c = phi i64 [ %off, %loop ], [ %off_hdr, %write_hdr ]
  %dst = getelementptr inbounds i8, ptr %out_buf, i64 %off_c
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %sz, i1 false)
  %off_after_copy = add i64 %off_c, %sz
  br label %copy_done

copy_done:
  %in = add i32 %i, 1
  %cont = icmp slt i32 %in, %n_tiles
  br i1 %cont, label %loop, label %done

done:
  ret i64 %off_after_copy
}

; Unpack N independent tiles from AV2 OBU_TILE_GROUP payload into out_ptrs[N], out_sizes[N]
define i32 @av2_tile_group_unpack(ptr %in_buf, i64 %in_len, i32 %n_tiles, ptr %out_ptrs, ptr %out_sizes) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %in, %step_done ]
  %off = phi i64 [ 0, %entry ], [ %off_next, %step_done ]
  %last_idx = sub i32 %n_tiles, 1
  %is_last = icmp eq i32 %i, %last_idx
  br i1 %is_last, label %last_tile, label %non_last

non_last:
  %hdr_end = add i64 %off, 4
  %oob1 = icmp ugt i64 %hdr_end, %in_len
  br i1 %oob1, label %err, label %read_sz

read_sz:
  %ph = getelementptr inbounds i8, ptr %in_buf, i64 %off
  %sz_m1_32 = load i32, ptr %ph, align 1
  %sz_m1 = zext i32 %sz_m1_32 to i64
  %sz = add i64 %sz_m1, 1
  %tile_end = add i64 %hdr_end, %sz
  %oob2 = icmp ugt i64 %tile_end, %in_len
  br i1 %oob2, label %err, label %store_nl

store_nl:
  %tptr = getelementptr inbounds i8, ptr %in_buf, i64 %hdr_end
  %op = getelementptr inbounds ptr, ptr %out_ptrs, i32 %i
  %os = getelementptr inbounds i64, ptr %out_sizes, i32 %i
  store ptr %tptr, ptr %op, align 8
  store i64 %sz, ptr %os, align 8
  br label %step_done

last_tile:
  %rem = sub i64 %in_len, %off
  %ltptr = getelementptr inbounds i8, ptr %in_buf, i64 %off
  %lop = getelementptr inbounds ptr, ptr %out_ptrs, i32 %i
  %los = getelementptr inbounds i64, ptr %out_sizes, i32 %i
  store ptr %ltptr, ptr %lop, align 8
  store i64 %rem, ptr %los, align 8
  br label %step_done

step_done:
  %off_next = phi i64 [ %tile_end, %store_nl ], [ %in_len, %last_tile ]
  %in = add i32 %i, 1
  %cont = icmp slt i32 %in, %n_tiles
  br i1 %cont, label %loop, label %ok

ok:
  ret i32 0

err:
  ret i32 -1
}
