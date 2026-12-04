package main

import (
	"reflect"
	"testing"
)

func object(name string, deps ...string) item {
	var it item
	it.Metadata.Name = name
	for _, dep := range deps {
		it.Spec.DependsOn = append(it.Spec.DependsOn, struct {
			Name string `json:"name"`
		}{dep})
	}
	return it
}

func TestOrdersDependenciesFirstAndIgnoresOtherStages(t *testing.T) {
	items := []item{
		object("assembly-us-east1-sandbox"),
		object("runtime-us-east1-b-sandbox", "assembly-us-east1-sandbox"),
		object("istio-us-east1-b-sandbox", "runtime-us-east1-b-sandbox", "istio-global-sandbox"),
		object("authentik-config-sandbox", "istio-us-east1-b-sandbox", "authentik-global-sandbox"),
		object("openbao-config-sandbox", "authentik-config-sandbox"),
		object("istio-us-east1-b-non-production"),
	}
	got, err := tiers(items, "sandbox")
	if err != nil {
		t.Fatal(err)
	}
	want := [][]string{
		{"runtime-us-east1-b-sandbox"},
		{"istio-us-east1-b-sandbox"},
		{"authentik-config-sandbox"},
		{"openbao-config-sandbox"},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("tiers = %v, want %v", got, want)
	}
}

func TestRejectsCycles(t *testing.T) {
	items := []item{
		object("istio-us-east1-b-sandbox", "mesh-us-east1-b-sandbox"),
		object("mesh-us-east1-b-sandbox", "istio-us-east1-b-sandbox"),
	}
	if _, err := tiers(items, "sandbox"); err != errCycle {
		t.Fatalf("err = %v, want %v", err, errCycle)
	}
}
