locals {
  # Mismo endurecimiento que compose: sistema de archivos de solo lectura, sin
  # capacidades Linux y usuario sin privilegios de la imagen.
  containers = {
    api = {
      image   = var.images.api
      env     = local.api_env
      secrets = local.api_secrets
      ports   = [{ containerPort = 3000, protocol = "tcp" }]
    }
    worker = {
      image   = var.images.worker
      env     = local.worker_env
      secrets = local.worker_secrets
      ports   = []
    }
  }
}

resource "aws_ecs_task_definition" "runtime" {
  for_each                 = local.containers
  family                   = "${local.config.name}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.task_size.cpu
  memory                   = var.task_size.memory
  execution_role_arn       = local.config.execution_roles[each.key]
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }
  volume {
    name = "tmp"
  }
  container_definitions = jsonencode([{
    name                   = each.key
    image                  = each.value.image
    essential              = true
    readonlyRootFilesystem = true
    portMappings           = each.value.ports
    environment            = [for name, value in each.value.env : { name = name, value = value }]
    secrets = [for name, secret in each.value.secrets : {
      name      = name
      valueFrom = local.foundation.secret_arns[secret]
    }]
    mountPoints     = [{ sourceVolume = "tmp", containerPath = "/tmp", readOnly = false }]
    linuxParameters = { capabilities = { drop = ["ALL"] }, initProcessEnabled = true }
    stopTimeout     = 30
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = local.config.log_groups[each.key]
        awslogs-region        = local.config.region
        awslogs-stream-prefix = each.key
      }
    }
  }])
  lifecycle {
    precondition {
      condition     = startswith(each.value.image, "${local.foundation.image_repositories[each.key]}@")
      error_message = "La imagen debe pertenecer al repositorio ECR de su servicio en foundation."
    }
  }
}
