#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
EB_DIR="$ROOT/apps/electrobun"
WEB_DIR="$ROOT/apps/web"
FINAL_APP="$ROOT/build/apps/BenchElectrobun.app"
HUTCH_HOME_DIR="${HUTCH_HOME:-$ROOT/build/hutch-home}"

if [ -n "${HUTCH_BIN:-}" ] && [ -x "${HUTCH_BIN}" ]; then
  RESOLVED_HUTCH="$HUTCH_BIN"
elif command -v hutch >/dev/null 2>&1; then
  RESOLVED_HUTCH="$(command -v hutch)"
elif [ -x "$HUTCH_HOME_DIR/bin/hutch" ]; then
  RESOLVED_HUTCH="$HUTCH_HOME_DIR/bin/hutch"
elif [ "${ELECTROBUN_AUTO_INSTALL_HUTCH:-0}" = "1" ]; then
  echo "Installing Hutch into isolated $HUTCH_HOME_DIR (without touching your shell profile)..."
  mkdir -p "$HUTCH_HOME_DIR"
  env HOME="$HUTCH_HOME_DIR" HUTCH_HOME="$HUTCH_HOME_DIR" \
    sh -c 'curl -fsSL https://hutch.blackboard.sh/hutch/install.sh | sh'
  RESOLVED_HUTCH="$HUTCH_HOME_DIR/bin/hutch"
  if [ ! -x "$RESOLVED_HUTCH" ]; then
    echo "ERROR: Hutch install succeeded but binary not found at $RESOLVED_HUTCH" >&2
    exit 1
  fi
else
  cat >&2 <<MSG
ERROR: Hutch CLI (required to build Electrobun 2.x apps) was not found.

Install it into an isolated repo-local directory (without modifying ~/.zshrc):
  mkdir -p "$ROOT/build/hutch-home"
  HOME="$ROOT/build/hutch-home" HUTCH_HOME="$ROOT/build/hutch-home" \\
    sh -c 'curl -fsSL https://hutch.blackboard.sh/hutch/install.sh | sh'

Or pass ELECTROBUN_AUTO_INSTALL_HUTCH=1 to have this script install it into build/hutch-home.
MSG
  exit 1
fi

if [ ! -d "$WEB_DIR/dist" ]; then
  (cd "$WEB_DIR" && bun install --frozen-lockfile --ignore-scripts && bun run build)
fi

mkdir -p "$ROOT/build"
clang -shared -fobjc-arc -O2 \
  -framework AppKit -framework WebKit \
  "$EB_DIR/snapshot_helper.m" \
  -o "$ROOT/build/libeb_snapshot.dylib"

cd "$EB_DIR"
rm -rf build artifacts
if [ "$RESOLVED_HUTCH" = "$HUTCH_HOME_DIR/bin/hutch" ]; then
  HUTCH_HOME="$HUTCH_HOME_DIR" "$RESOLVED_HUTCH" electrobun build --env=stable --arch=arm64
else
  "$RESOLVED_HUTCH" electrobun build --env=stable --arch=arm64
fi

BUILT_APP="$(find "$EB_DIR/build" -maxdepth 3 -name '*.app' -type d | head -n 1)"
if [ -z "$BUILT_APP" ]; then
  echo "Failed to find built Electrobun .app bundle" >&2
  exit 1
fi

# Record the compressed zstd self-extractor stub size before unpacking.
STUB_KB="$(du -sk "$BUILT_APP" | awk '{print $1}')"
STUB_BYTES="$((STUB_KB * 1024))"
echo "Compressed self-extractor .app size: ${STUB_KB} KB"

rm -rf "$FINAL_APP"
mkdir -p "$ROOT/build/apps"
cp -R "$BUILT_APP" "$FINAL_APP"

# Trigger one-time self-extraction if this is the zstd stub (no bundled bun binary yet).
if [ ! -x "$FINAL_APP/Contents/MacOS/bun" ]; then
  BENCH_MODE=startup BENCH_NO_ACTIVATE=1 BENCH_HOLD_MS=100 \
    "$FINAL_APP/Contents/MacOS/launcher" >/dev/null 2>&1 &
  EXTR_PID=$!
  for _ in $(seq 1 60); do
    if [ -x "$FINAL_APP/Contents/MacOS/bun" ]; then
      sleep 0.5
      break
    fi
    sleep 0.25
  done
  kill "$EXTR_PID" 2>/dev/null || true
  wait "$EXTR_PID" 2>/dev/null || true
fi

# Force light mode via Info.plist to match all other benchmark apps, and record stub size.
/usr/libexec/PlistBuddy -c "Add :NSRequiresAquaSystemAppearance bool true" "$FINAL_APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :NSRequiresAquaSystemAppearance true" "$FINAL_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :BenchElectrobunStubBytes integer ${STUB_BYTES}" "$FINAL_APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :BenchElectrobunStubBytes ${STUB_BYTES}" "$FINAL_APP/Contents/Info.plist"

codesign --force --deep --sign - "$FINAL_APP" >/dev/null 2>&1 || true
echo "Built $FINAL_APP (extracted from $(basename "$BUILT_APP"), stub=${STUB_KB} KB)"
ls -la "$FINAL_APP/Contents/MacOS"
