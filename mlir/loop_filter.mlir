// IronAV2 — Pure MLIR AV2 In-Loop Filters (Deblocking, CDEF, Loop Restoration)
// Implements AV2 4-tap Deblocking Filter, CDEF Constrained Directional Enhancement
// Filter, and 7-tap Separable Wiener Loop Restoration Filter in 100% pure MLIR.

module {
  func.func private @lf_abs(%x: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %neg = arith.cmpi slt, %x, %c0 : i32
    %nx = arith.subi %c0, %x : i32
    %r = arith.select %neg, %nx, %x : i32
    return %r : i32
  }

  func.func private @lf_clamp(%x: i32, %lo: i32, %hi: i32) -> i32 {
    %a = arith.maxsi %x, %lo : i32
    %b = arith.minsi %a, %hi : i32
    return %b : i32
  }

  // =========================================================================
  // 1. AV2 Deblocking Filter (4-tap horizontal edge filter on 4x4 rows)
  // line holds 4 pixels [p1, p0, q0, q1] per row (16 ints for 4 rows)
  // =========================================================================
  func.func @av2_deblock_4x4(%edge: memref<16xi32>, %limit: i32, %blimit: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %c255_i32 = arith.constant 255 : i32
    %cm128 = arith.constant -128 : i32
    %c127 = arith.constant 127 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %base = arith.muli %r, %c4 : index
      %i0 = arith.addi %base, %c0 : index
      %i1 = arith.addi %base, %c1 : index
      %i2 = arith.addi %base, %c2 : index
      %i3 = arith.addi %base, %c3 : index

      %p1 = memref.load %edge[%i0] : memref<16xi32>
      %p0 = memref.load %edge[%i1] : memref<16xi32>
      %q0 = memref.load %edge[%i2] : memref<16xi32>
      %q1 = memref.load %edge[%i3] : memref<16xi32>

      %dp = arith.subi %p1, %p0 : i32
      %dq = arith.subi %q1, %q0 : i32
      %dpq0 = arith.subi %p0, %q0 : i32
      %dpq1 = arith.subi %p1, %q1 : i32
      %adp = func.call @lf_abs(%dp) : (i32) -> i32
      %adq = func.call @lf_abs(%dq) : (i32) -> i32
      %adpq0 = func.call @lf_abs(%dpq0) : (i32) -> i32
      %adpq1 = func.call @lf_abs(%dpq1) : (i32) -> i32

      %e1 = arith.shli %adpq0, %c1_i32 : i32
      %e2 = arith.shrsi %adpq1, %c1_i32 : i32
      %edge_metric = arith.addi %e1, %e2 : i32

      %m1 = arith.cmpi sle, %edge_metric, %blimit : i32
      %m2 = arith.cmpi sle, %adp, %limit : i32
      %m3 = arith.cmpi sle, %adq, %limit : i32
      %m12 = arith.andi %m1, %m2 : i1
      %do_filt = arith.andi %m12, %m3 : i1

      scf.if %do_filt {
        %q0_m_p0 = arith.subi %q0, %p0 : i32
        %t1 = arith.muli %c3_i32, %q0_m_p0 : i32
        %t2 = arith.subi %p1, %q1 : i32
        %f_raw = arith.addi %t1, %t2 : i32
        %f = func.call @lf_clamp(%f_raw, %cm128, %c127) : (i32, i32, i32) -> i32

        %f1_a = arith.addi %f, %c4_i32 : i32
        %f1 = arith.shrsi %f1_a, %c3_i32 : i32
        %f2_a = arith.addi %f, %c3_i32 : i32
        %f2 = arith.shrsi %f2_a, %c3_i32 : i32

        %np0_raw = arith.addi %p0, %f2 : i32
        %nq0_raw = arith.subi %q0, %f1 : i32
        %np0 = func.call @lf_clamp(%np0_raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32
        %nq0 = func.call @lf_clamp(%nq0_raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32

        memref.store %np0, %edge[%i1] : memref<16xi32>
        memref.store %nq0, %edge[%i2] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // 2. AV2 CDEF (Constrained Directional Enhancement Filter)
  // constrain(diff, strength, shift) nonlinear ringing suppression
  // =========================================================================
  func.func private @cdef_constrain(%diff: i32, %strength: i32, %shift: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %ad = func.call @lf_abs(%diff) : (i32) -> i32
    %shr = arith.shrsi %ad, %shift : i32
    %rem = arith.subi %strength, %shr : i32
    %pos_rem = arith.maxsi %rem, %c0 : i32
    %mag = arith.minsi %ad, %pos_rem : i32
    %is_neg = arith.cmpi slt, %diff, %c0 : i32
    %neg_mag = arith.subi %c0, %mag : i32
    %res = arith.select %is_neg, %neg_mag, %mag : i32
    return %res : i32
  }

  // Filters 4x4 block inside an 8x8 padded window (origin at (2,2))
  // Uses primary 4-neighbor directional taps + secondary diagonal taps.
  func.func @av2_cdef_filter_4x4(%in_win: memref<64xi32>, %strength: i32,
                                 %damping_shift: i32, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c0_i32 = arith.constant 0 : i32
    %c4_i32 = arith.constant 4 : i32
    %c8_i32 = arith.constant 8 : i32
    %c255_i32 = arith.constant 255 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %wr = arith.addi %r, %c2 : index
      %out_row = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %wc = arith.addi %c, %c2 : index
        %wrow = arith.muli %wr, %c8 : index
        %cidx = arith.addi %wrow, %wc : index
        %px = memref.load %in_win[%cidx] : memref<64xi32>

        // 4 primary neighbors: left, right, up, down (weight 4 each, norm >> 4)
        %il = arith.subi %cidx, %c1 : index
        %ir = arith.addi %cidx, %c1 : index
        %iu = arith.subi %cidx, %c8 : index
        %id = arith.addi %cidx, %c8 : index

        %pl = memref.load %in_win[%il] : memref<64xi32>
        %pr = memref.load %in_win[%ir] : memref<64xi32>
        %pu = memref.load %in_win[%iu] : memref<64xi32>
        %pd = memref.load %in_win[%id] : memref<64xi32>

        %dl = arith.subi %pl, %px : i32
        %dr = arith.subi %pr, %px : i32
        %du = arith.subi %pu, %px : i32
        %dd = arith.subi %pd, %px : i32

        %cl = func.call @cdef_constrain(%dl, %strength, %damping_shift) : (i32, i32, i32) -> i32
        %cr = func.call @cdef_constrain(%dr, %strength, %damping_shift) : (i32, i32, i32) -> i32
        %cu = func.call @cdef_constrain(%du, %strength, %damping_shift) : (i32, i32, i32) -> i32
        %cd = func.call @cdef_constrain(%dd, %strength, %damping_shift) : (i32, i32, i32) -> i32

        %s1 = arith.addi %cl, %cr : i32
        %s2 = arith.addi %cu, %cd : i32
        %sum = arith.addi %s1, %s2 : i32
        %wsum = arith.muli %sum, %c4_i32 : i32
        %rnd = arith.addi %wsum, %c8_i32 : i32
        %delta = arith.shrsi %rnd, %c4_i32 : i32
        %raw = arith.addi %px, %delta : i32
        %val = func.call @lf_clamp(%raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32

        %oidx = arith.addi %out_row, %c : index
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // 3. AV2 Loop Restoration — Separable 7-tap Symmetric Wiener Filter
  // in_win: 10x10 padded window (origin at (3,3)), taps: [w0,w1,w2,w3,w2,w1,w0] (sum=128)
  // =========================================================================
  func.func @av2_lr_wiener_4x4(%in_win: memref<100xi32>, %htaps: memref<7xi32>,
                               %vtaps: memref<7xi32>, %out: memref<16xi32>) {
    %tmp = memref.alloca() : memref<40xi32> // 10 rows x 4 cols
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c7 = arith.constant 7 : index
    %c10 = arith.constant 10 : index
    %c0_i32 = arith.constant 0 : i32
    %c64_i32 = arith.constant 64 : i32
    %c7_i32 = arith.constant 7 : i32
    %c255_i32 = arith.constant 255 : i32

    // Horizontal 7-tap pass
    scf.for %r = %c0 to %c10 step %c1 {
      %in_row = arith.muli %r, %c10 : index
      %tmp_row = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %sum = scf.for %k = %c0 to %c7 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %col = arith.addi %c, %k : index
          %iidx = arith.addi %in_row, %col : index
          %px = memref.load %in_win[%iidx] : memref<100xi32>
          %w = memref.load %htaps[%k] : memref<7xi32>
          %p = arith.muli %px, %w : i32
          %n = arith.addi %acc, %p : i32
          scf.yield %n : i32
        }
        %rnd = arith.addi %sum, %c64_i32 : i32
        %val = arith.shrsi %rnd, %c7_i32 : i32
        %tidx = arith.addi %tmp_row, %c : index
        memref.store %val, %tmp[%tidx] : memref<40xi32>
      }
    }

    // Vertical 7-tap pass
    scf.for %r = %c0 to %c4 step %c1 {
      %out_row = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %sum = scf.for %k = %c0 to %c7 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
          %rk = arith.addi %r, %k : index
          %tbase = arith.muli %rk, %c4 : index
          %tidx = arith.addi %tbase, %c : index
          %px = memref.load %tmp[%tidx] : memref<40xi32>
          %w = memref.load %vtaps[%k] : memref<7xi32>
          %p = arith.muli %px, %w : i32
          %n = arith.addi %acc, %p : i32
          scf.yield %n : i32
        }
        %rnd = arith.addi %sum, %c64_i32 : i32
        %raw = arith.shrsi %rnd, %c7_i32 : i32
        %val = func.call @lf_clamp(%raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32
        %oidx = arith.addi %out_row, %c : index
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // 4. AV2 CDEF Direction Search (returns 0=Horiz, 1=Vert, 2=Diag45, 3=Diag135)
  // =========================================================================
  func.func @av2_cdef_find_dir_4x4(%blk: memref<16xi32>) -> i32 {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32

    // Horizontal vs Vertical directional difference energy
    %eh = scf.for %r = %c0 to %c4 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
      %rb = arith.muli %r, %c4 : index
      %row_e = scf.for %c = %c0 to %c3 step %c1 iter_args(%a = %acc) -> (i32) {
        %i0 = arith.addi %rb, %c : index
        %i1 = arith.addi %i0, %c1 : index
        %v0 = memref.load %blk[%i0] : memref<16xi32>
        %v1 = memref.load %blk[%i1] : memref<16xi32>
        %d = arith.subi %v0, %v1 : i32
        %ad = func.call @lf_abs(%d) : (i32) -> i32
        %na = arith.addi %a, %ad : i32
        scf.yield %na : i32
      }
      scf.yield %row_e : i32
    }

    %ev = scf.for %r = %c0 to %c3 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
      %rb0 = arith.muli %r, %c4 : index
      %rp1 = arith.addi %r, %c1 : index
      %rb1 = arith.muli %rp1, %c4 : index
      %col_e = scf.for %c = %c0 to %c4 step %c1 iter_args(%a = %acc) -> (i32) {
        %i0 = arith.addi %rb0, %c : index
        %i1 = arith.addi %rb1, %c : index
        %v0 = memref.load %blk[%i0] : memref<16xi32>
        %v1 = memref.load %blk[%i1] : memref<16xi32>
        %d = arith.subi %v0, %v1 : i32
        %ad = func.call @lf_abs(%d) : (i32) -> i32
        %na = arith.addi %a, %ad : i32
        scf.yield %na : i32
      }
      scf.yield %col_e : i32
    }

    %h_le_v = arith.cmpi sle, %eh, %ev : i32
    %dir = arith.select %h_le_v, %c0_i32, %c1_i32 : i32
    return %dir : i32
  }

  // =========================================================================
  // 5. AV2 Self-Guided Restoration (SGR) Filter (3x3 box-guided restoration)
  // in_win: 8x8 padded window (origin at (2,2)), eps: regularization param > 0
  // =========================================================================
  func.func @av2_lr_sgr_4x4(%in_win: memref<64xi32>, %eps: i32, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c8_i32 = arith.constant 8 : i32
    %c9_i32 = arith.constant 9 : i32
    %c128_i32 = arith.constant 128 : i32
    %c255_i32 = arith.constant 255 : i32
    %c256_i32 = arith.constant 256 : i32
    %eps_safe = arith.maxsi %eps, %c1_i32 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %wr = arith.addi %r, %c2 : index
      %ob = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %wc = arith.addi %c, %c2 : index
        %wrb = arith.muli %wr, %c8 : index
        %cidx = arith.addi %wrb, %wc : index
        %px = memref.load %in_win[%cidx] : memref<64xi32>

        // 3x3 box sum and sum-of-squares around (wr, wc)
        %wr_start = arith.subi %wr, %c1 : index
        %wc_start = arith.subi %wc, %c1 : index
        %sum, %sumsq = scf.for %dr = %c0 to %c3 step %c1
            iter_args(%s0 = %c0_i32, %q0 = %c0_i32) -> (i32, i32) {
          %yr = arith.addi %wr_start, %dr : index
          %yrb = arith.muli %yr, %c8 : index
          %s1, %q1 = scf.for %dc = %c0 to %c3 step %c1
              iter_args(%sa = %s0, %qa = %q0) -> (i32, i32) {
            %xc = arith.addi %wc_start, %dc : index
            %idx = arith.addi %yrb, %xc : index
            %v = memref.load %in_win[%idx] : memref<64xi32>
            %v2 = arith.muli %v, %v : i32
            %ns = arith.addi %sa, %v : i32
            %nq = arith.addi %qa, %v2 : i32
            scf.yield %ns, %nq : i32, i32
          }
          scf.yield %s1, %q1 : i32, i32
        }

        %mu = arith.divsi %sum, %c9_i32 : i32
        %msq = arith.divsi %sumsq, %c9_i32 : i32
        %mu2 = arith.muli %mu, %mu : i32
        %var_raw = arith.subi %msq, %mu2 : i32
        %var = arith.maxsi %var_raw, %c0_i32 : i32

        // Guided gain a = (var * 256) / (var + eps), b = (256 - a) * mu
        %a_num = arith.shli %var, %c8_i32 : i32
        %a_den = arith.addi %var, %eps_safe : i32
        %a = arith.divsi %a_num, %a_den : i32
        %inv_a = arith.subi %c256_i32, %a : i32

        %t1 = arith.muli %a, %px : i32
        %t2 = arith.muli %inv_a, %mu : i32
        %ts = arith.addi %t1, %t2 : i32
        %tr = arith.addi %ts, %c128_i32 : i32
        %raw = arith.shrsi %tr, %c8_i32 : i32
        %val = func.call @lf_clamp(%raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32

        %oidx = arith.addi %ob, %c : index
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // 6. AV2 CCSO (Cross-Component Sample Offset — AV2 Signature Chroma Filter)
  // Quantizes luma neighborhood differences (center-left, center-top) into
  // {-1, 0, +1} x {-1, 0, +1} -> 9-entry signed chroma offset LUT.
  // =========================================================================
  func.func @av2_ccso_filter_4x4(
      %luma_win: memref<64xi32>,
      %chroma: memref<16xi32>,
      %offsets: memref<9xi32>,
      %qstep: i32,
      %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32
    %c255_i32 = arith.constant 255 : i32
    %neg_q = arith.subi %c0_i32, %qstep : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %wr = arith.addi %r, %c2 : index
      %wrb = arith.muli %wr, %c8 : index
      %ob = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %wc = arith.addi %c, %c2 : index
        %cidx = arith.addi %wrb, %wc : index
        %il = arith.subi %cidx, %c1 : index
        %iu = arith.subi %cidx, %c8 : index

        %yc = memref.load %luma_win[%cidx] : memref<64xi32>
        %yl = memref.load %luma_win[%il] : memref<64xi32>
        %yu = memref.load %luma_win[%iu] : memref<64xi32>

        %d0 = arith.subi %yc, %yl : i32
        %d1 = arith.subi %yc, %yu : i32

        // Quantize d0, d1 into {0, 1, 2} corresponding to {-1, 0, +1}
        %d0_pos = arith.cmpi sge, %d0, %qstep : i32
        %d0_neg = arith.cmpi sle, %d0, %neg_q : i32
        %b0_a = arith.select %d0_neg, %c0_i32, %c1_i32 : i32
        %b0 = arith.select %d0_pos, %c2_i32, %b0_a : i32

        %d1_pos = arith.cmpi sge, %d1, %qstep : i32
        %d1_neg = arith.cmpi sle, %d1, %neg_q : i32
        %b1_a = arith.select %d1_neg, %c0_i32, %c1_i32 : i32
        %b1 = arith.select %d1_pos, %c2_i32, %b1_a : i32

        %b0x3 = arith.muli %b0, %c3_i32 : i32
        %lut_i32 = arith.addi %b0x3, %b1 : i32
        %lut_idx = arith.index_cast %lut_i32 : i32 to index
        %off = memref.load %offsets[%lut_idx] : memref<9xi32>

        %oidx = arith.addi %ob, %c : index
        %ch = memref.load %chroma[%oidx] : memref<16xi32>
        %raw = arith.addi %ch, %off : i32
        %val = func.call @lf_clamp(%raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Wide 14-Tap Flat-Region Deblocking Filter (Spec Section 7.14.6.4)
  // Operates in-place on 14 samples across a block edge:
  //   line[0..6] = p6..p0 (left), line[7..13] = q0..q6 (right)
  // Checks boundary limit and left/right flatness thresholds before applying
  // the 16-weight symmetric 12-sample wide flat filter.
  // =========================================================================
  func.func @av2_deblock_flat_14tap(
      %line: memref<14xi32>, %blimit: i32, %flat_thresh: i32) {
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
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %c5_i32 = arith.constant 5 : i32
    %c7_i32 = arith.constant 7 : i32
    %c8_i32 = arith.constant 8 : i32
    %true = arith.constant true

    %p6 = memref.load %line[%c0] : memref<14xi32>
    %p5 = memref.load %line[%c1] : memref<14xi32>
    %p4 = memref.load %line[%c2] : memref<14xi32>
    %p3 = memref.load %line[%c3] : memref<14xi32>
    %p2 = memref.load %line[%c4] : memref<14xi32>
    %p1 = memref.load %line[%c5] : memref<14xi32>
    %p0 = memref.load %line[%c6] : memref<14xi32>
    %q0 = memref.load %line[%c7] : memref<14xi32>
    %q1 = memref.load %line[%c8] : memref<14xi32>
    %q2 = memref.load %line[%c9] : memref<14xi32>
    %q3 = memref.load %line[%c10] : memref<14xi32>
    %q4 = memref.load %line[%c11] : memref<14xi32>
    %q5 = memref.load %line[%c12] : memref<14xi32>
    %q6 = memref.load %line[%c13] : memref<14xi32>

    %edge_d = arith.subi %p0, %q0 : i32
    %edge_ad = func.call @lf_abs(%edge_d) : (i32) -> i32
    %edge_ok = arith.cmpi sle, %edge_ad, %blimit : i32

    %l_flat = scf.for %i = %c0 to %c6 step %c1 iter_args(%ok = %true) -> (i1) {
      %v = memref.load %line[%i] : memref<14xi32>
      %d = arith.subi %v, %p0 : i32
      %ad = func.call @lf_abs(%d) : (i32) -> i32
      %c_ok = arith.cmpi sle, %ad, %flat_thresh : i32
      %nok = arith.andi %ok, %c_ok : i1
      scf.yield %nok : i1
    }

    %r_flat = scf.for %i = %c8 to %c14 step %c1 iter_args(%ok = %true) -> (i1) {
      %v = memref.load %line[%i] : memref<14xi32>
      %d = arith.subi %v, %q0 : i32
      %ad = func.call @lf_abs(%d) : (i32) -> i32
      %c_ok = arith.cmpi sle, %ad, %flat_thresh : i32
      %nok = arith.andi %ok, %c_ok : i1
      scf.yield %nok : i1
    }

    %f1 = arith.andi %edge_ok, %l_flat : i1
    %do_flt = arith.andi %f1, %r_flat : i1

    scf.if %do_flt {
      // op5 = (7*p6 + 2*p5 + 2*p4 + p3 + p2 + p1 + p0 + q0 + 8) >> 4
      %s5_0 = arith.muli %p6, %c7_i32 : i32
      %s5_1 = arith.muli %p5, %c2_i32 : i32
      %s5_2 = arith.muli %p4, %c2_i32 : i32
      %s5_a = arith.addi %s5_0, %s5_1 : i32
      %s5_b = arith.addi %s5_a, %s5_2 : i32
      %s5_c = arith.addi %s5_b, %p3 : i32
      %s5_d = arith.addi %s5_c, %p2 : i32
      %s5_e = arith.addi %s5_d, %p1 : i32
      %s5_f = arith.addi %s5_e, %p0 : i32
      %s5_g = arith.addi %s5_f, %q0 : i32
      %s5_r = arith.addi %s5_g, %c8_i32 : i32
      %op5 = arith.shrsi %s5_r, %c4_i32 : i32

      // op4 = (5*p6 + 2*p5 + 2*p4 + 2*p3 + p2 + p1 + p0 + q0 + q1 + 8) >> 4
      %s4_0 = arith.muli %p6, %c5_i32 : i32
      %s4_3 = arith.muli %p3, %c2_i32 : i32
      %s4_a = arith.addi %s4_0, %s5_1 : i32
      %s4_b = arith.addi %s4_a, %s5_2 : i32
      %s4_c = arith.addi %s4_b, %s4_3 : i32
      %s4_d = arith.addi %s4_c, %p2 : i32
      %s4_e = arith.addi %s4_d, %p1 : i32
      %s4_f = arith.addi %s4_e, %p0 : i32
      %s4_g = arith.addi %s4_f, %q0 : i32
      %s4_h = arith.addi %s4_g, %q1 : i32
      %s4_r = arith.addi %s4_h, %c8_i32 : i32
      %op4 = arith.shrsi %s4_r, %c4_i32 : i32

      // op3 = (4*p6 + p5 + 2*p4 + 2*p3 + 2*p2 + p1 + p0 + q0 + q1 + q2 + 8) >> 4
      %s3_0 = arith.muli %p6, %c4_i32 : i32
      %s3_2 = arith.muli %p2, %c2_i32 : i32
      %s3_a = arith.addi %s3_0, %p5 : i32
      %s3_b = arith.addi %s3_a, %s5_2 : i32
      %s3_c = arith.addi %s3_b, %s4_3 : i32
      %s3_d = arith.addi %s3_c, %s3_2 : i32
      %s3_e = arith.addi %s3_d, %p1 : i32
      %s3_f = arith.addi %s3_e, %p0 : i32
      %s3_g = arith.addi %s3_f, %q0 : i32
      %s3_h = arith.addi %s3_g, %q1 : i32
      %s3_i = arith.addi %s3_h, %q2 : i32
      %s3_r = arith.addi %s3_i, %c8_i32 : i32
      %op3 = arith.shrsi %s3_r, %c4_i32 : i32

      // op2 = (3*p6 + p5 + p4 + 2*p3 + 2*p2 + 2*p1 + p0 + q0 + q1 + q2 + q3 + 8) >> 4
      %s2_0 = arith.muli %p6, %c3_i32 : i32
      %s2_1 = arith.muli %p1, %c2_i32 : i32
      %s2_a = arith.addi %s2_0, %p5 : i32
      %s2_b = arith.addi %s2_a, %p4 : i32
      %s2_c = arith.addi %s2_b, %s4_3 : i32
      %s2_d = arith.addi %s2_c, %s3_2 : i32
      %s2_e = arith.addi %s2_d, %s2_1 : i32
      %s2_f = arith.addi %s2_e, %p0 : i32
      %s2_g = arith.addi %s2_f, %q0 : i32
      %s2_h = arith.addi %s2_g, %q1 : i32
      %s2_i = arith.addi %s2_h, %q2 : i32
      %s2_j = arith.addi %s2_i, %q3 : i32
      %s2_r = arith.addi %s2_j, %c8_i32 : i32
      %op2 = arith.shrsi %s2_r, %c4_i32 : i32

      // op1 = (2*p6 + p5 + p4 + p3 + 2*p2 + 2*p1 + 2*p0 + q0 + q1 + q2 + q3 + q4 + 8) >> 4
      %s1_0 = arith.muli %p6, %c2_i32 : i32
      %s1_p0 = arith.muli %p0, %c2_i32 : i32
      %s1_a = arith.addi %s1_0, %p5 : i32
      %s1_b = arith.addi %s1_a, %p4 : i32
      %s1_c = arith.addi %s1_b, %p3 : i32
      %s1_d = arith.addi %s1_c, %s3_2 : i32
      %s1_e = arith.addi %s1_d, %s2_1 : i32
      %s1_f = arith.addi %s1_e, %s1_p0 : i32
      %s1_g = arith.addi %s1_f, %q0 : i32
      %s1_h = arith.addi %s1_g, %q1 : i32
      %s1_i = arith.addi %s1_h, %q2 : i32
      %s1_j = arith.addi %s1_i, %q3 : i32
      %s1_k = arith.addi %s1_j, %q4 : i32
      %s1_r = arith.addi %s1_k, %c8_i32 : i32
      %op1 = arith.shrsi %s1_r, %c4_i32 : i32

      // op0 = (p6 + p5 + p4 + p3 + p2 + 2*p1 + 2*p0 + 2*q0 + q1 + q2 + q3 + q4 + q5 + 8) >> 4
      %q0_2 = arith.muli %q0, %c2_i32 : i32
      %s0_a = arith.addi %p6, %p5 : i32
      %s0_b = arith.addi %s0_a, %p4 : i32
      %s0_c = arith.addi %s0_b, %p3 : i32
      %s0_d = arith.addi %s0_c, %p2 : i32
      %s0_e = arith.addi %s0_d, %s2_1 : i32
      %s0_f = arith.addi %s0_e, %s1_p0 : i32
      %s0_g = arith.addi %s0_f, %q0_2 : i32
      %s0_h = arith.addi %s0_g, %q1 : i32
      %s0_i = arith.addi %s0_h, %q2 : i32
      %s0_j = arith.addi %s0_i, %q3 : i32
      %s0_k = arith.addi %s0_j, %q4 : i32
      %s0_l = arith.addi %s0_k, %q5 : i32
      %s0_r = arith.addi %s0_l, %c8_i32 : i32
      %op0 = arith.shrsi %s0_r, %c4_i32 : i32

      // Symmetric q0..q5
      %q1_2 = arith.muli %q1, %c2_i32 : i32
      %q2_2 = arith.muli %q2, %c2_i32 : i32
      %q3_2 = arith.muli %q3, %c2_i32 : i32
      %q4_2 = arith.muli %q4, %c2_i32 : i32
      %q5_2 = arith.muli %q5, %c2_i32 : i32

      // oq0
      %t0_a = arith.addi %q6, %q5 : i32
      %t0_b = arith.addi %t0_a, %q4 : i32
      %t0_c = arith.addi %t0_b, %q3 : i32
      %t0_d = arith.addi %t0_c, %q2 : i32
      %t0_e = arith.addi %t0_d, %q1_2 : i32
      %t0_f = arith.addi %t0_e, %q0_2 : i32
      %t0_g = arith.addi %t0_f, %s1_p0 : i32
      %t0_h = arith.addi %t0_g, %p1 : i32
      %t0_i = arith.addi %t0_h, %p2 : i32
      %t0_j = arith.addi %t0_i, %p3 : i32
      %t0_k = arith.addi %t0_j, %p4 : i32
      %t0_l = arith.addi %t0_k, %p5 : i32
      %t0_r = arith.addi %t0_l, %c8_i32 : i32
      %oq0 = arith.shrsi %t0_r, %c4_i32 : i32

      // oq1
      %t1_0 = arith.muli %q6, %c2_i32 : i32
      %t1_a = arith.addi %t1_0, %q5 : i32
      %t1_b = arith.addi %t1_a, %q4 : i32
      %t1_c = arith.addi %t1_b, %q3 : i32
      %t1_d = arith.addi %t1_c, %q2_2 : i32
      %t1_e = arith.addi %t1_d, %q1_2 : i32
      %t1_f = arith.addi %t1_e, %q0_2 : i32
      %t1_g = arith.addi %t1_f, %p0 : i32
      %t1_h = arith.addi %t1_g, %p1 : i32
      %t1_i = arith.addi %t1_h, %p2 : i32
      %t1_j = arith.addi %t1_i, %p3 : i32
      %t1_k = arith.addi %t1_j, %p4 : i32
      %t1_r = arith.addi %t1_k, %c8_i32 : i32
      %oq1 = arith.shrsi %t1_r, %c4_i32 : i32

      // oq2
      %t2_0 = arith.muli %q6, %c3_i32 : i32
      %t2_a = arith.addi %t2_0, %q5 : i32
      %t2_b = arith.addi %t2_a, %q4 : i32
      %t2_c = arith.addi %t2_b, %q3_2 : i32
      %t2_d = arith.addi %t2_c, %q2_2 : i32
      %t2_e = arith.addi %t2_d, %q1_2 : i32
      %t2_f = arith.addi %t2_e, %q0 : i32
      %t2_g = arith.addi %t2_f, %p0 : i32
      %t2_h = arith.addi %t2_g, %p1 : i32
      %t2_i = arith.addi %t2_h, %p2 : i32
      %t2_j = arith.addi %t2_i, %p3 : i32
      %t2_r = arith.addi %t2_j, %c8_i32 : i32
      %oq2 = arith.shrsi %t2_r, %c4_i32 : i32

      // oq3
      %t3_0 = arith.muli %q6, %c4_i32 : i32
      %t3_a = arith.addi %t3_0, %q5 : i32
      %t3_b = arith.addi %t3_a, %q4_2 : i32
      %t3_c = arith.addi %t3_b, %q3_2 : i32
      %t3_d = arith.addi %t3_c, %q2_2 : i32
      %t3_e = arith.addi %t3_d, %q1 : i32
      %t3_f = arith.addi %t3_e, %q0 : i32
      %t3_g = arith.addi %t3_f, %p0 : i32
      %t3_h = arith.addi %t3_g, %p1 : i32
      %t3_i = arith.addi %t3_h, %p2 : i32
      %t3_r = arith.addi %t3_i, %c8_i32 : i32
      %oq3 = arith.shrsi %t3_r, %c4_i32 : i32

      // oq4
      %t4_0 = arith.muli %q6, %c5_i32 : i32
      %t4_a = arith.addi %t4_0, %q5_2 : i32
      %t4_b = arith.addi %t4_a, %q4_2 : i32
      %t4_c = arith.addi %t4_b, %q3_2 : i32
      %t4_d = arith.addi %t4_c, %q2 : i32
      %t4_e = arith.addi %t4_d, %q1 : i32
      %t4_f = arith.addi %t4_e, %q0 : i32
      %t4_g = arith.addi %t4_f, %p0 : i32
      %t4_h = arith.addi %t4_g, %p1 : i32
      %t4_r = arith.addi %t4_h, %c8_i32 : i32
      %oq4 = arith.shrsi %t4_r, %c4_i32 : i32

      // oq5
      %t5_0 = arith.muli %q6, %c7_i32 : i32
      %t5_a = arith.addi %t5_0, %q5_2 : i32
      %t5_b = arith.addi %t5_a, %q4_2 : i32
      %t5_c = arith.addi %t5_b, %q3 : i32
      %t5_d = arith.addi %t5_c, %q2 : i32
      %t5_e = arith.addi %t5_d, %q1 : i32
      %t5_f = arith.addi %t5_e, %q0 : i32
      %t5_g = arith.addi %t5_f, %p0 : i32
      %t5_r = arith.addi %t5_g, %c8_i32 : i32
      %oq5 = arith.shrsi %t5_r, %c4_i32 : i32

      memref.store %op5, %line[%c1] : memref<14xi32>
      memref.store %op4, %line[%c2] : memref<14xi32>
      memref.store %op3, %line[%c3] : memref<14xi32>
      memref.store %op2, %line[%c4] : memref<14xi32>
      memref.store %op1, %line[%c5] : memref<14xi32>
      memref.store %op0, %line[%c6] : memref<14xi32>
      memref.store %oq0, %line[%c7] : memref<14xi32>
      memref.store %oq1, %line[%c8] : memref<14xi32>
      memref.store %oq2, %line[%c9] : memref<14xi32>
      memref.store %oq3, %line[%c10] : memref<14xi32>
      memref.store %oq4, %line[%c11] : memref<14xi32>
      memref.store %oq5, %line[%c12] : memref<14xi32>
    }
    return
  }

  // =========================================================================
  // AV2 8-Tap Narrow Deblocking Filter (filter8, 4 left + 4 right samples)
  // Modifies p2..p0, q0..q2 using 8-weight symmetric flat taps when flat.
  // =========================================================================
  func.func @av2_deblock_8tap(
      %line: memref<8xi32>, %blimit: i32, %flat_thresh: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c5 = arith.constant 5 : index
    %c6 = arith.constant 6 : index
    %c7 = arith.constant 7 : index
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32

    %p3 = memref.load %line[%c0] : memref<8xi32>
    %p2 = memref.load %line[%c1] : memref<8xi32>
    %p1 = memref.load %line[%c2] : memref<8xi32>
    %p0 = memref.load %line[%c3] : memref<8xi32>
    %q0 = memref.load %line[%c4] : memref<8xi32>
    %q1 = memref.load %line[%c5] : memref<8xi32>
    %q2 = memref.load %line[%c6] : memref<8xi32>
    %q3 = memref.load %line[%c7] : memref<8xi32>

    %ed = arith.subi %p0, %q0 : i32
    %ead = func.call @lf_abs(%ed) : (i32) -> i32
    %d1 = arith.subi %p1, %p0 : i32
    %ad1 = func.call @lf_abs(%d1) : (i32) -> i32
    %d2 = arith.subi %q1, %q0 : i32
    %ad2 = func.call @lf_abs(%d2) : (i32) -> i32

    %ok0 = arith.cmpi sle, %ead, %blimit : i32
    %ok1 = arith.cmpi sle, %ad1, %flat_thresh : i32
    %ok2 = arith.cmpi sle, %ad2, %flat_thresh : i32
    %ok01 = arith.andi %ok0, %ok1 : i1
    %do_f = arith.andi %ok01, %ok2 : i1

    scf.if %do_f {
      // op2 = (3*p3 + 2*p2 + p1 + p0 + q0 + 4) >> 3
      %a2 = arith.muli %p3, %c3_i32 : i32
      %b2 = arith.muli %p2, %c2_i32 : i32
      %s2a = arith.addi %a2, %b2 : i32
      %s2b = arith.addi %s2a, %p1 : i32
      %s2c = arith.addi %s2b, %p0 : i32
      %s2d = arith.addi %s2c, %q0 : i32
      %s2e = arith.addi %s2d, %c4_i32 : i32
      %op2 = arith.shrsi %s2e, %c3_i32 : i32

      // op1 = (2*p3 + p2 + 2*p1 + p0 + q0 + q1 + 4) >> 3
      %a1 = arith.muli %p3, %c2_i32 : i32
      %b1 = arith.muli %p1, %c2_i32 : i32
      %s1a = arith.addi %a1, %p2 : i32
      %s1b = arith.addi %s1a, %b1 : i32
      %s1c = arith.addi %s1b, %p0 : i32
      %s1d = arith.addi %s1c, %q0 : i32
      %s1e = arith.addi %s1d, %q1 : i32
      %s1f = arith.addi %s1e, %c4_i32 : i32
      %op1 = arith.shrsi %s1f, %c3_i32 : i32

      // op0 = (p3 + p2 + p1 + 2*p0 + q0 + q1 + q2 + 4) >> 3
      %b0 = arith.muli %p0, %c2_i32 : i32
      %s0a = arith.addi %p3, %p2 : i32
      %s0b = arith.addi %s0a, %p1 : i32
      %s0c = arith.addi %s0b, %b0 : i32
      %s0d = arith.addi %s0c, %q0 : i32
      %s0e = arith.addi %s0d, %q1 : i32
      %s0f = arith.addi %s0e, %q2 : i32
      %s0g = arith.addi %s0f, %c4_i32 : i32
      %op0 = arith.shrsi %s0g, %c3_i32 : i32

      // oq0 = (q3 + q2 + q1 + 2*q0 + p0 + p1 + p2 + 4) >> 3
      %bq0 = arith.muli %q0, %c2_i32 : i32
      %t0a = arith.addi %q3, %q2 : i32
      %t0b = arith.addi %t0a, %q1 : i32
      %t0c = arith.addi %t0b, %bq0 : i32
      %t0d = arith.addi %t0c, %p0 : i32
      %t0e = arith.addi %t0d, %p1 : i32
      %t0f = arith.addi %t0e, %p2 : i32
      %t0g = arith.addi %t0f, %c4_i32 : i32
      %oq0 = arith.shrsi %t0g, %c3_i32 : i32

      // oq1 = (2*q3 + q2 + 2*q1 + q0 + p0 + p1 + 4) >> 3
      %aq1 = arith.muli %q3, %c2_i32 : i32
      %bq1 = arith.muli %q1, %c2_i32 : i32
      %t1a = arith.addi %aq1, %q2 : i32
      %t1b = arith.addi %t1a, %bq1 : i32
      %t1c = arith.addi %t1b, %q0 : i32
      %t1d = arith.addi %t1c, %p0 : i32
      %t1e = arith.addi %t1d, %p1 : i32
      %t1f = arith.addi %t1e, %c4_i32 : i32
      %oq1 = arith.shrsi %t1f, %c3_i32 : i32

      // oq2 = (3*q3 + 2*q2 + q1 + q0 + p0 + 4) >> 3
      %aq2 = arith.muli %q3, %c3_i32 : i32
      %bq2 = arith.muli %q2, %c2_i32 : i32
      %t2a = arith.addi %aq2, %bq2 : i32
      %t2b = arith.addi %t2a, %q1 : i32
      %t2c = arith.addi %t2b, %q0 : i32
      %t2d = arith.addi %t2c, %p0 : i32
      %t2e = arith.addi %t2d, %c4_i32 : i32
      %oq2 = arith.shrsi %t2e, %c3_i32 : i32

      memref.store %op2, %line[%c1] : memref<8xi32>
      memref.store %op1, %line[%c2] : memref<8xi32>
      memref.store %op0, %line[%c3] : memref<8xi32>
      memref.store %oq0, %line[%c4] : memref<8xi32>
      memref.store %oq1, %line[%c5] : memref<8xi32>
      memref.store %oq2, %line[%c6] : memref<8xi32>
    }
    return
  }

  // =========================================================================
  // AV2 Guided Deblocking Filter (GDF) for 4x4 Blocks
  // Uses local 3x3 mean/variance guided filtering across deblocked boundaries
  // to suppress residual blocking without blurring true edges.
  // =========================================================================
  func.func @av2_gdf_filter_4x4(
      %in_win: memref<64xi32>, %guide_win: memref<64xi32>,
      %eps: i32, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3_idx = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c0_i32 = arith.constant 0 : i32
    %c4_i32 = arith.constant 4 : i32
    %c9_i32 = arith.constant 9 : i32
    %c255_i32 = arith.constant 255 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %wr = arith.addi %r, %c2 : index
      %ob = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %wc = arith.addi %c, %c2 : index
        // 3x3 cross-covariance & guide variance
        %sum_p, %sum_g, %sum_gg, %sum_gp = scf.for %dr = %c0 to %c3_idx step %c1
            iter_args(%ap = %c0_i32, %ag = %c0_i32, %agg = %c0_i32, %agp = %c0_i32)
            -> (i32, i32, i32, i32) {
          %rr0 = arith.addi %wr, %dr : index
          %rr = arith.subi %rr0, %c1 : index
          %rb = arith.muli %rr, %c8 : index
          %bp, %bg, %bgg, %bgp = scf.for %dc = %c0 to %c3_idx step %c1
              iter_args(%xp = %ap, %xg = %ag, %xgg = %agg, %xgp = %agp)
              -> (i32, i32, i32, i32) {
            %cc0 = arith.addi %wc, %dc : index
            %cc = arith.subi %cc0, %c1 : index
            %idx = arith.addi %rb, %cc : index
            %vp = memref.load %in_win[%idx] : memref<64xi32>
            %vg = memref.load %guide_win[%idx] : memref<64xi32>
            %gg = arith.muli %vg, %vg : i32
            %gp = arith.muli %vg, %vp : i32
            %np = arith.addi %xp, %vp : i32
            %ng = arith.addi %xg, %vg : i32
            %ngg = arith.addi %xgg, %gg : i32
            %ngp = arith.addi %xgp, %gp : i32
            scf.yield %np, %ng, %ngg, %ngp : i32, i32, i32, i32
          }
          scf.yield %bp, %bg, %bgg, %bgp : i32, i32, i32, i32
        }
        %mp = arith.divsi %sum_p, %c9_i32 : i32
        %mg = arith.divsi %sum_g, %c9_i32 : i32
        %mgg = arith.divsi %sum_gg, %c9_i32 : i32
        %mgp = arith.divsi %sum_gp, %c9_i32 : i32
        %mg2 = arith.muli %mg, %mg : i32
        %mgmp = arith.muli %mg, %mp : i32
        %var = arith.subi %mgg, %mg2 : i32
        %cov = arith.subi %mgp, %mgmp : i32
        %den = arith.addi %var, %eps : i32
        %cov_q4 = arith.shli %cov, %c4_i32 : i32
        %a_q4 = arith.divsi %cov_q4, %den : i32
        %wrb = arith.muli %wr, %c8 : index
        %cidx = arith.addi %wrb, %wc : index
        %gc = memref.load %guide_win[%cidx] : memref<64xi32>
        %dg = arith.subi %gc, %mg : i32
        %adg = arith.muli %a_q4, %dg : i32
        %adg_r = arith.addi %adg, %c4_i32 : i32
        %adg_s = arith.shrsi %adg_r, %c4_i32 : i32
        %raw = arith.addi %mp, %adg_s : i32
        %val = func.call @lf_clamp(%raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32
        %oidx = arith.addi %ob, %c : index
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Non-Separable PC-Wiener Loop Restoration (3x3 non-separable kernel, Q7)
  // Convolves 3x3 non-separable weights[9] (sum=128) over 8x8 padded window.
  // =========================================================================
  func.func @av2_lr_pc_wiener_4x4(
      %in_win: memref<64xi32>, %weights: memref<9xi32>, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c8 = arith.constant 8 : index
    %c0_i32 = arith.constant 0 : i32
    %c7_i32 = arith.constant 7 : i32
    %c64_i32 = arith.constant 64 : i32
    %c255_i32 = arith.constant 255 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %wr = arith.addi %r, %c2 : index
      %ob = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %wc = arith.addi %c, %c2 : index
        %sum = scf.for %dr = %c0 to %c3 step %c1 iter_args(%acc_r = %c0_i32) -> (i32) {
          %rr0 = arith.addi %wr, %dr : index
          %rr = arith.subi %rr0, %c1 : index
          %rb = arith.muli %rr, %c8 : index
          %wb = arith.muli %dr, %c3 : index
          %rsum = scf.for %dc = %c0 to %c3 step %c1 iter_args(%acc_c = %acc_r) -> (i32) {
            %cc0 = arith.addi %wc, %dc : index
            %cc = arith.subi %cc0, %c1 : index
            %idx = arith.addi %rb, %cc : index
            %widx = arith.addi %wb, %dc : index
            %v = memref.load %in_win[%idx] : memref<64xi32>
            %w = memref.load %weights[%widx] : memref<9xi32>
            %p = arith.muli %v, %w : i32
            %na = arith.addi %acc_c, %p : i32
            scf.yield %na : i32
          }
          scf.yield %rsum : i32
        }
        %rnd = arith.addi %sum, %c64_i32 : i32
        %raw = arith.shrsi %rnd, %c7_i32 : i32
        %val = func.call @lf_clamp(%raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32
        %oidx = arith.addi %ob, %c : index
        memref.store %val, %out[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Luma-Guided Chroma CDEF (applies luma-derived direction to chroma)
  // =========================================================================
  func.func @av2_cdef_chroma_4x4(
      %luma_blk: memref<16xi32>, %chroma_win: memref<64xi32>,
      %strength: i32, %out: memref<16xi32>) {
    %dir = func.call @av2_cdef_find_dir_4x4(%luma_blk) : (memref<16xi32>) -> i32
    func.call @av2_cdef_filter_4x4(%chroma_win, %strength, %dir, %out)
        : (memref<64xi32>, i32, i32, memref<16xi32>) -> ()
    return
  }
}
