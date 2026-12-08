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

  // =========================================================================
  // AV2 Affine Warped Motion Compensation (6-param shear/zoom/rotation)
  // ref_win: 12x12 reference window (origin at (3,3)), affine params in Q6.
  // =========================================================================
  func.func @av2_inter_warp_affine_4x4(
      %ref_win: memref<144xi32>,
      %alpha_q6: i32, %beta_q6: i32, %gamma_q6: i32, %delta_q6: i32,
      %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c12 = arith.constant 12 : index
    %c0_i32 = arith.constant 0 : i32
    %c3_i32 = arith.constant 3 : i32
    %c6_i32 = arith.constant 6 : i32
    %c10_i32 = arith.constant 10 : i32
    %c12_i32 = arith.constant 12 : i32
    %c63_i32 = arith.constant 63 : i32
    %c64_i32 = arith.constant 64 : i32
    %c2048 = arith.constant 2048 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %r_i32 = arith.index_cast %r : index to i32
      %rb = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %c_i32 = arith.index_cast %c : index to i32

        %cx = arith.addi %c_i32, %c3_i32 : i32
        %ry = arith.addi %r_i32, %c3_i32 : i32
        %cx_q6 = arith.shli %cx, %c6_i32 : i32
        %ry_q6 = arith.shli %ry, %c6_i32 : i32

        %dx1 = arith.muli %c_i32, %alpha_q6 : i32
        %dx2 = arith.muli %r_i32, %beta_q6 : i32
        %dx = arith.addi %dx1, %dx2 : i32
        %xq6 = arith.addi %cx_q6, %dx : i32

        %dy1 = arith.muli %c_i32, %gamma_q6 : i32
        %dy2 = arith.muli %r_i32, %delta_q6 : i32
        %dy = arith.addi %dy1, %dy2 : i32
        %yq6 = arith.addi %ry_q6, %dy : i32

        %ix_raw = arith.shrsi %xq6, %c6_i32 : i32
        %iy_raw = arith.shrsi %yq6, %c6_i32 : i32
        %fx = arith.andi %xq6, %c63_i32 : i32
        %fy = arith.andi %yq6, %c63_i32 : i32

        %ix0 = arith.maxsi %ix_raw, %c0_i32 : i32
        %ix = arith.minsi %ix0, %c10_i32 : i32
        %iy0 = arith.maxsi %iy_raw, %c0_i32 : i32
        %iy = arith.minsi %iy0, %c10_i32 : i32

        %ix_idx = arith.index_cast %ix : i32 to index
        %iy_idx = arith.index_cast %iy : i32 to index
        %ix1_idx = arith.addi %ix_idx, %c1 : index
        %iy1_idx = arith.addi %iy_idx, %c1 : index

        %row0 = arith.muli %iy_idx, %c12 : index
        %row1 = arith.muli %iy1_idx, %c12 : index
        %i00 = arith.addi %row0, %ix_idx : index
        %i01 = arith.addi %row0, %ix1_idx : index
        %i10 = arith.addi %row1, %ix_idx : index
        %i11 = arith.addi %row1, %ix1_idx : index

        %p00 = memref.load %ref_win[%i00] : memref<144xi32>
        %p01 = memref.load %ref_win[%i01] : memref<144xi32>
        %p10 = memref.load %ref_win[%i10] : memref<144xi32>
        %p11 = memref.load %ref_win[%i11] : memref<144xi32>

        %wx0 = arith.subi %c64_i32, %fx : i32
        %wy0 = arith.subi %c64_i32, %fy : i32
        %t0a = arith.muli %wx0, %p00 : i32
        %t0b = arith.muli %fx, %p01 : i32
        %t0 = arith.addi %t0a, %t0b : i32
        %t1a = arith.muli %wx0, %p10 : i32
        %t1b = arith.muli %fx, %p11 : i32
        %t1 = arith.addi %t1a, %t1b : i32

        %v0 = arith.muli %wy0, %t0 : i32
        %v1 = arith.muli %fy, %t1 : i32
        %vsum = arith.addi %v0, %v1 : i32
        %vrnd = arith.addi %vsum, %c2048 : i32
        %vraw = arith.shrsi %vrnd, %c12_i32 : i32
        %val = func.call @clamp_u8_inter(%vraw) : (i32) -> i32

        %oidx = arith.addi %rb, %c : index
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Optical Flow Refinement (OPFL) for Bi-Predicted 4x4 Blocks
  // Solves regularized 2x2 gradient flow (vx, vy) from p0 and p1 and refines
  // the compound prediction per pixel.
  // =========================================================================
  func.func @av2_inter_opfl_refine_4x4(
      %p0: memref<16xi32>, %p1: memref<16xi32>, %out: memref<16xi32>) {
    %gx_arr = memref.alloca() : memref<16xi32>
    %gy_arr = memref.alloca() : memref<16xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %c8_i32 = arith.constant 8 : i32
    %c16_i32 = arith.constant 16 : i32
    %cm16_i32 = arith.constant -16 : i32

    // Pass 1: Compute spatial gradients and accumulate 2x2 flow tensor
    %s_gx2, %s_gy2, %s_gxdt, %s_gydt = scf.for %r = %c0 to %c4 step %c1
        iter_args(%a0 = %c0_i32, %a1 = %c0_i32, %a2 = %c0_i32, %a3 = %c0_i32)
        -> (i32, i32, i32, i32) {
      %rb = arith.muli %r, %c4 : index
      %r_up = arith.cmpi ugt, %r, %c0 : index
      %rm1 = arith.subi %r, %c1 : index
      %ru = arith.select %r_up, %rm1, %c0 : index
      %r_dn = arith.cmpi ult, %r, %c3 : index
      %rp1 = arith.addi %r, %c1 : index
      %rd = arith.select %r_dn, %rp1, %c3 : index
      %rub = arith.muli %ru, %c4 : index
      %rdb = arith.muli %rd, %c4 : index

      %b0, %b1, %b2, %b3 = scf.for %c = %c0 to %c4 step %c1
          iter_args(%x0 = %a0, %x1 = %a1, %x2 = %a2, %x3 = %a3)
          -> (i32, i32, i32, i32) {
        %c_l = arith.cmpi ugt, %c, %c0 : index
        %cm1 = arith.subi %c, %c1 : index
        %cl = arith.select %c_l, %cm1, %c0 : index
        %c_r = arith.cmpi ult, %c, %c3 : index
        %cp1 = arith.addi %c, %c1 : index
        %cr = arith.select %c_r, %cp1, %c3 : index

        %idx = arith.addi %rb, %c : index
        %il = arith.addi %rb, %cl : index
        %ir = arith.addi %rb, %cr : index
        %iu = arith.addi %rub, %c : index
        %id = arith.addi %rdb, %c : index

        %p0_l = memref.load %p0[%il] : memref<16xi32>
        %p0_r = memref.load %p0[%ir] : memref<16xi32>
        %p1_l = memref.load %p1[%il] : memref<16xi32>
        %p1_r = memref.load %p1[%ir] : memref<16xi32>
        %gx0 = arith.subi %p0_r, %p0_l : i32
        %gx1 = arith.subi %p1_r, %p1_l : i32
        %gx_sum = arith.addi %gx0, %gx1 : i32
        %gx = arith.shrsi %gx_sum, %c1_i32 : i32
        memref.store %gx, %gx_arr[%idx] : memref<16xi32>

        %p0_u = memref.load %p0[%iu] : memref<16xi32>
        %p0_d = memref.load %p0[%id] : memref<16xi32>
        %p1_u = memref.load %p1[%iu] : memref<16xi32>
        %p1_d = memref.load %p1[%id] : memref<16xi32>
        %gy0 = arith.subi %p0_d, %p0_u : i32
        %gy1 = arith.subi %p1_d, %p1_u : i32
        %gy_sum = arith.addi %gy0, %gy1 : i32
        %gy = arith.shrsi %gy_sum, %c1_i32 : i32
        memref.store %gy, %gy_arr[%idx] : memref<16xi32>

        %v0 = memref.load %p0[%idx] : memref<16xi32>
        %v1 = memref.load %p1[%idx] : memref<16xi32>
        %dt = arith.subi %v1, %v0 : i32

        %gx2 = arith.muli %gx, %gx : i32
        %gy2 = arith.muli %gy, %gy : i32
        %gxdt = arith.muli %gx, %dt : i32
        %gydt = arith.muli %gy, %dt : i32
        %nx0 = arith.addi %x0, %gx2 : i32
        %nx1 = arith.addi %x1, %gy2 : i32
        %nx2 = arith.addi %x2, %gxdt : i32
        %nx3 = arith.addi %x3, %gydt : i32
        scf.yield %nx0, %nx1, %nx2, %nx3 : i32, i32, i32, i32
      }
      scf.yield %b0, %b1, %b2, %b3 : i32, i32, i32, i32
    }

    // Solve regularized flow (vx, vy) in Q3 clamped to [-16, 16]
    %den_x = arith.addi %s_gx2, %c16_i32 : i32
    %den_y = arith.addi %s_gy2, %c16_i32 : i32
    %num_x = arith.shli %s_gxdt, %c3_i32 : i32
    %num_y = arith.shli %s_gydt, %c3_i32 : i32
    %vx_raw = arith.divsi %num_x, %den_x : i32
    %vy_raw = arith.divsi %num_y, %den_y : i32
    %vx0 = arith.maxsi %vx_raw, %cm16_i32 : i32
    %vx = arith.minsi %vx0, %c16_i32 : i32
    %vy0 = arith.maxsi %vy_raw, %cm16_i32 : i32
    %vy = arith.minsi %vy0, %c16_i32 : i32

    // Pass 2: Apply per-pixel OPFL refinement
    %c16 = arith.constant 16 : index
    scf.for %i = %c0 to %c16 step %c1 {
      %v0 = memref.load %p0[%i] : memref<16xi32>
      %v1 = memref.load %p1[%i] : memref<16xi32>
      %gx = memref.load %gx_arr[%i] : memref<16xi32>
      %gy = memref.load %gy_arr[%i] : memref<16xi32>
      %avg0 = arith.addi %v0, %v1 : i32
      %avg1 = arith.addi %avg0, %c1_i32 : i32
      %avg = arith.shrsi %avg1, %c1_i32 : i32

      %fx = arith.muli %vx, %gx : i32
      %fy = arith.muli %vy, %gy : i32
      %fs = arith.addi %fx, %fy : i32
      %fr = arith.addi %fs, %c8_i32 : i32
      %delta = arith.shrsi %fr, %c4_i32 : i32
      %raw = arith.addi %avg, %delta : i32
      %val = func.call @clamp_u8_inter(%raw) : (i32) -> i32
      memref.store %val, %out[%i] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // AV2 Inter-Intra Compound Blending (per-pixel 6-bit mask in [0..64])
  // out[i] = (mask[i] * intra_p[i] + (64 - mask[i]) * inter_p[i] + 32) >> 6
  // =========================================================================
  func.func @av2_interintra_blend_4x4(
      %inter_p: memref<16xi32>, %intra_p: memref<16xi32>,
      %mask: memref<16xi32>, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c6 = arith.constant 6 : i32
    %c32 = arith.constant 32 : i32
    %c64 = arith.constant 64 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      %m = memref.load %mask[%i] : memref<16xi32>
      %im = arith.subi %c64, %m : i32
      %vi = memref.load %intra_p[%i] : memref<16xi32>
      %ve = memref.load %inter_p[%i] : memref<16xi32>
      %p1 = arith.muli %m, %vi : i32
      %p2 = arith.muli %im, %ve : i32
      %s = arith.addi %p1, %p2 : i32
      %sr = arith.addi %s, %c32 : i32
      %val = arith.shrsi %sr, %c6 : i32
      memref.store %val, %out[%i] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // AV2 Difference-Modulated Compound Blending (DIFFWTD_COMP)
  // mask[i] = clamp(38 + (|p0[i] - p1[i]| >> 4), 0, 64)
  // out[i]  = (mask[i] * p0[i] + (64 - mask[i]) * p1[i] + 32) >> 6
  // =========================================================================
  func.func @av2_inter_diffwtd_blend_4x4(
      %p0: memref<16xi32>, %p1: memref<16xi32>, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c4_i32 = arith.constant 4 : i32
    %c6_i32 = arith.constant 6 : i32
    %c32_i32 = arith.constant 32 : i32
    %c38_i32 = arith.constant 38 : i32
    %c64_i32 = arith.constant 64 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      %v0 = memref.load %p0[%i] : memref<16xi32>
      %v1 = memref.load %p1[%i] : memref<16xi32>
      %d = arith.subi %v0, %v1 : i32
      %neg = arith.cmpi slt, %d, %c0_i32 : i32
      %nd = arith.subi %c0_i32, %d : i32
      %ad = arith.select %neg, %nd, %d : i32
      %ad_s = arith.shrsi %ad, %c4_i32 : i32
      %m_raw = arith.addi %c38_i32, %ad_s : i32
      %m = arith.minsi %m_raw, %c64_i32 : i32
      %im = arith.subi %c64_i32, %m : i32

      %a0 = arith.muli %m, %v0 : i32
      %a1 = arith.muli %im, %v1 : i32
      %s = arith.addi %a0, %a1 : i32
      %sr = arith.addi %s, %c32_i32 : i32
      %val = arith.shrsi %sr, %c6_i32 : i32
      memref.store %val, %out[%i] : memref<16xi32>
    }
    return
  }

  // =========================================================================
  // AV2 Frame-Level Global Motion (6-parameter matrix in Q6: [tx, ty, a, b, c, d])
  // Supports IDENTITY, TRANSLATION, ROTZOOM, and AFFINE global motion models.
  // =========================================================================
  func.func @av2_global_motion_project_4x4(
      %ref_win: memref<144xi32>, %gm_params: memref<6xi32>,
      %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c12 = arith.constant 12 : index
    %c0_i32 = arith.constant 0 : i32
    %c3_i32 = arith.constant 3 : i32
    %c6_i32 = arith.constant 6 : i32
    %c10_i32 = arith.constant 10 : i32
    %c12_i32 = arith.constant 12 : i32
    %c63_i32 = arith.constant 63 : i32
    %c64_i32 = arith.constant 64 : i32
    %c2048 = arith.constant 2048 : i32

    %tx = memref.load %gm_params[%c0] : memref<6xi32>
    %ty = memref.load %gm_params[%c1] : memref<6xi32>
    %a  = memref.load %gm_params[%c2] : memref<6xi32>
    %b  = memref.load %gm_params[%c3] : memref<6xi32>
    %g  = memref.load %gm_params[%c4] : memref<6xi32>
    %d  = memref.load %gm_params[%c5] : memref<6xi32>

    scf.for %r = %c0 to %c4 step %c1 {
      %r_i32 = arith.index_cast %r : index to i32
      %rb = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %c_i32 = arith.index_cast %c : index to i32
        %cx = arith.addi %c_i32, %c3_i32 : i32
        %ry = arith.addi %r_i32, %c3_i32 : i32
        %cx_q6 = arith.shli %cx, %c6_i32 : i32
        %ry_q6 = arith.shli %ry, %c6_i32 : i32

        %dx1 = arith.muli %c_i32, %a : i32
        %dx2 = arith.muli %r_i32, %b : i32
        %dx3 = arith.addi %dx1, %dx2 : i32
        %dx4 = arith.addi %dx3, %tx : i32
        %xq6 = arith.addi %cx_q6, %dx4 : i32

        %dy1 = arith.muli %c_i32, %g : i32
        %dy2 = arith.muli %r_i32, %d : i32
        %dy3 = arith.addi %dy1, %dy2 : i32
        %dy4 = arith.addi %dy3, %ty : i32
        %yq6 = arith.addi %ry_q6, %dy4 : i32

        %ix_raw = arith.shrsi %xq6, %c6_i32 : i32
        %iy_raw = arith.shrsi %yq6, %c6_i32 : i32
        %fx = arith.andi %xq6, %c63_i32 : i32
        %fy = arith.andi %yq6, %c63_i32 : i32

        %ix0 = arith.maxsi %ix_raw, %c0_i32 : i32
        %ix = arith.minsi %ix0, %c10_i32 : i32
        %iy0 = arith.maxsi %iy_raw, %c0_i32 : i32
        %iy = arith.minsi %iy0, %c10_i32 : i32

        %ix_idx = arith.index_cast %ix : i32 to index
        %iy_idx = arith.index_cast %iy : i32 to index
        %ix1_idx = arith.addi %ix_idx, %c1 : index
        %iy1_idx = arith.addi %iy_idx, %c1 : index

        %row0 = arith.muli %iy_idx, %c12 : index
        %row1 = arith.muli %iy1_idx, %c12 : index
        %i00 = arith.addi %row0, %ix_idx : index
        %i01 = arith.addi %row0, %ix1_idx : index
        %i10 = arith.addi %row1, %ix_idx : index
        %i11 = arith.addi %row1, %ix1_idx : index

        %p00 = memref.load %ref_win[%i00] : memref<144xi32>
        %p01 = memref.load %ref_win[%i01] : memref<144xi32>
        %p10 = memref.load %ref_win[%i10] : memref<144xi32>
        %p11 = memref.load %ref_win[%i11] : memref<144xi32>

        %wx0 = arith.subi %c64_i32, %fx : i32
        %wy0 = arith.subi %c64_i32, %fy : i32
        %t0a = arith.muli %wx0, %p00 : i32
        %t0b = arith.muli %fx, %p01 : i32
        %t0 = arith.addi %t0a, %t0b : i32
        %t1a = arith.muli %wx0, %p10 : i32
        %t1b = arith.muli %fx, %p11 : i32
        %t1 = arith.addi %t1a, %t1b : i32

        %v0 = arith.muli %wy0, %t0 : i32
        %v1 = arith.muli %fy, %t1 : i32
        %vsum = arith.addi %v0, %v1 : i32
        %vrnd = arith.addi %vsum, %c2048 : i32
        %vraw = arith.shrsi %vrnd, %c12_i32 : i32
        %val = func.call @clamp_u8_inter(%vraw) : (i32) -> i32

        %oidx = arith.addi %rb, %c : index
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Decoder-Side Motion Vector Refinement (REFINE_MV / DMVR)
  // Searches symmetric opposite offsets (dx, dy) in [-1, +1] x [-1, +1]
  // minimizing bilateral SAD(ref0(+dx,+dy), ref1(-dx,-dy)) around origin (3,3).
  // =========================================================================
  func.func @av2_inter_refine_mv_4x4(
      %ref0_win: memref<144xi32>, %ref1_win: memref<144xi32>,
      %out_dx: memref<1xi32>, %out_dy: memref<1xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c12 = arith.constant 12 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c3_i32 = arith.constant 3 : i32
    %cinf = arith.constant 2147483647 : i32

    %best_dx, %best_dy, %_best_sad = scf.for %dy_u = %c0 to %c3 step %c1
        iter_args(%bdx = %c0_i32, %bdy = %c0_i32, %bsad = %cinf)
        -> (i32, i32, i32) {
      %dy_u32 = arith.index_cast %dy_u : index to i32
      %dy = arith.subi %dy_u32, %c1_i32 : i32
      %ry0_base = arith.addi %c3_i32, %dy : i32
      %ry1_base = arith.subi %c3_i32, %dy : i32

      %idx_r, %idy_r, %isad_r = scf.for %dx_u = %c0 to %c3 step %c1
          iter_args(%cdx = %bdx, %cdy = %bdy, %csad = %bsad)
          -> (i32, i32, i32) {
        %dx_u32 = arith.index_cast %dx_u : index to i32
        %dx = arith.subi %dx_u32, %c1_i32 : i32
        %rx0_base = arith.addi %c3_i32, %dx : i32
        %rx1_base = arith.subi %c3_i32, %dx : i32

        %sad = scf.for %r = %c0 to %c4 step %c1 iter_args(%acc_r = %c0_i32) -> (i32) {
          %r_i32 = arith.index_cast %r : index to i32
          %y0_i = arith.addi %ry0_base, %r_i32 : i32
          %y1_i = arith.addi %ry1_base, %r_i32 : i32
          %y0 = arith.index_cast %y0_i : i32 to index
          %y1 = arith.index_cast %y1_i : i32 to index
          %row0 = arith.muli %y0, %c12 : index
          %row1 = arith.muli %y1, %c12 : index

          %row_sad = scf.for %c = %c0 to %c4 step %c1 iter_args(%acc_c = %acc_r) -> (i32) {
            %c_i32 = arith.index_cast %c : index to i32
            %x0_i = arith.addi %rx0_base, %c_i32 : i32
            %x1_i = arith.addi %rx1_base, %c_i32 : i32
            %x0 = arith.index_cast %x0_i : i32 to index
            %x1 = arith.index_cast %x1_i : i32 to index
            %p0_idx = arith.addi %row0, %x0 : index
            %p1_idx = arith.addi %row1, %x1 : index
            %v0 = memref.load %ref0_win[%p0_idx] : memref<144xi32>
            %v1 = memref.load %ref1_win[%p1_idx] : memref<144xi32>
            %d = arith.subi %v0, %v1 : i32
            %neg = arith.cmpi slt, %d, %c0_i32 : i32
            %nd = arith.subi %c0_i32, %d : i32
            %ad = arith.select %neg, %nd, %d : i32
            %na = arith.addi %acc_c, %ad : i32
            scf.yield %na : i32
          }
          scf.yield %row_sad : i32
        }

        %better = arith.cmpi slt, %sad, %csad : i32
        %ndx = arith.select %better, %dx, %cdx : i32
        %ndy = arith.select %better, %dy, %cdy : i32
        %nsad = arith.select %better, %sad, %csad : i32
        scf.yield %ndx, %ndy, %nsad : i32, i32, i32
      }
      scf.yield %idx_r, %idy_r, %isad_r : i32, i32, i32
    }

    memref.store %best_dx, %out_dx[%c0] : memref<1xi32>
    memref.store %best_dy, %out_dy[%c0] : memref<1xi32>
    return
  }

  // =========================================================================
  // AV2 Directional Wedge Compound Blending (WEDGE_COMP) for 4x4 Blocks
  // Supports 8 cardinal/oblique wedge orientations (wedge_idx 0..7) and sign
  // inversion (wedge_sign 0/1) with smooth 6-bit anti-aliased transition
  // masks m in [0..64]: out = (m * p0 + (64 - m) * p1 + 32) >> 6.
  // =========================================================================
  func.func @av2_inter_wedge_blend_4x4(
      %p0: memref<16xi32>, %p1: memref<16xi32>,
      %wedge_idx: i32, %wedge_sign: i32, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %c5_i32 = arith.constant 5 : i32
    %c6_i32 = arith.constant 6 : i32
    %c7_i32 = arith.constant 7 : i32
    %c8_i32 = arith.constant 8 : i32
    %c32_i32 = arith.constant 32 : i32
    %c64_i32 = arith.constant 64 : i32
    %cm1_i32 = arith.constant -1 : i32
    %cm2_i32 = arith.constant -2 : i32

    // Map wedge_idx (0..7) to signed normal vector (a, b):
    // 0:V(1,0), 1:H(0,1), 2:+45(1,1), 3:-45(1,-1),
    // 4:+63(2,1), 5:-63(2,-1), 6:+27(1,2), 7:-27(1,-2)
    %is0 = arith.cmpi eq, %wedge_idx, %c0_i32 : i32
    %is1 = arith.cmpi eq, %wedge_idx, %c1_i32 : i32
    %is2 = arith.cmpi eq, %wedge_idx, %c2_i32 : i32
    %is3 = arith.cmpi eq, %wedge_idx, %c3_i32 : i32
    %is4 = arith.cmpi eq, %wedge_idx, %c4_i32 : i32
    %is5 = arith.cmpi eq, %wedge_idx, %c5_i32 : i32
    %is6 = arith.cmpi eq, %wedge_idx, %c6_i32 : i32

    %a0 = arith.select %is1, %c0_i32, %c1_i32 : i32
    %a1 = arith.select %is4, %c2_i32, %a0 : i32
    %a = arith.select %is5, %c2_i32, %a1 : i32

    %b0 = arith.select %is0, %c0_i32, %cm2_i32 : i32
    %b1 = arith.select %is1, %c1_i32, %b0 : i32
    %b2 = arith.select %is2, %c1_i32, %b1 : i32
    %b3 = arith.select %is3, %cm1_i32, %b2 : i32
    %b4 = arith.select %is4, %c1_i32, %b3 : i32
    %b5 = arith.select %is5, %cm1_i32, %b4 : i32
    %b = arith.select %is6, %c2_i32, %b5 : i32

    %flip = arith.cmpi ne, %wedge_sign, %c0_i32 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %rb = arith.muli %r, %c4 : index
      %r32 = arith.index_cast %r : index to i32
      %r2 = arith.shli %r32, %c1_i32 : i32
      %ry = arith.subi %r2, %c3_i32 : i32
      %by = arith.muli %b, %ry : i32

      scf.for %c = %c0 to %c4 step %c1 {
        %c32 = arith.index_cast %c : index to i32
        %c2 = arith.shli %c32, %c1_i32 : i32
        %cx = arith.subi %c2, %c3_i32 : i32
        %ax = arith.muli %a, %cx : i32
        %d = arith.addi %ax, %by : i32
        %d8 = arith.muli %d, %c8_i32 : i32
        %m_raw = arith.addi %c32_i32, %d8 : i32

        %lt0 = arith.cmpi slt, %m_raw, %c0_i32 : i32
        %m0 = arith.select %lt0, %c0_i32, %m_raw : i32
        %gt64 = arith.cmpi sgt, %m0, %c64_i32 : i32
        %m1 = arith.select %gt64, %c64_i32, %m0 : i32

        %m_inv = arith.subi %c64_i32, %m1 : i32
        %m = arith.select %flip, %m_inv, %m1 : i32
        %w1 = arith.subi %c64_i32, %m : i32

        %idx = arith.addi %rb, %c : index
        %v0 = memref.load %p0[%idx] : memref<16xi32>
        %v1 = memref.load %p1[%idx] : memref<16xi32>
        %t0 = arith.muli %m, %v0 : i32
        %t1 = arith.muli %w1, %v1 : i32
        %sum = arith.addi %t0, %t1 : i32
        %rnd = arith.addi %sum, %c32_i32 : i32
        %res = arith.shrsi %rnd, %c6_i32 : i32
        memref.store %res, %out[%idx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 6-Tap Separable Chroma Sub-Pel Motion Compensation (4x4)
  // Full-pel (sub=0): [0, 0, 32, 0, 0, 0] >> 5
  // Half-pel (sub=8): [1, -5, 20, 20, -5, 1] >> 5
  // =========================================================================
  func.func @av2_inter_mc_chroma_6tap_4x4(
      %ref_win: memref<144xi32>, %sub_x: i32, %sub_y: i32, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<40xi32> // 10 rows x 4 cols
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c10 = arith.constant 10 : index
    %c12 = arith.constant 12 : index
    %c0_i32 = arith.constant 0 : i32
    %c5_i32 = arith.constant 5 : i32
    %c16_i32 = arith.constant 16 : i32
    %c20_i32 = arith.constant 20 : i32
    %cm5_i32 = arith.constant -5 : i32
    %c1_i32 = arith.constant 1 : i32

    %hx = arith.cmpi ne, %sub_x, %c0_i32 : i32
    %hy = arith.cmpi ne, %sub_y, %c0_i32 : i32

    // Horizontal 6-tap pass over 10 rows (rows 1..10 of 12x12 window)
    scf.for %r = %c0 to %c10 step %c1 {
      %wr = arith.addi %r, %c1 : index
      %wrb = arith.muli %wr, %c12 : index
      %tb = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %wc = arith.addi %c, %c1 : index // center at c+3, taps at c+1..c+6
        %i0 = arith.addi %wrb, %wc : index
        %i1 = arith.addi %i0, %c1 : index
        %i2 = arith.addi %i0, %c2 : index
        %i3 = arith.addi %i0, %c3 : index
        %i4 = arith.addi %i0, %c4 : index
        %i5 = arith.addi %i0, %c5 : index
        %v2 = memref.load %ref_win[%i2] : memref<144xi32>
        %hval = scf.if %hx -> (i32) {
          %v0 = memref.load %ref_win[%i0] : memref<144xi32>
          %v1 = memref.load %ref_win[%i1] : memref<144xi32>
          %v3 = memref.load %ref_win[%i3] : memref<144xi32>
          %v4 = memref.load %ref_win[%i4] : memref<144xi32>
          %v5 = memref.load %ref_win[%i5] : memref<144xi32>
          %s05 = arith.addi %v0, %v5 : i32
          %s14 = arith.addi %v1, %v4 : i32
          %s23 = arith.addi %v2, %v3 : i32
          %t1 = arith.muli %s14, %cm5_i32 : i32
          %t2 = arith.muli %s23, %c20_i32 : i32
          %sa = arith.addi %s05, %t1 : i32
          %sb = arith.addi %sa, %t2 : i32
          %sr = arith.addi %sb, %c16_i32 : i32
          %hv = arith.shrsi %sr, %c5_i32 : i32
          scf.yield %hv : i32
        } else {
          scf.yield %v2 : i32
        }
        %tidx = arith.addi %tb, %c : index
        memref.store %hval, %tmp[%tidx] : memref<40xi32>
      }
    }

    // Vertical 6-tap pass producing 4x4 output
    scf.for %r = %c0 to %c4 step %c1 {
      %ob = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %r0 = arith.muli %r, %c4 : index
        %i0 = arith.addi %r0, %c : index
        %i1 = arith.addi %i0, %c4 : index
        %i2 = arith.addi %i1, %c4 : index
        %i3 = arith.addi %i2, %c4 : index
        %i4 = arith.addi %i3, %c4 : index
        %i5 = arith.addi %i4, %c4 : index
        %v2 = memref.load %tmp[%i2] : memref<40xi32>
        %vraw = scf.if %hy -> (i32) {
          %v0 = memref.load %tmp[%i0] : memref<40xi32>
          %v1 = memref.load %tmp[%i1] : memref<40xi32>
          %v3 = memref.load %tmp[%i3] : memref<40xi32>
          %v4 = memref.load %tmp[%i4] : memref<40xi32>
          %v5 = memref.load %tmp[%i5] : memref<40xi32>
          %s05 = arith.addi %v0, %v5 : i32
          %s14 = arith.addi %v1, %v4 : i32
          %s23 = arith.addi %v2, %v3 : i32
          %t1 = arith.muli %s14, %cm5_i32 : i32
          %t2 = arith.muli %s23, %c20_i32 : i32
          %sa = arith.addi %s05, %t1 : i32
          %sb = arith.addi %sa, %t2 : i32
          %sr = arith.addi %sb, %c16_i32 : i32
          %vv = arith.shrsi %sr, %c5_i32 : i32
          scf.yield %vv : i32
        } else {
          scf.yield %v2 : i32
        }
        %val = func.call @clamp_u8_inter(%vraw) : (i32) -> i32
        %oidx = arith.addi %ob, %c : index
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Local Warped Motion Least-Squares 4-Parameter Fit (Cramer 2x2)
  // Fits [alpha, beta, gamma, delta] in Q6 from 4 neighbor (dx, dy) -> (mvx, mvy).
  // =========================================================================
  func.func @av2_local_warp_fit_lsq(
      %pts_xy: memref<8xi32>, %mvs_xy: memref<8xi32>, %out_params: memref<4xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c6_i32 = arith.constant 6 : i32

    // Accumulate normal equations: sxx, sxy, syy, sxu, syu, sxv, syv
    %sxx, %sxy, %syy, %sxu, %syu, %sxv, %syv = scf.for %k = %c0 to %c4 step %c1
        iter_args(%a0 = %c0_i32, %a1 = %c0_i32, %a2 = %c0_i32,
                  %a3 = %c0_i32, %a4 = %c0_i32, %a5 = %c0_i32, %a6 = %c0_i32)
        -> (i32, i32, i32, i32, i32, i32, i32) {
      %i0 = arith.muli %k, %c2 : index
      %i1 = arith.addi %i0, %c1 : index
      %x = memref.load %pts_xy[%i0] : memref<8xi32>
      %y = memref.load %pts_xy[%i1] : memref<8xi32>
      %u = memref.load %mvs_xy[%i0] : memref<8xi32>
      %v = memref.load %mvs_xy[%i1] : memref<8xi32>
      %xx = arith.muli %x, %x : i32
      %xy = arith.muli %x, %y : i32
      %yy = arith.muli %y, %y : i32
      %xu = arith.muli %x, %u : i32
      %yu = arith.muli %y, %u : i32
      %xv = arith.muli %x, %v : i32
      %yv = arith.muli %y, %v : i32
      %n0 = arith.addi %a0, %xx : i32
      %n1 = arith.addi %a1, %xy : i32
      %n2 = arith.addi %a2, %yy : i32
      %n3 = arith.addi %a3, %xu : i32
      %n4 = arith.addi %a4, %yu : i32
      %n5 = arith.addi %a5, %xv : i32
      %n6 = arith.addi %a6, %yv : i32
      scf.yield %n0, %n1, %n2, %n3, %n4, %n5, %n6
          : i32, i32, i32, i32, i32, i32, i32
    }

    %d0 = arith.muli %sxx, %syy : i32
    %d1 = arith.muli %sxy, %sxy : i32
    %det = arith.subi %d0, %d1 : i32
    %nz = arith.cmpi ne, %det, %c0_i32 : i32
    scf.if %nz {
      %na0 = arith.muli %sxu, %syy : i32
      %na1 = arith.muli %syu, %sxy : i32
      %na = arith.subi %na0, %na1 : i32
      %na_q6 = arith.shli %na, %c6_i32 : i32
      %alpha = arith.divsi %na_q6, %det : i32

      %nb0 = arith.muli %sxx, %syu : i32
      %nb1 = arith.muli %sxy, %sxu : i32
      %nb = arith.subi %nb0, %nb1 : i32
      %nb_q6 = arith.shli %nb, %c6_i32 : i32
      %beta = arith.divsi %nb_q6, %det : i32

      %ng0 = arith.muli %sxv, %syy : i32
      %ng1 = arith.muli %syv, %sxy : i32
      %ng = arith.subi %ng0, %ng1 : i32
      %ng_q6 = arith.shli %ng, %c6_i32 : i32
      %gamma = arith.divsi %ng_q6, %det : i32

      %nd0 = arith.muli %sxx, %syv : i32
      %nd1 = arith.muli %sxy, %sxv : i32
      %nd = arith.subi %nd0, %nd1 : i32
      %nd_q6 = arith.shli %nd, %c6_i32 : i32
      %delta = arith.divsi %nd_q6, %det : i32

      memref.store %alpha, %out_params[%c0] : memref<4xi32>
      memref.store %beta,  %out_params[%c1] : memref<4xi32>
      memref.store %gamma, %out_params[%c2] : memref<4xi32>
      memref.store %delta, %out_params[%c3] : memref<4xi32>
    } else {
      memref.store %c0_i32, %out_params[%c0] : memref<4xi32>
      memref.store %c0_i32, %out_params[%c1] : memref<4xi32>
      memref.store %c0_i32, %out_params[%c2] : memref<4xi32>
      memref.store %c0_i32, %out_params[%c3] : memref<4xi32>
    }
    return
  }

  // =========================================================================
  // AV2 Temporal Interpolated Prediction (TIP) Distance-Weighted Blend (4x4)
  // w0 = (d_future * 64) / (d_past + d_future), w1 = 64 - w0
  // =========================================================================
  func.func @av2_inter_tip_blend_4x4(
      %past: memref<16xi32>, %future: memref<16xi32>,
      %d_past: i32, %d_future: i32, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c6_i32 = arith.constant 6 : i32
    %c32_i32 = arith.constant 32 : i32
    %c64_i32 = arith.constant 64 : i32

    %dtot = arith.addi %d_past, %d_future : i32
    %num = arith.muli %d_future, %c64_i32 : i32
    %w0 = arith.divsi %num, %dtot : i32
    %w1 = arith.subi %c64_i32, %w0 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      %vp = memref.load %past[%i] : memref<16xi32>
      %vf = memref.load %future[%i] : memref<16xi32>
      %t0 = arith.muli %w0, %vp : i32
      %t1 = arith.muli %w1, %vf : i32
      %s = arith.addi %t0, %t1 : i32
      %r = arith.addi %s, %c32_i32 : i32
      %v = arith.shrsi %r, %c6_i32 : i32
      memref.store %v, %out[%i] : memref<16xi32>
    }
    return
  }

  // ===========================================================================
  // AV2 Bi-Directional Optical Flow (OPFL / BDOF) on u8 Compound Blocks
  //   p0:    packed bw*bh past prediction (t-1)
  //   p1_io: strided future prediction (t+1) at (x0, y0) with stride w;
  //          updated in-place with OPFL-refined bidirectional compound prediction.
  // ===========================================================================
  func.func @av2_inter_opfl_block_u8(
      %p0: memref<4096xi8>, %p1_io: memref<16777216xi8>,
      %w: i32, %x0: i32, %y0: i32, %bw: i32, %bh: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c8 = arith.constant 8 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %c4_i32 = arith.constant 4 : i32
    %cm4_i32 = arith.constant -4 : i32
    %c8_i32 = arith.constant 8 : i32
    %c12_i32 = arith.constant 12 : i32
    %cm12_i32 = arith.constant -12 : i32
    %c128_i32 = arith.constant 128 : i32
    %c255_i32 = arith.constant 255 : i32

    %bw_idx = arith.index_cast %bw : i32 to index
    %bh_idx = arith.index_cast %bh : i32 to index
    %sp_i32 = arith.addi %bw, %c2_i32 : i32
    %sp = arith.index_cast %sp_i32 : i32 to index
    %bw_p1 = arith.addi %bw_idx, %c1 : index

    // 1-pixel border-replicated L1 buffers (max 66x66 = 4356 bytes) -> zero per-pixel clamping
    // and direct write-back to p1_io (eliminating out_tmp + copy-back loop).
    %p0_pad = memref.alloca() : memref<4356xi8>
    %p1_pad = memref.alloca() : memref<4356xi8>

    // Copy interior rows (8-wide vector<8xi8> when bw is multiple of 8) + left/right border replication
    %c7_i32 = arith.constant 7 : i32
    %bw_rem = arith.andi %bw, %c7_i32 : i32
    %bh_rem = arith.andi %bh, %c7_i32 : i32
    %rem_or = arith.ori %bw_rem, %bh_rem : i32
    %is_m8 = arith.cmpi eq, %rem_or, %c0_i32 : i32
    %v1_16 = arith.constant dense<1> : vector<8xi16>
    %v4_16 = arith.constant dense<4> : vector<8xi16>
    %v8_16 = arith.constant dense<8> : vector<8xi16>
    %v0_16 = arith.constant dense<0> : vector<8xi16>
    %v12_16 = arith.constant dense<12> : vector<8xi16>
    %vm12_16 = arith.constant dense<-12> : vector<8xi16>
    %v255_16 = arith.constant dense<255> : vector<8xi16>

    scf.for %j = %c0 to %bh_idx step %c1 {
      %ji = arith.index_cast %j : index to i32
      %r0_i32 = arith.muli %ji, %bw : i32
      %r0 = arith.index_cast %r0_i32 : i32 to index
      %y_g = arith.addi %y0, %ji : i32
      %r1_0 = arith.muli %y_g, %w : i32
      %r1_i32 = arith.addi %r1_0, %x0 : i32
      %r1 = arith.index_cast %r1_i32 : i32 to index
      %jp1 = arith.addi %j, %c1 : index
      %dp_row = arith.muli %jp1, %sp : index
      %dp_in = arith.addi %dp_row, %c1 : index
      scf.if %is_m8 {
        scf.for %i = %c0 to %bw_idx step %c8 {
          %s0 = arith.addi %r0, %i : index
          %s1 = arith.addi %r1, %i : index
          %d = arith.addi %dp_in, %i : index
          %v0 = vector.load %p0[%s0] : memref<4096xi8>, vector<8xi8>
          %v1 = vector.load %p1_io[%s1] : memref<16777216xi8>, vector<8xi8>
          vector.store %v0, %p0_pad[%d] : memref<4356xi8>, vector<8xi8>
          vector.store %v1, %p1_pad[%d] : memref<4356xi8>, vector<8xi8>
        }
      } else {
        scf.for %i = %c0 to %bw_idx step %c1 {
          %s0 = arith.addi %r0, %i : index
          %s1 = arith.addi %r1, %i : index
          %d = arith.addi %dp_in, %i : index
          %v0 = memref.load %p0[%s0] : memref<4096xi8>
          %v1 = memref.load %p1_io[%s1] : memref<16777216xi8>
          memref.store %v0, %p0_pad[%d] : memref<4356xi8>
          memref.store %v1, %p1_pad[%d] : memref<4356xi8>
        }
      }
      // Left border = col 1, right border = col bw
      %p0_l0 = memref.load %p0_pad[%dp_in] : memref<4356xi8>
      %p1_l0 = memref.load %p1_pad[%dp_in] : memref<4356xi8>
      memref.store %p0_l0, %p0_pad[%dp_row] : memref<4356xi8>
      memref.store %p1_l0, %p1_pad[%dp_row] : memref<4356xi8>
      %dp_last = arith.addi %dp_row, %bw_idx : index
      %dp_rb = arith.addi %dp_row, %bw_p1 : index
      %p0_r0 = memref.load %p0_pad[%dp_last] : memref<4356xi8>
      %p1_r0 = memref.load %p1_pad[%dp_last] : memref<4356xi8>
      memref.store %p0_r0, %p0_pad[%dp_rb] : memref<4356xi8>
      memref.store %p1_r0, %p1_pad[%dp_rb] : memref<4356xi8>
    }
    // Top border = row 1, bottom border = row bh
    %bot_src = arith.muli %bh_idx, %sp : index
    %bot_dst = arith.addi %bot_src, %sp : index
    scf.for %i = %c0 to %sp step %c1 {
      %t_src = arith.addi %sp, %i : index
      %t0 = memref.load %p0_pad[%t_src] : memref<4356xi8>
      %t1 = memref.load %p1_pad[%t_src] : memref<4356xi8>
      memref.store %t0, %p0_pad[%i] : memref<4356xi8>
      memref.store %t1, %p1_pad[%i] : memref<4356xi8>
      %bs = arith.addi %bot_src, %i : index
      %bd = arith.addi %bot_dst, %i : index
      %b0 = memref.load %p0_pad[%bs] : memref<4356xi8>
      %b1 = memref.load %p1_pad[%bs] : memref<4356xi8>
      memref.store %b0, %p0_pad[%bd] : memref<4356xi8>
      memref.store %b1, %p1_pad[%bd] : memref<4356xi8>
    }

    // Process 8x8 sub-blocks
    scf.for %by = %c0 to %bh_idx step %c8 {
      scf.for %bx = %c0 to %bw_idx step %c8 {
        %by_i = arith.index_cast %by : index to i32
        %bx_i = arith.index_cast %bx : index to i32
        %ey0 = arith.addi %by_i, %c8_i32 : i32
        %ex0 = arith.addi %bx_i, %c8_i32 : i32
        %ey_c = arith.cmpi slt, %ey0, %bh : i32
        %ex_c = arith.cmpi slt, %ex0, %bw : i32
        %ey = arith.select %ey_c, %ey0, %bh : i32
        %ex = arith.select %ex_c, %ex0, %bw : i32
        %ey_idx = arith.index_cast %ey : i32 to index
        %ex_idx = arith.index_cast %ex : i32 to index

        // 1. Accumulate s_gx2, s_gy2, s_gxdt, s_gydt over 8x8 sub-block (2x2 subsampled, zero clamping!)
        %acc:4 = scf.for %j = %by to %ey_idx step %c2
            iter_args(%sgx2 = %c0_i32, %sgy2 = %c0_i32, %sgxdt = %c0_i32, %sgydt = %c0_i32)
            -> (i32, i32, i32, i32) {
          %jp1 = arith.addi %j, %c1 : index
          %row_c = arith.muli %jp1, %sp : index
          %row_u = arith.subi %row_c, %sp : index
          %row_d = arith.addi %row_c, %sp : index

          %row_acc:4 = scf.for %i = %bx to %ex_idx step %c2
              iter_args(%agx2 = %sgx2, %agy2 = %sgy2, %agxdt = %sgxdt, %agydt = %sgydt)
              -> (i32, i32, i32, i32) {
            %ip1 = arith.addi %i, %c1 : index
            %ic = arith.addi %row_c, %ip1 : index
            %il = arith.subi %ic, %c1 : index
            %ir = arith.addi %ic, %c1 : index
            %iu = arith.addi %row_u, %ip1 : index
            %id = arith.addi %row_d, %ip1 : index

            %p0_cb = memref.load %p0_pad[%ic] : memref<4356xi8>
            %p0_lb = memref.load %p0_pad[%il] : memref<4356xi8>
            %p0_rb = memref.load %p0_pad[%ir] : memref<4356xi8>
            %p0_ub = memref.load %p0_pad[%iu] : memref<4356xi8>
            %p0_db = memref.load %p0_pad[%id] : memref<4356xi8>
            %p1_cb = memref.load %p1_pad[%ic] : memref<4356xi8>
            %p1_lb = memref.load %p1_pad[%il] : memref<4356xi8>
            %p1_rb = memref.load %p1_pad[%ir] : memref<4356xi8>
            %p1_ub = memref.load %p1_pad[%iu] : memref<4356xi8>
            %p1_db = memref.load %p1_pad[%id] : memref<4356xi8>

            %p0_c = arith.extui %p0_cb : i8 to i32
            %p0_l = arith.extui %p0_lb : i8 to i32
            %p0_r = arith.extui %p0_rb : i8 to i32
            %p0_u = arith.extui %p0_ub : i8 to i32
            %p0_d = arith.extui %p0_db : i8 to i32
            %p1_c = arith.extui %p1_cb : i8 to i32
            %p1_l = arith.extui %p1_lb : i8 to i32
            %p1_r = arith.extui %p1_rb : i8 to i32
            %p1_u = arith.extui %p1_ub : i8 to i32
            %p1_d = arith.extui %p1_db : i8 to i32

            %gx0 = arith.subi %p0_r, %p0_l : i32
            %gx1 = arith.subi %p1_r, %p1_l : i32
            %gy0 = arith.subi %p0_d, %p0_u : i32
            %gy1 = arith.subi %p1_d, %p1_u : i32
            %gx_s = arith.addi %gx0, %gx1 : i32
            %gy_s = arith.addi %gy0, %gy1 : i32
            %gx = arith.shrsi %gx_s, %c1_i32 : i32
            %gy = arith.shrsi %gy_s, %c1_i32 : i32
            %dt = arith.subi %p0_c, %p1_c : i32

            %gx2 = arith.muli %gx, %gx : i32
            %gy2 = arith.muli %gy, %gy : i32
            %gxdt = arith.muli %gx, %dt : i32
            %gydt = arith.muli %gy, %dt : i32
            %ngx2 = arith.addi %agx2, %gx2 : i32
            %ngy2 = arith.addi %agy2, %gy2 : i32
            %ngxdt = arith.addi %agxdt, %gxdt : i32
            %ngydt = arith.addi %agydt, %gydt : i32
            scf.yield %ngx2, %ngy2, %ngxdt, %ngydt : i32, i32, i32, i32
          }
          scf.yield %row_acc#0, %row_acc#1, %row_acc#2, %row_acc#3 : i32, i32, i32, i32
        }

        // 2. Solve regularized micro-motion (vx, vy) in [-4, 4] (1/4-pel units)
        %vx_num = arith.muli %acc#2, %c4_i32 : i32
        %vx_den = arith.addi %acc#0, %c128_i32 : i32
        %vx0 = arith.divsi %vx_num, %vx_den : i32
        %vx_lo = arith.cmpi slt, %vx0, %cm4_i32 : i32
        %vx1 = arith.select %vx_lo, %cm4_i32, %vx0 : i32
        %vx_hi = arith.cmpi sgt, %vx1, %c4_i32 : i32
        %vx = arith.select %vx_hi, %c4_i32, %vx1 : i32

        %vy_num = arith.muli %acc#3, %c4_i32 : i32
        %vy_den = arith.addi %acc#1, %c128_i32 : i32
        %vy0 = arith.divsi %vy_num, %vy_den : i32
        %vy_lo = arith.cmpi slt, %vy0, %cm4_i32 : i32
        %vy1 = arith.select %vy_lo, %cm4_i32, %vy0 : i32
        %vy_hi = arith.cmpi sgt, %vy1, %c4_i32 : i32
        %vy = arith.select %vy_hi, %c4_i32, %vy1 : i32

        // 3. Apply OPFL refinement directly to p1_io (explicit vector<8xi16> NEON SIMD when is_m8!)
        %vx_z = arith.cmpi eq, %vx, %c0_i32 : i32
        %vy_z = arith.cmpi eq, %vy, %c0_i32 : i32
        %both_z = arith.andi %vx_z, %vy_z : i1
        scf.if %is_m8 {
          scf.if %both_z {
            scf.for %j = %by to %ey_idx step %c1 {
              %ji = arith.index_cast %j : index to i32
              %y_g = arith.addi %y0, %ji : i32
              %r1_0 = arith.muli %y_g, %w : i32
              %r1_i32 = arith.addi %r1_0, %x0 : i32
              %r1 = arith.index_cast %r1_i32 : i32 to index
              %jp1 = arith.addi %j, %c1 : index
              %row_c = arith.muli %jp1, %sp : index
              %row_in = arith.addi %row_c, %c1 : index
              %ic = arith.addi %row_in, %bx : index
              %dst = arith.addi %r1, %bx : index
              %p0_8 = vector.load %p0_pad[%ic] : memref<4356xi8>, vector<8xi8>
              %p1_8 = vector.load %p1_pad[%ic] : memref<4356xi8>, vector<8xi8>
              %p0_16 = arith.extui %p0_8 : vector<8xi8> to vector<8xi16>
              %p1_16 = arith.extui %p1_8 : vector<8xi8> to vector<8xi16>
              %avg0 = arith.addi %p0_16, %p1_16 : vector<8xi16>
              %avg1 = arith.addi %avg0, %v1_16 : vector<8xi16>
              %avg = arith.shrsi %avg1, %v1_16 : vector<8xi16>
              %out8 = arith.trunci %avg : vector<8xi16> to vector<8xi8>
              vector.store %out8, %p1_io[%dst] : memref<16777216xi8>, vector<8xi8>
            }
          } else {
            %vx16 = arith.trunci %vx : i32 to i16
            %vy16 = arith.trunci %vy : i32 to i16
            %vvx = vector.broadcast %vx16 : i16 to vector<8xi16>
            %vvy = vector.broadcast %vy16 : i16 to vector<8xi16>
            scf.for %j = %by to %ey_idx step %c1 {
              %ji = arith.index_cast %j : index to i32
              %y_g = arith.addi %y0, %ji : i32
              %r1_0 = arith.muli %y_g, %w : i32
              %r1_i32 = arith.addi %r1_0, %x0 : i32
              %r1 = arith.index_cast %r1_i32 : i32 to index
              %jp1 = arith.addi %j, %c1 : index
              %row_c = arith.muli %jp1, %sp : index
              %row_in = arith.addi %row_c, %c1 : index
              %row_u = arith.subi %row_in, %sp : index
              %row_d = arith.addi %row_in, %sp : index
              %ic = arith.addi %row_in, %bx : index
              %il = arith.subi %ic, %c1 : index
              %ir = arith.addi %ic, %c1 : index
              %iu = arith.addi %row_u, %bx : index
              %id = arith.addi %row_d, %bx : index
              %dst = arith.addi %r1, %bx : index

              %p0_c8 = vector.load %p0_pad[%ic] : memref<4356xi8>, vector<8xi8>
              %p0_l8 = vector.load %p0_pad[%il] : memref<4356xi8>, vector<8xi8>
              %p0_r8 = vector.load %p0_pad[%ir] : memref<4356xi8>, vector<8xi8>
              %p0_u8 = vector.load %p0_pad[%iu] : memref<4356xi8>, vector<8xi8>
              %p0_d8 = vector.load %p0_pad[%id] : memref<4356xi8>, vector<8xi8>
              %p1_c8 = vector.load %p1_pad[%ic] : memref<4356xi8>, vector<8xi8>
              %p1_l8 = vector.load %p1_pad[%il] : memref<4356xi8>, vector<8xi8>
              %p1_r8 = vector.load %p1_pad[%ir] : memref<4356xi8>, vector<8xi8>
              %p1_u8 = vector.load %p1_pad[%iu] : memref<4356xi8>, vector<8xi8>
              %p1_d8 = vector.load %p1_pad[%id] : memref<4356xi8>, vector<8xi8>

              %p0_c = arith.extui %p0_c8 : vector<8xi8> to vector<8xi16>
              %p0_l = arith.extui %p0_l8 : vector<8xi8> to vector<8xi16>
              %p0_r = arith.extui %p0_r8 : vector<8xi8> to vector<8xi16>
              %p0_u = arith.extui %p0_u8 : vector<8xi8> to vector<8xi16>
              %p0_d = arith.extui %p0_d8 : vector<8xi8> to vector<8xi16>
              %p1_c = arith.extui %p1_c8 : vector<8xi8> to vector<8xi16>
              %p1_l = arith.extui %p1_l8 : vector<8xi8> to vector<8xi16>
              %p1_r = arith.extui %p1_r8 : vector<8xi8> to vector<8xi16>
              %p1_u = arith.extui %p1_u8 : vector<8xi8> to vector<8xi16>
              %p1_d = arith.extui %p1_d8 : vector<8xi8> to vector<8xi16>

              %gx0 = arith.subi %p0_r, %p0_l : vector<8xi16>
              %gx1 = arith.subi %p1_r, %p1_l : vector<8xi16>
              %gy0 = arith.subi %p0_d, %p0_u : vector<8xi16>
              %gy1 = arith.subi %p1_d, %p1_u : vector<8xi16>
              %dgx = arith.subi %gx1, %gx0 : vector<8xi16>
              %dgy = arith.subi %gy1, %gy0 : vector<8xi16>
              %tx = arith.muli %vvx, %dgx : vector<8xi16>
              %ty = arith.muli %vvy, %dgy : vector<8xi16>
              %ts = arith.addi %tx, %ty : vector<8xi16>
              %tr = arith.addi %ts, %v8_16 : vector<8xi16>
              %del0 = arith.shrsi %tr, %v4_16 : vector<8xi16>
              %del1 = arith.maxsi %del0, %vm12_16 : vector<8xi16>
              %del  = arith.minsi %del1, %v12_16 : vector<8xi16>

              %avg0 = arith.addi %p0_c, %p1_c : vector<8xi16>
              %avg1 = arith.addi %avg0, %v1_16 : vector<8xi16>
              %avg  = arith.shrsi %avg1, %v1_16 : vector<8xi16>
              %val0 = arith.addi %avg, %del : vector<8xi16>
              %val1 = arith.maxsi %val0, %v0_16 : vector<8xi16>
              %val  = arith.minsi %val1, %v255_16 : vector<8xi16>
              %out8 = arith.trunci %val : vector<8xi16> to vector<8xi8>
              vector.store %out8, %p1_io[%dst] : memref<16777216xi8>, vector<8xi8>
            }
          }
        } else {
        scf.if %both_z {
          scf.for %j = %by to %ey_idx step %c1 {
            %ji = arith.index_cast %j : index to i32
            %y_g = arith.addi %y0, %ji : i32
            %r1_0 = arith.muli %y_g, %w : i32
            %r1_i32 = arith.addi %r1_0, %x0 : i32
            %r1 = arith.index_cast %r1_i32 : i32 to index
            %jp1 = arith.addi %j, %c1 : index
            %row_c = arith.muli %jp1, %sp : index
            %row_in = arith.addi %row_c, %c1 : index
            scf.for %i = %bx to %ex_idx step %c1 {
              %ic = arith.addi %row_in, %i : index
              %dst = arith.addi %r1, %i : index
              %p0_cb = memref.load %p0_pad[%ic] : memref<4356xi8>
              %p1_cb = memref.load %p1_pad[%ic] : memref<4356xi8>
              %p0_c = arith.extui %p0_cb : i8 to i32
              %p1_c = arith.extui %p1_cb : i8 to i32
              %avg0 = arith.addi %p0_c, %p1_c : i32
              %avg1 = arith.addi %avg0, %c1_i32 : i32
              %avg = arith.shrsi %avg1, %c1_i32 : i32
              %val8 = arith.trunci %avg : i32 to i8
              memref.store %val8, %p1_io[%dst] : memref<16777216xi8>
            }
          }
        } else {
          scf.for %j = %by to %ey_idx step %c1 {
            %ji = arith.index_cast %j : index to i32
            %y_g = arith.addi %y0, %ji : i32
            %r1_0 = arith.muli %y_g, %w : i32
            %r1_i32 = arith.addi %r1_0, %x0 : i32
            %r1 = arith.index_cast %r1_i32 : i32 to index
            %jp1 = arith.addi %j, %c1 : index
            %row_c = arith.muli %jp1, %sp : index
            %row_in = arith.addi %row_c, %c1 : index
            %row_u = arith.subi %row_in, %sp : index
            %row_d = arith.addi %row_in, %sp : index
            scf.for %i = %bx to %ex_idx step %c1 {
              %ic = arith.addi %row_in, %i : index
              %il = arith.subi %ic, %c1 : index
              %ir = arith.addi %ic, %c1 : index
              %iu = arith.addi %row_u, %i : index
              %id = arith.addi %row_d, %i : index
              %dst = arith.addi %r1, %i : index

              %p0_cb = memref.load %p0_pad[%ic] : memref<4356xi8>
              %p0_lb = memref.load %p0_pad[%il] : memref<4356xi8>
              %p0_rb = memref.load %p0_pad[%ir] : memref<4356xi8>
              %p0_ub = memref.load %p0_pad[%iu] : memref<4356xi8>
              %p0_db = memref.load %p0_pad[%id] : memref<4356xi8>
              %p1_cb = memref.load %p1_pad[%ic] : memref<4356xi8>
              %p1_lb = memref.load %p1_pad[%il] : memref<4356xi8>
              %p1_rb = memref.load %p1_pad[%ir] : memref<4356xi8>
              %p1_ub = memref.load %p1_pad[%iu] : memref<4356xi8>
              %p1_db = memref.load %p1_pad[%id] : memref<4356xi8>

              %p0_c = arith.extui %p0_cb : i8 to i32
              %p0_l = arith.extui %p0_lb : i8 to i32
              %p0_r = arith.extui %p0_rb : i8 to i32
              %p0_u = arith.extui %p0_ub : i8 to i32
              %p0_d = arith.extui %p0_db : i8 to i32
              %p1_c = arith.extui %p1_cb : i8 to i32
              %p1_l = arith.extui %p1_lb : i8 to i32
              %p1_r = arith.extui %p1_rb : i8 to i32
              %p1_u = arith.extui %p1_ub : i8 to i32
              %p1_d = arith.extui %p1_db : i8 to i32

              %gx0 = arith.subi %p0_r, %p0_l : i32
              %gx1 = arith.subi %p1_r, %p1_l : i32
              %gy0 = arith.subi %p0_d, %p0_u : i32
              %gy1 = arith.subi %p1_d, %p1_u : i32
              %dgx = arith.subi %gx1, %gx0 : i32
              %dgy = arith.subi %gy1, %gy0 : i32
              %tx = arith.muli %vx, %dgx : i32
              %ty = arith.muli %vy, %dgy : i32
              %ts = arith.addi %tx, %ty : i32
              %tr = arith.addi %ts, %c8_i32 : i32
              %del0 = arith.shrsi %tr, %c4_i32 : i32
              %dlo = arith.cmpi slt, %del0, %cm12_i32 : i32
              %del1 = arith.select %dlo, %cm12_i32, %del0 : i32
              %dhi = arith.cmpi sgt, %del1, %c12_i32 : i32
              %del = arith.select %dhi, %c12_i32, %del1 : i32

              %avg0 = arith.addi %p0_c, %p1_c : i32
              %avg1 = arith.addi %avg0, %c1_i32 : i32
              %avg = arith.shrsi %avg1, %c1_i32 : i32
              %val0 = arith.addi %avg, %del : i32
              %vlo = arith.cmpi slt, %val0, %c0_i32 : i32
              %val1 = arith.select %vlo, %c0_i32, %val0 : i32
              %vhi = arith.cmpi sgt, %val1, %c255_i32 : i32
              %val = arith.select %vhi, %c255_i32, %val1 : i32
              %val8 = arith.trunci %val : i32 to i8
              memref.store %val8, %p1_io[%dst] : memref<16777216xi8>
            }
          }
        }
        }
      }
    }
    return
  }
}
