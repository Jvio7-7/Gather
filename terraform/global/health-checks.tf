# /health runs a SELECT 1 against the db, so it checks the db too, not
# just whether the function responds

resource "aws_route53_health_check" "aws_endpoint" {
  count = var.enable_api_routing ? 1 : 0

  fqdn              = var.aws_api_domain
  port              = 443
  type              = "HTTPS"
  resource_path     = "/health"
  failure_threshold = 3
  request_interval  = 30

  tags = {
    Name = "aws-lambda-health"
  }
}

resource "aws_route53_health_check" "azure_endpoint" {
  count = var.enable_api_routing ? 1 : 0

  fqdn              = var.azure_function_domain
  port              = 443
  type              = "HTTPS"
  resource_path     = "/health"
  failure_threshold = 3
  request_interval  = 30

  tags = {
    Name = "azure-functions-health"
  }
}
