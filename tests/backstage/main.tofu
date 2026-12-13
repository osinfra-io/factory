module "backstage" {
  source = "../../tofu/modules/kubernetes/backstage/regional"

  depends_on = [kubernetes_stateful_set_v1.postgres]

  authentik_ca_config_map = kubernetes_config_map_v1.authentik_ca.metadata[0].name
  authentik_host_alias_ip = var.authentik_gateway_ip
  existing_secret         = kubernetes_secret_v1.backstage.metadata[0].name
  image_pull_policy       = "Never"
  image_registry          = "docker.io"
  image_repository        = "library/factory-backstage"
  image_tag               = "local"
  namespace               = "backstage"
}

resource "kubernetes_config_map_v1" "authentik_ca" {
  data = {
    "ca.crt" = var.local_certificate
  }
  metadata {
    name      = "backstage-authentik-ca"
    namespace = "backstage"
  }
}

resource "kubernetes_config_map_v1" "ingress" {
  data = {
    "default.conf" = local.nginx_config
  }
  metadata {
    name      = "backstage-ingress-config"
    namespace = "backstage"
  }
}

resource "kubernetes_deployment_v1" "ingress" {
  depends_on = [module.backstage]

  metadata {
    labels    = local.app_labels
    name      = "backstage-ingress"
    namespace = "backstage"
  }
  spec {
    replicas = 1
    selector {
      match_labels = local.app_labels
    }
    template {
      metadata {
        labels = local.app_labels
      }
      spec {
        container {
          image = "nginx:1.29-alpine"
          name  = "nginx"
          port {
            container_port = 8443
          }
          volume_mount {
            mount_path = "/etc/nginx/conf.d"
            name       = "config"
            read_only  = true
          }
          volume_mount {
            mount_path = "/tls"
            name       = "tls"
            read_only  = true
          }
        }
        volume {
          config_map {
            name = kubernetes_config_map_v1.ingress.metadata[0].name
          }
          name = "config"
        }
        volume {
          name = "tls"
          secret {
            secret_name = kubernetes_secret_v1.ingress.metadata[0].name
          }
        }
      }
    }
  }
}

resource "kubernetes_secret_v1" "backstage" {
  data = local.backstage_env
  metadata {
    name      = "backstage-env"
    namespace = "backstage"
  }
}

resource "kubernetes_secret_v1" "ingress" {
  data = {
    "tls.crt" = var.local_certificate
    "tls.key" = var.local_private_key
  }
  metadata {
    name      = "backstage-ingress-tls"
    namespace = "backstage"
  }
  type = "kubernetes.io/tls"
}

resource "kubernetes_service_v1" "ingress" {
  metadata {
    labels    = local.app_labels
    name      = "backstage-ingress"
    namespace = "backstage"
  }
  spec {
    port {
      port        = 8443
      target_port = 8443
    }
    selector = local.app_labels
  }
}

resource "kubernetes_service_v1" "postgres" {
  metadata {
    labels    = local.postgres_labels
    name      = "backstage-postgres"
    namespace = "backstage"
  }
  spec {
    port {
      port        = 5432
      target_port = 5432
    }
    selector = local.postgres_labels
  }
}

resource "kubernetes_stateful_set_v1" "postgres" {
  metadata {
    labels    = local.postgres_labels
    name      = "backstage-postgres"
    namespace = "backstage"
  }
  spec {
    replicas     = 1
    service_name = kubernetes_service_v1.postgres.metadata[0].name
    selector {
      match_labels = local.postgres_labels
    }
    template {
      metadata {
        labels = local.postgres_labels
      }
      spec {
        container {
          image = "postgres:16-alpine"
          name  = "postgres"
          env {
            name  = "POSTGRES_DB"
            value = "backstage"
          }
          env {
            name  = "POSTGRES_PASSWORD"
            value = "local-fixture"
          }
          port {
            container_port = 5432
          }
          readiness_probe {
            exec {
              command = ["pg_isready", "-U", "postgres", "-d", "backstage"]
            }
          }
          volume_mount {
            mount_path = "/var/lib/postgresql/data"
            name       = "data"
          }
        }
      }
    }
    volume_claim_template {
      metadata {
        name = "data"
      }
      spec {
        access_modes = ["ReadWriteOnce"]
        resources {
          requests = {
            storage = "1Gi"
          }
        }
      }
    }
  }
}
