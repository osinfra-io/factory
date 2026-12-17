# authentik Application
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/application

resource "authentik_application" "backstage" {
  lifecycle {
    enabled = local.backstage_oidc_enabled
  }

  group              = "Zonal: us-east1-b"
  meta_icon          = var.backstage_application_icon
  meta_launch_url    = var.backstage_base_url
  name               = "Backstage"
  policy_engine_mode = "all"
  protocol_provider  = authentik_provider_oauth2.backstage.id
  slug               = "backstage"
}

resource "authentik_application" "browser" {
  depends_on = [
    authentik_group.all,
    authentik_group.application,
    authentik_group.browser,
  ]

  for_each = var.browser_group_policy_bindings

  group              = each.value.group
  meta_hide          = each.value.hidden
  meta_icon          = each.value.icon
  meta_launch_url    = each.value.launch_url
  name               = local.browser_application_names[each.key]
  policy_engine_mode = "all"
  protocol_provider  = authentik_provider_proxy.browser[each.key].id
  slug               = local.browser_application_slugs[each.key]
}

resource "authentik_application" "cli" {
  lifecycle {
    enabled = local.cli_oidc_enabled
  }

  group             = "Global"
  name              = "Factory CLI"
  protocol_provider = authentik_provider_oauth2.cli.id
  slug              = "factory-cli"
}

resource "authentik_application" "gateway" {
  lifecycle {
    enabled = var.gateway_oidc_enabled
  }

  meta_launch_url   = var.application_launch_url
  name              = var.application_name
  protocol_provider = authentik_provider_oauth2.gateway.id
  slug              = var.application_slug
}

resource "authentik_application" "openbao" {
  lifecycle {
    enabled = local.openbao_oidc_enabled
  }

  group             = "Zonal: us-east1-b"
  meta_icon         = var.openbao_application_icon
  name              = "OpenBao"
  protocol_provider = authentik_provider_oauth2.openbao.id
  slug              = "openbao"
}

resource "authentik_application" "flux" {
  lifecycle {
    enabled = local.flux_oidc_enabled
  }

  group             = "Global"
  meta_icon         = var.flux_application_icon
  meta_launch_url   = local.flux_launch_url
  name              = "Flux"
  protocol_provider = authentik_provider_oauth2.flux.id
  slug              = "flux"
}

resource "authentik_application" "flux_regional" {
  for_each = local.flux_oidc_enabled ? var.flux_regional_hostnames : {}

  group             = "Zonal: ${each.key}"
  meta_icon         = var.flux_application_icon
  meta_launch_url   = "https://${each.value}/"
  name              = "Flux"
  protocol_provider = authentik_provider_oauth2.flux_regional[each.key].id
  slug              = "flux-${each.key}"
}

resource "authentik_application" "kagent" {
  lifecycle {
    enabled = local.kagent_oidc_enabled
  }

  group             = "Global"
  meta_icon         = var.kagent_application_icon
  meta_launch_url   = local.kagent_launch_url
  name              = "kagent"
  protocol_provider = authentik_provider_oauth2.kagent.id
  slug              = "kagent"
}

resource "authentik_application" "kagent_regional" {
  for_each = local.kagent_oidc_enabled ? var.kagent_regional_hostnames : {}

  group             = "Zonal: ${each.key}"
  meta_icon         = var.kagent_application_icon
  meta_launch_url   = "https://${each.value}/"
  name              = "kagent"
  protocol_provider = authentik_provider_oauth2.kagent_regional[each.key].id
  slug              = "kagent-${each.key}"
}

# authentik Brand
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/brand

# authentik allows a single default brand. The built-in brand ships as the default, so callers import
# it here and demote it before the osinfra.io brand takes over.
resource "authentik_brand" "built_in" {
  lifecycle {
    enabled = local.branding_enabled
  }

  branding_favicon = "/static/dist/assets/icons/icon.png"
  branding_logo    = "/static/dist/assets/icons/icon_left_brand.svg"
  default          = false
  domain           = local.built_in_brand_domain
}

