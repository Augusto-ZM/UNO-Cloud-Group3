# Security group chain (least privilege, SG-to-SG references, no CIDR trust inside the VPC):
#
#   Internet --443/80--> ALB --container_port--> ECS task --5432--> RDS
#                                                         \--2049--> EFS
#
# Terraform removes the default allow-all egress rule from each group,
# so only the egress rules below exist.

resource "aws_security_group" "alb" {
  #checkov:skip=CKV2_AWS_5:Attached by the ALB in Aleksey's alb.tf.
  name       = "${local.name}-alb"
  description = "Public load balancer"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.name}-alb" }
}

resource "aws_security_group" "ecs" {
  #checkov:skip=CKV2_AWS_5:Attached by the ECS service in Aleksey's ecs.tf.
  name       = "${local.name}-ecs-task"
  description = "Vaultwarden Fargate task"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.name}-ecs-task" }
}

resource "aws_security_group" "rds" {
  name        = "${local.name}-rds"
  description = "PostgreSQL, reachable from the ECS task only"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.name}-rds" }
}

resource "aws_security_group" "efs" {
  #checkov:skip=CKV2_AWS_5:Attached by EFS mount targets in Aleksey's efs.tf.
  name       = "${local.name}-efs"
  description = "EFS mount targets, reachable from the ECS task only"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.name}-efs" }
}

# --- ALB ---

resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from internet"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  #checkov:skip=CKV_AWS_260:Port 80 only serves a permanent redirect to HTTPS; no content is served over HTTP.
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from internet, redirected to HTTPS by the listener"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_ecs" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Forward to Vaultwarden"
  referenced_security_group_id = aws_security_group.ecs.id
  ip_protocol                  = "tcp"
  from_port                    = var.container_port
  to_port                      = var.container_port
}

# --- ECS task ---

resource "aws_vpc_security_group_ingress_rule" "ecs_from_alb" {
  security_group_id            = aws_security_group.ecs.id
  description                  = "Traffic from ALB only"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = var.container_port
  to_port                      = var.container_port
}

resource "aws_vpc_security_group_egress_rule" "ecs_https" {
  security_group_id = aws_security_group.ecs.id
  description       = "HTTPS out via NAT: image pull, Secrets Manager, CloudWatch Logs, icon fetch"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "ecs_to_rds" {
  security_group_id            = aws_security_group.ecs.id
  description                  = "PostgreSQL"
  referenced_security_group_id = aws_security_group.rds.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_egress_rule" "ecs_to_efs" {
  security_group_id            = aws_security_group.ecs.id
  description                  = "NFS"
  referenced_security_group_id = aws_security_group.efs.id
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
}

# --- RDS (no egress rules) ---

resource "aws_vpc_security_group_ingress_rule" "rds_from_ecs" {
  security_group_id            = aws_security_group.rds.id
  description                  = "PostgreSQL from ECS task only"
  referenced_security_group_id = aws_security_group.ecs.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# --- EFS (no egress rules) ---

resource "aws_vpc_security_group_ingress_rule" "efs_from_ecs" {
  security_group_id            = aws_security_group.efs.id
  description                  = "NFS from ECS task only"
  referenced_security_group_id = aws_security_group.ecs.id
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
}
