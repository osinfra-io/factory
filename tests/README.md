# Local tests

The fail-fast gate for Factory: run cert-manager, OPA Gatekeeper, authentik, Istio ambient, agentgateway, Agent Substrate, kagent, OpenBao, and Floor together on a dedicated Docker Desktop Kind cluster so cross-component changes break here, before they are committed and pushed to the first real Google environment. It runs on a developer machine rather than in CI; the module mock tests and Go unit tests run separately under pre-commit.

Factory composes its local modules, so everything cross-cutting lives here: the shared ingress gateway and TLS certificate, browser-auth policies and routes (rendered by the `gateway-auth` module), the diagnostic workload, the ownership marker, and the holistic verifiers.

## Layout

| Path | Purpose |
| --- | --- |
| `setup.sh`, `verify.sh` | Stack entry points: onboarding → cert-manager → OPA Gatekeeper → Istio → factory-health → authentik → agentgateway → Agent Substrate → kagent → OpenBao → Floor |
| `shared/` | Preflight/ownership and cluster guard shell helpers |
| `cmd/`, `internal/` | Go module (`go run -C tests ./cmd/<tool>`) for the verifiers, authentik bootstrap wait, and feature-gate edits; `internal/local/hostnames.txt` is the hostname list and `internal/scripts/` holds Go tests that exercise the shell scripts |
| `onboarding/`, `cert-manager/`, `opa-gatekeeper/`, `istio/`, `factory-health/`, `authentik/`, `agentgateway/`, `agent-substrate/`, `kagent/`, `openbao/`, `flux/` | Per-component fixtures; onboarding owns shared namespaces and OpenBao applies local OIDC and team-policy configuration |

Fixtures use the modules in this repository directly, without release pins. Generated credentials and state live in ignored `.work/` directories while the fixture cluster is owned.
The factory-health fixture builds `workloads/factory-health/`, deploys the same workload module as Runtime; the Istio manifests stage derives its route from the Factory team tfvars.

Fixture stages follow their corresponding Runtime paths where applicable, including `onboarding/`, `cert-manager/regional/` and `regional/istio-csr/`, and `opa-gatekeeper/regional/`, `regional/templates/`, and `regional/constraints/`. Onboarding reuses the Kubernetes namespace portion of the GKE onboarding module without requiring GCP credentials. Fixtures reuse Runtime modules with local execution inputs; the cloud Runtime roots themselves depend on GCP and remote state. Local Istio uses cert-manager istio-csr with a disposable root CA; its private key and encrypted state are kept under `cert-manager/.work/`. The Istio manifests stage applies Runtime's mesh-wide default-deny, strict mTLS, and gateway policies through the shared module, and owns the agentgateway admin and factory-health routes; ambient workloads need their own allow policies. The shared agentgateway-admin module also allows the agentgateway proxy to reach the controller's xDS port, and local-only workloads (authentik's PostgreSQL, factory-health's metadata mock) get same-namespace allow policies from their fixtures. OPA Gatekeeper's constraints permit Docker Desktop's `kubeadm:cluster-admins` group to manage gateway policies. Routes that need rewrites or redirects stay in `istio/routes.yaml`. The OpenBao regional stage uses a local Istio route instead of Runtime's GKE ingress. Flux uses separate `flux/regional/` and `flux/regional/manifests/` stages; it has no Runtime stage yet. Floor, shared setup, and cross-component verification do not have corresponding Runtime stages. State and credentials are disposable and live under each component's `.work/` directory.

Existing local fixtures from before the stage reorganization must be reset in Docker Desktop before setup; local state is not migrated.

## Usage

```bash
tests/setup.sh
tests/verify.sh
```

Before setup, set `TF_VAR_google_oauth_client_id` and `TF_VAR_google_oauth_client_secret`. The Google web client must allow `https://localhost/source/oauth/callback/google/`.

Backstage local development uses the Sandbox GitHub App identifiers from the Factory team tfvars. Supply its client secret, private key, and webhook secret through `TF_VAR_github_app_client_secret`, `TF_VAR_github_app_private_key`, and `TF_VAR_github_app_webhook_secret`, or through `BACKSTAGE_GITHUB_APP_CLIENT_SECRET`, `BACKSTAGE_GITHUB_APP_PRIVATE_KEY_FILE`, and `BACKSTAGE_GITHUB_APP_WEBHOOK_SECRET`; the `BACKSTAGE_` values take precedence. Keep credentials outside the repository. Local GitHub scaffolder actions are disabled, but the shared credentials retain the Sandbox app's GitHub permissions. Its ingress runs outside the mesh; the automated check uses a temporary port-forward. For browser sign-in, run `kubectl --context=docker-desktop --namespace=backstage port-forward service/backstage-ingress 8443:8443` separately and open `https://backstage.localhost:8443/`. Verify internal sign-in and external-user denial through authentik. The app webhook points to Sandbox, not local development.

On first setup, preflight checks that the `docker-desktop` Kind cluster has no non-system namespaces, Helm releases, or gateway, mesh, policy, or certificate CRDs, then records ownership automatically. If those checks pass, stale component `.work/` directories are removed before setup; this deletes local state and generated credentials, so provide OAuth variables again. Preflight preserves `.work` on an already-owned cluster and refuses an unowned cluster that is not empty.

Component scripts can be rerun individually (for example `tests/authentik/setup.sh`) while iterating.
Agent Substrate setup enables its required certificate feature gates on the dedicated single-node cluster; it can restart the node's kubelet and API server.

Full teardown must be performed in the Docker Desktop application because WSL cannot reset its Kubernetes cluster. It removes all cluster resources, not just these fixtures. Use the `local-testing` skill.

