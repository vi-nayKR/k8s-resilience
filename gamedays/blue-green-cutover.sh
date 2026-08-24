#!/usr/bin/env bash
set -euo pipefail

namespace="${NAMESPACE:-reliability-lab}"
service_url="${SERVICE_URL:-http://127.0.0.1:18080}"
evidence_dir="${EVIDENCE_DIR:-/tmp/reliability-gameday-evidence}"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$evidence_dir"

current_release="$(curl --fail --silent --show-error --max-time 3 "$service_url/" | jq -r .release)"
if [[ "$current_release" != "blue" ]]; then
  printf 'expected blue baseline, observed %s\n' "$current_release" >&2
  exit 1
fi

printf 'creating green deployment without changing service traffic\n'
kubectl apply -f "$repo_root/k8s/blue-green/green-deployment.yaml"
kubectl -n "$namespace" rollout status deployment/reliability-demo-green --timeout=180s
kubectl -n "$namespace" wait --for=condition=Ready pod --selector=reliability.track=green --timeout=120s

current_release="$(curl --fail --silent --show-error --max-time 3 "$service_url/" | jq -r .release)"
if [[ "$current_release" != "blue" ]]; then
  printf 'traffic changed before the explicit selector cutover\n' >&2
  exit 1
fi

printf 'switching service selector to green\n'
kubectl -n "$namespace" patch service reliability-demo --type=merge -p '{"spec":{"selector":{"reliability.track":"green"}}}'
for attempt in $(seq 1 30); do
  current_release="$(curl --fail --silent --show-error --max-time 3 "$service_url/" | jq -r .release)"
  if [[ "$current_release" == "green" ]]; then
    break
  fi
  if (( attempt == 30 )); then
    printf 'service did not switch to green\n' >&2
    exit 1
  fi
  sleep 1
done

for _ in $(seq 1 20); do
  current_release="$(curl --fail --silent --show-error --max-time 3 "$service_url/" | jq -r .release)"
  if [[ "$current_release" != "green" ]]; then
    printf 'non-green response observed after cutover: %s\n' "$current_release" >&2
    exit 1
  fi
done

kubectl -n "$namespace" get deployment,pods,service -o wide > "$evidence_dir/blue-green-cutover.txt"

printf 'rolling service selector back to blue\n'
kubectl -n "$namespace" patch service reliability-demo --type=merge -p '{"spec":{"selector":{"reliability.track":"blue"}}}'
for attempt in $(seq 1 30); do
  current_release="$(curl --fail --silent --show-error --max-time 3 "$service_url/" | jq -r .release)"
  if [[ "$current_release" == "blue" ]]; then
    break
  fi
  if (( attempt == 30 )); then
    printf 'service did not roll back to blue\n' >&2
    exit 1
  fi
  sleep 1
done

kubectl -n "$namespace" delete deployment reliability-demo-green --wait=true
printf 'blue/green cutover and selector rollback passed\n'
