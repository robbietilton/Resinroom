#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_root="${RESINROOM_BUILD_ROOT:-${TMPDIR:-/tmp}/Resinroom-build}"
configuration="${RESINROOM_CONFIGURATION:-Release}"
app_path="$build_root/Build/Products/$configuration/Resinroom.app"
installed_path="$HOME/Applications/Resinroom.app"
if [ ! -d "$app_path" ]; then
  printf '%s\n' 'Build first with: bash Scripts/build.sh' >&2
  exit 1
fi
if [ -e "$installed_path" ]; then
  bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$installed_path/Contents/Info.plist" 2>/dev/null || true)
  if [ "$bundle_id" != 'com.robbietilton.Resinroom' ]; then
    printf '%s\n' 'Refusing to overwrite a different application at ~/Applications/Resinroom.app.' >&2
    exit 1
  fi
fi
# The user requested rebuilding/relaunching without unsaved-change prompts.
swift Scripts/quit.swift --discard
mkdir -p "$installed_path"
/usr/bin/rsync -a --delete "$app_path/" "$installed_path/"
/usr/bin/codesign --verify --deep --strict "$installed_path"
registration=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# Keep one stable runnable location; don't leave a temporary build as an Open With/Dock handler.
"$registration" -u "$app_path" || true
# Older Debug registrations otherwise compete with the stable installed app.
"$registration" -u "$build_root/Build/Products/Debug/Resinroom.app" || true
"$registration" -f "$installed_path"
open "$installed_path"
