package k8sblockingress

# METADATA
# entrypoint: true
violation contains {"msg": msg} if {
	input.review.object.kind == "Ingress"
	not approved_https_ingress
	ingress_name := input.review.object.metadata.name
	msg := $"Ingress resources are not allowed. Use Istio Gateway instead. Ingress: {ingress_name}"
}

approved_https_ingress if {
	ingress := input.review.object
	count(ingress.spec.rules) > 0
	annotations := ingress.metadata.annotations
	annotations["kubernetes.io/ingress.class"] == "gce"
	annotations["kubernetes.io/ingress.allow-http"] == "false"
	has_frontend_certificate(annotations)
	not ingress.spec.defaultBackend
	object.get(ingress.spec, "ingressClassName", "gce") == "gce"
	some endpoint in object.get(input.parameters, "allowedIngresses", [])
	ingress.metadata.name == endpoint.name
	ingress.metadata.namespace == endpoint.namespace
	every rule in ingress.spec.rules {
		regex.match(`^[a-z0-9.-]+\.osinfra\.io$`, rule.host)
		count(rule.http.paths) > 0
		every path in rule.http.paths {
			path.backend.service.name == endpoint.service
			path.backend.service.port.number == endpoint.port
		}
	}
}

has_frontend_certificate(annotations) if {
	is_string(annotations["networking.gke.io/managed-certificates"])
	annotations["networking.gke.io/managed-certificates"] != ""
}

has_frontend_certificate(annotations) if {
	is_string(annotations["ingress.gcp.kubernetes.io/pre-shared-cert"])
	annotations["ingress.gcp.kubernetes.io/pre-shared-cert"] != ""
}
