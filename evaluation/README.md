# Evaluation

This directory contains offline tests, API integration checks and controlled resilience experiments. Cloud evaluation scripts create synthetic data or change service/probe settings; they are not part of application deployment.

## Recorded results

### CI and frontend release — 2026-12-06

The [main CI run for `31e307c`](https://github.com/Jvio7-7/Gather/actions/runs/47685611120) passed all seven jobs: 54 unit/regression tests, typechecking, a static build, validation of five Terraform stacks and four cloud deployment jobs. The [frontend verification job](https://github.com/Jvio7-7/Gather/actions/runs/47685611120/job/146196999352) passed **106/106 endpoint-file checks**: 53 exported pages/assets on each provider matched the shared artifact over HTTPS.

That historical build embedded the direct AWS API URL. Artifact parity proves both frontends served the same files; it does not prove browser-to-API failover. The current CI configuration uses `https://api.gather-up.ca`; it requires a new build and deployment to change the browser's API target. The results below describe independently tested DNS and backend behavior.

### Backend recovery — 2026-11-29

Both directions of [`final-failover.ps1`](final-failover.ps1) reported `FINAL PASS` in the recorded deployment logs.

| Check | Azure Function App stopped | AWS health/user-replication throttled |
| --- | :---: | :---: |
| Both DNS planes return both clouds before injection | PASS | PASS |
| Unhealthy endpoint excluded by Route 53 and Traffic Manager | PASS | PASS |
| Synthetic user created and authenticated on survivor | PASS | PASS |
| Recovery alert fired and cleared | PASS | PASS |
| Both endpoints restored to DNS routing | PASS | PASS |
| User recovered on returning cloud without manual reconciliation | PASS | PASS |

These were single controlled trials. The AWS scenario throttled only the health and user-replication Lambda functions; the Azure scenario stopped its Function App. They are not complete cloud/region outages or statistical RTO/RPO measurements.

### Frontend DNS failover and failback — 2026-12-06

Both directions of [`frontend-failover.ps1`](frontend-failover.ps1) reported `FINAL PASS`. It changes the selected Route 53 probe to a missing path and the selected Traffic Manager probe to an invalid Host header, then restores the original settings. Both hosting services remain running.

| Observation | AWS probe fault | Azure probe fault |
| --- | --- | --- |
| Target Route 53 observations / Traffic Manager | 0/16 successful / Degraded | 0/16 successful / Degraded |
| Survivor observations / Traffic Manager | 16/16 successful / Online | 16/16 successful / Online |
| Route 53 survivor-only sample | 10/10 Azure | 10/10 AWS |
| Traffic Manager survivor-only sample | 10/10 Azure | 10/10 AWS |
| Direct survivor and public HTTPS | 200 | 200 |
| Restored monitors | Both 16/16 / Online | Both 16/16 / Online |
| Both DNS planes return both frontends again | PASS | PASS |

The survivor-only result was observed in two consecutive ten-query samples per routing plane. These trials establish automatic DNS endpoint exclusion and readmission after probe restoration. They do not establish a hosting outage, continuous end-user availability or measured frontend RTO.

## Running the checks

### Offline tests

From the repository root:

```powershell
npm ci
npm ci --prefix lambda/layer/nodejs --omit=dev
npm run test:unit
```

The suite loads real application modules with mocked databases, peers and timers. It covers password/card helpers, notification authorization, SQL reconnection, cancelled/past bookings, frontend loading failures and incomplete or failed reconciliation. The frontend harness executes page callbacks without a browser.

Dependency checks are separate:

```powershell
npm audit --omit=dev
npm audit --prefix lambda/layer/nodejs --package-lock-only --omit=dev
npm audit --prefix azure-functions --package-lock-only --omit=dev
```

Audit results depend on the advisory database at execution time.

### Frontend release comparison

[`verify_frontend_release.py`](../scripts/verify_frontend_release.py) compares exported page indexes, Next.js static assets and navigation payloads with both direct origins, using the shared hostname for HTTPS and TLS verification. It retries propagation mismatches and fails if they persist. Use the exact deployed export, not a separately rebuilt version:

```powershell
python scripts/verify_frontend_release.py --root out --public-host www.gather-up.ca --aws-host d3nzov0whmpkee.cloudfront.net --azure-host happy-flower-084b58b00.5.azurestaticapps.net
```

This check makes public GET requests and does not mutate DNS or databases.

### Backend trial

Review the deployment identifiers and use an isolated test environment. The script stops the Azure Function App or throttles the AWS health/user-replication functions, and restores the original service settings in `finally`.

```powershell
.\evaluation\final-failover.ps1 -DownCloud Azure -AllowOutage
.\evaluation\final-failover.ps1 -DownCloud AWS -AllowOutage
```

Run one direction at a time after both clouds are healthy. Do not interrupt an active trial; if restoration fails, restore the affected service before continuing. The test retains its synthetic user as evidence.

### Frontend probe-fault trial

Run only against the configured Gather lab. The script checks cloud identities, endpoints, records and monitors before changing probe settings. It changes public DNS routing without stopping hosting, changing DNS weights or touching API/database resources.

```powershell
.\evaluation\frontend-failover.ps1 -DownCloud AWS -AllowProbeFaults
.\evaluation\frontend-failover.ps1 -DownCloud Azure -AllowProbeFaults
```

Run one direction at a time with both frontends healthy, without concurrent deployments or Terraform applies. The script restores probe settings in `finally`; do not force-stop it. If restoration fails, restore the selected Route 53 resource path to `/` and its Traffic Manager endpoint custom headers to empty.

### Other tools

| Path | Purpose | Status |
| --- | --- | --- |
| [`integration-test/integration-test.ps1`](integration-test/integration-test.ps1) | API user journey, business rules and peer data checks | Creates real test rows; exits nonzero if checks fail |
| [`RTO/four-cell-rto-measurement.ps1`](RTO/four-cell-rto-measurement.ps1) | Authoritative-DNS exclusion/readmission timing | Historical experiment; not end-user downtime |
| [`RPO/measure-rpo.ps1`](RPO/measure-rpo.ps1) | Peer login visibility before/after manual reconciliation | Historical experiment; automatic recovery can overlap the observations |
| [`loadtest/loadtest.js`](loadtest/loadtest.js) | k6 health and registration load | Creates synthetic users and writes a tagged summary |

For integration tests, set `GATHER_AWS_API_BASE` and `GATHER_AZURE_API_BASE` to the intended test APIs. The historical RTO/RPO scripts require additional `GATHER_*` values and `GATHER_ALLOW_CHAOS_TESTS=YES`. They lack the final scripts' failure-safe restoration and preservation of original Lambda concurrency. Keep them as reference experiments; use the final trial scripts for current functional validation.

With k6 installed, run from `evaluation/loadtest/`:

```powershell
k6 run -e BASE=https://your-test-api.example.com -e RUN=aws-run1 loadtest.js
```

The six checked-in `loadtest-summary-*.json` files have no recorded commit/environment provenance. Treat them as historical data, not measurements of the current deployment.

## Test data

Use synthetic accounts and payment data. Evaluation emails use prefixes such as `e2e-`, `rpo-`, `rpo-final-` and `load-`. Before removing rows, confirm the target database and foreign-key dependencies on both clouds. Generated CSVs are excluded from Git.
