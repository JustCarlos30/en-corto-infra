mock_provider "aws" {}

override_data {
  target = data.terraform_remote_state.foundation
  values = {
    outputs = {
      public_origin = "https://api.encorto.example"
      image_repositories = {
        api    = "123456789012.dkr.ecr.us-east-1.amazonaws.com/encorto-test/api"
        worker = "123456789012.dkr.ecr.us-east-1.amazonaws.com/encorto-test/worker"
      }
      runtime_config = {
        region          = "us-east-1", name = "encorto-test"
        cluster_arn     = "arn:aws:ecs:us-east-1:123456789012:cluster/encorto-test"
        subnets         = ["subnet-aaaa", "subnet-bbbb"]
        security_groups = { api = "sg-api", worker = "sg-worker" }
        target_group    = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/encorto-test-api/abc"
        log_groups      = { api = "/ecs/encorto-test/api", worker = "/ecs/encorto-test/worker" }
        execution_roles = { api = "arn:aws:iam::123456789012:role/api", worker = "arn:aws:iam::123456789012:role/worker" }
      }
      secret_arns = {
        api-mongo-uri        = "arn:aws:secretsmanager:us-east-1:123456789012:secret:api-mongo"
        worker-mongo-uri     = "arn:aws:secretsmanager:us-east-1:123456789012:secret:worker-mongo"
        kapso-api-key        = "arn:aws:secretsmanager:us-east-1:123456789012:secret:kapso-key"
        kapso-webhook-secret = "arn:aws:secretsmanager:us-east-1:123456789012:secret:kapso-webhook"
        pey-api-key          = "arn:aws:secretsmanager:us-east-1:123456789012:secret:pey-key"
        pey-webhook-secret   = "arn:aws:secretsmanager:us-east-1:123456789012:secret:pey-webhook"
        llm-api-key          = "arn:aws:secretsmanager:us-east-1:123456789012:secret:llm-key"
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
    api    = "123456789012.dkr.ecr.us-east-1.amazonaws.com/encorto-test/api@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    worker = "123456789012.dkr.ecr.us-east-1.amazonaws.com/encorto-test/worker@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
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
    llm      = { model = "configured-model", audio_model = "configured-audio" }
  }
  assert {
    condition     = contains(keys(local.api_secrets), "PEY_WEBHOOK_SECRET") && !contains(keys(local.api_secrets), "PEY_API_KEY") && !contains(keys(local.worker_secrets), "PEY_WEBHOOK_SECRET") && contains(keys(local.worker_secrets), "LLM_API_KEY")
    error_message = "API verifica firmas; solo worker puede crear cobros o llamar al modelo."
  }
}
