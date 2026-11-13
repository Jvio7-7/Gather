# Gather AWS Lambda 자동 배포 설정

본 패치는 다음 파일 두 개를 추가한다.

- `.github/workflows/cd-aws-lambda.yml`
- `scripts/deploy_aws_lambda.py`

현재 `ci.yml`에는 아래의 독립 작업을 `jobs:` 안에 (기존 `deploy_aws_frontend`와 같은 들여쓰기) 추가한다.

```yaml
  deploy_aws_lambda:
    name: Deploy AWS Lambda
    needs:
      - application
      - infrastructure
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    permissions:
      contents: read
      id-token: write
    uses: ./.github/workflows/cd-aws-lambda.yml
    secrets:
      AWS_LAMBDA_ROLE_TO_ASSUME: ${{ secrets.AWS_LAMBDA_ROLE_TO_ASSUME }}
```

GitHub > Settings > Secrets and variables > Actions > Repository secrets에
`AWS_LAMBDA_ROLE_TO_ASSUME`를 등록한다. 값은 AWS Terraform 폴더에서
`terraform output -raw github_lambda_deploy_role_arn`으로 확인한 ARN을 사용한다.
기존 Repository Variables `AWS_REGION`과 `API_BASE_URL`은 재사용한다.

로컬에서 (AWS 없이) 함수 매핑 확인:

```
python scripts/deploy_aws_lambda.py --check
```

브랜치 `feat/lambda-cd`에서 CI 워크플로 변경을 Commit/Push하고, PR의 CI가
통과하면 `main`에 병합한다. 자동 CD는 `main`에서만 작동한다.

CD는 각 함수 ZIP의 SHA-256을 AWS Lambda의 `CodeSha256`과 비교하여
서로 다른 함수만 업데이트하고, 각 함수의 업데이트 완료를 기다린 후
`GET /health`를 호출한다.

* 주의: `lambda/layer/nodejs/`에 대한 수정은 Terraform Layer 업데이트에 포함해야 한다.
  이 자동 배포는 Layer를 변경하지 않는다.
* 주의: 배포 후 복구(rollback)는 별도 개선 과제다. 이 작업이 자동 롤백을
  수행하는 것은 아니다.
* 주의: 같은 시점에 로컬 Terraform apply로 같은 함수를 수정하지 않도록 한다.
* 처음 실행할 때 배포 ZIP과 기존 함수의 해시가 다르면 여러 함수가 업데이트될 수 있다.
