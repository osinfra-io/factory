locals {
  assembly = data.terraform_remote_state.assembly.outputs

  cloud_sql_instance = one([
    for instance in data.google_sql_database_instances.agent_substrate.instances :
    instance
    if instance.region == local.primary_region && startswith(instance.name, "agent-substrate-")
  ])

  cloud_sql_member = "serviceAccount:${google_service_account.agent_substrate_cloud_sql.email}"

  database_name = "substrate"

  kubernetes_namespace = "ate-system"

  # Matches the Deployment and ServiceAccount names the chart's substrate.fullname helper
  # resolves to when the Helm release is named "substrate", which the module hardcodes.
  kubernetes_service_account = "ate-api-server"

  object_store_bucket_name = "${local.project}-agent-substrate-snapshots"

  owner_user = "substrate_owner_user"

  # Every agent-substrate instance points at the single Cloud SQL primary.
  primary_region = "us-east1"

  project = local.assembly.workload_projects[var.team].id

  read_write_user = "substrate_readwrite_user"

  # The substrate_owner and substrate_readwrite roles are the chart's own defaults for
  # postgres.ownerRole and postgres.readWriteRole, so neither needs to be set explicitly.
  #
  # Unlike authentik, which supports multiple nodes sharing one database by design, upstream
  # substrate v1.0.1 documents attaching more than one Kubernetes cluster to a single
  # installation as unsupported: every regional stage that consumes these connection strings
  # becomes an independent control plane over the same substrate_owner-owned schema, so running
  # more than one at a time would let them silently share worker/actor records. Until per-cluster
  # database/schema isolation is implemented (see osinfra-io/factory#29), only one zone's
  # regional stage may be deployed per environment.
  secret_env = {
    ownerConnectionString     = "postgresql://${local.owner_user}:${random_password.agent_substrate_owner.result}@127.0.0.1:5432/${local.database_name}?sslmode=disable"
    readWriteConnectionString = "postgresql://${local.read_write_user}:${random_password.agent_substrate_readwrite.result}@127.0.0.1:5432/${local.database_name}?sslmode=disable"
  }

  terraform_remote_state_assembly_workspace = "assembly-main-${coalesce(module.core_helpers.environment, "unsupported")}"

  workload_identity_member = "serviceAccount:${local.project}.svc.id.goog[${local.kubernetes_namespace}/${local.kubernetes_service_account}]"
}
