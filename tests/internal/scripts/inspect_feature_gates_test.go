package scripts

import (
	"path/filepath"
	"strings"
	"testing"
)

// Ported from tests/agent-substrate/test_inspect_feature_gates.py.

func TestInspectsEachNodeOnlyAfterOwnershipCheck(t *testing.T) {
	root := t.TempDir()
	script := filepath.Join(root, "agent-substrate", "inspect-feature-gates.sh")
	copyFile(t, filepath.Join(testsDir(t), "agent-substrate", "inspect-feature-gates.sh"), script)
	writeFile(t, filepath.Join(root, "shared", "cluster.sh"),
		"assert_docker_desktop_kind_cluster() { :; }\n"+
			"assert_local_gateway_stack_owner() { [ \"${TEST_OWNER}\" = owned ]; }\n"+
			"kubectl() { if [ \"$1\" = version ]; then printf \"{\\\"serverVersion\\\":{\\\"gitVersion\\\":\\\"test\\\"}}\"; else printf \"node-a\\nnode-b\\n\"; fi; }\n"+
			"docker() { printf \"inspected %s\\n\" \"$2\"; }\n")
	for _, owner := range []string{"unowned", "owned"} {
		t.Run(owner, func(t *testing.T) {
			res := runBash(t, []string{"TEST_OWNER=" + owner}, script)
			if owner == "unowned" {
				if res.code == 0 {
					t.Fatal("expected failure")
				}
				if strings.Contains(res.stdout, "inspected") {
					t.Errorf("stdout = %q", res.stdout)
				}
				return
			}
			if res.code != 0 {
				t.Fatalf("exit %d: %s", res.code, res.stderr)
			}
			if !strings.Contains(res.stdout, "inspected node-a") || !strings.Contains(res.stdout, "inspected node-b") {
				t.Errorf("stdout = %q", res.stdout)
			}
		})
	}
}
