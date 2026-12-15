mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_resource "aws_cloudfront_distribution" {
    defaults = { arn = "arn:aws:cloudfront::123456789012:distribution/EXAMPLE" }
  }
}

mock_provider "aws" {
  alias = "us_east_1"
}

run "bucket_is_private" {
  command = plan
  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.site.block_public_acls,
      aws_s3_bucket_public_access_block.site.block_public_policy,
      aws_s3_bucket_public_access_block.site.ignore_public_acls,
      aws_s3_bucket_public_access_block.site.restrict_public_buckets,
    ])
    error_message = "El bucket del sitio nunca es público."
  }
  assert {
    condition     = aws_s3_bucket.site.bucket == "encorto-test-site-123456789012"
    error_message = "El nombre del bucket debe coincidir con el que permite el rol de GitHub."
  }
}

run "only_cloudfront_reads_over_https" {
  command = apply
  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.site.statement :
      s.sid == "CloudFrontOnly" && length(s.actions) == 1 && contains(s.actions, "s3:GetObject") &&
      anytrue([for c in s.condition : c.variable == "AWS:SourceArn"])
    ])
    error_message = "Solo esta distribución puede leer el bucket."
  }
  assert {
    condition     = aws_cloudfront_origin_access_control.site.signing_behavior == "always"
    error_message = "CloudFront firma cada petición al bucket (OAC)."
  }
  assert {
    condition     = aws_cloudfront_distribution.site.default_cache_behavior[0].viewer_protocol_policy == "redirect-to-https"
    error_message = "El sitio solo se sirve por HTTPS."
  }
  assert {
    condition     = length(setsubtract(aws_cloudfront_distribution.site.default_cache_behavior[0].allowed_methods, ["GET", "HEAD"])) == 0
    error_message = "El sitio es de solo lectura."
  }
}

run "custom_domain_with_www" {
  command = plan
  variables {
    domain_name    = "encorto.example"
    hosted_zone_id = "Z0123456789ABCDEFGHIJ"
  }
  assert {
    condition     = aws_cloudfront_distribution.site.aliases == toset(["encorto.example", "www.encorto.example"])
    error_message = "La landing se sirve en el dominio raíz y en www."
  }
  assert {
    condition     = aws_cloudfront_distribution.site.viewer_certificate[0].ssl_support_method == "sni-only" && aws_cloudfront_distribution.site.viewer_certificate[0].minimum_protocol_version == "TLSv1.2_2021"
    error_message = "El certificado propio va por SNI y exige TLS 1.2 o más."
  }
  assert {
    condition     = length(aws_route53_record.site) == 4 && length(aws_route53_record.validation) == 2
    error_message = "Raíz y www apuntan a CloudFront por IPv4 e IPv6, y cada nombre valida el certificado."
  }
  assert {
    condition     = output.site_url == "https://encorto.example"
    error_message = "La URL pública es el dominio propio."
  }
}

run "site_domain_requires_zone" {
  command = plan
  variables { domain_name = "encorto.example" }
  expect_failures = [var.hosted_zone_id]
}
