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

    // Massively parallel AV2 whole-frame 16x16 Motion Estimation (SAD search):
    // Each GPU thread searches [-24..+24]x[-24..+24] (step 2 coarse + [-2..+2] fine)
    // for one 16x16 block and writes quarter-pel (mvx, mvy) to out_mv[2*blk_idx].
    gpu.func @av2_gpu_me_16x16(
        %src: memref<?xi8>,
        %ref: memref<?xi8>,
        %out_mv: memref<?xi32>,
        %w: i32,
        %h: i32,
        %bw_blks: i32) kernel
        attributes {spirv.entry_point_abi = #spirv.entry_point_abi<workgroup_size = [16, 1, 1]>} {
      %bx = gpu.block_id x
      %tx = gpu.thread_id x
      %c16_idx = arith.constant 16 : index
      %base = arith.muli %bx, %c16_idx : index
      %gid = arith.addi %base, %tx : index
      %gid32 = arith.index_cast %gid : index to i32

      %blk_x = arith.remsi %gid32, %bw_blks : i32
      %blk_y = arith.divsi %gid32, %bw_blks : i32
      %c16 = arith.constant 16 : i32
      %x0 = arith.muli %blk_x, %c16 : i32
      %y0 = arith.muli %blk_y, %c16 : i32

      %c0 = arith.constant 0 : i32
      %c1 = arith.constant 1 : i32
      %c2 = arith.constant 2 : i32
      %c4 = arith.constant 4 : i32
      %wm1 = arith.subi %w, %c1 : i32
      %hm1 = arith.subi %h, %c1 : i32

      %c_inf = arith.constant 1073741824 : i32
      %c_neg24 = arith.constant -24 : i32
      %c_pos25 = arith.constant 25 : i32
      %c_neg2 = arith.constant -2 : i32
      %c_pos3 = arith.constant 3 : i32

      // Coarse 2D grid search: dy, dx in [-24..24] step 2 (subsampled 4x4 inside 16x16)
      %best_sad_c, %best_dx_c, %best_dy_c = scf.for %dy = %c_neg24 to %c_pos25 step %c2
          iter_args(%bs = %c_inf, %bdx = %c0, %bdy = %c0) -> (i32, i32, i32) : i32 {
        %bs1, %bdx1, %bdy1 = scf.for %dx = %c_neg24 to %c_pos25 step %c2
            iter_args(%bs_in = %bs, %bdx_in = %bdx, %bdy_in = %bdy) -> (i32, i32, i32) : i32 {
          %sad = scf.for %py = %c0 to %c16 step %c2 iter_args(%acc = %c0) -> (i32) : i32 {
            %sy = arith.addi %y0, %py : i32
            %csy = arith.minsi %sy, %hm1 : i32
            %ry0 = arith.addi %csy, %dy : i32
            %ry1 = arith.maxsi %ry0, %c0 : i32
            %ry = arith.minsi %ry1, %hm1 : i32
            %srow = arith.muli %csy, %w : i32
            %rrow = arith.muli %ry, %w : i32
            %acc_row = scf.for %px = %c0 to %c16 step %c2 iter_args(%a = %acc) -> (i32) : i32 {
              %sx = arith.addi %x0, %px : i32
              %csx = arith.minsi %sx, %wm1 : i32
              %rx0 = arith.addi %csx, %dx : i32
              %rx1 = arith.maxsi %rx0, %c0 : i32
              %rx = arith.minsi %rx1, %wm1 : i32
              %si32 = arith.addi %srow, %csx : i32
              %ri32 = arith.addi %rrow, %rx : i32
              %si = arith.index_cast %si32 : i32 to index
              %ri = arith.index_cast %ri32 : i32 to index
              %sp8 = memref.load %src[%si] : memref<?xi8>
              %rp8 = memref.load %ref[%ri] : memref<?xi8>
              %sp = arith.extui %sp8 : i8 to i32
              %rp = arith.extui %rp8 : i8 to i32
              %diff = arith.subi %sp, %rp : i32
              %neg = arith.subi %c0, %diff : i32
              %is_neg = arith.cmpi slt, %diff, %c0 : i32
              %ad = arith.select %is_neg, %neg, %diff : i32
              %an = arith.addi %a, %ad : i32
              scf.yield %an : i32
            }
            scf.yield %acc_row : i32
          }
          %better = arith.cmpi slt, %sad, %bs_in : i32
          %nbs = arith.select %better, %sad, %bs_in : i32
          %nbdx = arith.select %better, %dx, %bdx_in : i32
          %nbdy = arith.select %better, %dy, %bdy_in : i32
          scf.yield %nbs, %nbdx, %nbdy : i32, i32, i32
        }
        scf.yield %bs1, %bdx1, %bdy1 : i32, i32, i32
      }

      // Fine 1-pel refinement in [-2..+2] around (best_dx_c, best_dy_c) on full 16x16
      %best_sad_f, %best_dx_f, %best_dy_f = scf.for %oy = %c_neg2 to %c_pos3 step %c1
          iter_args(%fs = %c_inf, %fdx = %best_dx_c, %fdy = %best_dy_c) -> (i32, i32, i32) : i32 {
        %dy_f = arith.addi %best_dy_c, %oy : i32
        %fs1, %fdx1, %fdy1 = scf.for %ox = %c_neg2 to %c_pos3 step %c1
            iter_args(%fs_in = %fs, %fdx_in = %fdx, %fdy_in = %fdy) -> (i32, i32, i32) : i32 {
          %dx_f = arith.addi %best_dx_c, %ox : i32
          %sad_f = scf.for %py = %c0 to %c16 step %c1 iter_args(%acc = %c0) -> (i32) : i32 {
            %sy = arith.addi %y0, %py : i32
            %csy = arith.minsi %sy, %hm1 : i32
            %ry0 = arith.addi %csy, %dy_f : i32
            %ry1 = arith.maxsi %ry0, %c0 : i32
            %ry = arith.minsi %ry1, %hm1 : i32
            %srow = arith.muli %csy, %w : i32
            %rrow = arith.muli %ry, %w : i32
            %acc_row = scf.for %px = %c0 to %c16 step %c1 iter_args(%a = %acc) -> (i32) : i32 {
              %sx = arith.addi %x0, %px : i32
              %csx = arith.minsi %sx, %wm1 : i32
              %rx0 = arith.addi %csx, %dx_f : i32
              %rx1 = arith.maxsi %rx0, %c0 : i32
              %rx = arith.minsi %rx1, %wm1 : i32
              %si32 = arith.addi %srow, %csx : i32
              %ri32 = arith.addi %rrow, %rx : i32
              %si = arith.index_cast %si32 : i32 to index
              %ri = arith.index_cast %ri32 : i32 to index
              %sp8 = memref.load %src[%si] : memref<?xi8>
              %rp8 = memref.load %ref[%ri] : memref<?xi8>
              %sp = arith.extui %sp8 : i8 to i32
              %rp = arith.extui %rp8 : i8 to i32
              %diff = arith.subi %sp, %rp : i32
              %neg = arith.subi %c0, %diff : i32
              %is_neg = arith.cmpi slt, %diff, %c0 : i32
              %ad = arith.select %is_neg, %neg, %diff : i32
              %an = arith.addi %a, %ad : i32
              scf.yield %an : i32
            }
            scf.yield %acc_row : i32
          }
          %better = arith.cmpi slt, %sad_f, %fs_in : i32
          %nfs = arith.select %better, %sad_f, %fs_in : i32
          %nfdx = arith.select %better, %dx_f, %fdx_in : i32
          %nfdy = arith.select %better, %dy_f, %fdy_in : i32
          scf.yield %nfs, %nfdx, %nfdy : i32, i32, i32
        }
        scf.yield %fs1, %fdx1, %fdy1 : i32, i32, i32
      }

      // Store quarter-pel (mvx*4, mvy*4)
      %qmvx = arith.muli %best_dx_f, %c4 : i32
      %qmvy = arith.muli %best_dy_f, %c4 : i32
      %c2_idx = arith.constant 2 : index
      %c1_idx = arith.constant 1 : index
      %out_i0 = arith.muli %gid, %c2_idx : index
      %out_i1 = arith.addi %out_i0, %c1_idx : index
      memref.store %qmvx, %out_mv[%out_i0] : memref<?xi32>
      memref.store %qmvy, %out_mv[%out_i1] : memref<?xi32>
      gpu.return
    }

    // Massively parallel AV2 5-tap edge-adaptive Wiener horizontal restoration kernel
    gpu.func @av2_gpu_wiener_h(
        %in: memref<?xi8>,
        %out: memref<?xi8>,
        %w: i32,
        %h: i32,
        %w1: i32,
        %w2: i32) kernel
        attributes {spirv.entry_point_abi = #spirv.entry_point_abi<workgroup_size = [64, 1, 1]>} {
      %bx = gpu.block_id x
      %tx = gpu.thread_id x
      %c64_idx = arith.constant 64 : index
      %base = arith.muli %bx, %c64_idx : index
      %gid = arith.addi %base, %tx : index
      %gid32 = arith.index_cast %gid : index to i32

      %c0 = arith.constant 0 : i32
      %c1 = arith.constant 1 : i32
      %c2 = arith.constant 2 : i32
      %c24 = arith.constant 24 : i32
      %c64 = arith.constant 64 : i32
      %c7 = arith.constant 7 : i32
      %c255 = arith.constant 255 : i32
      %wm1 = arith.subi %w, %c1 : i32

      %x = arith.remsi %gid32, %w : i32
      %y = arith.divsi %gid32, %w : i32
      %row = arith.muli %y, %w : i32

      %xm2 = arith.maxsi %c0, %x : i32
      %xm2_0 = arith.subi %x, %c2 : i32
      %cxm2 = arith.minsi %wm1, %xm2_0 : i32
      %cxm2_c = arith.maxsi %c0, %cxm2 : i32
      %xm1_0 = arith.subi %x, %c1 : i32
      %cxm1 = arith.maxsi %c0, %xm1_0 : i32
      %xp1_0 = arith.addi %x, %c1 : i32
      %cxp1 = arith.minsi %wm1, %xp1_0 : i32
      %xp2_0 = arith.addi %x, %c2 : i32
      %cxp2 = arith.minsi %wm1, %xp2_0 : i32

      %im2 = arith.index_cast %cxm2_c : i32 to index
      %im1 = arith.index_cast %cxm1 : i32 to index
      %i0  = arith.index_cast %x : i32 to index
      %ip1 = arith.index_cast %cxp1 : i32 to index
      %ip2 = arith.index_cast %cxp2 : i32 to index
      %row_idx = arith.index_cast %row : i32 to index

      %qm2 = arith.addi %row_idx, %im2 : index
      %qm1 = arith.addi %row_idx, %im1 : index
      %q0  = arith.addi %row_idx, %i0  : index
      %qp1 = arith.addi %row_idx, %ip1 : index
      %qp2 = arith.addi %row_idx, %ip2 : index

      %bm2 = memref.load %in[%qm2] : memref<?xi8>
      %bm1 = memref.load %in[%qm1] : memref<?xi8>
      %b0  = memref.load %in[%q0]  : memref<?xi8>
      %bp1 = memref.load %in[%qp1] : memref<?xi8>
      %bp2 = memref.load %in[%qp2] : memref<?xi8>

      %pm2 = arith.extui %bm2 : i8 to i32
      %pm1 = arith.extui %bm1 : i8 to i32
      %p0  = arith.extui %b0  : i8 to i32
      %pp1 = arith.extui %bp1 : i8 to i32
      %pp2 = arith.extui %bp2 : i8 to i32

      %p0_2 = arith.shli %p0, %c1 : i32
      %s1 = arith.addi %pm1, %pp1 : i32
      %d1 = arith.subi %s1, %p0_2 : i32
      %s2 = arith.addi %pm2, %pp2 : i32
      %d2 = arith.subi %s2, %p0_2 : i32
      %t1 = arith.muli %w1, %d1 : i32
      %t2 = arith.muli %w2, %d2 : i32
      %ts = arith.addi %t1, %t2 : i32
      %tr = arith.addi %ts, %c64 : i32
      %delta0 = arith.shrsi %tr, %c7 : i32
      %neg_d1 = arith.subi %c0, %d1 : i32
      %d1_neg = arith.cmpi slt, %d1, %c0 : i32
      %ad1 = arith.select %d1_neg, %neg_d1, %d1 : i32
      %is_edge = arith.cmpi sge, %ad1, %c24 : i32
      %delta = arith.select %is_edge, %c0, %delta0 : i32
      %res0 = arith.addi %p0, %delta : i32
      %res1 = arith.maxsi %res0, %c0 : i32
      %res = arith.minsi %res1, %c255 : i32
      %res8 = arith.trunci %res : i32 to i8
      memref.store %res8, %out[%q0] : memref<?xi8>
      gpu.return
    }
  }
}
