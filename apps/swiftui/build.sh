#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_DIR="$ROOT/build/apps/BenchSwiftUI.app"
BIN_DIR="$APP_DIR/Contents/MacOS"

rm -rf "$APP_DIR"
mkdir -p "$BIN_DIR"

swiftc \
  -O \
  -whole-module-optimization \
  -target arm64-apple-macosx14.0 \
  -swift-version 6 \
  -j 4 \
  "$ROOT/apps/shared-swift/BenchCommon.swift" \
  "$ROOT/apps/swiftui/main.swift" \
  -o "$BIN_DIR/BenchSwiftUI"

strip -x "$BIN_DIR/BenchSwiftUI"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>BenchSwiftUI</string>
    <key>CFBundleIdentifier</key><string>dev.bench.swiftui</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>BenchSwiftUI</string>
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

printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"
codesign --force --sign - "$APP_DIR" >/dev/null 2>&1
echo "Built $APP_DIR"
