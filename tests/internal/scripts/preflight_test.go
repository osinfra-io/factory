package scripts

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

const preflightMock = `#!/usr/bin/env bash
tool="$(basename "$0")"
has() { local a; for a in "${ARGS[@]}"; do [ "$a" = "$1" ] && return 0; done; return 1; }
ARGS=("$@")
case "$tool" in
  docker)
    case "${1:-}" in
      inspect) echo desktop ;;
      exec) echo shared ;;
    esac ;;
  helm)
    for flag in --deployed --failed --pending --uninstalling; do
      has "$flag" || { echo "Helm query omitted release statuses" >&2; exit 1; }
    done
    if has --uninstalled || has --superseded; then
      echo "Helm query included historical releases" >&2; exit 1
    fi
    if [ "$HELM_RESULT" = error ]; then echo "Helm listing failed" >&2; exit 1; fi
    case "$HELM_RESULT" in deployed | failed | pending | uninstalling) echo existing-release ;; esac ;;
  kubectl)
    if [ "$*" = "config current-context" ]; then echo docker-desktop
    elif has --raw=/readyz; then :
    elif has nodes; then echo desktop-control-plane
    elif has configmap && has get; then
      [ -n "${OWNER:-}" ] || exit 1
      echo "$OWNER"
    elif has namespaces; then echo "default kube-system kube-public kube-node-lease local-path-storage ${EXTRA_NAMESPACE:-}"
    elif has pods,deployments,replicasets,statefulsets,daemonsets,jobs,cronjobs; then
      [ -z "${DEFAULT_WORKLOAD:-}" ] || echo "$DEFAULT_WORKLOAD"
    elif has crds; then echo "${EXISTING_CRDS:-}"
    elif has create; then touch "$CLAIM_MARKER"
    fi ;;
  *) echo "Unexpected command" >&2; exit 1 ;;
esac
`

var preflightComponents = []string{"onboarding", "cert-manager", "opa-gatekeeper", "istio", "factory-health", "authentik", "agentgateway", "backstage", "agent-substrate", "kagent", "openbao", "flux", "floor"}

func TestOnlyEmptyClusterInitializesAndCleansFixtureWorkdirs(t *testing.T) {
	source := filepath.Join(testsDir(t), "shared")
	cases := map[string]struct {
		env  []string
		want string
	}{
		"empty":            {},
		"deployed":         {[]string{"HELM_RESULT=deployed"}, "Existing Helm installations"},
		"failed":           {[]string{"HELM_RESULT=failed"}, "Existing Helm installations"},
		"pending":          {[]string{"HELM_RESULT=pending"}, "Existing Helm installations"},
		"uninstalling":     {[]string{"HELM_RESULT=uninstalling"}, "Existing Helm installations"},
		"error":            {[]string{"HELM_RESULT=error"}, "Helm listing failed"},
		"workload":         {[]string{"DEFAULT_WORKLOAD=deployment.apps/manual-app"}, "Existing workloads in the default namespace"},
		"namespace":        {[]string{"EXTRA_NAMESPACE=existing-app"}, "Existing namespace existing-app has no fixture ownership record"},
		"gateway_crd":      {[]string{"EXISTING_CRDS=gateways.gateway.networking.k8s.io"}, "Existing gateway/mesh or policy/certificate CRDs"},
		"cert_manager_crd": {[]string{"EXISTING_CRDS=certificates.cert-manager.io"}, "Existing gateway/mesh or policy/certificate CRDs"},
		"gatekeeper_crd":   {[]string{"EXISTING_CRDS=constrainttemplates.templates.gatekeeper.sh"}, "Existing gateway/mesh or policy/certificate CRDs"},
		"owned":            {[]string{"OWNER=osinfra-local-gateway-stack"}, ""},
		"foreign_owner":    {[]string{"OWNER=another-owner"}, "The cluster ownership marker belongs to another owner."},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			root := t.TempDir()
			shared := filepath.Join(root, "tests", "shared")
			copyFile(t, filepath.Join(source, "preflight.sh"), filepath.Join(shared, "preflight.sh"))
			copyFile(t, filepath.Join(source, "owner.sh"), filepath.Join(shared, "owner.sh"))
			var workdirs []string
			for _, component := range preflightComponents {
				workdir := filepath.Join(root, "tests", component, ".work")
				touch(t, filepath.Join(workdir, "state"))
				workdirs = append(workdirs, workdir)
			}
			for _, tool := range []string{"docker", "helm", "kubectl"} {
				writeExecutable(t, filepath.Join(root, tool), preflightMock)
			}
			for _, tool := range []string{"curl", "go", "jq", "openssl", "tofu"} {
				writeExecutable(t, filepath.Join(root, tool), "#!/usr/bin/env bash\nexit 0\n")
			}
			marker := filepath.Join(root, "claim")
			env := append([]string{pathEnv(root), "CLAIM_MARKER=" + marker}, tc.env...)
			run := runBash(t, env, filepath.Join(shared, "preflight.sh"))
			if tc.want != "" {
				if run.code == 0 {
					t.Fatal("expected failure")
				}
				if !strings.Contains(run.stderr, tc.want) {
					t.Errorf("stderr = %q, want %q", run.stderr, tc.want)
				}
			} else if run.code != 0 {
				t.Fatalf("exit %d: %s", run.code, run.stderr)
			}
			// Only an unowned empty cluster is claimed and has its workdirs cleared.
			claimed := name == "empty"
			if exists(marker) != claimed {
				t.Errorf("claim marker exists = %v, want %v", !claimed, claimed)
			}
			for _, workdir := range workdirs {
				if exists(filepath.Join(workdir, "state")) == claimed {
					t.Errorf("workdir %s cleared = %v, want %v", workdir, !claimed, claimed)
				}
			}
		})
	}
}

