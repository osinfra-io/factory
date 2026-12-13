#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
source "${SCRIPT_DIR}/../shared/cluster.sh"

assert_docker_desktop_kind_cluster
assert_local_gateway_stack_owner
require_local_owned_namespace backstage
kubectl rollout status statefulset/backstage-postgres --namespace=backstage --timeout=180s
kubectl rollout status deployment/backstage --namespace=backstage --timeout=180s
wait_for_route_parent backstage backstage gateway istio-ingress

local_email="$(git -C "${SCRIPT_DIR}/../.." config user.email | tr '[:upper:]' '[:lower:]')"
[ -n "${local_email}" ] || { echo "Set git user.email to the local Google test identity." >&2; exit 1; }
email_hash="$(printf '%s' "${local_email}" | sha256sum | cut -c1-56)"
catalog_ready=false
for _ in $(seq 1 60); do
  if count="$(kubectl exec --namespace=backstage statefulset/backstage-postgres -- \
    psql -U postgres -d backstage_plugin_catalog -At -c "
      SELECT count(*) FROM final_entities WHERE entity_ref IN (
        'group:default/factory',
        'domain:default/engineering-experience',
        'system:default/backstage',
        'component:default/backstage',
        'api:default/backstage-software-catalog-api'
      )
      AND CASE entity_ref
        WHEN 'group:default/factory' THEN
          final_entity::jsonb #>> '{metadata,annotations,github.com/team-slug}' = 'osinfra-io/factory'
        WHEN 'domain:default/engineering-experience' THEN
          final_entity::jsonb #>> '{spec,owner}' = 'group:default/factory'
        WHEN 'system:default/backstage' THEN
          final_entity::jsonb #>> '{spec,owner}' = 'group:default/factory'
          AND final_entity::jsonb #>> '{spec,domain}' = 'engineering-experience'
        WHEN 'component:default/backstage' THEN
          final_entity::jsonb #>> '{spec,owner}' = 'group:default/factory'
          AND final_entity::jsonb #>> '{spec,system}' = 'backstage'
          AND final_entity::jsonb #>> '{metadata,annotations,github.com/project-slug}' = 'osinfra-io/factory'
        WHEN 'api:default/backstage-software-catalog-api' THEN
          final_entity::jsonb #>> '{spec,owner}' = 'group:default/factory'
          AND final_entity::jsonb #>> '{spec,system}' = 'backstage'
          AND length(final_entity::jsonb #>> '{spec,definition}') > 0
        ELSE false
      END
      AND (
        SELECT count(*) FROM final_entities
        WHERE entity_ref LIKE 'user:%'
          AND final_entity::jsonb->'metadata'->'annotations'->>'osinfra.io/email-${email_hash}' = 'verified'
      ) = 1
      AND NOT EXISTS (
        SELECT 1 FROM final_entities WHERE entity_ref = 'group:factory/owners'
      )
      AND EXISTS (
        SELECT 1 FROM relations
        WHERE source_entity_ref = 'component:default/backstage'
          AND type = 'ownedBy'
          AND target_entity_ref = 'group:default/factory'
      )
    ")" && [ "${count}" = "5" ]; then
    catalog_ready=true
    break
  fi
  sleep 2
done
[ "${catalog_ready}" = true ] || { echo "Backstage catalog entities or the unique local GitHub user did not finish processing." >&2; exit 1; }

mesh="$(kubectl get namespace backstage --output='jsonpath={.metadata.labels.istio\.io/dataplane-mode}')"
[ "${mesh}" != "ambient" ] || { echo "Backstage must not be enrolled in ambient mesh." >&2; exit 1; }
for _ in $(seq 1 30); do
  if curl --noproxy '*' --cacert "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
    --fail --silent --show-error --connect-timeout 2 --max-time 5 \
    https://backstage.localhost/.backstage/health/v1/readiness >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

curl --noproxy '*' --cacert "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
  --fail --silent --show-error https://backstage.localhost/.backstage/health/v1/readiness >/dev/null
curl --noproxy '*' --cacert "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
  --fail --silent --show-error https://backstage.localhost/ >/dev/null
status="$(curl --noproxy '*' --cacert "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
  --silent --show-error --output /dev/null --write-out '%{http_code}' \
  https://backstage.localhost/api/catalog/entities)"
[ "${status}" = "401" ] || { echo "Expected anonymous catalog access to return 401; got ${status}." >&2; exit 1; }
headers="$(curl --noproxy '*' --cacert "${SCRIPT_DIR}/../istio/.work/gateway-localhost.crt" \
  --fail --silent --show-error --output /dev/null --dump-header - \
  'https://backstage.localhost/api/auth/oidc/start?env=factory&origin=https%3A%2F%2Fbackstage.localhost')"
if ! grep --quiet --ignore-case '^HTTP/[^ ]* 302' <<<"${headers}" ||
  ! grep --quiet --ignore-case '^location: https://authentik\.localhost/.*redirect_uri=https%3a%2f%2fbackstage\.localhost%2fapi%2fauth%2foidc%2fhandler%2fframe' <<<"${headers}" ||
  ! grep --quiet --ignore-case '^location: .*scope=[^&]*offline_access' <<<"${headers}"; then
  echo "Backstage OIDC did not request offline access with the expected callback." >&2
  exit 1
fi
echo "Backstage local checks passed. Browser sign-in remains a separate manual check."
