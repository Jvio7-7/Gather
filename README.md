# Gather

**An event booking application built to explore delivery and recovery across AWS and Azure.**

[Demo](https://www.gather-up.ca) · [API health](https://api.gather-up.ca/health) · [Deployment guide](docs/deployment.md) · [Evaluation](evaluation/README.md)

Gather combines a Next.js static frontend, two serverless APIs, independent databases and health-aware DNS routing. Its engineering focus is reproducible infrastructure, shared application releases and recovery after controlled failures.

> Portfolio lab: use synthetic accounts and test payment data. Live endpoints are available while the cloud resources are running.

## Architecture

```mermaid
flowchart TB
    Browser[Browser] -->|DNS lookup| DNS[Dual authoritative DNS]
    DNS --> R53[Route 53 weighted records]
    DNS --> AZDNS[Azure DNS]
    AZDNS --> WTM[Web Traffic Manager]
    AZDNS --> ATM[API Traffic Manager]
    R53 -->|www| CF[CloudFront]
    R53 -->|www| SWA[Static Web Apps]
    WTM --> CF
    WTM --> SWA
    CF -->|OAC| S3[Private S3 bucket]
    R53 -->|api| API[API Gateway]
    R53 -->|api| AZF[Azure Functions]
    ATM --> API
    ATM --> AZF
    API --> Lambda[AWS Lambda]
    Lambda --> PG[(RDS PostgreSQL)]
    AZF --> SQL[(Azure SQL Database)]
    Lambda <-->|Peer replication| AZF
```

DNS selects an endpoint; HTTP requests go directly to the selected service. The web and API routing profiles are independent. Both providers serve `www.gather-up.ca` and `api.gather-up.ca`, with equal DNS weights and a 30-second TTL. Resolver caches and endpoint health affect the actual request distribution.

| Layer | AWS | Azure |
| --- | --- | --- |
| Frontend | Private S3 + CloudFront with origin access control | Static Web Apps Free |
| API | API Gateway HTTP API + Lambda | Functions Flex Consumption |
| Database | RDS PostgreSQL 16 in private subnets | Azure SQL Database |
| Routing | Route 53 weighted records and health checks | Azure DNS and Traffic Manager |
| Recovery | CloudWatch, SNS and a reconciliation Lambda | Azure Monitor and a recovery Function |
| TLS | ACM for CloudFront and API Gateway | Managed SWA certificate; manually renewed API certificate |

The application supports accounts, events, bookings, notifications and simulated payments. Each API writes to its local database and sends changes to the peer API. UUIDs identify replicated users, events, bookings and payments; notifications remain local. Recovery alerts trigger reconciliation from the surviving cloud when its peer becomes available again. Health probes and replication use direct service hostnames to avoid routing through the shared DNS name.

## Delivery and infrastructure

- **One frontend build:** a successful `main` run produces one static export, archives it with a checksum and deploys the same artifact to both clouds. A final job compares served pages and assets against that artifact over HTTPS.
- **Separate backend delivery:** GitHub Actions deploys changed Lambda handler packages and the Azure Functions application. AWS and backend Azure deployments use OIDC; Static Web Apps uses a deployment-token secret.
- **Five Terraform states:** backend AWS, backend Azure, each frontend and global DNS/routing are managed independently. Terraform owns infrastructure, function settings and the Lambda Layer; application workflows own handler and frontend releases.
- **Explicit infrastructure updates:** the manual Terraform workflow creates a saved plan, rejects destructive changes by default and requires an apply confirmation at dispatch. Pull requests run checks without deploying.

The production frontend API URL is defined in the [CI application job](.github/workflows/ci.yml) as `https://api.gather-up.ca`. Next.js embeds it during the build, so changing the API target requires rebuilding and deploying both frontends. See the [deployment guide](docs/deployment.md) for credentials, bootstrap order, Layer updates and release recovery.

## Recorded verification

| Area | Recorded result | Scope |
| --- | --- | --- |
| Application and infrastructure checks | 54 tests passed; static build and all five Terraform stacks validated | [Main CI run, 2026-12-06](https://github.com/Jvio7-7/Gather/actions/runs/47685611120) |
| Shared frontend artifact | 106/106 checks passed: 53 pages/assets per cloud | Served bytes matched the same build artifact |
| Backend recovery | Both controlled scenarios passed | Azure Function App stop; AWS health/user-replication throttling; synthetic user recovered automatically |
| Frontend DNS recovery | Both probe-fault scenarios passed | Unhealthy target excluded from both routing planes, then readmitted after restoration |

These results cover the listed checks and controlled failures. Exact observations, tested API targets and commands are in [Evaluation](evaluation/README.md). They do not establish complete regional outage recovery or uninterrupted end-user availability.

## Local development

Use Node.js 22 and npm. Python 3.11 is needed for the static preview and packaging tools; Terraform, AWS CLI, Azure CLI and PowerShell are needed for infrastructure and cloud evaluation.

From the repository root:

```powershell
npm ci
npm ci --prefix lambda/layer/nodejs --omit=dev
npm run test:unit
Copy-Item .env.example .env.local
```

Set `NEXT_PUBLIC_API_BASE_URL` in `.env.local` to the intended API, then run:

```powershell
npm run dev
```

An existing shell variable overrides `.env.local`; clear an old override if necessary. For a static preview, run `npm run build` followed by `npm start`, then open `http://127.0.0.1:3000`. Rebuild after changing any `NEXT_PUBLIC_` value. Unit tests and the static build can run without a live backend; interactive application requests need a working API.

## Repository map

| Path | Contents |
| --- | --- |
| `app/`, `components/`, `lib/` | Next.js routes, UI components and client helpers |
| `lambda/`, `azure-functions/` | Cloud API handlers and database access |
| `terraform/` | Five independent infrastructure stacks |
| `sql/` | First-time database schemas |
| `scripts/`, `.github/workflows/` | Packaging, deployment, certificate tools and automation |
| `evaluation/` | Unit tests, integration tests and resilience experiments |

## Limits

- Replication is best effort. Concurrent writes can conflict or temporarily diverge; there is no global transaction or guaranteed zero data loss. Recovery trials demonstrated synthetic user recovery.
- DNS failover depends on health detection and caches. Frontend trials injected probe failures while hosting remained running. The registrar delegates only four nameservers, and SWA certificate renewal under this DNS arrangement has not been demonstrated.
- Releases are not atomic across providers. Cached pages or partial deployments can expose mixed versions. The Azure API certificate needs manual renewal.
- This is a lab configuration: payments are simulated, database/network protections need further work for production, and Terraform state may contain secrets. Keep credentials, private certificates and populated secret files out of Git.
