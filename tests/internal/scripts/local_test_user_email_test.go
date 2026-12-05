package scripts

import (
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// Ported from tests/authentik/test_local_test_user_email.py.

func TestUsesGitEmailForLocalTestIdentity(t *testing.T) {
	env := []string{
		"GIT_CONFIG_NOSYSTEM=1",
		"GIT_CONFIG_COUNT=1",
		"GIT_CONFIG_KEY_0=user.email",
		"GIT_CONFIG_VALUE_0=git-user@example.test",
	}
	shared := filepath.Join(testsDir(t), "authentik", "shared.sh")
	res := runBash(t, env, "-c",
		`unset TF_VAR_local_test_user_email; source "$1"; set_local_test_user_email; printf "%s" "$TF_VAR_local_test_user_email"`,
		"test", shared)
	if res.code != 0 {
		t.Fatalf("exit %d: %s", res.code, res.stderr)
	}
	if res.stdout != "git-user@example.test" {
		t.Errorf("stdout = %q", res.stdout)
	}
}

func TestRegionalStageUsesRegionalProviderDirectory(t *testing.T) {
	authentik := filepath.Join(testsDir(t), "authentik")
	res := runBash(t, nil, "-c",
		`source "$1"; tofu() { printf "%s\n%s" "$TF_DATA_DIR" "$1"; }; local_tofu regional init`,
		"test", filepath.Join(authentik, "shared.sh"))
	if res.code != 0 {
		t.Fatalf("exit %d: %s", res.code, res.stderr)
	}
	want := []string{
		filepath.Join(authentik, ".work/regional/providers"),
		"-chdir=" + filepath.Join(authentik, "regional"),
	}
	if got := strings.Split(res.stdout, "\n"); !reflect.DeepEqual(got, want) {
		t.Errorf("stdout = %q, want %q", got, want)
	}
}
