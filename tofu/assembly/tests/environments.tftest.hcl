mock_provider "google" {
  mock_data "google_logging_project_settings" {
    defaults = {
      kms_service_account_id = "service-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }

  mock_data "google_storage_project_service_account" {
    defaults = {
      member = "serviceAccount:service-123456789012@gs-project-accounts.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_iam_workload_identity_pool" {
    defaults = {
      name = "projects/123456789012/locations/global/workloadIdentityPools/github-registry-publishers"
    }
  }

  mock_resource "google_logging_project_sink" {
    defaults = {
      writer_identity = "serviceAccount:logging@example.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      email = "factory-publisher@factory-tfabc-sb.iam.gserviceaccount.com"
      name  = "projects/factory-tfabc-sb/serviceAccounts/factory-publisher@factory-tfabc-sb.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google" {
  alias = "budget"
}

mock_provider "google-beta" {
  mock_resource "google_project_service_identity" {
    defaults = {
      member = "serviceAccount:service-123456789012@container-engine-robot.iam.gserviceaccount.com"
    }
  }
}
mock_provider "random" {
  mock_resource "random_id" {
    defaults = {
      hex = "tfabcd"
    }
  }
}

mock_provider "terraform" {
  mock_data "terraform_remote_state" {
    defaults = {
      outputs = {
        teams = {
          factory = { team_folder_id = "folders/123456789" }
        }
      }
    }
  }
}

variables {
  bucket               = "sandbox-bootstrap-state"
  google_quota_project = "sandbox-bootstrap"
  prefix               = "foundation"
}

run "filters_the_declared_factory_resources" {
  command = plan

  assert {
    condition = var.environment == "sandbox" ? (
      toset(keys(output.cloud_sql_instances)) == toset(["factory/agent-substrate", "factory/authentik", "factory/backstage", "factory/kagent"]) &&
      toset(keys(output.regional_subnets["us-east1"])) == toset(["factory-us-east1-b", "factory-us-east1-c", "factory-us-east1-d"]) &&
      toset(keys(output.regional_subnets["us-east4"])) == toset(["factory-us-east4-a", "factory-us-east4-b", "factory-us-east4-c"])
      ) : (
      length(output.cloud_sql_instances) == 0 &&
      length(output.regional_subnets) == 0 &&
      length(local.gke_teams) == 0
    )
    error_message = "Factory's databases and cluster locations must be enabled only in Sandbox."
  }

  assert {
    condition = (
      contains(local.workload_project_services["factory"], "sqladmin.googleapis.com") &&
      contains(local.workload_project_services["factory"], "container.googleapis.com") &&
      contains(local.workload_project_services["factory"], "multiclusteringress.googleapis.com")
    )
    error_message = "Declared capabilities must retain their APIs even in environments without active instances."
  }
}

run "filters_each_instance_and_location_independently" {
  command = plan

  variables {
    gke_fleet_host = null
    teams = {
      factory = {
        display_name = "Factory"
        workload_project = {
          cloud_sql = {
            sandbox-only = {
              database_version    = "POSTGRES_16"
              deletion_protection = false
              environments        = ["sandbox"]
              machine_tier        = "db-custom-1-3840"
              regions             = ["us-east1"]
            }
            shared = {
              database_version = "POSTGRES_16"
              environments     = ["sandbox", "development", "production"]
              machine_tier     = "db-custom-1-3840"
              regions          = ["us-east4"]
            }
          }
          kubernetes_engine = {
            locations = {
              us-east1-b = {
                environments = ["sandbox"]
                subnet       = var.teams["factory"].workload_project.kubernetes_engine.locations["us-east1-b"].subnet
              }
              us-east4-a = {
                environments = ["sandbox", "development", "production"]
                subnet       = var.teams["factory"].workload_project.kubernetes_engine.locations["us-east4-a"].subnet
              }
            }
          }
        }
      }
    }
  }

  assert {
    condition = (
      jsonencode(sort(keys(output.cloud_sql_instances))) == jsonencode(
        var.environment == "sandbox" ? ["factory/sandbox-only", "factory/shared"] :
        ["factory/shared"]
      ) &&
      jsonencode(sort(flatten([for region in values(output.regional_subnets) : keys(region)]))) == jsonencode(
        var.environment == "sandbox" ? ["factory-us-east1-b", "factory-us-east4-a"] :
        ["factory-us-east4-a"]
      )
    )
    error_message = "Databases and locations must be selected independently for the current environment."
  }

  assert {
    condition = (
      var.environment == "sandbox" ?
      !output.cloud_sql_instances["factory/sandbox-only"].deletion_protection && output.cloud_sql_instances["factory/shared"].deletion_protection :
      output.cloud_sql_instances["factory/shared"].deletion_protection
    )
    error_message = "Cloud SQL deletion protection must default to enabled and allow an explicit opt-out."
  }
}

run "rejects_a_disabled_fleet_host" {
  command = plan

  variables {
    gke_fleet_host = {
      location = "us-east1-b"
      team     = "factory"
    }
    teams = {
      factory = {
        display_name = "Factory"
        workload_project = {
          kubernetes_engine = {
            locations = {
              us-east1-b = {
                environments = [var.environment == "sandbox" ? "development" : "sandbox"]
                subnet       = var.teams["factory"].workload_project.kubernetes_engine.locations["us-east1-b"].subnet
              }
            }
          }
        }
      }
    }
  }

  expect_failures = [var.gke_fleet_host]
}

run "preserves_shared_team_resources_without_an_active_cluster" {
  command = plan

  variables {
    gke_fleet_host = null
    teams = {
      factory = {
        display_name = "Factory"
        workload_project = {
          kubernetes_engine = {
            dns_writers = ["group:dns-writers@example.com"]
            locations = {
              us-east1-b = {
                environments = [var.environment == "sandbox" ? "development" : "sandbox"]
                subnet       = var.teams["factory"].workload_project.kubernetes_engine.locations["us-east1-b"].subnet
              }
            }
          }
        }
      }
    }
  }

  assert {
    condition = (
      length(local.gke_teams) == 0 &&
      length(output.regional_subnets) == 0 &&
      contains(keys(output.artifact_registries), "factory") &&
      contains(keys(output.team_dns), "factory") &&
      contains(keys(google_dns_record_set.team_delegations), "factory") &&
      contains(keys(google_dns_managed_zone_iam_member.team_writers), "factory/group:dns-writers@example.com") &&
      contains(keys(output.workload_projects), "factory")
    )
    error_message = "Disabling all locations must not remove the requested team's DNS, registry, or workload project."
  }
}

run "rejects_empty_database_environments" {
  command = plan

  variables {
    gke_fleet_host = null
    teams = {
      factory = {
        display_name = "Factory"
        workload_project = {
          cloud_sql = {
            empty = {
              database_version = "POSTGRES_16"
              environments     = []
              machine_tier     = "db-custom-1-3840"
              regions          = ["us-east1"]
            }
          }
        }
      }
    }
  }

  expect_failures = [var.teams]
}

run "rejects_unknown_database_environments" {
  command = plan

  variables {
    gke_fleet_host = null
    teams = {
      factory = {
        display_name = "Factory"
        workload_project = {
          cloud_sql = {
            unknown = {
              database_version = "POSTGRES_16"
              environments     = ["staging"]
              machine_tier     = "db-custom-1-3840"
              regions          = ["us-east1"]
            }
          }
        }
      }
    }
  }

  expect_failures = [var.teams]
}

run "rejects_empty_cluster_environments" {
  command = plan

  variables {
    gke_fleet_host = null
    teams = {
      factory = {
        display_name = "Factory"
        workload_project = {
          kubernetes_engine = {
            locations = {
              us-east1-b = {
                environments = []
                subnet       = var.teams["factory"].workload_project.kubernetes_engine.locations["us-east1-b"].subnet
              }
            }
          }
        }
      }
    }
  }

  expect_failures = [var.teams]
}

run "rejects_unknown_cluster_environments" {
  command = plan

  variables {
    gke_fleet_host = null
    teams = {
      factory = {
        display_name = "Factory"
        workload_project = {
          kubernetes_engine = {
            locations = {
              us-east1-b = {
                environments = ["staging"]
                subnet       = var.teams["factory"].workload_project.kubernetes_engine.locations["us-east1-b"].subnet
              }
            }
          }
        }
      }
    }
  }

  expect_failures = [var.teams]
}
