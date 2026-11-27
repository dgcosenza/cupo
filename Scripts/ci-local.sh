#!/bin/bash
# Usage: Scripts/ci-local.sh
#
# Runs the same checks as the CI workflow, in the same order: repository lint,
# debug build, then the full test suite. Use it before a push so the first
# GitHub run is green. It takes no arguments; pass --filter to Scripts/test.sh
# directly while iterating on one suite.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/env.sh"
cd "$CUPO_ROOT"

printf '==> lint\n'
bash Scripts/lint.sh

printf '==> build\n'
bash Scripts/build.sh

printf '==> test\n'
bash Scripts/test.sh

printf 'Local CI passed.\n'
