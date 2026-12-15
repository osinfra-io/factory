mock_provider "helm" {}
mock_provider "kubernetes" {}

run "operator" {
  command = plan

  module {
    source = "./regional"
  }

  assert {
    condition     = helm_release.flux_operator.namespace == "flux-system" && !helm_release.flux_operator.create_namespace
    error_message = "The Flux Operator must use its existing namespace."
  }

  assert {
    condition     = helm_release.flux_operator.repository == "oci://ghcr.io/controlplaneio-fluxcd/charts" && helm_release.flux_operator.chart == "flux-operator"
    error_message = "The Flux Operator must use the official OCI chart."
  }
}

run "oidc" {
  command = plan

  variables {
    admin_group                     = "factory: Flux Admins"
    oauth2_authentik_ca_certificate = "-----BEGIN CERTIFICATE-----\nMIIBaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n-----END CERTIFICATE-----"
    oauth2_base_url                 = "https://flux.example.com"
    oauth2_client_id                = "flux-client"
    oauth2_client_secret            = "flux-secret"
    oauth2_enabled                  = true
    oauth2_issuer_url               = "https://authentik.example.com/application/o/flux/"
    reader_group                    = "factory: Flux Readers"
  }

  module {
    source = "./regional"
  }

  assert {
    condition     = yamldecode(helm_release.flux_operator.values[0]).web.config.authentication.oauth2.provider == "OIDC"
    error_message = "Flux must use generic OIDC authentication for authentik."
  }

  assert {
    condition = (
      yamldecode(helm_release.flux_operator.values[0]).commonAnnotations["checksum/flux-oidc-ca"]
      == sha256(var.oauth2_authentik_ca_certificate)
    )
    error_message = "The checksum/flux-oidc-ca annotation must hash the configured CA certificate so the Pod restarts when it changes."
  }

  assert {
    condition = alltrue([
      for rule in kubernetes_cluster_role_v1.flux_web_reader.rule :
      !contains(rule.resources, "secrets")
    ])
    error_message = "The Flux reader ClusterRole must not grant access to Kubernetes Secrets."
  }

  assert {
    condition = (
      alltrue([
        for rule in kubernetes_cluster_role_v1.flux_web_admin.rule :
        !contains(rule.resources, "secrets")
      ]) &&
      contains(flatten([
        for rule in kubernetes_cluster_role_v1.flux_web_admin.rule : rule.verbs
      ]), "reconcile") &&
      contains(flatten([
        for rule in kubernetes_cluster_role_v1.flux_web_admin.rule : rule.verbs
      ]), "restart")
    )
    error_message = "Flux admins must receive required Flux/workload actions without read access to Secrets."
  }
}

run "oidc_ca_checksum_changes_with_certificate" {
  command = plan

  variables {
    admin_group                     = "factory: Flux Admins"
    oauth2_authentik_ca_certificate = "-----BEGIN CERTIFICATE-----\nMIIBbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n-----END CERTIFICATE-----"
    oauth2_base_url                 = "https://flux.example.com"
    oauth2_client_id                = "flux-client"
    oauth2_client_secret            = "flux-secret"
    oauth2_enabled                  = true
    oauth2_issuer_url               = "https://authentik.example.com/application/o/flux/"
    reader_group                    = "factory: Flux Readers"
  }

  module {
    source = "./regional"
  }

  assert {
    condition = (
      yamldecode(helm_release.flux_operator.values[0]).commonAnnotations["checksum/flux-oidc-ca"]
      == sha256(var.oauth2_authentik_ca_certificate)
    )
    error_message = "The checksum/flux-oidc-ca annotation must track the currently configured CA certificate, not a stale one."
  }

  assert {
    condition = (
      yamldecode(helm_release.flux_operator.values[0]).commonAnnotations["checksum/flux-oidc-ca"]
      != sha256("-----BEGIN CERTIFICATE-----\nMIIBaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n-----END CERTIFICATE-----")
    )
    error_message = "A different CA certificate must produce a different checksum/flux-oidc-ca annotation."
  }
}

run "oidc_ca_checksum_omitted_without_certificate" {
  command = plan

  module {
    source = "./regional"
  }

  assert {
    condition     = !contains(keys(yamldecode(helm_release.flux_operator.values[0]).commonAnnotations), "checksum/flux-oidc-ca")
    error_message = "The checksum/flux-oidc-ca annotation must be omitted when no CA certificate is configured."
  }
}
