# The built-in brand ships as the default; managing it lets the osinfra.io brand take over.
import {
  id = data.authentik_brand.built_in.id
  to = module.authentik_config.authentik_brand.built_in
}

# The embedded outpost ships with authentik and serves forward-auth from the regional server pods.
import {
  id = data.authentik_outpost.embedded.id
  to = module.authentik_regional_config.authentik_outpost.embedded
}

# The default authentication flow's identification stage is built into every authentik instance.
import {
  id = data.authentik_stage.default_authentication.id
  to = module.authentik_config.authentik_stage_identification.default_authentication
}

# Recovery imports: an earlier authentik-config-sandbox apply was interrupted after creating
# these objects live in authentik but before Terraform recorded them in state. Remove this
# block, and the matching data sources in data.tofu and the http provider in providers.tofu,
# once a plan shows no remaining changes for these resources.

import {
  id = "google-source-authentication"
  to = module.authentik_config.authentik_flow.google_authentication
}

import {
  id = "google-source-enrollment"
  to = module.authentik_config.authentik_flow.google_enrollment
}

import {
  id = data.authentik_group.import_authentik_admins.id
  to = module.authentik_config.authentik_group.application["factory/authentik-admins"]
}

import {
  id = data.authentik_group.import_floor_approvers.id
  to = module.authentik_config.authentik_group.application["factory/floor-approvers"]
}

import {
  id = data.authentik_group.import_kagent_admins.id
  to = module.authentik_config.authentik_group.application["factory/kagent-admins"]
}

import {
  id = data.authentik_group.import_openbao_secret_admins.id
  to = module.authentik_config.authentik_group.application["factory/openbao-secret-admins"]
}

import {
  id = data.authentik_group.import_openbao_secret_readers.id
  to = module.authentik_config.authentik_group.application["factory/openbao-secret-readers"]
}

import {
  id = data.authentik_group.import_openbao_secret_writers.id
  to = module.authentik_config.authentik_group.application["factory/openbao-secret-writers"]
}

import {
  id = data.authentik_policy_expression.import_google_authentication_sso.id
  to = module.authentik_config.authentik_policy_expression.google_authentication_sso
}

import {
  id = data.authentik_property_mapping_provider_scope.import_google_proxy.id
  to = module.authentik_config.authentik_property_mapping_provider_scope.google_proxy
}

import {
  id = jsondecode(data.http.import_google_application_groups.response_body).results[0].pk
  to = module.authentik_config.authentik_property_mapping_source_oauth.google_application_groups
}

import {
  id = jsondecode(data.http.import_google_username.response_body).results[0].pk
  to = module.authentik_config.authentik_property_mapping_source_oauth.google_username
}

import {
  id = data.authentik_stage.import_google_enrollment_user_login.id
  to = module.authentik_config.authentik_stage_user_login.google_enrollment
}

import {
  id = data.authentik_stage.import_google_authentication_user_write.id
  to = module.authentik_config.authentik_stage_user_write.google_authentication
}

import {
  id = data.authentik_stage.import_google_enrollment_user_write.id
  to = module.authentik_config.authentik_stage_user_write.google_enrollment
}

import {
  id = "google"
  to = module.authentik_config.authentik_source_oauth.google
}

import {
  id = jsondecode(data.http.import_google_authentication_binding.response_body).results[0].pk
  to = module.authentik_config.authentik_flow_stage_binding.google_authentication
}

import {
  id = jsondecode(data.http.import_google_authentication_login_binding.response_body).results[0].pk
  to = module.authentik_config.authentik_flow_stage_binding.google_authentication_login
}

import {
  id = jsondecode(data.http.import_google_enrollment_binding.response_body).results[0].pk
  to = module.authentik_config.authentik_flow_stage_binding.google_enrollment
}

import {
  id = jsondecode(data.http.import_google_enrollment_login_binding.response_body).results[0].pk
  to = module.authentik_config.authentik_flow_stage_binding.google_enrollment_login
}
