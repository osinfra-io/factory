# GCS snapshot object store. ate-api-server brokers a credential exchange for atelet and its own
# objectstore-plugin sidecar: its already Workload-Identity-bound Cloud SQL Auth Proxy service
# account impersonates this dedicated service account to mint short-lived transfer tokens, so
# atelet never needs its own Google identity. This replaces the bundled RustFS deployment's
# static access/secret keys for real environments.
# https://github.com/osinfra-io/factory/issues/30
# https://github.com/ai-on-gke/substrate-gke (docs/guides/operator-install.md, "Snapshot storage")

# Substrate v1.0.1's cleanup deletes live objects without specifying a generation, so with the
# module's default versioning enabled, cleaned-up snapshots would remain as noncurrent, billable
# versions indefinitely; disable versioning rather than bound it with a lifecycle rule the module
# doesn't yet support.

module "agent_substrate_object_store" {
  source = "../../modules/google/storage-bucket"

  location   = local.primary_region
  name       = local.object_store_bucket_name
  project    = local.project
  versioning = false
}

# The Cloud SQL Auth Proxy sidecar patched into ate-api-server connects as this service account
# through Workload Identity to establish the tunnel to the private-IP instance; the login users
# below still authenticate with their own passwords over that tunnel, matching authentik's pattern.
# This is also the only Google identity ate-api-server's pods carry, so it doubles as the
# impersonator for the snapshot transfer service account above.

resource "google_project_iam_member" "agent_substrate_cloud_sql_client" {
  member  = local.cloud_sql_member
  project = local.project
  role    = "roles/cloudsql.client"
}

resource "google_service_account" "agent_substrate_cloud_sql" {
  account_id   = "agent-substrate-cloud-sql"
  display_name = "Agent Substrate Cloud SQL Auth Proxy"
  project      = local.project
}

resource "google_service_account" "agent_substrate_object_store" {
  account_id   = "agent-substrate-object-store"
  display_name = "Agent Substrate Snapshot Object Store"
  project      = local.project
}

resource "google_service_account_iam_member" "agent_substrate_cloud_sql_workload_identity" {
  member             = local.workload_identity_member
  role               = "roles/iam.workloadIdentityUser"
  service_account_id = google_service_account.agent_substrate_cloud_sql.name
}

resource "google_service_account_iam_member" "agent_substrate_object_store_token_creator" {
  member             = local.cloud_sql_member
  role               = "roles/iam.serviceAccountTokenCreator"
  service_account_id = google_service_account.agent_substrate_object_store.name
}

resource "google_sql_database" "agent_substrate" {
  lifecycle {
    precondition {
      condition = local.cloud_sql_instance != null

      error_message = "No Cloud SQL instance matching agent-substrate-* was found in ${local.primary_region}; apply Assembly with the agent-substrate cloud_sql entry first."
    }
  }

  instance = local.cloud_sql_instance.name
  name     = local.database_name
  project  = local.project
}

# The substrate chart runs SET ROLE after connecting and rejects a login without the required
# group-role membership, so the owner and read/write logins below are not enough by themselves;
# the regional stage's one-time Job creates and grants the substrate_owner and substrate_readwrite
# roles using this administrator login. The login is restricted to local connections inside the
# instance by Cloud SQL default, and its password is scrambled once the Job has run.
# https://github.com/ai-on-gke/substrate-gke/blob/main/tools/setup-gcp/cloud-sql.md#2-one-time-roles-and-schema-privileges

resource "google_sql_user" "agent_substrate_admin" {
  instance = local.cloud_sql_instance.name
  name     = "postgres"
  password = random_password.agent_substrate_admin.result
  project  = local.project
}

resource "google_storage_bucket_iam_member" "agent_substrate_object_store_admin" {
  bucket = module.agent_substrate_object_store.name
  member = "serviceAccount:${google_service_account.agent_substrate_object_store.email}"
  role   = "roles/storage.objectAdmin"
}

# ate-api-server's control sidecar runs snapshot copy/cleanup operations with its ambient Cloud
# SQL Auth Proxy identity rather than impersonating the transfer service account above (only
# individual transfer tokens do that), so that identity needs its own object access on the bucket.

resource "google_storage_bucket_iam_member" "agent_substrate_object_store_cloud_sql_admin" {
  bucket = module.agent_substrate_object_store.name
  member = local.cloud_sql_member
  role   = "roles/storage.objectAdmin"
}

resource "google_storage_bucket_iam_member" "agent_substrate_object_store_viewer" {
  bucket = module.agent_substrate_object_store.name
  member = "serviceAccount:${google_service_account.agent_substrate_object_store.email}"
  role   = "roles/storage.legacyBucketReader"
}

# The owner and read/write logins are intentionally not created as google_sql_user resources.
# Cloud SQL's API always grants an API-created, non-IAM PostgreSQL user the cloudsqlsuperuser
# role with CREATEROLE and CREATEDB set directly on the role, which the regional stage's one-time
# Job rejects as an unexpected managed-role conflict before it will create the substrate_owner and
# substrate_readwrite roles. The Job's own CREATE ROLE statements create these restricted logins
# directly over the administrator connection instead, bypassing that automatic grant entirely.

# These passwords are generated once and shared by every regional deployment, so all instances
# authenticate the same owner and read/write logins against the single Cloud SQL primary.

resource "random_password" "agent_substrate_admin" {
  length  = 32
  special = false
}

resource "random_password" "agent_substrate_owner" {
  length  = 32
  special = false
}

resource "random_password" "agent_substrate_readwrite" {
  length  = 32
  special = false
}
