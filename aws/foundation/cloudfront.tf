# CloudFront da la URL HTTPS de la API (el dominio propio o, sin él,
# *.cloudfront.net; ver dns.tf) y reenvía al ALB con la cabecera secreta. No
# cachea nada de la API: todo va a la app tal cual. En el mismo origen sirve el
# dashboard (/app/*, ver dashboard.tf) para que la cookie del panel valga
# también en /v1.
#
# Camino de una petición a la API: visitante → CloudFront → (WAF, que filtra
# pero no es un proxy) → ALB → tarea. Cada proxy agrega a X-Forwarded-For la IP
# de quien le habló: CloudFront la del visitante y el ALB la de CloudFront. Por
# eso la API confía en 2 saltos (output trust_proxy_hops), con o sin dominio.
locals {
  # Cabecera con la IP real del visitante, escrita por CloudFront (no se puede
  # falsificar): el WAF la usa para los límites por IP.
  viewer_ip_header = "x-viewer-ip"
}

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "all_viewer" {
  name = "Managed-AllViewerExceptHostHeader"
}

data "aws_cloudfront_response_headers_policy" "security" {
  name = "Managed-SecurityHeadersPolicy"
}

resource "aws_cloudfront_function" "viewer_ip" {
  name    = "${var.name}-viewer-ip"
  runtime = "cloudfront-js-2.0"
  comment = "Sobrescribe la IP del visitante; el cliente no puede fijarla"
  publish = true
  code    = <<-JS
    function handler(event) {
      event.request.headers["${local.viewer_ip_header}"] = { value: event.viewer.ip };
      return event.request;
    }
  JS
}

resource "aws_cloudfront_distribution" "api" {
  enabled         = true
  aliases         = local.use_domain ? [var.domain_name] : null
  comment         = "${var.name} API"
  is_ipv6_enabled = true
  price_class     = "PriceClass_100"

  origin {
    origin_id   = "alb"
    domain_name = aws_lb.api.dns_name
    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "http-only"
      origin_ssl_protocols   = ["TLSv1.2"]
      # SSE de /v1/events: el servidor manda «: ping» cada 25 s. read_timeout es
      # el silencio máximo entre paquetes del origen (60 s es el tope sin pedir
      # cuota), así que la conexión no se corta antes del corte propio de 10 min.
      origin_read_timeout = 60
      # Menor que el idle_timeout del ALB (75 s): CloudFront suelta primero las
      # conexiones reutilizadas y nunca escribe en una que el ALB ya cerró (502).
      origin_keepalive_timeout = 30
    }
    custom_header {
      name  = "x-origin-verify"
      value = random_password.origin_verify.result
    }
  }

  origin {
    origin_id                = "dashboard"
    domain_name              = aws_s3_bucket.dashboard.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.dashboard.id
  }

  # API v1 explícita: sin caché, sin compresión (no debe retener ni reagrupar el
  # flujo text/event-stream) y con todas las cabeceras del visitante, incluidas
  # Authorization, Cookie y Last-Event-ID. X-Forwarded-For lo agrega CloudFront
  # siempre (no se puede quitar ni falsificar la entrada que añade).
  ordered_cache_behavior {
    path_pattern               = "/v1/*"
    target_origin_id           = "alb"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = false
    cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_viewer.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.viewer_ip.arn
    }
  }

  # Dashboard: assets con hash (caché larga), luego el resto de /app/* con
  # index.html de respaldo para los deep links, y /app → /app/.
  dynamic "ordered_cache_behavior" {
    for_each = local.dashboard_behaviors
    content {
      path_pattern               = ordered_cache_behavior.value.path
      target_origin_id           = "dashboard"
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = aws_cloudfront_cache_policy.dashboard[ordered_cache_behavior.value.kind].id
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dashboard[ordered_cache_behavior.value.kind].id
      dynamic "function_association" {
        for_each = ordered_cache_behavior.value.spa ? [1] : []
        content {
          event_type   = "viewer-request"
          function_arn = aws_cloudfront_function.dashboard_spa.arn
        }
      }
    }
  }

  default_cache_behavior {
    target_origin_id           = "alb"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_viewer.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.viewer_ip.arn
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # Con dominio, certificado propio por SNI y TLS 1.2 como mínimo.
  viewer_certificate {
    cloudfront_default_certificate = !local.use_domain
    acm_certificate_arn            = local.use_domain ? aws_acm_certificate_validation.api[0].certificate_arn : null
    ssl_support_method             = local.use_domain ? "sni-only" : null
    minimum_protocol_version       = local.use_domain ? "TLSv1.2_2021" : null
  }

  # El rol de CI del dashboard (bootstrap) solo invalida distribuciones con
  # esta etiqueta.
  tags = { Dashboard = var.name }
}

# Antes solo existían sin dominio (count); ahora siempre.
moved {
  from = aws_cloudfront_function.viewer_ip[0]
  to   = aws_cloudfront_function.viewer_ip
}

moved {
  from = aws_cloudfront_distribution.api[0]
  to   = aws_cloudfront_distribution.api
}
