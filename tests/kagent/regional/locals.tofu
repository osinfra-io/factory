# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  backend_tls_manifest = {
    apiVersion = "networking.istio.io/v1"
    kind       = "DestinationRule"
    metadata = {
      name      = "kagent-backend-tls"
      namespace = "istio-ingress"
    }
    spec = {
      host = "kagent-oauth2-proxy.kagent.svc.cluster.local"
      trafficPolicy = {
        tls = {
          credentialName  = "kagent-backend-ca"
          mode            = "SIMPLE"
          sni             = "kagent-oauth2-proxy.kagent.svc.cluster.local"
          subjectAltNames = ["kagent-oauth2-proxy.kagent.svc.cluster.local"]
        }
      }
      workloadSelector = {
        matchLabels = {
          "gateway.networking.k8s.io/gateway-name" = "gateway"
        }
      }
    }
  }

  connection_string = "postgres://postgres:local-fixture@postgresql.kagent.svc.cluster.local:5432/kagent?sslmode=disable"
}
