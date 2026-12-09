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
