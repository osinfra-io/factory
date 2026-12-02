module "factory_health" {
  source = "../../../tofu/modules/kubernetes/factory-health/regional"

  image             = "factory-health:local"
  image_pull_policy = "Never"
  location          = "docker-desktop"
  metadata_host_ip  = var.metadata_host_ip
  namespace         = "factory-health"
  resource_labels = {
    local-gateway-stack-owner = "osinfra-local-gateway-stack"
  }
  source_principals = [
    "cluster.local/ns/istio-ingress/sa/gateway-istio",
    "cluster.local/ns/agentgateway/sa/agentgateway-proxy",
  ]
}
