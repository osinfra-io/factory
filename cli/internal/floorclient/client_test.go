package floorclient

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/modelcontextprotocol/go-sdk/mcp"

	"github.com/osinfra-io/factory/cli/internal/config"
	"github.com/osinfra-io/factory/cli/internal/plan"
)

var errTest = errors.New("boom")

type nameIn struct {
	Name string `json:"name"`
}

type wsOut struct {
	Workspaces []Workspace `json:"workspaces"`
}

type msgOut struct {
	Message string `json:"message"`
}

func fakeFloor(t *testing.T) *Client {
	t.Helper()

	srv := mcp.NewServer(&mcp.Implementation{Name: "fake", Version: "0"}, nil)

	mcp.AddTool(srv, &mcp.Tool{Name: "list_workspaces", Description: "list"},
		func(context.Context, *mcp.CallToolRequest, struct{}) (*mcp.CallToolResult, wsOut, error) {
			return nil, wsOut{Workspaces: []Workspace{{Name: "bootstrap-sandbox/seed", Namespace: "bootstrap-sandbox", PendingPlan: "plan-bootstrap-branch-0116683fcc"}}}, nil
		})
	mcp.AddTool(srv, &mcp.Tool{Name: "reject", Description: "reject"},
		func(_ context.Context, _ *mcp.CallToolRequest, in struct {
			Name   string `json:"name"`
			Reason string `json:"reason"`
		}) (*mcp.CallToolResult, msgOut, error) {
			return nil, msgOut{Message: "rejected " + in.Name + ": " + in.Reason}, nil
		})
	mcp.AddTool(srv, &mcp.Tool{Name: "get_workspace", Description: "get"},
		func(_ context.Context, _ *mcp.CallToolRequest, in nameIn) (*mcp.CallToolResult, struct {
			Workspace Workspace `json:"workspace"`
		}, error) {
			return nil, struct {
				Workspace Workspace `json:"workspace"`
			}{}, errTest
		})
	mcp.AddTool(srv, &mcp.Tool{Name: "get_plan", Description: "get_plan"},
		func(_ context.Context, _ *mcp.CallToolRequest, in nameIn) (*mcp.CallToolResult, struct {
			Plan plan.Plan `json:"plan"`
		}, error) {
			return nil, struct {
				Plan plan.Plan `json:"plan"`
			}{Plan: plan.Plan{ID: "plan-" + in.Name}}, nil
		})
	mcp.AddTool(srv, &mcp.Tool{Name: "get_apply_activity", Description: "get_apply_activity"},
		func(_ context.Context, _ *mcp.CallToolRequest, in nameIn) (*mcp.CallToolResult, struct {
			Activity plan.Activity `json:"activity"`
		}, error) {
			return nil, struct {
				Activity plan.Activity `json:"activity"`
			}{Activity: plan.Activity{Steps: []plan.Step{{Address: in.Name, Verb: "creating"}}}}, nil
		})
	mcp.AddTool(srv, &mcp.Tool{Name: "get_runner_token_expiry", Description: "get_runner_token_expiry"},
		func(_ context.Context, _ *mcp.CallToolRequest, in struct {
			Namespace string `json:"namespace"`
		}) (*mcp.CallToolResult, struct {
			ExpiresAt time.Time `json:"expiresAt"`
		}, error) {
			return nil, struct {
				ExpiresAt time.Time `json:"expiresAt"`
			}{ExpiresAt: time.Date(2024, 1, 1, 1, 0, 0, 0, time.UTC)}, nil
		})

	ts := httptest.NewServer(mcp.NewStreamableHTTPHandler(func(*http.Request) *mcp.Server { return srv }, nil))
	t.Cleanup(ts.Close)

	c, err := New(config.Environment{URL: ts.URL})
	if err != nil {
		t.Fatal(err)
	}

	return c
}

func TestListAndReject(t *testing.T) {
	c := fakeFloor(t)

	list, err := c.ListWorkspaces(context.Background())
	if err != nil || len(list) != 1 || list[0].Ref() != "bootstrap-sandbox/seed" {
		t.Fatalf("list = %+v, %v", list, err)
	}

	msg, err := c.Reject(context.Background(), "bootstrap-sandbox/seed", "nope")
	if err != nil || msg != "rejected bootstrap-sandbox/seed: nope" {
		t.Fatalf("reject = %q, %v", msg, err)
	}
}

func TestToolErrorSurfaces(t *testing.T) {
	if _, err := fakeFloor(t).GetWorkspace(context.Background(), "x"); err == nil {
		t.Fatal("expected tool error")
	}
}

func TestGetPlanActivityAndTokenExpiry(t *testing.T) {
	c := fakeFloor(t)

	p, err := c.GetPlan(context.Background(), "ns/name")
	if err != nil || p.ID != "plan-ns/name" {
		t.Fatalf("plan = %+v, %v", p, err)
	}

	act, err := c.GetApplyActivity(context.Background(), "ns/name")
	if err != nil || len(act.Steps) != 1 || act.Steps[0].Address != "ns/name" {
		t.Fatalf("activity = %+v, %v", act, err)
	}

	expiry, err := c.GetRunnerTokenExpiry(context.Background(), "ns")
	if err != nil || !expiry.Equal(time.Date(2024, 1, 1, 1, 0, 0, 0, time.UTC)) {
		t.Fatalf("expiry = %v, %v", expiry, err)
	}
}

func TestStatusAndShortPlan(t *testing.T) {
	w := Workspace{Phase: "TerraformPlannedWithChanges", PendingPlan: "plan-bootstrap-branch-0116683fcc"}
	if w.Status() != "Awaiting approval" || w.ShortPlan() != "0116683fcc" {
		t.Fatalf("status=%q plan=%q", w.Status(), w.ShortPlan())
	}

	if got := (Workspace{Phase: "Progressing"}).Status(); got != "Up to date" {
		t.Fatalf("status = %q", got)
	}
}

func TestEveryPhaseHasAPlainLabelAndAKind(t *testing.T) {
	for phase, failed := range map[string]bool{"TFExecInitFailed": true, "RetryLimitReached": true, "AccessDenied": true, "LockHeld": false, "DriftDetected": false} {
		w := Workspace{Phase: phase}
		if w.Failed() != failed || w.PhaseText() == phase {
			t.Fatalf("%s: failed=%v text=%q", phase, w.Failed(), w.PhaseText())
		}
	}

	if !(Workspace{Phase: "LockHeld"}).Waiting() || (Workspace{Phase: "DriftDetected"}).Waiting() {
		t.Fatal("a held lock waits; drift does not")
	}
}

func TestRunningDistinguishesPlanningFromApplying(t *testing.T) {
	cases := []struct {
		w    Workspace
		want string
	}{
		{Workspace{Phase: "Progressing", Message: "Terraform Planning"}, "planning"},
		{Workspace{Phase: "Progressing", Message: "Terraform Applying"}, "applying"},
		{Workspace{Phase: "Progressing", Message: "Initializing"}, ""},
		{Workspace{Phase: "TerraformPlannedWithChanges", PendingPlan: "p", Approved: true}, "applying"},
		{Workspace{Phase: "TerraformPlannedWithChanges", PendingPlan: "p"}, ""},
	}

	for _, c := range cases {
		if got := c.w.Running(); got != c.want {
			t.Errorf("%+v = %q, want %q", c.w, got, c.want)
		}
	}
}
