# Gather

**A multi-cloud event booking platform built to demonstrate cloud engineering, infrastructure as code, automated delivery, and failure recovery.**

[Demo](https://www.gather-up.ca) · [API health](https://api.gather-up.ca/health) · [CI/CD workflows](.github/workflows) · [Evaluation scripts](evaluation/README.md)

> Portfolio project. The application is a test environment, not a production booking or payment service. Use synthetic accounts and test card numbers only. Live endpoints are available only while the cloud resources are running.

## Overview

Gather is a Next.js event registration and booking application backed by two independently deployed serverless APIs. It uses AWS and Azure together, with health-aware DNS routing, application-level data replication, and automated recovery after a simulated outage.

The engineering focus is operating the infrastructure, automating delivery, and verifying recovery across two clouds.

- **Infrastructure as code:** five independent Terraform stacks, remote state and separate infrastructure/application deployment ownership.
- **Resilience:** dual authoritative DNS, weighted active-active frontend and API routing, health checks, DNS-based failover and failback.
- **Data recovery:** bidirectional replication between PostgreSQL and Azure SQL Database, with reconciliation triggered by recovery alerts.
- **Delivery automation:** GitHub Actions tests, builds and validates changes; successful `main` runs deploy one shared frontend artifact to both clouds, using AWS OIDC and an Azure Static Web Apps deployment token. Backend CD uses OIDC.

## Architecture

```mermaid
flowchart TB
    Browser[Browser] -->|www and api DNS lookups| DNS[Dual authoritative DNS]
    DNS --> R53[Route 53 weighted records]
    DNS --> AZDNS[Azure DNS]
    AZDNS --> WTM[Web Traffic Manager]
    AZDNS --> ATM[API Traffic Manager]
    R53 -->|www| CF[CloudFront]
    R53 -->|www| SWA[Static Web Apps Free]
    WTM --> CF
    WTM --> SWA
    CF -->|OAC| S3[Private S3 bucket]
    R53 -->|api| AWSAPI[API Gateway]
    R53 -->|api| AZAPI[Azure Functions FC1]
    ATM --> AWSAPI
    ATM --> AZAPI
    AWSAPI --> LAMBDA[AWS Lambda]
    LAMBDA --> PG[(RDS PostgreSQL)]
    AZAPI --> SQL[(Azure SQL Database)]
    LAMBDA <-->|HTTPS application-level replication| AZAPI
```

DNS selects an endpoint; it does not proxy HTTP traffic. Both web endpoints serve `https://www.gather-up.ca`; both APIs serve `https://api.gather-up.ca`. The web and API routing profiles are independent. Direct service hostnames are used for health monitoring and API peer replication, avoiding routing loops through shared DNS names.

| Layer | AWS | Azure |
| --- | --- | --- |
| Frontend | S3 + CloudFront (OAC) | Static Web Apps Free (static export) |
| API | API Gateway HTTP API + Lambda (Node.js 22) | Functions Flex Consumption (Node.js 22) |
| Database | RDS PostgreSQL 16, private VPC subnets | Azure SQL Database (MSSQL) |
| DNS & routing | Route 53, weighted records | Azure DNS + Traffic Manager |
| Monitoring & recovery | Route 53 health checks, CloudWatch, SNS, Lambda | Application Insights availability tests, Azure Monitor, Function webhook |
| TLS | ACM (regional API and CloudFront) | SWA managed TLS for www; Let's Encrypt, site-scoped SNI binding for API |
| Terraform state | S3 with encryption and locking | Azure Blob Storage |

### Routing and recovery

- The registrar delegates two nameservers to each cloud; both authoritative zones publish the combined eight-server NS set. The four-server registrar limit is a deployment compromise.
- Both DNS providers use equal endpoint weights (50:50) and a 30-second DNS TTL for each shared hostname (`www` and `api`). Actual request distribution depends on DNS caches and health state.
- Each cloud writes to its own database first and sends changes to the peer API. UUIDs avoid cross-cloud auto-increment collisions. Replication covers users, events, bookings and simulated payments; notifications remain local.
- When Azure recovers, a CloudWatch alarm returns to OK and SNS invokes a Lambda that starts AWS-to-Azure reconciliation. When AWS recovers, Azure Monitor invokes the Azure recovery function to reconcile in the other direction.
- The shared **web** hostname routes to CloudFront and Static Web Apps. Both DNS routing planes probe the direct frontend hostnames over HTTPS. The frontend build uses the shared API regardless of which cloud serves the page. The earlier Azure Storage static website is retained as a legacy resource; it is not a public routing target and no longer receives normal CD releases.

## CI/CD and infrastructure management

```mermaid
flowchart TB
    PR[Pull request] --> Checks[Tests / typecheck / static build / Terraform validation]
    Main[Push to main or manual CI dispatch] --> Checks
    Checks -->|Successful main run| Release[One static export artifact + SHA-256]
    Release --> AWSWEB[Deploy S3 and CloudFront]
    Release --> AZWEB[Deploy prebuilt SWA files]
    AWSWEB --> Verify[Verify pages and assets against artifact on both endpoints]
    AZWEB --> Verify
    Checks -->|Successful main run| Backend[Deploy changed Lambda packages and Azure Functions]
    Manual[Manual IaC request with operation and confirmation] --> Plan[Fresh plan and destructive-change guard]
    Plan -->|Apply requested at dispatch| Apply[Apply saved plan]
```

The [CI workflow](.github/workflows/ci.yml) validates all five Terraform stacks without cloud credentials. Cloud deployment jobs run on `main`, not on pull requests. The frontend jobs both consume the same archived `out/` artifact from the application job and verify its checksum; neither rebuilds it. AWS uses OIDC; SWA uses a repository deployment-token secret with `skip_app_build: true`. The frontend jobs cannot be dispatched independently. The main CI workflow serializes overlapping releases and its final frontend verification checks served content using the shared hostname and each direct endpoint. Missing frontend credentials or settings fail preflight rather than silently skipping one provider. The Azure Functions enable flag still governs backend CD. AWS Lambda function code is deployed separately from Terraform (which still owns the infrastructure and Lambda Layer).

The shared artifact prevents independent-build drift after successful deployment to both clouds. The release is not atomic across providers: browser caches and partial or failed releases can still expose mixed versions. AWS uploads new hashed assets before pages and retains older hashed assets; SWA has its own release lifecycle. Re-run the current main workflow after resolving a failed release, and do not re-run an older commit over a newer live release.

The [manual Terraform workflow](.github/workflows/terraform-manual.yml) uses a saved plan, explicit apply confirmation, and a guard that rejects destructive changes by default. Confirmation is supplied when starting the run; there is no separate approval after that run creates its plan. The workflow explicitly loads its stack JSON with `-var-file`, so those inputs override the checked-in public deployment settings. It is separate from application CD.

Changes to `lambda/layer/nodejs/` require an AWS Terraform apply to publish and attach the new Layer; a `main` push deploys handler ZIPs but does not publish Layers. Function environment changes, including JWT configuration, are also owned by Terraform.

## Repository structure

```text
app/                     Next.js application routes
components/              Shared UI components
lib/                     Client auth, validation and card helpers
lambda/                  AWS handlers and shared Lambda Layer
azure-functions/         Azure Functions handlers and SQL data access
terraform/
  aws/                   VPC, RDS, Lambda and API Gateway
  azure/                 Flex Functions, Azure SQL and recovery monitoring
  frontend-aws/          S3, CloudFront and deployment identity
  frontend-azure/        Static Web Apps, custom domain and legacy Storage
  global/                DNS, ACM, health checks, Traffic Manager and AWS recovery
sql/                     First-time PostgreSQL and MSSQL schemas
scripts/                 Packaging, bootstrap, deployment and certificate tools
evaluation/              Unit, integration, load and resilience tests
.github/workflows/       CI/CD and manual Terraform workflow
```

## Getting started

**Prerequisites:** Node.js 22, npm, Python 3.11, Terraform 1.13.5 (CI version), AWS CLI and Azure CLI for cloud operations. PowerShell is used for the local deployment and evaluation scripts. The static frontend uses Next.js 16 and React 19.

From the repository root:

```powershell
npm ci
npm ci --prefix lambda/layer/nodejs --omit=dev
npm run test:unit
npm run build
```

These commands check the application and static export without requiring an active backend. For a working UI, copy [.env.example](.env.example) to `.env.local`, set `NEXT_PUBLIC_API_BASE_URL` to your test API, and run `npm run dev`. A value already set in the shell takes precedence over `.env.local`; clear any old test override before relying on that file:

```powershell
Remove-Item Env:NEXT_PUBLIC_API_BASE_URL -ErrorAction SilentlyContinue
npm run dev
```

After building with the intended API URL, `npm start` (or `npm run preview`) serves `out/` at `http://127.0.0.1:3000` using Python's local static server. Rebuild after changing a `NEXT_PUBLIC_` value: it is embedded in the exported JavaScript. Public hosting is S3/CloudFront and Azure Static Web Apps.

To prepare AWS Lambda packages and check the infrastructure source:

```powershell
python scripts/package_lambda.py
terraform fmt -check -recursive terraform
```

### Reproducing the deployment

This is a phased deployment checklist. The repository includes public settings for the deployed environment in `terraform/global/deployment.auto.tfvars` and `terraform/frontend-aws/deployment.auto.tfvars`. For a new environment, use an explicitly selected input file (`terraform plan -var-file=bootstrap.tfvars ...`) to override those settings. Copying an example to `terraform.tfvars` alone does not override `*.auto.tfvars`. Using another domain also requires updating the zone-name validation, Azure hostname binding and domain-scoped certificate scripts. Review environment-specific values before planning.

1. Configure cloud authentication, remote state storage, and stack-specific inputs. Start with the `terraform.tfvars.example` files in each applicable stack. Never commit populated secret files.
2. Provision the backend resources in phases. For a fresh AWS deployment, set `api_custom_domain = null` until ACM issues its certificate. For a **new Azure environment with empty state**, first create the Function App and its dependencies, then obtain its `customDomainVerificationId`; the full Azure stack includes a hostname binding that needs the DNS ownership TXT first. A one-time targeted plan for `azurerm_function_app_flex_consumption.main` can bootstrap that dependency. Follow it with a full Azure plan/apply once the DNS prerequisites in step 3 are ready; targeting is not the normal update workflow. Configure matching JWT/replication secrets and direct peer URLs on both clouds.
3. Provision the frontend stacks, clearing CloudFront custom-domain inputs until its certificate is ready. The Azure frontend stack also creates the DNS resource group. In `global`, explicitly disable `manage_apex_ns`, service routing, web active-active routing and automatic recovery for initial bootstrap; clear `azure_frontend_domain` and `azure_web_verification_token`, and set the new Function App's verification ID. Create both zones, ACM validation records and the mirrored `asuid.api` TXT. Set registrar delegation and verify TXT visibility before the full Azure apply creates the hostname binding. After the full backend applies and database network access are ready, initialize only the **empty** databases using the matching scripts in [`sql/`](sql/). The schemas reject existing Gather tables and are not migration tools. The checked-in `deployment.auto.tfvars` files describe the finished environment and must be overridden for bootstrap.
4. Import the provider-created apex NS records before enabling their Terraform management. Complete certificate validation, configure both API hostname bindings and TLS, then activate API routing and recovery. The Azure API certificate script and mirrored DNS challenge plugin are in [`scripts/`](scripts/); upload/bind the resulting PFX outside Terraform and renew it before expiry. For the web frontend, deploy the same static export to CloudFront/S3 and SWA; the SWA custom-domain resource generates a TXT token. Mirror `_dnsauth.www` in both DNS zones using `azure_web_verification_token`. Wait for the custom-domain status `Ready` and test each origin with `curl --connect-to` using the shared hostname. Stage web probes with `azure_frontend_domain` and `enable_web_active_active = false`; confirm both origins are healthy and serve matching content before enabling active-active routing.
5. Configure GitHub OIDC identities, environment-specific variables and secrets using the names in [the workflow files](.github/workflows). `API_BASE_URL` is the single frontend build input and should point to the shared HTTPS API; `AWS_API_DIRECT_URL` should point to the direct AWS endpoint. Store the SWA deployment token as the repository secret `AZURE_SWA_DEPLOYMENT_TOKEN` (not the DNS validation token). The verification job defaults to the deployed public and direct web hostnames; for a different deployment set `FRONTEND_PUBLIC_HOSTNAME`, `AWS_FRONTEND_HOSTNAME` and `AZURE_STATIC_WEB_APP_HOSTNAME` repository variables. The old `AZURE_API_BASE_URL`, `AZURE_FRONTEND_STORAGE_ACCOUNT` and `GATHER_ENABLE_AZURE_CD` variables are no longer used by frontend CD. For manual IaC, provide the relevant stack JSON inputs and state storage configuration; review the effective plan and the global enable flag before applying.

The `aws`, `frontend-aws` and `global` stacks use distinct S3 keys under `gather/`. The `azure` and `frontend-azure` stacks use separate Azure Blob state keys. Existing state must be preserved; do not initialize against an unrelated state key or run a blind apply. Running Terraform validation in CI does not provision resources.

For an existing deployment, use normal full plans against its current state. The fresh-environment bootstrap steps above are not part of routine updates. Use the main CI workflow for normal frontend releases. The old root-level PowerShell scripts are legacy tools: the AWS-only script requires explicit `-AllowSingleCloudDeploy` for an emergency; the Azure script uploads only to legacy Storage, not SWA. Do not use them for normal shared-host releases.

## Validation results

### Backend outage and recovery (2026-11-29)

The rebuilt backend was validated on **2026-11-29** using controlled outage simulations. The recorded results below are from the final deployment test logs, not a new benchmark run.

| Test | Azure outage | AWS outage |
| --- | :---: | :---: |
| Both DNS planes return both clouds in steady state | PASS | PASS |
| Unhealthy endpoint excluded by Route 53 and Traffic Manager | PASS | PASS |
| Test user created on surviving cloud | PASS | PASS |
| Recovery alarm fired and cleared | PASS | PASS |
| Both endpoints restored and returned to DNS routing | PASS | PASS |
| Test user recovered on the returning cloud without manual reconciliation | PASS | PASS |

The then-current public frontend returned HTTP 200, both API Traffic Manager endpoints reached `Online`, and the application CI/CD pipeline completed successfully for both clouds (unit tests, build, Terraform validation and four deployment jobs). This predates the SWA frontend migration.

The backend test covers **one controlled failure in each direction**, not a complete region outage or statistical RTO/RPO measurement. In the AWS scenario only the health and user-replication Lambda paths were throttled; the Azure scenario stopped its Function App.

For test commands and scope, see [Evaluation](evaluation/README.md). Historical k6 summaries are retained separately and must not be interpreted as fresh results for the current deployment.

### Frontend active-active migration (2026-12-06)

The new Azure Static Web Apps frontend was deployed and bound to `www.gather-up.ca` using mirrored TXT validation. Direct HTTPS with the shared hostname succeeded on both clouds; six page responses matched byte-for-byte after publishing the same S3 export to SWA. Both frontend Route 53 health checks reported HTTP 200 from their observed probes, and both web Traffic Manager endpoints were `Online` with weight 50. A 20-query sample at a Route 53 authoritative server returned AWS 5 times and Azure 15 times; Azure DNS returned the web Traffic Manager hostname, and the shared public site returned HTTP 200. These observations establish configured steady-state frontend routing, not an exact traffic ratio.

### Shared frontend release verification (2026-12-06)

The [main CI/CD run](https://github.com/Jvio7-7/Gather/actions/runs/47682631639) completed all seven jobs successfully: 54 unit and regression tests passed, all five Terraform stacks validated, and all four cloud deployment jobs succeeded. One static export artifact was published and deployed to both frontends without independent rebuilds. The [release verification job](https://github.com/Jvio7-7/Gather/actions/runs/47682631639/job/146187641931) reported **106/106 endpoint-file checks passed on the first attempt** (53 exported pages/assets per cloud, compared against the shared artifact over HTTPS).

### Frontend DNS failover and failback (2026-12-06)

Both directions of the controlled [frontend probe-fault test](evaluation/frontend-failover.ps1) reported `FINAL PASS`. The script changes only the target frontend's Route 53 probe path and Traffic Manager endpoint probe Host header to elicit HTTP errors. It then restores the original probe settings. Neither hosting service is stopped; DNS weights, backend resources and database data are unchanged.

| Observed check | AWS probe fault | Azure probe fault |
| --- | --- | --- |
| Both monitors healthy before injection | PASS | PASS |
| Target Route 53 probes successful | 0/16 | 0/16 |
| Target Traffic Manager endpoint | Degraded | Degraded |
| Surviving Route 53 probes / Traffic Manager | 16/16 / Online | 16/16 / Online |
| Route 53 survivor-only DNS responses | 10/10 Azure | 10/10 AWS |
| Traffic Manager survivor-only DNS responses | 10/10 Azure | 10/10 AWS |
| Direct surviving frontend and public HTTPS | HTTP 200 | HTTP 200 |
| Original probe settings restored | PASS | PASS |
| Both monitors healthy after restore | 16/16 each / Online | 16/16 each / Online |
| Both DNS planes return both frontends again | PASS | PASS |
| Final result | FINAL PASS | FINAL PASS |

Each survivor-only DNS result was observed in two consecutive ten-query samples per routing plane. Both trials verified automatic health-based DNS endpoint exclusion and failback after the probes were restored. They do not demonstrate a hosting-service or region outage, continuous end-user availability, or measured frontend RTO. See [Evaluation](evaluation/README.md#frontend-dns-failover-and-failback) for commands and test scope.

The local regression suite additionally checks authenticated notification isolation, retry after an initial Azure SQL connection failure, cancellation/date checks during booking, frontend loading failures, and recovery-trigger failure responses. It uses mocked databases, cloud calls and timers; these tests complement the recorded deployment trials.

## Engineering limitations

- Application-level replication is best effort. Independent writes can conflict or temporarily diverge; no globally serializable database, guaranteed zero data loss, or complete conflict resolution is claimed.
- Recovery is alert-driven and DNS failover is cache-dependent. The two monitoring paths have different evaluation intervals. User recovery was demonstrated, not every data type under every failure condition.
- Frontend failover trials inject probe failures rather than stop hosting services. Frontend probes use direct hostnames and do not fully validate shared-host TLS or every asset. SWA certificate renewal under the weighted multi-provider DNS configuration has not been demonstrated; monitor the public certificate and each origin. The registrar's four-NS limit and manually renewed Azure API TLS certificate are additional availability constraints. Separate frontend deployments are not an atomic cross-cloud release.
- The repository is a lab configuration. RDS is private and encrypted at rest, but the AWS database client does not verify the server certificate, Azure SQL permits Azure-service network access, and Terraform state can contain secrets. The recovery webhook uses a query-string secret.
- Payments are simulated and the payment endpoint is not production-hardened. Do not enter real payment data or use this application for real bookings.
- Remote state, `.env` files, credentials, populated secret tfvars, generated archives and private certificates must stay out of source control. Protect state access and review cloud costs before provisioning.
