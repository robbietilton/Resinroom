#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_root="${RESINROOM_BUILD_ROOT:-${TMPDIR:-/tmp}/Resinroom-build}"
if [ ! -d "$build_root/Build/Products/Debug/Resinroom.app" ]; then
  printf '%s\n' 'Build first with: bash Scripts/build.sh' >&2
  exit 1
fi
swift Scripts/quit.swift
bash Scripts/run.sh
printf '%s\n' 'Launched the latest Resinroom build.'
