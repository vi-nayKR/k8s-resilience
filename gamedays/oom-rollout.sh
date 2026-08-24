#!/usr/bin/env bash
set -euo pipefail

namespace="${NAMESPACE:-reliability-lab}"
deployment="reliability-demo"
service_url="${SERVICE_URL:-http://127.0.0.1:18080}"
evidence_dir="${EVIDENCE_DIR:-/tmp/reliability-gameday-evidence}"
mkdir -p "$evidence_dir"

printf 'injecting memory allocation above the container limit\n'
kubectl -n "$namespace" set env deployment/"$deployment" ALLOCATE_MIB=256

if kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=30s; then
  printf 'over-limit rollout unexpectedly completed\n' >&2
  exit 1
fi

ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
if [[ "$ready_replicas" != "3" ]]; then
  printf 'existing capacity was not preserved: ready replicas=%s\n' "$ready_replicas" >&2
  exit 1
fi

oom_pod="$(kubectl -n "$namespace" get pods -l app.kubernetes.io/name=reliability-demo -o json | jq -r '.items[] | select(any(.spec.containers[0].env[]?; .name == "ALLOCATE_MIB" and .value == "256")) | .metadata.name' | head -n 1)"
if [[ -z "$oom_pod" ]]; then
  printf 'could not identify the over-limit pod\n' >&2
  exit 1
fi

oom_reason=""
for _ in $(seq 1 30); do
  oom_reason="$(kubectl -n "$namespace" get pod "$oom_pod" -o jsonpath='{.status.containerStatuses[0].lastState.terminated.reason}')"
  if [[ "$oom_reason" == "OOMKilled" ]]; then
    break
  fi
  sleep 1
done
if [[ "$oom_reason" != "OOMKilled" ]]; then
  printf 'expected OOMKilled termination was not observed: %s\n' "$oom_reason" >&2
  exit 1
fi

curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null
kubectl -n "$namespace" describe pod "$oom_pod" > "$evidence_dir/oom-failure.txt"

printf 'rolling back over-limit memory configuration\n'
kubectl -n "$namespace" rollout undo deployment/"$deployment"
kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=180s
ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
[[ "$ready_replicas" == "3" ]]
curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null

printf 'OOM diagnosis and recovery passed\n'
