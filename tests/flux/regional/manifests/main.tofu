module "flux_instance" {
  source = "../../../../tofu/modules/kubernetes/flux/regional/manifests"

  distribution_version   = var.flux_distribution_version
  github_app_secret_name = var.flux_github_app_secret_name
  network_policy         = false
  sync_path              = "./floor/config/local"
  sync_ref               = var.flux_sync_ref
  sync_url               = var.flux_sync_url
  sync_wait              = false
}
