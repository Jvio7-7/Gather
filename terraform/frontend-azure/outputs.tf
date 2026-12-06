output "storage_account_name" {
  description = "Legacy static website storage account name"
  value       = azurerm_storage_account.frontend.name
}

output "site_url" {
  description = "Legacy Azure Storage static website URL (not the public www routing target)"
  value       = azurerm_storage_account.frontend.primary_web_endpoint
}

output "resource_group_name" {
  description = "Resource group containing the Azure frontend and DNS resources"
  value       = azurerm_resource_group.frontend.name
}
