; ============================================================================
; IronAV2 — Portable Fallback Stub for I8MM Horizontal MC (x86_64 / WASM)
; ============================================================================
; Returns 0 so callers use the portable usdot/SIMD horizontal MC path.
; ============================================================================

define i32 @avm_mc_2d_h_6tap_i8mm(ptr %src_m3, i32 %src_stride, ptr %im_buf, i32 %bw, i32 %im_h, ptr %xf) {
  ret i32 0
}

define i32 @avm_mc_h_6tap_i8mm(ptr %src_m3, i32 %src_stride, ptr %dst, i32 %dst_stride, i32 %bw, i32 %bh, ptr %xf) {
  ret i32 0
}
