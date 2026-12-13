module "backstage" {
  source = "../../../modules/kubernetes/backstage/regional"

  depends_on = [kubernetes_manifest.backstage_backendconfig]
  for_each   = local.instances

  cloud_sql_connection_name   = local.global.cloud_sql_connection_name
  existing_secret             = kubernetes_secret_v1.backstage[each.key].metadata[0].name
  image_digest                = var.image_digest
  image_registry              = local.image_registry
  image_repository            = local.image_repository
  namespace                   = "backstage"
  pod_annotations             = local.pod_annotations
  service_account_annotations = local.service_account_annotations
  service_annotations         = local.service_annotations
}

resource "kubernetes_ingress_v1" "backstage" {
  depends_on = [module.backstage]
  for_each   = local.instances

  metadata {
    annotations = {
      "kubernetes.io/ingress.allow-http"            = "false"
      "kubernetes.io/ingress.class"                 = "gce"
      "kubernetes.io/ingress.global-static-ip-name" = local.global.ingress_address_name
      "networking.gke.io/managed-certificates"      = kubernetes_manifest.backstage_certificate[each.key].manifest.metadata.name
      "networking.gke.io/v1beta1.FrontendConfig"    = kubernetes_manifest.backstage_frontendconfig[each.key].manifest.metadata.name
    }
    name      = "backstage"
    namespace = "backstage"
  }

  spec {
    rule {
      host = local.backstage_hostname
      http {
        path {
          backend {
            service {
              name = "backstage"
              port {
                number = 7007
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

resource "kubernetes_manifest" "backstage_backendconfig" {
  for_each = local.instances

  manifest = {
    apiVersion = "cloud.google.com/v1"
    kind       = "BackendConfig"
    metadata = {
      name      = "backstage-backend"
      namespace = "backstage"
    }
    spec = {
      healthCheck = {
        port        = 7007
        requestPath = "/.backstage/health/v1/readiness"
        type        = "HTTP"
      }
      securityPolicy = {
        name = local.istio_global.shared_ingress_policy_name
      }
    }
  }
}

resource "kubernetes_manifest" "backstage_certificate" {
  for_each = local.instances

  manifest = {
    apiVersion = "networking.gke.io/v1"
    kind       = "ManagedCertificate"
    metadata = {
      name      = "backstage-tls"
      namespace = "backstage"
    }
    spec = {
      domains = [local.backstage_hostname]
    }
  }
}

resource "kubernetes_manifest" "backstage_frontendconfig" {
  for_each = local.instances

  manifest = {
    apiVersion = "networking.gke.io/v1beta1"
    kind       = "FrontendConfig"
    metadata = {
      name      = "backstage-frontend"
      namespace = "backstage"
    }
    spec = {
      sslPolicy = local.istio_global.shared_ingress_policy_name
    }
  }
}

resource "kubernetes_secret_v1" "backstage" {
  for_each = local.instances

  lifecycle {
    precondition {
      condition     = local.backstage_github_app != null && local.backstage_github_app_id != "" && local.backstage_github_app_client_id != ""
      error_message = "Configure nonempty Backstage GitHub App identifiers for this environment in the Factory team tfvars."
    }
  }

  data = local.secret_env
  metadata {
    name      = "backstage-env"
    namespace = "backstage"
  }
  type = "Opaque"
}
