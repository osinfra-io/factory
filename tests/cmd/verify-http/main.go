// Command verify-http checks anonymous gateway behavior without logging
// credentials or identity.
package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"

	"github.com/osinfra-io/factory/tests/internal/local"
)

// getter performs a GET for url with extra headers and returns the response
// without following redirects.
type getter func(url string, headers map[string]string) (*http.Response, error)

func clientGetter(client *http.Client) getter {
	return func(target string, headers map[string]string) (*http.Response, error) {
		request, err := http.NewRequest(http.MethodGet, target, nil)
		if err != nil {
			return nil, err
		}
		for key, value := range headers {
			request.Header.Set(key, value)
		}
		return client.Do(request)
	}
}

func checkPublic(get getter, target string, expectedStatus int) ([]byte, error) {
	result, err := get(target, nil)
	if err != nil {
		return nil, err
	}
	defer func() { _ = result.Body.Close() }()
	if result.StatusCode != expectedStatus || result.Header.Get("Location") != "" {
		return nil, fmt.Errorf("public endpoint must return %d without a redirect: %s", expectedStatus, target)
	}
	return io.ReadAll(io.LimitReader(result.Body, 65536))
}

func healthy(value any) bool {
	check, ok := value.(map[string]any)
	return ok && check["status"] == "healthy"
}

func checkDiagnostic(get getter, target, endpoint string) error {
	body, err := checkPublic(get, target, http.StatusOK)
	if err != nil {
		return err
	}
	var decoded any
	if err := json.Unmarshal(body, &decoded); err != nil {
		return fmt.Errorf("diagnostic endpoint did not return valid JSON: %s", target)
	}
	payload, ok := decoded.(map[string]any)
	if !ok {
		return fmt.Errorf("diagnostic endpoint returned the wrong JSON shape: %s", target)
	}
	if endpoint == "metadata" {
		if len(payload) != 1 || payload["cluster-name"] != "docker-desktop" {
			return fmt.Errorf("metadata endpoint did not identify the local fixture: %s", target)
		}
		return nil
	}
	checks, ok := payload["checks"].(map[string]any)
	if payload["status"] != "healthy" || !ok {
		return fmt.Errorf("diagnostic workload is not healthy: %s", target)
	}
	for _, name := range []string{"metadata_service", "http_server"} {
		if !healthy(checks[name]) {
			return fmt.Errorf("diagnostic dependency %s is not healthy: %s", name, target)
		}
	}
	return nil
}

func checkProtected(get getter, target, callbackHost string, headers map[string]string) error {
	callbackPath, expectedStatus := "/outpost.goauthentik.io/callback", http.StatusFound
	switch callbackHost {
	case "flux.localhost":
		callbackPath, expectedStatus = "/oauth2/callback", http.StatusSeeOther
	case "kagent.localhost":
		callbackPath = "/oauth2/callback"
	}
	result, err := get(target, headers)
	if err != nil {
		return err
	}
	_ = result.Body.Close()
	invalid := fmt.Errorf("protected endpoint has an invalid authentication redirect: %s", target)
	location, err := url.Parse(result.Header.Get("Location"))
	if err != nil {
		return invalid
	}
	callbacks := location.Query()["redirect_uri"]
	if len(callbacks) != 1 {
		return invalid
	}
	callback, err := url.Parse(callbacks[0])
	if err != nil {
		return invalid
	}
	if result.StatusCode != expectedStatus ||
		location.Scheme != "https" ||
		location.Host != "authentik.localhost" ||
		!strings.HasPrefix(location.Path, "/application/o/authorize/") ||
		callback.Scheme != "https" ||
		callback.Host != callbackHost ||
		callback.Path != callbackPath ||
		callback.Fragment != "" {
		return invalid
	}
	return nil
}

