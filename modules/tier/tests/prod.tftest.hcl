# The production instantiation differs from the benchmark one by variables alone.

mock_provider "aws" {}

variables {
  name_prefix                = "prod"
  availability_zones         = ["ap-east-2a", "ap-east-2b"]
  ami_id                     = "ami-00000000000000prod"
  db_password                = "production-password"
  is_benchmark               = false
  create_load_generator      = false
  enable_load_balancer       = true
  db_backup_retention_period = 7
  db_deletion_protection     = true
  db_skip_final_snapshot     = false
}

run "production_variant" {
  command = plan

  assert {
    condition     = length(aws_instance.load) == 0
    error_message = "production runs no load generator"
  }

  assert {
    condition     = length(aws_lb.app) == 1
    error_message = "production puts the app behind a load balancer"
  }

  assert {
    condition = alltrue([
      aws_db_instance.this.backup_retention_period == 7,
      aws_db_instance.this.deletion_protection == true,
      aws_db_instance.this.skip_final_snapshot == false,
    ])
    error_message = "production database must be retained and protected"
  }

  assert {
    condition     = lookup(aws_vpc.this.tags, "Benchmark", null) == null
    error_message = "production resources must not carry the benchmark marker"
  }

  # Same tier, same sizes — only the environment-level variables differ.
  assert {
    condition     = aws_instance.app.instance_type == "c7i.xlarge" && aws_db_instance.this.instance_class == "db.m7g.large"
    error_message = "production must come from the same tier definition as the benchmark"
  }
}
