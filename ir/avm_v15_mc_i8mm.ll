; ============================================================================
; IronAV2 — Pure LLVM 23 IR ARMv8.6-A I8MM (usmmla) Horizontal MC Kernels
; ============================================================================
; 100% pure LLVM 23 IR using @llvm.aarch64.neon.usmmla.v4i32.v16i8.
; Computes 4 full output pixels in ONE usmmla.4s instruction:
;   - 6-tap (f0 == 0 && f7 == 0): 2 tbl.16b + 2 usmmla.4s per 8 pixels.
;   - 8-tap (general 8-tap):      2 tbl.16b + 2 usmmla.4s + 1 tbl.8b + uxtl
;                                 + 2 smlal.4s per 8 pixels (zero extra loads!).
; Linked on aarch64 hosts; non-aarch64 / WASM targets link avm_v15_mc_i8mm_stub.ll.
; ============================================================================

declare <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32>, <16 x i8>, <16 x i8>)
declare <8 x i16> @llvm.smax.v8i16(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.smin.v8i16(<8 x i16>, <8 x i16>)

; 2D Horizontal 6-tap & 8-tap MC (bw >= 8):
; Writes (sum(p[0..7]*f[0..7]) + 16388) >> 3 as i16 into im_buf.
; Returns 1 if handled, 0 if caller should fall back (bw < 8).
define i32 @avm_mc_2d_h_6tap_i8mm(ptr %src_m3, i32 %src_stride, ptr %im_buf, i32 %bw, i32 %im_h, ptr %xf) {
entry:
  %ge8 = icmp sge i32 %bw, 8
  br i1 %ge8, label %chk_taps, label %fallback

fallback:
  ret i32 0

chk_taps:
  %f0 = load i16, ptr %xf, align 2
  %xf7_p = getelementptr inbounds i16, ptr %xf, i64 7
  %f7 = load i16, ptr %xf7_p, align 2
  %z07 = or i16 %f0, %f7
  %is6 = icmp eq i16 %z07, 0
  %f8_16 = load <8 x i16>, ptr %xf, align 2
  %f8_8 = trunc <8 x i16> %f8_16 to <8 x i8>
  %ss64 = sext i32 %src_stride to i64
  %bw64 = zext i32 %bw to i64
  %ge16 = icmp sge i32 %bw, 16
  br i1 %is6, label %go6, label %go8

; ===================== 6-TAP PATH (f0 == 0 && f7 == 0) =====================
go6:
  ; Build 2x8 signed filter matrix B:
  ;   row 0: [f1, f2, f3, f4, f5, f6,  0,  0]
  ;   row 1: [ 0, f1, f2, f3, f4, f5, f6,  0]
  %b6 = shufflevector <8 x i8> %f8_8, <8 x i8> zeroinitializer, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 8, i32 8, i32 8, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 8>
  br i1 %ge16, label %row16_6, label %row8_6

row16_6:
  %ss2_6 = shl i64 %ss64, 1
  %bw2_6 = shl i64 %bw64, 1
  %im_h_m1_6 = sub i32 %im_h, 1
  br label %r16_6_2
r16_6_2:
  %y16_6 = phi i32 [ 0, %row16_6 ], [ %y16_6_n, %r16_6_2n ]
  %sp16_6 = phi ptr [ %src_m3, %row16_6 ], [ %sp16_6_n, %r16_6_2n ]
  %ip16_6 = phi ptr [ %im_buf, %row16_6 ], [ %ip16_6_n, %r16_6_2n ]
  %yd16_6 = icmp sge i32 %y16_6, %im_h_m1_6
  br i1 %yd16_6, label %r16_6_tail, label %r16_6_2p
r16_6_2p:
  %sp16_6_r1 = getelementptr inbounds i8, ptr %sp16_6, i64 %ss64
  %ip16_6_r1 = getelementptr inbounds i16, ptr %ip16_6, i64 %bw64
  br label %c16_6_2
c16_6_2:
  %x16_6 = phi i32 [ 0, %r16_6_2p ], [ %x16_6_n, %c16_6_2b ]
  %xd16_6 = icmp sge i32 %x16_6, %bw
  br i1 %xd16_6, label %r16_6_2n, label %c16_6_2b
c16_6_2b:
  %x16_6_64 = zext i32 %x16_6 to i64
  %s0_6 = getelementptr inbounds i8, ptr %sp16_6, i64 %x16_6_64
  %s8_6 = getelementptr inbounds i8, ptr %s0_6, i64 8
  %raw0_6 = load volatile <16 x i8>, ptr %s0_6, align 1
  %raw1_6 = load volatile <16 x i8>, ptr %s8_6, align 1
  %s0b_6 = getelementptr inbounds i8, ptr %sp16_6_r1, i64 %x16_6_64
  %s8b_6 = getelementptr inbounds i8, ptr %s0b_6, i64 8
  %raw0b_6 = load volatile <16 x i8>, ptr %s0b_6, align 1
  %raw1b_6 = load volatile <16 x i8>, ptr %s8b_6, align 1
  %a0_6 = shufflevector <16 x i8> %raw0_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a1_6 = shufflevector <16 x i8> %raw0_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %a2_6 = shufflevector <16 x i8> %raw1_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a3_6 = shufflevector <16 x i8> %raw1_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %m0_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a0_6, <16 x i8> %b6)
  %m1_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a1_6, <16 x i8> %b6)
  %m2_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a2_6, <16 x i8> %b6)
  %m3_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a3_6, <16 x i8> %b6)
  %sh0_6 = ashr <4 x i32> %m0_6, <i32 3, i32 3, i32 3, i32 3>
  %sh1_6 = ashr <4 x i32> %m1_6, <i32 3, i32 3, i32 3, i32 3>
  %sh2_6 = ashr <4 x i32> %m2_6, <i32 3, i32 3, i32 3, i32 3>
  %sh3_6 = ashr <4 x i32> %m3_6, <i32 3, i32 3, i32 3, i32 3>
  %o0_6 = trunc <4 x i32> %sh0_6 to <4 x i16>
  %o1_6 = trunc <4 x i32> %sh1_6 to <4 x i16>
  %o2_6 = trunc <4 x i32> %sh2_6 to <4 x i16>
  %o3_6 = trunc <4 x i32> %sh3_6 to <4 x i16>
  %out0_6 = shufflevector <4 x i16> %o0_6, <4 x i16> %o1_6, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %out1_6 = shufflevector <4 x i16> %o2_6, <4 x i16> %o3_6, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i0_6 = getelementptr inbounds i16, ptr %ip16_6, i64 %x16_6_64
  %i8_6 = getelementptr inbounds i16, ptr %i0_6, i64 8
  store <8 x i16> %out0_6, ptr %i0_6, align 2
  store <8 x i16> %out1_6, ptr %i8_6, align 2
  %a0b_6 = shufflevector <16 x i8> %raw0b_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a1b_6 = shufflevector <16 x i8> %raw0b_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %a2b_6 = shufflevector <16 x i8> %raw1b_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a3b_6 = shufflevector <16 x i8> %raw1b_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %m0b_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a0b_6, <16 x i8> %b6)
  %m1b_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a1b_6, <16 x i8> %b6)
  %m2b_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a2b_6, <16 x i8> %b6)
  %m3b_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a3b_6, <16 x i8> %b6)
  %sh0b_6 = ashr <4 x i32> %m0b_6, <i32 3, i32 3, i32 3, i32 3>
  %sh1b_6 = ashr <4 x i32> %m1b_6, <i32 3, i32 3, i32 3, i32 3>
  %sh2b_6 = ashr <4 x i32> %m2b_6, <i32 3, i32 3, i32 3, i32 3>
  %sh3b_6 = ashr <4 x i32> %m3b_6, <i32 3, i32 3, i32 3, i32 3>
  %o0b_6 = trunc <4 x i32> %sh0b_6 to <4 x i16>
  %o1b_6 = trunc <4 x i32> %sh1b_6 to <4 x i16>
  %o2b_6 = trunc <4 x i32> %sh2b_6 to <4 x i16>
  %o3b_6 = trunc <4 x i32> %sh3b_6 to <4 x i16>
  %out0b_6 = shufflevector <4 x i16> %o0b_6, <4 x i16> %o1b_6, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %out1b_6 = shufflevector <4 x i16> %o2b_6, <4 x i16> %o3b_6, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i0b_6 = getelementptr inbounds i16, ptr %ip16_6_r1, i64 %x16_6_64
  %i8b_6 = getelementptr inbounds i16, ptr %i0b_6, i64 8
  store <8 x i16> %out0b_6, ptr %i0b_6, align 2
  store <8 x i16> %out1b_6, ptr %i8b_6, align 2
  %x16_6_n = add nuw nsw i32 %x16_6, 16
  br label %c16_6_2
