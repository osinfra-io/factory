#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

require_local_tools
require_docker_desktop
require_owner

go run -C "${LOCAL_DIR}/.." ./cmd/verify-auth-filters

kube wait --for=condition=Programmed gateway/gateway --namespace=istio-ingress --timeout=120s
for route in authentik authentik-google-callback authentik-outpost; do
  conditions="$(route_parent_conditions authentik "${route}" gateway istio-ingress)"
  [ "${conditions}" = "True|True" ] ||
    die "HTTPRoute authentik/${route} is not Accepted and ResolvedRefs on istio-ingress/gateway"
done

response_headers="${WORK_DIR}/response-headers"
for path in /ui/ /api /config_dump; do
  for identity in anonymous forged; do
    headers=()
    if [ "${identity}" = forged ]; then
      headers=(
        --header 'X-authentik-osinfra-google-email: member@example.com'
        --header 'X-authentik-osinfra-google-email: other@example.com'
        --header 'X-authentik-groups: factory: agentgateway Admins'
      )
    fi
    url="https://agentgateway.localhost${path}"
    status="$(curl --noproxy '*' --connect-timeout 5 --max-time 15 --insecure \
      --silent --show-error --dump-header "${response_headers}" --output /dev/null \
      --write-out '%{http_code}' "${headers[@]}" "${url}")"
    [ "${status}" = "302" ] ||
      die "Expected authentik redirect for ${identity} admin request ${url}, got ${status}"
    grep -qi '^location: https://authentik.localhost/application/o/authorize/' "${response_headers}" ||
      die "Admin request ${url} did not redirect to authentik"
  done
done

curl --noproxy '*' --connect-timeout 5 --max-time 15 --insecure --silent --show-error --fail \
  https://authentik.localhost/-/health/live/ >/dev/null
echo "Istio gateway HTTP checks passed."
