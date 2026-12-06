output "ca_secret_name" {
  description = "Secret containing the backend CA certificate"
  value       = local.certificate_name
}

output "patch_checksum" {
  description = "Checksum for declarative Helm rollout when HTTPS serving configuration changes"
  value       = local.patch_checksum
}

output "patch_filename" {
  description = "Helm post-render deployment patch filename"
  value       = local.patch_filename_output
}

output "postrender_path" {
  description = "Helm post-render script that applies the deployment patch"
  value       = local.postrender_path
}

output "tls_secret_name" {
  description = "Secret containing the HTTPS listener leaf certificate"
  value       = local.leaf_certificate_name
}
