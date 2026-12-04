// IronAV2 — Tenstorrent Tensix (Wormhole / Blackhole) 32x32 Tile-Scheduled MLIR Kernels
// Structured around Tenstorrent's native 32x32 Tensix SRAM tile geometry (1024 elements/tile)
// with 8x8 sub-tiles of 4x4 AV2 transform blocks, lowering cleanly to Tensix Baby-RISC (riscv32).

module {
  // 32x32 Tensix tile residual computation (src - pred -> residual)
  func.func @av2_tensix_tile32x32_residual(
      %src_tile: memref<1024xi32>,
      %pred_tile: memref<1024xi32>,
      %res_tile: memref<1024xi32>) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c4 = arith.constant 4 : index
    %c32 = arith.constant 32 : index

    // Outer 4x4 block schedule inside a 32x32 Tensix tile (8x8 AV2 blocks)
    scf.for %by = %c0 to %c32 step %c4 {
      scf.for %bx = %c0 to %c32 step %c4 {
        scf.for %r = %c0 to %c4 step %c1 {
          %y = arith.addi %by, %r : index
          %row_base = arith.muli %y, %c32 : index
          scf.for %c = %c0 to %c4 step %c1 {
            %x = arith.addi %bx, %c : index
            %idx = arith.addi %row_base, %x : index
            %s = memref.load %src_tile[%idx] : memref<1024xi32>
            %p = memref.load %pred_tile[%idx] : memref<1024xi32>
            %d = arith.subi %s, %p : i32
            memref.store %d, %res_tile[%idx] : memref<1024xi32>
          }
        }
      }
    }
    return
  }

  // 32x32 Tensix SFPU elementwise deadzone quantization kernel
  func.func @av2_tensix_tile32x32_quant(
      %in_tile: memref<1024xi32>,
      %out_tile: memref<1024xi32>,
      %qstep: i32) {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c1024 = arith.constant 1024 : index
    %c0_i32 = arith.constant 0 : i32
    %c1_i32 = arith.constant 1 : i32
    %q = arith.maxsi %qstep, %c1_i32 : i32
    %rnd = arith.shrsi %q, %c1_i32 : i32

    scf.for %i = %c0 to %c1024 step %c1 {
      %v = memref.load %in_tile[%i] : memref<1024xi32>
      %is_neg = arith.cmpi slt, %v, %c0_i32 : i32
      %nv = arith.subi %c0_i32, %v : i32
      %av = arith.select %is_neg, %nv, %v : i32
      %num = arith.addi %av, %rnd : i32
      %mag = arith.divsi %num, %q : i32
      %nmag = arith.subi %c0_i32, %mag : i32
      %res = arith.select %is_neg, %nmag, %mag : i32
      memref.store %res, %out_tile[%i] : memref<1024xi32>
    }
    return
  }
}
