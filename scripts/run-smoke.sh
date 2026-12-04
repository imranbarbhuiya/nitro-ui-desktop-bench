#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ ! -x "$ROOT/build/bench-runner" ]; then
  "$ROOT/runner/build.sh"
fi
exec "$ROOT/build/bench-runner" --profile smoke "$@"
