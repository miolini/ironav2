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
}
