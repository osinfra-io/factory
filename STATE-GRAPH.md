# State graph (future work)

## Problem

Factory stages (bootstrap, foundation, assembly, and runtime) run in a fixed order. Today that order is declared with Flux/tofu-controller `dependsOn`, which means only "wait until X is Ready". It does not say whether a run actually needed anything from X.

Understanding dependencies is central to Factory. For example, an assembly run should be able to show that it needed nothing from bootstrap or foundation in that run.

## Current state

- `dependsOn` is declared ordering only.
- Floor lists it per workspace (`dependsOn`), and the CLI shows what an approved plan is waiting on.
- Nothing records which upstream outputs or remote state a plan actually read, or whether they changed.

## Sandbox deployment workspaces

This diagram shows Sandbox workspaces and the deployment order declared by Floor
`dependsOn`. Arrows point from prerequisite to dependent. These are ordering
dependencies, not a complete graph of remote-state reads.

```mermaid
flowchart TD
  boot["bootstrap-sandbox"]
  foundation["foundation-main-sandbox"]
  assembly["assembly-main-sandbox"]
  assembly1["us-east1-assembly-sandbox"]
  assembly4["us-east4-assembly-sandbox"]
  trust["runtime-sandbox"]
  ig["runtime-istio-sandbox"]
  ag["runtime-authentik-sandbox"]
  ac["runtime-authentik-config-sandbox"]
  oc["runtime-openbao-config-sandbox"]

  r1["us-east1-b-runtime-sandbox"]
  on1["us-east1-b-runtime-onboarding-sandbox"]
  cm1["us-east1-b-runtime-cert-manager-sandbox"]
  csr1["us-east1-b-runtime-cert-manager-istio-csr-sandbox"]
  i1["us-east1-b-runtime-istio-sandbox"]
  mesh1["us-east1-b-runtime-istio-multicluster-sandbox"]
  im1["us-east1-b-runtime-istio-manifests-sandbox"]
  gate1["us-east1-b-runtime-opa-gatekeeper-sandbox"]
  gt1["us-east1-b-runtime-opa-gatekeeper-templates-sandbox"]
  gc1["us-east1-b-runtime-opa-gatekeeper-constraints-sandbox"]
  gw1["us-east1-b-runtime-agentgateway-sandbox"]
  gm1["us-east1-b-runtime-agentgateway-manifests-sandbox"]
  ob1["us-east1-b-runtime-openbao-sandbox"]
  au1["us-east1-b-runtime-authentik-sandbox"]
  health1["us-east1-b-runtime-factory-health-sandbox"]

  r4["us-east4-a-runtime-sandbox"]
  on4["us-east4-a-runtime-onboarding-sandbox"]
  cm4["us-east4-a-runtime-cert-manager-sandbox"]
  csr4["us-east4-a-runtime-cert-manager-istio-csr-sandbox"]
  i4["us-east4-a-runtime-istio-sandbox"]
  mesh4["us-east4-a-runtime-istio-multicluster-sandbox"]
  im4["us-east4-a-runtime-istio-manifests-sandbox"]
  gate4["us-east4-a-runtime-opa-gatekeeper-sandbox"]
  gt4["us-east4-a-runtime-opa-gatekeeper-templates-sandbox"]
  gc4["us-east4-a-runtime-opa-gatekeeper-constraints-sandbox"]
  gw4["us-east4-a-runtime-agentgateway-sandbox"]
  gm4["us-east4-a-runtime-agentgateway-manifests-sandbox"]
  ob4["us-east4-a-runtime-openbao-sandbox"]
  au4["us-east4-a-runtime-authentik-sandbox"]
  health4["us-east4-a-runtime-factory-health-sandbox"]

  boot --> foundation
  foundation --> assembly
  assembly --> assembly1
  assembly --> assembly4
  assembly1 --> r1
  assembly4 --> r4
  r4 --> r1
  assembly1 --> ag
  ig --> ag
  r1 --> on1
  r4 --> on4
  on1 --> cm1
  on4 --> cm4
  cm1 --> csr1
  cm4 --> csr4
  trust --> csr1
  trust --> csr4
  csr1 --> i1
  csr4 --> i4
  ig --> i1
  ig --> i4
  i1 --> mesh1
  i4 --> mesh1
  i1 --> mesh4
  i4 --> mesh4
  cm1 --> gate1
  cm4 --> gate4
  gate1 --> gt1
  gate4 --> gt4
  gt1 --> gc1
  gt4 --> gc4
  i1 --> gw1
  i4 --> gw4
  gw1 --> gm1
  gw4 --> gm4
  cm1 --> ob1
  cm4 --> ob4
  ig --> ob1
  ig --> ob4
  i1 --> au1
  i4 --> au4
  ag --> au1
  au1 --> au4
  gw1 --> im1
  gw4 --> im4
  au1 --> im1
  au4 --> im4
  im1 --> health1
  im4 --> health4
  im1 --> ac
  im4 --> ac
  ac --> oc
  ob1 --> oc
```

## Example: changing one Runtime stage

Changing only `authentik-config` shows the gap. Every push gives all Floor objects a new source revision, so each one re-plans, and a stage behind an unready dependency waits (`DependencyNotReady`). Unchanged stages produce no-op plans that need no approval, and only `authentik-config` is reviewed and approved. Today the operator must know this; the graph should show which upstream stages a run read (`istio-global`, `authentik-global`) and that none of their values changed, so the rest of the chain is visibly irrelevant.

## Direction

- **Floor API owns the graph data.** It already flattens Terraform objects. It should add per-run `reads` (upstream outputs or state a plan consumed) and `changed` (whether those inputs differ from the previous run).
- **Capture at plan time.** Compare upstream values read by a plan with the previous run. The plan JSON lists data-source reads but not which upstream state they came from, so the runner or Floor must record this.
- **Store per-run metadata** on the Terraform object (annotation or status) or a small run record. Design this with the Runtime layer so it is not Sandbox-only.
- **The CLI only renders** the graph; it does not compute it.

## When

Not yet. Do this once Floor has a place to store per-run metadata.
