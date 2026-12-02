#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
FACTORY_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
readonly FACTORY_ROOT
readonly WORK_DIR="${SCRIPT_DIR}/.work"
readonly OWNER_NAME="local-gateway-stack-owner"
readonly FIXTURE_NAMESPACE="floor-fixture"
readonly PASSPHRASE_FILE="${WORK_DIR}/state-passphrase"
readonly TOKEN_FILE="${WORK_DIR}/github-token"
readonly VERIFY_TOKEN_FILE="${WORK_DIR}/auth/verify-token"
readonly VISITOR_TOKEN_FILE="${WORK_DIR}/auth/visitor-token"
readonly FLOOR_REPO_DIR="${FLOOR_REPO_DIR:-${SCRIPT_DIR}/../../floor/api}"
readonly AUTHENTIK_BOOTSTRAP_FILE="${SCRIPT_DIR}/../authentik/.work/config/bootstrap.tfvars.json"
source "${SCRIPT_DIR}/../shared/cluster.sh"

fail() {
  echo "floor local setup: $*" >&2
  exit 1
}

# The authentik provider resolves hostnames with the Go resolver, which does not
# special-case .localhost, so the admin API is reached over a loopback forward.
readonly AUTHENTIK_PORT=19444

start_authentik_forward() {
  kubectl port-forward --namespace=authentik --address=127.0.0.1 \
    service/authentik-server "${AUTHENTIK_PORT}:443" \
    >"${WORK_DIR}/authentik-port-forward.log" 2>&1 &
  AUTHENTIK_FORWARD_PID=$!
  trap 'kill "${AUTHENTIK_FORWARD_PID}" 2>/dev/null || true' EXIT

  for _ in $(seq 1 30); do
    if curl --noproxy '*' --fail --insecure --silent --connect-timeout 2 --max-time 5 \
      "https://127.0.0.1:${AUTHENTIK_PORT}/-/health/live/" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done

  fail "timed out waiting for the authentik admin endpoint on 127.0.0.1:${AUTHENTIK_PORT}"
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "required command '$1' was not found"
}

for command_name in docker kubectl helm tofu gh jq openssl python3 git; do
  require_command "${command_name}"
done

# Flux reads the same branch as this checkout; that branch must be pushed for Flux to fetch it.
FLOOR_CONFIG_REPO="${FLOOR_CONFIG_REPO:-https://github.com/osinfra-io/factory}"
FLOOR_CONFIG_REF="${FLOOR_CONFIG_REF:-$(git -C "${FACTORY_ROOT}" branch --show-current)}"
[ -n "${FLOOR_CONFIG_REF}" ] || fail "set FLOOR_CONFIG_REF when the Factory checkout has no current branch"
export FLOOR_CONFIG_REPO FLOOR_CONFIG_REF
export TF_VAR_flux_sync_ref="refs/heads/${FLOOR_CONFIG_REF}"
export TF_VAR_flux_sync_url="${FLOOR_CONFIG_REPO}"

docker info >/dev/null 2>&1 || fail "Docker daemon is not available"
assert_docker_desktop_kind_cluster || fail "Kubernetes is not backed by the Docker Desktop Kind cluster"
assert_local_gateway_stack_owner "${OWNER_NAME}" kube-system "${OWNER_VALUE}" ||
  fail "initialize the dedicated local gateway stack through preflight before setup"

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

if helm status flux-operator --namespace=flux-system >/dev/null 2>&1 &&
  ! tofu_stage engine state list 2>/dev/null |
    grep --fixed-strings --line-regexp --quiet 'module.flux_operator.helm_release.flux_operator'; then
  fail "Helm release 'flux-operator' exists but is not in engine state; explicitly import/adopt it before setup"
fi

mkdir -p "${WORK_DIR}"

# The Branch Planner authenticates to GitHub as the signed-in user.
if ! (
  umask 077
  gh auth token | tr --delete '\n' >"${TOKEN_FILE}"
) || [ ! -s "${TOKEN_FILE}" ]; then
  rm -f "${TOKEN_FILE}"
  fail "no GitHub token is available; run 'gh auth login' with access to osinfra-io/factory-floor-fixture"
fi

if [ ! -s "${PASSPHRASE_FILE}" ]; then
  (
    umask 077
    openssl rand -base64 32 >"${PASSPHRASE_FILE}"
  )
fi

kubectl create namespace "${FIXTURE_NAMESPACE}" --dry-run=client --output=yaml |
  kubectl apply --filename=- >/dev/null

# Runners encrypt fixture state with a locally generated passphrase; the HCL never leaves .work.
encryption_file="${WORK_DIR}/runner-encryption.hcl"
(
  umask 077
  cat >"${encryption_file}" <<HCL
key_provider "pbkdf2" "default" {
  passphrase = "$(cat "${PASSPHRASE_FILE}")"
}
method "aes_gcm" "default" {
  keys = key_provider.pbkdf2.default
}
state {
  method   = method.aes_gcm.default
  enforced = true
}
HCL
)
trap 'rm -f -- "${encryption_file}"' EXIT

kubectl create secret generic floor-runner-env \
  --namespace="${FIXTURE_NAMESPACE}" \
  --from-file="TF_ENCRYPTION=${encryption_file}" \
  --dry-run=client --output=yaml |
  kubectl apply --filename=- >/dev/null ||
  fail "could not create the floor runner environment secret"

