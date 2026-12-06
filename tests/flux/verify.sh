#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
source "${SCRIPT_DIR}/../shared/cluster.sh"
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
kubectl rollout status deployment/flux-web --namespace=flux-system --timeout=120s

permission() {
  local expected="$1" verb="$2" resource="$3" result
  result="$(kubectl auth can-i "${verb}" "${resource}" --namespace=flux-system \
    --as=flux-permission-test@example.invalid --as-group='factory: Flux Operators')" || {
    [ "${result}" = no ] || return 1
  }
  if [ "${result}" != "${expected}" ]; then
    echo "Flux operator permission ${verb} ${resource}: expected ${expected}, received ${result}." >&2
    return 1
  fi
}

permission yes get kustomizations.kustomize.toolkit.fluxcd.io
permission yes reconcile kustomizations.kustomize.toolkit.fluxcd.io
permission yes restart deployments.apps
permission no get secrets
permission no create clusterrolebindings.rbac.authorization.k8s.io
echo "Flux operators have scoped read/action permissions without Secret access or RBAC administration."
