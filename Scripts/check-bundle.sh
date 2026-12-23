#!/bin/bash
# Usage: Scripts/check-bundle.sh <path to Cupo.app>
#
# Verifies a bundle made by bundle.sh. Exits 0 when every check passes. Otherwise it
# prints one error line naming the first failed check and exits 1; bad usage exits 2.
set -euo pipefail

BUNDLE_ID="net.fnxlabs.cupo"

fail() {
  echo "error: $*" >&2
  exit 1
}

if [[ $# -ne 1 ]]; then
  echo "usage: Scripts/check-bundle.sh <path to Cupo.app>" >&2
  exit 2
fi

app="$1"
[[ -d "$app" ]] || fail "there is no bundle at '$app'"
plist="$app/Contents/Info.plist"

# The property list comes first because the executable's name is read from it.
plutil -lint "$plist" >/dev/null 2>&1 \
  || fail "Contents/Info.plist is missing or is not a valid property list"

executable="$(plutil -extract CFBundleExecutable raw -o - "$plist" 2>/dev/null || true)"
[[ -n "$executable" ]] || fail "Info.plist does not name an executable (CFBundleExecutable)"
[[ -f "$app/Contents/MacOS/$executable" && -x "$app/Contents/MacOS/$executable" ]] \
  || fail "the executable Contents/MacOS/$executable is missing or not executable"

bundle_id="$(plutil -extract CFBundleIdentifier raw -o - "$plist" 2>/dev/null || true)"
[[ "$bundle_id" == "$BUNDLE_ID" ]] || fail "the bundle identifier is not $BUNDLE_ID"

icon="$(plutil -extract CFBundleIconFile raw -o - "$plist" 2>/dev/null || true)"
[[ -n "$icon" ]] || fail "Info.plist does not name an app icon (CFBundleIconFile)"
case "$icon" in
  *.icns) ;;
  *) icon="$icon.icns" ;;
esac
[[ -f "$app/Contents/Resources/$icon" ]] || fail "the app icon Contents/Resources/$icon is missing"

[[ -d "$app/Contents/Resources/en.lproj" ]] \
  || fail "en.lproj is missing from Contents/Resources"

# A broken seal prints its reason first, prefixed by the path; keep only that first line.
if ! verify_output="$(codesign --verify --deep --strict "$app" 2>&1)"; then
  reason="${verify_output%%$'\n'*}"
  reason="${reason#"$app: "}"
  fail "the code signature does not verify${reason:+: $reason}"
fi

# codesign -dv prints the signing identifier on stderr (plain -d omits it); sed keeps its value.
signed_as="$(codesign -dv "$app" 2>&1 | sed -n 's/^Identifier=//p' || true)"
[[ "$signed_as" == "$BUNDLE_ID" ]] || fail "the code signature identifier is not $BUNDLE_ID"

designated_req="$(codesign -dr - "$app" 2>&1 | sed -n 's/^# *designated => //p; s/^designated => //p' | head -n 1 || true)"
if [[ "$designated_req" == *"certificate"* && "$designated_req" != *"cdhash"* ]]; then
  echo "Designated requirement: stable (certificate-bound: $designated_req)"
else
  echo "Designated requirement: ad-hoc (${designated_req:-cdhash})"
fi

echo "Bundle check passed: $app"
