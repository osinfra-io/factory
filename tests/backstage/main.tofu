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

resource "kubernetes_manifest" "backstage_route" {
  depends_on = [module.backstage]

  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      labels = {
        local-gateway-stack-owner = "osinfra-local-gateway-stack"
      }
      name      = "backstage"
      namespace = "backstage"
    }
    spec = {
      hostnames = ["backstage.localhost"]
      parentRefs = [{
        name      = "gateway"
        namespace = "istio-ingress"
      }]
      rules = [{
        backendRefs = [{
          name = "backstage"
          port = 7007
        }]
      }]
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
