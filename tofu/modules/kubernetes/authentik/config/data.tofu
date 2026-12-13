# authentik Certificate Key Pair Data Source
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/data-sources/certificate_key_pair

data "authentik_certificate_key_pair" "signing" {
  name = var.signing_key_name
}

# authentik Flow Data Source
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/data-sources/flow

data "authentik_flow" "authorization" {
  slug = var.authorization_flow_slug
}

data "authentik_flow" "default_source_authentication" {
  slug = "default-source-authentication"
}

data "authentik_flow" "invalidation" {
  slug = var.invalidation_flow_slug
}

# authentik Expression Policy
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/data-sources/policy_expression

data "authentik_policy_expression" "authentication_stage_policies" {
  for_each = local.authentication_stage_policy_bindings

  name = each.value.policy_name
}

# authentik Property Mapping Provider Scope Data Source
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/data-sources/property_mapping_provider_scope

data "authentik_property_mapping_provider_scope" "email" {
  managed = "goauthentik.io/providers/oauth2/scope-email"
}

data "authentik_property_mapping_provider_scope" "entitlements" {
  managed = "goauthentik.io/providers/oauth2/scope-entitlements"
}

data "authentik_property_mapping_provider_scope" "offline_access" {
  lifecycle {
    enabled = local.offline_access_enabled
  }

  managed = "goauthentik.io/providers/oauth2/scope-offline_access"
}

data "authentik_property_mapping_provider_scope" "openid" {
  managed = "goauthentik.io/providers/oauth2/scope-openid"
}

data "authentik_property_mapping_provider_scope" "profile" {
  managed = "goauthentik.io/providers/oauth2/scope-profile"
}

data "authentik_property_mapping_provider_scope" "proxy" {
  managed = "goauthentik.io/providers/proxy/scope-proxy"
}

# authentik Stage Data Source
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/data-sources/stage

data "authentik_stage" "authentication_stages" {
  for_each = local.authentication_stage_bindings

  name = each.value.name
}

# authentik Users Data Source
# https://registry.terraform.io/providers/goauthentik/authentik/latest/docs/data-sources/users

data "authentik_users" "google" {
  lifecycle {
    enabled = local.application_groups_requested
  }
}