rm -f -- "${encryption_file}"
trap - EXIT

tofu_stage engine init -reconfigure -backend-config="path=${WORK_DIR}/engine.tfstate" -input=false
# The FluxInstance manifest needs its CRD at plan time, so install the Flux Operator chart first.
tofu_stage engine apply -auto-approve -input=false -target=module.flux_operator

if [ -n "${FLOOR_GITHUB_APP_CLIENT_ID:-}" ]; then
  flux create secret githubapp "${FLOOR_GITHUB_APP_SECRET}" \
    --context=docker-desktop --namespace=flux-system \
    --app-client-id="${FLOOR_GITHUB_APP_CLIENT_ID}" \
    --app-installation-owner="${FLOOR_GITHUB_APP_INSTALLATION_OWNER}" \
    --app-private-key="${FLOOR_GITHUB_APP_PRIVATE_KEY_FILE}" ||
    fail "could not create the Flux GitHub App secret"
fi

# The Branch Planner reads pull requests and writes plan comments with this token.
kubectl create secret generic branch-planner-token \
  --namespace=flux-system \
  --from-file="token=${TOKEN_FILE}" \
  --dry-run=client --output=yaml |
  kubectl apply --filename=- >/dev/null ||
  fail "could not create the branch-planner token secret"

tofu_stage engine apply -auto-approve -input=false

echo "The floor configuration stage uses FLOOR_CONFIG_REPO=${FLOOR_CONFIG_REPO} at FLOOR_CONFIG_REF=${FLOOR_CONFIG_REF}."

# floor-api is built locally and never pushed, so it is imported into each node.
docker build --quiet --tag=factory-floor-api:local "${FLOOR_REPO_DIR}" ||
  fail "could not build the floor-api image"

docker save --output="${WORK_DIR}/floor-api.tar" factory-floor-api:local ||
  fail "could not export the floor-api image"

for node in $(kubectl get nodes --output=jsonpath='{.items[*].metadata.name}'); do
  docker exec -i "${node}" ctr --namespace k8s.io images import - <"${WORK_DIR}/floor-api.tar" >/dev/null ||
    fail "could not import the floor-api image into ${node}"
done

rm -f "${WORK_DIR}/floor-api.tar"

[ -s "${AUTHENTIK_BOOTSTRAP_FILE}" ] ||
  fail "the authentik stage must run before floor; ${AUTHENTIK_BOOTSTRAP_FILE} is missing"

TF_VAR_authentik_token="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["authentik_token"])' \
  "${AUTHENTIK_BOOTSTRAP_FILE}")"
export TF_VAR_authentik_token

mkdir -p "${WORK_DIR}/auth"
chmod 700 "${WORK_DIR}/auth"

start_authentik_forward

tofu_stage auth init -reconfigure -backend-config="path=${WORK_DIR}/auth.tfstate" -input=false
# The developer's own Google account approves plans from the factory CLI.
approver_email="$(git -C "${SCRIPT_DIR}" config user.email || true)"

tofu_stage auth apply -auto-approve -input=false \
  -var="approver_emails=$(jq --null-input --compact-output --arg email "${approver_email}" '[$email | select(length > 0)]')" \
  -var="authentik_url=https://127.0.0.1:${AUTHENTIK_PORT}" \
  -var="token_file=${VERIFY_TOKEN_FILE}" \
  -var="visitor_token_file=${VISITOR_TOKEN_FILE}"

# floor-api reads the token from a secret the deployment never persists in state.
kubectl create namespace floor-system --dry-run=client --output=yaml |
  kubectl apply --filename=- >/dev/null ||
  fail "could not create the floor-system namespace"

kubectl label namespace floor-system istio.io/dataplane-mode=ambient --overwrite >/dev/null ||
  fail "could not enroll floor-system in the ambient mesh"

kubectl create secret generic floor-github-token \
  --namespace=floor-system \
  --from-file="token=${TOKEN_FILE}" \
  --dry-run=client --output=yaml |
  kubectl apply --filename=- >/dev/null ||
  fail "could not create the floor-api GitHub token secret"

tofu_stage api init -reconfigure -backend-config="path=${WORK_DIR}/api.tfstate" -input=false
tofu_stage api apply -auto-approve -input=false \
  -var="additional_namespaces=$(printf '%s\n' "${FLOOR_ADDITIONAL_NAMESPACES:-}" | jq --raw-input --compact-output 'split(",") | map(gsub("^\\s+|\\s+$"; "") | select(length > 0))')" \
  -var="github_token_checksum=$(sha256sum "${TOKEN_FILE}" | cut -d' ' -f1)"

# The image tag is constant, so restart to pick up a rebuilt local image.
kubectl rollout restart deployment/floor-api --namespace=floor-system >/dev/null ||
  fail "could not restart the floor-api deployment"

# The browser authentication policy map gained the floor host.
"${SCRIPT_DIR}/../istio/apply-auth.sh"

kubectl rollout status deployment/floor-api --namespace=floor-system --timeout=180s ||
  fail "the floor-api deployment did not become available"

echo "Floor is ready. The local verifier exercises the GitHub fixture PR workflow."
