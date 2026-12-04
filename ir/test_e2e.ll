; IronAV2 — Pure LLVM IR End-to-End AV2 Codec Verification Test
; Encodes a 16x16 luma frame (256 bytes raw) into a real AV2 OBU bitstream,
; verifies compression ratio (< 256 bytes), decodes the OBU bitstream back to pixels,
; and verifies high reconstruction fidelity (MSE <= 16 across all 256 pixels).

declare i32 @printf(ptr, ...)
declare i64 @av2_encode_frame_16x16(ptr, i32, ptr, i64)
declare i32 @av2_decode_frame_16x16(ptr, i64, ptr)
declare i64 @av2_encode_inter_frame_16x16(ptr, ptr, i32, ptr, i64)
declare i32 @av2_decode_inter_frame_16x16(ptr, i64, ptr, ptr)
declare i64 @av2_encode_b_frame_16x16(ptr, ptr, ptr, i32, ptr, i64)
declare i32 @av2_decode_b_frame_16x16(ptr, i64, ptr, ptr, ptr)

@.str.pass = private unnamed_addr constant [98 x i8] c"[PASS] test_e2e: AV2 3-frame I-P-B GOP (I=%lld B SSE=%d | P=%lld B SSE=%d | B=%lld B SSE=%d) OK!\0A\00"
@.str.fail = private unnamed_addr constant [53 x i8] c"[FAIL] test_e2e: failed (bytes=%lld, rc=%d, SSE=%d)\0A\00"

