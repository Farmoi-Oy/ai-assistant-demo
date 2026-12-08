# CloudFront, the public load balancer behind it, and the internal one in front of the agent.
#
# Public: CloudFront serves https, on its own *.cloudfront.net name or on the customer's
# public_hostname, and forwards to the public load balancer over http. The load balancer admits only
# CloudFront's addresses and only requests carrying the distribution's secret header. /api goes to
# the platform service, everything else to the web host (which includes /embed and /proxy). The
# agent service has no route here.
# Internal: the agent service (and the demo identity endpoint), reachable only from the platform
# and agent security groups. Without agent_hostname it is plain http on the load balancer's own
# name: the bearer token crosses the VPC unencrypted, and no domain is needed. With agent_hostname it
# is https on that name, with the customer's certificate (agent_certificate_arn) or a free ACM one
# validated through DNS. DNS is the customer's, wherever they keep it: no Route 53 here. The
# `dns_records` output lists what to create.

variable "name" { type = string }
variable "vpc_id" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "private_subnet_ids" { type = list(string) }
variable "alb_public_sg_id" { type = string }
variable "alb_internal_sg_id" { type = string }
variable "agent_hostname" { type = string }
variable "agent_certificate_arn" { type = string }
variable "public_hostname" { type = string }
variable "public_certificate_arn" { type = string }
variable "allowed_cidrs" { type = list(string) }
variable "price_class" { type = string }
variable "mock_identity" { type = bool }

locals {
  open_to_all = contains(var.allowed_cidrs, "0.0.0.0/0")
  custom_name = var.public_hostname != ""
  agent_https = var.agent_hostname != ""
  create_cert = local.agent_https && var.agent_certificate_arn == ""
}

# ---------- Certificate of the agent hop ----------

resource "aws_acm_certificate" "agent" {
  count             = local.create_cert ? 1 : 0
  domain_name       = var.agent_hostname
  validation_method = "DNS"
  lifecycle { create_before_destroy = true }
}

# Waits until the validation record exists at the customer's DNS (scripts/up.sh prints it first).
resource "aws_acm_certificate_validation" "agent" {
  count           = local.create_cert ? 1 : 0
  certificate_arn = aws_acm_certificate.agent[0].arn
  timeouts { create = "2h" }
}

locals {
  agent_certificate_arn = local.create_cert ? aws_acm_certificate_validation.agent[0].certificate_arn : var.agent_certificate_arn
  internal_root         = local.agent_https ? "https://${var.agent_hostname}" : "http://${aws_lb.internal.dns_name}"
}

# ---------- Target groups ----------

locals {
  target_groups = merge(
    {
      platform = { port = 8000, health = "/api/v1/health" }
      web      = { port = 3000, health = "/embed" }
      agent    = { port = 8000, health = "/agent/v1/health" }
    },
    var.mock_identity ? { identity = { port = 8000, health = "/health" } } : {}
  )
}

resource "aws_lb_target_group" "this" {
  for_each             = local.target_groups
  name_prefix          = substr(each.key, 0, 6)
  vpc_id               = var.vpc_id
  port                 = each.value.port
  protocol             = "HTTP"
  target_type          = "ip"
  deregistration_delay = 30

  health_check {
    path                = each.value.health
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 15
    timeout             = 5
  }
  lifecycle { create_before_destroy = true }
}

# ---------- Public load balancer, reached only through CloudFront ----------

# The security group admits CloudFront's addresses; this header proves the request came through
# this distribution and not another customer's.
resource "random_password" "origin" {
  length  = 32
  special = false
}

locals {
  origin_header = "X-Origin-Verify"
}

resource "aws_lb" "public" {
  name               = "${var.name}-public"
  load_balancer_type = "application"
  subnets            = var.public_subnet_ids
  security_groups    = [var.alb_public_sg_id]
  idle_timeout       = 120
}

resource "aws_lb_listener" "public_http" {
  load_balancer_arn = aws_lb.public.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "forbidden"
      status_code  = "403"
    }
  }
}

resource "aws_lb_listener_rule" "public" {
  for_each     = { api = { priority = 10, paths = ["/api/*"], to = "platform" }, web = { priority = 20, paths = ["/*"], to = "web" } }
  listener_arn = aws_lb_listener.public_http.arn
  priority     = each.value.priority
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this[each.value.to].arn
  }
  condition {
    path_pattern { values = each.value.paths }
  }
  condition {
    http_header {
      http_header_name = local.origin_header
      values           = [random_password.origin.result]
    }
  }
}

# ---------- CloudFront ----------

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

