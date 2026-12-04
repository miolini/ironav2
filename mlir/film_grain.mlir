// IronAV2 — Pure MLIR AV2 Film Grain Synthesis (OBU_FGM)
// Implements AV2's exact 16-bit LFSR PRNG (taps 0, 1, 3, 12), causal 2D
// autoregressive (AR) grain correlation filter, and intensity-dependent
// piecewise scaling LUT application.

module {
  func.func private @fgm_clamp(%x: i32, %lo: i32, %hi: i32) -> i32 {
    %a = arith.maxsi %x, %lo : i32
    %b = arith.minsi %a, %hi : i32
    return %b : i32
  }

  // Exact AV1/AV2 16-bit LFSR PRNG step:
  // bit = ((r >> 0) ^ (r >> 1) ^ (r >> 3) ^ (r >> 12)) & 1; r = (r >> 1) | (bit << 15)
  func.func @av2_fgm_prng_step(%state: i32) -> i32 {
    %c1 = arith.constant 1 : i32
    %c3 = arith.constant 3 : i32
    %c12 = arith.constant 12 : i32
    %c15 = arith.constant 15 : i32
    %c65535 = arith.constant 65535 : i32

    %r = arith.andi %state, %c65535 : i32
    %s1 = arith.shrui %r, %c1 : i32
    %s3 = arith.shrui %r, %c3 : i32
    %s12 = arith.shrui %r, %c12 : i32
    %x1 = arith.xori %r, %s1 : i32
    %x2 = arith.xori %x1, %s3 : i32
    %x3 = arith.xori %x2, %s12 : i32
    %bit = arith.andi %x3, %c1 : i32
    %hi = arith.shli %bit, %c15 : i32
    %next = arith.ori %s1, %hi : i32
    return %next : i32
  }

  // Generate 16x16 AR-correlated luma film grain template
  func.func @av2_fgm_gen_ar_grain_16x16(
      %seed: i32, %ar_l: i32, %ar_t: i32, %ar_tl: i32, %ar_shift: i32,
      %grain: memref<256xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c256 = arith.constant 256 : index
    %c0_i32 = arith.constant 0 : i32
    %c63_i32 = arith.constant 63 : i32
    %c32_i32 = arith.constant 32 : i32
    %cm128 = arith.constant -128 : i32
    %c127 = arith.constant 127 : i32

    // Pass 1: LFSR-seeded zero-mean grain in [-32, +31]
    %_final_seed = scf.for %i = %c0 to %c256 step %c1 iter_args(%st = %seed) -> (i32) {
      %nst = func.call @av2_fgm_prng_step(%st) : (i32) -> i32
      %m = arith.andi %nst, %c63_i32 : i32
      %g = arith.subi %m, %c32_i32 : i32
      memref.store %g, %grain[%i] : memref<256xi32>
      scf.yield %nst : i32
    }

    // Pass 2: Causal 2D autoregressive (AR) correlation filter
    scf.for %r = %c0 to %c16 step %c1 {
      %rb = arith.muli %r, %c16 : index
      %has_t = arith.cmpi ugt, %r, %c0 : index
      %rm1 = arith.subi %r, %c1 : index
      %rm1b = arith.muli %rm1, %c16 : index
      scf.for %c = %c0 to %c16 step %c1 {
        %has_l = arith.cmpi ugt, %c, %c0 : index
        %cm1 = arith.subi %c, %c1 : index
        %idx = arith.addi %rb, %c : index
        %cur = memref.load %grain[%idx] : memref<256xi32>

        %gl = scf.if %has_l -> (i32) {
          %li = arith.addi %rb, %cm1 : index
          %v = memref.load %grain[%li] : memref<256xi32>
          scf.yield %v : i32
        } else {
          scf.yield %c0_i32 : i32
        }

        %gt = scf.if %has_t -> (i32) {
          %ti = arith.addi %rm1b, %c : index
          %v = memref.load %grain[%ti] : memref<256xi32>
          scf.yield %v : i32
        } else {
          scf.yield %c0_i32 : i32
        }

        %has_tl = arith.andi %has_t, %has_l : i1
        %gtl = scf.if %has_tl -> (i32) {
          %tli = arith.addi %rm1b, %cm1 : index
          %v = memref.load %grain[%tli] : memref<256xi32>
          scf.yield %v : i32
        } else {
          scf.yield %c0_i32 : i32
        }

        %p1 = arith.muli %ar_l, %gl : i32
        %p2 = arith.muli %ar_t, %gt : i32
        %p3 = arith.muli %ar_tl, %gtl : i32
        %s1 = arith.addi %p1, %p2 : i32
        %s2 = arith.addi %s1, %p3 : i32
        %corr = arith.shrsi %s2, %ar_shift : i32
        %raw = arith.addi %cur, %corr : i32
        %val = func.call @fgm_clamp(%raw, %cm128, %c127) : (i32, i32, i32) -> i32
        memref.store %val, %grain[%idx] : memref<256xi32>
      }
    }
    return
  }

  // Apply intensity-dependent film grain to 16x16 luma block
  func.func @av2_fgm_apply_luma_16x16(
      %src: memref<256xi32>, %grain: memref<256xi32>,
      %scale_lut: memref<16xi32>, %scaling_shift: i32,
      %out: memref<256xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c256 = arith.constant 256 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %c4_i32 = arith.constant 4 : i32
    %c15_i32 = arith.constant 15 : i32
    %c255_i32 = arith.constant 255 : i32

    %sh_m1 = arith.subi %scaling_shift, %c1_i32 : i32
    %rnd = arith.shli %c1_i32, %sh_m1 : i32

    scf.for %i = %c0 to %c256 step %c1 {
      %px = memref.load %src[%i] : memref<256xi32>
      %g = memref.load %grain[%i] : memref<256xi32>
      %bin_raw = arith.shrsi %px, %c4_i32 : i32
      %bin_i32 = func.call @fgm_clamp(%bin_raw, %c0_i32, %c15_i32) : (i32, i32, i32) -> i32
      %bin = arith.index_cast %bin_i32 : i32 to index
      %scale = memref.load %scale_lut[%bin] : memref<16xi32>
      %prod = arith.muli %scale, %g : i32
      %pr = arith.addi %prod, %rnd : i32
      %noise = arith.shrsi %pr, %scaling_shift : i32
      %raw = arith.addi %px, %noise : i32
      %val = func.call @fgm_clamp(%raw, %c0_i32, %c255_i32) : (i32, i32, i32) -> i32
      memref.store %val, %out[%i] : memref<256xi32>
    }
    return
  }
}
