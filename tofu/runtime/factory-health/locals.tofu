locals {
  image = "${local.registry}:${var.image_version}"

  # The namespace is created by onboarding so the gateway routes can reference it before this workload exists.
  namespace = "${local.cluster.team}-factory-health"

  registry = "${local.cluster.artifact_registry}/factory-health"

  stage = "factory-health"
}
