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
  #
  # API v1 (app y dashboard, backend docs/api/DECISIONS.md): el API guarda
  # sesiones, códigos, topes por IP, dispositivos y preferencias de push
  # (app_*), el historial del chat (chat_messages) y publica eventos en el
  # outbox (app_events con su contador app_counters). Crea, aprueba y rechaza
  # planes (assistant_plans: FIND + INSERT + UPDATE) y pide cancelar cobros
  # en app_charge_requests (INSERT, sin UPDATE). Sigue sin INSERT ni UPDATE en
  # payment_charges: los borradores y las cancelaciones los escribe el worker
  # (D11). assistant_conversations solo para sus índices. El worker manda
  # los códigos (app_otp: FIND + UPDATE), revalida sesiones (app_sessions:
  # FIND), contesta el chat, reclama eventos para push e invalida tokens
  # (app_devices: UPDATE) y atiende las cancelaciones. Nadie borra: un
  # dispositivo quitado se marca y lo purga un índice TTL, como lo demás.
  #
  # App y web como único canal de la profesional (backend D16 a D18): el API
  # lee patient_inbox para medir la ventana de 24 h de «Mensaje» y guarda el
  # alma del equipo (business_soul: FIND + INSERT + UPDATE); el worker solo la
  # lee. El aviso único «la app está en…» lo escribe el worker
  # (operator_chat_pointers: INSERT + UPDATE). Las dos identidades abren esas
  # colecciones al arrancar, por eso ambas pueden crearlas e indexarlas.
  permissions = {
    api = {
      FIND              = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_patients", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "web_login_requests", "web_identities", "assistant_plans", "chat_messages", "app_sessions", "app_otp", "app_rate_limits", "app_events", "app_counters", "app_devices", "app_notification_preferences", "app_charge_requests", "patient_inbox", "business_soul"]
      INSERT            = ["business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_events", "payment_patients", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities", "assistant_plans", "chat_messages", "app_sessions", "app_otp", "app_rate_limits", "app_events", "app_counters", "app_devices", "app_notification_preferences", "app_charge_requests", "business_soul"]
      UPDATE            = ["business_auth_requests", "business_exchange_limits", "payment_patients", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "web_login_requests", "web_identities", "assistant_plans", "chat_messages", "app_sessions", "app_otp", "app_rate_limits", "app_counters", "app_devices", "app_notification_preferences", "business_soul"]
      CREATE_INDEX      = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities", "assistant_plans", "assistant_conversations", "chat_messages", "app_sessions", "app_otp", "app_rate_limits", "app_events", "app_counters", "app_devices", "app_notification_preferences", "app_charge_requests", "business_soul", "operator_chat_pointers"]
      CREATE_COLLECTION = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities", "assistant_plans", "assistant_conversations", "chat_messages", "app_sessions", "app_otp", "app_rate_limits", "app_events", "app_counters", "app_devices", "app_notification_preferences", "app_charge_requests", "business_soul", "operator_chat_pointers"]
    }
    worker = {
      FIND              = ["tenant_template_jobs", "business_auth_requests", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_requests", "oauth_connections", "accounts", "patient_inbox", "web_identities", "chat_messages", "app_sessions", "app_otp", "app_events", "app_counters", "app_devices", "app_notification_preferences", "app_charge_requests", "business_soul"]
      INSERT            = ["tenant_template_jobs", "payment_charges", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_requests", "web_login_requests", "chat_messages", "app_events", "app_counters", "operator_chat_pointers"]
      UPDATE            = ["tenant_template_jobs", "business_auth_requests", "operator_chat_commands", "payment_charges", "payment_events", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_connections", "accounts", "patient_inbox", "web_identities", "chat_messages", "app_otp", "app_events", "app_counters", "app_devices", "app_charge_requests", "operator_chat_pointers"]
      CREATE_INDEX      = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities", "chat_messages", "app_sessions", "app_otp", "app_rate_limits", "app_events", "app_counters", "app_devices", "app_notification_preferences", "app_charge_requests", "business_soul", "operator_chat_pointers"]
      CREATE_COLLECTION = ["tenant_template_jobs", "business_auth_requests", "business_exchange_limits", "operator_chat_commands", "tenant_test_replies", "payment_charges", "payment_events", "payment_patients", "assistant_plans", "assistant_conversations", "business_memory", "oauth_requests", "oauth_connections", "accounts", "accounts_daily", "patient_inbox", "web_login_requests", "web_identities", "chat_messages", "app_sessions", "app_otp", "app_rate_limits", "app_events", "app_counters", "app_devices", "app_notification_preferences", "app_charge_requests", "business_soul", "operator_chat_pointers"]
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