r16_6_2n:
  %sp16_6_n = getelementptr inbounds i8, ptr %sp16_6, i64 %ss2_6
  %ip16_6_n = getelementptr inbounds i16, ptr %ip16_6, i64 %bw2_6
  %y16_6_n = add nuw nsw i32 %y16_6, 2
  br label %r16_6_2
r16_6_tail:
  %ytd_6 = icmp sge i32 %y16_6, %im_h
  br i1 %ytd_6, label %done, label %c16_6_t
c16_6_t:
  %xt_6 = phi i32 [ 0, %r16_6_tail ], [ %xt_6_n, %c16_6_tb ]
  %xtd_6 = icmp sge i32 %xt_6, %bw
  br i1 %xtd_6, label %done, label %c16_6_tb
c16_6_tb:
  %xt_6_64 = zext i32 %xt_6 to i64
  %st0_6 = getelementptr inbounds i8, ptr %sp16_6, i64 %xt_6_64
  %st8_6 = getelementptr inbounds i8, ptr %st0_6, i64 8
  %traw0_6 = load volatile <16 x i8>, ptr %st0_6, align 1
  %traw1_6 = load volatile <16 x i8>, ptr %st8_6, align 1
  %ta0_6 = shufflevector <16 x i8> %traw0_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %ta1_6 = shufflevector <16 x i8> %traw0_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %ta2_6 = shufflevector <16 x i8> %traw1_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %ta3_6 = shufflevector <16 x i8> %traw1_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %tm0_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta0_6, <16 x i8> %b6)
  %tm1_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta1_6, <16 x i8> %b6)
  %tm2_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta2_6, <16 x i8> %b6)
  %tm3_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta3_6, <16 x i8> %b6)
  %tsh0_6 = ashr <4 x i32> %tm0_6, <i32 3, i32 3, i32 3, i32 3>
  %tsh1_6 = ashr <4 x i32> %tm1_6, <i32 3, i32 3, i32 3, i32 3>
  %tsh2_6 = ashr <4 x i32> %tm2_6, <i32 3, i32 3, i32 3, i32 3>
  %tsh3_6 = ashr <4 x i32> %tm3_6, <i32 3, i32 3, i32 3, i32 3>
  %to0_6 = trunc <4 x i32> %tsh0_6 to <4 x i16>
  %to1_6 = trunc <4 x i32> %tsh1_6 to <4 x i16>
  %to2_6 = trunc <4 x i32> %tsh2_6 to <4 x i16>
  %to3_6 = trunc <4 x i32> %tsh3_6 to <4 x i16>
  %tout0_6 = shufflevector <4 x i16> %to0_6, <4 x i16> %to1_6, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %tout1_6 = shufflevector <4 x i16> %to2_6, <4 x i16> %to3_6, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %it0_6 = getelementptr inbounds i16, ptr %ip16_6, i64 %xt_6_64
  %it8_6 = getelementptr inbounds i16, ptr %it0_6, i64 8
  store <8 x i16> %tout0_6, ptr %it0_6, align 2
  store <8 x i16> %tout1_6, ptr %it8_6, align 2
  %xt_6_n = add nuw nsw i32 %xt_6, 16
  br label %c16_6_t

row8_6:
  %ss2_86 = shl i64 %ss64, 1
  %bw2_86 = shl i64 %bw64, 1
  %im_h_m1_86 = sub i32 %im_h, 1
  br label %r8_6_2
r8_6_2:
  %y8_6 = phi i32 [ 0, %row8_6 ], [ %y8_6_n, %r8_6_2b ]
  %sp8_6 = phi ptr [ %src_m3, %row8_6 ], [ %sp8_6_n, %r8_6_2b ]
  %ip8_6 = phi ptr [ %im_buf, %row8_6 ], [ %ip8_6_n, %r8_6_2b ]
  %yd8_6 = icmp sge i32 %y8_6, %im_h_m1_86
  br i1 %yd8_6, label %r8_6_tail, label %r8_6_2b
