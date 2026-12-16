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

variable "operator_emails" {
  # Correos de Google (verificados) que entran como operadoras del consultorio
  # fijo (backend D19). Sensible para que el plan no los imprima en los logs
  # públicos de Actions. Vacío: solo entran las cuentas ya vinculadas y las altas.
  sensitive = true
  type      = list(string)
  default   = []
  validation {
    condition = length(var.operator_emails) <= 16 && length(distinct(var.operator_emails)) == length(var.operator_emails) && alltrue([
      for email in var.operator_emails : can(regex("^[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,}$", email))
    ])
    error_message = "Usa hasta 16 correos distintos, en minúsculas."
  }
}

variable "platform_clabe_sha256" {
  # SHA-256 (hex en minúsculas) de la CLABE de la plataforma: el api la
  # reserva para sus dueños (backend D22). Nunca la CLABE en claro. Sensible:
  # una CLABE tiene pocos dígitos libres y su hash se podría revertir, así que
  # el plan no lo imprime en los logs públicos de Actions. Vacío: sin reserva.
  sensitive = true
  type      = string
  default   = ""
  validation {
    condition     = can(regex("^([0-9a-f]{64})?$", var.platform_clabe_sha256))
    error_message = "Vacío o 64 caracteres hexadecimales en minúsculas."
  }
}

variable "platform_clabe_owner_emails" {
  # Correos de Google (verificados) que pueden usar la CLABE reservada
  # (backend D22). Sensible para que el plan no los imprima en los logs
  # públicos de Actions. Vacío con hash: nadie puede usarla.
  sensitive = true
  type      = list(string)
  default   = []
  validation {
    condition = length(var.platform_clabe_owner_emails) <= 4 && length(distinct(var.platform_clabe_owner_emails)) == length(var.platform_clabe_owner_emails) && alltrue([
      for email in var.platform_clabe_owner_emails : can(regex("^[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,}$", email))
    ])
    error_message = "Usa hasta 4 correos distintos, en minúsculas."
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
    # Backend D25: confirmación de una cita de HOY (nombre, negocio, hora) y
    # recordatorio de una cita de hoy sin confirmar. Vacío = no configurada.
    appointment_today_template = optional(string, "")
    attendance_today_template  = optional(string, "")
    media_hosts                = optional(list(string), ["lookaside.fbsbx.com"])
    receiver_clabe             = optional(string, "")
    receiver_bank_code         = optional(string, "")
    receiver_bank_name         = optional(string, "")
    bank_names                 = optional(map(string), {})
  })
  default = null
  validation {
    condition = var.payments == null ? true : (
      can(regex("^([0-9A-HJKMNP-TV-Z]{26})?$", var.payments.api_key_id)) &&
      can(regex("^([0-9A-HJKMNP-TV-Z]{26})?$", var.payments.bank_account_id)) &&
      can(regex("^[a-z0-9_]*$", var.payments.reminder_template)) &&
      can(regex("^[a-z0-9_]*$", var.payments.appointment_template)) &&
      can(regex("^[a-z0-9_]*$", var.payments.attendance_template)) &&
      can(regex("^[a-z0-9_]*$", var.payments.appointment_today_template)) &&
      can(regex("^[a-z0-9_]*$", var.payments.attendance_today_template))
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

# --- API v1: app móvil y dashboard (backend docs/api/DECISIONS.md) ---

variable "api_v1" {
  description = "on monta /v1 y sus tareas del worker. Antes de encenderla: roles de Atlas, migración de teléfonos y valores de los secretos (docs/tecnico/aws.md, «Encender la API v1»)."
  type        = string
  default     = "off"
  validation {
    condition     = contains(["on", "off"], var.api_v1)
    error_message = "api_v1 es on u off."
  }
}

variable "app_rate_secret" {
  description = "Con api_v1 = on, la API lee APP_RATE_SECRET de api-app-rate-secret (sal de los topes por IP). false usa KAPSO_WEBHOOK_SECRET, como /auth/exchange."
  type        = bool
  default     = true
}

variable "expo_access_token" {
  description = "Con api_v1 = on, el worker lee EXPO_ACCESS_TOKEN de worker-expo-access-token (push con seguridad mejorada de Expo). false manda push sin token."
  type        = bool
  default     = false
}

variable "api_cors_origins" {
  description = "Orígenes exactos con CORS en /v1. Vacío: el dashboard se sirve en el mismo origen (/app/) y la app móvil es nativa, ninguno lo necesita."
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for origin in var.api_cors_origins : can(regex("^https://[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?$", origin))])
    error_message = "Cada origen es https://host[:puerto], sin ruta ni barra final."
  }
}

