mock_provider "kubernetes" {}

variables {
  sync_path = "./floor/config/local"
  sync_ref  = "refs/heads/main"
  sync_url  = "https://github.com/osinfra-io/factory"
}

run "public_repository" {
  command = plan

  module {
    source = "./regional/manifests"
  }

  assert {
    condition     = kubernetes_manifest.flux_instance.manifest.spec.sync.url == var.sync_url && kubernetes_manifest.flux_instance.manifest.spec.sync.ref == var.sync_ref && kubernetes_manifest.flux_instance.manifest.spec.sync.path == var.sync_path
    error_message = "The Flux instance must reconcile the configured repository, ref, and path."
  }

  assert {
    condition     = !contains(keys(kubernetes_manifest.flux_instance.manifest.spec.sync), "pullSecret") && !contains(keys(kubernetes_manifest.flux_instance.manifest.spec.sync), "provider")
    error_message = "Public repository sync must not reference GitHub App credentials."
  }

  assert {
    condition     = yamldecode(kubernetes_manifest.flux_instance.manifest.spec.kustomize.patches[0].patch).spec.wait
    error_message = "The generated sync Kustomization must wait for resource health by default."
  }
}

run "github_app_repository" {
  command = plan

  module {
    source = "./regional/manifests"
  }

  variables {
    github_app_secret_name = "flux-github-app"
    sync_wait              = false
  }

  assert {
    condition     = kubernetes_manifest.flux_instance.manifest.spec.sync.provider == "github" && kubernetes_manifest.flux_instance.manifest.spec.sync.pullSecret == "flux-github-app"
    error_message = "GitHub App sync must use the GitHub provider and the existing secret."
  }

  assert {
    condition     = yamldecode(kubernetes_manifest.flux_instance.manifest.spec.kustomize.patches[0].patch).spec.wait == false && yamldecode(kubernetes_manifest.flux_instance.manifest.spec.kustomize.patches[0].patch).spec.prune == true
    error_message = "The generated sync Kustomization must prune without waiting for Terraform objects."
  }
}

run "reject_empty_secret_name" {
  command = plan

  module {
    source = "./regional/manifests"
  }

  variables {
    github_app_secret_name = " "
  }

  expect_failures = [var.github_app_secret_name]
}
