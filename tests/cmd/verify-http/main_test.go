package main

import (
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/osinfra-io/factory/tests/internal/local"
)

func response(status int, location string, body string) *http.Response {
	result := &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}
	if location != "" {
		result.Header.Set("Location", location)
	}
	return result
}

func fixed(result *http.Response) getter {
	return func(string, map[string]string) (*http.Response, error) { return result, nil }
}

func sequence(results ...func() (*http.Response, error)) getter {
	return func(string, map[string]string) (*http.Response, error) {
		next := results[0]
		results = results[1:]
		return next()
	}
}

func ok(result *http.Response) func() (*http.Response, error) {
	return func() (*http.Response, error) { return result, nil }
}

func failing(err error) func() (*http.Response, error) {
	return func() (*http.Response, error) { return nil, err }
}

const (
	healthURL    = "https://dev.localhost/factory-health/health"
	metadataURL  = "https://dev.localhost/factory-health/metadata/cluster-name"
	authURL      = "https://dev.localhost/factory-health/auth"
	validRedirct = "https://authentik.localhost/application/o/authorize/?redirect_uri=https%3A%2F%2Fdev.localhost%2Foutpost.goauthentik.io%2Fcallback"
)

func TestPublicRequiresExactStatus(t *testing.T) {
	for _, status := range []int{204, 302, 503} {
		if _, err := checkPublic(fixed(response(status, "", "")), healthURL, 200); err == nil {
			t.Errorf("status %d: expected error", status)
		}
	}
}

func TestPublicRejectsLocationEvenWith200(t *testing.T) {
	if _, err := checkPublic(fixed(response(200, "https://authentik.localhost/", "")), healthURL, 200); err == nil {
		t.Fatal("expected error")
	}
}

func TestPingRequires204(t *testing.T) {
	if _, err := checkPublic(fixed(response(204, "", "")), "https://dev.localhost/outpost.goauthentik.io/ping", 204); err != nil {
		t.Fatal(err)
	}
}

func TestProtectedRequiresCorrectCallback(t *testing.T) {
	get := fixed(response(302, validRedirct, ""))
	if err := checkProtected(get, authURL, "dev.localhost", nil); err != nil {
		t.Fatal(err)
	}
	if err := checkProtected(get, "https://agentgateway.localhost/agentgateway-test/auth", "agentgateway.localhost", nil); err == nil {
		t.Fatal("expected error for mismatched callback host")
	}
}

func TestProtectedRejectsForeignAuthHost(t *testing.T) {
	location := strings.Replace(validRedirct, "authentik.localhost/", "authentik.localhost.example.invalid/", 1)
	if err := checkProtected(fixed(response(302, location, "")), authURL, "dev.localhost", nil); err == nil {
		t.Fatal("expected error")
	}

}

func TestNativeUIRedirects(t *testing.T) {
	for _, ui := range []struct {
		host   string
		status int
	}{
		{"flux.localhost", http.StatusSeeOther},
		{"kagent.localhost", http.StatusFound},
	} {
		location := "https://authentik.localhost/application/o/authorize/?redirect_uri=https%3A%2F%2F" + ui.host + "%2Foauth2%2Fcallback"
		if err := checkProtected(fixed(response(ui.status, location, "")), "https://"+ui.host+"/", ui.host, nil); err != nil {
			t.Fatal(err)
		}
		location = strings.Replace(location, "%2Foauth2%2Fcallback", "%2Foutpost.goauthentik.io%2Fcallback", 1)
		if err := checkProtected(fixed(response(ui.status, location, "")), "https://"+ui.host+"/", ui.host, nil); err == nil {
			t.Fatal("native UI authentication must not use the obsolete forward-auth callback")
		}
	}
}

func TestProviderCallbackQueryIsAllowed(t *testing.T) {
	location := validRedirct + "%3FX-authentik-auth-callback%3Dtrue"
	if err := checkProtected(fixed(response(302, location, "")), authURL, "dev.localhost", nil); err != nil {
		t.Fatal(err)
	}
}

func TestProtectedRejectsSuccessWithoutSignin(t *testing.T) {
	if err := checkProtected(fixed(response(200, "", "")), authURL, "dev.localhost", nil); err == nil {
		t.Fatal("expected error")
	}
}

