<div align="center">

# IronAV2

**A clean-room AOMedia Video 2 (AV2) video codec written in 100% pure LLVM IR (`.ll`) and MLIR (`.mlir`)**

[![License: BSD-2-Clause](https://img.shields.io/badge/License-BSD%202--Clause-blue.svg)](LICENSE)
[![LLVM IR](https://img.shields.io/badge/LLVM%20IR-23.1-262D3A?logo=llvm&logoColor=white)](ir/)
[![MLIR](https://img.shields.io/badge/MLIR-23.1-4B32C3?logo=llvm&logoColor=white)](mlir/)
[![Zero High-Level Code](https://img.shields.io/badge/C%2FC%2B%2B%2FRust%2FPython-0%25-brightgreen.svg)](#strict-pure-ir-architecture)
[![Hardware Targets](https://img.shields.io/badge/Targets-7%2F7%20Verified-orange.svg)](#7-target-hardware-matrix)
[![Native Tests](https://img.shields.io/badge/Native%20Tests-26%2F26%20Passing-success.svg)](#verification--test-suite)

*Zero C, C++, Rust, Go, Python, or hand-written Assembly in the codec or test suite — lowering from one unified IR codebase to CPUs, GPUs, and AI tile accelerators.*

</div>

---

## Highlights

- **100% Pure LLVM 23 IR & MLIR**: 46 `.ll` modules + 11 `.mlir` modules. Control flow, bitstream framing, entropy coding, and orchestration live in opaque-pointer LLVM IR; data-parallel block/tile kernels live in portable MLIR lowered through a zero-overhead bare-pointer ABI (`use-bare-ptr-memref-call-conv=1`).
- **7 Hardware Backends**: Verified lowering and codegen for **ARM64 (NEON)**, **x86_64 (AVX2)**, **NVIDIA GPU (NVVM → PTX `sm_80`)**, **AMD GPU (ROCDL → AMDGCN `gfx1100`)**, **Intel GPU (SPIR-V / `spirv64`)**, **Apple Metal GPU (Metal SPIR-V / `spirv32`)**, and **Tenstorrent (32×32 Tensix tile MLIR → `riscv32` Baby-RISC)**.
- **Broad AV2 (AVM v15.0.0) Coding Tool Coverage**:
  - Transforms (`4×4`..`64×64`, all rectangular sizes, DCT-II, ADST, FlipADST, DST-VII/LGT, IST, IDTX, lossless WHT, high-frequency zero-out)
  - Intra & Screen Content (56-angle directional, MRL lines 0–3, 3/4-tap cubic edge filters, Recursive Filter Intra, CfL, CCP, IntraBC, 8-color Palette)
  - Inter & Motion (8-tap luma / 6-tap chroma MC, OBMC, `WEDGE_COMP`, `DIFFWTD_COMP`, Inter-Intra, Affine & Local Warp LSQ fit, Global Motion, OPFL, `REFINE_MV`/DMVR, TIP, DRL, MFMV & sub-block MFMV)
  - In-Loop Filters & Post-Processing (4/8/14-tap Deblocking, Guided Deblocking `GDF`, CDEF + direction search + Chroma CDEF, Wiener / PC-Wiener / SGR Loop Restoration, CCSO, Super-Resolution, Film Grain, 8/10/12-bit HBD)
  - Entropy & Bitstream (AV2-exact 15-bit MSAC encoder & `dav2d`-matching decoder, full Level-Map `TXB`, real AVM v15.0.0 trained Q15 CDF tables, causal neighbor-context tile coding, 256×256 8-mode recursive partitioning, 8-slot DPB, `SEG_ID`, per-SB `delta_q`/`delta_lf`, Lagrangian RDO)
- **End-to-End Arbitrary-Resolution Pipeline**: Encodes & decodes full CIF `352×288` frames (`12,257 B / 101,376 B`, **8.27× compression**, `MSE = 0.09`), 3-plane YUV 4:2:0 with Deblocking + CDEF + PC-Wiener LR, 10-bit YUV 4:2:0, and 3-frame `I-P-B` OPFL GOPs, plus real AVM v15.0.0 `.obu` header parsing cross-checked against VideoLAN `dav2d`.

---

## Architecture Overview

```text
Raw Video Frame (8/10/12-bit YUV 4:2:0)
        │
        ▼
┌──────────────────────────────────────────────────────────────────────┐
│  MLIR Data-Parallel Compute Kernels (mlir/*.mlir)                    │
│  ├── transforms.mlir  : 4x4..64x64 + rect DCT-II, ADST, DST-VII, WHT │
│  ├── quant.mlir       : Forward/Inverse Quant, OBU_QM, Delta-Q       │
│  ├── intra_pred.mlir  : 56-Angle, MRL, Cubic Edge, FilterIntra, CfL  │
│  ├── inter_pred.mlir  : 8/6-tap MC, OBMC, Wedge, Warp LSQ, OPFL, TIP │
│  ├── loop_filter.mlir : 4/8/14-tap DBF, GDF, CDEF, Wiener/SGR, CCSO  │
│  └── scc / hbd / superres / film_grain.mlir                          │
└──────────────────────────────────────────────────────────────────────┘
        │  bare-ptr LLVM ABI lowering (zero C glue)
        ▼
┌──────────────────────────────────────────────────────────────────────┐
│  LLVM 23 IR Bitstream, Entropy & Control Plane (ir/*.ll)             │
│  ├── msac.ll / txb_msac.ll   : AV2-exact 15-bit MSAC & Level-Map TXB │
│  ├── avm_cdf_v15.ll          : Real AVM v15.0.0 trained Q15 CDFs     │
│  ├── avm_tile_dec.ll         : Causal neighbor-context tile codec    │
│  ├── av2_spec_obu.ll / avm_v15_seq_fh.ll : AVM v15.0.0 OBU/Seq/FH    │
│  ├── partition / dpb / mv_pred / segmentation / tile / rdo.ll        │
│  └── frame_codec.ll / codec_pipeline.ll / yuv420_10bit.ll            │
└──────────────────────────────────────────────────────────────────────┘
        │
        ▼
AV2 OBU Bitstream (.obu) ──► Pure LLVM IR + MLIR Decoder ──► Reconstructed YUV
```

---

## 7-Target Hardware Matrix

Every module compiles and verifies across all 7 hardware targets via `make targets` (`scripts/build_targets.sh`):

| # | Target | Lowering Path | LLVM Triple / Profile | Verification Artifact |
|---|---|---|---|---|
| 1 | **ARM64** | `linalg/scf` → `llvm` | `aarch64-apple-darwin` (NEON) | Native `.o`, `.s`, 26/26 executed tests |
| 2 | **x86_64** | `linalg/scf` → `llvm` | `x86_64-unknown-linux-gnu` (`+avx2`) | `.s` assembly (29 modules) |
| 3 | **NVIDIA GPU** | `gpu` → `nvvm` → `llvm` | `nvptx64-nvidia-cuda` (`sm_80`) | `.ptx` kernels |
| 4 | **AMD GPU** | `gpu` → `rocdl` → `llvm` | `amdgcn-amd-amdhsa` (`gfx1100`) | `.s` AMDGCN ISA |
| 5 | **Intel GPU** | `gpu` → `spirv` + `llc` | `spirv64-unknown-unknown` | `.spv` / SPIR-V assembly |
| 6 | **Apple Metal GPU** | `gpu` → `spirv` (Metal) | `spirv32` / Metal AIR profile | Metal SPIR-V MLIR + `spirv32` IR |
| 7 | **Tenstorrent** | 32×32 Tensix tile MLIR → `llvm` | `riscv32-unknown-elf` (`+m,+c`) | Tiled `.mlir` + RISC-V32 Baby-RISC `.s` |

---

## Repository Structure

```text
ironav2/
├── AGENTS.md                   # Engineering rules, bare-ptr ABI & pure-IR constraints
├── PROGRESS.md                 # Chronological log across 64 verified milestones (M1–M64)
├── LICENSE                     # BSD 2-Clause License
├── Makefile                    # MLIR/LLVM IR verification, native tests & build driver
├── scripts/
│   ├── build_targets.sh        # 7-target backend compilation & verification matrix
│   └── benchmark.sh            # Benchmark harness (IronAV2 vs libaom, SVT-AV1, dav1d, dav2d)
├── ir/                         # 46 pure LLVM 23 IR (.ll) codec modules & native unit tests
└── mlir/                       # 11 pure MLIR (.mlir) compute & GPU/Tenstorrent kernel modules
    └── targets/
        ├── gpu_kernels.mlir    # Unified MLIR gpu.module (NVIDIA / AMD / Intel / Metal)
        └── tenstorrent.mlir    # 32x32 Tensix SRAM tile-scheduled MLIR kernels
```

---

## Strict Pure-IR Architecture

IronAV2 enforces a zero high-level language policy for all codec and test logic. Tracked repository composition:

- **46** `.ll` (pure LLVM 23 IR)
- **11** `.mlir` (pure MLIR)
- **2** `.sh` + **1** `Makefile` (compiler invocation glue only)
- **0** C, C++, Rust, Go, Python, or hand-written Assembly files

---

## Quick Start

### Prerequisites

- **LLVM / MLIR 23+** (e.g. `brew install llvm` on macOS, providing `mlir-opt`, `mlir-translate`, `llvm-as`, `opt`, `llc`, `clang`)
- Optional: `spirv-val` for SPIR-V validation

### Build, Verify & Run Tests

```bash
# 1. Verify all 46 LLVM IR (.ll) and 11 MLIR (.mlir) modules
make verify

# 2. Build and execute all 26 native host tests (including CIF 352x288 MSAC codec & AVM v15.0.0 OBU tests)
make test

# 3. Compile and verify all 7 hardware target backends
make targets
```

### Verification & Test Suite

All **26/26 native tests** pass cleanly on Apple Silicon (`arm64-apple-darwin`):

- **Bit-exact entropy & syntax**: `test_bitstream`, `test_entropy`, `test_msac`, `test_txb_msac`, `test_cdf_tables`, `test_avm_cdf_v15`, `test_avm_tile_dec`, `test_partition`, `test_tile`, `test_dpb`, `test_mv_pred`, `test_segmentation`, `test_rdo`
- **MLIR compute kernels**: `test_tx_quant`, `test_intra_pred`, `test_inter_pred`, `test_loop_filter`, `test_scc`, `test_hbd`, `test_superres`, `test_film_grain`
- **End-to-end pipelines & AVM v15.0.0 interop**: `test_e2e` (3-frame `I-P-B` GOP), `test_yuv420_10bit` (10-bit 3-plane YUV 4:2:0), `test_frame_codec` (CIF `352×288` MSAC+TXB+DBF + 3-plane YUV420 + OPFL B-frame), `test_av2_spec_obu`, `test_avm_v15_conformance`

See [`PROGRESS.md`](PROGRESS.md) for the complete milestone-by-milestone engineering log.

---

## License

IronAV2 is licensed under the **BSD 2-Clause License**. See [`LICENSE`](LICENSE) for details.
