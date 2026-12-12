mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

variables {
  domain_name    = "api.encorto.example"
  hosted_zone_id = "Z0123456789ABCDEFGHIJ"
}

run "only_https_reaches_the_api" {
  command = plan
  assert {
    condition     = aws_vpc_security_group_ingress_rule.alb.from_port == 443 && aws_vpc_security_group_ingress_rule.alb.to_port == 443
    error_message = "La única entrada pública es HTTPS (443)."
  }
  assert {
    condition     = aws_lb_listener.public.default_action[0].type == "fixed-response" && aws_lb_listener.public.default_action[0].fixed_response[0].status_code == "404"
    error_message = "Lo que no es una ruta pública recibe 404 sin llegar a la app."
  }
  assert {
    condition     = !contains(flatten(values(local.public_paths)), "/templates") && !contains(flatten(values(local.public_paths)), "/template-tests")
    error_message = "El laboratorio preview no se expone en la nube."
  }
  assert {
    condition     = alltrue([for path in ["/login/start", "/login/callback", "/vincular", "/vincular.js", "/portal.css"] : contains(flatten(values(local.public_paths)), path)]) && !contains(flatten(values(local.public_paths)), "/acceso") && !contains(flatten(values(local.public_paths)), "/auth/exchange")
    error_message = "Entrar con Google y Vincular Google se publican; el enlace mágico /acceso y su canje ya no (ADR 0020)."
  }
  assert {
    condition     = length([for path in flatten(values(local.public_paths)) : path if startswith(path, "/alta")]) == 0
    error_message = "El alta es solo por chat (ADR 0017): ninguna ruta /alta se publica."
  }
  assert {
    condition     = alltrue([for paths in values(local.public_paths) : length(paths) <= 5])
    error_message = "Una regla del ALB acepta a lo más cinco rutas."
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.api_from_alb.from_port == 3000 && aws_vpc_security_group_ingress_rule.api_from_alb.cidr_ipv4 == null
    error_message = "La API solo acepta tráfico desde el balanceador."
  }
  assert {
    condition     = aws_lb.api.drop_invalid_header_fields && aws_lb.api.desync_mitigation_mode == "strictest"
    error_message = "El balanceador descarta cabeceras inválidas y peticiones ambiguas."
  }
}

run "cloudfront_without_domain" {
  command = plan
  variables {
    domain_name    = null
    hosted_zone_id = null
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.alb.from_port == 80 && aws_vpc_security_group_ingress_rule.alb.cidr_ipv4 == null && aws_vpc_security_group_ingress_rule.alb.prefix_list_id != null
    error_message = "Sin dominio, el ALB solo acepta a CloudFront (lista de prefijos), nunca a internet."
  }
  assert {
    condition     = alltrue([for rule in aws_lb_listener_rule.public : length([for c in rule.condition : c if length(c.http_header) > 0]) == 1])
    error_message = "Cada regla pública exige la cabecera secreta de CloudFront."
  }
  assert {
    condition     = aws_cloudfront_distribution.api[0].default_cache_behavior[0].viewer_protocol_policy == "https-only" && length(aws_acm_certificate.api) == 0
    error_message = "CloudFront solo atiende HTTPS y no se crea certificado propio."
  }
  assert {
    condition     = strcontains(aws_cloudfront_function.viewer_ip[0].code, "event.viewer.ip")
    error_message = "CloudFront sobrescribe la IP del visitante."
  }
  assert {
    condition = alltrue([
      for rule in aws_wafv2_web_acl.api.rule : rule.statement[0].rate_based_statement[0].aggregate_key_type == "FORWARDED_IP"
      if endswith(rule.name, "-rate-limit")
    ])
    error_message = "Los límites por IP cuentan la IP real, no la de CloudFront."
  }
}

run "domain_requires_zone" {
  command = plan
  variables { hosted_zone_id = null }
  expect_failures = [var.hosted_zone_id]
}

run "minimal_egress" {
  command = plan
  assert {
    condition     = toset([for rule in aws_vpc_security_group_egress_rule.runtime : rule.from_port]) == toset([443, 27017]) && alltrue([for rule in aws_vpc_security_group_egress_rule.runtime : rule.ip_protocol == "tcp"])
    error_message = "API y worker solo salen por TCP 443 y 27017."
  }
}

run "waf_in_front" {
  command = plan
  assert {
    condition     = length(aws_wafv2_web_acl.api.rule) == 7
    error_message = "El WAF aplica reputación de IP, entradas maliciosas, reglas comunes, límites de acceso y webhooks, y forma de webhooks."
  }
}

run "webhooks_need_signature_headers" {
  command = plan
  assert {
    condition = alltrue([
      for rule in aws_wafv2_web_acl.api.rule : length(rule.action[0].block) == 1
      if contains(["kapso-webhook-shape", "pey-webhook-shape", "webhook-rate-limit", "access-rate-limit"], rule.name)
    ])
    error_message = "Webhooks sin forma válida o en inundación se bloquean en el borde."
  }
}

run "secrets_split_by_service" {
  command = plan
  assert {
    condition     = length(setintersection(toset(local.secret_access.api), toset(local.secret_access.worker))) == 0
    error_message = "API y worker no comparten secretos."
  }
  assert {
    condition     = !contains(local.secret_access.api, "kapso-api-key") && !contains(local.secret_access.api, "pey-api-key")
    error_message = "La API no puede enviar mensajes ni crear cobros."
  }
  assert {
    condition     = !contains(local.secret_access.api, "worker-oauth-token-key") && contains(local.secret_access.worker, "worker-oauth-token-key")
    error_message = "Solo el worker lee la llave que descifra refresh tokens OAuth."
  }
}

run "immutable_images" {
  command = plan
  assert {
    condition     = alltrue([for repo in aws_ecr_repository.images : repo.image_tag_mutability == "IMMUTABLE"])
    error_message = "Las etiquetas de imagen no se reescriben."
  }
}

run "reject_invalid_domain" {
  command = plan
  variables { domain_name = "https://api.encorto.example" }
  expect_failures = [var.domain_name]
}
