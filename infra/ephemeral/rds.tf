# RDS for PostgreSQL in the isolated subnets.
# Teardown flow: destroy writes a final snapshot. Next session, set
# restore_snapshot_id to that snapshot to bring the vault data back.

resource "aws_db_subnet_group" "main" {
  name        = "${local.name}-db"
  description = "Isolated subnets for Vaultwarden database"
  subnet_ids  = [for s in aws_subnet.isolated : s.id]
}

resource "aws_db_parameter_group" "main" {
  name_prefix = "${local.name}-postgres${var.db_engine_version}-" # prefix lets create_before_destroy work
  family      = "postgres${var.db_engine_version}"
  description = "Vaultwarden: TLS required, connection logging"

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }

  parameter {
    name  = "log_connections"
    value = "1"
  }

  parameter {
    name  = "log_disconnections"
    value = "1"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Alphanumeric only, so it is safe inside the DATABASE_URL connection string.
resource "random_password" "db" {
  length  = 32
  special = false
}

# New suffix each create/destroy cycle, so final snapshot names never collide.
resource "random_id" "final_snapshot" {
  byte_length = 4
}

# Pre-create the log group so retention is 30 days, not "never expire".
resource "aws_cloudwatch_log_group" "rds" {
  #checkov:skip=CKV_AWS_158:Customer-managed KMS key added in the Nov 5 hardening tier.
  #checkov:skip=CKV_AWS_338:30-day retention keeps cost low for a class project.
  name             = "/aws/rds/instance/${local.name}-db/postgresql"
  retention_in_days = 30
}

resource "aws_db_instance" "main" {
  #checkov:skip=CKV_AWS_293:Deletion protection off on purpose; the layer is destroyed after each session and a final snapshot preserves data.
  #checkov:skip=CKV_AWS_157:Single-AZ for cost. Multi-AZ is the documented production recommendation.
  #checkov:skip=CKV_AWS_353:Performance Insights not needed for a 3-user demo.
  #checkov:skip=CKV_AWS_118:Enhanced monitoring adds cost; standard CloudWatch metrics are enough.
  #checkov:skip=CKV_AWS_161:Vaultwarden connects with a password from Secrets Manager; it does not support IAM database auth.
  identifier     = "${local.name}-db"
  engine         = "postgres"
  engine_version = var.db_engine_version
  instance_class = var.db_instance_class

  allocated_storage = var.db_allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true # AWS managed key now; customer-managed KMS key in the Nov 5 hardening tier.

  db_name  = "vaultwarden"
  username = "vaultwarden"
  # On a snapshot restore, the provider resets the master password to this value,
  # so it stays in sync with the DATABASE_URL secret.
  password = random_password.db.result

  db_subnet_group_name   = aws_db_subnet_group.main.name
  parameter_group_name   = aws_db_parameter_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false
  multi_az               = false # Cost. Production recommendation: true.

  enabled_cloudwatch_logs_exports = ["postgresql"]

  backup_retention_period    = 7
  backup_window              = "07:00-08:00"         # UTC = 2-3 AM Central
  maintenance_window         = "sun:08:00-sun:09:00" # UTC
  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true

  snapshot_identifier       = var.restore_snapshot_id
  skip_final_snapshot       = false
  final_snapshot_identifier = "${local.name}-final-${random_id.final_snapshot.hex}"
  delete_automated_backups  = true
  deletion_protection       = false # Must be false for session teardown.
  apply_immediately         = true

  tags       = { Name = "${local.name}-db" }
  depends_on = [aws_cloudwatch_log_group.rds]
}
