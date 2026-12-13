package main

import (
	"encoding/json"
	"fmt"
	"maps"
	"net/url"
	"os"
	"path/filepath"
	"strings"

	"github.com/osinfra-io/factory/tests/internal/local"
)

func verifyAccessMain(work string) {
	if err := verifyAccess(work); err != nil {
		os.Exit(fail("Application mapping verification failed", err))
	}
}

// stateObjects returns the instance attributes of every resource in the
// OpenTofu state that matches module.authentik_config, kind, and name.
func stateObjects(state local.Object, kind, name string) []local.Object {
	var result []local.Object
	for _, resource := range state.Objects("resources") {
		if resource.Str("module") != "module.authentik_config" || resource.Str("type") != kind || resource.Str("name") != name {
			continue
		}
		for _, instance := range resource.Objects("instances") {
			result = append(result, instance.Obj("attributes"))
		}
	}
	return result
}

func nameSet(items []local.Object, key string) map[string]bool {
	result := map[string]bool{}
	for _, item := range items {
		result[item.Str(key)] = true
	}
	return result
}

func testMapping(api apiFunc, mappingID string, payload any) (local.Object, local.Object, error) {
	result, err := api("propertymappings/all/"+mappingID+"/test/", payload)
	if err != nil {
		return nil, nil, err
	}
	if !result.Flag("successful") {
		return result, nil, nil
	}
	var decoded local.Object
	err = json.Unmarshal([]byte(result.Str("result")), &decoded)
	return result, decoded, err
}

// verifyMemberships confirms the verified local test identity is mapped to
// every application group and is the only live member of each.
func verifyMemberships(api apiFunc, groups []local.Object, mappingID, email string) error {
	profile := map[string]any{"email": email, "verified_email": true}
	result, mapped, err := testMapping(api, mappingID, map[string]any{"context": map[string]any{"info": profile}})
	if err != nil {
		return err
	}
	mappedGroups := map[string]bool{}
	for _, group := range mapped.List("groups") {
		mappedGroups[text(group)] = true
	}
	if len(groups) == 0 || !result.Flag("successful") || !maps.Equal(mappedGroups, nameSet(groups, "name")) {
		return local.Failf("The verified local test identity must be mapped to all application groups; restore access or rerun authentik setup")
	}

	// First Google sign-in can create memberships after OpenTofu last saved state.
	users, err := api("core/users/?"+url.Values{"email": {email}}.Encode(), nil)
	if err != nil {
		return err
	}
	expectedUsers := map[string]bool{}
	for _, user := range users.Objects("results") {
		if user.Flag("is_active") && user.Str("email") == email && user.Obj("attributes").Str("osinfra_google_email") == email {
			expectedUsers[text(user["pk"])] = true
		}
	}
	for _, expected := range groups {
		actual, err := api("core/groups/"+expected.Str("id")+"/", nil)
		if err != nil {
			return err
		}
		if actual.Flag("is_superuser") != expected.Flag("is_superuser") || actual.Str("name") != expected.Str("name") {
			return local.Failf("Application group name or administrative status differs from applied configuration")
		}
		actualUsers := map[string]bool{}
		for _, user := range actual.List("users") {
			actualUsers[text(user)] = true
		}
		if !maps.Equal(actualUsers, expectedUsers) {
			return local.Failf("%s membership differs from the verified local test identity", expected.Str("name"))
		}
	}
	return nil
}

