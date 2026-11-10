#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
helper_root="${RESINROOM_IMPORT_BUILD_ROOT:-/tmp/resinroom-import-build}"
if command -v cargo >/dev/null 2>&1; then
  cargo_command="$(command -v cargo)"
elif [ -x /private/tmp/resinroom-cargo/bin/cargo ]; then
  cargo_command=/private/tmp/resinroom-cargo/bin/cargo
  export CARGO_HOME=/private/tmp/resinroom-cargo RUSTUP_HOME=/private/tmp/resinroom-rustup
else
  echo 'Rust is required to build the bundled model importer. Install the stable Rust toolchain, then rebuild.' >&2
  exit 1
fi
mkdir -p "$helper_root"
if ! CARGO_TARGET_DIR="$helper_root" "$cargo_command" build --release --locked --manifest-path ImportHelper/Cargo.toml > "$helper_root/build.log" 2>&1; then
  tail -50 "$helper_root/build.log" >&2
  exit 1
fi
helper_binary="$helper_root/release/resinroom-import"
if [ -n "${1:-}" ]; then
  mkdir -p "$(dirname "$1")"
  install -m 755 "$helper_binary" "$1"
  # Same identity as the app (Xcode sets it for this build phase). Notarization needs Developer ID, the hardened
  # runtime and a secure timestamp on every program in the bundle; the timestamp only for archives (it's a network call).
  identity="${EXPANDED_CODE_SIGN_IDENTITY:--}"
  if [ "$identity" = "-" ]; then
    /usr/bin/codesign --force --sign - "$1" >&2
  elif [ "${ACTION:-}" = "install" ]; then
    /usr/bin/codesign --force --sign "$identity" --options runtime --timestamp "$1" >&2
  else
    /usr/bin/codesign --force --sign "$identity" --options runtime "$1" >&2
  fi
else
  printf '%s\n' "$helper_binary"
fi
