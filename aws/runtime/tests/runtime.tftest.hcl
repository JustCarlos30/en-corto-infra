mock_provider "aws" {}

override_data {
  target = data.terraform_remote_state.foundation
  values = {
    outputs = {
      public_origin    = "https://api.encorto.example"
      trust_proxy_hops = 2
      image_repositories = {
        api    = "123456789012.dkr.ecr.us-east-2.amazonaws.com/encorto-test/api"
        worker = "123456789012.dkr.ecr.us-east-2.amazonaws.com/encorto-test/worker"
      }
      runtime_config = {
        region          = "us-east-2", name = "encorto-test"
        cluster_arn     = "arn:aws:ecs:us-east-2:123456789012:cluster/encorto-test"
        subnets         = ["subnet-aaaa", "subnet-bbbb"]
        security_groups = { api = "sg-api", worker = "sg-worker" }
        target_group    = "arn:aws:elasticloadbalancing:us-east-2:123456789012:targetgroup/encorto-test-api/abc"
        log_groups      = { api = "/ecs/encorto-test/api", worker = "/ecs/encorto-test/worker" }
        execution_roles = { api = "arn:aws:iam::123456789012:role/api", worker = "arn:aws:iam::123456789012:role/worker" }
      }
      secret_arns = {
        api-mongo-uri              = "arn:aws:secretsmanager:us-east-2:123456789012:secret:api-mongo"
        worker-mongo-uri           = "arn:aws:secretsmanager:us-east-2:123456789012:secret:worker-mongo"
        kapso-api-key              = "arn:aws:secretsmanager:us-east-2:123456789012:secret:kapso-key"
        kapso-webhook-secret       = "arn:aws:secretsmanager:us-east-2:123456789012:secret:kapso-webhook"
        pey-api-key                = "arn:aws:secretsmanager:us-east-2:123456789012:secret:pey-key"
        pey-webhook-secret         = "arn:aws:secretsmanager:us-east-2:123456789012:secret:pey-webhook"
        llm-api-key                = "arn:aws:secretsmanager:us-east-2:123456789012:secret:llm-key"
        api-oauth-client-secret    = "arn:aws:secretsmanager:us-east-2:123456789012:secret:api-oauth"
        worker-oauth-client-secret = "arn:aws:secretsmanager:us-east-2:123456789012:secret:worker-oauth"
        worker-oauth-token-key     = "arn:aws:secretsmanager:us-east-2:123456789012:secret:worker-oauth-key"
        api-app-otp-secret         = "arn:aws:secretsmanager:us-east-2:123456789012:secret:api-app-otp"
        worker-app-otp-secret      = "arn:aws:secretsmanager:us-east-2:123456789012:secret:worker-app-otp"
        api-app-rate-secret        = "arn:aws:secretsmanager:us-east-2:123456789012:secret:api-app-rate"
        worker-expo-access-token   = "arn:aws:secretsmanager:us-east-2:123456789012:secret:worker-expo"
      }
    }
  }
}

variables {
  state_bucket          = "test-state"
  business_id           = "consultorio"
  operator_phones       = ["525500000001"]
  kapso_phone_number_id = "1234"
  images = {
    api    = "123456789012.dkr.ecr.us-east-2.amazonaws.com/encorto-test/api@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    worker = "123456789012.dkr.ecr.us-east-2.amazonaws.com/encorto-test/worker@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  }
}

run "sandbox_secure_runtime" {
  command = plan
  assert {
    condition     = !contains(keys(local.worker_env), "KAPSO_TEST_TO")
    error_message = "El sandbox no debe habilitar envíos de plantillas."
  }
  assert {
    condition     = !contains(keys(local.api_secrets), "KAPSO_API_KEY") && !contains(keys(local.worker_secrets), "KAPSO_WEBHOOK_SECRET")
    error_message = "Las credenciales de Kapso deben estar separadas por servicio."
  }
  assert {
    condition     = local.api_env.BUSINESS_PUBLIC_ORIGIN == "https://api.encorto.example"
    error_message = "El origen de login y webhook es el dominio HTTPS de foundation."
  }
  assert {
    condition     = jsondecode(aws_ecs_task_definition.runtime["worker"].container_definitions)[0].readonlyRootFilesystem
    error_message = "Los contenedores corren con sistema de archivos de solo lectura."
  }
}

