variable "components" {
  default     = ["source-controller", "kustomize-controller", "notification-controller"]
  description = "Flux controllers to install"
  type        = list(string)
}

variable "distribution_version" {
  default     = "2.10.x"
  description = "Flux distribution version or version range"
  type        = string
}

variable "github_app_secret_name" {
  default     = null
  description = "Name of an existing GitHub App authentication secret in the Flux namespace, or null for a public repository"
  type        = string

  validation {
    condition     = var.github_app_secret_name == null || try(length(trimspace(var.github_app_secret_name)) > 0, false)
    error_message = "The GitHub App secret name must be nonempty when provided."
  }
}

variable "namespace" {
  default     = "flux-system"
  description = "Namespace containing the Flux Operator, Flux instance, and Git authentication secret"
  type        = string
}

variable "network_policy" {
  default     = true
  description = "Whether Flux installs network policies"
  type        = bool
}

variable "sync_path" {
  description = "Path in the Git repository to reconcile"
  type        = string
}

variable "sync_ref" {
  description = "Git reference to reconcile, such as refs/heads/main"
  type        = string
}

variable "sync_url" {
  description = "HTTPS URL of the Git repository to reconcile"
  type        = string
}

variable "sync_wait" {
  default     = true
  description = "Whether the generated Kustomization waits for reconciled resources to become healthy"
  type        = bool
}
