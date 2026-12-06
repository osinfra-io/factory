variable "oidc" {
  description = "Local authentik credentials and trust configuration for kagent's supported OIDC proxy"
  sensitive   = true
  type = object({
    allowed_group            = string
    authentik_ca_certificate = optional(string)
    authentik_host_aliases = optional(list(object({
      hostnames = list(string)
      ip        = string
    })), [])
    client_id     = string
    client_secret = string
    cookie_secret = string
    hostname      = string
    issuer_url    = string
  })
}
