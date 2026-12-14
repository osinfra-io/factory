package planreader

import (
	"bytes"
	"compress/gzip"
	"context"
	"strings"
	"testing"
	"time"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/types"
	k8sfake "k8s.io/client-go/kubernetes/fake"
	core "k8s.io/client-go/testing"
	runtimeclient "sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"

	"github.com/osinfra-io/factory/floor/api/internal/floor"
)

const testNamespace = "ns"

func newScheme() *runtime.Scheme {
	s := runtime.NewScheme()

	s.AddKnownTypeWithName(floor.TerraformGVK, &unstructured.Unstructured{})
	s.AddKnownTypeWithName(floor.TerraformGVK.GroupVersion().WithKind(floor.TerraformGVK.Kind+"List"), &unstructured.UnstructuredList{})

	return s
}

func newTerraform(name, uid string, generation, plannedGeneration int64, pending string) *unstructured.Unstructured {
	obj := &unstructured.Unstructured{
		Object: map[string]any{
			"apiVersion": floor.TerraformGVK.GroupVersion().String(),
			"kind":       floor.TerraformGVK.Kind,
			"metadata": map[string]any{
				"name":       name,
				"namespace":  testNamespace,
				"generation": generation,
			},
			"spec": map[string]any{
				"workspace": "ws",
			},
			"status": map[string]any{
				"plan":                  map[string]any{"pending": pending},
				"lastPlannedGeneration": plannedGeneration,
				"lastPlannedRevision":   "main@sha1:abc",
			},
		},
	}
	obj.SetUID(types.UID(uid))

	return obj
}

func newReader(t *testing.T, obj *unstructured.Unstructured, objs ...runtime.Object) *Reader {
	t.Helper()

	k := fake.NewClientBuilder().WithScheme(newScheme()).WithObjects(obj).Build()
	fl := floor.NewClient(k, testNamespace)
	clientset := k8sfake.NewSimpleClientset(objs...)

	return New(fl, clientset)
}

// gzipEncode gzips body the way the typed client returns Secret.Data: raw
// bytes, with no base64 layer (that only exists in the Kubernetes wire
// format, which client-go already decodes).
func gzipEncode(t *testing.T, body string) []byte {
	t.Helper()

	var buf bytes.Buffer

	zw := gzip.NewWriter(&buf)
	if _, err := zw.Write([]byte(body)); err != nil {
		t.Fatal(err)
	}

	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}

	return buf.Bytes()
}

func planSecret(t *testing.T, savedPlan, ownerUID, body string) *corev1.Secret {
	t.Helper()

	return &corev1.Secret{
		ObjectMeta: metav1.ObjectMeta{
			Name:        "tfplan-ws-obj.json",
			Namespace:   testNamespace,
			Annotations: map[string]string{"savedPlan": savedPlan},
			OwnerReferences: []metav1.OwnerReference{
				{Kind: "Terraform", UID: types.UID(ownerUID)},
			},
		},
		Data: map[string][]byte{"tfplan": gzipEncode(t, body)},
	}
}

const planBody = `{"resource_changes":[
 {"address":"a.b","change":{"actions":["create"]}},
 {"address":"a.c","change":{"actions":["no-op"]}},
 {"address":"a.d","change":{"actions":["delete","create"]}}]}`

