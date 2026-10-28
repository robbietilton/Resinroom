#!/bin/bash
set -euo pipefail
build_root="${RESINROOM_BUILD_ROOT:-${TMPDIR:-/tmp}/Resinroom-build}"
# Release by default: slicing is ~100x slower unoptimized. RESINROOM_CONFIGURATION=Debug for debugging.
configuration="${RESINROOM_CONFIGURATION:-Release}"
app_path="$build_root/Build/Products/$configuration/Resinroom.app"
if [ ! -d "$app_path" ]; then
  printf '%s\n' 'Build first with: bash Scripts/build.sh' >&2
  exit 1
fi
open "$app_path"