variable "test_login_users" {
  # Usuarios de prueba que entran con correo y contraseña además de Google
  # (backend D23), con api_v1 = on y signup. Solo el hash scrypt (backend:
  # `pnpm test-login:hash`), nunca la contraseña. Sensible para que el plan no
  # imprima correos ni hashes en los logs públicos de Actions. Vacío: apagado.
  description = "Hasta 5 usuarios de prueba { email, hash } para POST /v1/auth/password; hash scrypt$… generado localmente."
  sensitive   = true
  type = list(object({
    email = string
    hash  = string
  }))
  default = []
  validation {
    condition = length(var.test_login_users) <= 5 && length(distinct([for u in var.test_login_users : u.email])) == length(var.test_login_users) && alltrue([
      for u in var.test_login_users : can(regex("^[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,}$", u.email)) && startswith(u.hash, "scrypt$") && length(u.hash) <= 400
    ])
    error_message = "Usa hasta 5 usuarios con correos distintos en minúsculas y hash scrypt$…."
  }
}

variable "kapso_template_otp" {
  description = "Plantilla de autenticación de WhatsApp aprobada por Meta para el código de la app. Vacía: POST /v1/auth/otp responde 503."
  type        = string
  default     = ""
  validation {
    condition     = can(regex("^[a-z0-9_]{0,512}$", var.kapso_template_otp))
    error_message = "Nombre de plantilla: minúsculas, dígitos y _."
  }
}

variable "kapso_template_ya_cayo" {
  description = "Plantilla aprobada de «¡Ya cayó!» fuera de la sesión de WhatsApp; opcional."
  type        = string
  default     = ""
  validation {
    condition     = can(regex("^[a-z0-9_]{0,512}$", var.kapso_template_ya_cayo))
    error_message = "Nombre de plantilla: minúsculas, dígitos y _."
  }
}

variable "app_events_poll_ms" {
  description = "Cada cuánto sondea la API el outbox de /v1/events."
  type        = number
  default     = 1000
  validation {
    condition     = var.app_events_poll_ms == floor(var.app_events_poll_ms) && var.app_events_poll_ms >= 200 && var.app_events_poll_ms <= 60000
    error_message = "Entero entre 200 y 60000 ms."
  }
}

variable "app_push_poll_ms" {
  description = "Cada cuánto busca el worker eventos para mandar push."
  type        = number
  default     = 2000
  validation {
    condition     = var.app_push_poll_ms == floor(var.app_push_poll_ms) && var.app_push_poll_ms >= 200 && var.app_push_poll_ms <= 60000
    error_message = "Entero entre 200 y 60000 ms."
  }
}

variable "bank_registration" {
  description = "Registro de la CLABE de cada consultorio en pey: off, manual o pey (pey requiere payments, que da PEY_API_KEY al worker)."
  type        = string
  default     = "off"
  validation {
    condition     = contains(["off", "manual", "pey"], var.bank_registration) && (var.bank_registration != "pey" || var.payments != null)
    error_message = "Usa off, manual o pey; pey requiere payments."
  }
}

variable "bank_routing" {
  description = "off: todo a la cuenta de la plataforma. on: a la CLABE propia ya activa, si no a la plataforma. required: solo a la CLABE propia activa (sin ella el paciente solo confirma asistencia). on y required requieren bank_registration distinto de off."
  type        = string
  default     = "off"
  validation {
    condition     = contains(["off", "on", "required"], var.bank_routing) && (var.bank_routing == "off" || var.bank_registration != "off")
    error_message = "Usa off, on o required; on y required requieren bank_registration manual o pey."
  }
}

variable "trust_proxy_hops" {
  description = "Proxies que agregan X-Forwarded-For delante de la API. null usa el output trust_proxy_hops de foundation (2: CloudFront + ALB; 1: solo ALB con dominio)."
  type        = number
  default     = null
  validation {
    condition     = var.trust_proxy_hops == null ? true : (var.trust_proxy_hops == floor(var.trust_proxy_hops) && var.trust_proxy_hops >= 0 && var.trust_proxy_hops <= 5)
    error_message = "Entero entre 0 y 5, o null."
  }
}

variable "demo_budget_usd" {
  description = "Tope de gasto de la demo por cuenta (backend D36): total de por vida en USD, p. ej. 4. 0 = apagado (no se define DEMO_BUDGET_USD). La dueña de la CLABE de la plataforma nunca se topa."
  type        = number
  default     = 0
  validation {
    condition     = var.demo_budget_usd == 0 || (var.demo_budget_usd >= 0.01 && var.demo_budget_usd <= 10000 && var.demo_budget_usd * 100 == floor(var.demo_budget_usd * 100))
    error_message = "0 (apagado) o entre 0.01 y 10000 USD, con a lo más 2 decimales."
  }
}

variable "demo_budget_exempt_operators" {
  description = "operatorIds sin tope de demo (backend D36), además de la dueña de la CLABE de la plataforma. Solo con demo_budget_usd > 0."
  type        = list(string)
  default     = []
  validation {
    condition     = length(var.demo_budget_exempt_operators) <= 50 && alltrue([for id in var.demo_budget_exempt_operators : can(regex("^[A-Za-z0-9_:.-]{1,200}$", id))])
    error_message = "Hasta 50 operatorIds (letras, dígitos, _ : . -)."
  }
}
