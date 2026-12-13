package k8sblockingress_test

import data.k8sblockingress

test_ingress_denied if {
	some result in k8sblockingress.violation with input as {"review": {"object": {
		"kind": "Ingress",
		"metadata": {"name": "my-ingress"},
	}}}
	result.msg == "Ingress resources are not allowed. Use Istio Gateway instead. Ingress: my-ingress"
}

test_only_named_backstage_ingress_is_allowed if {
	allowed := {"parameters": {"allowedIngresses": [{"name": "backstage", "namespace": "backstage"}]}}
	ingress := {"kind": "Ingress", "metadata": {"name": "backstage", "namespace": "backstage"}}
	test_input := object.union(allowed, {"review": {"object": ingress}})
	results := k8sblockingress.violation with input as test_input
	count(results) == 0
}

test_other_backstage_ingress_is_denied if {
	allowed := {"parameters": {"allowedIngresses": [{"name": "backstage", "namespace": "backstage"}]}}
	ingress := {"kind": "Ingress", "metadata": {"name": "other", "namespace": "backstage"}}
	test_input := object.union(allowed, {"review": {"object": ingress}})
	results := k8sblockingress.violation with input as test_input
	count(results) == 1
}

test_backstage_name_in_other_namespace_is_denied if {
	allowed := {"parameters": {"allowedIngresses": [{"name": "backstage", "namespace": "backstage"}]}}
	ingress := {"kind": "Ingress", "metadata": {"name": "backstage", "namespace": "other"}}
	test_input := object.union(allowed, {"review": {"object": ingress}})
	results := k8sblockingress.violation with input as test_input
	count(results) == 1
}
