#!/usr/bin/env bash
set -euo pipefail

namespace="${NAMESPACE:-reliability-lab}"
deployment="reliability-demo"
service_url="${SERVICE_URL:-http://127.0.0.1:18080}"
evidence_dir="${EVIDENCE_DIR:-/tmp/reliability-gameday-evidence}"
mkdir -p "$evidence_dir"

printf 'injecting invalid startup configuration\n'
kubectl -n "$namespace" set env deployment/"$deployment" STARTUP_DELAY_SECONDS=invalid

if kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=25s; then
  printf 'invalid-config rollout unexpectedly completed\n' >&2
  exit 1
fi

ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
if [[ "$ready_replicas" != "3" ]]; then
  printf 'existing capacity was not preserved: ready replicas=%s\n' "$ready_replicas" >&2
  exit 1
fi

bad_pod="$(kubectl -n "$namespace" get pods -l app.kubernetes.io/name=reliability-demo -o json | jq -r '.items[] | select(any(.spec.containers[0].env[]?; .name == "STARTUP_DELAY_SECONDS" and .value == "invalid")) | .metadata.name' | head -n 1)"
if [[ -z "$bad_pod" ]]; then
  printf 'could not identify the invalid-config pod\n' >&2
  exit 1
fi

restart_count="$(kubectl -n "$namespace" get pod "$bad_pod" -o jsonpath='{.status.containerStatuses[0].restartCount}')"
if (( restart_count < 1 )); then
  printf 'invalid configuration did not produce an observed restart\n' >&2
  exit 1
fi

kubectl -n "$namespace" logs "$bad_pod" --previous > "$evidence_dir/bad-config-previous.log" 2>&1
if ! grep -q 'invalid configuration' "$evidence_dir/bad-config-previous.log"; then
  printf 'previous logs did not identify invalid configuration\n' >&2
  exit 1
fi

curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null
kubectl -n "$namespace" describe pod "$bad_pod" > "$evidence_dir/bad-config-failure.txt"

printf 'rolling back invalid startup configuration\n'
kubectl -n "$namespace" rollout undo deployment/"$deployment"
kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=180s
ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
[[ "$ready_replicas" == "3" ]]
curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null

printf 'bad-configuration diagnosis and recovery passed\n'
