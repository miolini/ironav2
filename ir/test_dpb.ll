; IronAV2 — Pure LLVM IR Unit Test for AV2 8-Slot DPB & Order Hint Manager
; Verifies refresh_frame_flags, modular wrap-around order_hint distance, and
; nearest past/future reference selection (LAST / ALTREF) for B-frames.

%Av2DpbSlot = type { ptr, i32, i32 }
%Av2Dpb = type { [8 x %Av2DpbSlot], i32 }

declare i32 @puts(ptr)
declare void @av2_dpb_init(ptr, i32)
declare void @av2_dpb_refresh(ptr, i32, ptr, i32)
declare ptr @av2_dpb_get_slot(ptr, i32)
declare i32 @av2_dpb_get_relative_dist(ptr, i32, i32)
declare void @av2_dpb_select_refs(ptr, i32, ptr, ptr)

@.str.pass = private unnamed_addr constant [69 x i8] c"[PASS] test_dpb: AV2 8-slot DPB, refresh_flags & order_hint refs OK!\00"
@.str.fail = private unnamed_addr constant [37 x i8] c"[FAIL] test_dpb: DPB check mismatch!\00"

define i32 @main() {
entry:
  %dpb = alloca %Av2Dpb, align 8
  %f0 = alloca [16 x i8], align 16
  %f4 = alloca [16 x i8], align 16
  %f8 = alloca [16 x i8], align 16
  %past = alloca i32, align 4
  %fut = alloca i32, align 4

  ; 8-bit order_hint (wrap at 256 -> half = 128)
  call void @av2_dpb_init(ptr %dpb, i32 8)

  ; Keyframe OH=0 refreshes all 8 slots (0xFF)
  call void @av2_dpb_refresh(ptr %dpb, i32 255, ptr %f0, i32 0)
  ; Future ALTREF OH=8 refreshes slot 4 (mask = 1<<4 = 16)
  call void @av2_dpb_refresh(ptr %dpb, i32 16, ptr %f8, i32 8)
  ; Mid B-frame OH=4 refreshes slot 2 (mask = 1<<2 = 4)
  call void @av2_dpb_refresh(ptr %dpb, i32 4, ptr %f4, i32 4)

  ; 1. Verify slot pointers
  %p2 = call ptr @av2_dpb_get_slot(ptr %dpb, i32 2)
  %p4 = call ptr @av2_dpb_get_slot(ptr %dpb, i32 4)
  %ok1a = icmp eq ptr %p2, %f4
  %ok1b = icmp eq ptr %p4, %f8
  %ok1 = and i1 %ok1a, %ok1b
  br i1 %ok1, label %t_wrap, label %fail

t_wrap:
  ; 2. Verify 8-bit wrap-around distance: dist(2, 254) = +4; dist(254, 2) = -4
  %d1 = call i32 @av2_dpb_get_relative_dist(ptr %dpb, i32 2, i32 254)
  %d2 = call i32 @av2_dpb_get_relative_dist(ptr %dpb, i32 254, i32 2)
  %ok2a = icmp eq i32 %d1, 4
  %ok2b = icmp eq i32 %d2, -4
  %ok2 = and i1 %ok2a, %ok2b
  br i1 %ok2, label %t_sel, label %fail

t_sel:
  ; 3. For B-frame at OH=6, nearest past should be slot 2 (OH=4, dist=-2)
  ;    and nearest future should be slot 4 (OH=8, dist=+2)
  call void @av2_dpb_select_refs(ptr %dpb, i32 6, ptr %past, ptr %fut)
  %sp = load i32, ptr %past, align 4
  %sf = load i32, ptr %fut, align 4
  %ok3a = icmp eq i32 %sp, 2
  %ok3b = icmp eq i32 %sf, 4
  %ok3 = and i1 %ok3a, %ok3b
  br i1 %ok3, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
