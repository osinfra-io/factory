#!/usr/bin/env bash

set -euo pipefail

# Creates the CA pools the substrate-podcert signer controller reads from
# podcertificate-controller-system, via the kubectl-ate plugin baked into this Job's image.
# kubectl (and kubectl-ate, which is also client-go based) use the Job's own ServiceAccount
# token through the in-cluster config fallback, so no kubeconfig or --context flag is needed here,
# unlike the local Docker Desktop fixture, which runs the same commands from the host machine.
# make-ca-pool fails if its Secret already exists, so each pool is created at most once; to
# rotate a pool, delete its Secret and rerun the Job.
# https://kagent.dev/docs/kagent/latest/setup/installation/#set-up-certificates-and-identity

readonly NAMESPACE="podcertificate-controller-system"

make_ca_pool() {
  local name=$1
  local key_type=$2

  if kubectl get secret "${name}" --namespace="${NAMESPACE}" >/dev/null 2>&1; then
    echo "CA pool ${name} already exists in ${NAMESPACE}; skipping"
    return
  fi

  kubectl ate admin make-ca-pool --ca-id=1 --key-type="${key_type}" --name="${name}" --secret-namespace="${NAMESPACE}"
}

make_ca_pool service-dns-ca-pool ED25519
make_ca_pool postgres-ca-pool ED25519
make_ca_pool pod-identity-ca-pool ED25519

echo "podcertificate-controller CA pools ready"
