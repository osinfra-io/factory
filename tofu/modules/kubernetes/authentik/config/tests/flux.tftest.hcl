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
    flux_regional_hostnames             = { "us-east1-b" = "us-east1-b.flux.example.com" }
    google_oauth_client_id              = ""
    google_oauth_client_secret          = ""
    manage_default_authentication_stage = false
  }

  assert {
    condition = (
      authentik_application.flux.slug == "flux" &&
      authentik_application.flux.group == "Global" &&
      tostring(authentik_application.flux.protocol_provider) == authentik_provider_oauth2.flux.id
    )
    error_message = "Flux must have a dedicated authentik application and native OIDC provider."
  }

  assert {
    condition = (
      authentik_application.flux_regional["us-east1-b"].slug == "flux-us-east1-b" &&
      authentik_application.flux_regional["us-east1-b"].group == "Zonal: us-east1-b" &&
      authentik_application.flux_regional["us-east1-b"].meta_launch_url == "https://us-east1-b.flux.example.com/" &&
      tostring(authentik_application.flux_regional["us-east1-b"].protocol_provider) == authentik_provider_oauth2.flux_regional["us-east1-b"].id &&
      authentik_provider_oauth2.flux_regional["us-east1-b"].client_id == "flux-us-east1-b"
    )
    error_message = "Each Flux regional hostname must get its own Zonal dashboard tile backed by its own dedicated OIDC provider, since authentik requires a unique provider per application."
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

  assert {
    condition = (
      length(authentik_provider_oauth2.flux_regional["us-east1-b"].allowed_redirect_uris) == 1 &&
      authentik_provider_oauth2.flux_regional["us-east1-b"].allowed_redirect_uris[0].url == "https://us-east1-b.flux.example.com/oauth2/callback"
    )
    error_message = "A Flux regional OIDC provider must allow only its own zone's OAuth2 callback URI."
  }
}
