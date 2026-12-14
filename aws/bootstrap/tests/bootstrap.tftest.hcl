mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

variables {
  state_bucket_name = "encorto-tfstate-test"
  github_repository = "JustCarlos30/ya-cayo"
  operator_arns     = ["arn:aws:iam::123456789012:user/operador"]
}

run "immutable_github_subject" {
  command = plan
  variables {
    github_subject_prefix = "repo:JustCarlos30@348852955/ya-cayo@1490056630"
  }
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.github_trust["images"].statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" && contains(c.values, "repo:JustCarlos30@348852955/ya-cayo@1490056630:environment:release-images")
    ])
    error_message = "Con sujetos inmutables, la confianza exige los IDs del dueño y del repositorio."
  }
}

run "one_github_environment_per_role" {
  command = plan
  variables {
    github_subject_prefix = null
  }
  assert {
    condition = alltrue([
      for key, environment in { images = "release-images", runtime = "release-runtime", site = "release-site", dashboard = "release-dashboard", plan = "infra-plan", infra = "release-infra" } :
      anytrue([
        for c in data.aws_iam_policy_document.github_trust[key].statement[0].condition :
        c.variable == "token.actions.githubusercontent.com:sub" && length(c.values) == 1 && contains(c.values, "repo:JustCarlos30/ya-cayo:environment:${environment}")
      ])
    ])
    error_message = "Cada rol de GitHub solo se asume desde su propio environment de este repositorio."
  }
  assert {
    condition     = alltrue([for role in aws_iam_role.github : role.max_session_duration == 3600])
    error_message = "Las sesiones de CI duran como máximo una hora."
  }
}

run "split_repo_subjects" {
  command = plan
  variables {
    github_subject_prefix = "repo:JustCarlos30@348852955/ya-cayo@1490056630"
    github_environment_subjects = {
      "release-site"   = "repo:JustCarlos30@348852955/en-corto-landing@1"
      "release-images" = "repo:JustCarlos30@348852955/en-corto-backend@2"
    }
  }
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.github_trust["site"].statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" && length(c.values) == 2 &&
      contains(c.values, "repo:JustCarlos30@348852955/en-corto-landing@1:environment:release-site") &&
      contains(c.values, "repo:JustCarlos30@348852955/ya-cayo@1490056630:environment:release-site")
    ])
    error_message = "Durante la migración el rol site confía en el repo nuevo y en el original, solo desde release-site."
  }
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.github_trust["runtime"].statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" && length(c.values) == 1
    ])
    error_message = "Un environment sin repo nuevo sigue confiando solo en el original."
  }
  assert {
    condition = !anytrue([
      for c in data.aws_iam_policy_document.github_trust["images"].statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" && contains(c.values, "repo:JustCarlos30@348852955/en-corto-landing@1:environment:release-images")
    ])
    error_message = "El repo de la landing nunca asume el rol de imágenes."
  }
}

run "no_cross_permissions" {
  command = plan
  assert {
    condition     = !anytrue([for s in data.aws_iam_policy_document.images.statement : anytrue([for a in s.actions : startswith(a, "ecs:") || startswith(a, "s3:") || startswith(a, "iam:")])])
    error_message = "El rol de imágenes no despliega ni toca estado o IAM."
  }
  assert {
    condition     = !anytrue([for s in data.aws_iam_policy_document.runtime.statement : anytrue([for a in s.actions : contains(["ecr:PutImage", "ecr:InitiateLayerUpload"], a)])])
    error_message = "El rol de runtime no publica imágenes."
  }
}

run "nobody_reads_secret_values" {
  command = plan
  assert {
    condition = !anytrue(flatten([
      for doc in [data.aws_iam_policy_document.images, data.aws_iam_policy_document.runtime, data.aws_iam_policy_document.site, data.aws_iam_policy_document.dashboard, data.aws_iam_policy_document.secrets_writer] :
      [for s in doc.statement : contains(s.actions, "secretsmanager:GetSecretValue")]
    ]))
    error_message = "Ni CI ni el operador de secretos pueden leer valores."
  }
  assert {
    condition     = anytrue([for s in data.aws_iam_policy_document.infra_admin.statement : s.effect == "Deny" && contains(s.actions, "secretsmanager:GetSecretValue")])
    error_message = "El operador de infra tiene denegado leer secretos."
  }
}