# Every viewer header (the bearer token included, which CloudFront forwards only when nothing is
# cached), query string and cookie, but the load balancer's own Host.
data "aws_cloudfront_origin_request_policy" "all_viewer" {
  name = "Managed-AllViewerExceptHostHeader"
}

# CloudFront has no address allowlist without WAF, so allowed_cidrs is checked at the edge.
resource "aws_cloudfront_function" "allow" {
  count   = local.open_to_all ? 0 : 1
  name    = "${var.name}-allowed-cidrs"
  runtime = "cloudfront-js-2.0"
  comment = "Refuses viewers outside allowed_cidrs"
  publish = true
  code    = templatefile("${path.module}/allowed-cidrs.js", { cidrs = jsonencode(var.allowed_cidrs) })
}

resource "aws_cloudfront_distribution" "this" {
  enabled     = true
  comment     = var.name
  aliases     = local.custom_name ? [var.public_hostname] : []
  price_class = var.price_class
  # The allowlist is IPv4 only, so a restricted stack takes IPv4 viewers only.
  is_ipv6_enabled = local.open_to_all
  http_version    = "http2and3"

  origin {
    origin_id   = "alb"
    domain_name = aws_lb.public.dns_name
    custom_origin_config {
      http_port                = 80
      https_port               = 443
      origin_protocol_policy   = "http-only"
      origin_ssl_protocols     = ["TLSv1.2"]
      origin_read_timeout      = 60
      origin_keepalive_timeout = 60
    }
    custom_header {
      name  = local.origin_header
      value = random_password.origin.result
    }
  }

  default_cache_behavior {
    target_origin_id         = "alb"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    cache_policy_id          = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer.id

    dynamic "function_association" {
      for_each = aws_cloudfront_function.allow
      content {
        event_type   = "viewer-request"
        function_arn = function_association.value.arn
      }
    }
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  viewer_certificate {
    cloudfront_default_certificate = !local.custom_name
    acm_certificate_arn            = local.custom_name ? var.public_certificate_arn : null
    ssl_support_method             = local.custom_name ? "sni-only" : null
    minimum_protocol_version       = local.custom_name ? "TLSv1.2_2021" : "TLSv1"
  }
}

# ---------- Internal load balancer ----------

resource "aws_lb" "internal" {
  name               = "${var.name}-internal"
  load_balancer_type = "application"
  internal           = true
  subnets            = var.private_subnet_ids
  security_groups    = [var.alb_internal_sg_id]
  idle_timeout       = 120
}

resource "aws_lb_listener" "internal" {
  load_balancer_arn = aws_lb.internal.arn
  port              = local.agent_https ? 443 : 80
  protocol          = local.agent_https ? "HTTPS" : "HTTP"
  ssl_policy        = local.agent_https ? "ELBSecurityPolicy-TLS13-1-2-2021-06" : null
  certificate_arn   = local.agent_https ? local.agent_certificate_arn : null
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "not found"
      status_code  = "404"
    }
  }
}

resource "aws_lb_listener_rule" "agent" {
  listener_arn = aws_lb_listener.internal.arn
  priority     = 10
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this["agent"].arn
  }
  condition {
    path_pattern { values = ["/agent/*"] }
  }
}

resource "aws_lb_listener_rule" "identity" {
  count        = var.mock_identity ? 1 : 0
  listener_arn = aws_lb_listener.internal.arn
  priority     = 20
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this["identity"].arn
  }
  condition {
    path_pattern { values = ["/identity", "/identity/*"] }
  }
}

locals {
  public_name = local.custom_name ? var.public_hostname : aws_cloudfront_distribution.this.domain_name
}

output "target_group_arns" { value = { for k, tg in aws_lb_target_group.this : k => tg.arn } }
output "agent_url" { value = "${local.internal_root}/agent/v1" }
output "identity_url" { value = "${local.internal_root}/identity" }
output "public_url" { value = "https://${local.public_name}" }
output "load_balancer_arns" { value = [aws_lb.public.arn, aws_lb.internal.arn] }

# What the customer creates at their DNS provider.
output "dns_records" {
  value = concat(
    [for o in try(aws_acm_certificate.agent[0].domain_validation_options, []) : {
      name = o.resource_record_name, type = o.resource_record_type, value = o.resource_record_value
      why  = "validates the agent's certificate"
    }],
    local.agent_https ? [{
      name = var.agent_hostname, type = "CNAME", value = aws_lb.internal.dns_name, why = "the agent service, inside the VPC"
    }] : [],
    local.custom_name ? [{
      name = var.public_hostname, type = "CNAME", value = aws_cloudfront_distribution.this.domain_name, why = "the public URL"
    }] : []
  )
}
