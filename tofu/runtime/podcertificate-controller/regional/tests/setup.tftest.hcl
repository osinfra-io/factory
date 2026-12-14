mock_provider "google" {
  mock_data "google_client_config" {
    defaults = {
      access_token = "test-token"
    }
  }
}

mock_provider "helm" {}
mock_provider "kubernetes" {}

variables {
  bucket       = "fixture-state"
  image_digest = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
}

override_data {
  target = data.terraform_remote_state.cluster
  values = {
    outputs = {
      clusters = {
        primary = {
          artifact_registry = "us-east1-docker.pkg.dev/example-project/factory"
          ca_certificate    = "dGVzdA=="
          endpoint          = "127.0.0.1"
        }
      }
    }
  }
}

run "setup_job_image" {
  command = plan

  assert {
    condition     = kubernetes_job_v1.setup["this"].spec[0].template[0].spec[0].container[0].image == "us-east1-docker.pkg.dev/example-project/factory/podcertificate-controller-setup@${var.image_digest}"
    error_message = "The setup Job must run the podcertificate-controller-setup image at the caller's digest, from the cluster's own Artifact Registry."
  }

  assert {
    condition     = kubernetes_job_v1.setup["this"].spec[0].template[0].spec[0].service_account_name == kubernetes_service_account_v1.setup["this"].metadata[0].name
    error_message = "The setup Job must run as its own least-privilege ServiceAccount."
  }

  assert {
    condition     = kubernetes_role_v1.setup["this"].metadata[0].namespace == "podcertificate-controller-system"
    error_message = "The setup Job's Role must be scoped to the podcertificate-controller-system namespace only."
  }
}

run "setup_job_rerun_on_digest_change" {
  command = plan

  variables {
    image_digest = "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  }

  assert {
    condition     = can(regex("^podcertificate-controller-pools-setup-[0-9a-f]{10}$", kubernetes_job_v1.setup["this"].metadata[0].name))
    error_message = "The Job name must stay hash-suffixed when the image digest changes."
  }
}

run "invalid_image_digest_rejected" {
  command = plan

  variables {
    image_digest = "latest"
  }

  expect_failures = [var.image_digest]
}
