#!/bin/bash
# Toolchain environment for building Cupo. Source this file; do not execute it.
#
# This Mac has the Command Line Tools but no Xcode. Two consequences:
#   1. The macOS 27 SDK declares SwiftUI's @State as a macro whose compiler
#      plugin (SwiftUIMacros) ships only with Xcode, so we build against the
#      macOS 26 SDK, where @State is still a plain property wrapper.
#   2. SwiftPM does not add the Swift Testing macro plugin on its own, so
#      test.sh passes its path explicitly.
# With a full Xcode selected, neither workaround is applied.

CUPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
export CUPO_ROOT

CUPO_DEVELOPER_DIR="$(xcode-select -p 2>/dev/null || true)"
CUPO_SWIFT_TEST_FLAGS=()

if [[ "$CUPO_DEVELOPER_DIR" == *CommandLineTools* ]]; then
  if [[ -z "${SDKROOT:-}" ]]; then
    for candidate in "$CUPO_DEVELOPER_DIR"/SDKs/MacOSX26.sdk "$CUPO_DEVELOPER_DIR"/SDKs/MacOSX26.*.sdk; do
      if [[ -d "$candidate" ]]; then
        export SDKROOT="$candidate"
        break
      fi
    done
  fi
  CUPO_TESTING_PLUGINS="$CUPO_DEVELOPER_DIR/usr/lib/swift/host/plugins/testing"
  if [[ -d "$CUPO_TESTING_PLUGINS" ]]; then
    # shellcheck disable=SC2034 # Exported via sourcing for Scripts/test.sh
    CUPO_SWIFT_TEST_FLAGS=(-Xswiftc -plugin-path -Xswiftc "$CUPO_TESTING_PLUGINS")
  fi
fi

# Parallel compile jobs. Kept low by default: this is an 8 GB machine.
CUPO_JOBS="${CUPO_JOBS:-2}"
export CUPO_JOBS
