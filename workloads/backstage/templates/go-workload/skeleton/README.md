# <img align="left" width="45" height="45" src="https://github.com/user-attachments/assets/10b06c7b-be6c-4a0a-be8e-51ef8fe18f0f"> ${{values.component_id}}

**[GitHub Actions](https://github.com/osinfra-io/${{values.destination}}/actions):**

[![Go Tests](https://github.com/osinfra-io/${{values.destination}}/actions/workflows/test.yml/badge.svg)](https://github.com/osinfra-io/${{values.destination}}/actions/workflows/test.yml) [![Dependabot](https://github.com/osinfra-io/${{values.destination}}/actions/workflows/dependabot.yml/badge.svg)](https://github.com/osinfra-io/${{values.destination}}/actions/workflows/dependabot.yml)

## Repository Description

${{values.description}}

## 🔩 Usage

This repository holds the application source for a Go workload intended to
run on [Factory](https://github.com/osinfra-io/factory). It only contains
the application code, its `Dockerfile`, and CI to build and test it — it
does not contain any OpenTofu or Kubernetes deployment code.

```none
go run ./cmd/http
```

The server listens on `:8080` by default (override with the `PORT`
environment variable) and exposes a `/healthz` endpoint.

### 🚀 Deploying to Factory

Deploying this workload to a Factory environment requires wiring it into the
[osinfra-io/factory](https://github.com/osinfra-io/factory) monorepo:

1. Add a Kubernetes module under `tofu/modules/kubernetes/${{values.component_id}}`.
2. Add a Runtime deployment stage under `tofu/runtime/${{values.component_id}}`.
3. Add a workflow to build and publish the container image.

The `factory-health` workload in that repository
([`workloads/factory-health`](https://github.com/osinfra-io/factory/tree/main/workloads/factory-health),
[`tofu/modules/kubernetes/factory-health`](https://github.com/osinfra-io/factory/tree/main/tofu/modules/kubernetes/factory-health),
[`tofu/runtime/factory-health`](https://github.com/osinfra-io/factory/tree/main/tofu/runtime/factory-health))
is a complete reference example to follow. Open a pull request against that
repository to request the wiring.

## 🛠️ Tools

- [pre-commit](https://github.com/pre-commit/pre-commit)
- [golangci-lint](https://github.com/golangci/golangci-lint)

## 🔍 Tests

```none
go test -race ./...
```

### 📦 Release

To release a new version, simply push a new tag to the repository. The tag should be in the format `vX.Y.Z` where `X`, `Y`, and `Z` are integers.

```none
git tag vX.Y.Z
git push origin vX.Y.Z
```
