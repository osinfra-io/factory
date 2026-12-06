#!/bin/sh
set -eu

if [ "$#" -lt 1 ]; then
  echo "Usage: post-render.sh PATCH_FILE..." >&2
  exit 2
fi

work_dir="$(mktemp -d)"
trap 'rm -f -- "${work_dir}/resources.yaml" "${work_dir}/kustomization.yaml" "${work_dir}/kubectl" "${work_dir}"/patch-*.yaml; rmdir -- "${work_dir}"' EXIT

kubectl_binary="$(command -v kubectl || true)"
if [ -z "${kubectl_binary}" ]; then
  # Floor's minimal runner has BusyBox, but no kubectl or Bash.
  [ "$(uname -s)" = Linux ] || {
    echo "Helm HTTPS post-rendering requires kubectl on non-Linux hosts." >&2
    exit 1
  }
  case "$(uname -m)" in
    x86_64)
      architecture=amd64
      checksum=fd31c7d7129260e608f6faf92d5984c3267ad0b5ead3bced2fe125686e286ad6
      ;;
    aarch64)
      architecture=arm64
      checksum=6f0cd088a82dde5d5807122056069e2fac4ed447cc518efc055547ae46525f14
      ;;
    *)
      echo "Unsupported Linux architecture for Helm HTTPS post-rendering." >&2
      exit 1
      ;;
  esac
  kubectl_binary="${work_dir}/kubectl"
  wget -q -O "${kubectl_binary}" "https://dl.k8s.io/release/v1.35.3/bin/linux/${architecture}/kubectl"
  printf '%s  %s\n' "${checksum}" "${kubectl_binary}" | sha256sum -c - >&2
  chmod 0755 "${kubectl_binary}"
fi

cat >"${work_dir}/resources.yaml"
printf 'resources:\n  - resources.yaml\npatchesStrategicMerge:\n' >"${work_dir}/kustomization.yaml"
index=0
for patch in "$@"; do
  cp -- "${patch}" "${work_dir}/patch-${index}.yaml"
  printf '  - patch-%s.yaml\n' "${index}" >>"${work_dir}/kustomization.yaml"
  index=$((index + 1))
done
"${kubectl_binary}" kustomize "${work_dir}"
