resource "kubernetes_config_map_v1" "https" {
  lifecycle {
    enabled = var.enabled
  }

  data = { "default.conf" = local.nginx_config }
  metadata {
    name      = local.certificate_name
    namespace = var.namespace
  }
}

resource "kubernetes_manifest" "ca" {
  depends_on = [kubernetes_manifest.selfsigned]

  lifecycle {
    enabled = var.enabled
  }

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "Certificate"
    metadata = {
      name      = local.certificate_name
      namespace = var.namespace
    }
    spec = {
      commonName  = local.certificate_name
      duration    = "87600h"
      isCA        = true
      issuerRef   = { kind = "Issuer", name = local.certificate_name }
      renewBefore = "8760h"
      secretName  = local.certificate_name
    }
  }
}

resource "kubernetes_manifest" "issuer" {
  depends_on = [kubernetes_manifest.ca]

  lifecycle {
    enabled = var.enabled
  }

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "Issuer"
    metadata = {
      name      = local.issuer_name
      namespace = var.namespace
    }
    spec = { ca = { secretName = local.certificate_name } }
  }
}

resource "kubernetes_manifest" "leaf" {
  depends_on = [kubernetes_manifest.issuer]

  lifecycle {
    enabled = var.enabled
  }

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "Certificate"
    metadata = {
      name      = local.leaf_certificate_name
      namespace = var.namespace
    }
    spec = {
      dnsNames   = local.service_dns_names
      issuerRef  = { kind = "Issuer", name = local.issuer_name }
      secretName = local.leaf_certificate_name
    }
  }
}

resource "kubernetes_manifest" "selfsigned" {
  lifecycle {
    enabled = var.enabled
  }

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "Issuer"
    metadata = {
      name      = local.certificate_name
      namespace = var.namespace
    }
    spec = { selfSigned = {} }
  }
}

resource "local_file" "patch" {
  lifecycle {
    enabled = var.enabled
  }

  content         = yamlencode(local.deployment_patch)
  file_permission = "0600"
  filename        = local.patch_filename
}
