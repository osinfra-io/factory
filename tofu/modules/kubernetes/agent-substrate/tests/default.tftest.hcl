# Test
# https://opentofu.org/docs/cli/commands/test

mock_provider "helm" {}

run "default_regional" {
  command = apply

  module {
    source = "./tests/fixtures/default/regional"
  }

  assert {
    condition     = output.namespace == "ate-system"
    error_message = "The module must expose the fixture's explicitly supplied namespace."
  }

  assert {
    condition     = output.api_endpoint == "dns:///api.ate-system.svc:443"
    error_message = "The API endpoint must be derived from the namespace for kagent."
  }
}

run "postgres_secrets" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    namespace            = "ate-system"
    object_store_backend = "rustfs"
    rustfs_access_key    = "test-access"
    rustfs_secret_key    = "test-secret"
  }

  assert {
    condition = (
      yamldecode(helm_release.substrate.values[0]).postgres.ownerConnectionStringSecretRef.name == "substrate-postgres-owner" &&
      yamldecode(helm_release.substrate.values[0]).postgres.readWriteConnectionStringSecretRef.name == "substrate-postgres-readwrite"
    )
    error_message = "Agent Substrate must read its PostgreSQL connection strings from the existing Secrets."
  }
}

run "atelet_release_and_router_allowlist" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    ingress_allowed_spiffe_ids = ["spiffe://cluster.local/ns/kagent/sa/kagent-controller"]
    namespace                  = "ate-system"
    object_store_backend       = "rustfs"
    rustfs_access_key          = "test-access"
    rustfs_secret_key          = "test-secret"
  }

  assert {
    condition = (
      yamldecode(helm_release.substrate.values[0]).atelet.enabled == false &&
      yamldecode(helm_release.substrate_atelet.values[0]).objectStore.credentialsSecret == "rustfs-credentials"
    )
    error_message = "atelet must be a separate release with the bundled atelet disabled."
  }

  assert {
    condition     = alltrue([for v in helm_release.substrate.set_sensitive : v.type == "literal"])
    error_message = "RustFS credentials must be passed as literals so Helm does not parse their characters."
  }

  assert {
    condition     = yamldecode(helm_release.substrate.values[0]).atenetRouter.ingressAllowedSPIFFEIDs == ["spiffe://cluster.local/ns/kagent/sa/kagent-controller"]
    error_message = "The router allowlist must come from the caller and stay default-deny when empty."
  }
}

run "gcs_object_store_backend" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    namespace                                   = "ate-system"
    object_store_backend                        = "gcs"
    object_store_snapshot_location              = "gs://agent-substrate-snapshots/"
    object_store_transfer_service_account_email = "agent-substrate-transfer@example-project.iam.gserviceaccount.com"
  }

  assert {
    condition = (
      yamldecode(helm_release.substrate.values[0]).rustfs.enabled == false &&
      yamldecode(helm_release.substrate.values[0]).atelet.storageBackend == "gcs" &&
      yamldecode(helm_release.substrate.values[0]).ateApi.snapshotLocation == "gs://agent-substrate-snapshots/" &&
      yamldecode(helm_release.substrate.values[0]).objectStorePlugin.transferServiceAccount == "agent-substrate-transfer@example-project.iam.gserviceaccount.com"
    )
    error_message = "The GCS backend must disable RustFS and wire atelet's storage backend, snapshot location, and transfer service account."
  }

  assert {
    condition     = length(helm_release.substrate.set_sensitive) == 0
    error_message = "GCS snapshot storage must not pass RustFS static credentials."
  }

  assert {
    condition     = yamldecode(helm_release.substrate_atelet.values[0]).objectStore.backend == "gcs"
    error_message = "The GCS backend must configure the separate atelet release's own objectStore.backend, which it reads independently of the main chart's atelet.storageBackend."
  }

  assert {
    condition = (
      contains(yamldecode(helm_release.substrate.values[0]).objectStorePlugin.extraEnv, {
        name  = "AGENT_SUBSTRATE_SNAPSHOT_LOCATION"
        value = "gs://agent-substrate-snapshots/"
      }) &&
      contains(yamldecode(helm_release.substrate.values[0]).objectStorePlugin.extraEnv, {
        name  = "AGENT_SUBSTRATE_TRANSFER_SERVICE_ACCOUNT"
        value = "agent-substrate-transfer@example-project.iam.gserviceaccount.com"
      }) &&
      yamldecode(helm_release.substrate_atelet.values[0]).objectStorePlugin.extraEnv == yamldecode(helm_release.substrate.values[0]).objectStorePlugin.extraEnv
    )
    error_message = "Both releases must bake the snapshot location and transfer service account into pod-template env vars so changing either triggers a rollout, since the ConfigMap-sourced values alone do not."
  }
}

run "gcs_object_store_backend_requires_snapshot_location" {
  command = plan

  expect_failures = [
    var.object_store_snapshot_location,
  ]

  module {
    source = "./regional"
  }

  variables {
    namespace                                   = "ate-system"
    object_store_backend                        = "gcs"
    object_store_transfer_service_account_email = "agent-substrate-transfer@example-project.iam.gserviceaccount.com"
  }
}

run "gcs_object_store_backend_requires_transfer_service_account" {
  command = plan

  expect_failures = [
    var.object_store_transfer_service_account_email,
  ]

  module {
    source = "./regional"
  }

  variables {
    namespace                      = "ate-system"
    object_store_backend           = "gcs"
    object_store_snapshot_location = "gs://agent-substrate-snapshots/"
  }
}

run "rustfs_object_store_backend_requires_credentials" {
  command = plan

  expect_failures = [
    var.rustfs_access_key,
    var.rustfs_secret_key,
  ]

  module {
    source = "./regional"
  }

  variables {
    namespace            = "ate-system"
    object_store_backend = "rustfs"
  }
}
