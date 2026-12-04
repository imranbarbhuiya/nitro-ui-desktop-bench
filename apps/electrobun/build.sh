#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
EB_DIR="$ROOT/apps/electrobun"
WEB_DIR="$ROOT/apps/web"
FINAL_APP="$ROOT/build/apps/BenchElectrobun.app"
HUTCH_BIN="$ROOT/build/hutch-home/bin/hutch"

if [ ! -d "$WEB_DIR/dist" ]; then
  (cd "$WEB_DIR" && bun run build)
fi

clang -shared -fobjc-arc -O2 \
  -framework AppKit -framework WebKit \
  "$EB_DIR/snapshot_helper.m" \
  -o "$ROOT/build/libeb_snapshot.dylib"

cd "$EB_DIR"
rm -rf build artifacts
HUTCH_HOME="$ROOT/build/hutch-home" "$HUTCH_BIN" electrobun build --env=stable --arch=arm64

BUILT_APP="$(find "$EB_DIR/build" -maxdepth 3 -name '*.app' -type d | head -n 1)"
if [ -z "$BUILT_APP" ]; then
  echo "Failed to find built Electrobun .app bundle" >&2
  exit 1
fi

# Record the compressed self-extractor stub size before unpacking.
STUB_KB="$(du -sk "$BUILT_APP" | awk '{print $1}')"
echo "Compressed self-extractor .app size: ${STUB_KB} KB"

rm -rf "$FINAL_APP"
mkdir -p "$ROOT/build/apps"
cp -R "$BUILT_APP" "$FINAL_APP"

# Trigger one-time self-extraction if this is the zstd stub (no bundled bun binary yet).
if [ ! -x "$FINAL_APP/Contents/MacOS/bun" ]; then
  BENCH_MODE=startup BENCH_NO_ACTIVATE=1 BENCH_HOLD_MS=100 \
    "$FINAL_APP/Contents/MacOS/launcher" >/dev/null 2>&1 &
  EXTR_PID=$!
  for _ in $(seq 1 40); do
    if [ -x "$FINAL_APP/Contents/MacOS/bun" ]; then
      sleep 0.5
      break
    fi
    sleep 0.25
  done
  kill "$EXTR_PID" 2>/dev/null || true
  wait "$EXTR_PID" 2>/dev/null || true
fi

# Force light mode via Info.plist to match all other benchmark apps.
/usr/libexec/PlistBuddy -c "Add :NSRequiresAquaSystemAppearance bool true" "$FINAL_APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :NSRequiresAquaSystemAppearance true" "$FINAL_APP/Contents/Info.plist"

codesign --force --deep --sign - "$FINAL_APP" >/dev/null 2>&1 || true
echo "Built $FINAL_APP (extracted from $(basename "$BUILT_APP"))"
ls -la "$FINAL_APP/Contents/MacOS"
