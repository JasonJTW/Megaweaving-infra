# modules/tier/main.tf
#
# The MegaWeaving S1 tier, defined once. A benchmark tier and a production tier
# are the same resources under different variables — see docs/tier-variables.md.

locals {
  name = var.name_prefix

  benchmark_tags = var.is_benchmark ? { Benchmark = "true" } : {}

  tags = merge(
    {
      Tier      = "s1"
      ManagedBy = "terraform"
      Component = local.name
    },
    local.benchmark_tags,
    var.tags,
  )

  create_load_generator = var.create_load_generator == null ? var.is_benchmark : var.create_load_generator
  load_generator_count  = local.create_load_generator ? 1 : 0
  load_balancer_count   = var.enable_load_balancer ? 1 : 0

  # Compute is pinned to one AZ; the second exists only for the RDS subnet group.
  primary_availability_zone = var.availability_zones[0]

  ami_id = var.ami_id != null ? var.ami_id : data.aws_ssm_parameter.al2023[0].value
}

data "aws_ssm_parameter" "al2023" {
  count = var.ami_id == null ? 1 : 0
  name  = var.ami_ssm_parameter
}

# Every ingress path between tier members, collected so the "security groups
# reference each other, never CIDR ranges" rule can be asserted in one place.
# The load balancer's own ingress is deliberately excluded: it is the one edge
# that faces the internet, and it exists only in the production variant.
locals {
  internal_ingress_rules = concat(
    [
      aws_vpc_security_group_ingress_rule.db_from_app,
      aws_vpc_security_group_ingress_rule.redis_from_app,
    ],
    aws_vpc_security_group_ingress_rule.db_from_load,
    aws_vpc_security_group_ingress_rule.redis_from_load,
    aws_vpc_security_group_ingress_rule.api_from_load,
    aws_vpc_security_group_ingress_rule.api_from_alb,
  )
}
