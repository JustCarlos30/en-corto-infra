resource "aws_lb" "api" {
  name               = "${var.name}-api"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.alb.id]
  subnets            = data.aws_subnets.default.ids
  # SSE de /v1/events: el servidor manda un ping cada 25 s; 75 s deja margen y
  # supera el keepalive de CloudFront hacia el origen (30 s).
  idle_timeout               = 75
  drop_invalid_header_fields = true
  desync_mitigation_mode     = "strictest"
}

resource "aws_lb_target_group" "api" {
  name                 = "${var.name}-api"
  port                 = 3000
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = data.aws_vpc.default.id
  deregistration_delay = 15
  # Chequeo del balanceador para enrutar solo a tareas sanas; no es una alarma.
  # Cada 10 s y 2 sanos: una tarea nueva recibe tráfico en ~20 s, no en ~60 s.
  health_check {
    path                = "/health"
    matcher             = "200"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

locals {
  # Rutas públicas de la API. Lo demás (laboratorio preview, rutas inventadas)
  # recibe 404 en el balanceador sin llegar a la aplicación.
  public_paths = {
    # Vincular Google (enlace de un uso desde WhatsApp) y el estilo del portal.
    access = ["/vincular", "/vincular.js", "/portal.css", "/health"]
    # Entrar con Google (ADR 0020) y la sesión web; ya no hay /acceso.
    auth = ["/auth/me", "/auth/logout", "/login/start", "/login/callback"]
    # Panel web de pacientes y agenda; /panel/api/* exige la sesión de la operadora.
    panel = ["/panel", "/panel.js", "/panel.css", "/panel/api/*"]
    # Conexiones OAuth de solo lectura (ADR 0015); exigen la sesión de la operadora.
    oauth = ["/conectar", "/conectar.js", "/oauth/start", "/oauth/callback"]
    # API v1 de la app móvil y el dashboard (backend docs/api/DECISIONS.md).
    # Con API_V1=off la app responde 404 en /v1.
    v1 = ["/v1/*"]
    # El alta es solo por chat (ADR 0017): no hay rutas /alta.
    webhooks = ["/webhooks/kapso", "/webhooks/pey"]
  }
  # Prioridad fija por regla: el ALB no admite dos reglas con la misma
  # prioridad ni por un instante, así que derivarla del orden alfabético
  # rompía el apply al agregar una ruta (v1 tomó la 14 de webhooks). Una ruta
  # nueva toma un número libre; nunca se reordenan las existentes.
  rule_priority = {
    access   = 10
    auth     = 11
    oauth    = 12
    panel    = 13
    webhooks = 14
    v1       = 16
  }
}

# Sin dominio, solo CloudFront conoce esta cabecera: una petición que llegue
# al ALB por otro camino no coincide con ninguna regla y recibe 404.
resource "random_password" "origin_verify" {
  length  = 48
  special = false
}

resource "aws_lb_listener" "public" {
  load_balancer_arn = aws_lb.api.arn
  port              = local.use_domain ? 443 : 80
  protocol          = local.use_domain ? "HTTPS" : "HTTP"
  ssl_policy        = local.use_domain ? "ELBSecurityPolicy-TLS13-1-2-2021-06" : null
  certificate_arn   = local.use_domain ? aws_acm_certificate_validation.api[0].certificate_arn : null
  # Solo HTTPS, también en visitas futuras (sin dominio lo envía CloudFront).
  routing_http_response_strict_transport_security_header_value = local.use_domain ? "max-age=31536000; includeSubDomains" : null
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "No encontrado"
      status_code  = "404"
    }
  }
}

resource "aws_lb_listener_rule" "public" {
  for_each     = local.public_paths
  listener_arn = aws_lb_listener.public.arn
  priority     = local.rule_priority[each.key]
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
  condition {
    path_pattern {
      values = each.value
    }
  }
  dynamic "condition" {
    for_each = local.use_domain ? [] : [1]
    content {
      http_header {
        http_header_name = "x-origin-verify"
        values           = [random_password.origin_verify.result]
      }
    }
  }
}
