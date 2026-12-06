# Test
# https://opentofu.org/docs/cli/commands/test

# Mock Providers
# https://opentofu.org/docs/cli/commands/test/#the-mock_provider-blocks

mock_provider "google" {}
mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "terraform" {}

run "default" {
  command = apply

  module {
    source = "./tests/fixtures/default"
  }
}

run "default_regional" {
  command = apply

  module {
    source = "./tests/fixtures/default/regional"
  }
}

run "default_regional_istio_csr" {
  command = apply

  module {
    source = "./tests/fixtures/default/regional/istio-csr"
  }

  assert {
    condition     = output.trusted_node_service_accounts == "istio-system/ztunnel"
    error_message = "The istio-csr Helm release must trust the ztunnel node identity for ambient mesh certificate issuance"
  }
}

run "istio_csr_explicit_cluster_id" {
  command = plan

  module {
    source = "./regional/istio-csr"
  }

  variables {
    cluster_id                                  = "docker-desktop"
    tls_self_signed_cert_cert_manager_root_cert = "mock-cert"
    tls_self_signed_cert_cert_manager_root_key  = "mock-key"
  }

  assert {
    condition     = yamldecode(helm_release.cert_manager_istio_csr.values[0]).app.server.clusterID == "docker-desktop"
    error_message = "An explicit cluster ID must reach istio-csr unchanged."
  }
}

run "istio_csr_chart_and_image_versions" {
  command = plan

  module {
    source = "./regional/istio-csr"
  }

  variables {
    tls_self_signed_cert_cert_manager_root_cert = "mock-cert"
    tls_self_signed_cert_cert_manager_root_key  = "mock-key"
  }

  assert {
    condition     = helm_release.cert_manager_istio_csr.version == "v0.19.1"
    error_message = "The Helm release must use the published chart version."
  }

  assert {
    condition     = yamldecode(helm_release.cert_manager_istio_csr.values[0]).image.tag == "v0.20.0"
    error_message = "The Helm chart must deploy the selected istio-csr image version."
  }
}
