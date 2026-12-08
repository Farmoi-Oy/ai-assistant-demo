# A VPC over two zones, with the security groups of every component. Which traffic is allowed is
# decided here and nowhere else: only the platform service reaches the agent service, only the
# load balancers reach the services, and only services reach the database.

variable "name" { type = string }
variable "nat_gateway" { type = bool }
variable "internal_port" { type = number }

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs      = slice(data.aws_availability_zones.available.names, 0, 2)
  services = ["agent", "platform", "web", "ingest", "reporter", "identity", "provision"]
}

resource "aws_vpc" "this" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
}

resource "aws_subnet" "public" {
  count                   = length(local.azs)
  vpc_id                  = aws_vpc.this.id
  availability_zone       = local.azs[count.index]
  cidr_block              = cidrsubnet(aws_vpc.this.cidr_block, 8, count.index)
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.name}-public-${count.index}" }
}

resource "aws_subnet" "private" {
  count             = length(local.azs)
  vpc_id            = aws_vpc.this.id
  availability_zone = local.azs[count.index]
  cidr_block        = cidrsubnet(aws_vpc.this.cidr_block, 8, 10 + count.index)
  tags              = { Name = "${var.name}-private-${count.index}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

resource "aws_route_table_association" "public" {
  count          = length(aws_subnet.public)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# Private subnets: no route out, unless there is a NAT gateway.
resource "aws_eip" "nat" {
  count  = var.nat_gateway ? 1 : 0
  domain = "vpc"
}

resource "aws_nat_gateway" "this" {
  count         = var.nat_gateway ? 1 : 0
  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.public[0].id
  depends_on    = [aws_internet_gateway.this]
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  dynamic "route" {
    for_each = var.nat_gateway ? [1] : []
    content {
      cidr_block     = "0.0.0.0/0"
      nat_gateway_id = aws_nat_gateway.this[0].id
    }
  }
}

resource "aws_route_table_association" "private" {
  count          = length(aws_subnet.private)
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# Document uploads and downloads stay off the internet path and cost nothing.
data "aws_region" "current" {}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.public.id, aws_route_table.private.id]
}

# ---------- Security groups ----------

resource "aws_security_group" "alb_public" {
  name_prefix = "${var.name}-alb-public-"
  vpc_id      = aws_vpc.this.id
  description = "The public load balancer, behind CloudFront"
  lifecycle { create_before_destroy = true }
}

resource "aws_security_group" "alb_internal" {
  name_prefix = "${var.name}-alb-internal-"
  vpc_id      = aws_vpc.this.id
  description = "The internal load balancer in front of the agent service"
  lifecycle { create_before_destroy = true }
}

resource "aws_security_group" "service" {
  for_each    = toset(local.services)
  name_prefix = "${var.name}-${each.key}-"
  vpc_id      = aws_vpc.this.id
  description = "Tasks of ${each.key}"
  lifecycle { create_before_destroy = true }
}

resource "aws_security_group" "database" {
  name_prefix = "${var.name}-database-"
  vpc_id      = aws_vpc.this.id
  description = "Aurora"
  lifecycle { create_before_destroy = true }
}

# The public load balancer is CloudFront's origin, over http: only CloudFront's addresses reach it
# (who may use CloudFront is decided there, see the edge module). The prefix list counts as about 55
# rules of the group's 60, so this group holds nothing else.
data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
}

resource "aws_vpc_security_group_ingress_rule" "public_alb" {
  security_group_id = aws_security_group.alb_public.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  prefix_list_id    = data.aws_ec2_managed_prefix_list.cloudfront.id
}

resource "aws_vpc_security_group_egress_rule" "all" {
  for_each = merge(
    { alb_public = aws_security_group.alb_public.id, alb_internal = aws_security_group.alb_internal.id },
    { for k, sg in aws_security_group.service : "service_${k}" => sg.id }
  )
  security_group_id = each.value
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# The public load balancer reaches the web host and the platform service.
resource "aws_vpc_security_group_ingress_rule" "from_public_alb" {
  for_each                     = { web = 3000, platform = 8000 }
  security_group_id            = aws_security_group.service[each.key].id
  referenced_security_group_id = aws_security_group.alb_public.id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
}

# Inside the VPC, the internal load balancer is reached by the platform service (the agent API)
# and by the services that verify a token (the identity endpoint of the demo).
resource "aws_vpc_security_group_ingress_rule" "to_internal_alb" {
  for_each                     = toset(["platform", "agent"])
  security_group_id            = aws_security_group.alb_internal.id
  referenced_security_group_id = aws_security_group.service[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = var.internal_port
  to_port                      = var.internal_port
}

resource "aws_vpc_security_group_ingress_rule" "from_internal_alb" {
  for_each                     = toset(["agent", "identity"])
  security_group_id            = aws_security_group.service[each.key].id
  referenced_security_group_id = aws_security_group.alb_internal.id
  ip_protocol                  = "tcp"
  from_port                    = 8000
  to_port                      = 8000
}

resource "aws_vpc_security_group_ingress_rule" "database" {
  for_each                     = toset(["agent", "platform", "ingest", "reporter", "provision"])
  security_group_id            = aws_security_group.database.id
  referenced_security_group_id = aws_security_group.service[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

output "vpc_id" { value = aws_vpc.this.id }
output "public_subnet_ids" { value = aws_subnet.public[*].id }
output "private_subnet_ids" { value = aws_subnet.private[*].id }
output "task_subnet_ids" { value = var.nat_gateway ? aws_subnet.private[*].id : aws_subnet.public[*].id }
output "assign_public_ip" { value = !var.nat_gateway }
output "alb_public_sg_id" { value = aws_security_group.alb_public.id }
output "alb_internal_sg_id" { value = aws_security_group.alb_internal.id }
output "service_sg_ids" { value = { for k, sg in aws_security_group.service : k => sg.id } }
output "database_sg_id" { value = aws_security_group.database.id }
