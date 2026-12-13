variable "authentik_client_id" {
  description = "Local authentik OIDC client ID"
  type        = string
}

variable "authentik_client_secret" {
  description = "Local authentik OIDC client secret"
  sensitive   = true
  type        = string
}

variable "authentik_gateway_ip" {
  description = "Local gateway IP used to reach authentik"
  type        = string
}

variable "authentik_issuer_url" {
  description = "Local authentik OIDC issuer"
  type        = string
}

variable "github_app_client_secret" {
  description = "Local GitHub App client secret"
  sensitive   = true
  type        = string
}

variable "github_app_private_key" {
  description = "Local GitHub App private key"
  sensitive   = true
  type        = string
}

variable "github_app_webhook_secret" {
  description = "Local GitHub App webhook secret"
  sensitive   = true
  type        = string
}

variable "local_certificate" {
  description = "Local certificate trusted for authentik and used by the local ingress"
  type        = string
}

variable "local_private_key" {
  description = "Private key for the local ingress certificate"
  sensitive   = true
  type        = string
}

variable "teams" {
  description = "Team declarations containing the Sandbox Backstage GitHub App identifiers"
  type = map(object({
    backstage = object({
      github_apps = map(object({
        client_id = string
        id        = string
      }))
    })
  }))
}
