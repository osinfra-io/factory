package main

import (
	"strings"
	"testing"
)

const configuration = `http {
    upstream kagent_backend {
        server kagent-controller.kagent.svc.cluster.local:8083;
    }
    server {
        location /api/ {
            proxy_pass http://kagent_backend;
            proxy_buffering off;
            proxy_set_header Authorization $http_authorization;
        }
        location /stream/ {
            proxy_pass http://kagent_backend;
        }
    }
}
`

func TestRewriteControllerTLS(t *testing.T) {
	output, err := rewrite(configuration)
	if err != nil {
		t.Fatal(err)
	}
	for _, required := range []string{
		"server kagent-controller.kagent.svc.cluster.local:8443;",
		"proxy_ssl_verify on;",
		"large_client_header_buffers 4 32k;",
		"proxy_ssl_trusted_certificate /etc/controller-ca/tls.crt;",
		"proxy_ssl_name kagent-controller;",
		"proxy_buffering off;",
		"proxy_set_header Authorization $http_authorization;",
	} {
		if !strings.Contains(output, required) {
			t.Errorf("rewritten configuration is missing %q", required)
		}
	}
	if strings.Count(output, "proxy_pass https://kagent_backend;") != 2 ||
		strings.Contains(output, "proxy_pass http://kagent_backend") {
		t.Fatal("every controller route must use HTTPS")
	}
}

func TestRewriteRejectsChartDrift(t *testing.T) {
	for _, input := range []string{
		strings.Replace(configuration, "http {\n", "http { ", 1),
		strings.Replace(configuration, ":8083;", ":9083;", 1),
		strings.ReplaceAll(configuration, "proxy_pass http://kagent_backend;", "proxy_pass http://other;"),
		configuration + configuration,
	} {
		if _, err := rewrite(input); err == nil {
			t.Fatal("unexpected upstream chart changes must fail rather than leave a plaintext hop")
		}
	}
}
