---
sidebar_label: Runtime
description: Runtime's current GKE workspace scope and dependencies.
---

# Runtime

Runtime provides GKE clusters and workload capabilities for the locations
requested in team configuration. The `tofu/runtime/` root defines a shared
certificate authority for each environment. The separate
`tofu/runtime/regional/` stage creates clusters per zone, reads that region's
Assembly `runtime_networks` output, and uses workspaces named
`<zone>-runtime-<environment>`.

The checked-in Sandbox Floor configuration declares cluster workspaces for
`us-east1-b` and `us-east4-a`, plus ordered Runtime stages for:

- Cluster onboarding, cert-manager and istio-csr.
- Istio, multicluster connectivity, and workload routing manifests.
- OPA Gatekeeper, its constraint templates, and constraints.
- agentgateway, authentik, OpenBao, and the factory-health workload.
- Backstage, the internal developer portal.

These stages use separate workspaces and state. Regional clusters depend on
Assembly, and the Floor configuration declares dependencies between service
stages. Plans require review and approval before applying; the configuration
alone does not indicate whether a stage has been applied.

## Cluster onboarding, cert-manager, and istio-csr

Onboarding configures each zonal cluster's platform namespaces and workload
identity bindings before other stages deploy into it. cert-manager and its
istio-csr integration issue and rotate workload certificates from the shared
certificate authority declared at the `tofu/runtime/` root.

## Istio, multicluster connectivity, and workload routing

Istio provides the service mesh, ambient mTLS, and gateway configuration
shared across zones. A dedicated multicluster ingress and managed SSL
certificates expose the mesh gateway; OpenBao uses its own separate global
multicluster ingress rather than routing through the mesh gateway.

## OPA Gatekeeper

OPA Gatekeeper enforces Kubernetes admission policy per zonal cluster
through constraint templates and constraints, reading images from the
cluster's artifact registry.

## agentgateway, authentik, OpenBao, and factory-health

agentgateway provides the gateway and policy configuration for agent
traffic within each zone. authentik is the identity provider, backed by its
own Cloud SQL database through a dedicated Cloud SQL Auth Proxy service
account bound via workload identity; it issues the OIDC clients that other
workloads, including OpenBao, use for sign-in. OpenBao provides secrets
management, configured per environment with OIDC authentication against
authentik and team-scoped identity groups and policies. factory-health is a
small diagnostic workload deployed per zone to verify in-cluster
connectivity, reachable only from the Istio service account principals it
allowlists.

## Backstage

Backstage runs in the primary `us-east1-b` cluster outside the service mesh,
behind its own GKE HTTPS ingress. `tofu/runtime/backstage` provisions its
Cloud SQL database and user, a Cloud SQL Auth Proxy service account bound
through workload identity, and generated database and session passwords.
Each environment needs its own GitHub App for discovery and repository
webhooks; authentik provides sign-in for internal users. TechDocs publishing
is not configured.
