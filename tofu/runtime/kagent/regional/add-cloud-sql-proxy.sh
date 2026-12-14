#!/usr/bin/env bash

set -euo pipefail

# Helm post-renderer: strategic-merge-patches a Cloud SQL Auth Proxy sidecar and a credential
# checksum annotation into the kagent controller Deployment's pod template, and the Workload
# Identity annotation into its ServiceAccount. The upstream kagent chart has no extraContainers or
# serviceAccount annotations hook (unlike authentik's chart), so this patch targets those two
# resources by kind and name; every other rendered manifest passes through unchanged. The checksum
# annotation changes whenever the owner/read-write connection strings change, forcing a rollout so
# running pods pick up rotated credentials instead of continuing to use ones the setup Job has
# already replaced in PostgreSQL. Modeled on agent-substrate's add-cloud-sql-proxy.sh
# (tofu/runtime/agent-substrate/regional/add-cloud-sql-proxy.sh).
# https://github.com/ai-on-gke/substrate-gke/blob/main/tools/setup-gcp/cloud-sql.md

cloud_sql_connection_name=$1
cloud_sql_proxy_image=$2
cloud_sql_service_account_email=$3
postgres_credentials_checksum=$4

work_dir=$(mktemp -d)
trap 'rm -rf "${work_dir}"' EXIT

awk -v dir="${work_dir}" '
  BEGIN { n = 0; out = sprintf("%s/%03d.yaml", dir, n) }
  /^---[[:space:]]*$/ { n++; out = sprintf("%s/%03d.yaml", dir, n); next }
  { print > out }
'

sidecar_patch_file="${work_dir}/sidecar-patch.json"
cat >"${sidecar_patch_file}" <<PATCH
{
  "spec": {
    "template": {
      "metadata": {
        "annotations": {
          "checksum/postgres-credentials": "${postgres_credentials_checksum}"
        }
      },
      "spec": {
        "initContainers": [
          {
            "name": "cloud-sql-proxy",
            "image": "${cloud_sql_proxy_image}",
            "restartPolicy": "Always",
            "args": [
              "--private-ip",
              "--quiet",
              "--structured-logs",
              "--port=5432",
              "--health-check",
              "--http-address=0.0.0.0",
              "--http-port=9801",
              "${cloud_sql_connection_name}"
            ],
            "securityContext": { "runAsNonRoot": true },
            "startupProbe": {
              "httpGet": { "path": "/startup", "port": 9801 },
              "periodSeconds": 1,
              "failureThreshold": 60
            }
          }
        ]
      }
    }
  }
}
PATCH

service_account_patch_file="${work_dir}/service-account-patch.json"
cat >"${service_account_patch_file}" <<PATCH
{
  "metadata": {
    "annotations": {
      "iam.gke.io/gcp-service-account": "${cloud_sql_service_account_email}"
    }
  }
}
PATCH

first=1
for doc in "${work_dir}"/*.yaml; do
  [ -s "${doc}" ] || continue

  # A document that is only comments (e.g. Helm's "# Source: ..." header for a template gated by a
  # false condition) has no object for kubectl to patch; pass it through unchanged rather than
  # letting the failing patch command abort the whole script under set -e.
  if ! grep -q '^kind:' "${doc}"; then
    if [ "${first}" -eq 0 ]; then
      echo "---"
    fi
    first=0
    cat "${doc}"
    continue
  fi

  kind=$(kubectl patch --local --filename="${doc}" --type=merge --patch='{}' --output=jsonpath='{.kind}')
  name=$(kubectl patch --local --filename="${doc}" --type=merge --patch='{}' --output=jsonpath='{.metadata.name}')

  if [ "${first}" -eq 0 ]; then
    echo "---"
  fi
  first=0

  if [ "${kind}" = "Deployment" ] && [ "${name}" = "kagent-controller" ]; then
    kubectl patch --local --filename="${doc}" --type=strategic --patch-file="${sidecar_patch_file}" --output=yaml
  elif [ "${kind}" = "ServiceAccount" ] && [ "${name}" = "kagent-controller" ]; then
    kubectl patch --local --filename="${doc}" --type=merge --patch-file="${service_account_patch_file}" --output=yaml
  else
    cat "${doc}"
  fi
done
