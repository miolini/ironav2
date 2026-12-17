#!/usr/bin/env bash
set -euo pipefail

# Strict AV2 (AVM v15.0.0) Triple Bit-Exact Conformance Gate
# Enforces AGENTS.md Section 1:
#   1. IronAV2 encoder reconstruction == IronAV2 decoder output (BitExactDiff=0)
#   2. dav2d --strict 1 --threads 1 exits 0 with ZERO stderr errors/warnings
#   3. Exact decoded byte count for all N frames (W * H * 3 / 2 * N)
#   4. MD5(IronAV2 decoder output) == MD5(dav2d --strict 1 output)

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BENCH_BIN="${BENCH_BIN:-/tmp/bench_v2/bench_avm_v15_codec}"
DEC_BIN="${DEC_BIN:-$ROOT_DIR/build/bin/ironav2_dec}"
DAV2D="${DAV2D:-/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d/builddir/tools/dav2d}"
VECTORS="${VECTORS:-/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm}"
TMP_DIR="${TMP_DIR:-/tmp/bench_v2}"
QUICK=0
EXTERNAL=0

for arg in "$@"; do
  case "$arg" in
    --quick) QUICK=1 ;;
    --external) EXTERNAL=1 ;;
    *) echo "Usage: $0 [--quick] [--external]" >&2; exit 2 ;;
  esac
done

