data "google_sql_database_instances" "backstage" {
  project = local.project
}

data "terraform_remote_state" "assembly" {
  backend = "gcs"
  config = {
    bucket = var.bucket
    prefix = "assembly"
  }
  workspace = local.terraform_remote_state_assembly_workspace
}

data "terraform_remote_state" "istio_global" {
  backend = "gcs"
  config = {
    bucket = var.bucket
    prefix = "runtime"
  }
  workspace = local.terraform_remote_state_istio_global_workspace
}
