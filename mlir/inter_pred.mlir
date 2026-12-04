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
}
