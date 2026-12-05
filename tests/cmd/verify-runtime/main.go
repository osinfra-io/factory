// Command verify-runtime verifies owned gateway runtime behavior and restores
// temporary fixture changes.
package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/osinfra-io/factory/tests/internal/local"
)

const (
	authentikNamespace   = "authentik"
	authentikDeployment  = "authentik-server"
	authentikService     = "authentik-server"
	protectedURL         = "https://dev.localhost/factory-health/auth"
	adminNamespace       = "agentgateway"
	adminService         = "agentgateway-proxy-admin"
	adminURL             = "http://" + adminService + "." + adminNamespace + ".svc.cluster.local:15000/ui/"
	adminClientNamespace = "factory-health"
	adminClientImage     = "curlimages/curl:8.16.0"
	pollInterval         = 2 * time.Second
	recoveryTimeout      = 180 * time.Second
	outageTimeout        = 90 * time.Second
)

var (
	metricLabelRE = regexp.MustCompile(`([a-zA-Z_][a-zA-Z0-9_]*)="((?:\\.|[^"\\])*)"`)
	probeResultRE = regexp.MustCompile(`curl_exit=(\d+) http_status=(\d{3})`)
)

// interrupt is cancelled with a cause when a termination signal arrives.
// Restoration paths deliberately use context.Background instead.
var interrupt = context.Background()

// Seams replaced by unit tests; production values talk to the cluster.
var (
	kubectl                  = local.KubectlContext
	protectedStatus          = loopbackStatus
	waitForEndpointPresence  = waitForEndpoints
	waitForProtectedRecovery = waitForRecovery
)

type metricSample struct {
	name   string
	labels map[string]string
	value  float64
}

type pod struct {
	name string
	node string
}

type flow struct {
	sourceWorkload       string
	destinationWorkload  string
	destinationNamespace string
	serviceName          string
	denied               bool
}

func sleep(ctx context.Context, d time.Duration) error {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return context.Cause(ctx)
	case <-timer.C:
		return nil
	}
}

func kube(ctx context.Context, timeout time.Duration, args ...string) (string, error) {
	out, err := kubectl(ctx, timeout, args...)
	if err != nil && ctx.Err() != nil {
		return "", context.Cause(ctx)
	}
	return out, err
}

func parsePositiveReplicas(value string) (int, error) {
	replicas, err := strconv.Atoi(strings.TrimSpace(value))
	if err != nil {
		return 0, errors.New("authentik server replica count is not an integer")
	}
	if replicas < 1 {
		return 0, errors.New("authentik server is already scaled to zero; refusing the fail-closed disruption test")
	}
	return replicas, nil
}

// loopbackStatus returns the protected URL's status code, or "000" with an
// error when the connection itself was refused or failed.
func loopbackStatus(ctx context.Context) (string, error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, protectedURL, nil)
	if err != nil {
		return "000", err
	}
	result, err := local.LoopbackClient(443, local.IsLocalHost).Do(request)
	if err != nil {
		return "000", err
	}
	_ = result.Body.Close()
	return strconv.Itoa(result.StatusCode), nil
}

func waitForEndpoints(ctx context.Context, present bool, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		addresses, err := kube(ctx, 30*time.Second, "get", "endpoints", authentikService,
			"--namespace="+authentikNamespace, "--output=jsonpath={.subsets[*].addresses[*].ip}")
		if err != nil {
			return err
		}
		if (addresses != "") == present {
			return nil
		}
		if err := sleep(ctx, min(pollInterval, max(0, time.Until(deadline)))); err != nil {
			return err
		}
	}
	expected := "absent"
	if present {
		expected = "ready"
	}
	return fmt.Errorf("timed out waiting for authentik server endpoints to become %s", expected)
}

func waitForRecovery(ctx context.Context, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	lastStatus := "no response"
	for time.Now().Before(deadline) {
		status, _ := protectedStatus(ctx)
		lastStatus = status
		if status == "302" {
			return nil
		}
		if err := sleep(ctx, min(pollInterval, max(0, time.Until(deadline)))); err != nil {
			return err
		}
	}
	return fmt.Errorf("authentik was restored, but protected traffic did not recover to HTTP 302 within %ds (last observed HTTP %s)",
		int(timeout/time.Second), lastStatus)
}

func scaleAuthentik(ctx context.Context, replicas int) error {
	if _, err := kube(ctx, 30*time.Second, "scale", "deployment/"+authentikDeployment,
		"--namespace="+authentikNamespace, "--replicas="+strconv.Itoa(replicas)); err != nil {
		return err
	}
	_, err := kube(ctx, 190*time.Second, "rollout", "status", "deployment/"+authentikDeployment,
		"--namespace="+authentikNamespace, "--timeout=180s")
	return err
}

