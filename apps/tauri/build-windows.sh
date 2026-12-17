#!/usr/bin/env bash
# Windows counterpart of build.sh: a release build of the Tauri app (on the system WebView2 runtime) into
# build/windows/BenchTauri. Tauri embeds apps/web/dist into the executable at compile time; the dist hashes are
# recorded before and checked after the build so the embedded bundle is the shared one.
set -euo pipefail

# Git Bash on Windows: `pwd -W` gives a path cargo and node can read (D:/...).
ROOT="$(cd "$(dirname "$0")/../.." && (pwd -W 2>/dev/null || pwd))"
WEB_DIR="$ROOT/apps/web"
TAURI_DIR="$ROOT/apps/tauri/src-tauri"
FINAL_DIR="$ROOT/build/windows/BenchTauri"

if [ ! -d "$WEB_DIR/dist" ]; then
  (cd "$WEB_DIR" && bun run build)
fi
(cd "$WEB_DIR/dist" && find . -type f | sort | xargs sha256sum) > "$ROOT/build/tauri-web-dist.sha256"

export CARGO_TARGET_DIR="$ROOT/target/tauri"
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-10}"

(cd "$TAURI_DIR" && cargo build --release --locked)

(cd "$WEB_DIR/dist" && sha256sum -c "$ROOT/build/tauri-web-dist.sha256")
rm -rf "$FINAL_DIR"
mkdir -p "$FINAL_DIR"
cp "$CARGO_TARGET_DIR/release/bench-tauri.exe" "$FINAL_DIR/BenchTauri.exe"
echo "Built $FINAL_DIR"
