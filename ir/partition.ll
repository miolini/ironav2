; IronAV2 — Pure LLVM IR AV2 Recursive Superblock Partition Tree
; Implements AV2 superblock partitioning (up to 256x256 down to 4x4):
;   0 = PARTITION_NONE   (W x H)
;   1 = PARTITION_HORZ   (W x H/2, W x H/2)
;   2 = PARTITION_VERT   (W/2 x H, W/2 x H)
;   3 = PARTITION_SPLIT  (4x recursive W/2 x H/2)
;   4 = PARTITION_HORZ_3 (AV2 3-way: W x H/4, W x H/2, W x H/4)
;   5 = PARTITION_VERT_3 (AV2 3-way: W/4 x H, W/2 x H, W/4 x H)
; 100% pure LLVM 23 IR.

%Av2BlockRect = type { i32, i32, i32, i32 } ; { x, y, w, h }

declare void @av2_ec_encode_symbol(ptr, i32, ptr, i32, i32)
declare i32 @av2_ec_decode_symbol(ptr, ptr, i32, i32)

define internal void @emit_rect(ptr %rects, ptr %cnt_ptr, i32 %x, i32 %y, i32 %w, i32 %h) {
entry:
  %idx = load i32, ptr %cnt_ptr, align 4
  %p0 = getelementptr inbounds %Av2BlockRect, ptr %rects, i32 %idx, i32 0
  %p1 = getelementptr inbounds %Av2BlockRect, ptr %rects, i32 %idx, i32 1
  %p2 = getelementptr inbounds %Av2BlockRect, ptr %rects, i32 %idx, i32 2
  %p3 = getelementptr inbounds %Av2BlockRect, ptr %rects, i32 %idx, i32 3
  store i32 %x, ptr %p0, align 4
  store i32 %y, ptr %p1, align 4
  store i32 %w, ptr %p2, align 4
  store i32 %h, ptr %p3, align 4
  %next = add i32 %idx, 1
  store i32 %next, ptr %cnt_ptr, align 4
  ret void
}

; Encode a recursive AV2 partition tree using a caller-supplied mode script array
; (modes[*mode_idx] gives the partition mode at each internal node).
define void @av2_partition_encode_tree(
    ptr %enc, ptr %part_cdf,
    i32 %x, i32 %y, i32 %sz,
    ptr %modes, ptr %mode_idx,
    ptr %out_rects, ptr %out_cnt) {
entry:
  %is_leaf = icmp sle i32 %sz, 4
  br i1 %is_leaf, label %emit_leaf, label %read_mode

emit_leaf:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %sz)
  ret void

read_mode:
  %mi = load i32, ptr %mode_idx, align 4
  %pm = getelementptr inbounds i32, ptr %modes, i32 %mi
  %mode = load i32, ptr %pm, align 4
  %mi_next = add i32 %mi, 1
  store i32 %mi_next, ptr %mode_idx, align 4

  call void @av2_ec_encode_symbol(ptr %enc, i32 %mode, ptr %part_cdf, i32 8, i32 1)
  %half = lshr i32 %sz, 1
  %qtr = lshr i32 %sz, 2

  switch i32 %mode, label %case_none [
    i32 0, label %case_none
    i32 1, label %case_horz
    i32 2, label %case_vert
    i32 3, label %case_split
    i32 4, label %case_horz3
    i32 5, label %case_vert3
    i32 6, label %case_horz4
    i32 7, label %case_vert4
  ]

case_none:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %sz)
  ret void

case_horz:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %half)
  %yh = add i32 %y, %half
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %yh, i32 %sz, i32 %half)
  ret void

case_vert:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %half, i32 %sz)
  %xh = add i32 %x, %half
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %xh, i32 %y, i32 %half, i32 %sz)
  ret void

case_split:
  %xs = add i32 %x, %half
  %ys = add i32 %y, %half
  call void @av2_partition_encode_tree(ptr %enc, ptr %part_cdf, i32 %x,  i32 %y,  i32 %half, ptr %modes, ptr %mode_idx, ptr %out_rects, ptr %out_cnt)
  call void @av2_partition_encode_tree(ptr %enc, ptr %part_cdf, i32 %xs, i32 %y,  i32 %half, ptr %modes, ptr %mode_idx, ptr %out_rects, ptr %out_cnt)
  call void @av2_partition_encode_tree(ptr %enc, ptr %part_cdf, i32 %x,  i32 %ys, i32 %half, ptr %modes, ptr %mode_idx, ptr %out_rects, ptr %out_cnt)
  call void @av2_partition_encode_tree(ptr %enc, ptr %part_cdf, i32 %xs, i32 %ys, i32 %half, ptr %modes, ptr %mode_idx, ptr %out_rects, ptr %out_cnt)
  ret void

