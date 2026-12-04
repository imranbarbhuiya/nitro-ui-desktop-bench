#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/build"

swiftc \
  -O \
  -target arm64-apple-macosx14.0 \
  -swift-version 5 \
  -j 4 \
  "$ROOT/runner/main.swift" \
  -o "$ROOT/build/bench-runner" \
  -framework AppKit \
  -framework CoreGraphics \
  -framework IOKit

echo "Built $ROOT/build/bench-runner"
