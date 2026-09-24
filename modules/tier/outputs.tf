# modules/tier/outputs.tf
#
# The runner never learns an endpoint by hand: everything benchmark.env needs
# comes out of here, in the key names the environment file of the runner uses.

output "vpc_id" {
  description = "VPC of this tier."
  value       = aws_vpc.this.id
}

output "app_instance_id" {
  description = "Instance ID of the app node, for `aws ssm start-session`."
  value       = aws_instance.app.id
}

output "data_instance_id" {
  description = "Instance ID of the data node."
  value       = aws_instance.data.id
}

output "load_instance_id" {
  description = "Instance ID of the load node, or null when no load generator is created."
  value       = local.create_load_generator ? aws_instance.load[0].id : null
}

output "app_private_ip" {
  description = "Private IP of the app node. The runner's --target points here."
  value       = aws_instance.app.private_ip
}

output "data_private_ip" {
  description = "Private IP of the data node, which hosts the three Redis instances."
  value       = aws_instance.data.private_ip
}

output "api_target_url" {
  description = "Value to pass to the benchmark runner's --target."
  value       = "http://${aws_instance.app.private_ip}:${var.api_port}"
}

output "db_endpoint" {
  description = "Database endpoint, host and port."
  value       = aws_db_instance.this.endpoint
}

output "db_address" {
  description = "Database hostname."
  value       = aws_db_instance.this.address
}

output "db_port" {
  description = "Database port."
  value       = aws_db_instance.this.port
}

output "db_storage_profile" {
  description = "Storage the database actually gets, including the gp3 baseline when it is not explicitly settable."
  value = {
    allocated_gb   = var.db_allocated_storage
    storage_type   = "gp3"
    iops           = local.db_effective_iops
    throughput_mbs = local.db_effective_throughput
  }
}

output "db_parameters" {
  description = "MySQL parameters this tier sets explicitly, name to value."
  value       = { for name, parameter in var.db_parameters : name => parameter.value }
}

output "load_balancer_dns_name" {
  description = "Load balancer hostname, or null when the tier has none."
  value       = var.enable_load_balancer ? aws_lb.app[0].dns_name : null
}

# --- Runner environment -------------------------------------------------------

locals {
  runner_env = {
    DB_HOST          = aws_db_instance.this.address
    DB_PORT          = tostring(aws_db_instance.this.port)
    DB_USER          = var.db_username
    DB_DATABASE      = var.db_name
    REDIS_CACHE_URL  = "redis://${aws_instance.data.private_ip}:${var.redis_ports.cache}"
    REDIS_QUEUE_URL  = "redis://${aws_instance.data.private_ip}:${var.redis_ports.queue}"
    REDIS_VECTOR_URL = "redis://${aws_instance.data.private_ip}:${var.redis_ports.vector}"
  }
}

output "runner_env" {
  description = <<-EOT
    Endpoint variables for the runner's environment file, keyed exactly as
    benchmark.env keys them. DB_PASSWORD is deliberately absent: credentials
    are supplied at run time, never committed.
  EOT
  value       = local.runner_env
}

output "runner_env_file" {
  description = "The same values rendered as environment-file lines, ready to paste into the AWS variant of benchmark.env."
  value       = join("\n", [for key in sort(keys(local.runner_env)) : "${key}=${local.runner_env[key]}"])
}
