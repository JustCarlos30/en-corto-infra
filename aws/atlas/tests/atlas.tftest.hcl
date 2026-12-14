mock_provider "aws" {}
mock_provider "mongodbatlas" {}

override_data {
  target = data.terraform_remote_state.foundation
  values = {
    outputs = {
      runtime_config = { name = "encorto-test" }
      secret_arns = {
        api-mongo-uri    = "arn:aws:secretsmanager:us-east-2:123456789012:secret:encorto-test/api-mongo-uri-AbCdEf"
        worker-mongo-uri = "arn:aws:secretsmanager:us-east-2:123456789012:secret:encorto-test/worker-mongo-uri-AbCdEf"
      }
    }
  }
}

variables {
  state_bucket     = "test-state"
  atlas_project_id = "aaaaaaaaaaaaaaaaaaaaaaaa"
  mongo_passwords = {
    api    = "synthetic-api-password-only-for-mock-tests"
    worker = "synthetic-worker-password-only-for-mock-tests"
  }
}

run "free_tier_on_aws" {
  command = plan
  assert {
    condition     = mongodbatlas_advanced_cluster.test.replication_specs[0].region_configs[0].electable_specs.instance_size == "M0" && mongodbatlas_advanced_cluster.test.replication_specs[0].region_configs[0].backing_provider_name == "AWS"
    error_message = "La prueba usa M0 respaldado en AWS; no crear un tier de pago por defecto."
  }
}

run "least_privilege_users" {
  command = plan
  assert {
    condition     = alltrue([for role in values(local.permissions) : !contains(keys(role), "REMOVE")])
    error_message = "Ningún servicio borra documentos."
  }
  assert {
    condition     = aws_secretsmanager_secret_version.mongo["api"].secret_id != aws_secretsmanager_secret_version.mongo["worker"].secret_id
    error_message = "API y worker usan secretos y usuarios distintos."
  }
}

run "panel_minimal_grants" {
  command = plan
  assert {
    condition     = alltrue([for action in ["FIND", "UPDATE"] : contains(local.permissions.api[action], "business_memory")]) && !contains(local.permissions.api.INSERT, "business_memory")
    error_message = "El panel lee y olvida la memoria del negocio, pero solo el worker agrega hechos."
  }
  assert {
    condition     = contains(local.permissions.api.INSERT, "oauth_requests") && !contains(local.permissions.api.INSERT, "payment_charges") && !contains(local.permissions.api.UPDATE, "payment_charges") && !contains(keys(local.permissions.api), "REMOVE")
    error_message = "El panel emite solicitudes OAuth; el API nunca escribe cobros."
  }
}

run "api_v1_grants" {
  command = plan
  assert {
    condition     = alltrue([for c in ["app_sessions", "app_otp", "app_rate_limits", "app_devices", "app_notification_preferences", "chat_messages", "app_counters"] : alltrue([for a in ["FIND", "INSERT", "UPDATE"] : contains(local.permissions.api[a], c)])])
    error_message = "El API guarda sesiones, códigos, topes, dispositivos, preferencias y chat de la app."
  }
  assert {
    condition     = alltrue([for a in ["FIND", "INSERT"] : contains(local.permissions.api[a], "app_events") && contains(local.permissions.api[a], "app_charge_requests")]) && !contains(local.permissions.api.UPDATE, "app_events") && !contains(local.permissions.api.UPDATE, "app_charge_requests")
    error_message = "El API publica eventos y pide cancelaciones; solo el worker los reclama."
  }
  assert {
    condition     = alltrue([for a in ["FIND", "INSERT", "UPDATE"] : contains(local.permissions.api[a], "assistant_plans")]) && !contains(local.permissions.api.FIND, "assistant_conversations")
    error_message = "El API crea, aprueba y rechaza planes; no lee conversaciones del asistente."
  }
  assert {
    condition     = alltrue([for c in ["app_otp", "app_events", "app_devices", "app_charge_requests", "chat_messages"] : contains(local.permissions.worker.FIND, c) && contains(local.permissions.worker.UPDATE, c)]) && contains(local.permissions.worker.FIND, "app_sessions") && !contains(local.permissions.worker.UPDATE, "app_sessions") && !contains(local.permissions.worker.INSERT, "app_devices")
    error_message = "El worker manda códigos, reclama eventos y cancelaciones, invalida tokens y solo lee sesiones."
  }
}

run "web_login_minimal_grants" {
  command = plan
  assert {
    condition     = alltrue([for action in ["FIND", "INSERT", "UPDATE", "CREATE_INDEX", "CREATE_COLLECTION"] : contains(local.permissions.api[action], "web_login_requests") && contains(local.permissions.api[action], "web_identities")])
    error_message = "El API abre el viaje a Google y deja pendiente la vinculación."
  }
  assert {
    condition     = alltrue([for action in ["FIND", "UPDATE"] : contains(local.permissions.worker[action], "web_identities")]) && !contains(local.permissions.worker.INSERT, "web_identities")
    error_message = "El worker confirma, rechaza o desvincula; nunca crea identidades."
  }
  assert {
    condition     = contains(local.permissions.worker.INSERT, "web_login_requests") && !contains(local.permissions.worker.FIND, "web_login_requests") && !contains(local.permissions.worker.UPDATE, "web_login_requests")
    error_message = "El worker solo emite enlaces de vinculación; no los lee ni los canjea."
  }
  assert {
    condition     = alltrue([for service in values(local.permissions) : alltrue([for action in ["CREATE_INDEX", "CREATE_COLLECTION"] : contains(service[action], "web_login_requests") && contains(service[action], "web_identities")])])
    error_message = "Ambos servicios preparan los índices de las colecciones de login web."
  }
}

run "reject_short_passwords" {
  command = plan
  variables {
    mongo_passwords = { api = "corta", worker = "otra-corta" }
  }
  expect_failures = [var.mongo_passwords]
}
