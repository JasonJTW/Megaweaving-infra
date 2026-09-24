output "api_target_url" {
  description = "Direct address of the app instance, bypassing the load balancer."
  value       = module.tier.api_target_url
}

output "load_balancer_dns_name" {
  description = "Public hostname of the production load balancer."
  value       = module.tier.load_balancer_dns_name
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
