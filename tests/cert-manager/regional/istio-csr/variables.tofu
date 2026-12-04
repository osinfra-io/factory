variable "root_certificate" {
  description = "Disposable local root CA certificate"
  type        = string
}

variable "root_key" {
  description = "Disposable local root CA private key"
  sensitive   = true
  type        = string
}
