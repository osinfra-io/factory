// Command verify-auth-filters checks the effective owned gateway filter chain,
// not merely EnvoyFilter manifests.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/osinfra-io/factory/tests/internal/local"
)

func stringField(m map[string]any, key string) string {
	s, _ := m[key].(string)
	return s
}

func luaCode(entry map[string]any) string {
	config, _ := entry["typed_config"].(map[string]any)
	if code := stringField(config, "inlineCode"); code != "" {
		return code
	}
	if code := stringField(config, "inline_code"); code != "" {
		return code
	}
	source, _ := config["default_source_code"].(map[string]any)
	return stringField(source, "inline_string")
}

// checkFilterOrder walks a decoded config_dump and returns the number of
// authenticated listeners whose chain strips identity before ext_authz.
func checkFilterOrder(value any) (int, error) {
	switch v := value.(type) {
	case []any:
		total := 0
		for _, item := range v {
			n, err := checkFilterOrder(item)
			if err != nil {
				return 0, err
			}
			total += n
		}
		return total, nil
	case map[string]any:
		checked := 0
		filters, _ := v["http_filters"].([]any)
		var strip, auth, guard []int
		for index, item := range filters {
			entry, _ := item.(map[string]any)
			name := stringField(entry, "name")
			code := luaCode(entry)
			if name == "envoy.filters.http.ext_authz" {
				auth = append(auth, index)
			}
			if name == "envoy.filters.http.lua" && strings.Contains(code, "handle:headers():remove(key)") {
				strip = append(strip, index)
			}
			if name == "envoy.filters.http.lua" && strings.Contains(code, "Declared application access denied") {
				guard = append(guard, index)
			}
		}
		if len(guard) > 0 {
			return 0, errors.New("retired application authorization Lua filter is still installed")
		}
		if len(auth) > 0 {
			if len(strip) != 1 || len(auth) != 1 {
				return 0, errors.New("authenticated listener requires exactly one strip and ext_authz filter")
			}
			if strip[0] >= auth[0] {
				return 0, errors.New("identity stripping must precede ext_authz")
			}
			checked++
		}
		for key, child := range v {
			if key == "http_filters" {
				continue
			}
			n, err := checkFilterOrder(child)
			if err != nil {
				return 0, err
			}
			checked += n
		}
		return checked, nil
	}
	return 0, nil
}

func kube(args ...string) (string, error) {
	out, err := local.Kubectl(args...)
	if err != nil {
		return "", errors.New("owned gateway configuration query failed; inspect the local Istio component")
	}
	return out, nil
}

func run() error {
	if err := local.RequireOwner(); err != nil {
		return err
	}
	deadline := time.Now().Add(120 * time.Second)
	for {
		raw, err := kube("get", "pods", "--namespace=istio-ingress",
			"--selector=gateway.networking.k8s.io/gateway-name=gateway", "--output=json")
		if err != nil {
			return err
		}
		var list struct {
			Items []struct {
				Metadata struct {
					Name string `json:"name"`
				} `json:"metadata"`
			} `json:"items"`
		}
		if err := json.Unmarshal([]byte(raw), &list); err != nil {
			return errors.New("owned gateway configuration query failed; inspect the local Istio component")
		}
		if len(list.Items) == 0 {
			return errors.New("no owned ingress gateway pods found")
		}
		allChecked := true
		for _, pod := range list.Items {
			dump, err := kube("exec", "--namespace=istio-ingress", pod.Metadata.Name,
				"--container=istio-proxy", "--", "pilot-agent", "request", "GET", "config_dump")
			if err != nil {
				return err
			}
			var config any
			if err := json.Unmarshal([]byte(dump), &config); err != nil {
				return errors.New("owned gateway configuration query failed; inspect the local Istio component")
			}
			count, err := checkFilterOrder(config)
			if err != nil {
				return err
			}
			if count == 0 {
				allChecked = false
			}
		}
		if allChecked {
			fmt.Println("Live gateway filter order verified: identity stripping -> authentik ext_authz; no application authorization Lua.")
			return nil
		}
		if !time.Now().Before(deadline) {
			return errors.New("timed out waiting for identity stripping and ext_authz in every ingress gateway")
		}
		time.Sleep(2 * time.Second)
	}
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
