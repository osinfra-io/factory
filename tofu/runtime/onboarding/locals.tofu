locals {
  platform_namespaces = {
    agentgateway = {
      labels = { "istio.io/dataplane-mode" = "ambient" }
    }
    ate-system = {}
    authentik = {
      labels = { "istio.io/dataplane-mode" = "ambient" }
    }
    backstage = {}
    factory-factory-health = {
      labels = { "istio.io/dataplane-mode" = "ambient" }
    }
    kagent = {
      # Substrate's NetworkPolicy admits only namespaces carrying this label to its API.
      labels = { "ate.dev/api-access" = "true" }
    }
    openbao                          = {}
    podcertificate-controller-system = {}
  }

  stage = "onboarding"
}
