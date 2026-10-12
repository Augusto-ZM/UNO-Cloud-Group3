output "zone_id" {
  value = data.aws_route53_zone.main.zone_id
}

output "domain_name" {
  value = var.domain_name
}

output "app_fqdn" {
  value = "${var.app_subdomain}.${var.domain_name}"
}

# Validated certificate ARN. Aleksey's ALB HTTPS listener uses this.
output "certificate_arn" {
  value = aws_acm_certificate_validation.main.certificate_arn
}
