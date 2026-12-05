# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  agentgateway_hostname = "agentgateway.localhost"

  agentgateway_namespace = "agentgateway"

  agentgateway_data_allow_manifest = merge(local.kubernetes_manifest_agentgateway_data_authorization_manifest, {
    metadata = {
      name      = "agentgateway-data-ingress"
      namespace = local.agentgateway_namespace
    }
    spec = merge(local.kubernetes_manifest_agentgateway_data_authorization_manifest.spec, {
      action = "ALLOW"
      rules = [{
        from = [{
          source = {
            principals = [local.istio_ingress_principal]
          }
        }]
        to = [{
          operation = {
            ports = ["80"]
          }
        }]
      }]
    })
  })

  browser_policy_manifests = {
    for key, manifest in module.gateway_auth.custom_authorization_policy_manifests :
    key => merge(manifest, {
      metadata = merge(manifest.metadata, {
        labels = merge(try(manifest.metadata.labels, {}), local.owner_labels)
      })
    })
  }

  factory_health_policy = var.teams.factory.workload_project.kubernetes_engine.namespaces.factory-health.route_auth_policies.factory-health

  factory_health_route = var.teams.factory.workload_project.kubernetes_engine.namespaces.factory-health.routes.factory-health

  flux_callback_routes = {
    for key, route in module.gateway_auth.callback_routes : key => route
    if route.host == "flux.localhost"
  }

  flux_namespace = "flux-system"

  flux_routes = {
    flux = {
      backend_namespace = local.flux_namespace
      backend_port      = 9080
      backend_service   = "flux-operator"
      host              = "flux.localhost"
      path              = "/"
    }
  }

  istio_ingress_principal = "cluster.local/ns/istio-ingress/sa/gateway-istio"

  inbound_header_strip_filter_manifest = merge(module.gateway_auth.inbound_header_strip_filter_manifest, {
    metadata = merge(module.gateway_auth.inbound_header_strip_filter_manifest.metadata, {
      labels = merge(
        try(module.gateway_auth.inbound_header_strip_filter_manifest.metadata.labels, {}),
        local.owner_labels
      )
    })
  })

  kubernetes_manifest_agentgateway_data_authorization_manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"
    metadata = {
      name      = "agentgateway-data"
      namespace = local.agentgateway_namespace
    }
    spec = {
      action = "DENY"
      rules = [
        {
          from = [
            {
              source = {
                notPrincipals = [local.istio_ingress_principal]
              }
            }
          ]
          to = [
            {
              operation = {
                ports = ["80"]
              }
            }
          ]
        }
      ]
      selector = {
        matchLabels = {
          "gateway.networking.k8s.io/gateway-name" = "agentgateway-proxy"
        }
      }
    }
  }

  routes = merge(
    module.agentgateway_admin.routes,
    {
      factory-health = {
        backend_namespace = "factory-health"
        backend_port      = local.factory_health_route.port
        backend_service   = local.factory_health_route.service
        host              = "dev.localhost"
        path              = local.factory_health_route.path
      }
    },
    local.flux_callback_routes,
    local.flux_routes,
  )

  owner_labels = {
    "local-gateway-stack-owner" = "osinfra-local-gateway-stack"
  }
}
