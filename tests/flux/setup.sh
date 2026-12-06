#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
FACTORY_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
readonly FACTORY_ROOT
readonly WORK_DIR="${SCRIPT_DIR}/.work"
source "${SCRIPT_DIR}/../shared/cluster.sh"
source "${SCRIPT_DIR}/../shared/state.sh"
source "${SCRIPT_DIR}/../shared/backend-tls.sh"

fail() {
  echo "Flux local setup: $*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "required command '$1' was not found"
}

for command_name in docker kubectl helm tofu git; do
  require_command "${command_name}"
done

FLOOR_CONFIG_REPO="${FLOOR_CONFIG_REPO:-https://github.com/osinfra-io/factory}"
FLOOR_CONFIG_REF="${FLOOR_CONFIG_REF:-$(git -C "${FACTORY_ROOT}" branch --show-current)}"
[ -n "${FLOOR_CONFIG_REF}" ] || fail "set FLOOR_CONFIG_REF when the Factory checkout has no current branch"
export TF_VAR_flux_sync_ref="refs/heads/${FLOOR_CONFIG_REF}"
export TF_VAR_flux_sync_url="${FLOOR_CONFIG_REPO}"

docker info >/dev/null 2>&1 || fail "Docker daemon is not available"
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
kubectl get namespace flux-system >/dev/null ||
  fail "the Flux namespace is missing; run tests/istio/apply-auth.sh first"

if [ -n "${FLOOR_GITHUB_APP_CLIENT_ID:-}${FLOOR_GITHUB_APP_INSTALLATION_OWNER:-}${FLOOR_GITHUB_APP_PRIVATE_KEY_FILE:-}" ]; then
  [ -n "${FLOOR_GITHUB_APP_CLIENT_ID:-}" ] &&
    [ -n "${FLOOR_GITHUB_APP_INSTALLATION_OWNER:-}" ] &&
    [ -n "${FLOOR_GITHUB_APP_PRIVATE_KEY_FILE:-}" ] ||
    fail "set all of FLOOR_GITHUB_APP_CLIENT_ID, FLOOR_GITHUB_APP_INSTALLATION_OWNER, and FLOOR_GITHUB_APP_PRIVATE_KEY_FILE"
  [ -r "${FLOOR_GITHUB_APP_PRIVATE_KEY_FILE}" ] && [ -s "${FLOOR_GITHUB_APP_PRIVATE_KEY_FILE}" ] ||
    fail "the GitHub App private key file is missing or unreadable"
  require_command flux
  FLOOR_GITHUB_APP_SECRET="${FLOOR_GITHUB_APP_SECRET:-flux-github-app}"
elif [ -n "${FLOOR_GITHUB_APP_SECRET:-}" ]; then
  kubectl get secret "${FLOOR_GITHUB_APP_SECRET}" --namespace=flux-system >/dev/null ||
    fail "GitHub App secret ${FLOOR_GITHUB_APP_SECRET} is missing from flux-system"
fi

if [ -n "${FLOOR_GITHUB_APP_SECRET:-}" ]; then
  export TF_VAR_flux_github_app_secret_name="${FLOOR_GITHUB_APP_SECRET}"
else
  unset TF_VAR_flux_github_app_secret_name
fi

