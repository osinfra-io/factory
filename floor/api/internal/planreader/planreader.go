// Package planreader reads a workspace's pending plan, apply activity and
// runner token expiry from the cluster so floor-api can serve them to
// callers who have no kubeconfig access. It mirrors the CLI's local
// kubectl-based reader (cli/internal/plan), using in-cluster clients
// instead: the readable plan Secret must belong to the Terraform object
// and match its pending plan.
package planreader

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"regexp"
	"sort"
	"strings"
	"time"

	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/client-go/kubernetes"

	"github.com/osinfra-io/factory/floor/api/internal/floor"
)

// Change is one planned resource change.
type Change struct {
	Address string
	Actions []string
	Attrs   []Attr
	// Output marks a change to a root output rather than to a resource.
	Output bool
}

// Attr is one changed attribute. Sensitive values are never stored.
type Attr struct {
	Name   string
	Before string
	After  string
	// HasBefore and HasAfter tell an absent value from an empty one.
	HasBefore, HasAfter bool
}

// Plan is the reviewed content of a pending plan.
type Plan struct {
	ID       string
	Revision string
	SHA256   string
	Changes  []Change
}

// Step is one resource operation reported by a running apply.
type Step struct {
	Address string
	Verb    string
	Elapsed string
	Done    bool
}

// Activity is what a running apply has reported so far.
type Activity struct {
	Steps []Step
}

// Reader reads plans, apply activity and runner token expiry through
// in-cluster clients: floor for the Terraform object, clientset for
// Secrets and Pod logs.
type Reader struct {
	floor     *floor.Client
	clientset kubernetes.Interface
}

// New returns a Reader backed by fl (for Terraform objects) and clientset
// (for Secrets and Pod logs).
func New(fl *floor.Client, clientset kubernetes.Interface) *Reader {
	return &Reader{floor: fl, clientset: clientset}
}

// tailLines bounds how much of the runner's log ApplyActivity reads.
const tailLines = 2000

// ReadPlan returns the pending plan of the Terraform object name. It fails
// if the object has no current pending plan, or if the readable plan does
// not belong to it.
func (r *Reader) ReadPlan(ctx context.Context, name string) (Plan, error) {
	obj, err := r.floor.Workspace(ctx, name)
	if err != nil {
		return Plan{}, err
	}

	namespace := obj.GetNamespace()

	pending, _, _ := unstructured.NestedString(obj.Object, "status", "plan", "pending")
	plannedGeneration, _, _ := unstructured.NestedInt64(obj.Object, "status", "lastPlannedGeneration")
	workspace, _, _ := unstructured.NestedString(obj.Object, "spec", "workspace")
	revision, _, _ := unstructured.NestedString(obj.Object, "status", "lastPlannedRevision")

	if pending == "" || plannedGeneration != obj.GetGeneration() {
		return Plan{}, errors.New("no current pending plan")
	}

	secretName := "tfplan-" + workspace + "-" + lastSegment(name) + ".json"

	secret, err := r.clientset.CoreV1().Secrets(namespace).Get(ctx, secretName, metav1.GetOptions{})
	if err != nil {
		return Plan{}, fmt.Errorf("getting plan secret: %w", err)
	}

	if secret.Annotations["savedPlan"] != pending {
		return Plan{}, errors.New("readable plan does not match the pending plan")
	}

	owned := false

	for _, o := range secret.OwnerReferences {
		owned = owned || (o.Kind == "Terraform" && o.UID == obj.GetUID())
	}

	if !owned {
		return Plan{}, errors.New("readable plan is not owned by this Terraform object")
	}

	body, err := decode(secret.Data["tfplan"])
	if err != nil {
		return Plan{}, err
	}

	// A plan that changed while it was being read must not be reviewed. A
	// spec edit can advance the object's generation (and start a new
	// plan) before the controller updates status.plan.pending to match,
	// so the generation and UID (object recreation) must be rechecked
	// too, not just the pending plan ID.
	again, err := r.floor.Workspace(ctx, name)
	if err != nil {
		return Plan{}, err
	}

	stillPending, _, _ := unstructured.NestedString(again.Object, "status", "plan", "pending")
	if stillPending != pending || again.GetGeneration() != obj.GetGeneration() || again.GetUID() != obj.GetUID() {
		return Plan{}, errors.New("pending plan changed while reading it; try again")
	}

	return parse(pending, revision, body)
}

