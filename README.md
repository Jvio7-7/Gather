# Gather

**Multi-cloud event booking platform — Terraform / AWS / Azure / GitHub Actions**

> **Status: restructuring / fresh deployment in progress.** 

Gather is an event registration application used to practice **infrastructure as code, cloud operations, release automation, and failure recovery**. The static Next.js frontend runs on S3 + CloudFront or Azure Storage. AWS uses API Gateway, Lambda and private RDS PostgreSQL; Azure uses Functions and Azure SQL. Cross-cloud writes are replicated at the application layer.

## Architecture (deploy incrementally)

```mermaid
flowchart TB
  User[Browser] --> CF[CloudFront / S3 static site]
  User --> AZWEB[Azure Storage static site]
  CF -. API request .-> APIGW[AWS API Gateway]
  AZWEB -. API request .-> AZFN[Azure Functions]
  APIGW --> L[AWS Lambda]
  L --> R[(RDS PostgreSQL - private subnet)]
  AZFN --> SQL[(Azure SQL)]
  L <-->|Application-level replication| AZFN
  DNS[Route 53 / Azure DNS + Traffic Manager - optional last phase] -. hostname resolution .-> User
```

> Caution: each cloud writes its own database. This is **not** globally serializable active/active storage: concurrent writes and replication failures may cause inconsistency. DNS failover also requires a domain and correctly configured TLS on both backend paths. See [limitations](docs/04-security-and-limitations.md).

## Repository map

| Path | Purpose |
| --- | --- |
| `terraform/aws/` | VPC, subnets, NAT, security groups, RDS, Lambda, API Gateway |
| `terraform/azure/` | Resource Group, Functions, Azure SQL, monitoring |
| `terraform/frontend-aws/` | S3 static hosting and CloudFront |
| `terraform/frontend-azure/` | Azure Storage static hosting |
| `terraform/global/` | Optional Route 53 DNS and AWS recovery trigger (**last phase**) |
| `terraform/dns-azure/` | Optional Azure DNS + Traffic Manager (**last phase**) |
| `lambda/`, `azure-functions/` | Backend handlers |
| `app/`, `components/`, `lib/` | Next.js static frontend (intentionally kept at repository root) |
| `.github/workflows/ci.yml` | Automated tests, build, Lambda packages, Terraform validation |
| `.github/workflows/cd-aws-frontend.yml` | Protected manual AWS frontend deployment via OIDC (**after AWS infra + IAM setup**) |
| `evaluation/` | Unit and integration/chaos/load experiments and historical results |
| `sql/` | One-time database schema initialization; **these scripts drop tables** |

## Deployment milestones

1. **Repository + CI**: create a fresh `Gather` repo, run unit tests and validate Terraform. **No cloud credentials needed.**
2. **AWS backend**: configure AWS, generate Lambda ZIPs, review Terraform plan, create VPC/RDS/Lambda/API Gateway; initialize PostgreSQL schema from inside the VPC.
3. **AWS frontend + CD**: deploy S3/CloudFront using the generated CloudFront hostname; configure GitHub OIDC and environment approval to run the manual deployment workflow.
4. **Azure backend + frontend**: create Functions, SQL, Storage; initialize SQL schema once; exchange peer API URLs and redeploy configs.
5. **Integration**: validate API endpoints, replication limitations, and changes under failure conditions.
6. **DNS experiment**: add custom backend domains and validated TLS certificates first, then configure Route 53 and Traffic Manager in separate stacks. Do **not** run DNS Terraform on day one.
7. **Portfolio evidence**: screenshot CI/CD runs; repeat performance, DNS-failover and reconciliation experiments in the **new** environment and document problems honestly.

Start here (Korean): [docs/00-START-HERE-ko.md](docs/00-START-HERE-ko.md). Full PowerShell checklist (English): [docs/02-redeploy-checklist.md](docs/02-redeploy-checklist.md).

## First local checks (PowerShell)

```powershell
node --version            # Node 22 recommended
npm ci
npm run test:unit
$env:NEXT_PUBLIC_API_BASE_URL = "https://example.invalid"
npm run build
npm ci --prefix lambda/layer/nodejs --omit=dev
python scripts/package_lambda.py
terraform fmt -recursive terraform
```

`terraform fmt` is required once before the first GitHub Actions run if the source is not already formatted. Do not run `terraform apply` during this stage.

## Evidence and limitations

- [Historical test results — not a new deployment result](docs/05-historical-results.md)
- [Deployment and CI/CD workflow](docs/03-cicd.md)
- [Security, cost, and architecture limitations](docs/04-security-and-limitations.md)
- [Original architecture concept image (reference only)](docs/architecture-original.png)

## Safety

No `terraform.tfstate`, populated `terraform.tfvars`, `.env.local`, ZIP builds or credentials are intended for version control. Treat any values shared in earlier copies as potentially compromised and rotate them before reusing an old account. Never apply SQL schema files against a database containing data you want to keep.


## CI/CD (AWS complete, Azure staged)

<!-- Gather unified CI/CD 2026 -->

Pull Requests run tests, builds and Terraform validation. On successful `main` builds, GitHub Actions deploys the AWS static frontend to S3/CloudFront and changed AWS Lambda code packages. Azure Functions / static frontend workflows are provided but remain disabled until Azure is provisioned and configured. Terraform Plan/Apply uses a separate manually triggered workflow, with destructive actions blocked by default.

See [Gather CI/CD configuration and setup](docs/cicd-complete-ko.md) for required settings, limitations and rollback procedures.
