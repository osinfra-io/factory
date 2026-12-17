module "agentgateway_admin" {
  source = "../../../../modules/kubernetes/istio/regional/agentgateway-admin"

  hostnames = {
    agentgateway-admin                     = local.agentgateway_hostname
    "agentgateway-admin-${local.location}" = local.agentgateway_regional_hostname
  }
  namespace = local.agentgateway_namespace
}

module "gateway_auth" {
  source = "../../../../modules/kubernetes/istio/regional/gateway-auth"

  for_each = local.instances

  extension_provider_name = local.authentik_extension_provider_name
  outpost_namespace       = local.authentik_namespace
  policies                = local.gateway_auth_browser_policy_inputs
}

module "istio_manifests" {
  source = "../../../../modules/kubernetes/istio/regional/manifests"

  depends_on = [
    kubernetes_namespace_v1.flux_system,
    kubernetes_service_v1.agentgateway_admin,
  ]

  for_each = local.instances

  failover_from_region = module.core_helpers.region
  failover_to_region   = local.failover_to_region
  routes               = local.routes
}

# Kubernetes Manifest Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/manifest

resource "kubernetes_manifest" "agentgateway_admin_allow" {
  for_each = local.instances

  manifest = module.agentgateway_admin.allow_manifest
}

resource "kubernetes_manifest" "agentgateway_admin_authorization" {
  for_each = local.instances

  manifest = module.agentgateway_admin.deny_manifest
}

resource "kubernetes_manifest" "agentgateway_controller_discovery" {
  for_each = local.instances

  manifest = module.agentgateway_admin.controller_allow_manifest
}

resource "kubernetes_manifest" "gateway_auth_custom_authorization_policy" {
  for_each = local.gateway_auth_custom_authorization_policy_manifests

  manifest = each.value
}

resource "kubernetes_manifest" "gateway_auth_request_authentication" {
  for_each = local.instances

  manifest = local.gateway_auth_request_authentication_manifest
}

resource "kubernetes_manifest" "gateway_authentik_inbound_header_strip_filter" {
  for_each = local.instances

  manifest = module.gateway_auth[each.key].inbound_header_strip_filter_manifest
}

resource "kubernetes_manifest" "gateway_authentik_jwt_bypass_filter" {
  for_each = local.instances

  manifest = local.kubernetes_manifest_gateway_authentik_jwt_bypass_filter_manifest
}

# https://github.com/osinfra-io/pt-arche-kubernetes-istio/issues/147 tracks investigating
# the cost and observability trade-offs before re-enabling Istio metrics.
resource "kubernetes_manifest" "istio_telemetry" {
  depends_on = [
    module.istio_manifests
  ]

  for_each = local.instances

  manifest = {
    apiVersion = "telemetry.istio.io/v1"
    kind       = "Telemetry"

    metadata = {
      name      = "mesh-default"
      namespace = "istio-system"
    }

    spec = {
      metrics = [
        {
          providers = [
            {
              name = "prometheus"
            }
          ]

          overrides = [
            {
              disabled = true

              match = {
                metric = "ALL_METRICS"
                mode   = "CLIENT_AND_SERVER"
              }
            }
          ]
        }
      ]
    }
  }
}

# Kubernetes Namespace Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/namespace_v1

resource "kubernetes_namespace_v1" "flux_system" {
  for_each = local.instances

  # Labels and annotations are applied and owned by the Flux Operator after bootstrap.
  lifecycle {
    ignore_changes = [metadata[0].annotations, metadata[0].labels]
  }

  metadata {
    name = local.flux_namespace
  }
}

# Kubernetes Service Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/service_v1

resource "kubernetes_service_v1" "agentgateway_admin" {
  depends_on = [
    kubernetes_manifest.agentgateway_admin_allow,
    kubernetes_manifest.agentgateway_admin_authorization,
    kubernetes_manifest.gateway_auth_custom_authorization_policy,
  ]

  for_each = local.instances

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
