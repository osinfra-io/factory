# Mocked Istio runtime GKE profile
# https://opentofu.org/docs/cli/commands/test/

mock_provider "helm" {}

run "cloud_wrapper_helm_parity" {
  command = apply

  module {
    source = "./regional/runtime"
  }

  variables {
    ca_address                      = "cert-manager-istio-csr.cert-manager.svc:443"
    chart_repository                = "https://istio-release.storage.googleapis.com/charts"
    cluster_name                    = "mock-region-a-mock-environment-nonprod"
    cni_cpu_limits                  = null
    cni_cpu_requests                = "100m"
    cni_memory_limits               = null
    cni_memory_requests             = "100Mi"
    cni_platform                    = "gke"
    enable_ca_server                = false
    enable_multi_network            = true
    image_hub                       = "mock-docker.pkg.dev/mock-project/mock-virtual/istio"
    istio_version                   = "1.31.0-rc.0"
    mesh_config_extension_providers = []
    mesh_config_service_settings    = []
    network                         = "mock-region-a-mock-environment-nonprod"
    pilot_autoscale_max             = 5
    pilot_autoscale_min             = 1
    pilot_cpu_limits                = "25m"
    pilot_cpu_requests              = "10m"
    pilot_memory_limits             = "64Mi"
    pilot_memory_requests           = "32Mi"
    pilot_replica_count             = 1
    proxy_cpu_limits                = "25m"
    proxy_cpu_requests              = "10m"
    proxy_memory_limits             = "64Mi"
    proxy_memory_requests           = "32Mi"
    ztunnel_cpu_limits              = "500m"
    ztunnel_cpu_requests            = "250m"
    ztunnel_memory_limits           = "512Mi"
    ztunnel_memory_requests         = "256Mi"
  }

  assert {
    condition     = helm_release.base.create_namespace
    error_message = "The Istio base release must create istio-system for a fresh cluster."
  }

  assert {
    condition = (
      local.cni_helm_values.platform == "gke" &&
      !contains(keys(local.cni_helm_values), "podAnnotations") &&
      !contains(keys(local.cni_helm_values), "podLabels")
    )
    error_message = "The shared runtime must preserve the regional wrapper's GKE CNI profile without vendor-specific instrumentation."
  }

  assert {
    condition     = yamldecode(helm_release.istiod.values[1]).global.caAddress == "cert-manager-istio-csr.cert-manager.svc:443" && yamldecode(helm_release.istiod.values[1]).env.AMBIENT_ENABLE_MULTI_NETWORK_INGRESS == "true"
    error_message = "The shared runtime must retain the cloud wrapper's CA and ambient multi-network configuration."
  }

  assert {
    condition     = yamldecode(helm_release.ztunnel.values[0]).global.caAddress == "cert-manager-istio-csr.cert-manager.svc:443" && yamldecode(helm_release.ztunnel.values[0]).global.hub == "mock-docker.pkg.dev/mock-project/mock-virtual/istio"
    error_message = "The shared runtime must retain the cloud wrapper's ztunnel CA and image hub."
  }

  assert {
    condition = (
      !contains(keys(yamldecode(helm_release.istiod.values[1])), "deploymentLabels") &&
      !contains(keys(yamldecode(helm_release.istiod.values[1])), "podLabels") &&
      !contains(keys(yamldecode(helm_release.istiod.values[1])), "podAnnotations") &&
      !contains(keys(yamldecode(helm_release.istiod.values[1]).global.proxy), "tracer") &&
      !contains(keys(yamldecode(helm_release.ztunnel.values[0])), "podAnnotations") &&
      !contains(keys(yamldecode(helm_release.ztunnel.values[0])), "podLabels")
    )
    error_message = "Istio workloads must not configure external telemetry collectors."
  }
}
