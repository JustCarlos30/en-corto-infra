variable "region" {
  type    = string
  default = "us-east-2"
}

variable "state_bucket" { type = string }

variable "foundation_key" {
  type    = string
  default = "encorto/test/foundation.tfstate"
}

variable "images" {
  type = object({ api = string, worker = string })
  validation {
    condition = alltrue([
      for image in [var.images.api, var.images.worker] :
      can(regex("^[0-9]{12}\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/[^@]+@sha256:[a-f0-9]{64}$", image))
    ])
    error_message = "Ambas imágenes deben ser de ECR y estar fijadas por digest sha256."
  }
}

variable "secrets_revision" {
  type        = number
  default     = 1
  description = "Incrementa tras cambiar un valor en Secrets Manager para relanzar las tareas con el valor nuevo."
}

variable "task_size" {
  type    = object({ cpu = number, memory = number })
  default = { cpu = 256, memory = 512 }
  validation {
    condition     = contains([256, 512, 1024], var.task_size.cpu) && var.task_size.memory >= 512
    error_message = "Usa un tamaño Fargate válido (256/512/1024 CPU, memoria desde 512 MiB)."
  }
}

variable "business_id" {
  type = string
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9_-]{0,63}$", var.business_id))
    error_message = "Identificador de empresa inválido."
  }
}

variable "operator_phones" {
  # Teléfonos e IDs: sensible para que el plan no los imprima en los logs públicos de Actions.
  sensitive = true
  type      = list(string)
  validation {
    condition = length(var.operator_phones) >= 1 && length(var.operator_phones) <= 16 && length(distinct(var.operator_phones)) == length(var.operator_phones) && alltrue([
      for phone in var.operator_phones : can(regex("^[1-9][0-9]{6,14}$", phone))
    ])
    error_message = "Usa de 1 a 16 teléfonos distintos, internacionales, solo dígitos."
  }
}

variable "kapso_phone_number_id" {
  # Teléfonos e IDs: sensible para que el plan no los imprima en los logs públicos de Actions.
  sensitive = true
  type      = string
  validation {
    condition     = can(regex("^[0-9]+$", var.kapso_phone_number_id))
    error_message = "Indica el Phone Number ID numérico de Kapso."
  }
}

variable "signup" {
  description = "Alta por chat (ADR 0017): cualquier número puede escribirle al bot y crear su cuenta platicando con el agente de alta. No hay página /alta."
  type        = bool
  default     = false
}

variable "business_chat_phone" {
  # Teléfonos e IDs: sensible para que el plan no los imprima en los logs públicos de Actions.
  sensitive = true
  type      = string
  default   = ""
  validation {
    condition     = var.business_chat_phone == "" || can(regex("^[1-9][0-9]{6,14}$", var.business_chat_phone))
    error_message = "Teléfono público internacional solo dígitos, o vacío."
  }
}

variable "template_test" {
  # Teléfonos e IDs: sensible para que el plan no los imprima en los logs públicos de Actions.
  sensitive   = true
  description = "null para sandbox/comandos. Requiere producción y plantillas APPROVED."
  type = object({
    recipient    = string
    language     = string
    recordatorio = string
    confirmacion = string
  })
  default = null
  validation {
    condition = var.template_test == null ? true : (
      can(regex("^[1-9][0-9]{6,14}$", var.template_test.recipient)) &&
      !contains(var.operator_phones, var.template_test.recipient) &&
      can(regex("^[a-z]{2,3}(_[A-Z]{2})?$", var.template_test.language)) &&
      can(regex("^[a-z0-9_]+$", var.template_test.recordatorio)) &&
      can(regex("^[a-z0-9_]+$", var.template_test.confirmacion))
    )
    error_message = "Configura paciente distinto de operadoras, idioma y nombres de ambas plantillas."
  }
}

variable "worker_instances" {
  type    = number
  default = 1
  validation {
    condition     = contains([0, 1], var.worker_instances)
    error_message = "Esta prueba usa 1 worker, o 0 para pausar procesamiento."
  }
}

variable "api_instances" {
  type    = number
  default = 1
  validation {
    condition     = contains([0, 1, 2], var.api_instances)
    error_message = "Usa de 0 a 2 tareas de API."
  }
}

variable "payments" {
  # Teléfonos e IDs: sensible para que el plan no los imprima en los logs públicos de Actions.
  sensitive   = true
  description = "Activa cobros PEY. Los secretos viven en Secrets Manager. CEP es evidencia adicional."
  type = object({
    api_key_id        = optional(string, "")
    bank_account_id   = optional(string, "")
    reminder_template = optional(string, "")
    template_language = optional(string, "es_MX")
    # Flujo de cita: el paciente aparta y elige monto y forma de pago por WhatsApp.
    patient_flow         = optional(bool, false)
    appointment_template = optional(string, "")
    attendance_template  = optional(string, "")
    media_hosts          = optional(list(string), ["lookaside.fbsbx.com"])
    receiver_clabe       = optional(string, "")
    receiver_bank_code   = optional(string, "")
    receiver_bank_name   = optional(string, "")
    bank_names           = optional(map(string), {})
  })
  default = null
  validation {
    condition = var.payments == null ? true : (
      can(regex("^([0-9A-HJKMNP-TV-Z]{26})?$", var.payments.api_key_id)) &&
      can(regex("^([0-9A-HJKMNP-TV-Z]{26})?$", var.payments.bank_account_id)) &&
      can(regex("^[a-z0-9_]*$", var.payments.reminder_template)) &&
      can(regex("^[a-z0-9_]*$", var.payments.appointment_template)) &&
      can(regex("^[a-z0-9_]*$", var.payments.attendance_template))
    )
    error_message = "IDs PEY (26 caracteres) y plantilla son opcionales, pero deben tener formato válido."
  }
}

variable "llm" {
  description = "Interpretación opcional de propuestas con Claude (texto, imágenes y transcripciones de Kapso); el modelo se elige explícitamente."
  type        = object({ model = string })
  default     = null
  validation {
    condition = var.llm == null ? true : (
      var.payments != null &&
      length(trimspace(var.llm.model)) > 0
    )
    error_message = "LLM requiere payments y un modelo."
  }
}

variable "oauth" {
  description = "Conexiones OAuth de solo lectura (ADR 0015). null las apaga. Genera el par con pnpm oauth:keys; la privada va en worker-oauth-token-key."
  type        = object({ client_id = string, token_public_key = string })
  default     = null
  validation {
    condition = var.oauth == null ? true : (
      can(regex("^[\\w.-]+\\.apps\\.googleusercontent\\.com$", var.oauth.client_id)) &&
      can(regex("^[A-Za-z0-9+/]{40,200}={0,2}$", var.oauth.token_public_key))
    )
    error_message = "Indica el client ID de Google y la llave pública X25519 en base64 DER."
  }
}
