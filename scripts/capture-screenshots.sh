#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPS_DIR="$ROOT/build/apps"
OUT_DIR="$ROOT/screenshots"
mkdir -p "$OUT_DIR"

capture() {
  local id="$1"
  local bundle="$2"
  local bin="${3:-${bundle%.app}}"
  local exe="$APPS_DIR/$bundle/Contents/MacOS/$bin"
  if [ -x "$exe" ]; then
    echo "Capturing $id..."
    env -u ELECTRON_RUN_AS_NODE \
      BENCH_EB_SNAPSHOT_DYLIB="$ROOT/build/libeb_snapshot.dylib" \
      BENCH_MODE=screenshot \
      BENCH_NO_ACTIVATE=1 \
      BENCH_SCREENSHOT_PATH="$OUT_DIR/$id.png" \
      "$exe"
  fi
}

capture appkit BenchAppKit.app
capture swiftui BenchSwiftUI.app
capture nitro-ui BenchNitroUI.app
capture electron BenchElectron.app
capture tauri BenchTauri.app
capture gpui BenchGPUI.app
capture rune BenchRune.app
capture electrobun BenchElectrobun.app launcher

TILES=()
for pair in "AppKit=appkit" "SwiftUI=swiftui" "NitroUI=nitro-ui" "Electron=electron" "Tauri 2=tauri" "GPUI=gpui" "Rune=rune" "Electrobun=electrobun"; do
  label="${pair%%=*}"
  id="${pair#*=}"
  if [ -f "$OUT_DIR/$id.png" ]; then
    TILES+=("$label=$OUT_DIR/$id.png")
  fi
done

swift "$ROOT/scripts/make_comparison.swift" "$OUT_DIR/comparison.png" "${TILES[@]}"