func TestReadPlanParsesChanges(t *testing.T) {
	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", planBody)
	r := newReader(t, obj, secret)

	p, err := r.ReadPlan(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(p.Changes) != 2 || p.Revision != "main@sha1:abc" || len(p.SHA256) != 64 {
		t.Fatalf("plan = %+v", p)
	}
}

func TestReadPlanRejectsMismatch(t *testing.T) {
	cases := map[string]struct {
		obj    *unstructured.Unstructured
		secret *corev1.Secret
	}{
		"plan id":          {newTerraform("obj", "u1", 2, 2, "plan-1"), planSecret(t, "plan-2", "u1", planBody)},
		"owner":            {newTerraform("obj", "u1", 2, 2, "plan-1"), planSecret(t, "plan-1", "other", planBody)},
		"no pending":       {newTerraform("obj", "u1", 2, 2, ""), planSecret(t, "", "u1", planBody)},
		"stale generation": {newTerraform("obj", "u1", 3, 2, "plan-1"), planSecret(t, "plan-1", "u1", planBody)},
	}

	for name, c := range cases {
		r := newReader(t, c.obj, c.secret)

		if _, err := r.ReadPlan(context.Background(), "obj"); err == nil {
			t.Errorf("%s: expected error", name)
		}
	}
}

func TestReadPlanRejectsGenerationChangeDuringRead(t *testing.T) {
	// A spec edit between ReadPlan's two Workspace reads can advance
	// generation while status.plan.pending still names the old plan (the
	// controller hasn't reconciled yet); that stale plan must not be
	// returned as current.
	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", planBody)

	k := fake.NewClientBuilder().WithScheme(newScheme()).WithObjects(obj).Build()
	fl := floor.NewClient(k, testNamespace)
	clientset := k8sfake.NewSimpleClientset(secret)

	clientset.PrependReactor("get", "secrets", func(core.Action) (bool, runtime.Object, error) {
		current := &unstructured.Unstructured{}
		current.SetGroupVersionKind(floor.TerraformGVK)

		if err := k.Get(context.Background(), runtimeclient.ObjectKey{Namespace: testNamespace, Name: "obj"}, current); err != nil {
			t.Fatal(err)
		}

		current.SetGeneration(3)

		if err := k.Update(context.Background(), current); err != nil {
			t.Fatal(err)
		}

		return false, nil, nil
	})

	r := New(fl, clientset)

	if _, err := r.ReadPlan(context.Background(), "obj"); err == nil {
		t.Fatal("expected error when generation changes while reading the plan")
	}
}

func TestReadPlanMissingSecret(t *testing.T) {
	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	r := newReader(t, obj)

	if _, err := r.ReadPlan(context.Background(), "obj"); err == nil {
		t.Fatal("expected error when the plan secret does not exist")
	}
}

func TestReadPlanRejectsOversizedPlan(t *testing.T) {
	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", strings.Repeat(" ", maxDecompressedPlanBytes+1))
	r := newReader(t, obj, secret)

	if _, err := r.ReadPlan(context.Background(), "obj"); err == nil {
		t.Fatal("expected error when the decompressed plan exceeds the size limit")
	}
}

func TestReadPlanMasksUnionOfSensitivity(t *testing.T) {
	// "secret" only becomes sensitive in after_sensitive; both the old and
	// new values must still be masked, never exposing the literal
	// previous value through the non-sensitive side.
	body := `{"resource_changes":[
 {"address":"a.b","change":{"actions":["update"],
  "before":{"secret":"old-value","other":"x"},"after":{"secret":"new-value","other":"y"},
  "before_sensitive":{},"after_sensitive":{"secret":true}}}]}`

	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", body)
	r := newReader(t, obj, secret)

	p, err := r.ReadPlan(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(p.Changes) != 1 {
		t.Fatalf("plan = %+v", p)
	}

	for _, attr := range p.Changes[0].Attrs {
		if strings.Contains(attr.Before, "old-value") || strings.Contains(attr.After, "new-value") {
			t.Fatalf("attr = %+v, leaked the unmasked sensitive value", attr)
		}

		if attr.Name == "secret" && (attr.Before != maskSensitive || attr.After != maskSensitive) {
			t.Fatalf("attr = %+v, want both sides masked", attr)
		}
	}
}

func TestReadPlanMasksShapeChangeObjectToList(t *testing.T) {
	// "items" changes shape from an object to a list between before and
	// after; the sensitivity masks for each shape must not be merged
	// field-by-field (which would silently drop one side's mask).
	body := `{"resource_changes":[
 {"address":"a.b","change":{"actions":["update"],
  "before":{"items":{"password":"secret-before"}},"after":{"items":["secret-after"]},
  "before_sensitive":{"items":{"password":true}},"after_sensitive":{"items":[true]}}}]}`

	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", body)
	r := newReader(t, obj, secret)

	p, err := r.ReadPlan(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(p.Changes) != 1 {
		t.Fatalf("plan = %+v", p)
	}

	for _, attr := range p.Changes[0].Attrs {
		if strings.Contains(attr.Before, "secret-before") || strings.Contains(attr.After, "secret-after") {
			t.Fatalf("attr = %+v, leaked the unmasked sensitive value", attr)
		}
	}
}

func TestReadPlanMasksShapeChangeListToObject(t *testing.T) {
	// The reverse direction: "items" changes from a list to an object.
	body := `{"resource_changes":[
 {"address":"a.b","change":{"actions":["update"],
  "before":{"items":["secret-before"]},"after":{"items":{"password":"secret-after"}},
  "before_sensitive":{"items":[true]},"after_sensitive":{"items":{"password":true}}}}]}`

	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", body)
	r := newReader(t, obj, secret)

	p, err := r.ReadPlan(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(p.Changes) != 1 {
		t.Fatalf("plan = %+v", p)
	}

	for _, attr := range p.Changes[0].Attrs {
		if strings.Contains(attr.Before, "secret-before") || strings.Contains(attr.After, "secret-after") {
			t.Fatalf("attr = %+v, leaked the unmasked sensitive value", attr)
		}
	}
}

func TestReadPlanMasksShapeChangeObjectToScalar(t *testing.T) {
	// "value" changes from an object (with a sensitive nested field) to a
	// plain scalar; the scalar branch must still honor the structured
	// mask rather than emitting the literal unmasked.
	body := `{"resource_changes":[
 {"address":"a.b","change":{"actions":["update"],
  "before":{"value":{"password":"secret-before"}},"after":{"value":"secret-after"},
  "before_sensitive":{"value":{"password":true}},"after_sensitive":{}}}]}`

	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", body)
	r := newReader(t, obj, secret)

	p, err := r.ReadPlan(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(p.Changes) != 1 {
		t.Fatalf("plan = %+v", p)
	}

	for _, attr := range p.Changes[0].Attrs {
		if strings.Contains(attr.Before, "secret-before") || strings.Contains(attr.After, "secret-after") {
			t.Fatalf("attr = %+v, leaked the unmasked sensitive value", attr)
		}
	}
}

func TestReadPlanMasksShapeChangeObjectToListWithoutAfterMask(t *testing.T) {
	// "value" changes from a sensitive object to a list, and the after
	// side supplies no sensitivity mask at all (unlike the earlier
	// object<->list tests, where both sides had a structured mask). The
	// merged mask stays object-shaped, so the list branch must still
	// recognize the shape conflict instead of silently dropping it.
	body := `{"resource_changes":[
 {"address":"a.b","change":{"actions":["update"],
  "before":{"value":{"password":"secret-before"}},"after":{"value":["secret-after"]},
  "before_sensitive":{"value":{"password":true}},"after_sensitive":{}}}]}`

	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", body)
	r := newReader(t, obj, secret)

	p, err := r.ReadPlan(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(p.Changes) != 1 {
		t.Fatalf("plan = %+v", p)
	}

	for _, attr := range p.Changes[0].Attrs {
		if strings.Contains(attr.Before, "secret-before") || strings.Contains(attr.After, "secret-after") {
			t.Fatalf("attr = %+v, leaked the unmasked sensitive value", attr)
		}
	}
}

func TestReadPlanPreservesEmptyCollections(t *testing.T) {
	// "tags" changes from null to an empty object; it must be reported as
	// a present (but empty) value, not look like the attribute vanished.
	body := `{"resource_changes":[
 {"address":"a.b","change":{"actions":["update"],
  "before":{"tags":null},"after":{"tags":{}}}}]}`

	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", body)
	r := newReader(t, obj, secret)

	p, err := r.ReadPlan(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(p.Changes) != 1 || len(p.Changes[0].Attrs) != 1 {
		t.Fatalf("plan = %+v", p)
	}

	attr := p.Changes[0].Attrs[0]
	if attr.Name != "tags" || !attr.HasBefore || !attr.HasAfter || attr.Before != "null" || attr.After != "{}" {
		t.Fatalf("attr = %+v, want tags present on both sides", attr)
	}
}

func TestReadPlanPreservesLargeIntegerPrecision(t *testing.T) {
	// 9007199254740993 is 2^53+1, which float64 cannot represent exactly;
	// a naive decode would silently round it to 9007199254740992 and make
	// this look unchanged.
	body := `{"resource_changes":[
 {"address":"a.b","change":{"actions":["update"],
  "before":{"id":9007199254740992},"after":{"id":9007199254740993}}}]}`

	obj := newTerraform("obj", "u1", 2, 2, "plan-1")
	secret := planSecret(t, "plan-1", "u1", body)
	r := newReader(t, obj, secret)

	p, err := r.ReadPlan(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(p.Changes) != 1 || len(p.Changes[0].Attrs) != 1 {
		t.Fatalf("plan = %+v", p)
	}

	attr := p.Changes[0].Attrs[0]
	if attr.Before != "9007199254740992" || attr.After != "9007199254740993" {
		t.Fatalf("attr = %+v, want distinct exact integers", attr)
	}
}

func TestApplyActivityTracksRunningAndFinished(t *testing.T) {
	obj := newTerraform("obj", "u1", 2, 2, "")
	r := newReader(t, obj)

	log := `{"level":"info","msg":"running apply"}
module.a["x"].random_id.this: Creating...
module.a["x"].random_id.this: Creation complete after 0s [id=1]
module.a["x"].google_container_cluster.this: Creating...
module.a["x"].google_container_cluster.this: Still creating... [1m10s elapsed]
`
	clientset := r.clientset.(*k8sfake.Clientset)
	clientset.PrependReactor("get", "pods", func(action core.Action) (bool, runtime.Object, error) {
		if action.GetSubresource() != "log" {
			return false, nil, nil
		}

		return true, &runtime.Unknown{Raw: []byte(log)}, nil
	})

	act, err := r.ApplyActivity(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(act.Steps) != 2 || !act.Steps[0].Done || act.Steps[1].Done || act.Steps[1].Elapsed != "1m10s" {
		t.Fatalf("steps = %+v", act.Steps)
	}
}

func TestApplyActivityTracksIDBearingLines(t *testing.T) {
	obj := newTerraform("obj", "u1", 2, 2, "")
	r := newReader(t, obj)

	// Destroy/update progress lines carry an "[id=...]" reference instead
	// of (or alongside) an elapsed duration; they must still be tracked.
	log := `module.a.random_id.this: Destroying... [id=old]
module.a.random_id.this: Still destroying... [id=old, 10s elapsed]
module.a.random_id.this: Destruction complete after 11s
`
	clientset := r.clientset.(*k8sfake.Clientset)
	clientset.PrependReactor("get", "pods", func(action core.Action) (bool, runtime.Object, error) {
		if action.GetSubresource() != "log" {
			return false, nil, nil
		}

		return true, &runtime.Unknown{Raw: []byte(log)}, nil
	})

	act, err := r.ApplyActivity(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(act.Steps) != 1 || !act.Steps[0].Done || act.Steps[0].Verb != "destroying" {
		t.Fatalf("steps = %+v", act.Steps)
	}
}

func TestApplyActivityClearsDoneOnReplacement(t *testing.T) {
	obj := newTerraform("obj", "u1", 2, 2, "")
	r := newReader(t, obj)

	// A replacement destroys and recreates the same address; the create
	// step must not inherit the destroy step's Done flag.
	log := `module.a.random_id.this: Destroying... [id=old]
module.a.random_id.this: Destruction complete after 1s
module.a.random_id.this: Creating...
`
	clientset := r.clientset.(*k8sfake.Clientset)
	clientset.PrependReactor("get", "pods", func(action core.Action) (bool, runtime.Object, error) {
		if action.GetSubresource() != "log" {
			return false, nil, nil
		}

		return true, &runtime.Unknown{Raw: []byte(log)}, nil
	})

	act, err := r.ApplyActivity(context.Background(), "obj")
	if err != nil {
		t.Fatal(err)
	}

	if len(act.Steps) != 1 || act.Steps[0].Done || act.Steps[0].Verb != "creating" {
		t.Fatalf("steps = %+v, want replacement's create step not marked done", act.Steps)
	}
}

func TestTokenExpiry(t *testing.T) {
	managedAt := time.Date(2024, 1, 1, 0, 0, 0, 0, time.UTC)
	secret := &corev1.Secret{
		ObjectMeta: metav1.ObjectMeta{
			Name:      "floor-bootstrap-auth",
			Namespace: testNamespace,
			ManagedFields: []metav1.ManagedFieldsEntry{
				{Manager: "environment-bootstrap", Time: &metav1.Time{Time: managedAt}},
				{Manager: "someone-else", Time: &metav1.Time{Time: managedAt.Add(time.Hour)}},
			},
		},
	}

	clientset := k8sfake.NewSimpleClientset(secret)
	r := New(nil, clientset)

	expiry, err := r.TokenExpiry(context.Background(), testNamespace)
	if err != nil {
		t.Fatal(err)
	}

	if want := managedAt.Add(tokenLifetime); !expiry.Equal(want) {
		t.Fatalf("expiry = %v, want %v", expiry, want)
	}
}

func TestTokenExpiryMissingSecret(t *testing.T) {
	r := New(nil, k8sfake.NewSimpleClientset())

	if _, err := r.TokenExpiry(context.Background(), testNamespace); err == nil {
		t.Fatal("expected error when the token secret does not exist")
	}
}
