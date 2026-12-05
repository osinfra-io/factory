#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly WORK_DIR="${SCRIPT_DIR}/.work"
readonly INIT_FILE="${WORK_DIR}/openbao-init.json"
source "${SCRIPT_DIR}/../shared/cluster.sh"
source "${SCRIPT_DIR}/../shared/state.sh"

fail() {
  echo "OpenBao local setup: $*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "required command '$1' was not found"
}

openbao_status() {
  kubectl exec --namespace=openbao openbao-0 -- bao status -format=json 2>/dev/null || true
}

ensure_authentik_discovery_host_alias() {
  local gateway_ip host_aliases patch pod_gateway_ip

  gateway_ip="$(kubectl get service gateway-istio --namespace=istio-ingress \
    --output=jsonpath='{.spec.clusterIP}')"
  [ -n "${gateway_ip}" ] || fail "the local Istio gateway has no ClusterIP"

  host_aliases="$(
    kubectl get statefulset openbao --namespace=openbao --output=json |
      jq -c --arg ip "${gateway_ip}" '
        [
          (.spec.template.spec.hostAliases // [])[]
          | {
              ip,
              hostnames: [.hostnames[] | select(. != "authentik.localhost")]
            }
          | select(.hostnames | length > 0)
        ] as $preserved
        | if any($preserved[]; .ip == $ip) then
            $preserved
            | map(
                if .ip == $ip then
                  .hostnames = ((.hostnames + ["authentik.localhost"]) | unique)
                else
                  .
                end
              )
          else
            $preserved + [{ip: $ip, hostnames: ["authentik.localhost"]}]
          end
      '
  )"
  patch="$(jq -cn --argjson aliases "${host_aliases}" \
    '{spec:{template:{spec:{hostAliases:$aliases}}}}')"
  kubectl patch statefulset openbao --namespace=openbao \
    --type=merge --patch "${patch}" >/dev/null

  kubectl wait --namespace=openbao pod/openbao-0 \
    --for=jsonpath='{.status.phase}'=Running --timeout=180s
  pod_gateway_ip="$(
    kubectl get pod openbao-0 --namespace=openbao --output=json |
      jq -r '[.spec.hostAliases[]? | select(.hostnames | index("authentik.localhost")) | .ip][0] // ""'
  )"

  if [ "${pod_gateway_ip}" != "${gateway_ip}" ]; then
    kubectl delete pod openbao-0 --namespace=openbao --wait=true --timeout=180s
    for _ in $(seq 1 90); do
      if kubectl get pod openbao-0 --namespace=openbao --ignore-not-found --output=name |
        grep --quiet .; then
        break
      fi
      sleep 2
    done
    kubectl wait --namespace=openbao pod/openbao-0 \
      --for=jsonpath='{.status.phase}'=Running --timeout=180s
  fi
}

# The initial root token and unseal key stay in the ignored .work directory.
bootstrap_openbao() {
  local status

  kubectl wait --namespace=openbao pod/openbao-0 \
    --for=jsonpath='{.status.phase}'=Running --timeout=180s

  for _ in $(seq 1 30); do
    status="$(openbao_status)"
    [ -n "${status}" ] && break
    sleep 2
  done
  [ -n "${status:-}" ] || fail "OpenBao did not answer status requests"

  if [ "$(jq -r '.initialized' <<<"${status}")" = "false" ]; then
    mkdir -p "${WORK_DIR}"
    (
      umask 077
      kubectl exec --namespace=openbao openbao-0 -- \
        bao operator init -key-shares=1 -key-threshold=1 -format=json >"${INIT_FILE}.tmp"
      jq -e '.unseal_keys_b64[0] and .root_token' "${INIT_FILE}.tmp" >/dev/null
      mv "${INIT_FILE}.tmp" "${INIT_FILE}"
    ) || {
      rm -f "${INIT_FILE}.tmp"
      fail "bao operator init did not produce a complete init file"
    }
    status="$(openbao_status)"
  fi

  [ -s "${INIT_FILE}" ] ||
    fail "OpenBao is initialized but ${INIT_FILE} is missing; reset Docker Desktop Kubernetes using the local-testing skill to start fresh"

  if [ "$(jq -r '.sealed' <<<"${status}")" = "true" ]; then
    # Expand the key only inside the container.
    # shellcheck disable=SC2016
    jq -r '.unseal_keys_b64[0]' "${INIT_FILE}" |
      kubectl exec --stdin --namespace=openbao openbao-0 -- sh -c 'read -r key && bao operator unseal "${key}"' >/dev/null
  fi

  for _ in $(seq 1 60); do
    status="$(openbao_status)"
    if [ "$(jq -r '.initialized and (.sealed | not)' <<<"${status}")" = "true" ]; then
      return
    fi
    sleep 2
  done
  fail "OpenBao did not become initialized and unsealed"
}

require_command docker
require_command kubectl
require_command helm
require_command tofu
require_command curl
require_command jq

docker info >/dev/null 2>&1 || fail "Docker daemon is not available"
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
require_local_owned_namespace openbao || fail "run the onboarding stage first"
kubectl get gateway gateway --namespace=istio-ingress >/dev/null 2>&1 ||
  fail "the Istio ingress Gateway must be ready first; run the Istio setup"

mkdir -p "${WORK_DIR}"
tofu_stage regional init \
  -reconfigure \
  -backend-config="path=${WORK_DIR}/regional.tfstate" \
  -input=false
assert_default_workspace regional

if helm status openbao --namespace=openbao >/dev/null 2>&1 &&
  ! state_has regional 'module.openbao.helm_release.openbao'; then
  fail "Helm release 'openbao' exists but is not in regional state; explicitly import/adopt it before setup"
fi
assert_state_or_absent regional 'kubernetes_manifest.openbao' httproute openbao openbao

tofu_stage regional apply -auto-approve -input=false

current_revision="$(kubectl get pod openbao-0 --namespace=openbao \
  --output=jsonpath='{.metadata.labels.controller-revision-hash}')"
update_revision="$(kubectl get statefulset openbao --namespace=openbao \
  --output=jsonpath='{.status.updateRevision}')"
[ -n "${current_revision}" ] && [ -n "${update_revision}" ] ||
  fail "cannot determine the OpenBao pod and StatefulSet revisions"
if [ "${current_revision}" != "${update_revision}" ]; then
  kubectl delete pod openbao-0 --namespace=openbao --wait=true --timeout=180s
  for _ in $(seq 1 90); do
    if kubectl get pod openbao-0 --namespace=openbao --ignore-not-found --output=name |
      grep --quiet .; then
      break
    fi
    sleep 2
  done
  kubectl wait --namespace=openbao pod/openbao-0 \
    --for=jsonpath='{.status.phase}'=Running --timeout=180s
fi

ensure_authentik_discovery_host_alias
bootstrap_openbao
bash "${SCRIPT_DIR}/configure.sh" apply

"${SCRIPT_DIR}/verify.sh"
