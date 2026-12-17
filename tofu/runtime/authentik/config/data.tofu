data "authentik_brand" "built_in" {
  domain = module.authentik_config.built_in_brand_domain
}

# The following authentik_* and http data sources resolve the IDs of objects an interrupted
# apply created live in authentik without recording them in state. They support the recovery
# imports in import.tofu; remove them together once those imports are no longer needed. The flows
# and the OAuth source are imported by slug literal instead (see import.tofu), because their
# resources read themselves back by slug, not by the pk their data sources resolve; the two
# authentik_flow data sources below are still needed to look up each flow's pk for the flow stage
# binding http queries.

data "authentik_flow" "import_google_authentication" {
  slug = "google-source-authentication"
}

data "authentik_flow" "import_google_enrollment" {
  slug = "google-source-enrollment"
}

data "authentik_group" "import_authentik_admins" {
  name = "factory: Authentik Admins"
}

data "authentik_group" "import_floor_approvers" {
  name = "factory: Floor Approvers"
}

data "authentik_group" "import_kagent_admins" {
  name = "factory: kagent Admins"
}

data "authentik_group" "import_openbao_secret_admins" {
  name = "factory: OpenBao Secret Admins"
}

data "authentik_group" "import_openbao_secret_readers" {
  name = "factory: OpenBao Secret Readers"
}

data "authentik_group" "import_openbao_secret_writers" {
  name = "factory: OpenBao Secret Writers"
}

data "authentik_outpost" "embedded" {
  name = module.authentik_regional_config.embedded_outpost_name
}

data "authentik_policy_expression" "import_google_authentication_sso" {
  name = "google-source-authentication-require-sso"
}

data "authentik_property_mapping_provider_scope" "import_google_proxy" {
  name = "gateway-verified-google-proxy-identity"
}

data "authentik_stage" "default_authentication" {
  name = module.authentik_config.default_authentication_identification_stage_name
}

data "authentik_stage" "import_google_authentication_user_write" {
  name = "google-source-authentication-user-write"
}

data "authentik_stage" "import_google_enrollment_user_login" {
  name = "google-source-enrollment-user-login"
}

data "authentik_stage" "import_google_enrollment_user_write" {
  name = "google-source-enrollment-user-write"
}

# The authentik provider has no data source for OAuth source property mappings, so these two
# are resolved with a direct, authenticated API call using the same bootstrap token.

data "http" "import_google_application_groups" {
  url = "${local.authentik_url}/api/v3/propertymappings/source/oauth/?name=google-source-team-application-groups"

  request_headers = {
    Accept        = "application/json"
    Authorization = "Bearer ${local.authentik_token}"
  }
}

# The authentik provider has no data source for flow stage bindings either; the composite
# target/stage/order filters supported by the flows/bindings list endpoint resolve each one.

data "http" "import_google_authentication_binding" {
  url = "${local.authentik_url}/api/v3/flows/bindings/?target=${data.authentik_flow.import_google_authentication.id}&stage=${data.authentik_stage.import_google_authentication_user_write.id}&order=0"

  request_headers = {
    Accept        = "application/json"
    Authorization = "Bearer ${local.authentik_token}"
  }
}

data "http" "import_google_authentication_login_binding" {
  url = "${local.authentik_url}/api/v3/flows/bindings/?target=${data.authentik_flow.import_google_authentication.id}&stage=${data.authentik_stage.import_google_enrollment_user_login.id}&order=1"

  request_headers = {
    Accept        = "application/json"
    Authorization = "Bearer ${local.authentik_token}"
  }
}

data "http" "import_google_enrollment_binding" {
  url = "${local.authentik_url}/api/v3/flows/bindings/?target=${data.authentik_flow.import_google_enrollment.id}&stage=${data.authentik_stage.import_google_enrollment_user_write.id}&order=0"

  request_headers = {
    Accept        = "application/json"
    Authorization = "Bearer ${local.authentik_token}"
  }
}

data "http" "import_google_enrollment_login_binding" {
  url = "${local.authentik_url}/api/v3/flows/bindings/?target=${data.authentik_flow.import_google_enrollment.id}&stage=${data.authentik_stage.import_google_enrollment_user_login.id}&order=1"

  request_headers = {
    Accept        = "application/json"
    Authorization = "Bearer ${local.authentik_token}"
  }
}

data "http" "import_google_username" {
  url = "${local.authentik_url}/api/v3/propertymappings/source/oauth/?name=google-source-email-as-username"

  request_headers = {
    Accept        = "application/json"
    Authorization = "Bearer ${local.authentik_token}"
  }
}

data "terraform_remote_state" "authentik_global" {
  backend = "gcs"
  config = {
    bucket = var.bucket
    prefix = "runtime"
  }
  workspace = local.terraform_remote_state_authentik_global_workspace
}

data "terraform_remote_state" "istio_global" {
  backend = "gcs"
  config = {
    bucket = var.bucket
    prefix = "runtime"
  }
  workspace = local.terraform_remote_state_istio_global_workspace
}
