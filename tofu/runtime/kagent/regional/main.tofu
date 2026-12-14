# Kubernetes Namespace
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/namespace_v1

resource "kubernetes_namespace_v1" "kagent" {
  for_each = local.instances

  metadata {
    # Substrate's NetworkPolicy admits only namespaces carrying this label to its API.
    labels = {
      "ate.dev/api-access" = "true"
    }

    name = local.namespace
  }
}

# PostgreSQL connection secrets
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/secret_v1

resource "kubernetes_secret_v1" "postgres_owner" {
  for_each = local.instances

  metadata {
    name      = "kagent-postgres-owner"
    namespace = kubernetes_namespace_v1.kagent[each.key].metadata[0].name
  }

  data = {
    ownerConnectionString = local.global.secret_env.ownerConnectionString
  }
}

resource "kubernetes_secret_v1" "postgres_read_write" {
  for_each = local.instances

  metadata {
    name      = "kagent-postgres-readwrite"
    namespace = kubernetes_namespace_v1.kagent[each.key].metadata[0].name
  }

  data = {
    readWriteConnectionString = local.global.secret_env.readWriteConnectionString
  }
}

# The fixture sends no LLM traffic in local testing; this placeholder keeps the real root's chart
# values consistent with the local fixture until real provider credentials are wired in.

resource "kubernetes_secret_v1" "openai" {
  for_each = local.instances

  metadata {
    name      = "kagent-openai"
    namespace = kubernetes_namespace_v1.kagent[each.key].metadata[0].name
  }

  data = {
    OPENAI_API_KEY = "unused"
  }
}

# One-time PostgreSQL role and schema setup
# https://kagent.dev/docs/kagent/0.x/operations/operational-considerations/#database-configuration

resource "kubernetes_config_map_v1" "postgres_setup" {
  for_each = local.instances

  metadata {
    name      = "${local.postgres_setup_job_name}-sql"
    namespace = kubernetes_namespace_v1.kagent[each.key].metadata[0].name
  }

  data = {
    "postgres-setup.sql" = file("${path.module}/postgres-setup.sql")
  }
}

resource "kubernetes_secret_v1" "postgres_setup" {
  for_each = local.instances

  metadata {
    name      = "${local.postgres_setup_job_name}-env"
    namespace = kubernetes_namespace_v1.kagent[each.key].metadata[0].name
  }

  data = local.global.postgres_setup_env
}

# Grants the owner and read/write logins membership in the stable kagent_owner and
# kagent_readwrite roles, and creates the kagent schema, before the Helm release's first
# connection. The script is idempotent (it takes a transaction-scoped advisory lock and only
# creates or alters what is missing); the Job's name is suffixed with a hash of its SQL script and
# credential inputs, so Kubernetes Job specs' immutability only forces a replacement (and a rerun)
# when the script or credentials actually change, not on every apply.
resource "kubernetes_job_v1" "postgres_setup" {
  for_each = local.instances

  metadata {
    name      = local.postgres_setup_job_full_name
    namespace = kubernetes_namespace_v1.kagent[each.key].metadata[0].name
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
            "--set=kagent_schema=kagent",
            "--set=kagent_owner_role=kagent_owner",
            "--set=kagent_owner_user=${local.global.owner_user}",
            "--set=kagent_owner_password=$(OWNER_PASSWORD)",
            "--set=kagent_readwrite_role=kagent_readwrite",
            "--set=kagent_readwrite_user=${local.global.read_write_user}",
            "--set=kagent_readwrite_password=$(READWRITE_PASSWORD)",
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

# kagent Helm Module
# https://search.opentofu.org/provider/hashicorp/helm/latest/docs/resources/release

module "kagent" {
  source = "../../../modules/kubernetes/kagent/regional"

  depends_on = [
    kubernetes_job_v1.postgres_setup,
    kubernetes_secret_v1.openai,
    kubernetes_secret_v1.postgres_owner,
    kubernetes_secret_v1.postgres_read_write
  ]

  for_each = local.instances

  controller_postrender = local.controller_postrender
  namespace             = kubernetes_namespace_v1.kagent[each.key].metadata[0].name
  substrate_namespace   = "ate-system"
}
