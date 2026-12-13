mock_provider "helm" {}
mock_provider "kubernetes" {}

variables {
  authentik_client_id       = "backstage"
  authentik_client_secret   = "fixture-secret"
  authentik_gateway_ip      = "10.0.0.1"
  authentik_issuer_url      = "https://authentik.localhost/application/o/backstage/"
  github_app_client_secret  = "fixture-secret"
  github_app_private_key    = "fixture-key"
  github_app_webhook_secret = "fixture-webhook-secret"
  local_certificate         = "fixture-certificate"
  local_private_key         = "fixture-private-key"
}

run "local_backstage" {
  command = plan

  assert {
    condition = (
      nonsensitive(local.backstage_env.BACKSTAGE_BASE_URL) == "https://backstage.localhost:8443" &&
      nonsensitive(local.backstage_env.AUTH_OIDC_METADATA_URL) == "https://authentik.localhost/application/o/backstage/.well-known/openid-configuration" &&
      nonsensitive(local.backstage_env.BACKSTAGE_GITHUB_SCAFFOLDER_ENABLED) == "false" &&
      nonsensitive(local.backstage_env.GITHUB_APP_ID) == var.teams.factory.backstage.github_apps.sandbox.id &&
      nonsensitive(local.backstage_env.GITHUB_APP_CLIENT_ID) == var.teams.factory.backstage.github_apps.sandbox.client_id &&
      nonsensitive(local.backstage_env.POSTGRES_HOST) == "backstage-postgres.backstage.svc.cluster.local"
    )
    error_message = "The local fixture must use its dedicated ingress, authentik, local database, and read-only GitHub actions."
  }

  assert {
    condition = (
      kubernetes_service_v1.ingress.spec[0].port[0].port == 8443 &&
      kubernetes_stateful_set_v1.postgres.spec[0].volume_claim_template[0].spec[0].resources[0].requests["storage"] == "1Gi" &&
      strcontains(local.nginx_config, "proxy_pass http://backstage:7007")
    )
    error_message = "The local fixture must provide a dedicated HTTPS ingress and persistent PostgreSQL."
  }
}