const setupPrerequisiteMock = `#!/usr/bin/env bash
tool="$(basename "$0")"
has() { local a; for a in "${ARGS[@]}"; do [ "$a" = "$1" ] && return 0; done; return 1; }
ARGS=("$@")
if [ "${1:-}" = -C ] && [ "$(cd "$2" && pwd -P)" != "$EXPECTED_REPO_ROOT" ]; then
  echo "wrong repository root" >&2; exit 1
fi
if [ "$tool" = gh ]; then
  [ "$SCENARIO" != github ]; exit $?
fi
if has user.email; then
  if [ "$SCENARIO" = email ]; then echo ""; else echo test@example.com; fi
elif has branch; then
  if [ "$SCENARIO" = branch ]; then echo ""; else echo test-branch; fi
elif has ls-remote; then
  printf '%s\n' "$@" >"$REMOTE_ARGS"
  [ "$SCENARIO" != remote ]; exit $?
else
  exit 1
fi
`

func TestPrerequisitesAreCheckedBeforePreflight(t *testing.T) {
	source := filepath.Join(testsDir(t), "setup.sh")
	scenarios := []struct{ name, expected string }{
		{"oauth_id", "TF_VAR_google_oauth_client_id"},
		{"oauth_secret", "TF_VAR_google_oauth_client_secret"},
		{"backstage_app", "Sandbox Backstage GitHub App credentials"},
		{"backstage_key", "private key file"},
		{"tfvar_credentials", ""},
		{"email", "git config user.email"},
		{"github", "No GitHub token"},
		{"branch", "Set FLOOR_CONFIG_REF"},
		{"remote", "Cannot find Floor configuration branch"},
		{"success", ""},
		{"override", ""},
	}
	stages := []string{
		"shared/preflight.sh", "onboarding/setup.sh", "cert-manager/setup.sh", "opa-gatekeeper/setup.sh", "istio/setup.sh", "factory-health/setup.sh", "authentik/setup.sh",
		"agentgateway/setup.sh", "istio/apply-auth.sh", "istio/apply-routes.sh", "backstage/setup.sh",
		"agentgateway/verify.sh",
		"agent-substrate/setup.sh", "kagent/setup.sh", "openbao/setup.sh",
		"floor/setup.sh",
	}
	for _, scenario := range scenarios {
		t.Run(scenario.name, func(t *testing.T) {
			root, err := filepath.EvalSymlinks(t.TempDir())
			if err != nil {
				t.Fatal(err)
			}
			testsRoot := filepath.Join(root, "tests")
			copyFile(t, source, filepath.Join(testsRoot, "setup.sh"))
			marker := filepath.Join(root, "preflight-ran")
			for _, stage := range stages {
				writeExecutable(t, filepath.Join(testsRoot, stage),
					"#!/usr/bin/env bash\ntouch \"$STAGE_MARKER\"\necho \""+stage+" $*\" >>\"$STAGE_LOG\"\n")
			}
			for _, tool := range []string{"git", "gh"} {
				writeExecutable(t, filepath.Join(root, tool), setupPrerequisiteMock)
			}
			value := func(empty string, v string) string {
				if scenario.name == empty {
					return ""
				}
				return v
			}
			ref := ""
			if scenario.name == "override" {
				ref = "custom-branch"
			}
			keyFile := filepath.Join(root, "key")
			if scenario.name != "backstage_key" {
				writeFile(t, keyFile, "fixture key")
			}
			appSecret, appKeyFile, tfSecret, tfKey := "secret", keyFile, "", ""
			appWebhook, tfWebhook := value("backstage_app", "secret"), ""
			if scenario.name == "tfvar_credentials" {
				appSecret, appKeyFile, tfSecret, tfKey = "", "", "secret", "fixture key"
				appWebhook, tfWebhook = "", "secret"
			}
			env := []string{
				pathEnv(root),
				"SCENARIO=" + scenario.name,
				"STAGE_MARKER=" + marker,
				"STAGE_LOG=" + filepath.Join(root, "stage-log"),
				"REMOTE_ARGS=" + filepath.Join(root, "remote-args"),
				"EXPECTED_REPO_ROOT=" + root,
				"TF_VAR_google_oauth_client_id=" + value("oauth_id", "client"),
				"TF_VAR_google_oauth_client_secret=" + value("oauth_secret", "secret"),
				"BACKSTAGE_GITHUB_APP_CLIENT_SECRET=" + appSecret,
				"BACKSTAGE_GITHUB_APP_PRIVATE_KEY_FILE=" + appKeyFile,
				"BACKSTAGE_GITHUB_APP_WEBHOOK_SECRET=" + appWebhook,
				"TF_VAR_github_app_client_secret=" + tfSecret,
				"TF_VAR_github_app_private_key=" + tfKey,
				"TF_VAR_github_app_webhook_secret=" + tfWebhook,
				"FLOOR_CONFIG_REPO=https://example.com/factory",
				"FLOOR_CONFIG_REF=" + ref,
			}
			run := runBash(t, env, filepath.Join(testsRoot, "setup.sh"))
			if scenario.expected != "" {
				if run.code == 0 {
					t.Fatal("expected failure")
				}
				if !strings.Contains(run.stderr, scenario.expected) {
					t.Errorf("stderr = %q, want %q", run.stderr, scenario.expected)
				}
				if exists(marker) {
					t.Error("preflight ran")
				}
				return
			}
			if run.code != 0 {
				t.Fatalf("exit %d: %s", run.code, run.stderr)
			}
			if !exists(marker) {
				t.Error("preflight did not run")
			}
			log := strings.Split(strings.TrimSuffix(readFile(t, filepath.Join(root, "stage-log")), "\n"), "\n")
			order := []string{
				"onboarding/setup.sh ", "cert-manager/setup.sh ", "opa-gatekeeper/setup.sh ", "istio/setup.sh ",
			}
			for i := range order[:len(order)-1] {
				if lineIndex(t, log, order[i]) >= lineIndex(t, log, order[i+1]) {
					t.Errorf("%q must run before %q: %q", order[i], order[i+1], log)
				}
			}
			order = []string{
				"authentik/setup.sh ", "agentgateway/setup.sh ", "istio/apply-auth.sh ", "istio/apply-routes.sh ", "backstage/setup.sh ", "agentgateway/verify.sh ",
			}
			for i := range order[:len(order)-1] {
				if lineIndex(t, log, order[i]) >= lineIndex(t, log, order[i+1]) {
					t.Errorf("%q must run before %q: %q", order[i], order[i+1], log)
				}
			}
			branch := "test-branch"
			if scenario.name == "override" {
				branch = "custom-branch"
			}
			remote := readFile(t, filepath.Join(root, "remote-args"))
			if want := "--heads\nhttps://example.com/factory\n" + branch; !strings.Contains(remote, want) {
				t.Errorf("remote args = %q, want %q", remote, want)
			}
		})
	}
}

