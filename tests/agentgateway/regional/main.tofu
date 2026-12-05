module "agentgateway" {
  source = "../../../tofu/modules/kubernetes/agentgateway/regional"

  crds_postrender = local.crds_postrender
  namespace       = "agentgateway"
}
