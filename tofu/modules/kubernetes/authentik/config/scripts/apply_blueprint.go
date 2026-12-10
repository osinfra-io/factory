package main

import (
	"bytes"
	"context"
	"crypto/tls"
	"encoding/json"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"os"
	"strings"
	"time"
)

type importResult struct {
	Success  bool `json:"success"`
	Imported bool `json:"imported"`
	Logs     []struct {
		Event string `json:"event"`
	} `json:"logs"`
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	apiURL := os.Getenv("AUTHENTIK_API_URL")
	token := os.Getenv("AUTHENTIK_TOKEN")
	content := os.Getenv("AUTHENTIK_BLUEPRINT_CONTENT")
	blueprintContext := os.Getenv("AUTHENTIK_BLUEPRINT_CONTEXT")
	if apiURL == "" || token == "" || content == "" || blueprintContext == "" {
		return fmt.Errorf("AUTHENTIK_API_URL, AUTHENTIK_TOKEN, AUTHENTIK_BLUEPRINT_CONTENT, and AUTHENTIK_BLUEPRINT_CONTEXT are required")
	}

	client := &http.Client{Timeout: 2 * time.Minute}
	if os.Getenv("AUTHENTIK_INSECURE") == "true" {
		transport := http.DefaultTransport.(*http.Transport).Clone()
		// The local Docker Desktop fixture uses a self-signed authentik certificate.
		transport.TLSClientConfig = &tls.Config{InsecureSkipVerify: true} //nolint:gosec
		client.Transport = transport
	}

	return applyBlueprint(context.Background(), client, apiURL, token, content, blueprintContext)
}

func applyBlueprint(ctx context.Context, client *http.Client, apiURL, token, content, blueprintContext string) error {
	body := new(bytes.Buffer)
	writer := multipart.NewWriter(body)
	file, err := writer.CreateFormFile("file", "factory-policy-bindings.yaml")
	if err != nil {
		return fmt.Errorf("create blueprint upload: %w", err)
	}
	if _, err := io.WriteString(file, content); err != nil {
		return fmt.Errorf("write blueprint content: %w", err)
	}
	if err := writer.WriteField("context", blueprintContext); err != nil {
		return fmt.Errorf("write blueprint context: %w", err)
	}
	if err := writer.Close(); err != nil {
		return fmt.Errorf("finish blueprint upload: %w", err)
	}

	url := strings.TrimRight(apiURL, "/") + "/api/v3/managed/blueprints/import/"
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, body)
	if err != nil {
		return fmt.Errorf("create blueprint request: %w", err)
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("Content-Type", writer.FormDataContentType())

	response, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("apply authentik blueprint: %w", err)
	}
	defer response.Body.Close()

	responseBody, err := io.ReadAll(io.LimitReader(response.Body, 1<<20))
	if err != nil {
		return fmt.Errorf("read blueprint response: %w", err)
	}
	if response.StatusCode < http.StatusOK || response.StatusCode >= http.StatusMultipleChoices {
		return fmt.Errorf("apply authentik blueprint: HTTP %s: %s", response.Status, strings.TrimSpace(string(responseBody)))
	}

	var result importResult
	if err := json.Unmarshal(responseBody, &result); err != nil {
		return fmt.Errorf("decode blueprint response: %w", err)
	}
	if !result.Success || !result.Imported {
		logs := make([]string, 0, len(result.Logs))
		for _, log := range result.Logs {
			if log.Event != "" {
				logs = append(logs, log.Event)
			}
		}
		return fmt.Errorf("authentik did not apply the blueprint: %s", strings.Join(logs, "; "))
	}
	return nil
}
