locals {
  backstage_labels = var.teams.factory.workload_project.kubernetes_engine.namespaces.backstage.mesh_enabled ? {
    "istio.io/dataplane-mode" = "ambient"
  } : {}
}
