; ============================================================================
; IronAV2 — Pure LLVM 23 IR ARMv8.6-A I8MM (usmmla) Horizontal MC Kernels
; ============================================================================
; 100% pure LLVM 23 IR using @llvm.aarch64.neon.usmmla.v4i32.v16i8.
; Computes 4 full 6-tap output pixels in ONE usmmla.4s instruction (2x fewer
; dot-product ops than usdot.4s, matching dav2d's put_8tap_neon_i8mm!).
; Linked on aarch64 hosts; non-aarch64 / WASM targets link avm_v15_mc_i8mm_stub.ll.
; ============================================================================

declare <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32>, <16 x i8>, <16 x i8>)
declare <8 x i16> @llvm.smax.v8i16(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.smin.v8i16(<8 x i16>, <8 x i16>)

; 2D Horizontal 6-tap MC (f0 == 0 && f7 == 0, bw >= 8):
; Writes (sum(p[1..6]*f[1..6]) + 16388) >> 3 as i16 into im_buf.
; Returns 1 if handled, 0 if caller should fall back.
define i32 @avm_mc_2d_h_6tap_i8mm(ptr %src_m3, i32 %src_stride, ptr %im_buf, i32 %bw, i32 %im_h, ptr %xf) {
entry:
  %f8_16 = load <8 x i16>, ptr %xf, align 2
  %f0 = extractelement <8 x i16> %f8_16, i64 0
  %f7 = extractelement <8 x i16> %f8_16, i64 7
  %z07 = or i16 %f0, %f7
  %is6 = icmp eq i16 %z07, 0
  %ge8 = icmp sge i32 %bw, 8
  %ok = and i1 %is6, %ge8
  br i1 %ok, label %go, label %fallback

fallback:
  ret i32 0

go:
  ; Build 2x8 signed filter matrix B:
  ;   row 0: [f1, f2, f3, f4, f5, f6,  0,  0]
  ;   row 1: [ 0, f1, f2, f3, f4, f5, f6,  0]
  %f8_8 = trunc <8 x i16> %f8_16 to <8 x i8>
  %b_mat = shufflevector <8 x i8> %f8_8, <8 x i8> zeroinitializer, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 8, i32 8, i32 8, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 8>
  %ss64 = sext i32 %src_stride to i64
  %bw64 = zext i32 %bw to i64
  %ge16 = icmp sge i32 %bw, 16
  br i1 %ge16, label %row16, label %row8

; 16-pixel-wide 2-row unrolled USMMLA: 4 tbl.16b + 4 usmmla.4s per 16 pixels!
row16:
  %ss2_64 = shl i64 %ss64, 1
  %bw2_64 = shl i64 %bw64, 1
  %im_h_m1 = sub i32 %im_h, 1
  br label %r16_2
r16_2:
  %y16 = phi i32 [ 0, %row16 ], [ %y16_n, %r16_2n ]
  %sp16 = phi ptr [ %src_m3, %row16 ], [ %sp16_n, %r16_2n ]
  %ip16 = phi ptr [ %im_buf, %row16 ], [ %ip16_n, %r16_2n ]
  %yd16 = icmp sge i32 %y16, %im_h_m1
  br i1 %yd16, label %r16_tail, label %r16_2p
r16_2p:
  %sp16_r1 = getelementptr inbounds i8, ptr %sp16, i64 %ss64
  %ip16_r1 = getelementptr inbounds i16, ptr %ip16, i64 %bw64
  br label %c16_2
c16_2:
  %x16 = phi i32 [ 0, %r16_2p ], [ %x16_n, %c16_2b ]
  %xd16 = icmp sge i32 %x16, %bw
  br i1 %xd16, label %r16_2n, label %c16_2b
c16_2b:
  %x16_64 = zext i32 %x16 to i64
  ; Row y
  %s0 = getelementptr inbounds i8, ptr %sp16, i64 %x16_64
  %s8 = getelementptr inbounds i8, ptr %s0, i64 8
  %raw0 = load volatile <16 x i8>, ptr %s0, align 1
  %raw1 = load volatile <16 x i8>, ptr %s8, align 1
  ; Row y+1
  %s0b = getelementptr inbounds i8, ptr %sp16_r1, i64 %x16_64
  %s8b = getelementptr inbounds i8, ptr %s0b, i64 8
  %raw0b = load volatile <16 x i8>, ptr %s0b, align 1
  %raw1b = load volatile <16 x i8>, ptr %s8b, align 1
  ; Row y: 4 tbl + 4 usmmla
  %a0 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a1 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %a2 = shufflevector <16 x i8> %raw1, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a3 = shufflevector <16 x i8> %raw1, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %m0 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a0, <16 x i8> %b_mat)
  %m1 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a1, <16 x i8> %b_mat)
  %m2 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a2, <16 x i8> %b_mat)
  %m3 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a3, <16 x i8> %b_mat)
  %sh0 = ashr <4 x i32> %m0, <i32 3, i32 3, i32 3, i32 3>
  %sh1 = ashr <4 x i32> %m1, <i32 3, i32 3, i32 3, i32 3>
  %sh2 = ashr <4 x i32> %m2, <i32 3, i32 3, i32 3, i32 3>
  %sh3 = ashr <4 x i32> %m3, <i32 3, i32 3, i32 3, i32 3>
  %o0 = trunc <4 x i32> %sh0 to <4 x i16>
  %o1 = trunc <4 x i32> %sh1 to <4 x i16>
  %o2 = trunc <4 x i32> %sh2 to <4 x i16>
  %o3 = trunc <4 x i32> %sh3 to <4 x i16>
  %out0 = shufflevector <4 x i16> %o0, <4 x i16> %o1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %out1 = shufflevector <4 x i16> %o2, <4 x i16> %o3, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i0 = getelementptr inbounds i16, ptr %ip16, i64 %x16_64
  %i8 = getelementptr inbounds i16, ptr %i0, i64 8
  store <8 x i16> %out0, ptr %i0, align 2
  store <8 x i16> %out1, ptr %i8, align 2
  ; Row y+1: 4 tbl + 4 usmmla
  %a0b = shufflevector <16 x i8> %raw0b, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a1b = shufflevector <16 x i8> %raw0b, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %a2b = shufflevector <16 x i8> %raw1b, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a3b = shufflevector <16 x i8> %raw1b, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %m0b = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a0b, <16 x i8> %b_mat)
  %m1b = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a1b, <16 x i8> %b_mat)
  %m2b = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a2b, <16 x i8> %b_mat)
  %m3b = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %a3b, <16 x i8> %b_mat)
  %sh0b = ashr <4 x i32> %m0b, <i32 3, i32 3, i32 3, i32 3>
  %sh1b = ashr <4 x i32> %m1b, <i32 3, i32 3, i32 3, i32 3>
  %sh2b = ashr <4 x i32> %m2b, <i32 3, i32 3, i32 3, i32 3>
  %sh3b = ashr <4 x i32> %m3b, <i32 3, i32 3, i32 3, i32 3>
  %o0b = trunc <4 x i32> %sh0b to <4 x i16>
  %o1b = trunc <4 x i32> %sh1b to <4 x i16>
  %o2b = trunc <4 x i32> %sh2b to <4 x i16>
  %o3b = trunc <4 x i32> %sh3b to <4 x i16>
  %out0b = shufflevector <4 x i16> %o0b, <4 x i16> %o1b, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %out1b = shufflevector <4 x i16> %o2b, <4 x i16> %o3b, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %i0b = getelementptr inbounds i16, ptr %ip16_r1, i64 %x16_64
  %i8b = getelementptr inbounds i16, ptr %i0b, i64 8
  store <8 x i16> %out0b, ptr %i0b, align 2
  store <8 x i16> %out1b, ptr %i8b, align 2
  %x16_n = add nuw nsw i32 %x16, 16
  br label %c16_2
