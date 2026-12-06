module "https_backend" {
  source = "../../https-backend"

  deployment_name = "flux-web"
  enabled         = var.oauth2_enabled
  namespace       = var.namespace
  upstream_port   = 9080
}

resource "helm_release" "flux_operator" {
  chart            = "flux-operator"
  create_namespace = false
  name             = "flux-operator"
  namespace        = var.namespace
  repository       = "oci://ghcr.io/controlplaneio-fluxcd/charts"
  values           = [yamlencode(local.operator_helm_values)]
  version          = var.chart_version
}

resource "helm_release" "flux_web" {
  depends_on = [
    helm_release.flux_operator,
    kubernetes_config_map_v1.flux_oidc_ca,
    kubernetes_network_policy_v1.flux_web,
  ]

  lifecycle {
    enabled = var.oauth2_enabled
  }

  chart            = "flux-operator"
  create_namespace = false
  name             = "flux-web"
  namespace        = var.namespace
  postrender = {
    args        = [module.https_backend.patch_filename, local_file.service_patch.filename]
    binary_path = module.https_backend.postrender_path
  }
  repository = "oci://ghcr.io/controlplaneio-fluxcd/charts"
  values     = [yamlencode(local.helm_values)]
  version    = var.chart_version
}

resource "kubernetes_cluster_role_binding_v1" "flux_web_operator" {
  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name = "flux-web-factory-operators"
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role_v1.flux_web_operator.metadata[0].name
  }

  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Group"
    name      = var.operator_group
  }
}

resource "kubernetes_cluster_role_v1" "flux_web_operator" {
  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name = "flux-web-factory-operator"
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
    verbs     = ["download", "get", "list", "patch", "reconcile", "resume", "suspend", "watch"]
  }

  rule {
    api_groups = ["apps"]
    resources  = ["daemonsets", "deployments", "replicasets", "statefulsets"]
    verbs      = ["get", "list", "patch", "restart", "watch"]
  }

  rule {
    api_groups = ["batch"]
    resources  = ["cronjobs", "jobs"]
    verbs      = ["create", "get", "list", "restart", "watch"]
  }

  rule {
    api_groups = [""]
    resources  = ["events", "namespaces", "nodes", "pods", "pods/log", "services"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = [""]
    resources  = ["pods"]
    verbs      = ["delete"]
  }
}

resource "kubernetes_config_map_v1" "flux_oidc_ca" {
  lifecycle {
    enabled = local.oauth2_ca_enabled
  }

  data = local.oauth2_ca_config_map_data

  metadata {
    name      = "flux-oidc-ca"
    namespace = var.namespace
  }
}

resource "kubernetes_network_policy_v1" "flux_web" {
  lifecycle {
    enabled = var.oauth2_enabled
  }

  metadata {
    name      = "flux-web-https"
    namespace = var.namespace
  }

  spec {
    pod_selector {
      match_labels = local.web_selector
    }
    policy_types = ["Ingress"]
    ingress {
      ports {
        port     = "8443"
        protocol = "TCP"
      }
    }
  }
}

resource "local_file" "service_patch" {
  lifecycle {
    enabled = var.oauth2_enabled
  }

  content         = yamlencode(local.service_patch)
  file_permission = "0600"
  filename        = local.service_patch_filename
}
