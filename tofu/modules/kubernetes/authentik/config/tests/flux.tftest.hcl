mock_provider "authentik" {
  mock_resource "authentik_application" {
    defaults = {
      id   = 3
      uuid = "00000000-0000-0000-0000-000000000003"
    }
  }

  mock_resource "authentik_provider_oauth2" {
    defaults = {
      client_secret = "mock-flux-client-secret"
      id            = 1
    }
  }

  mock_resource "authentik_property_mapping_provider_scope" {
    defaults = {
      id = 13
    }
  }
}

run "flux_oidc_provider" {
  command = plan

  variables {
    authentik_url                       = "https://authentik.example.com"
    flux_additional_redirect_uris       = ["https://us-east1-b.flux.example.com/oauth2/callback"]
    flux_hostname                       = "flux.example.com"
    google_oauth_client_id              = ""
    google_oauth_client_secret          = ""
    manage_default_authentication_stage = false
  }

  assert {
    condition = (
      authentik_application.flux.slug == "flux" &&
      tostring(authentik_application.flux.protocol_provider) == authentik_provider_oauth2.flux.id
    )
    error_message = "Flux must have a dedicated authentik application and native OIDC provider."
  }

  assert {
    condition = (
      length(authentik_provider_oauth2.flux.allowed_redirect_uris) == 2 &&
      alltrue([
        for uri in authentik_provider_oauth2.flux.allowed_redirect_uris :
        uri.matching_mode == "strict" && uri.redirect_uri_type == "authorization"
      ]) &&
      toset(authentik_provider_oauth2.flux.allowed_redirect_uris[*].url) == toset([
        "https://flux.example.com/oauth2/callback",
        "https://us-east1-b.flux.example.com/oauth2/callback",
      ])
    )
    error_message = "The Flux OIDC provider must allow only its exact OAuth2 callback URI."
  }
}
