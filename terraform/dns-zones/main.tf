terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

# Route 53 public DNS zones are global; the provider still requires a region.
provider "aws" {
  region = "us-east-1"
}

provider "azurerm" {
  features {}
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

# DNS zone ownership lives ONLY in this Terraform root.
# Future routing stacks (global, dns-azure) READ these existing zones.
resource "aws_route53_zone" "main" {
  name    = var.zone_name
  comment = "Gather portfolio public DNS zone (managed in terraform/dns-zones)"

  tags = {
    Project = "Gather"
    Stack   = "dns-zones"
  }
}

resource "azurerm_dns_zone" "main" {
  name                = var.zone_name
  resource_group_name = var.azure_dns_resource_group_name

  tags = {
    Project = "Gather"
    Stack   = "dns-zones"
  }
}
