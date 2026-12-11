# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  api_endpoint = "dns:///api.${var.namespace}.svc:443"

  # objectStorePlugin.extraEnv is a shared value path rendered verbatim into both the
  # ate-api-server and atelet pod templates, so changing either of these values changes the
  # pod spec and triggers a Kubernetes rollout automatically. Without this, a later change to
  # the snapshot location or transfer service account would update only the Helm-managed
  # ConfigMap those values are otherwise sourced from, leaving already-running pods on the old
  # values until something else happens to restart them.
  gcs_object_store_rollout_env = var.object_store_backend == "gcs" ? [
    {
      name  = "AGENT_SUBSTRATE_SNAPSHOT_LOCATION"
      value = var.object_store_snapshot_location
    },
    {
      name  = "AGENT_SUBSTRATE_TRANSFER_SERVICE_ACCOUNT"
      value = var.object_store_transfer_service_account_email
    }
  ] : []

  # RustFS is the chart's bundled, self-hosted S3-compatible store; atelet reaches it as a
  # ClusterIP Service in the same namespace. The separate substrate-atelet chart used for this
  # release reads its backend selection under objectStore.backend (not atelet.storageBackend,
  # which only the main chart reads); GCS needs no endpoint/region/credentials here because
  # atelet obtains short-lived transfer tokens from ate-api-server's credential exchange rather
  # than authenticating to GCS directly.
  substrate_atelet_helm_values = var.object_store_backend == "rustfs" ? yamlencode({
    objectStore = {
      credentialsSecret = var.object_store_credentials_secret_name
      endpoint          = "http://rustfs.${var.namespace}.svc:9000"
      pathStyle         = true
      region            = "us-east-1"
    }
    }) : yamlencode({
    objectStore = {
      backend = "gcs"
    }
    objectStorePlugin = {
      extraEnv = local.gcs_object_store_rollout_env
    }
  })

  substrate_atelet_chart = "${var.chart_repository}/substrate-atelet"
  substrate_chart        = "${var.chart_repository}/substrate"
  substrate_crds_chart   = "${var.chart_repository}/substrate-crds"

  substrate_helm_values = yamlencode({
    # atelet.enabled always stays false: this module installs it as its own release
    # (helm_release.substrate_atelet) so it can be upgraded ahead of ate-api-server, as the
    # version skew policy requires. storageBackend is left at the chart default ("s3", wired to
    # RustFS automatically) for the rustfs backend, and set to "gcs" for the GCS backend, which
    # also disables the chart's bundled RustFS deployment.
    atelet = merge({
      enabled = false
      }, var.object_store_backend == "gcs" ? {
      storageBackend = "gcs"
    } : {})

    atenetRouter = {
      ingressAllowedSPIFFEIDs = var.ingress_allowed_spiffe_ids
    }

    ateApi = var.object_store_backend == "gcs" ? {
      snapshotLocation = var.object_store_snapshot_location
    } : {}

    objectStorePlugin = {
      extraEnv               = local.gcs_object_store_rollout_env
      transferServiceAccount = var.object_store_backend == "gcs" ? var.object_store_transfer_service_account_email : ""
    }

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

    rustfs = var.object_store_backend == "gcs" ? {
      enabled = false
    } : {}
  })

  # Literal so Helm does not parse commas or backslashes in the credentials. Only meaningful for
  # the bundled RustFS backend; GCS snapshot transfers authenticate through Workload Identity.
  substrate_sensitive_values = var.object_store_backend == "rustfs" ? [
    {
      name  = "rustfs.accessKey"
      type  = "literal"
      value = var.rustfs_access_key
    },
    {
      name  = "rustfs.secretKey"
      type  = "literal"
      value = var.rustfs_secret_key
    }
  ] : []
}