func TestResourceMustBeInStateOrAbsent(t *testing.T) {
	state := filepath.Join(testsDir(t), "shared", "state.sh")
	for _, scenario := range []string{"tracked", "absent", "foreign", "error"} {
		t.Run(scenario, func(t *testing.T) {
			res := runBash(t, []string{"SCENARIO=" + scenario}, "-eu", "-c",
				`source "`+state+`"; `+
					`state_has() { [ "$SCENARIO" = tracked ]; }; `+
					`kubectl() { case "$SCENARIO" in `+
					`absent) return 0 ;; foreign) echo httproute/openbao ;; `+
					`error) return 1 ;; *) return 2 ;; esac; }; `+
					`assert_state_or_absent regional kubernetes_manifest.openbao httproute openbao openbao`)
			wantOK := scenario == "tracked" || scenario == "absent"
			if (res.code == 0) != wantOK {
				t.Fatalf("exit %d: %s", res.code, res.stderr)
			}
			if !wantOK && !strings.Contains(res.stderr, "openbao") {
				t.Errorf("stderr = %q", res.stderr)
			}
		})
	}
}

func TestOnboardingRejectsForeignOrUnreadableNamespaces(t *testing.T) {
	source := testsDir(t)
	for _, scenario := range []string{"fresh", "foreign", "lookup_error", "tracked"} {
		t.Run(scenario, func(t *testing.T) {
			root := t.TempDir()
			fixture := filepath.Join(root, "tests", "onboarding")
			shared := filepath.Join(root, "tests", "shared")
			copyFile(t, filepath.Join(source, "onboarding", "setup.sh"), filepath.Join(fixture, "setup.sh"))
			copyFile(t, filepath.Join(source, "shared", "state.sh"), filepath.Join(shared, "state.sh"))
			writeFile(t, filepath.Join(shared, "cluster.sh"),
				"assert_docker_desktop_kind_cluster() { :; }\n"+
					"assert_local_gateway_stack_owner() { :; }\n"+
					"kubectl() {\n"+
					"  if [ \"$SCENARIO\" = lookup_error ]; then return 1; fi\n"+
					"  if [ \"$SCENARIO\" = foreign ]; then echo namespace/existing; fi\n"+
					"}\n")
			writeExecutable(t, filepath.Join(root, "docker"), "#!/usr/bin/env bash\nexit 0\n")
			writeExecutable(t, filepath.Join(root, "kubectl"), "#!/usr/bin/env bash\nexit 0\n")
			writeExecutable(t, filepath.Join(root, "tofu"),
				"#!/usr/bin/env bash\n"+
					"echo \"$2 $3\" >>\"$STAGE_LOG\"\n"+
					"if [ \"$2 $3\" = \"workspace show\" ]; then echo default; fi\n"+
					"if [ \"$2 $3\" = \"state list\" ] && [ \"$SCENARIO\" = tracked ]; then\n"+
					"  for name in agentgateway authentik backstage cert-manager factory-health gatekeeper-system istio-ingress istio-system openbao; do\n"+
					"    printf 'module.onboarding.kubernetes_namespace_v1.this[\"%s\"]\\n' \"$name\"\n"+
					"  done\n"+
					"fi\n")
			if scenario == "tracked" {
				touch(t, filepath.Join(fixture, ".work", "onboarding.tfstate"))
			}
			run := runBash(t, []string{pathEnv(root), "SCENARIO=" + scenario, "STAGE_LOG=" + filepath.Join(root, "stage-log")},
				filepath.Join(fixture, "setup.sh"))
			stages := readFileOrEmpty(t, filepath.Join(root, "stage-log"))
			if scenario == "foreign" || scenario == "lookup_error" {
				if run.code == 0 {
					t.Fatal("expected failure")
				}
				if !strings.Contains(run.stderr, "refusing to adopt") {
					t.Errorf("stderr = %q", run.stderr)
				}
				if strings.Contains(stages, "apply") {
					t.Errorf("stages = %q", stages)
				}
				return
			}
			if run.code != 0 {
				t.Fatalf("exit %d: %s", run.code, run.stderr)
			}
			if !strings.Contains(stages, "apply") {
				t.Errorf("stages = %q", stages)
			}
		})
	}
}

