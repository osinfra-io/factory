module "namespaces" {
  source = "./namespaces"

  enabled    = var.enabled
  namespaces = local.namespace_declarations
}

# Kubernetes Role Binding Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/role_binding_v1

resource "kubernetes_role_binding_v1" "namespace_admins" {
  for_each = local.active_namespaces

  metadata {
    name      = "namespace-admin"
    namespace = module.namespaces.namespaces[each.key].name
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = "namespace-admin"
  }

  subject {
    kind = "User"
    name = each.value.google_service_account
  }
}

# Kubernetes Role Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/role_v1

resource "kubernetes_role_v1" "namespace_admins" {
  for_each = local.active_namespaces

  metadata {
    name      = "namespace-admin"
    namespace = module.namespaces.namespaces[each.key].name
  }

  rule {
    api_groups = ["*"]
    resources  = ["*"]
    verbs      = ["create", "delete", "get", "list", "patch", "update", "watch"]
  }
}

# Kubernetes Service Account Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/service_account_v1

resource "kubernetes_service_account_v1" "workload_identities" {
  for_each = local.active_namespaces

  metadata {
    annotations = {
      "iam.gke.io/gcp-service-account" = data.google_service_account.workload_identities[each.key].email
    }

    name      = local.workload_identity_service_account_names[each.key]
    namespace = module.namespaces.namespaces[each.key].name
  }
}
