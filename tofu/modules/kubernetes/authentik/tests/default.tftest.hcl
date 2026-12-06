# Test
# https://opentofu.org/docs/cli/commands/test

# Mock Providers
# https://opentofu.org/docs/cli/commands/test/#the-mock_provider-blocks

mock_provider "helm" {}
mock_provider "kubernetes" {}

mock_provider "authentik" {
  # Authentik provider primary keys are numeric; the proxy and OAuth2 provider IDs are
  # referenced as numbers by the application and outpost resources.
  mock_resource "authentik_application" {
    defaults = {
      id   = 3
      uuid = "00000000-0000-0000-0000-000000000003"
    }
  }

  mock_resource "authentik_flow" {
    defaults = {
      id   = "00000000-0000-0000-0000-000000000007"
      uuid = "00000000-0000-0000-0000-000000000007"
    }
  }

  mock_resource "authentik_flow_stage_binding" {
    defaults = {
      id = 8
    }
  }

  mock_resource "authentik_group" {
    defaults = {
      id = 4
    }
  }

  mock_resource "authentik_policy_binding" {
    defaults = {
      id = 5
    }
  }

  mock_resource "authentik_provider_oauth2" {
    defaults = {
      id = 1
    }
  }

  mock_resource "authentik_provider_proxy" {
    defaults = {
      id = 2
    }
  }

  mock_resource "authentik_property_mapping_source_oauth" {
    defaults = {
      id = 12
    }
  }

  mock_resource "authentik_source_oauth" {
    defaults = {
      id   = 6
      uuid = "00000000-0000-0000-0000-000000000006"
    }
  }

  mock_resource "authentik_stage_identification" {
    defaults = {
      id = 10
    }
  }

  mock_resource "authentik_stage_user_login" {
    defaults = {
      id = 11
    }
  }

  mock_resource "authentik_stage_user_write" {
    defaults = {
      id = 9
    }
  }

}

run "default_regional" {
  command = apply

  module {
    source = "./tests/fixtures/default/regional"
  }
}

run "proxy_defaults_converge" {
  command = apply

  module {
    source = "./config"
  }

  variables {
    google_oauth_client_id     = ""
    google_oauth_client_secret = ""
    authentik_url              = "https://authentik.example.com"
    openbao_hostname           = "openbao.example.com"
    default_authentication_stage_settings = {
      captcha_stage             = null
      case_insensitive_matching = true
      enable_remember_me        = false
      enrollment_flow           = null
      password_stage            = null
      passwordless_flow         = null
      pretend_user_exists       = true
      recovery_flow             = null
      show_matched_user         = true
      show_source_labels        = false
      user_fields               = ["email", "username"]
      webauthn_stage            = null
    }
    browser_group_policy_bindings = {
      "https://gateway.example.com" = {
        groups = ["all"]
        host   = "https://gateway.example.com"
      }
      "https://a.team.example.com" = {
        groups      = ["team: Admins"]
        host        = "https://a.team.example.com"
        policy_name = "team-browser-access"
      }
      "https://b.team.example.com" = {
        groups      = ["team: Admins"]
        hidden      = true
        host        = "https://b.team.example.com"
        policy_name = "team-browser-access"
      }
    }
  }

  assert {
    condition = (length(local.proxy_default_property_mapping_ids) == 5 &&
      toset(authentik_provider_proxy.browser["https://gateway.example.com"].property_mappings) == toset(local.proxy_default_property_mapping_ids) &&
    authentik_provider_proxy.browser["https://gateway.example.com"].access_token_validity == "minutes=10")
    error_message = "Browser forward-auth must retain all default mappings and bound cached claims to ten minutes."
  }

  assert {
    condition     = contains(authentik_provider_oauth2.openbao.grant_types, "authorization_code")
    error_message = "OpenBao OIDC login requires the authorization-code grant."
  }

  assert {
    condition = (
      length(authentik_policy_binding.browser_access) == 3 &&
      length(authentik_policy_expression.browser_access) == 2 &&
      authentik_policy_binding.browser_access["https://a.team.example.com"].policy == authentik_policy_expression.browser_access["team-browser-access"].id &&
      authentik_policy_binding.browser_access["https://b.team.example.com"].policy == authentik_policy_expression.browser_access["team-browser-access"].id &&
      authentik_application.browser["https://gateway.example.com"].policy_engine_mode == "all" &&
      !authentik_application.browser["https://a.team.example.com"].meta_hide &&
      authentik_provider_proxy.browser["https://a.team.example.com"].name == "a-team-example-com" &&
      authentik_application.browser["https://b.team.example.com"].meta_hide &&
      authentik_policy_expression.browser_access["gateway-example-com-browser-access"].name == "gateway-example-com-browser-access" &&
      !authentik_policy_binding.browser_access["https://gateway.example.com"].failure_result &&
      authentik_policy_binding.browser_access["https://gateway.example.com"].policy == authentik_policy_expression.browser_access["gateway-example-com-browser-access"].id &&
      authentik_policy_binding.browser_access["https://gateway.example.com"].target == authentik_application.browser["https://gateway.example.com"].uuid
    )
    error_message = "Each browser application must enforce its combined expression policy and fail closed on evaluation errors."
  }
}

