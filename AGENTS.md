# IronAV2 — Agent & Engineering Guidelines (`AGENTS.md`)

## 1. Mission & Non-Negotiable Constraints

**IronAV2** is a clean-room implementation of the **AOMedia Video 2 (AV2)** video codec written in **100% pure LLVM IR (`.ll`) and MLIR (`.mlir`)**.

### Strict Language Rules
1. **Zero high-level language codec code**: No C, C++, Rust, Go, Python, or Assembly source files may implement any codec algorithm, kernel, bitstream parser, entropy coder, transform, predictor, filter, or test harness logic.
   - **Control-flow, bit-level, and stateful scalar components** MUST be authored directly in **LLVM IR (`.ll`)** using opaque pointers (`ptr`), modern LLVM 23 syntax, and target-independent calling conventions.
   - **Data-parallel, block/tile-level, SIMD, GPU, and accelerator kernels** MUST be authored in **MLIR (`.mlir`)** using structured dialects (`func`, `arith`, `scf`, `memref`, `linalg`, `tensor`, `vector`, `gpu`, `math`, `spirv`, `nvvm`, `rocdl`) and lowered via `mlir-opt` + `mlir-translate` + `llc`.
2. **Shell / Makefile glue only**: `Makefile` and `scripts/*.sh` exist strictly to invoke LLVM/MLIR compiler tools (`mlir-opt`, `mlir-translate`, `llvm-as`, `opt`, `llc`, `clang` as linker driver, `spirv-val`). No codec logic may live in scripts.
3. **Every module must compile and verify**:
   - Every `.ll` file MUST pass `llvm-as` and `opt -passes=verify`.
   - Every `.mlir` file MUST pass `mlir-opt --verify-diagnostics` / lowering to LLVM IR and target codegen.
   - Native execution tests MUST run on the host CPU and exit with status `0` with deterministic bit-exact or bounded-error assertions.

---

## 2. Target Hardware Matrix (7 Required Backends)

All MLIR compute kernels and LLVM IR modules must support lowering to all 7 targets:

| # | Target | MLIR Lowering Path | LLVM Target Triple | Verification Artifact |
|---|--------|--------------------|--------------------|-----------------------|
| 1 | **ARM64 (AArch64)** | `linalg/scf/vector` -> `llvm` | `aarch64-apple-darwin` / `aarch64-linux-gnu` | `.o`, `.s`, native execution |
| 2 | **x86_64** | `linalg/scf/vector` -> `llvm` | `x86_64-unknown-linux-gnu` (`+avx2`) | `.o`, `.s` via `llc` |
| 3 | **Apple Metal GPU** | `gpu` -> `spirv` (`metal` capability profile) + AIR LLVM IR | `spirv32` / `air64-apple-macosx` IR profile | `.spv` (`spirv-val`), Metal-compatible SPIR-V / LLVM IR |
| 4 | **NVIDIA GPU** | `gpu` -> `nvvm` -> LLVM IR | `nvptx64-nvidia-cuda` (`sm_80`) | `.ptx` via `llc` |
| 5 | **AMD GPU** | `gpu` -> `rocdl` -> LLVM IR | `amdgcn-amd-amdhsa` (`gfx1100`) | `.s` (AMDGCN ISA) via `llc` |
| 6 | **Intel GPU** | `gpu` -> `spirv` (`OpenCL`/`Kernel`) + `spirv64` | `spirv64-unknown-unknown` | `.spv` (`spirv-val`) / SPIR-V assembly |
| 7 | **Tenstorrent (Tensix)** | `linalg`/`scf` 32x32 tile-scheduled MLIR (`tt`-style tile IR) -> `llvm` | `riscv32-unknown-elf` (`+m,+c`) Baby-RISC kernel | `.s` (RISC-V32) + tiled `.mlir` |

---

## 3. Repository Architecture

