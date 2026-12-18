locals {
  authentik_config = data.terraform_remote_state.authentik_config.outputs

  authentik_config_workspace = "runtime-authentik-config-${coalesce(module.core_helpers.environment, "unsupported")}"

  environment_domain = data.terraform_remote_state.istio_global.outputs.environment_domain

  flux_base_url = "https://${local.flux_hostname}"

  flux_hostname = "${local.location}.flux.${local.environment_domain}"

  namespace = "flux-system"

  stage = "flux"

  terraform_remote_state_istio_global_workspace = "runtime-istio-${coalesce(module.core_helpers.environment, "unsupported")}"
}
