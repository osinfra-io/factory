#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${SCRIPT_DIR}/.work"
readonly SCRIPT_DIR WORK_DIR
source "${SCRIPT_DIR}/../shared/cluster.sh"

assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
require_local_owned_namespace backstage
kubectl rollout status statefulset/backstage-postgres --namespace=backstage --timeout=180s
kubectl rollout status deployment/backstage --namespace=backstage --timeout=180s
kubectl rollout status deployment/backstage-ingress --namespace=backstage --timeout=180s

mesh="$(kubectl get namespace backstage --output='jsonpath={.metadata.labels.istio\.io/dataplane-mode}')"
[ "${mesh}" != "ambient" ] || { echo "Backstage must not be enrolled in ambient mesh." >&2; exit 1; }
kubectl port-forward --namespace=backstage --address=127.0.0.1 service/backstage-ingress 8443:8443 \
  >"${WORK_DIR}/port-forward.log" 2>&1 &
forward_pid=$!
trap 'kill "${forward_pid}" 2>/dev/null || true; wait "${forward_pid}" 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do
  if ! kill -0 "${forward_pid}" 2>/dev/null; then
    echo "Backstage port-forward failed; inspect ${WORK_DIR}/port-forward.log." >&2
    exit 1
  fi
  if curl --noproxy '*' --cacert "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
    --fail --silent --show-error --connect-timeout 2 --max-time 5 \
    https://backstage.localhost:8443/.backstage/health/v1/readiness >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

curl --noproxy '*' --cacert "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
  --fail --silent --show-error https://backstage.localhost:8443/.backstage/health/v1/readiness >/dev/null
status="$(curl --noproxy '*' --cacert "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
  --silent --show-error --output /dev/null --write-out '%{http_code}' \
  https://backstage.localhost:8443/api/catalog/entities)"
[ "${status}" = "401" ] || { echo "Expected anonymous catalog access to return 401; got ${status}." >&2; exit 1; }
echo "Backstage local checks passed. Browser sign-in remains a separate manual check."
