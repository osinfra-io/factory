# Mocked local Istio runtime profile
# https://opentofu.org/docs/cli/commands/test/

mock_provider "helm" {}

run "local_runtime_profile" {
  command = apply

  module {
    source = "../../../tofu/modules/kubernetes/istio/regional/runtime"
  }

  variables {
    ca_address                      = "cert-manager-istio-csr.cert-manager.svc:443"
    chart_repository                = "https://istio-release.storage.googleapis.com/charts"
    cluster_name                    = "docker-desktop"
    cni_cpu_limits                  = null
    cni_cpu_requests                = "100m"
    cni_memory_limits               = null
    cni_memory_requests             = "100Mi"
    cni_platform                    = ""
    enable_ca_server                = false
    enable_multi_network            = false
    image_hub                       = "docker.io/istio"
    istio_version                   = "1.31.0-rc.0"
    mesh_config_extension_providers = []
    mesh_config_service_settings    = []
    network                         = "docker-desktop"
    pilot_autoscale_max             = 5
    pilot_autoscale_min             = 1
    pilot_cpu_limits                = "500m"
    pilot_cpu_requests              = "100m"
    pilot_memory_limits             = "512Mi"
    pilot_memory_requests           = "128Mi"
    pilot_replica_count             = 1
    proxy_cpu_limits                = "500m"
    proxy_cpu_requests              = "100m"
    proxy_memory_limits             = "256Mi"
    proxy_memory_requests           = "64Mi"
    ztunnel_cpu_limits              = "500m"
    ztunnel_cpu_requests            = "250m"
    ztunnel_memory_limits           = "512Mi"
    ztunnel_memory_requests         = "256Mi"
  }

  assert {
    condition     = helm_release.base.create_namespace && helm_release.base.version == "1.31.0-rc.0" && helm_release.ztunnel.version == "1.31.0-rc.0"
    error_message = "A fresh local install must bootstrap its namespace and use the published pinned charts."
  }

  assert {
    condition     = helm_release.cni.values[0] == yamlencode({ global = { hub = "docker.io/istio" }, profile = "ambient", resources = { requests = { cpu = "100m", memory = "100Mi" } } })
    error_message = "The local CNI profile must omit the GKE platform selector and use public images."
  }

  assert {
    condition     = yamldecode(helm_release.istiod.values[1]).env.ENABLE_CA_SERVER == "false" && yamldecode(helm_release.istiod.values[1]).global.caAddress == "cert-manager-istio-csr.cert-manager.svc:443" && yamldecode(helm_release.ztunnel.values[0]).global.caAddress == "cert-manager-istio-csr.cert-manager.svc:443"
    error_message = "The local runtime must use cert-manager istio-csr for workload certificates."
  }

  assert {
    condition     = yamldecode(helm_release.istiod.values[1]).resources.limits.cpu == "500m" && yamldecode(helm_release.istiod.values[1]).resources.limits.memory == "512Mi" && yamldecode(helm_release.istiod.values[1]).global.proxy.resources.limits.memory == "256Mi"
    error_message = "Local control-plane and proxy limits must be sized for Docker Desktop."
  }
}