run "production_templates" {
  command = plan
  variables {
    template_test = { recipient = "525500000002", language = "es_MX", recordatorio = "recordatorio", confirmacion = "confirmacion" }
  }
  assert {
    condition     = contains(keys(local.worker_env), "KAPSO_TEMPLATE_CONFIRMACION")
    error_message = "La prueba real debe configurar ambas plantillas."
  }
}

run "pause_worker" {
  command = plan
  variables { worker_instances = 0 }
  assert {
    condition     = aws_ecs_service.worker.desired_count == 0
    error_message = "worker_instances = 0 pausa el procesamiento."
  }
}

run "reject_untrusted_image" {
  command = plan
  variables {
    images = { api = "docker.io/library/node:22", worker = "docker.io/library/node:22" }
  }
  expect_failures = [var.images]
}

run "reject_operator_as_patient" {
  command = plan
  variables {
    template_test = { recipient = "525500000001", language = "es_MX", recordatorio = "recordatorio", confirmacion = "confirmacion" }
  }
  expect_failures = [var.template_test]
}

run "payments_credentials_separated" {
  command = plan
  variables {
    payments = { api_key_id = "01AAAAAAAAAAAAAAAAAAAAAAAA", bank_account_id = "01BBBBBBBBBBBBBBBBBBBBBBBB", reminder_template = "recordatorio" }
    llm      = { model = "configured-model" }
  }
  assert {
    condition     = contains(keys(local.api_secrets), "PEY_WEBHOOK_SECRET") && !contains(keys(local.api_secrets), "PEY_API_KEY") && !contains(keys(local.worker_secrets), "PEY_WEBHOOK_SECRET") && contains(keys(local.worker_secrets), "LLM_API_KEY")
    error_message = "API verifica firmas; solo worker puede crear cobros o llamar al modelo."
  }
}

run "payments_without_pey_ids" {
  command = plan
  variables {
    payments = {}
    llm      = { model = "claude-haiku-5-5" }
  }
  assert {
    condition     = length(local.payments_env) == 1 && local.payments_env.PAYMENTS_ENABLED == "1" && contains(keys(local.worker_secrets), "PEY_API_KEY")
    error_message = "Sin IDs, pey usa la cuenta ligada: no se definen variables vacías."
  }
}

run "reject_malformed_pey_id" {
  command = plan
  variables {
    payments = { bank_account_id = "no-es-un-id" }
  }
  expect_failures = [var.payments]
}

run "oauth_api_only_encrypts" {
  command = plan
  variables {
    oauth = { client_id = "123-abc.apps.googleusercontent.com", token_public_key = "MCowBQYDK2VuAyEAAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=" }
  }
  assert {
    condition     = !contains(keys(local.api_secrets), "OAUTH_TOKEN_PRIVATE_KEY") && contains(keys(local.worker_secrets), "OAUTH_TOKEN_PRIVATE_KEY")
    error_message = "Solo el worker descifra refresh tokens; la API solo cifra con la llave pública."
  }
  assert {
    condition     = local.api_secrets.OAUTH_GOOGLE_CLIENT_SECRET != local.worker_secrets.OAUTH_GOOGLE_CLIENT_SECRET
    error_message = "Cada servicio lee el client secret de su propio contenedor."
  }
  assert {
    condition     = local.api_env.OAUTH_TOKEN_PUBLIC_KEY == local.worker_env.OAUTH_TOKEN_PUBLIC_KEY
    error_message = "API y worker usan la misma llave pública."
  }
}

run "oauth_off_by_default" {
  command = plan
  assert {
    condition     = !contains(keys(local.api_env), "OAUTH_GOOGLE_CLIENT_ID") && !contains(keys(local.worker_secrets), "OAUTH_TOKEN_PRIVATE_KEY")
    error_message = "Sin var.oauth no se configuran conexiones."
  }
}

run "reject_foreign_oauth_client" {
  command = plan
  variables {
    oauth = { client_id = "evil.example.com", token_public_key = "MCowBQYDK2VuAyEAAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=" }
  }
  expect_failures = [var.oauth]
}

