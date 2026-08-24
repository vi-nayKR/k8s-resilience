#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cluster_name="${CLUSTER_NAME:-reliability-gamedays}"
image_name="reliability-demo:v0.1.0"

for required_tool in docker kind kubectl curl; do
  if ! command -v "$required_tool" >/dev/null; then
    printf 'missing required tool: %s\n' "$required_tool" >&2
    exit 1
  fi
done

if kind get clusters 2>/dev/null | grep -qx "$cluster_name"; then
  printf 'cluster already exists: %s\n' "$cluster_name" >&2
  exit 1
fi

kind create cluster --name "$cluster_name" --config "$repo_root/kind/cluster.yaml" --wait 180s
docker build --tag "$image_name" "$repo_root"
kind load docker-image --name "$cluster_name" "$image_name"
kubectl apply -k "$repo_root/k8s/overlays/kind"
kubectl -n reliability-lab rollout status deployment/reliability-demo --timeout=180s
kubectl -n reliability-lab wait --for=condition=Ready pod --selector=app.kubernetes.io/name=reliability-demo --timeout=120s

for attempt in $(seq 1 30); do
  if curl --fail --silent --show-error --max-time 2 http://127.0.0.1:18080/readyz >/dev/null; then
    printf 'cluster is ready: http://127.0.0.1:18080\n'
    printf 'delete with: kind delete cluster --name %s\n' "$cluster_name"
    exit 0
  fi
  printf 'waiting for NodePort readiness (%d/30)\r' "$attempt" >&2
  sleep 1
done

printf 'NodePort did not become ready\n' >&2
exit 1
