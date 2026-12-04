# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  active_namespaces = var.enabled ? var.namespaces : {}

  namespace_declarations = merge(
    {
      for name, namespace in var.namespaces : name => {
        annotations = namespace.annotations
        labels      = namespace.mesh_enabled ? { "istio.io/dataplane-mode" = "ambient" } : {}
      }
    },
    {
      for name, namespace in var.platform_namespaces : name => {
        annotations = namespace.annotations
        labels      = namespace.labels
      }
    }
  )

  workload_identity_service_account_names = {
    for name, namespace in local.active_namespaces : name => "${name}-workload-identity-sa"
  }
}