The `floor` component installs Flux through `tests/flux/setup.sh`, then installs tofu-controller with its Branch Planner off the ambient mesh in `flux-system`, scoped to the `floor-fixture` namespace. Flux runs source, kustomize, and notification controllers. Floor deploys `floor-api`, the Go MCP server behind `floor.localhost`, as the only writer of plan approvals. The Floor config is reconciled from this repository's current branch, so push that branch before setup. Setup does not open a PR. After the local checks pass, `verify.sh` opens and squash-merges a PR in `osinfra-io/factory-floor-fixture`, using `gh` with permission to write contents and create, comment on, and merge PRs under the repository's normal rules.

Flux uses the reusable Flux Operator and instance modules. Its instance configures the Git source and Kustomization; by default it reads the public Factory repository without credentials. To use a GitHub App, install an app with Contents read-only and Metadata read-only access to the configuration repository. Install the Flux CLI and set these inputs before running `tests/setup.sh` or `tests/floor/setup.sh`:

```bash
export FLOOR_GITHUB_APP_CLIENT_ID=<client-id>
export FLOOR_GITHUB_APP_INSTALLATION_OWNER=osinfra-io
export FLOOR_GITHUB_APP_PRIVATE_KEY_FILE=/path/to/private-key.pem
```

Setup creates the `flux-github-app` Kubernetes Secret after installing the operator. Alternatively, set `FLOOR_GITHUB_APP_SECRET` to the name of an existing secret in `flux-system`; when providing the three inputs above, it overrides the default secret name. Keep the chosen inputs set for subsequent setup runs, or Flux returns to public access. Keep the private key outside the repository. The module references the secret by name and does not store its contents in OpenTofu state. The Branch Planner and Floor API still use the separate `gh` token for the fixture pull-request workflow.

The Flux Web UI is exposed at `https://flux.localhost` and uses authentik OIDC plus Kubernetes impersonation. The local setup creates an authentik Flux application, maps `factory: Flux Readers` to `flux-web-user`, and maps `factory: Flux Admins` to `flux-web-admin`. Complete Google sign-in manually and verify reader access, admin actions, and denial for users outside both groups. The local test identity must match `git config user.email` and must be declared in the corresponding team group.

The OpenBao setup applies its fixture-owned OIDC and KV v2 configuration using the local authentik outputs and credentials under `.work/`. It seeds a README under the local `factory` team key and lets each team role list the top-level team names; secret values remain team-scoped. Automated verification checks OIDC settings, reader/writer/admin capabilities, top-level team listing, and cross-team denial; it uses short-lived test tokens and never prints them.

Google-backed OIDC sign-in is a separate manual developer check and is not covered by the automated verifier:

1. Open `https://openbao.localhost/ui/`, choose the OIDC login method, and complete the Google sign-in through authentik.
2. Use the CLI callback flow with a browser-enabled terminal:

   ```bash
   BAO_CACERT="$PWD/tests/istio/.work/gateway-localhost.crt" \
   BAO_ADDR=https://openbao.localhost \
   bao login -method=oidc -path=oidc role=default
   ```

3. authentik setup uses `git config user.email` as the local test identity; it must match the Google account used for sign-in. The identity is added to every sandbox application group, including Authentik Admins. Verify team-scoped access after sign-in. Automated policy checks do not prove that Google sign-in or group claims work end to end.

The local fixture reads Factory's authentik group declarations from [`tofu/foundation/teams/factory.tfvars`](../tofu/foundation/teams/factory.tfvars). The fixture's platform configuration selects the groups allowed into shared browser applications and grants instance-wide superuser access to `factory/authentik-admins`. `agentgateway.localhost` requires the managed agentgateway Admins group, `kagent.localhost` requires kagent Admins, and the local factory-health app at `dev.localhost` uses the baseline `all` group. No post-auth authorization Lua is deployed; only identity-header stripping remains.

Run the mocked authentik configuration tests against the same team file:

```bash
tofu -chdir=tests/authentik/config test \
  -var-file=../../../tofu/foundation/teams/factory.tfvars -var=environment=sandbox
```

Google users are classified as internal only when their verified email and Google Workspace `hd` claim both match `osinfra.io`; other Google users remain external. Existing accounts receive the classification on their next Google sign-in. Internal status permits access to the authentik user interface, but administrative permissions still require the declared authentik Admins group.

The shared `gateway-auth` module always exempts standard health and readiness paths, so removing `/factory-health/health` from `public_paths` does not make that endpoint protected. For configuration-parity checks, use a metadata endpoint such as `https://dev.localhost/factory-health/metadata/cluster-name` with the HTTP verifier's `--expect-status` mode.

To verify membership changes without regenerating gateway configuration, sign in at `https://agentgateway.localhost/ui/` with a declared member, then apply only the authentik configuration with the revocation flag:

```bash
bash tests/authentik/set-application-access.sh revoke
```

The helper checks fixture ownership, opens a temporary loopback admin port-forward, and uses the same provider directory, state, and variable files as setup. The existing session can retain its cached authorization for up to ten minutes plus one second. A fresh session should be denied immediately; diagnostic access at `dev.localhost` is unaffected. Restore the declared memberships with `bash tests/authentik/set-application-access.sh restore`; neither apply changes gateway configuration. This expiry bound is derived from outpost session handling and still requires live browser verification.

See the `local-testing` skill for cluster ownership and manual Google sign-in requirements.

## Hostnames and certificate

`internal/local/hostnames.txt` is the single list of local gateway hosts. The gateway certificate's subject alternative names are generated from it (plus bare `localhost` for the Google OAuth callback), and the HTTP verifier's allowlist reads it. Adding a component host means editing this list and its route, with no change in any module repository.

A wildcard `*.localhost` SAN was not used because browsers may reject wildcards directly under a single-label TLD.
