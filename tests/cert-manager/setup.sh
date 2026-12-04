#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly WORK_DIR="${SCRIPT_DIR}/.work"
source "${SCRIPT_DIR}/../shared/cluster.sh"
source "${SCRIPT_DIR}/../shared/state.sh"

fail() {
  echo "cert-manager local setup: $*" >&2
  exit 1
}

for tool in docker kubectl helm tofu openssl; do
  command -v "${tool}" >/dev/null || fail "required command '${tool}' was not found"
done
docker info >/dev/null
assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
require_local_owned_namespace cert-manager
require_local_owned_namespace istio-system
umask 077
mkdir -p "${WORK_DIR}"
chmod 700 "${WORK_DIR}"

tofu_stage regional init -reconfigure -backend-config="path=${WORK_DIR}/regional.tfstate" -input=false
assert_default_workspace regional
assert_helm_state_or_absent regional module.cert_manager.helm_release.cert_manager cert-manager cert-manager
tofu_stage regional apply -auto-approve -input=false

kubectl wait --for=condition=Established \
  crd/certificates.cert-manager.io crd/issuers.cert-manager.io \
  crd/certificaterequests.cert-manager.io --timeout=120s
for deployment in cert-manager cert-manager-webhook cert-manager-cainjector; do
  kubectl rollout status "deployment/${deployment}" --namespace=cert-manager --timeout=180s
done

if { [ -e "${WORK_DIR}/regional/istio-csr.tfstate" ] || [ -L "${WORK_DIR}/regional/istio-csr.tfstate" ]; } &&
  { [ ! -s "${WORK_DIR}/root.crt" ] || [ ! -s "${WORK_DIR}/root.key" ] || [ ! -s "${WORK_DIR}/state-passphrase" ]; }; then
  fail "local CA or state encryption inputs are missing; reset the disposable fixture"
fi
if [ ! -e "${WORK_DIR}/root.crt" ] && [ ! -e "${WORK_DIR}/root.key" ]; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
    -keyout "${WORK_DIR}/root.key" -out "${WORK_DIR}/root.crt" \
    -subj "/CN=Factory local Istio root CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" >/dev/null 2>&1 ||
    fail "could not generate the local root CA"
fi
[ -s "${WORK_DIR}/root.crt" ] && [ -s "${WORK_DIR}/root.key" ] ||
  fail "local root CA files are incomplete; reset the disposable fixture"
openssl verify -CAfile "${WORK_DIR}/root.crt" "${WORK_DIR}/root.crt" >/dev/null ||
  fail "the local root CA certificate is invalid or expired"
certificate_public_key="$(openssl x509 -in "${WORK_DIR}/root.crt" -pubkey -noout)" ||
  fail "cannot read the local root CA certificate"
private_public_key="$(openssl pkey -in "${WORK_DIR}/root.key" -pubout)" ||
  fail "cannot read the local root CA key"
[ "${certificate_public_key}" = "${private_public_key}" ] ||
  fail "the local root CA certificate and key do not match"
if [ ! -s "${WORK_DIR}/state-passphrase" ]; then
  openssl rand -base64 32 >"${WORK_DIR}/state-passphrase"
fi
export TF_ENCRYPTION
TF_ENCRYPTION="$(cat <<HCL
key_provider "pbkdf2" "default" {
  passphrase = "$(cat "${WORK_DIR}/state-passphrase")"
}
method "aes_gcm" "default" {
  keys = key_provider.pbkdf2.default
}
state {
  method = method.aes_gcm.default
  enforced = true
}
HCL
)"
export TF_VAR_root_certificate TF_VAR_root_key
TF_VAR_root_certificate="$(cat "${WORK_DIR}/root.crt")"
TF_VAR_root_key="$(cat "${WORK_DIR}/root.key")"

tofu_stage regional/istio-csr init -reconfigure \
  -backend-config="path=${WORK_DIR}/regional/istio-csr.tfstate" -input=false
assert_default_workspace regional/istio-csr
assert_helm_state_or_absent regional/istio-csr module.cert_manager_istio_csr.helm_release.cert_manager_istio_csr cert-manager-istio-csr cert-manager
assert_state_or_absent regional/istio-csr module.cert_manager_istio_csr.kubernetes_secret_v1.istio_cert_manager_ca secret cert-manager-ca istio-system
assert_state_or_absent regional/istio-csr module.cert_manager_istio_csr.kubernetes_manifest.istio_intermediate_ca_issuer issuer istio-intermediate-ca istio-system
assert_state_or_absent regional/istio-csr module.cert_manager_istio_csr.kubernetes_manifest.istio_ca_issuer issuer istio-ca istio-system
assert_state_or_absent regional/istio-csr module.cert_manager_istio_csr.kubernetes_manifest.istio_ca_certificate certificate istio-ca istio-system
tofu_stage regional/istio-csr apply -auto-approve -input=false
kubectl wait --for=condition=Ready certificate/istio-ca --namespace=istio-system --timeout=180s
kubectl rollout status deployment/cert-manager-istio-csr --namespace=cert-manager --timeout=180s

echo "cert-manager and istio-csr are ready."