func TestMetadataIdentifiesActualFixture(t *testing.T) {
	if err := checkDiagnostic(fixed(response(200, "", `{"cluster-name":"docker-desktop"}`)), metadataURL, "metadata"); err != nil {
		t.Fatal(err)
	}
	if err := checkDiagnostic(fixed(response(200, "", `{"cluster-name":"wrong-cluster"}`)), metadataURL, "metadata"); err == nil {
		t.Fatal("expected error for wrong cluster")
	}
}

func TestHealthRequiresHealthyDependencies(t *testing.T) {
	body := `{"status":"healthy","checks":{"metadata_service":{"status":"healthy"},"http_server":{"status":"healthy"}}}`
	if err := checkDiagnostic(fixed(response(200, "", body)), healthURL, "health"); err != nil {
		t.Fatal(err)
	}
	if err := checkDiagnostic(fixed(response(200, "", `{"status":"healthy"}`)), healthURL, "health"); err == nil {
		t.Fatal("expected error without checks")
	}
}

func TestLoginHTMLCannotPassAsDiagnostic(t *testing.T) {
	if err := checkDiagnostic(fixed(response(200, "", "<html>Login</html>")), healthURL, "health"); err == nil {
		t.Fatal("expected error")
	}
}

func TestExpectedStatusWaitsForPolicyPropagation(t *testing.T) {
	get := sequence(ok(response(200, "", "")), ok(response(302, "", "")))
	if err := checkExpectedStatus(get, metadataURL, 302, time.Second, time.Millisecond); err != nil {
		t.Fatal(err)
	}
}

func TestExpectedStatusRetriesConnectionLevelErrors(t *testing.T) {
	get := sequence(failing(errors.New("connection reset")), ok(response(302, "", "")))
	if err := checkExpectedStatus(get, metadataURL, 302, time.Second, time.Millisecond); err != nil {
		t.Fatal(err)
	}
}

func TestExpectedStatusRejectsNonlocalURLs(t *testing.T) {
	err := checkExpectedStatus(fixed(response(302, "", "")), "https://example.invalid/path", 302, time.Second, time.Millisecond)
	if err == nil || !strings.Contains(err.Error(), "restricted to local HTTPS gateway hosts") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestExpectedStatusRejectsInvalidBounds(t *testing.T) {
	get := fixed(response(302, "", ""))
	for _, status := range []int{99, 600} {
		if err := checkExpectedStatus(get, metadataURL, status, time.Second, time.Millisecond); err == nil {
			t.Errorf("status %d: expected error", status)
		}
	}
	if err := checkExpectedStatus(get, metadataURL, 302, 0, time.Millisecond); err == nil {
		t.Error("expected error for zero timeout")
	}
}

func TestExpectedStatusReportsLastResponseOnTimeout(t *testing.T) {
	err := checkExpectedStatus(fixed(response(200, "", "")), metadataURL, 302, 5*time.Millisecond, time.Millisecond)
	if err == nil || !strings.Contains(err.Error(), "last observed 200") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestClientGetterSendsHeadersAndKeepsRedirects(t *testing.T) {
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != "dev.localhost" || r.Header.Get("X-Authentik-Username") != "spoofed" {
			w.WriteHeader(http.StatusTeapot)
			return
		}
		http.Redirect(w, r, "https://authentik.localhost/", http.StatusFound)
	}))
	defer server.Close()
	_, portText, _ := net.SplitHostPort(server.Listener.Addr().String())
	port, _ := strconv.Atoi(portText)

	get := clientGetter(local.LoopbackClient(port, local.IsLocalHost))
	result, err := get(authURL, map[string]string{"X-Authentik-Username": "spoofed"})
	if err != nil {
		t.Fatal(err)
	}
	_ = result.Body.Close()
	if result.StatusCode != http.StatusFound || result.Header.Get("Location") != "https://authentik.localhost/" {
		t.Fatalf("got %d %q", result.StatusCode, result.Header.Get("Location"))
	}
	if _, err := get("https://example.invalid/", nil); err == nil {
		t.Fatal("expected non-local host to be refused")
	}
}
