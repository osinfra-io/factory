# The Cloud SQL Auth Proxy sidecar patched into the kagent controller connects as this service
# account through Workload Identity; the login users below still authenticate with their own
# passwords over that tunnel, matching authentik's and agent-substrate's pattern.

resource "google_project_iam_member" "kagent_cloud_sql_client" {
  member  = local.cloud_sql_member
  project = local.project
  role    = "roles/cloudsql.client"
}

resource "google_service_account" "kagent_cloud_sql" {
  account_id   = "kagent-cloud-sql"
  display_name = "kagent Cloud SQL Auth Proxy"
  project      = local.project
}

resource "google_service_account_iam_member" "kagent_cloud_sql_workload_identity" {
  member             = local.workload_identity_member
  role               = "roles/iam.workloadIdentityUser"
  service_account_id = google_service_account.kagent_cloud_sql.name
}

resource "google_sql_database" "kagent" {
  lifecycle {
    precondition {
      condition = local.cloud_sql_instance != null

      error_message = "No Cloud SQL instance matching kagent-* was found in ${local.primary_region}; apply Assembly with the kagent cloud_sql entry first."
    }
  }

  instance = local.cloud_sql_instance.name
  name     = local.database_name
  project  = local.project
}

# The kagent chart runs with separate owner and read/write logins and rejects a login without the
# required group-role membership, so the owner and read/write logins below are not enough by
# themselves; the regional stage's one-time Job creates and grants the kagent_owner and
# kagent_readwrite roles using this administrator login. The login is restricted to local
# connections inside the instance by Cloud SQL default, and its password is scrambled once the
# Job has run.

resource "google_sql_user" "kagent_admin" {
  instance = local.cloud_sql_instance.name
  name     = "postgres"
  password = random_password.kagent_admin.result
  project  = local.project
}

# The owner and read/write logins are intentionally not created as google_sql_user resources.
# Cloud SQL's API always grants an API-created, non-IAM PostgreSQL user the cloudsqlsuperuser
# role with CREATEROLE and CREATEDB set directly on the role, which the regional stage's one-time
# Job rejects as an unexpected managed-role conflict before it will create the kagent_owner and
# kagent_readwrite roles. The Job's own CREATE ROLE statements create these restricted logins
# directly over the administrator connection instead, bypassing that automatic grant entirely.

# These passwords are generated once and shared by every regional deployment, so all instances
# authenticate the same owner and read/write logins against the single Cloud SQL primary.

resource "random_password" "kagent_admin" {
  length  = 32
  special = false
}

resource "random_password" "kagent_owner" {
  length  = 32
  special = false
}

resource "random_password" "kagent_readwrite" {
  length  = 32
  special = false
}
