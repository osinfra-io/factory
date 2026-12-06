// Command verify-ui-tls checks non-mesh UI listeners, plaintext isolation, and certificate reload.
package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/osinfra-io/factory/tests/internal/local"
)

type backend struct {
	namespace, deployment string
	port                  int
	plaintextPort         int
}

type podList struct {
	Items []struct {
		Metadata struct {
			Name, UID         string
			DeletionTimestamp *string
		}
		Status struct {
			PodIP             string
			ContainerStatuses []struct {
				Name         string
				RestartCount int
			}
		}
	}
}

func unchangedPods(before, after, deployment string) error {
	states := func(value string) (map[string]int, error) {
		var pods podList
		if err := json.Unmarshal([]byte(value), &pods); err != nil {
			return nil, err
		}
		result := map[string]int{}
		for _, pod := range pods.Items {
			if pod.Metadata.DeletionTimestamp == nil && strings.HasPrefix(pod.Metadata.Name, deployment+"-") {
				for _, container := range pod.Status.ContainerStatuses {
					result[pod.Metadata.UID+"/"+container.Name] = container.RestartCount
				}
			}
		}
		return result, nil
	}
	previous, err := states(before)
	if err != nil {
		return err
	}
	current, err := states(after)
	if err != nil {
		return err
	}
	if len(previous) == 0 || len(previous) != len(current) {
		return errors.New("certificate reload changed the backend Pod or its containers")
	}
	for key, restarts := range previous {
		if currentRestarts, ok := current[key]; !ok || currentRestarts != restarts {
			return errors.New("certificate reload restarted the backend Pod or a container")
		}
	}
	return nil
}

func deploymentPodIP(namespace, deployment string) (string, error) {
	value, err := local.Kubectl("get", "deployment", deployment, "--namespace="+namespace, "--output=json")
	if err != nil {
		return "", err
	}
	var object struct {
		Spec struct {
			Selector struct{ MatchLabels map[string]string }
		}
	}
	if err := json.Unmarshal([]byte(value), &object); err != nil {
		return "", err
	}
	var selector []string
	for key, value := range object.Spec.Selector.MatchLabels {
		selector = append(selector, key+"="+value)
	}
	if len(selector) == 0 {
		return "", errors.New("backend Deployment has no Pod selector")
	}
	sort.Strings(selector)
	value, err = local.Kubectl("get", "pods", "--namespace="+namespace,
		"--selector="+strings.Join(selector, ","), "--output=json")
	if err != nil {
		return "", err
	}
	var pods podList
	if err := json.Unmarshal([]byte(value), &pods); err != nil {
		return "", err
	}
	if len(pods.Items) != 1 || net.ParseIP(pods.Items[0].Status.PodIP) == nil {
		return "", fmt.Errorf("%s requires exactly one backend Pod with an IP", deployment)
	}
	return pods.Items[0].Status.PodIP, nil
}

func certificatePool(target backend) (*x509.CertPool, error) {
	value, err := local.Kubectl("get", "secret", target.deployment+"-https",
		"--namespace="+target.namespace, "--output=jsonpath={.data.tls\\.crt}")
	if err != nil {
		return nil, err
	}
	certificate, err := base64.StdEncoding.DecodeString(value)
	if err != nil {
		return nil, err
	}
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(certificate) {
		return nil, errors.New("backend CA Secret contains no certificate")
	}
	return pool, nil
}

func handshake(target backend, pool *x509.CertPool, serverName string) (string, error) {
	connection, err := tls.DialWithDialer(&net.Dialer{Timeout: 3 * time.Second},
		"tcp", "127.0.0.1:"+strconv.Itoa(target.port), &tls.Config{
			MinVersion: tls.VersionTLS12,
			RootCAs:    pool,
			ServerName: serverName,
		})
	if err != nil {
		return "", err
	}
	defer func() { _ = connection.Close() }()
	return connection.ConnectionState().PeerCertificates[0].SerialNumber.String(), nil
}

