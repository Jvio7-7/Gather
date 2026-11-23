terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

# Deploy ONLY after both APIs, custom domains and TLS certificates are working.
data "azurerm_resource_group" "frontend" {
  name = var.frontend_resource_group_name
}

resource "azurerm_traffic_manager_profile" "api" {
  name                   = "${var.project_name}-api-tm"
  resource_group_name    = data.azurerm_resource_group.frontend.name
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
  name       = "aws"
  profile_id = azurerm_traffic_manager_profile.api.id
  target     = var.aws_api_host
  weight     = 50
}

resource "azurerm_traffic_manager_external_endpoint" "azure" {
  name       = "azure"
  profile_id = azurerm_traffic_manager_profile.api.id
  target     = var.azure_api_host
  weight     = 50
}

data "azurerm_dns_zone" "main" {
  name                = var.zone_name
  resource_group_name = data.azurerm_resource_group.frontend.name
}

resource "azurerm_dns_cname_record" "api" {
  name                = "api"
  zone_name           = data.azurerm_dns_zone.main.name
  resource_group_name = data.azurerm_resource_group.frontend.name
  ttl                 = 30
  record              = azurerm_traffic_manager_profile.api.fqdn
}

resource "azurerm_dns_cname_record" "www" {
  name                = "www"
  zone_name           = data.azurerm_dns_zone.main.name
  resource_group_name = data.azurerm_resource_group.frontend.name
  ttl                 = 30
  record              = var.cloudfront_host
}

output "tm_fqdn" {
  value = azurerm_traffic_manager_profile.api.fqdn
}
output "name_servers" {
  value = data.azurerm_dns_zone.main.name_servers
}