resource "authentik_brand" "this" {
  depends_on = [authentik_brand.built_in]

  lifecycle {
    enabled = local.branding_enabled
  }

  attributes          = local.brand_attributes
  branding_custom_css = local.brand_custom_css_api
  branding_favicon    = "https://docs.osinfra.io/img/mirko-transparent.png"
  branding_logo       = "https://docs.osinfra.io/img/osinfra-logo-full.png"
  branding_title      = var.branding.title
  default             = true
  domain              = var.branding.domain
  flow_authentication = authentik_flow.authentication.uuid
}

# authentik Flow
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/flow

resource "authentik_flow" "authentication" {
  lifecycle {
    enabled = local.branding_enabled
  }

  authentication     = "none"
  compatibility_mode = false
  denied_action      = "message_continue"
  designation        = "authentication"
  layout             = "stacked"
  name               = var.branding.flow_title
  slug               = "osinfra-authentication-flow"
  title              = var.branding.flow_title
}

resource "authentik_flow" "google_authentication" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  authentication = "require_unauthenticated"
  designation    = "authentication"
  name           = "Google Source Authentication"
  slug           = "google-source-authentication"
  title          = "Google Source Authentication"
}

# Dedicated prompt-free enrollment flow for the Google source, kept separate from
# default-source-enrollment so JIT-created Google users always land in
# authentik_group.all, without changing the enrollment behavior of any other source.
resource "authentik_flow" "google_enrollment" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  designation = "enrollment"
  name        = "Google Source Enrollment"
  slug        = "google-source-enrollment"
  title       = "Google Source Enrollment"
}

# authentik Flow Stage Binding
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/flow_stage_binding

resource "authentik_flow_stage_binding" "authentication_stages" {
  for_each = local.authentication_stage_bindings

  evaluate_on_plan     = false
  order                = each.value.order
  re_evaluate_policies = true
  stage                = data.authentik_stage.authentication_stages[each.key].id
  target               = authentik_flow.authentication.uuid
}

resource "authentik_flow_stage_binding" "google_authentication" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  order  = 0
  stage  = authentik_stage_user_write.google_authentication.id
  target = authentik_flow.google_authentication.uuid
}

resource "authentik_flow_stage_binding" "google_authentication_login" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  order  = 1
  stage  = authentik_stage_user_login.google_enrollment.id
  target = authentik_flow.google_authentication.uuid
}

resource "authentik_flow_stage_binding" "google_enrollment" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  order  = 0
  stage  = authentik_stage_user_write.google_enrollment.id
  target = authentik_flow.google_enrollment.uuid
}

resource "authentik_flow_stage_binding" "google_enrollment_login" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  order  = 1
  stage  = authentik_stage_user_login.google_enrollment.id
  target = authentik_flow.google_enrollment.uuid
}

# authentik Group
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/group

# Every active user (regardless of provisioning source) belongs here; route_auth_policies can
# grant baseline access platform-wide by requiring this group.
resource "authentik_group" "all" {
  is_superuser = false
  name         = local.all_group_name
  users        = local.all_group_user_ids
}

resource "authentik_group" "application" {
  for_each = var.application_groups

  attributes   = local.application_group_attributes[each.key]
  is_superuser = local.authentik_group_application_is_superuser_by_instance[each.key]
  name         = each.value.name
  users        = local.application_group_users[each.key]
}

resource "authentik_group" "browser" {
  for_each = local.browser_groups

  is_superuser = false
  name         = each.value.group
}

# authentik Policy Binding
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/policy_binding

resource "authentik_policy_binding" "backstage_internal" {
  lifecycle {
    enabled = local.backstage_oidc_enabled
  }

  failure_result = false
  order          = 0
  policy         = authentik_policy_expression.backstage_internal.id
  target         = authentik_application.backstage.uuid
}

resource "authentik_policy_binding" "browser_access" {
  for_each = var.browser_group_policy_bindings

  failure_result = false
  order          = 0
  policy         = authentik_policy_expression.browser_access[local.browser_access_policy_names[each.key]].id
  target         = authentik_application.browser[each.key].uuid
}

# authentik Expression Policy
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/policy_expression

resource "authentik_policy_expression" "backstage_internal" {
  lifecycle {
    enabled = local.backstage_oidc_enabled
  }

  expression = "return request.user.is_active and request.user.type == 'internal'"
  name       = "backstage-internal-users"
}

