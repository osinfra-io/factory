resource "kubernetes_manifest" "flux_instance" {
  manifest = {
    apiVersion = "fluxcd.controlplane.io/v1"
    kind       = "FluxInstance"
    metadata = {
      name      = "flux"
      namespace = var.namespace
    }
    spec = {
      cluster = {
        networkPolicy = var.network_policy
      }
      components = var.components
      distribution = {
        registry = "ghcr.io/fluxcd"
        version  = var.distribution_version
      }
      kustomize = {
        patches = [{
          patch = local.sync_kustomization_patch
          target = {
            kind = "Kustomization"
            name = var.namespace
          }
        }]
      }
      sync = local.flux_sync
    }
  }
}
