# Permisos de cada job de release. Ninguno lee secretos ni toca red, WAF,
# certificados o IAM (salvo pasar los roles de ejecución ya creados a ECS).
locals {
  arn_prefix = "arn:aws:%s:${var.region}:${local.account_id}"
  state_key  = { for stack in ["foundation", "runtime"] : stack => "${aws_s3_bucket.state.arn}/${var.state_prefix}/${stack}.tfstate" }
}

# images: solo subir imágenes a los repositorios del proyecto.
data "aws_iam_policy_document" "images" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid = "PushImages"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:CompleteLayerUpload",
      "ecr:DescribeImages", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart",
    ]
    resources = ["${format(local.arn_prefix, "ecr")}:repository/${var.name}/*"]
  }
}

# runtime: leer foundation, escribir solo el estado de runtime y actualizar
# definiciones de tarea y servicios ECS.
data "aws_iam_policy_document" "runtime" {
  statement {
    sid       = "ListState"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }
  statement {
    sid       = "ReadFoundationState"
    actions   = ["s3:GetObject"]
    resources = [local.state_key.foundation]
  }
  statement {
    sid       = "WriteRuntimeState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [local.state_key.runtime, "${local.state_key.runtime}.tflock"]
  }
  statement {
    sid = "TaskDefinitions"
    # RegisterTaskDefinition y Describe/List no admiten restricción por recurso.
    actions = [
      "ecs:DeregisterTaskDefinition", "ecs:DescribeTaskDefinition",
      "ecs:ListTaskDefinitions", "ecs:RegisterTaskDefinition",
    ]
    resources = ["*"]
  }
  statement {
    sid     = "Services"
    actions = ["ecs:CreateService", "ecs:DescribeServices", "ecs:UpdateService", "ecs:TagResource", "ecs:ListTagsForResource"]
    resources = [
      "${format(local.arn_prefix, "ecs")}:service/${var.name}/*",
      "${format(local.arn_prefix, "ecs")}:task-definition/${var.name}-*:*",
    ]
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
}

# site: solo sincronizar la landing en su bucket e invalidar la caché de CloudFront.
locals {
  site_bucket = "arn:aws:s3:::${var.name}-site-${local.account_id}"
}

data "aws_iam_policy_document" "site" {
  statement {
    sid       = "ListSite"
    actions   = ["s3:ListBucket"]
    resources = [local.site_bucket]
  }
  statement {
    sid       = "SyncSite"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.site_bucket}/*"]
  }
  statement {
    sid       = "InvalidateSite"
    actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
    resources = ["arn:aws:cloudfront::${local.account_id}:distribution/*"]
  }
}

# dashboard: solo sincronizar el build en su bucket (foundation, prefijo app/) e
# invalidar la caché de la distribución que lo sirve, que es la misma de la API.
# IAM no puede limitar las rutas de una invalidación: el script de publicación
# invalida solo /app/*, y aunque invalidara todo, la API no se cachea. La
# distribución se elige por la etiqueta Dashboard que le pone foundation.
locals {
  dashboard_bucket = "arn:aws:s3:::${var.name}-dashboard-${local.account_id}"
}

data "aws_iam_policy_document" "dashboard" {
  statement {
    sid       = "ListDashboard"
    actions   = ["s3:ListBucket"]
    resources = [local.dashboard_bucket]
  }
  statement {
    sid       = "SyncDashboard"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.dashboard_bucket}/app/*"]
  }
  statement {
    sid       = "InvalidateDashboard"
    actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
    resources = ["arn:aws:cloudfront::${local.account_id}:distribution/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Dashboard"
      values   = [var.name]
    }
  }
}
