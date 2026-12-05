#!/usr/bin/env bash

set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

require_docker_desktop
require_owner
kube get service authentik-server --namespace=authentik >/dev/null
kube get service factory-health --namespace=factory-health >/dev/null
kube get gateway agentgateway-proxy --namespace=agentgateway >/dev/null
ensure_auth_resources_safe

mkdir -p "${WORK_DIR}"
tofu_init "${LOCAL_DIR}/regional/manifests" browser-auth
workspace="$(tofu -chdir="${LOCAL_DIR}/regional/manifests" workspace show)" ||
  die "Cannot inspect Istio manifests workspace"
[ "${workspace}" = default ] || die "Istio manifests require the default local workspace"
addresses="$(manifest_state_addresses)"
ensure_manifest_state_or_absent "${addresses}" 'module.istio_manifests.kubernetes_manifest.istio_http_routes["agentgateway-admin"]' httproute agentgateway-admin agentgateway
ensure_manifest_state_or_absent "${addresses}" 'module.istio_manifests.kubernetes_manifest.istio_http_routes["factory-health"]' httproute factory-health factory-health
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.agentgateway_backend httproute agentgateway-backend agentgateway
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.agentgateway_ingress httproute agentgateway-ingress agentgateway
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.authentik_outpost httproute authentik-outpost-agentgateway authentik
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.agentgateway_reference_grant referencegrant agentgateway factory-health
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.agentgateway_admin_allow authorizationpolicy agentgateway-admin-ingress agentgateway
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.agentgateway_admin_authorization authorizationpolicy agentgateway-admin agentgateway
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.agentgateway_controller_discovery authorizationpolicy agentgateway-controller-discovery agentgateway
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.agentgateway_data_allow authorizationpolicy agentgateway-data-ingress agentgateway
ensure_manifest_state_or_absent "${addresses}" kubernetes_manifest.agentgateway_data_authorization authorizationpolicy agentgateway-data agentgateway
ensure_manifest_state_or_absent "${addresses}" module.istio_manifests.kubernetes_manifest.istio_authorization_policy authorizationpolicy deny-all istio-system
ensure_manifest_state_or_absent "${addresses}" module.istio_manifests.kubernetes_manifest.istio_cluster_services_destination_rule destinationrule cluster-services istio-system
ensure_manifest_state_or_absent "${addresses}" module.istio_manifests.kubernetes_manifest.istio_gateway_authorization_policy authorizationpolicy allow-all-gateway istio-ingress
ensure_manifest_state_or_absent "${addresses}" module.istio_manifests.kubernetes_manifest.istio_kubernetes_default_destination_rule destinationrule kubernetes-default istio-system
ensure_manifest_state_or_absent "${addresses}" module.istio_manifests.kubernetes_manifest.istio_peer_authentication peerauthentication default istio-system
ensure_manifest_state_or_absent "${addresses}" kubernetes_service_v1.agentgateway_admin service agentgateway-proxy-admin agentgateway
if ! grep --fixed-strings --line-regexp --quiet -- kubernetes_namespace_v1.flux_system <<<"${addresses}"; then
  existing_namespace="$(kube get namespace flux-system --ignore-not-found --output=name)" ||
    die "Cannot inspect namespace flux-system"
  [ -z "${existing_namespace}" ] ||
    die "Existing namespace flux-system is not in the Istio manifests state; refusing to adopt it"
fi
tofu -chdir="${LOCAL_DIR}/regional/manifests" apply -auto-approve \
  -var-file="${LOCAL_DIR}/../../tofu/foundation/teams/factory.tfvars"
