// Command authentik verifies and diagnoses Factory's local authentik fixture
// through the loopback admin port-forward without logging API secrets.
package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"

	"github.com/osinfra-io/factory/tests/internal/local"
)

const (
	adminPort = 19443
	baseURL   = "https://authentik.localhost"
	apiURL    = baseURL + "/api/v3/"
)

func usage() {
	fmt.Fprintln(os.Stderr, "Usage: authentik {wait-bootstrap WORK_DIR|verify-flow|verify-access WORK_DIR|verify-ui WORK_DIR|diagnose-access [--since 30m]|diagnose-enrollment WORK_DIR}")
	os.Exit(2)
}

func main() {
	if len(os.Args) < 2 {
		usage()
	}
	switch os.Args[1] {
	case "wait-bootstrap":
		waitBootstrapMain(workDir(os.Args[2:]))
	case "verify-flow":
		verifyFlowMain()
	case "verify-access":
		verifyAccessMain(workDir(os.Args[2:]))
	case "verify-ui":
		verifyUIMain(workDir(os.Args[2:]))
	case "diagnose-access":
		diagnoseAccessMain(os.Args[2:])
	case "diagnose-enrollment":
		diagnoseEnrollmentMain(workDir(os.Args[2:]))
	default:
		usage()
	}
}

func workDir(args []string) string {
	if len(args) != 1 {
		usage()
	}
	return args[0]
}

// text renders scalar identifiers (numeric or string primary keys) as strings.
func text(value any) string {
	switch v := value.(type) {
	case nil:
		return ""
	case float64:
		if v == float64(int64(v)) {
			return fmt.Sprintf("%d", int64(v))
		}
	}
	return fmt.Sprint(value)
}

// apiFunc issues an authenticated API request; a nil payload sends GET.
type apiFunc func(path string, payload any) (local.Object, error)

func newAPI(token string) apiFunc {
	client := local.LoopbackClient(adminPort, nil)
	return func(path string, payload any) (local.Object, error) {
		method, body := http.MethodGet, io.Reader(nil)
		if payload != nil {
			encoded, err := json.Marshal(payload)
			if err != nil {
				return nil, err
			}
			method, body = http.MethodPost, bytes.NewReader(encoded)
		}
		request, err := http.NewRequest(method, apiURL+path, body)
		if err != nil {
			return nil, err
		}
		request.Header.Set("Authorization", "Bearer "+token)
		if payload != nil {
			request.Header.Set("Content-Type", "application/json")
		}
		return doJSON(client, request)
	}
}

// doJSON performs the request and decodes a JSON object from a 2xx response.
func doJSON(client *http.Client, request *http.Request) (local.Object, error) {
	response, err := client.Do(request)
	if err != nil {
		return nil, err
	}
	defer func() { _ = response.Body.Close() }()
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		return nil, HTTPError{Status: response.StatusCode}
	}
	var result local.Object
	if err := json.NewDecoder(response.Body).Decode(&result); err != nil {
		return nil, err
	}
	return result, nil
}

// fail prints a redacted failure for the command and returns the exit status.
func fail(prefix string, err error) int {
	fmt.Fprintf(os.Stderr, "%s: %s\n", prefix, redactedMessage(err))
	return 1
}

// redactedMessage prints our own messages and HTTP statuses; anything else
// (network errors, file paths) could carry URLs or identities.
func redactedMessage(err error) string {
	var value local.ValueError
	var status HTTPError
	switch {
	case errors.As(err, &value):
		return value.Message
	case errors.As(err, &status):
		return status.Error()
	}
	return "unexpected error"
}

// HTTPError reports a non-success status without the response body.
type HTTPError struct {
	Status int
}

func (e HTTPError) Error() string { return fmt.Sprintf("HTTP %d", e.Status) }

func readJSONFile(path string) (local.Object, error) {
	content, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var result local.Object
	if err := json.Unmarshal(content, &result); err != nil {
		return nil, err
	}
	return result, nil
}

func bootstrapToken(work string) (string, error) {
	bootstrap, err := readJSONFile(filepath.Join(work, "config", "bootstrap.tfvars.json"))
	if err != nil {
		return "", err
	}
	token := bootstrap.Str("authentik_token")
	if token == "" {
		return "", errors.New("bootstrap.tfvars.json has no authentik_token")
	}
	return token, nil
}