AUTHENTIK_CONFIG_DIR="${SCRIPT_DIR}/../authentik/config"
AUTHENTIK_CONFIG_STATE="${SCRIPT_DIR}/../authentik/.work/config/terraform.tfstate"
if [ -f "${AUTHENTIK_CONFIG_STATE}" ]; then
  AUTHENTIK_CA_FILE="${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt"
  [ -s "${AUTHENTIK_CA_FILE}" ] || fail "the local gateway certificate is missing; run tests/istio/setup.sh first"
  AUTHENTIK_OUTPUTS="$(tofu -chdir="${AUTHENTIK_CONFIG_DIR}" output -state="${AUTHENTIK_CONFIG_STATE}" -json)"
  AUTHENTIK_GATEWAY_IP="$(kubectl get service gateway-istio --namespace=istio-ingress --output=jsonpath='{.spec.clusterIP}')"
  [ -n "${AUTHENTIK_GATEWAY_IP}" ] || fail "the local Istio gateway ClusterIP is missing"
  export TF_VAR_flux_oauth2_enabled="true"
  TF_VAR_flux_oauth2_authentik_ca_certificate="$(cat "${AUTHENTIK_CA_FILE}")"
  export TF_VAR_flux_oauth2_authentik_ca_certificate
  FLUX_OAUTH2_CLIENT_ID="$(printf '%s' "${AUTHENTIK_OUTPUTS}" | jq --raw-output '.flux_client_id.value')"
  FLUX_OAUTH2_CLIENT_SECRET="$(printf '%s' "${AUTHENTIK_OUTPUTS}" | jq --raw-output '.flux_client_secret.value')"
  FLUX_OAUTH2_ISSUER_URL="$(printf '%s' "${AUTHENTIK_OUTPUTS}" | jq --raw-output '.flux_issuer_url.value')"
  export TF_VAR_flux_oauth2_client_id="${FLUX_OAUTH2_CLIENT_ID}"
  export TF_VAR_flux_oauth2_client_secret="${FLUX_OAUTH2_CLIENT_SECRET}"
  export TF_VAR_flux_oauth2_issuer_url="${FLUX_OAUTH2_ISSUER_URL}"
fi

mkdir -p "${WORK_DIR}"
tofu_stage regional init -reconfigure -backend-config="path=${WORK_DIR}/regional.tfstate" -input=false
assert_default_workspace regional
assert_helm_state_or_absent regional module.flux_operator.helm_release.flux_operator flux-operator flux-system
tofu_stage regional apply -auto-approve -input=false
if [ "${TF_VAR_flux_oauth2_enabled:-false}" = "true" ]; then
  install_backend_ca flux-system flux-web-https flux-web-backend-ca
fi
if [ -n "${AUTHENTIK_GATEWAY_IP:-}" ]; then
  kubectl patch deployment flux-web --namespace=flux-system --type=merge \
    --patch "{\"spec\":{\"template\":{\"spec\":{\"hostAliases\":[{\"ip\":\"${AUTHENTIK_GATEWAY_IP}\",\"hostnames\":[\"authentik.localhost\"]}]}}}}" ||
    fail "could not configure authentik.localhost resolution in the Flux Operator Pod"
  kubectl rollout status deployment/flux-web --namespace=flux-system --timeout=120s ||
    fail "the Flux Operator Pod did not restart with authentik.localhost resolution"
fi
kubectl wait --for=condition=Established crd/fluxinstances.fluxcd.controlplane.io --timeout=120s ||
  fail "the FluxInstance CRD did not become established"

if [ -n "${FLOOR_GITHUB_APP_CLIENT_ID:-}" ]; then
  flux create secret githubapp "${FLOOR_GITHUB_APP_SECRET}" \
    --context=docker-desktop --namespace=flux-system \
    --app-client-id="${FLOOR_GITHUB_APP_CLIENT_ID}" \
    --app-installation-owner="${FLOOR_GITHUB_APP_INSTALLATION_OWNER}" \
    --app-private-key="${FLOOR_GITHUB_APP_PRIVATE_KEY_FILE}" ||
    fail "could not create the Flux GitHub App secret"
fi

tofu_stage regional/manifests init -reconfigure \
  -backend-config="path=${WORK_DIR}/regional/manifests.tfstate" -input=false
assert_default_workspace regional/manifests
assert_state_or_absent regional/manifests module.flux_instance.kubernetes_manifest.flux_instance \
  fluxinstances.fluxcd.controlplane.io flux flux-system
tofu_stage regional/manifests apply -auto-approve -input=false
