variable "chart_version" {
  default     = "0.62.1"
  description = "Flux Operator Helm chart version"
  type        = string
}

variable "namespace" {
  default     = "flux-system"
  description = "Namespace for the Flux Operator and Flux instance"
  type        = string
}
