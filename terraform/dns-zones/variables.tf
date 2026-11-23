variable "subscription_id" {
  description = "Azure subscription ID containing gather-frontend-rg"
  type        = string
}

variable "zone_name" {
  description = "Registered public domain; do not include https://"
  type        = string
  default     = "gather-up.info"
}

variable "azure_dns_resource_group_name" {
  description = "Existing Azure resource group for the DNS zone"
  type        = string
  default     = "gather-frontend-rg"
}
