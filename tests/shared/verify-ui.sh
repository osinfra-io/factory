#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../authentik/shared.sh"
require_local_cluster
start_admin_forward
go run -C "${LOCAL_DIR}/.." ./cmd/authentik verify-ui "${WORK_DIR}"
