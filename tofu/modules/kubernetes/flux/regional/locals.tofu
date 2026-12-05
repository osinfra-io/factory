# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  oauth2_web_config = {
    baseURL = coalesce(var.oauth2_base_url, "http://localhost")
    authentication = {
      type = "OAuth2"
      oauth2 = {
        autoLogin    = true
        clientID     = coalesce(var.oauth2_client_id, "flux-disabled")
        clientSecret = coalesce(var.oauth2_client_secret, "flux-disabled")
        issuerURL    = coalesce(var.oauth2_issuer_url, "http://localhost")
        impersonation = {
          groups   = "claims.groups"
          username = "claims.email"
        }
        scopes = ["openid", "email", "profile", "groups"]
        validations = [
          {
            expression = "claims.groups.exists(g, g == '${coalesce(var.reader_group, "__flux-readers-disabled__")}' || g == '${coalesce(var.admin_group, "__flux-admins-disabled__")}')"
            message    = "Only declared Flux readers and administrators may sign in"
          }
        ]
      }
    }
  }
}
