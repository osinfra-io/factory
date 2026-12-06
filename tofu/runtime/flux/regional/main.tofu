module "flux_operator" {
  source = "../../../modules/kubernetes/flux/regional"

  for_each = local.instances

  namespace            = local.namespace
  oauth2_base_url      = local.flux_base_url
  oauth2_client_id     = local.authentik_config.flux_client_id
  oauth2_client_secret = local.authentik_config.flux_client_secret
  oauth2_enabled       = true
  oauth2_issuer_url    = local.authentik_config.flux_issuer_url
  operator_group       = local.flux_operator_group
}

resource "google_compute_global_address" "flux" {
  for_each = local.instances

  labels  = local.labels
  name    = local.zonal_ingress_name
  project = local.project
}

resource "google_compute_managed_ssl_certificate" "flux" {
  for_each = local.instances

  name    = local.zonal_certificate_name
  project = local.project

  managed {
    domains = [local.flux_hostname]
  }
}

resource "google_dns_record_set" "flux_shared" {
  for_each = local.config_instances

  managed_zone = local.global.flux_public_dns_zone_name
  name         = local.global_dns_name
  project      = local.global.shared_vpc_host_project_id
  rrdatas      = [local.global.flux_mci_global_address]
  ttl          = 300
  type         = "A"
}

resource "google_dns_record_set" "flux_zonal" {
  for_each = local.instances

  managed_zone = local.global.flux_public_dns_zone_name
  name         = local.zonal_dns_name
  project      = local.global.shared_vpc_host_project_id
  rrdatas      = [google_compute_global_address.flux[each.key].address]
  ttl          = 300
  type         = "A"
}

resource "kubernetes_ingress_v1" "flux" {
  for_each = local.instances

  metadata {
    annotations = {
      "ingress.gcp.kubernetes.io/pre-shared-cert"   = google_compute_managed_ssl_certificate.flux[each.key].name
      "kubernetes.io/ingress.allow-http"            = "false"
      "kubernetes.io/ingress.class"                 = "gce"
      "kubernetes.io/ingress.global-static-ip-name" = google_compute_global_address.flux[each.key].name
      "networking.gke.io/v1beta1.FrontendConfig"    = kubernetes_manifest.flux_frontendconfig[each.key].manifest.metadata.name
    }
    name      = "flux-web"
    namespace = local.namespace
  }

  spec {
    rule {
      host = local.flux_hostname
      http {
        path {
          backend {
            service {
              name = kubernetes_service_v1.flux_https[each.key].metadata[0].name
              port {
                number = 8443
              }
            }
          }
          path      = "/"
          path_type = "Prefix"
        }
      }
    }
  }
  wait_for_load_balancer = true
}

resource "kubernetes_manifest" "flux_backendconfig" {
  for_each = local.instances

  manifest = {
    apiVersion = "cloud.google.com/v1"
    kind       = "BackendConfig"
    metadata   = { name = "flux-web-backend", namespace = local.namespace }
    spec = {
      healthCheck = {
        checkIntervalSec   = 5
        healthyThreshold   = 1
        port               = 8443
        requestPath        = "/healthz"
        timeoutSec         = 3
        type               = "HTTPS"
        unhealthyThreshold = 2
      }
      securityPolicy = { name = local.global.shared_ingress_policy_name }
    }
  }
}

resource "kubernetes_manifest" "flux_frontendconfig" {
  for_each = local.instances

  manifest = {
    apiVersion = "networking.gke.io/v1beta1"
    kind       = "FrontendConfig"
    metadata   = { name = "flux-web-frontend", namespace = local.namespace }
    spec = {
      redirectToHttps = { enabled = true }
      sslPolicy       = local.global.shared_ingress_policy_name
    }
  }
}

resource "kubernetes_manifest" "flux_mci" {
  depends_on = [kubernetes_manifest.flux_mcs]

  for_each = local.config_instances

  manifest = {
    apiVersion = "networking.gke.io/v1"
    kind       = "MultiClusterIngress"
    metadata = {
      annotations = {
        "networking.gke.io/frontend-config"  = kubernetes_manifest.flux_frontendconfig[each.key].manifest.metadata.name
        "networking.gke.io/pre-shared-certs" = local.global.flux_mci_ssl_certificate_name
        "networking.gke.io/static-ip"        = local.global.flux_mci_global_address
      }
      name      = "flux-web-mci"
      namespace = local.namespace
    }
    spec = {
      template = {
        spec = {
          rules = [{
            host = local.global.flux_hostname
            http = {
              paths = [{
                backend = { serviceName = "flux-web-mcs", servicePort = 8443 }
                path    = "/"
              }]
            }
          }]
        }
      }
    }
  }
}

resource "kubernetes_manifest" "flux_mcs" {
  for_each = local.config_instances

  manifest = {
    apiVersion = "networking.gke.io/v1"
    kind       = "MultiClusterService"
    metadata = {
      annotations = {
        "cloud.google.com/backend-config" = jsonencode({ default = "flux-web-backend" })
        "cloud.google.com/neg"            = jsonencode({ ingress = true })
        "networking.gke.io/app-protocols" = jsonencode({ https = "HTTPS" })
      }
      name      = "flux-web-mcs"
      namespace = local.namespace
    }
    spec = {
      clusters = local.mcs_clusters
      template = {
        spec = {
          ports    = [{ name = "https", port = 8443, protocol = "TCP", targetPort = 8443 }]
          selector = local.flux_web_selector
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "flux_https" {
  depends_on = [kubernetes_manifest.flux_backendconfig]

  for_each = local.instances

  metadata {
    annotations = local.service_annotations
    name        = "flux-web-ingress"
    namespace   = local.namespace
  }
  spec {
    port {
      name        = "https"
      port        = 8443
      target_port = 8443
    }
    selector = local.flux_web_selector
    type     = "NodePort"
  }
}
