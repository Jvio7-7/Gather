variable "aws_region" {
  description = "AWS region to deploy into (paired with Azure southeastasia for geographic parity)"
  type        = string
  default     = "ap-southeast-1"
}

variable "db_username" {
  description = "Master username for RDS PostgreSQL"
  type        = string
  default     = "gatheradmin"
}

variable "db_password" {
  description = "Master password for RDS PostgreSQL"
  type        = string
  sensitive   = true
}

variable "db_name" {
  description = "Database name"
  type        = string
  default     = "gatherdb"
}

variable "project_name" {
  description = "Prefix used for naming resources"
  type        = string
  default     = "gather"
}

variable "azure_base_url" {
  description = "Direct Azure Function App base URL without an /api suffix, e.g. https://your-azure-function.azurewebsites.net"
  type        = string
}

variable "jwt_secret" {
  description = "Shared secret for signing/verifying JWTs - MUST match the value used in terraform/azure exactly, so tokens issued by either cloud validate on both"
  type        = string
  sensitive   = true
}

variable "replication_secret" {
  description = "Shared secret authenticating the internal /replicate/* endpoints - MUST match the value used in terraform/azure exactly"
  type        = string
  sensitive   = true
}
