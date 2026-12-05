package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"os"

	"github.com/osinfra-io/factory/tests/internal/local"
)

const (
	brandingTitle = "osinfra.io | Development"
	flowSlug      = "osinfra-authentication-flow"
)

func verifyFlowMain() {
	if err := verifyFlow(local.LoopbackClient(adminPort, nil), baseURL); err != nil {
		os.Exit(fail("Shared authentication verification failed", err))
	}
}

func verifyFlow(client *http.Client, base string) error {
	request, err := http.NewRequest(http.MethodGet, base+"/api/v3/core/brands/current/", nil)
	if err != nil {
		return err
	}
	brand, err := doJSON(client, request)
	if err != nil {
		return err
	}
	if brand.Str("flow_authentication") != flowSlug || brand.Str("branding_title") != brandingTitle {
		return local.Failf("The local hostname did not select the shared brand and custom flow")
	}
	fmt.Println("Live shared brand and custom flow verified.")
	return verifyPasswordFlow(client, base)
}

// verifyPasswordFlow drives the shared flow executor as the local test
// administrator using a fresh cookie session.
func verifyPasswordFlow(client *http.Client, base string) error {
	jar, err := cookiejar.New(nil)
	if err != nil {
		return err
	}
	// The executor answers stage submissions with a 302 back to itself; follow it like a browser.
	session := *client
	session.Jar = jar
	session.CheckRedirect = nil
	executor := base + "/api/v3/flows/executor/" + flowSlug + "/"
	executorURL, err := url.Parse(executor)
	if err != nil {
		return err
	}

	execute := func(payload any) (local.Object, error) {
		method, body := http.MethodGet, io.Reader(nil)
		if payload != nil {
			encoded, err := json.Marshal(payload)
			if err != nil {
				return nil, err
			}
			method, body = http.MethodPost, bytes.NewReader(encoded)
		}
		request, err := http.NewRequest(method, executor, body)
		if err != nil {
			return nil, err
		}
		if payload != nil {
			request.Header.Set("Content-Type", "application/json")
			for _, cookie := range jar.Cookies(executorURL) {
				if cookie.Name == "authentik_csrf" {
					request.Header.Set("X-CSRFToken", cookie.Value)
				}
			}
		}
		return doJSON(&session, request)
	}

	challenge, err := execute(nil)
	if err != nil {
		return err
	}
	if challenge.Str("component") != "ak-stage-identification" {
		return local.Failf("The shared flow did not begin at identification")
	}
	if challenge, err = execute(map[string]string{"uid_field": "akadmin"}); err != nil {
		return err
	}
	if challenge.Str("component") != "ak-stage-password" {
		return local.Failf("The shared flow did not execute its separate password stage")
	}
	if challenge, err = execute(map[string]string{"password": "akadmin"}); err != nil {
		return err
	}
	if challenge.Str("type") != "redirect" {
		switch challenge.Str("component") {
		case "ak-stage-authenticator-validate":
			return local.Failf("The shared flow requires administrator MFA verification")
		case "ak-stage-password":
			return local.Failf("The shared flow rejected the test administrator password")
		case "xak-flow-redirect":
		default:
			return local.Failf("The shared flow did not complete the local administrator login")
		}
	}
	request, err := http.NewRequest(http.MethodGet, base+"/api/v3/core/users/me/", nil)
	if err != nil {
		return err
	}
	response, err := session.Do(request)
	if err != nil {
		return err
	}
	_ = response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return local.Failf("The shared flow did not establish an authenticated session")
	}
	fmt.Println("Shared custom flow executed identification, password, and login successfully (local test administrator).")
	return nil
}
