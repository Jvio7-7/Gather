output "bucket_name" {
  description = "S3 bucket containing the AWS frontend"
  value       = aws_s3_bucket.frontend.id
}

output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID for cache invalidation"
  value       = aws_cloudfront_distribution.frontend.id
}

output "site_url" {
  description = "Direct CloudFront URL for the AWS frontend"
  value       = "https://${aws_cloudfront_distribution.frontend.domain_name}"
}
