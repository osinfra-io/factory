locals {
  cloud_sql_proxy_image = "gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.38.6"

  global = data.terraform_remote_state.global.outputs

  namespace = "ate-system"

  postgres_setup_job_name = "agent-substrate-postgres-setup"

  stage = "agent-substrate"

  substrate_postrender = {
    args = [
      abspath("${path.module}/add-cloud-sql-proxy.sh"),
      local.global.cloud_sql_connection_name,
      local.cloud_sql_proxy_image,
      local.global.cloud_sql_service_account_email,
    ]
    binary_path = "bash"
  }

  terraform_remote_state_global_workspace = "runtime-agent-substrate-${coalesce(module.core_helpers.environment, "unsupported")}"
}
