variable "sync_path" {
  default     = "./floor/config/runtime-flux"
  description = "Path in the Git repository this cluster's Flux instance reconciles"
  type        = string
}

variable "sync_ref" {
  default     = "refs/heads/main"
  description = "Git reference this cluster's Flux instance reconciles"
  type        = string
}

variable "sync_url" {
  default     = "https://github.com/osinfra-io/factory"
  description = "HTTPS URL of the Git repository this cluster's Flux instance reconciles"
  type        = string
}