r8_6_2b:
  %sp8_6_r1 = getelementptr inbounds i8, ptr %sp8_6, i64 %ss64
  %ip8_6_r1 = getelementptr inbounds i16, ptr %ip8_6, i64 %bw64
  %r8_6a = load volatile <16 x i8>, ptr %sp8_6, align 1
  %r8_6b = load volatile <16 x i8>, ptr %sp8_6_r1, align 1
  %q0_6a = shufflevector <16 x i8> %r8_6a, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %q1_6a = shufflevector <16 x i8> %r8_6a, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %qm0_6a = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q0_6a, <16 x i8> %b6)
  %qm1_6a = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q1_6a, <16 x i8> %b6)
  %qsh0_6a = ashr <4 x i32> %qm0_6a, <i32 3, i32 3, i32 3, i32 3>
  %qsh1_6a = ashr <4 x i32> %qm1_6a, <i32 3, i32 3, i32 3, i32 3>
  %qo0_6a = trunc <4 x i32> %qsh0_6a to <4 x i16>
  %qo1_6a = trunc <4 x i32> %qsh1_6a to <4 x i16>
  %qout_6a = shufflevector <4 x i16> %qo0_6a, <4 x i16> %qo1_6a, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %qout_6a, ptr %ip8_6, align 2
  %q0_6b = shufflevector <16 x i8> %r8_6b, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %q1_6b = shufflevector <16 x i8> %r8_6b, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %qm0_6b = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q0_6b, <16 x i8> %b6)
  %qm1_6b = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q1_6b, <16 x i8> %b6)
  %qsh0_6b = ashr <4 x i32> %qm0_6b, <i32 3, i32 3, i32 3, i32 3>
  %qsh1_6b = ashr <4 x i32> %qm1_6b, <i32 3, i32 3, i32 3, i32 3>
  %qo0_6b = trunc <4 x i32> %qsh0_6b to <4 x i16>
  %qo1_6b = trunc <4 x i32> %qsh1_6b to <4 x i16>
  %qout_6b = shufflevector <4 x i16> %qo0_6b, <4 x i16> %qo1_6b, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %qout_6b, ptr %ip8_6_r1, align 2
  %sp8_6_n = getelementptr inbounds i8, ptr %sp8_6, i64 %ss2_86
  %ip8_6_n = getelementptr inbounds i16, ptr %ip8_6, i64 %bw2_86
  %y8_6_n = add nuw nsw i32 %y8_6, 2
  br label %r8_6_2
r8_6_tail:
  %ytd_86 = icmp sge i32 %y8_6, %im_h
  br i1 %ytd_86, label %done, label %r8_6_tb
r8_6_tb:
  %r8_6t = load volatile <16 x i8>, ptr %sp8_6, align 1
  %q0_6t = shufflevector <16 x i8> %r8_6t, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %q1_6t = shufflevector <16 x i8> %r8_6t, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %qm0_6t = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q0_6t, <16 x i8> %b6)
  %qm1_6t = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q1_6t, <16 x i8> %b6)
  %qsh0_6t = ashr <4 x i32> %qm0_6t, <i32 3, i32 3, i32 3, i32 3>
  %qsh1_6t = ashr <4 x i32> %qm1_6t, <i32 3, i32 3, i32 3, i32 3>
  %qo0_6t = trunc <4 x i32> %qsh0_6t to <4 x i16>
  %qo1_6t = trunc <4 x i32> %qsh1_6t to <4 x i16>
  %qout_6t = shufflevector <4 x i16> %qo0_6t, <4 x i16> %qo1_6t, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %qout_6t, ptr %ip8_6, align 2
  br label %done

; ===================== 8-TAP PATH (general 8-tap) =====================
; B_mat (2x8 signed):
;   row 0: [f0, f1, f2, f3, f4, f5, f6, f7] -> exact even pixels (p0, p2, p4, p6)
;   row 1: [ 0, f0, f1, f2, f3, f4, f5, f6] -> odd pixels minus s[8,10,12,14]*f7
; Odd-lane fixup: tbl.8b [0, s8, 0, s10, 0, s12, 0, s14] + uxtl + smlal/smlal2!
go8:
  %b8 = shufflevector <8 x i8> %f8_8, <8 x i8> zeroinitializer, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6>
  %f7_i0 = insertelement <4 x i16> poison, i16 %f7, i64 0
  %f7_v4h = shufflevector <4 x i16> %f7_i0, <4 x i16> poison, <4 x i32> zeroinitializer
  %f7_v4s = sext <4 x i16> %f7_v4h to <4 x i32>
  br i1 %ge16, label %row16_8, label %row8_8

row16_8:
  %ss2_8 = shl i64 %ss64, 1
  %bw2_8 = shl i64 %bw64, 1
  %im_h_m1_8 = sub i32 %im_h, 1
  br label %r16_8_2
r16_8_2:
  %y16_8 = phi i32 [ 0, %row16_8 ], [ %y16_8_n, %r16_8_2n ]
  %sp16_8 = phi ptr [ %src_m3, %row16_8 ], [ %sp16_8_n, %r16_8_2n ]
  %ip16_8 = phi ptr [ %im_buf, %row16_8 ], [ %ip16_8_n, %r16_8_2n ]
  %yd16_8 = icmp sge i32 %y16_8, %im_h_m1_8
  br i1 %yd16_8, label %r16_8_tail, label %r16_8_2p
r16_8_2p:
  %sp16_8_r1 = getelementptr inbounds i8, ptr %sp16_8, i64 %ss64
  %ip16_8_r1 = getelementptr inbounds i16, ptr %ip16_8, i64 %bw64
  br label %c16_8_2
c16_8_2:
  %x16_8 = phi i32 [ 0, %r16_8_2p ], [ %x16_8_n, %c16_8_2b ]
  %xd16_8 = icmp sge i32 %x16_8, %bw
  br i1 %xd16_8, label %r16_8_2n, label %c16_8_2b
