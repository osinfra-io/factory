mock_provider "helm" {}

run "operator" {
  command = plan

  module {
    source = "./regional"
  }

  assert {
    condition     = helm_release.flux_operator.namespace == "flux-system" && helm_release.flux_operator.create_namespace
    error_message = "The Flux Operator must create and use the Flux namespace."
  }

  assert {
    condition     = helm_release.flux_operator.repository == "oci://ghcr.io/controlplaneio-fluxcd/charts" && helm_release.flux_operator.chart == "flux-operator"
    error_message = "The Flux Operator must use the official OCI chart."
  }
}
