# DebugLogManager access: the same resources as templates/access.yaml.
# Run it with credentials for the load balancer's account.

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = { source = "hashicorp/aws", version = ">= 5.0" }
  }
}

locals {
  use_mine   = var.listener_arn != ""
  create_one = !local.use_mine
  cidrs      = length(var.allowed_cidrs) > 0 ? var.allowed_cidrs : ["0.0.0.0/0"]
}

check "new_load_balancer_inputs" {
  assert {
    condition     = local.use_mine || (length(var.subnet_ids) >= 2 && var.certificate_arn != "")
    error_message = "Without listener_arn, give subnet_ids (two or more, in different Availability Zones) and certificate_arn."
  }
}

# ── Both: DebugLogManager as a target (HTTPS to its self-signed 443) ─────────

resource "aws_lb_target_group" "dlm" {
  name_prefix          = "dlm-"
  target_type          = "ip"
  protocol             = "HTTPS"
  port                 = 443
  vpc_id               = var.vpc_id
  deregistration_delay = 30

  health_check {
    protocol = "HTTPS"
    path     = "/health"
    matcher  = "200"
  }

  tags = { Name = "debuglogmanager" }

  lifecycle { create_before_destroy = true }
}

resource "aws_lb_target_group_attachment" "dlm" {
  target_group_arn = aws_lb_target_group.dlm.arn
  target_id        = var.dlm_ip
  port             = 443
  # AWS requires "all" for an IP outside the target group's VPC
  availability_zone = var.dlm_outside_this_vpc ? "all" : null
}

# ── Use my load balancer ─────────────────────────────────────────────────────

resource "aws_lb_listener_rule" "host" {
  count        = local.use_mine ? 1 : 0
  listener_arn = var.listener_arn
  priority     = var.rule_priority

  condition {
    host_header { values = [var.hostname] }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.dlm.arn
  }
}

resource "aws_lb_listener_certificate" "extra" {
  count           = local.use_mine && var.extra_certificate_arn != "" ? 1 : 0
  listener_arn    = var.listener_arn
  certificate_arn = var.extra_certificate_arn
}

resource "aws_vpc_security_group_egress_rule" "my_load_balancer_out" {
  count             = local.use_mine && var.load_balancer_security_group_id != "" ? 1 : 0
  security_group_id = var.load_balancer_security_group_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "${var.dlm_ip}/32"
  description       = "DebugLogManager"
}

# ── Or create one: internal, HTTPS only ──────────────────────────────────────

resource "aws_security_group" "alb" {
  count       = local.create_one ? 1 : 0
  name_prefix = "debuglogmanager-alb-"
  description = "DebugLogManager load balancer. HTTPS in; out only to DebugLogManager."
  vpc_id      = var.vpc_id
  tags        = { Name = "debuglogmanager-alb" }
}

resource "aws_vpc_security_group_ingress_rule" "alb_in" {
  for_each          = local.create_one ? toset(local.cidrs) : toset([])
  security_group_id = aws_security_group.alb[0].id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "alb_out" {
  count             = local.create_one ? 1 : 0
  security_group_id = aws_security_group.alb[0].id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "${var.dlm_ip}/32"
  description       = "DebugLogManager"
}

resource "aws_lb" "dlm" {
  count                      = local.create_one ? 1 : 0
  name_prefix                = "dlm-"
  load_balancer_type         = "application"
  internal                   = true
  subnets                    = var.subnet_ids
  security_groups            = [aws_security_group.alb[0].id]
  drop_invalid_header_fields = true
  tags                       = { Name = "debuglogmanager" }
}

resource "aws_lb_listener" "https" {
  count             = local.create_one ? 1 : 0
  load_balancer_arn = aws_lb.dlm[0].arn
  protocol          = "HTTPS"
  port              = 443
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.dlm.arn
  }
}
