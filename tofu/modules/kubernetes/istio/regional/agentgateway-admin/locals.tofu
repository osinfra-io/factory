locals {
  allow_manifest = merge(local.deny_manifest, {
    metadata = {
      name      = "agentgateway-admin-ingress"
      namespace = var.namespace
    }
    spec = merge(local.deny_manifest.spec, {
      action = "ALLOW"
      rules = [{
        from = [{
          source = {
            principals = [var.ingress_principal]
          }
        }]
        to = [{
          operation = {
            ports = [tostring(local.service_port)]
          }
        }]
      }]
    })
  })

  controller_allow_manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"
    metadata = {
      name      = "agentgateway-controller-discovery"
      namespace = var.namespace
    }
    spec = {
      action = "ALLOW"
      rules = [{
        from = [{
          source = {
            principals = ["cluster.local/ns/${var.namespace}/sa/agentgateway-proxy"]
          }
        }]
        to = [{
          operation = {
            ports = ["9978"]
          }
        }]
      }]
      selector = {
        matchLabels = {
          "app.kubernetes.io/name" = "agentgateway"
        }
      }
    }
  }

  deny_manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"
    metadata = {
      name      = "agentgateway-admin"
      namespace = var.namespace
    }
    spec = {
      action = "DENY"
      rules = [{
        from = [{
          source = {
            notPrincipals = [var.ingress_principal]
          }
        }]
        to = [{
          operation = {
            ports = [tostring(local.service_port)]
          }
        }]
      }]
      selector = {
        matchLabels = local.service_selector
      }
    }
  }

  routes = {
    for name, host in var.hostnames : name => {
      backend_namespace = var.namespace
      backend_port      = local.service_port
      backend_service   = local.service_name
      host              = host
      path              = "/"
    }
  }

  service_name = "agentgateway-proxy-admin"

  service_port = 15000

  service_selector = {
    "gateway.networking.k8s.io/gateway-name" = "agentgateway-proxy"
  }
}