resource "authentik_policy_expression" "browser_access" {
  for_each = local.browser_access_policies

  expression = local.browser_access_policy_expressions[each.key]
  name       = each.key
}

resource "authentik_policy_expression" "google_authentication_sso" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  expression = "return ak_is_sso_flow"
  name       = "google-source-authentication-require-sso"
}

# authentik Property Mapping Provider Scope
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/property_mapping_provider_scope

resource "authentik_property_mapping_provider_scope" "backstage_identity" {
  lifecycle {
    enabled = local.backstage_oidc_enabled
  }

  expression = local.backstage_identity_mapping_expression
  name       = "backstage-verified-google-identity"
  scope_name = "factory_identity"
}

resource "authentik_property_mapping_provider_scope" "google_proxy" {
  lifecycle {
    enabled = local.application_groups_enabled
  }

  expression = local.google_proxy_mapping_expression
  name       = "gateway-verified-google-proxy-identity"
  scope_name = "ak_proxy"
}

resource "authentik_property_mapping_provider_scope" "groups" {
  expression = <<-EOT
    return {"groups": [group.name for group in request.user.ak_groups.all()]}
  EOT

  name       = "gateway-groups-claim"
  scope_name = "groups"
}

resource "authentik_property_mapping_provider_scope" "roles" {
  expression = <<-EOT
    return {"roles": [group.name for group in request.user.ak_groups.all()]}
  EOT

  name       = "gateway-roles-claim"
  scope_name = "roles"
}

# authentik OAuth Source Property Mapping
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/property_mapping_source_oauth

resource "authentik_property_mapping_source_oauth" "google_application_groups" {
  lifecycle {
    enabled = local.application_groups_enabled
  }

  expression = local.google_group_mapping_expression
  name       = "google-source-team-application-groups"
}

resource "authentik_property_mapping_source_oauth" "google_username" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  expression = local.google_identity_mapping_expression
  name       = "google-source-email-as-username"
}

# authentik OAuth2 Provider
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/provider_oauth2

resource "authentik_provider_oauth2" "backstage" {
  lifecycle {
    enabled = local.backstage_oidc_enabled
  }

  allowed_redirect_uris = local.backstage_redirect_uris
  authorization_flow    = data.authentik_flow.authorization.id
  client_id             = "backstage"
  client_type           = "confidential"
  grant_types           = ["authorization_code", "refresh_token"]
  invalidation_flow     = data.authentik_flow.invalidation.id
  issuer_mode           = "per_provider"
  name                  = "backstage"

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
    data.authentik_property_mapping_provider_scope.offline_access.id,
    authentik_property_mapping_provider_scope.backstage_identity.id,
  ]

  signing_key = data.authentik_certificate_key_pair.signing.id
  sub_mode    = "user_uuid"
}

# The Factory CLI signs users in with the OAuth2 authorization code flow with PKCE on a loopback redirect, so it holds no secret. Its access
# tokens are accepted by the browser proxy providers listed in cli_oidc_browser_keys.
resource "authentik_provider_oauth2" "cli" {
  lifecycle {
    enabled = local.cli_oidc_enabled
  }

  allowed_redirect_uris = [
    {
      matching_mode     = "regex"
      redirect_uri_type = "authorization"
      url               = "^http://127\\.0\\.0\\.1:[0-9]+/callback$"
    }
  ]

  authorization_flow = data.authentik_flow.authorization.id
  client_id          = "factory-cli"
  client_type        = "public"
  grant_types        = ["authorization_code", "refresh_token"]
  invalidation_flow  = data.authentik_flow.invalidation.id
  issuer_mode        = "per_provider"
  name               = "factory-cli"

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
    data.authentik_property_mapping_provider_scope.offline_access.id,
    authentik_property_mapping_provider_scope.groups.id,
  ]

  signing_key = data.authentik_certificate_key_pair.signing.id
  sub_mode    = "user_email"
}

resource "authentik_provider_oauth2" "gateway" {
  lifecycle {
    enabled = var.gateway_oidc_enabled
  }

  allowed_redirect_uris = var.redirect_uris
  authorization_flow    = data.authentik_flow.authorization.id
  client_id             = var.client_id
  client_type           = "confidential"
  invalidation_flow     = data.authentik_flow.invalidation.id
  issuer_mode           = "per_provider"
  name                  = var.application_slug

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
    authentik_property_mapping_provider_scope.groups.id,
    authentik_property_mapping_provider_scope.roles.id,
  ]

  signing_key = data.authentik_certificate_key_pair.signing.id
  sub_mode    = "user_email"
}

