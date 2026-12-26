#!/bin/bash
# Usage: Scripts/lint.sh
#
# Repository checks shared by .github/workflows/security.yml and Scripts/ci-local.sh.
# It uses only bash 3.2, git and the tools that ship with macOS; it needs no install
# and makes no network request.
#
#   1. Swift files under Sources/ (except Sources/cupo-probe) must not contain
#      try!, fatalError(, print( or an insecure http:// URL.
#   2. Tracked text files must not contain trailing horizontal whitespace.
#   3. Tracked text files must end with a newline.
#   4. Tracked YAML files must not contain tab characters.
#
# Exit status is 0 when every check passes, 1 with a list of findings otherwise.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/env.sh"
cd "$CUPO_ROOT" || exit 1

status=0

report() {
  printf 'lint: FAIL %s\n' "$1" >&2
  status=1
}

# The probe is a command-line diagnostic: printing is its purpose, so the
# language and URL checks do not apply to it.
swift_files=$(git ls-files -- Sources | grep '\.swift$' | grep -v '^Sources/cupo-probe/' || true)

forbidden() {
  label="$1"
  needle="$2"
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    hits=$(grep -n -F -- "$needle" "$file" 2>/dev/null) || continue
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      report "$label: $file:$line"
    done <<< "$hits"
  done <<< "$swift_files"
}

forbidden 'try! in a source file' 'try!'
forbidden 'fatalError( in a source file' 'fatalError('
forbidden 'print( in a source file' 'print('
forbidden 'insecure http:// URL in a source file' 'http://'

trailing=$(git grep -n -I -E '[[:blank:]]+$' -- . 2>/dev/null) || true
while IFS= read -r line; do
  [ -n "$line" ] || continue
  report "trailing whitespace: $line"
done <<< "$trailing"

while IFS= read -r file; do
  [ -n "$file" ] || continue
  [ -f "$file" ] || continue
  [ -s "$file" ] || continue
  # grep -I ignores binary files; an empty or blank-only file is skipped too.
  grep -Iq . "$file" 2>/dev/null || continue
  last=$(tail -c 1 "$file" | od -An -tuC | tr -d '[:space:]')
  [ "$last" = "10" ] || report "file without a final newline: $file"
done <<< "$(git ls-files)"

tab=$(printf '\t')
yaml_files=$(git ls-files -- '*.yml' '*.yaml' || true)
while IFS= read -r file; do
  [ -n "$file" ] || continue
  hits=$(grep -n -F "$tab" "$file" 2>/dev/null) || continue
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    report "tab in YAML: $file:$line"
  done <<< "$hits"
done <<< "$yaml_files"

if [ "$status" -eq 0 ]; then
  printf 'lint: PASS\n'
fi
exit "$status"
