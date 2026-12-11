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
    condition     = contains(local.permissions.api.INSERT, "oauth_requests") && !contains(local.permissions.api.INSERT, "assistant_plans") && !contains(keys(local.permissions.api), "REMOVE")
    error_message = "El panel emite solicitudes OAuth; nada más se agrega al API."
  }
}

run "reject_short_passwords" {
  command = plan
  variables {
    mongo_passwords = { api = "corta", worker = "otra-corta" }
  }
  expect_failures = [var.mongo_passwords]
}
