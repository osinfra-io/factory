module "flux_operator" {
  source = "../../../modules/kubernetes/flux/regional"

  for_each = local.instances

  admin_group          = "${local.cluster.team}: Flux Admins"
  namespace            = local.namespace
  oauth2_base_url      = local.flux_base_url
  oauth2_client_id     = local.authentik_config.flux_client_id
  oauth2_client_secret = local.authentik_config.flux_client_secret
  oauth2_enabled       = true
  oauth2_issuer_url    = local.authentik_config.flux_issuer_url
  reader_group         = "${local.cluster.team}: Flux Readers"
}
