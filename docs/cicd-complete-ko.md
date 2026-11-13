# Gather 통합 CI/CD — 적용 및 운영 가이드 (2026-11)

> 기존 운영 중인 AWS를 유지하면서 **GitHub Actions로 애플리케이션 배포를 자동화**하고, **Terraform 변경은 수동·검토형**으로 관리한다. Azure는 아직 신규 배포 전이므로 배포 단계를 기본 비활성화한다.
>
> 이 파일들은 기존 코드 구조(`Gather-portfolio-starter.zip` + 사용자가 진행한 실제 AWS 변경)를 기준으로 작성했다. 사용자의 비공개 GitHub 저장소 내용이나 실행 중인 클라우드 자원을 이 패치에서 직접 읽지 않았고, 실제 배포 성공을 주장하지 않는다.

## 0. 적용 방법 — 기존 Gather 프로젝트 전체 교체 금지

1. `Gather-cicd-complete-patch.zip` 압축을 예: `D:\Portfolio\Gather-cicd-bundle`에 푼다.
2. 로컬의 `D:\Portfolio\Gather`에서 작업 중인 변경 사항을 먼저 Commit 또는 Stash한다.
3. **현재 작업 브랜치 `feat/lambda-cd`에서 적용**한다. 다른 브랜치라면 다음 명령으로 새 작업 브랜치를 준비한다.
4. 같은 위치의 `apply_gather_patch.py`를 실행해 미리 확인하고 설치한다.

```powershell
cd D:\Portfolio\Gather
# 브랜치 확인
# git branch --show-current
cd D:\Portfolio\Gather-cicd-bundle
python .\apply_gather_patch.py --target 'D:\Portfolio\Gather' --check
python .\apply_gather_patch.py --target 'D:\Portfolio\Gather' --apply
cd D:\Portfolio\Gather
git status --short
git diff --stat
```

적용기는 `.github/workflows`, `scripts`, `docs`, 신규 Azure/backend 설정 등을 넣는다. **이미 있는 Terraform backend 파일은 절대 덮어쓰지 않는다.** 변경 전 파일은 `D:\Portfolio\Gather-before-cicd-<timestamp>` 형태로 Git 저장소 바깥에 백업한다. 기존 RDS/Lambda Terraform 코드 및 실제 비밀정보 파일은 변경하지 않는다. 작업 중인 기존 `ci.yml`/CD 파일은 완전한 새 버전으로 교체되므로 로컬 diff를 확인한다.

주의: CI에 `scripts/check_gather_ownership.py` 검사를 추가한다. `terraform/aws/main.tf`의 Lambda 23개가 모두 `ignore_changes = [source_code_hash]` 설정을 갖고 있어야 성공한다. 앞서 수행한 변경이 잘 남아 있는지 확인해라.

## 1. 적용 후 로컬 검사

```powershell
cd D:\Portfolio\Gather
python scripts\check_gather_ownership.py
python scripts\deploy_aws_lambda.py --check
python scripts\terraform_plan_guard.py --help
# Node 22 및 Python 3이 설치되어 있다고 가정
npm ci --include=dev
npm ci --prefix lambda/layer/nodejs --omit=dev
npm run test:unit
.\node_modules\.bin\tsc.cmd --noEmit
$env:NEXT_PUBLIC_API_BASE_URL = 'https://example.invalid'
npm run build
python scripts\package_lambda.py
terraform fmt -recursive terraform
# AWS / Azure 각 구성: terraform init -backend=false 후 terraform validate
```

`terraform fmt` 후 수정이 생기면 함께 Commit한다. `terraform apply`, `terraform destroy`, DB 초기화 SQL 재실행은 패치 적용 단계에서 실행하지 않는다.

## 2. CI/CD 자동 흐름

