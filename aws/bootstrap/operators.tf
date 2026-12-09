# Roles para personas: se asumen con MFA o desde una sesión federada, duran una hora y cada uno cubre una
# sola tarea. Nadie, ni humano ni CI, puede leer el valor de un secreto: solo
# los roles de ejecución de ECS lo hacen al arrancar cada tarea.
locals {
  operator_roles = {
    secrets = data.aws_iam_policy_document.secrets_writer.json
    infra   = data.aws_iam_policy_document.infra_admin.json
  }
}

# Usuarios IAM: solo con MFA. Roles federados (IAM Identity Center o el rol
# administrado de un proyecto AWS con Builder ID): el MFA lo exige el inicio de
# sesión y esas sesiones nunca traen aws:MultiFactorAuthPresent.
locals {
  mfa_operators = [for arn in var.operator_arns : arn if strcontains(arn, ":user/")]
  sso_operators = [for arn in var.operator_arns : arn if !contains(local.mfa_operators, arn)]
}

data "aws_iam_policy_document" "operator_trust" {
  dynamic "statement" {
    for_each = length(local.mfa_operators) > 0 ? [1] : []
    content {
      sid     = "IamUsersWithMfa"
      actions = ["sts:AssumeRole", "sts:SetSourceIdentity"]
      principals {
        type        = "AWS"
        identifiers = local.mfa_operators
      }
      condition {
        test     = "Bool"
        variable = "aws:MultiFactorAuthPresent"
        values   = ["true"]
      }
    }
  }
  dynamic "statement" {
    for_each = length(local.sso_operators) > 0 ? [1] : []
    content {
      sid     = "FederatedSessions"
      actions = ["sts:AssumeRole", "sts:SetSourceIdentity"]
      principals {
        type        = "AWS"
        identifiers = local.sso_operators
      }
    }
  }
}

resource "aws_iam_role" "operator" {
  for_each             = local.operator_roles
  name                 = "${var.name}-operator-${each.key}"
  assume_role_policy   = data.aws_iam_policy_document.operator_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy" "operator" {
  for_each = local.operator_roles
  name     = each.key
  role     = aws_iam_role.operator[each.key].id
  policy   = each.value
}

# secrets: cargar o rotar valores, sin poder leerlos ni borrar el secreto.
data "aws_iam_policy_document" "secrets_writer" {
  statement {
    sid       = "WriteValues"
    actions   = ["secretsmanager:DescribeSecret", "secretsmanager:PutSecretValue"]
    resources = ["${format(local.arn_prefix, "secretsmanager")}:secret:${var.name}/*"]
  }
}

# infra: aplicar foundation y atlas. PowerUserAccess cubre los servicios del
# proyecto; IAM queda limitado a los roles de ejecución y se niega explícitamente
# leer secretos y tocar el bootstrap (estado, OIDC y estos mismos roles).
resource "aws_iam_role_policy_attachment" "infra_power_user" {
  role       = aws_iam_role.operator["infra"].name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

data "aws_iam_policy_document" "infra_admin" {
  statement {
    sid = "ExecutionRoles"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:DeleteRolePolicy", "iam:GetRole", "iam:GetRolePolicy",
      "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole", "iam:ListRolePolicies",
      "iam:PutRolePolicy", "iam:TagRole", "iam:UntagRole", "iam:UpdateAssumeRolePolicy",
    ]
    resources = ["arn:aws:iam::${local.account_id}:role/${var.name}-*-execution"]
  }
  statement {
    sid       = "PassExecutionRoles"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/${var.name}-*-execution"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
  statement {
    sid       = "ServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/aws-service-role/*"]
  }
  statement {
    sid       = "NoSecretValues"
    effect    = "Deny"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:BatchGetSecretValue"]
    resources = ["*"]
  }
  statement {
    sid       = "ProtectStateBucket"
    effect    = "Deny"
    actions   = ["s3:DeleteBucket", "s3:PutBucketPolicy", "s3:PutBucketVersioning", "s3:PutLifecycleConfiguration", "s3:PutBucketPublicAccessBlock"]
    resources = [aws_s3_bucket.state.arn]
  }
}
