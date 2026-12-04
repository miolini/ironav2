// IronAV2 — Unified MLIR GPU Compute Kernels
// Targets: NVIDIA GPU (NVVM -> PTX sm_80), AMD GPU (ROCDL -> AMDGCN gfx1100),
//          Intel GPU (SPIR-V OpenCL/Level Zero), Apple Metal GPU (SPIR-V Metal profile).

module attributes {
  gpu.container_module,
  spirv.target_env = #spirv.target_env<
    #spirv.vce<v1.3, [Shader], [SPV_KHR_storage_buffer_storage_class]>,
    #spirv.resource_limits<
      max_compute_workgroup_invocations = 256,
      max_compute_workgroup_size = [256, 1, 1]
    >
  >
} {
  gpu.module @av2_gpu_kernels {
    // Massively parallel AV2 block quantization kernel:
    // Each GPU thread quantizes one transform coefficient in a 4x4 block.
    gpu.func @av2_gpu_quantize_blocks(
        %coeff: memref<1024xi32>,
        %qcoeff: memref<1024xi32>,
        %dc_q: i32,
        %ac_q: i32) kernel
        attributes {spirv.entry_point_abi = #spirv.entry_point_abi<workgroup_size = [16, 1, 1]>} {
      %bx = gpu.block_id x
      %tx = gpu.thread_id x
      %c16 = arith.constant 16 : index
      %c0 = arith.constant 0 : index
      %base = arith.muli %bx, %c16 : index
      %idx = arith.addi %base, %tx : index

      %is_dc = arith.cmpi eq, %tx, %c0 : index
      %q = arith.select %is_dc, %dc_q, %ac_q : i32
      %c0_i32 = arith.constant 0 : i32
      %c1_i32 = arith.constant 1 : i32
      %round = arith.shrsi %q, %c1_i32 : i32

      %v = memref.load %coeff[%idx] : memref<1024xi32>
      %is_neg = arith.cmpi slt, %v, %c0_i32 : i32
      %neg_v = arith.subi %c0_i32, %v : i32
      %abs_v = arith.select %is_neg, %neg_v, %v : i32

      %num = arith.addi %abs_v, %round : i32
      %mag = arith.divsi %num, %q : i32
      %neg_mag = arith.subi %c0_i32, %mag : i32
      %res = arith.select %is_neg, %neg_mag, %mag : i32
      memref.store %res, %qcoeff[%idx] : memref<1024xi32>
      gpu.return
    }

    // Massively parallel AV2 residual subtraction & clamped reconstruction kernel
    gpu.func @av2_gpu_reconstruct_blocks(
        %pred: memref<1024xi32>,
        %residual: memref<1024xi32>,
        %recon: memref<1024xi32>) kernel
        attributes {spirv.entry_point_abi = #spirv.entry_point_abi<workgroup_size = [16, 1, 1]>} {
      %bx = gpu.block_id x
      %tx = gpu.thread_id x
      %c16 = arith.constant 16 : index
      %base = arith.muli %bx, %c16 : index
      %idx = arith.addi %base, %tx : index

      %p = memref.load %pred[%idx] : memref<1024xi32>
      %r = memref.load %residual[%idx] : memref<1024xi32>
      %sum = arith.addi %p, %r : i32

      %c0 = arith.constant 0 : i32
      %c255 = arith.constant 255 : i32
      %lo = arith.maxsi %sum, %c0 : i32
      %hi = arith.minsi %lo, %c255 : i32
      memref.store %hi, %recon[%idx] : memref<1024xi32>
      gpu.return
    }
  }
}
