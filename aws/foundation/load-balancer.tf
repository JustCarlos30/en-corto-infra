resource "aws_lb" "api" {
  name                       = "${var.name}-api"
  load_balancer_type         = "application"
  internal                   = false
  security_groups            = [aws_security_group.alb.id]
  subnets                    = data.aws_subnets.default.ids
  idle_timeout               = 30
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
  health_check {
    path                = "/health"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

locals {
  # Rutas públicas de la API. Lo demás (laboratorio preview, rutas inventadas)
  # recibe 404 en el balanceador sin llegar a la aplicación.
  public_paths = {
    access   = ["/acceso", "/acceso.js", "/acceso.css", "/health"]
    auth     = ["/auth/exchange", "/auth/me", "/auth/logout"]
    webhooks = ["/webhooks/kapso", "/webhooks/pey"]
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.api.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.api.certificate_arn
  # Solo HTTPS, también en visitas futuras.
  routing_http_response_strict_transport_security_header_value = "max-age=31536000; includeSubDomains"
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
  listener_arn = aws_lb_listener.https.arn
  priority     = index(keys(local.public_paths), each.key) + 10
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
  condition {
    path_pattern {
      values = each.value
    }
  }
}
