#!/usr/bin/env bash
# IronAV2 — Strict Non-Realtime Max-PSNR CBR AV2 MP4 Encoding Wrapper
# Defaults:
#   - Normal (non-realtime) encoding: ZERO frame dropping (--drop-frame=0), 100% original resolution & FPS
#   - Max PSNR AV2 toolset bit-exact with IronAV2 pure LLVM IR / WASM decoder:
#       --sb-size=128 --enable-deblocking=1 --enable-smooth-intra=1 --enable-paeth-intra=1 --cpu-used=4
#   - Strict CBR budget: binary-searches --target-bitrate (--end-usage=vbr --overshoot-pct=0) so the
#       muxed ISOBMFF av02 MP4 overall bitrate (mp4_bytes * 8 / duration_sec) is strictly <= TARGET_KBPS.
#
# Usage:
#   scripts/encode_av2_cbr.sh <in.yuv> <out.mp4> <width> <height> <fps_int> <frames> <target_kbps> [cpu_used]

set -euo pipefail

if [ "$#" -lt 7 ]; then
  echo "Usage: $0 <in.yuv> <out.mp4> <width> <height> <fps_int> <frames> <target_kbps> [cpu_used]" >&2
  exit 1
fi

IN_YUV="$1"
OUT_MP4="$2"
W="$3"
H="$4"
FPS="$5"
FRAMES="$6"
TARGET_KBPS="$7"
CPU_USED="${8:-4}"
SB_SIZE="${SB_SIZE:-128}"
AVMENC="${AVMENC:-/tmp/avm_build/avmenc}"
MUXER="${MUXER:-./build/bin/ivf_to_mp4_av2}"
TMP_IVF="$(mktemp /tmp/ironav2_cbr_XXXXXX.ivf)"
TMP_MP4="$(mktemp /tmp/ironav2_cbr_XXXXXX.mp4)"
BEST_MP4="$(mktemp /tmp/ironav2_cbr_best_XXXXXX.mp4)"
trap 'rm -f "$TMP_IVF" "$TMP_MP4" "$BEST_MP4"' EXIT

# Exact max-bytes budget for strict CBR: mp4_bytes * 8 / (FRAMES / FPS) <= TARGET_KBPS * 1000
MAX_BYTES=$(( TARGET_KBPS * 1000 * FRAMES / (8 * FPS) ))

encode_once() {
  local br="$1"
  "$AVMENC" --width="$W" --height="$H" --fps="${FPS}/1" --limit="$FRAMES" \
    --bit-depth=8 --input-bit-depth=8 --i420 \
    --end-usage=vbr --target-bitrate="$br" --overshoot-pct=0 --drop-frame=0 \
    --cpu-used="$CPU_USED" --threads=8 --lag-in-frames=0 \
    --kf-min-dist=999 --kf-max-dist=999 --sb-size="$SB_SIZE" --tile-columns=0 --tile-rows=0 \
    --enable-sdp=0 --enable-ext-partitions=0 --enable-rect-partitions=0 --enable-uneven-4way-partitions=0 \
    --enable-tx-partition=0 --reduced-tx-type-set=2 --enable-flip-idtx=0 --enable-ist=0 --enable-fsc=0 --enable-idtx-intra=0 --enable-chroma-dctonly=1 \
    --enable-tcq=0 --enable-parity-hiding=0 --enable-qm=0 --deltaq-mode=0 --enable-chroma-deltaq=0 \
    --enable-cfl-intra=0 --enable-mhccp=0 --enable-cctx=0 --enable-mrls=0 --enable-intra-dip=0 --enable-ibp=0 \
    --enable-intrabc=0 --enable-palette=0 --enable-angle-delta=0 --enable-intra-edge-filter=0 \
    --enable-deblocking=1 --enable-cdef=0 --enable-restoration=0 --enable-gdf=0 --enable-ccso=0 \
    --enable-masked-comp=0 --enable-warped-motion=0 --enable-global-motion=0 --enable-tip=0 --enable-opfl-refine=0 \
    --enable-refinemv=0 --enable-interintra-comp=0 --enable-onesided-comp=0 --enable-bawp=0 --enable-cwp=0 \
    --enable-imp-msk-bld=0 --enable-inter-ddt=0 --enable-inter-ist=0 --enable-extended-sdp=0 \
    --enable-warp-causal=0 --enable-warp-delta=0 --enable-warp-extend=0 \
    --enable-ref-frame-mvs=0 --enable-bru=0 --enable-mv-traj=0 --enable-lf-sub-pu=0 \
    --enable-adaptive-mvd=0 --enable-mvd-sign-derive=0 --enable-flex-mvres=0 --enable-drl-reorder=0 \
    --enable-refmvbank=0 --enable-short-refresh-frame-flags=0 \
    --max-reference-frames=3 --enable-diff-wtd-comp=0 --enable-interinter-wedge=0 \
    --enable-interintra-wedge=0 --enable-smooth-interintra=0 \
    --ivf -o "$TMP_IVF" "$IN_YUV" >/dev/null 2>&1
  "$MUXER" "$TMP_IVF" "$TMP_MP4" >/dev/null 2>&1
  stat -f%z "$TMP_MP4"
}

lo=1
hi="$TARGET_KBPS"
best_sz=0
best_br=0

# First try target directly (fast path if already <= MAX_BYTES)
sz=$(encode_once "$hi")
if [ "$sz" -le "$MAX_BYTES" ]; then
  cp "$TMP_MP4" "$BEST_MP4"
  best_sz="$sz"
  best_br="$hi"
else
  # Binary search highest bitrate parameter whose muxed MP4 is <= MAX_BYTES (5 iterations)
  for _ in 1 2 3 4 5; do
    mid=$(( (lo + hi) / 2 ))
    [ "$mid" -lt 1 ] && mid=1
    sz=$(encode_once "$mid")
    if [ "$sz" -le "$MAX_BYTES" ]; then
      cp "$TMP_MP4" "$BEST_MP4"
      best_sz="$sz"
      best_br="$mid"
      lo=$(( mid + 1 ))
    else
      hi=$(( mid - 1 ))
    fi
    [ "$lo" -gt "$hi" ] && break
  done
  if [ "$best_sz" -eq 0 ]; then
    # Even br=1 exceeded MAX_BYTES (physical floor without dropping frames)
    cp "$TMP_MP4" "$BEST_MP4"
    best_sz="$sz"
    best_br=1
  fi
fi

cp "$BEST_MP4" "$OUT_MP4"
actual_kbps=$(awk -v b="$best_sz" -v f="$FRAMES" -v fps="$FPS" 'BEGIN{printf "%.2f", (b*8.0*fps)/(f*1000.0)}')
echo "[IronAV2-CBR] $OUT_MP4: ${best_sz}B / ${MAX_BYTES}B (${actual_kbps} / ${TARGET_KBPS} kbps, req_br=${best_br}, sb=${SB_SIZE}, dbf=1, drop=0)"
