output "cloud_sql_connection_name" {
  description = "Connection name (project:region:instance) of the agent-substrate Cloud SQL instance"
  value       = local.cloud_sql_instance.connection_name
}

output "cloud_sql_private_ip_address" {
  description = "Private IP address of the agent-substrate Cloud SQL instance; the regional stage's one-time role Job reaches it directly, since it runs inside the instance's VPC"
  value       = local.cloud_sql_instance.private_ip_address
}

output "cloud_sql_service_account_email" {
  description = "Google service account the Cloud SQL Auth Proxy impersonates through Workload Identity"
  value       = google_service_account.agent_substrate_cloud_sql.email
}

output "database_name" {
  description = "Name of the agent-substrate database"
  value       = google_sql_database.agent_substrate.name
}

output "object_store_snapshot_location" {
  description = "Cluster-wide GCS snapshot URI for the substrate chart's ateApi.snapshotLocation"
  value       = "gs://${module.agent_substrate_object_store.name}/"
}

output "object_store_transfer_service_account_email" {
  description = "Google service account ate-api-server and atelet's objectstore-plugin sidecars impersonate through Workload Identity for snapshot transfers"
  value       = google_service_account.agent_substrate_object_store.email
}

output "owner_user" {
  description = "Name of the PostgreSQL owner login; must be granted membership in the substrate_owner role before first use"
  value       = local.owner_user
}

output "postgres_admin_password" {
  description = "Password for the built-in postgres administrator login, used only by the regional stage's one-time role and grant Job"
  sensitive   = true
  value       = random_password.agent_substrate_admin.result
}

output "postgres_setup_env" {
  description = "Administrator and login passwords consumed only by the regional stage's one-time role and grant Job"
  sensitive   = true
  value = {
    ADMIN_PASSWORD     = random_password.agent_substrate_admin.result
    OWNER_PASSWORD     = random_password.agent_substrate_owner.result
    READWRITE_PASSWORD = random_password.agent_substrate_readwrite.result
  }
}

output "read_write_user" {
  description = "Name of the PostgreSQL read/write login; must be granted membership in the substrate_readwrite role before first use"
  value       = local.read_write_user
}

output "secret_env" {
  description = "Owner and read/write PostgreSQL connection strings for the substrate-postgres-owner and substrate-postgres-readwrite Secrets"
  sensitive   = true
  value       = local.secret_env
}
