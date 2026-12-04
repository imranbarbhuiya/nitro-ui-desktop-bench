#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_SRC="$ROOT/apps/nitro-ui"
OUT_APP="$ROOT/build/apps/BenchNitroUI.app"
SCRATCH="$ROOT/build/nitro-swift-scratch"

cd "$APP_SRC"
bun run macos:build --release --arch arm64 --jobs 4 --scratch-path "$SCRATCH"

rm -rf "$OUT_APP"
mkdir -p "$ROOT/build/apps"
cp -R "$APP_SRC/macos/build/release/BenchNitroUI.app" "$OUT_APP"
codesign --force --sign - "$OUT_APP" >/dev/null 2>&1
echo "Built $OUT_APP"
