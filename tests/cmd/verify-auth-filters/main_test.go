package main

import "testing"

var (
	stripFilter = map[string]any{
		"name":         "envoy.filters.http.lua",
		"typed_config": map[string]any{"inlineCode": "handle:headers():remove(key)"},
	}
	authFilter  = map[string]any{"name": "envoy.filters.http.ext_authz"}
	guardFilter = map[string]any{
		"name":         "envoy.filters.http.lua",
		"typed_config": map[string]any{"inlineCode": "Declared application access denied"},
	}
)

func filters(entries ...any) map[string]any {
	return map[string]any{"http_filters": entries}
}

func TestRealListenerNesting(t *testing.T) {
	count, err := checkFilterOrder(map[string]any{
		"configs": []any{map[string]any{"listeners": []any{filters(stripFilter, authFilter)}}},
	})
	if err != nil || count != 1 {
		t.Fatalf("got %d, %v; want 1, nil", count, err)
	}
}

func TestWrongOrderAndDuplicatesFail(t *testing.T) {
	for _, chain := range [][]any{
		{authFilter, stripFilter},
		{authFilter},
		{stripFilter, authFilter, authFilter},
		{stripFilter, stripFilter, authFilter},
	} {
		if _, err := checkFilterOrder(filters(chain...)); err == nil {
			t.Errorf("expected error for chain %v", chain)
		}
	}
}

func TestMissingAuthIsNotProof(t *testing.T) {
	count, err := checkFilterOrder(filters(stripFilter))
	if err != nil || count != 0 {
		t.Fatalf("got %d, %v; want 0, nil", count, err)
	}
}

func TestRetiredGuardFails(t *testing.T) {
	if _, err := checkFilterOrder(filters(stripFilter, authFilter, guardFilter)); err == nil {
		t.Fatal("expected error for retired guard filter")
	}
}

func TestEnvoyNormalizedSourceCode(t *testing.T) {
	guard := map[string]any{
		"name": "envoy.filters.http.lua",
		"typed_config": map[string]any{
			"default_source_code": map[string]any{"inline_string": "Declared application access denied"},
		},
	}
	strip := map[string]any{
		"name":         "envoy.filters.http.lua",
		"typed_config": map[string]any{"inline_code": "handle:headers():remove(key)"},
	}
	count, err := checkFilterOrder(filters(strip, authFilter))
	if err != nil || count != 1 {
		t.Fatalf("got %d, %v; want 1, nil", count, err)
	}
	if _, err := checkFilterOrder(filters(strip, authFilter, guard)); err == nil {
		t.Fatal("expected error for normalized retired guard filter")
	}
}
