variable "teams" {
  description = "Team declarations shared with the environment"
  type = map(object({
    workload_project = object({
      kubernetes_engine = object({
        namespaces = map(object({
          route_auth_policies = map(object({
            mode            = string
            public_paths    = list(string)
            required_groups = list(string)
          }))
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
