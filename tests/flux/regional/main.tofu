module "flux_operator" {
  source = "../../../tofu/modules/kubernetes/flux/regional"

  oauth2_authentik_ca_certificate = var.flux_oauth2_authentik_ca_certificate
  oauth2_base_url                 = "https://flux.localhost"
  oauth2_client_id                = var.flux_oauth2_client_id
  oauth2_client_secret            = var.flux_oauth2_client_secret
  oauth2_enabled                  = var.flux_oauth2_enabled
  oauth2_issuer_url               = var.flux_oauth2_issuer_url
  operator_group                  = "factory: Flux Operators"
}

resource "kubernetes_manifest" "flux_backend_tls" {
  manifest = {
    apiVersion = "networking.istio.io/v1"
    kind       = "DestinationRule"
    metadata = {
      name      = "flux-web-backend-tls"
      namespace = "istio-ingress"
    }
    spec = {
      host = "flux-web.flux-system.svc.cluster.local"
      trafficPolicy = {
        tls = {
          credentialName  = "flux-web-backend-ca"
          mode            = "SIMPLE"
          sni             = "flux-web.flux-system.svc.cluster.local"
          subjectAltNames = ["flux-web.flux-system.svc.cluster.local"]
        }
      }
      workloadSelector = {
        matchLabels = {
          "gateway.networking.k8s.io/gateway-name" = "gateway"
        }
      }
    }
  }
}
