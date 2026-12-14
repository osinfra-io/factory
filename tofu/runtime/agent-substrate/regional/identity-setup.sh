#!/usr/bin/env bash

set -euo pipefail

# Creates the actor identity JWT/CA pools and egress CA pool Agent Substrate reads from
# ate-system, plus the actor-id-ca-certs Secret and ate-api-authentication ConfigMap the chart
# mounts but does not create, via the kubectl-ate plugin baked into this Job's image. kubectl
# (and kubectl-ate) use the Job's own ServiceAccount token through the in-cluster config
# fallback, so no kubeconfig or --context flag is needed here, unlike the local Docker Desktop
# fixture, which runs the same commands from the host machine. make-ca-pool/make-jwt-pool fail if
# their Secret already exists, so each pool is created at most once; to rotate a pool, delete its
# Secret and rerun the Job. actor-id-ca-certs is reconciled from the current pool on every run, so
# rotating actor-id-ca-pool and rerunning the Job also refreshes it.
# https://kagent.dev/docs/kagent/latest/setup/installation/#set-up-certificates-and-identity

readonly NAMESPACE="ate-system"

make_ca_pool() {
  local name=$1
  local key_type=$2

  if kubectl get secret "${name}" --namespace="${NAMESPACE}" >/dev/null 2>&1; then
    echo "CA pool ${name} already exists in ${NAMESPACE}; skipping"
    return
  fi

  kubectl ate admin make-ca-pool --ca-id=1 --key-type="${key_type}" --name="${name}" --secret-namespace="${NAMESPACE}"
}

if kubectl get secret actor-id-jwt-pool --namespace="${NAMESPACE}" >/dev/null 2>&1; then
  echo "JWT pool actor-id-jwt-pool already exists in ${NAMESPACE}; skipping"
else
  kubectl ate admin make-jwt-pool --key-id=1 --name=actor-id-jwt-pool --secret-namespace="${NAMESPACE}"
fi

make_ca_pool actor-id-ca-pool ED25519
make_ca_pool egress-mitm-ca-pool ECDSAP256

# The ate-api-server's kubernetes authentication provider verifies actor identities against these
# root certificates, extracted from the pool Secret the command above just wrote. All CAs in the
# pool are exported (not just the active signer) so that switching ActiveForSigning to a later CA,
# per the substrate rotation procedure, does not leave the egress gateway trusting a Secret that's
# missing that CA's root. Reconciled via apply (not create-if-missing) on every run so that
# rotating actor-id-ca-pool (deleting its Secret and rerunning this Job) also refreshes this
# Secret, instead of leaving the egress gateway trusting a stale set of roots.
actor_id_ca_roots=$(kubectl get secret actor-id-ca-pool --namespace="${NAMESPACE}" -o jsonpath='{.data.pool}' |
  base64 --decode | jq -r '.CAs[].RootCertificateDER' |
  while IFS= read -r root_der; do
    echo "${root_der}" | base64 --decode | openssl x509 -inform der -outform pem
  done)

kubectl create secret generic actor-id-ca-certs --namespace="${NAMESPACE}" --from-literal="ca.crt=${actor_id_ca_roots}" \
  --dry-run=client -o yaml | kubectl apply -f -

# The cluster's own OIDC issuer takes one of two forms: an in-cluster issuer such as a kind
# cluster's https://kubernetes.default.svc.cluster.local, whose discovery document a public
# client cannot reach, or an external issuer such as GKE's https://container.googleapis.com/...,
# which is reachable on the public internet. Each form needs a different ate-api-authentication
# ConfigMap; using the wrong form surfaces as "token issuer ... not trusted" on every API call.
if ! kubectl get configmap ate-api-authentication --namespace="${NAMESPACE}" >/dev/null 2>&1; then
  issuer=$(kubectl get --raw /.well-known/openid-configuration | jq -r .issuer)

  case "${issuer}" in
  https://kubernetes.default.svc* | *.cluster.local)
    authentication_yaml="jwtProviders:
- name: kubernetes
  issuer: ${issuer}
  audiences: [api.ate-system.svc]
  certificateAuthorityFile: /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
  discoveryTokenFile: /var/run/secrets/kubernetes.io/serviceaccount/token
"
    ;;
  *)
    authentication_yaml="jwtProviders:
- name: kubernetes
  issuer: ${issuer}
  audiences: [api.ate-system.svc]
"
    ;;
  esac

  kubectl create configmap ate-api-authentication --namespace="${NAMESPACE}" --from-literal="authentication.yaml=${authentication_yaml}"
fi

echo "agent-substrate identity material ready"
