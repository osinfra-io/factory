package main

import (
	"bytes"
	"crypto/rand"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"

	"github.com/osinfra-io/factory/tests/internal/local"
)

func userAction(token, method, path string, payload any) error {
	var body io.Reader
	if payload != nil {
		encoded, err := json.Marshal(payload)
		if err != nil {
			return err
		}
		body = bytes.NewReader(encoded)
	}
	request, err := http.NewRequest(method, apiURL+path, body)
	if err != nil {
		return err
	}
	request.Header.Set("Authorization", "Bearer "+token)
	request.Header.Set("Content-Type", "application/json")
	response, err := local.LoopbackClient(adminPort, nil).Do(request)
	if err != nil {
		return err
	}
	defer func() { _ = response.Body.Close() }()
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		return HTTPError{Status: response.StatusCode}
	}
	return nil
}

func authorizationFlow(session *http.Client, location *url.URL) (string, error) {
	slug := strings.TrimSuffix(strings.TrimPrefix(location.Path, "/if/flow/"), "/")
	executor := baseURL + "/api/v3/flows/executor/" + url.PathEscape(slug) + "/?query=" + url.QueryEscape(location.RawQuery)
	client := *session
	client.CheckRedirect = nil
	for step := 0; step < 3; step++ {
		request, err := http.NewRequest(http.MethodGet, executor, nil)
		if err != nil {
			return "", err
		}
		challenge, err := doJSON(&client, request)
		if err != nil {
			return "", err
		}
		if challenge.Str("type") == "redirect" || challenge.Str("component") == "xak-flow-redirect" {
			if target := challenge.Str("to"); target != "" {
				return target, nil
			}
		}
		if challenge.Str("component") != "ak-stage-consent" {
			return "", local.Failf("OIDC authorization reached an unexpected stage: %s", challenge.Str("component"))
		}
		request, err = http.NewRequest(http.MethodPost, executor, strings.NewReader(`{"consent":true}`))
		if err != nil {
			return "", err
		}
		request.Header.Set("Content-Type", "application/json")
		for _, cookie := range session.Jar.Cookies(location) {
			if cookie.Name == "authentik_csrf" {
				request.Header.Set("X-CSRFToken", cookie.Value)
			}
		}
		challenge, err = doJSON(&client, request)
		if err != nil {
			return "", err
		}
		if target := challenge.Str("to"); target != "" {
			return target, nil
		}
	}
	return "", local.Failf("OIDC authorization did not complete")
}

func completeUILogin(session *http.Client, target string) error {
	session.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	for step := 0; step < 12; step++ {
		location, err := url.Parse(target)
		if err != nil || location.Scheme != "https" || !local.IsLocalHost(location.Hostname()) {
			return local.Failf("UI authentication attempted a non-local redirect")
		}
		if location.Host == "authentik.localhost" && strings.HasPrefix(location.Path, "/if/flow/") {
			target, err = authorizationFlow(session, location)
			if err != nil {
				return err
			}
			continue
		}
		request, err := http.NewRequest(http.MethodGet, target, nil)
		if err != nil {
			return err
		}
		response, err := session.Do(request)
		if err != nil {
			return err
		}
		_ = response.Body.Close()
		if response.StatusCode >= 300 && response.StatusCode < 400 {
			next, err := response.Location()
			if err != nil {
				return err
			}
			target = next.String()
			continue
		}
		if response.StatusCode != http.StatusOK {
			return HTTPError{Status: response.StatusCode}
		}
		if location.Host == "authentik.localhost" {
			return local.Failf("UI authentication unexpectedly stopped at authentik")
		}
		return nil
	}
	return local.Failf("UI authentication exceeded its redirect bound")
}

func verifyFluxAPI(session *http.Client, email string, authorized bool) error {
	request, err := http.NewRequest(http.MethodGet, "https://flux.localhost/api/v1/report", nil)
	if err != nil {
		return err
	}
	response, err := session.Do(request)
	if err != nil {
		return err
	}
	defer func() { _ = response.Body.Close() }()
	if !authorized {
		if response.StatusCode != http.StatusUnauthorized && response.StatusCode != http.StatusForbidden {
			return local.Failf("Flux API allowed an identity outside its operator group")
		}
		return nil
	}
	if response.StatusCode != http.StatusOK {
		return HTTPError{Status: response.StatusCode}
	}
	var report struct {
		Spec struct {
			Namespaces []string
			UserInfo   struct {
				Impersonation struct{ Username string }
			}
		}
	}
	if err := json.NewDecoder(io.LimitReader(response.Body, 1<<20)).Decode(&report); err != nil {
		return err
	}
	if report.Spec.UserInfo.Impersonation.Username != email {
		return local.Failf("Flux API did not preserve the authenticated OIDC identity")
	}
	for _, namespace := range report.Spec.Namespaces {
		if namespace == "flux-system" {
			return nil
		}
	}
	return local.Failf("Flux API did not expose the operator's authorized namespace")
}

func checkUISession(session *http.Client, host string) (bool, error) {
	location, err := url.Parse("https://" + host + "/")
	if err != nil {
		return false, err
	}
	if host == "flux.localhost" {
		for _, cookie := range session.Jar.Cookies(location) {
			if cookie.Name != "auth-provider" {
				continue
			}
			value, err := base64.RawURLEncoding.DecodeString(cookie.Value)
			if err != nil {
				return false, err
			}
			var provider struct{ Authenticated bool }
			if err := json.Unmarshal(value, &provider); err != nil {
				return false, err
			}
			return provider.Authenticated, nil
		}
		return false, nil
	}
	request, err := http.NewRequest(http.MethodGet, location.String()+"oauth2/auth", nil)
	if err != nil {
		return false, err
	}
	response, err := session.Do(request)
	if err != nil {
		return false, err
	}
	_ = response.Body.Close()
	switch response.StatusCode {
	case http.StatusAccepted:
		return true, nil
	case http.StatusUnauthorized, http.StatusForbidden:
		return false, nil
	default:
		return false, HTTPError{Status: response.StatusCode}
	}
}

