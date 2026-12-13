#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FACTORY_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
WORK_DIR="${SCRIPT_DIR}/.work"
readonly SCRIPT_DIR FACTORY_ROOT WORK_DIR
source "${SCRIPT_DIR}/../shared/cluster.sh"
source "${SCRIPT_DIR}/../shared/state.sh"

if { [ -z "${BACKSTAGE_GITHUB_APP_CLIENT_SECRET:-}" ] && [ -z "${TF_VAR_github_app_client_secret:-}" ]; } ||
  { [ -z "${BACKSTAGE_GITHUB_APP_PRIVATE_KEY_FILE:-}" ] && [ -z "${TF_VAR_github_app_private_key:-}" ]; } ||
  { [ -z "${BACKSTAGE_GITHUB_APP_WEBHOOK_SECRET:-}" ] && [ -z "${TF_VAR_github_app_webhook_secret:-}" ]; }; then
  echo "Set the Sandbox Backstage GitHub App credentials; see tests/README.md." >&2
  exit 1
fi
if [ -n "${BACKSTAGE_GITHUB_APP_PRIVATE_KEY_FILE:-}" ] && [ ! -s "${BACKSTAGE_GITHUB_APP_PRIVATE_KEY_FILE}" ]; then
  echo "The Sandbox Backstage GitHub App private key file is missing or empty." >&2
  exit 1
fi
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
require_local_owned_namespace backstage
mkdir -p "${WORK_DIR}/providers"
chmod 700 "${WORK_DIR}"

tofu_stage() {
  shift
  TF_DATA_DIR="${WORK_DIR}/providers" tofu -chdir="${SCRIPT_DIR}" "$@"
}

tofu_stage backstage init -reconfigure -input=false -backend-config="path=${WORK_DIR}/backstage.tfstate"
assert_default_workspace backstage
assert_helm_state_or_absent backstage module.backstage.helm_release.backstage backstage backstage
assert_state_or_absent backstage kubernetes_config_map_v1.authentik_ca configmap backstage-authentik-ca backstage
assert_state_or_absent backstage kubernetes_config_map_v1.ingress configmap backstage-ingress-config backstage
assert_state_or_absent backstage kubernetes_deployment_v1.ingress deployment backstage-ingress backstage
assert_state_or_absent backstage kubernetes_secret_v1.backstage secret backstage-env backstage
assert_state_or_absent backstage kubernetes_secret_v1.ingress secret backstage-ingress-tls backstage
assert_state_or_absent backstage kubernetes_service_v1.ingress service backstage-ingress backstage
assert_state_or_absent backstage kubernetes_service_v1.postgres service backstage-postgres backstage
assert_state_or_absent backstage kubernetes_stateful_set_v1.postgres statefulset backstage-postgres backstage

AUTHENTIK_STATE="${SCRIPT_DIR}/../authentik/.work/config/terraform.tfstate"
CERT_DIR="${SCRIPT_DIR}/../istio/.work"
[ -s "${AUTHENTIK_STATE}" ] && [ -s "${CERT_DIR}/gateway-localhost.crt" ] && [ -s "${CERT_DIR}/gateway-localhost.key" ] || {
  echo "Run the local authentik and Istio setup stages first." >&2
  exit 1
}

export TF_VAR_authentik_client_id
TF_VAR_authentik_client_id="$(tofu -chdir="${SCRIPT_DIR}/../authentik/config" output -state="${AUTHENTIK_STATE}" -raw backstage_client_id)"
export TF_VAR_authentik_client_secret
TF_VAR_authentik_client_secret="$(tofu -chdir="${SCRIPT_DIR}/../authentik/config" output -state="${AUTHENTIK_STATE}" -raw backstage_client_secret)"
export TF_VAR_authentik_issuer_url
TF_VAR_authentik_issuer_url="$(tofu -chdir="${SCRIPT_DIR}/../authentik/config" output -state="${AUTHENTIK_STATE}" -raw backstage_issuer_url)"
export TF_VAR_authentik_gateway_ip
TF_VAR_authentik_gateway_ip="$(kubectl get service gateway-istio --namespace=istio-ingress --output=jsonpath='{.spec.clusterIP}')"
export TF_VAR_local_certificate TF_VAR_local_private_key
TF_VAR_local_certificate="$(cat "${CERT_DIR}/gateway-localhost.crt")"
TF_VAR_local_private_key="$(cat "${CERT_DIR}/gateway-localhost.key")"
export TF_VAR_github_app_client_secret="${BACKSTAGE_GITHUB_APP_CLIENT_SECRET:-${TF_VAR_github_app_client_secret}}"
export TF_VAR_github_app_webhook_secret="${BACKSTAGE_GITHUB_APP_WEBHOOK_SECRET:-${TF_VAR_github_app_webhook_secret}}"
if [ -n "${BACKSTAGE_GITHUB_APP_PRIVATE_KEY_FILE:-}" ]; then
  export TF_VAR_github_app_private_key
  TF_VAR_github_app_private_key="$(cat "${BACKSTAGE_GITHUB_APP_PRIVATE_KEY_FILE}")"
fi

docker build --quiet --tag factory-backstage:local "${FACTORY_ROOT}/workloads/backstage"
docker save --output "${WORK_DIR}/backstage.tar" factory-backstage:local
nodes="$(kubectl get nodes --output=jsonpath='{.items[*].metadata.name}')"
for node in ${nodes}; do
  docker exec -i "${node}" ctr --namespace k8s.io images import - <"${WORK_DIR}/backstage.tar"
done

if state_has backstage module.backstage.helm_release.backstage; then
  existing_deployment="$(kubectl get deployment backstage --namespace=backstage --ignore-not-found --output=name)"
  if [ -n "${existing_deployment}" ]; then
    kubectl rollout restart deployment/backstage --namespace=backstage
  fi
fi

tofu_stage backstage apply -auto-approve -input=false \
  -var-file="${FACTORY_ROOT}/tofu/foundation/teams/factory.tfvars"
kubectl rollout status deployment/backstage --namespace=backstage --timeout=300s
kubectl rollout status deployment/backstage-ingress --namespace=backstage --timeout=180s
echo "Backstage is ready. Run tests/backstage/verify.sh and use the documented port-forward for browser sign-in."
