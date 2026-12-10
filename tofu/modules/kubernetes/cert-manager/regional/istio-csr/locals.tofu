# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  cert_manager_istio_csr_image_tag = "v${var.cert_manager_istio_csr_version}"

  cluster_id = var.cluster_id != null ? var.cluster_id : join("-", compact([
    var.cluster_prefix,
    module.core_helpers.region,
    module.core_helpers.zone,
    module.core_helpers.env,
  ]))

  helm_release_cert_manager_istio_csr_values = [
    yamlencode(local.helm_values)
  ]

  helm_values = {
    app = {
      server = {
        caTrustedNodeAccounts = join(",", var.trusted_node_service_accounts)
        clusterID             = local.cluster_id
      }
    }

    image = {
      tag = local.cert_manager_istio_csr_image_tag
    }

    resources = {
      limits = {
        cpu    = var.resources_limits_cpu
        memory = var.resources_limits_memory
      }

      requests = {
        cpu    = var.resources_requests_cpu
        memory = var.resources_requests_memory
      }
    }
  }
}
