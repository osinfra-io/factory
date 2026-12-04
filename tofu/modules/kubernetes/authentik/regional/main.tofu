# Helm Release
# https://search.opentofu.org/provider/hashicorp/helm/latest/docs/resources/release

resource "helm_release" "authentik" {
  chart      = "authentik"
  name       = "authentik"
  namespace  = var.namespace
  repository = var.chart_repository

  timeout = var.helm_timeout

  values = [
    local.helm_values
  ]

  version = var.authentik_version
}

# Kubernetes Manifest Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/manifest

# Under the mesh's default-deny AuthorizationPolicy an ambient authentik would be unreachable.
# Allow the ingress gateway to reach every authentik endpoint, since it is the identity provider.
resource "kubernetes_manifest" "allow_gateway" {
  depends_on = [helm_release.authentik]

  manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"

    metadata = {
      name      = "authentik-allow-gateway"
      namespace = var.namespace
    }

    spec = {
      action = "ALLOW"
      rules = [
        {
          from = [
            {
              source = {
                namespaces = ["istio-ingress"]
              }
            }
          ]
        }
      ]

      selector = {
        matchLabels = {
          "app.kubernetes.io/component" = "server"
          "app.kubernetes.io/instance"  = "authentik"
          "app.kubernetes.io/name"      = "authentik"
        }
      }
    }
  }
}
