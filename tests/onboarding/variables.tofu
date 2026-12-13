variable "teams" {
  description = "Factory team declarations used by Runtime"
  type = map(object({
    workload_project = object({
      kubernetes_engine = object({
        namespaces = map(object({
          mesh_enabled = bool
        }))
      })
    })
  }))
}
