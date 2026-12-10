package scripts

import (
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

func TestRuntimeBlueprintProvisionerWithoutGoOnPath(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/v3/managed/blueprints/import/" || r.Header.Get("Authorization") != "Bearer test-token" {
			t.Error("unexpected blueprint request")
		}
		_, _ = io.WriteString(w, `{"success":true,"imported":true,"logs":[]}`)
	}))
	defer server.Close()

	temp := t.TempDir()
	goRoot := filepath.Join(temp, "go")
	installedGoRoot, err := exec.Command("go", "env", "GOROOT").Output()
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(strings.TrimSpace(string(installedGoRoot)), goRoot); err != nil {
		t.Fatal(err)
	}
	root := filepath.Dir(testsDir(t))
	config, err := os.ReadFile(filepath.Join(root, "tofu/runtime/authentik/config/main.tofu"))
	if err != nil {
		t.Fatal(err)
	}
	match := regexp.MustCompile(`command = "([^"]+)"`).FindSubmatch(config)
	if len(match) != 2 {
		t.Fatal("runtime blueprint provisioner command not found")
	}
	command := strings.ReplaceAll(string(match[1]), "/opt/factory-go", goRoot)
	script := filepath.Join(root, "tofu/modules/kubernetes/authentik/config/scripts/apply_blueprint.go")
	command = strings.ReplaceAll(command, "${module.authentik_config.blueprint_apply_script}", script)
	command = strings.ReplaceAll(command, "/tmp/factory-go-cache", filepath.Join(temp, "cache"))
	cmd := exec.Command("/bin/sh", "-c", command)
	cmd.Env = []string{
		"PATH=/nonexistent",
		"AUTHENTIK_API_URL=" + server.URL,
		"AUTHENTIK_TOKEN=test-token",
		"AUTHENTIK_BLUEPRINT_CONTENT=entries: []",
		"AUTHENTIK_BLUEPRINT_CONTEXT={}",
	}
	if output, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("run provisioner with mounted Go and no Go on PATH: %v: %s", err, output)
	}
}
