variable "enabled" {
  default     = true
  description = "Whether onboarding namespaces are created"
  type        = bool
}

variable "namespace_labels" {
  default     = {}
  description = "Labels applied to all onboarding namespaces"
  type        = map(string)
}

variable "namespaces" {
  default     = {}
  description = "Additional platform namespaces and their labels and annotations"
  type = map(object({
    annotations = optional(map(string))
    labels      = optional(map(string), {})
  }))
}
