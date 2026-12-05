module "authentik" {
  source = "../../../modules/kubernetes/authentik/regional"

  depends_on = [kubernetes_secret_v1.authentik]

  for_each = local.instances

  cloud_sql_connection_name        = local.global.cloud_sql_connection_name
  existing_secret                  = kubernetes_secret_v1.authentik[each.key].metadata[0].name
  external_database_name           = local.global.database_name
  external_database_user           = local.global.database_user
  google_service_account_email     = local.global.cloud_sql_service_account_email
  namespace                        = local.namespace
  server_replicas                  = var.server_replicas
  server_resources_requests_cpu    = var.server_resources_requests_cpu
  server_resources_requests_memory = var.server_resources_requests_memory
  web_base_url                     = local.authentik_url
  worker_replicas                  = var.worker_replicas
  worker_resources_requests_cpu    = var.worker_resources_requests_cpu
  worker_resources_requests_memory = var.worker_resources_requests_memory
}

resource "kubernetes_secret_v1" "authentik" {
  for_each = local.instances

  data = local.global.secret_env

  metadata {
    name      = local.secret_name
    namespace = local.namespace
  }

  type = "Opaque"
}
