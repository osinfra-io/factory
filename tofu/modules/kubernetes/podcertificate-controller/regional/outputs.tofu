# Output Values
# https://opentofu.org/docs/language/values/outputs

output "namespace" {
  description = "Namespace containing the PodCertificate signer controller"
  value       = var.namespace
}
