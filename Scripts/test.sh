#!/bin/bash
# Usage: Scripts/test.sh [extra swift-test arguments…]   e.g. Scripts/test.sh --filter Codex
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$CUPO_ROOT"
# The "+" form expands to nothing when the array is empty; a plain expansion of an
# empty array is an "unbound variable" error under `set -u` in macOS's bash 3.2.
exec swift test -j "$CUPO_JOBS" ${CUPO_SWIFT_TEST_FLAGS[@]+"${CUPO_SWIFT_TEST_FLAGS[@]}"} "$@"
