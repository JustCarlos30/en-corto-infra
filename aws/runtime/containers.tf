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
  # Itera por nombre: el mapa lleva valores sensibles y for_each no los admite.
  for_each                 = toset(keys(local.containers))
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
    image                  = local.containers[each.key].image
    essential              = true
    readonlyRootFilesystem = true
    portMappings           = local.containers[each.key].ports
    environment            = [for name, value in local.containers[each.key].env : { name = name, value = value }]
    secrets = [for name, secret in local.containers[each.key].secrets : {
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
      condition     = startswith(local.containers[each.key].image, "${local.foundation.image_repositories[each.key]}@")
      error_message = "La imagen debe pertenecer al repositorio ECR de su servicio en foundation."
    }
  }
}
