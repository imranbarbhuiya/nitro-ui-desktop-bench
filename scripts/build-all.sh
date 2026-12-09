#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PRUNE="${PRUNE_INTERMEDIATES:-0}"

"$ROOT/runner/build.sh"
"$ROOT/apps/appkit/build.sh"
"$ROOT/apps/swiftui/build.sh"

(cd "$ROOT/apps/web" && bun install --frozen-lockfile --ignore-scripts && bun run build)
(cd "$ROOT/apps/electron" && npm ci --no-audit --no-fund && "$ROOT/apps/electron/build.sh")

"$ROOT/apps/tauri/build.sh"
if [ "$PRUNE" = "1" ]; then rm -rf "$ROOT/target/tauri"; fi

"$ROOT/apps/gpui/build.sh"
if [ "$PRUNE" = "1" ]; then rm -rf "$ROOT/target/gpui"; fi

"$ROOT/apps/rune/build.sh"
if [ "$PRUNE" = "1" ]; then rm -rf "$ROOT/target/rune"; fi

"$ROOT/apps/electrobun/build.sh"
if [ "$PRUNE" = "1" ]; then rm -rf "$ROOT/apps/electrobun/build" "$ROOT/apps/electrobun/artifacts"; fi

(cd "$ROOT/apps/nitro-ui" && bun install --frozen-lockfile --ignore-scripts && "$ROOT/apps/nitro-ui/build.sh")
if [ "$PRUNE" = "1" ]; then rm -rf "$ROOT/build/nitro-swift-scratch" "$ROOT/apps/nitro-ui/macos/build"; fi

echo "All apps built under $ROOT/build/apps"
ls -lh "$ROOT/build/apps"
