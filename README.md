# Hornet Pulse GitHub Action

Runs a Hornet Pulse test after a deploy and fails the job when the run
failed or one of its thresholds did not hold.

1. In Hornet Pulse, open **API tokens** (owners and admins) and make a
   token. Store it as the repository secret `HORNET_PULSE_TOKEN`.
2. Add a step after the deploy:

```yaml
- uses: hornet-app/hornet-pulse-action@v1
  with:
    url: https://pulse.example.com
    token: ${{ secrets.HORNET_PULSE_TOKEN }}
    org: <organisation id>
    test: <test id>
    # timeout-minutes: 60
    # fail-on-threshold: true
```

Outputs: `run-id` and `report-url`. The summary is added to the job summary.

Other CI: `run.sh` needs only `curl` and `jq` and reads `HP_URL`,
`HP_TOKEN`, `HP_ORG`, `HP_TEST`, and optionally `HP_TIMEOUT_MINUTES`,
`HP_FAIL_ON_THRESHOLD` and `HP_POLL_SECONDS`.

A token may only list and read tests, start and stop runs, and read runs;
anything else answers 403.
