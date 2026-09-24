# modules/tier/variables.tf
#
# Everything that distinguishes a benchmark tier from a production tier is a
# variable in this file. See docs/tier-variables.md for the two value sets.

# --- Identity -----------------------------------------------------------------

variable "name_prefix" {
  description = "Prefix for every resource name in this tier, e.g. \"bench\" or \"prod\"."
  type        = string
}

variable "tags" {
  description = "Extra tags applied to every resource in this tier."
  type        = map(string)
  default     = {}
}

variable "is_benchmark" {
  description = <<-EOT
    Marks the tier as a benchmark environment. Adds a Benchmark=true tag to
    every resource so an idle tier can never be mistaken for production, and
    is the default for create_load_generator.
  EOT
  type        = bool
  default     = false
}

# --- Network ------------------------------------------------------------------

variable "vpc_cidr" {
  description = "CIDR block of the tier VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "availability_zones" {
  description = <<-EOT
    Exactly two availability zones. RDS requires a subnet group spanning two
    even for a single-AZ instance; all compute is pinned to the first one so a
    run never measures cross-AZ latency.
  EOT
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) == 2
    error_message = "availability_zones must contain exactly two zones."
  }
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks of the two public subnets (NAT gateway and, in production, the load balancer)."
  type        = list(string)
  default     = ["10.20.0.0/24", "10.20.1.0/24"]
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks of the two private subnets. All compute and the database live here."
  type        = list(string)
  default     = ["10.20.10.0/24", "10.20.11.0/24"]
}

# --- Compute ------------------------------------------------------------------

variable "ami_id" {
  description = "AMI for the tier instances. Defaults to the latest Amazon Linux 2023 x86_64 image, which ships the SSM agent."
  type        = string
  default     = null
}

variable "ami_ssm_parameter" {
  description = "SSM public parameter consulted when ami_id is null."
  type        = string
  default     = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-6.1-x86_64"
}

variable "app_instance_type" {
  description = "Instance hosting the API and worker containers. Non-burstable: CPU credits make a sustained run unrepeatable."
  type        = string
  default     = "c7i.xlarge"
}

variable "data_instance_type" {
  description = "Instance hosting redis-cache, redis-queue and redis-vector."
  type        = string
  default     = "m7i.large"
}

variable "load_instance_type" {
  description = "Instance hosting the benchmark runner only."
  type        = string
  default     = "c7i.large"
}

variable "create_load_generator" {
  description = "Whether to create the load instance. Defaults to is_benchmark; production has no load generator."
  type        = bool
  default     = null
}

variable "app_root_volume_gb" {
  description = "Root volume size of the app instance, in GiB."
  type        = number
  default     = 50
}

variable "data_root_volume_gb" {
  description = "Root volume size of the data instance, in GiB."
  type        = number
  default     = 50
}

variable "load_root_volume_gb" {
  description = "Root volume size of the load instance, in GiB."
  type        = number
  default     = 30
}

variable "api_port" {
  description = "Port the API container listens on. Matches PORT in the benchmark scripts."
  type        = number
  default     = 18443
}

variable "redis_ports" {
  description = "Host ports of redis-cache, redis-queue and redis-vector on the data instance."
  type = object({
    cache  = number
    queue  = number
    vector = number
  })
  default = {
    cache  = 6379
    queue  = 6380
    vector = 6381
  }
}

variable "enable_load_balancer" {
  description = <<-EOT
    Whether to front the app instance with a load balancer. False for the
    benchmark: the runner addresses the API directly so the measurement
    describes the application rather than an intermediary.
  EOT
  type        = bool
  default     = false
}

variable "load_balancer_ingress_cidrs" {
  description = "CIDR blocks allowed to reach the load balancer. Only consulted when enable_load_balancer is true."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# --- Database -----------------------------------------------------------------

variable "db_engine_version" {
  description = "RDS MySQL engine version."
  type        = string
  default     = "8.0.46"
}

variable "db_parameter_group_family" {
  description = "Parameter group family matching db_engine_version."
  type        = string
  default     = "mysql8.0"
}

variable "db_instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.m7g.large"
}

variable "db_allocated_storage" {
  description = "Allocated storage in GiB."
  type        = number
  default     = 100
}

variable "db_iops" {
  description = <<-EOT
    IOPS for the gp3 volume. Only sent to RDS when db_allocated_storage is at
    least 400 GiB; below that, gp3 is fixed at the 3000 IOPS baseline and
    naming the value is an apply-time error.
  EOT
  type        = number
  default     = 3000

  validation {
    condition     = var.db_allocated_storage >= 400 || var.db_iops == 3000
    error_message = "Below 400 GiB, gp3 provides exactly 3000 IOPS; db_iops cannot ask for anything else."
  }
}

