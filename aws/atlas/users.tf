locals {
  # Ambas identidades inicializan los índices al arrancar. En una base vacía,
  # crear un índice crea la colección, así que también necesitan
  # CREATE_COLLECTION sobre esas mismas colecciones. Los permisos de escritura
  # se limitan a las operaciones usadas por cada servicio.
  #
  # Panel web (ADR 0018, sección Panel): el API lee y olvida hechos de
  # business_memory (FIND + UPDATE; nunca INSERT: solo el worker agrega
  # hechos aprobados) y emite la solicitud OAuth de la sesión web (INSERT en
  # oauth_requests). Desconectar solo marca oauth_connections (UPDATE, que ya
  # tenía); la revocación la hace el worker, único con la llave privada.
  #
  # Entrar con Google (ADR 0020): el API abre y cierra el viaje a Google
  # (web_login_requests: INSERT + UPDATE) y deja pendiente la vinculación
  # (web_identities: INSERT + UPDATE para reemplazar la pendiente anterior).
  # El worker emite el enlace de «Vincular Google» (INSERT en
  # web_login_requests, sin leerlo) y confirma, rechaza o desvincula
  # (web_identities: FIND + UPDATE, nunca INSERT). Nadie borra: las
  # solicitudes y las vinculaciones terminadas se purgan por TTL.
  permissions = {
    api = {
      FIND              = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_patients", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "web_login_requests", "web_identities"]
      INSERT            = ["business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_events", "payment_patients", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities"]
      UPDATE            = ["business_auth_requests", "business_exchange_limits", "payment_patients", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "web_login_requests", "web_identities"]
      CREATE_INDEX      = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities"]
      CREATE_COLLECTION = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities"]
    }
    worker = {
      FIND              = ["tenant_template_jobs", "business_auth_requests", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_requests", "oauth_connections", "accounts", "patient_inbox", "web_identities"]
      INSERT            = ["tenant_template_jobs", "payment_charges", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_requests", "web_login_requests"]
      UPDATE            = ["tenant_template_jobs", "business_auth_requests", "operator_chat_commands", "payment_charges", "payment_events", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_connections", "accounts", "patient_inbox", "web_identities"]
      CREATE_INDEX      = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities"]
      CREATE_COLLECTION = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities"]
    }
  }
}

resource "mongodbatlas_custom_db_role" "runtime" {
  for_each   = local.permissions
  project_id = var.atlas_project_id
  role_name  = "${local.name}-${each.key}"
  dynamic "actions" {
    for_each = each.value
    content {
      action = actions.key
      dynamic "resources" {
        for_each = actions.value
        content {
          database_name   = "yacayo"
          collection_name = resources.value
        }
      }
    }
  }
}

resource "mongodbatlas_database_user" "runtime" {
  for_each            = toset(["api", "worker"])
  project_id          = var.atlas_project_id
  username            = "${local.name}-${each.key}"
  auth_database_name  = "admin"
  password_wo         = var.mongo_passwords[each.key]
  password_wo_version = var.credential_revision
  roles {
    role_name     = mongodbatlas_custom_db_role.runtime[each.key].role_name
    database_name = "admin"
  }
  scopes {
    name = mongodbatlas_advanced_cluster.test.name
    type = "CLUSTER"
  }
}
