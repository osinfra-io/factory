mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      email = "openbao-kms@factory-sandbox.iam.gserviceaccount.com"
      name  = "projects/factory-sandbox/serviceAccounts/openbao-kms@factory-sandbox.iam.gserviceaccount.com"
    }
  }
}
mock_provider "google-beta" {}
mock_provider "terraform" {}

variables {
  bucket = "fixture-state"
}

override_data {
  target = data.terraform_remote_state.assembly
  values = {
    outputs = {
      public_dns = {
        dns_name = "sb.osinfra.io."
      }
      shared_vpc = {
        host_project_id = "shared-vpc"
      }
      team_dns = {
        factory = {
          dns_name = "factory.sb.osinfra.io."
          name     = "factory-sandbox"
        }
      }
      workload_projects = {
        factory = {
          id = "factory-sandbox"
        }
      }
    }
  }
}

run "backstage_method_enforcement_exception" {
  command = plan

  assert {
    condition = (
      contains(local.cloud_armor_method_enforcement_exceptions, {
        hostname       = "backstage.factory.sb.osinfra.io"
        hostname_regex = ""
        methods        = ["DELETE", "PATCH", "PUT"]
        path_prefix    = "/api/"
      }) &&
      strcontains(local.cloud_armor_waf_rule_expressions["methodenforcement-v33-stable"], "request.path.startsWith(\"/api/\")") &&
      strcontains(local.cloud_armor_waf_rule_expressions["methodenforcement-v33-stable"], jsonencode("^backstage\\.factory\\.sb\\.osinfra\\.io$")) &&
      strcontains(local.cloud_armor_waf_rule_expressions["methodenforcement-v33-stable"], "^DELETE$|^PATCH$|^PUT$") &&
      anytrue([
        for rule in google_compute_security_policy.shared_ingress.rule :
        rule.priority == 10050 && one(one(rule.match).expr).expression == local.cloud_armor_waf_rule_expressions["methodenforcement-v33-stable"]
      ]) &&
      local.cloud_armor_waf_rule_expressions["sqli-v33-stable"] == "evaluatePreconfiguredWaf('sqli-v33-stable', {'sensitivity': 1})" &&
      local.cloud_armor_waf_rule_expressions["xss-v33-stable"] == "evaluatePreconfiguredWaf('xss-v33-stable', {'sensitivity': 1})"
    )
    error_message = "Only Backstage API write methods should bypass method enforcement; other WAF checks must remain enabled."
  }

  assert {
    condition = length(regexall(
      "(?:has|matches|startsWith|evaluatePreconfiguredWaf)\\(",
      local.cloud_armor_waf_rule_expressions["methodenforcement-v33-stable"]
    )) <= 10
    error_message = "Cloud Armor rejects a rule's CEL match expression once it exceeds 10 function calls (has, matches, startsWith, evaluatePreconfiguredWaf, etc.); the method enforcement exception must stay within that limit as scopes are added."
  }
}
