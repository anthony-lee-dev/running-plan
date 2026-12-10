#!/usr/bin/env bash
# Decides whether a finished ios-ci run should be re-run (issue #202). Reads `gh run view <id> --json conclusion,attempt,jobs`
# on stdin and prints "retry: <why>" or "no: <why>".
#
# A hosted macOS runner is sometimes assigned to a shard and never comes online: GitHub cancels the job 15 minutes later
# with no steps and no log, and the required `ios` check fails although no test ran. Only that is retried: every job that
# did not succeed (the `ios` report job aside) must be cancelled with no steps. A shard that failed after running steps,
# a failed build, or a run cancelled as a whole (a newer push, or by hand) is never retried, so a real failure still
# fails the PR. At most two retries (attempt 3 is the last).
set -uo pipefail
jq -r --arg last 3 '
  def notok: select(.name != "ios" and (.conclusion // "") != "success" and (.conclusion // "") != "skipped" and (.conclusion // "") != "");
  def never_started: (.conclusion == "cancelled") and ((.steps // []) | length == 0);
  [.jobs[] | notok] as $bad
  | if .conclusion != "failure" then "no: run concluded \(.conclusion)"
    elif (.attempt | tonumber) >= ($last | tonumber) then "no: attempt \(.attempt) is the last retry"
    elif ($bad | length) == 0 then "no: no job failed besides the report"
    elif ($bad | all(never_started)) then "retry: never started: \($bad | map(.name) | join(", "))"
    else "no: a job failed after it started: \($bad | map(select(never_started | not) | .name) | join(", "))"
    end'
