package k8sblockingress_test

import data.k8sblockingress

approved_input := {
	"parameters": {"allowedIngresses": [
		{"name": "flux-web", "namespace": "flux-system", "service": "flux-web", "port": 8443},
	]},
	"review": {"object": {
		"kind": "Ingress",
		"metadata": {
			"name": "flux-web",
			"namespace": "flux-system",
			"annotations": {
				"kubernetes.io/ingress.class": "gce",
				"kubernetes.io/ingress.allow-http": "false",
				"networking.gke.io/managed-certificates": "flux-web-tls",
			},
		},
		"spec": {"rules": [{
			"host": "flux.sandbox.osinfra.io",
			"http": {"paths": [{"backend": {"service": {"name": "flux-web", "port": {"number": 8443}}}}]},
		}]},
	}},
}

test_approved_https_ingress_allowed if {
	violations := k8sblockingress.violation with input as approved_input
	count(violations) == 0
}

test_plaintext_ingress_denied if {
	violations := k8sblockingress.violation with input as approved_input
		with input.review.object.metadata.annotations["kubernetes.io/ingress.allow-http"] as "true"
	count(violations) == 1
}

test_unapproved_backend_denied if {
	changed_input := json.patch(approved_input, [{
		"op": "replace",
		"path": "/review/object/spec/rules/0/http/paths/0/backend/service/name",
		"value": "other-service",
	}])
	violations := k8sblockingress.violation with input as changed_input
	count(violations) == 1
}

test_unapproved_namespace_denied if {
	violations := k8sblockingress.violation with input as approved_input
		with input.review.object.metadata.namespace as "other-namespace"
	count(violations) == 1
}

test_plaintext_backend_port_denied if {
	changed_input := json.patch(approved_input, [{
		"op": "replace",
		"path": "/review/object/spec/rules/0/http/paths/0/backend/service/port/number",
		"value": 80,
	}])
	violations := k8sblockingress.violation with input as changed_input
	count(violations) == 1
}

test_ingress_denied if {
	some result in k8sblockingress.violation with input as {"review": {"object": {
		"kind": "Ingress",
		"metadata": {"name": "my-ingress"},
	}}}
	result.msg == "Ingress resources are not allowed. Use Istio Gateway instead. Ingress: my-ingress"
}

test_pre_shared_certificate_allowed if {
	changed_input := json.patch(approved_input, [
		{"op": "remove", "path": "/review/object/metadata/annotations/networking.gke.io~1managed-certificates"},
		{
			"op": "add",
			"path": "/review/object/metadata/annotations/ingress.gcp.kubernetes.io~1pre-shared-cert",
			"value": "flux-zonal-tls",
		},
	])
	violations := k8sblockingress.violation with input as changed_input
	count(violations) == 0
}

test_missing_certificate_denied if {
	changed_input := json.patch(approved_input, [{
		"op": "remove",
		"path": "/review/object/metadata/annotations/networking.gke.io~1managed-certificates",
	}])
	violations := k8sblockingress.violation with input as changed_input
	count(violations) == 1
}

test_conflicting_ingress_class_denied if {
	violations := k8sblockingress.violation with input as approved_input
		with input.review.object.spec.ingressClassName as "nginx"
	count(violations) == 1
}