c16_8_2b:
  %x16_8_64 = zext i32 %x16_8 to i64
  ; Row y
  %s0_8 = getelementptr inbounds i8, ptr %sp16_8, i64 %x16_8_64
  %s8_8 = getelementptr inbounds i8, ptr %s0_8, i64 8
  %raw0_8 = load volatile <16 x i8>, ptr %s0_8, align 1
  %raw1_8 = load volatile <16 x i8>, ptr %s8_8, align 1
  ; Row y+1
  %s0b_8 = getelementptr inbounds i8, ptr %sp16_8_r1, i64 %x16_8_64
  %s8b_8 = getelementptr inbounds i8, ptr %s0b_8, i64 8
  %raw0b_8 = load volatile <16 x i8>, ptr %s0b_8, align 1
  %raw1b_8 = load volatile <16 x i8>, ptr %s8b_8, align 1
  ; Row y: pixels 0..7
  %a0_8 = shufflevector <16 x i8> %raw0_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %a1_8 = shufflevector <16 x i8> %raw0_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %m0_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a0_8, <16 x i8> %b8)
  %m1_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a1_8, <16 x i8> %b8)
  %u0_8 = shufflevector <16 x i8> %raw0_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %u0_16 = zext <8 x i8> %u0_8 to <8 x i16>
  %u0_lo = shufflevector <8 x i16> %u0_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %u0_hi = shufflevector <8 x i16> %u0_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %u0_los = sext <4 x i16> %u0_lo to <4 x i32>
  %u0_his = sext <4 x i16> %u0_hi to <4 x i32>
  %p0_lo = mul nsw <4 x i32> %u0_los, %f7_v4s
  %p0_hi = mul nsw <4 x i32> %u0_his, %f7_v4s
  %m0_8f = add nsw <4 x i32> %m0_8, %p0_lo
  %m1_8f = add nsw <4 x i32> %m1_8, %p0_hi
  %sh0_8 = ashr <4 x i32> %m0_8f, <i32 3, i32 3, i32 3, i32 3>
  %sh1_8 = ashr <4 x i32> %m1_8f, <i32 3, i32 3, i32 3, i32 3>
  %o0_8 = trunc <4 x i32> %sh0_8 to <4 x i16>
  %o1_8 = trunc <4 x i32> %sh1_8 to <4 x i16>
  %out0_8 = shufflevector <4 x i16> %o0_8, <4 x i16> %o1_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  ; Row y: pixels 8..15
  %a2_8 = shufflevector <16 x i8> %raw1_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %a3_8 = shufflevector <16 x i8> %raw1_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %m2_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a2_8, <16 x i8> %b8)
  %m3_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a3_8, <16 x i8> %b8)
  %u1_8 = shufflevector <16 x i8> %raw1_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %u1_16 = zext <8 x i8> %u1_8 to <8 x i16>
  %u1_lo = shufflevector <8 x i16> %u1_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %u1_hi = shufflevector <8 x i16> %u1_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %u1_los = sext <4 x i16> %u1_lo to <4 x i32>
  %u1_his = sext <4 x i16> %u1_hi to <4 x i32>
  %p1_lo = mul nsw <4 x i32> %u1_los, %f7_v4s
  %p1_hi = mul nsw <4 x i32> %u1_his, %f7_v4s
  %m2_8f = add nsw <4 x i32> %m2_8, %p1_lo
  %m3_8f = add nsw <4 x i32> %m3_8, %p1_hi
  %sh2_8 = ashr <4 x i32> %m2_8f, <i32 3, i32 3, i32 3, i32 3>
  %sh3_8 = ashr <4 x i32> %m3_8f, <i32 3, i32 3, i32 3, i32 3>
  %o2_8 = trunc <4 x i32> %sh2_8 to <4 x i16>
  %o3_8 = trunc <4 x i32> %sh3_8 to <4 x i16>
  %out1_8 = shufflevector <4 x i16> %o2_8, <4 x i16> %o3_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i0_8 = getelementptr inbounds i16, ptr %ip16_8, i64 %x16_8_64
  %i8_8 = getelementptr inbounds i16, ptr %i0_8, i64 8
  store <8 x i16> %out0_8, ptr %i0_8, align 2
  store <8 x i16> %out1_8, ptr %i8_8, align 2
  ; Row y+1: pixels 0..7
  %a0b_8 = shufflevector <16 x i8> %raw0b_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %a1b_8 = shufflevector <16 x i8> %raw0b_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %m0b_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a0b_8, <16 x i8> %b8)
  %m1b_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a1b_8, <16 x i8> %b8)
  %u0b_8 = shufflevector <16 x i8> %raw0b_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %u0b_16 = zext <8 x i8> %u0b_8 to <8 x i16>
  %u0b_lo = shufflevector <8 x i16> %u0b_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %u0b_hi = shufflevector <8 x i16> %u0b_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %u0b_los = sext <4 x i16> %u0b_lo to <4 x i32>
  %u0b_his = sext <4 x i16> %u0b_hi to <4 x i32>
  %p0b_lo = mul nsw <4 x i32> %u0b_los, %f7_v4s
  %p0b_hi = mul nsw <4 x i32> %u0b_his, %f7_v4s
  %m0b_8f = add nsw <4 x i32> %m0b_8, %p0b_lo
  %m1b_8f = add nsw <4 x i32> %m1b_8, %p0b_hi
  %sh0b_8 = ashr <4 x i32> %m0b_8f, <i32 3, i32 3, i32 3, i32 3>
  %sh1b_8 = ashr <4 x i32> %m1b_8f, <i32 3, i32 3, i32 3, i32 3>
  %o0b_8 = trunc <4 x i32> %sh0b_8 to <4 x i16>
  %o1b_8 = trunc <4 x i32> %sh1b_8 to <4 x i16>
  %out0b_8 = shufflevector <4 x i16> %o0b_8, <4 x i16> %o1b_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  ; Row y+1: pixels 8..15
  %a2b_8 = shufflevector <16 x i8> %raw1b_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %a3b_8 = shufflevector <16 x i8> %raw1b_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %m2b_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a2b_8, <16 x i8> %b8)
  %m3b_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a3b_8, <16 x i8> %b8)
  %u1b_8 = shufflevector <16 x i8> %raw1b_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %u1b_16 = zext <8 x i8> %u1b_8 to <8 x i16>
  %u1b_lo = shufflevector <8 x i16> %u1b_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %u1b_hi = shufflevector <8 x i16> %u1b_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %u1b_los = sext <4 x i16> %u1b_lo to <4 x i32>
  %u1b_his = sext <4 x i16> %u1b_hi to <4 x i32>
  %p1b_lo = mul nsw <4 x i32> %u1b_los, %f7_v4s
  %p1b_hi = mul nsw <4 x i32> %u1b_his, %f7_v4s
  %m2b_8f = add nsw <4 x i32> %m2b_8, %p1b_lo
  %m3b_8f = add nsw <4 x i32> %m3b_8, %p1b_hi
  %sh2b_8 = ashr <4 x i32> %m2b_8f, <i32 3, i32 3, i32 3, i32 3>
  %sh3b_8 = ashr <4 x i32> %m3b_8f, <i32 3, i32 3, i32 3, i32 3>
  %o2b_8 = trunc <4 x i32> %sh2b_8 to <4 x i16>
  %o3b_8 = trunc <4 x i32> %sh3b_8 to <4 x i16>
  %out1b_8 = shufflevector <4 x i16> %o2b_8, <4 x i16> %o3b_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i0b_8 = getelementptr inbounds i16, ptr %ip16_8_r1, i64 %x16_8_64
  %i8b_8 = getelementptr inbounds i16, ptr %i0b_8, i64 8
  store <8 x i16> %out0b_8, ptr %i0b_8, align 2
  store <8 x i16> %out1b_8, ptr %i8b_8, align 2
  %x16_8_n = add nuw nsw i32 %x16_8, 16
  br label %c16_8_2
r16_8_2n:
  %sp16_8_n = getelementptr inbounds i8, ptr %sp16_8, i64 %ss2_8
  %ip16_8_n = getelementptr inbounds i16, ptr %ip16_8, i64 %bw2_8
  %y16_8_n = add nuw nsw i32 %y16_8, 2
  br label %r16_8_2
r16_8_tail:
  %ytd_8 = icmp sge i32 %y16_8, %im_h
  br i1 %ytd_8, label %done, label %c16_8_t