- PR 생성: 테스트, 타입 검사, Next.js 빌드, Lambda ZIP 패키징, Terraform 6개 구성 형식·유효성 검사 수행. 배포 없음.
- `main`으로 Merge 또는 `main` Push: 두 CI 작업 성공 후 **AWS 프런트엔드 CD**와 **AWS Lambda CD**를 동시에 실행. Lambda는 이미 배포된 ZIP 해시가 같으면 갱신하지 않는다. AWS Lambda Layer는 **Terraform 관리** 대상이다.
- Azure: 저장소 변수 `GATHER_ENABLE_AZURE_CD`가 **문자열 `true`**일 때만 Azure Functions / 프런트엔드 CD가 추가 실행된다. 기본값은 등록하지 않아서 Skip된다.
- Terraform: `terraform-manual.yml`을 사용자가 GitHub에서 명시적으로 `workflow_dispatch`해야 실행된다. 자동 `apply` 없음. 계획 내 삭제·교체는 기본 차단된다. `apply` 시 반드시 `APPLY-<stack>`을 입력하고, 필요 시 위험한 파괴 작업은 별도 체크해야 한다.
- `terraform/global` 및 `terraform/dns-azure`는 검증만 자동 진행한다. 수동 Plan/Apply는 `GATHER_ENABLE_DNS_STACKS=true`인 경우에만 허용한다. 도메인과 인증서 준비 전에는 절대 활성화하지 않는다.

**CI 성공의 의미**는 코드·정적 빌드·Terraform 구성 검사 통과라는 뜻이며, 실제 사용자 트래픽을 포함한 통합 검증·데이터 정합성·RPO 0을 증명하지 않는다.

## 3. 현재 등록된 AWS 설정 그대로 사용

| 종류 | 키 | 어디에 사용 |
|---|---|---|
| GitHub Secret | `AWS_ROLE_TO_ASSUME` | AWS 프런트엔드 S3/CloudFront 배포 역할 ARN |
| GitHub Secret | `AWS_LAMBDA_ROLE_TO_ASSUME` | AWS Lambda 코드 배포 역할 ARN |
| GitHub Variable | `AWS_REGION` | `ap-southeast-1` |
| GitHub Variable | `AWS_S3_BUCKET` | `gather-frontend-vc1z63` |
| GitHub Variable | `AWS_CLOUDFRONT_DISTRIBUTION_ID` | `E26KWAYN6L5S84` |
| GitHub Variable | `API_BASE_URL` | AWS API Gateway HTTPS 주소 |

프런트엔드는 비공개 S3 버킷에 `out/` 파일을 동기화하고 CloudFront 캐시 무효화를 요청한다. Lambda CD는 `gather-*` 23개 중 ZIP 내용이 다른 함수만 `UpdateFunctionCode`로 갱신하고, 이후 AWS `/health`를 확인한다.

### AWS 배포 최초 검증

`feat/lambda-cd` 브랜치로 Commit/Push하고 PR을 열어 CI가 통과하는지 확인 → `main` Merge → CI의 AWS CD 두 작업이 성공하는지 확인 → `https://d3nzov0whmpkee.cloudfront.net` 접속, 로그인, `/health` 확인.

**긴급 복구:** Lambda 코드 배포 실패 시 무작정 Terraform Apply를 반복하지 않는다. 이전 정상 커밋에서 ZIP을 재패키징한 뒤 수동 CD를 실행하거나, 저장해 둔 이전 함수 배포 ZIP으로 AWS CLI `update-function-code`를 사용한다. 이 패치에는 안전성이 검증되지 않은 자동 롤백을 구현하지 않았다. 배포 로그/이전 커밋 SHA와 현재 Lambda `CodeSha256`을 보존한다. RDS 스키마나 데이터 롤백은 이 자동화 범위에 없다.

## 4. Azure 배포는 신규 환경 준비 후 활성화

AWS 외의 GitHub 인증/설정은 아직 필요하다. **AWS용 Secret을 이미 등록했다는 사실이 Azure 인증까지 완료된 것은 아니다.**

1. Azure CLI 설치, `az login`, 대상 Subscription 확인.
2. 별도 Terraform State Storage Account 준비:

```powershell
.\scripts\bootstrap_azure_state.ps1 -SubscriptionId '<your-subscription-id>' -StorageAccountName '<globally-unique-storage-account-name>'
```

