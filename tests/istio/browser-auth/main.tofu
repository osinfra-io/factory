# Browser authentication configuration
# https://github.com/osinfra-io/factory

module "browser_auth" {
  source = "../../../tofu/modules/kubernetes/istio/regional/gateway-auth"

  extension_provider_name = "authentik"
  gateway_name            = "gateway"
  gateway_namespace       = "istio-ingress"
  outpost_namespace       = "authentik"
  outpost_path_prefix     = "/outpost.goauthentik.io/auth/envoy"
  outpost_service_name    = "authentik-server"
  outpost_service_port    = 80

  policies = {
    agentgateway = {
      host            = "agentgateway.localhost"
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
  }
}

# Kubernetes Manifest Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/manifest

resource "kubernetes_manifest" "browser_policies" {
  for_each = module.browser_auth.custom_authorization_policy_manifests

  manifest = local.browser_policy_manifests[each.key]
}

resource "kubernetes_manifest" "inbound_header_strip_filter" {
  manifest = local.inbound_header_strip_filter_manifest
}