func TestComponentStagesApplyInOrder(t *testing.T) {
	source := testsDir(t)
	for _, component := range []string{"cert-manager", "opa-gatekeeper"} {
		t.Run(component, func(t *testing.T) {
			root := t.TempDir()
			fixture := filepath.Join(root, "tests", component)
			shared := filepath.Join(root, "tests", "shared")
			copyFile(t, filepath.Join(source, component, "setup.sh"), filepath.Join(fixture, "setup.sh"))
			copyFile(t, filepath.Join(source, "shared", "state.sh"), filepath.Join(shared, "state.sh"))
			writeFile(t, filepath.Join(shared, "cluster.sh"),
				"assert_docker_desktop_kind_cluster() { :; }\n"+
					"assert_local_gateway_stack_owner() { :; }\n"+
					"require_local_owned_namespace() { :; }\n"+
					"kubectl() { [ \"$1 $2 $3\" != \"get namespace gatekeeper-system\" ] || echo no-self-managing; }\n"+
					"tofu_stage() {\n"+
					"  echo \"$1 $2\" >>\"$STAGE_LOG\"\n"+
					"  if [ \"$2\" = workspace ]; then echo default; fi\n"+
					"  if [ \"$1 $2\" = \"regional/istio-csr apply\" ]; then "+
					"[ -n \"${TF_ENCRYPTION:-}\" ] && [ -n \"${TF_VAR_root_key:-}\" ] && "+
					"[ -n \"${TF_VAR_root_certificate:-}\" ] || return 1; fi\n"+
					"  return 0\n"+
					"}\n")
			for _, tool := range []string{"docker", "kubectl", "helm", "tofu"} {
				writeExecutable(t, filepath.Join(root, tool),
					"#!/usr/bin/env bash\n"+
						"if [ \"$(basename \"$0\")\" = helm ]; then exit 1; fi\n"+
						"exit 0\n")
			}
			env := []string{pathEnv(root), "STAGE_LOG=" + filepath.Join(root, "stage-log")}
			run := runBash(t, env, filepath.Join(fixture, "setup.sh"))
			if run.code != 0 {
				t.Fatalf("exit %d: %s", run.code, run.stderr)
			}
			stages := readFile(t, filepath.Join(root, "stage-log"))
			if component != "cert-manager" {
				assertBefore(t, stages, "regional apply", "regional/templates apply")
				assertBefore(t, stages, "regional/templates apply", "regional/constraints apply")
				return
			}
			assertBefore(t, stages, "regional apply", "regional/istio-csr apply")
			key := readFile(t, filepath.Join(fixture, ".work", "root.key"))
			certificate := filepath.Join(fixture, ".work", "root.crt")
			verified := runCommand(t, nil, readFile(t, certificate), "openssl", "verify", "-CAfile", certificate)
			if verified.code != 0 {
				t.Fatalf("openssl verify exit %d: %s", verified.code, verified.stderr)
			}
			rerun := runBash(t, env, filepath.Join(fixture, "setup.sh"))
			if rerun.code != 0 {
				t.Fatalf("rerun exit %d: %s", rerun.code, rerun.stderr)
			}
			if key != readFile(t, filepath.Join(fixture, ".work", "root.key")) {
				t.Error("root key was regenerated on rerun")
			}
		})
	}
}

