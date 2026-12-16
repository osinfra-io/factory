locals {
  cloud_sql_proxy_image = "gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.28.3"

  global = data.terraform_remote_state.global.outputs

  identity_setup_job_name = "agent-substrate-identity-setup"

  # Hashed for the same reason as postgres_setup_job_full_name below: a changed script or image
  # digest must force the Job to rerun rather than being silently skipped on later applies.
  identity_setup_job_full_name = "${local.identity_setup_job_name}-${local.identity_setup_job_suffix}"

  identity_setup_job_suffix = substr(sha256(jsonencode({
    image_digest = var.image_digest
    script       = filesha256("${path.module}/identity-setup.sh")
  })), 0, 10)

  image_parts = split("/", local.cluster.artifact_registry)

  image_registry = local.image_parts[0]

  image_repository = "${join("/", slice(local.image_parts, 1, length(local.image_parts)))}/podcertificate-controller-setup"

  namespace = "ate-system"

  postgres_setup_job_name = "agent-substrate-postgres-setup"

  # The Job only reruns when its own spec changes, so its name must change whenever the SQL
  # script or the credentials it applies change; otherwise Helm would proceed against a stale
  # schema/role setup after a rotated password or an updated script. Hashing a sensitive input is
  # safe here because only the resulting SHA-256 digest (not the credentials themselves) is
  # exposed in the plan.
  postgres_setup_job_full_name = "${local.postgres_setup_job_name}-${local.postgres_setup_job_suffix}"

  postgres_setup_job_suffix = substr(nonsensitive(sha256(jsonencode({
    env = local.global.postgres_setup_env
    sql = filesha256("${path.module}/postgres-setup.sql")
  }))), 0, 10)

  # Changes whenever the owner/read-write connection strings change, so the postrender script can
  # stamp it onto ate-api-server's pod template and force a rollout; the chart reads these Secrets
  # through environment variables, which do not refresh on their own when a password rotates.
  postgres_credentials_checksum = nonsensitive(sha256(jsonencode(local.global.secret_env)))

  stage = "agent-substrate"

  substrate_postrender = {
    args = [
      abspath("${path.module}/add-cloud-sql-proxy.sh"),
      local.global.cloud_sql_connection_name,
      local.cloud_sql_proxy_image,
      local.global.cloud_sql_service_account_email,
      local.postgres_credentials_checksum,
    ]
    binary_path = "bash"
  }

  terraform_remote_state_global_workspace = "runtime-agent-substrate-${coalesce(module.core_helpers.environment, "unsupported")}"
}
