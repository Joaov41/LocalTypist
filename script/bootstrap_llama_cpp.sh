#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LLAMA_TAG="${LLAMA_TAG:-b8799}"
LLAMA_DIR="$ROOT_DIR/.vendor/llama.cpp"

mkdir -p "$ROOT_DIR/.vendor"

if [[ ! -d "$LLAMA_DIR/.git" ]]; then
  git clone --depth 1 --branch "$LLAMA_TAG" https://github.com/ggml-org/llama.cpp.git "$LLAMA_DIR"
else
  git -C "$LLAMA_DIR" fetch --depth 1 origin "refs/tags/$LLAMA_TAG:refs/tags/$LLAMA_TAG"
  git -C "$LLAMA_DIR" checkout "$LLAMA_TAG"
fi

cmake -S "$LLAMA_DIR" -B "$LLAMA_DIR/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
  -DBUILD_SHARED_LIBS=ON \
  -DGGML_METAL=ON \
  -DGGML_ACCELERATE=ON \
  -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF \
  -DLLAMA_BUILD_SERVER=OFF

cmake --build "$LLAMA_DIR/build" --target llama ggml ggml-base ggml-cpu ggml-metal ggml-blas -j "$(sysctl -n hw.ncpu)"

echo "Built llama.cpp $LLAMA_TAG in $LLAMA_DIR/build/bin"
