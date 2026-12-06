package main

import (
	"context"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestApplyBlueprintImportsContentAndContext(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/api/v3/managed/blueprints/import/" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		if r.Header.Get("Authorization") != "Bearer test-token" {
			t.Errorf("unexpected authorization header: %q", r.Header.Get("Authorization"))
		}
		mediaType, params, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
		if err != nil || mediaType != "multipart/form-data" {
			t.Fatalf("unexpected content type %q: %v", r.Header.Get("Content-Type"), err)
		}
		reader := multipart.NewReader(r.Body, params["boundary"])
		file, err := reader.NextPart()
		if err != nil {
			t.Fatalf("read blueprint file: %v", err)
		}
		content, err := io.ReadAll(file)
		if err != nil || string(content) != "entries: []" {
			t.Errorf("unexpected blueprint content %q: %v", content, err)
		}
		contextPart, err := reader.NextPart()
		if err != nil {
			t.Fatalf("read blueprint context: %v", err)
		}
		contextContent, err := io.ReadAll(contextPart)
		if err != nil || string(contextContent) != `{"policy_id":"test-policy"}` {
			t.Errorf("unexpected blueprint context %q: %v", contextContent, err)
		}
		_, _ = io.WriteString(w, `{"success":true,"imported":true,"logs":[]}`)
	}))
	defer server.Close()

	err := applyBlueprint(
		context.Background(),
		server.Client(),
		server.URL,
		"test-token",
		"entries: []",
		`{"policy_id":"test-policy"}`,
	)
	if err != nil {
		t.Fatalf("apply blueprint: %v", err)
	}
}

func TestApplyBlueprintReturnsAuthentikValidationErrors(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = io.WriteString(w, `{"success":false,"imported":false,"logs":[{"event":"invalid target"}]}`)
	}))
	defer server.Close()

	err := applyBlueprint(context.Background(), server.Client(), server.URL, "test-token", "entries: []", "{}")
	if err == nil || !strings.Contains(err.Error(), "invalid target") {
		t.Fatalf("expected blueprint validation error, got %v", err)
	}
}
