locals {
  authentik_config = data.terraform_remote_state.authentik_config.outputs

  backstage_base_url = "https://${local.backstage_hostname}"

  backstage_github_app = lookup(var.teams.factory.backstage.github_apps, coalesce(module.core_helpers.environment, "unsupported"), null)

  backstage_github_app_client_id = local.backstage_github_app == null ? "" : local.backstage_github_app.client_id

  backstage_github_app_id = local.backstage_github_app == null ? "" : local.backstage_github_app.id

  backstage_hostname = "backstage.${local.istio_global.environment_domain}"

  global = data.terraform_remote_state.global.outputs

  image_parts = split("/", local.cluster.artifact_registry)

  image_registry = local.image_parts[0]

  image_repository = "${join("/", slice(local.image_parts, 1, length(local.image_parts)))}/backstage"

  istio_global = data.terraform_remote_state.istio_global.outputs

  pod_annotations = {
    "factory.osinfra.io/secret-checksum" = nonsensitive(sha256(jsonencode(local.secret_env)))
  }

  secret_env = {
    AUTH_OIDC_CLIENT_ID                 = local.authentik_config.backstage_client_id
    AUTH_OIDC_CLIENT_SECRET             = local.authentik_config.backstage_client_secret
    AUTH_OIDC_METADATA_URL              = "${local.authentik_config.backstage_issuer_url}.well-known/openid-configuration"
    AUTH_SESSION_SECRET                 = local.global.session_secret
    BACKSTAGE_BASE_URL                  = local.backstage_base_url
    BACKSTAGE_GITHUB_SCAFFOLDER_ENABLED = "true"
    GITHUB_APP_CLIENT_ID                = local.backstage_github_app_client_id
    GITHUB_APP_CLIENT_SECRET            = var.github_app_client_secret
    GITHUB_APP_ID                       = local.backstage_github_app_id
    GITHUB_APP_PRIVATE_KEY              = var.github_app_private_key
    GITHUB_APP_WEBHOOK_SECRET           = var.github_app_webhook_secret
    POSTGRES_HOST                       = "127.0.0.1"
    POSTGRES_PASSWORD                   = local.global.database_password
    POSTGRES_PORT                       = "5432"
    POSTGRES_USER                       = "backstage"
  }

  service_account_annotations = {
    "iam.gke.io/gcp-service-account" = local.global.cloud_sql_service_account_email
  }

  service_annotations = {
    "cloud.google.com/backend-config" = jsonencode({ default = "backstage-backend" })
    "cloud.google.com/neg"            = jsonencode({ ingress = true })
  }

  stage = "backstage"

  terraform_remote_state_authentik_config_workspace = "runtime-authentik-config-${coalesce(module.core_helpers.environment, "unsupported")}"

  terraform_remote_state_global_workspace = "runtime-backstage-${coalesce(module.core_helpers.environment, "unsupported")}"

  terraform_remote_state_istio_global_workspace = "runtime-istio-${coalesce(module.core_helpers.environment, "unsupported")}"
}
