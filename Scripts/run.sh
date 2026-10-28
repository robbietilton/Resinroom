#!/bin/bash
set -euo pipefail
build_root="${RESINROOM_BUILD_ROOT:-${TMPDIR:-/tmp}/Resinroom-build}"
app_path="$build_root/Build/Products/Debug/Resinroom.app"
if [ ! -d "$app_path" ]; then
  printf '%s\n' 'Build first with: bash Scripts/build.sh' >&2
  exit 1
fi
open "$app_path"
