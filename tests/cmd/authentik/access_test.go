package main

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/osinfra-io/factory/tests/internal/local"
)

func TestMembershipTracksVerifiedEnrollmentNotSavedUserIDs(t *testing.T) {
	email := "test+local@example.com"
	group := local.Object{"id": "admins", "name": "factory: Authentik Admins", "is_superuser": true, "users": []any{}}
	verified := local.Object{"pk": 42.0, "is_active": true, "email": email, "attributes": map[string]any{"osinfra_google_email": email}}
	unverified := local.Object{"pk": 43.0, "is_active": true, "email": email, "attributes": map[string]any{}}
	for _, tc := range []struct {
		users   []any
		members []any
		mapped  []any
		err     string
	}{
		{[]any{}, []any{}, []any{group["name"]}, ""},
		{[]any{map[string]any(verified), map[string]any(unverified)}, []any{42.0}, []any{group["name"]}, ""},
		{[]any{map[string]any(verified)}, []any{}, []any{group["name"]}, "membership differs"},
		{[]any{map[string]any(unverified)}, []any{43.0}, []any{group["name"]}, "membership differs"},
		{[]any{}, []any{}, []any{}, "restore access"},
	} {
		t.Run(fmt.Sprintf("members=%v mapped=%v", tc.members, tc.mapped), func(t *testing.T) {
			mappedJSON, _ := json.Marshal(map[string]any{"groups": tc.mapped})
			responses := map[string]local.Object{
				"propertymappings/all/google/test/":            {"successful": true, "result": string(mappedJSON)},
				"core/users/?email=test%2Blocal%40example.com": {"results": tc.users},
				"core/groups/admins/": {
					"id": "admins", "name": group["name"], "is_superuser": true, "users": tc.members,
				},
			}
			api := func(path string, payload any) (local.Object, error) {
				response, ok := responses[path]
				if !ok {
					t.Fatalf("unexpected API path %q", path)
				}
				return response, nil
			}
			err := verifyMemberships(api, []local.Object{group}, "google", email)
			if tc.err == "" {
				if err != nil {
					t.Fatalf("verifyMemberships() = %v, want success", err)
				}
				return
			}
			assertValueError(t, err, tc.err)
		})
	}
}

func TestStateObjectsSelectAuthentikConfigModuleInstances(t *testing.T) {
	var state local.Object
	if err := json.Unmarshal([]byte(`{"resources": [
		{"module": "module.authentik_config", "type": "authentik_group", "name": "application",
		 "instances": [{"attributes": {"id": "a"}}, {"attributes": {"id": "b"}}]},
		{"module": "module.other", "type": "authentik_group", "name": "application",
		 "instances": [{"attributes": {"id": "c"}}]},
		{"type": "authentik_group", "name": "application", "instances": [{"attributes": {"id": "d"}}]}
	]}`), &state); err != nil {
		t.Fatal(err)
	}
	var ids []string
	for _, attributes := range stateObjects(state, "authentik_group", "application") {
		ids = append(ids, attributes.Str("id"))
	}
	if got := strings.Join(ids, ","); got != "a,b" {
		t.Fatalf("state objects = %q, want a,b", got)
	}
}