run "google_identity_without_application_groups" {
  command = apply

  module {
    source = "./config"
  }

  variables {
    application_groups = {}
    authentik_url      = "https://authentik.example.com"
    branding = {
      domain     = "authentik.example.com"
      flow_title = "Welcome to osinfra.io test!"
      title      = "osinfra.io | Test"
    }
    default_authentication_stage_settings = {
      captcha_stage             = null
      case_insensitive_matching = true
      enable_remember_me        = false
      enrollment_flow           = null
      password_stage            = null
      passwordless_flow         = null
      pretend_user_exists       = true
      recovery_flow             = null
      show_matched_user         = true
      show_source_labels        = false
      user_fields               = ["email", "username"]
      webauthn_stage            = null
    }
    google_internal_domains             = ["osinfra.io"]
    google_oauth_client_id              = "test-client"
    google_oauth_client_secret          = "test-secret"
    manage_default_authentication_stage = true
  }

  assert {
    condition = (
      authentik_source_oauth.google.authentication_flow == authentik_flow.google_authentication.uuid &&
      authentik_flow_stage_binding.google_authentication.target == authentik_flow.google_authentication.uuid &&
      authentik_flow_stage_binding.google_authentication.stage == authentik_stage_user_write.google_authentication.id &&
      authentik_stage_user_write.google_authentication.user_creation_mode == "never_create" &&
      authentik_flow_stage_binding.google_authentication.order < authentik_flow_stage_binding.google_authentication_login.order &&
      authentik_flow_stage_binding.google_authentication_login.target == authentik_flow.google_authentication.uuid &&
      authentik_flow_stage_binding.google_authentication_login.stage == authentik_stage_user_login.google_enrollment.id
    )
    error_message = "Google sign-in without application groups must persist existing-user updates before login."
  }

  assert {
    condition = (
      toset(authentik_source_oauth.google.property_mappings) == toset([authentik_property_mapping_source_oauth.google_username.id]) &&
      authentik_property_mapping_source_oauth.google_username.expression == local.google_identity_mapping_expression &&
      strcontains(local.authentication_policy_blueprints.google_authentication_sso.content, "target: !KeyOf google-authentication-flow") &&
      local.authentication_policy_blueprints.google_authentication_sso.context.google_authentication_sso_policy_id == authentik_policy_expression.google_authentication_sso.id &&
      strcontains(local.authentication_policy_blueprints.google_authentication_sso.content, "failure_result: false") &&
      authentik_policy_expression.google_authentication_sso.name == "google-source-authentication-require-sso" &&
      authentik_policy_expression.google_authentication_sso.expression == "return ak_is_sso_flow"
    )
    error_message = "Identity-only Google sign-in must use the identity mapping and retain its SSO-only policy."
  }

  assert {
    condition = (
      strcontains(local.authentication_policy_blueprints.authentication_stage_policies.content, "target: !KeyOf password-binding") &&
      strcontains(local.authentication_policy_blueprints.authentication_stage_policies.content, "target: !KeyOf mfa-validation-binding") &&
      local.authentication_policy_blueprints.authentication_stage_policies.context.password_policy_id == data.authentik_policy_expression.authentication_stage_policies["password"].id &&
      local.authentication_policy_blueprints.authentication_stage_policies.context.mfa_validation_policy_id == data.authentik_policy_expression.authentication_stage_policies["mfa_validation"].id
    )
    error_message = "Authentication stage policies must resolve flow-stage targets through blueprint KeyOf references."
  }
}

run "google_identity_allowlist_removed_without_application_groups" {
  command = apply

  module {
    source = "./config"
  }

  variables {
    application_groups = {}
    authentik_url      = "https://authentik.example.com"
    default_authentication_stage_settings = {
      captcha_stage             = null
      case_insensitive_matching = true
      enable_remember_me        = false
      enrollment_flow           = null
      password_stage            = null
      passwordless_flow         = null
      pretend_user_exists       = true
      recovery_flow             = null
      show_matched_user         = true
      show_source_labels        = false
      user_fields               = ["email", "username"]
      webauthn_stage            = null
    }
    google_internal_domains             = []
    google_oauth_client_id              = "test-client"
    google_oauth_client_secret          = "test-secret"
    manage_default_authentication_stage = true
  }

  assert {
    condition = (
      authentik_source_oauth.google.authentication_flow == authentik_flow.google_authentication.uuid &&
      authentik_flow_stage_binding.google_authentication.stage == authentik_stage_user_write.google_authentication.id &&
      authentik_flow_stage_binding.google_authentication.target == authentik_flow.google_authentication.uuid &&
      length(output.google_authentication_user_write_stages) == 1 &&
      output.google_authentication_user_write_stages[0].user_creation_mode == "never_create" &&
      authentik_property_mapping_source_oauth.google_username.expression == local.google_identity_mapping_expression
    )
    error_message = "Clearing the domain allowlist must retain existing-user writes so the external classification is persisted on sign-in."
  }
}

