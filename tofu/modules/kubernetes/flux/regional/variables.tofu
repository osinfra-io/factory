variable "admin_group" {
  default     = null
  description = "OIDC group mapped to the Flux web admin ClusterRole"
  nullable    = true
  type        = string
}

variable "chart_version" {
  default     = "0.64.0"
  description = "Flux Operator Helm chart version"
  type        = string
}

variable "namespace" {
  default     = "flux-system"
  description = "Namespace for the Flux Operator and Flux instance"
  type        = string
}

variable "oauth2_authentik_ca_certificate" {
  default     = null
  description = "Optional additional CA certificate trusted by the Flux Operator when contacting authentik"
  nullable    = true
  type        = string
}

variable "oauth2_base_url" {
  default     = null
  description = "Public HTTPS base URL of the Flux Web UI"
  nullable    = true
  type        = string
}

variable "oauth2_client_id" {
  default     = null
  description = "OAuth2 client ID for native Flux Web UI authentication"
  nullable    = true
  type        = string
}

variable "oauth2_client_secret" {
  default     = null
  description = "OAuth2 client secret for native Flux Web UI authentication"
  nullable    = true
  sensitive   = true
  type        = string
}

variable "oauth2_enabled" {
  default     = false
  description = "Enable native Flux Web UI OIDC authentication; disabling OAuth2 leaves the UI unexposed"
  type        = bool

  validation {
    condition = !var.oauth2_enabled || (
      var.oauth2_base_url != null &&
      var.oauth2_client_id != null &&
      var.oauth2_client_secret != null &&
      var.oauth2_issuer_url != null &&
      var.admin_group != null &&
      var.reader_group != null &&
      ((var.oauth2_host_alias_ip == null) == (var.oauth2_authentik_ca_certificate == null))
    )
    error_message = "OAuth2 requires base URL, client credentials, issuer URL, reader group, admin group, and paired local host alias and CA inputs."
  }
}

variable "oauth2_host_alias_ip" {
  default     = null
  description = "Optional IP address used to resolve authentik.localhost inside the Flux Operator Pod"
  nullable    = true
  type        = string

  validation {
    condition     = var.oauth2_host_alias_ip == null ? true : can(cidrnetmask("${var.oauth2_host_alias_ip}/32"))
    error_message = "The oauth2_host_alias_ip must be a valid IPv4 address."
  }
}

variable "oauth2_issuer_url" {
  default     = null
  description = "OIDC issuer URL for native Flux Web UI authentication"
  nullable    = true
  type        = string
}

variable "reader_group" {
  default     = null
  description = "OIDC group mapped to the Flux web reader ClusterRole"
  nullable    = true
  type        = string
}
