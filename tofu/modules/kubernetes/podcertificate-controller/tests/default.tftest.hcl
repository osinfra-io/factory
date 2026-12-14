# Test
# https://opentofu.org/docs/cli/commands/test

mock_provider "helm" {}

run "default_regional" {
  command = apply

  module {
    source = "./tests/fixtures/default/regional"
  }

  assert {
    condition     = output.namespace == "podcertificate-controller-system"
    error_message = "The module must expose the fixture's explicitly supplied namespace."
  }
}

run "chart_defaults" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    namespace = "podcertificate-controller-system"
  }

  assert {
    condition = (
      helm_release.substrate_podcert.chart == "oci://ghcr.io/kagent-dev/substrate/helm/substrate-podcert" &&
      helm_release.substrate_podcert.namespace == "podcertificate-controller-system" &&
      helm_release.substrate_podcert.version == "1.0.1"
    )
    error_message = "The substrate-podcert release must use the default chart repository, caller's namespace, and default version."
  }
}

run "custom_chart_repository_and_version" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    chart_repository = "oci://ghcr.io/example/helm"
    chart_version    = "2.0.0"
    namespace        = "podcertificate-controller-system"
  }

  assert {
    condition = (
      helm_release.substrate_podcert.chart == "oci://ghcr.io/example/helm/substrate-podcert" &&
      helm_release.substrate_podcert.version == "2.0.0"
    )
    error_message = "The substrate-podcert release must use a caller-supplied chart repository and version."
  }
}