func verifyFailClosed() error {
	raw, err := kube(interrupt, 30*time.Second, "get", "deployment", authentikDeployment,
		"--namespace="+authentikNamespace, "--output=jsonpath={.spec.replicas}")
	if err != nil {
		return err
	}
	replicas, err := parsePositiveReplicas(raw)
	if err != nil {
		return err
	}

	var outageStatus string
	checkErr := func() error {
		if err := scaleAuthentik(interrupt, 0); err != nil {
			return err
		}
		if err := waitForEndpointPresence(interrupt, false, outageTimeout); err != nil {
			return err
		}
		status, connErr := protectedStatus(interrupt)
		outageStatus = status
		if status != "403" && (status != "000" || connErr == nil) {
			return fmt.Errorf("fail-closed check expected HTTP 403 or a denied connection during authentik outage; observed HTTP %s", status)
		}
		return nil
	}()

	// Restoration never observes the interrupt context so a signal cannot
	// leave authentik scaled down.
	restoreErr := func() error {
		if err := scaleAuthentik(context.Background(), replicas); err != nil {
			return err
		}
		if err := waitForEndpointPresence(context.Background(), true, recoveryTimeout); err != nil {
			return err
		}
		return waitForProtectedRecovery(context.Background(), recoveryTimeout)
	}()

	if restoreErr != nil {
		if checkErr != nil {
			return fmt.Errorf("fail-closed check failed (%v); authentik restoration/recovery also failed (%v). Do not report automated success", checkErr, restoreErr)
		}
		return fmt.Errorf("fail-closed check completed, but authentik restoration/recovery failed (%v). Do not report automated success", restoreErr)
	}
	if checkErr != nil {
		return checkErr
	}

	fmt.Printf("PASS fail-closed: protected request denied with HTTP %s while authentik was stopped.\n", outageStatus)
	fmt.Println("PASS recovery: authentik restored and protected traffic returned HTTP 302.")
	return nil
}

type podList struct {
	Items []podJSON `json:"items"`
}

type podJSON struct {
	Metadata struct {
		Name string `json:"name"`
	} `json:"metadata"`
	Spec struct {
		NodeName       string  `json:"nodeName"`
		Containers     []named `json:"containers"`
		InitContainers []named `json:"initContainers"`
	} `json:"spec"`
}

type named struct {
	Name string `json:"name"`
}

func getPods(namespace, selector string) ([]pod, error) {
	raw, err := kube(interrupt, 30*time.Second, "get", "pods", "--namespace="+namespace,
		"--selector="+selector, "--output=json")
	if err != nil {
		return nil, err
	}
	var list podList
	if err := json.Unmarshal([]byte(raw), &list); err != nil {
		return nil, fmt.Errorf("could not read pod placement in namespace %s", namespace)
	}
	var pods []pod
	for _, item := range list.Items {
		if item.Metadata.Name != "" {
			pods = append(pods, pod{name: item.Metadata.Name, node: item.Spec.NodeName})
		}
	}
	return pods, nil
}

func requirePods(namespace, selector, description string) ([]pod, error) {
	pods, err := getPods(namespace, selector)
	if err != nil {
		return nil, err
	}
	if len(pods) == 0 {
		return nil, fmt.Errorf("could not identify ready node placement for %s", description)
	}
	for _, p := range pods {
		if p.node == "" {
			return nil, fmt.Errorf("could not identify ready node placement for %s", description)
		}
	}
	return pods, nil
}

// parseMetrics reads Prometheus text exposition samples of the form
// name{labels} value, skipping comments and unlabeled samples.
func parseMetrics(text string) []metricSample {
	var samples []metricSample
	for _, line := range strings.Split(text, "\n") {
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		metric, value, found := strings.Cut(line, " ")
		if !found || !strings.Contains(metric, "{") || !strings.HasSuffix(metric, "}") {
			continue
		}
		name, labelsText, _ := strings.Cut(metric, "{")
		sampleValue, err := strconv.ParseFloat(strings.TrimSpace(value), 64)
		if err != nil {
			continue
		}
		labels := map[string]string{}
		for _, match := range metricLabelRE.FindAllStringSubmatch(labelsText[:len(labelsText)-1], -1) {
			labels[match[1]] = match[2]
		}
		samples = append(samples, metricSample{name: name, labels: labels, value: sampleValue})
	}
	return samples
}