resource "authentik_provider_oauth2" "openbao" {
  lifecycle {
    enabled = local.openbao_oidc_enabled
  }

  allowed_redirect_uris = local.openbao_redirect_uris
  authorization_flow    = data.authentik_flow.authorization.id
  client_id             = "openbao"
  client_type           = "confidential"
  grant_types           = ["authorization_code"]
  invalidation_flow     = data.authentik_flow.invalidation.id
  issuer_mode           = "per_provider"
  name                  = "openbao"

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
    authentik_property_mapping_provider_scope.groups.id,
    authentik_property_mapping_provider_scope.roles.id,
  ]

  signing_key = data.authentik_certificate_key_pair.signing.id
  sub_mode    = "user_uuid"
}

resource "authentik_provider_oauth2" "flux" {
  lifecycle {
    enabled = local.flux_oidc_enabled
  }

  allowed_redirect_uris = local.flux_redirect_uris
  authorization_flow    = data.authentik_flow.authorization.id
  client_id             = "flux"
  client_type           = "confidential"
  grant_types           = ["authorization_code", "refresh_token"]
  invalidation_flow     = data.authentik_flow.invalidation.id
  issuer_mode           = "per_provider"
  name                  = "flux"

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
    authentik_property_mapping_provider_scope.groups.id,
  ]

  signing_key = data.authentik_certificate_key_pair.signing.id
  sub_mode    = "user_email"
}

# authentik enforces a one-to-one Application-to-Provider relationship, so the Zonal dashboard
# tiles below can't share authentik_provider_oauth2.flux with the Global tile. Flux's actual OIDC
# login (tofu/runtime/flux/regional/main.tofu) only ever consumes that shared provider's client ID
# and secret across every zone, so these per-zone providers back their tile's required
# protocol_provider field and are never used for authentication.
resource "authentik_provider_oauth2" "flux_regional" {
  for_each = local.flux_oidc_enabled ? var.flux_regional_hostnames : {}

  allowed_redirect_uris = [{
    matching_mode     = "strict"
    redirect_uri_type = "authorization"
    url               = "https://${each.value}/oauth2/callback"
  }]
  authorization_flow = data.authentik_flow.authorization.id
  client_id          = "flux-${each.key}"
  client_type        = "confidential"
  grant_types        = ["authorization_code", "refresh_token"]
  invalidation_flow  = data.authentik_flow.invalidation.id
  issuer_mode        = "per_provider"
  name               = "flux-${each.key}"

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
    authentik_property_mapping_provider_scope.groups.id,
  ]

  signing_key = data.authentik_certificate_key_pair.signing.id
  sub_mode    = "user_email"
}

resource "authentik_provider_oauth2" "kagent" {
  lifecycle {
    enabled = local.kagent_oidc_enabled
  }

  allowed_redirect_uris = local.kagent_redirect_uris
  authorization_flow    = data.authentik_flow.authorization.id
  client_id             = "kagent"
  client_type           = "confidential"
  grant_types           = ["authorization_code", "refresh_token"]
  invalidation_flow     = data.authentik_flow.invalidation.id
  issuer_mode           = "per_provider"
  name                  = "kagent"

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
    authentik_property_mapping_provider_scope.groups.id,
  ]

  signing_key = data.authentik_certificate_key_pair.signing.id
  sub_mode    = "user_email"
}

