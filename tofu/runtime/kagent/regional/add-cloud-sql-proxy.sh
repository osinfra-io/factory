#!/usr/bin/env sh

set -euo pipefail

# Helm post-renderer: patches a Cloud SQL Auth Proxy sidecar and a credential checksum annotation
# into the kagent controller Deployment's pod template, and the Workload Identity annotation into
# its ServiceAccount. The upstream kagent chart has no extraContainers or serviceAccount
# annotations hook (unlike authentik's chart), so this patch targets those two resources by kind
# and name; every other rendered manifest passes through unchanged. The checksum annotation
# changes whenever the owner/read-write connection strings change, forcing a rollout so running
# pods pick up rotated credentials instead of continuing to use ones the setup Job has already
# replaced in PostgreSQL. The tf-runner image this script runs in has no kubectl, jq, or yq, so
# the patches below are applied with awk instead of `kubectl patch --local`. Modeled on
# agent-substrate's add-cloud-sql-proxy.sh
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

# Appends the cloud-sql-proxy initContainer to the Deployment's pod template (creating the
# initContainers key if the chart's template has none) and stamps the checksum annotation onto
# the pod template's metadata (creating the annotations key if the chart's template has none).
# Both blocks are found and bounded by indentation alone, since `helm template` always renders
# with a fixed two-space step: template.metadata and template.spec sit at 4 spaces, and their
# direct children (annotations, initContainers, containers, ...) sit at 6 spaces.
deployment_patch_file="${work_dir}/deployment-patch.awk"
cat >"${deployment_patch_file}" <<'AWK'
function indent(s) { match(s, /^ */); return RLENGTH }
function sp(n) { r = ""; for (k = 0; k < n; k++) r = r " "; return r }
{ L[NR] = $0 }
END {
  n = NR

  template_start = 0
  meta_start = 0
  spec_start = 0
  for (i = 1; i <= n; i++) {
    if (!template_start && L[i] ~ /^  template:$/) { template_start = i; continue }
    if (template_start && !meta_start && L[i] ~ /^    metadata:$/) { meta_start = i; continue }
    if (template_start && !spec_start && L[i] ~ /^    spec:$/) { spec_start = i; continue }
  }

  # The template.metadata block ends where the template.spec block begins.
  meta_end = spec_start - 1
  while (meta_end > meta_start && L[meta_end] ~ /^[ \t]*$/) meta_end--

  # The template.spec block ends at the next line outside it (indent < 4), or at EOF.
  spec_end = n
  for (i = spec_start + 1; i <= n; i++) {
    if (indent(L[i]) < 4 && L[i] !~ /^[ \t]*$/) { spec_end = i - 1; break }
  }
  while (spec_end > spec_start && L[spec_end] ~ /^[ \t]*$/) spec_end--

  ann_line = 0
  for (i = meta_start + 1; i <= meta_end; i++) {
    if (L[i] ~ /^      annotations:$/) { ann_line = i; break }
  }

  initc_line = 0
  containers_line = 0
  for (i = spec_start + 1; i <= spec_end; i++) {
    if (L[i] ~ /^      initContainers:$/) { initc_line = i }
    if (L[i] ~ /^      containers:$/) { containers_line = i }
  }

  if (ann_line > 0) {
    ann_ins_idx = ann_line
    ann_ins_text = sp(8) "checksum/postgres-credentials: \"" checksum "\""
  } else {
    ann_ins_idx = meta_end
    ann_ins_text = sp(6) "annotations:\n" sp(8) "checksum/postgres-credentials: \"" checksum "\""
  }

  if (initc_line > 0) {
    # Append after the existing initContainers, matching their indentation, mirroring how a
    # strategic merge patch would merge a single-entry list by the "name" merge key.
    item_indent = indent(L[initc_line + 1])
    list_end = spec_end
    for (i = initc_line + 1; i <= spec_end; i++) {
      if (indent(L[i]) == 6 && L[i] !~ /^      -/) { list_end = i - 1; break }
    }
    initc_ins_idx = list_end
  } else {
    item_indent = 6
    initc_ins_idx = containers_line - 1
  }

  block = sp(item_indent) "- name: cloud-sql-proxy\n" \
    sp(item_indent + 2) "image: " image "\n" \
    sp(item_indent + 2) "restartPolicy: Always\n" \
    sp(item_indent + 2) "args:\n" \
    sp(item_indent + 2) "- --private-ip\n" \
    sp(item_indent + 2) "- --quiet\n" \
    sp(item_indent + 2) "- --structured-logs\n" \
    sp(item_indent + 2) "- --port=5432\n" \
    sp(item_indent + 2) "- --health-check\n" \
    sp(item_indent + 2) "- --http-address=0.0.0.0\n" \
    sp(item_indent + 2) "- --http-port=9801\n" \
    sp(item_indent + 2) "- \"" conn "\"\n" \
    sp(item_indent + 2) "securityContext:\n" \
    sp(item_indent + 4) "runAsNonRoot: true\n" \
    sp(item_indent + 2) "startupProbe:\n" \
    sp(item_indent + 4) "httpGet:\n" \
    sp(item_indent + 6) "path: /startup\n" \
    sp(item_indent + 6) "port: 9801\n" \
    sp(item_indent + 4) "periodSeconds: 1\n" \
    sp(item_indent + 4) "failureThreshold: 60"

  if (initc_line == 0) {
    block = sp(6) "initContainers:\n" block
  }

  for (i = 1; i <= n; i++) {
    print L[i]
    if (i == ann_ins_idx) print ann_ins_text
    if (i == initc_ins_idx) print block
  }
}
AWK

