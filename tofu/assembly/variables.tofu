variable "billing_account_id" {
  description = "Existing billing account for Assembly-managed projects"
  type        = string

  validation {
    condition     = can(regex("^[A-Z0-9]{6}-[A-Z0-9]{6}-[A-Z0-9]{6}$", var.billing_account_id))
    error_message = "Provide a billing account ID in XXXXXX-XXXXXX-XXXXXX format."
  }
}

variable "bucket" {
  description = "GCS bucket containing the environment's Foundation state"
  type        = string
}

variable "dns_records" {
  default     = []
  description = "Records for the environment's public DNS zone; names are relative to the zone and an empty name is the apex"
  type = list(object({
    name    = string
    rrdatas = list(string)
    ttl     = number
    type    = string
  }))

  validation {
    condition = length(var.dns_records) == length(distinct([for record in var.dns_records : "${record.name}:${record.type}"]))

    error_message = "DNS records must have a unique name and type."
  }
}

variable "environment" {
  description = "Environment managed by this Assembly workspace"
  type        = string

  validation {
    condition     = contains(["development", "production", "sandbox"], var.environment)
    error_message = "The environment must be sandbox, development, or production."
  }
}

variable "external_service_projects" {
  default     = []
  description = "Existing project IDs explicitly approved by the platform to attach to the environment Shared VPC"
  type        = set(string)

  validation {
    condition     = alltrue([for project in var.external_service_projects : can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", project))])
    error_message = "External service projects must be valid Google Cloud project IDs."
  }
}

variable "github_repository_owner_id" {
  default     = null
  description = "Immutable GitHub organization ID trusted for registry publishing, not infrastructure deployments"
  type        = string

  validation {
    condition = var.github_repository_owner_id == null || can(regex("^[0-9]+$", var.github_repository_owner_id))

    error_message = "The GitHub repository owner ID must be numeric."
  }
}

variable "gke_fleet_host" {
  default     = null
  description = "Platform-selected cluster that hosts the shared GKE fleet"
  type = object({
    location = string
    team     = string
  })

  validation {
    condition = var.gke_fleet_host == null || try(contains(var.teams[var.gke_fleet_host.team].workload_project.kubernetes_engine.locations[var.gke_fleet_host.location].environments, var.environment), false)

    error_message = "The GKE fleet host must be a cluster location enabled by the selected team in this environment."
  }
}

variable "google_quota_project" {
  description = "Existing project with Billing Budgets enabled for runner quota"
  type        = string
}

variable "host_project_team" {
  description = "Declared team whose key prefixes the environment's shared host project ID"
  type        = string

  validation {
    condition     = contains(keys(var.teams), var.host_project_team)
    error_message = "The shared host project's prefix must be a declared team key."
  }
}

variable "monthly_project_budgets" {
  default     = {}
  description = "Monthly project budgets in USD for the Shared VPC host, team projects, and workload projects"
  type = object({
    host     = optional(number, 5)
    team     = optional(number, 5)
    workload = optional(number, 5)
  })

  validation {
    condition     = alltrue([for amount in values(var.monthly_project_budgets) : amount > 0])
    error_message = "Monthly project budgets must be greater than zero."
  }
}

variable "prefix" {
  description = "GCS prefix for the environment's Foundation state, separate from Assembly's state"
  type        = string

  validation {
    condition = var.prefix == "foundation"

    error_message = "Assembly reads Foundation state from the foundation prefix."
  }
}

variable "private_service_range" {
  description = "Platform-assigned IPv4 CIDR for private services access"
  type        = string

  validation {
    condition     = can(cidrnetmask(var.private_service_range))
    error_message = "The private services range must be a valid IPv4 CIDR."
  }
}

variable "runtime_project_access" {
  default     = {}
  description = "Platform-owned Runtime IAM grants by team, role, and principal in workload projects"
  type        = map(map(set(string)))

  validation {
    condition     = alltrue([for team in keys(var.runtime_project_access) : contains(keys(local.workload_teams), team)])
    error_message = "Runtime IAM grants must target a team with a managed workload project."
  }
}

variable "teams" {
  description = "Teams declared in the Factory team tfvars"
  type = map(object({
    artifact_registry = optional(object({
      github_repository_ids = optional(set(string), [])
      readers               = optional(set(string), [])
      writers               = optional(set(string), [])
    }))
    display_name = string
    google_project = optional(object({
      administrators = optional(set(string), [])
      services       = optional(set(string), [])
    }))
    workload_project = optional(object({
      cloud_sql = optional(map(object({
        database_version    = string
        deletion_protection = optional(bool, true)
        environments        = set(string)
        machine_tier        = string
        regions             = set(string)
      })), {})
      kubernetes_engine = optional(object({
        dns_subdomain    = optional(string)
        dns_writers      = optional(set(string), [])
        registry_pullers = optional(set(string), [])
        locations = map(object({
          environments = set(string)
          subnet = object({
            ip_cidr_range          = string
            master_ipv4_cidr_block = string
            pod_ip_cidr_range      = string
            services_ip_cidr_range = string
          })
        }))
      }))
    }))
  }))

  validation {
    condition = alltrue(flatten([
      for config in values(var.teams) : [
        for location, cluster in try(config.workload_project.kubernetes_engine.locations, {}) :
        can(regex("^(us-east1|us-east4)-[a-f]$", location)) &&
        length(cluster.environments) > 0 && length(setsubtract(cluster.environments, ["sandbox", "development", "production"])) == 0 &&
        try(alltrue([for cidr in cluster.subnet : can(cidrnetmask(cidr))]), false)
      ]
    ]))
    error_message = "Every requested GKE location must be a us-east1 or us-east4 zone with valid IPv4 subnet CIDRs and at least one supported environment: sandbox, development, or production."
  }

  validation {
    condition = alltrue(flatten([
      for config in values(var.teams) : [
        for name, instance in try(config.workload_project.cloud_sql, {}) :
        can(regex("^[a-z]([a-z0-9-]{0,46}[a-z0-9])?$", name)) &&
        length(instance.environments) > 0 && length(setsubtract(instance.environments, ["sandbox", "development", "production"])) == 0 &&
        length(instance.regions) > 0 && length(setsubtract(instance.regions, ["us-east1", "us-east4"])) == 0
      ]
    ]))
    error_message = "Cloud SQL instances need lowercase names (up to 48 characters), at least one supported region (us-east1 or us-east4), and at least one supported environment (sandbox, development, or production)."
  }

  validation {
    condition = alltrue([
      for team, config in var.teams :
      can(regex("^[a-z][a-z0-9-]{0,16}[a-z0-9]$", team)) &&
      can(regex("^[a-z]([a-z0-9-]{0,61}[a-z0-9])?$", coalesce(try(config.workload_project.kubernetes_engine.dns_subdomain, null), team)))
    ])
    error_message = "Team keys must be 2-18 character lowercase resource names and DNS subdomains must be valid labels."
  }

  validation {
    condition = alltrue(flatten([
      for config in values(var.teams) : [
        for id in config.artifact_registry.github_repository_ids :
        var.github_repository_owner_id != null && can(regex("^[0-9]+$", id))
      ] if config.artifact_registry != null
    ]))
    error_message = "GitHub publishing requires numeric repository IDs and an explicit trusted owner ID."
  }
}