variable "db_storage_throughput" {
  description = "Throughput in MiB/s for the gp3 volume. Same 400 GiB rule as db_iops."
  type        = number
  default     = 125

  validation {
    condition     = var.db_allocated_storage >= 400 || var.db_storage_throughput == 125
    error_message = "Below 400 GiB, gp3 provides exactly 125 MiB/s; db_storage_throughput cannot ask for anything else."
  }
}

variable "db_multi_az" {
  description = "Whether the database is multi-AZ. Single-AZ for the benchmark; a launch decision for production."
  type        = bool
  default     = false
}

variable "db_name" {
  description = "Initial database name."
  type        = string
  default     = "megaweave_benchmark"
}

variable "db_username" {
  description = "Master username."
  type        = string
  default     = "benchmark"
}

variable "db_password" {
  description = "Master password. Supplied at apply time; never committed."
  type        = string
  sensitive   = true
}

variable "db_port" {
  description = "Port the database listens on."
  type        = number
  default     = 3306
}

variable "db_backup_retention_period" {
  description = "Days of automated backups. Zero for the benchmark so destroying the tier leaves nothing billable."
  type        = number
  default     = 0
}

variable "db_deletion_protection" {
  description = "Whether the database refuses to be destroyed."
  type        = bool
  default     = false
}

variable "db_skip_final_snapshot" {
  description = "Whether destroying the database skips the final snapshot."
  type        = bool
  default     = true
}

variable "db_monitoring_interval" {
  description = "Enhanced monitoring granularity in seconds. Zero disables it."
  type        = number
  default     = 10
}

variable "db_performance_insights_retention_period" {
  description = "Performance Insights retention in days. 7 is the free tier."
  type        = number
  default     = 7
}

variable "db_apply_immediately" {
  description = <<-EOT
    Whether parameter and instance changes apply at once rather than in the
    next maintenance window. True for the benchmark, where waiting on a window
    would stall a round; false for production, where an unscheduled reboot is
    an outage.
  EOT
  type        = bool
  default     = true
}

variable "db_parameters" {
  description = <<-EOT
    MySQL parameters set explicitly so a result on this tier is comparable with
    a result from docker-compose.benchmark.yml. Anything left out falls back to
    the RDS default, which differs from the container default in ways that
    change measured throughput — so every parameter that matters is named here
    rather than inherited. See docs/tier-variables.md for the divergences that
    are deliberate.
  EOT
  type = map(object({
    value        = string
    apply_method = optional(string, "immediate")
  }))
  default = {
    # docker-compose.benchmark.yml: --default-time-zone=+00:00
    time_zone = { value = "UTC" }
    # docker-compose.benchmark.yml: --max_allowed_packet=64M
    max_allowed_packet = { value = "67108864" }
    # MySQL 8.0 image defaults, pinned so an RDS default change cannot move them.
    character_set_server           = { value = "utf8mb4" }
    collation_server               = { value = "utf8mb4_0900_ai_ci" }
    max_connections                = { value = "151" }
    transaction_isolation          = { value = "REPEATABLE-READ" }
    innodb_flush_log_at_trx_commit = { value = "1" }
    innodb_redo_log_capacity       = { value = "104857600" }
    sql_mode                       = { value = "ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION" }
    # Static parameters: only take effect after a reboot.
    innodb_flush_method = { value = "O_DIRECT", apply_method = "pending-reboot" }
    performance_schema  = { value = "1", apply_method = "pending-reboot" }
  }
}

# --- Bootstrap ----------------------------------------------------------------

variable "docker_compose_version" {
  description = "Docker Compose CLI plugin version installed on every instance."
  type        = string
  default     = "2.39.1"
}

variable "node_major_version" {
  description = "Node.js major version installed on the load instance, which runs the runner outside any container."
  type        = string
  default     = "22"
}

variable "api_health_check_path" {
  description = "Path the load balancer health check requests. Only consulted when enable_load_balancer is true."
  type        = string
  default     = "/health"
}

variable "load_balancer_certificate_arn" {
  description = <<-EOT
    ACM certificate for the load balancer listener. Null leaves the balancer
    without a listener: which certificate production terminates on is a launch
    decision, not a property of the tier.
  EOT
  type        = string
  default     = null
}
