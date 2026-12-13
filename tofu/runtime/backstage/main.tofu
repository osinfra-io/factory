resource "google_compute_global_address" "backstage" {
  name    = "backstage-us-east1-b"
  project = local.project
}

resource "google_dns_record_set" "backstage" {
  managed_zone = local.dns.managed_zone
  name         = local.google_dns_record_set_name
  project      = local.dns.project
  rrdatas      = [google_compute_global_address.backstage.address]
  ttl          = 300
  type         = "A"
}

resource "google_project_iam_member" "backstage_cloud_sql_client" {
  member  = local.cloud_sql_member
  project = local.project
  role    = "roles/cloudsql.client"
}

resource "google_service_account" "backstage_cloud_sql" {
  account_id   = "backstage-cloud-sql"
  display_name = "Backstage Cloud SQL Auth Proxy"
  project      = local.project
}

resource "google_service_account_iam_member" "backstage_cloud_sql_workload_identity" {
  member             = local.workload_identity_member
  role               = "roles/iam.workloadIdentityUser"
  service_account_id = google_service_account.backstage_cloud_sql.name
}

resource "google_sql_database" "backstage" {
  lifecycle {
    precondition {
      condition     = local.cloud_sql_instance != null
      error_message = "No Backstage Cloud SQL instance exists in ${local.primary_region}; apply Assembly first."
    }
  }

  instance = local.cloud_sql_instance.name
  name     = "backstage"
  project  = local.project
}

resource "google_sql_user" "backstage" {
  lifecycle {
    precondition {
      condition     = local.cloud_sql_instance != null
      error_message = "No Backstage Cloud SQL instance exists in ${local.primary_region}; apply Assembly first."
    }
  }

  instance = local.cloud_sql_instance.name
  name     = "backstage"
  password = random_password.backstage_database.result
  project  = local.project
}

resource "random_password" "backstage_database" {
  length  = 32
  special = false
}

resource "random_password" "backstage_session" {
  length  = 48
  special = false
}