c16_8_t:
  %xt_8 = phi i32 [ 0, %r16_8_tail ], [ %xt_8_n, %c16_8_tb ]
  %xtd_8 = icmp sge i32 %xt_8, %bw
  br i1 %xtd_8, label %done, label %c16_8_tb
c16_8_tb:
  %xt_8_64 = zext i32 %xt_8 to i64
  %st0_8 = getelementptr inbounds i8, ptr %sp16_8, i64 %xt_8_64
  %st8_8 = getelementptr inbounds i8, ptr %st0_8, i64 8
  %traw0_8 = load volatile <16 x i8>, ptr %st0_8, align 1
  %traw1_8 = load volatile <16 x i8>, ptr %st8_8, align 1
  %ta0_8 = shufflevector <16 x i8> %traw0_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %ta1_8 = shufflevector <16 x i8> %traw0_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %tm0_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta0_8, <16 x i8> %b8)
  %tm1_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta1_8, <16 x i8> %b8)
  %tu0_8 = shufflevector <16 x i8> %traw0_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %tu0_16 = zext <8 x i8> %tu0_8 to <8 x i16>
  %tu0_lo = shufflevector <8 x i16> %tu0_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %tu0_hi = shufflevector <8 x i16> %tu0_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %tu0_los = sext <4 x i16> %tu0_lo to <4 x i32>
  %tu0_his = sext <4 x i16> %tu0_hi to <4 x i32>
  %tp0_lo = mul nsw <4 x i32> %tu0_los, %f7_v4s
  %tp0_hi = mul nsw <4 x i32> %tu0_his, %f7_v4s
  %tm0_8f = add nsw <4 x i32> %tm0_8, %tp0_lo
  %tm1_8f = add nsw <4 x i32> %tm1_8, %tp0_hi
  %tsh0_8 = ashr <4 x i32> %tm0_8f, <i32 3, i32 3, i32 3, i32 3>
  %tsh1_8 = ashr <4 x i32> %tm1_8f, <i32 3, i32 3, i32 3, i32 3>
  %to0_8 = trunc <4 x i32> %tsh0_8 to <4 x i16>
  %to1_8 = trunc <4 x i32> %tsh1_8 to <4 x i16>
  %tout0_8 = shufflevector <4 x i16> %to0_8, <4 x i16> %to1_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %ta2_8 = shufflevector <16 x i8> %traw1_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %ta3_8 = shufflevector <16 x i8> %traw1_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %tm2_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta2_8, <16 x i8> %b8)
  %tm3_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta3_8, <16 x i8> %b8)
  %tu1_8 = shufflevector <16 x i8> %traw1_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %tu1_16 = zext <8 x i8> %tu1_8 to <8 x i16>
  %tu1_lo = shufflevector <8 x i16> %tu1_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %tu1_hi = shufflevector <8 x i16> %tu1_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %tu1_los = sext <4 x i16> %tu1_lo to <4 x i32>
  %tu1_his = sext <4 x i16> %tu1_hi to <4 x i32>
  %tp1_lo = mul nsw <4 x i32> %tu1_los, %f7_v4s
  %tp1_hi = mul nsw <4 x i32> %tu1_his, %f7_v4s
  %tm2_8f = add nsw <4 x i32> %tm2_8, %tp1_lo
  %tm3_8f = add nsw <4 x i32> %tm3_8, %tp1_hi
  %tsh2_8 = ashr <4 x i32> %tm2_8f, <i32 3, i32 3, i32 3, i32 3>
  %tsh3_8 = ashr <4 x i32> %tm3_8f, <i32 3, i32 3, i32 3, i32 3>
  %to2_8 = trunc <4 x i32> %tsh2_8 to <4 x i16>
  %to3_8 = trunc <4 x i32> %tsh3_8 to <4 x i16>
  %tout1_8 = shufflevector <4 x i16> %to2_8, <4 x i16> %to3_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %it0_8 = getelementptr inbounds i16, ptr %ip16_8, i64 %xt_8_64
  %it8_8 = getelementptr inbounds i16, ptr %it0_8, i64 8
  store <8 x i16> %tout0_8, ptr %it0_8, align 2
  store <8 x i16> %tout1_8, ptr %it8_8, align 2
  %xt_8_n = add nuw nsw i32 %xt_8, 16
  br label %c16_8_t

row8_8:
  %ss2_88 = shl i64 %ss64, 1
  %bw2_88 = shl i64 %bw64, 1
  %im_h_m1_88 = sub i32 %im_h, 1
  br label %r8_8_2
r8_8_2:
  %y8_8 = phi i32 [ 0, %row8_8 ], [ %y8_8_n, %r8_8_2b ]
  %sp8_8 = phi ptr [ %src_m3, %row8_8 ], [ %sp8_8_n, %r8_8_2b ]
  %ip8_8 = phi ptr [ %im_buf, %row8_8 ], [ %ip8_8_n, %r8_8_2b ]
  %yd8_8 = icmp sge i32 %y8_8, %im_h_m1_88
  br i1 %yd8_8, label %r8_8_tail, label %r8_8_2b
