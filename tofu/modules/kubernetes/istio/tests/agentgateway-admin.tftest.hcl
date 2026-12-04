run "agentgateway_admin" {
  command = plan

  module {
    source = "./regional/agentgateway-admin"
  }

  variables {
    hostnames = {
      agentgateway-admin = "agentgateway.example.test"
    }
  }

  assert {
    condition = (
      output.routes["agentgateway-admin"].host == "agentgateway.example.test" &&
      output.routes["agentgateway-admin"].path == "/" &&
      output.routes["agentgateway-admin"].backend_service == "agentgateway-proxy-admin" &&
      output.routes["agentgateway-admin"].backend_port == 15000
    )
    error_message = "The admin route must send the whole host to the proxy admin port."
  }

  assert {
    condition = (
      output.allow_manifest.spec.action == "ALLOW" &&
      output.allow_manifest.spec.rules[0].from[0].source.principals == ["cluster.local/ns/istio-ingress/sa/gateway-istio"] &&
      output.deny_manifest.spec.action == "DENY" &&
      output.deny_manifest.spec.rules[0].from[0].source.notPrincipals == ["cluster.local/ns/istio-ingress/sa/gateway-istio"] &&
      output.deny_manifest.spec.rules[0].to[0].operation.ports == ["15000"]
    )
    error_message = "The admin port must allow ingress and deny other principals."
  }
}

mock_provider "kubernetes" {}

run "shared_ingress_route" {
  command = plan

  module {
    source = "./regional/manifests"
  }

  variables {
    routes = {
      agentgateway-admin = {
        backend_namespace = "agentgateway"
        backend_port      = 15000
        backend_service   = "agentgateway-proxy-admin"
        host              = "agentgateway.example.test"
        path              = "/"
      }
    }
  }

  assert {
    condition = (
      kubernetes_manifest.istio_http_routes["agentgateway-admin"].manifest.spec.hostnames == ["agentgateway.example.test"] &&
      kubernetes_manifest.istio_http_routes["agentgateway-admin"].manifest.spec.rules[0].matches[0].path.value == "/" &&
      kubernetes_manifest.istio_http_routes["agentgateway-admin"].manifest.spec.rules[0].backendRefs[0].name == "agentgateway-proxy-admin" &&
      kubernetes_manifest.istio_http_routes["agentgateway-admin"].manifest.spec.rules[0].backendRefs[0].port == 15000
    )
    error_message = "The Runtime ingress and local admin route must render the same HTTPRoute."
  }
}
