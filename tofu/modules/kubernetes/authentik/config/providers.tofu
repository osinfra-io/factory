terraform {
  required_providers {

    # authentik Provider
    # https://registry.terraform.io/providers/goauthentik/authentik/latest/docs

    # Keep the locked provider compatible with the authentik server version;
    # newer provider lines expect API response fields the server does not return.

    authentik = {
      source = "goauthentik/authentik"
    }
  }
}