func TestBackstageSetupAcceptsSandboxSecretExports(t *testing.T) {
	source := testsDir(t)
	for _, scenario := range []string{"tfvars", "backstage", "precedence", "tracked"} {
		t.Run(scenario, func(t *testing.T) {
			root := t.TempDir()
			fixture := filepath.Join(root, "tests", "backstage")
			shared := filepath.Join(root, "tests", "shared")
			copyFile(t, filepath.Join(source, "backstage", "setup.sh"), filepath.Join(fixture, "setup.sh"))
			writeFile(t, filepath.Join(shared, "cluster.sh"),
				"assert_docker_desktop_kind_cluster() { :; }\n"+
					"assert_local_gateway_stack_owner() { :; }\n"+
					"require_local_owned_namespace() { :; }\n"+
					"wait_for_route_parent() { :; }\n"+
					"kubectl() {\n"+
					"  if [ \"$1 $2\" = 'get nodes' ]; then echo fixture-node; fi\n"+
					"  if [ \"$1 $2\" = 'get service' ]; then echo 10.0.0.1; fi\n"+
					"  if [ \"$1 $2\" = 'get deployment' ]; then echo deployment.apps/backstage; fi\n"+
					"  if [ \"$1 $2\" = 'rollout restart' ]; then [ -f \"$APPLY_MARKER\" ] || return 1; touch \"$RESTART_MARKER\"; fi\n"+
					"}\n")
			writeFile(t, filepath.Join(shared, "state.sh"),
				"assert_default_workspace() { :; }\n"+
					"assert_helm_state_or_absent() { :; }\n"+
					"assert_state_or_absent() { :; }\n"+
					"state_has() { [ \"$TRACKED_RELEASE\" = true ]; }\n")
			writeFile(t, filepath.Join(root, "tests", "authentik", ".work", "config", "terraform.tfstate"), "fixture")
			writeFile(t, filepath.Join(root, "tests", "istio", ".work", "gateway-localhost.crt"), "certificate")
			writeFile(t, filepath.Join(root, "tests", "istio", ".work", "gateway-localhost.key"), "key")
			keyFile := filepath.Join(root, "github-key")
			writeFile(t, keyFile, "file-key")
			writeExecutable(t, filepath.Join(root, "docker"),
				"#!/usr/bin/env bash\nif [ \"$1\" = save ]; then : >\"$3\"; fi\n")
			writeExecutable(t, filepath.Join(root, "tofu"),
				"#!/usr/bin/env bash\n"+
					"if [ \"$2\" = output ]; then echo fixture; fi\n"+
					"if [ \"$2\" = apply ]; then\n"+
					"  [ \"$TF_VAR_github_app_client_secret\" = \"$EXPECTED_SECRET\" ] && "+
					"[ \"$TF_VAR_github_app_private_key\" = \"$EXPECTED_KEY\" ] && "+
					"[ \"$TF_VAR_github_app_webhook_secret\" = \"$EXPECTED_WEBHOOK\" ] || exit 1\n"+
					"  touch \"$APPLY_MARKER\"\n"+
					"fi\n")
			appSecret, appKeyFile, tfSecret, tfKey := "", "", "tf-secret", "tf-key"
			appWebhook, tfWebhook := "", "tf-webhook"
			expectedSecret, expectedKey, expectedWebhook := tfSecret, tfKey, tfWebhook
			if scenario != "tfvars" {
				appSecret, appKeyFile = "app-secret", keyFile
				expectedSecret, expectedKey = "app-secret", "file-key"
				appWebhook, expectedWebhook = "app-webhook", "app-webhook"
			}
			if scenario == "backstage" {
				tfSecret, tfKey, tfWebhook = "", "", ""
			}
			restartMarker := filepath.Join(root, "restart")
			run := runBash(t, []string{
				pathEnv(root),
				"BACKSTAGE_GITHUB_APP_CLIENT_SECRET=" + appSecret,
				"BACKSTAGE_GITHUB_APP_PRIVATE_KEY_FILE=" + appKeyFile,
				"BACKSTAGE_GITHUB_APP_WEBHOOK_SECRET=" + appWebhook,
				"TF_VAR_github_app_client_secret=" + tfSecret,
				"TF_VAR_github_app_private_key=" + tfKey,
				"TF_VAR_github_app_webhook_secret=" + tfWebhook,
				"EXPECTED_SECRET=" + expectedSecret,
				"EXPECTED_KEY=" + expectedKey,
				"EXPECTED_WEBHOOK=" + expectedWebhook,
				"TRACKED_RELEASE=" + strconv.FormatBool(scenario == "tracked"),
				"RESTART_MARKER=" + restartMarker,
				"APPLY_MARKER=" + filepath.Join(root, "apply"),
			}, filepath.Join(fixture, "setup.sh"))
			if run.code != 0 {
				t.Fatalf("exit %d: %s", run.code, run.stderr)
			}
			_, err := os.Stat(restartMarker)
			if (err == nil) != (scenario == "tracked") {
				t.Errorf("restart marker error = %v, tracked = %v", err, scenario == "tracked")
			}
		})
	}
}

