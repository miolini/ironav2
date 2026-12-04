// IronAV2 — Pure MLIR AV2 Intra Prediction Kernels
// Implements DC, Vertical, Horizontal, Smooth, Paeth, D45 Directional,
// and Chroma-from-Luma (CfL) intra predictors in 100% pure MLIR.

module {
  func.func private @abs_i32(%x: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %neg = arith.cmpi slt, %x, %c0 : i32
    %nx = arith.subi %c0, %x : i32
    %res = arith.select %neg, %nx, %x : i32
    return %res : i32
  }

  func.func private @clamp_u8(%x: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c255 = arith.constant 255 : i32
    %lo = arith.maxsi %x, %c0 : i32
    %hi = arith.minsi %lo, %c255 : i32
    return %hi : i32
  }

  // Mode 0: DC_PRED
  func.func @av2_intra_dc_4x4(%top: memref<4xi32>, %left: memref<4xi32>,
                              %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c4_i32 = arith.constant 4 : i32
    %c3_i32 = arith.constant 3 : i32

    %sum = scf.for %i = %c0 to %c4 step %c1 iter_args(%acc = %c0_i32) -> (i32) {
      %t = memref.load %top[%i] : memref<4xi32>
      %l = memref.load %left[%i] : memref<4xi32>
      %s1 = arith.addi %acc, %t : i32
      %s2 = arith.addi %s1, %l : i32
      scf.yield %s2 : i32
    }
    %sum_r = arith.addi %sum, %c4_i32 : i32
    %dc = arith.shrsi %sum_r, %c3_i32 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      memref.store %dc, %pred[%i] : memref<16xi32>
    }
    return
  }

  // Mode 1: V_PRED (Vertical)
  func.func @av2_intra_v_4x4(%top: memref<4xi32>, %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    scf.for %r = %c0 to %c4 step %c1 {
      %row_base = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %v = memref.load %top[%c] : memref<4xi32>
        %idx = arith.addi %row_base, %c : index
        memref.store %v, %pred[%idx] : memref<16xi32>
      }
    }
    return
  }

  // Mode 2: H_PRED (Horizontal)
  func.func @av2_intra_h_4x4(%left: memref<4xi32>, %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    scf.for %r = %c0 to %c4 step %c1 {
      %v = memref.load %left[%r] : memref<4xi32>
      %row_base = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %idx = arith.addi %row_base, %c : index
        memref.store %v, %pred[%idx] : memref<16xi32>
      }
    }
    return
  }

  // Mode 3: SMOOTH_PRED (AV2 bilinear smooth weights: 255, 149, 85, 64)
  func.func @av2_intra_smooth_4x4(%top: memref<4xi32>, %left: memref<4xi32>,
                                  %pred: memref<16xi32>) {
    %w = memref.alloca() : memref<4xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index

    %w0 = arith.constant 255 : i32
    %w1 = arith.constant 149 : i32
    %w2 = arith.constant 85 : i32
    %w3 = arith.constant 64 : i32
    memref.store %w0, %w[%c0] : memref<4xi32>
    memref.store %w1, %w[%c1] : memref<4xi32>
    memref.store %w2, %w[%c2] : memref<4xi32>
    memref.store %w3, %w[%c3] : memref<4xi32>

    %below = memref.load %left[%c3] : memref<4xi32>
    %right = memref.load %top[%c3] : memref<4xi32>
    %c256 = arith.constant 256 : i32
    %c9 = arith.constant 9 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %wr = memref.load %w[%r] : memref<4xi32>
      %inv_wr = arith.subi %c256, %wr : i32
      %l = memref.load %left[%r] : memref<4xi32>
      %row_base = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %wc = memref.load %w[%c] : memref<4xi32>
        %inv_wc = arith.subi %c256, %wc : i32
        %t = memref.load %top[%c] : memref<4xi32>

        %p1 = arith.muli %wr, %t : i32
        %p2 = arith.muli %inv_wr, %below : i32
        %p3 = arith.muli %wc, %l : i32
        %p4 = arith.muli %inv_wc, %right : i32
        %s1 = arith.addi %p1, %p2 : i32
        %s2 = arith.addi %p3, %p4 : i32
        %s3 = arith.addi %s1, %s2 : i32
        %s4 = arith.addi %s3, %c256 : i32
        %val = arith.shrsi %s4, %c9 : i32
        %idx = arith.addi %row_base, %c : index
        memref.store %val, %pred[%idx] : memref<16xi32>
      }
    }
    return
  }

  // Mode 4: PAETH_PRED (AV2 Paeth gradient predictor)
  func.func @av2_intra_paeth_4x4(%top: memref<4xi32>, %left: memref<4xi32>,
                                 %top_left: i32, %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    scf.for %r = %c0 to %c4 step %c1 {
      %l = memref.load %left[%r] : memref<4xi32>
      %row_base = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %t = memref.load %top[%c] : memref<4xi32>
        %tl_sum = arith.addi %t, %l : i32
        %base = arith.subi %tl_sum, %top_left : i32

        %dl_raw = arith.subi %base, %l : i32
        %dt_raw = arith.subi %base, %t : i32
        %dtl_raw = arith.subi %base, %top_left : i32
        %dl = func.call @abs_i32(%dl_raw) : (i32) -> i32
        %dt = func.call @abs_i32(%dt_raw) : (i32) -> i32
        %dtl = func.call @abs_i32(%dtl_raw) : (i32) -> i32

        %l_le_t = arith.cmpi sle, %dl, %dt : i32
        %l_le_tl = arith.cmpi sle, %dl, %dtl : i32
        %pick_l = arith.andi %l_le_t, %l_le_tl : i1

        %t_le_tl = arith.cmpi sle, %dt, %dtl : i32
        %cand_t_tl = arith.select %t_le_tl, %t, %top_left : i32
        %val = arith.select %pick_l, %l, %cand_t_tl : i32

        %idx = arith.addi %row_base, %c : index
        memref.store %val, %pred[%idx] : memref<16xi32>
      }
    }
    return
  }

  // Mode 5: D45_PRED (Directional 45-degree down-left)
  func.func @av2_intra_d45_4x4(%top: memref<4xi32>, %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    scf.for %r = %c0 to %c4 step %c1 {
      %row_base = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %diag = arith.addi %r, %c : index
        %in_b = arith.cmpi ule, %diag, %c3 : index
        %clamped = arith.select %in_b, %diag, %c3 : index
        %v = memref.load %top[%clamped] : memref<4xi32>
        %idx = arith.addi %row_base, %c : index
        memref.store %v, %pred[%idx] : memref<16xi32>
      }
    }
    return
  }

  // AV2 Chroma-from-Luma (CfL): pred[i] = clamp(dc + ((alpha_q3 * luma_ac[i] + 4) >> 3), 0, 255)
  func.func @av2_intra_cfl_4x4(%luma_ac: memref<16xi32>, %dc_pred: i32,
                               %alpha_q3: i32, %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c4 = arith.constant 4 : i32
    %c3 = arith.constant 3 : i32
    scf.for %i = %c0 to %c16 step %c1 {
      %ac = memref.load %luma_ac[%i] : memref<16xi32>
      %prod = arith.muli %alpha_q3, %ac : i32
      %rnd = arith.addi %prod, %c4 : i32
      %scaled = arith.shrsi %rnd, %c3 : i32
      %raw = arith.addi %dc_pred, %scaled : i32
      %val = func.call @clamp_u8(%raw) : (i32) -> i32
      memref.store %val, %pred[%i] : memref<16xi32>
    }
    return
  }

  // Unified Intra Prediction Dispatcher (0=DC, 1=V, 2=H, 3=SMOOTH, 4=PAETH, 5=D45)
  func.func @av2_intra_predict_4x4(%mode: i32, %top: memref<4xi32>,
                                   %left: memref<4xi32>, %top_left: i32,
                                   %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c2 = arith.constant 2 : i32
    %c3 = arith.constant 3 : i32
    %c4 = arith.constant 4 : i32

    %is_dc = arith.cmpi eq, %mode, %c0 : i32
    scf.if %is_dc {
      func.call @av2_intra_dc_4x4(%top, %left, %pred)
          : (memref<4xi32>, memref<4xi32>, memref<16xi32>) -> ()
    } else {
      %is_v = arith.cmpi eq, %mode, %c1 : i32
      scf.if %is_v {
        func.call @av2_intra_v_4x4(%top, %pred) : (memref<4xi32>, memref<16xi32>) -> ()
      } else {
        %is_h = arith.cmpi eq, %mode, %c2 : i32
        scf.if %is_h {
          func.call @av2_intra_h_4x4(%left, %pred) : (memref<4xi32>, memref<16xi32>) -> ()
        } else {
          %is_sm = arith.cmpi eq, %mode, %c3 : i32
          scf.if %is_sm {
            func.call @av2_intra_smooth_4x4(%top, %left, %pred)
                : (memref<4xi32>, memref<4xi32>, memref<16xi32>) -> ()
          } else {
            %is_pa = arith.cmpi eq, %mode, %c4 : i32
            scf.if %is_pa {
              func.call @av2_intra_paeth_4x4(%top, %left, %top_left, %pred)
                  : (memref<4xi32>, memref<4xi32>, i32, memref<16xi32>) -> ()
            } else {
              func.call @av2_intra_d45_4x4(%top, %pred)
                  : (memref<4xi32>, memref<16xi32>) -> ()
            }
          }
        }
      }
    }
    return
  }

  // =========================================================================
  // AV2 SMOOTH_V_PRED & SMOOTH_H_PRED (1D directional smooth interpolation)
  // =========================================================================
  func.func @av2_intra_smooth_v_4x4(%top: memref<4xi32>, %left: memref<4xi32>,
                                    %pred: memref<16xi32>) {
    %w = memref.alloca() : memref<4xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %w0 = arith.constant 255 : i32
    %w1 = arith.constant 149 : i32
    %w2 = arith.constant 85 : i32
    %w3 = arith.constant 64 : i32
    memref.store %w0, %w[%c0] : memref<4xi32>
    memref.store %w1, %w[%c1] : memref<4xi32>
    memref.store %w2, %w[%c2] : memref<4xi32>
    memref.store %w3, %w[%c3] : memref<4xi32>

    %below = memref.load %left[%c3] : memref<4xi32>
    %c256 = arith.constant 256 : i32
    %c128 = arith.constant 128 : i32
    %c8 = arith.constant 8 : i32
    scf.for %r = %c0 to %c4 step %c1 {
      %wr = memref.load %w[%r] : memref<4xi32>
      %iwr = arith.subi %c256, %wr : i32
      %rb = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %t = memref.load %top[%c] : memref<4xi32>
        %p1 = arith.muli %wr, %t : i32
        %p2 = arith.muli %iwr, %below : i32
        %s = arith.addi %p1, %p2 : i32
        %sr = arith.addi %s, %c128 : i32
        %val = arith.shrsi %sr, %c8 : i32
        %idx = arith.addi %rb, %c : index
        memref.store %val, %pred[%idx] : memref<16xi32>
      }
    }
    return
  }

  func.func @av2_intra_smooth_h_4x4(%top: memref<4xi32>, %left: memref<4xi32>,
                                    %pred: memref<16xi32>) {
    %w = memref.alloca() : memref<4xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %w0 = arith.constant 255 : i32
    %w1 = arith.constant 149 : i32
    %w2 = arith.constant 85 : i32
    %w3 = arith.constant 64 : i32
    memref.store %w0, %w[%c0] : memref<4xi32>
    memref.store %w1, %w[%c1] : memref<4xi32>
    memref.store %w2, %w[%c2] : memref<4xi32>
    memref.store %w3, %w[%c3] : memref<4xi32>

    %right = memref.load %top[%c3] : memref<4xi32>
    %c256 = arith.constant 256 : i32
    %c128 = arith.constant 128 : i32
    %c8 = arith.constant 8 : i32
    scf.for %r = %c0 to %c4 step %c1 {
      %l = memref.load %left[%r] : memref<4xi32>
      %rb = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %wc = memref.load %w[%c] : memref<4xi32>
        %iwc = arith.subi %c256, %wc : i32
        %p1 = arith.muli %wc, %l : i32
        %p2 = arith.muli %iwc, %right : i32
        %s = arith.addi %p1, %p2 : i32
        %sr = arith.addi %s, %c128 : i32
        %val = arith.shrsi %sr, %c8 : i32
        %idx = arith.addi %rb, %c : index
        memref.store %val, %pred[%idx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Full 56-Angle Directional Intra Predictor (Q6 fixed-point slope dx)
  // top_ext[0..11] holds extended above reference (origin at index 4 -> top[0]).
  // For any angle in 45..135 deg, dx in [-64, +64] (Q6) projects pixel (r,c)
  // to x_q6 = (c + 4)*64 + (r + 1)*dx with 6-bit sub-pixel interpolation.
  // =========================================================================
  func.func @av2_intra_directional_4x4(%top_ext: memref<12xi32>, %dx_q6: i32,
                                       %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c10_i32 = arith.constant 10 : i32
    %c4_i32 = arith.constant 4 : i32
    %c6_i32 = arith.constant 6 : i32
    %c32_i32 = arith.constant 32 : i32
    %c63_i32 = arith.constant 63 : i32
    %c64_i32 = arith.constant 64 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %r_i32 = arith.index_cast %r : index to i32
      %r1 = arith.addi %r_i32, %c1_i32 : i32
      %r_shift = arith.muli %r1, %dx_q6 : i32
      %rb = arith.muli %r, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %c_i32 = arith.index_cast %c : index to i32
        %c_off = arith.addi %c_i32, %c4_i32 : i32
        %c_q6 = arith.shli %c_off, %c6_i32 : i32
        %x_q6 = arith.addi %c_q6, %r_shift : i32

        %base_raw = arith.shrsi %x_q6, %c6_i32 : i32
        %frac = arith.andi %x_q6, %c63_i32 : i32
        %base_lo = arith.maxsi %base_raw, %c0_i32 : i32
        %base = arith.minsi %base_lo, %c10_i32 : i32
        %b_idx = arith.index_cast %base : i32 to index
        %b1_idx = arith.addi %b_idx, %c1 : index

        %p0 = memref.load %top_ext[%b_idx] : memref<12xi32>
        %p1 = memref.load %top_ext[%b1_idx] : memref<12xi32>
        %w0 = arith.subi %c64_i32, %frac : i32
        %a0 = arith.muli %w0, %p0 : i32
        %a1 = arith.muli %frac, %p1 : i32
        %sum = arith.addi %a0, %a1 : i32
        %sr = arith.addi %sum, %c32_i32 : i32
        %val = arith.shrsi %sr, %c6_i32 : i32

        %oidx = arith.addi %rb, %c : index
        memref.store %val, %pred[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Recursive Filter Intra (2x2 recursive 2D AR predictor)
  // Computes each pixel from its causal (left, top, top-left) neighbors using
  // 4-bit AV2 recursive filter taps (w_l=7, w_t=7, w_tl=2, sum=16 -> >>4).
  // =========================================================================
  func.func @av2_intra_filter_recursive_4x4(%top: memref<4xi32>, %left: memref<4xi32>,
                                            %top_left: i32, %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c7 = arith.constant 7 : i32
    %c2 = arith.constant 2 : i32
    %c8 = arith.constant 8 : i32
    %c4_i32 = arith.constant 4 : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %rb = arith.muli %r, %c4 : index
      %is_r0 = arith.cmpi eq, %r, %c0 : index
      %rm1 = arith.subi %r, %c1 : index
      %rm1b = arith.muli %rm1, %c4 : index
      scf.for %c = %c0 to %c4 step %c1 {
        %is_c0 = arith.cmpi eq, %c, %c0 : index
        %cm1 = arith.subi %c, %c1 : index

        // Causal left neighbor: left[r] if c==0 else pred[r, c-1]
        %l_val = scf.if %is_c0 -> (i32) {
          %lv = memref.load %left[%r] : memref<4xi32>
          scf.yield %lv : i32
        } else {
          %li = arith.addi %rb, %cm1 : index
          %lv = memref.load %pred[%li] : memref<16xi32>
          scf.yield %lv : i32
        }

        // Causal top neighbor: top[c] if r==0 else pred[r-1, c]
        %t_val = scf.if %is_r0 -> (i32) {
          %tv = memref.load %top[%c] : memref<4xi32>
          scf.yield %tv : i32
        } else {
          %ti = arith.addi %rm1b, %c : index
          %tv = memref.load %pred[%ti] : memref<16xi32>
          scf.yield %tv : i32
        }

        // Causal top-left neighbor
        %both0 = arith.andi %is_r0, %is_c0 : i1
        %tl_val = scf.if %both0 -> (i32) {
          scf.yield %top_left : i32
        } else {
          %tl_inner = scf.if %is_r0 -> (i32) {
            %v = memref.load %top[%cm1] : memref<4xi32>
            scf.yield %v : i32
          } else {
            %tl_i2 = scf.if %is_c0 -> (i32) {
              %v = memref.load %left[%rm1] : memref<4xi32>
              scf.yield %v : i32
            } else {
              %tli = arith.addi %rm1b, %cm1 : index
              %v = memref.load %pred[%tli] : memref<16xi32>
              scf.yield %v : i32
            }
            scf.yield %tl_i2 : i32
          }
          scf.yield %tl_inner : i32
        }

        %p1 = arith.muli %c7, %l_val : i32
        %p2 = arith.muli %c7, %t_val : i32
        %p3 = arith.muli %c2, %tl_val : i32
        %s1 = arith.addi %p1, %p2 : i32
        %s2 = arith.addi %s1, %p3 : i32
        %sr = arith.addi %s2, %c8 : i32
        %raw = arith.shrsi %sr, %c4_i32 : i32
        %val = func.call @clamp_u8(%raw) : (i32) -> i32
        %idx = arith.addi %rb, %c : index
        memref.store %val, %pred[%idx] : memref<16xi32>
      }
    }
    return
  }

  // =========================================================================
  // AV2 Intra Reference Edge Smoothing Filter ([1, 2, 1] >> 2)
  // Smooths a 4-sample top or left reference edge using causal prev_edge
  // (top-left corner) at index 0 and boundary replication at index 3.
  // =========================================================================
  func.func @av2_intra_edge_smooth_4(
      %ref_in: memref<4xi32>, %prev_edge: i32, %ref_out: memref<4xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c2_i32 = arith.constant 2 : i32
    %c3_i32 = arith.constant 3 : i32

    %v0 = memref.load %ref_in[%c0] : memref<4xi32>
    %v1 = memref.load %ref_in[%c1] : memref<4xi32>
    %v2 = memref.load %ref_in[%c2] : memref<4xi32>
    %v3 = memref.load %ref_in[%c3] : memref<4xi32>

    // out[0] = (prev + 2*v0 + v1 + 2) >> 2
    %t0a = arith.muli %v0, %c2_i32 : i32
    %t0b = arith.addi %prev_edge, %t0a : i32
    %t0c = arith.addi %t0b, %v1 : i32
    %t0d = arith.addi %t0c, %c2_i32 : i32
    %o0 = arith.shrsi %t0d, %c2_i32 : i32
    memref.store %o0, %ref_out[%c0] : memref<4xi32>

    // out[1] = (v0 + 2*v1 + v2 + 2) >> 2
    %t1a = arith.muli %v1, %c2_i32 : i32
    %t1b = arith.addi %v0, %t1a : i32
    %t1c = arith.addi %t1b, %v2 : i32
    %t1d = arith.addi %t1c, %c2_i32 : i32
    %o1 = arith.shrsi %t1d, %c2_i32 : i32
    memref.store %o1, %ref_out[%c1] : memref<4xi32>

    // out[2] = (v1 + 2*v2 + v3 + 2) >> 2
    %t2a = arith.muli %v2, %c2_i32 : i32
    %t2b = arith.addi %v1, %t2a : i32
    %t2c = arith.addi %t2b, %v3 : i32
    %t2d = arith.addi %t2c, %c2_i32 : i32
    %o2 = arith.shrsi %t2d, %c2_i32 : i32
    memref.store %o2, %ref_out[%c2] : memref<4xi32>

    // out[3] = (v2 + 3*v3 + 2) >> 2
    %t3a = arith.muli %v3, %c3_i32 : i32
    %t3b = arith.addi %v2, %t3a : i32
    %t3c = arith.addi %t3b, %c2_i32 : i32
    %o3 = arith.shrsi %t3c, %c2_i32 : i32
    memref.store %o3, %ref_out[%c3] : memref<4xi32>
    return
  }

  // =========================================================================
  // AV2 Multi-Reference Line (MRL) Intra Prediction for 4x4 Blocks
  // Selects non-adjacent reference line k in [0..3] from ref_lines_top[4x4]
  // and ref_lines_left[4x4], and dispatches AV2 intra prediction.
  // =========================================================================
  func.func @av2_intra_mrl_predict_4x4(
      %ref_lines_top: memref<16xi32>, %ref_lines_left: memref<16xi32>,
      %line_idx: i32, %mode: i32, %top_left: i32, %pred: memref<16xi32>) {
    %top_sel = memref.alloca() : memref<4xi32>
    %left_sel = memref.alloca() : memref<4xi32>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c3_i32 = arith.constant 3 : i32

    %lt0 = arith.cmpi slt, %line_idx, %c0_i32 : i32
    %k0 = arith.select %lt0, %c0_i32, %line_idx : i32
    %gt3 = arith.cmpi sgt, %k0, %c3_i32 : i32
    %k = arith.select %gt3, %c3_i32, %k0 : i32
    %k_idx = arith.index_cast %k : i32 to index
    %base = arith.muli %k_idx, %c4 : index

    scf.for %i = %c0 to %c4 step %c1 {
      %src_i = arith.addi %base, %i : index
      %vt = memref.load %ref_lines_top[%src_i] : memref<16xi32>
      %vl = memref.load %ref_lines_left[%src_i] : memref<16xi32>
      memref.store %vt, %top_sel[%i] : memref<4xi32>
      memref.store %vl, %left_sel[%i] : memref<4xi32>
    }

    func.call @av2_intra_predict_4x4(%mode, %top_sel, %left_sel, %top_left, %pred)
        : (i32, memref<4xi32>, memref<4xi32>, i32, memref<16xi32>) -> ()
    return
  }

  // =========================================================================
  // AV2 4-Tap Cubic Intra Edge Filter ([-1, 5, 5, -1] >> 3, clamped [0,255])
  // Smooths half-pel reference edge samples without over-blurring sharp edges.
  // =========================================================================
  func.func @av2_intra_cubic_edge_4(
      %ref_in: memref<4xi32>, %prev_edge: i32, %ref_out: memref<4xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %c5_i32 = arith.constant 5 : i32

    %v0 = memref.load %ref_in[%c0] : memref<4xi32>
    %v1 = memref.load %ref_in[%c1] : memref<4xi32>
    %v2 = memref.load %ref_in[%c2] : memref<4xi32>
    %v3 = memref.load %ref_in[%c3] : memref<4xi32>

    // o0 = (-prev + 5*v0 + 5*v1 - v2 + 4) >> 3
    %p0a = arith.addi %v0, %v1 : i32
    %p0b = arith.muli %p0a, %c5_i32 : i32
    %p0c = arith.subi %p0b, %prev_edge : i32
    %p0d = arith.subi %p0c, %v2 : i32
    %p0e = arith.addi %p0d, %c4_i32 : i32
    %p0f = arith.shrsi %p0e, %c3_i32 : i32
    %o0 = func.call @clamp_u8(%p0f) : (i32) -> i32
    memref.store %o0, %ref_out[%c0] : memref<4xi32>

    // o1 = (-v0 + 5*v1 + 5*v2 - v3 + 4) >> 3
    %p1a = arith.addi %v1, %v2 : i32
    %p1b = arith.muli %p1a, %c5_i32 : i32
    %p1c = arith.subi %p1b, %v0 : i32
    %p1d = arith.subi %p1c, %v3 : i32
    %p1e = arith.addi %p1d, %c4_i32 : i32
    %p1f = arith.shrsi %p1e, %c3_i32 : i32
    %o1 = func.call @clamp_u8(%p1f) : (i32) -> i32
    memref.store %o1, %ref_out[%c1] : memref<4xi32>

    // o2 = (-v1 + 5*v2 + 5*v3 - v3 + 4) >> 3
    %p2a = arith.addi %v2, %v3 : i32
    %p2b = arith.muli %p2a, %c5_i32 : i32
    %p2c = arith.subi %p2b, %v1 : i32
    %p2d = arith.subi %p2c, %v3 : i32
    %p2e = arith.addi %p2d, %c4_i32 : i32
    %p2f = arith.shrsi %p2e, %c3_i32 : i32
    %o2 = func.call @clamp_u8(%p2f) : (i32) -> i32
    memref.store %o2, %ref_out[%c2] : memref<4xi32>

    memref.store %v3, %ref_out[%c3] : memref<4xi32>
    return
  }

  // =========================================================================
  // AV2 Cross-Component Prediction (CCP) for 4x4 Chroma Blocks
  // out[i] = clamp(chroma_pred[i] + ((alpha_q4 * luma_res[i] + 8) >> 4) + beta)
  // =========================================================================
  func.func @av2_intra_ccp_4x4(
      %luma_res: memref<16xi32>, %chroma_pred: memref<16xi32>,
      %alpha_q4: i32, %beta: i32, %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c4_i32 = arith.constant 4 : i32
    %c8_i32 = arith.constant 8 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      %lr = memref.load %luma_res[%i] : memref<16xi32>
      %cp = memref.load %chroma_pred[%i] : memref<16xi32>
      %prod = arith.muli %alpha_q4, %lr : i32
      %rnd = arith.addi %prod, %c8_i32 : i32
      %scaled = arith.shrsi %rnd, %c4_i32 : i32
      %s1 = arith.addi %cp, %scaled : i32
      %s2 = arith.addi %s1, %beta : i32
      %val = func.call @clamp_u8(%s2) : (i32) -> i32
      memref.store %val, %out[%i] : memref<16xi32>
    }
    return
  }
}
