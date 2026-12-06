mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "local" {}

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
    operator_group       = "factory: Flux Operators"
    oauth2_base_url      = "https://flux.example.com"
    oauth2_client_id     = "flux-client"
    oauth2_client_secret = "flux-secret"
    oauth2_enabled       = true
    oauth2_issuer_url    = "https://authentik.example.com/application/o/flux/"
  }

  module {
    source = "./regional"
  }

  assert {
    condition     = yamldecode(helm_release.flux_web.values[0]).web.config.authentication.oauth2.provider == "OIDC"
    error_message = "Flux must use generic OIDC authentication for authentik."
  }

  assert {
    condition = alltrue([
      for rule in kubernetes_cluster_role_v1.flux_web_operator.rule :
      !contains(rule.resources, "secrets")
    ])
    error_message = "The Flux operator ClusterRole must not grant access to Kubernetes Secrets."
  }

  assert {
    condition = (
      alltrue([
        for rule in kubernetes_cluster_role_v1.flux_web_operator.rule :
        !contains(rule.resources, "secrets")
      ]) &&
      contains(flatten([
        for rule in kubernetes_cluster_role_v1.flux_web_operator.rule : rule.verbs
      ]), "reconcile") &&
      contains(flatten([
        for rule in kubernetes_cluster_role_v1.flux_web_operator.rule : rule.verbs
      ]), "restart")
    )
    error_message = "Flux admins must receive required Flux/workload actions without read access to Secrets."
  }
}
