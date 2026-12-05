#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

REPO_URL="https://github.com/charlie12345/ROCmFPX.git"
BRANCH="${BRANCH:-glm-5.3-flash-strix128}"
SRC_DIR="${SRC_DIR:-$ROOT_DIR/ROCmFPX}"
BUILD_DIR="$SRC_DIR/build"
MODEL_DIR="${MODEL_DIR:-$ROOT_DIR/GLM-5.3-Flash-Strix-128GB-GGUF}"
MODEL_FILE="$MODEL_DIR/GLM-5.3-Flash-Strix128-IQ2S-IQ3XXS-00001-of-00003.gguf"
PORT="${PORT:-8000}"
HOST="${HOST:-0.0.0.0}"
CTX="${CTX:-131072}"
UB="${UB:-512}"

if [[ ! -d "$SRC_DIR/.git" ]]; then
  echo ">>> Cloning ROCmFPX ($BRANCH) into $SRC_DIR..."
  git clone --branch "$BRANCH" "$REPO_URL" "$SRC_DIR"
else
  echo ">>> Updating ROCmFPX ($BRANCH) in $SRC_DIR..."
  git -C "$SRC_DIR" fetch origin
  git -C "$SRC_DIR" checkout "$BRANCH"
  git -C "$SRC_DIR" pull --ff-only origin "$BRANCH" || true
fi

echo ">>> Configuring and building llama-server..."
rm -rf "$BUILD_DIR"
cmake -S "$SRC_DIR" -B "$BUILD_DIR" \
  -DGGML_HIP=ON \
  -DAMDGPU_TARGETS=gfx1151 \
  -DGGML_HIP_NO_VMM=ON \
  -DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD_DIR" -j "$(nproc)" --target llama-server

if [[ ! -f "$MODEL_FILE" ]]; then
  echo ">>> Model not found, downloading with uvx..."
  uvx hf download cafonez/GLM-5.3-Flash-Strix-128GB-GGUF --local-dir "$MODEL_DIR"
fi

echo ">>> Starting llama-server on $HOST:$PORT (ctx=$CTX ub=$UB)"
exec env ROCMFPX_DRAFT_VOCAB=16384 \
  "$BUILD_DIR/bin/llama-server" \
  -m "$MODEL_FILE" \
  --alias GLM-5.3-Flash-Strix128-IQ2S-IQ3XXS \
  -dev ROCm0 -ngl 999 -fa on \
  -c "$CTX" -b 2048 -ub "$UB" -ctk q8_0 -ctv q8_0 -np 1 \
  --jinja --temp 0.7 --top-p 0.95 \
  --host "$HOST" --port "$PORT" \
  --metrics
