# Supply the storage resource group, account, container and unique state key
# during terraform init; see docs/deployment.md.
terraform {
  backend "azurerm" {}
}
