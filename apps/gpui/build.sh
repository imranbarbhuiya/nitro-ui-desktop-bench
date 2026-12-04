#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GPUI_DIR="$ROOT/apps/gpui"
FINAL_APP="$ROOT/build/apps/BenchGPUI.app"

export CARGO_TARGET_DIR="$ROOT/target/gpui"
export CARGO_BUILD_JOBS=4

cd "$GPUI_DIR"
cargo build --release -j 4

rm -rf "$FINAL_APP"
mkdir -p "$FINAL_APP/Contents/MacOS"
cp "$CARGO_TARGET_DIR/release/bench-gpui" "$FINAL_APP/Contents/MacOS/BenchGPUI"
strip -x "$FINAL_APP/Contents/MacOS/BenchGPUI"

cat > "$FINAL_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>BenchGPUI</string>
    <key>CFBundleIdentifier</key><string>dev.bench.gpui</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>BenchGPUI</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSRequiresAquaSystemAppearance</key><true/>
</dict>
</plist>
PLIST

printf 'APPL????' > "$FINAL_APP/Contents/PkgInfo"
codesign --force --sign - "$FINAL_APP" >/dev/null 2>&1
echo "Built $FINAL_APP"
