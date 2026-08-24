#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cluster_name="${CLUSTER_NAME:-reliability-gamedays}"
image_name="reliability-demo:v0.1.0"
evidence_dir="${EVIDENCE_DIR:-$repo_root/evidence/runtime}"
keep_cluster="${KEEP_CLUSTER:-0}"

mkdir -p "$evidence_dir"

collect_evidence() {
  local exit_status=$?
  set +e
  kubectl cluster-info > "$evidence_dir/cluster-info.txt" 2>&1
  kubectl get nodes -o wide > "$evidence_dir/nodes.txt" 2>&1
  kubectl -n reliability-lab get all,poddisruptionbudget,networkpolicy -o wide > "$evidence_dir/final-state.txt" 2>&1
  kubectl -n reliability-lab get events --sort-by=.lastTimestamp > "$evidence_dir/events.txt" 2>&1
  if [[ "$keep_cluster" != "1" ]]; then
    kind delete cluster --name "$cluster_name"
  fi
  exit "$exit_status"
}
trap collect_evidence EXIT

for required_tool in docker kind kubectl jq curl; do
  if ! command -v "$required_tool" >/dev/null; then
    printf 'missing required tool: %s\n' "$required_tool" >&2
    exit 1
  fi
done

if kind get clusters 2>/dev/null | grep -qx "$cluster_name"; then
  printf 'refusing to replace existing cluster: %s\n' "$cluster_name" >&2
  exit 1
fi

kind create cluster --name "$cluster_name" --config "$repo_root/kind/cluster.yaml" --wait 180s
docker build --tag "$image_name" "$repo_root"
kind load docker-image --name "$cluster_name" "$image_name"
kubectl apply -k "$repo_root/k8s/overlays/kind"
kubectl -n reliability-lab rollout status deployment/reliability-demo --timeout=180s
kubectl -n reliability-lab wait --for=condition=Ready pod --selector=app.kubernetes.io/name=reliability-demo --timeout=120s

for attempt in $(seq 1 40); do
  if curl --fail --silent --show-error --max-time 2 http://127.0.0.1:18080/readyz >/dev/null; then
    break
  fi
  if (( attempt == 40 )); then
    printf 'NodePort did not become ready\n' >&2
    exit 1
  fi
  sleep 1
done

export EVIDENCE_DIR="$evidence_dir"
export NAMESPACE="reliability-lab"
export SERVICE_URL="http://127.0.0.1:18080"

"$repo_root/gamedays/blue-green-cutover.sh"
"$repo_root/gamedays/readiness-rollout.sh"
"$repo_root/gamedays/bad-image-rollout.sh"
"$repo_root/gamedays/bad-config-rollout.sh"
"$repo_root/gamedays/dns-dependency-rollout.sh"
"$repo_root/gamedays/oom-rollout.sh"
"$repo_root/gamedays/node-drain.sh"

curl --fail --silent --show-error --max-time 3 "$SERVICE_URL/readyz" > "$evidence_dir/final-ready.json"
printf 'all Kubernetes reliability game days passed\n'
