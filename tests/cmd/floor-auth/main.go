// Command floor-auth provisions app passwords for the local Floor fixture.
package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"time"

	"github.com/osinfra-io/factory/tests/internal/local"
)

const (
	authentikPort = 19444
	apiBaseURL    = "https://127.0.0.1:19444/api/v3/"
)

// Authentik 2026.11 omits date_joined from token responses, which the pinned provider requires.
type apiClient struct {
	baseURL string
	client  *http.Client
	token   string
}

type apiError struct {
	status int
}

func (e apiError) Error() string {
	return fmt.Sprintf("authentik API returned HTTP %d", e.status)
}

func newAPI(token string) apiClient {
	return apiClient{
		baseURL: apiBaseURL,
		client:  local.LoopbackClient(authentikPort, nil),
		token:   token,
	}
}

func (c apiClient) request(method, path string, payload any) (local.Object, error) {
	var body io.Reader
	if payload != nil {
		encoded, err := json.Marshal(payload)
		if err != nil {
			return nil, err
		}
		body = bytes.NewReader(encoded)
	}
	request, err := http.NewRequest(method, c.baseURL+path, body)
	if err != nil {
		return nil, err
	}
	request.Header.Set("Authorization", "Bearer "+c.token)
	if payload != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	response, err := c.client.Do(request)
	if err != nil {
		return nil, err
	}
	defer func() { _ = response.Body.Close() }()
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		return nil, apiError{status: response.StatusCode}
	}
	if response.StatusCode == http.StatusNoContent {
		return nil, nil
	}
	var result local.Object
	if err := json.NewDecoder(response.Body).Decode(&result); err != nil {
		return nil, err
	}
	return result, nil
}

func (c apiClient) userID(username string) (int64, error) {
	query := url.Values{"search": {username}}
	result, err := c.request(http.MethodGet, "core/users/?"+query.Encode(), nil)
	if err != nil {
		return 0, err
	}
	for _, user := range result.Objects("results") {
		if user.Str("username") != username {
			continue
		}
		id, err := strconv.ParseInt(fmt.Sprint(user["pk"]), 10, 64)
		if err != nil {
			return 0, errors.New("authentik returned an invalid user ID")
		}
		return id, nil
	}
	return 0, fmt.Errorf("authentik user %q was not found", username)
}

func (c apiClient) ensureToken(identifier, username string) (string, error) {
	tokenPath := "core/tokens/" + url.PathEscape(identifier) + "/"
	token, err := c.request(http.MethodGet, tokenPath, nil)
	var status apiError
	if err != nil && (!errors.As(err, &status) || status.status != http.StatusNotFound) {
		return "", err
	}
	missing := err != nil
	expired := false
	if !missing {
		expiring, ok := token["expiring"].(bool)
		if !ok {
			return "", errors.New("authentik returned a token without a valid expiring flag")
		}
		if expiring {
			expires, err := time.Parse(time.RFC3339Nano, token.Str("expires"))
			if err != nil {
				return "", fmt.Errorf("authentik returned an invalid token expiry: %w", err)
			}
			expired = !expires.After(time.Now())
		}
	}
	if missing || expired {
		userID, err := c.userID(username)
		if err != nil {
			return "", err
		}
		if expired {
			if _, err := c.request(http.MethodDelete, tokenPath, nil); err != nil {
				return "", err
			}
		}
		_, err = c.request(http.MethodPost, "core/tokens/", map[string]any{
			"expiring":   true,
			"identifier": identifier,
			"intent":     "app_password",
			"user":       userID,
		})
		if err != nil {
			return "", err
		}
	}
	result, err := c.request(http.MethodGet, tokenPath+"view_key/", nil)
	if err != nil {
		return "", err
	}
	key := result.Str("key")
	if key == "" {
		return "", errors.New("authentik returned an empty app password")
	}
	return key, nil
}

func writeSecret(path, value string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	if err := os.WriteFile(path, []byte(value), 0o600); err != nil {
		return err
	}
	return os.Chmod(path, 0o600)
}

func run(args []string) error {
	if len(args) != 3 {
		return errors.New("usage: floor-auth BOOTSTRAP_FILE VERIFY_TOKEN_FILE VISITOR_TOKEN_FILE")
	}
	bootstrap, err := os.ReadFile(args[0])
	if err != nil {
		return err
	}
	var credentials struct {
		Token string `json:"authentik_token"`
	}
	if err := json.Unmarshal(bootstrap, &credentials); err != nil {
		return err
	}
	if credentials.Token == "" {
		return errors.New("bootstrap file has no authentik token")
	}
	client := newAPI(credentials.Token)
	verifyToken, err := client.ensureToken("floor-verify-app-password", "floor-verify")
	if err != nil {
		return err
	}
	visitorToken, err := client.ensureToken("floor-visitor-app-password", "floor-visitor")
	if err != nil {
		return err
	}
	if err := writeSecret(args[1], verifyToken); err != nil {
		return err
	}
	return writeSecret(args[2], visitorToken)
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
