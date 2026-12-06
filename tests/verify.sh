#!/usr/bin/env bash

# Verifies the whole local gateway stack. Stops at the first failed stage and
# never tears down the fixtures.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

run_stage() {
  local name="$1"
  shift

  echo "==> Verifying ${name}"
  if ! "$@"; then
    echo "FAILED: ${name} verification. Fixtures were not torn down." >&2
    exit 1
  fi
}

for component in cert-manager opa-gatekeeper istio factory-health authentik agentgateway agent-substrate flux kagent openbao; do
  run_stage "${component}" "${SCRIPT_DIR}/${component}/verify.sh"
done

run_stage "holistic anonymous HTTP" go run -C "${SCRIPT_DIR}" ./cmd/verify-http
run_stage "non-mesh UI backend TLS, plaintext isolation, and certificate renewal" go run -C "${SCRIPT_DIR}" ./cmd/verify-ui-tls
run_stage "non-mesh UI OIDC operator access and denial" bash "${SCRIPT_DIR}/shared/verify-ui.sh"
run_stage "fail-closed, in-mesh admin-denial, and ztunnel mTLS (authentik is restored afterwards)" \
  go run -C "${SCRIPT_DIR}" ./cmd/verify-runtime
run_stage floor "${SCRIPT_DIR}/floor/verify.sh"

echo "Automated local testing checks passed. Google browser sign-in and authenticated identity verification remain pending."
