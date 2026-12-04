// Command feature-gates prepares feature-gate edits for the supported Docker
// Desktop Kind node.
package main

import (
	"errors"
	"fmt"
	"os"
	"slices"
	"strings"
)

var gates = []string{"ClusterTrustBundle", "ClusterTrustBundleProjection", "PodCertificateRequest"}

var (
	apiFlag      = "    - --feature-gates=" + joinGates()
	runtimeFlag  = "    - --runtime-config=certificates.k8s.io/v1beta1=true"
	kubeletGates = kubeletGatesBlock()
)

func joinGates() string {
	parts := make([]string, len(gates))
	for i, gate := range gates {
		parts[i] = gate + "=true"
	}
	return strings.Join(parts, ",")
}

func kubeletGatesBlock() string {
	var b strings.Builder
	b.WriteString("featureGates:\n")
	for _, gate := range gates {
		fmt.Fprintf(&b, "  %s: true\n", gate)
	}
	return b.String()
}

func splitLines(text string) []string {
	if text == "" {
		return nil
	}
	return strings.Split(strings.TrimSuffix(text, "\n"), "\n")
}

func linesWithPrefix(lines []string, prefix string) []string {
	var matches []string
	for _, line := range lines {
		if strings.HasPrefix(strings.TrimSpace(line), prefix) {
			matches = append(matches, line)
		}
	}
	return matches
}

// prepare returns the API server manifest and kubelet configuration with the
// required feature gates enabled, or the inputs unchanged when already set.
func prepare(apiserver, kubelet string) (string, string, error) {
	apiLines := splitLines(apiserver)
	runtime := linesWithPrefix(apiLines, "- --runtime-config=")
	flags := linesWithPrefix(apiLines, "- --feature-gates=")
	if strings.Contains(apiserver, `\`) || strings.Contains(kubelet, `\`) {
		return "", "", errors.New("escaped YAML needs manual review")
	}
	if !slices.Contains(apiLines, "kind: Pod") || len(runtime) != 1 || strings.Count(apiserver, "--runtime-config") != 1 {
		return "", "", errors.New("unsupported API server manifest")
	}
	if !slices.Contains(splitLines(kubelet), "kind: KubeletConfiguration") {
		return "", "", errors.New("unsupported kubelet configuration")
	}
	if slices.Equal(runtime, []string{runtimeFlag}) && slices.Equal(flags, []string{apiFlag}) &&
		strings.Count(apiserver, "--feature-gates") == 1 &&
		strings.Count(kubelet, "featureGates") == 1 && strings.Contains(kubelet, kubeletGates) {
		return apiserver, kubelet, nil
	}
	if !slices.Equal(runtime, []string{"    - --runtime-config="}) || strings.Contains(apiserver, "--feature-gates") {
		return "", "", errors.New("existing API server runtime or feature-gate configuration needs manual review")
	}
	if strings.Contains(kubelet, "featureGates") {
		return "", "", errors.New("existing kubelet feature-gate configuration needs manual review")
	}
	updatedAPI := strings.Replace(apiserver, runtime[0], runtimeFlag+"\n"+apiFlag, 1)
	updatedKubelet := strings.TrimRight(kubelet, "\n") + "\n" + kubeletGates
	return updatedAPI, updatedKubelet, nil
}

func run(args []string) error {
	if len(args) != 4 {
		return errors.New("usage: feature-gates APISERVER KUBELET OUTPUT_APISERVER OUTPUT_KUBELET")
	}
	apiserver, err := os.ReadFile(args[0])
	if err != nil {
		return err
	}
	kubelet, err := os.ReadFile(args[1])
	if err != nil {
		return err
	}
	updatedAPI, updatedKubelet, err := prepare(string(apiserver), string(kubelet))
	if err != nil {
		return err
	}
	if err := os.WriteFile(args[2], []byte(updatedAPI), 0o600); err != nil {
		return err
	}
	return os.WriteFile(args[3], []byte(updatedKubelet), 0o600)
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
