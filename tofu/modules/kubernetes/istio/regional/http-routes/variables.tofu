variable "routes" {
  description = "HTTP routes to render for the Istio ingress gateway"
  type = map(object({
    backend_namespace = string
    backend_port      = number
    backend_service   = string
    host              = string
    path              = string
  }))
}
