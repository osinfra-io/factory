mock_provider "google" {
  mock_data "google_sql_database_instances" {
    defaults = {
      instances = []
    }
  }

  mock_resource "google_compute_global_address" {
    defaults = {
      address = "192.0.2.1"
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      email = "backstage-cloud-sql@factory-sandbox.iam.gserviceaccount.com"
      name  = "projects/factory-sandbox/serviceAccounts/backstage-cloud-sql@factory-sandbox.iam.gserviceaccount.com"
    }
  }
}

mock_provider "random" {}

mock_provider "terraform" {
  mock_data "terraform_remote_state" {
    defaults = {
      outputs = {
        environment_domain               = "sb.osinfra.io"
        environment_public_dns_zone_name = "sb-osinfra-io"
        gateway_dns = {
          "factory.sb.osinfra.io" = {
            managed_zone = "factory-sandbox"
            project      = "factory-dns"
          }
        }
        shared_vpc = {
          host_project_id = "factory-dns"
        }
        team_hostname = "factory.sb.osinfra.io"
        workload_projects = {
          factory = { id = "factory-sandbox" }
        }
      }
    }
  }
}

variables {
  bucket = "fixture-state"
}

run "missing_database" {
  command = plan

  expect_failures = [google_sql_database.backstage, google_sql_user.backstage]
}

run "backstage_database" {
  command = plan

  override_data {
    target = data.google_sql_database_instances.backstage
    values = {
      instances = [{
        available_maintenance_versions                   = null
        backupdr_backup                                  = null
        blue_green_deployment                            = null
        clone                                            = null
        connection_name                                  = "factory-sandbox:us-east1:backstage-primary"
        database_center_integration                      = null
        database_version                                 = null
        deletion_policy                                  = null
        deletion_protection                              = null
        dns_name                                         = null
        dns_names                                        = null
        encryption_confidential_mode                     = null
        encryption_key_name                              = null
        enforce_new_sql_network_architecture             = null
        final_backup_description                         = null
        first_ip_address                                 = null
        include_replicas_for_major_version_upgrade       = null
        instance_type                                    = null
        ip_address                                       = null
        maintenance_version                              = null
        master_instance_name                             = null
        name                                             = "backstage-primary"
        node_count                                       = null
        point_in_time_restore_context                    = null
        private_ip_address                               = null
        project                                          = null
        psc_service_attachment_link                      = null
        public_ip_address                                = null
        region                                           = "us-east1"
        replica_configuration                            = null
        replica_names                                    = null
        replication_cluster                              = null
        restore_backup_context                           = null
        root_password                                    = null
        root_password_wo                                 = null
        root_password_wo_version                         = null
        self_link                                        = null
        server_ca_cert                                   = null
        service_account_email_address                    = null
        settings                                         = null
        switch_transaction_logs_to_cloud_storage_enabled = null
      }]
    }
  }

  assert {
    condition = (
      google_sql_database.backstage.instance == "backstage-primary" &&
      google_sql_database.backstage.name == "backstage" &&
      google_sql_user.backstage.instance == "backstage-primary" &&
      google_sql_user.backstage.name == "backstage" &&
      google_project_iam_member.backstage_cloud_sql_client.role == "roles/cloudsql.client" &&
      google_service_account_iam_member.backstage_cloud_sql_workload_identity.member == "serviceAccount:factory-sandbox.svc.id.goog[backstage/backstage]" &&
      output.cloud_sql_connection_name == "factory-sandbox:us-east1:backstage-primary" &&
      output.ingress_address_name == "backstage-us-east1-b" &&
      google_dns_record_set.backstage.name == "backstage.sb.osinfra.io." &&
      google_dns_record_set.backstage.rrdatas == tolist(["192.0.2.1"])
    )
    error_message = "Backstage must use its primary Cloud SQL database, dedicated Workload Identity, and persistent ingress address and DNS."
  }
}
