# Deployment and operations

This guide covers the five Terraform stacks and the shared application release. It assumes familiarity with AWS, Azure and Terraform. For the architecture and test results, see the [project README](../README.md) and [evaluation guide](../evaluation/README.md).

## Stack ownership and inputs

| Stack | Owns | State backend |
| --- | --- | --- |
| `terraform/aws` | VPC, RDS, Lambda, API Gateway and Lambda Layer | S3 |
| `terraform/azure` | Flex Functions, Azure SQL and recovery monitoring | Azure Blob |
| `terraform/frontend-aws` | S3, CloudFront and deployment identity | S3 |
| `terraform/frontend-azure` | Static Web Apps, its domain and retained Storage account | Azure Blob |
| `terraform/global` | Both DNS zones, ACM, routing, health checks and AWS recovery | S3 |

Use each stack's existing state for an established environment. The AWS-backed stacks use distinct `gather/<stack>/terraform.tfstate` keys; the two Azure-backed stacks also have separate keys. An empty or unrelated backend is not a substitute for the deployed state.

The checked-in `deployment.auto.tfvars` files in `global` and `frontend-aws` describe the current Gather environment. Start with the relevant `terraform.tfvars.example` for a new environment, then explicitly select an input file when planning. `terraform.tfvars` alone does not override `*.auto.tfvars`:

```powershell
terraform plan -input=false -var-file=bootstrap.tfvars -out=bootstrap.tfplan
```

Review the plan before applying it. Keep secrets in protected local inputs or the workflow's secret JSON, outside Git. Supply the existing shared JWT and replication secrets consistently across both backends; changing a secret on just one side breaks authentication or replication.

## Fresh-environment bootstrap

These steps apply to new, empty states. Normal updates use full plans against the current state.

1. **Prepare authentication and state storage.** Configure the AWS and Azure identities, backend storage and stack inputs. Domain-specific validation, Azure hostname bindings and certificate scripts currently target `gather-up.ca`; update those references deliberately if deploying another domain.

2. **Create backend prerequisites.** Set AWS `api_custom_domain = null` until ACM has issued its certificate. A new Azure Function App must exist before its `customDomainVerificationId` can be read, but the full Azure stack also contains a hostname binding that requires DNS proof. A one-time targeted plan for `azurerm_function_app_flex_consumption.main` can create the app and dependencies. Follow it with a full plan/apply after the DNS prerequisites below. Set matching secrets and direct peer API URLs on both backends.

3. **Create frontend resources and DNS zones.** Override CloudFront `custom_domain` and `acm_certificate_arn` with empty strings until its certificate is ready. The Azure frontend stack creates the DNS resource group. For the first `global` apply, explicitly disable `manage_apex_ns`, `enable_web_routing`, `enable_web_active_active`, `enable_api_routing` and `enable_auto_reconcile`; set `azure_frontend_domain` and `azure_web_verification_token` to `null`. Supply the Function App verification ID, create both zones and the mirrored ACM and `asuid.api` records, then update registrar delegation. Verify public TXT visibility before the full Azure apply adds the API hostname binding.

4. **Complete database and API setup.** Once backend resources and network access are ready, initialize only empty databases using the matching [SQL schema](../sql/). These scripts reject existing Gather tables and are not migration tools. Import the provider-created apex NS records before enabling their Terraform management. Complete ACM validation, both API hostname bindings and TLS before enabling API routing and automatic recovery.

5. **Activate the frontend gradually.** Deploy the same static export to CloudFront/S3 and Static Web Apps. The SWA custom-domain resource provides a TXT token; mirror `_dnsauth.www` in both zones with `azure_web_verification_token`. Wait for domain status `Ready` and verify shared-host HTTPS at each origin. Set `enable_web_routing = true` and `azure_frontend_domain` while keeping `enable_web_active_active = false` to stage both frontend monitors. Enable active-active routing only after both origins are healthy and serve matching content.

The current registrar supports four delegated nameservers: two from each cloud. Both authoritative zones publish the combined eight-server NS set. For another registrar or domain, review the delegation arrangement instead of copying nameservers from this deployment.

## TLS and DNS ownership

ACM owns the AWS certificates: CloudFront uses `us-east-1`, and the regional API uses its API Gateway region. Static Web Apps manages the web certificate after custom-domain validation.

