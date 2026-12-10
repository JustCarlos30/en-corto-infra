locals {
  # Los IDs vacíos no se definen: pey usa la cuenta ligada a la API key.
  payments_env = var.payments == null ? {} : merge(
    { PAYMENTS_ENABLED = "1" },
    var.payments.api_key_id == "" ? {} : { PEY_API_KEY_ID = var.payments.api_key_id },
    var.payments.bank_account_id == "" ? {} : { PEY_BANK_ACCOUNT_ID = var.payments.bank_account_id },
  )
  # Conexiones OAuth (ADR 0015). La llave pública no es secreta: solo permite cifrar.
  oauth_env = var.oauth == null ? {} : {
    OAUTH_GOOGLE_CLIENT_ID = var.oauth.client_id
    OAUTH_TOKEN_PUBLIC_KEY = var.oauth.token_public_key
  }
  common_env = merge(local.payments_env, local.oauth_env, {
    NODE_ENV                 = "production"
    TEMPLATE_TEST_MODE       = "live"
    BUSINESS_ID              = var.business_id
    BUSINESS_OPERATOR_PHONES = join(",", var.operator_phones)
    BUSINESS_PUBLIC_ORIGIN   = local.foundation.public_origin
    KAPSO_PHONE_NUMBER_ID    = var.kapso_phone_number_id
    BUSINESS_SIGNUP          = var.signup ? "on" : "off"
  }, var.template_test == null ? {} : { KAPSO_TEST_TO = var.template_test.recipient })
  api_env = merge(local.common_env, {
    API_PORT                   = "3000"
    BUSINESS_CHAT_PHONE        = var.business_chat_phone
    AUTH_EXCHANGE_PER_PEER     = "10"
    AUTH_EXCHANGE_PER_BUSINESS = "60"
  })
  worker_env = merge(local.common_env, { TEMPLATE_POLL_MS = "1000" }, var.payments == null ? {} : {
    KAPSO_TEMPLATE_RECORDATORIO           = var.payments.reminder_template
    KAPSO_TEMPLATE_LANGUAGE               = var.payments.template_language
    PATIENT_FLOW                          = var.payments.patient_flow ? "on" : "off"
    KAPSO_TEMPLATE_CITA                   = var.payments.appointment_template
    KAPSO_TEMPLATE_CITA_RECORDATORIO      = var.payments.attendance_template
    KAPSO_MEDIA_HOSTS                     = join(",", var.payments.media_hosts)
    PAYMENT_RECEIVER_CLABE                = var.payments.receiver_clabe
    PAYMENT_RECEIVER_BANK_CODE            = var.payments.receiver_bank_code
    PAYMENT_RECEIVER_BANK_NAME            = var.payments.receiver_bank_name
    CEP_BANK_NAMES                        = jsonencode(var.payments.bank_names)
    }, var.llm == null ? {} : { LLM_MODEL = var.llm.model }, var.template_test == null ? {} : {
    KAPSO_TEMPLATE_LANGUAGE               = var.template_test.language
    KAPSO_TEMPLATE_RECORDATORIO           = var.template_test.recordatorio
    KAPSO_TEMPLATE_CONFIRMACION           = var.template_test.confirmacion
  })

  # Variable de entorno => secreto de foundation. API verifica firmas; solo el
  # worker crea cobros, envía mensajes o llama al modelo.
  api_secrets = merge({
    MONGO_URI            = "api-mongo-uri"
    KAPSO_WEBHOOK_SECRET = "kapso-webhook-secret"
    }, var.payments == null ? {} : { PEY_WEBHOOK_SECRET = "pey-webhook-secret" },
  var.oauth == null ? {} : { OAUTH_GOOGLE_CLIENT_SECRET = "api-oauth-client-secret" })
  worker_secrets = merge({
    MONGO_URI     = "worker-mongo-uri"
    KAPSO_API_KEY = "kapso-api-key"
    }, var.payments == null ? {} : { PEY_API_KEY = "pey-api-key" },
    var.llm == null ? {} : { LLM_API_KEY = "llm-api-key" },
    var.oauth == null ? {} : {
      OAUTH_GOOGLE_CLIENT_SECRET = "worker-oauth-client-secret"
      OAUTH_TOKEN_PRIVATE_KEY    = "worker-oauth-token-key"
  })
}
