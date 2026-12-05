# Input Variables
# https://opentofu.org/docs/language/values/variables

variable "flux_distribution_version" {
  default     = "2.10.x"
  description = "Flux distribution version range installed by the Flux Operator"
  type        = string
}

variable "flux_github_app_secret_name" {
  default     = null
  description = "Existing GitHub App secret for Flux repository access, or null for public access"
  type        = string
}

variable "flux_sync_ref" {
  description = "Git reference reconciled by Flux"
  type        = string
}

variable "flux_sync_url" {
  description = "Git repository reconciled by Flux"
  type        = string
}