run "api_v1_off_by_default" {
  command = plan
  assert {
    condition     = local.api_env.API_V1 == "off" && local.worker_env.API_V1 == "off"
    error_message = "La API v1 queda apagada (explícita) hasta encenderla."
  }
  assert {
    condition     = !contains(keys(local.api_secrets), "APP_OTP_SECRET") && !contains(keys(local.worker_secrets), "APP_OTP_SECRET") && !contains(keys(local.worker_secrets), "EXPO_ACCESS_TOKEN")
    error_message = "Apagada, ninguna tarea referencia los secretos de v1 (pueden no tener valor aún)."
  }
  assert {
    condition     = !contains(keys(local.api_env), "APP_EVENTS_POLL_MS") && !contains(keys(local.api_env), "API_CORS_ORIGINS")
    error_message = "Apagada, no se definen variables que el backend no lee."
  }
  assert {
    condition     = local.worker_env.BANK_REGISTRATION == "off" && local.worker_env.BANK_ROUTING == "off" && local.api_env.BANK_ROUTING == "off"
    error_message = "El registro y el ruteo de CLABE quedan apagados por omisión."
  }
  assert {
    condition     = local.api_env.TRUST_PROXY_HOPS == "2"
    error_message = "Sin dominio la API confía en CloudFront + ALB (output de foundation)."
  }
}

run "api_v1_on" {
  command = plan
  variables {
    api_v1                 = "on"
    kapso_template_otp     = "codigo_app"
    kapso_template_ya_cayo = "ya_cayo"
  }
  assert {
    condition     = local.api_secrets.APP_OTP_SECRET == "api-app-otp-secret" && local.worker_secrets.APP_OTP_SECRET == "worker-app-otp-secret"
    error_message = "API y worker leen el secreto del código, cada uno de su propio contenedor."
  }
  assert {
    condition     = local.api_secrets.APP_RATE_SECRET == "api-app-rate-secret" && !contains(keys(local.worker_secrets), "APP_RATE_SECRET")
    error_message = "La sal de los topes por IP es solo de la API."
  }
  assert {
    condition     = !contains(keys(local.worker_secrets), "EXPO_ACCESS_TOKEN") && !contains(keys(local.api_secrets), "EXPO_ACCESS_TOKEN")
    error_message = "Sin expo_access_token no se referencia el token de Expo."
  }
  assert {
    condition     = local.api_env.KAPSO_TEMPLATE_OTP == "codigo_app" && local.worker_env.KAPSO_TEMPLATE_OTP == "codigo_app" && local.worker_env.KAPSO_TEMPLATE_YA_CAYO == "ya_cayo" && !contains(keys(local.api_env), "KAPSO_TEMPLATE_YA_CAYO")
    error_message = "La plantilla del código va a ambos; «¡Ya cayó!» solo al worker."
  }
  assert {
    condition     = local.api_env.APP_EVENTS_POLL_MS == "1000" && local.worker_env.APP_PUSH_POLL_MS == "2000" && !contains(keys(local.api_env), "API_CORS_ORIGINS")
    error_message = "Sondeos por omisión y sin CORS: el dashboard es del mismo origen y la app es nativa."
  }
  assert {
    condition = anytrue([
      for s in jsondecode(aws_ecs_task_definition.runtime["api"].container_definitions)[0].secrets :
      s.name == "APP_OTP_SECRET" && s.valueFrom == "arn:aws:secretsmanager:us-east-2:123456789012:secret:api-app-otp"
    ])
    error_message = "El secreto llega a la tarea como referencia a Secrets Manager, nunca como valor."
  }
}

run "api_v1_optional_secrets" {
  command = plan
  variables {
    api_v1            = "on"
    app_rate_secret   = false
    expo_access_token = true
    api_cors_origins  = ["https://panel.encorto.example"]
    trust_proxy_hops  = 1
  }
  assert {
    condition     = !contains(keys(local.api_secrets), "APP_RATE_SECRET") && local.worker_secrets.EXPO_ACCESS_TOKEN == "worker-expo-access-token"
    error_message = "Los secretos opcionales siguen a sus banderas."
  }
  assert {
    condition     = local.api_env.API_CORS_ORIGINS == "https://panel.encorto.example" && local.api_env.TRUST_PROXY_HOPS == "1"
    error_message = "CORS y saltos explícitos ganan sobre los valores por omisión."
  }
}

