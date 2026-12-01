#!/usr/bin/env bash
# Starts a Hornet Pulse test, waits for it, prints the summary, and exits
# non-zero when the run failed or a threshold did not hold.
# Needs curl and jq; works in any CI with these variables set:
#   HP_URL, HP_TOKEN, HP_ORG, HP_TEST
#   HP_TIMEOUT_MINUTES (60), HP_FAIL_ON_THRESHOLD (true), HP_POLL_SECONDS (10)
set -euo pipefail

: "${HP_URL:?HP_URL is required}" "${HP_TOKEN:?HP_TOKEN is required}"
: "${HP_ORG:?HP_ORG is required}" "${HP_TEST:?HP_TEST is required}"
timeout=$(( ${HP_TIMEOUT_MINUTES:-60} * 60 ))
poll=${HP_POLL_SECONDS:-10}
base="${HP_URL%/}/api/v1/orgs/$HP_ORG"

call() { # method path -> body on stdout; fails with the API's message
  local out code
  out=$(mktemp)
  code=$(curl -sS -o "$out" -w '%{http_code}' -X "$1" -H "Authorization: Bearer $HP_TOKEN" \
    -H 'Accept: application/json' "$base$2") || { rm -f "$out"; return 1; }
  if [ "$code" -ge 300 ]; then
    echo "::error::Hornet Pulse answered $code: $(jq -r '.detail // .title // .' <"$out" 2>/dev/null || cat "$out")" >&2
    rm -f "$out"
    return 1
  fi
  cat "$out"
  rm -f "$out"
}

run=$(call POST "/tests/$HP_TEST/runs")
id=$(jq -r .id <<<"$run")
report="${HP_URL%/}/runs/$id"
echo "Started run $id: $report"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  { echo "run-id=$id"; echo "report-url=$report"; } >>"$GITHUB_OUTPUT"
fi

waited=0
status=$(jq -r .status <<<"$run")
while [[ ! "$status" =~ ^(finished|failed|aborted)$ ]]; do
  if [ "$waited" -ge "$timeout" ]; then
    echo "::error::Gave up waiting after ${HP_TIMEOUT_MINUTES:-60} minutes; the run is still $status: $report"
    exit 1
  fi
  sleep "$poll"
  waited=$((waited + poll))
  run=$(call GET "/runs/$id")
  new=$(jq -r .status <<<"$run")
  [ "$new" != "$status" ] && echo "Run is $new"
  status=$new
done

summary=$(jq -r '
  def ms: if . == null then "-" else (. * 10 | round / 10 | tostring) + " ms" end;
  if .summary == null then "No results." else
  .summary.overall as $o |
  "| Requests | Requests/s | p95 | p99 | Errors | Apdex |\n|---|---|---|---|---|---|\n" +
  "| \($o.requests) | \($o.rps * 10 | round / 10) | \($o.p95Ms | ms) | \($o.p99Ms | ms) | \($o.errorRate * 1000 | round / 10)% | \($o.apdex.score * 100 | round / 100) |" +
  (if (.summary.thresholds | length) > 0 then
    "\n\n| Threshold | Held |\n|---|---|\n" +
    ([.summary.thresholds[] | "| \(.threshold.metric) \(.threshold.op) \(.threshold.value) | \(if .passed then "yes" else "no" end) |"] | join("\n"))
  else "" end) end' <<<"$run")
printf '\n%s\n\nReport: %s\n' "$summary" "$report"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '### Hornet Pulse: %s\n\n%s\n\n[Report](%s)\n' "$status" "$summary" "$report" >>"$GITHUB_STEP_SUMMARY"
fi

if [ "$status" != finished ]; then
  echo "::error::The run $status: $(jq -r '.reason // "no reason given"' <<<"$run")"
  exit 1
fi
failed=$(jq '[.summary.thresholds[]? | select(.passed | not)] | length' <<<"$run")
if [ "$failed" -gt 0 ] && [ "${HP_FAIL_ON_THRESHOLD:-true}" = true ]; then
  echo "::error::$failed threshold(s) did not hold."
  exit 1
fi
echo "The run finished and every threshold held."
