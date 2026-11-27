#!/bin/bash
# Runs the app's own interface self-test against the debug build and reports the result.
#
#   Scripts/dev/selftest.sh [<report path>]
#
# Builds nothing: build first with Scripts/build.sh. The app starts in demo mode, drives its own windows and controls,
# writes the JSON report (an array of {step, status, detail}, status being passed, failed or inconclusive), prints one
# summary line, and lists the failed and the inconclusive steps. It exits with 0 when every step passed, 1 when a step
# failed, and 3 when no step failed but some could not run undisturbed because another application held the focus.
# The report defaults to $TMPDIR/cupo-selftest/report.json; a relative path is taken from the folder the script is started in.
# The run holds the lock of Scripts/dev/snapshot.sh, so the two never overlap. A run that has not finished after
# 120 seconds is stopped; only the process this script started is ever signalled.
set -euo pipefail
source "$(dirname "$0")/../env.sh"

[[ $# -le 1 ]] || { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
work="${TMPDIR:-/tmp}/cupo-selftest"
report="${1:-$work/report.json}"
mkdir -p "$(dirname "$report")"
report="$(cd "$(dirname "$report")" && pwd)/$(basename "$report")"
rm -f "$report"
stdout_log="$(dirname "$report")/selftest.stdout.log"
stderr_log="$(dirname "$report")/selftest.stderr.log"

cd "$CUPO_ROOT"
bin_dir="$("$CUPO_ROOT/Scripts/build.sh" debug --show-bin-path)"
app="$bin_dir/Cupo"
[[ -x "$app" ]] || { echo "error: $app not found — run Scripts/build.sh first" >&2; exit 1; }

# One snapshot or self-test at a time on this machine: overlapping app instances disturb each other.
lock="${TMPDIR:-/tmp}/cupo-snapshot.lock"
waited=0
until mkdir "$lock" 2>/dev/null; do
  holder="$(cat "$lock/pid" 2>/dev/null || true)"
  if [[ -n "$holder" ]] && ! kill -0 "$holder" 2>/dev/null; then
    rm -rf "$lock"          # the holder is gone; its lock is stale
    continue
  fi
  if [[ $waited -ge 180 ]]; then
    echo "error: another snapshot or self-test has been running for three minutes; try again later" >&2
    exit 1
  fi
  sleep 2
  waited=$((waited + 2))
done
echo $$ > "$lock/pid"

pid=""
cleanup() {
  if [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
  fi
  rm -rf "$lock"
}
trap cleanup EXIT

# True while the process runs. A process that has exited but has not been collected (a zombie) counts as exited.
app_running() {
  local state
  state="$(ps -o stat= -p "$1" 2>/dev/null | tr -d ' ' || true)"
  [[ -n "$state" && "$state" != Z* ]]
}

"$app" --demo --ui-selftest --selftest-report "$report" >"$stdout_log" 2>"$stderr_log" &
pid=$!

# The run is polled once a second rather than watched by a timer process, so no helper outlives this script.
deadline=$(( $(date +%s) + 120 ))
timed_out=0
while app_running "$pid"; do
  if [[ $(date +%s) -ge $deadline ]]; then
    timed_out=1
    kill "$pid" 2>/dev/null || true
    break
  fi
  sleep 1
done
status=0
wait "$pid" || status=$?
pid=""
if [[ $timed_out -eq 1 ]]; then
  echo "error: the self-test did not finish within 120 seconds and was stopped." >&2
  exit 1
fi

cat "$stdout_log"
failures="$(grep '^FAILED' "$stderr_log" || true)"
if [[ -n "$failures" ]]; then
  echo "Failing steps:"
  echo "$failures" | sed 's/^/  /'
fi
inconclusive="$(grep '^INCONCLUSIVE' "$stderr_log" || true)"
if [[ -n "$inconclusive" ]]; then
  echo "Inconclusive steps (another application held the focus; they say nothing about the app):"
  echo "$inconclusive" | sed 's/^/  /'
fi
if [[ ! -s "$report" ]]; then
  echo "error: no report was written to $report; last lines of $stderr_log:" >&2
  tail -n 20 "$stderr_log" >&2 || true
fi
echo "Report: $report"
exit "$status"
