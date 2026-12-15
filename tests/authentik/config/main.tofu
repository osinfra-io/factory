# authentik
# https://github.com/osinfra-io/factory

module "authentik_config" {
  source             = "../../../tofu/modules/kubernetes/authentik/config"
  application_groups = local.application_groups

  application_launch_url     = "https://dev.localhost/factory-health/auth"
  application_name           = "Development"
  application_slug           = "development-oidc"
  authentik_url              = "https://authentik.localhost"
  backstage_application_icon = "https://docs.osinfra.io/img/authentik/applications/backstage.svg"
  backstage_base_url         = "https://backstage.localhost"
  branding = {
    domain     = "authentik.localhost"
    flow_title = "Welcome to osinfra.io development!"
    title      = "osinfra.io | Development"
  }

  browser_group_policy_bindings       = local.browser_group_policy_bindings
  cli_oidc_browser_keys               = ["floor"]
  client_id                           = "development"
  flux_application_icon               = "https://docs.osinfra.io/img/authentik/applications/flux.svg"
  flux_hostname                       = "flux.localhost"
  gateway_oidc_enabled                = false
  google_internal_domains             = ["osinfra.io"]
  google_oauth_client_id              = var.google_oauth_client_id
  google_oauth_client_secret          = var.google_oauth_client_secret
  manage_default_authentication_stage = true
  openbao_application_icon            = "https://docs.osinfra.io/img/authentik/applications/openbao.svg"
  openbao_hostname                    = "openbao.localhost"

  redirect_uris = [
    {
      matching_mode = "strict"
      url           = "https://dev.localhost/oauth2/callback"
    },
  ]
  superuser_group_keys = local.superuser_group_keys
}

# Application Access
# https://github.com/osinfra-io/factory

module "team_access" {
  source = "../../../tofu/modules/kubernetes/authentik/config/team-access"

  environment = var.environment
  teams       = local.team_access_teams
}

module "authentik_regional_config" {
  source = "../../../tofu/modules/kubernetes/authentik/regional/config"

  authentik_url      = "https://authentik.localhost"
  namespace          = "authentik"
  proxy_provider_ids = module.authentik_config.proxy_provider_ids
}

# Terraform Data Resource
# https://opentofu.org/docs/language/resources/terraform-data/

# The authentik provider stores blueprint instances but does not apply them; the import API applies
# these references synchronously so policy bindings exist before the configuration apply completes.
resource "terraform_data" "authentication_policy_blueprints" {
  depends_on = [module.authentik_config]
  for_each   = module.authentik_config.authentication_policy_blueprints

  input            = each.value.content
  triggers_replace = each.value

  provisioner "local-exec" {
    command = "GO111MODULE=off go run ${module.authentik_config.blueprint_apply_script}"

    environment = {
      AUTHENTIK_API_URL           = "https://127.0.0.1:19443"
      AUTHENTIK_BLUEPRINT_CONTENT = each.value.content
      AUTHENTIK_BLUEPRINT_CONTEXT = jsonencode(each.value.context)
      AUTHENTIK_INSECURE          = "true"
      AUTHENTIK_TOKEN             = var.authentik_token
    }
  }
}