case_horz3:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %qtr)
  %y1 = add i32 %y, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y1, i32 %sz, i32 %half)
  %y2 = add i32 %y1, %half
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y2, i32 %sz, i32 %qtr)
  ret void

case_vert3:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %qtr, i32 %sz)
  %x1 = add i32 %x, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x1, i32 %y, i32 %half, i32 %sz)
  %x2 = add i32 %x1, %half
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x2, i32 %y, i32 %qtr, i32 %sz)
  ret void

case_horz4:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %qtr)
  %hy1 = add i32 %y, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %hy1, i32 %sz, i32 %qtr)
  %hy2 = add i32 %hy1, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %hy2, i32 %sz, i32 %qtr)
  %hy3 = add i32 %hy2, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %hy3, i32 %sz, i32 %qtr)
  ret void

case_vert4:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %qtr, i32 %sz)
  %vx1 = add i32 %x, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %vx1, i32 %y, i32 %qtr, i32 %sz)
  %vx2 = add i32 %vx1, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %vx2, i32 %y, i32 %qtr, i32 %sz)
  %vx3 = add i32 %vx2, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %vx3, i32 %y, i32 %qtr, i32 %sz)
  ret void
}

; Decode a recursive AV2 partition tree from arithmetic bitstream
define void @av2_partition_decode_tree(
    ptr %dec, ptr %part_cdf,
    i32 %x, i32 %y, i32 %sz,
    ptr %out_rects, ptr %out_cnt) {
entry:
  %is_leaf = icmp sle i32 %sz, 4
  br i1 %is_leaf, label %emit_leaf, label %dec_mode

emit_leaf:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %sz)
  ret void

dec_mode:
  %mode = call i32 @av2_ec_decode_symbol(ptr %dec, ptr %part_cdf, i32 8, i32 1)
  %half = lshr i32 %sz, 1
  %qtr = lshr i32 %sz, 2

  switch i32 %mode, label %case_none [
    i32 0, label %case_none
    i32 1, label %case_horz
    i32 2, label %case_vert
    i32 3, label %case_split
    i32 4, label %case_horz3
    i32 5, label %case_vert3
    i32 6, label %case_horz4
    i32 7, label %case_vert4
  ]

case_none:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %sz)
  ret void

case_horz:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %half)
  %yh = add i32 %y, %half
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %yh, i32 %sz, i32 %half)
  ret void

case_vert:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %half, i32 %sz)
  %xh = add i32 %x, %half
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %xh, i32 %y, i32 %half, i32 %sz)
  ret void

case_split:
  %xs = add i32 %x, %half
  %ys = add i32 %y, %half
  call void @av2_partition_decode_tree(ptr %dec, ptr %part_cdf, i32 %x,  i32 %y,  i32 %half, ptr %out_rects, ptr %out_cnt)
  call void @av2_partition_decode_tree(ptr %dec, ptr %part_cdf, i32 %xs, i32 %y,  i32 %half, ptr %out_rects, ptr %out_cnt)
  call void @av2_partition_decode_tree(ptr %dec, ptr %part_cdf, i32 %x,  i32 %ys, i32 %half, ptr %out_rects, ptr %out_cnt)
  call void @av2_partition_decode_tree(ptr %dec, ptr %part_cdf, i32 %xs, i32 %ys, i32 %half, ptr %out_rects, ptr %out_cnt)
  ret void

case_horz3:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %qtr)
  %y1 = add i32 %y, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y1, i32 %sz, i32 %half)
  %y2 = add i32 %y1, %half
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y2, i32 %sz, i32 %qtr)
  ret void

case_vert3:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %qtr, i32 %sz)
  %x1 = add i32 %x, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x1, i32 %y, i32 %half, i32 %sz)
  %x2 = add i32 %x1, %half
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x2, i32 %y, i32 %qtr, i32 %sz)
  ret void

case_horz4:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %sz, i32 %qtr)
  %hy1 = add i32 %y, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %hy1, i32 %sz, i32 %qtr)
  %hy2 = add i32 %hy1, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %hy2, i32 %sz, i32 %qtr)
  %hy3 = add i32 %hy2, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %hy3, i32 %sz, i32 %qtr)
  ret void

case_vert4:
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %x, i32 %y, i32 %qtr, i32 %sz)
  %vx1 = add i32 %x, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %vx1, i32 %y, i32 %qtr, i32 %sz)
  %vx2 = add i32 %vx1, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %vx2, i32 %y, i32 %qtr, i32 %sz)
  %vx3 = add i32 %vx2, %qtr
  call void @emit_rect(ptr %out_rects, ptr %out_cnt, i32 %vx3, i32 %y, i32 %qtr, i32 %sz)
  ret void
}
