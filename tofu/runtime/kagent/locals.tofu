locals {
  assembly = data.terraform_remote_state.assembly.outputs

  cloud_sql_instance = one([
    for instance in data.google_sql_database_instances.kagent.instances :
    instance
    if instance.region == local.primary_region && startswith(instance.name, "kagent-")
  ])

  cloud_sql_member = "serviceAccount:${google_service_account.kagent_cloud_sql.email}"

  database_name = "kagent"

  kubernetes_namespace = "kagent"

  # Matches the Deployment and ServiceAccount names the chart's kagent.fullname helper resolves
  # to when the Helm release is named "kagent", which the module hardcodes.
  kubernetes_service_account = "kagent-controller"

  owner_user = "kagent_owner_user"

  # Every kagent instance points at the single Cloud SQL primary.
  primary_region = "us-east1"

  project = local.assembly.workload_projects[var.team].id

  read_write_user = "kagent_readwrite_user"

  # The kagent_owner and kagent_readwrite roles match the regional stage's one-time setup Job's
  # own role names, so neither needs to be set explicitly.
  #
  # Like Agent Substrate, only one zone's regional stage may be deployed per environment until
  # per-cluster database/schema isolation is implemented, since every regional stage would
  # otherwise become an independent controller over the same kagent_owner-owned schema.
  secret_env = {
    ownerConnectionString     = "postgresql://${local.owner_user}:${random_password.kagent_owner.result}@127.0.0.1:5432/${local.database_name}?sslmode=disable"
    readWriteConnectionString = "postgresql://${local.read_write_user}:${random_password.kagent_readwrite.result}@127.0.0.1:5432/${local.database_name}?sslmode=disable"
  }

  terraform_remote_state_assembly_workspace = "assembly-main-${coalesce(module.core_helpers.environment, "unsupported")}"

  workload_identity_member = "serviceAccount:${local.project}.svc.id.goog[${local.kubernetes_namespace}/${local.kubernetes_service_account}]"
}
