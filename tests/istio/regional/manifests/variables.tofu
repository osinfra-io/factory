# Input Variables
# https://opentofu.org/docs/language/values/variables

variable "teams" {
  description = "Team declarations shared with the target environment"
  type = map(object({
    workload_project = object({
      kubernetes_engine = object({
        namespaces = map(object({
          route_auth_policies = optional(map(object({
            public_paths    = list(string)
            required_groups = list(string)
          })), {})
          routes = optional(map(object({
            path    = string
            port    = number
            service = string
          })), {})
        }))
      })
    })
  }))
}
