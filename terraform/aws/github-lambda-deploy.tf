
# Existing GitHub OIDC Provider
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

data "aws_caller_identity" "current" {}

# GitHub Actions trust policy
data "aws_iam_policy_document" "lambda_cd_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type = "Federated"
      identifiers = [
        data.aws_iam_openid_connect_provider.github.arn
      ]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:Jvio7-7@301885494/Gather@1454942635:ref:refs/heads/main"
      ]
    }
  }
}

# GitHub Actions Lambda deployment role
resource "aws_iam_role" "lambda_cd" {
  name = "gather-github-lambda-deploy"

  assume_role_policy = data.aws_iam_policy_document.lambda_cd_trust.json
}

# Permissions limited to Gather Lambda functions
data "aws_iam_policy_document" "lambda_cd" {
  statement {
    effect = "Allow"

    actions = [
      "lambda:GetFunction",
      "lambda:GetFunctionConfiguration",
      "lambda:UpdateFunctionCode"
    ]

    resources = [
      "arn:aws:lambda:${var.aws_region}:${data.aws_caller_identity.current.account_id}:function:${var.project_name}-*"
    ]
  }
}

resource "aws_iam_role_policy" "lambda_cd" {
  name   = "gather-lambda-deploy"
  role   = aws_iam_role.lambda_cd.id
  policy = data.aws_iam_policy_document.lambda_cd.json
}

output "github_lambda_deploy_role_arn" {
  value = aws_iam_role.lambda_cd.arn
}