r16_2n:
  %sp16_n = getelementptr inbounds i8, ptr %sp16, i64 %ss2_64
  %ip16_n = getelementptr inbounds i16, ptr %ip16, i64 %bw2_64
  %y16_n = add nuw nsw i32 %y16, 2
  br label %r16_2
r16_tail:
  %ytd = icmp sge i32 %y16, %im_h
  br i1 %ytd, label %done, label %c16_t
c16_t:
  %xt = phi i32 [ 0, %r16_tail ], [ %xt_n, %c16_tb ]
  %xtd = icmp sge i32 %xt, %bw
  br i1 %xtd, label %done, label %c16_tb
c16_tb:
  %xt_64 = zext i32 %xt to i64
  %st0 = getelementptr inbounds i8, ptr %sp16, i64 %xt_64
  %st8 = getelementptr inbounds i8, ptr %st0, i64 8
  %traw0 = load volatile <16 x i8>, ptr %st0, align 1
  %traw1 = load volatile <16 x i8>, ptr %st8, align 1
  %ta0 = shufflevector <16 x i8> %traw0, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %ta1 = shufflevector <16 x i8> %traw0, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %ta2 = shufflevector <16 x i8> %traw1, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %ta3 = shufflevector <16 x i8> %traw1, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %tm0 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta0, <16 x i8> %b_mat)
  %tm1 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta1, <16 x i8> %b_mat)
  %tm2 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta2, <16 x i8> %b_mat)
  %tm3 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %ta3, <16 x i8> %b_mat)
  %tsh0 = ashr <4 x i32> %tm0, <i32 3, i32 3, i32 3, i32 3>
  %tsh1 = ashr <4 x i32> %tm1, <i32 3, i32 3, i32 3, i32 3>
  %tsh2 = ashr <4 x i32> %tm2, <i32 3, i32 3, i32 3, i32 3>
  %tsh3 = ashr <4 x i32> %tm3, <i32 3, i32 3, i32 3, i32 3>
  %to0 = trunc <4 x i32> %tsh0 to <4 x i16>
  %to1 = trunc <4 x i32> %tsh1 to <4 x i16>
  %to2 = trunc <4 x i32> %tsh2 to <4 x i16>
  %to3 = trunc <4 x i32> %tsh3 to <4 x i16>
  %tout0 = shufflevector <4 x i16> %to0, <4 x i16> %to1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %tout1 = shufflevector <4 x i16> %to2, <4 x i16> %to3, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %it0 = getelementptr inbounds i16, ptr %ip16, i64 %xt_64
  %it8 = getelementptr inbounds i16, ptr %it0, i64 8
  store <8 x i16> %tout0, ptr %it0, align 2
  store <8 x i16> %tout1, ptr %it8, align 2
  %xt_n = add nuw nsw i32 %xt, 16
  br label %c16_t

