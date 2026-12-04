package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"net/url"
	"os"
	"regexp"
	"sort"
	"strings"
	"time"

	"github.com/osinfra-io/factory/tests/internal/local"
)

var (
	framePattern     = regexp.MustCompile(`File "([^"]+)", line (\d+), in ([A-Za-z0-9_<>]+)`)
	exceptionPattern = regexp.MustCompile(`\b([A-Za-z_][A-Za-z0-9_]*(?:Error|Exception))\b`)

	tokenExchangeErrors = map[string]bool{
		"invalid_grant": true, "invalid_client": true, "redirect_uri_mismatch": true,
		"unauthorized_client": true, "invalid_request": true, "access_denied": true,
	}
	authenticationFailureReasons = map[string]bool{
		"Could not retrieve token.": true, "Could not retrieve profile.": true,
		"Could not determine id.": true,
	}
	oauthRejectionEvents = map[string]bool{
		"Invalid grant_type for provider":    true,
		"Missing nonce for OpenID Request":   true,
		"The request is otherwise malformed": true,
	}
	requestPrefixes = []string{
		"/source/oauth/callback/", "/source/oauth/login/", "/application/o/authorize/",
		"/api/v3/flows/executor/", "/outpost.goauthentik.io/",
	}
)

// summarizeError reduces a structured log record to allowlisted facts: known
// OAuth rejections, traceback frames, and exception class names.
func summarizeError(record local.Object) []string {
	event := record.Str("event")
	if event == "Unable to fetch access token" {
		var response local.Object
		if err := json.Unmarshal([]byte(record.Str("response")), &response); err != nil {
			return []string{"Unable to fetch access token (non-JSON response omitted)"}
		}
		if code := response.Str("error"); tokenExchangeErrors[code] {
			return []string{"Google token exchange rejected: " + code}
		}
		return []string{"Unable to fetch access token (unrecognized response omitted)"}
	}
	if event == "Authentication Failure" {
		if reason := record.Str("reason"); authenticationFailureReasons[reason] {
			return []string{"Authentication Failure: " + reason}
		}
		return []string{"Authentication Failure (unrecognized reason omitted)"}
	}
	if oauthRejectionEvents[event] {
		return []string{event}
	}
	exception := record["exception"]
	if exception == nil || exception == "" {
		return []string{}
	}
	text, isString := exception.(string)
	if !isString {
		encoded, err := json.Marshal(exception)
		if err != nil {
			return []string{}
		}
		text = string(encoded)
	}
	result := []string{}
	for _, frame := range framePattern.FindAllStringSubmatch(text, -1) {
		result = append(result, fmt.Sprintf("%s:%s in %s", frame[1], frame[2], frame[3]))
	}
	for _, name := range exceptionPattern.FindAllStringSubmatch(text, -1) {
		result = append(result, name[1])
	}
	if strings.Contains(text, "Application access requires a verified Google email") {
		result = append(result, "Google profile did not satisfy the explicit email-verification check")
	}
	return unique(result)
}

// summarizeRecord adds nested context errors and redacted request statuses.
func summarizeRecord(record local.Object) []string {
	result := summarizeError(record)
	if context := record.Obj("context"); context != nil {
		result = append(result, summarizeError(context)...)
	}
	status, isNumber := record["status"].(float64)
	raw, ok := record["path"]
	if !ok {
		raw = record["event"]
	}
	path := ""
	if parsed, err := url.Parse(text(raw)); err == nil {
		path = parsed.Path
	}
	for _, prefix := range requestPrefixes {
		if strings.HasPrefix(path, prefix) && isNumber {
			result = append(result, fmt.Sprintf("HTTP %d on %s (remaining path and query omitted)", int(status), prefix))
			break
		}
	}
	return unique(result)
}

func unique(values []string) []string {
	seen := map[string]bool{}
	result := []string{}
	for _, value := range values {
		if !seen[value] {
			seen[value] = true
			result = append(result, value)
		}
	}
	return result
}

func diagnoseAccessMain(args []string) {
	flags := flag.NewFlagSet("diagnose-access", flag.ExitOnError)
	since := flags.String("since", "30m", "Bounded kubectl log window (for example 3m)")
	if err := flags.Parse(args); err != nil {
		os.Exit(2)
	}
	if err := diagnoseAccess(*since); err != nil {
		fmt.Fprintln(os.Stderr, redactedMessage(err))
		os.Exit(1)
	}
}

