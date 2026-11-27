#!/bin/bash
# Usage: Scripts/build.sh [debug|release] [extra swift-build arguments…]
set -euo pipefail
source "$(dirname "$0")/env.sh"
CONFIG="${1:-debug}"
[[ $# -gt 0 ]] && shift
cd "$CUPO_ROOT"
exec swift build -c "$CONFIG" -j "$CUPO_JOBS" "$@"
