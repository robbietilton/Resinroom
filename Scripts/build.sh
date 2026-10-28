#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_root="${RESINROOM_BUILD_ROOT:-${TMPDIR:-/tmp}/Resinroom-build}"
# Release by default: slicing is ~100x slower unoptimized. RESINROOM_CONFIGURATION=Debug for debugging.
configuration="${RESINROOM_CONFIGURATION:-Release}"
xcodebuild -project Resinroom.xcodeproj -scheme Resinroom -configuration "$configuration" \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$build_root" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
printf '\nApp: %s\n' "$build_root/Build/Products/$configuration/Resinroom.app"
