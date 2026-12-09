# Firewall de aplicación frente al ALB. La firma (HMAC) solo puede verificarla
# la app con su secreto; aquí se corta lo que ni siquiera tiene forma válida y
# las inundaciones, antes de que la app lea un byte.
locals {
  # Reglas administradas por AWS; las que estén en `count` solo registran.
  managed_rules = [
    { name = "AWSManagedRulesAmazonIpReputationList", count = [] },
    { name = "AWSManagedRulesKnownBadInputsRuleSet", count = [] },
    # Los webhooks aceptan hasta 64 KiB; la app ya limita el tamaño.
    { name = "AWSManagedRulesCommonRuleSet", count = ["SizeRestrictions_BODY"] },
  ]
  # Un webhook sin POST o sin las cabeceras de firma de su proveedor se bloquea.
  webhook_shapes = {
    kapso = { path = "/webhooks/kapso", headers = ["x-webhook-signature"] }
    pey   = { path = "/webhooks/pey", headers = ["webhook-id", "webhook-timestamp", "webhook-signature"] }
  }
  # Límites por IP cada 5 minutos: estricto en el acceso, alto en los webhooks
  # porque Kapso y pey envían ráfagas legítimas desde pocas IPs.
  rate_limits = {
    access  = { limit = var.access_rate_limit, webhooks = false }
    webhook = { limit = var.webhook_rate_limit, webhooks = true }
  }
  rule_names = concat(
    [for rule in local.managed_rules : rule.name],
    [for name in keys(local.webhook_shapes) : "${name}-webhook-shape"],
    [for name in keys(local.rate_limits) : "${name}-rate-limit"],
  )
}

resource "aws_wafv2_web_acl" "api" {
  name  = "${var.name}-api"
  scope = "REGIONAL"

  default_action {
    allow {}
  }

  dynamic "rule" {
    for_each = local.managed_rules
    content {
      name     = rule.value.name
      priority = index(local.rule_names, rule.value.name) + 1
      override_action {
        none {}
      }
      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.value.name
          dynamic "rule_action_override" {
            for_each = rule.value.count
            content {
              name = rule_action_override.value
              action_to_use {
                count {}
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = false
        metric_name                = rule.value.name
        sampled_requests_enabled   = true
      }
    }
  }

  dynamic "rule" {
    for_each = local.webhook_shapes
    content {
      name     = "${rule.key}-webhook-shape"
      priority = index(local.rule_names, "${rule.key}-webhook-shape") + 1
      action {
        block {}
      }
      statement {
        and_statement {
          statement {
            byte_match_statement {
              search_string         = rule.value.path
              positional_constraint = "EXACTLY"
              field_to_match {
                uri_path {}
              }
              text_transformation {
                priority = 0
                type     = "NONE"
              }
            }
          }
          statement {
            not_statement {
              statement {
                and_statement {
                  statement {
                    byte_match_statement {
                      search_string         = "POST"
                      positional_constraint = "EXACTLY"
                      field_to_match {
                        method {}
                      }
                      text_transformation {
                        priority = 0
                        type     = "NONE"
                      }
                    }
                  }
                  dynamic "statement" {
                    for_each = rule.value.headers
                    content {
                      size_constraint_statement {
                        comparison_operator = "GT"
                        size                = 0
                        field_to_match {
                          single_header {
                            name = statement.value
                          }
                        }
                        text_transformation {
                          priority = 0
                          type     = "NONE"
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = false
        metric_name                = "${rule.key}-webhook-shape"
        sampled_requests_enabled   = true
      }
    }
  }

  dynamic "rule" {
    for_each = local.rate_limits
    content {
      name     = "${rule.key}-rate-limit"
      priority = index(local.rule_names, "${rule.key}-rate-limit") + 1
      action {
        block {}
      }
      statement {
        rate_based_statement {
          limit = rule.value.limit
          # Sin dominio el ALB solo ve IPs de CloudFront: se cuenta la IP real
          # que CloudFront escribe en x-viewer-ip.
          aggregate_key_type = local.use_domain ? "IP" : "FORWARDED_IP"
          dynamic "forwarded_ip_config" {
            for_each = local.use_domain ? [] : [1]
            content {
              header_name       = local.viewer_ip_header
              fallback_behavior = "MATCH"
            }
          }
          # Cada límite cuenta solo su lado: webhooks o todo lo demás.
          scope_down_statement {
            dynamic "byte_match_statement" {
              for_each = rule.value.webhooks ? [1] : []
              content {
                search_string         = "/webhooks/"
                positional_constraint = "STARTS_WITH"
                field_to_match {
                  uri_path {}
                }
                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
              }
            }
            dynamic "not_statement" {
              for_each = rule.value.webhooks ? [] : [1]
              content {
                statement {
                  byte_match_statement {
                    search_string         = "/webhooks/"
                    positional_constraint = "STARTS_WITH"
                    field_to_match {
                      uri_path {}
                    }
                    text_transformation {
                      priority = 0
                      type     = "NONE"
                    }
                  }
                }
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = false
        metric_name                = "${rule.key}-rate-limit"
        sampled_requests_enabled   = true
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = false
    metric_name                = "${var.name}-api"
    sampled_requests_enabled   = true
  }
}

resource "aws_wafv2_web_acl_association" "api" {
  resource_arn = aws_lb.api.arn
  web_acl_arn  = aws_wafv2_web_acl.api.arn
}
