output "image_repositories" {
  value = { for name, repo in aws_ecr_repository.images : name => repo.repository_url }
}

output "secret_arns" {
  value = { for name, secret in aws_secretsmanager_secret.runtime : name => secret.arn }
}

locals {
  public_origin = "https://${local.use_domain ? var.domain_name : aws_cloudfront_distribution.api.domain_name}"
}

output "public_origin" {
  value = local.public_origin
}

# Proxies que agregan una entrada a X-Forwarded-For antes de la API: CloudFront
# y el ALB, con o sin dominio. runtime lo usa como TRUST_PROXY_HOPS.
output "trust_proxy_hops" {
  value = 2
}

# Para el environment release-dashboard del repo en-corto-dashboard.
output "dashboard" {
  value = {
    bucket          = aws_s3_bucket.dashboard.id
    distribution_id = aws_cloudfront_distribution.api.id
    url             = "${local.public_origin}/app/"
  }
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
