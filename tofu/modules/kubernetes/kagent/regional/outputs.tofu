# Output Values
# https://opentofu.org/docs/language/values/outputs

output "namespace" {
  description = "Namespace containing kagent"
  value       = var.namespace
}

output "ui_service_name" {
  description = "Name of the kagent UI service"
  value       = "kagent-ui"
}

output "ui_service_port" {
  description = "Port exposed by the kagent UI service"
  value       = local.ui_service_port
}

output "proxy_service_name" {
  description = "HTTPS Service exposed by the supported OIDC proxy"
  value       = local.proxy_service_name
}

output "proxy_service_port" {
  description = "HTTPS port exposed by the supported OIDC proxy"
  value       = 8443
}

output "proxy_ca_secret_name" {
  description = "Secret containing the OIDC proxy listener CA certificate"
  value       = module.proxy_https.ca_secret_name
}
