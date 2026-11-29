# Enable only after BOTH API endpoints serve the shared HTTPS hostname.
# Targets are direct service hosts, never api.<zone> (would create a DNS loop).

resource "azurerm_traffic_manager_profile" "api" {
  count = var.enable_api_routing ? 1 : 0

  name                   = "${var.project_name}-api-tm"
  resource_group_name    = azurerm_dns_zone.main.resource_group_name
  traffic_routing_method = "Weighted"

  dns_config {
    relative_name = "${var.project_name}-api-tm"
    ttl           = 30
  }
  monitor_config {
    protocol                     = "HTTPS"
    port                         = 443
    path                         = "/health"
    interval_in_seconds          = 30
    timeout_in_seconds           = 10
    tolerated_number_of_failures = 3
  }
}

resource "azurerm_traffic_manager_external_endpoint" "aws" {
  count = var.enable_api_routing ? 1 : 0

  name       = "aws"
  profile_id = azurerm_traffic_manager_profile.api[0].id
  target     = var.aws_api_target
  weight     = 50

  custom_header {
    name  = "Host"
    value = "${var.record_name}.${var.zone_name}"
  }
}

resource "azurerm_traffic_manager_external_endpoint" "azure" {
  count = var.enable_api_routing ? 1 : 0

  name       = "azure"
  profile_id = azurerm_traffic_manager_profile.api[0].id
  target     = var.azure_function_domain
  weight     = 50

  custom_header {
    name  = "Host"
    value = "${var.record_name}.${var.zone_name}"
  }
}

resource "azurerm_dns_cname_record" "api" {
  count = var.enable_api_routing ? 1 : 0

  name                = var.record_name
  zone_name           = azurerm_dns_zone.main.name
  resource_group_name = azurerm_dns_zone.main.resource_group_name
  ttl                 = 30
  record              = azurerm_traffic_manager_profile.api[0].fqdn
}
