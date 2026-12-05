locals {
  authentik_url = "https://${data.terraform_remote_state.istio_global.outputs.authentik_hostname}"

  global = data.terraform_remote_state.global.outputs

  namespace = "authentik"

  secret_name = "authentik-env"

  stage = "authentik"

  terraform_remote_state_global_workspace = "runtime-authentik-${coalesce(module.core_helpers.environment, "unsupported")}"

  terraform_remote_state_istio_global_workspace = "runtime-istio-${coalesce(module.core_helpers.environment, "unsupported")}"
}
