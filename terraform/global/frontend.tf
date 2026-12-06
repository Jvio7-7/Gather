# Keep existing www routing until both frontends, TLS and probes are verified.
# Origin-specific HTTPS health checks avoid a DNS loop through www.<zone>.

variable "azure_frontend_domain" {
  description = "Direct Azure Static Web Apps default hostname; null disables Azure web probes"
  type        = string
  default     = null

  validation {
    condition     = var.azure_frontend_domain == null || can(regex("^[a-z0-9][a-z0-9.-]*\\.azurestaticapps\\.net$", var.azure_frontend_domain))
    error_message = "Use the actual Azure Static Web Apps hostname, without scheme or path."
  }
}

variable "enable_web_active_active" {
  description = "Publish both frontend targets after verifying shared-host TLS, content and health"
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_web_active_active || (var.enable_web_routing && var.azure_frontend_domain != null)
    error_message = "Active-active www routing requires web routing and a direct Azure Static Web Apps hostname."
  }
}

locals {
  web_probes_enabled = var.enable_web_routing && var.azure_frontend_domain != null
}

resource "aws_route53_health_check" "aws_frontend" {
  count = var.enable_web_routing ? 1 : 0

  fqdn              = var.aws_frontend_domain
  port              = 443
  type              = "HTTPS"
  resource_path     = "/"
  failure_threshold = 3
  request_interval  = 30

  tags = {
    Name = "aws-cloudfront-frontend-health"
  }
}

resource "aws_route53_health_check" "azure_frontend" {
  count = local.web_probes_enabled ? 1 : 0

  fqdn              = var.azure_frontend_domain
  port              = 443
  type              = "HTTPS"
  resource_path     = "/"
  failure_threshold = 3
  request_interval  = 30
  enable_sni        = true

  tags = {
    Name = "azure-swa-frontend-health"
  }
}

# Preserve the existing AWS weighted record and health check address in state.
resource "aws_route53_record" "www_aws" {
  count = var.enable_web_routing ? 1 : 0

  zone_id        = aws_route53_zone.main.zone_id
  name           = "www"
  type           = "CNAME"
  ttl            = 30
  records        = [var.aws_frontend_domain]
  set_identifier = "aws"

  weighted_routing_policy {
    weight = 50
  }

  health_check_id = aws_route53_health_check.aws_frontend[0].id
}

resource "aws_route53_record" "www_azure" {
  count = var.enable_web_active_active ? 1 : 0

  zone_id        = aws_route53_zone.main.zone_id
  name           = "www"
  type           = "CNAME"
  ttl            = 30
  records        = [var.azure_frontend_domain]
  set_identifier = "azure"

  weighted_routing_policy {
    weight = 50
  }

  health_check_id = aws_route53_health_check.azure_frontend[0].id
}

# Independent frontend Traffic Manager profile. The API profile is unchanged.
resource "azurerm_traffic_manager_profile" "web" {
  count = local.web_probes_enabled ? 1 : 0

  name                   = "${var.project_name}-web-tm"
  resource_group_name    = azurerm_dns_zone.main.resource_group_name
  traffic_routing_method = "Weighted"

  dns_config {
    relative_name = "${var.project_name}-web-tm"
    ttl           = 30
  }

  monitor_config {
    protocol                     = "HTTPS"
    port                         = 443
    path                         = "/"
    interval_in_seconds          = 30
    timeout_in_seconds           = 10
    tolerated_number_of_failures = 3
  }
}

resource "azurerm_traffic_manager_external_endpoint" "web_aws" {
  count = local.web_probes_enabled ? 1 : 0

  name       = "aws"
  profile_id = azurerm_traffic_manager_profile.web[0].id
  target     = var.aws_frontend_domain
  weight     = 50
}

resource "azurerm_traffic_manager_external_endpoint" "web_azure" {
  count = local.web_probes_enabled ? 1 : 0

  name       = "azure"
  profile_id = azurerm_traffic_manager_profile.web[0].id
  target     = var.azure_frontend_domain
  weight     = 50
}

# Stage probes independently; switch the existing Azure DNS record in place.
resource "azurerm_dns_cname_record" "www" {
  count = var.enable_web_routing ? 1 : 0

  name                = "www"
  zone_name           = azurerm_dns_zone.main.name
  resource_group_name = azurerm_dns_zone.main.resource_group_name
  ttl                 = 30
  record              = var.enable_web_active_active ? azurerm_traffic_manager_profile.web[0].fqdn : var.aws_frontend_domain

  depends_on = [azurerm_traffic_manager_external_endpoint.web_aws, azurerm_traffic_manager_external_endpoint.web_azure]
}

output "aws_frontend_health_check_id" {
  description = "Route 53 health check for the CloudFront frontend"
  value       = try(aws_route53_health_check.aws_frontend[0].id, null)
}

output "azure_frontend_health_check_id" {
  description = "Route 53 health check for the Azure Static Web Apps frontend"
  value       = try(aws_route53_health_check.azure_frontend[0].id, null)
}

output "web_tm_fqdn" {
  description = "Weighted frontend Traffic Manager profile hostname"
  value       = try(azurerm_traffic_manager_profile.web[0].fqdn, null)
}
