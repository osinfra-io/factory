module "cert_manager" {
  source = "../../../tofu/modules/kubernetes/cert-manager/regional"

  resources_limits_cpu = "500m"
}
