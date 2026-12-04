// Command runtime-order orders Runtime Floor objects for teardown and rebuild.
//
// It reads `kubectl get terraform -o json` from stdin and prints one dependency
// tier per line (space-separated object names). Tiers list dependencies first;
// runtime.sh reverses them for `down`. Usage: runtime-order <environment>
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"regexp"
	"sort"
	"strings"
)

var configStages = []string{"authentik-config", "openbao-config"}

var errCycle = errors.New("dependency cycle among Runtime objects")

type item struct {
	Metadata struct {
		Name string `json:"name"`
	} `json:"metadata"`
	Spec struct {
		DependsOn []struct {
			Name string `json:"name"`
		} `json:"dependsOn"`
	} `json:"spec"`
}

type list struct {
	Items []item `json:"items"`
}

// tiers groups the zonal and config-stage objects of environment into tiers
// such that every object's dependencies appear in an earlier tier.
func tiers(items []item, environment string) ([][]string, error) {
	zonal := regexp.MustCompile(`-us-east[14]-[a-f]-` + regexp.QuoteMeta(environment) + `$`)
	nodes := map[string]bool{}
	for _, it := range items {
		name := it.Metadata.Name
		if zonal.MatchString(name) {
			nodes[name] = true
			continue
		}
		for _, stage := range configStages {
			if name == stage+"-"+environment {
				nodes[name] = true
			}
		}
	}

	deps := map[string][]string{}
	for _, it := range items {
		name := it.Metadata.Name
		if !nodes[name] {
			continue
		}
		deps[name] = nil
		for _, dep := range it.Spec.DependsOn {
			if nodes[dep.Name] {
				deps[name] = append(deps[name], dep.Name)
			}
		}
	}

	var result [][]string
	done := map[string]bool{}
	for len(done) < len(nodes) {
		var tier []string
		for name := range nodes {
			if done[name] {
				continue
			}
			ready := true
			for _, dep := range deps[name] {
				if !done[dep] {
					ready = false
					break
				}
			}
			if ready {
				tier = append(tier, name)
			}
		}
		if len(tier) == 0 {
			return nil, errCycle
		}
		sort.Strings(tier)
		result = append(result, tier)
		for _, name := range tier {
			done[name] = true
		}
	}
	return result, nil
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "Usage: runtime-order <environment>")
		os.Exit(2)
	}
	var objects list
	if err := json.NewDecoder(os.Stdin).Decode(&objects); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	ordered, err := tiers(objects.Items, os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	for _, tier := range ordered {
		fmt.Println(strings.Join(tier, " "))
	}
}
