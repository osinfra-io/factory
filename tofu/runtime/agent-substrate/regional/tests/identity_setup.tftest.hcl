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

override_data {
  target = data.terraform_remote_state.global
  values = {
    outputs = {
      cloud_sql_connection_name                   = "project:region:instance"
      cloud_sql_private_ip_address                = "10.0.0.5"
      cloud_sql_service_account_email             = "agent-substrate@example-project.iam.gserviceaccount.com"
      database_name                               = "substrate"
      object_store_snapshot_location              = "gs://agent-substrate-snapshots/"
      object_store_transfer_service_account_email = "agent-substrate-transfer@example-project.iam.gserviceaccount.com"
      owner_user                                  = "substrate_owner_user"
      postgres_setup_env = {
        ADMIN_PASSWORD     = "admin-password"
        OWNER_PASSWORD     = "owner-password"
        READWRITE_PASSWORD = "readwrite-password"
      }
      read_write_user = "substrate_readwrite_user"
      secret_env = {
        ownerConnectionString     = "postgresql://substrate_owner_user:owner-password@127.0.0.1:5432/substrate?sslmode=disable"
        readWriteConnectionString = "postgresql://substrate_readwrite_user:readwrite-password@127.0.0.1:5432/substrate?sslmode=disable"
      }
    }
  }
}

run "identity_setup_job_image" {
  command = plan

  assert {
    condition     = kubernetes_job_v1.identity_setup["this"].spec[0].template[0].spec[0].container[0].image == "us-east1-docker.pkg.dev/example-project/factory/podcertificate-controller-setup@${var.image_digest}"
    error_message = "The identity setup Job must run the podcertificate-controller-setup image at the caller's digest, from the cluster's own Artifact Registry."
  }

  assert {
    condition     = kubernetes_job_v1.identity_setup["this"].spec[0].template[0].spec[0].service_account_name == kubernetes_service_account_v1.identity_setup["this"].metadata[0].name
    error_message = "The identity setup Job must run as its own least-privilege ServiceAccount."
  }

  assert {
    condition     = kubernetes_role_v1.identity_setup["this"].metadata[0].namespace == "ate-system"
    error_message = "The identity setup Job's Role must be scoped to the ate-system namespace only."
  }
}
