// IronAV2 — Pure MLIR AV2 Quantization & Dequantization Kernels
// Implements AV2 qindex -> step curve, deadzone forward quantization, and
// inverse dequantization for 4x4 (16-coeff) and 8x8 (64-coeff) transform blocks.

module {
  // Maps AV2 base_q_idx (0..255) to quantizer step size (minimum 1).
  // Piecewise-linear approximation of AV2 exponential quantizer table.
  func.func @av2_qindex_to_step(%qindex: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c255 = arith.constant 255 : i32
    %c2_i32 = arith.constant 2 : i32
    %c8_i32 = arith.constant 8 : i32

    %q_lo = arith.maxsi %qindex, %c0 : i32
    %q = arith.minsi %q_lo, %c255 : i32

    // AV2-like exponential/cubic curve: step = 1 + (q >> 2) + ((q*q) >> 8) + ((q*q*q) >> 13)
    // Covers q=0..255 -> qstep=1..2342 (smoothly covers 4K/1440p without skip_th saturation!)
    %c13_i32 = arith.constant 13 : i32
    %q_div4 = arith.shrsi %q, %c2_i32 : i32
    %q2 = arith.muli %q, %q : i32
    %q2_s = arith.shrsi %q2, %c8_i32 : i32
    %q3 = arith.muli %q2, %q : i32
    %q3_s = arith.shrsi %q3, %c13_i32 : i32
    %s1 = arith.addi %c1, %q_div4 : i32
    %s2 = arith.addi %s1, %q2_s : i32
    %step = arith.addi %s2, %q3_s : i32
    return %step : i32
  }

  // Forward deadzone quantization for 4x4 block (16 coefficients)
  func.func @av2_quantize4x4(%coeff: memref<16xi32>, %qcoeff: memref<16xi32>,
                             %dc_q: i32, %ac_q: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32

    %dc_safe = arith.maxsi %dc_q, %c1_i32 : i32
    %ac_safe = arith.maxsi %ac_q, %c1_i32 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      %is_dc = arith.cmpi eq, %i, %c0 : index
      %q = arith.select %is_dc, %dc_safe, %ac_safe : i32
      %dc_r = arith.shrsi %q, %c1_i32 : i32
      %c7_i32 = arith.constant 7 : i32
      %c4_i32 = arith.constant 4 : i32
      %q7 = arith.muli %q, %c7_i32 : i32
      %ac_r = arith.shrsi %q7, %c4_i32 : i32
      %round = arith.select %is_dc, %dc_r, %ac_r : i32

      %v = memref.load %coeff[%i] : memref<16xi32>
      %is_neg = arith.cmpi slt, %v, %c0_i32 : i32
      %neg_v = arith.subi %c0_i32, %v : i32
      %abs_v = arith.select %is_neg, %neg_v, %v : i32

      %num = arith.addi %abs_v, %round : i32
      %mag = arith.divsi %num, %q : i32
      %neg_mag = arith.subi %c0_i32, %mag : i32
      %res = arith.select %is_neg, %neg_mag, %mag : i32
      memref.store %res, %qcoeff[%i] : memref<16xi32>
    }
    return
  }

  // Inverse dequantization for 4x4 block (16 coefficients)
  func.func @av2_dequantize4x4(%qcoeff: memref<16xi32>, %dqcoeff: memref<16xi32>,
                               %dc_q: i32, %ac_q: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c1_i32 = arith.constant 1 : i32

    %dc_safe = arith.maxsi %dc_q, %c1_i32 : i32
    %ac_safe = arith.maxsi %ac_q, %c1_i32 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      %is_dc = arith.cmpi eq, %i, %c0 : index
      %q = arith.select %is_dc, %dc_safe, %ac_safe : i32
      %v = memref.load %qcoeff[%i] : memref<16xi32>
      %res = arith.muli %v, %q : i32
      memref.store %res, %dqcoeff[%i] : memref<16xi32>
    }
    return
  }

  // Forward deadzone quantization for 8x8 block (64 coefficients)
  func.func @av2_quantize8x8(%coeff: memref<64xi32>, %qcoeff: memref<64xi32>,
                             %dc_q: i32, %ac_q: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c64 = arith.constant 64 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32

    %dc_safe = arith.maxsi %dc_q, %c1_i32 : i32
    %ac_safe = arith.maxsi %ac_q, %c1_i32 : i32

    scf.for %i = %c0 to %c64 step %c1 {
      %is_dc = arith.cmpi eq, %i, %c0 : index
      %q = arith.select %is_dc, %dc_safe, %ac_safe : i32
      %dc_r = arith.shrsi %q, %c1_i32 : i32
      %c7_i32 = arith.constant 7 : i32
      %c4_i32 = arith.constant 4 : i32
      %q7 = arith.muli %q, %c7_i32 : i32
      %ac_r = arith.shrsi %q7, %c4_i32 : i32
      %round = arith.select %is_dc, %dc_r, %ac_r : i32
      %v = memref.load %coeff[%i] : memref<64xi32>
      %is_neg = arith.cmpi slt, %v, %c0_i32 : i32
      %neg_v = arith.subi %c0_i32, %v : i32
      %abs_v = arith.select %is_neg, %neg_v, %v : i32
      %num = arith.addi %abs_v, %round : i32
      %mag = arith.divsi %num, %q : i32
      %neg_mag = arith.subi %c0_i32, %mag : i32
      %res = arith.select %is_neg, %neg_mag, %mag : i32
      memref.store %res, %qcoeff[%i] : memref<64xi32>
    }
    return
  }

  // Inverse dequantization for 8x8 block (64 coefficients)
  func.func @av2_dequantize8x8(%qcoeff: memref<64xi32>, %dqcoeff: memref<64xi32>,
                               %dc_q: i32, %ac_q: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c64 = arith.constant 64 : index
    %c1_i32 = arith.constant 1 : i32

    %dc_safe = arith.maxsi %dc_q, %c1_i32 : i32
    %ac_safe = arith.maxsi %ac_q, %c1_i32 : i32

    scf.for %i = %c0 to %c64 step %c1 {
      %is_dc = arith.cmpi eq, %i, %c0 : index
      %q = arith.select %is_dc, %dc_safe, %ac_safe : i32
      %v = memref.load %qcoeff[%i] : memref<64xi32>
      %res = arith.muli %v, %q : i32
      memref.store %res, %dqcoeff[%i] : memref<64xi32>
    }
    return
  }

  // Forward deadzone quantization for 16x16 block (256 coefficients)
  func.func @av2_quantize16x16(%coeff: memref<256xi32>, %qcoeff: memref<256xi32>,
                               %dc_q: i32, %ac_q: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c256 = arith.constant 256 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %dc_safe = arith.maxsi %dc_q, %c1_i32 : i32
    %ac_safe = arith.maxsi %ac_q, %c1_i32 : i32

    scf.for %i = %c0 to %c256 step %c1 {
      %is_dc = arith.cmpi eq, %i, %c0 : index
      %q = arith.select %is_dc, %dc_safe, %ac_safe : i32
      %dc_r = arith.shrsi %q, %c1_i32 : i32
      %c7_i32 = arith.constant 7 : i32
      %c4_i32 = arith.constant 4 : i32
      %q7 = arith.muli %q, %c7_i32 : i32
      %ac_r = arith.shrsi %q7, %c4_i32 : i32
      %round = arith.select %is_dc, %dc_r, %ac_r : i32
      %v = memref.load %coeff[%i] : memref<256xi32>
      %is_neg = arith.cmpi slt, %v, %c0_i32 : i32
      %neg_v = arith.subi %c0_i32, %v : i32
      %abs_v = arith.select %is_neg, %neg_v, %v : i32
      %num = arith.addi %abs_v, %round : i32
      %mag = arith.divsi %num, %q : i32
      %neg_mag = arith.subi %c0_i32, %mag : i32
      %res = arith.select %is_neg, %neg_mag, %mag : i32
      memref.store %res, %qcoeff[%i] : memref<256xi32>
    }
    return
  }

  // Inverse dequantization for 16x16 block (256 coefficients)
  func.func @av2_dequantize16x16(%qcoeff: memref<256xi32>, %dqcoeff: memref<256xi32>,
                                 %dc_q: i32, %ac_q: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c256 = arith.constant 256 : index
    %c1_i32 = arith.constant 1 : i32
    %dc_safe = arith.maxsi %dc_q, %c1_i32 : i32
    %ac_safe = arith.maxsi %ac_q, %c1_i32 : i32

    scf.for %i = %c0 to %c256 step %c1 {
      %is_dc = arith.cmpi eq, %i, %c0 : index
      %q = arith.select %is_dc, %dc_safe, %ac_safe : i32
      %v = memref.load %qcoeff[%i] : memref<256xi32>
      %res = arith.muli %v, %q : i32
      memref.store %res, %dqcoeff[%i] : memref<256xi32>
    }
    return
  }

  // AV2 Perceptual Quantization Matrix (OBU_QM) + Segment Delta-Q (4x4)
  // qm_weights[0..15] are Q5 frequency weights (32 = 1.0x)
  func.func @av2_quantize4x4_qm(
      %coeff: memref<16xi32>, %qcoeff: memref<16xi32>,
      %base_q_idx: i32, %delta_q: i32, %qm_weights: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c5_i32 = arith.constant 5 : i32
    %c16_i32 = arith.constant 16 : i32

    %q_eff = arith.addi %base_q_idx, %delta_q : i32
    %base_step = func.call @av2_qindex_to_step(%q_eff) : (i32) -> i32

    scf.for %i = %c0 to %c16 step %c1 {
      %w = memref.load %qm_weights[%i] : memref<16xi32>
      %sw = arith.muli %base_step, %w : i32
      %swr = arith.addi %sw, %c16_i32 : i32
      %q_raw = arith.shrsi %swr, %c5_i32 : i32
      %q = arith.maxsi %q_raw, %c1_i32 : i32
      %round = arith.shrsi %q, %c1_i32 : i32

      %v = memref.load %coeff[%i] : memref<16xi32>
      %is_neg = arith.cmpi slt, %v, %c0_i32 : i32
      %neg_v = arith.subi %c0_i32, %v : i32
      %abs_v = arith.select %is_neg, %neg_v, %v : i32
      %num = arith.addi %abs_v, %round : i32
      %mag = arith.divsi %num, %q : i32
      %neg_mag = arith.subi %c0_i32, %mag : i32
      %res = arith.select %is_neg, %neg_mag, %mag : i32
      memref.store %res, %qcoeff[%i] : memref<16xi32>
    }
    return
  }

  func.func @av2_dequantize4x4_qm(
      %qcoeff: memref<16xi32>, %dqcoeff: memref<16xi32>,
      %base_q_idx: i32, %delta_q: i32, %qm_weights: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c1_i32 = arith.constant 1 : i32
    %c5_i32 = arith.constant 5 : i32
    %c16_i32 = arith.constant 16 : i32

    %q_eff = arith.addi %base_q_idx, %delta_q : i32
    %base_step = func.call @av2_qindex_to_step(%q_eff) : (i32) -> i32

    scf.for %i = %c0 to %c16 step %c1 {
      %w = memref.load %qm_weights[%i] : memref<16xi32>
      %sw = arith.muli %base_step, %w : i32
      %swr = arith.addi %sw, %c16_i32 : i32
      %q_raw = arith.shrsi %swr, %c5_i32 : i32
      %q = arith.maxsi %q_raw, %c1_i32 : i32
      %v = memref.load %qcoeff[%i] : memref<16xi32>
      %res = arith.muli %v, %q : i32
      memref.store %res, %dqcoeff[%i] : memref<16xi32>
    }
    return
  }
}
