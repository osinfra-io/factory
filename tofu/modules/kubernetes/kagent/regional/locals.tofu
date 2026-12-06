# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  kagent_chart      = "${var.chart_repository}/kagent"
  kagent_crds_chart = "${var.chart_repository}/kagent-crds"

  kagent_helm_values = yamlencode({
    database = {
      postgres = {
        ownerConnectionStringSecretRef = {
          key  = "ownerConnectionString"
          name = var.postgres_owner_secret_name
        }
        readWriteConnectionStringSecretRef = {
          key  = "readWriteConnectionString"
          name = var.postgres_read_write_secret_name
        }
      }
    }

    config = {
      server = {
        auth = {
          mode = local.auth_mode
        }
      }
      substrate = {
        actorJwtIssuer = "https://idp.${var.substrate_namespace}.svc"
        apiEndpoint    = "dns:///api.${var.substrate_namespace}.svc:443"
        routerUrl      = "https://atenet-router.${var.substrate_namespace}.svc:443"
      }
    }

    controller = {
      substrateClientCertificate = {
        enabled = true
      }
    }

    labels = var.labels

    podLabels = var.labels

    podAnnotations = local.https_annotations

    oauth2-proxy = local.oauth2_proxy_values

    providers = {
      default = "openAI"
      openAI = {
        config = local.llm_provider_config
      }
    }

    substrateWorkerPool = {
      create      = true
      replicas    = var.worker_pool_replicas
      workerImage = local.worker_image
    }
  })

  llm_provider_config = var.llm_base_url == null ? null : {
    baseUrl = var.llm_base_url
  }

  worker_image = "${var.worker_image_repository}:v${var.substrate_version}"
}

locals {
  auth_mode = var.oidc_enabled ? "trusted-proxy" : "insecure"

  authentik_host_aliases = var.oidc_enabled ? var.oidc.authentik_host_aliases : []

  controller_selector = {
    "app.kubernetes.io/component" = "controller"
    "app.kubernetes.io/instance"  = "kagent"
    "app.kubernetes.io/name"      = "kagent"
  }

  https_annotations = var.oidc_enabled ? {
    "factory.osinfra.io/https-config" = sha256(jsonencode({
      controller = module.controller_https.patch_checksum
      patch      = local.https_patch_content
      proxy      = module.proxy_https.patch_checksum
      rewrite    = file("${path.module}/scripts/rewrite-ui.go")
      ui         = module.ui_https.patch_checksum
    }))
  } : {}

  https_patch = {
    apiVersion = "v1"
    kind       = "List"
    items = [
      {
        apiVersion = "v1"
        kind       = "Service"
        metadata   = { name = "kagent-ui", namespace = var.namespace }
        spec = {
          ports = [{ "$patch" = "replace" }, { name = "https", port = 8443, protocol = "TCP", targetPort = 8443 }]
        }
      },
      {
        apiVersion = "v1"
        kind       = "Service"
        metadata   = { name = "kagent-controller", namespace = var.namespace }
        spec = {
          ports = [{ name = "https", port = 8443, protocol = "TCP", targetPort = 8443 }]
        }
      },
      {
        apiVersion = "v1"
        kind       = "Service"
        metadata   = { name = "kagent-oauth2-proxy", namespace = var.namespace }
        spec = {
          ports = [{ "$patch" = "replace" }, { name = "https", port = 8443, protocol = "TCP", targetPort = 8443 }]
        }
      },
      {
        apiVersion = "apps/v1"
        kind       = "Deployment"
        metadata   = { name = "kagent-oauth2-proxy", namespace = var.namespace }
        spec = {
          template = {
            spec = {
              hostAliases = local.authentik_host_aliases
            }
          }
        }
      },
      {
        apiVersion = "apps/v1"
        kind       = "Deployment"
        metadata   = { name = "kagent-ui", namespace = var.namespace }
        spec = {
          template = {
            spec = {
              containers = [{
                name = "ui"
                volumeMounts = [{
                  mountPath = "/etc/controller-ca"
                  name      = "controller-ca"
                  readOnly  = true
                }]
              }]
              volumes = [{
                name = "controller-ca"
                secret = {
                  items      = [{ key = "tls.crt", path = "tls.crt" }]
                  secretName = module.controller_https.ca_secret_name
                }
              }]
            }
          }
        }
      },
    ]
  }

  https_patch_content = join("\n---\n", [for item in local.https_patch.items : yamlencode(item)])

  https_patch_filename = "${path.root}/.work/kagent-https-patch.yaml"

  oauth2_proxy_values = yamldecode(var.oidc_enabled ? yamlencode({
    enabled        = true
    podAnnotations = local.https_annotations
    config = {
      configFile     = "allowed_groups = ${jsonencode([var.oidc.allowed_group])}\n"
      existingSecret = "kagent-oidc"
    }
    extraArgs = {
      cookie-refresh            = "5m"
      cookie-secure             = true
      email-domain              = "*"
      oidc-issuer-url           = var.oidc.issuer_url
      pass-authorization-header = true
      redirect-url              = "https://${var.oidc.hostname}/oauth2/callback"
      scope                     = "openid profile email groups offline_access"
      set-authorization-header  = true
      skip-provider-button      = true
      skip-jwt-bearer-tokens    = false
      upstream                  = "https://kagent-ui.${var.namespace}.svc:8443"
    }
    extraEnv = [
      { name = "SSL_CERT_DIR", value = "/etc/ssl/certs:/etc/ui-ca:/etc/authentik-ca" },
    ]
    extraVolumeMounts = [
      { mountPath = "/etc/ui-ca", name = "ui-ca", readOnly = true },
      { mountPath = "/etc/authentik-ca", name = "authentik-ca", readOnly = true },
    ]
    extraVolumes = [
      { name = "ui-ca", secret = { items = [{ key = "tls.crt", path = "tls.crt" }], secretName = module.ui_https.ca_secret_name } },
      { configMap = { name = "kagent-oidc-ca" }, name = "authentik-ca" },
    ]
  }) : yamlencode({ enabled = false }))

  oidc_ca_data = local.oidc_ca_enabled ? {
    "authentik.crt" = var.oidc.authentik_ca_certificate
  } : {}

  oidc_ca_enabled = var.oidc_enabled ? var.oidc.authentik_ca_certificate != null : false

  oidc_secret_data = var.oidc_enabled ? {
    client-id     = var.oidc.client_id
    client-secret = var.oidc.client_secret
    cookie-secret = var.oidc.cookie_secret
  } : {}

  postrender = var.oidc_enabled ? {
    args = [
      module.controller_https.patch_filename,
      module.ui_https.patch_filename,
      module.proxy_https.patch_filename,
      local_file.https_patch.filename,
    ]
    binary_path = "${path.module}/scripts/post-render.sh"
  } : null

  proxy_selector = {
    "app.kubernetes.io/instance" = "kagent"
    "app.kubernetes.io/name"     = "oauth2-proxy"
  }

  proxy_service_name = "kagent-oauth2-proxy"

  ui_selector = {
    "app.kubernetes.io/component" = "ui"
    "app.kubernetes.io/instance"  = "kagent"
    "app.kubernetes.io/name"      = "kagent"
  }

  ui_service_port = var.oidc_enabled ? 8443 : 8080
}