// ApplyActivity reads the tofu output of the runner pod applying the
// Terraform object name, in the order resources were started.
func (r *Reader) ApplyActivity(ctx context.Context, name string) (Activity, error) {
	obj, err := r.floor.Workspace(ctx, name)
	if err != nil {
		return Activity{}, err
	}

	namespace, objectName := obj.GetNamespace(), lastSegment(name)
	tail := int64(tailLines)

	stream, err := r.clientset.CoreV1().Pods(namespace).
		GetLogs(objectName+"-tf-runner", &corev1.PodLogOptions{TailLines: &tail}).
		Stream(ctx)
	if err != nil {
		return Activity{}, fmt.Errorf("reading runner logs: %w", err)
	}
	defer func() { _ = stream.Close() }()

	out, err := io.ReadAll(stream)
	if err != nil {
		return Activity{}, fmt.Errorf("reading runner logs: %w", err)
	}

	return parseActivity(out), nil
}

// tokenLifetime is how long the runner's Google access token stays valid.
const tokenLifetime = time.Hour

// TokenExpiry estimates when the runner's Google access token in namespace
// expires, from when bootstrap/prepare.sh last wrote the Secret.
func (r *Reader) TokenExpiry(ctx context.Context, namespace string) (time.Time, error) {
	secret, err := r.clientset.CoreV1().Secrets(namespace).Get(ctx, "floor-bootstrap-auth", metav1.GetOptions{})
	if err != nil {
		if apierrors.IsNotFound(err) {
			return time.Time{}, errors.New("no token refresh recorded")
		}

		return time.Time{}, fmt.Errorf("getting runner token secret: %w", err)
	}

	var latest time.Time

	for _, f := range secret.ManagedFields {
		if f.Manager != "environment-bootstrap" || f.Time == nil {
			continue
		}

		if t := f.Time.Time; t.After(latest) {
			latest = t
		}
	}

	if latest.IsZero() {
		return time.Time{}, errors.New("no token refresh recorded")
	}

	return latest.Add(tokenLifetime), nil
}

// lastSegment returns name with any namespace/ prefix removed, the way
// floor-api addresses Terraform objects outside its default namespace.
func lastSegment(name string) string {
	if _, objectName, qualified := strings.Cut(name, "/"); qualified {
		return objectName
	}

	return name
}

// maxDecompressedPlanBytes bounds how much a plan Secret may decompress
// to. Kubernetes caps a Secret's total size at ~1MiB, but gzip can expand
// highly compressible input far beyond that; without a cap, a crafted or
// corrupted Secret could exhaust floor-api's shared process memory.
const maxDecompressedPlanBytes = 64 << 20 // 64MiB

// decode gunzips a plan Secret's "tfplan" value. Unlike the CLI's
// kubectl-based reader, which unmarshals Secret.data as JSON text and so
// must base64-decode it itself, the typed client already returns
// Secret.Data as raw bytes: client-go decodes the wire-level base64 before
// this function ever sees it.
func decode(raw []byte) ([]byte, error) {
	zr, err := gzip.NewReader(bytes.NewReader(raw))
	if err != nil {
		return nil, fmt.Errorf("decompressing plan: %w", err)
	}
	defer func() { _ = zr.Close() }()

	body, err := io.ReadAll(io.LimitReader(zr, maxDecompressedPlanBytes+1))
	if err != nil {
		return nil, fmt.Errorf("decompressing plan: %w", err)
	}

	if len(body) > maxDecompressedPlanBytes {
		return nil, fmt.Errorf("decompressed plan exceeds %d bytes", maxDecompressedPlanBytes)
	}

	return body, nil
}

func parse(id, revision string, body []byte) (Plan, error) {
	var doc struct {
		ResourceChanges []struct {
			Address string `json:"address"`
			Change  struct {
				Actions         []string `json:"actions"`
				Before          any      `json:"before"`
				After           any      `json:"after"`
				AfterUnknown    any      `json:"after_unknown"`
				BeforeSensitive any      `json:"before_sensitive"`
				AfterSensitive  any      `json:"after_sensitive"`
			} `json:"change"`
		} `json:"resource_changes"`
		OutputChanges map[string]struct {
			Actions         []string `json:"actions"`
			Before          any      `json:"before"`
			After           any      `json:"after"`
			AfterUnknown    any      `json:"after_unknown"`
			BeforeSensitive any      `json:"before_sensitive"`
			AfterSensitive  any      `json:"after_sensitive"`
		} `json:"output_changes"`
	}

	// UseNumber keeps large integers (e.g. int64-range IDs) exact: the
	// default float64 decoding can lose precision and make a changed
	// value compare equal to its old one, silently dropping it below.
	dec := json.NewDecoder(bytes.NewReader(body))
	dec.UseNumber()

	if err := dec.Decode(&doc); err != nil {
		return Plan{}, fmt.Errorf("parsing plan: %w", err)
	}

	sum := sha256.Sum256(body)
	p := Plan{ID: id, Revision: revision, SHA256: hex.EncodeToString(sum[:])}

	for _, c := range doc.ResourceChanges {
		if len(c.Change.Actions) == 1 && c.Change.Actions[0] == "no-op" {
			continue
		}

		p.Changes = append(p.Changes, Change{
			Address: c.Address,
			Actions: c.Change.Actions,
			Attrs:   diff(c.Change.Before, c.Change.After, c.Change.AfterUnknown, c.Change.BeforeSensitive, c.Change.AfterSensitive),
		})
	}

	// Output changes still make the plan non-empty and must be applied to
	// reach the state, so they are reviewed like any other change.
	names := make([]string, 0, len(doc.OutputChanges))
	for n := range doc.OutputChanges {
		names = append(names, n)
	}

	sort.Strings(names)

	for _, n := range names {
		c := doc.OutputChanges[n]
		if len(c.Actions) == 1 && c.Actions[0] == "no-op" {
			continue
		}

		attrs := diff(c.Before, c.After, c.AfterUnknown, c.BeforeSensitive, c.AfterSensitive)
		for i := range attrs {
			if attrs[i].Name == "" {
				attrs[i].Name = "value"
			}
		}

		p.Changes = append(p.Changes, Change{Address: "output." + n, Actions: c.Actions, Attrs: attrs, Output: true})
	}

	return p, nil
}

