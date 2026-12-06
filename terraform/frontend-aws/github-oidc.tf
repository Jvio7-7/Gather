
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# Restrict role assumption to Gather's main branch.
data "aws_iam_policy_document" "github_assume" {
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

resource "aws_iam_role" "github_frontend_deploy" {
  name = "gather-github-frontend-deploy"

  assume_role_policy = data.aws_iam_policy_document.github_assume.json
}

data "aws_iam_policy_document" "frontend_deploy" {
  statement {
    sid = "ListFrontendBucket"

    actions = [
      "s3:ListBucket",
      "s3:GetBucketLocation"
    ]

    resources = [aws_s3_bucket.frontend.arn]
  }

  statement {
    sid = "ManageFrontendFiles"

    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject"
    ]

    resources = ["${aws_s3_bucket.frontend.arn}/*"]
  }

  statement {
    sid = "InvalidateCloudFront"

    actions = [
      "cloudfront:CreateInvalidation"
    ]

    resources = [
      aws_cloudfront_distribution.frontend.arn
    ]
  }
}

resource "aws_iam_role_policy" "frontend_deploy" {
  name   = "gather-frontend-deploy"
  role   = aws_iam_role.github_frontend_deploy.id
  policy = data.aws_iam_policy_document.frontend_deploy.json
}

output "github_actions_role_arn" {
  value = aws_iam_role.github_frontend_deploy.arn
}
