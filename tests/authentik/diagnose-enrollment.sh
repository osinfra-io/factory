#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/shared.sh"
require_local_cluster
start_admin_forward
go run -C "${LOCAL_DIR}/.." ./cmd/authentik diagnose-enrollment "${WORK_DIR}"
