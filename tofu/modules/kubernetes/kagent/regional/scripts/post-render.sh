#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
go run "${script_dir}/rewrite-ui.go" |
  "${script_dir}/../../../https-backend/scripts/post-render.sh" "$@"
