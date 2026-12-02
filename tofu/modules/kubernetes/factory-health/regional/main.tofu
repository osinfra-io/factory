# factory-health reports cluster status and gives end-to-end connectivity checks through the shared gateway.
resource "kubernetes_deployment_v1" "factory_health" {
  metadata {
    labels    = var.resource_labels
    name      = "factory-health"
    namespace = var.namespace
  }

  spec {
    replicas = var.replicas

    selector {
      match_labels = local.labels
    }

    template {
      metadata {
        labels = local.labels
      }

      spec {
        container {
          image             = var.image
          image_pull_policy = var.image_pull_policy

          liveness_probe {
            failure_threshold = 5

            http_get {
              path = "/factory-health/health"
              port = "8080"
            }

            initial_delay_seconds = 10
            period_seconds        = 10
            timeout_seconds       = 5
          }

          name = "factory-health"

          port {
            container_port = 8080
          }

          readiness_probe {
            failure_threshold = 5

            http_get {
              path = "/factory-health/health"
              port = "8080"
            }

            initial_delay_seconds = 10
            period_seconds        = 10
            timeout_seconds       = 5
          }

          resources {
            limits = {
              cpu    = "100m"
              memory = "128Mi"
            }

            requests = {
              cpu    = "25m"
              memory = "64Mi"
            }
          }
        }

        dynamic "host_aliases" {
          for_each = local.metadata_host_aliases

          content {
            hostnames = ["metadata.google.internal"]
            ip        = host_aliases.value
          }
        }

        topology_spread_constraint {
          label_selector {
            match_labels = local.labels
          }

          max_skew           = 1
          topology_key       = "kubernetes.io/zone"
          when_unsatisfiable = "ScheduleAnyway"
        }
      }
    }
  }
}

# ztunnel enforces only L4 attributes (no waypoints), so the policy matches on source principal.
resource "kubernetes_manifest" "factory_health" {
  manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"

    metadata = {
      labels    = var.resource_labels
      name      = "factory-health"
      namespace = var.namespace
    }

    spec = {
      action = "ALLOW"
      rules = [
        {
          from = [
            {
              source = {
                principals = var.source_principals
              }
            }
          ]
        }
      ]

      selector = {
        matchLabels = local.labels
      }
    }
  }
}

# Both services are reachable from other clusters over the ambient east-west gateways.
resource "kubernetes_service_v1" "factory_health" {
  metadata {
    labels    = local.service_labels
    name      = "factory-health"
    namespace = var.namespace
  }

  spec {
    port {
      name        = "http"
      port        = 8080
      target_port = 8080
    }

    selector = local.labels
    type     = "ClusterIP"
  }
}

resource "kubernetes_service_v1" "factory_health_zonal" {
  metadata {
    labels    = local.service_labels
    name      = local.kubernetes_service_v1_factory_health_zonal_metadata_name
    namespace = var.namespace
  }

  spec {
    port {
      name        = "http"
      port        = 8080
      target_port = 8080
    }

    selector = local.labels
    type     = "ClusterIP"
  }
}