func TestGatekeeperVerifierRequiresExpectedDenial(t *testing.T) {
	source := testsDir(t)
	for _, scenario := range []string{"denied", "unrelated_error"} {
		t.Run(scenario, func(t *testing.T) {
			root := t.TempDir()
			fixture := filepath.Join(root, "tests", "opa-gatekeeper")
			shared := filepath.Join(root, "tests", "shared")
			copyFile(t, filepath.Join(source, "opa-gatekeeper", "verify.sh"), filepath.Join(fixture, "verify.sh"))
			writeFile(t, filepath.Join(shared, "cluster.sh"),
				"assert_docker_desktop_kind_cluster() { :; }\n"+
					"assert_local_gateway_stack_owner() { :; }\n"+
					"kubectl() {\n"+
					"  if [ \"$1\" = create ]; then\n"+
					"    cat >/dev/null\n"+
					"    if [ \"$3\" = --namespace=default ]; then\n"+
					"      if [ \"$SCENARIO\" = denied ]; then "+
					"echo \"Ingress resources are not allowed. Use Istio Gateway instead\" >&2; "+
					"else echo \"forbidden by RBAC\" >&2; fi\n"+
					"      return 1\n"+
					"    fi\n"+
					"  fi\n"+
					"}\n")
			run := runBash(t, []string{"SCENARIO=" + scenario}, filepath.Join(fixture, "verify.sh"))
			if (run.code == 0) != (scenario == "denied") {
				t.Fatalf("exit %d: %s", run.code, run.stderr)
			}
			if scenario == "unrelated_error" && !strings.Contains(run.stderr, "Unexpected admission failure") {
				t.Errorf("stderr = %q", run.stderr)
			}
		})
	}
}

