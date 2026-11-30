# Auto-reconcile when Azure recovers. Route 53 health check for Azure goes
# ALARM while it's down and OK when it recovers; the OK transition triggers
# a Lambda (via SNS) that calls the AWS reconcile endpoint, so AWS pushes any
# writes Azure missed while it was down.

resource "aws_iam_role" "reconcile_trigger" {
  count = var.enable_auto_reconcile ? 1 : 0

  name = "${var.record_name}-reconcile-trigger-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "reconcile_trigger_basic" {
  count = var.enable_auto_reconcile ? 1 : 0

  role       = aws_iam_role.reconcile_trigger[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

data "archive_file" "reconcile_trigger" {
  count = var.enable_auto_reconcile ? 1 : 0

  type        = "zip"
  output_path = "${path.module}/reconcile-trigger.zip"

  source {
    filename = "index.js"
    content  = <<-JS
      // Called by SNS when Azure recovers. Hits the AWS reconcile endpoint.
      // Azure may answer /health before it can accept writes, so retry with
      // a backoff until the sync reports no failures.
      const https = require('https');

      const MAX_ATTEMPTS = 4;
      const BACKOFF_MS = 30000;
      const REQUEST_TIMEOUT_MS = 35000;

      const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

      function callReconcile() {
        const url = new URL(process.env.RECONCILE_URL);
        const body = JSON.stringify({ trigger: 'azure-recovery' });
        const options = {
          method: 'POST',
          hostname: url.hostname,
          path: url.pathname,
          headers: {
            'Content-Type': 'application/json',
            'x-replication-key': process.env.REPLICATION_SECRET,
            'Content-Length': Buffer.byteLength(body),
          },
        };
        return new Promise((resolve, reject) => {
          const req = https.request(options, (res) => {
            let data = '';
            res.on('data', (c) => (data += c));
            res.on('end', () => {
              clearTimeout(timeout);
              resolve({ status: res.statusCode, body: data });
            });
            res.on('error', onError);
            res.on('aborted', () => onError(new Error('Reconcile response was interrupted')));
          });
          // Bound the whole request, including connection and response time.
          const timeout = setTimeout(() => {
            req.destroy(new Error('Reconcile request timed out'));
          }, REQUEST_TIMEOUT_MS);
          function onError(err) {
            clearTimeout(timeout);
            reject(err);
          }
          req.on('error', onError);
          req.write(body);
          req.end();
        });
      }

      exports.handler = async () => {
        let lastError;
        for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
          try {
            const response = await callReconcile();
            let failed = null;
            try {
              failed = JSON.parse(response.body).synced.failed;
            } catch (e) {
              // An unparseable body is a failed attempt, not a completed sync.
            }

            console.log(
              'reconcile attempt ' + attempt + '/' + MAX_ATTEMPTS + ':',
              response.status,
              'failed:', failed
            );

            if (response.status === 200 && failed === 0) {
              return { attempts: attempt, ...response };
            }
            lastError = new Error('Incomplete reconcile: HTTP ' + response.status + ', failed: ' + failed);
          } catch (err) {
            lastError = err;
            console.error('reconcile attempt ' + attempt + '/' + MAX_ATTEMPTS + ' failed:', err.message);
          }
          if (attempt < MAX_ATTEMPTS) {
            await sleep(BACKOFF_MS);
          }
        }
        // SNS invokes Lambda asynchronously: throwing lets Lambda record and
        // retry the failure instead of acknowledging an incomplete recovery.
        throw new Error('Reconcile failed after ' + MAX_ATTEMPTS + ' attempts: ' + lastError.message);
      };
    JS
  }
}

resource "aws_lambda_function" "reconcile_trigger" {
  count = var.enable_auto_reconcile ? 1 : 0

  function_name    = "${var.record_name}-reconcile-trigger"
  filename         = data.archive_file.reconcile_trigger[0].output_path
  source_code_hash = data.archive_file.reconcile_trigger[0].output_base64sha256
  handler          = "index.handler"
  runtime          = "nodejs22.x"
  role             = aws_iam_role.reconcile_trigger[0].arn
  timeout          = 300

  environment {
    variables = {
      RECONCILE_URL      = "https://${var.aws_api_domain}/replicate/reconcile"
      REPLICATION_SECRET = var.replication_secret
    }
  }
}

resource "aws_sns_topic" "azure_recovery" {
  count = var.enable_auto_reconcile ? 1 : 0

  name = "${var.record_name}-azure-recovery"
}

# Grant only this alarm the service permission to publish recovery events.
data "aws_caller_identity" "reconcile" {
  count = var.enable_auto_reconcile ? 1 : 0
}

resource "aws_sns_topic_policy" "azure_recovery" {
  count = var.enable_auto_reconcile ? 1 : 0

  arn = aws_sns_topic.azure_recovery[0].arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountOwnerAccess"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.reconcile[0].account_id}:root" }
        Action = [
          "sns:AddPermission",
          "sns:DeleteTopic",
          "sns:GetTopicAttributes",
          "sns:ListSubscriptionsByTopic",
          "sns:Publish",
          "sns:RemovePermission",
          "sns:SetTopicAttributes",
          "sns:Subscribe",
        ]
        Resource = aws_sns_topic.azure_recovery[0].arn
      },
      {
        Sid       = "AllowRecoveryAlarm"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.azure_recovery[0].arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = "arn:aws:cloudwatch:us-east-1:${data.aws_caller_identity.reconcile[0].account_id}:alarm:${var.record_name}-azure-endpoint-down"
          }
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.reconcile[0].account_id
          }
        }
      }
    ]
  })
}

resource "aws_sns_topic_subscription" "azure_recovery" {
  count = var.enable_auto_reconcile ? 1 : 0

  topic_arn = aws_sns_topic.azure_recovery[0].arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.reconcile_trigger[0].arn

  depends_on = [aws_lambda_permission.allow_sns]
}

resource "aws_lambda_permission" "allow_sns" {
  count = var.enable_auto_reconcile ? 1 : 0

  statement_id  = "AllowSNSInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.reconcile_trigger[0].function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.azure_recovery[0].arn
}

# HealthCheckStatus is 1 when healthy, 0 when down. Notify on the OK
# transition (recovery). Route 53 publishes CloudWatch metrics every 60 seconds.
# Three unhealthy periods trigger ALARM; returning to OK invokes the trigger.
resource "aws_cloudwatch_metric_alarm" "azure_down" {
  count = var.enable_auto_reconcile ? 1 : 0

  alarm_name          = "${var.record_name}-azure-endpoint-down"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  dimensions          = { HealthCheckId = aws_route53_health_check.azure_endpoint[0].id }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"

  ok_actions = [aws_sns_topic.azure_recovery[0].arn]

  depends_on = [
    aws_sns_topic_policy.azure_recovery,
    aws_sns_topic_subscription.azure_recovery,
    aws_lambda_permission.allow_sns,
    aws_iam_role_policy_attachment.reconcile_trigger_basic,
  ]

  alarm_description = "Azure endpoint health; OK transition triggers reconcile from AWS."
}

output "reconcile_trigger_function" {
  description = "Name of the Lambda that auto-triggers reconcile on Azure recovery"
  value       = try(aws_lambda_function.reconcile_trigger[0].function_name, null)
}
