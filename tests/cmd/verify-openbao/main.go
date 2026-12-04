// Command verify-openbao checks the local OpenBao OIDC setup and team policy
// capabilities through the loopback gateway without logging tokens.
package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"

	"github.com/osinfra-io/factory/tests/internal/local"
)

const (
	hostname        = "openbao.localhost"
	authentikIssuer = "https://authentik.localhost/application/o/openbao/"
	teamPath        = "factory/local-verification"
	otherTeamPath   = "other/local-verification"
)

var (
	callbacks = []string{
		"http://localhost:8250/oidc/callback",
		"https://openbao.localhost/ui/vault/auth/oidc/oidc/callback",
	}
	policies = map[string]string{
		"reader": "factory-openbao-secret-readers",
		"writer": "factory-openbao-secret-writers",
		"admin":  "factory-openbao-secret-admins",
	}
	client = local.LoopbackClient(443, nil)
)

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "Usage: verify-openbao WORK_DIR")
		os.Exit(2)
	}
	if err := run(os.Args[1]); err != nil {
		message := "unexpected error"
		var value local.ValueError
		if errors.As(err, &value) {
			message = value.Message
		}
		fmt.Fprintf(os.Stderr, "OpenBao access verification failed: %s\n", message)
		os.Exit(1)
	}
	fmt.Println("OpenBao OIDC configuration and team policy capabilities verified.")
}

func run(work string) error {
	content, err := os.ReadFile(filepath.Join(work, "openbao-init.json"))
	if err != nil {
		return local.Failf("OpenBao local initialization file is missing; run tests/openbao/setup.sh first")
	}
	var initFile local.Object
	if err := json.Unmarshal(content, &initFile); err != nil {
		return err
	}
	rootToken := initFile.Str("root_token")
	if rootToken == "" {
		return local.Failf("OpenBao local initialization file is incomplete")
	}
	return verify(rootToken)
}

// api issues one OpenBao request and decodes its JSON body when present.
func api(token, method, path string, body any) (int, local.Object, error) {
	var reader io.Reader
	if body != nil {
		encoded, err := json.Marshal(body)
		if err != nil {
			return 0, nil, err
		}
		reader = bytes.NewReader(encoded)
	}
	request, err := http.NewRequest(method, "https://"+hostname+"/v1/"+path, reader)
	if err != nil {
		return 0, nil, err
	}
	request.Header.Set("X-Vault-Token", token)
	if body != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	response, err := client.Do(request)
	if err != nil {
		return 0, nil, local.Failf("%s %s request failed", method, path)
	}
	defer func() { _ = response.Body.Close() }()
	content, err := io.ReadAll(response.Body)
	if err != nil {
		return 0, nil, local.Failf("%s %s returned an unreadable response", method, path)
	}
	if len(content) == 0 {
		return response.StatusCode, local.Object{}, nil
	}
	var payload local.Object
	if err := json.Unmarshal(content, &payload); err != nil {
		return 0, nil, local.Failf("%s %s returned invalid JSON", method, path)
	}
	return response.StatusCode, payload, nil
}

func expect(token, method, path string, expected []int, body any) (local.Object, error) {
	status, payload, err := api(token, method, path, body)
	if err != nil {
		return nil, err
	}
	for _, code := range expected {
		if status == code {
			return payload, nil
		}
	}
	return nil, local.Failf("%s %s returned HTTP %d; expected %v", method, path, status, expected)
}

var (
	ok        = []int{200}
	okOrEmpty = []int{200, 204}
	forbidden = []int{403}
)

