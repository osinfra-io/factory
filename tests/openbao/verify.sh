#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
source "${SCRIPT_DIR}/../shared/cluster.sh"

fail() {
  echo "OpenBao local verification: $*" >&2
  exit 1
}

assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner

wait_for_route_parent openbao openbao gateway istio-ingress

kubectl wait pod/openbao-0 --namespace=openbao --for=condition=Ready --timeout=180s
kubectl rollout status deployment/openbao-agent-injector --namespace=openbao --timeout=180s

pods="$(
  kubectl get pods --namespace=openbao \
    --output=jsonpath='{.items[*].metadata.name}'
)"
[ -n "${pods}" ] || fail "OpenBao pods were not found"
for pod in ${pods}; do
  kubectl wait --namespace=openbao "pod/${pod}" \
    --for=jsonpath='{.metadata.annotations.ambient\.istio\.io/redirection}'=enabled \
    --timeout=120s
  if kubectl get pod "${pod}" --namespace=openbao \
    --output=jsonpath='{.spec.containers[*].name} {.spec.initContainers[*].name}' |
    grep --quiet --word-regexp istio-proxy; then
    fail "OpenBao pod ${pod} unexpectedly has an Istio sidecar"
  fi
done

# /v1/sys/health is 200 only for an initialized, unsealed, active node.
expect_status 200 https://openbao.localhost/v1/sys/health
expect_status 200 https://openbao.localhost/ui/
expect_status 403 https://openbao.localhost/v1/sys/mounts
expect_status 403 https://openbao.localhost/v1/sys/mounts \
  --header 'X-Vault-Token: forged'

go run -C "${SCRIPT_DIR}/.." ./cmd/verify-openbao "${SCRIPT_DIR}/.work"

echo "OpenBao automated checks passed. Google-backed authentik UI and CLI sign-in remains a manual browser check."