func hasMTLSEvidence(samples []metricSample, f flow) bool {
	positive := map[string]bool{
		"istio_tcp_connections_opened_total": true,
		"istio_tcp_connections_closed_total": true,
		"istio_tcp_sent_bytes_total":         true,
		"istio_tcp_received_bytes_total":     true,
	}
	for _, sample := range samples {
		labels := sample.labels
		if sample.value <= 0 ||
			labels["source_workload"] != f.sourceWorkload ||
			labels["destination_workload"] != f.destinationWorkload ||
			labels["destination_service_namespace"] != f.destinationNamespace ||
			labels["connection_security_policy"] != "mutual_tls" {
			continue
		}
		if f.serviceName != "" && labels["destination_service_name"] != f.serviceName {
			continue
		}
		if f.denied {
			closed := sample.name == "istio_tcp_connections_closed_total" || sample.name == "istio_tcp_connections_failed_total"
			if closed && labels["response_flags"] == "DENY" {
				return true
			}
		} else if positive[sample.name] {
			return true
		}
	}
	return false
}

func getZtunnelMetricsByNode() (map[string][]metricSample, error) {
	pods, err := requirePods("istio-system", "app=ztunnel", "ztunnel")
	if err != nil {
		return nil, err
	}
	metrics := map[string][]metricSample{}
	for _, p := range pods {
		path := "/api/v1/namespaces/istio-system/pods/" + p.name + ":15020/proxy/metrics"
		raw, err := kube(interrupt, 30*time.Second, "get", "--raw", path)
		if err != nil {
			return nil, err
		}
		metrics[p.node] = parseMetrics(raw)
	}
	return metrics, nil
}

func requireFlowOnRelevantNodes(metricsByNode map[string][]metricSample, sourcePods, destinationPods []pod, description string, f flow) error {
	seen := map[string]bool{}
	var nodes []string
	for _, p := range append(append([]pod{}, sourcePods...), destinationPods...) {
		if !seen[p.node] {
			seen[p.node] = true
			nodes = append(nodes, p.node)
		}
	}
	sort.Strings(nodes)
	for _, node := range nodes {
		samples, ok := metricsByNode[node]
		if !ok {
			return fmt.Errorf("no ztunnel metrics were collected from relevant node %s for %s", node, description)
		}
		if !hasMTLSEvidence(samples, f) {
			return fmt.Errorf("no required mutual-TLS metric evidence on node %s for %s", node, description)
		}
	}
	fmt.Printf("PASS ztunnel mTLS: %s observed on every relevant node (%s).\n", description, strings.Join(nodes, ", "))
	return nil
}

func verifyAdminDenial(metricsByNode map[string][]metricSample, clientPod pod) error {
	output, err := kube(interrupt, 30*time.Second, "logs", clientPod.name, "--namespace="+adminClientNamespace)
	if err != nil {
		return err
	}
	match := probeResultRE.FindStringSubmatch(output)
	if match == nil {
		return errors.New("the in-mesh admin probe did not produce a valid HTTP result")
	}
	curlExit, status := match[1], match[2]
	if status == "000" && curlExit == "0" {
		return errors.New("the in-mesh admin probe reported a connection failure without a curl error")
	}
	if status[0] == '2' || status[0] == '3' {
		return fmt.Errorf("unauthorized in-mesh request to admin port 15000 returned HTTP %s", status)
	}

	proxyPods, err := requirePods(adminNamespace, "gateway.networking.k8s.io/gateway-name=agentgateway-proxy", "agentgateway proxy")
	if err != nil {
		return err
	}
	if err := requireFlowOnRelevantNodes(metricsByNode, []pod{clientPod}, proxyPods,
		"unauthorized in-mesh request to admin port 15000 was denied", flow{
			sourceWorkload:       clientPod.name,
			destinationWorkload:  "agentgateway-proxy",
			destinationNamespace: adminNamespace,
			serviceName:          adminService,
			denied:               true,
		}); err != nil {
		return err
	}
	fmt.Printf("PASS admin denial: unauthorized ambient request denied (HTTP %s, curl exit %s).\n", status, curlExit)
	return nil
}