실행 계정에는 상태 저장소의 `Storage Blob Data Contributor` 권한이 필요하다. 별도 backend 키는 `gather/azure/terraform.tfstate`, `gather/frontend-azure/terraform.tfstate`, `gather/dns-azure/terraform.tfstate`로 분리된다.

3. Azure Terraform `terraform/azure` 및 `terraform/frontend-azure`를 로컬에서 `init` → Plan → 수동 Apply하고, Azure SQL `schema-mssql.sql`을 **새 빈 DB에만** 초기화한다. Function App과 프런트엔드 Storage 이름은 Terraform Output에서 확인한다. 리소스 생성 비용을 사전에 확인한다.
4. Azure/CD OIDC 배포 ID 생성 (두 리소스가 존재한 뒤 실행):

```powershell
.\scripts\register_azure_cd_identity.ps1 `
  -SubscriptionId '<your-subscription-id>' `
  -FunctionAppName '<terraform output function_app_name>' `
  -FrontendStorageAccount '<terraform output storage_account_name>'
```

스크립트가 GitHub 저장소의 **불변 OIDC subject** `repo:Jvio7-7@301885494/Gather@1454942635:ref:refs/heads/main`에 대해서만 신뢰를 등록한다. GitHub `main` 브랜치로 호출된 작업에 맞춘 형식이다.

5. GitHub Secret/Variable 등록 후 **최종적으로** `GATHER_ENABLE_AZURE_CD=true` 설정:

| 종류 | 키 | 값 |
|---|---|---|
| Secret | `AZURE_CLIENT_ID` | CD용 사용자 할당 관리 ID clientId |
| Secret | `AZURE_TENANT_ID` | Tenant ID |
| Secret | `AZURE_SUBSCRIPTION_ID` | Subscription ID |
| Variable | `AZURE_FUNCTION_APP_NAME` | Azure Terraform `function_app_name` Output |
| Variable | `AZURE_FRONTEND_STORAGE_ACCOUNT` | Azure Terraform `storage_account_name` Output |
| Variable | `AZURE_API_BASE_URL` | `https://<app-name>.azurewebsites.net` |
| Variable | `GATHER_ENABLE_AZURE_CD` | `true` (준비 전 미설정) |
| Variable | `GATHER_ENABLE_AZURE_SMOKE` | SQL 테이블 확인 후에만 `true` (미설정 시 스킵) |

Azure Functions 자동 배포는 `Azure/functions-action@v1` + OIDC를 사용한다. Azure Storage 정적 웹사이트는 Blob 업로드를 수행한다. Azure Storage 정적 웹사이트만으로 Next.js의 `/login` 같은 경로가 원하는 방식으로 매핑되는지는 **새 환경에서 확인**해야 하며, 필요한 경우 프런트 라우팅/CDN/정적 URL 전략을 별도로 수정해야 한다.

### Azure와 AWS의 공유 키

Azure Terraform `jwt_secret`, `replication_secret`는 **이미 AWS에서 사용하는 값과 반드시 동일**해야 한다. Azure `aws_base_url`과 AWS `azure_base_url`도 양쪽 실제 주소로 교체·적용한 뒤 복제를 검증한다. 기존 비밀값을 **새 GitHub 커밋이나 채팅에 넣지 않는다.** Azure 데이터베이스와 AZ Functions를 배포했다는 사실만으로 양쪽 데이터의 완전한 일관성이 보장되는 것은 아니다.

## 5. Terraform 인프라 워크플로: 준비 항목

파일은 **완성되어 있으나**, GitHub에서 실제 `Terraform Plan/Apply`를 수행하려면 앱 배포 역할과 분리된 고권한 인프라 배포 ID/Role을 추가 준비해야 한다. 이 작업은 단순 앱 배포처럼 무조건 자동으로 돌리지 않는다.

AWS 수동 Infra용:

- GitHub Secret: `AWS_TERRAFORM_ROLE_TO_ASSUME` (별도의 GitHub OIDC IAM Role; 해당 스택의 리소스에 필요한 최소 권한 + S3 State 권한)
- GitHub Variable: `AWS_TFSTATE_BUCKET` (이미 생성한 S3 state 버킷)
- GitHub Secrets: `AWS_TF_VARS_JSON`, `AWS_FRONTEND_TF_VARS_JSON`, 선택 `AWS_GLOBAL_TF_VARS_JSON` — 각각 스택의 `terraform.tfvars`와 **동등한 유효 JSON 객체**. 기존 DB 비밀번호·JWT 키가 포함되므로 암호화된 GitHub Secret에만 입력한다.

