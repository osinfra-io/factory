locals {
  app_labels = {
    app                       = "backstage-ingress"
    local-gateway-stack-owner = "osinfra-local-gateway-stack"
  }

  backstage_env = {
    AUTH_OIDC_CLIENT_ID                 = var.authentik_client_id
    AUTH_OIDC_CLIENT_SECRET             = var.authentik_client_secret
    AUTH_OIDC_METADATA_URL              = "${var.authentik_issuer_url}.well-known/openid-configuration"
    AUTH_SESSION_SECRET                 = "local-disposable-backstage-session-secret"
    BACKSTAGE_BASE_URL                  = "https://backstage.localhost:8443"
    BACKSTAGE_GITHUB_SCAFFOLDER_ENABLED = "false"
    GITHUB_APP_CLIENT_ID                = var.teams.factory.backstage.github_apps.sandbox.client_id
    GITHUB_APP_CLIENT_SECRET            = var.github_app_client_secret
    GITHUB_APP_ID                       = var.teams.factory.backstage.github_apps.sandbox.id
    GITHUB_APP_PRIVATE_KEY              = var.github_app_private_key
    GITHUB_APP_WEBHOOK_SECRET           = var.github_app_webhook_secret
    POSTGRES_HOST                       = "backstage-postgres.backstage.svc.cluster.local"
    POSTGRES_PASSWORD                   = "local-fixture"
    POSTGRES_PORT                       = "5432"
    POSTGRES_USER                       = "postgres"
  }

  nginx_config = <<-EOT
    server {
      listen 8443 ssl;
      server_name backstage.localhost;
      ssl_certificate /tls/tls.crt;
      ssl_certificate_key /tls/tls.key;
      location / {
        proxy_pass http://backstage:7007;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header X-Forwarded-Port 8443;
      }
    }
  EOT

  postgres_labels = {
    app                       = "backstage-postgres"
    local-gateway-stack-owner = "osinfra-local-gateway-stack"
  }
}
