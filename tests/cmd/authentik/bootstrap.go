package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/osinfra-io/factory/tests/internal/local"
)

var defaultScopeMappings = []string{
	"goauthentik.io/providers/oauth2/scope-email",
	"goauthentik.io/providers/oauth2/scope-entitlements",
	"goauthentik.io/providers/oauth2/scope-openid",
	"goauthentik.io/providers/oauth2/scope-profile",
	"goauthentik.io/providers/proxy/scope-proxy",
}

var defaultFlows = []string{
	"default-authentication-flow",
	"default-provider-authorization-implicit-consent",
	"default-provider-invalidation-flow",
	"default-source-authentication",
}

// missing returns the sorted expected values whose key is not present among items.
func missing(expected []string, items []local.Object, key string) []string {
	available := map[string]bool{}
	for _, item := range items {
		available[item.Str(key)] = true
	}
	result := []string{}
	for _, name := range expected {
		if !available[name] {
			result = append(result, name)
		}
	}
	sort.Strings(result)
	return result
}

func waitBootstrapMain(work string) {
	credentials, err := readJSONFile(filepath.Join(work, "regional", "credentials.tfvars.json"))
	if err != nil {
		os.Exit(fail("Reading authentik bootstrap credentials failed", err))
	}
	token := credentials.Obj("secret_env").Str("AUTHENTIK_BOOTSTRAP_TOKEN")
	if token == "" {
		fmt.Fprintln(os.Stderr, "credentials.tfvars.json has no AUTHENTIK_BOOTSTRAP_TOKEN.")
		os.Exit(1)
	}
	outpostID, err := waitBootstrap(newAPI(token), 300*time.Second, 5*time.Second)
	if err != nil {
		os.Exit(fail("authentik bootstrap wait failed", err))
	}
	content, _ := json.Marshal(map[string]any{"authentik_token": token, "embedded_outpost_id": outpostID})
	if err := os.WriteFile(filepath.Join(work, "config", "bootstrap.tfvars.json"), content, 0o600); err != nil {
		os.Exit(fail("Writing bootstrap.tfvars.json failed", err))
	}
}

// waitBootstrap polls until authentik has created its built-in objects and
// returns the embedded outpost primary key.
func waitBootstrap(api apiFunc, timeout, interval time.Duration) (any, error) {
	deadline := time.Now().Add(timeout)
	missingScopes := defaultScopeMappings
	missingFlows := defaultFlows
	for {
		outposts, err := bootstrapState(api, &missingFlows, &missingScopes)
		if err == nil {
			return outposts[0]["pk"], nil
		}
		if _, ok := err.(notReady); !ok {
			fmt.Fprintf(os.Stderr, "Waiting for authentik bootstrap (%s).\n", redactedMessage(err))
		}
		if !time.Now().Before(deadline) {
			if len(missingFlows) > 0 {
				return nil, local.Failf("Timed out waiting for built-in authentik flows: %s.", strings.Join(missingFlows, ", "))
			}
			if len(missingScopes) > 0 {
				return nil, local.Failf("Timed out waiting for built-in OAuth scope mappings: %s.", strings.Join(missingScopes, ", "))
			}
			return nil, local.Failf("Timed out waiting for built-in authentik objects; inspect server/worker logs.")
		}
		time.Sleep(interval)
	}
}

// notReady signals a successful poll whose objects are still incomplete.
type notReady struct{}

func (notReady) Error() string { return "authentik bootstrap is not ready" }

func bootstrapState(api apiFunc, missingFlows, missingScopes *[]string) ([]local.Object, error) {
	response, err := api("outposts/instances/?managed=goauthentik.io%2Foutposts%2Fembedded", nil)
	if err != nil {
		return nil, err
	}
	outposts := response.Objects("results")
	var flows []local.Object
	for _, slug := range defaultFlows {
		response, err := api("flows/instances/?slug="+slug, nil)
		if err != nil {
			return nil, err
		}
		flows = append(flows, response.Objects("results")...)
	}
	response, err = api("stages/identification/?name=default-authentication-identification", nil)
	if err != nil {
		return nil, err
	}
	stages := response.Objects("results")
	response, err = api("propertymappings/provider/scope/?page_size=100", nil)
	if err != nil {
		return nil, err
	}
	*missingFlows = missing(defaultFlows, flows, "slug")
	*missingScopes = missing(defaultScopeMappings, response.Objects("results"), "managed")
	if len(outposts) == 1 && len(stages) == 1 && len(*missingFlows) == 0 && len(*missingScopes) == 0 {
		return outposts, nil
	}
	return nil, notReady{}
}
