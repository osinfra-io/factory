locals {
  agentgateway_admin_allow_manifest = merge(local.agentgateway_admin_deny_manifest, {
    metadata = {
      name      = "agentgateway-admin-ingress"
      namespace = local.agentgateway_namespace
    }
    spec = merge(local.agentgateway_admin_deny_manifest.spec, {
      action = "ALLOW"
      rules = [{
        from = [{
          source = {
            principals = ["cluster.local/ns/istio-ingress/sa/gateway-istio"]
          }
        }]
        to = [{
          operation = {
            ports = ["15000"]
          }
        }]
      }]
    })
  })

  agentgateway_admin_deny_manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"
    metadata = {
      name      = "agentgateway-admin"
      namespace = local.agentgateway_namespace
    }
    spec = {
      action = "DENY"
      rules = [{
        from = [{
          source = {
            notPrincipals = ["cluster.local/ns/istio-ingress/sa/gateway-istio"]
          }
        }]
        to = [{
          operation = {
            ports = ["15000"]
          }
        }]
      }]
      selector = {
        matchLabels = {
          "gateway.networking.k8s.io/gateway-name" = "agentgateway-proxy"
        }
      }
    }
  }

  agentgateway_controller_allow_manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"
    metadata = {
      name      = "agentgateway-controller-discovery"
      namespace = local.agentgateway_namespace
    }
    spec = {
      action = "ALLOW"
      rules = [{
        from = [{
          source = {
            principals = ["cluster.local/ns/${local.agentgateway_namespace}/sa/agentgateway-proxy"]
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

  agentgateway_hostname = local.global.agentgateway_hostname

  agentgateway_namespace = "agentgateway"

  agentgateway_policy_inputs = {
    "${local.cluster_name}-agentgateway-admin" = {
      host            = local.agentgateway_hostname
      mode            = "browser"
      path            = "/"
      required_groups = ["${local.cluster.team}: agentgateway Admins"]
    }
    "${local.cluster_name}-agentgateway-admin-${local.location}" = {
      host            = local.agentgateway_regional_hostname
      mode            = "browser"
      path            = "/"
      required_groups = ["${local.cluster.team}: agentgateway Admins"]
    }
  }

  agentgateway_regional_hostname = "${local.location}.${local.agentgateway_hostname}"

  agentgateway_routes = {
    agentgateway-admin = {
      backend_namespace = local.agentgateway_namespace
      backend_port      = 15000
      backend_service   = "agentgateway-proxy-admin"
      host              = local.agentgateway_hostname
      path              = "/"
    }
    "agentgateway-admin-${local.location}" = {
      backend_namespace = local.agentgateway_namespace
      backend_port      = 15000
      backend_service   = "agentgateway-proxy-admin"
      host              = local.agentgateway_regional_hostname
      path              = "/"
    }
  }

  authentik_extension_provider_name = "authentik"

  authentik_hostname = local.global.authentik_hostname

  # The issuer and JWKS URI are derived rather than read from the authentik-config state, which
  # runs after this stage.
  authentik_issuer_url = "https://${local.authentik_hostname}/application/o/gateway/"

  authentik_jwks_uri = "${local.authentik_issuer_url}jwks/"

  authentik_namespace = "authentik"

  authentik_regional_hostname = "${local.location}.${local.authentik_hostname}"

  # HTTPRoutes expose the authentik UI and OIDC endpoints on the shared gateway through both the
  # shared hostname and this zone's direct hostname.
  authentik_routes = {
    "authentik-${local.team_subdomain}" = {
      backend_namespace = local.authentik_namespace
      backend_port      = 80
      backend_service   = "authentik-server"
      host              = local.authentik_hostname
      path              = "/"
    }
    "authentik-${local.team_subdomain}-${local.location}" = {
      backend_namespace = local.authentik_namespace
      backend_port      = 80
      backend_service   = "authentik-server"
      host              = local.authentik_regional_hostname
      path              = "/"
    }
  }

  authentik_vhost_names = [
    "${local.authentik_hostname}:443",
    "${local.authentik_regional_hostname}:443",
  ]

  cluster_name = "${local.cluster.team}-${local.location}"

  factory_health_namespace = "${local.cluster.team}-factory-health"

  factory_health_policy = var.teams[local.cluster.team].workload_project.kubernetes_engine.namespaces.factory-health.route_auth_policies.factory-health

  factory_health_public_paths = local.factory_health_policy.public_paths

  factory_health_regional_hostname = "${local.location}.${local.global.team_hostname}"

  factory_health_route = var.teams[local.cluster.team].workload_project.kubernetes_engine.namespaces.factory-health.routes.factory-health

  factory_health_routes = {
    "factory-health-${local.team_subdomain}" = {
      backend_namespace = local.factory_health_namespace
      backend_port      = local.factory_health_route.port
      backend_service   = local.factory_health_route.service
      host              = local.global.team_hostname
      path              = local.factory_health_route.path
    }
    "factory-health-${local.team_subdomain}-${local.location}" = {
      backend_namespace = local.factory_health_namespace
      backend_port      = local.factory_health_route.port
      backend_service   = "${local.factory_health_route.service}-${local.location}"
      host              = local.factory_health_regional_hostname
      path              = local.factory_health_route.path
    }
  }

  # The paired region for multi-region failover.
  failover_to_region = module.core_helpers.region == "us-east1" ? "us-east4" : "us-east1"

  gateway_auth_browser_policy_inputs = merge({
    for item in local.gateway_auth_route_policy_items :
    "${local.cluster_name}-${item.key}" => item
  }, local.agentgateway_policy_inputs)

  gateway_auth_custom_authorization_policy_manifests = merge(concat(
    [{}],
    [for renderer in values(module.gateway_auth) : renderer.custom_authorization_policy_manifests],
  )...)

  gateway_auth_gateway_selector = {
    "gateway.networking.k8s.io/gateway-name" = "gateway"
  }

  gateway_auth_request_authentication_manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "RequestAuthentication"
    metadata = {
      name      = "gateway-authentik-jwt"
      namespace = "istio-ingress"
    }
    spec = {
      jwtRules = [
        {
          issuer  = local.authentik_issuer_url
          jwksUri = local.authentik_jwks_uri
        }
      ]
      targetRefs = [
        {
          group = "gateway.networking.k8s.io"
          kind  = "Gateway"
          name  = "gateway"
        }
      ]
    }
  }

  # Browser routes are authorized by the authentik outpost through the CUSTOM ext_authz policy.
  gateway_auth_route_policy_items = [
    {
      audiences       = []
      host            = local.global.team_hostname
      key             = "${local.cluster.team}-factory-health-factory-health-${local.team_subdomain}-global"
      mode            = local.factory_health_policy.mode
      path            = local.factory_health_route.path
      public_paths    = local.factory_health_public_paths
      required_groups = local.factory_health_policy.required_groups
      required_roles  = []
    },
    {
      audiences       = []
      host            = local.factory_health_regional_hostname
      key             = "${local.cluster.team}-factory-health-factory-health-${local.team_subdomain}-zonal"
      mode            = local.factory_health_policy.mode
      path            = local.factory_health_route.path
      public_paths    = local.factory_health_public_paths
      required_groups = local.factory_health_policy.required_groups
      required_roles  = []
    },
  ]

  global = data.terraform_remote_state.global.outputs

  kubernetes_manifest_gateway_authentik_jwt_bypass_filter_manifest = {
    apiVersion = "networking.istio.io/v1alpha3"
    kind       = "EnvoyFilter"
    metadata = {
      annotations = {
        # IST0133: EnvoyFilters are inherently low-level; this warning is expected.
        "galley.istio.io/analyze-suppress" = "IST0133"
      }
      name      = "gateway-authentik-jwt-bypass"
      namespace = "istio-ingress"
    }
    spec = {
      # The gateway-wide RequestAuthentication (gateway-authentik-jwt) rejects any request carrying
      # an Authorization: Bearer token that is not a valid JWT for the configured issuer. authentik
      # authenticates its own API and OIDC token clients with opaque Bearer tokens, so the jwt_authn
      # filter is disabled for the authentik virtual hosts only; every other host still enforces JWT.
      configPatches = [
        for vhost_name in local.authentik_vhost_names : {
          applyTo = "VIRTUAL_HOST"
          match = {
            context = "GATEWAY"
            routeConfiguration = {
              vhost = {
                name = vhost_name
              }
            }
          }
          patch = {
            operation = "MERGE"
            value = {
              typed_per_filter_config = {
                "envoy.filters.http.jwt_authn" = {
                  "@type"  = "type.googleapis.com/envoy.extensions.filters.http.jwt_authn.v3.PerRouteConfig"
                  disabled = true
                }
              }
            }
          }
        }
      ]

      workloadSelector = {
        labels = local.gateway_auth_gateway_selector
      }
    }
  }

  routes = merge(
    local.agentgateway_routes,
    local.authentik_routes,
    local.factory_health_routes,
    try(module.gateway_auth["this"].callback_routes, {}),
  )

  stage = "istio-manifests"

  team_subdomain = split(".", local.global.team_hostname)[0]

  terraform_remote_state_global_workspace = "runtime-istio-${coalesce(module.core_helpers.environment, "unsupported")}"
}
