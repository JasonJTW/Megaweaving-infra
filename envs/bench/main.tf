# envs/bench — the ephemeral S1 benchmark tier.
#
# State lives at bench/terraform.tfstate, entirely separate from the production
# state at prod/terraform.tfstate. `terraform destroy` here can therefore never
# reach a production resource: this root has never read or written that state.
#
#   terraform init
#   terraform apply   -var-file=bench.tfvars
#   terraform destroy -var-file=bench.tfvars
#
# Destroying leaves no billable resource behind: no backups are retained, no
# final snapshot is taken, and the NAT gateway and its Elastic IP go with the VPC.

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
    key          = "bench/terraform.tfstate"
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
  description = "Master password for the benchmark database. Supplied at apply time; never committed."
  type        = string
  sensitive   = true
}

module "tier" {
  source = "../../modules/tier"

  name_prefix = "bench"

  # Pinned rather than discovered: a run is only repeatable if it lands in the
  # same zone every time.
  availability_zones = ["ap-east-2a", "ap-east-2b"]

  # The benchmark markers. Everything else comes from the tier defaults, which
  # are the S1 launch-tier shape: no load balancer, so the runner addresses the
  # API directly and measures the application rather than an intermediary.
  is_benchmark = true
  db_password  = var.db_password
}
