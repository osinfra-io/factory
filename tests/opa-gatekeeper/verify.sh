#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
source "${SCRIPT_DIR}/../shared/cluster.sh"

assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
kubectl rollout status deployment/gatekeeper-controller-manager --namespace=gatekeeper-system --timeout=120s
kubectl get k8sprotectgatewayauth protect-gateway-auth >/dev/null

ingress() {
  kubectl create --dry-run=server --namespace="$1" --filename=- <<'YAML'
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: factory-policy-probe
spec:
  defaultBackend:
    service:
      name: factory-policy-probe
      port:
        number: 80
YAML
}

denied=false
for _ in $(seq 1 60); do
  if result="$(ingress default 2>&1)"; then
    sleep 2
  elif [[ "${result}" == *"Ingress resources are not allowed. Use Istio Gateway instead"* ]]; then
    denied=true
    break
  else
    echo "Unexpected admission failure: ${result}" >&2
    exit 1
  fi
done
[ "${denied}" = true ] || {
  echo "Gatekeeper did not deny the ingress probe." >&2
  exit 1
}
ingress istio-ingress >/dev/null
echo "Gatekeeper denied an ingress and allowed the excluded namespace."
