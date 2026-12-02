locals {
  kubernetes_service_v1_factory_health_zonal_metadata_name = "factory-health-${var.location}"

  labels = {
    app = "factory-health"
  }

  metadata_host_aliases = var.metadata_host_ip == null ? [] : [var.metadata_host_ip]

  service_labels = merge(var.resource_labels, {
    "istio.io/global" = "true"
  })
}