func verifyListener(target backend, renew bool) (err error) {
	pool, err := certificatePool(target)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithCancel(context.Background())
	command := exec.CommandContext(ctx, "kubectl", "--context="+local.Context,
		"port-forward", "--address=127.0.0.1", "--namespace="+target.namespace,
		"deployment/"+target.deployment, strconv.Itoa(target.port)+":8443")
	command.Stdout, command.Stderr = io.Discard, io.Discard
	if err := command.Start(); err != nil {
		cancel()
		return err
	}
	defer func() {
		cancel()
		_ = command.Wait()
	}()
	serverName := target.deployment + "." + target.namespace + ".svc.cluster.local"
	var serial string
	for deadline := time.Now().Add(30 * time.Second); time.Now().Before(deadline); {
		serial, err = handshake(target, pool, serverName)
		if err == nil {
			break
		}
		time.Sleep(time.Second)
	}
	if err != nil {
		return fmt.Errorf("%s verified HTTPS listener is unavailable: %w", target.deployment, err)
	}
	if _, err := handshake(target, pool, "untrusted.example.invalid"); err == nil {
		return errors.New("backend certificate unexpectedly validates for an unrelated hostname")
	} else {
		var wrongHost x509.HostnameError
		if !errors.As(err, &wrongHost) {
			return fmt.Errorf("wrong-hostname probe failed without demonstrating SAN validation: %w", err)
		}
	}
	if !renew {
		return nil
	}
	before, err := local.Kubectl("get", "pods", "--namespace="+target.namespace,
		"--field-selector=status.phase=Running", "--output=json")
	if err != nil {
		return err
	}
	// Only disposable leaf material is removed. cert-manager reissues it under the unchanged CA.
	if _, err := local.Kubectl("delete", "secret", target.deployment+"-https-leaf",
		"--namespace="+target.namespace); err != nil {
		return err
	}
	for deadline := time.Now().Add(180 * time.Second); time.Now().Before(deadline); {
		current, handshakeErr := handshake(target, pool, serverName)
		if handshakeErr == nil && current != serial {
			after, err := local.Kubectl("get", "pods", "--namespace="+target.namespace,
				"--field-selector=status.phase=Running", "--output=json")
			if err != nil {
				return err
			}
			if err := unchangedPods(before, after, target.deployment); err != nil {
				return err
			}
			fmt.Printf("%s renewed leaf certificate reached the running HTTPS listener.\n", target.deployment)
			return nil
		}
		time.Sleep(2 * time.Second)
	}
	return fmt.Errorf("%s did not reload its reissued certificate", target.deployment)
}

func plaintextDenied(target backend) error {
	source := "kagent-oauth2-proxy"
	if target.deployment == source {
		source = "kagent-ui"
	}
	if _, err := local.Kubectl("exec", "--namespace=kagent", "deployment/"+source,
		"--container=https", "--", "sh", "-c", "command -v wget"); err != nil {
		return err
	}
	podIP, err := deploymentPodIP(target.namespace, target.deployment)
	if err != nil {
		return err
	}
	if net.ParseIP(podIP) == nil {
		return fmt.Errorf("%s does not have exactly one ready Pod IP", target.deployment)
	}
	result, err := local.Kubectl("exec", "--namespace=kagent", "deployment/"+source,
		"--container=https", "--", "sh", "-c",
		`output="$(wget -T 3 -O /dev/null "$1" 2>&1)"; status=$?; printf '%s\n%s\n' "$status" "$output"`, "--",
		"http://"+net.JoinHostPort(podIP, strconv.Itoa(target.plaintextPort))+"/")
	if err != nil {
		return err
	}
	return blockedPlaintextOutput(result, target.deployment)
}

func blockedPlaintextOutput(result, deployment string) error {
	status, output, _ := strings.Cut(result, "\n")
	if status == "0" || strings.Contains(output, "server returned error:") {
		return fmt.Errorf("%s plaintext listener bypasses the HTTPS boundary", deployment)
	}
	blocked := strings.Contains(output, "download timed out") ||
		strings.Contains(output, "can't connect") || strings.Contains(output, "Connection refused")
	if status != "1" || !blocked {
		return fmt.Errorf("%s plaintext probe failed without demonstrating network denial", deployment)
	}
	return nil
}

func run() error {
	if err := local.RequireOwner(); err != nil {
		return err
	}
	for _, target := range []backend{
		{"flux-system", "flux-web", 19444, 9080},
		{"kagent", "kagent-oauth2-proxy", 19445, 4180},
		{"kagent", "kagent-ui", 19446, 8080},
		{"kagent", "kagent-controller", 19447, 8083},
	} {
		if err := verifyListener(target, target.deployment == "flux-web" || target.deployment == "kagent-oauth2-proxy"); err != nil {
			return err
		}
		if err := plaintextDenied(target); err != nil {
			return err
		}
		fmt.Printf("%s verifies backend TLS and denies direct plaintext access.\n", target.deployment)
	}
	return nil
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "UI TLS verification failed:", err)
		os.Exit(1)
	}
}
