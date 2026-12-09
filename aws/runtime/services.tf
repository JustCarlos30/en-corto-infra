resource "aws_ecs_service" "api" {
  name                              = "${local.config.name}-api"
  cluster                           = local.config.cluster_arn
  task_definition                   = aws_ecs_task_definition.runtime["api"].arn
  desired_count                     = var.api_instances
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 60
  # Cambiar secrets_revision relanza las tareas para leer el valor nuevo.
  force_new_deployment = true
  triggers             = { secrets = tostring(var.secrets_revision) }
  network_configuration {
    subnets          = local.config.subnets
    security_groups  = [local.config.security_groups.api]
    assign_public_ip = true
  }
  load_balancer {
    target_group_arn = local.config.target_group
    container_name   = "api"
    container_port   = 3000
  }
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
}

# El worker sondea Mongo en bucle: una sola tarea, sin entrada. Durante un
# despliegue se detiene la anterior antes de arrancar la nueva.
resource "aws_ecs_service" "worker" {
  name                               = "${local.config.name}-worker"
  cluster                            = local.config.cluster_arn
  task_definition                    = aws_ecs_task_definition.runtime["worker"].arn
  desired_count                      = var.worker_instances
  launch_type                        = "FARGATE"
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100
  force_new_deployment               = true
  triggers                           = { secrets = tostring(var.secrets_revision) }
  network_configuration {
    subnets          = local.config.subnets
    security_groups  = [local.config.security_groups.worker]
    assign_public_ip = true
  }
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
}
