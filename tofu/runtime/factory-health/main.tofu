module "factory_health" {
  source = "../../modules/kubernetes/factory-health/regional"

  for_each = local.instances

  image     = local.image
  location  = local.location
  namespace = local.namespace
  replicas  = var.replicas
}
