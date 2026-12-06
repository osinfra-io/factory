# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  helm_values = {
    commonAnnotations = {
      "factory.osinfra.io/https-config" = local.https_checksum
    }
    fullnameOverride  = "flux-web"
    installCRDs       = false
    extraEnvs         = local.oauth2_extra_envs
    extraVolumeMounts = local.oauth2_extra_volume_mounts
    extraVolumes      = local.oauth2_extra_volumes
    web = {
      config     = local.oauth2_web_config
      serverOnly = true
      networkPolicy = {
        create = false
      }
      rbac = {
        createRoles = false
      }
    }
  }

  https_checksum = var.oauth2_enabled ? sha256(jsonencode({
    service = local.service_patch
    wrapper = module.https_backend.patch_checksum
  })) : null

  oauth2_ca_enabled = var.oauth2_authentik_ca_certificate != null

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
            expression = "has(claims.groups) && claims.groups.exists(g, g == ${jsonencode(coalesce(var.operator_group, "__flux-operators-disabled__"))})"
            message    = "Only declared Flux operators may sign in"
          }
        ]
      }
    }
  }

  operator_helm_values = {
    web = {
      enabled = false
      rbac = {
        createRoles = false
      }
    }
  }

  service_patch = {
    apiVersion = "v1"
    kind       = "Service"
    metadata = {
      name      = "flux-web"
      namespace = var.namespace
    }
    spec = {
      ports = [
        { "$patch" = "replace" },
        { name = "https", port = 8443, protocol = "TCP", targetPort = 8443 },
      ]
    }
  }

  service_patch_filename = "${path.root}/.work/flux-web-service-patch.yaml"

  web_selector = {
    "app.kubernetes.io/instance" = "flux-web"
    "app.kubernetes.io/name"     = "flux-operator"
  }
}
