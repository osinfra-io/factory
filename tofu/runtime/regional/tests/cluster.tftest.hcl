mock_provider "google" {}
mock_provider "random" {
  mock_resource "random_id" {
    defaults = {
      hex = "abcd1234"
    }
  }
}

mock_provider "terraform" {
  mock_data "terraform_remote_state" {
    defaults = {
      outputs = {
        runtime_networks = {
          factory-us-east1-b = {
            artifact_registry_repository = "projects/factory-tfabc-sb/locations/us/repositories/factory-virtual"
            enable_gke_hub_host          = true
            host_project_id              = "factory-tfabc-sb"
            location                     = "us-east1-b"
            network                      = "standard-shared"
            private_endpoint_subnetwork  = "factory-us-east1-b-master"
            project_id                   = "factory-tfdef-sb"
            region                       = "us-east1"
            subnet                       = "factory-us-east1-b"
            team                         = "factory"
          }
          factory-us-east1-c = {
            artifact_registry_repository = "projects/factory-tfabc-sb/locations/us/repositories/factory-virtual"
            enable_gke_hub_host          = false
            host_project_id              = "factory-tfabc-sb"
            location                     = "us-east1-c"
            network                      = "standard-shared"
            private_endpoint_subnetwork  = "factory-us-east1-c-master"
            project_id                   = "factory-tfdef-sb"
            region                       = "us-east1"
            subnet                       = "factory-us-east1-c"
            team                         = "factory"
          }
        }
      }
    }
  }
}

variables {
  bucket = "sandbox-bootstrap-state"
}

run "creates_only_the_workspace_zone_cluster" {
  command = plan

  assert {
    condition     = keys(local.clusters) == ["factory-us-east1-b"]
    error_message = "A zonal Runtime workspace must create only its own cluster."
  }
}

run "destroys_the_cluster_when_runtime_is_disabled" {
  command = plan

  variables {
    runtime_enabled = false
  }

  assert {
    condition     = length(local.clusters) == 0
    error_message = "A disabled Runtime workspace must not declare any clusters."
  }
}

run "omits_a_cluster_without_an_assembly_network" {
  command = plan

  override_data {
    target = data.terraform_remote_state.assembly_regional
    values = {
      outputs = {
        runtime_networks = {}
      }
    }
  }

  assert {
    condition     = length(local.clusters) == 0 && length(module.google_kubernetes_engine_regional) == 0
    error_message = "A location omitted by Assembly must not create a cluster."
  }
}
