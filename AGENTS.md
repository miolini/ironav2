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

### Strict AV2 Specification & Bitstream Conformance Rules
1. **Normative Ground Truth Hierarchy**:
   - **Primary Normative Source**: The official AV2 Specification (`docs/av2.pdf`) and official precomputed normative tables (`docs/all_tables.h`) aligned to the **AV2 (AVM v15.0.0)** bitstream specification.
   - **Independent Reference Oracles (Read-Only)**: Official VideoLAN `dav2d --strict 1` (and `avmdec` when available) serve as the non-negotiable external conformance oracles. Reference decoders and conformance vectors MUST NEVER be modified, patched, or weakened.
2. **Zero-Tolerance "Exact Bitstream, Never Similar" Rule**:
   - IronAV2's encoder, decoder, GStreamer plugin, MP4 muxer (`av02`/`av2C`), WebAssembly decoder, and benchmarks MUST emit and consume **exact, strictly valid AV2 (AVM v15.0.0) OBU bitstreams** with **zero spec violations**.
   - An "AV2-like" approximation, off-by-1 pixel, 1-LSB rounding shortcut, approximate CDF table, simplified filter tap, omitted syntax element, or a self-consistent encoder/decoder pair that disagrees with `dav2d --strict 1` is a **hard failure** and MUST NOT be merged, committed, benchmarked, or reported as passing.
   - Custom bitstreams, non-standard headers, non-spec shortcuts, and the deprecated `AV2I` prototype are strictly forbidden in all live pipelines, benchmarks, demos, and claims.
3. **Mandatory Triple Bit-Exact + Zero-Error + Full-Frame-Count Conformance Gate**:
   - Every encoded `.obu` / `av02` bitstream MUST pass ALL of the following simultaneously:
     1. **Clean strict decode**: `dav2d --strict 1` exits `0` AND emits **zero errors and zero warnings** on stderr (stderr MUST be checked explicitly, because `dav2d` can log `Error decoding frame` / `Error parsing frame header` and drop frames while still exiting `0`).
     2. **Exact decoded output size & frame count**: `dav2d` decoded YUV byte size MUST exactly equal the expected size for all `N` frames (`W * H * 3 / 2 * N` for 8-bit 4:2:0, or exact format equivalent) — zero silently dropped or skipped frames.
     3. **Triple MD5 identity**:
        - `MD5(IronAV2 encoder reconstruction) == MD5(IronAV2 decoder output)` (`BitExactDiff=0`)
        - `MD5(IronAV2 decoder output) == MD5(dav2d --strict 1 output)`
        - `BitExactDiff=0` alone only proves internal self-consistency; it NEVER proves AV2 spec conformance.
     4. **Bidirectional Decoder Interoperability**: Whenever implementing or modifying decoder tools, also verify that IronAV2's decoder produces 100% identical YUV MD5 on externally generated spec-compliant AV2 bitstreams (e.g., `avmenc` or official AV2 conformance vectors when available), not only streams produced by IronAV2's own encoder.
     5. **Like-for-Like Benchmarks Only**: Speed, bitrate, and quality (PSNR/SSIM/VMAF/BD-rate) benchmarks MUST only be measured on bitstreams that pass checks 1–3 above, comparing like-for-like against reference encoders (`SVT-AV1`) and decoders (`dav2d`, `avmdec`) on the exact same streams.
4. **Honest Feature Accounting & Downstream Parity**:
   - Always distinguish explicitly between: (a) **Live Verified** (wired end-to-end, actively emitted, triple bit-exact vs `dav2d --strict 1`), (b) **Decoder-Only Verified**, and (c) **Standalone Kernel Only (Not Wired)**.
   - Never claim a tool is supported or active in the live codec until it is wired end-to-end, actively triggered in encoded output, and verified bit-exact against `dav2d --strict 1`.
   - GStreamer (`ir/gst_ironav2.ll`), MP4 muxing (`av02`/`av2C`), and WebAssembly (`ir/wasm_webcodec.ll`) MUST share the exact same `dav2d --strict 1`-verified AV2 bitstream pipeline.

---

## 2. Strict AV2 Normative Development Process

Every codec feature, syntax element, entropy context, transform, predictor, filter, or bug fix MUST follow this 6-stage engineering gate in order:

1. **Stage 1 — Spec & Reference Audit (Before Writing Code)**:
   - Verify exact normative syntax, context derivation, probability/CDF update rules (e.g., `PARA(a,b,c)`: `nsyms <= 3` uses `(a+0, b+1, c+2)` while `nsyms >= 4` uses `(a+1, b+2, c+3)`, and `32768 - val` Q15 representation), fixed-point rounding/clipping, and sequence/frame header gating in `docs/av2.pdf`, `docs/all_tables.h`, and the read-only `dav2d` reference source before authoring any `.ll`/`.mlir` changes.
   - Audit every coupled state boundary up front: `%AvmCoreCtx` / `%AvmInterCtx` struct layouts, CDF init/reset, tile worker context cloning, DPB slot CDF save/restore, inter-frame CDF snapshot `memcpy` byte counts, `mi_grid` / `rmv_grid` / temporal MV buffers, and zero-libc WASM compatibility (`ir/avm_v15_recon_txfm.ll`, `ir/avm_v15_core_inter.ll`).
