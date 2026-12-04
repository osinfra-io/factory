#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FACTORY_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
WORK_DIR="${SCRIPT_DIR}/.work"
readonly SCRIPT_DIR FACTORY_ROOT WORK_DIR

source "${SCRIPT_DIR}/../shared/cluster.sh"

assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
require_local_owned_namespace factory-health
mkdir -p "${WORK_DIR}/providers"
chmod 700 "${WORK_DIR}"

ensure_owned() {
  local kind="$1" name="$2" namespace="$3" existing
  existing="$(kubectl get "${kind}" "${name}" --namespace="${namespace}" --ignore-not-found \
    --output='jsonpath={.metadata.name}{"|"}{.metadata.labels.local-gateway-stack-owner}')" || {
    echo "Cannot check ownership of ${kind} ${namespace}/${name}" >&2
    exit 1
  }
  [ -z "${existing}" ] || [ "${existing}" = "${name}|${OWNER_VALUE}" ] || {
    echo "Refusing to replace unowned ${kind} ${namespace}/${name}" >&2
    exit 1
  }
}

ensure_owned namespace factory-health default
ensure_owned configmap metadata-mock-content factory-health
ensure_owned deployment metadata-mock factory-health
ensure_owned service metadata-mock factory-health
ensure_owned authorizationpolicy metadata-mock-allow-factory-health factory-health
ensure_owned deployment factory-health factory-health
ensure_owned service factory-health factory-health
ensure_owned service factory-health-docker-desktop factory-health
ensure_owned authorizationpolicy factory-health factory-health

context="${FACTORY_HEALTH_CONTEXT:-${FACTORY_ROOT}/workloads/factory-health}"
[ -f "${context}/Dockerfile" ] || { echo "FACTORY_HEALTH_CONTEXT has no Dockerfile" >&2; exit 1; }
docker build --quiet --tag factory-health:local "${context}"
docker save --output "${WORK_DIR}/factory-health.tar" factory-health:local
nodes="$(kubectl get nodes --output=jsonpath='{.items[*].metadata.name}')"
for node in ${nodes}; do
  docker exec -i "${node}" ctr --namespace k8s.io images import - <"${WORK_DIR}/factory-health.tar"
done

kubectl apply --filename="${SCRIPT_DIR}/metadata-mock.yaml"
kubectl rollout status deployment/metadata-mock --namespace=factory-health --timeout=120s
metadata_mock_ip="$(kubectl get service metadata-mock --namespace=factory-health --output=jsonpath='{.spec.clusterIP}')"
[ -n "${metadata_mock_ip}" ] || { echo "Metadata mock has no cluster IP" >&2; exit 1; }

export TF_DATA_DIR="${WORK_DIR}/providers"
tofu -chdir="${SCRIPT_DIR}" init -input=false -reconfigure \
  -backend-config="path=${WORK_DIR}/factory-health.tfstate"
tofu -chdir="${SCRIPT_DIR}" apply -auto-approve -input=false \
  -var="metadata_host_ip=${metadata_mock_ip}"

kubectl rollout restart deployment/factory-health --namespace=factory-health
kubectl rollout status deployment/factory-health --namespace=factory-health --timeout=180s
