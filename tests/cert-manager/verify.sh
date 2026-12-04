#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
source "${SCRIPT_DIR}/../shared/cluster.sh"

assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
kubectl wait --for=condition=Ready certificate/istio-ca --namespace=istio-system --timeout=120s
kubectl rollout status deployment/cert-manager-istio-csr --namespace=cert-manager --timeout=120s
kubectl get secret istio-ca --namespace=istio-system \
  --output='jsonpath={.data.tls\.crt}' |
  base64 --decode |
  openssl verify -CAfile "${SCRIPT_DIR}/.work/root.crt"
kubectl get configmap istio-ca-root-cert --namespace=istio-system >/dev/null
echo "cert-manager issued the Istio CA certificate."
