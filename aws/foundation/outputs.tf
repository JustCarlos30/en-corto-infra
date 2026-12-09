output "image_repositories" {
  value = { for name, repo in aws_ecr_repository.images : name => repo.repository_url }
}

output "secret_arns" {
  value = { for name, secret in aws_secretsmanager_secret.runtime : name => secret.arn }
}

output "public_origin" {
  value = local.use_domain ? "https://${var.domain_name}" : "https://${aws_cloudfront_distribution.api[0].domain_name}"
}

output "runtime_config" {
  value = {
    region          = var.region
    name            = var.name
    cluster_arn     = aws_ecs_cluster.runtime.arn
    subnets         = data.aws_subnets.default.ids
    security_groups = { api = aws_security_group.api.id, worker = aws_security_group.worker.id }
    target_group    = aws_lb_target_group.api.arn
    log_groups      = { for name, group in aws_cloudwatch_log_group.runtime : name => group.name }
    execution_roles = { for name, role in aws_iam_role.execution : name => role.arn }
  }
}