The Azure API certificate is issued with [New-GatherAzureCertificate.ps1](../scripts/New-GatherAzureCertificate.ps1) and the [dual-DNS ACME plugin](../scripts/acme-plugins/GatherDualDns.ps1). Upload and bind the PFX at the Function App outside Terraform, then renew it before expiry. Keep private keys and passwords out of source control and Terraform inputs. The binding's TLS properties are intentionally excluded from Terraform changes.

Retain mirrored ownership/validation records and monitor the public certificate at each frontend origin. SWA certificate renewal under weighted multi-provider DNS has not yet been demonstrated.

## Application release settings

Normal releases run through [ci.yml](../.github/workflows/ci.yml) on `main`. Both frontend jobs consume the application's single static export and verify its checksum. They cannot be dispatched independently.

The application job's `API_BASE_URL` is the production build source of truth and is set to `https://api.gather-up.ca`. It becomes `NEXT_PUBLIC_API_BASE_URL` at build time. The repository variable named `API_BASE_URL` is not used for frontend builds. Keep `AWS_API_DIRECT_URL` pointed at the direct AWS endpoint for backend verification. A different deployment must update the workflow's shared API URL alongside its domains.

| Purpose | Repository settings |
| --- | --- |
| AWS frontend | Variables `AWS_REGION`, `AWS_S3_BUCKET`, `AWS_CLOUDFRONT_DISTRIBUTION_ID`; secret `AWS_ROLE_TO_ASSUME` |
| Azure frontend | Secret `AZURE_SWA_DEPLOYMENT_TOKEN` from the intended Static Web App |
| Frontend verification | Optional variables `FRONTEND_PUBLIC_HOSTNAME`, `AWS_FRONTEND_HOSTNAME`, `AZURE_STATIC_WEB_APP_HOSTNAME`; defaults target the Gather deployment |
| AWS backend | Secret `AWS_LAMBDA_ROLE_TO_ASSUME`; variables used by [AWS Lambda CD](../.github/workflows/cd-aws-lambda.yml), including `AWS_API_DIRECT_URL` |
| Azure backend | OIDC secrets and app/resource-group settings in [Azure Functions CD](../.github/workflows/cd-azure-functions.yml); `GATHER_ENABLE_AZURE_FUNCTIONS_CD=true` enables this job |

The SWA deployment token is a secret; the `_dnsauth.www` TXT token is public domain-ownership proof. They are not interchangeable. Retired frontend variables `AZURE_API_BASE_URL`, `AZURE_FRONTEND_STORAGE_ACCOUNT` and `GATHER_ENABLE_AZURE_CD` are unused by current frontend CD.

After changing the frontend API target, run the full current `main` CI workflow so both providers receive a rebuilt artifact. Reusing an older artifact preserves its embedded API URL. The final release check validates selected served pages/assets against that artifact; it does not execute an authenticated browser journey.

## Infrastructure updates

The [manual Terraform workflow](../.github/workflows/terraform-manual.yml) supports `plan` and explicitly confirmed `apply`. Choose one stack, supply its secret JSON inputs and backend settings, and review the effective plan. Global operations also require `GATHER_ENABLE_DNS_STACKS=true`.

For `apply`, the confirmation is entered at dispatch as `APPLY-<stack>`. The run then creates and applies its saved plan; there is no separate approval after planning. Deletes and replacements are blocked by default. The workflow passes its JSON through `-var-file`, so it overrides the checked-in public deployment inputs.

Lambda handler code is deployed by application CD. Changes under `lambda/layer/nodejs/` require an AWS Terraform apply to publish and attach a Layer version. Function environment settings, including JWT configuration, are also owned by Terraform. CI's `terraform validate` checks source configuration without provisioning resources.

## Release recovery and retained resources

A shared artifact prevents independent builds from diverging, but deployment across providers is not atomic. AWS uploads new hashed assets before pages and retains older hashed assets; SWA manages its own release lifecycle. Caches and partial deployments can expose mixed versions. Resolve a failed release and rerun the current `main` workflow; do not redeploy an older commit over a newer live release.

The Azure Storage static website is retained in state but is not a public routing target and does not receive normal CD releases. The root PowerShell deploy scripts are legacy tools: AWS-only deployment requires `-AllowSingleCloudDeploy`, and the Azure script writes only to legacy Storage. Use the main CI workflow for shared-host releases.

The lab's AWS database client does not verify the server certificate, Azure SQL allows Azure-service network access, and the recovery webhook uses a query-string secret. These are documented limits, not production defaults. Protect state access, exclude credentials and generated private artifacts from Git, and review cloud costs before provisioning.