func verifyAccess(work string) error {
	email, ok := os.LookupEnv("TF_VAR_local_test_user_email")
	if !ok {
		return local.Failf("TF_VAR_local_test_user_email is not set")
	}
	token, err := bootstrapToken(work)
	if err != nil {
		return err
	}
	state, err := readJSONFile(filepath.Join(work, "config", "terraform.tfstate"))
	if err != nil {
		return err
	}
	api := newAPI(token)
	objects := func(kind, name string) []local.Object { return stateObjects(state, kind, name) }

	development, err := api("core/applications/?slug=development-oidc", nil)
	if err != nil {
		return err
	}
	if len(development.List("results")) > 0 {
		return local.Failf("The unused Development OIDC application must not exist in the local fixture")
	}

	applications := objects("authentik_application", "browser")
	expectedLaunches := map[string]string{
		"agentgateway":   "https://agentgateway.localhost/ui/",
		"factory-health": "https://dev.localhost/factory-health/auth",
		"kagent":         "https://kagent.localhost/",
	}
	expectedIcons := map[string]string{
		"agentgateway":   "https://docs.osinfra.io/img/authentik/applications/agentgateway.svg",
		"factory-health": "https://docs.osinfra.io/img/mirko-transparent.png",
		"OpenBao":        "https://docs.osinfra.io/img/authentik/applications/openbao.svg",
		"kagent":         "https://docs.osinfra.io/img/authentik/applications/kagent.svg",
	}
	// floor-api is called by machines, so its application is hidden and carries no launch URL or icon.
	hiddenApplications := map[string]bool{"floor": true}
	expectedNames := map[string]bool{"agentgateway": true, "factory-health": true, "floor": true, "kagent": true}
	if !maps.Equal(nameSet(applications, "name"), expectedNames) {
		return local.Failf("Browser applications do not have the expected descriptive names")
	}
	fluxApplications := objects("authentik_application", "flux")
	if len(fluxApplications) != 1 {
		return local.Failf("The native Flux OIDC application must remain configured")
	}
	flux, err := api("core/applications/flux/", nil)
	if err != nil {
		return err
	}
	if flux.Str("name") != "Flux" {
		return local.Failf("The native Flux OIDC application must retain its dashboard entry")
	}
	if flux.Str("meta_launch_url") != "https://flux.localhost/" {
		return local.Failf("The native Flux OIDC application must launch the Flux Web UI, not authentik's own OAuth2 endpoint")
	}
	for _, application := range applications {
		actual, err := api("core/applications/"+application.Str("slug")+"/", nil)
		if err != nil {
			return err
		}
		name := application.Str("name")
		if hiddenApplications[name] {
			if !actual.Flag("meta_hide") || actual.Str("meta_launch_url") != "" || actual.Str("meta_icon") != "" {
				return local.Failf("Machine applications must be hidden and carry no launch URL or icon")
			}
			continue
		}
		if actual.Str("name") != name || actual.Str("meta_launch_url") != expectedLaunches[name] || actual.Str("meta_icon") != expectedIcons[name] {
			return local.Failf("Browser application name, icon, or launch URL differs from the intended configuration")
		}
		if actual.Flag("meta_hide") {
			return local.Failf("Local browser applications must be visible on the application dashboard")
		}
	}

	openbao, err := api("core/applications/openbao/", nil)
	if err != nil {
		return err
	}
	if openbao.Str("meta_icon") != expectedIcons["OpenBao"] || openbao.Flag("meta_hide") {
		return local.Failf("The OpenBao application must use the docs-hosted icon and be visible on the dashboard")
	}

	browserPolicies := objects("authentik_policy_expression", "browser_access")
	expectedPolicyNames := map[string]bool{
		"agentgateway-browser-access":      true,
		"floor-browser-access":             true,
		"kagent-browser-access":            true,
		"local-development-browser-access": true,
	}
	if !maps.Equal(nameSet(browserPolicies, "name"), expectedPolicyNames) {
		return local.Failf("Browser access policy names differ from the expected kebab-case names")
	}
	for _, policy := range browserPolicies {
		live, err := api("policies/all/"+policy.Str("id")+"/", nil)
		if err != nil {
			return err
		}
		if live.Str("name") != policy.Str("name") {
			return local.Failf("A live browser access policy name differs from applied configuration")
		}
	}

	ssoPolicies := objects("authentik_policy_expression", "google_authentication_sso")
	if len(ssoPolicies) != 1 || ssoPolicies[0].Str("name") != "google-source-authentication-require-sso" {
		return local.Failf("The Google SSO policy name differs from the expected kebab-case name")
	}
	ssoPolicy, err := api("policies/all/"+ssoPolicies[0].Str("id")+"/", nil)
	if err != nil {
		return err
	}
	if ssoPolicy.Str("name") != ssoPolicies[0].Str("name") {
		return local.Failf("The live Google SSO policy name differs from applied configuration")
	}

	openbaoProviders := objects("authentik_provider_oauth2", "openbao")
	if len(openbaoProviders) != 1 {
		return local.Failf("The local fixture requires its dedicated OpenBao OAuth provider")
	}
	openbaoProvider, err := api("providers/oauth2/"+openbaoProviders[0].Str("id")+"/", nil)
	if err != nil {
		return err
	}
	grantTypes := map[string]bool{}
	for _, grant := range openbaoProvider.List("grant_types") {
		grantTypes[text(grant)] = true
	}
	if !grantTypes["authorization_code"] {
		return local.Failf("The live OpenBao OAuth provider rejects authorization-code login")
	}

	identities := objects("authentik_property_mapping_source_oauth", "google_username")
	if len(identities) != 1 {
		return local.Failf("The Google identity mapping must be present in applied configuration")
	}
	for _, classification := range []struct {
		info         map[string]any
		expectedType string
	}{
		{map[string]any{"email": "member@osinfra.io", "hd": "osinfra.io", "verified_email": true}, "internal"},
		{map[string]any{"email": "member@osinfra.io", "hd": "osinfra.io", "email_verified": true}, "internal"},
		{map[string]any{"email": "Member@osinfra.io", "hd": "osinfra.io", "verified_email": true}, "internal"},
		{map[string]any{"email": "member@osinfra.io", "verified_email": true}, "external"},
		{map[string]any{"email": "member@example.com", "hd": "example.com", "verified_email": true}, "external"},
		{map[string]any{"email": "member@example.com", "hd": "osinfra.io", "verified_email": true}, "external"},
		{map[string]any{"email": "member@osinfra.io", "hd": "osinfra.io"}, "external"},
		{map[string]any{"email": "member@osinfra.io", "hd": "osinfra.io", "verified_email": "true"}, "external"},
		{map[string]any{"email": "member@osinfra.io", "hd": "osinfra.io", "email_verified": true, "verified_email": false}, "external"},
	} {
		result, mapped, err := testMapping(api, identities[0].Str("id"), map[string]any{"context": map[string]any{"info": classification.info}})
		if err != nil {
			return err
		}
		if !result.Flag("successful") || mapped.Str("username") != classification.info["email"] || mapped.Str("type") != classification.expectedType {
			return local.Failf("Google user classification must require a verified matching Workspace domain")
		}
		if classification.expectedType == "internal" {
			email := strings.ToLower(classification.info["email"].(string))
			if len(mapped) != 4 || mapped.Str("email") != email || mapped.Obj("attributes").Str("osinfra_google_email") != email {
				return local.Failf("Verified internal Google users must receive a normalized trusted email marker")
			}
		} else if len(mapped) != 2 {
			return local.Failf("External Google users must not receive a trusted email marker")
		}
	}

	mappings := objects("authentik_property_mapping_source_oauth", "google_application_groups")
	proxies := objects("authentik_property_mapping_provider_scope", "google_proxy")
	if len(mappings) != 1 || len(proxies) != 1 {
		return local.Failf("Local application mappings must be present in the applied configuration")
	}
	browserProviders := objects("authentik_provider_proxy", "browser")
	if len(browserProviders) == 0 {
		return local.Failf("Applied browser proxy provider state must bound cached claims to ten minutes")
	}
	for _, provider := range browserProviders {
		if provider.Str("access_token_validity") != "minutes=10" {
			return local.Failf("Applied browser proxy provider state must bound cached claims to ten minutes")
		}
	}
	for _, info := range []map[string]any{
		{"email": "test@example.com", "verified_email": true},
		{"email": "test@example.com", "email_verified": true},
	} {
		result, mapped, err := testMapping(api, mappings[0].Str("id"), map[string]any{"context": map[string]any{"info": info}})
		if err != nil {
			return err
		}
		if !result.Flag("successful") {
			return local.Failf("Deployed Google mapping rejected a verified synthetic profile")
		}
		groups, hasGroups := mapped["groups"].([]any)
		if !hasGroups || len(groups) != 0 || mapped.Obj("attributes").Str("osinfra_google_email") != info["email"] {
			return local.Failf("Google mapping did not preserve verified identity and deny an undeclared member")
		}
	}
	for _, verification := range []map[string]any{
		{},
		{"verified_email": false},
		{"verified_email": "true"},
		{"email_verified": true, "verified_email": false},
		{"email_verified": false, "verified_email": true},
	} {
		info := map[string]any{"email": "test@example.com"}
		for key, value := range verification {
			info[key] = value
		}
		result, _, err := testMapping(api, mappings[0].Str("id"), map[string]any{"context": map[string]any{"info": info}})
		if err != nil {
			return err
		}
		if result.Flag("successful") {
			return local.Failf("Deployed Google mapping accepted an unverified or conflicting profile")
		}
	}

	administratorsResponse, err := api("core/users/?username=akadmin", nil)
	if err != nil {
		return err
	}
	administrators := administratorsResponse.Objects("results")
	if len(administrators) != 1 {
		return local.Failf("The owned fixture requires its unique source-independent test administrator")
	}
	result, scope, err := testMapping(api, proxies[0].Str("id"), map[string]any{"user": administrators[0]["pk"], "context": map[string]any{}})
	if err != nil {
		return err
	}
	if !result.Flag("successful") {
		return local.Failf("Deployed verified identity scope failed inside authentik")
	}
	headers := scope.Obj("ak_proxy").Obj("user_attributes").Obj("additionalHeaders")
	if value, ok := headers["X-authentik-osinfra-google-email"]; !ok || value != "" {
		return local.Failf("A source-independent test identity received a verified Google header")
	}

	if err := verifyMemberships(api, objects("authentik_group", "application"), mappings[0].Str("id"), email); err != nil {
		return err
	}
	fmt.Println("Live authentik evaluator verified native/OIDC email fields, unverified denial, source-independent header denial, and application groups.")
	fmt.Println("Applied state confirms browser proxy providers use ten-minute claim validity.")
	fmt.Println("These dry-run checks do not establish real Google browser sign-in or session revocation.")
	return nil
}
