# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  application_groups = {
    for key, group in module.team_access.application_groups : key => merge(group, {
      members = var.revoke_application_access ? [] : group.members
    })
  }

  browser_group_policy_bindings = {
    agentgateway = {
      groups      = ["factory: agentgateway Admins"]
      host        = "https://agentgateway.localhost"
      icon        = "https://docs.osinfra.io/img/authentik/applications/agentgateway.svg"
      launch_url  = "https://agentgateway.localhost/ui/"
      name        = "agentgateway"
      policy_name = "agentgateway-browser-access"
    }
    development = {
      groups      = ["all"]
      host        = "https://dev.localhost"
      icon        = "https://docs.osinfra.io/img/mirko-transparent.png"
      launch_url  = "https://dev.localhost/factory-health/auth"
      name        = "factory-health"
      policy_name = "local-development-browser-access"
    }
    floor = {
      groups      = ["all"]
      hidden      = true
      host        = "https://floor.localhost"
      name        = "floor"
      policy_name = "floor-browser-access"
    }
    flux-browser = {
      groups      = ["factory: Flux Readers", "factory: Flux Admins"]
      host        = "https://flux.localhost"
      icon        = "https://docs.osinfra.io/img/authentik/applications/flux.svg"
      launch_url  = "https://flux.localhost/"
      name        = "Flux (Browser)"
      policy_name = "flux-browser-access"
    }
    kagent = {
      groups      = ["factory: kagent Admins"]
      host        = "https://kagent.localhost"
      icon        = "https://docs.osinfra.io/img/authentik/applications/kagent.svg"
      launch_url  = "https://kagent.localhost/"
      name        = "kagent"
      policy_name = "kagent-browser-access"
    }
  }

  for_each = var.import_built_in_brand ? toset(["built_in"]) : toset([])

  superuser_group_keys = ["factory/authentik-admins"]

  team_access_teams = {
    for team_key, team in var.teams : team_key => {
      authentik_groups = {
        for key, group in team.authentik_groups : key => merge(group, {
          members = merge(group.members, var.local_test_user_email == null ? {} : {
            (var.environment) = [var.local_test_user_email]
          })
        })
      }
    }
  }
}
