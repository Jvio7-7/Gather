output "aws_zone_id" {
  description = "Route 53 hosted zone ID"
  value       = aws_route53_zone.main.zone_id
}

output "aws_name_servers" {
  description = "Four new Route 53 authoritative name servers"
  value       = aws_route53_zone.main.name_servers
}

output "azure_zone_id" {
  description = "Azure DNS zone resource ID"
  value       = azurerm_dns_zone.main.id
}

output "azure_name_servers" {
  description = "Four new Azure DNS authoritative name servers"
  value       = azurerm_dns_zone.main.name_servers
}

output "zone_name" {
  value = var.zone_name
}
