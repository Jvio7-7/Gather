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
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

# Route 53, CloudFront ACM and the Route 53 recovery alarm use us-east-1.
provider "aws" {
  region = "us-east-1"
}

# Regional API Gateway ACM must be requested in Singapore.
provider "aws" {
  alias  = "singapore"
  region = "ap-southeast-1"
}

provider "azurerm" {
  features {}
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}
