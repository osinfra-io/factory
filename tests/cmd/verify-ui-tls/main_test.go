package main

import (
	"strings"
	"testing"
)

func TestCertificateReloadRejectsContainerRestart(t *testing.T) {
	before := `{"items":[{"metadata":{"name":"flux-web-abc","uid":"original"},"status":{"containerStatuses":[{"name":"https","restartCount":0}]}}]}`
	if err := unchangedPods(before, before, "flux-web"); err != nil {
		t.Fatal(err)
	}
	for _, after := range []string{
		strings.Replace(before, `"original"`, `"replaced"`, 1),
		strings.Replace(before, `"restartCount":0`, `"restartCount":1`, 1),
		`{"items":[]}`,
	} {
		if err := unchangedPods(before, after, "flux-web"); err == nil {
			t.Fatal("certificate reload must not require a Pod or container restart")
		}
	}
}

func TestPlaintextDenialRequiresBlockedConnection(t *testing.T) {
	if err := blockedPlaintextOutput("1\nwget: download timed out", "example"); err != nil {
		t.Fatal(err)
	}
	for _, invalid := range []string{
		"0\nsaved",
		"1\nwget: server returned error: HTTP/1.1 401 Unauthorized",
		"1\nwget: unrecognized option",
	} {
		if err := blockedPlaintextOutput(invalid, "example"); err == nil {
			t.Fatal("a reachable HTTP server or broken probe must not pass as encrypted-only ingress")
		}
	}
}
