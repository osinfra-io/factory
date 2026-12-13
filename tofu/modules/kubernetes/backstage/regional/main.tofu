resource "helm_release" "backstage" {
  chart      = "backstage"
  name       = "backstage"
  namespace  = var.namespace
  repository = "https://backstage.github.io/charts"
  values     = [yamlencode(local.helm_values)]
  version    = var.chart_version
}