func diagnoseAccess(since string) error {
	owner, err := local.KubectlTimeout(15*time.Second, "get", "configmap", "local-gateway-stack-owner",
		"--namespace=kube-system", "--output=jsonpath={.data.owner}")
	if err != nil || owner != local.OwnerValue {
		return local.Failf("Access diagnostics require the owned local fixture")
	}
	var summaries []string
	for _, deployment := range []string{"authentik-server", "authentik-worker"} {
		logs, err := local.KubectlTimeout(30*time.Second, "logs", "deployment/"+deployment, "--namespace=authentik",
			"--all-containers=true", "--since="+since, "--tail=2000")
		if err != nil {
			return err
		}
		for _, line := range strings.Split(logs, "\n") {
			if !strings.HasPrefix(line, "{") {
				continue
			}
			var record local.Object
			if err := json.Unmarshal([]byte(line), &record); err != nil {
				return err
			}
			if summary := summarizeRecord(record); len(summary) > 0 {
				summaries = append(summaries, strings.Join(append([]string{deployment}, summary...), "\n"))
			}
		}
	}
	summaries = unique(summaries)
	if len(summaries) == 0 {
		return local.Failf("No structured server traceback or known OAuth rejection found in the bounded log window")
	}
	for _, summary := range summaries {
		fmt.Println("Redacted authentication diagnostic:")
		fmt.Println(summary)
	}
	return nil
}

func diagnoseEnrollmentMain(work string) {
	if err := diagnoseEnrollment(work); err != nil {
		os.Exit(fail("Enrollment diagnostics failed", err))
	}
}

func diagnoseEnrollment(work string) error {
	token, err := bootstrapToken(work)
	if err != nil {
		return err
	}
	api := newAPI(token)

	pages := func(path string) ([]local.Object, error) {
		separator := "?"
		if strings.Contains(path, "?") {
			separator = "&"
		}
		var results []local.Object
		for page := 1; ; page++ {
			response, err := api(fmt.Sprintf("%s%spage_size=100&page=%d", path, separator, page), nil)
			if err != nil {
				return nil, err
			}
			results = append(results, response.Objects("results")...)
			if next, _ := response.Obj("pagination")["next"].(float64); next == 0 {
				return results, nil
			}
		}
	}

	source, err := api("sources/oauth/google/", nil)
	if err != nil {
		return err
	}
	enrollmentFlow := text(source["enrollment_flow"])
	flows, err := pages("flows/instances/")
	if err != nil {
		return err
	}
	var enrollment local.Object
	for _, flow := range flows {
		if enrollmentFlow == text(flow["pk"]) || enrollmentFlow == flow.Str("slug") {
			enrollment = flow
			break
		}
	}
	if enrollment == nil {
		return local.Failf("The Google source enrollment flow was not found")
	}
	fmt.Println("Google source enabled:", source.Flag("enabled"))
	fmt.Println("Dedicated Google enrollment selected:", enrollment.Str("slug") == "google-source-enrollment")
	bindings, err := pages("flows/bindings/?target=" + url.QueryEscape(enrollmentFlow))
	if err != nil {
		return err
	}
	orders := make([]int, 0, len(bindings))
	for _, binding := range bindings {
		order, _ := binding["order"].(float64)
		orders = append(orders, int(order))
	}
	sort.Ints(orders)
	fmt.Println("Enrollment stage orders:", orders)
	for _, binding := range bindings {
		stageID := text(binding["stage"])
		stage, err := api("stages/all/"+stageID+"/", nil)
		if err != nil {
			return err
		}
		if stage.Str("component") == "ak-stage-user-write-form" {
			write, err := api("stages/user_write/"+stageID+"/", nil)
			if err != nil {
				return err
			}
			fmt.Println("User-write mode:", write.Str("user_creation_mode"))
			fmt.Println("Creates inactive users:", write.Flag("create_users_as_inactive"))
		}
	}
	users, err := pages("core/users/")
	if err != nil {
		return err
	}
	verified := 0
	for _, user := range users {
		if user.Obj("attributes").Str("osinfra_google_email") != "" {
			verified++
		}
	}
	fmt.Println("Users with verified-Google marker:", verified)
	eventsResponse, err := api("events/events/?ordering=-created&page_size=100", nil)
	if err != nil {
		return err
	}
	events := eventsResponse.Objects("results")
	allowedActions := map[string]bool{
		"login": true, "login_failed": true, "source_linked": true, "user_write": true, "policy_exception": true,
		"property_mapping_exception": true, "configuration_error": true, "flow_execution": true,
		"suspicious_request": true, "logout": true, "authorize_application": true, "source_login": true,
	}
	counts := map[string]int{}
	for _, event := range events {
		if action := event.Str("action"); allowedActions[action] {
			counts[action]++
		}
	}
	fmt.Println("Recent authentication event counts:", counts)
	for _, event := range events {
		if summary := summarizeError(event.Obj("context")); len(summary) > 0 {
			fmt.Println("Redacted event diagnostic:", strings.Join(summary, "; "))
		}
	}
	return nil
}
