#!/usr/bin/env bash

set -euo pipefail

# Helm post-renderer: strategic-merge-patches a Cloud SQL Auth Proxy sidecar into the
# ate-api-server Deployment. Unlike authentik's chart, the upstream substrate chart has no
# extraContainers hook, so this patch targets that one resource by kind and name; every other
# rendered manifest passes through unchanged.
# https://github.com/ai-on-gke/substrate-gke/blob/main/tools/setup-gcp/cloud-sql.md

cloud_sql_connection_name=$1
cloud_sql_proxy_image=$2

work_dir=$(mktemp -d)
trap 'rm -rf "${work_dir}"' EXIT

awk -v dir="${work_dir}" '
  BEGIN { n = 0; out = sprintf("%s/%03d.yaml", dir, n) }
  /^---[[:space:]]*$/ { n++; out = sprintf("%s/%03d.yaml", dir, n); next }
  { print > out }
'

patch_file="${work_dir}/sidecar-patch.json"
cat >"${patch_file}" <<PATCH
{
  "spec": {
    "template": {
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

  if [ "${kind}" = "Deployment" ] && [ "${name}" = "ate-api-server" ]; then
    kubectl patch --local --filename="${doc}" --type=strategic --patch-file="${patch_file}" --output=yaml
  else
    cat "${doc}"
  fi
done