func verifyUIIdentity(api apiFunc, token string, groups []string, authorized bool) (err error) {
	username, password := "factory-ui-test-"+rand.Text(), rand.Text()
	user, err := api("core/users/", map[string]any{
		"username": username, "name": "Disposable UI verification", "email": username + "@example.invalid",
		"groups": groups, "is_active": true, "type": "internal",
		"attributes": map[string]string{"osinfra_google_email": username + "@example.invalid"},
	})
	if err != nil {
		return err
	}
	path := "core/users/" + text(user["pk"]) + "/"
	defer func() { err = errors.Join(err, userAction(token, http.MethodDelete, path, nil)) }()
	if err := userAction(token, http.MethodPost, path+"set_password/", map[string]string{"password": password}); err != nil {
		return err
	}
	for _, ui := range []struct{ host, login string }{
		{"flux.localhost", "/oauth2/authorize"},
		{"kagent.localhost", "/"},
	} {
		session, err := loginSession(local.LoopbackClient(443, local.IsLocalHost), baseURL, username, password)
		if err != nil {
			return local.Failf("%s test identity login failed: %s", ui.host, redactedMessage(err))
		}
		loginErr := completeUILogin(session, "https://"+ui.host+ui.login)
		var status HTTPError
		if loginErr != nil && (authorized || !errors.As(loginErr, &status) ||
			(status.Status != http.StatusForbidden && status.Status != http.StatusUnauthorized)) {
			return local.Failf("%s OIDC callback failed: %s", ui.host, redactedMessage(loginErr))
		}
		actual, err := checkUISession(session, ui.host)
		if err != nil {
			return local.Failf("%s session verification failed: %s", ui.host, redactedMessage(err))
		}
		if actual != authorized {
			return local.Failf("%s did not enforce its operator group on a fresh OIDC session", ui.host)
		}
		if ui.host == "flux.localhost" {
			if err := verifyFluxAPI(session, username+"@example.invalid", authorized); err != nil {
				return err
			}
		}
		if authorized && ui.host == "kagent.localhost" {
			if err := verifyKagentAPI(session); err != nil {
				return err
			}
		}
	}

	return nil
}

func grpcWebSuccess(body []byte) error {
	data, success := false, false
	for len(body) > 0 {
		if len(body) < 5 {
			return local.Failf("kagent API returned a truncated gRPC-Web frame")
		}
		length := int(binary.BigEndian.Uint32(body[1:5]))
		if length > len(body)-5 {
			return local.Failf("kagent API returned a truncated gRPC-Web payload")
		}
		if body[0]&0x80 != 0 {
			for _, line := range strings.Split(string(body[5:5+length]), "\r\n") {
				if line == "grpc-status: 0" {
					success = true
				}
			}
		} else {
			data = true
		}
		body = body[5+length:]
	}
	if !data || !success {
		return local.Failf("kagent agent-list RPC did not return a successful gRPC-Web response")
	}
	return nil
}

func verifyKagentAPI(session *http.Client) error {
	// Empty ListAgentsRequest in a gRPC-Web frame, matching the pinned browser API.
	request, err := http.NewRequest(http.MethodPost,
		"https://kagent.localhost/api/kagent.api.v1.AgentService/ListAgents",
		bytes.NewReader([]byte{0, 0, 0, 0, 0}))
	if err != nil {
		return err
	}
	request.Header.Set("Content-Type", "application/grpc-web+proto")
	request.Header.Set("X-Grpc-Web", "1")
	response, err := session.Do(request)
	if err != nil {
		return err
	}
	defer func() { _ = response.Body.Close() }()
	if response.StatusCode != http.StatusOK {
		return HTTPError{Status: response.StatusCode}
	}
	body, err := io.ReadAll(io.LimitReader(response.Body, 1<<20))
	if err != nil {
		return err
	}
	return grpcWebSuccess(body)
}

func verifyUI(work string) error {
	if err := local.RequireOwner(); err != nil {
		return err
	}
	token, err := bootstrapToken(work)
	if err != nil {
		return err
	}
	state, err := readJSONFile(filepath.Join(work, "config", "terraform.tfstate"))
	if err != nil {
		return err
	}
	var groups []string
	for _, group := range stateObjects(state, "authentik_group", "application") {
		if group.Str("name") == "factory: Flux Operators" || group.Str("name") == "factory: kagent Admins" {
			groups = append(groups, group.Str("id"))
		}
	}
	if len(groups) != 2 {
		return local.Failf("Both UI operator groups must exist in the applied team configuration")
	}
	api := newAPI(token)
	if err := verifyUIIdentity(api, token, groups, true); err != nil {
		return err
	}
	if err := verifyUIIdentity(api, token, []string{}, false); err != nil {
		return err
	}
	fmt.Println("Disposable operator and unprivileged identities verified both native OIDC UIs and the kagent HTTPS API chain.")
	return nil
}

func verifyUIMain(work string) {
	if err := verifyUI(work); err != nil {
		os.Exit(fail("UI OIDC verification failed", err))
	}
}
