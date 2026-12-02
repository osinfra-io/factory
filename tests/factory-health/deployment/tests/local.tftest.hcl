mock_provider "kubernetes" {}

variables {
  metadata_host_ip = "10.0.0.5"
}

run "team_route" {
  command = plan

  assert {
    condition     = output.route.spec.rules[0].matches[0].path.value == "/factory-health" && output.route.spec.rules[0].backendRefs[0].name == "factory-health" && output.route.spec.rules[0].backendRefs[0].port == 8080
    error_message = "The local route must use the Factory team's workload route and service."
  }
}