; 8-pixel-wide USMMLA: 1 ldr q + 2 tbl.16b + 2 usmmla.4s per 8 pixels!
row8:
  %y8 = phi i32 [ 0, %go ], [ %y8_n, %r8_n ]
  %sp8 = phi ptr [ %src_m3, %go ], [ %sp8_n, %r8_n ]
  %ip8 = phi ptr [ %im_buf, %go ], [ %ip8_n, %r8_n ]
  %yd8 = icmp sge i32 %y8, %im_h
  br i1 %yd8, label %done, label %r8_b
r8_b:
  %r8 = load volatile <16 x i8>, ptr %sp8, align 1
  %q0 = shufflevector <16 x i8> %r8, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %q1 = shufflevector <16 x i8> %r8, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %qm0 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q0, <16 x i8> %b_mat)
  %qm1 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 16388, i32 16388, i32 16388, i32 16388>, <16 x i8> %q1, <16 x i8> %b_mat)
  %qsh0 = ashr <4 x i32> %qm0, <i32 3, i32 3, i32 3, i32 3>
  %qsh1 = ashr <4 x i32> %qm1, <i32 3, i32 3, i32 3, i32 3>
  %qo0 = trunc <4 x i32> %qsh0 to <4 x i16>
  %qo1 = trunc <4 x i32> %qsh1 to <4 x i16>
  %qout = shufflevector <4 x i16> %qo0, <4 x i16> %qo1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %qout, ptr %ip8, align 2
  br label %r8_n
r8_n:
  %sp8_n = getelementptr inbounds i8, ptr %sp8, i64 %ss64
  %ip8_n = getelementptr inbounds i16, ptr %ip8, i64 %bw64
  %y8_n = add nuw nsw i32 %y8, 1
  br label %row8

done:
  ret i32 1
}

