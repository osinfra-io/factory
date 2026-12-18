# Local Values
# https://opentofu.org/docs/language/values/locals

locals {
  # Managed certificate domains are immutable and a certificate cannot be deleted while the load
  # balancer's target proxy references it. Each domain set therefore gets its own certificate,
  # named by a hash of its domains, so adding a domain creates a new certificate instead of
  # replacing one. Mirrors the retention pattern used for the multi-cluster gateway certificate.

  # The current domain set comes first so its certificate leads the managed-certificates list.
  # Retained certificates stay managed but are only attached while
  # gateway_attach_retained_certificates is true.
  gateway_attached_certificate_names = slice(
    local.gateway_certificate_names,
    0,
    var.gateway_attach_retained_certificates ? length(local.gateway_certificate_names) : min(1, length(local.gateway_certificate_names))
  )

  gateway_certificate_domain_sets = [
    for domain_set in concat([local.gateway_domains], var.gateway_retained_domain_sets) : sort(domain_set)
    if length(domain_set) > 0
  ]

  gateway_certificate_names = distinct([
    for domain_set in local.gateway_certificate_domain_sets :
    "istio-gateway-tls-${substr(sha256(join(",", domain_set)), 0, 8)}"
  ])

  gateway_certificates = {
    for name, domain_sets in {
      for domain_set in local.gateway_certificate_domain_sets :
      "istio-gateway-tls-${substr(sha256(join(",", domain_set)), 0, 8)}" => domain_set...
    } : name => domain_sets[0]
  }

  gateway_dns_record_names = {
    for domain, _ in var.gateway_dns : domain => "${domain}."
  }

  gateway_domains = keys(var.gateway_dns)

  gateway_managed_certificates_annotation = join(",", local.gateway_attached_certificate_names)

  # Gateway listener. A single catch-all HTTPS listener terminates TLS for every
  # team's traffic. hostname is null so Envoy builds a default (no-SNI) filter
  # chain: the fronting GCP L7 load balancer re-originates TLS to the backend
  # without forwarding client SNI, so an SNI-matched chain would never match.
  # allowedRoutes.from is All because per-team isolation is enforced upstream in
  # IaC/workflows (route intent is declared in Logos and PR-reviewed, HTTPRoute
  # hostnames are derived from each team's authoritative DNS zone, and only the
  # deploy workflow applies routes), not at runtime by the gateway. The
  # istio-gateway-tls wildcard certificate covers every host.
  gateway_listeners = [
    {
      allowedRoutes = {
        namespaces = {
          from = "All"

          selector = null
        }
      }

      # hostname is intentionally absent — the field is omitted, not set to null. A listener with
      # no hostname is catch-all, and the kubernetes_manifest provider treats an explicit null as
      # a known-after-apply value, which produces a perpetual in-place diff on every plan.
      name     = "https"
      port     = 443
      protocol = "HTTPS"

      tls = {
        certificateRefs = [
          {
            kind = "Secret"
            name = "istio-gateway-tls"
          }
        ]

        mode = "Terminate"
      }
    }
  ]

  gateway_mci_pre_shared_certs = join(",", var.gateway_mci_ssl_certificate_names)

  # Strategic-merge patch for the generated east-west gateway Deployment. istiod names the
  # gateway container "istio-proxy". The chart's default requests are sized for gateways
  # carrying real cross-cluster traffic; this makes them tunable per environment.
  istio_east_west_gateway_deployment_patch = yamlencode({
    spec = {
      template = {
        spec = {
          containers = [
            {
              name = "istio-proxy"

              resources = {
                limits = {
                  cpu    = var.east_west_gateway_cpu_limits
                  memory = var.east_west_gateway_memory_limits
                }

                requests = {
                  cpu    = var.east_west_gateway_cpu_requests
                  memory = var.east_west_gateway_memory_requests
                }
              }
            }
          ]
        }
      }
    }
  })

  # East-west gateway listener. HBONE-only, double-HBONE terminate, per the ambient
  # multicluster install guide — this is the only supported ambient east-west shape.
  istio_east_west_gateway_listeners = [
    {
      name     = "mesh"
      port     = 15008
      protocol = "HBONE"

      tls = {
        mode = "Terminate"

        options = {
          "gateway.istio.io/tls-terminate-mode" = "ISTIO_MUTUAL"
        }
      }
    }
  ]

  istio_gateway_address = var.enable_istio_gateway ? google_compute_global_address.istio_gateway.address : null

  # Strategic-merge patch for the generated gateway Deployment. istiod names the gateway
  # container "istio-proxy". Ports the resources, tolerations, and topology spread that were set
  # on the Helm gateway release.
  istio_gateway_deployment_patch = yamlencode({
    spec = {
      template = {
        spec = {
          containers = [
            {
              name = "istio-proxy"

              resources = {
                limits = {
                  cpu    = var.gateway_cpu_limits
                  memory = var.gateway_memory_limits
                }

                requests = {
                  cpu    = var.gateway_cpu_requests
                  memory = var.gateway_memory_requests
                }
              }
            }
          ]

          tolerations = [
            {
              effect = "NoExecute"
              key    = "dedicated"
              value  = "gateway"
            }
          ]

          topologySpreadConstraints = [
            {
              labelSelector = {
                matchLabels = {
                  "gateway.networking.k8s.io/gateway-name" = "gateway"
                }
              }

              maxSkew           = 1
              topologyKey       = "topology.kubernetes.io/zone"
              whenUnsatisfiable = "ScheduleAnyway"
            }
          ]
        }
      }
    }
  })

  # Strategic-merge patch creating a HorizontalPodAutoscaler for the generated gateway
  # Deployment (istiod wires the scaleTargetRef automatically).
  istio_gateway_hpa_patch = yamlencode({
    spec = {
      maxReplicas = var.gateway_autoscale_max

      metrics = [
        {
          resource = {
            name = "cpu"

            target = {
              averageUtilization = 85
              type               = "Utilization"
            }
          }

          type = "Resource"
        }
      ]

      minReplicas = var.gateway_autoscale_min
    }
  })

  istio_gateway_name = "istio-gateway-${module.core_helpers.region}-${module.core_helpers.zone}"

  # Strategic-merge patch creating a PodDisruptionBudget for the generated gateway Deployment.
  istio_gateway_pdb_patch = yamlencode({
    spec = {
      maxUnavailable = 1
    }
  })

  # Strategic-merge patch setting the generated gateway Service type to NodePort, required by
  # the GKE NEG/MultiClusterIngress path (the default is LoadBalancer).
  istio_gateway_service_patch = yamlencode({
    spec = {
      type = "NodePort"
    }
  })

  istio_image_hub = "${var.artifact_registry}/istio"

  # Every cluster is its own logical Istio network so cross-cluster ambient traffic takes the
  # supported multi-network east-west gateway path (same-network ambient multicluster is
  # untested upstream).
  istio_network = local.multi_cluster_name

  kubernetes_manifest_istio_gateway_manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "Gateway"

    metadata = {
      name      = "gateway"
      namespace = "istio-ingress"
    }

    spec = {
      gatewayClassName = "istio"

      # istiod provisions the data plane Deployment/Service (named gateway-istio) from this
      # Gateway. The GKE Service annotations are copied onto the generated resources via
      # infrastructure; the parametersRef ConfigMap carries the strategic-merge patches for the
      # Service (NodePort), Deployment, HPA, and PodDisruptionBudget.

      infrastructure = {
        annotations = {
          "cloud.google.com/app-protocols"  = jsonencode({ "https" = "HTTPS" })
          "cloud.google.com/backend-config" = jsonencode({ "default" = "istio-gateway-backend" })
          "cloud.google.com/neg"            = jsonencode({ "ingress" = true })

          # Suppress IST0170: The MCS only exports port 443 (not status-port 15021) by design,
          # so Istio sees inconsistent ports across clusters. This is expected.
          "galley.istio.io/analyze-suppress" = "IST0170"
        }

        parametersRef = {
          group = ""
          kind  = "ConfigMap"
          name  = kubernetes_config_map_v1.istio_gateway_options.metadata[0].name
        }
      }

      listeners = local.gateway_listeners
    }
  }

  kubernetes_manifest_istio_gateway_mcs_manifest = {
    apiVersion = "networking.gke.io/v1"
    kind       = "MultiClusterService"

    metadata = {
      annotations = {
        "cloud.google.com/backend-config" = jsonencode({ "default" = kubernetes_manifest.istio_gateway_backendconfig.manifest.metadata.name })
        "cloud.google.com/neg"            = jsonencode({ "ingress" = true })
        "networking.gke.io/app-protocols" = jsonencode({ "https" = "HTTPS" })
      }
      name      = "istio-gateway-mcs"
      namespace = "istio-ingress"
    }

    spec = {
      template = {
        spec = {
          selector = {
            "gateway.networking.k8s.io/gateway-name" = "gateway"
          }

          ports = [
            {
              name       = "https"
              port       = 443
              protocol   = "TCP"
              targetPort = 443
            }
          ]
        }
      }

      clusters = var.multi_cluster_service_clusters
    }
  }

  multi_cluster_name = module.core_helpers.zone != null ? "${var.cluster_prefix}-${module.core_helpers.region}-${module.core_helpers.zone}-${module.core_helpers.env}" : "${var.cluster_prefix}-${module.core_helpers.region}-${module.core_helpers.env}"
}
