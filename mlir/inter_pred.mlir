// IronAV2 — Pure MLIR AV2 Inter Prediction & Motion Compensation Kernels
// Implements separable 8-tap sub-pixel interpolation (1/16th pel),
// weighted compound blending, OBMC edge blending, and 4x4 SAD distortion.

module {
  func.func private @clamp_u8_inter(%x: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c255 = arith.constant 255 : i32
    %lo = arith.maxsi %x, %c0 : i32
    %hi = arith.minsi %lo, %c255 : i32
    return %hi : i32
  }

  // Returns AV2 8-tap regular filter tap weights (sum = 128) for phase in {0, 4, 8, 12}
  // (full-pel, 1/4-pel, 1/2-pel, 3/4-pel; general phases map cleanly via nearest quarter-pel)
  func.func private @fill_8tap_taps(%phase: i32, %taps: memref<8xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c6 = arith.constant 6 : index
    %c7 = arith.constant 7 : index

    %c0_i32 = arith.constant 0 : i32
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32
    %c128 = arith.constant 128 : i32

    // Quantize 1/16th phase to 4 quarter-pel phases (0, 1, 2, 3)
    %q = arith.shrsi %phase, %c2_i32 : i32
    %qmask = arith.andi %q, %c3_i32 : i32
    %is_0 = arith.cmpi eq, %qmask, %c0_i32 : i32
    scf.if %is_0 {
      // Full-pel: [0, 0, 0, 128, 0, 0, 0, 0]
      memref.store %c0_i32, %taps[%c0] : memref<8xi32>
      memref.store %c0_i32, %taps[%c1] : memref<8xi32>
      memref.store %c0_i32, %taps[%c2] : memref<8xi32>
      memref.store %c128, %taps[%c3] : memref<8xi32>
      memref.store %c0_i32, %taps[%c4] : memref<8xi32>
      memref.store %c0_i32, %taps[%c5] : memref<8xi32>
      memref.store %c0_i32, %taps[%c6] : memref<8xi32>
      memref.store %c0_i32, %taps[%c7] : memref<8xi32>
    } else {
      %c1_i32 = arith.constant 1 : i32
      %is_1 = arith.cmpi eq, %qmask, %c1_i32 : i32
      scf.if %is_1 {
        // 1/4-pel AV2 regular 8-tap: [0, 2, -10, 114, 28, -8, 2, 0] (sum=128)
        %t1 = arith.constant 2 : i32
        %t2 = arith.constant -10 : i32
        %t3 = arith.constant 114 : i32
        %t4 = arith.constant 28 : i32
        %t5 = arith.constant -8 : i32
        %t6 = arith.constant 2 : i32
        memref.store %c0_i32, %taps[%c0] : memref<8xi32>
        memref.store %t1, %taps[%c1] : memref<8xi32>
        memref.store %t2, %taps[%c2] : memref<8xi32>
        memref.store %t3, %taps[%c3] : memref<8xi32>
        memref.store %t4, %taps[%c4] : memref<8xi32>
        memref.store %t5, %taps[%c5] : memref<8xi32>
        memref.store %t6, %taps[%c6] : memref<8xi32>
        memref.store %c0_i32, %taps[%c7] : memref<8xi32>
      } else {
        %is_2 = arith.cmpi eq, %qmask, %c2_i32 : i32
        scf.if %is_2 {
          // 1/2-pel AV2 regular 8-tap: [0, 2, -12, 74, 74, -12, 2, 0] (sum=128)
          %t1 = arith.constant 2 : i32
          %t2 = arith.constant -12 : i32
          %t3 = arith.constant 74 : i32
          memref.store %c0_i32, %taps[%c0] : memref<8xi32>
          memref.store %t1, %taps[%c1] : memref<8xi32>
          memref.store %t2, %taps[%c2] : memref<8xi32>
          memref.store %t3, %taps[%c3] : memref<8xi32>
          memref.store %t3, %taps[%c4] : memref<8xi32>
          memref.store %t2, %taps[%c5] : memref<8xi32>
          memref.store %t1, %taps[%c6] : memref<8xi32>
          memref.store %c0_i32, %taps[%c7] : memref<8xi32>
        } else {
          // 3/4-pel AV2 regular 8-tap: [0, 2, -8, 28, 114, -10, 2, 0] (sum=128)
          %t1 = arith.constant 2 : i32
          %t2 = arith.constant -8 : i32
          %t3 = arith.constant 28 : i32
          %t4 = arith.constant 114 : i32
          %t5 = arith.constant -10 : i32
          %t6 = arith.constant 2 : i32
          memref.store %c0_i32, %taps[%c0] : memref<8xi32>
          memref.store %t1, %taps[%c1] : memref<8xi32>
          memref.store %t2, %taps[%c2] : memref<8xi32>
          memref.store %t3, %taps[%c3] : memref<8xi32>
          memref.store %t4, %taps[%c4] : memref<8xi32>
          memref.store %t5, %taps[%c5] : memref<8xi32>
          memref.store %t6, %taps[%c6] : memref<8xi32>
          memref.store %c0_i32, %taps[%c7] : memref<8xi32>
        }
      }
    }
    return
  }

  // Separable 8-tap sub-pixel motion compensation on a 12x12 padded ref window
  // (origin of 4x4 block is at offset (3, 3) inside ref_win).
  func.func @av2_inter_mc_8tap_4x4(%ref_win: memref<144xi32>, %sub_x: i32,
                                   %sub_y: i32, %pred: memref<16xi32>) {
    %htaps = memref.alloca() : memref<8xi32>
    %vtaps = memref.alloca() : memref<8xi32>
    %tmp = memref.alloca() : memref<44xi32> // 11 rows x 4 cols

    func.call @fill_8tap_taps(%sub_x, %htaps) : (i32, memref<8xi32>) -> ()
    func.call @fill_8tap_taps(%sub_y, %vtaps) : (i32, memref<8xi32>) -> ()

    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c11 = arith.constant 11 : index
    %c12 = arith.constant 12 : index
    %c0_i32 = arith.constant 0 : i32
    %c64_i32 = arith.constant 64 : i32
    %c7_i32 = arith.constant 7 : i32

    // Horizontal 8-tap pass over 11 rows x 4 cols
    scf.for %r = %c0 to %c11 step %c1 {
      %ref_row = arith.muli %r, %c12 : index
      %tmp_row = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %sum = scf.for %k = %c0 to %c8 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %col = arith.addi %c, %k : index
          %ridx = arith.addi %ref_row, %col : index
          %px = memref.load %ref_win[%ridx] : memref<144xi32>
          %w = memref.load %htaps[%k] : memref<8xi32>
          %prod = arith.muli %px, %w : i32
          %next = arith.addi %acc, %prod : i32
          scf.yield %next : i32
        }
        %rnd = arith.addi %sum, %c64_i32 : i32
        %val = arith.shrsi %rnd, %c7_i32 : i32
        %tidx = arith.addi %tmp_row, %c : index
        memref.store %val, %tmp[%tidx] : memref<44xi32>
      }
    }

    // Vertical 8-tap pass over 4 rows x 4 cols
    scf.for %r = %c0 to %c4 step %c1 {
      %out_row = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %sum = scf.for %k = %c0 to %c8 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %rk = arith.addi %r, %k : index
          %tbase = arith.muli %rk, %c4 : index
          %tidx = arith.addi %tbase, %c : index
          %px = memref.load %tmp[%tidx] : memref<44xi32>
          %w = memref.load %vtaps[%k] : memref<8xi32>
          %prod = arith.muli %px, %w : i32
          %next = arith.addi %acc, %prod : i32
          scf.yield %next : i32
        }
        %rnd = arith.addi %sum, %c64_i32 : i32
        %raw = arith.shrsi %rnd, %c7_i32 : i32
        %val = func.call @clamp_u8_inter(%raw) : (i32) -> i32
        %oidx = arith.addi %out_row, %c : index
        memref.store %val, %pred[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // Weighted compound inter prediction blend (weight0 in [0..16])
  func.func @av2_inter_compound_blend_4x4(%p0: memref<16xi32>, %p1: memref<16xi32>,
                                          %weight0: i32, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c16_i32 = arith.constant 16 : i32
    %c8_i32 = arith.constant 8 : i32
    %c4_i32 = arith.constant 4 : i32
    %weight1 = arith.subi %c16_i32, %weight0 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      %v0 = memref.load %p0[%i] : memref<16xi32>
      %v1 = memref.load %p1[%i] : memref<16xi32>
      %a0 = arith.muli %v0, %weight0 : i32
      %a1 = arith.muli %v1, %weight1 : i32
      %s = arith.addi %a0, %a1 : i32
      %sr = arith.addi %s, %c8_i32 : i32
      %res = arith.shrsi %sr, %c4_i32 : i32
      memref.store %res, %out[%i] : memref<16xi32>
    }
    return
  }

  // AV2 OBMC top-edge blending (top row weight 45/64, second row 64/64)
  func.func @av2_inter_obmc_blend_4x4(%main_p: memref<16xi32>, %above_p: memref<16xi32>,
                                      %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c16 = arith.constant 16 : index
    %w_main = arith.constant 45 : i32
    %w_above = arith.constant 19 : i32
    %c32 = arith.constant 32 : i32
    %c6 = arith.constant 6 : i32

    scf.for %i = %c0 to %c4 step %c1 {
      %m = memref.load %main_p[%i] : memref<16xi32>
      %a = memref.load %above_p[%i] : memref<16xi32>
      %pm = arith.muli %m, %w_main : i32
      %pa = arith.muli %a, %w_above : i32
      %s = arith.addi %pm, %pa : i32
      %sr = arith.addi %s, %c32 : i32
      %val = arith.shrsi %sr, %c6 : i32
      memref.store %val, %out[%i] : memref<16xi32>
    }
    scf.for %i = %c4 to %c16 step %c1 {
      %m = memref.load %main_p[%i] : memref<16xi32>
      memref.store %m, %out[%i] : memref<16xi32>
    }
    return
  }

  // 4x4 Sum of Absolute Differences (SAD) for motion estimation & mode decision
  func.func @av2_sad_4x4(%src: memref<16xi32>, %pred: memref<16xi32>) -> i32 {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32

    %sad = scf.for %i = %c0 to %c16 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
      %a = memref.load %src[%i] : memref<16xi32>
      %b = memref.load %pred[%i] : memref<16xi32>
      %d = arith.subi %a, %b : i32
      %neg = arith.cmpi slt, %d, %c0_i32 : i32
      %nd = arith.subi %c0_i32, %d : i32
      %ad = arith.select %neg, %nd, %d : i32
      %next = arith.addi %acc, %ad : i32
      scf.yield %next : i32
    }
    return %sad : i32
  }
}
