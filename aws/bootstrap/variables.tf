variable "region" {
  type    = string
  default = "us-east-2"
}

variable "state_bucket_name" {
  type        = string
  description = "Nombre globalmente único del bucket de estado."
}

variable "name" {
  type        = string
  default     = "encorto-test"
  description = "Prefijo de recursos; debe coincidir con `name` de foundation."
}

variable "state_prefix" {
  type        = string
  default     = "encorto/test"
  description = "Prefijo de las claves de estado en el bucket (foundation.tfstate, runtime.tfstate…)."
}

variable "github_repository" {
  type        = string
  description = "Repositorio de GitHub (dueño/nombre) que puede desplegar con OIDC."
  validation {
    condition     = can(regex("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", var.github_repository))
    error_message = "Usa el formato dueño/nombre."
  }
}

variable "github_subject_prefix" {
  type        = string
  default     = null
  description = "Prefijo del claim sub de GitHub. Con sujetos inmutables (el default de GitHub) incluye los IDs: repo:dueño@ID/nombre@ID. Se consulta con gh api repos/<dueño>/<nombre>/actions/oidc/customization/sub (sub_claim_prefix)."
  validation {
    condition     = var.github_subject_prefix == null ? true : can(regex("^repo:[A-Za-z0-9-]+(@[0-9]+)?/[A-Za-z0-9._-]+(@[0-9]+)?$", var.github_subject_prefix))
    error_message = "Usa repo:dueño/nombre o repo:dueño@ID/nombre@ID."
  }
}

variable "operator_arns" {
  type        = list(string)
  description = "Identidades humanas que asumen los roles de operador: usuarios IAM (se exige MFA) o roles federados como SSO o AccountFullAccessRole."
  validation {
    condition     = length(var.operator_arns) > 0 && alltrue([for arn in var.operator_arns : can(regex("^arn:aws:iam::[0-9]{12}:(user|role)/", arn))])
    error_message = "Indica al menos un ARN de usuario o rol de IAM (arn:aws:iam::…), no el de una sesión (arn:aws:sts::…)."
  }
}

variable "create_github_oidc_provider" {
  type        = bool
  default     = true
  description = "false si la cuenta ya tiene el proveedor OIDC de GitHub (solo puede haber uno)."
}
