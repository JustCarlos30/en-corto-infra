# Sin dominio propio, CloudFront da la URL HTTPS (*.cloudfront.net) y reenvía
# al ALB con la cabecera secreta. No cachea nada: todo va a la app tal cual.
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
  count   = local.use_domain ? 0 : 1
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
  count           = local.use_domain ? 0 : 1
  enabled         = true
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
      origin_read_timeout    = 30
    }
    custom_header {
      name  = "x-origin-verify"
      value = random_password.origin_verify.result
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
      function_arn = aws_cloudfront_function.viewer_ip[0].arn
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}
