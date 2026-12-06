mock_provider "kubernetes" {}
mock_provider "local" {}

variables {
  deployment_name = "example-ui"
  namespace       = "example"
  upstream_port   = 8080
}

run "certificate_and_listener" {
  command = plan

  assert {
    condition = (
      contains(kubernetes_manifest.leaf.manifest.spec.dnsNames, "example-ui.example.svc.cluster.local") &&
      kubernetes_manifest.leaf.manifest.spec.secretName != kubernetes_manifest.ca.manifest.spec.secretName
    )
    error_message = "The listener must use a leaf certificate with backend Service DNS SANs, never the CA key."
  }

  assert {
    condition = (
      strcontains(kubernetes_config_map_v1.https.data["default.conf"], "proxy_pass http://127.0.0.1:8080;") &&
      strcontains(kubernetes_config_map_v1.https.data["default.conf"], "ssl_protocols TLSv1.2 TLSv1.3;") &&
      strcontains(local_file.patch.content, "nginx -s reload")
    )
    error_message = "HTTPS must terminate in the application Pod, proxy only over loopback, and reload renewed certificates."
  }
}

run "disabled" {
  command = plan

  variables {
    enabled = false
  }

  assert {
    condition     = local_file.patch == null && kubernetes_manifest.leaf == null
    error_message = "Disabled HTTPS serving must not create resources or patch files."
  }
}
