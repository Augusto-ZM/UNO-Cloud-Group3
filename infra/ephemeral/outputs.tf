# Everything Aleksey needs for ECS, EFS, and the ALB.

output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "ALB"
  value       = [for s in aws_subnet.public : s.id]
}

output "private_subnet_ids" {
  description = "ECS tasks and EFS mount targets"
  value       = [for s in aws_subnet.private : s.id]
}

output "isolated_subnet_ids" {
  description = "RDS"
  value       = [for s in aws_subnet.isolated : s.id]
}

output "security_group_ids" {
  value = {
    alb = aws_security_group.alb.id
    ecs = aws_security_group.ecs.id
    rds = aws_security_group.rds.id
    efs = aws_security_group.efs.id
  }
}

output "container_port" {
  value = var.container_port
}

output "db_endpoint" {
  value = aws_db_instance.main.address
}

output "db_final_snapshot_id" {
  description = "Snapshot written on destroy. Use as restore_snapshot_id next session."
  value       = aws_db_instance.main.final_snapshot_identifier
}

output "secret_arns" {
  description = "Reference in the ECS task definition secrets block"
  value = {
    database_url = aws_secretsmanager_secret.database_url.arn
    admin_token  = aws_secretsmanager_secret.admin_token.arn
  }
}

output "iam_role_arns" {
  value = {
    execution = aws_iam_role.execution.arn
    task      = aws_iam_role.task.arn
  }
}

output "certificate_arn" {
  value = local.persistent.certificate_arn
}

output "zone_id" {
  value = local.persistent.zone_id
}

output "app_fqdn" {
  value = local.persistent.app_fqdn
}
