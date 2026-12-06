# Mirror the SWA custom-domain ownership proof on both authoritative zones.
# This TXT token is public DNS data, not the SWA deployment API key.
variable "azure_web_verification_token" {
  description = "Current SWA custom-domain TXT validation token for www; null before domain binding"
  type        = string
  default     = null
}

resource "aws_route53_record" "azure_web_verification" {
  count   = var.azure_web_verification_token == null ? 0 : 1
  zone_id = aws_route53_zone.main.zone_id
  name    = "_dnsauth.www"
  type    = "TXT"
  ttl     = 60
  records = [var.azure_web_verification_token]
}

resource "azurerm_dns_txt_record" "azure_web_verification" {
  count               = var.azure_web_verification_token == null ? 0 : 1
  name                = "_dnsauth.www"
  zone_name           = azurerm_dns_zone.main.name
  resource_group_name = azurerm_dns_zone.main.resource_group_name
  ttl                 = 60

  record {
    value = var.azure_web_verification_token
  }
}