func checkExpectedStatus(get getter, target string, expectedStatus int, timeout, interval time.Duration) error {
	parsed, err := url.Parse(target)
	if err != nil || parsed.Scheme != "https" || !local.IsLocalHost(parsed.Hostname()) {
		return errors.New("expected-status checks are restricted to local HTTPS gateway hosts")
	}
	if expectedStatus < 100 || expectedStatus > 599 || timeout <= 0 || interval <= 0 {
		return errors.New("expected status and polling timeout must be valid positive values")
	}

	deadline := time.Now().Add(timeout)
	var lastStatus string
	for {
		result, err := get(target, nil)
		if err != nil {
			lastStatus = "connection unavailable"
		} else {
			_ = result.Body.Close()
			lastStatus = fmt.Sprint(result.StatusCode)
			if result.StatusCode == expectedStatus {
				return nil
			}
		}

		remaining := time.Until(deadline)
		if remaining <= 0 {
			return fmt.Errorf("expected HTTP %d from %s within %ds; last observed %s",
				expectedStatus, target, int(timeout/time.Second), lastStatus)
		}
		time.Sleep(min(interval, remaining))
	}
}

func runSuite(get getter) error {
	for _, site := range []struct{ host, prefix string }{
		{"dev.localhost", "/factory-health"},
		{"agentgateway.localhost", "/agentgateway-test"},
	} {
		base := "https://" + site.host
		if err := checkDiagnostic(get, base+site.prefix+"/health", "health"); err != nil {
			return err
		}
		if err := checkDiagnostic(get, base+site.prefix+"/metadata/cluster-name", "metadata"); err != nil {
			return err
		}
		if err := checkProtected(get, base+site.prefix+"/auth", site.host, nil); err != nil {
			return err
		}
		spoof := map[string]string{
			"X-Authentik-Username": "spoofed",
			"X-Authentik-Email":    "spoofed@example.invalid",
			"X-Authentik-Groups":   "admins",
		}
		if err := checkProtected(get, base+site.prefix+"/auth", site.host, spoof); err != nil {
			return err
		}
		if _, err := checkPublic(get, base+"/outpost.goauthentik.io/ping", http.StatusNoContent); err != nil {
			return err
		}
	}
	if err := checkProtected(get, "https://agentgateway.localhost/ui/", "agentgateway.localhost", nil); err != nil {
		return err
	}
	for _, ui := range []struct{ host, path string }{
		{"flux.localhost", "/oauth2/authorize"},
		{"kagent.localhost", "/"},
	} {
		for _, headers := range []map[string]string{
			nil,
			{
				"X-Authentik-Username":        "spoofed",
				"X-Authentik-Groups":          "factory: Flux Operators|factory: kagent Admins",
				"X-Forwarded-User":            "spoofed",
				"X-Auth-Request-Access-Token": "forged-token",
			},
		} {
			if err := checkProtected(get, "https://"+ui.host+ui.path, ui.host, headers); err != nil {
				return err
			}
		}
	}
	return nil
}

func fail(err error) {
	fmt.Fprintf(os.Stderr, "Gateway HTTP verification failed: %v\n", err)
	os.Exit(1)
}

func main() {
	flags := flag.NewFlagSet("verify-http", flag.ExitOnError)
	flags.Usage = func() {
		_, _ = fmt.Fprintln(flags.Output(), "Usage: verify-http [--expect-status STATUS] [--timeout SECONDS] [URL]")
		_, _ = fmt.Fprintln(flags.Output(), "Verify local gateway HTTP behavior.")
		flags.PrintDefaults()
	}
	expectStatus := flags.Int("expect-status", 0, "Poll for this exact HTTP status instead of running the full anonymous suite.")
	timeout := flags.Int("timeout", 120, "Maximum wait in seconds for --expect-status.")
	_ = flags.Parse(os.Args[1:])
	if flags.NArg() > 1 {
		fmt.Fprintln(os.Stderr, "verify-http: error: unrecognized arguments")
		os.Exit(2)
	}
	target := flags.Arg(0)

	get := clientGetter(local.LoopbackClient(443, local.IsLocalHost))
	if *expectStatus != 0 {
		if target == "" {
			fmt.Fprintln(os.Stderr, "verify-http: error: a URL is required with --expect-status")
			os.Exit(2)
		}
		if err := checkExpectedStatus(get, target, *expectStatus, time.Duration(*timeout)*time.Second, 2*time.Second); err != nil {
			fail(err)
		}
		fmt.Printf("Observed expected HTTP %d from %s.\n", *expectStatus, target)
		return
	}
	if target != "" {
		fmt.Fprintln(os.Stderr, "verify-http: error: URL is only valid with --expect-status")
		os.Exit(2)
	}
	if err := runSuite(get); err != nil {
		fail(err)
	}
	fmt.Println("Anonymous HTTP checks passed. Real Google sign-in and authenticated checks remain pending.")
}
