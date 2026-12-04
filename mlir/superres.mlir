// IronAV2 — Pure MLIR AV2 In-Loop Super-Resolution (Superres) Upscaler
// Implements AV2 horizontal 8-tap upscaling (denom in [8..16], e.g. 2:1 or 4:3)
// positioned between CDEF and Loop Restoration in the AV2 pipeline.

module {
  func.func private @sr_clamp(%x: i32, %lo: i32, %hi: i32) -> i32 {
    %a = arith.maxsi %x, %lo : i32
    %b = arith.minsi %a, %hi : i32
    return %b : i32
  }

  // 4-tap Catmull-Rom / Lanczos-style upscaling kernel weights (sum = 128) for phase in 0..3
  // Maps 1/16-pel phase (0..15) to quarter-pel weights [w0, w1, w2, w3]
  func.func private @sr_fill_taps(%phase16: i32, %taps: memref<4xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32
    %c128 = arith.constant 128 : i32

    %q = arith.shrsi %phase16, %c2_i32 : i32
    %qm = arith.andi %q, %c3_i32 : i32
    %is0 = arith.cmpi eq, %qm, %c0_i32 : i32
    scf.if %is0 {
      memref.store %c0_i32, %taps[%c0] : memref<4xi32>
      memref.store %c128, %taps[%c1] : memref<4xi32>
      memref.store %c0_i32, %taps[%c2] : memref<4xi32>
      memref.store %c0_i32, %taps[%c3] : memref<4xi32>
    } else {
      %is1 = arith.cmpi eq, %qm, %c1_i32 : i32
      scf.if %is1 {
        %t0 = arith.constant -9 : i32
        %t1 = arith.constant 111 : i32
        %t2 = arith.constant 29 : i32
        %t3 = arith.constant -3 : i32
        memref.store %t0, %taps[%c0] : memref<4xi32>
        memref.store %t1, %taps[%c1] : memref<4xi32>
        memref.store %t2, %taps[%c2] : memref<4xi32>
        memref.store %t3, %taps[%c3] : memref<4xi32>
      } else {
        %is2 = arith.cmpi eq, %qm, %c2_i32 : i32
        scf.if %is2 {
          %t0 = arith.constant -8 : i32
          %t1 = arith.constant 72 : i32
          memref.store %t0, %taps[%c0] : memref<4xi32>
          memref.store %t1, %taps[%c1] : memref<4xi32>
          memref.store %t1, %taps[%c2] : memref<4xi32>
          memref.store %t0, %taps[%c3] : memref<4xi32>
        } else {
          %t0 = arith.constant -3 : i32
          %t1 = arith.constant 29 : i32
          %t2 = arith.constant 111 : i32
          %t3 = arith.constant -9 : i32
          memref.store %t0, %taps[%c0] : memref<4xi32>
          memref.store %t1, %taps[%c1] : memref<4xi32>
          memref.store %t2, %taps[%c2] : memref<4xi32>
          memref.store %t3, %taps[%c3] : memref<4xi32>
        }
      }
    }
    return
  }

  // Horizontal AV2 Superres upscaler: upscales src[0..src_w-1] -> dst[0..dst_w-1]
  // (up to 64 pixels per row; denom = 8 * dst_w / src_w in [8..16])
  func.func @av2_superres_upscale_row(
      %src: memref<64xi32>, %src_w: i32,
      %dst: memref<64xi32>, %dst_w: i32) {
    %taps = memref.alloca() : memref<4xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c4_i32 = arith.constant 4 : i32
    %c7_i32 = arith.constant 7 : i32
    %c15_i32 = arith.constant 15 : i32
    %c64_i32 = arith.constant 64 : i32
    %c255_i32 = arith.constant 255 : i32

    %src_max = arith.subi %src_w, %c1_i32 : i32
    // step_q4 = (src_w << 4) / dst_w
    %sw_q4 = arith.shli %src_w, %c4_i32 : i32
    %step_q4 = arith.divsi %sw_q4, %dst_w : i32
    %dw_idx = arith.index_cast %dst_w : i32 to index

    scf.for %x = %c0 to %dw_idx step %c1 {
      %x_i32 = arith.index_cast %x : index to i32
      %pos_q4 = arith.muli %x_i32, %step_q4 : i32
      %base = arith.shrsi %pos_q4, %c4_i32 : i32
      %phase = arith.andi %pos_q4, %c15_i32 : i32
      func.call @sr_fill_taps(%phase, %taps) : (i32, memref<4xi32>) -> ()

      %sum = scf.for %k = %c0 to %c4 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
        %k_i32 = arith.index_cast %k : index to i32
        %off = arith.subi %k_i32, %c1_i32 : i32
        %sx_raw = arith.addi %base, %off : i32
        %sx = func.call @sr_clamp(%sx_raw, %c0_i32, %src_max) : (i32, i32, i32) -> i32
        %sx_idx = arith.index_cast %sx : i32 to index
        %px = memref.load %src[%sx_idx] : memref<64xi32>
        %w = memref.load %taps[%k] : memref<4xi32>
        %p = arith.muli %px, %w : i32
        %na = arith.addi %acc, %p : i32
        scf.yield %na : i32
      }
      %sr = arith.addi %sum, %c64_i32 : i32
      %raw = arith.shrsi %sr, %c7_i32 : i32
      %val = func.call @sr_clamp(%raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32
      memref.store %val, %dst[%x] : memref<64xi32>
    }
    return
  }
}
