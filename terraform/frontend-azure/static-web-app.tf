# Azure Static Web Apps Free is the Azure frontend for the shared www hostname.
# Deploy static content via CI; DNS and TLS are configured separately.
variable "static_web_app_region" {
  description = "Region for the Static Web App; choose one permitted by the subscription."
  type        = string
  default     = "eastasia"
}

resource "azurerm_static_web_app" "frontend" {
  name                = "${var.project_name}-frontend-swa-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.frontend.name
  location            = var.static_web_app_region
  sku_tier            = "Free"
  sku_size            = "Free"

  # Deploy the existing static export separately; no auto-generated workflow.
  lifecycle {
    ignore_changes = [repository_branch, repository_url]
  }
}

output "static_web_app_name" {
  description = "Static Web App resource name."
  value       = azurerm_static_web_app.frontend.name
}

output "static_web_app_hostname" {
  description = "Default HTTPS hostname for deployment verification."
  value       = azurerm_static_web_app.frontend.default_host_name
}
