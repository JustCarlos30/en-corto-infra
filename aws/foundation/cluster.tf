resource "aws_ecs_cluster" "runtime" {
  name = var.name
}

# Logs de contenedores para depurar; sin métricas ni alarmas.
resource "aws_cloudwatch_log_group" "runtime" {
  for_each          = toset(["api", "worker"])
  name              = "/ecs/${var.name}/${each.value}"
  retention_in_days = var.log_retention_days
}