if [ "$EXTERNAL" -eq 1 ]; then
  if [ ! -x "$DEC_BIN" ]; then
    echo "ERROR: DEC_BIN not found or not executable: $DEC_BIN" >&2
    exit 1
  fi
  if [ ! -x "$DAV2D" ]; then
    echo "ERROR: dav2d oracle not found or not executable: $DAV2D" >&2
    exit 1
  fi
  if [ ! -d "$VECTORS" ]; then
    echo "ERROR: VECTORS dir not found: $VECTORS" >&2
    exit 1
  fi
  mkdir -p "$TMP_DIR"
  run_with_timeout() {
    local secs="$1"; shift
    if command -v gtimeout >/dev/null 2>&1; then
      gtimeout "$secs" "$@"
      return $?
    elif command -v timeout >/dev/null 2>&1; then
      timeout "$secs" "$@"
      return $?
    else
      "$@" &
      local pid=$!
      local elapsed=0
      while kill -0 "$pid" 2>/dev/null; do
        if [ "$elapsed" -ge $((secs * 10)) ]; then
          kill -9 "$pid" 2>/dev/null || true
          wait "$pid" 2>/dev/null || true
          return 124
        fi
        sleep 0.1
        elapsed=$((elapsed + 1))
      done
      wait "$pid"
      return $?
    fi
  }
  PASS=0
  TOTAL=0
  for obu in "$VECTORS"/*.obu; do
    [ -f "$obu" ] || continue
    TOTAL=$((TOTAL + 1))
    name="$(basename "$obu")"
    dav_yuv="$TMP_DIR/ext_dav.yuv"
    dec_yuv="$TMP_DIR/ext_dec.yuv"
    err_log="$TMP_DIR/ext_dav.err"
    rm -f "$dav_yuv" "$dec_yuv" "$err_log"
    d_rc=0
    run_with_timeout 5 "$DAV2D" --strict 1 --threads 1 -i "$obu" -o "$dav_yuv" >/dev/null 2>"$err_log" || d_rc=$?
    i_rc=0
    run_with_timeout 5 "$DEC_BIN" "$obu" "$dec_yuv" >/dev/null 2>&1 || i_rc=$?
    sz_d="$(stat -f%z "$dav_yuv" 2>/dev/null || echo 0)"
    sz_i="$(stat -f%z "$dec_yuv" 2>/dev/null || echo 0)"
    m_d="$(md5 -q "$dav_yuv" 2>/dev/null || echo none_d)"
    m_i="$(md5 -q "$dec_yuv" 2>/dev/null || echo none_i)"
    st="PASS"
    if [ "$d_rc" -ne 0 ]; then
      st="FAIL(dav_rc=$d_rc)"
    elif [ "$i_rc" -ne 0 ]; then
      st="FAIL(dec_rc=$i_rc)"
    elif [ "$sz_i" -eq 0 ] || [ "$sz_i" -ne "$sz_d" ]; then
      st="FAIL(sz_i=$sz_i,sz_d=$sz_d)"
    elif [ "$m_i" != "$m_d" ]; then
      st="FAIL(md5_mismatch)"
    fi
    if [ "$st" = "PASS" ]; then
      PASS=$((PASS + 1))
    fi
    printf "%-40s %10s %12s %s\n" "$name" "$sz_d" "${m_d:0:12}" "$st"
    rm -f "$dav_yuv" "$dec_yuv" "$err_log"
  done
  echo "EXTERNAL CONFORMANCE: $PASS/$TOTAL PASS"
  [ "$PASS" -eq "$TOTAL" ]
  exit $?
fi

if [ ! -x "$BENCH_BIN" ]; then
  echo "ERROR: BENCH_BIN not found or not executable: $BENCH_BIN" >&2
  exit 1
fi
if [ ! -x "$DAV2D" ]; then
  echo "ERROR: dav2d oracle not found or not executable: $DAV2D" >&2
  exit 1
fi

mkdir -p "$TMP_DIR"

gen_clip() {
  local path="$1" pat="$2" w="$3" h="$4" nf="$5"
  if [ ! -f "$path" ]; then
    ffmpeg -y -loglevel error -f lavfi -i "${pat}=s=${w}x${h}:r=16" \
      -pix_fmt yuv420p -frames:v "$nf" "$path"
  fi
}

gen_clip "$TMP_DIR/t320.yuv"        "testsrc2"   320  180  16
gen_clip "$TMP_DIR/t640.yuv"        "testsrc2"   640  360  16
gen_clip "$TMP_DIR/t640_mandel.yuv" "mandelbrot" 640  360  16
if [ "$QUICK" -eq 1 ]; then
  gen_clip "$TMP_DIR/t1080_16.yuv"  "testsrc2"   1920 1080 16
else
  gen_clip "$TMP_DIR/t1080_60.yuv"  "testsrc2"   1920 1080 60
fi

TESTS=(
  "t320_16f:$TMP_DIR/t320.yuv:320:180:16:128"
  "t640_4f:$TMP_DIR/t640.yuv:640:360:4:135"
  "t640_16f:$TMP_DIR/t640.yuv:640:360:16:135"
  "t640_mandel_16f:$TMP_DIR/t640_mandel.yuv:640:360:16:135"
)
if [ "$QUICK" -eq 1 ]; then
  TESTS+=(
    "t1080_4f:$TMP_DIR/t1080_16.yuv:1920:1080:4:135"
    "t1080_16f:$TMP_DIR/t1080_16.yuv:1920:1080:16:135"
  )
else
  TESTS+=(
    "t1080_4f:$TMP_DIR/t1080_60.yuv:1920:1080:4:135"
    "t1080_16f:$TMP_DIR/t1080_60.yuv:1920:1080:16:135"
    "t1080_60f:$TMP_DIR/t1080_60.yuv:1920:1080:60:135"
  )
fi

printf "%-18s %10s %9s %9s %12s %s\n" "CLIP" "BYTES" "ENC_FPS" "DEC_FPS" "MD5" "STATUS"
printf "%-18s %10s %9s %9s %12s %s\n" "------------------" "----------" "---------" "---------" "------------" "------"

FAILS=0
for spec in "${TESTS[@]}"; do
  IFS=: read -r label src w h nf q <<< "$spec"
  obu="$TMP_DIR/_conf_${label}.obu"
  dec_i="$TMP_DIR/_conf_${label}_i.yuv"
  dec_d="$TMP_DIR/_conf_${label}_d.yuv"
  err_log="$TMP_DIR/_conf_${label}_dav2d.err"
  rm -f "$obu" "$dec_i" "$dec_d" "$err_log"

  exp_sz=$((w * h * 3 / 2 * nf))

  enc_out="$("$BENCH_BIN" "$src" "$w" "$h" "$nf" "$q" "$obu" "$dec_i" 2>&1)" || {
    echo "FAIL [$label]: bench_avm_v15_codec exited non-zero" >&2
    rm -f "$obu" "$dec_i" "$dec_d" "$err_log"
    FAILS=$((FAILS + 1))
    continue
  }

  diff_val="$(printf "%s\n" "$enc_out" | sed -n 's/.*BitExactDiff=\([0-9]*\).*/\1/p' | tail -n 1)"
  enc_fps="$(printf "%s\n" "$enc_out" | sed -n 's/.*Enc=\([0-9.]*\) fps.*/\1/p' | tail -n 1)"
  dec_fps="$(printf "%s\n" "$enc_out" | sed -n 's/.*Dec=\([0-9.]*\) fps.*/\1/p' | tail -n 1)"
  obu_sz="$(stat -f%z "$obu" 2>/dev/null || echo 0)"

  "$DAV2D" --strict 1 --threads 1 -i "$obu" -o "$dec_d" >/dev/null 2>"$err_log"
  d_rc=$?
  sz_i="$(stat -f%z "$dec_i" 2>/dev/null || echo 0)"
  sz_d="$(stat -f%z "$dec_d" 2>/dev/null || echo 0)"
  m_i="$(md5 -q "$dec_i" 2>/dev/null || echo none_i)"
  m_d="$(md5 -q "$dec_d" 2>/dev/null || echo none_d)"

  bad_err="$(grep -iE 'error|warn|fail|invalid|corrupt' "$err_log" || true)"

  status="PASS"
  if [ "$diff_val" != "0" ]; then
    status="FAIL(BitExactDiff=$diff_val)"
  elif [ "$d_rc" -ne 0 ]; then
    status="FAIL(dav2d_rc=$d_rc)"
  elif [ -n "$bad_err" ]; then
    status="FAIL(dav2d_stderr)"
  elif [ "$sz_i" -ne "$exp_sz" ] || [ "$sz_d" -ne "$exp_sz" ]; then
    status="FAIL(sz_i=$sz_i,sz_d=$sz_d,exp=$exp_sz)"
  elif [ "$m_i" != "$m_d" ]; then
    status="FAIL(md5_mismatch)"
  fi

  if [ "$status" != "PASS" ]; then
    FAILS=$((FAILS + 1))
    if [ -n "$bad_err" ]; then
      printf "  dav2d stderr (%s):\n%s\n" "$label" "$bad_err" >&2
    fi
  fi

  printf "%-18s %10s %9s %9s %12s %s\n" "$label" "$obu_sz" "${enc_fps:-?}" "${dec_fps:-?}" "${m_d:0:12}" "$status"
  rm -f "$obu" "$dec_i" "$dec_d" "$err_log"
done

if [ "$FAILS" -ne 0 ]; then
  echo "CONFORMANCE GATE FAILED ($FAILS failures)" >&2
  exit 1
fi
echo "CONFORMANCE GATE PASSED (${#TESTS[@]}/${#TESTS[@]} clips triple bit-exact vs dav2d --strict 1)"
