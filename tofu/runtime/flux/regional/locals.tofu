locals {
  authentik_config = data.terraform_remote_state.authentik_config.outputs

  authentik_config_workspace = "runtime-authentik-config-${coalesce(module.core_helpers.environment, "unsupported")}"

  config_instances = local.location == "us-east1-b" ? local.instances : toset([])

  # The shared endpoint targets the config cluster, keeping in-memory OIDC sessions on one UI.
  flux_base_url = local.location == "us-east1-b" ? "https://${local.global.flux_hostname}" : "https://${local.flux_hostname}"

  flux_hostname = "${local.location}.flux.${local.team_hostname}"

  flux_operator_group = "${local.cluster.team}: Flux Operators"

  flux_web_selector = {
    "app.kubernetes.io/instance" = "flux-web"
    "app.kubernetes.io/name"     = "flux-operator"
  }

  global = data.terraform_remote_state.istio_global.outputs

  global_dns_name = "${local.global.flux_hostname}."

  labels = {
    env  = module.core_helpers.environment
    team = local.cluster.team
  }

  mcs_clusters = [{ link = "us-east1/${local.cluster.team}-us-east1-b" }]

  namespace = "flux-system"

  project = local.cluster.project_id

  service_annotations = {
    "cloud.google.com/app-protocols"  = jsonencode({ https = "HTTPS" })
    "cloud.google.com/backend-config" = jsonencode({ default = "flux-web-backend" })
    "cloud.google.com/neg"            = jsonencode({ ingress = true })
  }

  stage = "flux"

  team_hostname = data.terraform_remote_state.istio_global.outputs.team_hostname

  terraform_remote_state_istio_global_workspace = "runtime-istio-${coalesce(module.core_helpers.environment, "unsupported")}"

  zonal_certificate_name = "${local.zonal_ingress_name}-tls"

  zonal_dns_name = "${local.flux_hostname}."

  zonal_ingress_name = "flux-${local.location}"
}
