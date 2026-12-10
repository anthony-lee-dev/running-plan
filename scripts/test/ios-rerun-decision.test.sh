#!/usr/bin/env bash
# Tests scripts/ci/rerun-decision.sh (issue #202): only a run whose failed jobs all never started (cancelled, no steps,
# no log) is retried; a real test failure, or a run cancelled on purpose, never is.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
script="$here/../ci/rerun-decision.sh"
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }

job() { # name conclusion step-count
  local steps="[]"
  if [[ "$3" -gt 0 ]]; then steps='[{"name":"s","conclusion":"success"}]'; fi
  printf '{"name":"%s","conclusion":"%s","steps":%s}' "$1" "$2" "$steps"
}
run() { # run-conclusion attempt job...
  local conc="$1" attempt="$2"; shift 2
  local jobs; jobs="$(IFS=,; echo "$*")"
  printf '{"conclusion":"%s","attempt":%s,"jobs":[%s]}' "$conc" "$attempt" "$jobs" | bash "$script"
}
check() { # want label run-args...
  local want="$1" label="$2"; shift 2
  local got; got="$(run "$@")"
  if [[ "$got" == "$want"* ]]; then ok "$label -> ${got%%:*}"; else bad "$label: got '$got', want $want"; fi
}

changes="$(job changes success 5)"
build="$(job build success 12)"
ios_fail="$(job ios failure 3)"
good="$(job 'ios-test (2/3)' success 15)"

check retry "a shard cancelled with no steps" failure 1 "$changes" "$build" "$(job 'ios-test (3/3)' cancelled 0)" "$good" "$ios_fail"
check retry "two shards never started, second attempt" failure 2 "$(job 'ios-test (1/3)' cancelled 0)" "$(job 'ios-test (3/3)' cancelled 0)" "$ios_fail"
check no "a shard that failed after running its steps" failure 1 "$(job 'ios-test (1/3)' failure 15)" "$ios_fail"
check no "one never started, another failed for real" failure 1 "$(job 'ios-test (1/3)' failure 15)" "$(job 'ios-test (3/3)' cancelled 0)" "$ios_fail"
check no "a cancelled shard that had run steps" failure 1 "$(job 'ios-test (1/3)' cancelled 9)" "$ios_fail"
check no "the whole run cancelled (superseded or by hand)" cancelled 1 "$(job 'ios-test (1/3)' cancelled 0)" "$(job ios cancelled 0)"
check no "the run passed" success 1 "$good" "$(job ios success 3)"
check no "the build failed" failure 1 "$(job build failure 12)" "$(job 'ios-test (1/3)' skipped 0)" "$ios_fail"
check no "retries used up (attempt 3)" failure 3 "$(job 'ios-test (3/3)' cancelled 0)" "$ios_fail"
check no "only the ios job failed" failure 1 "$good" "$ios_fail"
exit $((fails > 0))