func runAdminProbe() (pod, error) {
	mode, err := kube(interrupt, 30*time.Second, "get", "namespace", adminClientNamespace,
		`--output=jsonpath={.metadata.labels.istio\.io/dataplane-mode}`)
	if err != nil {
		return pod{}, err
	}
	if mode != "ambient" {
		return pod{}, errors.New("the diagnostic namespace is not enrolled in ambient mode; refusing a sidecar fallback")
	}

	probe := pod{name: "unauthorized-admin-check-" + strings.ToLower(rand.Text()[:8])}
	script := `if status="$(curl --noproxy "*" --connect-timeout 5 --max-time 10 --silent ` +
		`--output /dev/null --write-out "%{http_code}" "` + adminURL + `" 2>/dev/null)"; then ` +
		`curl_exit=0; else curl_exit=$?; fi; ` +
		`printf "curl_exit=%s http_status=%s\n" "$curl_exit" "${status:-000}"`

	err = func() error {
		if _, err := kube(interrupt, 60*time.Second, "run", probe.name, "--namespace="+adminClientNamespace,
			"--image="+adminClientImage, "--restart=Never", "--quiet", "--command", "--",
			"/bin/sh", "-c", script); err != nil {
			return err
		}
		if _, err := kube(interrupt, 130*time.Second, "wait", "--namespace="+adminClientNamespace, "pod/"+probe.name,
			`--for=jsonpath={.metadata.annotations.ambient\.istio\.io/redirection}=enabled`, "--timeout=120s"); err != nil {
			return err
		}
		raw, err := kube(interrupt, 30*time.Second, "get", "pod", probe.name, "--namespace="+adminClientNamespace, "--output=json")
		if err != nil {
			return err
		}
		var spec podJSON
		if err := json.Unmarshal([]byte(raw), &spec); err != nil {
			return errors.New("could not inspect the temporary ambient admin probe")
		}
		for _, container := range append(spec.Spec.Containers, spec.Spec.InitContainers...) {
			if container.Name == "istio-proxy" {
				return errors.New("the admin probe unexpectedly received an Istio sidecar")
			}
		}
		probe.node = spec.Spec.NodeName
		if probe.node == "" {
			return errors.New("the ambient admin probe has no assigned Kubernetes node")
		}
		_, err = kube(interrupt, 130*time.Second, "wait", "--namespace="+adminClientNamespace, "pod/"+probe.name,
			"--for=jsonpath={.status.phase}=Succeeded", "--timeout=120s")
		return err
	}()
	if err != nil {
		if cleanupErr := deleteAdminProbe(probe); cleanupErr != nil {
			return pod{}, fmt.Errorf("admin probe failed (%v); temporary pod cleanup also failed (%v)", err, cleanupErr)
		}
		return pod{}, err
	}
	return probe, nil
}

func deleteAdminProbe(clientPod pod) error {
	_, err := kube(context.Background(), 70*time.Second, "delete", "pod", clientPod.name,
		"--namespace="+adminClientNamespace, "--ignore-not-found=true", "--wait=true", "--timeout=60s")
	return err
}

func verifyRuntime() error {
	if err := local.RequireOwner(); err != nil {
		return err
	}
	if err := verifyFailClosed(); err != nil {
		return err
	}
	clientPod, err := runAdminProbe()
	if err != nil {
		return err
	}
	metricsByNode, err := getZtunnelMetricsByNode()
	if err == nil {
		err = verifyAdminDenial(metricsByNode, clientPod)
	}
	if cleanupErr := deleteAdminProbe(clientPod); err == nil {
		err = cleanupErr
	}
	if err != nil {
		return err
	}

	ingressPods, err := requirePods("istio-ingress", "gateway.networking.k8s.io/gateway-name=gateway", "Istio ingress gateway")
	if err != nil {
		return err
	}
	agentgatewayPods, err := requirePods(adminNamespace, "gateway.networking.k8s.io/gateway-name=agentgateway-proxy", "agentgateway proxy")
	if err != nil {
		return err
	}
	diagnosticPods, err := requirePods("factory-health", "app=factory-health", "diagnostic workload")
	if err != nil {
		return err
	}

	if err := requireFlowOnRelevantNodes(metricsByNode, ingressPods, agentgatewayPods, "Istio ingress to agentgateway", flow{
		sourceWorkload:       "gateway-istio",
		destinationWorkload:  "agentgateway-proxy",
		destinationNamespace: adminNamespace,
	}); err != nil {
		return err
	}
	return requireFlowOnRelevantNodes(metricsByNode, agentgatewayPods, diagnosticPods, "agentgateway to diagnostic workload", flow{
		sourceWorkload:       "agentgateway-proxy",
		destinationWorkload:  "factory-health",
		destinationNamespace: "factory-health",
	})
}

func main() {
	ctx, cancel := context.WithCancelCause(context.Background())
	interrupt = ctx
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	go func() {
		received := <-signals
		// A second signal falls through to the default handler and kills the process.
		signal.Stop(signals)
		number := 0
		if s, ok := received.(syscall.Signal); ok {
			number = int(s)
		}
		cancel(fmt.Errorf("received signal %d; restoring owned fixture state", number))
	}()

	if err := verifyRuntime(); err != nil {
		fmt.Fprintf(os.Stderr, "Runtime gateway verification failed: %s\n", err)
		os.Exit(1)
	}
	fmt.Println("All runtime security checks passed; temporary resources and authentik state were restored.")
}