func verifyOIDC(rootToken string) error {
	configResponse, err := expect(rootToken, http.MethodGet, "auth/oidc/config", ok, nil)
	if err != nil {
		return err
	}
	config := configResponse.Obj("data")
	if config.Str("oidc_discovery_url") != authentikIssuer || config.Str("oidc_client_id") != "openbao" ||
		config.Str("default_role") != "default" || config.Str("oidc_discovery_ca_pem") == "" {
		return local.Failf("OpenBao OIDC issuer, client ID, default role, or discovery CA does not match the local authentik provider")
	}

	mounts, err := expect(rootToken, http.MethodGet, "sys/auth", ok, nil)
	if err != nil {
		return err
	}
	if mounts.Obj("data").Obj("oidc/").Obj("config").Str("listing_visibility") != "unauth" {
		return local.Failf("OpenBao OIDC auth mount is not visible to unauthenticated UI users")
	}

	roleResponse, err := expect(rootToken, http.MethodGet, "auth/oidc/role/default", ok, nil)
	if err != nil {
		return err
	}
	role := roleResponse.Obj("data")
	if role.Str("role_type") != "oidc" || role.Str("groups_claim") != "groups" ||
		!reflect.DeepEqual(role.Strings("allowed_redirect_uris"), callbacks) ||
		fmt.Sprint(role["token_max_ttl"]) != "3600" {
		return local.Failf("OpenBao OIDC role is missing the expected claims, callbacks, or one-hour TTL")
	}

	for _, callback := range callbacks {
		result, err := expect("", http.MethodPost, "auth/oidc/oidc/auth_url", ok,
			map[string]string{"role": "default", "redirect_uri": callback})
		if err != nil {
			return err
		}
		authorization, err := url.Parse(result.Obj("data").Str("auth_url"))
		if err != nil || authorization.Scheme != "https" || authorization.Host != "authentik.localhost" ||
			authorization.Path != "/application/o/authorize/" {
			return local.Failf("OpenBao did not generate the expected authentik authorization endpoint")
		}
		if err := probeAuthorization(authorization); err != nil {
			return err
		}
	}
	return nil
}

// probeAuthorization confirms authentik redirects the OpenBao authorization
// request into its login flow rather than rejecting it.
func probeAuthorization(authorization *url.URL) error {
	request, err := http.NewRequest(http.MethodGet, authorization.String(), nil)
	if err != nil {
		return err
	}
	response, err := client.Do(request)
	if err != nil {
		return local.Failf("GET %s request failed", authorization.Path)
	}
	defer func() { _ = response.Body.Close() }()
	_, _ = io.Copy(io.Discard, response.Body)
	location, err := url.Parse(response.Header.Get("Location"))
	if err != nil {
		location = &url.URL{}
	}
	if response.StatusCode != http.StatusFound || location.Query().Has("error") ||
		(location.Host != "" && location.Host != "authentik.localhost") ||
		!strings.HasPrefix(location.Path, "/if/flow/") {
		return local.Failf("authentik rejected the OpenBao authorization request before browser sign-in")
	}
	return nil
}

func createToken(rootToken, policy string) (string, error) {
	result, err := expect(rootToken, http.MethodPost, "auth/token/create", ok,
		map[string]any{"policies": []string{policy}, "no_parent": true, "ttl": "5m", "renewable": false})
	if err != nil {
		return "", err
	}
	token := result.Obj("auth").Str("client_token")
	if token == "" {
		return "", local.Failf("OpenBao did not issue a temporary token for policy %s", policy)
	}
	return token, nil
}

