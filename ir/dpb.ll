; IronAV2 — Pure LLVM IR AV2 8-Slot Decoded Picture Buffer (DPB) & Order Hint Manager
; Implements AV2's 8-slot reference frame pool, 8-bit refresh_frame_flags bitmask
; updates, wrap-around modular order_hint relative distance, and nearest past/future
; reference selection (LAST / ALTREF) for hierarchical B-frame GOPs.
; 100% pure LLVM 23 IR.

%Av2DpbSlot = type { ptr, i32, i32 } ; { frame_ptr, order_hint, valid }
%Av2Dpb = type { [8 x %Av2DpbSlot], i32 } ; { slots[8], order_hint_bits }

define void @av2_dpb_init(ptr %dpb, i32 %order_hint_bits) {
entry:
  %p_ohb = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 1
  store i32 %order_hint_bits, ptr %p_ohb, align 4
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %in, %loop ]
  %p_ptr = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %i, i32 0
  %p_oh  = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %i, i32 1
  %p_val = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %i, i32 2
  store ptr null, ptr %p_ptr, align 8
  store i32 0, ptr %p_oh, align 4
  store i32 0, ptr %p_val, align 4
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 8
  br i1 %c, label %loop, label %done

done:
  ret void
}

; Update DPB slots according to 8-bit AV2 refresh_frame_flags mask
define void @av2_dpb_refresh(ptr %dpb, i32 %refresh_flags, ptr %frame_ptr, i32 %order_hint) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %in, %next ]
  %sh = lshr i32 %refresh_flags, %i
  %bit = and i32 %sh, 1
  %do_set = icmp ne i32 %bit, 0
  br i1 %do_set, label %set_slot, label %next

set_slot:
  %p_ptr = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %i, i32 0
  %p_oh  = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %i, i32 1
  %p_val = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %i, i32 2
  store ptr %frame_ptr, ptr %p_ptr, align 8
  store i32 %order_hint, ptr %p_oh, align 4
  store i32 1, ptr %p_val, align 4
  br label %next

next:
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 8
  br i1 %c, label %loop, label %done

done:
  ret void
}

define ptr @av2_dpb_get_slot(ptr %dpb, i32 %slot_idx) {
entry:
  %s = and i32 %slot_idx, 7
  %p_ptr = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %s, i32 0
  %fp = load ptr, ptr %p_ptr, align 8
  ret ptr %fp
}

; Exact AV2 wrap-around modular signed distance get_relative_dist(a, b):
;   m = 1 << (order_hint_bits - 1)
;   dist = ((a - b) & (m - 1)) - ((a - b) & m)
define i32 @av2_dpb_get_relative_dist(ptr %dpb, i32 %a, i32 %b) {
entry:
  %p_ohb = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 1
  %ohb = load i32, ptr %p_ohb, align 4
  %has = icmp sgt i32 %ohb, 0
  br i1 %has, label %calc, label %zero

zero:
  ret i32 0

calc:
  %sh = sub i32 %ohb, 1
  %m = shl i32 1, %sh
  %m_m1 = sub i32 %m, 1
  %diff = sub i32 %a, %b
  %lo = and i32 %diff, %m_m1
  %hi = and i32 %diff, %m
  %dist = sub i32 %lo, %hi
  ret i32 %dist
}

; Select nearest past slot (LAST: dist < 0, max dist) and nearest future slot (ALTREF: dist > 0, min dist)
define void @av2_dpb_select_refs(ptr %dpb, i32 %cur_oh, ptr %out_past, ptr %out_future) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %in, %next ]
  %best_p = phi i32 [ -1, %entry ], [ %bp_n, %next ]
  %best_pd = phi i32 [ -2147483648, %entry ], [ %bpd_n, %next ]
  %best_f = phi i32 [ -1, %entry ], [ %bf_n, %next ]
  %best_fd = phi i32 [ 2147483647, %entry ], [ %bfd_n, %next ]

  %p_val = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %i, i32 2
  %valid = load i32, ptr %p_val, align 4
  %is_v = icmp ne i32 %valid, 0
  br i1 %is_v, label %eval, label %skip

skip:
  br label %next

eval:
  %p_oh = getelementptr inbounds %Av2Dpb, ptr %dpb, i32 0, i32 0, i32 %i, i32 1
  %oh = load i32, ptr %p_oh, align 4
  %dist = call i32 @av2_dpb_get_relative_dist(ptr %dpb, i32 %oh, i32 %cur_oh)

  %is_past = icmp slt i32 %dist, 0
  %gt_bp = icmp sgt i32 %dist, %best_pd
  %upd_p = and i1 %is_past, %gt_bp
  %ep = select i1 %upd_p, i32 %i, i32 %best_p
  %epd = select i1 %upd_p, i32 %dist, i32 %best_pd

  %is_fut = icmp sgt i32 %dist, 0
  %lt_bf = icmp slt i32 %dist, %best_fd
  %upd_f = and i1 %is_fut, %lt_bf
  %ef = select i1 %upd_f, i32 %i, i32 %best_f
  %efd = select i1 %upd_f, i32 %dist, i32 %best_fd
  br label %next

next:
  %bp_n = phi i32 [ %best_p, %skip ], [ %ep, %eval ]
  %bpd_n = phi i32 [ %best_pd, %skip ], [ %epd, %eval ]
  %bf_n = phi i32 [ %best_f, %skip ], [ %ef, %eval ]
  %bfd_n = phi i32 [ %best_fd, %skip ], [ %efd, %eval ]
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 8
  br i1 %c, label %loop, label %done

done:
  store i32 %bp_n, ptr %out_past, align 4
  store i32 %bf_n, ptr %out_future, align 4
  ret void
}
