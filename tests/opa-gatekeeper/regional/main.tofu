module "opa_gatekeeper" {
  source = "../../../tofu/modules/kubernetes/opa-gatekeeper/regional"

  artifact_registry = "docker.io"
}
