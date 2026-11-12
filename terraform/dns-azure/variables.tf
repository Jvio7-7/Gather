variable "subscription_id" {
  type = string
}

variable "frontend_resource_group_name" {
  type = string
}

variable "project_name" {
  type    = string
  default = "gather"
}

variable "zone_name" {
  type = string
}

variable "aws_api_host" {
  type = string
}

variable "azure_api_host" {
  type = string
}

variable "cloudfront_host" {
  type = string
}
