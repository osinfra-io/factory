mock_provider "helm" {}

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
    controller_postrender = {
      args        = ["/path/to/add-cloud-sql-proxy.sh"]
      binary_path = "bash"
    }
    labels              = { "app.kubernetes.io/part-of" = "factory" }
    llm_base_url        = "http://agentgateway-proxy.agentgateway.svc.cluster.local/v1"
    namespace           = "kagent"
    substrate_namespace = "ate-system"
  }

  assert {
    condition     = helm_release.kagent.postrender.binary_path == "bash"
    error_message = "kagent must apply the caller's Cloud SQL Auth Proxy postrender."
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

run "oauth2_disabled_by_default" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    namespace           = "kagent"
    substrate_namespace = "ate-system"
  }

  assert {
    condition     = yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].enabled == false
    error_message = "kagent's oauth2-proxy must stay disabled unless explicitly enabled."
  }

  assert {
    condition     = yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].extraArgs == {}
    error_message = "kagent must not restrict sign-in to a group when OAuth2 is disabled."
  }
}

run "oauth2_enabled_configures_proxy" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    namespace            = "kagent"
    oauth2_admin_group   = "factory: kagent Admins"
    oauth2_base_url      = "https://kagent.example.com"
    oauth2_client_id     = "kagent-client"
    oauth2_client_secret = "kagent-secret"
    oauth2_enabled       = true
    oauth2_issuer_url    = "https://authentik.example.com/application/o/kagent/"
    substrate_namespace  = "ate-system"
  }

  assert {
    condition = (
      yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].config.clientID == var.oauth2_client_id &&
      yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].config.clientSecret == var.oauth2_client_secret
    )
    error_message = "kagent's oauth2-proxy must use the configured OIDC client credentials."
  }

  assert {
    condition = (
      [for env in yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].extraEnv : env.value if env.name == "OIDC_ISSUER_URL"][0] == var.oauth2_issuer_url &&
      [for env in yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].extraEnv : env.value if env.name == "OIDC_REDIRECT_URL"][0] == "${var.oauth2_base_url}/oauth2/callback" &&
      [for env in yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].extraEnv : env.value if env.name == "UPSTREAM_URL"][0] == "http://kagent-ui:8080"
    )
    error_message = "kagent's oauth2-proxy must point at the configured issuer, redirect to its own callback, and keep the chart's upstream UI service."
  }

  assert {
    condition     = yamldecode(helm_release.kagent.values[0])["oauth2-proxy"].extraArgs["allowed-group"] == var.oauth2_admin_group
    error_message = "kagent must restrict sign-in to the configured admin group."
  }

  assert {
    condition     = yamldecode(helm_release.kagent.values[0]).ui.externalUrl == var.oauth2_base_url
    error_message = "kagent's UI must advertise its public base URL so share links are clickable."
  }
}

run "oauth2_enabled_requires_all_settings" {
  command = plan

  module {
    source = "./regional"
  }

  variables {
    namespace            = "kagent"
    oauth2_client_id     = "kagent-client"
    oauth2_client_secret = "kagent-secret"
    oauth2_enabled       = true
    substrate_namespace  = "ate-system"
  }

  expect_failures = [var.oauth2_enabled]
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