run "google_enabled_instance_config" {
  command = apply

  module {
    source = "./tests/fixtures/default/config"
  }

  assert {
    condition     = output.browser_group_policy_binding_count == 1
    error_message = "The browser config must create one combined authorization policy binding per host."
  }

  assert {
    condition     = output.google_oauth_source_enabled == true
    error_message = "The Google Authentik source should be created when both OAuth credential variables are set."
  }

  assert {
    condition     = output.preserved_authentication_source == true
    error_message = "The Google Authentik source should preserve existing identification-stage sources."
  }

  assert {
    condition     = output.default_authentication_stage_managed == true
    error_message = "The shared default authentication stage should remain managed while Google is enabled."
  }
}

run "google_disabled_instance_config" {
  command = apply

  module {
    source = "./tests/fixtures/default/config"
  }

  variables {
    google_oauth_client_id     = ""
    google_oauth_client_secret = ""
  }

  assert {
    condition     = output.google_oauth_source_enabled == false
    error_message = "The Google Authentik source should be removed when both OAuth credential variables are cleared."
  }

  assert {
    condition     = output.default_authentication_stage_managed == true
    error_message = "The shared default authentication stage should remain managed after Google is disabled."
  }

  assert {
    condition     = output.preserved_authentication_source == true
    error_message = "Disabling Google should preserve independently managed identification-stage sources."
  }
}

run "managed_application_membership" {
  command = apply

  module {
    source = "./tests/fixtures/default/config"
  }

  variables {
    superuser_group_keys = ["runtime-authentik-admins"]
    application_groups = {
      runtime-authentik-admins = {
        description = "Authentik instance administration"
        members     = ["member@example.com"]
        name        = "runtime: authentik Admins"
      }
      runtime-agentgateway-admins = {
        description = "agentgateway UI access"
        members     = ["member@example.com", "new@example.com"]
        name        = "runtime: agentgateway Admins"
      }
    }
  }

  override_data {
    target = module.test.data.authentik_users.google
    values = {
      users = [
        {
          attributes   = "{\"osinfra_google_email\":\"member@example.com\"}"
          avatar       = ""
          date_joined  = ""
          email        = "member@example.com"
          groups       = []
          is_active    = true
          is_superuser = false
          last_login   = ""
          name         = "Member"
          path         = "goauthentik.io/sources/google"
          pk           = 101
          type         = "external"
          uid          = "member"
          username     = "member@example.com"
          uuid         = "00000000-0000-0000-0000-000000000101"
        },
        {
          attributes   = "{}"
          avatar       = ""
          date_joined  = ""
          email        = "new@example.com"
          groups       = []
          is_active    = true
          is_superuser = false
          last_login   = ""
          name         = "Unverified"
          path         = "goauthentik.io/sources/google"
          pk           = 102
          type         = "external"
          uid          = "unverified"
          username     = "new@example.com"
          uuid         = "00000000-0000-0000-0000-000000000102"
        },
      ]
    }
  }

  assert {
    condition     = output.application_groups["runtime-agentgateway-admins"].name == "runtime: agentgateway Admins" && !output.application_groups["runtime-agentgateway-admins"].is_superuser && output.application_groups["runtime-agentgateway-admins"].users == tolist([101])
    error_message = "Only a verified Google identity may join the non-superuser application group; preserve the display name."
  }

  assert {
    condition     = output.application_groups["runtime-authentik-admins"].name == "runtime: authentik Admins" && output.application_groups["runtime-authentik-admins"].is_superuser && output.application_groups["runtime-authentik-admins"].users == tolist([101])
    error_message = "Only an explicitly selected, verified group may receive Authentik superuser privileges."
  }

  assert {
    condition     = output.pending_application_members["runtime-agentgateway-admins"] == tolist(["new@example.com"])
    error_message = "Unverified or not-yet-enrolled identities must remain explicitly pending."
  }

  assert {
    condition     = length(output.google_authentication_user_write_stages) == 1 && output.google_authentication_user_write_stages[0].user_creation_mode == "never_create"
    error_message = "Google sign-in must persist source identity updates for existing users without pre-provisioning accounts."
  }
}

run "application_membership_removed" {
  command = apply

  module {
    source = "./tests/fixtures/default/config"
  }

  variables {
    application_groups = {
      runtime-agentgateway-admins = {
        description = "agentgateway UI access"
        members     = []
        name        = "runtime: agentgateway Admins"
      }
    }
  }

  assert {
    condition     = length(output.application_groups["runtime-agentgateway-admins"].users) == 0 && length(output.pending_application_members["runtime-agentgateway-admins"]) == 0
    error_message = "Removing all declared members must empty the managed application group without deleting it."
  }
}
