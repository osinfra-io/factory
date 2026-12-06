mock_provider "google" {}
mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "local" {}
mock_provider "terraform" {
  mock_data "terraform_remote_state" {
    defaults = {
      outputs = {
        clusters = {
          test = {
            ca_certificate = "dGVzdC1jbHVzdGVyLWNh"
            endpoint       = "127.0.0.1"
            project_id     = "test-workload-project"
            team           = "factory"
          }
        }
        flux_client_id                = "flux"
        flux_client_secret            = "test-secret"
        flux_hostname                 = "flux.factory.sandbox.osinfra.io"
        flux_issuer_url               = "https://authentik.factory.sandbox.osinfra.io/application/o/flux/"
        flux_mci_global_address       = "192.0.2.1"
        flux_mci_ssl_certificate_name = "flux-mci"
        flux_public_dns_zone_name     = "test-public-zone"
        shared_ingress_policy_name    = "test-ingress-policy"
        shared_vpc_host_project_id    = "test-host-project"
        team_hostname                 = "factory.sandbox.osinfra.io"
      }
    }
  }
}

variables {
  bucket = "test-state-bucket"
}

run "dedicated_https_ingress" {
  command = plan

  assert {
    condition = (
      kubernetes_manifest.flux_backendconfig["this"].manifest.spec.healthCheck.type == "HTTPS" &&
      kubernetes_manifest.flux_backendconfig["this"].manifest.spec.healthCheck.port == 8443 &&
      kubernetes_manifest.flux_backendconfig["this"].manifest.spec.securityPolicy.name == "test-ingress-policy" &&
      kubernetes_manifest.flux_frontendconfig["this"].manifest.spec.sslPolicy == "test-ingress-policy"
    )
    error_message = "Flux must use the existing frontend SSL policy and Cloud Armor boundary with HTTPS backend health checks."
  }

  assert {
    condition = (
      kubernetes_service_v1.flux_https["this"].spec[0].type == "NodePort" &&
      jsondecode(kubernetes_service_v1.flux_https["this"].metadata[0].annotations["cloud.google.com/app-protocols"]).https == "HTTPS" &&
      kubernetes_ingress_v1.flux["this"].metadata[0].annotations["kubernetes.io/ingress.allow-http"] == "false" &&
      kubernetes_ingress_v1.flux["this"].metadata[0].annotations["ingress.gcp.kubernetes.io/pre-shared-cert"] == "flux-us-east1-b-tls" &&
      !contains(keys(kubernetes_ingress_v1.flux["this"].metadata[0].annotations), "networking.gke.io/managed-certificates") &&
      google_compute_managed_ssl_certificate.flux["this"].managed[0].domains == tolist(["us-east1-b.flux.factory.sandbox.osinfra.io"])
    )
    error_message = "The dedicated GKE ingress must provision HTTPS-only with HTTPS NEGs and a pre-shared Google-managed certificate."
  }

  assert {
    condition = (
      kubernetes_manifest.flux_mcs["this"].manifest.spec.clusters == [{ link = "us-east1/factory-us-east1-b" }] &&
      local.flux_base_url == "https://flux.factory.sandbox.osinfra.io"
    )
    error_message = "The shared hostname must retain one canonical config-cluster UI so sessions are not distributed across independent servers."
  }
}

run "disabled_runtime" {
  command = plan

  variables {
    runtime_enabled = false
  }

  assert {
    condition     = length(kubernetes_ingress_v1.flux) == 0 && length(kubernetes_manifest.flux_mci) == 0
    error_message = "A disabled Runtime stage must not retain application ingress endpoints."
  }
}
