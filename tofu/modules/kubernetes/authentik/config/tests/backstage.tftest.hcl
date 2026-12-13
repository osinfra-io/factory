mock_provider "authentik" {
  mock_resource "authentik_application" {
    defaults = {
      id   = 3
      uuid = "00000000-0000-0000-0000-000000000003"
    }
  }

  mock_resource "authentik_provider_oauth2" {
    defaults = {
      client_secret = "mock-backstage-client-secret"
      id            = 1
    }
  }

  mock_resource "authentik_property_mapping_provider_scope" {
    defaults = {
      id = 13
    }
  }
}

run "backstage_oidc_provider" {
  command = plan

  variables {
    authentik_url                       = "https://authentik.example.com"
    backstage_base_url                  = "https://backstage.localhost"
    google_oauth_client_id              = ""
    google_oauth_client_secret          = ""
    manage_default_authentication_stage = false
  }

  assert {
    condition = (
      authentik_application.backstage.slug == "backstage" &&
      authentik_application.backstage.policy_engine_mode == "all" &&
      tostring(authentik_application.backstage.protocol_provider) == authentik_provider_oauth2.backstage.id &&
      authentik_policy_binding.backstage_internal.target == authentik_application.backstage.uuid &&
      authentik_policy_binding.backstage_internal.policy == authentik_policy_expression.backstage_internal.id
    )
    error_message = "Backstage must use its dedicated provider and internal-user policy."
  }

  assert {
    condition = (
      length(authentik_provider_oauth2.backstage.allowed_redirect_uris) == 1 &&
      authentik_provider_oauth2.backstage.allowed_redirect_uris[0].matching_mode == "strict" &&
      authentik_provider_oauth2.backstage.allowed_redirect_uris[0].url == "https://backstage.localhost/api/auth/oidc/handler/frame" &&
      authentik_provider_oauth2.backstage.sub_mode == "user_uuid" &&
      contains(authentik_provider_oauth2.backstage.grant_types, "refresh_token") &&
      contains(authentik_provider_oauth2.backstage.property_mappings, data.authentik_property_mapping_provider_scope.offline_access.id) &&
      authentik_property_mapping_provider_scope.backstage_identity.scope_name == "factory_identity" &&
      contains(authentik_provider_oauth2.backstage.property_mappings, authentik_property_mapping_provider_scope.backstage_identity.id)
    )
    error_message = "Backstage must use its exact callback, stable user subject, and offline refresh scope."
  }

  assert {
    condition     = output.backstage_issuer_url == "https://authentik.example.com/application/o/backstage/"
    error_message = "Backstage must use its provider-specific issuer."
  }
}

run "backstage_disabled" {
  command = plan

  variables {
    authentik_url                       = "https://authentik.example.com"
    google_oauth_client_id              = ""
    google_oauth_client_secret          = ""
    manage_default_authentication_stage = false
  }

  assert {
    condition     = output.backstage_client_id == null && output.backstage_issuer_url == null
    error_message = "The Backstage OIDC application must be disabled by default."
  }
}

run "backstage_invalid_origin" {
  command = plan

  variables {
    authentik_url                       = "https://authentik.example.com"
    backstage_base_url                  = "http://backstage.example.com/callback"
    google_oauth_client_id              = ""
    google_oauth_client_secret          = ""
    manage_default_authentication_stage = false
  }

  expect_failures = [var.backstage_base_url]
}
