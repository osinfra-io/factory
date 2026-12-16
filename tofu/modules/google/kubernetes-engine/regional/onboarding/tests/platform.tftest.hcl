mock_provider "kubernetes" {}

run "platform_only" {
  command = plan

  module {
    source = "./namespaces"
  }

  variables {
    namespace_labels = {
      "local-gateway-stack-owner" = "osinfra-local-gateway-stack"
    }
    namespaces = {
      authentik = {
        labels = {
          "istio.io/dataplane-mode" = "ambient"
        }
      }
    }
  }

  assert {
    condition = (
      kubernetes_namespace_v1.this["authentik"].metadata[0].labels["istio.io/dataplane-mode"] == "ambient" &&
      kubernetes_namespace_v1.this["authentik"].metadata[0].labels["local-gateway-stack-owner"] == "osinfra-local-gateway-stack" &&
      kubernetes_namespace_v1.this["gatekeeper-system"].metadata[0].labels["admission.gatekeeper.sh/ignore"] == "no-self-managing" &&
      kubernetes_namespace_v1.this["cert-manager"].metadata[0].labels["local-gateway-stack-owner"] == "osinfra-local-gateway-stack"
    )
    error_message = "Platform-only onboarding must create labelled namespaces without GCP workload identities."
  }
}

run "kagent_label" {
  command = plan

  module {
    source = "./namespaces"
  }

  variables {
    namespaces = {
      kagent = {
        labels = {
          "ate.dev/api-access" = "true"
        }
      }
    }
  }

  assert {
    condition     = kubernetes_namespace_v1.this["kagent"].metadata[0].labels["ate.dev/api-access"] == "true"
    error_message = "The kagent namespace must carry the label Substrate's NetworkPolicy uses to admit its API callers."
  }
}

run "disabled" {
  command = plan

  module {
    source = "./namespaces"
  }

  variables {
    enabled = false
  }

  assert {
    condition     = length(kubernetes_namespace_v1.this) == 0
    error_message = "Disabled onboarding must not create platform namespaces."
  }
}
