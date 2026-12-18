# Output Values
# https://opentofu.org/docs/language/values/outputs

output "application_groups" {
  description = "Managed authentik application groups keyed by stable identifiers, including any explicitly selected superuser groups"
  value       = authentik_group.application
}

output "authentication_policy_blueprints" {
  description = "Blueprint definitions for authentik policy bindings affected by the 2026.11 target ID regression"
  value       = local.authentication_policy_blueprints
}

output "authentication_stage_policies" {
  description = "Built-in expression policy discovery names keyed by authentication stage"
  value       = local.authentication_stage_policies
}

output "authentication_stages" {
  description = "Built-in stage discovery names and binding order keyed by authentication stage"
  value       = local.authentication_stages
}

output "backstage_client_id" {
  description = "The OAuth2 client ID for Backstage, or null when its OIDC application is disabled"
  value       = local.backstage_client_id_output
}

output "backstage_client_secret" {
  description = "The sensitive OAuth2 client secret for Backstage, or null when its OIDC application is disabled"
  sensitive   = true
  value       = local.backstage_client_secret_output
}

output "backstage_issuer_url" {
  description = "The provider-specific authentik OIDC issuer URL for Backstage, or null when its OIDC application is disabled"
  value       = local.backstage_issuer_url
}

output "blueprint_apply_script" {
  description = "Path to the helper that synchronously applies an authentik blueprint"
  value       = "${path.module}/scripts/apply_blueprint.go"
}

output "brand" {
  description = "Managed authentication brand, or null when branding is not configured"
  value       = local.brand_output
}

output "browser_group_policy_bindings" {
  description = "The effective per-host authentik browser authorization group bindings configured for this module"
  value       = var.browser_group_policy_bindings
}

output "browser_policy_bindings" {
  description = "The combined authentik expression policy bindings keyed by browser host identity"
  value       = authentik_policy_binding.browser_access
}

output "built_in_brand_domain" {
  description = "Domain of the built-in authentik brand that callers import"
  value       = local.built_in_brand_domain
}

output "cli_exchange_client_ids" {
  description = "Client IDs of the proxy providers that accept Factory CLI tokens, keyed by browser binding key; the CLI exchanges its login token for one issued to the client"
  value       = local.cli_exchange_client_ids
}

output "cli_issuer_url" {
  description = "OIDC issuer URL of the Factory CLI provider, or null when the CLI provider is not enabled"
  value       = local.cli_issuer_url
}

output "default_authentication_identification_stage_name" {
  description = "The name of the built-in default authentication flow's identification stage, used by the root module's import block to bring it under management"
  value       = local.default_authentication_identification_stage_name
}

output "default_authentication_source_uuids" {
  description = "The source UUIDs assigned to the default authentication identification stage when Google OAuth is enabled"
  value       = local.default_authentication_source_uuids
}

output "default_authentication_stage_managed" {
  description = "Whether the shared default authentication identification stage remains under management"
  value       = local.default_authentication_stage_managed
}

output "default_authentication_stage_settings" {
  description = "Identification settings shared by the default and custom authentication flows"
  value       = var.default_authentication_stage_settings
}

output "flow" {
  description = "Managed custom authentication flow, or null when branding is not configured"
  value       = local.flow_output
}

output "flux_client_id" {
  description = "The OAuth2 client ID for the Flux Web UI, or null when its OIDC application is disabled"
  value       = local.flux_client_id_output
}

output "flux_client_secret" {
  description = "The sensitive OAuth2 client secret for the Flux Web UI, or null when its OIDC application is disabled"
  sensitive   = true
  value       = local.flux_client_secret_output
}

output "flux_issuer_url" {
  description = "The provider-specific authentik OIDC issuer URL for Flux, or null when its OIDC application is disabled"
  value       = local.flux_issuer_url
}

output "kagent_client_id" {
  description = "The OAuth2 client ID for the kagent UI, or null when its OIDC application is disabled"
  value       = local.kagent_client_id_output
}

output "kagent_client_secret" {
  description = "The sensitive OAuth2 client secret for the kagent UI, or null when its OIDC application is disabled"
  sensitive   = true
  value       = local.kagent_client_secret_output
}

output "kagent_issuer_url" {
  description = "The provider-specific authentik OIDC issuer URL for kagent, or null when its OIDC application is disabled"
  value       = local.kagent_issuer_url
}

output "google_authentication_user_write_stages" {
  description = "Google-only stages updating existing source users without creating accounts"
  value       = local.google_authentication_user_write_stages
}

output "google_oauth_source_enabled" {
  description = "Whether the optional Google authentik source was created (true when both OAuth credential inputs are set)"
  value       = local.google_oauth_enabled
}

output "issuer_url" {
  description = "The authentik OIDC issuer URL for the gateway application"
  value       = local.issuer_url
}

output "jwks_uri" {
  description = "The authentik OIDC JWKS URI for the gateway application"
  value       = local.jwks_uri
}

output "openbao_client_id" {
  description = "The OAuth2 client ID for OpenBao, or null when its OIDC application is disabled"
  value       = local.openbao_client_id_output
}

output "openbao_client_secret" {
  description = "The sensitive OAuth2 client secret for OpenBao, or null when its OIDC application is disabled"
  sensitive   = true
  value       = local.openbao_client_secret_output
}

output "openbao_issuer_url" {
  description = "The provider-specific authentik OIDC issuer URL for OpenBao, or null when its OIDC application is disabled"
  value       = local.openbao_issuer_url
}

output "pending_application_members" {
  description = "Declared members awaiting a verified Google sign-in; no accounts or passwords are pre-provisioned"
  value       = local.pending_application_members
}

output "policy_bindings" {
  description = "Conditional authentication policy binding definitions keyed by stage"
  value       = local.authentication_stage_policy_bindings
}

output "proxy_provider_ids" {
  description = "IDs of managed proxy providers for assignment to the regional embedded outpost"
  value       = local.proxy_provider_ids
}

output "stage_bindings" {
  description = "Authentication stage bindings keyed by stage"
  value       = authentik_flow_stage_binding.authentication_stages
}
