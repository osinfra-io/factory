# Input Variables
# https://opentofu.org/docs/language/values/variables

variable "chart_repository" {
  default     = "oci://ghcr.io/kagent-dev/substrate/helm"
  description = "OCI repository containing the substrate-podcert Helm chart"
  type        = string
}

variable "chart_version" {
  default     = "1.0.1"
  description = "substrate-podcert Helm chart version"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for the PodCertificate signer controller; must already exist and hold the service-dns-ca-pool, postgres-ca-pool, and pod-identity-ca-pool Secrets the chart reads"
  type        = string
}
