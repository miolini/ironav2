; IronAV2 — Pure LLVM IR AV2 Dynamic Reference List (DRL) & Temporal MFMV Projection
; Implements AV2 spatial MV deduplication, temporal Motion Field MV (MFMV) scaling
; by order_hint relative distance ratio, and 4-entry DRL candidate list construction.
; 100% pure LLVM 23 IR.

%Av2Mv = type { i16, i16 } ; { row_q3, col_q3 } (1/8-pel precision)

; Project a reference MV component by temporal distance ratio (cur_dist / ref_dist)
; Clamped to AV2 1/8-pel MV range [-4096, 4095]
define i32 @av2_mv_project_temporal(i32 %mv_val, i32 %cur_dist, i32 %ref_dist) {
entry:
  %zero_ref = icmp eq i32 %ref_dist, 0
  br i1 %zero_ref, label %ret_zero, label %calc

ret_zero:
  ret i32 0

calc:
  %num = mul i32 %mv_val, %cur_dist
  %q = sdiv i32 %num, %ref_dist
  %lt = icmp slt i32 %q, -4096
  %a = select i1 %lt, i32 -4096, i32 %q
  %gt = icmp sgt i32 %a, 4095
  %b = select i1 %gt, i32 4095, i32 %a
  ret i32 %b
}

; Add unique (row, col) candidate to 4-entry DRL if not already present
define void @av2_drl_add_candidate(ptr %drl, ptr %cnt_ptr, i16 %row, i16 %col) {
entry:
  %cnt = load i32, ptr %cnt_ptr, align 4
  %full = icmp sge i32 %cnt, 4
  br i1 %full, label %done, label %check_empty

check_empty:
  %empty = icmp eq i32 %cnt, 0
  br i1 %empty, label %insert, label %dedup_loop

dedup_loop:
  %i = phi i32 [ 0, %check_empty ], [ %in, %dedup_next ]
  %pr = getelementptr inbounds %Av2Mv, ptr %drl, i32 %i, i32 0
  %pc = getelementptr inbounds %Av2Mv, ptr %drl, i32 %i, i32 1
  %er = load i16, ptr %pr, align 2
  %ec = load i16, ptr %pc, align 2
  %eq_r = icmp eq i16 %er, %row
  %eq_c = icmp eq i16 %ec, %col
  %dup = and i1 %eq_r, %eq_c
  br i1 %dup, label %done, label %dedup_next

dedup_next:
  %in = add i32 %i, 1
  %cont = icmp slt i32 %in, %cnt
  br i1 %cont, label %dedup_loop, label %insert

insert:
  %ir = getelementptr inbounds %Av2Mv, ptr %drl, i32 %cnt, i32 0
  %ic = getelementptr inbounds %Av2Mv, ptr %drl, i32 %cnt, i32 1
  store i16 %row, ptr %ir, align 2
  store i16 %col, ptr %ic, align 2
  %ncnt = add i32 %cnt, 1
  store i32 %ncnt, ptr %cnt_ptr, align 4
  br label %done

done:
  ret void
}

; Build 4-entry AV2 Dynamic Reference List from spatial neighbors + projected MFMV + ZeroMV
define i32 @av2_drl_build(
    ptr %spatial_mvs, i32 %n_spatial,
    i16 %tmv_r, i16 %tmv_c, i32 %cur_dist, i32 %ref_dist,
    ptr %out_drl) {
entry:
  %cnt = alloca i32, align 4
  store i32 0, ptr %cnt, align 4
  %has_sp = icmp sgt i32 %n_spatial, 0
  br i1 %has_sp, label %sp_loop, label %add_tmv

sp_loop:
  %i = phi i32 [ 0, %entry ], [ %in, %sp_loop ]
  %pr = getelementptr inbounds %Av2Mv, ptr %spatial_mvs, i32 %i, i32 0
  %pc = getelementptr inbounds %Av2Mv, ptr %spatial_mvs, i32 %i, i32 1
  %r = load i16, ptr %pr, align 2
  %c = load i16, ptr %pc, align 2
  call void @av2_drl_add_candidate(ptr %out_drl, ptr %cnt, i16 %r, i16 %c)
  %in = add i32 %i, 1
  %sc = icmp slt i32 %in, %n_spatial
  br i1 %sc, label %sp_loop, label %add_tmv

add_tmv:
  %tr32 = sext i16 %tmv_r to i32
  %tc32 = sext i16 %tmv_c to i32
  %pr32 = call i32 @av2_mv_project_temporal(i32 %tr32, i32 %cur_dist, i32 %ref_dist)
  %pc32 = call i32 @av2_mv_project_temporal(i32 %tc32, i32 %cur_dist, i32 %ref_dist)
  %pr16 = trunc i32 %pr32 to i16
  %pc16 = trunc i32 %pc32 to i16
  call void @av2_drl_add_candidate(ptr %out_drl, ptr %cnt, i16 %pr16, i16 %pc16)

  ; Always ensure Zero MV (0, 0) fallback
  call void @av2_drl_add_candidate(ptr %out_drl, ptr %cnt, i16 0, i16 0)
  %final_cnt = load i32, ptr %cnt, align 4
  ret i32 %final_cnt
}

; AV2 Sub-Block 2x2 Temporal MFMV Projection (4 sub-blocks)
define void @av2_mv_subblock_mfmv_4x4(
    ptr %col_mvs, i32 %cur_dist, i32 %ref_dist, ptr %out_mvs) {
entry:
  br label %sb_loop

sb_loop:
  %i = phi i32 [ 0, %entry ], [ %in, %sb_loop ]
  %pr = getelementptr inbounds %Av2Mv, ptr %col_mvs, i32 %i, i32 0
  %pc = getelementptr inbounds %Av2Mv, ptr %col_mvs, i32 %i, i32 1
  %r16 = load i16, ptr %pr, align 2
  %c16 = load i16, ptr %pc, align 2
  %r32 = sext i16 %r16 to i32
  %c32 = sext i16 %c16 to i32
  %pr32 = call i32 @av2_mv_project_temporal(i32 %r32, i32 %cur_dist, i32 %ref_dist)
  %pc32 = call i32 @av2_mv_project_temporal(i32 %c32, i32 %cur_dist, i32 %ref_dist)
  %or16 = trunc i32 %pr32 to i16
  %oc16 = trunc i32 %pc32 to i16
  %opr = getelementptr inbounds %Av2Mv, ptr %out_mvs, i32 %i, i32 0
  %opc = getelementptr inbounds %Av2Mv, ptr %out_mvs, i32 %i, i32 1
  store i16 %or16, ptr %opr, align 2
  store i16 %oc16, ptr %opc, align 2
  %in = add i32 %i, 1
  %cont = icmp slt i32 %in, 4
  br i1 %cont, label %sb_loop, label %done

done:
  ret void
}
