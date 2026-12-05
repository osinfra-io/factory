resource "kubernetes_namespace_v1" "this" {
  for_each = local.namespaces

  # topology.istio.io/network on istio-system is owned by the Istio workspace.
  lifecycle {
    ignore_changes = [metadata[0].labels["topology.istio.io/network"]]
  }

  metadata {
    annotations = each.value.annotations
    labels      = each.value.labels
    name        = each.key
  }
}
