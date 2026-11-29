# Global owns both public DNS zones. No external zone lookup or duplicate owner.
resource "aws_route53_zone" "main" {
  name    = var.zone_name
  comment = "Gather portfolio public DNS zone (managed in terraform/global)"

  tags = {
    Project = "Gather"
    Stack   = "global"
  }
}

resource "azurerm_dns_zone" "main" {
  name                = var.zone_name
  resource_group_name = var.azure_dns_resource_group_name

  tags = {
    Project = "Gather"
    Stack   = "global"
  }
}
