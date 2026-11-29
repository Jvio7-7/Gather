# Create the hostname after terraform/global has published asuid.api in both zones.
# TXT-only validation is the App Service domain-migration path; service DNS is
# deliberately not switched until STEP 80. TLS is managed at the site scope.
resource "azurerm_app_service_custom_hostname_binding" "api" {
  hostname            = "api.gather-up.ca"
  app_service_name    = azurerm_function_app_flex_consumption.main.name
  resource_group_name = azurerm_resource_group.main.name

  # The certificate is uploaded and bound to the site outside Terraform so
  # the private key/password do not enter remote state. Keep that binding.
  lifecycle {
    ignore_changes = [ssl_state, thumbprint]
  }
}

output "azure_api_custom_domain_url" {
  description = "Shared HTTPS API hostname (routing enabled separately)"
  value       = "https://${azurerm_app_service_custom_hostname_binding.api.hostname}"
}
