# Input Variables
# https://opentofu.org/docs/language/values/variables

variable "cert_manager_istio_csr_chart_version" {
  default     = "v0.19.1"
  description = "The version of the Istio CSR Helm chart to install"
  type        = string
}

variable "cert_manager_istio_csr_version" {
  default     = "0.20.0"
  description = "The version of the Istio CSR container image to install"
  type        = string
}

variable "chart_repository" {
  default     = "https://charts.jetstack.io"
  description = "The repository to pull the cert-manager Helm chart from"
  type        = string
}

variable "cluster_id" {
  default     = null
  description = "Explicit Istio cluster ID; when null it is derived from cluster_prefix and the workspace"
  type        = string
}

variable "cluster_prefix" {
  default     = null
  description = "Prefix for the derived cluster ID; the workspace region, zone (if applicable), and environment are appended"
  type        = string
}

variable "resources_limits_cpu" {
  default     = "250m"
  description = "The CPU limit for the Istio CSR container"
  type        = string
}

variable "resources_limits_memory" {
  default     = "256Mi"
  description = "The memory limit for the Istio CSR container"
  type        = string
}

variable "resources_requests_cpu" {
  default     = "50m"
  description = "The CPU request for the Istio CSR container"
  type        = string
}

variable "resources_requests_memory" {
  default     = "64Mi"
  description = "The memory request for the Istio CSR container"
  type        = string
}

variable "tls_self_signed_cert_cert_manager_root_cert" {
  description = "The self-signed certificate for the cert-manager root certificate"
  type        = string
}

variable "tls_self_signed_cert_cert_manager_root_key" {
  description = "The private key for the cert-manager root certificate"
  sensitive   = true
  type        = string
}

variable "trusted_node_service_accounts" {
  default     = ["istio-system/ztunnel"]
  description = "Service accounts, in the form namespace/name, allowed to use node authentication for CSRs (e.g. Istio ambient's ztunnel)"
  type        = list(string)
}
