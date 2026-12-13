locals {
  platform_namespaces = {
    agentgateway = {
      labels = { "istio.io/dataplane-mode" = "ambient" }
    }
    authentik = {
      labels = { "istio.io/dataplane-mode" = "ambient" }
    }
    backstage = {}
    factory-factory-health = {
      labels = { "istio.io/dataplane-mode" = "ambient" }
    }
    openbao = {}
  }

  stage = "onboarding"
}
