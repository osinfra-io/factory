#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly WORK_DIR="${SCRIPT_DIR}/.work"
source "${SCRIPT_DIR}/../shared/cluster.sh"
source "${SCRIPT_DIR}/../shared/state.sh"

fail() {
  echo "agentgateway local setup: $*" >&2
  exit 1
}

for command_name in docker kubectl helm tofu; do
  command -v "${command_name}" >/dev/null 2>&1 || fail "required command '${command_name}' was not found"
done

docker info >/dev/null 2>&1 || fail "Docker daemon is not available"
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
require_local_owned_namespace agentgateway || fail "run the onboarding stage first"
kubectl get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1 ||
  fail "Gateway API CRDs are missing; deploy the local Istio/Gateway API stage first"

mkdir -p "${WORK_DIR}"
for stage in regional regional/manifests; do
  tofu_stage "${stage}" init \
    -reconfigure \
    -backend-config="path=${WORK_DIR}/${stage}.tfstate" \
    -input=false
done

assert_helm_state_or_absent regional 'module.agentgateway.helm_release.agentgateway' agentgateway agentgateway
assert_helm_state_or_absent regional 'module.agentgateway.helm_release.agentgateway_crds' agentgateway-crds agentgateway
assert_state_or_absent regional 'module.agentgateway.kubernetes_manifest.agentgateway' \
  gateway agentgateway-proxy agentgateway
tofu_stage regional apply -auto-approve -input=false

kubectl wait --for=condition=Established \
  crd/agentgatewayparameters.agentgateway.dev --timeout=120s
assert_state_or_absent regional/manifests \
  'module.agentgateway_manifests.kubernetes_manifest.agentgateway_parameters' \
  agentgatewayparameters agentgateway-proxy agentgateway
tofu_stage regional/manifests apply -auto-approve -input=false
