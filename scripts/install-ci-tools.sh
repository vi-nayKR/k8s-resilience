#!/usr/bin/env bash
set -euo pipefail

tool_dir="${1:-${RUNNER_TEMP:-/tmp}/reliability-tools/bin}"
download_dir="$(mktemp -d "${RUNNER_TEMP:-/tmp}/reliability-downloads.XXXXXX")"
trap 'rm -rf "$download_dir"' EXIT

mkdir -p "$tool_dir"

download() {
  local url="$1"
  local output="$2"
  curl --fail --silent --show-error --location \
    --retry 4 --retry-all-errors --connect-timeout 15 --max-time 180 \
    "$url" --output "$output"
}

verify() {
  local expected="$1"
  local path="$2"
  printf '%s  %s\n' "$expected" "$path" | sha256sum --check --strict
}

kind_version="0.32.0"
kind_sha256="50030de23cf40a18505f20426f6a8506bedf13c6e509244bd1fa9463721b0f54"
download "https://github.com/kubernetes-sigs/kind/releases/download/v${kind_version}/kind-linux-amd64" "$download_dir/kind"
verify "$kind_sha256" "$download_dir/kind"
install -m 0755 "$download_dir/kind" "$tool_dir/kind"

kubectl_version="1.36.4"
kubectl_sha256="8b8f088da2dab964f853b38464033b1be15ede2839eca751482357c45abdd05a"
download "https://dl.k8s.io/release/v${kubectl_version}/bin/linux/amd64/kubectl" "$download_dir/kubectl"
verify "$kubectl_sha256" "$download_dir/kubectl"
install -m 0755 "$download_dir/kubectl" "$tool_dir/kubectl"

kubeconform_version="0.8.0"
kubeconform_sha256="9bc2bffbf71f261128533edaf912153948b7ff238f9a531ae6d34466ec287883"
download "https://github.com/yannh/kubeconform/releases/download/v${kubeconform_version}/kubeconform-linux-amd64.tar.gz" "$download_dir/kubeconform.tar.gz"
verify "$kubeconform_sha256" "$download_dir/kubeconform.tar.gz"
tar -xzf "$download_dir/kubeconform.tar.gz" -C "$download_dir" kubeconform
install -m 0755 "$download_dir/kubeconform" "$tool_dir/kubeconform"

conftest_version="0.69.0"
conftest_sha256="96fc2fbf11f0afde51256647127e6f00a64ce839a4d9a0a1aef2426c0e6f4b3f"
download "https://github.com/open-policy-agent/conftest/releases/download/v${conftest_version}/conftest_${conftest_version}_Linux_x86_64.tar.gz" "$download_dir/conftest.tar.gz"
verify "$conftest_sha256" "$download_dir/conftest.tar.gz"
tar -xzf "$download_dir/conftest.tar.gz" -C "$download_dir" conftest
install -m 0755 "$download_dir/conftest" "$tool_dir/conftest"

gitleaks_version="8.30.1"
gitleaks_sha256="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb"
download "https://github.com/gitleaks/gitleaks/releases/download/v${gitleaks_version}/gitleaks_${gitleaks_version}_linux_x64.tar.gz" "$download_dir/gitleaks.tar.gz"
verify "$gitleaks_sha256" "$download_dir/gitleaks.tar.gz"
tar -xzf "$download_dir/gitleaks.tar.gz" -C "$download_dir" gitleaks
install -m 0755 "$download_dir/gitleaks" "$tool_dir/gitleaks"

printf '%s\n' "$tool_dir"

