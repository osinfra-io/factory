module "agentgateway" {
  source = "../../../modules/kubernetes/agentgateway/regional"

  for_each = local.instances

  namespace = local.namespace
}
