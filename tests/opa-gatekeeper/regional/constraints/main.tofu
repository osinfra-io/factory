module "opa_gatekeeper_constraints" {
  source = "../../../../tofu/modules/kubernetes/opa-gatekeeper/regional/constraints"

  # Docker Desktop's kubeadm admin belongs to this group instead of system:masters.
  allowed_groups = ["kubeadm:cluster-admins", "system:masters"]
}
