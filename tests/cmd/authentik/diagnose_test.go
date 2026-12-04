package main

import (
	"reflect"
	"testing"

	"github.com/osinfra-io/factory/tests/internal/local"
)

func assertSummary(t *testing.T, got, want []string) {
	t.Helper()
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("summary = %q, want %q", got, want)
	}
}

func TestTokenExchangeErrorsAreRedacted(t *testing.T) {
	assertSummary(t, summarizeError(local.Object{
		"event":    "Unable to fetch access token",
		"response": `{"error":"invalid_client","error_description":"secret"}`,
	}), []string{"Google token exchange rejected: invalid_client"})
	assertSummary(t, summarizeError(local.Object{
		"event":    "Unable to fetch access token",
		"response": "private@example.com",
	}), []string{"Unable to fetch access token (non-JSON response omitted)"})
}

func TestAuthenticationFailureReasonsAreAllowlisted(t *testing.T) {
	assertSummary(t, summarizeError(local.Object{
		"event": "Authentication Failure", "reason": "Could not determine id.",
	}), []string{"Authentication Failure: Could not determine id."})
	assertSummary(t, summarizeError(local.Object{
		"event": "Authentication Failure", "reason": "private@example.com",
	}), []string{"Authentication Failure (unrecognized reason omitted)"})
}

func TestAuthRequestSummariesDoNotIncludeCallbackCodes(t *testing.T) {
	assertSummary(t, summarizeRecord(local.Object{
		"path":   "/source/oauth/callback/google/?code=secret",
		"status": 400.0,
		"user":   "private@example.com",
	}), []string{"HTTP 400 on /source/oauth/callback/ (remaining path and query omitted)"})
}

func TestNestedExceptionIsRedacted(t *testing.T) {
	assertSummary(t, summarizeRecord(local.Object{
		"context": map[string]any{"exception": "ValueError: private@example.com secret"},
	}), []string{"ValueError"})
}

func TestASGIEventPathIsRedacted(t *testing.T) {
	assertSummary(t, summarizeRecord(local.Object{
		"event":  "/source/oauth/callback/google/?code=secret",
		"status": 302.0,
	}), []string{"HTTP 302 on /source/oauth/callback/ (remaining path and query omitted)"})
}

func TestOnlyFramesAndExceptionClassesAreEmitted(t *testing.T) {
	assertSummary(t, summarizeError(local.Object{
		"exception": "File \"/app/source.py\", line 42, in mapping\nValueError: secret@example.com sensitive-token",
		"request":   "/callback?code=sensitive-code",
		"user":      "secret@example.com",
	}), []string{"/app/source.py:42 in mapping", "ValueError"})
}

func TestNormalRequestsAreNotEmitted(t *testing.T) {
	assertSummary(t, summarizeError(local.Object{"request": "/callback?code=secret"}), []string{})
}

func TestOAuthRejectionsAreReportedWithoutRequestValues(t *testing.T) {
	for _, event := range []string{
		"Invalid grant_type for provider",
		"Missing nonce for OpenID Request",
		"The request is otherwise malformed",
	} {
		assertSummary(t, summarizeError(local.Object{
			"event":        event,
			"grant_type":   "secret",
			"redirect_uri": "/callback?code=secret",
			"request":      "secret",
		}), []string{event})
	}
	assertSummary(t, summarizeError(local.Object{"event": "sensitive arbitrary event"}), []string{})
}