const (
	maskSensitive = "(sensitive)"
	maskUnknown   = "(known after apply)"
)

// diff lists the attributes that differ between before and after, masking
// sensitive and unknown values.
func diff(before, after, unknown, beforeSensitive, afterSensitive any) []Attr {
	// An attribute marked sensitive on only one side (e.g. a value that
	// becomes sensitive, or stops being sensitive) must still be masked
	// on both sides: otherwise the non-sensitive side's mask leaves the
	// other side's value exposed.
	sensitive := unionSensitive(beforeSensitive, afterSensitive)

	b := flatten("", before, sensitive, nil)
	a := flatten("", after, sensitive, unknown)

	var names []string
	seen := map[string]bool{}

	for _, m := range []map[string]string{b, a} {
		for k := range m {
			if !seen[k] {
				seen[k] = true
				names = append(names, k)
			}
		}
	}

	sort.Strings(names)

	var attrs []Attr

	for _, n := range names {
		bv, hasB := b[n]
		av, hasA := a[n]

		if hasB && hasA && bv == av {
			continue
		}

		attrs = append(attrs, Attr{Name: n, Before: bv, After: av, HasBefore: hasB, HasAfter: hasA})
	}

	return attrs
}

// unionSensitive merges two sensitivity masks so a node sensitive on
// either side stays masked on both, recursing into nested objects and
// arrays.
func unionSensitive(x, y any) any {
	if t, ok := x.(bool); ok && t {
		return true
	}

	if t, ok := y.(bool); ok && t {
		return true
	}

	xm, xok := x.(map[string]any)
	ym, yok := y.(map[string]any)
	xl, xlok := x.([]any)
	yl, ylok := y.([]any)

	// A dynamic attribute can change shape between an object and a list
	// (e.g. a map before, a list after); their masks cannot be merged
	// field-by-field without risking a dropped sensitivity flag, so mask
	// the whole node instead.
	if (xok || yok) && (xlok || ylok) {
		return true
	}

	if xok || yok {
		out := make(map[string]any, len(xm)+len(ym))

		for k, v := range xm {
			out[k] = v
		}

		for k, v := range ym {
			if existing, ok := out[k]; ok {
				out[k] = unionSensitive(existing, v)
			} else {
				out[k] = v
			}
		}

		return out
	}

	if xlok || ylok {
		n := len(xl)
		if len(yl) > n {
			n = len(yl)
		}

		out := make([]any, n)
		for i := range out {
			out[i] = unionSensitive(at(xl, i), at(yl, i))
		}

		return out
	}

	return nil
}

// flatten turns a JSON value into dotted attribute paths. sensitive marks
// sensitive nodes and unknown marks values not yet known.
func flatten(prefix string, v, sensitive, unknown any) map[string]string {
	out := map[string]string{}

	walk(out, prefix, v, sensitive, unknown)

	return out
}

