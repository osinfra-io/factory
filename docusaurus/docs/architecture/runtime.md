---
sidebar_label: Runtime
description: Runtime's current GKE workspace scope and dependencies.
---

# Runtime

Runtime provides GKE clusters and workload capabilities for the locations
requested in team configuration. The `tofu/runtime/` root defines a shared
certificate authority for each environment.

## Cluster

`tofu/runtime/regional/` creates the GKE cluster for a zone, reading that
region's Assembly `runtime_networks` output. Its workspace is named
`<zone>-runtime-<environment>`. The checked-in Sandbox Floor configuration
declares clusters for `us-east1-b` and `us-east4-a`.

## Workload stages

Each workload lives under `tofu/runtime/<stage>/`, but the directory Floor
actually applies as a deployment root varies by stage: some apply directly
from `tofu/runtime/<stage>/` (for example `onboarding` and
`factory-health`, which are zonal only), some only from a `regional/`
submodule (for example `cert-manager`, `opa-gatekeeper`, `agentgateway`,
`flux`, and `openbao`), and others have both a shared root and a zonal
`regional/` submodule (for example `istio`, `authentik`, `backstage`, and
`agent-substrate`). Each deployment root uses a separate workspace and
state, named from its path and suffixed with the environment; zonal
workspaces are also prefixed with the zone, for example `runtime-sandbox`
(the shared certificate authority, applied from `tofu/runtime/`) and
`us-east1-b-runtime-istio-multicluster-sandbox`.

The following groups organize stages by capability, not by apply order.
Floor's configured dependencies between stages do not follow this grouping;
for example, the Istio manifests stage depends on both `agentgateway` and
`authentik`, which appear in later groups below.

### Platform foundation

`onboarding`, `cert-manager`, and its `istio-csr` integration. Onboarding
configures each zonal cluster's platform namespaces before other stages
deploy into it; it does not create workload identity bindings — those are
created by the workload stages that need them, such as `authentik` and
`backstage`. cert-manager and istio-csr issue and rotate workload
certificates from the shared certificate authority.

### Mesh and connectivity

`istio` and its `regional`, `multicluster`, and `manifests` submodules.
Istio provides the service mesh, ambient mTLS, and gateway configuration
shared across zones. A dedicated multicluster ingress and managed SSL
certificates expose the mesh gateway; OpenBao uses its own separate global
multicluster ingress rather than routing through the mesh gateway.

### Policy enforcement

`opa-gatekeeper` and its `templates` and `constraints` submodules. OPA
Gatekeeper enforces Kubernetes admission policy per zonal cluster, reading
images from the cluster's artifact registry.

### Identity and secrets

`authentik` and `openbao`, each with a `config` submodule for post-apply
configuration. authentik is the identity provider, backed by its own Cloud
SQL database through a dedicated Cloud SQL Auth Proxy service account bound
via workload identity; it issues the OIDC clients that OpenBao and other
workloads use for sign-in. OpenBao provides secrets management, configured
per environment with OIDC authentication against authentik and team-scoped
identity groups and policies.

### Agent workloads

`agentgateway` and `agent-substrate`. agentgateway provides the gateway and
policy configuration for agent traffic within each zone. agent-substrate
provisions the Postgres-backed namespace and GCS snapshot object store
infrastructure consumed by agent workloads.

### Operations

`factory-health` and `flux`. factory-health is a small diagnostic workload
deployed per zone to verify in-cluster connectivity, reachable only from the
Istio service account principals it allowlists. The Flux stage installs the
Flux Operator and its OIDC/RBAC configuration per cluster, authenticating
admins and readers through authentik OIDC. A second, `flux-manifests` stage
per zone invokes `tofu/modules/kubernetes/flux/regional/manifests` to create
the `FluxInstance` resource, which rolls out this cluster's own Flux
distribution (independent of the Floor's Flux on docker-desktop). It
currently reconciles a placeholder, resource-free path
(`floor/config/runtime-flux`) on `refs/heads/main`; workload Git sync content
for this cluster-local Flux instance is not yet designed.

### Developer portal

`backstage`. Backstage runs in the primary `us-east1-b` cluster outside the
service mesh, behind its own GKE HTTPS ingress. `tofu/runtime/backstage`
provisions its Cloud SQL database and user, a Cloud SQL Auth Proxy service
account bound through workload identity, and generated database and
session passwords. Each environment needs its own GitHub App for discovery
and repository webhooks; authentik provides sign-in for internal users.
TechDocs publishing is not configured.

## Review and approval

Regional clusters depend on Assembly. Plans require review and approval
before applying; the configuration alone does not indicate whether a stage
has been applied. See the
[Runtime README](https://github.com/osinfra-io/factory/blob/main/tofu/runtime/README.md)
for the Floor tear-down and recreate workflow.
