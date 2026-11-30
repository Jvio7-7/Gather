# Partially configured backend. Supply storage resource group, account, container,
# and a unique state key during terraform init (see README.md (deployment section)).
terraform {
  backend "azurerm" {}
}
