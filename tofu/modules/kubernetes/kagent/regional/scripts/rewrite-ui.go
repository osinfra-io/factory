// Command rewrite-ui re-encrypts the pinned kagent UI's existing controller routes.
package main

import (
	"fmt"
	"io"
	"os"
	"strings"
)

func rewrite(input string) (string, error) {
	if strings.Count(input, "upstream kagent_backend {") != 1 {
		return "", fmt.Errorf("expected exactly one kagent UI nginx upstream")
	}
	if strings.Count(input, "http {\n") != 1 {
		return "", fmt.Errorf("expected exactly one kagent UI nginx HTTP block")
	}
	// The chart uses the configured namespace, so find the upstream's single server line.
	start := strings.Index(input, "upstream kagent_backend {")
	end := strings.Index(input[start:], "}")
	if end < 0 {
		return "", fmt.Errorf("kagent UI upstream block is incomplete")
	}
	block := input[start : start+end]
	lines := strings.Split(block, "\n")
	found := 0
	for _, line := range lines {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "server ") && strings.HasSuffix(trimmed, ":8083;") {
			input = strings.Replace(input, line, strings.Replace(line, ":8083;", ":8443;", 1), 1)
			found++
		}
	}
	if found != 1 {
		return "", fmt.Errorf("kagent UI controller authority does not match the pinned chart")
	}
	if !strings.Contains(input, "proxy_pass http://kagent_backend") {
		return "", fmt.Errorf("kagent UI has no expected controller proxy routes")
	}
	input = strings.ReplaceAll(input, "proxy_pass http://kagent_backend", "proxy_pass https://kagent_backend")
	input = strings.Replace(input, "http {\n", "http {\n        large_client_header_buffers 4 32k;\n        proxy_ssl_verify on;\n        proxy_ssl_trusted_certificate /etc/controller-ca/tls.crt;\n        proxy_ssl_server_name on;\n        proxy_ssl_name kagent-controller;\n", 1)
	return input, nil
}

func main() {
	input, err := io.ReadAll(os.Stdin)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	output, err := rewrite(string(input))
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Print(output)
}
