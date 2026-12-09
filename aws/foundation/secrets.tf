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
  ])
  # Cada servicio solo puede leer lo suyo.
  secret_access = {
    api    = ["api-mongo-uri", "kapso-webhook-secret", "pey-webhook-secret", "api-oauth-client-secret"]
    worker = ["worker-mongo-uri", "kapso-api-key", "pey-api-key", "llm-api-key", "worker-oauth-client-secret", "worker-oauth-token-key"]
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
