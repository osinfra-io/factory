resource "helm_release" "flux_operator" {
  depends_on = [
    kubernetes_config_map_v1.flux_oidc_ca,
  ]

  chart            = "flux-operator"
  create_namespace = true
  name             = "flux-operator"
  namespace        = var.namespace
  repository       = "oci://ghcr.io/controlplaneio-fluxcd/charts"
  values           = [yamlencode(local.helm_values)]
  version          = var.chart_version
}

# Kubernetes Cluster Role Binding Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/cluster_role_binding_v1

resource "kubernetes_cluster_role_binding_v1" "flux_web_admin" {
  depends_on = [
    helm_release.flux_operator,
    kubernetes_cluster_role_v1.flux_web_admin,
  ]

  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name = "flux-web-factory-admins"
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role_v1.flux_web_admin.metadata[0].name
  }

  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Group"
    name      = var.admin_group
  }
}

resource "kubernetes_cluster_role_binding_v1" "flux_web_reader" {
  depends_on = [
    helm_release.flux_operator,
    kubernetes_cluster_role_v1.flux_web_reader,
  ]

  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name = "flux-web-factory-readers"
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role_v1.flux_web_reader.metadata[0].name
  }

  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Group"
    name      = var.reader_group
  }
}

# Kubernetes Cluster Role Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/cluster_role_v1

resource "kubernetes_cluster_role_v1" "flux_web_admin" {
  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name = "flux-web-factory-admin"
  }

  rule {
    api_groups = [
      "fluxcd.controlplane.io",
      "source.toolkit.fluxcd.io",
      "source.extensions.fluxcd.io",
      "kustomize.toolkit.fluxcd.io",
      "helm.toolkit.fluxcd.io",
      "image.toolkit.fluxcd.io",
      "notification.toolkit.fluxcd.io",
    ]
    resources = ["*"]
    verbs     = ["get", "list", "watch"]
  }

  rule {
    api_groups = ["apps"]
    resources  = ["daemonsets", "deployments", "replicasets", "statefulsets"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = ["batch"]
    resources  = ["cronjobs", "jobs"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = [""]
    resources  = ["events", "namespaces", "nodes", "pods", "pods/log", "services"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = [
      "fluxcd.controlplane.io",
      "source.toolkit.fluxcd.io",
      "source.extensions.fluxcd.io",
      "kustomize.toolkit.fluxcd.io",
      "helm.toolkit.fluxcd.io",
      "image.toolkit.fluxcd.io",
      "notification.toolkit.fluxcd.io",
    ]
    resources = ["*"]
    verbs     = ["download", "patch", "reconcile", "resume", "suspend"]
  }

  rule {
    api_groups = ["apps"]
    resources  = ["daemonsets", "deployments", "statefulsets"]
    verbs      = ["patch", "restart"]
  }

  rule {
    api_groups = ["batch"]
    resources  = ["cronjobs", "jobs"]
    verbs      = ["create", "restart"]
  }

  rule {
    api_groups = [""]
    resources  = ["pods"]
    verbs      = ["delete"]
  }
}

resource "kubernetes_cluster_role_v1" "flux_web_reader" {
  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name = "flux-web-factory-reader"
  }

  rule {
    api_groups = [
      "fluxcd.controlplane.io",
      "source.toolkit.fluxcd.io",
      "source.extensions.fluxcd.io",
      "kustomize.toolkit.fluxcd.io",
      "helm.toolkit.fluxcd.io",
      "image.toolkit.fluxcd.io",
      "notification.toolkit.fluxcd.io",
    ]
    resources = ["*"]
    verbs     = ["get", "list", "watch"]
  }

  rule {
    api_groups = ["apps"]
    resources  = ["daemonsets", "deployments", "replicasets", "statefulsets"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = ["batch"]
    resources  = ["cronjobs", "jobs"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = [""]
    resources  = ["events", "namespaces", "nodes", "pods", "pods/log", "services"]
    verbs      = ["get", "list", "watch"]
  }
}

# Kubernetes Config Map Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/config_map_v1

resource "kubernetes_config_map_v1" "flux_oidc_ca" {
  lifecycle {
    enabled = var.oauth2_authentik_ca_certificate != null
  }

  data = local.oauth2_ca_config_map_data

  metadata {
    name      = "flux-oidc-ca"
    namespace = var.namespace
  }
}

# Kubernetes Manifest Resource
# https://search.opentofu.org/provider/hashicorp/kubernetes/latest/docs/resources/manifest

resource "kubernetes_manifest" "flux_operator_host_aliases" {
  depends_on = [
    helm_release.flux_operator,
  ]

  lifecycle {
    enabled = var.oauth2_host_alias_ip != null
  }

  manifest = {
    apiVersion = "apps/v1"
    kind       = "Deployment"
    metadata = {
      name      = "flux-operator"
      namespace = var.namespace
    }
    spec = {
      template = {
        spec = {
          hostAliases = local.oauth2_host_aliases
        }
      }
    }
  }
}
