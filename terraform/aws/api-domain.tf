# STEP 78 — Regional custom domain for the existing HTTP API.
# The global stack owns the ACM certificate and public DNS records.
# For a fresh deployment before ACM is issued, explicitly set this to null.
variable "api_custom_domain" {
  description = "Shared API hostname; null disables the custom-domain binding during bootstrap"
  type        = string
  default     = "api.gather-up.ca"
}

# Use the existing issued certificate in the AWS stack's Singapore region.
# Fail rather than selecting an ambiguous certificate if more than one matches.
data "aws_acm_certificate" "api_custom_domain" {
  count    = var.api_custom_domain == null ? 0 : 1
  domain   = var.api_custom_domain
  statuses = ["ISSUED"]
  types    = ["AMAZON_ISSUED"]

  tags = {
    Project = "Gather"
    Usage   = "api-gateway"
  }
}

resource "aws_apigatewayv2_domain_name" "custom" {
  count       = var.api_custom_domain == null ? 0 : 1
  domain_name = var.api_custom_domain

  domain_name_configuration {
    certificate_arn = data.aws_acm_certificate.api_custom_domain[0].arn
    endpoint_type   = "REGIONAL"
    security_policy = "TLS_1_2"
  }

  tags = {
    Project = "Gather"
  }
}

# No mapping key: keep existing routes (e.g. /health) at the root path.
resource "aws_apigatewayv2_api_mapping" "custom" {
  count       = var.api_custom_domain == null ? 0 : 1
  api_id      = aws_apigatewayv2_api.http_api.id
  domain_name = aws_apigatewayv2_domain_name.custom[0].id
  stage       = aws_apigatewayv2_stage.default.id
}

output "api_custom_domain_url" {
  description = "Shared HTTPS API URL (public DNS is managed by global)"
  value       = var.api_custom_domain == null ? null : "https://${var.api_custom_domain}"
}

output "aws_api_target" {
  description = "Regional API Gateway target hostname for the global DNS stack, without a URL scheme"
  value       = one(aws_apigatewayv2_domain_name.custom[*].domain_name_configuration[0].target_domain_name)
}
