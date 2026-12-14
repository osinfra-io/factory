mock_provider "google" {}
mock_provider "random" {}

mock_provider "terraform" {
  mock_data "terraform_remote_state" {
    defaults = {
      outputs = {
        cloud_sql_instances = {}
        private_dns = {
          dns_name = "private.sb.osinfra.io."
          name     = "private-sb-osinfra-io"
        }
        regional_subnets = {}
        shared_vpc = {
          host_project_id = "factory-tfabc-sb"
          name            = "standard-shared"
        }
      }
    }
  }
}

variables {
  bucket = "sandbox-bootstrap-state"
}

run "omits_regional_resources_without_requests" {
  command = plan

  assert {
    condition = (
      length(module.google_cloud_sql) == 0 &&
      length(google_dns_record_set.cloud_sql) == 0 &&
      length(module.google_network_subnets) == 0 &&
      length(module.google_network_master_subnets) == 0 &&
      length(module.google_network_nat) == 0 &&
      length(output.cloud_sql_instances) == 0 &&
      length(output.runtime_networks) == 0
    )
    error_message = "An empty region must not create databases, database DNS, subnets, NAT, or Runtime networks."
  }
}
