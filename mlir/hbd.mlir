// IronAV2 — Pure MLIR AV2 8/10/12-bit High-Bit-Depth (HBD) Kernels
// Implements bitdepth-parameterized (bd in {8, 10, 12}) reconstruction,
// HBD-scaled 4-tap deblocking, and HBD Chroma-from-Luma (CfL) prediction.

module {
  func.func private @hbd_max_sample(%bit_depth: i32) -> i32 {
    %c1 = arith.constant 1 : i32
    %sh = arith.shli %c1, %bit_depth : i32
    %maxv = arith.subi %sh, %c1 : i32
    return %maxv : i32
  }

  func.func private @hbd_abs(%x: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %neg = arith.cmpi slt, %x, %c0 : i32
    %nx = arith.subi %c0, %x : i32
    %r = arith.select %neg, %nx, %x : i32
    return %r : i32
  }

  func.func private @hbd_clamp(%x: i32, %lo: i32, %hi: i32) -> i32 {
    %a = arith.maxsi %x, %lo : i32
    %b = arith.minsi %a, %hi : i32
    return %b : i32
  }

  // Bitdepth-parameterized 4x4 reconstruction: clamp(pred + inv_res, 0, (1<<bd)-1)
  func.func @av2_hbd_reconstruct_4x4(
      %pred: memref<16xi32>, %inv_res: memref<16xi32>,
      %bit_depth: i32, %recon: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %maxv = func.call @hbd_max_sample(%bit_depth) : (i32) -> i32

    scf.for %i = %c0 to %c16 step %c1 {
      %p = memref.load %pred[%i] : memref<16xi32>
      %r = memref.load %inv_res[%i] : memref<16xi32>
      %s = arith.addi %p, %r : i32
      %v = func.call @hbd_clamp(%s, %c0_i32, %maxv) : (i32, i32, i32) -> i32
      memref.store %v, %recon[%i] : memref<16xi32>
    }
    return
  }

  // Bitdepth-scaled AV2 HBD 4-tap Deblocking Filter (scales thresholds by 1<<(bd-8))
  func.func @av2_hbd_deblock_4x4(
      %edge: memref<16xi32>, %limit8: i32, %blimit8: i32, %bit_depth: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c2 = arith.constant 2 : index
    %c3 = arith.constant 3 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %c8_i32 = arith.constant 8 : i32
    %c127 = arith.constant 127 : i32
    %cm128 = arith.constant -128 : i32

    %bd_sh = arith.subi %bit_depth, %c8_i32 : i32
    %limit = arith.shli %limit8, %bd_sh : i32
    %blimit = arith.shli %blimit8, %bd_sh : i32
    %maxv = func.call @hbd_max_sample(%bit_depth) : (i32) -> i32
    %fmin = arith.shli %cm128, %bd_sh : i32
    %fmax = arith.shli %c127, %bd_sh : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %b = arith.muli %r, %c4 : index
      %i0 = arith.addi %b, %c0 : index
      %i1 = arith.addi %b, %c1 : index
      %i2 = arith.addi %b, %c2 : index
      %i3 = arith.addi %b, %c3 : index

      %p1 = memref.load %edge[%i0] : memref<16xi32>
      %p0 = memref.load %edge[%i1] : memref<16xi32>
      %q0 = memref.load %edge[%i2] : memref<16xi32>
      %q1 = memref.load %edge[%i3] : memref<16xi32>

      %dp = arith.subi %p1, %p0 : i32
      %dq = arith.subi %q1, %q0 : i32
      %dpq0 = arith.subi %p0, %q0 : i32
      %dpq1 = arith.subi %p1, %q1 : i32
      %adp = func.call @hbd_abs(%dp) : (i32) -> i32
      %adq = func.call @hbd_abs(%dq) : (i32) -> i32
      %adpq0 = func.call @hbd_abs(%dpq0) : (i32) -> i32
      %adpq1 = func.call @hbd_abs(%dpq1) : (i32) -> i32

      %e1 = arith.shli %adpq0, %c1_i32 : i32
      %e2 = arith.shrsi %adpq1, %c1_i32 : i32
      %em = arith.addi %e1, %e2 : i32

      %m1 = arith.cmpi sle, %em, %blimit : i32
      %m2 = arith.cmpi sle, %adp, %limit : i32
      %m3 = arith.cmpi sle, %adq, %limit : i32
      %m12 = arith.andi %m1, %m2 : i1
      %do_f = arith.andi %m12, %m3 : i1

      scf.if %do_f {
        %q0mp0 = arith.subi %q0, %p0 : i32
        %t1 = arith.muli %c3_i32, %q0mp0 : i32
        %t2 = arith.subi %p1, %q1 : i32
        %fraw = arith.addi %t1, %t2 : i32
        %f = func.call @hbd_clamp(%fraw, %fmin, %fmax) : (i32, i32, i32) -> i32
        %f1a = arith.addi %f, %c4_i32 : i32
        %f1 = arith.shrsi %f1a, %c3_i32 : i32
        %f2a = arith.addi %f, %c3_i32 : i32
        %f2 = arith.shrsi %f2a, %c3_i32 : i32
        %np0_r = arith.addi %p0, %f2 : i32
        %nq0_r = arith.subi %q0, %f1 : i32
        %np0 = func.call @hbd_clamp(%np0_r, %c0_i32, %maxv) : (i32, i32, i32) -> i32
        %nq0 = func.call @hbd_clamp(%nq0_r, %c0_i32, %maxv) : (i32, i32, i32) -> i32
        memref.store %np0, %edge[%i1] : memref<16xi32>
        memref.store %nq0, %edge[%i2] : memref<16xi32>
      }
    }
    return
  }

  // HBD Chroma-from-Luma (CfL) for 8/10/12-bit HDR streams
  func.func @av2_hbd_cfl_4x4(
      %luma_ac: memref<16xi32>, %dc_pred: i32, %alpha_q3: i32,
      %bit_depth: i32, %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c3_i32 = arith.constant 3 : i32
    %c4_i32 = arith.constant 4 : i32
    %maxv = func.call @hbd_max_sample(%bit_depth) : (i32) -> i32

    scf.for %i = %c0 to %c16 step %c1 {
      %ac = memref.load %luma_ac[%i] : memref<16xi32>
      %p = arith.muli %alpha_q3, %ac : i32
      %pr = arith.addi %p, %c4_i32 : i32
      %sc = arith.shrsi %pr, %c3_i32 : i32
      %raw = arith.addi %dc_pred, %sc : i32
      %val = func.call @hbd_clamp(%raw, %c0_i32, %maxv) : (i32, i32, i32) -> i32
      memref.store %val, %pred[%i] : memref<16xi32>
    }
    return
  }
}
