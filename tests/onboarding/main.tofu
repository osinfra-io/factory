module "onboarding" {
  source = "../../tofu/modules/google/kubernetes-engine/regional/onboarding/namespaces"

  namespace_labels = {
    "local-gateway-stack-owner" = "osinfra-local-gateway-stack"
  }
  namespaces = {
    agentgateway = {
      labels = {
        "istio.io/dataplane-mode" = "ambient"
      }
    }
    authentik = {
      labels = {
        "istio.io/dataplane-mode" = "ambient"
      }
    }
    factory-health = {
      labels = {
        "istio.io/dataplane-mode" = "ambient"
      }
    }
    openbao = {
      labels = {
        "istio.io/dataplane-mode" = "ambient"
      }
    }
  }
}
