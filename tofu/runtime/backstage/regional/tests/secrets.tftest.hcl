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
  bucket                    = "fixture-state"
  github_app_client_secret  = "client-secret"
  github_app_private_key    = "private-key"
  github_app_webhook_secret = "webhook-secret"
  image_digest              = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  teams = {
    factory = {
      backstage = {
        github_apps = {
          sandbox = {
            client_id = "client-id"
            id        = "12345"
          }
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.cluster
  values = {
    outputs = {
      clusters = {
        primary = {
          artifact_registry = "registry.example.com/factory"
          ca_certificate    = "dGVzdA=="
          endpoint          = "127.0.0.1"
        }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.authentik_config
  values = {
    outputs = {
      backstage_client_id     = "oidc-client"
      backstage_client_secret = "oidc-secret"
      backstage_issuer_url    = "https://authentik.example.com/"
    }
  }
}

override_data {
  target = data.terraform_remote_state.global
  values = {
    outputs = {
      cloud_sql_connection_name       = "project:region:instance"
      cloud_sql_service_account_email = "backstage@example.com"
      database_password               = "database-password"
      ingress_address_name            = "backstage"
      session_secret                  = "session-secret"
    }
  }
}

override_data {
  target = data.terraform_remote_state.istio_global
  values = {
    outputs = {
      environment_domain         = "example.com"
      shared_ingress_policy_name = "shared-ingress"
      team_hostname              = "factory.example.com"
    }
  }
}

run "secret_checksum" {
  command = plan

  assert {
    condition = (
      local.pod_annotations["factory.osinfra.io/secret-checksum"] == nonsensitive(sha256(jsonencode(local.secret_env))) &&
      local.secret_env.GITHUB_APP_CLIENT_SECRET == "client-secret"
    )
    error_message = "The Backstage pod annotation must track the secret environment."
  }
}

run "rotated_secret_checksum" {
  command = plan

  variables {
    github_app_client_secret = "rotated-client-secret"
  }

  assert {
    condition = (
      local.pod_annotations["factory.osinfra.io/secret-checksum"] == nonsensitive(sha256(jsonencode(local.secret_env))) &&
      local.pod_annotations["factory.osinfra.io/secret-checksum"] != nonsensitive(sha256(jsonencode(merge(local.secret_env, { GITHUB_APP_CLIENT_SECRET = "client-secret" }))))
    )
    error_message = "Rotating a Backstage secret must change the pod annotation."
  }
}
