# Runtime

## Backstage

Backstage runs in the primary `us-east1-b` cluster outside the mesh, behind its own GKE HTTPS ingress. Its database is declared in the Factory team tfvars. Each environment needs its own GitHub App; local development reuses the Sandbox app. For discovery, grant organization Members read and repository Contents, Metadata, and Commit statuses read. For repository-creating templates, grant the additional permissions described in the [Backstage GitHub App guidance](https://backstage.io/docs/integrations/github/github-apps/#app-permissions); limit installations and permissions to the intended scope. Configure its JSON webhook to `https://<backstage-host>/api/events/http/github`, with the corresponding secret and push, repository, installation, organization, team, and membership events. authentik provides sign-in for internal users; admitted users have the example's allow-all Backstage permissions. TechDocs publishing is not configured.

The `Publish Backstage image` workflow publishes the selected commit to the target environment's standard registry and reports its digest. Configure GitHub environment variables `REGISTRY_WORKLOAD_IDENTITY_PROVIDER`, `REGISTRY_PUBLISHER_SERVICE_ACCOUNT`, and `BACKSTAGE_PUSH_REGISTRY` from Assembly's `github_registry_publishers` and `artifact_registries` outputs. Set each environment's GitHub App ID and client ID in the Factory team tfvars. In Floor's bootstrap namespace, create the `floor-backstage-image` ConfigMap with `image_digest` equal to that `sha256:...` digest and the `floor-backstage-github-app` Secret with `github_app_client_secret`, `github_app_private_key`, and `github_app_webhook_secret`. Keep secrets out of Git. Apply the Sandbox Floor stages through the normal reviewed plan flow.

Runtime is disposable. It is split into two stages per zone, each with its own Floor object
and state:

| Stage | Path | Workspace | Purpose |
| --- | --- | --- | --- |
| `cluster` | `tofu/runtime/regional` | `<zone>-runtime-<environment>` | GKE cluster for the zone |
| `workloads` | `tofu/runtime/workloads` | `<zone>-workloads-<environment>` | Kubernetes ecosystem running on the cluster |

Both stages read their zone's Assembly `runtime_networks` output. Sandbox runs `us-east1-b`
and `us-east4-a`. Every plan is reviewed and approved through Floor.

## Tear down and recreate

`bootstrap/runtime.sh` tears down and rebuilds the Runtime through the Floor.

```shell
bootstrap/runtime.sh sandbox status    # objects, pending plans, destroy/suspend flags
bootstrap/runtime.sh sandbox down      # fast: delete clusters, stop Cloud SQL, drop zonal state
bootstrap/runtime.sh sandbox destroy   # graceful: reviewed destroy plans, dependents first
bootstrap/runtime.sh sandbox up        # start Cloud SQL, recreate in dependency order
bootstrap/runtime.sh sandbox config    # openbao-config, after openbao is initialised
```

`down` suspends the zonal objects and both configuration stages, deletes the clusters (which
removes everything inside them), stops Cloud SQL and deletes the zonal state, so `up` creates
from scratch; each plan on `up` is shown and approved only when you type its hash prefix back.
`destroy` is the slow path that reviews every destroy plan. Assembly and the global stages are
untouched, and authentik's data survives in Cloud SQL; OpenBao data does not, so initialise and
unseal it after `up`, refresh the `floor-openbao-auth` secret, then run
`config`. Scale-to-zero is tracked in
[#3](https://github.com/osinfra-io/factory/issues/3). The `runtime_enabled` variable remains
available to disable a stage through its tfvars.

## Tests

Run the mocked tests from the repository root:

```shell
TF_WORKSPACE=us-east1-b-runtime-sandbox tofu -chdir=tofu/runtime/regional test
```

## Future work

kagent has a Factory module and local test fixture only. It is not deployed to Sandbox
because pneuma has no equivalent.
