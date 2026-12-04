variable "hostnames" {
  description = "Map of admin route names to ingress hostnames"
  type        = map(string)
}

variable "ingress_principal" {
  default     = "cluster.local/ns/istio-ingress/sa/gateway-istio"
  description = "Istio identity authorized to access the agentgateway admin port"
  type        = string
}

variable "namespace" {
  default     = "agentgateway"
  description = "Namespace containing the agentgateway proxy"
  type        = string
}
