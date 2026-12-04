mock_provider "kubernetes" {}

run "local_data_port_policies" {
  command = plan

  assert {
    condition = (
      kubernetes_manifest.agentgateway_data_allow.manifest.spec.action == "ALLOW" &&
      kubernetes_manifest.agentgateway_data_allow.manifest.spec.rules[0].from[0].source.principals == [local.istio_ingress_principal] &&
      kubernetes_manifest.agentgateway_data_allow.manifest.spec.rules[0].to[0].operation.ports == ["80"] &&
      kubernetes_manifest.agentgateway_data_authorization.manifest.spec.action == "DENY"
    )
    error_message = "The diagnostic data port must allow ingress and continue denying other principals."
  }
}
