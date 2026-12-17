#!/usr/bin/env bash
# Builds every Windows app into build/windows/ and the Windows runner into target/runner-windows/.
# Run from Git Bash. The whole build runs at below-normal priority on at most half the logical cores.
#
#   bash scripts/windows/build-all.sh [app ...]     # apps: web wpf winui nitro-ui electron tauri gpui runner
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ROOT_W="$(cd "$ROOT" && (pwd -W 2>/dev/null || pwd))"

# Re-run this script at below-normal priority; every process it starts inherits the priority class. `start /wait`
# does not pass the exit code on, so the low-priority run writes it to a file and this one exits with it.
if [ -z "${BENCH_LOW_PRIORITY:-}" ]; then
  export BENCH_LOW_PRIORITY=1
  BENCH_BUILD_STATUS="$(mktemp)"
  export BENCH_BUILD_STATUS
  cmd.exe //c start '""' //b //wait //belownormal "$(cygpath -w "$(command -v bash)")" "$ROOT_W/scripts/windows/build-all.sh" "$@"
  status="$(cat "$BENCH_BUILD_STATUS")"
  rm -f "$BENCH_BUILD_STATUS"
  exit "${status:-1}"
fi
if [ -n "${BENCH_BUILD_STATUS:-}" ]; then
  trap 'echo $? > "$BENCH_BUILD_STATUS"' EXIT
fi

CORES="$(nproc)"
JOBS=$(( CORES / 2 > 0 ? CORES / 2 : 1 ))
export CARGO_BUILD_JOBS="$JOBS"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
OUT="$ROOT/build/windows"
mkdir -p "$OUT"

APPS=("$@")
if [ ${#APPS[@]} -eq 0 ]; then
  APPS=(web wpf winui nitro-ui electron tauri gpui runner)
fi

dotnet_publish() { # <app dir> <project> <output folder>
  rm -rf "$OUT/$3"
  (cd "$ROOT/apps/$1" && MSYS_NO_PATHCONV=1 dotnet publish "$2" -c Release -o "$ROOT_W/build/windows/$3" "/m:$JOBS")
}

for app in "${APPS[@]}"; do
  echo "== $app (jobs $JOBS, below-normal priority)"
  case "$app" in
    web)
      (cd "$ROOT/apps/web" && bun install --frozen-lockfile && bun run build)
      ;;
    wpf)
      dotnet_publish wpf BenchWpf.csproj BenchWpf
      ;;
    winui)
      dotnet_publish winui BenchWinUI.csproj BenchWinUI
      ;;
    nitro-ui)
      (cd "$ROOT/apps/nitro-ui-windows" && bun install --frozen-lockfile && bunx nitro-ui-windows build --release)
      rm -rf "$OUT/BenchNitroUI"
      cp -r "$ROOT/apps/nitro-ui-windows/windows/build/Release" "$OUT/BenchNitroUI"
      ;;
    electron)
      bash "$ROOT/apps/electron/build-windows.sh"
      ;;
    tauri)
      bash "$ROOT/apps/tauri/build-windows.sh"
      ;;
    gpui)
      bash "$ROOT/apps/gpui/build-windows.sh"
      ;;
    runner)
      (cd "$ROOT/runner-windows" && CARGO_TARGET_DIR="$ROOT_W/target/runner-windows" cargo build --release --locked)
      ;;
    *)
      echo "Unknown app: $app" >&2
      exit 2
      ;;
  esac
done
echo "Built: ${APPS[*]}"