run "reject_unknown_api_v1" {
  command = plan
  variables { api_v1 = "true" }
  expect_failures = [var.api_v1]
}

run "reject_insecure_cors_origin" {
  command = plan
  variables { api_cors_origins = ["http://panel.encorto.example", "https://x.example/ruta"] }
  expect_failures = [var.api_cors_origins]
}

run "reject_pey_bank_registration_without_payments" {
  command = plan
  variables { bank_registration = "pey" }
  expect_failures = [var.bank_registration]
}

run "reject_bank_routing_without_registration" {
  command = plan
  variables { bank_routing = "on" }
  expect_failures = [var.bank_routing]
}

run "reject_too_many_proxy_hops" {
  command = plan
  variables { trust_proxy_hops = 6 }
  expect_failures = [var.trust_proxy_hops]
}

run "platform_clabe_off_by_default" {
  command = plan
  assert {
    condition     = !contains(keys(local.api_env), "PLATFORM_CLABE_SHA256") && !contains(keys(local.api_env), "PLATFORM_CLABE_OWNER_EMAILS")
    error_message = "Sin CLABE reservada no se definen sus variables."
  }
}

run "platform_clabe_only_api" {
  command = plan
  variables {
    platform_clabe_sha256       = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    platform_clabe_owner_emails = ["duena@example.com", "otra@example.com"]
  }
  assert {
    condition     = local.api_env.PLATFORM_CLABE_SHA256 == "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef" && local.api_env.PLATFORM_CLABE_OWNER_EMAILS == "duena@example.com,otra@example.com"
    error_message = "El api recibe el hash y los correos de la CLABE reservada (backend D22)."
  }
  assert {
    condition     = !contains(keys(local.worker_env), "PLATFORM_CLABE_SHA256") && !contains(keys(local.worker_env), "PLATFORM_CLABE_OWNER_EMAILS")
    error_message = "El worker no lee la CLABE reservada."
  }
}

run "reject_malformed_platform_clabe_sha256" {
  command = plan
  variables { platform_clabe_sha256 = "0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF" }
  expect_failures = [var.platform_clabe_sha256]
}

run "reject_plain_clabe_as_sha256" {
  command = plan
  variables { platform_clabe_sha256 = "012180000000000772" }
  expect_failures = [var.platform_clabe_sha256]
}

run "reject_bad_platform_clabe_owner_emails" {
  command = plan
  variables { platform_clabe_owner_emails = ["Duena@Example.com"] }
  expect_failures = [var.platform_clabe_owner_emails]
}

run "reject_too_many_platform_clabe_owner_emails" {
  command = plan
  variables { platform_clabe_owner_emails = ["a@example.com", "b@example.com", "c@example.com", "d@example.com", "e@example.com"] }
  expect_failures = [var.platform_clabe_owner_emails]
}

run "test_login_users_off_by_default" {
  command = plan
  variables { api_v1 = "on" }
  assert {
    condition     = !contains(keys(local.api_env), "TEST_LOGIN_USERS") && !contains(keys(local.worker_env), "TEST_LOGIN_USERS")
    error_message = "Sin usuarios de prueba no se define TEST_LOGIN_USERS (entrar con correo apagado)."
  }
}

run "test_login_users_api_only" {
  command = plan
  variables {
    api_v1 = "on"
    test_login_users = [
      { email = "jurado@example.com", hash = "scrypt$32768$8$1$AAAAAAAAAAAAAAAAAAAAAA==$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" },
    ]
  }
  assert {
    condition     = nonsensitive(jsondecode(local.api_env.TEST_LOGIN_USERS)[0].email == "jurado@example.com" && startswith(jsondecode(local.api_env.TEST_LOGIN_USERS)[0].hash, "scrypt$"))
    error_message = "La API recibe los usuarios de prueba como JSON [{ email, hash }]."
  }
  assert {
    condition     = !contains(keys(local.worker_env), "TEST_LOGIN_USERS")
    error_message = "El worker no lee TEST_LOGIN_USERS."
  }
}

