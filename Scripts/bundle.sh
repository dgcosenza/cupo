#!/bin/bash
# Usage: Scripts/bundle.sh [--open]
#
# Builds the release binaries and assembles build/Cupo.app from scratch, ad hoc signs it
# and verifies it with check-bundle.sh. CUPO_VERSION (default 1.0.0) and CUPO_BUILD
# (default the current YYYYMMDDHHMM) stamp the version keys of the bundle's Info.plist.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/env.sh"

fail() {
  echo "error: $*" >&2
  exit 1
}

OPEN_AFTER=0
for argument in "$@"; do
  case "$argument" in
    --open) OPEN_AFTER=1 ;;
    *)
      echo "usage: Scripts/bundle.sh [--open]" >&2
      exit 2
      ;;
  esac
done

VERSION="${CUPO_VERSION:-1.0.0}"
BUILD_NUMBER="${CUPO_BUILD:-$(date +%Y%m%d%H%M)}"
dotted_numbers='^[0-9]+(\.[0-9]+)*$'
[[ "$VERSION" =~ $dotted_numbers ]] \
  || fail "CUPO_VERSION must be dotted numbers such as 1.0.0, not '$VERSION'"
[[ "$BUILD_NUMBER" =~ $dotted_numbers ]] \
  || fail "CUPO_BUILD must be dotted numbers such as 202610111200, not '$BUILD_NUMBER'"

APP="$CUPO_ROOT/build/Cupo.app"
PROBE="$CUPO_ROOT/build/cupo-probe"

echo "Building the release binaries."
"$SCRIPT_DIR/build.sh" release || fail "the release build failed"

BIN_DIR="$(cd "$CUPO_ROOT" && swift build -c release --show-bin-path)" \
  || fail "could not find the release output folder"
[[ -x "$BIN_DIR/Cupo" ]] || fail "the release build did not produce $BIN_DIR/Cupo"
[[ -x "$BIN_DIR/cupo-probe" ]] || fail "the release build did not produce $BIN_DIR/cupo-probe"

echo "Assembling $APP."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" \
  || fail "could not create $APP"
cp "$BIN_DIR/Cupo" "$APP/Contents/MacOS/Cupo" || fail "could not copy the Cupo executable"
chmod 755 "$APP/Contents/MacOS/Cupo"
cp "$CUPO_ROOT/Resources/Info.plist" "$APP/Contents/Info.plist" \
  || fail "could not copy Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist" \
  || fail "could not stamp the version into Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist" \
  || fail "could not stamp the build number into Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo" || fail "could not write PkgInfo"
cp "$CUPO_ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns" \
  || fail "could not copy AppIcon.icns"
for lproj in "$CUPO_ROOT"/Resources/*.lproj; do
  [[ -d "$lproj" ]] || continue
  cp -R "$lproj" "$APP/Contents/Resources/" || fail "could not copy $(basename "$lproj")"
done

cp "$BIN_DIR/cupo-probe" "$PROBE" || fail "could not copy cupo-probe to build/"
chmod 755 "$PROBE"

echo "Signing ad hoc."
codesign --force --sign - --identifier net.fnxlabs.cupo "$APP" \
  || fail "ad hoc signing failed"

"$SCRIPT_DIR/check-bundle.sh" "$APP"

echo "Bundle ready: $APP ($(du -sh "$APP" | cut -f1))"

if [[ "$OPEN_AFTER" -eq 1 ]]; then
  open "$APP"
fi
