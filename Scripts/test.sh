#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test_root="${RESINROOM_TEST_ROOT:-${TMPDIR:-/tmp}/Resinroom-tests}"
swift test --scratch-path "$test_root"
