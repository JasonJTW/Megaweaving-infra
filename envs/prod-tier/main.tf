# envs/prod-tier — the production instantiation of the same tier.
#
# This root is committed but not yet applied: the compute and database half of
# production is still the hand-made soft-launch box. It exists here so the tier
# that gets benchmarked and the tier that gets deployed cannot drift apart —
# the difference between them is this file's variables and nothing else.
#
# It is a third, separate state (prod-tier/terraform.tfstate). It shares no
# state with envs/prod, which holds CDN, DNS, storage and the image-resizer
# Lambda, nor with envs/bench.
#
# docs/tier-variables.md lists every value below against its benchmark
# counterpart.

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.100"
    }
  }

  backend "s3" {
    bucket       = "megaweaving-terraform-state-462457677414"
    key          = "prod-tier/terraform.tfstate"
    region       = "ap-east-2"
    encrypt      = true
    profile      = "new"
    use_lockfile = true
  }
}

provider "aws" {
  region  = "ap-east-2"
  profile = "new"
}

variable "db_password" {
  description = "Master password for the production database. Supplied at apply time; never committed."
  type        = string
  sensitive   = true
}

variable "load_balancer_certificate_arn" {
  description = "ACM certificate for the production load balancer listener."
  type        = string
  default     = null
}

module "tier" {
  source = "../../modules/tier"

  name_prefix        = "prod"
  availability_zones = ["ap-east-2a", "ap-east-2b"]

  # A distinct range from the benchmark tier's 10.20.0.0/16, so the two could
  # ever be peered without renumbering either.
  vpc_cidr             = "10.30.0.0/16"
  public_subnet_cidrs  = ["10.30.0.0/24", "10.30.1.0/24"]
  private_subnet_cidrs = ["10.30.10.0/24", "10.30.11.0/24"]

  # Same instance types, same database class, same MySQL parameters as the
  # benchmark tier — those are the tier, and they are not restated here.

  # No benchmark marker, and no load generator: nothing in production generates
  # synthetic traffic.
  is_benchmark          = false
  create_load_generator = false

  # Production terminates TLS at a load balancer; the benchmark addresses the
  # API directly so a measurement describes the application, not an intermediary.
  enable_load_balancer          = true
  load_balancer_certificate_arn = var.load_balancer_certificate_arn

  # Production data survives; a benchmark tier is destroyed to zero after a round.
  db_apply_immediately       = false
  db_backup_retention_period = 7
  db_deletion_protection     = true
  db_skip_final_snapshot     = false

  db_name     = "megaweave"
  db_username = "megaweave"
  db_password = var.db_password
}
