#!/usr/bin/env bash
# Windows counterpart of build.sh: a release build of the GPUI app (DirectX 11 renderer, GPUI's only Windows
# backend) into build/windows/BenchGPUI. Same release profile as on macOS.
set -euo pipefail

# Git Bash on Windows: `pwd -W` gives a path cargo can read (D:/...).
ROOT="$(cd "$(dirname "$0")/../.." && (pwd -W 2>/dev/null || pwd))"
FINAL_DIR="$ROOT/build/windows/BenchGPUI"

export CARGO_TARGET_DIR="$ROOT/target/gpui-windows"
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-10}"

(cd "$ROOT/apps/gpui" && cargo build --release --locked)

rm -rf "$FINAL_DIR"
mkdir -p "$FINAL_DIR"
cp "$CARGO_TARGET_DIR/release/bench-gpui.exe" "$FINAL_DIR/BenchGPUI.exe"
echo "Built $FINAL_DIR"
