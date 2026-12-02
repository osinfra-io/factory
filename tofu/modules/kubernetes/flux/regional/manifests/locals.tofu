locals {
  flux_sync = merge(
    {
      kind = "GitRepository"
      path = var.sync_path
      ref  = var.sync_ref
      url  = var.sync_url
    },
    var.github_app_secret_name == null ? {} : {
      provider   = "github"
      pullSecret = var.github_app_secret_name
    }
  )

  sync_kustomization_patch = yamlencode({
    apiVersion = "kustomize.toolkit.fluxcd.io/v1"
    kind       = "Kustomization"
    metadata = {
      name      = var.namespace
      namespace = var.namespace
    }
    spec = {
      prune = true
      wait  = var.sync_wait
    }
  })
}
