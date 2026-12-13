package k8sblockingress

# METADATA
# entrypoint: true
violation contains {"msg": msg} if {
	input.review.object.kind == "Ingress"
	not allowed_ingress
	ingress_name := input.review.object.metadata.name
	msg := $"Ingress resources are not allowed. Use Istio Gateway instead. Ingress: {ingress_name}"
}

allowed_ingress if {
	some allowed in object.get(object.get(input, "parameters", {}), "allowedIngresses", [])
	input.review.object.metadata.name == allowed.name
	input.review.object.metadata.namespace == allowed.namespace
}
