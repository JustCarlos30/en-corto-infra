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
