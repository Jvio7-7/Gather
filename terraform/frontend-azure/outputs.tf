output "storage_account_name" {
  description = "Storage account name - used by the deploy script to upload files"
  value       = azurerm_storage_account.frontend.name
}

output "site_url" {
  description = "Legacy Azure Storage static website URL (not the public www routing target)"
  value       = azurerm_storage_account.frontend.primary_web_endpoint
}

output "resource_group_name" {
  description = "Resource group for the optional DNS/Traffic Manager stack"
  value       = azurerm_resource_group.frontend.name
}
