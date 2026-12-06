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

These stages use separate workspaces and state. Regional clusters depend on
Assembly, and the Floor configuration declares dependencies between service
stages. Plans require review and approval before applying; the configuration
alone does not indicate whether a stage has been applied.

Flux's non-mesh UI uses a dedicated GKE HTTPS ingress with HTTPS backends,
following OpenBao's ingress boundary, and native authentik OIDC. Zonal ingress
references pre-shared Google-managed certificates so HTTP stays disabled during
initial provisioning. Its shared
hostname targets the `us-east1-b` config-cluster UI; that cluster's zonal login
uses the shared canonical URL so in-memory sessions stay on one server.
Other zonal hostnames use their own UI sessions. TLS encrypts each network hop;
it is not passthrough and does not enable Google backend certificate validation.
The reusable kagent module and local fixture support HTTPS with authentik
oauth2-proxy; a complete Google kagent deployment is not declared.