func walk(out map[string]string, path string, v, sensitive, unknown any) {
	if t, ok := sensitive.(bool); ok && t {
		out[path] = maskSensitive

		return
	}

	if t, ok := unknown.(bool); ok && t {
		out[path] = maskUnknown

		return
	}

	switch x := v.(type) {
	case map[string]any:
		// A list-shaped mask here means this attribute was sensitive/
		// unknown while it had a different shape (e.g. a list before it
		// became this object, via unionSensitive merging the other
		// side's object mask with nothing on this side). A map-typed
		// assertion below would silently drop that mask, so mask the
		// whole object instead of merging field-by-field.
		if _, ok := sensitive.([]any); ok {
			out[path] = maskSensitive

			return
		}

		if _, ok := unknown.([]any); ok {
			out[path] = maskUnknown

			return
		}

		sm, _ := sensitive.(map[string]any)
		um, _ := unknown.(map[string]any)

		// An empty object with nothing left unknown is a real value (not
		// an absent one): record it explicitly, or a change to/from {}
		// would otherwise look like the attribute disappeared.
		if len(x) == 0 && len(um) == 0 {
			if path != "" {
				out[path] = "{}"
			}

			return
		}

		for k, c := range x {
			walk(out, join(path, k), c, sm[k], um[k])
		}

		for k, c := range um {
			if _, ok := x[k]; !ok {
				walk(out, join(path, k), nil, nil, c)
			}
		}
	case []any:
		// Same reasoning as above, in reverse: a map-shaped mask here
		// would be silently dropped by a []any assertion, so mask the
		// whole array instead of merging index-by-index.
		if _, ok := sensitive.(map[string]any); ok {
			out[path] = maskSensitive

			return
		}

		if _, ok := unknown.(map[string]any); ok {
			out[path] = maskUnknown

			return
		}

		sl, _ := sensitive.([]any)
		ul, _ := unknown.([]any)

		// Same reasoning as the empty-object case above, for arrays.
		if len(x) == 0 && len(ul) == 0 {
			if path != "" {
				out[path] = "[]"
			}

			return
		}

		for i, c := range x {
			walk(out, fmt.Sprintf("%s[%d]", path, i), c, at(sl, i), at(ul, i))
		}

		for i := len(x); i < len(ul); i++ {
			walk(out, fmt.Sprintf("%s[%d]", path, i), nil, nil, ul[i])
		}
	case nil:
		if path != "" {
			out[path] = "null"
		}
	default:
		// A structured (map/array) sensitivity or unknown mask here means
		// this attribute was sensitive/unknown when it had a different
		// shape (e.g. before it became a scalar). There is no way to
		// apply that mask partially to a scalar, so mask the whole value
		// rather than risk exposing it.
		if structured(sensitive) {
			out[path] = maskSensitive

			return
		}

		if structured(unknown) {
			out[path] = maskUnknown

			return
		}

		b, _ := json.Marshal(x)
		out[path] = string(b)
	}
}

// structured reports whether m is a map or array sensitivity/unknown mask,
// as opposed to a bool, nil, or absent mask.
func structured(m any) bool {
	switch m.(type) {
	case map[string]any, []any:
		return true
	default:
		return false
	}
}

func at(s []any, i int) any {
	if i < len(s) {
		return s[i]
	}

	return nil
}

func join(path, key string) string {
	if path == "" {
		return key
	}

	return path + "." + key
}

var stepLine = regexp.MustCompile(`^(\S.*?): (Creating|Modifying|Destroying|Refreshing state|Still creating|Still modifying|Still destroying)\.\.\.(?: \[(.+)\])?$`)
var elapsedIn = regexp.MustCompile(`(\S+) elapsed`)
var doneLine = regexp.MustCompile(`^(\S.*?): (Creation|Modifications|Destruction) complete after (\S+)`)

// parseActivity parses tofu's textual apply output into Steps, in the
// order resources were started.
func parseActivity(log []byte) Activity {
	var (
		act   Activity
		index = map[string]int{}
	)

	for _, line := range strings.Split(string(log), "\n") {
		line = strings.TrimSpace(line)

		if m := doneLine.FindStringSubmatch(line); m != nil {
			if i, ok := index[m[1]]; ok {
				act.Steps[i].Done, act.Steps[i].Elapsed = true, m[3]
			}

			continue
		}

		m := stepLine.FindStringSubmatch(line)
		if m == nil || m[2] == "Refreshing state" {
			continue
		}

		i, ok := index[m[1]]
		if !ok {
			index[m[1]] = len(act.Steps)
			act.Steps = append(act.Steps, Step{Address: m[1]})
			i = len(act.Steps) - 1
		}

		// The bracketed suffix is an "[id=...]" reference, an elapsed
		// duration, or both ("[id=..., 10s elapsed]"); only the duration,
		// when present, belongs in Elapsed.
		elapsed := ""
		if em := elapsedIn.FindStringSubmatch(m[3]); em != nil {
			elapsed = em[1]
		}

		// Any start or progress line means the step is active, even if an
		// earlier operation at the same address (e.g. a replacement's
		// destroy) already reported Done.
		act.Steps[i].Verb = strings.ToLower(strings.TrimPrefix(m[2], "Still "))
		act.Steps[i].Elapsed = elapsed
		act.Steps[i].Done = false
	}

	return act
}