2. **Stage 2 — Exact Normative Tables & Integer Arithmetic**:
   - Embed exact normative tables from `docs/all_tables.h` / AV2 spec; never approximate constants or replace normative integer/fixed-point operations with floating-point approximations.
   - Update all CDF struct fields, initializers, resets, clones, DPB save/load, and snapshot byte sizes atomically in the same change so no CDF bytes are ever truncated or left uninitialized.
3. **Stage 3 — Symmetrical Normative Implementation (Decoder-First or Paired)**:
   - Author the normative decoder path first (or symmetrically with the encoder) in pure LLVM IR / MLIR so every syntax branch, context index, CDF update, and pixel reconstruction rule matches the spec bit-for-bit.
   - Keep encoder RDO heuristics strictly decoupled from normative reconstruction/signaling: encoder mode/partition choices may be heuristic/fast, but the written bitstream syntax, entropy coding, and reconstructed reference pixels MUST be 100% normative.
4. **Stage 4 — Positive Exercise Verification (No Dead/Gated-Off Code)**:
   - Prove the new syntax element or coding tool is actually emitted in encoded bitstreams (not silently gated off by sequence/frame header flags or unreachable RDO paths) before declaring it verified.
5. **Stage 5 — Multi-Case Conformance Verification**:
   - Verify triple bit-exact MD5 (`Enc == Dec == dav2d --strict 1`), zero `dav2d` stderr errors/warnings, and exact decoded frame count across:
     - Keyframes (I), single-ref inter (P), and hierarchical compound bi-pred (B) frames with CDF persistence (`use_prev_cdf = 1`).
     - Multi-tile layouts and non-multiple-of-64 frame dimensions (e.g., `1920x1080`, where `1080 % 64 != 0`).
     - Multiple diverse test sequences (low/high motion, texture, dark/bright) plus `make verify` and `make test`.
6. **Stage 6 — Deterministic Divergence Bisection Protocol**:
   - On ANY mismatch, error, or dropped frame vs `dav2d --strict 1`, **STOP adding features** and bisect deterministically:
     1. Run `dav2d --strict 1 --threads 1` and inspect stderr/stdout for the exact failing header field, OBU, or tile.
     2. Compare per-frame MD5s and output byte lengths to isolate the first diverging frame.
     3. Compare MSAC range trace (`r=`) and block-level syntax/pixel coordinates `(x, y)` to find the exact first diverging symbol or pixel.
     4. Fix the root normative discrepancy — never mask it by disabling the tool, relaxing `--strict 1`, or adjusting unrelated encoder thresholds.

---

## 3. Target Hardware Matrix (7 Required Backends)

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

## 4. Repository Architecture

```
ironav2/
├── AGENTS.md                 # This file: architecture & engineering rules
├── README.md                 # Project overview, design, build & test guide
├── PROGRESS.md               # Chronological task & verification log
├── Makefile                  # Top-level build, LTO, verify, cross-compile, benchmark & test runner
├── scripts/
│   ├── build_targets.sh      # 7-target lowering & verification driver
│   └── benchmark.sh          # Reference codec & IronAV2 benchmark runner
├── ir/                       # 47 pure LLVM 23 IR (.ll) scalar, entropy, orchestration & test modules
│   ├── bitstream.ll          # Bit-level reader/writer, LEB128, UVLC, su(), ns()
│   ├── obu.ll / av2_spec_obu.ll / avm_v15_seq_fh.ll  # AV2 / AVM v15.0.0 OBU, Seq & Frame headers
│   ├── entropy.ll / msac.ll / txb_msac.ll            # AV2-exact 15-bit MSAC & Level-Map TXB
│   ├── cdf_tables.ll / avm_cdf_v15.ll / avm_tile_dec.ll # Trained Q15 CDFs & causal tile codec
│   ├── partition.ll / tile.ll / dpb.ll / mv_pred.ll / segmentation.ll / rdo.ll
│   ├── codec_pipeline.ll / frame_codec.ll / yuv420_10bit.ll # End-to-end 8/10-bit frame & GOP codecs
│   ├── bench_ironav2.ll / bench_metal_gpu.ll         # Pure LLVM IR CPU & Apple Metal GPU benchmarks
│   └── test_*.ll (26 files)                          # Native LLVM IR unit & integration test suite
├── mlir/                     # 11 pure MLIR (.mlir) compute & accelerator kernel modules
│   ├── transforms.mlir       # AV2 2D separable DCT-II, ADST, FlipADST, DST-VII, IST, IDTX, WHT (4x4..64x64)
│   ├── quant.mlir            # Forward/inverse quantization, OBU_QM, Delta-Q
│   ├── intra_pred.mlir       # AV2 Intra Prediction (56-angle, MRL, cubic edge, FilterIntra, CfL, CCP)
│   ├── inter_pred.mlir       # AV2 Inter Prediction (8/6-tap MC, OBMC, Wedge, Warp LSQ, OPFL, TIP)
│   ├── loop_filter.mlir      # AV2 In-Loop Filters (4/8/14-tap DBF, GDF, CDEF, Wiener/PC-Wiener/SGR, CCSO)
│   ├── scc.mlir / hbd.mlir / superres.mlir / film_grain.mlir # SCC, 10/12-bit HBD, SuperRes, Film Grain
│   └── targets/              # Target-specific GPU & accelerator lowering wrappers
│       ├── gpu_kernels.mlir  # Unified MLIR `gpu.module` kernels (NVIDIA/AMD/Intel/Metal)
│       └── tenstorrent.mlir  # Tenstorrent 32x32 Tensix tile-partitioned MLIR kernels
└── build/                    # Generated IR, bitcode, LTO objects, PTX, AMDGCN, SPIR-V, binaries (gitignored)
```

