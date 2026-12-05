module "onboarding" {
  source = "../../modules/google/kubernetes-engine/regional/onboarding"

  enabled                                  = var.runtime_enabled
  platform_namespaces                      = local.platform_namespaces
  workload_identity_service_account_emails = {}
}
