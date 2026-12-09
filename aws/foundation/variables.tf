variable "region" {
  type    = string
  default = "us-east-1"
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
  description = "Dominio público de la API (p. ej. api.encorto.mx). WhatsApp y el login exigen HTTPS."
  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,}$", var.domain_name))
    error_message = "Indica un nombre de dominio válido en minúsculas."
  }
}

variable "hosted_zone_id" {
  type        = string
  description = "Zona de Route 53 existente que contiene domain_name; valida el certificado y publica el alias."
  validation {
    condition     = can(regex("^Z[A-Z0-9]{4,31}$", var.hosted_zone_id))
    error_message = "Indica el ID de una zona de Route 53."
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
