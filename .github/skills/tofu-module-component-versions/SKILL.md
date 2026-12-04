---
name: tofu-module-component-versions
description: Check or update upstream component versions pinned by Factory's Kubernetes modules.
---

# Update module component versions

Update component version defaults directly in Factory's `tofu/modules/` tree. Unless asked to check only, compare and update every outdated entry in the registry below. Do not create per-module branches or pull requests, tag releases, or propagate module source pins.

## Version registry

| Component | Module variable | Local file(s) | Upstream repository | Stored format |
| --- | --- | --- | --- | --- |
| cert-manager | `cert_manager_version` | `tofu/modules/kubernetes/cert-manager/regional/variables.tofu` | `cert-manager/cert-manager` | Strip leading `v` |
| cert-manager istio-csr | `cert_manager_istio_csr_version` | `tofu/modules/kubernetes/cert-manager/regional/istio-csr/variables.tofu` | `cert-manager/istio-csr` | Strip leading `v` |
| Istio | `istio_version` | `tofu/modules/kubernetes/istio/regional/versions.tofu`, `tofu/modules/kubernetes/istio/regional/runtime/versions.tofu` | `istio/istio` | Strip leading `v` |
| OPA Gatekeeper | `gatekeeper_version` | `tofu/modules/kubernetes/opa-gatekeeper/regional/variables.tofu` | `open-policy-agent/gatekeeper` | Keep leading `v` |
| OpenBao Helm chart | `openbao_version` | `tofu/modules/kubernetes/openbao/regional/variables.tofu` | `openbao/openbao-helm` | Strip leading `openbao-` |
| agentgateway Helm chart | `agentgateway_version` | `tofu/modules/kubernetes/agentgateway/regional/variables.tofu` | `agentgateway/agentgateway` | Keep leading `v` |
| authentik | `authentik_version` | `tofu/modules/kubernetes/authentik/regional/variables.tofu` | `goauthentik/authentik` | Strip leading `version/` |
| Cloud SQL Auth Proxy image | `cloud_sql_proxy_image` | `tofu/modules/kubernetes/authentik/regional/variables.tofu` | `GoogleCloudPlatform/cloud-sql-proxy` | Keep the image repository; set the tag to the release version without leading `v` |
| Flux Operator Helm chart | `chart_version` | `tofu/modules/kubernetes/flux/regional/variables.tofu` | `controlplaneio-fluxcd/flux-operator` | Strip leading `v` |
| Flux distribution | `distribution_version` | `tofu/modules/kubernetes/flux/regional/manifests/variables.tofu` | `fluxcd/flux2` | Preserve the configured `major.minor.x` range; compare with the latest release in that series |
| kagent Helm chart | `kagent_version` | `tofu/modules/kubernetes/kagent/regional/variables.tofu` | `kagent-dev/kagent` | Strip leading `v` |
| Agent Substrate charts and worker image | `substrate_version` | `tofu/modules/kubernetes/agent-substrate/regional/variables.tofu`, `tofu/modules/kubernetes/kagent/regional/variables.tofu` | `agent-substrate/substrate` | Strip leading `v`; the worker image tag adds `v` |

## Check versions

Read each current default from its variable declaration and query the corresponding upstream GitHub release. Preserve range semantics for Flux distribution: compare its configured `major.minor.x` range to the newest release in that series rather than replacing it with an exact patch.

```bash
rg -n -A5 'variable "(cert_manager_version|cert_manager_istio_csr_version|istio_version|gatekeeper_version|openbao_version|agentgateway_version|authentik_version|cloud_sql_proxy_image|chart_version|distribution_version|kagent_version|substrate_version)"' tofu/modules/kubernetes --glob '!**/.terraform/**'

gh release view --repo cert-manager/cert-manager --json tagName --jq '.tagName | ltrimstr("v")'
gh release view --repo cert-manager/istio-csr --json tagName --jq '.tagName | ltrimstr("v")'
gh release view --repo istio/istio --json tagName --jq '.tagName | ltrimstr("v")'
gh release view --repo open-policy-agent/gatekeeper --json tagName --jq '.tagName'
gh release view --repo openbao/openbao-helm --json tagName --jq '.tagName | sub("^openbao-"; "")'
gh release view --repo agentgateway/agentgateway --json tagName --jq '.tagName'
gh release view --repo goauthentik/authentik --json tagName --jq '.tagName | sub("^version/"; "")'
gh release view --repo GoogleCloudPlatform/cloud-sql-proxy --json tagName --jq '.tagName | ltrimstr("v")'
gh release view --repo controlplaneio-fluxcd/flux-operator --json tagName --jq '.tagName | ltrimstr("v")'
gh release list --repo fluxcd/flux2 --json tagName --limit 100
gh release view --repo kagent-dev/kagent --json tagName --jq '.tagName | ltrimstr("v")'
gh release view --repo agent-substrate/substrate --json tagName --jq '.tagName | ltrimstr("v")'
```

For Flux distribution, select the newest release whose tag matches the currently configured series (for the present `2.10.x` default, tags matching `v2.10.*`). If asked to check only, report `Component | Variable | Current | Latest | Update?` rows and do not edit files. If an upstream query fails, report the error and do not guess a version.

## Update and validate

If asked to update, change only outdated defaults in the listed local files. Do not change chart configuration or unrelated module inputs.

Run formatting on the changed files:

```bash
tofu fmt -check \
  tofu/modules/kubernetes/cert-manager/regional/variables.tofu \
  tofu/modules/kubernetes/cert-manager/regional/istio-csr/variables.tofu \
  tofu/modules/kubernetes/istio/regional/versions.tofu \
  tofu/modules/kubernetes/istio/regional/runtime/versions.tofu \
  tofu/modules/kubernetes/opa-gatekeeper/regional/variables.tofu \
  tofu/modules/kubernetes/openbao/regional/variables.tofu \
  tofu/modules/kubernetes/agentgateway/regional/variables.tofu \
  tofu/modules/kubernetes/authentik/regional/variables.tofu \
  tofu/modules/kubernetes/flux/regional/variables.tofu \
  tofu/modules/kubernetes/flux/regional/manifests/variables.tofu \
  tofu/modules/kubernetes/kagent/regional/variables.tofu \
  tofu/modules/kubernetes/agent-substrate/regional/variables.tofu
```

Run `tofu test` from each affected module root that has tests:

```bash
(cd tofu/modules/kubernetes/cert-manager && tofu test)
(cd tofu/modules/kubernetes/istio && tofu test)
(cd tofu/modules/kubernetes/opa-gatekeeper && tofu test)
(cd tofu/modules/kubernetes/openbao && tofu test)
(cd tofu/modules/kubernetes/agentgateway && tofu test)
(cd tofu/modules/kubernetes/authentik && tofu test)
(cd tofu/modules/kubernetes/flux && tofu test)
(cd tofu/modules/kubernetes/kagent && tofu test)
(cd tofu/modules/kubernetes/agent-substrate && tofu test)
```

Only test affected modules whose defaults changed. These are mocked module tests; do not run the local Kubernetes test stack for a version-only update. Review the diff to confirm it changes only intended defaults. Summarize changed variables with old and new values and report the checks performed.