; 1D Horizontal 6-tap MC (f0 == 0 && f7 == 0, bw >= 8):
; Writes clamp(((sum + 4) >> 3 + 8) >> 4, 0, 255) as u8 into dst.
define i32 @avm_mc_h_6tap_i8mm(ptr %src_m3, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %xf) {
entry:
  %f8_16 = load <8 x i16>, ptr %xf, align 2
  %f0 = extractelement <8 x i16> %f8_16, i64 0
  %f7 = extractelement <8 x i16> %f8_16, i64 7
  %z07 = or i16 %f0, %f7
  %is6 = icmp eq i16 %z07, 0
  %ge8 = icmp sge i32 %bw, 8
  %ok = and i1 %is6, %ge8
  br i1 %ok, label %go, label %fallback

fallback:
  ret i32 0

go:
  %f8_8 = trunc <8 x i16> %f8_16 to <8 x i8>
  %b_mat = shufflevector <8 x i8> %f8_8, <8 x i8> zeroinitializer, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 8, i32 8, i32 8, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 8>
  %ss64 = sext i32 %src_stride to i64
  %ds64 = sext i32 %dst_stride to i64
  %ge16 = icmp sge i32 %bw, 16
  br i1 %ge16, label %row16, label %row8

row16:
  %y16 = phi i32 [ 0, %go ], [ %y16_n, %r16_n ]
  %sp16 = phi ptr [ %src_m3, %go ], [ %sp16_n, %r16_n ]
  %dp16 = phi ptr [ %dst, %go ], [ %dp16_n, %r16_n ]
  %yd16 = icmp sge i32 %y16, %bh
  br i1 %yd16, label %done, label %c16
c16:
  %x16 = phi i32 [ 0, %row16 ], [ %x16_n, %c16_b ]
  %xd16 = icmp sge i32 %x16, %bw
  br i1 %xd16, label %r16_n, label %c16_b
c16_b:
  %x16_64 = zext i32 %x16 to i64
  %s0 = getelementptr inbounds i8, ptr %sp16, i64 %x16_64
  %s8 = getelementptr inbounds i8, ptr %s0, i64 8
  %raw0 = load volatile <16 x i8>, ptr %s0, align 1
  %raw1 = load volatile <16 x i8>, ptr %s8, align 1
  %a0 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a1 = shufflevector <16 x i8> %raw0, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %a2 = shufflevector <16 x i8> %raw1, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %a3 = shufflevector <16 x i8> %raw1, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %m0 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i8> %a0, <16 x i8> %b_mat)
  %m1 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i8> %a1, <16 x i8> %b_mat)
  %m2 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i8> %a2, <16 x i8> %b_mat)
  %m3 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i8> %a3, <16 x i8> %b_mat)
  %s8_0 = shufflevector <4 x i32> %m0, <4 x i32> %m1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %s8_1 = shufflevector <4 x i32> %m2, <4 x i32> %m3, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %sh0_0 = ashr <8 x i32> %s8_0, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %sh0_1 = ashr <8 x i32> %s8_1, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %r1_0 = add nsw <8 x i32> %sh0_0, <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %r1_1 = add nsw <8 x i32> %sh0_1, <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %sh1_0 = ashr <8 x i32> %r1_0, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %sh1_1 = ashr <8 x i32> %r1_1, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %t0 = trunc <8 x i32> %sh1_0 to <8 x i16>
  %t1 = trunc <8 x i32> %sh1_1 to <8 x i16>
  %c0_0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t0, <8 x i16> zeroinitializer)
  %c1_0 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %c0_1 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %t1, <8 x i16> zeroinitializer)
  %c1_1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %c0_1, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %o8_0 = trunc <8 x i16> %c1_0 to <8 x i8>
  %o8_1 = trunc <8 x i16> %c1_1 to <8 x i8>
  %o16 = shufflevector <8 x i8> %o8_0, <8 x i8> %o8_1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %dp = getelementptr inbounds i8, ptr %dp16, i64 %x16_64
  store <16 x i8> %o16, ptr %dp, align 1
  %x16_n = add nuw nsw i32 %x16, 16
  br label %c16
r16_n:
  %sp16_n = getelementptr inbounds i8, ptr %sp16, i64 %ss64
  %dp16_n = getelementptr inbounds i8, ptr %dp16, i64 %ds64
  %y16_n = add nuw nsw i32 %y16, 1
  br label %row16

row8:
  %y8 = phi i32 [ 0, %go ], [ %y8_n, %r8_n ]
  %sp8 = phi ptr [ %src_m3, %go ], [ %sp8_n, %r8_n ]
  %dp8 = phi ptr [ %dst, %go ], [ %dp8_n, %r8_n ]
  %yd8 = icmp sge i32 %y8, %bh
  br i1 %yd8, label %done, label %r8_b
r8_b:
  %r8 = load volatile <16 x i8>, ptr %sp8, align 1
  %q0 = shufflevector <16 x i8> %r8, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  %q1 = shufflevector <16 x i8> %r8, <16 x i8> poison, <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %qm0 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i8> %q0, <16 x i8> %b_mat)
  %qm1 = call <4 x i32> @llvm.aarch64.neon.usmmla.v4i32.v16i8(<4 x i32> <i32 4, i32 4, i32 4, i32 4>, <16 x i8> %q1, <16 x i8> %b_mat)
  %qs8 = shufflevector <4 x i32> %qm0, <4 x i32> %qm1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %qsh0 = ashr <8 x i32> %qs8, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %qr1 = add nsw <8 x i32> %qsh0, <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %qsh1 = ashr <8 x i32> %qr1, <i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4, i32 4>
  %qt = trunc <8 x i32> %qsh1 to <8 x i16>
  %qc0 = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %qt, <8 x i16> zeroinitializer)
  %qc1 = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %qc0, <8 x i16> <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>)
  %qout = trunc <8 x i16> %qc1 to <8 x i8>
  store <8 x i8> %qout, ptr %dp8, align 1
  br label %r8_n
r8_n:
  %sp8_n = getelementptr inbounds i8, ptr %sp8, i64 %ss64
  %dp8_n = getelementptr inbounds i8, ptr %dp8, i64 %ds64
  %y8_n = add nuw nsw i32 %y8, 1
  br label %row8

done:
  ret i32 1
}
