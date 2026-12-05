module "flux_operator" {
  source = "../../../tofu/modules/kubernetes/flux/regional"

  admin_group                     = "factory: Flux Admins"
  oauth2_authentik_ca_certificate = var.flux_oauth2_authentik_ca_certificate
  oauth2_base_url                 = "https://flux.localhost"
  oauth2_client_id                = var.flux_oauth2_client_id
  oauth2_client_secret            = var.flux_oauth2_client_secret
  oauth2_enabled                  = var.flux_oauth2_enabled
  oauth2_host_alias_ip            = var.flux_oauth2_host_alias_ip
  oauth2_issuer_url               = var.flux_oauth2_issuer_url
  reader_group                    = "factory: Flux Readers"
}
