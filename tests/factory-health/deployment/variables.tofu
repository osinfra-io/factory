variable "metadata_host_ip" {
  description = "Cluster IP of the local metadata mock"
  type        = string
}

variable "teams" {
  description = "Team declarations shared with the target environment"
  type = map(object({
    workload_project = object({
      kubernetes_engine = object({
        namespaces = map(object({
          routes = map(object({
            path    = string
            port    = number
            service = string
          }))
        }))
      })
    })
  }))
}
