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

    "oauth2-proxy" = {
      enabled = var.oauth2_enabled

      config = {
        clientID     = coalesce(var.oauth2_client_id, "kagent-disabled")
        clientSecret = coalesce(var.oauth2_client_secret, "kagent-disabled")
      }

      # The chart templates extraEnv through tpl, so the checksum and upstream entries must be
      # repeated verbatim; overriding this list replaces the chart's default entirely.
      extraEnv = [
        {
          name  = "KAGENT_OAUTH2_PROXY_SIGNIN_TEMPLATE_CHECKSUM"
          value = "{{ include \"kagent.oauth2ProxySignInHTML\" . | sha256sum }}"
        },
        {
          name  = "OIDC_ISSUER_URL"
          value = var.oauth2_issuer_url == null ? "" : var.oauth2_issuer_url
        },
        {
          name  = "OIDC_REDIRECT_URL"
          value = var.oauth2_base_url == null ? "" : "${var.oauth2_base_url}/oauth2/callback"
        },
        {
          name  = "UPSTREAM_URL"
          value = "http://kagent-ui:8080"
        },
      ]

      extraArgs = var.oauth2_admin_group == null ? {} : {
        allowed-group = var.oauth2_admin_group
      }
    }

    podLabels = var.labels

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

    ui = {
      externalUrl = var.oauth2_base_url == null ? "" : var.oauth2_base_url
    }
  })

  llm_provider_config = var.llm_base_url == null ? null : {
    baseUrl = var.llm_base_url
  }

  worker_image = "${var.worker_image_repository}:v${var.substrate_version}"
}
