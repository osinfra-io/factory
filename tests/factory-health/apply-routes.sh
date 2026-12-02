#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
source "${SCRIPT_DIR}/../shared/cluster.sh"

assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
existing="$(kubectl get httproute factory-health --namespace=factory-health --ignore-not-found \
  --output='jsonpath={.metadata.name}{"|"}{.metadata.labels.local-gateway-stack-owner}')" || {
  echo "Cannot check ownership of the factory-health HTTPRoute" >&2
  exit 1
}
[ -z "${existing}" ] || [ "${existing}" = "factory-health|${OWNER_VALUE}" ] || {
  echo "Refusing to replace unowned factory-health HTTPRoute" >&2
  exit 1
}
[ -s "${SCRIPT_DIR}/.work/factory-health.tfstate" ] || {
  echo "Run factory-health setup before applying its route." >&2
  exit 1
}
export TF_DATA_DIR="${SCRIPT_DIR}/.work/providers"
tofu -chdir="${SCRIPT_DIR}/deployment" output -json route |
  kubectl apply --filename=-
