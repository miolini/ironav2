---
name: ironav2-gst-benchmark
description: >-
  Run bitrate-matched GStreamer 1440p encode/decode quality and GPU FPS benchmarks
  for IronAV2 against SVT-AV1, and apply empirical AV2 LLVM IR / MLIR tuning guardrails
  to avoid known VMAF, PSNR, SSIM, and decode-speed regressions. Use when optimizing
  IronAV2 compression quality, tuning rate-distortion or loop filters, or verifying
  GStreamer GPU decode FPS.
---

# IronAV2 GStreamer Quality & Performance Tuning Runbook

## 1. Standard 1440p Benchmark Procedure (`<= 5000 kbps`)

Test clip: `/tmp/water_2s.yuv` (`2560x1440`, I420, 60 frames, 30 fps).

1. **Rebuild cleanly** (mandatory on macOS ARM64):
   ```bash
   /opt/homebrew/opt/llvm/bin/llvm-as ir/quadtree_codec.ll -o /dev/null
   rm -f build/gst/libgstironav2.dylib && make gst
   ```
2. **Binary-search `qp` (`lo=210..hi=255`, 6 iterations)** to land at or just under `5000 kbps`:
   ```bash
   GST_PLUGIN_PATH="$(pwd)/build/gst" gst-launch-1.0 -q \
     filesrc location=/tmp/water_2s.yuv ! \
     rawvideoparse format=i420 width=2560 height=1440 framerate=30/1 ! \
     ironav2enc end-usage=1 bitrate=5000 overshoot-pct=0 drop-frame=0 cpu-used=0 \
       superblock-size=128 enable-deblocking=true enable-smooth-intra=true \
       enable-paeth-intra=true enable-cdef=true enable-restoration=true \
       keyframe-max-dist=60 qp="$qp" skip-threshold="$sk" threads=8 ! \
     ironav2mp4mux ! filesink location=/tmp/out.mp4
   ```
3. **Measure GStreamer GPU decode FPS**:
   ```bash
   GST_PLUGIN_PATH="$(pwd)/build/gst" gst-launch-1.0 -q \
     filesrc location=/tmp/out.mp4 ! qtdemux ! \
     ironav2dec threads=8 gpu-accel=true ! fakesink
   ```
4. **Measure VMAF, SSIM, and PSNR via `ffmpeg`**:
   - Fast iteration: `libvmaf=n_threads=8:n_subsample=2` (even frames).
   - Final verification: `libvmaf=n_threads=8:n_subsample=1` (all 60 frames).
5. **Run full native regression suite** before committing any win:
   ```bash
   make test
   ```

## 2. SVT-AV1 v4.3.0 Parity Targets (`-preset 8 -crf 58 -g 60`)

| Metric | Target |
| :--- | :--- |
| Bitrate | `<= 5000 kbps` (SVT-AV1: `4772.7 kbps`) |
| VMAF (`n_subsample=2`, even) | `>= 64.55` |
| VMAF (`n_subsample=1`, all 60f) | `>= 60.04` |
| SSIM (All) | `>= 0.9047` |
| PSNR (Average / Y) | `>= 30.23 dB` (`Y >= 28.50 dB`) |
| GStreamer GPU Decode (`1440p`) | `>= 60.0 fps` |

## 3. Empirical Codec Tuning Guardrails (Do Not Repeat)

- **Protect `TL 8×8` (`k=0..7`) for VMAF**: Never apply `0.375×` deadzone or trellis `|q|==1` pruning to `TL 8×8` AC coefficients — attenuating low-frequency contrast drops VMAF by `2.0–2.9` points. Keep `TL 8×8` at `0.50` rounding.
- **Protect Wiener Edge Gate**: Never remove the `|d1| < 24` edge gate in `@qt_wiener_apply_h/v` — linear Wiener blurs sharp ripples (`-1.30 VMAF`).
- **Quantization Matrix (`HF2/HF3`) Trade-off**: Flattening `q32_hf2`/`q32_hf3` lifts PSNR (`+0.13..+0.35 dB`) and SSIM (`+0.0024..+0.0070`) but increases `lvl` and hurts `TL 8×8` VMAF unless coding efficiency provides sufficient QP headroom first.
- **SIMD-Vectorize Decoder Filters**: Author per-pixel decoder filters (e.g., Smooth-MC) with `<16 x i8>` -> `<16 x i16>` LLVM SIMD vectors and in-place writeback; scalar loops cost `8–20 fps` at 1440p. Avoid dual scalar `@qt_mc_warp_copy` calls on compound blocks (`-20+ fps`).
- **GOP & Tile Layout**:
  - Keep `step_h` aligned to `128px` (superblock & Wiener unit boundaries).
  - Preserve `I0` in reference slot 1 (`GOLDEN`) across the GOP to eliminate static-background multi-hop drift.
  - Keep hierarchical `P2` QP (`qp - 23..-42`) + `B1` (`qp + 7`); flattening the `P2/B1` QP gap hurts VMAF (`-0.81`) and decode FPS.
  - 4-frame B-pyramid (`I0 -> P4 -> B2 -> B1,B3`) underperforms 2-frame `I0 -> P2 -> B1` on fast-decorrelating scenes like turbulent water.
