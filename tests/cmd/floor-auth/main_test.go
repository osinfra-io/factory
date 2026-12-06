package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestEnsureTokenCreatesAndRetrievesKey(t *testing.T) {
	t.Parallel()

	var created int
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/api/v3/core/tokens/floor-test/":
			http.NotFound(w, r)
		case r.Method == http.MethodGet && r.URL.Path == "/api/v3/core/users/":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"results": []map[string]any{{"pk": 42, "username": "floor-verify"}},
			})
		case r.Method == http.MethodPost && r.URL.Path == "/api/v3/core/tokens/":
			var request map[string]any
			if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
				t.Errorf("decode token request: %v", err)
			}
			if request["identifier"] != "floor-test" || request["user"] != float64(42) {
				t.Errorf("unexpected token request: %#v", request)
			}
			created++
			_ = json.NewEncoder(w).Encode(map[string]any{"identifier": "floor-test"})
		case r.Method == http.MethodGet && r.URL.Path == "/api/v3/core/tokens/floor-test/view_key/":
			_ = json.NewEncoder(w).Encode(map[string]string{"key": "fixture-key"})
		default:
			http.Error(w, "unexpected request", http.StatusNotFound)
		}
	}))
	defer server.Close()

	client := apiClient{baseURL: server.URL + "/api/v3/", client: server.Client()}
	key, err := client.ensureToken("floor-test", "floor-verify")
	if err != nil {
		t.Fatal(err)
	}
	if key != "fixture-key" {
		t.Fatalf("key = %q, want fixture-key", key)
	}
	if created != 1 {
		t.Fatalf("created = %d, want 1", created)
	}
}

func TestEnsureTokenReusesExistingToken(t *testing.T) {
	t.Parallel()

	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodGet && r.URL.Path == "/api/v3/core/tokens/floor-test/" {
			// A generic JSON decode accepts the 2026.11 response that omits date_joined.
			_, _ = fmt.Fprint(w, `{"identifier":"floor-test"}`)
			return
		}
		if r.Method == http.MethodGet && r.URL.Path == "/api/v3/core/tokens/floor-test/view_key/" {
			_ = json.NewEncoder(w).Encode(map[string]string{"key": "fixture-key"})
			return
		}
		http.Error(w, "unexpected request", http.StatusNotFound)
	}))
	defer server.Close()

	client := apiClient{baseURL: server.URL + "/api/v3/", client: server.Client()}
	key, err := client.ensureToken("floor-test", "floor-verify")
	if err != nil {
		t.Fatal(err)
	}
	if key != "fixture-key" {
		t.Fatalf("key = %q, want fixture-key", key)
	}
}

func TestWriteSecretUsesPrivatePermissions(t *testing.T) {
	t.Parallel()

	path := filepath.Join(t.TempDir(), "tokens", "verify")
	if err := writeSecret(path, "fixture-key"); err != nil {
		t.Fatal(err)
	}
	content, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if string(content) != "fixture-key" {
		t.Fatalf("content = %q, want fixture-key", content)
	}
	info, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if got := info.Mode().Perm(); got != 0o600 {
		t.Fatalf("permissions = %#o, want 0600", got)
	}
}
