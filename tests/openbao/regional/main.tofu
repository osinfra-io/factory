module "openbao" {
  source = "../../../tofu/modules/kubernetes/openbao/regional"

  anti_affinity_enabled = false
  namespace             = "openbao"
  replicas              = 1
}

# Kubernetes Manifest Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/manifest

# Local ingress replaces Runtime's GKE ingress; OpenBao authenticates API requests itself.
resource "kubernetes_manifest" "openbao" {
  depends_on = [module.openbao]

  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      name      = "openbao"
      namespace = "openbao"
    }
    spec = {
      hostnames = ["openbao.localhost"]
      parentRefs = [
        {
          name      = "gateway"
          namespace = "istio-ingress"
        }
      ]
      rules = [
        {
          backendRefs = [
            {
              name = module.openbao.service_name
              port = module.openbao.service_port
            }
          ]
          matches = [
            {
              path = {
                type  = "PathPrefix"
                value = "/"
              }
            }
          ]
        }
      ]
    }
  }
}

# Under the mesh's default-deny AuthorizationPolicy an ambient OpenBao would be unreachable.
resource "kubernetes_manifest" "openbao_allow_gateway" {
  depends_on = [module.openbao]

  manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"
    metadata = {
      name      = "openbao-allow-gateway"
      namespace = "openbao"
    }
    spec = {
      action = "ALLOW"
      rules = [{
        from = [{
          source = {
            namespaces = ["istio-ingress"]
          }
        }]
      }]
      selector = {
        matchLabels = {
          "app.kubernetes.io/name" = "openbao"
        }
      }
    }
  }
}
