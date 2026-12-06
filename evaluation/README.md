# Evaluation

Gather's evaluation suite covers application logic, cross-cloud behavior, load and controlled failure recovery. These scripts are not deployed as part of the application.

## Final resilience verification

`final-failover.ps1` validates a single controlled backend outage per direction in the Gather deployment. It checks both DNS routing planes, health monitoring, failover, failback and recovery of a synthetic user created during the outage, without calling manual reconciliation.

**Run only in an isolated test environment.** The Azure scenario stops the Function App. The AWS scenario temporarily throttles the health and user-replication Lambda functions. Confirm the target account, hard-coded deployment identifiers and credentials before execution. The script attempts to restore the original service state in `finally`; do not interrupt it during an outage, and restore services manually if restoration fails.

From the repository root, after reviewing and unblocking the downloaded script if necessary:

```powershell
.\evaluation\final-failover.ps1 -DownCloud Azure -AllowOutage
.\evaluation\final-failover.ps1 -DownCloud AWS -AllowOutage
```

Run one direction at a time, after both clouds are healthy. Both scenarios reported `FINAL PASS` in the 2026-11-29 deployment logs. This is functional evidence, not a measurement of a complete cloud or region outage.

## Frontend release verification

The main CI workflow downloads one static export artifact in both frontend CD jobs. After both deployments complete, `scripts/verify_frontend_release.py` checks the two direct endpoints with the shared `www` hostname (including TLS), comparing exported page indexes, Next.js static assets and navigation payloads against the original artifact. It retries mismatches during deployment propagation and fails the job if they persist. It makes only public HTTPS GET requests and does not mutate DNS or databases.

For a local verification with the exact export deployed to both clouds (not a separately rebuilt version), run:

```powershell
python scripts/verify_frontend_release.py --root out --public-host www.gather-up.ca --aws-host d3nzov0whmpkee.cloudfront.net --azure-host happy-flower-084b58b00.5.azurestaticapps.net
```

The [2026-12-06 CI/CD run](https://github.com/Jvio7-7/Gather/actions/runs/47682631639/job/146187641931) recorded 106/106 endpoint-file checks passed on the first attempt (53 pages/assets per endpoint). Release verification is distinct from the probe-fault test below.

## Frontend DNS failover and failback

[`frontend-failover.ps1`](frontend-failover.ps1) validates automatic frontend DNS routing changes using controlled health-probe failures. It checks both Route 53 and Traffic Manager, confirms the survivor-only DNS answers in two consecutive ten-query samples per routing plane, checks the surviving frontend and public HTTPS, restores the original probe settings, and verifies both endpoints are healthy and eligible again.

**Run only against the Gather lab deployment.** The script checks the configured cloud account/subscription, frontend endpoints, weighted records and health checks before making changes. It temporarily sets a missing path on the selected Route 53 health check and an invalid Host header on the selected Traffic Manager endpoint. This affects public DNS routing while probes are failing. It does not stop either hosting service, change DNS weights, modify deployed files, or touch API/database resources. The script attempts to restore the original probe configuration in `finally`; do not force-stop it or run Terraform applies or deployments concurrently. If restoration fails, inspect the selected web health check (original resource path `/`) and web Traffic Manager endpoint (original custom headers empty) immediately.

From the repository root:

```powershell
.\evaluation\frontend-failover.ps1 -DownCloud AWS -AllowProbeFaults
.\evaluation\frontend-failover.ps1 -DownCloud Azure -AllowProbeFaults
```

Run one direction at a time after both frontends are healthy. Both directions reported `FINAL PASS` on **2026-12-06**. In each trial, the affected Route 53 health check reached 0/16 successful probes and its Traffic Manager endpoint became `Degraded`; both DNS planes returned only the surviving frontend in the recorded samples, and direct survivor/public HTTPS checks returned 200. After probe restoration, both clouds returned to 16/16 successful observations and `Online`, and both DNS planes returned both frontend targets again.

These are controlled probe-fault results, not actual hosting shutdowns or measurements of uninterrupted user access or regional outage recovery. See the [recorded validation results](../README.md#frontend-dns-failover-and-failback-2026-12-06).

## Other evaluation tools

| Path | Purpose | Notes |
| --- | --- | --- |
| `unit/` | Auth, input/card helpers, notifications, booking, DB reconnect and recovery regressions | Runs offline with Node's built-in test runner; cloud calls and timers are mocked |
| `integration-test/integration-test.ps1` | Core user journey and peer data verification | Creates real test rows in the configured test databases |
| `RTO/four-cell-rto-measurement.ps1` | Repeated DNS failover/failback timing in both directions | Measures authoritative DNS behavior, not end-user downtime |
| `RPO/measure-rpo.ps1` | Missing user records before/after manual reconciliation | Separate from the final automatic-recovery test |
| `loadtest/loadtest.js` | k6 latency and throughput experiment | Test environment only; registers synthetic users |

### Local unit tests

From the repository root, install the application and Lambda Layer dependencies first:

```powershell
npm ci
npm ci --prefix lambda/layer/nodejs --omit=dev
npm run test:unit
```

The regression tests load the actual backend handlers and DB modules. Recovery tests execute the Lambda source embedded in Terraform and the Azure handler; frontend tests exercise the booking page's request and submit callbacks. They cover anonymous and cross-user notification access, a failed first database connection followed by recovery, cancelled/past bookings, failed event loads, incomplete reconciliation, transport failures and request timeouts. They do not create cloud resources or database rows.

Dependency checks are separate from functional tests:

```powershell
npm audit --omit=dev
npm audit --prefix lambda/layer/nodejs --package-lock-only --omit=dev
npm audit --prefix azure-functions --package-lock-only --omit=dev
```

Audit results depend on the advisory database at execution time. A clean audit does not replace application authorization and failure-handling tests.

### Integration, RTO and RPO

Review the environment-variable checks at the top of each PowerShell script. Set the required `GATHER_*` values for the intended **test** deployment. The RTO and RPO scripts require `GATHER_ALLOW_CHAOS_TESTS=YES`; do not enable this in a production account. These historical experiment scripts are intentionally kept for reference and are not required to rerun the final functional test.

### Load test

From `evaluation/loadtest/`, with k6 installed:

```powershell
k6 run -e BASE=https://your-test-api.example.com -e RUN=aws-run1 loadtest.js
```

The test exercises `/health` and `/users/register`. It writes a tagged JSON summary. The six checked-in `loadtest-summary-*.json` files are historical results; their exact deployment provenance is not recorded in this archive. Do not present them as new measurements for the final deployment.

## Test data and outputs

Evaluation scripts create synthetic accounts in the target databases. Test emails use prefixes such as `e2e-`, `rpo-`, `rpo-final-` and `load-`. Retain only necessary evidence; review dependencies and confirm the target database before removing test rows. Generated CSVs are excluded from Git. Never use real user data or payment information in these tests.
