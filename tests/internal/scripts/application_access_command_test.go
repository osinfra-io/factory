package scripts

import (
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// Ported from tests/authentik/test_application_access_command.py: revocation
// commands must use the guarded configuration apply.

func runApplicationAccess(t *testing.T, args ...string) result {
	t.Helper()
	root := t.TempDir()
	copyFile(t, filepath.Join(testsDir(t), "authentik", "set-application-access.sh"), filepath.Join(root, "set-application-access.sh"))
	writeFile(t, filepath.Join(root, "shared.sh"),
		"require_local_cluster() { echo ownership; }\n"+
			"set_local_test_user_email() { echo test-identity; }\n"+
			"start_admin_forward() { echo forward; }\n"+
			"apply_local_config() { printf \"apply %s\\n\" \"$@\"; }\n")
	return runBash(t, nil, append([]string{filepath.Join(root, "set-application-access.sh")}, args...)...)
}

func TestRevokeAndRestoreUseGuardedApply(t *testing.T) {
	for action, expected := range map[string]string{"revoke": "true", "restore": "false"} {
		t.Run(action, func(t *testing.T) {
			res := runApplicationAccess(t, action)
			if res.code != 0 {
				t.Fatalf("exit %d: %s", res.code, res.stderr)
			}
			want := []string{"test-identity", "ownership", "forward", "apply -var=revoke_application_access=" + expected}
			if got := strings.Split(strings.TrimSuffix(res.stdout, "\n"), "\n"); !reflect.DeepEqual(got, want) {
				t.Errorf("stdout = %q, want %q", got, want)
			}
		})
	}
}

func TestInvalidArgumentsNeverTouchTheCluster(t *testing.T) {
	for _, args := range [][]string{{}, {"invalid"}, {"revoke", "extra"}} {
		t.Run(strings.Join(args, "_"), func(t *testing.T) {
			res := runApplicationAccess(t, args...)
			if res.code == 0 {
				t.Fatal("expected failure")
			}
			if res.stdout != "" {
				t.Errorf("stdout = %q", res.stdout)
			}
			if !strings.Contains(res.stderr, "Usage:") {
				t.Errorf("stderr = %q", res.stderr)
			}
		})
	}
}
