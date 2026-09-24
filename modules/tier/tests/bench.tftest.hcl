# Plan-level tests for the benchmark instantiation of the tier module.
# Providers are mocked, so these run offline and make no AWS API calls.

mock_provider "aws" {
  # Mocks generate random strings for computed attributes; a few are validated
  # by the provider and have to look like the real thing.
  # key_name is Optional+Computed, so a mock would invent one; pinning it to
  # null lets the "no SSH keys" assertion see what the module actually sets.
  mock_resource "aws_instance" {
    defaults = {
      key_name = null
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::000000000000:role/mock"
    }
  }
}

variables {
  name_prefix        = "bench"
  availability_zones = ["ap-east-2a", "ap-east-2b"]
  ami_id             = "ami-0000000000000bench"
  db_password        = "benchmark-password"
  is_benchmark       = true
}

run "tier_topology" {
  command = plan

  assert {
    condition     = aws_vpc.this.cidr_block == "10.20.0.0/16"
    error_message = "tier must create its own VPC"
  }

  # RDS requires two subnets even for a single-AZ instance.
  assert {
    condition     = length(aws_subnet.private) == 2
    error_message = "two private subnets are required for the RDS subnet group"
  }

  assert {
    condition = alltrue([
      for s in aws_subnet.private : s.map_public_ip_on_launch == false
    ])
    error_message = "private subnets must not auto-assign public IPs"
  }

  # All compute pinned to one AZ so instances do not pay cross-AZ latency.
  assert {
    condition = alltrue([
      aws_instance.app.availability_zone == "ap-east-2a",
      aws_instance.data.availability_zone == "ap-east-2a",
      aws_instance.load[0].availability_zone == "ap-east-2a",
    ])
    error_message = "all compute must be pinned to the primary availability zone"
  }

  assert {
    condition     = aws_nat_gateway.this.connectivity_type == "public"
    error_message = "private subnets need NAT egress for SSM and image pulls"
  }
}

run "s1_instance_sizes" {
  command = plan

  assert {
    condition = alltrue([
      aws_instance.app.instance_type == "c7i.xlarge",
      aws_instance.data.instance_type == "m7i.large",
      aws_instance.load[0].instance_type == "c7i.large",
    ])
    error_message = "S1 tier instance sizes must match the spec"
  }

  assert {
    condition     = aws_instance.app.tags["Name"] == "bench-app" && aws_instance.data.tags["Name"] == "bench-data" && aws_instance.load[0].tags["Name"] == "bench-load"
    error_message = "instance names must come from name_prefix"
  }
}

run "no_ssh_and_no_internet_ingress" {
  # Applied against the mocked provider — no AWS call is made, and the
  # attributes a real provider would compute become readable.
  command = apply

  assert {
    condition = alltrue([
      aws_instance.app.key_name == null,
      aws_instance.data.key_name == null,
      aws_instance.load[0].key_name == null,
    ])
    error_message = "instances must be operated through SSM, never SSH keys"
  }

  assert {
    condition = alltrue([
      aws_instance.app.iam_instance_profile == aws_iam_instance_profile.instance.name,
      aws_instance.data.iam_instance_profile == aws_iam_instance_profile.instance.name,
      aws_instance.load[0].iam_instance_profile == aws_iam_instance_profile.instance.name,
    ])
    error_message = "every instance needs the SSM instance profile to be operable at all"
  }

  assert {
    condition = alltrue([
      aws_instance.app.associate_public_ip_address == false,
      aws_instance.data.associate_public_ip_address == false,
      aws_instance.load[0].associate_public_ip_address == false,
    ])
    error_message = "instances must not receive public IPs"
  }

  # Security groups reference each other instead of CIDR ranges.
  assert {
    condition = alltrue([
      for r in local.internal_ingress_rules : r.cidr_ipv4 == null && r.referenced_security_group_id != null
    ])
    error_message = "every ingress rule must reference a security group, not a CIDR range"
  }

  assert {
    condition     = length(aws_lb.app) == 0
    error_message = "the benchmark tier must not sit behind a load balancer"
  }
}

run "database_matches_launch_tier" {
  command = plan

  assert {
    condition = alltrue([
      aws_db_instance.this.engine == "mysql",
      aws_db_instance.this.engine_version == "8.0.46",
      aws_db_instance.this.instance_class == "db.m7g.large",
      aws_db_instance.this.storage_type == "gp3",
      aws_db_instance.this.allocated_storage == 100,
      aws_db_instance.this.multi_az == false,
    ])
    error_message = "RDS must match the S1 launch-tier specification"
  }

  # 3000 IOPS / 125 MiB/s is the gp3 baseline at 100 GiB, and RDS rejects an
  # explicit value at that size — so the tier reports it rather than sending it.
  assert {
    condition = alltrue([
      output.db_storage_profile.iops == 3000,
      output.db_storage_profile.throughput_mbs == 125,
    ])
    error_message = "gp3 storage must report the 3000 IOPS / 125 MiB-s baseline without sending it to RDS"
  }

  assert {
    condition     = aws_db_instance.this.performance_insights_enabled && aws_db_instance.this.monitoring_interval > 0
    error_message = "Performance Insights and enhanced monitoring must be enabled"
  }

  # Comparability with docker-compose.benchmark.yml is set explicitly.
  assert {
    condition = alltrue([
      output.db_parameters["time_zone"] == "UTC",
      output.db_parameters["max_allowed_packet"] == "67108864",
      output.db_parameters["character_set_server"] == "utf8mb4",
      output.db_parameters["max_connections"] == "151",
    ])
    error_message = "benchmark container MySQL settings must be set explicitly, not left to RDS defaults"
  }
}

run "ephemeral_by_default" {
  command = plan

  assert {
    condition     = aws_db_instance.this.backup_retention_period == 0
    error_message = "a benchmark database keeps no backups"
  }

  assert {
    condition     = aws_db_instance.this.deletion_protection == false
    error_message = "the benchmark tier must be destroyable to zero"
  }

  assert {
    condition     = aws_db_instance.this.skip_final_snapshot
    error_message = "destroying the benchmark tier must not leave a billable snapshot"
  }

  assert {
    condition     = aws_vpc.this.tags["Benchmark"] == "true"
    error_message = "benchmark resources must carry the benchmark marker"
  }
}

run "outputs_feed_the_runner_environment_file" {
  command = plan

  assert {
    condition = alltrue([
      for key in ["DB_HOST", "DB_PORT", "DB_DATABASE", "DB_USER", "REDIS_CACHE_URL", "REDIS_QUEUE_URL", "REDIS_VECTOR_URL"] :
      can(output.runner_env[key])
    ])
    error_message = "outputs must supply every endpoint benchmark.env needs"
  }

  assert {
    condition     = can(regex("DB_HOST=", output.runner_env_file))
    error_message = "a ready-to-paste environment file fragment must be produced"
  }
}

# RDS rejects an explicit gp3 IOPS value below 400 GiB, so the tier refuses to
# be configured into an apply-time failure.
run "rejects_unattainable_gp3_iops" {
  command = plan

  variables {
    db_allocated_storage = 100
    db_iops              = 12000
  }

  expect_failures = [var.db_iops]
}
