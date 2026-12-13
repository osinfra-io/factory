output "cloud_sql_connection_name" {
  description = "Cloud SQL connection name for Backstage"
  value       = local.cloud_sql_connection_name
}

output "cloud_sql_service_account_email" {
  description = "Google service account for the Backstage Cloud SQL proxy"
  value       = google_service_account.backstage_cloud_sql.email
}

output "database_password" {
  description = "Password of the Backstage PostgreSQL user"
  sensitive   = true
  value       = random_password.backstage_database.result
}

output "ingress_address_name" {
  description = "Name of the persistent Backstage ingress address"
  value       = google_compute_global_address.backstage.name
}

output "session_secret" {
  description = "Secret used to protect Backstage authentication sessions"
  sensitive   = true
  value       = random_password.backstage_session.result
}
