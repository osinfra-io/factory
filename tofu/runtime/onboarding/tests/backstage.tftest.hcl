mock_provider "google" {
  mock_data "google_client_config" {
    defaults = {
      access_token = "test-token"
    }
  }
}

mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "terraform" {}

variables {
  bucket = "fixture-state"
}

override_data {
  target = data.terraform_remote_state.cluster
  values = {
    outputs = {
      clusters = {
        primary = {
          ca_certificate = "dGVzdA=="
          endpoint       = "127.0.0.1"
        }
      }
    }
  }
}

run "backstage_namespace" {
  command = plan

  assert {
    condition = (
      contains(keys(local.platform_namespaces), "backstage") &&
      !contains(keys(try(local.platform_namespaces.backstage.labels, {})), "istio.io/dataplane-mode")
    )
    error_message = "Runtime onboarding must create Backstage's namespace without ambient mesh enrollment."
  }
}
