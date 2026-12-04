package main

import (
	"reflect"
	"testing"

	"github.com/osinfra-io/factory/tests/internal/local"
)

func objectsWith(key string, values ...string) []local.Object {
	result := make([]local.Object, 0, len(values))
	for _, value := range values {
		result = append(result, local.Object{key: value})
	}
	return result
}

func TestWaitsUntilAllBuiltinScopeMappingsExist(t *testing.T) {
	mappings := objectsWith("managed",
		"goauthentik.io/providers/oauth2/scope-email",
		"goauthentik.io/providers/oauth2/scope-openid",
	)
	want := []string{
		"goauthentik.io/providers/oauth2/scope-entitlements",
		"goauthentik.io/providers/oauth2/scope-profile",
		"goauthentik.io/providers/proxy/scope-proxy",
	}
	if got := missing(defaultScopeMappings, mappings, "managed"); !reflect.DeepEqual(got, want) {
		t.Fatalf("missing scope mappings = %v, want %v", got, want)
	}
}

func TestWaitsForEveryDefaultFlowUsedByConfiguration(t *testing.T) {
	want := []string{
		"default-provider-authorization-implicit-consent",
		"default-provider-invalidation-flow",
		"default-source-authentication",
	}
	if got := missing(defaultFlows, objectsWith("slug", "default-authentication-flow"), "slug"); !reflect.DeepEqual(got, want) {
		t.Fatalf("missing flows = %v, want %v", got, want)
	}
	if got := missing(defaultFlows, objectsWith("slug", defaultFlows...), "slug"); len(got) != 0 {
		t.Fatalf("missing flows = %v, want none", got)
	}
}

func TestAllBuiltinScopeMappingsAllowConfiguration(t *testing.T) {
	if got := missing(defaultScopeMappings, objectsWith("managed", defaultScopeMappings...), "managed"); len(got) != 0 {
		t.Fatalf("missing scope mappings = %v, want none", got)
	}
}

func TestUnmanagedAndOtherMappingsDoNotSatisfyReadiness(t *testing.T) {
	mappings := []local.Object{
		{"managed": nil},
		{"managed": "goauthentik.io/providers/oauth2/scope-custom"},
	}
	if got := missing(defaultScopeMappings, mappings, "managed"); !reflect.DeepEqual(got, defaultScopeMappings) {
		t.Fatalf("missing scope mappings = %v, want %v", got, defaultScopeMappings)
	}
}