r8_8_2b:
  %sp8_8_r1 = getelementptr inbounds i8, ptr %sp8_8, i64 %ss64
  %ip8_8_r1 = getelementptr inbounds i16, ptr %ip8_8, i64 %bw64
  %r8_8a = load volatile <16 x i8>, ptr %sp8_8, align 1
  %r8_8b = load volatile <16 x i8>, ptr %sp8_8_r1, align 1
  ; Row y
  %q0_8a = shufflevector <16 x i8> %r8_8a, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %q1_8a = shufflevector <16 x i8> %r8_8a, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %qm0_8a = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q0_8a, <16 x i8> %b8)
  %qm1_8a = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q1_8a, <16 x i8> %b8)
  %qu_8a = shufflevector <16 x i8> %r8_8a, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %qu_16a = zext <8 x i8> %qu_8a to <8 x i16>
  %qu_loa = shufflevector <8 x i16> %qu_16a, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %qu_hia = shufflevector <8 x i16> %qu_16a, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %qu_loas = sext <4 x i16> %qu_loa to <4 x i32>
  %qu_hias = sext <4 x i16> %qu_hia to <4 x i32>
  %qp_loa = mul nsw <4 x i32> %qu_loas, %f7_v4s
  %qp_hia = mul nsw <4 x i32> %qu_hias, %f7_v4s
  %qm0_8af = add nsw <4 x i32> %qm0_8a, %qp_loa
  %qm1_8af = add nsw <4 x i32> %qm1_8a, %qp_hia
  %qsh0_8a = ashr <4 x i32> %qm0_8af, <i32 3, i32 3, i32 3, i32 3>
  %qsh1_8a = ashr <4 x i32> %qm1_8af, <i32 3, i32 3, i32 3, i32 3>
  %qo0_8a = trunc <4 x i32> %qsh0_8a to <4 x i16>
  %qo1_8a = trunc <4 x i32> %qsh1_8a to <4 x i16>
  %qout_8a = shufflevector <4 x i16> %qo0_8a, <4 x i16> %qo1_8a, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %qout_8a, ptr %ip8_8, align 2
  ; Row y+1
  %q0_8b = shufflevector <16 x i8> %r8_8b, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %q1_8b = shufflevector <16 x i8> %r8_8b, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %qm0_8b = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q0_8b, <16 x i8> %b8)
  %qm1_8b = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q1_8b, <16 x i8> %b8)
  %qu_8b = shufflevector <16 x i8> %r8_8b, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %qu_16b = zext <8 x i8> %qu_8b to <8 x i16>
  %qu_lob = shufflevector <8 x i16> %qu_16b, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %qu_hib = shufflevector <8 x i16> %qu_16b, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %qu_lobs = sext <4 x i16> %qu_lob to <4 x i32>
  %qu_hibs = sext <4 x i16> %qu_hib to <4 x i32>
  %qp_lob = mul nsw <4 x i32> %qu_lobs, %f7_v4s
  %qp_hib = mul nsw <4 x i32> %qu_hibs, %f7_v4s
  %qm0_8bf = add nsw <4 x i32> %qm0_8b, %qp_lob
  %qm1_8bf = add nsw <4 x i32> %qm1_8b, %qp_hib
  %qsh0_8b = ashr <4 x i32> %qm0_8bf, <i32 3, i32 3, i32 3, i32 3>
  %qsh1_8b = ashr <4 x i32> %qm1_8bf, <i32 3, i32 3, i32 3, i32 3>
  %qo0_8b = trunc <4 x i32> %qsh0_8b to <4 x i16>
  %qo1_8b = trunc <4 x i32> %qsh1_8b to <4 x i16>
  %qout_8b = shufflevector <4 x i16> %qo0_8b, <4 x i16> %qo1_8b, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %qout_8b, ptr %ip8_8_r1, align 2
  %sp8_8_n = getelementptr inbounds i8, ptr %sp8_8, i64 %ss2_88
  %ip8_8_n = getelementptr inbounds i16, ptr %ip8_8, i64 %bw2_88
  %y8_8_n = add nuw nsw i32 %y8_8, 2
  br label %r8_8_2
r8_8_tail:
  %ytd_88 = icmp sge i32 %y8_8, %im_h
  br i1 %ytd_88, label %done, label %r8_8_tb
r8_8_tb:
  %r8_8t = load volatile <16 x i8>, ptr %sp8_8, align 1
  %q0_8t = shufflevector <16 x i8> %r8_8t, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %q1_8t = shufflevector <16 x i8> %r8_8t, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %qm0_8t = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q0_8t, <16 x i8> %b8)
  %qm1_8t = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q1_8t, <16 x i8> %b8)
  %qu_8t = shufflevector <16 x i8> %r8_8t, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %qu_16t = zext <8 x i8> %qu_8t to <8 x i16>
  %qu_lot = shufflevector <8 x i16> %qu_16t, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %qu_hit = shufflevector <8 x i16> %qu_16t, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %qu_lots = sext <4 x i16> %qu_lot to <4 x i32>
  %qu_hits = sext <4 x i16> %qu_hit to <4 x i32>
  %qp_lot = mul nsw <4 x i32> %qu_lots, %f7_v4s
  %qp_hit = mul nsw <4 x i32> %qu_hits, %f7_v4s
  %qm0_8tf = add nsw <4 x i32> %qm0_8t, %qp_lot
  %qm1_8tf = add nsw <4 x i32> %qm1_8t, %qp_hit
  %qsh0_8t = ashr <4 x i32> %qm0_8tf, <i32 3, i32 3, i32 3, i32 3>
  %qsh1_8t = ashr <4 x i32> %qm1_8tf, <i32 3, i32 3, i32 3, i32 3>
  %qo0_8t = trunc <4 x i32> %qsh0_8t to <4 x i16>
  %qo1_8t = trunc <4 x i32> %qsh1_8t to <4 x i16>
  %qout_8t = shufflevector <4 x i16> %qo0_8t, <4 x i16> %qo1_8t, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %qout_8t, ptr %ip8_8, align 2
  br label %done

done:
  ret i32 1
}

