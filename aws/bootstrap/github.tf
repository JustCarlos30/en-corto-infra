# GitHub Actions despliega con credenciales temporales (OIDC): no existe
# ninguna access key de larga duración. Cada job asume un rol distinto y solo
# desde su propio environment de GitHub, así que publicar imágenes no permite
# desplegar, desplegar no permite publicar y la landing no toca el backend.
locals {
  account_id   = data.aws_caller_identity.current.account_id
  github_oidc  = "token.actions.githubusercontent.com"
  provider_arn = var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
  github_roles = {
    images  = { environment = "release-images", policy = data.aws_iam_policy_document.images.json }
    runtime = { environment = "release-runtime", policy = data.aws_iam_policy_document.runtime.json }
    site    = { environment = "release-site", policy = data.aws_iam_policy_document.site.json }
  }
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_github_oidc_provider ? 1 : 0
  url            = "https://${local.github_oidc}"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://${local.github_oidc}"
}

data "aws_iam_policy_document" "github_trust" {
  for_each = local.github_roles
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc}:sub"
      values   = ["${coalesce(var.github_subject_prefix, "repo:${var.github_repository}")}:environment:${each.value.environment}"]
    }
  }
}

resource "aws_iam_role" "github" {
  for_each             = local.github_roles
  name                 = "${var.name}-github-${each.key}"
  assume_role_policy   = data.aws_iam_policy_document.github_trust[each.key].json
  max_session_duration = 3600
}

resource "aws_iam_role_policy" "github" {
  for_each = local.github_roles
  name     = each.key
  role     = aws_iam_role.github[each.key].id
  policy   = each.value.policy
}
