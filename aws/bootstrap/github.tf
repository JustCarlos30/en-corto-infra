# GitHub Actions despliega con credenciales temporales (OIDC): no existe
# ninguna access key de larga duración. Cada job asume un rol distinto y solo
# desde su propio environment de GitHub, así que publicar imágenes no permite
# desplegar, desplegar no permite publicar y la landing no toca el backend.
locals {
  account_id  = data.aws_caller_identity.current.account_id
  github_oidc = "token.actions.githubusercontent.com"
  # Repo por defecto (el monorepo original) y, por environment, el repo que lo
  # posee tras partir en submodules (landing → release-site, backend →
  # release-images, infra → infra-plan/release-infra/release-runtime,
  # dashboard → release-dashboard).
  github_default_subject = coalesce(var.github_subject_prefix, "repo:${var.github_repository}")
  provider_arn           = var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
  github_roles = {
    images  = { environment = "release-images", policy = data.aws_iam_policy_document.images.json }
    runtime = { environment = "release-runtime", policy = data.aws_iam_policy_document.runtime.json }
    site    = { environment = "release-site", policy = data.aws_iam_policy_document.site.json }
    # dashboard: build del repo en-corto-dashboard en /app/* del origen de la API.
    dashboard = { environment = "release-dashboard", policy = data.aws_iam_policy_document.dashboard.json }
    # plan: solo lectura (PRs y revisión previa del release); nunca valores de secretos.
    plan = { environment = "infra-plan", policy = data.aws_iam_policy_document.plan.json }
    # infra: aplica foundation y site con los mismos límites que el operador infra.
    infra = { environment = "release-infra", policy = data.aws_iam_policy_document.infra_admin.json }
  }
  github_managed = {
    plan  = "arn:aws:iam::aws:policy/ReadOnlyAccess"
    infra = "arn:aws:iam::aws:policy/PowerUserAccess"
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
      values = distinct(compact([
        "${local.github_default_subject}:environment:${each.value.environment}",
        try("${var.github_environment_subjects[each.value.environment]}:environment:${each.value.environment}", null),
      ]))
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

resource "aws_iam_role_policy_attachment" "github" {
  for_each   = local.github_managed
  role       = aws_iam_role.github[each.key].name
  policy_arn = each.value
}

# ReadOnlyAccess no incluye leer valores de secretos; se niega explícitamente
# por si AWS lo cambia, igual que escribir el estado.
data "aws_iam_policy_document" "plan" {
  statement {
    sid       = "NoSecretValues"
    effect    = "Deny"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:BatchGetSecretValue", "ssm:GetParameter*", "kms:Decrypt"]
    resources = ["*"]
  }
  statement {
    sid       = "NoStateWrites"
    effect    = "Deny"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/*"]
  }
}
