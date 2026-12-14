locals {
  image_parts = split("/", local.cluster.artifact_registry)

  image_registry = local.image_parts[0]

  image_repository = "${join("/", slice(local.image_parts, 1, length(local.image_parts)))}/podcertificate-controller-setup"

  namespace = "podcertificate-controller-system"

  setup_job_name = "podcertificate-controller-pools-setup"

  # The Job only reruns when its own spec changes, so its name must change whenever the script or
  # the image digest it runs change; otherwise a later apply would not retry a pool that previously
  # failed to be created, matching the agent-substrate postgres-setup Job's own hashing rationale.
  setup_job_full_name = "${local.setup_job_name}-${local.setup_job_suffix}"

  setup_job_suffix = substr(sha256(jsonencode({
    image_digest = var.image_digest
    script       = filesha256("${path.module}/controller-pools.sh")
  })), 0, 10)

  stage = "podcertificate-controller"
}
