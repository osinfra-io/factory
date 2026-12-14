locals {
  cloud_sql_proxy_image = "gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.38.6"

  controller_postrender = {
    args = [
      abspath("${path.module}/add-cloud-sql-proxy.sh"),
      local.global.cloud_sql_connection_name,
      local.cloud_sql_proxy_image,
      local.global.cloud_sql_service_account_email,
      local.postgres_credentials_checksum,
    ]
    binary_path = "bash"
  }

  global = data.terraform_remote_state.global.outputs

  namespace = "kagent"

  # Changes whenever the owner/read-write connection strings change, so the postrender script can
  # stamp it onto the kagent controller's pod template and force a rollout; the chart reads these
  # Secrets through environment variables, which do not refresh on their own when a password
  # rotates.
  postgres_credentials_checksum = nonsensitive(sha256(jsonencode(local.global.secret_env)))

  # The Job only reruns when its own spec changes, so its name must change whenever the SQL
  # script or the credentials it applies change; otherwise Helm would proceed against a stale
  # schema/role setup after a rotated password or an updated script. Hashing a sensitive input is
  # safe here because only the resulting SHA-256 digest (not the credentials themselves) is
  # exposed in the plan.
  postgres_setup_job_full_name = "${local.postgres_setup_job_name}-${local.postgres_setup_job_suffix}"

  postgres_setup_job_name = "kagent-postgres-setup"

  postgres_setup_job_suffix = substr(nonsensitive(sha256(jsonencode({
    env = local.global.postgres_setup_env
    sql = filesha256("${path.module}/postgres-setup.sql")
  }))), 0, 10)

  stage = "kagent"

  terraform_remote_state_global_workspace = "runtime-kagent-${coalesce(module.core_helpers.environment, "unsupported")}"
}
