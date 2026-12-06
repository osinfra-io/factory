#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly WORK_DIR="${SCRIPT_DIR}/.work"
source "${SCRIPT_DIR}/../shared/cluster.sh"
source "${SCRIPT_DIR}/../shared/backend-tls.sh"
source "${SCRIPT_DIR}/../shared/state.sh"

fail() {
  echo "kagent local setup: $*" >&2
  exit 1
}

for command_name in docker kubectl helm tofu jq openssl; do
  command -v "${command_name}" >/dev/null 2>&1 || fail "required command '${command_name}' was not found"
done

docker info >/dev/null 2>&1 || fail "Docker daemon is not available"
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner

kubectl get deployment/ate-api-server --namespace=ate-system >/dev/null 2>&1 ||
  fail "Agent Substrate must be installed before kagent"

mkdir -p "${WORK_DIR}"
if [ ! -s "${WORK_DIR}/cookie-secret" ]; then
  (umask 077; openssl rand -base64 32 >"${WORK_DIR}/cookie-secret")
fi
authentik_outputs="$(tofu -chdir="${SCRIPT_DIR}/../authentik/config" \
  output -state="${SCRIPT_DIR}/../authentik/.work/config/terraform.tfstate" -json)"
authentik_gateway_ip="$(kubectl get service gateway-istio --namespace=istio-ingress --output=jsonpath='{.spec.clusterIP}')"
[ -n "${authentik_gateway_ip}" ] || fail "the local Istio gateway ClusterIP is missing"
TF_VAR_oidc="$(jq -cn \
  --argjson outputs "${authentik_outputs}" \
  --arg gateway "${authentik_gateway_ip}" \
  --rawfile certificate "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
  --rawfile cookie "${WORK_DIR}/cookie-secret" \
  '{allowed_group:"factory: kagent Admins", authentik_ca_certificate:$certificate,
    authentik_host_aliases:[{ip:$gateway,hostnames:["authentik.localhost"]}],
    client_id:$outputs.kagent_client_id.value, client_secret:$outputs.kagent_client_secret.value,
    cookie_secret:($cookie|rtrimstr("\n")|gsub("\\+";"-")|gsub("/";"_")), hostname:"kagent.localhost",
    issuer_url:$outputs.kagent_issuer_url.value}')"
export TF_VAR_oidc
tofu_stage regional init -reconfigure -backend-config="path=${WORK_DIR}/regional.tfstate" -input=false
assert_helm_state_or_absent regional module.kagent.helm_release.kagent kagent kagent
# The RemoteMCPServer manifest needs its CRD at plan time, so install the kagent charts first.
tofu_stage regional apply -auto-approve -input=false -target=module.kagent
tofu_stage regional apply -auto-approve -input=false
install_backend_ca kagent kagent-oauth2-proxy-https kagent-backend-ca

# The kagent controller reads Substrate state for the UI, which requires the global viewer role.
substrate_source_dir="${SCRIPT_DIR}/../agent-substrate/.work/substrate-src"
[ -d "${substrate_source_dir}" ] || fail "Agent Substrate source checkout is missing; run agent-substrate/setup.sh first"
kubectl_ate="${WORK_DIR}/kubectl-ate"
(cd "${substrate_source_dir}" && go build -o "${kubectl_ate}" ./cmd/kubectl-ate)
policy_output="$("${kubectl_ate}" --context=docker-desktop get access-policy --global -o yaml 2>&1)" ||
  fail "could not read the global Substrate access policy: ${policy_output}"
if grep --quiet 'has no access policy' <<<"${policy_output}"; then
  policy_file="$(mktemp)"
  trap 'rm -f -- "${policy_file}"' EXIT
  cat >"${policy_file}" <<'YAML'
metadata:
  name: default
bindings:
- role: viewer
  members:
  - user:spiffe://cluster.local/ns/kagent/sa/kagent-controller
YAML
  "${kubectl_ate}" --context=docker-desktop create access-policy --global -f "${policy_file}"
fi

"${SCRIPT_DIR}/verify.sh"
