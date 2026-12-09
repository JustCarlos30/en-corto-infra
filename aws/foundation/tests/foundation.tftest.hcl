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
    condition     = aws_lb_listener.http.default_action[0].type == "redirect" && aws_lb_listener.https.protocol == "HTTPS"
    error_message = "HTTP solo redirige; el tráfico se atiende por HTTPS."
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.api_from_alb.from_port == 3000 && aws_vpc_security_group_ingress_rule.api_from_alb.cidr_ipv4 == null
    error_message = "La API solo acepta tráfico desde el balanceador."
  }
  assert {
    condition     = aws_lb.api.drop_invalid_header_fields
    error_message = "El balanceador descarta cabeceras inválidas."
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
