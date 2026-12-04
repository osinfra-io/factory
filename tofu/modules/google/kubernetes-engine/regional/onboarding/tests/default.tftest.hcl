# Test
# https://opentofu.org/docs/cli/commands/test

mock_provider "google" {
  mock_data "google_service_account" {
    defaults = {
      email = "mock-workload-identity@mock.iam.gserviceaccount.com"
    }
  }
}

mock_provider "kubernetes" {}

run "namespace_annotations" {
  command = apply

  variables {
    namespaces = {
      namespace-a = {
        annotations = {
          "example.com/managed-by" = "factory"
        }

        google_service_account = "mock-admin@mock.iam.gserviceaccount.com"
      }
    }

    workload_identity_service_account_emails = {
      namespace-a = "mock-workload-identity@mock.iam.gserviceaccount.com"
    }
  }

  assert {
    condition     = module.namespaces.namespaces["namespace-a"].annotations["example.com/managed-by"] == "factory"
    error_message = "Namespace annotations must be applied from the namespace input."
  }

  assert {
    condition = (
      kubernetes_role_v1.namespace_admins["namespace-a"].metadata[0].namespace == "namespace-a" &&
      kubernetes_role_binding_v1.namespace_admins["namespace-a"].metadata[0].namespace == "namespace-a" &&
      kubernetes_service_account_v1.workload_identities["namespace-a"].metadata[0].namespace == "namespace-a" &&
      kubernetes_service_account_v1.workload_identities["namespace-a"].metadata[0].annotations["iam.gke.io/gcp-service-account"] == "mock-workload-identity@mock.iam.gserviceaccount.com"
    )
    error_message = "Workload identity and RBAC resources must remain bound to their onboarding namespace."
  }
}

run "platform_namespaces_without_identities" {
  command = plan

  variables {
    platform_namespaces = {
      authentik = {
        labels = { "istio.io/dataplane-mode" = "ambient" }
      }
    }
    workload_identity_service_account_emails = {}
  }

  assert {
    condition     = module.namespaces.namespaces["authentik"].labels["istio.io/dataplane-mode"] == "ambient" && length(kubernetes_service_account_v1.workload_identities) == 0
    error_message = "Platform namespaces must not require GCP workload identities."
  }
}

run "disabled_with_workloads" {
  command = plan

  variables {
    enabled = false
    namespaces = {
      namespace-a = {
        google_service_account = "mock-admin@mock.iam.gserviceaccount.com"
      }
    }
    workload_identity_service_account_emails = {}
  }

  assert {
    condition = (
      length(module.namespaces.namespaces) == 0 &&
      length(data.google_service_account.workload_identities) == 0 &&
      length(kubernetes_role_v1.namespace_admins) == 0 &&
      length(kubernetes_role_binding_v1.namespace_admins) == 0 &&
      length(kubernetes_service_account_v1.workload_identities) == 0
    )
    error_message = "Disabled onboarding must not create namespace, identity, or RBAC resources."
  }
}