func TestFluxSetupSelectsPublicOrExistingAppSecret(t *testing.T) {
	source := testsDir(t)
	scenarios := []string{"public", "app", "create", "missing", "incomplete", "foreign_release", "foreign_instance", "lookup_error", "tracked"}
	for _, scenario := range scenarios {
		t.Run(scenario, func(t *testing.T) {
			root := t.TempDir()
			floor := filepath.Join(root, "tests", "floor")
			flux := filepath.Join(root, "tests", "flux")
			shared := filepath.Join(root, "tests", "shared")
			copyFile(t, filepath.Join(source, "floor", "setup.sh"), filepath.Join(floor, "setup.sh"))
			copyExecutable(t, filepath.Join(source, "flux", "setup.sh"), filepath.Join(flux, "setup.sh"))
			copyFile(t, filepath.Join(source, "shared", "state.sh"), filepath.Join(shared, "state.sh"))
			writeFile(t, filepath.Join(shared, "cluster.sh"),
				"OWNER_VALUE=test\n"+
					"assert_docker_desktop_kind_cluster() { :; }\n"+
					"assert_local_gateway_stack_owner() { :; }\n"+
					"kubectl() {\n"+
					"  if [ \"$1 $2\" = \"get secret\" ] && [ \"$SCENARIO\" = missing ]; then return 1; fi\n"+
					"  if [ \"$1 $2\" = \"get fluxinstances.fluxcd.controlplane.io\" ] && "+
					"[ \"$SCENARIO\" = lookup_error ]; then return 1; fi\n"+
					"  if [ \"$1 $2\" = \"get fluxinstances.fluxcd.controlplane.io\" ] && "+
					"[ \"$SCENARIO\" = foreign_instance ]; then echo fluxinstance/flux; fi\n"+
					"  if [ \"$1\" = apply ]; then cat >/dev/null; fi\n"+
					"}\n"+
					"tofu_stage() {\n"+
					"  printf \"%s|%s|%s|%s\\n\" \"$*\" \"${TF_VAR_flux_sync_url:-}\" "+
					"\"${TF_VAR_flux_sync_ref:-}\" \"${TF_VAR_flux_github_app_secret_name:-}\" >>\"$STAGE_LOG\"\n"+
					"  if [ \"$2\" = workspace ]; then echo default; fi\n"+
					"  if [ \"$2 $3\" = \"state list\" ] && [ \"$SCENARIO\" = tracked ]; then "+
					"if [ \"$1\" = regional ]; then echo module.flux_operator.helm_release.flux_operator; "+
					"elif [ \"$1\" = regional/manifests ]; then echo module.flux_instance.kubernetes_manifest.flux_instance; fi; fi\n"+
					"  if [ \"$1 $2\" = \"engine apply\" ]; then return 42; fi\n"+
					"  return 0\n"+
					"}\n")
			mock := "#!/usr/bin/env bash\n" +
				"case \"$(basename \"$0\")\" in\n" +
				"  helm) [ \"$SCENARIO\" = foreign_release ] || [ \"$SCENARIO\" = tracked ] ;;\n" +
				"  gh) echo fake-token ;;\n" +
				"  openssl) echo fake-passphrase ;;\n" +
				"  flux) printf \"%s\\n\" \"$*\" >>\"$FLUX_LOG\" ;;\n" +
				"esac\n"
			for _, tool := range []string{"docker", "kubectl", "helm", "tofu", "gh", "jq", "openssl", "git", "flux"} {
				writeExecutable(t, filepath.Join(root, tool), mock)
			}
			keyFile := filepath.Join(root, "app.pem")
			writeFile(t, keyFile, "test-key")
			when := func(value string, names ...string) string {
				for _, name := range names {
					if scenario == name {
						return value
					}
				}
				return ""
			}
			env := []string{
				pathEnv(root),
				"FLOOR_CONFIG_REPO=https://github.com/osinfra-io/factory",
				"FLOOR_CONFIG_REF=feature/test",
				"FLOOR_GITHUB_APP_SECRET=" + when("flux-app", "app", "missing"),
				"FLOOR_GITHUB_APP_CLIENT_ID=" + when("client-id", "create", "incomplete"),
				"FLOOR_GITHUB_APP_INSTALLATION_OWNER=" + when("osinfra-io", "create"),
				"FLOOR_GITHUB_APP_PRIVATE_KEY_FILE=" + when(keyFile, "create"),
				"FLUX_LOG=" + filepath.Join(root, "flux-commands"),
				"SCENARIO=" + scenario,
				"STAGE_LOG=" + filepath.Join(root, "stages"),
				"TF_VAR_flux_github_app_secret_name=stale-value",
			}
			if scenario == "tracked" {
				mkdirAll(t, filepath.Join(flux, ".work", "regional"))
				touch(t, filepath.Join(flux, ".work", "regional.tfstate"))
				touch(t, filepath.Join(flux, ".work", "regional", "manifests.tfstate"))
			}
			run := runBash(t, env, filepath.Join(floor, "setup.sh"))
			stages := readFileOrEmpty(t, filepath.Join(root, "stages"))
			switch scenario {
			case "missing":
				if !strings.Contains(run.stderr, "GitHub App secret flux-app is missing") {
					t.Errorf("stderr = %q", run.stderr)
				}
				if strings.Contains(stages, "apply ") {
					t.Errorf("stages = %q", stages)
				}
			case "incomplete":
				if !strings.Contains(run.stderr, "set all of FLOOR_GITHUB_APP_CLIENT_ID") {
					t.Errorf("stderr = %q", run.stderr)
				}
				if strings.Contains(stages, "apply ") {
					t.Errorf("stages = %q", stages)
				}
			case "foreign_release", "foreign_instance":
				if run.code == 0 {
					t.Fatal("expected failure")
				}
				if !strings.Contains(run.stderr, "is not in regional") {
					t.Errorf("stderr = %q", run.stderr)
				}
				if strings.Contains(stages, "engine apply") {
					t.Errorf("stages = %q", stages)
				}
			case "lookup_error":
				if run.code == 0 {
					t.Fatal("expected failure")
				}
				if !strings.Contains(run.stderr, "Cannot inspect fluxinstances") {
					t.Errorf("stderr = %q", run.stderr)
				}
				if strings.Contains(stages, "regional/manifests apply") {
					t.Errorf("stages = %q", stages)
				}
			default:
				if run.code != 42 {
					t.Fatalf("exit %d: %s", run.code, run.stderr)
				}
				secret := map[string]string{"public": "", "app": "flux-app", "create": "flux-github-app", "tracked": ""}[scenario]
				for _, stage := range []string{"regional", "regional/manifests"} {
					want := stage + " apply -auto-approve -input=false|https://github.com/osinfra-io/factory|refs/heads/feature/test|" + secret
					if !strings.Contains(stages, want) {
						t.Errorf("stages = %q, want %q", stages, want)
					}
				}
				assertBefore(t, stages, "regional apply ", "regional/manifests apply ")
				assertBefore(t, stages, "regional/manifests apply ", "engine apply ")
				if strings.Contains(stages, "-target=") {
					t.Errorf("stages = %q", stages)
				}
				commands := filepath.Join(root, "flux-commands")
				if scenario != "create" {
					if exists(commands) {
						t.Error("flux was invoked")
					}
					return
				}
				command := readFile(t, commands)
				for _, want := range []string{"create secret githubapp flux-github-app", "--app-client-id=client-id", "--app-private-key=" + keyFile} {
					if !strings.Contains(command, want) {
						t.Errorf("flux command = %q, want %q", command, want)
					}
				}
			}
		})
	}
}
