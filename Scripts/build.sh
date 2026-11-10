#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_root="${RESINROOM_BUILD_ROOT:-${TMPDIR:-/tmp}/Resinroom-build}"
# Release by default: slicing is ~100x slower unoptimized. RESINROOM_CONFIGURATION=Debug for debugging.
configuration="${RESINROOM_CONFIGURATION:-Release}"
# Sign with this Mac's Developer ID when it has one, as releases are, so development runs like what ships.
# On macOS 27.0 a rebuild can still lose the Local Network permission (Settings shows it on, connections fail);
# turning Resinroom off and on in Privacy & Security → Local Network restores it. RESINROOM_SIGN_IDENTITY=- forces
# ad-hoc. The identity is found at build time, never stored here.
identity="${RESINROOM_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
  | awk '/"Developer ID Application:/ { print $2; exit }')}"
identity="${identity:--}"
xcodebuild -project Resinroom.xcodeproj -scheme Resinroom -configuration "$configuration" \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$build_root" \
  CODE_SIGN_IDENTITY="$identity" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
printf '\nApp: %s\n' "$build_root/Build/Products/$configuration/Resinroom.app"