Azure 수동 Infra용:

- GitHub Secret: `AZURE_TERRAFORM_CLIENT_ID` (별도의 OIDC ID/Service Principal, 상태 Blob 읽기/쓰기 및 리소스 관리 권한). `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`는 CD와 재사용 가능.
- GitHub Variables: `AZURE_TFSTATE_RESOURCE_GROUP`, `AZURE_TFSTATE_STORAGE_ACCOUNT`, `AZURE_TFSTATE_CONTAINER`
- GitHub Secrets: `AZURE_TF_VARS_JSON`, `AZURE_FRONTEND_TF_VARS_JSON`, 선택 `AZURE_DNS_TF_VARS_JSON`

예시 JSON 구조 (값은 반드시 실제로 필요한 스택 변수명과 일치해야 한다; 아래는 **예시, 실제 비밀값 아님**):

```json
{
  "db_password": "<replace-with-real-DB-password>",
  "jwt_secret": "<replace-with-shared-JWT-key>",
  "replication_secret": "<replace-with-shared-replication-key>",
  "azure_base_url": "https://example.invalid"
}
```

실제 Terraform plan 파일 및 JSON에는 보안 값이 포함될 수 있어 GitHub Artifact로 업로드하지 않는다. 현재 수동 IaC 워크플로는 같은 실행 안에서 Plan을 계산하고 `apply` 선택 시 그 Plan을 적용하며, 예상치 못한 삭제/교체를 기본 차단한다. GitHub 무료 비공개 저장소에서 Environment 승인 기능을 사용할 수 없는 경우에도 추가적인 명시 확인 문자열을 요구한다. 조직·프로덕션 배포에는 별도 승인 정책과 Role 분리가 더 필요하다.

`terraform/azure/main.tf`의 SQL `AllowAzureServices` 방화벽 규칙은 모든 Azure 서비스에서의 네트워크 접근 가능성을 넓히므로, 공개하기 전에 인증·네트워크 격리 대안을 검토하는 것이 좋다.

## 6. DNS/복제/장애 실험

`terraform/global`과 `terraform/dns-azure`는 **DNS를 운영하는 데 필요한 도메인/인증서와 별도 권한**이 전제된다. 실제 검증된 사용자 도메인/ACM 인증서/엔드포인트 없이 자동 적용하지 않는다. Github Variable `GATHER_ENABLE_DNS_STACKS`는 기본 미설정(비활성).

AWS/Azure 교차 복제는 현재 동기적인 글로벌 트랜잭션이 아니다. 지연·충돌·중복 처리 위험이 있으며, DNS failover 실험 결과를 데이터 일관성 보장으로 과장하지 않는다. 기존 `evaluation/` 실험을 신규 환경에서 다시 실행하고 실행 날짜·조건·표본·실패를 남긴다.

## 7. 향후 개선(현재 미구현, 구현 완료로 쓰면 안 됨)

- Terraform에 의한 Lambda Layer 업데이트가 자동 배포된 코드와 충돌하지 않는지 회귀 테스트
- 배포 전·후 스모크 테스트의 범위 확대, 자동 롤백(현재 **없음**)
- Azure 정적 라우트(`/login` 등) 실제 접근 검증 및 Front Door/라우팅 선택
- Terraform 적용 승인을 별도 리뷰어/Environment로 분리
- DB 마이그레이션 관리(현재 초기화 SQL은 최초 1회만 사용)
- AWS/Azure 데이터 충돌 해결과 복제 실패 재시도 보장

**중요:** 이 패치는 리포지토리 파일 변경만 제공한다. 사용자의 로컬 `terraform.tfstate`, GitHub Secrets, 운영 클라우드에 직접 접속하거나 변경하지 않았다. 항상 PR → CI → Merge → 실제 배포 검증의 이력을 남길 것.
