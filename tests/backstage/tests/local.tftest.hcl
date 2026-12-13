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
}

run "local_backstage" {
  command = plan

  assert {
    condition = (
      nonsensitive(local.backstage_env.BACKSTAGE_BASE_URL) == "https://backstage.localhost" &&
      nonsensitive(local.backstage_env.AUTH_OIDC_METADATA_URL) == "https://authentik.localhost/application/o/backstage/.well-known/openid-configuration" &&
      nonsensitive(local.backstage_env.BACKSTAGE_GITHUB_SCAFFOLDER_ENABLED) == "false" &&
      nonsensitive(local.backstage_env.GITHUB_APP_ID) == var.teams.factory.backstage.github_apps.sandbox.id &&
      nonsensitive(local.backstage_env.GITHUB_APP_CLIENT_ID) == var.teams.factory.backstage.github_apps.sandbox.client_id &&
      nonsensitive(local.backstage_env.POSTGRES_HOST) == "backstage-postgres.backstage.svc.cluster.local"
    )
    error_message = "The local fixture must use the shared gateway hostname, authentik, local database, and read-only GitHub actions."
  }

  assert {
    condition = (
      kubernetes_manifest.backstage_route.manifest.spec.hostnames == ["backstage.localhost"] &&
      kubernetes_manifest.backstage_route.manifest.spec.parentRefs[0].name == "gateway" &&
      kubernetes_manifest.backstage_route.manifest.spec.parentRefs[0].namespace == "istio-ingress" &&
      kubernetes_manifest.backstage_route.manifest.spec.rules[0].backendRefs[0].name == "backstage" &&
      kubernetes_manifest.backstage_route.manifest.spec.rules[0].backendRefs[0].port == 7007 &&
      kubernetes_stateful_set_v1.postgres.spec[0].volume_claim_template[0].spec[0].resources[0].requests["storage"] == "1Gi"
    )
    error_message = "The local fixture must route through the shared gateway to Backstage and retain persistent PostgreSQL."
  }
}
