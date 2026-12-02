terraform {
  backend "local" {}

  required_providers {
    authentik = {
      source = "goauthentik/authentik"
    }
  }
}

provider "authentik" {
  insecure = true
  token    = var.authentik_token
  url      = var.authentik_url
}
