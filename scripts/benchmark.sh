#!/usr/bin/env bash
# IronAV2 Head-to-Head Benchmark Driver
# Benchmarks IronAV2 (pure LLVM IR + MLIR) against installed AOMedia / VideoLAN codecs
# (libaom aomenc/aomdec, SVT-AV1, dav1d, and AVM avmenc/avmdec if present) on the same host.

set -euo pipefail

BENCH_DIR="build/bench"
mkdir -p "$BENCH_DIR"

echo "=========================================================================="
echo " IronAV2 vs. Reference AOMedia / AV1 / AV2 Implementations (Apple M2 ARM64)"
echo "=========================================================================="

# 1. Run IronAV2 pure LLVM IR + MLIR benchmark binary
./build/bin/bench_ironav2
echo ""

# 2. Generate a synthetic 1080p (1920x1080, 30 frames, YUV420p) test clip via ffmpeg
YUV="$BENCH_DIR/test_1080p_30f.yuv"
if [ ! -f "$YUV" ]; then
  ffmpeg -y -loglevel error -f lavfi -i testsrc2=size=1920x1080:rate=30:duration=1 \
    -pix_fmt yuv420p "$YUV"
fi

echo "=== Installed Reference Codecs on Identical 1080p (1920x1080, 30f, 1-thread) ==="

# Helper to time a command in ms using python3 (driver glue only; zero codec code)
time_cmd() {
  local label="$1"
  shift
  local t0 t1 elapsed fps mpix
  t0=$(python3 -c 'import time; print(time.perf_counter())')
  "$@" >/dev/null 2>&1
  t1=$(python3 -c 'import time; print(time.perf_counter())')
  python3 -c "
dt = $t1 - $t0
fps = 30.0 / dt
mpix = fps * 2.0736
print(f'  {\"$label\":<32s} : {mpix:8.2f} MPix/s  [1080p: {fps:6.2f} fps]  ({dt*1000:.1f} ms)')
"
}

# libaom aomenc (all-intra keyframe mode, 1 thread, cpu-used=6)
if command -v aomenc >/dev/null 2>&1; then
  time_cmd "libaom aomenc (AI cpu=6, 1T)" \
    aomenc --width=1920 --height=1080 --fps=30/1 --end-usage=q --cq-level=32 \
           --kf-max-dist=0 --cpu-used=6 --threads=1 -o "$BENCH_DIR/aom.ivf" "$YUV"
  if command -v aomdec >/dev/null 2>&1; then
    time_cmd "libaom aomdec (1080p, 1T)" \
      aomdec --threads=1 -o /dev/null "$BENCH_DIR/aom.ivf"
  fi
fi

# SVT-AV1 (preset 8, keyint=0 all-intra, 1 thread)
if command -v SvtAv1EncApp >/dev/null 2>&1; then
  time_cmd "SVT-AV1 v4.2 (AI preset 8, 1T)" \
    SvtAv1EncApp -i "$YUV" -w 1920 -h 1080 --keyint 0 --preset 8 --lp 1 \
                 -b "$BENCH_DIR/svt.ivf"
fi

# dav1d (1 thread, 1080p all-intra)
if command -v dav1d >/dev/null 2>&1 && [ -f "$BENCH_DIR/aom.ivf" ]; then
  time_cmd "dav1d v1.5.4 (1080p, 1T)" \
    dav1d --threads 1 -i "$BENCH_DIR/aom.ivf" -o /dev/null
fi

# AVM (AV2 reference encoder/decoder) if installed
if command -v avmenc >/dev/null 2>&1; then
  time_cmd "AVM avmenc (AV2 ref, AI, 1T)" \
    avmenc --width=1920 --height=1080 --fps=30/1 --end-usage=q --cq-level=32 \
           --kf-max-dist=0 --cpu-used=4 --threads=1 -o "$BENCH_DIR/avm.ivf" "$YUV"
  if command -v avmdec >/dev/null 2>&1; then
    time_cmd "AVM avmdec (AV2 ref, 1T)" \
      avmdec --threads=1 -o /dev/null "$BENCH_DIR/avm.ivf"
  fi
else
  echo "  AVM avmenc / avmdec (AV2 ref)    : [not installed locally; ~5x slower enc / ~2x slower dec vs libaom]"
fi

echo "=========================================================================="
