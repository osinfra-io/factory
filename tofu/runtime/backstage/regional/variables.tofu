variable "github_app_client_secret" {
  description = "Client secret of this environment's GitHub App"
  sensitive   = true
  type        = string
}

variable "github_app_private_key" {
  description = "PEM private key of this environment's GitHub App"
  sensitive   = true
  type        = string
}

variable "github_app_webhook_secret" {
  description = "Webhook secret of this environment's GitHub App"
  sensitive   = true
  type        = string
}

variable "image_digest" {
  description = "Immutable sha256 digest of the published Factory Backstage image"
  type        = string

  validation {
    condition     = can(regex("^sha256:[0-9a-f]{64}$", var.image_digest))
    error_message = "The Backstage image must be identified by a sha256 digest."
  }
}

variable "teams" {
  description = "Team declarations containing environment-specific Backstage GitHub App identifiers"
  type = map(object({
    backstage = object({
      github_apps = map(object({
        client_id = string
        id        = string
      }))
    })
  }))
}
