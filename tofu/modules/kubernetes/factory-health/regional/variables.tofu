variable "image" {
  description = "Container image for the factory-health workload"
  type        = string
}

variable "image_pull_policy" {
  default     = "Always"
  description = "Kubernetes image pull policy"
  type        = string

  validation {
    condition     = contains(["Always", "IfNotPresent", "Never"], var.image_pull_policy)
    error_message = "The image pull policy must be Always, IfNotPresent, or Never."
  }
}

variable "location" {
  description = "Location used to name the zonal service"
  type        = string
}

variable "metadata_host_ip" {
  default     = null
  description = "Optional local metadata service IP for the diagnostic workload"
  type        = string
}

variable "namespace" {
  description = "Namespace in which the workload is deployed"
  type        = string
}

variable "replicas" {
  default     = 1
  description = "Number of factory-health replicas"
  type        = number

  validation {
    condition     = var.replicas >= 1 && floor(var.replicas) == var.replicas
    error_message = "The replica count must be a positive integer."
  }
}

variable "resource_labels" {
  default     = {}
  description = "Additional labels applied to workload resources"
  type        = map(string)
}

variable "source_principals" {
  default     = ["cluster.local/ns/istio-ingress/sa/gateway-istio"]
  description = "Istio service account principals allowed to reach the workload"
  type        = list(string)
}
