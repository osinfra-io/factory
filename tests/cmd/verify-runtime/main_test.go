package main

import (
	"context"
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"
)

const mtlsMetric = `istio_tcp_sent_bytes_total{source_workload="gateway-istio",` +
	`destination_workload="agentgateway-proxy",` +
	`destination_service_namespace="agentgateway",` +
	`connection_security_policy="mutual_tls"} 32`

var ingressFlow = flow{
	sourceWorkload:       "gateway-istio",
	destinationWorkload:  "agentgateway-proxy",
	destinationNamespace: "agentgateway",
}

func TestMTLSMetricRequiresPositiveCounterAndIdentity(t *testing.T) {
	if !hasMTLSEvidence(parseMetrics(mtlsMetric), ingressFlow) {
		t.Fatal("expected mutual TLS evidence")
	}
}

func TestMTLSMetricRejectsPlaintextAndZeroCounters(t *testing.T) {
	for _, metric := range []string{
		strings.Replace(mtlsMetric, `"mutual_tls"`, `"none"`, 1),
		strings.TrimSuffix(mtlsMetric, "32") + "0",
	} {
		if hasMTLSEvidence(parseMetrics(metric), ingressFlow) {
			t.Errorf("unexpected evidence from %s", metric)
		}
	}
}

func TestMetricParserHandlesEscapedQuotesAndBackslashes(t *testing.T) {
	samples := parseMetrics(`metric_name{label="quote:\"slash:\\end"} 1`)
	if len(samples) != 1 {
		t.Fatalf("got %d samples", len(samples))
	}
	want := map[string]string{"label": `quote:\"slash:\\end`}
	if !reflect.DeepEqual(samples[0].labels, want) {
		t.Fatalf("got %v, want %v", samples[0].labels, want)
	}
}

func TestMetricParserSkipsCommentsAndUnlabeledSamples(t *testing.T) {
	samples := parseMetrics("# HELP x y\nplain_total 3\n\nlabeled{a=\"b\"} 2.5\nbad{a=\"b\"} nope\n")
	if len(samples) != 1 || samples[0].name != "labeled" || samples[0].value != 2.5 {
		t.Fatalf("unexpected samples: %+v", samples)
	}
}

func TestAdminPolicyRequiresDenyFlag(t *testing.T) {
	metric := `istio_tcp_connections_closed_total{source_workload="unauthorized-admin-check",` +
		`destination_workload="agentgateway-proxy",` +
		`destination_service_namespace="agentgateway",` +
		`destination_service_name="agentgateway-proxy-admin",` +
		`connection_security_policy="mutual_tls",response_flags="DENY"} 1`
	denied := flow{
		sourceWorkload:       "unauthorized-admin-check",
		destinationWorkload:  "agentgateway-proxy",
		destinationNamespace: "agentgateway",
		serviceName:          "agentgateway-proxy-admin",
		denied:               true,
	}
	if !hasMTLSEvidence(parseMetrics(metric), denied) {
		t.Fatal("expected denied evidence")
	}
	if hasMTLSEvidence(parseMetrics(strings.Replace(metric, `"DENY"`, `"-"`, 1)), denied) {
		t.Fatal("expected no evidence without DENY flag")
	}
}

func stubClusterSeams(t *testing.T, scaleErr map[string]error, status string, statusErr error) *[]string {
	t.Helper()
	origKubectl, origStatus := kubectl, protectedStatus
	origEndpoints, origRecovery := waitForEndpointPresence, waitForProtectedRecovery
	t.Cleanup(func() {
		kubectl, protectedStatus = origKubectl, origStatus
		waitForEndpointPresence, waitForProtectedRecovery = origEndpoints, origRecovery
	})

	scales := &[]string{}
	kubectl = func(_ context.Context, _ time.Duration, args ...string) (string, error) {
		switch {
		case len(args) >= 2 && args[0] == "get" && args[1] == "deployment":
			return "1", nil
		case args[0] == "scale":
			last := args[len(args)-1]
			*scales = append(*scales, last)
			return "", scaleErr[last]
		}
		return "", nil
	}
	protectedStatus = func(context.Context) (string, error) { return status, statusErr }
	waitForEndpointPresence = func(context.Context, bool, time.Duration) error { return nil }
	waitForProtectedRecovery = func(context.Context, time.Duration) error { return nil }
	return scales
}

func TestFailClosedRestoresReplicasAfterAnUnexpectedResponse(t *testing.T) {
	scales := stubClusterSeams(t, nil, "302", nil)
	err := verifyFailClosed()
	if err == nil || !strings.Contains(err.Error(), "observed HTTP 302") {
		t.Fatalf("unexpected error: %v", err)
	}
	if want := []string{"--replicas=0", "--replicas=1"}; !reflect.DeepEqual(*scales, want) {
		t.Fatalf("got scales %v, want %v", *scales, want)
	}
}

func TestFailClosedAcceptsDeniedConnection(t *testing.T) {
	stubClusterSeams(t, nil, "000", errors.New("connection refused"))
	if err := verifyFailClosed(); err != nil {
		t.Fatal(err)
	}
}

func TestFailClosedReportsRestoreFailureSeparately(t *testing.T) {
	scales := stubClusterSeams(t, map[string]error{"--replicas=1": errors.New("simulated restore failure")}, "403", nil)
	err := verifyFailClosed()
	if err == nil || !strings.Contains(err.Error(), "restoration/recovery failed") {
		t.Fatalf("unexpected error: %v", err)
	}
	if want := []string{"--replicas=0", "--replicas=1"}; !reflect.DeepEqual(*scales, want) {
		t.Fatalf("got scales %v, want %v", *scales, want)
	}
}

func TestRequireFlowOnRelevantNodesChecksEveryNode(t *testing.T) {
	metrics := map[string][]metricSample{"node-a": parseMetrics(mtlsMetric)}
	source := []pod{{name: "gateway", node: "node-a"}}
	if err := requireFlowOnRelevantNodes(metrics, source, []pod{{name: "proxy", node: "node-a"}}, "test", ingressFlow); err != nil {
		t.Fatal(err)
	}
	err := requireFlowOnRelevantNodes(metrics, source, []pod{{name: "proxy", node: "node-b"}}, "test", ingressFlow)
	if err == nil || !strings.Contains(err.Error(), "node node-b") {
		t.Fatalf("unexpected error: %v", err)
	}
}