---

## 5. LLVM IR & MLIR Coding Conventions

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

## 6. Workflow & Git Commit Discipline

After **every small task** (never commit unverified or `dav2d --strict 1`-failing code):
1. Run verification (`make verify` / `make test`) to confirm zero IR/MLIR or unit-test regressions.
2. For any codec/bitstream change, run the full **Mandatory Triple Bit-Exact Conformance Gate**: confirm `dav2d --strict 1` exits `0` with zero stderr errors/warnings, exact decoded frame count/size, and `MD5(Enc) == MD5(Dec) == MD5(dav2d --strict 1)` across multi-frame test clips.
3. Update `PROGRESS.md` with:
   - Completed task description and whether the feature is **Live Verified**, **Decoder-Only Verified**, or **Standalone Kernel Only**
   - Files created/modified
   - Exact verification commands (`make verify`, `make test`, `dav2d --strict 1`), frame count, and MD5/bit-exact pass/fail results
   - Next planned milestone
4. Create a **git commit with a long, detailed commit message**:
   - Concise subject line (`<scope>: <summary>`)
   - Multi-paragraph body explaining:
     - Architectural design and AV2 specification alignment
     - Pure LLVM IR / MLIR implementation details and lowering passes
     - Multi-target compilation, `dav2d --strict 1` conformance, & native test verification results
     - Updated progress status

---

## 7. Local Toolchain, macOS Build Guardrails & Reference Data

- **LLVM 23 Binary Path**: Always invoke Homebrew LLVM 23 explicitly via `/opt/homebrew/opt/llvm/bin/llvm-as` (and sibling tools in `/opt/homebrew/opt/llvm/bin/`) rather than relying on bare `llvm-as` on `PATH`.
- **Single-Threaded Make & Native CPU Tuning**: Run `make` single-threaded (never `-j` on macOS Make 3.81) and pass `-mcpu=native` when invoking `llc` for host benchmarks.
- **macOS ARM64 GStreamer Plugin Rebuild**: Always run `rm -f build/gst/libgstironav2.dylib` **before** `make gst`. Overwriting an existing signed `.dylib` in place triggers macOS AMFI codesign cache invalidation (`Killed: 9` / exit 137) at runtime.
- **Zero-libc WASM Constraint**: `ir/avm_v15_recon_txfm.ll` and `ir/avm_v15_core_inter.ll` are linked into `ironav2.wasm` (`make wasm`) and MUST remain 100% zero-libc / zero-pthread.
- **Real GPU / MLIR Execution**: When testing or benchmarking GStreamer decode/encode with GPU acceleration (`ironav2dec threads=8 gpu-accel=true`), verify that the MLIR / Apple Metal GPU compute path is actively invoked rather than silently falling back to CPU-only execution.
- **Official AV2 Spec Reference Data**: Precomputed AV2 Spec v1.0.0 tables (`docs/all_tables.h`, 245 tables) and the specification PDF (`docs/av2.pdf`) are available locally in `docs/` and may be referenced or embedded into `.ll` / `.mlir` modules.
- **Diagnostic Scripts & Temp Cleanup**: Host `python3` does not have `numpy` installed; write any one-off diagnostic scripts (in scratch only — never codec code) using pure Python stdlib, and delete temporary `.yuv` dumps immediately after computing MD5/metrics.