run "operators_need_mfa" {
  command = plan
  variables {
    operator_arns = [
      "arn:aws:iam::123456789012:user/operador",
      "arn:aws:iam::123456789012:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_Admin_0123456789abcdef",
      "arn:aws:iam::123456789012:role/managed/AccountFullAccessRole",
    ]
  }
  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.operator_trust.statement :
      anytrue([for c in s.condition : c.variable == "aws:MultiFactorAuthPresent" && contains(c.values, "true")])
      if s.sid == "IamUsersWithMfa"
    ]) && length(data.aws_iam_policy_document.operator_trust.statement) == 2
    error_message = "Los usuarios IAM exigen MFA; las sesiones SSO entran por su propia sentencia."
  }
  assert {
    condition     = !contains(local.mfa_operators, "arn:aws:iam::123456789012:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_Admin_0123456789abcdef")
    error_message = "Un rol de SSO no se mezcla con los usuarios que requieren MFA."
  }
  assert {
    condition     = local.mfa_operators == ["arn:aws:iam::123456789012:user/operador"] && length(local.sso_operators) == 2
    error_message = "Solo los usuarios IAM exigen MFA; los roles federados entran por su sentencia."
  }
}

run "reject_session_arn" {
  command = plan
  variables { operator_arns = ["arn:aws:sts::123456789012:assumed-role/AccountFullAccessRole/sesion"] }
  expect_failures = [var.operator_arns]
}

run "reject_empty_operators" {
  command = plan
  variables { operator_arns = [] }
  expect_failures = [var.operator_arns]
}

run "site_role_only_touches_the_landing" {
  command = plan
  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.site.statement : alltrue([
        for a in s.actions : startswith(a, "s3:") || startswith(a, "cloudfront:")
      ])
    ])
    error_message = "El rol del sitio no toca ECR, ECS, IAM ni secretos."
  }
  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.site.statement : [
        for r in s.resources : startswith(r, "arn:aws:s3:::encorto-test-site-") || startswith(r, "arn:aws:cloudfront::")
      ]
    ]))
    error_message = "El rol del sitio solo escribe en el bucket de la landing."
  }
}

run "plan_role_is_read_only" {
  command = plan
  assert {
    condition     = local.github_managed.plan == "arn:aws:iam::aws:policy/ReadOnlyAccess"
    error_message = "El rol de plan es de solo lectura."
  }
  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.plan.statement :
      s.effect == "Deny" && contains(s.actions, "secretsmanager:GetSecretValue")
    ])
    error_message = "El rol de plan nunca lee valores de secretos."
  }
}


run "dashboard_role_only_touches_the_dashboard" {
  command = plan
  variables {
    github_subject_prefix = "repo:JustCarlos30@348852955/en-corto-infra@1"
    github_environment_subjects = {
      "release-dashboard" = "repo:JustCarlos30@348852955/en-corto-dashboard@1496766649"
    }
  }
  assert {
    condition = anytrue([
      for c in data.aws_iam_policy_document.github_trust["dashboard"].statement[0].condition :
      c.variable == "token.actions.githubusercontent.com:sub" &&
      contains(c.values, "repo:JustCarlos30@348852955/en-corto-dashboard@1496766649:environment:release-dashboard")
    ])
    error_message = "El repo del dashboard asume su rol solo desde release-dashboard."
  }
  assert {
    condition = !anytrue(flatten([
      for key in ["images", "runtime", "site", "plan", "infra"] : [
        for c in data.aws_iam_policy_document.github_trust[key].statement[0].condition :
        anytrue([for v in c.values : strcontains(v, "en-corto-dashboard")])
      ]
    ]))
    error_message = "El repo del dashboard no asume ningún otro rol."
  }
  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.dashboard.statement : alltrue([
        for a in s.actions : contains(["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject", "cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"], a)
      ])
    ])
    error_message = "El rol del dashboard solo sincroniza su bucket e invalida la caché."
  }
  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.dashboard.statement : [
        for r in s.resources : r == "arn:aws:s3:::encorto-test-dashboard-123456789012" || r == "arn:aws:s3:::encorto-test-dashboard-123456789012/app/*" || startswith(r, "arn:aws:cloudfront::123456789012:distribution/")
      ]
    ]))
    error_message = "El rol del dashboard solo escribe en el bucket del dashboard, bajo app/."
  }
  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.dashboard.statement :
      anytrue([for c in s.condition : c.variable == "aws:ResourceTag/Dashboard" && contains(c.values, "encorto-test")])
      if contains(s.actions, "cloudfront:CreateInvalidation")
    ])
    error_message = "Solo invalida la distribución etiquetada para el dashboard."
  }
}

run "reject_unknown_environment" {
  command = plan
  variables {
    github_environment_subjects = { "release-everything" = "repo:JustCarlos30/otro" }
  }
  expect_failures = [var.github_environment_subjects]
}
