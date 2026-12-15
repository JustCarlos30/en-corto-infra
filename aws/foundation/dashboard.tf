# Dashboard de la operadora (repo en-corto-dashboard, Vite + React) servido en
# el MISMO origen que la API, bajo /app/*: así la cookie del panel (host-only)
# vale también en /v1 y no hace falta CORS. Vive en foundation porque las rutas
# de una distribución de CloudFront solo se declaran en el recurso que la crea;
# otro stack no puede agregarle /app/*, y una distribución aparte sería otro
# origen.
#
# El bucket guarda el build bajo el prefijo app/ (s3://<bucket>/app/index.html
# se sirve en /app/index.html). Nadie lo lee directo: solo esta distribución,
# firmada con OAC.
data "aws_caller_identity" "current" {}

locals {
  # Orden de evaluación en CloudFront: el primero que coincide gana.
  dashboard_behaviors = [
    { path = "/app/assets/*", kind = "assets", spa = false },
    { path = "/app/*", kind = "html", spa = true },
    { path = "/app", kind = "html", spa = true },
  ]
  # connect-src 'self' ES el origen de la API (mismo dominio): /v1 y el SSE de
  # /v1/events. Nada externo: fuentes e imágenes salen del mismo build.
  dashboard_csp = join("; ", [
    "default-src 'none'",
    "script-src 'self'",
    "style-src 'self'",
    "img-src 'self' data:",
    "font-src 'self'",
    "connect-src 'self'",
    "manifest-src 'self'",
    "base-uri 'none'",
    "form-action 'self'",
    "frame-ancestors 'none'",
    "object-src 'none'",
  ])
  # index.html y demás archivos sin hash se revalidan siempre (ETag de S3); los
  # de assets/ llevan hash en el nombre y no cambian nunca.
  dashboard_cache = {
    assets = { default_ttl = 31536000, max_ttl = 31536000, browser = "public, max-age=31536000, immutable" }
    html   = { default_ttl = 60, max_ttl = 300, browser = "no-cache" }
  }
}

resource "aws_s3_bucket" "dashboard" {
  # Mismo nombre que espera el rol de GitHub "dashboard" del bootstrap.
  bucket = "${var.name}-dashboard-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "dashboard" {
  bucket                  = aws_s3_bucket.dashboard.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "dashboard" {
  bucket = aws_s3_bucket.dashboard.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "dashboard" {
  bucket = aws_s3_bucket.dashboard.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

data "aws_iam_policy_document" "dashboard" {
  statement {
    sid       = "CloudFrontOnly"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.dashboard.arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.api.arn]
    }
  }
  statement {
    sid       = "TlsOnly"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.dashboard.arn, "${aws_s3_bucket.dashboard.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "dashboard" {
  bucket     = aws_s3_bucket.dashboard.id
  policy     = data.aws_iam_policy_document.dashboard.json
  depends_on = [aws_s3_bucket_public_access_block.dashboard]
}

resource "aws_cloudfront_origin_access_control" "dashboard" {
  name                              = "${var.name}-dashboard"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# Respaldo de SPA solo dentro de /app: las rutas del router (sin extensión)
# reciben /app/index.html. Va asociada únicamente a las rutas /app y /app/*;
# un 404 de la API (/v1/…, rutas inventadas) nunca pasa por aquí. No se usan
# custom_error_response porque valen para toda la distribución.
resource "aws_cloudfront_function" "dashboard_spa" {
  name    = "${var.name}-dashboard-spa"
  runtime = "cloudfront-js-2.0"
  comment = "Deep links del dashboard a /app/index.html"
  publish = true
  code    = <<-JS
    function handler(event) {
      var request = event.request;
      var uri = request.uri;
      if (uri === "/app") {
        return { statusCode: 301, statusDescription: "Moved Permanently", headers: { location: { value: "/app/" } } };
      }
      var last = uri.substring(uri.lastIndexOf("/") + 1);
      if (last.indexOf(".") === -1) {
        request.uri = "/app/index.html";
      }
      return request;
    }
  JS
}

# Sin cabeceras, cookies ni query en la llave: S3 no las usa y la cookie del
# panel no sale hacia el bucket.
resource "aws_cloudfront_cache_policy" "dashboard" {
  for_each    = local.dashboard_cache
  name        = "${var.name}-dashboard-${each.key}"
  min_ttl     = 0
  default_ttl = each.value.default_ttl
  max_ttl     = each.value.max_ttl
  parameters_in_cache_key_and_forwarded_to_origin {
    enable_accept_encoding_brotli = true
    enable_accept_encoding_gzip   = true
    cookies_config {
      cookie_behavior = "none"
    }
    headers_config {
      header_behavior = "none"
    }
    query_strings_config {
      query_string_behavior = "none"
    }
  }
}

resource "aws_cloudfront_response_headers_policy" "dashboard" {
  for_each = local.dashboard_cache
  name     = "${var.name}-dashboard-${each.key}"
  security_headers_config {
    content_security_policy {
      content_security_policy = local.dashboard_csp
      override                = true
    }
    strict_transport_security {
      access_control_max_age_sec = 31536000
      include_subdomains         = true
      override                   = true
    }
    content_type_options {
      override = true
    }
    frame_options {
      frame_option = "DENY"
      override     = true
    }
    referrer_policy {
      referrer_policy = "same-origin"
      override        = true
    }
  }
  # Caché del navegador fijada aquí, sin depender de cómo suba los archivos el CI.
  custom_headers_config {
    items {
      header   = "Cache-Control"
      value    = each.value.browser
      override = true
    }
  }
}

# Antes solo existían sin dominio (count); ahora siempre.
moved {
  from = aws_s3_bucket.dashboard[0]
  to   = aws_s3_bucket.dashboard
}

moved {
  from = aws_s3_bucket_public_access_block.dashboard[0]
  to   = aws_s3_bucket_public_access_block.dashboard
}

moved {
  from = aws_s3_bucket_ownership_controls.dashboard[0]
  to   = aws_s3_bucket_ownership_controls.dashboard
}

moved {
  from = aws_s3_bucket_server_side_encryption_configuration.dashboard[0]
  to   = aws_s3_bucket_server_side_encryption_configuration.dashboard
}

moved {
  from = aws_s3_bucket_policy.dashboard[0]
  to   = aws_s3_bucket_policy.dashboard
}

moved {
  from = aws_cloudfront_origin_access_control.dashboard[0]
  to   = aws_cloudfront_origin_access_control.dashboard
}

moved {
  from = aws_cloudfront_function.dashboard_spa[0]
  to   = aws_cloudfront_function.dashboard_spa
}
