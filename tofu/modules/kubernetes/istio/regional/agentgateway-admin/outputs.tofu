output "allow_manifest" {
  description = "Policy allowing ingress access to the agentgateway admin port"
  value       = local.allow_manifest
}

output "controller_allow_manifest" {
  description = "Policy allowing the agentgateway proxy to reach the controller discovery port"
  value       = local.controller_allow_manifest
}

output "deny_manifest" {
  description = "Policy denying non-ingress access to the agentgateway admin port"
  value       = local.deny_manifest
}

output "routes" {
  description = "Admin routes for the shared Istio route stage"
  value       = local.routes
}

output "service_name" {
  description = "Name of the agentgateway admin service"
  value       = local.service_name
}

output "service_port" {
  description = "Port of the agentgateway admin service"
  value       = local.service_port
}

output "service_selector" {
  description = "Pod selector for the agentgateway admin service"
  value       = local.service_selector
}
