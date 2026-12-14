# Helm Release
# https://search.opentofu.org/provider/hashicorp/helm/latest/docs/resources/release

# Signs the certificates that Agent Substrate and kagent components present to each other. The
# calling stage (tofu/runtime/podcertificate-controller/regional) is responsible for creating
# var.namespace and the CA pool Secrets this chart reads; no Helm chart creates those pools.
# https://kagent.dev/docs/kagent/latest/setup/helm/#set-up-certificates-and-identity

resource "helm_release" "substrate_podcert" {
  chart     = local.podcert_chart
  name      = "substrate-podcert"
  namespace = var.namespace
  version   = var.chart_version
}
