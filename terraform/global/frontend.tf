# Enable only after CloudFront has the validated www custom hostname.
# Both DNS providers route www to CloudFront; frontend is not multi-cloud failover.

resource "aws_route53_health_check" "aws_frontend" {
  count = var.enable_web_routing ? 1 : 0

  fqdn              = var.aws_frontend_domain
  port              = 443
  type              = "HTTPS"
  resource_path     = "/"
  failure_threshold = 3
  request_interval  = 30

  tags = {
    Name = "aws-cloudfront-frontend-health"
  }
}

resource "aws_route53_record" "www_aws" {
  count = var.enable_web_routing ? 1 : 0

  zone_id        = aws_route53_zone.main.zone_id
  name           = "www"
  type           = "CNAME"
  ttl            = 30
  records        = [var.aws_frontend_domain]
  set_identifier = "aws"

  weighted_routing_policy {
    weight = 50
  }

  health_check_id = aws_route53_health_check.aws_frontend[0].id
}

resource "azurerm_dns_cname_record" "www" {
  count = var.enable_web_routing ? 1 : 0

  name                = "www"
  zone_name           = azurerm_dns_zone.main.name
  resource_group_name = azurerm_dns_zone.main.resource_group_name
  ttl                 = 30
  record              = var.aws_frontend_domain
}
