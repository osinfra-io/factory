# Kubernetes Namespace
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/namespace_v1

resource "kubernetes_namespace_v1" "agent_substrate" {
  for_each = local.instances

  metadata {
    name = local.namespace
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

# RustFS object store credentials, shared by the bundled RustFS deployment (configured through
# the module's sensitive Helm values) and atelet, which reads them from this Secret.

resource "random_password" "rustfs_access_key" {
  for_each = local.instances

  length  = 32
  special = false
}

resource "random_password" "rustfs_secret_key" {
  for_each = local.instances

  length  = 40
  special = false
}

resource "kubernetes_secret_v1" "rustfs_credentials" {
  for_each = local.instances

  metadata {
    name      = "rustfs-credentials"
    namespace = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  }

  data = {
    AWS_ACCESS_KEY_ID     = random_password.rustfs_access_key[each.key].result
    AWS_SECRET_ACCESS_KEY = random_password.rustfs_secret_key[each.key].result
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
    kubernetes_job_v1.postgres_setup,
    kubernetes_secret_v1.postgres_owner,
    kubernetes_secret_v1.postgres_read_write,
    kubernetes_secret_v1.rustfs_credentials
  ]

  for_each = local.instances

  ingress_allowed_spiffe_ids = ["spiffe://cluster.local/ns/kagent/sa/kagent-controller"]
  namespace                  = kubernetes_namespace_v1.agent_substrate[each.key].metadata[0].name
  rustfs_access_key          = random_password.rustfs_access_key[each.key].result
  rustfs_secret_key          = random_password.rustfs_secret_key[each.key].result
  substrate_postrender       = local.substrate_postrender
}
