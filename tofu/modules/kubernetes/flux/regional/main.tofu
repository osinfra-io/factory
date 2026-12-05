resource "helm_release" "flux_operator" {
  chart            = "flux-operator"
  create_namespace = true
  name             = "flux-operator"
  namespace        = var.namespace
  repository       = "oci://ghcr.io/controlplaneio-fluxcd/charts"
  values = [
    yamlencode({
      web = {
        config = local.oauth2_web_config
      }
    })
  ]
  version = var.chart_version
}

# Kubernetes Cluster Role Binding Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/cluster_role_binding_v1

resource "kubernetes_cluster_role_binding_v1" "flux_web_admin" {
  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name = "flux-web-factory-admins"
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = "flux-web-admin"
  }

  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Group"
    name      = var.admin_group
  }
}

resource "kubernetes_cluster_role_binding_v1" "flux_web_reader" {
  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name = "flux-web-factory-readers"
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = "flux-web-user"
  }

  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Group"
    name      = var.reader_group
  }
}
