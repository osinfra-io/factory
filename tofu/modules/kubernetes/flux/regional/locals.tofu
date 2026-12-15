# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  helm_values = {
    commonAnnotations = local.oauth2_ca_checksum_annotation
    extraEnvs         = local.oauth2_extra_envs
    extraVolumeMounts = local.oauth2_extra_volume_mounts
    extraVolumes      = local.oauth2_extra_volumes
    web = {
      config = local.oauth2_web_config
    }
  }

  # The Flux Operator Pod never reloads SSL_CERT_FILE after startup, so changing the CA certificate's content must
  # force a rolling restart; otherwise the Pod keeps trusting a superseded certificate once authentik's rotates.
  oauth2_ca_checksum_annotation = var.oauth2_authentik_ca_certificate == null ? {} : {
    "checksum/flux-oidc-ca" = sha256(var.oauth2_authentik_ca_certificate)
  }

  oauth2_ca_config_map_data = var.oauth2_authentik_ca_certificate == null ? {} : {
    "authentik-ca.crt" = var.oauth2_authentik_ca_certificate
  }

  oauth2_extra_envs = var.oauth2_authentik_ca_certificate == null ? [] : [
    {
      name  = "SSL_CERT_FILE"
      value = "/etc/ssl/certs/flux-oidc-ca/authentik-ca.crt"
    }
  ]

  oauth2_extra_volume_mounts = var.oauth2_authentik_ca_certificate == null ? [] : [
    {
      mountPath = "/etc/ssl/certs/flux-oidc-ca"
      name      = "flux-oidc-ca"
      readOnly  = true
    }
  ]

  oauth2_extra_volumes = var.oauth2_authentik_ca_certificate == null ? [] : [
    {
      configMap = {
        name = "flux-oidc-ca"
      }
      name = "flux-oidc-ca"
    }
  ]

  oauth2_web_config = {
    baseURL = coalesce(var.oauth2_base_url, "http://localhost")
    authentication = {
      type = "OAuth2"
      oauth2 = {
        autoLogin    = true
        clientID     = coalesce(var.oauth2_client_id, "flux-disabled")
        clientSecret = coalesce(var.oauth2_client_secret, "flux-disabled")
        issuerURL    = coalesce(var.oauth2_issuer_url, "http://localhost")
        provider     = "OIDC"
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
