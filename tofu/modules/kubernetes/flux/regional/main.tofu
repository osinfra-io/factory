resource "helm_release" "flux_operator" {
  chart            = "flux-operator"
  create_namespace = true
  name             = "flux-operator"
  namespace        = var.namespace
  repository       = "oci://ghcr.io/controlplaneio-fluxcd/charts"
  version          = var.chart_version
}
