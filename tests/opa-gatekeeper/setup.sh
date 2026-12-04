#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly WORK_DIR="${SCRIPT_DIR}/.work"
source "${SCRIPT_DIR}/../shared/cluster.sh"
source "${SCRIPT_DIR}/../shared/state.sh"

fail() {
  echo "OPA Gatekeeper local setup: $*" >&2
  exit 1
}

for tool in docker kubectl helm tofu; do
  command -v "${tool}" >/dev/null || fail "required command '${tool}' was not found"
done
docker info >/dev/null
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
require_local_owned_namespace gatekeeper-system
[ "$(kubectl get namespace gatekeeper-system \
  --output='jsonpath={.metadata.labels.admission\.gatekeeper\.sh/ignore}')" = "no-self-managing" ] ||
  fail "gatekeeper-system is missing its onboarding admission-exclusion label"
kubectl get crd certificates.cert-manager.io >/dev/null ||
  fail "cert-manager must be installed before Gatekeeper"
mkdir -p "${WORK_DIR}"

tofu_stage regional init -reconfigure -backend-config="path=${WORK_DIR}/regional.tfstate" -input=false
assert_default_workspace regional
assert_helm_state_or_absent regional module.opa_gatekeeper.helm_release.gatekeeper gatekeeper gatekeeper-system
assert_state_or_absent regional module.opa_gatekeeper.kubernetes_manifest.opa_gatekeeper_selfsigned_issuer issuer selfsigned gatekeeper-system
assert_state_or_absent regional module.opa_gatekeeper.kubernetes_manifest.opa_gatekeeper_ca_issuer issuer gatekeeper-ca gatekeeper-system
assert_state_or_absent regional module.opa_gatekeeper.kubernetes_manifest.opa_gatekeeper_ca_certificate certificate gatekeeper-ca gatekeeper-system
assert_state_or_absent regional module.opa_gatekeeper.kubernetes_manifest.opa_gatekeeper_server_cert certificate gatekeeper-webhook-server-cert gatekeeper-system
tofu_stage regional apply -auto-approve -input=false
kubectl wait --for=condition=Established crd/constrainttemplates.templates.gatekeeper.sh --timeout=120s
kubectl rollout status deployment/gatekeeper-controller-manager --namespace=gatekeeper-system --timeout=180s

tofu_stage regional/templates init -reconfigure \
  -backend-config="path=${WORK_DIR}/regional/templates.tfstate" -input=false
assert_default_workspace regional/templates
assert_state_or_absent regional/templates module.opa_gatekeeper_templates.kubernetes_manifest.block_ingress_constraint_template constrainttemplate k8sblockingress ""
assert_state_or_absent regional/templates module.opa_gatekeeper_templates.kubernetes_manifest.protect_gateway_auth_constraint_template constrainttemplate k8sprotectgatewayauth ""
tofu_stage regional/templates apply -auto-approve -input=false
# Gatekeeper creates each constraint CRD asynchronously from its template.
kubectl wait --for=jsonpath='{.status.created}'=true \
  constrainttemplate/k8sblockingress \
  constrainttemplate/k8sprotectgatewayauth --timeout=180s
kubectl wait --for=condition=Established \
  crd/k8sblockingress.constraints.gatekeeper.sh \
  crd/k8sprotectgatewayauth.constraints.gatekeeper.sh --timeout=180s

tofu_stage regional/constraints init -reconfigure \
  -backend-config="path=${WORK_DIR}/regional/constraints.tfstate" -input=false
assert_default_workspace regional/constraints
assert_state_or_absent regional/constraints module.opa_gatekeeper_constraints.kubernetes_manifest.block_ingress_constraint k8sblockingress block-ingress ""
assert_state_or_absent regional/constraints module.opa_gatekeeper_constraints.kubernetes_manifest.protect_gateway_auth_constraint k8sprotectgatewayauth protect-gateway-auth ""
tofu_stage regional/constraints apply -auto-approve -input=false

echo "OPA Gatekeeper and its Runtime constraints are ready."
