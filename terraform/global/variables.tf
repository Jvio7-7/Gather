variable "subscription_id" {
  description = "Azure subscription containing the DNS resource group"
  type        = string
}

variable "zone_name" {
  description = "Registered public domain (no URL scheme)"
  type        = string
  default     = "gather-up.ca"

  validation {
    condition     = var.zone_name == "gather-up.ca"
    error_message = "This migration is scoped to gather-up.ca; do not recreate the retired .info zones."
  }
}

variable "azure_dns_resource_group_name" {
  description = "Existing Azure DNS resource group (not created by global)"
  type        = string
  default     = "gather-frontend-rg"
}

variable "project_name" {
  type    = string
  default = "gather"
}

variable "record_name" {
  description = "Shared API hostname label"
  type        = string
  default     = "api"

  validation {
    condition     = var.record_name == "api"
    error_message = "The ACM API certificate is requested for api.<zone>."
  }
}

variable "manage_apex_ns" {
  description = "Manage both existing apex NS record sets; import them before applying"
  type        = bool
  default     = false
}

variable "enable_web_routing" {
  description = "Publish www to CloudFront after its custom domain and TLS are ready"
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_web_routing || try(endswith(var.aws_frontend_domain, ".cloudfront.net"), false)
    error_message = "Web routing requires the actual CloudFront distribution hostname."
  }
}

variable "enable_api_routing" {
  description = "Enable weighted API DNS and probes only after TLS and both custom-domain bindings are verified"
  type        = bool
  default     = false

  validation {
    condition = !var.enable_api_routing || try(
      length(trimspace(var.aws_api_domain)) > 0 &&
      length(trimspace(var.aws_api_target)) > 0 &&
      length(trimspace(var.azure_function_domain)) > 0 &&
      var.aws_api_target != "${var.record_name}.${var.zone_name}" &&
      var.azure_function_domain != "${var.record_name}.${var.zone_name}",
      false
    )
    error_message = "API routing requires direct AWS and Azure hosts, not the shared API DNS name."
  }
}

variable "enable_auto_reconcile" {
  description = "Enable the AWS recovery trigger after API routing and replication configuration are verified"
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_auto_reconcile || (var.enable_api_routing && try(length(trimspace(var.replication_secret)) > 0, false))
    error_message = "Recovery requires API routing and the existing shared replication secret."
  }
}

variable "aws_api_domain" {
  description = "Raw AWS API Gateway execute-api hostname for direct health and recovery calls"
  type        = string
  default     = null
}

variable "aws_api_target" {
  description = "Regional API Gateway custom-domain target hostname, not api.<zone>"
  type        = string
  default     = null
}

variable "azure_function_domain" {
  description = "Direct Azure Function App hostname, not api.<zone>"
  type        = string
  default     = null
}

variable "aws_frontend_domain" {
  description = "CloudFront distribution hostname, no URL scheme"
  type        = string
  default     = null
}

variable "replication_secret" {
  description = "Existing shared replication secret (never put in source control)"
  type        = string
  sensitive   = true
  default     = null
}
