# Azure's public hostname ownership proof must exist on BOTH authoritative DNS providers.
# This is not a credential. Update the value if the Function App is recreated.
variable "azure_api_verification_id" {
  description = "Public customDomainVerificationId of the Azure Function App"
  type        = string
  default     = "62E2F0A1E34F1CBA42DC585ACDE4E6289CAC652296A30B8BA6C491300A4B5B4B"
}

resource "aws_route53_record" "azure_api_verification" {
  zone_id = aws_route53_zone.main.zone_id
  name    = "asuid.${var.record_name}"
  type    = "TXT"
  ttl     = 60
  records = [var.azure_api_verification_id]
}

resource "azurerm_dns_txt_record" "azure_api_verification" {
  name                = "asuid.${var.record_name}"
  zone_name           = azurerm_dns_zone.main.name
  resource_group_name = azurerm_dns_zone.main.resource_group_name
  ttl                 = 60

  record {
    value = var.azure_api_verification_id
  }
}
