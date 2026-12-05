locals {
  manifests = {
    for name, route in var.routes : name => {
      apiVersion = "gateway.networking.k8s.io/v1"
      kind       = "HTTPRoute"
      metadata = {
        name      = name
        namespace = route.backend_namespace
      }
      spec = {
        hostnames = [route.host]
        parentRefs = [{
          group     = "gateway.networking.k8s.io"
          kind      = "Gateway"
          name      = "gateway"
          namespace = "istio-ingress"
        }]
        rules = [{
          backendRefs = [{
            name      = route.backend_service
            namespace = route.backend_namespace
            port      = route.backend_port
          }]
          matches = [{
            path = {
              type  = "PathPrefix"
              value = route.path
            }
          }]
        }]
      }
    }
  }
}
