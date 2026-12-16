#!/usr/bin/env bash
# Windows counterpart of build.sh: packages the shared web bundle with @electron/packager into build/windows/BenchElectron
# and checks that the packaged asar holds the same bundle (SHA-256 per file).
set -euo pipefail

# Git Bash on Windows: `pwd -W` gives a path node can read (D:/...).
ROOT="$(cd "$(dirname "$0")/../.." && (pwd -W 2>/dev/null || pwd))"
WEB_DIR="$ROOT/apps/web"
ELEC_DIR="$ROOT/apps/electron"
STAGE_DIR="$ROOT/build/electron-stage"
OUT_DIR="$ROOT/build/electron-out"
FINAL_DIR="$ROOT/build/windows/BenchElectron"

if [ ! -d "$WEB_DIR/dist" ]; then
  (cd "$WEB_DIR" && bun run build)
fi

rm -rf "$STAGE_DIR" "$OUT_DIR" "$FINAL_DIR"
mkdir -p "$STAGE_DIR" "$ROOT/build/windows"

cp "$ELEC_DIR/main.js" "$ELEC_DIR/preload.js" "$STAGE_DIR/"
cp -R "$WEB_DIR/dist" "$STAGE_DIR/web-dist"
# On Windows the packager needs an author for the executable's version resource.
cat > "$STAGE_DIR/package.json" <<'JSON'
{
  "name": "bench-electron",
  "version": "1.0.0",
  "author": "Desktop Bench",
  "main": "main.js"
}
JSON

ELECTRON_VER="$(node -p "require('$ELEC_DIR/node_modules/electron/package.json').version")"

node "$ELEC_DIR/node_modules/@electron/packager/bin/electron-packager.mjs" "$STAGE_DIR" BenchElectron \
  --platform=win32 \
  --arch=x64 \
  --electron-version="$ELECTRON_VER" \
  --app-version=1.0.0 \
  --asar \
  --out="$OUT_DIR" \
  --overwrite

mv "$OUT_DIR/BenchElectron-win32-x64" "$FINAL_DIR"
rm -rf "$STAGE_DIR" "$OUT_DIR"

# The packaged bundle must be byte-identical to apps/web/dist.
CHECK_DIR="$ROOT/build/electron-asar-check"
rm -rf "$CHECK_DIR"
node "$ELEC_DIR/node_modules/@electron/asar/bin/asar.mjs" extract "$FINAL_DIR/resources/app.asar" "$CHECK_DIR"
(cd "$WEB_DIR/dist" && find . -type f | sort | xargs sha256sum) > "$ROOT/build/electron-web-dist.sha256"
(cd "$CHECK_DIR/web-dist" && sha256sum -c "$ROOT/build/electron-web-dist.sha256")
rm -rf "$CHECK_DIR"
echo "Built $FINAL_DIR (Electron $ELECTRON_VER)"
