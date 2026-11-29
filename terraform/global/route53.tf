# 50/50 weighted, both clouds serve traffic normally. if either health
# check fails, Route 53 stops returning that one automatically

resource "aws_route53_record" "api_aws" {
  count = var.enable_api_routing ? 1 : 0

  zone_id        = aws_route53_zone.main.zone_id
  name           = var.record_name
  type           = "CNAME"
  ttl            = 30
  records        = [var.aws_api_target]
  set_identifier = "aws"

  weighted_routing_policy {
    weight = 50
  }

  health_check_id = aws_route53_health_check.aws_endpoint[0].id
}

resource "aws_route53_record" "api_azure" {
  count = var.enable_api_routing ? 1 : 0

  zone_id        = aws_route53_zone.main.zone_id
  name           = var.record_name
  type           = "CNAME"
  ttl            = 30
  records        = [var.azure_function_domain]
  set_identifier = "azure"

  weighted_routing_policy {
    weight = 50
  }

  health_check_id = aws_route53_health_check.azure_endpoint[0].id
}
