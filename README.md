# IronAV2

**IronAV2** is an **AV2 video codec** implemented in **100% pure LLVM IR (`.ll`) and MLIR (`.mlir`)**, targeting **7 hardware backends** from a unified IR codebase:

- **CPU**: `arm64` (AArch64 NEON/SVE), `x86_64` (AVX2/AVX-512)
- **GPU**: Apple **Metal GPU**, **NVIDIA GPU** (NVVM / PTX), **AMD GPU** (ROCDL / AMDGCN), **Intel GPU** (SPIR-V)
- **AI/Tile Accelerator**: **Tenstorrent** (Tensix 32x32 tile-scheduled MLIR + RISC-V32 Baby-RISC kernel lowering)

No C, C++, Rust, Go, or Python is used anywhere in the codec or its test suite.

---

## Architecture Overview

IronAV2 splits the AV2 coding pipeline naturally across LLVM IR and MLIR:

```
Raw Video Frame (YUV 4:2:0)
        │
        ▼
┌──────────────────────────────────────────────────────────┐
│  MLIR Compute Kernels (mlir/*.mlir)                      │
│  ├── Intra Prediction (DC, V, H, Smooth, Paeth, Dir, CfL)│
│  ├── Inter Prediction (8-tap/6-tap sub-pel MC, Compound) │
│  ├── 2D Transforms (DCT-II, ADST, FlipADST, Identity)    │
│  ├── Quantization / Dequantization                       │
│  └── In-Loop Filters (Deblock, CDEF, Wiener & SGR LR)    │
└──────────────────────────────────────────────────────────┘
        │  bare-ptr LLVM ABI lowering
        ▼
┌──────────────────────────────────────────────────────────┐
│  LLVM IR Bitstream & Control Plane (ir/*.ll)             │
│  ├── AV2 Multi-Symbol Arithmetic Coder (15-bit CDF)      │
│  ├── AV2 OBU Framer/Parser (TD, SeqHdr, FrameHdr, Tile)  │
│  ├── Bitstream Reader/Writer (LEB128, UVLC, NS, SU)      │
│  └── End-to-End Encoder / Decoder Pipeline               │
└──────────────────────────────────────────────────────────┘
        │
        ▼
AV2 OBU Bitstream (.obu) ──► Decoder ──► Reconstructed YUV Frame
```

### Multi-Target Compilation Pipeline

```
                  ┌──► arm64 (aarch64-apple-darwin / aarch64-linux-gnu)
                  ├──► x86_64 (x86_64-unknown-linux-gnu +avx2)
                  ├──► NVIDIA GPU (MLIR gpu -> nvvm -> nvptx64 PTX sm_80)
MLIR (.mlir) ─────┼──► AMD GPU (MLIR gpu -> rocdl -> amdgcn gfx1100)
+ LLVM IR (.ll)   ├──► Intel GPU (MLIR gpu -> spirv / spirv64)
                  ├──► Apple Metal GPU (MLIR gpu -> spirv + Metal AIR profile)
                  └──► Tenstorrent (MLIR 32x32 Tensix tiles -> riscv32 Baby-RISC)
```

---

## Prerequisites

- **LLVM / MLIR 23+** (e.g. Homebrew LLVM at `/opt/homebrew/opt/llvm/bin`) providing:
  `mlir-opt`, `mlir-translate`, `llvm-as`, `opt`, `llc`, `clang`
- Optional validator: `spirv-val` (for SPIR-V binary verification for Intel & Metal GPU targets)

## Building & Testing

```bash
# Verify all LLVM IR and MLIR modules
make verify

# Run all native ARM64 unit tests and end-to-end AV2 encode/decode roundtrip tests
make test

# Cross-compile all kernels to all 7 target backends (arm64, x86_64, metal, nvidia, amd, intel, tenstorrent)
make targets
```

## Project Status

See [`PROGRESS.md`](PROGRESS.md) for the full chronological engineering log and test verification matrix, and [`AGENTS.md`](AGENTS.md) for coding conventions and architectural constraints.