# Adds the Workload Identity annotation to the ServiceAccount's metadata (creating the
# annotations key if the chart's ServiceAccount template has none), found and bounded the same
# way: metadata's direct children sit at 2 spaces.
service_account_patch_file="${work_dir}/service-account-patch.awk"
cat >"${service_account_patch_file}" <<'AWK'
{ L[NR] = $0 }
END {
  n = NR
  meta_line = 0
  ann_line = 0
  boundary = n + 1
  for (i = 1; i <= n; i++) {
    if (!meta_line && L[i] ~ /^metadata:$/) { meta_line = i; continue }
    if (meta_line && i > meta_line) {
      if (L[i] ~ /^[^ ]/) { boundary = i; break }
      if (L[i] ~ /^  annotations:$/) { ann_line = i }
    }
  }
  end = boundary - 1
  while (end > meta_line && L[end] ~ /^[ \t]*$/) end--

  if (ann_line > 0) {
    ins_idx = ann_line
    ins_text = "    " key ": \"" value "\""
  } else {
    ins_idx = end
    ins_text = "  annotations:\n    " key ": \"" value "\""
  }
  for (i = 1; i <= n; i++) {
    print L[i]
    if (i == ins_idx) print ins_text
  }
}
AWK

first=1
for doc in "${work_dir}"/*.yaml; do
  [ -s "${doc}" ] || continue

  # A document that is only comments (e.g. Helm's "# Source: ..." header for a template gated by a
  # false condition) has no object to patch; pass it through unchanged.
  if ! grep -q '^kind:' "${doc}"; then
    if [ "${first}" -eq 0 ]; then
      echo "---"
    fi
    first=0
    cat "${doc}"
    continue
  fi

  kind=$(sed -n 's/^kind: *//p' "${doc}" | head -n1)
  name=$(sed -n 's/^  name: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "${doc}" | head -n1)

  if [ "${first}" -eq 0 ]; then
    echo "---"
  fi
  first=0

  if [ "${kind}" = "Deployment" ] && [ "${name}" = "kagent-controller" ]; then
    awk -v checksum="${postgres_credentials_checksum}" -v image="${cloud_sql_proxy_image}" -v conn="${cloud_sql_connection_name}" -f "${deployment_patch_file}" "${doc}"
  elif [ "${kind}" = "ServiceAccount" ] && [ "${name}" = "kagent-controller" ]; then
    awk -v key="iam.gke.io/gcp-service-account" -v value="${cloud_sql_service_account_email}" -f "${service_account_patch_file}" "${doc}"
  else
    cat "${doc}"
  fi
done
