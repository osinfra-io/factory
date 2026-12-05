# Browser authentication configuration
# https://github.com/osinfra-io/factory

module "agentgateway_admin" {
  source = "../../../../tofu/modules/kubernetes/istio/regional/agentgateway-admin"

  hostnames = {
    agentgateway-admin = local.agentgateway_hostname
  }
  ingress_principal = local.istio_ingress_principal
  namespace         = local.agentgateway_namespace
}

module "gateway_auth" {
  source = "../../../../tofu/modules/kubernetes/istio/regional/gateway-auth"

  extension_provider_name = "authentik"
  gateway_name            = "gateway"
  gateway_namespace       = "istio-ingress"
  outpost_namespace       = "authentik"
  outpost_path_prefix     = "/outpost.goauthentik.io/auth/envoy"
  outpost_service_name    = "authentik-server"
  outpost_service_port    = 80

  policies = {
    agentgateway = {
      host            = local.agentgateway_hostname
      path            = "/"
      public_paths    = ["/agentgateway-test/health", "/agentgateway-test/metadata/*"]
      required_groups = ["factory: agentgateway Admins"]
    }

    diagnostic = {
      host            = "dev.localhost"
      path            = local.factory_health_route.path
      public_paths    = local.factory_health_policy.public_paths
      required_groups = local.factory_health_policy.required_groups
    }

    # Floor authorization is enforced in floor-api, not here: the authentik binding is
    # groups = ["all"] because the gateway-auth policy expression requires a Google-linked
    # identity for groups containing ": ".
    floor = {
      host = "floor.localhost"
      path = "/"
    }

    kagent = {
      host            = "kagent.localhost"
      path            = "/"
      required_groups = ["factory: kagent Admins"]
    }
    flux = {
      host            = "flux.localhost"
      path            = "/"
      required_groups = ["factory: Flux Readers", "factory: Flux Admins"]
    }
  }
}

# Routes needing rewrites or redirects stay in tests/istio/routes.yaml, applied by apply-routes.sh.
module "istio_manifests" {
  source = "../../../../tofu/modules/kubernetes/istio/regional/manifests"

  depends_on = [
    kubernetes_namespace_v1.flux_system,
  ]

  failover_from_region = "docker-desktop"
  failover_to_region   = "docker-desktop-failover"
  routes               = local.routes
}

# Kubernetes Manifest Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/manifest

resource "kubernetes_manifest" "agentgateway_admin_allow" {
  manifest = module.agentgateway_admin.allow_manifest
}

resource "kubernetes_manifest" "agentgateway_admin_authorization" {
  manifest = module.agentgateway_admin.deny_manifest
}

resource "kubernetes_manifest" "agentgateway_controller_discovery" {
  manifest = module.agentgateway_admin.controller_allow_manifest
}

# Backend route rewriting keeps the existing diagnostic application shared by both gateways.
resource "kubernetes_manifest" "agentgateway_backend" {
  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      name      = "agentgateway-backend"
      namespace = local.agentgateway_namespace
    }
    spec = {
      hostnames = [local.agentgateway_hostname]
      parentRefs = [
        {
          name = "agentgateway-proxy"
        }
      ]
      rules = [
        {
          backendRefs = [
            {
              kind      = "Service"
              name      = "factory-health"
              namespace = "factory-health"
              port      = 8080
            }
          ]
          filters = [
            {
              type = "URLRewrite"
              urlRewrite = {
                path = {
                  replacePrefixMatch = "/factory-health"
                  type               = "ReplacePrefixMatch"
                }
              }
            }
          ]
          matches = [
            {
              path = {
                type  = "PathPrefix"
                value = "/agentgateway-test"
              }
            }
          ]
        }
      ]
    }
  }
}

# Only the Istio ingress Gateway may reach the data port, so an in-cluster workload cannot
# call through agentgateway with forged authentik identity headers. The hosts the data port
# serves cannot be told apart here: agentgateway-proxy has no waypoint, so ztunnel enforces
# this policy at layer 4 and ignores any host match. The ingress Gateway is its only client.
resource "kubernetes_manifest" "agentgateway_data_allow" {
  manifest = local.agentgateway_data_allow_manifest
}

resource "kubernetes_manifest" "agentgateway_data_authorization" {
  manifest = local.kubernetes_manifest_agentgateway_data_authorization_manifest
}

resource "kubernetes_manifest" "agentgateway_ingress" {
  depends_on = [
    kubernetes_manifest.agentgateway_data_allow,
    kubernetes_manifest.agentgateway_data_authorization,
  ]

  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      name      = "agentgateway-ingress"
      namespace = local.agentgateway_namespace
    }
    spec = {
      hostnames = [local.agentgateway_hostname]
      parentRefs = [
        {
          name      = "gateway"
          namespace = "istio-ingress"
        }
      ]
      rules = [
        {
          backendRefs = [
            {
              name = "agentgateway-proxy"
              port = 80
            }
          ]
          matches = [
            {
              path = {
                type  = "PathPrefix"
                value = "/agentgateway-test"
              }
            }
          ]
        }
      ]
    }
  }
}

resource "kubernetes_manifest" "agentgateway_reference_grant" {
  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1beta1"
    kind       = "ReferenceGrant"
    metadata = {
      name      = "agentgateway"
      namespace = "factory-health"
    }
    spec = {
      from = [
        {
          group     = "gateway.networking.k8s.io"
          kind      = "HTTPRoute"
          namespace = local.agentgateway_namespace
        }
      ]
      to = [
        {
          group = ""
          kind  = "Service"
          name  = "factory-health"
        }
      ]
    }
  }
}

resource "kubernetes_manifest" "authentik_outpost" {
  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      name      = "authentik-outpost-agentgateway"
      namespace = "authentik"
    }
    spec = {
      hostnames = [local.agentgateway_hostname]
      parentRefs = [
        {
          name      = "gateway"
          namespace = "istio-ingress"
        }
      ]
      rules = [
        {
          backendRefs = [
            {
              name = "authentik-server"
              port = 80
            }
          ]
          matches = [
            {
              path = {
                type  = "PathPrefix"
                value = "/outpost.goauthentik.io"
              }
            }
          ]
        }
      ]
    }
  }
}

resource "kubernetes_manifest" "browser_policies" {
  for_each = module.gateway_auth.custom_authorization_policy_manifests

  manifest = local.browser_policy_manifests[each.key]
}

resource "kubernetes_manifest" "inbound_header_strip_filter" {
  manifest = local.inbound_header_strip_filter_manifest
}

# Kubernetes Namespace Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/namespace_v1

resource "kubernetes_namespace_v1" "flux_system" {
  metadata {
    labels = local.owner_labels
    name   = local.flux_namespace
  }
}

# Kubernetes Service Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/service_v1

resource "kubernetes_service_v1" "agentgateway_admin" {
  depends_on = [
    kubernetes_manifest.agentgateway_admin_allow,
    kubernetes_manifest.agentgateway_admin_authorization,
  ]

  metadata {
    name      = module.agentgateway_admin.service_name
    namespace = local.agentgateway_namespace
  }

  spec {
    port {
      name        = "http-admin"
      port        = module.agentgateway_admin.service_port
      target_port = module.agentgateway_admin.service_port
    }

    selector = module.agentgateway_admin.service_selector
    type     = "ClusterIP"
  }
}
