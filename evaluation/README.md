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

This is distinct from a frontend failover/failback trial. The December 6 steady-state DNS and HTTPS checks passed; they do not establish how the frontend behaves during an actual outage.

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
