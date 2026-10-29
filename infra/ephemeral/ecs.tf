# Vaultwarden on Fargate. Tasks run in the private subnets and pull the
# image through the NAT gateway. The log group is created here because the
# permissions boundary does not allow logs:CreateLogGroup.

variable "vaultwarden_image" {
  description = "Vaultwarden container image, pinned to a release tag. Override to upgrade; do not use latest."
  type        = string
  default     = "vaultwarden/server:1.37.4"
}

resource "aws_cloudwatch_log_group" "ecs" {
  #checkov:skip=CKV_AWS_158:Customer-managed KMS key added in the Nov 5 hardening tier.
  #checkov:skip=CKV_AWS_338:30-day retention keeps cost low for a class project.
  name              = "/ecs/vaultwarden"
  retention_in_days = 30
}

resource "aws_ecs_cluster" "main" {
  #checkov:skip=CKV_AWS_65:Container Insights disabled to keep the hourly cost down for a class project.
  name = "vaultwarden"

  setting {
    name  = "containerInsights"
    value = "disabled"
  }

  tags = { Name = "vaultwarden" }
}

resource "aws_ecs_task_definition" "main" {
  #checkov:skip=CKV_AWS_336:Read-only root filesystem left off so the Vaultwarden process can start on Fargate; data writes go to the EFS mount at /data.
  family                   = "vaultwarden"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([
    {
      name      = "vaultwarden"
      image     = var.vaultwarden_image
      essential = true
      user      = "1000:1000"
      portMappings = [
        {
          containerPort = var.container_port
          hostPort      = var.container_port
          protocol      = "tcp"
        }
      ]
      environment = [
        { name = "ROCKET_PORT", value = tostring(var.container_port) },
        { name = "SIGNUPS_ALLOWED", value = "false" },
        { name = "DOMAIN", value = "https://${local.persistent.app_fqdn}" },
        { name = "DATA_FOLDER", value = "/data" },
        { name = "WEBSOCKET_ENABLED", value = "true" },
      ]
      secrets = [
        {
          name      = "DATABASE_URL"
          valueFrom = aws_secretsmanager_secret.database_url.arn
        },
        {
          name      = "ADMIN_TOKEN"
          valueFrom = aws_secretsmanager_secret.admin_token.arn
        }
      ]
      mountPoints = [
        {
          sourceVolume  = "data"
          containerPath = "/data"
          readOnly      = false
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
          "awslogs-region"        = var.region
          "awslogs-stream-prefix" = "vaultwarden"
        }
      }
    }
  ])

  volume {
    name = "data"

    efs_volume_configuration {
      file_system_id     = aws_efs_file_system.main.id
      transit_encryption = "ENABLED"

      authorization_config {
        access_point_id = aws_efs_access_point.main.id
        iam             = "ENABLED"
      }
    }
  }

  tags = { Name = "vaultwarden" }
}

resource "aws_ecs_service" "main" {
  name             = "vaultwarden"
  cluster          = aws_ecs_cluster.main.id
  task_definition  = aws_ecs_task_definition.main.arn
  desired_count    = 1
  launch_type      = "FARGATE"
  platform_version = "LATEST"

  network_configuration {
    subnets          = [for s in aws_subnet.private : s.id]
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.main.arn
    container_name   = "vaultwarden"
    container_port   = var.container_port
  }

  health_check_grace_period_seconds = 120

  # The secret versions are not referenced by ARN, so depend on them
  # explicitly. Otherwise the first task can start before DATABASE_URL exists.
  depends_on = [
    aws_lb_listener.https,
    aws_efs_mount_target.main,
    aws_iam_role_policy.task_efs,
    aws_secretsmanager_secret_version.database_url,
    aws_secretsmanager_secret_version.admin_token,
  ]

  tags = { Name = "vaultwarden" }
}
