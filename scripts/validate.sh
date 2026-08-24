#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
render_dir="$(mktemp -d "${TMPDIR:-/tmp}/reliability-render.XXXXXX")"
trap 'rm -rf "$render_dir"' EXIT

cd "$repo_root"

required_tools=(go kubectl kubeconform conftest gitleaks)
for required_tool in "${required_tools[@]}"; do
  if ! command -v "$required_tool" >/dev/null; then
    printf 'missing required tool: %s\n' "$required_tool" >&2
    exit 1
  fi
done

unformatted="$(gofmt -l ./cmd)"
if [[ -n "$unformatted" ]]; then
  printf 'Go files require formatting:\n%s\n' "$unformatted" >&2
  exit 1
fi

go test -race ./...
go vet ./...

if command -v shellcheck >/dev/null; then
  find scripts gamedays -type f -name '*.sh' -exec shellcheck {} +
fi

if command -v yamllint >/dev/null; then
  yamllint -c .yamllint.yml .github gitops kind k8s scenarios
fi

kubectl kustomize k8s/base > "$render_dir/base.yaml"
kubectl kustomize k8s/overlays/kind > "$render_dir/kind.yaml"
kubectl kustomize scenarios/broken-readiness > "$render_dir/broken-readiness.yaml"
cp k8s/blue-green/green-deployment.yaml "$render_dir/green-deployment.yaml"

for manifest in "$render_dir/base.yaml" "$render_dir/kind.yaml" "$render_dir/broken-readiness.yaml" "$render_dir/green-deployment.yaml"; do
  kubeconform -strict -summary -kubernetes-version 1.36.0 "$manifest"
done

conftest test "$render_dir/base.yaml" --policy policy
conftest test "$render_dir/kind.yaml" --policy policy
conftest test "$render_dir/green-deployment.yaml" --policy policy

if conftest test scenarios/unsafe-deployment/deployment.yaml --policy policy > "$render_dir/unsafe.out" 2>&1; then
  printf 'unsafe policy fixture unexpectedly passed\n' >&2
  exit 1
fi
if ! grep -q 'must run at least two replicas' "$render_dir/unsafe.out" || ! grep -q 'must not use the latest tag' "$render_dir/unsafe.out"; then
  printf 'unsafe policy fixture did not trigger expected controls\n' >&2
  cat "$render_dir/unsafe.out" >&2
  exit 1
fi

gitleaks dir . --redact --no-banner

printf 'static reliability validation passed\n'
