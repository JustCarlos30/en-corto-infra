locals {
  # Los IDs vacíos no se definen: pey usa la cuenta ligada a la API key.
  payments_env = var.payments == null ? {} : merge(
    { PAYMENTS_ENABLED = "1" },
    var.payments.api_key_id == "" ? {} : { PEY_API_KEY_ID = var.payments.api_key_id },
    var.payments.bank_account_id == "" ? {} : { PEY_BANK_ACCOUNT_ID = var.payments.bank_account_id },
  )
  # Plantillas de invitación (backend D25/D26): el worker las usa y el api solo
  # mira si hay nombre para `clientChannel` de GET /v1/me. Mismo valor en los dos.
  invitation_template_env = var.payments == null ? {} : merge(
    var.payments.appointment_template == "" ? {} : { KAPSO_TEMPLATE_CITA = var.payments.appointment_template },
    var.payments.appointment_today_template == "" ? {} : { KAPSO_TEMPLATE_CITA_HOY = var.payments.appointment_today_template },
  )
  # Conexiones OAuth (ADR 0015). La llave pública no es secreta: solo permite cifrar.
  oauth_env = var.oauth == null ? {} : {
    OAUTH_GOOGLE_CLIENT_ID = var.oauth.client_id
    OAUTH_TOKEN_PUBLIC_KEY = var.oauth.token_public_key
  }
  # API v1 (backend docs/api/DECISIONS.md). API_V1 va siempre explícita; el resto
  # solo con on, porque con off el backend no lee ninguna.
  api_v1 = var.api_v1 == "on"
  # Cada proxy delante de la API agrega a X-Forwarded-For la IP de quien le
  # habló: CloudFront la del visitante y el ALB la de CloudFront (el WAF no es
  # proxy). Con 2 saltos la API toma la entrada que puso CloudFront; lo que el
  # cliente escriba a la izquierda nunca cuenta. Si el estado de foundation aún
  # no tiene el output, 1 es lo seguro: con dominio, 2 tomaría una entrada que
  # controla el cliente; sin dominio, 1 solo agrupa por IP de CloudFront.
  trust_proxy_hops = coalesce(var.trust_proxy_hops, try(local.foundation.trust_proxy_hops, 1))
  v1_common_env    = local.api_v1 && var.kapso_template_otp != "" ? { KAPSO_TEMPLATE_OTP = var.kapso_template_otp } : {}
  v1_api_env = local.api_v1 ? merge(local.v1_common_env, {
    APP_EVENTS_POLL_MS = tostring(var.app_events_poll_ms)
    }, length(var.api_cors_origins) == 0 ? {} : { API_CORS_ORIGINS = join(",", var.api_cors_origins) },
    # Entrar con correo, solo usuarios de prueba (backend D23). Solo el api la lee.
  length(var.test_login_users) == 0 ? {} : { TEST_LOGIN_USERS = jsonencode(var.test_login_users) }) : {}
  v1_worker_env = local.api_v1 ? merge(local.v1_common_env, {
    APP_PUSH_POLL_MS = tostring(var.app_push_poll_ms)
  }, var.kapso_template_ya_cayo == "" ? {} : { KAPSO_TEMPLATE_YA_CAYO = var.kapso_template_ya_cayo }) : {}

  common_env = merge(local.payments_env, local.oauth_env, {
    NODE_ENV                 = "production"
    TEMPLATE_TEST_MODE       = "live"
    BUSINESS_ID              = var.business_id
    BUSINESS_OPERATOR_PHONES = join(",", var.operator_phones)
    BUSINESS_PUBLIC_ORIGIN   = local.foundation.public_origin
    KAPSO_PHONE_NUMBER_ID    = var.kapso_phone_number_id
    BUSINESS_SIGNUP          = var.signup ? "on" : "off"
    API_V1                   = var.api_v1
    # El api lo lee para Me.canCharge; el worker, para decidir a qué cuenta cobra.
    BANK_ROUTING = var.bank_routing
    }, var.template_test == null ? {} : { KAPSO_TEST_TO = var.template_test.recipient },
    # Entrar con Google (backend D19): api y worker con el mismo valor.
    length(var.operator_emails) == 0 ? {} : { BUSINESS_OPERATOR_EMAILS = join(",", var.operator_emails) },
    # Tope de la demo (backend D36): el worker mide y topa; el api solo llena
    # Me.demo. Mismo valor en los dos; con 0 no se define (apagado).
    var.demo_budget_usd == 0 ? {} : merge(
      { DEMO_BUDGET_USD = tostring(var.demo_budget_usd) },
      length(var.demo_budget_exempt_operators) == 0 ? {} : { DEMO_BUDGET_EXEMPT_OPERATORS = join(",", var.demo_budget_exempt_operators) },
    ),
  )
  api_env = merge(local.common_env, local.v1_api_env, local.invitation_template_env, {
    API_PORT                   = "3000"
    BUSINESS_CHAT_PHONE        = var.business_chat_phone
    AUTH_EXCHANGE_PER_PEER     = "10"
    AUTH_EXCHANGE_PER_BUSINESS = "60"
    TRUST_PROXY_HOPS           = tostring(local.trust_proxy_hops)
    },
    # CLABE reservada de la plataforma (backend D22): solo el api la lee.
    var.platform_clabe_sha256 == "" ? {} : { PLATFORM_CLABE_SHA256 = var.platform_clabe_sha256 },
    length(var.platform_clabe_owner_emails) == 0 ? {} : { PLATFORM_CLABE_OWNER_EMAILS = join(",", var.platform_clabe_owner_emails) },
  )
  worker_env = merge(local.common_env, local.v1_worker_env, {
    TEMPLATE_POLL_MS  = "1000"
    BANK_REGISTRATION = var.bank_registration
    }, var.payments == null ? {} : {
    KAPSO_TEMPLATE_RECORDATORIO           = var.payments.reminder_template
    KAPSO_TEMPLATE_LANGUAGE               = var.payments.template_language
    PATIENT_FLOW                          = var.payments.patient_flow ? "on" : "off"
    KAPSO_TEMPLATE_CITA                   = var.payments.appointment_template
    KAPSO_TEMPLATE_CITA_RECORDATORIO      = var.payments.attendance_template
    KAPSO_TEMPLATE_CITA_HOY               = var.payments.appointment_today_template
    KAPSO_TEMPLATE_CITA_RECORDATORIO_HOY  = var.payments.attendance_today_template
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
    var.oauth == null ? {} : { OAUTH_GOOGLE_CLIENT_SECRET = "api-oauth-client-secret" },
    # Solo con v1: ECS no arranca una tarea que referencie un secreto sin valor.
    local.api_v1 ? { APP_OTP_SECRET = "api-app-otp-secret" } : {},
  local.api_v1 && var.app_rate_secret ? { APP_RATE_SECRET = "api-app-rate-secret" } : {})
  worker_secrets = merge({
    MONGO_URI     = "worker-mongo-uri"
    KAPSO_API_KEY = "kapso-api-key"
    }, var.payments == null ? {} : { PEY_API_KEY = "pey-api-key" },
    var.llm == null ? {} : { LLM_API_KEY = "llm-api-key" },
    var.oauth == null ? {} : {
      OAUTH_GOOGLE_CLIENT_SECRET = "worker-oauth-client-secret"
      OAUTH_TOKEN_PRIVATE_KEY    = "worker-oauth-token-key"
    },
    local.api_v1 ? { APP_OTP_SECRET = "worker-app-otp-secret" } : {},
  local.api_v1 && var.expo_access_token ? { EXPO_ACCESS_TOKEN = "worker-expo-access-token" } : {})
}
