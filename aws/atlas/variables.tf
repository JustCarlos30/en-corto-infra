variable "region" {
  type    = string
  default = "us-east-1"
}

variable "state_bucket" { type = string }

variable "foundation_key" {
  type    = string
  default = "encorto/test/foundation.tfstate"
}

variable "atlas_project_id" {
  type        = string
  description = "Proyecto Atlas existente y dedicado a esta prueba, sin otro M0."
  validation {
    condition     = can(regex("^[a-f0-9]{24}$", var.atlas_project_id))
    error_message = "Se necesita el ID de proyecto de Atlas (24 caracteres hexadecimales)."
  }
}

variable "atlas_region" {
  type        = string
  default     = "US_EAST_1"
  description = "Región de Atlas respaldada en AWS; debe estar cerca de var.region."
}

variable "mongo_passwords" {
  type        = object({ api = string, worker = string })
  sensitive   = true
  ephemeral   = true
  description = "Contraseñas desde gestor privado/TF_VAR_mongo_passwords, descartadas de plan y estado."
  validation {
    condition     = length(var.mongo_passwords.api) >= 32 && length(var.mongo_passwords.worker) >= 32 && var.mongo_passwords.api != var.mongo_passwords.worker
    error_message = "Usa dos contraseñas distintas de al menos 32 caracteres: Atlas queda abierto a internet."
  }
}

variable "credential_revision" {
  type    = number
  default = 1
  validation {
    condition     = var.credential_revision >= 1 && floor(var.credential_revision) == var.credential_revision
    error_message = "La revisión debe ser un entero positivo; incrementarla al rotar ambas contraseñas."
  }
}
