output "ca_secret_name" {
  description = "Secret containing the Flux UI backend CA certificate"
  value       = module.https_backend.ca_secret_name
}

output "service_name" {
  description = "HTTPS Service for the standalone Flux UI"
  value       = "flux-web"
}

output "service_port" {
  description = "HTTPS port for the standalone Flux UI"
  value       = 8443
}
