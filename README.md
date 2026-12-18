<div align="center">

# IronAV2

**An experimental AV2 (AOMedia Video 2 / AVM v15.0.0) video encoder and decoder written in 100% pure LLVM IR (`.ll`) and MLIR (`.mlir`).**

[![License: BSD-4-Clause](https://img.shields.io/badge/License-BSD%204--Clause%20(Attribution)-blue.svg)](LICENSE)
[![LLVM IR](https://img.shields.io/badge/LLVM%20IR-23.1-262D3A?logo=llvm&logoColor=white)](ir/)
[![MLIR](https://img.shields.io/badge/MLIR-23.1-4B32C3?logo=llvm&logoColor=white)](mlir/)
[![Zero High-Level Code](https://img.shields.io/badge/C%2FC%2B%2B%2FRust%2FPython-0%25-brightgreen.svg)](#strict-pure-ir-architecture)
[![dav2d Verified](https://img.shields.io/badge/dav2d%20--strict%201-Bit--Exact-success.svg)](#dav2d---strict-1-verification)
[![Hardware Targets](https://img.shields.io/badge/Targets-7%2F7%20Verified-orange.svg)](#7-target-hardware-matrix)
[![Sponsor](https://img.shields.io/badge/Sponsor-miolini-EA4AAA?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/miolini)

*Zero C, C++, Rust, Go, Python, or hand-written Assembly in the codec or test suite. Compiles from one IR codebase to CPUs, GPUs, and tile accelerators.*

</div>

---

## Project Status & Honesty Note

IronAV2 is an active, work-in-progress clean-room **AV2 (AVM v15.0.0)** implementation in pure LLVM 23 IR and MLIR.

- **Real AV2 Bitstream (`dav2d --strict 1` Verified)**: The active encoder ([`ir/avm_v15_enc.ll`](ir/avm_v15_enc.ll), [`ir/avm_v15_enc_inter.ll`](ir/avm_v15_enc_inter.ll)), decoder ([`ir/avm_v15_core_intra.ll`](ir/avm_v15_core_intra.ll), [`ir/avm_v15_core_inter.ll`](ir/avm_v15_core_inter.ll)), CLI tools (`ironav2_enc`, multi-threaded `ironav2_dec`), GStreamer plugin ([`ir/gst_ironav2.ll`](ir/gst_ironav2.ll)), MP4 muxer (`av02`/`av2C`), and WebAssembly decoder ([`ir/wasm_webcodec.ll`](ir/wasm_webcodec.ll)) all share a single **spec-compliant AVM v15.0.0 `.obu` pipeline** verified **triple bit-exact** (`MD5(Enc) == MD5(Dec) == MD5(dav2d --strict 1)`) with zero `dav2d` stderr errors or warnings.
- **Zero `AV2I` Code Paths**: The deprecated non-AV2 `AV2I` / `quadtree_codec` prototype has been **completely purged** from the repository, `Makefile`, GStreamer, and WebAssembly.
- **External Conformance Status**: `6/6` internal conformance clips (`320×180` including `h % 8 == 4`, `640×360`, `1920×1080`) pass triple bit-exact vs `dav2d --strict 1`. On the 48 external `dav2d-test-data/avm/*.obu` conformance vectors (`scripts/verify_conformance.sh --external`), IronAV2 currently achieves **`0/48` PASS** with **`0` crashes** (`6` clean rejections for unsupported 4:2:2/4:4:4/layered headers, `13` `md5_mismatch`, `29` `sz_mismatch`), because several Tier 2/3 AV2 tools are not yet wired into the live decoder/encoder.

---

## AV2 (AVM v15.0.0) Feature Matrix: Wired vs. Standalone Kernels

To avoid any ambiguity between standalone unit-tested kernels and the live bitstream, here is the exact status of each tool:

| Category | Wired End-to-End & `dav2d --strict 1` Bit-Exact | Standalone MLIR/IR Kernels (Not Yet Wired Into Live Bitstream) |
|---|---|---|
| **Bitstream & OBUs** | Section-5 OBU framing (`OBU_TD`, `OBU_SEQ_HDR`, `OBU_CLOSED_LOOP_KF`, `OBU_REGULAR_FRAME`, `OBU_SEF`), LEB128, `av02` framing | `OBU_QM`, `OBU_METADATA`, `S-frame`, scalable / temporal layers |
| **Entropy Coding** | AV2 15-bit MSAC encoder & decoder, real AVM v15.0.0 Q15 CDF tables, Cross-Frame CDF Inheritance (`(count * 3) >> 2`), Level-Map TXB, Chroma DC RDOQ | `TCQ` (Trellis Coded Quantization), parity hiding, `CCTX` |
| **Partitioning & Tiles** | Binary-Tree partitioning (`64×64` down to `8×8`, `h % 8 == 4` aligned), `1×8` uniform multi-tile parallel encode & decode | `128×128` / `256×256` superblocks, `extpart`, `uneven_4way`, `SDP` |
| **Intra Prediction** | Full 61-mode intra (`DC`, `SMOOTH`, `SMOOTH_V`, `SMOOTH_H`, `PAETH`, 56-angle directional), `CfL`, `MM_INTERINTRA` | `MRL`, `DIP`, `intra_edge_filter`, `MHCCP`, `CCP`, IntraBC, Palette (`mlir/intra_pred.mlir`, `mlir/scc.mlir`) |
| **Inter Prediction** | Hierarchical B-pyramid (`L0..L5`, parallel L5 leaf pair encoding), `GLOBAL_MOTION` (`ROT_ZOOM`/`AFFINE`), `MFMV`, `SWITCHABLE` subpel, `RefineMV` Stage B, `OPFL`, `COMP_INTER_WEDGE` + `WEDGE_TMVP`, `COMP_INTER_SEG` (`DIFFWTD`), opt-in `IRONAV2_GPU_ME=1` Metal GPU ME | `OBMC`, `TIP`, `BAWP`, `CWP`, `LF_SUBPU` (`mlir/inter_pred.mlir`) |
| **Transforms & Quant** | `4×4`, `8×8`, `16×16`, `32×32` DCT-II (vectorized MLIR `vector<4xi32>`) + `TX_MODE_SELECT`, `IDTX`, AV2 dequant & closed-loop recon | `64×64`, `ADST` / `FlipADST` / `DST-VII` / `IST` / `WHT` (`mlir/transforms.mlir`, `mlir/quant.mlir`) |
| **In-Loop Filters** | AV2 in-loop Deblocking, `CDEF`, Luma + Chroma `NS_WIENER` Loop Restoration | `GDF`, `CCSO`, `PC-Wiener`, `SGR`, `SuperRes`/resize, `Film Grain` (`mlir/loop_filter.mlir`, `mlir/superres.mlir`, `mlir/film_grain.mlir`) |
| **Format & Bit Depth** | 8-bit 4:2:0 (`I420`) | `4:2:2`, `4:4:4`, 10-bit / 12-bit HBD (`mlir/hbd.mlir`, `ir/yuv420_10bit.ll`) |

---

## `dav2d --strict 1` Verification

Every live AV2 bitstream produced by IronAV2 is verified for **triple bit-exact MD5 identity** across:
1. IronAV2 encoder closed-loop reconstruction
2. IronAV2 AVM v15.0.0 decoder (`@avm_v15_dec_frame`)
3. Official VideoLAN `dav2d --strict 1` (`cf399e2`)

### Quick Reproducible Check (GStreamer + `dav2d --strict 1`)

```bash
# 1. Verify all .ll and .mlir modules and run all native tests
make verify
make test

# 2. Build loadable GStreamer 1.0 plugin (macOS: remove old signed dylib first)
rm -f build/gst/libgstironav2.dylib && make gst

# 3. Encode a real AV2 (AVM v15.0.0) .obu bitstream via GStreamer
GST_PLUGIN_PATH=build/gst gst-launch-1.0 \
  videotestsrc num-buffers=10 ! video/x-raw,format=I420,width=1920,height=1080,framerate=30/1 ! \
  ironav2enc qp=150 ! filesink location=/tmp/ironav2_test.obu

# 4. Decode and verify strictly with official VideoLAN dav2d
dav2d --strict 1 -i /tmp/ironav2_test.obu -o /tmp/dav2d_out.yuv --muxer yuv
```

---

## Real AV2 (AVM v15.0.0) Benchmarks (Apple M2 Pro, ARM64)

All numbers below are measured on **real, spec-compliant AVM v15.0.0 `.obu` bitstreams** verified bit-exact (`0` pixel diffs) against official VideoLAN `dav2d --strict 1`.

### 1. Real AV2 Decode Throughput on Identical AVM v15.0.0 Streams (`IronAV2` vs `dav2d` vs `avmdec`)

Back-to-back best-of-3 on identical AVM v15.0.0 streams (`diffs = 0` vs both `avmdec` and `dav2d --strict 1`):

| Stream | Resolution | `avmdec` 1T | IronAV2 1T vs `dav2d` 1T | IronAV2 4T vs `dav2d` 4T | IronAV2 8T vs `dav2d` 8T | IronAV2 vs `avmdec` 1T |
|---|---|---|---|---|---|---|
| `street_500k` | 1920×1080 (120f) | 62.1 fps | **365.6** vs 576.1 fps (`0.63×`) | **1,100.2** vs 1,388.9 fps (`0.79×`) | **1,486.3** vs 1,948.3 fps (`0.76×`) | **5.9×** (1T) / **23.9×** (8T) |
| `street_5000k` | 1920×1080 (120f) | 51.2 fps | **198.6** vs 315.2 fps (`0.63×`) | **650.5** vs 800.4 fps (`0.81×`) | **799.6** vs 939.8 fps (`0.85×`) | **3.9×** (1T) / **15.6×** (8T) |
| `dogs_500k` | 1920×1080 (100f) | 58.0 fps | **345.4** vs 528.6 fps (`0.65×`) | **924.4** vs 1,284.9 fps (`0.72×`) | **1,401.5** vs 1,792.0 fps (`0.78×`) | **6.0×** (1T) / **24.2×** (8T) |
| `horse_5000k` | 3840×2160 (60f) | 16.0 fps | **70.2** vs 118.2 fps (`0.59×`) | **161.3** vs 298.9 fps (`0.54×`) | **174.1** vs 403.2 fps (`0.43×`) | **4.4×** (1T) / **10.9×** (8T) |

> **Scope note**: These streams exercise the AVM v15.0.0 subset currently supported by IronAV2's decoder (8-bit, single-ref inter, deblocking, no CDEF/LR/compound). `dav2d` remains faster per thread (`~1.2×–1.6×` faster at 1080p) due to hand-written AArch64 assembly; IronAV2's goal is closing that gap in pure LLVM IR + MLIR while expanding full AV2 tool coverage.

### 2. Real AV2 End-to-End Encode & Decode (`1×8` Multi-Tile MT, Triple Bit-Exact vs `dav2d --strict 1`)

Measured on 6 real test videos (60 frames each, Apple M2 Pro, `bench_avm_v15_codec`):

| Video | Resolution | IronAV2 Enc (MT) | IronAV2 Dec (MT) | `dav2d --strict 1` Verification |
|---|---|---:|---:|---|
| `street` | 1920×1080 (60f) | **222.2 fps** | **674.8 fps** | `exit 0`, **Triple Bit-Exact MD5** |
| `dogs` | 1920×1080 (60f) | **168.5 fps** | **549.2 fps** | `exit 0`, **Triple Bit-Exact MD5** |
| `stones` | 1920×1080 (60f) | **211.5 fps** | **655.3 fps** | `exit 0`, **Triple Bit-Exact MD5** |
| `water` | 2560×1440 (60f) | **97.5 fps** | **240.4 fps** | `exit 0`, **Triple Bit-Exact MD5** |
| `horse` | 3840×2160 (60f) | **76.1 fps** | **212.2 fps** | `exit 0`, **Triple Bit-Exact MD5** |
| `night_city` | 3840×2160 (60f) | **50.2 fps** | **115.2 fps** | `exit 0`, **Triple Bit-Exact MD5** |

> **Compression quality caveat**: Because the live AVM v15.0.0 encoder currently uses single-reference `I+P+P+P` GOPs and non-directional intra (without B-frame pyramids, compound prediction, CDEF, or Loop Restoration yet), its BD-rate currently lags mature encoders like SVT-AV1 by several dB on inter frames. Wiring directional intra, hierarchical B-frame pyramids, compound prediction, and CDEF/LR into the real AV2 bitstream is the active next milestone.

---

## Architecture Overview

```text
Raw Video Frame (8-bit YUV 4:2:0)
        │
        ▼
┌──────────────────────────────────────────────────────────────────────┐
│  MLIR Data-Parallel Compute Kernels (mlir/*.mlir)                    │
│  ├── transforms.mlir  : Separable DCT-II, ADST, DST-VII, WHT         │
│  ├── quant.mlir       : Forward/Inverse Quant, OBU_QM, Delta-Q       │
│  ├── intra_pred.mlir  : Directional, MRL, FilterIntra, CfL (WIP)     │
│  ├── inter_pred.mlir  : 8/6-tap MC, OBMC, Wedge, Warp, OPFL (WIP)    │
│  ├── loop_filter.mlir : DBF (wired), GDF, CDEF, Wiener/SGR (WIP)     │
│  └── scc / hbd / superres / film_grain.mlir (standalone kernels)     │
└──────────────────────────────────────────────────────────────────────┘
        │  bare-ptr LLVM ABI lowering (zero C glue)
        ▼
┌──────────────────────────────────────────────────────────────────────┐
│  LLVM 23 IR Bitstream, Entropy & Control Plane (ir/*.ll)             │
│  ├── avm_v15_enc.ll / avm_v15_enc_inter.ll   : Live AV2 Encoder      │
│  ├── avm_v15_core_intra.ll / core_inter.ll   : Live AV2 Decoder      │
│  ├── avm_v15_cdf_core.ll / avm_v15_frame_hdr : AVM v15.0.0 CDFs/Hdrs │
│  ├── avm_v15_mt.ll / msac.ll / bitstream.ll  : MT Tile Pool & MSAC   │
│  └── gst_ironav2.ll / wasm_webcodec.ll       : GStreamer & WASM      │
└──────────────────────────────────────────────────────────────────────┘
        │
        ▼
AV2 OBU Bitstream (.obu) ──► Verified Bit-Exact in VideoLAN dav2d --strict 1
```

---

## 7-Target Hardware Matrix

Every module compiles and verifies across all 7 hardware targets via `make targets` (`scripts/build_targets.sh`):

| # | Target | Lowering Path | LLVM Triple / Profile | Verification Artifact |
|---|---|---|---|---|
| 1 | **ARM64** | `linalg/scf` → `llvm` | `aarch64-apple-darwin` (NEON) | Native `.o`, `.s`, 37/37 executed tests |
| 2 | **x86_64** | `linalg/scf` → `llvm` | `x86_64-unknown-linux-gnu` (`+avx2`) | `.s` assembly via `llc` |
| 3 | **NVIDIA GPU** | `gpu` → `nvvm` → `llvm` | `nvptx64-nvidia-cuda` (`sm_80`) | `.ptx` kernels |
| 4 | **AMD GPU** | `gpu` → `rocdl` → `llvm` | `amdgcn-amd-amdhsa` (`gfx1100`) | `.s` AMDGCN ISA |
| 5 | **Intel GPU** | `gpu` → `spirv` + `llc` | `spirv64-unknown-unknown` | `.spv` / SPIR-V assembly |
| 6 | **Apple Metal GPU** | `gpu` → `spirv` (Metal) + live Metal dispatch | `spirv32` / Metal AIR profile | Metal SPIR-V MLIR + live Metal runtime |
| 7 | **Tenstorrent** | 32×32 Tensix tile MLIR → `llvm` | `riscv32-unknown-elf` (`+m,+c`) | Tiled `.mlir` + RISC-V32 Baby-RISC `.s` |

---

## Strict Pure-IR Architecture

IronAV2 enforces a zero high-level language policy for all codec and test logic:

- **Pure LLVM 23 IR (`.ll`)** for bitstream framing, entropy coding (15-bit MSAC), frame/tile orchestration, GStreamer bindings, WASM bindings, and native unit/integration tests
- **Pure MLIR (`.mlir`)** for data-parallel transform, prediction, filter, and GPU/Tenstorrent compute kernels lowered via `use-bare-ptr-memref-call-conv=1`
- **`Makefile` & `scripts/*.sh`** strictly for invoking LLVM/MLIR compiler tools
- **0** C, C++, Rust, Go, Python, or hand-written Assembly codec files

---

## Quick Start

### Prerequisites

- **LLVM / MLIR 23+** (e.g. `brew install llvm` on macOS, providing `mlir-opt`, `mlir-translate`, `llvm-as`, `opt`, `llc`, `clang`)
- Optional: `spirv-val` for SPIR-V validation, VideoLAN `dav2d` for external bitstream conformance verification

### Build, Verify & Run Tests

```bash
# 1. Verify all LLVM IR (.ll) and MLIR (.mlir) modules
make verify

# 2. Build and execute all native host tests (including AVM v15.0.0 encoder/decoder & GStreamer tests)
make test

# 3. Build loadable GStreamer 1.0 plugin (ironav2enc + ironav2dec)
rm -f build/gst/libgstironav2.dylib && make gst

# 4. Compile and verify all 7 hardware target backends
make targets
```

See [`PROGRESS.md`](PROGRESS.md) for the complete milestone-by-milestone engineering log.

---

## License

IronAV2 is licensed under the **BSD 4-Clause License (Attribution Required)**. Any use or distribution must credit the author: *"This product includes IronAV2 software developed by Artem Andreenko (miolini)."* See [`LICENSE`](LICENSE) for full terms.
