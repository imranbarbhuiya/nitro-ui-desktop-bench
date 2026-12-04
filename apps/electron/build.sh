#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WEB_DIR="$ROOT/apps/web"
ELEC_DIR="$ROOT/apps/electron"
STAGE_DIR="$ROOT/build/electron-stage"
OUT_DIR="$ROOT/build/electron-out"
FINAL_APP="$ROOT/build/apps/BenchElectron.app"

if [ ! -d "$WEB_DIR/dist" ]; then
  (cd "$WEB_DIR" && bun run build)
fi

rm -rf "$STAGE_DIR" "$OUT_DIR" "$FINAL_APP"
mkdir -p "$STAGE_DIR" "$ROOT/build/apps"

cp "$ELEC_DIR/main.js" "$ELEC_DIR/preload.js" "$STAGE_DIR/"
cp -R "$WEB_DIR/dist" "$STAGE_DIR/web-dist"
cat > "$STAGE_DIR/package.json" <<'JSON'
{
  "name": "bench-electron",
  "version": "1.0.0",
  "main": "main.js"
}
JSON

ELECTRON_VER="$(node -p "require('$ELEC_DIR/node_modules/electron/package.json').version")"

"$ELEC_DIR/node_modules/.bin/electron-packager" "$STAGE_DIR" BenchElectron \
  --platform=darwin \
  --arch=arm64 \
  --electron-version="$ELECTRON_VER" \
  --app-bundle-id=dev.bench.electron \
  --app-version=1.0.0 \
  --asar \
  --extend-info="$ELEC_DIR/extend-info.plist" \
  --out="$OUT_DIR" \
  --overwrite

mv "$OUT_DIR/BenchElectron-darwin-arm64/BenchElectron.app" "$FINAL_APP"
rm -rf "$STAGE_DIR" "$OUT_DIR"
codesign --force --deep --sign - "$FINAL_APP" >/dev/null 2>&1 || true
echo "Built $FINAL_APP (Electron $ELECTRON_VER)"