```
ironav2/
├── AGENTS.md                 # This file: architecture & engineering rules
├── README.md                 # Project overview, design, build & test guide
├── PROGRESS.md               # Chronological task & verification log
├── Makefile                  # Top-level build, verify, cross-compile, and test runner
├── scripts/
│   └── build_targets.sh      # 7-target lowering & verification driver
├── ir/                       # Pure LLVM IR (.ll) scalar & orchestration modules
│   ├── bitstream.ll          # Bit-level reader/writer, LEB128, UVLC, su(), ns()
│   ├── obu.ll                # AV2 OBU framing, Sequence Header, Frame Header, Tile Group
│   ├── entropy.ll            # AV2 multi-symbol range/arithmetic coder + 15-bit CDF adaptation
│   ├── codec_pipeline.ll     # End-to-end AV2 frame encoder & decoder orchestrator
│   ├── test_bitstream.ll     # Native LLVM IR unit test for bitstream & OBU
│   ├── test_entropy.ll       # Native LLVM IR unit test for EcEnc/EcDec & CDFs
│   ├── test_kernels.ll       # Native LLVM IR test harness for MLIR kernels
│   └── test_e2e.ll           # Native LLVM IR end-to-end encode -> OBU -> decode test
├── mlir/                     # Pure MLIR (.mlir) compute kernels
│   ├── transforms.mlir       # AV2 2D separable DCT-II, ADST, FlipADST, Identity (4x4..32x32)
│   ├── quant.mlir            # Forward quantization, deadzone/trellis-ready & inverse dequantization
│   ├── intra_pred.mlir       # AV2 Intra Prediction (DC, V, H, Smooth, Paeth, Directional, Recursive, CfL)
│   ├── inter_pred.mlir       # AV2 Inter Prediction (8-tap/6-tap sub-pel MC, compound blend, warped)
│   ├── loop_filter.mlir      # AV2 In-Loop Filters (Deblocking, CDEF deringing, Wiener & SGR LR)
│   └── targets/              # Target-specific GPU & accelerator lowering wrappers
│       ├── gpu_kernels.mlir  # Unified MLIR `gpu.module` kernels (NVIDIA/AMD/Intel/Metal)
│       └── tenstorrent.mlir  # Tenstorrent 32x32 Tensix tile-partitioned MLIR kernels
└── build/                    # Generated IR, object files, PTX, AMDGCN, SPIR-V, binaries (gitignored)
```

---

## 4. LLVM IR & MLIR Coding Conventions

### LLVM IR (`.ll`)
- Target LLVM 23 opaque pointers (`ptr`) exclusively — never use typed pointers (`i8*`, `i32*`).
- Declare external MLIR-lowered kernels with the standard C ABI wrapper (`_mlir_ciface_*` or flat pointer ABI `ptr, i64, ...`) so LLVM IR and MLIR link cleanly without any C glue code.
- Use `memref` lowering with `--finalize-memref-to-llvm` and `--convert-func-to-llvm=use-bare-ptr-memref-call-conv=1` when interfacing directly with raw `ptr` arguments from LLVM IR! This eliminates memref descriptor boilerplate and keeps the LLVM IR <-> MLIR boundary 100% zero-overhead and C-free.
- Always annotate integer arithmetic with `nsw`/`nuw` only when mathematically guaranteed; avoid UB in bit-shifts and signed overflow (use explicit masking/clamping).
- Every `.ll` module must be self-contained and verifiable via `llvm-as <file> -o /dev/null`.

### MLIR (`.mlir`)
- Write portable compute kernels using `func`, `arith`, `scf`, `memref`, `math` with flat `memref<?xi32>` / `memref<?xi16>` / `memref<?xi8>` or statically-shaped `memref<...>` arguments that lower cleanly with `--convert-func-to-llvm=use-bare-ptr-memref-call-conv=1`.
- For GPU kernels (`mlir/targets/gpu_kernels.mlir`), structure kernels inside `gpu.module` using `gpu.func ... kernel` so the same source lowers to:
  - NVVM -> `nvptx64` PTX (NVIDIA)
  - ROCDL -> `amdgcn` ISA (AMD)
  - SPIR-V (`--convert-gpu-to-spirv`) -> Intel OpenCL/Level Zero & Apple Metal SPIR-V
- For Tenstorrent (`mlir/targets/tenstorrent.mlir`), explicitly tile block operations to 32x32 Tensix tiles (`scf.for` / `linalg` tile shapes matching Wormhole/Blackhole 32x32 SFPU/FPU tile registers) and lower scalar control loops to `riscv32` Baby-RISC.

---

## 5. Workflow & Git Commit Discipline

After **every small task**:
1. Run verification (`make verify` / `make test`) to confirm zero regressions.
2. Update `PROGRESS.md` with:
   - Completed task description
   - Files created/modified
   - Exact verification commands and pass/fail results
   - Next planned milestone
3. Create a **git commit with a long, detailed commit message**:
   - Concise subject line (`<scope>: <summary>`)
   - Multi-paragraph body explaining:
     - Architectural design and AV2 specification alignment
     - Pure LLVM IR / MLIR implementation details and lowering passes
     - Multi-target compilation & native test verification results
     - Updated progress status
