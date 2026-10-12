# Secrets the Vaultwarden container reads at startup. The ECS task definition
# references these ARNs in its "secrets" block, so values never appear in
# code, Git, or plain-text environment variables.
#
# recovery_window_in_days = 0 deletes the secret immediately on destroy.
# Without it, the next apply fails because the name is still reserved for 7-30 days.

resource "aws_secretsmanager_secret" "database_url" {
  #checkov:skip=CKV_AWS_149:Customer-managed KMS key added in the Nov 5 hardening tier.
  #checkov:skip=CKV2_AWS_57:Password is regenerated every session; managed rotation needs a custom Lambda (planned for Nov 12).
  name                   = "${local.name}/database-url"
  description             = "Vaultwarden DATABASE_URL (PostgreSQL, TLS required)"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "database_url" {
  secret_id = aws_secretsmanager_secret.database_url.id
  secret_string = format(
    "postgresql://%s:%s@%s:%d/%s?sslmode=require",
    aws_db_instance.main.username,
    random_password.db.result,
    aws_db_instance.main.address,
    aws_db_instance.main.port,
    aws_db_instance.main.db_name,
  )
}

resource "random_password" "admin_token" {
  length  = 48
  special = false
}

# Plain token for now. Later improvement: store an Argon2 hash here
# (generated with `vaultwarden hash`) and keep the plain token in the team's own vault.
resource "aws_secretsmanager_secret" "admin_token" {
  #checkov:skip=CKV_AWS_149:Customer-managed KMS key added in the Nov 5 hardening tier.
  #checkov:skip=CKV2_AWS_57:Token is regenerated every session; manual rotation test planned for Nov 12.
  name                   = "${local.name}/admin-token"
  description             = "Vaultwarden ADMIN_TOKEN for the /admin panel"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "admin_token" {
  secret_id     = aws_secretsmanager_secret.admin_token.id
  secret_string = random_password.admin_token.result
}
