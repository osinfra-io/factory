package scripts

import (
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// Ported from tests/agent-substrate/test_enable_feature_gates.py: exercise node
// feature-gate edits without a Kubernetes cluster.

const (
	featureGateAPIServer = "kind: Pod\nspec:\n  containers:\n  - command:\n    - kube-apiserver\n    - --runtime-config=\n"
	featureGateKubelet   = "apiVersion: kubelet.config.k8s.io/v1beta1\nkind: KubeletConfiguration\n"

	featureGateAPIFlag      = "    - --feature-gates=ClusterTrustBundle=true,ClusterTrustBundleProjection=true,PodCertificateRequest=true"
	featureGateRuntimeFlag  = "    - --runtime-config=certificates.k8s.io/v1beta1=true"
	featureGateKubeletGates = "featureGates:\n  ClusterTrustBundle: true\n  ClusterTrustBundleProjection: true\n  PodCertificateRequest: true\n"
)

// Expected output of the feature-gates command for the fixtures above.
var (
	preparedAPIServer = strings.Replace(featureGateAPIServer, "    - --runtime-config=\n", featureGateRuntimeFlag+"\n"+featureGateAPIFlag+"\n", 1)
	preparedKubelet   = featureGateKubelet + featureGateKubeletGates
)

const mockDocker = `#!/usr/bin/env bash
set -e
root="$MOCK_NODE"
path() { case "$1" in node-a:*) printf '%s/%s' "$root" "${1#node-a:/}" ;; *) printf '%s' "$1" ;; esac; }
if [ "$1" = exec ]; then echo exec >>"$MOCK_ACTIONS"; fi
if [ "$1" = cp ]; then
  cp "$(path "$2")" "$(path "$3")"
elif [ "$1 $2 $3" = "exec node-a mktemp" ]; then
  mkdir -p "$root/tmp/local-feature-gates.test"
  echo /tmp/local-feature-gates.test
elif [ "$1 $2 $3 $4" = "exec node-a sh -c" ]; then
  command="$5"
  last="${*: -1}"
  temporary="$root/${last#/}"
  if [[ "$command" == *local-apiserver-update* ]]; then
    cp "$temporary/apiserver.yaml" "$root/etc/kubernetes/manifests/kube-apiserver.yaml"
    cp "$temporary/kubelet.yaml" "$root/var/lib/kubelet/config.yaml"
    [ "${MOCK_FAIL_UPDATE:-}" != true ] || exit 1
  else
    rm -rf "$temporary"
  fi
else
  echo "Unexpected docker invocation: $*" >&2
  exit 1
fi
`

// mockGo stands in for "go run -C <tests> ./cmd/feature-gates ..." by executing
// a prebuilt feature-gates binary with the remaining arguments.
const mockGo = `#!/usr/bin/env bash
if [ "$1 $2" != "run -C" ] || [ "$(cd "$3" && pwd -P)" != "$MOCK_TESTS_DIR" ]; then
  echo "Unexpected go invocation: $*" >&2
  exit 1
fi
while [ "$#" -gt 0 ] && [ "$1" != ./cmd/feature-gates ]; do shift; done
[ "$#" -gt 0 ] || { echo "Unexpected go invocation" >&2; exit 1; }
shift
exec "$MOCK_FEATURE_GATES" "$@"
`

const mockFeatureGateCluster = `
assert_docker_desktop_kind_cluster() { :; }
assert_local_gateway_stack_owner() { [ "${MOCK_OWNER}" = owned ]; }
sleep() { :; }
kubectl() {
  case "$1 $2" in
    "get nodes") printf 'node-a\n' ;;
    "--request-timeout=5s get")
      case "$3" in
        --raw=/readyz) echo ok ;;
        --raw=/apis/certificates.k8s.io/v1beta1) echo '{"resources":[{"name":"podcertificaterequests"},{"name":"clustertrustbundles"}]}' ;;
        --raw=/api/v1/nodes/node-a/proxy/configz) echo '{"kubeletconfig":{"featureGates":{"ClusterTrustBundle":true,"ClusterTrustBundleProjection":true,"PodCertificateRequest":true}}}' ;;
        *) return 1 ;;
      esac ;;
    "wait --for=condition=Ready") [ "${MOCK_LIVE}" != not_ready ] ;;
    *) return 1 ;;
  esac
}
`

type featureGateFixture struct {
	script    string
	scriptDir string
	apiserver string
	kubelet   string
	actions   string
	env       []string
}

func newFeatureGateFixture(t *testing.T, apiserver, kubelet string) featureGateFixture {
	t.Helper()
	root, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	testsRoot := filepath.Join(root, "tests")
	scriptDir := filepath.Join(testsRoot, "agent-substrate")
	script := filepath.Join(scriptDir, "enable-feature-gates.sh")
	copyFile(t, filepath.Join(testsDir(t), "agent-substrate", "enable-feature-gates.sh"), script)
	writeFile(t, filepath.Join(testsRoot, "shared", "cluster.sh"), mockFeatureGateCluster)

	node := filepath.Join(root, "node")
	apiserverPath := filepath.Join(node, "etc/kubernetes/manifests/kube-apiserver.yaml")
	kubeletPath := filepath.Join(node, "var/lib/kubelet/config.yaml")
	writeFile(t, apiserverPath, apiserver)
	writeFile(t, kubeletPath, kubelet)

	binDir := filepath.Join(root, "bin")
	binary := filepath.Join(binDir, "feature-gates")
	build := exec.Command("go", "build", "-o", binary, "../../cmd/feature-gates")
	if out, err := build.CombinedOutput(); err != nil {
		t.Fatalf("building feature-gates: %v\n%s", err, out)
	}
	writeExecutable(t, filepath.Join(binDir, "docker"), mockDocker)
	writeExecutable(t, filepath.Join(binDir, "go"), mockGo)

	actions := filepath.Join(root, "actions")
	return featureGateFixture{
		script:    script,
		scriptDir: scriptDir,
		apiserver: apiserverPath,
		kubelet:   kubeletPath,
		actions:   actions,
		env: []string{
			pathEnv(binDir),
			"MOCK_NODE=" + node,
			"MOCK_ACTIONS=" + actions,
			"MOCK_TESTS_DIR=" + testsRoot,
			"MOCK_FEATURE_GATES=" + binary,
		},
	}
}

func (f featureGateFixture) workingDirs(t *testing.T) []string {
	t.Helper()
	matches, err := filepath.Glob(filepath.Join(f.scriptDir, ".work", "feature-gates.*"))
	if err != nil {
		t.Fatal(err)
	}
	return matches
}

func TestAppliesGatesWithoutRetainingWorkingFiles(t *testing.T) {
	cases := []struct {
		owner string
		fail  bool
	}{{"owned", false}, {"owned", true}, {"unowned", false}}
	for _, tc := range cases {
		name := tc.owner
		if tc.fail {
			name += "_fail"
		}
		t.Run(name, func(t *testing.T) {
			f := newFeatureGateFixture(t, featureGateAPIServer, featureGateKubelet)
			env := append(f.env,
				"MOCK_OWNER="+tc.owner,
				"MOCK_LIVE=ready",
				"MOCK_FAIL_UPDATE="+map[bool]string{true: "true", false: "false"}[tc.fail],
			)
			res := runBash(t, env, f.script)
			if dirs := f.workingDirs(t); len(dirs) != 0 {
				t.Errorf("working directories retained: %q", dirs)
			}
			apiserver, kubelet := readFile(t, f.apiserver), readFile(t, f.kubelet)
			if tc.owner != "owned" {
				if res.code == 0 {
					t.Fatal("expected failure")
				}
				if apiserver != featureGateAPIServer || kubelet != featureGateKubelet {
					t.Error("node configuration was modified")
				}
				return
			}
			if tc.fail {
				if res.code == 0 {
					t.Fatal("expected failure")
				}
				if !strings.Contains(res.stderr, "reset Docker Desktop Kubernetes") {
					t.Errorf("stderr = %q", res.stderr)
				}
			} else if res.code != 0 {
				t.Fatalf("exit %d: %s", res.code, res.stderr)
			}
			if !strings.Contains(apiserver, "PodCertificateRequest=true") {
				t.Errorf("apiserver = %q", apiserver)
			}
			if !strings.Contains(kubelet, "PodCertificateRequest: true") {
				t.Errorf("kubelet = %q", kubelet)
			}
		})
	}
}

func TestExistingConfigurationRequiresLiveReadinessWithoutMutation(t *testing.T) {
	for _, live := range []string{"ready", "not_ready"} {
		t.Run(live, func(t *testing.T) {
			f := newFeatureGateFixture(t, preparedAPIServer, preparedKubelet)
			env := append(f.env, "MOCK_OWNER=owned", "MOCK_LIVE="+live)
			res := runBash(t, env, f.script)
			if live == "ready" {
				if res.code != 0 {
					t.Fatalf("exit %d: %s", res.code, res.stderr)
				}
			} else {
				if res.code == 0 {
					t.Fatal("expected failure")
				}
				if !strings.Contains(res.stderr, "Timed out") {
					t.Errorf("stderr = %q", res.stderr)
				}
			}
			if exists(f.actions) {
				t.Error("docker exec was invoked")
			}
			if readFile(t, f.apiserver) != preparedAPIServer || readFile(t, f.kubelet) != preparedKubelet {
				t.Error("node configuration was modified")
			}
		})
	}
}
