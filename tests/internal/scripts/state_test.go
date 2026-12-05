package scripts

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// Ported from tests/agentgateway/test_state.py: state ownership checks must not
// hide errors or lose matches to SIGPIPE.

func TestNestedManifestsUseStageDataDirectory(t *testing.T) {
	temporary := t.TempDir()
	res := runBash(t, nil, "-c",
		`SCRIPT_DIR="$2"; WORK_DIR="$2/.work"; source "$1"; tofu() { printf "%s\n%s" "$TF_DATA_DIR" "$1"; }; tofu_stage regional/manifests init`,
		"test", filepath.Join(testsDir(t), "shared", "cluster.sh"), temporary)
	if res.code != 0 {
		t.Fatalf("exit %d: %s", res.code, res.stderr)
	}
	want := []string{
		temporary + "/.work/regional/manifests/terraform-data",
		"-chdir=" + temporary + "/regional/manifests",
	}
	if got := strings.Split(res.stdout, "\n"); !reflect.DeepEqual(got, want) {
		t.Errorf("stdout = %q, want %q", got, want)
	}
}

func runStateCheck(t *testing.T, producer, address, state, workspace string) result {
	t.Helper()
	workDir := t.TempDir()
	stateFile := filepath.Join(workDir, "regional.tfstate")
	switch state {
	case "existing":
		touch(t, stateFile)
	case "dangling":
		if err := os.Symlink(filepath.Join(workDir, "missing"), stateFile); err != nil {
			t.Fatal(err)
		}
	}
	script := `WORK_DIR="$3"; MOCK_WORKSPACE="$4"; tofu_stage() { ` +
		`if [ "$2" = workspace ]; then [ "$MOCK_WORKSPACE" != error ] || return 1; echo "$MOCK_WORKSPACE"; else ` + producer + `; fi; ` +
		`}; source "$1"; if state_has regional "$2"; then echo found; else echo absent; fi`
	return runBash(t, nil, "-o", "pipefail", "-c", script,
		"test", filepath.Join(testsDir(t), "shared", "state.sh"), address, workDir, workspace)
}

func TestFindsEarlyMatchInLargeState(t *testing.T) {
	res := runStateCheck(t, `echo module.example; for i in {1..10000}; do echo "module.other$i"; done`, "module.example", "existing", "default")
	if res.code != 0 {
		t.Fatalf("exit %d: %s", res.code, res.stderr)
	}
	if strings.TrimSpace(res.stdout) != "found" {
		t.Errorf("stdout = %q", res.stdout)
	}
}

func TestMissingAddressIsNotAMatch(t *testing.T) {
	res := runStateCheck(t, `echo module.other`, "module.example", "existing", "default")
	if res.code != 0 {
		t.Fatalf("exit %d: %s", res.code, res.stderr)
	}
	if strings.TrimSpace(res.stdout) != "absent" {
		t.Errorf("stdout = %q", res.stdout)
	}
}

func TestFreshBackendIsANonMatchWithoutReadingState(t *testing.T) {
	res := runStateCheck(t, `echo unexpected >&2; return 1`, "module.example", "absent", "default")
	if res.code != 0 {
		t.Fatalf("exit %d: %s", res.code, res.stderr)
	}
	if strings.TrimSpace(res.stdout) != "absent" {
		t.Errorf("stdout = %q", res.stdout)
	}
	if strings.Contains(res.stderr, "unexpected") {
		t.Errorf("stderr = %q", res.stderr)
	}
}

func TestStateReadFailureStopsWithDiagnostic(t *testing.T) {
	res := runStateCheck(t, `echo "state unavailable" >&2; return 1`, "module.example", "existing", "default")
	if res.code == 0 {
		t.Fatal("expected failure")
	}
	if !strings.Contains(res.stderr, "state unavailable") || !strings.Contains(res.stderr, "refusing") {
		t.Errorf("stderr = %q", res.stderr)
	}
}

func TestDanglingStateSymlinkIsNotTreatedAsFresh(t *testing.T) {
	res := runStateCheck(t, `echo "state unavailable" >&2; return 1`, "module.example", "dangling", "default")
	if res.code == 0 {
		t.Fatal("expected failure")
	}
	if !strings.Contains(res.stderr, "refusing") {
		t.Errorf("stderr = %q", res.stderr)
	}
}

func TestNonDefaultWorkspaceIsRejectedEvenWithoutDefaultState(t *testing.T) {
	for _, state := range []string{"absent", "existing"} {
		t.Run(state, func(t *testing.T) {
			res := runStateCheck(t, `echo unexpected >&2; return 1`, "module.example", state, "other")
			if res.code == 0 {
				t.Fatal("expected failure")
			}
			if !strings.Contains(res.stderr, "Non-default") || strings.Contains(res.stderr, "unexpected") {
				t.Errorf("stderr = %q", res.stderr)
			}
		})
	}
}

func TestWorkspaceReadFailureIsFatal(t *testing.T) {
	res := runStateCheck(t, `echo unexpected >&2`, "module.example", "absent", "error")
	if res.code == 0 {
		t.Fatal("expected failure")
	}
	if !strings.Contains(res.stderr, "Could not determine") || strings.Contains(res.stderr, "unexpected") {
		t.Errorf("stderr = %q", res.stderr)
	}
}
