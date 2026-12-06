mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "local" {}

run "default_regional" {
  command = apply

  module {
    source = "./tests/fixtures/default/regional"
  }
}

run "regional_helm_values" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    labels              = { "app.kubernetes.io/part-of" = "factory" }
    llm_base_url        = "http://agentgateway-proxy.agentgateway.svc.cluster.local/v1"
    namespace           = "kagent"
    substrate_namespace = "ate-system"
  }

  assert {
    condition     = helm_release.kagent.postrender == null && kubernetes_network_policy_v1.ui == null
    error_message = "OIDC-disabled callers must retain their existing unwrapped UI and networking."
  }

  assert {
    condition = (
      yamldecode(helm_release.kagent.values[0]).config.substrate.apiEndpoint == "dns:///api.ate-system.svc:443" &&
      yamldecode(helm_release.kagent.values[0]).controller.substrateClientCertificate.enabled &&
      yamldecode(helm_release.kagent.values[0]).substrateWorkerPool.create &&
      yamldecode(helm_release.kagent.values[0]).substrateWorkerPool.workerImage == "${var.worker_image_repository}:v${var.substrate_version}"
    )
    error_message = "kagent must connect to Agent Substrate with a client certificate and use the matching worker image."
  }

  assert {
    condition     = yamldecode(helm_release.kagent.values[0]).providers.openAI.config.baseUrl == var.llm_base_url
    error_message = "kagent must use the supplied gateway for model requests."
  }

  assert {
    condition     = yamldecode(helm_release.kagent.values[0]).podLabels == var.labels
    error_message = "kagent must apply only the caller's labels to its pods."
  }

  assert {
    condition = (
      yamldecode(helm_release.kagent.values[0]).database.postgres.ownerConnectionStringSecretRef.name == var.postgres_owner_secret_name &&
      yamldecode(helm_release.kagent.values[0]).database.postgres.readWriteConnectionStringSecretRef.name == var.postgres_read_write_secret_name
    )
    error_message = "kagent must use the existing PostgreSQL connection Secrets."
  }
}

run "fractional_worker_replicas_rejected" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    namespace            = "kagent"
    substrate_namespace  = "ate-system"
    worker_pool_replicas = 1.5
  }

  expect_failures = [var.worker_pool_replicas]
}

run "oidc_https" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    namespace           = "kagent"
    oidc_enabled        = true
    substrate_namespace = "ate-system"
    oidc = {
      allowed_group = "factory: kagent Admins"
      client_id     = "kagent"
      client_secret = "test-client-secret"
      cookie_secret = "01234567890123456789012345678901"
      hostname      = "kagent.example.com"
      issuer_url    = "https://authentik.example.com/application/o/kagent/"
    }
  }

  assert {
    condition = (
      yamldecode(helm_release.kagent.values[0]).config.server.auth.mode == "trusted-proxy" &&
      yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].extraArgs.upstream == "https://kagent-ui.kagent.svc:8443" &&
      yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].extraArgs["skip-jwt-bearer-tokens"] == false &&
      strcontains(yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].config.configFile, "factory: kagent Admins")
    )
    error_message = "The supported proxy must enforce the group allowlist and use verified HTTPS to the UI without JWT bypass."
  }
}
