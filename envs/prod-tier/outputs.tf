output "api_target_url" {
  description = "Address of the app instance."
  value       = module.tier.api_target_url
}


output "db_endpoint" {
  description = "Database endpoint, host and port."
  value       = module.tier.db_endpoint
}

output "instance_ids" {
  description = "Instance IDs for `aws ssm start-session --target <id>`."
  value = {
    app  = module.tier.app_instance_id
    data = module.tier.data_instance_id
  }
}
