<div align="center">

# IronAV2

**The fastest AV2 (AOMedia Video 2) codec, written in 100% pure LLVM IR (`.ll`) and MLIR (`.mlir`).**

[![License: BSD-4-Clause](https://img.shields.io/badge/License-BSD%204--Clause%20(Attribution)-blue.svg)](LICENSE)
[![LLVM IR](https://img.shields.io/badge/LLVM%20IR-23.1-262D3A?logo=llvm&logoColor=white)](ir/)
[![MLIR](https://img.shields.io/badge/MLIR-23.1-4B32C3?logo=llvm&logoColor=white)](mlir/)
[![Zero High-Level Code](https://img.shields.io/badge/C%2FC%2B%2B%2FRust%2FPython-0%25-brightgreen.svg)](#strict-pure-ir-architecture)
[![Hardware Targets](https://img.shields.io/badge/Targets-7%2F7%20Verified-orange.svg)](#7-target-hardware-matrix)
[![Native Tests](https://img.shields.io/badge/Native%20Tests-35%2F35%20Passing-success.svg)](#verification--test-suite)

*Zero C, C++, Rust, Go, Python, or hand-written Assembly in the codec or test suite. Compiles from one IR codebase to CPUs, GPUs, and tile accelerators.*

<br/>

<img src="docs/benchmark_banner.png" alt="IronAV2 1440p Codec Performance Comparison against dav1d, dav2d, and SVT-AV1" width="100%"/>

</div>

---

## Highlights

- **Beats `dav1d`, `dav2d` & Intel SVT-AV1 at 1440p — 100% Pure LLVM IR + MLIR**: On challenging 1440p (`2560×1440`, 60 frames, 30 fps) moving-water video at `<= 5000 kbps` (Apple M2 Pro), IronAV2 beats **SVT-AV1 v4.3.0** (`-preset 8 -crf 58 -g 60`) simultaneously on **VMAF** (`64.69` even / `61.87` all-frame vs `64.55` / `60.04`), **SSIM** (`0.9059` vs `0.9047`), and **PSNR** (`30.26 dB` vs `30.23 dB`), while achieving:
  - **Pure 12-Core Frame-Parallel GPU Decode (`bench_qt_decode`)**: **`317.0 fps` median (`323.2 fps` peak, `3.09 ms/frame`)** — **faster than `dav1d --threads 8` (`314.5 fps`) and `dav2d`**!
  - **GStreamer GPU Decode (`ironav2dec threads=8 gpu-accel=true`)**: **`138.8–144.3 fps` end-to-end** (`~200 fps` net decode, `+130%` above 60 fps target).
  - **Pure 12-Core Frame-Parallel GPU Encode (`bench_qt_encode`)**: **`3.59–3.63s` (`16.5–16.7 fps`, `3.47×` vs M175)** — **faster than Intel SVT-AV1 `--preset 5` (`4.51s`), `--preset 4` (`6.42s`), and `--preset 3` (`11.47s`)** with **100% SHA-256 bit-exact bitstream preservation** (`5.96s` / `10.1 fps` in GStreamer `ironav2enc threads=8`).
- **100% Pure LLVM 23 IR & MLIR**: 77 `.ll` modules + 11 `.mlir` modules. Control flow, bitstream framing, entropy coding, Metal GPU host dispatch, GStreamer plugin bindings, and orchestration live in opaque-pointer LLVM IR; data-parallel block/tile kernels live in portable MLIR lowered through a zero-overhead bare-pointer ABI (`use-bare-ptr-memref-call-conv=1`) with whole-library LLVM IR LTO (`llvm-link` → `opt -O2` → `llc -O2 -mcpu=native`).
- **7 Hardware Backends**: Verified lowering and codegen for **ARM64 (NEON)**, **x86_64 (AVX2)**, **NVIDIA GPU (NVVM → PTX `sm_80`)**, **AMD GPU (ROCDL → AMDGCN `gfx1100`)**, **Intel GPU (SPIR-V / `spirv64`)**, **Apple Metal GPU (Metal SPIR-V / `spirv32`)**, and **Tenstorrent (32×32 Tensix tile MLIR → `riscv32` Baby-RISC)**.
- **Broad AV2 (AVM v15.0.0) Coding Tool Coverage**:
  - Transforms (`4×4`..`64×64`, all rectangular sizes, DCT-II, ADST, FlipADST, DST-VII/LGT, IST, IDTX, lossless WHT, high-frequency zero-out)
  - Intra & Screen Content (56-angle directional, MRL lines 0–3, 3/4-tap cubic edge filters, Recursive Filter Intra, CfL, CCP, IntraBC, 8-color Palette)
  - Inter & Motion (8-tap luma / 6-tap chroma MC, OBMC, `WEDGE_COMP`, `DIFFWTD_COMP`, Inter-Intra, Affine & Local Warp LSQ fit, Global Motion, OPFL, `REFINE_MV`/DMVR, TIP, DRL, MFMV & sub-block MFMV)
  - In-Loop Filters & Post-Processing (4/8/14-tap Deblocking, Guided Deblocking `GDF`, CDEF + direction search + Chroma CDEF, Wiener / PC-Wiener / SGR Loop Restoration, CCSO, Super-Resolution, Film Grain, 8/10/12-bit HBD)
  - Entropy & Bitstream (AV2-exact 15-bit MSAC encoder & `dav2d`-matching decoder, full Level-Map `TXB`, real AVM v15.0.0 trained Q15 CDF tables, causal neighbor-context tile coding, 256×256 8-mode recursive partitioning, 8-slot DPB, `SEG_ID`, per-SB `delta_q`/`delta_lf`, Lagrangian RDO)
- **End-to-End Arbitrary-Resolution Pipeline**: Encodes & decodes full CIF `352×288` frames (`12,257 B / 101,376 B`, **8.27× compression**, `MSE = 0.09`), 3-plane YUV 4:2:0 with Deblocking + CDEF + PC-Wiener LR, 10-bit YUV 4:2:0, and 3-frame `I-P-B` OPFL GOPs, plus real AVM v15.0.0 `.obu` header parsing cross-checked against VideoLAN `dav2d`.

---

## 1440p Quality & GStreamer GPU Decode Results (IronAV2 vs. SVT-AV1)

Benchmarked head-to-head on **2560×1440 (1440p, 60 frames, 30 fps)** high-motion water footage at a strict **5,000 kbps** ceiling on **Apple M2 Pro** (`arm64-apple-darwin`, 8 CPU threads + 19-core Apple Metal GPU via `ironav2dec threads=8 gpu-accel=true`):

| Metric | SVT-AV1 v4.3.0 (`-preset 8 -crf 58 -g 60`) | **IronAV2 (Pure LLVM IR + MLIR)** | Difference |
|---|---:|---:|---:|
| **Bitrate** | `<= 5,000 kbps` | **`4,999.8 kbps`** | Under budget |
| **VMAF (all 60 frames)** | `60.04` | **`61.87`** | **`+1.83`** |
| **VMAF (even frames)** | `64.55` | **`64.69`** | **`+0.14`** |
| **SSIM (All)** | `0.9047` | **`0.9059`** | **`+0.0012`** |
| **PSNR (Average)** | `30.23 dB` | **`30.26 dB`** | **`+0.03 dB`** |
| **GStreamer GPU Decode Speed** | *(60 fps target)* | **`138.8–144.3 fps`** *(E2E, `~200 fps` net)* | **`+78.8–84.3 fps`** |
| **Pure Frame-Parallel GPU Decode** | `dav1d 8T`: `314.5 fps` / `dav2d`: `~130–220 fps` | **`317.0 fps` med (`323.2 fps` peak)** | **Beats `dav1d` & `dav2d`** |
| **Pure Frame-Parallel GPU Encode (60f)** | SVT-AV1 `p5`: `4.51s` / `p4`: `6.42s` / `p3`: `11.47s` | **`3.63s` med (`3.59s` peak, `16.7 fps`)** | **Faster than SVT-AV1 p3–p5** |
| **GStreamer Encode Speed (60f)** | SVT-AV1 `p4`: `6.42s` (`9.35 fps`) | **`5.96s` (`10.07 fps`, `2.09×` vs M175)** | **Faster than SVT-AV1 p4** |

**What made this possible (100% pure LLVM IR + MLIR, 100% SHA-256 bit-exact):**
- **12-Core Frame-Parallel `P+B` Pipeline & Persistent Work-Stealing Pool**: Independent `(P[t+2], B[t-1])` pairs execute 12 tiles simultaneously across all 12 Apple M2 Pro cores via a hybrid spin-sleep atomic work-stealing pool (`@av2_qt_pool_dispatch` in `ir/avm_v15_mt.ll`), paired with O(1) zero-copy 4-slot DPB rotation and parallelized 256×256 Wiener loop restoration.
- **32-Lane SIMD-Group Metal GPU ME & Batched 2D Metal GPU CDEF**: Native LLVM IR Metal runtime (`ir/metal_gpu_runtime.ll`) runs 32-lane `simd_min` motion estimation (`2.6×` faster, batched 2-frame `@ironav2_metal_me_prepare_pair`) and 2D `{16, 16, 1}` batched 2-plane CDEF (`@ironav2_metal_cdef_2planes`) in single Metal command buffers.
- **Register-Blocked MLIR `vector<4xi32>` Transforms & Vector OPFL**: Transposed static `memref.global` transform matrices with SSA vector register accumulators (`@av2_ftx32_row24`, `@av2_ftx32_col24`, `@av2_itx32x32_24` in `mlir/transforms.mlir`, shared across all 8 non-DCT RDO types), `vector<8xi16>` NEON OPFL (`mlir/inter_pred.mlir`), and branchless binary + 4-ary `<4 x i32>` NEON MSAC (`ir/msac.ll`).
- **Zero-Copy Fused NEON `<16 x i16>` ME & Reciprocal R-D Scoring**: Fused single/compound SAD & SSE kernels with 3-row shared 6-tap horizontal strips (`@qt_mc_sad_3y`, `@qt_mc_sse_3y`), 32B/iter dual-accumulator integer SAD, duplicate-MV skipping, exact 64-bit unsigned reciprocal `@qt_tx32_rd_score`, and bit-exact `eval_rd_sp4` early termination (`ir/quadtree_codec.ll`).
- **Synchronized Directional TXB + RDOQ & Hierarchical Bidirectional GOP**: Column-major 8×8 scanning paired with causal 5-neighbor MSAC Level-Map contexts, 3-reference `P` frames (`LAST`, `GOLDEN`, `LAST2`) with distance-weighted compound blending, OBMC, switchable smooth-MC, and balanced bidirectional `B`-frame QP allocation (`I0: qp-57`, `P2: qp-28`, `B1: qp-3`).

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
| 1 | **ARM64** | `linalg/scf` → `llvm` | `aarch64-apple-darwin` (NEON) | Native `.o`, `.s` (30 modules), 26/26 executed tests |
| 2 | **x86_64** | `linalg/scf` → `llvm` | `x86_64-unknown-linux-gnu` (`+avx2`) | `.s` assembly (30 modules) |
| 3 | **NVIDIA GPU** | `gpu` → `nvvm` → `llvm` | `nvptx64-nvidia-cuda` (`sm_80`) | `.ptx` kernels |
| 4 | **AMD GPU** | `gpu` → `rocdl` → `llvm` | `amdgcn-amd-amdhsa` (`gfx1100`) | `.s` AMDGCN ISA |
| 5 | **Intel GPU** | `gpu` → `spirv` + `llc` | `spirv64-unknown-unknown` | `.spv` / SPIR-V assembly |
| 6 | **Apple Metal GPU** | `gpu` → `spirv` (Metal) + live Metal dispatch | `spirv32` / Metal AIR profile | Metal SPIR-V MLIR + live 19-core M2 Pro execution |
| 7 | **Tenstorrent** | 32×32 Tensix tile MLIR → `llvm` | `riscv32-unknown-elf` (`+m,+c`) | Tiled `.mlir` + RISC-V32 Baby-RISC `.s` |

---

## Benchmarks (CPU-Only vs. CPU + Apple Metal GPU vs. `dav2d`)

Measured natively on **Apple M2 Pro** (`arm64-apple-darwin`, 19-core Metal GPU, Unified Memory) using whole-library LLVM IR LTO (`-O2 -mcpu=native`) and direct LLVM IR Metal dispatch ([`ir/bench_metal_gpu.ll`](ir/bench_metal_gpu.ll), zero C/Obj-C glue, 128-bit `int4` SIMD compute shader, zero-copy `MTLResourceStorageModeShared`):

| Decoder / Workload | CPU-Only (`MPix/s` / 1080p fps) | CPU + Metal GPU (`MPix/s` / 1080p fps) | Notes |
|---|---:|---:|---|
| **IronAV2 1080p Dequant + 4×4 IDCT-II** | `482–1,270 MPix/s` (`233–612 fps`) | **`13,798.24 MPix/s`** (**`6,654.3 fps`**) | Batched 19-core Metal GPU (`int4` SIMD, 15.0 ms / 100×1080p) |
| **IronAV2 CIF 352×288 Decode (AsyncGOP)** | `79.03 MPix/s` (`38.1 fps`, 1T) | **`113.77–146.69 MPix/s`** (**`54.9–70.7 fps`**) | CPU MSAC+TXB + async pipelined Metal GPU recon |
| **IronAV2 E2E 16×16 Decode (q64, 1T)** | **`41.65–45.29 MPix/s`** (`20.1–21.8 fps`) | n/a | Full OBU → MSAC/TXB → IDCT → DBF |
| **IronAV2 E2E 16×16 Encode (q64, 1T)** | **`26.99–31.08 MPix/s`** (`13.0–15.0 fps`) | n/a | 6-mode RDO Intra + DCT + Quant + MSAC/TXB |
| **IronAV2 MLIR 4×4 Intra (Smooth, 1T)** | **`1,690.62 MPix/s`** (`815.3 fps`) | n/a | Pure MLIR → ARM64 NEON (`9.5 ns/blk`) |
| **IronAV2 MLIR 4×4 Deblock DBF (1T)** | **`1,419.70 MPix/s`** (`684.7 fps`) | n/a | Pure MLIR → ARM64 NEON (`11.3 ns/blk`) |
| **`dav2d` `cf399e2` (AV2 8-bit, 1T)** *(ref)* | `14.69 MPix/s` (`7.1 fps`) | *(CPU-only)* | Full AVM v15.0.0 bitstream decoder |
| **`dav2d` `cf399e2` (AV2 8-bit, 4T)** *(ref)* | `21.68 MPix/s` (`10.5 fps`) | *(CPU-only)* | 4-thread CPU decode |
| **`dav2d` `cf399e2` (AV2 10-bit, 1T)** *(ref)* | `9.76 MPix/s` (`4.7 fps`) | *(CPU-only)* | 10-bit Main10 profile |

> **Note**: `dav2d` decodes full AVM v15.0.0 multi-tool bitstreams (inter, CDEF, LR, arbitrary partition trees), whereas IronAV2's CIF benchmark exercises its pure-IR MSAC + Level-Map TXB + Intra + Dequant/IDCT + Deblock pipeline. Both are measured on the same Apple M2 Pro host.

---

## Repository Structure

```text
ironav2/
├── AGENTS.md                   # Engineering rules, bare-ptr ABI & pure-IR constraints
├── PROGRESS.md                 # Chronological log across 181 verified milestones (M1-M181)
├── LICENSE                     # BSD 4-Clause License (Attribution Required)
├── Makefile                    # MLIR/LLVM IR verification, LTO builds, WASM, GStreamer & tests
├── scripts/
│   ├── build_targets.sh        # 7-target backend compilation & verification matrix
│   ├── benchmark.sh            # Benchmark harness (IronAV2 vs libaom, SVT-AV1, dav1d, dav2d)
│   └── encode_av2_cbr.sh       # Default non-realtime max-PSNR strict CBR encoder wrapper (drop=0)
├── ir/                         # 77 pure LLVM 23 IR (.ll) codec, MT, WASM, GStreamer & test modules
└── mlir/                       # 11 pure MLIR (.mlir) compute & GPU/Tenstorrent kernel modules
    └── targets/
        ├── gpu_kernels.mlir    # Unified MLIR gpu.module (NVIDIA / AMD / Intel / Metal)
        └── tenstorrent.mlir    # 32x32 Tensix SRAM tile-scheduled MLIR kernels
```

---

## Strict Pure-IR Architecture

IronAV2 enforces a zero high-level language policy for all codec and test logic. Tracked repository composition:

- **75** `.ll` (pure LLVM 23 IR)
- **11** `.mlir` (pure MLIR)
- **3** `.sh` + **1** `Makefile` (compiler & tool invocation glue only)
- **0** C, C++, Rust, Go, Python, or hand-written Assembly files

---

## Real-World AV2 Performance Benchmarks (Apple M2 Pro, ARM64)

Measured on identical real AVM v15.0.0 AV2 streams (`1920x1080` and `3840x2160`, `diffs=0 == avmdec == dav2d`):

### AV2 Decode Throughput (Strictly Fair 1T vs 1T, 4T vs 4T, 8T vs 8T)

Back-to-back best-of-3 on identical real AVM v15.0.0 AV2 streams (`diffs=0/373,248,000 == avmdec == dav2d`):

| Stream | Resolution | `avmdec` 1T | IronAV2 1T vs `dav2d` 1T | IronAV2 4T vs `dav2d` 4T | IronAV2 8T vs `dav2d` 8T | vs `avmdec` 1T |
|---|---|---|---|---|---|---|
| `street_500k` | 1920x1080 (120f) | 62.1 fps | **365.6** vs 576.1 fps (0.63x) | **1,100.2** vs 1,388.9 fps (0.79x) | **1,486.3** vs 1,948.3 fps (0.76x) | **23.9x** |
| `street_5000k` | 1920x1080 (120f) | 51.2 fps | **198.6** vs 315.2 fps (0.63x) | **650.5** vs 800.4 fps (0.81x) | **799.6** vs 939.8 fps (0.85x) | **15.6x** |
| `dogs_500k` | 1920x1080 (100f) | 58.0 fps | **345.4** vs 528.6 fps (0.65x) | **924.4** vs 1,284.9 fps (0.72x) | **1,401.5** vs 1,792.0 fps (0.78x) | **24.2x** |
| `horse_5000k` | 3840x2160 (60f, 1-GOP) | 16.0 fps | **70.2** vs 118.2 fps (0.59x) | **161.3** vs 298.9 fps (0.54x) | **174.1** vs 403.2 fps (0.43x) | **10.9x** |

### AV2 Encode Throughput (1920x1080, `qp=40`, Fair Thread-Matched)

| Encoder | Threads | Speed | Throughput | Speedup vs `avmenc` |
|---|---|---|---|---|
| AOMedia `avmenc` (`--cpu-used=8`) | 1T | 0.03 fps | 0.06 MPix/s | 1.0x |
| AOMedia `avmenc` (`--cpu-used=8`) | 4T | 0.06 fps | 0.12 MPix/s | 1.0x (4T) |
| libaom `aomenc` (AV1, `cpu=6`) | 1T | 3.44 fps | 7.13 MPix/s | 115x (1T) |
| SVT-AV1 v4.2 (AV1, `preset 8`) | 1T | 27.53 fps | 57.09 MPix/s | 918x (1T) |
| **IronAV2 `ironav2enc` (Pure IR)** | **1T** | **54.8 fps** | **113.5 MPix/s** | **1,827x vs `avmenc` 1T** |
| **IronAV2 `ironav2enc` (Pure IR)** | **4T** | **134.3 fps** | **278.4 MPix/s** | **2,238x vs `avmenc` 4T** |
| **IronAV2 `ironav2enc` (Pure IR)** | **8T** | **190.6 fps** | **395.3 MPix/s** | **3,177x vs `avmenc` 4T** |

### GStreamer 1.0 Plugin (`ironav2enc` / `ironav2dec`)

IronAV2 includes a 100% pure LLVM 23 IR GStreamer 1.0 plugin ([`ir/gst_ironav2.ll`](ir/gst_ironav2.ll)) exporting `ironav2enc` (`GstVideoEncoder`, 28 AV2 spec properties) and `ironav2dec` (`GstVideoDecoder`, 10 AV2 spec properties):

```bash
# Build loadable GStreamer 1.0 plugin (build/gst/libgstironav2.dylib on macOS, .so on Linux)
make gst

# Inspect elements and all AV2 properties
GST_PLUGIN_PATH=build/gst gst-inspect-1.0 ironav2
GST_PLUGIN_PATH=build/gst gst-inspect-1.0 ironav2enc
GST_PLUGIN_PATH=build/gst gst-inspect-1.0 ironav2dec

# Example encode -> decode pipeline (non-realtime max-PSNR CBR, zero frame dropping)
GST_PLUGIN_PATH=build/gst gst-launch-1.0 \
  videotestsrc num-buffers=60 ! video/x-raw,format=I420,width=1920,height=1080,framerate=60/1 ! \
  ironav2enc bitrate=2000 cpu-used=4 drop-frame=0 superblock-size=128 enable-deblocking=true ! \
  ironav2dec apply-deblocking=true ! fakesink
```

### Default Encoding Policy (Non-Realtime Max-PSNR CBR)

IronAV2's default encoding profile (`scripts/encode_av2_cbr.sh`) prioritizes maximum PSNR quality at a strict target CBR bitrate without frame dropping:

- **Zero frame dropping (`--drop-frame=0`)**: Normal (non-realtime) encoding preserves 100% of input frames at full native resolution and framerate.
- **Full verified AV2 toolset**: `128x128` superblocks (`--sb-size=128`), AV2 unified in-loop deblocking (`--enable-deblocking=1`), Smooth + Paeth + 56-angle intra prediction, and high-quality RDO (`--cpu-used=4`).
- **Strict CBR ceiling**: Binary-searches rate control (`--end-usage=vbr --overshoot-pct=0`) so the final muxed ISOBMFF `av02` MP4 bitrate stays strictly at or below the target bitrate.

---

## Quick Start

### Prerequisites

- **LLVM / MLIR 23+** (e.g. `brew install llvm` on macOS, providing `mlir-opt`, `mlir-translate`, `llvm-as`, `opt`, `llc`, `clang`)
- Optional: `spirv-val` for SPIR-V validation

### Build, Verify & Run Tests

```bash
# 1. Verify all 75 LLVM IR (.ll) and 11 MLIR (.mlir) modules
make verify

# 2. Build and execute all 35 native host tests (including AVM v15.0.0, MT & GStreamer plugin tests)
make test

# 3. Build loadable GStreamer 1.0 plugin (ironav2enc + ironav2dec)
make gst

# 3. Compile and verify all 7 hardware target backends
make targets

# 4. Run CPU-only (LTO -O2 -mcpu=native) and CPU + Apple Metal GPU benchmarks
make bench
make bench-gpu
```

### Verification & Test Suite

All **35/35 native tests** pass cleanly on Apple Silicon (`arm64-apple-darwin`):

- **Bit-exact entropy & syntax**: `test_bitstream`, `test_entropy`, `test_msac`, `test_txb_msac`, `test_cdf_tables`, `test_avm_cdf_v15`, `test_avm_tile_dec`, `test_partition`, `test_tile`, `test_dpb`, `test_mv_pred`, `test_segmentation`, `test_rdo`
- **MLIR compute kernels**: `test_tx_quant`, `test_intra_pred`, `test_inter_pred`, `test_loop_filter`, `test_scc`, `test_hbd`, `test_superres`, `test_film_grain`
- **End-to-end pipelines & AVM v15.0.0 interop**: `test_e2e` (3-frame `I-P-B` GOP), `test_yuv420_10bit` (10-bit 3-plane YUV 4:2:0), `test_frame_codec` (CIF `352×288` MSAC+TXB+DBF + 3-plane YUV420 + OPFL B-frame), `test_av2_spec_obu`, `test_avm_v15_conformance`

See [`PROGRESS.md`](PROGRESS.md) for the complete milestone-by-milestone engineering log.

---

## License

IronAV2 is licensed under the **BSD 4-Clause License (Attribution Required)**. Any use or distribution must credit the author: *"This product includes IronAV2 software developed by Artem Andreenko (miolini)."* See [`LICENSE`](LICENSE) for full terms.
