locals {
  assembly = data.terraform_remote_state.assembly.outputs

  backstage_hostname = "backstage.${local.istio_global.environment_domain}"

  cloud_sql_connection_name = local.cloud_sql_instance == null ? null : local.cloud_sql_instance.connection_name

  cloud_sql_instance = one([
    for instance in data.google_sql_database_instances.backstage.instances :
    instance
    if instance.region == local.primary_region && startswith(instance.name, "backstage-")
  ])

  cloud_sql_member = "serviceAccount:${google_service_account.backstage_cloud_sql.email}"

  dns = {
    managed_zone = local.istio_global.environment_public_dns_zone_name
    project      = local.assembly.shared_vpc.host_project_id
  }

  google_dns_record_set_name = "${local.backstage_hostname}."

  istio_global = data.terraform_remote_state.istio_global.outputs

  primary_region = "us-east1"

  project = local.assembly.workload_projects[var.team].id

  terraform_remote_state_assembly_workspace = "assembly-main-${coalesce(module.core_helpers.environment, "unsupported")}"

  terraform_remote_state_istio_global_workspace = "runtime-istio-${coalesce(module.core_helpers.environment, "unsupported")}"

  workload_identity_member = "serviceAccount:${local.project}.svc.id.goog[backstage/backstage]"
}
