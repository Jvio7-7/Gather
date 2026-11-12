variable "aws_region" {
  description = "AWS region for the S3 bucket (CloudFront itself is global regardless)"
  type        = string
  default     = "ap-southeast-1"
}

variable "project_name" {
  description = "Prefix used for naming resources"
  type        = string
  default     = "gather"
}

variable "custom_domain" {
  description = "Optional custom hostname (e.g., www.your-domain.com). Leave blank for the initial CloudFront domain."
  type        = string
  default     = ""
}

variable "acm_certificate_arn" {
  description = "Validated ACM certificate ARN in us-east-1. Required only when custom_domain is set."
  type        = string
  default     = ""
}
