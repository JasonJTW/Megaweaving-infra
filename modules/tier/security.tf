# modules/tier/security.tf
#
# Security groups reference each other rather than CIDR ranges, so a subnet
# renumbering cannot silently widen access and no rule needs to be re-derived
# from the address plan. The only rule written against a CIDR range is the
# load balancer's, which exists solely in the production variant.

resource "aws_security_group" "app" {
  name        = "${local.name}-app"
  description = "API and worker containers"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.tags, { Name = "${local.name}-app-sg" })
}

resource "aws_security_group" "data" {
  name        = "${local.name}-data"
  description = "redis-cache, redis-queue and redis-vector"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.tags, { Name = "${local.name}-data-sg" })
}

resource "aws_security_group" "load" {
  name        = "${local.name}-load"
  description = "Benchmark runner"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.tags, { Name = "${local.name}-load-sg" })
}

resource "aws_security_group" "db" {
  name        = "${local.name}-db"
  description = "RDS MySQL"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.tags, { Name = "${local.name}-db-sg" })
}

resource "aws_security_group" "alb" {
  count = local.load_balancer_count

  name        = "${local.name}-alb"
  description = "Public load balancer"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.tags, { Name = "${local.name}-alb-sg" })
}

# --- Database ingress ---------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  description                  = "MySQL from the app instance"
}

# The runner loads fixtures and reads counters straight from MySQL.
resource "aws_vpc_security_group_ingress_rule" "db_from_load" {
  count = local.load_generator_count

  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.load.id
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  description                  = "MySQL from the load instance"
}

# --- Redis ingress ------------------------------------------------------------
# One contiguous range covering the three Redis host ports on the data instance.

locals {
  redis_port_values = [var.redis_ports.cache, var.redis_ports.queue, var.redis_ports.vector]
  redis_from_port   = min(local.redis_port_values...)
  redis_to_port     = max(local.redis_port_values...)
}

resource "aws_vpc_security_group_ingress_rule" "redis_from_app" {
  security_group_id            = aws_security_group.data.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = local.redis_from_port
  to_port                      = local.redis_to_port
  description                  = "Redis from the app instance"
}

resource "aws_vpc_security_group_ingress_rule" "redis_from_load" {
  count = local.load_generator_count

  security_group_id            = aws_security_group.data.id
  referenced_security_group_id = aws_security_group.load.id
  ip_protocol                  = "tcp"
  from_port                    = local.redis_from_port
  to_port                      = local.redis_to_port
  description                  = "Redis from the load instance"
}

# --- API ingress --------------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "api_from_load" {
  count = local.load_generator_count

  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.load.id
  ip_protocol                  = "tcp"
  from_port                    = var.api_port
  to_port                      = var.api_port
  description                  = "Benchmark runner addressing the API directly"
}

resource "aws_vpc_security_group_ingress_rule" "api_from_alb" {
  count = local.load_balancer_count

  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.alb[0].id
  ip_protocol                  = "tcp"
  from_port                    = var.api_port
  to_port                      = var.api_port
  description                  = "API from the load balancer"
}

resource "aws_vpc_security_group_ingress_rule" "alb_from_internet" {
  for_each = var.enable_load_balancer ? toset(var.load_balancer_ingress_cidrs) : toset([])

  security_group_id = aws_security_group.alb[0].id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS from the internet"
}

# --- Egress -------------------------------------------------------------------
# Outbound only. This is what carries SSM, package installs and image pulls
# through the NAT gateway; it opens no inbound path.

resource "aws_vpc_security_group_egress_rule" "app" {
  security_group_id = aws_security_group.app.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "All outbound"
}

resource "aws_vpc_security_group_egress_rule" "data" {
  security_group_id = aws_security_group.data.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "All outbound"
}

resource "aws_vpc_security_group_egress_rule" "load" {
  security_group_id = aws_security_group.load.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "All outbound"
}

resource "aws_vpc_security_group_egress_rule" "db" {
  security_group_id = aws_security_group.db.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "All outbound"
}

resource "aws_vpc_security_group_egress_rule" "alb" {
  count = local.load_balancer_count

  security_group_id            = aws_security_group.alb[0].id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.api_port
  to_port                      = var.api_port
  description                  = "To the app instance"
}
