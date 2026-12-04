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
}
