# Internet-facing ALB. TLS ends here; the task speaks HTTP on var.container_port.

resource "aws_lb" "main" {
  #checkov:skip=CKV_AWS_91:Access logs need a second bucket; not part of this pass.
  #checkov:skip=CKV_AWS_150:Deletion protection off on purpose; this layer is destroyed after each session.
  #checkov:skip=CKV2_AWS_28:WAF is a later hardening task, not part of the first ALB.
  name                       = "vaultwarden-alb"
  load_balancer_type         = "application"
  internal                   = false
  subnets                    = [for s in aws_subnet.public : s.id]
  security_groups            = [aws_security_group.alb.id]
  drop_invalid_header_fields = true
  enable_deletion_protection = false
  desync_mitigation_mode     = "defensive"

  tags = { Name = "vaultwarden-alb" }
}

resource "aws_lb_target_group" "main" {
  #checkov:skip=CKV_AWS_378:Target protocol is HTTP because TLS terminates at the ALB. The HTTPS listener forwards to this group.
  name             = "vaultwarden-tg"
  port             = var.container_port
  protocol         = "HTTP"
  protocol_version = "HTTP1"
  target_type      = "ip"
  vpc_id           = aws_vpc.main.id

  health_check {
    path     = "/alive"
    matcher  = "200"
    protocol = "HTTP"
  }

  tags = { Name = "vaultwarden-tg" }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.main.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = local.persistent.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.main.arn
  }
}

resource "aws_lb_listener" "http" {
  #checkov:skip=CKV_AWS_378:Port 80 only redirects to HTTPS; no content is served over HTTP.
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

# zone_id here is the application's hosted zone. The alias zone_id is the
# ALB's canonical zone, not the Route 53 zone above.
resource "aws_route53_record" "app" {
  zone_id = local.persistent.zone_id
  name    = local.persistent.app_fqdn
  type    = "A"

  alias {
    name                   = aws_lb.main.dns_name
    zone_id                = aws_lb.main.zone_id
    evaluate_target_health = true
  }
}

output "alb_dns_name" {
  description = "Public DNS name of the application load balancer"
  value       = aws_lb.main.dns_name
}

output "app_url" {
  description = "URL users open in the browser"
  value       = "https://${local.persistent.app_fqdn}"
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  value = aws_ecs_service.main.name
}

output "efs_id" {
  description = "EFS file system that holds the Vaultwarden data directory"
  value       = aws_efs_file_system.main.id
}
