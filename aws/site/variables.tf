variable "region" {
  type    = string
  default = "us-east-2"
}

variable "name" {
  type    = string
  default = "encorto-test"
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,30}[a-z0-9]$", var.name))
    error_message = "Usa minúsculas, números y guiones (3-32 caracteres)."
  }
}

variable "domain_name" {
  type        = string
  default     = null
  description = "Dominio raíz de la landing (p. ej. encorto.mx); también se sirve en www. Sin dominio, la URL es *.cloudfront.net."
  validation {
    condition     = var.domain_name == null || can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,}$", var.domain_name))
    error_message = "Indica un nombre de dominio válido en minúsculas."
  }
}

variable "hosted_zone_id" {
  type        = string
  default     = null
  description = "Zona de Route 53 de domain_name; se exige junto con el dominio."
  validation {
    condition     = (var.hosted_zone_id == null) == (var.domain_name == null) && (var.hosted_zone_id == null || can(regex("^Z[A-Z0-9]{4,31}$", var.hosted_zone_id)))
    error_message = "domain_name y hosted_zone_id van juntos; el ID de zona empieza con Z."
  }
}
