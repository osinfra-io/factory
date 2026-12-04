package main

import (
	"strings"
	"testing"
)

const (
	apiserverFixture = "kind: Pod\nspec:\n  containers:\n  - command:\n    - kube-apiserver\n    - --runtime-config=\n"
	kubeletFixture   = "apiVersion: kubelet.config.k8s.io/v1beta1\nkind: KubeletConfiguration\n"
)

func TestEnablesRequiredGatesWithoutChangingOtherConfiguration(t *testing.T) {
	apiserver, kubelet, err := prepare(apiserverFixture, kubeletFixture)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(apiserver, runtimeFlag) || !strings.Contains(apiserver, apiFlag) {
		t.Fatalf("apiserver missing flags:\n%s", apiserver)
	}
	if kubelet != kubeletFixture+kubeletGates {
		t.Fatalf("unexpected kubelet:\n%s", kubelet)
	}
	again, againKubelet, err := prepare(apiserver, kubelet)
	if err != nil || again != apiserver || againKubelet != kubelet {
		t.Fatalf("prepare is not idempotent: %v", err)
	}
}

func TestRejectsExistingAPIServerSettings(t *testing.T) {
	for _, apiserver := range []string{
		strings.Replace(apiserverFixture, "--runtime-config=", "--runtime-config=api/all=true", 1),
		apiserverFixture + "    - --feature-gates=SomeOtherGate=true\n",
		apiserverFixture + "    - \"--feature-gates=PodCertificateRequest=false\"\n",
		apiserverFixture + "    - '--feature-gates=PodCertificateRequest=false'\n",
		apiserverFixture + "    - \"--feature\\u002dgates=PodCertificateRequest=false\"\n",
		apiserverFixture + "    - \"--runtime-config=api/all=true\"\n",
		apiserverFixture + "    - --runtime-config=\n",
	} {
		if _, _, err := prepare(apiserver, kubeletFixture); err == nil {
			t.Errorf("expected error for apiserver:\n%s", apiserver)
		}
	}
}

func TestRejectsExistingKubeletGates(t *testing.T) {
	for _, key := range []string{"featureGates", `"featureGates"`, `'featureGates'`} {
		if _, _, err := prepare(apiserverFixture, kubeletFixture+key+" :\n  OtherGate: true\n"); err == nil {
			t.Errorf("expected error for kubelet key %s", key)
		}
	}
}

func TestRejectsQuotedDuplicatesWhenAlreadyConfigured(t *testing.T) {
	apiserver, kubelet, err := prepare(apiserverFixture, kubeletFixture)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := prepare(apiserver+"    - \"--feature-gates=OtherGate=false\"\n", kubelet); err == nil {
		t.Error("expected error for quoted duplicate feature-gates flag")
	}
	if _, _, err := prepare(apiserver, kubelet+"\"featureGates\":\n  OtherGate: true\n"); err == nil {
		t.Error("expected error for quoted duplicate featureGates key")
	}
	if _, _, err := prepare(apiserver, strings.Replace(kubelet, "kind: KubeletConfiguration", "kind: Other", 1)); err == nil {
		t.Error("expected error for unsupported kubelet kind")
	}
}
