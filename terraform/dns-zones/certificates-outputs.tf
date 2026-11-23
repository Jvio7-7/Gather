output "aws_api_acm_certificate_arn" {
  description = "Regional API Gateway certificate in ap-southeast-1"
  value       = aws_acm_certificate.api.arn
}

output "cloudfront_acm_certificate_arn" {
  description = "CloudFront certificate in us-east-1"
  value       = aws_acm_certificate.frontend.arn
}

output "api_acm_validation_cname" {
  description = "Expected DNS validation CNAME for api.gather-up.info"
  value = {
    name   = local.api_validation.resource_record_name
    target = local.api_validation.resource_record_value
  }
}

output "web_acm_validation_cname" {
  description = "Expected DNS validation CNAME for www.gather-up.info"
  value = {
    name   = local.web_validation.resource_record_name
    target = local.web_validation.resource_record_value
  }
}
