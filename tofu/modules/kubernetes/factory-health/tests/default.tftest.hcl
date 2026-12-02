mock_provider "kubernetes" {}

variables {
  image     = "registry.example/factory-health:v1"
  location  = "us-east1-b"
  namespace = "factory-factory-health"
}

run "cloud_workload" {
  command = plan

  module {
    source = "./regional"
  }

  assert {
    condition     = kubernetes_deployment_v1.factory_health.spec[0].template[0].spec[0].container[0].image == "registry.example/factory-health:v1" && kubernetes_deployment_v1.factory_health.spec[0].template[0].spec[0].container[0].readiness_probe[0].http_get[0].path == "/factory-health/health"
    error_message = "The workload must use the configured image and factory-health probe."
  }

  assert {
    condition     = kubernetes_service_v1.factory_health_zonal.metadata[0].name == "factory-health-us-east1-b" && kubernetes_service_v1.factory_health.metadata[0].namespace == "factory-factory-health"
    error_message = "The workload must expose global and location-specific services in its namespace."
  }

  assert {
    condition     = length(kubernetes_manifest.factory_health.manifest.spec.rules[0].from[0].source.principals) == 1 && contains(kubernetes_manifest.factory_health.manifest.spec.rules[0].from[0].source.principals, "cluster.local/ns/istio-ingress/sa/gateway-istio")
    error_message = "Cloud access must remain restricted to the Istio ingress principal."
  }

  assert {
    condition     = length(kubernetes_deployment_v1.factory_health.spec[0].template[0].spec[0].host_aliases) == 0
    error_message = "Cloud workloads must not override the metadata server hostname."
  }
}

run "local_workload" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    image             = "factory-health:local"
    image_pull_policy = "Never"
    location          = "docker-desktop"
    metadata_host_ip  = "10.0.0.5"
    namespace         = "factory-health"
    source_principals = ["cluster.local/ns/agentgateway/sa/agentgateway-proxy"]
  }

  assert {
    condition     = kubernetes_deployment_v1.factory_health.spec[0].template[0].spec[0].host_aliases[0].ip == "10.0.0.5" && kubernetes_deployment_v1.factory_health.spec[0].template[0].spec[0].container[0].image_pull_policy == "Never"
    error_message = "Local execution must use its metadata mock and local image."
  }

  assert {
    condition     = contains(kubernetes_manifest.factory_health.manifest.spec.rules[0].from[0].source.principals, "cluster.local/ns/agentgateway/sa/agentgateway-proxy")
    error_message = "Local access must include the configured agentgateway principal."
  }
}

run "invalid_image_pull_policy" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    image_pull_policy = "sometimes"
  }

  expect_failures = [var.image_pull_policy]
}
