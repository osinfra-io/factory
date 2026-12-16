variable "authentik_ca_config_map" {
  default     = null
  description = "Optional ConfigMap containing ca.crt for the authentik issuer"
  nullable    = true
  type        = string
}

variable "authentik_host_alias_ip" {
  default     = null
  description = "Optional local address for the authentik.localhost issuer"
  nullable    = true
  type        = string
}

variable "chart_version" {
  default     = "2.12.0"
  description = "Backstage Helm chart version"
  type        = string
}

variable "cloud_sql_connection_name" {
  default     = null
  description = "Cloud SQL connection name for the optional proxy sidecar"
  nullable    = true
  type        = string
}

variable "cloud_sql_proxy_image" {
  default     = "gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.28.3"
  description = "Cloud SQL Auth Proxy container image"
  type        = string
}

variable "existing_secret" {
  description = "Name of the Secret containing Backstage configuration environment variables"
  type        = string
}

variable "image_digest" {
  default     = ""
  description = "Immutable Backstage image digest, taking precedence over the tag"
  type        = string

  validation {
    condition     = var.image_digest == "" || can(regex("^sha256:[0-9a-f]{64}$", var.image_digest))
    error_message = "The image digest must be empty or a sha256 digest."
  }
}

variable "image_pull_policy" {
  default     = "IfNotPresent"
  description = "Backstage image pull policy"
  type        = string

  validation {
    condition     = contains(["Always", "IfNotPresent", "Never"], var.image_pull_policy)
    error_message = "The image pull policy must be Always, IfNotPresent, or Never."
  }
}

variable "image_registry" {
  description = "Container registry hosting the Backstage image"
  type        = string
}

variable "image_repository" {
  description = "Backstage image repository within the registry"
  type        = string
}

variable "image_tag" {
  default     = "latest"
  description = "Backstage image tag"
  type        = string
}

variable "namespace" {
  description = "Namespace in which Backstage is deployed"
  type        = string
}

variable "pod_annotations" {
  default     = {}
  description = "Annotations for the Backstage pod template"
  type        = map(string)
}

variable "service_account_annotations" {
  default     = {}
  description = "Annotations for the Backstage service account"
  type        = map(string)
}

variable "service_annotations" {
  default     = {}
  description = "Annotations for the Backstage service"
  type        = map(string)
}
