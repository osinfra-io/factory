#!/usr/bin/env bash

set -euo pipefail

HEALTH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HEALTH_DIR
source "${HEALTH_DIR}/../istio/lib.sh"

require_local_tools
require_docker_desktop
require_owner
kube rollout status deployment/factory-health --namespace=factory-health --timeout=180s

for app in factory-health metadata-mock; do
  pods="$(kube get pods --namespace=factory-health --selector="app=${app}" \
    --output=jsonpath='{.items[*].metadata.name}')"
  [ -n "${pods}" ] || die "No pods found for ${app}"
  for pod in ${pods}; do
    kube wait --namespace=factory-health "pod/${pod}" \
      --for=jsonpath='{.metadata.annotations.ambient\.istio\.io/redirection}'=enabled \
      --timeout=120s
    containers="$(kube get pod "${pod}" --namespace=factory-health \
      --output=jsonpath='{.spec.containers[*].name} {.spec.initContainers[*].name}')"
    [[ " ${containers} " != *" istio-proxy "* ]] ||
      die "Pod ${pod} has an injected istio-proxy; this fixture must use ambient mode only"
  done
done

conditions="$(route_parent_conditions factory-health factory-health gateway istio-ingress)"
[ "${conditions}" = "True|True" ] ||
  die "HTTPRoute factory-health/factory-health is not Accepted and ResolvedRefs on istio-ingress/gateway"

response_headers="${HEALTH_DIR}/.work/response-headers"
for path in /factory-health/health /factory-health/metadata/cluster-name; do
  status="$(curl --noproxy '*' --connect-timeout 5 --max-time 15 --insecure \
    --silent --show-error --dump-header "${response_headers}" \
    --output /dev/null --write-out '%{http_code}' "https://dev.localhost${path}")"
  [ "${status}" = "200" ] || die "Expected 200 for dev.localhost${path}, got ${status}"
  if grep -qi '^location:[[:space:]]*[^[:space:]]' "${response_headers}"; then
    die "Public diagnostic dev.localhost${path} unexpectedly returned a Location header"
  fi
done

url=https://dev.localhost/factory-health/auth
status="$(curl --noproxy '*' --connect-timeout 5 --max-time 15 --insecure --silent --show-error \
  --dump-header "${response_headers}" --output /dev/null --write-out '%{http_code}' "${url}")"
location="$(grep -i '^location:' "${response_headers}" | tail -1 | tr -d '\r' | cut -d ' ' -f2-)"
[ "${status}" = "302" ] || die "Expected 302 for protected URL ${url}, got ${status}"
[[ "${location}" == https://authentik.localhost/application/o/authorize/* ]] ||
  die "Protected URL ${url} did not redirect to authentik"
echo "factory-health checks passed. Complete Google sign-in manually at ${url}."
