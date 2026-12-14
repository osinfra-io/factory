# Kubernetes Namespace
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/namespace_v1

resource "kubernetes_namespace_v1" "agent_substrate" {
  for_each = local.instances

  metadata {
    name = local.namespace
  }
}

# RBAC for the one-time identity setup Job
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/service_account_v1
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/role_v1
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/role_binding_v1

resource "kubernetes_service_account_v1" "identity_setup" {
  for_each = local.instances

  metadata {
    name      = "agent-substrate-identity-setup"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }
}

resource "kubernetes_role_v1" "identity_setup" {
  for_each = local.instances

  metadata {
    name      = "agent-substrate-identity-setup"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  rule {
    api_groups = [""]
    resources  = ["secrets", "configmaps"]
    verbs      = ["get", "create", "patch"]
  }
}

resource "kubernetes_role_binding_v1" "identity_setup" {
  for_each = local.instances

  metadata {
    name      = "agent-substrate-identity-setup"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.identity_setup[each.key].metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.identity_setup[each.key].metadata[0].name
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }
}

# One-time identity setup

resource "kubernetes_config_map_v1" "identity_setup" {
  for_each = local.instances

  metadata {
    name      = "${local.identity_setup_job_name}-script"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  data = {
    "identity-setup.sh" = file("${path.module}/identity-setup.sh")
  }
}

# Creates the actor identity JWT/CA pools, the egress CA pool, the actor-id-ca-certs Secret, and
# the ate-api-authentication ConfigMap the substrate chart reads from ate-system, using the
# kubectl-ate plugin; no Helm chart creates them. Runs after the namespace, and ahead of the
# substrate Helm releases below, but does not depend on the podcertificate-controller Runtime
# stage's own Job: that stage only creates the controller-namespace CA pools the signer
# controller itself reads, which this Job does not touch.
# https://github.com/osinfra-io/factory/issues/37

resource "kubernetes_job_v1" "identity_setup" {
  for_each = local.instances

  metadata {
    name      = local.identity_setup_job_full_name
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  spec {
    backoff_limit = 2

    template {
      metadata {
        name = local.identity_setup_job_full_name
      }

      spec {
        container {
          name    = "agent-substrate-identity-setup"
          image   = "${local.image_registry}/${local.image_repository}@${var.image_digest}"
          command = ["bash", "/scripts/identity-setup.sh"]

          volume_mount {
            name       = "script"
            mount_path = "/scripts"
            read_only  = true
          }
        }

        restart_policy       = "Never"
        service_account_name = kubernetes_service_account_v1.identity_setup[each.key].metadata[0].name

        volume {
          name = "script"

          config_map {
            name = kubernetes_config_map_v1.identity_setup[each.key].metadata[0].name
          }
        }
      }
    }
  }

  wait_for_completion = true

  depends_on = [
    kubernetes_role_binding_v1.identity_setup
  ]

  timeouts {
    create = "5m"
  }
}

# PostgreSQL connection secrets
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/secret_v1

resource "kubernetes_secret_v1" "postgres_owner" {
  for_each = local.instances

  metadata {
    name      = "substrate-postgres-owner"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  data = {
    ownerConnectionString = local.global.secret_env.ownerConnectionString
  }
}

resource "kubernetes_secret_v1" "postgres_read_write" {
  for_each = local.instances

  metadata {
    name      = "substrate-postgres-readwrite"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  data = {
    readWriteConnectionString = local.global.secret_env.readWriteConnectionString
  }
}

# One-time PostgreSQL role and schema setup
# https://github.com/ai-on-gke/substrate-gke/blob/main/tools/setup-gcp/cloud-sql.md#2-one-time-roles-and-schema-privileges

resource "kubernetes_config_map_v1" "postgres_setup" {
  for_each = local.instances

  metadata {
    name      = "${local.postgres_setup_job_name}-sql"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  data = {
    "postgres-setup.sql" = file("${path.module}/postgres-setup.sql")
  }
}

resource "kubernetes_secret_v1" "postgres_setup" {
  for_each = local.instances

  metadata {
    name      = "${local.postgres_setup_job_name}-env"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  data = local.global.postgres_setup_env
}

# Grants the owner and read/write logins membership in the stable substrate_owner and
# substrate_readwrite roles, and creates the substrate schema, before the Helm release's first
# connection. The script is idempotent (it takes a transaction-scoped advisory lock and only
# creates or alters what is missing); the Job's name is suffixed with a hash of its SQL script and
# credential inputs, so Kubernetes Job specs' immutability only forces a replacement (and a rerun)
# when the script or credentials actually change, not on every apply.
resource "kubernetes_job_v1" "postgres_setup" {
  for_each = local.instances

  metadata {
    name      = local.postgres_setup_job_full_name
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  spec {
    backoff_limit = 2

    template {
      metadata {
        name = local.postgres_setup_job_full_name
      }

      spec {
        container {
          name    = "postgres-setup"
          image   = "postgres:16-alpine"
          command = ["psql"]

          args = [
            "--no-psqlrc",
            "--set=ON_ERROR_STOP=1",
            "--single-transaction",
            "postgresql://postgres:$(ADMIN_PASSWORD)@${local.global.cloud_sql_private_ip_address}:5432/${local.global.database_name}?sslmode=require",
            "--set=substrate_schema=substrate",
            "--set=substrate_owner_role=substrate_owner",
            "--set=substrate_owner_user=${local.global.owner_user}",
            "--set=substrate_owner_password=$(OWNER_PASSWORD)",
            "--set=substrate_readwrite_role=substrate_readwrite",
            "--set=substrate_readwrite_user=${local.global.read_write_user}",
            "--set=substrate_readwrite_password=$(READWRITE_PASSWORD)",
            "--file=/sql/postgres-setup.sql",
          ]

          env_from {
            secret_ref {
              name = kubernetes_secret_v1.postgres_setup[each.key].metadata[0].name
            }
          }

          volume_mount {
            name       = "sql"
            mount_path = "/sql"
            read_only  = true
          }
        }

        restart_policy = "Never"

        volume {
          name = "sql"

          config_map {
            name = kubernetes_config_map_v1.postgres_setup[each.key].metadata[0].name
          }
        }
      }
    }
  }

  wait_for_completion = true

  timeouts {
    create = "5m"
  }
}

# Agent Substrate Helm Module
# https://search.opentofu.org/provider/hashicorp/helm/latest/docs/resources/release

module "agent_substrate" {
  source = "../../../modules/kubernetes/agent-substrate/regional"

  depends_on = [
    kubernetes_job_v1.identity_setup,
    kubernetes_job_v1.postgres_setup,
    kubernetes_secret_v1.postgres_owner,
    kubernetes_secret_v1.postgres_read_write
  ]

  for_each = local.instances

  ingress_allowed_spiffe_ids                  = ["spiffe://cluster.local/ns/kagent/sa/kagent-controller"]
  namespace                                   = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  object_store_backend                        = "gcs"
  object_store_snapshot_location              = local.global.object_store_snapshot_location
  object_store_transfer_service_account_email = local.global.object_store_transfer_service_account_email
  substrate_postrender                        = local.substrate_postrender
}
