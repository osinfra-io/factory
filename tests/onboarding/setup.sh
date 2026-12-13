#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly WORK_DIR="${SCRIPT_DIR}/.work"
source "${SCRIPT_DIR}/../shared/cluster.sh"
source "${SCRIPT_DIR}/../shared/state.sh"

for tool in docker kubectl tofu; do
  command -v "${tool}" >/dev/null || { echo "Missing command: ${tool}" >&2; exit 1; }
done
docker info >/dev/null
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
mkdir -p "${WORK_DIR}/terraform-data"

# Like Runtime, the onboarding root has no stage subdirectory.
tofu_stage() {
  shift
  TF_DATA_DIR="${WORK_DIR}/terraform-data" tofu -chdir="${SCRIPT_DIR}" "$@"
}

tofu_stage onboarding init -reconfigure -backend-config="path=${WORK_DIR}/onboarding.tfstate" -input=false
assert_default_workspace onboarding
for namespace in agentgateway authentik backstage cert-manager factory-health gatekeeper-system istio-ingress istio-system openbao; do
  assert_state_or_absent onboarding "module.onboarding.kubernetes_namespace_v1.this[\"${namespace}\"]" \
    namespace "${namespace}" ""
done
tofu_stage onboarding apply -auto-approve -input=false \
  -var-file="${SCRIPT_DIR}/../../tofu/foundation/teams/factory.tfvars"
echo "Local platform namespaces are ready."