; 1D Horizontal 6-tap & 8-tap MC (bw >= 8):
; Writes clamp((((sum + 4) >> 3) + 8) >> 4, 0, 255) = clamp((sum + 68) >> 7, 0, 255) as u8 into dst.
define i32 @avm_mc_h_6tap_i8mm(ptr %src_m3, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %xf) {
entry:
  %ge8 = icmp sge i32 %bw, 8
  br i1 %ge8, label %chk_taps, label %fallback

fallback:
  ret i32 0

chk_taps:
  %f0 = load i16, ptr %xf, align 2
  %xf7_p = getelementptr inbounds i16, ptr %xf, i64 7
  %f7 = load i16, ptr %xf7_p, align 2
  %z07 = or i16 %f0, %f7
  %is6 = icmp eq i16 %z07, 0
  %f8_16 = load <8 x i16>, ptr %xf, align 2
  %f8_8 = trunc <8 x i16> %f8_16 to <8 x i8>
  %ss64 = sext i32 %src_stride to i64
  %ds64 = sext i32 %dst_stride to i64
  %ge16 = icmp sge i32 %bw, 16
  br i1 %is6, label %go6, label %go8

go6:
  %b6 = shufflevector <8 x i8> %f8_8, <8 x i8> zeroinitializer, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 8, i32 8, i32 8, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 8>
  br i1 %ge16, label %row16_6, label %row8_6

row16_6:
  %y16_6 = phi i32 [ 0, %go6 ], [ %y16_6_n, %r16_6_n ]
  %sp16_6 = phi ptr [ %src_m3, %go6 ], [ %sp16_6_n, %r16_6_n ]
  %dp16_6 = phi ptr [ %dst, %go6 ], [ %dp16_6_n, %r16_6_n ]
  %yd16_6 = icmp sge i32 %y16_6, %bh
  br i1 %yd16_6, label %done, label %c16_6
c16_6:
  %x16_6 = phi i32 [ 0, %row16_6 ], [ %x16_6_n, %c16_6_b ]
  %xd16_6 = icmp sge i32 %x16_6, %bw
  br i1 %xd16_6, label %r16_6_n, label %c16_6_b
c16_6_b:
  %x16_6_64 = zext i32 %x16_6 to i64
  %s0_6 = getelementptr inbounds i8, ptr %sp16_6, i64 %x16_6_64
  %s8_6 = getelementptr inbounds i8, ptr %s0_6, i64 8
  %raw0_6 = load volatile <16 x i8>, ptr %s0_6, align 1
  %raw1_6 = load volatile <16 x i8>, ptr %s8_6, align 1
  %a0_6 = shufflevector <16 x i8> %raw0_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a1_6 = shufflevector <16 x i8> %raw0_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %a2_6 = shufflevector <16 x i8> %raw1_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a3_6 = shufflevector <16 x i8> %raw1_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %m0_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %a0_6, <16 x i8> %b6)
  %m1_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %a1_6, <16 x i8> %b6)
  %m2_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %a2_6, <16 x i8> %b6)
  %m3_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %a3_6, <16 x i8> %b6)
  %sh0_6 = ashr <4 x i32> %m0_6, <i32 7, i32 7, i32 7, i32 7>
  %sh1_6 = ashr <4 x i32> %m1_6, <i32 7, i32 7, i32 7, i32 7>
  %sh2_6 = ashr <4 x i32> %m2_6, <i32 7, i32 7, i32 7, i32 7>
  %sh3_6 = ashr <4 x i32> %m3_6, <i32 7, i32 7, i32 7, i32 7>
  %t0_6a = trunc <4 x i32> %sh0_6 to <4 x i16>
  %t0_6b = trunc <4 x i32> %sh1_6 to <4 x i16>
  %t1_6a = trunc <4 x i32> %sh2_6 to <4 x i16>
  %t1_6b = trunc <4 x i32> %sh3_6 to <4 x i16>
  %t0_6 = shufflevector <4 x i16> %t0_6a, <4 x i16> %t0_6b, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %t1_6 = shufflevector <4 x i16> %t1_6a, <4 x i16> %t1_6b, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %c0_0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t0_6, <8 x i16> zeroinitializer)
  %c1_0 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %c0_1 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t1_6, <8 x i16> zeroinitializer)
  %c1_1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_1, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %o8_0 = trunc <8 x i16> %c1_0 to <8 x i8>
  %o8_1 = trunc <8 x i16> %c1_1 to <8 x i8>
  %o16_6 = shufflevector <8 x i8> %o8_0, <8 x i8> %o8_1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %dp_6 = getelementptr inbounds i8, ptr %dp16_6, i64 %x16_6_64
  store <16 x i8> %o16_6, ptr %dp_6, align 1
  %x16_6_n = add nuw nsw i32 %x16_6, 16
  br label %c16_6
r16_6_n:
  %sp16_6_n = getelementptr inbounds i8, ptr %sp16_6, i64 %ss64
  %dp16_6_n = getelementptr inbounds i8, ptr %dp16_6, i64 %ds64
  %y16_6_n = add nuw nsw i32 %y16_6, 1
  br label %row16_6

row8_6:
  %y8_6 = phi i32 [ 0, %go6 ], [ %y8_6_n, %r8_6_n ]
  %sp8_6 = phi ptr [ %src_m3, %go6 ], [ %sp8_6_n, %r8_6_n ]
  %dp8_6 = phi ptr [ %dst, %go6 ], [ %dp8_6_n, %r8_6_n ]
  %yd8_6 = icmp sge i32 %y8_6, %bh
  br i1 %yd8_6, label %done, label %r8_6_b
r8_6_b:
  %r8_6 = load volatile <16 x i8>, ptr %sp8_6, align 1
  %q0_6 = shufflevector <16 x i8> %r8_6, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %q1_6 = shufflevector <16 x i8> %r8_6, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %qm0_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %q0_6, <16 x i8> %b6)
  %qm1_6 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %q1_6, <16 x i8> %b6)
  %qsh0_6 = ashr <4 x i32> %qm0_6, <i32 7, i32 7, i32 7, i32 7>
  %qsh1_6 = ashr <4 x i32> %qm1_6, <i32 7, i32 7, i32 7, i32 7>
  %qt0_6 = trunc <4 x i32> %qsh0_6 to <4 x i16>
  %qt1_6 = trunc <4 x i32> %qsh1_6 to <4 x i16>
  %qt_6 = shufflevector <4 x i16> %qt0_6, <4 x i16> %qt1_6, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %qc0_6 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %qt_6, <8 x i16> zeroinitializer)
  %qc1_6 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %qc0_6, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %qout_6 = trunc <8 x i16> %qc1_6 to <8 x i8>
  store <8 x i8> %qout_6, ptr %dp8_6, align 1
  br label %r8_6_n
r8_6_n:
  %sp8_6_n = getelementptr inbounds i8, ptr %sp8_6, i64 %ss64
  %dp8_6_n = getelementptr inbounds i8, ptr %dp8_6, i64 %ds64
  %y8_6_n = add nuw nsw i32 %y8_6, 1
  br label %row8_6

go8:
  %b8 = shufflevector <8 x i8> %f8_8, <8 x i8> zeroinitializer, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6>
  %f7_i0 = insertelement <4 x i16> poison, i16 %f7, i64 0
  %f7_v4h = shufflevector <4 x i16> %f7_i0, <4 x i16> poison, <4 x i32> zeroinitializer
  %f7_v4s = sext <4 x i16> %f7_v4h to <4 x i32>
  br i1 %ge16, label %row16_8, label %row8_8

row16_8:
  %y16_8 = phi i32 [ 0, %go8 ], [ %y16_8_n, %r16_8_n ]
  %sp16_8 = phi ptr [ %src_m3, %go8 ], [ %sp16_8_n, %r16_8_n ]
  %dp16_8 = phi ptr [ %dst, %go8 ], [ %dp16_8_n, %r16_8_n ]
  %yd16_8 = icmp sge i32 %y16_8, %bh
  br i1 %yd16_8, label %done, label %c16_8
c16_8:
  %x16_8 = phi i32 [ 0, %row16_8 ], [ %x16_8_n, %c16_8_b ]
  %xd16_8 = icmp sge i32 %x16_8, %bw
  br i1 %xd16_8, label %r16_8_n, label %c16_8_b
