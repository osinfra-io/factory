module "flux_instance" {
  source = "../../../tofu/modules/kubernetes/flux/regional/manifests"

  depends_on = [module.flux_operator]

  distribution_version   = var.flux_distribution_version
  github_app_secret_name = var.flux_github_app_secret_name
  network_policy         = false
  sync_path              = "./floor/config/local"
  sync_ref               = var.flux_sync_ref
  sync_url               = var.flux_sync_url
  sync_wait              = false
}

module "flux_operator" {
  source = "../../../tofu/modules/kubernetes/flux/regional"

  chart_version = var.flux_operator_chart_version
}

resource "helm_release" "tofu_controller" {
  depends_on = [
    kubernetes_config_map_v1.branch_planner,
    module.flux_instance
  ]

  chart      = "tofu-controller"
  name       = "tofu-controller"
  namespace  = "flux-system"
  repository = "https://flux-iac.github.io/tofu-controller/"

  values = local.helm_release_tofu_controller_values

  version = var.tofu_controller_chart_version
}

resource "kubernetes_config_map_v1" "branch_planner" {
  depends_on = [
    module.flux_operator
  ]

  metadata {
    name      = "branch-planner"
    namespace = "flux-system"
  }

  data = {
    resources  = local.branch_planner_resources
    secretName = "branch-planner-token"
  }
}