# authentik enforces a one-to-one Application-to-Provider relationship, so the Zonal dashboard
# tiles below can't share authentik_provider_oauth2.kagent with the Global tile. kagent's actual
# OIDC login (tofu/runtime/kagent/regional/main.tofu) only ever consumes that shared provider's
# client ID and secret across every zone, so these per-zone providers back their tile's required
# protocol_provider field and are never used for authentication.
resource "authentik_provider_oauth2" "kagent_regional" {
  for_each = local.kagent_oidc_enabled ? var.kagent_regional_hostnames : {}

  allowed_redirect_uris = [{
    matching_mode     = "strict"
    redirect_uri_type = "authorization"
    url               = "https://${each.value}/oauth2/callback"
  }]
  authorization_flow = data.authentik_flow.authorization.id
  client_id          = "kagent-${each.key}"
  client_type        = "confidential"
  grant_types        = ["authorization_code", "refresh_token"]
  invalidation_flow  = data.authentik_flow.invalidation.id
  issuer_mode        = "per_provider"
  name               = "kagent-${each.key}"

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
    authentik_property_mapping_provider_scope.groups.id,
  ]

  signing_key = data.authentik_certificate_key_pair.signing.id
  sub_mode    = "user_email"
}

# authentik Proxy Provider (forward-auth)
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/provider_proxy

resource "authentik_provider_proxy" "browser" {
  for_each = var.browser_group_policy_bindings

  access_token_validity    = "minutes=10"
  authorization_flow       = data.authentik_flow.authorization.id
  external_host            = each.value.host
  invalidation_flow        = data.authentik_flow.invalidation.id
  jwt_federation_providers = local.authentik_provider_proxy_browser_jwt_federation_providers_by_instance[each.key]
  mode                     = "forward_single"
  name                     = local.browser_provider_names[each.key]
  property_mappings        = local.browser_proxy_property_mapping_ids
}

# authentik Google OAuth Source
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/source_oauth

resource "authentik_source_oauth" "google" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  access_token_url    = "https://oauth2.googleapis.com/token"
  authentication_flow = local.google_authentication_flow_id
  authorization_url   = "https://accounts.google.com/o/oauth2/v2/auth"
  consumer_key        = var.google_oauth_client_id
  consumer_secret     = var.google_oauth_client_secret
  enrollment_flow     = authentik_flow.google_enrollment.uuid
  group_matching_mode = local.google_group_matching_mode
  name                = "Google"
  oidc_jwks_url       = "https://www.googleapis.com/oauth2/v3/certs"
  profile_url         = "https://openidconnect.googleapis.com/v1/userinfo"
  property_mappings   = local.google_source_property_mapping_ids
  provider_type       = "google"
  slug                = "google"
}

# authentik Stage
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/stage_identification

# The default authentication flow's identification stage is a pre-existing, shared object.
# Consumers import it while management is enabled and pass any independently managed source UUIDs
# so adding or removing Google preserves the stage and its complete source list.
resource "authentik_stage_identification" "default_authentication" {
  lifecycle {
    enabled = local.default_authentication_stage_managed
  }

  captcha_stage             = var.default_authentication_stage_settings.captcha_stage
  case_insensitive_matching = var.default_authentication_stage_settings.case_insensitive_matching
  enable_remember_me        = var.default_authentication_stage_settings.enable_remember_me
  enrollment_flow           = var.default_authentication_stage_settings.enrollment_flow
  name                      = local.default_authentication_identification_stage_name
  password_stage            = var.default_authentication_stage_settings.password_stage
  passwordless_flow         = var.default_authentication_stage_settings.passwordless_flow
  pretend_user_exists       = var.default_authentication_stage_settings.pretend_user_exists
  recovery_flow             = var.default_authentication_stage_settings.recovery_flow
  show_matched_user         = var.default_authentication_stage_settings.show_matched_user
  show_source_labels        = var.default_authentication_stage_settings.show_source_labels
  sources                   = local.default_authentication_stage_sources
  user_fields               = var.default_authentication_stage_settings.user_fields
  webauthn_stage            = var.default_authentication_stage_settings.webauthn_stage
}

# authentik Stage User Login
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/stage_user_login

resource "authentik_stage_user_login" "google_enrollment" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  name = "google-source-enrollment-user-login"
}

# authentik Stage User Write
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/resources/stage_user_write

resource "authentik_stage_user_write" "google_authentication" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  name               = "google-source-authentication-user-write"
  user_creation_mode = "never_create"
}

resource "authentik_stage_user_write" "google_enrollment" {
  lifecycle {
    enabled = local.google_oauth_enabled
  }

  create_users_as_inactive = false
  create_users_group       = authentik_group.all.id
  name                     = "google-source-enrollment-user-write"
  user_creation_mode       = "create_when_required"
}