run "test_login_users_need_api_v1" {
  command = plan
  variables {
    test_login_users = [
      { email = "jurado@example.com", hash = "scrypt$32768$8$1$AAAAAAAAAAAAAAAAAAAAAA==$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" },
    ]
  }
  assert {
    condition     = !contains(keys(local.api_env), "TEST_LOGIN_USERS")
    error_message = "Con api_v1 = off el backend no lee TEST_LOGIN_USERS: no se define."
  }
}

run "reject_plaintext_test_login" {
  command = plan
  variables {
    test_login_users = [{ email = "jurado@example.com", hash = "contraseña-en-claro" }]
  }
  expect_failures = [var.test_login_users]
}

run "reject_uppercase_test_login_email" {
  command = plan
  variables {
    test_login_users = [{ email = "Jurado@example.com", hash = "scrypt$32768$8$1$AAAA$AAAA" }]
  }
  expect_failures = [var.test_login_users]
}

run "reject_too_many_test_login_users" {
  command = plan
  variables {
    test_login_users = [for n in range(6) : { email = "jurado${n}@example.com", hash = "scrypt$32768$8$1$AAAA$AAAA" }]
  }
  expect_failures = [var.test_login_users]
}

run "invitation_templates_reach_api_and_worker" {
  command = plan
  variables {
    payments = { appointment_today_template = "confirmacion_cita", attendance_today_template = "recordatorio_confirmacion" }
  }
  assert {
    condition     = local.api_env.KAPSO_TEMPLATE_CITA_HOY == "confirmacion_cita" && local.worker_env.KAPSO_TEMPLATE_CITA_HOY == "confirmacion_cita" && local.worker_env.KAPSO_TEMPLATE_CITA_RECORDATORIO_HOY == "recordatorio_confirmacion" && !contains(keys(local.api_env), "KAPSO_TEMPLATE_CITA") && !contains(keys(local.api_env), "KAPSO_TEMPLATE_CITA_RECORDATORIO_HOY")
    error_message = "La plantilla de hoy llega a api y worker con el mismo valor; el api no recibe nombres vacíos ni recordatorios."
  }
}

run "reject_invalid_today_template" {
  command = plan
  variables {
    payments = { appointment_today_template = "Confirmación Cita" }
  }
  expect_failures = [var.payments]
}

run "demo_budget_off_by_default" {
  command = plan
  assert {
    condition     = !contains(keys(local.api_env), "DEMO_BUDGET_USD") && !contains(keys(local.worker_env), "DEMO_BUDGET_USD") && !contains(keys(local.worker_env), "DEMO_BUDGET_EXEMPT_OPERATORS")
    error_message = "Sin demo_budget_usd el tope de la demo queda apagado: no se define nada."
  }
}

run "demo_budget_on" {
  command = plan
  variables {
    demo_budget_usd              = 4
    demo_budget_exempt_operators = ["op-a", "op-b"]
  }
  assert {
    condition     = local.api_env.DEMO_BUDGET_USD == "4" && local.worker_env.DEMO_BUDGET_USD == "4"
    error_message = "El tope va igual al api y al worker."
  }
  assert {
    condition     = local.api_env.DEMO_BUDGET_EXEMPT_OPERATORS == "op-a,op-b" && local.worker_env.DEMO_BUDGET_EXEMPT_OPERATORS == "op-a,op-b"
    error_message = "Las exentas van separadas por coma a los dos."
  }
}

run "demo_budget_decimal" {
  command = plan
  variables { demo_budget_usd = 3.5 }
  assert {
    condition     = local.worker_env.DEMO_BUDGET_USD == "3.5" && !contains(keys(local.worker_env), "DEMO_BUDGET_EXEMPT_OPERATORS")
    error_message = "Acepta decimales y sin exentas no define la lista."
  }
}

run "reject_negative_demo_budget" {
  command = plan
  variables { demo_budget_usd = -1 }
  expect_failures = [var.demo_budget_usd]
}

run "reject_bad_demo_exempt_operator" {
  command = plan
  variables { demo_budget_exempt_operators = ["con espacio"] }
  expect_failures = [var.demo_budget_exempt_operators]
}
