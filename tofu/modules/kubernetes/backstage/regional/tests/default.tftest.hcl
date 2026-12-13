mock_provider "helm" {}

variables {
  existing_secret  = "backstage-env"
  image_registry   = "registry.example.com"
  image_repository = "factory/backstage"
  image_tag        = "revision"
  namespace        = "backstage"
}

run "cloud_sql" {
  command = plan

  variables {
    cloud_sql_connection_name = "project:region:instance"
    image_digest              = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    pod_annotations           = { "factory.osinfra.io/secret-checksum" = "checksum" }
  }

  assert {
    condition = (
      local.helm_values.ingress.enabled == false &&
      local.helm_values.postgresql.enabled == false &&
      local.helm_values.backstage.extraEnvVarsSecrets == ["backstage-env"] &&
      local.helm_values.backstage.image.digest == "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" &&
      local.helm_values.backstage.extraContainers[0].args[2] == "project:region:instance" &&
      yamldecode(helm_release.backstage.values[0]).backstage.podAnnotations["factory.osinfra.io/secret-checksum"] == "checksum" &&
      local.helm_values.backstage.strategy.type == "Recreate"
    )
    error_message = "Backstage must use the provided secret and Cloud SQL proxy without bundling an ingress or database."
  }
}

run "local_postgres" {
  command = plan

  assert {
    condition     = length(local.helm_values.backstage.extraContainers) == 0
    error_message = "A local database connection must not start a Cloud SQL proxy."
  }
}
