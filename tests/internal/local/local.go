// Package local holds the helpers shared by Factory's local test verifiers.
// Every helper targets the owned docker-desktop fixture and never emits
// credentials, identities, or response bodies in error messages.
package local

import (
	"context"
	"crypto/tls"
	_ "embed"
	"errors"
	"fmt"
	"net"
	"net/http"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

const (
	Context    = "docker-desktop"
	OwnerValue = "osinfra-local-gateway-stack"

	ownerNamespace = "kube-system"
	ownerConfigMap = "local-gateway-stack-owner"
)

//go:embed hostnames.txt
var hostnamesFile string

// Hostnames returns the local gateway hosts from hostnames.txt.
func Hostnames() []string {
	return strings.Fields(hostnamesFile)
}

// IsLocalHost reports whether host is one of the local gateway hostnames.
func IsLocalHost(host string) bool {
	for _, name := range Hostnames() {
		if name == host {
			return true
		}
	}
	return false
}

// Kubectl runs kubectl against the docker-desktop context and returns trimmed
// stdout. Errors omit command output so secrets never reach logs.
func Kubectl(args ...string) (string, error) {
	return KubectlTimeout(30*time.Second, args...)
}

// KubectlTimeout is Kubectl with an explicit deadline.
func KubectlTimeout(timeout time.Duration, args ...string) (string, error) {
	return KubectlContext(context.Background(), timeout, args...)
}

// KubectlContext is KubectlTimeout bounded by ctx as well, so callers can
// abandon disruptive commands on interruption.
func KubectlContext(ctx context.Context, timeout time.Duration, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	out, err := exec.CommandContext(ctx, "kubectl", append([]string{"--context=" + Context}, args...)...).Output()
	if err != nil {
		return "", fmt.Errorf("kubectl %s failed", strings.Join(firstN(args, 3), " "))
	}
	return strings.TrimSpace(string(out)), nil
}

func firstN(values []string, n int) []string {
	if len(values) < n {
		return values
	}
	return values[:n]
}

// RequireOwner fails unless the current context is docker-desktop and the
// cluster carries Factory's local fixture ownership marker.
func RequireOwner() error {
	out, err := exec.Command("kubectl", "config", "current-context").Output()
	if err != nil {
		return errors.New("cannot read the current Kubernetes context")
	}
	if current := strings.TrimSpace(string(out)); current != Context {
		return fmt.Errorf("current Kubernetes context is %q, not %q", current, Context)
	}
	owner, err := Kubectl("get", "configmap", ownerConfigMap, "--namespace="+ownerNamespace, "--output=jsonpath={.data.owner}")
	if err != nil || owner != OwnerValue {
		return errors.New("the local gateway fixture ownership marker does not match")
	}
	return nil
}

// LoopbackClient returns an HTTP client that connects every request to
// 127.0.0.1:port while preserving the request host for SNI and routing. It
// never follows redirects and ignores proxy settings. The fixture certificate
// is self-signed, so verification is disabled.
func LoopbackClient(port int, allowHost func(string) bool) *http.Client {
	dialer := &net.Dialer{Timeout: 15 * time.Second}
	return &http.Client{
		Timeout: 15 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
		Transport: &http.Transport{
			Proxy:           nil,
			TLSClientConfig: &tls.Config{InsecureSkipVerify: true}, //nolint:gosec // local fixture certificate
			DialContext: func(ctx context.Context, network, address string) (net.Conn, error) {
				host, _, err := net.SplitHostPort(address)
				if err != nil {
					return nil, err
				}
				if allowHost != nil && !allowHost(host) {
					return nil, errors.New("verification is restricted to local gateway hosts")
				}
				return dialer.DialContext(ctx, network, net.JoinHostPort("127.0.0.1", strconv.Itoa(port)))
			},
		},
	}
}
