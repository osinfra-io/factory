# Kubernetes Namespace
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/namespace_v1

resource "kubernetes_namespace_v1" "podcertificate_controller" {
  for_each = local.instances

  metadata {
    name = local.namespace
  }
}

# RBAC for the one-time CA pool setup Job
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/service_account_v1
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/role_v1
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/role_binding_v1

resource "kubernetes_service_account_v1" "setup" {
  for_each = local.instances

  metadata {
    name      = "podcertificate-controller-setup"
    namespace = kubernetes_namespace_v1.podcertificate_controller[each.key].metadata[0].name
  }
}

resource "kubernetes_role_v1" "setup" {
  for_each = local.instances

  metadata {
    name      = "podcertificate-controller-setup"
    namespace = kubernetes_namespace_v1.podcertificate_controller[each.key].metadata[0].name
  }

  rule {
    api_groups = [""]
    resources  = ["secrets"]
    verbs      = ["get", "create"]
  }
}

resource "kubernetes_role_binding_v1" "setup" {
  for_each = local.instances

  metadata {
    name      = "podcertificate-controller-setup"
    namespace = kubernetes_namespace_v1.podcertificate_controller[each.key].metadata[0].name
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.setup[each.key].metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.setup[each.key].metadata[0].name
    namespace = kubernetes_namespace_v1.podcertificate_controller[each.key].metadata[0].name
  }
}

# One-time CA pool setup

resource "kubernetes_config_map_v1" "setup" {
  for_each = local.instances

  metadata {
    name      = "${local.setup_job_name}-script"
    namespace = kubernetes_namespace_v1.podcertificate_controller[each.key].metadata[0].name
  }

  data = {
    "controller-pools.sh" = file("${path.module}/controller-pools.sh")
  }
}

# Creates the service-dns-ca-pool, postgres-ca-pool, and pod-identity-ca-pool Secrets the
# substrate-podcert chart reads, using the kubectl-ate plugin; no Helm chart creates them.
# https://github.com/osinfra-io/factory/issues/37

resource "kubernetes_job_v1" "setup" {
  for_each = local.instances

  metadata {
    name      = local.setup_job_full_name
    namespace = kubernetes_namespace_v1.podcertificate_controller[each.key].metadata[0].name
  }

  spec {
    backoff_limit = 2

    template {
      metadata {
        name = local.setup_job_full_name
      }

      spec {
        container {
          name    = "podcertificate-controller-setup"
          image   = "${local.image_registry}/${local.image_repository}@${var.image_digest}"
          command = ["bash", "/scripts/controller-pools.sh"]

          volume_mount {
            name       = "script"
            mount_path = "/scripts"
            read_only  = true
          }
        }

        restart_policy       = "Never"
        service_account_name = kubernetes_service_account_v1.setup[each.key].metadata[0].name

        volume {
          name = "script"

          config_map {
            name = kubernetes_config_map_v1.setup[each.key].metadata[0].name
          }
        }
      }
    }
  }

  wait_for_completion = true

  depends_on = [
    kubernetes_role_binding_v1.setup
  ]

  timeouts {
    create = "5m"
  }
}

# PodCertificate Signer Controller
# https://search.opentofu.org/provider/hashicorp/helm/latest/docs/resources/release

module "podcertificate_controller" {
  source = "../../../modules/kubernetes/podcertificate-controller/regional"

  depends_on = [
    kubernetes_job_v1.setup
  ]

  for_each = local.instances

  namespace = kubernetes_namespace_v1.podcertificate_controller[each.key].metadata[0].name
}
