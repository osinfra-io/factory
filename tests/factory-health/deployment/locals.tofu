locals {
  route = var.teams.factory.workload_project.kubernetes_engine.namespaces.factory-health.routes.factory-health

  route_manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      labels = {
        local-gateway-stack-owner = "osinfra-local-gateway-stack"
      }
      name      = "factory-health"
      namespace = "factory-health"
    }
    spec = {
      hostnames = ["dev.localhost"]
      parentRefs = [{
        name      = "gateway"
        namespace = "istio-ingress"
      }]
      rules = [{
        backendRefs = [{
          name = local.route.service
          port = local.route.port
        }]
        matches = [{
          path = {
            type  = "PathPrefix"
            value = local.route.path
          }
        }]
      }]
    }
  }
}
