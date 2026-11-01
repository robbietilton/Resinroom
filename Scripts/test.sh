#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test_root="${RESINROOM_TEST_ROOT:-${TMPDIR:-/tmp}/Resinroom-tests}"
export RESINROOM_IMPORT_HELPER="$(bash Scripts/build-import-helper.sh)"
swift test --scratch-path "$test_root"
