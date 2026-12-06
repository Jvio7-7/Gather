output "function_app_name" {
  description = "Deployed Azure Function App name"
  value       = azurerm_function_app_flex_consumption.main.name
}

output "function_app_url" {
  description = "Base URL for the deployed Function App"
  value       = "https://${azurerm_function_app_flex_consumption.main.default_hostname}"
}

output "sql_server_fqdn" {
  description = "Azure SQL Server fully qualified domain name"
  value       = azurerm_mssql_server.main.fully_qualified_domain_name
}
