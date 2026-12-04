#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GPUI_DIR="$ROOT/apps/gpui"
FINAL_APP="$ROOT/build/apps/BenchGPUI.app"

export CARGO_TARGET_DIR="$ROOT/target/gpui"
export CARGO_BUILD_JOBS=4

CARGO_EXTRA_ARGS=()
SHADER_MODE="precompiled"

if xcrun metal --version >/dev/null 2>&1; then
  SHADER_MODE="precompiled"
elif [ "${GPUI_ALLOW_RUNTIME_SHADERS:-0}" = "1" ]; then
  SHADER_MODE="runtime_shaders"
  CARGO_EXTRA_ARGS=(--features runtime-shaders)
  echo "WARNING: Xcode MetalToolchain is not installed." >&2
  echo "WARNING: Building GPUI with non-default 'runtime_shaders' fallback (GPUI_ALLOW_RUNTIME_SHADERS=1)." >&2
  echo "WARNING: Results will be prominently labeled [runtime_shaders] and are not GPUI's default build." >&2
  echo "WARNING: To use precompiled shaders, run: xcodebuild -downloadComponent MetalToolchain" >&2
else
  cat >&2 <<'MSG'
ERROR: Xcode's optional MetalToolchain component is not installed (`xcrun metal --version` failed).
GPUI's default release build precompiles Metal shaders at build time and requires MetalToolchain.

Install it with:
  xcodebuild -downloadComponent MetalToolchain

Or, if you intentionally want the non-default runtime-compiled shader fallback
(labeled [runtime_shaders] in benchmark output and charts), re-run with:
  GPUI_ALLOW_RUNTIME_SHADERS=1 ./apps/gpui/build.sh
  (or pass --allow-runtime-shaders to ./bench)
MSG
  exit 1
fi

cd "$GPUI_DIR"
cargo build --release -j 4 ${CARGO_EXTRA_ARGS[@]+"${CARGO_EXTRA_ARGS[@]}"}

rm -rf "$FINAL_APP"
mkdir -p "$FINAL_APP/Contents/MacOS"
cp "$CARGO_TARGET_DIR/release/bench-gpui" "$FINAL_APP/Contents/MacOS/BenchGPUI"
strip -x "$FINAL_APP/Contents/MacOS/BenchGPUI"

cat > "$FINAL_APP/Contents/Info.plist" <<PLIST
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
    <key>BenchGPUIShaderMode</key><string>${SHADER_MODE}</string>
</dict>
</plist>
PLIST

printf 'APPL????' > "$FINAL_APP/Contents/PkgInfo"
codesign --force --sign - "$FINAL_APP" >/dev/null 2>&1
echo "Built $FINAL_APP (shader_mode=$SHADER_MODE)"
