// IronAV2 — Pure MLIR AV2 Screen Content Coding (SCC) Kernels
// Implements AV2 Intra Block Copy (IntraBC) and 8-Color Palette Mode
// reconstruction for screen-content / text / UI video frames.

module {
  // AV2 Intra Block Copy (IntraBC): copies 4x4 block at (bx*4 + bv_x, by*4 + bv_y)
  // from already-reconstructed causal region of 16x16 frame.
  func.func @av2_scc_intrablock_copy_4x4(
      %recon: memref<256xi32>, %bx: i32, %by: i32, %bv_x: i32, %bv_y: i32,
      %pred: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c0_i32 = arith.constant 0 : i32
    %c2_i32 = arith.constant 2 : i32
    %c4_i32 = arith.constant 4 : i32
    %c15_i32 = arith.constant 15 : i32

    %x0 = arith.shli %bx, %c2_i32 : i32
    %y0 = arith.shli %by, %c2_i32 : i32
    %sx0 = arith.addi %x0, %bv_x : i32
    %sy0 = arith.addi %y0, %bv_y : i32

    scf.for %r = %c0 to %c4 step %c1 {
      %r_i32 = arith.index_cast %r : index to i32
      %yr_raw = arith.addi %sy0, %r_i32 : i32
      %yr_lo = arith.maxsi %yr_raw, %c0_i32 : i32
      %yr = arith.minsi %yr_lo, %c15_i32 : i32
      %yr16 = arith.shli %yr, %c4_i32 : i32
      %rb = arith.muli %r, %c4 : index

      scf.for %c = %c0 to %c4 step %c1 {
        %c_i32 = arith.index_cast %c : index to i32
        %xr_raw = arith.addi %sx0, %c_i32 : i32
        %xr_lo = arith.maxsi %xr_raw, %c0_i32 : i32
        %xr = arith.minsi %xr_lo, %c15_i32 : i32
        %ridx_i32 = arith.addi %yr16, %xr : i32
        %ridx = arith.index_cast %ridx_i32 : i32 to index
        %val = memref.load %recon[%ridx] : memref<256xi32>
        %oidx = arith.addi %rb, %c : index
        memref.store %val, %pred[%oidx] : memref<16xi32>
      }
    }
    return
  }

  // AV2 Palette Mode (up to 8 base colors + 4x4 per-pixel color index map)
  func.func @av2_scc_palette_reconstruct_4x4(
      %palette: memref<8xi32>, %color_map: memref<16xi32>,
      %out: memref<16xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c16 = arith.constant 16 : index
    %c0_i32 = arith.constant 0 : i32
    %c7_i32 = arith.constant 7 : i32

    scf.for %i = %c0 to %c16 step %c1 {
      %raw_idx = memref.load %color_map[%i] : memref<16xi32>
      %lo = arith.maxsi %raw_idx, %c0_i32 : i32
      %clamped = arith.minsi %lo, %c7_i32 : i32
      %pidx = arith.index_cast %clamped : i32 to index
      %col = memref.load %palette[%pidx] : memref<8xi32>
      memref.store %col, %out[%i] : memref<16xi32>
    }
    return
  }
}
