output "env" {
  description = "The short name for the environment for example prod, dev, sb"
  value       = local.env
}

output "environment" {
  description = "The environment name for example production, development, sandbox"
  value       = local.environment
}

output "region" {
  description = "The region where resources will be deployed"
  value       = local.region
}

output "zone" {
  description = "The zone where resources will be deployed"
  value       = local.zone
}
