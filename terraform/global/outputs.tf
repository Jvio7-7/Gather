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

output "aws_api_acm_certificate_arn" {
  description = "Regional API Gateway certificate in ap-southeast-1"
  value       = aws_acm_certificate.api.arn
}

output "cloudfront_acm_certificate_arn" {
  description = "CloudFront certificate in us-east-1"
  value       = aws_acm_certificate.frontend.arn
}

output "api_acm_validation_cname" {
  description = "Expected DNS validation CNAME for api.the configured domain"
  value = {
    name   = local.api_validation.resource_record_name
    target = local.api_validation.resource_record_value
  }
}

output "web_acm_validation_cname" {
  description = "Expected DNS validation CNAME for www.the configured domain"
  value = {
    name   = local.web_validation.resource_record_name
    target = local.web_validation.resource_record_value
  }
}

output "zone_id" {
  description = "Route 53 hosted zone ID"
  value       = aws_route53_zone.main.zone_id
}

output "name_servers" {
  description = "Route 53's assigned name servers - query these directly for the failover experiment"
  value       = aws_route53_zone.main.name_servers
}

output "record_fqdn" {
  description = "The full name to query, e.g. dig @<name_server> <this_value> CNAME"
  value       = "${var.record_name}.${var.zone_name}"
}

output "aws_health_check_id" {
  description = "Route 53 health check ID for the AWS endpoint (useful for checking status via CLI)"
  value       = try(aws_route53_health_check.aws_endpoint[0].id, null)
}

output "azure_health_check_id" {
  description = "Route 53 health check ID for the Azure endpoint (useful for checking status via CLI)"
  value       = try(aws_route53_health_check.azure_endpoint[0].id, null)
}

output "tm_fqdn" {
  description = "Azure Traffic Manager profile hostname once API routing is enabled"
  value       = try(azurerm_traffic_manager_profile.api[0].fqdn, null)
}
