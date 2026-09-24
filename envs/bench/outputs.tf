# Everything the runner needs to address the tier. `terraform output -raw
# runner_env_file` produces the host lines of the AWS variant of benchmark.env.

output "runner_env" {
  description = "Endpoint variables keyed as benchmark.env keys them."
  value       = module.tier.runner_env
}

output "runner_env_file" {
  description = "The same values as environment-file lines."
  value       = module.tier.runner_env_file
}

output "api_target_url" {
  description = "Value for the benchmark runner's --target."
  value       = module.tier.api_target_url
}

output "instance_ids" {
  description = "Instance IDs for `aws ssm start-session --target <id>`."
  value = {
    app  = module.tier.app_instance_id
    data = module.tier.data_instance_id
    load = module.tier.load_instance_id
  }
}

output "db_endpoint" {
  description = "Database endpoint, host and port."
  value       = module.tier.db_endpoint
}

output "db_storage_profile" {
  description = "Storage the database actually gets, recorded alongside a result."
  value       = module.tier.db_storage_profile
}

output "db_parameters" {
  description = "MySQL parameters this tier sets explicitly, recorded alongside a result."
  value       = module.tier.db_parameters
}