func verify(rootToken string) error {
	if err := verifyOIDC(rootToken); err != nil {
		return err
	}

	mounts, err := expect(rootToken, http.MethodGet, "sys/mounts", ok, nil)
	if err != nil {
		return err
	}
	teamMount := mounts.Obj("data").Obj("kv2/")
	if teamMount.Str("type") != "kv" || teamMount.Obj("options").Str("version") != "2" {
		return local.Failf("The kv2 KV v2 mount is not configured")
	}

	secret, err := expect(rootToken, http.MethodGet, "kv2/data/factory/README", ok, nil)
	if err != nil {
		return err
	}
	readme := secret.Obj("data").Obj("data").Str("README")
	if !strings.Contains(readme, "bao login -method=oidc -path=oidc role=default") ||
		!strings.Contains(readme, "bao kv get kv2/factory/README") ||
		!strings.Contains(readme, "bao kv put kv2/factory/my-secret") {
		return local.Failf("The factory README secret is missing its OpenBao usage instructions")
	}

	for _, policy := range policies {
		if _, err := expect(rootToken, http.MethodGet, "sys/policies/acl/"+policy, ok, nil); err != nil {
			return err
		}
	}

	if _, err := expect(rootToken, http.MethodPost, "kv2/data/"+teamPath, ok, data("fixture")); err != nil {
		return err
	}

	tokens := map[string]string{}
	defer func() {
		// Cleanup is best effort; failures here must not mask the verification result.
		for _, token := range tokens {
			_, _, _ = api(token, http.MethodPost, "auth/token/revoke-self", nil)
		}
		for _, path := range []string{teamPath, teamPath + "-writer", teamPath + "-admin", otherTeamPath} {
			_, _, _ = api(rootToken, http.MethodDelete, "kv2/metadata/"+path, nil)
		}
	}()
	for access, policy := range policies {
		token, err := createToken(rootToken, policy)
		if err != nil {
			return err
		}
		tokens[access] = token
	}

	steps := []step{
		{tokens["reader"], http.MethodGet, "kv2/data/" + teamPath, ok, nil},
		{tokens["reader"], http.MethodGet, "kv2/data/factory/README", ok, nil},
	}
	if err := runSteps(steps); err != nil {
		return err
	}
	listing, err := expect(tokens["reader"], http.MethodGet, "kv2/metadata?list=true", ok, nil)
	if err != nil {
		return err
	}
	teamList := listing.Obj("data").Strings("keys")
	if !slices.Equal(teamList, []string{"factory/"}) {
		return local.Failf("The reader's top-level team listing does not match the registered local teams (found: %v)", teamList)
	}

	writerPath := "kv2/data/" + teamPath + "-writer"
	adminPath := "kv2/data/" + teamPath + "-admin"
	versions := map[string][]int{"versions": {1}}
	steps = []step{
		{rootToken, http.MethodPost, "kv2/data/" + otherTeamPath, ok, data("fixture")},
		{tokens["reader"], http.MethodPost, "kv2/data/" + teamPath, forbidden, data("denied")},
		{tokens["reader"], http.MethodGet, "kv2/data/other/README", forbidden, nil},
		{tokens["reader"], http.MethodGet, "kv2/data/" + otherTeamPath, forbidden, nil},

		{tokens["writer"], http.MethodPost, writerPath, ok, data("created")},
		{tokens["writer"], http.MethodPost, writerPath, ok, data("updated")},
		{tokens["writer"], http.MethodPost, "kv2/data/" + otherTeamPath, forbidden, data("denied")},
		{tokens["writer"], http.MethodDelete, writerPath, forbidden, nil},
		{tokens["writer"], http.MethodDelete, "kv2/metadata/" + teamPath + "-writer", forbidden, nil},
		{tokens["writer"], http.MethodPost, "kv2/delete/" + teamPath + "-writer", forbidden, versions},
		{tokens["writer"], http.MethodPost, "kv2/undelete/" + teamPath + "-writer", forbidden, versions},
		{tokens["writer"], http.MethodPost, "kv2/destroy/" + teamPath + "-writer", forbidden, versions},

		{rootToken, http.MethodPost, adminPath, ok, data("admin")},
		{tokens["admin"], http.MethodPost, "kv2/delete/" + teamPath + "-admin", okOrEmpty, versions},
		{tokens["admin"], http.MethodPost, "kv2/undelete/" + teamPath + "-admin", okOrEmpty, versions},
		{tokens["admin"], http.MethodPost, "kv2/destroy/" + teamPath + "-admin", okOrEmpty, versions},
		{tokens["admin"], http.MethodPost, "kv2/data/" + otherTeamPath, forbidden, data("denied")},
		{tokens["admin"], http.MethodPost, "kv2/destroy/" + otherTeamPath, forbidden, versions},
	}
	return runSteps(steps)
}

func data(value string) map[string]any {
	return map[string]any{"data": map[string]string{"value": value}}
}

// step is one expected OpenBao response for a given token.
type step struct {
	token    string
	method   string
	path     string
	expected []int
	body     any
}

func runSteps(steps []step) error {
	for _, step := range steps {
		if _, err := expect(step.token, step.method, step.path, step.expected, step.body); err != nil {
			return err
		}
	}
	return nil
}
