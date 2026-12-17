terraform {
  required_providers {
    authentik = {
      source = "goauthentik/authentik"
    }

    # Resolves the OAuth source property mapping IDs needed by the recovery imports in
    # import.tofu; the authentik provider has no data source for that resource type. Remove
    # once those imports are no longer needed.
    http = {
      source = "hashicorp/http"
    }
  }
}

# The provider reaches authentik through its public hostname, so the gateway certificate must be active.
provider "authentik" {
  token = local.authentik_token
  url   = local.authentik_url
}
