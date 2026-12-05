locals {
  authentik_config = data.terraform_remote_state.authentik_config.outputs

  authentik_config_workspace = "runtime-authentik-config-${coalesce(module.core_helpers.environment, "unsupported")}"

  flux_base_url = "https://${local.flux_hostname}"

  flux_hostname = "${local.location}.flux.${local.team_hostname}"

  namespace = "flux-system"

  stage = "flux"

  team_hostname = data.terraform_remote_state.istio_global.outputs.team_hostname

  terraform_remote_state_istio_global_workspace = "runtime-istio-${coalesce(module.core_helpers.environment, "unsupported")}"
}
