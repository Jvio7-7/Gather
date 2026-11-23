# STEP 73 — Request ACM certificates and publish validation CNAME records.
# The existing DNS zones are managed by main.tf in this SAME Terraform state.
# Do not add aws_acm_certificate_validation yet: the registrar still points to
# retired name servers, so certificates will remain PENDING_VALIDATION.

# Default AWS provider in main.tf is us-east-1 (required for CloudFront ACM).
# API Gateway's Regional custom domain requires ACM in ap-southeast-1.
provider "aws" {
  alias  = "singapore"
  region = "ap-southeast-1"
}

resource "aws_acm_certificate" "api" {
  provider          = aws.singapore
  domain_name       = "api.${var.zone_name}"
  validation_method = "DNS"

  tags = {
    Project = "Gather"
    Usage   = "api-gateway"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate" "frontend" {
  # The existing default AWS provider is us-east-1.
  domain_name       = "www.${var.zone_name}"
  validation_method = "DNS"

  tags = {
    Project = "Gather"
    Usage   = "cloudfront"
  }

  lifecycle {
    create_before_destroy = true
  }
}

locals {
  # Each certificate covers exactly one domain, so each has one DVO entry.
  api_validation = one(aws_acm_certificate.api.domain_validation_options)
  web_validation = one(aws_acm_certificate.frontend.domain_validation_options)
}

# Route 53 copy of both DNS validation records.
resource "aws_route53_record" "api_acm_validation" {
  zone_id = aws_route53_zone.main.zone_id
  name    = local.api_validation.resource_record_name
  type    = "CNAME"
  ttl     = 60
  records = [local.api_validation.resource_record_value]
}

resource "aws_route53_record" "web_acm_validation" {
  zone_id = aws_route53_zone.main.zone_id
  name    = local.web_validation.resource_record_name
  type    = "CNAME"
  ttl     = 60
  records = [local.web_validation.resource_record_value]
}

# Azure DNS stores record names RELATIVE to the DNS zone (no gather-up.info suffix).
# Keep the record values identical in both providers for future DNS co-hosting.
resource "azurerm_dns_cname_record" "api_acm_validation" {
  name = trimsuffix(
    trimsuffix(local.api_validation.resource_record_name, "."),
    ".${var.zone_name}"
  )
  zone_name           = azurerm_dns_zone.main.name
  resource_group_name = azurerm_dns_zone.main.resource_group_name
  ttl                 = 60
  record              = trimsuffix(local.api_validation.resource_record_value, ".")
}

resource "azurerm_dns_cname_record" "web_acm_validation" {
  name = trimsuffix(
    trimsuffix(local.web_validation.resource_record_name, "."),
    ".${var.zone_name}"
  )
  zone_name           = azurerm_dns_zone.main.name
  resource_group_name = azurerm_dns_zone.main.resource_group_name
  ttl                 = 60
  record              = trimsuffix(local.web_validation.resource_record_value, ".")
}
