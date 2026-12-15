variable "region" {
  type    = string
  default = "us-east-2"
}

variable "name" {
  type    = string
  default = "encorto-test"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,19}$", var.name))
    error_message = "Usa entre 5 y 20 caracteres: minúsculas, dígitos y guiones."
  }
}

variable "domain_name" {
  type        = string
  default     = null
  description = "Dominio público de la API (p. ej. api.encorto.mx), servido por CloudFront con certificado propio. Sin dominio, la URL es *.cloudfront.net."
  validation {
    condition     = var.domain_name == null || can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,}$", var.domain_name))
    error_message = "Indica un nombre de dominio válido en minúsculas."
  }
}

variable "hosted_zone_id" {
  type        = string
  default     = null
  description = "Zona de Route 53 que contiene domain_name; se exige junto con el dominio."
  validation {
    condition     = (var.hosted_zone_id == null) == (var.domain_name == null) && (var.hosted_zone_id == null || can(regex("^Z[A-Z0-9]{4,31}$", var.hosted_zone_id)))
    error_message = "domain_name y hosted_zone_id van juntos; el ID de zona empieza con Z."
  }
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "access_rate_limit" {
  type        = number
  default     = 300
  description = "Peticiones por IP en 5 minutos fuera de los webhooks antes de bloquear."
  validation {
    condition     = var.access_rate_limit >= 100
    error_message = "WAF exige un límite de al menos 100 peticiones por ventana."
  }
}

variable "webhook_rate_limit" {
  type        = number
  default     = 3000
  description = "Peticiones por IP en 5 minutos a /webhooks/ antes de bloquear; alto para no cortar ráfagas de Kapso o pey."
  validation {
    condition     = var.webhook_rate_limit >= 100
    error_message = "WAF exige un límite de al menos 100 peticiones por ventana."
  }
}
