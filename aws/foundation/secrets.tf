locals {
  # Solo contenedores de secretos. Los valores se cargan fuera de Terraform,
  # salvo las URIs de Mongo que escribe la capa atlas.
  secrets = toset([
    "api-mongo-uri",
    "worker-mongo-uri",
    "kapso-api-key",
    "kapso-webhook-secret",
    "pey-api-key",
    "pey-webhook-secret",
    "llm-api-key",
    # OAuth (ADR 0015): el client secret va en un contenedor por servicio y la
    # llave privada del sealed box solo en el worker; la API solo cifra.
    "api-oauth-client-secret",
    "worker-oauth-client-secret",
    "worker-oauth-token-key",
    # API v1 (backend docs/api/DECISIONS.md). APP_OTP_SECRET debe ser el MISMO
    # valor en api y worker (32+ bytes), pero cada servicio lo lee de su propio
    # contenedor, como el client secret de OAuth. La sal de los topes por IP
    # (APP_RATE_SECRET) es solo de la API y el token de Expo solo del worker.
    "api-app-otp-secret",
    "worker-app-otp-secret",
    "api-app-rate-secret",
    "worker-expo-access-token",
  ])
  # Cada servicio solo puede leer lo suyo.
  secret_access = {
    api    = ["api-mongo-uri", "kapso-webhook-secret", "pey-webhook-secret", "api-oauth-client-secret", "api-app-otp-secret", "api-app-rate-secret"]
    worker = ["worker-mongo-uri", "kapso-api-key", "pey-api-key", "llm-api-key", "worker-oauth-client-secret", "worker-oauth-token-key", "worker-app-otp-secret", "worker-expo-access-token"]
  }
}

resource "aws_secretsmanager_secret" "runtime" {
  for_each                = local.secrets
  name                    = "${var.name}/${each.value}"
  recovery_window_in_days = 7
  lifecycle {
    prevent_destroy = true
  }
}
