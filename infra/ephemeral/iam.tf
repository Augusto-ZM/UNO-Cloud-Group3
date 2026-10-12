# IAM for the Vaultwarden ECS task.
#
# Two roles, separated by purpose:
#   execution role -> used by the ECS agent: pull image, write logs, read secrets at launch
#   task role      -> used by the app itself: mount EFS (Aleksey attaches the EFS policy)
#
# Both roles carry a permissions boundary. Even if someone later attaches
# AdministratorAccess to a vaultwarden-* role, the boundary caps it at the
# actions listed below. This blocks privilege escalation through role edits.

locals {
  secret_arn_prefix = "arn:${local.partition}:secretsmanager:${var.region}:${local.account_id}:secret:${local.name}/*"
  log_group_arn     = "arn:${local.partition}:logs:${var.region}:${local.account_id}:log-group:/ecs/${local.name}*"
  efs_arn_prefix    = "arn:${local.partition}:elasticfilesystem:${var.region}:${local.account_id}:file-system/*"
}

# --- Permissions boundary ---

data "aws_iam_policy_document" "boundary" {
  #checkov:skip=CKV_AWS_356:ecr:GetAuthorizationToken only supports "*"; kms:Decrypt on "*" is limited by the kms:ViaService condition.
  statement {
    sid = "PullContainerImages"
    actions = [
      "ecr:GetAuthorizationToken",
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "WriteProjectLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [local.log_group_arn, "${local.log_group_arn}:*"]
  }

  statement {
    sid       = "ReadProjectSecrets"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [local.secret_arn_prefix]
  }

  statement {
    sid       = "UseEFS"
    actions   = ["elasticfilesystem:ClientMount", "elasticfilesystem:ClientWrite"]
    resources = [local.efs_arn_prefix]
  }

  # For customer-managed KMS keys (Nov 5). Only through these services.
  statement {
    sid       = "DecryptViaProjectServices"
    actions   = ["kms:Decrypt"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values = [
        "secretsmanager.${var.region}.amazonaws.com",
        "elasticfilesystem.${var.region}.amazonaws.com",
      ]
    }
  }
}

resource "aws_iam_policy" "boundary" {
  name        = "${local.name}-permissions-boundary"
  description = "Maximum permissions for any ${local.name}-* role"
  policy      = data.aws_iam_policy_document.boundary.json
}

# --- Trust policy: only ECS tasks in THIS account can assume (confused-deputy protection) ---

data "aws_iam_policy_document" "ecs_tasks_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${local.partition}:ecs:${var.region}:${local.account_id}:*"]
    }
  }
}

# --- Execution role ---

resource "aws_iam_role" "execution" {
  name                 = "${local.name}-ecs-execution"
  description          = "ECS agent: pull image, write logs, read Vaultwarden secrets"
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_assume.json
  permissions_boundary = aws_iam_policy.boundary.arn
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "execution_managed" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

data "aws_iam_policy_document" "execution_secrets" {
  statement {
    sid     = "ReadVaultwardenSecrets"
    actions = ["secretsmanager:GetSecretValue"]
    resources = [
      aws_secretsmanager_secret.database_url.arn,
      aws_secretsmanager_secret.admin_token.arn,
    ]
  }
}

resource "aws_iam_role_policy" "execution_secrets" {
  name   = "read-vaultwarden-secrets"
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution_secrets.json
}

# --- Task role ---
# Starts with no permissions. Aleksey adds an aws_iam_role_policy for
# elasticfilesystem:ClientMount/ClientWrite scoped to his EFS file system ARN.

resource "aws_iam_role" "task" {
  name                 = "${local.name}-ecs-task"
  description          = "Vaultwarden application role"
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_assume.json
  permissions_boundary = aws_iam_policy.boundary.arn
  max_session_duration = 3600
}
