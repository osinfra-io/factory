resource "helm_release" "tofu_controller" {
  depends_on = [
    kubernetes_config_map_v1.branch_planner,
  ]

  chart      = "tofu-controller"
  name       = "tofu-controller"
  namespace  = "flux-system"
  repository = "https://flux-iac.github.io/tofu-controller/"

  values = local.helm_release_tofu_controller_values

  version = var.tofu_controller_chart_version
}

resource "kubernetes_config_map_v1" "branch_planner" {
  metadata {
    name      = "branch-planner"
    namespace = "flux-system"
  }

  data = {
    resources  = local.branch_planner_resources
    secretName = "branch-planner-token"
  }
}
