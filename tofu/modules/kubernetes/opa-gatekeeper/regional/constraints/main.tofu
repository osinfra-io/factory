# Kubernetes Manifest Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/manifest

resource "kubernetes_manifest" "block_ingress_constraint" {
  manifest = {
    apiVersion = "constraints.gatekeeper.sh/v1beta1"
    kind       = "K8sBlockIngress"

    metadata = {
      name = "block-ingress"
    }

    spec = {
      enforcementAction = "deny"

      parameters = {
        allowedIngresses = [
          { name = "openbao", namespace = "openbao", port = 8200, service = "openbao" },
          { name = "flux-web", namespace = "flux-system", port = 8443, service = "flux-web-ingress" },
          { name = "kagent", namespace = "kagent", port = 8443, service = "kagent-oauth2-proxy" },
        ]
      }

      match = {
        excludedNamespaces = ["istio-ingress"]

        kinds = [
          {
            apiGroups = ["networking.k8s.io"]
            kinds     = ["Ingress"]
          }
        ]
      }
    }
  }
}

resource "kubernetes_manifest" "protect_gateway_auth_constraint" {
  manifest = {
    apiVersion = "constraints.gatekeeper.sh/v1beta1"
    kind       = "K8sProtectGatewayAuth"

    metadata = {
      name = "protect-gateway-auth"
    }

    spec = {
      enforcementAction = "deny"

      match = {
        kinds = local.protect_gateway_auth_match_kinds
      }

      parameters = local.protect_gateway_auth_parameters
    }
  }
}
