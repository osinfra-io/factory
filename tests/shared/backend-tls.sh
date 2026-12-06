#!/usr/bin/env bash

install_backend_ca() (
  set -euo pipefail
  local namespace="$1" secret="$2" credential="$3" ca_file
  kubectl wait --namespace="${namespace}" --for=condition=Ready \
    "certificate/${secret}-leaf" --timeout=120s
  ca_file="$(mktemp)"
  trap 'rm -f -- "${ca_file}"' EXIT
  kubectl get secret "${secret}" --namespace="${namespace}" \
    --output=jsonpath='{.data.tls\.crt}' | base64 --decode >"${ca_file}"
  [ -s "${ca_file}" ] || {
    echo "Backend TLS: ${secret} has no CA certificate" >&2
    exit 1
  }
  kubectl create secret generic "${credential}" --namespace=istio-ingress \
    --from-file="ca.crt=${ca_file}" --dry-run=client --output=yaml |
    kubectl apply --filename=- >/dev/null
)
