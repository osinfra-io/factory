terraform {
  required_providers {
    google = {
      source = "hashicorp/google"
    }
    google-beta = {
      source = "hashicorp/google-beta"
    }
  }
}

provider "google" {
  alias                 = "budget"
  billing_project       = var.google_quota_project
  user_project_override = true
}
