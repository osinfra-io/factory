# Input Variables
# https://opentofu.org/docs/language/values/variables

variable "chart_repository" {
  default     = "oci://ghcr.io/kagent-dev/substrate/helm"
  description = "OCI repository containing the Agent Substrate Helm charts"
  type        = string
}

variable "crds_postrender" {
  default     = null
  description = "Optional Helm post-renderer for the CRD chart; local fixtures use it to retain cluster-wide CRDs on uninstall"
  type = object({
    args        = optional(list(string), [])
    binary_path = string
  })
}

variable "ingress_allowed_spiffe_ids" {
  default     = []
  description = "mTLS client SPIFFE IDs allowed to reach actors through the router, for example spiffe://cluster.local/ns/kagent/sa/kagent-controller; an empty list denies all ingress"
  type        = list(string)
}

variable "namespace" {
  description = "Kubernetes namespace for Agent Substrate"
  type        = string
}

variable "object_store_backend" {
  description = "Snapshot object store backend: \"rustfs\" for the chart's bundled self-hosted store (local-testing fixtures), or \"gcs\" for a caller-provisioned Google Cloud Storage bucket (real environments)"
  type        = string

  validation {
    condition     = contains(["rustfs", "gcs"], var.object_store_backend)
    error_message = "The object_store_backend must be one of: rustfs, gcs"
  }
}

variable "object_store_credentials_secret_name" {
  default     = "rustfs-credentials"
  description = "Existing Secret in the namespace with AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY keys for the bundled RustFS snapshot store; atelet reads it. Only used when object_store_backend is \"rustfs\""
  type        = string
}

variable "object_store_snapshot_location" {
  default     = null
  description = "Cluster-wide snapshot URI, for example gs://<bucket>/snapshots/; required when object_store_backend is \"gcs\""
  type        = string

  validation {
    condition     = var.object_store_backend != "gcs" || var.object_store_snapshot_location != null
    error_message = "GCS snapshot storage requires an object_store_snapshot_location."
  }
}

variable "object_store_transfer_service_account_email" {
  default     = null
  description = "Email of the Google service account the objectstore-plugin sidecars in ate-api-server and atelet impersonate via Workload Identity for snapshot transfers; required when object_store_backend is \"gcs\". It must hold object admin on the snapshot bucket"
  type        = string

  validation {
    condition     = var.object_store_backend != "gcs" || var.object_store_transfer_service_account_email != null
    error_message = "GCS snapshot storage requires an object_store_transfer_service_account_email."
  }
}

variable "postgres_owner_secret_name" {
  default     = "substrate-postgres-owner"
  description = "Existing Secret whose ownerConnectionString key holds the PostgreSQL owner connection string; the owner creates the schema and runs migrations"
  type        = string
}

variable "postgres_read_write_secret_name" {
  default     = "substrate-postgres-readwrite"
  description = "Existing Secret whose readWriteConnectionString key holds the PostgreSQL read/write connection string used for runtime queries"
  type        = string
}

variable "rustfs_access_key" {
  default     = null
  description = "Access key for the bundled RustFS snapshot store; must match AWS_ACCESS_KEY_ID in the object store credentials Secret. Required when object_store_backend is \"rustfs\""
  sensitive   = true
  type        = string

  validation {
    condition     = var.object_store_backend != "rustfs" || var.rustfs_access_key != null
    error_message = "RustFS snapshot storage requires a rustfs_access_key."
  }
}

variable "rustfs_secret_key" {
  default     = null
  description = "Secret key for the bundled RustFS snapshot store; must match AWS_SECRET_ACCESS_KEY in the object store credentials Secret. Required when object_store_backend is \"rustfs\""
  sensitive   = true
  type        = string

  validation {
    condition     = var.object_store_backend != "rustfs" || var.rustfs_secret_key != null
    error_message = "RustFS snapshot storage requires a rustfs_secret_key."
  }
}

variable "substrate_postrender" {
  default     = null
  description = "Optional Helm post-renderer for the main chart; production Runtime uses it to patch a Cloud SQL Auth Proxy sidecar into ate-api-server, which the chart does not support natively"
  type = object({
    args        = optional(list(string), [])
    binary_path = string
  })
}

variable "substrate_version" {
  default     = "1.0.1"
  description = "Agent Substrate Helm chart version"
  type        = string
}