define i32 @main() {
entry:
  %src = alloca [256 x i32], align 16
  %rec = alloca [256 x i32], align 16
  %obu = alloca [4096 x i8], align 16

  ; Generate 16x16 smooth diagonal gradient + quadrant step:
  ; src[y*16 + x] = 64 + x*4 + y*6
  br label %init_y

init_y:
  %y = phi i32 [ 0, %entry ], [ %y_next, %init_y_end ]
  br label %init_x

init_x:
  %x = phi i32 [ 0, %init_y ], [ %x_next, %init_x ]
  %y16 = shl i32 %y, 4
  %idx = add i32 %y16, %x
  %x4 = mul i32 %x, 4
  %y6 = mul i32 %y, 6
  %xy = add i32 %x4, %y6
  %px = add i32 %xy, 64
  %p = getelementptr inbounds [256 x i32], ptr %src, i32 0, i32 %idx
  store i32 %px, ptr %p, align 4
  %x_next = add i32 %x, 1
  %xc = icmp slt i32 %x_next, 16
  br i1 %xc, label %init_x, label %init_y_end

init_y_end:
  %y_next = add i32 %y, 1
  %yc = icmp slt i32 %y_next, 16
  br i1 %yc, label %init_y, label %run_codec

run_codec:
  ; Encode at base_q_idx = 64 (standard AV2 medium quality)
  %nbytes = call i64 @av2_encode_frame_16x16(ptr %src, i32 64, ptr %obu, i64 4096)
  %rc = call i32 @av2_decode_frame_16x16(ptr %obu, i64 %nbytes, ptr %rec)

  ; Compute Sum of Squared Errors (SSE) across all 256 pixels
  br label %sse_loop

sse_loop:
  %i = phi i32 [ 0, %run_codec ], [ %i_next, %sse_loop ]
  %sse = phi i32 [ 0, %run_codec ], [ %sse_next, %sse_loop ]
  %ps = getelementptr inbounds [256 x i32], ptr %src, i32 0, i32 %i
  %pr = getelementptr inbounds [256 x i32], ptr %rec, i32 0, i32 %i
  %vs = load i32, ptr %ps, align 4
  %vr = load i32, ptr %pr, align 4
  %d = sub i32 %vs, %vr
  %d2 = mul i32 %d, %d
  %sse_next = add i32 %sse, %d2
  %i_next = add i32 %i, 1
  %sc = icmp slt i32 %i_next, 256
  br i1 %sc, label %sse_loop, label %check

check:
  %ok_rc = icmp eq i32 %rc, 0
  %ok_sz = icmp ult i64 %nbytes, 256
  %ok_sse = icmp sle i32 %sse_next, 4096 ; MSE <= 16.0
  %ok12 = and i1 %ok_rc, %ok_sz
  %ok_all = and i1 %ok12, %ok_sse
  br i1 %ok_all, label %test_pframe, label %fail

test_pframe:
  ; Generate Frame 1 (shifted by (+1, +1) from Frame 0) -> real Inter P-frame motion!
  %src_p = alloca [256 x i32], align 16
  %rec_p = alloca [256 x i32], align 16
  %obu_p = alloca [4096 x i8], align 16
  br label %py_l

py_l:
  %py = phi i32 [ 0, %test_pframe ], [ %py_n, %py_e ]
  br label %px_l

px_l:
  %px_i = phi i32 [ 0, %py_l ], [ %px_n, %px_l ]
  %py16 = shl i32 %py, 4
  %pidx = add i32 %py16, %px_i
  %sx = add i32 %px_i, 1
  %sy = add i32 %py, 1
  %sx_c = icmp sgt i32 %sx, 15
  %sx2 = select i1 %sx_c, i32 15, i32 %sx
  %sy_c = icmp sgt i32 %sy, 15
  %sy2 = select i1 %sy_c, i32 15, i32 %sy
  %sy16 = shl i32 %sy2, 4
  %sidx = add i32 %sy16, %sx2
  %ps0 = getelementptr inbounds [256 x i32], ptr %src, i32 0, i32 %sidx
  %pv = load i32, ptr %ps0, align 4
  %pp1 = getelementptr inbounds [256 x i32], ptr %src_p, i32 0, i32 %pidx
  store i32 %pv, ptr %pp1, align 4
  %px_n = add i32 %px_i, 1
  %pxc = icmp slt i32 %px_n, 16
  br i1 %pxc, label %px_l, label %py_e

py_e:
  %py_n = add i32 %py, 1
  %pyc = icmp slt i32 %py_n, 16
  br i1 %pyc, label %py_l, label %run_p

run_p:
  %pbytes = call i64 @av2_encode_inter_frame_16x16(ptr %src_p, ptr %rec, i32 64, ptr %obu_p, i64 4096)
  %prc = call i32 @av2_decode_inter_frame_16x16(ptr %obu_p, i64 %pbytes, ptr %rec, ptr %rec_p)
  br label %psse_l

psse_l:
  %pi = phi i32 [ 0, %run_p ], [ %pi_n, %psse_l ]
  %psse = phi i32 [ 0, %run_p ], [ %psse_n, %psse_l ]
  %pps = getelementptr inbounds [256 x i32], ptr %src_p, i32 0, i32 %pi
  %ppr = getelementptr inbounds [256 x i32], ptr %rec_p, i32 0, i32 %pi
  %pvs = load i32, ptr %pps, align 4
  %pvr = load i32, ptr %ppr, align 4
  %pd = sub i32 %pvs, %pvr
  %pd2 = mul i32 %pd, %pd
  %psse_n = add i32 %psse, %pd2
  %pi_n = add i32 %pi, 1
  %psc = icmp slt i32 %pi_n, 256
  br i1 %psc, label %psse_l, label %pcheck

pcheck:
  %pok_rc = icmp eq i32 %prc, 0
  %pok_sz = icmp ult i64 %pbytes, %nbytes
  %pok_sse = icmp sle i32 %psse_n, 4096
  %pok12 = and i1 %pok_rc, %pok_sz
  %pok_all = and i1 %pok12, %pok_sse
  br i1 %pok_all, label %test_bframe, label %fail

test_bframe:
  ; Frame B1: temporal midpoint = average(src, src_p), predicted from past I0 (rec) & future P2 (rec_p) with OPFL!
  %src_b = alloca [256 x i32], align 16
  %rec_b = alloca [256 x i32], align 16
  %obu_b = alloca [4096 x i8], align 16
  br label %bi_l
bi_l:
  %bi = phi i32 [ 0, %test_bframe ], [ %bi_n, %bi_l ]
  %p0 = getelementptr inbounds [256 x i32], ptr %src, i32 0, i32 %bi
  %p2 = getelementptr inbounds [256 x i32], ptr %src_p, i32 0, i32 %bi
  %v0 = load i32, ptr %p0, align 4
  %v2 = load i32, ptr %p2, align 4
  %b_sum = add i32 %v0, %v2
  %b_mid = lshr i32 %b_sum, 1
  %pb = getelementptr inbounds [256 x i32], ptr %src_b, i32 0, i32 %bi
  store i32 %b_mid, ptr %pb, align 4
  %bi_n = add i32 %bi, 1
  %bc = icmp slt i32 %bi_n, 256
  br i1 %bc, label %bi_l, label %run_b

run_b:
  %bbytes = call i64 @av2_encode_b_frame_16x16(ptr %src_b, ptr %rec, ptr %rec_p, i32 64, ptr %obu_b, i64 4096)
  %brc = call i32 @av2_decode_b_frame_16x16(ptr %obu_b, i64 %bbytes, ptr %rec, ptr %rec_p, ptr %rec_b)
  br label %bsse_l

bsse_l:
  %bk = phi i32 [ 0, %run_b ], [ %bk_n, %bsse_l ]
  %bsse = phi i32 [ 0, %run_b ], [ %bsse_n, %bsse_l ]
  %bps = getelementptr inbounds [256 x i32], ptr %src_b, i32 0, i32 %bk
  %bpr = getelementptr inbounds [256 x i32], ptr %rec_b, i32 0, i32 %bk
  %bvs = load i32, ptr %bps, align 4
  %bvr = load i32, ptr %bpr, align 4
  %bd = sub i32 %bvs, %bvr
  %bd2 = mul i32 %bd, %bd
  %bsse_n = add i32 %bsse, %bd2
  %bk_n = add i32 %bk, 1
  %bsc = icmp slt i32 %bk_n, 256
  br i1 %bsc, label %bsse_l, label %bcheck

bcheck:
  %bok1 = icmp eq i32 %brc, 0
  %bok2 = icmp ult i64 %bbytes, %nbytes
  %bok3 = icmp sle i32 %bsse_n, 4096
  %bok12 = and i1 %bok1, %bok2
  %bok = and i1 %bok12, %bok3
  br i1 %bok, label %pass, label %fail

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @.str.pass, i64 %nbytes, i32 %sse_next, i64 %pbytes, i32 %psse_n, i64 %bbytes, i32 %bsse_n)
  ret i32 0

fail:
  %_f = call i32 (ptr, ...) @printf(ptr @.str.fail, i64 %nbytes, i32 %rc, i32 %sse_next)
  ret i32 1
}