c16_8_b:
  %x16_8_64 = zext i32 %x16_8 to i64
  %s0_8 = getelementptr inbounds i8, ptr %sp16_8, i64 %x16_8_64
  %s8_8 = getelementptr inbounds i8, ptr %s0_8, i64 8
  %raw0_8 = load volatile <16 x i8>, ptr %s0_8, align 1
  %raw1_8 = load volatile <16 x i8>, ptr %s8_8, align 1
  %a0_8 = shufflevector <16 x i8> %raw0_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %a1_8 = shufflevector <16 x i8> %raw0_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %m0_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %a0_8, <16 x i8> %b8)
  %m1_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %a1_8, <16 x i8> %b8)
  %u0_8 = shufflevector <16 x i8> %raw0_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %u0_16 = zext <8 x i8> %u0_8 to <8 x i16>
  %u0_lo = shufflevector <8 x i16> %u0_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %u0_hi = shufflevector <8 x i16> %u0_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %u0_los = sext <4 x i16> %u0_lo to <4 x i32>
  %u0_his = sext <4 x i16> %u0_hi to <4 x i32>
  %p0_lo = mul nsw <4 x i32> %u0_los, %f7_v4s
  %p0_hi = mul nsw <4 x i32> %u0_his, %f7_v4s
  %m0_8f = add nsw <4 x i32> %m0_8, %p0_lo
  %m1_8f = add nsw <4 x i32> %m1_8, %p0_hi
  %sh0_8 = ashr <4 x i32> %m0_8f, <i32 7, i32 7, i32 7, i32 7>
  %sh1_8 = ashr <4 x i32> %m1_8f, <i32 7, i32 7, i32 7, i32 7>
  %t0_8a = trunc <4 x i32> %sh0_8 to <4 x i16>
  %t0_8b = trunc <4 x i32> %sh1_8 to <4 x i16>
  %t0_8 = shufflevector <4 x i16> %t0_8a, <4 x i16> %t0_8b, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %a2_8 = shufflevector <16 x i8> %raw1_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %a3_8 = shufflevector <16 x i8> %raw1_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %m2_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %a2_8, <16 x i8> %b8)
  %m3_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %a3_8, <16 x i8> %b8)
  %u1_8 = shufflevector <16 x i8> %raw1_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %u1_16 = zext <8 x i8> %u1_8 to <8 x i16>
  %u1_lo = shufflevector <8 x i16> %u1_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %u1_hi = shufflevector <8 x i16> %u1_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %u1_los = sext <4 x i16> %u1_lo to <4 x i32>
  %u1_his = sext <4 x i16> %u1_hi to <4 x i32>
  %p1_lo = mul nsw <4 x i32> %u1_los, %f7_v4s
  %p1_hi = mul nsw <4 x i32> %u1_his, %f7_v4s
  %m2_8f = add nsw <4 x i32> %m2_8, %p1_lo
  %m3_8f = add nsw <4 x i32> %m3_8, %p1_hi
  %sh2_8 = ashr <4 x i32> %m2_8f, <i32 7, i32 7, i32 7, i32 7>
  %sh3_8 = ashr <4 x i32> %m3_8f, <i32 7, i32 7, i32 7, i32 7>
  %t1_8a = trunc <4 x i32> %sh2_8 to <4 x i16>
  %t1_8b = trunc <4 x i32> %sh3_8 to <4 x i16>
  %t1_8 = shufflevector <4 x i16> %t1_8a, <4 x i16> %t1_8b, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %c0_08 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t0_8, <8 x i16> zeroinitializer)
  %c1_08 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_08, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %c0_18 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t1_8, <8 x i16> zeroinitializer)
  %c1_18 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_18, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %o8_08 = trunc <8 x i16> %c1_08 to <8 x i8>
  %o8_18 = trunc <8 x i16> %c1_18 to <8 x i8>
  %o16_8 = shufflevector <8 x i8> %o8_08, <8 x i8> %o8_18, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %dp_8 = getelementptr inbounds i8, ptr %dp16_8, i64 %x16_8_64
  store <16 x i8> %o16_8, ptr %dp_8, align 1
  %x16_8_n = add nuw nsw i32 %x16_8, 16
  br label %c16_8
r16_8_n:
  %sp16_8_n = getelementptr inbounds i8, ptr %sp16_8, i64 %ss64
  %dp16_8_n = getelementptr inbounds i8, ptr %dp16_8, i64 %ds64
  %y16_8_n = add nuw nsw i32 %y16_8, 1
  br label %row16_8

row8_8:
  %y8_8 = phi i32 [ 0, %go8 ], [ %y8_8_n, %r8_8_n ]
  %sp8_8 = phi ptr [ %src_m3, %go8 ], [ %sp8_8_n, %r8_8_n ]
  %dp8_8 = phi ptr [ %dst, %go8 ], [ %dp8_8_n, %r8_8_n ]
  %yd8_8 = icmp sge i32 %y8_8, %bh
  br i1 %yd8_8, label %done, label %r8_8_b
r8_8_b:
  %r8_8 = load volatile <16 x i8>, ptr %sp8_8, align 1
  %q0_8 = shufflevector <16 x i8> %r8_8, <16 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9>
  %q1_8 = shufflevector <16 x i8> %r8_8, <16 x i8> poison, <16 x i32> <i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13>
  %qm0_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %q0_8, <16 x i8> %b8)
  %qm1_8 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 68, i32 68, i32 68, i32 68>, <16 x i8> %q1_8, <16 x i8> %b8)
  %qu_8 = shufflevector <16 x i8> %r8_8, <16 x i8> zeroinitializer, <8 x i32> <i32 16, i32 8, i32 16, i32 10, i32 16, i32 12, i32 16, i32 14>
  %qu_16 = zext <8 x i8> %qu_8 to <8 x i16>
  %qu_lo = shufflevector <8 x i16> %qu_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %qu_hi = shufflevector <8 x i16> %qu_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %qu_los = sext <4 x i16> %qu_lo to <4 x i32>
  %qu_his = sext <4 x i16> %qu_hi to <4 x i32>
  %qp_lo = mul nsw <4 x i32> %qu_los, %f7_v4s
  %qp_hi = mul nsw <4 x i32> %qu_his, %f7_v4s
  %qm0_8f = add nsw <4 x i32> %qm0_8, %qp_lo
  %qm1_8f = add nsw <4 x i32> %qm1_8, %qp_hi
  %qsh0_8 = ashr <4 x i32> %qm0_8f, <i32 7, i32 7, i32 7, i32 7>
  %qsh1_8 = ashr <4 x i32> %qm1_8f, <i32 7, i32 7, i32 7, i32 7>
  %qt0_8 = trunc <4 x i32> %qsh0_8 to <4 x i16>
  %qt1_8 = trunc <4 x i32> %qsh1_8 to <4 x i16>
  %qt_8 = shufflevector <4 x i16> %qt0_8, <4 x i16> %qt1_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %qc0_8 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %qt_8, <8 x i16> zeroinitializer)
  %qc1_8 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %qc0_8, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %qout_8 = trunc <8 x i16> %qc1_8 to <8 x i8>
  store <8 x i8> %qout_8, ptr %dp8_8, align 1
  br label %r8_8_n
r8_8_n:
  %sp8_8_n = getelementptr inbounds i8, ptr %sp8_8, i64 %ss64
  %dp8_8_n = getelementptr inbounds i8, ptr %dp8_8, i64 %ds64
  %y8_8_n = add nuw nsw i32 %y8_8, 1
  br label %row8_8

done:
  ret i32 1
}
