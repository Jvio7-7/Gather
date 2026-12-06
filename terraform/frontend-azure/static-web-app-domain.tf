resource "azurerm_static_web_app_custom_domain" "www" {
  static_web_app_id = azurerm_static_web_app.frontend.id
  domain_name       = "www.gather-up.ca"
  validation_type   = "dns-txt-token"
}

output "static_web_app_www_validation_token" {
  description = "DNS TXT token for www.gather-up.ca"
  value       = azurerm_static_web_app_custom_domain.www.validation_token
  sensitive   = true
}