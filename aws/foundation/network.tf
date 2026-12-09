# Sin VPC propia ni NAT: los contenedores corren en la VPC por defecto con IP
# pública para salir a Kapso, pey y Atlas. Solo el ALB recibe tráfico.
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

resource "aws_security_group" "alb" {
  name        = "${var.name}-alb"
  description = "Entrada publica al balanceador: HTTPS con dominio o solo CloudFront"
  vpc_id      = data.aws_vpc.default.id
}

# Con dominio: solo HTTPS (443) desde internet. Sin dominio: solo HTTP (80)
# desde las IPs de origen de CloudFront, que es quien termina el HTTPS.
data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
}

resource "aws_vpc_security_group_ingress_rule" "alb" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = local.use_domain ? "0.0.0.0/0" : null
  prefix_list_id    = local.use_domain ? null : data.aws_ec2_managed_prefix_list.cloudfront.id
  ip_protocol       = "tcp"
  from_port         = local.use_domain ? 443 : 80
  to_port           = local.use_domain ? 443 : 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_api" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.api.id
  ip_protocol                  = "tcp"
  from_port                    = 3000
  to_port                      = 3000
}

resource "aws_security_group" "api" {
  name        = "${var.name}-api"
  description = "API: solo recibe del ALB"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "api_from_alb" {
  security_group_id            = aws_security_group.api.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 3000
  to_port                      = 3000
}

resource "aws_security_group" "worker" {
  name        = "${var.name}-worker"
  description = "Worker: sin entrada"
  vpc_id      = data.aws_vpc.default.id
}

# Salida mínima: 443 (Kapso, pey, LLM, ECR, Secrets Manager, logs) y 27017
# (Atlas). DNS y hora usan el resolvedor de la VPC, que no pasa por aquí.
locals {
  egress = {
    for pair in setproduct(["api", "worker"], [443, 27017]) :
    "${pair[0]}-${pair[1]}" => { group = pair[0], port = pair[1] }
  }
  runtime_groups = { api = aws_security_group.api.id, worker = aws_security_group.worker.id }
}

resource "aws_vpc_security_group_egress_rule" "runtime" {
  for_each          = local.egress
  security_group_id = local.runtime_groups[each.value.group]
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
}
