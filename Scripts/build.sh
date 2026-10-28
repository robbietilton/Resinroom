#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_root="${RESINROOM_BUILD_ROOT:-${TMPDIR:-/tmp}/Resinroom-build}"
xcodebuild -project Resinroom.xcodeproj -scheme Resinroom -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$build_root" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
printf '\nApp: %s\n' "$build_root/Build/Products/Debug/Resinroom.app"
