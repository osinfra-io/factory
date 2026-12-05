output "namespaces" {
  description = "Metadata for every onboarding namespace"
  value = {
    for name, namespace in kubernetes_namespace_v1.this : name => namespace.metadata[0]
  }
}
