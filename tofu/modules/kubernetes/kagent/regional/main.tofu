module "controller_https" {
  source = "../../https-backend"

  deployment_name = "kagent-controller"
  enabled         = var.oidc_enabled
  namespace       = var.namespace
  upstream_port   = 8083
}

module "proxy_https" {
  source = "../../https-backend"

  # oauth2-proxy 7.15.6 loads native certificates only at startup; this wrapper reloads renewals.
  deployment_name = "kagent-oauth2-proxy"
  enabled         = var.oidc_enabled
  namespace       = var.namespace
  upstream_port   = 4180
}

module "ui_https" {
  source = "../../https-backend"

  deployment_name = "kagent-ui"
  enabled         = var.oidc_enabled
  namespace       = var.namespace
  upstream_port   = 8080
}

# Helm Release
# https://search.opentofu.org/provider/hashicorp/helm/latest/docs/resources/release

resource "helm_release" "kagent" {
  depends_on = [
    helm_release.kagent_crds,
    kubernetes_config_map_v1.oidc_ca,
    kubernetes_secret_v1.oidc,
  ]

  chart      = local.kagent_chart
  name       = "kagent"
  namespace  = var.namespace
  postrender = local.postrender
  values     = [local.kagent_helm_values]
  version    = var.kagent_version
}

resource "helm_release" "kagent_crds" {
  chart     = local.kagent_crds_chart
  name      = "kagent-crds"
  namespace = var.namespace
  version   = var.kagent_version
}

resource "kubernetes_config_map_v1" "oidc_ca" {
  lifecycle {
    enabled = var.oidc_enabled
  }

  data = local.oidc_ca_data

  metadata {
    name      = "kagent-oidc-ca"
    namespace = var.namespace
  }
}

resource "kubernetes_network_policy_v1" "controller" {
  lifecycle {
    enabled = var.oidc_enabled
  }

  metadata {
    name      = "kagent-controller-https"
    namespace = var.namespace
  }

  spec {
    pod_selector {
      match_labels = local.controller_selector
    }
    policy_types = ["Ingress"]
    ingress {
      from {
        pod_selector {
          match_labels = local.ui_selector
        }
      }
      ports {
        port     = "8443"
        protocol = "TCP"
      }
    }
    ingress {
      from {
        namespace_selector {
          match_labels = {
            "kubernetes.io/metadata.name" = var.substrate_namespace
          }
        }
      }
      ports {
        port     = "8083"
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_network_policy_v1" "proxy" {
  lifecycle {
    enabled = var.oidc_enabled
  }

  metadata {
    name      = "kagent-proxy-https"
    namespace = var.namespace
  }

  spec {
    pod_selector {
      match_labels = local.proxy_selector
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

resource "kubernetes_network_policy_v1" "ui" {
  lifecycle {
    enabled = var.oidc_enabled
  }

  metadata {
    name      = "kagent-ui-https"
    namespace = var.namespace
  }

  spec {
    pod_selector {
      match_labels = local.ui_selector
    }
    policy_types = ["Ingress"]
    ingress {
      from {
        pod_selector {
          match_labels = local.proxy_selector
        }
      }
      ports {
        port     = "8443"
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_secret_v1" "oidc" {
  lifecycle {
    enabled = var.oidc_enabled
  }

  data = local.oidc_secret_data
  metadata {
    name      = "kagent-oidc"
    namespace = var.namespace
  }
}

resource "local_file" "https_patch" {
  lifecycle {
    enabled = var.oidc_enabled
  }

  content         = local.https_patch_content
  file_permission = "0600"
  filename        = local.https_patch_filename
}
