#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/shared.sh"
require_local_cluster
set_local_test_user_email

if [ -z "${TF_VAR_google_oauth_client_id:-}" ] || [ -z "${TF_VAR_google_oauth_client_secret:-}" ]; then
  echo "Set TF_VAR_google_oauth_client_id and TF_VAR_google_oauth_client_secret; full local testing requires real Google sign-in." >&2
  exit 1
fi

umask 077
mkdir -p "${WORK_DIR}/regional" "${WORK_DIR}/config"
chmod 700 "${WORK_DIR}"
owner="$(kubectl --context="${KUBE_CONTEXT}" get namespace authentik --output=jsonpath='{.metadata.labels.local-gateway-stack-owner}' 2>/dev/null)" || {
  echo "The authentik namespace is missing; run the onboarding stage first." >&2
  exit 1
}
if [ "${owner}" != "${OWNER_VALUE}" ]; then
  echo "The existing authentik namespace is unowned; preserve it and migrate explicitly." >&2
  exit 1
fi
if [ ! -f "${WORK_DIR}/regional/terraform.tfstate" ] &&
  [ -n "$(kubectl --context="${KUBE_CONTEXT}" get deployment,statefulset,secret --namespace=authentik --output=name)" ]; then
  echo "Existing authentik resources have no local fixture state; refusing to adopt them." >&2
  exit 1
fi

random_secret() {
  openssl rand -base64 48 | tr '+/' '-_' | tr -d '=\n'
}

if [ ! -f "${WORK_DIR}/regional/credentials.tfvars.json" ]; then
  jq --null-input --compact-output \
    --arg bootstrap_token "$(random_secret)" \
    --arg postgresql_password "$(random_secret)" \
    --arg secret_key "$(random_secret)" \
    '{secret_env: {AUTHENTIK_BOOTSTRAP_PASSWORD: "akadmin", AUTHENTIK_BOOTSTRAP_TOKEN: $bootstrap_token, AUTHENTIK_POSTGRESQL__PASSWORD: $postgresql_password, AUTHENTIK_SECRET_KEY: $secret_key}}' |
    (set -o noclobber && cat >"${WORK_DIR}/regional/credentials.tfvars.json")
fi

local_tofu regional init -input=false
local_tofu regional apply -input=false -auto-approve \
  -state="${WORK_DIR}/regional/terraform.tfstate" \
  -var-file="${WORK_DIR}/regional/credentials.tfvars.json"
kubectl --context="${KUBE_CONTEXT}" rollout status statefulset/postgresql --namespace=authentik --timeout=180s
kubectl --context="${KUBE_CONTEXT}" rollout status deployment/authentik-server --namespace=authentik --timeout=300s
kubectl --context="${KUBE_CONTEXT}" rollout status deployment/authentik-worker --namespace=authentik --timeout=300s
start_admin_forward

go run -C "${LOCAL_DIR}/.." ./cmd/authentik wait-bootstrap "${WORK_DIR}"

local_tofu config init -input=false
# No additional OpenTofu arguments are needed during initial setup.
# shellcheck disable=SC2119
apply_local_config
echo "authentik configured in Kubernetes. Browser verification remains pending."
