; IronAV2 — Pure LLVM 23 IR Metal GPU Runtime Stub (for WASM / non-Metal targets)

define i32 @ironav2_metal_me_prepare(ptr %src, ptr %ref0, ptr %ref1, i32 %w, i32 %h) {
entry:
  ret i32 0
}

define i32 @ironav2_metal_me_lookup(ptr %ref_ptr, i32 %x, i32 %y, ptr %out_mvx, ptr %out_mvy) {
entry:
  ret i32 0
}

define void @ironav2_metal_me_clear() {
entry:
  ret void
}

define i32 @ironav2_metal_cdef_plane(ptr %buf, i32 %w, i32 %h, i32 %s) {
entry:
  ret i32 0
}

define i32 @ironav2_metal_cdef_2planes(ptr %buf0, ptr %buf1, i32 %w, i32 %h, i32 %s0, i32 %s1) {
entry:
  ret i32 0
}

define i32 @ironav2_metal_me_prepare_pair(ptr %src0, ptr %r0a, ptr %r0b, ptr %src1, ptr %r1a, ptr %r1b, i32 %w, i32 %h) {
entry:
  ret i32 0
}

define i32 @ironav2_metal_me_lookup_sr(ptr %src_ptr, ptr %ref_ptr, i32 %x, i32 %y, ptr %out_mvx, ptr %out_mvy) {
entry:
  ret i32 0
}

define i64 @ironav2_metal_get_dispatches() {
entry:
  ret i64 0
}

define void @ironav2_metal_warmup() {
entry:
  ret void
}
