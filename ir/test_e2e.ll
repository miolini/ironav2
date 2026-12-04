; IronAV2 — Pure LLVM IR End-to-End AV2 Codec Verification Test
; Encodes a 16x16 luma frame (256 bytes raw) into a real AV2 OBU bitstream,
; verifies compression ratio (< 256 bytes), decodes the OBU bitstream back to pixels,
; and verifies high reconstruction fidelity (MSE <= 16 across all 256 pixels).

declare i32 @printf(ptr, ...)
declare i64 @av2_encode_frame_16x16(ptr, i32, ptr, i64)
declare i32 @av2_decode_frame_16x16(ptr, i64, ptr)

@.str.pass = private unnamed_addr constant [77 x i8] c"[PASS] test_e2e: AV2 16x16 encode->OBU->decode OK! (%lld bytes, SSE=%d/256)\0A\00"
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
  br i1 %ok_all, label %pass, label %fail

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @.str.pass, i64 %nbytes, i32 %sse_next)
  ret i32 0

fail:
  %_f = call i32 (ptr, ...) @printf(ptr @.str.fail, i64 %nbytes, i32 %rc, i32 %sse_next)
  ret i32 1
}
