#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RUNE_DIR="$ROOT/apps/rune"
FINAL_APP="$ROOT/build/apps/BenchRune.app"

export CARGO_TARGET_DIR="$ROOT/target/rune"
export CARGO_BUILD_JOBS=4
# Rune is a git dependency. Fetch it with the git CLI so a global `url.<x>.insteadOf` rewrite
# (HTTPS to SSH) and its credentials work, as Rune's README suggests for mirrors and
# restricted hosts ("From a mirror or without network").
export CARGO_NET_GIT_FETCH_WITH_CLI=true

cd "$RUNE_DIR"
# Rune's documented benchmark profile (copied into Cargo.toml from Rune's root manifest).
cargo build --profile perf --locked -j 4

rm -rf "$FINAL_APP"
mkdir -p "$FINAL_APP/Contents/MacOS"
cp "$CARGO_TARGET_DIR/perf/bench-rune" "$FINAL_APP/Contents/MacOS/BenchRune"
strip -x "$FINAL_APP/Contents/MacOS/BenchRune"

cat > "$FINAL_APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>BenchRune</string>
    <key>CFBundleIdentifier</key><string>dev.bench.rune</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>BenchRune</string>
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
