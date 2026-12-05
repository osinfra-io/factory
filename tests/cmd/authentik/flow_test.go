package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/osinfra-io/factory/tests/internal/local"
)

type flowServer struct {
	*httptest.Server
	requests []*http.Request
	results  []local.Object
}

func newFlowServer(t *testing.T, passwordResult local.Object) *flowServer {
	t.Helper()
	server := &flowServer{results: []local.Object{
		{"component": "ak-stage-identification"},
		{"component": "ak-stage-password"},
		passwordResult,
		{},
	}}
	server.Server = httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		server.requests = append(server.requests, r)
		http.SetCookie(w, &http.Cookie{Name: "authentik_csrf", Value: "csrf-token", Path: "/"})
		// Like authentik, answer stage submissions with a redirect back to the executor.
		if r.Method == http.MethodPost {
			http.Redirect(w, r, r.URL.Path, http.StatusFound)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(server.results[0])
		server.results = server.results[1:]
	}))
	t.Cleanup(server.Close)
	return server
}

func executePasswordFlow(t *testing.T, passwordResult local.Object) (*flowServer, error) {
	t.Helper()
	server := newFlowServer(t, passwordResult)
	client := server.Client()
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	return server, verifyPasswordFlow(client, server.URL)
}

func TestRedirectComponentChecksAuthenticatedSession(t *testing.T) {
	server, err := executePasswordFlow(t, local.Object{"component": "xak-flow-redirect", "type": "native"})
	if err != nil {
		t.Fatal(err)
	}
	last := server.requests[len(server.requests)-1]
	if !strings.HasSuffix(last.URL.Path, "/core/users/me/") {
		t.Fatalf("last request path = %q, want users/me", last.URL.Path)
	}
	if last.Header.Get("Authorization") != "" {
		t.Fatal("session check must not carry an Authorization header")
	}
}

func TestRedirectTypeChecksAuthenticatedSession(t *testing.T) {
	server, err := executePasswordFlow(t, local.Object{"type": "redirect"})
	if err != nil {
		t.Fatal(err)
	}
	last := server.requests[len(server.requests)-1]
	if !strings.HasSuffix(last.URL.Path, "/core/users/me/") {
		t.Fatalf("last request path = %q, want users/me", last.URL.Path)
	}
	submissions := 0
	for _, request := range server.requests {
		if request.Method != http.MethodPost {
			continue
		}
		submissions++
		if request.Header.Get("X-CSRFToken") != "csrf-token" {
			t.Fatalf("flow submission %s lacked the CSRF cookie token", request.URL.Path)
		}
	}
	if submissions != 2 {
		t.Fatalf("submissions = %d, want identification and password", submissions)
	}
}

func TestPasswordRejectionIsNotSuccess(t *testing.T) {
	_, err := executePasswordFlow(t, local.Object{"component": "ak-stage-password"})
	assertValueError(t, err, "rejected")
}

func TestMFARequirementIsNotSuccess(t *testing.T) {
	_, err := executePasswordFlow(t, local.Object{"component": "ak-stage-authenticator-validate"})
	assertValueError(t, err, "MFA")
}

func assertValueError(t *testing.T, err error, fragment string) {
	t.Helper()
	var value local.ValueError
	if !errors.As(err, &value) {
		t.Fatalf("error = %v, want local.ValueError containing %q", err, fragment)
	}
	if !strings.Contains(value.Message, fragment) {
		t.Fatalf("error = %q, want it to contain %q", value.Message, fragment)
	}
}
