variable "flux_oauth2_authentik_ca_certificate" {
  default     = null
  description = "Local gateway certificate trusted by Flux Operator for authentik OIDC discovery"
  nullable    = true
  sensitive   = true
  type        = string
}

variable "flux_oauth2_client_id" {
  default     = null
  description = "Local authentik OAuth2 client ID for the Flux Web UI"
  nullable    = true
  sensitive   = true
  type        = string
}

variable "flux_oauth2_client_secret" {
  default     = null
  description = "Local authentik OAuth2 client secret for the Flux Web UI"
  nullable    = true
  sensitive   = true
  type        = string
}

variable "flux_oauth2_enabled" {
  default     = false
  description = "Whether local authentik OIDC is available for the Flux Web UI"
  type        = bool
}

variable "flux_oauth2_host_alias_ip" {
  default     = null
  description = "Docker Desktop Istio gateway ClusterIP used to resolve authentik.localhost inside the Flux Operator Pod"
  nullable    = true
  type        = string
}

variable "flux_oauth2_issuer_url" {
  default     = null
  description = "Local authentik provider-specific OIDC issuer URL for Flux"
  nullable    = true
  type        = string
}
