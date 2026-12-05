mock_provider "helm" {}
mock_provider "kubernetes" {}

run "operator" {
  command = plan

  module {
    source = "./regional"
  }

  assert {
    condition     = helm_release.flux_operator.namespace == "flux-system" && !helm_release.flux_operator.create_namespace
    error_message = "The Flux Operator must use the explicitly managed namespace."
  }

  assert {
    condition     = kubernetes_namespace_v1.flux_system.metadata[0].name == "flux-system"
    error_message = "The Flux namespace must exist before Helm installs the operator."
  }

  assert {
    condition     = helm_release.flux_operator.repository == "oci://ghcr.io/controlplaneio-fluxcd/charts" && helm_release.flux_operator.chart == "flux-operator"
    error_message = "The Flux Operator must use the official OCI chart."
  }
}

run "oidc" {
  command = plan

  variables {
    admin_group          = "factory: Flux Admins"
    oauth2_base_url      = "https://flux.example.com"
    oauth2_client_id     = "flux-client"
    oauth2_client_secret = "flux-secret"
    oauth2_enabled       = true
    oauth2_issuer_url    = "https://authentik.example.com/application/o/flux/"
    reader_group         = "factory: Flux Readers"
  }

  module {
    source = "./regional"
  }

  assert {
    condition     = yamldecode(helm_release.flux_operator.values[0]).web.config.authentication.oauth2.provider == "OIDC"
    error_message = "Flux must use generic OIDC authentication for authentik."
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
