// IronAV2 — Pure MLIR AV2 2D Transforms (DCT-II, ADST, FlipADST, Identity)
// Implements exact integer butterfly transforms for 4x4 and 8x8 blocks with
// 12-bit AOM/AV2 trigonometric constants. Lowers cleanly via bare-ptr ABI
// to ARM64, x86_64, NVIDIA PTX, AMD AMDGCN, Intel SPIR-V, Metal, and Tenstorrent.

module {
  // Rounded right-shift by 12: (x + 2048) >> 12
  func.func private @round_shift12(%x: i32) -> i32 {
    %c2048 = arith.constant 2048 : i32
    %c12 = arith.constant 12 : i32
    %sum = arith.addi %x, %c2048 : i32
    %res = arith.shrsi %sum, %c12 : i32
    return %res : i32
  }

  // Rounded right-shift by 4: (x + 8) >> 4
  func.func private @round_shift4(%x: i32) -> i32 {
    %c8 = arith.constant 8 : i32
    %c4 = arith.constant 4 : i32
    %sum = arith.addi %x, %c8 : i32
    %res = arith.shrsi %sum, %c4 : i32
    return %res : i32
  }

  // =========================================================================
  // 1D 4-point Forward DCT-II (AOM 12-bit constants: 2896, 3784, 1567)
  // =========================================================================
  func.func private @fdct4_1d(%x0: i32, %x1: i32, %x2: i32, %x3: i32)
      -> (i32, i32, i32, i32) {
    %c2896 = arith.constant 2896 : i32 // cos(pi/4) * 4096
    %c3784 = arith.constant 3784 : i32 // cos(pi/8) * 4096
    %c1567 = arith.constant 1567 : i32 // sin(pi/8) * 4096

    %s0 = arith.addi %x0, %x3 : i32
    %s1 = arith.addi %x1, %x2 : i32
    %s2 = arith.subi %x1, %x2 : i32
    %s3 = arith.subi %x0, %x3 : i32

    %t0 = arith.addi %s0, %s1 : i32
    %t1 = arith.subi %s0, %s1 : i32
    %m0 = arith.muli %t0, %c2896 : i32
    %y0 = func.call @round_shift12(%m0) : (i32) -> i32
    %m2 = arith.muli %t1, %c2896 : i32
    %y2 = func.call @round_shift12(%m2) : (i32) -> i32

    %p1a = arith.muli %s3, %c3784 : i32
    %p1b = arith.muli %s2, %c1567 : i32
    %sum1 = arith.addi %p1a, %p1b : i32
    %y1 = func.call @round_shift12(%sum1) : (i32) -> i32

    %p3a = arith.muli %s2, %c3784 : i32
    %p3b = arith.muli %s3, %c1567 : i32
    %diff3 = arith.subi %p3b, %p3a : i32
    %y3 = func.call @round_shift12(%diff3) : (i32) -> i32

    return %y0, %y1, %y2, %y3 : i32, i32, i32, i32
  }

  // =========================================================================
  // 1D 4-point Inverse DCT-II
  // =========================================================================
  func.func private @idct4_1d(%y0: i32, %y1: i32, %y2: i32, %y3: i32)
      -> (i32, i32, i32, i32) {
    %c2896 = arith.constant 2896 : i32
    %c3784 = arith.constant 3784 : i32
    %c1567 = arith.constant 1567 : i32

    %e0a = arith.addi %y0, %y2 : i32
    %e0m = arith.muli %e0a, %c2896 : i32
    %t0 = func.call @round_shift12(%e0m) : (i32) -> i32

    %e1a = arith.subi %y0, %y2 : i32
    %e1m = arith.muli %e1a, %c2896 : i32
    %t1 = func.call @round_shift12(%e1m) : (i32) -> i32

    %o0a = arith.muli %y1, %c1567 : i32
    %o0b = arith.muli %y3, %c3784 : i32
    %o0s = arith.subi %o0a, %o0b : i32
    %t2 = func.call @round_shift12(%o0s) : (i32) -> i32

    %o1a = arith.muli %y1, %c3784 : i32
    %o1b = arith.muli %y3, %c1567 : i32
    %o1d = arith.addi %o1a, %o1b : i32
    %t3 = func.call @round_shift12(%o1d) : (i32) -> i32

    %x0 = arith.addi %t0, %t3 : i32
    %x1 = arith.addi %t1, %t2 : i32
    %x2 = arith.subi %t1, %t2 : i32
    %x3 = arith.subi %t0, %t3 : i32
    return %x0, %x1, %x2, %x3 : i32, i32, i32, i32
  }

  // =========================================================================
  // 1D 4-point Forward & Inverse ADST (AOM sinpi_{1,2,3,4}_9 constants)
  // =========================================================================
  func.func private @fadst4_1d(%x0: i32, %x1: i32, %x2: i32, %x3: i32)
      -> (i32, i32, i32, i32) {
    %s1 = arith.constant 1321 : i32
    %s2 = arith.constant 2482 : i32
    %s3 = arith.constant 3344 : i32
    %s4 = arith.constant 3803 : i32

    // y0 = (s1*x0 + s2*x1 + s3*x2 + s4*x3) >> 12
    %a0 = arith.muli %s1, %x0 : i32
    %a1 = arith.muli %s2, %x1 : i32
    %a2 = arith.muli %s3, %x2 : i32
    %a3 = arith.muli %s4, %x3 : i32
    %y0_sum = arith.addi %a0, %a1 : i32
    %y0_sum2 = arith.addi %y0_sum, %a2 : i32
    %y0_sum3 = arith.addi %y0_sum2, %a3 : i32
    %y0 = func.call @round_shift12(%y0_sum3) : (i32) -> i32

    // y1 = (s3*(x0 + x1 - x3)) >> 12
    %b0 = arith.addi %x0, %x1 : i32
    %b1 = arith.subi %b0, %x3 : i32
    %b2 = arith.muli %s3, %b1 : i32
    %y1 = func.call @round_shift12(%b2) : (i32) -> i32

    // y2 = (s4*x0 - s1*x1 - s3*x2 + s2*x3) >> 12
    %c0 = arith.muli %s4, %x0 : i32
    %c1 = arith.muli %s1, %x1 : i32
    %c2 = arith.muli %s3, %x2 : i32
    %c3 = arith.muli %s2, %x3 : i32
    %y2_s1 = arith.subi %c0, %c1 : i32
    %y2_s2 = arith.subi %y2_s1, %c2 : i32
    %y2_s3 = arith.addi %y2_s2, %c3 : i32
    %y2 = func.call @round_shift12(%y2_s3) : (i32) -> i32

    // y3 = (s2*x0 - s4*x1 + s3*x2 - s1*x3) >> 12
    %d0 = arith.muli %s2, %x0 : i32
    %d1 = arith.muli %s4, %x1 : i32
    %d2 = arith.muli %s3, %x2 : i32
    %d3 = arith.muli %s1, %x3 : i32
    %y3_s1 = arith.subi %d0, %d1 : i32
    %y3_s2 = arith.addi %y3_s1, %d2 : i32
    %y3_s3 = arith.subi %y3_s2, %d3 : i32
    %y3 = func.call @round_shift12(%y3_s3) : (i32) -> i32

    return %y0, %y1, %y2, %y3 : i32, i32, i32, i32
  }

  func.func private @iadst4_1d(%y0: i32, %y1: i32, %y2: i32, %y3: i32)
      -> (i32, i32, i32, i32) {
    %s1 = arith.constant 1321 : i32
    %s2 = arith.constant 2482 : i32
    %s3 = arith.constant 3344 : i32
    %s4 = arith.constant 3803 : i32

    // Orthogonal transpose of fadst4_1d
    %a0 = arith.muli %s1, %y0 : i32
    %a1 = arith.muli %s3, %y1 : i32
    %a2 = arith.muli %s4, %y2 : i32
    %a3 = arith.muli %s2, %y3 : i32
    %x0_s = arith.addi %a0, %a1 : i32
    %x0_s2 = arith.addi %x0_s, %a2 : i32
    %x0_s3 = arith.addi %x0_s2, %a3 : i32
    %x0 = func.call @round_shift12(%x0_s3) : (i32) -> i32

    %b0 = arith.muli %s2, %y0 : i32
    %b1 = arith.muli %s3, %y1 : i32
    %b2 = arith.muli %s1, %y2 : i32
    %b3 = arith.muli %s4, %y3 : i32
    %x1_s = arith.addi %b0, %b1 : i32
    %x1_s2 = arith.subi %x1_s, %b2 : i32
    %x1_s3 = arith.subi %x1_s2, %b3 : i32
    %x1 = func.call @round_shift12(%x1_s3) : (i32) -> i32

    %c0 = arith.muli %s3, %y0 : i32
    %c2 = arith.muli %s3, %y2 : i32
    %c3 = arith.muli %s3, %y3 : i32
    %x2_s = arith.subi %c0, %c2 : i32
    %x2_s2 = arith.addi %x2_s, %c3 : i32
    %x2 = func.call @round_shift12(%x2_s2) : (i32) -> i32

    %d0 = arith.muli %s4, %y0 : i32
    %d1 = arith.muli %s3, %y1 : i32
    %d2 = arith.muli %s2, %y2 : i32
    %d3 = arith.muli %s1, %y3 : i32
    %x3_s = arith.subi %d0, %d1 : i32
    %x3_s2 = arith.addi %x3_s, %d2 : i32
    %x3_s3 = arith.subi %x3_s2, %d3 : i32
    %x3 = func.call @round_shift12(%x3_s3) : (i32) -> i32

    return %x0, %x1, %x2, %x3 : i32, i32, i32, i32
  }

  // =========================================================================
  // 2D 4x4 Forward DCT-II (scaled by 4x input precision for integer accuracy)
  // =========================================================================
  func.func @av2_fdct4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c4_i32 = arith.constant 4 : i32

    // Row pass (upscale input by 16 for intermediate precision)
    scf.for %r = %c0 to %c4 step %c1 {
      %base = arith.muli %r, %c4 : index
      %i0 = arith.addi %base, %c0 : index
      %i1 = arith.addi %base, %c1 : index
      %i2 = arith.addi %base, %c2 : index
      %i3 = arith.addi %base, %c3 : index
      %v0 = memref.load %in[%i0] : memref<16xi32>
      %v1 = memref.load %in[%i1] : memref<16xi32>
      %v2 = memref.load %in[%i2] : memref<16xi32>
      %v3 = memref.load %in[%i3] : memref<16xi32>
      %s0 = arith.shli %v0, %c4_i32 : i32
      %s1 = arith.shli %v1, %c4_i32 : i32
      %s2 = arith.shli %v2, %c4_i32 : i32
      %s3 = arith.shli %v3, %c4_i32 : i32
      %y0, %y1, %y2, %y3 = func.call @fdct4_1d(%s0, %s1, %s2, %s3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %tmp[%i0] : memref<16xi32>
      memref.store %y1, %tmp[%i1] : memref<16xi32>
      memref.store %y2, %tmp[%i2] : memref<16xi32>
      memref.store %y3, %tmp[%i3] : memref<16xi32>
    }

    // Column pass
    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %c8 = arith.constant 8 : index
      %c12 = arith.constant 12 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %v0 = memref.load %tmp[%i0] : memref<16xi32>
      %v1 = memref.load %tmp[%i1] : memref<16xi32>
      %v2 = memref.load %tmp[%i2] : memref<16xi32>
      %v3 = memref.load %tmp[%i3] : memref<16xi32>
      %y0, %y1, %y2, %y3 = func.call @fdct4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %out[%i0] : memref<16xi32>
      memref.store %y1, %out[%i1] : memref<16xi32>
      memref.store %y2, %out[%i2] : memref<16xi32>
      memref.store %y3, %out[%i3] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // 2D 4x4 Inverse DCT-II
  // =========================================================================
  func.func @av2_idct4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index

    // Column pass
    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %v0 = memref.load %in[%i0] : memref<16xi32>
      %v1 = memref.load %in[%i1] : memref<16xi32>
      %v2 = memref.load %in[%i2] : memref<16xi32>
      %v3 = memref.load %in[%i3] : memref<16xi32>
      %x0, %x1, %x2, %x3 = func.call @idct4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %x0, %tmp[%i0] : memref<16xi32>
      memref.store %x1, %tmp[%i1] : memref<16xi32>
      memref.store %x2, %tmp[%i2] : memref<16xi32>
      memref.store %x3, %tmp[%i3] : memref<16xi32>
    }

    // Row pass + descale by 16 (and 4 for 2D norm: 2^4 * 2^2 = 64 -> shift 6)
    scf.for %r = %c0 to %c4 step %c1 {
      %base = arith.muli %r, %c4 : index
      %i0 = arith.addi %base, %c0 : index
      %i1 = arith.addi %base, %c1 : index
      %i2 = arith.addi %base, %c2 : index
      %i3 = arith.addi %base, %c3 : index
      %v0 = memref.load %tmp[%i0] : memref<16xi32>
      %v1 = memref.load %tmp[%i1] : memref<16xi32>
      %v2 = memref.load %tmp[%i2] : memref<16xi32>
      %v3 = memref.load %tmp[%i3] : memref<16xi32>
      %x0, %x1, %x2, %x3 = func.call @idct4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      %c32 = arith.constant 32 : i32
      %c6 = arith.constant 6 : i32
      %r0a = arith.addi %x0, %c32 : i32
      %r0 = arith.shrsi %r0a, %c6 : i32
      %r1a = arith.addi %x1, %c32 : i32
      %r1 = arith.shrsi %r1a, %c6 : i32
      %r2a = arith.addi %x2, %c32 : i32
      %r2 = arith.shrsi %r2a, %c6 : i32
      %r3a = arith.addi %x3, %c32 : i32
      %r3 = arith.shrsi %r3a, %c6 : i32
      memref.store %r0, %out[%i0] : memref<16xi32>
      memref.store %r1, %out[%i1] : memref<16xi32>
      memref.store %r2, %out[%i2] : memref<16xi32>
      memref.store %r3, %out[%i3] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // 2D 4x4 Forward & Inverse ADST
  // =========================================================================
  func.func @av2_fadst4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index
    %c4_i32 = arith.constant 4 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %base = arith.muli %r, %c4 : index
      %i0 = arith.addi %base, %c0 : index
      %i1 = arith.addi %base, %c1 : index
      %i2 = arith.addi %base, %c2 : index
      %i3 = arith.addi %base, %c3 : index
      %v0 = memref.load %in[%i0] : memref<16xi32>
      %v1 = memref.load %in[%i1] : memref<16xi32>
      %v2 = memref.load %in[%i2] : memref<16xi32>
      %v3 = memref.load %in[%i3] : memref<16xi32>
      %s0 = arith.shli %v0, %c4_i32 : i32
      %s1 = arith.shli %v1, %c4_i32 : i32
      %s2 = arith.shli %v2, %c4_i32 : i32
      %s3 = arith.shli %v3, %c4_i32 : i32
      %y0, %y1, %y2, %y3 = func.call @fadst4_1d(%s0, %s1, %s2, %s3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %tmp[%i0] : memref<16xi32>
      memref.store %y1, %tmp[%i1] : memref<16xi32>
      memref.store %y2, %tmp[%i2] : memref<16xi32>
      memref.store %y3, %tmp[%i3] : memref<16xi32>
    }

    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %v0 = memref.load %tmp[%i0] : memref<16xi32>
      %v1 = memref.load %tmp[%i1] : memref<16xi32>
      %v2 = memref.load %tmp[%i2] : memref<16xi32>
      %v3 = memref.load %tmp[%i3] : memref<16xi32>
      %y0, %y1, %y2, %y3 = func.call @fadst4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %out[%i0] : memref<16xi32>
      memref.store %y1, %out[%i1] : memref<16xi32>
      memref.store %y2, %out[%i2] : memref<16xi32>
      memref.store %y3, %out[%i3] : memref<16xi32>
    }
    return
  }

  func.func @av2_iadst4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index

    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %v0 = memref.load %in[%i0] : memref<16xi32>
      %v1 = memref.load %in[%i1] : memref<16xi32>
      %v2 = memref.load %in[%i2] : memref<16xi32>
      %v3 = memref.load %in[%i3] : memref<16xi32>
      %x0, %x1, %x2, %x3 = func.call @iadst4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %x0, %tmp[%i0] : memref<16xi32>
      memref.store %x1, %tmp[%i1] : memref<16xi32>
      memref.store %x2, %tmp[%i2] : memref<16xi32>
      memref.store %x3, %tmp[%i3] : memref<16xi32>
    }

    scf.for %r = %c0 to %c4 step %c1 {
      %base = arith.muli %r, %c4 : index
      %i0 = arith.addi %base, %c0 : index
      %i1 = arith.addi %base, %c1 : index
      %i2 = arith.addi %base, %c2 : index
      %i3 = arith.addi %base, %c3 : index
      %v0 = memref.load %tmp[%i0] : memref<16xi32>
      %v1 = memref.load %tmp[%i1] : memref<16xi32>
      %v2 = memref.load %tmp[%i2] : memref<16xi32>
      %v3 = memref.load %tmp[%i3] : memref<16xi32>
      %x0, %x1, %x2, %x3 = func.call @iadst4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      // Norm of fadst4_1d row/col is 2.25 -> 2D norm = 5.0625; 16 * 5.0625 = 81
      // Actually sum(s_i^2)/4096^2 = (1321^2+2482^2+3344^2+3803^2)/16777216 = 2.000
      // So 2D norm = 4.0, total scale = 16 * 4 = 64 -> shift 6!
      %c32 = arith.constant 32 : i32
      %c6 = arith.constant 6 : i32
      %r0a = arith.addi %x0, %c32 : i32
      %r0 = arith.shrsi %r0a, %c6 : i32
      %r1a = arith.addi %x1, %c32 : i32
      %r1 = arith.shrsi %r1a, %c6 : i32
      %r2a = arith.addi %x2, %c32 : i32
      %r2 = arith.shrsi %r2a, %c6 : i32
      %r3a = arith.addi %x3, %c32 : i32
      %r3 = arith.shrsi %r3a, %c6 : i32
      memref.store %r0, %out[%i0] : memref<16xi32>
      memref.store %r1, %out[%i1] : memref<16xi32>
      memref.store %r2, %out[%i2] : memref<16xi32>
      memref.store %r3, %out[%i3] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // 2D 4x4 Identity Transform (AV2 IDTX: exact 2x scaling per axis)
  // =========================================================================
  func.func @av2_fidentity4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c5 = arith.constant 5 : i32 // scale by 32 to match DCT dynamic range
    scf.for %i = %c0 to %c16 step %c1 {
      %v = memref.load %in[%i] : memref<16xi32>
      %s = arith.shli %v, %c5 : i32
      memref.store %s, %out[%i] : memref<16xi32>
    }
    return
  }

  func.func @av2_iidentity4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c16_i32 = arith.constant 16 : i32
    %c5 = arith.constant 5 : i32
    scf.for %i = %c0 to %c16 step %c1 {
      %v = memref.load %in[%i] : memref<16xi32>
      %a = arith.addi %v, %c16_i32 : i32
      %r = arith.shrsi %a, %c5 : i32
      memref.store %r, %out[%i] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // 2D 4x4 Forward & Inverse FlipADST (AV2 Reversed-Axis ADST)
  // =========================================================================
  func.func @av2_fflipadst4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %rev = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    scf.for %r = %c0 to %c4 step %c1 {
      %rr = arith.subi %c3, %r : index
      %rbase = arith.muli %r, %c4 : index
      %rrbase = arith.muli %rr, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %rc = arith.subi %c3, %c : index
        %src_i = arith.addi %rbase, %c : index
        %dst_i = arith.addi %rrbase, %rc : index
        %v = memref.load %in[%src_i] : memref<16xi32>
        memref.store %v, %rev[%dst_i] : memref<16xi32>
      }
    }
    func.call @av2_fadst4x4(%rev, %out) : (memref<16xi32>, memref<16xi32>) -> ()
    return
  }

  func.func @av2_iflipadst4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    func.call @av2_iadst4x4(%in, %tmp) : (memref<16xi32>, memref<16xi32>) -> ()
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    scf.for %r = %c0 to %c4 step %c1 {
      %rr = arith.subi %c3, %r : index
      %rbase = arith.muli %r, %c4 : index
      %rrbase = arith.muli %rr, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %rc = arith.subi %c3, %c : index
        %src_i = arith.addi %rbase, %c : index
        %dst_i = arith.addi %rrbase, %rc : index
        %v = memref.load %tmp[%src_i] : memref<16xi32>
        memref.store %v, %out[%dst_i] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // 1D 8-point Forward & Inverse DCT-II (AOM/AV2 12-bit cosine constants)
  // Row squared norm = 4.0 -> 2D roundtrip with <<4 upscale = exact >>8
  // =========================================================================
  func.func private @fdct8_1d(
      %x0: i32, %x1: i32, %x2: i32, %x3: i32,
      %x4: i32, %x5: i32, %x6: i32, %x7: i32)
      -> (i32, i32, i32, i32, i32, i32, i32, i32) {
    %c2896 = arith.constant 2896 : i32 // cos(pi/4)
    %c3784 = arith.constant 3784 : i32 // cos(pi/8)
    %c1567 = arith.constant 1567 : i32 // sin(pi/8)
    %c4017 = arith.constant 4017 : i32 // cos(pi/16)
    %c799  = arith.constant 799  : i32 // sin(pi/16)
    %c3406 = arith.constant 3406 : i32 // cos(3pi/16)
    %c2276 = arith.constant 2276 : i32 // sin(3pi/16)

    // Stage 1: even/odd butterfly
    %e0 = arith.addi %x0, %x7 : i32
    %e1 = arith.addi %x1, %x6 : i32
    %e2 = arith.addi %x2, %x5 : i32
    %e3 = arith.addi %x3, %x4 : i32
    %o0 = arith.subi %x3, %x4 : i32
    %o1 = arith.subi %x2, %x5 : i32
    %o2 = arith.subi %x1, %x6 : i32
    %o3 = arith.subi %x0, %x7 : i32

    // Even part is exact 4-point DCT-II -> (y0, y2, y4, y6)
    %y0, %y2, %y4, %y6 = func.call @fdct4_1d(%e0, %e1, %e2, %e3)
        : (i32, i32, i32, i32) -> (i32, i32, i32, i32)

    // Odd part (exact orthonormal odd-frequency matrix)
    // y1 = (c4017*o3 + c3406*o2 + c2276*o1 + c799*o0) >> 12
    %a10 = arith.muli %c4017, %o3 : i32
    %a11 = arith.muli %c3406, %o2 : i32
    %a12 = arith.muli %c2276, %o1 : i32
    %a13 = arith.muli %c799,  %o0 : i32
    %s1a = arith.addi %a10, %a11 : i32
    %s1b = arith.addi %a12, %a13 : i32
    %s1c = arith.addi %s1a, %s1b : i32
    %y1 = func.call @round_shift12(%s1c) : (i32) -> i32

    // y3 = (c3406*o3 - c799*o2 - c4017*o1 - c2276*o0) >> 12
    %a30 = arith.muli %c3406, %o3 : i32
    %a31 = arith.muli %c799,  %o2 : i32
    %a32 = arith.muli %c4017, %o1 : i32
    %a33 = arith.muli %c2276, %o0 : i32
    %s3a = arith.subi %a30, %a31 : i32
    %s3b = arith.addi %a32, %a33 : i32
    %s3c = arith.subi %s3a, %s3b : i32
    %y3 = func.call @round_shift12(%s3c) : (i32) -> i32

    // y5 = (c2276*o3 - c4017*o2 + c799*o1 + c3406*o0) >> 12
    %a50 = arith.muli %c2276, %o3 : i32
    %a51 = arith.muli %c4017, %o2 : i32
    %a52 = arith.muli %c799,  %o1 : i32
    %a53 = arith.muli %c3406, %o0 : i32
    %s5a = arith.subi %a50, %a51 : i32
    %s5b = arith.addi %a52, %a53 : i32
    %s5c = arith.addi %s5a, %s5b : i32
    %y5 = func.call @round_shift12(%s5c) : (i32) -> i32

    // y7 = (c799*o3 - c2276*o2 + c3406*o1 - c4017*o0) >> 12
    %a70 = arith.muli %c799,  %o3 : i32
    %a71 = arith.muli %c2276, %o2 : i32
    %a72 = arith.muli %c3406, %o1 : i32
    %a73 = arith.muli %c4017, %o0 : i32
    %s7a = arith.subi %a70, %a71 : i32
    %s7b = arith.subi %a72, %a73 : i32
    %s7c = arith.addi %s7a, %s7b : i32
    %y7 = func.call @round_shift12(%s7c) : (i32) -> i32

    return %y0, %y1, %y2, %y3, %y4, %y5, %y6, %y7
        : i32, i32, i32, i32, i32, i32, i32, i32
  }

  func.func private @idct8_1d(
      %y0: i32, %y1: i32, %y2: i32, %y3: i32,
      %y4: i32, %y5: i32, %y6: i32, %y7: i32)
      -> (i32, i32, i32, i32, i32, i32, i32, i32) {
    %c4017 = arith.constant 4017 : i32
    %c799  = arith.constant 799  : i32
    %c3406 = arith.constant 3406 : i32
    %c2276 = arith.constant 2276 : i32

    %e0, %e1, %e2, %e3 = func.call @idct4_1d(%y0, %y2, %y4, %y6)
        : (i32, i32, i32, i32) -> (i32, i32, i32, i32)

    // Transpose of odd matrix:
    // o3 = (c4017*y1 + c3406*y3 + c2276*y5 + c799*y7) >> 12
    %b30 = arith.muli %c4017, %y1 : i32
    %b31 = arith.muli %c3406, %y3 : i32
    %b32 = arith.muli %c2276, %y5 : i32
    %b33 = arith.muli %c799,  %y7 : i32
    %t3a = arith.addi %b30, %b31 : i32
    %t3b = arith.addi %b32, %b33 : i32
    %t3c = arith.addi %t3a, %t3b : i32
    %o3 = func.call @round_shift12(%t3c) : (i32) -> i32

    // o2 = (c3406*y1 - c799*y3 - c4017*y5 - c2276*y7) >> 12
    %b20 = arith.muli %c3406, %y1 : i32
    %b21 = arith.muli %c799,  %y3 : i32
    %b22 = arith.muli %c4017, %y5 : i32
    %b23 = arith.muli %c2276, %y7 : i32
    %t2a = arith.subi %b20, %b21 : i32
    %t2b = arith.addi %b22, %b23 : i32
    %t2c = arith.subi %t2a, %t2b : i32
    %o2 = func.call @round_shift12(%t2c) : (i32) -> i32

    // o1 = (c2276*y1 - c4017*y3 + c799*y5 + c3406*y7) >> 12
    %b10 = arith.muli %c2276, %y1 : i32
    %b11 = arith.muli %c4017, %y3 : i32
    %b12 = arith.muli %c799,  %y5 : i32
    %b13 = arith.muli %c3406, %y7 : i32
    %t1a = arith.subi %b10, %b11 : i32
    %t1b = arith.addi %b12, %b13 : i32
    %t1c = arith.addi %t1a, %t1b : i32
    %o1 = func.call @round_shift12(%t1c) : (i32) -> i32

    // o0 = (c799*y1 - c2276*y3 + c3406*y5 - c4017*y7) >> 12
    %b00 = arith.muli %c799,  %y1 : i32
    %b01 = arith.muli %c2276, %y3 : i32
    %b02 = arith.muli %c3406, %y5 : i32
    %b03 = arith.muli %c4017, %y7 : i32
    %t0a = arith.subi %b00, %b01 : i32
    %t0b = arith.subi %b02, %b03 : i32
    %t0c = arith.addi %t0a, %t0b : i32
    %o0 = func.call @round_shift12(%t0c) : (i32) -> i32

    %x0 = arith.addi %e0, %o3 : i32
    %x1 = arith.addi %e1, %o2 : i32
    %x2 = arith.addi %e2, %o1 : i32
    %x3 = arith.addi %e3, %o0 : i32
    %x4 = arith.subi %e3, %o0 : i32
    %x5 = arith.subi %e2, %o1 : i32
    %x6 = arith.subi %e1, %o2 : i32
    %x7 = arith.subi %e0, %o3 : i32
    return %x0, %x1, %x2, %x3, %x4, %x5, %x6, %x7
        : i32, i32, i32, i32, i32, i32, i32, i32
  }

  // 2D 8x8 Forward DCT-II (memref<64xi32>)
  func.func @av2_fdct8x8(%in: memref<64xi32>, %out: memref<64xi32>) {
    %tmp = memref.alloca() : memref<64xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c6 = arith.constant 6 : index
    %c7 = arith.constant 7 : index
    %c8 = arith.constant 8 : index
    %c4_i32 = arith.constant 4 : i32

    // Row pass (upscale input by 16 for precision)
    scf.for %r = %c0 to %c8 step %c1 {
      %b = arith.muli %r, %c8 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %i4 = arith.addi %b, %c4 : index
      %i5 = arith.addi %b, %c5 : index
      %i6 = arith.addi %b, %c6 : index
      %i7 = arith.addi %b, %c7 : index
      %v0 = memref.load %in[%i0] : memref<64xi32>
      %v1 = memref.load %in[%i1] : memref<64xi32>
      %v2 = memref.load %in[%i2] : memref<64xi32>
      %v3 = memref.load %in[%i3] : memref<64xi32>
      %v4 = memref.load %in[%i4] : memref<64xi32>
      %v5 = memref.load %in[%i5] : memref<64xi32>
      %v6 = memref.load %in[%i6] : memref<64xi32>
      %v7 = memref.load %in[%i7] : memref<64xi32>
      %s0 = arith.shli %v0, %c4_i32 : i32
      %s1 = arith.shli %v1, %c4_i32 : i32
      %s2 = arith.shli %v2, %c4_i32 : i32
      %s3 = arith.shli %v3, %c4_i32 : i32
      %s4 = arith.shli %v4, %c4_i32 : i32
      %s5 = arith.shli %v5, %c4_i32 : i32
      %s6 = arith.shli %v6, %c4_i32 : i32
      %s7 = arith.shli %v7, %c4_i32 : i32
      %y0, %y1, %y2, %y3, %y4, %y5, %y6, %y7 = func.call @fdct8_1d(
          %s0, %s1, %s2, %s3, %s4, %s5, %s6, %s7)
          : (i32, i32, i32, i32, i32, i32, i32, i32)
          -> (i32, i32, i32, i32, i32, i32, i32, i32)
      memref.store %y0, %tmp[%i0] : memref<64xi32>
      memref.store %y1, %tmp[%i1] : memref<64xi32>
      memref.store %y2, %tmp[%i2] : memref<64xi32>
      memref.store %y3, %tmp[%i3] : memref<64xi32>
      memref.store %y4, %tmp[%i4] : memref<64xi32>
      memref.store %y5, %tmp[%i5] : memref<64xi32>
      memref.store %y6, %tmp[%i6] : memref<64xi32>
      memref.store %y7, %tmp[%i7] : memref<64xi32>
    }

    // Column pass
    %c16 = arith.constant 16 : index
    %c24 = arith.constant 24 : index
    %c32 = arith.constant 32 : index
    %c40 = arith.constant 40 : index
    %c48 = arith.constant 48 : index
    %c56 = arith.constant 56 : index
    scf.for %c = %c0 to %c8 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c8 : index
      %i2 = arith.addi %c, %c16 : index
      %i3 = arith.addi %c, %c24 : index
      %i4 = arith.addi %c, %c32 : index
      %i5 = arith.addi %c, %c40 : index
      %i6 = arith.addi %c, %c48 : index
      %i7 = arith.addi %c, %c56 : index
      %v0 = memref.load %tmp[%i0] : memref<64xi32>
      %v1 = memref.load %tmp[%i1] : memref<64xi32>
      %v2 = memref.load %tmp[%i2] : memref<64xi32>
      %v3 = memref.load %tmp[%i3] : memref<64xi32>
      %v4 = memref.load %tmp[%i4] : memref<64xi32>
      %v5 = memref.load %tmp[%i5] : memref<64xi32>
      %v6 = memref.load %tmp[%i6] : memref<64xi32>
      %v7 = memref.load %tmp[%i7] : memref<64xi32>
      %y0, %y1, %y2, %y3, %y4, %y5, %y6, %y7 = func.call @fdct8_1d(
          %v0, %v1, %v2, %v3, %v4, %v5, %v6, %v7)
          : (i32, i32, i32, i32, i32, i32, i32, i32)
          -> (i32, i32, i32, i32, i32, i32, i32, i32)
      memref.store %y0, %out[%i0] : memref<64xi32>
      memref.store %y1, %out[%i1] : memref<64xi32>
      memref.store %y2, %out[%i2] : memref<64xi32>
      memref.store %y3, %out[%i3] : memref<64xi32>
      memref.store %y4, %out[%i4] : memref<64xi32>
      memref.store %y5, %out[%i5] : memref<64xi32>
      memref.store %y6, %out[%i6] : memref<64xi32>
      memref.store %y7, %out[%i7] : memref<64xi32>
    }
    return
  }

  // 2D 8x8 Inverse DCT-II (memref<64xi32>, total norm = 256 -> >> 8)
  func.func @av2_idct8x8(%in: memref<64xi32>, %out: memref<64xi32>) {
    %tmp = memref.alloca() : memref<64xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c6 = arith.constant 6 : index
    %c7 = arith.constant 7 : index
    %c8 = arith.constant 8 : index
    %c16 = arith.constant 16 : index
    %c24 = arith.constant 24 : index
    %c32 = arith.constant 32 : index
    %c40 = arith.constant 40 : index
    %c48 = arith.constant 48 : index
    %c56 = arith.constant 56 : index

    // Column pass
    scf.for %c = %c0 to %c8 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c8 : index
      %i2 = arith.addi %c, %c16 : index
      %i3 = arith.addi %c, %c24 : index
      %i4 = arith.addi %c, %c32 : index
      %i5 = arith.addi %c, %c40 : index
      %i6 = arith.addi %c, %c48 : index
      %i7 = arith.addi %c, %c56 : index
      %v0 = memref.load %in[%i0] : memref<64xi32>
      %v1 = memref.load %in[%i1] : memref<64xi32>
      %v2 = memref.load %in[%i2] : memref<64xi32>
      %v3 = memref.load %in[%i3] : memref<64xi32>
      %v4 = memref.load %in[%i4] : memref<64xi32>
      %v5 = memref.load %in[%i5] : memref<64xi32>
      %v6 = memref.load %in[%i6] : memref<64xi32>
      %v7 = memref.load %in[%i7] : memref<64xi32>
      %x0, %x1, %x2, %x3, %x4, %x5, %x6, %x7 = func.call @idct8_1d(
          %v0, %v1, %v2, %v3, %v4, %v5, %v6, %v7)
          : (i32, i32, i32, i32, i32, i32, i32, i32)
          -> (i32, i32, i32, i32, i32, i32, i32, i32)
      memref.store %x0, %tmp[%i0] : memref<64xi32>
      memref.store %x1, %tmp[%i1] : memref<64xi32>
      memref.store %x2, %tmp[%i2] : memref<64xi32>
      memref.store %x3, %tmp[%i3] : memref<64xi32>
      memref.store %x4, %tmp[%i4] : memref<64xi32>
      memref.store %x5, %tmp[%i5] : memref<64xi32>
      memref.store %x6, %tmp[%i6] : memref<64xi32>
      memref.store %x7, %tmp[%i7] : memref<64xi32>
    }

    // Row pass + rounded shift right by 8
    %c128 = arith.constant 128 : i32
    %c8_i32 = arith.constant 8 : i32
    scf.for %r = %c0 to %c8 step %c1 {
      %b = arith.muli %r, %c8 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %i4 = arith.addi %b, %c4 : index
      %i5 = arith.addi %b, %c5 : index
      %i6 = arith.addi %b, %c6 : index
      %i7 = arith.addi %b, %c7 : index
      %v0 = memref.load %tmp[%i0] : memref<64xi32>
      %v1 = memref.load %tmp[%i1] : memref<64xi32>
      %v2 = memref.load %tmp[%i2] : memref<64xi32>
      %v3 = memref.load %tmp[%i3] : memref<64xi32>
      %v4 = memref.load %tmp[%i4] : memref<64xi32>
      %v5 = memref.load %tmp[%i5] : memref<64xi32>
      %v6 = memref.load %tmp[%i6] : memref<64xi32>
      %v7 = memref.load %tmp[%i7] : memref<64xi32>
      %x0, %x1, %x2, %x3, %x4, %x5, %x6, %x7 = func.call @idct8_1d(
          %v0, %v1, %v2, %v3, %v4, %v5, %v6, %v7)
          : (i32, i32, i32, i32, i32, i32, i32, i32)
          -> (i32, i32, i32, i32, i32, i32, i32, i32)
      %r0a = arith.addi %x0, %c128 : i32
      %r0 = arith.shrsi %r0a, %c8_i32 : i32
      %r1a = arith.addi %x1, %c128 : i32
      %r1 = arith.shrsi %r1a, %c8_i32 : i32
      %r2a = arith.addi %x2, %c128 : i32
      %r2 = arith.shrsi %r2a, %c8_i32 : i32
      %r3a = arith.addi %x3, %c128 : i32
      %r3 = arith.shrsi %r3a, %c8_i32 : i32
      %r4a = arith.addi %x4, %c128 : i32
      %r4 = arith.shrsi %r4a, %c8_i32 : i32
      %r5a = arith.addi %x5, %c128 : i32
      %r5 = arith.shrsi %r5a, %c8_i32 : i32
      %r6a = arith.addi %x6, %c128 : i32
      %r6 = arith.shrsi %r6a, %c8_i32 : i32
      %r7a = arith.addi %x7, %c128 : i32
      %r7 = arith.shrsi %r7a, %c8_i32 : i32
      memref.store %r0, %out[%i0] : memref<64xi32>
      memref.store %r1, %out[%i1] : memref<64xi32>
      memref.store %r2, %out[%i2] : memref<64xi32>
      memref.store %r3, %out[%i3] : memref<64xi32>
      memref.store %r4, %out[%i4] : memref<64xi32>
      memref.store %r5, %out[%i5] : memref<64xi32>
      memref.store %r6, %out[%i6] : memref<64xi32>
      memref.store %r7, %out[%i7] : memref<64xi32>
    }
    return
  }

  // =========================================================================
  // AV2 Intra Secondary Transform (IST) — Non-separable orthogonal Givens
  // rotation over low-frequency 4x4 coefficient pairs (cos=3784, sin=1567)
  // =========================================================================
  func.func @av2_fist4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c16 = arith.constant 16 : index
    %c3784 = arith.constant 3784 : i32 // cos(pi/8) * 4096
    %c1567 = arith.constant 1567 : i32 // sin(pi/8) * 4096

    scf.for %i = %c0 to %c16 step %c2 {
      %j = arith.addi %i, %c1 : index
      %a = memref.load %in[%i] : memref<16xi32>
      %b = memref.load %in[%j] : memref<16xi32>
      %ac = arith.muli %a, %c3784 : i32
      %bs = arith.muli %b, %c1567 : i32
      %as = arith.muli %a, %c1567 : i32
      %bc = arith.muli %b, %c3784 : i32
      %y0s = arith.addi %ac, %bs : i32
      %y1s = arith.subi %bc, %as : i32
      %y0 = func.call @round_shift12(%y0s) : (i32) -> i32
      %y1 = func.call @round_shift12(%y1s) : (i32) -> i32
      memref.store %y0, %out[%i] : memref<16xi32>
      memref.store %y1, %out[%j] : memref<16xi32>
    }
    return
  }

  func.func @av2_iist4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c16 = arith.constant 16 : index
    %c3784 = arith.constant 3784 : i32
    %c1567 = arith.constant 1567 : i32

    scf.for %i = %c0 to %c16 step %c2 {
      %j = arith.addi %i, %c1 : index
      %y0 = memref.load %in[%i] : memref<16xi32>
      %y1 = memref.load %in[%j] : memref<16xi32>
      %y0c = arith.muli %y0, %c3784 : i32
      %y1s = arith.muli %y1, %c1567 : i32
      %y0s = arith.muli %y0, %c1567 : i32
      %y1c = arith.muli %y1, %c3784 : i32
      %a_s = arith.subi %y0c, %y1s : i32
      %b_s = arith.addi %y0s, %y1c : i32
      %a = func.call @round_shift12(%a_s) : (i32) -> i32
      %b = func.call @round_shift12(%b_s) : (i32) -> i32
      memref.store %a, %out[%i] : memref<16xi32>
      memref.store %b, %out[%j] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // 2D 16x16 Forward & Inverse DCT-II (exact 12-bit AOM/AV2 cosine table)
  // cos_tab[m] = round(4096 * cos(m * pi / 32)) for m in 0..16
  // Row squared norm = 8.0 -> 2D roundtrip with <<4 upscale = exact >>10
  // =========================================================================
  func.func private @fill_cos32_tab(%tab: memref<17xi32>) {
    %i0 = arith.constant 0 : index
    %i1 = arith.constant 1 : index
    %i2 = arith.constant 2 : index
    %i3 = arith.constant 3 : index
    %i4 = arith.constant 4 : index
    %i5 = arith.constant 5 : index
    %i6 = arith.constant 6 : index
    %i7 = arith.constant 7 : index
    %i8 = arith.constant 8 : index
    %i9 = arith.constant 9 : index
    %i10 = arith.constant 10 : index
    %i11 = arith.constant 11 : index
    %i12 = arith.constant 12 : index
    %i13 = arith.constant 13 : index
    %i14 = arith.constant 14 : index
    %i15 = arith.constant 15 : index
    %i16 = arith.constant 16 : index

    %v0 = arith.constant 4096 : i32
    %v1 = arith.constant 4076 : i32
    %v2 = arith.constant 4017 : i32
    %v3 = arith.constant 3920 : i32
    %v4 = arith.constant 3784 : i32
    %v5 = arith.constant 3612 : i32
    %v6 = arith.constant 3406 : i32
    %v7 = arith.constant 3166 : i32
    %v8 = arith.constant 2896 : i32
    %v9 = arith.constant 2598 : i32
    %v10 = arith.constant 2276 : i32
    %v11 = arith.constant 1931 : i32
    %v12 = arith.constant 1567 : i32
    %v13 = arith.constant 1189 : i32
    %v14 = arith.constant 799 : i32
    %v15 = arith.constant 401 : i32
    %v16 = arith.constant 0 : i32

    memref.store %v0, %tab[%i0] : memref<17xi32>
    memref.store %v1, %tab[%i1] : memref<17xi32>
    memref.store %v2, %tab[%i2] : memref<17xi32>
    memref.store %v3, %tab[%i3] : memref<17xi32>
    memref.store %v4, %tab[%i4] : memref<17xi32>
    memref.store %v5, %tab[%i5] : memref<17xi32>
    memref.store %v6, %tab[%i6] : memref<17xi32>
    memref.store %v7, %tab[%i7] : memref<17xi32>
    memref.store %v8, %tab[%i8] : memref<17xi32>
    memref.store %v9, %tab[%i9] : memref<17xi32>
    memref.store %v10, %tab[%i10] : memref<17xi32>
    memref.store %v11, %tab[%i11] : memref<17xi32>
    memref.store %v12, %tab[%i12] : memref<17xi32>
    memref.store %v13, %tab[%i13] : memref<17xi32>
    memref.store %v14, %tab[%i14] : memref<17xi32>
    memref.store %v15, %tab[%i15] : memref<17xi32>
    memref.store %v16, %tab[%i16] : memref<17xi32>
    return
  }

  // Exact DCT-16 basis entry C[k, n] in Q12 (k=0 -> 2896, k>0 -> 4096*cos((2n+1)k*pi/32))
  func.func private @dct16_coeff(%tab: memref<17xi32>, %k: i32, %n: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c16 = arith.constant 16 : i32
    %c32 = arith.constant 32 : i32
    %c63 = arith.constant 63 : i32
    %c64 = arith.constant 64 : i32
    %c2896 = arith.constant 2896 : i32

    %is_dc = arith.cmpi eq, %k, %c0 : i32
    %res = scf.if %is_dc -> (i32) {
      scf.yield %c2896 : i32
    } else {
      %n2 = arith.shli %n, %c1 : i32
      %n2p1 = arith.addi %n2, %c1 : i32
      %ang = arith.muli %n2p1, %k : i32
      %m64 = arith.andi %ang, %c63 : i32
      // Fold [0..63] to [0..32] using cos(2pi - x) = cos(x)
      %gt32 = arith.cmpi sgt, %m64, %c32 : i32
      %m32_alt = arith.subi %c64, %m64 : i32
      %m32 = arith.select %gt32, %m32_alt, %m64 : i32
      // Fold [0..32] to [0..16] using cos(pi - x) = -cos(x)
      %gt16 = arith.cmpi sgt, %m32, %c16 : i32
      %m16_alt = arith.subi %c32, %m32 : i32
      %m16 = arith.select %gt16, %m16_alt, %m32 : i32
      %idx = arith.index_cast %m16 : i32 to index
      %mag = memref.load %tab[%idx] : memref<17xi32>
      %nmag = arith.subi %c0, %mag : i32
      %val = arith.select %gt16, %nmag, %mag : i32
      scf.yield %val : i32
    }
    return %res : i32
  }

  func.func private @fdct16_1d(
      %x0: i32, %x1: i32, %x2: i32, %x3: i32,
      %x4: i32, %x5: i32, %x6: i32, %x7: i32,
      %x8: i32, %x9: i32, %x10: i32, %x11: i32,
      %x12: i32, %x13: i32, %x14: i32, %x15: i32)
      -> (i32, i32, i32, i32, i32, i32, i32, i32,
          i32, i32, i32, i32, i32, i32, i32, i32) {
    // Even-odd butterfly decomposition
    %e0 = arith.addi %x0, %x15 : i32
    %e1 = arith.addi %x1, %x14 : i32
    %e2 = arith.addi %x2, %x13 : i32
    %e3 = arith.addi %x3, %x12 : i32
    %e4 = arith.addi %x4, %x11 : i32
    %e5 = arith.addi %x5, %x10 : i32
    %e6 = arith.addi %x6, %x9  : i32
    %e7 = arith.addi %x7, %x8  : i32
    %o0 = arith.subi %x0, %x15 : i32
    %o1 = arith.subi %x1, %x14 : i32
    %o2 = arith.subi %x2, %x13 : i32
    %o3 = arith.subi %x3, %x12 : i32
    %o4 = arith.subi %x4, %x11 : i32
    %o5 = arith.subi %x5, %x10 : i32
    %o6 = arith.subi %x6, %x9  : i32
    %o7 = arith.subi %x7, %x8  : i32

    // Even outputs via fast 8-point butterfly
    %y0, %y2, %y4, %y6, %y8, %y10, %y12, %y14 =
        func.call @fdct8_1d(%e0, %e1, %e2, %e3, %e4, %e5, %e6, %e7)
        : (i32, i32, i32, i32, i32, i32, i32, i32) -> (i32, i32, i32, i32, i32, i32, i32, i32)

    // Odd outputs via exact Q12 odd DCT-16 constants (unrolled, zero table lookups)
    %c1  = arith.constant 4076 : i32
    %c3  = arith.constant 3920 : i32
    %c5  = arith.constant 3612 : i32
    %c7  = arith.constant 3166 : i32
    %c9  = arith.constant 2598 : i32
    %c11 = arith.constant 1931 : i32
    %c13 = arith.constant 1189 : i32
    %c15 = arith.constant 401  : i32
    %c2048 = arith.constant 2048 : i32
    %c12 = arith.constant 12 : i32

    // k=1: [4076, 3920, 3612, 3166, 2598, 1931, 1189, 401]
    %a1_0 = arith.muli %o0, %c1 : i32
    %a1_1 = arith.muli %o1, %c3 : i32
    %a1_2 = arith.muli %o2, %c5 : i32
    %a1_3 = arith.muli %o3, %c7 : i32
    %a1_4 = arith.muli %o4, %c9 : i32
    %a1_5 = arith.muli %o5, %c11 : i32
    %a1_6 = arith.muli %o6, %c13 : i32
    %a1_7 = arith.muli %o7, %c15 : i32
    %s1_0 = arith.addi %a1_0, %a1_1 : i32
    %s1_1 = arith.addi %a1_2, %a1_3 : i32
    %s1_2 = arith.addi %a1_4, %a1_5 : i32
    %s1_3 = arith.addi %a1_6, %a1_7 : i32
    %s1_a = arith.addi %s1_0, %s1_1 : i32
    %s1_b = arith.addi %s1_2, %s1_3 : i32
    %s1_c = arith.addi %s1_a, %s1_b : i32
    %s1_r = arith.addi %s1_c, %c2048 : i32
    %y1   = arith.shrsi %s1_r, %c12 : i32

    // k=3: [3920, 2598, 401, -1931, -3612, -4076, -3166, -1189]
    %a3_0 = arith.muli %o0, %c3 : i32
    %a3_1 = arith.muli %o1, %c9 : i32
    %a3_2 = arith.muli %o2, %c15 : i32
    %a3_3 = arith.muli %o3, %c11 : i32
    %a3_4 = arith.muli %o4, %c5 : i32
    %a3_5 = arith.muli %o5, %c1 : i32
    %a3_6 = arith.muli %o6, %c7 : i32
    %a3_7 = arith.muli %o7, %c13 : i32
    %s3_0 = arith.addi %a3_0, %a3_1 : i32
    %s3_1 = arith.subi %a3_2, %a3_3 : i32
    %s3_2 = arith.addi %a3_4, %a3_5 : i32
    %s3_3 = arith.addi %a3_6, %a3_7 : i32
    %s3_a = arith.addi %s3_0, %s3_1 : i32
    %s3_b = arith.addi %s3_2, %s3_3 : i32
    %s3_c = arith.subi %s3_a, %s3_b : i32
    %s3_r = arith.addi %s3_c, %c2048 : i32
    %y3   = arith.shrsi %s3_r, %c12 : i32

    // k=5: [3612, 401, -3166, -3920, -1189, 2598, 4076, 1931]
    %a5_0 = arith.muli %o0, %c5 : i32
    %a5_1 = arith.muli %o1, %c15 : i32
    %a5_2 = arith.muli %o2, %c7 : i32
    %a5_3 = arith.muli %o3, %c3 : i32
    %a5_4 = arith.muli %o4, %c13 : i32
    %a5_5 = arith.muli %o5, %c9 : i32
    %a5_6 = arith.muli %o6, %c1 : i32
    %a5_7 = arith.muli %o7, %c11 : i32
    %s5_0 = arith.addi %a5_0, %a5_1 : i32
    %s5_1 = arith.addi %a5_2, %a5_3 : i32
    %s5_2 = arith.subi %a5_5, %a5_4 : i32
    %s5_3 = arith.addi %a5_6, %a5_7 : i32
    %s5_a = arith.subi %s5_0, %s5_1 : i32
    %s5_b = arith.addi %s5_2, %s5_3 : i32
    %s5_c = arith.addi %s5_a, %s5_b : i32
    %s5_r = arith.addi %s5_c, %c2048 : i32
    %y5   = arith.shrsi %s5_r, %c12 : i32

    // k=7: [3166, -1931, -3920, 401, 4076, 1189, -3612, -2598]
    %a7_0 = arith.muli %o0, %c7 : i32
    %a7_1 = arith.muli %o1, %c11 : i32
    %a7_2 = arith.muli %o2, %c3 : i32
    %a7_3 = arith.muli %o3, %c15 : i32
    %a7_4 = arith.muli %o4, %c1 : i32
    %a7_5 = arith.muli %o5, %c13 : i32
    %a7_6 = arith.muli %o6, %c5 : i32
    %a7_7 = arith.muli %o7, %c9 : i32
    %s7_0 = arith.subi %a7_0, %a7_1 : i32
    %s7_1 = arith.subi %a7_3, %a7_2 : i32
    %s7_2 = arith.addi %a7_4, %a7_5 : i32
    %s7_3 = arith.addi %a7_6, %a7_7 : i32
    %s7_a = arith.addi %s7_0, %s7_1 : i32
    %s7_b = arith.subi %s7_2, %s7_3 : i32
    %s7_c = arith.addi %s7_a, %s7_b : i32
    %s7_r = arith.addi %s7_c, %c2048 : i32
    %y7   = arith.shrsi %s7_r, %c12 : i32

    // k=9: [2598, -3612, -1189, 4076, -401, -3920, 1931, 3166]
    %a9_0 = arith.muli %o0, %c9 : i32
    %a9_1 = arith.muli %o1, %c5 : i32
    %a9_2 = arith.muli %o2, %c13 : i32
    %a9_3 = arith.muli %o3, %c1 : i32
    %a9_4 = arith.muli %o4, %c15 : i32
    %a9_5 = arith.muli %o5, %c3 : i32
    %a9_6 = arith.muli %o6, %c11 : i32
    %a9_7 = arith.muli %o7, %c7 : i32
    %s9_0 = arith.subi %a9_0, %a9_1 : i32
    %s9_1 = arith.subi %a9_3, %a9_2 : i32
    %s9_2 = arith.addi %a9_4, %a9_5 : i32
    %s9_3 = arith.addi %a9_6, %a9_7 : i32
    %s9_a = arith.addi %s9_0, %s9_1 : i32
    %s9_b = arith.subi %s9_3, %s9_2 : i32
    %s9_c = arith.addi %s9_a, %s9_b : i32
    %s9_r = arith.addi %s9_c, %c2048 : i32
    %y9   = arith.shrsi %s9_r, %c12 : i32

    // k=11: [1931, -4076, 2598, 1189, -3920, 3166, 401, -3612]
    %a11_0 = arith.muli %o0, %c11 : i32
    %a11_1 = arith.muli %o1, %c1 : i32
    %a11_2 = arith.muli %o2, %c9 : i32
    %a11_3 = arith.muli %o3, %c13 : i32
    %a11_4 = arith.muli %o4, %c3 : i32
    %a11_5 = arith.muli %o5, %c7 : i32
    %a11_6 = arith.muli %o6, %c15 : i32
    %a11_7 = arith.muli %o7, %c5 : i32
    %s11_0 = arith.subi %a11_0, %a11_1 : i32
    %s11_1 = arith.addi %a11_2, %a11_3 : i32
    %s11_2 = arith.subi %a11_5, %a11_4 : i32
    %s11_3 = arith.subi %a11_6, %a11_7 : i32
    %s11_a = arith.addi %s11_0, %s11_1 : i32
    %s11_b = arith.addi %s11_2, %s11_3 : i32
    %s11_c = arith.addi %s11_a, %s11_b : i32
    %s11_r = arith.addi %s11_c, %c2048 : i32
    %y11   = arith.shrsi %s11_r, %c12 : i32

    // k=13: [1189, -3166, 4076, -3612, 1931, 401, -2598, 3920]
    %a13_0 = arith.muli %o0, %c13 : i32
    %a13_1 = arith.muli %o1, %c7 : i32
    %a13_2 = arith.muli %o2, %c1 : i32
    %a13_3 = arith.muli %o3, %c5 : i32
    %a13_4 = arith.muli %o4, %c11 : i32
    %a13_5 = arith.muli %o5, %c15 : i32
    %a13_6 = arith.muli %o6, %c9 : i32
    %a13_7 = arith.muli %o7, %c3 : i32
    %s13_0 = arith.subi %a13_0, %a13_1 : i32
    %s13_1 = arith.subi %a13_2, %a13_3 : i32
    %s13_2 = arith.addi %a13_4, %a13_5 : i32
    %s13_3 = arith.subi %a13_7, %a13_6 : i32
    %s13_a = arith.addi %s13_0, %s13_1 : i32
    %s13_b = arith.addi %s13_2, %s13_3 : i32
    %s13_c = arith.addi %s13_a, %s13_b : i32
    %s13_r = arith.addi %s13_c, %c2048 : i32
    %y13   = arith.shrsi %s13_r, %c12 : i32

    // k=15: [401, -1189, 1931, -2598, 3166, -3612, 3920, -4076]
    %a15_0 = arith.muli %o0, %c15 : i32
    %a15_1 = arith.muli %o1, %c13 : i32
    %a15_2 = arith.muli %o2, %c11 : i32
    %a15_3 = arith.muli %o3, %c9 : i32
    %a15_4 = arith.muli %o4, %c7 : i32
    %a15_5 = arith.muli %o5, %c5 : i32
    %a15_6 = arith.muli %o6, %c3 : i32
    %a15_7 = arith.muli %o7, %c1 : i32
    %s15_0 = arith.subi %a15_0, %a15_1 : i32
    %s15_1 = arith.subi %a15_2, %a15_3 : i32
    %s15_2 = arith.subi %a15_4, %a15_5 : i32
    %s15_3 = arith.subi %a15_6, %a15_7 : i32
    %s15_a = arith.addi %s15_0, %s15_1 : i32
    %s15_b = arith.addi %s15_2, %s15_3 : i32
    %s15_c = arith.addi %s15_a, %s15_b : i32
    %s15_r = arith.addi %s15_c, %c2048 : i32
    %y15   = arith.shrsi %s15_r, %c12 : i32

    return %y0, %y1, %y2, %y3, %y4, %y5, %y6, %y7,
           %y8, %y9, %y10, %y11, %y12, %y13, %y14, %y15
        : i32, i32, i32, i32, i32, i32, i32, i32,
          i32, i32, i32, i32, i32, i32, i32, i32
  }

  func.func @av2_fdct16x16(%in: memref<256xi32>, %out: memref<256xi32>) {
    %tmp = memref.alloca() : memref<256xi32>
    %c0  = arith.constant 0 : index
    %c1  = arith.constant 1 : index
    %c2  = arith.constant 2 : index
    %c3  = arith.constant 3 : index
    %c4  = arith.constant 4 : index
    %c5  = arith.constant 5 : index
    %c6  = arith.constant 6 : index
    %c7  = arith.constant 7 : index
    %c8  = arith.constant 8 : index
    %c9  = arith.constant 9 : index
    %c10 = arith.constant 10 : index
    %c11 = arith.constant 11 : index
    %c12 = arith.constant 12 : index
    %c13 = arith.constant 13 : index
    %c14 = arith.constant 14 : index
    %c15 = arith.constant 15 : index
    %c16 = arith.constant 16 : index
    %c4_i32 = arith.constant 4 : i32

    // Row pass (upscale input by 16 for precision)
    scf.for %r = %c0 to %c16 step %c1 {
      %b = arith.muli %r, %c16 : index
      %i0  = arith.addi %b, %c0  : index
      %i1  = arith.addi %b, %c1  : index
      %i2  = arith.addi %b, %c2  : index
      %i3  = arith.addi %b, %c3  : index
      %i4  = arith.addi %b, %c4  : index
      %i5  = arith.addi %b, %c5  : index
      %i6  = arith.addi %b, %c6  : index
      %i7  = arith.addi %b, %c7  : index
      %i8  = arith.addi %b, %c8  : index
      %i9  = arith.addi %b, %c9  : index
      %i10 = arith.addi %b, %c10 : index
      %i11 = arith.addi %b, %c11 : index
      %i12 = arith.addi %b, %c12 : index
      %i13 = arith.addi %b, %c13 : index
      %i14 = arith.addi %b, %c14 : index
      %i15 = arith.addi %b, %c15 : index
      %v0  = memref.load %in[%i0]  : memref<256xi32>
      %v1  = memref.load %in[%i1]  : memref<256xi32>
      %v2  = memref.load %in[%i2]  : memref<256xi32>
      %v3  = memref.load %in[%i3]  : memref<256xi32>
      %v4  = memref.load %in[%i4]  : memref<256xi32>
      %v5  = memref.load %in[%i5]  : memref<256xi32>
      %v6  = memref.load %in[%i6]  : memref<256xi32>
      %v7  = memref.load %in[%i7]  : memref<256xi32>
      %v8  = memref.load %in[%i8]  : memref<256xi32>
      %v9  = memref.load %in[%i9]  : memref<256xi32>
      %v10 = memref.load %in[%i10] : memref<256xi32>
      %v11 = memref.load %in[%i11] : memref<256xi32>
      %v12 = memref.load %in[%i12] : memref<256xi32>
      %v13 = memref.load %in[%i13] : memref<256xi32>
      %v14 = memref.load %in[%i14] : memref<256xi32>
      %v15 = memref.load %in[%i15] : memref<256xi32>
      %s0  = arith.shli %v0,  %c4_i32 : i32
      %s1  = arith.shli %v1,  %c4_i32 : i32
      %s2  = arith.shli %v2,  %c4_i32 : i32
      %s3  = arith.shli %v3,  %c4_i32 : i32
      %s4  = arith.shli %v4,  %c4_i32 : i32
      %s5  = arith.shli %v5,  %c4_i32 : i32
      %s6  = arith.shli %v6,  %c4_i32 : i32
      %s7  = arith.shli %v7,  %c4_i32 : i32
      %s8  = arith.shli %v8,  %c4_i32 : i32
      %s9  = arith.shli %v9,  %c4_i32 : i32
      %s10 = arith.shli %v10, %c4_i32 : i32
      %s11 = arith.shli %v11, %c4_i32 : i32
      %s12 = arith.shli %v12, %c4_i32 : i32
      %s13 = arith.shli %v13, %c4_i32 : i32
      %s14 = arith.shli %v14, %c4_i32 : i32
      %s15 = arith.shli %v15, %c4_i32 : i32
      %y0, %y1, %y2, %y3, %y4, %y5, %y6, %y7,
      %y8, %y9, %y10, %y11, %y12, %y13, %y14, %y15 =
          func.call @fdct16_1d(%s0, %s1, %s2, %s3, %s4, %s5, %s6, %s7,
                               %s8, %s9, %s10, %s11, %s12, %s13, %s14, %s15)
          : (i32, i32, i32, i32, i32, i32, i32, i32,
             i32, i32, i32, i32, i32, i32, i32, i32)
          -> (i32, i32, i32, i32, i32, i32, i32, i32,
              i32, i32, i32, i32, i32, i32, i32, i32)
      memref.store %y0,  %tmp[%i0]  : memref<256xi32>
      memref.store %y1,  %tmp[%i1]  : memref<256xi32>
      memref.store %y2,  %tmp[%i2]  : memref<256xi32>
      memref.store %y3,  %tmp[%i3]  : memref<256xi32>
      memref.store %y4,  %tmp[%i4]  : memref<256xi32>
      memref.store %y5,  %tmp[%i5]  : memref<256xi32>
      memref.store %y6,  %tmp[%i6]  : memref<256xi32>
      memref.store %y7,  %tmp[%i7]  : memref<256xi32>
      memref.store %y8,  %tmp[%i8]  : memref<256xi32>
      memref.store %y9,  %tmp[%i9]  : memref<256xi32>
      memref.store %y10, %tmp[%i10] : memref<256xi32>
      memref.store %y11, %tmp[%i11] : memref<256xi32>
      memref.store %y12, %tmp[%i12] : memref<256xi32>
      memref.store %y13, %tmp[%i13] : memref<256xi32>
      memref.store %y14, %tmp[%i14] : memref<256xi32>
      memref.store %y15, %tmp[%i15] : memref<256xi32>
    }

    // Column pass
    %r0   = arith.constant 0   : index
    %r16  = arith.constant 16  : index
    %r32  = arith.constant 32  : index
    %r48  = arith.constant 48  : index
    %r64  = arith.constant 64  : index
    %r80  = arith.constant 80  : index
    %r96  = arith.constant 96  : index
    %r112 = arith.constant 112 : index
    %r128 = arith.constant 128 : index
    %r144 = arith.constant 144 : index
    %r160 = arith.constant 160 : index
    %r176 = arith.constant 176 : index
    %r192 = arith.constant 192 : index
    %r208 = arith.constant 208 : index
    %r224 = arith.constant 224 : index
    %r240 = arith.constant 240 : index
    scf.for %c = %c0 to %c16 step %c1 {
      %j0  = arith.addi %c, %r0   : index
      %j1  = arith.addi %c, %r16  : index
      %j2  = arith.addi %c, %r32  : index
      %j3  = arith.addi %c, %r48  : index
      %j4  = arith.addi %c, %r64  : index
      %j5  = arith.addi %c, %r80  : index
      %j6  = arith.addi %c, %r96  : index
      %j7  = arith.addi %c, %r112 : index
      %j8  = arith.addi %c, %r128 : index
      %j9  = arith.addi %c, %r144 : index
      %j10 = arith.addi %c, %r160 : index
      %j11 = arith.addi %c, %r176 : index
      %j12 = arith.addi %c, %r192 : index
      %j13 = arith.addi %c, %r208 : index
      %j14 = arith.addi %c, %r224 : index
      %j15 = arith.addi %c, %r240 : index
      %t0  = memref.load %tmp[%j0]  : memref<256xi32>
      %t1  = memref.load %tmp[%j1]  : memref<256xi32>
      %t2  = memref.load %tmp[%j2]  : memref<256xi32>
      %t3  = memref.load %tmp[%j3]  : memref<256xi32>
      %t4  = memref.load %tmp[%j4]  : memref<256xi32>
      %t5  = memref.load %tmp[%j5]  : memref<256xi32>
      %t6  = memref.load %tmp[%j6]  : memref<256xi32>
      %t7  = memref.load %tmp[%j7]  : memref<256xi32>
      %t8  = memref.load %tmp[%j8]  : memref<256xi32>
      %t9  = memref.load %tmp[%j9]  : memref<256xi32>
      %t10 = memref.load %tmp[%j10] : memref<256xi32>
      %t11 = memref.load %tmp[%j11] : memref<256xi32>
      %t12 = memref.load %tmp[%j12] : memref<256xi32>
      %t13 = memref.load %tmp[%j13] : memref<256xi32>
      %t14 = memref.load %tmp[%j14] : memref<256xi32>
      %t15 = memref.load %tmp[%j15] : memref<256xi32>
      %z0, %z1, %z2, %z3, %z4, %z5, %z6, %z7,
      %z8, %z9, %z10, %z11, %z12, %z13, %z14, %z15 =
          func.call @fdct16_1d(%t0, %t1, %t2, %t3, %t4, %t5, %t6, %t7,
                               %t8, %t9, %t10, %t11, %t12, %t13, %t14, %t15)
          : (i32, i32, i32, i32, i32, i32, i32, i32,
             i32, i32, i32, i32, i32, i32, i32, i32)
          -> (i32, i32, i32, i32, i32, i32, i32, i32,
              i32, i32, i32, i32, i32, i32, i32, i32)
      memref.store %z0,  %out[%j0]  : memref<256xi32>
      memref.store %z1,  %out[%j1]  : memref<256xi32>
      memref.store %z2,  %out[%j2]  : memref<256xi32>
      memref.store %z3,  %out[%j3]  : memref<256xi32>
      memref.store %z4,  %out[%j4]  : memref<256xi32>
      memref.store %z5,  %out[%j5]  : memref<256xi32>
      memref.store %z6,  %out[%j6]  : memref<256xi32>
      memref.store %z7,  %out[%j7]  : memref<256xi32>
      memref.store %z8,  %out[%j8]  : memref<256xi32>
      memref.store %z9,  %out[%j9]  : memref<256xi32>
      memref.store %z10, %out[%j10] : memref<256xi32>
      memref.store %z11, %out[%j11] : memref<256xi32>
      memref.store %z12, %out[%j12] : memref<256xi32>
      memref.store %z13, %out[%j13] : memref<256xi32>
      memref.store %z14, %out[%j14] : memref<256xi32>
      memref.store %z15, %out[%j15] : memref<256xi32>
    }
    return
  }

  func.func @av2_idct16x16(%in: memref<256xi32>, %out: memref<256xi32>) {
    %tab = memref.alloca() : memref<17xi32>
    %tmp = memref.alloca() : memref<256xi32>
    func.call @fill_cos32_tab(%tab) : (memref<17xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c512_i32 = arith.constant 512 : i32
    %c10_i32 = arith.constant 10 : i32

    // Column pass (transpose: C^T[n, k] = C[k, n])
    scf.for %c = %c0 to %c16 step %c1 {
      scf.for %n = %c0 to %c16 step %c1 {
        %n_i32 = arith.index_cast %n : index to i32
        %sum = scf.for %k = %c0 to %c16 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %k_i32 = arith.index_cast %k : index to i32
          %kb = arith.muli %k, %c16 : index
          %iidx = arith.addi %kb, %c : index
          %v = memref.load %in[%iidx] : memref<256xi32>
          %w = func.call @dct16_coeff(%tab, %k_i32, %n_i32) : (memref<17xi32>, i32, i32) -> i32
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %x = func.call @round_shift12(%sum) : (i32) -> i32
        %nb = arith.muli %n, %c16 : index
        %oidx = arith.addi %nb, %c : index
        memref.store %x, %tmp[%oidx] : memref<256xi32>
      }
    }

    // Row pass + rounded >> 10 (exact 1024x 2D norm)
    scf.for %r = %c0 to %c16 step %c1 {
      %rb = arith.muli %r, %c16 : index
      scf.for %n = %c0 to %c16 step %c1 {
        %n_i32 = arith.index_cast %n : index to i32
        %sum = scf.for %k = %c0 to %c16 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %k_i32 = arith.index_cast %k : index to i32
          %iidx = arith.addi %rb, %k : index
          %v = memref.load %tmp[%iidx] : memref<256xi32>
          %w = func.call @dct16_coeff(%tab, %k_i32, %n_i32) : (memref<17xi32>, i32, i32) -> i32
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %x = func.call @round_shift12(%sum) : (i32) -> i32
        %xr = arith.addi %x, %c512_i32 : i32
        %val = arith.shrsi %xr, %c10_i32 : i32
        %oidx = arith.addi %rb, %n : index
        memref.store %val, %out[%oidx] : memref<256xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Rectangular 2D Transforms: 8x4 (8 cols x 4 rows) and 4x8 (4 cols x 8 rows)
  // Exact 2D norm = 2 * 4 = 8; with <<4 forward upscale, exact inverse >>7 (+64)
  // =========================================================================
  func.func @av2_fdct8x4(%in: memref<32xi32>, %out: memref<32xi32>) {
    %tmp = memref.alloca() : memref<32xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c6 = arith.constant 6 : index
    %c7 = arith.constant 7 : index
    %c8 = arith.constant 8 : index
    %c16 = arith.constant 16 : index
    %c24 = arith.constant 24 : index
    %c4_i32 = arith.constant 4 : i32

    // 4 rows of 8-point DCT-II
    scf.for %r = %c0 to %c4 step %c1 {
      %b = arith.muli %r, %c8 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %i4 = arith.addi %b, %c4 : index
      %i5 = arith.addi %b, %c5 : index
      %i6 = arith.addi %b, %c6 : index
      %i7 = arith.addi %b, %c7 : index
      %v0 = memref.load %in[%i0] : memref<32xi32>
      %v1 = memref.load %in[%i1] : memref<32xi32>
      %v2 = memref.load %in[%i2] : memref<32xi32>
      %v3 = memref.load %in[%i3] : memref<32xi32>
      %v4 = memref.load %in[%i4] : memref<32xi32>
      %v5 = memref.load %in[%i5] : memref<32xi32>
      %v6 = memref.load %in[%i6] : memref<32xi32>
      %v7 = memref.load %in[%i7] : memref<32xi32>
      %s0 = arith.shli %v0, %c4_i32 : i32
      %s1 = arith.shli %v1, %c4_i32 : i32
      %s2 = arith.shli %v2, %c4_i32 : i32
      %s3 = arith.shli %v3, %c4_i32 : i32
      %s4 = arith.shli %v4, %c4_i32 : i32
      %s5 = arith.shli %v5, %c4_i32 : i32
      %s6 = arith.shli %v6, %c4_i32 : i32
      %s7 = arith.shli %v7, %c4_i32 : i32
      %y0, %y1, %y2, %y3, %y4, %y5, %y6, %y7 = func.call @fdct8_1d(
          %s0, %s1, %s2, %s3, %s4, %s5, %s6, %s7)
          : (i32, i32, i32, i32, i32, i32, i32, i32)
          -> (i32, i32, i32, i32, i32, i32, i32, i32)
      memref.store %y0, %tmp[%i0] : memref<32xi32>
      memref.store %y1, %tmp[%i1] : memref<32xi32>
      memref.store %y2, %tmp[%i2] : memref<32xi32>
      memref.store %y3, %tmp[%i3] : memref<32xi32>
      memref.store %y4, %tmp[%i4] : memref<32xi32>
      memref.store %y5, %tmp[%i5] : memref<32xi32>
      memref.store %y6, %tmp[%i6] : memref<32xi32>
      memref.store %y7, %tmp[%i7] : memref<32xi32>
    }

    // 8 cols of 4-point DCT-II
    scf.for %c = %c0 to %c8 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c8 : index
      %i2 = arith.addi %c, %c16 : index
      %i3 = arith.addi %c, %c24 : index
      %v0 = memref.load %tmp[%i0] : memref<32xi32>
      %v1 = memref.load %tmp[%i1] : memref<32xi32>
      %v2 = memref.load %tmp[%i2] : memref<32xi32>
      %v3 = memref.load %tmp[%i3] : memref<32xi32>
      %y0, %y1, %y2, %y3 = func.call @fdct4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %out[%i0] : memref<32xi32>
      memref.store %y1, %out[%i1] : memref<32xi32>
      memref.store %y2, %out[%i2] : memref<32xi32>
      memref.store %y3, %out[%i3] : memref<32xi32>
    }
    return
  }

  func.func @av2_idct8x4(%in: memref<32xi32>, %out: memref<32xi32>) {
    %tmp = memref.alloca() : memref<32xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c6 = arith.constant 6 : index
    %c7 = arith.constant 7 : index
    %c8 = arith.constant 8 : index
    %c16 = arith.constant 16 : index
    %c24 = arith.constant 24 : index
    %c64_i32 = arith.constant 64 : i32
    %c7_i32 = arith.constant 7 : i32

    // 8 cols of 4-point IDCT-II
    scf.for %c = %c0 to %c8 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c8 : index
      %i2 = arith.addi %c, %c16 : index
      %i3 = arith.addi %c, %c24 : index
      %v0 = memref.load %in[%i0] : memref<32xi32>
      %v1 = memref.load %in[%i1] : memref<32xi32>
      %v2 = memref.load %in[%i2] : memref<32xi32>
      %v3 = memref.load %in[%i3] : memref<32xi32>
      %x0, %x1, %x2, %x3 = func.call @idct4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %x0, %tmp[%i0] : memref<32xi32>
      memref.store %x1, %tmp[%i1] : memref<32xi32>
      memref.store %x2, %tmp[%i2] : memref<32xi32>
      memref.store %x3, %tmp[%i3] : memref<32xi32>
    }

    // 4 rows of 8-point IDCT-II + rounded >> 7
    scf.for %r = %c0 to %c4 step %c1 {
      %b = arith.muli %r, %c8 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %i4 = arith.addi %b, %c4 : index
      %i5 = arith.addi %b, %c5 : index
      %i6 = arith.addi %b, %c6 : index
      %i7 = arith.addi %b, %c7 : index
      %v0 = memref.load %tmp[%i0] : memref<32xi32>
      %v1 = memref.load %tmp[%i1] : memref<32xi32>
      %v2 = memref.load %tmp[%i2] : memref<32xi32>
      %v3 = memref.load %tmp[%i3] : memref<32xi32>
      %v4 = memref.load %tmp[%i4] : memref<32xi32>
      %v5 = memref.load %tmp[%i5] : memref<32xi32>
      %v6 = memref.load %tmp[%i6] : memref<32xi32>
      %v7 = memref.load %tmp[%i7] : memref<32xi32>
      %x0, %x1, %x2, %x3, %x4, %x5, %x6, %x7 = func.call @idct8_1d(
          %v0, %v1, %v2, %v3, %v4, %v5, %v6, %v7)
          : (i32, i32, i32, i32, i32, i32, i32, i32)
          -> (i32, i32, i32, i32, i32, i32, i32, i32)
      %r0a = arith.addi %x0, %c64_i32 : i32
      %r0 = arith.shrsi %r0a, %c7_i32 : i32
      %r1a = arith.addi %x1, %c64_i32 : i32
      %r1 = arith.shrsi %r1a, %c7_i32 : i32
      %r2a = arith.addi %x2, %c64_i32 : i32
      %r2 = arith.shrsi %r2a, %c7_i32 : i32
      %r3a = arith.addi %x3, %c64_i32 : i32
      %r3 = arith.shrsi %r3a, %c7_i32 : i32
      %r4a = arith.addi %x4, %c64_i32 : i32
      %r4 = arith.shrsi %r4a, %c7_i32 : i32
      %r5a = arith.addi %x5, %c64_i32 : i32
      %r5 = arith.shrsi %r5a, %c7_i32 : i32
      %r6a = arith.addi %x6, %c64_i32 : i32
      %r6 = arith.shrsi %r6a, %c7_i32 : i32
      %r7a = arith.addi %x7, %c64_i32 : i32
      %r7 = arith.shrsi %r7a, %c7_i32 : i32
      memref.store %r0, %out[%i0] : memref<32xi32>
      memref.store %r1, %out[%i1] : memref<32xi32>
      memref.store %r2, %out[%i2] : memref<32xi32>
      memref.store %r3, %out[%i3] : memref<32xi32>
      memref.store %r4, %out[%i4] : memref<32xi32>
      memref.store %r5, %out[%i5] : memref<32xi32>
      memref.store %r6, %out[%i6] : memref<32xi32>
      memref.store %r7, %out[%i7] : memref<32xi32>
    }
    return
  }

  // =========================================================================
  // AV2 32x32 2D Separable DCT-II with Top-Left 16x16 High-Freq Zero-Out
  // Exact 12-bit cosine table cos(m*pi/64)*4096 (m=0..32), 2D norm = 256,
  // with <<4 upscale -> exact >>12 (+2048) inverse scaling.
  // =========================================================================
  func.func private @fill_cos64_tab(%tab: memref<33xi32>) {
    %i0  = arith.constant 0  : index
    %i1  = arith.constant 1  : index
    %i2  = arith.constant 2  : index
    %i3  = arith.constant 3  : index
    %i4  = arith.constant 4  : index
    %i5  = arith.constant 5  : index
    %i6  = arith.constant 6  : index
    %i7  = arith.constant 7  : index
    %i8  = arith.constant 8  : index
    %i9  = arith.constant 9  : index
    %i10 = arith.constant 10 : index
    %i11 = arith.constant 11 : index
    %i12 = arith.constant 12 : index
    %i13 = arith.constant 13 : index
    %i14 = arith.constant 14 : index
    %i15 = arith.constant 15 : index
    %i16 = arith.constant 16 : index
    %i17 = arith.constant 17 : index
    %i18 = arith.constant 18 : index
    %i19 = arith.constant 19 : index
    %i20 = arith.constant 20 : index
    %i21 = arith.constant 21 : index
    %i22 = arith.constant 22 : index
    %i23 = arith.constant 23 : index
    %i24 = arith.constant 24 : index
    %i25 = arith.constant 25 : index
    %i26 = arith.constant 26 : index
    %i27 = arith.constant 27 : index
    %i28 = arith.constant 28 : index
    %i29 = arith.constant 29 : index
    %i30 = arith.constant 30 : index
    %i31 = arith.constant 31 : index
    %i32 = arith.constant 32 : index

    %v0  = arith.constant 4096 : i32
    %v1  = arith.constant 4091 : i32
    %v2  = arith.constant 4076 : i32
    %v3  = arith.constant 4052 : i32
    %v4  = arith.constant 4017 : i32
    %v5  = arith.constant 3973 : i32
    %v6  = arith.constant 3920 : i32
    %v7  = arith.constant 3857 : i32
    %v8  = arith.constant 3784 : i32
    %v9  = arith.constant 3703 : i32
    %v10 = arith.constant 3612 : i32
    %v11 = arith.constant 3513 : i32
    %v12 = arith.constant 3406 : i32
    %v13 = arith.constant 3290 : i32
    %v14 = arith.constant 3166 : i32
    %v15 = arith.constant 3035 : i32
    %v16 = arith.constant 2896 : i32
    %v17 = arith.constant 2751 : i32
    %v18 = arith.constant 2598 : i32
    %v19 = arith.constant 2440 : i32
    %v20 = arith.constant 2276 : i32
    %v21 = arith.constant 2106 : i32
    %v22 = arith.constant 1931 : i32
    %v23 = arith.constant 1751 : i32
    %v24 = arith.constant 1567 : i32
    %v25 = arith.constant 1380 : i32
    %v26 = arith.constant 1189 : i32
    %v27 = arith.constant 995  : i32
    %v28 = arith.constant 799  : i32
    %v29 = arith.constant 601  : i32
    %v30 = arith.constant 401  : i32
    %v31 = arith.constant 201  : i32
    %v32 = arith.constant 0    : i32

    memref.store %v0,  %tab[%i0]  : memref<33xi32>
    memref.store %v1,  %tab[%i1]  : memref<33xi32>
    memref.store %v2,  %tab[%i2]  : memref<33xi32>
    memref.store %v3,  %tab[%i3]  : memref<33xi32>
    memref.store %v4,  %tab[%i4]  : memref<33xi32>
    memref.store %v5,  %tab[%i5]  : memref<33xi32>
    memref.store %v6,  %tab[%i6]  : memref<33xi32>
    memref.store %v7,  %tab[%i7]  : memref<33xi32>
    memref.store %v8,  %tab[%i8]  : memref<33xi32>
    memref.store %v9,  %tab[%i9]  : memref<33xi32>
    memref.store %v10, %tab[%i10] : memref<33xi32>
    memref.store %v11, %tab[%i11] : memref<33xi32>
    memref.store %v12, %tab[%i12] : memref<33xi32>
    memref.store %v13, %tab[%i13] : memref<33xi32>
    memref.store %v14, %tab[%i14] : memref<33xi32>
    memref.store %v15, %tab[%i15] : memref<33xi32>
    memref.store %v16, %tab[%i16] : memref<33xi32>
    memref.store %v17, %tab[%i17] : memref<33xi32>
    memref.store %v18, %tab[%i18] : memref<33xi32>
    memref.store %v19, %tab[%i19] : memref<33xi32>
    memref.store %v20, %tab[%i20] : memref<33xi32>
    memref.store %v21, %tab[%i21] : memref<33xi32>
    memref.store %v22, %tab[%i22] : memref<33xi32>
    memref.store %v23, %tab[%i23] : memref<33xi32>
    memref.store %v24, %tab[%i24] : memref<33xi32>
    memref.store %v25, %tab[%i25] : memref<33xi32>
    memref.store %v26, %tab[%i26] : memref<33xi32>
    memref.store %v27, %tab[%i27] : memref<33xi32>
    memref.store %v28, %tab[%i28] : memref<33xi32>
    memref.store %v29, %tab[%i29] : memref<33xi32>
    memref.store %v30, %tab[%i30] : memref<33xi32>
    memref.store %v31, %tab[%i31] : memref<33xi32>
    memref.store %v32, %tab[%i32] : memref<33xi32>
    return
  }

  func.func private @dct32_coeff(%tab: memref<33xi32>, %k: i32, %n: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c32 = arith.constant 32 : i32
    %c64 = arith.constant 64 : i32
    %c127 = arith.constant 127 : i32
    %c128 = arith.constant 128 : i32
    %c2896 = arith.constant 2896 : i32

    %is_dc = arith.cmpi eq, %k, %c0 : i32
    %res = scf.if %is_dc -> (i32) {
      scf.yield %c2896 : i32
    } else {
      %n2 = arith.shli %n, %c1 : i32
      %n2p1 = arith.addi %n2, %c1 : i32
      %ang = arith.muli %n2p1, %k : i32
      %m128 = arith.andi %ang, %c127 : i32
      %gt64 = arith.cmpi sgt, %m128, %c64 : i32
      %m64_alt = arith.subi %c128, %m128 : i32
      %m64 = arith.select %gt64, %m64_alt, %m128 : i32
      %gt32 = arith.cmpi sgt, %m64, %c32 : i32
      %m32_alt = arith.subi %c64, %m64 : i32
      %m32 = arith.select %gt32, %m32_alt, %m64 : i32
      %idx = arith.index_cast %m32 : i32 to index
      %mag = memref.load %tab[%idx] : memref<33xi32>
      %nmag = arith.subi %c0, %mag : i32
      %val = arith.select %gt32, %nmag, %mag : i32
      scf.yield %val : i32
    }
    return %res : i32
  }

  func.func @av2_fdct32x32(%in: memref<1024xi32>, %out: memref<1024xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %cmat = memref.alloca() : memref<256xi32> // [k=0..15][n=0..15]
    %tmp = memref.alloca() : memref<512xi32> // 32 rows x 16 kept low-freq cols
    %ev = memref.alloca() : memref<16xi32>
    %od = memref.alloca() : memref<16xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c4 = arith.constant 4 : index
    %c16 = arith.constant 16 : index
    %c31 = arith.constant 31 : index
    %c32 = arith.constant 32 : index
    %c1024 = arith.constant 1024 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %z4 = arith.constant dense<0> : vector<4xi32>

    scf.for %z = %c0 to %c1024 step %c1 {
      memref.store %c0_i32, %out[%z] : memref<1024xi32>
    }

    // Precompute C[k*16 + n] for k=0..15, n=0..15 (256 calls instead of 24576)
    scf.for %k = %c0 to %c16 step %c1 {
      %k_i32 = arith.index_cast %k : index to i32
      %kb16 = arith.muli %k, %c16 : index
      scf.for %n = %c0 to %c16 step %c1 {
        %n_i32 = arith.index_cast %n : index to i32
        %w = func.call @dct32_coeff(%tab, %k_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %cidx = arith.addi %kb16, %n : index
        memref.store %w, %cmat[%cidx] : memref<256xi32>
      }
    }

    // Row pass (32 rows -> 16 low-freq cols, even/odd butterfly)
    scf.for %r = %c0 to %c32 step %c1 {
      %rb32 = arith.muli %r, %c32 : index
      %rb16 = arith.muli %r, %c16 : index
      scf.for %n = %c0 to %c16 step %c1 {
        %i0 = arith.addi %rb32, %n : index
        %nr = arith.subi %c31, %n : index
        %i1 = arith.addi %rb32, %nr : index
        %v0 = memref.load %in[%i0] : memref<1024xi32>
        %v1 = memref.load %in[%i1] : memref<1024xi32>
        %s0 = arith.shli %v0, %c1_i32 : i32
        %s1 = arith.shli %v1, %c1_i32 : i32
        %sum_eo = arith.addi %s0, %s1 : i32
        %dif_eo = arith.subi %s0, %s1 : i32
        memref.store %sum_eo, %ev[%n] : memref<16xi32>
        memref.store %dif_eo, %od[%n] : memref<16xi32>
      }
      scf.for %k = %c0 to %c16 step %c2 {
        %kb16 = arith.muli %k, %c16 : index
        %vs_e = scf.for %n = %c0 to %c16 step %c4 iter_args(%vacc = %z4) -> (vector<4xi32>) {
          %vv = vector.load %ev[%n] : memref<16xi32>, vector<4xi32>
          %cidx = arith.addi %kb16, %n : index
          %vw = vector.load %cmat[%cidx] : memref<256xi32>, vector<4xi32>
          %vp = arith.muli %vv, %vw : vector<4xi32>
          %vna = arith.addi %vacc, %vp : vector<4xi32>
          scf.yield %vna : vector<4xi32>
        }
        %s_e = vector.reduction <add>, %vs_e : vector<4xi32> into i32
        %ye = func.call @round_shift12(%s_e) : (i32) -> i32
        %te = arith.addi %rb16, %k : index
        memref.store %ye, %tmp[%te] : memref<512xi32>
        %kp1 = arith.addi %k, %c1 : index
        %kb16_o = arith.muli %kp1, %c16 : index
        %vs_o = scf.for %n = %c0 to %c16 step %c4 iter_args(%vacc = %z4) -> (vector<4xi32>) {
          %vv = vector.load %od[%n] : memref<16xi32>, vector<4xi32>
          %cidx = arith.addi %kb16_o, %n : index
          %vw = vector.load %cmat[%cidx] : memref<256xi32>, vector<4xi32>
          %vp = arith.muli %vv, %vw : vector<4xi32>
          %vna = arith.addi %vacc, %vp : vector<4xi32>
          scf.yield %vna : vector<4xi32>
        }
        %s_o = vector.reduction <add>, %vs_o : vector<4xi32> into i32
        %yo = func.call @round_shift12(%s_o) : (i32) -> i32
        %to = arith.addi %rb16, %kp1 : index
        memref.store %yo, %tmp[%to] : memref<512xi32>
      }
    }

    // Column pass (16 low-freq cols x 16 low-freq rows, even/odd butterfly)
    scf.for %c = %c0 to %c16 step %c1 {
      scf.for %n = %c0 to %c16 step %c1 {
        %nb0 = arith.muli %n, %c16 : index
        %i0 = arith.addi %nb0, %c : index
        %nr = arith.subi %c31, %n : index
        %nb1 = arith.muli %nr, %c16 : index
        %i1 = arith.addi %nb1, %c : index
        %v0 = memref.load %tmp[%i0] : memref<512xi32>
        %v1 = memref.load %tmp[%i1] : memref<512xi32>
        %sum_eo = arith.addi %v0, %v1 : i32
        %dif_eo = arith.subi %v0, %v1 : i32
        memref.store %sum_eo, %ev[%n] : memref<16xi32>
        memref.store %dif_eo, %od[%n] : memref<16xi32>
      }
      scf.for %k = %c0 to %c16 step %c2 {
        %kb16 = arith.muli %k, %c16 : index
        %vs_e = scf.for %n = %c0 to %c16 step %c4 iter_args(%vacc = %z4) -> (vector<4xi32>) {
          %vv = vector.load %ev[%n] : memref<16xi32>, vector<4xi32>
          %cidx = arith.addi %kb16, %n : index
          %vw = vector.load %cmat[%cidx] : memref<256xi32>, vector<4xi32>
          %vp = arith.muli %vv, %vw : vector<4xi32>
          %vna = arith.addi %vacc, %vp : vector<4xi32>
          scf.yield %vna : vector<4xi32>
        }
        %s_e = vector.reduction <add>, %vs_e : vector<4xi32> into i32
        %ye = func.call @round_shift12(%s_e) : (i32) -> i32
        %kb32 = arith.muli %k, %c32 : index
        %oe = arith.addi %kb32, %c : index
        memref.store %ye, %out[%oe] : memref<1024xi32>
        %kp1 = arith.addi %k, %c1 : index
        %kb16_o = arith.muli %kp1, %c16 : index
        %vs_o = scf.for %n = %c0 to %c16 step %c4 iter_args(%vacc = %z4) -> (vector<4xi32>) {
          %vv = vector.load %od[%n] : memref<16xi32>, vector<4xi32>
          %cidx = arith.addi %kb16_o, %n : index
          %vw = vector.load %cmat[%cidx] : memref<256xi32>, vector<4xi32>
          %vp = arith.muli %vv, %vw : vector<4xi32>
          %vna = arith.addi %vacc, %vp : vector<4xi32>
          scf.yield %vna : vector<4xi32>
        }
        %s_o = vector.reduction <add>, %vs_o : vector<4xi32> into i32
        %yo = func.call @round_shift12(%s_o) : (i32) -> i32
        %kb32_o = arith.muli %kp1, %c32 : index
        %oo = arith.addi %kb32_o, %c : index
        memref.store %yo, %out[%oo] : memref<1024xi32>
      }
    }
    return
  }

  func.func @av2_idct32x32(%in: memref<1024xi32>, %out: memref<1024xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %ce = memref.alloca() : memref<128xi32> // [n=0..15][j=0..7] for even k=2j
    %co = memref.alloca() : memref<128xi32> // [n=0..15][j=0..7] for odd k=2j+1
    %tmp = memref.alloca() : memref<512xi32> // 32 rows x 16 non-zero cols
    %ve = memref.alloca() : memref<8xi32>
    %vo = memref.alloca() : memref<8xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c8 = arith.constant 8 : index
    %c16 = arith.constant 16 : index
    %c31 = arith.constant 31 : index
    %c32 = arith.constant 32 : index
    %c0_i32 = arith.constant 0 : i32
    %c256_i32 = arith.constant 256 : i32
    %c9_i32 = arith.constant 9 : i32

    scf.for %n = %c0 to %c16 step %c1 {
      %n_i32 = arith.index_cast %n : index to i32
      %nb8 = arith.muli %n, %c8 : index
      scf.for %j = %c0 to %c8 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ke_i32 = arith.index_cast %ke : index to i32
        %ko_i32 = arith.index_cast %ko : index to i32
        %we = func.call @dct32_coeff(%tab, %ke_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %wo = func.call @dct32_coeff(%tab, %ko_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %idx = arith.addi %nb8, %j : index
        memref.store %we, %ce[%idx] : memref<128xi32>
        memref.store %wo, %co[%idx] : memref<128xi32>
      }
    }

    // Column pass (16 non-zero cols -> 32 spatial rows via even/odd butterfly, zero-column skipping)
    scf.for %c = %c0 to %c16 step %c1 {
      %col_nz = scf.for %j = %c0 to %c8 step %c1 iter_args(%nz = %c0_i32) -> (i32) {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %keb = arith.muli %ke, %c32 : index
        %kob = arith.muli %ko, %c32 : index
        %ie = arith.addi %keb, %c : index
        %io = arith.addi %kob, %c : index
        %v_e = memref.load %in[%ie] : memref<1024xi32>
        %v_o = memref.load %in[%io] : memref<1024xi32>
        memref.store %v_e, %ve[%j] : memref<8xi32>
        memref.store %v_o, %vo[%j] : memref<8xi32>
        %eo = arith.ori %v_e, %v_o : i32
        %nzn = arith.ori %nz, %eo : i32
        scf.yield %nzn : i32
      }
      %is_z = arith.cmpi eq, %col_nz, %c0_i32 : i32
      scf.if %is_z {
        scf.for %n = %c0 to %c32 step %c1 {
          %nb16 = arith.muli %n, %c16 : index
          %tz = arith.addi %nb16, %c : index
          memref.store %c0_i32, %tmp[%tz] : memref<512xi32>
        }
      } else {
        scf.for %n = %c0 to %c16 step %c1 {
          %nb8 = arith.muli %n, %c8 : index
          %se, %so = scf.for %j = %c0 to %c8 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
            %v_e = memref.load %ve[%j] : memref<8xi32>
            %v_o = memref.load %vo[%j] : memref<8xi32>
            %cidx = arith.addi %nb8, %j : index
            %we = memref.load %ce[%cidx] : memref<128xi32>
            %wo = memref.load %co[%cidx] : memref<128xi32>
            %pe = arith.muli %v_e, %we : i32
            %po = arith.muli %v_o, %wo : i32
            %nae = arith.addi %ae, %pe : i32
            %nao = arith.addi %ao, %po : i32
            scf.yield %nae, %nao : i32, i32
          }
          %sp = arith.addi %se, %so : i32
          %sm = arith.subi %se, %so : i32
          %xp = func.call @round_shift12(%sp) : (i32) -> i32
          %xm = func.call @round_shift12(%sm) : (i32) -> i32
          %nb16 = arith.muli %n, %c16 : index
          %t0 = arith.addi %nb16, %c : index
          %nr = arith.subi %c31, %n : index
          %nrb16 = arith.muli %nr, %c16 : index
          %t1 = arith.addi %nrb16, %c : index
          memref.store %xp, %tmp[%t0] : memref<512xi32>
          memref.store %xm, %tmp[%t1] : memref<512xi32>
        }
      }
    }

    // Row pass (32 rows x 32 spatial cols via even/odd butterfly)
    scf.for %r = %c0 to %c32 step %c1 {
      %rb16 = arith.muli %r, %c16 : index
      %rb32 = arith.muli %r, %c32 : index
      scf.for %j = %c0 to %c8 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ie = arith.addi %rb16, %ke : index
        %io = arith.addi %rb16, %ko : index
        %v_e = memref.load %tmp[%ie] : memref<512xi32>
        %v_o = memref.load %tmp[%io] : memref<512xi32>
        memref.store %v_e, %ve[%j] : memref<8xi32>
        memref.store %v_o, %vo[%j] : memref<8xi32>
      }
      scf.for %n = %c0 to %c16 step %c1 {
        %nb8 = arith.muli %n, %c8 : index
        %se, %so = scf.for %j = %c0 to %c8 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
          %v_e = memref.load %ve[%j] : memref<8xi32>
          %v_o = memref.load %vo[%j] : memref<8xi32>
          %cidx = arith.addi %nb8, %j : index
          %we = memref.load %ce[%cidx] : memref<128xi32>
          %wo = memref.load %co[%cidx] : memref<128xi32>
          %pe = arith.muli %v_e, %we : i32
          %po = arith.muli %v_o, %wo : i32
          %nae = arith.addi %ae, %pe : i32
          %nao = arith.addi %ao, %po : i32
          scf.yield %nae, %nao : i32, i32
        }
        %sp = arith.addi %se, %so : i32
        %sm = arith.subi %se, %so : i32
        %xp = func.call @round_shift12(%sp) : (i32) -> i32
        %xm = func.call @round_shift12(%sm) : (i32) -> i32
        %xpr = arith.addi %xp, %c256_i32 : i32
        %xmr = arith.addi %xm, %c256_i32 : i32
        %vp = arith.shrsi %xpr, %c9_i32 : i32
        %vm = arith.shrsi %xmr, %c9_i32 : i32
        %o0 = arith.addi %rb32, %n : index
        %nr = arith.subi %c31, %n : index
        %o1 = arith.addi %rb32, %nr : index
        memref.store %vp, %out[%o0] : memref<1024xi32>
        memref.store %vm, %out[%o1] : memref<1024xi32>
      }
    }
    return
  }

  // Fast bit-exact 32x32 IDCT when only top-left 8x8 coefficients are non-zero (even/odd butterfly)
  func.func @av2_idct32x32_8x8(%in: memref<1024xi32>, %out: memref<1024xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %ce = memref.alloca() : memref<64xi32> // [n=0..15][j=0..3] for even k=2j
    %co = memref.alloca() : memref<64xi32> // [n=0..15][j=0..3] for odd k=2j+1
    %tmp = memref.alloca() : memref<256xi32> // 32 rows x 8 non-zero cols
    %ve = memref.alloca() : memref<4xi32>
    %vo = memref.alloca() : memref<4xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c16 = arith.constant 16 : index
    %c31 = arith.constant 31 : index
    %c32 = arith.constant 32 : index
    %c0_i32 = arith.constant 0 : i32
    %c256_i32 = arith.constant 256 : i32
    %c9_i32 = arith.constant 9 : i32

    scf.for %n = %c0 to %c16 step %c1 {
      %n_i32 = arith.index_cast %n : index to i32
      %nb4 = arith.muli %n, %c4 : index
      scf.for %j = %c0 to %c4 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ke_i32 = arith.index_cast %ke : index to i32
        %ko_i32 = arith.index_cast %ko : index to i32
        %we = func.call @dct32_coeff(%tab, %ke_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %wo = func.call @dct32_coeff(%tab, %ko_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %idx = arith.addi %nb4, %j : index
        memref.store %we, %ce[%idx] : memref<64xi32>
        memref.store %wo, %co[%idx] : memref<64xi32>
      }
    }

    scf.for %c = %c0 to %c8 step %c1 {
      scf.for %j = %c0 to %c4 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %keb = arith.muli %ke, %c32 : index
        %kob = arith.muli %ko, %c32 : index
        %ie = arith.addi %keb, %c : index
        %io = arith.addi %kob, %c : index
        %v_e = memref.load %in[%ie] : memref<1024xi32>
        %v_o = memref.load %in[%io] : memref<1024xi32>
        memref.store %v_e, %ve[%j] : memref<4xi32>
        memref.store %v_o, %vo[%j] : memref<4xi32>
      }
      scf.for %n = %c0 to %c16 step %c1 {
        %nb4 = arith.muli %n, %c4 : index
        %se, %so = scf.for %j = %c0 to %c4 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
          %v_e = memref.load %ve[%j] : memref<4xi32>
          %v_o = memref.load %vo[%j] : memref<4xi32>
          %cidx = arith.addi %nb4, %j : index
          %we = memref.load %ce[%cidx] : memref<64xi32>
          %wo = memref.load %co[%cidx] : memref<64xi32>
          %pe = arith.muli %v_e, %we : i32
          %po = arith.muli %v_o, %wo : i32
          %nae = arith.addi %ae, %pe : i32
          %nao = arith.addi %ao, %po : i32
          scf.yield %nae, %nao : i32, i32
        }
        %sp = arith.addi %se, %so : i32
        %sm = arith.subi %se, %so : i32
        %xp = func.call @round_shift12(%sp) : (i32) -> i32
        %xm = func.call @round_shift12(%sm) : (i32) -> i32
        %nb8 = arith.muli %n, %c8 : index
        %t0 = arith.addi %nb8, %c : index
        %nr = arith.subi %c31, %n : index
        %nrb8 = arith.muli %nr, %c8 : index
        %t1 = arith.addi %nrb8, %c : index
        memref.store %xp, %tmp[%t0] : memref<256xi32>
        memref.store %xm, %tmp[%t1] : memref<256xi32>
      }
    }

    scf.for %r = %c0 to %c32 step %c1 {
      %rb8 = arith.muli %r, %c8 : index
      %rb32 = arith.muli %r, %c32 : index
      scf.for %j = %c0 to %c4 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ie = arith.addi %rb8, %ke : index
        %io = arith.addi %rb8, %ko : index
        %v_e = memref.load %tmp[%ie] : memref<256xi32>
        %v_o = memref.load %tmp[%io] : memref<256xi32>
        memref.store %v_e, %ve[%j] : memref<4xi32>
        memref.store %v_o, %vo[%j] : memref<4xi32>
      }
      scf.for %n = %c0 to %c16 step %c1 {
        %nb4 = arith.muli %n, %c4 : index
        %se, %so = scf.for %j = %c0 to %c4 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
          %v_e = memref.load %ve[%j] : memref<4xi32>
          %v_o = memref.load %vo[%j] : memref<4xi32>
          %cidx = arith.addi %nb4, %j : index
          %we = memref.load %ce[%cidx] : memref<64xi32>
          %wo = memref.load %co[%cidx] : memref<64xi32>
          %pe = arith.muli %v_e, %we : i32
          %po = arith.muli %v_o, %wo : i32
          %nae = arith.addi %ae, %pe : i32
          %nao = arith.addi %ao, %po : i32
          scf.yield %nae, %nao : i32, i32
        }
        %sp = arith.addi %se, %so : i32
        %sm = arith.subi %se, %so : i32
        %xp = func.call @round_shift12(%sp) : (i32) -> i32
        %xm = func.call @round_shift12(%sm) : (i32) -> i32
        %xpr = arith.addi %xp, %c256_i32 : i32
        %xmr = arith.addi %xm, %c256_i32 : i32
        %vp = arith.shrsi %xpr, %c9_i32 : i32
        %vm = arith.shrsi %xmr, %c9_i32 : i32
        %o0 = arith.addi %rb32, %n : index
        %nr = arith.subi %c31, %n : index
        %o1 = arith.addi %rb32, %nr : index
        memref.store %vp, %out[%o0] : memref<1024xi32>
        memref.store %vm, %out[%o1] : memref<1024xi32>
      }
    }
    return
  }

  // Register-blocked vector<4xi32> 32x32 DCT-II keeping 24x24 frequencies (100% bit-exact, zero per-block table init)
  func.func @av2_fdct32x32_24(%in: memref<1024xi32>, %out: memref<1024xi32>) {
    %tmp = memref.alloca() : memref<768xi32>
    %c0_i32 = arith.constant 0 : i32
    func.call @av2_ftx32_row24(%in, %tmp, %c0_i32) : (memref<1024xi32>, memref<768xi32>, i32) -> ()
    func.call @av2_ftx32_col24(%tmp, %out, %c0_i32) : (memref<768xi32>, memref<1024xi32>, i32) -> ()
    return
  }

  // Fast even-odd butterfly 32x32 IDCT when top-left 24x24 frequencies are active
  func.func @av2_idct32x32_24(%in: memref<1024xi32>, %out: memref<1024xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %ce = memref.alloca() : memref<192xi32> // [n=0..15][j=0..11] for even k=2j
    %co = memref.alloca() : memref<192xi32> // [n=0..15][j=0..11] for odd k=2j+1
    %tmp = memref.alloca() : memref<768xi32> // 32 rows x 24 non-zero cols
    %ve = memref.alloca() : memref<12xi32>
    %vo = memref.alloca() : memref<12xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c12 = arith.constant 12 : index
    %c16 = arith.constant 16 : index
    %c24 = arith.constant 24 : index
    %c31 = arith.constant 31 : index
    %c32 = arith.constant 32 : index
    %c0_i32 = arith.constant 0 : i32
    %c256_i32 = arith.constant 256 : i32
    %c9_i32 = arith.constant 9 : i32

    scf.for %n = %c0 to %c16 step %c1 {
      %n_i32 = arith.index_cast %n : index to i32
      %nb12 = arith.muli %n, %c12 : index
      scf.for %j = %c0 to %c12 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ke_i32 = arith.index_cast %ke : index to i32
        %ko_i32 = arith.index_cast %ko : index to i32
        %we = func.call @dct32_coeff(%tab, %ke_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %wo = func.call @dct32_coeff(%tab, %ko_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %idx = arith.addi %nb12, %j : index
        memref.store %we, %ce[%idx] : memref<192xi32>
        memref.store %wo, %co[%idx] : memref<192xi32>
      }
    }

    // Column pass (24 non-zero cols -> 32 spatial rows via even/odd butterfly, zero-column skipping)
    scf.for %c = %c0 to %c24 step %c1 {
      %col_nz = scf.for %j = %c0 to %c12 step %c1 iter_args(%nz = %c0_i32) -> (i32) {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %keb = arith.muli %ke, %c32 : index
        %kob = arith.muli %ko, %c32 : index
        %ie = arith.addi %keb, %c : index
        %io = arith.addi %kob, %c : index
        %v_e = memref.load %in[%ie] : memref<1024xi32>
        %v_o = memref.load %in[%io] : memref<1024xi32>
        memref.store %v_e, %ve[%j] : memref<12xi32>
        memref.store %v_o, %vo[%j] : memref<12xi32>
        %eo = arith.ori %v_e, %v_o : i32
        %nzn = arith.ori %nz, %eo : i32
        scf.yield %nzn : i32
      }
      %is_z = arith.cmpi eq, %col_nz, %c0_i32 : i32
      scf.if %is_z {
        scf.for %n = %c0 to %c32 step %c1 {
          %nb24 = arith.muli %n, %c24 : index
          %tz = arith.addi %nb24, %c : index
          memref.store %c0_i32, %tmp[%tz] : memref<768xi32>
        }
      } else {
        scf.for %n = %c0 to %c16 step %c1 {
          %nb12 = arith.muli %n, %c12 : index
          %se, %so = scf.for %j = %c0 to %c12 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
            %v_e = memref.load %ve[%j] : memref<12xi32>
            %v_o = memref.load %vo[%j] : memref<12xi32>
            %cidx = arith.addi %nb12, %j : index
            %we = memref.load %ce[%cidx] : memref<192xi32>
            %wo = memref.load %co[%cidx] : memref<192xi32>
            %pe = arith.muli %v_e, %we : i32
            %po = arith.muli %v_o, %wo : i32
            %nae = arith.addi %ae, %pe : i32
            %nao = arith.addi %ao, %po : i32
            scf.yield %nae, %nao : i32, i32
          }
          %sp = arith.addi %se, %so : i32
          %sm = arith.subi %se, %so : i32
          %xp = func.call @round_shift12(%sp) : (i32) -> i32
          %xm = func.call @round_shift12(%sm) : (i32) -> i32
          %nb24 = arith.muli %n, %c24 : index
          %t0 = arith.addi %nb24, %c : index
          %nr = arith.subi %c31, %n : index
          %nrb24 = arith.muli %nr, %c24 : index
          %t1 = arith.addi %nrb24, %c : index
          memref.store %xp, %tmp[%t0] : memref<768xi32>
          memref.store %xm, %tmp[%t1] : memref<768xi32>
        }
      }
    }

    // Row pass (32 rows x 32 spatial cols via even/odd butterfly)
    scf.for %r = %c0 to %c32 step %c1 {
      %rb24 = arith.muli %r, %c24 : index
      %rb32 = arith.muli %r, %c32 : index
      scf.for %j = %c0 to %c12 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ie = arith.addi %rb24, %ke : index
        %io = arith.addi %rb24, %ko : index
        %v_e = memref.load %tmp[%ie] : memref<768xi32>
        %v_o = memref.load %tmp[%io] : memref<768xi32>
        memref.store %v_e, %ve[%j] : memref<12xi32>
        memref.store %v_o, %vo[%j] : memref<12xi32>
      }
      scf.for %n = %c0 to %c16 step %c1 {
        %nb12 = arith.muli %n, %c12 : index
        %se, %so = scf.for %j = %c0 to %c12 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
          %v_e = memref.load %ve[%j] : memref<12xi32>
          %v_o = memref.load %vo[%j] : memref<12xi32>
          %cidx = arith.addi %nb12, %j : index
          %we = memref.load %ce[%cidx] : memref<192xi32>
          %wo = memref.load %co[%cidx] : memref<192xi32>
          %pe = arith.muli %v_e, %we : i32
          %po = arith.muli %v_o, %wo : i32
          %nae = arith.addi %ae, %pe : i32
          %nao = arith.addi %ao, %po : i32
          scf.yield %nae, %nao : i32, i32
        }
        %sp = arith.addi %se, %so : i32
        %sm = arith.subi %se, %so : i32
        %xp = func.call @round_shift12(%sp) : (i32) -> i32
        %xm = func.call @round_shift12(%sm) : (i32) -> i32
        %xpr = arith.addi %xp, %c256_i32 : i32
        %xmr = arith.addi %xm, %c256_i32 : i32
        %vp = arith.shrsi %xpr, %c9_i32 : i32
        %vm = arith.shrsi %xmr, %c9_i32 : i32
        %o0 = arith.addi %rb32, %n : index
        %nr = arith.subi %c31, %n : index
        %o1 = arith.addi %rb32, %nr : index
        memref.store %vp, %out[%o0] : memref<1024xi32>
        memref.store %vm, %out[%o1] : memref<1024xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Exact Reversible 4x4 Walsh-Hadamard Transform (WHT4x4) for Lossless Mode
  // Exact AOM/AV2 reversible lifting butterfly (zero rounding error: iwht(fwht(x)) == x)
  // =========================================================================
  func.func private @fwht4_1d(%x0: i32, %x1: i32, %x2: i32, %x3: i32)
      -> (i32, i32, i32, i32) {
    %c1 = arith.constant 1 : i32
    %a0 = arith.addi %x0, %x1 : i32
    %a3 = arith.subi %x2, %x3 : i32
    %s1 = arith.subi %a0, %a3 : i32
    %a4 = arith.shrsi %s1, %c1 : i32
    %a1 = arith.subi %a4, %x1 : i32
    %a2 = arith.subi %a4, %x2 : i32
    %y0 = arith.subi %a0, %a2 : i32
    %y3 = arith.addi %a3, %a1 : i32
    return %y0, %a2, %y3, %a1 : i32, i32, i32, i32
  }

  func.func private @iwht4_1d(%y0: i32, %y1: i32, %y2: i32, %y3: i32)
      -> (i32, i32, i32, i32) {
    %c1 = arith.constant 1 : i32
    %a0 = arith.addi %y0, %y1 : i32
    %a3 = arith.subi %y2, %y3 : i32
    %s1 = arith.subi %a0, %a3 : i32
    %a4 = arith.shrsi %s1, %c1 : i32
    %x1 = arith.subi %a4, %y3 : i32
    %x2 = arith.subi %a4, %y1 : i32
    %x0 = arith.subi %a0, %x1 : i32
    %x3 = arith.subi %x2, %a3 : i32
    return %x0, %x1, %x2, %x3 : i32, i32, i32, i32
  }

  func.func @av2_fwht4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index

    scf.for %r = %c0 to %c4 step %c1 {
      %b = arith.muli %r, %c4 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %v0 = memref.load %in[%i0] : memref<16xi32>
      %v1 = memref.load %in[%i1] : memref<16xi32>
      %v2 = memref.load %in[%i2] : memref<16xi32>
      %v3 = memref.load %in[%i3] : memref<16xi32>
      %y0, %y1, %y2, %y3 = func.call @fwht4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %tmp[%i0] : memref<16xi32>
      memref.store %y1, %tmp[%i1] : memref<16xi32>
      memref.store %y2, %tmp[%i2] : memref<16xi32>
      memref.store %y3, %tmp[%i3] : memref<16xi32>
    }

    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %v0 = memref.load %tmp[%i0] : memref<16xi32>
      %v1 = memref.load %tmp[%i1] : memref<16xi32>
      %v2 = memref.load %tmp[%i2] : memref<16xi32>
      %v3 = memref.load %tmp[%i3] : memref<16xi32>
      %y0, %y1, %y2, %y3 = func.call @fwht4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %out[%i0] : memref<16xi32>
      memref.store %y1, %out[%i1] : memref<16xi32>
      memref.store %y2, %out[%i2] : memref<16xi32>
      memref.store %y3, %out[%i3] : memref<16xi32>
    }
    return
  }

  func.func @av2_iwht4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index

    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %v0 = memref.load %in[%i0] : memref<16xi32>
      %v1 = memref.load %in[%i1] : memref<16xi32>
      %v2 = memref.load %in[%i2] : memref<16xi32>
      %v3 = memref.load %in[%i3] : memref<16xi32>
      %x0, %x1, %x2, %x3 = func.call @iwht4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %x0, %tmp[%i0] : memref<16xi32>
      memref.store %x1, %tmp[%i1] : memref<16xi32>
      memref.store %x2, %tmp[%i2] : memref<16xi32>
      memref.store %x3, %tmp[%i3] : memref<16xi32>
    }

    scf.for %r = %c0 to %c4 step %c1 {
      %b = arith.muli %r, %c4 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %v0 = memref.load %tmp[%i0] : memref<16xi32>
      %v1 = memref.load %tmp[%i1] : memref<16xi32>
      %v2 = memref.load %tmp[%i2] : memref<16xi32>
      %v3 = memref.load %tmp[%i3] : memref<16xi32>
      %x0, %x1, %x2, %x3 = func.call @iwht4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %x0, %out[%i0] : memref<16xi32>
      memref.store %x1, %out[%i1] : memref<16xi32>
      memref.store %x2, %out[%i2] : memref<16xi32>
      memref.store %x3, %out[%i3] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // AV2 Orthonormal 4x4 DST-VII / LGT (12-bit fixed-point)
  // a=934, b=1755, c=2365, d=2689 -> row norm^2 = 1.0 (4096^2)
  // =========================================================================
  func.func private @fdst7_4_1d(%x0: i32, %x1: i32, %x2: i32, %x3: i32)
      -> (i32, i32, i32, i32) {
    %a = arith.constant 934  : i32
    %b = arith.constant 1755 : i32
    %c = arith.constant 2365 : i32
    %d = arith.constant 2689 : i32

    // y0 = (a*x0 + c*x1 + d*x2 + b*x3) >> 12
    %p00 = arith.muli %a, %x0 : i32
    %p01 = arith.muli %c, %x1 : i32
    %p02 = arith.muli %d, %x2 : i32
    %p03 = arith.muli %b, %x3 : i32
    %s0a = arith.addi %p00, %p01 : i32
    %s0b = arith.addi %p02, %p03 : i32
    %s0 = arith.addi %s0a, %s0b : i32
    %y0 = func.call @round_shift12(%s0) : (i32) -> i32

    // y1 = (b*x0 + c*x1 - a*x2 - d*x3) >> 12
    %p10 = arith.muli %b, %x0 : i32
    %p11 = arith.muli %c, %x1 : i32
    %p12 = arith.muli %a, %x2 : i32
    %p13 = arith.muli %d, %x3 : i32
    %s1a = arith.addi %p10, %p11 : i32
    %s1b = arith.addi %p12, %p13 : i32
    %s1 = arith.subi %s1a, %s1b : i32
    %y1 = func.call @round_shift12(%s1) : (i32) -> i32

    // y2 = (c*x0 - c*x2 + c*x3) >> 12
    %t2a = arith.subi %x0, %x2 : i32
    %t2b = arith.addi %t2a, %x3 : i32
    %s2 = arith.muli %c, %t2b : i32
    %y2 = func.call @round_shift12(%s2) : (i32) -> i32

    // y3 = (d*x0 - c*x1 + b*x2 - a*x3) >> 12
    %p30 = arith.muli %d, %x0 : i32
    %p31 = arith.muli %c, %x1 : i32
    %p32 = arith.muli %b, %x2 : i32
    %p33 = arith.muli %a, %x3 : i32
    %s3a = arith.subi %p30, %p31 : i32
    %s3b = arith.subi %p32, %p33 : i32
    %s3 = arith.addi %s3a, %s3b : i32
    %y3 = func.call @round_shift12(%s3) : (i32) -> i32

    return %y0, %y1, %y2, %y3 : i32, i32, i32, i32
  }

  func.func private @idst7_4_1d(%y0: i32, %y1: i32, %y2: i32, %y3: i32)
      -> (i32, i32, i32, i32) {
    %a = arith.constant 934  : i32
    %b = arith.constant 1755 : i32
    %c = arith.constant 2365 : i32
    %d = arith.constant 2689 : i32

    // Transpose M^T:
    // x0 = (a*y0 + b*y1 + c*y2 + d*y3) >> 12
    %p00 = arith.muli %a, %y0 : i32
    %p01 = arith.muli %b, %y1 : i32
    %p02 = arith.muli %c, %y2 : i32
    %p03 = arith.muli %d, %y3 : i32
    %s0a = arith.addi %p00, %p01 : i32
    %s0b = arith.addi %p02, %p03 : i32
    %s0 = arith.addi %s0a, %s0b : i32
    %x0 = func.call @round_shift12(%s0) : (i32) -> i32

    // x1 = (c*y0 + c*y1 - c*y3) >> 12
    %t1a = arith.addi %y0, %y1 : i32
    %t1b = arith.subi %t1a, %y3 : i32
    %s1 = arith.muli %c, %t1b : i32
    %x1 = func.call @round_shift12(%s1) : (i32) -> i32

    // x2 = (d*y0 - a*y1 - c*y2 + b*y3) >> 12
    %p20 = arith.muli %d, %y0 : i32
    %p21 = arith.muli %a, %y1 : i32
    %p22 = arith.muli %c, %y2 : i32
    %p23 = arith.muli %b, %y3 : i32
    %s2a = arith.subi %p20, %p21 : i32
    %s2b = arith.subi %p23, %p22 : i32
    %s2 = arith.addi %s2a, %s2b : i32
    %x2 = func.call @round_shift12(%s2) : (i32) -> i32

    // x3 = (b*y0 - d*y1 + c*y2 - a*y3) >> 12
    %p30 = arith.muli %b, %y0 : i32
    %p31 = arith.muli %d, %y1 : i32
    %p32 = arith.muli %c, %y2 : i32
    %p33 = arith.muli %a, %y3 : i32
    %s3a = arith.subi %p30, %p31 : i32
    %s3b = arith.subi %p32, %p33 : i32
    %s3 = arith.addi %s3a, %s3b : i32
    %x3 = func.call @round_shift12(%s3) : (i32) -> i32

    return %x0, %x1, %x2, %x3 : i32, i32, i32, i32
  }

  func.func @av2_fdst7_4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index
    %sh4 = arith.constant 4 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %b = arith.muli %r, %c4 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %v0 = memref.load %in[%i0] : memref<16xi32>
      %v1 = memref.load %in[%i1] : memref<16xi32>
      %v2 = memref.load %in[%i2] : memref<16xi32>
      %v3 = memref.load %in[%i3] : memref<16xi32>
      %s0 = arith.shli %v0, %sh4 : i32
      %s1 = arith.shli %v1, %sh4 : i32
      %s2 = arith.shli %v2, %sh4 : i32
      %s3 = arith.shli %v3, %sh4 : i32
      %y0, %y1, %y2, %y3 = func.call @fdst7_4_1d(%s0, %s1, %s2, %s3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %tmp[%i0] : memref<16xi32>
      memref.store %y1, %tmp[%i1] : memref<16xi32>
      memref.store %y2, %tmp[%i2] : memref<16xi32>
      memref.store %y3, %tmp[%i3] : memref<16xi32>
    }

    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %v0 = memref.load %tmp[%i0] : memref<16xi32>
      %v1 = memref.load %tmp[%i1] : memref<16xi32>
      %v2 = memref.load %tmp[%i2] : memref<16xi32>
      %v3 = memref.load %tmp[%i3] : memref<16xi32>
      %y0, %y1, %y2, %y3 = func.call @fdst7_4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %out[%i0] : memref<16xi32>
      memref.store %y1, %out[%i1] : memref<16xi32>
      memref.store %y2, %out[%i2] : memref<16xi32>
      memref.store %y3, %out[%i3] : memref<16xi32>
    }
    return
  }

  func.func @av2_idst7_4x4(%in: memref<16xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index
    %c8_i32 = arith.constant 8 : i32
    %sh4 = arith.constant 4 : i32

    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %v0 = memref.load %in[%i0] : memref<16xi32>
      %v1 = memref.load %in[%i1] : memref<16xi32>
      %v2 = memref.load %in[%i2] : memref<16xi32>
      %v3 = memref.load %in[%i3] : memref<16xi32>
      %x0, %x1, %x2, %x3 = func.call @idst7_4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %x0, %tmp[%i0] : memref<16xi32>
      memref.store %x1, %tmp[%i1] : memref<16xi32>
      memref.store %x2, %tmp[%i2] : memref<16xi32>
      memref.store %x3, %tmp[%i3] : memref<16xi32>
    }

    scf.for %r = %c0 to %c4 step %c1 {
      %b = arith.muli %r, %c4 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %v0 = memref.load %tmp[%i0] : memref<16xi32>
      %v1 = memref.load %tmp[%i1] : memref<16xi32>
      %v2 = memref.load %tmp[%i2] : memref<16xi32>
      %v3 = memref.load %tmp[%i3] : memref<16xi32>
      %x0, %x1, %x2, %x3 = func.call @idst7_4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      %r0 = arith.addi %x0, %c8_i32 : i32
      %r1 = arith.addi %x1, %c8_i32 : i32
      %r2 = arith.addi %x2, %c8_i32 : i32
      %r3 = arith.addi %x3, %c8_i32 : i32
      %o0 = arith.shrsi %r0, %sh4 : i32
      %o1 = arith.shrsi %r1, %sh4 : i32
      %o2 = arith.shrsi %r2, %sh4 : i32
      %o3 = arith.shrsi %r3, %sh4 : i32
      memref.store %o0, %out[%i0] : memref<16xi32>
      memref.store %o1, %out[%i1] : memref<16xi32>
      memref.store %o2, %out[%i2] : memref<16xi32>
      memref.store %o3, %out[%i3] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // AV2 Rectangular 4x8 (4 cols x 8 rows) 2D DCT-II
  // =========================================================================
  func.func @av2_fdct4x8(%in: memref<32xi32>, %out: memref<32xi32>) {
    %tmp = memref.alloca() : memref<32xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index
    %c16 = arith.constant 16 : index
    %c20 = arith.constant 20 : index
    %c24 = arith.constant 24 : index
    %c28 = arith.constant 28 : index
    %sh4 = arith.constant 4 : i32

    scf.for %r = %c0 to %c8 step %c1 {
      %b = arith.muli %r, %c4 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %v0 = memref.load %in[%i0] : memref<32xi32>
      %v1 = memref.load %in[%i1] : memref<32xi32>
      %v2 = memref.load %in[%i2] : memref<32xi32>
      %v3 = memref.load %in[%i3] : memref<32xi32>
      %s0 = arith.shli %v0, %sh4 : i32
      %s1 = arith.shli %v1, %sh4 : i32
      %s2 = arith.shli %v2, %sh4 : i32
      %s3 = arith.shli %v3, %sh4 : i32
      %y0, %y1, %y2, %y3 = func.call @fdct4_1d(%s0, %s1, %s2, %s3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      memref.store %y0, %tmp[%i0] : memref<32xi32>
      memref.store %y1, %tmp[%i1] : memref<32xi32>
      memref.store %y2, %tmp[%i2] : memref<32xi32>
      memref.store %y3, %tmp[%i3] : memref<32xi32>
    }

    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %i4 = arith.addi %c, %c16 : index
      %i5 = arith.addi %c, %c20 : index
      %i6 = arith.addi %c, %c24 : index
      %i7 = arith.addi %c, %c28 : index
      %v0 = memref.load %tmp[%i0] : memref<32xi32>
      %v1 = memref.load %tmp[%i1] : memref<32xi32>
      %v2 = memref.load %tmp[%i2] : memref<32xi32>
      %v3 = memref.load %tmp[%i3] : memref<32xi32>
      %v4 = memref.load %tmp[%i4] : memref<32xi32>
      %v5 = memref.load %tmp[%i5] : memref<32xi32>
      %v6 = memref.load %tmp[%i6] : memref<32xi32>
      %v7 = memref.load %tmp[%i7] : memref<32xi32>
      %y0, %y1, %y2, %y3, %y4, %y5, %y6, %y7 =
          func.call @fdct8_1d(%v0, %v1, %v2, %v3, %v4, %v5, %v6, %v7)
          : (i32, i32, i32, i32, i32, i32, i32, i32)
            -> (i32, i32, i32, i32, i32, i32, i32, i32)
      memref.store %y0, %out[%i0] : memref<32xi32>
      memref.store %y1, %out[%i1] : memref<32xi32>
      memref.store %y2, %out[%i2] : memref<32xi32>
      memref.store %y3, %out[%i3] : memref<32xi32>
      memref.store %y4, %out[%i4] : memref<32xi32>
      memref.store %y5, %out[%i5] : memref<32xi32>
      memref.store %y6, %out[%i6] : memref<32xi32>
      memref.store %y7, %out[%i7] : memref<32xi32>
    }
    return
  }

  func.func @av2_idct4x8(%in: memref<32xi32>, %out: memref<32xi32>) {
    %tmp = memref.alloca() : memref<32xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index
    %c16 = arith.constant 16 : index
    %c20 = arith.constant 20 : index
    %c24 = arith.constant 24 : index
    %c28 = arith.constant 28 : index
    %c64 = arith.constant 64 : i32
    %sh7 = arith.constant 7 : i32

    scf.for %c = %c0 to %c4 step %c1 {
      %i0 = arith.addi %c, %c0 : index
      %i1 = arith.addi %c, %c4 : index
      %i2 = arith.addi %c, %c8 : index
      %i3 = arith.addi %c, %c12 : index
      %i4 = arith.addi %c, %c16 : index
      %i5 = arith.addi %c, %c20 : index
      %i6 = arith.addi %c, %c24 : index
      %i7 = arith.addi %c, %c28 : index
      %v0 = memref.load %in[%i0] : memref<32xi32>
      %v1 = memref.load %in[%i1] : memref<32xi32>
      %v2 = memref.load %in[%i2] : memref<32xi32>
      %v3 = memref.load %in[%i3] : memref<32xi32>
      %v4 = memref.load %in[%i4] : memref<32xi32>
      %v5 = memref.load %in[%i5] : memref<32xi32>
      %v6 = memref.load %in[%i6] : memref<32xi32>
      %v7 = memref.load %in[%i7] : memref<32xi32>
      %x0, %x1, %x2, %x3, %x4, %x5, %x6, %x7 =
          func.call @idct8_1d(%v0, %v1, %v2, %v3, %v4, %v5, %v6, %v7)
          : (i32, i32, i32, i32, i32, i32, i32, i32)
            -> (i32, i32, i32, i32, i32, i32, i32, i32)
      memref.store %x0, %tmp[%i0] : memref<32xi32>
      memref.store %x1, %tmp[%i1] : memref<32xi32>
      memref.store %x2, %tmp[%i2] : memref<32xi32>
      memref.store %x3, %tmp[%i3] : memref<32xi32>
      memref.store %x4, %tmp[%i4] : memref<32xi32>
      memref.store %x5, %tmp[%i5] : memref<32xi32>
      memref.store %x6, %tmp[%i6] : memref<32xi32>
      memref.store %x7, %tmp[%i7] : memref<32xi32>
    }

    scf.for %r = %c0 to %c8 step %c1 {
      %b = arith.muli %r, %c4 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index
      %v0 = memref.load %tmp[%i0] : memref<32xi32>
      %v1 = memref.load %tmp[%i1] : memref<32xi32>
      %v2 = memref.load %tmp[%i2] : memref<32xi32>
      %v3 = memref.load %tmp[%i3] : memref<32xi32>
      %x0, %x1, %x2, %x3 = func.call @idct4_1d(%v0, %v1, %v2, %v3)
          : (i32, i32, i32, i32) -> (i32, i32, i32, i32)
      %r0 = arith.addi %x0, %c64 : i32
      %r1 = arith.addi %x1, %c64 : i32
      %r2 = arith.addi %x2, %c64 : i32
      %r3 = arith.addi %x3, %c64 : i32
      %o0 = arith.shrsi %r0, %sh7 : i32
      %o1 = arith.shrsi %r1, %sh7 : i32
      %o2 = arith.shrsi %r2, %sh7 : i32
      %o3 = arith.shrsi %r3, %sh7 : i32
      memref.store %o0, %out[%i0] : memref<32xi32>
      memref.store %o1, %out[%i1] : memref<32xi32>
      memref.store %o2, %out[%i2] : memref<32xi32>
      memref.store %o3, %out[%i3] : memref<32xi32>
    }
    return
  }

  // =========================================================================
  // AV2 64x64 2D DCT-II with Spec-Exact 32x32 High-Frequency Zero-Out
  // Uses pure-integer Q12 cosine interpolation from fill_cos64_tab (0 libm).
  // =========================================================================
  func.func private @dct64_coeff(%tab: memref<33xi32>, %k: i32, %n: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c64 = arith.constant 64 : i32
    %c128 = arith.constant 128 : i32
    %c255 = arith.constant 255 : i32
    %c256 = arith.constant 256 : i32
    %c2896 = arith.constant 2896 : i32

    %is_dc = arith.cmpi eq, %k, %c0 : i32
    %res = scf.if %is_dc -> (i32) {
      scf.yield %c2896 : i32
    } else {
      %n2 = arith.shli %n, %c1 : i32
      %n2p1 = arith.addi %n2, %c1 : i32
      %ang = arith.muli %n2p1, %k : i32
      %m256 = arith.andi %ang, %c255 : i32
      %gt128 = arith.cmpi sgt, %m256, %c128 : i32
      %m128_alt = arith.subi %c256, %m256 : i32
      %m128 = arith.select %gt128, %m128_alt, %m256 : i32
      %gt64 = arith.cmpi sgt, %m128, %c64 : i32
      %m64_alt = arith.subi %c128, %m128 : i32
      %m64 = arith.select %gt64, %m64_alt, %m128 : i32

      %half = arith.shrsi %m64, %c1 : i32
      %odd = arith.andi %m64, %c1 : i32
      %is_odd = arith.cmpi ne, %odd, %c0 : i32
      %idx0 = arith.index_cast %half : i32 to index
      %v0 = memref.load %tab[%idx0] : memref<33xi32>
      %mag = scf.if %is_odd -> (i32) {
        %hp1 = arith.addi %half, %c1 : i32
        %idx1 = arith.index_cast %hp1 : i32 to index
        %v1 = memref.load %tab[%idx1] : memref<33xi32>
        %sum = arith.addi %v0, %v1 : i32
        %rnd = arith.addi %sum, %c1 : i32
        %avg = arith.shrsi %rnd, %c1 : i32
        scf.yield %avg : i32
      } else {
        scf.yield %v0 : i32
      }
      %nmag = arith.subi %c0, %mag : i32
      %val = arith.select %gt64, %nmag, %mag : i32
      scf.yield %val : i32
    }
    return %res : i32
  }

  func.func @av2_fdct64x64(%in: memref<4096xi32>, %out: memref<4096xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %tmp = memref.alloca() : memref<2048xi32> // 64 rows x 32 kept low-freq cols
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c32 = arith.constant 32 : index
    %c64 = arith.constant 64 : index
    %c4096 = arith.constant 4096 : index
    %c0_i32 = arith.constant 0 : i32
    %c2_i32 = arith.constant 2 : i32

    scf.for %z = %c0 to %c4096 step %c1 {
      memref.store %c0_i32, %out[%z] : memref<4096xi32>
    }

    // Row pass (64 rows x 32 low-freq outputs)
    scf.for %r = %c0 to %c64 step %c1 {
      %rb64 = arith.muli %r, %c64 : index
      %rb32 = arith.muli %r, %c32 : index
      scf.for %k = %c0 to %c32 step %c1 {
        %k_i32 = arith.index_cast %k : index to i32
        %sum = scf.for %n = %c0 to %c64 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %n_i32 = arith.index_cast %n : index to i32
          %iidx = arith.addi %rb64, %n : index
          %v = memref.load %in[%iidx] : memref<4096xi32>
          %vs = arith.shli %v, %c2_i32 : i32
          %w = func.call @dct64_coeff(%tab, %k_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
          %p = arith.muli %vs, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %y = func.call @round_shift12(%sum) : (i32) -> i32
        %tidx = arith.addi %rb32, %k : index
        memref.store %y, %tmp[%tidx] : memref<2048xi32>
      }
    }

    // Column pass (32 low-freq cols x 32 low-freq rows)
    scf.for %c = %c0 to %c32 step %c1 {
      scf.for %k = %c0 to %c32 step %c1 {
        %k_i32 = arith.index_cast %k : index to i32
        %sum = scf.for %n = %c0 to %c64 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %n_i32 = arith.index_cast %n : index to i32
          %nb32 = arith.muli %n, %c32 : index
          %iidx = arith.addi %nb32, %c : index
          %v = memref.load %tmp[%iidx] : memref<2048xi32>
          %w = func.call @dct64_coeff(%tab, %k_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %y = func.call @round_shift12(%sum) : (i32) -> i32
        %kb64 = arith.muli %k, %c64 : index
        %oidx = arith.addi %kb64, %c : index
        memref.store %y, %out[%oidx] : memref<4096xi32>
      }
    }
    return
  }

  func.func @av2_idct64x64(%in: memref<4096xi32>, %out: memref<4096xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %tmp = memref.alloca() : memref<2048xi32> // 64 rows x 32 non-zero cols
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c32 = arith.constant 32 : index
    %c64 = arith.constant 64 : index
    %c0_i32 = arith.constant 0 : i32

    // Column pass (32 non-zero cols -> 64 spatial rows)
    scf.for %c = %c0 to %c32 step %c1 {
      scf.for %n = %c0 to %c64 step %c1 {
        %n_i32 = arith.index_cast %n : index to i32
        %sum = scf.for %k = %c0 to %c32 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %k_i32 = arith.index_cast %k : index to i32
          %kb64 = arith.muli %k, %c64 : index
          %iidx = arith.addi %kb64, %c : index
          %v = memref.load %in[%iidx] : memref<4096xi32>
          %w = func.call @dct64_coeff(%tab, %k_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %x = func.call @round_shift12(%sum) : (i32) -> i32
        %nb32 = arith.muli %n, %c32 : index
        %tidx = arith.addi %nb32, %c : index
        memref.store %x, %tmp[%tidx] : memref<2048xi32>
      }
    }

    // Row pass (64 spatial rows x 64 spatial cols, >>12 from 32*32*4 = 4096)
    scf.for %r = %c0 to %c64 step %c1 {
      %rb32 = arith.muli %r, %c32 : index
      %rb64 = arith.muli %r, %c64 : index
      scf.for %n = %c0 to %c64 step %c1 {
        %n_i32 = arith.index_cast %n : index to i32
        %sum = scf.for %k = %c0 to %c32 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %k_i32 = arith.index_cast %k : index to i32
          %tidx = arith.addi %rb32, %k : index
          %v = memref.load %tmp[%tidx] : memref<2048xi32>
          %w = func.call @dct64_coeff(%tab, %k_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %x1 = func.call @round_shift12(%sum) : (i32) -> i32
        %x = func.call @round_shift12(%x1) : (i32) -> i32
        %oidx = arith.addi %rb64, %n : index
        memref.store %x, %out[%oidx] : memref<4096xi32>
      }
    }
    return
  }

  // Fast even-odd butterfly 64x64 FDCT keeping top-left 16x16 (dense 256xi32, unitary-matched to 32x32)
  func.func @av2_fdct64x64_16(%in: memref<4096xi32>, %out: memref<256xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %cmat = memref.alloca() : memref<512xi32> // [k=0..15][n=0..31]
    %tmp = memref.alloca() : memref<1024xi32> // 64 rows x 16 cols
    %ev = memref.alloca() : memref<32xi32>
    %od = memref.alloca() : memref<32xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c16 = arith.constant 16 : index
    %c32 = arith.constant 32 : index
    %c63 = arith.constant 63 : index
    %c64 = arith.constant 64 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32

    scf.for %k = %c0 to %c16 step %c1 {
      %k_i32 = arith.index_cast %k : index to i32
      %kb32 = arith.muli %k, %c32 : index
      scf.for %n = %c0 to %c32 step %c1 {
        %n_i32 = arith.index_cast %n : index to i32
        %w = func.call @dct64_coeff(%tab, %k_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %cidx = arith.addi %kb32, %n : index
        memref.store %w, %cmat[%cidx] : memref<512xi32>
      }
    }

    // Row pass: 64 rows -> 16 cols
    scf.for %r = %c0 to %c64 step %c1 {
      %rb64 = arith.muli %r, %c64 : index
      %rb16 = arith.muli %r, %c16 : index
      scf.for %n = %c0 to %c32 step %c1 {
        %i0 = arith.addi %rb64, %n : index
        %nr = arith.subi %c63, %n : index
        %i1 = arith.addi %rb64, %nr : index
        %v0 = memref.load %in[%i0] : memref<4096xi32>
        %v1 = memref.load %in[%i1] : memref<4096xi32>
        %s0 = arith.shli %v0, %c1_i32 : i32
        %s1 = arith.shli %v1, %c1_i32 : i32
        %sum_eo = arith.addi %s0, %s1 : i32
        %dif_eo = arith.subi %s0, %s1 : i32
        memref.store %sum_eo, %ev[%n] : memref<32xi32>
        memref.store %dif_eo, %od[%n] : memref<32xi32>
      }
      scf.for %k = %c0 to %c16 step %c2 {
        %kb32 = arith.muli %k, %c32 : index
        %s_e = scf.for %n = %c0 to %c32 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %v = memref.load %ev[%n] : memref<32xi32>
          %cidx = arith.addi %kb32, %n : index
          %w = memref.load %cmat[%cidx] : memref<512xi32>
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %ye = func.call @round_shift12(%s_e) : (i32) -> i32
        %te = arith.addi %rb16, %k : index
        memref.store %ye, %tmp[%te] : memref<1024xi32>
        %kp1 = arith.addi %k, %c1 : index
        %kb32_o = arith.muli %kp1, %c32 : index
        %s_o = scf.for %n = %c0 to %c32 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %v = memref.load %od[%n] : memref<32xi32>
          %cidx = arith.addi %kb32_o, %n : index
          %w = memref.load %cmat[%cidx] : memref<512xi32>
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %yo = func.call @round_shift12(%s_o) : (i32) -> i32
        %to = arith.addi %rb16, %kp1 : index
        memref.store %yo, %tmp[%to] : memref<1024xi32>
      }
    }

    // Column pass: 16 cols -> 16x16 dense output
    scf.for %c = %c0 to %c16 step %c1 {
      scf.for %n = %c0 to %c32 step %c1 {
        %nb0 = arith.muli %n, %c16 : index
        %i0 = arith.addi %nb0, %c : index
        %nr = arith.subi %c63, %n : index
        %nb1 = arith.muli %nr, %c16 : index
        %i1 = arith.addi %nb1, %c : index
        %v0 = memref.load %tmp[%i0] : memref<1024xi32>
        %v1 = memref.load %tmp[%i1] : memref<1024xi32>
        %sum_eo = arith.addi %v0, %v1 : i32
        %dif_eo = arith.subi %v0, %v1 : i32
        memref.store %sum_eo, %ev[%n] : memref<32xi32>
        memref.store %dif_eo, %od[%n] : memref<32xi32>
      }
      scf.for %k = %c0 to %c16 step %c2 {
        %kb32 = arith.muli %k, %c32 : index
        %s_e = scf.for %n = %c0 to %c32 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %v = memref.load %ev[%n] : memref<32xi32>
          %cidx = arith.addi %kb32, %n : index
          %w = memref.load %cmat[%cidx] : memref<512xi32>
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %ye = func.call @round_shift12(%s_e) : (i32) -> i32
        %kb16 = arith.muli %k, %c16 : index
        %oe = arith.addi %kb16, %c : index
        memref.store %ye, %out[%oe] : memref<256xi32>
        %kp1 = arith.addi %k, %c1 : index
        %kb32_o = arith.muli %kp1, %c32 : index
        %s_o = scf.for %n = %c0 to %c32 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %v = memref.load %od[%n] : memref<32xi32>
          %cidx = arith.addi %kb32_o, %n : index
          %w = memref.load %cmat[%cidx] : memref<512xi32>
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %yo = func.call @round_shift12(%s_o) : (i32) -> i32
        %kb16_o = arith.muli %kp1, %c16 : index
        %oo = arith.addi %kb16_o, %c : index
        memref.store %yo, %out[%oo] : memref<256xi32>
      }
    }
    return
  }

  func.func @av2_idct64x64_16(%in: memref<256xi32>, %out: memref<4096xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %ce = memref.alloca() : memref<256xi32> // [n=0..31][j=0..7]
    %co = memref.alloca() : memref<256xi32>
    %tmp = memref.alloca() : memref<1024xi32> // 64 rows x 16 cols
    %ve = memref.alloca() : memref<8xi32>
    %vo = memref.alloca() : memref<8xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c8 = arith.constant 8 : index
    %c16 = arith.constant 16 : index
    %c32 = arith.constant 32 : index
    %c63 = arith.constant 63 : index
    %c64 = arith.constant 64 : index
    %c0_i32 = arith.constant 0 : i32
    %c1024_i32 = arith.constant 1024 : i32
    %c11_i32 = arith.constant 11 : i32

    scf.for %n = %c0 to %c32 step %c1 {
      %n_i32 = arith.index_cast %n : index to i32
      %nb8 = arith.muli %n, %c8 : index
      scf.for %j = %c0 to %c8 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ke_i32 = arith.index_cast %ke : index to i32
        %ko_i32 = arith.index_cast %ko : index to i32
        %we = func.call @dct64_coeff(%tab, %ke_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %wo = func.call @dct64_coeff(%tab, %ko_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %idx = arith.addi %nb8, %j : index
        memref.store %we, %ce[%idx] : memref<256xi32>
        memref.store %wo, %co[%idx] : memref<256xi32>
      }
    }

    scf.for %c = %c0 to %c16 step %c1 {
      scf.for %j = %c0 to %c8 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %keb = arith.muli %ke, %c16 : index
        %kob = arith.muli %ko, %c16 : index
        %ie = arith.addi %keb, %c : index
        %io = arith.addi %kob, %c : index
        %v_e = memref.load %in[%ie] : memref<256xi32>
        %v_o = memref.load %in[%io] : memref<256xi32>
        memref.store %v_e, %ve[%j] : memref<8xi32>
        memref.store %v_o, %vo[%j] : memref<8xi32>
      }
      scf.for %n = %c0 to %c32 step %c1 {
        %nb8 = arith.muli %n, %c8 : index
        %se, %so = scf.for %j = %c0 to %c8 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
          %v_e = memref.load %ve[%j] : memref<8xi32>
          %v_o = memref.load %vo[%j] : memref<8xi32>
          %cidx = arith.addi %nb8, %j : index
          %we = memref.load %ce[%cidx] : memref<256xi32>
          %wo = memref.load %co[%cidx] : memref<256xi32>
          %pe = arith.muli %v_e, %we : i32
          %po = arith.muli %v_o, %wo : i32
          %nae = arith.addi %ae, %pe : i32
          %nao = arith.addi %ao, %po : i32
          scf.yield %nae, %nao : i32, i32
        }
        %sp = arith.addi %se, %so : i32
        %sm = arith.subi %se, %so : i32
        %xp = func.call @round_shift12(%sp) : (i32) -> i32
        %xm = func.call @round_shift12(%sm) : (i32) -> i32
        %nb16 = arith.muli %n, %c16 : index
        %t0 = arith.addi %nb16, %c : index
        %nr = arith.subi %c63, %n : index
        %nrb16 = arith.muli %nr, %c16 : index
        %t1 = arith.addi %nrb16, %c : index
        memref.store %xp, %tmp[%t0] : memref<1024xi32>
        memref.store %xm, %tmp[%t1] : memref<1024xi32>
      }
    }

    scf.for %r = %c0 to %c64 step %c1 {
      %rb16 = arith.muli %r, %c16 : index
      %rb64 = arith.muli %r, %c64 : index
      scf.for %j = %c0 to %c8 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ie = arith.addi %rb16, %ke : index
        %io = arith.addi %rb16, %ko : index
        %v_e = memref.load %tmp[%ie] : memref<1024xi32>
        %v_o = memref.load %tmp[%io] : memref<1024xi32>
        memref.store %v_e, %ve[%j] : memref<8xi32>
        memref.store %v_o, %vo[%j] : memref<8xi32>
      }
      scf.for %n = %c0 to %c32 step %c1 {
        %nb8 = arith.muli %n, %c8 : index
        %se, %so = scf.for %j = %c0 to %c8 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
          %v_e = memref.load %ve[%j] : memref<8xi32>
          %v_o = memref.load %vo[%j] : memref<8xi32>
          %cidx = arith.addi %nb8, %j : index
          %we = memref.load %ce[%cidx] : memref<256xi32>
          %wo = memref.load %co[%cidx] : memref<256xi32>
          %pe = arith.muli %v_e, %we : i32
          %po = arith.muli %v_o, %wo : i32
          %nae = arith.addi %ae, %pe : i32
          %nao = arith.addi %ao, %po : i32
          scf.yield %nae, %nao : i32, i32
        }
        %sp = arith.addi %se, %so : i32
        %sm = arith.subi %se, %so : i32
        %xp = func.call @round_shift12(%sp) : (i32) -> i32
        %xm = func.call @round_shift12(%sm) : (i32) -> i32
        %xpr = arith.addi %xp, %c1024_i32 : i32
        %xmr = arith.addi %xm, %c1024_i32 : i32
        %vp = arith.shrsi %xpr, %c11_i32 : i32
        %vm = arith.shrsi %xmr, %c11_i32 : i32
        %o0 = arith.addi %rb64, %n : index
        %nr = arith.subi %c63, %n : index
        %o1 = arith.addi %rb64, %nr : index
        memref.store %vp, %out[%o0] : memref<4096xi32>
        memref.store %vm, %out[%o1] : memref<4096xi32>
      }
    }
    return
  }

  func.func @av2_idct64x64_8(%in: memref<256xi32>, %out: memref<4096xi32>) {
    %tab = memref.alloca() : memref<33xi32>
    %ce = memref.alloca() : memref<128xi32> // [n=0..31][j=0..3]
    %co = memref.alloca() : memref<128xi32>
    %tmp = memref.alloca() : memref<512xi32> // 64 rows x 8 cols
    %ve = memref.alloca() : memref<4xi32>
    %vo = memref.alloca() : memref<4xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c16 = arith.constant 16 : index
    %c32 = arith.constant 32 : index
    %c63 = arith.constant 63 : index
    %c64 = arith.constant 64 : index
    %c0_i32 = arith.constant 0 : i32
    %c1024_i32 = arith.constant 1024 : i32
    %c11_i32 = arith.constant 11 : i32

    scf.for %n = %c0 to %c32 step %c1 {
      %n_i32 = arith.index_cast %n : index to i32
      %nb4 = arith.muli %n, %c4 : index
      scf.for %j = %c0 to %c4 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ke_i32 = arith.index_cast %ke : index to i32
        %ko_i32 = arith.index_cast %ko : index to i32
        %we = func.call @dct64_coeff(%tab, %ke_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %wo = func.call @dct64_coeff(%tab, %ko_i32, %n_i32) : (memref<33xi32>, i32, i32) -> i32
        %idx = arith.addi %nb4, %j : index
        memref.store %we, %ce[%idx] : memref<128xi32>
        memref.store %wo, %co[%idx] : memref<128xi32>
      }
    }

    scf.for %c = %c0 to %c8 step %c1 {
      scf.for %j = %c0 to %c4 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %keb = arith.muli %ke, %c16 : index
        %kob = arith.muli %ko, %c16 : index
        %ie = arith.addi %keb, %c : index
        %io = arith.addi %kob, %c : index
        %v_e = memref.load %in[%ie] : memref<256xi32>
        %v_o = memref.load %in[%io] : memref<256xi32>
        memref.store %v_e, %ve[%j] : memref<4xi32>
        memref.store %v_o, %vo[%j] : memref<4xi32>
      }
      scf.for %n = %c0 to %c32 step %c1 {
        %nb4 = arith.muli %n, %c4 : index
        %se, %so = scf.for %j = %c0 to %c4 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
          %v_e = memref.load %ve[%j] : memref<4xi32>
          %v_o = memref.load %vo[%j] : memref<4xi32>
          %cidx = arith.addi %nb4, %j : index
          %we = memref.load %ce[%cidx] : memref<128xi32>
          %wo = memref.load %co[%cidx] : memref<128xi32>
          %pe = arith.muli %v_e, %we : i32
          %po = arith.muli %v_o, %wo : i32
          %nae = arith.addi %ae, %pe : i32
          %nao = arith.addi %ao, %po : i32
          scf.yield %nae, %nao : i32, i32
        }
        %sp = arith.addi %se, %so : i32
        %sm = arith.subi %se, %so : i32
        %xp = func.call @round_shift12(%sp) : (i32) -> i32
        %xm = func.call @round_shift12(%sm) : (i32) -> i32
        %nb8 = arith.muli %n, %c8 : index
        %t0 = arith.addi %nb8, %c : index
        %nr = arith.subi %c63, %n : index
        %nrb8 = arith.muli %nr, %c8 : index
        %t1 = arith.addi %nrb8, %c : index
        memref.store %xp, %tmp[%t0] : memref<512xi32>
        memref.store %xm, %tmp[%t1] : memref<512xi32>
      }
    }

    scf.for %r = %c0 to %c64 step %c1 {
      %rb8 = arith.muli %r, %c8 : index
      %rb64 = arith.muli %r, %c64 : index
      scf.for %j = %c0 to %c4 step %c1 {
        %ke = arith.muli %j, %c2 : index
        %ko = arith.addi %ke, %c1 : index
        %ie = arith.addi %rb8, %ke : index
        %io = arith.addi %rb8, %ko : index
        %v_e = memref.load %tmp[%ie] : memref<512xi32>
        %v_o = memref.load %tmp[%io] : memref<512xi32>
        memref.store %v_e, %ve[%j] : memref<4xi32>
        memref.store %v_o, %vo[%j] : memref<4xi32>
      }
      scf.for %n = %c0 to %c32 step %c1 {
        %nb4 = arith.muli %n, %c4 : index
        %se, %so = scf.for %j = %c0 to %c4 step %c1 iter_args(%ae = %c0_i32, %ao = %c0_i32) -> (i32, i32) {
          %v_e = memref.load %ve[%j] : memref<4xi32>
          %v_o = memref.load %vo[%j] : memref<4xi32>
          %cidx = arith.addi %nb4, %j : index
          %we = memref.load %ce[%cidx] : memref<128xi32>
          %wo = memref.load %co[%cidx] : memref<128xi32>
          %pe = arith.muli %v_e, %we : i32
          %po = arith.muli %v_o, %wo : i32
          %nae = arith.addi %ae, %pe : i32
          %nao = arith.addi %ao, %po : i32
          scf.yield %nae, %nao : i32, i32
        }
        %sp = arith.addi %se, %so : i32
        %sm = arith.subi %se, %so : i32
        %xp = func.call @round_shift12(%sp) : (i32) -> i32
        %xm = func.call @round_shift12(%sm) : (i32) -> i32
        %xpr = arith.addi %xp, %c1024_i32 : i32
        %xmr = arith.addi %xm, %c1024_i32 : i32
        %vp = arith.shrsi %xpr, %c11_i32 : i32
        %vm = arith.shrsi %xmr, %c11_i32 : i32
        %o0 = arith.addi %rb64, %n : index
        %nr = arith.subi %c63, %n : index
        %o1 = arith.addi %rb64, %nr : index
        memref.store %vp, %out[%o0] : memref<4096xi32>
        memref.store %vm, %out[%o1] : memref<4096xi32>
      }
    }
    return
  }

  // =========================================================================
  // General AV2 Rectangular 2D DCT-II (Covers 4x16, 16x4, 8x16, 16x8,
  // 16x32, 32x16, 32x64, 64x32 — all W, H in {4, 8, 16, 32, 64})
  // Applies AV2 high-frequency zero-out: keeps kw = min(w, 32), kh = min(h, 32).
  // =========================================================================
  func.func private @dct_n_coeff(
      %tab: memref<33xi32>, %n_size: i32, %k: i32, %n: i32) -> i32 {
    %c64 = arith.constant 64 : i32
    %step = arith.divsi %c64, %n_size : i32
    %k_eff = arith.muli %k, %step : i32
    %w = func.call @dct64_coeff(%tab, %k_eff, %n) : (memref<33xi32>, i32, i32) -> i32
    return %w : i32
  }

  func.func @av2_fdct_rect(
      %in: memref<4096xi32>, %out: memref<4096xi32>, %w: i32, %h: i32) {
    %tab = memref.alloca() : memref<33xi32>
    %tmp = memref.alloca() : memref<2048xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c0_i32 = arith.constant 0 : i32
    %c2_i32 = arith.constant 2 : i32
    %c32_i32 = arith.constant 32 : i32

    %w_gt32 = arith.cmpi sgt, %w, %c32_i32 : i32
    %kw_i32 = arith.select %w_gt32, %c32_i32, %w : i32
    %h_gt32 = arith.cmpi sgt, %h, %c32_i32 : i32
    %kh_i32 = arith.select %h_gt32, %c32_i32, %h : i32

    %wi = arith.index_cast %w : i32 to index
    %hi = arith.index_cast %h : i32 to index
    %kwi = arith.index_cast %kw_i32 : i32 to index
    %khi = arith.index_cast %kh_i32 : i32 to index
    %wh = arith.muli %wi, %hi : index

    // Zero output (enforces AV2 high-frequency zero-out outside kw x kh)
    scf.for %z = %c0 to %wh step %c1 {
      memref.store %c0_i32, %out[%z] : memref<4096xi32>
    }

    // Row pass: h rows x kw kept cols
    scf.for %r = %c0 to %hi step %c1 {
      %rb_w = arith.muli %r, %wi : index
      %rb_kw = arith.muli %r, %kwi : index
      scf.for %k = %c0 to %kwi step %c1 {
        %k_i32 = arith.index_cast %k : index to i32
        %sum = scf.for %n = %c0 to %wi step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %n_i32 = arith.index_cast %n : index to i32
          %iidx = arith.addi %rb_w, %n : index
          %v = memref.load %in[%iidx] : memref<4096xi32>
          %vs = arith.shli %v, %c2_i32 : i32
          %cw = func.call @dct_n_coeff(%tab, %w, %k_i32, %n_i32)
              : (memref<33xi32>, i32, i32, i32) -> i32
          %p = arith.muli %vs, %cw : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %y = func.call @round_shift12(%sum) : (i32) -> i32
        %tidx = arith.addi %rb_kw, %k : index
        memref.store %y, %tmp[%tidx] : memref<2048xi32>
      }
    }

    // Column pass: kw cols x kh kept rows
    scf.for %c = %c0 to %kwi step %c1 {
      scf.for %k = %c0 to %khi step %c1 {
        %k_i32 = arith.index_cast %k : index to i32
        %sum = scf.for %n = %c0 to %hi step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %n_i32 = arith.index_cast %n : index to i32
          %nb = arith.muli %n, %kwi : index
          %iidx = arith.addi %nb, %c : index
          %v = memref.load %tmp[%iidx] : memref<2048xi32>
          %cw = func.call @dct_n_coeff(%tab, %h, %k_i32, %n_i32)
              : (memref<33xi32>, i32, i32, i32) -> i32
          %p = arith.muli %v, %cw : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %y = func.call @round_shift12(%sum) : (i32) -> i32
        %kb = arith.muli %k, %wi : index
        %oidx = arith.addi %kb, %c : index
        memref.store %y, %out[%oidx] : memref<4096xi32>
      }
    }
    return
  }

  func.func @av2_idct_rect(
      %in: memref<4096xi32>, %out: memref<4096xi32>, %w: i32, %h: i32) {
    %tab = memref.alloca() : memref<33xi32>
    %tmp = memref.alloca() : memref<2048xi32>
    func.call @fill_cos64_tab(%tab) : (memref<33xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c32_i32 = arith.constant 32 : i32

    %w_gt32 = arith.cmpi sgt, %w, %c32_i32 : i32
    %kw_i32 = arith.select %w_gt32, %c32_i32, %w : i32
    %h_gt32 = arith.cmpi sgt, %h, %c32_i32 : i32
    %kh_i32 = arith.select %h_gt32, %c32_i32, %h : i32

    %wi = arith.index_cast %w : i32 to index
    %hi = arith.index_cast %h : i32 to index
    %kwi = arith.index_cast %kw_i32 : i32 to index
    %khi = arith.index_cast %kh_i32 : i32 to index

    // Compute exact normalization divisor: w * h (rounded division via half = (w*h)/2)
    %wh_i32 = arith.muli %w, %h : i32
    %half = arith.shrsi %wh_i32, %c1_i32 : i32
    %neg_half = arith.subi %c0_i32, %half : i32

    // Column pass: kw non-zero cols -> h spatial rows
    scf.for %c = %c0 to %kwi step %c1 {
      scf.for %n = %c0 to %hi step %c1 {
        %n_i32 = arith.index_cast %n : index to i32
        %sum = scf.for %k = %c0 to %khi step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %k_i32 = arith.index_cast %k : index to i32
          %kb = arith.muli %k, %wi : index
          %iidx = arith.addi %kb, %c : index
          %v = memref.load %in[%iidx] : memref<4096xi32>
          %cw = func.call @dct_n_coeff(%tab, %h, %k_i32, %n_i32)
              : (memref<33xi32>, i32, i32, i32) -> i32
          %p = arith.muli %v, %cw : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %x = func.call @round_shift12(%sum) : (i32) -> i32
        %nb = arith.muli %n, %kwi : index
        %tidx = arith.addi %nb, %c : index
        memref.store %x, %tmp[%tidx] : memref<2048xi32>
      }
    }

    // Row pass: h spatial rows x w spatial cols
    scf.for %r = %c0 to %hi step %c1 {
      %rb_kw = arith.muli %r, %kwi : index
      %rb_w = arith.muli %r, %wi : index
      scf.for %n = %c0 to %wi step %c1 {
        %n_i32 = arith.index_cast %n : index to i32
        %sum = scf.for %k = %c0 to %kwi step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %k_i32 = arith.index_cast %k : index to i32
          %tidx = arith.addi %rb_kw, %k : index
          %v = memref.load %tmp[%tidx] : memref<2048xi32>
          %cw = func.call @dct_n_coeff(%tab, %w, %k_i32, %n_i32)
              : (memref<33xi32>, i32, i32, i32) -> i32
          %p = arith.muli %v, %cw : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %x1 = func.call @round_shift12(%sum) : (i32) -> i32
        %is_neg = arith.cmpi slt, %x1, %c0_i32 : i32
        %bias = arith.select %is_neg, %neg_half, %half : i32
        %xr = arith.addi %x1, %bias : i32
        %x = arith.divsi %xr, %wh_i32 : i32
        %oidx = arith.addi %rb_w, %n : index
        memref.store %x, %out[%oidx] : memref<4096xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Switchable 32x32 24x24 Forward & Inverse Transforms
  // tx_type: 0=DCT_DCT, 1=ADST_DCT (row=ADST, col=DCT),
  //          2=DCT_ADST (row=DCT, col=ADST), 3=ADST_ADST
  // Exact 1D norm = 4.0 (matches av2_fdct32x32_24), 2D norm = 512 (>>9)
  // =========================================================================
  func.func private @fill_sin65_tab(%tab: memref<33xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c6 = arith.constant 6 : index
    %c7 = arith.constant 7 : index
    %c8 = arith.constant 8 : index
    %c9 = arith.constant 9 : index
    %c10 = arith.constant 10 : index
    %c11 = arith.constant 11 : index
    %c12 = arith.constant 12 : index
    %c13 = arith.constant 13 : index
    %c14 = arith.constant 14 : index
    %c15 = arith.constant 15 : index
    %c16 = arith.constant 16 : index
    %c17 = arith.constant 17 : index
    %c18 = arith.constant 18 : index
    %c19 = arith.constant 19 : index
    %c20 = arith.constant 20 : index
    %c21 = arith.constant 21 : index
    %c22 = arith.constant 22 : index
    %c23 = arith.constant 23 : index
    %c24 = arith.constant 24 : index
    %c25 = arith.constant 25 : index
    %c26 = arith.constant 26 : index
    %c27 = arith.constant 27 : index
    %c28 = arith.constant 28 : index
    %c29 = arith.constant 29 : index
    %c30 = arith.constant 30 : index
    %c31 = arith.constant 31 : index
    %c32 = arith.constant 32 : index
    %v0  = arith.constant 0    : i32
    %v1  = arith.constant 196  : i32
    %v2  = arith.constant 392  : i32
    %v3  = arith.constant 587  : i32
    %v4  = arith.constant 781  : i32
    %v5  = arith.constant 973  : i32
    %v6  = arith.constant 1162 : i32
    %v7  = arith.constant 1349 : i32
    %v8  = arith.constant 1533 : i32
    %v9  = arith.constant 1713 : i32
    %v10 = arith.constant 1889 : i32
    %v11 = arith.constant 2060 : i32
    %v12 = arith.constant 2227 : i32
    %v13 = arith.constant 2389 : i32
    %v14 = arith.constant 2545 : i32
    %v15 = arith.constant 2695 : i32
    %v16 = arith.constant 2839 : i32
    %v17 = arith.constant 2976 : i32
    %v18 = arith.constant 3106 : i32
    %v19 = arith.constant 3229 : i32
    %v20 = arith.constant 3345 : i32
    %v21 = arith.constant 3453 : i32
    %v22 = arith.constant 3552 : i32
    %v23 = arith.constant 3643 : i32
    %v24 = arith.constant 3726 : i32
    %v25 = arith.constant 3800 : i32
    %v26 = arith.constant 3865 : i32
    %v27 = arith.constant 3922 : i32
    %v28 = arith.constant 3969 : i32
    %v29 = arith.constant 4006 : i32
    %v30 = arith.constant 4035 : i32
    %v31 = arith.constant 4054 : i32
    %v32 = arith.constant 4063 : i32
    memref.store %v0,  %tab[%c0]  : memref<33xi32>
    memref.store %v1,  %tab[%c1]  : memref<33xi32>
    memref.store %v2,  %tab[%c2]  : memref<33xi32>
    memref.store %v3,  %tab[%c3]  : memref<33xi32>
    memref.store %v4,  %tab[%c4]  : memref<33xi32>
    memref.store %v5,  %tab[%c5]  : memref<33xi32>
    memref.store %v6,  %tab[%c6]  : memref<33xi32>
    memref.store %v7,  %tab[%c7]  : memref<33xi32>
    memref.store %v8,  %tab[%c8]  : memref<33xi32>
    memref.store %v9,  %tab[%c9]  : memref<33xi32>
    memref.store %v10, %tab[%c10] : memref<33xi32>
    memref.store %v11, %tab[%c11] : memref<33xi32>
    memref.store %v12, %tab[%c12] : memref<33xi32>
    memref.store %v13, %tab[%c13] : memref<33xi32>
    memref.store %v14, %tab[%c14] : memref<33xi32>
    memref.store %v15, %tab[%c15] : memref<33xi32>
    memref.store %v16, %tab[%c16] : memref<33xi32>
    memref.store %v17, %tab[%c17] : memref<33xi32>
    memref.store %v18, %tab[%c18] : memref<33xi32>
    memref.store %v19, %tab[%c19] : memref<33xi32>
    memref.store %v20, %tab[%c20] : memref<33xi32>
    memref.store %v21, %tab[%c21] : memref<33xi32>
    memref.store %v22, %tab[%c22] : memref<33xi32>
    memref.store %v23, %tab[%c23] : memref<33xi32>
    memref.store %v24, %tab[%c24] : memref<33xi32>
    memref.store %v25, %tab[%c25] : memref<33xi32>
    memref.store %v26, %tab[%c26] : memref<33xi32>
    memref.store %v27, %tab[%c27] : memref<33xi32>
    memref.store %v28, %tab[%c28] : memref<33xi32>
    memref.store %v29, %tab[%c29] : memref<33xi32>
    memref.store %v30, %tab[%c30] : memref<33xi32>
    memref.store %v31, %tab[%c31] : memref<33xi32>
    memref.store %v32, %tab[%c32] : memref<33xi32>
    return
  }

  func.func private @adst32_coeff(%tab: memref<33xi32>, %k: i32, %n: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c2 = arith.constant 2 : i32
    %c32 = arith.constant 32 : i32
    %c65 = arith.constant 65 : i32
    %c130 = arith.constant 130 : i32
    %np1 = arith.addi %n, %c1 : i32
    %k2 = arith.muli %k, %c2 : i32
    %k2p1 = arith.addi %k2, %c1 : i32
    %prod = arith.muli %np1, %k2p1 : i32
    %p0 = arith.remsi %prod, %c130 : i32
    %ge65 = arith.cmpi sge, %p0, %c65 : i32
    %p1_sub = arith.subi %p0, %c65 : i32
    %p1 = arith.select %ge65, %p1_sub, %p0 : i32
    %gt32 = arith.cmpi sgt, %p1, %c32 : i32
    %p2_sub = arith.subi %c65, %p1 : i32
    %p2 = arith.select %gt32, %p2_sub, %p1 : i32
    %idx = arith.index_cast %p2 : i32 to index
    %mag = memref.load %tab[%idx] : memref<33xi32>
    %nmag = arith.subi %c0, %mag : i32
    %val = arith.select %ge65, %nmag, %mag : i32
    return %val : i32
  }

  // Fill forward 32x24 basis matrix mat[k*32 + n] for mode 0=DCT, 1=ADST, 2=FLIPADST
  func.func private @fill_tx32_mat_f(%mat: memref<768xi32>, %ctab: memref<33xi32>, %stab: memref<33xi32>, %mode: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c24 = arith.constant 24 : index
    %c31 = arith.constant 31 : index
    %c32 = arith.constant 32 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %is0 = arith.cmpi eq, %mode, %c0_i32 : i32
    scf.if %is0 {
      scf.for %k = %c0 to %c24 step %c1 {
        %ki = arith.index_cast %k : index to i32
        %kb = arith.muli %k, %c32 : index
        scf.for %n = %c0 to %c32 step %c1 {
          %ni = arith.index_cast %n : index to i32
          %w = func.call @dct32_coeff(%ctab, %ki, %ni) : (memref<33xi32>, i32, i32) -> i32
          %mi = arith.addi %kb, %n : index
          memref.store %w, %mat[%mi] : memref<768xi32>
        }
      }
    } else {
      %is1 = arith.cmpi eq, %mode, %c1_i32 : i32
      scf.if %is1 {
        scf.for %k = %c0 to %c24 step %c1 {
          %ki = arith.index_cast %k : index to i32
          %kb = arith.muli %k, %c32 : index
          scf.for %n = %c0 to %c32 step %c1 {
            %ni = arith.index_cast %n : index to i32
            %w = func.call @adst32_coeff(%stab, %ki, %ni) : (memref<33xi32>, i32, i32) -> i32
            %mi = arith.addi %kb, %n : index
            memref.store %w, %mat[%mi] : memref<768xi32>
          }
        }
      } else {
        scf.for %k = %c0 to %c24 step %c1 {
          %ki = arith.index_cast %k : index to i32
          %kb = arith.muli %k, %c32 : index
          scf.for %n = %c0 to %c32 step %c1 {
            %nr = arith.subi %c31, %n : index
            %nri = arith.index_cast %nr : index to i32
            %w = func.call @adst32_coeff(%stab, %ki, %nri) : (memref<33xi32>, i32, i32) -> i32
            %mi = arith.addi %kb, %n : index
            memref.store %w, %mat[%mi] : memref<768xi32>
          }
        }
      }
    }
    return
  }

  // Fill transposed inverse 32x24 basis matrix mat[n*24 + k] for stride-1 NEON dot products
  func.func private @fill_tx32_mat_t(%mat: memref<768xi32>, %ctab: memref<33xi32>, %stab: memref<33xi32>, %mode: i32, %kl: index) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c24 = arith.constant 24 : index
    %c31 = arith.constant 31 : index
    %c32 = arith.constant 32 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %is0 = arith.cmpi eq, %mode, %c0_i32 : i32
    scf.if %is0 {
      scf.for %n = %c0 to %c32 step %c1 {
        %ni = arith.index_cast %n : index to i32
        %nb = arith.muli %n, %c24 : index
        scf.for %k = %c0 to %kl step %c1 {
          %ki = arith.index_cast %k : index to i32
          %w = func.call @dct32_coeff(%ctab, %ki, %ni) : (memref<33xi32>, i32, i32) -> i32
          %mi = arith.addi %nb, %k : index
          memref.store %w, %mat[%mi] : memref<768xi32>
        }
      }
    } else {
      %is1 = arith.cmpi eq, %mode, %c1_i32 : i32
      scf.if %is1 {
        scf.for %n = %c0 to %c32 step %c1 {
          %ni = arith.index_cast %n : index to i32
          %nb = arith.muli %n, %c24 : index
          scf.for %k = %c0 to %kl step %c1 {
            %ki = arith.index_cast %k : index to i32
            %w = func.call @adst32_coeff(%stab, %ki, %ni) : (memref<33xi32>, i32, i32) -> i32
            %mi = arith.addi %nb, %k : index
            memref.store %w, %mat[%mi] : memref<768xi32>
          }
        }
      } else {
        scf.for %n = %c0 to %c32 step %c1 {
          %nr = arith.subi %c31, %n : index
          %nri = arith.index_cast %nr : index to i32
          %nb = arith.muli %n, %c24 : index
          scf.for %k = %c0 to %kl step %c1 {
            %ki = arith.index_cast %k : index to i32
            %w = func.call @adst32_coeff(%stab, %ki, %nri) : (memref<33xi32>, i32, i32) -> i32
            %mi = arith.addi %nb, %k : index
            memref.store %w, %mat[%mi] : memref<768xi32>
          }
        }
      }
    }
    return
  }

  memref.global "private" constant @tx32_mat_dct : memref<768xi32> = dense<[2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 2896, 4091, 4052, 3973, 3857, 3703, 3513, 3290, 3035, 2751, 2440, 2106, 1751, 1380, 995, 601, 201, -201, -601, -995, -1380, -1751, -2106, -2440, -2751, -3035, -3290, -3513, -3703, -3857, -3973, -4052, -4091, 4076, 3920, 3612, 3166, 2598, 1931, 1189, 401, -401, -1189, -1931, -2598, -3166, -3612, -3920, -4076, -4076, -3920, -3612, -3166, -2598, -1931, -1189, -401, 401, 1189, 1931, 2598, 3166, 3612, 3920, 4076, 4052, 3703, 3035, 2106, 995, -201, -1380, -2440, -3290, -3857, -4091, -3973, -3513, -2751, -1751, -601, 601, 1751, 2751, 3513, 3973, 4091, 3857, 3290, 2440, 1380, 201, -995, -2106, -3035, -3703, -4052, 4017, 3406, 2276, 799, -799, -2276, -3406, -4017, -4017, -3406, -2276, -799, 799, 2276, 3406, 4017, 4017, 3406, 2276, 799, -799, -2276, -3406, -4017, -4017, -3406, -2276, -799, 799, 2276, 3406, 4017, 3973, 3035, 1380, -601, -2440, -3703, -4091, -3513, -2106, -201, 1751, 3290, 4052, 3857, 2751, 995, -995, -2751, -3857, -4052, -3290, -1751, 201, 2106, 3513, 4091, 3703, 2440, 601, -1380, -3035, -3973, 3920, 2598, 401, -1931, -3612, -4076, -3166, -1189, 1189, 3166, 4076, 3612, 1931, -401, -2598, -3920, -3920, -2598, -401, 1931, 3612, 4076, 3166, 1189, -1189, -3166, -4076, -3612, -1931, 401, 2598, 3920, 3857, 2106, -601, -3035, -4091, -3290, -995, 1751, 3703, 3973, 2440, -201, -2751, -4052, -3513, -1380, 1380, 3513, 4052, 2751, 201, -2440, -3973, -3703, -1751, 995, 3290, 4091, 3035, 601, -2106, -3857, 3784, 1567, -1567, -3784, -3784, -1567, 1567, 3784, 3784, 1567, -1567, -3784, -3784, -1567, 1567, 3784, 3784, 1567, -1567, -3784, -3784, -1567, 1567, 3784, 3784, 1567, -1567, -3784, -3784, -1567, 1567, 3784, 3703, 995, -2440, -4091, -2751, 601, 3513, 3857, 1380, -2106, -4052, -3035, 201, 3290, 3973, 1751, -1751, -3973, -3290, -201, 3035, 4052, 2106, -1380, -3857, -3513, -601, 2751, 4091, 2440, -995, -3703, 3612, 401, -3166, -3920, -1189, 2598, 4076, 1931, -1931, -4076, -2598, 1189, 3920, 3166, -401, -3612, -3612, -401, 3166, 3920, 1189, -2598, -4076, -1931, 1931, 4076, 2598, -1189, -3920, -3166, 401, 3612, 3513, -201, -3703, -3290, 601, 3857, 3035, -995, -3973, -2751, 1380, 4052, 2440, -1751, -4091, -2106, 2106, 4091, 1751, -2440, -4052, -1380, 2751, 3973, 995, -3035, -3857, -601, 3290, 3703, 201, -3513, 3406, -799, -4017, -2276, 2276, 4017, 799, -3406, -3406, 799, 4017, 2276, -2276, -4017, -799, 3406, 3406, -799, -4017, -2276, 2276, 4017, 799, -3406, -3406, 799, 4017, 2276, -2276, -4017, -799, 3406, 3290, -1380, -4091, -995, 3513, 3035, -1751, -4052, -601, 3703, 2751, -2106, -3973, -201, 3857, 2440, -2440, -3857, 201, 3973, 2106, -2751, -3703, 601, 4052, 1751, -3035, -3513, 995, 4091, 1380, -3290, 3166, -1931, -3920, 401, 4076, 1189, -3612, -2598, 2598, 3612, -1189, -4076, -401, 3920, 1931, -3166, -3166, 1931, 3920, -401, -4076, -1189, 3612, 2598, -2598, -3612, 1189, 4076, 401, -3920, -1931, 3166, 3035, -2440, -3513, 1751, 3857, -995, -4052, 201, 4091, 601, -3973, -1380, 3703, 2106, -3290, -2751, 2751, 3290, -2106, -3703, 1380, 3973, -601, -4091, -201, 4052, 995, -3857, -1751, 3513, 2440, -3035, 2896, -2896, -2896, 2896, 2896, -2896, -2896, 2896, 2896, -2896, -2896, 2896, 2896, -2896, -2896, 2896, 2896, -2896, -2896, 2896, 2896, -2896, -2896, 2896, 2896, -2896, -2896, 2896, 2896, -2896, -2896, 2896, 2751, -3290, -2106, 3703, 1380, -3973, -601, 4091, -201, -4052, 995, 3857, -1751, -3513, 2440, 3035, -3035, -2440, 3513, 1751, -3857, -995, 4052, 201, -4091, 601, 3973, -1380, -3703, 2106, 3290, -2751, 2598, -3612, -1189, 4076, -401, -3920, 1931, 3166, -3166, -1931, 3920, 401, -4076, 1189, 3612, -2598, -2598, 3612, 1189, -4076, 401, 3920, -1931, -3166, 3166, 1931, -3920, -401, 4076, -1189, -3612, 2598, 2440, -3857, -201, 3973, -2106, -2751, 3703, 601, -4052, 1751, 3035, -3513, -995, 4091, -1380, -3290, 3290, 1380, -4091, 995, 3513, -3035, -1751, 4052, -601, -3703, 2751, 2106, -3973, 201, 3857, -2440, 2276, -4017, 799, 3406, -3406, -799, 4017, -2276, -2276, 4017, -799, -3406, 3406, 799, -4017, 2276, 2276, -4017, 799, 3406, -3406, -799, 4017, -2276, -2276, 4017, -799, -3406, 3406, 799, -4017, 2276, 2106, -4091, 1751, 2440, -4052, 1380, 2751, -3973, 995, 3035, -3857, 601, 3290, -3703, 201, 3513, -3513, -201, 3703, -3290, -601, 3857, -3035, -995, 3973, -2751, -1380, 4052, -2440, -1751, 4091, -2106, 1931, -4076, 2598, 1189, -3920, 3166, 401, -3612, 3612, -401, -3166, 3920, -1189, -2598, 4076, -1931, -1931, 4076, -2598, -1189, 3920, -3166, -401, 3612, -3612, 401, 3166, -3920, 1189, 2598, -4076, 1931, 1751, -3973, 3290, -201, -3035, 4052, -2106, -1380, 3857, -3513, 601, 2751, -4091, 2440, 995, -3703, 3703, -995, -2440, 4091, -2751, -601, 3513, -3857, 1380, 2106, -4052, 3035, 201, -3290, 3973, -1751]>
  memref.global "private" constant @tx32_mat_adst : memref<768xi32> = dense<[196, 392, 587, 781, 973, 1162, 1349, 1533, 1713, 1889, 2060, 2227, 2389, 2545, 2695, 2839, 2976, 3106, 3229, 3345, 3453, 3552, 3643, 3726, 3800, 3865, 3922, 3969, 4006, 4035, 4054, 4063, 587, 1162, 1713, 2227, 2695, 3106, 3453, 3726, 3922, 4035, 4063, 4006, 3865, 3643, 3345, 2976, 2545, 2060, 1533, 973, 392, -196, -781, -1349, -1889, -2389, -2839, -3229, -3552, -3800, -3969, -4054, 973, 1889, 2695, 3345, 3800, 4035, 4035, 3800, 3345, 2695, 1889, 973, 0, -973, -1889, -2695, -3345, -3800, -4035, -4035, -3800, -3345, -2695, -1889, -973, 0, 973, 1889, 2695, 3345, 3800, 4035, 1349, 2545, 3453, 3969, 4035, 3643, 2839, 1713, 392, -973, -2227, -3229, -3865, -4063, -3800, -3106, -2060, -781, 587, 1889, 2976, 3726, 4054, 3922, 3345, 2389, 1162, -196, -1533, -2695, -3552, -4006, 1713, 3106, 3922, 4006, 3345, 2060, 392, -1349, -2839, -3800, -4054, -3552, -2389, -781, 973, 2545, 3643, 4063, 3726, 2695, 1162, -587, -2227, -3453, -4035, -3865, -2976, -1533, 196, 1889, 3229, 3969, 2060, 3552, 4063, 3453, 1889, -196, -2227, -3643, -4054, -3345, -1713, 392, 2389, 3726, 4035, 3229, 1533, -587, -2545, -3800, -4006, -3106, -1349, 781, 2695, 3865, 3969, 2976, 1162, -973, -2839, -3922, 2389, 3865, 3865, 2389, 0, -2389, -3865, -3865, -2389, 0, 2389, 3865, 3865, 2389, 0, -2389, -3865, -3865, -2389, 0, 2389, 3865, 3865, 2389, 0, -2389, -3865, -3865, -2389, 0, 2389, 3865, 2695, 4035, 3345, 973, -1889, -3800, -3800, -1889, 973, 3345, 4035, 2695, 0, -2695, -4035, -3345, -973, 1889, 3800, 3800, 1889, -973, -3345, -4035, -2695, 0, 2695, 4035, 3345, 973, -1889, -3800, 2976, 4054, 2545, -587, -3345, -3969, -2060, 1162, 3643, 3800, 1533, -1713, -3865, -3552, -973, 2227, 4006, 3229, 392, -2695, -4063, -2839, 196, 3106, 4035, 2389, -781, -3453, -3922, -1889, 1349, 3726, 3229, 3922, 1533, -2060, -4035, -2839, 587, 3552, 3726, 973, -2545, -4063, -2389, 1162, 3800, 3453, 392, -2976, -4006, -1889, 1713, 3969, 3106, -196, -3345, -3865, -1349, 2227, 4054, 2695, -781, -3643, 3453, 3643, 392, -3229, -3800, -781, 2976, 3922, 1162, -2695, -4006, -1533, 2389, 4054, 1889, -2060, -4063, -2227, 1713, 4035, 2545, -1349, -3969, -2839, 973, 3865, 3106, -587, -3726, -3345, 196, 3552, 3643, 3229, -781, -3922, -2695, 1533, 4054, 2060, -2227, -4035, -1349, 2839, 3865, 587, -3345, -3552, 196, 3726, 3106, -973, -3969, -2545, 1713, 4063, 1889, -2389, -4006, -1162, 2976, 3800, 392, -3453, 3800, 2695, -1889, -4035, -973, 3345, 3345, -973, -4035, -1889, 2695, 3800, 0, -3800, -2695, 1889, 4035, 973, -3345, -3345, 973, 4035, 1889, -2695, -3800, 0, 3800, 2695, -1889, -4035, -973, 3345, 3922, 2060, -2839, -3552, 973, 4063, 1162, -3453, -2976, 1889, 3969, 196, -3865, -2227, 2695, 3643, -781, -4054, -1349, 3345, 3106, -1713, -4006, -392, 3800, 2389, -2545, -3726, 587, 4035, 1533, -3229, 4006, 1349, -3552, -2545, 2695, 3453, -1533, -3969, 196, 4035, 1162, -3643, -2389, 2839, 3345, -1713, -3922, 392, 4054, 973, -3726, -2227, 2976, 3229, -1889, -3865, 587, 4063, 781, -3800, -2060, 3106, 4054, 587, -3969, -1162, 3800, 1713, -3552, -2227, 3229, 2695, -2839, -3106, 2389, 3453, -1889, -3726, 1349, 3922, -781, -4035, 196, 4063, 392, -4006, -973, 3865, 1533, -3643, -2060, 3345, 2545, -2976, 4063, -196, -4054, 392, 4035, -587, -4006, 781, 3969, -973, -3922, 1162, 3865, -1349, -3800, 1533, 3726, -1713, -3643, 1889, 3552, -2060, -3453, 2227, 3345, -2389, -3229, 2545, 3106, -2695, -2976, 2839, 4035, -973, -3800, 1889, 3345, -2695, -2695, 3345, 1889, -3800, -973, 4035, 0, -4035, 973, 3800, -1889, -3345, 2695, 2695, -3345, -1889, 3800, 973, -4035, 0, 4035, -973, -3800, 1889, 3345, -2695, 3969, -1713, -3229, 3106, 1889, -3922, -196, 4006, -1533, -3345, 2976, 2060, -3865, -392, 4035, -1349, -3453, 2839, 2227, -3800, -587, 4054, -1162, -3552, 2695, 2389, -3726, -781, 4063, -973, -3643, 2545, 3865, -2389, -2389, 3865, 0, -3865, 2389, 2389, -3865, 0, 3865, -2389, -2389, 3865, 0, -3865, 2389, 2389, -3865, 0, 3865, -2389, -2389, 3865, 0, -3865, 2389, 2389, -3865, 0, 3865, -2389, 3726, -2976, -1349, 4054, -1889, -2545, 3922, -587, -3453, 3345, 781, -3969, 2389, 2060, -4035, 1162, 3106, -3643, -196, 3800, -2839, -1533, 4063, -1713, -2695, 3865, -392, -3552, 3229, 973, -4006, 2227, 3552, -3453, -196, 3643, -3345, -392, 3726, -3229, -587, 3800, -3106, -781, 3865, -2976, -973, 3922, -2839, -1162, 3969, -2695, -1349, 4006, -2545, -1533, 4035, -2389, -1713, 4054, -2227, -1889, 4063, -2060, 3345, -3800, 973, 2695, -4035, 1889, 1889, -4035, 2695, 973, -3800, 3345, 0, -3345, 3800, -973, -2695, 4035, -1889, -1889, 4035, -2695, -973, 3800, -3345, 0, 3345, -3800, 973, 2695, -4035, 1889, 3106, -4006, 2060, 1349, -3800, 3552, -781, -2545, 4063, -2695, -587, 3453, -3865, 1533, 1889, -3969, 3229, -196, -2976, 4035, -2227, -1162, 3726, -3643, 973, 2389, -4054, 2839, 392, -3345, 3922, -1713]>
  memref.global "private" constant @tx32_mat_flip : memref<768xi32> = dense<[4063, 4054, 4035, 4006, 3969, 3922, 3865, 3800, 3726, 3643, 3552, 3453, 3345, 3229, 3106, 2976, 2839, 2695, 2545, 2389, 2227, 2060, 1889, 1713, 1533, 1349, 1162, 973, 781, 587, 392, 196, -4054, -3969, -3800, -3552, -3229, -2839, -2389, -1889, -1349, -781, -196, 392, 973, 1533, 2060, 2545, 2976, 3345, 3643, 3865, 4006, 4063, 4035, 3922, 3726, 3453, 3106, 2695, 2227, 1713, 1162, 587, 4035, 3800, 3345, 2695, 1889, 973, 0, -973, -1889, -2695, -3345, -3800, -4035, -4035, -3800, -3345, -2695, -1889, -973, 0, 973, 1889, 2695, 3345, 3800, 4035, 4035, 3800, 3345, 2695, 1889, 973, -4006, -3552, -2695, -1533, -196, 1162, 2389, 3345, 3922, 4054, 3726, 2976, 1889, 587, -781, -2060, -3106, -3800, -4063, -3865, -3229, -2227, -973, 392, 1713, 2839, 3643, 4035, 3969, 3453, 2545, 1349, 3969, 3229, 1889, 196, -1533, -2976, -3865, -4035, -3453, -2227, -587, 1162, 2695, 3726, 4063, 3643, 2545, 973, -781, -2389, -3552, -4054, -3800, -2839, -1349, 392, 2060, 3345, 4006, 3922, 3106, 1713, -3922, -2839, -973, 1162, 2976, 3969, 3865, 2695, 781, -1349, -3106, -4006, -3800, -2545, -587, 1533, 3229, 4035, 3726, 2389, 392, -1713, -3345, -4054, -3643, -2227, -196, 1889, 3453, 4063, 3552, 2060, 3865, 2389, 0, -2389, -3865, -3865, -2389, 0, 2389, 3865, 3865, 2389, 0, -2389, -3865, -3865, -2389, 0, 2389, 3865, 3865, 2389, 0, -2389, -3865, -3865, -2389, 0, 2389, 3865, 3865, 2389, -3800, -1889, 973, 3345, 4035, 2695, 0, -2695, -4035, -3345, -973, 1889, 3800, 3800, 1889, -973, -3345, -4035, -2695, 0, 2695, 4035, 3345, 973, -1889, -3800, -3800, -1889, 973, 3345, 4035, 2695, 3726, 1349, -1889, -3922, -3453, -781, 2389, 4035, 3106, 196, -2839, -4063, -2695, 392, 3229, 4006, 2227, -973, -3552, -3865, -1713, 1533, 3800, 3643, 1162, -2060, -3969, -3345, -587, 2545, 4054, 2976, -3643, -781, 2695, 4054, 2227, -1349, -3865, -3345, -196, 3106, 3969, 1713, -1889, -4006, -2976, 392, 3453, 3800, 1162, -2389, -4063, -2545, 973, 3726, 3552, 587, -2839, -4035, -2060, 1533, 3922, 3229, 3552, 196, -3345, -3726, -587, 3106, 3865, 973, -2839, -3969, -1349, 2545, 4035, 1713, -2227, -4063, -2060, 1889, 4054, 2389, -1533, -4006, -2695, 1162, 3922, 2976, -781, -3800, -3229, 392, 3643, 3453, -3453, 392, 3800, 2976, -1162, -4006, -2389, 1889, 4063, 1713, -2545, -3969, -973, 3106, 3726, 196, -3552, -3345, 587, 3865, 2839, -1349, -4035, -2227, 2060, 4054, 1533, -2695, -3922, -781, 3229, 3643, 3345, -973, -4035, -1889, 2695, 3800, 0, -3800, -2695, 1889, 4035, 973, -3345, -3345, 973, 4035, 1889, -2695, -3800, 0, 3800, 2695, -1889, -4035, -973, 3345, 3345, -973, -4035, -1889, 2695, 3800, -3229, 1533, 4035, 587, -3726, -2545, 2389, 3800, -392, -4006, -1713, 3106, 3345, -1349, -4054, -781, 3643, 2695, -2227, -3865, 196, 3969, 1889, -2976, -3453, 1162, 4063, 973, -3552, -2839, 2060, 3922, 3106, -2060, -3800, 781, 4063, 587, -3865, -1889, 3229, 2976, -2227, -3726, 973, 4054, 392, -3922, -1713, 3345, 2839, -2389, -3643, 1162, 4035, 196, -3969, -1533, 3453, 2695, -2545, -3552, 1349, 4006, -2976, 2545, 3345, -2060, -3643, 1533, 3865, -973, -4006, 392, 4063, 196, -4035, -781, 3922, 1349, -3726, -1889, 3453, 2389, -3106, -2839, 2695, 3229, -2227, -3552, 1713, 3800, -1162, -3969, 587, 4054, 2839, -2976, -2695, 3106, 2545, -3229, -2389, 3345, 2227, -3453, -2060, 3552, 1889, -3643, -1713, 3726, 1533, -3800, -1349, 3865, 1162, -3922, -973, 3969, 781, -4006, -587, 4035, 392, -4054, -196, 4063, -2695, 3345, 1889, -3800, -973, 4035, 0, -4035, 973, 3800, -1889, -3345, 2695, 2695, -3345, -1889, 3800, 973, -4035, 0, 4035, -973, -3800, 1889, 3345, -2695, -2695, 3345, 1889, -3800, -973, 4035, 2545, -3643, -973, 4063, -781, -3726, 2389, 2695, -3552, -1162, 4054, -587, -3800, 2227, 2839, -3453, -1349, 4035, -392, -3865, 2060, 2976, -3345, -1533, 4006, -196, -3922, 1889, 3106, -3229, -1713, 3969, -2389, 3865, 0, -3865, 2389, 2389, -3865, 0, 3865, -2389, -2389, 3865, 0, -3865, 2389, 2389, -3865, 0, 3865, -2389, -2389, 3865, 0, -3865, 2389, 2389, -3865, 0, 3865, -2389, -2389, 3865, 2227, -4006, 973, 3229, -3552, -392, 3865, -2695, -1713, 4063, -1533, -2839, 3800, -196, -3643, 3106, 1162, -4035, 2060, 2389, -3969, 781, 3345, -3453, -587, 3922, -2545, -1889, 4054, -1349, -2976, 3726, -2060, 4063, -1889, -2227, 4054, -1713, -2389, 4035, -1533, -2545, 4006, -1349, -2695, 3969, -1162, -2839, 3922, -973, -2976, 3865, -781, -3106, 3800, -587, -3229, 3726, -392, -3345, 3643, -196, -3453, 3552, 1889, -4035, 2695, 973, -3800, 3345, 0, -3345, 3800, -973, -2695, 4035, -1889, -1889, 4035, -2695, -973, 3800, -3345, 0, 3345, -3800, 973, 2695, -4035, 1889, 1889, -4035, 2695, 973, -3800, 3345, -1713, 3922, -3345, 392, 2839, -4054, 2389, 973, -3643, 3726, -1162, -2227, 4035, -2976, -196, 3229, -3969, 1889, 1533, -3865, 3453, -587, -2695, 4063, -2545, -781, 3552, -3800, 1349, 2060, -4006, 3106]>

  memref.global "private" constant @tx32_mat_dct_t : memref<768xi32> = dense<[2896, 4091, 4076, 4052, 4017, 3973, 3920, 3857, 3784, 3703, 3612, 3513, 3406, 3290, 3166, 3035, 2896, 2751, 2598, 2440, 2276, 2106, 1931, 1751, 2896, 4052, 3920, 3703, 3406, 3035, 2598, 2106, 1567, 995, 401, -201, -799, -1380, -1931, -2440, -2896, -3290, -3612, -3857, -4017, -4091, -4076, -3973, 2896, 3973, 3612, 3035, 2276, 1380, 401, -601, -1567, -2440, -3166, -3703, -4017, -4091, -3920, -3513, -2896, -2106, -1189, -201, 799, 1751, 2598, 3290, 2896, 3857, 3166, 2106, 799, -601, -1931, -3035, -3784, -4091, -3920, -3290, -2276, -995, 401, 1751, 2896, 3703, 4076, 3973, 3406, 2440, 1189, -201, 2896, 3703, 2598, 995, -799, -2440, -3612, -4091, -3784, -2751, -1189, 601, 2276, 3513, 4076, 3857, 2896, 1380, -401, -2106, -3406, -4052, -3920, -3035, 2896, 3513, 1931, -201, -2276, -3703, -4076, -3290, -1567, 601, 2598, 3857, 4017, 3035, 1189, -995, -2896, -3973, -3920, -2751, -799, 1380, 3166, 4052, 2896, 3290, 1189, -1380, -3406, -4091, -3166, -995, 1567, 3513, 4076, 3035, 799, -1751, -3612, -4052, -2896, -601, 1931, 3703, 4017, 2751, 401, -2106, 2896, 3035, 401, -2440, -4017, -3513, -1189, 1751, 3784, 3857, 1931, -995, -3406, -4052, -2598, 201, 2896, 4091, 3166, 601, -2276, -3973, -3612, -1380, 2896, 2751, -401, -3290, -4017, -2106, 1189, 3703, 3784, 1380, -1931, -3973, -3406, -601, 2598, 4091, 2896, -201, -3166, -4052, -2276, 995, 3612, 3857, 2896, 2440, -1189, -3857, -3406, -201, 3166, 3973, 1567, -2106, -4076, -2751, 799, 3703, 3612, 601, -2896, -4052, -1931, 1751, 4017, 3035, -401, -3513, 2896, 2106, -1931, -4091, -2276, 1751, 4076, 2440, -1567, -4052, -2598, 1380, 4017, 2751, -1189, -3973, -2896, 995, 3920, 3035, -799, -3857, -3166, 601, 2896, 1751, -2598, -3973, -799, 3290, 3612, -201, -3784, -3035, 1189, 4052, 2276, -2106, -4076, -1380, 2896, 3857, 401, -3513, -3406, 601, 3920, 2751, 2896, 1380, -3166, -3513, 799, 4052, 1931, -2751, -3784, 201, 3920, 2440, -2276, -3973, -401, 3703, 2896, -1751, -4076, -995, 3406, 3290, -1189, -4091, 2896, 995, -3612, -2751, 2276, 3857, -401, -4052, -1567, 3290, 3166, -1751, -4017, -201, 3920, 2106, -2896, -3513, 1189, 4091, 799, -3703, -2598, 2440, 2896, 601, -3920, -1751, 3406, 2751, -2598, -3513, 1567, 3973, -401, -4091, -799, 3857, 1931, -3290, -2896, 2440, 3612, -1380, -4017, 201, 4076, 995, 2896, 201, -4076, -601, 4017, 995, -3920, -1380, 3784, 1751, -3612, -2106, 3406, 2440, -3166, -2751, 2896, 3035, -2598, -3290, 2276, 3513, -1931, -3703, 2896, -201, -4076, 601, 4017, -995, -3920, 1380, 3784, -1751, -3612, 2106, 3406, -2440, -3166, 2751, 2896, -3035, -2598, 3290, 2276, -3513, -1931, 3703, 2896, -601, -3920, 1751, 3406, -2751, -2598, 3513, 1567, -3973, -401, 4091, -799, -3857, 1931, 3290, -2896, -2440, 3612, 1380, -4017, -201, 4076, -995, 2896, -995, -3612, 2751, 2276, -3857, -401, 4052, -1567, -3290, 3166, 1751, -4017, 201, 3920, -2106, -2896, 3513, 1189, -4091, 799, 3703, -2598, -2440, 2896, -1380, -3166, 3513, 799, -4052, 1931, 2751, -3784, -201, 3920, -2440, -2276, 3973, -401, -3703, 2896, 1751, -4076, 995, 3406, -3290, -1189, 4091, 2896, -1751, -2598, 3973, -799, -3290, 3612, 201, -3784, 3035, 1189, -4052, 2276, 2106, -4076, 1380, 2896, -3857, 401, 3513, -3406, -601, 3920, -2751, 2896, -2106, -1931, 4091, -2276, -1751, 4076, -2440, -1567, 4052, -2598, -1380, 4017, -2751, -1189, 3973, -2896, -995, 3920, -3035, -799, 3857, -3166, -601, 2896, -2440, -1189, 3857, -3406, 201, 3166, -3973, 1567, 2106, -4076, 2751, 799, -3703, 3612, -601, -2896, 4052, -1931, -1751, 4017, -3035, -401, 3513, 2896, -2751, -401, 3290, -4017, 2106, 1189, -3703, 3784, -1380, -1931, 3973, -3406, 601, 2598, -4091, 2896, 201, -3166, 4052, -2276, -995, 3612, -3857, 2896, -3035, 401, 2440, -4017, 3513, -1189, -1751, 3784, -3857, 1931, 995, -3406, 4052, -2598, -201, 2896, -4091, 3166, -601, -2276, 3973, -3612, 1380, 2896, -3290, 1189, 1380, -3406, 4091, -3166, 995, 1567, -3513, 4076, -3035, 799, 1751, -3612, 4052, -2896, 601, 1931, -3703, 4017, -2751, 401, 2106, 2896, -3513, 1931, 201, -2276, 3703, -4076, 3290, -1567, -601, 2598, -3857, 4017, -3035, 1189, 995, -2896, 3973, -3920, 2751, -799, -1380, 3166, -4052, 2896, -3703, 2598, -995, -799, 2440, -3612, 4091, -3784, 2751, -1189, -601, 2276, -3513, 4076, -3857, 2896, -1380, -401, 2106, -3406, 4052, -3920, 3035, 2896, -3857, 3166, -2106, 799, 601, -1931, 3035, -3784, 4091, -3920, 3290, -2276, 995, 401, -1751, 2896, -3703, 4076, -3973, 3406, -2440, 1189, 201, 2896, -3973, 3612, -3035, 2276, -1380, 401, 601, -1567, 2440, -3166, 3703, -4017, 4091, -3920, 3513, -2896, 2106, -1189, 201, 799, -1751, 2598, -3290, 2896, -4052, 3920, -3703, 3406, -3035, 2598, -2106, 1567, -995, 401, 201, -799, 1380, -1931, 2440, -2896, 3290, -3612, 3857, -4017, 4091, -4076, 3973, 2896, -4091, 4076, -4052, 4017, -3973, 3920, -3857, 3784, -3703, 3612, -3513, 3406, -3290, 3166, -3035, 2896, -2751, 2598, -2440, 2276, -2106, 1931, -1751]>
  memref.global "private" constant @tx32_mat_adst_t : memref<768xi32> = dense<[196, 587, 973, 1349, 1713, 2060, 2389, 2695, 2976, 3229, 3453, 3643, 3800, 3922, 4006, 4054, 4063, 4035, 3969, 3865, 3726, 3552, 3345, 3106, 392, 1162, 1889, 2545, 3106, 3552, 3865, 4035, 4054, 3922, 3643, 3229, 2695, 2060, 1349, 587, -196, -973, -1713, -2389, -2976, -3453, -3800, -4006, 587, 1713, 2695, 3453, 3922, 4063, 3865, 3345, 2545, 1533, 392, -781, -1889, -2839, -3552, -3969, -4054, -3800, -3229, -2389, -1349, -196, 973, 2060, 781, 2227, 3345, 3969, 4006, 3453, 2389, 973, -587, -2060, -3229, -3922, -4035, -3552, -2545, -1162, 392, 1889, 3106, 3865, 4054, 3643, 2695, 1349, 973, 2695, 3800, 4035, 3345, 1889, 0, -1889, -3345, -4035, -3800, -2695, -973, 973, 2695, 3800, 4035, 3345, 1889, 0, -1889, -3345, -4035, -3800, 1162, 3106, 4035, 3643, 2060, -196, -2389, -3800, -3969, -2839, -781, 1533, 3345, 4063, 3453, 1713, -587, -2695, -3922, -3865, -2545, -392, 1889, 3552, 1349, 3453, 4035, 2839, 392, -2227, -3865, -3800, -2060, 587, 2976, 4054, 3345, 1162, -1533, -3552, -4006, -2695, -196, 2389, 3922, 3726, 1889, -781, 1533, 3726, 3800, 1713, -1349, -3643, -3865, -1889, 1162, 3552, 3922, 2060, -973, -3453, -3969, -2227, 781, 3345, 4006, 2389, -587, -3229, -4035, -2545, 1713, 3922, 3345, 392, -2839, -4054, -2389, 973, 3643, 3726, 1162, -2227, -4035, -2976, 196, 3229, 3969, 1889, -1533, -3865, -3453, -587, 2695, 4063, 1889, 4035, 2695, -973, -3800, -3345, 0, 3345, 3800, 973, -2695, -4035, -1889, 1889, 4035, 2695, -973, -3800, -3345, 0, 3345, 3800, 973, -2695, 2060, 4063, 1889, -2227, -4054, -1713, 2389, 4035, 1533, -2545, -4006, -1349, 2695, 3969, 1162, -2839, -3922, -973, 2976, 3865, 781, -3106, -3800, -587, 2227, 4006, 973, -3229, -3552, 392, 3865, 2695, -1713, -4063, -1533, 2839, 3800, 196, -3643, -3106, 1162, 4035, 2060, -2389, -3969, -781, 3345, 3453, 2389, 3865, 0, -3865, -2389, 2389, 3865, 0, -3865, -2389, 2389, 3865, 0, -3865, -2389, 2389, 3865, 0, -3865, -2389, 2389, 3865, 0, -3865, 2545, 3643, -973, -4063, -781, 3726, 2389, -2695, -3552, 1162, 4054, 587, -3800, -2227, 2839, 3453, -1349, -4035, -392, 3865, 2060, -2976, -3345, 1533, 2695, 3345, -1889, -3800, 973, 4035, 0, -4035, -973, 3800, 1889, -3345, -2695, 2695, 3345, -1889, -3800, 973, 4035, 0, -4035, -973, 3800, 1889, 2839, 2976, -2695, -3106, 2545, 3229, -2389, -3345, 2227, 3453, -2060, -3552, 1889, 3643, -1713, -3726, 1533, 3800, -1349, -3865, 1162, 3922, -973, -3969, 2976, 2545, -3345, -2060, 3643, 1533, -3865, -973, 4006, 392, -4063, 196, 4035, -781, -3922, 1349, 3726, -1889, -3453, 2389, 3106, -2839, -2695, 3229, 3106, 2060, -3800, -781, 4063, -587, -3865, 1889, 3229, -2976, -2227, 3726, 973, -4054, 392, 3922, -1713, -3345, 2839, 2389, -3643, -1162, 4035, -196, 3229, 1533, -4035, 587, 3726, -2545, -2389, 3800, 392, -4006, 1713, 3106, -3345, -1349, 4054, -781, -3643, 2695, 2227, -3865, -196, 3969, -1889, -2976, 3345, 973, -4035, 1889, 2695, -3800, 0, 3800, -2695, -1889, 4035, -973, -3345, 3345, 973, -4035, 1889, 2695, -3800, 0, 3800, -2695, -1889, 4035, 3453, 392, -3800, 2976, 1162, -4006, 2389, 1889, -4063, 1713, 2545, -3969, 973, 3106, -3726, 196, 3552, -3345, -587, 3865, -2839, -1349, 4035, -2227, 3552, -196, -3345, 3726, -587, -3106, 3865, -973, -2839, 3969, -1349, -2545, 4035, -1713, -2227, 4063, -2060, -1889, 4054, -2389, -1533, 4006, -2695, -1162, 3643, -781, -2695, 4054, -2227, -1349, 3865, -3345, 196, 3106, -3969, 1713, 1889, -4006, 2976, 392, -3453, 3800, -1162, -2389, 4063, -2545, -973, 3726, 3726, -1349, -1889, 3922, -3453, 781, 2389, -4035, 3106, -196, -2839, 4063, -2695, -392, 3229, -4006, 2227, 973, -3552, 3865, -1713, -1533, 3800, -3643, 3800, -1889, -973, 3345, -4035, 2695, 0, -2695, 4035, -3345, 973, 1889, -3800, 3800, -1889, -973, 3345, -4035, 2695, 0, -2695, 4035, -3345, 973, 3865, -2389, 0, 2389, -3865, 3865, -2389, 0, 2389, -3865, 3865, -2389, 0, 2389, -3865, 3865, -2389, 0, 2389, -3865, 3865, -2389, 0, 2389, 3922, -2839, 973, 1162, -2976, 3969, -3865, 2695, -781, -1349, 3106, -4006, 3800, -2545, 587, 1533, -3229, 4035, -3726, 2389, -392, -1713, 3345, -4054, 3969, -3229, 1889, -196, -1533, 2976, -3865, 4035, -3453, 2227, -587, -1162, 2695, -3726, 4063, -3643, 2545, -973, -781, 2389, -3552, 4054, -3800, 2839, 4006, -3552, 2695, -1533, 196, 1162, -2389, 3345, -3922, 4054, -3726, 2976, -1889, 587, 781, -2060, 3106, -3800, 4063, -3865, 3229, -2227, 973, 392, 4035, -3800, 3345, -2695, 1889, -973, 0, 973, -1889, 2695, -3345, 3800, -4035, 4035, -3800, 3345, -2695, 1889, -973, 0, 973, -1889, 2695, -3345, 4054, -3969, 3800, -3552, 3229, -2839, 2389, -1889, 1349, -781, 196, 392, -973, 1533, -2060, 2545, -2976, 3345, -3643, 3865, -4006, 4063, -4035, 3922, 4063, -4054, 4035, -4006, 3969, -3922, 3865, -3800, 3726, -3643, 3552, -3453, 3345, -3229, 3106, -2976, 2839, -2695, 2545, -2389, 2227, -2060, 1889, -1713]>
  memref.global "private" constant @tx32_mat_flip_t : memref<768xi32> = dense<[4063, -4054, 4035, -4006, 3969, -3922, 3865, -3800, 3726, -3643, 3552, -3453, 3345, -3229, 3106, -2976, 2839, -2695, 2545, -2389, 2227, -2060, 1889, -1713, 4054, -3969, 3800, -3552, 3229, -2839, 2389, -1889, 1349, -781, 196, 392, -973, 1533, -2060, 2545, -2976, 3345, -3643, 3865, -4006, 4063, -4035, 3922, 4035, -3800, 3345, -2695, 1889, -973, 0, 973, -1889, 2695, -3345, 3800, -4035, 4035, -3800, 3345, -2695, 1889, -973, 0, 973, -1889, 2695, -3345, 4006, -3552, 2695, -1533, 196, 1162, -2389, 3345, -3922, 4054, -3726, 2976, -1889, 587, 781, -2060, 3106, -3800, 4063, -3865, 3229, -2227, 973, 392, 3969, -3229, 1889, -196, -1533, 2976, -3865, 4035, -3453, 2227, -587, -1162, 2695, -3726, 4063, -3643, 2545, -973, -781, 2389, -3552, 4054, -3800, 2839, 3922, -2839, 973, 1162, -2976, 3969, -3865, 2695, -781, -1349, 3106, -4006, 3800, -2545, 587, 1533, -3229, 4035, -3726, 2389, -392, -1713, 3345, -4054, 3865, -2389, 0, 2389, -3865, 3865, -2389, 0, 2389, -3865, 3865, -2389, 0, 2389, -3865, 3865, -2389, 0, 2389, -3865, 3865, -2389, 0, 2389, 3800, -1889, -973, 3345, -4035, 2695, 0, -2695, 4035, -3345, 973, 1889, -3800, 3800, -1889, -973, 3345, -4035, 2695, 0, -2695, 4035, -3345, 973, 3726, -1349, -1889, 3922, -3453, 781, 2389, -4035, 3106, -196, -2839, 4063, -2695, -392, 3229, -4006, 2227, 973, -3552, 3865, -1713, -1533, 3800, -3643, 3643, -781, -2695, 4054, -2227, -1349, 3865, -3345, 196, 3106, -3969, 1713, 1889, -4006, 2976, 392, -3453, 3800, -1162, -2389, 4063, -2545, -973, 3726, 3552, -196, -3345, 3726, -587, -3106, 3865, -973, -2839, 3969, -1349, -2545, 4035, -1713, -2227, 4063, -2060, -1889, 4054, -2389, -1533, 4006, -2695, -1162, 3453, 392, -3800, 2976, 1162, -4006, 2389, 1889, -4063, 1713, 2545, -3969, 973, 3106, -3726, 196, 3552, -3345, -587, 3865, -2839, -1349, 4035, -2227, 3345, 973, -4035, 1889, 2695, -3800, 0, 3800, -2695, -1889, 4035, -973, -3345, 3345, 973, -4035, 1889, 2695, -3800, 0, 3800, -2695, -1889, 4035, 3229, 1533, -4035, 587, 3726, -2545, -2389, 3800, 392, -4006, 1713, 3106, -3345, -1349, 4054, -781, -3643, 2695, 2227, -3865, -196, 3969, -1889, -2976, 3106, 2060, -3800, -781, 4063, -587, -3865, 1889, 3229, -2976, -2227, 3726, 973, -4054, 392, 3922, -1713, -3345, 2839, 2389, -3643, -1162, 4035, -196, 2976, 2545, -3345, -2060, 3643, 1533, -3865, -973, 4006, 392, -4063, 196, 4035, -781, -3922, 1349, 3726, -1889, -3453, 2389, 3106, -2839, -2695, 3229, 2839, 2976, -2695, -3106, 2545, 3229, -2389, -3345, 2227, 3453, -2060, -3552, 1889, 3643, -1713, -3726, 1533, 3800, -1349, -3865, 1162, 3922, -973, -3969, 2695, 3345, -1889, -3800, 973, 4035, 0, -4035, -973, 3800, 1889, -3345, -2695, 2695, 3345, -1889, -3800, 973, 4035, 0, -4035, -973, 3800, 1889, 2545, 3643, -973, -4063, -781, 3726, 2389, -2695, -3552, 1162, 4054, 587, -3800, -2227, 2839, 3453, -1349, -4035, -392, 3865, 2060, -2976, -3345, 1533, 2389, 3865, 0, -3865, -2389, 2389, 3865, 0, -3865, -2389, 2389, 3865, 0, -3865, -2389, 2389, 3865, 0, -3865, -2389, 2389, 3865, 0, -3865, 2227, 4006, 973, -3229, -3552, 392, 3865, 2695, -1713, -4063, -1533, 2839, 3800, 196, -3643, -3106, 1162, 4035, 2060, -2389, -3969, -781, 3345, 3453, 2060, 4063, 1889, -2227, -4054, -1713, 2389, 4035, 1533, -2545, -4006, -1349, 2695, 3969, 1162, -2839, -3922, -973, 2976, 3865, 781, -3106, -3800, -587, 1889, 4035, 2695, -973, -3800, -3345, 0, 3345, 3800, 973, -2695, -4035, -1889, 1889, 4035, 2695, -973, -3800, -3345, 0, 3345, 3800, 973, -2695, 1713, 3922, 3345, 392, -2839, -4054, -2389, 973, 3643, 3726, 1162, -2227, -4035, -2976, 196, 3229, 3969, 1889, -1533, -3865, -3453, -587, 2695, 4063, 1533, 3726, 3800, 1713, -1349, -3643, -3865, -1889, 1162, 3552, 3922, 2060, -973, -3453, -3969, -2227, 781, 3345, 4006, 2389, -587, -3229, -4035, -2545, 1349, 3453, 4035, 2839, 392, -2227, -3865, -3800, -2060, 587, 2976, 4054, 3345, 1162, -1533, -3552, -4006, -2695, -196, 2389, 3922, 3726, 1889, -781, 1162, 3106, 4035, 3643, 2060, -196, -2389, -3800, -3969, -2839, -781, 1533, 3345, 4063, 3453, 1713, -587, -2695, -3922, -3865, -2545, -392, 1889, 3552, 973, 2695, 3800, 4035, 3345, 1889, 0, -1889, -3345, -4035, -3800, -2695, -973, 973, 2695, 3800, 4035, 3345, 1889, 0, -1889, -3345, -4035, -3800, 781, 2227, 3345, 3969, 4006, 3453, 2389, 973, -587, -2060, -3229, -3922, -4035, -3552, -2545, -1162, 392, 1889, 3106, 3865, 4054, 3643, 2695, 1349, 587, 1713, 2695, 3453, 3922, 4063, 3865, 3345, 2545, 1533, 392, -781, -1889, -2839, -3552, -3969, -4054, -3800, -3229, -2389, -1349, -196, 973, 2060, 392, 1162, 1889, 2545, 3106, 3552, 3865, 4035, 4054, 3922, 3643, 3229, 2695, 2060, 1349, 587, -196, -973, -1713, -2389, -2976, -3453, -3800, -4006, 196, 587, 973, 1349, 1713, 2060, 2389, 2695, 2976, 3229, 3453, 3643, 3800, 3922, 4006, 4054, 4063, 4035, 3969, 3865, 3726, 3552, 3345, 3106]>

  // Shared 1D 32x24 Row Transform (row_kind: 0=DCT, 1=ADST, 2=FlipADST) -> tmp[r*24 + k]
  // Uses 6x vector<4xi32> SSA register accumulators (zero stack spill, zero horizontal reductions!)
  func.func @av2_ftx32_row24(%in: memref<1024xi32>, %tmp: memref<768xi32>, %row_kind: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index
    %c16 = arith.constant 16 : index
    %c20 = arith.constant 20 : index
    %c24 = arith.constant 24 : index
    %c32 = arith.constant 32 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %vz = arith.constant dense<0> : vector<4xi32>
    %v2048 = arith.constant dense<2048> : vector<4xi32>
    %v12 = arith.constant dense<12> : vector<4xi32>
    %m_dct  = memref.get_global @tx32_mat_dct_t  : memref<768xi32>
    %m_adst = memref.get_global @tx32_mat_adst_t : memref<768xi32>
    %m_flip = memref.get_global @tx32_mat_flip_t : memref<768xi32>
    %is_a = arith.cmpi eq, %row_kind, %c1_i32 : i32
    %is_f = arith.cmpi eq, %row_kind, %c2_i32 : i32
    %rm0 = arith.select %is_a, %m_adst, %m_dct : memref<768xi32>
    %rmat = arith.select %is_f, %m_flip, %rm0 : memref<768xi32>
    scf.for %r = %c0 to %c32 step %c1 {
      %rb32 = arith.muli %r, %c32 : index
      %rb24 = arith.muli %r, %c24 : index
      %res:6 = scf.for %n = %c0 to %c32 step %c1
          iter_args(%a0 = %vz, %a1 = %vz, %a2 = %vz, %a3 = %vz, %a4 = %vz, %a5 = %vz)
          -> (vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>) {
        %ii = arith.addi %rb32, %n : index
        %v = memref.load %in[%ii] : memref<1024xi32>
        %vnz = arith.cmpi ne, %v, %c0_i32 : i32
        %nxt:6 = scf.if %vnz -> (vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>) {
          %vs = arith.shli %v, %c1_i32 : i32
          %vv = vector.broadcast %vs : i32 to vector<4xi32>
          %nb24 = arith.muli %n, %c24 : index
          %i1 = arith.addi %nb24, %c4 : index
          %i2 = arith.addi %nb24, %c8 : index
          %i3 = arith.addi %nb24, %c12 : index
          %i4 = arith.addi %nb24, %c16 : index
          %i5 = arith.addi %nb24, %c20 : index
          %w0 = vector.load %rmat[%nb24] : memref<768xi32>, vector<4xi32>
          %w1 = vector.load %rmat[%i1] : memref<768xi32>, vector<4xi32>
          %w2 = vector.load %rmat[%i2] : memref<768xi32>, vector<4xi32>
          %w3 = vector.load %rmat[%i3] : memref<768xi32>, vector<4xi32>
          %w4 = vector.load %rmat[%i4] : memref<768xi32>, vector<4xi32>
          %w5 = vector.load %rmat[%i5] : memref<768xi32>, vector<4xi32>
          %p0 = arith.muli %vv, %w0 : vector<4xi32>
          %p1 = arith.muli %vv, %w1 : vector<4xi32>
          %p2 = arith.muli %vv, %w2 : vector<4xi32>
          %p3 = arith.muli %vv, %w3 : vector<4xi32>
          %p4 = arith.muli %vv, %w4 : vector<4xi32>
          %p5 = arith.muli %vv, %w5 : vector<4xi32>
          %n0 = arith.addi %a0, %p0 : vector<4xi32>
          %n1 = arith.addi %a1, %p1 : vector<4xi32>
          %n2 = arith.addi %a2, %p2 : vector<4xi32>
          %n3 = arith.addi %a3, %p3 : vector<4xi32>
          %n4 = arith.addi %a4, %p4 : vector<4xi32>
          %n5 = arith.addi %a5, %p5 : vector<4xi32>
          scf.yield %n0, %n1, %n2, %n3, %n4, %n5 : vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
        } else {
          scf.yield %a0, %a1, %a2, %a3, %a4, %a5 : vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
        }
        scf.yield %nxt#0, %nxt#1, %nxt#2, %nxt#3, %nxt#4, %nxt#5 : vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
      }
      %r0 = arith.addi %res#0, %v2048 : vector<4xi32>
      %r1 = arith.addi %res#1, %v2048 : vector<4xi32>
      %r2 = arith.addi %res#2, %v2048 : vector<4xi32>
      %r3 = arith.addi %res#3, %v2048 : vector<4xi32>
      %r4 = arith.addi %res#4, %v2048 : vector<4xi32>
      %r5 = arith.addi %res#5, %v2048 : vector<4xi32>
      %s0 = arith.shrsi %r0, %v12 : vector<4xi32>
      %s1 = arith.shrsi %r1, %v12 : vector<4xi32>
      %s2 = arith.shrsi %r2, %v12 : vector<4xi32>
      %s3 = arith.shrsi %r3, %v12 : vector<4xi32>
      %s4 = arith.shrsi %r4, %v12 : vector<4xi32>
      %s5 = arith.shrsi %r5, %v12 : vector<4xi32>
      %o1 = arith.addi %rb24, %c4 : index
      %o2 = arith.addi %rb24, %c8 : index
      %o3 = arith.addi %rb24, %c12 : index
      %o4 = arith.addi %rb24, %c16 : index
      %o5 = arith.addi %rb24, %c20 : index
      vector.store %s0, %tmp[%rb24] : memref<768xi32>, vector<4xi32>
      vector.store %s1, %tmp[%o1] : memref<768xi32>, vector<4xi32>
      vector.store %s2, %tmp[%o2] : memref<768xi32>, vector<4xi32>
      vector.store %s3, %tmp[%o3] : memref<768xi32>, vector<4xi32>
      vector.store %s4, %tmp[%o4] : memref<768xi32>, vector<4xi32>
      vector.store %s5, %tmp[%o5] : memref<768xi32>, vector<4xi32>
    }
    return
  }

  // Shared 1D 24x24 Column Transform (col_kind: 0=DCT, 1=ADST, 2=FlipADST) from tmp[n*24 + c] -> out[k*32 + c]
  func.func @av2_ftx32_col24(%tmp: memref<768xi32>, %out: memref<1024xi32>, %col_kind: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c12 = arith.constant 12 : index
    %c16 = arith.constant 16 : index
    %c20 = arith.constant 20 : index
    %c24 = arith.constant 24 : index
    %c32 = arith.constant 32 : index
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %vz = arith.constant dense<0> : vector<4xi32>
    %v2048 = arith.constant dense<2048> : vector<4xi32>
    %v12 = arith.constant dense<12> : vector<4xi32>
    %m_dct  = memref.get_global @tx32_mat_dct  : memref<768xi32>
    %m_adst = memref.get_global @tx32_mat_adst : memref<768xi32>
    %m_flip = memref.get_global @tx32_mat_flip : memref<768xi32>
    %is_a = arith.cmpi eq, %col_kind, %c1_i32 : i32
    %is_f = arith.cmpi eq, %col_kind, %c2_i32 : i32
    %cm0 = arith.select %is_a, %m_adst, %m_dct : memref<768xi32>
    %cmat = arith.select %is_f, %m_flip, %cm0 : memref<768xi32>
    scf.for %k = %c0 to %c24 step %c1 {
      %kb32 = arith.muli %k, %c32 : index
      %res:6 = scf.for %n = %c0 to %c32 step %c1
          iter_args(%a0 = %vz, %a1 = %vz, %a2 = %vz, %a3 = %vz, %a4 = %vz, %a5 = %vz)
          -> (vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>) {
        %mi = arith.addi %kb32, %n : index
        %w = memref.load %cmat[%mi] : memref<768xi32>
        %wv = vector.broadcast %w : i32 to vector<4xi32>
        %nb24 = arith.muli %n, %c24 : index
        %i1 = arith.addi %nb24, %c4 : index
        %i2 = arith.addi %nb24, %c8 : index
        %i3 = arith.addi %nb24, %c12 : index
        %i4 = arith.addi %nb24, %c16 : index
        %i5 = arith.addi %nb24, %c20 : index
        %t0 = vector.load %tmp[%nb24] : memref<768xi32>, vector<4xi32>
        %t1 = vector.load %tmp[%i1] : memref<768xi32>, vector<4xi32>
        %t2 = vector.load %tmp[%i2] : memref<768xi32>, vector<4xi32>
        %t3 = vector.load %tmp[%i3] : memref<768xi32>, vector<4xi32>
        %t4 = vector.load %tmp[%i4] : memref<768xi32>, vector<4xi32>
        %t5 = vector.load %tmp[%i5] : memref<768xi32>, vector<4xi32>
        %p0 = arith.muli %t0, %wv : vector<4xi32>
        %p1 = arith.muli %t1, %wv : vector<4xi32>
        %p2 = arith.muli %t2, %wv : vector<4xi32>
        %p3 = arith.muli %t3, %wv : vector<4xi32>
        %p4 = arith.muli %t4, %wv : vector<4xi32>
        %p5 = arith.muli %t5, %wv : vector<4xi32>
        %n0 = arith.addi %a0, %p0 : vector<4xi32>
        %n1 = arith.addi %a1, %p1 : vector<4xi32>
        %n2 = arith.addi %a2, %p2 : vector<4xi32>
        %n3 = arith.addi %a3, %p3 : vector<4xi32>
        %n4 = arith.addi %a4, %p4 : vector<4xi32>
        %n5 = arith.addi %a5, %p5 : vector<4xi32>
        scf.yield %n0, %n1, %n2, %n3, %n4, %n5 : vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
      }
      %r0 = arith.addi %res#0, %v2048 : vector<4xi32>
      %r1 = arith.addi %res#1, %v2048 : vector<4xi32>
      %r2 = arith.addi %res#2, %v2048 : vector<4xi32>
      %r3 = arith.addi %res#3, %v2048 : vector<4xi32>
      %r4 = arith.addi %res#4, %v2048 : vector<4xi32>
      %r5 = arith.addi %res#5, %v2048 : vector<4xi32>
      %s0 = arith.shrsi %r0, %v12 : vector<4xi32>
      %s1 = arith.shrsi %r1, %v12 : vector<4xi32>
      %s2 = arith.shrsi %r2, %v12 : vector<4xi32>
      %s3 = arith.shrsi %r3, %v12 : vector<4xi32>
      %s4 = arith.shrsi %r4, %v12 : vector<4xi32>
      %s5 = arith.shrsi %r5, %v12 : vector<4xi32>
      %o1 = arith.addi %kb32, %c4 : index
      %o2 = arith.addi %kb32, %c8 : index
      %o3 = arith.addi %kb32, %c12 : index
      %o4 = arith.addi %kb32, %c16 : index
      %o5 = arith.addi %kb32, %c20 : index
      vector.store %s0, %out[%kb32] : memref<1024xi32>, vector<4xi32>
      vector.store %s1, %out[%o1] : memref<1024xi32>, vector<4xi32>
      vector.store %s2, %out[%o2] : memref<1024xi32>, vector<4xi32>
      vector.store %s3, %out[%o3] : memref<1024xi32>, vector<4xi32>
      vector.store %s4, %out[%o4] : memref<1024xi32>, vector<4xi32>
      vector.store %s5, %out[%o5] : memref<1024xi32>, vector<4xi32>
    }
    return
  }

  func.func @av2_ftx32x32_24(%in: memref<1024xi32>, %out: memref<1024xi32>, %tx_type: i32) {
    %c0_i32 = arith.constant 0 : i32
    %is_dct = arith.cmpi eq, %tx_type, %c0_i32 : i32
    scf.if %is_dct {
      func.call @av2_fdct32x32_24(%in, %out) : (memref<1024xi32>, memref<1024xi32>) -> ()
    } else {
      %tmp = memref.alloca() : memref<768xi32>
      %c1_i32 = arith.constant 1 : i32
      %c2_i32 = arith.constant 2 : i32
      %c3_i32 = arith.constant 3 : i32
      %c4_i32 = arith.constant 4 : i32
      %c5_i32 = arith.constant 5 : i32
      %c6_i32 = arith.constant 6 : i32
      %c7_i32 = arith.constant 7 : i32
      %c8_i32 = arith.constant 8 : i32
      %t_eq1 = arith.cmpi eq, %tx_type, %c1_i32 : i32
      %t_eq2 = arith.cmpi eq, %tx_type, %c2_i32 : i32
      %t_eq3 = arith.cmpi eq, %tx_type, %c3_i32 : i32
      %t_eq4 = arith.cmpi eq, %tx_type, %c4_i32 : i32
      %t_eq5 = arith.cmpi eq, %tx_type, %c5_i32 : i32
      %t_eq6 = arith.cmpi eq, %tx_type, %c6_i32 : i32
      %t_eq7 = arith.cmpi eq, %tx_type, %c7_i32 : i32
      %t_eq8 = arith.cmpi eq, %tx_type, %c8_i32 : i32
      %r_a0 = arith.ori %t_eq1, %t_eq3 : i1
      %r_adst = arith.ori %r_a0, %t_eq7 : i1
      %r_f0 = arith.ori %t_eq4, %t_eq6 : i1
      %r_flip = arith.ori %r_f0, %t_eq8 : i1
      %c_a0 = arith.ori %t_eq2, %t_eq3 : i1
      %c_adst = arith.ori %c_a0, %t_eq6 : i1
      %c_f0 = arith.ori %t_eq5, %t_eq7 : i1
      %c_flip = arith.ori %c_f0, %t_eq8 : i1
      %rk0 = arith.select %r_adst, %c1_i32, %c0_i32 : i32
      %rk  = arith.select %r_flip, %c2_i32, %rk0 : i32
      %ck0 = arith.select %c_adst, %c1_i32, %c0_i32 : i32
      %ck  = arith.select %c_flip, %c2_i32, %ck0 : i32
      func.call @av2_ftx32_row24(%in, %tmp, %rk) : (memref<1024xi32>, memref<768xi32>, i32) -> ()
      func.call @av2_ftx32_col24(%tmp, %out, %ck) : (memref<768xi32>, memref<1024xi32>, i32) -> ()
    }
    return
  }

  func.func @av2_itx32x32_24(%in: memref<1024xi32>, %out: memref<1024xi32>, %tx_type: i32, %k_lim: i32) {
    %c0_i32 = arith.constant 0 : i32
    %c8_i32 = arith.constant 8 : i32
    %c16_i32 = arith.constant 16 : i32
    %is_dct = arith.cmpi eq, %tx_type, %c0_i32 : i32
    scf.if %is_dct {
      %is8 = arith.cmpi sle, %k_lim, %c8_i32 : i32
      scf.if %is8 {
        func.call @av2_idct32x32_8x8(%in, %out) : (memref<1024xi32>, memref<1024xi32>) -> ()
      } else {
        %is16 = arith.cmpi sle, %k_lim, %c16_i32 : i32
        scf.if %is16 {
          func.call @av2_idct32x32(%in, %out) : (memref<1024xi32>, memref<1024xi32>) -> ()
        } else {
          func.call @av2_idct32x32_24(%in, %out) : (memref<1024xi32>, memref<1024xi32>) -> ()
        }
      }
    } else {
      %tmp = memref.alloca() : memref<768xi32>
      %c0 = arith.constant 0 : index
      %c1 = arith.constant 1 : index
      %c4 = arith.constant 4 : index
      %c8 = arith.constant 8 : index
      %c12 = arith.constant 12 : index
      %c16 = arith.constant 16 : index
      %c20 = arith.constant 20 : index
      %c24 = arith.constant 24 : index
      %c28 = arith.constant 28 : index
      %c32 = arith.constant 32 : index
      %kl = arith.index_cast %k_lim : i32 to index
      %c1_i32 = arith.constant 1 : i32
      %c2_i32 = arith.constant 2 : i32
      %c3_i32 = arith.constant 3 : i32
      %c4_i32 = arith.constant 4 : i32
      %c5_i32 = arith.constant 5 : i32
      %c6_i32 = arith.constant 6 : i32
      %c7_i32 = arith.constant 7 : i32
      %vz = arith.constant dense<0> : vector<4xi32>
      %v2048 = arith.constant dense<2048> : vector<4xi32>
      %v12 = arith.constant dense<12> : vector<4xi32>
      %v256 = arith.constant dense<256> : vector<4xi32>
      %v9 = arith.constant dense<9> : vector<4xi32>
      %m_dct  = memref.get_global @tx32_mat_dct  : memref<768xi32>
      %m_adst = memref.get_global @tx32_mat_adst : memref<768xi32>
      %m_flip = memref.get_global @tx32_mat_flip : memref<768xi32>
      %t_eq1 = arith.cmpi eq, %tx_type, %c1_i32 : i32
      %t_eq2 = arith.cmpi eq, %tx_type, %c2_i32 : i32
      %t_eq3 = arith.cmpi eq, %tx_type, %c3_i32 : i32
      %t_eq4 = arith.cmpi eq, %tx_type, %c4_i32 : i32
      %t_eq5 = arith.cmpi eq, %tx_type, %c5_i32 : i32
      %t_eq6 = arith.cmpi eq, %tx_type, %c6_i32 : i32
      %t_eq7 = arith.cmpi eq, %tx_type, %c7_i32 : i32
      %t_eq8 = arith.cmpi eq, %tx_type, %c8_i32 : i32
      %r_a0 = arith.ori %t_eq1, %t_eq3 : i1
      %r_adst = arith.ori %r_a0, %t_eq7 : i1
      %r_f0 = arith.ori %t_eq4, %t_eq6 : i1
      %r_flip = arith.ori %r_f0, %t_eq8 : i1
      %c_a0 = arith.ori %t_eq2, %t_eq3 : i1
      %c_adst = arith.ori %c_a0, %t_eq6 : i1
      %c_f0 = arith.ori %t_eq5, %t_eq7 : i1
      %c_flip = arith.ori %c_f0, %t_eq8 : i1
      %rmat0 = arith.select %r_adst, %m_adst, %m_dct : memref<768xi32>
      %rmat  = arith.select %r_flip, %m_flip, %rmat0 : memref<768xi32>
      %cmat0 = arith.select %c_adst, %m_adst, %m_dct : memref<768xi32>
      %cmat  = arith.select %c_flip, %m_flip, %cmat0 : memref<768xi32>
      // Column pass (0..k_lim cols -> 32 rows in 8x vector<4xi32> SSA registers, zero stack spill!)
      %col_acc = memref.alloca() : memref<32xi32>
      scf.for %c = %c0 to %kl step %c1 {
        %res:9 = scf.for %k = %c0 to %kl step %c1
            iter_args(%nz = %c0_i32, %a0 = %vz, %a1 = %vz, %a2 = %vz, %a3 = %vz, %a4 = %vz, %a5 = %vz, %a6 = %vz, %a7 = %vz)
            -> (i32, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>) {
          %kb32 = arith.muli %k, %c32 : index
          %ii = arith.addi %kb32, %c : index
          %v = memref.load %in[%ii] : memref<1024xi32>
          %vnz = arith.cmpi ne, %v, %c0_i32 : i32
          %nzn = arith.ori %nz, %v : i32
          %nxt:8 = scf.if %vnz -> (vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>) {
            %vv = vector.broadcast %v : i32 to vector<4xi32>
            %m1 = arith.addi %kb32, %c4 : index
            %m2 = arith.addi %kb32, %c8 : index
            %m3 = arith.addi %kb32, %c12 : index
            %m4 = arith.addi %kb32, %c16 : index
            %m5 = arith.addi %kb32, %c20 : index
            %m6 = arith.addi %kb32, %c24 : index
            %m7 = arith.addi %kb32, %c28 : index
            %w0 = vector.load %cmat[%kb32] : memref<768xi32>, vector<4xi32>
            %w1 = vector.load %cmat[%m1] : memref<768xi32>, vector<4xi32>
            %w2 = vector.load %cmat[%m2] : memref<768xi32>, vector<4xi32>
            %w3 = vector.load %cmat[%m3] : memref<768xi32>, vector<4xi32>
            %w4 = vector.load %cmat[%m4] : memref<768xi32>, vector<4xi32>
            %w5 = vector.load %cmat[%m5] : memref<768xi32>, vector<4xi32>
            %w6 = vector.load %cmat[%m6] : memref<768xi32>, vector<4xi32>
            %w7 = vector.load %cmat[%m7] : memref<768xi32>, vector<4xi32>
            %p0 = arith.muli %vv, %w0 : vector<4xi32>
            %p1 = arith.muli %vv, %w1 : vector<4xi32>
            %p2 = arith.muli %vv, %w2 : vector<4xi32>
            %p3 = arith.muli %vv, %w3 : vector<4xi32>
            %p4 = arith.muli %vv, %w4 : vector<4xi32>
            %p5 = arith.muli %vv, %w5 : vector<4xi32>
            %p6 = arith.muli %vv, %w6 : vector<4xi32>
            %p7 = arith.muli %vv, %w7 : vector<4xi32>
            %n0 = arith.addi %a0, %p0 : vector<4xi32>
            %n1 = arith.addi %a1, %p1 : vector<4xi32>
            %n2 = arith.addi %a2, %p2 : vector<4xi32>
            %n3 = arith.addi %a3, %p3 : vector<4xi32>
            %n4 = arith.addi %a4, %p4 : vector<4xi32>
            %n5 = arith.addi %a5, %p5 : vector<4xi32>
            %n6 = arith.addi %a6, %p6 : vector<4xi32>
            %n7 = arith.addi %a7, %p7 : vector<4xi32>
            scf.yield %n0, %n1, %n2, %n3, %n4, %n5, %n6, %n7 : vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
          } else {
            scf.yield %a0, %a1, %a2, %a3, %a4, %a5, %a6, %a7 : vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
          }
          scf.yield %nzn, %nxt#0, %nxt#1, %nxt#2, %nxt#3, %nxt#4, %nxt#5, %nxt#6, %nxt#7 : i32, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
        }
        %is_z = arith.cmpi eq, %res#0, %c0_i32 : i32
        scf.if %is_z {
          scf.for %n = %c0 to %c32 step %c1 {
            %nb = arith.muli %n, %c24 : index
            %ti = arith.addi %nb, %c : index
            memref.store %c0_i32, %tmp[%ti] : memref<768xi32>
          }
        } else {
          %r0 = arith.addi %res#1, %v2048 : vector<4xi32>
          %r1 = arith.addi %res#2, %v2048 : vector<4xi32>
          %r2 = arith.addi %res#3, %v2048 : vector<4xi32>
          %r3 = arith.addi %res#4, %v2048 : vector<4xi32>
          %r4 = arith.addi %res#5, %v2048 : vector<4xi32>
          %r5 = arith.addi %res#6, %v2048 : vector<4xi32>
          %r6 = arith.addi %res#7, %v2048 : vector<4xi32>
          %r7 = arith.addi %res#8, %v2048 : vector<4xi32>
          %s0 = arith.shrsi %r0, %v12 : vector<4xi32>
          %s1 = arith.shrsi %r1, %v12 : vector<4xi32>
          %s2 = arith.shrsi %r2, %v12 : vector<4xi32>
          %s3 = arith.shrsi %r3, %v12 : vector<4xi32>
          %s4 = arith.shrsi %r4, %v12 : vector<4xi32>
          %s5 = arith.shrsi %r5, %v12 : vector<4xi32>
          %s6 = arith.shrsi %r6, %v12 : vector<4xi32>
          %s7 = arith.shrsi %r7, %v12 : vector<4xi32>
          vector.store %s0, %col_acc[%c0] : memref<32xi32>, vector<4xi32>
          vector.store %s1, %col_acc[%c4] : memref<32xi32>, vector<4xi32>
          vector.store %s2, %col_acc[%c8] : memref<32xi32>, vector<4xi32>
          vector.store %s3, %col_acc[%c12] : memref<32xi32>, vector<4xi32>
          vector.store %s4, %col_acc[%c16] : memref<32xi32>, vector<4xi32>
          vector.store %s5, %col_acc[%c20] : memref<32xi32>, vector<4xi32>
          vector.store %s6, %col_acc[%c24] : memref<32xi32>, vector<4xi32>
          vector.store %s7, %col_acc[%c28] : memref<32xi32>, vector<4xi32>
          scf.for %n = %c0 to %c32 step %c1 {
            %x = memref.load %col_acc[%n] : memref<32xi32>
            %nb = arith.muli %n, %c24 : index
            %ti = arith.addi %nb, %c : index
            memref.store %x, %tmp[%ti] : memref<768xi32>
          }
        }
      }
      // Row pass (32 rows x 32 cols -> >> 9, 8x vector<4xi32> SSA registers, direct vector stores!)
      scf.for %r = %c0 to %c32 step %c1 {
        %rb24 = arith.muli %r, %c24 : index
        %rb32 = arith.muli %r, %c32 : index
        %res:9 = scf.for %k = %c0 to %kl step %c1
            iter_args(%nz = %c0_i32, %a0 = %vz, %a1 = %vz, %a2 = %vz, %a3 = %vz, %a4 = %vz, %a5 = %vz, %a6 = %vz, %a7 = %vz)
            -> (i32, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>) {
          %ti = arith.addi %rb24, %k : index
          %v = memref.load %tmp[%ti] : memref<768xi32>
          %vnz = arith.cmpi ne, %v, %c0_i32 : i32
          %nzn = arith.ori %nz, %v : i32
          %nxt:8 = scf.if %vnz -> (vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>) {
            %vv = vector.broadcast %v : i32 to vector<4xi32>
            %kb32 = arith.muli %k, %c32 : index
            %m1 = arith.addi %kb32, %c4 : index
            %m2 = arith.addi %kb32, %c8 : index
            %m3 = arith.addi %kb32, %c12 : index
            %m4 = arith.addi %kb32, %c16 : index
            %m5 = arith.addi %kb32, %c20 : index
            %m6 = arith.addi %kb32, %c24 : index
            %m7 = arith.addi %kb32, %c28 : index
            %w0 = vector.load %rmat[%kb32] : memref<768xi32>, vector<4xi32>
            %w1 = vector.load %rmat[%m1] : memref<768xi32>, vector<4xi32>
            %w2 = vector.load %rmat[%m2] : memref<768xi32>, vector<4xi32>
            %w3 = vector.load %rmat[%m3] : memref<768xi32>, vector<4xi32>
            %w4 = vector.load %rmat[%m4] : memref<768xi32>, vector<4xi32>
            %w5 = vector.load %rmat[%m5] : memref<768xi32>, vector<4xi32>
            %w6 = vector.load %rmat[%m6] : memref<768xi32>, vector<4xi32>
            %w7 = vector.load %rmat[%m7] : memref<768xi32>, vector<4xi32>
            %p0 = arith.muli %vv, %w0 : vector<4xi32>
            %p1 = arith.muli %vv, %w1 : vector<4xi32>
            %p2 = arith.muli %vv, %w2 : vector<4xi32>
            %p3 = arith.muli %vv, %w3 : vector<4xi32>
            %p4 = arith.muli %vv, %w4 : vector<4xi32>
            %p5 = arith.muli %vv, %w5 : vector<4xi32>
            %p6 = arith.muli %vv, %w6 : vector<4xi32>
            %p7 = arith.muli %vv, %w7 : vector<4xi32>
            %n0 = arith.addi %a0, %p0 : vector<4xi32>
            %n1 = arith.addi %a1, %p1 : vector<4xi32>
            %n2 = arith.addi %a2, %p2 : vector<4xi32>
            %n3 = arith.addi %a3, %p3 : vector<4xi32>
            %n4 = arith.addi %a4, %p4 : vector<4xi32>
            %n5 = arith.addi %a5, %p5 : vector<4xi32>
            %n6 = arith.addi %a6, %p6 : vector<4xi32>
            %n7 = arith.addi %a7, %p7 : vector<4xi32>
            scf.yield %n0, %n1, %n2, %n3, %n4, %n5, %n6, %n7 : vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
          } else {
            scf.yield %a0, %a1, %a2, %a3, %a4, %a5, %a6, %a7 : vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
          }
          scf.yield %nzn, %nxt#0, %nxt#1, %nxt#2, %nxt#3, %nxt#4, %nxt#5, %nxt#6, %nxt#7 : i32, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>, vector<4xi32>
        }
        %o1 = arith.addi %rb32, %c4 : index
        %o2 = arith.addi %rb32, %c8 : index
        %o3 = arith.addi %rb32, %c12 : index
        %o4 = arith.addi %rb32, %c16 : index
        %o5 = arith.addi %rb32, %c20 : index
        %o6 = arith.addi %rb32, %c24 : index
        %o7 = arith.addi %rb32, %c28 : index
        %rz = arith.cmpi eq, %res#0, %c0_i32 : i32
        scf.if %rz {
          vector.store %vz, %out[%rb32] : memref<1024xi32>, vector<4xi32>
          vector.store %vz, %out[%o1] : memref<1024xi32>, vector<4xi32>
          vector.store %vz, %out[%o2] : memref<1024xi32>, vector<4xi32>
          vector.store %vz, %out[%o3] : memref<1024xi32>, vector<4xi32>
          vector.store %vz, %out[%o4] : memref<1024xi32>, vector<4xi32>
          vector.store %vz, %out[%o5] : memref<1024xi32>, vector<4xi32>
          vector.store %vz, %out[%o6] : memref<1024xi32>, vector<4xi32>
          vector.store %vz, %out[%o7] : memref<1024xi32>, vector<4xi32>
        } else {
          %r0 = arith.addi %res#1, %v2048 : vector<4xi32>
          %r1 = arith.addi %res#2, %v2048 : vector<4xi32>
          %r2 = arith.addi %res#3, %v2048 : vector<4xi32>
          %r3 = arith.addi %res#4, %v2048 : vector<4xi32>
          %r4 = arith.addi %res#5, %v2048 : vector<4xi32>
          %r5 = arith.addi %res#6, %v2048 : vector<4xi32>
          %r6 = arith.addi %res#7, %v2048 : vector<4xi32>
          %r7 = arith.addi %res#8, %v2048 : vector<4xi32>
          %x0 = arith.shrsi %r0, %v12 : vector<4xi32>
          %x1 = arith.shrsi %r1, %v12 : vector<4xi32>
          %x2 = arith.shrsi %r2, %v12 : vector<4xi32>
          %x3 = arith.shrsi %r3, %v12 : vector<4xi32>
          %x4 = arith.shrsi %r4, %v12 : vector<4xi32>
          %x5 = arith.shrsi %r5, %v12 : vector<4xi32>
          %x6 = arith.shrsi %r6, %v12 : vector<4xi32>
          %x7 = arith.shrsi %r7, %v12 : vector<4xi32>
          %q0 = arith.addi %x0, %v256 : vector<4xi32>
          %q1 = arith.addi %x1, %v256 : vector<4xi32>
          %q2 = arith.addi %x2, %v256 : vector<4xi32>
          %q3 = arith.addi %x3, %v256 : vector<4xi32>
          %q4 = arith.addi %x4, %v256 : vector<4xi32>
          %q5 = arith.addi %x5, %v256 : vector<4xi32>
          %q6 = arith.addi %x6, %v256 : vector<4xi32>
          %q7 = arith.addi %x7, %v256 : vector<4xi32>
          %u0 = arith.shrsi %q0, %v9 : vector<4xi32>
          %u1 = arith.shrsi %q1, %v9 : vector<4xi32>
          %u2 = arith.shrsi %q2, %v9 : vector<4xi32>
          %u3 = arith.shrsi %q3, %v9 : vector<4xi32>
          %u4 = arith.shrsi %q4, %v9 : vector<4xi32>
          %u5 = arith.shrsi %q5, %v9 : vector<4xi32>
          %u6 = arith.shrsi %q6, %v9 : vector<4xi32>
          %u7 = arith.shrsi %q7, %v9 : vector<4xi32>
          vector.store %u0, %out[%rb32] : memref<1024xi32>, vector<4xi32>
          vector.store %u1, %out[%o1] : memref<1024xi32>, vector<4xi32>
          vector.store %u2, %out[%o2] : memref<1024xi32>, vector<4xi32>
          vector.store %u3, %out[%o3] : memref<1024xi32>, vector<4xi32>
          vector.store %u4, %out[%o4] : memref<1024xi32>, vector<4xi32>
          vector.store %u5, %out[%o5] : memref<1024xi32>, vector<4xi32>
          vector.store %u6, %out[%o6] : memref<1024xi32>, vector<4xi32>
          vector.store %u7, %out[%o7] : memref<1024xi32>, vector<4xi32>
        }
      }
    }
    return
  }

  // =========================================================================
  // M154: Pure MLIR 8-Ary AV2 Switchable 16x16 Transform (DCT/ADST/FLIPADST)
  // Exact 17-entry Q12 DST-VII / ADST-16 sine table (1D norm = sqrt(8),
  // matching @dct16_coeff; 2D norm = 1024x -> >> 10).
  // =========================================================================
  func.func private @fill_sin33_tab(%tab: memref<17xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c6 = arith.constant 6 : index
    %c7 = arith.constant 7 : index
    %c8 = arith.constant 8 : index
    %c9 = arith.constant 9 : index
    %c10 = arith.constant 10 : index
    %c11 = arith.constant 11 : index
    %c12 = arith.constant 12 : index
    %c13 = arith.constant 13 : index
    %c14 = arith.constant 14 : index
    %c15 = arith.constant 15 : index
    %c16 = arith.constant 16 : index
    %v0 = arith.constant 0 : i32
    %v1 = arith.constant 383 : i32
    %v2 = arith.constant 763 : i32
    %v3 = arith.constant 1136 : i32
    %v4 = arith.constant 1499 : i32
    %v5 = arith.constant 1848 : i32
    %v6 = arith.constant 2181 : i32
    %v7 = arith.constant 2493 : i32
    %v8 = arith.constant 2783 : i32
    %v9 = arith.constant 3048 : i32
    %v10 = arith.constant 3286 : i32
    %v11 = arith.constant 3493 : i32
    %v12 = arith.constant 3669 : i32
    %v13 = arith.constant 3812 : i32
    %v14 = arith.constant 3920 : i32
    %v15 = arith.constant 3992 : i32
    %v16 = arith.constant 4029 : i32
    memref.store %v0, %tab[%c0] : memref<17xi32>
    memref.store %v1, %tab[%c1] : memref<17xi32>
    memref.store %v2, %tab[%c2] : memref<17xi32>
    memref.store %v3, %tab[%c3] : memref<17xi32>
    memref.store %v4, %tab[%c4] : memref<17xi32>
    memref.store %v5, %tab[%c5] : memref<17xi32>
    memref.store %v6, %tab[%c6] : memref<17xi32>
    memref.store %v7, %tab[%c7] : memref<17xi32>
    memref.store %v8, %tab[%c8] : memref<17xi32>
    memref.store %v9, %tab[%c9] : memref<17xi32>
    memref.store %v10, %tab[%c10] : memref<17xi32>
    memref.store %v11, %tab[%c11] : memref<17xi32>
    memref.store %v12, %tab[%c12] : memref<17xi32>
    memref.store %v13, %tab[%c13] : memref<17xi32>
    memref.store %v14, %tab[%c14] : memref<17xi32>
    memref.store %v15, %tab[%c15] : memref<17xi32>
    memref.store %v16, %tab[%c16] : memref<17xi32>
    return
  }

  func.func private @adst16_coeff(%tab: memref<17xi32>, %k: i32, %n: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c16 = arith.constant 16 : i32
    %c33 = arith.constant 33 : i32
    %c66 = arith.constant 66 : i32
    %np1 = arith.addi %n, %c1 : i32
    %k2 = arith.shli %k, %c1 : i32
    %k2p1 = arith.addi %k2, %c1 : i32
    %prod = arith.muli %np1, %k2p1 : i32
    %p0 = arith.remsi %prod, %c66 : i32
    %ge33 = arith.cmpi sge, %p0, %c33 : i32
    %p1_sub = arith.subi %p0, %c33 : i32
    %p1 = arith.select %ge33, %p1_sub, %p0 : i32
    %gt16 = arith.cmpi sgt, %p1, %c16 : i32
    %p2_sub = arith.subi %c33, %p1 : i32
    %p2 = arith.select %gt16, %p2_sub, %p1 : i32
    %idx = arith.index_cast %p2 : i32 to index
    %mag = memref.load %tab[%idx] : memref<17xi32>
    %nmag = arith.subi %c0, %mag : i32
    %val = arith.select %ge33, %nmag, %mag : i32
    return %val : i32
  }

  func.func private @fill_tx16_mat_f(%mat: memref<256xi32>, %ctab: memref<17xi32>, %stab: memref<17xi32>, %mode: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c12 = arith.constant 12 : index
    %c15 = arith.constant 15 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %is0 = arith.cmpi eq, %mode, %c0_i32 : i32
    scf.if %is0 {
      scf.for %k = %c0 to %c12 step %c1 {
        %ki = arith.index_cast %k : index to i32
        %kb = arith.muli %k, %c16 : index
        scf.for %n = %c0 to %c16 step %c1 {
          %ni = arith.index_cast %n : index to i32
          %w = func.call @dct16_coeff(%ctab, %ki, %ni) : (memref<17xi32>, i32, i32) -> i32
          %mi = arith.addi %kb, %n : index
          memref.store %w, %mat[%mi] : memref<256xi32>
        }
      }
    } else {
      %is1 = arith.cmpi eq, %mode, %c1_i32 : i32
      scf.if %is1 {
        scf.for %k = %c0 to %c12 step %c1 {
          %ki = arith.index_cast %k : index to i32
          %kb = arith.muli %k, %c16 : index
          scf.for %n = %c0 to %c16 step %c1 {
            %ni = arith.index_cast %n : index to i32
            %w = func.call @adst16_coeff(%stab, %ki, %ni) : (memref<17xi32>, i32, i32) -> i32
            %mi = arith.addi %kb, %n : index
            memref.store %w, %mat[%mi] : memref<256xi32>
          }
        }
      } else {
        scf.for %k = %c0 to %c12 step %c1 {
          %ki = arith.index_cast %k : index to i32
          %kb = arith.muli %k, %c16 : index
          scf.for %n = %c0 to %c16 step %c1 {
            %nr = arith.subi %c15, %n : index
            %nri = arith.index_cast %nr : index to i32
            %w = func.call @adst16_coeff(%stab, %ki, %nri) : (memref<17xi32>, i32, i32) -> i32
            %mi = arith.addi %kb, %n : index
            memref.store %w, %mat[%mi] : memref<256xi32>
          }
        }
      }
    }
    return
  }

  func.func private @fill_tx16_mat_t(%mat: memref<256xi32>, %ctab: memref<17xi32>, %stab: memref<17xi32>, %mode: i32, %kl: index) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c15 = arith.constant 15 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %is0 = arith.cmpi eq, %mode, %c0_i32 : i32
    scf.if %is0 {
      scf.for %n = %c0 to %c16 step %c1 {
        %ni = arith.index_cast %n : index to i32
        %nb = arith.muli %n, %c16 : index
        scf.for %k = %c0 to %kl step %c1 {
          %ki = arith.index_cast %k : index to i32
          %w = func.call @dct16_coeff(%ctab, %ki, %ni) : (memref<17xi32>, i32, i32) -> i32
          %mi = arith.addi %nb, %k : index
          memref.store %w, %mat[%mi] : memref<256xi32>
        }
      }
    } else {
      %is1 = arith.cmpi eq, %mode, %c1_i32 : i32
      scf.if %is1 {
        scf.for %n = %c0 to %c16 step %c1 {
          %ni = arith.index_cast %n : index to i32
          %nb = arith.muli %n, %c16 : index
          scf.for %k = %c0 to %kl step %c1 {
            %ki = arith.index_cast %k : index to i32
            %w = func.call @adst16_coeff(%stab, %ki, %ni) : (memref<17xi32>, i32, i32) -> i32
            %mi = arith.addi %nb, %k : index
            memref.store %w, %mat[%mi] : memref<256xi32>
          }
        }
      } else {
        scf.for %n = %c0 to %c16 step %c1 {
          %nr = arith.subi %c15, %n : index
          %nri = arith.index_cast %nr : index to i32
          %nb = arith.muli %n, %c16 : index
          scf.for %k = %c0 to %kl step %c1 {
            %ki = arith.index_cast %k : index to i32
            %w = func.call @adst16_coeff(%stab, %ki, %nri) : (memref<17xi32>, i32, i32) -> i32
            %mi = arith.addi %nb, %k : index
            memref.store %w, %mat[%mi] : memref<256xi32>
          }
        }
      }
    }
    return
  }

  func.func @av2_ftx16x16(%in: memref<256xi32>, %out: memref<256xi32>, %tx_type: i32) {
    %ctab = memref.alloca() : memref<17xi32>
    %stab = memref.alloca() : memref<17xi32>
    %rmat = memref.alloca() : memref<256xi32>
    %cmat = memref.alloca() : memref<256xi32>
    %tmp  = memref.alloca() : memref<256xi32>
    func.call @fill_cos32_tab(%ctab) : (memref<17xi32>) -> ()
    func.call @fill_sin33_tab(%stab) : (memref<17xi32>) -> ()
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c12 = arith.constant 12 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %c5_i32 = arith.constant 5 : i32
    %c6_i32 = arith.constant 6 : i32
    %c7_i32 = arith.constant 7 : i32
    %c8_i32 = arith.constant 8 : i32
    %t_eq1 = arith.cmpi eq, %tx_type, %c1_i32 : i32
    %t_eq2 = arith.cmpi eq, %tx_type, %c2_i32 : i32
    %t_eq3 = arith.cmpi eq, %tx_type, %c3_i32 : i32
    %t_eq4 = arith.cmpi eq, %tx_type, %c4_i32 : i32
    %t_eq5 = arith.cmpi eq, %tx_type, %c5_i32 : i32
    %t_eq6 = arith.cmpi eq, %tx_type, %c6_i32 : i32
    %t_eq7 = arith.cmpi eq, %tx_type, %c7_i32 : i32
    %t_eq8 = arith.cmpi eq, %tx_type, %c8_i32 : i32
    %r_a0 = arith.ori %t_eq1, %t_eq3 : i1
    %r_adst = arith.ori %r_a0, %t_eq7 : i1
    %r_f0 = arith.ori %t_eq4, %t_eq6 : i1
    %r_flip = arith.ori %r_f0, %t_eq8 : i1
    %c_a0 = arith.ori %t_eq2, %t_eq3 : i1
    %c_adst = arith.ori %c_a0, %t_eq6 : i1
    %c_f0 = arith.ori %t_eq5, %t_eq7 : i1
    %c_flip = arith.ori %c_f0, %t_eq8 : i1
    %rm0 = arith.select %r_adst, %c1_i32, %c0_i32 : i32
    %rm  = arith.select %r_flip, %c2_i32, %rm0 : i32
    %cm0 = arith.select %c_adst, %c1_i32, %c0_i32 : i32
    %cm  = arith.select %c_flip, %c2_i32, %cm0 : i32
    func.call @fill_tx16_mat_f(%rmat, %ctab, %stab, %rm) : (memref<256xi32>, memref<17xi32>, memref<17xi32>, i32) -> ()
    func.call @fill_tx16_mat_f(%cmat, %ctab, %stab, %cm) : (memref<256xi32>, memref<17xi32>, memref<17xi32>, i32) -> ()
    // Row pass (16 rows x 12 freqs, <<4 upscale)
    scf.for %r = %c0 to %c16 step %c1 {
      %rb = arith.muli %r, %c16 : index
      scf.for %k = %c0 to %c12 step %c1 {
        %kb = arith.muli %k, %c16 : index
        %sum = scf.for %n = %c0 to %c16 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %ii = arith.addi %rb, %n : index
          %v = memref.load %in[%ii] : memref<256xi32>
          %vs = arith.shli %v, %c4_i32 : i32
          %mi = arith.addi %kb, %n : index
          %w = memref.load %rmat[%mi] : memref<256xi32>
          %p = arith.muli %vs, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %y = func.call @round_shift12(%sum) : (i32) -> i32
        %ti = arith.addi %rb, %k : index
        memref.store %y, %tmp[%ti] : memref<256xi32>
      }
    }
    // Zero output & Column pass (12 cols x 12 freqs)
    scf.for %z = %c0 to %c16 step %c1 {
      %zb = arith.muli %z, %c16 : index
      scf.for %x = %c0 to %c16 step %c1 {
        %zi = arith.addi %zb, %x : index
        memref.store %c0_i32, %out[%zi] : memref<256xi32>
      }
    }
    scf.for %c = %c0 to %c12 step %c1 {
      scf.for %k = %c0 to %c12 step %c1 {
        %kb = arith.muli %k, %c16 : index
        %sum = scf.for %n = %c0 to %c16 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %nb = arith.muli %n, %c16 : index
          %ti = arith.addi %nb, %c : index
          %v = memref.load %tmp[%ti] : memref<256xi32>
          %mi = arith.addi %kb, %n : index
          %w = memref.load %cmat[%mi] : memref<256xi32>
          %p = arith.muli %v, %w : i32
          %na = arith.addi %acc, %p : i32
          scf.yield %na : i32
        }
        %y = func.call @round_shift12(%sum) : (i32) -> i32
        %oi = arith.addi %kb, %c : index
        memref.store %y, %out[%oi] : memref<256xi32>
      }
    }
    return
  }

  func.func @av2_itx16x16(%in: memref<256xi32>, %out: memref<256xi32>, %tx_type: i32, %k_lim: i32) {
    %ctab = memref.alloca() : memref<17xi32>
    %stab = memref.alloca() : memref<17xi32>
    %rmat = memref.alloca() : memref<256xi32>
    %cmat = memref.alloca() : memref<256xi32>
    %tmp  = memref.alloca() : memref<256xi32>
    %colb = memref.alloca() : memref<16xi32>
    func.call @fill_cos32_tab(%ctab) : (memref<17xi32>) -> ()
    func.call @fill_sin33_tab(%stab) : (memref<17xi32>) -> ()
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %kl = arith.index_cast %k_lim : i32 to index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %c5_i32 = arith.constant 5 : i32
    %c6_i32 = arith.constant 6 : i32
    %c7_i32 = arith.constant 7 : i32
    %c8_i32 = arith.constant 8 : i32
    %c512_i32 = arith.constant 512 : i32
    %c10_i32 = arith.constant 10 : i32
    %t_eq1 = arith.cmpi eq, %tx_type, %c1_i32 : i32
    %t_eq2 = arith.cmpi eq, %tx_type, %c2_i32 : i32
    %t_eq3 = arith.cmpi eq, %tx_type, %c3_i32 : i32
    %t_eq4 = arith.cmpi eq, %tx_type, %c4_i32 : i32
    %t_eq5 = arith.cmpi eq, %tx_type, %c5_i32 : i32
    %t_eq6 = arith.cmpi eq, %tx_type, %c6_i32 : i32
    %t_eq7 = arith.cmpi eq, %tx_type, %c7_i32 : i32
    %t_eq8 = arith.cmpi eq, %tx_type, %c8_i32 : i32
    %r_a0 = arith.ori %t_eq1, %t_eq3 : i1
    %r_adst = arith.ori %r_a0, %t_eq7 : i1
    %r_f0 = arith.ori %t_eq4, %t_eq6 : i1
    %r_flip = arith.ori %r_f0, %t_eq8 : i1
    %c_a0 = arith.ori %t_eq2, %t_eq3 : i1
    %c_adst = arith.ori %c_a0, %t_eq6 : i1
    %c_f0 = arith.ori %t_eq5, %t_eq7 : i1
    %c_flip = arith.ori %c_f0, %t_eq8 : i1
    %rm0 = arith.select %r_adst, %c1_i32, %c0_i32 : i32
    %rm  = arith.select %r_flip, %c2_i32, %rm0 : i32
    %cm0 = arith.select %c_adst, %c1_i32, %c0_i32 : i32
    %cm  = arith.select %c_flip, %c2_i32, %cm0 : i32
    func.call @fill_tx16_mat_t(%rmat, %ctab, %stab, %rm, %kl) : (memref<256xi32>, memref<17xi32>, memref<17xi32>, i32, index) -> ()
    func.call @fill_tx16_mat_t(%cmat, %ctab, %stab, %cm, %kl) : (memref<256xi32>, memref<17xi32>, memref<17xi32>, i32, index) -> ()
    // Column pass (0..k_lim cols -> 16 rows, stride-1 NEON + zero-column skipping)
    scf.for %c = %c0 to %kl step %c1 {
      %col_nz = scf.for %k = %c0 to %kl step %c1 iter_args(%nz = %c0_i32) -> (i32) {
        %kb = arith.muli %k, %c16 : index
        %ii = arith.addi %kb, %c : index
        %v = memref.load %in[%ii] : memref<256xi32>
        memref.store %v, %colb[%k] : memref<16xi32>
        %nzn = arith.ori %nz, %v : i32
        scf.yield %nzn : i32
      }
      %is_z = arith.cmpi eq, %col_nz, %c0_i32 : i32
      scf.if %is_z {
        scf.for %n = %c0 to %c16 step %c1 {
          %nb = arith.muli %n, %c16 : index
          %ti = arith.addi %nb, %c : index
          memref.store %c0_i32, %tmp[%ti] : memref<256xi32>
        }
      } else {
        scf.for %n = %c0 to %c16 step %c1 {
          %nb = arith.muli %n, %c16 : index
          %sum = scf.for %k = %c0 to %kl step %c1 iter_args(%acc = %c0_i32) -> (i32) {
            %v = memref.load %colb[%k] : memref<16xi32>
            %mi = arith.addi %nb, %k : index
            %w = memref.load %cmat[%mi] : memref<256xi32>
            %p = arith.muli %v, %w : i32
            %na = arith.addi %acc, %p : i32
            scf.yield %na : i32
          }
          %x = func.call @round_shift12(%sum) : (i32) -> i32
          %ti = arith.addi %nb, %c : index
          memref.store %x, %tmp[%ti] : memref<256xi32>
        }
      }
    }
    // Row pass (16 rows x 16 cols -> >> 10, stride-1 NEON + zero-row skipping)
    scf.for %r = %c0 to %c16 step %c1 {
      %rb = arith.muli %r, %c16 : index
      %row_nz = scf.for %k = %c0 to %kl step %c1 iter_args(%nz = %c0_i32) -> (i32) {
        %ti = arith.addi %rb, %k : index
        %v = memref.load %tmp[%ti] : memref<256xi32>
        %nzn = arith.ori %nz, %v : i32
        scf.yield %nzn : i32
      }
      %rz = arith.cmpi eq, %row_nz, %c0_i32 : i32
      scf.if %rz {
        scf.for %n = %c0 to %c16 step %c1 {
          %oi = arith.addi %rb, %n : index
          memref.store %c0_i32, %out[%oi] : memref<256xi32>
        }
      } else {
        scf.for %n = %c0 to %c16 step %c1 {
          %nb = arith.muli %n, %c16 : index
          %sum = scf.for %k = %c0 to %kl step %c1 iter_args(%acc = %c0_i32) -> (i32) {
            %ti = arith.addi %rb, %k : index
            %v = memref.load %tmp[%ti] : memref<256xi32>
            %mi = arith.addi %nb, %k : index
            %w = memref.load %rmat[%mi] : memref<256xi32>
            %p = arith.muli %v, %w : i32
            %na = arith.addi %acc, %p : i32
            scf.yield %na : i32
          }
          %x = func.call @round_shift12(%sum) : (i32) -> i32
          %xr = arith.addi %x, %c512_i32 : i32
          %val = arith.shrsi %xr, %c10_i32 : i32
          %oi = arith.addi %rb, %n : index
          memref.store %val, %out[%oi] : memref<256xi32>
        }
      }
    }
    return
  }
}
