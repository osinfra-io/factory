#!/usr/bin/env bash

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/owner.sh"

kubectl() {
  command kubectl --context=docker-desktop "$@"
}

assert_docker_desktop_kind_cluster() {
  local nodes
  local node

  if [ "$(command kubectl config current-context)" != "docker-desktop" ]; then
    echo "Select the docker-desktop Kubernetes context explicitly; scripts never switch contexts." >&2
    return 1
  fi

  nodes="$(kubectl get nodes --output=jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')"
  [ -n "${nodes}" ] || {
    echo "Docker Desktop Kubernetes has no nodes" >&2
    return 1
  }

  while IFS= read -r node; do
    [ -n "${node}" ] || continue
    kubectl wait --for=condition=Ready "node/${node}" --timeout=15s >/dev/null ||
      {
        echo "Kubernetes node ${node} is not Ready" >&2
        return 1
      }

    if [ "$(docker inspect "${node}" --format '{{index .Config.Labels "io.x-k8s.kind.cluster"}}' 2>/dev/null)" != "desktop" ]; then
      echo "Kubernetes node ${node} is not a Docker Desktop Kind node" >&2
      return 1
    fi
  done <<<"${nodes}"
}

assert_local_gateway_stack_owner() {
  local name="${1:-${OWNER_CONFIGMAP}}"
  local namespace="${2:-${OWNER_NAMESPACE}}"
  local expected="${3:-${OWNER_VALUE}}"
  local owner

  owner="$(kubectl get configmap "${name}" --namespace="${namespace}" \
    --output=jsonpath='{.data.owner}' 2>/dev/null)" || {
    echo "Required ownership ConfigMap ${namespace}/${name} is missing" >&2
    return 1
  }

  [ "${owner}" = "${expected}" ] || {
    echo "Ownership ConfigMap ${namespace}/${name} has a different owner" >&2
    return 1
  }
}

require_local_owned_namespace() {
  local namespace="$1" owner
  owner="$(kubectl get namespace "${namespace}" \
    --output='jsonpath={.metadata.labels.local-gateway-stack-owner}')" || {
    echo "Cannot inspect namespace ${namespace}; run the onboarding stage first." >&2
    return 1
  }
  [ "${owner}" = "${OWNER_VALUE}" ] || {
    echo "Namespace ${namespace} is not owned by the local fixture." >&2
    return 1
  }
}

tofu_stage() {
  local stage="$1"
  shift
  local stage_dir="${SCRIPT_DIR}/${stage}"
  local data_dir="${WORK_DIR}/${stage}/terraform-data"

  mkdir -p "${data_dir}"
  TF_DATA_DIR="${data_dir}" tofu -chdir="${stage_dir}" "$@"
}

# expect_status EXPECTED URL [CURL_ARGS...] fails unless the gateway answers URL with EXPECTED.
expect_status() {
  local expected="$1" url="$2" actual
  shift 2
  actual="$(curl --noproxy '*' --connect-timeout 5 --max-time 15 \
    --insecure --silent --show-error --output /dev/null \
    --write-out '%{http_code}' "$@" "${url}")"
  if [ "${actual}" != "${expected}" ]; then
    echo "${url} returned HTTP ${actual}; expected ${expected}." >&2
    exit 1
  fi
}

# wait_for_route_parent NAMESPACE ROUTE PARENT_NAME PARENT_NAMESPACE waits until the
# HTTPRoute is Accepted and ResolvedRefs on that parent.
wait_for_route_parent() {
  local namespace="$1" route="$2" parent_name="$3" parent_namespace="$4" conditions
  for _ in $(seq 1 90); do
    conditions="$(kubectl get httproute "${route}" --namespace="${namespace}" \
      --output=jsonpath="{range .status.parents[*]}{.parentRef.name}{'|'}{.parentRef.namespace}{'|'}{.conditions[?(@.type=='Accepted')].status}{'|'}{.conditions[?(@.type=='ResolvedRefs')].status}{'\\n'}{end}" \
      2>/dev/null | awk -F'|' -v name="${parent_name}" -v ns="${parent_namespace}" -v route_ns="${namespace}" \
      '$1 == name && ($2 == ns || ($2 == "" && ns == route_ns)) { print $3 "|" $4; exit }' || true)"
    if [ "${conditions}" = "True|True" ]; then
      return
    fi
    sleep 2
  done
  kubectl get httproute "${route}" --namespace="${namespace}" --output=yaml >&2 || true
  echo "HTTPRoute ${namespace}/${route} did not become Accepted and ResolvedRefs on ${parent_namespace}/${parent_name}." >&2
  exit 1
}
