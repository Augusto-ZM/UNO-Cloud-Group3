# EFS for the Vaultwarden data directory (RSA key, attachments, icon cache).
# This file system is part of the ephemeral layer: destroy deletes it.
# Database rows come back from the RDS final snapshot; files on this volume do not.

resource "aws_efs_file_system" "main" {
  #checkov:skip=CKV_AWS_184:Customer-managed KMS key added in the Nov 5 hardening tier.
  encrypted = true
  tags      = { Name = "vaultwarden-efs" }
}

resource "aws_efs_mount_target" "main" {
  for_each = aws_subnet.private

  file_system_id  = aws_efs_file_system.main.id
  subnet_id       = each.value.id
  security_groups = [aws_security_group.efs.id]
}

# The container runs as uid 1000. The access point forces that identity and
# creates /vaultwarden on first mount, which the task then sees as /data.
resource "aws_efs_access_point" "main" {
  file_system_id = aws_efs_file_system.main.id

  posix_user {
    uid = 1000
    gid = 1000
  }

  root_directory {
    path = "/vaultwarden"
    creation_info {
      owner_uid   = 1000
      owner_gid   = 1000
      permissions = "0750"
    }
  }

  tags = { Name = "vaultwarden-efs-ap" }
}

# The task role starts with no identity policy. The permissions boundary
# already allows ClientMount and ClientWrite on file-system/*, so this
# inline policy can be scoped to this one file system.
data "aws_iam_policy_document" "task_efs" {
  statement {
    sid = "MountAndWriteEFS"
    actions = [
      "elasticfilesystem:ClientMount",
      "elasticfilesystem:ClientWrite",
    ]
    resources = [aws_efs_file_system.main.arn]

    condition {
      test     = "StringEquals"
      variable = "elasticfilesystem:AccessPointArn"
      values   = [aws_efs_access_point.main.arn]
    }
  }
}

resource "aws_iam_role_policy" "task_efs" {
  name   = "efs-client-access"
  role   = aws_iam_role.task.id
  policy = data.aws_iam_policy_document.task_efs.json
}
