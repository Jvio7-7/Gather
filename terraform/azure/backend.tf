# Partially configured backend. Supply storage resource group, account, container,
# and a unique state key during terraform init (see docs/cicd-complete-ko.md).
terraform {
  backend "azurerm" {}
}
