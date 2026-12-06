variable "deployment_name" {
  description = "Deployment receiving the same-pod HTTPS listener"
  type        = string
}

variable "enabled" {
  default     = true
  description = "Create backend certificates and the same-pod HTTPS wrapper configuration"
  type        = bool
}

variable "namespace" {
  description = "Existing namespace containing the backend Deployment"
  type        = string
}

variable "upstream_port" {
  description = "HTTP port reached only through loopback by the TLS listener"
  type        = number

  validation {
    condition     = var.upstream_port >= 1 && var.upstream_port <= 65535 && floor(var.upstream_port) == var.upstream_port
    error_message = "The loopback upstream port must be a whole number between 1 and 65535."
  }
}
