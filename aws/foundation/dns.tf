# Dominio propio de la API. CloudFront sigue delante con o sin dominio (WAF,
# IP real del visitante, dashboard en /app/*): el dominio solo agrega un
# certificado ACM y los alias en Route 53. CloudFront solo acepta certificados
# de us-east-1; el ALB no cambia.
locals {
  use_domain = var.domain_name != null
}

resource "aws_acm_certificate" "api" {
  count             = local.use_domain ? 1 : 0
  provider          = aws.us_east_1
  domain_name       = var.domain_name
  validation_method = "DNS"
  lifecycle {
    create_before_destroy = true
  }
}

# Un solo dominio: un solo registro de validación.
resource "aws_route53_record" "validation" {
  count           = local.use_domain ? 1 : 0
  zone_id         = var.hosted_zone_id
  name            = one(aws_acm_certificate.api[0].domain_validation_options).resource_record_name
  type            = one(aws_acm_certificate.api[0].domain_validation_options).resource_record_type
  records         = [one(aws_acm_certificate.api[0].domain_validation_options).resource_record_value]
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "api" {
  count                   = local.use_domain ? 1 : 0
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.api[0].arn
  validation_record_fqdns = [aws_route53_record.validation[0].fqdn]
}

# IPv4 e IPv6: la distribución tiene IPv6 activo.
resource "aws_route53_record" "api" {
  for_each = local.use_domain ? toset(["A", "AAAA"]) : toset([])
  zone_id  = var.hosted_zone_id
  name     = var.domain_name
  type     = each.key
  alias {
    name                   = aws_cloudfront_distribution.api.domain_name
    zone_id                = aws_cloudfront_distribution.api.hosted_zone_id
    evaluate_target_health = false
  }
}
