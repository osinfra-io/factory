locals {
  namespaces = {
    for name, namespace in merge(local.platform_namespaces, var.namespaces) : name => {
      annotations = namespace.annotations
      labels      = merge(var.namespace_labels, namespace.labels)
    } if var.enabled
  }

  platform_namespaces = {
    cert-manager = {
      annotations = null
      labels      = {}
    }
    gatekeeper-system = {
      annotations = null
      labels      = { "admission.gatekeeper.sh/ignore" = "no-self-managing" }
    }
    istio-ingress = {
      annotations = null
      labels      = {}
    }
    istio-system = {
      annotations = null
      labels      = {}
    }
  }
}
