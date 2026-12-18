# authentik is one logical service, so it is configured once per environment rather than per cluster.
module "authentik_config" {
  source = "../../../modules/kubernetes/authentik/config"

  application_groups = local.application_groups
  authentik_url      = local.authentik_url

  backstage_application_icon = "https://docs.osinfra.io/img/authentik/applications/backstage.svg"
  backstage_base_url         = local.backstage_base_url
  branding = {
    domain     = local.authentik_hostname
    flow_title = local.flow_title
    title      = local.brand_title
  }

  browser_group_policy_bindings       = local.browser_group_policy_bindings
  flux_additional_redirect_uris       = local.flux_additional_redirect_uris
  flux_application_icon               = "https://docs.osinfra.io/img/authentik/applications/flux.svg"
  flux_hostname                       = local.flux_hostname
  flux_regional_hostnames             = local.flux_regional_hostnames
  google_internal_domains             = ["osinfra.io"]
  google_oauth_client_id              = var.google_oauth_client_id
  google_oauth_client_secret          = var.google_oauth_client_secret
  kagent_additional_redirect_uris     = local.kagent_additional_redirect_uris
  kagent_application_icon             = "https://docs.osinfra.io/img/authentik/applications/kagent.svg"
  kagent_hostname                     = local.kagent_hostname
  kagent_regional_hostnames           = local.kagent_regional_hostnames
  manage_default_authentication_stage = true
  openbao_application_icon            = "https://docs.osinfra.io/img/authentik/applications/openbao.svg"
  openbao_hostname                    = local.openbao_hostname
  redirect_uris                       = local.redirect_uris
  superuser_group_keys                = local.superuser_group_keys
}

module "team_access" {
  source = "../../../modules/kubernetes/authentik/config/team-access"

  environment = module.core_helpers.environment
  teams       = var.teams
}

module "authentik_regional_config" {
  source = "../../../modules/kubernetes/authentik/regional/config"

  authentik_url      = local.authentik_url
  namespace          = local.namespace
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
    command = "CGO_ENABLED=0 GOCACHE=/tmp/factory-go-cache GOTOOLCHAIN=local GO111MODULE=off /opt/factory-go/bin/go run ${module.authentik_config.blueprint_apply_script}"

    environment = {
      AUTHENTIK_API_URL           = local.authentik_url
      AUTHENTIK_BLUEPRINT_CONTENT = each.value.content
      AUTHENTIK_BLUEPRINT_CONTEXT = jsonencode(each.value.context)
      AUTHENTIK_TOKEN             = local.authentik_token
    }
  }
}
