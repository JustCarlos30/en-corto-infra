mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

mock_provider "aws" {
  alias = "us_east_1"
}

variables {
  domain_name    = "api.encorto.example"
  hosted_zone_id = "Z0123456789ABCDEFGHIJ"
}

run "only_https_reaches_the_api" {
  command = plan
  assert {
    condition     = aws_vpc_security_group_ingress_rule.alb.from_port == 80 && aws_vpc_security_group_ingress_rule.alb.cidr_ipv4 == null && aws_vpc_security_group_ingress_rule.alb.prefix_list_id != null
    error_message = "El ALB solo acepta a CloudFront (lista de prefijos), nunca a internet; CloudFront termina el HTTPS."
  }
  assert {
    condition     = alltrue([for rule in aws_lb_listener_rule.public : length([for c in rule.condition : c if length(c.http_header) > 0]) == 1])
    error_message = "Cada regla pública exige la cabecera secreta de CloudFront."
  }
  assert {
    condition     = aws_cloudfront_distribution.api.default_cache_behavior[0].viewer_protocol_policy == "https-only"
    error_message = "CloudFront solo atiende HTTPS."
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

run "custom_domain_on_cloudfront" {
  command = plan
  assert {
    condition     = aws_cloudfront_distribution.api.aliases == toset(["api.encorto.example"]) && length(aws_acm_certificate.api) == 1
    error_message = "Con dominio, CloudFront lo atiende con certificado propio."
  }
  assert {
    condition     = aws_cloudfront_distribution.api.viewer_certificate[0].ssl_support_method == "sni-only" && aws_cloudfront_distribution.api.viewer_certificate[0].minimum_protocol_version == "TLSv1.2_2021" && !aws_cloudfront_distribution.api.viewer_certificate[0].cloudfront_default_certificate
    error_message = "El certificado propio va por SNI y exige TLS 1.2 o más."
  }
  assert {
    condition     = toset(keys(aws_route53_record.api)) == toset(["A", "AAAA"])
    error_message = "El dominio apunta a CloudFront por IPv4 e IPv6."
  }
  assert {
    condition     = output.public_origin == "https://api.encorto.example" && output.dashboard.url == "https://api.encorto.example/app/"
    error_message = "El origen público y el dashboard usan el dominio propio."
  }
}

run "cloudfront_without_domain" {
  command = plan
  variables {
    domain_name    = null
    hosted_zone_id = null
  }
  assert {
    condition     = length(aws_acm_certificate.api) == 0 && length(aws_route53_record.api) == 0 && aws_cloudfront_distribution.api.viewer_certificate[0].cloudfront_default_certificate
    error_message = "Sin dominio no hay certificado propio ni registros: vale el de *.cloudfront.net."
  }
  assert {
    condition     = length(distinct([for rule in aws_lb_listener_rule.public : rule.priority])) == length(aws_lb_listener_rule.public) && keys(local.rule_priority) == keys(local.public_paths)
    error_message = "Cada regla del ALB necesita una prioridad fija y distinta."
  }
  assert {
    condition     = strcontains(aws_cloudfront_function.viewer_ip.code, "event.viewer.ip")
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
  assert {
    condition     = contains(local.secret_access.api, "api-app-otp-secret") && contains(local.secret_access.worker, "worker-app-otp-secret") && contains(local.secret_access.api, "api-app-rate-secret") && contains(local.secret_access.worker, "worker-expo-access-token") && !contains(local.secret_access.api, "worker-expo-access-token")
    error_message = "API v1: cada servicio lee su copia del secreto del código; la sal de topes es de la API y el token de Expo del worker."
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

run "api_v1_and_long_lived_events" {
  command = plan
  assert {
    condition     = contains(local.public_paths.v1, "/v1/*")
    error_message = "El balanceador reenvía /v1/* a la API (la app responde 404 con API_V1=off)."
  }
  assert {
    condition     = aws_lb.api.idle_timeout >= 60
    error_message = "El SSE de /v1/events manda un ping cada 25 s: el ALB no puede cortarlo antes de 60 s."
  }
  assert {
    condition     = output.trust_proxy_hops == 2 && output.dashboard != null
    error_message = "Con dominio, CloudFront sigue delante: 2 saltos y dashboard en /app/."
  }
}

run "dashboard_same_origin" {
  command = plan
  assert {
    condition     = output.trust_proxy_hops == 2
    error_message = "CloudFront y el ALB agregan cada uno una entrada a X-Forwarded-For: 2 saltos de confianza."
  }
  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.dashboard.block_public_acls,
      aws_s3_bucket_public_access_block.dashboard.block_public_policy,
      aws_s3_bucket_public_access_block.dashboard.ignore_public_acls,
      aws_s3_bucket_public_access_block.dashboard.restrict_public_buckets,
    ]) && aws_cloudfront_origin_access_control.dashboard.signing_behavior == "always"
    error_message = "El bucket del dashboard es privado y solo CloudFront lo lee, firmado con OAC."
  }
  assert {
    condition     = startswith(aws_s3_bucket.dashboard.bucket, "encorto-test-dashboard-")
    error_message = "El nombre del bucket coincide con el que permite el rol de GitHub dashboard."
  }
  assert {
    condition = anytrue([
      for b in aws_cloudfront_distribution.api.ordered_cache_behavior :
      b.path_pattern == "/v1/*" && b.target_origin_id == "alb" && !b.compress &&
      b.cache_policy_id == data.aws_cloudfront_cache_policy.disabled.id &&
      b.origin_request_policy_id == data.aws_cloudfront_origin_request_policy.all_viewer.id
    ])
    error_message = "/v1/* va al ALB sin caché ni compresión y con todas las cabeceras del visitante (Authorization, Last-Event-ID)."
  }
  assert {
    condition = anytrue([
      for o in aws_cloudfront_distribution.api.origin :
      o.origin_id == "alb" && o.custom_origin_config[0].origin_read_timeout == 60
    ])
    error_message = "CloudFront espera hasta 60 s entre paquetes: el ping del SSE es cada 25 s."
  }
  assert {
    condition = alltrue([
      for b in aws_cloudfront_distribution.api.ordered_cache_behavior :
      (length(b.function_association) == 1) == contains(["/app", "/app/*", "/v1/*"], b.path_pattern)
    ]) && length(aws_cloudfront_distribution.api.custom_error_response) == 0
    error_message = "El respaldo a index.html solo corre en /app; los 404 de la API no se tocan."
  }
  assert {
    condition = [
      for b in aws_cloudfront_distribution.api.ordered_cache_behavior : b.path_pattern
    ] == ["/v1/*", "/app/assets/*", "/app/*", "/app"]
    error_message = "Los assets con hash se evalúan antes que el resto de /app/*."
  }
  assert {
    condition     = strcontains(aws_cloudfront_function.dashboard_spa.code, "/app/index.html")
    error_message = "Los deep links del dashboard reciben /app/index.html."
  }
  assert {
    condition = alltrue([
      for p in aws_cloudfront_response_headers_policy.dashboard :
      strcontains(p.security_headers_config[0].content_security_policy[0].content_security_policy, "connect-src 'self'") &&
      strcontains(p.security_headers_config[0].content_security_policy[0].content_security_policy, "default-src 'none'")
    ])
    error_message = "El dashboard solo habla con su propio origen (la API)."
  }
  assert {
    condition     = aws_cloudfront_cache_policy.dashboard["assets"].default_ttl == 31536000 && aws_cloudfront_cache_policy.dashboard["html"].max_ttl <= 300
    error_message = "Assets con hash: un año; index.html: unos minutos como mucho."
  }
}
