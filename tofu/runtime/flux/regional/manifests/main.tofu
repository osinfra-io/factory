# This Flux instance is this Runtime cluster's own GitOps controller, independent of the Floor's
# Flux on docker-desktop. Workload sync content is still being designed, so it tracks a placeholder,
# resource-free Kustomization path; see docusaurus/docs/architecture/runtime.md.
module "flux_manifests" {
  source = "../../../../modules/kubernetes/flux/regional/manifests"

  for_each = local.instances

  namespace = "flux-system"
  sync_path = var.sync_path
  sync_ref  = var.sync_ref
  sync_url  = var.sync_url
}
