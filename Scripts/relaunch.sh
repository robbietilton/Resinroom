#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_root="${RESINROOM_BUILD_ROOT:-${TMPDIR:-/tmp}/Resinroom-build}"
# Release by default: slicing is ~100x slower unoptimized. RESINROOM_CONFIGURATION=Debug for debugging.
configuration="${RESINROOM_CONFIGURATION:-Release}"
if [ ! -d "$build_root/Build/Products/$configuration/Resinroom.app" ]; then
  printf '%s\n' 'Build first with: bash Scripts/build.sh' >&2
  exit 1
fi
# The user prefers relaunches to discard unsaved changes rather than prompt (2026-10-28).
swift Scripts/quit.swift --discard
bash Scripts/run.sh
printf '%s\n' 'Launched the latest Resinroom build.'
