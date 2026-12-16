#!/usr/bin/env bash
# Runs the Windows benchmark over the apps in build/windows/.
#
#   bash scripts/windows/run.sh smoke [runner options]   # results/windows-smoke/
#   bash scripts/windows/run.sh full  [runner options]   # results/windows-full/ (copy to docs/results/ to publish)
#
# The runner waits for 60 s without keyboard or mouse input before every sample and reruns a sample during which
# the PC was used, so start it and leave the PC alone. Runner options: --apps a,b --out <dir> --idle-gate-s <s> ...
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ROOT_W="$(cd "$ROOT" && (pwd -W 2>/dev/null || pwd))"
PROFILE="${1:-smoke}"
shift || true

RUNNER="$ROOT/target/runner-windows/release/bench-runner-windows.exe"
if [ ! -x "$RUNNER" ]; then
  bash "$ROOT/scripts/windows/build-all.sh" runner
fi
# Recorded in meta.json (the runner does not start dotnet itself).
if [ -z "${BENCH_DOTNET_SDK:-}" ] && command -v dotnet >/dev/null 2>&1; then
  BENCH_DOTNET_SDK="$(dotnet --version 2>/dev/null || true)"
  export BENCH_DOTNET_SDK
fi
EXTRA=()
if [ ! -x "$ROOT/build/windows/BenchRNW/BenchRNW.exe" ]; then
  EXTRA+=(--unsupported "react-native-windows=not built: RNW 0.85 needs Visual Studio 18.6+ with the UWP workload (spec/FAIRNESS.md, W7)")
fi
cd "$ROOT_W"
exec "$RUNNER" --profile "$PROFILE" "${EXTRA[@]}" "$@"
