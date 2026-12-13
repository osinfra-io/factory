locals {
  cloud_sql_containers = var.cloud_sql_connection_name == null ? [] : [{
    args = [
      "--private-ip",
      "--port=5432",
      var.cloud_sql_connection_name,
    ]
    image = var.cloud_sql_proxy_image
    name  = "cloud-sql-proxy"
    securityContext = {
      runAsNonRoot = true
    }
  }]

  helm_values = {
    backstage = {
      args                = ["--config", "app-config.yaml", "--config", "app-config.production.yaml"]
      extraContainers     = local.cloud_sql_containers
      extraEnvVars        = local.oidc_ca_environment
      extraEnvVarsSecrets = [var.existing_secret]
      extraVolumeMounts   = local.oidc_ca_mounts
      extraVolumes        = local.oidc_ca_volumes
      hostAliases         = local.oidc_host_aliases
      image = {
        digest     = var.image_digest
        pullPolicy = var.image_pull_policy
        registry   = var.image_registry
        repository = var.image_repository
        tag        = var.image_tag
      }
      podAnnotations = var.pod_annotations
      replicas       = 1
      strategy = {
        type = "Recreate"
      }
    }
    ingress = {
      enabled = false
    }
    postgresql = {
      enabled = false
    }
    service = {
      annotations = var.service_annotations
      type        = "ClusterIP"
    }
    serviceAccount = {
      annotations = var.service_account_annotations
      create      = true
      name        = "backstage"
    }
  }

  oidc_ca_environment = var.authentik_ca_config_map == null ? [] : [{
    name  = "NODE_EXTRA_CA_CERTS"
    value = "/etc/backstage-authentik/ca.crt"
  }]

  oidc_ca_mounts = var.authentik_ca_config_map == null ? [] : [{
    mountPath = "/etc/backstage-authentik"
    name      = "authentik-ca"
    readOnly  = true
  }]

  oidc_ca_volumes = var.authentik_ca_config_map == null ? [] : [{
    configMap = {
      name = var.authentik_ca_config_map
    }
    name = "authentik-ca"
  }]

  oidc_host_aliases = var.authentik_host_alias_ip == null ? [] : [{
    hostnames = ["authentik.localhost"]
    ip        = var.authentik_host_alias_ip
  }]
}
