# Import both provider-created apex NS records before enabling management.
# Verify both zones before changing registrar delegation.

locals {
  combined_name_servers = sort(distinct(concat(
    [
      for ns in aws_route53_zone.main.name_servers :
      "${trimsuffix(ns, ".")}."
    ],
    [
      for ns in azurerm_dns_zone.main.name_servers :
      "${trimsuffix(ns, ".")}."
    ]
  )))
}

resource "aws_route53_record" "apex_ns" {
  count = var.manage_apex_ns ? 1 : 0

  zone_id = aws_route53_zone.main.zone_id
  name    = var.zone_name
  type    = "NS"
  ttl     = 172800
  records = local.combined_name_servers

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_dns_ns_record" "apex_ns" {
  count = var.manage_apex_ns ? 1 : 0

  name                = "@"
  zone_name           = azurerm_dns_zone.main.name
  resource_group_name = azurerm_dns_zone.main.resource_group_name
  ttl                 = 172800
  records             = local.combined_name_servers

  lifecycle {
    prevent_destroy = true
  }
}

output "combined_name_servers" {
  description = "Combined AWS and Azure authoritative name servers"
  value       = local.combined_name_servers
}
