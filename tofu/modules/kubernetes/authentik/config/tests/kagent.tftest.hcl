mock_provider "authentik" {
  mock_resource "authentik_application" {
    defaults = {
      id   = 3
      uuid = "00000000-0000-0000-0000-000000000003"
    }
  }

  mock_resource "authentik_provider_oauth2" {
    defaults = {
      client_secret = "mock-kagent-client-secret"
      id            = 1
    }
  }

  mock_resource "authentik_property_mapping_provider_scope" {
    defaults = {
      id = 13
    }
  }
}

run "kagent_oidc_provider" {
  command = plan

  variables {
    authentik_url                       = "https://authentik.example.com"
    kagent_additional_redirect_uris     = ["https://us-east1-b.kagent.example.com/oauth2/callback"]
    kagent_hostname                     = "kagent.example.com"
    kagent_regional_hostnames           = { "us-east1-b" = "us-east1-b.kagent.example.com" }
    google_oauth_client_id              = ""
    google_oauth_client_secret          = ""
    manage_default_authentication_stage = false
  }

  assert {
    condition = (
      authentik_application.kagent.slug == "kagent" &&
      authentik_application.kagent.group == "Global" &&
      tostring(authentik_application.kagent.protocol_provider) == authentik_provider_oauth2.kagent.id
    )
    error_message = "kagent must have a dedicated authentik application and native OIDC provider."
  }

  assert {
    condition = (
      authentik_application.kagent_regional["us-east1-b"].slug == "kagent-us-east1-b" &&
      authentik_application.kagent_regional["us-east1-b"].group == "Zonal: us-east1-b" &&
      authentik_application.kagent_regional["us-east1-b"].meta_launch_url == "https://us-east1-b.kagent.example.com/" &&
      tostring(authentik_application.kagent_regional["us-east1-b"].protocol_provider) == authentik_provider_oauth2.kagent_regional["us-east1-b"].id &&
      authentik_provider_oauth2.kagent_regional["us-east1-b"].client_id == "kagent-us-east1-b"
    )
    error_message = "Each kagent regional hostname must get its own Zonal dashboard tile backed by its own dedicated OIDC provider, since authentik requires a unique provider per application."
  }

  assert {
    condition = (
      length(authentik_provider_oauth2.kagent.allowed_redirect_uris) == 2 &&
      alltrue([
        for uri in authentik_provider_oauth2.kagent.allowed_redirect_uris :
        uri.matching_mode == "strict" && uri.redirect_uri_type == "authorization"
      ]) &&
      toset(authentik_provider_oauth2.kagent.allowed_redirect_uris[*].url) == toset([
        "https://kagent.example.com/oauth2/callback",
        "https://us-east1-b.kagent.example.com/oauth2/callback",
      ])
    )
    error_message = "The kagent OIDC provider must allow only its exact OAuth2 callback URI."
  }

  assert {
    condition = (
      length(authentik_provider_oauth2.kagent_regional["us-east1-b"].allowed_redirect_uris) == 1 &&
      authentik_provider_oauth2.kagent_regional["us-east1-b"].allowed_redirect_uris[0].url == "https://us-east1-b.kagent.example.com/oauth2/callback"
    )
    error_message = "A kagent regional OIDC provider must allow only its own zone's OAuth2 callback URI."
  }
}
